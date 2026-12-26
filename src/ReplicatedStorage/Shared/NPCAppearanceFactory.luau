--!strict
--[[
	NPCAppearanceFactory.luau
	Shared factory that builds dressed, winter-ready Ironhaven City pedestrians (and any other humanoid-looking NPC)
	out of parts, using the same part-based clothing system players get from AvatarCatalog.

	Everything is welded with classic Welds (C0 offsets) to an anchored root part named "Torso"
	(the name the existing pedestrian AI expects). No WeldConstraints, no HumanoidDescription downloads.

	Also provides `NPCAppearanceFactory.BuildAnimatedR15FamilyMember(spec)` for true 15-limb R15 story
	characters (`Humanoid` + `Animator` + 15 standard R15 `Motor6D` joints) dressed in bright SmoothPlastic
	indoor home sweaters with sculpted 3D hair and expressive 3D faces.

	API
	---
	NPCAppearanceFactory.Roles : { string }
		"Kid" | "Teen" | "Adult" | "Elderly" | "Tourist" | "Cop" | "Nurse" | "Student" |
		"ConstructionWorker" | "Santa" | "Elf" | "DJ" | "Shopper" | "Businessman" | "Chef"

	NPCAppearanceFactory.Build(spec: BuildSpec): NPCRig
		spec.Role       string?   one of Roles (default: random by Seed)
		spec.Seed       number?   deterministic variation (skin tone, hat, colors, height, props)
		spec.Scale      number?   overrides the role's height scale (0.6 .. 1.3)
		spec.CFrame     CFrame?   where the ROOT (upper torso) goes. Use rig.GroundOffset to place feet on the ground:
		                          root.CFrame = CFrame.new(x, groundY + rig.GroundOffset, z)
		spec.Anchored   boolean?  default true (AI moves the root by CFrame; all other parts are welded)
		spec.Name       string?   model name (default "Citizen_<Role>")
		spec.Parent     Instance? optional parent
		spec.WithStroller boolean? force a stroller prop (Adult/Shopper get one randomly otherwise)

	NPCRig fields
		Model, Root (BasePart "Torso"), Head, Role, Scale, GroundOffset,
		LeftArmWeld, RightArmWeld, LeftLegWeld, RightLegWeld (Weld; animate via SetWalkPose or by C0),
		LeftArmRestC0, RightArmRestC0, LeftLegRestC0, RightLegRestC0 (CFrame rest poses),
		Loadout (AvatarCatalog loadout used), HasStroller

	NPCAppearanceFactory.SetWalkPose(rig, phase: number, amplitudeDeg: number?)
		Swings arms/legs for a walk cycle (call every frame with an increasing phase).

	NPCAppearanceFactory.SetWavePose(rig, phase: number)
		Both arms up & waving (party crowds / cheering).

	NPCAppearanceFactory.GetRoleForIndex(idx: number): string
		Even rotation through all roles for spawners that iterate an index.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AvatarCatalog = require(script.Parent:WaitForChild("AvatarCatalog"))

local NPCAppearanceFactory = {}

export type BuildSpec = {
	Role: string?,
	Seed: number?,
	Scale: number?,
	CFrame: CFrame?,
	Anchored: boolean?,
	Name: string?,
	Parent: Instance?,
	WithStroller: boolean?,
	IndoorCozyStyle: boolean?,
	HairColor: Color3?,
	ShirtColor: Color3?,
	PantsColor: Color3?,
	HairStyle: string?,
}

export type FamilyMemberSpec = {
	Name: string?,
	Preset: string?, -- "Dad" | "Mom" | "KidLeo"
	Scale: number?,
	CFrame: CFrame?,
	Anchored: boolean?,
	Parent: Instance?,
	SkinColor: Color3?,
	SweaterColor: Color3?,
	AccentColor: Color3?,
	PantsColor: Color3?,
	ShoeColor: Color3?,
	HairColor: Color3?,
	HairStyle: string?, -- "DadParted" | "MomWavy" | "KidTousled" | "ShortClean"
	PlaySitIdle: boolean?,
}

export type FamilyMemberRig = {
	Model: Model,
	Humanoid: Humanoid,
	Animator: Animator,
	RootPart: BasePart,
	Head: BasePart,
	Scale: number,
	HipHeight: number,
	SeatedHipHeight: number,
}

export type NPCRig = {
	Model: Model,
	Root: BasePart,
	Head: BasePart,
	Role: string,
	Scale: number,
	GroundOffset: number,
	LeftArmWeld: Weld,
	RightArmWeld: Weld,
	LeftLegWeld: Weld,
	RightLegWeld: Weld,
	LeftArmRestC0: CFrame,
	RightArmRestC0: CFrame,
	LeftLegRestC0: CFrame,
	RightLegRestC0: CFrame,
	LeftShoulderC0: CFrame?,
	RightShoulderC0: CFrame?,
	LeftHipC0: CFrame?,
	RightHipC0: CFrame?,
	ArmLength: number?,
	LegLength: number?,
	Loadout: AvatarCatalog.AvatarLoadout,
	HasStroller: boolean,
}

NPCAppearanceFactory.Roles = {
	"Kid",
	"Teen",
	"Adult",
	"Elderly",
	"Tourist",
	"Cop",
	"Nurse",
	"Student",
	"ConstructionWorker",
	"Santa",
	"Elf",
	"DJ",
	"Shopper",
	"Businessman",
	"Chef",
}

local SKIN_TONES = { "SkinLightPeach", "SkinWarmTan", "SkinGoldenOlive", "SkinDeepBronze", "SkinRichEbony" }

type RoleSpec = {
	Scale: number,
	Outfits: { string },
	Headgear: { string },
	Back: { string },
	Held: { string },
	StrollerChance: number,
}

local ROLE_SPECS: { [string]: RoleSpec } = {
	Kid = { Scale = 0.72, Outfits = { "KidPufferJacket", "TeenStripeHoodie" }, Headgear = { "NoneHeadgear", "WinterBeanie", "PurpleBeanie", "GreyEarmuffs" }, Back = { "SchoolBackpack", "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Teen = { Scale = 0.9, Outfits = { "TeenStripeHoodie", "DJBomber", "StudentVarsity" }, Headgear = { "NoneHeadgear", "PurpleBeanie", "NoneHeadgear", "DJHeadphones" }, Back = { "SchoolBackpack", "NoneBack" }, Held = { "HotCoffeeCup", "NoneHeld" }, StrollerChance = 0 },
	Adult = { Scale = 1.0, Outfits = { "AdultWoolCoat", "TouristParka", "KidPufferJacket" }, Headgear = { "NoneHeadgear", "GreyEarmuffs", "WinterBeanie", "NoneHeadgear", "FlatCapTweed" }, Back = { "NoneBack", "HolidayShoppingBags", "CampusBackpack" }, Held = { "HotCoffeeCup", "NoneHeld" }, StrollerChance = 0.3 },
	Elderly = { Scale = 0.93, Outfits = { "ElderlyCardigan", "AdultWoolCoat" }, Headgear = { "FlatCapTweed", "NoneHeadgear", "GreyEarmuffs", "TouristUshanka" }, Back = { "NoneBack" }, Held = { "WalkingCane" }, StrollerChance = 0 },
	Tourist = { Scale = 1.0, Outfits = { "TouristParka" }, Headgear = { "TouristUshanka", "WinterBeanie", "NoneHeadgear" }, Back = { "HolidayShoppingBags", "CampusBackpack" }, Held = { "TouristCamera" }, StrollerChance = 0 },
	Cop = { Scale = 1.02, Outfits = { "IronhavenPDUniform" }, Headgear = { "IronhavenPatrolCap" }, Back = { "NoneBack" }, Held = { "HotCoffeeCup", "NoneHeld" }, StrollerChance = 0 },
	Nurse = { Scale = 0.98, Outfits = { "NurseScrubs" }, Headgear = { "NurseCapWhite", "NoneHeadgear" }, Back = { "NoneBack" }, Held = { "HotCoffeeCup", "NoneHeld" }, StrollerChance = 0 },
	Student = { Scale = 0.97, Outfits = { "StudentVarsity", "TeenStripeHoodie" }, Headgear = { "NoneHeadgear", "PurpleBeanie", "NoneHeadgear", "WinterBeanie" }, Back = { "CampusBackpack", "SchoolBackpack" }, Held = { "HotCoffeeCup", "NoneHeld" }, StrollerChance = 0 },
	ConstructionWorker = { Scale = 1.04, Outfits = { "ConstructionHiVis" }, Headgear = { "HardHatYellow" }, Back = { "WreckingToolPack", "NoneBack" }, Held = { "NeonWrench", "HotCoffeeCup" }, StrollerChance = 0 },
	Santa = { Scale = 1.06, Outfits = { "SantaSuit" }, Headgear = { "SantaHat" }, Back = { "SantaGiftSack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Elf = { Scale = 0.8, Outfits = { "ElfTunic" }, Headgear = { "ElfHat" }, Back = { "HolidayShoppingBags", "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	DJ = { Scale = 1.0, Outfits = { "DJBomber" }, Headgear = { "DJHeadphones" }, Back = { "BoomboxSpeaker", "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Shopper = { Scale = 1.0, Outfits = { "AdultWoolCoat", "KidPufferJacket", "TouristParka" }, Headgear = { "NoneHeadgear", "WinterBeanie", "GreyEarmuffs", "NoneHeadgear" }, Back = { "HolidayShoppingBags" }, Held = { "NoneHeld", "HotCoffeeCup" }, StrollerChance = 0.25 },
	Businessman = { Scale = 1.0, Outfits = { "AdultWoolCoat" }, Headgear = { "NoneHeadgear", "FlatCapTweed", "NoneHeadgear", "WinterBeanie" }, Back = { "NoneBack", "CampusBackpack" }, Held = { "HotCoffeeCup" }, StrollerChance = 0 },
	Chef = { Scale = 1.0, Outfits = { "NurseScrubs" }, Headgear = { "NurseCapWhite" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
}

-- Cohesive cold-city winter palette (muted navy, burgundy, olive, charcoal, mustard, camel - zero neon toys)
local WINTER_COAT_PALETTE = {
	Color3.fromRGB(36, 48, 70), -- Deep navy
	Color3.fromRGB(108, 38, 48), -- Heritage burgundy
	Color3.fromRGB(64, 78, 56), -- Olive drab
	Color3.fromRGB(50, 54, 62), -- Charcoal wool
	Color3.fromRGB(154, 124, 88), -- Camel overcoat
	Color3.fromRGB(62, 82, 108), -- Steel slate
	Color3.fromRGB(76, 56, 46), -- Espresso brown
	Color3.fromRGB(40, 70, 56), -- Forest pine
	Color3.fromRGB(134, 64, 46), -- Muted rust
}

local WINTER_SCARF_PALETTE = {
	Color3.fromRGB(212, 204, 188), -- Oatmeal cream
	Color3.fromRGB(184, 140, 52), -- Mustard gold
	Color3.fromRGB(132, 42, 50), -- Deep burgundy
	Color3.fromRGB(142, 148, 158), -- Heather grey
	Color3.fromRGB(56, 102, 110), -- Dusty teal
	Color3.fromRGB(92, 108, 84), -- Sage olive
	Color3.fromRGB(166, 134, 96), -- Warm camel
}

local WINTER_PANT_PALETTE = {
	Color3.fromRGB(40, 44, 52), -- Charcoal trouser
	Color3.fromRGB(36, 46, 64), -- Dark denim
	Color3.fromRGB(70, 56, 46), -- Corduroy brown
	Color3.fromRGB(52, 56, 64), -- Slate wool
}

local WINTER_BOOT_PALETTE = {
	Color3.fromRGB(52, 38, 30), -- Dark espresso leather
	Color3.fromRGB(38, 40, 44), -- Matte charcoal leather
	Color3.fromRGB(88, 58, 36), -- Cognac workboot
	Color3.fromRGB(106, 82, 58), -- Nubuck tan boot
}

local WINTER_HAT_PALETTE = {
	Color3.fromRGB(42, 52, 68), -- Navy knit
	Color3.fromRGB(118, 40, 48), -- Burgundy knit
	Color3.fromRGB(68, 82, 60), -- Olive knit
	Color3.fromRGB(58, 60, 66), -- Charcoal knit
	Color3.fromRGB(178, 136, 52), -- Mustard knit
	Color3.fromRGB(186, 178, 164), -- Oatmeal knit
	Color3.fromRGB(122, 92, 68), -- Chestnut knit
}

local WINTER_PACK_PALETTE = {
	Color3.fromRGB(56, 64, 78), -- Canvas slate
	Color3.fromRGB(74, 82, 62), -- Olive canvas
	Color3.fromRGB(104, 62, 44), -- Saddle leather
	Color3.fromRGB(86, 42, 48), -- Burgundy pack
}

-- Outfits that receive deterministic per-NPC muted winter coat recolors (uniforms/festive roles keep signature identity)
local RECOLORABLE_OUTFITS: { [string]: boolean } = {
	KidPufferJacket = true,
	TeenStripeHoodie = true,
	AdultWoolCoat = true,
	ElderlyCardigan = true,
	TouristParka = true,
	StudentVarsity = true,
}

-- Roles the shared catalog colors differently (chef = white jacket, dark trousers)
local ROLE_COLOR_OVERRIDES: { [string]: { Primary: Color3?, Accent: Color3?, Secondary: Color3? } } = {
	Chef = { Primary = Color3.fromRGB(228, 230, 234), Accent = Color3.fromRGB(158, 40, 46), Secondary = Color3.fromRGB(44, 48, 56) },
	Businessman = { Primary = Color3.fromRGB(36, 46, 64), Accent = Color3.fromRGB(134, 42, 48), Secondary = Color3.fromRGB(28, 34, 46) },
	ConstructionWorker = { Primary = Color3.fromRGB(204, 112, 34), Accent = Color3.fromRGB(194, 206, 112), Secondary = Color3.fromRGB(50, 54, 62) },
	DJ = { Primary = Color3.fromRGB(34, 36, 44), Accent = Color3.fromRGB(142, 72, 134), Secondary = Color3.fromRGB(44, 46, 54) },
}

local NATURAL_HAIR_PALETTE = {
	Color3.fromRGB(54, 36, 24), -- Dark espresso brown
	Color3.fromRGB(82, 52, 34), -- Warm walnut brown
	Color3.fromRGB(122, 58, 36), -- Rich chestnut auburn
	Color3.fromRGB(32, 30, 34), -- Soft charcoal black
	Color3.fromRGB(158, 118, 68), -- Sandy honey blonde
	Color3.fromRGB(98, 66, 44), -- Medium cocoa brown
}

local HAIR_STYLES_ALL = { "DadParted", "MomWavy", "KidTousled", "ShortClean" }

local ROLE_HAIR_STYLES: { [string]: { string } } = {
	Kid = { "KidTousled", "ShortClean", "MomWavy" },
	Elf = { "KidTousled", "ShortClean" },
	Teen = { "KidTousled", "MomWavy", "DadParted", "ShortClean" },
	Student = { "DadParted", "MomWavy", "KidTousled", "ShortClean" },
	Nurse = { "MomWavy", "ShortClean", "DadParted" },
	Businessman = { "DadParted", "ShortClean", "MomWavy" },
	Elderly = { "DadParted", "ShortClean", "MomWavy" },
	Shopper = { "MomWavy", "DadParted", "ShortClean", "KidTousled" },
	Adult = HAIR_STYLES_ALL,
	Tourist = HAIR_STYLES_ALL,
}

local UNIFORM_COLLAR_ROLES: { [string]: boolean } = {
	Cop = true,
	Nurse = true,
	ConstructionWorker = true,
	Chef = true,
	Santa = true,
}

local COZY_INDOOR_SWEATER_PALETTE = {
	Color3.fromRGB(58, 132, 224), -- Warm cobalt blue
	Color3.fromRGB(46, 184, 142), -- Coral-emerald cardigan
	Color3.fromRGB(236, 72, 64), -- Hero crimson-red
	Color3.fromRGB(238, 164, 52), -- Marigold knit
	Color3.fromRGB(118, 96, 214), -- Cozy periwinkle
}

local COZY_INDOOR_PANT_PALETTE = {
	Color3.fromRGB(168, 146, 114), -- Warm khaki
	Color3.fromRGB(228, 218, 202), -- Cream slacks
	Color3.fromRGB(54, 96, 168), -- Classic blue denim
	Color3.fromRGB(72, 82, 98), -- Soft slate chinos
}

local okLeather, leatherMat = pcall(function()
	return (Enum.Material :: any).Leather
end)
local BOOT_LEATHER_MAT: Enum.Material = if okLeather and typeof(leatherMat) == "EnumItem" then leatherMat else Enum.Material.SmoothPlastic

local function pick<T>(rng: Random, list: { T }): T
	return list[rng:NextInteger(1, #list)]
end

local function makeRigPart(
	parent: Instance,
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = false
	p.Massless = true
	p.Anchored = false
	if shape then
		if shape == Enum.PartType.Ball and (math.abs(size.X - size.Y) > 0.001 or math.abs(size.Y - size.Z) > 0.001) then
			p.Shape = Enum.PartType.Block
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = p
		else
			p.Shape = shape
		end
	end
	p.Parent = parent
	return p
end

local function weldToRoot(root: BasePart, child: BasePart, offset: CFrame): Weld
	child.CFrame = root.CFrame * offset
	local w = Instance.new("Weld")
	w.Name = child.Name .. "_Weld"
	w.Part0 = root
	w.Part1 = child
	w.C0 = offset
	w.C1 = CFrame.identity
	w.Parent = child
	return w
end

local function makeCosmeticPart(
	parent: Instance,
	target: BasePart,
	name: string,
	size: Vector3,
	color: Color3,
	offset: CFrame,
	shape: Enum.PartType?
): Part
	local p = makeRigPart(parent, name, size, color, Enum.Material.SmoothPlastic, shape)
	p.Reflectance = 0
	p.CastShadow = false
	p.CanQuery = false
	p.CanTouch = false
	p:SetAttribute("AvatarCustomAccessory", true)
	weldToRoot(target, p, offset)
	return p
end

-- Sculpted 3D SmoothPlastic hair styles so family members and NoneHeadgear citizens never look bald.
-- Head local front face is -Z (Head.CFrame.LookVector = -Z in Roblox R15), +Z is back of head.
local function attachSculpted3DHair(
	container: Instance,
	head: BasePart,
	s: number,
	hairColor: Color3,
	hairStyle: string
)
	local highlightHair = hairColor:Lerp(Color3.fromRGB(255, 236, 214), 0.10)
	local deepHair = hairColor:Lerp(Color3.fromRGB(16, 12, 10), 0.18)

	-- Rounded top & upper-back crown cap fitting cleanly over the 1.25*s head cylinder/dome
	makeCosmeticPart(
		container,
		head,
		"HairCrownCap",
		Vector3.new(1.32 * s, 0.56 * s, 1.34 * s),
		hairColor,
		CFrame.new(0, 0.42 * s, 0.04 * s),
		Enum.PartType.Ball
	)
	makeCosmeticPart(
		container,
		head,
		"HairBackNape",
		Vector3.new(1.24 * s, 0.68 * s, 0.46 * s),
		deepHair,
		CFrame.new(0, 0.06 * s, 0.47 * s) * CFrame.Angles(math.rad(8), 0, 0),
		Enum.PartType.Ball
	)

	if hairStyle == "MomWavy" then
		-- Auburn/chestnut wavy side-parted bangs + shoulder-length wavy locks framing face
		makeCosmeticPart(
			container,
			head,
			"HairFrontBangL",
			Vector3.new(0.68 * s, 0.24 * s, 0.34 * s),
			highlightHair,
			CFrame.new(-0.22 * s, 0.44 * s, -0.50 * s) * CFrame.Angles(math.rad(10), math.rad(10), math.rad(11)),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"HairFrontBangR",
			Vector3.new(0.56 * s, 0.22 * s, 0.32 * s),
			hairColor,
			CFrame.new(0.26 * s, 0.45 * s, -0.49 * s) * CFrame.Angles(math.rad(10), math.rad(-12), math.rad(-10)),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			makeCosmeticPart(
				container,
				head,
				"HairWaveUpper_" .. sideTag,
				Vector3.new(0.34 * s, 0.78 * s, 0.76 * s),
				hairColor,
				CFrame.new(sx * 0.56 * s, 0.02 * s, 0.05 * s) * CFrame.Angles(0, 0, math.rad(-sx * 8)),
				Enum.PartType.Ball
			)
			makeCosmeticPart(
				container,
				head,
				"HairWaveShoulder_" .. sideTag,
				Vector3.new(0.32 * s, 0.66 * s, 0.52 * s),
				highlightHair,
				CFrame.new(sx * 0.55 * s, -0.46 * s, -0.06 * s) * CFrame.Angles(math.rad(-10), 0, math.rad(sx * 10)),
				Enum.PartType.Ball
			)
		end
		makeCosmeticPart(
			container,
			head,
			"HairWaveBackCascade",
			Vector3.new(1.22 * s, 0.88 * s, 0.44 * s),
			deepHair,
			CFrame.new(0, -0.26 * s, 0.52 * s) * CFrame.Angles(math.rad(-6), 0, 0),
			Enum.PartType.Ball
		)
	elseif hairStyle == "KidTousled" then
		-- Tousled dark-brown 3D kid hair with playful front tufts & temple locks
		makeCosmeticPart(
			container,
			head,
			"HairKidTuftCenter",
			Vector3.new(0.46 * s, 0.26 * s, 0.44 * s),
			highlightHair,
			CFrame.new(-0.04 * s, 0.56 * s, -0.48 * s) * CFrame.Angles(math.rad(-18), math.rad(8), math.rad(10)),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"HairKidTuftLeft",
			Vector3.new(0.44 * s, 0.22 * s, 0.38 * s),
			hairColor,
			CFrame.new(-0.32 * s, 0.48 * s, -0.46 * s) * CFrame.Angles(math.rad(-12), math.rad(18), math.rad(18)),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"HairKidTuftRight",
			Vector3.new(0.42 * s, 0.22 * s, 0.36 * s),
			hairColor,
			CFrame.new(0.30 * s, 0.49 * s, -0.45 * s) * CFrame.Angles(math.rad(-10), math.rad(-16), math.rad(-15)),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"HairKidCrownSpike",
			Vector3.new(0.52 * s, 0.24 * s, 0.56 * s),
			highlightHair,
			CFrame.new(0.08 * s, 0.66 * s, -0.06 * s) * CFrame.Angles(math.rad(12), 0, math.rad(-14)),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "HairKidSideL" else "HairKidSideR",
				Vector3.new(0.24 * s, 0.46 * s, 0.58 * s),
				hairColor,
				CFrame.new(sx * 0.56 * s, 0.16 * s, 0.02 * s),
				Enum.PartType.Ball
			)
		end
	elseif hairStyle == "DadParted" then
		-- Sculpted dark-brown parted quiff + neat temple sweeps + sideburns
		makeCosmeticPart(
			container,
			head,
			"HairDadQuiffMain",
			Vector3.new(0.82 * s, 0.26 * s, 0.44 * s),
			highlightHair,
			CFrame.new(0.10 * s, 0.52 * s, -0.47 * s) * CFrame.Angles(math.rad(-10), math.rad(-8), math.rad(-7)),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"HairDadPartSide",
			Vector3.new(0.42 * s, 0.20 * s, 0.36 * s),
			hairColor,
			CFrame.new(-0.36 * s, 0.46 * s, -0.44 * s) * CFrame.Angles(math.rad(8), math.rad(14), math.rad(14)),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			makeCosmeticPart(
				container,
				head,
				"HairDadTemple_" .. sideTag,
				Vector3.new(0.22 * s, 0.48 * s, 0.64 * s),
				hairColor,
				CFrame.new(sx * 0.57 * s, 0.20 * s, 0.04 * s),
				Enum.PartType.Ball
			)
			makeCosmeticPart(
				container,
				head,
				"HairDadSideburn_" .. sideTag,
				Vector3.new(0.12 * s, 0.32 * s, 0.18 * s),
				deepHair,
				CFrame.new(sx * 0.58 * s, -0.02 * s, -0.22 * s)
			)
		end
	else
		-- Clean sculpted everyday citizen hair fringe + temple sides
		makeCosmeticPart(
			container,
			head,
			"HairCitizenFringe",
			Vector3.new(0.96 * s, 0.22 * s, 0.38 * s),
			highlightHair,
			CFrame.new(0.04 * s, 0.47 * s, -0.46 * s) * CFrame.Angles(math.rad(6), 0, math.rad(-4)),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "HairCitizenSideL" else "HairCitizenSideR",
				Vector3.new(0.22 * s, 0.46 * s, 0.60 * s),
				hairColor,
				CFrame.new(sx * 0.56 * s, 0.18 * s, 0.04 * s),
				Enum.PartType.Ball
			)
		end
	end
end

-- Expressive 3D sculpted eyes, catchlights, eyebrows, nose & warm smile on Head front face (-Z = LookVector)
local function attachExpressive3DFace(
	container: Instance,
	head: BasePart,
	s: number,
	skinColor: Color3,
	browColor: Color3,
	preset: string
)
	local existingDecal = head:FindFirstChildOfClass("Decal")
	if existingDecal then
		existingDecal:Destroy()
	end

	local isKid = (preset == "KidLeo")
	local isMom = (preset == "Mom")
	local eyeScale = if isKid then 1.18 else 1.0
	local eyeX = (if isKid then 0.20 else 0.21) * s
	local eyeY = (if isKid then 0.05 else 0.08) * s
	local irisCol = if isMom
		then Color3.fromRGB(44, 92, 74)
		elseif isKid then Color3.fromRGB(48, 86, 142)
		else Color3.fromRGB(58, 42, 30)

	for _, sx in ipairs({ -1, 1 }) do
		local sideTag = if sx < 0 then "L" else "R"
		-- Crisp white sclera backing
		makeCosmeticPart(
			container,
			head,
			"FaceEyeSclera_" .. sideTag,
			Vector3.new(0.16 * eyeScale * s, 0.19 * eyeScale * s, 0.08 * s),
			Color3.fromRGB(248, 250, 255),
			CFrame.new(sx * eyeX, eyeY, -0.585 * s),
			Enum.PartType.Ball
		)
		-- Colored iris + dark pupil core
		makeCosmeticPart(
			container,
			head,
			"FaceEyeIris_" .. sideTag,
			Vector3.new(0.115 * eyeScale * s, 0.145 * eyeScale * s, 0.07 * s),
			irisCol,
			CFrame.new(sx * (eyeX * 0.96), eyeY, -0.608 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"FaceEyePupil_" .. sideTag,
			Vector3.new(0.075 * eyeScale * s, 0.095 * eyeScale * s, 0.06 * s),
			Color3.fromRGB(18, 20, 26),
			CFrame.new(sx * (eyeX * 0.95), eyeY, -0.622 * s),
			Enum.PartType.Ball
		)
		-- Bright white eye catchlight dot
		makeCosmeticPart(
			container,
			head,
			"FaceEyeSparkle_" .. sideTag,
			Vector3.new(0.042 * eyeScale * s, 0.042 * eyeScale * s, 0.05 * s),
			Color3.fromRGB(255, 255, 255),
			CFrame.new(sx * eyeX - 0.024 * s, eyeY + 0.036 * s, -0.634 * s),
			Enum.PartType.Ball
		)
		-- Expressive 3D eyebrow
		local browTilt = if isMom then (sx * 7) elseif isKid then (sx * 5) else (sx * 3)
		makeCosmeticPart(
			container,
			head,
			"FaceEyebrow_" .. sideTag,
			Vector3.new(0.21 * s, (if isMom then 0.048 else 0.062) * s, 0.08 * s),
			browColor:Lerp(Color3.fromRGB(20, 14, 10), 0.15),
			CFrame.new(sx * (eyeX * 1.02), eyeY + 0.165 * eyeScale * s, -0.585 * s)
				* CFrame.Angles(0, math.rad(-sx * 12), math.rad(browTilt))
		)
		if isMom or isKid then
			makeCosmeticPart(
				container,
				head,
				"FaceRosyCheek_" .. sideTag,
				Vector3.new(0.13 * s, 0.075 * s, 0.06 * s),
				skinColor:Lerp(Color3.fromRGB(238, 122, 118), 0.36),
				CFrame.new(sx * 0.31 * s, eyeY - 0.13 * s, -0.555 * s) * CFrame.Angles(0, math.rad(-sx * 18), 0),
				Enum.PartType.Ball
			)
		end
	end

	-- Subtle sculpted 3D nose button
	makeCosmeticPart(
		container,
		head,
		"FaceNose",
		Vector3.new(0.095 * s, 0.11 * s, 0.10 * s),
		skinColor:Lerp(Color3.fromRGB(196, 126, 94), 0.22),
		CFrame.new(0, eyeY - 0.10 * s, -0.618 * s),
		Enum.PartType.Ball
	)

	-- Warm 3-segment curved 3D smile
	local smileCol = if isMom
		then Color3.fromRGB(196, 86, 84)
		else Color3.fromRGB(154, 72, 64)
	local smileY = eyeY - (if isKid then 0.24 else 0.25) * s
	makeCosmeticPart(
		container,
		head,
		"FaceSmileCenter",
		Vector3.new((if isKid then 0.20 else 0.18) * s, 0.052 * s, 0.075 * s),
		smileCol,
		CFrame.new(0, smileY, -0.602 * s)
	)
	for _, sx in ipairs({ -1, 1 }) do
		makeCosmeticPart(
			container,
			head,
			if sx < 0 then "FaceSmileCornerL" else "FaceSmileCornerR",
			Vector3.new(0.095 * s, 0.048 * s, 0.075 * s),
			smileCol,
			CFrame.new(sx * 0.115 * s, smileY + 0.024 * s, -0.592 * s)
				* CFrame.Angles(0, math.rad(-sx * 12), math.rad(sx * 24))
		)
	end
end

function NPCAppearanceFactory.GetRoleForIndex(idx: number): string
	local roles = NPCAppearanceFactory.Roles
	return roles[((idx - 1) % #roles) + 1]
end

-- Builds a stroller prop pushed in front of the NPC (welded to the root)
local function attachStroller(model: Model, root: BasePart, s: number, rng: Random)
	local frameColor = Color3.fromRGB(44, 48, 56)
	local fabric = pick(rng, { Color3.fromRGB(48, 66, 98), Color3.fromRGB(118, 42, 52), Color3.fromRGB(46, 78, 60), Color3.fromRGB(122, 98, 72) })
	local frontZ = -(1.3 * s)
	local baseY = -(2.1 * s)
	local function add(name: string, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?)
		local p = makeRigPart(model, name, size, color, material, shape)
		p:SetAttribute("AvatarCustomAccessory", true)
		weldToRoot(root, p, offset)
	end
	add("StrollerHandle", Vector3.new(1.4 * s, 0.12 * s, 0.12 * s), CFrame.new(0, -0.3 * s, frontZ + 0.2 * s), frameColor, Enum.Material.Metal)
	for _, sx in ipairs({ -1, 1 }) do
		add("StrollerFrame", Vector3.new(0.1 * s, 2.0 * s, 0.1 * s), CFrame.new(sx * 0.65 * s, -1.25 * s, frontZ - 0.3 * s) * CFrame.Angles(math.rad(25), 0, 0), frameColor, Enum.Material.Metal)
		for _, sz in ipairs({ -0.6, 0.6 }) do
			add("StrollerWheel", Vector3.new(0.18 * s, 0.6 * s, 0.6 * s), CFrame.new(sx * 0.7 * s, baseY - 0.3 * s, frontZ - 0.9 * s + sz * s), Color3.fromRGB(36, 39, 44), Enum.Material.Plastic, Enum.PartType.Cylinder)
		end
	end
	add("StrollerSeat", Vector3.new(1.2 * s, 0.9 * s, 1.3 * s), CFrame.new(0, baseY + 0.4 * s, frontZ - 0.9 * s), fabric, Enum.Material.Fabric)
	add("StrollerHood", Vector3.new(1.3 * s, 0.7 * s, 0.7 * s), CFrame.new(0, baseY + 1.2 * s, frontZ - 1.3 * s), fabric, Enum.Material.Fabric)
	add("StrollerBaby", Vector3.new(0.6 * s, 0.6 * s, 0.6 * s), CFrame.new(0, baseY + 1.1 * s, frontZ - 0.75 * s), Color3.fromRGB(245, 205, 174), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	add("StrollerBlanket", Vector3.new(1.1 * s, 0.2 * s, 1.0 * s), CFrame.new(0, baseY + 0.9 * s, frontZ - 0.75 * s), Color3.fromRGB(224, 216, 202), Enum.Material.Fabric)
end

function NPCAppearanceFactory.Build(spec: BuildSpec?): NPCRig
	local sp: BuildSpec = spec or {}
	local seed = sp.Seed or math.random(1, 1_000_000)
	local rng = Random.new(seed)
	local role = sp.Role or pick(rng, NPCAppearanceFactory.Roles)
	local roleSpec = ROLE_SPECS[role] or ROLE_SPECS.Adult
	local s = math.clamp(sp.Scale or (roleSpec.Scale * (0.96 + rng:NextNumber() * 0.08)), 0.6, 1.3)

	local indoorCozy = (sp.IndoorCozyStyle == true)
	local clothMat = if indoorCozy then Enum.Material.SmoothPlastic else Enum.Material.Fabric

	local loadout: AvatarCatalog.AvatarLoadout = {
		Outfit = pick(rng, roleSpec.Outfits),
		Headgear = if indoorCozy then "NoneHeadgear" else pick(rng, roleSpec.Headgear),
		BackAccessory = if indoorCozy then "NoneBack" else pick(rng, roleSpec.Back),
		HeldGear = if indoorCozy then "NoneHeld" else pick(rng, roleSpec.Held),
		AuraTrail = "NoneAura",
		SkinTone = pick(rng, SKIN_TONES),
	}

	local model = Instance.new("Model")
	model.Name = sp.Name or ("Citizen_" .. role)
	model:SetAttribute("NPCRole", role)
	model:SetAttribute("NPCSeed", seed)
	model:SetAttribute("NPCScale", s)

	local skinItem = AvatarCatalog.Items[loadout.SkinTone] or AvatarCatalog.Items.SkinWarmTan
	local skin = skinItem.PrimaryColor
	local baseCloth = sp.ShirtColor or (if indoorCozy then pick(rng, COZY_INDOOR_SWEATER_PALETTE) else Color3.fromRGB(70, 74, 86))

	-- Root = upper torso (anchored; the AI moves this part)
	local root = makeRigPart(model, "Torso", Vector3.new(1.64 * s, 1.35 * s, 0.92 * s), baseCloth, clothMat)
	root.Anchored = if sp.Anchored == nil then true else sp.Anchored
	root.CFrame = sp.CFrame or CFrame.new(0, 2.9 * s, 0)
	model.PrimaryPart = root

	-- R15-style named limbs with natural human torso/waist taper so clothing drapes realistically
	local lowerTorso = makeRigPart(model, "LowerTorso", Vector3.new(1.48 * s, 0.76 * s, 0.86 * s), baseCloth, clothMat)
	weldToRoot(root, lowerTorso, CFrame.new(0, -1.05 * s, 0))

	local head = makeRigPart(model, "Head", Vector3.new(1.2 * s, 1.2 * s, 1.2 * s), skin, Enum.Material.SmoothPlastic)
	local headMesh = Instance.new("SpecialMesh")
	headMesh.MeshType = Enum.MeshType.Head
	headMesh.Scale = Vector3.new(1.94, 0.97, 0.97)
	headMesh.Parent = head
	weldToRoot(root, head, CFrame.new(0, 1.3 * s, 0))
	local neck = makeRigPart(
		model,
		"Neck",
		Vector3.new(0.36 * s, 0.46 * s, 0.46 * s),
		skin,
		Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder
	)
	weldToRoot(root, neck, CFrame.new(0, 0.74 * s, 0) * CFrame.Angles(0, 0, math.rad(90)))

	local armLength = 1.80 * s
	local armSize = Vector3.new(0.58 * s, armLength, 0.58 * s)
	local leftShoulderC0 = CFrame.new(-1.10 * s, 0.55 * s, 0)
	local rightShoulderC0 = CFrame.new(1.10 * s, 0.55 * s, 0)
	local leftArmRest = leftShoulderC0 * CFrame.new(0, -armLength * 0.5, 0)
	local rightArmRest = rightShoulderC0 * CFrame.new(0, -armLength * 0.5, 0)

	-- Rounded shoulder caps on the torso so swung/raised arms stay visually socketed at all angles
	for _, sx in ipairs({ -1, 1 }) do
		local shoulderCap = makeRigPart(
			model,
			if sx < 0 then "LeftShoulderCap" else "RightShoulderCap",
			Vector3.new(0.60 * s, 0.54 * s, 0.62 * s),
			baseCloth,
			clothMat,
			Enum.PartType.Ball
		)
		weldToRoot(root, shoulderCap, CFrame.new(sx * 1.00 * s, 0.48 * s, 0))
	end

	local leftArm = makeRigPart(model, "LeftUpperArm", armSize, baseCloth, clothMat)
	local rightArm = makeRigPart(model, "RightUpperArm", armSize, baseCloth, clothMat)
	leftArm:SetAttribute("JointC0", leftShoulderC0)
	leftArm:SetAttribute("LimbLength", armLength)
	rightArm:SetAttribute("JointC0", rightShoulderC0)
	rightArm:SetAttribute("LimbLength", armLength)
	local leftArmWeld = weldToRoot(root, leftArm, leftArmRest)
	local rightArmWeld = weldToRoot(root, rightArm, rightArmRest)

	-- Subtle wrist cuffs + articulated hands (held gear attaches to RightHand)
	local cuffColor = Color3.fromRGB(48, 52, 62)
	local leftCuff = makeRigPart(model, "LeftHandCuff", Vector3.new(0.64 * s, 0.18 * s, 0.64 * s), cuffColor, clothMat)
	weldToRoot(leftArm, leftCuff, CFrame.new(0, -armLength * 0.5 + 0.08 * s, 0))
	local rightCuff = makeRigPart(model, "RightHandCuff", Vector3.new(0.64 * s, 0.18 * s, 0.64 * s), cuffColor, clothMat)
	weldToRoot(rightArm, rightCuff, CFrame.new(0, -armLength * 0.5 + 0.08 * s, 0))

	local leftHand = makeRigPart(model, "LeftHand", Vector3.new(0.52 * s, 0.40 * s, 0.52 * s), skin, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	weldToRoot(leftArm, leftHand, CFrame.new(0, -(armLength * 0.5 + 0.15 * s), 0))
	local rightHand = makeRigPart(model, "RightHand", Vector3.new(0.52 * s, 0.40 * s, 0.52 * s), skin, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	weldToRoot(rightArm, rightHand, CFrame.new(0, -(armLength * 0.5 + 0.15 * s), 0))

	local legLength = 1.9 * s
	local legSize = Vector3.new(0.68 * s, legLength, 0.68 * s)
	local leftHipC0 = CFrame.new(-0.41 * s, -1.40 * s, 0)
	local rightHipC0 = CFrame.new(0.41 * s, -1.40 * s, 0)
	local leftLegRest = leftHipC0 * CFrame.new(0, -legLength * 0.5, 0) -- (-0.42*s, -2.35*s, 0)
	local rightLegRest = rightHipC0 * CFrame.new(0, -legLength * 0.5, 0) -- (0.42*s, -2.35*s, 0)
	local leftLeg = makeRigPart(model, "LeftLowerLeg", legSize, baseCloth, clothMat)
	local rightLeg = makeRigPart(model, "RightLowerLeg", legSize, baseCloth, clothMat)
	leftLeg:SetAttribute("JointC0", leftHipC0)
	leftLeg:SetAttribute("LimbLength", legLength)
	rightLeg:SetAttribute("JointC0", rightHipC0)
	rightLeg:SetAttribute("LimbLength", legLength)
	local leftLegWeld = weldToRoot(root, leftLeg, leftLegRest)
	local rightLegWeld = weldToRoot(root, rightLeg, rightLegRest)

	-- Subtle articulated knee caps + leather winter boots with matte sole contrast (sole stays at exact -3.57 * s)
	local shoeColor = pick(rng, WINTER_BOOT_PALETTE)
	local soleColor = Color3.fromRGB(26, 28, 32)
	for _, legEntry in ipairs({
		{ Leg = leftLeg, Prefix = "Left" },
		{ Leg = rightLeg, Prefix = "Right" },
	}) do
		local kneeCap = makeRigPart(
			model,
			legEntry.Prefix .. "KneeCap",
			Vector3.new(0.68 * s, 0.34 * s, 0.22 * s),
			baseCloth:Lerp(Color3.fromRGB(20, 22, 28), 0.18),
			Enum.Material.Fabric
		)
		weldToRoot(legEntry.Leg, kneeCap, CFrame.new(0, 0.06 * s, -0.30 * s))

		local foot = makeRigPart(model, legEntry.Prefix .. "Foot", Vector3.new(0.76 * s, 0.34 * s, 1.05 * s), shoeColor, BOOT_LEATHER_MAT)
		foot.Reflectance = 0.04
		weldToRoot(legEntry.Leg, foot, CFrame.new(0, -1.05 * s, -0.12 * s))

		local toeCap = makeRigPart(
			model,
			legEntry.Prefix .. "ShoeToeCap",
			Vector3.new(0.74 * s, 0.26 * s, 0.42 * s),
			shoeColor,
			BOOT_LEATHER_MAT,
			Enum.PartType.Ball
		)
		toeCap.Reflectance = 0.04
		weldToRoot(foot, toeCap, CFrame.new(0, -0.03 * s, -0.42 * s))

		local sole = makeRigPart(model, legEntry.Prefix .. "ShoeSole", Vector3.new(0.78 * s, 0.08 * s, 1.08 * s), soleColor, Enum.Material.Plastic)
		weldToRoot(foot, sole, CFrame.new(0, -0.13 * s, 0))
	end

	-- Dress the rig with the shared clothing system using a local override table (NEVER mutating AvatarCatalog.Items)
	local itemOverrides: { [string]: AvatarCatalog.AvatarItem } = {}
	local hasOverrides = false
	local scarfAccent = pick(rng, WINTER_SCARF_PALETTE)
	local hatTone = pick(rng, WINTER_HAT_PALETTE)
	local packTone = pick(rng, WINTER_PACK_PALETTE)

	local baseOutfit = AvatarCatalog.Items[loadout.Outfit]
	if baseOutfit then
		if indoorCozy or sp.ShirtColor ~= nil or sp.PantsColor ~= nil then
			local clone = table.clone(baseOutfit)
			local chosenShirt = sp.ShirtColor or pick(rng, COZY_INDOOR_SWEATER_PALETTE)
			local chosenPants = sp.PantsColor or pick(rng, COZY_INDOOR_PANT_PALETTE)
			clone.PrimaryColor = chosenShirt
			clone.AccentColor = chosenShirt:Lerp(Color3.fromRGB(245, 240, 232), 0.35)
			clone.SecondaryColor = chosenPants
			itemOverrides[loadout.Outfit] = clone
			hasOverrides = true
		else
			local override = ROLE_COLOR_OVERRIDES[role]
			if override then
				local clone = table.clone(baseOutfit)
				clone.PrimaryColor = override.Primary or baseOutfit.PrimaryColor
				clone.AccentColor = if role == "Businessman" then scarfAccent else (override.Accent or baseOutfit.AccentColor)
				clone.SecondaryColor = override.Secondary or baseOutfit.SecondaryColor
				itemOverrides[loadout.Outfit] = clone
				hasOverrides = true
			elseif RECOLORABLE_OUTFITS[loadout.Outfit] then
				local clone = table.clone(baseOutfit)
				clone.PrimaryColor = pick(rng, WINTER_COAT_PALETTE)
				clone.AccentColor = scarfAccent
				clone.SecondaryColor = pick(rng, WINTER_PANT_PALETTE)
				itemOverrides[loadout.Outfit] = clone
				hasOverrides = true
			end
		end
	end

	-- Cohesive muted knit beanies, hardhats, backpacks & shopping bags (no neon toy clutter)
	local baseHead = AvatarCatalog.Items[loadout.Headgear]
	if baseHead then
		if loadout.Headgear == "WinterBeanie" or loadout.Headgear == "PurpleBeanie" then
			local clone = table.clone(baseHead)
			clone.PrimaryColor = hatTone
			clone.AccentColor = scarfAccent
			itemOverrides[loadout.Headgear] = clone
			hasOverrides = true
		elseif loadout.Headgear == "HardHatYellow" then
			local clone = table.clone(baseHead)
			clone.PrimaryColor = Color3.fromRGB(218, 166, 36)
			clone.AccentColor = Color3.fromRGB(162, 118, 22)
			itemOverrides[loadout.Headgear] = clone
			hasOverrides = true
		elseif loadout.Headgear == "DJHeadphones" then
			local clone = table.clone(baseHead)
			clone.PrimaryColor = Color3.fromRGB(36, 38, 46)
			clone.AccentColor = Color3.fromRGB(142, 72, 134)
			itemOverrides[loadout.Headgear] = clone
			hasOverrides = true
		end
	end

	local baseBack = AvatarCatalog.Items[loadout.BackAccessory]
	if baseBack then
		if loadout.BackAccessory == "SchoolBackpack" or loadout.BackAccessory == "CampusBackpack" then
			local clone = table.clone(baseBack)
			clone.PrimaryColor = packTone
			clone.AccentColor = scarfAccent
			itemOverrides[loadout.BackAccessory] = clone
			hasOverrides = true
		elseif loadout.BackAccessory == "HolidayShoppingBags" then
			local clone = table.clone(baseBack)
			clone.PrimaryColor = Color3.fromRGB(128, 38, 44)
			clone.AccentColor = Color3.fromRGB(178, 146, 78)
			itemOverrides[loadout.BackAccessory] = clone
			hasOverrides = true
		end
	end

	AvatarCatalog.ApplyLoadoutToCharacter(model, loadout, if hasOverrides then itemOverrides else nil)

	-- Match shoulder & knee caps + refine material contrast (leather boots, fabric packs, satin hardhat, zero neon backpack strips)
	local appliedOutfit = itemOverrides[loadout.Outfit] or AvatarCatalog.Items[loadout.Outfit]
	if appliedOutfit then
		local coatTint = appliedOutfit.PrimaryColor
		local pantTint = appliedOutfit.SecondaryColor or coatTint:Lerp(Color3.fromRGB(20, 24, 32), 0.35)
		for _, capName in ipairs({ "LeftShoulderCap", "RightShoulderCap" }) do
			local cap = model:FindFirstChild(capName)
			if cap and cap:IsA("BasePart") then
				cap.Color = coatTint
				cap.Material = clothMat
			end
		end
		for _, cuffName in ipairs({ "LeftHandCuff", "RightHandCuff" }) do
			local cuff = model:FindFirstChild(cuffName)
			if cuff and cuff:IsA("BasePart") then
				cuff.Color = appliedOutfit.AccentColor
				cuff.Material = clothMat
			end
		end
		for _, kneeName in ipairs({ "LeftKneeCap", "RightKneeCap" }) do
			local knee = model:FindFirstChild(kneeName)
			if knee and knee:IsA("BasePart") then
				knee.Color = pantTint:Lerp(Color3.fromRGB(16, 18, 24), 0.15)
				knee.Material = clothMat
			end
		end
	end

	local attachments = model:FindFirstChild("WODAvatarAttachments")
	if attachments then
		for _, d in ipairs(attachments:GetChildren()) do
			if d:IsA("BasePart") then
				if indoorCozy then
					if d.Name == "WinterScarf" or d.Name == "WinterScarfTail" or d.Name == "WinterGlove" then
						d:Destroy()
					else
						d.Material = Enum.Material.SmoothPlastic
						d.Reflectance = 0
					end
				elseif d.Name == "BackpackMain" or d.Name == "BackpackTrim" then
					d.Material = Enum.Material.Fabric
					d.Reflectance = 0
				elseif d.Name == "WinterBoot" then
					d.Color = shoeColor
					d.Material = BOOT_LEATHER_MAT
					d.Reflectance = 0.04
				elseif d.Name == "BootCuff" then
					d.Material = Enum.Material.Fabric
					d.Reflectance = 0
				elseif d.Name == "HiVisStripe" then
					d.Material = Enum.Material.SmoothPlastic
					d.Color = Color3.fromRGB(196, 206, 114)
					d.Reflectance = 0.18
				elseif d.Name == "EqualizerPrint" or d.Name == "EqualizerPrint2" or d.Name == "EqualizerPrint3" or d.Name == "HeadphoneGlowL" or d.Name == "HeadphoneGlowR" then
					d.Material = Enum.Material.SmoothPlastic
					d.Reflectance = 0.12
				elseif d.Name == "HatDome" or d.Name == "HatBrim" then
					if loadout.Headgear == "HardHatYellow" then
						d.Material = Enum.Material.SmoothPlastic
						d.Reflectance = 0.08
					end
				elseif d.Name == "GiftBag_1" or d.Name == "GiftBag_2" then
					d.Material = Enum.Material.Fabric
				end
			end
		end
	end

	-- Ensure every unhatted citizen (NoneHeadgear) & open-band headgear citizen gets sculpted 3D SmoothPlastic hair
	-- with deterministic varied styles ("DadParted", "MomWavy", "KidTousled", "ShortClean") so zero bald cue-ball heads walk the streets!
	local chosenHairCol = sp.HairColor or pick(rng, NATURAL_HAIR_PALETTE)
	local detailContainer: Instance = attachments or model
	local isUnhatted = (loadout.Headgear == "NoneHeadgear" or loadout.Headgear == "None" or loadout.Headgear == nil or loadout.Headgear == "")
	if isUnhatted then
		local stylePool = ROLE_HAIR_STYLES[role] or HAIR_STYLES_ALL
		local chosenHairStyle = sp.HairStyle or pick(rng, stylePool)
		attachSculpted3DHair(detailContainer, head, s, chosenHairCol, chosenHairStyle)
	elseif loadout.Headgear == "GreyEarmuffs" or loadout.Headgear == "DJHeadphones" then
		attachSculpted3DHair(detailContainer, head, s, chosenHairCol, sp.HairStyle or "ShortClean")
	end

	if indoorCozy then
		local browCol = sp.HairColor or chosenHairCol
		attachExpressive3DFace(detailContainer, head, s, skin, browCol, if role == "Kid" then "KidLeo" else "Dad")
	else
		-- Subtle 3D expressive eyebrows (LeftEyebrow, RightEyebrow) + 3D FaceMouth + winter coat collar/scarf wrap detail
		-- (+4 lightweight CastShadow=false, CanQuery=false parts on NearRigs so total pedestrian budget stays ~1,100-1,450 << 5,000!)
		local browTint = chosenHairCol:Lerp(Color3.fromRGB(20, 14, 10), 0.18)
		makeCosmeticPart(
			detailContainer,
			head,
			"LeftEyebrow",
			Vector3.new(0.20 * s, 0.052 * s, 0.074 * s),
			browTint,
			CFrame.new(-0.195 * s, 0.22 * s, -0.580 * s) * CFrame.Angles(0, math.rad(11), math.rad(-3))
		)
		makeCosmeticPart(
			detailContainer,
			head,
			"RightEyebrow",
			Vector3.new(0.20 * s, 0.052 * s, 0.074 * s),
			browTint,
			CFrame.new(0.195 * s, 0.22 * s, -0.580 * s) * CFrame.Angles(0, math.rad(-11), math.rad(3))
		)
		local calmMouthColor = skin:Lerp(Color3.fromRGB(142, 66, 58), 0.52)
		local faceMouth = makeCosmeticPart(
			detailContainer,
			head,
			"FaceMouth",
			Vector3.new(0.18 * s, 0.045 * s, 0.068 * s),
			calmMouthColor,
			CFrame.new(0, -0.205 * s, -0.582 * s)
		)
		faceMouth:SetAttribute("BaseMouthColor", calmMouthColor)

		local coatCol = if appliedOutfit then appliedOutfit.PrimaryColor else baseCloth
		local collarWrapCol = if UNIFORM_COLLAR_ROLES[role]
			then coatCol:Lerp(Color3.fromRGB(24, 28, 36), 0.28)
			else scarfAccent
		local collarWrap = makeCosmeticPart(
			detailContainer,
			root,
			"WinterCollarWrap",
			Vector3.new(1.16 * s, 0.28 * s, 1.06 * s),
			collarWrapCol,
			CFrame.new(0, 0.68 * s, 0.02 * s),
			Enum.PartType.Ball
		)
		collarWrap.Material = Enum.Material.Fabric
	end
	model:SetAttribute("EmotionalExpression", "Calm")

	-- Keep feet leather color unified even after ApplyLoadoutToCharacter recolored "*Foot" parts to trousers
	for _, footName in ipairs({ "LeftFoot", "RightFoot" }) do
		local foot = model:FindFirstChild(footName)
		if foot and foot:IsA("BasePart") then
			foot.Color = shoeColor
			foot.Material = BOOT_LEATHER_MAT
			foot.Reflectance = 0.04
		end
	end

	-- Briefcase prop in LeftHand for Businessman role (distinct urban commuter silhouette)
	if role == "Businessman" then
		local caseColor = pick(rng, { Color3.fromRGB(62, 42, 30), Color3.fromRGB(38, 40, 46) })
		local briefcase = makeRigPart(model, "BriefcaseBody", Vector3.new(0.28 * s, 0.92 * s, 1.18 * s), caseColor, BOOT_LEATHER_MAT)
		briefcase.Reflectance = 0.05
		briefcase:SetAttribute("AvatarCustomAccessory", true)
		weldToRoot(leftHand, briefcase, CFrame.new(-0.08 * s, -0.58 * s, -0.02 * s))
		local handle = makeRigPart(model, "BriefcaseHandle", Vector3.new(0.10 * s, 0.18 * s, 0.42 * s), Color3.fromRGB(168, 146, 98), Enum.Material.Metal)
		handle:SetAttribute("AvatarCustomAccessory", true)
		weldToRoot(briefcase, handle, CFrame.new(0, 0.50 * s, 0))
	end

	-- Stroller prop for some adults / shoppers
	local hasStroller = (not indoorCozy)
		and (sp.WithStroller == true or (sp.WithStroller == nil and rng:NextNumber() < roleSpec.StrollerChance))
	if hasStroller then
		attachStroller(model, root, s, rng)
	end

	-- Rig parts are massless & non-colliding; the root is anchored (or physics-driven if requested)
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and d ~= root then
			d.Anchored = false
			d.CanCollide = false
			d.Massless = true
		end
	end

	if sp.Parent then
		model.Parent = sp.Parent
	end

	return {
		Model = model,
		Root = root,
		Head = head,
		Role = role,
		Scale = s,
		GroundOffset = (2.35 + 1.05 + 0.17) * s, -- leg weld drop + foot weld drop + half foot height (sole)
		LeftArmWeld = leftArmWeld,
		RightArmWeld = rightArmWeld,
		LeftLegWeld = leftLegWeld,
		RightLegWeld = rightLegWeld,
		LeftArmRestC0 = leftArmRest,
		RightArmRestC0 = rightArmRest,
		LeftLegRestC0 = leftLegRest,
		RightLegRestC0 = rightLegRest,
		LeftShoulderC0 = leftShoulderC0,
		RightShoulderC0 = rightShoulderC0,
		LeftHipC0 = leftHipC0,
		RightHipC0 = rightHipC0,
		ArmLength = armLength,
		LegLength = legLength,
		Loadout = loadout,
		HasStroller = hasStroller,
	}
end

local function pivotLimbC0(jointOffset: CFrame, limbLength: number, pitch: number, yaw: number, roll: number): CFrame
	return jointOffset * CFrame.Angles(pitch, yaw, roll) * CFrame.new(0, -limbLength * 0.5, 0)
end

function NPCAppearanceFactory.SetWalkPose(rig: NPCRig, phase: number, amplitudeDeg: number?)
	local s = rig.Scale or 1.0
	local armLen = rig.ArmLength or (1.80 * s)
	local legLen = rig.LegLength or (1.90 * s)
	local leftShoulder = rig.LeftShoulderC0 or (rig.LeftArmRestC0 * CFrame.new(0, armLen * 0.5, 0))
	local rightShoulder = rig.RightShoulderC0 or (rig.RightArmRestC0 * CFrame.new(0, armLen * 0.5, 0))
	local leftHip = rig.LeftHipC0 or (rig.LeftLegRestC0 * CFrame.new(0, legLen * 0.5, 0))
	local rightHip = rig.RightHipC0 or (rig.RightLegRestC0 * CFrame.new(0, legLen * 0.5, 0))

	local swing = math.sin(phase) * math.rad(amplitudeDeg or 28)
	if rig.HasStroller then
		-- Hands stay planted on the stroller handle while rotating cleanly from the shoulder socket
		rig.LeftArmWeld.C0 = pivotLimbC0(leftShoulder, armLen, math.rad(35), 0, 0)
		rig.RightArmWeld.C0 = pivotLimbC0(rightShoulder, armLen, math.rad(35), 0, 0)
	else
		rig.LeftArmWeld.C0 = pivotLimbC0(leftShoulder, armLen, swing, 0, math.rad(-3))
		rig.RightArmWeld.C0 = pivotLimbC0(rightShoulder, armLen, -swing, 0, math.rad(3))
	end
	rig.LeftLegWeld.C0 = pivotLimbC0(leftHip, legLen, -swing, 0, 0)
	rig.RightLegWeld.C0 = pivotLimbC0(rightHip, legLen, swing, 0, 0)
end

function NPCAppearanceFactory.SetWavePose(rig: NPCRig, phase: number)
	local s = rig.Scale or 1.0
	local armLen = rig.ArmLength or (1.80 * s)
	local legLen = rig.LegLength or (1.90 * s)
	local leftShoulder = rig.LeftShoulderC0 or (rig.LeftArmRestC0 * CFrame.new(0, armLen * 0.5, 0))
	local rightShoulder = rig.RightShoulderC0 or (rig.RightArmRestC0 * CFrame.new(0, armLen * 0.5, 0))
	local leftHip = rig.LeftHipC0 or (rig.LeftLegRestC0 * CFrame.new(0, legLen * 0.5, 0))
	local rightHip = rig.RightHipC0 or (rig.RightLegRestC0 * CFrame.new(0, legLen * 0.5, 0))

	local wave = math.sin(phase * 1.4) * math.rad(28)
	rig.LeftArmWeld.C0 = pivotLimbC0(leftShoulder, armLen, math.rad(148) + wave * 0.35, 0, math.rad(-18) + wave * 0.65)
	rig.RightArmWeld.C0 = pivotLimbC0(rightShoulder, armLen, math.rad(148) - wave * 0.35, 0, math.rad(18) - wave * 0.65)
	rig.LeftLegWeld.C0 = pivotLimbC0(leftHip, legLen, 0, 0, 0)
	rig.RightLegWeld.C0 = pivotLimbC0(rightHip, legLen, 0, 0, 0)
end

-- Adjusts 3D eyebrow tilt & height (LeftEyebrow / RightEyebrow) and 3D mouth shape (FaceMouth)
-- across "Calm" | "Shock" | "Panic" | "Relief", safely no-oping when absent (e.g. FarRig LOD).
function NPCAppearanceFactory.ApplyEmotionalExpression(model: Model, mood: string)
	if typeof(model) ~= "Instance" or not model:IsA("Model") then
		return
	end
	local normalized = if mood == "Shock" or mood == "Panic" or mood == "Relief" then mood else "Calm"
	model:SetAttribute("EmotionalExpression", normalized)

	local searchRoot: Instance = model:FindFirstChild("NearRig") or model
	if searchRoot ~= model and searchRoot:IsA("Model") then
		searchRoot:SetAttribute("EmotionalExpression", normalized)
	end

	local attachFolder = searchRoot:FindFirstChild("WODAvatarAttachments")
		or searchRoot:FindFirstChild("WODFamilyCosmetics")

	local function findFacePart(primaryName: string, altName: string?): BasePart?
		if attachFolder then
			local direct = attachFolder:FindFirstChild(primaryName)
			if direct and direct:IsA("BasePart") then
				return direct
			end
			if altName then
				local altDirect = attachFolder:FindFirstChild(altName)
				if altDirect and altDirect:IsA("BasePart") then
					return altDirect
				end
			end
		end
		local deep = searchRoot:FindFirstChild(primaryName, true)
		if deep and deep:IsA("BasePart") then
			return deep
		end
		if altName then
			local deepAlt = searchRoot:FindFirstChild(altName, true)
			if deepAlt and deepAlt:IsA("BasePart") then
				return deepAlt
			end
		end
		return nil
	end

	local leftBrow = findFacePart("LeftEyebrow", "FaceEyebrow_L")
	local rightBrow = findFacePart("RightEyebrow", "FaceEyebrow_R")
	local mouth = findFacePart("FaceMouth", "FaceSmileCenter")
	if not leftBrow and not rightBrow and not mouth then
		return
	end

	local head = searchRoot:FindFirstChild("Head")
	local headScale = if head and head:IsA("BasePart") then (head.Size.Y / 1.2) else nil
	local s = tonumber(searchRoot:GetAttribute("NPCScale"))
		or tonumber(model:GetAttribute("NPCScale"))
		or headScale
		or 1.0

	local browY = 0.22 * s
	local leftRollDeg = -3.0
	local rightRollDeg = 3.0
	local browW = 0.20 * s
	local browH = 0.052 * s

	if normalized == "Shock" then
		browY = 0.30 * s
		leftRollDeg = 13.0
		rightRollDeg = -13.0
		browW = 0.21 * s
		browH = 0.058 * s
	elseif normalized == "Panic" then
		browY = 0.28 * s
		leftRollDeg = 22.0
		rightRollDeg = -22.0
		browW = 0.22 * s
		browH = 0.060 * s
	elseif normalized == "Relief" then
		browY = 0.25 * s
		leftRollDeg = 8.0
		rightRollDeg = -8.0
		browW = 0.20 * s
		browH = 0.050 * s
	end

	if leftBrow then
		leftBrow.Size = Vector3.new(browW, browH, 0.074 * s)
		local w = leftBrow:FindFirstChildOfClass("Weld")
		if w then
			w.C0 = CFrame.new(-0.195 * s, browY, -0.580 * s) * CFrame.Angles(0, math.rad(11), math.rad(leftRollDeg))
		end
	end
	if rightBrow then
		rightBrow.Size = Vector3.new(browW, browH, 0.074 * s)
		local w = rightBrow:FindFirstChildOfClass("Weld")
		if w then
			w.C0 = CFrame.new(0.195 * s, browY, -0.580 * s) * CFrame.Angles(0, math.rad(-11), math.rad(rightRollDeg))
		end
	end

	if mouth then
		local baseColAttr = mouth:GetAttribute("BaseMouthColor")
		local baseMouthCol: Color3 = if typeof(baseColAttr) == "Color3"
			then baseColAttr
			else Color3.fromRGB(154, 78, 68)
		if typeof(baseColAttr) ~= "Color3" then
			mouth:SetAttribute("BaseMouthColor", mouth.Color)
			baseMouthCol = mouth.Color
		end

		local mw = mouth:FindFirstChildOfClass("Weld")
		if normalized == "Shock" then
			mouth.Size = Vector3.new(0.15 * s, 0.145 * s, 0.076 * s)
			mouth.Color = Color3.fromRGB(36, 20, 24)
			if mw then
				mw.C0 = CFrame.new(0, -0.215 * s, -0.586 * s)
			end
		elseif normalized == "Panic" then
			mouth.Size = Vector3.new(0.22 * s, 0.135 * s, 0.078 * s)
			mouth.Color = Color3.fromRGB(32, 18, 22)
			if mw then
				mw.C0 = CFrame.new(0, -0.218 * s, -0.588 * s)
			end
		elseif normalized == "Relief" then
			mouth.Size = Vector3.new(0.24 * s, 0.064 * s, 0.074 * s)
			mouth.Color = baseMouthCol:Lerp(Color3.fromRGB(204, 84, 80), 0.45)
			if mw then
				mw.C0 = CFrame.new(0, -0.192 * s, -0.585 * s)
			end
		else
			mouth.Size = Vector3.new(0.18 * s, 0.045 * s, 0.068 * s)
			mouth.Color = baseMouthCol
			if mw then
				mw.C0 = CFrame.new(0, -0.205 * s, -0.582 * s)
			end
		end

		local hideCorners = (normalized == "Shock" or normalized == "Panic")
		for _, cornerName in ipairs({ "FaceSmileCornerL", "FaceSmileCornerR" }) do
			local corner = findFacePart(cornerName, nil)
			if corner then
				corner.Transparency = if hideCorners then 1 else 0
			end
		end
	end
end

-- Builds a true 15-limb R15 family story rig (Humanoid + Animator + HumanoidRootPart + 15 R15 limbs
-- connected by all 15 canonical R15 Motor6D joints) wearing bright SmoothPlastic cozy home clothing,
-- sculpted 3D hair, and expressive 3D eyes/eyebrows/smile on the -Z front face.
function NPCAppearanceFactory.BuildAnimatedR15FamilyMember(spec: FamilyMemberSpec?): FamilyMemberRig
	local sp: FamilyMemberSpec = spec or {}
	local preset = sp.Preset or "Dad"
	if sp.Name == "FamilyMom" and sp.Preset == nil then
		preset = "Mom"
	elseif sp.Name == "FamilyKidLeo" and sp.Preset == nil then
		preset = "KidLeo"
	end

	local defaultScale = if preset == "KidLeo" then 0.78 elseif preset == "Mom" then 0.96 else 1.02
	local s = math.clamp(sp.Scale or defaultScale, 0.60, 1.30)

	local defaultName = if preset == "Mom"
		then "FamilyMom"
		elseif preset == "KidLeo" then "FamilyKidLeo"
		else "FamilyDad"

	local skinColor = sp.SkinColor
		or (if preset == "Mom"
			then Color3.fromRGB(244, 202, 170)
			elseif preset == "KidLeo" then Color3.fromRGB(246, 206, 174)
			else Color3.fromRGB(238, 194, 158))

	local sweaterColor = sp.SweaterColor
		or (if preset == "Mom"
			then Color3.fromRGB(46, 184, 142) -- Warm coral-emerald cardigan
			elseif preset == "KidLeo" then Color3.fromRGB(236, 72, 64) -- Bright hero red-gold hoodie
			else Color3.fromRGB(58, 132, 224)) -- Warm cobalt-blue sweater

	local accentColor = sp.AccentColor
		or (if preset == "Mom"
			then Color3.fromRGB(248, 226, 214) -- Soft cream-coral blouse
			elseif preset == "KidLeo" then Color3.fromRGB(252, 198, 48) -- Hero golden trim
			else Color3.fromRGB(238, 242, 248)) -- Soft cream crew-neck collar

	local pantsColor = sp.PantsColor
		or (if preset == "Mom"
			then Color3.fromRGB(232, 222, 206) -- Cream slacks
			elseif preset == "KidLeo" then Color3.fromRGB(54, 98, 172) -- Classic blue denim jeans
			else Color3.fromRGB(168, 146, 114)) -- Warm khaki pants

	local shoeColor = sp.ShoeColor
		or (if preset == "Mom"
			then Color3.fromRGB(148, 106, 78)
			elseif preset == "KidLeo" then Color3.fromRGB(218, 58, 52)
			else Color3.fromRGB(92, 64, 44))

	local hairColor = sp.HairColor
		or (if preset == "Mom"
			then Color3.fromRGB(128, 58, 36) -- Chestnut auburn
			elseif preset == "KidLeo" then Color3.fromRGB(68, 44, 28) -- Tousled dark-brown
			else Color3.fromRGB(56, 38, 26)) -- Sculpted dark-brown

	local hairStyle = sp.HairStyle
		or (if preset == "Mom"
			then "MomWavy"
			elseif preset == "KidLeo" then "KidTousled"
			else "DadParted")

	local model = Instance.new("Model")
	model.Name = sp.Name or defaultName
	model:SetAttribute("FamilyPreset", preset)
	model:SetAttribute("NPCScale", s)
	model:SetAttribute("IndoorCozyStyle", true)

	local function makeR15Limb(name: string, size: Vector3, color: Color3): Part
		local p = makeRigPart(model, name, size, color, Enum.Material.SmoothPlastic)
		p.Reflectance = 0
		p.CastShadow = false
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.Anchored = false
		return p
	end

	local function connectMotor6D(name: string, part0: BasePart, part1: BasePart, c0: CFrame, c1: CFrame): Motor6D
		part1.CFrame = part0.CFrame * c0 * c1:Inverse()
		local m6d = Instance.new("Motor6D")
		m6d.Name = name
		m6d.Part0 = part0
		m6d.Part1 = part1
		m6d.C0 = c0
		m6d.C1 = c1
		m6d.Parent = part1
		return m6d
	end

	local rootCF = sp.CFrame or CFrame.new(0, 2.94 * s, 0)
	local hrp = makeR15Limb("HumanoidRootPart", Vector3.new(1.90 * s, 1.90 * s, 0.95 * s), sweaterColor)
	hrp.Transparency = 1
	hrp.Anchored = if sp.Anchored == nil then true else sp.Anchored
	hrp.CFrame = rootCF
	model.PrimaryPart = hrp

	-- 15 Canonical R15 Body Limbs
	local lowerTorso = makeR15Limb("LowerTorso", Vector3.new(1.78 * s, 0.46 * s, 0.92 * s), pantsColor)
	local upperTorso = makeR15Limb("UpperTorso", Vector3.new(1.88 * s, 1.48 * s, 0.96 * s), sweaterColor)

	local head = makeR15Limb("Head", Vector3.new(1.20 * s, 1.20 * s, 1.20 * s), skinColor)
	local headMesh = Instance.new("SpecialMesh")
	headMesh.MeshType = Enum.MeshType.Head
	headMesh.Scale = Vector3.new(1.94, 0.97, 0.97)
	headMesh.Parent = head

	local leftUpperArm = makeR15Limb("LeftUpperArm", Vector3.new(0.58 * s, 0.96 * s, 0.58 * s), sweaterColor)
	local leftLowerArm = makeR15Limb("LeftLowerArm", Vector3.new(0.54 * s, 0.88 * s, 0.54 * s), sweaterColor)
	local leftHand = makeR15Limb("LeftHand", Vector3.new(0.50 * s, 0.38 * s, 0.52 * s), skinColor)

	local rightUpperArm = makeR15Limb("RightUpperArm", Vector3.new(0.58 * s, 0.96 * s, 0.58 * s), sweaterColor)
	local rightLowerArm = makeR15Limb("RightLowerArm", Vector3.new(0.54 * s, 0.88 * s, 0.54 * s), sweaterColor)
	local rightHand = makeR15Limb("RightHand", Vector3.new(0.50 * s, 0.38 * s, 0.52 * s), skinColor)

	local leftUpperLeg = makeR15Limb("LeftUpperLeg", Vector3.new(0.72 * s, 1.02 * s, 0.72 * s), pantsColor)
	local leftLowerLeg = makeR15Limb("LeftLowerLeg", Vector3.new(0.68 * s, 0.98 * s, 0.68 * s), pantsColor)
	local leftFoot = makeR15Limb("LeftFoot", Vector3.new(0.72 * s, 0.30 * s, 1.00 * s), shoeColor)

	local rightUpperLeg = makeR15Limb("RightUpperLeg", Vector3.new(0.72 * s, 1.02 * s, 0.72 * s), pantsColor)
	local rightLowerLeg = makeR15Limb("RightLowerLeg", Vector3.new(0.68 * s, 0.98 * s, 0.68 * s), pantsColor)
	local rightFoot = makeR15Limb("RightFoot", Vector3.new(0.72 * s, 0.30 * s, 1.00 * s), shoeColor)

	-- 15 Canonical R15 Motor6D Joints
	connectMotor6D("Root", hrp, lowerTorso, CFrame.new(0, -0.65 * s, 0), CFrame.identity)
	connectMotor6D("Waist", lowerTorso, upperTorso, CFrame.new(0, 0.22 * s, 0), CFrame.new(0, -0.72 * s, 0))
	connectMotor6D("Neck", upperTorso, head, CFrame.new(0, 0.74 * s, 0), CFrame.new(0, -0.52 * s, 0))

	connectMotor6D("LeftShoulder", upperTorso, leftUpperArm, CFrame.new(-1.20 * s, 0.50 * s, 0), CFrame.new(0, 0.36 * s, 0))
	connectMotor6D("LeftElbow", leftUpperArm, leftLowerArm, CFrame.new(0, -0.44 * s, 0), CFrame.new(0, 0.38 * s, 0))
	connectMotor6D("LeftWrist", leftLowerArm, leftHand, CFrame.new(0, -0.42 * s, 0), CFrame.new(0, 0.15 * s, 0))

	connectMotor6D("RightShoulder", upperTorso, rightUpperArm, CFrame.new(1.20 * s, 0.50 * s, 0), CFrame.new(0, 0.36 * s, 0))
	connectMotor6D("RightElbow", rightUpperArm, rightLowerArm, CFrame.new(0, -0.44 * s, 0), CFrame.new(0, 0.38 * s, 0))
	connectMotor6D("RightWrist", rightLowerArm, rightHand, CFrame.new(0, -0.42 * s, 0), CFrame.new(0, 0.15 * s, 0))

	connectMotor6D("LeftHip", lowerTorso, leftUpperLeg, CFrame.new(-0.45 * s, -0.20 * s, 0), CFrame.new(0, 0.44 * s, 0))
	connectMotor6D("LeftKnee", leftUpperLeg, leftLowerLeg, CFrame.new(0, -0.46 * s, 0), CFrame.new(0, 0.44 * s, 0))
	connectMotor6D("LeftAnkle", leftLowerLeg, leftFoot, CFrame.new(0, -0.46 * s, 0), CFrame.new(0, 0.14 * s, 0.08 * s))

	connectMotor6D("RightHip", lowerTorso, rightUpperLeg, CFrame.new(0.45 * s, -0.20 * s, 0), CFrame.new(0, 0.44 * s, 0))
	connectMotor6D("RightKnee", rightUpperLeg, rightLowerLeg, CFrame.new(0, -0.46 * s, 0), CFrame.new(0, 0.44 * s, 0))
	connectMotor6D("RightAnkle", rightLowerLeg, rightFoot, CFrame.new(0, -0.46 * s, 0), CFrame.new(0, 0.14 * s, 0.08 * s))

	-- Humanoid + Animator (DisplayDistanceType.None, zero overhead nameplates!)
	local humanoid = Instance.new("Humanoid")
	humanoid.Name = "Humanoid"
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.HipHeight = 1.94 * s
	humanoid.AutoRotate = false
	humanoid.Parent = model

	local animator = Instance.new("Animator")
	animator.Name = "Animator"
	animator.Parent = humanoid

	-- Cozy Indoor SmoothPlastic Sweater / Cardigan / Hoodie Details, Sculpted 3D Hair & Expressive Face
	local cosmetics = Instance.new("Folder")
	cosmetics.Name = "WODFamilyCosmetics"
	cosmetics.Parent = model

	local ribTrimCol = sweaterColor:Lerp(Color3.fromRGB(22, 28, 42), 0.22)
	makeCosmeticPart(
		cosmetics,
		upperTorso,
		"NeckSkinColumn",
		Vector3.new(0.34 * s, 0.46 * s, 0.46 * s),
		skinColor,
		CFrame.new(0, 0.78 * s, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Enum.PartType.Cylinder
	)

	for _, sx in ipairs({ -1, 1 }) do
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			if sx < 0 then "SweaterShoulderL" else "SweaterShoulderR",
			Vector3.new(0.62 * s, 0.56 * s, 0.62 * s),
			sweaterColor,
			CFrame.new(sx * 1.12 * s, 0.52 * s, 0),
			Enum.PartType.Ball
		)
	end
	makeCosmeticPart(
		cosmetics,
		upperTorso,
		"SweaterHemBand",
		Vector3.new(1.94 * s, 0.18 * s, 1.02 * s),
		ribTrimCol,
		CFrame.new(0, -0.68 * s, 0)
	)

	for _, armEntry in ipairs({
		{ Arm = leftLowerArm, Tag = "L" },
		{ Arm = rightLowerArm, Tag = "R" },
	}) do
		local cuffCol = if preset == "KidLeo" then accentColor else ribTrimCol
		makeCosmeticPart(
			cosmetics,
			armEntry.Arm,
			"SweaterWristCuff_" .. armEntry.Tag,
			Vector3.new(0.58 * s, 0.16 * s, 0.58 * s),
			cuffCol,
			CFrame.new(0, -0.36 * s, 0)
		)
	end

	for _, footEntry in ipairs({
		{ Foot = leftFoot, Tag = "L" },
		{ Foot = rightFoot, Tag = "R" },
	}) do
		local soleCol = if preset == "KidLeo" then Color3.fromRGB(244, 246, 250) else Color3.fromRGB(36, 32, 30)
		makeCosmeticPart(
			cosmetics,
			footEntry.Foot,
			"ShoeToeCap_" .. footEntry.Tag,
			Vector3.new(0.70 * s, 0.24 * s, 0.42 * s),
			shoeColor,
			CFrame.new(0, -0.02 * s, -0.38 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			cosmetics,
			footEntry.Foot,
			"ShoeSole_" .. footEntry.Tag,
			Vector3.new(0.74 * s, 0.08 * s, 1.04 * s),
			soleCol,
			CFrame.new(0, -0.13 * s, -0.04 * s)
		)
	end

	if preset == "Mom" then
		-- Open emerald cardigan lapels over warm cream-coral blouse insert
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"CardiganBlouseInsert",
			Vector3.new(0.66 * s, 1.32 * s, 0.08 * s),
			accentColor,
			CFrame.new(0, 0.04 * s, -0.46 * s)
		)
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"CardiganCoralNeckTrim",
			Vector3.new(0.62 * s, 0.14 * s, 0.10 * s),
			Color3.fromRGB(238, 116, 98),
			CFrame.new(0, 0.62 * s, -0.47 * s)
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				cosmetics,
				upperTorso,
				if sx < 0 then "CardiganLapelL" else "CardiganLapelR",
				Vector3.new(0.16 * s, 1.36 * s, 0.11 * s),
				ribTrimCol,
				CFrame.new(sx * 0.36 * s, 0.02 * s, -0.47 * s)
			)
		end
	elseif preset == "KidLeo" then
		-- Hero red-gold hoodie: golden chest stripe, star diamond emblem, kangaroo pocket & folded back hood
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"HoodieGoldStripe",
			Vector3.new(1.82 * s, 0.22 * s, 0.08 * s),
			accentColor,
			CFrame.new(0, 0.20 * s, -0.47 * s)
		)
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"HoodieHeroEmblem",
			Vector3.new(0.36 * s, 0.36 * s, 0.11 * s),
			accentColor,
			CFrame.new(0, 0.20 * s, -0.485 * s) * CFrame.Angles(0, 0, math.rad(45))
		)
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"HoodieFrontPocket",
			Vector3.new(1.16 * s, 0.42 * s, 0.08 * s),
			ribTrimCol,
			CFrame.new(0, -0.34 * s, -0.47 * s)
		)
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"HoodieFoldedHood",
			Vector3.new(1.18 * s, 0.42 * s, 0.52 * s),
			sweaterColor,
			CFrame.new(0, 0.64 * s, 0.34 * s) * CFrame.Angles(math.rad(-14), 0, 0),
			Enum.PartType.Ball
		)
	else
		-- Dad warm cobalt-blue crew-neck sweater with soft cream collar & subtle chest knit detail
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"SweaterCrewCollar",
			Vector3.new(0.84 * s, 0.16 * s, 0.84 * s),
			accentColor,
			CFrame.new(0, 0.70 * s, -0.02 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"SweaterChestPanel",
			Vector3.new(1.56 * s, 0.14 * s, 0.06 * s),
			sweaterColor:Lerp(Color3.fromRGB(255, 255, 255), 0.18),
			CFrame.new(0, 0.24 * s, -0.47 * s)
		)
	end

	attachSculpted3DHair(cosmetics, head, s, hairColor, hairStyle)
	attachExpressive3DFace(cosmetics, head, s, skinColor, hairColor, preset)

	if sp.Parent then
		model.Parent = sp.Parent
	end

	if sp.PlaySitIdle ~= false then
		pcall(function()
			local sitAnim = Instance.new("Animation")
			sitAnim.AnimationId = "rbxassetid://2506281703"
			local sitTrack = animator:LoadAnimation(sitAnim)
			sitTrack.Looped = true
			sitTrack:Play(0.05, 1.0, 1.0)
		end)
	end

	return {
		Model = model,
		Humanoid = humanoid,
		Animator = animator,
		RootPart = hrp,
		Head = head,
		Scale = s,
		HipHeight = 2.94 * s,
		SeatedHipHeight = 2.34 * s,
	}
end

local _ = ReplicatedStorage

return NPCAppearanceFactory

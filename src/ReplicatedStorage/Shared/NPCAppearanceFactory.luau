--!strict
--[[
	NPCAppearanceFactory.luau
	Shared factory that builds contoured, expressive, layered 3D Ironhaven / Leo's City citizens,
	emergency first responders (Firefighter, Paramedic, Police, Medic), specialists (Scientist,
	Military, Commander), and story family characters out of sculpted parts.

	Everything is welded with classic Welds (C0 offsets) to an anchored root part named "Torso"
	(the PrimaryPart name expected by TrafficAndNPCAIService, MissionService, ViralRetentionAndZonesService,
	StoryCutscene, and PedestrianAnimClient). Every non-root body and decorative sub-part is
	unanchored, massless, non-colliding, non-querying, non-touching, and shadowless so SetWalkPose,
	SetWavePose, and client/server CFrame updates carry 100% of facial, hair, headgear, clothing,
	hand, and boot details seamlessly at 60 FPS with zero floating parts.

	Also provides `NPCAppearanceFactory.BuildAnimatedR15FamilyMember(spec)` for true 15-limb R15 story
	characters (`Humanoid` + `Animator` + 15 standard R15 `Motor6D` joints) dressed in layered indoor
	sweaters/cardigans/hoodies with contoured hands, two-tone footwear, sculpted 3D hair, and
	multi-layered expressive 3D faces.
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
	SkinColor: Color3?,
	EyeColor: Color3?,
	Expression: string?,
}

export type FamilyMemberSpec = {
	Name: string?,
	Preset: string?, -- "Dad" | "Mom" | "KidLeo" | "Girl" | "FamilyDad" | "FamilyMom" | "FamilyKid" | "FamilyGirl"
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
	HairStyle: string?,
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
	Torso: BasePart,
	LowerTorso: BasePart?,
	Head: BasePart,
	LeftArm: BasePart,
	RightArm: BasePart,
	LeftLeg: BasePart,
	RightLeg: BasePart,
	LeftHand: BasePart?,
	RightHand: BasePart?,
	Role: string,
	BaseRole: string,
	Scale: number,
	GroundOffset: number,
	HeadWeld: Weld?,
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
	"Civilian",
	"Police",
	"Firefighter",
	"Paramedic",
	"Medic",
	"Scientist",
	"Military",
	"Commander",
}

local SKIN_TONES = { "SkinLightPeach", "SkinWarmTan", "SkinGoldenOlive", "SkinDeepBronze", "SkinRichEbony" }

local EYE_IRIS_PALETTE = {
	Color3.fromRGB(46, 108, 184), -- Sapphire blue
	Color3.fromRGB(42, 128, 88), -- Emerald green
	Color3.fromRGB(118, 94, 48), -- Warm hazel
	Color3.fromRGB(158, 104, 38), -- Golden amber
	Color3.fromRGB(60, 40, 28), -- Deep dark brown
}

type RoleSpec = {
	Scale: number,
	BaseRole: string,
	Outfits: { string },
	Headgear: { string },
	Back: { string },
	Held: { string },
	StrollerChance: number,
}

local ROLE_SPECS: { [string]: RoleSpec } = {
	Kid = { Scale = 0.72, BaseRole = "Kid", Outfits = { "KidPufferJacket", "TeenStripeHoodie" }, Headgear = { "NoneHeadgear", "NoneHeadgear", "WinterBeanie", "PurpleBeanie", "GreyEarmuffs" }, Back = { "SchoolBackpack", "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Teen = { Scale = 0.90, BaseRole = "Civilian", Outfits = { "TeenStripeHoodie", "DJBomber", "StudentVarsity" }, Headgear = { "NoneHeadgear", "NoneHeadgear", "PurpleBeanie", "DJHeadphones" }, Back = { "SchoolBackpack", "NoneBack" }, Held = { "HotCoffeeCup", "NoneHeld" }, StrollerChance = 0 },
	Adult = { Scale = 1.00, BaseRole = "Civilian", Outfits = { "AdultWoolCoat", "TouristParka", "KidPufferJacket" }, Headgear = { "NoneHeadgear", "NoneHeadgear", "NoneHeadgear", "WinterBeanie", "FlatCapTweed", "GreyEarmuffs" }, Back = { "NoneBack", "HolidayShoppingBags", "CampusBackpack" }, Held = { "HotCoffeeCup", "NoneHeld" }, StrollerChance = 0.24 },
	Civilian = { Scale = 1.00, BaseRole = "Civilian", Outfits = { "AdultWoolCoat", "TeenStripeHoodie", "StudentVarsity", "TouristParka" }, Headgear = { "NoneHeadgear", "NoneHeadgear", "NoneHeadgear", "WinterBeanie", "FlatCapTweed" }, Back = { "NoneBack", "CampusBackpack", "NoneBack" }, Held = { "NoneHeld", "HotCoffeeCup" }, StrollerChance = 0.14 },
	Elderly = { Scale = 0.93, BaseRole = "Civilian", Outfits = { "ElderlyCardigan", "AdultWoolCoat" }, Headgear = { "FlatCapTweed", "NoneHeadgear", "NoneHeadgear", "GreyEarmuffs" }, Back = { "NoneBack" }, Held = { "WalkingCane" }, StrollerChance = 0 },
	Tourist = { Scale = 1.00, BaseRole = "Civilian", Outfits = { "TouristParka", "AdultWoolCoat" }, Headgear = { "NoneHeadgear", "TouristUshanka", "WinterBeanie", "NoneHeadgear" }, Back = { "CampusBackpack", "HolidayShoppingBags" }, Held = { "TouristCamera" }, StrollerChance = 0 },
	Cop = { Scale = 1.02, BaseRole = "Police", Outfits = { "IronhavenPDUniform" }, Headgear = { "IronhavenPatrolCap" }, Back = { "NoneBack" }, Held = { "NoneHeld", "HotCoffeeCup" }, StrollerChance = 0 },
	Police = { Scale = 1.02, BaseRole = "Police", Outfits = { "IronhavenPDUniform" }, Headgear = { "IronhavenPatrolCap" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Firefighter = { Scale = 1.05, BaseRole = "Firefighter", Outfits = { "ConstructionHiVis" }, Headgear = { "HardHatYellow" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Paramedic = { Scale = 1.00, BaseRole = "Paramedic", Outfits = { "NurseScrubs" }, Headgear = { "NoneHeadgear" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Medic = { Scale = 0.99, BaseRole = "Medic", Outfits = { "NurseScrubs" }, Headgear = { "NoneHeadgear" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Nurse = { Scale = 0.98, BaseRole = "Medic", Outfits = { "NurseScrubs" }, Headgear = { "NoneHeadgear", "NurseCapWhite" }, Back = { "NoneBack" }, Held = { "NoneHeld", "HotCoffeeCup" }, StrollerChance = 0 },
	Scientist = { Scale = 1.00, BaseRole = "Scientist", Outfits = { "AdultWoolCoat" }, Headgear = { "NoneHeadgear" }, Back = { "NoneBack" }, Held = { "NoneHeld", "HotCoffeeCup" }, StrollerChance = 0 },
	Military = { Scale = 1.05, BaseRole = "Military", Outfits = { "IronhavenPDUniform" }, Headgear = { "IronhavenPatrolCap" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Commander = { Scale = 1.06, BaseRole = "Commander", Outfits = { "IronhavenPDUniform" }, Headgear = { "IronhavenPatrolCap" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Student = { Scale = 0.97, BaseRole = "Civilian", Outfits = { "StudentVarsity", "TeenStripeHoodie" }, Headgear = { "NoneHeadgear", "NoneHeadgear", "PurpleBeanie", "WinterBeanie" }, Back = { "CampusBackpack", "SchoolBackpack" }, Held = { "HotCoffeeCup", "NoneHeld" }, StrollerChance = 0 },
	ConstructionWorker = { Scale = 1.04, BaseRole = "Civilian", Outfits = { "ConstructionHiVis" }, Headgear = { "HardHatYellow" }, Back = { "WreckingToolPack", "NoneBack" }, Held = { "NeonWrench", "HotCoffeeCup" }, StrollerChance = 0 },
	Santa = { Scale = 1.06, BaseRole = "Civilian", Outfits = { "SantaSuit" }, Headgear = { "SantaHat" }, Back = { "SantaGiftSack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Elf = { Scale = 0.80, BaseRole = "Kid", Outfits = { "ElfTunic" }, Headgear = { "ElfHat" }, Back = { "HolidayShoppingBags", "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	DJ = { Scale = 1.00, BaseRole = "Civilian", Outfits = { "DJBomber" }, Headgear = { "DJHeadphones" }, Back = { "BoomboxSpeaker", "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	Shopper = { Scale = 1.00, BaseRole = "Civilian", Outfits = { "AdultWoolCoat", "KidPufferJacket", "TouristParka" }, Headgear = { "NoneHeadgear", "NoneHeadgear", "WinterBeanie", "GreyEarmuffs" }, Back = { "HolidayShoppingBags" }, Held = { "NoneHeld", "HotCoffeeCup" }, StrollerChance = 0.22 },
	Businessman = { Scale = 1.01, BaseRole = "Civilian", Outfits = { "AdultWoolCoat" }, Headgear = { "NoneHeadgear", "NoneHeadgear", "FlatCapTweed" }, Back = { "NoneBack" }, Held = { "HotCoffeeCup", "NoneHeld" }, StrollerChance = 0 },
	Chef = { Scale = 1.00, BaseRole = "Civilian", Outfits = { "NurseScrubs" }, Headgear = { "NurseCapWhite" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	FamilyDad = { Scale = 1.02, BaseRole = "FamilyDad", Outfits = { "AdultWoolCoat" }, Headgear = { "NoneHeadgear" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	FamilyMom = { Scale = 0.96, BaseRole = "FamilyMom", Outfits = { "ElderlyCardigan" }, Headgear = { "NoneHeadgear" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	FamilyKid = { Scale = 0.76, BaseRole = "FamilyKid", Outfits = { "TeenStripeHoodie" }, Headgear = { "NoneHeadgear" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
	FamilyGirl = { Scale = 0.78, BaseRole = "FamilyGirl", Outfits = { "TeenStripeHoodie" }, Headgear = { "NoneHeadgear" }, Back = { "NoneBack" }, Held = { "NoneHeld" }, StrollerChance = 0 },
}

-- Cohesive urban jacket & coat palette
local WINTER_COAT_PALETTE = {
	Color3.fromRGB(36, 50, 76), -- Deep navy wool
	Color3.fromRGB(116, 40, 50), -- Heritage burgundy
	Color3.fromRGB(64, 80, 58), -- Field olive
	Color3.fromRGB(52, 56, 66), -- Charcoal slate
	Color3.fromRGB(160, 128, 90), -- Camel trench
	Color3.fromRGB(58, 86, 118), -- Cobalt steel
	Color3.fromRGB(82, 58, 46), -- Espresso suede
	Color3.fromRGB(40, 76, 62), -- Forest pine
	Color3.fromRGB(142, 68, 48), -- Terracotta rust
	Color3.fromRGB(78, 66, 108), -- Muted plum varsity
}

local WINTER_SCARF_PALETTE = {
	Color3.fromRGB(224, 216, 200), -- Oatmeal cream
	Color3.fromRGB(196, 150, 58), -- Mustard gold
	Color3.fromRGB(138, 44, 54), -- Deep crimson
	Color3.fromRGB(154, 162, 174), -- Heather silver
	Color3.fromRGB(54, 112, 122), -- Seafoam teal
	Color3.fromRGB(96, 114, 88), -- Sage olive
	Color3.fromRGB(174, 140, 98), -- Warm camel
}

local WINTER_PANT_PALETTE = {
	Color3.fromRGB(38, 42, 52), -- Charcoal trouser
	Color3.fromRGB(36, 50, 74), -- Indigo denim
	Color3.fromRGB(74, 58, 46), -- Corduroy walnut
	Color3.fromRGB(54, 60, 70), -- Slate chino
	Color3.fromRGB(128, 112, 90), -- Khaki twill
}

local WINTER_BOOT_PALETTE = {
	Color3.fromRGB(54, 38, 30), -- Dark espresso leather
	Color3.fromRGB(36, 38, 44), -- Matte obsidian leather
	Color3.fromRGB(94, 62, 38), -- Cognac leather boot
	Color3.fromRGB(112, 86, 60), -- Nubuck tan boot
	Color3.fromRGB(42, 54, 78), -- Navy athletic upper
	Color3.fromRGB(148, 44, 48), -- Crimson sneaker upper
}

local WINTER_HAT_PALETTE = {
	Color3.fromRGB(42, 54, 72), -- Navy knit
	Color3.fromRGB(122, 42, 50), -- Burgundy knit
	Color3.fromRGB(68, 84, 60), -- Olive knit
	Color3.fromRGB(58, 60, 68), -- Charcoal knit
	Color3.fromRGB(182, 140, 54), -- Mustard knit
	Color3.fromRGB(192, 184, 170), -- Oatmeal knit
	Color3.fromRGB(124, 92, 68), -- Chestnut knit
}

local WINTER_PACK_PALETTE = {
	Color3.fromRGB(54, 64, 80), -- Canvas slate
	Color3.fromRGB(72, 84, 62), -- Olive rucksack
	Color3.fromRGB(108, 64, 44), -- Saddle leather
	Color3.fromRGB(90, 44, 52), -- Burgundy pack
}

local SCIENTIST_SHIRT_PALETTE = {
	Color3.fromRGB(68, 118, 182), -- Sky oxford blue
	Color3.fromRGB(52, 132, 114), -- Emerald oxford
	Color3.fromRGB(124, 78, 148), -- Lavender dress shirt
	Color3.fromRGB(74, 88, 108), -- Slate chambray
}

local RECOLORABLE_OUTFITS: { [string]: boolean } = {
	KidPufferJacket = true,
	TeenStripeHoodie = true,
	AdultWoolCoat = true,
	ElderlyCardigan = true,
	TouristParka = true,
	StudentVarsity = true,
}

local ROLE_COLOR_OVERRIDES: { [string]: { Primary: Color3?, Accent: Color3?, Secondary: Color3? } } = {
	Chef = { Primary = Color3.fromRGB(234, 238, 242), Accent = Color3.fromRGB(168, 42, 48), Secondary = Color3.fromRGB(42, 46, 54) },
	Businessman = { Primary = Color3.fromRGB(34, 44, 64), Accent = Color3.fromRGB(148, 44, 52), Secondary = Color3.fromRGB(26, 32, 46) },
	ConstructionWorker = { Primary = Color3.fromRGB(212, 116, 34), Accent = Color3.fromRGB(210, 232, 68), Secondary = Color3.fromRGB(48, 54, 64) },
	DJ = { Primary = Color3.fromRGB(34, 36, 46), Accent = Color3.fromRGB(154, 74, 148), Secondary = Color3.fromRGB(44, 46, 56) },
	Cop = { Primary = Color3.fromRGB(26, 40, 70), Accent = Color3.fromRGB(224, 182, 56), Secondary = Color3.fromRGB(20, 28, 48) },
	Police = { Primary = Color3.fromRGB(26, 40, 70), Accent = Color3.fromRGB(224, 182, 56), Secondary = Color3.fromRGB(20, 28, 48) },
	Firefighter = { Primary = Color3.fromRGB(166, 132, 80), Accent = Color3.fromRGB(222, 244, 56), Secondary = Color3.fromRGB(42, 44, 50) },
	Paramedic = { Primary = Color3.fromRGB(24, 132, 142), Accent = Color3.fromRGB(242, 248, 252), Secondary = Color3.fromRGB(24, 38, 62) },
	Medic = { Primary = Color3.fromRGB(238, 246, 250), Accent = Color3.fromRGB(34, 152, 122), Secondary = Color3.fromRGB(34, 68, 88) },
	Nurse = { Primary = Color3.fromRGB(234, 244, 248), Accent = Color3.fromRGB(42, 154, 134), Secondary = Color3.fromRGB(40, 78, 102) },
	Scientist = { Primary = Color3.fromRGB(242, 246, 252), Accent = Color3.fromRGB(64, 116, 182), Secondary = Color3.fromRGB(46, 50, 60) },
	Military = { Primary = Color3.fromRGB(68, 78, 58), Accent = Color3.fromRGB(46, 52, 44), Secondary = Color3.fromRGB(52, 60, 46) },
	Commander = { Primary = Color3.fromRGB(30, 38, 56), Accent = Color3.fromRGB(224, 178, 58), Secondary = Color3.fromRGB(24, 30, 44) },
	FamilyDad = { Primary = Color3.fromRGB(58, 132, 224), Accent = Color3.fromRGB(238, 242, 248), Secondary = Color3.fromRGB(168, 146, 114) },
	FamilyMom = { Primary = Color3.fromRGB(46, 184, 142), Accent = Color3.fromRGB(248, 226, 214), Secondary = Color3.fromRGB(232, 222, 206) },
	FamilyKid = { Primary = Color3.fromRGB(236, 72, 64), Accent = Color3.fromRGB(252, 198, 48), Secondary = Color3.fromRGB(54, 98, 172) },
	FamilyGirl = { Primary = Color3.fromRGB(168, 86, 206), Accent = Color3.fromRGB(252, 224, 128), Secondary = Color3.fromRGB(62, 106, 178) },
}

local NATURAL_HAIR_PALETTE = {
	Color3.fromRGB(48, 32, 22), -- Dark espresso brown
	Color3.fromRGB(84, 54, 34), -- Warm walnut brown
	Color3.fromRGB(128, 58, 36), -- Rich chestnut auburn
	Color3.fromRGB(26, 24, 28), -- Jet charcoal black
	Color3.fromRGB(168, 126, 72), -- Honey golden blonde
	Color3.fromRGB(102, 68, 44), -- Medium cocoa brown
	Color3.fromRGB(146, 74, 42), -- Copper ginger
}

local ELDERLY_HAIR_PALETTE = {
	Color3.fromRGB(192, 196, 204), -- Silver grey
	Color3.fromRGB(222, 224, 230), -- Snow silver
	Color3.fromRGB(144, 146, 154), -- Salt and pepper slate
}

local HAIR_STYLES_ALL = {
	"DadParted",
	"MomWavy",
	"KidTousled",
	"ShortClean",
	"SweptBangs",
	"CurlyAfro",
	"HighPonytail",
	"SculptedBun",
	"TexturedFade",
}

local ROLE_HAIR_STYLES: { [string]: { string } } = {
	Kid = { "KidTousled", "ShortClean", "CurlyAfro", "HighPonytail", "SweptBangs" },
	FamilyKid = { "KidTousled", "TexturedFade", "CurlyAfro" },
	FamilyGirl = { "HighPonytail", "MomWavy", "SculptedBun", "SweptBangs" },
	FamilyDad = { "DadParted", "TexturedFade", "ShortClean" },
	FamilyMom = { "MomWavy", "SculptedBun", "HighPonytail" },
	Elf = { "KidTousled", "ShortClean", "SweptBangs" },
	Teen = { "SweptBangs", "TexturedFade", "HighPonytail", "CurlyAfro", "KidTousled", "MomWavy" },
	Student = { "SweptBangs", "HighPonytail", "TexturedFade", "CurlyAfro", "DadParted", "SculptedBun" },
	Paramedic = { "SculptedBun", "ShortClean", "DadParted", "HighPonytail", "TexturedFade", "CurlyAfro" },
	Medic = { "SculptedBun", "MomWavy", "DadParted", "ShortClean", "HighPonytail", "TexturedFade" },
	Nurse = { "SculptedBun", "MomWavy", "HighPonytail", "ShortClean" },
	Scientist = { "DadParted", "SculptedBun", "SweptBangs", "CurlyAfro", "MomWavy", "TexturedFade" },
	Businessman = { "DadParted", "TexturedFade", "ShortClean", "SculptedBun", "SweptBangs" },
	Elderly = { "DadParted", "ShortClean", "SculptedBun", "MomWavy" },
	Shopper = HAIR_STYLES_ALL,
	Adult = HAIR_STYLES_ALL,
	Civilian = HAIR_STYLES_ALL,
	Tourist = HAIR_STYLES_ALL,
}

-- Roles with bespoke 3D headgear or neck/chest equipment that must NOT get buried under catalog winter scarves
local BESPOKE_UNIFORM_ROLES: { [string]: boolean } = {
	Cop = true,
	Police = true,
	Firefighter = true,
	Paramedic = true,
	Medic = true,
	Nurse = true,
	Scientist = true,
	Military = true,
	Commander = true,
	ConstructionWorker = true,
	Chef = true,
	Santa = true,
}

local BESPOKE_HEADGEAR_ROLES: { [string]: boolean } = {
	Cop = true,
	Police = true,
	Firefighter = true,
	Military = true,
	Commander = true,
}

local HEROIC_BROW_ROLES: { [string]: boolean } = {
	Cop = true,
	Police = true,
	Firefighter = true,
	Military = true,
	Commander = true,
}

local SNEAKER_ROLES: { [string]: boolean } = {
	Kid = true,
	Teen = true,
	Student = true,
	DJ = true,
	FamilyKid = true,
	FamilyGirl = true,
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
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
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
	child.Anchored = false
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
	shape: Enum.PartType?,
	material: Enum.Material?,
	reflectance: number?,
	transparency: number?
): Part
	local p = makeRigPart(parent, name, size, color, material or Enum.Material.SmoothPlastic, shape)
	p.Reflectance = reflectance or 0
	if transparency and transparency > 0 then
		p.Transparency = transparency
	end
	p:SetAttribute("AvatarCustomAccessory", true)
	weldToRoot(target, p, offset)
	return p
end

-- Under-hat hair temples & nape rim so hatted officers, firefighters, soldiers, and commuters never look bald
local function attachUnderHatHairRim(
	container: Instance,
	head: BasePart,
	s: number,
	hairColor: Color3
)
	local deepHair = hairColor:Lerp(Color3.fromRGB(16, 12, 10), 0.18)
	makeCosmeticPart(
		container,
		head,
		"HatHairNape",
		Vector3.new(1.18 * s, 0.42 * s, 0.34 * s),
		deepHair,
		CFrame.new(0, -0.04 * s, 0.46 * s) * CFrame.Angles(math.rad(8), 0, 0),
		Enum.PartType.Ball
	)
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		makeCosmeticPart(
			container,
			head,
			"HatHairSide_" .. tag,
			Vector3.new(0.18 * s, 0.36 * s, 0.48 * s),
			hairColor,
			CFrame.new(sx * 0.56 * s, 0.06 * s, -0.04 * s),
			Enum.PartType.Ball
		)
	end
end

-- 9 Volumetric 3D Sculpted SmoothPlastic Hairstyles welded to Head (-Z = front face, +Z = back)
local function attachSculpted3DHair(
	container: Instance,
	head: BasePart,
	s: number,
	hairColor: Color3,
	hairStyle: string,
	accentTieColor: Color3?
)
	local highlightHair = hairColor:Lerp(Color3.fromRGB(255, 236, 214), 0.12)
	local deepHair = hairColor:Lerp(Color3.fromRGB(16, 12, 10), 0.20)
	local tieCol = accentTieColor or Color3.fromRGB(196, 58, 68)

	if hairStyle == "CurlyAfro" then
		-- Lush volumetric multi-puff curly afro crown framing temples and nape
		makeCosmeticPart(
			container,
			head,
			"AfroCoreCrown",
			Vector3.new(1.56 * s, 0.96 * s, 1.54 * s),
			hairColor,
			CFrame.new(0, 0.44 * s, 0.04 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"AfroTopPuff",
			Vector3.new(1.24 * s, 0.54 * s, 1.22 * s),
			highlightHair,
			CFrame.new(0, 0.74 * s, -0.02 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"AfroFrontCurl",
			Vector3.new(1.14 * s, 0.36 * s, 0.48 * s),
			highlightHair,
			CFrame.new(0, 0.50 * s, -0.52 * s) * CFrame.Angles(math.rad(10), 0, 0),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "AfroSidePuffL" else "AfroSidePuffR",
				Vector3.new(0.48 * s, 0.78 * s, 1.18 * s),
				deepHair,
				CFrame.new(sx * 0.62 * s, 0.28 * s, 0.05 * s),
				Enum.PartType.Ball
			)
		end
		makeCosmeticPart(
			container,
			head,
			"AfroBackVolume",
			Vector3.new(1.36 * s, 0.84 * s, 0.58 * s),
			deepHair,
			CFrame.new(0, 0.16 * s, 0.54 * s),
			Enum.PartType.Ball
		)
		return
	elseif hairStyle == "TexturedFade" then
		-- Sharp skin-fade low temple taper + sculpted high-top textured crown
		makeCosmeticPart(
			container,
			head,
			"FadeLowerShadow",
			Vector3.new(1.26 * s, 0.42 * s, 1.26 * s),
			deepHair,
			CFrame.new(0, 0.32 * s, 0.03 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"FadeHighTopCore",
			Vector3.new(1.14 * s, 0.46 * s, 1.18 * s),
			hairColor,
			CFrame.new(0, 0.58 * s, -0.02 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"FadeFrontLineup",
			Vector3.new(0.96 * s, 0.24 * s, 0.36 * s),
			highlightHair,
			CFrame.new(0, 0.52 * s, -0.48 * s),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "FadeSideburnL" else "FadeSideburnR",
				Vector3.new(0.11 * s, 0.26 * s, 0.16 * s),
				deepHair,
				CFrame.new(sx * 0.58 * s, 0.04 * s, -0.22 * s)
			)
		end
		return
	end

	-- Shared rounded crown cap & upper nape base for the remaining 7 sculpted styles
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
	elseif hairStyle == "HighPonytail" then
		-- Sleek swept front bangs + colored hairband + 2-segment arched ponytail cascade
		makeCosmeticPart(
			container,
			head,
			"PonyFrontSweep",
			Vector3.new(0.92 * s, 0.22 * s, 0.34 * s),
			highlightHair,
			CFrame.new(0.06 * s, 0.46 * s, -0.48 * s) * CFrame.Angles(math.rad(8), math.rad(-6), math.rad(-7)),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "PonyTempleWispL" else "PonyTempleWispR",
				Vector3.new(0.20 * s, 0.48 * s, 0.52 * s),
				hairColor,
				CFrame.new(sx * 0.56 * s, 0.14 * s, -0.04 * s),
				Enum.PartType.Ball
			)
		end
		makeCosmeticPart(
			container,
			head,
			"PonytailBand",
			Vector3.new(0.32 * s, 0.26 * s, 0.26 * s),
			tieCol,
			CFrame.new(0, 0.38 * s, 0.58 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"PonytailUpperArc",
			Vector3.new(0.42 * s, 0.48 * s, 0.54 * s),
			highlightHair,
			CFrame.new(0, 0.32 * s, 0.80 * s) * CFrame.Angles(math.rad(-26), 0, 0),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"PonytailLowerTail",
			Vector3.new(0.34 * s, 0.78 * s, 0.36 * s),
			deepHair,
			CFrame.new(0, -0.18 * s, 0.94 * s) * CFrame.Angles(math.rad(14), 0, 0),
			Enum.PartType.Ball
		)
	elseif hairStyle == "SculptedBun" then
		-- Neat parted bangs + scrunchie tie + sculpted high-back chignon bun
		makeCosmeticPart(
			container,
			head,
			"BunPartedBangL",
			Vector3.new(0.54 * s, 0.20 * s, 0.30 * s),
			highlightHair,
			CFrame.new(-0.24 * s, 0.45 * s, -0.49 * s) * CFrame.Angles(math.rad(8), math.rad(12), math.rad(12)),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"BunPartedBangR",
			Vector3.new(0.54 * s, 0.20 * s, 0.30 * s),
			hairColor,
			CFrame.new(0.24 * s, 0.45 * s, -0.49 * s) * CFrame.Angles(math.rad(8), math.rad(-12), math.rad(-12)),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "BunSideSweepL" else "BunSideSweepR",
				Vector3.new(0.20 * s, 0.44 * s, 0.54 * s),
				hairColor,
				CFrame.new(sx * 0.56 * s, 0.16 * s, 0.02 * s),
				Enum.PartType.Ball
			)
		end
		makeCosmeticPart(
			container,
			head,
			"BunScrunchieRing",
			Vector3.new(0.50 * s, 0.46 * s, 0.24 * s),
			tieCol,
			CFrame.new(0, 0.42 * s, 0.56 * s) * CFrame.Angles(math.rad(18), 0, 0),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"BunChignonSphere",
			Vector3.new(0.58 * s, 0.56 * s, 0.52 * s),
			highlightHair,
			CFrame.new(0, 0.48 * s, 0.74 * s),
			Enum.PartType.Ball
		)
	elseif hairStyle == "SweptBangs" then
		-- Fashionable diagonal layered swept bangs across forehead + feathered side layers
		makeCosmeticPart(
			container,
			head,
			"SweptBangMain",
			Vector3.new(0.94 * s, 0.28 * s, 0.38 * s),
			highlightHair,
			CFrame.new(0.12 * s, 0.44 * s, -0.50 * s) * CFrame.Angles(math.rad(12), math.rad(-10), math.rad(-12)),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"SweptBangAccent",
			Vector3.new(0.48 * s, 0.24 * s, 0.34 * s),
			hairColor,
			CFrame.new(-0.32 * s, 0.46 * s, -0.47 * s) * CFrame.Angles(math.rad(8), math.rad(14), math.rad(15)),
			Enum.PartType.Ball
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "SweptFeatherSideL" else "SweptFeatherSideR",
				Vector3.new(0.28 * s, 0.62 * s, 0.64 * s),
				hairColor,
				CFrame.new(sx * 0.56 * s, 0.08 * s, 0.02 * s) * CFrame.Angles(0, 0, math.rad(-sx * 6)),
				Enum.PartType.Ball
			)
		end
	elseif hairStyle == "KidTousled" then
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
		makeCosmeticPart(
			container,
			head,
			"HairDadQuiffMain",
			Vector3.new(0.84 * s, 0.27 * s, 0.44 * s),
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
		-- ShortClean: layered textured crop fringe + tapered temples
		makeCosmeticPart(
			container,
			head,
			"HairCitizenFringe",
			Vector3.new(0.96 * s, 0.24 * s, 0.38 * s),
			highlightHair,
			CFrame.new(0.04 * s, 0.48 * s, -0.46 * s) * CFrame.Angles(math.rad(6), 0, math.rad(-4)),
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

type FaceConfig = {
	Preset: string, -- "Dad" | "Mom" | "KidLeo" | "Girl" | "Heroic" | "Warm"
	IrisColor: Color3,
	FacialHair: string?, -- "None" | "Mustache" | "Beard" | "SantaBeard"
	HasCommsMic: boolean?,
	RosyCheeks: boolean?,
}

-- Expressive 3D sculpted ears, multi-layer eyes (sclera, lid, colored iris, dark pupil, white catchlight),
-- role-angled 3D eyebrows, sculpted nose bridge + tip, 3-part mouth, and mustache/beard/comms mic variations!
local function attachExpressive3DFace(
	container: Instance,
	head: BasePart,
	s: number,
	skinColor: Color3,
	browColor: Color3,
	cfg: FaceConfig
)
	for _, child in ipairs(head:GetChildren()) do
		if child:IsA("Decal") then
			child:Destroy()
		end
	end

	local isKid = (cfg.Preset == "KidLeo" or cfg.Preset == "Girl")
	local isMom = (cfg.Preset == "Mom" or cfg.Preset == "Girl")
	local isHeroic = (cfg.Preset == "Heroic")
	local eyeScale = if isKid then 1.16 else 1.0
	local eyeX = (if isKid then 0.20 else 0.205) * s
	local eyeY = (if isKid then 0.055 else 0.08) * s
	local irisCol = cfg.IrisColor
	local earTone = skinColor:Lerp(Color3.fromRGB(204, 130, 102), 0.16)
	local lashTone = browColor:Lerp(Color3.fromRGB(14, 12, 14), 0.45)

	-- Subtle sculpted 3D ears on left & right sides of head
	for _, sx in ipairs({ -1, 1 }) do
		local sideTag = if sx < 0 then "L" else "R"
		makeCosmeticPart(
			container,
			head,
			"FaceEar_" .. sideTag,
			Vector3.new(0.12 * s, 0.25 * s, 0.18 * s),
			earTone,
			CFrame.new(sx * 0.585 * s, 0.02 * s, -0.02 * s) * CFrame.Angles(math.rad(-5), math.rad(-sx * 12), 0),
			Enum.PartType.Ball
		)

		-- Crisp white sclera backing
		makeCosmeticPart(
			container,
			head,
			"FaceEyeSclera_" .. sideTag,
			Vector3.new(0.165 * eyeScale * s, 0.19 * eyeScale * s, 0.076 * s),
			Color3.fromRGB(248, 250, 255),
			CFrame.new(sx * eyeX, eyeY, -0.582 * s),
			Enum.PartType.Ball
		)
		-- Upper eyelid lash contour line
		makeCosmeticPart(
			container,
			head,
			"FaceEyelid_" .. sideTag,
			Vector3.new(0.172 * eyeScale * s, 0.034 * s, 0.076 * s),
			lashTone,
			CFrame.new(sx * eyeX, eyeY + 0.086 * eyeScale * s, -0.594 * s)
				* CFrame.Angles(0, math.rad(-sx * 10), math.rad(-sx * 3))
		)
		-- Colored iris
		makeCosmeticPart(
			container,
			head,
			"FaceEyeIris_" .. sideTag,
			Vector3.new(0.118 * eyeScale * s, 0.146 * eyeScale * s, 0.068 * s),
			irisCol,
			CFrame.new(sx * (eyeX * 0.96), eyeY, -0.606 * s),
			Enum.PartType.Ball
		)
		-- Dark pupil core
		makeCosmeticPart(
			container,
			head,
			"FaceEyePupil_" .. sideTag,
			Vector3.new(0.074 * eyeScale * s, 0.096 * eyeScale * s, 0.058 * s),
			Color3.fromRGB(16, 18, 24),
			CFrame.new(sx * (eyeX * 0.95), eyeY, -0.620 * s),
			Enum.PartType.Ball
		)
		-- Specular white catchlight eye sparkle
		makeCosmeticPart(
			container,
			head,
			"FaceEyeSparkle_" .. sideTag,
			Vector3.new(0.042 * eyeScale * s, 0.042 * eyeScale * s, 0.048 * s),
			Color3.fromRGB(255, 255, 255),
			CFrame.new(sx * eyeX - 0.025 * s, eyeY + 0.038 * s, -0.633 * s),
			Enum.PartType.Ball
		)

		-- Role-expressive sculpted 3D angled eyebrows (named LeftEyebrow / RightEyebrow for ApplyEmotionalExpression!)
		local browName = if sx < 0 then "LeftEyebrow" else "RightEyebrow"
		local browRollDeg = if isHeroic
			then (sx * 9.5) -- Determined / heroic inward tilt (sx=-1 -> -9.5, sx=+1 -> +9.5: inner ends lower!)
			elseif isMom then (-sx * 5.5) -- Warm arched lift
			elseif isKid then (-sx * 4.0)
			else (sx * 2.5)
		local browY = eyeY + (if isHeroic then 0.152 else 0.168) * eyeScale * s
		local browH = (if isHeroic then 0.064 elseif isMom then 0.048 else 0.056) * s
		local browPart = makeCosmeticPart(
			container,
			head,
			browName,
			Vector3.new(0.21 * s, browH, 0.078 * s),
			browColor:Lerp(Color3.fromRGB(18, 14, 12), 0.18),
			CFrame.new(sx * (eyeX * 1.01), browY, -0.585 * s)
				* CFrame.Angles(0, math.rad(-sx * 11), math.rad(browRollDeg))
		)
		browPart:SetAttribute("RestBrowY", browY)
		browPart:SetAttribute("RestBrowRollDeg", browRollDeg)
		browPart:SetAttribute("RestBrowH", browH)

		if cfg.RosyCheeks or isMom or isKid then
			makeCosmeticPart(
				container,
				head,
				"FaceRosyCheek_" .. sideTag,
				Vector3.new(0.125 * s, 0.072 * s, 0.058 * s),
				skinColor:Lerp(Color3.fromRGB(236, 118, 114), 0.34),
				CFrame.new(sx * 0.31 * s, eyeY - 0.13 * s, -0.555 * s) * CFrame.Angles(0, math.rad(-sx * 18), 0),
				Enum.PartType.Ball
			)
		end
	end

	-- Sculpted 3D nose bridge + rounded nose tip
	local noseTone = skinColor:Lerp(Color3.fromRGB(194, 124, 92), 0.22)
	makeCosmeticPart(
		container,
		head,
		"FaceNoseBridge",
		Vector3.new(0.066 * s, 0.135 * s, 0.076 * s),
		noseTone,
		CFrame.new(0, eyeY - 0.035 * s, -0.598 * s) * CFrame.Angles(math.rad(-14), 0, 0)
	)
	makeCosmeticPart(
		container,
		head,
		"FaceNose",
		Vector3.new(0.098 * s, 0.096 * s, 0.106 * s),
		noseTone,
		CFrame.new(0, eyeY - 0.108 * s, -0.620 * s),
		Enum.PartType.Ball
	)

	-- Expressive 3-segment sculpted 3D mouth / smile (named FaceMouth + FaceSmileCornerL/R for ApplyEmotionalExpression)
	local smileCol = if isMom
		then Color3.fromRGB(194, 86, 84)
		else skinColor:Lerp(Color3.fromRGB(142, 64, 58), 0.56)
	local smileY = eyeY - (if isKid then 0.24 else 0.255) * s
	local mouthPart = makeCosmeticPart(
		container,
		head,
		"FaceMouth",
		Vector3.new((if isKid then 0.19 else 0.18) * s, 0.048 * s, 0.074 * s),
		smileCol,
		CFrame.new(0, smileY, -0.598 * s)
	)
	mouthPart:SetAttribute("BaseMouthColor", smileCol)
	mouthPart:SetAttribute("RestMouthY", smileY)

	local cornerLift = if isHeroic then 0.012 else 0.024
	local cornerTilt = if isHeroic then 14 else 24
	for _, sx in ipairs({ -1, 1 }) do
		makeCosmeticPart(
			container,
			head,
			if sx < 0 then "FaceSmileCornerL" else "FaceSmileCornerR",
			Vector3.new(0.092 * s, 0.045 * s, 0.072 * s),
			smileCol,
			CFrame.new(sx * 0.112 * s, smileY + cornerLift * s, -0.588 * s)
				* CFrame.Angles(0, math.rad(-sx * 12), math.rad(sx * cornerTilt))
		)
	end

	-- Optional sculpted 3D facial hair (Mustache / Trimmed Beard / Full Santa Beard)
	local fHair = cfg.FacialHair
	if fHair == "Mustache" or fHair == "Beard" then
		local beardCol = browColor:Lerp(Color3.fromRGB(24, 18, 14), 0.12)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "FaceMustacheL" else "FaceMustacheR",
				Vector3.new(0.16 * s, 0.068 * s, 0.088 * s),
				beardCol,
				CFrame.new(sx * 0.074 * s, smileY + 0.068 * s, -0.606 * s)
					* CFrame.Angles(0, math.rad(-sx * 8), math.rad(-sx * 14)),
				Enum.PartType.Ball
			)
		end
		if fHair == "Beard" then
			makeCosmeticPart(
				container,
				head,
				"FaceBeardChin",
				Vector3.new(0.46 * s, 0.22 * s, 0.26 * s),
				beardCol,
				CFrame.new(0, smileY - 0.13 * s, -0.50 * s),
				Enum.PartType.Ball
			)
			for _, sx in ipairs({ -1, 1 }) do
				makeCosmeticPart(
					container,
					head,
					if sx < 0 then "FaceBeardJawL" else "FaceBeardJawR",
					Vector3.new(0.16 * s, 0.30 * s, 0.42 * s),
					beardCol,
					CFrame.new(sx * 0.48 * s, smileY - 0.02 * s, -0.28 * s)
						* CFrame.Angles(math.rad(22), math.rad(-sx * 24), 0),
					Enum.PartType.Ball
				)
			end
		end
	elseif fHair == "SantaBeard" then
		local snowWhite = Color3.fromRGB(244, 246, 250)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "SantaMustacheL" else "SantaMustacheR",
				Vector3.new(0.24 * s, 0.10 * s, 0.12 * s),
				snowWhite,
				CFrame.new(sx * 0.11 * s, smileY + 0.06 * s, -0.62 * s)
					* CFrame.Angles(0, 0, math.rad(-sx * 16)),
				Enum.PartType.Ball
			)
		end
		makeCosmeticPart(
			container,
			head,
			"SantaFullBeard",
			Vector3.new(0.88 * s, 0.62 * s, 0.46 * s),
			snowWhite,
			CFrame.new(0, smileY - 0.26 * s, -0.46 * s) * CFrame.Angles(math.rad(-10), 0, 0),
			Enum.PartType.Ball
		)
	end

	-- Optional 3D Tactical Comms Headset Boom Mic (Military, Commander, Tactical Police)
	if cfg.HasCommsMic then
		local micMetal = Color3.fromRGB(36, 40, 48)
		makeCosmeticPart(
			container,
			head,
			"CommsEarpiece",
			Vector3.new(0.14 * s, 0.24 * s, 0.22 * s),
			micMetal,
			CFrame.new(0.595 * s, 0.02 * s, -0.02 * s),
			Enum.PartType.Ball,
			Enum.Material.Metal
		)
		makeCosmeticPart(
			container,
			head,
			"CommsBoomArm",
			Vector3.new(0.045 * s, 0.045 * s, 0.56 * s),
			micMetal,
			CFrame.new(0.44 * s, -0.10 * s, -0.34 * s) * CFrame.Angles(math.rad(16), math.rad(28), 0),
			nil,
			Enum.Material.Metal
		)
		makeCosmeticPart(
			container,
			head,
			"CommsMicTip",
			Vector3.new(0.095 * s, 0.08 * s, 0.11 * s),
			Color3.fromRGB(24, 26, 30),
			CFrame.new(0.19 * s, smileY + 0.01 * s, -0.605 * s),
			Enum.PartType.Ball
		)
	end
end

-- 1. FIREFIGHTER: Bunker turnout coat + high-vis lime/silver horizontal stripes on torso/sleeves/cuffs + SCBA tank + 3D Brimmed Firefighter Helmet
local function attachFirefighterGear(
	container: Instance,
	root: BasePart,
	lowerTorso: BasePart,
	head: BasePart,
	leftArm: BasePart,
	rightArm: BasePart,
	leftLeg: BasePart,
	rightLeg: BasePart,
	s: number,
	rng: Random,
	coatColor: Color3,
	hairColor: Color3
)
	local hiVisLime = Color3.fromRGB(220, 246, 54)
	local silverReflect = Color3.fromRGB(226, 234, 244)
	local darkTrim = Color3.fromRGB(36, 38, 44)
	local brassCol = Color3.fromRGB(218, 176, 62)

	-- Raised Nomex storm collar + dark front storm flap with brass clasps
	makeCosmeticPart(
		container,
		root,
		"FireStormCollar",
		Vector3.new(1.14 * s, 0.28 * s, 1.04 * s),
		darkTrim,
		CFrame.new(0, 0.67 * s, 0.02 * s),
		Enum.PartType.Ball,
		Enum.Material.Fabric
	)
	makeCosmeticPart(
		container,
		root,
		"FireStormFlap",
		Vector3.new(0.24 * s, 1.26 * s, 0.08 * s),
		darkTrim,
		CFrame.new(0, 0.02 * s, -0.45 * s),
		nil,
		Enum.Material.Fabric
	)
	makeCosmeticPart(
		container,
		root,
		"FireChestClaspTop",
		Vector3.new(0.16 * s, 0.07 * s, 0.09 * s),
		brassCol,
		CFrame.new(0, 0.34 * s, -0.47 * s),
		nil,
		Enum.Material.Metal
	)
	makeCosmeticPart(
		container,
		root,
		"FireChestRadio",
		Vector3.new(0.18 * s, 0.30 * s, 0.14 * s),
		Color3.fromRGB(28, 30, 36),
		CFrame.new(-0.46 * s, 0.24 * s, -0.48 * s)
	)

	-- High-visibility lime-yellow & silver horizontal reflective stripes around Torso & Turnout Coat Skirt
	makeCosmeticPart(
		container,
		root,
		"FireHiVisChestLime",
		Vector3.new(1.69 * s, 0.20 * s, 0.97 * s),
		hiVisLime,
		CFrame.new(0, -0.18 * s, 0),
		nil,
		Enum.Material.SmoothPlastic,
		0.18
	)
	makeCosmeticPart(
		container,
		root,
		"FireHiVisChestSilver",
		Vector3.new(1.705 * s, 0.075 * s, 0.985 * s),
		silverReflect,
		CFrame.new(0, -0.18 * s, 0),
		nil,
		Enum.Material.SmoothPlastic,
		0.32
	)
	-- Extended turnout coat skirt on LowerTorso with lower reflective band
	makeCosmeticPart(
		container,
		lowerTorso,
		"FireTurnoutSkirt",
		Vector3.new(1.56 * s, 0.56 * s, 0.92 * s),
		coatColor,
		CFrame.new(0, 0.06 * s, 0),
		nil,
		Enum.Material.Fabric
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"FireHiVisHemLime",
		Vector3.new(1.59 * s, 0.16 * s, 0.95 * s),
		hiVisLime,
		CFrame.new(0, -0.04 * s, 0),
		nil,
		Enum.Material.SmoothPlastic,
		0.18
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"FireHiVisHemSilver",
		Vector3.new(1.605 * s, 0.06 * s, 0.965 * s),
		silverReflect,
		CFrame.new(0, -0.04 * s, 0),
		nil,
		Enum.Material.SmoothPlastic,
		0.32
	)

	-- Reflective sleeve bands on both arms & reflective trouser cuff bands on both legs
	for _, arm in ipairs({ leftArm, rightArm }) do
		makeCosmeticPart(
			container,
			arm,
			"FireSleeveLime",
			Vector3.new(0.62 * s, 0.16 * s, 0.62 * s),
			hiVisLime,
			CFrame.new(0, -0.36 * s, 0),
			nil,
			Enum.Material.SmoothPlastic,
			0.18
		)
		makeCosmeticPart(
			container,
			arm,
			"FireSleeveSilver",
			Vector3.new(0.635 * s, 0.06 * s, 0.635 * s),
			silverReflect,
			CFrame.new(0, -0.36 * s, 0),
			nil,
			Enum.Material.SmoothPlastic,
			0.32
		)
	end
	for _, leg in ipairs({ leftLeg, rightLeg }) do
		makeCosmeticPart(
			container,
			leg,
			"FirePantLime",
			Vector3.new(0.74 * s, 0.16 * s, 0.74 * s),
			hiVisLime,
			CFrame.new(0, -0.58 * s, 0),
			nil,
			Enum.Material.SmoothPlastic,
			0.18
		)
		makeCosmeticPart(
			container,
			leg,
			"FirePantSilver",
			Vector3.new(0.755 * s, 0.06 * s, 0.755 * s),
			silverReflect,
			CFrame.new(0, -0.58 * s, 0),
			nil,
			Enum.Material.SmoothPlastic,
			0.32
		)
	end

	-- Back-mounted SCBA Oxygen Tank + Harness Backplate + Shoulder Straps
	makeCosmeticPart(
		container,
		root,
		"SCBABackplate",
		Vector3.new(0.92 * s, 1.12 * s, 0.16 * s),
		darkTrim,
		CFrame.new(0, 0.04 * s, 0.50 * s)
	)
	for _, sx in ipairs({ -1, 1 }) do
		makeCosmeticPart(
			container,
			root,
			if sx < 0 then "SCBAStrapL" else "SCBAStrapR",
			Vector3.new(0.16 * s, 1.24 * s, 0.98 * s),
			darkTrim,
			CFrame.new(sx * 0.48 * s, 0.08 * s, 0)
		)
	end
	makeCosmeticPart(
		container,
		root,
		"SCBATankCylinder",
		Vector3.new(1.14 * s, 0.52 * s, 0.52 * s),
		Color3.fromRGB(238, 194, 38),
		CFrame.new(0, 0.08 * s, 0.78 * s) * CFrame.Angles(0, 0, math.rad(90)),
		Enum.PartType.Cylinder,
		Enum.Material.Metal,
		0.14
	)
	makeCosmeticPart(
		container,
		root,
		"SCBATankBand",
		Vector3.new(0.55 * s, 0.14 * s, 0.55 * s),
		darkTrim,
		CFrame.new(0, 0.08 * s, 0.78 * s),
		Enum.PartType.Ball
	)
	makeCosmeticPart(
		container,
		root,
		"SCBAValveDome",
		Vector3.new(0.46 * s, 0.24 * s, 0.46 * s),
		Color3.fromRGB(186, 196, 208),
		CFrame.new(0, 0.66 * s, 0.78 * s),
		Enum.PartType.Ball,
		Enum.Material.Metal,
		0.20
	)

	-- Sculpted 3D Brimmed Firefighter Helmet + Rear Neck Guard + Front Gold/Leather Badge Shield
	attachUnderHatHairRim(container, head, s, hairColor)
	local helmetCol = if rng:NextNumber() < 0.72
		then Color3.fromRGB(198, 34, 36) -- Classic fire-engine red
		else Color3.fromRGB(228, 182, 34) -- Battalion chief yellow
	makeCosmeticPart(
		container,
		head,
		"FireHelmetDome",
		Vector3.new(1.36 * s, 0.70 * s, 1.44 * s),
		helmetCol,
		CFrame.new(0, 0.46 * s, 0.03 * s),
		Enum.PartType.Ball,
		Enum.Material.SmoothPlastic,
		0.10
	)
	makeCosmeticPart(
		container,
		head,
		"FireHelmetCombRidge",
		Vector3.new(0.18 * s, 0.26 * s, 1.18 * s),
		helmetCol,
		CFrame.new(0, 0.76 * s, 0.02 * s),
		Enum.PartType.Ball,
		Enum.Material.SmoothPlastic,
		0.10
	)
	makeCosmeticPart(
		container,
		head,
		"FireHelmetBrim",
		Vector3.new(1.66 * s, 0.11 * s, 1.96 * s),
		helmetCol,
		CFrame.new(0, 0.28 * s, 0.12 * s) * CFrame.Angles(math.rad(-7), 0, 0),
		Enum.PartType.Ball,
		Enum.Material.SmoothPlastic,
		0.08
	)
	makeCosmeticPart(
		container,
		head,
		"FireHelmetNeckGuard",
		Vector3.new(1.26 * s, 0.46 * s, 0.14 * s),
		darkTrim,
		CFrame.new(0, 0.02 * s, 0.78 * s) * CFrame.Angles(math.rad(24), 0, 0),
		nil,
		Enum.Material.Fabric
	)
	makeCosmeticPart(
		container,
		head,
		"FireHelmetFrontShield",
		Vector3.new(0.42 * s, 0.44 * s, 0.12 * s),
		darkTrim,
		CFrame.new(0, 0.52 * s, -0.68 * s) * CFrame.Angles(math.rad(10), 0, 0)
	)
	makeCosmeticPart(
		container,
		head,
		"FireHelmetGoldCrest",
		Vector3.new(0.28 * s, 0.30 * s, 0.08 * s),
		brassCol,
		CFrame.new(0, 0.52 * s, -0.73 * s) * CFrame.Angles(math.rad(10), 0, 0),
		nil,
		Enum.Material.Metal,
		0.22
	)
end

-- 2. POLICE / COP: Dark navy uniform + gold 3D shield badge + epaulets + peaked 3D octagonal visor cap + duty belt with radio & holster
local function attachPoliceGear(
	container: Instance,
	root: BasePart,
	lowerTorso: BasePart,
	head: BasePart,
	s: number,
	rng: Random,
	hairColor: Color3
)
	local navyCap = Color3.fromRGB(24, 36, 66)
	local darkLeather = Color3.fromRGB(22, 24, 30)
	local goldBadge = Color3.fromRGB(236, 192, 58)
	local silverCol = Color3.fromRGB(204, 212, 224)
	local hiVisOption = (rng:NextNumber() < 0.28)

	-- Button placket / dark tie + uniform collar + shoulder epaulets
	makeCosmeticPart(
		container,
		root,
		"PoliceTiePlacket",
		Vector3.new(0.18 * s, 1.16 * s, 0.07 * s),
		Color3.fromRGB(16, 22, 36),
		CFrame.new(0, 0.04 * s, -0.45 * s)
	)
	makeCosmeticPart(
		container,
		root,
		"PoliceUniformCollar",
		Vector3.new(0.96 * s, 0.22 * s, 0.94 * s),
		navyCap,
		CFrame.new(0, 0.64 * s, 0.01 * s),
		Enum.PartType.Ball
	)
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		makeCosmeticPart(
			container,
			root,
			"PoliceEpaulet_" .. tag,
			Vector3.new(0.52 * s, 0.08 * s, 0.30 * s),
			if hiVisOption then Color3.fromRGB(214, 240, 56) else Color3.fromRGB(18, 28, 52),
			CFrame.new(sx * 0.64 * s, 0.68 * s, 0) * CFrame.Angles(0, 0, math.rad(-sx * 6))
		)
		makeCosmeticPart(
			container,
			root,
			"PolicePocket_" .. tag,
			Vector3.new(0.36 * s, 0.32 * s, 0.06 * s),
			Color3.fromRGB(20, 32, 58),
			CFrame.new(sx * 0.44 * s, 0.14 * s, -0.45 * s)
		)
	end
	if hiVisOption then
		makeCosmeticPart(
			container,
			root,
			"PoliceHiVisBand",
			Vector3.new(1.68 * s, 0.16 * s, 0.96 * s),
			Color3.fromRGB(214, 240, 56),
			CFrame.new(0, -0.26 * s, 0),
			nil,
			Enum.Material.SmoothPlastic,
			0.16
		)
	end

	-- Gold 3D Shield Badge on Left Chest + Silver Nameplate on Right Chest
	makeCosmeticPart(
		container,
		root,
		"PoliceGoldShield",
		Vector3.new(0.22 * s, 0.27 * s, 0.08 * s),
		goldBadge,
		CFrame.new(-0.44 * s, 0.34 * s, -0.47 * s),
		Enum.PartType.Ball,
		Enum.Material.Metal,
		0.25
	)
	makeCosmeticPart(
		container,
		root,
		"PoliceNameplate",
		Vector3.new(0.28 * s, 0.07 * s, 0.06 * s),
		silverCol,
		CFrame.new(0.44 * s, 0.34 * s, -0.47 * s),
		nil,
		Enum.Material.Metal,
		0.20
	)

	-- Police Duty Belt with Silver Buckle, Hip Holster, Utility Pouch & Radio
	makeCosmeticPart(
		container,
		lowerTorso,
		"PoliceDutyBelt",
		Vector3.new(1.56 * s, 0.20 * s, 0.94 * s),
		darkLeather,
		CFrame.new(0, 0.20 * s, 0)
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"PoliceBeltBuckle",
		Vector3.new(0.24 * s, 0.21 * s, 0.08 * s),
		silverCol,
		CFrame.new(0, 0.20 * s, -0.45 * s),
		nil,
		Enum.Material.Metal,
		0.22
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"PoliceHipHolster",
		Vector3.new(0.22 * s, 0.44 * s, 0.32 * s),
		darkLeather,
		CFrame.new(0.82 * s, 0.06 * s, -0.04 * s) * CFrame.Angles(math.rad(10), 0, 0)
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"PoliceDutyRadio",
		Vector3.new(0.18 * s, 0.36 * s, 0.22 * s),
		darkLeather,
		CFrame.new(-0.80 * s, 0.14 * s, 0.12 * s)
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"PoliceRadioAntenna",
		Vector3.new(0.04 * s, 0.32 * s, 0.04 * s),
		darkLeather,
		CFrame.new(-0.80 * s, 0.44 * s, 0.16 * s)
	)

	-- Peaked 3D Octagonal Police Visor Cap with Gold Front Shield Emblem
	attachUnderHatHairRim(container, head, s, hairColor)
	makeCosmeticPart(
		container,
		head,
		"PoliceCapBand",
		Vector3.new(1.24 * s, 0.26 * s, 1.24 * s),
		darkLeather,
		CFrame.new(0, 0.40 * s, 0),
		Enum.PartType.Ball
	)
	makeCosmeticPart(
		container,
		head,
		"PoliceCapOctCrownA",
		Vector3.new(1.42 * s, 0.26 * s, 1.44 * s),
		navyCap,
		CFrame.new(0, 0.58 * s, -0.02 * s) * CFrame.Angles(math.rad(5), 0, 0)
	)
	makeCosmeticPart(
		container,
		head,
		"PoliceCapOctCrownB",
		Vector3.new(1.38 * s, 0.26 * s, 1.38 * s),
		navyCap,
		CFrame.new(0, 0.58 * s, -0.02 * s) * CFrame.Angles(math.rad(5), math.rad(45), 0)
	)
	makeCosmeticPart(
		container,
		head,
		"PoliceCapVisorPeak",
		Vector3.new(1.16 * s, 0.09 * s, 0.64 * s),
		darkLeather,
		CFrame.new(0, 0.32 * s, -0.66 * s) * CFrame.Angles(math.rad(14), 0, 0),
		Enum.PartType.Ball,
		Enum.Material.SmoothPlastic,
		0.16
	)
	makeCosmeticPart(
		container,
		head,
		"PoliceCapGoldStrap",
		Vector3.new(1.04 * s, 0.06 * s, 0.14 * s),
		goldBadge,
		CFrame.new(0, 0.36 * s, -0.58 * s),
		nil,
		Enum.Material.Metal
	)
	makeCosmeticPart(
		container,
		head,
		"PoliceCapGoldEmblem",
		Vector3.new(0.24 * s, 0.26 * s, 0.10 * s),
		goldBadge,
		CFrame.new(0, 0.54 * s, -0.68 * s) * CFrame.Angles(math.rad(6), 0, 0),
		Enum.PartType.Ball,
		Enum.Material.Metal,
		0.25
	)
end

-- 3. PARAMEDIC / MEDIC / NURSE: Crisp white/teal trauma jacket + 3D Medical Cross emblem + stethoscope + trauma satchel + reflective sleeve bands
local function attachMedicGear(
	container: Instance,
	root: BasePart,
	lowerTorso: BasePart,
	leftArm: BasePart,
	rightArm: BasePart,
	s: number,
	role: string
)
	local isParamedic = (role == "Paramedic")
	local crossColor = if isParamedic then Color3.fromRGB(224, 38, 44) else Color3.fromRGB(32, 162, 118)
	local badgeBack = Color3.fromRGB(246, 250, 255)
	local silverReflect = Color3.fromRGB(222, 232, 242)
	local tubeDark = Color3.fromRGB(34, 40, 48)
	local satchelCol = if isParamedic then Color3.fromRGB(204, 38, 44) else Color3.fromRGB(28, 134, 116)

	-- Trauma jacket front zip + contrasting upper chest yoke
	makeCosmeticPart(
		container,
		root,
		"MedicYokePanel",
		Vector3.new(1.66 * s, 0.42 * s, 0.94 * s),
		if isParamedic then Color3.fromRGB(242, 248, 252) else Color3.fromRGB(32, 148, 126),
		CFrame.new(0, 0.46 * s, 0)
	)
	makeCosmeticPart(
		container,
		root,
		"MedicFrontZipper",
		Vector3.new(0.10 * s, 1.32 * s, 0.06 * s),
		tubeDark,
		CFrame.new(0, 0, -0.45 * s)
	)

	-- 3D Medical Cross Emblem on Left Chest
	makeCosmeticPart(
		container,
		root,
		"MedCrossBacking",
		Vector3.new(0.34 * s, 0.34 * s, 0.06 * s),
		badgeBack,
		CFrame.new(-0.44 * s, 0.34 * s, -0.47 * s),
		Enum.PartType.Ball
	)
	makeCosmeticPart(
		container,
		root,
		"MedCrossVert",
		Vector3.new(0.09 * s, 0.24 * s, 0.08 * s),
		crossColor,
		CFrame.new(-0.44 * s, 0.34 * s, -0.48 * s)
	)
	makeCosmeticPart(
		container,
		root,
		"MedCrossHoriz",
		Vector3.new(0.24 * s, 0.09 * s, 0.08 * s),
		crossColor,
		CFrame.new(-0.44 * s, 0.34 * s, -0.48 * s)
	)

	-- Draped 3D Stethoscope around neck & chest
	for _, sx in ipairs({ -1, 1 }) do
		makeCosmeticPart(
			container,
			root,
			if sx < 0 then "StethoscopeTubeL" else "StethoscopeTubeR",
			Vector3.new(0.08 * s, 0.62 * s, 0.10 * s),
			tubeDark,
			CFrame.new(sx * 0.30 * s, 0.36 * s, -0.46 * s) * CFrame.Angles(0, 0, math.rad(sx * 12))
		)
	end
	makeCosmeticPart(
		container,
		root,
		"StethoscopeDisc",
		Vector3.new(0.16 * s, 0.16 * s, 0.09 * s),
		silverReflect,
		CFrame.new(0.34 * s, 0.04 * s, -0.48 * s),
		Enum.PartType.Ball,
		Enum.Material.Metal,
		0.24
	)

	-- Crossbody Trauma Pouch Satchel on Hip + Waist Belt
	makeCosmeticPart(
		container,
		root,
		"TraumaSatchelStrap",
		Vector3.new(0.14 * s, 1.56 * s, 0.96 * s),
		tubeDark,
		CFrame.new(0, -0.04 * s, 0) * CFrame.Angles(0, 0, math.rad(34))
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"TraumaSatchelBag",
		Vector3.new(0.36 * s, 0.48 * s, 0.64 * s),
		satchelCol,
		CFrame.new(0.84 * s, 0.04 * s, 0.02 * s)
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"TraumaSatchelCrossV",
		Vector3.new(0.06 * s, 0.22 * s, 0.08 * s),
		badgeBack,
		CFrame.new(1.01 * s, 0.04 * s, 0.02 * s)
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"TraumaSatchelCrossH",
		Vector3.new(0.06 * s, 0.08 * s, 0.22 * s),
		badgeBack,
		CFrame.new(1.01 * s, 0.04 * s, 0.02 * s)
	)

	-- Reflective EMS bands on both sleeves
	for _, arm in ipairs({ leftArm, rightArm }) do
		makeCosmeticPart(
			container,
			arm,
			"MedicSleeveReflect",
			Vector3.new(0.62 * s, 0.14 * s, 0.62 * s),
			silverReflect,
			CFrame.new(0, 0.18 * s, 0),
			nil,
			Enum.Material.SmoothPlastic,
			0.28
		)
	end
end

-- 4. SCIENTIST: Tailored white 3D lab coat with open lapels over colored dress shirt & tie + ID badge lanyard + pocket pens + 3D Eyeglasses / Lab Goggles
local function attachScientistGear(
	container: Instance,
	root: BasePart,
	lowerTorso: BasePart,
	head: BasePart,
	s: number,
	rng: Random,
	shirtColor: Color3
)
	local labWhite = Color3.fromRGB(244, 248, 252)
	local coatShadow = Color3.fromRGB(220, 228, 238)
	local tieColor = pick(rng, {
		Color3.fromRGB(168, 38, 48),
		Color3.fromRGB(28, 62, 124),
		Color3.fromRGB(32, 118, 92),
		Color3.fromRGB(92, 54, 134),
	})

	-- Colored inner dress shirt V-insert + 3D Necktie + Open White Lab Coat Lapels
	makeCosmeticPart(
		container,
		root,
		"LabInnerShirt",
		Vector3.new(0.66 * s, 1.28 * s, 0.06 * s),
		shirtColor,
		CFrame.new(0, 0.02 * s, -0.45 * s)
	)
	makeCosmeticPart(
		container,
		root,
		"LabTieBlade",
		Vector3.new(0.15 * s, 0.88 * s, 0.08 * s),
		tieColor,
		CFrame.new(0, 0.10 * s, -0.47 * s)
	)
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		makeCosmeticPart(
			container,
			root,
			"LabCoatLapel_" .. tag,
			Vector3.new(0.22 * s, 1.18 * s, 0.10 * s),
			coatShadow,
			CFrame.new(sx * 0.36 * s, 0.06 * s, -0.47 * s) * CFrame.Angles(0, 0, math.rad(-sx * 8))
		)
		-- Extended open white lab coat lower skirt flaps framing trousers
		makeCosmeticPart(
			container,
			lowerTorso,
			"LabCoatSkirt_" .. tag,
			Vector3.new(0.58 * s, 0.78 * s, 0.92 * s),
			labWhite,
			CFrame.new(sx * 0.48 * s, -0.06 * s, 0.02 * s)
		)
	end
	makeCosmeticPart(
		container,
		lowerTorso,
		"LabCoatSkirtBack",
		Vector3.new(1.52 * s, 0.78 * s, 0.22 * s),
		labWhite,
		CFrame.new(0, -0.06 * s, 0.38 * s)
	)

	-- Left breast pocket + 2 colored pocket pens
	makeCosmeticPart(
		container,
		root,
		"LabBreastPocket",
		Vector3.new(0.32 * s, 0.34 * s, 0.07 * s),
		coatShadow,
		CFrame.new(-0.54 * s, 0.16 * s, -0.47 * s)
	)
	makeCosmeticPart(
		container,
		root,
		"LabPocketPenBlue",
		Vector3.new(0.045 * s, 0.16 * s, 0.045 * s),
		Color3.fromRGB(36, 118, 224),
		CFrame.new(-0.49 * s, 0.34 * s, -0.48 * s)
	)
	makeCosmeticPart(
		container,
		root,
		"LabPocketPenRed",
		Vector3.new(0.045 * s, 0.15 * s, 0.045 * s),
		Color3.fromRGB(218, 48, 52),
		CFrame.new(-0.57 * s, 0.33 * s, -0.48 * s)
	)

	-- Hanging ID Badge Lanyard
	for _, sx in ipairs({ -1, 1 }) do
		makeCosmeticPart(
			container,
			root,
			if sx < 0 then "LabLanyardL" else "LabLanyardR",
			Vector3.new(0.055 * s, 0.68 * s, 0.06 * s),
			Color3.fromRGB(36, 134, 214),
			CFrame.new(sx * 0.16 * s, 0.28 * s, -0.48 * s) * CFrame.Angles(0, 0, math.rad(-sx * 13))
		)
	end
	makeCosmeticPart(
		container,
		root,
		"LabIDCard",
		Vector3.new(0.24 * s, 0.32 * s, 0.05 * s),
		Color3.fromRGB(246, 250, 255),
		CFrame.new(0, -0.14 * s, -0.49 * s)
	)
	makeCosmeticPart(
		container,
		root,
		"LabIDHeader",
		Vector3.new(0.24 * s, 0.08 * s, 0.055 * s),
		Color3.fromRGB(36, 168, 232),
		CFrame.new(0, -0.02 * s, -0.495 * s)
	)

	-- 3D Rimmed Eyeglasses (55%) or Protective Translucent Lab Goggles (45%)
	local frameDark = Color3.fromRGB(28, 32, 40)
	local eyeY = 0.08 * s
	if rng:NextNumber() < 0.55 then
		makeCosmeticPart(
			container,
			head,
			"GlassesBridge",
			Vector3.new(0.14 * s, 0.04 * s, 0.05 * s),
			frameDark,
			CFrame.new(0, eyeY + 0.02 * s, -0.64 * s)
		)
		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			makeCosmeticPart(
				container,
				head,
				"GlassesLens_" .. tag,
				Vector3.new(0.24 * s, 0.20 * s, 0.03 * s),
				Color3.fromRGB(186, 230, 255),
				CFrame.new(sx * 0.205 * s, eyeY, -0.645 * s),
				nil,
				Enum.Material.Glass,
				0.15,
				0.60
			)
			makeCosmeticPart(
				container,
				head,
				"GlassesTopRim_" .. tag,
				Vector3.new(0.26 * s, 0.042 * s, 0.05 * s),
				frameDark,
				CFrame.new(sx * 0.205 * s, eyeY + 0.10 * s, -0.645 * s)
			)
			makeCosmeticPart(
				container,
				head,
				"GlassesArm_" .. tag,
				Vector3.new(0.04 * s, 0.04 * s, 0.62 * s),
				frameDark,
				CFrame.new(sx * 0.48 * s, eyeY + 0.06 * s, -0.32 * s) * CFrame.Angles(0, math.rad(-sx * 12), 0)
			)
		end
	else
		-- Protective Wrap-Around Lab Goggles
		makeCosmeticPart(
			container,
			head,
			"GoggleVisorGlass",
			Vector3.new(0.84 * s, 0.26 * s, 0.22 * s),
			Color3.fromRGB(118, 224, 255),
			CFrame.new(0, eyeY + 0.01 * s, -0.58 * s),
			Enum.PartType.Ball,
			Enum.Material.Glass,
			0.22,
			0.46
		)
		makeCosmeticPart(
			container,
			head,
			"GoggleTopFrame",
			Vector3.new(0.88 * s, 0.055 * s, 0.24 * s),
			frameDark,
			CFrame.new(0, eyeY + 0.13 * s, -0.57 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"GoggleHeadStrap",
			Vector3.new(1.25 * s, 0.10 * s, 1.24 * s),
			frameDark,
			CFrame.new(0, eyeY + 0.02 * s, 0.01 * s),
			Enum.PartType.Ball
		)
	end
end

-- 5. MILITARY / COMMANDER: Contoured 3D armored chest rig plates + shoulder pauldrons + tactical NVG helmet or slanted officer beret
local function attachMilitaryOrCommanderGear(
	container: Instance,
	root: BasePart,
	lowerTorso: BasePart,
	head: BasePart,
	rightLeg: BasePart,
	s: number,
	role: string,
	hairColor: Color3
)
	local isCommander = (role == "Commander")
	local armorCol = if isCommander then Color3.fromRGB(26, 32, 46) else Color3.fromRGB(46, 54, 42)
	local trimCol = if isCommander then Color3.fromRGB(228, 182, 58) else Color3.fromRGB(78, 88, 68)
	local webDark = Color3.fromRGB(24, 26, 30)

	-- Contoured 3D Ballistic Chest Plate + Back Plate + 3 Tactical Mag Pouches
	makeCosmeticPart(
		container,
		root,
		"ArmorChestPlate",
		Vector3.new(1.36 * s, 1.06 * s, 0.18 * s),
		armorCol,
		CFrame.new(0, 0.08 * s, -0.46 * s) * CFrame.Angles(math.rad(-4), 0, 0),
		nil,
		Enum.Material.Metal,
		0.08
	)
	makeCosmeticPart(
		container,
		root,
		"ArmorBackPlate",
		Vector3.new(1.32 * s, 1.04 * s, 0.18 * s),
		armorCol,
		CFrame.new(0, 0.08 * s, 0.46 * s),
		nil,
		Enum.Material.Metal,
		0.08
	)
	for i = -1, 1 do
		makeCosmeticPart(
			container,
			root,
			"ArmorMagPouch_" .. tostring(i + 2),
			Vector3.new(0.28 * s, 0.36 * s, 0.14 * s),
			trimCol,
			CFrame.new(i * 0.36 * s, -0.18 * s, -0.56 * s)
		)
	end
	if isCommander then
		makeCosmeticPart(
			container,
			root,
			"CommanderMedalRibbon",
			Vector3.new(0.34 * s, 0.10 * s, 0.06 * s),
			trimCol,
			CFrame.new(-0.36 * s, 0.36 * s, -0.56 * s),
			nil,
			Enum.Material.Metal,
			0.25
		)
	end

	-- Sculpted 3D Rounded Shoulder Pauldrons
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		makeCosmeticPart(
			container,
			root,
			"TacticalPauldron_" .. tag,
			Vector3.new(0.68 * s, 0.56 * s, 0.72 * s),
			armorCol,
			CFrame.new(sx * 1.05 * s, 0.54 * s, 0) * CFrame.Angles(0, 0, math.rad(-sx * 14)),
			Enum.PartType.Ball,
			Enum.Material.Metal,
			0.10
		)
		makeCosmeticPart(
			container,
			root,
			"PauldronRim_" .. tag,
			Vector3.new(0.54 * s, 0.12 * s, 0.56 * s),
			trimCol,
			CFrame.new(sx * 0.94 * s, 0.72 * s, 0),
			Enum.PartType.Ball,
			Enum.Material.Metal
		)
	end

	-- Tactical Web Belt + Right-Thigh Drop Holster
	makeCosmeticPart(
		container,
		lowerTorso,
		"TacBelt",
		Vector3.new(1.56 * s, 0.20 * s, 0.94 * s),
		webDark,
		CFrame.new(0, 0.18 * s, 0)
	)
	makeCosmeticPart(
		container,
		rightLeg,
		"TacThighHolster",
		Vector3.new(0.20 * s, 0.44 * s, 0.34 * s),
		webDark,
		CFrame.new(0.36 * s, 0.38 * s, -0.02 * s)
	)

	attachUnderHatHairRim(container, head, s, hairColor)
	if isCommander then
		-- Slanted 3D Officer Beret with Gold Crest Emblem
		local beretCol = Color3.fromRGB(132, 24, 36)
		makeCosmeticPart(
			container,
			head,
			"OfficerBeretBand",
			Vector3.new(1.25 * s, 0.18 * s, 1.25 * s),
			webDark,
			CFrame.new(0, 0.38 * s, 0),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			container,
			head,
			"OfficerBeretCrown",
			Vector3.new(1.44 * s, 0.42 * s, 1.38 * s),
			beretCol,
			CFrame.new(0.10 * s, 0.54 * s, 0.02 * s) * CFrame.Angles(math.rad(4), 0, math.rad(-14)),
			Enum.PartType.Ball,
			Enum.Material.Fabric
		)
		makeCosmeticPart(
			container,
			head,
			"OfficerBeretCrest",
			Vector3.new(0.22 * s, 0.26 * s, 0.08 * s),
			trimCol,
			CFrame.new(-0.22 * s, 0.52 * s, -0.62 * s),
			Enum.PartType.Ball,
			Enum.Material.Metal,
			0.25
		)
	else
		-- Sculpted 3D Tactical Combat Helmet with Side Rails & Dual NVG Optics Mount
		makeCosmeticPart(
			container,
			head,
			"TacHelmetDome",
			Vector3.new(1.38 * s, 0.72 * s, 1.42 * s),
			armorCol,
			CFrame.new(0, 0.44 * s, 0.04 * s),
			Enum.PartType.Ball,
			Enum.Material.Metal,
			0.06
		)
		makeCosmeticPart(
			container,
			head,
			"TacNVGShroud",
			Vector3.new(0.32 * s, 0.26 * s, 0.16 * s),
			webDark,
			CFrame.new(0, 0.48 * s, -0.66 * s)
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				head,
				if sx < 0 then "TacNVGLensL" else "TacNVGLensR",
				Vector3.new(0.32 * s, 0.17 * s, 0.17 * s),
				Color3.fromRGB(48, 224, 132),
				CFrame.new(sx * 0.14 * s, 0.44 * s, -0.80 * s) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder,
				Enum.Material.Glass,
				0.24
			)
		end
	end
end

-- 6. CIVILIAN LAYERED OUTERWEAR & OPTIONAL 3D BASEBALL CAP:
-- Adds waist belt + metallic buckle + open blazer/trench lapels OR zipped hoodie with back hood OR cardigan vest + crossbody satchel
local function attachCivilianLayeredClothing(
	container: Instance,
	root: BasePart,
	lowerTorso: BasePart,
	head: BasePart,
	s: number,
	rng: Random,
	role: string,
	coatColor: Color3,
	accentColor: Color3,
	hairColor: Color3,
	hasBackPack: boolean,
	isUnhatted: boolean,
	indoorCozy: boolean
): boolean
	local darkBelt = Color3.fromRGB(36, 30, 28)
	local buckleMetal = if rng:NextNumber() < 0.5 then Color3.fromRGB(198, 206, 218) else Color3.fromRGB(212, 174, 82)
	local coatShade = coatColor:Lerp(Color3.fromRGB(16, 18, 26), 0.24)
	local innerShirt = accentColor:Lerp(Color3.fromRGB(246, 244, 238), 0.35)

	-- Waist belt + metallic buckle on LowerTorso
	makeCosmeticPart(
		container,
		lowerTorso,
		"CivilianWaistBelt",
		Vector3.new(1.52 * s, 0.16 * s, 0.90 * s),
		darkBelt,
		CFrame.new(0, 0.18 * s, 0)
	)
	makeCosmeticPart(
		container,
		lowerTorso,
		"CivilianBeltBuckle",
		Vector3.new(0.22 * s, 0.18 * s, 0.07 * s),
		buckleMetal,
		CFrame.new(0, 0.18 * s, -0.43 * s),
		nil,
		Enum.Material.Metal,
		0.18
	)

	-- Choose clothing layering archetype by role/seed
	local styleIdx = if role == "Businessman"
		then 1
		elseif role == "Kid" or role == "Teen" or role == "Student" or role == "DJ" or role == "FamilyKid" or role == "FamilyGirl"
		then 2
		elseif role == "Elderly" or role == "FamilyMom"
		then 3
		else rng:NextInteger(1, 3)

	if styleIdx == 1 then
		-- Tailored Open Trench Coat / Wool Blazer over Inner Shirt (+ Tie for Businessman)
		makeCosmeticPart(
			container,
			root,
			"BlazerInnerShirt",
			Vector3.new(0.56 * s, 1.24 * s, 0.06 * s),
			innerShirt,
			CFrame.new(0, 0.04 * s, -0.44 * s)
		)
		if role == "Businessman" then
			makeCosmeticPart(
				container,
				root,
				"ExecNecktie",
				Vector3.new(0.14 * s, 0.86 * s, 0.08 * s),
				accentColor,
				CFrame.new(0, 0.10 * s, -0.46 * s)
			)
		end
		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			makeCosmeticPart(
				container,
				root,
				"BlazerLapel_" .. tag,
				Vector3.new(0.20 * s, 1.14 * s, 0.09 * s),
				coatShade,
				CFrame.new(sx * 0.34 * s, 0.06 * s, -0.46 * s) * CFrame.Angles(0, 0, math.rad(-sx * 8)),
				nil,
				if indoorCozy then Enum.Material.SmoothPlastic else Enum.Material.Fabric
			)
			makeCosmeticPart(
				container,
				lowerTorso,
				"CoatLowerHem_" .. tag,
				Vector3.new(0.54 * s, 0.54 * s, 0.90 * s),
				coatColor,
				CFrame.new(sx * 0.48 * s, 0.04 * s, 0.01 * s),
				nil,
				if indoorCozy then Enum.Material.SmoothPlastic else Enum.Material.Fabric
			)
		end
	elseif styleIdx == 2 then
		-- Streetwear Zipped Hoodie / Varsity Jacket with 3D Folded Back Hood & Kangaroo Pockets
		makeCosmeticPart(
			container,
			root,
			"HoodieZipPlacket",
			Vector3.new(0.11 * s, 1.28 * s, 0.07 * s),
			innerShirt,
			CFrame.new(0, 0, -0.45 * s)
		)
		makeCosmeticPart(
			container,
			root,
			"HoodieWaistRib",
			Vector3.new(1.68 * s, 0.18 * s, 0.95 * s),
			coatShade,
			CFrame.new(0, -0.58 * s, 0)
		)
		for _, sx in ipairs({ -1, 1 }) do
			makeCosmeticPart(
				container,
				root,
				if sx < 0 then "HoodiePocketL" else "HoodiePocketR",
				Vector3.new(0.42 * s, 0.34 * s, 0.07 * s),
				coatShade,
				CFrame.new(sx * 0.36 * s, -0.28 * s, -0.45 * s)
			)
		end
		if not hasBackPack then
			makeCosmeticPart(
				container,
				root,
				"HoodieBackHood",
				Vector3.new(1.06 * s, 0.38 * s, 0.48 * s),
				coatColor,
				CFrame.new(0, 0.54 * s, 0.42 * s) * CFrame.Angles(math.rad(-14), 0, 0),
				Enum.PartType.Ball,
				if indoorCozy then Enum.Material.SmoothPlastic else Enum.Material.Fabric
			)
		end
	else
		-- Layered Buttoned Cardigan / Puffer Vest + Optional Crossbody Satchel
		makeCosmeticPart(
			container,
			root,
			"CardiganPlacket",
			Vector3.new(0.20 * s, 1.26 * s, 0.07 * s),
			coatShade,
			CFrame.new(0, 0, -0.45 * s)
		)
		makeCosmeticPart(
			container,
			root,
			"CardiganCollarTrim",
			Vector3.new(1.06 * s, 0.24 * s, 0.98 * s),
			accentColor,
			CFrame.new(0, 0.64 * s, 0.01 * s),
			Enum.PartType.Ball,
			if indoorCozy then Enum.Material.SmoothPlastic else Enum.Material.Fabric
		)
		if not indoorCozy and not hasBackPack and rng:NextNumber() < 0.48 then
			local bagLeather = Color3.fromRGB(98, 58, 38)
			makeCosmeticPart(
				container,
				root,
				"SatchelCrossStrap",
				Vector3.new(0.12 * s, 1.52 * s, 0.95 * s),
				bagLeather,
				CFrame.new(0, -0.04 * s, 0) * CFrame.Angles(0, 0, math.rad(-32))
			)
			makeCosmeticPart(
				container,
				lowerTorso,
				"SatchelHipBag",
				Vector3.new(0.28 * s, 0.46 * s, 0.58 * s),
				bagLeather,
				CFrame.new(-0.82 * s, 0.02 * s, 0.02 * s),
				nil,
				BOOT_LEATHER_MAT
			)
		end
	end

	-- ~22% of unhatted outdoor casual civilians/students/teens/tourists sport a 3D Curved-Brim Baseball Cap (with hair peeking underneath!)
	local addedBaseballCap = false
	if (not indoorCozy) and isUnhatted and (role == "Civilian" or role == "Teen" or role == "Student" or role == "Tourist") and rng:NextNumber() < 0.22 then
		addedBaseballCap = true
		local capColor = pick(rng, WINTER_HAT_PALETTE)
		attachUnderHatHairRim(container, head, s, hairColor)
		makeCosmeticPart(
			container,
			head,
			"BaseballCapCrown",
			Vector3.new(1.28 * s, 0.56 * s, 1.30 * s),
			capColor,
			CFrame.new(0, 0.44 * s, 0.02 * s),
			Enum.PartType.Ball,
			Enum.Material.Fabric
		)
		makeCosmeticPart(
			container,
			head,
			"BaseballCapVisor",
			Vector3.new(1.06 * s, 0.08 * s, 0.64 * s),
			capColor:Lerp(Color3.fromRGB(16, 18, 24), 0.22),
			CFrame.new(0, 0.34 * s, -0.66 * s) * CFrame.Angles(math.rad(10), 0, 0),
			Enum.PartType.Ball
		)
	end

	return addedBaseballCap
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
	local roleSpec = ROLE_SPECS[role] or ROLE_SPECS.Civilian
	local baseRole = roleSpec.BaseRole
	local s = math.clamp(sp.Scale or (roleSpec.Scale * (0.96 + rng:NextNumber() * 0.08)), 0.6, 1.3)

	local isFamilyAlias = (role == "FamilyDad" or role == "FamilyMom" or role == "FamilyKid" or role == "FamilyGirl")
	local indoorCozy = (sp.IndoorCozyStyle == true) or isFamilyAlias
	local clothMat = if indoorCozy or role == "Paramedic" or role == "Medic" or role == "Scientist"
		then Enum.Material.SmoothPlastic
		else Enum.Material.Fabric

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
	model:SetAttribute("NPCBaseRole", baseRole)
	model:SetAttribute("NPCSeed", seed)
	model:SetAttribute("NPCScale", s)

	local skinItem = AvatarCatalog.Items[loadout.SkinTone] or AvatarCatalog.Items.SkinWarmTan
	local skin = sp.SkinColor or skinItem.PrimaryColor
	local baseCloth = sp.ShirtColor or (if indoorCozy then pick(rng, COZY_INDOOR_SWEATER_PALETTE) else Color3.fromRGB(70, 74, 86))

	-- Root = upper torso (anchored by default; AI / MissionService moves this PrimaryPart)
	local root = makeRigPart(model, "Torso", Vector3.new(1.64 * s, 1.35 * s, 0.92 * s), baseCloth, clothMat)
	root.Anchored = if sp.Anchored == nil then true else sp.Anchored
	root.CFrame = sp.CFrame or CFrame.new(0, 2.9 * s, 0)
	model.PrimaryPart = root

	-- Contoured waist/pelvis taper
	local lowerTorso = makeRigPart(model, "LowerTorso", Vector3.new(1.46 * s, 0.76 * s, 0.86 * s), baseCloth, clothMat)
	weldToRoot(root, lowerTorso, CFrame.new(0, -1.05 * s, 0))

	local head = makeRigPart(model, "Head", Vector3.new(1.2 * s, 1.2 * s, 1.2 * s), skin, Enum.Material.SmoothPlastic)
	local headMesh = Instance.new("SpecialMesh")
	headMesh.MeshType = Enum.MeshType.Head
	headMesh.Scale = Vector3.new(1.94, 0.97, 0.97)
	headMesh.Parent = head
	local headWeld = weldToRoot(root, head, CFrame.new(0, 1.3 * s, 0))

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
	local armSize = Vector3.new(0.56 * s, armLength, 0.56 * s)
	local leftShoulderC0 = CFrame.new(-1.10 * s, 0.55 * s, 0)
	local rightShoulderC0 = CFrame.new(1.10 * s, 0.55 * s, 0)
	local leftArmRest = leftShoulderC0 * CFrame.new(0, -armLength * 0.5, 0)
	local rightArmRest = rightShoulderC0 * CFrame.new(0, -armLength * 0.5, 0)

	-- Rounded shoulder deltoid caps so swung/raised arms stay organically socketed at every angle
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

	-- Rolled/layered sleeve cuffs + distinct skin-toned (or tactical gloved) wrists + contoured 3D palms & thumbs
	local wearsGloves = (role == "Firefighter" or role == "Military" or role == "Santa")
	local handTone = if role == "Firefighter"
		then Color3.fromRGB(72, 54, 38)
		elseif role == "Military" then Color3.fromRGB(38, 42, 36)
		elseif role == "Santa" then Color3.fromRGB(240, 242, 246)
		else skin

	local cuffColor = Color3.fromRGB(48, 52, 62)
	local leftCuff = makeRigPart(model, "LeftHandCuff", Vector3.new(0.63 * s, 0.17 * s, 0.63 * s), cuffColor, clothMat)
	weldToRoot(leftArm, leftCuff, CFrame.new(0, -armLength * 0.5 + 0.13 * s, 0))
	local rightCuff = makeRigPart(model, "RightHandCuff", Vector3.new(0.63 * s, 0.17 * s, 0.63 * s), cuffColor, clothMat)
	weldToRoot(rightArm, rightCuff, CFrame.new(0, -armLength * 0.5 + 0.13 * s, 0))

	local leftWrist = makeRigPart(model, "LeftWristSkin", Vector3.new(0.42 * s, 0.14 * s, 0.42 * s), if wearsGloves then handTone else skin, Enum.Material.SmoothPlastic)
	weldToRoot(leftArm, leftWrist, CFrame.new(0, -armLength * 0.5 + 0.01 * s, 0))
	local rightWrist = makeRigPart(model, "RightWristSkin", Vector3.new(0.42 * s, 0.14 * s, 0.42 * s), if wearsGloves then handTone else skin, Enum.Material.SmoothPlastic)
	weldToRoot(rightArm, rightWrist, CFrame.new(0, -armLength * 0.5 + 0.01 * s, 0))

	local leftHand = makeRigPart(model, "LeftHand", Vector3.new(0.46 * s, 0.40 * s, 0.50 * s), handTone, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	weldToRoot(leftArm, leftHand, CFrame.new(0, -(armLength * 0.5 + 0.15 * s), 0))
	local rightHand = makeRigPart(model, "RightHand", Vector3.new(0.46 * s, 0.40 * s, 0.50 * s), handTone, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	weldToRoot(rightArm, rightHand, CFrame.new(0, -(armLength * 0.5 + 0.15 * s), 0))

	-- Sculpted 3D inner-front thumbs welded directly to LeftHand / RightHand
	local leftThumb = makeRigPart(model, "LeftThumb", Vector3.new(0.16 * s, 0.23 * s, 0.18 * s), handTone, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	weldToRoot(leftHand, leftThumb, CFrame.new(0.19 * s, 0.04 * s, -0.17 * s) * CFrame.Angles(math.rad(28), 0, math.rad(-18)))
	local rightThumb = makeRigPart(model, "RightThumb", Vector3.new(0.16 * s, 0.23 * s, 0.18 * s), handTone, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	weldToRoot(rightHand, rightThumb, CFrame.new(-0.19 * s, 0.04 * s, -0.17 * s) * CFrame.Angles(math.rad(28), 0, math.rad(18)))

	local legLength = 1.90 * s
	local legSize = Vector3.new(0.66 * s, legLength, 0.66 * s)
	local leftHipC0 = CFrame.new(-0.41 * s, -1.40 * s, 0)
	local rightHipC0 = CFrame.new(0.41 * s, -1.40 * s, 0)
	local leftLegRest = leftHipC0 * CFrame.new(0, -legLength * 0.5, 0) -- (-0.41*s, -2.35*s, 0)
	local rightLegRest = rightHipC0 * CFrame.new(0, -legLength * 0.5, 0) -- (0.41*s, -2.35*s, 0)
	local leftLeg = makeRigPart(model, "LeftLowerLeg", legSize, baseCloth, clothMat)
	local rightLeg = makeRigPart(model, "RightLowerLeg", legSize, baseCloth, clothMat)
	leftLeg:SetAttribute("JointC0", leftHipC0)
	leftLeg:SetAttribute("LimbLength", legLength)
	rightLeg:SetAttribute("JointC0", rightHipC0)
	rightLeg:SetAttribute("LimbLength", legLength)
	local leftLegWeld = weldToRoot(root, leftLeg, leftLegRest)
	local rightLegWeld = weldToRoot(root, rightLeg, rightLegRest)

	-- Contoured knee caps, trouser cuffs & sculpted 3D two-tone shoes/boots (sole bottom = exact -3.57 * s)
	local isSneakerRole = SNEAKER_ROLES[role] == true
	local shoeColor = if role == "Firefighter" or role == "Police" or role == "Cop" or role == "Military" or role == "Commander"
		then Color3.fromRGB(28, 30, 36)
		elseif role == "Paramedic" or role == "Medic" then Color3.fromRGB(36, 42, 52)
		elseif role == "FamilyKid" then Color3.fromRGB(218, 56, 52)
		elseif role == "FamilyGirl" then Color3.fromRGB(168, 72, 194)
		else pick(rng, WINTER_BOOT_PALETTE)
	local toeCapColor = if isSneakerRole
		then Color3.fromRGB(242, 246, 252)
		elseif role == "Firefighter" then Color3.fromRGB(48, 52, 58)
		else shoeColor:Lerp(Color3.fromRGB(18, 16, 16), 0.22)
	local soleColor = if isSneakerRole
		then Color3.fromRGB(238, 242, 248)
		elseif role == "Firefighter" then Color3.fromRGB(216, 184, 42)
		else Color3.fromRGB(24, 26, 30)
	local heelColor = shoeColor:Lerp(Color3.fromRGB(14, 16, 20), 0.32)

	for _, legEntry in ipairs({
		{ Leg = leftLeg, Prefix = "Left" },
		{ Leg = rightLeg, Prefix = "Right" },
	}) do
		local kneeCap = makeRigPart(
			model,
			legEntry.Prefix .. "KneeCap",
			Vector3.new(0.64 * s, 0.30 * s, 0.20 * s),
			baseCloth:Lerp(Color3.fromRGB(20, 22, 28), 0.18),
			clothMat,
			Enum.PartType.Ball
		)
		weldToRoot(legEntry.Leg, kneeCap, CFrame.new(0, 0.08 * s, -0.28 * s))

		local trouserCuff = makeRigPart(
			model,
			legEntry.Prefix .. "TrouserCuff",
			Vector3.new(0.71 * s, 0.16 * s, 0.71 * s),
			baseCloth,
			clothMat
		)
		weldToRoot(legEntry.Leg, trouserCuff, CFrame.new(0, -0.80 * s, 0))

		local bootCollar = makeRigPart(
			model,
			legEntry.Prefix .. "BootCollar",
			Vector3.new(0.68 * s, 0.18 * s, 0.72 * s),
			heelColor,
			BOOT_LEATHER_MAT
		)
		weldToRoot(legEntry.Leg, bootCollar, CFrame.new(0, -0.91 * s, -0.02 * s))

		local foot = makeRigPart(
			model,
			legEntry.Prefix .. "Foot",
			Vector3.new(0.74 * s, 0.30 * s, 1.02 * s),
			shoeColor,
			BOOT_LEATHER_MAT
		)
		foot.Reflectance = 0.04
		weldToRoot(legEntry.Leg, foot, CFrame.new(0, -1.03 * s, -0.12 * s))

		local toeCap = makeRigPart(
			model,
			legEntry.Prefix .. "ShoeToeCap",
			Vector3.new(0.72 * s, 0.24 * s, 0.44 * s),
			toeCapColor,
			BOOT_LEATHER_MAT,
			Enum.PartType.Ball
		)
		toeCap.Reflectance = 0.05
		weldToRoot(foot, toeCap, CFrame.new(0, -0.02 * s, -0.40 * s))

		local heelCounter = makeRigPart(
			model,
			legEntry.Prefix .. "ShoeHeel",
			Vector3.new(0.73 * s, 0.24 * s, 0.28 * s),
			heelColor,
			BOOT_LEATHER_MAT
		)
		weldToRoot(foot, heelCounter, CFrame.new(0, -0.01 * s, 0.37 * s))

		-- Sole bottom: -2.35 (leg) - 1.03 (foot) - 0.14 (sole offset) - 0.05 (half sole height) = exact -3.57 * s
		local sole = makeRigPart(
			model,
			legEntry.Prefix .. "ShoeSole",
			Vector3.new(0.78 * s, 0.10 * s, 1.08 * s),
			soleColor,
			Enum.Material.Plastic
		)
		weldToRoot(foot, sole, CFrame.new(0, -0.14 * s, -0.01 * s))
	end

	-- Dress the rig with the shared clothing system using a local override table (NEVER mutating AvatarCatalog.Items)
	local itemOverrides: { [string]: AvatarCatalog.AvatarItem } = {}
	local hasOverrides = false
	local scarfAccent = pick(rng, WINTER_SCARF_PALETTE)
	local hatTone = pick(rng, WINTER_HAT_PALETTE)
	local packTone = pick(rng, WINTER_PACK_PALETTE)
	local scientistShirtTone = pick(rng, SCIENTIST_SHIRT_PALETTE)

	local firefighterTurnoutTone = if rng:NextNumber() < 0.65
		then Color3.fromRGB(168, 134, 82) -- Authentic bunker tan
		else Color3.fromRGB(48, 50, 58) -- Heavy charcoal turnout

	local baseOutfit = AvatarCatalog.Items[loadout.Outfit]
	if baseOutfit then
		if sp.ShirtColor ~= nil or sp.PantsColor ~= nil or (indoorCozy and not ROLE_COLOR_OVERRIDES[role]) then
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
				if role == "Firefighter" then
					clone.PrimaryColor = firefighterTurnoutTone
				else
					clone.PrimaryColor = override.Primary or baseOutfit.PrimaryColor
				end
				clone.AccentColor = if role == "Businessman"
					then scarfAccent
					elseif role == "Scientist" then scientistShirtTone
					else (override.Accent or baseOutfit.AccentColor)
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
			clone.PrimaryColor = Color3.fromRGB(224, 172, 34)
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

	-- Pass a clean catalogLoadout so roles with bespoke 3D helmets/caps don't spawn legacy catalog domes
	local catalogLoadout: AvatarCatalog.AvatarLoadout = if BESPOKE_HEADGEAR_ROLES[role]
		then {
			Outfit = loadout.Outfit,
			Headgear = "NoneHeadgear",
			BackAccessory = loadout.BackAccessory,
			HeldGear = loadout.HeldGear,
			AuraTrail = loadout.AuraTrail,
			SkinTone = loadout.SkinTone,
		}
		else loadout

	AvatarCatalog.ApplyLoadoutToCharacter(model, catalogLoadout, if hasOverrides then itemOverrides else nil)

	-- Match shoulder caps, cuffs, knee caps & trouser cuffs to the applied outfit palette
	local appliedOutfit = itemOverrides[loadout.Outfit] or AvatarCatalog.Items[loadout.Outfit]
	local coatTint = if appliedOutfit then appliedOutfit.PrimaryColor else baseCloth
	local accentTint = if appliedOutfit then appliedOutfit.AccentColor else scarfAccent
	local pantTint = if appliedOutfit and appliedOutfit.SecondaryColor
		then appliedOutfit.SecondaryColor
		else coatTint:Lerp(Color3.fromRGB(20, 24, 32), 0.35)

	if role == "Scientist" then
		-- Scientist wears tailored white lab coat over colored inner shirt; trousers stay dark charcoal slacks
		lowerTorso.Color = pantTint
		leftLeg.Color = pantTint
		rightLeg.Color = pantTint
	end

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
			cuff.Color = if role == "Scientist" then Color3.fromRGB(232, 238, 246) else coatTint:Lerp(accentTint, 0.35)
			cuff.Material = clothMat
		end
	end
	for _, kneeName in ipairs({ "LeftKneeCap", "RightKneeCap" }) do
		local knee = model:FindFirstChild(kneeName)
		if knee and knee:IsA("BasePart") then
			knee.Color = pantTint:Lerp(Color3.fromRGB(16, 18, 24), 0.16)
			knee.Material = clothMat
		end
	end
	for _, tcName in ipairs({ "LeftTrouserCuff", "RightTrouserCuff" }) do
		local tc = model:FindFirstChild(tcName)
		if tc and tc:IsA("BasePart") then
			tc.Color = pantTint:Lerp(Color3.fromRGB(14, 16, 22), 0.22)
			tc.Material = clothMat
		end
	end

	-- Refine catalog attachments and clear boxy WinterBoot / WinterGlove blocks so our sculpted 3D hands & two-tone boots show cleanly
	local attachments = model:FindFirstChild("WODAvatarAttachments")
	if not attachments then
		local created = Instance.new("Folder")
		created.Name = "WODAvatarAttachments"
		created.Parent = model
		attachments = created
	end
	local detailContainer = attachments :: Instance

	for _, d in ipairs(detailContainer:GetChildren()) do
		if d:IsA("BasePart") then
			if d.Name == "WinterBoot" or d.Name == "BootCuff" or d.Name == "WinterGlove" then
				d:Destroy()
			elseif (indoorCozy or BESPOKE_UNIFORM_ROLES[role]) and (d.Name == "WinterScarf" or d.Name == "WinterScarfTail") then
				d:Destroy()
			elseif role == "Firefighter" and d.Name == "HiVisStripe" then
				d:Destroy()
			elseif indoorCozy then
				d.Material = Enum.Material.SmoothPlastic
				d.Reflectance = 0
			elseif d.Name == "BackpackMain" or d.Name == "BackpackTrim" or d.Name == "GiftBag_1" or d.Name == "GiftBag_2" then
				d.Material = Enum.Material.Fabric
				d.Reflectance = 0
			elseif d.Name == "HiVisStripe" then
				d.Material = Enum.Material.SmoothPlastic
				d.Color = Color3.fromRGB(208, 228, 84)
				d.Reflectance = 0.18
			elseif d.Name == "HatDome" or d.Name == "HatBrim" then
				if loadout.Headgear == "HardHatYellow" then
					d.Material = Enum.Material.SmoothPlastic
					d.Reflectance = 0.08
				end
			end
		end
	end

	-- Restore unified two-tone footwear color after ApplyLoadoutToCharacter recolored "*Foot" parts
	for _, footName in ipairs({ "LeftFoot", "RightFoot" }) do
		local foot = model:FindFirstChild(footName)
		if foot and foot:IsA("BasePart") then
			foot.Color = shoeColor
			foot.Material = BOOT_LEATHER_MAT
			foot.Reflectance = 0.04
		end
	end

	-- Hair Palette & Bespoke 3D Role Gear / Layered Civilian Clothing
	local chosenHairCol = sp.HairColor
		or (if role == "Santa"
			then Color3.fromRGB(242, 244, 248)
			elseif role == "Elderly" then pick(rng, ELDERLY_HAIR_PALETTE)
			else pick(rng, NATURAL_HAIR_PALETTE))

	local hasBackPack = (loadout.BackAccessory ~= "NoneBack" and loadout.BackAccessory ~= "None" and loadout.BackAccessory ~= "")
	local isUnhatted = (not BESPOKE_HEADGEAR_ROLES[role])
		and (loadout.Headgear == "NoneHeadgear" or loadout.Headgear == "None" or loadout.Headgear == nil or loadout.Headgear == "")

	local addedBaseballCap = false
	if role == "Firefighter" then
		attachFirefighterGear(detailContainer, root, lowerTorso, head, leftArm, rightArm, leftLeg, rightLeg, s, rng, coatTint, chosenHairCol)
	elseif role == "Police" or role == "Cop" then
		attachPoliceGear(detailContainer, root, lowerTorso, head, s, rng, chosenHairCol)
	elseif role == "Paramedic" or role == "Medic" or role == "Nurse" then
		attachMedicGear(detailContainer, root, lowerTorso, leftArm, rightArm, s, role)
	elseif role == "Scientist" then
		attachScientistGear(detailContainer, root, lowerTorso, head, s, rng, scientistShirtTone)
	elseif role == "Military" or role == "Commander" then
		attachMilitaryOrCommanderGear(detailContainer, root, lowerTorso, head, rightLeg, s, role, chosenHairCol)
	else
		addedBaseballCap = attachCivilianLayeredClothing(
			detailContainer,
			root,
			lowerTorso,
			head,
			s,
			rng,
			role,
			coatTint,
			accentTint,
			chosenHairCol,
			hasBackPack,
			isUnhatted,
			indoorCozy
		)
	end

	-- Attach 9-style Sculpted 3D Hair on unhatted citizens, or under-hat hair rim on catalog hats
	local chosenHairStyle = sp.HairStyle or pick(rng, ROLE_HAIR_STYLES[role] or HAIR_STYLES_ALL)
	if isUnhatted and not addedBaseballCap then
		attachSculpted3DHair(detailContainer, head, s, chosenHairCol, chosenHairStyle, accentTint)
	elseif (not BESPOKE_HEADGEAR_ROLES[role]) and (not addedBaseballCap) then
		if loadout.Headgear == "GreyEarmuffs" or loadout.Headgear == "DJHeadphones" then
			attachSculpted3DHair(detailContainer, head, s, chosenHairCol, sp.HairStyle or "ShortClean", accentTint)
		else
			attachUnderHatHairRim(detailContainer, head, s, chosenHairCol)
		end
	end

	-- Multi-layered Expressive 3D Sculpted Face on ALL NPCs!
	local facePreset = if role == "Kid" or role == "Elf" or role == "FamilyKid"
		then "KidLeo"
		elseif role == "FamilyGirl" then "Girl"
		elseif role == "FamilyMom" then "Mom"
		elseif HEROIC_BROW_ROLES[role] then "Heroic"
		else "Warm"

	local isFeminineHair = (chosenHairStyle == "MomWavy" or chosenHairStyle == "HighPonytail" or chosenHairStyle == "SculptedBun")
	local facialHairMode: string? = "None"
	if role == "Santa" then
		facialHairMode = "SantaBeard"
	elseif not isFeminineHair and role ~= "Kid" and role ~= "Elf" and role ~= "Teen" and role ~= "FamilyKid" and role ~= "FamilyGirl" and role ~= "FamilyMom" then
		local fhRoll = rng:NextNumber()
		if role == "Firefighter" or role == "ConstructionWorker" then
			facialHairMode = if fhRoll < 0.34 then "Mustache" elseif fhRoll < 0.54 then "Beard" else "None"
		elseif role == "Elderly" then
			facialHairMode = if fhRoll < 0.36 then "Mustache" elseif fhRoll < 0.56 then "Beard" else "None"
		elseif role == "Commander" or role == "Military" or role == "Police" or role == "Cop" or role == "Adult" or role == "Civilian" or role == "Businessman" or role == "Scientist" then
			facialHairMode = if fhRoll < 0.16 then "Mustache" elseif fhRoll < 0.28 then "Beard" else "None"
		end
	end

	local hasCommsMic = (role == "Military" or role == "Commander")
		or ((role == "Police" or role == "Cop") and rng:NextNumber() < 0.45)

	attachExpressive3DFace(detailContainer, head, s, skin, chosenHairCol, {
		Preset = facePreset,
		IrisColor = sp.EyeColor or pick(rng, EYE_IRIS_PALETTE),
		FacialHair = facialHairMode,
		HasCommsMic = hasCommsMic,
		RosyCheeks = (role == "Kid" or role == "Elf" or role == "FamilyKid" or role == "FamilyGirl" or isFeminineHair),
	})

	model:SetAttribute("EmotionalExpression", "Calm")
	if sp.Expression and sp.Expression ~= "Calm" then
		NPCAppearanceFactory.ApplyEmotionalExpression(model, sp.Expression)
	end

	-- Briefcase prop in LeftHand for Businessman role
	if role == "Businessman" then
		local caseColor = pick(rng, { Color3.fromRGB(62, 42, 30), Color3.fromRGB(36, 38, 46) })
		local briefcase = makeRigPart(model, "BriefcaseBody", Vector3.new(0.28 * s, 0.92 * s, 1.18 * s), caseColor, BOOT_LEATHER_MAT)
		briefcase.Reflectance = 0.05
		briefcase:SetAttribute("AvatarCustomAccessory", true)
		weldToRoot(leftHand, briefcase, CFrame.new(-0.08 * s, -0.58 * s, -0.02 * s))
		local handle = makeRigPart(model, "BriefcaseHandle", Vector3.new(0.10 * s, 0.18 * s, 0.42 * s), Color3.fromRGB(168, 146, 98), Enum.Material.Metal)
		handle:SetAttribute("AvatarCustomAccessory", true)
		weldToRoot(briefcase, handle, CFrame.new(0, 0.50 * s, 0))
	end

	-- Stroller prop for some adults / shoppers / civilians
	local hasStroller = (not indoorCozy)
		and (sp.WithStroller == true or (sp.WithStroller == nil and rng:NextNumber() < roleSpec.StrollerChance))
	if hasStroller then
		attachStroller(model, root, s, rng)
	end

	-- Guarantee every non-root BasePart is unanchored, massless, non-colliding, non-querying, non-touching & shadowless for 60 FPS!
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and d ~= root then
			d.Anchored = false
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
			d.CastShadow = false
			d.Massless = true
		end
	end

	if sp.Parent then
		model.Parent = sp.Parent
	end

	return {
		Model = model,
		Root = root,
		Torso = root,
		LowerTorso = lowerTorso,
		Head = head,
		LeftArm = leftArm,
		RightArm = rightArm,
		LeftLeg = leftLeg,
		RightLeg = rightLeg,
		LeftHand = leftHand,
		RightHand = rightHand,
		Role = role,
		BaseRole = baseRole,
		Scale = s,
		GroundOffset = (2.35 + 1.05 + 0.17) * s, -- exact 3.57 * s to bottom of ShoeSole
		HeadWeld = headWeld,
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
		rig.LeftArmWeld.C0 = pivotLimbC0(leftShoulder, armLen, math.rad(35), 0, 0)
		rig.RightArmWeld.C0 = pivotLimbC0(rightShoulder, armLen, math.rad(35), 0, 0)
	else
		rig.LeftArmWeld.C0 = pivotLimbC0(leftShoulder, armLen, swing, swing * 0.08, math.rad(-4))
		rig.RightArmWeld.C0 = pivotLimbC0(rightShoulder, armLen, -swing, swing * 0.08, math.rad(4))
	end
	rig.LeftLegWeld.C0 = pivotLimbC0(leftHip, legLen, -swing, 0, 0)
	rig.RightLegWeld.C0 = pivotLimbC0(rightHip, legLen, swing, 0, 0)

	local hw = rig.HeadWeld
	if hw then
		hw.C0 = CFrame.new(0, 1.30 * s, 0) * CFrame.Angles(math.sin(phase * 2.0) * math.rad(1.6), math.sin(phase) * math.rad(2.2), 0)
	end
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

	local hw = rig.HeadWeld
	if hw then
		hw.C0 = CFrame.new(0, 1.30 * s, 0) * CFrame.Angles(math.rad(-4), 0, math.sin(phase * 1.4) * math.rad(4.0))
	end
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

	local restBrowYL = if leftBrow and type(leftBrow:GetAttribute("RestBrowY")) == "number"
		then (leftBrow:GetAttribute("RestBrowY") :: number)
		else (0.24 * s)
	local restBrowYR = if rightBrow and type(rightBrow:GetAttribute("RestBrowY")) == "number"
		then (rightBrow:GetAttribute("RestBrowY") :: number)
		else (0.24 * s)
	local restRollL = if leftBrow and type(leftBrow:GetAttribute("RestBrowRollDeg")) == "number"
		then (leftBrow:GetAttribute("RestBrowRollDeg") :: number)
		else -3.0
	local restRollR = if rightBrow and type(rightBrow:GetAttribute("RestBrowRollDeg")) == "number"
		then (rightBrow:GetAttribute("RestBrowRollDeg") :: number)
		else 3.0
	local restBrowH = if leftBrow and type(leftBrow:GetAttribute("RestBrowH")) == "number"
		then (leftBrow:GetAttribute("RestBrowH") :: number)
		else (0.056 * s)

	local browYL = restBrowYL
	local browYR = restBrowYR
	local leftRollDeg = restRollL
	local rightRollDeg = restRollR
	local browW = 0.21 * s
	local browH = restBrowH

	if normalized == "Shock" then
		browYL = 0.30 * s
		browYR = 0.30 * s
		leftRollDeg = 13.0
		rightRollDeg = -13.0
		browW = 0.21 * s
		browH = 0.058 * s
	elseif normalized == "Panic" then
		browYL = 0.28 * s
		browYR = 0.28 * s
		leftRollDeg = 22.0
		rightRollDeg = -22.0
		browW = 0.22 * s
		browH = 0.060 * s
	elseif normalized == "Relief" then
		browYL = 0.26 * s
		browYR = 0.26 * s
		leftRollDeg = 8.0
		rightRollDeg = -8.0
		browW = 0.20 * s
		browH = 0.052 * s
	end

	if leftBrow then
		leftBrow.Size = Vector3.new(browW, browH, 0.078 * s)
		local w = leftBrow:FindFirstChildOfClass("Weld")
		if w then
			w.C0 = CFrame.new(-0.205 * s, browYL, -0.585 * s) * CFrame.Angles(0, math.rad(11), math.rad(leftRollDeg))
		end
	end
	if rightBrow then
		rightBrow.Size = Vector3.new(browW, browH, 0.078 * s)
		local w = rightBrow:FindFirstChildOfClass("Weld")
		if w then
			w.C0 = CFrame.new(0.205 * s, browYR, -0.585 * s) * CFrame.Angles(0, math.rad(-11), math.rad(rightRollDeg))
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
		local restMouthY = if type(mouth:GetAttribute("RestMouthY")) == "number"
			then (mouth:GetAttribute("RestMouthY") :: number)
			else (-0.18 * s)

		local mw = mouth:FindFirstChildOfClass("Weld")
		if normalized == "Shock" then
			mouth.Size = Vector3.new(0.15 * s, 0.145 * s, 0.076 * s)
			mouth.Color = Color3.fromRGB(36, 20, 24)
			if mw then
				mw.C0 = CFrame.new(0, restMouthY - 0.012 * s, -0.598 * s)
			end
		elseif normalized == "Panic" then
			mouth.Size = Vector3.new(0.22 * s, 0.135 * s, 0.078 * s)
			mouth.Color = Color3.fromRGB(32, 18, 22)
			if mw then
				mw.C0 = CFrame.new(0, restMouthY - 0.015 * s, -0.600 * s)
			end
		elseif normalized == "Relief" then
			mouth.Size = Vector3.new(0.24 * s, 0.064 * s, 0.074 * s)
			mouth.Color = baseMouthCol:Lerp(Color3.fromRGB(204, 84, 80), 0.45)
			if mw then
				mw.C0 = CFrame.new(0, restMouthY + 0.010 * s, -0.598 * s)
			end
		else
			mouth.Size = Vector3.new(0.18 * s, 0.048 * s, 0.074 * s)
			mouth.Color = baseMouthCol
			if mw then
				mw.C0 = CFrame.new(0, restMouthY, -0.598 * s)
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
-- connected by all 15 canonical R15 Motor6D joints) wearing layered indoor sweaters/cardigans/hoodies,
-- sculpted palms + thumbs, contoured two-tone shoes, sculpted 3D hair, and multi-layered 3D faces.
function NPCAppearanceFactory.BuildAnimatedR15FamilyMember(spec: FamilyMemberSpec?): FamilyMemberRig
	local sp: FamilyMemberSpec = spec or {}
	local rawPreset = sp.Preset
	if rawPreset == nil then
		if sp.Name == "FamilyMom" then
			rawPreset = "Mom"
		elseif sp.Name == "FamilyKidLeo" or sp.Name == "FamilyKid" then
			rawPreset = "KidLeo"
		elseif sp.Name == "FamilyGirl" then
			rawPreset = "Girl"
		else
			rawPreset = "Dad"
		end
	end
	local preset = if rawPreset == "FamilyMom"
		then "Mom"
		elseif rawPreset == "FamilyKid" or rawPreset == "Kid" then "KidLeo"
		elseif rawPreset == "FamilyGirl" then "Girl"
		elseif rawPreset == "FamilyDad" then "Dad"
		else (rawPreset :: string)

	local defaultScale = if preset == "KidLeo"
		then 0.78
		elseif preset == "Girl" then 0.80
		elseif preset == "Mom" then 0.96
		else 1.02
	local s = math.clamp(sp.Scale or defaultScale, 0.60, 1.30)

	local defaultName = if preset == "Mom"
		then "FamilyMom"
		elseif preset == "KidLeo" then "FamilyKidLeo"
		elseif preset == "Girl" then "FamilyGirl"
		else "FamilyDad"

	local skinColor = sp.SkinColor
		or (if preset == "Mom"
			then Color3.fromRGB(244, 202, 170)
			elseif preset == "KidLeo" or preset == "Girl" then Color3.fromRGB(246, 206, 174)
			else Color3.fromRGB(238, 194, 158))

	local sweaterColor = sp.SweaterColor
		or (if preset == "Mom"
			then Color3.fromRGB(46, 184, 142) -- Warm coral-emerald cardigan
			elseif preset == "KidLeo" then Color3.fromRGB(236, 72, 64) -- Bright hero red-gold hoodie
			elseif preset == "Girl" then Color3.fromRGB(168, 86, 206) -- Cozy berry-violet hoodie
			else Color3.fromRGB(58, 132, 224)) -- Warm cobalt-blue sweater

	local accentColor = sp.AccentColor
		or (if preset == "Mom"
			then Color3.fromRGB(248, 226, 214)
			elseif preset == "KidLeo" then Color3.fromRGB(252, 198, 48)
			elseif preset == "Girl" then Color3.fromRGB(252, 226, 128)
			else Color3.fromRGB(238, 242, 248))

	local pantsColor = sp.PantsColor
		or (if preset == "Mom"
			then Color3.fromRGB(232, 222, 206)
			elseif preset == "KidLeo" or preset == "Girl" then Color3.fromRGB(54, 98, 172)
			else Color3.fromRGB(168, 146, 114))

	local shoeColor = sp.ShoeColor
		or (if preset == "Mom"
			then Color3.fromRGB(148, 106, 78)
			elseif preset == "KidLeo" then Color3.fromRGB(218, 58, 52)
			elseif preset == "Girl" then Color3.fromRGB(174, 72, 196)
			else Color3.fromRGB(92, 64, 44))

	local hairColor = sp.HairColor
		or (if preset == "Mom"
			then Color3.fromRGB(128, 58, 36)
			elseif preset == "KidLeo" then Color3.fromRGB(68, 44, 28)
			elseif preset == "Girl" then Color3.fromRGB(116, 56, 36)
			else Color3.fromRGB(56, 38, 26))

	local hairStyle = sp.HairStyle
		or (if preset == "Mom"
			then "MomWavy"
			elseif preset == "KidLeo" then "KidTousled"
			elseif preset == "Girl" then "HighPonytail"
			else "DadParted")

	local irisColor = if preset == "Mom"
		then Color3.fromRGB(42, 124, 86)
		elseif preset == "KidLeo" then Color3.fromRGB(46, 108, 184)
		elseif preset == "Girl" then Color3.fromRGB(118, 94, 48)
		else Color3.fromRGB(60, 40, 28)

	local model = Instance.new("Model")
	model.Name = sp.Name or defaultName
	model:SetAttribute("FamilyPreset", preset)
	model:SetAttribute("NPCScale", s)
	model:SetAttribute("IndoorCozyStyle", true)

	local function makeR15Limb(name: string, size: Vector3, color: Color3, shape: Enum.PartType?): Part
		local p = makeRigPart(model, name, size, color, Enum.Material.SmoothPlastic, shape)
		p.Reflectance = 0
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
	local lowerTorso = makeR15Limb("LowerTorso", Vector3.new(1.74 * s, 0.46 * s, 0.90 * s), pantsColor)
	local upperTorso = makeR15Limb("UpperTorso", Vector3.new(1.86 * s, 1.48 * s, 0.96 * s), sweaterColor)

	local head = makeR15Limb("Head", Vector3.new(1.20 * s, 1.20 * s, 1.20 * s), skinColor)
	local headMesh = Instance.new("SpecialMesh")
	headMesh.MeshType = Enum.MeshType.Head
	headMesh.Scale = Vector3.new(1.94, 0.97, 0.97)
	headMesh.Parent = head

	local leftUpperArm = makeR15Limb("LeftUpperArm", Vector3.new(0.58 * s, 0.96 * s, 0.58 * s), sweaterColor)
	local leftLowerArm = makeR15Limb("LeftLowerArm", Vector3.new(0.54 * s, 0.88 * s, 0.54 * s), sweaterColor)
	local leftHand = makeR15Limb("LeftHand", Vector3.new(0.46 * s, 0.38 * s, 0.50 * s), skinColor, Enum.PartType.Ball)

	local rightUpperArm = makeR15Limb("RightUpperArm", Vector3.new(0.58 * s, 0.96 * s, 0.58 * s), sweaterColor)
	local rightLowerArm = makeR15Limb("RightLowerArm", Vector3.new(0.54 * s, 0.88 * s, 0.54 * s), sweaterColor)
	local rightHand = makeR15Limb("RightHand", Vector3.new(0.46 * s, 0.38 * s, 0.50 * s), skinColor, Enum.PartType.Ball)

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

	-- Contoured Cozy Indoor Clothing, Wrists, Thumbs, Two-Tone Footwear, 3D Hair & Expressive 3D Face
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
		Vector3.new(1.92 * s, 0.18 * s, 1.00 * s),
		ribTrimCol,
		CFrame.new(0, -0.68 * s, 0)
	)
	makeCosmeticPart(
		cosmetics,
		lowerTorso,
		"FamilyBeltBand",
		Vector3.new(1.78 * s, 0.14 * s, 0.94 * s),
		Color3.fromRGB(62, 44, 34),
		CFrame.new(0, 0.14 * s, 0)
	)
	makeCosmeticPart(
		cosmetics,
		lowerTorso,
		"FamilyBeltBuckle",
		Vector3.new(0.22 * s, 0.16 * s, 0.06 * s),
		Color3.fromRGB(214, 182, 92),
		CFrame.new(0, 0.14 * s, -0.46 * s),
		nil,
		Enum.Material.Metal
	)

	-- Rolled/ribbed wrist cuffs + exposed skin wrists + sculpted 3D thumbs
	local isKidPreset = (preset == "KidLeo" or preset == "Girl")
	for _, armEntry in ipairs({
		{ Arm = leftLowerArm, Hand = leftHand, Tag = "L", ThumbX = 0.18 },
		{ Arm = rightLowerArm, Hand = rightHand, Tag = "R", ThumbX = -0.18 },
	}) do
		local cuffCol = if isKidPreset then accentColor else ribTrimCol
		makeCosmeticPart(
			cosmetics,
			armEntry.Arm,
			"SweaterWristCuff_" .. armEntry.Tag,
			Vector3.new(0.58 * s, 0.16 * s, 0.58 * s),
			cuffCol,
			CFrame.new(0, -0.32 * s, 0)
		)
		makeCosmeticPart(
			cosmetics,
			armEntry.Arm,
			"WristSkin_" .. armEntry.Tag,
			Vector3.new(0.42 * s, 0.12 * s, 0.42 * s),
			skinColor,
			CFrame.new(0, -0.42 * s, 0)
		)
		local signT = if armEntry.ThumbX > 0 then -1 else 1
		makeCosmeticPart(
			cosmetics,
			armEntry.Hand,
			"HandThumb_" .. armEntry.Tag,
			Vector3.new(0.15 * s, 0.22 * s, 0.17 * s),
			skinColor,
			CFrame.new(armEntry.ThumbX * s, 0.04 * s, -0.16 * s) * CFrame.Angles(math.rad(28), 0, math.rad(signT * 18)),
			Enum.PartType.Ball
		)
	end

	-- Trouser cuffs + two-tone contoured shoes (toe cap + heel counter + contrast rubber sole)
	for _, footEntry in ipairs({
		{ Leg = leftLowerLeg, Foot = leftFoot, Tag = "L" },
		{ Leg = rightLowerLeg, Foot = rightFoot, Tag = "R" },
	}) do
		local soleCol = if isKidPreset then Color3.fromRGB(244, 246, 250) else Color3.fromRGB(36, 32, 30)
		local toeCol = if isKidPreset then Color3.fromRGB(246, 248, 252) else shoeColor:Lerp(Color3.fromRGB(24, 18, 16), 0.18)
		local heelCol = shoeColor:Lerp(Color3.fromRGB(18, 16, 18), 0.28)
		makeCosmeticPart(
			cosmetics,
			footEntry.Leg,
			"TrouserCuff_" .. footEntry.Tag,
			Vector3.new(0.72 * s, 0.14 * s, 0.72 * s),
			pantsColor:Lerp(Color3.fromRGB(18, 20, 26), 0.18),
			CFrame.new(0, -0.40 * s, 0)
		)
		makeCosmeticPart(
			cosmetics,
			footEntry.Foot,
			"ShoeToeCap_" .. footEntry.Tag,
			Vector3.new(0.70 * s, 0.24 * s, 0.42 * s),
			toeCol,
			CFrame.new(0, -0.02 * s, -0.38 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			cosmetics,
			footEntry.Foot,
			"ShoeHeel_" .. footEntry.Tag,
			Vector3.new(0.71 * s, 0.22 * s, 0.26 * s),
			heelCol,
			CFrame.new(0, -0.01 * s, 0.36 * s)
		)
		makeCosmeticPart(
			cosmetics,
			footEntry.Foot,
			"ShoeSole_" .. footEntry.Tag,
			Vector3.new(0.75 * s, 0.08 * s, 1.04 * s),
			soleCol,
			CFrame.new(0, -0.13 * s, -0.04 * s)
		)
	end

	if preset == "Mom" then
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
				Vector3.new(0.18 * s, 1.36 * s, 0.11 * s),
				ribTrimCol,
				CFrame.new(sx * 0.36 * s, 0.02 * s, -0.47 * s)
			)
		end
	elseif isKidPreset then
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
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"SweaterCrewCollar",
			Vector3.new(0.86 * s, 0.18 * s, 0.86 * s),
			accentColor,
			CFrame.new(0, 0.70 * s, -0.02 * s),
			Enum.PartType.Ball
		)
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"SweaterZipPlacket",
			Vector3.new(0.14 * s, 0.46 * s, 0.08 * s),
			ribTrimCol,
			CFrame.new(0, 0.46 * s, -0.47 * s)
		)
		makeCosmeticPart(
			cosmetics,
			upperTorso,
			"SweaterChestPanel",
			Vector3.new(1.58 * s, 0.14 * s, 0.06 * s),
			sweaterColor:Lerp(Color3.fromRGB(255, 255, 255), 0.18),
			CFrame.new(0, 0.22 * s, -0.47 * s)
		)
	end

	attachSculpted3DHair(cosmetics, head, s, hairColor, hairStyle, accentColor)
	attachExpressive3DFace(cosmetics, head, s, skinColor, hairColor, {
		Preset = preset,
		IrisColor = irisColor,
		FacialHair = "None",
		HasCommsMic = false,
		RosyCheeks = (preset == "Mom" or isKidPreset),
	})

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
		HipHeight = 1.94 * s,
		SeatedHipHeight = 2.34 * s,
	}
end

local _ = ReplicatedStorage

return NPCAppearanceFactory

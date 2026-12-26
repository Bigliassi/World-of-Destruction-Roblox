--!strict
--[[
	MaterialPalette.luau  (ReplicatedStorage.Shared.MaterialPalette)
	World of Destruction - shared realistic material/colour palette.

	Dark, overcast, wet winter Ironhaven City. Every helper sets Material, Color,
	Reflectance (and Transparency where it matters) in one call so geometry
	built by any service reads consistently under the dusk lighting stack in
	GraphicsAndAtmosphereService.

	Usage (server or client):
		local Palette = require(ReplicatedStorage.Shared.MaterialPalette)
		Palette.applyAsphalt(roadPart)              -- matte, Reflectance <= 0.08 always
		Palette.applyTireTrack(stripPart)           -- W5 darker wheel tracks (two per lane)
		Palette.applySnow(sidewalkPart)             -- W5 Snow RGB(236,240,246)
		Palette.applyCurb(curbLip)                  -- W5 Slate curb lip
		Palette.applySnowBank(wedge)                -- W5 plowed banks at both curbs
		Palette.applyPuddle(gutterPart)             -- the ONLY reflective road element
		Palette.applyBrick(wallPart, "brown")       -- "red" | "brown" | "tan" | "painted"
		Palette.applyGlassWindow(windowPart, true)  -- lit = true for warm interior glow
		Palette.apply(part, Palette.Styles.Limestone)

	Rules:
	  * Only Enum.Material values that exist in the Roblox API are used.
	    (Never use CorrodedMetal on vehicles/tracks -- its 2022 texture adds orange rust blotches;
	    use machined dark gunmetal Metal / DiamondPlate / SmoothPlastic instead.)
	  * Reflectance stays low (<= 0.12) on everything except glass; high Reflectance
	    reads as plastic, not as a wet surface.
	  * Colours are desaturated and dark so Bloom/ColorCorrection do the lifting.
	  * Round 4 (D1): no MaterialVariant / custom PBR maps (none licensed). Grain comes from
	    MaterialService.Use2022Materials (GraphicsAndAtmosphereService + build XML). Colors
	    below are tints on that pack -- Snow a touch brighter, asphalt a touch darker, so the
	    2022 normal maps still read under the dusk grade.
]]

export type Style = {
	Material: Enum.Material,
	Color: Color3,
	Reflectance: number,
	Transparency: number?,
	CastShadow: boolean?,
}

export type BrickVariant = "red" | "brown" | "tan" | "painted"
export type VehicleFinish = "Metallic" | "Gloss" | "MatteArmor" | "NeonTrim" | "Matte"

local Palette = {}

--------------------------------------------------------------------------------
-- Safe material lookup (newer materials like Plaster / RoofShingles may not be
-- present on very old Studio builds; fall back gracefully, never error).
--------------------------------------------------------------------------------
local function safeMaterial(name: string, fallback: Enum.Material): Enum.Material
	local ok, result = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	if ok and typeof(result) == "EnumItem" then
		return result :: Enum.Material
	end
	return fallback
end

local MAT_ASPHALT = Enum.Material.Asphalt
local MAT_SLATE = Enum.Material.Slate
local MAT_CONCRETE = Enum.Material.Concrete
local MAT_PAVEMENT = Enum.Material.Pavement
local MAT_COBBLESTONE = Enum.Material.Cobblestone
local MAT_BRICK = Enum.Material.Brick
local MAT_LIMESTONE = Enum.Material.Limestone
local MAT_SANDSTONE = Enum.Material.Sandstone
local MAT_GRANITE = Enum.Material.Granite
local MAT_MARBLE = Enum.Material.Marble
local MAT_GLASS = Enum.Material.Glass
local MAT_METAL = Enum.Material.Metal
local MAT_DIAMOND_PLATE = Enum.Material.DiamondPlate
local MAT_SNOW = Enum.Material.Snow
local MAT_ICE = Enum.Material.Ice
local MAT_WOOD = Enum.Material.Wood
local MAT_WOOD_PLANKS = Enum.Material.WoodPlanks
local MAT_FABRIC = Enum.Material.Fabric
local MAT_NEON = Enum.Material.Neon
local MAT_SMOOTH_PLASTIC = Enum.Material.SmoothPlastic
local MAT_PLASTER = safeMaterial("Plaster", MAT_CONCRETE)
local MAT_ROOF_SHINGLES = safeMaterial("RoofShingles", MAT_SLATE)
local MAT_RUBBER = safeMaterial("Rubber", MAT_SMOOTH_PLASTIC)

--------------------------------------------------------------------------------
-- Colour constants (exported so other services can reuse the exact tones)
--------------------------------------------------------------------------------
Palette.Colors = {
	-- Streets (realistic neutral charcoal-grey asphalt so 2022 4K PBR Asphalt grain reads crisply with zero blue plastic tint!)
	WetAsphalt = Color3.fromRGB(48, 51, 56),
	DryAsphalt = Color3.fromRGB(54, 57, 63),
	AsphaltPatch = Color3.fromRGB(50, 53, 58),
	TireTrack = Color3.fromRGB(42, 45, 50), -- darker wheel-track strips on plowed lanes (W5)
	Slush = Color3.fromRGB(154, 158, 164), -- grey slush line where plowed snow meets asphalt
	LaneWhite = Color3.fromRGB(224, 228, 232),
	LaneYellow = Color3.fromRGB(220, 176, 52),
	CrosswalkWhite = Color3.fromRGB(222, 226, 230),
	GutterWater = Color3.fromRGB(34, 42, 52),

	-- Sidewalks / stone (crisp light granite/concrete sidewalks & curbs for clean figure-ground contrast against charcoal asphalt)
	SidewalkConcrete = Color3.fromRGB(168, 172, 178),
	SidewalkWet = Color3.fromRGB(136, 140, 146),
	CurbGranite = Color3.fromRGB(144, 148, 154),
	CurbSlate = Color3.fromRGB(140, 144, 150),
	Bluestone = Color3.fromRGB(124, 130, 138),
	Cobblestone = Color3.fromRGB(118, 122, 128),

	-- Facades (calibrated for 2022 4K PBR materials + WOD_HeritageBrick / WOD_RedBrickLoft ColorMaps)
	BrickRed = Color3.fromRGB(168, 114, 102),
	BrickBrown = Color3.fromRGB(148, 112, 96),
	BrickTan = Color3.fromRGB(186, 164, 136),
	BrickPainted = Color3.fromRGB(132, 136, 142),
	Limestone = Color3.fromRGB(192, 184, 168),
	LimestoneDark = Color3.fromRGB(150, 142, 128),
	CarvedStone = Color3.fromRGB(186, 178, 162),
	Brownstone = Color3.fromRGB(146, 108, 92),
	Granite = Color3.fromRGB(124, 128, 134),
	ConcreteFacade = Color3.fromRGB(156, 160, 166),
	Marble = Color3.fromRGB(214, 210, 202),
	Plaster = Color3.fromRGB(212, 206, 196),

	-- Glass
	GlassDark = Color3.fromRGB(48, 68, 92),
	GlassLit = Color3.fromRGB(232, 190, 128),
	GlassLitCool = Color3.fromRGB(176, 196, 220),
	GlassStorefront = Color3.fromRGB(64, 82, 98),

	-- Metal
	WetMetal = Color3.fromRGB(58, 64, 72),
	DarkSteel = Color3.fromRGB(48, 52, 60),
	CastIron = Color3.fromRGB(56, 60, 68),
	Bronze = Color3.fromRGB(122, 94, 56),
	BronzePatina = Color3.fromRGB(118, 92, 58),
	RustedMetal = Color3.fromRGB(88, 58, 42),
	StreetPole = Color3.fromRGB(52, 56, 64),

	-- Winter (2022 Snow pack: a touch brighter than W5 236/240/246 so the sparkle grain survives dusk)
	Snow = Color3.fromRGB(240, 244, 250),
	SnowBank = Color3.fromRGB(228, 234, 242),
	SnowDirty = Color3.fromRGB(176, 180, 186),
	Ice = Color3.fromRGB(178, 196, 212),

	-- Wood / misc
	WoodDark = Color3.fromRGB(78, 56, 40),
	WoodBench = Color3.fromRGB(92, 68, 48),
	Awning = Color3.fromRGB(72, 32, 32),
	TreeBark = Color3.fromRGB(62, 48, 38),
	PineNeedles = Color3.fromRGB(34, 58, 42),
	PineNeedlesSnowy = Color3.fromRGB(48, 70, 56),

	-- Light sources
	WarmLamp = Color3.fromRGB(255, 214, 150),
	SodiumLamp = Color3.fromRGB(255, 176, 92),
	WindowGlow = Color3.fromRGB(255, 206, 142),
}

--------------------------------------------------------------------------------
-- Style table (data-driven; use Palette.apply(part, Palette.Styles.X))
--------------------------------------------------------------------------------
-- Asphalt stays MATTE: Reflectance never above this, wet or dry. Puddles are the only reflective road parts.
Palette.MAX_ASPHALT_REFLECTANCE = 0.08

Palette.Styles = {
	WetAsphalt = { Material = MAT_ASPHALT, Color = Palette.Colors.WetAsphalt, Reflectance = 0.05 } :: Style,
	DryAsphalt = { Material = MAT_ASPHALT, Color = Palette.Colors.DryAsphalt, Reflectance = 0.02 } :: Style,
	AsphaltPatch = { Material = MAT_SLATE, Color = Palette.Colors.AsphaltPatch, Reflectance = 0.02 } :: Style,
	TireTrack = { Material = MAT_ASPHALT, Color = Palette.Colors.TireTrack, Reflectance = 0.03 } :: Style,
	Slush = { Material = MAT_SNOW, Color = Palette.Colors.Slush, Reflectance = 0.0 } :: Style,
	LaneWhite = { Material = MAT_SMOOTH_PLASTIC, Color = Palette.Colors.LaneWhite, Reflectance = 0.03 } :: Style,
	LaneYellow = { Material = MAT_SMOOTH_PLASTIC, Color = Palette.Colors.LaneYellow, Reflectance = 0.03 } :: Style,
	Puddle = { Material = MAT_GLASS, Color = Palette.Colors.GutterWater, Reflectance = 0.22, Transparency = 0.12 } :: Style,

	Sidewalk = { Material = MAT_CONCRETE, Color = Palette.Colors.SidewalkConcrete, Reflectance = 0.02 } :: Style,
	SidewalkWet = { Material = MAT_CONCRETE, Color = Palette.Colors.SidewalkWet, Reflectance = 0.05 } :: Style,
	Curb = { Material = MAT_PAVEMENT, Color = Palette.Colors.CurbGranite, Reflectance = 0.02 } :: Style,
	CurbGranite = { Material = MAT_GRANITE, Color = Palette.Colors.CurbGranite, Reflectance = 0.03 } :: Style,
	Bluestone = { Material = MAT_PAVEMENT, Color = Palette.Colors.Bluestone, Reflectance = 0.03 } :: Style,
	Cobblestone = { Material = MAT_COBBLESTONE, Color = Palette.Colors.Cobblestone, Reflectance = 0.03 } :: Style,
	Pavement = { Material = MAT_PAVEMENT, Color = Palette.Colors.SidewalkConcrete, Reflectance = 0.02 } :: Style,

	BrickRed = { Material = MAT_BRICK, Color = Palette.Colors.BrickRed, Reflectance = 0.0 } :: Style,
	BrickBrown = { Material = MAT_BRICK, Color = Palette.Colors.BrickBrown, Reflectance = 0.0 } :: Style,
	BrickTan = { Material = MAT_BRICK, Color = Palette.Colors.BrickTan, Reflectance = 0.0 } :: Style,
	BrickPainted = { Material = MAT_PLASTER, Color = Palette.Colors.BrickPainted, Reflectance = 0.0 } :: Style,
	Limestone = { Material = MAT_LIMESTONE, Color = Palette.Colors.Limestone, Reflectance = 0.0 } :: Style,
	LimestoneDark = { Material = MAT_SANDSTONE, Color = Palette.Colors.LimestoneDark, Reflectance = 0.0 } :: Style,
	CarvedStone = { Material = MAT_LIMESTONE, Color = Palette.Colors.CarvedStone, Reflectance = 0.02 } :: Style,
	CarvedGranite = { Material = MAT_GRANITE, Color = Color3.fromRGB(116, 114, 110), Reflectance = 0.04 } :: Style,
	Brownstone = { Material = MAT_SANDSTONE, Color = Palette.Colors.Brownstone, Reflectance = 0.0 } :: Style,
	Granite = { Material = MAT_GRANITE, Color = Palette.Colors.Granite, Reflectance = 0.02 } :: Style,
	ConcreteFacade = { Material = MAT_CONCRETE, Color = Palette.Colors.ConcreteFacade, Reflectance = 0.0 } :: Style,
	Marble = { Material = MAT_MARBLE, Color = Palette.Colors.Marble, Reflectance = 0.06 } :: Style,
	Plaster = { Material = MAT_PLASTER, Color = Palette.Colors.Plaster, Reflectance = 0.0 } :: Style,
	Roof = { Material = MAT_ROOF_SHINGLES, Color = Palette.Colors.DarkSteel, Reflectance = 0.0 } :: Style,

	GlassDark = { Material = MAT_GLASS, Color = Palette.Colors.GlassDark, Reflectance = 0.32, Transparency = 0.08 } :: Style,
	GlassLit = { Material = MAT_GLASS, Color = Palette.Colors.GlassLit, Reflectance = 0.3, Transparency = 0.05 } :: Style,
	GlassLitCool = { Material = MAT_GLASS, Color = Palette.Colors.GlassLitCool, Reflectance = 0.3, Transparency = 0.05 } :: Style,
	GlassStorefront = { Material = MAT_GLASS, Color = Palette.Colors.GlassStorefront, Reflectance = 0.34, Transparency = 0.16 } :: Style,

	WetMetal = { Material = MAT_METAL, Color = Palette.Colors.WetMetal, Reflectance = 0.14 } :: Style,
	DarkSteel = { Material = MAT_METAL, Color = Palette.Colors.DarkSteel, Reflectance = 0.10 } :: Style,
	CastIron = { Material = MAT_METAL, Color = Palette.Colors.CastIron, Reflectance = 0.14 } :: Style,
	CarbonSteel = { Material = MAT_METAL, Color = Color3.fromRGB(50, 56, 66), Reflectance = 0.12 } :: Style,
	StreetPole = { Material = MAT_METAL, Color = Palette.Colors.StreetPole, Reflectance = 0.12 } :: Style,
	RustedMetal = { Material = MAT_SLATE, Color = Color3.fromRGB(68, 62, 56), Reflectance = 0.02 } :: Style,
	DiamondPlate = { Material = MAT_DIAMOND_PLATE, Color = Palette.Colors.WetMetal, Reflectance = 0.10 } :: Style,
	Bronze = { Material = MAT_METAL, Color = Palette.Colors.Bronze, Reflectance = 0.18 } :: Style,
	BronzePatina = { Material = MAT_METAL, Color = Palette.Colors.BronzePatina, Reflectance = 0.18 } :: Style,

	Snow = { Material = MAT_SNOW, Color = Palette.Colors.Snow, Reflectance = 0.0 } :: Style,
	SnowBank = { Material = MAT_SNOW, Color = Palette.Colors.SnowBank, Reflectance = 0.0, CastShadow = false } :: Style,
	SnowDirty = { Material = MAT_SNOW, Color = Palette.Colors.SnowDirty, Reflectance = 0.0 } :: Style,
	Ice = { Material = MAT_ICE, Color = Palette.Colors.Ice, Reflectance = 0.14, Transparency = 0.1 } :: Style,

	WoodDark = { Material = MAT_WOOD, Color = Palette.Colors.WoodDark, Reflectance = 0.0 } :: Style,
	WoodPlanks = { Material = MAT_WOOD_PLANKS, Color = Palette.Colors.WoodBench, Reflectance = 0.0 } :: Style,
	Awning = { Material = MAT_FABRIC, Color = Palette.Colors.Awning, Reflectance = 0.0 } :: Style,
	Rubber = { Material = MAT_RUBBER, Color = Palette.Colors.DarkSteel, Reflectance = 0.0 } :: Style,
	TreeBark = { Material = MAT_WOOD, Color = Palette.Colors.TreeBark, Reflectance = 0.0 } :: Style,
	PineNeedles = { Material = Enum.Material.LeafyGrass, Color = Palette.Colors.PineNeedles, Reflectance = 0.0 } :: Style,
	PineNeedlesSnowy = { Material = Enum.Material.LeafyGrass, Color = Palette.Colors.PineNeedlesSnowy, Reflectance = 0.0 } :: Style,

	WarmLamp = { Material = MAT_NEON, Color = Palette.Colors.WarmLamp, Reflectance = 0.0 } :: Style,
	SodiumLamp = { Material = MAT_NEON, Color = Palette.Colors.SodiumLamp, Reflectance = 0.0 } :: Style,

	-- Vehicles (for VehicleCatalog / traffic / police builders -- ZERO rust-blotch materials, soft non-blooming LEDs)
	Chrome = { Material = MAT_METAL, Color = Color3.fromRGB(194, 200, 208), Reflectance = 0.36 } :: Style,
	Tire = { Material = MAT_RUBBER, Color = Color3.fromRGB(42, 45, 52), Reflectance = 0.0 } :: Style,
	Rim = { Material = MAT_METAL, Color = Color3.fromRGB(186, 194, 206), Reflectance = 0.28 } :: Style,
	RimBarrel = { Material = MAT_METAL, Color = Color3.fromRGB(38, 42, 50), Reflectance = 0.08, CastShadow = false } :: Style,
	FasciaRecess = { Material = MAT_SMOOTH_PLASTIC, Color = Color3.fromRGB(34, 37, 44), Reflectance = 0.03, CastShadow = false } :: Style,
	CarGlass = { Material = MAT_GLASS, Color = Color3.fromRGB(34, 44, 56), Reflectance = 0.32, Transparency = 0.22 } :: Style,
	EmergencyRedGlass = { Material = MAT_GLASS, Color = Color3.fromRGB(204, 38, 44), Reflectance = 0.22, Transparency = 0.16, CastShadow = false } :: Style,
	EmergencyBlueGlass = { Material = MAT_GLASS, Color = Color3.fromRGB(38, 114, 224), Reflectance = 0.22, Transparency = 0.16, CastShadow = false } :: Style,
	HeadlightCover = { Material = MAT_GLASS, Color = Color3.fromRGB(196, 210, 226), Reflectance = 0.22, Transparency = 0.48, CastShadow = false } :: Style,
	WheelWellLiner = { Material = MAT_SMOOTH_PLASTIC, Color = Color3.fromRGB(42, 46, 54), Reflectance = 0.0, CastShadow = false } :: Style,
	Undercarriage = { Material = MAT_METAL, Color = Color3.fromRGB(54, 58, 68), Reflectance = 0.08 } :: Style,
	TrackSteel = { Material = MAT_METAL, Color = Color3.fromRGB(58, 62, 72), Reflectance = 0.12 } :: Style,
	TrackGrouser = { Material = MAT_DIAMOND_PLATE, Color = Color3.fromRGB(70, 76, 86), Reflectance = 0.10 } :: Style,
	Taillight = { Material = MAT_NEON, Color = Color3.fromRGB(178, 34, 38), Reflectance = 0.0 } :: Style,
	HeadlightLens = { Material = MAT_NEON, Color = Color3.fromRGB(185, 195, 210), Reflectance = 0.0 } :: Style,
	AmberSignal = { Material = MAT_NEON, Color = Color3.fromRGB(196, 132, 34), Reflectance = 0.0 } :: Style,
	Crosswalk = { Material = MAT_SMOOTH_PLASTIC, Color = Palette.Colors.CrosswalkWhite, Reflectance = 0.04 } :: Style,
}

--------------------------------------------------------------------------------
-- Vehicle Customization Palettes (16 Paints, 6 Rim Styles, 5 Underglow Hues)
--------------------------------------------------------------------------------
Palette.VehiclePaints = {
	[1] = Color3.fromRGB(214, 38, 44),   -- 1. Apex Racing Red
	[2] = Color3.fromRGB(35, 114, 232),  -- 2. Electric Cobalt
	[3] = Color3.fromRGB(234, 178, 32),  -- 3. Solar Gold
	[4] = Color3.fromRGB(72, 206, 62),   -- 4. Hyper Lime
	[5] = Color3.fromRGB(232, 108, 26),  -- 5. Sunset Orange
	[6] = Color3.fromRGB(32, 188, 214),  -- 6. Cyber Cyan
	[7] = Color3.fromRGB(132, 52, 218),  -- 7. Royal Violet
	[8] = Color3.fromRGB(214, 48, 148),  -- 8. Hot Magenta
	[9] = Color3.fromRGB(232, 238, 246), -- 9. Arctic Pearl
	[10] = Color3.fromRGB(24, 168, 96),  -- 10. Emerald Surge
	[11] = Color3.fromRGB(168, 178, 194), -- 11. Titanium Silver
	[12] = Color3.fromRGB(236, 194, 52), -- 12. 24K Champion Gold
	[13] = Color3.fromRGB(46, 50, 60),   -- 13. Stealth Obsidian
	[14] = Color3.fromRGB(72, 88, 62),   -- 14. Tactical Olive
	[15] = Color3.fromRGB(112, 176, 224), -- 15. Frostbite Ice Blue
	[16] = Color3.fromRGB(186, 86, 38),  -- 16. Molten Copper
}

Palette.RimStyles = {
	[1] = { Name = "Alloy Silver", Style = { Material = MAT_METAL, Color = Color3.fromRGB(190, 198, 210), Reflectance = 0.26 } :: Style },
	[2] = { Name = "Carbon Black", Style = { Material = MAT_METAL, Color = Color3.fromRGB(46, 50, 60), Reflectance = 0.12 } :: Style },
	[3] = { Name = "24K Gold", Style = { Material = MAT_METAL, Color = Color3.fromRGB(220, 174, 48), Reflectance = 0.32 } :: Style },
	[4] = { Name = "Cyber Cyan", Style = { Material = MAT_NEON, Color = Color3.fromRGB(54, 174, 196), Reflectance = 0.0 } :: Style },
	[5] = { Name = "Forged Bronze", Style = { Material = MAT_METAL, Color = Color3.fromRGB(154, 112, 66), Reflectance = 0.22 } :: Style },
	[6] = { Name = "Heavy Gunmetal", Style = { Material = MAT_METAL, Color = Color3.fromRGB(66, 72, 84), Reflectance = 0.16 } :: Style },
}

Palette.UnderglowColors = {
	[1] = Color3.fromRGB(44, 184, 210),  -- 1. Cyan Pulse
	[2] = Color3.fromRGB(214, 168, 44),  -- 2. Solar Gold
	[3] = Color3.fromRGB(198, 52, 162),  -- 3. Hyper Magenta
	[4] = Color3.fromRGB(44, 192, 108),  -- 4. Emerald Surge
	[5] = Color3.fromRGB(204, 46, 54),   -- 5. Crimson Blaze
}

--------------------------------------------------------------------------------
-- Core apply
--------------------------------------------------------------------------------
function Palette.apply(part: BasePart, style: Style): BasePart
	part.Material = style.Material
	part.Color = style.Color
	part.Reflectance = style.Reflectance
	if style.Transparency ~= nil then
		part.Transparency = style.Transparency
	end
	if style.CastShadow ~= nil then
		part.CastShadow = style.CastShadow
	end
	return part
end

-- Apply a style to every BasePart under a container (Model / Folder) optionally filtered by name predicate.
function Palette.applyToDescendants(container: Instance, style: Style, predicate: ((BasePart) -> boolean)?): number
	local count = 0
	for _, inst in ipairs(container:GetDescendants()) do
		if inst:IsA("BasePart") and (predicate == nil or predicate(inst)) then
			Palette.apply(inst, style)
			count += 1
		end
	end
	return count
end

--------------------------------------------------------------------------------
-- Named helpers (preferred API)
--------------------------------------------------------------------------------
-- Matte road slab. wet = nil/true -> near-black wet asphalt (Reflectance 0.06), wet = false -> dry (0).
-- Reflectance is clamped to MAX_ASPHALT_REFLECTANCE (0.08) so roads can never read as plastic/mirror.
function Palette.applyAsphalt(part: BasePart, wet: boolean?): BasePart
	Palette.apply(part, if wet == false then Palette.Styles.DryAsphalt else Palette.Styles.WetAsphalt)
	part.Reflectance = math.min(part.Reflectance, Palette.MAX_ASPHALT_REFLECTANCE)
	return part
end

-- Asphalt reflectance for a given rain sheen (0..1): 0.03 dry-ish .. 0.08 full sheen. Used by WeatherTimeService.
function Palette.asphaltReflectanceForSheen(sheen: number): number
	local s = math.clamp(sheen, 0, 1)
	return math.min(0.03 + 0.05 * s, Palette.MAX_ASPHALT_REFLECTANCE)
end

-- Darker wheel-track strip laid on top of a lane (W5: two per lane). Matte, slightly darker than the slab.
function Palette.applyTireTrack(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.TireTrack)
end

function Palette.applySidewalk(part: BasePart, wet: boolean?): BasePart
	return Palette.apply(part, if wet then Palette.Styles.SidewalkWet else Palette.Styles.Sidewalk)
end

-- Curb lip (W5: 0.3-stud Slate). Granite variant kept for landmarks / plazas.
function Palette.applyCurb(part: BasePart, granite: boolean?): BasePart
	return Palette.apply(part, if granite then Palette.Styles.CurbGranite else Palette.Styles.Curb)
end

function Palette.applyBluestone(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Bluestone)
end

function Palette.applyCobblestone(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Cobblestone)
end

function Palette.applyLaneMarking(part: BasePart, yellow: boolean?): BasePart
	return Palette.apply(part, if yellow then Palette.Styles.LaneYellow else Palette.Styles.LaneWhite)
end

-- Gutter puddle: Glass, Reflectance 0.22 - deliberately the ONLY reflective element on the road surface.
function Palette.applyPuddle(part: BasePart): BasePart
	Palette.apply(part, Palette.Styles.Puddle)
	part.CastShadow = false
	return part
end

-- variant: "red" | "brown" | "tan" | "painted" (default "red"). Unknown strings fall back to red.
function Palette.applyBrick(part: BasePart, variant: BrickVariant?): BasePart
	local style: Style
	if variant == "brown" then
		style = Palette.Styles.BrickBrown
	elseif variant == "tan" then
		style = Palette.Styles.BrickTan
	elseif variant == "painted" then
		style = Palette.Styles.BrickPainted
	else
		style = Palette.Styles.BrickRed
	end
	return Palette.apply(part, style)
end

-- Deterministic brick variant from an integer seed (block index, building index...) so a whole
-- facade gets one consistent brick colour while neighbouring buildings differ.
function Palette.brickVariantFromSeed(seed: number): BrickVariant
	local variants: { BrickVariant } = { "red", "brown", "tan", "painted" }
	local idx = (math.abs(math.floor(seed)) % #variants) + 1
	return variants[idx]
end

function Palette.applyLimestone(part: BasePart, dark: boolean?): BasePart
	return Palette.apply(part, if dark then Palette.Styles.LimestoneDark else Palette.Styles.Limestone)
end

-- Warm weathered carved stone for monuments, pedestals, arches, and cornices (granite = true for darker carved granite).
function Palette.applyCarvedStone(part: BasePart, granite: boolean?): BasePart
	return Palette.apply(part, if granite then Palette.Styles.CarvedGranite else Palette.Styles.CarvedStone)
end

function Palette.applyBrownstone(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Brownstone)
end

function Palette.applyGranite(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Granite)
end

function Palette.applyConcreteFacade(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.ConcreteFacade)
end

function Palette.applyMarble(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Marble)
end

function Palette.applyRoof(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Roof)
end

-- lit = true gives a warm interior glow (dusk), lit = false is dark reflective glass.
-- coolLit = true uses a cool fluorescent tone instead of warm incandescent.
function Palette.applyGlassWindow(part: BasePart, lit: boolean?, coolLit: boolean?): BasePart
	if lit then
		return Palette.apply(part, if coolLit then Palette.Styles.GlassLitCool else Palette.Styles.GlassLit)
	end
	return Palette.apply(part, Palette.Styles.GlassDark)
end

function Palette.applyStorefrontGlass(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.GlassStorefront)
end

function Palette.applyWetMetal(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.WetMetal)
end

function Palette.applyDarkSteel(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.DarkSteel)
end

-- Dark gunmetal cast iron with subtle sheen for railings, bollards, fences, and lamp hardware.
function Palette.applyCastIron(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.CastIron)
end

-- Rich warm aged bronze patina for monuments and civic sculpture.
function Palette.applyBronzePatina(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.BronzePatina)
end

function Palette.applyStreetPole(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.StreetPole)
end

function Palette.applyRustedMetal(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.RustedMetal)
end

function Palette.applyDiamondPlate(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.DiamondPlate)
end

-- Sidewalk / ground snow (W5: Enum.Material.Snow RGB(236,240,246)). dirty = true for trampled grey snow.
function Palette.applySnow(part: BasePart, dirty: boolean?): BasePart
	return Palette.apply(part, if dirty then Palette.Styles.SnowDirty else Palette.Styles.Snow)
end

-- Plowed snow bank along a curb (W5: 0.8-stud wedges). No shadow casting (thousands of them).
function Palette.applySnowBank(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.SnowBank)
end

-- Grey slush line where a snow bank meets the asphalt.
function Palette.applySlush(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Slush)
end

function Palette.applyIce(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Ice)
end

function Palette.applyWood(part: BasePart, planks: boolean?): BasePart
	return Palette.apply(part, if planks then Palette.Styles.WoodPlanks else Palette.Styles.WoodDark)
end

function Palette.applyAwning(part: BasePart, color: Color3?): BasePart
	Palette.apply(part, Palette.Styles.Awning)
	if color then
		part.Color = Palette.desaturate(color, 0.35)
	end
	return part
end

function Palette.applyTreeBark(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.TreeBark)
end

function Palette.applyPineNeedles(part: BasePart, snowy: boolean?): BasePart
	return Palette.apply(part, if snowy then Palette.Styles.PineNeedlesSnowy else Palette.Styles.PineNeedles)
end

-- Warm lamp heads / lit signage. Keeps Neon (blooms under the dusk stack).
function Palette.applyWarmLamp(part: BasePart, sodium: boolean?): BasePart
	return Palette.apply(part, if sodium then Palette.Styles.SodiumLamp else Palette.Styles.WarmLamp)
end

function Palette.applyCrosswalk(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Crosswalk)
end

--------------------------------------------------------------------------------
-- Vehicle helpers (body paint keeps the player's chosen hue but tames saturation so it
-- reads as painted metal, not toy plastic; low Reflectance picks up the sky in Future lighting)
--------------------------------------------------------------------------------
function Palette.applyCarPaint(part: BasePart, color: Color3, matte: boolean?): BasePart
	part.Material = MAT_METAL
	part.Color = Palette.realisticPaint(color)
	part.Reflectance = if matte then 0.04 else 0.22
	return part
end

function Palette.applyVehicleFinish(part: BasePart, color: Color3, finish: string?): BasePart
	local toned = Palette.realisticPaint(color)
	local f = string.lower(tostring(finish or "Gloss"))
	if f == "metallic" or f == "metal" then
		part.Material = MAT_METAL
		part.Color = toned
		part.Reflectance = 0.30
	elseif f == "mattearmor" or f == "matte_armor" or f == "matte" or f == "satin" then
		part.Material = MAT_METAL
		part.Color = Palette.desaturate(toned, 0.14)
		part.Reflectance = 0.04
	elseif f == "neontrim" or f == "neon_trim" or f == "neon" then
		part.Material = MAT_METAL
		part.Color = toned
		part.Reflectance = 0.26
	else
		-- "Gloss" default: crisp metallic clearcoat sheen under overcast sky
		part.Material = MAT_METAL
		part.Color = toned
		part.Reflectance = 0.22
	end
	return part
end

function Palette.applyCarbonSteel(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.CarbonSteel)
end

function Palette.applyAmberSignal(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.AmberSignal)
end

function Palette.applyRimStyle(part: BasePart, rimIndex: number?): BasePart
	local idx = math.clamp(math.floor(tonumber(rimIndex) or 1), 1, #Palette.RimStyles)
	local entry = Palette.RimStyles[idx] or Palette.RimStyles[1]
	return Palette.apply(part, entry.Style)
end

function Palette.getVehiclePaint(paintIndex: number?): Color3?
	local n = tonumber(paintIndex)
	if not n then
		return nil
	end
	local idx = math.floor(n)
	if idx >= 1 and idx <= #Palette.VehiclePaints then
		return Palette.VehiclePaints[idx]
	end
	return nil
end

function Palette.getUnderglowColor(underglowIndex: number?): Color3?
	local n = tonumber(underglowIndex)
	if not n then
		return nil
	end
	local idx = math.floor(n)
	if idx >= 1 and idx <= #Palette.UnderglowColors then
		return Palette.UnderglowColors[idx]
	end
	return nil
end

function Palette.applyWheelWell(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.WheelWellLiner)
end

function Palette.applyHeadlightCover(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.HeadlightCover)
end

function Palette.applyTrackSteel(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.TrackSteel)
end

function Palette.applyTrackGrouser(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.TrackGrouser)
end

function Palette.applyChrome(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Chrome)
end

function Palette.applyTire(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Tire)
end

function Palette.applyRim(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Rim)
end

function Palette.applyRimBarrel(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.RimBarrel)
end

function Palette.applyFasciaRecess(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.FasciaRecess)
end

function Palette.applyCarGlass(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.CarGlass)
end

function Palette.applyUndercarriage(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Undercarriage)
end

function Palette.applyTaillight(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.Taillight)
end

function Palette.applyHeadlightLens(part: BasePart): BasePart
	return Palette.apply(part, Palette.Styles.HeadlightLens)
end

--------------------------------------------------------------------------------
-- Colour utilities for other agents (keep saturated "plastic" colours in check)
--------------------------------------------------------------------------------

-- Pull a colour toward grey by `amount` (0 = unchanged, 1 = fully grey).
function Palette.desaturate(color: Color3, amount: number): Color3
	local a = math.clamp(amount, 0, 1)
	local luma = color.R * 0.299 + color.G * 0.587 + color.B * 0.114
	return Color3.new(
		color.R + (luma - color.R) * a,
		color.G + (luma - color.G) * a,
		color.B + (luma - color.B) * a
	)
end

-- Multiply brightness (0.8 = 20% darker).
function Palette.darken(color: Color3, factor: number): Color3
	local f = math.clamp(factor, 0, 1)
	return Color3.new(color.R * f, color.G * f, color.B * f)
end

-- Cool a colour slightly toward blue-grey (used for shadowed winter surfaces).
function Palette.coolTint(color: Color3, amount: number): Color3
	local a = math.clamp(amount, 0, 1)
	local cool = Color3.fromRGB(92, 108, 132)
	return color:Lerp(cool, a)
end

-- Tame any saturated "cartoon" vehicle or prop colour so it reads as painted metal under overcast lighting.
-- Keeps hue, reduces saturation ~22% and preserves luminance (~96%) so dark colors never crush on Metal.
function Palette.realisticPaint(color: Color3): Color3
	local h, s, v = color:ToHSV()
	return Color3.fromHSV(h, math.clamp(s * 0.78, 0, 1), math.clamp(v * 0.96, 0, 1))
end

-- Slight per-instance variation so repeated facades do not look stamped. jitter ~ 0.03-0.06.
function Palette.jitter(color: Color3, jitter: number, seed: number?): Color3
	local rng = if seed then Random.new(seed) else Random.new()
	local j = math.clamp(jitter, 0, 0.3)
	local d = (rng:NextNumber() * 2 - 1) * j
	return Color3.new(
		math.clamp(color.R + d, 0, 1),
		math.clamp(color.G + d, 0, 1),
		math.clamp(color.B + d, 0, 1)
	)
end

--------------------------------------------------------------------------------
-- World-level passes (used by WeatherTimeService; safe for others to call too)
--------------------------------------------------------------------------------

-- Returns true if a part looks like a window pane (Glass material or Window-ish name).
function Palette.isWindowPart(part: BasePart): boolean
	if part.Material ~= MAT_GLASS then
		return false
	end
	local n = string.lower(part.Name)
	return string.find(n, "window") ~= nil or string.find(n, "glass") ~= nil or string.find(n, "pane") ~= nil
end

-- Returns true if a part is a drivable road slab (not paint, not puddle).
function Palette.isRoadPart(part: BasePart): boolean
	local n = part.Name
	return n == "RoadNS" or n == "RoadEW" or n == "GrandCentralAveNS" or n == "Road" or n == "RoadSlab"
end

-- Returns true if a part is a sidewalk slab (or its curb lip).
function Palette.isSidewalkPart(part: BasePart): boolean
	local n = part.Name
	return string.sub(n, 1, 13) == "SidewalkBlock" or n == "Sidewalk" or n == "Curb" or n == "CurbLip" or n == "SidewalkSnow"
end

-- Returns true if a part is a plowed snow bank / tire track overlay (W5 dressing; never restyled by weather passes).
function Palette.isRoadDressingPart(part: BasePart): boolean
	local n = part.Name
	return n == "SnowBank" or n == "TireTrack" or n == "Slush"
end

--------------------------------------------------------------------------------
-- Material families (R3-D3): DestructionService picks debris shapes, particles and foley per family.
-- Every Enum.Material in the Roblox API maps to exactly one family; unknown/new materials fall to "Other".
--------------------------------------------------------------------------------
export type MaterialFamily = "Glass" | "Wood" | "Metal" | "Snow" | "Concrete" | "Neon" | "Other"

local FAMILY_BY_MATERIAL_NAME: { [string]: MaterialFamily } = {
	Glass = "Glass",
	ForceField = "Glass",
	Ice = "Glass", -- frozen pond / icicles shatter like glass
	Wood = "Wood",
	WoodPlanks = "Wood",
	Cardboard = "Wood",
	Metal = "Metal",
	DiamondPlate = "Metal",
	CorrodedMetal = "Metal",
	Foil = "Metal",
	Snow = "Snow",
	Concrete = "Concrete",
	Brick = "Concrete",
	Cobblestone = "Concrete",
	Slate = "Concrete",
	Granite = "Concrete",
	Marble = "Concrete",
	Pavement = "Concrete",
	Limestone = "Concrete",
	Sandstone = "Concrete",
	Basalt = "Concrete",
	Rock = "Concrete",
	Asphalt = "Concrete",
	Pebble = "Concrete",
	Sand = "Concrete",
	Ground = "Concrete",
	Mud = "Concrete",
	Salt = "Concrete",
	Plaster = "Concrete",
	ClayRoofTiles = "Concrete",
	RoofShingles = "Concrete",
	CrackedLava = "Concrete",
	LeafyGrass = "Concrete",
	Grass = "Concrete",
	Neon = "Neon",
}

-- Family for one material. Plastic / SmoothPlastic / Fabric / Leather / Carpet / Rubber -> "Other" (base-colour chunks + puff).
function Palette.materialFamily(material: Enum.Material?): MaterialFamily
	if material == nil then
		return "Other"
	end
	return FAMILY_BY_MATERIAL_NAME[material.Name] or "Other"
end

-- Dominant family of a prop by part volume. Neon wins at >= 25% of the volume (a sign with a neon tube should
-- flicker-and-burst), Glass at >= 35% (a window strip / vending machine front). Single parts return their own family.
function Palette.dominantFamily(inst: Instance): MaterialFamily
	if inst:IsA("BasePart") then
		return Palette.materialFamily(inst.Material)
	end
	local volumeByFamily: { [string]: number } = {}
	local total = 0
	for _, d in ipairs(inst:GetDescendants()) do
		if d:IsA("BasePart") then
			local s = d.Size
			local v = math.max(s.X * s.Y * s.Z, 0.01)
			local fam = Palette.materialFamily(d.Material)
			volumeByFamily[fam] = (volumeByFamily[fam] or 0) + v
			total += v
		end
	end
	if total <= 0 then
		return "Other"
	end
	if (volumeByFamily.Neon or 0) / total >= 0.25 then
		return "Neon"
	end
	if (volumeByFamily.Glass or 0) / total >= 0.35 then
		return "Glass"
	end
	local best: MaterialFamily = "Other"
	local bestV = -1
	for fam, v in pairs(volumeByFamily) do
		if v > bestV then
			bestV = v
			best = fam :: MaterialFamily
		end
	end
	return best
end

return Palette

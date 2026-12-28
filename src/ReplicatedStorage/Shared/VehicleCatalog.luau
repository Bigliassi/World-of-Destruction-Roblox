--!strict
--[[
	VehicleCatalog.luau
	Shared definition, customization engine & contoured procedural 3D model builder
	for all 14 playable & traffic vehicle archetypes across 6 Smash Tiers in
	World of Destruction (Ironhaven City).

	Canonical 14-Vehicle Fleet:
	  1.  Compact       - Ironhaven Turbo Hatch   (T1) Hot-hatch with roof spoiler, raked windshield, flared arches
	  2.  Sedan         - Street Bruiser V6       (T1) Sleek 4-door sport saloon with front splitter & twin exhausts
	  3.  Muscle        - Tempest V8 Muscle       (T2) Fastback coupe, recessed muscle grille, subtle satin hood cowl
	  4.  Rally         - Frostbite AWD Rally     (T2) Widebody rally car, roof air scoop, 4 rally fog pods, high wing
	  5.  SUV           - Sentinel 4x4 Armored    (T3) Tactical armored SUV, roof rack, angled bullbar, off-road tires
	  6.  Pickup        - Tundra Rammer 6x6       (T3) Extended heavy 6x6 pickup with 6 wheels, rollbar & open bed
	  7.  Sports        - Vortex GT Hypercar      (T3) Low-slung wedge supercar, tear-drop canopy, diffuser & GT wing
	  8.  Van           - Vaultbreaker Heavy Rig  (T4) Armored tactical transport truck, sloped visor, side armor plates
	  9.  MonsterTruck  - Glacier XL Monster      (T4) High-clearance tubular suspension struts, deep-tread monster tires
	  10. SemiTruck     - Colossal Wedge Semi     (T4) Long-nose heavy semi tractor, twin chrome stacks & steel wedge plow
	  11. DumpTruck     - Quarry Titan Hauler     (T5) Massive mining dump truck, angled ribbed dump bed & cab stone-guard
	  12. Bulldozer     - Goliath Tracked Dozer   (T5) Heavy dark-gunmetal tracked dozer, ROPS cab, ripper & front blade
	  13. WreckerCrane  - Ironclad Siege Wrecker  (T6) Heavy 6-wheel armored demolition crane rig, rear boom & battering ram
	  14. ApexLeviathan - Leviathan Twin-Track    (T6) Flagship futuristic twin-track siege crawler, stealth armor & turbines
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Palette = require(script.Parent:WaitForChild("MaterialPalette"))

local GameConfig: any = nil
pcall(function()
	local gcMod = script.Parent:FindFirstChild("GameConfig")
	if gcMod and gcMod:IsA("ModuleScript") then
		GameConfig = require(gcMod)
	end
end)

export type VehicleArchetypeConfig = {
	Id: string,
	DisplayName: string,
	ShortDisplayName: string?,
	Tagline: string,
	Category: string,
	BaseSmashTier: number,
	UnlockCost: number,
	Price: number?,
	CoinReward: number,
	SpawnWeight: number,

	-- Core performance & physics attributes
	MaxHealth: number,
	Mass: number,
	MaxSpeed: number,        -- studs/sec forward top speed
	ReverseSpeed: number,    -- studs/sec reverse top speed
	Acceleration: number,    -- studs/sec^2
	BrakeDecel: number,      -- studs/sec^2
	TurnSpeed: number,       -- rad/sec base steering authority
	DriftFactor: number,     -- lateral slip & drift boost multiplier
	RamMultiplier: number,   -- destruction damage multiplier on impact
	NitroCapacity: number,   -- seconds of full nitro burn
	HoverHeight: number,     -- chassis height above ground

	-- Dimensions (studs)
	Size: Vector3,           -- Chassis bounding size (Width, Height, Length)
	WheelRadius: number,
	WheelWidth: number,
	WheelbaseOffsetZ: number,
	TrackOffsetX: number,

	-- Default styling & silhouette flags
	PrimaryColor: Color3,
	SecondaryColor: Color3,
	AccentColor: Color3,
	DefaultFinish: string?,
	HasMuscleCowl: boolean?,
	HasRallyKit: boolean?,
	HasSpoiler: boolean?,
	HasHypercarAero: boolean?,
	HasTruckBed: boolean?,
	HasRoofRails: boolean?,
	HasSixWheels: boolean?,
	HasDeepTreadLugs: boolean?,
	HasArmoredVanBody: boolean?,
	HasMonsterSuspension: boolean?,
	HasSemiRig: boolean?,
	HasDumpBed: boolean?,
	HasTracks: boolean?,
	HasBulldozerBlade: boolean?,
	HasWreckerBoom: boolean?,
	HasLeviathanArmor: boolean?,
	IsRobuxExotic: boolean?,
	IsSpecialVehicle: boolean?,
	CoreCost: number?,
	MilestoneLevel: number?,
	StoryArcUnlock: string?,
	GamePassKey: string?,
	RobuxPrice: number?,
	TopSpeed: number?,
	HasCyberHoverPods: boolean?,
	HasPhantomStealthKit: boolean?,
	HasGoldenSiegeKit: boolean?,
	HasAlienMechKit: boolean?,
	HasValkyrieBuggyKit: boolean?,
	HasInterceptorAPCKit: boolean?,
	HasCryoHalftrackKit: boolean?,
	HasRailgunTankKit: boolean?,
	HasNebulaHypercarKit: boolean?,
	HasOverlordCrawlerKit: boolean?,
	HasBuiltInAutoTurretPerk: boolean?,
}

export type CustomizationOptions = {
	PaintIndex: number?,     -- 1..16 (GameConfig.PaintPalette / Palette.VehiclePaints)
	PrimaryColor: Color3?,   -- optional explicit Color3 fallback
	Finish: string?,         -- "Metallic" | "Gloss" | "MatteArmor" | "NeonTrim"
	RimIndex: number?,       -- 1..6 (Alloy Silver, Carbon Black, 24K Gold, Cyber Cyan, Forged Bronze, Heavy Gunmetal)
	UnderglowIndex: number?, -- 0..5 (0=Off, 1=Cyan, 2=Solar Gold, 3=Hyper Magenta, 4=Emerald, 5=Crimson)
}

export type BuildOptions = {
	PrimaryColor: Color3?,
	SecondaryColor: Color3?,
	AccentColor: Color3?,
	PaintIndex: number?,
	Finish: string?,
	RimIndex: number?,
	UnderglowIndex: number?,
	OwnerUserId: number?,
	OwnerName: string?,
	IsTraffic: boolean?,
	EngineLevel: number?,
	ArmorLevel: number?,
	NitroLevel: number?,
	PlowLevel: number?,
	MagnetLevel: number?,
	SpikedDozerBlade: boolean?,
	PassiveGadget: string?,
	IsZeroBasedUpgrades: boolean?,
	BulkScale: number?,
	HasRamPlow: boolean?,
	IsShowcaseDisplay: boolean?,
	CFrame: CFrame?,
	SkinColor: Color3?,
}

local VehicleCatalog = {}

-- Seated-driver parts welded to DriveSeat (hidden on foot, shown when occupied)
VehicleCatalog.DriverPartNames = {
	"DriverSilhouetteHelmet",
	"DriverSilhouetteTorso",
	"DriverArmL",
	"DriverArmR",
	"DriverHandL",
	"DriverHandR",
}
VehicleCatalog.DriverSkinPartNames = { "DriverSilhouetteHelmet", "DriverHandL", "DriverHandR" }
VehicleCatalog.DefaultDriverSkin = Color3.fromRGB(217, 160, 115)
VehicleCatalog.SteeringPartNames = { "SteeringWheel", "SteeringColumn" }
VehicleCatalog.WheelColliderNames = {
	"WheelCollider_FL",
	"WheelCollider_FR",
	"WheelCollider_RL",
	"WheelCollider_RR",
}

-- Ordered list of all 14 canonical cash vehicles + 4 exclusive Robux Exotic combat vehicles (18 total)
VehicleCatalog.CashOrderedIds = {
	"Compact",
	"Sedan",
	"Muscle",
	"Rally",
	"SUV",
	"Pickup",
	"Sports",
	"Van",
	"MonsterTruck",
	"SemiTruck",
	"DumpTruck",
	"Bulldozer",
	"WreckerCrane",
	"ApexLeviathan",
}

VehicleCatalog.RobuxExoticIds = {
	"CyberHover",
	"PhantomBuggy",
	"GoldenDozer",
	"AlienMechAPC",
	"ValkyrieBuggy",
	"InterceptorAPC",
	"CryoHalftrack",
	"RailgunTank",
	"NebulaHypercar",
	"OverlordCrawler",
}
VehicleCatalog.SpecialVehicleIds = VehicleCatalog.RobuxExoticIds

VehicleCatalog.OrderedIds = {
	"Compact",
	"Sedan",
	"Muscle",
	"Rally",
	"SUV",
	"Pickup",
	"Sports",
	"Van",
	"MonsterTruck",
	"SemiTruck",
	"DumpTruck",
	"Bulldozer",
	"WreckerCrane",
	"ApexLeviathan",
	"CyberHover",
	"PhantomBuggy",
	"GoldenDozer",
	"AlienMechAPC",
	"ValkyrieBuggy",
	"InterceptorAPC",
	"CryoHalftrack",
	"RailgunTank",
	"NebulaHypercar",
	"OverlordCrawler",
}
VehicleCatalog.AllOrderedIds = VehicleCatalog.OrderedIds

-- Tone-mapped player & commuter traffic palettes (styled through MaterialPalette)
VehicleCatalog.PlayerPalette = {
	ApexRacingRed = Palette.VehiclePaints[1],
	ElectricCobalt = Palette.VehiclePaints[2],
	SolarGold = Palette.VehiclePaints[3],
	HyperLime = Palette.VehiclePaints[4],
	SunsetOrange = Palette.VehiclePaints[5],
	CyberCyan = Palette.VehiclePaints[6],
	RoyalViolet = Palette.VehiclePaints[7],
	HotMagenta = Palette.VehiclePaints[8],
	ArcticPearl = Palette.VehiclePaints[9],
	EmeraldSurge = Palette.VehiclePaints[10],
	TitaniumSilver = Palette.VehiclePaints[11],
	ChampionGold24K = Palette.VehiclePaints[12],
	StealthObsidian = Palette.VehiclePaints[13],
	TacticalOlive = Palette.VehiclePaints[14],
	FrostbiteBlue = Palette.VehiclePaints[15],
	MoltenCopper = Palette.VehiclePaints[16],
}

VehicleCatalog.TrafficPalette = {
	Color3.fromRGB(28, 33, 41),    -- Obsidian Black
	Color3.fromRGB(48, 54, 66),    -- Shadow Charcoal
	Color3.fromRGB(72, 78, 92),    -- Dark Gunmetal
	Color3.fromRGB(115, 122, 134), -- Smoked Pewter
	Color3.fromRGB(32, 52, 96),    -- Midnight Blue
	Color3.fromRGB(110, 32, 38),   -- Dark Oxblood
	Color3.fromRGB(38, 66, 56),    -- Dark Pine
	Color3.fromRGB(204, 210, 218), -- Metro Silver
	Color3.fromRGB(208, 160, 42),  -- Ironhaven Cab Ochre
}

VehicleCatalog.Archetypes = {
	-- ==================== TIER 1 ====================
	Compact = {
		Id = "Compact",
		DisplayName = "Ironhaven Turbo Hatch",
		ShortDisplayName = "Turbo Hatch",
		Tagline = "Agile hot-hatch with roof aero wing, raked windshield & flared arches",
		Category = "Starter",
		BaseSmashTier = 1,
		UnlockCost = 0,
		Price = 0,
		CoinReward = 16,
		SpawnWeight = 6,

		MaxHealth = 100,
		Mass = 1100,
		MaxSpeed = 60,
		ReverseSpeed = 26,
		Acceleration = 28,
		BrakeDecel = 96,
		TurnSpeed = 2.55,
		DriftFactor = 1.35,
		RamMultiplier = 1.00,
		NitroCapacity = 3.8,
		HoverHeight = 1.95,

		Size = Vector3.new(6.3, 2.05, 12.6),
		WheelRadius = 1.38,
		WheelWidth = 0.94,
		WheelbaseOffsetZ = 4.05,
		TrackOffsetX = 3.16,

		PrimaryColor = Color3.fromRGB(214, 38, 44),
		SecondaryColor = Color3.fromRGB(26, 30, 38),
		AccentColor = Color3.fromRGB(224, 178, 48),
		DefaultFinish = "Metallic",
	},

	Sedan = {
		Id = "Sedan",
		DisplayName = "Street Bruiser V6",
		ShortDisplayName = "Bruiser V6",
		Tagline = "Sleek 4-door sport saloon with front aero splitter & twin exhausts",
		Category = "Street",
		BaseSmashTier = 1,
		UnlockCost = 650,
		Price = 650,
		CoinReward = 18,
		SpawnWeight = 7,

		MaxHealth = 130,
		Mass = 1420,
		MaxSpeed = 66,
		ReverseSpeed = 28,
		Acceleration = 30,
		BrakeDecel = 96,
		TurnSpeed = 2.44,
		DriftFactor = 1.22,
		RamMultiplier = 1.15,
		NitroCapacity = 4.0,
		HoverHeight = 2.05,

		Size = Vector3.new(6.7, 2.08, 14.8),
		WheelRadius = 1.44,
		WheelWidth = 0.98,
		WheelbaseOffsetZ = 4.85,
		TrackOffsetX = 3.36,

		PrimaryColor = Color3.fromRGB(35, 114, 232),
		SecondaryColor = Color3.fromRGB(24, 28, 36),
		AccentColor = Color3.fromRGB(196, 206, 220),
		DefaultFinish = "Metallic",
	},

	-- ==================== TIER 2 ====================
	Muscle = {
		Id = "Muscle",
		DisplayName = "Tempest V8 Muscle",
		ShortDisplayName = "Tempest V8",
		Tagline = "Fastback V8 coupe with recessed muscle grille & satin cowl hood",
		Category = "Muscle",
		BaseSmashTier = 2,
		UnlockCost = 2200,
		Price = 2200,
		CoinReward = 24,
		SpawnWeight = 4,

		MaxHealth = 165,
		Mass = 1680,
		MaxSpeed = 74,
		ReverseSpeed = 29,
		Acceleration = 34,
		BrakeDecel = 98,
		TurnSpeed = 2.38,
		DriftFactor = 1.52,
		RamMultiplier = 1.40,
		NitroCapacity = 4.4,
		HoverHeight = 2.05,

		Size = Vector3.new(7.1, 2.06, 15.4),
		WheelRadius = 1.48,
		WheelWidth = 1.12,
		WheelbaseOffsetZ = 5.05,
		TrackOffsetX = 3.56,

		PrimaryColor = Color3.fromRGB(232, 108, 26),
		SecondaryColor = Color3.fromRGB(22, 24, 30),
		AccentColor = Color3.fromRGB(204, 210, 220),
		DefaultFinish = "Metallic",
		HasMuscleCowl = true,
		HasSpoiler = true,
	},

	Rally = {
		Id = "Rally",
		DisplayName = "Frostbite AWD Rally",
		ShortDisplayName = "Frostbite AWD",
		Tagline = "Widebody AWD rally weapon with roof scoop, 4 fog pods & high wing",
		Category = "Rally",
		BaseSmashTier = 2,
		UnlockCost = 5000,
		Price = 5000,
		CoinReward = 26,
		SpawnWeight = 3,

		MaxHealth = 160,
		Mass = 1540,
		MaxSpeed = 77,
		ReverseSpeed = 30,
		Acceleration = 36,
		BrakeDecel = 104,
		TurnSpeed = 2.58,
		DriftFactor = 1.48,
		RamMultiplier = 1.35,
		NitroCapacity = 4.6,
		HoverHeight = 2.10,

		Size = Vector3.new(6.9, 2.12, 13.8),
		WheelRadius = 1.45,
		WheelWidth = 1.08,
		WheelbaseOffsetZ = 4.45,
		TrackOffsetX = 3.52,

		PrimaryColor = Color3.fromRGB(112, 176, 224),
		SecondaryColor = Color3.fromRGB(26, 30, 38),
		AccentColor = Color3.fromRGB(234, 178, 32),
		DefaultFinish = "Gloss",
		HasRallyKit = true,
	},

	-- ==================== TIER 3 ====================
	SUV = {
		Id = "SUV",
		DisplayName = "Sentinel 4x4 Armored",
		ShortDisplayName = "Sentinel 4x4",
		Tagline = "Tactical armored 4x4 with expedition rack, angled bullbar & off-road tires",
		Category = "Armored",
		BaseSmashTier = 3,
		UnlockCost = 11000,
		Price = 11000,
		CoinReward = 28,
		SpawnWeight = 4,

		MaxHealth = 235,
		Mass = 2420,
		MaxSpeed = 66,
		ReverseSpeed = 27,
		Acceleration = 29,
		BrakeDecel = 94,
		TurnSpeed = 2.24,
		DriftFactor = 1.12,
		RamMultiplier = 1.75,
		NitroCapacity = 4.5,
		HoverHeight = 2.48,

		Size = Vector3.new(7.4, 2.72, 16.0),
		WheelRadius = 1.72,
		WheelWidth = 1.20,
		WheelbaseOffsetZ = 5.25,
		TrackOffsetX = 3.72,

		PrimaryColor = Color3.fromRGB(72, 88, 62),
		SecondaryColor = Color3.fromRGB(28, 31, 38),
		AccentColor = Color3.fromRGB(186, 194, 206),
		DefaultFinish = "MatteArmor",
		HasRoofRails = true,
	},

	Pickup = {
		Id = "Pickup",
		DisplayName = "Tundra Rammer 6x6",
		ShortDisplayName = "Rammer 6x6",
		Tagline = "Extended heavy 6x6 off-road pickup with tandem rear axles & rollbar",
		Category = "Heavy",
		BaseSmashTier = 3,
		UnlockCost = 22000,
		Price = 22000,
		CoinReward = 30,
		SpawnWeight = 3,

		MaxHealth = 265,
		Mass = 2880,
		MaxSpeed = 69,
		ReverseSpeed = 27,
		Acceleration = 31,
		BrakeDecel = 95,
		TurnSpeed = 2.22,
		DriftFactor = 1.16,
		RamMultiplier = 1.95,
		NitroCapacity = 4.6,
		HoverHeight = 2.55,

		Size = Vector3.new(7.6, 2.62, 18.6),
		WheelRadius = 1.74,
		WheelWidth = 1.22,
		WheelbaseOffsetZ = 6.30,
		TrackOffsetX = 3.84,

		PrimaryColor = Color3.fromRGB(186, 86, 38),
		SecondaryColor = Color3.fromRGB(28, 31, 38),
		AccentColor = Color3.fromRGB(224, 178, 48),
		DefaultFinish = "Metallic",
		HasTruckBed = true,
		HasSixWheels = true,
	},

	Sports = {
		Id = "Sports",
		DisplayName = "Vortex GT Hypercar",
		ShortDisplayName = "Vortex GT",
		Tagline = "Low-slung wedge hypercar with tear-drop canopy, rear diffuser & GT wing",
		Category = "Hypercar",
		BaseSmashTier = 3,
		UnlockCost = 42000,
		Price = 42000,
		CoinReward = 36,
		SpawnWeight = 2,

		MaxHealth = 190,
		Mass = 1520,
		MaxSpeed = 88,
		ReverseSpeed = 32,
		Acceleration = 39,
		BrakeDecel = 112,
		TurnSpeed = 2.66,
		DriftFactor = 1.40,
		RamMultiplier = 1.85,
		NitroCapacity = 5.4,
		HoverHeight = 1.82,

		Size = Vector3.new(7.3, 1.82, 15.4),
		WheelRadius = 1.44,
		WheelWidth = 1.16,
		WheelbaseOffsetZ = 4.95,
		TrackOffsetX = 3.66,

		PrimaryColor = Color3.fromRGB(28, 32, 42),
		SecondaryColor = Color3.fromRGB(18, 20, 26),
		AccentColor = Color3.fromRGB(54, 174, 196),
		DefaultFinish = "Metallic",
		HasSpoiler = true,
		HasHypercarAero = true,
	},

	-- ==================== TIER 4 ====================
	Van = {
		Id = "Van",
		DisplayName = "Vaultbreaker Heavy Rig",
		ShortDisplayName = "Vaultbreaker",
		Tagline = "Armored tactical transport rig with sloped ballistic visor & side plating",
		Category = "Tactical",
		BaseSmashTier = 4,
		UnlockCost = 48000,
		Price = 48000,
		CoinReward = 40,
		SpawnWeight = 2,

		MaxHealth = 340,
		Mass = 3650,
		MaxSpeed = 63,
		ReverseSpeed = 25,
		Acceleration = 28,
		BrakeDecel = 96,
		TurnSpeed = 2.12,
		DriftFactor = 1.02,
		RamMultiplier = 2.35,
		NitroCapacity = 4.8,
		HoverHeight = 2.55,

		Size = Vector3.new(7.8, 3.35, 17.4),
		WheelRadius = 1.78,
		WheelWidth = 1.24,
		WheelbaseOffsetZ = 5.65,
		TrackOffsetX = 3.90,

		PrimaryColor = Color3.fromRGB(44, 50, 62),
		SecondaryColor = Color3.fromRGB(24, 27, 34),
		AccentColor = Color3.fromRGB(214, 168, 44),
		DefaultFinish = "MatteArmor",
		HasArmoredVanBody = true,
	},

	MonsterTruck = {
		Id = "MonsterTruck",
		DisplayName = "Glacier XL Monster",
		ShortDisplayName = "Glacier XL",
		Tagline = "Towering tubular suspension struts & deep-lug oversized monster tires",
		Category = "Demolition",
		BaseSmashTier = 4,
		UnlockCost = 88000,
		Price = 88000,
		CoinReward = 46,
		SpawnWeight = 0,

		MaxHealth = 370,
		Mass = 4150,
		MaxSpeed = 66,
		ReverseSpeed = 27,
		Acceleration = 31,
		BrakeDecel = 92,
		TurnSpeed = 2.14,
		DriftFactor = 1.14,
		RamMultiplier = 2.65,
		NitroCapacity = 5.0,
		HoverHeight = 4.15,

		Size = Vector3.new(8.2, 2.75, 17.0),
		WheelRadius = 2.85,
		WheelWidth = 2.10,
		WheelbaseOffsetZ = 5.45,
		TrackOffsetX = 4.52,

		PrimaryColor = Color3.fromRGB(132, 52, 218),
		SecondaryColor = Color3.fromRGB(26, 29, 36),
		AccentColor = Color3.fromRGB(72, 206, 62),
		DefaultFinish = "Metallic",
		HasTruckBed = true,
		HasMonsterSuspension = true,
		HasDeepTreadLugs = true,
	},

	SemiTruck = {
		Id = "SemiTruck",
		DisplayName = "Colossal Wedge Semi",
		ShortDisplayName = "Wedge Semi",
		Tagline = "Long-nose 6x4 heavy semi tractor with twin chrome stacks & steel wedge plow",
		Category = "HeavyHaul",
		BaseSmashTier = 4,
		UnlockCost = 130000,
		Price = 130000,
		CoinReward = 52,
		SpawnWeight = 0,

		MaxHealth = 450,
		Mass = 5400,
		MaxSpeed = 65,
		ReverseSpeed = 24,
		Acceleration = 28,
		BrakeDecel = 98,
		TurnSpeed = 1.98,
		DriftFactor = 0.96,
		RamMultiplier = 2.95,
		NitroCapacity = 5.2,
		HoverHeight = 2.65,

		Size = Vector3.new(8.4, 3.45, 20.6),
		WheelRadius = 1.88,
		WheelWidth = 1.28,
		WheelbaseOffsetZ = 7.10,
		TrackOffsetX = 4.18,

		PrimaryColor = Color3.fromRGB(196, 36, 42),
		SecondaryColor = Color3.fromRGB(26, 29, 36),
		AccentColor = Color3.fromRGB(196, 204, 214),
		DefaultFinish = "Metallic",
		HasSemiRig = true,
		HasSixWheels = true,
	},

	-- ==================== TIER 5 ====================
	DumpTruck = {
		Id = "DumpTruck",
		DisplayName = "Quarry Titan Hauler",
		ShortDisplayName = "Titan Hauler",
		Tagline = "Massive mining hauler with angled ribbed dump bed & cab stone-guard canopy",
		Category = "Siege",
		BaseSmashTier = 5,
		UnlockCost = 180000,
		Price = 180000,
		CoinReward = 62,
		SpawnWeight = 0,

		MaxHealth = 550,
		Mass = 6600,
		MaxSpeed = 57,
		ReverseSpeed = 23,
		Acceleration = 26,
		BrakeDecel = 102,
		TurnSpeed = 1.92,
		DriftFactor = 0.88,
		RamMultiplier = 3.55,
		NitroCapacity = 5.0,
		HoverHeight = 3.35,

		Size = Vector3.new(9.6, 3.60, 19.6),
		WheelRadius = 2.55,
		WheelWidth = 1.88,
		WheelbaseOffsetZ = 6.10,
		TrackOffsetX = 4.78,

		PrimaryColor = Color3.fromRGB(234, 178, 32),
		SecondaryColor = Color3.fromRGB(32, 35, 42),
		AccentColor = Color3.fromRGB(224, 108, 28),
		DefaultFinish = "Metallic",
		HasDumpBed = true,
		HasDeepTreadLugs = true,
	},

	Bulldozer = {
		Id = "Bulldozer",
		DisplayName = "Goliath Tracked Dozer",
		ShortDisplayName = "Goliath Dozer",
		Tagline = "Heavy dark-gunmetal tracked siege dozer with ROPS cab, ripper & front blade",
		Category = "Siege",
		BaseSmashTier = 5,
		UnlockCost = 420000,
		Price = 420000,
		CoinReward = 70,
		SpawnWeight = 0,

		MaxHealth = 620,
		Mass = 7200,
		MaxSpeed = 54,
		ReverseSpeed = 22,
		Acceleration = 25,
		BrakeDecel = 108,
		TurnSpeed = 1.95,
		DriftFactor = 0.85,
		RamMultiplier = 4.00,
		NitroCapacity = 5.0,
		HoverHeight = 2.90,

		Size = Vector3.new(8.8, 3.40, 17.8),
		WheelRadius = 2.10,
		WheelWidth = 1.75,
		WheelbaseOffsetZ = 5.60,
		TrackOffsetX = 4.45,

		PrimaryColor = Color3.fromRGB(228, 172, 30),
		SecondaryColor = Color3.fromRGB(32, 35, 42),
		AccentColor = Color3.fromRGB(218, 96, 28),
		DefaultFinish = "Metallic",
		HasTracks = true,
		HasBulldozerBlade = true,
	},

	-- ==================== TIER 6 ====================
	WreckerCrane = {
		Id = "WreckerCrane",
		DisplayName = "Ironclad Siege Wrecker",
		ShortDisplayName = "Siege Wrecker",
		Tagline = "Heavy 6x6 armored recovery & demolition crane rig with front battering ram",
		Category = "ApexSiege",
		BaseSmashTier = 6,
		UnlockCost = 820000,
		Price = 820000,
		CoinReward = 85,
		SpawnWeight = 0,

		MaxHealth = 700,
		Mass = 7900,
		MaxSpeed = 59,
		ReverseSpeed = 24,
		Acceleration = 27,
		BrakeDecel = 108,
		TurnSpeed = 1.94,
		DriftFactor = 0.88,
		RamMultiplier = 4.65,
		NitroCapacity = 5.4,
		HoverHeight = 2.85,

		Size = Vector3.new(8.8, 3.50, 21.2),
		WheelRadius = 2.02,
		WheelWidth = 1.42,
		WheelbaseOffsetZ = 7.20,
		TrackOffsetX = 4.38,

		PrimaryColor = Color3.fromRGB(58, 66, 78),
		SecondaryColor = Color3.fromRGB(26, 29, 36),
		AccentColor = Color3.fromRGB(224, 156, 36),
		DefaultFinish = "MatteArmor",
		HasSixWheels = true,
		HasWreckerBoom = true,
	},

	ApexLeviathan = {
		Id = "ApexLeviathan",
		DisplayName = "Leviathan Twin-Track",
		ShortDisplayName = "Leviathan",
		Tagline = "Flagship futuristic twin-track siege crawler with stealth armor & rear turbines",
		Category = "ApexSiege",
		BaseSmashTier = 6,
		UnlockCost = 1350000,
		Price = 1350000,
		CoinReward = 110,
		SpawnWeight = 0,

		MaxHealth = 820,
		Mass = 8800,
		MaxSpeed = 63,
		ReverseSpeed = 26,
		Acceleration = 30,
		BrakeDecel = 115,
		TurnSpeed = 2.05,
		DriftFactor = 0.92,
		RamMultiplier = 5.40,
		NitroCapacity = 5.8,
		HoverHeight = 2.85,

		Size = Vector3.new(9.6, 3.25, 20.4),
		WheelRadius = 2.08,
		WheelWidth = 1.85,
		WheelbaseOffsetZ = 6.45,
		TrackOffsetX = 4.78,

		PrimaryColor = Color3.fromRGB(32, 36, 46),
		SecondaryColor = Color3.fromRGB(20, 23, 30),
		AccentColor = Color3.fromRGB(54, 174, 196),
		DefaultFinish = "MatteArmor",
		HasTracks = true,
		HasLeviathanArmor = true,
	},

	-- ==================== ROBUX EXOTIC COMBAT VEHICLES ====================
	CyberHover = {
		Id = "CyberHover",
		DisplayName = "Cyber Hover-Interceptor",
		ShortDisplayName = "Cyber Hover",
		Tagline = "Vector-thrust cyber interceptor with 4 plasma hover pods & rapid auto-turret link",
		Category = "RobuxExotic",
		IsRobuxExotic = true,
		RobuxPrice = 399,
		BaseSmashTier = 5,
		UnlockCost = 0,
		Price = 0,
		CoinReward = 85,
		SpawnWeight = 0,

		MaxHealth = 1450,
		Mass = 2150,
		MaxSpeed = 172,
		TopSpeed = 172,
		ReverseSpeed = 46,
		Acceleration = 56,
		BrakeDecel = 128,
		TurnSpeed = 2.82,
		DriftFactor = 1.44,
		RamMultiplier = 3.95,
		NitroCapacity = 6.2,
		HoverHeight = 2.05,

		Size = Vector3.new(7.4, 1.95, 15.2),
		WheelRadius = 1.46,
		WheelWidth = 1.14,
		WheelbaseOffsetZ = 4.85,
		TrackOffsetX = 3.68,

		PrimaryColor = Color3.fromRGB(38, 56, 84),
		SecondaryColor = Color3.fromRGB(20, 26, 36),
		AccentColor = Color3.fromRGB(48, 224, 248),
		DefaultFinish = "Metallic",
		HasCyberHoverPods = true,
		HasBuiltInAutoTurretPerk = true,
	},

	PhantomBuggy = {
		Id = "PhantomBuggy",
		DisplayName = "Phantom Stealth Striker",
		ShortDisplayName = "Phantom Striker",
		Tagline = "Obsidian-carbon stealth striker with violet core vents & twin rear rocket thrusters",
		Category = "RobuxExotic",
		IsRobuxExotic = true,
		RobuxPrice = 499,
		BaseSmashTier = 5,
		UnlockCost = 0,
		Price = 0,
		CoinReward = 92,
		SpawnWeight = 0,

		MaxHealth = 1650,
		Mass = 1980,
		MaxSpeed = 184,
		TopSpeed = 184,
		ReverseSpeed = 48,
		Acceleration = 60,
		BrakeDecel = 132,
		TurnSpeed = 2.86,
		DriftFactor = 1.48,
		RamMultiplier = 4.20,
		NitroCapacity = 6.6,
		HoverHeight = 1.88,

		Size = Vector3.new(7.5, 1.86, 15.6),
		WheelRadius = 1.46,
		WheelWidth = 1.18,
		WheelbaseOffsetZ = 5.00,
		TrackOffsetX = 3.72,

		PrimaryColor = Color3.fromRGB(26, 30, 38),
		SecondaryColor = Color3.fromRGB(18, 21, 28),
		AccentColor = Color3.fromRGB(148, 76, 248),
		DefaultFinish = "Metallic",
		HasSpoiler = true,
		HasHypercarAero = true,
		HasPhantomStealthKit = true,
	},

	GoldenDozer = {
		Id = "GoldenDozer",
		DisplayName = "Sovereign 24K Siege Dozer",
		ShortDisplayName = "24K Gold Dozer",
		Tagline = "Solid 24K metallic-gold siege dozer with electrified plasma V-plow & royal floodlights",
		Category = "RobuxExotic",
		IsRobuxExotic = true,
		RobuxPrice = 799,
		BaseSmashTier = 6,
		UnlockCost = 0,
		Price = 0,
		CoinReward = 115,
		SpawnWeight = 0,

		MaxHealth = 2600,
		Mass = 8400,
		MaxSpeed = 142,
		TopSpeed = 142,
		ReverseSpeed = 38,
		Acceleration = 46,
		BrakeDecel = 124,
		TurnSpeed = 2.22,
		DriftFactor = 0.96,
		RamMultiplier = 5.85,
		NitroCapacity = 6.0,
		HoverHeight = 2.95,

		Size = Vector3.new(9.0, 3.45, 18.2),
		WheelRadius = 2.12,
		WheelWidth = 1.80,
		WheelbaseOffsetZ = 5.70,
		TrackOffsetX = 4.50,

		PrimaryColor = Color3.fromRGB(238, 188, 56),
		SecondaryColor = Color3.fromRGB(26, 29, 36),
		AccentColor = Color3.fromRGB(56, 226, 250),
		DefaultFinish = "Metallic",
		HasTracks = true,
		HasBulldozerBlade = true,
		HasGoldenSiegeKit = true,
	},

	AlienMechAPC = {
		Id = "AlienMechAPC",
		DisplayName = "Xeno-Tech Dreadnought APC",
		ShortDisplayName = "Xeno Mech APC",
		Tagline = "Armored 6x6 xeno-tech dreadnought APC with emerald reactor conduits & heavy auto-turret",
		Category = "RobuxExotic",
		IsRobuxExotic = true,
		RobuxPrice = 999,
		BaseSmashTier = 6,
		UnlockCost = 0,
		Price = 0,
		CoinReward = 130,
		SpawnWeight = 0,

		MaxHealth = 3200,
		Mass = 8900,
		MaxSpeed = 156,
		TopSpeed = 156,
		ReverseSpeed = 42,
		Acceleration = 50,
		BrakeDecel = 128,
		TurnSpeed = 2.34,
		DriftFactor = 1.04,
		RamMultiplier = 6.25,
		NitroCapacity = 6.5,
		HoverHeight = 2.75,

		Size = Vector3.new(8.6, 3.30, 18.8),
		WheelRadius = 1.92,
		WheelWidth = 1.38,
		WheelbaseOffsetZ = 6.35,
		TrackOffsetX = 4.28,

		PrimaryColor = Color3.fromRGB(40, 52, 58),
		SecondaryColor = Color3.fromRGB(22, 28, 34),
		AccentColor = Color3.fromRGB(46, 236, 164),
		DefaultFinish = "Metallic",
		HasSixWheels = true,
		HasArmoredVanBody = true,
		HasAlienMechKit = true,
		HasBuiltInAutoTurretPerk = true,
	},

	-- ==================== WAVE 18 SPECIAL / MILESTONE / VIP EXOTIC VEHICLES ====================
	ValkyrieBuggy = {
		Id = "ValkyrieBuggy",
		DisplayName = "Valkyrie Recon Buggy",
		ShortDisplayName = "Valkyrie Buggy",
		Tagline = "High-mobility AWD armored recon buggy with off-road tread tires & roof twin rapid turret",
		Category = "SpecialCombat",
		IsSpecialVehicle = true,
		IsRobuxExotic = false,
		BaseSmashTier = 5,
		UnlockCost = 95000,
		Price = 95000,
		CoreCost = 75,
		MilestoneLevel = 20,
		StoryArcUnlock = "RogueMechSignal",
		CoinReward = 78,
		SpawnWeight = 0,

		MaxHealth = 640,
		Mass = 2650,
		MaxSpeed = 102,
		TopSpeed = 102,
		ReverseSpeed = 36,
		Acceleration = 47,
		BrakeDecel = 116,
		TurnSpeed = 2.78,
		DriftFactor = 1.38,
		RamMultiplier = 4.10,
		NitroCapacity = 5.6,
		HoverHeight = 2.38,

		Size = Vector3.new(7.4, 2.35, 14.8),
		WheelRadius = 1.66,
		WheelWidth = 1.22,
		WheelbaseOffsetZ = 4.85,
		TrackOffsetX = 3.74,

		PrimaryColor = Color3.fromRGB(68, 86, 64),
		SecondaryColor = Color3.fromRGB(26, 31, 38),
		AccentColor = Color3.fromRGB(64, 224, 255),
		DefaultFinish = "MatteArmor",
		HasValkyrieBuggyKit = true,
		HasBuiltInAutoTurretPerk = true,
	},

	InterceptorAPC = {
		Id = "InterceptorAPC",
		DisplayName = "Vanguard 6x6 Tactical APC",
		ShortDisplayName = "Vanguard APC",
		Tagline = "Sloped-armor 6x6 tactical APC with reactive ERA skirts & heavy twin flak turret",
		Category = "SpecialCombat",
		IsSpecialVehicle = true,
		IsRobuxExotic = false,
		BaseSmashTier = 5,
		UnlockCost = 185000,
		Price = 185000,
		CoreCost = 140,
		CoinReward = 88,
		SpawnWeight = 0,

		MaxHealth = 820,
		Mass = 6400,
		MaxSpeed = 92,
		TopSpeed = 92,
		ReverseSpeed = 32,
		Acceleration = 41,
		BrakeDecel = 114,
		TurnSpeed = 2.36,
		DriftFactor = 1.06,
		RamMultiplier = 4.55,
		NitroCapacity = 5.8,
		HoverHeight = 2.68,

		Size = Vector3.new(8.5, 3.20, 18.4),
		WheelRadius = 1.88,
		WheelWidth = 1.34,
		WheelbaseOffsetZ = 6.20,
		TrackOffsetX = 4.22,

		PrimaryColor = Color3.fromRGB(54, 68, 84),
		SecondaryColor = Color3.fromRGB(24, 29, 38),
		AccentColor = Color3.fromRGB(92, 218, 255),
		DefaultFinish = "MatteArmor",
		HasSixWheels = true,
		HasArmoredVanBody = true,
		HasInterceptorAPCKit = true,
		HasBuiltInAutoTurretPerk = true,
	},

	CryoHalftrack = {
		Id = "CryoHalftrack",
		DisplayName = "Frostbite Armored Halftrack",
		ShortDisplayName = "Cryo Halftrack",
		Tagline = "Armored cab halftrack with rear articulated crawler bogies & glowing cryo-beam turret",
		Category = "SpecialCombat",
		IsSpecialVehicle = true,
		IsRobuxExotic = false,
		BaseSmashTier = 5,
		UnlockCost = 320000,
		Price = 320000,
		CoreCost = 240,
		CoinReward = 96,
		SpawnWeight = 0,

		MaxHealth = 920,
		Mass = 7100,
		MaxSpeed = 88,
		TopSpeed = 88,
		ReverseSpeed = 30,
		Acceleration = 39,
		BrakeDecel = 118,
		TurnSpeed = 2.32,
		DriftFactor = 1.02,
		RamMultiplier = 4.85,
		NitroCapacity = 5.9,
		HoverHeight = 2.62,

		Size = Vector3.new(8.2, 2.95, 18.6),
		WheelRadius = 1.78,
		WheelWidth = 1.30,
		WheelbaseOffsetZ = 6.10,
		TrackOffsetX = 4.10,

		PrimaryColor = Color3.fromRGB(66, 118, 156),
		SecondaryColor = Color3.fromRGB(24, 32, 44),
		AccentColor = Color3.fromRGB(115, 238, 255),
		DefaultFinish = "Metallic",
		HasTruckBed = true,
		HasCryoHalftrackKit = true,
		HasBuiltInAutoTurretPerk = true,
	},

	RailgunTank = {
		Id = "RailgunTank",
		DisplayName = "Aegis Twin-Rail Battle Tank",
		ShortDisplayName = "Railgun Tank",
		Tagline = "Composite-armored tracked battle tank with rotating twin electromagnetic railgun turret",
		Category = "SpecialCombat",
		IsSpecialVehicle = true,
		IsRobuxExotic = false,
		BaseSmashTier = 6,
		UnlockCost = 620000,
		Price = 620000,
		CoreCost = 420,
		MilestoneLevel = 40,
		CoinReward = 118,
		SpawnWeight = 0,

		MaxHealth = 1120,
		Mass = 9800,
		MaxSpeed = 84,
		TopSpeed = 84,
		ReverseSpeed = 30,
		Acceleration = 38,
		BrakeDecel = 122,
		TurnSpeed = 2.24,
		DriftFactor = 0.90,
		RamMultiplier = 5.45,
		NitroCapacity = 6.0,
		HoverHeight = 2.88,

		Size = Vector3.new(9.4, 3.25, 19.6),
		WheelRadius = 2.10,
		WheelWidth = 1.85,
		WheelbaseOffsetZ = 6.15,
		TrackOffsetX = 4.65,

		PrimaryColor = Color3.fromRGB(46, 56, 72),
		SecondaryColor = Color3.fromRGB(22, 27, 36),
		AccentColor = Color3.fromRGB(72, 212, 255),
		DefaultFinish = "MatteArmor",
		HasTracks = true,
		HasRailgunTankKit = true,
		HasBuiltInAutoTurretPerk = true,
	},

	NebulaHypercar = {
		Id = "NebulaHypercar",
		DisplayName = "Nebula Plasma Hypercar",
		ShortDisplayName = "Nebula Hypercar",
		Tagline = "Ultra-sleek carbon-and-cyan hypercar with active swan-neck aero wing & dual plasma repeaters",
		Category = "RobuxExotic",
		IsSpecialVehicle = true,
		IsRobuxExotic = true,
		RobuxPrice = 349,
		GamePassKey = "NebulaHypercar",
		BaseSmashTier = 6,
		UnlockCost = 850000,
		Price = 850000,
		CoreCost = 550,
		CoinReward = 125,
		SpawnWeight = 0,

		MaxHealth = 780,
		Mass = 2350,
		MaxSpeed = 118,
		TopSpeed = 118,
		ReverseSpeed = 42,
		Acceleration = 56,
		BrakeDecel = 132,
		TurnSpeed = 2.98,
		DriftFactor = 1.46,
		RamMultiplier = 5.15,
		NitroCapacity = 6.6,
		HoverHeight = 1.86,

		Size = Vector3.new(7.6, 1.84, 15.6),
		WheelRadius = 1.46,
		WheelWidth = 1.18,
		WheelbaseOffsetZ = 5.05,
		TrackOffsetX = 3.74,

		PrimaryColor = Color3.fromRGB(16, 22, 36),
		SecondaryColor = Color3.fromRGB(10, 14, 24),
		AccentColor = Color3.fromRGB(48, 238, 255),
		DefaultFinish = "Metallic",
		HasSpoiler = true,
		HasHypercarAero = true,
		HasNebulaHypercarKit = true,
		HasBuiltInAutoTurretPerk = true,
	},

	OverlordCrawler = {
		Id = "OverlordCrawler",
		DisplayName = "Overlord Siege Crawler",
		ShortDisplayName = "Overlord Crawler",
		Tagline = "Massive quad-track mobile siege fortress with dorsal orbital beam cannon & deflector trim",
		Category = "RobuxExotic",
		IsSpecialVehicle = true,
		IsRobuxExotic = true,
		RobuxPrice = 599,
		GamePassKey = "OverlordCrawler",
		MilestoneLevel = 100,
		BaseSmashTier = 6,
		UnlockCost = 1450000,
		Price = 1450000,
		CoreCost = 900,
		CoinReward = 150,
		SpawnWeight = 0,

		MaxHealth = 1500,
		Mass = 10000,
		MaxSpeed = 86,
		TopSpeed = 86,
		ReverseSpeed = 32,
		Acceleration = 42,
		BrakeDecel = 128,
		TurnSpeed = 2.28,
		DriftFactor = 0.94,
		RamMultiplier = 6.80,
		NitroCapacity = 6.8,
		HoverHeight = 3.05,

		Size = Vector3.new(10.6, 3.60, 22.4),
		WheelRadius = 2.22,
		WheelWidth = 1.98,
		WheelbaseOffsetZ = 7.05,
		TrackOffsetX = 5.15,

		PrimaryColor = Color3.fromRGB(26, 22, 38),
		SecondaryColor = Color3.fromRGB(16, 14, 24),
		AccentColor = Color3.fromRGB(255, 198, 56),
		DefaultFinish = "MatteArmor",
		HasTracks = true,
		HasLeviathanArmor = true,
		HasOverlordCrawlerKit = true,
		HasBuiltInAutoTurretPerk = true,
	},
} :: { [string]: VehicleArchetypeConfig }

-- Comprehensive alias table for all 14 vehicles + legacy names
local ALIAS_MAP: { [string]: string } = {
	compact = "Compact",
	hatchback = "Compact",
	starter = "Compact",
	ironhaventurbohatch = "Compact",
	leoturbohatch = "Compact",
	turbopocket = "Compact",

	sedan = "Sedan",
	taxi = "Sedan",
	streetbruiserv6 = "Sedan",
	cruiserv8 = "Sedan",
	cruiserv8sedan = "Sedan",

	muscle = "Muscle",
	tempestv8muscle = "Muscle",
	thunderv8muscle = "Muscle",
	hellfiregt = "Muscle",

	rally = "Rally",
	frostbiteawdrally = "Rally",
	rallycar = "Rally",
	awdrally = "Rally",

	suv = "SUV",
	sentinel4x4armored = "SUV",
	titan4x4 = "SUV",
	titan4x4offroad = "SUV",
	armoredsuv = "SUV",

	pickup = "Pickup",
	tundrarammer6x6 = "Pickup",
	ranchrammer = "Pickup",
	ranchrammer4x4 = "Pickup",
	pickup6x6 = "Pickup",

	sports = "Sports",
	supercar = "Sports",
	hypercar = "Sports",
	vortexgthypercar = "Sports",
	apexgt = "Sports",
	apexgtsupercar = "Sports",

	van = "Van",
	armoredvan = "Van",
	swatvan = "Van",
	vaultbreakerheavyrig = "Van",
	boxtruck = "Van",

	monstertruck = "MonsterTruck",
	monster = "MonsterTruck",
	glacierxlmonster = "MonsterTruck",
	crusherxl = "MonsterTruck",
	crusherxlmonster = "MonsterTruck",

	semitruck = "SemiTruck",
	semi = "SemiTruck",
	truck = "SemiTruck",
	colossalwedgesemi = "SemiTruck",
	wedgesemi = "SemiTruck",

	dumptruck = "DumpTruck",
	hauler = "DumpTruck",
	quarrytitanhauler = "DumpTruck",
	miningtruck = "DumpTruck",

	bulldozer = "Bulldozer",
	dozer = "Bulldozer",
	goliathtrackeddozer = "Bulldozer",

	wreckercrane = "WreckerCrane",
	wrecker = "WreckerCrane",
	crane = "WreckerCrane",
	ironcladsiegewrecker = "WreckerCrane",

	apexleviathan = "ApexLeviathan",
	leviathan = "ApexLeviathan",
	leviathantwintrack = "ApexLeviathan",
	tank = "ApexLeviathan",
	armoredtank = "ApexLeviathan",

	cyberhover = "CyberHover",
	cyberhoverinterceptor = "CyberHover",
	hoverinterceptor = "CyberHover",
	hovercar = "CyberHover",

	phantombuggy = "PhantomBuggy",
	phantomstealthstriker = "PhantomBuggy",
	phantomstriker = "PhantomBuggy",
	stealthstriker = "PhantomBuggy",

	goldendozer = "GoldenDozer",
	goldenbulldozer = "GoldenDozer",
	sovereign24ksiegedozer = "GoldenDozer",
	["24kgolddozer"] = "GoldenDozer",
	golddozer = "GoldenDozer",

	alienmechapc = "AlienMechAPC",
	xenotechdreadnoughtapc = "AlienMechAPC",
	xenomechapc = "AlienMechAPC",
	xenoapc = "AlienMechAPC",
	alienapc = "AlienMechAPC",
	mechapc = "AlienMechAPC",

	valkyriebuggy = "ValkyrieBuggy",
	valkyriereconbuggy = "ValkyrieBuggy",
	armoredreconbuggy = "ValkyrieBuggy",

	interceptorapc = "InterceptorAPC",
	vanguard6x6tacticalapc = "InterceptorAPC",
	vanguardapc = "InterceptorAPC",

	cryohalftrack = "CryoHalftrack",
	frostbitearmoredhalftrack = "CryoHalftrack",
	frostbitehalftrack = "CryoHalftrack",

	railguntank = "RailgunTank",
	aegistwinrailbattletank = "RailgunTank",
	battletank = "RailgunTank",

	nebulahypercar = "NebulaHypercar",
	nebulaplasmahypercar = "NebulaHypercar",

	overlordcrawler = "OverlordCrawler",
	overlordsiegecrawler = "OverlordCrawler",
}

VehicleCatalog.Archetypes.ArmoredTank = VehicleCatalog.Archetypes.ApexLeviathan
VehicleCatalog.Archetypes.Tank = VehicleCatalog.Archetypes.ApexLeviathan
VehicleCatalog.Vehicles = VehicleCatalog.Archetypes

function VehicleCatalog.ResolveArchetypeId(vehicleType: string?): string
	if not vehicleType or vehicleType == "" then
		return "Compact"
	end
	local direct = VehicleCatalog.Archetypes[vehicleType]
	if direct then
		return direct.Id
	end
	local lowered = string.lower(vehicleType)
	if ALIAS_MAP[lowered] then
		return ALIAS_MAP[lowered]
	end
	local stripped = string.lower((string.gsub(vehicleType, "[^%w]", "")))
	if ALIAS_MAP[stripped] then
		return ALIAS_MAP[stripped]
	end
	if GameConfig and type(GameConfig.ResolveVehicleId) == "function" then
		local ok, gcId = pcall(GameConfig.ResolveVehicleId, vehicleType)
		if ok and type(gcId) == "string" and VehicleCatalog.Archetypes[gcId] then
			return VehicleCatalog.Archetypes[gcId].Id
		end
	end
	return "Compact"
end

function VehicleCatalog.GetConfig(vehicleType: string?): VehicleArchetypeConfig
	local resolved = VehicleCatalog.ResolveArchetypeId(vehicleType)
	return VehicleCatalog.Archetypes[resolved] or VehicleCatalog.Archetypes.Compact
end

-- Exact vertical distance from Chassis center down to the bottom of the tires/tracks (+0.05 clearance)
function VehicleCatalog.GetRideClearance(vehicleType: string?, bulkScale: number?): number
	local cfg = VehicleCatalog.GetConfig(vehicleType)
	local scale = math.clamp(tonumber(bulkScale) or 1.0, 0.75, 2.0)
	local h = cfg.Size.Y * scale
	local wheelR = cfg.WheelRadius * scale
	local wheelY = -(cfg.HoverHeight * scale) + wheelR - h * 0.15
	local tireBottomY = wheelY - wheelR
	return math.max(-tireBottomY + 0.05, h * 0.5 + 0.12)
end

-- Resolves PaintIndex (1..16) from GameConfig.PaintPalette first (if available), else Palette.VehiclePaints
function VehicleCatalog.GetPaintColor(paintIndex: number?, fallback: Color3?): Color3
	local n = tonumber(paintIndex)
	if n then
		local idx = math.floor(n)
		if GameConfig and type(GameConfig.PaintPalette) == "table" then
			local entry = GameConfig.PaintPalette[idx]
			if typeof(entry) == "Color3" then
				return entry
			elseif type(entry) == "table" and typeof(entry.Color) == "Color3" then
				return entry.Color
			end
		end
		local fromPalette = Palette.getVehiclePaint(idx)
		if fromPalette then
			return fromPalette
		end
	end
	return fallback or Palette.VehiclePaints[1]
end

local function normalizeFinishName(rawFinish: any, defaultFinish: string?): string
	if type(rawFinish) == "number" then
		local idx = math.floor(rawFinish)
		if GameConfig and type(GameConfig.Finishes) == "table" and GameConfig.Finishes[idx] then
			local fId = GameConfig.Finishes[idx].Id
			if type(fId) == "string" and fId ~= "" then
				rawFinish = fId
			end
		else
			if idx == 1 then
				return "Metallic"
			elseif idx == 2 then
				return "Gloss"
			elseif idx == 3 then
				return "MatteArmor"
			elseif idx == 4 then
				return "NeonTrim"
			end
		end
	end
	if rawFinish == nil or rawFinish == "" then
		rawFinish = defaultFinish or "Metallic"
	end
	local lowered = string.lower(tostring(rawFinish))
	if lowered == "metallic" or lowered == "metal" then
		return "Metallic"
	elseif lowered == "mattearmor" or lowered == "matte_armor" or lowered == "matte" or lowered == "satin" then
		return "MatteArmor"
	elseif lowered == "neontrim" or lowered == "neon" or lowered == "neon_trim" then
		return "NeonTrim"
	elseif lowered == "gloss" or lowered == "showroom" then
		return "Gloss"
	end
	return "Metallic"
end

-- Normalizes upgrade levels across 1..5, 1..10, and 1..30 scales into 4 clean, subtle visual stages (0..4):
--   * nil or <= 0 -> 0 (stock clean silhouette, zero extra parts)
--   * 1-based levels: Lv.1 -> 0; Lv.2..6 -> 1; Lv.7..14 -> 2; Lv.15..22 -> 3; Lv.23..30 -> 4
--   * 0-based delta steps (isZeroBased == true): 0 -> 0; 1..4 -> 1..4; 5+ -> scaled 3..4
local function normalizeUpgradeVisualTier(rawLevel: any, isZeroBased: boolean?): number
	if rawLevel == nil then
		return 0
	end
	local n = math.floor(tonumber(rawLevel) or 0)
	if n <= 0 then
		return 0
	end
	if isZeroBased then
		if n <= 4 then
			return n
		end
		return math.clamp(math.ceil(n * 4 / 29), 1, 4)
	end
	local step = n - 1
	if step <= 0 then
		return 0
	elseif step <= 3 then
		return 1
	elseif step <= 7 then
		return 2
	elseif step <= 16 then
		return 3
	else
		return 4
	end
end

function VehicleCatalog.GetRandomTrafficArchetype(rng: Random?): string
	local r = rng or Random.new()
	local totalWeight = 0
	for _, id in ipairs(VehicleCatalog.OrderedIds) do
		local cfg = VehicleCatalog.Archetypes[id]
		if cfg.SpawnWeight > 0 then
			totalWeight += cfg.SpawnWeight
		end
	end
	if totalWeight <= 0 then
		return "Sedan"
	end
	local pick = r:NextInteger(1, totalWeight)
	for _, id in ipairs(VehicleCatalog.OrderedIds) do
		local cfg = VehicleCatalog.Archetypes[id]
		if cfg.SpawnWeight > 0 then
			if pick <= cfg.SpawnWeight then
				return id
			end
			pick -= cfg.SpawnWeight
		end
	end
	return "Sedan"
end

function VehicleCatalog.GetRandomTrafficColor(rng: Random?): Color3
	local r = rng or Random.new()
	local palette = VehicleCatalog.TrafficPalette
	return palette[r:NextInteger(1, #palette)]
end

-- Internal helper: create a base Part with zero velocity & smooth surfaces
local function makePart(
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	parent: Instance,
	canCollide: boolean?,
	massless: boolean?,
	transparency: number?,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = if canCollide ~= nil then canCollide else false
	p.Massless = if massless ~= nil then massless else true
	p.Transparency = transparency or 0
	if shape then
		p.Shape = shape
	end
	p.Parent = parent
	return p
end

local function makeWedge(
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	parent: Instance,
	transparency: number?
): WedgePart
	local w = Instance.new("WedgePart")
	w.Name = name
	w.Size = size
	w.Color = color
	w.Material = material
	w.TopSurface = Enum.SurfaceType.Smooth
	w.BottomSurface = Enum.SurfaceType.Smooth
	w.CanCollide = false
	w.Massless = true
	w.Transparency = transparency or 0
	w.Parent = parent
	return w
end

local function weldParts(part0: BasePart, part1: BasePart, c0: CFrame?, c1: CFrame?): Weld
	local w = Instance.new("Weld")
	w.Name = part1.Name .. "_Weld"
	w.Part0 = part0
	w.Part1 = part1
	w.C0 = c0 or part0.CFrame:ToObjectSpace(part1.CFrame)
	w.C1 = c1 or CFrame.identity
	w.Parent = part1
	return w
end

local function placeAndWeld(chassis: BasePart, part: BasePart, offsetCFrame: CFrame): Weld
	part.CFrame = chassis.CFrame * offsetCFrame
	part:SetAttribute("BaseC0", offsetCFrame)
	return weldParts(chassis, part, offsetCFrame, CFrame.identity)
end

--------------------------------------------------------------------------------
-- Front Ramming Plow / Dozer Blade / Spiked Wedge Builder (MaterialPalette-styled)
--------------------------------------------------------------------------------
function VehicleCatalog.AttachRamPlow(
	model: Model,
	plowLevel: number,
	accentColor: Color3?,
	isSpikedGadget: boolean?
)
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	if not chassis then
		return
	end

	local existing = model:FindFirstChild("RamPlow")
	if existing then
		existing:Destroy()
	end

	if plowLevel <= 0 and not isSpikedGadget then
		model:SetAttribute("PlowVisualTier", 0)
		return
	end

	local effTier = math.max(plowLevel, if isSpikedGadget then 2 else 1)
	model:SetAttribute("PlowVisualTier", effTier)

	local plowModel = Instance.new("Model")
	plowModel.Name = "RamPlow"
	plowModel.Parent = model

	local vType = VehicleCatalog.ResolveArchetypeId(tostring(model:GetAttribute("VehicleType") or model.Name))
	local isDozer = (vType == "Bulldozer")
	local isVeeWedge = (vType == "SemiTruck" or vType == "ApexLeviathan" or vType == "WreckerCrane")
	local hasSculptedMesh = (model:GetAttribute("HasWODSculptedMesh") == true)
		or (model:FindFirstChild("WODSculptedBodyMesh") ~= nil)
	local size = chassis.Size
	local effW = if hasSculptedMesh then (tonumber(model:GetAttribute("WODMeshWidth")) or size.X) else size.X
	local effLen = if hasSculptedMesh then (tonumber(model:GetAttribute("WODMeshLength")) or size.Z) else size.Z
	local w = effW * (if isDozer then (1.14 + math.min(effTier, 4) * 0.03) else (1.03 + math.min(effTier, 4) * 0.03))
	local h = if isDozer then math.clamp(size.Y * 0.98, 2.7, 4.2) else math.clamp(size.Y * 0.72, 1.55, 2.95)
	local frontZ = if hasSculptedMesh
		then -(effLen * 0.5) - (if isDozer then 0.68 else 0.54)
		else -(size.Z * 0.5) - (if isDozer then 1.25 else 0.76)

	local bladeColor = Palette.realisticPaint(accentColor or Color3.fromRGB(72, 78, 90))

	if isVeeWedge and not isDozer then
		-- Angled twin-wing steel V-plow cowcatcher for SemiTruck, WreckerCrane & Leviathan
		for _, sx in ipairs({ -1, 1 }) do
			local wing = makeWedge("PlowBlade", Vector3.new(w * 0.52, h * 0.74, 1.15), Palette.Colors.WetMetal, Enum.Material.DiamondPlate, plowModel)
			Palette.applyDiamondPlate(wing)
			placeAndWeld(
				chassis,
				wing,
				CFrame.new(sx * (w * 0.23), -size.Y * 0.14, frontZ + 0.16)
					* CFrame.Angles(0, math.rad(-sx * 20), 0)
			)
			local trimBar = makePart("PlowWingTrim", Vector3.new(w * 0.50, 0.20, 0.24), bladeColor, Enum.Material.Metal, plowModel, false, true)
			Palette.applyVehicleFinish(trimBar, bladeColor, "Metallic")
			placeAndWeld(
				chassis,
				trimBar,
				CFrame.new(sx * (w * 0.23), -size.Y * 0.14 + h * 0.36, frontZ + 0.20)
					* CFrame.Angles(0, math.rad(-sx * 20), 0)
			)
		end
		local prowSpine = makeWedge("PlowCenterSpine", Vector3.new(0.46, h * 0.80, 1.45), Palette.Styles.Chrome.Color, Enum.Material.Metal, plowModel)
		Palette.applyChrome(prowSpine)
		placeAndWeld(chassis, prowSpine, CFrame.new(0, -size.Y * 0.12, frontZ - 0.18))
	else
		-- Curved heavy moldboard blade (lower angled scoop + upper curved deflector)
		local mainBlade = makePart("PlowBlade", Vector3.new(w, h * 0.62, 0.64), Palette.Colors.WetMetal, Enum.Material.DiamondPlate, plowModel, false, true)
		Palette.applyDiamondPlate(mainBlade)
		placeAndWeld(chassis, mainBlade, CFrame.new(0, -size.Y * 0.15, frontZ) * CFrame.Angles(math.rad(12), 0, 0))

		local upperCurl = makeWedge("PlowUpperDeflector", Vector3.new(w * 0.98, h * 0.22, 0.52), bladeColor, Enum.Material.Metal, plowModel)
		Palette.applyVehicleFinish(upperCurl, bladeColor, if isDozer then "Metallic" else "MatteArmor")
		placeAndWeld(chassis, upperCurl, CFrame.new(0, -size.Y * 0.15 + h * 0.38, frontZ + 0.10) * CFrame.Angles(math.rad(-18), math.rad(180), 0))

		local lowerScoop = makePart("PlowScoop", Vector3.new(w * 1.01, h * 0.34, 0.72), bladeColor, Enum.Material.Metal, plowModel, false, true)
		Palette.applyDarkSteel(lowerScoop)
		placeAndWeld(chassis, lowerScoop, CFrame.new(0, -size.Y * 0.43, frontZ - 0.38) * CFrame.Angles(math.rad(-28), 0, 0))
	end

	-- Side cheek spill-plates + push struts (+ hydraulic lift cylinders on Bulldozer)
	for _, sx in ipairs({ -1, 1 }) do
		local cheek = makePart("PlowCheek", Vector3.new(0.36, h * 0.68, 1.55), bladeColor, Enum.Material.Metal, plowModel, false, true)
		Palette.applyDarkSteel(cheek)
		placeAndWeld(
			chassis,
			cheek,
			CFrame.new(sx * (w * 0.5 - 0.14), -size.Y * 0.16, frontZ + 0.10) * CFrame.Angles(0, math.rad(-sx * 15), 0)
		)

		local strut = makePart("PlowStrut", Vector3.new(0.46, 0.46, 2.1), Palette.Colors.DarkSteel, Enum.Material.Metal, plowModel, false, true)
		Palette.applyDarkSteel(strut)
		placeAndWeld(chassis, strut, CFrame.new(sx * (size.X * 0.34), -size.Y * 0.24, frontZ + 0.88))

		if isDozer then
			local cylBarrel = makePart("PlowHydraulicBarrel", Vector3.new(2.1, 0.42, 0.42), Palette.Colors.DarkSteel, Enum.Material.Metal, plowModel, false, true, 0, Enum.PartType.Cylinder)
			Palette.applyDarkSteel(cylBarrel)
			placeAndWeld(
				chassis,
				cylBarrel,
				CFrame.new(sx * (size.X * 0.26), size.Y * 0.24, frontZ + 1.42)
					* CFrame.Angles(math.rad(28), 0, 0)
					* CFrame.Angles(0, math.rad(90), 0)
			)
			local cylRod = makePart("PlowHydraulicRod", Vector3.new(1.45, 0.24, 0.24), Palette.Styles.Chrome.Color, Enum.Material.Metal, plowModel, false, true, 0, Enum.PartType.Cylinder)
			Palette.applyChrome(cylRod)
			placeAndWeld(
				chassis,
				cylRod,
				CFrame.new(sx * (size.X * 0.26), size.Y * 0.02, frontZ + 0.60)
					* CFrame.Angles(math.rad(28), 0, 0)
					* CFrame.Angles(0, math.rad(90), 0)
			)
		end
	end

	-- Hardened cutting-edge teeth (+ extra upper breaching spikes when SpikedDozerBlade gadget is equipped!)
	local numTeeth = math.clamp(3 + effTier, 4, 8)
	for i = 1, numTeeth do
		local frac = (i - 0.5) / numTeeth - 0.5
		local toothLen = if isSpikedGadget then 1.15 else 0.78
		local tooth = makeWedge("PlowTooth", Vector3.new((w / numTeeth) * 0.48, 0.34, toothLen), Palette.Styles.Chrome.Color, Enum.Material.Metal, plowModel)
		Palette.applyChrome(tooth)
		placeAndWeld(
			chassis,
			tooth,
			CFrame.new(frac * (w * 0.88), -size.Y * 0.50, frontZ - 0.64) * CFrame.Angles(math.rad(-12), 0, 0)
		)
		if isSpikedGadget and (i % 2 == 1) then
			local spike = makeWedge("SpikedGadgetTooth", Vector3.new(0.28, 0.30, 0.95), Palette.Styles.Chrome.Color, Enum.Material.Metal, plowModel)
			Palette.applyChrome(spike)
			placeAndWeld(
				chassis,
				spike,
				CFrame.new(frac * (w * 0.84), -size.Y * 0.12, frontZ - 0.56)
			)
		end
	end
end

--------------------------------------------------------------------------------
-- 5-Track 3D Visual Upgrades (Levels 1..10 -> 4 Subtle Realistic Stages,
-- Rear-Mounted Dark Carbon-Steel Nitro, SpikedDozerBlade Gadget Support,
-- ZERO Front Blue Cylinders, ZERO Double-Blower Clipping)
--------------------------------------------------------------------------------
function VehicleCatalog.AttachVisualUpgrades(
	model: Model,
	upgrades: {
		Engine: number?,
		Armor: number?,
		Nitro: number?,
		Plow: number?,
		Magnet: number?,
		EngineLevel: number?,
		ArmorLevel: number?,
		NitroLevel: number?,
		PlowLevel: number?,
		MagnetLevel: number?,
		SpikedDozerBlade: boolean?,
		PassiveGadget: string?,
		IsZeroBased: boolean?,
		AccentColor: Color3?,
	}?
)
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	if not chassis then
		return
	end

	local upg = upgrades or {}
	local isZeroBased = upg.IsZeroBased == true
	local vehicleType = VehicleCatalog.ResolveArchetypeId(tostring(model:GetAttribute("VehicleType") or model.Name))
	local cfg = VehicleCatalog.GetConfig(vehicleType)

	local rawEngine = if upg.Engine ~= nil then upg.Engine elseif upg.EngineLevel ~= nil then upg.EngineLevel else model:GetAttribute("EngineLevel")
	local rawArmor = if upg.Armor ~= nil then upg.Armor elseif upg.ArmorLevel ~= nil then upg.ArmorLevel else model:GetAttribute("ArmorLevel")
	local rawNitro = if upg.Nitro ~= nil then upg.Nitro elseif upg.NitroLevel ~= nil then upg.NitroLevel else model:GetAttribute("NitroLevel")
	local rawPlow = if upg.Plow ~= nil then upg.Plow elseif upg.PlowLevel ~= nil then upg.PlowLevel else model:GetAttribute("PlowLevel")
	local rawMagnet = if upg.Magnet ~= nil then upg.Magnet elseif upg.MagnetLevel ~= nil then upg.MagnetLevel else model:GetAttribute("MagnetLevel")

	local engineTier = normalizeUpgradeVisualTier(rawEngine, isZeroBased)
	local armorTier = normalizeUpgradeVisualTier(rawArmor, isZeroBased)
	local nitroTier = normalizeUpgradeVisualTier(rawNitro, isZeroBased)
	local plowTier = normalizeUpgradeVisualTier(rawPlow, isZeroBased)
	local magnetTier = normalizeUpgradeVisualTier(rawMagnet, isZeroBased)

	local gadgetStr = tostring(upg.PassiveGadget or model:GetAttribute("PassiveGadget") or model:GetAttribute("EquippedGadget") or "")
	local hasSpikedGadget = (upg.SpikedDozerBlade == true)
		or (model:GetAttribute("SpikedDozerBlade") == true)
		or (string.find(string.lower(gadgetStr), "spikeddozerblade", 1, true) ~= nil)

	local hasSculptedMesh = (model:GetAttribute("HasWODSculptedMesh") == true)
		or (model:FindFirstChild("WODSculptedBodyMesh") ~= nil)

	-- Native front wedge/blade vehicles keep their procedural plow geometry when WODSculptedBodyMesh is absent;
	-- when 3D MeshParts are active (which already have sculpted front blades/bumpers), only attach RamPlow on Lv.2+ or SpikedDozerBlade
	if not hasSculptedMesh then
		if cfg.HasBulldozerBlade and plowTier < 2 then
			plowTier = 2
		elseif (cfg.HasSemiRig or cfg.HasWreckerBoom or cfg.HasLeviathanArmor) and plowTier < 1 then
			plowTier = 1
		end
	end

	local accentColor = upg.AccentColor or cfg.AccentColor
	local visSig = string.format(
		"%s|%d|%d|%d|%d|%d|%s|%d,%d,%d",
		vehicleType,
		engineTier,
		armorTier,
		nitroTier,
		plowTier,
		magnetTier,
		tostring(hasSpikedGadget),
		math.floor(accentColor.R * 255 + 0.5),
		math.floor(accentColor.G * 255 + 0.5),
		math.floor(accentColor.B * 255 + 0.5)
	)
	if model:GetAttribute("_WODVisUpgradeSig") == visSig then
		local hasExpectedContainer = (model:FindFirstChild("VisualUpgradesContainer") ~= nil)
		local hasExpectedPlow = (plowTier <= 0 and not hasSpikedGadget)
			or (model:FindFirstChild("RamPlow") ~= nil)
		if hasExpectedContainer and hasExpectedPlow then
			return
		end
	end
	model:SetAttribute("_WODVisUpgradeSig", visSig)

	local oldContainer = model:FindFirstChild("VisualUpgradesContainer")
	if oldContainer then
		oldContainer:Destroy()
	end

	-- Toggle Muscle's native hood cowl via O(1) direct lookups (zero GetDescendants() lag!)
	local hideNativeCowl = (vehicleType == "Muscle" and engineTier >= 1)
	for _, blowerName in ipairs({ "BlowerScoop", "BlowerBase" }) do
		local bp = model:FindFirstChild(blowerName)
		if bp and bp:IsA("BasePart") and bp:GetAttribute("NativeMuscleBlower") == true then
			bp.Transparency = if hideNativeCowl then 1 else 0
		end
	end

	local container = Instance.new("Model")
	container.Name = "VisualUpgradesContainer"
	container.Parent = model

	local scale = tonumber(model:GetAttribute("BulkScale")) or 1.0
	local s = scale
	local size = chassis.Size
	local w = if hasSculptedMesh then (tonumber(model:GetAttribute("WODMeshWidth")) or size.X) else size.X
	local h = size.Y
	local len = if hasSculptedMesh then (tonumber(model:GetAttribute("WODMeshLength")) or size.Z) else size.Z
	local halfH = h * 0.5
	local halfL = len * 0.5

	local hoodTopY = tonumber(model:GetAttribute("HoodTopY")) or (halfH + h * 0.30)
	local roofTopY = tonumber(model:GetAttribute("RoofTopY")) or (halfH + h * 0.62)
	local bodyBottomY = tonumber(model:GetAttribute("BodyBottomY")) or (-halfH + 0.1 * s)
	local cabFrontZ = tonumber(model:GetAttribute("CabinFrontZ")) or (-len * 0.15)
	local cabRearZ = tonumber(model:GetAttribute("CabinRearZ")) or (len * 0.11)
	local rearGlassEndZ = tonumber(model:GetAttribute("RearGlassEndZ")) or (cabRearZ + 1.2 * s)
	local bedFloorY = tonumber(model:GetAttribute("BedFloorY")) or (halfH + 0.18 * s)
	local bedFrontZ = tonumber(model:GetAttribute("BedFrontZ")) or (rearGlassEndZ + 0.2 * s)

	-- 1. ENGINE TRACK (Subtle satin hood extractors or rear-cab industrial air-cleaners -- NO garish front cylinders)
	if engineTier >= 1 then
		local boostScale = 0.88 + engineTier * 0.06
		local hoodCenterZ = (-halfL * 0.82 + cabFrontZ) * 0.5
		local isHeavyIndustrial = cfg.HasBulldozerBlade
			or cfg.HasDumpBed
			or cfg.HasSemiRig
			or cfg.HasWreckerBoom
			or cfg.HasLeviathanArmor
			or cfg.HasArmoredVanBody

		if isHeavyIndustrial then
			-- Heavy rigs: compact dark-steel twin air-intake canisters tucked BEHIND the cab (never on front hood!)
			local rearIntakeZ = math.clamp(cabRearZ + 0.65 * s, 0.4 * s, halfL * 0.72)
			for _, sx in ipairs({ -1, 1 }) do
				local canister = makePart(
					"RearAirFilterCanister_" .. tostring(sx),
					Vector3.new(0.85 * s * boostScale, 0.46 * s, 0.46 * s),
					Palette.Colors.DarkSteel,
					Enum.Material.Metal,
					container,
					false,
					true,
					0,
					Enum.PartType.Cylinder
				)
				Palette.applyCarbonSteel(canister)
				placeAndWeld(chassis, canister, CFrame.new(sx * (w * 0.30), hoodTopY + 0.26 * s, rearIntakeZ) * CFrame.Angles(0, 0, math.rad(90)))
			end
		elseif vehicleType == "Sports" or vehicleType == "Rally" then
			-- Sports / Rally: low-profile satin gunmetal twin hood aero extractors + rear intercooler core
			for _, sx in ipairs({ -1, 1 }) do
				local ventWedge = makeWedge(
					"EngineAeroExtractor_" .. tostring(sx),
					Vector3.new(w * 0.15 * boostScale, 0.14 * s, len * 0.15),
					Palette.Colors.DarkSteel,
					Enum.Material.Metal,
					container
				)
				Palette.applyCarbonSteel(ventWedge)
				placeAndWeld(chassis, ventWedge, CFrame.new(sx * (w * 0.21), hoodTopY + 0.05 * s, hoodCenterZ))
			end
			local intercooler = makePart(
				"RearTwinTurboCore",
				Vector3.new(w * 0.48, 0.28 * s, 0.22 * s),
				Palette.Styles.Chrome.Color,
				Enum.Material.Metal,
				container
			)
			Palette.applyChrome(intercooler)
			placeAndWeld(chassis, intercooler, CFrame.new(0, -h * 0.24, halfL * 0.98 + 0.10 * s))
		elseif vehicleType == "Muscle" then
			-- Muscle: low-slung satin-carbon cowl induction hood scoop with brushed aluminum intake lip
			local cowlWedge = makeWedge(
				"EngineCowlScoop",
				Vector3.new(w * 0.34 * boostScale, 0.24 * s * boostScale, len * 0.22),
				Palette.Colors.DarkSteel,
				Enum.Material.Metal,
				container
			)
			Palette.applyCarbonSteel(cowlWedge)
			placeAndWeld(chassis, cowlWedge, CFrame.new(0, hoodTopY + 0.11 * s * boostScale, hoodCenterZ + len * 0.03) * CFrame.Angles(0, math.rad(180), 0))

			local intakeLip = makePart(
				"EngineIntakeScoop",
				Vector3.new(w * 0.32 * boostScale, 0.18 * s * boostScale, 0.28 * s),
				Palette.Styles.Chrome.Color,
				Enum.Material.Metal,
				container
			)
			Palette.applyChrome(intakeLip)
			placeAndWeld(chassis, intakeLip, CFrame.new(0, hoodTopY + 0.10 * s * boostScale, hoodCenterZ - len * 0.07))
		else
			-- Compact / Sedan / SUV / Pickup / MonsterTruck: sleek low-profile satin hood heat-extractor scoop
			local scoopRamp = makeWedge(
				"EngineCowlRamp",
				Vector3.new(w * 0.32 * boostScale, 0.18 * s * boostScale, len * 0.16),
				Palette.Colors.DarkSteel,
				Enum.Material.Metal,
				container
			)
			Palette.applyCarbonSteel(scoopRamp)
			placeAndWeld(chassis, scoopRamp, CFrame.new(0, hoodTopY + 0.08 * s * boostScale, hoodCenterZ + len * 0.03) * CFrame.Angles(0, math.rad(180), 0))

			local scoopGrille = makePart(
				"EngineIntakeGrille",
				Vector3.new(w * 0.30 * boostScale, 0.14 * s * boostScale, 0.18 * s),
				Palette.Styles.Chrome.Color,
				Enum.Material.Metal,
				container
			)
			Palette.applyDarkSteel(scoopGrille)
			placeAndWeld(chassis, scoopGrille, CFrame.new(0, hoodTopY + 0.07 * s * boostScale, hoodCenterZ - len * 0.05))
		end
	end

	-- 2. ARMOR TRACK (Sleek dark-gunmetal / diamond-plate side rocker armor & low-profile roof rails)
	if armorTier >= 1 then
		local isEliteArmor = armorTier >= 4
		for _, sx in ipairs({ -1, 1 }) do
			local sideSlider = makePart(
				"ArmorSideBar_" .. tostring(sx),
				Vector3.new(0.24 * s, h * 0.30, len * 0.52),
				Palette.Colors.WetMetal,
				Enum.Material.DiamondPlate,
				container
			)
			if isEliteArmor then
				Palette.applyVehicleFinish(sideSlider, Color3.fromRGB(196, 162, 54), "Metallic")
			else
				Palette.applyDiamondPlate(sideSlider)
			end
			placeAndWeld(chassis, sideSlider, CFrame.new(sx * (w * 0.502), -h * 0.08, 0))

			if armorTier >= 2 then
				local roofRail = makePart(
					"ArmorRoofCage_" .. tostring(sx),
					Vector3.new(0.16 * s, 0.15 * s, math.max(1.8 * s, (cabRearZ - cabFrontZ) * 0.86)),
					Palette.Colors.DarkSteel,
					Enum.Material.Metal,
					container
				)
				if isEliteArmor then
					Palette.applyVehicleFinish(roofRail, Color3.fromRGB(196, 162, 54), "Metallic")
				else
					Palette.applyCarbonSteel(roofRail)
				end
				placeAndWeld(chassis, roofRail, CFrame.new(sx * (w * 0.33), roofTopY + 0.08 * s, (cabFrontZ + cabRearZ) * 0.5))
			end
		end
	end

	-- 3. NITRO TRACK (Compact steel-cased dark-carbon auxiliary tanks tucked subtly at the REAR -- NEVER bright blue tubes!)
	if nitroTier >= 1 then
		local bottleLen = (1.35 + nitroTier * 0.08) * s
		local bottleDia = (0.44 + nitroTier * 0.03) * s
		local mountY: number
		local mountZ: number
		local spreadX: number
		local tiltPitch = 0

		if hasSculptedMesh then
			-- 3D MeshPart bodies: tuck compact dark-carbon steel canisters cleanly at the rear valance so they remain visible outside the shell
			mountY = bodyBottomY + math.clamp((roofTopY - bodyBottomY) * 0.28, 0.95 * s, 2.35 * s)
			mountZ = halfL - bottleDia * 0.16
			spreadX = w * 0.21
		elseif cfg.HasTruckBed then
			-- Pickup & MonsterTruck: tucked low inside the open cargo bed against the rear bulkhead
			mountY = bedFloorY + bottleDia * 0.62
			mountZ = math.clamp(bedFrontZ + 1.65 * s, math.max(0.6 * s, cabRearZ + 1.2 * s), halfL - bottleLen * 0.65 - 0.5 * s)
			spreadX = w * 0.20
		elseif cfg.HasDumpBed then
			-- DumpTruck: tucked low under the rear chassis frame rails between the rear wheels
			mountY = bodyBottomY + bottleDia * 0.60
			mountZ = math.clamp(halfL - bottleLen * 0.70 - 0.6 * s, 1.5 * s, halfL - 0.9 * s)
			spreadX = w * 0.22
		elseif cfg.HasBulldozerBlade or cfg.HasLeviathanArmor or cfg.HasSemiRig or cfg.HasWreckerBoom or cfg.HasArmoredVanBody then
			-- Bulldozer / Leviathan / Semi / Wrecker / Van: tucked strictly at the REAR counterweight/engine deck (Z > 0!)
			mountY = halfH - bottleDia * 0.10
			mountZ = math.clamp(halfL - bottleLen * 0.68 - 0.45 * s, math.max(1.2 * s, cabRearZ + 0.9 * s), halfL - 0.6 * s)
			spreadX = w * 0.22
		elseif vehicleType == "SUV" then
			-- SUV: low-profile dark carbon tanks recessed at the rear of the roof expedition rack
			mountY = roofTopY + bottleDia * 0.58 + 0.08 * s
			mountZ = math.clamp(cabRearZ - bottleLen * 0.35, 0.5 * s, halfL - bottleLen * 0.6)
			spreadX = w * 0.26
		else
			-- Compact / Sedan / Muscle / Rally / Sports: compact dark-carbon canisters recessed low at the rear valance/trunk bay
			mountY = -h * 0.18
			mountZ = math.clamp(halfL - bottleLen * 0.62 - 0.25 * s, math.max(1.0 * s, cabRearZ + 0.6 * s), halfL - 0.4 * s)
			spreadX = w * 0.18
		end

		local cradle = makePart(
			"NitroMountCradle",
			Vector3.new(spreadX * 2 + bottleDia * 0.85, 0.12 * s, bottleLen * 0.68),
			Palette.Colors.DarkSteel,
			Enum.Material.Metal,
			container
		)
		Palette.applyDarkSteel(cradle)
		placeAndWeld(chassis, cradle, CFrame.new(0, mountY - bottleDia * 0.44, mountZ))

		for _, sx in ipairs({ -1, 1 }) do
			local bottleCF = CFrame.new(sx * spreadX, mountY, mountZ) * CFrame.Angles(tiltPitch, math.rad(90), 0)
			local bottle = makePart(
				"NitroBottle_" .. tostring(sx),
				Vector3.new(bottleLen, bottleDia, bottleDia),
				Palette.Styles.CarbonSteel.Color,
				Enum.Material.Metal,
				container,
				false,
				true,
				0,
				Enum.PartType.Cylinder
			)
			Palette.applyCarbonSteel(bottle)
			placeAndWeld(chassis, bottle, bottleCF)

			-- Subtle non-blooming brushed steel/slate-cyan pressure collar (zero nuclear neon!)
			local collar = makePart(
				"NitroCollarBand_" .. tostring(sx),
				Vector3.new(bottleLen * 0.16, bottleDia + 0.03 * s, bottleDia + 0.03 * s),
				Color3.fromRGB(68, 142, 168),
				Enum.Material.Metal,
				container,
				false,
				true,
				0,
				Enum.PartType.Cylinder
			)
			collar.Reflectance = 0.16
			placeAndWeld(chassis, collar, bottleCF)

			local valve = makePart(
				"NitroValve_" .. tostring(sx),
				Vector3.new(0.22 * s, bottleDia * 0.34, bottleDia * 0.34),
				Palette.Styles.Chrome.Color,
				Enum.Material.Metal,
				container,
				false,
				true,
				0,
				Enum.PartType.Cylinder
			)
			Palette.applyChrome(valve)
			placeAndWeld(chassis, valve, CFrame.new(sx * spreadX, mountY, mountZ - bottleLen * 0.52) * CFrame.Angles(0, math.rad(90), 0))
		end
	end

	-- 4. PLOW TRACK + SPIKED DOZER BLADE PASSIVE GADGET
	VehicleCatalog.AttachRamPlow(model, plowTier, accentColor, hasSpikedGadget)

	-- 5. MAGNET TRACK (Sleek Lower-Chassis Electromagnetic Flux Rails with soft non-blooming warm-amber core)
	if magnetTier >= 1 then
		local railLen = len * (0.42 + magnetTier * 0.04)
		local railGlowColor = Palette.Styles.AmberSignal.Color
		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			local housing = makePart(
				"MagnetRailHousing" .. tag,
				Vector3.new(0.22 * s, 0.18 * s, railLen),
				Palette.Colors.DarkSteel,
				Enum.Material.Metal,
				container
			)
			Palette.applyCarbonSteel(housing)
			placeAndWeld(chassis, housing, CFrame.new(sx * (w * 0.50 + 0.04 * s), bodyBottomY + 0.15 * s, 0))

			local fluxStrip = makePart(
				"MagnetFluxRail" .. tag,
				Vector3.new(0.07 * s, 0.08 * s, railLen * 0.90),
				railGlowColor,
				Enum.Material.Neon,
				container
			)
			placeAndWeld(chassis, fluxStrip, CFrame.new(sx * (w * 0.50 + 0.14 * s), bodyBottomY + 0.15 * s, 0))
		end

		if plowTier == 0 and not hasSpikedGadget then
			local frontHousing = makePart(
				"MagnetFrontCoreHousing",
				Vector3.new(w * 0.58, 0.16 * s, 0.24 * s),
				Palette.Colors.DarkSteel,
				Enum.Material.Metal,
				container
			)
			Palette.applyCarbonSteel(frontHousing)
			placeAndWeld(chassis, frontHousing, CFrame.new(0, bodyBottomY + 0.12 * s, -halfL * 0.98 - 0.18 * s))

			local frontCore = makePart(
				"MagnetFrontFluxCore",
				Vector3.new(w * 0.50, 0.07 * s, 0.08 * s),
				railGlowColor,
				Enum.Material.Neon,
				container
			)
			placeAndWeld(chassis, frontCore, CFrame.new(0, bodyBottomY + 0.12 * s, -halfL * 0.98 - 0.28 * s))
		end
	end
end

--------------------------------------------------------------------------------
-- Live Customization Engine (Paint 1..16, Finish 1..4, Rims 1..6, Underglow 0..5)
--------------------------------------------------------------------------------
VehicleCatalog.CustomWheelStyles = {
	[1] = { Index = 1, Name = "Stock Alloy", Color = Color3.fromRGB(202, 210, 222), Material = Enum.Material.Metal, Reflectance = 0.24 },
	[2] = { Index = 2, Name = "Carbon Black", Color = Color3.fromRGB(36, 40, 48), Material = Enum.Material.Metal, Reflectance = 0.14 },
	[3] = { Index = 3, Name = "24K Gold", Color = Color3.fromRGB(255, 204, 42), Material = Enum.Material.Metal, Reflectance = 0.34 },
	[4] = { Index = 4, Name = "Neon Cyan", Color = Color3.fromRGB(40, 228, 255), Material = Enum.Material.Neon, Reflectance = 0.0 },
	[5] = { Index = 5, Name = "Crimson Blaze", Color = Color3.fromRGB(242, 46, 62), Material = Enum.Material.Metal, Reflectance = 0.22 },
	[6] = { Index = 6, Name = "Emerald Plasma", Color = Color3.fromRGB(46, 238, 116), Material = Enum.Material.Neon, Reflectance = 0.0 },
}

local function resolveCustomWheelColor(rimIndex: number): (Color3, number)
	local wheelEntry = VehicleCatalog.CustomWheelStyles[rimIndex]
	if wheelEntry then
		local refl = if rimIndex == 3 then 0.28 elseif rimIndex == 4 or rimIndex == 6 then 0.18 else 0.12
		return wheelEntry.Color, refl
	end
	local palEntry = Palette.RimStyles and Palette.RimStyles[rimIndex]
	if palEntry and palEntry.Style then
		return palEntry.Style.Color, palEntry.Style.Reflectance
	end
	return Color3.fromRGB(202, 210, 222), 0.16
end

local WHITE_TINT_BASE = Color3.fromRGB(255, 255, 255)
local SURFACE_APPEARANCE_TINT_LERP = 0.88

local function applyTintableMeshAppearance(
	part: BasePart,
	targetMeshColor: Color3,
	shouldTint: boolean,
	lerpAlphaOpt: number?
)
	local alpha = math.clamp(lerpAlphaOpt or SURFACE_APPEARANCE_TINT_LERP, 0, 1)
	local saColor = if shouldTint then WHITE_TINT_BASE:Lerp(targetMeshColor, alpha) else WHITE_TINT_BASE
	if part:IsA("MeshPart") then
		local existingSA = part:FindFirstChildOfClass("SurfaceAppearance")
		if existingSA then
			pcall(function()
				(existingSA :: any).Color = saColor
			end)
			part.Color = targetMeshColor
			return
		end
		if part.TextureID ~= "" then
			part.Color = if shouldTint then saColor else targetMeshColor
			return
		end
	end
	part.Color = if shouldTint then targetMeshColor else targetMeshColor
end

local function applyMeshSurfaceTint(part: BasePart, tintColor: Color3, lerpAlpha: number?)
	applyTintableMeshAppearance(part, tintColor, true, lerpAlpha or SURFACE_APPEARANCE_TINT_LERP)
end

local function resolveRimStyle(rimIndex: number): Palette.Style?
	if GameConfig and type(GameConfig.RimPalette) == "table" then
		local entry = GameConfig.RimPalette[rimIndex]
		if type(entry) == "table" and typeof(entry.Color) == "Color3" then
			local mat = if typeof(entry.Material) == "EnumItem" then entry.Material else Enum.Material.Metal
			local refl = if mat == Enum.Material.Neon then 0.0 else (tonumber(entry.Reflectance) or 0.24)
			return {
				Material = mat,
				Color = if mat == Enum.Material.Neon then Palette.desaturate(Palette.darken(entry.Color, 0.80), 0.15) else entry.Color,
				Reflectance = refl,
			}
		end
	end
	return nil
end

local function resolveUnderglowColor(underglowIndex: number): Color3?
	if underglowIndex <= 0 then
		return nil
	end
	if GameConfig and type(GameConfig.UnderglowPalette) == "table" then
		for _, opt in ipairs(GameConfig.UnderglowPalette) do
			if type(opt) == "table" and opt.Index == underglowIndex and opt.Enabled ~= false and typeof(opt.Color) == "Color3" then
				return Palette.darken(opt.Color, 0.84)
			end
		end
	end
	return Palette.getUnderglowColor(underglowIndex)
end

type CachedCustomParts = {
	Stamp: string,
	BodyMeshes: { BasePart },
	AlloyWheels: { BasePart },
	BodyPaints: { BasePart },
	NeonTrims: { BasePart },
	Rims: { BasePart },
}

local customizationPartCache: { [Model]: CachedCustomParts } = setmetatable({}, { __mode = "k" }) :: any

local function getOrBuildCustomPartCache(model: Model): CachedCustomParts
	local upgCont = model:FindFirstChild("VisualUpgradesContainer")
	local plowCont = model:FindFirstChild("RamPlow")
	local stamp = string.format(
		"%d|%d|%d",
		#model:GetChildren(),
		if upgCont then #upgCont:GetChildren() else 0,
		if plowCont then #plowCont:GetChildren() else 0
	)
	local cached = customizationPartCache[model]
	if cached and cached.Stamp == stamp then
		return cached
	end

	local bodyMeshes: { BasePart } = {}
	local alloyWheels: { BasePart } = {}
	local bodyPaints: { BasePart } = {}
	local neonTrims: { BasePart } = {}
	local rims: { BasePart } = {}

	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			if desc:GetAttribute("WODBodyMesh") == true then
				table.insert(bodyMeshes, desc)
			elseif desc:GetAttribute("WODAlloyWheel") == true then
				table.insert(alloyWheels, desc)
			elseif desc:GetAttribute("BodyPaint") == true then
				table.insert(bodyPaints, desc)
			elseif desc:GetAttribute("NeonTrimCandidate") == true then
				table.insert(neonTrims, desc)
			elseif desc:GetAttribute("VehicleRim") == true or desc:GetAttribute("VehicleSpoke") == true then
				table.insert(rims, desc)
			end
		end
	end

	local fresh: CachedCustomParts = {
		Stamp = stamp,
		BodyMeshes = bodyMeshes,
		AlloyWheels = alloyWheels,
		BodyPaints = bodyPaints,
		NeonTrims = neonTrims,
		Rims = rims,
	}
	customizationPartCache[model] = fresh
	return fresh
end

function VehicleCatalog.ApplyCustomization(model: Model, opts: CustomizationOptions?)
	if not model then
		return
	end
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	if not chassis then
		return
	end

	local cOpts: CustomizationOptions = opts or {}
	local vehicleType = VehicleCatalog.ResolveArchetypeId(tostring(model:GetAttribute("VehicleType") or model.Name))
	local cfg = VehicleCatalog.GetConfig(vehicleType)

	local paintIndex = tonumber(cOpts.PaintIndex)
	if paintIndex == nil then
		paintIndex = tonumber(model:GetAttribute("PaintIndex") or model:GetAttribute("VehiclePaintIndex"))
	end
	local baseColor: Color3
	if paintIndex and paintIndex >= 1 then
		baseColor = VehicleCatalog.GetPaintColor(paintIndex, cOpts.PrimaryColor or cfg.PrimaryColor)
	elseif typeof(cOpts.PrimaryColor) == "Color3" then
		baseColor = cOpts.PrimaryColor
	else
		local saved = model:GetAttribute("CustomPrimaryColor")
		baseColor = if typeof(saved) == "Color3" then saved else cfg.PrimaryColor
	end

	local finish = normalizeFinishName(
		if cOpts.Finish ~= nil then cOpts.Finish else (model:GetAttribute("Finish") or model:GetAttribute("VehicleFinish")),
		cfg.DefaultFinish
	)
	local rimIndex = math.clamp(
		math.floor(tonumber(if cOpts.RimIndex ~= nil then cOpts.RimIndex else (model:GetAttribute("RimIndex") or model:GetAttribute("VehicleRimIndex"))) or 1),
		1,
		6
	)
	local underglowIndex = math.clamp(
		math.floor(tonumber(if cOpts.UnderglowIndex ~= nil then cOpts.UnderglowIndex else (model:GetAttribute("UnderglowIndex") or model:GetAttribute("VehicleUnderglowIndex"))) or 0),
		0,
		5
	)

	local resolvedPaintIdx = if paintIndex then math.clamp(math.floor(paintIndex), 0, 16) else 0
	model:SetAttribute("PaintIndex", resolvedPaintIdx)
	model:SetAttribute("VehiclePaintIndex", resolvedPaintIdx)
	model:SetAttribute("CustomPrimaryColor", baseColor)
	model:SetAttribute("Finish", finish)
	model:SetAttribute("VehicleFinish", finish)
	model:SetAttribute("RimIndex", rimIndex)
	model:SetAttribute("VehicleRimIndex", rimIndex)
	model:SetAttribute("UnderglowIndex", underglowIndex)
	model:SetAttribute("VehicleUnderglowIndex", underglowIndex)

	-- Soft non-blooming LED trim colour for "NeonTrim" finish (capped brightness so it never nuclear-blooms!)
	local hHue, hSat, _ = baseColor:ToHSV()
	local neonTrimColor = if hSat > 0.22
		then Color3.fromHSV(hHue, math.clamp(hSat * 0.78, 0.45, 0.85), 0.78)
		else Palette.darken(cfg.AccentColor, 0.82)

	local customRimStyle = resolveRimStyle(rimIndex)

	-- Clearcoat metallic finish helper (lifts sheen & avoids flat matte plastic look)
	local function applyVehicleClearcoat(part: BasePart, color: Color3, fin: string): BasePart
		Palette.applyVehicleFinish(part, color, fin)
		local f = string.lower(fin)
		if f == "metallic" or f == "metal" then
			part.Material = Enum.Material.Metal
			part.Reflectance = 0.28
		elseif f == "mattearmor" or f == "matte_armor" or f == "matte" or f == "satin" then
			part.Material = Enum.Material.Metal
			part.Reflectance = 0.08
		elseif f == "neontrim" or f == "neon_trim" or f == "neon" then
			part.Material = Enum.Material.Metal
			part.Reflectance = 0.24
		else
			-- Gloss clearcoat
			part.Material = Enum.Material.Metal
			part.Reflectance = 0.22
		end
		return part
	end

	local partBuckets = getOrBuildCustomPartCache(model)

	for _, desc in ipairs(partBuckets.BodyMeshes) do
		if desc.Parent then
			local isNeutral = desc:GetAttribute("WODNeutralTexture") == true
			local defaultTint = desc:GetAttribute("WODDefaultTint")
			local origColAttr = desc:GetAttribute("WODOrigColor")
			local origCol = if typeof(origColAttr) == "Color3" then origColAttr else Color3.fromRGB(163, 162, 165)
			local isGoldenDozer = (vehicleType == "GoldenDozer")
			local isPhantomBuggy = (vehicleType == "PhantomBuggy")

			local targetMeshColor: Color3
			if resolvedPaintIdx >= 2 then
				targetMeshColor = Palette.realisticPaint(baseColor)
			elseif isGoldenDozer then
				targetMeshColor = Color3.fromRGB(238, 188, 56)
			elseif isPhantomBuggy then
				targetMeshColor = Color3.fromRGB(26, 30, 38)
			elseif isNeutral then
				targetMeshColor = Palette.realisticPaint(baseColor)
			elseif typeof(defaultTint) == "Color3" then
				targetMeshColor = defaultTint
			else
				targetMeshColor = origCol
			end

			local shouldTintClearcoat = isNeutral
				or (resolvedPaintIdx >= 2)
				or (typeof(defaultTint) == "Color3")
				or isGoldenDozer
				or isPhantomBuggy

			local meshMat: Enum.Material = if isGoldenDozer
				then Enum.Material.Metal
				elseif shouldTintClearcoat
				then (if finish == "Gloss" then Enum.Material.SmoothPlastic else Enum.Material.Metal)
				else Enum.Material.SmoothPlastic

			local meshRefl = if isGoldenDozer and resolvedPaintIdx <= 1
				then 0.28
				elseif finish == "MatteArmor"
				then 0.12
				elseif finish == "Gloss"
				then 0.22
				elseif finish == "NeonTrim"
				then 0.20
				else 0.20

			if desc:GetAttribute("RebirthGoldApplied") == true then
				desc:SetAttribute("RebirthRestColor", targetMeshColor)
				desc:SetAttribute("RebirthRestMaterial", meshMat.Name)
				desc:SetAttribute("RebirthRestReflectance", meshRefl)
			else
				applyTintableMeshAppearance(desc, targetMeshColor, shouldTintClearcoat, SURFACE_APPEARANCE_TINT_LERP)
				desc.Material = meshMat
				desc.Reflectance = meshRefl
			end
		end
	end

	if #partBuckets.AlloyWheels > 0 then
		local wheelCol, wheelRefl = resolveCustomWheelColor(rimIndex)
		local clampedRefl = math.clamp(wheelRefl, 0.14, 0.28)
		for _, desc in ipairs(partBuckets.AlloyWheels) do
			if desc.Parent then
				desc.Material = Enum.Material.Metal
				desc.Reflectance = clampedRefl
				applyMeshSurfaceTint(desc, wheelCol, SURFACE_APPEARANCE_TINT_LERP)
			end
		end
	end

	for _, desc in ipairs(partBuckets.BodyPaints) do
		if desc.Parent then
			if desc:GetAttribute("RebirthGoldApplied") == true then
				local toned = Palette.realisticPaint(baseColor)
				desc:SetAttribute("RebirthRestColor", toned)
				desc:SetAttribute("RebirthRestMaterial", "Metal")
				desc:SetAttribute("RebirthRestReflectance", if finish == "MatteArmor" then 0.08 elseif finish == "Metallic" then 0.28 elseif finish == "NeonTrim" then 0.24 else 0.22)
			else
				applyVehicleClearcoat(desc, baseColor, finish)
			end
		end
	end

	for _, desc in ipairs(partBuckets.NeonTrims) do
		if desc.Parent then
			if finish == "NeonTrim" then
				desc.Material = Enum.Material.Neon
				desc.Color = neonTrimColor
				desc.Reflectance = 0
			elseif desc:GetAttribute("AlwaysNeon") == true then
				desc.Material = Enum.Material.Neon
				desc.Color = Palette.darken(cfg.AccentColor, 0.82)
				desc.Reflectance = 0
			else
				local trimKind = tostring(desc:GetAttribute("RestTrimKind") or "DarkSteel")
				if trimKind == "Chrome" then
					Palette.applyChrome(desc)
				else
					desc.Material = Enum.Material.Metal
					desc.Color = Color3.fromRGB(42, 46, 54)
					desc.Reflectance = 0.12
				end
			end
		end
	end

	for _, desc in ipairs(partBuckets.Rims) do
		if desc.Parent then
			if customRimStyle then
				Palette.apply(desc, customRimStyle)
			else
				Palette.applyRimStyle(desc, rimIndex)
			end
		end
	end

	-- 3D Roof Personalization Kits & 3D Custom Alloy Wheels (active when HasWODSculptedMesh == true & WODMeshTemplates exists)
	local bulkScale = math.clamp(tonumber(model:GetAttribute("BulkScale")) or 1.0, 0.75, 2.0)
	local hasSculptedMeshAttr = (model:GetAttribute("HasWODSculptedMesh") == true)
	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")

	while true do
		local oldRoofKit = model:FindFirstChild("WODCustomRoofKit")
		if not oldRoofKit then
			break
		end
		oldRoofKit:Destroy()
	end

	for _, child in ipairs(model:GetChildren()) do
		if child:IsA("BasePart") and string.sub(child.Name, 1, 16) == "WODCustomRimCap_" then
			child:Destroy()
		end
	end

	local meshW = tonumber(model:GetAttribute("WODMeshWidth")) or (cfg.Size.X * bulkScale)
	local meshH = tonumber(model:GetAttribute("WODMeshHeight")) or (cfg.Size.Y * bulkScale)
	local meshL = tonumber(model:GetAttribute("WODMeshLength")) or (cfg.Size.Z * bulkScale)
	local wheelR = cfg.WheelRadius * bulkScale
	local wheelDia = wheelR * 2
	local fallbackWheelY = -(cfg.HoverHeight * bulkScale) + wheelR - (cfg.Size.Y * bulkScale) * 0.15
	local tireBottomY = tonumber(model:GetAttribute("TireBottomY")) or (fallbackWheelY - wheelR)
	local roofTopY = tonumber(model:GetAttribute("RoofTopY")) or (tireBottomY + meshH)

	if hasSculptedMeshAttr and meshTemplates ~= nil then
		-- Hide Rally / Compact / Sports native wings (and NebulaHypercar's GT wing on Gloss) when a 3D Roof Kit is bolted on so wings never double-stack
		local hideNativeRallyWing = (finish ~= "Metallic")
		for _, rPartName in ipairs({
			"RallyWingUpper",
			"RallyWingLower",
			"RallyWingSidePlate_-1",
			"RallyWingSidePlate_1",
			"CompactRoofWing",
			"CompactWingEndplateL",
			"CompactWingEndplateR",
		}) do
			local rp = model:FindFirstChild(rPartName)
			if rp and rp:IsA("BasePart") then
				rp.Transparency = if hideNativeRallyWing then 1 else 0
			end
		end
		local hideNebulaWing = (finish == "Gloss")
		for _, nPartName in ipairs({
			"NebulaGTWingMesh",
			"NebulaActiveAeroWing",
			"NebulaAeroTrailingEdge",
			"SportsSwanPylonL",
			"SportsSwanPylonR",
			"SportsGTWingAirfoil",
			"SportsGTWingEndplateL",
			"SportsGTWingEndplateR",
		}) do
			local np = model:FindFirstChild(nPartName)
			if np and np:IsA("BasePart") then
				np.Transparency = if hideNebulaWing then 1 else 0
			end
		end

		-- 1. 3D Roof / Body Personalization Kits mapped to canonical Finish IDs ("Metallic", "Gloss", "MatteArmor", "NeonTrim")
		local kitTemplateName: string? = nil
		local kitSize: Vector3? = nil
		local kitOffset: CFrame? = nil
		local kitMarkerCount = 0

		if finish == "Gloss" then
			kitTemplateName = "Kit_RacingSpoilerWing"
			kitSize = Vector3.new(meshW * 0.76, 1.35 * bulkScale, 1.75 * bulkScale)
			kitOffset = CFrame.new(0, roofTopY + 0.42 * bulkScale, meshL * 0.30)
			kitMarkerCount = 0
		elseif finish == "MatteArmor" then
			kitTemplateName = "Kit_BattleArmorRack"
			kitSize = Vector3.new(meshW * 0.70, 1.25 * bulkScale, meshL * 0.32)
			kitOffset = CFrame.new(0, roofTopY + 0.45 * bulkScale, -meshL * 0.02)
			kitMarkerCount = 1
		elseif finish == "NeonTrim" then
			kitTemplateName = "Kit_TwinRocketBoosters"
			kitSize = Vector3.new(meshW * 0.64, 1.45 * bulkScale, meshL * 0.28)
			kitOffset = CFrame.new(0, roofTopY + 0.52 * bulkScale, meshL * 0.08) * CFrame.Angles(0, math.rad(180), 0)
			kitMarkerCount = 2
		end

		if kitTemplateName and kitSize and kitOffset then
			local tpl = meshTemplates:FindFirstChild(kitTemplateName)
			if tpl and tpl:IsA("BasePart") then
				local roofKit = tpl:Clone()
				roofKit.Name = "WODCustomRoofKit"
				roofKit.Size = kitSize
				roofKit.Anchored = chassis.Anchored
				roofKit.CanCollide = false
				roofKit.CanQuery = false
				roofKit.CanTouch = false
				roofKit.Massless = true
				roofKit.CastShadow = false
				roofKit.CFrame = chassis.CFrame * kitOffset
				roofKit:SetAttribute("BaseC0", kitOffset)
				for mIdx = 1, kitMarkerCount do
					local marker = Instance.new("Attachment")
					marker.Name = "KitMountNode_" .. tostring(mIdx)
					marker.Parent = roofKit
				end
				roofKit.Parent = model
				if not chassis.Anchored then
					placeAndWeld(chassis, roofKit, kitOffset)
				end
			end
		end

		-- 2. Visible 3D Custom Alloy Wheels (rimIndex 1..6) across wheeled non-hover playable vehicles
		--    * Vehicles with UseAlloyWheels already have spinning Wheel*_SportAlloy tinted via WODAlloyWheel = true (skip duplicate cap).
		--    * Vehicles with UseOffroadWheels preserve their dark treaded Wheel_OffroadTreadTire texture at stock rimIndex == 1,
		--      and mount a compact recessed center beadlock hub rim (0.48x diameter) when rimIndex >= 2!
		local hasDedicatedAlloyWheels = (model:FindFirstChild("WheelFL_SportAlloy") ~= nil)
		local hasDedicatedOffroadWheels = (model:FindFirstChild("WheelFL_OffroadTreadTire") ~= nil)
		local wheelTpl = meshTemplates:FindFirstChild("Wheel_SportAlloy")
		local shouldMountRimCap = (not hasDedicatedAlloyWheels)
			and (if hasDedicatedOffroadWheels then (rimIndex >= 2) else (rimIndex >= 1))
		if shouldMountRimCap and wheelTpl and wheelTpl:IsA("BasePart") and (not cfg.HasTracks or hasDedicatedOffroadWheels) and not cfg.HasCyberHoverPods then
			local capDiaScale = if hasDedicatedOffroadWheels then 0.48 else 0.72
			local capThick = if hasDedicatedOffroadWheels then (0.18 * bulkScale) else (0.28 * bulkScale)
			local capSize = Vector3.new(wheelDia * capDiaScale, wheelDia * capDiaScale, capThick)
			local outerAbsX = if hasDedicatedOffroadWheels then (meshW * 0.5 + 0.05 * bulkScale) else (meshW * 0.5 - 0.05)
			local wheelCol, wheelRefl = resolveCustomWheelColor(rimIndex)
			local tintAlpha = SURFACE_APPEARANCE_TINT_LERP
			local fallbackWbZ = math.min(cfg.WheelbaseOffsetZ * bulkScale, meshL * 0.355)
			local fallbackCenterY = tireBottomY + wheelR

			local rimCapSpecs = {
				{ Suffix = "FL", Side = -1, IsFront = true },
				{ Suffix = "FR", Side = 1, IsFront = true },
				{ Suffix = "RL", Side = -1, IsFront = false },
				{ Suffix = "RR", Side = 1, IsFront = false },
			}
			if model:FindFirstChild("WheelML") ~= nil and model:FindFirstChild("WheelMR") ~= nil then
				table.insert(rimCapSpecs, { Suffix = "ML", Side = -1, IsFront = false })
				table.insert(rimCapSpecs, { Suffix = "MR", Side = 1, IsFront = false })
			end

			for _, rSpec in ipairs(rimCapSpecs) do
				local rimCap = wheelTpl:Clone()
				rimCap.Name = "WODCustomRimCap_" .. rSpec.Suffix
				rimCap.Size = capSize
				rimCap.Anchored = chassis.Anchored
				rimCap.CanCollide = false
				rimCap.CanQuery = false
				rimCap.CanTouch = false
				rimCap.Massless = true
				rimCap.CastShadow = false
				rimCap.Material = Enum.Material.Metal
				rimCap.Reflectance = math.clamp(wheelRefl, 0.14, 0.28)
				applyMeshSurfaceTint(rimCap, wheelCol, tintAlpha)

				local targetX = rSpec.Side * outerAbsX
				local wheelPart = model:FindFirstChild("Wheel" .. rSpec.Suffix)
				if wheelPart and wheelPart:IsA("BasePart") then
					local wheelBaseX = tonumber(wheelPart:GetAttribute("BaseX")) or chassis.CFrame:PointToObjectSpace(wheelPart.Position).X
					local localDx = targetX - wheelBaseX
					local capOffset = CFrame.new(localDx, 0, 0) * CFrame.Angles(0, math.rad(90 * rSpec.Side), 0)
					rimCap.CFrame = wheelPart.CFrame * capOffset
					rimCap.Parent = model
					if not chassis.Anchored and not wheelPart.Anchored then
						weldParts(wheelPart, rimCap, capOffset, CFrame.identity)
					end
				else
					local fallbackZ = if rSpec.IsFront then -fallbackWbZ else fallbackWbZ
					local fallbackOffset = CFrame.new(targetX, fallbackCenterY, fallbackZ) * CFrame.Angles(0, math.rad(90 * rSpec.Side), 0)
					rimCap.CFrame = chassis.CFrame * fallbackOffset
					rimCap:SetAttribute("BaseC0", fallbackOffset)
					rimCap.Parent = model
					if not chassis.Anchored then
						placeAndWeld(chassis, rimCap, fallbackOffset)
					end
				end
			end
		end
	end

	-- 3. Underglow Neon Bars, Visible 3D Floor Halo ("WODUnderglowFloorHalo") + downward PointLight
	local oldBarL = model:FindFirstChild("UnderglowNeonBarL")
	if oldBarL then
		oldBarL:Destroy()
	end
	local oldBarR = model:FindFirstChild("UnderglowNeonBarR")
	if oldBarR then
		oldBarR:Destroy()
	end
	local oldHalo = model:FindFirstChild("WODUnderglowFloorHalo")
	if oldHalo then
		oldHalo:Destroy()
	end
	local oldAtt = chassis:FindFirstChild("UnderglowLightAttachment")
	if oldAtt then
		oldAtt:Destroy()
	end

	local glowColor = resolveUnderglowColor(underglowIndex)
	if underglowIndex >= 1 and glowColor then
		local scale = bulkScale
		local hasSculptedMesh = hasSculptedMeshAttr or (model:FindFirstChild("WODSculptedBodyMesh") ~= nil)
		local effW = if hasSculptedMesh then meshW else chassis.Size.X
		local effLen = if hasSculptedMesh then meshL else chassis.Size.Z
		local bodyBottomY = tonumber(model:GetAttribute("BodyBottomY")) or (-chassis.Size.Y * 0.5 + 0.1 * scale)
		local tireBottomAttr = tonumber(model:GetAttribute("TireBottomY"))
		local barLen = effLen * 0.62
		local barX = effW * 0.41
		local barY = if hasSculptedMesh and tireBottomAttr
			then math.max(bodyBottomY - 0.02 * scale, tireBottomAttr + 0.12 * scale)
			else (bodyBottomY - 0.04 * scale)

		for _, sx in ipairs({ -1, 1 }) do
			local barName = if sx < 0 then "UnderglowNeonBarL" else "UnderglowNeonBarR"
			local barOffset = CFrame.new(sx * barX, barY, 0)
			local bar = makePart(barName, Vector3.new(0.16 * scale, 0.07 * scale, barLen), glowColor, Enum.Material.Neon, model, false, true)
			bar.Anchored = chassis.Anchored
			bar.CanQuery = false
			bar.CanTouch = false
			bar.CastShadow = false
			bar.CFrame = chassis.CFrame * barOffset
			bar:SetAttribute("BaseC0", barOffset)
			if not chassis.Anchored then
				placeAndWeld(chassis, bar, barOffset)
			end
		end

		local haloOffset = CFrame.new(0, tireBottomY + 0.05, 0) * CFrame.Angles(0, 0, math.rad(90))
		local floorHalo = makePart(
			"WODUnderglowFloorHalo",
			Vector3.new(0.06, effW * 1.18, effLen * 0.92),
			glowColor,
			Enum.Material.Neon,
			model,
			false,
			true,
			0.38,
			Enum.PartType.Cylinder
		)
		floorHalo.Anchored = chassis.Anchored
		floorHalo.CanQuery = false
		floorHalo.CanTouch = false
		floorHalo.CastShadow = false
		floorHalo.CFrame = chassis.CFrame * haloOffset
		floorHalo:SetAttribute("BaseC0", haloOffset)
		if not chassis.Anchored then
			placeAndWeld(chassis, floorHalo, haloOffset)
		end

		local att = Instance.new("Attachment")
		att.Name = "UnderglowLightAttachment"
		att.Position = Vector3.new(0, barY - 0.14 * scale, 0)
		att.Parent = chassis

		local pt = Instance.new("PointLight")
		pt.Name = "UnderglowPointLight"
		pt.Color = glowColor
		pt.Range = 14 * scale
		pt.Brightness = 1.35
		pt.Shadows = false
		pt.Parent = att
	end
end

--------------------------------------------------------------------------------
-- Standalone 3D Upgrade Shop Preview Builder
--------------------------------------------------------------------------------
function VehicleCatalog.BuildUpgradePreviewModel(
	trackOrVehicle: string?,
	levelOrOptions: any,
	accentColorOpt: Color3?
): Model
	if type(levelOrOptions) == "table" then
		return VehicleCatalog.BuildVehicle(trackOrVehicle, levelOrOptions)
	end

	local track = tostring(trackOrVehicle or "Engine")
	local lowered = string.lower(track)
	local level = math.clamp(tonumber(levelOrOptions) or 1, 1, 10)
	local accent = accentColorOpt or Color3.fromRGB(224, 178, 48)

	local model = Instance.new("Model")
	model.Name = "UpgradePreview_" .. track

	local root = makePart("PreviewRoot", Vector3.new(3.2, 0.35, 3.2), Palette.Colors.DarkSteel, Enum.Material.Metal, model, false, true)
	Palette.applyDarkSteel(root)
	root.Anchored = true
	root.CFrame = CFrame.identity
	model.PrimaryPart = root

	local function addPreviewPart(
		name: string,
		size: Vector3,
		color: Color3,
		mat: Enum.Material,
		offset: CFrame,
		shape: Enum.PartType?
	): Part
		local p = makePart(name, size, color, mat, model, false, true, 0, shape)
		p.Anchored = true
		p.CFrame = root.CFrame * offset
		return p
	end

	if lowered == "engine" then
		local block = addPreviewPart("EngineBlock", Vector3.new(2.2, 1.2, 2.6), Palette.Styles.Chrome.Color, Enum.Material.Metal, CFrame.new(0, 0.75, 0))
		Palette.applyChrome(block)
		local cowl = addPreviewPart("CowlScoop", Vector3.new(1.6, 0.55, 1.9), Palette.Styles.CarbonSteel.Color, Enum.Material.Metal, CFrame.new(0, 1.60, 0))
		Palette.applyCarbonSteel(cowl)
		addPreviewPart("TurboIntakeLip", Vector3.new(1.4, 0.28, 0.30), Palette.Styles.Chrome.Color, Enum.Material.Metal, CFrame.new(0, 1.62, -0.84))
	elseif lowered == "armor" then
		local armorColor = if level >= 7 then Color3.fromRGB(214, 172, 48) else Color3.fromRGB(78, 86, 100)
		local shield = addPreviewPart("ArmorCenterShield", Vector3.new(2.8, 1.5, 0.45), armorColor, Enum.Material.DiamondPlate, CFrame.new(0, 0.95, 0))
		Palette.applyVehicleFinish(shield, armorColor, "Metallic")
		for _, sx in ipairs({ -1, 1 }) do
			local bar = addPreviewPart("ArmorBullBar_" .. tostring(sx), Vector3.new(0.35, 1.7, 2.2), armorColor, Enum.Material.Metal, CFrame.new(sx * 1.35, 1.0, 0))
			Palette.applyVehicleFinish(bar, armorColor, "Metallic")
		end
	elseif lowered == "nitro" then
		for _, sx in ipairs({ -1, 1 }) do
			local cyl = addPreviewPart(
				"NitroCylinder_" .. tostring(sx),
				Vector3.new(2.4, 0.85, 0.85),
				Palette.Styles.CarbonSteel.Color,
				Enum.Material.Metal,
				CFrame.new(sx * 0.68, 0.85, 0) * CFrame.Angles(0, math.rad(90), math.rad(12)),
				Enum.PartType.Cylinder
			)
			Palette.applyCarbonSteel(cyl)
			local band = addPreviewPart(
				"NitroBand_" .. tostring(sx),
				Vector3.new(0.45, 0.90, 0.90),
				Color3.fromRGB(68, 142, 168),
				Enum.Material.Metal,
				CFrame.new(sx * 0.68, 0.85, 0) * CFrame.Angles(0, math.rad(90), math.rad(12)),
				Enum.PartType.Cylinder
			)
			band.Reflectance = 0.16
		end
	elseif lowered == "plow" then
		local mainB = addPreviewPart("PlowMainBlade", Vector3.new(3.4, 1.4, 0.65), Palette.Colors.WetMetal, Enum.Material.DiamondPlate, CFrame.new(0, 0.95, -0.2) * CFrame.Angles(math.rad(14), 0, 0))
		Palette.applyDiamondPlate(mainB)
		local scoop = addPreviewPart("PlowLowerScoop", Vector3.new(3.5, 0.75, 0.75), accent, Enum.Material.Metal, CFrame.new(0, 0.45, -0.55) * CFrame.Angles(math.rad(-26), 0, 0))
		Palette.applyDarkSteel(scoop)
	elseif lowered == "magnet" or lowered == "cashmagnet" then
		for _, sx in ipairs({ -1, 1 }) do
			local rail = addPreviewPart("MagnetRailHousing_" .. tostring(sx), Vector3.new(0.38, 0.36, 2.6), Palette.Colors.DarkSteel, Enum.Material.Metal, CFrame.new(sx * 1.05, 0.65, 0))
			Palette.applyCarbonSteel(rail)
			addPreviewPart("MagnetFluxBar_" .. tostring(sx), Vector3.new(0.12, 0.14, 2.4), Palette.Styles.AmberSignal.Color, Enum.Material.Neon, CFrame.new(sx * 1.24, 0.65, 0))
		end
		addPreviewPart("MagnetFrontFluxCore", Vector3.new(2.1, 0.16, 0.20), Palette.Styles.AmberSignal.Color, Enum.Material.Neon, CFrame.new(0, 0.65, -1.2))
	end

	return model
end

-- Creates particle emitters used for Nitro, Drift Tire Smoke, and Low-Health Engine Damage
local function attachVehicleVFX(chassis: BasePart, cfg: VehicleArchetypeConfig, scale: number)
	local halfL = cfg.Size.Z * 0.5 * scale
	local halfW = cfg.Size.X * 0.5 * scale

	local engineAttachment = Instance.new("Attachment")
	engineAttachment.Name = "EngineVFXAttachment"
	engineAttachment.Position = Vector3.new(0, cfg.Size.Y * 0.45 * scale, -halfL * 0.62)
	engineAttachment.Parent = chassis

	local damageSmoke = Instance.new("ParticleEmitter")
	damageSmoke.Name = "DamageSmoke"
	damageSmoke.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(90, 90, 95)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(30, 30, 35)),
	})
	damageSmoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.2),
		NumberSequenceKeypoint.new(1, 4.5),
	})
	damageSmoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	damageSmoke.Lifetime = NumberRange.new(1.0, 1.8)
	damageSmoke.Rate = 28
	damageSmoke.Speed = NumberRange.new(4, 9)
	damageSmoke.SpreadAngle = Vector2.new(25, 25)
	damageSmoke.Enabled = false
	damageSmoke.Parent = engineAttachment

	local damageFire = Instance.new("ParticleEmitter")
	damageFire.Name = "DamageFire"
	damageFire.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(240, 210, 80)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(230, 90, 20)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(115, 22, 12)),
	})
	damageFire.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.0),
		NumberSequenceKeypoint.new(1, 0.2),
	})
	damageFire.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.12),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	damageFire.LightEmission = 0.85
	damageFire.Lifetime = NumberRange.new(0.3, 0.6)
	damageFire.Rate = 34
	damageFire.Speed = NumberRange.new(5, 10)
	damageFire.SpreadAngle = Vector2.new(18, 18)
	damageFire.Enabled = false
	damageFire.Parent = engineAttachment

	for _, sx in ipairs({ -1, 1 }) do
		local exhaustAtt = Instance.new("Attachment")
		exhaustAtt.Name = if sx < 0 then "ExhaustAttachmentL" else "ExhaustAttachmentR"
		exhaustAtt.Position = Vector3.new(sx * (halfW * 0.50), -cfg.Size.Y * 0.26 * scale, halfL + 0.3 * scale)
		exhaustAtt.Parent = chassis

		local nitroFlame = Instance.new("ParticleEmitter")
		nitroFlame.Name = "NitroFlame"
		nitroFlame.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(115, 198, 232)),
			ColorSequenceKeypoint.new(0.4, Color3.fromRGB(48, 118, 224)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(232, 92, 26)),
		})
		nitroFlame.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.88),
			NumberSequenceKeypoint.new(0.5, 1.25),
			NumberSequenceKeypoint.new(1, 0.1),
		})
		nitroFlame.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.10),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		nitroFlame.LightEmission = 0.85
		nitroFlame.Lifetime = NumberRange.new(0.12, 0.24)
		nitroFlame.Rate = 62
		nitroFlame.Speed = NumberRange.new(22, 36)
		nitroFlame.EmissionDirection = Enum.NormalId.Back
		nitroFlame.SpreadAngle = Vector2.new(8, 8)
		nitroFlame.Enabled = false
		nitroFlame.Parent = exhaustAtt
	end

	for _, sx in ipairs({ -1, 1 }) do
		local trackX = cfg.TrackOffsetX * scale
		local wbZ = cfg.WheelbaseOffsetZ * scale
		local dropY = -cfg.HoverHeight * scale

		local tireAtt = Instance.new("Attachment")
		tireAtt.Name = if sx < 0 then "DriftAttachmentL" else "DriftAttachmentR"
		tireAtt.Position = Vector3.new(sx * trackX, dropY + 0.25 * scale, wbZ)
		tireAtt.Parent = chassis

		local trailAtt0 = Instance.new("Attachment")
		trailAtt0.Name = if sx < 0 then "SkidAttL0" else "SkidAttR0"
		trailAtt0.Position = Vector3.new(sx * trackX - 0.35 * scale, dropY + 0.12 * scale, wbZ)
		trailAtt0.Parent = chassis

		local trailAtt1 = Instance.new("Attachment")
		trailAtt1.Name = if sx < 0 then "SkidAttL1" else "SkidAttR1"
		trailAtt1.Position = Vector3.new(sx * trackX + 0.35 * scale, dropY + 0.12 * scale, wbZ)
		trailAtt1.Parent = chassis

		local skidTrail = Instance.new("Trail")
		skidTrail.Name = if sx < 0 then "SkidTrailL" else "SkidTrailR"
		skidTrail.Attachment0 = trailAtt0
		skidTrail.Attachment1 = trailAtt1
		skidTrail.Color = ColorSequence.new(Color3.fromRGB(20, 20, 24))
		skidTrail.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.25),
			NumberSequenceKeypoint.new(0.8, 0.65),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		skidTrail.Lifetime = 2.2
		skidTrail.MinLength = 0.2
		skidTrail.FaceCamera = false
		skidTrail.Enabled = false
		skidTrail.Parent = chassis

		local driftSmoke = Instance.new("ParticleEmitter")
		driftSmoke.Name = "DriftSmoke"
		driftSmoke.Color = ColorSequence.new(Color3.fromRGB(224, 228, 234))
		driftSmoke.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.8),
			NumberSequenceKeypoint.new(1, 3.2),
		})
		driftSmoke.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.35),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		driftSmoke.Lifetime = NumberRange.new(0.45, 0.85)
		driftSmoke.Rate = 45
		driftSmoke.Speed = NumberRange.new(3, 8)
		driftSmoke.SpreadAngle = Vector2.new(35, 20)
		driftSmoke.Enabled = false
		driftSmoke.Parent = tireAtt
	end
end

--------------------------------------------------------------------------------
-- BODY KIT HELPERS (all styled strictly via MaterialPalette -- clean metallic finishes!)
--------------------------------------------------------------------------------
local function safeMaterial(name: string, fallback: Enum.Material): Enum.Material
	local ok, item = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	if ok and typeof(item) == "EnumItem" then
		return item :: Enum.Material
	end
	return fallback
end

local MAT_LEATHER = safeMaterial("Leather", Enum.Material.Fabric)
local MAT_RUBBER = safeMaterial("Rubber", Enum.Material.SmoothPlastic)
local INTERIOR_COLOR = Color3.fromRGB(28, 31, 38)
local SIGNAL_COLOR = Palette.Styles.AmberSignal.Color
local GUNMETAL_TRIM_COLOR = Color3.fromRGB(42, 46, 54)
local TIRE_RUBBER_COLOR = Color3.fromRGB(36, 39, 44)
local FASCIA_RECESS_COLOR = Color3.fromRGB(30, 34, 42)
local WHEEL_WELL_COLOR = Color3.fromRGB(34, 38, 46)

-- Richer metallic clearcoat finish across all playable & prop vehicles
local function applyClearcoatFinish(part: BasePart, color: Color3, finish: string?): BasePart
	Palette.applyVehicleFinish(part, color, finish)
	local f = string.lower(tostring(finish or "Metallic"))
	if f == "metallic" or f == "metal" then
		part.Material = Enum.Material.Metal
		part.Reflectance = 0.28
	elseif f == "mattearmor" or f == "matte_armor" or f == "matte" or f == "satin" then
		part.Material = Enum.Material.Metal
		part.Reflectance = 0.08
	elseif f == "neontrim" or f == "neon_trim" or f == "neon" then
		part.Material = Enum.Material.Metal
		part.Reflectance = 0.24
	else
		part.Material = Enum.Material.Metal
		part.Reflectance = 0.22
	end
	return part
end

-- Clean brushed gunmetal trim (avoids flat near-black crush under overcast dusk sky)
local function applyGunmetalTrim(part: BasePart): BasePart
	part.Material = Enum.Material.Metal
	part.Color = GUNMETAL_TRIM_COLOR
	part.Reflectance = 0.12
	return part
end

-- Lifted charcoal tire rubber so sidewalls and monster treads read clearly under overcast sky
local function applyLiftedTire(part: BasePart, toneOffset: number?): BasePart
	local d = toneOffset or 0
	part.Material = MAT_RUBBER
	part.Color = Color3.fromRGB(
		math.clamp(36 + d, 24, 72),
		math.clamp(39 + d, 26, 76),
		math.clamp(44 + d, 30, 84)
	)
	part.Reflectance = 0.02
	return part
end

local function applyFasciaRecessLifted(part: BasePart): BasePart
	part.Material = Enum.Material.Metal
	part.Color = FASCIA_RECESS_COLOR
	part.Reflectance = 0.05
	part.CastShadow = false
	return part
end

local function applyWheelWellLifted(part: BasePart): BasePart
	part.Material = Enum.Material.Metal
	part.Color = WHEEL_WELL_COLOR
	part.Reflectance = 0.03
	part.CastShadow = false
	return part
end

-- Prevent ultra-dark trim colors from crushing to pure black silhouettes
local function liftDarkColor(color: Color3, minRGB: number): Color3
	local floor = minRGB / 255
	return Color3.new(
		math.max(color.R, floor),
		math.max(color.G, floor),
		math.max(color.B, floor)
	)
end

type KitExtra = {
	Shape: Enum.PartType?,
	Transparency: number?,
	Reflectance: number?,
	CastShadow: boolean?,
	Parent: Instance?,
}

type BodyKit = {
	Model: Model,
	Chassis: BasePart,
	Scale: number,
	Finish: string,
	RimIndex: number,
	PartCount: number,
}

local function kitAdd(
	kit: BodyKit,
	className: string,
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	offset: CFrame,
	extra: KitExtra?
): BasePart
	local ex: KitExtra = extra or {}
	local part = Instance.new(className) :: BasePart
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = material
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CanCollide = false
	part.Massless = true
	part.Transparency = ex.Transparency or 0
	part.Reflectance = ex.Reflectance or 0
	if ex.CastShadow ~= nil then
		part.CastShadow = ex.CastShadow
	end
	if ex.Shape and part:IsA("Part") then
		part.Shape = ex.Shape
	end
	part.Parent = ex.Parent or kit.Model
	kit.PartCount += 1
	placeAndWeld(kit.Chassis, part, offset)
	return part
end

local function paint(kit: BodyKit, name: string, size: Vector3, offset: CFrame, color: Color3): BasePart
	local part = kitAdd(kit, "Part", name, size, color, Enum.Material.Metal, offset)
	applyClearcoatFinish(part, color, kit.Finish)
	part:SetAttribute("BodyPaint", true)
	return part
end

local function paintWedge(kit: BodyKit, name: string, size: Vector3, offset: CFrame, color: Color3): BasePart
	local part = kitAdd(kit, "WedgePart", name, size, color, Enum.Material.Metal, offset)
	applyClearcoatFinish(part, color, kit.Finish)
	part:SetAttribute("BodyPaint", true)
	return part
end

local function secondaryPaint(kit: BodyKit, name: string, size: Vector3, offset: CFrame, color: Color3, isWedge: boolean?): BasePart
	local lifted = liftDarkColor(color, 40)
	local part = kitAdd(kit, if isWedge then "WedgePart" else "Part", name, size, lifted, Enum.Material.Metal, offset)
	part.Color = Palette.realisticPaint(lifted)
	part.Material = Enum.Material.Metal
	part.Reflectance = 0.14
	return part
end

local function trim(kit: BodyKit, name: string, size: Vector3, offset: CFrame, color: Color3?, material: Enum.Material?): BasePart
	local part = kitAdd(kit, "Part", name, size, color or GUNMETAL_TRIM_COLOR, material or Enum.Material.Metal, offset)
	if color == nil and material == nil then
		applyGunmetalTrim(part)
	else
		local baseCol = if color then liftDarkColor(Palette.desaturate(color, 0.12), 40) else GUNMETAL_TRIM_COLOR
		part.Color = baseCol
		part.Material = material or Enum.Material.Metal
		part.Reflectance = if part.Material == Enum.Material.SmoothPlastic then 0.06 else 0.12
	end
	return part
end

local function trimWedge(kit: BodyKit, name: string, size: Vector3, offset: CFrame, color: Color3?, material: Enum.Material?): BasePart
	local part = kitAdd(kit, "WedgePart", name, size, color or GUNMETAL_TRIM_COLOR, material or Enum.Material.Metal, offset)
	if color == nil and material == nil then
		applyGunmetalTrim(part)
	else
		local baseCol = if color then liftDarkColor(Palette.desaturate(color, 0.12), 40) else GUNMETAL_TRIM_COLOR
		part.Color = baseCol
		part.Material = material or Enum.Material.Metal
		part.Reflectance = if part.Material == Enum.Material.SmoothPlastic then 0.06 else 0.12
	end
	return part
end

local function chrome(kit: BodyKit, name: string, size: Vector3, offset: CFrame, shape: Enum.PartType?): BasePart
	local part = kitAdd(kit, "Part", name, size, Palette.Styles.Chrome.Color, Palette.Styles.Chrome.Material, offset, { Shape = shape })
	Palette.applyChrome(part)
	return part
end

local function glass(kit: BodyKit, name: string, size: Vector3, offset: CFrame, isWedge: boolean?): BasePart
	local part = kitAdd(kit, if isWedge then "WedgePart" else "Part", name, size, Palette.Styles.CarGlass.Color, Palette.Styles.CarGlass.Material, offset)
	Palette.applyCarGlass(part)
	return part
end

local function neon(kit: BodyKit, name: string, size: Vector3, offset: CFrame, color: Color3, shape: Enum.PartType?): BasePart
	return kitAdd(kit, "Part", name, size, color, Enum.Material.Neon, offset, { Shape = shape })
end

local function addPointLight(parent: BasePart, color: Color3, range: number, brightness: number): PointLight
	local light = Instance.new("PointLight")
	light.Name = "GlowLight"
	light.Color = color
	light.Range = range
	light.Brightness = brightness
	light.Shadows = false
	light.Parent = parent
	return light
end

-- Resting physics collider welded at exact wheel contact elevation (active while unoccupied, disabled while driven)
local function buildWheelCollider(
	kit: BodyKit,
	suffix: string,
	x: number,
	y: number,
	z: number,
	wheelDiameter: number,
	wheelWidth: number
): Part
	local col = makePart(
		"WheelCollider_" .. suffix,
		Vector3.new(wheelWidth, wheelDiameter, wheelDiameter),
		Palette.Colors.DarkSteel,
		Enum.Material.SmoothPlastic,
		kit.Model,
		true,
		true,
		1,
		Enum.PartType.Cylinder
	)
	col.CastShadow = false
	col.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0.85, 0.05, 100, 100)
	col:SetAttribute("IsWheelCollider", true)
	placeAndWeld(kit.Chassis, col, CFrame.new(x, y, z))
	kit.PartCount += 1
	return col
end

-- Matte dark inner wheel-well housing liner (clean SmoothPlastic / Metal)
local function buildWheelWellLiner(
	kit: BodyKit,
	suffix: string,
	sx: number,
	wheelX: number,
	wheelY: number,
	wheelZ: number,
	wheelR: number,
	wheelWidth: number,
	archTopY: number,
	archLen: number,
	bodyWidth: number,
	bodyBottomY: number
)
	local s = kit.Scale
	local innerX = sx * math.max(0.5 * s, math.abs(wheelX) - wheelWidth * 0.50)
	local outerX = sx * (bodyWidth * 0.48)
	local wellDepthX = math.max(0.28 * s, math.abs(outerX - innerX) + 0.16 * s)
	local wellMidX = (innerX + outerX) * 0.5
	local wellBottomY = math.max(wheelY - wheelR * 0.18, bodyBottomY)
	local wellH = math.max(0.45 * s, (archTopY + 0.10 * s) - wellBottomY)

	local backWall = kitAdd(
		kit,
		"Part",
		"WheelWellBack_" .. suffix,
		Vector3.new(0.20 * s, wellH, archLen + 0.32 * s),
		WHEEL_WELL_COLOR,
		Enum.Material.Metal,
		CFrame.new(innerX, wellBottomY + wellH * 0.5, wheelZ),
		{ CastShadow = false }
	)
	applyWheelWellLifted(backWall)

	local ceiling = kitAdd(
		kit,
		"Part",
		"WheelWellCeiling_" .. suffix,
		Vector3.new(wellDepthX, 0.16 * s, archLen + 0.22 * s),
		WHEEL_WELL_COLOR,
		Enum.Material.Metal,
		CFrame.new(wellMidX, archTopY + 0.03 * s, wheelZ),
		{ CastShadow = false }
	)
	applyWheelWellLifted(ceiling)

	for _, sz in ipairs({ -1, 1 }) do
		local guard = kitAdd(
			kit,
			"Part",
			string.format("WheelWellGuard_%s_%s", suffix, if sz < 0 then "F" else "R"),
			Vector3.new(wellDepthX, wellH * 0.84, 0.18 * s),
			WHEEL_WELL_COLOR,
			Enum.Material.Metal,
			CFrame.new(wellMidX, wellBottomY + wellH * 0.44, wheelZ + sz * (archLen * 0.5 + 0.05 * s))
				* CFrame.Angles(math.rad(-sz * 12), 0, 0),
			{ CastShadow = false }
		)
		applyWheelWellLifted(guard)
	end
end

-- 3D Sculpted Open-Face Tire & Concave Multi-Spoke Alloy / Beadlock Wheel:
-- Stepped lifted charcoal rubber sidewalls, outer alloy rim hoop framing a dark recessed barrel,
-- clearly visible brushed brake rotor & caliper, 6 concave star spokes, chrome center lug hub,
-- plus 6 beadlock bolts on deep-tread MonsterTruck / DumpTruck wheels!
-- Axial layout is strictly layered outward from sidewallBulge so zero discs bury spokes or hubs.
local function buildWheel(
	kit: BodyKit,
	name: string,
	suffix: string,
	x: number,
	y: number,
	z: number,
	isFront: boolean,
	side: number,
	wheelDiameter: number,
	wheelWidth: number,
	addCollider: boolean,
	deepTreadLugs: boolean?
)
	local s = kit.Scale
	local isHeavy = deepTreadLugs == true
		or (kit.Model.Name == "SUV" or kit.Model.Name == "Pickup" or kit.Model.Name == "Van" or kit.Model.Name == "SemiTruck" or kit.Model.Name == "WreckerCrane")

	-- Core contact tread cylinder (keeps exact wheelDiameter in Y/Z for client suspension & +-0.05 clearance)
	local tire = kitAdd(
		kit,
		"Part",
		name,
		Vector3.new(wheelWidth * 0.80, wheelDiameter, wheelDiameter),
		TIRE_RUBBER_COLOR,
		MAT_RUBBER,
		CFrame.new(x, y, z),
		{ Shape = Enum.PartType.Cylinder }
	)
	applyLiftedTire(tire, 0)
	tire:SetAttribute("IsFrontWheel", isFront)
	tire:SetAttribute("BaseX", x)
	tire:SetAttribute("BaseY", y)
	tire:SetAttribute("BaseZ", z)
	local weld = tire:FindFirstChild(name .. "_Weld") :: Weld?
	if weld then
		weld.Name = "WheelWeld"
	end

	-- Stepped rounded tire sidewall shoulders (strictly behind rim outer face so nothing occludes spokes/hub!)
	local sidewallMid = makePart(
		name .. "_TireSidewallMid",
		Vector3.new(wheelWidth * 0.86, wheelDiameter * 0.93, wheelDiameter * 0.93),
		TIRE_RUBBER_COLOR,
		MAT_RUBBER,
		kit.Model,
		false,
		true,
		0,
		Enum.PartType.Cylinder
	)
	applyLiftedTire(sidewallMid, 6)
	sidewallMid.CastShadow = false
	placeAndWeld(tire, sidewallMid, CFrame.identity)

	local sidewallBulge = makePart(
		name .. "_TireSidewallBulge",
		Vector3.new(wheelWidth * 0.89, wheelDiameter * 0.83, wheelDiameter * 0.83),
		TIRE_RUBBER_COLOR,
		MAT_RUBBER,
		kit.Model,
		false,
		true,
		0,
		Enum.PartType.Cylinder
	)
	applyLiftedTire(sidewallBulge, 11)
	sidewallBulge.CastShadow = false
	placeAndWeld(tire, sidewallBulge, CFrame.identity)

	-- Sculpted 3D deep-tread chevron lugs on MonsterTruck & DumpTruck quarry tires
	if deepTreadLugs then
		for lugIdx = 0, 5 do
			local lugBar = makePart(
				string.format("%s_TreadLug_%d", name, lugIdx + 1),
				Vector3.new(wheelWidth * 0.86, wheelDiameter * 1.03, wheelDiameter * 0.12),
				TIRE_RUBBER_COLOR,
				MAT_RUBBER,
				kit.Model,
				false,
				true
			)
			applyLiftedTire(lugBar, -2)
			lugBar.CastShadow = false
			placeAndWeld(tire, lugBar, CFrame.Angles(math.rad(lugIdx * 30), 0, 0))
		end
		kit.PartCount += 6
	end

	local rimDia = if deepTreadLugs then wheelDiameter * 0.56 else wheelDiameter * 0.67
	-- Outer face targets (fractions of wheelWidth) prevent ANY solid disc from hiding spokes, rotor, or caliper:
	--   sidewallBulge <= 0.445w < rim hoop (0.460w) < dark barrel (0.472w) < rotor (0.484w) < caliper (0.498w) < spokes/hub (0.506w+)
	local rimFaceW = wheelWidth * 0.06
	local rim = makePart(
		name .. "_Rim",
		Vector3.new(rimFaceW, rimDia * 1.02, rimDia * 1.02),
		Palette.Styles.Rim.Color,
		Palette.Styles.Rim.Material,
		kit.Model,
		false,
		true,
		0,
		Enum.PartType.Cylinder
	)
	Palette.applyRimStyle(rim, kit.RimIndex)
	rim:SetAttribute("VehicleRim", true)
	rim.CastShadow = false
	placeAndWeld(tire, rim, CFrame.new(side * (wheelWidth * 0.430), 0, 0))

	-- Dark recessed inner barrel backing (smaller diameter than rim hoop -> creates bright outer machined lip ring!)
	local innerBarrel = makePart(
		name .. "_RimBarrel",
		Vector3.new(wheelWidth * 0.04, rimDia * 0.84, rimDia * 0.84),
		Color3.fromRGB(28, 32, 40),
		Enum.Material.Metal,
		kit.Model,
		false,
		true,
		0,
		Enum.PartType.Cylinder
	)
	innerBarrel.Reflectance = 0.08
	innerBarrel.CastShadow = false
	placeAndWeld(tire, innerBarrel, CFrame.new(side * (wheelWidth * 0.452), 0, 0))

	-- Brushed steel brake rotor & anodized caliper (welded to Chassis so they stay stationary while wheel spins!)
	local rotorColor = Color3.fromRGB(156, 164, 176)
	kitAdd(
		kit,
		"Part",
		name .. "_BrakeDisc",
		Vector3.new(wheelWidth * 0.024, rimDia * 0.68, rimDia * 0.68),
		rotorColor,
		Enum.Material.Metal,
		CFrame.new(x + side * (wheelWidth * 0.472), y, z),
		{ Shape = Enum.PartType.Cylinder, Reflectance = 0.24, CastShadow = false }
	)

	local caliperColor = if isHeavy then Color3.fromRGB(204, 148, 38) else Color3.fromRGB(196, 40, 44)
	kitAdd(
		kit,
		"Part",
		name .. "_BrakeCaliper",
		Vector3.new(wheelWidth * 0.036, wheelDiameter * 0.16, wheelDiameter * 0.11),
		caliperColor,
		Enum.Material.Metal,
		CFrame.new(
			x + side * (wheelWidth * 0.482),
			y + rimDia * 0.18,
			z + (if isFront then rimDia * 0.20 else -rimDia * 0.20)
		),
		{ Reflectance = 0.18, CastShadow = false }
	)

	-- 6 individual concave star spokes clearly proud of the dark barrel & brake assembly
	local spokeLen = rimDia * 0.42
	local spokeWidth = if isHeavy then (rimDia * 0.145) else (rimDia * 0.105)
	local spokeThick = math.max(0.065 * s, wheelWidth * 0.055)
	local dishRad = math.rad(-side * 7)
	for k = 0, 5 do
		local spoke = makePart(
			string.format("%s_Spoke_%d", name, k + 1),
			Vector3.new(spokeThick, spokeLen, spokeWidth),
			Palette.Styles.Rim.Color,
			Palette.Styles.Rim.Material,
			kit.Model,
			false,
			true
		)
		Palette.applyRimStyle(spoke, kit.RimIndex)
		spoke:SetAttribute("VehicleSpoke", true)
		spoke.CastShadow = false
		placeAndWeld(
			tire,
			spoke,
			CFrame.Angles(math.rad(k * 60), 0, 0)
				* CFrame.new(side * (wheelWidth * 0.506), rimDia * 0.24, 0)
				* CFrame.Angles(0, 0, dishRad)
		)
	end

	-- Protruding machined chrome center lug hub cap
	local hub = makePart(
		name .. "_Hub",
		Vector3.new(math.max(0.10 * s, wheelWidth * 0.065), rimDia * 0.28, rimDia * 0.28),
		Palette.Styles.Chrome.Color,
		Palette.Styles.Chrome.Material,
		kit.Model,
		false,
		true,
		0,
		Enum.PartType.Cylinder
	)
	Palette.applyChrome(hub)
	hub.CastShadow = false
	placeAndWeld(tire, hub, CFrame.new(side * (wheelWidth * 0.514), 0, 0))

	-- Heavy beadlock rim bolts on Glacier XL Monster & Quarry Titan DumpTruck
	if deepTreadLugs then
		for bIdx = 0, 5 do
			local bolt = makePart(
				string.format("%s_BeadlockBolt_%d", name, bIdx + 1),
				Vector3.new(0.07 * s, rimDia * 0.065, rimDia * 0.065),
				Palette.Styles.Chrome.Color,
				Palette.Styles.Chrome.Material,
				kit.Model,
				false,
				true,
				0,
				Enum.PartType.Cylinder
			)
			Palette.applyChrome(bolt)
			bolt.CastShadow = false
			placeAndWeld(
				tire,
				bolt,
				CFrame.Angles(math.rad(bIdx * 60 + 30), 0, 0)
					* CFrame.new(side * (wheelWidth * 0.484), rimDia * 0.465, 0)
			)
		end
		kit.PartCount += 6
	end

	kit.PartCount += 11
	if addCollider then
		buildWheelCollider(kit, suffix, x, y, z, wheelDiameter, wheelWidth)
	end
end

-- Clean Machined Dark-Gunmetal Caterpillar Track Assemblies (Bulldozer, GoldenDozer & ApexLeviathan)
local function buildTrackedAssemblies(
	kit: BodyKit,
	trackX: number,
	wheelY: number,
	wbZ: number,
	wheelR: number,
	trackWidth: number,
	accentColor: Color3,
	isFuturisticStealth: boolean?
)
	local s = kit.Scale
	local drumDia = wheelR * 2
	local spanZ = wbZ * 2
	local topRunY = wheelY + wheelR - 0.10 * s
	local botRunY = wheelY - wheelR + 0.10 * s
	local beltThick = 0.22 * s

	for _, sx in ipairs({ -1, 1 }) do
		local sideTag = if sx < 0 then "L" else "R"
		local cx = sx * trackX

		-- 1. Front Idler Drum (WheelFL / WheelFR, IsFrontWheel = false so tracks never yaw sideways!)
		local frontName = "WheelF" .. sideTag
		local idler = kitAdd(
			kit,
			"Part",
			frontName,
			Vector3.new(trackWidth * 0.90, drumDia * 0.92, drumDia * 0.92),
			Palette.Styles.TrackSteel.Color,
			Palette.Styles.TrackSteel.Material,
			CFrame.new(cx, wheelY, -wbZ),
			{ Shape = Enum.PartType.Cylinder }
		)
		Palette.applyTrackSteel(idler)
		idler.Color = Color3.fromRGB(52, 57, 66)
		idler.Reflectance = 0.12
		idler:SetAttribute("IsFrontWheel", false)
		idler:SetAttribute("BaseX", cx)
		idler:SetAttribute("BaseY", wheelY)
		idler:SetAttribute("BaseZ", -wbZ)
		local idlerWeld = idler:FindFirstChild(frontName .. "_Weld") :: Weld?
		if idlerWeld then
			idlerWeld.Name = "WheelWeld"
		end

		local idlerFlange = makePart(
			frontName .. "_Rim",
			Vector3.new(trackWidth * 0.98, drumDia * 0.62, drumDia * 0.62),
			Palette.Styles.Rim.Color,
			Palette.Styles.Rim.Material,
			kit.Model,
			false,
			true,
			0,
			Enum.PartType.Cylinder
		)
		Palette.applyRimStyle(idlerFlange, kit.RimIndex)
		idlerFlange:SetAttribute("VehicleRim", true)
		placeAndWeld(idler, idlerFlange, CFrame.identity)

		-- 2. Rear Toothed Drive Sprocket (WheelRL / WheelRR -- spins smoothly inline!)
		local rearName = "WheelR" .. sideTag
		local sprocket = kitAdd(
			kit,
			"Part",
			rearName,
			Vector3.new(trackWidth * 0.90, drumDia * 0.94, drumDia * 0.94),
			Palette.Styles.TrackSteel.Color,
			Palette.Styles.TrackSteel.Material,
			CFrame.new(cx, wheelY, wbZ),
			{ Shape = Enum.PartType.Cylinder }
		)
		Palette.applyTrackSteel(sprocket)
		sprocket.Color = Color3.fromRGB(52, 57, 66)
		sprocket.Reflectance = 0.12
		sprocket:SetAttribute("IsFrontWheel", false)
		sprocket:SetAttribute("BaseX", cx)
		sprocket:SetAttribute("BaseY", wheelY)
		sprocket:SetAttribute("BaseZ", wbZ)
		local sprocketWeld = sprocket:FindFirstChild(rearName .. "_Weld") :: Weld?
		if sprocketWeld then
			sprocketWeld.Name = "WheelWeld"
		end

		local driveHub = makePart(
			rearName .. "_FinalDriveHub",
			Vector3.new(trackWidth + 0.22 * s, drumDia * 0.56, drumDia * 0.56),
			accentColor,
			Enum.Material.Metal,
			kit.Model,
			false,
			true,
			0,
			Enum.PartType.Cylinder
		)
		Palette.applyRimStyle(driveHub, kit.RimIndex)
		driveHub:SetAttribute("VehicleRim", true)
		placeAndWeld(sprocket, driveHub, CFrame.identity)

		for tIdx = 0, 3 do
			local toothBar = makePart(
				string.format("%s_SprocketTeeth_%d", rearName, tIdx + 1),
				Vector3.new(trackWidth * 0.96, drumDia * 1.02, 0.22 * s),
				Palette.Styles.TrackGrouser.Color,
				Palette.Styles.TrackGrouser.Material,
				kit.Model,
				false,
				true
			)
			Palette.applyTrackGrouser(toothBar)
			placeAndWeld(sprocket, toothBar, CFrame.Angles(math.rad(tIdx * 45), 0, 0))
		end
		kit.PartCount += 6

		-- 3. Machined Gunmetal Bogie Frame, Hydraulic Tensioner & Road/Carrier Rollers
		local bogieFrame = trim(
			kit,
			"TrackBogieFrame_" .. sideTag,
			Vector3.new(trackWidth * 0.64, wheelR * 0.72, spanZ * 0.94),
			CFrame.new(cx, wheelY - wheelR * 0.08, 0)
		)
		Palette.applyUndercarriage(bogieFrame)

		chrome(
			kit,
			"TrackRecoilCylinder_" .. sideTag,
			Vector3.new(spanZ * 0.38, 0.36 * s, 0.36 * s),
			CFrame.new(cx + sx * (trackWidth * 0.22), wheelY + wheelR * 0.14, -wbZ * 0.32) * CFrame.Angles(0, math.rad(90), 0),
			Enum.PartType.Cylinder
		)

		for rIdx = 1, 4 do
			local rz = -wbZ * 0.66 + (rIdx - 1) * (wbZ * 1.32 / 3)
			local roller = kitAdd(
				kit,
				"Part",
				string.format("TrackRoadRoller_%s_%d", sideTag, rIdx),
				Vector3.new(trackWidth * 0.88, wheelR * 0.72, wheelR * 0.72),
				Palette.Colors.DarkSteel,
				Enum.Material.Metal,
				CFrame.new(cx, wheelY - wheelR * 0.56, rz),
				{ Shape = Enum.PartType.Cylinder }
			)
			Palette.applyDarkSteel(roller)
		end

		for cIdx = 1, 2 do
			local cz = if cIdx == 1 then -wbZ * 0.36 else wbZ * 0.36
			local carrier = kitAdd(
				kit,
				"Part",
				string.format("TrackCarrierRoller_%s_%d", sideTag, cIdx),
				Vector3.new(trackWidth * 0.76, wheelR * 0.46, wheelR * 0.46),
				Palette.Colors.DarkSteel,
				Enum.Material.Metal,
				CFrame.new(cx, wheelY + wheelR * 0.54, cz),
				{ Shape = Enum.PartType.Cylinder }
			)
			Palette.applyDarkSteel(carrier)
		end

		-- 4. Continuous Clean Gunmetal Steel Track Runs (`Enum.Material.Metal`, Reflectance = 0.08)
		local beltTop = kitAdd(
			kit,
			"Part",
			"TrackBeltTop_" .. sideTag,
			Vector3.new(trackWidth, beltThick, spanZ + 0.3 * s),
			Palette.Styles.TrackSteel.Color,
			Palette.Styles.TrackSteel.Material,
			CFrame.new(cx, topRunY, 0)
		)
		Palette.applyTrackSteel(beltTop)
		beltTop.Color = Color3.fromRGB(50, 55, 64)
		beltTop.Reflectance = 0.11

		local beltBottom = kitAdd(
			kit,
			"Part",
			"TrackBeltBottom_" .. sideTag,
			Vector3.new(trackWidth, beltThick, spanZ + 0.2 * s),
			Palette.Styles.TrackSteel.Color,
			Palette.Styles.TrackSteel.Material,
			CFrame.new(cx, botRunY, 0)
		)
		Palette.applyTrackSteel(beltBottom)
		beltBottom.Color = Color3.fromRGB(50, 55, 64)
		beltBottom.Reflectance = 0.11

		local wrapSegLen = wheelR * 1.12
		for _, endSign in ipairs({ -1, 1 }) do
			local endZ = endSign * wbZ
			for _, vSign in ipairs({ -1, 1 }) do
				local seg = kitAdd(
					kit,
					"Part",
					string.format("TrackBeltWrap_%s_%d_%d", sideTag, endSign, vSign),
					Vector3.new(trackWidth, beltThick, wrapSegLen),
					Palette.Styles.TrackSteel.Color,
					Palette.Styles.TrackSteel.Material,
					CFrame.new(cx, wheelY + vSign * (wheelR * 0.52), endZ + endSign * (wheelR * 0.62))
						* CFrame.Angles(math.rad(-endSign * vSign * 46), 0, 0)
				)
				Palette.applyTrackSteel(seg)
			end
			local endCap = kitAdd(
				kit,
				"Part",
				string.format("TrackBeltEnd_%s_%d", sideTag, endSign),
				Vector3.new(trackWidth, wheelR * 0.78, beltThick),
				Palette.Styles.TrackSteel.Color,
				Palette.Styles.TrackSteel.Material,
				CFrame.new(cx, wheelY, endZ + endSign * (wheelR - 0.04 * s))
			)
			Palette.applyTrackSteel(endCap)
		end

		-- 5. 3D DiamondPlate Steel Tread Grouser Cleats
		local grouserCount = 10
		for gIdx = 1, grouserCount do
			local gz = -wbZ + (gIdx - 1) * (spanZ / (grouserCount - 1))
			local gTop = kitAdd(
				kit,
				"Part",
				string.format("TrackGrouserTop_%s_%d", sideTag, gIdx),
				Vector3.new(trackWidth * 1.02, 0.14 * s, 0.28 * s),
				Palette.Styles.TrackGrouser.Color,
				Palette.Styles.TrackGrouser.Material,
				CFrame.new(cx, topRunY + 0.15 * s, gz),
				{ CastShadow = false }
			)
			Palette.applyTrackGrouser(gTop)
			gTop.Color = Color3.fromRGB(68, 74, 84)
			gTop.Reflectance = 0.12

			local gBot = kitAdd(
				kit,
				"Part",
				string.format("TrackGrouserBot_%s_%d", sideTag, gIdx),
				Vector3.new(trackWidth * 1.02, 0.13 * s, 0.28 * s),
				Palette.Styles.TrackGrouser.Color,
				Palette.Styles.TrackGrouser.Material,
				CFrame.new(cx, botRunY - 0.13 * s, gz),
				{ CastShadow = false }
			)
			Palette.applyTrackGrouser(gBot)
			gBot.Color = Color3.fromRGB(68, 74, 84)
			gBot.Reflectance = 0.12
		end
		for _, endSign in ipairs({ -1, 1 }) do
			for _, angDeg in ipairs({ -42, 0, 42 }) do
				local rad = math.rad(angDeg)
				local gy = wheelY + math.sin(rad) * (wheelR + 0.05 * s)
				local gz = endSign * wbZ + endSign * math.cos(rad) * (wheelR + 0.05 * s)
				local gEnd = kitAdd(
					kit,
					"Part",
					string.format("TrackGrouserArc_%s_%d_%d", sideTag, endSign, angDeg),
					Vector3.new(trackWidth * 1.02, 0.26 * s, 0.14 * s),
					Palette.Styles.TrackGrouser.Color,
					Palette.Styles.TrackGrouser.Material,
					CFrame.new(cx, gy, gz) * CFrame.Angles(math.rad(-endSign * angDeg), 0, 0),
					{ CastShadow = false }
				)
				Palette.applyTrackGrouser(gEnd)
			end
		end

		-- Sloped armored stealth track-pod side shroud on ApexLeviathan
		if isFuturisticStealth then
			local skirt = trim(
				kit,
				"LeviathanTrackSkirt_" .. sideTag,
				Vector3.new(0.24 * s, wheelR * 0.96, spanZ + wheelR * 1.2),
				CFrame.new(cx + sx * (trackWidth * 0.52 + 0.06 * s), wheelY + wheelR * 0.34, 0)
					* CFrame.Angles(0, 0, math.rad(-sx * 10))
			)
			Palette.applyCarbonSteel(skirt)
		end

		buildWheelCollider(kit, "F" .. sideTag, cx, wheelY, -wbZ, drumDia, trackWidth)
		buildWheelCollider(kit, "R" .. sideTag, cx, wheelY, wbZ, drumDia, trackWidth)
	end
end

-- Per-archetype silhouette geometry parameters
type BodyStyle = {
	Doors: number,
	Rake: number,
	RearRake: number,
	CabFrac: number,
	CabCenterFrac: number,
	HoodHFrac: number,
	CabHMinFrac: number,
	CabWFrac: number,
	SeatDrop: number,
	Rear: string,      -- "Hatch" | "Deck" | "Fastback" | "Wagon" | "Bed" | "VanBox" | "SemiDeck" | "DumpRear" | "Dozer" | "WreckerDeck" | "LeviathanRear"
	NoseStyle: string, -- "Wedge" | "Supercar" | "SemiNose" | "CabForward" | "StealthProw" | "Box"
	Flares: boolean,
}

local BODY_STYLES: { [string]: BodyStyle } = {
	Compact = { Doors = 2, Rake = 34, RearRake = 56, CabFrac = 0.42, CabCenterFrac = 0.05, HoodHFrac = 0.28, CabHMinFrac = 0.60, CabWFrac = 0.81, SeatDrop = 0.05, Rear = "Hatch", NoseStyle = "Wedge", Flares = true },
	Sedan = { Doors = 4, Rake = 31, RearRake = 30, CabFrac = 0.34, CabCenterFrac = -0.01, HoodHFrac = 0.27, CabHMinFrac = 0.59, CabWFrac = 0.81, SeatDrop = 0.06, Rear = "Deck", NoseStyle = "Wedge", Flares = true },
	Muscle = { Doors = 2, Rake = 29, RearRake = 23, CabFrac = 0.28, CabCenterFrac = 0.04, HoodHFrac = 0.29, CabHMinFrac = 0.58, CabWFrac = 0.80, SeatDrop = 0.24, Rear = "Fastback", NoseStyle = "Wedge", Flares = true },
	Rally = { Doors = 2, Rake = 33, RearRake = 46, CabFrac = 0.38, CabCenterFrac = 0.03, HoodHFrac = 0.28, CabHMinFrac = 0.60, CabWFrac = 0.81, SeatDrop = 0.10, Rear = "Hatch", NoseStyle = "Wedge", Flares = true },
	SUV = { Doors = 4, Rake = 42, RearRake = 68, CabFrac = 0.62, CabCenterFrac = 0.12, HoodHFrac = 0.24, CabHMinFrac = 0.70, CabWFrac = 0.86, SeatDrop = 0, Rear = "Wagon", NoseStyle = "Wedge", Flares = true },
	Pickup = { Doors = 4, Rake = 42, RearRake = 76, CabFrac = 0.26, CabCenterFrac = -0.14, HoodHFrac = 0.28, CabHMinFrac = 0.66, CabWFrac = 0.86, SeatDrop = 0, Rear = "Bed", NoseStyle = "Wedge", Flares = true },
	Sports = { Doors = 2, Rake = 22, RearRake = 19, CabFrac = 0.26, CabCenterFrac = 0.00, HoodHFrac = 0.22, CabHMinFrac = 0.56, CabWFrac = 0.76, SeatDrop = 0.28, Rear = "Fastback", NoseStyle = "Supercar", Flares = true },
	Van = { Doors = 2, Rake = 52, RearRake = 84, CabFrac = 0.24, CabCenterFrac = -0.24, HoodHFrac = 0.22, CabHMinFrac = 0.74, CabWFrac = 0.90, SeatDrop = 0, Rear = "VanBox", NoseStyle = "CabForward", Flares = true },
	MonsterTruck = { Doors = 2, Rake = 42, RearRake = 75, CabFrac = 0.25, CabCenterFrac = -0.14, HoodHFrac = 0.28, CabHMinFrac = 0.68, CabWFrac = 0.86, SeatDrop = 0, Rear = "Bed", NoseStyle = "Wedge", Flares = false },
	SemiTruck = { Doors = 2, Rake = 56, RearRake = 84, CabFrac = 0.22, CabCenterFrac = -0.06, HoodHFrac = 0.30, CabHMinFrac = 0.76, CabWFrac = 0.84, SeatDrop = 0, Rear = "SemiDeck", NoseStyle = "SemiNose", Flares = true },
	DumpTruck = { Doors = 2, Rake = 58, RearRake = 82, CabFrac = 0.20, CabCenterFrac = -0.27, HoodHFrac = 0.26, CabHMinFrac = 0.72, CabWFrac = 0.78, SeatDrop = 0, Rear = "DumpRear", NoseStyle = "CabForward", Flares = false },
	Bulldozer = { Doors = 2, Rake = 62, RearRake = 80, CabFrac = 0.30, CabCenterFrac = 0.08, HoodHFrac = 0.24, CabHMinFrac = 0.68, CabWFrac = 0.76, SeatDrop = 0, Rear = "Dozer", NoseStyle = "Box", Flares = false },
	WreckerCrane = { Doors = 2, Rake = 50, RearRake = 82, CabFrac = 0.22, CabCenterFrac = -0.20, HoodHFrac = 0.26, CabHMinFrac = 0.70, CabWFrac = 0.84, SeatDrop = 0, Rear = "WreckerDeck", NoseStyle = "Wedge", Flares = true },
	ApexLeviathan = { Doors = 2, Rake = 32, RearRake = 36, CabFrac = 0.26, CabCenterFrac = -0.06, HoodHFrac = 0.24, CabHMinFrac = 0.62, CabWFrac = 0.74, SeatDrop = 0.10, Rear = "LeviathanRear", NoseStyle = "StealthProw", Flares = false },
	CyberHover = { Doors = 2, Rake = 21, RearRake = 18, CabFrac = 0.28, CabCenterFrac = -0.02, HoodHFrac = 0.22, CabHMinFrac = 0.56, CabWFrac = 0.74, SeatDrop = 0.26, Rear = "Fastback", NoseStyle = "StealthProw", Flares = true },
	PhantomBuggy = { Doors = 2, Rake = 21, RearRake = 18, CabFrac = 0.26, CabCenterFrac = 0.00, HoodHFrac = 0.22, CabHMinFrac = 0.56, CabWFrac = 0.76, SeatDrop = 0.28, Rear = "Fastback", NoseStyle = "Supercar", Flares = true },
	GoldenDozer = { Doors = 2, Rake = 62, RearRake = 80, CabFrac = 0.30, CabCenterFrac = 0.08, HoodHFrac = 0.24, CabHMinFrac = 0.68, CabWFrac = 0.76, SeatDrop = 0, Rear = "Dozer", NoseStyle = "Box", Flares = false },
	AlienMechAPC = { Doors = 2, Rake = 48, RearRake = 78, CabFrac = 0.26, CabCenterFrac = -0.22, HoodHFrac = 0.22, CabHMinFrac = 0.72, CabWFrac = 0.86, SeatDrop = 0, Rear = "VanBox", NoseStyle = "StealthProw", Flares = true },
	ValkyrieBuggy = { Doors = 2, Rake = 36, RearRake = 48, CabFrac = 0.38, CabCenterFrac = 0.02, HoodHFrac = 0.26, CabHMinFrac = 0.64, CabWFrac = 0.82, SeatDrop = 0.06, Rear = "Hatch", NoseStyle = "Wedge", Flares = true },
	InterceptorAPC = { Doors = 2, Rake = 46, RearRake = 76, CabFrac = 0.26, CabCenterFrac = -0.22, HoodHFrac = 0.22, CabHMinFrac = 0.72, CabWFrac = 0.88, SeatDrop = 0, Rear = "VanBox", NoseStyle = "StealthProw", Flares = true },
	CryoHalftrack = { Doors = 2, Rake = 44, RearRake = 76, CabFrac = 0.26, CabCenterFrac = -0.16, HoodHFrac = 0.28, CabHMinFrac = 0.68, CabWFrac = 0.86, SeatDrop = 0, Rear = "Bed", NoseStyle = "Wedge", Flares = true },
	RailgunTank = { Doors = 2, Rake = 34, RearRake = 40, CabFrac = 0.28, CabCenterFrac = -0.04, HoodHFrac = 0.22, CabHMinFrac = 0.60, CabWFrac = 0.74, SeatDrop = 0.08, Rear = "LeviathanRear", NoseStyle = "StealthProw", Flares = false },
	NebulaHypercar = { Doors = 2, Rake = 20, RearRake = 17, CabFrac = 0.26, CabCenterFrac = 0.00, HoodHFrac = 0.20, CabHMinFrac = 0.54, CabWFrac = 0.75, SeatDrop = 0.30, Rear = "Fastback", NoseStyle = "Supercar", Flares = true },
	OverlordCrawler = { Doors = 2, Rake = 34, RearRake = 42, CabFrac = 0.28, CabCenterFrac = -0.08, HoodHFrac = 0.24, CabHMinFrac = 0.66, CabWFrac = 0.78, SeatDrop = 0.06, Rear = "LeviathanRear", NoseStyle = "StealthProw", Flares = false },
}

local function makePlateGui(plate: BasePart, text: string)
	local plateGui = Instance.new("SurfaceGui")
	plateGui.Name = "PlateGui"
	plateGui.Face = Enum.NormalId.Back
	plateGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	plateGui.PixelsPerStud = 48
	plateGui.LightInfluence = 0.4
	plateGui.Parent = plate

	local plateLabel = Instance.new("TextLabel")
	plateLabel.Size = UDim2.fromScale(1, 1)
	plateLabel.BackgroundTransparency = 1
	plateLabel.Text = text
	plateLabel.TextColor3 = Color3.fromRGB(20, 24, 32)
	plateLabel.Font = Enum.Font.GothamBlack
	plateLabel.TextScaled = true
	plateLabel.Parent = plateGui
end

--------------------------------------------------------------------------------
-- Validated 3D MeshPart Catalog Specs (`ReplicatedStorage.WODMeshTemplates`)
-- All 14 playable archetypes -> curved cloud 3D MeshParts (-Z forward, +Y up, centered).
-- When `WODMeshTemplates` is nil (headless CLI tests), falls back 100% to procedural kit!
--------------------------------------------------------------------------------
type PlayableMeshSpec = {
	TemplateName: string,
	TargetSize: Vector3,
	GroundLift: number,
	UseAlloyWheels: boolean,
	UseOffroadWheels: boolean?,
	FourWheelMesh: boolean?,
	NeutralTexture: boolean,
	DefaultTint: Color3?,
}

local PLAYABLE_MESH_SPECS: { [string]: PlayableMeshSpec } = {
	Compact = {
		TemplateName = "CarBody_Hatchback",
		TargetSize = Vector3.new(6.45, 4.65, 11.40),
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
	},
	Sedan = {
		TemplateName = "CarBody_Sedan",
		TargetSize = Vector3.new(7.45, 5.15, 14.40),
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
	},
	Muscle = {
		TemplateName = "CarBody_Muscle",
		TargetSize = Vector3.new(7.95, 5.45, 14.60),
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = true,
	},
	Rally = {
		TemplateName = "CarBody_Hatchback",
		TargetSize = Vector3.new(6.85, 4.90, 12.20),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = false,
	},
	SUV = {
		TemplateName = "CarBody_SUV",
		TargetSize = Vector3.new(8.15, 7.55, 14.80),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = false,
	},
	Pickup = {
		TemplateName = "CarBody_ArmoredPickupTruck",
		TargetSize = Vector3.new(8.05, 6.45, 15.20),
		GroundLift = 0.88,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		FourWheelMesh = true,
		NeutralTexture = false,
	},
	Sports = {
		TemplateName = "CarBody_Supercar",
		TargetSize = Vector3.new(8.15, 4.65, 14.90),
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
	},
	Van = {
		TemplateName = "CarBody_Van",
		TargetSize = Vector3.new(7.75, 7.60, 15.60),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
	},
	MonsterTruck = {
		TemplateName = "CarBody_MonsterTruck",
		TargetSize = Vector3.new(10.20, 9.60, 16.60),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = false,
	},
	SemiTruck = {
		TemplateName = "CarBody_HeavyTruck",
		TargetSize = Vector3.new(9.60, 10.40, 19.60),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
	},
	DumpTruck = {
		TemplateName = "CarBody_HeavyTruck",
		TargetSize = Vector3.new(10.80, 11.10, 19.40),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
	},
	Bulldozer = {
		TemplateName = "CarBody_Bulldozer",
		TargetSize = Vector3.new(9.80, 11.20, 17.20),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		NeutralTexture = false,
	},
	WreckerCrane = {
		TemplateName = "CarBody_HeavyTruck",
		TargetSize = Vector3.new(9.85, 10.60, 20.00),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
	},
	ApexLeviathan = {
		TemplateName = "CarBody_Bulldozer",
		TargetSize = Vector3.new(10.90, 12.00, 19.20),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		NeutralTexture = false,
		DefaultTint = Color3.fromRGB(66, 74, 90),
	},
	CyberHover = {
		TemplateName = "CarBody_CyberHoverInterceptor",
		TargetSize = Vector3.new(8.25, 4.75, 14.80),
		GroundLift = 0.32,
		UseAlloyWheels = false,
		NeutralTexture = false,
	},
	PhantomBuggy = {
		TemplateName = "CarBody_Supercar",
		TargetSize = Vector3.new(8.30, 4.70, 15.10),
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = true,
		DefaultTint = Color3.fromRGB(26, 30, 38),
	},
	GoldenDozer = {
		TemplateName = "CarBody_Bulldozer",
		TargetSize = Vector3.new(10.10, 11.35, 17.60),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		NeutralTexture = true,
		DefaultTint = Color3.fromRGB(238, 188, 56),
	},
	AlienMechAPC = {
		TemplateName = "CarBody_AlienMechAPC",
		TargetSize = Vector3.new(9.60, 8.60, 18.40),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = false,
	},
	ValkyrieBuggy = {
		TemplateName = "CarBody_ArmoredReconBuggy",
		TargetSize = Vector3.new(7.75, 5.45, 14.60),
		GroundLift = 0.24,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = false,
	},
	InterceptorAPC = {
		TemplateName = "CarBody_AlienMechAPC",
		TargetSize = Vector3.new(8.90, 7.70, 18.20),
		GroundLift = 0.12,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
		DefaultTint = Color3.fromRGB(54, 68, 84),
	},
	CryoHalftrack = {
		TemplateName = "CarBody_ArmoredPickupTruck",
		TargetSize = Vector3.new(8.35, 6.60, 17.80),
		GroundLift = 0.85,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		FourWheelMesh = true,
		NeutralTexture = true,
		DefaultTint = Color3.fromRGB(66, 118, 156),
	},
	RailgunTank = {
		TemplateName = "CarBody_Bulldozer",
		TargetSize = Vector3.new(10.30, 8.95, 19.20),
		GroundLift = 0.0,
		UseAlloyWheels = false,
		NeutralTexture = true,
		DefaultTint = Color3.fromRGB(46, 56, 72),
	},
	NebulaHypercar = {
		TemplateName = "CarBody_Supercar",
		TargetSize = Vector3.new(8.35, 4.55, 15.35),
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = true,
		DefaultTint = Color3.fromRGB(16, 22, 36),
	},
	OverlordCrawler = {
		TemplateName = "CarBody_AlienMechAPC",
		TargetSize = Vector3.new(11.40, 9.60, 22.40),
		GroundLift = 0.20,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
		DefaultTint = Color3.fromRGB(26, 22, 38),
	},
}

local function getWODMeshTemplates(): Instance?
	return ReplicatedStorage:FindFirstChild("WODMeshTemplates")
end

local function findWODMeshTemplate(templates: Instance?, templateName: string): BasePart?
	if not templates then
		return nil
	end
	local found = templates:FindFirstChild(templateName)
	if found and found:IsA("MeshPart") then
		return found
	end
	return nil
end

--------------------------------------------------------------------------------
-- Main Procedural & 3D MeshPart Vehicle Builder (All 14 Canonical Archetypes)
--------------------------------------------------------------------------------
function VehicleCatalog.BuildVehicle(vehicleType: string?, options: BuildOptions?): Model
	local opts: BuildOptions = options or {}
	local cfg = VehicleCatalog.GetConfig(vehicleType)
	local style: BodyStyle = BODY_STYLES[cfg.Id] or BODY_STYLES.Sedan

	local meshTemplates = getWODMeshTemplates()
	local meshSpec: PlayableMeshSpec? = PLAYABLE_MESH_SPECS[cfg.Id]
	local sculptedTemplate: BasePart? = if meshSpec then findWODMeshTemplate(meshTemplates, meshSpec.TemplateName) else nil
	local useSculptedMesh = (sculptedTemplate ~= nil and meshSpec ~= nil)

	local scale = math.clamp(opts.BulkScale or 1.0, 0.75, 2.0)
	local s = scale

	local isZeroBased = opts.IsZeroBasedUpgrades == true
	local engineTier = normalizeUpgradeVisualTier(opts.EngineLevel, isZeroBased)
	local armorTier = normalizeUpgradeVisualTier(opts.ArmorLevel, isZeroBased)
	local nitroTier = normalizeUpgradeVisualTier(opts.NitroLevel, isZeroBased)
	local plowTier = normalizeUpgradeVisualTier(opts.PlowLevel, isZeroBased)
	local magnetTier = normalizeUpgradeVisualTier(opts.MagnetLevel, isZeroBased)
	if opts.HasRamPlow and plowTier < 1 then
		plowTier = 1
	end
	if not useSculptedMesh then
		if cfg.HasBulldozerBlade and plowTier < 2 then
			plowTier = 2
		elseif (cfg.HasSemiRig or cfg.HasWreckerBoom or cfg.HasLeviathanArmor) and plowTier < 1 then
			plowTier = 1
		end
	end

	local paintIndex = tonumber(opts.PaintIndex)
	local primaryColor = if paintIndex and paintIndex >= 1
		then VehicleCatalog.GetPaintColor(paintIndex, opts.PrimaryColor or cfg.PrimaryColor)
		else (opts.PrimaryColor or cfg.PrimaryColor)
	local secondaryColor = opts.SecondaryColor or cfg.SecondaryColor
	local accentColor = opts.AccentColor or cfg.AccentColor
	local finish = normalizeFinishName(opts.Finish, cfg.DefaultFinish)
	local rimIndex = math.clamp(math.floor(tonumber(opts.RimIndex) or 1), 1, 6)
	local underglowIndex = math.clamp(math.floor(tonumber(opts.UnderglowIndex) or 0), 0, 5)

	local model = Instance.new("Model")
	model.Name = cfg.Id

	local chassisSize = cfg.Size * scale
	local w = chassisSize.X
	local h = chassisSize.Y
	local len = chassisSize.Z
	local halfH = h * 0.5
	local halfL = len * 0.5

	-- Key wheel & ground-clearance geometry
	local wheelR = cfg.WheelRadius * scale
	local wheelDiameter = wheelR * 2
	local wheelWidth = cfg.WheelWidth * scale
	local trackX = cfg.TrackOffsetX * scale
	local wbZ = cfg.WheelbaseOffsetZ * scale
	local wheelY = -(cfg.HoverHeight * scale) + wheelR - h * 0.15
	local tireBottomY = wheelY - wheelR
	local rideClearance = math.max(-tireBottomY + 0.05, halfH + 0.12)

	-- 1. Collision Chassis with real archetype Mass (950..10000) applied via PhysicalProperties density
	local targetMass = math.clamp(cfg.Mass * scale, 950, 10000)
	local chassisVolume = math.max(1, chassisSize.X * chassisSize.Y * chassisSize.Z)
	local chassisDensity = math.clamp(targetMass / chassisVolume, 0.1, 100.0)

	local chassis = makePart("Chassis", chassisSize, primaryColor, Enum.Material.SmoothPlastic, model, true, false, 1)
	chassis.CastShadow = false
	chassis.CustomPhysicalProperties = PhysicalProperties.new(chassisDensity, 0.35, 0.05, 1, 1)
	model.PrimaryPart = chassis

	local spawnCF = opts.CFrame or CFrame.new(0, rideClearance, 0)
	chassis.CFrame = spawnCF

	local kit: BodyKit = {
		Model = model,
		Chassis = chassis,
		Scale = scale,
		Finish = finish,
		RimIndex = rimIndex,
		PartCount = 1,
	}

	-- 2. Body lines & modern sleek beveled proportions
	local bodyBottomY = -halfH + 0.10 * s
	local archTopY = math.min(wheelY + wheelR + 0.20 * s, halfH - 0.20 * s)
	local archLen = wheelDiameter + 0.48 * s

	local hoodH = h * style.HoodHFrac
	local seatTopY = -halfH + 0.55 * s - style.SeatDrop * s
	local roofTopY = math.max(seatTopY + 3.45 * s, halfH + h * style.CabHMinFrac)
	local cabH = roofTopY - halfH
	local glassH = math.max(0.78 * s, cabH - hoodH)
	local glassY = roofTopY - glassH * 0.5
	local sillTopY = roofTopY - glassH
	local bandH = sillTopY - halfH

	local cabW = w * style.CabWFrac
	local cabLen = len * style.CabFrac
	local cabCenterZ = len * style.CabCenterFrac
	local cabFrontZ = cabCenterZ - cabLen * 0.5
	local cabRearZ = cabCenterZ + cabLen * 0.5
	local wsLen = glassH / math.tan(math.rad(style.Rake))
	local rwLen = glassH / math.tan(math.rad(style.RearRake))
	local bodyFrontZ = -halfL * 0.985
	local bodyRearZ = halfL * 0.985
	local rearGlassEndZ = cabRearZ + rwLen

	local isCenterSeat = (cfg.HasTracks == true or cfg.Id == "DumpTruck")
	local seatX = if isCenterSeat then 0 else -w * 0.19
	local seatZ = cabCenterZ + cabLen * 0.04

	-- 3. DriveSeat (VehicleSeat)
	local seat = Instance.new("VehicleSeat")
	seat.Name = "DriveSeat"
	seat.Size = Vector3.new(1.7 * s, 0.5 * s, 1.7 * s)
	seat.Color = INTERIOR_COLOR
	seat.Material = MAT_LEATHER
	seat.TopSurface = Enum.SurfaceType.Smooth
	seat.BottomSurface = Enum.SurfaceType.Smooth
	seat.CanCollide = false
	seat.Massless = true
	seat.HeadsUpDisplay = false

	local rawEngSteps = math.max(0, (tonumber(opts.EngineLevel) or 1) - 1)
	local rawArmSteps = math.max(0, (tonumber(opts.ArmorLevel) or 1) - 1)
	local rawNitSteps = math.max(0, (tonumber(opts.NitroLevel) or 1) - 1)
	local rawPlwSteps = math.max(0, (tonumber(opts.PlowLevel) or 1) - 1)
	if isZeroBased then
		rawEngSteps = math.max(0, tonumber(opts.EngineLevel) or 0)
		rawArmSteps = math.max(0, tonumber(opts.ArmorLevel) or 0)
		rawNitSteps = math.max(0, tonumber(opts.NitroLevel) or 0)
		rawPlwSteps = math.max(0, tonumber(opts.PlowLevel) or 0)
	end

	local effectiveMaxSpeed = cfg.MaxSpeed * (1 + rawEngSteps * 0.05)
	local effectiveAccel = cfg.Acceleration * (1 + rawEngSteps * 0.06)
	local effectiveMaxHealth = math.round(cfg.MaxHealth * (1 + rawArmSteps * 0.10))
	local effectiveNitroCap = cfg.NitroCapacity * (1 + rawNitSteps * 0.10)
	local effectiveRamMult = cfg.RamMultiplier + rawPlwSteps * 0.18

	seat.MaxSpeed = 0
	seat.Torque = 0
	seat.TurnSpeed = cfg.TurnSpeed
	seat.Parent = model
	placeAndWeld(chassis, seat, CFrame.new(seatX, seatTopY - 0.25 * s, seatZ))
	kit.PartCount += 1

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "EnterVehiclePrompt"
	prompt.ActionText = "Drive"
	prompt.ObjectText = if type(cfg.DisplayName) == "string" and cfg.DisplayName ~= "" then cfg.DisplayName else tostring(cfg.Id)
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = seat

	local chassisBodyBottomY = bodyBottomY
	local bedFloorY = halfH + 0.12 * s
	local bedFrontZ = rearGlassEndZ + 0.15 * s

	if useSculptedMesh and sculptedTemplate and meshSpec then
		-- True 3D MeshPart Playable Vehicle Assembly (`ReplicatedStorage.WODMeshTemplates`)
		seat.Transparency = 1
		seat.CastShadow = false

		local meshSize = meshSpec.TargetSize * s
		local meshW = meshSize.X
		local meshH = meshSize.Y
		local meshL = meshSize.Z
		local meshBottomY = tireBottomY + meshSpec.GroundLift * s
		local meshCenterY = meshBottomY + meshH * 0.5
		local meshTopY = meshBottomY + meshH

		-- Anchor lifted vehicles (MonsterTruck / CarBody_MonsterTruck / high ground-clearance chassis)
		-- to the lifted chassis body bottom / rear bumper Y rather than wheel-axle ground Y!
		local isLiftedMonsterBody = (cfg.HasMonsterSuspension == true or meshSpec.TemplateName == "CarBody_MonsterTruck")
		local isHighClearanceChassis = (cfg.HoverHeight >= 2.80 or cfg.HasDumpBed == true)
		if isLiftedMonsterBody then
			bodyBottomY = math.max(chassisBodyBottomY, meshBottomY + meshH * 0.56)
		elseif isHighClearanceChassis then
			bodyBottomY = math.max(chassisBodyBottomY, meshBottomY + wheelR * 0.92)
		else
			bodyBottomY = math.max(meshBottomY + 0.82 * s, chassisBodyBottomY - 0.25 * s)
		end
		local upperShellH = math.max(1.8 * s, meshTopY - bodyBottomY)

		roofTopY = meshTopY
		sillTopY = math.max(meshBottomY + meshH * 0.54, bodyBottomY + upperShellH * 0.42)
		cabFrontZ = -meshL * 0.16
		cabRearZ = meshL * 0.14
		rearGlassEndZ = cabRearZ + meshL * 0.10
		bedFloorY = math.max(meshBottomY + meshH * 0.48, bodyBottomY + upperShellH * 0.24)
		bedFrontZ = cabRearZ + 0.25 * s

		model:SetAttribute("HasWODSculptedMesh", true)
		model:SetAttribute("WODMeshWidth", meshW)
		model:SetAttribute("WODMeshHeight", meshH)
		model:SetAttribute("WODMeshLength", meshL)
		model:SetAttribute("TireBottomY", tireBottomY)

		-- Clone & weld the curved 3D MeshPart body shell directly to Chassis so suspension pitch/roll animates smoothly
		local bodyMesh = sculptedTemplate:Clone()
		bodyMesh.Name = "WODSculptedBodyMesh"
		bodyMesh.Size = meshSize
		bodyMesh.Anchored = false
		bodyMesh.CanCollide = false
		bodyMesh.Massless = true
		bodyMesh.CastShadow = true
		bodyMesh:SetAttribute("WODBodyMesh", true)
		bodyMesh:SetAttribute("WODNeutralTexture", meshSpec.NeutralTexture)
		bodyMesh:SetAttribute("WODOrigColor", sculptedTemplate.Color)
		if meshSpec.DefaultTint then
			bodyMesh:SetAttribute("WODDefaultTint", meshSpec.DefaultTint)
		end
		bodyMesh.Parent = model
		placeAndWeld(chassis, bodyMesh, CFrame.new(0, meshCenterY, 0))
		kit.PartCount += 1

		-- Compact internal driver/steering parts tucked inside DriveSeat so driver visibility & steering IK never clip opaque canopies
		local skinColor = opts.SkinColor or VehicleCatalog.DefaultDriverSkin
		local jacketColor = Color3.fromRGB(36, 42, 54)
		local seatCenter = Vector3.new(seatX, seatTopY - 0.25 * s, seatZ)
		local tinySize = Vector3.new(0.05 * s, 0.05 * s, 0.05 * s)
		local function addCompactSeatPart(name: string, col: Color3, localOffset: CFrame, isDriver: boolean, shape: Enum.PartType?): BasePart
			local p = kitAdd(kit, "Part", name, tinySize, col, Enum.Material.SmoothPlastic, CFrame.new(seatCenter) * localOffset, {
				Shape = shape,
				Transparency = 1,
				CastShadow = false,
			})
			local wInst = p:FindFirstChild(name .. "_Weld") :: Weld?
			if wInst then
				wInst.Part0 = seat
				wInst.C0 = localOffset
			end
			p:SetAttribute("BaseC0", localOffset)
			if isDriver then
				p:SetAttribute("DriverFigure", true)
			end
			return p
		end

		addCompactSeatPart("SteeringWheel", Color3.fromRGB(16, 17, 20), CFrame.new(0, 0.05 * s, -0.12 * s), false, Enum.PartType.Cylinder)
		addCompactSeatPart("SteeringColumn", Palette.Colors.DarkSteel, CFrame.new(0, 0.03 * s, -0.16 * s), false, Enum.PartType.Cylinder)
		addCompactSeatPart("DriverSilhouetteTorso", jacketColor, CFrame.new(0, 0.04 * s, 0), true)
		addCompactSeatPart("DriverSilhouetteHelmet", skinColor, CFrame.new(0, 0.08 * s, 0), true, Enum.PartType.Ball)
		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			local shoulderLocal = Vector3.new(sx * 0.04 * s, 0.06 * s, 0)
			local handLocal = Vector3.new(sx * 0.03 * s, 0.05 * s, -0.10 * s)
			local arm = addCompactSeatPart("DriverArm" .. tag, jacketColor, CFrame.lookAt(shoulderLocal:Lerp(handLocal, 0.5), handLocal), true)
			arm:SetAttribute("ShoulderSeat", shoulderLocal)
			addCompactSeatPart("DriverHand" .. tag, skinColor, CFrame.new(handLocal), true)
		end

		-- Invisible physics/animation wheels (`WheelFL..RR` + `WheelCollider_FL..RR`), aligned with 3D MeshPart wheel arches!
		local alloyTemplate: BasePart? = if meshSpec.UseAlloyWheels then findWODMeshTemplate(meshTemplates, "Wheel_SportAlloy") else nil
		local offroadTemplate: BasePart? = if meshSpec.UseOffroadWheels == true then findWODMeshTemplate(meshTemplates, "Wheel_OffroadTreadTire") else nil
		local visualWbZ = if meshSpec.TemplateName == "CarBody_ArmoredPickupTruck"
			then (meshL * 0.330)
			else math.min(wbZ, meshL * 0.355)
		local steersFrontWheels = (not cfg.HasTracks) or (meshSpec.UseOffroadWheels == true)
		local wheelSpecs = {
			{ Name = "WheelFL", Suffix = "FL", X = -trackX, Z = -visualWbZ, ColZ = -wbZ, IsFront = steersFrontWheels, Side = -1, HasCol = true },
			{ Name = "WheelFR", Suffix = "FR", X = trackX, Z = -visualWbZ, ColZ = -wbZ, IsFront = steersFrontWheels, Side = 1, HasCol = true },
			{ Name = "WheelRL", Suffix = "RL", X = -trackX, Z = visualWbZ, ColZ = wbZ, IsFront = false, Side = -1, HasCol = true },
			{ Name = "WheelRR", Suffix = "RR", X = trackX, Z = visualWbZ, ColZ = wbZ, IsFront = false, Side = 1, HasCol = true },
		}
		if (cfg.HasSixWheels or cfg.Id == "OverlordCrawler") and meshSpec.FourWheelMesh ~= true then
			local midZ = visualWbZ - wheelDiameter * 1.12
			table.insert(wheelSpecs, { Name = "WheelML", Suffix = "ML", X = -trackX, Z = midZ, ColZ = midZ, IsFront = false, Side = -1, HasCol = false })
			table.insert(wheelSpecs, { Name = "WheelMR", Suffix = "MR", X = trackX, Z = midZ, ColZ = midZ, IsFront = false, Side = 1, HasCol = false })
		end

		for _, ws in ipairs(wheelSpecs) do
			local tire = kitAdd(
				kit,
				"Part",
				ws.Name,
				Vector3.new(wheelWidth * 0.80, wheelDiameter, wheelDiameter),
				TIRE_RUBBER_COLOR,
				MAT_RUBBER,
				CFrame.new(ws.X, wheelY, ws.Z),
				{ Shape = Enum.PartType.Cylinder, Transparency = 1, CastShadow = false }
			)
			tire:SetAttribute("IsFrontWheel", ws.IsFront)
			tire:SetAttribute("BaseX", ws.X)
			tire:SetAttribute("BaseY", wheelY)
			tire:SetAttribute("BaseZ", ws.Z)
			local wWeld = tire:FindFirstChild(ws.Name .. "_Weld") :: Weld?
			if wWeld then
				wWeld.Name = "WheelWeld"
			end

			if offroadTemplate and not (cfg.HasCryoHalftrackKit == true and not ws.IsFront) then
				-- Brand-new 3D spinning `Wheel_OffroadTreadTire` (axle along Z = 0.62, diameter along X = 1.40, Y = 1.41)
				local offroadThick = wheelWidth * 1.15
				local offroadWheel = offroadTemplate:Clone()
				offroadWheel.Name = ws.Name .. "_OffroadTreadTire"
				offroadWheel.Size = Vector3.new(wheelDiameter, wheelDiameter, offroadThick)
				offroadWheel.Anchored = false
				offroadWheel.CanCollide = false
				offroadWheel.CanQuery = false
				offroadWheel.CanTouch = false
				offroadWheel.Massless = true
				offroadWheel.CastShadow = true
				offroadWheel.Material = Enum.Material.SmoothPlastic
				offroadWheel.Reflectance = 0.04
				offroadWheel:SetAttribute("WODOffroadWheel", true)
				offroadWheel.Parent = model
				-- Seat outer tread face cleanly flush/athletic (+0.08s) with fender line so wheels spin crisply with zero balloon overhang!
				local desiredAbsX = math.max(meshW * 0.5 + 0.08 * s - offroadThick * 0.5, meshW * 0.32)
				local localDx = ws.Side * desiredAbsX - ws.X
				placeAndWeld(tire, offroadWheel, CFrame.new(localDx, 0, 0) * CFrame.Angles(0, math.rad(90 * ws.Side), 0))
				kit.PartCount += 1
			elseif alloyTemplate and ws.HasCol then
				-- Dark sculpted rubber tire tread ring + spinning 3D `Wheel_SportAlloy` rim seated flush at Y = 0.00!
				local alloyTireThick = wheelWidth * 1.12
				local desiredAbsX = math.max(meshW * 0.5 + 0.05 * s - alloyTireThick * 0.5, meshW * 0.33)
				local localDx = ws.Side * desiredAbsX - ws.X

				local treadRing = makePart(
					ws.Name .. "_TireTreadRing",
					Vector3.new(alloyTireThick * 0.96, wheelDiameter, wheelDiameter),
					TIRE_RUBBER_COLOR,
					MAT_RUBBER,
					model,
					false,
					true,
					0,
					Enum.PartType.Cylinder
				)
				treadRing.CastShadow = true
				applyLiftedTire(treadRing, 0)
				placeAndWeld(tire, treadRing, CFrame.new(localDx, 0, 0))
				kit.PartCount += 1

				local sidewallShoulder = makePart(
					ws.Name .. "_TireSidewallBevel",
					Vector3.new(alloyTireThick, wheelDiameter * 0.91, wheelDiameter * 0.91),
					TIRE_RUBBER_COLOR,
					MAT_RUBBER,
					model,
					false,
					true,
					0,
					Enum.PartType.Cylinder
				)
				sidewallShoulder.CastShadow = false
				applyLiftedTire(sidewallShoulder, 3)
				placeAndWeld(tire, sidewallShoulder, CFrame.new(localDx, 0, 0))
				kit.PartCount += 1

				local alloyRimDia = wheelDiameter * 0.76
				local alloyWheel = alloyTemplate:Clone()
				alloyWheel.Name = ws.Name .. "_SportAlloy"
				alloyWheel.Size = Vector3.new(alloyRimDia, alloyRimDia, alloyTireThick * 1.04)
				alloyWheel.Anchored = false
				alloyWheel.CanCollide = false
				alloyWheel.CanQuery = false
				alloyWheel.CanTouch = false
				alloyWheel.Massless = true
				alloyWheel.CastShadow = false
				alloyWheel:SetAttribute("WODAlloyWheel", true)
				alloyWheel:SetAttribute("WODOrigColor", alloyTemplate.Color)
				alloyWheel.Parent = model
				-- Rotate +90 deg Y on right (+X) wheels and -90 deg Y on left (-X) wheels so alloy spokes face outward!
				placeAndWeld(tire, alloyWheel, CFrame.new(localDx + ws.Side * (0.02 * s), 0, 0) * CFrame.Angles(0, math.rad(90 * ws.Side), 0))
				kit.PartCount += 1
			end

			if ws.HasCol then
				buildWheelCollider(kit, ws.Suffix, ws.X, wheelY, ws.ColZ, wheelDiameter, wheelWidth)
			end

			-- Sleek 3D dark rubber tire sleeve + stationary ventilated brake rotor, rotor hat bell & anodized multi-piston brake caliper tucked cleanly inside rim cavity!
			if not cfg.HasTracks and not cfg.HasCyberHoverPods then
				local rimDia = wheelDiameter * 0.68
				local brakePlaneX = ws.Side * (meshW * 0.5 - 0.14 * s)
				local tireBacking = kitAdd(
					kit,
					"Part",
					ws.Name .. "_TireSleeve",
					Vector3.new(0.24 * s, wheelDiameter * 0.94, wheelDiameter * 0.94),
					TIRE_RUBBER_COLOR,
					MAT_RUBBER,
					CFrame.new(ws.Side * (meshW * 0.5 - 0.22 * s), wheelY, ws.Z),
					{ Shape = Enum.PartType.Cylinder, CastShadow = false }
				)
				applyLiftedTire(tireBacking, 2)

				kitAdd(
					kit,
					"Part",
					ws.Name .. "_BrakeDisc",
					Vector3.new(0.055 * s, rimDia * 0.72, rimDia * 0.72),
					Color3.fromRGB(174, 182, 194),
					Enum.Material.Metal,
					CFrame.new(brakePlaneX, wheelY, ws.Z),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.26, CastShadow = false }
				)

				kitAdd(
					kit,
					"Part",
					ws.Name .. "_BrakeVentRing",
					Vector3.new(0.062 * s, rimDia * 0.56, rimDia * 0.56),
					Color3.fromRGB(118, 126, 138),
					Enum.Material.DiamondPlate,
					CFrame.new(brakePlaneX, wheelY, ws.Z),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16, CastShadow = false }
				)

				kitAdd(
					kit,
					"Part",
					ws.Name .. "_BrakeRotorHat",
					Vector3.new(0.072 * s, rimDia * 0.34, rimDia * 0.34),
					Color3.fromRGB(34, 38, 48),
					Enum.Material.Metal,
					CFrame.new(brakePlaneX, wheelY, ws.Z),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14, CastShadow = false }
				)

				local isCyanCaliper = (cfg.Id == "NebulaHypercar" or cfg.Id == "CryoHalftrack" or cfg.Id == "AlienMechAPC")
				local isGoldCaliper = (not isCyanCaliper) and (cfg.IsRobuxExotic == true or cfg.BaseSmashTier >= 4)
				local caliperCol = if isCyanCaliper
					then Color3.fromRGB(48, 218, 248)
					elseif isGoldCaliper then Color3.fromRGB(238, 184, 48)
					else Color3.fromRGB(218, 38, 44)
				local calZ = ws.Z + (if ws.IsFront then rimDia * 0.20 else -rimDia * 0.20)
				local calY = wheelY + rimDia * 0.17
				local calTilt = CFrame.Angles(if ws.IsFront then math.rad(-36) else math.rad(36), 0, 0)

				kitAdd(
					kit,
					"Part",
					ws.Name .. "_BrakeCaliper",
					Vector3.new(0.095 * s, wheelDiameter * 0.18, wheelDiameter * 0.115),
					caliperCol,
					Enum.Material.Metal,
					CFrame.new(brakePlaneX + ws.Side * (0.032 * s), calY, calZ) * calTilt,
					{ Reflectance = 0.22, CastShadow = false }
				)

				kitAdd(
					kit,
					"Part",
					ws.Name .. "_BrakeCaliperBracket",
					Vector3.new(0.105 * s, wheelDiameter * 0.08, wheelDiameter * 0.065),
					Color3.fromRGB(204, 212, 224),
					Enum.Material.Metal,
					CFrame.new(brakePlaneX + ws.Side * (0.038 * s), calY, calZ) * calTilt,
					{ Reflectance = 0.28, CastShadow = false }
				)
			end
		end

		-- Sculpted 3D Underbody Chassis Skid-Plates, Frame Rails, Driveshaft & Axle Differentials (zero flat underside on airborne stunt jumps!)
		do
			local underFloorY = math.max(tireBottomY + 0.44 * s, math.min(bodyBottomY - 0.06 * s, wheelY + 0.18 * s))
			local underSteelCol = Color3.fromRGB(34, 39, 48)
			local skidAlloyCol = Color3.fromRGB(132, 142, 156)
			local panSpanZ = math.max(2.4 * s, visualWbZ * 1.48)

			local underPanMesh = kitAdd(
				kit,
				"Part",
				"UnderbodyCenterSkidPan",
				Vector3.new(meshW * 0.56, 0.14 * s, panSpanZ),
				underSteelCol,
				Enum.Material.DiamondPlate,
				CFrame.new(0, underFloorY, 0),
				{ Reflectance = 0.08, CastShadow = false }
			)
			underPanMesh.CanQuery = false
			underPanMesh.CanTouch = false

			for _, sx in ipairs({ -1, 1 }) do
				local railTag = if sx < 0 then "L" else "R"
				local frameRail = kitAdd(
					kit,
					"Part",
					"UnderbodyFrameRail" .. railTag,
					Vector3.new(0.24 * s, 0.22 * s, math.max(3.0 * s, meshL * 0.74)),
					Color3.fromRGB(28, 32, 40),
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.24), underFloorY + 0.04 * s, 0),
					{ Reflectance = 0.10, CastShadow = false }
				)
				frameRail.CanQuery = false
				frameRail.CanTouch = false
			end

			local fSkidZ = -math.min(meshL * 0.40, visualWbZ + 0.55 * s)
			local frontSkid = kitAdd(
				kit,
				"WedgePart",
				"UnderbodyFrontSkidPlate",
				Vector3.new(meshW * 0.52, 0.24 * s, 1.35 * s),
				skidAlloyCol,
				Enum.Material.Metal,
				CFrame.new(0, underFloorY + 0.06 * s, fSkidZ) * CFrame.Angles(math.rad(180), 0, 0),
				{ Reflectance = 0.18, CastShadow = false }
			)
			frontSkid.CanQuery = false
			frontSkid.CanTouch = false

			local rSkidZ = math.min(meshL * 0.40, visualWbZ + 0.50 * s)
			local rearSkid = kitAdd(
				kit,
				"WedgePart",
				"UnderbodyRearSkidPlate",
				Vector3.new(meshW * 0.50, 0.22 * s, 1.25 * s),
				underSteelCol,
				Enum.Material.DiamondPlate,
				CFrame.new(0, underFloorY + 0.05 * s, rSkidZ) * CFrame.Angles(math.rad(180), math.rad(180), 0),
				{ Reflectance = 0.12, CastShadow = false }
			)
			rearSkid.CanQuery = false
			rearSkid.CanTouch = false

			if cfg.HasCyberHoverPods then
				local hoverCyan = Color3.fromRGB(48, 224, 248)
				local vRing = neon(
					kit,
					"CyberVentralReactorRing",
					Vector3.new(0.12 * s, meshW * 0.44, meshW * 0.44),
					CFrame.new(0, underFloorY - 0.05 * s, 0) * CFrame.Angles(0, 0, math.rad(90)),
					hoverCyan,
					Enum.PartType.Cylinder
				)
				vRing.CastShadow = false
				local vHub = kitAdd(
					kit,
					"Part",
					"CyberVentralCoreHub",
					Vector3.new(0.16 * s, meshW * 0.24, meshW * 0.24),
					underSteelCol,
					Enum.Material.Metal,
					CFrame.new(0, underFloorY - 0.06 * s, 0) * CFrame.Angles(0, 0, math.rad(90)),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.20, CastShadow = false }
				)
				vHub.CanQuery = false
				vHub.CanTouch = false
			elseif not cfg.HasTracks and cfg.Id ~= "MonsterTruck" then
				local axleY = math.max(wheelY, tireBottomY + 0.52 * s)
				local shaftSpan = math.max(1.2 * s, visualWbZ * 1.92)
				local driveshaft = kitAdd(
					kit,
					"Part",
					"UnderbodyDriveshaft",
					Vector3.new(shaftSpan, 0.20 * s, 0.20 * s),
					Color3.fromRGB(82, 90, 104),
					Enum.Material.Metal,
					CFrame.new(0, axleY + 0.04 * s, 0) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.20, CastShadow = false }
				)
				driveshaft.CanQuery = false
				driveshaft.CanTouch = false

				for aIdx, az in ipairs({ -visualWbZ, visualWbZ }) do
					if not (cfg.HasCryoHalftrackKit == true and aIdx == 2) then
						local aTag = if aIdx == 1 then "F" else "R"
						local axleTube = kitAdd(
							kit,
							"Part",
							"UnderbodyAxleTube_" .. aTag,
							Vector3.new(meshW * 0.72, 0.24 * s, 0.24 * s),
							underSteelCol,
							Enum.Material.Metal,
							CFrame.new(0, axleY, az),
							{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14, CastShadow = false }
						)
						axleTube.CanQuery = false
						axleTube.CanTouch = false

						local diffPumpkin = kitAdd(
							kit,
							"Part",
							"UnderbodyDiffHousing_" .. aTag,
							Vector3.new(0.62 * s, 0.66 * s, 0.66 * s),
							Color3.fromRGB(44, 50, 62),
							Enum.Material.Metal,
							CFrame.new(if aIdx == 1 then 0.18 * s else 0, axleY, az),
							{ Shape = Enum.PartType.Ball, Reflectance = 0.16, CastShadow = false }
						)
						diffPumpkin.CanQuery = false
						diffPumpkin.CanTouch = false
					end
				end
			end
		end

		-- Dark Tinted Glass Cabin Accents, Windshield Visor & Inward-Tilted Tumblehome Side Glass Trim
		local cabinGlassCol = Color3.fromRGB(20, 26, 36)
		local cabVisorW = meshW * (if cfg.HasTracks then 0.56 elseif isHighClearanceChassis then 0.64 else 0.68)
		local cabVisorH = math.clamp(meshH * 0.17, 0.58 * s, 1.35 * s)
		local cabVisorY = meshTopY - cabVisorH * 0.86 - 0.14 * s
		local wsVisor = kitAdd(
			kit,
			"WedgePart",
			"CabinWindshieldVisor",
			Vector3.new(cabVisorW, cabVisorH, math.clamp(meshL * 0.11, 0.95 * s, 1.85 * s)),
			cabinGlassCol,
			Enum.Material.Glass,
			CFrame.new(0, cabVisorY, cabFrontZ - meshL * 0.045),
			{ Transparency = 0.16, Reflectance = 0.22, CastShadow = false }
		)
		local _ = wsVisor

		if not cfg.HasTracks and not cfg.HasDumpBed and not cfg.HasSemiRig and not cfg.HasWreckerBoom then
			kitAdd(
				kit,
				"WedgePart",
				"CabinRearGlassVisor",
				Vector3.new(cabVisorW * 0.94, cabVisorH * 0.92, math.clamp(meshL * 0.11, 0.90 * s, 1.80 * s)),
				cabinGlassCol,
				Enum.Material.Glass,
				CFrame.new(0, cabVisorY - 0.02 * s, cabRearZ + meshL * 0.045) * CFrame.Angles(0, math.rad(180), 0),
				{ Transparency = 0.18, Reflectance = 0.22, CastShadow = false }
			)
		end

		local meshTumbleRad = math.rad(15)
		local sideSpanZ = math.max(1.2 * s, (cabRearZ - cabFrontZ) * 0.92)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			kitAdd(
				kit,
				"Part",
				"CabinSideGlassTrim" .. sideTag,
				Vector3.new(0.08 * s, cabVisorH * 0.88, sideSpanZ),
				cabinGlassCol,
				Enum.Material.Glass,
				CFrame.new(sx * (cabVisorW * 0.50), cabVisorY, (cabFrontZ + cabRearZ) * 0.5)
					* CFrame.Angles(0, 0, sx * meshTumbleRad),
				{ Transparency = 0.18, Reflectance = 0.22, CastShadow = false }
			)
			local roofEdgeFillet = kitAdd(
				kit,
				"Part",
				"CabinRoofRailFillet" .. sideTag,
				Vector3.new(sideSpanZ, 0.14 * s, 0.14 * s),
				GUNMETAL_TRIM_COLOR,
				Enum.Material.Metal,
				CFrame.new(sx * (cabVisorW * 0.46), meshTopY - 0.12 * s, (cabFrontZ + cabRearZ) * 0.5)
					* CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16, CastShadow = false }
			)
			local _ = roofEdgeFillet

			-- Sculpted 3D Aerodynamic Side Wing Mirrors (swept aero stalks + painted/chrome caps + LED turn repeater + mirror glass)
			if not cfg.HasTracks then
				local isHeavyRigMirror = (cfg.HasSemiRig == true or cfg.HasWreckerBoom == true or cfg.HasDumpBed == true or cfg.HasArmoredVanBody == true)
				local mirZ = cabFrontZ + (if isHeavyRigMirror then 0.16 * s else 0.24 * s)
				local mirY = cabVisorY - cabVisorH * (if isHeavyRigMirror then 0.08 else 0.26)
				local mirBaseX = sx * (meshW * 0.47)
				if isHeavyRigMirror then
					local armSpan = 0.46 * s
					local mBracketUpper = chrome(
						kit,
						"SideMirrorArm" .. sideTag,
						Vector3.new(armSpan, 0.07 * s, 0.07 * s),
						CFrame.new(mirBaseX + sx * (armSpan * 0.42), mirY + 0.28 * s, mirZ) * CFrame.Angles(0, math.rad(-sx * 10), 0),
						Enum.PartType.Cylinder
					)
					mBracketUpper.CastShadow = false
					local mBracketLower = chrome(
						kit,
						"SideMirrorLowerArm" .. sideTag,
						Vector3.new(armSpan, 0.07 * s, 0.07 * s),
						CFrame.new(mirBaseX + sx * (armSpan * 0.42), mirY - 0.28 * s, mirZ) * CFrame.Angles(0, math.rad(-sx * 10), 0),
						Enum.PartType.Cylinder
					)
					mBracketLower.CastShadow = false
					local mHead = trim(
						kit,
						"SideMirror" .. sideTag,
						Vector3.new(0.22 * s, 0.78 * s, 0.36 * s),
						CFrame.new(mirBaseX + sx * (armSpan * 0.86), mirY, mirZ + 0.04 * s) * CFrame.Angles(0, math.rad(-sx * 14), 0),
						Color3.fromRGB(36, 42, 52),
						Enum.Material.Metal
					)
					mHead.CastShadow = false
					local mGlass = chrome(
						kit,
						"SideMirrorGlass" .. sideTag,
						Vector3.new(0.05 * s, 0.66 * s, 0.26 * s),
						CFrame.new(mirBaseX + sx * (armSpan * 0.86), mirY, mirZ + 0.21 * s) * CFrame.Angles(0, math.rad(-sx * 14), 0)
					)
					mGlass.Reflectance = 0.46
					mGlass.CastShadow = false
				else
					local mStalk = trim(
						kit,
						"SideMirrorArm" .. sideTag,
						Vector3.new(0.34 * s, 0.08 * s, 0.14 * s),
						CFrame.new(mirBaseX + sx * (0.12 * s), mirY - 0.04 * s, mirZ)
							* CFrame.Angles(0, math.rad(-sx * 16), math.rad(sx * 15))
					)
					mStalk.CastShadow = false

					local mCap = paint(
						kit,
						"SideMirror" .. sideTag,
						Vector3.new(0.42 * s, 0.23 * s, 0.32 * s),
						CFrame.new(mirBaseX + sx * (0.34 * s), mirY + 0.03 * s, mirZ + 0.04 * s)
							* CFrame.Angles(0, math.rad(-sx * 16), math.rad(sx * 5)),
						primaryColor
					)
					mCap.CastShadow = false

					local mSig = neon(
						kit,
						"SideMirrorSignal" .. sideTag,
						Vector3.new(0.34 * s, 0.045 * s, 0.055 * s),
						CFrame.new(mirBaseX + sx * (0.36 * s), mirY + 0.04 * s, mirZ - 0.11 * s)
							* CFrame.Angles(0, math.rad(-sx * 16), math.rad(sx * 5)),
						SIGNAL_COLOR
					)
					Palette.applyAmberSignal(mSig)
					mSig.CastShadow = false

					local mGlass = chrome(
						kit,
						"SideMirrorGlass" .. sideTag,
						Vector3.new(0.32 * s, 0.16 * s, 0.04 * s),
						CFrame.new(mirBaseX + sx * (0.34 * s), mirY + 0.03 * s, mirZ + 0.19 * s)
							* CFrame.Angles(0, math.rad(-sx * 16), math.rad(sx * 5))
					)
					mGlass.Reflectance = 0.46
					mGlass.CastShadow = false
				end
			end
		end

		-- Recessed Front Intercooler / Honeycomb Splitter Grille, Multi-Element LED Headlights, BrakeLightL/R, ReverseLightL/R, Rear Aero Diffuser & Exhausts
		local isElevatedLights = (cfg.HasBulldozerBlade == true or cfg.HasLeviathanArmor == true)
		if not isElevatedLights and not isLiftedMonsterBody then
			local frontSplit = trimWedge(
				kit,
				"FrontAeroSplitterLip",
				Vector3.new(meshW * 0.88, 0.13 * s, 0.56 * s),
				CFrame.new(0, bodyBottomY + 0.10 * s, -meshL * 0.5 + 0.12 * s)
			)
			frontSplit.CastShadow = false

			-- Recessed lower front honeycomb splitter grille + brushed aluminum intercooler core
			if cfg.Id ~= "SemiTruck" and cfg.Id ~= "Muscle" then
				local intakeW = meshW * 0.52
				local intakeH = math.clamp(meshH * 0.095, 0.28 * s, 0.54 * s)
				local intakeY = bodyBottomY + intakeH * 0.5 + 0.16 * s
				local intakeZ = -meshL * 0.5 + 0.06 * s

				local recess = kitAdd(
					kit,
					"Part",
					"FrontSplitterRecess",
					Vector3.new(intakeW + 0.18 * s, intakeH + 0.10 * s, 0.14 * s),
					FASCIA_RECESS_COLOR,
					Enum.Material.Metal,
					CFrame.new(0, intakeY, intakeZ + 0.03 * s),
					{ Reflectance = 0.06, CastShadow = false }
				)
				applyFasciaRecessLifted(recess)

				local honeycomb = trim(
					kit,
					"FrontHoneycombGrille",
					Vector3.new(intakeW, intakeH, 0.12 * s),
					CFrame.new(0, intakeY, intakeZ),
					Color3.fromRGB(28, 32, 40),
					Enum.Material.DiamondPlate
				)
				honeycomb.Reflectance = 0.08
				honeycomb.CastShadow = false

				local hasExposedIntercooler = (
					cfg.Id == "Compact"
					or cfg.Id == "Sedan"
					or cfg.Id == "Rally"
					or cfg.Id == "Sports"
					or cfg.Id == "PhantomBuggy"
					or cfg.Id == "NebulaHypercar"
				)
				if hasExposedIntercooler then
					local icCore = chrome(
						kit,
						"FrontIntercoolerCore",
						Vector3.new(intakeW * 0.76, intakeH * 0.70, 0.08 * s),
						CFrame.new(0, intakeY, intakeZ - 0.02 * s)
					)
					icCore.Color = Color3.fromRGB(178, 188, 202)
					icCore.Reflectance = 0.24
					icCore.CastShadow = false
				end

				for _, sx in ipairs({ -1, 1 }) do
					local wTag = if sx < 0 then "L" else "R"
					local winglet = trimWedge(
						kit,
						"FrontSplitterWinglet" .. wTag,
						Vector3.new(0.09 * s, 0.28 * s, 0.54 * s),
						CFrame.new(sx * (meshW * 0.445), bodyBottomY + 0.20 * s, -meshL * 0.5 + 0.14 * s),
						Color3.fromRGB(30, 34, 42),
						Enum.Material.Metal
					)
					winglet.CastShadow = false
				end
			end
		end

		local hlY = if isElevatedLights
			then (meshBottomY + meshH * 0.78)
			elseif isLiftedMonsterBody then (bodyBottomY + upperShellH * 0.28)
			else math.max(bodyBottomY + 0.62 * s, meshBottomY + meshH * 0.40)
		local hlZ = if isElevatedLights
			then (-meshL * 0.12)
			elseif isLiftedMonsterBody then (-meshL * 0.5 + 0.20 * s)
			else (-meshL * 0.5 + 0.08 * s)
		local hlX = if isElevatedLights
			then (meshW * 0.24)
			elseif isLiftedMonsterBody then (meshW * 0.26)
			else (meshW * 0.32)

		local plateY = if isLiftedMonsterBody
			then (bodyBottomY + math.max(0.78 * s, upperShellH * 0.24))
			else (bodyBottomY + math.max(0.78 * s, meshH * 0.24))
		local tlY = if isLiftedMonsterBody
			then math.max(plateY + 0.52 * s, bodyBottomY + upperShellH * 0.34)
			elseif isHighClearanceChassis then math.max(plateY + 0.56 * s, meshBottomY + meshH * 0.44)
			else math.max(plateY + 0.46 * s, meshBottomY + meshH * 0.44)
		local tlZ = if isLiftedMonsterBody then (meshL * 0.5 - 0.18 * s) else (meshL * 0.5 - 0.05 * s)
		local tlX = if isLiftedMonsterBody then (meshW * 0.27) else (meshW * 0.31)

		-- Full-width dark gunmetal LED tail-light bar housing + continuous ruby center light-blade + smoked Glass lens
		local tlBarW = if isLiftedMonsterBody then (meshW * 0.70) else (meshW * 0.78)
		local tlBezel = kitAdd(
			kit,
			"Part",
			"TaillightBarBezel",
			Vector3.new(tlBarW, 0.32 * s, 0.16 * s),
			FASCIA_RECESS_COLOR,
			Enum.Material.Metal,
			CFrame.new(0, tlY, tlZ - 0.03 * s),
			{ Reflectance = 0.12, CastShadow = false }
		)
		applyFasciaRecessLifted(tlBezel)

		local tlCenterBlade = neon(
			kit,
			"TaillightCenterBar",
			Vector3.new(tlBarW * 0.52, 0.09 * s, 0.12 * s),
			CFrame.new(0, tlY + 0.02 * s, tlZ + 0.02 * s),
			Palette.Styles.Taillight.Color
		)
		Palette.applyTaillight(tlCenterBlade)
		tlCenterBlade.CastShadow = false

		kitAdd(
			kit,
			"Part",
			"TaillightBarGlassCover",
			Vector3.new(tlBarW * 0.98, 0.28 * s, 0.05 * s),
			Color3.fromRGB(92, 24, 28),
			Enum.Material.Glass,
			CFrame.new(0, tlY, tlZ + 0.08 * s),
			{ Reflectance = 0.24, Transparency = 0.38, CastShadow = false }
		)

		if not cfg.HasTracks and not cfg.HasDumpBed and not cfg.HasSemiRig and not cfg.HasWreckerBoom then
			local thirdBrake = neon(
				kit,
				"ThirdBrakeLight",
				Vector3.new(cabVisorW * 0.46, 0.055 * s, 0.08 * s),
				CFrame.new(0, meshTopY - 0.16 * s, cabRearZ + 0.08 * s),
				Palette.Styles.Taillight.Color
			)
			Palette.applyTaillight(thirdBrake)
			thirdBrake.CastShadow = false
		end

		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			local hlBezel = kitAdd(
				kit,
				"Part",
				"HeadlightBezel" .. tag,
				Vector3.new(meshW * 0.17, 0.25 * s, 0.13 * s),
				FASCIA_RECESS_COLOR,
				Enum.Material.Metal,
				CFrame.new(sx * hlX, hlY, hlZ + 0.03 * s),
				{ Reflectance = 0.10, CastShadow = false }
			)
			applyFasciaRecessLifted(hlBezel)

			local headlight = neon(
				kit,
				"Headlight" .. tag,
				Vector3.new(meshW * 0.14, 0.16 * s, 0.10 * s),
				CFrame.new(sx * hlX, hlY - 0.02 * s, hlZ),
				Palette.Styles.HeadlightLens.Color
			)
			Palette.applyHeadlightLens(headlight)
			headlight.Transparency = 0.14
			headlight.CastShadow = false

			local drlBlade = neon(
				kit,
				"HeadlightDRL" .. tag,
				Vector3.new(meshW * 0.15, 0.045 * s, 0.11 * s),
				CFrame.new(sx * hlX, hlY + 0.085 * s, hlZ - 0.01 * s) * CFrame.Angles(0, 0, math.rad(-sx * 4)),
				Color3.fromRGB(218, 236, 252)
			)
			drlBlade.CastShadow = false

			kitAdd(
				kit,
				"Part",
				"HeadlightGlassCover" .. tag,
				Vector3.new(meshW * 0.165, 0.24 * s, 0.04 * s),
				Palette.Styles.HeadlightCover.Color,
				Enum.Material.Glass,
				CFrame.new(sx * hlX, hlY, hlZ - 0.06 * s),
				{ Reflectance = 0.26, Transparency = 0.36, CastShadow = false }
			)

			local spot = Instance.new("SpotLight")
			spot.Name = "HeadlightBeam"
			spot.Face = Enum.NormalId.Front
			spot.Brightness = 2.4
			spot.Range = 58
			spot.Angle = 56
			spot.Color = Color3.fromRGB(224, 232, 242)
			spot.Enabled = true
			spot.Parent = headlight

			local poolAtt = Instance.new("Attachment")
			poolAtt.Name = "HeadlightPoolAttachment" .. tag
			poolAtt.CFrame = CFrame.new(sx * (meshW * 0.28), math.max(bodyBottomY, meshBottomY + meshH * 0.28), -meshL * 0.5 - 0.20 * s) * CFrame.Angles(math.rad(-22), 0, 0)
			poolAtt.Parent = chassis
			local pool = Instance.new("SpotLight")
			pool.Name = "HeadlightPool"
			pool.Face = Enum.NormalId.Front
			pool.Brightness = 1.6
			pool.Range = 36
			pool.Angle = 75
			pool.Shadows = false
			pool.Color = Color3.fromRGB(220, 228, 238)
			pool.Enabled = true
			pool.Parent = poolAtt

			local tail = neon(
				kit,
				"Taillight" .. tag,
				Vector3.new(if isLiftedMonsterBody then (meshW * 0.13) else (meshW * 0.16), 0.18 * s, 0.12 * s),
				CFrame.new(sx * tlX, tlY, tlZ + 0.02 * s),
				Palette.Styles.Taillight.Color
			)
			Palette.applyTaillight(tail)
			tail.Transparency = 0.10
			tail.CastShadow = false
			addPointLight(tail, Palette.Styles.Taillight.Color, 6, 0.65)

			-- Dedicated inner high-intensity LED brake-flare optics (BrakeLightL / BrakeLightR)
			local brakeOptic = neon(
				kit,
				"BrakeLight" .. tag,
				Vector3.new(if isLiftedMonsterBody then (meshW * 0.09) else (meshW * 0.11), 0.11 * s, 0.125 * s),
				CFrame.new(sx * (tlX - 0.11 * meshW), tlY + 0.03 * s, tlZ + 0.025 * s),
				Palette.Styles.Taillight.Color
			)
			Palette.applyTaillight(brakeOptic)
			brakeOptic.CastShadow = false
			addPointLight(brakeOptic, Palette.Styles.Taillight.Color, 5, 0.55)

			local amberCorner = neon(
				kit,
				"TaillightAmber" .. tag,
				Vector3.new(meshW * 0.045, 0.15 * s, 0.12 * s),
				CFrame.new(sx * (tlBarW * 0.46), tlY, tlZ + 0.01 * s),
				SIGNAL_COLOR
			)
			Palette.applyAmberSignal(amberCorner)
			amberCorner.CastShadow = false

			kitAdd(
				kit,
				"Part",
				"ReverseLight" .. tag,
				Vector3.new(0.22 * s, 0.08 * s, 0.105 * s),
				Color3.fromRGB(224, 232, 244),
				Enum.Material.SmoothPlastic,
				CFrame.new(sx * (if isLiftedMonsterBody then (meshW * 0.18) else (meshW * 0.21)), tlY - 0.09 * s, tlZ + 0.03 * s),
				{ Reflectance = 0.20, Transparency = 0.10, CastShadow = false }
			)
		end

		-- Raised Rear Bumper / Tailgate LicensePlate with Flush Dark Gunmetal Frame (NEVER floats below bumper!)
		local plateText = if (opts.OwnerUserId or 0) > 0
			then string.format("IRN-%03d", (opts.OwnerUserId :: number) % 1000)
			else string.format("IRN-%03d", math.random(100, 999))
		local plateZ = if isLiftedMonsterBody then (meshL * 0.5 - 0.16 * s) else (meshL * 0.5 - 0.01 * s)
		local plateTilt = CFrame.Angles(math.rad(-4), 0, 0)
		local plateFrame = kitAdd(
			kit,
			"Part",
			"LicensePlateFrame",
			Vector3.new(1.64 * s, 0.80 * s, 0.24 * s),
			Color3.fromRGB(36, 42, 52),
			Enum.Material.Metal,
			CFrame.new(0, plateY, plateZ - 0.07 * s) * plateTilt,
			{ Reflectance = 0.14, CastShadow = false }
		)
		local _ = plateFrame
		local plate = kitAdd(
			kit,
			"Part",
			"LicensePlate",
			Vector3.new(1.44 * s, 0.64 * s, 0.07 * s),
			Palette.Colors.LaneYellow,
			Enum.Material.SmoothPlastic,
			CFrame.new(0, plateY, plateZ + 0.06 * s) * plateTilt,
			{ Reflectance = 0.05, CastShadow = false }
		)
		makePlateGui(plate, plateText)

		-- Rear Lower Gunmetal Aero Diffuser Strakes & Twin/Quad Gleaming Chrome or Titanium Exhaust Tips
		if not cfg.HasTracks and not cfg.HasSemiRig and not cfg.HasCyberHoverPods then
			local exhaustY = math.max(bodyBottomY + 0.34 * s, plateY - 0.54 * s)
			local exhaustZ = plateZ - 0.06 * s
			local diffValance = trim(
				kit,
				"RearDiffuserValance",
				Vector3.new(meshW * 0.74, 0.24 * s, 0.30 * s),
				CFrame.new(0, exhaustY, exhaustZ - 0.08 * s),
				Color3.fromRGB(32, 38, 48),
				Enum.Material.Metal
			)
			diffValance.Reflectance = 0.14
			diffValance.CastShadow = false

			-- 4 vertical sculpted rear aero diffuser strake fins
			for fIdx, fxFrac in ipairs({ -0.17, -0.06, 0.06, 0.17 }) do
				local dFin = trimWedge(
					kit,
					"RearDiffuserFin_" .. tostring(fIdx),
					Vector3.new(0.06 * s, 0.28 * s, 0.42 * s),
					CFrame.new(meshW * fxFrac, exhaustY - 0.03 * s, exhaustZ + 0.04 * s) * CFrame.Angles(0, math.rad(180), 0),
					Color3.fromRGB(26, 30, 38),
					Enum.Material.Metal
				)
				dFin.CastShadow = false
			end

			local isTitaniumTip = (
				cfg.Id == "Sports"
				or cfg.Id == "Rally"
				or cfg.Id == "NebulaHypercar"
				or cfg.Id == "PhantomBuggy"
			)
			local exhaustFracs = if cfg.Id == "Sports" or cfg.Id == "PhantomBuggy" or cfg.Id == "NebulaHypercar" or cfg.Id == "Sedan"
				then { -0.29, -0.21, 0.21, 0.29 }
				elseif cfg.Id == "Compact"
				then { -0.11, 0.11 }
				else { -0.26, 0.26 }
			for idx, exFrac in ipairs(exhaustFracs) do
				local tipName = if idx == 1 then "ExhaustL" elseif idx == #exhaustFracs then "ExhaustR" else ("Exhaust_" .. tostring(idx))
				local exTip = chrome(
					kit,
					tipName,
					Vector3.new(0.48 * s, 0.32 * s, 0.32 * s),
					CFrame.new(meshW * exFrac, exhaustY, exhaustZ + 0.10 * s) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)
				exTip.CastShadow = false
				if isTitaniumTip then
					kitAdd(
						kit,
						"Part",
						"ExhaustTitaniumCollar_" .. tostring(idx),
						Vector3.new(0.14 * s, 0.335 * s, 0.335 * s),
						Color3.fromRGB(82, 134, 206),
						Enum.Material.Metal,
						CFrame.new(meshW * exFrac, exhaustY, exhaustZ + 0.26 * s) * CFrame.Angles(0, math.rad(90), 0),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.32, CastShadow = false }
					)
				end
				kitAdd(
					kit,
					"Part",
					"ExhaustTipBore_" .. tostring(idx),
					Vector3.new(0.50 * s, 0.21 * s, 0.21 * s),
					Color3.fromRGB(14, 16, 20),
					Enum.Material.SmoothPlastic,
					CFrame.new(meshW * exFrac, exhaustY, exhaustZ + 0.12 * s) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, CastShadow = false }
				)
			end
		end

		if isLiftedMonsterBody or cfg.HasTruckBed then
			local hitchBar = trim(
				kit,
				"RearTowHitch",
				Vector3.new(1.65 * s, 0.22 * s, 0.36 * s),
				CFrame.new(0, bodyBottomY + 0.06 * s, plateZ - 0.06 * s),
				nil,
				Enum.Material.Metal
			)
			hitchBar.CastShadow = false
			local hitchBall = chrome(
				kit,
				"RearTowBall",
				Vector3.new(0.24 * s, 0.24 * s, 0.24 * s),
				CFrame.new(0, bodyBottomY + 0.20 * s, plateZ + 0.10 * s),
				Enum.PartType.Ball
			)
			hitchBall.CastShadow = false
		end

		-- Shared 3D Armored Caterpillar Track Pods for tracked heavy vehicles (Bulldozer, GoldenDozer, ApexLeviathan, RailgunTank)
		local function buildSculptedTrackPods(hubAccentCol: Color3, frameOverrideCol: Color3?, addStealthSkirt: boolean?)
			local podFloorY = tireBottomY + 0.08 * s
			local shoeThick = 0.22 * s
			local podW = math.clamp(wheelWidth * 0.72, 1.16 * s, 1.48 * s)
			local podAbsX = meshW * 0.465
			local sprocketZ = visualWbZ * 0.94
			local spanZ = sprocketZ * 2
			local sprocketDia = wheelDiameter * 0.72
			local sprocketCY = podFloorY + sprocketDia * 0.5 + 0.14 * s
			local podTopY = sprocketCY + sprocketDia * 0.5 + 0.08 * s
			local bogieDia = wheelR * 0.82
			local bogieCY = podFloorY + shoeThick + bogieDia * 0.5
			local trackRubberSteel = Color3.fromRGB(44, 49, 58)
			local frameGunmetal = frameOverrideCol or Color3.fromRGB(48, 54, 66)

			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local px = sx * podAbsX

				-- Armored side track frame (`TrackPodL` / `TrackPodR`)
				local podFrame = trim(
					kit,
					"TrackPod" .. sideTag,
					Vector3.new(podW * 0.84, wheelR * 0.64, spanZ * 0.96),
					CFrame.new(px, sprocketCY, 0),
					frameGunmetal,
					Enum.Material.Metal
				)
				podFrame.Reflectance = 0.12

				chrome(
					kit,
					"TrackPodTensionRam" .. sideTag,
					Vector3.new(spanZ * 0.36, 0.30 * s, 0.30 * s),
					CFrame.new(px + sx * (podW * 0.36), sprocketCY + wheelR * 0.12, -sprocketZ * 0.28) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)

				-- Lower & upper dark rubber-steel track shoe runs (strictly >= tireBottomY + 0.08 * s)
				trim(
					kit,
					"TrackPodLowerShoe" .. sideTag,
					Vector3.new(podW * 1.02, shoeThick, spanZ + 0.24 * s),
					CFrame.new(px, podFloorY + shoeThick * 0.5, 0),
					trackRubberSteel,
					Enum.Material.DiamondPlate
				)
				trim(
					kit,
					"TrackPodUpperShoe" .. sideTag,
					Vector3.new(podW * 1.02, shoeThick, spanZ + 0.34 * s),
					CFrame.new(px, podTopY - shoeThick * 0.5, 0),
					trackRubberSteel,
					Enum.Material.DiamondPlate
				)

				-- Front & rear cylindrical drive sprockets + machined hub discs
				for _, endSign in ipairs({ -1, 1 }) do
					local endTag = if endSign < 0 then "F" else "R"
					local sz = endSign * sprocketZ
					kitAdd(
						kit,
						"Part",
						string.format("TrackPodSprocket_%s%s", sideTag, endTag),
						Vector3.new(podW * 0.96, sprocketDia, sprocketDia),
						trackRubberSteel,
						Enum.Material.DiamondPlate,
						CFrame.new(px, sprocketCY, sz),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.10 }
					)
					kitAdd(
						kit,
						"Part",
						string.format("TrackPodSprocketHub_%s%s", sideTag, endTag),
						Vector3.new(podW * 1.10, sprocketDia * 0.50, sprocketDia * 0.50),
						hubAccentCol,
						Enum.Material.Metal,
						CFrame.new(px + sx * (0.04 * s), sprocketCY, sz),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.24 }
					)
				end

				-- 3 machined road-wheel bogie discs per side
				for bIdx, bzFrac in ipairs({ -0.54, 0.0, 0.54 }) do
					kitAdd(
						kit,
						"Part",
						string.format("TrackPodBogie_%s_%d", sideTag, bIdx),
						Vector3.new(podW * 1.06, bogieDia, bogieDia),
						Color3.fromRGB(54, 60, 72),
						Enum.Material.Metal,
						CFrame.new(px + sx * (0.03 * s), bogieCY, sprocketZ * bzFrac),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
					)
				end

				if addStealthSkirt then
					trim(
						kit,
						"TrackPodArmoredSkirt" .. sideTag,
						Vector3.new(0.20 * s, wheelR * 0.72, spanZ + sprocketDia * 0.56),
						CFrame.new(px + sx * (podW * 0.54), sprocketCY + wheelR * 0.22, 0) * CFrame.Angles(0, 0, math.rad(-sx * 9)),
						frameGunmetal,
						Enum.Material.Metal
					)
				end
			end
		end

		if (cfg.HasTracks == true or meshSpec.TemplateName == "CarBody_Bulldozer") and meshSpec.UseOffroadWheels ~= true then
			local trackHubCol = if cfg.Id == "GoldenDozer"
				then Color3.fromRGB(238, 188, 56)
				elseif cfg.Id == "ApexLeviathan" then Color3.fromRGB(224, 178, 48)
				elseif cfg.Id == "RailgunTank" then Color3.fromRGB(72, 164, 212)
				else accentColor
			local trackFrameCol = if cfg.Id == "GoldenDozer"
				then Color3.fromRGB(30, 34, 44)
				elseif cfg.Id == "RailgunTank" then Color3.fromRGB(40, 50, 64)
				else Color3.fromRGB(46, 52, 64)
			buildSculptedTrackPods(trackHubCol, trackFrameCol, cfg.HasLeviathanArmor == true or cfg.Id == "RailgunTank")
		end

		-- Archetype-specific 3D accents fitted cleanly to shared MeshPart silhouettes
		if cfg.Id == "Compact" then
			-- Ironhaven Turbo Hatch: sculpted hood turbo heat-extractor vents, front fog pods & elevated hot-hatch roof aero wing
			local satinCarbon = Color3.fromRGB(28, 32, 40)
			local hoodVentY = meshBottomY + meshH * 0.58
			local hoodVentZ = -meshL * 0.25
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trimWedge(
					kit,
					"CompactHoodVent" .. sideTag,
					Vector3.new(meshW * 0.14, 0.11 * s, 1.08 * s),
					CFrame.new(sx * (meshW * 0.19), hoodVentY, hoodVentZ),
					satinCarbon,
					Enum.Material.Metal
				).CastShadow = false

				trim(
					kit,
					"CompactFogBezel" .. sideTag,
					Vector3.new(meshW * 0.13, 0.24 * s, 0.14 * s),
					CFrame.new(sx * (meshW * 0.35), bodyBottomY + 0.34 * s, -meshL * 0.5 + 0.10 * s),
					satinCarbon,
					Enum.Material.Metal
				).CastShadow = false
				local fogLens = neon(
					kit,
					"CompactFogLens" .. sideTag,
					Vector3.new(0.08 * s, 0.16 * s, 0.16 * s),
					CFrame.new(sx * (meshW * 0.35), bodyBottomY + 0.34 * s, -meshL * 0.5 + 0.03 * s) * CFrame.Angles(0, math.rad(90), 0),
					SIGNAL_COLOR,
					Enum.PartType.Cylinder
				)
				Palette.applyAmberSignal(fogLens)
				fogLens.CastShadow = false

				local ep = secondaryPaint(
					kit,
					"CompactWingEndplate" .. sideTag,
					Vector3.new(0.08 * s, 0.44 * s, 0.88 * s),
					CFrame.new(sx * (meshW * 0.36), meshTopY + 0.16 * s, meshL * 0.36),
					satinCarbon
				)
				ep.CastShadow = false
			end
			local cWing = secondaryPaint(
				kit,
				"CompactRoofWing",
				Vector3.new(meshW * 0.74, 0.10 * s, 0.82 * s),
				CFrame.new(0, meshTopY + 0.28 * s, meshL * 0.36) * CFrame.Angles(math.rad(-11), 0, 0),
				satinCarbon
			)
			cWing:SetAttribute("NeonTrimCandidate", true)
			cWing:SetAttribute("RestTrimKind", "DarkSteel")
			cWing.CastShadow = false
		elseif cfg.Id == "Sedan" then
			-- Street Bruiser V6: sculpted twin hood power louvers, upper honeycomb sport grille, splitter fangs & carbon trunk lip spoiler
			local satinCarbon = Color3.fromRGB(28, 32, 40)
			local hoodVentY = meshBottomY + meshH * 0.56
			local hoodVentZ = -meshL * 0.24
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trimWedge(
					kit,
					"SedanHoodVent" .. sideTag,
					Vector3.new(meshW * 0.13, 0.10 * s, 1.28 * s),
					CFrame.new(sx * (meshW * 0.18), hoodVentY, hoodVentZ),
					satinCarbon,
					Enum.Material.Metal
				).CastShadow = false
				trimWedge(
					kit,
					"SedanSplitterFang" .. sideTag,
					Vector3.new(0.12 * s, 0.34 * s, 0.46 * s),
					CFrame.new(sx * (meshW * 0.29), bodyBottomY + 0.26 * s, -meshL * 0.5 + 0.06 * s),
					satinCarbon,
					Enum.Material.Metal
				).CastShadow = false
			end
			chrome(kit, "SedanUpperGrilleBezel", Vector3.new(meshW * 0.42, 0.38 * s, 0.12 * s), CFrame.new(0, hlY - 0.04 * s, -meshL * 0.5 + 0.06 * s)).CastShadow = false
			trim(kit, "SedanUpperHoneycomb", Vector3.new(meshW * 0.38, 0.30 * s, 0.14 * s), CFrame.new(0, hlY - 0.04 * s, -meshL * 0.5 + 0.05 * s), satinCarbon, Enum.Material.DiamondPlate).CastShadow = false
			local trunkLip = secondaryPaint(
				kit,
				"SedanTrunkLipSpoiler",
				Vector3.new(meshW * 0.78, 0.18 * s, 0.38 * s),
				CFrame.new(0, meshBottomY + meshH * 0.61, meshL * 0.465) * CFrame.Angles(math.rad(-22), 0, 0),
				satinCarbon
			)
			trunkLip:SetAttribute("NeonTrimCandidate", true)
			trunkLip:SetAttribute("RestTrimKind", "DarkSteel")
			trunkLip.CastShadow = false
		elseif cfg.Id == "Rally" then
			-- WRC Rally roof scoop, sculpted hood louver vents, front aluminum bash plate, 4 front rally fog pods, 4 rally mudflaps & elevated bi-plane rear rally wing
			local rallyCarbon = Color3.fromRGB(26, 30, 38)
			secondaryPaint(
				kit,
				"RallyRoofScoop",
				Vector3.new(meshW * 0.26, 0.24 * s, 1.15 * s),
				CFrame.new(0, meshTopY + 0.02 * s, -meshL * 0.03) * CFrame.Angles(0, math.rad(180), 0),
				secondaryColor,
				true
			)
			trim(kit, "RallyRoofScoopInlet", Vector3.new(meshW * 0.22, 0.16 * s, 0.14 * s), CFrame.new(0, meshTopY + 0.02 * s, -meshL * 0.03 - 0.54 * s), rallyCarbon, Enum.Material.Metal).CastShadow = false

			-- Sculpted twin hood turbo heat-extractor louvers + front aluminum rally bash guard
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trimWedge(
					kit,
					"RallyHoodLouver" .. sideTag,
					Vector3.new(meshW * 0.14, 0.12 * s, 1.16 * s),
					CFrame.new(sx * (meshW * 0.20), meshBottomY + meshH * 0.58, -meshL * 0.24),
					rallyCarbon,
					Enum.Material.DiamondPlate
				).CastShadow = false
			end
			kitAdd(
				kit,
				"WedgePart",
				"RallyFrontBashPlate",
				Vector3.new(meshW * 0.54, 0.26 * s, 0.56 * s),
				Color3.fromRGB(164, 174, 188),
				Enum.Material.Metal,
				CFrame.new(0, bodyBottomY + 0.14 * s, -meshL * 0.5 - 0.04 * s) * CFrame.Angles(math.rad(180), 0, 0),
				{ Reflectance = 0.22, CastShadow = false }
			)

			-- 4 WRC Rally Mudflaps behind front & rear arches (strictly >= tireBottomY + 0.34 * s so ground contact is untouched!)
			local flapBotY = tireBottomY + 0.34 * s
			local flapH = math.max(0.54 * s, (wheelY + 0.16 * s) - flapBotY)
			local flapCenterY = flapBotY + flapH * 0.5
			for _, mSpec in ipairs({
				{ Tag = "FL", SX = -1, Z = -visualWbZ + wheelR + 0.14 * s },
				{ Tag = "FR", SX = 1, Z = -visualWbZ + wheelR + 0.14 * s },
				{ Tag = "RL", SX = -1, Z = visualWbZ + wheelR + 0.14 * s },
				{ Tag = "RR", SX = 1, Z = visualWbZ + wheelR + 0.14 * s },
			}) do
				local flap = kitAdd(
					kit,
					"Part",
					"RallyMudflap_" .. mSpec.Tag,
					Vector3.new(wheelWidth * 0.96, flapH, 0.08 * s),
					accentColor,
					Enum.Material.SmoothPlastic,
					CFrame.new(mSpec.SX * (meshW * 0.44), flapCenterY, mSpec.Z),
					{ Reflectance = 0.04, CastShadow = false }
				)
				flap.CanQuery = false
				flap.CanTouch = false
			end

			trim(kit, "RallyFogPodBar", Vector3.new(meshW * 0.54, 0.12 * s, 0.22 * s), CFrame.new(0, meshBottomY + meshH * 0.36, -meshL * 0.5 - 0.06 * s))
			for idx, fx in ipairs({ -0.20, -0.07, 0.07, 0.20 }) do
				trim(
					kit,
					"RallyFogHousing_" .. tostring(idx),
					Vector3.new(0.28 * s, 0.42 * s, 0.42 * s),
					CFrame.new(meshW * fx, meshBottomY + meshH * 0.41, -meshL * 0.5 - 0.08 * s) * CFrame.Angles(0, math.rad(90), 0),
					secondaryColor
				)
				local podLens = neon(
					kit,
					"RallyFogPod_" .. tostring(idx),
					Vector3.new(0.08 * s, 0.34 * s, 0.34 * s),
					CFrame.new(meshW * fx, meshBottomY + meshH * 0.41, -meshL * 0.5 - 0.20 * s) * CFrame.Angles(0, math.rad(90), 0),
					Palette.Styles.HeadlightLens.Color,
					Enum.PartType.Cylinder
				)
				Palette.applyHeadlightLens(podLens)
			end
			local wingZ = meshL * 0.36
			for _, sx in ipairs({ -1, 1 }) do
				secondaryPaint(
					kit,
					"RallyWingSidePlate_" .. tostring(sx),
					Vector3.new(0.09 * s, 0.84 * s, 1.08 * s),
					CFrame.new(sx * (meshW * 0.38), meshTopY + 0.06 * s, wingZ),
					secondaryColor
				)
			end
			local wingTop = secondaryPaint(
				kit,
				"RallyWingUpper",
				Vector3.new(meshW * 0.78, 0.10 * s, 0.88 * s),
				CFrame.new(0, meshTopY + 0.40 * s, wingZ) * CFrame.Angles(math.rad(-10), 0, 0),
				accentColor
			)
			wingTop:SetAttribute("NeonTrimCandidate", true)
			wingTop:SetAttribute("RestTrimKind", "DarkSteel")
			secondaryPaint(
				kit,
				"RallyWingLower",
				Vector3.new(meshW * 0.74, 0.08 * s, 0.68 * s),
				CFrame.new(0, meshTopY + 0.06 * s, wingZ + 0.04 * s) * CFrame.Angles(math.rad(-6), 0, 0),
				secondaryColor
			)
		elseif cfg.Id == "SUV" then
			-- Sentinel 4x4 Armored: angled steel tactical bullbar, alloy front skid-plate, perimeter expedition roof rails + forward LED lightbar, rock-slider steps & rear 3D spare tire!
			local tacSteel = Color3.fromRGB(32, 37, 46)
			local bullZ = -meshL * 0.5 - 0.22 * s
			local bullY = bodyBottomY + 0.76 * s
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trim(
					kit,
					"SUVBullBarPost" .. sideTag,
					Vector3.new(0.22 * s, 1.28 * s, 0.36 * s),
					CFrame.new(sx * (meshW * 0.22), bullY, bullZ) * CFrame.Angles(math.rad(10), 0, 0),
					tacSteel,
					Enum.Material.Metal
				)
				kitAdd(
					kit,
					"Part",
					"SUVRoofRail" .. sideTag,
					Vector3.new(meshL * 0.46, 0.15 * s, 0.15 * s),
					tacSteel,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.33), meshTopY + 0.08 * s, 0.04 * meshL) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16, CastShadow = false }
				)
				local step = trim(
					kit,
					"SUVSideStep" .. sideTag,
					Vector3.new(0.42 * s, 0.14 * s, math.max(2.2 * s, visualWbZ * 1.18)),
					CFrame.new(sx * (meshW * 0.48), bodyBottomY + 0.10 * s, 0),
					Color3.fromRGB(54, 60, 72),
					Enum.Material.DiamondPlate
				)
				Palette.applyDiamondPlate(step)
				step.CastShadow = false
			end
			kitAdd(
				kit,
				"Part",
				"SUVBullBarTube",
				Vector3.new(meshW * 0.64, 0.22 * s, 0.22 * s),
				tacSteel,
				Enum.Material.Metal,
				CFrame.new(0, bullY + 0.38 * s, bullZ - 0.12 * s),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
			)
			kitAdd(
				kit,
				"WedgePart",
				"SUVFrontSkidPlate",
				Vector3.new(meshW * 0.48, 0.34 * s, 0.56 * s),
				Color3.fromRGB(158, 168, 182),
				Enum.Material.Metal,
				CFrame.new(0, bodyBottomY + 0.22 * s, bullZ + 0.04 * s) * CFrame.Angles(math.rad(180), 0, 0),
				{ Reflectance = 0.22, CastShadow = false }
			)
			-- Forward brow LED expedition lightbar (leaves center Z=0 clear for DefenderRoofTurret)
			trim(kit, "SUVRoofLightbarHousing", Vector3.new(meshW * 0.58, 0.18 * s, 0.24 * s), CFrame.new(0, meshTopY + 0.14 * s, -meshL * 0.16), tacSteel, Enum.Material.Metal).CastShadow = false
			local ledBar = neon(kit, "SUVRoofLightbarLED", Vector3.new(meshW * 0.52, 0.10 * s, 0.08 * s), CFrame.new(0, meshTopY + 0.14 * s, -meshL * 0.16 - 0.10 * s), Palette.Styles.HeadlightLens.Color)
			Palette.applyHeadlightLens(ledBar)
			ledBar.CastShadow = false
			-- Rear tailgate-mounted 3D spare off-road tire
			local spareY = meshBottomY + meshH * 0.48
			local spareZ = meshL * 0.5 + 0.28 * s
			local spareTire = kitAdd(
				kit,
				"Part",
				"SUVRearSpareTire",
				Vector3.new(0.68 * s, wheelDiameter * 0.78, wheelDiameter * 0.78),
				TIRE_RUBBER_COLOR,
				MAT_RUBBER,
				CFrame.new(meshW * 0.14, spareY, spareZ) * CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder }
			)
			applyLiftedTire(spareTire, 2)
			chrome(
				kit,
				"SUVRearSpareHub",
				Vector3.new(0.74 * s, wheelDiameter * 0.40, wheelDiameter * 0.40),
				CFrame.new(meshW * 0.14, spareY, spareZ) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
		elseif cfg.Id == "Pickup" then
			-- Tundra Rammer 6x6: front steel winch bumper + cable winch drum + forged crimson tow hooks, tubular bed chase rollbar + 3 chase lights, diamond-plate toolbox & rock steps!
			local ramSteel = Color3.fromRGB(30, 35, 44)
			local hookRed = Color3.fromRGB(218, 40, 46)
			local winchZ = -meshL * 0.5 - 0.20 * s
			local winchY = bodyBottomY + 0.54 * s
			trim(kit, "PickupWinchBumper", Vector3.new(meshW * 0.84, 0.52 * s, 0.54 * s), CFrame.new(0, winchY, winchZ), ramSteel, Enum.Material.Metal)
			chrome(kit, "PickupWinchDrum", Vector3.new(1.18 * s, 0.30 * s, 0.30 * s), CFrame.new(0, winchY + 0.04 * s, winchZ - 0.16 * s), Enum.PartType.Cylinder)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				kitAdd(
					kit,
					"Part",
					"PickupTowHook" .. sideTag,
					Vector3.new(0.14 * s, 0.28 * s, 0.36 * s),
					hookRed,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.24), winchY - 0.06 * s, winchZ - 0.22 * s),
					{ Reflectance = 0.22, CastShadow = false }
				)
				local step = trim(
					kit,
					"PickupSideStep" .. sideTag,
					Vector3.new(0.44 * s, 0.14 * s, math.max(2.4 * s, visualWbZ * 1.15)),
					CFrame.new(sx * (meshW * 0.48), bodyBottomY + 0.08 * s, -meshL * 0.04),
					Color3.fromRGB(52, 58, 70),
					Enum.Material.DiamondPlate
				)
				Palette.applyDiamondPlate(step)
				step.CastShadow = false
			end

			-- Tubular steel bed chase roll-bar rack + 3 off-road chase floodlights + diamond-plate toolbox
			local chaseZ = cabRearZ + 0.52 * s
			local chaseTopY = meshTopY + 0.06 * s
			local chaseH = math.max(1.1 * s, chaseTopY - bedFloorY)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				kitAdd(
					kit,
					"Part",
					"PickupChasePillar" .. sideTag,
					Vector3.new(chaseH, 0.22 * s, 0.22 * s),
					ramSteel,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.31), bedFloorY + chaseH * 0.5, chaseZ) * CFrame.Angles(0, 0, math.rad(90)),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
				)
				local kTop = Vector3.new(sx * (meshW * 0.31), chaseTopY - 0.14 * s, chaseZ)
				local kBot = Vector3.new(sx * (meshW * 0.31), bedFloorY + 0.22 * s, meshL * 0.38)
				kitAdd(
					kit,
					"Part",
					"PickupChaseKicker" .. sideTag,
					Vector3.new((kBot - kTop).Magnitude, 0.18 * s, 0.18 * s),
					ramSteel,
					Enum.Material.Metal,
					CFrame.lookAt(kTop:Lerp(kBot, 0.5), kBot) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
				)
			end
			kitAdd(
				kit,
				"Part",
				"PickupChaseCrossbar",
				Vector3.new(meshW * 0.64, 0.22 * s, 0.22 * s),
				ramSteel,
				Enum.Material.Metal,
				CFrame.new(0, chaseTopY, chaseZ),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
			)
			for lIdx, lxFrac in ipairs({ -0.18, 0.0, 0.18 }) do
				local isCenterAmber = (lIdx == 2)
				trim(kit, "PickupChaseHousing_" .. tostring(lIdx), Vector3.new(0.40 * s, 0.30 * s, 0.28 * s), CFrame.new(meshW * lxFrac, chaseTopY + 0.22 * s, chaseZ), ramSteel, Enum.Material.Metal).CastShadow = false
				local cLens = neon(
					kit,
					"PickupChaseLamp_" .. tostring(lIdx),
					Vector3.new(0.32 * s, 0.20 * s, 0.08 * s),
					CFrame.new(meshW * lxFrac, chaseTopY + 0.22 * s, chaseZ - 0.12 * s),
					if isCenterAmber then SIGNAL_COLOR else Palette.Styles.HeadlightLens.Color
				)
				if isCenterAmber then
					Palette.applyAmberSignal(cLens)
				else
					Palette.applyHeadlightLens(cLens)
				end
				cLens.CastShadow = false
			end
			local tbox = trim(kit, "PickupBedToolbox", Vector3.new(meshW * 0.56, 0.44 * s, 0.86 * s), CFrame.new(0, bedFloorY + 0.22 * s, chaseZ + 0.68 * s), Color3.fromRGB(148, 158, 172), Enum.Material.DiamondPlate)
			Palette.applyDiamondPlate(tbox)
		elseif cfg.Id == "Sports" then
			-- Vortex GT Hypercar: sculpted hood NACA aero vents, roof air-intake snorkel scoop, front carbon dive-plane canards, side aero blades, rear engine deck louvers & GT Swan-Neck Wing!
			local gtCarbon = Color3.fromRGB(20, 24, 32)
			local gtCyan = Palette.darken(accentColor, 0.82)
			local wingZ = meshL * 0.39
			local wingY = meshTopY + 0.24 * s

			-- Roof air-intake snorkel scoop (aft-crown placement so DefenderRoofTurret mounts cleanly)
			trimWedge(
				kit,
				"SportsRoofAirScoop",
				Vector3.new(meshW * 0.22, 0.22 * s, 1.24 * s),
				CFrame.new(0, meshTopY + 0.04 * s, meshL * 0.12) * CFrame.Angles(0, math.rad(180), 0),
				gtCarbon,
				Enum.Material.Metal
			).CastShadow = false
			trim(kit, "SportsRoofScoopInlet", Vector3.new(meshW * 0.18, 0.15 * s, 0.12 * s), CFrame.new(0, meshTopY + 0.04 * s, meshL * 0.12 - 0.58 * s), Color3.fromRGB(14, 16, 22), Enum.Material.SmoothPlastic).CastShadow = false

			-- Rear engine-bay louvered spine
			for lIdx = 1, 3 do
				trim(
					kit,
					"SportsEngineLouver_" .. tostring(lIdx),
					Vector3.new(meshW * 0.34, 0.06 * s, 0.28 * s),
					CFrame.new(0, meshTopY - 0.34 * s - (lIdx - 1) * (0.10 * s), meshL * (0.20 + (lIdx - 1) * 0.055)) * CFrame.Angles(math.rad(-14), 0, 0),
					gtCarbon,
					Enum.Material.Metal
				).CastShadow = false
			end

			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				-- Sculpted hood NACA aero vents
				trimWedge(
					kit,
					"SportsHoodVent" .. sideTag,
					Vector3.new(meshW * 0.13, 0.09 * s, 1.24 * s),
					CFrame.new(sx * (meshW * 0.20), meshBottomY + meshH * 0.54, -meshL * 0.26),
					gtCarbon,
					Enum.Material.Metal
				).CastShadow = false

				-- Front carbon dive-plane canards
				trim(
					kit,
					"SportsFrontCanard" .. sideTag,
					Vector3.new(0.38 * s, 0.07 * s, 0.62 * s),
					CFrame.new(sx * (meshW * 0.44), bodyBottomY + 0.24 * s, -meshL * 0.44)
						* CFrame.Angles(math.rad(-14), math.rad(-sx * 20), math.rad(sx * 8)),
					gtCarbon,
					Enum.Material.Metal
				).CastShadow = false

				-- Lower carbon side skirt aero blades + subtle cyan accent edge
				trim(
					kit,
					"SportsSideAeroBlade" .. sideTag,
					Vector3.new(0.28 * s, 0.09 * s, meshL * 0.60),
					CFrame.new(sx * (meshW * 0.485), bodyBottomY + 0.08 * s, 0),
					gtCarbon,
					Enum.Material.Metal
				).CastShadow = false
				local sideNeon = neon(
					kit,
					"SportsSideAccentEdge" .. sideTag,
					Vector3.new(0.06 * s, 0.06 * s, meshL * 0.58),
					CFrame.new(sx * (meshW * 0.50), bodyBottomY + 0.10 * s, 0),
					gtCyan
				)
				sideNeon:SetAttribute("NeonTrimCandidate", true)
				sideNeon:SetAttribute("AlwaysNeon", true)
				sideNeon.CastShadow = false

				-- Curved top-mount GT Swan-Neck rear wing pylons + sculpted endplates
				trim(
					kit,
					"SportsSwanPylon" .. sideTag,
					Vector3.new(0.09 * s, 0.66 * s, 0.54 * s),
					CFrame.new(sx * (meshW * 0.21), wingY - 0.18 * s, wingZ - 0.08 * s) * CFrame.Angles(math.rad(-16), 0, 0),
					gtCarbon,
					Enum.Material.Metal
				).CastShadow = false
				trim(
					kit,
					"SportsGTWingEndplate" .. sideTag,
					Vector3.new(0.08 * s, 0.46 * s, 1.02 * s),
					CFrame.new(sx * (meshW * 0.44), wingY + 0.04 * s, wingZ),
					gtCarbon,
					Enum.Material.Metal
				).CastShadow = false
			end
			local gtAirfoil = secondaryPaint(
				kit,
				"SportsGTWingAirfoil",
				Vector3.new(meshW * 0.88, 0.10 * s, 0.88 * s),
				CFrame.new(0, wingY + 0.12 * s, wingZ) * CFrame.Angles(math.rad(-11), 0, 0),
				gtCarbon
			)
			gtAirfoil:SetAttribute("NeonTrimCandidate", true)
			gtAirfoil:SetAttribute("RestTrimKind", "DarkSteel")
			gtAirfoil.CastShadow = false
		elseif cfg.Id == "Muscle" then
			-- Gleaming 3D chrome V8 supercharger blower + belt pulley + triple-butterfly red-valve bug-catcher scoop + honeycomb grille + ducktail spoiler
			local blowerZ = -meshL * 0.20
			local hoodDeckY = meshBottomY + meshH * 0.61
			local crimsonValve = Color3.fromRGB(218, 36, 44)
			local satinCarbon = Color3.fromRGB(26, 30, 38)

			trim(kit, "MuscleBlowerPlinth", Vector3.new(1.54 * s, 0.28 * s, 2.02 * s), CFrame.new(0, hoodDeckY + 0.08 * s, blowerZ), satinCarbon, Enum.Material.Metal)
			chrome(kit, "MuscleSuperchargerCase", Vector3.new(1.30 * s, 0.46 * s, 1.72 * s), CFrame.new(0, hoodDeckY + 0.40 * s, blowerZ))
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				chrome(
					kit,
					"MuscleBlowerLobe" .. sideTag,
					Vector3.new(1.76 * s, 0.48 * s, 0.48 * s),
					CFrame.new(sx * 0.36 * s, hoodDeckY + 0.44 * s, blowerZ) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)
			end
			-- Snout, ribbed serpentine belt & upper/lower chrome drive pulleys
			local pulleyZ = blowerZ - 0.96 * s
			chrome(kit, "MusclePulleyUpper", Vector3.new(0.18 * s, 0.42 * s, 0.42 * s), CFrame.new(0, hoodDeckY + 0.44 * s, pulleyZ) * CFrame.Angles(0, math.rad(90), 0), Enum.PartType.Cylinder)
			chrome(kit, "MusclePulleyLower", Vector3.new(0.18 * s, 0.36 * s, 0.36 * s), CFrame.new(0, hoodDeckY + 0.12 * s, pulleyZ) * CFrame.Angles(0, math.rad(90), 0), Enum.PartType.Cylinder)
			local belt = kitAdd(
				kit,
				"Part",
				"MuscleSuperchargerBelt",
				Vector3.new(0.32 * s, 0.42 * s, 0.12 * s),
				TIRE_RUBBER_COLOR,
				MAT_RUBBER,
				CFrame.new(0, hoodDeckY + 0.28 * s, pulleyZ)
			)
			applyLiftedTire(belt, 2)

			-- Bug-catcher chrome intake scoop with 3 crimson butterfly valves
			local scoopY = hoodDeckY + 0.80 * s
			local scoopZ = blowerZ - 0.04 * s
			chrome(kit, "MuscleBugCatcherScoop", Vector3.new(1.38 * s, 0.40 * s, 1.24 * s), CFrame.new(0, scoopY, scoopZ))
			trim(kit, "MuscleBugCatcherThroat", Vector3.new(1.22 * s, 0.30 * s, 0.12 * s), CFrame.new(0, scoopY, scoopZ - 0.58 * s), Color3.fromRGB(16, 18, 24), Enum.Material.SmoothPlastic)
			for vIdx, vx in ipairs({ -0.38, 0.0, 0.38 }) do
				kitAdd(
					kit,
					"Part",
					"MuscleButterflyValve_" .. tostring(vIdx),
					Vector3.new(0.08 * s, 0.26 * s, 0.26 * s),
					crimsonValve,
					Enum.Material.Metal,
					CFrame.new(vx * s, scoopY, scoopZ - 0.62 * s) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.22 }
				)
			end

			-- Recessed dark honeycomb front grille bar + aggressive front chin splitter
			local grilleY = hlY - 0.03 * s
			local grilleZ = -meshL * 0.5 + 0.05 * s
			chrome(kit, "MuscleGrilleBezel", Vector3.new(meshW * 0.50, 0.52 * s, 0.14 * s), CFrame.new(0, grilleY, grilleZ))
			trim(kit, "MuscleHoneycombGrille", Vector3.new(meshW * 0.46, 0.40 * s, 0.16 * s), CFrame.new(0, grilleY, grilleZ - 0.02 * s), satinCarbon, Enum.Material.DiamondPlate)
			trim(kit, "MuscleChinSplitter", Vector3.new(meshW * 0.90, 0.13 * s, 0.68 * s), CFrame.new(0, bodyBottomY + 0.08 * s, -meshL * 0.5 - 0.08 * s), satinCarbon, Enum.Material.Metal)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				chrome(
					kit,
					"MuscleSplitterRod" .. sideTag,
					Vector3.new(0.36 * s, 0.06 * s, 0.06 * s),
					CFrame.new(sx * (meshW * 0.24), bodyBottomY + 0.24 * s, -meshL * 0.5 - 0.26 * s) * CFrame.Angles(0, 0, math.rad(90)) * CFrame.Angles(math.rad(-18), 0, 0),
					Enum.PartType.Cylinder
				)
			end

			-- Rear decklid fastback ducktail spoiler
			local ducktail = secondaryPaint(
				kit,
				"MuscleDucktailSpoiler",
				Vector3.new(meshW * 0.82, 0.34 * s, 0.48 * s),
				CFrame.new(0, meshBottomY + meshH * 0.63, meshL * 0.465) * CFrame.Angles(math.rad(-26), 0, 0),
				satinCarbon
			)
			ducktail:SetAttribute("NeonTrimCandidate", true)
			ducktail:SetAttribute("RestTrimKind", "DarkSteel")
		elseif cfg.Id == "Van" then
			-- Vaultbreaker Armored Tactical Van: heavy tubular SWAT front push-bumper, rooftop expedition cargo rack + floodlights + spare tire, side armored window louvers & rear diamond-plate step
			local swatSteel = Color3.fromRGB(32, 38, 48)
			local armorSlate = Color3.fromRGB(46, 54, 66)

			-- Heavy tubular steel SWAT front push-bumper
			local pushZ = -meshL * 0.5 - 0.22 * s
			local pushY = bodyBottomY + 0.96 * s
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trim(kit, "VanPushUpright" .. sideTag, Vector3.new(0.30 * s, 1.78 * s, 0.48 * s), CFrame.new(sx * (meshW * 0.23), pushY, pushZ), swatSteel, Enum.Material.Metal)
			end
			kitAdd(kit, "Part", "VanPushTubeUpper", Vector3.new(meshW * 0.78, 0.26 * s, 0.26 * s), swatSteel, Enum.Material.Metal, CFrame.new(0, pushY + 0.52 * s, pushZ - 0.16 * s), { Shape = Enum.PartType.Cylinder, Reflectance = 0.14 })
			kitAdd(kit, "Part", "VanPushTubeLower", Vector3.new(meshW * 0.82, 0.28 * s, 0.28 * s), swatSteel, Enum.Material.Metal, CFrame.new(0, pushY - 0.44 * s, pushZ - 0.18 * s), { Shape = Enum.PartType.Cylinder, Reflectance = 0.14 })
			trim(kit, "VanPushSkidPlate", Vector3.new(meshW * 0.42, 0.72 * s, 0.18 * s), CFrame.new(0, pushY - 0.42 * s, pushZ - 0.10 * s) * CFrame.Angles(math.rad(16), 0, 0), armorSlate, Enum.Material.DiamondPlate)

			-- Rooftop steel expedition cargo rack (4 crossbars leaving Z=0 clear for central roof turret + side amber/white floodlights + roof spare tire)
			local rackY = meshTopY + 0.14 * s
			local rackSpanZ = meshL * 0.68
			local rackCenterZ = meshL * 0.06
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				kitAdd(kit, "Part", "VanRackRail" .. sideTag, Vector3.new(rackSpanZ, 0.18 * s, 0.18 * s), swatSteel, Enum.Material.Metal, CFrame.new(sx * (meshW * 0.36), rackY, rackCenterZ) * CFrame.Angles(0, math.rad(90), 0), { Shape = Enum.PartType.Cylinder, Reflectance = 0.14 })
				for fIdx, fz in ipairs({ -meshL * 0.18, meshL * 0.22 }) do
					local isAmber = (fIdx == 2)
					trim(kit, string.format("VanSideFloodHousing_%s_%d", sideTag, fIdx), Vector3.new(0.24 * s, 0.26 * s, 0.44 * s), CFrame.new(sx * (meshW * 0.38), rackY + 0.08 * s, fz), swatSteel, Enum.Material.Metal)
					local lens = neon(
						kit,
						string.format("VanSideFloodLens_%s_%d", sideTag, fIdx),
						Vector3.new(0.07 * s, 0.18 * s, 0.34 * s),
						CFrame.new(sx * (meshW * 0.38 + 0.11 * s), rackY + 0.08 * s, fz),
						if isAmber then SIGNAL_COLOR else Palette.Styles.HeadlightLens.Color
					)
					if isAmber then
						Palette.applyAmberSignal(lens)
					else
						Palette.applyHeadlightLens(lens)
					end
				end
			end
			for cIdx, cz in ipairs({ -meshL * 0.26, -meshL * 0.12, meshL * 0.16, meshL * 0.38 }) do
				kitAdd(kit, "Part", "VanRackCrossbar_" .. tostring(cIdx), Vector3.new(meshW * 0.72, 0.15 * s, 0.15 * s), swatSteel, Enum.Material.Metal, CFrame.new(0, rackY, cz), { Shape = Enum.PartType.Cylinder, Reflectance = 0.14 })
			end
			local spareTire = kitAdd(
				kit,
				"Part",
				"VanRoofSpareTire",
				Vector3.new(0.62 * s, 2.28 * s, 2.28 * s),
				TIRE_RUBBER_COLOR,
				MAT_RUBBER,
				CFrame.new(0, rackY + 0.34 * s, meshL * 0.28) * CFrame.Angles(0, 0, math.rad(90)),
				{ Shape = Enum.PartType.Cylinder }
			)
			applyLiftedTire(spareTire, 2)
			kitAdd(
				kit,
				"Part",
				"VanRoofSpareHub",
				Vector3.new(0.68 * s, 1.18 * s, 1.18 * s),
				armorSlate,
				Enum.Material.Metal,
				CFrame.new(0, rackY + 0.34 * s, meshL * 0.28) * CFrame.Angles(0, 0, math.rad(90)),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.20 }
			)

			-- Side armored window louver slats & lower diamond-plate ballistic rocker armor
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local sideX = sx * (meshW * 0.492)
				trim(kit, "VanLouverFrame" .. sideTag, Vector3.new(0.12 * s, 1.38 * s, meshL * 0.40), CFrame.new(sideX, meshBottomY + meshH * 0.67, meshL * 0.15), swatSteel, Enum.Material.Metal)
				for lIdx = 1, 3 do
					local ly = meshBottomY + meshH * 0.60 + (lIdx - 1) * (0.42 * s)
					trim(
						kit,
						string.format("VanWindowLouver_%s_%d", sideTag, lIdx),
						Vector3.new(0.18 * s, 0.14 * s, meshL * 0.37),
						CFrame.new(sideX + sx * (0.05 * s), ly, meshL * 0.15) * CFrame.Angles(0, 0, math.rad(-sx * 22)),
						armorSlate,
						Enum.Material.Metal
					)
				end
				trim(kit, "VanBallisticSkirt" .. sideTag, Vector3.new(0.16 * s, 0.62 * s, meshL * 0.38), CFrame.new(sideX, bodyBottomY + 0.56 * s, 0.04 * s), armorSlate, Enum.Material.DiamondPlate)
			end

			-- Rear diamond-plate tactical step bar
			local rearStep = trim(kit, "VanRearTacticalStep", Vector3.new(meshW * 0.86, 0.26 * s, 0.68 * s), CFrame.new(0, bodyBottomY + 0.20 * s, meshL * 0.5 + 0.22 * s), armorSlate, Enum.Material.DiamondPlate)
			Palette.applyDiamondPlate(rearStep)
		elseif cfg.Id == "MonsterTruck" then
			-- Glacier XL Monster: 4x angled chrome & crimson coilover shock struts + differential axle bars beneath lifted hull, tubular bed roll-bar rack & 4x chrome KC rooftop off-road spotlights!
			local coilCrimson = Color3.fromRGB(214, 38, 48)
			local axleSteel = Color3.fromRGB(38, 44, 54)

			for aIdx, az in ipairs({ -visualWbZ, visualWbZ }) do
				local axleTag = if aIdx == 1 then "F" else "R"
				kitAdd(
					kit,
					"Part",
					"MonsterAxleBar_" .. axleTag,
					Vector3.new(meshW * 0.72, 0.38 * s, 0.38 * s),
					axleSteel,
					Enum.Material.Metal,
					CFrame.new(0, wheelY, az),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14 }
				)
				kitAdd(
					kit,
					"Part",
					"MonsterDiffHousing_" .. axleTag,
					Vector3.new(0.86 * s, 0.96 * s, 0.96 * s),
					axleSteel,
					Enum.Material.Metal,
					CFrame.new(0, wheelY, az),
					{ Shape = Enum.PartType.Ball, Reflectance = 0.16 }
				)
				kitAdd(
					kit,
					"Part",
					"MonsterDiffCover_" .. axleTag,
					Vector3.new(0.18 * s, 0.66 * s, 0.66 * s),
					coilCrimson,
					Enum.Material.Metal,
					CFrame.new(0, wheelY, az + (if aIdx == 1 then -0.44 * s else 0.44 * s)) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.24 }
				)

				for _, sx in ipairs({ -1, 1 }) do
					local cornerTag = axleTag .. (if sx < 0 then "L" else "R")
					local topPt = Vector3.new(sx * (meshW * 0.23), bodyBottomY + 0.18 * s, az * 0.86)
					local botPt = Vector3.new(sx * (meshW * 0.33), wheelY + 0.20 * s, az)
					local strutVec = botPt - topPt
					local strutLen = math.max(0.8 * s, strutVec.Magnitude)
					local upperMid = topPt:Lerp(botPt, 0.30)
					local lowerMid = topPt:Lerp(botPt, 0.68)
					local alignCyl = CFrame.lookAt(upperMid, botPt) * CFrame.Angles(0, math.rad(90), 0)

					kitAdd(
						kit,
						"Part",
						"MonsterCoilSpring_" .. cornerTag,
						Vector3.new(strutLen * 0.56, 0.44 * s, 0.44 * s),
						coilCrimson,
						Enum.Material.Metal,
						alignCyl,
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.24 }
					)
					chrome(
						kit,
						"MonsterShockPiston_" .. cornerTag,
						Vector3.new(strutLen * 0.64, 0.24 * s, 0.24 * s),
						CFrame.lookAt(lowerMid, botPt) * CFrame.Angles(0, math.rad(90), 0),
						Enum.PartType.Cylinder
					)

					local linkTop = Vector3.new(sx * (meshW * 0.18), wheelY + 0.96 * s, 0)
					local linkBot = Vector3.new(sx * (meshW * 0.27), wheelY + 0.08 * s, az * 0.94)
					local linkLen = (linkBot - linkTop).Magnitude
					kitAdd(
						kit,
						"Part",
						"MonsterFourLink_" .. cornerTag,
						Vector3.new(linkLen, 0.22 * s, 0.22 * s),
						axleSteel,
						Enum.Material.Metal,
						CFrame.lookAt(linkTop:Lerp(linkBot, 0.5), linkBot) * CFrame.Angles(0, math.rad(90), 0),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14 }
					)
				end
			end

			-- Tubular steel bed roll-bar rack
			local hoopZ = cabRearZ + 0.45 * s
			local hoopTopY = meshTopY + 0.12 * s
			local hoopH = math.max(1.2 * s, hoopTopY - bedFloorY)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				kitAdd(
					kit,
					"Part",
					"MonsterRollPillar" .. sideTag,
					Vector3.new(hoopH, 0.24 * s, 0.24 * s),
					axleSteel,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.30), bedFloorY + hoopH * 0.5, hoopZ) * CFrame.Angles(0, 0, math.rad(90)),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
				)
				local kickerTop = Vector3.new(sx * (meshW * 0.30), hoopTopY - 0.14 * s, hoopZ)
				local kickerBot = Vector3.new(sx * (meshW * 0.30), bedFloorY + 0.22 * s, meshL * 0.40)
				kitAdd(
					kit,
					"Part",
					"MonsterRollKicker" .. sideTag,
					Vector3.new((kickerBot - kickerTop).Magnitude, 0.22 * s, 0.22 * s),
					axleSteel,
					Enum.Material.Metal,
					CFrame.lookAt(kickerTop:Lerp(kickerBot, 0.5), kickerBot) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
				)
			end
			kitAdd(
				kit,
				"Part",
				"MonsterRollCrossbar",
				Vector3.new(meshW * 0.64, 0.24 * s, 0.24 * s),
				axleSteel,
				Enum.Material.Metal,
				CFrame.new(0, hoopTopY, hoopZ),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
			)

			-- 4x Chrome KC rooftop off-road spotlights (forward brow so central roof turret rotates freely!)
			local kcBarY = meshTopY + 0.18 * s
			local kcBarZ = -meshL * 0.11
			chrome(kit, "MonsterKCLightBar", Vector3.new(meshW * 0.58, 0.14 * s, 0.14 * s), CFrame.new(0, kcBarY, kcBarZ), Enum.PartType.Cylinder)
			for idx, fx in ipairs({ -0.21, -0.07, 0.07, 0.21 }) do
				chrome(
					kit,
					"MonsterKCSpotHousing_" .. tostring(idx),
					Vector3.new(0.32 * s, 0.48 * s, 0.48 * s),
					CFrame.new(meshW * fx, kcBarY + 0.24 * s, kcBarZ) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)
				local kcLens = neon(
					kit,
					"MonsterKCSpotLens_" .. tostring(idx),
					Vector3.new(0.08 * s, 0.38 * s, 0.38 * s),
					CFrame.new(meshW * fx, kcBarY + 0.24 * s, kcBarZ - 0.15 * s) * CFrame.Angles(0, math.rad(90), 0),
					Palette.Styles.HeadlightLens.Color,
					Enum.PartType.Cylinder
				)
				Palette.applyHeadlightLens(kcLens)
			end
		elseif cfg.Id == "SemiTruck" then
			-- Colossal Wedge Semi: towering chrome vertical-billet radiator grille + bull-guard bumper, cab-roof sleeper fairing + 5 amber clearance lights, twin chrome saddle fuel tanks + diamond-plate steps, twin chrome exhaust stacks & rear fifth-wheel coupling deck + mudflaps!
			local darkFrame = Color3.fromRGB(32, 38, 46)

			-- Twin towering vertical chrome exhaust stacks + perforated heat shields
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				chrome(
					kit,
					"SemiExhaustStack" .. sideTag,
					Vector3.new(4.15 * s, 0.46 * s, 0.46 * s),
					CFrame.new(sx * (meshW * 0.46), meshTopY - 0.42 * s, -meshL * 0.05) * CFrame.Angles(0, 0, math.rad(90)),
					Enum.PartType.Cylinder
				)
				trim(
					kit,
					"SemiStackHeatShield" .. sideTag,
					Vector3.new(2.35 * s, 0.56 * s, 0.56 * s),
					CFrame.new(sx * (meshW * 0.46), meshTopY - 1.15 * s, -meshL * 0.05) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(168, 176, 188),
					Enum.Material.DiamondPlate
				).Shape = Enum.PartType.Cylinder
			end

			-- Towering chrome vertical-billet radiator grille + heavy front bull-guard bumper
			local grilleW = meshW * 0.52
			local grilleH = meshH * 0.34
			local grilleY = meshBottomY + meshH * 0.43
			local grilleZ = -meshL * 0.5 - 0.04 * s
			chrome(kit, "SemiRadiatorFrame", Vector3.new(grilleW, grilleH, 0.22 * s), CFrame.new(0, grilleY, grilleZ))
			trim(kit, "SemiRadiatorCore", Vector3.new(grilleW - 0.34 * s, grilleH - 0.32 * s, 0.24 * s), CFrame.new(0, grilleY, grilleZ + 0.02 * s), Color3.fromRGB(22, 26, 34), Enum.Material.Metal)
			for bIdx = 1, 7 do
				local bx = ((bIdx - 4) / 3.4) * (grilleW * 0.42)
				chrome(kit, "SemiGrilleBillet_" .. tostring(bIdx), Vector3.new(0.11 * s, grilleH - 0.30 * s, 0.28 * s), CFrame.new(bx, grilleY, grilleZ - 0.02 * s))
			end

			local bullY = bodyBottomY + 0.48 * s
			local bullZ = -meshL * 0.5 - 0.22 * s
			chrome(kit, "SemiFrontBullBumper", Vector3.new(meshW * 0.94, 0.76 * s, 0.52 * s), CFrame.new(0, bullY, bullZ))
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				chrome(
					kit,
					"SemiBullGuardPost" .. sideTag,
					Vector3.new(1.85 * s, 0.26 * s, 0.26 * s),
					CFrame.new(sx * (grilleW * 0.38), bullY + 0.95 * s, bullZ - 0.18 * s) * CFrame.Angles(0, 0, math.rad(90)),
					Enum.PartType.Cylinder
				)
			end
			chrome(kit, "SemiBullGuardCross", Vector3.new(grilleW * 0.84, 0.22 * s, 0.22 * s), CFrame.new(0, bullY + 1.55 * s, bullZ - 0.20 * s), Enum.PartType.Cylinder)

			-- Aerodynamic cab-roof sleeper wind fairing + 5 amber roof clearance lights
			paintWedge(
				kit,
				"SemiSleeperWindFairing",
				Vector3.new(meshW * 0.74, 1.18 * s, 2.35 * s),
				CFrame.new(0, meshTopY + 0.56 * s, -meshL * 0.18),
				primaryColor
			)
			for cIdx, fx in ipairs({ -0.26, -0.13, 0.0, 0.13, 0.26 }) do
				local cl = neon(
					kit,
					"SemiClearanceLight_" .. tostring(cIdx),
					Vector3.new(0.24 * s, 0.14 * s, 0.28 * s),
					CFrame.new(meshW * fx, meshTopY + 0.07 * s, -meshL * 0.29),
					SIGNAL_COLOR
				)
				Palette.applyAmberSignal(cl)
			end

			-- Twin cylindrical chrome saddle fuel tanks along lower flanks + diamond-plate cab boarding steps
			local tankY = wheelY + 0.42 * s
			local tankZ = -meshL * 0.04
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local tx = sx * (meshW * 0.45)
				chrome(
					kit,
					"SemiSaddleFuelTank" .. sideTag,
					Vector3.new(3.85 * s, 1.32 * s, 1.32 * s),
					CFrame.new(tx, tankY, tankZ) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)
				for sIdx, szOff in ipairs({ -1.10 * s, 1.10 * s }) do
					kitAdd(
						kit,
						"Part",
						string.format("SemiTankStrap_%s_%d", sideTag, sIdx),
						Vector3.new(0.16 * s, 1.38 * s, 1.38 * s),
						darkFrame,
						Enum.Material.Metal,
						CFrame.new(tx, tankY, tankZ + szOff) * CFrame.Angles(0, math.rad(90), 0),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14 }
					)
				end
				local cabStep = trim(
					kit,
					"SemiCabStep" .. sideTag,
					Vector3.new(0.56 * s, 0.18 * s, 1.65 * s),
					CFrame.new(sx * (meshW * 0.47), wheelY - 0.10 * s, -meshL * 0.22),
					Color3.fromRGB(162, 170, 182),
					Enum.Material.DiamondPlate
				)
				Palette.applyDiamondPlate(cabStep)
			end

			-- Rear armored fifth-wheel coupling deck + rear mudflaps
			local deckY = meshBottomY + wheelDiameter + 0.26 * s
			local catwalk = trim(kit, "SemiCatwalkDeck", Vector3.new(meshW * 0.66, 0.20 * s, meshL * 0.30), CFrame.new(0, deckY, meshL * 0.26), nil, Enum.Material.DiamondPlate)
			Palette.applyDiamondPlate(catwalk)
			kitAdd(
				kit,
				"Part",
				"SemiFifthWheelCoupler",
				Vector3.new(0.28 * s, 2.55 * s, 2.55 * s),
				darkFrame,
				Enum.Material.Metal,
				CFrame.new(0, deckY + 0.22 * s, meshL * 0.30) * CFrame.Angles(0, 0, math.rad(90)),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
			)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local flapH = math.max(0.85 * s, (wheelY + 0.30 * s) - (tireBottomY + 0.32 * s))
				local flapY = (tireBottomY + 0.32 * s) + flapH * 0.5
				local flap = kitAdd(kit, "Part", "SemiRearMudflap" .. sideTag, Vector3.new(wheelWidth * 1.15, flapH, 0.12 * s), TIRE_RUBBER_COLOR, MAT_RUBBER, CFrame.new(sx * (meshW * 0.39), flapY, meshL * 0.485))
				applyLiftedTire(flap, 0)
				chrome(kit, "SemiMudflapWeight" .. sideTag, Vector3.new(wheelWidth * 1.08, 0.18 * s, 0.15 * s), CFrame.new(sx * (meshW * 0.39), tireBottomY + 0.42 * s, meshL * 0.485))
			end
		elseif cfg.Id == "DumpTruck" then
			-- Quarry Titan Hauler: unmistakable 3D Heavy Ribbed Steel Hydraulic Dump-Bed Hopper over rear half (Z > -meshL * 0.02), cab-protector shield visor, heaped granite/ore crown, twin chrome telescopic lift rams, hinged hazard-chevron tailgate & dual amber strobe beacons!
			local hopperCenterZ = meshL * 0.24
			local hopperLen = meshL * 0.51
			local hopperWallH = meshH * 0.46
			local hopperWallY = meshBottomY + meshH * 0.75
			local quarrySteel = Color3.fromRGB(36, 40, 48)
			local hazardYellow = Color3.fromRGB(238, 182, 32)
			local graniteDark = Color3.fromRGB(78, 84, 94)
			local oreGold = Color3.fromRGB(168, 126, 62)

			-- Sloped heavy steel dump walls + top box rails + 4 external vertical structural ribs per side
			paint(kit, "DumpHopperBulkhead", Vector3.new(meshW * 1.02, hopperWallH, 0.38 * s), CFrame.new(0, hopperWallY, -meshL * 0.015), primaryColor)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local wallX = sx * (meshW * 0.515)
				paint(
					kit,
					"DumpHopperWall" .. sideTag,
					Vector3.new(0.36 * s, hopperWallH, hopperLen),
					CFrame.new(wallX, hopperWallY, hopperCenterZ) * CFrame.Angles(0, 0, math.rad(-sx * 4)),
					primaryColor
				)
				trim(
					kit,
					"DumpHopperTopRail" .. sideTag,
					Vector3.new(0.52 * s, 0.28 * s, hopperLen + 0.16 * s),
					CFrame.new(wallX, hopperWallY + hopperWallH * 0.5 + 0.06 * s, hopperCenterZ),
					quarrySteel,
					Enum.Material.Metal
				)
				for rIdx = 1, 4 do
					local rz = meshL * 0.04 + (rIdx - 1) * (meshL * 0.135)
					trim(
						kit,
						string.format("DumpHopperRib_%s_%d", sideTag, rIdx),
						Vector3.new(0.24 * s, hopperWallH * 0.96, 0.44 * s),
						CFrame.new(wallX + sx * (0.24 * s), hopperWallY, rz) * CFrame.Angles(0, 0, math.rad(-sx * 4)),
						quarrySteel,
						Enum.Material.Metal
					)
				end
			end

			-- Angled forward headache cab-protector shield visor over cab roof rear + dual amber strobe beacons
			local visorY = meshTopY + 0.36 * s
			local visorZ = -meshL * 0.135
			paint(
				kit,
				"DumpCabProtectorVisor",
				Vector3.new(meshW * 1.00, 0.24 * s, 2.55 * s),
				CFrame.new(0, visorY, visorZ) * CFrame.Angles(math.rad(8), 0, 0),
				primaryColor
			)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				paintWedge(
					kit,
					"DumpVisorGusset" .. sideTag,
					Vector3.new(0.24 * s, 0.68 * s, 2.25 * s),
					CFrame.new(sx * (meshW * 0.48), visorY - 0.32 * s, visorZ + 0.14 * s),
					primaryColor
				)
				local strobe = neon(
					kit,
					"DumpStrobeBeacon" .. sideTag,
					Vector3.new(0.38 * s, 0.40 * s, 0.40 * s),
					CFrame.new(sx * (meshW * 0.39), visorY + 0.32 * s, visorZ - 0.45 * s) * CFrame.Angles(0, 0, math.rad(90)),
					SIGNAL_COLOR,
					Enum.PartType.Cylinder
				)
				Palette.applyAmberSignal(strobe)
			end

			-- Heaped crushed-granite / ore load crown inside the hopper
			kitAdd(kit, "Part", "DumpOreCrownBase", Vector3.new(meshW * 0.90, 0.95 * s, hopperLen * 0.86), graniteDark, Enum.Material.Slate, CFrame.new(0, meshTopY + 0.08 * s, hopperCenterZ + 0.15 * s))
			kitAdd(kit, "WedgePart", "DumpOreCrownSlopeF", Vector3.new(meshW * 0.78, 0.76 * s, hopperLen * 0.38), graniteDark, Enum.Material.Slate, CFrame.new(0, meshTopY + 0.52 * s, hopperCenterZ - hopperLen * 0.16))
			kitAdd(kit, "WedgePart", "DumpOreCrownSlopeR", Vector3.new(meshW * 0.78, 0.76 * s, hopperLen * 0.38), graniteDark, Enum.Material.Slate, CFrame.new(0, meshTopY + 0.52 * s, hopperCenterZ + hopperLen * 0.22) * CFrame.Angles(0, math.rad(180), 0))
			for bIdx, bSpec in ipairs({
				{ X = -0.18, Z = 0.18, Y = 0.62, R = 1.25, Col = oreGold },
				{ X = 0.16, Z = 0.27, Y = 0.66, R = 1.38, Col = graniteDark },
				{ X = -0.04, Z = 0.33, Y = 0.58, R = 1.18, Col = oreGold },
			}) do
				kitAdd(
					kit,
					"Part",
					"DumpOreBoulder_" .. tostring(bIdx),
					Vector3.new(bSpec.R * 1.35 * s, bSpec.R * 0.85 * s, bSpec.R * 1.20 * s),
					bSpec.Col,
					Enum.Material.Granite,
					CFrame.new(meshW * bSpec.X, meshTopY + bSpec.Y * s, meshL * bSpec.Z) * CFrame.Angles(math.rad(bIdx * 11), math.rad(bIdx * 27), 0),
					{ Shape = Enum.PartType.Ball }
				)
			end

			-- Twin gleaming chrome telescopic hydraulic lift cylinders at front of bed
			local ramZ = -meshL * 0.045
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				kitAdd(
					kit,
					"Part",
					"DumpHydraulicSleeve" .. sideTag,
					Vector3.new(2.45 * s, 0.56 * s, 0.56 * s),
					quarrySteel,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.22), meshBottomY + meshH * 0.56, ramZ) * CFrame.Angles(0, 0, math.rad(90)),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14 }
				)
				chrome(
					kit,
					"DumpHydraulicRam" .. sideTag,
					Vector3.new(2.65 * s, 0.36 * s, 0.36 * s),
					CFrame.new(sx * (meshW * 0.22), meshBottomY + meshH * 0.78, ramZ) * CFrame.Angles(0, 0, math.rad(90)),
					Enum.PartType.Cylinder
				)
			end

			-- Rear hinged tailgate with yellow-black hazard chevrons
			local gateZ = meshL * 0.50 + 0.14 * s
			local gateY = hopperWallY
			paint(
				kit,
				"DumpRearTailgate",
				Vector3.new(meshW * 0.98, hopperWallH * 0.94, 0.32 * s),
				CFrame.new(0, gateY, gateZ) * CFrame.Angles(math.rad(-7), 0, 0),
				primaryColor
			)
			kitAdd(
				kit,
				"Part",
				"DumpTailgateHingeBar",
				Vector3.new(meshW * 1.04, 0.26 * s, 0.26 * s),
				quarrySteel,
				Enum.Material.Metal,
				CFrame.new(0, gateY + hopperWallH * 0.48, gateZ - 0.14 * s),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
			)
			trim(kit, "DumpHazardChevronBar", Vector3.new(meshW * 0.92, 0.64 * s, 0.12 * s), CFrame.new(0, gateY - 0.25 * s, gateZ + 0.18 * s), Color3.fromRGB(22, 24, 30), Enum.Material.Metal)
			for cIdx = 1, 5 do
				local cx = ((cIdx - 3) / 2.3) * (meshW * 0.36)
				kitAdd(
					kit,
					"Part",
					"DumpHazardChevron_" .. tostring(cIdx),
					Vector3.new(0.56 * s, 0.54 * s, 0.15 * s),
					hazardYellow,
					Enum.Material.SmoothPlastic,
					CFrame.new(cx, gateY - 0.25 * s, gateZ + 0.20 * s) * CFrame.Angles(0, 0, math.rad(if cx < 0 then 28 else -28)),
					{ Reflectance = 0.08 }
				)
			end
		elseif cfg.Id == "Bulldozer" then
			-- Goliath Tracked Dozer: twin front chrome hydraulic blade-lift rams, armored ROPS cab pillar bars + twin roof work-lamps & heavy rear 3-shank steel hydraulic ripper claw assembly!
			local ropsSteel = Color3.fromRGB(36, 42, 50)

			-- Twin front chrome hydraulic blade-lift rams
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local topPt = Vector3.new(sx * (meshW * 0.24), meshBottomY + meshH * 0.58, -meshL * 0.20)
				local botPt = Vector3.new(sx * (meshW * 0.27), meshBottomY + meshH * 0.26, -meshL * 0.44)
				local ramLen = (botPt - topPt).Magnitude
				kitAdd(
					kit,
					"Part",
					"DozerLiftBarrel" .. sideTag,
					Vector3.new(ramLen * 0.58, 0.44 * s, 0.44 * s),
					ropsSteel,
					Enum.Material.Metal,
					CFrame.lookAt(topPt:Lerp(botPt, 0.28), botPt) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14 }
				)
				chrome(
					kit,
					"DozerLiftChromeRam" .. sideTag,
					Vector3.new(ramLen * 0.62, 0.28 * s, 0.28 * s),
					CFrame.lookAt(topPt:Lerp(botPt, 0.68), botPt) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)
			end

			-- Armored ROPS cab pillar bars + twin roof work-lamps (perimeter mount leaving center roof open for turret!)
			local ropsTopY = meshTopY + 0.10 * s
			local ropsBotY = meshBottomY + meshH * 0.58
			local ropsH = math.max(1.4 * s, ropsTopY - ropsBotY)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local rx = sx * (meshW * 0.29)
				for _, zPair in ipairs({ { Tag = "F", Z = -meshL * 0.14 }, { Tag = "R", Z = meshL * 0.20 } }) do
					trim(
						kit,
						string.format("DozerROPSPillar_%s%s", zPair.Tag, sideTag),
						Vector3.new(0.24 * s, ropsH, 0.24 * s),
						CFrame.new(rx, ropsBotY + ropsH * 0.5, zPair.Z),
						ropsSteel,
						Enum.Material.Metal
					)
				end
				trim(kit, "DozerROPSRoofRail" .. sideTag, Vector3.new(0.24 * s, 0.22 * s, meshL * 0.36), CFrame.new(rx, ropsTopY, meshL * 0.03), ropsSteel, Enum.Material.Metal)

				trim(kit, "DozerWorkLampHousing" .. sideTag, Vector3.new(0.52 * s, 0.36 * s, 0.34 * s), CFrame.new(sx * (meshW * 0.18), ropsTopY + 0.20 * s, -meshL * 0.15), ropsSteel, Enum.Material.Metal)
				local wLens = neon(
					kit,
					"DozerWorkLampLens" .. sideTag,
					Vector3.new(0.42 * s, 0.24 * s, 0.08 * s),
					CFrame.new(sx * (meshW * 0.18), ropsTopY + 0.20 * s, -meshL * 0.15 - 0.16 * s),
					Palette.Styles.HeadlightLens.Color
				)
				Palette.applyHeadlightLens(wLens)
			end
			trim(kit, "DozerROPSBrowBar", Vector3.new(meshW * 0.60, 0.22 * s, 0.24 * s), CFrame.new(0, ropsTopY, -meshL * 0.14), ropsSteel, Enum.Material.Metal)

			-- Heavy rear 3-shank steel hydraulic ripper claw assembly (strictly above tireBottomY + 0.35 * s!)
			local ripperZ = meshL * 0.50 + 0.58 * s
			local ripperBeamY = math.max(bodyBottomY + 0.55 * s, tireBottomY + 1.85 * s)
			trim(kit, "DozerRipperToolbar", Vector3.new(meshW * 0.62, 0.46 * s, 0.50 * s), CFrame.new(0, ripperBeamY, ripperZ), ropsSteel, Enum.Material.Metal)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trim(
					kit,
					"DozerRipperLinkArm" .. sideTag,
					Vector3.new(0.28 * s, 0.32 * s, 1.15 * s),
					CFrame.new(sx * (meshW * 0.22), ripperBeamY + 0.10 * s, ripperZ - 0.48 * s) * CFrame.Angles(math.rad(-12), 0, 0),
					ropsSteel,
					Enum.Material.Metal
				)
			end
			chrome(
				kit,
				"DozerRipperPitchRam",
				Vector3.new(1.35 * s, 0.30 * s, 0.30 * s),
				CFrame.new(0, ripperBeamY + 0.58 * s, ripperZ - 0.44 * s) * CFrame.Angles(math.rad(-28), 0, 0) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			for sIdx, rxFrac in ipairs({ -0.22, 0.0, 0.22 }) do
				local sxPos = meshW * rxFrac
				trim(
					kit,
					"DozerRipperShank_" .. tostring(sIdx),
					Vector3.new(0.24 * s, 1.32 * s, 0.44 * s),
					CFrame.new(sxPos, ripperBeamY - 0.54 * s, ripperZ + 0.08 * s) * CFrame.Angles(math.rad(18), 0, 0),
					accentColor,
					Enum.Material.Metal
				)
				local tooth = kitAdd(
					kit,
					"WedgePart",
					"DozerRipperTooth_" .. tostring(sIdx),
					Vector3.new(0.26 * s, 0.38 * s, 0.62 * s),
					Palette.Styles.Chrome.Color,
					Enum.Material.Metal,
					CFrame.new(sxPos, ripperBeamY - 1.12 * s, ripperZ - 0.12 * s) * CFrame.Angles(math.rad(-16), 0, 0),
					{ Reflectance = 0.34 }
				)
				Palette.applyChrome(tooth)
			end
		elseif cfg.Id == "WreckerCrane" then
			-- Ironclad Siege Wrecker: 3D lattice crane A-frame jib, angled hydraulic lift cylinder, steel cable winch drum, full-width amber hazard beacon bar & rear outrigger stabilizers!
			local craneSteel = Color3.fromRGB(34, 40, 50)
			local hazardYellow = Color3.fromRGB(238, 178, 36)
			local turretY = meshTopY - 0.38 * s
			local turretZ = meshL * 0.10
			local boomLen = meshL * 0.48
			local boomPitch = math.rad(24)

			-- Full-width cab-roof Amber Hazard Beacon Bar (set forward on cab brow clear of central turret!)
			local barY = meshTopY + 0.16 * s
			local barZ = -meshL * 0.22
			trim(kit, "WreckerHazardBarBase", Vector3.new(meshW * 0.66, 0.12 * s, 0.56 * s), CFrame.new(0, barY - 0.06 * s, barZ), craneSteel, Enum.Material.Metal)
			trim(kit, "WreckerHazardCenterPod", Vector3.new(meshW * 0.12, 0.26 * s, 0.50 * s), CFrame.new(0, barY + 0.08 * s, barZ), craneSteel, Enum.Material.Metal)
			local centerStrobe = neon(kit, "WreckerHazardStrobeC", Vector3.new(meshW * 0.10, 0.16 * s, 0.52 * s), CFrame.new(0, barY + 0.08 * s, barZ), Palette.Styles.HeadlightLens.Color)
			Palette.applyHeadlightLens(centerStrobe)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local amberWing = neon(
					kit,
					"WreckerAmberBeacon" .. sideTag,
					Vector3.new(meshW * 0.24, 0.24 * s, 0.48 * s),
					CFrame.new(sx * (meshW * 0.20), barY + 0.08 * s, barZ),
					SIGNAL_COLOR
				)
				Palette.applyAmberSignal(amberWing)

				-- Rear diamond-plate recovery tool lockers & stowed Rear Outrigger Stabilizer Pods (well above tireBottomY + 0.55 * s!)
				local lockerY = meshBottomY + meshH * 0.48
				local locker = trim(
					kit,
					"WreckerToolLocker" .. sideTag,
					Vector3.new(0.46 * s, 1.38 * s, meshL * 0.28),
					CFrame.new(sx * (meshW * 0.47), lockerY, meshL * 0.24),
					Color3.fromRGB(48, 56, 68),
					Enum.Material.DiamondPlate
				)
				Palette.applyDiamondPlate(locker)

				local outZ = meshL * 0.43
				local outTopY = math.max(bodyBottomY + 1.45 * s, tireBottomY + 2.35 * s)
				local outBotY = math.max(bodyBottomY + 0.24 * s, tireBottomY + 0.65 * s)
				local outH = math.max(0.95 * s, outTopY - outBotY)
				local outX = sx * (meshW * 0.49)
				trim(kit, "WreckerOutriggerBeam" .. sideTag, Vector3.new(0.56 * s, 0.34 * s, 0.52 * s), CFrame.new(outX - sx * 0.14 * s, outTopY, outZ), craneSteel, Enum.Material.Metal)
				trim(kit, "WreckerOutriggerJack" .. sideTag, Vector3.new(0.38 * s, outH * 0.68, 0.38 * s), CFrame.new(outX, outBotY + outH * 0.54, outZ), hazardYellow, Enum.Material.Metal)
				chrome(
					kit,
					"WreckerOutriggerPiston" .. sideTag,
					Vector3.new(outH * 0.46, 0.22 * s, 0.22 * s),
					CFrame.new(outX, outBotY + outH * 0.24, outZ) * CFrame.Angles(0, 0, math.rad(90)),
					Enum.PartType.Cylinder
				)
				local foot = trim(kit, "WreckerOutriggerFoot" .. sideTag, Vector3.new(0.58 * s, 0.14 * s, 0.58 * s), CFrame.new(outX, outBotY, outZ), craneSteel, Enum.Material.DiamondPlate)
				Palette.applyDiamondPlate(foot)
			end

			-- Crane Turret Pedestal + Heavy Steel Cable Winch Drum with Chrome Flanges
			trim(kit, "CraneTurretBase", Vector3.new(0.68 * s, 2.15 * s, 2.15 * s), CFrame.new(0, turretY + 0.18 * s, turretZ) * CFrame.Angles(0, 0, math.rad(90)), craneSteel, Enum.Material.Metal).Shape = Enum.PartType.Cylinder
			local winchZ = turretZ + 0.55 * s
			local winchY = turretY + 0.52 * s
			kitAdd(
				kit,
				"Part",
				"WreckerWinchDrum",
				Vector3.new(1.36 * s, 0.78 * s, 0.78 * s),
				Color3.fromRGB(64, 72, 84),
				Enum.Material.DiamondPlate,
				CFrame.new(0, winchY, winchZ),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.18 }
			)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				chrome(
					kit,
					"WreckerWinchFlange" .. sideTag,
					Vector3.new(0.10 * s, 0.96 * s, 0.96 * s),
					CFrame.new(sx * 0.72 * s, winchY, winchZ),
					Enum.PartType.Cylinder
				)
			end

			-- Main Telescopic Boom + 3D Lattice Crane A-Frame Jib Rails & Diagonal Cross-Bracing
			local boomOrigin = Vector3.new(0, turretY + 0.48 * s, turretZ + 0.10 * s)
			local boomDir = Vector3.new(0, math.sin(boomPitch), math.cos(boomPitch))
			local boomCenter = boomOrigin + boomDir * (boomLen * 0.50)
			local boomCF = CFrame.new(boomCenter) * CFrame.Angles(boomPitch, 0, 0)

			secondaryPaint(
				kit,
				"WreckerCraneBoom",
				Vector3.new(0.92 * s, 0.78 * s, boomLen),
				boomCF,
				accentColor
			)

			-- Twin converging 3D A-frame tubular lattice jib legs + 4 diagonal lattice cross-braces
			local jibTip = boomOrigin + boomDir * (boomLen * 1.18)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local legStart = boomOrigin + Vector3.new(sx * 1.04 * s, -0.10 * s, 0.12 * s)
				local legEnd = jibTip + Vector3.new(sx * 0.34 * s, 0.04 * s, 0)
				local legLen = (legEnd - legStart).Magnitude
				kitAdd(
					kit,
					"Part",
					"WreckerAFrameLeg" .. sideTag,
					Vector3.new(legLen, 0.22 * s, 0.22 * s),
					craneSteel,
					Enum.Material.Metal,
					CFrame.lookAt(legStart:Lerp(legEnd, 0.5), legEnd) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
				)
			end
			for bIdx = 1, 4 do
				local t0 = (bIdx - 1) * 0.22 + 0.10
				local t1 = t0 + 0.20
				local signX = if bIdx % 2 == 1 then 1 else -1
				local pA = boomOrigin + boomDir * (boomLen * t0) + Vector3.new(-signX * (0.98 - t0 * 0.52) * s, 0.36 * s, 0)
				local pB = boomOrigin + boomDir * (boomLen * t1) + Vector3.new(signX * (0.98 - t1 * 0.52) * s, 0.36 * s, 0)
				kitAdd(
					kit,
					"Part",
					"WreckerLatticeCrossBrace_" .. tostring(bIdx),
					Vector3.new((pB - pA).Magnitude, 0.12 * s, 0.12 * s),
					hazardYellow,
					Enum.Material.Metal,
					CFrame.lookAt(pA:Lerp(pB, 0.5), pB) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.18 }
				)
			end

			-- Hydraulic Lift Cylinder (dark-steel barrel + gleaming chrome piston rod supporting boom belly)
			local hydBot = Vector3.new(0, turretY + 0.08 * s, turretZ + 1.55 * s)
			local hydTop = boomOrigin + boomDir * (boomLen * 0.54) + Vector3.new(0, -0.36 * s, 0)
			local hydLen = (hydTop - hydBot).Magnitude
			kitAdd(
				kit,
				"Part",
				"WreckerHydraulicBarrel",
				Vector3.new(hydLen * 0.58, 0.44 * s, 0.44 * s),
				craneSteel,
				Enum.Material.Metal,
				CFrame.lookAt(hydBot:Lerp(hydTop, 0.28), hydTop) * CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
			)
			chrome(
				kit,
				"WreckerHydraulicPiston",
				Vector3.new(hydLen * 0.60, 0.26 * s, 0.26 * s),
				CFrame.lookAt(hydBot:Lerp(hydTop, 0.68), hydTop) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)

			local innerJib = trim(
				kit,
				"WreckerCraneInnerJib",
				Vector3.new(0.64 * s, 0.54 * s, boomLen * 0.44),
				CFrame.new(boomOrigin + boomDir * (boomLen * 0.98)) * CFrame.Angles(boomPitch, 0, 0)
			)
			Palette.applyCarbonSteel(innerJib)

			-- Boom-tip Pulley Sheave Wheel, Top Winch Stay Cable, Vertical Steel Cable & Forged Wrecking Hook Block
			chrome(kit, "WreckerJibPulleySheave", Vector3.new(0.26 * s, 0.68 * s, 0.68 * s), CFrame.new(jibTip), Enum.PartType.Cylinder)
			local drumTop = Vector3.new(0, winchY + 0.36 * s, winchZ)
			local stayTarget = jibTip + Vector3.new(0, 0.28 * s, 0)
			kitAdd(
				kit,
				"Part",
				"WreckerOverheadWinchCable",
				Vector3.new((stayTarget - drumTop).Magnitude, 0.08 * s, 0.08 * s),
				Color3.fromRGB(72, 80, 94),
				Enum.Material.Metal,
				CFrame.lookAt(drumTop:Lerp(stayTarget, 0.5), stayTarget) * CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.22 }
			)
			local tipY = jibTip.Y
			local tipZ = jibTip.Z
			trim(kit, "WreckerWinchCable", Vector3.new(0.10 * s, 2.10 * s, 0.10 * s), CFrame.new(0, tipY - 1.05 * s, tipZ))
			local hookBlock = trim(kit, "WreckerSiegeHookBlock", Vector3.new(0.84 * s, 0.88 * s, 0.84 * s), CFrame.new(0, tipY - 2.15 * s, tipZ), hazardYellow, Enum.Material.DiamondPlate)
			hookBlock.Reflectance = 0.16
			chrome(kit, "WreckerForgedHook", Vector3.new(0.20 * s, 0.62 * s, 0.46 * s), CFrame.new(0, tipY - 2.78 * s, tipZ + 0.08 * s) * CFrame.Angles(math.rad(18), 0, 0))
		elseif cfg.Id == "ApexLeviathan" then
			-- Flagship Leviathan Twin-Track: sculpted dorsal armored command spine, twin shoulder siege plasma rail-barrels (offset clear of central DefenderRoofTurret), angled front composite breach prow with 24K gold trim & twin rear armored turbine exhausts!
			local goldTrimColor = Color3.fromRGB(224, 178, 48)
			local stealthGunmetal = Color3.fromRGB(36, 42, 54)
			local softHud = Palette.darken(accentColor, 0.78)

			-- Angled front composite breach prow with 24K gold trim
			local prowY = bodyBottomY + 0.96 * s
			local prowZ = -meshL * 0.5 - 0.40 * s
			trimWedge(kit, "LeviathanBreachProwCenter", Vector3.new(meshW * 0.44, 1.85 * s, 1.48 * s), CFrame.new(0, prowY, prowZ - 0.12 * s), stealthGunmetal, Enum.Material.Metal)
			neon(kit, "LeviathanProwOpticSlit", Vector3.new(meshW * 0.34, 0.12 * s, 0.14 * s), CFrame.new(0, prowY + 0.28 * s, prowZ - 0.72 * s), softHud)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trimWedge(
					kit,
					"LeviathanBreachCheek" .. sideTag,
					Vector3.new(meshW * 0.32, 1.65 * s, 1.24 * s),
					CFrame.new(sx * (meshW * 0.32), prowY - 0.06 * s, prowZ + 0.08 * s) * CFrame.Angles(0, math.rad(-sx * 18), 0),
					stealthGunmetal,
					Enum.Material.Metal
				)
				kitAdd(
					kit,
					"Part",
					"LeviathanProwGoldTrim" .. sideTag,
					Vector3.new(meshW * 0.34, 0.18 * s, 0.22 * s),
					goldTrimColor,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.31), prowY + 0.52 * s, prowZ + 0.04 * s) * CFrame.Angles(0, math.rad(-sx * 18), 0),
					{ Reflectance = 0.30 }
				)
			end

			-- Sculpted dorsal armored command spine (split fore/aft so central DefenderRoofTurret at Z=0 sits unobstructed!)
			trimWedge(kit, "LeviathanDorsalSpineFore", Vector3.new(1.45 * s, 0.42 * s, 2.35 * s), CFrame.new(0, meshTopY + 0.14 * s, -meshL * 0.18), stealthGunmetal, Enum.Material.Metal)
			trimWedge(kit, "LeviathanDorsalSpineAft", Vector3.new(1.55 * s, 0.48 * s, 3.10 * s), CFrame.new(0, meshTopY + 0.16 * s, meshL * 0.24) * CFrame.Angles(0, math.rad(180), 0), stealthGunmetal, Enum.Material.Metal)
			kitAdd(kit, "Part", "LeviathanSpineGoldCrest", Vector3.new(0.24 * s, 0.12 * s, 2.80 * s), goldTrimColor, Enum.Material.Metal, CFrame.new(0, meshTopY + 0.40 * s, meshL * 0.24), { Reflectance = 0.30 })

			-- Twin low-profile shoulder-mounted forward siege plasma rail-barrels + twin rear armored turbine exhausts
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local shX = sx * (meshW * 0.31)
				local shY = meshTopY - 0.12 * s
				local shZ = -meshL * 0.12
				trim(kit, "LeviathanShoulderSponson" .. sideTag, Vector3.new(0.92 * s, 0.52 * s, 1.85 * s), CFrame.new(shX, shY, shZ), stealthGunmetal, Enum.Material.Metal)
				kitAdd(
					kit,
					"Part",
					"LeviathanSiegePlasmaBarrel" .. sideTag,
					Vector3.new(2.35 * s, 0.24 * s, 0.24 * s),
					Color3.fromRGB(26, 30, 40),
					Enum.Material.Metal,
					CFrame.new(shX, shY + 0.04 * s, shZ - 1.85 * s) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.20 }
				)
				kitAdd(
					kit,
					"Part",
					"LeviathanSiegeGoldCollar" .. sideTag,
					Vector3.new(0.26 * s, 0.32 * s, 0.32 * s),
					goldTrimColor,
					Enum.Material.Metal,
					CFrame.new(shX, shY + 0.04 * s, shZ - 1.05 * s) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.30 }
				)
				neon(
					kit,
					"LeviathanSiegePlasmaMuzzle" .. sideTag,
					Vector3.new(0.18 * s, 0.20 * s, 0.20 * s),
					CFrame.new(shX, shY + 0.04 * s, shZ - 3.04 * s) * CFrame.Angles(0, math.rad(90), 0),
					softHud,
					Enum.PartType.Cylinder
				)

				local turbineHousing = trim(
					kit,
					"LeviathanTurbineVent" .. sideTag,
					Vector3.new(0.95 * s, 1.52 * s, 1.52 * s),
					CFrame.new(sx * (meshW * 0.22), meshBottomY + meshH * 0.44, meshL * 0.5 - 0.18 * s) * CFrame.Angles(0, math.rad(90), 0),
					nil,
					Enum.Material.Metal
				)
				turbineHousing.Shape = Enum.PartType.Cylinder
				Palette.applyCarbonSteel(turbineHousing)

				local goldRing = kitAdd(
					kit,
					"Part",
					"LeviathanTurbineRing" .. sideTag,
					Vector3.new(0.22 * s, 1.38 * s, 1.38 * s),
					goldTrimColor,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.22), meshBottomY + meshH * 0.44, meshL * 0.5 + 0.22 * s) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.30 }
				)
				local _ = goldRing

				local turbineCore = neon(
					kit,
					"LeviathanTurbineCore" .. sideTag,
					Vector3.new(0.14 * s, 0.90 * s, 0.90 * s),
					CFrame.new(sx * (meshW * 0.22), meshBottomY + meshH * 0.44, meshL * 0.5 + 0.26 * s) * CFrame.Angles(0, math.rad(90), 0),
					softHud,
					Enum.PartType.Cylinder
				)
				turbineCore:SetAttribute("NeonTrimCandidate", true)
				turbineCore:SetAttribute("AlwaysNeon", true)
			end
		elseif cfg.Id == "CyberHover" then
			-- 4 glowing cyan vector-thrust hover pods around the wheel wells + twin forward plasma nose emitters + neon-cyan cockpit trim
			local cyanGlow = Color3.fromRGB(48, 224, 248)
			local hoverPodY = wheelY + 0.12 * s
			local hoverCorners = {
				{ Tag = "FL", SX = -1, Z = -visualWbZ },
				{ Tag = "FR", SX = 1, Z = -visualWbZ },
				{ Tag = "RL", SX = -1, Z = visualWbZ },
				{ Tag = "RR", SX = 1, Z = visualWbZ },
			}
			for _, pod in ipairs(hoverCorners) do
				local px = pod.SX * (meshW * 0.44)
				local shroud = trim(
					kit,
					"HoverVectorShroud_" .. pod.Tag,
					Vector3.new(0.72 * s, 1.92 * s, 1.92 * s),
					CFrame.new(px, hoverPodY, pod.Z) * CFrame.Angles(0, 0, math.rad(90)) * CFrame.Angles(math.rad(pod.SX * 10), 0, 0),
					Color3.fromRGB(38, 46, 60),
					Enum.Material.Metal
				)
				shroud.Shape = Enum.PartType.Cylinder
				shroud.Reflectance = 0.18
				shroud.CastShadow = false

				local coreRing = neon(
					kit,
					"HoverVectorCore_" .. pod.Tag,
					Vector3.new(0.18 * s, 1.54 * s, 1.54 * s),
					CFrame.new(px, hoverPodY - 0.24 * s, pod.Z) * CFrame.Angles(0, 0, math.rad(90)),
					cyanGlow,
					Enum.PartType.Cylinder
				)
				coreRing.CastShadow = false
				addPointLight(coreRing, cyanGlow, 7, 0.75)

				trim(
					kit,
					"HoverStrutArm_" .. pod.Tag,
					Vector3.new(0.54 * s, 0.22 * s, 0.46 * s),
					CFrame.new(pod.SX * (meshW * 0.34), hoverPodY + 0.14 * s, pod.Z),
					Color3.fromRGB(44, 52, 66),
					Enum.Material.Metal
				)
			end
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trim(
					kit,
					"PlasmaNoseHousing" .. sideTag,
					Vector3.new(1.05 * s, 0.26 * s, 0.26 * s),
					CFrame.new(sx * (meshW * 0.22), hlY - 0.08 * s, -meshL * 0.5 - 0.14 * s) * CFrame.Angles(0, math.rad(90), 0),
					Color3.fromRGB(40, 48, 62),
					Enum.Material.Metal
				).Shape = Enum.PartType.Cylinder
				neon(
					kit,
					"PlasmaNoseEmitter" .. sideTag,
					Vector3.new(0.22 * s, 0.18 * s, 0.18 * s),
					CFrame.new(sx * (meshW * 0.22), hlY - 0.08 * s, -meshL * 0.5 - 0.62 * s) * CFrame.Angles(0, math.rad(90), 0),
					cyanGlow,
					Enum.PartType.Cylinder
				)
				neon(
					kit,
					"CyberCanopyTrim" .. sideTag,
					Vector3.new(0.06 * s, 0.07 * s, sideSpanZ * 1.04),
					CFrame.new(sx * (cabVisorW * 0.49), cabVisorY + cabVisorH * 0.36, (cabFrontZ + cabRearZ) * 0.5),
					cyanGlow
				)
				-- Swept forward aero canard winglets + twin rear vector-thrust plasma afterburner nozzles
				trimWedge(
					kit,
					"CyberForwardCanard" .. sideTag,
					Vector3.new(0.56 * s, 0.09 * s, 0.88 * s),
					CFrame.new(sx * (meshW * 0.46), bodyBottomY + 0.32 * s, -meshL * 0.38)
						* CFrame.Angles(math.rad(-10), math.rad(-sx * 24), math.rad(sx * 8)),
					Color3.fromRGB(32, 42, 56),
					Enum.Material.Metal
				).CastShadow = false

				local nozShroud = trim(
					kit,
					"CyberRearNozzleShroud" .. sideTag,
					Vector3.new(0.84 * s, 0.72 * s, 0.72 * s),
					CFrame.new(sx * (meshW * 0.21), bodyBottomY + 0.48 * s, meshL * 0.5 - 0.12 * s) * CFrame.Angles(0, math.rad(90), 0),
					Color3.fromRGB(30, 38, 52),
					Enum.Material.Metal
				)
				nozShroud.Shape = Enum.PartType.Cylinder
				nozShroud.CastShadow = false
				neon(
					kit,
					"CyberRearNozzleCore" .. sideTag,
					Vector3.new(0.16 * s, 0.50 * s, 0.50 * s),
					CFrame.new(sx * (meshW * 0.21), bodyBottomY + 0.48 * s, meshL * 0.5 + 0.26 * s) * CFrame.Angles(0, math.rad(90), 0),
					cyanGlow,
					Enum.PartType.Cylinder
				).CastShadow = false
			end
			trimWedge(
				kit,
				"CyberDorsalStabilizerFin",
				Vector3.new(0.09 * s, 0.58 * s, meshL * 0.24),
				CFrame.new(0, meshTopY + 0.06 * s, meshL * 0.24) * CFrame.Angles(0, math.rad(180), 0),
				Color3.fromRGB(28, 36, 50),
				Enum.Material.Metal
			).CastShadow = false
		elseif cfg.Id == "PhantomBuggy" then
			-- Angular stealth aero-fins, violet/cyan stealth core vents, twin rear rocket thrusters & active stealth trim
			local violetGlow = Color3.fromRGB(148, 76, 248)
			local cyanAccent = Color3.fromRGB(48, 222, 246)
			local obsidianTrim = Color3.fromRGB(24, 28, 36)

			trimWedge(
				kit,
				"PhantomDorsalAeroFin",
				Vector3.new(0.10 * s, 0.62 * s, meshL * 0.26),
				CFrame.new(0, meshTopY + 0.08 * s, meshL * 0.18) * CFrame.Angles(0, math.rad(180), 0),
				obsidianTrim,
				Enum.Material.Metal
			)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trimWedge(
					kit,
					"PhantomQuarterFin" .. sideTag,
					Vector3.new(0.10 * s, 0.56 * s, 1.45 * s),
					CFrame.new(sx * (meshW * 0.41), meshTopY - 0.32 * s, meshL * 0.34) * CFrame.Angles(0, math.rad(180), 0),
					obsidianTrim,
					Enum.Material.Metal
				)
				neon(
					kit,
					"PhantomCoreVent" .. sideTag,
					Vector3.new(0.08 * s, 0.12 * s, meshL * 0.30),
					CFrame.new(sx * (meshW * 0.46), bodyBottomY + meshH * 0.36, 0.10 * s),
					violetGlow
				)
				neon(
					kit,
					"PhantomStealthBlade" .. sideTag,
					Vector3.new(0.07 * s, 0.06 * s, meshL * 0.58),
					CFrame.new(sx * (meshW * 0.47), bodyBottomY + 0.12 * s, 0),
					cyanAccent
				)
			end

			local boosterTpl = findWODMeshTemplate(meshTemplates, "Kit_TwinRocketBoosters")
			if boosterTpl then
				local thrusters = boosterTpl:Clone()
				thrusters.Name = "PhantomTwinRocketThrusters"
				thrusters.Size = Vector3.new(meshW * 0.56, 1.18 * s, meshL * 0.24)
				thrusters.Anchored = false
				thrusters.CanCollide = false
				thrusters.CanQuery = false
				thrusters.CanTouch = false
				thrusters.Massless = true
				thrusters.CastShadow = false
				thrusters.Parent = model
				placeAndWeld(chassis, thrusters, CFrame.new(0, meshTopY - 0.26 * s, meshL * 0.32) * CFrame.Angles(0, math.rad(180), 0))
				kit.PartCount += 1
			else
				for _, sx in ipairs({ -1, 1 }) do
					local sideTag = if sx < 0 then "L" else "R"
					local pod = trim(
						kit,
						"PhantomRocketPod" .. sideTag,
						Vector3.new(1.85 * s, 0.68 * s, 0.68 * s),
						CFrame.new(sx * (meshW * 0.18), meshTopY - 0.24 * s, meshL * 0.34) * CFrame.Angles(0, math.rad(90), 0),
						obsidianTrim,
						Enum.Material.Metal
					)
					pod.Shape = Enum.PartType.Cylinder
				end
			end
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				neon(
					kit,
					"PhantomThrusterCore" .. sideTag,
					Vector3.new(0.16 * s, 0.46 * s, 0.46 * s),
					CFrame.new(sx * (meshW * 0.17), meshTopY - 0.24 * s, meshL * 0.45) * CFrame.Angles(0, math.rad(90), 0),
					violetGlow,
					Enum.PartType.Cylinder
				)
			end
		elseif cfg.Id == "GoldenDozer" then
			-- Heavy electrified plasma-edged V-plow, armored roof floodlights & royal obsidian-gold trim
			local gold24K = Color3.fromRGB(238, 188, 56)
			local obsidianRoyal = Color3.fromRGB(26, 30, 38)
			local plasmaCyan = Color3.fromRGB(56, 226, 250)
			local vPlowZ = -meshL * 0.5 - 0.48 * s
			local vPlowY = bodyBottomY + 0.92 * s
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local wing = kitAdd(
					kit,
					"WedgePart",
					"GoldenVPlowWing" .. sideTag,
					Vector3.new(meshW * 0.54, 2.15 * s, 1.15 * s),
					gold24K,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.24), vPlowY, vPlowZ + 0.18 * s) * CFrame.Angles(0, math.rad(-sx * 20), 0),
					{ Reflectance = 0.28 }
				)
				local _ = wing
				trim(
					kit,
					"GoldenVPlowObsidianRib" .. sideTag,
					Vector3.new(meshW * 0.50, 0.28 * s, 0.26 * s),
					CFrame.new(sx * (meshW * 0.24), vPlowY + 0.58 * s, vPlowZ + 0.16 * s) * CFrame.Angles(0, math.rad(-sx * 20), 0),
					obsidianRoyal,
					Enum.Material.Metal
				)
				neon(
					kit,
					"GoldenVPlowPlasmaEdge" .. sideTag,
					Vector3.new(meshW * 0.52, 0.16 * s, 0.18 * s),
					CFrame.new(sx * (meshW * 0.24), vPlowY - 0.96 * s, vPlowZ - 0.28 * s) * CFrame.Angles(0, math.rad(-sx * 20), 0),
					plasmaCyan
				)
			end
			kitAdd(
				kit,
				"WedgePart",
				"GoldenVPlowCenterProw",
				Vector3.new(0.56 * s, 2.35 * s, 1.48 * s),
				obsidianRoyal,
				Enum.Material.Metal,
				CFrame.new(0, vPlowY + 0.04 * s, vPlowZ - 0.16 * s),
				{ Reflectance = 0.18 }
			)
			-- Armored roof floodlight rack (set forward on cab brow so central roof turret has 100% clear rotation!)
			local rackY = meshTopY + 0.16 * s
			local rackZ = -meshL * 0.17
			trim(kit, "GoldenRoofFloodRack", Vector3.new(meshW * 0.62, 0.16 * s, 0.28 * s), CFrame.new(0, rackY, rackZ), obsidianRoyal, Enum.Material.Metal)
			for idx, fx in ipairs({ -0.24, -0.08, 0.08, 0.24 }) do
				kitAdd(
					kit,
					"Part",
					"GoldenFloodHousing_" .. tostring(idx),
					Vector3.new(0.52 * s, 0.36 * s, 0.34 * s),
					gold24K,
					Enum.Material.Metal,
					CFrame.new(meshW * fx, rackY + 0.22 * s, rackZ),
					{ Reflectance = 0.28, CastShadow = false }
				)
				local floodLens = neon(
					kit,
					"GoldenFloodLens_" .. tostring(idx),
					Vector3.new(0.42 * s, 0.24 * s, 0.08 * s),
					CFrame.new(meshW * fx, rackY + 0.22 * s, rackZ - 0.16 * s),
					Palette.Styles.HeadlightLens.Color
				)
				Palette.applyHeadlightLens(floodLens)
			end
		elseif cfg.Id == "AlienMechAPC" then
			-- Glowing emerald/cyan xeno-reactor side conduits, reinforced front breach ram & heavy tactical sensor mast
			local xenoEmerald = Color3.fromRGB(46, 236, 156)
			local xenoCyan = Color3.fromRGB(52, 224, 248)
			local xenoArmor = Color3.fromRGB(34, 44, 52)

			-- Reinforced front breach ram
			local ramY = bodyBottomY + 0.88 * s
			local ramZ = -meshL * 0.5 - 0.34 * s
			trimWedge(kit, "XenoBreachRamMain", Vector3.new(meshW * 0.84, 1.45 * s, 1.05 * s), CFrame.new(0, ramY, ramZ), xenoArmor, Enum.Material.Metal)
			neon(kit, "XenoBreachRamCore", Vector3.new(meshW * 0.68, 0.14 * s, 0.16 * s), CFrame.new(0, ramY - 0.24 * s, ramZ - 0.44 * s), xenoEmerald)

			-- Flush side xeno-reactor energy conduits (snug against hull sides -- zero sideways fender overhang!)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local sideX = sx * (meshW * 0.485)
				trim(
					kit,
					"XenoConduitShroud" .. sideTag,
					Vector3.new(0.18 * s, 0.46 * s, meshL * 0.48),
					CFrame.new(sideX, bodyBottomY + meshH * 0.46, 0.06 * s),
					xenoArmor,
					Enum.Material.Metal
				)
				neon(
					kit,
					"XenoReactorConduit" .. sideTag,
					Vector3.new(0.08 * s, 0.14 * s, meshL * 0.44),
					CFrame.new(sideX + sx * (0.06 * s), bodyBottomY + meshH * 0.50, 0.06 * s),
					xenoEmerald
				)
				neon(
					kit,
					"XenoAuxConduit" .. sideTag,
					Vector3.new(0.07 * s, 0.09 * s, meshL * 0.38),
					CFrame.new(sideX + sx * (0.06 * s), bodyBottomY + meshH * 0.39, 0.06 * s),
					xenoCyan
				)
			end

			-- Heavy tactical sensor mast mounted on rear-right roof deck (clear of central roof RWS turret!)
			local mastX = meshW * 0.28
			local mastZ = meshL * 0.30
			trim(
				kit,
				"XenoSensorMastPylon",
				Vector3.new(0.22 * s, 1.25 * s, 0.28 * s),
				CFrame.new(mastX, meshTopY + 0.55 * s, mastZ) * CFrame.Angles(math.rad(-10), 0, 0),
				xenoArmor,
				Enum.Material.Metal
			)
			trim(
				kit,
				"XenoSensorRadarArray",
				Vector3.new(1.15 * s, 0.34 * s, 0.26 * s),
				CFrame.new(mastX, meshTopY + 1.18 * s, mastZ + 0.08 * s),
				xenoArmor,
				Enum.Material.Metal
			)
			neon(
				kit,
				"XenoSensorOpticEye",
				Vector3.new(0.76 * s, 0.12 * s, 0.08 * s),
				CFrame.new(mastX, meshTopY + 1.18 * s, mastZ - 0.06 * s),
				xenoEmerald
			)
		elseif cfg.Id == "ValkyrieBuggy" then
			-- Valkyrie Recon Buggy (ArmoredReconBuggy): front alloy bash skid-plate + winch drum + amber fog pods, hood louver, 4 visible coilover shocks, angled rear spare tire & roof twin rapid turret!
			local tacDark = Color3.fromRGB(28, 34, 42)
			local reconCyan = Color3.fromRGB(64, 224, 255)
			local coilRed = Color3.fromRGB(214, 42, 48)
			local winchZ = -meshL * 0.5 - 0.24 * s
			local winchY = bodyBottomY + 0.56 * s
			trim(kit, "ValkyrieWinchBar", Vector3.new(meshW * 0.72, 0.34 * s, 0.56 * s), CFrame.new(0, winchY, winchZ), tacDark, Enum.Material.Metal)
			chrome(kit, "ValkyrieWinchDrum", Vector3.new(0.96 * s, 0.26 * s, 0.26 * s), CFrame.new(0, winchY + 0.04 * s, winchZ - 0.14 * s), Enum.PartType.Cylinder)
			kitAdd(
				kit,
				"WedgePart",
				"ValkyrieFrontSkidPlate",
				Vector3.new(meshW * 0.52, 0.36 * s, 0.62 * s),
				Color3.fromRGB(148, 158, 172),
				Enum.Material.Metal,
				CFrame.new(0, bodyBottomY + 0.22 * s, winchZ + 0.10 * s) * CFrame.Angles(math.rad(180), 0, 0),
				{ Reflectance = 0.22, CastShadow = false }
			)
			trimWedge(kit, "ValkyrieHoodVent", Vector3.new(meshW * 0.30, 0.12 * s, 1.15 * s), CFrame.new(0, meshBottomY + meshH * 0.56, -meshL * 0.24), tacDark, Enum.Material.DiamondPlate).CastShadow = false

			-- 4 visible off-road crimson coilover suspension struts inside the open buggy wheel arches
			for _, cSpec in ipairs({
				{ Tag = "FL", SX = -1, Z = -visualWbZ },
				{ Tag = "FR", SX = 1, Z = -visualWbZ },
				{ Tag = "RL", SX = -1, Z = visualWbZ },
				{ Tag = "RR", SX = 1, Z = visualWbZ },
			}) do
				local sTop = Vector3.new(cSpec.SX * (meshW * 0.26), bodyBottomY + 0.88 * s, cSpec.Z * 0.90)
				local sBot = Vector3.new(cSpec.SX * (meshW * 0.36), wheelY + 0.18 * s, cSpec.Z)
				local sLen = math.max(0.65 * s, (sBot - sTop).Magnitude)
				kitAdd(
					kit,
					"Part",
					"ValkyrieCoilShock_" .. cSpec.Tag,
					Vector3.new(sLen * 0.72, 0.26 * s, 0.26 * s),
					coilRed,
					Enum.Material.Metal,
					CFrame.lookAt(sTop:Lerp(sBot, 0.42), sBot) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.22, CastShadow = false }
				)
			end

			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local fog = neon(
					kit,
					"ValkyrieFogPod" .. sideTag,
					Vector3.new(0.10 * s, 0.26 * s, 0.26 * s),
					CFrame.new(sx * (meshW * 0.24), winchY + 0.24 * s, winchZ - 0.16 * s) * CFrame.Angles(0, math.rad(90), 0),
					SIGNAL_COLOR,
					Enum.PartType.Cylinder
				)
				Palette.applyAmberSignal(fog)
				fog.CastShadow = false

				trim(
					kit,
					"ValkyrieExoRail" .. sideTag,
					Vector3.new(0.16 * s, 0.16 * s, sideSpanZ * 1.18),
					CFrame.new(sx * (meshW * 0.40), meshTopY - 0.04 * s, (cabFrontZ + cabRearZ) * 0.5),
					tacDark,
					Enum.Material.Metal
				)
				trim(
					kit,
					"ValkyrieWhipAntenna" .. sideTag,
					Vector3.new(0.06 * s, 1.45 * s, 0.06 * s),
					CFrame.new(sx * (meshW * 0.34), meshTopY + 0.58 * s, meshL * 0.38) * CFrame.Angles(math.rad(-14), 0, 0),
					tacDark,
					Enum.Material.Metal
				)
			end

			-- Angled rear baja spare off-road tire carrier
			local rSpareCF = CFrame.new(0, meshBottomY + meshH * 0.56, meshL * 0.46) * CFrame.Angles(math.rad(32), 0, 0) * CFrame.Angles(0, math.rad(90), 0)
			local rSpare = kitAdd(kit, "Part", "ValkyrieRearSpareTire", Vector3.new(0.68 * s, wheelDiameter * 0.80, wheelDiameter * 0.80), TIRE_RUBBER_COLOR, MAT_RUBBER, rSpareCF, { Shape = Enum.PartType.Cylinder })
			applyLiftedTire(rSpare, 2)
			chrome(kit, "ValkyrieRearSpareHub", Vector3.new(0.74 * s, wheelDiameter * 0.38, wheelDiameter * 0.38), rSpareCF, Enum.PartType.Cylinder)

			-- Roof Twin Rapid Recon Turret (with armored ammo drum & twin muzzle brakes)
			local tBaseY = meshTopY + 0.16 * s
			local tBaseZ = meshL * 0.16
			trim(kit, "ValkyrieTurretRing", Vector3.new(0.20 * s, 1.46 * s, 1.46 * s), CFrame.new(0, tBaseY, tBaseZ) * CFrame.Angles(0, 0, math.rad(90)), tacDark, Enum.Material.Metal).Shape = Enum.PartType.Cylinder
			trim(kit, "ValkyrieTurretPod", Vector3.new(1.06 * s, 0.42 * s, 1.24 * s), CFrame.new(0, tBaseY + 0.28 * s, tBaseZ), Color3.fromRGB(46, 56, 68), Enum.Material.Metal)
			trim(kit, "ValkyrieTurretAmmoBox", Vector3.new(0.38 * s, 0.36 * s, 0.68 * s), CFrame.new(-0.72 * s, tBaseY + 0.28 * s, tBaseZ + 0.04 * s), tacDark, Enum.Material.DiamondPlate)
			neon(kit, "ValkyrieTurretOptic", Vector3.new(0.46 * s, 0.14 * s, 0.08 * s), CFrame.new(0, tBaseY + 0.34 * s, tBaseZ - 0.62 * s), reconCyan)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local barrel = trim(
					kit,
					"ValkyrieRapidBarrel" .. sideTag,
					Vector3.new(1.48 * s, 0.13 * s, 0.13 * s),
					CFrame.new(sx * 0.24 * s, tBaseY + 0.28 * s, tBaseZ - 1.18 * s) * CFrame.Angles(0, math.rad(90), 0),
					tacDark,
					Enum.Material.Metal
				)
				barrel.Shape = Enum.PartType.Cylinder
				chrome(
					kit,
					"ValkyrieRapidMuzzleBrake" .. sideTag,
					Vector3.new(0.22 * s, 0.18 * s, 0.18 * s),
					CFrame.new(sx * 0.24 * s, tBaseY + 0.28 * s, tBaseZ - 1.94 * s) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)
			end
		elseif cfg.Id == "InterceptorAPC" then
			-- Vanguard 6x6 Tactical APC: angled sloped glacis armor, reactive ERA skirts & heavy twin flak turret
			local eraSlate = Color3.fromRGB(44, 56, 70)
			local flakSteel = Color3.fromRGB(30, 38, 48)
			local tacBlue = Color3.fromRGB(92, 218, 255)
			trimWedge(kit, "VanguardSlopedGlacis", Vector3.new(meshW * 0.86, 1.15 * s, 1.18 * s), CFrame.new(0, bodyBottomY + 0.92 * s, -meshL * 0.5 - 0.32 * s), eraSlate, Enum.Material.Metal)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				for bIdx = 1, 4 do
					local bz = -meshL * 0.30 + (bIdx - 1) * (meshL * 0.20)
					trim(
						kit,
						string.format("VanguardERASkirt_%s_%d", sideTag, bIdx),
						Vector3.new(0.22 * s, 0.68 * s, meshL * 0.17),
						CFrame.new(sx * (meshW * 0.49), bodyBottomY + 0.72 * s, bz) * CFrame.Angles(0, 0, math.rad(-sx * 10)),
						eraSlate,
						Enum.Material.DiamondPlate
					)
				end
			end
			local flakY = meshTopY + 0.18 * s
			local flakZ = meshL * 0.18
			trim(kit, "VanguardFlakTurretHull", Vector3.new(1.56 * s, 0.56 * s, 1.72 * s), CFrame.new(0, flakY + 0.26 * s, flakZ), eraSlate, Enum.Material.Metal)
			neon(kit, "VanguardFlakRadarStrip", Vector3.new(0.76 * s, 0.12 * s, 0.10 * s), CFrame.new(0, flakY + 0.44 * s, flakZ - 0.86 * s), tacBlue)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local barrel = trim(
					kit,
					"VanguardFlakCannon" .. sideTag,
					Vector3.new(1.95 * s, 0.18 * s, 0.18 * s),
					CFrame.new(sx * 0.36 * s, flakY + 0.28 * s, flakZ - 1.56 * s) * CFrame.Angles(0, math.rad(90), 0),
					flakSteel,
					Enum.Material.Metal
				)
				barrel.Shape = Enum.PartType.Cylinder
			end
		elseif cfg.Id == "CryoHalftrack" then
			-- Frostbite Armored Halftrack: rear 3D articulated halftrack bogies + twin glowing pressurized cryo tanks in steel saddles & cryo-beam turret
			local bogieSteel = Color3.fromRGB(44, 52, 64)
			local frostArmor = Color3.fromRGB(64, 86, 112)
			local cryoCyan = Color3.fromRGB(115, 238, 255)
			local bogieCenterZ = visualWbZ * 0.76
			local bogieSpanZ = wheelDiameter * 1.95
			local botTrackY = math.max(wheelY - wheelR * 0.84, tireBottomY + 0.19 * s)
			local topTrackY = wheelY + wheelR * 0.86
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local bx = sx * (meshW * 0.46)
				trim(kit, "HalftrackBogieBeam" .. sideTag, Vector3.new(wheelWidth * 0.78, wheelR * 0.68, bogieSpanZ), CFrame.new(bx, wheelY, bogieCenterZ), bogieSteel, Enum.Material.Metal)
				kitAdd(kit, "Part", "HalftrackTrunnionPin" .. sideTag, Vector3.new(wheelWidth * 1.12, 0.44 * s, 0.44 * s), frostArmor, Enum.Material.Metal, CFrame.new(bx, wheelY + 0.14 * s, bogieCenterZ), { Shape = Enum.PartType.Cylinder, Reflectance = 0.20 })
				trim(kit, "HalftrackFenderShroud" .. sideTag, Vector3.new(wheelWidth * 1.06, 0.18 * s, bogieSpanZ + 0.85 * s), CFrame.new(bx, topTrackY + 0.24 * s, bogieCenterZ), frostArmor, Enum.Material.Metal)
				trim(kit, "HalftrackTrackTop" .. sideTag, Vector3.new(wheelWidth * 0.96, 0.18 * s, bogieSpanZ + 0.4 * s), CFrame.new(bx, topTrackY, bogieCenterZ), bogieSteel, Enum.Material.DiamondPlate)
				trim(kit, "HalftrackTrackBot" .. sideTag, Vector3.new(wheelWidth * 0.96, 0.18 * s, bogieSpanZ + 0.3 * s), CFrame.new(bx, botTrackY, bogieCenterZ), bogieSteel, Enum.Material.DiamondPlate)
				for _, endSign in ipairs({ -1, 1 }) do
					local wrapZ = bogieCenterZ + endSign * (bogieSpanZ * 0.54)
					trim(
						kit,
						string.format("HalftrackTrackWrap_%s_%d", sideTag, endSign),
						Vector3.new(wheelWidth * 0.94, wheelDiameter * 0.64, 0.20 * s),
						CFrame.new(bx, (topTrackY + botTrackY) * 0.5, wrapZ) * CFrame.Angles(math.rad(-endSign * 14), 0, 0),
						bogieSteel,
						Enum.Material.DiamondPlate
					)
				end
				for _, endOff in ipairs({ -bogieSpanZ * 0.48, 0, bogieSpanZ * 0.48 }) do
					local roller = trim(
						kit,
						string.format("HalftrackSprocket_%s_%d", sideTag, math.floor(endOff * 10)),
						Vector3.new(wheelWidth * 0.92, wheelDiameter * 0.80, wheelDiameter * 0.80),
						CFrame.new(bx, wheelY + 0.04 * s, bogieCenterZ + endOff),
						bogieSteel,
						Enum.Material.Metal
					)
					roller.Shape = Enum.PartType.Cylinder
					kitAdd(
						kit,
						"Part",
						string.format("HalftrackSprocketHub_%s_%d", sideTag, math.floor(endOff * 10)),
						Vector3.new(wheelWidth * 1.06, wheelDiameter * 0.38, wheelDiameter * 0.38),
						frostArmor,
						Enum.Material.Metal,
						CFrame.new(bx + sx * (0.03 * s), wheelY + 0.04 * s, bogieCenterZ + endOff),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.22 }
					)
				end

				-- Twin glowing pressurized cryo tanks with dark-steel containment rings, cradle & chrome pressure manifold
				local tankX = sx * (meshW * 0.24)
				local tankY = bedFloorY + 0.50 * s
				local tankZ = meshL * 0.22
				trim(kit, "CryoTankCradle" .. sideTag, Vector3.new(0.84 * s, 0.26 * s, 2.55 * s), CFrame.new(tankX, tankY - 0.32 * s, tankZ), bogieSteel, Enum.Material.Metal)
				local tank = neon(
					kit,
					"CryoBedReservoir" .. sideTag,
					Vector3.new(2.55 * s, 0.76 * s, 0.76 * s),
					CFrame.new(tankX, tankY, tankZ) * CFrame.Angles(0, math.rad(90), 0),
					cryoCyan,
					Enum.PartType.Cylinder
				)
				tank.CastShadow = false
				for cIdx, czOff in ipairs({ -0.85 * s, 0.0, 0.85 * s }) do
					kitAdd(
						kit,
						"Part",
						string.format("CryoTankCollar_%s_%d", sideTag, cIdx),
						Vector3.new(0.18 * s, 0.84 * s, 0.84 * s),
						bogieSteel,
						Enum.Material.Metal,
						CFrame.new(tankX, tankY, tankZ + czOff) * CFrame.Angles(0, math.rad(90), 0),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.20 }
					)
				end
				chrome(
					kit,
					"CryoTankValve" .. sideTag,
					Vector3.new(0.32 * s, 0.30 * s, 0.30 * s),
					CFrame.new(tankX, tankY, tankZ - 1.38 * s) * CFrame.Angles(0, math.rad(90), 0),
					Enum.PartType.Cylinder
				)
			end
			local cryoTurretY = meshTopY + 0.20 * s
			local cryoTurretZ = meshL * 0.14
			trim(kit, "CryoHalftrackTurret", Vector3.new(1.42 * s, 0.54 * s, 1.62 * s), CFrame.new(0, cryoTurretY, cryoTurretZ), bogieSteel, Enum.Material.Metal)
			chrome(kit, "CryoBarrelShroud", Vector3.new(1.15 * s, 0.38 * s, 0.38 * s), CFrame.new(0, cryoTurretY + 0.04 * s, cryoTurretZ - 1.05 * s) * CFrame.Angles(0, math.rad(90), 0), Enum.PartType.Cylinder)
			neon(
				kit,
				"CryoHalftrackEmitter",
				Vector3.new(1.85 * s, 0.24 * s, 0.24 * s),
				CFrame.new(0, cryoTurretY + 0.04 * s, cryoTurretZ - 1.48 * s) * CFrame.Angles(0, math.rad(90), 0),
				cryoCyan,
				Enum.PartType.Cylinder
			)
		elseif cfg.Id == "RailgunTank" then
			-- Aegis Twin-Rail Futuristic Main Battle Tank: sloped composite turret hull, long twin electromagnetic railgun accelerator barrels with glowing cyan induction rings, side reactive ERA plates, rear turret bustle rack & smoke grenade launchers!
			local tankArmor = Color3.fromRGB(42, 52, 66)
			local eraComposite = Color3.fromRGB(52, 64, 80)
			local darkSteel = Color3.fromRGB(24, 30, 40)
			local railCyan = Color3.fromRGB(72, 212, 255)

			-- Sloped composite front glacis prow + modular side reactive ERA armor blocks
			trimWedge(kit, "AegisFrontGlacisProw", Vector3.new(meshW * 0.90, 1.42 * s, 1.56 * s), CFrame.new(0, bodyBottomY + 0.98 * s, -meshL * 0.5 - 0.38 * s), tankArmor, Enum.Material.Metal)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local skirtX = sx * (meshW * 0.495)
				trim(
					kit,
					"AegisSideTrackSkirt" .. sideTag,
					Vector3.new(0.24 * s, 1.06 * s, meshL * 0.80),
					CFrame.new(skirtX, bodyBottomY + 0.84 * s, 0) * CFrame.Angles(0, 0, math.rad(-sx * 8)),
					tankArmor,
					Enum.Material.Metal
				)
				for eIdx = 1, 6 do
					local ez = -meshL * 0.32 + (eIdx - 1) * (meshL * 0.128)
					trim(
						kit,
						string.format("AegisERAPlate_%s_%d", sideTag, eIdx),
						Vector3.new(0.20 * s, 0.78 * s, meshL * 0.112),
						CFrame.new(skirtX + sx * (0.14 * s), bodyBottomY + 0.90 * s, ez) * CFrame.Angles(0, 0, math.rad(-sx * 11)),
						eraComposite,
						Enum.Material.DiamondPlate
					)
				end
			end

			-- Full 3D sloped composite tank turret hull + cheek wedges + rear bustle rack + smoke grenade launchers
			local turretY = meshTopY + 0.28 * s
			local turretZ = meshL * 0.12
			kitAdd(kit, "Part", "AegisTurretRing", Vector3.new(0.24 * s, 3.25 * s, 3.25 * s), darkSteel, Enum.Material.Metal, CFrame.new(0, turretY - 0.26 * s, turretZ) * CFrame.Angles(0, 0, math.rad(90)), { Shape = Enum.PartType.Cylinder, Reflectance = 0.16 })
			trim(kit, "AegisRailTurretMain", Vector3.new(3.15 * s, 0.88 * s, 3.25 * s), CFrame.new(0, turretY + 0.12 * s, turretZ), tankArmor, Enum.Material.Metal)
			trimWedge(kit, "AegisRailTurretCheek", Vector3.new(2.75 * s, 0.78 * s, 1.25 * s), CFrame.new(0, turretY + 0.08 * s, turretZ - 2.18 * s), eraComposite, Enum.Material.Metal)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trimWedge(
					kit,
					"AegisTurretSideSlope" .. sideTag,
					Vector3.new(3.05 * s, 0.82 * s, 0.78 * s),
					CFrame.new(sx * 1.92 * s, turretY + 0.09 * s, turretZ) * CFrame.Angles(0, math.rad(-sx * 90), 0),
					eraComposite,
					Enum.Material.Metal
				)
				for gIdx = 1, 3 do
					local gz = turretZ - 0.85 * s + (gIdx - 1) * (0.32 * s)
					kitAdd(
						kit,
						"Part",
						string.format("AegisSmokeLauncher_%s_%d", sideTag, gIdx),
						Vector3.new(0.52 * s, 0.16 * s, 0.16 * s),
						darkSteel,
						Enum.Material.Metal,
						CFrame.new(sx * 2.18 * s, turretY + 0.24 * s + (gIdx - 1) * (0.06 * s), gz)
							* CFrame.Angles(math.rad(22), math.rad(-sx * 18), 0)
							* CFrame.Angles(0, math.rad(90), 0),
						{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
					)
				end
			end

			-- Commander CITV optic cupola & rear turret bustle capacitor rack
			trim(kit, "AegisCommanderOpticPod", Vector3.new(0.68 * s, 0.42 * s, 0.68 * s), CFrame.new(0.86 * s, turretY + 0.74 * s, turretZ + 0.45 * s), darkSteel, Enum.Material.Metal)
			neon(kit, "AegisCommanderOpticLens", Vector3.new(0.46 * s, 0.16 * s, 0.08 * s), CFrame.new(0.86 * s, turretY + 0.76 * s, turretZ + 0.10 * s), railCyan)
			trim(kit, "AegisTurretBustleRack", Vector3.new(2.85 * s, 0.64 * s, 1.35 * s), CFrame.new(0, turretY + 0.16 * s, turretZ + 2.24 * s), darkSteel, Enum.Material.DiamondPlate)
			neon(kit, "AegisBustleCapacitorStrip", Vector3.new(2.10 * s, 0.14 * s, 0.12 * s), CFrame.new(0, turretY + 0.22 * s, turretZ + 2.92 * s), railCyan)

			-- Long twin parallel electromagnetic railgun accelerator barrels with 4 glowing cyan induction rings each
			local barrelLen = 4.25 * s
			local barrelCenterZ = turretZ - 3.65 * s
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local bx = sx * 0.56 * s
				trim(kit, "AegisRailBarrel" .. sideTag, Vector3.new(0.30 * s, 0.34 * s, barrelLen), CFrame.new(bx, turretY + 0.14 * s, barrelCenterZ), darkSteel, Enum.Material.Metal)
				neon(kit, "AegisRailCoil" .. sideTag, Vector3.new(0.11 * s, 0.14 * s, barrelLen * 0.88), CFrame.new(bx, turretY + 0.14 * s, barrelCenterZ - 0.10 * s), railCyan)
				for rIdx = 1, 4 do
					local rz = barrelCenterZ + 1.30 * s - (rIdx - 1) * (0.92 * s)
					neon(
						kit,
						string.format("AegisInductionRing_%s_%d", sideTag, rIdx),
						Vector3.new(0.42 * s, 0.46 * s, 0.14 * s),
						CFrame.new(bx, turretY + 0.14 * s, rz),
						railCyan
					)
				end
			end
		elseif cfg.Id == "NebulaHypercar" then
			-- Nebula Plasma Hypercar: 3D Kit_RacingSpoilerWing swan-neck GT wing, front carbon aero dive-planes, glowing nebula side blades & dual plasma repeaters!
			local carbonBlack = Color3.fromRGB(16, 20, 30)
			local nebulaCyan = Color3.fromRGB(48, 238, 255)
			local nebulaViolet = Color3.fromRGB(164, 88, 255)
			local wingZ = meshL * 0.39
			local wingY = meshTopY + 0.28 * s

			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				trim(kit, "NebulaSwanPylon" .. sideTag, Vector3.new(0.09 * s, 0.68 * s, 0.58 * s), CFrame.new(sx * (meshW * 0.22), wingY - 0.18 * s, wingZ) * CFrame.Angles(math.rad(-14), 0, 0), carbonBlack, Enum.Material.Metal)

				-- Sculpted carbon side aero blade + dual cyan/violet nebula plasma light skirts
				trim(kit, "NebulaCarbonSideBlade" .. sideTag, Vector3.new(0.32 * s, 0.10 * s, meshL * 0.62), CFrame.new(sx * (meshW * 0.485), bodyBottomY + 0.08 * s, 0), carbonBlack, Enum.Material.Metal)
				neon(kit, "NebulaSidePlasmaSkirt" .. sideTag, Vector3.new(0.08 * s, 0.07 * s, meshL * 0.64), CFrame.new(sx * (meshW * 0.502), bodyBottomY + 0.11 * s, 0), nebulaCyan)
				neon(kit, "NebulaSideVioletPulse" .. sideTag, Vector3.new(0.07 * s, 0.06 * s, meshL * 0.42), CFrame.new(sx * (meshW * 0.475), bodyBottomY + meshH * 0.34, 0.12 * s), nebulaViolet)

				-- Dual-plane front bumper aero dive-planes (canards)
				for cIdx, cyOff in ipairs({ 0.16 * s, 0.34 * s }) do
					trim(
						kit,
						string.format("NebulaFrontDivePlane_%s_%d", sideTag, cIdx),
						Vector3.new(0.42 * s, 0.07 * s, 0.68 * s),
						CFrame.new(sx * (meshW * 0.45), bodyBottomY + cyOff, -meshL * 0.435)
							* CFrame.Angles(math.rad(-14), math.rad(-sx * 22), math.rad(sx * 8)),
						carbonBlack,
						Enum.Material.Metal
					)
				end
				neon(
					kit,
					"NebulaDivePlaneTip" .. sideTag,
					Vector3.new(0.06 * s, 0.07 * s, 0.62 * s),
					CFrame.new(sx * (meshW * 0.475), bodyBottomY + 0.35 * s, -meshL * 0.435) * CFrame.Angles(math.rad(-14), math.rad(-sx * 22), 0),
					nebulaCyan
				)

				local rep = trim(
					kit,
					"NebulaPlasmaRepeater" .. sideTag,
					Vector3.new(1.15 * s, 0.18 * s, 0.18 * s),
					CFrame.new(sx * (meshW * 0.26), hlY + 0.16 * s, -meshL * 0.40) * CFrame.Angles(0, math.rad(90), 0),
					carbonBlack,
					Enum.Material.Metal
				)
				rep.Shape = Enum.PartType.Cylinder
				neon(
					kit,
					"NebulaRepeaterTip" .. sideTag,
					Vector3.new(0.18 * s, 0.14 * s, 0.14 * s),
					CFrame.new(sx * (meshW * 0.26), hlY + 0.16 * s, -meshL * 0.48) * CFrame.Angles(0, math.rad(90), 0),
					nebulaCyan,
					Enum.PartType.Cylinder
				)
			end

			local gtWingTpl = findWODMeshTemplate(meshTemplates, "Kit_RacingSpoilerWing")
			if gtWingTpl then
				local gtWing = gtWingTpl:Clone()
				gtWing.Name = "NebulaGTWingMesh"
				gtWing.Size = Vector3.new(meshW * 0.88, 1.28 * s, 1.62 * s)
				gtWing.Anchored = false
				gtWing.CanCollide = false
				gtWing.CanQuery = false
				gtWing.CanTouch = false
				gtWing.Massless = true
				gtWing.CastShadow = false
				gtWing.Parent = model
				placeAndWeld(chassis, gtWing, CFrame.new(0, wingY + 0.14 * s, wingZ))
				kit.PartCount += 1
			else
				trim(kit, "NebulaActiveAeroWing", Vector3.new(meshW * 0.88, 0.09 * s, 0.82 * s), CFrame.new(0, wingY + 0.08 * s, wingZ) * CFrame.Angles(math.rad(-11), 0, 0), carbonBlack, Enum.Material.Metal)
			end
			neon(kit, "NebulaAeroTrailingEdge", Vector3.new(meshW * 0.86, 0.05 * s, 0.10 * s), CFrame.new(0, wingY + 0.20 * s, wingZ + 0.46 * s), nebulaCyan)
		elseif cfg.Id == "OverlordCrawler" then
			-- Overlord Siege Crawler: 6x6 heavy off-road wheels framed by armored upper sponsons, menacing twin front mandible breachers & dorsal void-crystal siege array + orbital beam cannon!
			local fortressObsidian = Color3.fromRGB(26, 22, 38)
			local royalGold = Color3.fromRGB(255, 198, 56)
			local ionViolet = Color3.fromRGB(178, 92, 255)
			local sponsonY = math.max(wheelY + wheelR + 0.22 * s, bodyBottomY + 1.05 * s)
			local sponsonSpan = meshL * 0.74

			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local tx = sx * (meshW * 0.50)
				trim(kit, "OverlordUpperSponson_" .. sideTag, Vector3.new(0.86 * s, 0.62 * s, sponsonSpan), CFrame.new(tx, sponsonY, 0.04 * s), fortressObsidian, Enum.Material.Metal)
				kitAdd(kit, "Part", "OverlordGoldSponsonRib_" .. sideTag, Vector3.new(0.14 * s, 0.18 * s, sponsonSpan * 0.94), royalGold, Enum.Material.Metal, CFrame.new(tx + sx * 0.44 * s, sponsonY + 0.14 * s, 0.04 * s), { Reflectance = 0.30 })
				neon(kit, "OverlordVioletSponsonConduit_" .. sideTag, Vector3.new(0.10 * s, 0.12 * s, sponsonSpan * 0.88), CFrame.new(tx + sx * 0.45 * s, sponsonY - 0.12 * s, 0.04 * s), ionViolet)

				-- Menacing front mandible breachers with 24K gold ribs & violet plasma cutting edges
				local mandY = bodyBottomY + 0.88 * s
				local mandZ = -meshL * 0.5 - 0.88 * s
				trim(
					kit,
					"OverlordMandibleArm" .. sideTag,
					Vector3.new(0.68 * s, 0.84 * s, 2.05 * s),
					CFrame.new(sx * (meshW * 0.36), mandY, mandZ + 0.26 * s) * CFrame.Angles(0, math.rad(sx * 16), 0),
					fortressObsidian,
					Enum.Material.Metal
				)
				kitAdd(
					kit,
					"WedgePart",
					"OverlordMandibleFang" .. sideTag,
					Vector3.new(0.62 * s, 0.92 * s, 1.48 * s),
					royalGold,
					Enum.Material.Metal,
					CFrame.new(sx * (meshW * 0.24), mandY - 0.04 * s, mandZ - 0.86 * s) * CFrame.Angles(0, math.rad(sx * 32), 0),
					{ Reflectance = 0.30 }
				)
				neon(
					kit,
					"OverlordMandiblePlasma" .. sideTag,
					Vector3.new(0.14 * s, 0.20 * s, 1.38 * s),
					CFrame.new(sx * (meshW * 0.20), mandY - 0.16 * s, mandZ - 0.86 * s) * CFrame.Angles(0, math.rad(sx * 32), 0),
					ionViolet
				)

				-- Dorsal void-crystal siege array flanking the rear orbital turret deck (3 faceted crystals per side)
				for cIdx = 1, 3 do
					local cz = meshL * 0.10 + (cIdx - 1) * (meshL * 0.115)
					local cx = sx * (meshW * 0.29)
					local cTilt = CFrame.Angles(math.rad(-10 - cIdx * 3), 0, math.rad(-sx * 20))
					kitAdd(
						kit,
						"Part",
						string.format("OverlordCrystalCollar_%s_%d", sideTag, cIdx),
						Vector3.new(0.46 * s, 0.24 * s, 0.46 * s),
						royalGold,
						Enum.Material.Metal,
						CFrame.new(cx, meshTopY + 0.08 * s, cz) * cTilt,
						{ Reflectance = 0.30 }
					)
					local crystal = neon(
						kit,
						string.format("OverlordVoidCrystal_%s_%d", sideTag, cIdx),
						Vector3.new(0.32 * s, (1.10 + (4 - cIdx) * 0.18) * s, 0.32 * s),
						CFrame.new(cx + sx * 0.12 * s, meshTopY + 0.58 * s, cz) * cTilt * CFrame.Angles(0, math.rad(45), 0),
						ionViolet
					)
					if cIdx == 2 then
						addPointLight(crystal, ionViolet, 8, 0.75)
					end
				end
			end

			trimWedge(kit, "OverlordFortressProw", Vector3.new(meshW * 0.72, 1.85 * s, 1.55 * s), CFrame.new(0, bodyBottomY + 1.05 * s, -meshL * 0.5 - 0.48 * s), fortressObsidian, Enum.Material.Metal)
			neon(kit, "OverlordProwDeflector", Vector3.new(meshW * 0.62, 0.16 * s, 0.18 * s), CFrame.new(0, bodyBottomY + 0.58 * s, -meshL * 0.5 - 0.98 * s), royalGold)

			local spireY = meshTopY + 0.40 * s
			local spireZ = meshL * 0.20
			trim(kit, "OverlordOrbitalTurret", Vector3.new(2.55 * s, 0.92 * s, 2.95 * s), CFrame.new(0, spireY, spireZ), fortressObsidian, Enum.Material.Metal)
			local mainCannon = trim(
				kit,
				"OverlordOrbitalBeamBarrel",
				Vector3.new(3.65 * s, 0.48 * s, 0.48 * s),
				CFrame.new(0, spireY + 0.14 * s, spireZ - 2.75 * s) * CFrame.Angles(0, math.rad(90), 0),
				fortressObsidian,
				Enum.Material.Metal
			)
			mainCannon.Shape = Enum.PartType.Cylinder
			neon(
				kit,
				"OverlordOrbitalCoreRing",
				Vector3.new(3.05 * s, 0.24 * s, 0.56 * s),
				CFrame.new(0, spireY + 0.14 * s, spireZ - 2.55 * s) * CFrame.Angles(0, math.rad(90), 0),
				ionViolet
			)
			for rIdx = 1, 3 do
				kitAdd(
					kit,
					"Part",
					"OverlordBarrelGoldRing_" .. tostring(rIdx),
					Vector3.new(0.18 * s, 0.62 * s, 0.62 * s),
					royalGold,
					Enum.Material.Metal,
					CFrame.new(0, spireY + 0.14 * s, spireZ - 1.55 * s - (rIdx - 1) * (0.95 * s)) * CFrame.Angles(0, math.rad(90), 0),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.32 }
				)
			end
		end
	else

	-- 4. LOWER BODY + SCULPTED UNDERBODY SKID-PLATES / AXLE DIFFERENTIALS + CYLINDRICAL HAUNCH/SHOULDER FILLETS
	local underPan = kitAdd(
		kit,
		"Part",
		"UndercarriagePan",
		Vector3.new(w * 0.74, 0.20 * s, len * 0.86),
		Palette.Styles.Undercarriage.Color,
		Palette.Styles.Undercarriage.Material,
		CFrame.new(0, bodyBottomY + 0.06 * s, 0),
		{ CastShadow = false }
	)
	Palette.applyUndercarriage(underPan)

	do
		local underY = math.max(tireBottomY + 0.44 * s, bodyBottomY - 0.06 * s)
		local fSkid = trimWedge(
			kit,
			"UnderbodyFrontSkidPlate",
			Vector3.new(w * 0.50, 0.22 * s, 1.25 * s),
			CFrame.new(0, underY, -math.min(halfL * 0.78, wbZ + 0.45 * s)) * CFrame.Angles(math.rad(180), 0, 0),
			Color3.fromRGB(132, 142, 156),
			Enum.Material.Metal
		)
		fSkid.CastShadow = false
		local rSkid = trimWedge(
			kit,
			"UnderbodyRearSkidPlate",
			Vector3.new(w * 0.48, 0.20 * s, 1.15 * s),
			CFrame.new(0, underY, math.min(halfL * 0.78, wbZ + 0.40 * s)) * CFrame.Angles(math.rad(180), math.rad(180), 0),
			Color3.fromRGB(40, 46, 56),
			Enum.Material.DiamondPlate
		)
		rSkid.CastShadow = false
		if not cfg.HasTracks and not cfg.HasCyberHoverPods and not cfg.HasMonsterSuspension then
			local procAxleY = math.max(wheelY, tireBottomY + 0.50 * s)
			local shaft = kitAdd(
				kit,
				"Part",
				"UnderbodyDriveshaft",
				Vector3.new(math.max(1.2 * s, wbZ * 1.90), 0.18 * s, 0.18 * s),
				Color3.fromRGB(78, 86, 100),
				Enum.Material.Metal,
				CFrame.new(0, procAxleY + 0.03 * s, 0) * CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.18, CastShadow = false }
			)
			local _ = shaft
			for aIdx, az in ipairs({ -wbZ, wbZ }) do
				local aTag = if aIdx == 1 then "F" else "R"
				kitAdd(
					kit,
					"Part",
					"UnderbodyAxleTube_" .. aTag,
					Vector3.new(trackX * 1.82, 0.22 * s, 0.22 * s),
					Color3.fromRGB(36, 41, 50),
					Enum.Material.Metal,
					CFrame.new(0, procAxleY, az),
					{ Shape = Enum.PartType.Cylinder, Reflectance = 0.14, CastShadow = false }
				)
				kitAdd(
					kit,
					"Part",
					"UnderbodyDiffHousing_" .. aTag,
					Vector3.new(0.58 * s, 0.62 * s, 0.62 * s),
					Color3.fromRGB(44, 50, 62),
					Enum.Material.Metal,
					CFrame.new(0, procAxleY, az),
					{ Shape = Enum.PartType.Ball, Reflectance = 0.16, CastShadow = false }
				)
			end
		end
	end

	local bodyCoreW = if cfg.HasTracks then w * 0.66 else w * 0.94
	-- Tapered core slab recessed slightly inside the cylindrical shoulder fillets so zero 90-deg edges poke out!
	paint(kit, "BodyUpper", Vector3.new(bodyCoreW * 0.92, math.max(0.24 * s, halfH - archTopY), len * 0.93), CFrame.new(0, (halfH + archTopY) * 0.5, 0), primaryColor)

	local tubLen = wbZ * 2 - archLen
	if tubLen > 0.5 then
		paint(kit, "BodyTub", Vector3.new(bodyCoreW * 0.94, archTopY - bodyBottomY, tubLen), CFrame.new(0, (archTopY + bodyBottomY) * 0.5, 0), primaryColor)
	end

	local overhang = halfL * 0.96 - wbZ - archLen * 0.5
	if overhang > 0.2 * s then
		local blockBottom = bodyBottomY + 0.26 * s
		paint(kit, "BodyNose", Vector3.new(bodyCoreW * 0.92, archTopY - blockBottom, overhang), CFrame.new(0, (archTopY + blockBottom) * 0.5, -(wbZ + archLen * 0.5 + overhang * 0.5)), primaryColor)
		paint(kit, "BodyTail", Vector3.new(bodyCoreW * 0.92, archTopY - blockBottom, overhang), CFrame.new(0, (archTopY + blockBottom) * 0.5, (wbZ + archLen * 0.5 + overhang * 0.5)), primaryColor)
	end

	-- True cabin tumblehome parameters: narrow the roof to ~0.74-0.76 * bodyCoreW and tilt side glass inward 14-18 deg!
	local targetTumbleDeg = if cfg.HasTracks or cfg.HasArmoredVanBody or cfg.HasDumpBed or cfg.HasSemiRig
		then 14
		elseif cfg.Id == "Sports"
		then 18
		elseif cfg.Id == "Compact" or cfg.Id == "Sedan" or cfg.Id == "Muscle" or cfg.Id == "Rally"
		then 16.5
		else 15
	local sillBaseW = cabW
	local rawRoofW = sillBaseW - 2 * glassH * math.tan(math.rad(targetTumbleDeg))
	local roofW = math.clamp(rawRoofW, bodyCoreW * 0.62, bodyCoreW * 0.76)
	local tumbleRad = math.atan2(math.max(0.18 * s, (sillBaseW - roofW) * 0.5), glassH)
	local sideGlassSlopeH = math.sqrt(glassH * glassH + ((sillBaseW - roofW) * 0.5) ^ 2)
	local midGlassX = (sillBaseW + roofW) * 0.25

	local filletDia = math.clamp(bandH * 0.86, 0.42 * s, 0.96 * s)
	local filletR = filletDia * 0.5
	local haunchFlare = if cfg.Id == "Sports" or cfg.Id == "Muscle" or cfg.Id == "Rally" or cfg.Id == "Sedan" or cfg.Id == "Compact"
		then 0.08 * s
		else 0.02 * s

	for _, sx in ipairs({ -1, 1 }) do
		local sideTag = if sx < 0 then "L" else "R"

		if not cfg.HasTracks then
			-- 1) Longitudinal Cylindrical Front Hood/Fender Shoulder Fillet
			local frontFilletStart = bodyFrontZ + 0.32 * s
			local frontFilletEnd = cabFrontZ - wsLen * 0.15
			local frontFilletLen = math.max(0.8 * s, frontFilletEnd - frontFilletStart)
			local hoodFillet = kitAdd(
				kit,
				"Part",
				"HoodShoulderFillet" .. sideTag,
				Vector3.new(frontFilletLen, filletDia, filletDia),
				primaryColor,
				Enum.Material.SmoothPlastic,
				CFrame.new(sx * (bodyCoreW * 0.5 - filletR * 0.55), sillTopY - filletR * 0.82, (frontFilletStart + frontFilletEnd) * 0.5)
					* CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder }
			)
			applyClearcoatFinish(hoodFillet, primaryColor, kit.Finish)
			hoodFillet:SetAttribute("BodyPaint", true)

			-- 2) Longitudinal Cylindrical Door Beltline Fillet
			local beltFilletStart = cabFrontZ - wsLen * 0.20
			local beltFilletEnd = cabRearZ + rwLen * 0.25
			local beltFilletLen = math.max(1.0 * s, beltFilletEnd - beltFilletStart)
			local beltFillet = kitAdd(
				kit,
				"Part",
				"BeltShoulderFillet" .. sideTag,
				Vector3.new(beltFilletLen, filletDia * 0.92, filletDia * 0.92),
				primaryColor,
				Enum.Material.Metal,
				CFrame.new(sx * (bodyCoreW * 0.5 - filletR * 0.58), sillTopY - filletR * 0.78, (beltFilletStart + beltFilletEnd) * 0.5)
					* CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder }
			)
			applyClearcoatFinish(beltFillet, primaryColor, kit.Finish)
			beltFillet:SetAttribute("BodyPaint", true)

			-- 3) Muscular Coke-Bottle Rear Quarter-Panel Haunch Cylinder Fillet (eliminates boxy 90-deg trunk!)
			local rearFilletStart = cabRearZ - 0.10 * s
			local rearFilletEnd = bodyRearZ - 0.28 * s
			local rearFilletLen = math.max(0.9 * s, rearFilletEnd - rearFilletStart)
			local rearHaunch = kitAdd(
				kit,
				"Part",
				"RearHaunchFillet" .. sideTag,
				Vector3.new(rearFilletLen, filletDia * 1.04, filletDia * 1.04),
				primaryColor,
				Enum.Material.Metal,
				CFrame.new(sx * (bodyCoreW * 0.5 - filletR * 0.52 + haunchFlare), sillTopY - filletR * 0.80, (rearFilletStart + rearFilletEnd) * 0.5)
					* CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder }
			)
			applyClearcoatFinish(rearHaunch, primaryColor, kit.Finish)
			rearHaunch:SetAttribute("BodyPaint", true)

			-- 4) Vertical Plan-View Corner Fillets at Front & Rear Quarters (rounds off 90-deg brick corners!)
			local cornerH = math.max(0.65 * s, sillTopY - (bodyBottomY + 0.24 * s))
			local cornerY = (sillTopY + bodyBottomY + 0.24 * s) * 0.5
			local cornerDia = math.clamp(w * 0.13, 0.55 * s, 1.05 * s)
			for _, endKind in ipairs({ "Front", "Rear" }) do
				local cz = if endKind == "Front" then (bodyFrontZ + cornerDia * 0.42) else (bodyRearZ - cornerDia * 0.42)
				local cornerCyl = kitAdd(
					kit,
					"Part",
					endKind .. "CornerFillet" .. sideTag,
					Vector3.new(cornerH, cornerDia, cornerDia),
					primaryColor,
					Enum.Material.Metal,
					CFrame.new(sx * (bodyCoreW * 0.5 - cornerDia * 0.36), cornerY, cz)
						* CFrame.Angles(0, 0, math.rad(90)),
					{ Shape = Enum.PartType.Cylinder }
				)
				applyClearcoatFinish(cornerCyl, primaryColor, kit.Finish)
				cornerCyl:SetAttribute("BodyPaint", true)
			end

			-- 5) Upper Shoulder Bevel bridging rounded outer haunch inward to the tapered greenhouse sill
			local shoulderW = math.max(0.16 * s, (bodyCoreW - sillBaseW) * 0.52)
			paintWedge(
				kit,
				"BodyShoulderBevel" .. sideTag,
				Vector3.new(len * 0.84, bandH * 0.54, shoulderW),
				CFrame.new(sx * (bodyCoreW * 0.5 - shoulderW * 0.46), halfH + bandH * 0.73, 0)
					* CFrame.Angles(0, math.rad(-sx * 90), 0),
				primaryColor
			)

			-- 6) Inward-tucked lower rocker skirt + accent blade
			if tubLen > 0.6 * s then
				local lowerTuck = paint(
					kit,
					"LowerDoorTuck" .. sideTag,
					Vector3.new(0.24 * s, math.max(0.45 * s, (archTopY - bodyBottomY) * 0.75), tubLen * 0.96),
					CFrame.new(sx * (bodyCoreW * 0.48), bodyBottomY + (archTopY - bodyBottomY) * 0.42, 0)
						* CFrame.Angles(0, 0, math.rad(-sx * 11)),
					primaryColor
				)
				local _ = lowerTuck
			end

			trim(
				kit,
				"RockerPanel" .. sideTag,
				Vector3.new(0.22 * s, 0.30 * s, math.max(1, tubLen - 0.12 * s)),
				CFrame.new(sx * (w * 0.465), bodyBottomY + 0.14 * s, 0) * CFrame.Angles(0, 0, math.rad(-sx * 8))
			)

			local rockerAccent = trim(
				kit,
				"RockerAccent" .. sideTag,
				Vector3.new(0.07 * s, 0.08 * s, math.max(1, tubLen - 0.25 * s)),
				CFrame.new(sx * (w * 0.48 + 0.03 * s), bodyBottomY + 0.24 * s, 0)
			)
			rockerAccent:SetAttribute("NeonTrimCandidate", true)
			rockerAccent:SetAttribute("RestTrimKind", if cfg.Id == "Sedan" then "Chrome" else "DarkSteel")
			if cfg.Id == "Sedan" then
				Palette.applyChrome(rockerAccent)
			end
		end

		-- Door panel seams + handles
		local seamH = math.max(0.35 * s, sillTopY - (bodyBottomY + 0.45 * s))
		local doorX = sx * (bodyCoreW * 0.5 + 0.01 * s)
		local seamZs = if style.Doors >= 4
			then { cabFrontZ - 0.12 * s, cabCenterZ + cabLen * 0.02, cabRearZ + 0.78 * s }
			else { cabFrontZ - 0.12 * s, cabCenterZ + cabLen * 0.40 }
		for seamIdx, seamZ in ipairs(seamZs) do
			local seam = trim(
				kit,
				string.format("DoorSeam%s_%d", sideTag, seamIdx),
				Vector3.new(0.05 * s, seamH, 0.05 * s),
				CFrame.new(doorX, (sillTopY + bodyBottomY + 0.45 * s) * 0.5, seamZ)
			)
			seam.CastShadow = false
		end
		local dh1 = chrome(kit, "DoorHandle" .. sideTag .. "_1", Vector3.new(0.10 * s, 0.11 * s, 0.56 * s), CFrame.new(doorX + sx * 0.02 * s, sillTopY - bandH * 0.40, cabCenterZ + cabLen * 0.26))
		dh1.CastShadow = false
		if style.Doors >= 4 then
			local dh2 = chrome(kit, "DoorHandle" .. sideTag .. "_2", Vector3.new(0.10 * s, 0.11 * s, 0.56 * s), CFrame.new(doorX + sx * 0.02 * s, sillTopY - bandH * 0.40, cabRearZ + 0.54 * s))
			dh2.CastShadow = false
		end

		local beltTrim = chrome(
			kit,
			"BeltlineTrim" .. sideTag,
			Vector3.new(0.06 * s, 0.07 * s, cabLen + wsLen * 0.55 + rwLen * 0.55),
			CFrame.new(sx * (sillBaseW * 0.5 + 0.03 * s), sillTopY + 0.01 * s, cabCenterZ + (rwLen - wsLen) * 0.25)
		)
		beltTrim.CastShadow = false
		beltTrim:SetAttribute("NeonTrimCandidate", true)
		beltTrim:SetAttribute("RestTrimKind", "Chrome")

		-- Contoured trapezoidal wheel arches (rounded slope ratio + crisp gunmetal arch crease)
		if not cfg.HasTracks then
			local midAxleZ = wbZ - wheelDiameter * 1.12
			local archPositions = if cfg.HasSixWheels
				then { -wbZ, midAxleZ, wbZ }
				else { -wbZ, wbZ }
			for aIdx, fz in ipairs(archPositions) do
				local archTag = if aIdx == 1 then "Front" elseif aIdx == 2 and cfg.HasSixWheels then "Mid" else "Rear"
				local flareH = math.max(0.24 * s, (halfH - archTopY) + 0.18 * s)
				local flareOutW = if cfg.HasRallyKit then 0.36 * s else 0.24 * s
				local centerLen = archLen * 0.50
				local rampLen = archLen * 0.30
				if style.Flares then
					paint(
						kit,
						"FenderFlare" .. sideTag .. "_" .. archTag,
						Vector3.new(flareOutW, flareH, centerLen),
						CFrame.new(sx * (bodyCoreW * 0.5 + flareOutW * 0.42), (halfH + archTopY) * 0.5 - 0.02 * s, fz)
							* CFrame.Angles(0, 0, math.rad(sx * 11)),
						primaryColor
					)
					paintWedge(
						kit,
						"FenderFlareF" .. sideTag .. "_" .. archTag,
						Vector3.new(flareOutW, flareH, rampLen),
						CFrame.new(sx * (bodyCoreW * 0.5 + flareOutW * 0.42), (halfH + archTopY) * 0.5 - 0.02 * s, fz - centerLen * 0.5 - rampLen * 0.5)
							* CFrame.Angles(0, 0, math.rad(sx * 11)),
						primaryColor
					)
					paintWedge(
						kit,
						"FenderFlareR" .. sideTag .. "_" .. archTag,
						Vector3.new(flareOutW, flareH, rampLen),
						CFrame.new(sx * (bodyCoreW * 0.5 + flareOutW * 0.42), (halfH + archTopY) * 0.5 - 0.02 * s, fz + centerLen * 0.5 + rampLen * 0.5)
							* CFrame.Angles(0, 0, math.rad(sx * 11))
							* CFrame.Angles(0, math.rad(180), 0),
						primaryColor
					)
				end
				local archLip = trim(
					kit,
					"FenderArchLip" .. sideTag .. "_" .. archTag,
					Vector3.new(0.32 * s, 0.08 * s, archLen + 0.04 * s),
					CFrame.new(sx * (bodyCoreW * 0.5 + 0.06 * s), archTopY - 0.01 * s, fz)
				)
				applyGunmetalTrim(archLip)
				archLip.CastShadow = false
			end
		end

		local marker = neon(kit, "SideMarker" .. sideTag, Vector3.new(0.05 * s, 0.09 * s, 0.40 * s), CFrame.new(sx * (bodyCoreW * 0.5 + 0.02 * s), halfH - 0.18 * s, -halfL * 0.85), SIGNAL_COLOR)
		Palette.applyAmberSignal(marker)
		marker.CastShadow = false
	end

	-- 5. SCULPTED BEVELED HOOD & COWL
	local hoodTotal = math.max(0.9 * s, (cabFrontZ - wsLen) - bodyFrontZ)
	local noseLen = if style.NoseStyle == "Box" or style.NoseStyle == "CabForward"
		then hoodTotal * 0.28
		elseif style.NoseStyle == "Supercar" or style.NoseStyle == "StealthProw"
		then math.clamp(hoodTotal * 0.66, 1.0 * s, 4.2 * s)
		elseif style.NoseStyle == "SemiNose"
		then math.clamp(hoodTotal * 0.30, 0.9 * s, 2.2 * s)
		else math.clamp(hoodTotal * 0.52, 0.8 * s, 3.4 * s)
	local deckLen = math.max(0.45 * s, hoodTotal - noseLen)
	local hoodY = halfH + bandH * 0.5
	local hoodW = if cfg.HasSemiRig then cabW * 0.78 elseif cfg.HasTracks then bodyCoreW * 0.92 else bodyCoreW * 0.86

	paint(kit, "Hood", Vector3.new(hoodW, bandH * 0.96, deckLen), CFrame.new(0, hoodY, bodyFrontZ + noseLen + deckLen * 0.5) * CFrame.Angles(math.rad(2.5), 0, 0), primaryColor)
	if style.NoseStyle == "Box" then
		paintWedge(kit, "HoodNoseWedge", Vector3.new(hoodW, bandH * 0.94, noseLen), CFrame.new(0, hoodY - bandH * 0.02, bodyFrontZ + noseLen * 0.5), primaryColor)
	else
		paintWedge(kit, "HoodNoseWedge", Vector3.new(hoodW, bandH, noseLen), CFrame.new(0, hoodY, bodyFrontZ + noseLen * 0.5), primaryColor)
	end

	local domeLen = deckLen * 0.74
	paint(kit, "HoodPowerDome", Vector3.new(hoodW * 0.42, 0.10 * s, domeLen), CFrame.new(0, sillTopY + 0.04 * s, bodyFrontZ + noseLen + deckLen * 0.54), primaryColor)
	if style.NoseStyle ~= "Box" and deckLen > 0.95 * s then
		paintWedge(
			kit,
			"HoodPowerDomeLead",
			Vector3.new(hoodW * 0.42, 0.10 * s, math.min(0.70 * s, deckLen * 0.22)),
			CFrame.new(0, sillTopY + 0.04 * s, bodyFrontZ + noseLen + deckLen * 0.54 - domeLen * 0.5 - math.min(0.70 * s, deckLen * 0.22) * 0.5),
			primaryColor
		)
	end

	trim(kit, "WindshieldCowl", Vector3.new(sillBaseW * 0.94, 0.08 * s, 0.34 * s), CFrame.new(0, sillTopY + 0.02 * s, cabFrontZ - wsLen + 0.15 * s))

	-- 6. INWARD-TAPERED TUMBLEHOME GREENHOUSE (14-18 deg), DOMED ROOF CROWN & FASTBACK C-PILLAR SAILS
	paint(kit, "CabinSill", Vector3.new(bodyCoreW * 0.92, bandH, cabLen + wsLen + rwLen), CFrame.new(0, hoodY, cabCenterZ + (rwLen - wsLen) * 0.5), primaryColor)

	-- Recessed dark interior shadow core so angled glass panes never leak sky light at compound seams
	local interiorCore = kitAdd(
		kit,
		"Part",
		"CabinInteriorCore",
		Vector3.new(roofW * 0.84, glassH * 0.86, math.max(0.35 * s, cabLen - 0.16 * s)),
		FASCIA_RECESS_COLOR,
		Enum.Material.Metal,
		CFrame.new(0, glassY - 0.04 * s, cabCenterZ),
		{ Transparency = 0.22, CastShadow = false }
	)
	applyFasciaRecessLifted(interiorCore)
	interiorCore.Transparency = 0.22

	-- Tapered raked Windshield & RearWindow sized to match the narrowed roof crown
	glass(kit, "Windshield", Vector3.new((roofW + sillBaseW) * 0.49, glassH, wsLen), CFrame.new(0, glassY, cabFrontZ - wsLen * 0.5), true)
	glass(kit, "RearWindow", Vector3.new(roofW * 0.95, glassH, rwLen), CFrame.new(0, glassY, cabRearZ + rwLen * 0.5) * CFrame.Angles(0, math.rad(180), 0), true)

	local isContrastRoof = (cfg.Id == "Sports" or cfg.Id == "Muscle" or cfg.Id == "Sedan" or cfg.Id == "ApexLeviathan")
	local roofPaintColor = if isContrastRoof then secondaryColor else primaryColor
	if isContrastRoof then
		secondaryPaint(kit, "RoofCap", Vector3.new(roofW * 0.92, 0.14 * s, cabLen + 0.12 * s), CFrame.new(0, roofTopY - 0.08 * s, cabCenterZ), roofPaintColor)
	else
		paint(kit, "RoofCap", Vector3.new(roofW * 0.92, 0.14 * s, cabLen + 0.12 * s), CFrame.new(0, roofTopY - 0.08 * s, cabCenterZ), roofPaintColor)
	end

	-- Domed 3D Ellipsoid Roof Crown (SpecialMesh Sphere so the roof curves organically from behind AND side!)
	local roofCrown = kitAdd(
		kit,
		"Part",
		"RoofCrown",
		Vector3.new(roofW * 0.98, 0.30 * s, cabLen + 0.32 * s),
		roofPaintColor,
		Enum.Material.Metal,
		CFrame.new(0, roofTopY - 0.02 * s, cabCenterZ),
		{ CastShadow = false }
	)
	if isContrastRoof then
		roofCrown.Color = Palette.realisticPaint(liftDarkColor(roofPaintColor, 40))
		roofCrown.Material = Enum.Material.Metal
		roofCrown.Reflectance = 0.16
	else
		applyClearcoatFinish(roofCrown, roofPaintColor, kit.Finish)
		roofCrown:SetAttribute("BodyPaint", true)
	end
	local crownMesh = Instance.new("SpecialMesh")
	crownMesh.MeshType = Enum.MeshType.Sphere
	crownMesh.Parent = roofCrown

	if style.Rear ~= "Dozer" then
		if isContrastRoof then
			secondaryPaint(kit, "RoofFrontBevel", Vector3.new(roofW * 0.92, 0.12 * s, 0.42 * s), CFrame.new(0, roofTopY - 0.06 * s, cabFrontZ - 0.16 * s), roofPaintColor, true)
		else
			paintWedge(kit, "RoofFrontBevel", Vector3.new(roofW * 0.92, 0.12 * s, 0.42 * s), CFrame.new(0, roofTopY - 0.06 * s, cabFrontZ - 0.16 * s), roofPaintColor)
		end
	end

	local pillarColor = if cfg.HasTracks then liftDarkColor(secondaryColor, 42) else GUNMETAL_TRIM_COLOR
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"

		-- Inward-Angled Side Glass Panels (True 14-18 deg Automotive Tumblehome!)
		local sideGlass = glass(
			kit,
			"SideGlass" .. tag,
			Vector3.new(0.11 * s, sideGlassSlopeH, math.max(0.4 * s, cabLen + 0.04 * s)),
			CFrame.new(sx * midGlassX, glassY, cabCenterZ) * CFrame.Angles(0, 0, sx * tumbleRad)
		)
		sideGlass.CastShadow = false

		-- Inward-Angled Front Quarter Window Triangles under the raked windshield
		local fqGlass = glass(
			kit,
			"FrontQuarterGlass" .. tag,
			Vector3.new(0.10 * s, sideGlassSlopeH * 0.96, wsLen * 0.94),
			CFrame.new(sx * midGlassX, glassY - 0.02 * s, cabFrontZ - wsLen * 0.48) * CFrame.Angles(0, 0, sx * tumbleRad),
			true
		)
		fqGlass.CastShadow = false

		-- Longitudinal Cylindrical Roof-Rail Fillets blending the domed roof seamlessly into SideGlassL/R!
		local roofFillet = kitAdd(
			kit,
			"Part",
			"RoofRailFillet" .. tag,
			Vector3.new(cabLen + 0.14 * s, 0.22 * s, 0.22 * s),
			roofPaintColor,
			Enum.Material.Metal,
			CFrame.new(sx * (roofW * 0.46), roofTopY - 0.08 * s, cabCenterZ) * CFrame.Angles(0, math.rad(90), 0),
			{ Shape = Enum.PartType.Cylinder, CastShadow = false }
		)
		if isContrastRoof then
			roofFillet.Color = Palette.realisticPaint(liftDarkColor(roofPaintColor, 40))
			roofFillet.Material = Enum.Material.Metal
			roofFillet.Reflectance = 0.16
		else
			applyClearcoatFinish(roofFillet, roofPaintColor, kit.Finish)
			roofFillet:SetAttribute("BodyPaint", true)
		end

		-- Compound 3D-Aligned A-Pillar (connects wide lower windshield corner directly to narrow upper roof corner!)
		local aBot = Vector3.new(sx * (sillBaseW * 0.49), sillTopY, cabFrontZ - wsLen)
		local aTop = Vector3.new(sx * (roofW * 0.48), roofTopY - 0.05 * s, cabFrontZ)
		local aVec = aTop - aBot
		local aPillar = trim(
			kit,
			"APillar" .. tag,
			Vector3.new(0.18 * s, 0.21 * s, aVec.Magnitude),
			CFrame.lookAt(aBot + aVec * 0.5, aTop),
			pillarColor
		)
		aPillar.Reflectance = 0.14

		-- Inward-Tilted B-Pillar flush with SideGlassL/R
		local bPillar = trim(
			kit,
			"BPillar" .. tag,
			Vector3.new(0.13 * s, sideGlassSlopeH, 0.18 * s),
			CFrame.new(sx * midGlassX, glassY, cabCenterZ + (if style.Doors >= 4 then 0 else cabLen * 0.14))
				* CFrame.Angles(0, 0, sx * tumbleRad),
			pillarColor
		)
		bPillar.Reflectance = 0.14
		bPillar.CastShadow = false

		-- Compound 3D-Aligned C-Pillar + Sculpted Fastback C-Pillar Sail Panel (eliminates 90-deg roof-to-trunk step!)
		local cTop = Vector3.new(sx * (roofW * 0.48), roofTopY - 0.05 * s, cabRearZ)
		local cBot = Vector3.new(sx * (sillBaseW * 0.50), sillTopY, rearGlassEndZ)
		local cVec = cBot - cTop
		local cPillar = trim(
			kit,
			"CPillar" .. tag,
			Vector3.new(0.20 * s, 0.23 * s, cVec.Magnitude),
			CFrame.lookAt(cTop + cVec * 0.5, cBot),
			pillarColor
		)
		cPillar.Reflectance = 0.14

		if not cfg.HasTracks and style.Rear ~= "VanBox" and style.Rear ~= "DumpRear" then
			local sailLen = math.max(0.55 * s, rwLen * 1.04)
			paintWedge(
				kit,
				"CPillarSail" .. tag,
				Vector3.new(0.28 * s, sideGlassSlopeH * 0.96, sailLen),
				CFrame.new(sx * (midGlassX + 0.04 * s), glassY - 0.02 * s, cabRearZ + sailLen * 0.48)
					* CFrame.Angles(0, 0, sx * tumbleRad)
					* CFrame.Angles(0, math.rad(180), 0),
				primaryColor
			)
		end

		-- Sculpted Angled Aerodynamic Side Mirrors (stalk + tapered housing + reflective mirror glass)
		local mirrorZ = cabFrontZ - 0.12 * s
		local mirrorY = sillTopY + glassH * 0.24
		local mirrorBaseX = sx * (sillBaseW * 0.49)
		local mArm = trim(
			kit,
			"SideMirrorArm" .. tag,
			Vector3.new(0.38 * s, 0.08 * s, 0.13 * s),
			CFrame.new(mirrorBaseX + sx * 0.15 * s, mirrorY - 0.03 * s, mirrorZ)
				* CFrame.Angles(0, math.rad(-sx * 14), math.rad(sx * 16))
		)
		mArm.CastShadow = false
		local mHousing = paint(
			kit,
			"SideMirror" .. tag,
			Vector3.new(0.34 * s, 0.25 * s, 0.44 * s),
			CFrame.new(mirrorBaseX + sx * 0.38 * s, mirrorY + 0.03 * s, mirrorZ + 0.03 * s)
				* CFrame.Angles(0, math.rad(-sx * 14), 0),
			primaryColor
		)
		mHousing.CastShadow = false
		local mGlass = chrome(
			kit,
			"SideMirrorGlass" .. tag,
			Vector3.new(0.26 * s, 0.18 * s, 0.04 * s),
			CFrame.new(mirrorBaseX + sx * 0.38 * s, mirrorY + 0.03 * s, mirrorZ + 0.24 * s)
				* CFrame.Angles(0, math.rad(-sx * 14), 0)
		)
		mGlass.Reflectance = 0.44
		mGlass.CastShadow = false
		local mSig = neon(
			kit,
			"SideMirrorSignal" .. tag,
			Vector3.new(0.28 * s, 0.045 * s, 0.05 * s),
			CFrame.new(mirrorBaseX + sx * 0.39 * s, mirrorY + 0.03 * s, mirrorZ - 0.19 * s)
				* CFrame.Angles(0, math.rad(-sx * 14), 0),
			SIGNAL_COLOR
		)
		Palette.applyAmberSignal(mSig)
		mSig.CastShadow = false
	end

	local wiperL = trim(kit, "WiperL", Vector3.new(0.82 * s, 0.04 * s, 0.06 * s), CFrame.new(-roofW * 0.22, sillTopY + 0.07 * s, cabFrontZ - wsLen + 0.15 * s) * CFrame.Angles(0, math.rad(18), 0))
	wiperL.CastShadow = false
	local wiperR = trim(kit, "WiperR", Vector3.new(0.82 * s, 0.04 * s, 0.06 * s), CFrame.new(roofW * 0.22, sillTopY + 0.07 * s, cabFrontZ - wsLen + 0.15 * s) * CFrame.Angles(0, math.rad(18), 0))
	wiperR.CastShadow = false

	-- 7. INTERIOR + STEERING + SEATED DRIVER SILHOUETTE
	trim(kit, "Dashboard", Vector3.new(cabW * 0.90, bandH * 0.52, 0.68 * s), CFrame.new(0, sillTopY - bandH * 0.28, cabFrontZ + 0.38 * s), INTERIOR_COLOR, Enum.Material.SmoothPlastic)
	kitAdd(kit, "Part", "DriverHeadrest", Vector3.new(1.5 * s, glassH * 0.85, 0.30 * s), INTERIOR_COLOR, MAT_LEATHER, CFrame.new(seatX, seatTopY + glassH * 0.48 + 0.22 * s, seatZ + 0.72 * s) * CFrame.Angles(math.rad(-10), 0, 0))
	if not isCenterSeat then
		kitAdd(kit, "Part", "PassengerSeat", Vector3.new(1.5 * s, 0.44 * s, 1.5 * s), INTERIOR_COLOR, MAT_LEATHER, CFrame.new(-seatX, seatTopY - 0.22 * s, seatZ))
		kitAdd(kit, "Part", "PassengerSeatBack", Vector3.new(1.5 * s, glassH * 0.85, 0.30 * s), INTERIOR_COLOR, MAT_LEATHER, CFrame.new(-seatX, seatTopY + glassH * 0.48 + 0.22 * s, seatZ + 0.72 * s) * CFrame.Angles(math.rad(-10), 0, 0))
	end

	local skinColor = opts.SkinColor or VehicleCatalog.DefaultDriverSkin
	local jacketColor = Color3.fromRGB(36, 42, 54)
	local seatCenter = Vector3.new(seatX, seatTopY - 0.25 * s, seatZ)
	local function reweldToSeat(part: BasePart, chassisOffset: CFrame): CFrame
		local weld = part:FindFirstChild(part.Name .. "_Weld") :: Weld?
		local seatLocal = chassisOffset + (-seatCenter)
		if weld then
			weld.Part0 = seat
			weld.C0 = seatLocal
		end
		part:SetAttribute("BaseC0", seatLocal)
		return seatLocal
	end
	local function driverPart(className: string, name: string, size: Vector3, color: Color3, chassisOffset: CFrame, shape: Enum.PartType?): BasePart
		local part = kitAdd(kit, className, name, size, color, Enum.Material.SmoothPlastic, chassisOffset, { Shape = shape, Transparency = 1, CastShadow = false })
		reweldToSeat(part, chassisOffset)
		part:SetAttribute("DriverFigure", true)
		return part
	end

	local wheelChassisCF = CFrame.new(seatX, sillTopY + 0.18 * s, cabFrontZ + 1.15 * s)
		* CFrame.Angles(0, math.rad(90), 0)
		* CFrame.Angles(0, 0, math.rad(-28))
	local columnLen = 0.82 * s
	local columnChassisCF = wheelChassisCF * CFrame.new(columnLen * 0.42, 0, 0)
	local wheelPart = kitAdd(kit, "Part", "SteeringWheel", Vector3.new(0.1 * s, 0.92 * s, 0.92 * s), Color3.fromRGB(16, 17, 20), MAT_LEATHER, wheelChassisCF, { Shape = Enum.PartType.Cylinder })
	reweldToSeat(wheelPart, wheelChassisCF)
	local columnPart = kitAdd(kit, "Part", "SteeringColumn", Vector3.new(columnLen, 0.12 * s, 0.12 * s), Palette.Colors.DarkSteel, Enum.Material.Metal, columnChassisCF, { Shape = Enum.PartType.Cylinder, Reflectance = 0.2 })
	reweldToSeat(columnPart, columnChassisCF)

	local headSize = math.min(1.02 * s, glassH * 0.68)
	local headY = math.min(seatTopY + 2.25 * s, roofTopY - 0.14 * s - headSize * 0.5)
	driverPart("Part", "DriverSilhouetteTorso", Vector3.new(1.26 * s, 1.40 * s, 0.62 * s), jacketColor, CFrame.new(seatX, seatTopY + 0.92 * s, seatZ + 0.1 * s) * CFrame.Angles(math.rad(-6), 0, 0))
	driverPart("Part", "DriverSilhouetteHelmet", Vector3.new(headSize, headSize, headSize), skinColor, CFrame.new(seatX, headY, seatZ + 0.05 * s), Enum.PartType.Ball)
	local wheelRimY = sillTopY + 0.28 * s
	local wheelRimZ = cabFrontZ + 1.22 * s
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		local shoulder = Vector3.new(seatX + sx * 0.70 * s, seatTopY + 1.46 * s, seatZ + 0.05 * s)
		local hand = Vector3.new(seatX + sx * 0.38 * s, wheelRimY, wheelRimZ)
		local armVec = hand - shoulder
		local armLen = math.max(0.75 * s, armVec.Magnitude)
		local armCF = CFrame.lookAt(shoulder + armVec * 0.5, hand)
		local arm = driverPart("Part", "DriverArm" .. tag, Vector3.new(0.32 * s, 0.32 * s, armLen), jacketColor, armCF)
		arm:SetAttribute("ShoulderSeat", shoulder - seatCenter)
		driverPart("Part", "DriverHand" .. tag, Vector3.new(0.40 * s, 0.28 * s, 0.40 * s), skinColor, CFrame.new(hand))
	end

	-- 8. SLOPED FASTBACK / CONTOURED REAR DECK SCULPTING PER CLASS
	bedFloorY = halfH + 0.12 * s
	bedFrontZ = rearGlassEndZ + 0.15 * s
	if style.Rear == "Deck" or style.Rear == "Hatch" or style.Rear == "Fastback" then
		local trunkLen = math.max(0.45 * s, bodyRearZ - rearGlassEndZ)
		-- Sloped tapered rear deck + cylindrical trailing decklid roll (eliminates flat horizontal 90-deg trunk box!)
		paint(
			kit,
			"TrunkDeck",
			Vector3.new(bodyCoreW * 0.88, bandH * 0.94, trunkLen),
			CFrame.new(0, hoodY - 0.03 * s, rearGlassEndZ + trunkLen * 0.5) * CFrame.Angles(math.rad(-4), 0, 0),
			primaryColor
		)
		local deckRoll = kitAdd(
			kit,
			"Part",
			"TrunkTrailingFillet",
			Vector3.new(bodyCoreW * 0.88, 0.34 * s, 0.34 * s),
			primaryColor,
			Enum.Material.SmoothPlastic,
			CFrame.new(0, sillTopY - 0.17 * s, bodyRearZ - 0.14 * s),
			{ Shape = Enum.PartType.Cylinder }
		)
		applyClearcoatFinish(deckRoll, primaryColor, kit.Finish)
		deckRoll:SetAttribute("BodyPaint", true)

		if style.Rear == "Hatch" and not cfg.HasRallyKit then
			paintWedge(
				kit,
				"HatchSpoilerLip",
				Vector3.new(roofW * 0.98, 0.24 * s, 0.85 * s),
				CFrame.new(0, roofTopY + 0.02 * s, cabRearZ + 0.28 * s) * CFrame.Angles(0, math.rad(180), 0),
				primaryColor
			)
		elseif cfg.Id == "Sedan" or cfg.Id == "Muscle" then
			trimWedge(
				kit,
				"SedanDeckLip",
				Vector3.new(bodyCoreW * 0.84, 0.15 * s, 0.38 * s),
				CFrame.new(0, sillTopY + 0.04 * s, bodyRearZ - 0.18 * s) * CFrame.Angles(0, math.rad(180), 0)
			)
		end
		local thirdBrake = neon(kit, "ThirdBrakeLight", Vector3.new(roofW * 0.42, 0.06 * s, 0.07 * s), CFrame.new(0, roofTopY - 0.18 * s, cabRearZ + 0.12 * s), Palette.Styles.Taillight.Color)
		Palette.applyTaillight(thirdBrake)
		trim(kit, "RoofAntenna", Vector3.new(0.07 * s, 0.28 * s, 0.24 * s), CFrame.new(0, roofTopY + 0.14 * s, cabRearZ - 0.32 * s) * CFrame.Angles(math.rad(-28), 0, 0))
	elseif style.Rear == "Wagon" then
		paint(kit, "TrunkDeck", Vector3.new(bodyCoreW * 0.90, bandH, math.max(0.3 * s, bodyRearZ - rearGlassEndZ)), CFrame.new(0, hoodY, (rearGlassEndZ + bodyRearZ) * 0.5), primaryColor)
		paint(kit, "RoofSpoiler", Vector3.new(roofW * 0.98, 0.16 * s, 0.70 * s), CFrame.new(0, roofTopY - 0.02 * s, cabRearZ + 0.22 * s), primaryColor)
		local thirdBrake = neon(kit, "ThirdBrakeLight", Vector3.new(roofW * 0.42, 0.06 * s, 0.07 * s), CFrame.new(0, roofTopY - 0.10 * s, cabRearZ + 0.52 * s), Palette.Styles.Taillight.Color)
		Palette.applyTaillight(thirdBrake)
	end

	-- 9. SCULPTED FRONT FASCIA, SPLITTER WEDGE & SOFT NON-BLOOMING LED PROJECTOR HEADLIGHTS
	local fasciaW = if cfg.HasTracks then bodyCoreW * 1.02 else w * 0.98
	paint(kit, "FrontBumper", Vector3.new(fasciaW, h * 0.23, 0.50 * s), CFrame.new(0, -h * 0.18, bodyFrontZ - 0.16 * s), primaryColor)
	trim(kit, "FrontValance", Vector3.new(fasciaW * 0.97, h * 0.14, 0.46 * s), CFrame.new(0, -h * 0.35, bodyFrontZ - 0.15 * s))
	local splitterDepth = if cfg.Id == "Sports" or cfg.Id == "Muscle" or cfg.Id == "Rally" or cfg.Id == "Sedan" or cfg.Id == "Compact" then 0.84 * s else 0.74 * s
	trimWedge(kit, "FrontSplitter", Vector3.new(fasciaW * 1.01, 0.14 * s, splitterDepth), CFrame.new(0, -h * 0.42, bodyFrontZ - splitterDepth * 0.42))
	local airDam = trim(kit, "FrontAirDam", Vector3.new(fasciaW * 0.52, h * 0.13, 0.28 * s), CFrame.new(0, -h * 0.34, bodyFrontZ - 0.32 * s), nil, Enum.Material.DiamondPlate)
	Palette.applyDiamondPlate(airDam)

	local grilleH = if cfg.HasSemiRig then (bandH + h * 0.32) else h * 0.23
	local grilleY = if cfg.HasSemiRig then (halfH + bandH * 0.28) else h * 0.13
	local frontTrim = chrome(kit, "FrontGrilleTrim", Vector3.new(hoodW * 0.56, grilleH, 0.12 * s), CFrame.new(0, grilleY, bodyFrontZ - 0.09 * s))
	frontTrim:SetAttribute("NeonTrimCandidate", true)
	frontTrim:SetAttribute("RestTrimKind", "Chrome")

	local grille = trim(kit, "FrontGrille", Vector3.new(hoodW * 0.51, grilleH * 0.84, 0.15 * s), CFrame.new(0, grilleY, bodyFrontZ - 0.12 * s), nil, Enum.Material.DiamondPlate)
	Palette.applyUndercarriage(grille)
	local emblem = chrome(kit, "GrilleEmblem", Vector3.new(0.28 * s, 0.28 * s, 0.09 * s), CFrame.new(0, grilleY, bodyFrontZ - 0.20 * s) * CFrame.Angles(0, 0, math.rad(45)))
	emblem.CastShadow = false

	if cfg.HasBulldozerBlade or cfg.HasLeviathanArmor then
		-- Tracked Siege Rigs: Primary LED floodlights elevated onto upper cab ROPS / stealth brow so front blades NEVER block them!
		local lightBarY = roofTopY + 0.26 * s
		local lightBarZ = cabFrontZ - 0.06 * s
		trim(kit, "ROPSLightBarMount", Vector3.new(cabW * 0.90, 0.16 * s, 0.24 * s), CFrame.new(0, lightBarY - 0.10 * s, lightBarZ))

		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			local lx = sx * (cabW * 0.31)
			trim(kit, "HeadlightHousing" .. tag, Vector3.new(0.88 * s, 0.48 * s, 0.42 * s), CFrame.new(lx, lightBarY + 0.08 * s, lightBarZ))
			local headlight = neon(kit, "Headlight" .. tag, Vector3.new(0.72 * s, 0.32 * s, 0.14 * s), CFrame.new(lx, lightBarY + 0.08 * s, lightBarZ - 0.17 * s), Palette.Styles.HeadlightLens.Color)
			Palette.applyHeadlightLens(headlight)

			local lensCover = kitAdd(kit, "Part", "HeadlightCover" .. tag, Vector3.new(0.78 * s, 0.38 * s, 0.05 * s), Palette.Styles.HeadlightCover.Color, Palette.Styles.HeadlightCover.Material, CFrame.new(lx, lightBarY + 0.08 * s, lightBarZ - 0.23 * s))
			Palette.applyHeadlightCover(lensCover)
			lensCover.Reflectance = 0.30
			lensCover.Transparency = 0.42
			lensCover.CastShadow = false

			local spot = Instance.new("SpotLight")
			spot.Name = "HeadlightBeam"
			spot.Face = Enum.NormalId.Front
			spot.Brightness = 2.6
			spot.Range = 62
			spot.Angle = 58
			spot.Color = Color3.fromRGB(224, 232, 242)
			spot.Enabled = true
			spot.Parent = headlight

			local poolAtt = Instance.new("Attachment")
			poolAtt.Name = "HeadlightPoolAttachment" .. tag
			poolAtt.CFrame = CFrame.new(lx, lightBarY, lightBarZ - 0.38 * s) * CFrame.Angles(math.rad(-26), 0, 0)
			poolAtt.Parent = chassis
			local pool = Instance.new("SpotLight")
			pool.Name = "HeadlightPool"
			pool.Face = Enum.NormalId.Front
			pool.Brightness = 1.8
			pool.Range = 42
			pool.Angle = 76
			pool.Shadows = false
			pool.Color = Color3.fromRGB(220, 228, 238)
			pool.Enabled = true
			pool.Parent = poolAtt
		end
	else
		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			local hx = sx * (fasciaW * 0.35)
			local hy = h * 0.20
			trim(kit, "HeadlightHousing" .. tag, Vector3.new(fasciaW * 0.22, h * 0.18, 0.20 * s), CFrame.new(hx, hy, bodyFrontZ - 0.06 * s))

			local headlight = neon(kit, "Headlight" .. tag, Vector3.new(fasciaW * 0.15, h * 0.095, 0.11 * s), CFrame.new(hx, hy, bodyFrontZ - 0.13 * s), Palette.Styles.HeadlightLens.Color)
			Palette.applyHeadlightLens(headlight)

			chrome(
				kit,
				"HeadlightProjectorRing" .. tag,
				Vector3.new(0.13 * s, h * 0.10, h * 0.10),
				CFrame.new(hx - sx * (fasciaW * 0.03), hy, bodyFrontZ - 0.14 * s) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)

			local lensCover = kitAdd(
				kit,
				"Part",
				"HeadlightCover" .. tag,
				Vector3.new(fasciaW * 0.20, h * 0.16, 0.05 * s),
				Palette.Styles.HeadlightCover.Color,
				Palette.Styles.HeadlightCover.Material,
				CFrame.new(hx, hy, bodyFrontZ - 0.19 * s) * CFrame.Angles(0, math.rad(-sx * 6), 0)
			)
			Palette.applyHeadlightCover(lensCover)
			lensCover.Reflectance = 0.30
			lensCover.Transparency = 0.42
			lensCover.CastShadow = false

			local spot = Instance.new("SpotLight")
			spot.Name = "HeadlightBeam"
			spot.Face = Enum.NormalId.Front
			spot.Brightness = 2.4
			spot.Range = 56
			spot.Angle = 55
			spot.Color = Color3.fromRGB(224, 232, 242)
			spot.Enabled = true
			spot.Parent = headlight

			local poolAtt = Instance.new("Attachment")
			poolAtt.Name = "HeadlightPoolAttachment" .. tag
			poolAtt.CFrame = CFrame.new(sx * (fasciaW * 0.30), -h * 0.10, bodyFrontZ - 0.28 * s) * CFrame.Angles(math.rad(-22), 0, 0)
			poolAtt.Parent = chassis
			local pool = Instance.new("SpotLight")
			pool.Name = "HeadlightPool"
			pool.Face = Enum.NormalId.Front
			pool.Brightness = 1.6
			pool.Range = 34
			pool.Angle = 75
			pool.Shadows = false
			pool.Color = Color3.fromRGB(220, 228, 238)
			pool.Enabled = true
			pool.Parent = poolAtt

			local turnSig = neon(kit, "TurnSignal" .. tag, Vector3.new(fasciaW * 0.05, h * 0.05, 0.12 * s), CFrame.new(sx * (fasciaW * 0.45), hy, bodyFrontZ - 0.13 * s), SIGNAL_COLOR)
			Palette.applyAmberSignal(turnSig)
			turnSig.CastShadow = false
		end
	end

	-- 10. SHOWPIECE REAR FASCIA (Wrap-Around 3-Element LED Taillights, Smoked Glass Covers, Recessed Plate Cove, Diffuser & Dual/Quad Exhausts)
	local rearFasciaPanel = kitAdd(
		kit,
		"Part",
		"RearFasciaPanel",
		Vector3.new(fasciaW * 0.90, h * 0.26, 0.10 * s),
		FASCIA_RECESS_COLOR,
		Enum.Material.Metal,
		CFrame.new(0, h * 0.19, bodyRearZ + 0.05 * s),
		{ CastShadow = false }
	)
	applyFasciaRecessLifted(rearFasciaPanel)

	paint(kit, "RearBumper", Vector3.new(fasciaW * 0.92, h * 0.22, 0.46 * s), CFrame.new(0, -h * 0.18, bodyRearZ + 0.15 * s), primaryColor)
	-- Wrap-around curved rear bumper end-caps
	for _, sx in ipairs({ -1, 1 }) do
		local bCap = kitAdd(
			kit,
			"Part",
			"RearBumperCap" .. (if sx < 0 then "L" else "R"),
			Vector3.new(h * 0.22, 0.48 * s, 0.48 * s),
			primaryColor,
			Enum.Material.Metal,
			CFrame.new(sx * (fasciaW * 0.46), -h * 0.18, bodyRearZ + 0.14 * s) * CFrame.Angles(0, 0, math.rad(90)),
			{ Shape = Enum.PartType.Cylinder }
		)
		applyClearcoatFinish(bCap, primaryColor, kit.Finish)
		bCap:SetAttribute("BodyPaint", true)
	end

	trim(kit, "RearValance", Vector3.new(fasciaW * 0.94, h * 0.15, 0.44 * s), CFrame.new(0, -h * 0.35, bodyRearZ + 0.14 * s))

	if style.Rear == "Hatch" or style.Rear == "Deck" or style.Rear == "Fastback" or style.Rear == "Wagon" then
		trimWedge(
			kit,
			"RearDiffuserRamp",
			Vector3.new(fasciaW * 0.78, 0.17 * s, 0.56 * s),
			CFrame.new(0, -h * 0.42, bodyRearZ + 0.18 * s) * CFrame.Angles(0, math.rad(180), 0)
		)
		local finCount = if cfg.Id == "Sports" then 4 else 3
		for fIdx = 1, finCount do
			local frac = (fIdx - (finCount + 1) * 0.5) / finCount
			local fin = trim(
				kit,
				"RearDiffuserFin_" .. tostring(fIdx),
				Vector3.new(0.06 * s, 0.24 * s, 0.56 * s),
				CFrame.new(frac * (fasciaW * 0.54), -h * 0.39, bodyRearZ + 0.22 * s)
			)
			fin.CastShadow = false
		end
	end

	-- 3-Element Sculpted Wrap-Around LED Taillight Clusters (Outer Ruby Lens + Slim Inner Light-Blade + Amber Corner + Reverse Strip + Smoked Glass Cover)
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		local bezel = kitAdd(
			kit,
			"Part",
			"TaillightHousing" .. tag,
			Vector3.new(fasciaW * 0.29, h * 0.18, 0.13 * s),
			FASCIA_RECESS_COLOR,
			Enum.Material.Metal,
			CFrame.new(sx * (fasciaW * 0.33), h * 0.21, bodyRearZ + 0.08 * s) * CFrame.Angles(0, math.rad(sx * 5), 0),
			{ CastShadow = false }
		)
		applyFasciaRecessLifted(bezel)

		-- Element 1: Outer sculpted ruby LED housing
		local tail = neon(
			kit,
			"Taillight" .. tag,
			Vector3.new(fasciaW * 0.16, h * 0.105, 0.14 * s),
			CFrame.new(sx * (fasciaW * 0.35), h * 0.22, bodyRearZ + 0.105 * s) * CFrame.Angles(0, math.rad(sx * 5), 0),
			Palette.Styles.Taillight.Color
		)
		Palette.applyTaillight(tail)
		tail.CastShadow = false
		addPointLight(tail, Palette.Styles.Taillight.Color, 6, 0.65)

		-- Element 2: Slim inner LED brake lightbar blade (BrakeLightL / BrakeLightR) tapering toward the center emblem
		local innerBlade = neon(
			kit,
			"BrakeLight" .. tag,
			Vector3.new(fasciaW * 0.13, h * 0.055, 0.135 * s),
			CFrame.new(sx * (fasciaW * 0.20), h * 0.24, bodyRearZ + 0.105 * s),
			Palette.Styles.Taillight.Color
		)
		Palette.applyTaillight(innerBlade)
		innerBlade.CastShadow = false
		addPointLight(innerBlade, Palette.Styles.Taillight.Color, 5, 0.55)

		-- Element 3: Wrap-around amber turn-signal corner optic + crisp cool-white reverse optic
		local amberCorner = neon(
			kit,
			"TaillightAmber" .. tag,
			Vector3.new(fasciaW * 0.055, h * 0.085, 0.15 * s),
			CFrame.new(sx * (fasciaW * 0.45), h * 0.22, bodyRearZ + 0.09 * s) * CFrame.Angles(0, math.rad(sx * 12), 0),
			SIGNAL_COLOR
		)
		Palette.applyAmberSignal(amberCorner)
		amberCorner.CastShadow = false

		local revLight = kitAdd(
			kit,
			"Part",
			"ReverseLight" .. tag,
			Vector3.new(fasciaW * 0.09, h * 0.042, 0.135 * s),
			Color3.fromRGB(214, 222, 232),
			Enum.Material.Glass,
			CFrame.new(sx * (fasciaW * 0.24), h * 0.165, bodyRearZ + 0.105 * s),
			{ Reflectance = 0.22, CastShadow = false }
		)
		local _ = revLight

		-- Thin smoked glass lens cover over the taillight cluster for crisp specular clearcoat glint
		kitAdd(
			kit,
			"Part",
			"TaillightCover" .. tag,
			Vector3.new(fasciaW * 0.28, h * 0.17, 0.04 * s),
			Color3.fromRGB(96, 26, 30),
			Enum.Material.Glass,
			CFrame.new(sx * (fasciaW * 0.33), h * 0.21, bodyRearZ + 0.185 * s) * CFrame.Angles(0, math.rad(sx * 5), 0),
			{ Reflectance = 0.28, Transparency = 0.48, CastShadow = false }
		)
	end

	local rearTrim = chrome(kit, "RearTrimBar", Vector3.new(fasciaW * 0.34, 0.05 * s, 0.09 * s), CFrame.new(0, h * 0.27, bodyRearZ + 0.10 * s))
	rearTrim.CastShadow = false
	rearTrim:SetAttribute("NeonTrimCandidate", true)
	rearTrim:SetAttribute("RestTrimKind", "Chrome")
	local rearBadge = chrome(kit, "RearEmblemBadge", Vector3.new(0.24 * s, 0.24 * s, 0.10 * s), CFrame.new(0, h * 0.27, bodyRearZ + 0.12 * s) * CFrame.Angles(0, 0, math.rad(45)))
	rearBadge.CastShadow = false

	-- Recessed Angled License-Plate Cove + Flush Dark Gunmetal Frame (raised cleanly onto rear fascia!)
	local procPlateY = math.max(-h * 0.02, bodyBottomY + math.max(0.78 * s, h * 0.24))
	local plateCove = kitAdd(
		kit,
		"Part",
		"PlateRecessCove",
		Vector3.new(1.86 * s, 0.90 * s, 0.12 * s),
		FASCIA_RECESS_COLOR,
		Enum.Material.Metal,
		CFrame.new(0, procPlateY + 0.01 * s, bodyRearZ + 0.12 * s),
		{ CastShadow = false }
	)
	applyFasciaRecessLifted(plateCove)
	trim(kit, "PlateCoveBrow", Vector3.new(1.92 * s, 0.09 * s, 0.18 * s), CFrame.new(0, procPlateY + 0.45 * s, bodyRearZ + 0.16 * s))
	trim(
		kit,
		"LicensePlateFrame",
		Vector3.new(1.64 * s, 0.80 * s, 0.14 * s),
		CFrame.new(0, procPlateY, bodyRearZ + 0.15 * s) * CFrame.Angles(math.rad(-7), 0, 0),
		Color3.fromRGB(36, 42, 52),
		Enum.Material.Metal
	)

	local plateText = if (opts.OwnerUserId or 0) > 0
		then string.format("IRN-%03d", (opts.OwnerUserId :: number) % 1000)
		else string.format("IRN-%03d", math.random(100, 999))
	local plate = kitAdd(
		kit,
		"Part",
		"LicensePlate",
		Vector3.new(1.48 * s, 0.66 * s, 0.08 * s),
		Palette.Colors.LaneYellow,
		Enum.Material.SmoothPlastic,
		CFrame.new(0, procPlateY, bodyRearZ + 0.20 * s) * CFrame.Angles(math.rad(-7), 0, 0),
		{ Reflectance = 0.05 }
	)
	makePlateGui(plate, plateText)

	if not cfg.HasTracks and not cfg.HasSemiRig then
		local exhaustXs = if cfg.Id == "Sports"
			then { -0.32, -0.21, 0.21, 0.32 }
			elseif cfg.Id == "Compact"
			then { -0.09, 0.09 }
			else { -0.30, 0.30 }
		for idx, ex in ipairs(exhaustXs) do
			local exhaust = chrome(
				kit,
				"Exhaust_" .. tostring(idx),
				Vector3.new(0.50 * s, 0.34 * s, 0.34 * s),
				CFrame.new(fasciaW * ex, -h * 0.35, bodyRearZ + 0.28 * s) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			exhaust.Name = if idx == 1 then "ExhaustL" elseif idx == #exhaustXs then "ExhaustR" else exhaust.Name
			kitAdd(
				kit,
				"Part",
				"ExhaustTipInner_" .. tostring(idx),
				Vector3.new(0.52 * s, 0.22 * s, 0.22 * s),
				Color3.fromRGB(14, 15, 18),
				Enum.Material.SmoothPlastic,
				CFrame.new(fasciaW * ex, -h * 0.35, bodyRearZ + 0.30 * s) * CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder }
			)
		end
	end

	-- 11. SIGNATURE 3D SCULPTED KITS ACROSS ALL 14 ARCHETYPES
	if cfg.Id == "Compact" then
		-- Hot-Hatch elevated roof spoiler wing + twin hood turbo vents
		for _, sx in ipairs({ -1, 1 }) do
			trim(kit, "HatchWingMount_" .. tostring(sx), Vector3.new(0.12 * s, 0.32 * s, 0.42 * s), CFrame.new(sx * (cabW * 0.36), roofTopY + 0.12 * s, cabRearZ + 0.18 * s))
			trimWedge(kit, "CompactHoodVent_" .. tostring(sx), Vector3.new(hoodW * 0.18, 0.08 * s, deckLen * 0.42), CFrame.new(sx * (hoodW * 0.24), sillTopY + 0.03 * s, bodyFrontZ + noseLen + deckLen * 0.48)).CastShadow = false
		end
		local hWing = secondaryPaint(kit, "HatchAeroWing", Vector3.new(cabW * 1.02, 0.12 * s, 0.92 * s), CFrame.new(0, roofTopY + 0.30 * s, cabRearZ + 0.34 * s) * CFrame.Angles(math.rad(-10), 0, 0), secondaryColor)
		hWing:SetAttribute("NeonTrimCandidate", true)
		hWing:SetAttribute("RestTrimKind", "DarkSteel")
	elseif cfg.Id == "Sedan" then
		for _, sx in ipairs({ -1, 1 }) do
			trimWedge(kit, "SedanHoodVent_" .. tostring(sx), Vector3.new(hoodW * 0.16, 0.08 * s, deckLen * 0.44), CFrame.new(sx * (hoodW * 0.24), sillTopY + 0.03 * s, bodyFrontZ + noseLen + deckLen * 0.48)).CastShadow = false
		end
	elseif cfg.Id == "Sports" then
		paintWedge(kit, "SportsRoofAirScoop", Vector3.new(roofW * 0.30, 0.20 * s, 1.12 * s), CFrame.new(0, roofTopY + 0.10 * s, cabCenterZ + 0.24 * s) * CFrame.Angles(0, math.rad(180), 0), secondaryColor).CastShadow = false
		for _, sx in ipairs({ -1, 1 }) do
			trimWedge(kit, "SportsHoodVent_" .. tostring(sx), Vector3.new(hoodW * 0.16, 0.08 * s, deckLen * 0.46), CFrame.new(sx * (hoodW * 0.24), sillTopY + 0.03 * s, bodyFrontZ + noseLen + deckLen * 0.46)).CastShadow = false
		end
	end

	if cfg.HasMuscleCowl then
		-- Tempest V8 Muscle: subtle satin hood cowl induction bulge (tagged NativeMuscleBlower so Engine Lv.2+ upgrades cleanly!)
		local cowlZ = bodyFrontZ + noseLen + deckLen * 0.52
		local cowlRamp = trimWedge(
			kit,
			"BlowerScoop",
			Vector3.new(hoodW * 0.38, 0.22 * s, deckLen * 0.56),
			CFrame.new(0, sillTopY + 0.11 * s, cowlZ) * CFrame.Angles(0, math.rad(180), 0),
			secondaryColor,
			Enum.Material.SmoothPlastic
		)
		cowlRamp.Reflectance = 0.04
		cowlRamp:SetAttribute("NativeMuscleBlower", true)

		local cowlVent = trim(kit, "BlowerBase", Vector3.new(hoodW * 0.34, 0.16 * s, 0.22 * s), CFrame.new(0, sillTopY + 0.09 * s, cowlZ - deckLen * 0.26))
		cowlVent:SetAttribute("NativeMuscleBlower", true)

		for _, sx in ipairs({ -0.12, 0.12 }) do
			secondaryPaint(kit, "RacingStripe", Vector3.new(w * 0.09, 0.025 * s, len * 0.88), CFrame.new(w * sx, sillTopY + 0.02 * s, 0), secondaryColor)
		end
		for _, sx in ipairs({ -1, 1 }) do
			chrome(kit, if sx < 0 then "SidePipeL" else "SidePipeR", Vector3.new(0.24 * s, 0.24 * s, math.max(1.5 * s, tubLen * 0.76)), CFrame.new(sx * (w * 0.49 + 0.07 * s), bodyBottomY + 0.22 * s, 0.22 * s))
		end
	end

	if cfg.HasRallyKit then
		-- Frostbite AWD Rally: roof air intake scoop, 4 front rally fog light pods, high bi-plane rally wing & mudflaps
		paintWedge(kit, "RallyRoofScoop", Vector3.new(cabW * 0.34, 0.26 * s, 1.15 * s), CFrame.new(0, roofTopY + 0.12 * s, cabFrontZ + 0.65 * s) * CFrame.Angles(0, math.rad(180), 0), secondaryColor)
		trim(kit, "RallyRoofScoopInlet", Vector3.new(cabW * 0.28, 0.18 * s, 0.14 * s), CFrame.new(0, roofTopY + 0.11 * s, cabFrontZ + 0.08 * s))

		-- 4 Front Rally Fog Pods mounted across a hood/bumper light-pod bar
		trim(kit, "RallyFogPodBar", Vector3.new(w * 0.56, 0.14 * s, 0.26 * s), CFrame.new(0, h * 0.32, bodyFrontZ - 0.26 * s))
		for idx, fx in ipairs({ -0.21, -0.07, 0.07, 0.21 }) do
			trim(
				kit,
				"RallyFogHousing_" .. tostring(idx),
				Vector3.new(0.32 * s, 0.46 * s, 0.46 * s),
				CFrame.new(w * fx, h * 0.46, bodyFrontZ - 0.30 * s) * CFrame.Angles(0, math.rad(90), 0),
				secondaryColor
			)
			local podLens = neon(
				kit,
				"RallyFogPod_" .. tostring(idx),
				Vector3.new(0.08 * s, 0.36 * s, 0.36 * s),
				CFrame.new(w * fx, h * 0.46, bodyFrontZ - 0.44 * s) * CFrame.Angles(0, math.rad(90), 0),
				Palette.Styles.HeadlightLens.Color,
				Enum.PartType.Cylinder
			)
			Palette.applyHeadlightLens(podLens)
		end

		-- High-wing bi-plane WRC rally spoiler + mudflaps
		for _, sx in ipairs({ -1, 1 }) do
			secondaryPaint(kit, "RallyWingSidePlate_" .. tostring(sx), Vector3.new(0.10 * s, 0.96 * s, 1.18 * s), CFrame.new(sx * (cabW * 0.48), roofTopY - 0.10 * s, cabRearZ + 0.42 * s), primaryColor)
			local flap = trim(kit, "RallyMudflap_" .. tostring(sx), Vector3.new(wheelWidth * 0.95, 0.65 * s, 0.08 * s), CFrame.new(sx * trackX, wheelY - wheelR * 0.35, wbZ + wheelR + 0.12 * s), accentColor, Enum.Material.SmoothPlastic)
			flap.Reflectance = 0.02
		end
		paint(kit, "RallyWingUpper", Vector3.new(cabW * 0.98, 0.11 * s, 0.92 * s), CFrame.new(0, roofTopY + 0.30 * s, cabRearZ + 0.44 * s) * CFrame.Angles(math.rad(-10), 0, 0), primaryColor)
		secondaryPaint(kit, "RallyWingLower", Vector3.new(cabW * 0.94, 0.09 * s, 0.72 * s), CFrame.new(0, roofTopY - 0.12 * s, cabRearZ + 0.48 * s) * CFrame.Angles(math.rad(-6), 0, 0), secondaryColor)
	end

	if cfg.HasSpoiler then
		for _, sx in ipairs({ -1, 1 }) do
			trim(kit, "SpoilerStrut", Vector3.new(0.14 * s, 0.64 * s, 0.44 * s), CFrame.new(sx * (w * 0.28), sillTopY + 0.32 * s, bodyRearZ - 0.56 * s))
		end
		local wing = secondaryPaint(kit, "SpoilerWing", Vector3.new(w * 0.94, 0.12 * s, 1.18 * s), CFrame.new(0, sillTopY + 0.66 * s, bodyRearZ - 0.52 * s) * CFrame.Angles(math.rad(-8), 0, 0), secondaryColor)
		if cfg.Id == "Sports" then
			wing:SetAttribute("NeonTrimCandidate", true)
			wing:SetAttribute("RestTrimKind", "DarkSteel")
		end
		for _, sx in ipairs({ -1, 1 }) do
			secondaryPaint(kit, "SpoilerEndplate", Vector3.new(0.08 * s, 0.44 * s, 1.04 * s), CFrame.new(sx * (w * 0.47), sillTopY + 0.55 * s, bodyRearZ - 0.52 * s), secondaryColor)
		end
	end

	if cfg.HasHypercarAero then
		-- Vortex GT Hypercar: tear-drop canopy spine, side aero coves, front dive planes, engine louvers & soft LED blades
		local softAccent = Palette.darken(accentColor, 0.80)
		for _, sx in ipairs({ -1, 1 }) do
			local nSide = neon(kit, "HyperSideBlade", Vector3.new(0.08 * s, 0.07 * s, len * 0.64), CFrame.new(sx * (w * 0.49), bodyBottomY - 0.01 * s, 0), softAccent)
			nSide:SetAttribute("NeonTrimCandidate", true)
			nSide:SetAttribute("AlwaysNeon", true)

			trimWedge(
				kit,
				if sx < 0 then "SideIntakeL" else "SideIntakeR",
				Vector3.new(0.30 * s, h * 0.34, 1.65 * s),
				CFrame.new(sx * (w * 0.47), -h * 0.04, wbZ - archLen * 0.5 - 0.92 * s) * CFrame.Angles(0, math.rad(sx * 90), 0)
			)
			trimWedge(
				kit,
				"FrontAeroCanard_" .. tostring(sx),
				Vector3.new(0.34 * s, 0.09 * s, 0.58 * s),
				CFrame.new(sx * (w * 0.50), -h * 0.28, bodyFrontZ - 0.12 * s) * CFrame.Angles(math.rad(-14), math.rad(-sx * 18), 0)
			)
		end
		trim(kit, "AeroSharkFin", Vector3.new(0.08 * s, glassH * 0.55, rwLen * 0.85), CFrame.new(0, glassY + glassH * 0.10, cabRearZ + rwLen * 0.42))
		for lIdx = 1, 3 do
			trim(
				kit,
				"EngineDeckLouver_" .. tostring(lIdx),
				Vector3.new(cabW * 0.62, 0.05 * s, 0.26 * s),
				CFrame.new(0, sillTopY + 0.06 * s + (3 - lIdx) * 0.05 * s, cabRearZ + rwLen * 0.30 + lIdx * 0.40 * s) * CFrame.Angles(math.rad(-14), 0, 0)
			)
		end
	end

	if cfg.HasRoofRails then
		-- Sentinel 4x4 Armored SUV: tactical roof rack, side steps, angled steel bullbar, front skid plate & rear spare tire
		for _, sx in ipairs({ -1, 1 }) do
			trim(kit, "RoofRail", Vector3.new(0.16 * s, 0.18 * s, cabLen * 0.82), CFrame.new(sx * (cabW * 0.44), roofTopY + 0.10 * s, cabCenterZ))
			local step = trim(kit, "SideStep", Vector3.new(0.46 * s, 0.12 * s, math.max(1.5 * s, tubLen * 0.86)), CFrame.new(sx * (w * 0.49 + 0.06 * s), bodyBottomY - 0.03 * s, 0), nil, Enum.Material.DiamondPlate)
			Palette.applyDiamondPlate(step)
		end
		for _, cz in ipairs({ -0.28, 0.28 }) do
			trim(kit, "RoofCrossbar", Vector3.new(cabW * 0.90, 0.08 * s, 0.14 * s), CFrame.new(0, roofTopY + 0.16 * s, cabCenterZ + cabLen * cz))
		end
		secondaryPaint(kit, "RoofCargoBox", Vector3.new(cabW * 0.44, 0.34 * s, cabLen * 0.46), CFrame.new(0, roofTopY + 0.36 * s, cabCenterZ), secondaryColor)
		trim(kit, "BullBar", Vector3.new(w * 0.66, h * 0.26, 0.20 * s), CFrame.new(0, h * 0.04, bodyFrontZ - 0.52 * s) * CFrame.Angles(math.rad(12), 0, 0))
		trimWedge(kit, "SkidPlateFront", Vector3.new(w * 0.56, 0.24 * s, 0.52 * s), CFrame.new(0, -h * 0.35, bodyFrontZ - 0.38 * s), Color3.fromRGB(148, 156, 166), Enum.Material.Metal)
		for _, bx in ipairs({ -0.27, 0.27 }) do
			trim(kit, "BullBarPost", Vector3.new(0.18 * s, h * 0.46, 0.18 * s), CFrame.new(w * bx, -h * 0.08, bodyFrontZ - 0.48 * s) * CFrame.Angles(math.rad(12), 0, 0))
		end
		local spare = kitAdd(
			kit,
			"Part",
			"SpareTire",
			Vector3.new(wheelWidth * 0.76, wheelDiameter * 0.70, wheelDiameter * 0.70),
			TIRE_RUBBER_COLOR,
			MAT_RUBBER,
			CFrame.new(w * 0.18, glassY - glassH * 0.22, bodyRearZ + 0.44 * s) * CFrame.Angles(0, math.rad(90), 0),
			{ Shape = Enum.PartType.Cylinder }
		)
		applyLiftedTire(spare, 2)
		chrome(
			kit,
			"SpareTireHub",
			Vector3.new(wheelWidth * 0.84, wheelDiameter * 0.36, wheelDiameter * 0.36),
			CFrame.new(w * 0.18, glassY - glassH * 0.22, bodyRearZ + 0.44 * s) * CFrame.Angles(0, math.rad(90), 0),
			Enum.PartType.Cylinder
		)
	end

	if cfg.HasTruckBed then
		-- Tundra Rammer 6x6 & Glacier XL Monster: open diamond-plate cargo bed, inner tubs, chase rollbar & roof pods
		local bedLen = math.max(1.2 * s, bodyRearZ - bedFrontZ)
		local bedZ = bedFrontZ + bedLen * 0.5
		local bedFloor = trim(kit, "TruckBedFloor", Vector3.new(w * 0.88, 0.22 * s, bedLen), CFrame.new(0, bedFloorY, bedZ), nil, Enum.Material.DiamondPlate)
		Palette.applyDiamondPlate(bedFloor)
		for _, sx in ipairs({ -1, 1 }) do
			paint(kit, "TruckBedWall", Vector3.new(0.30 * s, bandH, bedLen), CFrame.new(sx * (w * 0.45), hoodY, bedZ), primaryColor)
			chrome(kit, "BedRail", Vector3.new(0.11 * s, 0.11 * s, bedLen * 0.92), CFrame.new(sx * (w * 0.45), sillTopY + 0.05 * s, bedZ))
			local tubZ = if cfg.HasSixWheels then (wbZ - wheelDiameter * 0.56) else wbZ
			local tubSpan = if cfg.HasSixWheels then (wheelDiameter * 2.15) else (archLen * 0.82)
			local tub = trim(kit, "BedWheelTub_" .. tostring(sx), Vector3.new(0.58 * s, bandH * 0.58, tubSpan), CFrame.new(sx * (w * 0.35), bedFloorY + bandH * 0.29, tubZ))
			Palette.applyUndercarriage(tub)
		end
		paint(kit, "Tailgate", Vector3.new(w * 0.92, bandH, 0.28 * s), CFrame.new(0, hoodY, bodyRearZ - 0.14 * s), primaryColor)
		paint(kit, "BedBulkhead", Vector3.new(w * 0.92, bandH, 0.28 * s), CFrame.new(0, hoodY, bedFrontZ + 0.14 * s), primaryColor)
		local tbox = trim(kit, "BedToolbox", Vector3.new(w * 0.82, 0.42 * s, 0.88 * s), CFrame.new(0, bedFloorY + 0.32 * s, bedFrontZ + 0.78 * s), nil, Enum.Material.DiamondPlate)
		Palette.applyDiamondPlate(tbox)
		trim(kit, "RollBar", Vector3.new(cabW * 0.94, glassH * 1.02, 0.26 * s), CFrame.new(0, glassY + 0.08 * s, bedFrontZ + 0.34 * s))
		for _, sx in ipairs({ -1, 1 }) do
			trim(
				kit,
				"RollBarKicker_" .. tostring(sx),
				Vector3.new(0.16 * s, glassH * 1.16, 0.16 * s),
				CFrame.new(sx * (cabW * 0.42), glassY, bedFrontZ + 1.12 * s) * CFrame.Angles(math.rad(-34), 0, 0)
			)
		end
		for _, fx in ipairs({ -0.28, 0, 0.28 }) do
			local rLamp = neon(kit, "RollBarFloodlight", Vector3.new(0.44 * s, 0.34 * s, 0.24 * s), CFrame.new(cabW * fx, roofTopY + 0.12 * s, bedFrontZ + 0.34 * s), Palette.Styles.HeadlightLens.Color)
			Palette.applyHeadlightLens(rLamp)
		end
	end

	if cfg.HasArmoredVanBody then
		-- Vaultbreaker Heavy Rig: armored rear vault compartment, sloped ballistic windshield visor, side armor ribs & twin vault doors
		local vaultFrontZ = cabRearZ - 0.05 * s
		local vaultLen = math.max(2.0 * s, bodyRearZ - vaultFrontZ)
		local vaultZ = vaultFrontZ + vaultLen * 0.5
		local vaultH = roofTopY + 0.28 * s - halfH
		paint(kit, "ArmoredVaultBody", Vector3.new(w * 0.96, vaultH, vaultLen), CFrame.new(0, halfH + vaultH * 0.5, vaultZ), primaryColor)
		paintWedge(kit, "ArmoredVaultRoofSlope", Vector3.new(w * 0.94, 0.28 * s, 1.2 * s), CFrame.new(0, roofTopY + 0.14 * s, vaultFrontZ + 0.6 * s), primaryColor)

		-- Sloped ballistic windshield armor visor
		trimWedge(kit, "BallisticWindshieldVisor", Vector3.new(cabW * 1.02, 0.34 * s, 0.78 * s), CFrame.new(0, roofTopY - 0.16 * s, cabFrontZ - wsLen * 0.36), secondaryColor)

		for _, sx in ipairs({ -1, 1 }) do
			local sideArmor = trim(kit, "VaultSideArmorPlate_" .. tostring(sx), Vector3.new(0.18 * s, vaultH * 0.58, vaultLen * 0.88), CFrame.new(sx * (w * 0.49), halfH + vaultH * 0.46, vaultZ), nil, Enum.Material.DiamondPlate)
			Palette.applyDiamondPlate(sideArmor)
			for rIdx = 1, 3 do
				local rz = vaultFrontZ + vaultLen * (rIdx * 0.25)
				trim(kit, string.format("VaultRib_%d_%d", sx, rIdx), Vector3.new(0.22 * s, vaultH * 0.82, 0.20 * s), CFrame.new(sx * (w * 0.49), halfH + vaultH * 0.48, rz))
			end
			-- Twin rear armored vault doors + heavy locking bars
			chrome(kit, "VaultDoorLockBar_" .. tostring(sx), Vector3.new(0.10 * s, vaultH * 0.76, 0.10 * s), CFrame.new(sx * (w * 0.14), halfH + vaultH * 0.5, bodyRearZ + 0.08 * s))
		end
		-- Front tactical cowcatcher bumper
		trimWedge(kit, "VaultCowcatcher", Vector3.new(w * 0.96, h * 0.48, 0.95 * s), CFrame.new(0, -h * 0.20, bodyFrontZ - 0.48 * s))
	end

	if cfg.HasMonsterSuspension then
		-- Glacier XL Monster: tubular sub-frame cradle, 4-link bars, dual reservoir shocks, live axles & cab stacks
		local cradleColor = Palette.realisticPaint(accentColor)
		for _, sx in ipairs({ -1, 1 }) do
			for _, sz in ipairs({ -1, 1 }) do
				trim(
					kit,
					"SuspensionShock",
					Vector3.new(0.44 * s, cfg.HoverHeight * 0.80 * s, 0.44 * s),
					CFrame.new(sx * (w * 0.38), -cfg.HoverHeight * 0.38 * s, sz * wbZ) * CFrame.Angles(0, 0, math.rad(sx * 12)),
					cradleColor,
					Enum.Material.Metal
				)
				local linkLen = math.sqrt((wbZ * 0.86) ^ 2 + ((wheelY - bodyBottomY) * 0.9) ^ 2)
				trim(
					kit,
					"FourLinkArm",
					Vector3.new(0.20 * s, 0.20 * s, linkLen),
					CFrame.lookAt(
						Vector3.new(sx * (w * 0.24), (bodyBottomY + wheelY) * 0.5, sz * wbZ * 0.5),
						Vector3.new(sx * (w * 0.28), wheelY, sz * wbZ)
					),
					cradleColor,
					Enum.Material.Metal
				)
			end
			trim(kit, if sx < 0 then "CageBarL" else "CageBarR", Vector3.new(0.18 * s, 0.18 * s, cabLen + wsLen * 0.5), CFrame.new(sx * (cabW * 0.5 + 0.08 * s), roofTopY + 0.18 * s, cabCenterZ - wsLen * 0.2), cradleColor, Enum.Material.Metal)
			chrome(kit, if sx < 0 then "ExhaustStackL" else "ExhaustStackR", Vector3.new(2.1 * s, 0.38 * s, 0.38 * s), CFrame.new(sx * (w * 0.38), roofTopY + 0.26 * s, cabRearZ + 0.56 * s) * CFrame.Angles(0, 0, math.rad(90)), Enum.PartType.Cylinder)
		end
		for _, sz in ipairs({ -1, 1 }) do
			trim(kit, "AxleBeam", Vector3.new(trackX * 1.90, 0.40 * s, 0.40 * s), CFrame.new(0, wheelY, sz * wbZ))
			trim(kit, "AxleDiffPumpkin", Vector3.new(0.90 * s, 0.90 * s, 0.90 * s), CFrame.new(0, wheelY, sz * wbZ))
		end
	end

	if cfg.HasSemiRig then
		-- Colossal Wedge Semi: sleeper roof aero fairing, twin vertical chrome stacks, dual fuel saddle tanks & fifth-wheel tractor deck
		paintWedge(kit, "SemiAeroRoofFairing", Vector3.new(cabW * 0.96, 1.35 * s, cabLen * 1.05), CFrame.new(0, roofTopY + 0.65 * s, cabCenterZ + 0.12 * s), primaryColor)
		for gIdx = -2, 2 do
			chrome(kit, "SemiGrilleBar_" .. tostring(gIdx), Vector3.new(0.10 * s, grilleH * 0.80, 0.18 * s), CFrame.new(gIdx * (hoodW * 0.10), grilleY, bodyFrontZ - 0.16 * s))
		end
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			-- Twin towering vertical chrome exhaust stacks behind sleeper cab
			chrome(
				kit,
				"SemiExhaustStack" .. sideTag,
				Vector3.new(4.4 * s, 0.46 * s, 0.46 * s),
				CFrame.new(sx * (cabW * 0.52 + 0.22 * s), sillTopY + 1.45 * s, cabRearZ + 0.42 * s) * CFrame.Angles(0, 0, math.rad(90)),
				Enum.PartType.Cylinder
			)
			local mufflerShield = trim(
				kit,
				"SemiStackHeatShield" .. sideTag,
				Vector3.new(2.2 * s, 0.58 * s, 0.58 * s),
				CFrame.new(sx * (cabW * 0.52 + 0.22 * s), sillTopY + 0.45 * s, cabRearZ + 0.42 * s) * CFrame.Angles(0, 0, math.rad(90)),
				nil,
				Enum.Material.DiamondPlate
			)
			Palette.applyDiamondPlate(mufflerShield)

			-- Cylindrical chrome saddle fuel tanks under cab doors
			chrome(
				kit,
				"SemiFuelTank" .. sideTag,
				Vector3.new(3.2 * s, 1.05 * s, 1.05 * s),
				CFrame.new(sx * (w * 0.43), bodyBottomY + 0.42 * s, cabCenterZ + 0.4 * s) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
		end
		-- Rear tractor chassis rails + fifth-wheel hitch plate
		local deckStartZ = cabRearZ + 0.75 * s
		local deckSpan = math.max(2.0 * s, bodyRearZ - deckStartZ)
		local deckPlate = trim(kit, "SemiTractorCatwalk", Vector3.new(w * 0.54, 0.20 * s, deckSpan * 0.90), CFrame.new(0, halfH + 0.08 * s, deckStartZ + deckSpan * 0.5), nil, Enum.Material.DiamondPlate)
		Palette.applyDiamondPlate(deckPlate)
		local fifthWheel = trim(kit, "FifthWheelCoupler", Vector3.new(0.24 * s, 2.2 * s, 2.2 * s), CFrame.new(0, halfH + 0.26 * s, wbZ - wheelDiameter * 0.55) * CFrame.Angles(0, 0, math.rad(90)))
		fifthWheel.Shape = Enum.PartType.Cylinder
	end

	if cfg.HasDumpBed then
		-- Quarry Titan Hauler: massive angled ribbed mining dump bed, hydraulic lift ram & cab stone-guard canopy!
		local dumpStartZ = cabRearZ + 0.35 * s
		local dumpLen = math.max(4.0 * s, bodyRearZ + 0.55 * s - dumpStartZ)
		local dumpZ = dumpStartZ + dumpLen * 0.5
		local dumpFloorY = halfH + 0.34 * s
		local wallH = cabH * 0.96

		-- Angled V-bottom dump bed floor & sloped rear scow
		paint(kit, "DumpBedFloor", Vector3.new(w * 0.94, 0.38 * s, dumpLen), CFrame.new(0, dumpFloorY, dumpZ) * CFrame.Angles(math.rad(-4), 0, 0), primaryColor)
		paint(kit, "DumpBedHeadboard", Vector3.new(w * 0.96, wallH, 0.36 * s), CFrame.new(0, dumpFloorY + wallH * 0.5, dumpStartZ + 0.18 * s), primaryColor)

		-- Iconic forward-projecting steel stone-guard canopy shielding the operator cab roof!
		paint(kit, "DumpStoneGuardCanopy", Vector3.new(w * 0.94, 0.24 * s, cabLen + 1.35 * s), CFrame.new(0, roofTopY + 0.38 * s, cabCenterZ + 0.18 * s) * CFrame.Angles(math.rad(4), 0, 0), primaryColor)

		-- Telescoping chrome hoist cylinder behind cab
		chrome(kit, "DumpHoistCylinder", Vector3.new(wallH * 0.95, 0.56 * s, 0.56 * s), CFrame.new(0, dumpFloorY + wallH * 0.40, dumpStartZ - 0.12 * s) * CFrame.Angles(0, 0, math.rad(90)), Enum.PartType.Cylinder)

		for _, sx in ipairs({ -1, 1 }) do
			paint(kit, "DumpBedSideWall_" .. tostring(sx), Vector3.new(0.38 * s, wallH, dumpLen), CFrame.new(sx * (w * 0.46), dumpFloorY + wallH * 0.5, dumpZ) * CFrame.Angles(math.rad(-4), 0, 0), primaryColor)
			-- 4 heavy structural exterior steel ribs per side
			for rIdx = 1, 4 do
				local rz = dumpStartZ + dumpLen * (rIdx * 0.21)
				trim(kit, string.format("DumpWallRib_%d_%d", sx, rIdx), Vector3.new(0.24 * s, wallH * 0.94, 0.32 * s), CFrame.new(sx * (w * 0.49), dumpFloorY + wallH * 0.5, rz) * CFrame.Angles(math.rad(-4), 0, 0))
			end
		end
		paintWedge(kit, "DumpTailScow", Vector3.new(w * 0.92, wallH * 0.72, 1.15 * s), CFrame.new(0, dumpFloorY + wallH * 0.36, bodyRearZ + 0.22 * s) * CFrame.Angles(0, math.rad(180), 0), primaryColor)
	end

	if cfg.HasBulldozerBlade then
		-- Goliath Tracked Dozer: clean diamond-plate over-track fenders, ROPS cab cage, rear counterweight, 3-shank ripper & rear steel auxiliary tanks
		for _, sx in ipairs({ -1, 1 }) do
			local fenderX = sx * trackX
			local guardTop = trim(
				kit,
				"TrackFenderTop_" .. tostring(sx),
				Vector3.new(wheelWidth + 0.30 * s, 0.20 * s, len * 0.70),
				CFrame.new(fenderX, halfH + 0.08 * s, 0.35 * s),
				nil,
				Enum.Material.DiamondPlate
			)
			Palette.applyDiamondPlate(guardTop)

			local beacon = neon(
				kit,
				"HazardBeacon",
				Vector3.new(0.46 * s, 0.40 * s, 0.40 * s),
				CFrame.new(sx * (cabW * 0.38), roofTopY + 0.30 * s, cabCenterZ + 0.32 * s) * CFrame.Angles(0, 0, math.rad(90)),
				SIGNAL_COLOR,
				Enum.PartType.Cylinder
			)
			Palette.applyAmberSignal(beacon)

			trim(kit, if sx < 0 then "CabCageBarL" else "CabCageBarR", Vector3.new(0.18 * s, glassH + 0.22 * s, 0.18 * s), CFrame.new(sx * (cabW * 0.5 + 0.07 * s), glassY, cabFrontZ + 0.14 * s), secondaryColor, Enum.Material.Metal)
			trim(kit, if sx < 0 then "CabCageRearL" else "CabCageRearR", Vector3.new(0.18 * s, glassH + 0.22 * s, 0.18 * s), CFrame.new(sx * (cabW * 0.5 + 0.07 * s), glassY, cabRearZ - 0.12 * s), secondaryColor, Enum.Material.Metal)
		end
		trim(kit, "CabCageTop", Vector3.new(cabW + 0.30 * s, 0.16 * s, 0.16 * s), CFrame.new(0, roofTopY + 0.10 * s, cabFrontZ + 0.14 * s), secondaryColor, Enum.Material.Metal)
		local grate = trim(kit, "RoofGrate", Vector3.new(cabW * 0.88, 0.08 * s, cabLen * 0.88), CFrame.new(0, roofTopY + 0.04 * s, cabCenterZ), nil, Enum.Material.DiamondPlate)
		Palette.applyDiamondPlate(grate)

		-- Single vertical dark-steel exhaust stack with rain flap beside engine cowl
		trim(kit, "ExhaustStack", Vector3.new(2.4 * s, 0.42 * s, 0.42 * s), CFrame.new(bodyCoreW * 0.36, sillTopY + 1.15 * s, cabFrontZ - wsLen - 0.45 * s) * CFrame.Angles(0, 0, math.rad(90)))
		chrome(kit, "ExhaustStackTip", Vector3.new(0.35 * s, 0.46 * s, 0.46 * s), CFrame.new(bodyCoreW * 0.36, sillTopY + 2.40 * s, cabFrontZ - wsLen - 0.45 * s) * CFrame.Angles(0, 0, math.rad(90)), Enum.PartType.Cylinder)

		-- Rear-mounted dark steel hydraulic/fuel auxiliary tank behind cab + heavy counterweight & 3-shank ripper claw
		local rearAuxTank = trim(kit, "RearAuxiliaryTank", Vector3.new(bodyCoreW * 0.82, bandH * 0.92, math.max(1.1 * s, (bodyRearZ - cabRearZ) * 0.65)), CFrame.new(0, hoodY, cabRearZ + (bodyRearZ - cabRearZ) * 0.45))
		Palette.applyCarbonSteel(rearAuxTank)

		local cWeight = trim(kit, "Counterweight", Vector3.new(bodyCoreW * 0.96, h * 0.50, 0.95 * s), CFrame.new(0, h * 0.04, bodyRearZ + 0.52 * s), nil, Enum.Material.DiamondPlate)
		Palette.applyDiamondPlate(cWeight)
		for ripIdx = -1, 1 do
			trimWedge(kit, "RipperTooth", Vector3.new(0.34 * s, 1.15 * s, 0.50 * s), CFrame.new(ripIdx * (bodyCoreW * 0.28), -h * 0.42, bodyRearZ + 0.96 * s) * CFrame.Angles(math.rad(180), 0, 0), Palette.Styles.Chrome.Color, Enum.Material.Metal)
		end
	end

	if cfg.HasWreckerBoom then
		-- Ironclad Siege Wrecker: armored rear recovery deck, outrigger stabilizer pods, angled hydraulic crane boom, winch cable & wrecking hook!
		local deckStartZ = cabRearZ + 0.45 * s
		local deckLenW = math.max(3.5 * s, bodyRearZ - deckStartZ)
		local deckMidZ = deckStartZ + deckLenW * 0.5
		local deckTop = trim(kit, "WreckerDeckPlate", Vector3.new(w * 0.92, 0.28 * s, deckLenW), CFrame.new(0, halfH + 0.16 * s, deckMidZ), nil, Enum.Material.DiamondPlate)
		Palette.applyDiamondPlate(deckTop)

		for _, sx in ipairs({ -1, 1 }) do
			paint(kit, "WreckerToolLocker_" .. tostring(sx), Vector3.new(0.85 * s, bandH * 0.95, deckLenW * 0.88), CFrame.new(sx * (w * 0.42), hoodY, deckMidZ), primaryColor)
			-- Heavy outrigger stabilizer pods
			trim(kit, "OutriggerLeg_" .. tostring(sx), Vector3.new(0.46 * s, h * 0.65, 0.52 * s), CFrame.new(sx * (w * 0.49), -h * 0.12, deckStartZ + 0.85 * s))
			local beacon = neon(kit, "WreckerBeacon_" .. tostring(sx), Vector3.new(0.36 * s, 0.36 * s, 0.36 * s), CFrame.new(sx * (cabW * 0.36), roofTopY + 0.22 * s, cabCenterZ) * CFrame.Angles(0, 0, math.rad(90)), SIGNAL_COLOR, Enum.PartType.Cylinder)
			Palette.applyAmberSignal(beacon)
		end

		-- Turret pedestal + steel cable winch drum + 3D lattice A-frame jib + hydraulic lift rams + amber hazard beacon bar
		trim(kit, "WreckerHazardBarBase", Vector3.new(cabW * 0.86, 0.12 * s, 0.48 * s), CFrame.new(0, roofTopY + 0.10 * s, cabCenterZ))
		local turretZ = deckStartZ + 1.45 * s
		local boomLen = deckLenW * 1.05
		local boomPitch = math.rad(26)
		trim(kit, "CraneTurretBase", Vector3.new(1.1 * s, 2.2 * s, 2.2 * s), CFrame.new(0, halfH + 0.65 * s, turretZ) * CFrame.Angles(0, 0, math.rad(90)), nil, Enum.Material.Metal)
		kitAdd(kit, "Part", "WreckerWinchDrum", Vector3.new(1.28 * s, 0.72 * s, 0.72 * s), Color3.fromRGB(64, 72, 84), Enum.Material.DiamondPlate, CFrame.new(0, halfH + 0.92 * s, turretZ + 0.55 * s), { Shape = Enum.PartType.Cylinder, Reflectance = 0.16 })
		local boomOrigin = Vector3.new(0, halfH + 0.95 * s, turretZ)
		local boomDir = Vector3.new(0, math.sin(boomPitch), math.cos(boomPitch))
		local mainBoom = paint(
			kit,
			"WreckerCraneBoom",
			Vector3.new(1.05 * s, 0.95 * s, boomLen),
			CFrame.new(boomOrigin + boomDir * (boomLen * 0.48)) * CFrame.Angles(boomPitch, 0, 0),
			accentColor
		)
		local _ = mainBoom
		local jibTip = boomOrigin + boomDir * (boomLen * 1.15)
		for _, sx in ipairs({ -1, 1 }) do
			local legStart = boomOrigin + Vector3.new(sx * 1.02 * s, -0.08 * s, 0.10 * s)
			local legEnd = jibTip + Vector3.new(sx * 0.32 * s, 0, 0)
			kitAdd(
				kit,
				"Part",
				"WreckerAFrameLeg_" .. tostring(sx),
				Vector3.new((legEnd - legStart).Magnitude, 0.20 * s, 0.20 * s),
				Color3.fromRGB(36, 42, 52),
				Enum.Material.Metal,
				CFrame.lookAt(legStart:Lerp(legEnd, 0.5), legEnd) * CFrame.Angles(0, math.rad(90), 0),
				{ Shape = Enum.PartType.Cylinder, Reflectance = 0.16 }
			)
		end
		local innerJib = trim(
			kit,
			"WreckerCraneInnerJib",
			Vector3.new(0.72 * s, 0.66 * s, boomLen * 0.45),
			CFrame.new(boomOrigin + boomDir * (boomLen * 1.02)) * CFrame.Angles(boomPitch, 0, 0)
		)
		Palette.applyCarbonSteel(innerJib)

		-- Dual hydraulic lift rams supporting the crane boom
		for _, sx in ipairs({ -1, 1 }) do
			chrome(
				kit,
				"CraneLiftRam_" .. tostring(sx),
				Vector3.new(3.4 * s, 0.34 * s, 0.34 * s),
				CFrame.new(sx * 0.62 * s, halfH + 1.35 * s, turretZ + 2.1 * s)
					* CFrame.Angles(math.rad(46), 0, 0)
					* CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
		end

		-- Hanging steel cable + armored wrecking hook block at rear tip
		local tipY = halfH + 0.95 * s + math.sin(boomPitch) * (boomLen * 1.15)
		local tipZ = turretZ + math.cos(boomPitch) * (boomLen * 1.15)
		trim(kit, "WreckerWinchCable", Vector3.new(0.10 * s, 2.2 * s, 0.10 * s), CFrame.new(0, tipY - 1.15 * s, tipZ))
		local hookBlock = trim(kit, "WreckerSiegeHookBlock", Vector3.new(0.85 * s, 0.95 * s, 0.85 * s), CFrame.new(0, tipY - 2.35 * s, tipZ), nil, Enum.Material.DiamondPlate)
		Palette.applyDiamondPlate(hookBlock)
	end

	if cfg.HasLeviathanArmor then
		-- Leviathan Twin-Track: faceted stealth armor cheek plates, dorsal spine & twin rear armored turbine exhaust vents!
		local softHud = Palette.darken(accentColor, 0.78)
		paintWedge(kit, "LeviathanDorsalSpine", Vector3.new(cabW * 0.56, 0.42 * s, (bodyRearZ - cabRearZ) * 0.88), CFrame.new(0, sillTopY + 0.22 * s, cabRearZ + (bodyRearZ - cabRearZ) * 0.46) * CFrame.Angles(0, math.rad(180), 0), primaryColor)

		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			-- Sloped stealth hull cheek armor panels bridging hull & track pods
			paintWedge(
				kit,
				"LeviathanStealthCheek" .. sideTag,
				Vector3.new(len * 0.74, bandH * 0.92, (w * 0.46 - bodyCoreW * 0.48)),
				CFrame.new(sx * (bodyCoreW * 0.48 + (w * 0.46 - bodyCoreW * 0.48) * 0.5), hoodY, 0.2 * s)
					* CFrame.Angles(0, math.rad(-sx * 90), 0),
				primaryColor
			)
			-- Twin Rear Armored Turbine Exhaust Vents
			local turbineHousing = trim(
				kit,
				"LeviathanTurbineVent" .. sideTag,
				Vector3.new(1.35 * s, 1.48 * s, 1.48 * s),
				CFrame.new(sx * (bodyCoreW * 0.28), halfH + 0.26 * s, bodyRearZ - 0.15 * s) * CFrame.Angles(0, math.rad(90), 0),
				nil,
				Enum.Material.Metal
			)
			turbineHousing.Shape = Enum.PartType.Cylinder
			Palette.applyCarbonSteel(turbineHousing)

			chrome(
				kit,
				"LeviathanTurbineRing" .. sideTag,
				Vector3.new(0.24 * s, 1.32 * s, 1.32 * s),
				CFrame.new(sx * (bodyCoreW * 0.28), halfH + 0.26 * s, bodyRearZ + 0.48 * s) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			local turbineCore = neon(
				kit,
				"LeviathanTurbineCore" .. sideTag,
				Vector3.new(0.14 * s, 0.86 * s, 0.86 * s),
				CFrame.new(sx * (bodyCoreW * 0.28), halfH + 0.26 * s, bodyRearZ + 0.50 * s) * CFrame.Angles(0, math.rad(90), 0),
				softHud,
				Enum.PartType.Cylinder
			)
			turbineCore:SetAttribute("NeonTrimCandidate", true)
			turbineCore:SetAttribute("AlwaysNeon", true)
		end
	end

	-- Procedural-fallback sculpted details for the 4 Robux Exotic Vehicles (when WODMeshTemplates is absent in headless tests)
	if cfg.HasCyberHoverPods then
		local cyanGlow = Color3.fromRGB(48, 224, 248)
		local hoverCorners = {
			{ Tag = "FL", SX = -1, Z = -wbZ },
			{ Tag = "FR", SX = 1, Z = -wbZ },
			{ Tag = "RL", SX = -1, Z = wbZ },
			{ Tag = "RR", SX = 1, Z = wbZ },
		}
		for _, pod in ipairs(hoverCorners) do
			local shroud = trim(
				kit,
				"HoverVectorShroud_" .. pod.Tag,
				Vector3.new(0.70 * s, 1.88 * s, 1.88 * s),
				CFrame.new(pod.SX * trackX, wheelY + 0.14 * s, pod.Z) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(38, 46, 60),
				Enum.Material.Metal
			)
			shroud.Shape = Enum.PartType.Cylinder
			neon(
				kit,
				"HoverVectorCore_" .. pod.Tag,
				Vector3.new(0.18 * s, 1.48 * s, 1.48 * s),
				CFrame.new(pod.SX * trackX, wheelY - 0.14 * s, pod.Z) * CFrame.Angles(0, 0, math.rad(90)),
				cyanGlow,
				Enum.PartType.Cylinder
			)
		end
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			neon(
				kit,
				"PlasmaNoseEmitter" .. sideTag,
				Vector3.new(0.32 * s, 0.20 * s, 0.20 * s),
				CFrame.new(sx * (w * 0.24), h * 0.10, bodyFrontZ - 0.42 * s) * CFrame.Angles(0, math.rad(90), 0),
				cyanGlow,
				Enum.PartType.Cylinder
			)
		end
	end

	if cfg.HasPhantomStealthKit then
		local violetGlow = Color3.fromRGB(148, 76, 248)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local pod = trim(
				kit,
				"PhantomRocketPod" .. sideTag,
				Vector3.new(1.75 * s, 0.64 * s, 0.64 * s),
				CFrame.new(sx * (w * 0.20), sillTopY + 0.28 * s, bodyRearZ - 0.85 * s) * CFrame.Angles(0, math.rad(90), 0),
				Color3.fromRGB(24, 28, 36),
				Enum.Material.Metal
			)
			pod.Shape = Enum.PartType.Cylinder
			neon(
				kit,
				"PhantomThrusterCore" .. sideTag,
				Vector3.new(0.16 * s, 0.44 * s, 0.44 * s),
				CFrame.new(sx * (w * 0.20), sillTopY + 0.28 * s, bodyRearZ + 0.04 * s) * CFrame.Angles(0, math.rad(90), 0),
				violetGlow,
				Enum.PartType.Cylinder
			)
		end
	end

	if cfg.HasGoldenSiegeKit then
		local plasmaCyan = Color3.fromRGB(56, 226, 250)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			neon(
				kit,
				"GoldenVPlowPlasmaEdge" .. sideTag,
				Vector3.new(w * 0.46, 0.14 * s, 0.16 * s),
				CFrame.new(sx * (w * 0.24), -h * 0.36, bodyFrontZ - 0.92 * s) * CFrame.Angles(0, math.rad(-sx * 18), 0),
				plasmaCyan
			)
		end
	end

	if cfg.HasAlienMechKit then
		local xenoEmerald = Color3.fromRGB(46, 236, 156)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			neon(
				kit,
				"XenoReactorConduit" .. sideTag,
				Vector3.new(0.08 * s, 0.14 * s, len * 0.46),
				CFrame.new(sx * (w * 0.49), halfH + 0.22 * s, 0.10 * s),
				xenoEmerald
			)
		end
		trim(
			kit,
			"XenoSensorMastPylon",
			Vector3.new(0.22 * s, 1.15 * s, 0.26 * s),
			CFrame.new(w * 0.26, roofTopY + 0.55 * s, bodyRearZ - 1.40 * s),
			Color3.fromRGB(34, 44, 52),
			Enum.Material.Metal
		)
	end

	-- Procedural-fallback sculpted details for Wave 18 Special Combat Vehicles
	if cfg.HasValkyrieBuggyKit then
		local tacDark = Color3.fromRGB(28, 34, 42)
		local reconCyan = Color3.fromRGB(64, 224, 255)
		trim(kit, "ValkyrieWinchBar", Vector3.new(w * 0.74, 0.34 * s, 0.52 * s), CFrame.new(0, -h * 0.10, bodyFrontZ - 0.42 * s), tacDark, Enum.Material.Metal)
		trim(kit, "ValkyrieTurretPod", Vector3.new(1.06 * s, 0.42 * s, 1.22 * s), CFrame.new(0, roofTopY + 0.26 * s, cabRearZ - 0.10 * s), Color3.fromRGB(46, 56, 68), Enum.Material.Metal)
		neon(kit, "ValkyrieTurretOptic", Vector3.new(0.44 * s, 0.12 * s, 0.08 * s), CFrame.new(0, roofTopY + 0.30 * s, cabRearZ - 0.72 * s), reconCyan)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local barrel = trim(
				kit,
				"ValkyrieRapidBarrel" .. sideTag,
				Vector3.new(1.42 * s, 0.13 * s, 0.13 * s),
				CFrame.new(sx * 0.24 * s, roofTopY + 0.26 * s, cabRearZ - 1.26 * s) * CFrame.Angles(0, math.rad(90), 0),
				tacDark,
				Enum.Material.Metal
			)
			barrel.Shape = Enum.PartType.Cylinder
		end
	end

	if cfg.HasInterceptorAPCKit then
		local eraSlate = Color3.fromRGB(44, 56, 70)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			trim(
				kit,
				"VanguardERASkirt" .. sideTag,
				Vector3.new(0.22 * s, 0.72 * s, len * 0.68),
				CFrame.new(sx * (w * 0.49), 0, 0.20 * s) * CFrame.Angles(0, 0, math.rad(-sx * 8)),
				eraSlate,
				Enum.Material.DiamondPlate
			)
		end
		trim(kit, "VanguardFlakTurretHull", Vector3.new(1.52 * s, 0.54 * s, 1.66 * s), CFrame.new(0, roofTopY + 0.32 * s, cabRearZ + 1.20 * s), eraSlate, Enum.Material.Metal)
	end

	if cfg.HasCryoHalftrackKit then
		local cryoCyan = Color3.fromRGB(115, 238, 255)
		local bogieSteel = Color3.fromRGB(44, 52, 64)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			neon(
				kit,
				"CryoBedReservoir" .. sideTag,
				Vector3.new(2.20 * s, 0.64 * s, 0.64 * s),
				CFrame.new(sx * (w * 0.22), bedFloorY + 0.44 * s, wbZ * 0.60) * CFrame.Angles(0, math.rad(90), 0),
				cryoCyan,
				Enum.PartType.Cylinder
			)
			trim(kit, "HalftrackBogieTrack" .. sideTag, Vector3.new(wheelWidth * 0.98, wheelDiameter * 0.92, wheelDiameter * 1.90), CFrame.new(sx * trackX, wheelY, wbZ * 0.82), bogieSteel, Enum.Material.DiamondPlate)
		end
	end

	if cfg.HasRailgunTankKit then
		local tankArmor = Color3.fromRGB(42, 52, 66)
		local railCyan = Color3.fromRGB(72, 212, 255)
		trim(kit, "AegisRailTurretMain", Vector3.new(2.25 * s, 0.72 * s, 2.55 * s), CFrame.new(0, roofTopY + 0.34 * s, 0.35 * s), tankArmor, Enum.Material.Metal)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			trim(kit, "AegisRailBarrel" .. sideTag, Vector3.new(0.24 * s, 0.26 * s, 2.95 * s), CFrame.new(sx * 0.42 * s, roofTopY + 0.36 * s, -2.15 * s), Color3.fromRGB(24, 30, 40), Enum.Material.Metal)
			neon(kit, "AegisRailCoil" .. sideTag, Vector3.new(0.08 * s, 0.10 * s, 2.45 * s), CFrame.new(sx * 0.42 * s, roofTopY + 0.50 * s, -2.05 * s), railCyan)
		end
	end

	if cfg.HasNebulaHypercarKit then
		local nebulaCyan = Color3.fromRGB(48, 238, 255)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			neon(kit, "NebulaSidePlasmaSkirt" .. sideTag, Vector3.new(0.08 * s, 0.07 * s, len * 0.62), CFrame.new(sx * (w * 0.48), bodyBottomY + 0.08 * s, 0), nebulaCyan)
		end
		neon(kit, "NebulaAeroTrailingEdge", Vector3.new(w * 0.84, 0.05 * s, 0.10 * s), CFrame.new(0, roofTopY + 0.32 * s, bodyRearZ - 0.35 * s), nebulaCyan)
	end

	if cfg.HasOverlordCrawlerKit then
		local royalGold = Color3.fromRGB(255, 198, 56)
		local ionViolet = Color3.fromRGB(178, 92, 255)
		local fortressObsidian = Color3.fromRGB(26, 22, 38)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			neon(kit, "OverlordDeflectorTrim" .. sideTag, Vector3.new(0.10 * s, 0.16 * s, len * 0.72), CFrame.new(sx * (w * 0.50), halfH + 0.18 * s, 0), royalGold)
		end
		trim(kit, "OverlordOrbitalTurret", Vector3.new(2.35 * s, 0.82 * s, 2.75 * s), CFrame.new(0, roofTopY + 0.42 * s, 0.65 * s), fortressObsidian, Enum.Material.Metal)
		neon(kit, "OverlordOrbitalCore", Vector3.new(0.42 * s, 0.42 * s, 2.85 * s), CFrame.new(0, roofTopY + 0.54 * s, -1.95 * s), ionViolet)
	end

	-- 12. WHEELS (4-WHEEL OR 6-WHEEL TANDEM / HOVER COLLIDERS) + SEALED WHEEL WELLS, OR CLEAN GUNMETAL TRACKS
	if cfg.HasTracks then
		buildTrackedAssemblies(kit, trackX, wheelY, wbZ, wheelR, wheelWidth, accentColor, cfg.HasLeviathanArmor == true)
	elseif cfg.HasCyberHoverPods then
		local hoverSpecs = {
			{ Name = "WheelFL", Suffix = "FL", X = -trackX, Z = -wbZ, IsFront = true },
			{ Name = "WheelFR", Suffix = "FR", X = trackX, Z = -wbZ, IsFront = true },
			{ Name = "WheelRL", Suffix = "RL", X = -trackX, Z = wbZ, IsFront = false },
			{ Name = "WheelRR", Suffix = "RR", X = trackX, Z = wbZ, IsFront = false },
		}
		for _, hs in ipairs(hoverSpecs) do
			local tire = kitAdd(
				kit,
				"Part",
				hs.Name,
				Vector3.new(wheelWidth * 0.80, wheelDiameter, wheelDiameter),
				TIRE_RUBBER_COLOR,
				MAT_RUBBER,
				CFrame.new(hs.X, wheelY, hs.Z),
				{ Shape = Enum.PartType.Cylinder, Transparency = 1, CastShadow = false }
			)
			tire:SetAttribute("IsFrontWheel", hs.IsFront)
			tire:SetAttribute("BaseX", hs.X)
			tire:SetAttribute("BaseY", wheelY)
			tire:SetAttribute("BaseZ", hs.Z)
			local wWeld = tire:FindFirstChild(hs.Name .. "_Weld") :: Weld?
			if wWeld then
				wWeld.Name = "WheelWeld"
			end
			buildWheelCollider(kit, hs.Suffix, hs.X, wheelY, hs.Z, wheelDiameter, wheelWidth)
		end
	else
		local wheelSpecs = {
			{ Name = "WheelFL", Suffix = "FL", X = -trackX, Z = -wbZ, IsFront = true, Side = -1, HasCol = true },
			{ Name = "WheelFR", Suffix = "FR", X = trackX, Z = -wbZ, IsFront = true, Side = 1, HasCol = true },
			{ Name = "WheelRL", Suffix = "RL", X = -trackX, Z = wbZ, IsFront = false, Side = -1, HasCol = true },
			{ Name = "WheelRR", Suffix = "RR", X = trackX, Z = wbZ, IsFront = false, Side = 1, HasCol = true },
		}
		if cfg.HasSixWheels then
			local midZ = wbZ - wheelDiameter * 1.12
			table.insert(wheelSpecs, { Name = "WheelML", Suffix = "ML", X = -trackX, Z = midZ, IsFront = false, Side = -1, HasCol = false })
			table.insert(wheelSpecs, { Name = "WheelMR", Suffix = "MR", X = trackX, Z = midZ, IsFront = false, Side = 1, HasCol = false })
		end
		for _, ws in ipairs(wheelSpecs) do
			local wWidth = if cfg.HasMuscleCowl and not ws.IsFront then wheelWidth * 1.18 else wheelWidth
			buildWheelWellLiner(kit, ws.Suffix, ws.Side, ws.X, wheelY, ws.Z, wheelR, wWidth, archTopY, archLen, bodyCoreW, bodyBottomY)
			buildWheel(kit, ws.Name, ws.Suffix, ws.X, wheelY, ws.Z, ws.IsFront, ws.Side, wheelDiameter, wWidth, ws.HasCol, cfg.HasDeepTreadLugs)
		end
	end
	end

	-- 13. VFX Emitters
	attachVehicleVFX(chassis, cfg, scale)

	-- 14. Geometry & Clearance Attributes (read by Weather, Camera, Suspension & Visual Upgrades)
	model:SetAttribute("VehicleType", cfg.Id)
	model:SetAttribute("DisplayName", cfg.DisplayName)
	model:SetAttribute("RideClearance", rideClearance)
	model:SetAttribute("TireBottomY", tireBottomY)
	model:SetAttribute("RoofTopY", roofTopY)
	model:SetAttribute("HoodTopY", sillTopY)
	model:SetAttribute("SeatTopY", seatTopY)
	model:SetAttribute("BodyBottomY", bodyBottomY)
	model:SetAttribute("CabinFrontZ", cabFrontZ)
	model:SetAttribute("CabinRearZ", cabRearZ)
	model:SetAttribute("RearGlassEndZ", rearGlassEndZ)
	model:SetAttribute("BedFloorY", bedFloorY)
	model:SetAttribute("BedFrontZ", bedFrontZ)
	model:SetAttribute("BulkScale", scale)
	model:SetAttribute("BodyPartCount", kit.PartCount)
	if opts.SpikedDozerBlade == true then
		model:SetAttribute("SpikedDozerBlade", true)
	end
	if type(opts.PassiveGadget) == "string" and opts.PassiveGadget ~= "" then
		model:SetAttribute("PassiveGadget", opts.PassiveGadget)
	end

	-- 15. 3D Visual Upgrades (pass normalized 0-based visual tiers directly with IsZeroBased = true)
	VehicleCatalog.AttachVisualUpgrades(model, {
		Engine = engineTier,
		Armor = armorTier,
		Nitro = nitroTier,
		Plow = plowTier,
		Magnet = magnetTier,
		SpikedDozerBlade = opts.SpikedDozerBlade,
		PassiveGadget = opts.PassiveGadget,
		IsZeroBased = true,
		AccentColor = accentColor,
	})

	-- 16. Apply Customization (PaintIndex 1..16, Finish 1..4, RimIndex 1..6, UnderglowIndex 0..5)
	VehicleCatalog.ApplyCustomization(model, {
		PaintIndex = paintIndex,
		PrimaryColor = primaryColor,
		Finish = finish,
		RimIndex = rimIndex,
		UnderglowIndex = underglowIndex,
	})

	-- 17. Vehicle Gameplay Attributes
	model:SetAttribute("MaxHealth", effectiveMaxHealth)
	model:SetAttribute("Health", effectiveMaxHealth)
	model:SetAttribute("Mass", math.round(targetMass))
	model:SetAttribute("MaxSpeed", effectiveMaxSpeed)
	model:SetAttribute("TopSpeed", effectiveMaxSpeed)
	model:SetAttribute("IsRobuxExotic", cfg.IsRobuxExotic == true)
	model:SetAttribute("BuiltInAutoTurret", cfg.HasBuiltInAutoTurretPerk == true)
	model:SetAttribute("ReverseSpeed", cfg.ReverseSpeed)
	model:SetAttribute("Acceleration", effectiveAccel)
	model:SetAttribute("BrakeDecel", cfg.BrakeDecel)
	model:SetAttribute("TurnSpeed", cfg.TurnSpeed)
	model:SetAttribute("DriftFactor", cfg.DriftFactor)
	model:SetAttribute("RamMultiplier", effectiveRamMult)
	model:SetAttribute("NitroCapacity", effectiveNitroCap)
	model:SetAttribute("HoverHeight", cfg.HoverHeight * scale)
	model:SetAttribute("CoinReward", cfg.CoinReward)
	model:SetAttribute("UnlockCost", cfg.UnlockCost)
	model:SetAttribute("EngineLevel", rawEngSteps + 1)
	model:SetAttribute("ArmorLevel", rawArmSteps + 1)
	model:SetAttribute("NitroLevel", rawNitSteps + 1)
	model:SetAttribute("PlowLevel", rawPlwSteps + 1)
	model:SetAttribute("MagnetLevel", math.max(1, (tonumber(opts.MagnetLevel) or 1)))
	model:SetAttribute("BaseSmashTier", VehicleCatalog.GetBaseSmashTier(cfg.Id))
	model:SetAttribute("IsTraffic", opts.IsTraffic == true)
	model:SetAttribute("OwnerUserId", opts.OwnerUserId or 0)
	if type(opts.OwnerName) == "string" and opts.OwnerName ~= "" then
		model:SetAttribute("OwnerName", opts.OwnerName)
		model:SetAttribute("Owner", opts.OwnerName)
	end
	model:SetAttribute("HeadlightsOn", true)
	model:SetAttribute("IsWrecked", false)

	if opts.IsShowcaseDisplay then
		model:SetAttribute("IsShowcaseDisplay", true)
		model:SetAttribute("ShowcaseSanitized", true)
		CollectionService:AddTag(model, "ShowcaseDisplayCar")
		for _, desc in ipairs(model:GetDescendants()) do
			if desc:IsA("VehicleSeat") or desc:IsA("Seat") then
				(desc :: any).Disabled = true
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanTouch = false
				desc.CanQuery = false
			elseif desc:IsA("BasePart") then
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanTouch = false
				desc.CanQuery = false
				desc.CastShadow = false
			elseif desc:IsA("ParticleEmitter") or desc:IsA("Trail") then
				desc.Enabled = false
			elseif desc:IsA("ProximityPrompt") or desc:IsA("Sound") or desc:IsA("JointInstance") or desc:IsA("WeldConstraint") then
				desc:Destroy()
			end
		end
	elseif (opts :: any).IsShowroom == true then
		model:SetAttribute("IsShowroom", true)
		CollectionService:AddTag(model, "ShowroomVehicle")
	else
		CollectionService:AddTag(model, "Vehicle")
		if opts.IsTraffic then
			CollectionService:AddTag(model, "TrafficVehicle")
		end
	end

	return model
end

--------------------------------------------------------------------------------
-- Fast Contoured ~24-28 Part Anchored Street & Emergency Vehicle Builder
--   Supported kinds (plus aliases):
--     "Ambulance", "DeliveryTruck" ("Van", "DeliveryVan"), "FoodTruck",
--     "Taxi" ("Cab"), "Sedan", "SUV", "CityBus" ("Bus"),
--     "PoliceCruiser" ("Police"), "FireEngine" ("FireTruck"), "Mixer"
--   Contract:
--     * cframe represents the ground plane (Y = 0) under vehicle center (-Z = front, +Z = rear).
--     * All 4 3D cylindrical rubber tires touch exact local Y = 0.000 relative to cframe.
--     * model.PrimaryPart is "Body" (Anchored = true, CanCollide = true), with all child parts
--       welded to Body and WheelGroundOffset / BaseBottomOffset stamped accurately.
--------------------------------------------------------------------------------
local STREET_PROP_KIND_ALIASES: { [string]: string } = {
	ambulance = "Ambulance",
	medic = "Ambulance",
	metromedic = "Ambulance",
	rescuevan = "Ambulance",

	deliverytruck = "DeliveryTruck",
	deliveryvan = "DeliveryTruck",
	van = "DeliveryTruck",
	cargotruck = "DeliveryTruck",
	boxtruck = "DeliveryTruck",

	foodtruck = "FoodTruck",
	foodvan = "FoodTruck",

	taxi = "Taxi",
	cab = "Taxi",
	ironhavencab = "Taxi",

	sedan = "Sedan",
	car = "Sedan",
	compact = "Sedan",

	suv = "SUV",
	crossover = "SUV",

	citybus = "CityBus",
	bus = "CityBus",
	transitbus = "CityBus",

	policecruiser = "PoliceCruiser",
	police = "PoliceCruiser",
	patrol = "PoliceCruiser",
	cruiser = "PoliceCruiser",

	fireengine = "FireEngine",
	firetruck = "FireEngine",
	pumper = "FireEngine",

	mixer = "Mixer",
	cementmixer = "Mixer",
}

local function resolveStreetPropKind(rawKind: string?): string
	if type(rawKind) ~= "string" or rawKind == "" then
		return "Sedan"
	end
	local key = string.lower((string.gsub(rawKind, "[^%w]", "")))
	return STREET_PROP_KIND_ALIASES[key] or "Sedan"
end

type StreetPropMeshSpec = {
	TemplateName: string,
	TargetSize: Vector3,
	WheelRadius: number,
	GroundLift: number,
	UseAlloyWheels: boolean,
	UseOffroadWheels: boolean?,
	NeutralTexture: boolean,
	DefaultColor: Color3?,
	MappedArchetype: string,
}

local STREET_PROP_MESH_SPECS: { [string]: StreetPropMeshSpec } = {
	Sedan = {
		TemplateName = "CarBody_Sedan",
		TargetSize = Vector3.new(6.20, 4.35, 11.80),
		WheelRadius = 1.10,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
		MappedArchetype = "Sedan",
	},
	Taxi = {
		TemplateName = "CarBody_YellowTaxi",
		TargetSize = Vector3.new(5.95, 4.75, 12.15),
		WheelRadius = 1.10,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
		MappedArchetype = "Sedan",
	},
	PoliceCruiser = {
		TemplateName = "CarBody_PoliceCruiser",
		TargetSize = Vector3.new(6.35, 4.95, 11.95),
		WheelRadius = 1.12,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
		MappedArchetype = "Sedan",
	},
	SUV = {
		TemplateName = "CarBody_SUV",
		TargetSize = Vector3.new(6.45, 5.95, 11.80),
		WheelRadius = 1.24,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
		MappedArchetype = "SUV",
	},
	Ambulance = {
		TemplateName = "CarBody_Ambulance",
		TargetSize = Vector3.new(6.65, 7.65, 13.90),
		WheelRadius = 1.24,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
		MappedArchetype = "Van",
	},
	DeliveryTruck = {
		TemplateName = "CarBody_Van",
		TargetSize = Vector3.new(6.45, 6.40, 12.80),
		WheelRadius = 1.24,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = true,
		DefaultColor = Color3.fromRGB(224, 230, 240),
		MappedArchetype = "Van",
	},
	FoodTruck = {
		TemplateName = "CarBody_Van",
		TargetSize = Vector3.new(6.55, 6.50, 13.10),
		WheelRadius = 1.24,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = true,
		DefaultColor = Color3.fromRGB(214, 112, 48),
		MappedArchetype = "Van",
	},
	CityBus = {
		TemplateName = "CarBody_CityBus",
		TargetSize = Vector3.new(7.60, 9.10, 18.80),
		WheelRadius = 1.42,
		GroundLift = 0.0,
		UseAlloyWheels = true,
		NeutralTexture = false,
		MappedArchetype = "SemiTruck",
	},
	FireEngine = {
		TemplateName = "CarBody_HeavyTruck",
		TargetSize = Vector3.new(7.65, 8.35, 16.40),
		WheelRadius = 1.44,
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
		DefaultColor = Color3.fromRGB(204, 36, 40),
		MappedArchetype = "SemiTruck",
	},
	Mixer = {
		TemplateName = "CarBody_HeavyTruck",
		TargetSize = Vector3.new(7.55, 8.20, 15.80),
		WheelRadius = 1.44,
		GroundLift = 0.0,
		UseAlloyWheels = false,
		UseOffroadWheels = true,
		NeutralTexture = true,
		DefaultColor = Color3.fromRGB(224, 136, 36),
		MappedArchetype = "DumpTruck",
	},
}

function VehicleCatalog.BuildStreetPropVehicle(
	kind: string,
	cframe: CFrame?,
	customColor: Color3?
): Model
	local canonical = resolveStreetPropKind(kind)
	local baseCF = cframe or CFrame.identity

	local meshTemplates = getWODMeshTemplates()
	local propSpec: StreetPropMeshSpec? = STREET_PROP_MESH_SPECS[canonical]
	local propBodyTemplate: BasePart? = if propSpec then findWODMeshTemplate(meshTemplates, propSpec.TemplateName) else nil

	if propSpec and propBodyTemplate then
		local model = Instance.new("Model")
		model.Name = "StreetProp_" .. canonical

		local meshSize = propSpec.TargetSize
		local meshW = meshSize.X
		local meshH = meshSize.Y
		local meshL = meshSize.Z
		local wheelR = propSpec.WheelRadius
		local groundLift = propSpec.GroundLift
		local meshCenterY = groundLift + meshH * 0.5
		local roofTopY = groundLift + meshH

		-- Invisible collision hitbox `Body` (`PrimaryPart`) sitting cleanly above road plane Y = 0
		local hitboxH = math.max(2.10, meshH * 0.68)
		local bodyCenterY = wheelR * 0.65 + hitboxH * 0.5
		local body = Instance.new("Part")
		body.Name = "Body"
		body.Size = Vector3.new(meshW * 0.92, hitboxH, meshL * 0.95)
		body.Transparency = 1
		body.Material = Enum.Material.SmoothPlastic
		body.TopSurface = Enum.SurfaceType.Smooth
		body.BottomSurface = Enum.SurfaceType.Smooth
		body.Anchored = true
		body.CanCollide = true
		body.Massless = false
		body.CastShadow = false
		body.CFrame = baseCF * CFrame.new(0, bodyCenterY, 0)
		body.Parent = model

		local function addPropDetailPart(partName: string, size: Vector3, relCF: CFrame, className: string?): BasePart
			local inst = Instance.new(className or "Part") :: BasePart
			inst.Name = partName
			inst.Size = size
			inst.TopSurface = Enum.SurfaceType.Smooth
			inst.BottomSurface = Enum.SurfaceType.Smooth
			inst.Anchored = false
			inst.CanCollide = false
			inst.Massless = true
			inst.CastShadow = false
			inst.CFrame = baseCF * relCF
			inst.Parent = model
			return inst
		end

		-- True 3D MeshPart shell resting with tires flush at Y = 0.000 relative to baseCF (preserving WODTintableAppearance!)
		local propMesh = propBodyTemplate:Clone()
		propMesh.Name = "WODSculptedBodyMesh"
		propMesh.Size = meshSize
		propMesh.Anchored = false
		propMesh.CanCollide = false
		propMesh.Massless = true
		propMesh.CastShadow = true
		local shouldTintPropMesh = propSpec.NeutralTexture or (customColor ~= nil)
		local targetPropColor = if shouldTintPropMesh
			then (customColor or propSpec.DefaultColor or Color3.fromRGB(224, 230, 240))
			else propBodyTemplate.Color
		propMesh.Material = if shouldTintPropMesh then Enum.Material.Metal else Enum.Material.SmoothPlastic
		propMesh.Reflectance = if shouldTintPropMesh then 0.16 else 0.10
		applyTintableMeshAppearance(propMesh, targetPropColor, shouldTintPropMesh, SURFACE_APPEARANCE_TINT_LERP)
		propMesh.CFrame = baseCF * CFrame.new(0, meshCenterY, 0)
		propMesh.Parent = model

		-- Mount 4x grounded 3D wheels (`Wheel_SportAlloy` for DeliveryTruck/FoodTruck, `Wheel_OffroadTreadTire` for FireEngine/Mixer)
		-- centered at Y = wheelR so tire bottoms touch exact Y = 0.000!
		local uses3DPropWheels = (propSpec.UseAlloyWheels == true) or (propSpec.UseOffroadWheels == true)
		local wheelDia = wheelR * 2
		local zPositions = if propSpec.UseOffroadWheels
			then {
				{ Tag = "F", Z = -meshL * 0.315 },
				{ Tag = "R", Z = meshL * 0.310 },
			}
			else {
				{ Tag = "F", Z = -meshL * 0.325 },
				{ Tag = "R", Z = meshL * 0.315 },
			}

		if uses3DPropWheels then
			local offroadTpl = if propSpec.UseOffroadWheels then findWODMeshTemplate(meshTemplates, "Wheel_OffroadTreadTire") else nil
			local alloyTpl = if propSpec.UseAlloyWheels then findWODMeshTemplate(meshTemplates, "Wheel_SportAlloy") else nil
			local tireThick = if propSpec.UseOffroadWheels then 1.28 else 1.08
			local xOff = meshW * 0.5 + (if propSpec.UseOffroadWheels then 0.06 else 0.02) - tireThick * 0.5

			for _, axle in ipairs(zPositions) do
				for _, sx in ipairs({ -1, 1 }) do
					local sideTag = if sx < 0 then "L" else "R"
					local wheelName = "Wheel" .. axle.Tag .. sideTag
					if offroadTpl then
						local offWheel = offroadTpl:Clone()
						offWheel.Name = wheelName
						offWheel.Size = Vector3.new(wheelDia, wheelDia, tireThick)
						offWheel.Anchored = false
						offWheel.CanCollide = false
						offWheel.Massless = true
						offWheel.CastShadow = false
						offWheel.Material = Enum.Material.SmoothPlastic
						offWheel.Reflectance = 0.04
						applyTintableMeshAppearance(offWheel, offroadTpl.Color, false)
						offWheel.CFrame = baseCF * CFrame.new(sx * xOff, wheelR, axle.Z) * CFrame.Angles(0, math.rad(90 * sx), 0)
						offWheel.Parent = model
					elseif alloyTpl then
						local tireTread = addPropDetailPart(
							wheelName,
							Vector3.new(tireThick * 0.94, wheelDia, wheelDia),
							CFrame.new(sx * xOff, wheelR, axle.Z)
						)
						if tireTread:IsA("Part") then
							tireTread.Shape = Enum.PartType.Cylinder
						end
						applyLiftedTire(tireTread, 0)

						local rimDia = wheelDia * 0.75
						local alloyWheel = alloyTpl:Clone()
						alloyWheel.Name = "AlloyRim_" .. axle.Tag .. sideTag
						alloyWheel.Size = Vector3.new(rimDia, rimDia, tireThick * 1.02)
						alloyWheel.Anchored = false
						alloyWheel.CanCollide = false
						alloyWheel.Massless = true
						alloyWheel.CastShadow = false
						alloyWheel.Material = Enum.Material.Metal
						alloyWheel.Reflectance = if canonical == "PoliceCruiser" then 0.15 else 0.20
						local rimTint = if canonical == "PoliceCruiser"
							then Color3.fromRGB(64, 70, 84)
							elseif canonical == "Taxi" then Color3.fromRGB(196, 204, 218)
							else Color3.fromRGB(208, 216, 228)
						applyMeshSurfaceTint(alloyWheel, rimTint, SURFACE_APPEARANCE_TINT_LERP)
						alloyWheel.CFrame = baseCF * CFrame.new(sx * (xOff + 0.02), wheelR, axle.Z) * CFrame.Angles(0, math.rad(90 * sx), 0)
						alloyWheel.Parent = model

						-- Ventilated brake disc & painted caliper tucked cleanly inside 3D alloy rim cavity!
						local brakeDisc = addPropDetailPart(
							"BrakeDisc_" .. axle.Tag .. sideTag,
							Vector3.new(0.05, rimDia * 0.70, rimDia * 0.70),
							CFrame.new(sx * (xOff + tireThick * 0.34), wheelR, axle.Z)
						)
						if brakeDisc:IsA("Part") then
							brakeDisc.Shape = Enum.PartType.Cylinder
						end
						brakeDisc.Material = Enum.Material.Metal
						brakeDisc.Color = Color3.fromRGB(170, 178, 190)
						brakeDisc.Reflectance = 0.24

						local brakeCal = addPropDetailPart(
							"BrakeCaliper_" .. axle.Tag .. sideTag,
							Vector3.new(0.08, wheelDia * 0.16, wheelDia * 0.11),
							CFrame.new(
								sx * (xOff + tireThick * 0.36),
								wheelR + rimDia * 0.17,
								axle.Z + (if axle.Tag == "F" then rimDia * 0.19 else -rimDia * 0.19)
							)
						)
						brakeCal.Material = Enum.Material.Metal
						brakeCal.Color = if canonical == "Ambulance" or canonical == "PoliceCruiser"
							then Color3.fromRGB(214, 38, 44)
							elseif canonical == "Taxi" then Color3.fromRGB(232, 174, 36)
							else Color3.fromRGB(196, 42, 48)
						brakeCal.Reflectance = 0.20
					else
						local cyl = addPropDetailPart(wheelName, Vector3.new(tireThick, wheelDia, wheelDia), CFrame.new(sx * xOff, wheelR, axle.Z))
						if cyl:IsA("Part") then
							cyl.Shape = Enum.PartType.Cylinder
						end
						applyLiftedTire(cyl, 0)
					end
				end
			end

			-- Dark smoked glass cab windshield visor & side window band on white-textured CarBody_Van & CarBody_HeavyTruck
			if propSpec.NeutralTexture then
				local isHeavyCab = (propSpec.TemplateName == "CarBody_HeavyTruck")
				local wsZ = if isHeavyCab then -meshL * 0.345 else -meshL * 0.295
				local wsY = groundLift + meshH * (if isHeavyCab then 0.68 else 0.67)
				local sideGlassZ = if isHeavyCab then -meshL * 0.245 else -meshL * 0.20
				local visor = addPropDetailPart(
					"Windshield",
					Vector3.new(meshW * 0.78, meshH * (if isHeavyCab then 0.21 else 0.25), meshL * (if isHeavyCab then 0.12 else 0.16)),
					CFrame.new(0, wsY, wsZ),
					"WedgePart"
				)
				Palette.applyCarGlass(visor)
				visor.Transparency = 0.12
				visor:SetAttribute("IsWindowBay", false)

				local cabSideBand = addPropDetailPart(
					"SideGlassBand",
					Vector3.new(meshW * 0.88, meshH * (if isHeavyCab then 0.19 else 0.22), meshL * 0.15),
					CFrame.new(0, wsY + 0.06, sideGlassZ)
				)
				Palette.applyCarGlass(cabSideBand)
				cabSideBand.Transparency = 0.12
				cabSideBand:SetAttribute("IsWindowBay", false)
			end
		else
			-- Grounded invisible wheel-contact cylinders so Gate 7 +-0.05 clearance checks succeed in both mesh & procedural modes
			local refThick = 0.86
			local refX = meshW * 0.5 - 0.45
			for _, axle in ipairs(zPositions) do
				for _, sx in ipairs({ -1, 1 }) do
					local sideTag = if sx < 0 then "L" else "R"
					local refWheel = addPropDetailPart("Wheel" .. axle.Tag .. sideTag, Vector3.new(refThick, wheelDia, wheelDia), CFrame.new(sx * refX, wheelR, axle.Z))
					if refWheel:IsA("Part") then
						refWheel.Shape = Enum.PartType.Cylinder
					end
					refWheel.Transparency = 1
				end
			end
		end

		-- Subtle inward-tilted tumblehome cab side glass trim & cylindrical roof-rail fillets across all street vehicles
		local propCabW = meshW * 0.76
		local propCabY = groundLift + meshH * 0.72
		local propCabZ = if canonical == "CityBus" then 0.0 else -meshL * 0.16
		local propCabSpan = if canonical == "CityBus" then (meshL * 0.64) else (meshL * 0.22)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local sideTrim = addPropDetailPart(
				"CabinSideGlassTrim" .. sideTag,
				Vector3.new(0.06, math.clamp(meshH * 0.16, 0.65, 1.35), propCabSpan),
				CFrame.new(sx * (propCabW * 0.50), propCabY, propCabZ) * CFrame.Angles(0, 0, math.rad(14 * sx))
			)
			Palette.applyCarGlass(sideTrim)
			sideTrim.Transparency = 0.26
			sideTrim:SetAttribute("IsWindowBay", false)

			local railFillet = addPropDetailPart(
				"CabinRoofRailFillet" .. sideTag,
				Vector3.new(propCabSpan, 0.14, 0.14),
				CFrame.new(sx * (propCabW * 0.46), roofTopY - 0.10, propCabZ) * CFrame.Angles(0, math.rad(90), 0)
			)
			if railFillet:IsA("Part") then
				railFillet.Shape = Enum.PartType.Cylinder
			end
			applyGunmetalTrim(railFillet)
		end

		-- Sculpted underbody skid-plate & 3D aerodynamic side wing mirrors across all street prop vehicles
		local underSkid = addPropDetailPart("UnderbodySkidPan", Vector3.new(meshW * 0.62, 0.14, meshL * 0.64), CFrame.new(0, math.max(0.45, wheelR * 0.56), 0))
		underSkid.Material = Enum.Material.DiamondPlate
		underSkid.Color = Color3.fromRGB(34, 39, 48)
		underSkid.Reflectance = 0.08

		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			if canonical == "CityBus" then
				local arm = addPropDetailPart("BusMirrorArm" .. sideTag, Vector3.new(0.46, 0.08, 0.10), CFrame.new(sx * (meshW * 0.50 + 0.16), groundLift + meshH * 0.56, -meshL * 0.47) * CFrame.Angles(0, math.rad(-sx * 12), 0))
				applyGunmetalTrim(arm)
				local head = addPropDetailPart("SideMirror" .. sideTag, Vector3.new(0.24, 0.72, 0.34), CFrame.new(sx * (meshW * 0.50 + 0.36), groundLift + meshH * 0.52, -meshL * 0.48) * CFrame.Angles(0, math.rad(-sx * 14), 0))
				applyGunmetalTrim(head)
				local mGlass = addPropDetailPart("SideMirrorGlass" .. sideTag, Vector3.new(0.05, 0.60, 0.24), CFrame.new(sx * (meshW * 0.50 + 0.36), groundLift + meshH * 0.52, -meshL * 0.48 + 0.16) * CFrame.Angles(0, math.rad(-sx * 14), 0))
				Palette.applyChrome(mGlass)
				mGlass.Reflectance = 0.44
			else
				local mirZ = if canonical == "FireEngine" or canonical == "Mixer" then -meshL * 0.32 else -meshL * 0.20
				local mirY = groundLift + meshH * 0.58
				local mir = addPropDetailPart("SideMirror" .. sideTag, Vector3.new(0.38, 0.24, 0.30), CFrame.new(sx * (meshW * 0.50 + 0.14), mirY, mirZ) * CFrame.Angles(0, math.rad(-sx * 15), 0))
				applyGunmetalTrim(mir)
				local mGlass = addPropDetailPart("SideMirrorGlass" .. sideTag, Vector3.new(0.28, 0.16, 0.04), CFrame.new(sx * (meshW * 0.50 + 0.15), mirY, mirZ + 0.15) * CFrame.Angles(0, math.rad(-sx * 15), 0))
				Palette.applyChrome(mGlass)
				mGlass.Reflectance = 0.44
			end
		end

		if canonical == "DeliveryTruck" then
			local belt = addPropDetailPart(
				"LiveryBelt",
				Vector3.new(meshW * 1.01, 0.48, meshL * 0.58),
				CFrame.new(0, groundLift + meshH * 0.52, meshL * 0.16)
			)
			applyClearcoatFinish(belt, Color3.fromRGB(42, 82, 148), "Gloss")

			local shutter = addPropDetailPart(
				"RearShutterDoor",
				Vector3.new(meshW * 0.74, meshH * 0.46, 0.14),
				CFrame.new(0, groundLift + meshH * 0.56, meshL * 0.50 + 0.02)
			)
			Palette.applyWetMetal(shutter)

			local rearStep = addPropDetailPart(
				"RearBumperStep",
				Vector3.new(meshW * 0.94, 0.30, 0.52),
				CFrame.new(0, wheelR * 0.88, meshL * 0.50 + 0.16)
			)
			Palette.applyDiamondPlate(rearStep)
		elseif canonical == "FoodTruck" then
			-- Recessed serving window, gleaming 3D chrome serving counter, striped angled awning, illuminated rooftop menu board & stainless exhaust vent!
			local serveZ = meshL * 0.13
			local win = addPropDetailPart("ServingWindow", Vector3.new(0.16, 1.48, 4.35), CFrame.new(meshW * 0.495, groundLift + meshH * 0.60, serveZ))
			applyFasciaRecessLifted(win)

			local counter = addPropDetailPart("ServingCounter", Vector3.new(0.84, 0.18, 4.62), CFrame.new(meshW * 0.50 + 0.38, groundLift + meshH * 0.48, serveZ))
			Palette.applyChrome(counter)

			local awningCF = CFrame.new(meshW * 0.50 + 0.62, groundLift + meshH * 0.75, serveZ) * CFrame.Angles(0, 0, math.rad(-18))
			local awning = addPropDetailPart("ServingAwning", Vector3.new(1.48, 0.12, 4.80), awningCF)
			Palette.applyAwning(awning, Color3.fromRGB(182, 42, 38))
			for sIdx = 1, 3 do
				local szOff = (sIdx - 2) * 1.48
				local stripe = addPropDetailPart(
					"ServingAwningStripe_" .. tostring(sIdx),
					Vector3.new(1.50, 0.14, 0.62),
					awningCF * CFrame.new(0, 0.01, szOff)
				)
				Palette.applyAwning(stripe, Color3.fromRGB(244, 234, 210))
			end

			-- Illuminated rooftop menu sign board
			local menuBoard = addPropDetailPart(
				"RoofMenuSignBoard",
				Vector3.new(0.32, 1.18, 4.60),
				CFrame.new(meshW * 0.24, roofTopY + 0.62, serveZ)
			)
			applyGunmetalTrim(menuBoard)
			local menuGlow = addPropDetailPart(
				"RoofMenuSignDisplay",
				Vector3.new(0.10, 0.94, 4.30),
				CFrame.new(meshW * 0.24 + 0.15, roofTopY + 0.62, serveZ)
			)
			menuGlow.Material = Enum.Material.Neon
			menuGlow.Color = Color3.fromRGB(242, 206, 118)
			local menuGui = Instance.new("SurfaceGui")
			menuGui.Name = "MenuSignGui"
			menuGui.Face = Enum.NormalId.Right
			menuGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			menuGui.PixelsPerStud = 36
			menuGui.LightInfluence = 0.2
			menuGui.Parent = menuGlow
			local menuLbl = Instance.new("TextLabel")
			menuLbl.Size = UDim2.fromScale(1, 1)
			menuLbl.BackgroundTransparency = 1
			menuLbl.Text = "STREET EATS & TACOS"
			menuLbl.TextColor3 = Color3.fromRGB(48, 22, 14)
			menuLbl.Font = Enum.Font.GothamBlack
			menuLbl.TextScaled = true
			menuLbl.Parent = menuGui

			-- Stainless roof exhaust vent hood + chimney cylinder
			local ventHood = addPropDetailPart("RoofExhaustVent", Vector3.new(1.75, 0.44, 2.05), CFrame.new(-meshW * 0.12, roofTopY + 0.22, meshL * 0.22))
			Palette.applyChrome(ventHood)
			local ventPipe = addPropDetailPart(
				"RoofExhaustChimney",
				Vector3.new(0.56, 0.68, 0.68),
				CFrame.new(-meshW * 0.12, roofTopY + 0.64, meshL * 0.22) * CFrame.Angles(0, 0, math.rad(90))
			)
			if ventPipe:IsA("Part") then
				ventPipe.Shape = Enum.PartType.Cylinder
			end
			Palette.applyChrome(ventPipe)
			roofTopY += 1.22
		elseif canonical == "CityBus" then
			-- Keep `BusDoorR` for TrafficAndNPCAIService passenger-boarding door lookups + twin HVAC pods, bumpers, rear engine louver grille & LED route display
			local doorR = addPropDetailPart(
				"BusDoorR",
				Vector3.new(0.10, 3.60, 2.20),
				CFrame.new(meshW * 0.5 + 0.02, 3.10, -meshL * 0.30)
			)
			Palette.applyCarGlass(doorR)
			doorR.Transparency = 1
			doorR:SetAttribute("IsWindowBay", false)

			local hvacFore = addPropDetailPart("BusHvacPod", Vector3.new(meshW * 0.56, 0.46, meshL * 0.24), CFrame.new(0, roofTopY + 0.22, -meshL * 0.12))
			Palette.applyWetMetal(hvacFore)
			local hvacAft = addPropDetailPart("BusHvacPodAft", Vector3.new(meshW * 0.52, 0.40, meshL * 0.18), CFrame.new(0, roofTopY + 0.19, meshL * 0.22))
			Palette.applyWetMetal(hvacAft)

			local routeHousing = addPropDetailPart("BusRouteHousing", Vector3.new(meshW * 0.58, 0.48, 0.18), CFrame.new(0, groundLift + meshH * 0.86, -meshL * 0.50 + 0.08))
			applyFasciaRecessLifted(routeHousing)
			local routeLed = addPropDetailPart("BusRouteDisplay", Vector3.new(meshW * 0.52, 0.36, 0.14), CFrame.new(0, groundLift + meshH * 0.86, -meshL * 0.50 + 0.04))
			Palette.applyAmberSignal(routeLed)

			local rearLouvers = addPropDetailPart("BusRearEngineGrille", Vector3.new(meshW * 0.62, 1.35, 0.14), CFrame.new(0, groundLift + meshH * 0.30, meshL * 0.50 + 0.02))
			rearLouvers.Material = Enum.Material.DiamondPlate
			rearLouvers.Color = Color3.fromRGB(34, 38, 46)
			local fBump = addPropDetailPart("FrontBumper", Vector3.new(meshW * 0.96, 0.54, 0.36), CFrame.new(0, wheelR * 0.96, -meshL * 0.50 - 0.10))
			applyGunmetalTrim(fBump)
			local rBump = addPropDetailPart("RearBumper", Vector3.new(meshW * 0.96, 0.54, 0.36), CFrame.new(0, wheelR * 0.96, meshL * 0.50 + 0.10))
			applyGunmetalTrim(rBump)
			roofTopY += 0.45
		elseif canonical == "FireEngine" then
			-- 3D brushed-aluminum side equipment locker shutters, chrome pump gauge panel, crimson wound hose reel cylinder, twin-rail chrome extension ladder with cross-rungs & red/blue emergency lightbars!
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local sideX = sx * (meshW * 0.495)
				-- Chrome mid-ship pump gauge panel + manifold valves
				local pumpPanel = addPropDetailPart("PumpGaugePanel" .. sideTag, Vector3.new(0.16, 1.75, 1.95), CFrame.new(sideX, groundLift + meshH * 0.48, -meshL * 0.04))
				applyGunmetalTrim(pumpPanel)
				for gIdx, gzOff in ipairs({ -0.46, 0.46 }) do
					local gauge = addPropDetailPart(
						string.format("PumpPressureDial_%s_%d", sideTag, gIdx),
						Vector3.new(0.22, 0.42, 0.42),
						CFrame.new(sideX + sx * 0.04, groundLift + meshH * 0.53, -meshL * 0.04 + gzOff)
					)
					if gauge:IsA("Part") then
						gauge.Shape = Enum.PartType.Cylinder
					end
					Palette.applyChrome(gauge)
				end

				-- 3 brushed-aluminum side equipment roll-up locker shutters per flank
				for lIdx = 1, 3 do
					local lz = meshL * 0.12 + (lIdx - 1) * (meshL * 0.125)
					local shutter = addPropDetailPart(
						string.format("EquipmentLockerShutter_%s_%d", sideTag, lIdx),
						Vector3.new(0.16, 2.05, meshL * 0.105),
						CFrame.new(sideX, groundLift + meshH * 0.50, lz)
					)
					Palette.applyDiamondPlate(shutter)
					shutter.Color = Color3.fromRGB(196, 204, 214)
					shutter.Reflectance = 0.22
				end
			end

			-- Crimson wound fire-hose reel cylinder + chrome reel end-flanges mounted at rear upper deck
			local reelY = roofTopY + 0.36
			local reelZ = meshL * 0.38
			local hoseCore = addPropDetailPart("FireHoseReelCore", Vector3.new(2.15, 1.12, 1.12), CFrame.new(0, reelY, reelZ))
			if hoseCore:IsA("Part") then
				hoseCore.Shape = Enum.PartType.Cylinder
			end
			hoseCore.Material = Enum.Material.Fabric
			hoseCore.Color = Color3.fromRGB(186, 32, 36)
			for _, sx in ipairs({ -1, 1 }) do
				local flange = addPropDetailPart(
					"FireHoseReelFlange_" .. tostring(sx),
					Vector3.new(0.12, 1.38, 1.38),
					CFrame.new(sx * 1.12, reelY, reelZ)
				)
				if flange:IsA("Part") then
					flange.Shape = Enum.PartType.Cylinder
				end
				Palette.applyChrome(flange)
			end

			-- Twin-rail chrome extension ladder with 8 cross-rungs
			local ladderY = roofTopY + 0.38
			local ladderZ = meshL * 0.02
			local ladderLen = meshL * 0.72
			local ladderHalfW = 0.88
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local rail = addPropDetailPart("AerialLadderRail" .. sideTag, Vector3.new(0.18, 0.32, ladderLen), CFrame.new(sx * ladderHalfW, ladderY, ladderZ))
				Palette.applyChrome(rail)
			end
			for rIdx = 1, 8 do
				local rz = ladderZ - ladderLen * 0.44 + (rIdx - 1) * (ladderLen * 0.88 / 7)
				local rung = addPropDetailPart(
					"AerialLadderRung_" .. tostring(rIdx),
					Vector3.new(ladderHalfW * 2, 0.14, 0.14),
					CFrame.new(0, ladderY, rz)
				)
				if rung:IsA("Part") then
					rung.Shape = Enum.PartType.Cylinder
				end
				Palette.applyChrome(rung)
			end

			-- Front cab & rear deck red/blue emergency lightbars
			local lbBase = addPropDetailPart("LightbarHousing", Vector3.new(4.10, 0.14, 0.72), CFrame.new(0, roofTopY + 0.08, -meshL * 0.33))
			applyGunmetalTrim(lbBase)
			local lbL = addPropDetailPart("LightbarRed", Vector3.new(1.80, 0.30, 0.66), CFrame.new(-1.12, roofTopY + 0.24, -meshL * 0.33))
			Palette.apply(lbL, Palette.Styles.EmergencyRedGlass)
			local lbR = addPropDetailPart("LightbarBlue", Vector3.new(1.80, 0.30, 0.66), CFrame.new(1.12, roofTopY + 0.24, -meshL * 0.33))
			Palette.apply(lbR, Palette.Styles.EmergencyBlueGlass)
			local rearStrobeL = addPropDetailPart("RearStrobeRed", Vector3.new(0.76, 0.26, 0.42), CFrame.new(-meshW * 0.36, roofTopY + 0.16, meshL * 0.46))
			Palette.apply(rearStrobeL, Palette.Styles.EmergencyRedGlass)
			local rearStrobeR = addPropDetailPart("RearStrobeBlue", Vector3.new(0.76, 0.26, 0.42), CFrame.new(meshW * 0.36, roofTopY + 0.16, meshL * 0.46))
			Palette.apply(rearStrobeR, Palette.Styles.EmergencyBlueGlass)
			roofTopY += 0.96
		elseif canonical == "Mixer" then
			-- Unmistakable 3D Angled Revolving Concrete Mixer Drum (PartType.Cylinder tilted 14 deg with dark-steel spiral mixing rings, rear hopper funnel + discharge chute, front water saddle tank & twin amber hazard beacons)!
			local drumTiltRad = math.rad(14)
			local drumCenterY = groundLift + meshH * 0.68
			local drumCenterZ = meshL * 0.17
			local drumDia = meshW * 1.04
			local drumLen = meshL * 0.50
			local drumAxisCF = CFrame.new(0, drumCenterY, drumCenterZ)
				* CFrame.Angles(0, math.rad(90), 0)
				* CFrame.Angles(0, 0, -drumTiltRad)

			local drum = addPropDetailPart("MixerDrum", Vector3.new(drumLen, drumDia, drumDia), drumAxisCF)
			if drum:IsA("Part") then
				drum.Shape = Enum.PartType.Cylinder
			end
			applyClearcoatFinish(drum, Color3.fromRGB(228, 192, 64), "Metallic")

			for _, endSpec in ipairs({
				{ Name = "MixerDrumForeCap", Off = drumLen * 0.50, Dia = drumDia * 0.82, Len = 1.05 },
				{ Name = "MixerDrumRearCone", Off = -drumLen * 0.50, Dia = drumDia * 0.78, Len = 1.15 },
			}) do
				local cap = addPropDetailPart(
					endSpec.Name,
					Vector3.new(endSpec.Len, endSpec.Dia, endSpec.Dia),
					drumAxisCF * CFrame.new(endSpec.Off, 0, 0)
				)
				if cap:IsA("Part") then
					cap.Shape = Enum.PartType.Cylinder
				end
				applyClearcoatFinish(cap, Color3.fromRGB(218, 134, 34), "Gloss")
			end

			-- 3 dark-steel spiral mixing rings wrapping the 14-deg tilted drum
			for rIdx, xOff in ipairs({ -drumLen * 0.28, 0.0, drumLen * 0.28 }) do
				local spiralRing = addPropDetailPart(
					"MixerSpiralRing_" .. tostring(rIdx),
					Vector3.new(0.34, drumDia * 1.035, drumDia * 1.035),
					drumAxisCF * CFrame.new(xOff, 0, 0) * CFrame.Angles(0, math.rad((rIdx - 2) * 8), math.rad(7))
				)
				if spiralRing:IsA("Part") then
					spiralRing.Shape = Enum.PartType.Cylinder
				end
				applyGunmetalTrim(spiralRing)
			end

			-- Front pressurized water saddle tank behind cab
			local waterTank = addPropDetailPart(
				"MixerWaterSaddleTank",
				Vector3.new(meshW * 0.72, 1.48, 1.48),
				CFrame.new(0, groundLift + meshH * 0.80, -meshL * 0.11)
			)
			if waterTank:IsA("Part") then
				waterTank.Shape = Enum.PartType.Cylinder
			end
			applyClearcoatFinish(waterTank, Color3.fromRGB(164, 178, 194), "Metallic")

			-- Rear charging hopper funnel + swiveling concrete discharge chute + support pedestal
			local pedestal = addPropDetailPart("MixerRearPedestal", Vector3.new(2.35, 3.10, 1.25), CFrame.new(0, groundLift + meshH * 0.56, meshL * 0.44))
			applyGunmetalTrim(pedestal)
			local hopper = addPropDetailPart(
				"MixerHopperFunnel",
				Vector3.new(2.45, 1.45, 1.95),
				CFrame.new(0, drumCenterY + math.sin(drumTiltRad) * (drumLen * 0.52) + 1.10, meshL * 0.43) * CFrame.Angles(math.rad(-16), 0, 0)
			)
			Palette.applyWetMetal(hopper)
			local chute = addPropDetailPart(
				"MixerDischargeChute",
				Vector3.new(1.18, 0.48, 3.45),
				CFrame.new(0.45, groundLift + meshH * 0.54, meshL * 0.52) * CFrame.Angles(math.rad(-26), math.rad(14), 0)
			)
			Palette.applyChrome(chute)

			-- Twin amber construction hazard beacons on cab roof
			for _, sx in ipairs({ -1, 1 }) do
				local beacon = addPropDetailPart(
					"HazardBeacon_" .. tostring(sx),
					Vector3.new(0.38, 0.40, 0.40),
					CFrame.new(sx * (meshW * 0.28), roofTopY + 0.18, -meshL * 0.32) * CFrame.Angles(0, 0, math.rad(90))
				)
				if beacon:IsA("Part") then
					beacon.Shape = Enum.PartType.Cylinder
				end
				Palette.applyAmberSignal(beacon)
			end
			roofTopY = math.max(roofTopY + 0.38, drumCenterY + drumDia * 0.52)
		elseif canonical == "Ambulance" then
			-- Crisp 3D multi-pod emergency lightbar, rear upper flashers, heavy rescue push-bumper, side scene floodlights & 3D medical crosses!
			local lbBase = addPropDetailPart("LightbarHousing", Vector3.new(3.60, 0.12, 0.66), CFrame.new(0, roofTopY + 0.06, -meshL * 0.22))
			applyGunmetalTrim(lbBase)
			local lbCenter = addPropDetailPart("LightbarCenterStrobe", Vector3.new(0.56, 0.28, 0.60), CFrame.new(0, roofTopY + 0.18, -meshL * 0.22))
			Palette.applyHeadlightLens(lbCenter)
			local lbL = addPropDetailPart("LightbarRed", Vector3.new(1.38, 0.28, 0.58), CFrame.new(-1.04, roofTopY + 0.18, -meshL * 0.22))
			Palette.apply(lbL, Palette.Styles.EmergencyRedGlass)
			local lbR = addPropDetailPart("LightbarBlue", Vector3.new(1.38, 0.28, 0.58), CFrame.new(1.04, roofTopY + 0.18, -meshL * 0.22))
			Palette.apply(lbR, Palette.Styles.EmergencyBlueGlass)

			local rFlashL = addPropDetailPart("RearStrobeRed", Vector3.new(0.68, 0.24, 0.34), CFrame.new(-meshW * 0.34, roofTopY - 0.34, meshL * 0.49))
			Palette.apply(rFlashL, Palette.Styles.EmergencyRedGlass)
			local rFlashR = addPropDetailPart("RearStrobeBlue", Vector3.new(0.68, 0.24, 0.34), CFrame.new(meshW * 0.34, roofTopY - 0.34, meshL * 0.49))
			Palette.apply(rFlashR, Palette.Styles.EmergencyBlueGlass)

			local pushCross = addPropDetailPart("AmbulancePushBar", Vector3.new(2.50, 0.22, 0.24), CFrame.new(0, wheelR * 1.25, -meshL * 0.50 - 0.22))
			applyGunmetalTrim(pushCross)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local post = addPropDetailPart("AmbulancePushPost" .. sideTag, Vector3.new(0.22, 0.96, 0.36), CFrame.new(sx * 1.05, wheelR * 1.10, -meshL * 0.50 - 0.14))
				applyGunmetalTrim(post)
				local sceneLamp = addPropDetailPart("AmbulanceSceneLamp" .. sideTag, Vector3.new(0.10, 0.22, 0.54), CFrame.new(sx * (meshW * 0.502), roofTopY - 0.44, meshL * 0.16))
				Palette.applyHeadlightLens(sceneLamp)
			end
			local rStep = addPropDetailPart("RearBumperStep", Vector3.new(meshW * 0.92, 0.30, 0.48), CFrame.new(0, wheelR * 0.88, meshL * 0.50 + 0.16))
			Palette.applyDiamondPlate(rStep)

			local crossV = addPropDetailPart("MedCrossV", Vector3.new(meshW * 1.01, 1.18, 0.34), CFrame.new(0, groundLift + meshH * 0.64, meshL * 0.22))
			applyClearcoatFinish(crossV, Color3.fromRGB(196, 38, 42), "Gloss")
			local crossH = addPropDetailPart("MedCrossH", Vector3.new(meshW * 1.01, 0.34, 1.18), CFrame.new(0, groundLift + meshH * 0.64, meshL * 0.22))
			applyClearcoatFinish(crossH, Color3.fromRGB(196, 38, 42), "Gloss")
			roofTopY += 0.34
		elseif canonical == "PoliceCruiser" then
			-- Crisp V-profile 3D LED lightbar, tubular PIT push-bumper, A-pillar spotlight, trunk radio antennas & twin exhausts!
			local lbBase = addPropDetailPart("LightbarHousing", Vector3.new(2.96, 0.10, 0.58), CFrame.new(0, roofTopY + 0.05, -meshL * 0.04))
			applyGunmetalTrim(lbBase)
			local lbCenter = addPropDetailPart("LightbarTakedown", Vector3.new(0.42, 0.24, 0.54), CFrame.new(0, roofTopY + 0.16, -meshL * 0.04))
			Palette.applyHeadlightLens(lbCenter)
			local lbL = addPropDetailPart("LightbarRed", Vector3.new(1.20, 0.24, 0.52), CFrame.new(-0.84, roofTopY + 0.16, -meshL * 0.02) * CFrame.Angles(0, math.rad(7), 0))
			Palette.apply(lbL, Palette.Styles.EmergencyRedGlass)
			local lbR = addPropDetailPart("LightbarBlue", Vector3.new(1.20, 0.24, 0.52), CFrame.new(0.84, roofTopY + 0.16, -meshL * 0.02) * CFrame.Angles(0, math.rad(-7), 0))
			Palette.apply(lbR, Palette.Styles.EmergencyBlueGlass)

			-- Heavy tubular PIT push-bumper
			local pushUpper = addPropDetailPart("PatrolPushBar", Vector3.new(2.26, 0.20, 0.22), CFrame.new(0, wheelR * 1.34, -meshL * 0.50 - 0.24))
			applyGunmetalTrim(pushUpper)
			local pushLower = addPropDetailPart("PatrolPushBarLower", Vector3.new(2.26, 0.20, 0.22), CFrame.new(0, wheelR * 0.88, -meshL * 0.50 - 0.24))
			applyGunmetalTrim(pushLower)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local upright = addPropDetailPart("PatrolPushUpright" .. sideTag, Vector3.new(0.22, 1.04, 0.36), CFrame.new(sx * 0.96, wheelR * 1.12, -meshL * 0.50 - 0.14))
				applyGunmetalTrim(upright)
				local ant = addPropDetailPart("PoliceAntenna" .. sideTag, Vector3.new(0.05, 1.15, 0.05), CFrame.new(sx * (meshW * 0.28), groundLift + meshH * 0.72, meshL * 0.34) * CFrame.Angles(math.rad(-10), 0, 0))
				applyGunmetalTrim(ant)
				local ex = addPropDetailPart("Exhaust" .. sideTag, Vector3.new(0.36, 0.24, 0.24), CFrame.new(sx * (meshW * 0.28), wheelR * 0.72, meshL * 0.50 + 0.04) * CFrame.Angles(0, math.rad(90), 0))
				if ex:IsA("Part") then
					ex.Shape = Enum.PartType.Cylinder
				end
				Palette.applyChrome(ex)
			end
			-- A-pillar swiveling search spotlight
			local spotHead = addPropDetailPart("PoliceSpotlightL", Vector3.new(0.30, 0.24, 0.24), CFrame.new(-meshW * 0.46, groundLift + meshH * 0.65, -meshL * 0.22) * CFrame.Angles(0, math.rad(75), 0))
			if spotHead:IsA("Part") then
				spotHead.Shape = Enum.PartType.Cylinder
			end
			Palette.applyChrome(spotHead)
			roofTopY += 0.28
		elseif canonical == "Taxi" then
			-- Crisp 3D Illuminated Roof Taxi-Medallion Sign with gunmetal plinth, end-caps & TAXI SurfaceGuis + twin chrome exhausts!
			local plinth = addPropDetailPart("TaxiMedallionPlinth", Vector3.new(1.88, 0.10, 0.78), CFrame.new(0, roofTopY + 0.05, -meshL * 0.04))
			applyGunmetalTrim(plinth)
			local dome = addPropDetailPart("TaxiRoofDome", Vector3.new(1.56, 0.36, 0.62), CFrame.new(0, roofTopY + 0.24, -meshL * 0.04))
			Palette.applyAmberSignal(dome)
			for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
				local tGui = Instance.new("SurfaceGui")
				tGui.Name = "TaxiSignGui_" .. face.Name
				tGui.Face = face
				tGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
				tGui.PixelsPerStud = 42
				tGui.LightInfluence = 0.2
				tGui.Parent = dome
				local tLbl = Instance.new("TextLabel")
				tLbl.Size = UDim2.fromScale(1, 1)
				tLbl.BackgroundTransparency = 1
				tLbl.Text = "TAXI"
				tLbl.TextColor3 = Color3.fromRGB(20, 22, 28)
				tLbl.Font = Enum.Font.GothamBlack
				tLbl.TextScaled = true
				tLbl.Parent = tGui
			end
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local cap = addPropDetailPart("TaxiMedallionCap" .. sideTag, Vector3.new(0.14, 0.32, 0.66), CFrame.new(sx * 0.84, roofTopY + 0.22, -meshL * 0.04))
				applyGunmetalTrim(cap)
				local ex = addPropDetailPart("Exhaust" .. sideTag, Vector3.new(0.34, 0.22, 0.22), CFrame.new(sx * (meshW * 0.27), wheelR * 0.70, meshL * 0.50 + 0.04) * CFrame.Angles(0, math.rad(90), 0))
				if ex:IsA("Part") then
					ex.Shape = Enum.PartType.Cylinder
				end
				Palette.applyChrome(ex)
			end
			local fSplit = addPropDetailPart("FrontSplitterLip", Vector3.new(meshW * 0.86, 0.12, 0.42), CFrame.new(0, wheelR * 0.64, -meshL * 0.50 + 0.06), "WedgePart")
			applyGunmetalTrim(fSplit)
			roofTopY += 0.42
		elseif canonical == "Sedan" or canonical == "SUV" then
			local fSplit = addPropDetailPart("FrontSplitterLip", Vector3.new(meshW * 0.86, 0.12, 0.44), CFrame.new(0, wheelR * 0.66, -meshL * 0.50 + 0.06), "WedgePart")
			applyGunmetalTrim(fSplit)
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local ex = addPropDetailPart("Exhaust" .. sideTag, Vector3.new(0.36, 0.24, 0.24), CFrame.new(sx * (meshW * 0.28), wheelR * 0.70, meshL * 0.50 + 0.04) * CFrame.Angles(0, math.rad(90), 0))
				if ex:IsA("Part") then
					ex.Shape = Enum.PartType.Cylinder
				end
				Palette.applyChrome(ex)
				if canonical == "SUV" then
					local rail = addPropDetailPart("SUVRoofRail" .. sideTag, Vector3.new(meshL * 0.44, 0.13, 0.13), CFrame.new(sx * (meshW * 0.34), roofTopY + 0.06, 0.04 * meshL) * CFrame.Angles(0, math.rad(90), 0))
					if rail:IsA("Part") then
						rail.Shape = Enum.PartType.Cylinder
					end
					Palette.applyChrome(rail)
				end
			end
		end

		-- Multi-element HeadlightL/R, TaillightL/R, BrakeLightL/R & ReverseLightL/R emitters (facing -Z so VehicleClientController dusk SpotLights project cleanly!)
		local hlY = math.clamp(groundLift + meshH * 0.36, 1.35, 3.10)
		local tlY = math.clamp(groundLift + meshH * 0.40, 1.45, 3.25)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local hl = addPropDetailPart(
				"Headlight" .. sideTag,
				Vector3.new(meshW * 0.13, 0.20, 0.08),
				CFrame.new(sx * (meshW * 0.33), hlY, -meshL * 0.5 + 0.10)
			)
			Palette.applyHeadlightLens(hl)
			hl.Transparency = 0.42

			local tl = addPropDetailPart(
				"Taillight" .. sideTag,
				Vector3.new(meshW * 0.14, 0.20, 0.08),
				CFrame.new(sx * (meshW * 0.34), tlY, meshL * 0.5 - 0.08)
			)
			Palette.applyTaillight(tl)
			tl.Transparency = 0.38

			local bl = addPropDetailPart(
				"BrakeLight" .. sideTag,
				Vector3.new(meshW * 0.10, 0.12, 0.08),
				CFrame.new(sx * (meshW * 0.22), tlY + 0.02, meshL * 0.5 - 0.07)
			)
			Palette.applyTaillight(bl)
			bl.Transparency = 0.38

			local rl = addPropDetailPart(
				"ReverseLight" .. sideTag,
				Vector3.new(0.18, 0.08, 0.08),
				CFrame.new(sx * (meshW * 0.24), tlY - 0.09, meshL * 0.5 - 0.07)
			)
			rl.Material = Enum.Material.SmoothPlastic
			rl.Color = Color3.fromRGB(224, 232, 242)
			rl.Transparency = 0.25
		end

		model.PrimaryPart = body
		local partCount = 0
		for _, child in ipairs(model:GetChildren()) do
			if child:IsA("BasePart") then
				partCount += 1
				if child ~= body then
					weldParts(body, child)
				end
			end
		end

		model:SetAttribute("StreetPropVehicle", true)
		model:SetAttribute("StreetPropKind", canonical)
		model:SetAttribute("VehicleType", propSpec.MappedArchetype)
		model:SetAttribute("WheelGroundOffset", bodyCenterY)
		model:SetAttribute("BaseBottomOffset", bodyCenterY)
		model:SetAttribute("RideClearance", bodyCenterY)
		model:SetAttribute("WheelRadius", wheelR)
		model:SetAttribute("RoofTopY", roofTopY - bodyCenterY)
		model:SetAttribute("BodyPartCount", partCount)

		return model
	end

	local model = Instance.new("Model")
	model.Name = "StreetProp_" .. canonical

	local function spawnPropPart(
		partName: string,
		size: Vector3,
		relCF: CFrame,
		shape: Enum.PartType?,
		isPrimary: boolean?
	): Part
		local p = Instance.new("Part")
		p.Name = partName
		p.Size = size
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		if shape then
			p.Shape = shape
		end
		p.Anchored = isPrimary == true
		p.CanCollide = isPrimary == true
		p.Massless = isPrimary ~= true
		p.CastShadow = isPrimary == true
		p.CFrame = baseCF * relCF
		p.Parent = model
		return p
	end

	local function spawnPropWedge(partName: string, size: Vector3, relCF: CFrame): WedgePart
		local w = Instance.new("WedgePart")
		w.Name = partName
		w.Size = size
		w.TopSurface = Enum.SurfaceType.Smooth
		w.BottomSurface = Enum.SurfaceType.Smooth
		w.Anchored = false
		w.CanCollide = false
		w.Massless = true
		w.CastShadow = false
		w.CFrame = baseCF * relCF
		w.Parent = model
		return w
	end

	local function applyStreetGlass(part: BasePart)
		Palette.applyCarGlass(part)
		part:SetAttribute("IsWindowBay", false)
	end

	local function addGroundedWheelsAndWells(
		bodyWidth: number,
		zFront: number,
		zRear: number,
		wheelR: number,
		rimIdx: number?
	)
		local tireW = math.clamp(wheelR * 0.64, 0.64, 0.98)
		local xOff = bodyWidth * 0.5 - tireW * 0.30
		local archW = bodyWidth - 0.14
		local archH = wheelR * 1.12
		local archL = wheelR * 2.18

		-- Lifted gunmetal recessed wheel-well liners behind front & rear arches (2 parts)
		local wellF = spawnPropPart("WheelWellF", Vector3.new(archW, archH, archL), CFrame.new(0, wheelR * 1.18, zFront))
		applyWheelWellLifted(wellF)
		local wellR = spawnPropPart("WheelWellR", Vector3.new(archW, archH, archL), CFrame.new(0, wheelR * 1.18, zRear))
		applyWheelWellLifted(wellR)

		local axleZ = { zFront, zRear }
		local axleTag = { "F", "R" }
		for zi, zPos in ipairs(axleZ) do
			for _, sx in ipairs({ -1, 1 }) do
				local sideTag = if sx < 0 then "L" else "R"
				local tire = spawnPropPart(
					"Wheel" .. axleTag[zi] .. sideTag,
					Vector3.new(tireW, wheelR * 2, wheelR * 2),
					CFrame.new(sx * xOff, wheelR, zPos),
					Enum.PartType.Cylinder
				)
				applyLiftedTire(tire, 0)
			end
			-- Open-dish 6-spoke alloy wheel spanning both outer tire faces (strictly layered to avoid flat grey disc):
			--   WheelHub (outer rim hoop) < WheelBarrel (dark inner cavity) < 3x cross-spoke bars < WheelCap (chrome center hub)
			local rimSpan = xOff * 2 + tireW
			local hub = spawnPropPart(
				"WheelHub" .. axleTag[zi],
				Vector3.new(rimSpan + 0.03, wheelR * 1.32, wheelR * 1.32),
				CFrame.new(0, wheelR, zPos),
				Enum.PartType.Cylinder
			)
			Palette.applyRimStyle(hub, rimIdx or 1)
			hub:SetAttribute("VehicleRim", true)

			local barrel = spawnPropPart(
				"WheelBarrel" .. axleTag[zi],
				Vector3.new(rimSpan + 0.05, wheelR * 1.08, wheelR * 1.08),
				CFrame.new(0, wheelR, zPos),
				Enum.PartType.Cylinder
			)
			barrel.Material = Enum.Material.Metal
			barrel.Color = Color3.fromRGB(30, 34, 42)
			barrel.Reflectance = 0.08

			for sIdx = 0, 2 do
				local spoke = spawnPropPart(
					string.format("WheelSpoke%d_%s", sIdx + 1, axleTag[zi]),
					Vector3.new(rimSpan + 0.08, wheelR * 1.24, math.max(0.11, wheelR * 0.14)),
					CFrame.new(0, wheelR, zPos) * CFrame.Angles(math.rad(sIdx * 60), 0, 0)
				)
				Palette.applyRimStyle(spoke, rimIdx or 1)
				spoke:SetAttribute("VehicleSpoke", true)
			end

			local cap = spawnPropPart(
				"WheelCap" .. axleTag[zi],
				Vector3.new(rimSpan + 0.10, wheelR * 0.38, wheelR * 0.38),
				CFrame.new(0, wheelR, zPos),
				Enum.PartType.Cylinder
			)
			Palette.applyChrome(cap)

			local rotor = spawnPropPart(
				"BrakeDisc_" .. axleTag[zi],
				Vector3.new(rimSpan - 0.06, wheelR * 0.88, wheelR * 0.88),
				CFrame.new(0, wheelR, zPos),
				Enum.PartType.Cylinder
			)
			rotor.Material = Enum.Material.Metal
			rotor.Color = Color3.fromRGB(168, 176, 188)
			rotor.Reflectance = 0.22
		end
	end

	-- Recessed gunmetal front grille + split L/R projector headlights with dark bezels & glass lens covers
	local function addFrontFasciaDetailing(
		bodyW: number,
		grilleW: number,
		grilleH: number,
		grilleY: number,
		frontZ: number,
		hlY: number,
		hlW: number,
		hlH: number,
		useChromeTrim: boolean?
	)
		local bezel = spawnPropPart("FrontGrilleFrame", Vector3.new(grilleW + 0.24, grilleH + 0.14, 0.14), CFrame.new(0, grilleY, frontZ - 0.01))
		if useChromeTrim then
			Palette.applyChrome(bezel)
		else
			applyGunmetalTrim(bezel)
		end
		local grille = spawnPropPart("FrontGrille", Vector3.new(grilleW, grilleH, 0.18), CFrame.new(0, grilleY, frontZ - 0.04))
		grille.Material = Enum.Material.DiamondPlate
		grille.Color = Color3.fromRGB(36, 40, 48)
		grille.Reflectance = 0.08

		local hxOff = bodyW * 0.5 - hlW * 0.62 - 0.16
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local housing = spawnPropPart("HeadlightHousing" .. sideTag, Vector3.new(hlW + 0.16, hlH + 0.12, 0.16), CFrame.new(sx * hxOff, hlY, frontZ - 0.01))
			applyFasciaRecessLifted(housing)
			local lens = spawnPropPart("Headlight" .. sideTag, Vector3.new(hlW, hlH, 0.16), CFrame.new(sx * hxOff, hlY, frontZ - 0.04))
			Palette.applyHeadlightLens(lens)
			local cover = spawnPropPart("HeadlightCover" .. sideTag, Vector3.new(hlW + 0.12, hlH + 0.08, 0.05), CFrame.new(sx * hxOff, hlY, frontZ - 0.12))
			Palette.applyHeadlightCover(cover)
			cover.Reflectance = 0.30
			cover.Transparency = 0.44
		end
	end

	-- Recessed bezel + split L/R ruby taillights with smoked glass covers
	local function addSplitTaillights(bodyW: number, tlY: number, tlW: number, tlH: number, rearZ: number)
		local txOff = bodyW * 0.5 - tlW * 0.60 - 0.22
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local bezel = spawnPropPart("TaillightHousing" .. sideTag, Vector3.new(tlW + 0.16, tlH + 0.12, 0.16), CFrame.new(sx * txOff, tlY, rearZ + 0.01))
			applyFasciaRecessLifted(bezel)
			local tl = spawnPropPart("Taillight" .. sideTag, Vector3.new(tlW, tlH, 0.18), CFrame.new(sx * txOff, tlY, rearZ + 0.04))
			Palette.applyTaillight(tl)
			local cover = spawnPropPart("TaillightCover" .. sideTag, Vector3.new(tlW + 0.12, tlH + 0.08, 0.05), CFrame.new(sx * txOff, tlY, rearZ + 0.13))
			cover.Material = Enum.Material.Glass
			cover.Color = Color3.fromRGB(96, 26, 30)
			cover.Reflectance = 0.28
			cover.Transparency = 0.48
		end
	end

	-- Sculpted emergency roof lightbar: gunmetal housing base/center bridge + translucent red/blue glass domes
	local function addEmergencyLightbar(barW: number, y: number, z: number)
		local base = spawnPropPart("LightbarHousing", Vector3.new(barW, 0.14, 0.80), CFrame.new(0, y - 0.12, z))
		applyGunmetalTrim(base)
		local centerBridge = spawnPropPart("LightbarCenter", Vector3.new(barW * 0.16, 0.34, 0.72), CFrame.new(0, y + 0.03, z))
		applyGunmetalTrim(centerBridge)
		local domeW = barW * 0.41
		local domeX = barW * 0.28
		local lbL = spawnPropPart("LightbarRed", Vector3.new(domeW, 0.30, 0.70), CFrame.new(-domeX, y + 0.04, z))
		Palette.apply(lbL, Palette.Styles.EmergencyRedGlass)
		local lbR = spawnPropPart("LightbarBlue", Vector3.new(domeW, 0.30, 0.70), CFrame.new(domeX, y + 0.04, z))
		Palette.apply(lbR, Palette.Styles.EmergencyBlueGlass)
	end

	local body: Part
	local bodyCenterY = 1.85
	local wheelR = 1.18
	local roofTopY = 5.0
	local mappedArchetype = "Sedan"

	if canonical == "Ambulance" then
		mappedArchetype = "Van"
		wheelR = 1.22
		bodyCenterY = 1.88
		local bodyW = 6.32
		local bodyL = 14.70
		local medWhite = customColor or Color3.fromRGB(232, 237, 244)
		local medCrimson = Color3.fromRGB(196, 38, 42)

		body = spawnPropPart("Body", Vector3.new(bodyW - 0.16, 1.56, bodyL), CFrame.new(0, bodyCenterY, 0), nil, true)
		applyClearcoatFinish(body, medWhite, "Gloss")

		-- Tapered sloped-hood cab (-Z front) with 14-deg inward tumblehome side glass
		local hood = spawnPropWedge("HoodSlope", Vector3.new(5.74, 0.74, 2.35), CFrame.new(0, 3.00, -5.98))
		applyClearcoatFinish(hood, medWhite, "Gloss")

		local cabBase = spawnPropPart("CabLower", Vector3.new(5.88, 1.48, 2.86), CFrame.new(0, 3.36, -3.52))
		applyClearcoatFinish(cabBase, medWhite, "Gloss")

		local ws = spawnPropWedge("Windshield", Vector3.new(5.32, 1.58, 1.56), CFrame.new(0, 4.24, -5.06))
		applyStreetGlass(ws)

		local wsBrow = spawnPropPart("WindshieldHeader", Vector3.new(5.46, 0.16, 0.46), CFrame.new(0, 4.98, -4.40))
		applyGunmetalTrim(wsBrow)

		local tumble = math.rad(14)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local sg = spawnPropPart(
				"SideGlass" .. sideTag,
				Vector3.new(0.14, 1.42, 2.26),
				CFrame.new(sx * 2.74, 4.22, -3.52) * CFrame.Angles(0, 0, sx * tumble)
			)
			applyStreetGlass(sg)

			local mir = spawnPropPart(
				"SideMirror" .. sideTag,
				Vector3.new(0.46, 0.56, 0.24),
				CFrame.new(sx * 3.16, 3.88, -4.42) * CFrame.Angles(0, sx * math.rad(-14), 0)
			)
			applyGunmetalTrim(mir)
			local mirGlass = spawnPropPart(
				"SideMirrorGlass" .. sideTag,
				Vector3.new(0.32, 0.44, 0.05),
				CFrame.new(sx * 3.18, 3.88, -4.29) * CFrame.Angles(0, sx * math.rad(-14), 0)
			)
			Palette.applyChrome(mirGlass)
			mirGlass.Reflectance = 0.44
		end

		local fairing = spawnPropWedge("CabRoofFairing", Vector3.new(5.30, 0.96, 1.60), CFrame.new(0, 5.44, -2.54))
		applyClearcoatFinish(fairing, medWhite, "Gloss")

		-- Chamfered medical module: core capped below fillet radius + quarter-round longitudinal Cylinder roof fillets!
		local halfW = bodyW * 0.5
		local filletR = 0.52
		local modZ = 2.38
		local modL = 9.38
		roofTopY = 6.56
		local coreBottomY = 2.62
		local coreTopY = roofTopY - filletR
		local modCore = spawnPropPart(
			"MedicModuleCore",
			Vector3.new(bodyW, coreTopY - coreBottomY, modL),
			CFrame.new(0, (coreBottomY + coreTopY) * 0.5, modZ)
		)
		applyClearcoatFinish(modCore, medWhite, "Gloss")

		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local rf = spawnPropPart(
				"RoofFillet" .. sideTag,
				Vector3.new(modL - 0.04, filletR * 2, filletR * 2),
				CFrame.new(sx * (halfW - filletR), roofTopY - filletR, modZ) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			applyClearcoatFinish(rf, medWhite, "Gloss")
		end

		local roofCap = spawnPropPart(
			"MedicRoofCrown",
			Vector3.new((halfW - filletR) * 2, filletR + 0.04, modL - 0.04),
			CFrame.new(0, roofTopY - (filletR + 0.04) * 0.5, modZ)
		)
		applyClearcoatFinish(roofCap, medWhite, "Gloss")

		-- Crimson emergency stripe, tinted bay window band & 3D raised medical cross emblem
		local stripe = spawnPropPart("RescueStripe", Vector3.new(bodyW + 0.08, 0.52, modL + 0.06), CFrame.new(0, 4.02, modZ))
		applyClearcoatFinish(stripe, medCrimson, "Gloss")

		local bayGlass = spawnPropPart("ModuleGlass", Vector3.new(bodyW + 0.06, 0.92, 3.30), CFrame.new(0, 5.12, 0.68))
		applyStreetGlass(bayGlass)

		local crossV = spawnPropPart("MedCrossV", Vector3.new(bodyW + 0.12, 1.28, 0.38), CFrame.new(0, 5.18, 4.82))
		applyClearcoatFinish(crossV, medCrimson, "Gloss")
		local crossH = spawnPropPart("MedCrossH", Vector3.new(bodyW + 0.12, 0.38, 1.28), CFrame.new(0, 5.18, 4.82))
		applyClearcoatFinish(crossH, medCrimson, "Gloss")

		-- Sculpted red/blue emergency roof lightbar with gunmetal housing
		addEmergencyLightbar(4.68, roofTopY + 0.18, -1.55)

		-- Sculpted front grille bumper, split projector headlights, rear step bumper & split ruby taillights
		local fb = spawnPropPart("FrontBumper", Vector3.new(bodyW - 0.04, 0.74, 0.56), CFrame.new(0, 1.56, -bodyL * 0.5 - 0.14))
		applyGunmetalTrim(fb)
		addFrontFasciaDetailing(bodyW, 2.75, 0.68, 2.34, -bodyL * 0.5, 2.38, 1.12, 0.40, true)
		local rb = spawnPropPart("RearBumperStep", Vector3.new(bodyW, 0.56, 0.62), CFrame.new(0, 1.42, bodyL * 0.5 + 0.18))
		Palette.applyDiamondPlate(rb)
		addSplitTaillights(bodyW, 3.04, 0.96, 0.58, modZ + modL * 0.5)

		addGroundedWheelsAndWells(bodyW, -4.55, 4.35, wheelR, 1)

	elseif canonical == "DeliveryTruck" or canonical == "FoodTruck" then
		mappedArchetype = "Van"
		local isFood = (canonical == "FoodTruck")
		wheelR = 1.22
		bodyCenterY = 1.90
		local bodyW = 6.36
		local bodyL = 15.00
		local mainCol = customColor or (if isFood then Color3.fromRGB(196, 98, 42) else Color3.fromRGB(218, 224, 234))
		local accentCol = if isFood then Color3.fromRGB(238, 224, 192) else Color3.fromRGB(42, 82, 148)

		body = spawnPropPart("Body", Vector3.new(bodyW - 0.16, 1.58, bodyL), CFrame.new(0, bodyCenterY, 0), nil, true)
		applyClearcoatFinish(body, mainCol, "Gloss")

		local hood = spawnPropWedge("HoodSlope", Vector3.new(5.76, 0.72, 2.25), CFrame.new(0, 3.02, -6.16))
		applyClearcoatFinish(hood, mainCol, "Gloss")

		local cabBase = spawnPropPart("CabLower", Vector3.new(5.92, 1.52, 2.80), CFrame.new(0, 3.40, -3.72))
		applyClearcoatFinish(cabBase, mainCol, "Gloss")

		local ws = spawnPropWedge("Windshield", Vector3.new(5.38, 1.62, 1.54), CFrame.new(0, 4.26, -5.24))
		applyStreetGlass(ws)

		local wsBrow = spawnPropPart("WindshieldHeader", Vector3.new(5.52, 0.16, 0.46), CFrame.new(0, 5.02, -4.56))
		applyGunmetalTrim(wsBrow)

		local tumble = math.rad(13)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local sg = spawnPropPart(
				"SideGlass" .. sideTag,
				Vector3.new(0.14, 1.42, 2.22),
				CFrame.new(sx * 2.76, 4.24, -3.72) * CFrame.Angles(0, 0, sx * tumble)
			)
			applyStreetGlass(sg)

			local mir = spawnPropPart(
				"SideMirror" .. sideTag,
				Vector3.new(0.46, 0.56, 0.24),
				CFrame.new(sx * 3.20, 3.92, -4.55) * CFrame.Angles(0, sx * math.rad(-14), 0)
			)
			applyGunmetalTrim(mir)
			local mirGlass = spawnPropPart(
				"SideMirrorGlass" .. sideTag,
				Vector3.new(0.32, 0.44, 0.05),
				CFrame.new(sx * 3.22, 3.92, -4.42) * CFrame.Angles(0, sx * math.rad(-14), 0)
			)
			Palette.applyChrome(mirGlass)
			mirGlass.Reflectance = 0.44
		end

		local deflector = spawnPropWedge("AeroDeflector", Vector3.new(5.44, 1.04, 1.68), CFrame.new(0, 5.52, -2.72))
		applyClearcoatFinish(deflector, accentCol, "Metallic")

		-- Rounded-shoulder cargo/kitchen module (zero 90-degree cube corners)
		local halfW = bodyW * 0.5
		local filletR = 0.50
		local boxZ = 2.34
		local boxL = 9.72
		roofTopY = 6.72
		local coreBottomY = 2.66
		local coreTopY = roofTopY - filletR

		local boxCore = spawnPropPart(
			"CargoBoxCore",
			Vector3.new(bodyW, coreTopY - coreBottomY, boxL),
			CFrame.new(0, (coreBottomY + coreTopY) * 0.5, boxZ)
		)
		applyClearcoatFinish(boxCore, mainCol, "Gloss")

		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local rf = spawnPropPart(
				"RoofFillet" .. sideTag,
				Vector3.new(boxL - 0.04, filletR * 2, filletR * 2),
				CFrame.new(sx * (halfW - filletR), roofTopY - filletR, boxZ) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			applyClearcoatFinish(rf, mainCol, "Gloss")
		end

		local roofCap = spawnPropPart(
			"BoxRoofCrown",
			Vector3.new((halfW - filletR) * 2, filletR + 0.04, boxL - 0.04),
			CFrame.new(0, roofTopY - (filletR + 0.04) * 0.5, boxZ)
		)
		applyClearcoatFinish(roofCap, mainCol, "Gloss")

		local band = spawnPropPart("LiveryBelt", Vector3.new(bodyW + 0.08, 0.58, boxL + 0.06), CFrame.new(0, 4.10, boxZ))
		applyClearcoatFinish(band, accentCol, "Gloss")

		if isFood then
			-- Gourmet serving hatch, brushed stainless counter, angled fabric awning & roof exhaust pod
			local win = spawnPropPart("ServingWindow", Vector3.new(0.16, 1.54, 4.60), CFrame.new(halfW + 0.02, 4.92, boxZ))
			applyFasciaRecessLifted(win)
			local counter = spawnPropPart("ServingCounter", Vector3.new(0.92, 0.18, 4.86), CFrame.new(halfW + 0.44, 4.08, boxZ))
			Palette.applyChrome(counter)
			local awning = spawnPropPart(
				"ServingAwning",
				Vector3.new(1.56, 0.14, 5.10),
				CFrame.new(halfW + 0.72, 5.84, boxZ) * CFrame.Angles(0, 0, math.rad(-18))
			)
			Palette.applyAwning(awning, Color3.fromRGB(168, 44, 38))
			local vent = spawnPropPart("RoofExhaustPod", Vector3.new(2.10, 0.48, 2.50), CFrame.new(0, roofTopY + 0.24, boxZ + 0.8))
			Palette.applyWetMetal(vent)
		else
			-- Recessed rear roll-up cargo shutter
			local shutter = spawnPropPart("RearShutterDoor", Vector3.new(bodyW - 1.04, 3.16, 0.16), CFrame.new(0, 4.62, boxZ + boxL * 0.5 + 0.03))
			Palette.applyWetMetal(shutter)
		end

		local fb = spawnPropPart("FrontBumper", Vector3.new(bodyW - 0.04, 0.76, 0.56), CFrame.new(0, 1.56, -bodyL * 0.5 - 0.14))
		applyGunmetalTrim(fb)
		addFrontFasciaDetailing(bodyW, 2.80, 0.72, 2.36, -bodyL * 0.5, 2.40, 1.12, 0.40, false)
		local rb = spawnPropPart("RearBumperStep", Vector3.new(bodyW, 0.58, 0.60), CFrame.new(0, 1.44, bodyL * 0.5 + 0.16))
		Palette.applyDiamondPlate(rb)
		addSplitTaillights(bodyW, 2.86, 0.96, 0.52, boxZ + boxL * 0.5)

		addGroundedWheelsAndWells(bodyW, -4.75, 4.45, wheelR, 6)

	elseif canonical == "CityBus" then
		mappedArchetype = "SemiTruck"
		wheelR = 1.42
		bodyCenterY = 2.18
		local bodyW = 7.40
		local bodyL = 25.20
		local busBlue = customColor or Color3.fromRGB(36, 94, 172)
		local busSilver = Color3.fromRGB(214, 222, 232)

		body = spawnPropPart("Body", Vector3.new(bodyW, 2.26, bodyL), CFrame.new(0, bodyCenterY, 0), nil, true)
		applyClearcoatFinish(body, busSilver, "Metallic")

		local belt = spawnPropPart("TransitStripe", Vector3.new(bodyW + 0.08, 0.86, bodyL - 0.20), CFrame.new(0, 3.36, 0))
		applyClearcoatFinish(belt, busBlue, "Gloss")

		-- Panoramic raked windshield & inward-tapered upper passenger window bands with pillar mullions
		local ws = spawnPropWedge("Windshield", Vector3.new(bodyW - 0.46, 2.56, 1.42), CFrame.new(0, 5.06, -bodyL * 0.5 + 0.56))
		applyStreetGlass(ws)

		local tumble = math.rad(7)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local wb = spawnPropPart(
				"WindowBand" .. sideTag,
				Vector3.new(0.18, 2.16, bodyL - 2.60),
				CFrame.new(sx * (bodyW * 0.5 - 0.14), 4.94, 0.35) * CFrame.Angles(0, 0, sx * tumble)
			)
			applyStreetGlass(wb)

			-- Cantilevered transit side mirrors
			local mir = spawnPropPart(
				"SideMirror" .. sideTag,
				Vector3.new(0.56, 0.72, 0.28),
				CFrame.new(sx * (bodyW * 0.5 + 0.30), 4.30, -bodyL * 0.5 + 0.42) * CFrame.Angles(0, sx * math.rad(-14), 0)
			)
			applyGunmetalTrim(mir)
			local mirGlass = spawnPropPart(
				"SideMirrorGlass" .. sideTag,
				Vector3.new(0.38, 0.58, 0.05),
				CFrame.new(sx * (bodyW * 0.5 + 0.32), 4.30, -bodyL * 0.5 + 0.58) * CFrame.Angles(0, sx * math.rad(-14), 0)
			)
			Palette.applyChrome(mirGlass)
			mirGlass.Reflectance = 0.44
		end

		for mIdx, mz in ipairs({ -5.2, 0.4, 5.8 }) do
			local mullion = spawnPropPart("WindowMullion_" .. tostring(mIdx), Vector3.new(bodyW - 0.06, 2.22, 0.38), CFrame.new(0, 4.94, mz))
			applyGunmetalTrim(mullion)
		end

		local rearBulkhead = spawnPropPart("RearCap", Vector3.new(bodyW - 0.26, 2.68, 1.24), CFrame.new(0, 4.96, bodyL * 0.5 - 0.62))
		applyClearcoatFinish(rearBulkhead, busSilver, "Metallic")

		-- Rounded longitudinal roof-edge fillets + roof crown + HVAC pod (never a flat box coach)
		local halfW = bodyW * 0.5 - 0.12
		local filletR = 0.54
		roofTopY = 6.96
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local rf = spawnPropPart(
				"RoofFillet" .. sideTag,
				Vector3.new(bodyL - 0.60, filletR * 2, filletR * 2),
				CFrame.new(sx * (halfW - filletR), roofTopY - filletR, 0.10) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			applyClearcoatFinish(rf, busSilver, "Metallic")
		end

		local roofCap = spawnPropPart(
			"BusRoofCrown",
			Vector3.new((halfW - filletR) * 2, filletR + 0.16, bodyL - 0.56),
			CFrame.new(0, roofTopY - (filletR + 0.16) * 0.5, 0.10)
		)
		applyClearcoatFinish(roofCap, busSilver, "Metallic")

		local hvac = spawnPropPart("HvacPod", Vector3.new(4.20, 0.52, 6.80), CFrame.new(0, roofTopY + 0.26, -1.20))
		Palette.applyWetMetal(hvac)

		local destHousing = spawnPropPart("RouteDisplayHousing", Vector3.new(4.68, 0.68, 0.24), CFrame.new(0, 6.38, -bodyL * 0.5 + 0.24))
		applyFasciaRecessLifted(destHousing)
		local dest = spawnPropPart("RouteDisplay", Vector3.new(4.40, 0.46, 0.20), CFrame.new(0, 6.38, -bodyL * 0.5 + 0.18))
		Palette.applyAmberSignal(dest)

		-- Right-side folding passenger door named "BusDoorR" for TrafficAndNPCAIService compatibility
		local doorR = spawnPropPart("BusDoorR", Vector3.new(0.16, 3.85, 2.45), CFrame.new(bodyW * 0.5 + 0.03, 3.56, -7.85))
		applyStreetGlass(doorR)

		local fb = spawnPropPart("FrontBumper", Vector3.new(bodyW + 0.08, 0.84, 0.62), CFrame.new(0, 1.56, -bodyL * 0.5 - 0.18))
		applyGunmetalTrim(fb)
		addFrontFasciaDetailing(bodyW, 3.30, 0.72, 2.28, -bodyL * 0.5, 2.34, 1.32, 0.42, false)
		local rb = spawnPropPart("RearBumper", Vector3.new(bodyW + 0.08, 0.82, 0.58), CFrame.new(0, 1.58, bodyL * 0.5 + 0.18))
		applyGunmetalTrim(rb)
		addSplitTaillights(bodyW, 2.74, 1.18, 0.56, bodyL * 0.5)

		addGroundedWheelsAndWells(bodyW, -7.45, 7.35, wheelR, 6)

	elseif canonical == "FireEngine" then
		mappedArchetype = "SemiTruck"
		wheelR = 1.44
		bodyCenterY = 2.20
		local bodyW = 7.06
		local bodyL = 21.40
		local fireRed = customColor or Color3.fromRGB(192, 34, 38)

		body = spawnPropPart("Body", Vector3.new(bodyW - 0.14, 1.82, bodyL), CFrame.new(0, bodyCenterY, 0), nil, true)
		applyClearcoatFinish(body, fireRed, "Gloss")

		-- Forward crew cab with raked windshield, angled side glass & rounded roof fillets
		local cabL = 6.60
		local cabZ = -bodyL * 0.5 + cabL * 0.5 + 0.35
		local halfW = bodyW * 0.5
		local filletR = 0.46
		roofTopY = 6.84

		local cabCore = spawnPropPart("CrewCabCore", Vector3.new(bodyW, (roofTopY - filletR) - 3.00, cabL), CFrame.new(0, ((roofTopY - filletR) + 3.00) * 0.5, cabZ))
		applyClearcoatFinish(cabCore, fireRed, "Gloss")

		local ws = spawnPropWedge("Windshield", Vector3.new(bodyW - 0.62, 1.96, 1.12), CFrame.new(0, 5.14, -bodyL * 0.5 + 0.34))
		applyStreetGlass(ws)

		local cabGlass = spawnPropPart("CrewSideGlass", Vector3.new(bodyW + 0.06, 1.46, 3.80), CFrame.new(0, 5.16, cabZ + 0.35))
		applyStreetGlass(cabGlass)

		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local rf = spawnPropPart(
				"CabRoofFillet" .. sideTag,
				Vector3.new(cabL - 0.08, filletR * 2, filletR * 2),
				CFrame.new(sx * (halfW - filletR), roofTopY - filletR, cabZ) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			applyClearcoatFinish(rf, Color3.fromRGB(232, 236, 242), "Gloss")

			local mir = spawnPropPart(
				"SideMirror" .. sideTag,
				Vector3.new(0.48, 0.72, 0.24),
				CFrame.new(sx * (halfW + 0.28), 4.72, -bodyL * 0.5 + 1.05) * CFrame.Angles(0, sx * math.rad(-14), 0)
			)
			applyGunmetalTrim(mir)
		end

		local cabRoof = spawnPropPart(
			"CabRoofCrown",
			Vector3.new((halfW - filletR) * 2, filletR + 0.06, cabL - 0.08),
			CFrame.new(0, roofTopY - (filletR + 0.06) * 0.5, cabZ)
		)
		applyClearcoatFinish(cabRoof, Color3.fromRGB(232, 236, 242), "Gloss")

		-- Chrome grille, pump house, DiamondPlate equipment lockers & elevated aerial ladder
		local grille = spawnPropPart("ChromeGrille", Vector3.new(4.20, 1.46, 0.22), CFrame.new(0, 3.42, -bodyL * 0.5 - 0.02))
		Palette.applyChrome(grille)

		local pump = spawnPropPart("PumpManifold", Vector3.new(bodyW - 0.34, 2.74, 2.45), CFrame.new(0, 4.38, -2.35))
		applyGunmetalTrim(pump)

		local lockers = spawnPropPart("EquipmentLockers", Vector3.new(bodyW, 2.96, 10.60), CFrame.new(0, 4.52, 4.55))
		applyClearcoatFinish(lockers, fireRed, "Gloss")

		local rollDoors = spawnPropPart("LockerRollShutters", Vector3.new(bodyW + 0.08, 2.12, 8.80), CFrame.new(0, 4.54, 4.65))
		Palette.applyDiamondPlate(rollDoors)

		addEmergencyLightbar(5.40, roofTopY + 0.18, cabZ - 1.6)

		local ladder = spawnPropPart("AerialLadderBoom", Vector3.new(2.15, 0.62, 16.40), CFrame.new(0, roofTopY + 0.44, 2.10))
		Palette.applyChrome(ladder)

		local fb = spawnPropPart("FrontBumper", Vector3.new(bodyW + 0.24, 0.86, 0.88), CFrame.new(0, 1.64, -bodyL * 0.5 - 0.32))
		Palette.applyChrome(fb)
		addFrontFasciaDetailing(bodyW, 3.60, 0.90, 2.66, -bodyL * 0.5, 2.52, 1.18, 0.42, true)
		local rb = spawnPropPart("RearStepBumper", Vector3.new(bodyW + 0.12, 0.62, 0.76), CFrame.new(0, 1.54, bodyL * 0.5 + 0.24))
		Palette.applyDiamondPlate(rb)
		addSplitTaillights(bodyW, 3.12, 1.08, 0.56, bodyL * 0.5)

		addGroundedWheelsAndWells(bodyW, -6.35, 6.15, wheelR, 1)

	elseif canonical == "Mixer" then
		mappedArchetype = "DumpTruck"
		wheelR = 1.44
		bodyCenterY = 2.18
		local bodyW = 7.00
		local bodyL = 19.60
		local mixerOrange = customColor or Color3.fromRGB(214, 128, 34)

		body = spawnPropPart("Body", Vector3.new(bodyW - 0.30, 1.66, bodyL), CFrame.new(0, bodyCenterY, 0), nil, true)
		applyGunmetalTrim(body)

		local hood = spawnPropWedge("HoodSlope", Vector3.new(5.80, 1.02, 2.60), CFrame.new(0, 3.46, -8.10))
		applyClearcoatFinish(hood, mixerOrange, "Gloss")
		local cab = spawnPropPart("CabCore", Vector3.new(6.20, 2.86, 3.60), CFrame.new(0, 4.44, -4.95))
		applyClearcoatFinish(cab, mixerOrange, "Gloss")
		local ws = spawnPropWedge("Windshield", Vector3.new(5.68, 1.72, 1.24), CFrame.new(0, 5.10, -6.96))
		applyStreetGlass(ws)
		local cabGlass = spawnPropPart("SideGlassBand", Vector3.new(6.28, 1.42, 2.40), CFrame.new(0, 5.06, -4.85))
		applyStreetGlass(cabGlass)
		for _, sx in ipairs({ -1, 1 }) do
			local mir = spawnPropPart("SideMirror" .. (if sx < 0 then "L" else "R"), Vector3.new(0.46, 0.64, 0.22), CFrame.new(sx * 3.36, 4.72, -6.20))
			applyGunmetalTrim(mir)
		end

		roofTopY = 7.75
		local drum = spawnPropPart(
			"MixerDrum",
			Vector3.new(10.20, 5.20, 5.20),
			CFrame.new(0, 5.36, 2.85) * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(0, 0, math.rad(13)),
			Enum.PartType.Cylinder
		)
		applyClearcoatFinish(drum, Color3.fromRGB(218, 184, 58), "Metallic")

		local drumRing = spawnPropPart(
			"MixerDrumBand",
			Vector3.new(1.40, 5.38, 5.38),
			CFrame.new(0, 5.36, 2.85) * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(0, 0, math.rad(13)),
			Enum.PartType.Cylinder
		)
		applyClearcoatFinish(drumRing, mixerOrange, "Gloss")

		local chute = spawnPropPart("DischargeChute", Vector3.new(1.50, 1.70, 2.20), CFrame.new(0, 4.78, 8.35))
		Palette.applyWetMetal(chute)

		local fb = spawnPropPart("FrontBumper", Vector3.new(bodyW, 0.84, 0.68), CFrame.new(0, 1.66, -bodyL * 0.5 - 0.20))
		applyGunmetalTrim(fb)
		addFrontFasciaDetailing(bodyW, 2.90, 0.84, 2.54, -bodyL * 0.5, 2.52, 1.12, 0.42, false)
		local rb = spawnPropPart("RearBumper", Vector3.new(bodyW - 0.20, 0.68, 0.58), CFrame.new(0, 1.62, bodyL * 0.5 + 0.16))
		applyGunmetalTrim(rb)
		addSplitTaillights(bodyW, 2.48, 1.02, 0.48, bodyL * 0.5)

		addGroundedWheelsAndWells(bodyW, -5.85, 5.65, wheelR, 6)

	else
		-- Contoured Passenger & Patrol Car Family: "Sedan", "Taxi", "PoliceCruiser", "SUV"
		-- Eliminates 90-degree stacked cabin/trunk boxes via 15.5-deg inward tumblehome, domed RoofCrown,
		-- cylindrical upper haunch fillets, fastback rear glass, and 3-piece wrap-around taillights!
		local isSUV = (canonical == "SUV")
		local isTaxi = (canonical == "Taxi")
		local isPolice = (canonical == "PoliceCruiser")

		mappedArchetype = if isSUV then "SUV" else "Sedan"
		wheelR = if isSUV then 1.24 else 1.10
		local bodyW = if isSUV then 6.18 else 5.68
		local bodyL = if isSUV then 13.40 else 12.60
		local lowerH = if isSUV then 1.56 else 1.38
		bodyCenterY = wheelR + lowerH * 0.5 - 0.20
		local beltY = bodyCenterY + lowerH * 0.5

		local paintCol: Color3
		local finishMode = "Metallic"
		local rimStyleIdx = 1
		if customColor then
			paintCol = customColor
		elseif isTaxi then
			paintCol = Color3.fromRGB(218, 166, 36)
			finishMode = "Gloss"
			rimStyleIdx = 2
		elseif isPolice then
			paintCol = Color3.fromRGB(32, 37, 46)
			finishMode = "Metallic"
			rimStyleIdx = 6
		elseif isSUV then
			paintCol = Color3.fromRGB(54, 72, 88)
			rimStyleIdx = 6
		else
			paintCol = Color3.fromRGB(142, 152, 168)
		end

		body = spawnPropPart("Body", Vector3.new(bodyW, lowerH, bodyL), CFrame.new(0, bodyCenterY, 0), nil, true)
		applyClearcoatFinish(body, paintCol, finishMode)

		-- Longitudinal cylindrical body-shoulder fillets along upper beltline (eliminates sharp rectangular trunk edges!)
		local shoulderR = 0.26
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local hf = spawnPropPart(
				"ShoulderFillet" .. sideTag,
				Vector3.new(bodyL - 0.64, shoulderR * 2, shoulderR * 2),
				CFrame.new(sx * (bodyW * 0.5 - shoulderR), beltY - shoulderR * 0.35, 0) * CFrame.Angles(0, math.rad(90), 0),
				Enum.PartType.Cylinder
			)
			applyClearcoatFinish(hf, paintCol, finishMode)
		end

		-- Sloped hood wedge & sloped fastback rear trunk/tailgate deck
		local hoodLen = if isSUV then 3.35 else 3.55
		local hoodH = if isSUV then 0.38 else 0.32
		local hood = spawnPropWedge(
			"HoodSlope",
			Vector3.new(bodyW - 0.44, hoodH, hoodLen),
			CFrame.new(0, beltY + hoodH * 0.45, -bodyL * 0.5 + hoodLen * 0.5 + 0.14)
		)
		applyClearcoatFinish(hood, paintCol, finishMode)

		local cabinH = if isSUV then 1.48 else 1.26
		local cabinLen = if isSUV then 6.25 else 4.35
		local cabinZ = if isSUV then 0.95 else 0.22
		local wsLen = if isSUV then 1.85 else 1.95
		local rgLen = if isSUV then 1.42 else 1.95

		-- True 15.5-deg inward tumblehome side glass + narrowed 0.75*bodyW roof + domed ellipsoid RoofCrown!
		local tumbleDeg = if isSUV then 14.0 else 16.0
		local tumbleRad = math.rad(tumbleDeg)
		local cabinBaseHalfW = bodyW * 0.46
		local glassInwardX = math.sin(tumbleRad) * (cabinH * 0.5)
		local roofW = math.min(bodyW * 0.75, (cabinBaseHalfW - math.sin(tumbleRad) * cabinH) * 2 + 0.14)

		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local sg = spawnPropPart(
				"SideGlass" .. sideTag,
				Vector3.new(0.14, cabinH / math.cos(tumbleRad), cabinLen),
				CFrame.new(sx * (cabinBaseHalfW - glassInwardX), beltY + cabinH * 0.52, cabinZ)
					* CFrame.Angles(0, 0, sx * tumbleRad)
			)
			applyStreetGlass(sg)

			local mir = spawnPropPart(
				"SideMirror" .. sideTag,
				Vector3.new(0.44, 0.24, 0.30),
				CFrame.new(sx * (bodyW * 0.5 + 0.18), beltY + 0.34, cabinZ - cabinLen * 0.42)
					* CFrame.Angles(0, sx * math.rad(-16), 0)
			)
			applyClearcoatFinish(mir, paintCol, finishMode)
			local mirGlass = spawnPropPart(
				"SideMirrorGlass" .. sideTag,
				Vector3.new(0.30, 0.16, 0.04),
				CFrame.new(sx * (bodyW * 0.5 + 0.19), beltY + 0.34, cabinZ - cabinLen * 0.42 + 0.15)
					* CFrame.Angles(0, sx * math.rad(-16), 0)
			)
			Palette.applyChrome(mirGlass)
			mirGlass.Reflectance = 0.44
		end

		-- B-pillar window divider breaking up continuous side glass strip
		local bPillar = spawnPropPart("BPillar", Vector3.new(cabinBaseHalfW * 2 - glassInwardX * 1.8, cabinH + 0.04, 0.24), CFrame.new(0, beltY + cabinH * 0.52, cabinZ))
		applyGunmetalTrim(bPillar)

		local avgGlassW = (cabinBaseHalfW * 2 + roofW) * 0.5 - 0.08
		local ws = spawnPropWedge(
			"Windshield",
			Vector3.new(avgGlassW, cabinH, wsLen),
			CFrame.new(0, beltY + cabinH * 0.52, cabinZ - cabinLen * 0.5 - wsLen * 0.46)
		)
		applyStreetGlass(ws)

		local rg = spawnPropWedge(
			"RearWindow",
			Vector3.new(avgGlassW - 0.08, cabinH, rgLen),
			CFrame.new(0, beltY + cabinH * 0.52, cabinZ + cabinLen * 0.5 + rgLen * 0.46)
				* CFrame.Angles(0, math.rad(180), 0)
		)
		applyStreetGlass(rg)

		local roofSlabY = beltY + cabinH + 0.06
		local roofCrownH = 0.26
		roofTopY = roofSlabY + roofCrownH * 0.65
		local crown = spawnPropPart(
			"RoofCrown",
			Vector3.new(roofW + 0.08, roofCrownH, cabinLen + 0.36),
			CFrame.new(0, roofSlabY + 0.04, cabinZ)
		)
		applyClearcoatFinish(crown, paintCol, finishMode)
		local crownMesh = Instance.new("SpecialMesh")
		crownMesh.MeshType = Enum.MeshType.Sphere
		crownMesh.Parent = crown

		if not isSUV then
			local trunkLen = math.max(1.35, bodyL * 0.5 - (cabinZ + cabinLen * 0.5 + rgLen * 0.72))
			local trunk = spawnPropWedge(
				"TrunkSlope",
				Vector3.new(bodyW - 0.52, 0.28, trunkLen),
				CFrame.new(0, beltY + 0.14, bodyL * 0.5 - trunkLen * 0.5 - 0.10)
					* CFrame.Angles(0, math.rad(180), 0)
			)
			applyClearcoatFinish(trunk, paintCol, finishMode)
		else
			-- Brushed alloy SUV roof rails
			for _, sx in ipairs({ -1, 1 }) do
				local rail = spawnPropPart(
					"RoofRail" .. (if sx < 0 then "L" else "R"),
					Vector3.new(0.14, 0.16, cabinLen - 0.40),
					CFrame.new(sx * (roofW * 0.46), roofTopY + 0.06, cabinZ)
				)
				Palette.applyChrome(rail)
			end
		end

		if isTaxi then
			local domeBase = spawnPropPart("TaxiDomeMount", Vector3.new(1.74, 0.12, 0.80), CFrame.new(0, roofTopY + 0.04, cabinZ - 0.25))
			applyGunmetalTrim(domeBase)
			local dome = spawnPropPart("TaxiDome", Vector3.new(1.56, 0.34, 0.66), CFrame.new(0, roofTopY + 0.22, cabinZ - 0.25))
			Palette.applyAmberSignal(dome)
			local checker = spawnPropPart("TaxiTrimBand", Vector3.new(bodyW + 0.06, 0.22, 6.20), CFrame.new(0, bodyCenterY + 0.16, 0.10))
			applyGunmetalTrim(checker)
		elseif isPolice then
			local doors = spawnPropPart("PatrolDoorContrast", Vector3.new(bodyW + 0.06, lowerH - 0.18, 4.90), CFrame.new(0, bodyCenterY + 0.04, 0.10))
			applyClearcoatFinish(doors, Color3.fromRGB(232, 236, 242), "Gloss")
			local pushBarL = spawnPropPart("PatrolPushBar", Vector3.new(0.24, 1.06, 0.48), CFrame.new(-0.96, bodyCenterY + 0.04, -bodyL * 0.5 - 0.36))
			applyGunmetalTrim(pushBarL)
			local pushBarR = spawnPropPart("PatrolPushBarR", Vector3.new(0.24, 1.06, 0.48), CFrame.new(0.96, bodyCenterY + 0.04, -bodyL * 0.5 - 0.36))
			applyGunmetalTrim(pushBarR)
			local pushCross = spawnPropPart("PatrolPushBarCross", Vector3.new(2.16, 0.20, 0.22), CFrame.new(0, bodyCenterY + 0.24, -bodyL * 0.5 - 0.52))
			applyGunmetalTrim(pushCross)
			addEmergencyLightbar(roofW * 0.94, roofTopY + 0.16, cabinZ - 0.15)
		end

		-- Sculpted front splitter bumper, recessed grille, split projector headlights, rear diffuser & smoked LED taillights
		local fb = spawnPropPart("FrontBumper", Vector3.new(bodyW + 0.08, 0.54, 0.48), CFrame.new(0, wheelR * 0.78, -bodyL * 0.5 - 0.14))
		applyGunmetalTrim(fb)
		addFrontFasciaDetailing(bodyW, 2.38, 0.44, beltY - 0.28, -bodyL * 0.5, beltY - 0.24, 1.06, 0.30, not isPolice)

		local rb = spawnPropPart("RearBumperDiffuser", Vector3.new(bodyW + 0.08, 0.58, 0.50), CFrame.new(0, wheelR * 0.80, bodyL * 0.5 + 0.14))
		applyGunmetalTrim(rb)
		local plateRecess = spawnPropPart("RearFasciaRecess", Vector3.new(bodyW - 0.46, 0.44, 0.14), CFrame.new(0, beltY - 0.26, bodyL * 0.5 + 0.01))
		applyFasciaRecessLifted(plateRecess)
		addSplitTaillights(bodyW, beltY - 0.22, 1.32, 0.32, bodyL * 0.5)
		local tlBar = spawnPropPart("TaillightCenterBar", Vector3.new(bodyW - 1.60, 0.10, 0.16), CFrame.new(0, beltY - 0.14, bodyL * 0.5 + 0.04))
		Palette.applyTaillight(tlBar)

		local wb = bodyL * 0.31
		addGroundedWheelsAndWells(bodyW, -wb, wb, wheelR, rimStyleIdx)
	end

	model.PrimaryPart = body
	local partCount = 0
	for _, child in ipairs(model:GetChildren()) do
		if child:IsA("BasePart") then
			partCount += 1
			if child ~= body then
				weldParts(body, child)
			end
		end
	end

	model:SetAttribute("StreetPropVehicle", true)
	model:SetAttribute("StreetPropKind", canonical)
	model:SetAttribute("VehicleType", mappedArchetype)
	model:SetAttribute("WheelGroundOffset", bodyCenterY)
	model:SetAttribute("BaseBottomOffset", bodyCenterY)
	model:SetAttribute("RideClearance", bodyCenterY)
	model:SetAttribute("WheelRadius", wheelR)
	model:SetAttribute("RoofTopY", roofTopY - bodyCenterY)
	model:SetAttribute("BodyPartCount", partCount)

	return model
end

function VehicleCatalog.GetBaseSmashTier(vehicleType: string?): number
	local resolved = VehicleCatalog.ResolveArchetypeId(vehicleType)
	if GameConfig and type(GameConfig.GetVehicleSmashTier) == "function" then
		local ok, gcTier = pcall(GameConfig.GetVehicleSmashTier, resolved)
		if ok and type(gcTier) == "number" and gcTier >= 1 then
			if (GameConfig.Vehicles and GameConfig.Vehicles[resolved])
				or (GameConfig.RobuxVehicles and GameConfig.RobuxVehicles[resolved])
			then
				return math.clamp(math.floor(gcTier), 1, 6)
			end
		end
	end
	if GameConfig and GameConfig.RobuxVehicles and type(GameConfig.RobuxVehicles[resolved]) == "table" then
		local rv = GameConfig.RobuxVehicles[resolved]
		local rvTier = tonumber(rv.BaseSmashTier or rv.SmashTier or rv.Tier)
		if rvTier and rvTier >= 1 then
			return math.clamp(math.floor(rvTier), 1, 6)
		end
	end
	local cfg = VehicleCatalog.Archetypes[resolved]
	if cfg and cfg.BaseSmashTier then
		return cfg.BaseSmashTier
	end
	return 1
end

function VehicleCatalog.getDisplayName(vehicleId: string?): string
	if type(vehicleId) ~= "string" or vehicleId == "" then
		return ""
	end
	local direct = VehicleCatalog.Archetypes[vehicleId]
	if direct and direct.DisplayName then
		return direct.DisplayName
	end
	if GameConfig and GameConfig.RobuxVehicles and type(GameConfig.RobuxVehicles[vehicleId]) == "table" then
		local rvName = GameConfig.RobuxVehicles[vehicleId].DisplayName or GameConfig.RobuxVehicles[vehicleId].Name
		if type(rvName) == "string" and rvName ~= "" then
			return rvName
		end
	end
	local resolved = VehicleCatalog.ResolveArchetypeId(vehicleId)
	local cfg = VehicleCatalog.Archetypes[resolved]
	if cfg and cfg.DisplayName and (resolved == vehicleId or vehicleId ~= "Unknown") then
		if GameConfig and (
			(GameConfig.Vehicles and GameConfig.Vehicles[vehicleId])
			or (GameConfig.RobuxVehicles and GameConfig.RobuxVehicles[vehicleId])
		) then
			return cfg.DisplayName
		end
		if resolved ~= "Compact" or string.lower(vehicleId) == "compact" or string.lower(vehicleId) == "starter" then
			return cfg.DisplayName
		end
	end
	return vehicleId
end

function VehicleCatalog.getShortName(vehicleId: string?): string
	if type(vehicleId) ~= "string" or vehicleId == "" then
		return ""
	end
	local direct = VehicleCatalog.Archetypes[vehicleId]
	if direct then
		return direct.ShortDisplayName or direct.DisplayName or vehicleId
	end
	if GameConfig and GameConfig.RobuxVehicles and type(GameConfig.RobuxVehicles[vehicleId]) == "table" then
		local rvShort = GameConfig.RobuxVehicles[vehicleId].ShortName or GameConfig.RobuxVehicles[vehicleId].ShortDisplayName
		if type(rvShort) == "string" and rvShort ~= "" then
			return rvShort
		end
	end
	local resolved = VehicleCatalog.ResolveArchetypeId(vehicleId)
	local cfg = VehicleCatalog.Archetypes[resolved]
	if cfg then
		if GameConfig and (
			(GameConfig.Vehicles and GameConfig.Vehicles[vehicleId])
			or (GameConfig.RobuxVehicles and GameConfig.RobuxVehicles[vehicleId])
		) then
			return cfg.ShortDisplayName or cfg.DisplayName or vehicleId
		end
		if resolved ~= "Compact" or string.lower(vehicleId) == "compact" or string.lower(vehicleId) == "starter" then
			return cfg.ShortDisplayName or cfg.DisplayName or vehicleId
		end
	end
	return vehicleId
end

-- Aliases for broad script compatibility
VehicleCatalog.Build = VehicleCatalog.BuildVehicle
VehicleCatalog.CreateVehicle = VehicleCatalog.BuildVehicle

return VehicleCatalog

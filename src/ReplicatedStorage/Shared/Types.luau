--!strict
--[[
	Types.luau
	Shared Luau type definitions for World of Destruction (Ironhaven Edition v1.0).
]]

export type CanonicalVehicleId =
	"Compact"
	| "Sedan"
	| "Muscle"
	| "Rally"
	| "SUV"
	| "Pickup"
	| "Sports"
	| "Van"
	| "MonsterTruck"
	| "SemiTruck"
	| "DumpTruck"
	| "Bulldozer"
	| "WreckerCrane"
	| "ApexLeviathan"

export type RobuxVehicleId =
	"CyberHover"
	| "PhantomBuggy"
	| "GoldenDozer"
	| "AlienMechAPC"
	| "ValkyrieBuggy"
	| "InterceptorAPC"
	| "CryoHalftrack"
	| "RailgunTank"
	| "NebulaHypercar"
	| "OverlordCrawler"

export type ArmorVestId =
	"StarterTacShirt"
	| "LightKevlarVest"
	| "RiotPlateCarrier"
	| "HazmatBioVest"
	| "ShockTrooperRig"
	| "ExoShieldHarness"
	| "CryoReactiveArmor"
	| "TitanDefenderSuit"
	| "QuantumAegisRig"
	| "ApexCommanderExo"

export type VehicleClass =
	CanonicalVehicleId
	| RobuxVehicleId
	| "Tank" -- legacy alias of "Bulldozer"

export type DestructibleTierId =
	"Hydrant"
	| "Fence"
	| "StreetLight"
	| "Crate"
	| "Billboard"
	| "BusStop"
	| "GasPump"
	| "Kiosk"

export type UpgradeTrackId =
	"Engine"
	| "Turbo"
	| "Armor"
	| "Plow"
	| "Nitro"
	| "Tires"
	| "BountyMagnet"
	| "Rollcage"
	| "ExoShield"
	| "WeaponOverclock"
	| "RoofTurretCore"
	| "CoreExtractor"
	| "VestPlating"
	| "DashThrusters"
	| "WeakpointOptics"
	| "ReloadServos"
	| "CashMagnet" -- legacy alias of "BountyMagnet"

export type GadgetSlot =
	"Active"
	| "Passive"

export type GadgetId =
	"ShockwaveSlam"
	| "EMPJammer"
	| "RamJet"
	| "LootMagnetPulse"
	| "ChainDetonator"
	| "SpikedDozerBlade"

export type GadgetConfig = {
	Id: GadgetId | string,
	Order: number,
	Slot: GadgetSlot,
	Keybind: string?,
	Name: string,
	DisplayName: string,
	ShortName: string,
	Price: number,
	Cooldown: number?,
	Duration: number?,
	Radius: number?,
	BoostImpulse: number?,
	CritChanceBonus: number?,
	MagnetRadius: number?,
	BlastRadius: number?,
	BlastDamage: number?,
	StructureDamageBonus: number?,
	Description: string,
	Color: Color3,
}

export type PoliceUnitType =
	"Cruiser"
	| "Interceptor"
	| "SWATVan"
	| "Enforcer"

export type DistrictId =
	"CentralPlaza"
	| "NeonArcade"
	| "ScrapyardFoundry"
	| "GoldVaultRow"
	| "TechDome"
	| "FrostpeakPark"
	| "NorthridgeQuarry"
	| "DeepwaterHarbor"
	| "Plaza"
	| "Downtown"
	| "Suburbs"
	| "Industrial"
	| "Park"

export type FinishId =
	"Metallic"
	| "Gloss"
	| "MatteArmor"
	| "NeonTrim"

export type PaintOption = {
	Index: number,
	Id: string,
	Name: string,
	Color: Color3,
	Price: number,
}

export type FinishOption = {
	Index: number,
	Id: string,
	Name: string,
	Price: number,
	Material: Enum.Material,
	Reflectance: number,
}

export type RimOption = {
	Index: number,
	Id: string,
	Name: string,
	Color: Color3,
	Material: Enum.Material,
	Price: number,
}

export type UnderglowOption = {
	Index: number,
	Id: string,
	Name: string,
	Color: Color3,
	Enabled: boolean,
	Price: number,
}

export type SmashTierVisualConfig = {
	Tier: number,
	Id: string,
	Name: string,
	ColorName: string,
	ShortLabel: string,
	TargetHint: string,
	Color: Color3,
	GlowColor: Color3,
	Pips: number,
}

export type DistrictStageConfig = {
	Stage: number,
	Order: number,
	Id: string,
	DistrictId: string,
	Title: string,
	ShortTitle: string,
	LandmarkName: string,
	MapPinLabel: string,
	Theme: string,
	ObjectiveVerb: string,
	RecommendedTier: number,
	RequiredTier: number,
	Goal: number,
	Reward: number,
	RewardCash: number,
	RewardXP: number,
	Position: Vector3,
	BeaconPos: Vector3?,
	Radius: number?,
	TeleportPos: Vector3,
	TeleportLookAt: Vector3,
	Color: Color3,
}

export type VehicleConfigData = {
	Id: VehicleClass,
	Class: VehicleClass,
	Name: string,
	DisplayName: string,
	ShortName: string,
	Tagline: string,
	Description: string,
	Order: number,
	Tier: number,
	SmashTier: number,
	BaseSmashTier: number,
	Cost: number,
	Price: number,
	UnlockCost: number,
	TopSpeed: number,
	MaxSpeed: number,
	ReverseSpeed: number,
	Acceleration: number,
	Accel: number,
	Braking: number,
	BrakeForce: number,
	TurnSpeed: number,
	SteerSpeed: number,
	Handling: number,
	DriftFactor: number,
	Grip: number,
	Mass: number,
	Weight: number,
	MaxHealth: number,
	Health: number,
	Armor: number,
	DamageMultiplier: number,
	SmashPower: number,
	RamDamage: number,
	NitroMultiplier: number,
	BoostMultiplier: number,
	NitroDuration: number,
	BoostDuration: number,
	NitroCooldown: number,
	BoostCooldown: number,
	Size: Vector3,
	WheelRadius: number,
	WheelWidth: number,
	SuspensionHeight: number,
	PrimaryColor: Color3,
	Color: Color3,
	SecondaryColor: Color3,
	AccentColor: Color3,
	IsRobuxExotic: boolean?,
	IsSpecialVehicle: boolean?,
	Currency: string?,
	CoreCost: number?,
	MilestoneLevel: number?,
	StoryArcUnlock: string?,
	GamePassKey: string?,
	RobuxPrice: number?,
	ProductKey: string?,
	MeshTemplate: string?,
	ExoticPerk: string?,
	BuildArchetypeFallback: string?,
}

export type ArmorVestConfig = {
	Id: ArmorVestId | string,
	Order: number,
	Name: string,
	DisplayName: string,
	ShortName: string,
	Tier: number,
	Price: number,
	Cost: number,
	CoreCost: number,
	RobuxPrice: number?,
	GamePassKey: string?,
	MilestoneLevel: number?,
	MeshTemplate: string,
	BonusShield: number,
	DamageReduction: number,
	MoveSpeedBonus: number,
	HazardResist: number,
	OverclockBonus: number,
	RecommendedWave: number,
	PrimaryColor: Color3,
	AccentColor: Color3,
	Description: string,
}

export type SideStoryChapterConfig = {
	Chapter: number,
	Index: number,
	Id: string,
	Title: string,
	District: string,
	ObjectiveText: string,
	Goal: number,
	TargetType: string,
	DialogueIntro: string,
	DialogueComplete: string,
	RewardCash: number,
	RewardCores: number,
	RewardXP: number,
}

export type SideStoryArcConfig = {
	Id: string,
	Order: number,
	Title: string,
	ShortTitle: string,
	Speaker: string,
	SpeakerRole: string,
	District: string,
	PermanentBonusText: string,
	PermanentBonusStat: string?,
	PermanentBonusValue: number?,
	UnlockVehicleId: string?,
	AccentColor: Color3,
	Description: string,
	Chapters: { SideStoryChapterConfig },
}

export type DestructibleConfigData = {
	Id: DestructibleTierId | string,
	Type: DestructibleTierId | string,
	Name: string,
	DisplayName: string,
	Tier: number,
	MaxHealth: number,
	Health: number,
	HP: number,
	MinImpactSpeed: number,
	SmashSpeed: number,
	CashReward: number,
	CoinReward: number,
	Reward: number,
	BaseReward: number,
	Points: number,
	HeatGenerated: number,
	Heat: number,
	VehicleDamage: number,
	CarDamage: number,
	RespawnTime: number,
	DebrisCount: number,
	FragmentCount: number,
	DebrisColor: Color3,
	Color: Color3,
	AccentColor: Color3,
	Material: Enum.Material,
	Size: Vector3,
	Explosive: boolean,
	IsExplosive: boolean,
	ExplosionRadius: number,
	ExplosionDamage: number,
	WaterGeyser: boolean,
}

export type ComboThreshold = {
	MinHits: number,
	Hits: number,
	Chain: number,
	Multiplier: number,
	Label: string,
	Name: string,
	Color: Color3,
}

export type PoliceStarConfig = {
	Star: number,
	Level: number,
	Threshold: number,
	HeatRequired: number,
	Name: string,
	MaxUnits: number,
	SpawnInterval: number,
	UnitTypes: { PoliceUnitType },
	SpeedMultiplier: number,
	Aggression: number,
}

export type PoliceUnitConfig = {
	Id: PoliceUnitType,
	Name: string,
	TopSpeed: number,
	MaxSpeed: number,
	Acceleration: number,
	TurnSpeed: number,
	MaxHealth: number,
	Health: number,
	Mass: number,
	RamDamage: number,
	CashReward: number,
	HeatRelief: number,
	Size: Vector3,
	Color: Color3,
	StripeColor: Color3,
}

export type UpgradeTrackConfig = {
	Id: UpgradeTrackId,
	Category: ("VEHICLE" | "DEFENDER")?,
	Name: string,
	DisplayName: string,
	Description: string,
	HowItHelps: string?,
	StatLabel: string,
	Icon: string,
	MaxLevel: number,
	Costs: { number },
	LevelCosts: { number },
	BonusPerLevel: number,
	FlatBonusPerLevel: number?,
	RangeBonusMetersPerLevel: number?,
	Multipliers: { [number]: number },
	Values: { number },
}

export type UpgradeLevels = {
	Engine: number,
	Turbo: number?,
	Armor: number,
	Plow: number,
	Nitro: number,
	Tires: number?,
	BountyMagnet: number?,
	Rollcage: number?,
	ExoShield: number?,
	WeaponOverclock: number?,
	RoofTurretCore: number?,
	CoreExtractor: number?,
	VestPlating: number?,
	DashThrusters: number?,
	WeakpointOptics: number?,
	ReloadServos: number?,
	CashMagnet: number?,
	Magnet: number?,
}

export type PlayerProfileData = {
	Cash: number,
	LifetimeCash: number?,
	Level: number?,
	XP: number?,
	TotalXP: number?,
	TotalDestructions: number,
	BestComboChain: number?,
	PoliceWrecked: number?,
	CopTakedowns: number?,
	SelectedVehicle: VehicleClass,
	EquippedVehicle: string?,
	OwnedVehicles: { [string]: boolean },
	UnlockedVehicles: { [string]: boolean }?,
	Upgrades: UpgradeLevels,
	UnlockedGadgets: { [string]: boolean }?,
	EquippedActiveGadget: string?,
	EquippedPassiveGadget: string?,
	OwnedWeapons: { [string]: boolean }?,
	EquippedWeapon: string?,
	OwnedArmorVests: { [string]: boolean }?,
	EquippedArmorVest: string?,
	AlienCores: number?,
	VehiclePaintIndex: number?,
	UnlockedPaints: { [number]: boolean }?,
	VehicleFinish: string?,
	UnlockedFinishes: { [string]: boolean }?,
	VehicleRimIndex: number?,
	UnlockedRims: { [number]: boolean }?,
	VehicleUnderglowIndex: number?,
	UnlockedUnderglows: { [number]: boolean }?,
	MainMissionIndex: number?,
	ChampionshipsCompleted: number?,
}

export type ComboStatePayload = {
	Chain: number,
	Hits: number,
	Multiplier: number,
	ComboCash: number,
	TimeRemaining: number,
	Window: number,
	Label: string,
	Completed: boolean?,
	BonusAwarded: number?,
}

export type DamageDealtPayload = {
	ObjectName: string,
	ObjectType: string,
	Damage: number,
	RemainingHealth: number,
	MaxHealth: number,
	Destroyed: boolean,
	CashEarned: number,
	Multiplier: number,
	Position: Vector3,
	Explosive: boolean?,
}

export type HeatStatePayload = {
	Heat: number,
	MaxHeat: number,
	Stars: number,
	WantedLevel: number,
	ActiveUnits: number,
	BustProgress: number,
	InPursuit: boolean,
	Escaping: boolean?,
}

export type VehicleStatePayload = {
	VehicleClass: VehicleClass,
	VehicleName: string,
	Health: number,
	MaxHealth: number,
	TopSpeed: number,
	NitroDuration: number,
	NitroCooldown: number,
	Model: Model?,
}

export type OverdriveStatePayload = {
	Active: boolean,
	Charge: number,
	MaxCharge: number,
	Remaining: number,
	Duration: number,
	CashMultiplier: number,
}

export type NotificationPayload = {
	Title: string?,
	Message: string,
	Text: string?,
	Category: ("Info" | "Success" | "Warning" | "Danger" | "Reward" | "Police" | "Combo" | "Overdrive" | "Gadget")?,
	Color: Color3?,
	Duration: number?,
}

local Types = {}

return Types

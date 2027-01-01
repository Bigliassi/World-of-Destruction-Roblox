--!strict
-- High-polish configuration for World of Destruction: Alien City Defense (Cloud Version 21).
--   - Zero Aim Assist: Pure crosshair precision with exact per-limb Headshots (3.0x - 3.5x base + Weapon Max Mastery + Watchtower Crit!)
--   - 9 Blasters with 10-Level Per-Weapon Upgrades + Max-Level Weapon Mastery Bonus!
--   - High-Impact Grenades (620 / 920 / 1,450+ base blast damage + cluster scaling)
--   - 8 Human-Engineered Urban Military Stronghold Tracks (106 Total Levels!) with Max-Level Base Mastery Bonuses!
--   - Godzilla-Sized 65-Stud Colossal Overlord Titan Milestone Waves (Waves 10, 15, 20, 25+!)

local Config = {}

export type RarityId = "COMMON" | "RARE" | "EPIC" | "GODLY"
export type ItemCategory = "Weapon" | "Armor" | "Grenade"
export type AttackDirection = "North" | "South" | "East" | "West"
export type DifficultyId = "Easy" | "Medium" | "Hard"

export type DifficultyDef = {
	Id: DifficultyId,
	Name: string,
	ShortLabel: string,
	RewardTag: string,
	Summary: string,
	Color: Color3,
	HpMult: number,
	LinearHpPerWave: number,
	ExpHpBase: number,
	BossHpMult: number,
	DmgMult: number,
	WallDmgMult: number,
	SpeedOffset: number,
	ThiefSpeedMult: number,
	CountMult: number,
	MaxAliveMult: number,
	SpawnGapMult: number,
	KillCoinMult: number,
	ClearCoinMult: number,
	XpMult: number,
	DisplayRewardMult: number,
	Flank3Wave: number,
	Siege360Wave: number,
	VanguardStartWave: number,
	SpitterStartWave: number,
	TwinBossWave: number,
}

export type ZombieArchetype = {
	Id: string,
	DisplayName: string,
	MaxHealth: number,
	WalkSpeed: number,
	ThiefCarrySpeed: number,
	AttackRange: number,
	AttackHitRange: number,
	AttackDamage: number,
	WallDamage: number,
	RangedDamage: number,
	RangedCooldown: number,
	AttackWindup: number,
	AttackCooldown: number,
	Coins: number,
	XP: number,
	IsBoss: boolean,
	IsColossus: boolean?,
	RootHeightOffset: number?,
	AcidSplash: boolean,
	CanStealCrystal: boolean,
}

export type SegmentedStats = {
	Armor: number,
	Power: number,
	FireRate: number,
	Speed: number,
}

export type WeaponDef = {
	Id: string,
	Name: string,
	CategoryTag: string,
	Rarity: RarityId,
	Tagline: string,
	CostCoins: number,
	RobuxOnly: boolean?,
	GamePassId: number?,
	PriceRobux: number?,
	BaseDamage: number,
	Pellets: number?,
	BaseRateOfFire: number,
	BaseMagSize: number,
	BaseReloadTime: number,
	HeadshotMultiplier: number,
	UpgradeBaseCost: number,
	MaxBonusSummary: string,
	Stats: SegmentedStats,
}

export type ArmorDef = {
	Id: string,
	Name: string,
	Rarity: RarityId,
	CashMultiplier: number,
	Tagline: string,
	CostCoins: number,
	RobuxOnly: boolean?,
	GamePassId: number?,
	PriceRobux: number?,
	BonusHealth: number,
	WalkSpeedBonus: number,
	Stats: SegmentedStats,
}

export type GrenadeDef = {
	Id: string,
	Name: string,
	Rarity: RarityId,
	Tagline: string,
	CostCoins: number,
	Damage: number,
	Radius: number,
	Cooldown: number,
	SlowPct: number,
	SlowDuration: number,
	ClusterCount: number,
	Stats: SegmentedStats,
}

export type UpgradeTrackDef = {
	Id: string,
	Name: string,
	ShortLabel: string,
	Color: Color3,
	MaxLevel: number,
	Costs: { number },
	PerLevelLabel: string,
}

export type ShelterTrackDef = {
	Id: string,
	Name: string,
	IconTag: string,
	PreviewAsset: string,
	Color: Color3,
	StartLevel: number,
	MaxLevel: number,
	BaseCost: number,
	CostGrowth: number,
	Summary: string,
	MaxBonusLabel: string,
}

export type CrateDropDef = {
	Kind: ItemCategory,
	ItemId: string,
	Name: string,
	Rarity: RarityId,
	Weight: number,
	OddsLabel: string,
	DuplicateCash: number,
}

export type RewardCardDef = {
	Index: number,
	Title: string,
	Subtitle: string,
	RequiredStage: number,
	CashReward: number,
	CrateReward: number,
	IsGrandPrize: boolean,
}

export type CashPackDef = {
	Id: string,
	Name: string,
	CashAmount: number,
	BonusTag: string?,
	ProductId: number,
	PriceRobux: number,
}

export type PremiumCardDef = {
	Id: string,
	Name: string,
	Rarity: RarityId,
	MultiplierTag: string,
	PreviewKind: ItemCategory,
	PreviewId: string,
	GamePassId: number,
	PriceRobux: number,
	Stats: SegmentedStats,
}

Config.RarityColors = {
	COMMON = Color3.fromRGB(132, 144, 158),
	RARE = Color3.fromRGB(58, 158, 228),
	EPIC = Color3.fromRGB(168, 96, 232),
	GODLY = Color3.fromRGB(232, 82, 76),
} :: { [string]: Color3 }

-- Verified Working 3D Spatial Audio Asset IDs (AudioPlayer + Wire + AudioEmitter)
Config.Audio = {
	AlienSpawnPortal = "rbxassetid://91087614165291",
	AlienSpawnAlt = "rbxassetid://8128419929",
	BossSpawnRoar = "rbxassetid://83687893330306",
	BossGroundSlam = "rbxassetid://91288569991875",
	AlienDeathScreech = "rbxassetid://110168641735078",
	AlienCoreExplosion = "rbxassetid://138533090376585",
	HeadshotElectricPop = "rbxassetid://98753363372264",
	TurretPlasmaShot = "rbxassetid://93253367266274",
	DronePlasmaBolt = "rbxassetid://17682714653",
	StrongholdPowerUp = "rbxassetid://140155177473232",
}

-- Leo's Plaza 360° Human-Engineered Stronghold Coordinates
Config.Fortress = {
	CenterX = 284.0,
	CenterZ = 198.0,
	GroundY = 1.76,
	DeckY = 10.20,
	SniperDeckY = 14.80,
	WallHalfSpan = 25.0,
	VaultGrabRadius = 6.8,
	CrystalEscapeRadius = 68.0,
	MoatInnerRadius = 25.6,
	MoatOuterBase = 31.5,
	MaxVaultCrystals = 8,
	TotalMaxLevels = 106,
	SecondChanceProductId = 3752829129,
	SecondChanceRobux = 49,
}

Config.AlienDefaults = {
	AggroRange = 380,
	DirectChaseRange = 160,
	RepathInterval = 0.50,
	HitReactCooldown = 0.35,
	CorpseTime = 1.6,
	FadeTime = 0.5,
}

-- 6 Alien Invader Species (including the 65-stud Godzilla-Scale ColossusOverlord Titan!)
Config.Zombies = {
	WalkerZombie = {
		Id = "WalkerZombie",
		DisplayName = "Alien Drone",
		MaxHealth = 88,
		WalkSpeed = 9.2,
		ThiefCarrySpeed = 7.6,
		AttackRange = 5.4,
		AttackHitRange = 6.8,
		AttackDamage = 10,
		WallDamage = 16,
		RangedDamage = 0,
		RangedCooldown = 99,
		AttackWindup = 0.36,
		AttackCooldown = 1.42,
		Coins = 38,
		XP = 24,
		IsBoss = false,
		IsColossus = false,
		RootHeightOffset = 3.1,
		AcidSplash = false,
		CanStealCrystal = true,
	},
	RunnerZombie = {
		Id = "RunnerZombie",
		DisplayName = "Raptor Thief",
		MaxHealth = 135,
		WalkSpeed = 14.4,
		ThiefCarrySpeed = 10.6,
		AttackRange = 5.4,
		AttackHitRange = 6.8,
		AttackDamage = 13,
		WallDamage = 20,
		RangedDamage = 0,
		RangedCooldown = 99,
		AttackWindup = 0.27,
		AttackCooldown = 1.12,
		Coins = 56,
		XP = 36,
		IsBoss = false,
		IsColossus = false,
		RootHeightOffset = 3.2,
		AcidSplash = false,
		CanStealCrystal = true,
	},
	ArmoredZombie = {
		Id = "ArmoredZombie",
		DisplayName = "Alien Vanguard",
		MaxHealth = 420,
		WalkSpeed = 8.4,
		ThiefCarrySpeed = 6.8,
		AttackRange = 6.2,
		AttackHitRange = 7.8,
		AttackDamage = 22,
		WallDamage = 42,
		RangedDamage = 0,
		RangedCooldown = 99,
		AttackWindup = 0.44,
		AttackCooldown = 1.50,
		Coins = 110,
		XP = 64,
		IsBoss = false,
		IsColossus = false,
		RootHeightOffset = 3.2,
		AcidSplash = false,
		CanStealCrystal = true,
	},
	ToxicZombie = {
		Id = "ToxicZombie",
		DisplayName = "Venom Spitter",
		MaxHealth = 265,
		WalkSpeed = 9.8,
		ThiefCarrySpeed = 8.0,
		AttackRange = 5.8,
		AttackHitRange = 7.4,
		AttackDamage = 16,
		WallDamage = 26,
		RangedDamage = 12,
		RangedCooldown = 4.2,
		AttackWindup = 0.35,
		AttackCooldown = 1.40,
		Coins = 95,
		XP = 56,
		IsBoss = false,
		IsColossus = false,
		RootHeightOffset = 3.1,
		AcidSplash = true,
		CanStealCrystal = true,
	},
	MutantBoss = {
		Id = "MutantBoss",
		DisplayName = "ALIEN OVERLORD",
		MaxHealth = 2650,
		WalkSpeed = 9.2,
		ThiefCarrySpeed = 7.2,
		AttackRange = 8.4,
		AttackHitRange = 10.8,
		AttackDamage = 32,
		WallDamage = 88,
		RangedDamage = 20,
		RangedCooldown = 3.8,
		AttackWindup = 0.46,
		AttackCooldown = 1.75,
		Coins = 720,
		XP = 360,
		IsBoss = true,
		IsColossus = false,
		RootHeightOffset = 5.8,
		AcidSplash = false,
		CanStealCrystal = true,
	},
	ColossusOverlord = {
		Id = "ColossusOverlord",
		DisplayName = "COLOSSAL OVERLORD TITAN",
		MaxHealth = 7200,
		WalkSpeed = 7.4,
		ThiefCarrySpeed = 5.8,
		AttackRange = 22.5,
		AttackHitRange = 27.5,
		AttackDamage = 46,
		WallDamage = 148,
		RangedDamage = 26,
		RangedCooldown = 4.6,
		AttackWindup = 0.64,
		AttackCooldown = 2.25,
		Coins = 1950,
		XP = 900,
		IsBoss = true,
		IsColossus = true,
		RootHeightOffset = 49.0,
		AcidSplash = false,
		CanStealCrystal = false,
	},
} :: { [string]: ZombieArchetype }

Config.Aliens = Config.Zombies

-- ============================================================================
-- 3 TUNED DIFFICULTY MODES (EASY IS ALWAYS DEFAULT!)
-- ============================================================================
Config.DefaultDifficulty = "Easy" :: DifficultyId
Config.DifficultyOrder = { "Easy", "Medium", "Hard" } :: { DifficultyId }

Config.Difficulties = {
	Easy = {
		Id = "Easy",
		Name = "EASY",
		ShortLabel = "EASY",
		RewardTag = "1.0x $ & XP",
		Summary = "Default: Gentle start, steady progression ramp",
		Color = Color3.fromRGB(76, 214, 98),
		HpMult = 0.76,
		LinearHpPerWave = 0.18,
		ExpHpBase = 1.072,
		BossHpMult = 0.85,
		DmgMult = 0.72,
		WallDmgMult = 0.72,
		SpeedOffset = -0.8,
		ThiefSpeedMult = 0.86,
		CountMult = 0.76,
		MaxAliveMult = 0.78,
		SpawnGapMult = 1.22,
		KillCoinMult = 0.62,
		ClearCoinMult = 0.72,
		XpMult = 1.00,
		DisplayRewardMult = 1.00,
		Flank3Wave = 3,
		Siege360Wave = 5,
		VanguardStartWave = 4,
		SpitterStartWave = 5,
		TwinBossWave = 20,
	},
	Medium = {
		Id = "Medium",
		Name = "MEDIUM",
		ShortLabel = "MEDIUM",
		RewardTag = "1.35x $ & XP",
		Summary = "Balanced 360 siege +35% Cash & XP",
		Color = Color3.fromRGB(255, 196, 58),
		HpMult = 1.02,
		LinearHpPerWave = 0.21,
		ExpHpBase = 1.088,
		BossHpMult = 0.94,
		DmgMult = 1.00,
		WallDmgMult = 1.00,
		SpeedOffset = 0.0,
		ThiefSpeedMult = 1.00,
		CountMult = 1.00,
		MaxAliveMult = 1.00,
		SpawnGapMult = 1.00,
		KillCoinMult = 0.84,
		ClearCoinMult = 0.97,
		XpMult = 1.35,
		DisplayRewardMult = 1.35,
		Flank3Wave = 2,
		Siege360Wave = 4,
		VanguardStartWave = 3,
		SpitterStartWave = 4,
		TwinBossWave = 15,
	},
	Hard = {
		Id = "Hard",
		Name = "HARD",
		ShortLabel = "HARD",
		RewardTag = "1.85x $ & XP",
		Summary = "Fast 360 hordes & fierce bosses +85% Cash & XP",
		Color = Color3.fromRGB(246, 78, 84),
		HpMult = 1.36,
		LinearHpPerWave = 0.24,
		ExpHpBase = 1.104,
		BossHpMult = 1.02,
		DmgMult = 1.30,
		WallDmgMult = 1.28,
		SpeedOffset = 1.15,
		ThiefSpeedMult = 1.10,
		CountMult = 1.30,
		MaxAliveMult = 1.28,
		SpawnGapMult = 0.82,
		KillCoinMult = 1.15,
		ClearCoinMult = 1.33,
		XpMult = 1.85,
		DisplayRewardMult = 1.85,
		Flank3Wave = 2,
		Siege360Wave = 3,
		VanguardStartWave = 2,
		SpitterStartWave = 3,
		TwinBossWave = 15,
	},
} :: { [string]: DifficultyDef }

function Config.normalizeDifficulty(raw: any): DifficultyId
	if raw == "Medium" then
		return "Medium"
	elseif raw == "Hard" then
		return "Hard"
	end
	return "Easy"
end

function Config.getDifficulty(raw: any): DifficultyDef
	local id = Config.normalizeDifficulty(raw)
	return Config.Difficulties[id] or Config.Difficulties.Easy
end

function Config.getAlienScaleForStage(stage: number, rawDifficulty: any?): (number, number, number, number)
	local s = math.max(1, math.floor(stage))
	local d = Config.getDifficulty(rawDifficulty)
	local easyCatchup = if d.Id == "Easy" then (1.0 + math.min(0.20, math.max(0, s - 3) * 0.022)) else 1.0
	local hpScale = d.HpMult * easyCatchup * (1 + (s - 1) * d.LinearHpPerWave) * math.pow(d.ExpHpBase, math.max(0, s - 2))
	local dmgScale = d.DmgMult * (1 + (s - 1) * 0.13)
	local wallDmgScale = d.WallDmgMult * (1 + (s - 1) * 0.13)
	local spdBonus = d.SpeedOffset + math.min(3.6, math.max(0, s - 1) * 0.22)
	return hpScale, dmgScale, wallDmgScale, spdBonus
end

Config.Player = {
	RespawnTime = 2.5,
	TeamName = "Defenders",
	StartingCoins = 250,
	BaseHealth = 120,
	BaseWalkSpeed = 17.0,
	SprintMultiplier = 1.48,
}

function Config.getPlayerMoveSpeed(vestSpeedBonus: number, isSprinting: boolean): number
	local base = Config.Player.BaseWalkSpeed + vestSpeedBonus
	if isSprinting then
		return math.floor((base * Config.Player.SprintMultiplier) * 10 + 0.5) / 10
	end
	return base
end

Config.Animations = {
	Idle = "rbxassetid://114765919487108",
	Walk = "rbxassetid://137093818603746",
	Attack = "rbxassetid://108622448826675",
	Hit = "rbxassetid://85674196797870",
	Death = "rbxassetid://118842336357426",
}

-- ============================================================================
-- 9 BLASTERS WITH PER-WEAPON 10-LEVEL UPGRADES & MAX-OUT MASTERY BONUSES!
--   - Exact Headshots Only: Base 3.0x - 3.5x Headshot Damage (+0.5x extra at Weapon Lv.10 MAX!)
--   - Each Weapon Level (Lv.1 -> Lv.10): +12% Damage, +5% Fire Rate, +8% Mag Size, -4% Reload Time
--   - Maxing a Weapon (Lv.10 MAX): Unlocks EXTRA +30% Overcharge Damage, +30% Bonus Mag, & +0.5x Headshot Crit!
-- ============================================================================
Config.WeaponMaxLevel = 10

Config.Weapons = {
	{
		Id = "PulsePistol",
		Name = "Pulse Pistol",
		CategoryTag = "SINGLE PISTOL",
		Rarity = "COMMON",
		Tagline = "Precision tactical sidearm (3.0x HS)",
		CostCoins = 0,
		BaseDamage = 22,
		Pellets = 1,
		BaseRateOfFire = 420,
		BaseMagSize = 18,
		BaseReloadTime = 0.95,
		HeadshotMultiplier = 3.0,
		UpgradeBaseCost = 150,
		MaxBonusSummary = "MAX BONUS: +30% Overcharge DMG, +30% Mag & 3.5x Headshot!",
		Stats = { Armor = 5, Power = 4, FireRate = 6, Speed = 10 },
	},
	{
		Id = "DualPistols",
		Name = "Twin Pistols",
		CategoryTag = "DOUBLE PISTOLS",
		Rarity = "COMMON",
		Tagline = "Akimbo left + right dual pistols (3.0x HS)",
		CostCoins = 550,
		BaseDamage = 19,
		Pellets = 1,
		BaseRateOfFire = 720,
		BaseMagSize = 36,
		BaseReloadTime = 1.25,
		HeadshotMultiplier = 3.0,
		UpgradeBaseCost = 220,
		MaxBonusSummary = "MAX BONUS: +30% Akimbo DMG, 81-Rd Drums & 3.5x Headshot!",
		Stats = { Armor = 5, Power = 6, FireRate = 10, Speed = 10 },
	},
	{
		Id = "SubAutoSMG",
		Name = "Stinger SMG",
		CategoryTag = "SUBAUTOMATIC",
		Rarity = "RARE",
		Tagline = "860-RPM subautomatic shredder (3.0x HS)",
		CostCoins = 1250,
		BaseDamage = 18,
		Pellets = 1,
		BaseRateOfFire = 860,
		BaseMagSize = 42,
		BaseReloadTime = 1.15,
		HeadshotMultiplier = 3.0,
		UpgradeBaseCost = 310,
		MaxBonusSummary = "MAX BONUS: +30% Shredder DMG, +30% Mag & 3.5x Headshot!",
		Stats = { Armor = 6, Power = 7, FireRate = 12, Speed = 11 },
	},
	{
		Id = "TacticalShotgun",
		Name = "Pump Shotgun",
		CategoryTag = "SHOTGUN (6x)",
		Rarity = "RARE",
		Tagline = "6-pellet heavy pump breacher (3.0x HS)",
		CostCoins = 2100,
		BaseDamage = 16,
		Pellets = 6,
		BaseRateOfFire = 135,
		BaseMagSize = 8,
		BaseReloadTime = 1.40,
		HeadshotMultiplier = 3.0,
		UpgradeBaseCost = 420,
		MaxBonusSummary = "MAX BONUS: +30% Buckshot DMG, +30% Shells & 3.5x Headshot!",
		Stats = { Armor = 7, Power = 9, FireRate = 5, Speed = 8 },
	},
	{
		Id = "AutoBlaster",
		Name = "Pulse Carbine",
		CategoryTag = "ASSAULT RIFLE",
		Rarity = "RARE",
		Tagline = "Marksman assault carbine (3.2x HS)",
		CostCoins = 3400,
		BaseDamage = 29,
		Pellets = 1,
		BaseRateOfFire = 620,
		BaseMagSize = 32,
		BaseReloadTime = 1.30,
		HeadshotMultiplier = 3.2,
		UpgradeBaseCost = 560,
		MaxBonusSummary = "MAX BONUS: +30% Rifle DMG, +30% Mag & 3.7x Headshot!",
		Stats = { Armor = 8, Power = 9, FireRate = 9, Speed = 9 },
	},
	{
		Id = "BurstBlaster",
		Name = "Cryo Sub-Auto",
		CategoryTag = "SUBAUTOMATIC",
		Rarity = "EPIC",
		Tagline = "840-RPM vector subautomatic (3.2x HS)",
		CostCoins = 5200,
		BaseDamage = 36,
		Pellets = 1,
		BaseRateOfFire = 840,
		BaseMagSize = 40,
		BaseReloadTime = 1.25,
		HeadshotMultiplier = 3.2,
		UpgradeBaseCost = 740,
		MaxBonusSummary = "MAX BONUS: +30% Cryo-Core DMG, +30% Mag & 3.7x Headshot!",
		Stats = { Armor = 9, Power = 11, FireRate = 13, Speed = 11 },
	},
	{
		Id = "PlasmaScattergun",
		Name = "Twin Shotgun",
		CategoryTag = "SHOTGUN (8x)",
		Rarity = "EPIC",
		Tagline = "8-pellet double combat shotgun (3.2x HS)",
		CostCoins = 7600,
		BaseDamage = 24,
		Pellets = 8,
		BaseRateOfFire = 175,
		BaseMagSize = 12,
		BaseReloadTime = 1.50,
		HeadshotMultiplier = 3.2,
		UpgradeBaseCost = 960,
		MaxBonusSummary = "MAX BONUS: +30% Slug DMG, +30% Drum & 3.7x Headshot!",
		Stats = { Armor = 10, Power = 12, FireRate = 7, Speed = 8 },
	},
	{
		Id = "HeavyPulseRifle",
		Name = "Vortex Gatling",
		CategoryTag = "6-BARREL MINIGUN",
		Rarity = "EPIC",
		Tagline = "900-RPM 6-barrel rotary minigun (3.25x HS)",
		CostCoins = 11500,
		BaseDamage = 52,
		Pellets = 1,
		BaseRateOfFire = 900,
		BaseMagSize = 65,
		BaseReloadTime = 1.80,
		HeadshotMultiplier = 3.25,
		UpgradeBaseCost = 1250,
		MaxBonusSummary = "MAX BONUS: +30% Rotary DMG, 145-Rd Belt & 3.75x Headshot!",
		Stats = { Armor = 11, Power = 13, FireRate = 14, Speed = 8 },
	},
	{
		Id = "OmegaDisruptor",
		Name = "Omega Railgun",
		CategoryTag = "ROBUX EXCLUSIVE",
		Rarity = "GODLY",
		Tagline = "Twin-rail singularity cannon (3.5x HS!)",
		CostCoins = 0,
		RobuxOnly = true,
		GamePassId = 2133493837,
		PriceRobux = 399,
		BaseDamage = 82,
		Pellets = 2,
		BaseRateOfFire = 560,
		BaseMagSize = 36,
		BaseReloadTime = 1.35,
		HeadshotMultiplier = 3.5,
		UpgradeBaseCost = 1100,
		MaxBonusSummary = "MAX BONUS: +30% Rail DMG, +30% Cells & 4.0x Headshot!",
		Stats = { Armor = 14, Power = 14, FireRate = 13, Speed = 13 },
	},
} :: { WeaponDef }

function Config.getWeaponUpgradeCost(weaponId: string, currentLevel: number): number
	local wDef = Config.getWeapon(weaponId)
	if not wDef then
		return 999999
	end
	local lv = math.clamp(math.floor(currentLevel), 1, Config.WeaponMaxLevel)
	if lv >= Config.WeaponMaxLevel then
		return 999999
	end
	local raw = wDef.UpgradeBaseCost * math.pow(1.33, lv - 1)
	return math.floor((raw + 5) / 10) * 10
end

function Config.getWeaponComputedStats(
	weaponId: string,
	weaponLevel: number,
	globalPowerLv: number,
	globalRofLv: number,
	commandLv: number,
	towerLv: number
): (number, number, number, number, number, boolean)
	local wDef = Config.getWeapon(weaponId)
	if not wDef then
		return 22, 420, 3.0, 18, 1.0, false
	end
	local wLv = math.clamp(math.floor(weaponLevel or 1), 1, Config.WeaponMaxLevel)
	local isMax = (wLv >= Config.WeaponMaxLevel)
	local bonusSteps = wLv - 1

	local cmdMult, _ = Config.getCommandBonuses(commandLv)
	local hsTowerBonus = Config.getTowerHeadshotBonus(towerLv)

	-- Per-level weapon upgrades + EXTRA Max-Level Mastery jump at Lv.10!
	local weaponDmgMult = (1 + bonusSteps * 0.12) * (if isMax then 1.30 else 1.0)
	local weaponRofMult = (1 + bonusSteps * 0.05) * (if isMax then 1.12 else 1.0)
	local weaponMagMult = (1 + bonusSteps * 0.08) * (if isMax then 1.30 else 1.0)
	local weaponReloadMult = math.clamp((1 - bonusSteps * 0.035) * (if isMax then 0.82 else 1.0), 0.45, 1.0)
	local weaponHsBonus = if isMax then 0.50 else (bonusSteps * 0.02)

	local finalDmg = math.max(1, math.floor(wDef.BaseDamage * weaponDmgMult * (1 + globalPowerLv * 0.22) * cmdMult + 0.5))
	local finalRof = math.max(40, math.floor(wDef.BaseRateOfFire * weaponRofMult * (1 + globalRofLv * 0.14) + 0.5))
	local finalHs = math.floor((wDef.HeadshotMultiplier + weaponHsBonus + hsTowerBonus) * 100 + 0.5) / 100
	local finalMag = math.max(2, math.floor(wDef.BaseMagSize * weaponMagMult + 0.5))
	local finalReload = math.max(0.35, math.floor(wDef.BaseReloadTime * weaponReloadMult * 100 + 0.5) / 100)

	return finalDmg, finalRof, finalHs, finalMag, finalReload, isMax
end

-- 4 Sleek Avatar-Safe 3D Exo-Shield Harnesses (Apex Exo-Core is strictly Robux-Exclusive!)
Config.Armors = {
	{
		Id = "ScoutVest",
		Name = "Recon Belt",
		Rarity = "COMMON",
		CashMultiplier = 1.0,
		Tagline = "Tactical utility belt",
		CostCoins = 0,
		BonusHealth = 0,
		WalkSpeedBonus = 0,
		Stats = { Armor = 5, Power = 5, FireRate = 6, Speed = 8 },
	},
	{
		Id = "RiotVest",
		Name = "Pulse Shield",
		Rarity = "RARE",
		CashMultiplier = 1.3,
		Tagline = "+75 Shield HP & x1.3 Cash",
		CostCoins = 1100,
		BonusHealth = 75,
		WalkSpeedBonus = 0.8,
		Stats = { Armor = 8, Power = 7, FireRate = 8, Speed = 9 },
	},
	{
		Id = "JuggernautVest",
		Name = "Titan Aegis",
		Rarity = "EPIC",
		CashMultiplier = 1.7,
		Tagline = "+175 Shield HP & x1.7 Cash",
		CostCoins = 4200,
		BonusHealth = 175,
		WalkSpeedBonus = 1.4,
		Stats = { Armor = 12, Power = 10, FireRate = 10, Speed = 10 },
	},
	{
		Id = "ExoArmor",
		Name = "Apex Exo-Core",
		Rarity = "GODLY",
		CashMultiplier = 2.5,
		Tagline = "+300 Shield HP & x2.5 Cash",
		CostCoins = 0,
		RobuxOnly = true,
		GamePassId = 2133918623,
		PriceRobux = 449,
		BonusHealth = 300,
		WalkSpeedBonus = 2.4,
		Stats = { Armor = 14, Power = 13, FireRate = 13, Speed = 13 },
	},
} :: { ArmorDef }

-- 3 High-Impact Tactical Grenades (Substantially buffed blast damage & radius!)
Config.Grenades = {
	{
		Id = "FragGrenade",
		Name = "Thermal Frag",
		Rarity = "COMMON",
		Tagline = "Heavy 620-DMG fragmentation charge",
		CostCoins = 0,
		Damage = 620,
		Radius = 18,
		Cooldown = 5.8,
		SlowPct = 0,
		SlowDuration = 0,
		ClusterCount = 0,
		Stats = { Armor = 5, Power = 9, FireRate = 8, Speed = 8 },
	},
	{
		Id = "CryoGrenade",
		Name = "Cryo Canister",
		Rarity = "RARE",
		Tagline = "920-DMG blast + freezes horde 70%",
		CostCoins = 1650,
		Damage = 920,
		Radius = 20,
		Cooldown = 5.2,
		SlowPct = 0.70,
		SlowDuration = 5.2,
		ClusterCount = 0,
		Stats = { Armor = 9, Power = 11, FireRate = 10, Speed = 11 },
	},
	{
		Id = "PlasmaGrenade",
		Name = "Cluster Bomb",
		Rarity = "EPIC",
		Tagline = "1,450-DMG detonation + 4 cluster charges",
		CostCoins = 4600,
		Damage = 1450,
		Radius = 22,
		Cooldown = 4.8,
		SlowPct = 0.35,
		SlowDuration = 3.0,
		ClusterCount = 4,
		Stats = { Armor = 11, Power = 14, FireRate = 12, Speed = 12 },
	},
} :: { GrenadeDef }

-- 4 Permanent Armory Upgrade Tracks (never lost on wipe!)
Config.UpgradeTracks = {
	{
		Id = "BlasterPower",
		Name = "BLASTER",
		ShortLabel = "BLASTER",
		Color = Color3.fromRGB(224, 92, 78),
		MaxLevel = 4,
		Costs = { 180, 460, 1100, 2400 },
		PerLevelLabel = "+22% Damage",
	},
	{
		Id = "RapidFire",
		Name = "FIRE RATE",
		ShortLabel = "FIRE RATE",
		Color = Color3.fromRGB(232, 184, 64),
		MaxLevel = 4,
		Costs = { 180, 460, 1100, 2400 },
		PerLevelLabel = "+14% Fire Rate",
	},
	{
		Id = "DefenderArmor",
		Name = "SHIELD HP",
		ShortLabel = "SHIELD HP",
		Color = Color3.fromRGB(68, 162, 224),
		MaxLevel = 4,
		Costs = { 180, 460, 1100, 2400 },
		PerLevelLabel = "+55 Max HP",
	},
	{
		Id = "ShelterCore",
		Name = "BASE TECH",
		ShortLabel = "BASE TECH",
		Color = Color3.fromRGB(112, 188, 96),
		MaxLevel = 4,
		Costs = { 180, 460, 1100, 2400 },
		PerLevelLabel = "+25% Base Power",
	},
} :: { UpgradeTrackDef }

-- ============================================================================
-- 106 TOTAL LEVELS OF HUMAN-MADE URBAN MILITARY STRONGHOLD UPGRADES (8 TRACKS!)
-- Every track grants a powerful EXTRA MAX-LEVEL MASTERY BONUS when maxed out!
-- ============================================================================
Config.ShelterRepairCost = 150

-- Repairing costs more the more damage there is and the stronger the walls are (min $150).
function Config.getShelterRepairCost(hp: number, maxHp: number, wallLevel: number): number
	local missing = math.clamp(1 - (hp / math.max(1, maxHp)), 0, 1)
	local raw = Config.ShelterRepairCost + missing * (300 + math.max(1, wallLevel) * 200)
	return math.floor((raw + 5) / 10) * 10
end

Config.ShelterTracks = {
	{
		Id = "WallLevel",
		Name = "REINFORCED WALLS",
		IconTag = "WALL",
		PreviewAsset = "ConcreteBarrier",
		Color = Color3.fromRGB(132, 142, 152),
		StartLevel = 1,
		MaxLevel = 15,
		BaseCost = 180,
		CostGrowth = 1.30,
		Summary = "Sandbags -> concrete Jersey barriers -> heavy steel plates & I-beam buttresses",
		MaxBonusLabel = "MAX BONUS: +40% Wall HP & 25% Wall Damage Shield!",
	},
	{
		Id = "TurretLevel",
		Name = "AUTO-TURRETS",
		IconTag = "GUNS",
		PreviewAsset = "SentryTurret",
		Color = Color3.fromRGB(214, 168, 68),
		StartLevel = 0,
		MaxLevel = 15,
		BaseCost = 260,
		CostGrowth = 1.29,
		Summary = "Up to 8 articulated .50-cal & 20mm rotary autocannon emplacements",
		MaxBonusLabel = "MAX BONUS: +45% Autocannon DMG & +25% Fire Speed!",
	},
	{
		Id = "TrapLevel",
		Name = "SPIKE & WIRE TRENCH",
		IconTag = "WIRE",
		PreviewAsset = "ShockMedicPod",
		Color = Color3.fromRGB(118, 168, 104),
		StartLevel = 0,
		MaxLevel = 12,
		BaseCost = 240,
		CostGrowth = 1.32,
		Summary = "360° steel spike grates & electrified barbed-wire perimeter trench",
		MaxBonusLabel = "MAX BONUS: +55% Razor Trench DPS & 70% Heavy Slow!",
	},
	{
		Id = "TowerLevel",
		Name = "WATCHTOWERS",
		IconTag = "TOWR",
		PreviewAsset = "WatchtowerBunker",
		Color = Color3.fromRGB(196, 138, 76),
		StartLevel = 0,
		MaxLevel = 12,
		BaseCost = 310,
		CostGrowth = 1.32,
		Summary = "4 concrete corner pillboxes + walkable 2nd-story Sniper Overlook Deck",
		MaxBonusLabel = "MAX BONUS: +0.55x Extra Squad Headshot Crit!",
	},
	{
		Id = "ShieldLevel",
		Name = "STEEL GATES & ROOF",
		IconTag = "ROOF",
		PreviewAsset = "ForcefieldGate",
		Color = Color3.fromRGB(106, 156, 196),
		StartLevel = 0,
		MaxLevel = 12,
		BaseCost = 330,
		CostGrowth = 1.33,
		Summary = "4 steel courtyard security gates + armored steel-and-glass blast canopy",
		MaxBonusLabel = "MAX BONUS: 85% Acid/Bolt Block & +60% Gate DPS!",
	},
	{
		Id = "DroneLevel",
		Name = "MORTAR & COPTERS",
		IconTag = "AIR",
		PreviewAsset = "RailMortarDrone",
		Color = Color3.fromRGB(198, 98, 88),
		StartLevel = 0,
		MaxLevel = 12,
		BaseCost = 370,
		CostGrowth = 1.33,
		Summary = "Twin artillery mortar pit + patrolling military quad-rotor gunships",
		MaxBonusLabel = "MAX BONUS: +1 Bonus Gunship (5x) & +45% Mortar DMG!",
	},
	{
		Id = "CommandLevel",
		Name = "RADAR & FLOODLIGHTS",
		IconTag = "RADR",
		PreviewAsset = "RadarCommandArray",
		Color = Color3.fromRGB(134, 188, 96),
		StartLevel = 0,
		MaxLevel = 12,
		BaseCost = 290,
		CostGrowth = 1.32,
		Summary = "Military radar array & warm halogen stadium floodlights (+Squad DMG)",
		MaxBonusLabel = "MAX BONUS: +28% Extra Squad Weapon & Grenade DMG!",
	},
	{
		Id = "CoreLevel",
		Name = "POWER GENERATOR",
		IconTag = "GEN",
		PreviewAsset = "PowerCrystal",
		Color = Color3.fromRGB(218, 178, 82),
		StartLevel = 1,
		MaxLevel = 16,
		BaseCost = 270,
		CostGrowth = 1.30,
		Summary = "Steel generator vault protecting 8 Power Crystals + wall repair & medic aura",
		MaxBonusLabel = "MAX BONUS: 2x Wall Auto-Repair & 2x Squad Medic Heal!",
	},
} :: { ShelterTrackDef }

function Config.getShelterTierTitle(trackId: string, level: number): string
	if trackId == "WallLevel" then
		if level >= 15 then
			return "Lv.15 MAX Steel Citadel"
		elseif level <= 3 then
			return string.format("Lv.%d Sandbag Line", level)
		elseif level <= 6 then
			return string.format("Lv.%d Concrete Jersey Wall", level)
		elseif level <= 10 then
			return string.format("Lv.%d Rolled Steel Bastion", level)
		else
			return string.format("Lv.%d Armored Bunker Wall", level)
		end
	elseif trackId == "TurretLevel" then
		if level >= 15 then
			return "Lv.15 MAX 8x C-RAM Guns"
		elseif level == 0 then
			return "No Turrets Built"
		elseif level <= 4 then
			return string.format("Lv.%d (%d Roof Sentries)", level, level)
		elseif level <= 8 then
			return string.format("Lv.%d (%d Active Turrets)", level, level)
		else
			return string.format("Lv.%d 8x Heavy Autocannons", level)
		end
	elseif trackId == "TrapLevel" then
		if level >= 12 then
			return "Lv.12 MAX Razor Trench"
		elseif level == 0 then
			return "No Trench Built"
		elseif level <= 4 then
			return string.format("Lv.%d Steel Spike Grate", level)
		elseif level <= 8 then
			return string.format("Lv.%d Barbed-Wire Trench", level)
		else
			return string.format("Lv.%d High-Volt Wire Grid", level)
		end
	elseif trackId == "TowerLevel" then
		if level >= 12 then
			return "Lv.12 MAX Marksman Tower"
		elseif level == 0 then
			return "No Watchtowers"
		elseif level <= 4 then
			return string.format("Lv.%d (%d Corner Pillboxes)", level, level)
		else
			return string.format("Lv.%d Steel Sniper Deck", level)
		end
	elseif trackId == "ShieldLevel" then
		if level >= 12 then
			return "Lv.12 MAX Blast Canopy"
		elseif level == 0 then
			return "No Security Gates"
		elseif level <= 5 then
			return string.format("Lv.%d 4x Steel Security Gates", level)
		else
			return string.format("Lv.%d Steel & Glass Canopy", level)
		end
	elseif trackId == "DroneLevel" then
		if level >= 12 then
			return "Lv.12 MAX Mortar + 5 Copters"
		elseif level == 0 then
			return "No Mortar / Copters"
		else
			local dCount = math.clamp(math.ceil(level / 3), 1, 4)
			return string.format("Lv.%d Mortar + %d Copters", level, dCount)
		end
	elseif trackId == "CommandLevel" then
		if level >= 12 then
			return "Lv.12 MAX (+76% Squad DMG)"
		elseif level == 0 then
			return "No Radar Array"
		else
			return string.format("Lv.%d (+%d%% Squad DMG)", level, level * 4)
		end
	else
		if level >= 16 then
			return "Lv.16 MAX Overdrive Vault"
		end
		return string.format("Lv.%d Generator Vault", level)
	end
end

function Config.getWallSideMaxHP(wallLevel: number, techLevel: number): number
	local lv = math.clamp(wallLevel, 1, 15)
	local base = math.floor(480 + (lv - 1) * 310 + math.pow(lv - 1, 1.9) * 48)
	local maxBonusMult = if lv >= 15 then 1.40 else 1.0
	return math.floor(base * (1 + techLevel * 0.25) * maxBonusMult + 0.5)
end

function Config.getWallDamageTakenMult(wallLevel: number): number
	return if wallLevel >= 15 then 0.75 else 1.0
end

function Config.getActiveTurretCount(turretLevel: number): number
	if turretLevel <= 0 then
		return 0
	end
	return math.clamp(turretLevel, 1, 8)
end

function Config.getTurretStats(turretLevel: number, techLevel: number): (number, number, number)
	if turretLevel <= 0 then
		return 0, 1.0, 92
	end
	local lv = math.clamp(turretLevel, 1, 15)
	local isMax = (lv >= 15)
	local bonusSteps = math.max(0, lv - 1)
	local baseDmg = 18 + bonusSteps * 8.5
	local dmg = math.floor(baseDmg * (1 + techLevel * 0.25) * (if isMax then 1.45 else 1.0) + 0.5)
	local interval = math.clamp((0.64 - bonusSteps * 0.028) * (if isMax then 0.78 else 1.0), 0.15, 0.64)
	local range = math.min(168, 96 + bonusSteps * 3.6 + (if isMax then 18 else 0))
	return dmg, interval, range
end

function Config.getMoatStats(trapLevel: number, techLevel: number): (number, number, number)
	if trapLevel <= 0 then
		return 0, 1.0, Config.Fortress.MoatInnerRadius
	end
	local lv = math.clamp(trapLevel, 1, 12)
	local isMax = (lv >= 12)
	local dps = (14 + lv * 11.5) * (1 + techLevel * 0.25) * (if isMax then 1.55 else 1.0)
	local slowMult = if isMax then 0.30 else math.clamp(0.75 - lv * 0.032, 0.36, 0.75)
	local outerRadius = Config.Fortress.MoatOuterBase + math.min(10.0, lv * 0.80) + (if isMax then 2.0 else 0)
	return dps, slowMult, outerRadius
end

function Config.getTowerHeadshotBonus(towerLevel: number): number
	local lv = math.clamp(towerLevel, 0, 12)
	local maxBonus = if lv >= 12 then 0.55 else 0
	return lv * 0.03 + maxBonus
end

function Config.getShieldBonuses(shieldLevel: number, techLevel: number): (number, number, number)
	local lv = math.clamp(shieldLevel, 0, 12)
	if lv == 0 then
		return 1.0, 1.0, 0
	end
	local isMax = (lv >= 12)
	local rangedDamageMult = if isMax
		then 0.15
		elseif lv >= 6 then math.clamp(0.80 - (lv - 5) * 0.075, 0.28, 0.80)
		else math.clamp(0.95 - lv * 0.03, 0.80, 0.95)
	local innerVaultSlowMult = if isMax then 0.34 else math.clamp(0.82 - lv * 0.032, 0.44, 0.82)
	local innerGateDps = (12 + lv * 9.5) * (1 + techLevel * 0.25) * (if isMax then 1.60 else 1.0)
	return rangedDamageMult, innerVaultSlowMult, innerGateDps
end

function Config.getDroneStats(droneLevel: number, techLevel: number): (number, number, number, number)
	local lv = math.clamp(droneLevel, 0, 12)
	if lv == 0 then
		return 0, 0, 4.0, 0
	end
	local isMax = (lv >= 12)
	local droneCount = if isMax then 5 else math.clamp(math.ceil(lv / 3), 1, 4)
	local mult = 1 + techLevel * 0.25
	local mortarSplashDmg = math.floor((58 + lv * 28) * mult * (if isMax then 1.45 else 1.0) + 0.5)
	local mortarInterval = if isMax then 1.45 else math.clamp(3.6 - lv * 0.14, 1.85, 3.6)
	local droneBoltDmg = math.floor((18 + lv * 8.0) * mult * (if isMax then 1.40 else 1.0) + 0.5)
	return droneCount, mortarSplashDmg, mortarInterval, droneBoltDmg
end

function Config.getCommandBonuses(commandLevel: number): (number, number)
	local lv = math.clamp(commandLevel, 0, 12)
	local isMax = (lv >= 12)
	local blasterDamageMult = 1.0 + lv * 0.04 + (if isMax then 0.28 else 0)
	local radarRadius = 115 + lv * 5.5 + (if isMax then 24 else 0)
	return blasterDamageMult, radarRadius
end

function Config.getVaultMaxCrystals(_coreLevel: number): number
	return 8
end

function Config.getCoreBonuses(coreLevel: number): (number, number, number)
	local lv = math.clamp(coreLevel, 1, 16)
	local isMax = (lv >= 16)
	local mult = if isMax then 2.0 else 1.0
	local playerHealPerSec = (5 + (lv - 1) * 2.6) * mult
	local wallRegenPerSec = ((lv - 1) * 4.5) * mult
	local thiefTetherMult = if isMax then 0.50 else math.clamp(1.0 - (lv - 1) * 0.024, 0.64, 1.0)
	return playerHealPerSec, wallRegenPerSec, thiefTetherMult
end

function Config.getCheckpointForHighestStage(highestStage: number): number
	local h = math.max(0, math.floor(highestStage))
	return 1 + math.floor(h / 5) * 5
end

function Config.getUnlockedCheckpoints(highestStage: number): { number }
	local top = Config.getCheckpointForHighestStage(highestStage)
	local list = {}
	local s = 1
	while s <= top do
		table.insert(list, s)
		s += 5
	end
	return list
end

-- Dynamic Rotating Multi-Sector Approaches (Wave 1 orients North; Wave 2+ rotates & expands across all 4 quadrants!)
function Config.getStageDirections(stage: number, rawDifficulty: any?): { AttackDirection }
	local s = math.max(1, math.floor(stage))
	local d = Config.getDifficulty(rawDifficulty)
	if s == 1 and d.Id == "Easy" then
		return { "North" }
	elseif s < d.Flank3Wave then
		-- 2-front rotating pincer even on Wave 2 so aliens don't come from one static spot!
		local pairsList: { { AttackDirection } } = {
			{ "North", "East" },
			{ "North", "West" },
			{ "South", "East" },
			{ "North", "South" },
		}
		return pairsList[((s - 1) % #pairsList) + 1]
	elseif s < d.Siege360Wave then
		local triads: { { AttackDirection } } = {
			{ "North", "West", "East" },
			{ "South", "East", "North" },
			{ "West", "South", "North" },
			{ "East", "South", "West" },
		}
		return triads[((s - 1) % #triads) + 1]
	else
		return { "North", "South", "West", "East" }
	end
end

-- Supply Boxes
Config.CratePrices = {
	OneBoxCash = 750,
	ThreeBoxesCash = 2000,
	TenBoxesCash = 6200,
}

Config.CrateDrops = {
	{
		Kind = "Weapon",
		ItemId = "SubAutoSMG",
		Name = "Stinger SMG",
		Rarity = "RARE",
		Weight = 30,
		OddsLabel = "30%",
		DuplicateCash = 500,
	},
	{
		Kind = "Armor",
		ItemId = "RiotVest",
		Name = "Pulse Shield",
		Rarity = "RARE",
		Weight = 24,
		OddsLabel = "24%",
		DuplicateCash = 500,
	},
	{
		Kind = "Weapon",
		ItemId = "TacticalShotgun",
		Name = "Pump Shotgun",
		Rarity = "RARE",
		Weight = 18,
		OddsLabel = "18%",
		DuplicateCash = 650,
	},
	{
		Kind = "Grenade",
		ItemId = "CryoGrenade",
		Name = "Cryo Canister",
		Rarity = "RARE",
		Weight = 12,
		OddsLabel = "12%",
		DuplicateCash = 650,
	},
	{
		Kind = "Weapon",
		ItemId = "BurstBlaster",
		Name = "Cryo Sub-Auto",
		Rarity = "EPIC",
		Weight = 8,
		OddsLabel = "8%",
		DuplicateCash = 1500,
	},
	{
		Kind = "Armor",
		ItemId = "JuggernautVest",
		Name = "Titan Aegis",
		Rarity = "EPIC",
		Weight = 5,
		OddsLabel = "5%",
		DuplicateCash = 1400,
	},
	{
		Kind = "Weapon",
		ItemId = "HeavyPulseRifle",
		Name = "Vortex Gatling",
		Rarity = "EPIC",
		Weight = 3,
		OddsLabel = "3%",
		DuplicateCash = 3200,
	},
} :: { CrateDropDef }

Config.RewardCards = {
	{ Index = 1, Title = "DAY 1", Subtitle = "$500", RequiredStage = 0, CashReward = 500, CrateReward = 0, IsGrandPrize = false },
	{ Index = 2, Title = "WAVE 1", Subtitle = "$800", RequiredStage = 1, CashReward = 800, CrateReward = 0, IsGrandPrize = false },
	{ Index = 3, Title = "WAVE 2", Subtitle = "1 BOX", RequiredStage = 2, CashReward = 0, CrateReward = 1, IsGrandPrize = false },
	{ Index = 4, Title = "WAVE 3", Subtitle = "$1,800", RequiredStage = 3, CashReward = 1800, CrateReward = 0, IsGrandPrize = false },
	{ Index = 5, Title = "WAVE 5", Subtitle = "1 BOX + $2.5K", RequiredStage = 5, CashReward = 2500, CrateReward = 1, IsGrandPrize = false },
	{ Index = 6, Title = "WAVE 7", Subtitle = "$5,000", RequiredStage = 7, CashReward = 5000, CrateReward = 0, IsGrandPrize = false },
	{ Index = 7, Title = "WAVE 10", Subtitle = "2 BOXES + $10,000", RequiredStage = 10, CashReward = 10000, CrateReward = 2, IsGrandPrize = true },
} :: { RewardCardDef }

Config.FreeGift = {
	CashReward = 600,
	CrateReward = 1,
}

Config.PremiumCards = {
	{
		Id = "ApexCommanderWarRig",
		Name = "Apex Exo-Core",
		Rarity = "GODLY",
		MultiplierTag = "x2.5 Cash",
		PreviewKind = "Armor",
		PreviewId = "ExoArmor",
		GamePassId = 2133918623,
		PriceRobux = 449,
		Stats = { Armor = 14, Power = 13, FireRate = 13, Speed = 13 },
	},
	{
		Id = "OmegaDisruptorPass",
		Name = "Omega Rail",
		Rarity = "GODLY",
		MultiplierTag = "3.5x Headshot",
		PreviewKind = "Weapon",
		PreviewId = "OmegaDisruptor",
		GamePassId = 2133493837,
		PriceRobux = 399,
		Stats = { Armor = 13, Power = 14, FireRate = 13, Speed = 13 },
	},
	{
		Id = "VIPBundle",
		Name = "VIP Bundle",
		Rarity = "GODLY",
		MultiplierTag = "x2 Cash + Gear",
		PreviewKind = "Weapon",
		PreviewId = "HeavyPulseRifle",
		GamePassId = 2133958643,
		PriceRobux = 299,
		Stats = { Armor = 14, Power = 14, FireRate = 14, Speed = 14 },
	},
} :: { PremiumCardDef }

Config.CashPacks = {
	{ Id = "CashPackStarter", Name = "$1,500", CashAmount = 1500, BonusTag = nil, ProductId = 3752829129, PriceRobux = 49 },
	{ Id = "TacticalSupplyCache", Name = "$3,800", CashAmount = 3800, BonusTag = "+25% MORE", ProductId = 3752829117, PriceRobux = 99 },
	{ Id = "CashPackPro", Name = "$9,500", CashAmount = 9500, BonusTag = "+55% MORE", ProductId = 3752829378, PriceRobux = 199 },
	{ Id = "WarlordMegaVault", Name = "$28,000", CashAmount = 28000, BonusTag = "+130% MORE", ProductId = 3752829124, PriceRobux = 399 },
} :: { CashPackDef }

function Config.getCashPackForShortfall(missingCash: number): CashPackDef
	local needed = math.max(1, missingCash)
	for _, pack in Config.CashPacks do
		if pack.CashAmount >= needed then
			return pack
		end
	end
	return Config.CashPacks[#Config.CashPacks]
end

function Config.getStageDefinition(stage: number, rawDifficulty: any?): {
	Stage: number,
	Difficulty: DifficultyId,
	Title: string,
	DirectionTag: string,
	TotalZombies: number,
	MaxAlive: number,
	ClearBonusCash: number,
	ClearBonusXP: number,
	HasBoss: boolean,
	HasColossusOverlord: boolean,
}
	local s = math.max(1, math.floor(stage))
	local d = Config.getDifficulty(rawDifficulty)
	local hasBoss = (s % 5 == 0)
	local hasColossus = (s >= 10 and s % 5 == 0)
	local baseTotal = if s == 1
		then 8
		elseif s == 2 then 14
		elseif s == 3 then 21
		elseif s == 4 then 28
		elseif s == 5 then 36
		else math.min(84, 28 + (s - 4) * 6)
	if hasBoss and s > 5 then
		baseTotal = math.min(92, baseTotal + 6)
	end
	local minWaveCount = if d.Id == "Easy" then 6 else 8
	local total = math.clamp(math.floor(baseTotal * d.CountMult + 0.5), minWaveCount, 98)

	local baseAlive = if s == 1
		then 4
		elseif s == 2 then 7
		elseif s == 3 then 10
		elseif s == 4 then 13
		elseif s == 5 then 16
		else math.min(24, 14 + math.floor((s - 4) * 1.4))
	local minAlive = if d.Id == "Easy" then 3 else 4
	local maxAlive = math.clamp(math.floor(baseAlive * d.MaxAliveMult + 0.5), minAlive, 28)

	local bossCashAdd = if hasColossus then 1650 elseif hasBoss then 750 else 0
	local bossXpAdd = if hasColossus then 520 elseif hasBoss then 240 else 0
	local rawBonusCash = 240 + s * 130 + bossCashAdd
	local rawBonusXP = 75 + s * 44 + bossXpAdd
	local bonusCash = math.max(100, math.floor(rawBonusCash * d.ClearCoinMult + 0.5))
	local bonusXP = math.max(40, math.floor(rawBonusXP * d.XpMult + 0.5))

	local dirs = Config.getStageDirections(s, d.Id)
	local dirTag = if #dirs == 1
		then "NORTH APPROACH"
		elseif #dirs == 2 then "2-AVENUE PINCER"
		elseif #dirs == 3 then "3-FLANK ASSAULT"
		else "360 MULTI-STREET SIEGE"
	if hasColossus then
		dirTag = "GODZILLA OVERLORD TITAN"
	elseif hasBoss then
		dirTag = if #dirs == 4 then "OVERLORD 360 SIEGE" else "OVERLORD BOSS SIEGE"
	end
	return {
		Stage = s,
		Difficulty = d.Id,
		Title = string.format("WAVE %d - %s", s, dirTag),
		DirectionTag = dirTag,
		TotalZombies = total,
		MaxAlive = maxAlive,
		ClearBonusCash = bonusCash,
		ClearBonusXP = bonusXP,
		HasBoss = hasBoss,
		HasColossusOverlord = hasColossus,
	}
end

function Config.getXpForNextLevel(level: number): number
	return math.floor(150 + (level - 1) * 95)
end

function Config.getUpgradeTrack(trackId: string): UpgradeTrackDef?
	for _, t in Config.UpgradeTracks do
		if t.Id == trackId then
			return t
		end
	end
	return nil
end

function Config.getUpgradeCost(trackId: string, currentLevel: number): number
	local t = Config.getUpgradeTrack(trackId)
	if not t then
		return 999999
	end
	return t.Costs[currentLevel + 1] or 999999
end

function Config.getShelterTrack(trackId: string): ShelterTrackDef?
	for _, t in Config.ShelterTracks do
		if t.Id == trackId then
			return t
		end
	end
	return nil
end

function Config.getShelterUpgradeCost(trackId: string, currentLevel: number): number
	local t = Config.getShelterTrack(trackId)
	if not t then
		return 999999
	end
	if currentLevel >= t.MaxLevel then
		return 999999
	end
	local step = math.max(0, currentLevel - t.StartLevel)
	local raw = t.BaseCost * math.pow(t.CostGrowth, step)
	return math.floor((raw + 5) / 10) * 10
end

function Config.getWeapon(id: string): WeaponDef?
	for _, w in Config.Weapons do
		if w.Id == id then
			return w
		end
	end
	return nil
end

function Config.getArmor(id: string): ArmorDef?
	for _, a in Config.Armors do
		if a.Id == id then
			return a
		end
	end
	return nil
end

function Config.getGrenade(id: string): GrenadeDef?
	for _, g in Config.Grenades do
		if g.Id == id then
			return g
		end
	end
	return nil
end

return Config

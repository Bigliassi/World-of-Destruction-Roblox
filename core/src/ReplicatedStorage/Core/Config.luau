--!strict
-- High-polish configuration for World of Destruction: Alien City Defense (Core v5).
--   - 8 / 8 Physical Glowing Power Crystals in the Reactor Vault from Wave 1
--   - 5 Multi-Material 3D Blasters (2.0x - 2.3x Headshots + Tower Crit Bonus), 4 Avatar-Safe 3D Exo-Shields, 3 3D Grenades
--   - 8 Physical Multi-Part Stronghold Upgrade Tracks (106 Total Levels!) transforming Leo's Plaza into a massive fortified Citadel
--   - Deep Escalating Horde & Gear-Check Wave Progression (8 -> 14 -> 21 -> 28 -> 36 -> 78+ Aliens)
--   - Verified 3D Spatial Audio Asset IDs + Live Universe 10794658101 Robux GamePasses & Developer Products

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
	HeadshotMultiplier: number,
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
	COMMON = Color3.fromRGB(142, 158, 184),
	RARE = Color3.fromRGB(58, 174, 255),
	EPIC = Color3.fromRGB(182, 98, 255),
	GODLY = Color3.fromRGB(252, 88, 88),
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

-- Leo's Plaza 360° Elevated Stronghold Coordinates
Config.Fortress = {
	CenterX = 284.0,
	CenterZ = 198.0,
	GroundY = 1.76,
	DeckY = 10.20,
	SniperDeckY = 14.80,
	WallHalfSpan = 25.0, -- 50x50 perimeter square around (284, 198)
	VaultGrabRadius = 6.8,
	CrystalEscapeRadius = 68.0, -- 43 studs outside the 25-stud wall line!
	MoatInnerRadius = 25.6,
	MoatOuterBase = 31.5,
	MaxVaultCrystals = 8, -- Always 8 / 8 Power Crystals to defend!
	TotalMaxLevels = 106, -- 15 + 15 + 12 + 12 + 12 + 12 + 12 + 16 = 106 Stronghold Levels!
	SecondChanceProductId = 3752829129,
	SecondChanceRobux = 49,
}

Config.AlienDefaults = {
	AggroRange = 360,
	DirectChaseRange = 150,
	RepathInterval = 0.50,
	HitReactCooldown = 0.35,
	CorpseTime = 1.6,
	FadeTime = 0.5,
}

-- 5 Biomechanical 3D Alien Invader Species (Tuned for Real Gear-Check Progression!)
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
		AcidSplash = false,
		CanStealCrystal = true,
	},
} :: { [string]: ZombieArchetype }

Config.Aliens = Config.Zombies

-- ============================================================================
-- 3 TUNED DIFFICULTY MODES (EASY IS ALWAYS DEFAULT!)
--   - EASY (Default): Welcoming Waves 1-3 (1-side North approach, slower crystal thieves, gentler wall damage)
--     that smoothly ramps from Wave 4 -> 15+ so new/young players get hooked early AND still need Stronghold & Blaster upgrades!
--   - MEDIUM (+35% Cash & XP): Tactical 3-side flanks at Wave 3, full 360° siege at Wave 5, Twin Overlords at Wave 10+.
--   - HARD (+85% Cash & XP): Intense 3-side flanks at Wave 2, 360° siege at Wave 3, faster hordes & huge rewards for geared squads!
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
		Flank3Wave = 4,
		Siege360Wave = 6,
		VanguardStartWave = 4,
		SpitterStartWave = 5,
		TwinBossWave = 15,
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
		Flank3Wave = 3,
		Siege360Wave = 5,
		VanguardStartWave = 3,
		SpitterStartWave = 4,
		TwinBossWave = 10,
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
		TwinBossWave = 10,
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

-- Compound Horde Scaling per Difficulty: Easy hooks smoothly on Waves 1-3 and ramps steadily across Waves 4-15+;
-- Medium & Hard reward geared defenders and co-op squads with higher intensity and +35% / +85% rewards!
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

-- Difficulty-Scaled Aim Assist Profiles (Strongest & most forgiving on Easy!)
export type AimAssistProfile = {
	TouchPadConeDeg: number,
	MouseConeDeg: number,
	MagnetStrength: number,
	Friction: number,
	Tracking: number,
	Fov: number,
	Range: number,
	HeadBias: number,
}

Config.AimAssist = {
	Easy = {
		TouchPadConeDeg = 9.5,
		MouseConeDeg = 6.5,
		MagnetStrength = 0.88,
		Friction = 0.78,
		Tracking = 0.72,
		Fov = 28,
		Range = 165,
		HeadBias = 0.65,
	},
	Medium = {
		TouchPadConeDeg = 5.2,
		MouseConeDeg = 3.0,
		MagnetStrength = 0.72,
		Friction = 0.54,
		Tracking = 0.48,
		Fov = 22,
		Range = 145,
		HeadBias = 0.35,
	},
	Hard = {
		TouchPadConeDeg = 2.8,
		MouseConeDeg = 1.2,
		MagnetStrength = 0.50,
		Friction = 0.35,
		Tracking = 0.30,
		Fov = 16,
		Range = 130,
		HeadBias = 0.15,
	},
} :: { [string]: AimAssistProfile }

function Config.getAimAssist(rawDifficulty: any?): AimAssistProfile
	local id = Config.normalizeDifficulty(rawDifficulty)
	return Config.AimAssist[id] or Config.AimAssist.Easy
end

-- 9 Distinct Multi-Material 3D Sci-Fi Blasters:
--   Single Pistol -> Double Pistols -> Compact Sub-Auto SMG -> Pump Shotgun -> Assault Carbine
--   -> Cryo Sub-Auto -> Twin-Barrel Plasma Shotgun -> 6-Barrel Vortex Gatling -> Robux-Only Omega Railgun!
Config.Weapons = {
	{
		Id = "PulsePistol",
		Name = "Pulse Pistol",
		CategoryTag = "SINGLE PISTOL",
		Rarity = "COMMON",
		Tagline = "Fast starter tactical pistol (2x HS)",
		CostCoins = 0,
		BaseDamage = 22,
		Pellets = 1,
		BaseRateOfFire = 420,
		HeadshotMultiplier = 2.0,
		Stats = { Armor = 5, Power = 4, FireRate = 6, Speed = 10 },
	},
	{
		Id = "DualPistols",
		Name = "Twin Pistols",
		CategoryTag = "DOUBLE PISTOLS",
		Rarity = "COMMON",
		Tagline = "Akimbo left + right dual rapid pistols",
		CostCoins = 550,
		BaseDamage = 19,
		Pellets = 1,
		BaseRateOfFire = 720,
		HeadshotMultiplier = 2.0,
		Stats = { Armor = 5, Power = 6, FireRate = 10, Speed = 10 },
	},
	{
		Id = "SubAutoSMG",
		Name = "Stinger SMG",
		CategoryTag = "SUBAUTOMATIC",
		Rarity = "RARE",
		Tagline = "860-RPM compact subautomatic shredder",
		CostCoins = 1250,
		BaseDamage = 18,
		Pellets = 1,
		BaseRateOfFire = 860,
		HeadshotMultiplier = 2.0,
		Stats = { Armor = 6, Power = 7, FireRate = 12, Speed = 11 },
	},
	{
		Id = "TacticalShotgun",
		Name = "Pump Shotgun",
		CategoryTag = "SHOTGUN (6x)",
		Rarity = "RARE",
		Tagline = "6-pellet heavy pump breacher shotgun",
		CostCoins = 2100,
		BaseDamage = 16,
		Pellets = 6,
		BaseRateOfFire = 135,
		HeadshotMultiplier = 2.0,
		Stats = { Armor = 7, Power = 9, FireRate = 5, Speed = 8 },
	},
	{
		Id = "AutoBlaster",
		Name = "Pulse Carbine",
		CategoryTag = "ASSAULT RIFLE",
		Rarity = "RARE",
		Tagline = "Precision reflex assault rifle (2.1x HS)",
		CostCoins = 3400,
		BaseDamage = 29,
		Pellets = 1,
		BaseRateOfFire = 620,
		HeadshotMultiplier = 2.1,
		Stats = { Armor = 8, Power = 9, FireRate = 9, Speed = 9 },
	},
	{
		Id = "BurstBlaster",
		Name = "Cryo Sub-Auto",
		CategoryTag = "SUBAUTOMATIC",
		Rarity = "EPIC",
		Tagline = "840-RPM frost vector subautomatic",
		CostCoins = 5200,
		BaseDamage = 36,
		Pellets = 1,
		BaseRateOfFire = 840,
		HeadshotMultiplier = 2.1,
		Stats = { Armor = 9, Power = 11, FireRate = 13, Speed = 11 },
	},
	{
		Id = "PlasmaScattergun",
		Name = "Twin Shotgun",
		CategoryTag = "SHOTGUN (8x)",
		Rarity = "EPIC",
		Tagline = "8-pellet double-barrel plasma shotgun",
		CostCoins = 7600,
		BaseDamage = 24,
		Pellets = 8,
		BaseRateOfFire = 175,
		HeadshotMultiplier = 2.1,
		Stats = { Armor = 10, Power = 12, FireRate = 7, Speed = 8 },
	},
	{
		Id = "HeavyPulseRifle",
		Name = "Vortex Gatling",
		CategoryTag = "6-BARREL MINIGUN",
		Rarity = "EPIC",
		Tagline = "900-RPM 6-barrel rotary horde minigun",
		CostCoins = 11500,
		BaseDamage = 52,
		Pellets = 1,
		BaseRateOfFire = 900,
		HeadshotMultiplier = 2.15,
		Stats = { Armor = 11, Power = 13, FireRate = 14, Speed = 8 },
	},
	{
		Id = "OmegaDisruptor",
		Name = "Omega Railgun",
		CategoryTag = "ROBUX EXCLUSIVE",
		Rarity = "GODLY",
		Tagline = "Twin-rail singularity cannon (2.3x HS!)",
		CostCoins = 0,
		RobuxOnly = true,
		GamePassId = 2133493837,
		PriceRobux = 399,
		BaseDamage = 82,
		Pellets = 2,
		BaseRateOfFire = 560,
		HeadshotMultiplier = 2.3,
		Stats = { Armor = 14, Power = 14, FireRate = 13, Speed = 13 },
	},
} :: { WeaponDef }

-- 4 Sleek Avatar-Safe 3D Exo-Shield Harnesses (Apex Exo-Core is strictly Robux-Exclusive!)
Config.Armors = {
	{
		Id = "ScoutVest",
		Name = "Recon Belt",
		Rarity = "COMMON",
		CashMultiplier = 1.0,
		Tagline = "Tactical emitter belt",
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

-- 3 High-Detail 3D Sci-Fi Grenades
Config.Grenades = {
	{
		Id = "FragGrenade",
		Name = "Thermal Frag",
		Rarity = "COMMON",
		Tagline = "Armored high-explosive blast sphere",
		CostCoins = 0,
		Damage = 210,
		Radius = 15,
		Cooldown = 6.6,
		SlowPct = 0,
		SlowDuration = 0,
		ClusterCount = 0,
		Stats = { Armor = 5, Power = 8, FireRate = 7, Speed = 8 },
	},
	{
		Id = "CryoGrenade",
		Name = "Cryo Canister",
		Rarity = "RARE",
		Tagline = "Freezes & slows crystal thieves 65%",
		CostCoins = 1650,
		Damage = 290,
		Radius = 17,
		Cooldown = 5.8,
		SlowPct = 0.65,
		SlowDuration = 4.8,
		ClusterCount = 0,
		Stats = { Armor = 9, Power = 10, FireRate = 10, Speed = 11 },
	},
	{
		Id = "PlasmaGrenade",
		Name = "Plasma Orb",
		Rarity = "EPIC",
		Tagline = "Singularity blast + 4 plasma sub-orbs",
		CostCoins = 4600,
		Damage = 480,
		Radius = 19,
		Cooldown = 5.2,
		SlowPct = 0.32,
		SlowDuration = 2.8,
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
		Color = Color3.fromRGB(242, 92, 84),
		MaxLevel = 4,
		Costs = { 180, 460, 1100, 2400 },
		PerLevelLabel = "+22% Damage",
	},
	{
		Id = "RapidFire",
		Name = "FIRE RATE",
		ShortLabel = "FIRE RATE",
		Color = Color3.fromRGB(255, 208, 68),
		MaxLevel = 4,
		Costs = { 180, 460, 1100, 2400 },
		PerLevelLabel = "+14% Fire Rate",
	},
	{
		Id = "DefenderArmor",
		Name = "SHIELD HP",
		ShortLabel = "SHIELD HP",
		Color = Color3.fromRGB(56, 182, 255),
		MaxLevel = 4,
		Costs = { 180, 460, 1100, 2400 },
		PerLevelLabel = "+55 Max HP",
	},
	{
		Id = "ShelterCore",
		Name = "BASE TECH",
		ShortLabel = "BASE TECH",
		Color = Color3.fromRGB(116, 228, 104),
		MaxLevel = 4,
		Costs = { 180, 460, 1100, 2400 },
		PerLevelLabel = "+25% Base Power",
	},
} :: { UpgradeTrackDef }

-- ============================================================================
-- 106 TOTAL LEVELS OF MULTI-PART 3D STRONGHOLD UPGRADES (8 ARCHITECTURAL TRACKS!)
-- (15 + 15 + 12 + 12 + 12 + 12 + 12 + 16 = 106 Levels!)
-- ============================================================================
Config.ShelterRepairCost = 150

Config.ShelterTracks = {
	{
		Id = "WallLevel",
		Name = "BASTION WALLS",
		IconTag = "WALL",
		PreviewAsset = "ConcreteBarrier",
		Color = Color3.fromRGB(82, 176, 255),
		StartLevel = 1,
		MaxLevel = 15,
		BaseCost = 180,
		CostGrowth = 1.30,
		Summary = "Multi-tier armored walls, steel buttresses & energy crests blocking hordes",
	},
	{
		Id = "TurretLevel",
		Name = "ROTARY TURRETS",
		IconTag = "GUNS",
		PreviewAsset = "SentryTurret",
		Color = Color3.fromRGB(255, 196, 68),
		StartLevel = 0,
		MaxLevel = 15,
		BaseCost = 260,
		CostGrowth = 1.29,
		Summary = "Lv.1-4: 4 Rooftop Sentries; Lv.5-8: +4 Outer Bastion Turrets (8 Moving Guns!)",
	},
	{
		Id = "TrapLevel",
		Name = "TESLA MOAT",
		IconTag = "MOAT",
		PreviewAsset = "ShockMedicPod",
		Color = Color3.fromRGB(98, 236, 168),
		StartLevel = 0,
		MaxLevel = 12,
		BaseCost = 240,
		CostGrowth = 1.32,
		Summary = "360 electric trench & 3D Tesla coil pylons shocking & slowing thieves",
	},
	{
		Id = "TowerLevel",
		Name = "SNIPER TOWERS",
		IconTag = "TOWR",
		PreviewAsset = "WatchtowerBunker",
		Color = Color3.fromRGB(244, 148, 72),
		StartLevel = 0,
		MaxLevel = 12,
		BaseCost = 310,
		CostGrowth = 1.32,
		Summary = "4 corner watchtowers + raised Y=15 Sniper Overlook Deck & +Headshot Crit",
	},
	{
		Id = "ShieldLevel",
		Name = "LASER DOME",
		IconTag = "DOME",
		PreviewAsset = "ForcefieldGate",
		Color = Color3.fromRGB(76, 224, 255),
		StartLevel = 0,
		MaxLevel = 12,
		BaseCost = 330,
		CostGrowth = 1.33,
		Summary = "4 inner Vault Laser Gates + overhead Aegis Forcefield Dome vs acid fire",
	},
	{
		Id = "DroneLevel",
		Name = "MORTAR & DRONES",
		IconTag = "DRON",
		PreviewAsset = "RailMortarDrone",
		Color = Color3.fromRGB(252, 108, 124),
		StartLevel = 0,
		MaxLevel = 12,
		BaseCost = 370,
		CostGrowth = 1.33,
		Summary = "Automated Twin-Tube Plasma Mortar + up to 4 orbiting 3D Defense Drones",
	},
	{
		Id = "CommandLevel",
		Name = "RADAR & LIGHTS",
		IconTag = "RADR",
		PreviewAsset = "RadarCommandArray",
		Color = Color3.fromRGB(142, 232, 96),
		StartLevel = 0,
		MaxLevel = 12,
		BaseCost = 290,
		CostGrowth = 1.32,
		Summary = "Spinning 3D Radar Dish & 8 Stadium Searchlights (+48% Squad Blaster DMG)",
	},
	{
		Id = "CoreLevel",
		Name = "CRYSTAL REACTOR",
		IconTag = "CORE",
		PreviewAsset = "PowerCrystal",
		Color = Color3.fromRGB(178, 118, 255),
		StartLevel = 1,
		MaxLevel = 16,
		BaseCost = 270,
		CostGrowth = 1.30,
		Summary = "Spinning 8-Crystal containment rings, wall auto-repair & squad medic aura",
	},
} :: { ShelterTrackDef }

function Config.getShelterTierTitle(trackId: string, level: number): string
	if trackId == "WallLevel" then
		if level <= 3 then
			return string.format("Lv.%d Sandbag Line", level)
		elseif level <= 6 then
			return string.format("Lv.%d Concrete Bastion", level)
		elseif level <= 9 then
			return string.format("Lv.%d Sloped Titanium", level)
		elseif level <= 12 then
			return string.format("Lv.%d Plasma Crest Wall", level)
		else
			return string.format("Lv.%d Apex Citadel Wall", level)
		end
	elseif trackId == "TurretLevel" then
		if level == 0 then
			return "No Turrets Built"
		elseif level <= 4 then
			return string.format("Lv.%d (%d Rooftop Turrets)", level, level)
		elseif level <= 8 then
			return string.format("Lv.%d (%d Active Turrets!)", level, level)
		elseif level <= 12 then
			return string.format("Lv.%d 8x Twin-Plasma", level)
		else
			return string.format("Lv.%d 8x Omega Rotary", level)
		end
	elseif trackId == "TrapLevel" then
		if level == 0 then
			return "No Moat Built"
		elseif level <= 4 then
			return string.format("Lv.%d 4x Tesla Coils", level)
		elseif level <= 8 then
			return string.format("Lv.%d 8x Cryo-Tesla Grid", level)
		else
			return string.format("Lv.%d 12x Storm Pylons", level)
		end
	elseif trackId == "TowerLevel" then
		if level == 0 then
			return "No Watchtowers"
		elseif level <= 4 then
			return string.format("Lv.%d (%d Corner Bunkers)", level, level)
		elseif level <= 8 then
			return string.format("Lv.%d Upper Sniper Deck", level)
		else
			return string.format("Lv.%d Citadel Overlook", level)
		end
	elseif trackId == "ShieldLevel" then
		if level == 0 then
			return "No Laser Gates"
		elseif level <= 5 then
			return string.format("Lv.%d 4x Vault Laser Gates", level)
		else
			return string.format("Lv.%d Full Aegis Dome", level)
		end
	elseif trackId == "DroneLevel" then
		if level == 0 then
			return "No Drones / Mortar"
		else
			local dCount = math.clamp(math.ceil(level / 3), 1, 4)
			return string.format("Lv.%d Mortar + %d Drones", level, dCount)
		end
	elseif trackId == "CommandLevel" then
		if level == 0 then
			return "No Radar Array"
		else
			return string.format("Lv.%d (+%d%% Squad DMG)", level, level * 4)
		end
	else
		return string.format("Lv.%d (8-Crystal Core)", level)
	end
end

function Config.getWallSideMaxHP(wallLevel: number, techLevel: number): number
	local lv = math.clamp(wallLevel, 1, 15)
	local base = math.floor(480 + (lv - 1) * 310 + math.pow(lv - 1, 1.9) * 48)
	return math.floor(base * (1 + techLevel * 0.25) + 0.5)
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
	local bonusSteps = math.max(0, turretLevel - 1)
	local baseDmg = 18 + bonusSteps * 8.5
	local dmg = math.floor(baseDmg * (1 + techLevel * 0.25) + 0.5)
	local interval = math.clamp(0.64 - bonusSteps * 0.028, 0.20, 0.64)
	local range = math.min(148, 96 + bonusSteps * 3.6)
	return dmg, interval, range
end

function Config.getMoatStats(trapLevel: number, techLevel: number): (number, number, number)
	if trapLevel <= 0 then
		return 0, 1.0, Config.Fortress.MoatInnerRadius
	end
	local dps = (14 + trapLevel * 11.5) * (1 + techLevel * 0.25)
	local slowMult = math.clamp(0.75 - trapLevel * 0.032, 0.36, 0.75)
	local outerRadius = Config.Fortress.MoatOuterBase + math.min(10.0, trapLevel * 0.80)
	return dps, slowMult, outerRadius
end

function Config.getTowerHeadshotBonus(towerLevel: number): number
	local lv = math.clamp(towerLevel, 0, 12)
	return lv * 0.03 -- up to +0.36 extra Headshot Multiplier!
end

function Config.getShieldBonuses(shieldLevel: number, techLevel: number): (number, number, number)
	local lv = math.clamp(shieldLevel, 0, 12)
	if lv == 0 then
		return 1.0, 1.0, 0
	end
	local rangedDamageMult = if lv >= 6
		then math.clamp(0.80 - (lv - 5) * 0.075, 0.28, 0.80)
		else math.clamp(0.95 - lv * 0.03, 0.80, 0.95)
	local innerVaultSlowMult = math.clamp(0.82 - lv * 0.032, 0.44, 0.82)
	local innerLaserDps = (12 + lv * 9.5) * (1 + techLevel * 0.25)
	return rangedDamageMult, innerVaultSlowMult, innerLaserDps
end

function Config.getDroneStats(droneLevel: number, techLevel: number): (number, number, number, number)
	local lv = math.clamp(droneLevel, 0, 12)
	if lv == 0 then
		return 0, 0, 4.0, 0
	end
	local droneCount = math.clamp(math.ceil(lv / 3), 1, 4)
	local mult = 1 + techLevel * 0.25
	local mortarSplashDmg = math.floor((52 + lv * 26) * mult + 0.5)
	local mortarInterval = math.clamp(3.6 - lv * 0.14, 1.85, 3.6)
	local droneBoltDmg = math.floor((16 + lv * 7.5) * mult + 0.5)
	return droneCount, mortarSplashDmg, mortarInterval, droneBoltDmg
end

function Config.getCommandBonuses(commandLevel: number): (number, number)
	local lv = math.clamp(commandLevel, 0, 12)
	local blasterDamageMult = 1.0 + lv * 0.04 -- up to +48% Squad Blaster Damage!
	local radarRadius = 115 + lv * 5.5 -- expands Mini-Map detection range from 115 -> 181 studs!
	return blasterDamageMult, radarRadius
end

function Config.getVaultMaxCrystals(_coreLevel: number): number
	-- Always 8 / 8 Power Crystals in the Reactor Vault!
	return 8
end

function Config.getCoreBonuses(coreLevel: number): (number, number, number)
	local lv = math.clamp(coreLevel, 1, 16)
	local playerHealPerSec = 5 + (lv - 1) * 2.6
	local wallRegenPerSec = (lv - 1) * 4.5
	local thiefTetherMult = math.clamp(1.0 - (lv - 1) * 0.024, 0.64, 1.0)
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

function Config.getStageDirections(stage: number, rawDifficulty: any?): { AttackDirection }
	local s = math.max(1, math.floor(stage))
	local d = Config.getDifficulty(rawDifficulty)
	if s < d.Flank3Wave then
		return { "North" }
	elseif s < d.Siege360Wave then
		return { "North", "West", "East" }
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

-- Cash Supply Boxes (100% Game-Money items ONLY — Robux-Exclusive items never drop from cash boxes!)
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
		Name = "Cryo Bomb",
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
		MultiplierTag = "2.3x Headshot",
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

-- Genuine Difficulty-Aware Horde Progression (Easy Default, Medium +35%, Hard +85%)!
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
}
	local s = math.max(1, math.floor(stage))
	local d = Config.getDifficulty(rawDifficulty)
	local hasBoss = (s % 5 == 0)
	local baseTotal = if s == 1
		then 8
		elseif s == 2 then 14
		elseif s == 3 then 21
		elseif s == 4 then 28
		elseif s == 5 then 36
		else math.min(82, 28 + (s - 4) * 6)
	if hasBoss and s > 5 then
		baseTotal = math.min(90, baseTotal + 6)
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

	local rawBonusCash = 240 + s * 125 + (if hasBoss then 750 else 0)
	local rawBonusXP = 75 + s * 42 + (if hasBoss then 240 else 0)
	local bonusCash = math.max(100, math.floor(rawBonusCash * d.ClearCoinMult + 0.5))
	local bonusXP = math.max(40, math.floor(rawBonusXP * d.XpMult + 0.5))

	local dirs = Config.getStageDirections(s, d.Id)
	local dirTag = if #dirs == 1 then "NORTH APPROACH" elseif #dirs == 3 then "3-SIDE FLANK" else "360 HORDE SIEGE"
	if hasBoss then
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

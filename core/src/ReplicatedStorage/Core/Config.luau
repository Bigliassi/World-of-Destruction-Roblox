--!strict
-- High-polish configuration for World of Destruction: City Zombie Defense.
-- 5 distinct 3D Blasters, 4 wearable 3D Tactical Armor Vests (with Cash Multipliers & HP),
-- 3 3D Throwables/Grenades, 4 direct Hangar Upgrade tracks (1/5..5/5),
-- 4 upgradable 3D Shelter Base defense tracks, 5 3D Zombie types, Supply Boxes, Rewards,
-- and live Universe 10794658101 Robux GamePasses + automatic shortfall Cash Packs.

local Config = {}

export type RarityId = "COMMON" | "RARE" | "EPIC" | "GODLY"
export type ItemCategory = "Weapon" | "Armor" | "Grenade"

export type ZombieArchetype = {
	Id: string,
	DisplayName: string,
	MaxHealth: number,
	WalkSpeed: number,
	AttackRange: number,
	AttackHitRange: number,
	AttackDamage: number,
	WallDamage: number,
	AttackWindup: number,
	AttackCooldown: number,
	Coins: number,
	XP: number,
	IsBoss: boolean,
	AcidSplash: boolean,
}

export type SegmentedStats = {
	Armor: number, -- 1..14 segments
	Power: number, -- 1..14 segments
	FireRate: number, -- 1..14 segments
	Speed: number, -- 1..14 segments
}

export type WeaponDef = {
	Id: string,
	Name: string,
	Rarity: RarityId,
	Tagline: string,
	CostCoins: number,
	GamePassId: number?,
	PriceRobux: number?,
	BaseDamage: number,
	BaseRateOfFire: number,
	Stats: SegmentedStats,
}

export type ArmorDef = {
	Id: string,
	Name: string,
	Rarity: RarityId,
	CashMultiplier: number,
	Tagline: string,
	CostCoins: number,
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
	MaxLevel: number, -- internal 0..4 => displayed 1/5..5/5
	Costs: { number },
	PerLevelLabel: string,
}

export type ShelterTrackDef = {
	Id: string,
	Name: string,
	IconTag: string,
	Color: Color3,
	StartLevel: number,
	MaxLevel: number,
	Costs: { number }, -- indexed by next upgrade step (1..MaxLevel-StartLevel)
	TierNames: { string }, -- indexed by (level - StartLevel + 1)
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

Config.AlienDefaults = {
	AggroRange = 340,
	DirectChaseRange = 130,
	RepathInterval = 0.6,
	HitReactCooldown = 0.35,
	CorpseTime = 1.8,
	FadeTime = 0.6,
}

-- 5 Visually & Mechanically Distinct 3D R15 Zombie Types
Config.Zombies = {
	WalkerZombie = {
		Id = "WalkerZombie",
		DisplayName = "Infected Walker",
		MaxHealth = 65,
		WalkSpeed = 8.2,
		AttackRange = 5.4,
		AttackHitRange = 6.8,
		AttackDamage = 7,
		WallDamage = 11,
		AttackWindup = 0.42,
		AttackCooldown = 1.65,
		Coins = 55,
		XP = 30,
		IsBoss = false,
		AcidSplash = false,
	},
	RunnerZombie = {
		Id = "RunnerZombie",
		DisplayName = "Crimson Runner",
		MaxHealth = 95,
		WalkSpeed = 13.6,
		AttackRange = 5.5,
		AttackHitRange = 7.0,
		AttackDamage = 11,
		WallDamage = 15,
		AttackWindup = 0.30,
		AttackCooldown = 1.20,
		Coins = 75,
		XP = 42,
		IsBoss = false,
		AcidSplash = false,
	},
	ArmoredZombie = {
		Id = "ArmoredZombie",
		DisplayName = "SWAT Brute",
		MaxHealth = 250,
		WalkSpeed = 8.3,
		AttackRange = 6.2,
		AttackHitRange = 7.8,
		AttackDamage = 18,
		WallDamage = 25,
		AttackWindup = 0.45,
		AttackCooldown = 1.65,
		Coins = 135,
		XP = 75,
		IsBoss = false,
		AcidSplash = false,
	},
	ToxicZombie = {
		Id = "ToxicZombie",
		DisplayName = "Hazmat Spitter",
		MaxHealth = 175,
		WalkSpeed = 9.8,
		AttackRange = 6.0,
		AttackHitRange = 7.5,
		AttackDamage = 15,
		WallDamage = 20,
		AttackWindup = 0.38,
		AttackCooldown = 1.45,
		Coins = 120,
		XP = 68,
		IsBoss = false,
		AcidSplash = true,
	},
	MutantBoss = {
		Id = "MutantBoss",
		DisplayName = "MUTANT JUGGERNAUT",
		MaxHealth = 980,
		WalkSpeed = 9.2,
		AttackRange = 8.4,
		AttackHitRange = 10.8,
		AttackDamage = 28,
		WallDamage = 46,
		AttackWindup = 0.50,
		AttackCooldown = 1.95,
		Coins = 650,
		XP = 320,
		IsBoss = true,
		AcidSplash = false,
	},
} :: { [string]: ZombieArchetype }

Config.Aliens = Config.Zombies

Config.Player = {
	RespawnTime = 2.5,
	TeamName = "Defenders",
	StartingCoins = 250,
	BaseHealth = 115,
	BaseWalkSpeed = 16.5,
}

Config.Animations = {
	Idle = "rbxassetid://114765919487108",
	Walk = "rbxassetid://137093818603746",
	Attack = "rbxassetid://108622448826675",
	Hit = "rbxassetid://85674196797870",
	Death = "rbxassetid://118842336357426",
}

-- 5 High-Detail 3D Blasters
Config.Weapons = {
	{
		Id = "AutoBlaster",
		Name = "Assault Carbine",
		Rarity = "COMMON",
		Tagline = "Tactical red-dot automatic rifle",
		CostCoins = 0,
		BaseDamage = 22,
		BaseRateOfFire = 600,
		Stats = { Armor = 5, Power = 5, FireRate = 8, Speed = 9 },
	},
	{
		Id = "PlasmaScattergun",
		Name = "Combat Shotgun",
		Rarity = "RARE",
		Tagline = "6-pellet SPAS-12 zombie shredder",
		CostCoins = 850,
		BaseDamage = 19,
		BaseRateOfFire = 145,
		Stats = { Armor = 7, Power = 10, FireRate = 6, Speed = 8 },
	},
	{
		Id = "BurstBlaster",
		Name = "Cryo Vector",
		Rarity = "RARE",
		Tagline = "Suppressed high-RPM tactical SMG",
		CostCoins = 1900,
		BaseDamage = 25,
		BaseRateOfFire = 780,
		Stats = { Armor = 8, Power = 8, FireRate = 12, Speed = 11 },
	},
	{
		Id = "HeavyPulseRifle",
		Name = "Rotary Minigun",
		Rarity = "EPIC",
		Tagline = "6-barrel heavy gatling suppressor",
		CostCoins = 4800,
		BaseDamage = 34,
		BaseRateOfFire = 840,
		Stats = { Armor = 11, Power = 12, FireRate = 14, Speed = 8 },
	},
	{
		Id = "OmegaDisruptor",
		Name = "Omega Railgun",
		Rarity = "GODLY",
		Tagline = "Twin-coil godly hyper-rail cannon",
		CostCoins = 14000,
		GamePassId = 2133493837,
		PriceRobux = 399,
		BaseDamage = 76,
		BaseRateOfFire = 560,
		Stats = { Armor = 13, Power = 14, FireRate = 13, Speed = 13 },
	},
} :: { WeaponDef }

-- 4 Wearable 3D Tactical Armor Vests (welded onto character torso + boost HP & Cash Multiplier!)
Config.Armors = {
	{
		Id = "ScoutVest",
		Name = "Recon Harness",
		Rarity = "COMMON",
		CashMultiplier = 1.0,
		Tagline = "Standard defender chest webbing",
		CostCoins = 0,
		BonusHealth = 0,
		WalkSpeedBonus = 0,
		Stats = { Armor = 5, Power = 5, FireRate = 6, Speed = 8 },
	},
	{
		Id = "RiotVest",
		Name = "SWAT Vest",
		Rarity = "RARE",
		CashMultiplier = 1.3,
		Tagline = "+65 Max HP & x1.3 Cash earned",
		CostCoins = 950,
		BonusHealth = 65,
		WalkSpeedBonus = 0.8,
		Stats = { Armor = 8, Power = 7, FireRate = 8, Speed = 9 },
	},
	{
		Id = "JuggernautVest",
		Name = "Heavy Plate",
		Rarity = "EPIC",
		CashMultiplier = 1.7,
		Tagline = "+150 Max HP & x1.7 Cash earned",
		CostCoins = 3600,
		BonusHealth = 150,
		WalkSpeedBonus = 1.2,
		Stats = { Armor = 12, Power = 10, FireRate = 10, Speed = 10 },
	},
	{
		Id = "ExoArmor",
		Name = "Apex Exo-Rig",
		Rarity = "GODLY",
		CashMultiplier = 2.5,
		Tagline = "+260 Max HP & x2.5 Cash earned",
		CostCoins = 12500,
		GamePassId = 2133918623,
		PriceRobux = 449,
		BonusHealth = 260,
		WalkSpeedBonus = 2.2,
		Stats = { Armor = 14, Power = 13, FireRate = 13, Speed = 13 },
	},
} :: { ArmorDef }

-- 3 High-Detail 3D Grenades
Config.Grenades = {
	{
		Id = "FragGrenade",
		Name = "Frag Grenade",
		Rarity = "COMMON",
		Tagline = "High-explosive shrapnel blast",
		CostCoins = 0,
		Damage = 165,
		Radius = 15,
		Cooldown = 7.0,
		SlowPct = 0,
		SlowDuration = 0,
		ClusterCount = 0,
		Stats = { Armor = 5, Power = 8, FireRate = 7, Speed = 8 },
	},
	{
		Id = "CryoGrenade",
		Name = "Cryo Bomb",
		Rarity = "RARE",
		Tagline = "Freezes & slows horde by 60%",
		CostCoins = 1500,
		Damage = 220,
		Radius = 17,
		Cooldown = 6.2,
		SlowPct = 0.60,
		SlowDuration = 4.5,
		ClusterCount = 0,
		Stats = { Armor = 9, Power = 10, FireRate = 10, Speed = 11 },
	},
	{
		Id = "PlasmaGrenade",
		Name = "Plasma Cluster",
		Rarity = "EPIC",
		Tagline = "Massive blast + 4 plasma sub-bombs",
		CostCoins = 4200,
		Damage = 360,
		Radius = 19,
		Cooldown = 5.5,
		SlowPct = 0.25,
		SlowDuration = 2.5,
		ClusterCount = 4,
		Stats = { Armor = 11, Power = 14, FireRate = 12, Speed = 12 },
	},
} :: { GrenadeDef }

-- 4 Direct Hangar Upgrade Tracks (displayed as 1/5 .. 5/5 on top-right of Hangar screen!)
Config.UpgradeTracks = {
	{
		Id = "BlasterPower",
		Name = "BLASTER",
		ShortLabel = "BLASTER",
		Color = Color3.fromRGB(242, 92, 84),
		MaxLevel = 4,
		Costs = { 150, 380, 850, 1800 },
		PerLevelLabel = "+20% Damage",
	},
	{
		Id = "RapidFire",
		Name = "FIRE RATE",
		ShortLabel = "FIRE RATE",
		Color = Color3.fromRGB(255, 208, 68),
		MaxLevel = 4,
		Costs = { 150, 380, 850, 1800 },
		PerLevelLabel = "+14% Fire Rate",
	},
	{
		Id = "DefenderArmor",
		Name = "VEST ARMOR",
		ShortLabel = "VEST ARMOR",
		Color = Color3.fromRGB(56, 182, 255),
		MaxLevel = 4,
		Costs = { 150, 380, 850, 1800 },
		PerLevelLabel = "+45 Max HP",
	},
	{
		Id = "ShelterCore",
		Name = "BASE TECH",
		ShortLabel = "BASE TECH",
		Color = Color3.fromRGB(116, 228, 104),
		MaxLevel = 4,
		Costs = { 150, 380, 850, 1800 },
		PerLevelLabel = "+25% Base & Turrets",
	},
} :: { UpgradeTrackDef }

-- 4 Upgradable 3D Shelter Base Defense Tracks (built physically across Grand Avenue!)
Config.ShelterWallHP = { 650, 1200, 1950, 3000 }
Config.ShelterTurretDamage = {
	LeftTurret = { 18, 30, 48 },
	RightTurret = { 20, 34, 54 },
}
Config.ShelterTurretInterval = {
	LeftTurret = { 0.62, 0.48, 0.36 },
	RightTurret = { 0.58, 0.45, 0.34 },
}
Config.ShelterShockDps = { 14, 26, 42 }
Config.ShelterHealPerSec = { 4, 10, 17, 25 } -- index 1 = Lv 0 base shelter heal, 2..4 = Lv 1..3
Config.ShelterRepairCost = 120

Config.ShelterTracks = {
	{
		Id = "WallLevel",
		Name = "BARRICADE WALL",
		IconTag = "WALL",
		Color = Color3.fromRGB(82, 176, 255),
		StartLevel = 1,
		MaxLevel = 4,
		Costs = { 350, 950, 2400 },
		TierNames = { "Lv.1 Sandbag Line", "Lv.2 Concrete Barriers", "Lv.3 Steel Bastion", "Lv.4 Energy Forcefield" },
		Summary = "Blocks zombies outside your shelter",
	},
	{
		Id = "LeftTurret",
		Name = "WEST SENTRY",
		IconTag = "GUN 1",
		Color = Color3.fromRGB(255, 196, 68),
		StartLevel = 0,
		MaxLevel = 3,
		Costs = { 450, 900, 1900 },
		TierNames = { "Not Built", "Lv.1 Auto-Sentry", "Lv.2 Twin-Pulse Sentry", "Lv.3 Heavy Laser Sentry" },
		Summary = "Auto-aims & shoots approaching zombies",
	},
	{
		Id = "RightTurret",
		Name = "EAST SENTRY",
		IconTag = "GUN 2",
		Color = Color3.fromRGB(248, 108, 88),
		StartLevel = 0,
		MaxLevel = 3,
		Costs = { 750, 1350, 2500 },
		TierNames = { "Not Built", "Lv.1 Auto-Sentry", "Lv.2 Twin-Pulse Sentry", "Lv.3 Heavy Laser Sentry" },
		Summary = "Second 3D auto-turret for crossfire",
	},
	{
		Id = "ShockTrap",
		Name = "SHOCK & MEDIC",
		IconTag = "ZAP",
		Color = Color3.fromRGB(98, 236, 168),
		StartLevel = 0,
		MaxLevel = 3,
		Costs = { 550, 1150, 2200 },
		TierNames = { "Not Built", "Lv.1 Shock Strip + Medic", "Lv.2 High-Volt Grid", "Lv.3 Tesla Defense Field" },
		Summary = "Zaps & slows zombies + heals defenders",
	},
} :: { ShelterTrackDef }

-- Supply Boxes (SHOP -> BOXES tab: 6 crisp drops across Blasters, Vests, and Grenades; 100% total!)
Config.CratePrices = {
	OneBoxCash = 650,
	ThreeBoxesCash = 1750,
	TenBoxesCash = 5400,
}

Config.CrateDrops = {
	{
		Kind = "Weapon",
		ItemId = "PlasmaScattergun",
		Name = "Shotgun",
		Rarity = "RARE",
		Weight = 32,
		OddsLabel = "32%",
		DuplicateCash = 500,
	},
	{
		Kind = "Armor",
		ItemId = "RiotVest",
		Name = "SWAT Vest",
		Rarity = "RARE",
		Weight = 28,
		OddsLabel = "28%",
		DuplicateCash = 500,
	},
	{
		Kind = "Grenade",
		ItemId = "CryoGrenade",
		Name = "Cryo Bomb",
		Rarity = "RARE",
		Weight = 16,
		OddsLabel = "16%",
		DuplicateCash = 650,
	},
	{
		Kind = "Weapon",
		ItemId = "HeavyPulseRifle",
		Name = "Minigun",
		Rarity = "EPIC",
		Weight = 11,
		OddsLabel = "11%",
		DuplicateCash = 1400,
	},
	{
		Kind = "Armor",
		ItemId = "JuggernautVest",
		Name = "Heavy Plate",
		Rarity = "EPIC",
		Weight = 9,
		OddsLabel = "9%",
		DuplicateCash = 1300,
	},
	{
		Kind = "Weapon",
		ItemId = "OmegaDisruptor",
		Name = "Omega Rail",
		Rarity = "GODLY",
		Weight = 4,
		OddsLabel = "4%",
		DuplicateCash = 3500,
	},
} :: { CrateDropDef }

-- 7-Card Rewards Modal
Config.RewardCards = {
	{ Index = 1, Title = "DAY 1", Subtitle = "$500", RequiredStage = 0, CashReward = 500, CrateReward = 0, IsGrandPrize = false },
	{ Index = 2, Title = "STAGE 1", Subtitle = "$800", RequiredStage = 1, CashReward = 800, CrateReward = 0, IsGrandPrize = false },
	{ Index = 3, Title = "STAGE 2", Subtitle = "1 BOX", RequiredStage = 2, CashReward = 0, CrateReward = 1, IsGrandPrize = false },
	{ Index = 4, Title = "STAGE 3", Subtitle = "$1,800", RequiredStage = 3, CashReward = 1800, CrateReward = 0, IsGrandPrize = false },
	{ Index = 5, Title = "STAGE 5", Subtitle = "1 BOX + $2.5K", RequiredStage = 5, CashReward = 2500, CrateReward = 1, IsGrandPrize = false },
	{ Index = 6, Title = "STAGE 7", Subtitle = "$5,000", RequiredStage = 7, CashReward = 5000, CrateReward = 0, IsGrandPrize = false },
	{ Index = 7, Title = "STAGE 10", Subtitle = "2 BOXES + $10,000", RequiredStage = 10, CashReward = 10000, CrateReward = 2, IsGrandPrize = true },
} :: { RewardCardDef }

Config.FreeGift = {
	CashReward = 600,
	CrateReward = 1,
}

-- SHOP -> PREMIUM (live Universe 10794658101 GamePasses & verified Robux prices)
Config.PremiumCards = {
	{
		Id = "ApexCommanderWarRig",
		Name = "Apex Exo-Rig",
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
		MultiplierTag = "Twin Beam",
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

-- SHOP -> CASH (live Universe 10794658101 Developer Products & verified Robux prices)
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

function Config.getStageDefinition(stage: number): {
	Stage: number,
	Title: string,
	TotalZombies: number,
	MaxAlive: number,
	ClearBonusCash: number,
	ClearBonusXP: number,
	HasBoss: boolean,
}
	local s = math.max(1, math.floor(stage))
	local hasBoss = (s % 5 == 0)
	local total = if s == 1 then 4 elseif s == 2 then 6 elseif s == 3 then 8 else math.min(20, 6 + s * 2)
	if hasBoss then
		total = math.max(6, math.min(16, 5 + s))
	end
	local bonusCash = 260 + s * 125 + (if hasBoss then 800 else 0)
	local bonusXP = 65 + s * 35 + (if hasBoss then 180 else 0)
	local sectorNames = { "GRAND AVE", "QUARANTINE LINE", "CENTRAL PLAZA", "NORTH BLOCKADE", "MUTANT SIEGE" }
	local sector = sectorNames[((s - 1) % #sectorNames) + 1]
	return {
		Stage = s,
		Title = string.format("STAGE %d - %s", s, sector),
		TotalZombies = total,
		MaxAlive = if s == 1 then 2 elseif s == 2 then 3 else math.min(9, 3 + math.floor(s * 0.85)),
		ClearBonusCash = bonusCash,
		ClearBonusXP = bonusXP,
		HasBoss = hasBoss,
	}
end

function Config.getXpForNextLevel(level: number): number
	return math.floor(150 + (level - 1) * 90)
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
	local stepIdx = (currentLevel - t.StartLevel) + 1
	return t.Costs[stepIdx] or 999999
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

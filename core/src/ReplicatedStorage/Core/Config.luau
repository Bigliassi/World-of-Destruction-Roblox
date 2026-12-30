--!strict
-- Simplified, high-polish configuration for World of Destruction: Alien City Defense.
-- 4 distinct Defender Vehicles (with Cash Multipliers), 4 distinct 3D Blasters,
-- 4 direct Hangar Upgrade tracks (1/5..5/5), Defender Crates, 7 Rewards cards, and live Universe 10794658101 Robux IDs.

local Config = {}

export type RarityId = "COMMON" | "RARE" | "EPIC" | "GODLY"

export type AlienArchetype = {
	Id: string,
	DisplayName: string,
	MaxHealth: number,
	WalkSpeed: number,
	AttackRange: number,
	AttackHitRange: number,
	AttackDamage: number,
	AttackWindup: number,
	AttackCooldown: number,
	Coins: number,
	XP: number,
	IsBoss: boolean,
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

export type VehicleDef = {
	Id: string,
	Name: string,
	Rarity: RarityId,
	CashMultiplier: number,
	Tagline: string,
	CostCoins: number,
	GamePassId: number?,
	PriceRobux: number?,
	BonusHealth: number,
	RamDamage: number,
	Stats: SegmentedStats,
}

export type UpgradeTrackDef = {
	Id: string,
	Name: string,
	ShortLabel: string,
	Color: Color3,
	MaxLevel: number, -- internal upgrades 0..4 => displayed 1/5..5/5
	Costs: { number },
	PerLevelLabel: string,
}

export type CrateDropDef = {
	Kind: "Vehicle" | "Weapon",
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
	RequiredStage: number, -- 0 = immediately unlocked on Day 1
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
	PreviewKind: "Vehicle" | "Weapon",
	PreviewId: string,
	GamePassId: number,
	PriceRobux: number,
	Stats: SegmentedStats,
}

Config.RarityColors = {
	COMMON = Color3.fromRGB(168, 182, 204),
	RARE = Color3.fromRGB(64, 178, 255),
	EPIC = Color3.fromRGB(188, 104, 255),
	GODLY = Color3.fromRGB(255, 94, 94),
} :: { [string]: Color3 }

Config.AlienDefaults = {
	AggroRange = 320,
	DirectChaseRange = 110,
	RepathInterval = 0.6,
	HitReactCooldown = 0.35,
	CorpseTime = 2.0,
	FadeTime = 0.7,
}

Config.Aliens = {
	AlienScout = {
		Id = "AlienScout",
		DisplayName = "Alien Scout",
		MaxHealth = 60,
		WalkSpeed = 8.4,
		AttackRange = 5.5,
		AttackHitRange = 7.0,
		AttackDamage = 5,
		AttackWindup = 0.42,
		AttackCooldown = 1.75,
		Coins = 55,
		XP = 30,
		IsBoss = false,
	},
	AlienStalker = {
		Id = "AlienStalker",
		DisplayName = "Void Stalker",
		MaxHealth = 120,
		WalkSpeed = 13.0,
		AttackRange = 5.8,
		AttackHitRange = 7.4,
		AttackDamage = 12,
		AttackWindup = 0.32,
		AttackCooldown = 1.25,
		Coins = 75,
		XP = 40,
		IsBoss = false,
	},
	AlienBrute = {
		Id = "AlienBrute",
		DisplayName = "Armored Brute",
		MaxHealth = 260,
		WalkSpeed = 8.6,
		AttackRange = 6.8,
		AttackHitRange = 8.5,
		AttackDamage = 20,
		AttackWindup = 0.45,
		AttackCooldown = 1.70,
		Coins = 140,
		XP = 80,
		IsBoss = false,
	},
	AlienOverlord = {
		Id = "AlienOverlord",
		DisplayName = "ALIEN OVERLORD",
		MaxHealth = 920,
		WalkSpeed = 9.4,
		AttackRange = 8.5,
		AttackHitRange = 11.0,
		AttackDamage = 26,
		AttackWindup = 0.52,
		AttackCooldown = 2.00,
		Coins = 600,
		XP = 300,
		IsBoss = true,
	},
} :: { [string]: AlienArchetype }

Config.Player = {
	RespawnTime = 2.5,
	TeamName = "Defenders",
	StartingCoins = 250,
	BaseHealth = 110,
	BaseWalkSpeed = 16,
}

Config.Animations = {
	Idle = "rbxassetid://114765919487108",
	Walk = "rbxassetid://137093818603746",
	Attack = "rbxassetid://108622448826675",
	Hit = "rbxassetid://85674196797870",
	Death = "rbxassetid://118842336357426",
}

-- 4 Iconic Defender Vehicles (each visually distinct + increases Cash Multiplier!)
Config.Vehicles = {
	{
		Id = "CivicSedan",
		Name = "Ranger",
		Rarity = "COMMON",
		CashMultiplier = 1.0,
		Tagline = "Balanced city patrol cruiser",
		CostCoins = 0,
		BonusHealth = 0,
		RamDamage = 65,
		Stats = { Armor = 5, Power = 5, FireRate = 6, Speed = 7 },
	},
	{
		Id = "ReconBuggy",
		Name = "Striker",
		Rarity = "RARE",
		CashMultiplier = 1.4,
		Tagline = "Agile off-curb assault buggy",
		CostCoins = 1200,
		BonusHealth = 35,
		RamDamage = 95,
		Stats = { Armor = 7, Power = 8, FireRate = 9, Speed = 10 },
	},
	{
		Id = "ResponderTruck",
		Name = "Titan",
		Rarity = "EPIC",
		CashMultiplier = 1.8,
		Tagline = "Heavy armored alien crusher",
		CostCoins = 4200,
		BonusHealth = 85,
		RamDamage = 160,
		Stats = { Armor = 12, Power = 12, FireRate = 9, Speed = 8 },
	},
	{
		Id = "CyberInterceptor",
		Name = "Colossus",
		Rarity = "GODLY",
		CashMultiplier = 2.5,
		Tagline = "Apex armored cyber flagship",
		CostCoins = 14000,
		GamePassId = 2134036319,
		PriceRobux = 249,
		BonusHealth = 160,
		RamDamage = 230,
		Stats = { Armor = 14, Power = 14, FireRate = 13, Speed = 13 },
	},
} :: { VehicleDef }

-- 4 Iconic 3D Blasters
Config.Weapons = {
	{
		Id = "AutoBlaster",
		Name = "Pulse Rifle",
		Rarity = "COMMON",
		Tagline = "Full-auto starter carbine",
		CostCoins = 0,
		BaseDamage = 22,
		BaseRateOfFire = 600,
		Stats = { Armor = 5, Power = 5, FireRate = 8, Speed = 9 },
	},
	{
		Id = "PlasmaScattergun",
		Name = "Scattergun",
		Rarity = "RARE",
		Tagline = "6-bolt close-range alien shredder",
		CostCoins = 950,
		BaseDamage = 19,
		BaseRateOfFire = 135,
		Stats = { Armor = 7, Power = 10, FireRate = 6, Speed = 8 },
	},
	{
		Id = "HeavyPulseRifle",
		Name = "Gatling Pulse",
		Rarity = "EPIC",
		Tagline = "48-round rapid suppression rifle",
		CostCoins = 3200,
		BaseDamage = 32,
		BaseRateOfFire = 740,
		Stats = { Armor = 10, Power = 11, FireRate = 13, Speed = 9 },
	},
	{
		Id = "OmegaDisruptor",
		Name = "Omega Rail",
		Rarity = "GODLY",
		Tagline = "Twin-beam godly alien annihilator",
		CostCoins = 12000,
		GamePassId = 2133493837,
		PriceRobux = 399,
		BaseDamage = 72,
		BaseRateOfFire = 560,
		Stats = { Armor = 13, Power = 14, FireRate = 13, Speed = 13 },
	},
} :: { WeaponDef }

-- 4 Direct Hangar Upgrade Bars (displayed as 1/5 .. 5/5 on top-right of Hangar screen!)
Config.UpgradeTracks = {
	{
		Id = "BlasterPower",
		Name = "BLASTER",
		ShortLabel = "BLASTER",
		Color = Color3.fromRGB(242, 92, 84),
		MaxLevel = 4, -- 0..4 => shown as 1/5..5/5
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
		Name = "ARMOR",
		ShortLabel = "ARMOR",
		Color = Color3.fromRGB(56, 182, 255),
		MaxLevel = 4,
		Costs = { 150, 380, 850, 1800 },
		PerLevelLabel = "+45 Max HP",
	},
	{
		Id = "TurboEngine",
		Name = "ENGINE",
		ShortLabel = "ENGINE",
		Color = Color3.fromRGB(116, 228, 104),
		MaxLevel = 4,
		Costs = { 150, 380, 850, 1800 },
		PerLevelLabel = "+25% Ram Power",
	},
} :: { UpgradeTrackDef }

-- Defender Boxes (SHOP -> BOXES tab, matching IMG_1953)
Config.CratePrices = {
	OneBoxCash = 650,
	ThreeBoxesCash = 1750,
	TenBoxesCash = 5400,
}

Config.CrateDrops = {
	{
		Kind = "Vehicle",
		ItemId = "ReconBuggy",
		Name = "Striker",
		Rarity = "RARE",
		Weight = 44,
		OddsLabel = "44%",
		DuplicateCash = 500,
	},
	{
		Kind = "Weapon",
		ItemId = "PlasmaScattergun",
		Name = "Scattergun",
		Rarity = "RARE",
		Weight = 28,
		OddsLabel = "28%",
		DuplicateCash = 500,
	},
	{
		Kind = "Vehicle",
		ItemId = "ResponderTruck",
		Name = "Titan",
		Rarity = "EPIC",
		Weight = 15,
		OddsLabel = "15%",
		DuplicateCash = 1100,
	},
	{
		Kind = "Weapon",
		ItemId = "HeavyPulseRifle",
		Name = "Gatling Pulse",
		Rarity = "EPIC",
		Weight = 9,
		OddsLabel = "9%",
		DuplicateCash = 1200,
	},
	{
		Kind = "Vehicle",
		ItemId = "CyberInterceptor",
		Name = "Colossus",
		Rarity = "GODLY",
		Weight = 2,
		OddsLabel = "2%",
		DuplicateCash = 3000,
	},
	{
		Kind = "Weapon",
		ItemId = "OmegaDisruptor",
		Name = "Omega Rail",
		Rarity = "GODLY",
		Weight = 2,
		OddsLabel = "2%",
		DuplicateCash = 3000,
	},
} :: { CrateDropDef }

-- 7-Card Rewards Modal (matching IMG_1949)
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

-- SHOP -> PREMIUM (3 hero vertical cards matching IMG_1952, wired to live Universe 10794658101 GamePasses)
Config.PremiumCards = {
	{
		Id = "ExoticCyberHover",
		Name = "Colossus",
		Rarity = "GODLY",
		MultiplierTag = "x2.5 Cash",
		PreviewKind = "Vehicle",
		PreviewId = "CyberInterceptor",
		GamePassId = 2134036319,
		PriceRobux = 249,
		Stats = { Armor = 14, Power = 14, FireRate = 13, Speed = 13 },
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
		MultiplierTag = "All + x2 Cash",
		PreviewKind = "Vehicle",
		PreviewId = "ResponderTruck",
		GamePassId = 2133958643,
		PriceRobux = 699,
		Stats = { Armor = 14, Power = 14, FireRate = 14, Speed = 14 },
	},
} :: { PremiumCardDef }

-- SHOP -> CASH (matching IMG_1951, wired to live Universe 10794658101 DevProducts)
Config.CashPacks = {
	{ Id = "CashPackStarter", Name = "$1,500", CashAmount = 1500, BonusTag = nil, ProductId = 3752829129, PriceRobux = 49 },
	{ Id = "TacticalSupplyCache", Name = "$3,800", CashAmount = 3800, BonusTag = "+25% MORE", ProductId = 3752829117, PriceRobux = 99 },
	{ Id = "CashPackPro", Name = "$9,500", CashAmount = 9500, BonusTag = "+55% MORE", ProductId = 3752829378, PriceRobux = 199 },
	{ Id = "WarlordMegaVault", Name = "$28,000", CashAmount = 28000, BonusTag = "+130% MORE", ProductId = 3752829124, PriceRobux = 499 },
} :: { CashPackDef }

function Config.getStageDefinition(stage: number): {
	Stage: number,
	Title: string,
	TotalAliens: number,
	MaxAlive: number,
	ClearBonusCash: number,
	ClearBonusXP: number,
	HasUFO: boolean,
	HasBoss: boolean,
}
	local s = math.max(1, math.floor(stage))
	local hasBoss = (s % 5 == 0)
	local hasUFO = (s >= 3 and (s % 2 == 1 or hasBoss))
	local total = if s == 1 then 4 elseif s == 2 then 6 else math.min(18, 5 + s * 2)
	if hasBoss then
		total = math.max(5, math.min(14, 4 + s))
	end
	local bonusCash = 250 + s * 120 + (if hasBoss then 750 else 0)
	local bonusXP = 60 + s * 35 + (if hasBoss then 160 else 0)
	local sectorNames = { "GRAND AVE", "MIDTOWN", "CENTRAL PLAZA", "NORTH BLVD", "OVERLORD SIEGE" }
	local sector = sectorNames[((s - 1) % #sectorNames) + 1]
	return {
		Stage = s,
		Title = string.format("STAGE %d • %s", s, sector),
		TotalAliens = total,
		MaxAlive = if s == 1 then 2 elseif s == 2 then 3 else math.min(8, 3 + math.floor(s * 0.8)),
		ClearBonusCash = bonusCash,
		ClearBonusXP = bonusXP,
		HasUFO = hasUFO,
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
	local c = t.Costs[currentLevel + 1]
	return c or 999999
end

function Config.getWeapon(id: string): WeaponDef?
	for _, w in Config.Weapons do
		if w.Id == id then
			return w
		end
	end
	return nil
end

function Config.getVehicle(id: string): VehicleDef?
	for _, v in Config.Vehicles do
		if v.Id == id then
			return v
		end
	end
	return nil
end

return Config

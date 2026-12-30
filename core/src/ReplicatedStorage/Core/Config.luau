--!strict
-- High-polish configuration for World of Destruction: Alien Crystal Defense.
-- 5 high-detail 3D Blasters (with 2.0x-2.2x Headshots), 4 avatar-safe 3D Energy Shield Harnesses,
-- 3 3D Sci-Fi Grenades, 4 permanent Armory Upgrade tracks, 54 total levels of 360° Elevated Base Upgrades,
-- 5 Biomechanical 3D Alien Invader species (Crystal-Stealing AI), 5-Stage Boss Checkpoints,
-- and live Universe 10794658101 Robux GamePasses + Developer Products.

local Config = {}

export type RarityId = "COMMON" | "RARE" | "EPIC" | "GODLY"
export type ItemCategory = "Weapon" | "Armor" | "Grenade"
export type AttackDirection = "North" | "South" | "East" | "West"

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
	Rarity: RarityId,
	Tagline: string,
	CostCoins: number,
	GamePassId: number?,
	PriceRobux: number?,
	BaseDamage: number,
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

-- Leo's Plaza 360° Elevated Fortress Coordinates
Config.Fortress = {
	CenterX = 284.0,
	CenterZ = 198.0,
	GroundY = 1.76,
	DeckY = 10.20,
	WallHalfSpan = 25.0, -- 50x50 perimeter square around (284, 198)
	VaultGrabRadius = 6.8,
	CrystalEscapeRadius = 66.0, -- 41 studs outside the 25-stud wall line!
	MoatInnerRadius = 25.6,
	MoatOuterBase = 31.5,
	SecondChanceProductId = 3752829129,
	SecondChanceRobux = 49,
}

Config.AlienDefaults = {
	AggroRange = 360,
	DirectChaseRange = 150,
	RepathInterval = 0.55,
	HitReactCooldown = 0.35,
	CorpseTime = 1.6,
	FadeTime = 0.5,
}

-- 5 Biomechanical 3D Alien Invader Species (Crystal-Stealing Horde!)
Config.Zombies = {
	WalkerZombie = {
		Id = "WalkerZombie",
		DisplayName = "Alien Drone",
		MaxHealth = 68,
		WalkSpeed = 8.4,
		ThiefCarrySpeed = 7.4,
		AttackRange = 5.4,
		AttackHitRange = 6.8,
		AttackDamage = 8,
		WallDamage = 13,
		RangedDamage = 0,
		RangedCooldown = 99,
		AttackWindup = 0.38,
		AttackCooldown = 1.50,
		Coins = 55,
		XP = 32,
		IsBoss = false,
		AcidSplash = false,
		CanStealCrystal = true,
	},
	RunnerZombie = {
		Id = "RunnerZombie",
		DisplayName = "Raptor Thief",
		MaxHealth = 96,
		WalkSpeed = 13.8,
		ThiefCarrySpeed = 10.4,
		AttackRange = 5.4,
		AttackHitRange = 6.8,
		AttackDamage = 10,
		WallDamage = 16,
		RangedDamage = 0,
		RangedCooldown = 99,
		AttackWindup = 0.28,
		AttackCooldown = 1.15,
		Coins = 80,
		XP = 45,
		IsBoss = false,
		AcidSplash = false,
		CanStealCrystal = true,
	},
	ArmoredZombie = {
		Id = "ArmoredZombie",
		DisplayName = "Alien Vanguard",
		MaxHealth = 260,
		WalkSpeed = 8.2,
		ThiefCarrySpeed = 6.8,
		AttackRange = 6.2,
		AttackHitRange = 7.8,
		AttackDamage = 18,
		WallDamage = 32,
		RangedDamage = 0,
		RangedCooldown = 99,
		AttackWindup = 0.44,
		AttackCooldown = 1.55,
		Coins = 140,
		XP = 78,
		IsBoss = false,
		AcidSplash = false,
		CanStealCrystal = true,
	},
	ToxicZombie = {
		Id = "ToxicZombie",
		DisplayName = "Venom Spitter",
		MaxHealth = 180,
		WalkSpeed = 9.6,
		ThiefCarrySpeed = 8.0,
		AttackRange = 5.8,
		AttackHitRange = 7.4,
		AttackDamage = 14,
		WallDamage = 20,
		RangedDamage = 9,
		RangedCooldown = 4.6,
		AttackWindup = 0.36,
		AttackCooldown = 1.45,
		Coins = 125,
		XP = 70,
		IsBoss = false,
		AcidSplash = true,
		CanStealCrystal = true,
	},
	MutantBoss = {
		Id = "MutantBoss",
		DisplayName = "ALIEN OVERLORD",
		MaxHealth = 1150,
		WalkSpeed = 9.0,
		ThiefCarrySpeed = 7.2,
		AttackRange = 8.4,
		AttackHitRange = 10.8,
		AttackDamage = 26,
		WallDamage = 65,
		RangedDamage = 16,
		RangedCooldown = 4.0,
		AttackWindup = 0.48,
		AttackCooldown = 1.85,
		Coins = 750,
		XP = 360,
		IsBoss = true,
		AcidSplash = false,
		CanStealCrystal = true,
	},
} :: { [string]: ZombieArchetype }

Config.Aliens = Config.Zombies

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

-- 5 Cohesive High-Detail 3D Sci-Fi Blasters (2.0x - 2.2x Headshot Damage!)
Config.Weapons = {
	{
		Id = "AutoBlaster",
		Name = "Pulse Carbine",
		Rarity = "COMMON",
		Tagline = "Tactical cyan-core rifle (2x Headshot)",
		CostCoins = 0,
		BaseDamage = 22,
		BaseRateOfFire = 600,
		HeadshotMultiplier = 2.0,
		Stats = { Armor = 5, Power = 5, FireRate = 8, Speed = 9 },
	},
	{
		Id = "PlasmaScattergun",
		Name = "Plasma Shotgun",
		Rarity = "RARE",
		Tagline = "6-pellet heavy plasma shredder",
		CostCoins = 850,
		BaseDamage = 19,
		BaseRateOfFire = 150,
		HeadshotMultiplier = 2.0,
		Stats = { Armor = 7, Power = 10, FireRate = 6, Speed = 8 },
	},
	{
		Id = "BurstBlaster",
		Name = "Cryo Vector",
		Rarity = "RARE",
		Tagline = "High-RPM frost SMG (2x Headshot)",
		CostCoins = 1900,
		BaseDamage = 26,
		BaseRateOfFire = 790,
		HeadshotMultiplier = 2.0,
		Stats = { Armor = 8, Power = 8, FireRate = 12, Speed = 11 },
	},
	{
		Id = "HeavyPulseRifle",
		Name = "Laser Gatling",
		Rarity = "EPIC",
		Tagline = "Multi-barrel rotary plasma cannon",
		CostCoins = 4800,
		BaseDamage = 35,
		BaseRateOfFire = 850,
		HeadshotMultiplier = 2.0,
		Stats = { Armor = 11, Power = 12, FireRate = 14, Speed = 8 },
	},
	{
		Id = "OmegaDisruptor",
		Name = "Omega Railgun",
		Rarity = "GODLY",
		Tagline = "Twin-rail sniper cannon (2.2x Headshot!)",
		CostCoins = 14000,
		GamePassId = 2133493837,
		PriceRobux = 399,
		BaseDamage = 78,
		BaseRateOfFire = 560,
		HeadshotMultiplier = 2.2,
		Stats = { Armor = 13, Power = 14, FireRate = 13, Speed = 13 },
	},
} :: { WeaponDef }

-- 4 Sleek Avatar-Safe 3D Energy Shield Harnesses (Waist Belt + Back Reactor — never covers avatar face/clothes!)
Config.Armors = {
	{
		Id = "ScoutVest",
		Name = "Recon Belt",
		Rarity = "COMMON",
		CashMultiplier = 1.0,
		Tagline = "Sleek tactical shield belt",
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
		Tagline = "+65 Shield HP & x1.3 Cash",
		CostCoins = 950,
		BonusHealth = 65,
		WalkSpeedBonus = 0.8,
		Stats = { Armor = 8, Power = 7, FireRate = 8, Speed = 9 },
	},
	{
		Id = "JuggernautVest",
		Name = "Titan Aegis",
		Rarity = "EPIC",
		CashMultiplier = 1.7,
		Tagline = "+150 Shield HP & x1.7 Cash",
		CostCoins = 3600,
		BonusHealth = 150,
		WalkSpeedBonus = 1.4,
		Stats = { Armor = 12, Power = 10, FireRate = 10, Speed = 10 },
	},
	{
		Id = "ExoArmor",
		Name = "Apex Exo-Core",
		Rarity = "GODLY",
		CashMultiplier = 2.5,
		Tagline = "+260 Shield HP & x2.5 Cash",
		CostCoins = 12500,
		GamePassId = 2133918623,
		PriceRobux = 449,
		BonusHealth = 260,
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
		Damage = 175,
		Radius = 15,
		Cooldown = 6.8,
		SlowPct = 0,
		SlowDuration = 0,
		ClusterCount = 0,
		Stats = { Armor = 5, Power = 8, FireRate = 7, Speed = 8 },
	},
	{
		Id = "CryoGrenade",
		Name = "Cryo Canister",
		Rarity = "RARE",
		Tagline = "Freezes & slows crystal thieves 60%",
		CostCoins = 1500,
		Damage = 230,
		Radius = 17,
		Cooldown = 6.0,
		SlowPct = 0.60,
		SlowDuration = 4.6,
		ClusterCount = 0,
		Stats = { Armor = 9, Power = 10, FireRate = 10, Speed = 11 },
	},
	{
		Id = "PlasmaGrenade",
		Name = "Plasma Orb",
		Rarity = "EPIC",
		Tagline = "Singularity blast + 4 plasma sub-orbs",
		CostCoins = 4200,
		Damage = 380,
		Radius = 19,
		Cooldown = 5.4,
		SlowPct = 0.28,
		SlowDuration = 2.6,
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
		Name = "SHIELD HP",
		ShortLabel = "SHIELD HP",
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
		PerLevelLabel = "+25% Base & Start Lv",
	},
} :: { UpgradeTrackDef }

-- ============================================================================
-- 54 TOTAL LEVELS OF 360° ELEVATED FORTRESS UPGRADES (15 + 15 + 12 + 12 = 54!)
-- ============================================================================
Config.ShelterRepairCost = 140

Config.ShelterTracks = {
	{
		Id = "WallLevel",
		Name = "PERIMETER WALLS",
		IconTag = "WALL",
		PreviewAsset = "ConcreteBarrier",
		Color = Color3.fromRGB(82, 176, 255),
		StartLevel = 1,
		MaxLevel = 15,
		BaseCost = 180,
		CostGrowth = 1.32,
		Summary = "4-side fortress walls & laser gates blocking aliens from the Crystal Vault",
	},
	{
		Id = "TurretLevel",
		Name = "360 AUTO-TURRETS",
		IconTag = "GUNS",
		PreviewAsset = "SentryTurret",
		Color = Color3.fromRGB(255, 196, 68),
		StartLevel = 0,
		MaxLevel = 15,
		BaseCost = 260,
		CostGrowth = 1.30,
		Summary = "Lv.1-4 mounts 4 rooftop plasma turrets; Lv.5-15 boosts fire rate & damage",
	},
	{
		Id = "TrapLevel",
		Name = "360 SHOCK MOAT",
		IconTag = "MOAT",
		PreviewAsset = "ShockMedicPod",
		Color = Color3.fromRGB(98, 236, 168),
		StartLevel = 0,
		MaxLevel = 12,
		BaseCost = 240,
		CostGrowth = 1.34,
		Summary = "Zaps & slows approaching aliens and fleeing Crystal Thieves on all 4 sides",
	},
	{
		Id = "CoreLevel",
		Name = "CRYSTAL VAULT",
		IconTag = "CORE",
		PreviewAsset = "PowerCrystal",
		Color = Color3.fromRGB(168, 124, 255),
		StartLevel = 1,
		MaxLevel = 12,
		BaseCost = 280,
		CostGrowth = 1.35,
		Summary = "Expands Vault from 5 to 8 Power Crystals, auto-repairs walls & heals squad",
	},
} :: { ShelterTrackDef }

function Config.getShelterTierTitle(trackId: string, level: number): string
	if trackId == "WallLevel" then
		if level <= 3 then
			return string.format("Lv.%d Sandbag Perimeter", level)
		elseif level <= 6 then
			return string.format("Lv.%d Concrete Bastion", level)
		elseif level <= 9 then
			return string.format("Lv.%d Titanium Plating", level)
		elseif level <= 12 then
			return string.format("Lv.%d Plasma Forcefield", level)
		else
			return string.format("Lv.%d Apex Aegis Wall", level)
		end
	elseif trackId == "TurretLevel" then
		if level == 0 then
			return "No Turrets Built"
		elseif level <= 4 then
			return string.format("Lv.%d (%d / 4 Corner Turrets)", level, level)
		elseif level <= 9 then
			return string.format("Lv.%d Twin-Plasma Array", level)
		elseif level <= 13 then
			return string.format("Lv.%d Overcharged Lasers", level)
		else
			return string.format("Lv.%d Omega Auto-Defense", level)
		end
	elseif trackId == "TrapLevel" then
		if level == 0 then
			return "No Moat Built"
		elseif level <= 4 then
			return string.format("Lv.%d Pulse Shock Ring", level)
		elseif level <= 8 then
			return string.format("Lv.%d Cryo-Tesla Moat", level)
		else
			return string.format("Lv.%d Storm Grid Field", level)
		end
	else
		local crystals = Config.getVaultMaxCrystals(level)
		return string.format("Lv.%d (%d Power Crystals)", level, crystals)
	end
end

function Config.getWallSideMaxHP(wallLevel: number, techLevel: number): number
	local lv = math.clamp(wallLevel, 1, 15)
	local base = math.floor(420 + (lv - 1) * 260 + math.pow(lv - 1, 1.85) * 42)
	return math.floor(base * (1 + techLevel * 0.25) + 0.5)
end

function Config.getActiveTurretCount(turretLevel: number): number
	if turretLevel <= 0 then
		return 0
	end
	return math.clamp(turretLevel, 1, 4)
end

function Config.getTurretStats(turretLevel: number, techLevel: number): (number, number, number)
	if turretLevel <= 0 then
		return 0, 1.0, 90
	end
	local bonusSteps = math.max(0, turretLevel - 1)
	local baseDmg = 15 + bonusSteps * 7.5
	local dmg = math.floor(baseDmg * (1 + techLevel * 0.25) + 0.5)
	local interval = math.clamp(0.68 - bonusSteps * 0.032, 0.21, 0.68)
	local range = math.min(140, 92 + bonusSteps * 3.5)
	return dmg, interval, range
end

function Config.getMoatStats(trapLevel: number, techLevel: number): (number, number, number)
	if trapLevel <= 0 then
		return 0, 1.0, Config.Fortress.MoatInnerRadius
	end
	local dps = (10 + trapLevel * 9.5) * (1 + techLevel * 0.25)
	local slowMult = math.clamp(0.76 - trapLevel * 0.032, 0.38, 0.76)
	local outerRadius = Config.Fortress.MoatOuterBase + math.min(9.0, trapLevel * 0.75)
	return dps, slowMult, outerRadius
end

function Config.getVaultMaxCrystals(coreLevel: number): number
	local lv = math.clamp(coreLevel, 1, 12)
	if lv >= 10 then
		return 8
	elseif lv >= 7 then
		return 7
	elseif lv >= 4 then
		return 6
	end
	return 5
end

function Config.getCoreBonuses(coreLevel: number): (number, number, number)
	local lv = math.clamp(coreLevel, 1, 12)
	local playerHealPerSec = 5 + (lv - 1) * 2.8
	local wallRegenPerSec = (lv - 1) * 3.6
	local thiefTetherMult = math.clamp(1.0 - (lv - 1) * 0.028, 0.68, 1.0)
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

function Config.getStageDirections(stage: number): { AttackDirection }
	local s = math.max(1, math.floor(stage))
	if s <= 2 then
		return { "North" }
	elseif s <= 4 then
		return { "North", "West", "East" }
	else
		return { "North", "South", "West", "East" }
	end
end

-- Supply Boxes
Config.CratePrices = {
	OneBoxCash = 650,
	ThreeBoxesCash = 1750,
	TenBoxesCash = 5400,
}

Config.CrateDrops = {
	{
		Kind = "Weapon",
		ItemId = "PlasmaScattergun",
		Name = "Plasma Gun",
		Rarity = "RARE",
		Weight = 32,
		OddsLabel = "32%",
		DuplicateCash = 500,
	},
	{
		Kind = "Armor",
		ItemId = "RiotVest",
		Name = "Pulse Shield",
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
		Name = "Laser Gatling",
		Rarity = "EPIC",
		Weight = 11,
		OddsLabel = "11%",
		DuplicateCash = 1400,
	},
	{
		Kind = "Armor",
		ItemId = "JuggernautVest",
		Name = "Titan Aegis",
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
		MultiplierTag = "2.2x Headshot",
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

function Config.getStageDefinition(stage: number): {
	Stage: number,
	Title: string,
	DirectionTag: string,
	TotalZombies: number,
	MaxAlive: number,
	ClearBonusCash: number,
	ClearBonusXP: number,
	HasBoss: boolean,
}
	local s = math.max(1, math.floor(stage))
	local hasBoss = (s % 5 == 0)
	local total = if s == 1 then 4 elseif s == 2 then 6 elseif s == 3 then 9 elseif s == 4 then 11 else math.min(24, 8 + s * 2)
	if hasBoss then
		total = math.max(8, math.min(20, 6 + s))
	end
	local bonusCash = 280 + s * 135 + (if hasBoss then 850 else 0)
	local bonusXP = 70 + s * 38 + (if hasBoss then 200 else 0)
	local dirs = Config.getStageDirections(s)
	local dirTag = if #dirs == 1 then "NORTH APPROACH" elseif #dirs == 3 then "3-SIDE FLANK" else "360 SIEGE"
	if hasBoss then
		dirTag = "OVERLORD 360 SIEGE"
	end
	return {
		Stage = s,
		Title = string.format("STAGE %d - %s", s, dirTag),
		DirectionTag = dirTag,
		TotalZombies = total,
		MaxAlive = if s == 1 then 2 elseif s == 2 then 3 elseif s <= 4 then 5 else math.min(10, 4 + math.floor(s * 0.85)),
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

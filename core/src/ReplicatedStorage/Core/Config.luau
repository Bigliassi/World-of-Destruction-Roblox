--!strict
-- Single source of truth for World of Destruction: Alien City Defense (Core Rebuild).
-- Covers alien archetypes, paced economy, 6 distinct 3D blasters, 6 official-physics vehicles,
-- 5 armor vests, 3x10 core upgrades, milestone ranks, and live Universe 10794658101 Robux IDs.

local Config = {}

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

export type WeaponDef = {
	Id: string,
	Name: string,
	Tagline: string,
	CostCoins: number,
	MinLevel: number,
	GamePassId: number?,
	PriceRobux: number?,
	BaseDamage: number,
	Stats: {
		Power: number,
		FireRate: number,
		Range: number,
		Handling: number,
	},
}

export type VehicleDef = {
	Id: string,
	Name: string,
	Tagline: string,
	CostCoins: number,
	MinLevel: number,
	GamePassId: number?,
	PriceRobux: number?,
	TopMph: number,
	RamDamage: number,
	Stats: {
		Speed: number,
		Armor: number,
		Ramming: number,
		Handling: number,
	},
}

export type ArmorDef = {
	Id: string,
	Name: string,
	Tagline: string,
	CostCoins: number,
	MinLevel: number,
	GamePassId: number?,
	PriceRobux: number?,
	BonusHealth: number,
}

export type UpgradeTrackDef = {
	Id: string,
	Name: string,
	Tagline: string,
	MaxLevel: number,
	BaseCost: number,
	CostGrowth: number,
	PerLevelLabel: string,
}

export type VipOfferDef = {
	Id: string,
	Name: string,
	Tagline: string,
	Kind: "GamePass" | "Product",
	RobloxId: number,
	PriceRobux: number,
	Badge: string,
}

Config.AlienDefaults = {
	AggroRange = 280,
	DirectChaseRange = 72,
	RepathInterval = 0.6,
	HitReactCooldown = 0.35,
	CorpseTime = 2.4,
	FadeTime = 0.8,
}

-- Keep legacy Config.Alien alias for simple lookups
Config.Alien = {
	MaxHealth = 75,
	WalkSpeed = 11,
	AttackRange = 5.5,
	AttackHitRange = 7,
	AttackDamage = 10,
	AttackWindup = 0.35,
	AttackCooldown = 1.4,
	AggroRange = 280,
	DirectChaseRange = 72,
	RepathInterval = 0.6,
	HitReactCooldown = 0.35,
	CorpseTime = 2.4,
	FadeTime = 0.8,
}

Config.Aliens = {
	AlienScout = {
		Id = "AlienScout",
		DisplayName = "Alien Scout",
		MaxHealth = 75,
		WalkSpeed = 10.5,
		AttackRange = 5.5,
		AttackHitRange = 7.0,
		AttackDamage = 9,
		AttackWindup = 0.36,
		AttackCooldown = 1.45,
		Coins = 28,
		XP = 22,
		IsBoss = false,
	},
	AlienStalker = {
		Id = "AlienStalker",
		DisplayName = "Void Stalker",
		MaxHealth = 115,
		WalkSpeed = 13.8,
		AttackRange = 5.8,
		AttackHitRange = 7.4,
		AttackDamage = 13,
		AttackWindup = 0.30,
		AttackCooldown = 1.20,
		Coins = 48,
		XP = 36,
		IsBoss = false,
	},
	AlienBrute = {
		Id = "AlienBrute",
		DisplayName = "Armored Brute",
		MaxHealth = 260,
		WalkSpeed = 8.8,
		AttackRange = 6.8,
		AttackHitRange = 8.5,
		AttackDamage = 22,
		AttackWindup = 0.45,
		AttackCooldown = 1.70,
		Coins = 95,
		XP = 75,
		IsBoss = false,
	},
	AlienOverlord = {
		Id = "AlienOverlord",
		DisplayName = "ALIEN OVERLORD",
		MaxHealth = 950,
		WalkSpeed = 9.6,
		AttackRange = 8.5,
		AttackHitRange = 11.0,
		AttackDamage = 28,
		AttackWindup = 0.52,
		AttackCooldown = 2.00,
		Coins = 360,
		XP = 280,
		IsBoss = true,
	},
} :: { [string]: AlienArchetype }

Config.Waves = {
	FirstWaveDelay = 4,
	BreakBetweenWaves = 12,
	BaseCount = 3,
	ExtraPerWave = 2,
	MaxAlive = 9,
	SpawnInterval = 1.35,
}

Config.Player = {
	RespawnTime = 3.5,
	TeamName = "Defenders",
	StartingCoins = 100,
	BaseHealth = 100,
	BaseWalkSpeed = 16,
	SafeHouseRegenPerSec = 22,
}

Config.Animations = {
	Idle = "rbxassetid://114765919487108",
	Walk = "rbxassetid://137093818603746",
	Attack = "rbxassetid://108622448826675",
	Hit = "rbxassetid://85674196797870",
	Death = "rbxassetid://118842336357426",
	HumanIdle = "rbxassetid://507766388",
	HumanWalk = "rbxassetid://507777826",
	HumanRun = "rbxassetid://507767714",
	HumanSit = "rbxassetid://2506281703",
	HumanWave = "rbxassetid://507770239",
	HumanCheer = "rbxassetid://507770677",
}

Config.Weapons = {
	{
		Id = "AutoBlaster",
		Name = "Defender Carbine",
		Tagline = "Balanced full-auto starter blaster",
		CostCoins = 0,
		MinLevel = 1,
		BaseDamage = 18,
		Stats = { Power = 24, FireRate = 68, Range = 62, Handling = 78 },
	},
	{
		Id = "BurstBlaster",
		Name = "Marksman Pulse",
		Tagline = "High-impact precision rifle",
		CostCoins = 350,
		MinLevel = 1,
		BaseDamage = 34,
		Stats = { Power = 42, FireRate = 48, Range = 78, Handling = 84 },
	},
	{
		Id = "PlasmaScattergun",
		Name = "Plasma Scattergun",
		Tagline = "6-bolt close-range alien shredder",
		CostCoins = 1100,
		MinLevel = 2,
		BaseDamage = 17, -- x6 bolts = 102 close burst
		Stats = { Power = 68, FireRate = 32, Range = 40, Handling = 70 },
	},
	{
		Id = "HeavyPulseRifle",
		Name = "Heavy Pulse Rifle",
		Tagline = "48-round rapid suppression cannon",
		CostCoins = 2800,
		MinLevel = 4,
		BaseDamage = 28,
		Stats = { Power = 58, FireRate = 88, Range = 74, Handling = 76 },
	},
	{
		Id = "CryoRailgun",
		Name = "Cryo Railgun",
		Tagline = "Extreme hyper-velocity boss piercer",
		CostCoins = 6800,
		MinLevel = 6,
		BaseDamage = 135,
		Stats = { Power = 94, FireRate = 28, Range = 98, Handling = 68 },
	},
	{
		Id = "OmegaDisruptor",
		Name = "Omega Disruptor",
		Tagline = "Twin-beam apex alien annihilator",
		CostCoins = 16500,
		MinLevel = 9,
		GamePassId = 2133493837,
		PriceRobux = 399,
		BaseDamage = 68, -- x2 beams = 136 rapid auto
		Stats = { Power = 100, FireRate = 82, Range = 92, Handling = 92 },
	},
} :: { WeaponDef }

Config.Vehicles = {
	{
		Id = "CivicSedan",
		Name = "City Sedan",
		Tagline = "Nimble everyday Leo's City cruiser",
		CostCoins = 0,
		MinLevel = 1,
		TopMph = 75,
		RamDamage = 55,
		Stats = { Speed = 52, Armor = 45, Ramming = 42, Handling = 82 },
	},
	{
		Id = "ReconBuggy",
		Name = "Recon Dune Buggy",
		Tagline = "Off-curb suspension & fast cornering",
		CostCoins = 650,
		MinLevel = 2,
		TopMph = 88,
		RamDamage = 75,
		Stats = { Speed = 66, Armor = 52, Ramming = 56, Handling = 90 },
	},
	{
		Id = "ResponderTruck",
		Name = "Heavy Rescue Truck",
		Tagline = "Reinforced bumper crushes Alien Brutes",
		CostCoins = 1850,
		MinLevel = 3,
		TopMph = 82,
		RamDamage = 135,
		Stats = { Speed = 60, Armor = 88, Ramming = 92, Handling = 68 },
	},
	{
		Id = "PoliceCruiser",
		Name = "Metro Police Cruiser",
		Tagline = "Pursuit-tuned interceptor V8",
		CostCoins = 4200,
		MinLevel = 5,
		TopMph = 104,
		RamDamage = 110,
		Stats = { Speed = 80, Armor = 76, Ramming = 78, Handling = 86 },
	},
	{
		Id = "ApexSupercar",
		Name = "Nebula Supercar",
		Tagline = "Carbon twin-turbo street rocket",
		CostCoins = 9800,
		MinLevel = 7,
		GamePassId = 2133892540,
		PriceRobux = 199,
		TopMph = 124,
		RamDamage = 130,
		Stats = { Speed = 94, Armor = 78, Ramming = 84, Handling = 94 },
	},
	{
		Id = "CyberInterceptor",
		Name = "Cyber Interceptor",
		Tagline = "Apex armored hyper-pursuit flagship",
		CostCoins = 22000,
		MinLevel = 10,
		GamePassId = 2134036319,
		PriceRobux = 249,
		TopMph = 135,
		RamDamage = 175,
		Stats = { Speed = 100, Armor = 96, Ramming = 100, Handling = 98 },
	},
} :: { VehicleDef }

Config.Armors = {
	{
		Id = "RecruitVest",
		Name = "Street Jacket",
		Tagline = "Standard civilian defender gear",
		CostCoins = 0,
		MinLevel = 1,
		BonusHealth = 0,
	},
	{
		Id = "TacticalVest",
		Name = "Light Patrol Vest",
		Tagline = "+35 Max Health against alien claws",
		CostCoins = 450,
		MinLevel = 1,
		BonusHealth = 35,
	},
	{
		Id = "KevlarDefender",
		Name = "Responder Kevlar",
		Tagline = "+75 Max Health & reinforced plates",
		CostCoins = 1500,
		MinLevel = 3,
		BonusHealth = 75,
	},
	{
		Id = "TitanPlate",
		Name = "Titan Alloy Rig",
		Tagline = "+130 Max Health heavy assault rig",
		CostCoins = 4500,
		MinLevel = 5,
		BonusHealth = 130,
	},
	{
		Id = "ApexExoArmor",
		Name = "Apex Exo-Suit",
		Tagline = "+200 Max Health commander shield suit",
		CostCoins = 11000,
		MinLevel = 8,
		GamePassId = 2133918623,
		PriceRobux = 299,
		BonusHealth = 200,
	},
} :: { ArmorDef }

Config.UpgradeTracks = {
	{
		Id = "WeaponPower",
		Name = "Plasma Overcharge",
		Tagline = "Boosts damage on every blaster",
		MaxLevel = 10,
		BaseCost = 250,
		CostGrowth = 1.55,
		PerLevelLabel = "+6% Blaster Damage / Lv",
	},
	{
		Id = "SprintBoots",
		Name = "Agile Boots",
		Tagline = "Move faster to dodge & rescue citizens",
		MaxLevel = 10,
		BaseCost = 220,
		CostGrowth = 1.50,
		PerLevelLabel = "+5% Move Speed / Lv",
	},
	{
		Id = "CoinMagnet",
		Name = "Bounty Extractor",
		Tagline = "Earn extra Coins from waves & rescues",
		MaxLevel = 10,
		BaseCost = 280,
		CostGrowth = 1.58,
		PerLevelLabel = "+7% Bonus Coins / Lv",
	},
} :: { UpgradeTrackDef }

-- Live Universe 10794658101 GamePasses & Developer Products
Config.VipOffers = {
	{
		Id = "DoubleCash",
		Name = "2X Coins & XP Pass",
		Tagline = "Permanent 2X Coins & 2X XP from all waves, rescues & raids",
		Kind = "GamePass",
		RobloxId = 2134084334,
		PriceRobux = 149,
		Badge = "PERMANENT 2X",
	},
	{
		Id = "OmegaDisruptorPass",
		Name = "Omega Disruptor Pass",
		Tagline = "Instantly unlocks the twin-beam Omega Disruptor super-blaster",
		Kind = "GamePass",
		RobloxId = 2133493837,
		PriceRobux = 399,
		Badge = "APEX WEAPON",
	},
	{
		Id = "ExoticCyberHover",
		Name = "Cyber Interceptor Pass",
		Tagline = "Instantly unlocks the 135 MPH Cyber Interceptor flagship car",
		Kind = "GamePass",
		RobloxId = 2134036319,
		PriceRobux = 249,
		Badge = "APEX VEHICLE",
	},
	{
		Id = "ApexCommanderExo",
		Name = "Apex Exo-Suit Pass",
		Tagline = "Instantly unlocks the +200 HP Apex Commander Exo-Suit",
		Kind = "GamePass",
		RobloxId = 2133918623,
		PriceRobux = 299,
		Badge = "APEX ARMOR",
	},
	{
		Id = "VIPBundle",
		Name = "Defender VIP Mega Bundle",
		Tagline = "Unlocks 2X Coins, Omega Disruptor, Cyber Interceptor & Exo-Suit!",
		Kind = "GamePass",
		RobloxId = 2133958643,
		PriceRobux = 699,
		Badge = "ALL-IN-ONE VIP",
	},
	{
		Id = "CashPackStarter",
		Name = "Starter Coin Crate",
		Tagline = "Instant +1,200 Defender Coins",
		Kind = "Product",
		RobloxId = 3752829129,
		PriceRobux = 49,
		Badge = "+1,200 COINS",
	},
	{
		Id = "TacticalSupplyCache",
		Name = "Tactical Supply Cache",
		Tagline = "Instant +3,200 Coins & +350 Defender XP",
		Kind = "Product",
		RobloxId = 3752829117,
		PriceRobux = 99,
		Badge = "+3,200 COINS",
	},
	{
		Id = "CashPackPro",
		Name = "Commander Coin Vault",
		Tagline = "Instant +8,000 Defender Coins",
		Kind = "Product",
		RobloxId = 3752829378,
		PriceRobux = 199,
		Badge = "+8,000 COINS",
	},
	{
		Id = "WarlordMegaVault",
		Name = "Mega Defense Treasury",
		Tagline = "Instant +24,000 Coins & +1,500 Defender XP",
		Kind = "Product",
		RobloxId = 3752829124,
		PriceRobux = 499,
		Badge = "+24,000 COINS",
	},
} :: { VipOfferDef }

Config.RankTitles = {
	{ MinLevel = 1, Title = "Rookie Defender" },
	{ MinLevel = 2, Title = "Street Watcher" },
	{ MinLevel = 4, Title = "City Ranger" },
	{ MinLevel = 6, Title = "Squad Sergeant" },
	{ MinLevel = 8, Title = "Mothership Raider" },
	{ MinLevel = 11, Title = "Apex Guardian" },
	{ MinLevel = 15, Title = "Legend of Leo's City" },
}

function Config.getXpForNextLevel(level: number): number
	return math.floor(100 + (level - 1) * 75 + math.pow(level - 1, 1.45) * 25)
end

function Config.getMilestonePrizeCoins(newLevel: number): number
	return 120 + newLevel * 60
end

function Config.getRankTitle(level: number): string
	local current = Config.RankTitles[1].Title
	for _, entry in Config.RankTitles do
		if level >= entry.MinLevel then
			current = entry.Title
		end
	end
	return current
end

function Config.getUpgradeCost(trackId: string, currentLevel: number): number
	for _, t in Config.UpgradeTracks do
		if t.Id == trackId then
			return math.floor(t.BaseCost * math.pow(t.CostGrowth, currentLevel) + 0.5)
		end
	end
	return 999999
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

function Config.getArmor(id: string): ArmorDef?
	for _, a in Config.Armors do
		if a.Id == id then
			return a
		end
	end
	return nil
end

return Config

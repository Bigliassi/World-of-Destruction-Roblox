--!strict
--[[
	ProgressionAndLevelsService.script.luau
	World of Destruction (Ironhaven Defense - Wave 18: Lv.1-100 Milestones, 25 Prize Crates & 30 Trophies)

	Full 100-Rank Commander Progression, Milestone Prize Crates, Multi-Tier Trophies & Side-Story Sync:
	- Waits for `PlayerDataService` (`DataLoaded == true` / `PlayerDataLoadedEvent`) BEFORE
	  initializing or writing `Level` / `XP` attributes so returning players NEVER have
	  their saved progress overwritten with Level 1!
	- Commander Rank Titles across `Lv.1..Lv.100` (`Cadet Defender` -> `Apex Savior of Ironhaven`).
	- 25 Claimable Level Milestone Prize Crates (`Lv.2..Lv.100`) awarding escalating Cash + Alien Cores
	  AND 11 FREE Permanent Gear Unlocks (Armor Vests, Weapons & Combat Vehicles).
	- 30 Multi-Tier Trophies & Medals (`Bronze`, `Silver`, `Gold`, `Apex`) across 5 categories:
	    1. Alien Hunter (6)
	    2. Wave & Boss Slayer (6)
	    3. City Guardian (6)
	    4. Arsenal & Armor (6)
	    5. Master Engineer (6)
	- Serves `Remotes.GetMilestonesAndAwards.OnServerInvoke` and `Remotes.ClaimMilestonePrize.OnServerInvoke`,
	  fires `Remotes.MilestoneUnlocked` on newly unlocked prizes, handles `Remotes.SelectSideStoryArc`,
	  and continuously replicates `CommanderRankTitle`, `UnclaimedMilestoneCount`, `NextMilestoneTitle`,
	  `NextMilestonePrizeText`, and `NextMilestoneProgress` (`0..1`).
]]

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local Remotes = require(Shared:WaitForChild("Remotes"))

--------------------------------------------------------------------------------
-- Constants & 100-Commander-Rank Configuration
--------------------------------------------------------------------------------
local MAX_LEVEL = math.max(
	100,
	if GameConfig.Progression and type(GameConfig.Progression.MaxLevel) == "number"
		then GameConfig.Progression.MaxLevel
		else 100
)

local RANK_CRATE_CASH_PER_LEVEL = 45

export type RankTier = {
	MinLevel: number,
	Title: string,
	BadgeColor: Color3,
	MilestoneRewardNote: string?,
}

local RANK_TIERS: { RankTier } = {
	{
		MinLevel = 100,
		Title = "Apex Savior of Ironhaven",
		BadgeColor = Color3.fromRGB(255, 215, 55),
		MilestoneRewardNote = "MAX RANK 100! Apex Savior Crate & FREE Overlord Siege Crawler Ready in [J]!",
	},
	{
		MinLevel = 95,
		Title = "Starfall Grand Warden",
		BadgeColor = Color3.fromRGB(255, 92, 168),
		MilestoneRewardNote = "Rank 95 Starfall Mega-Vault Ready in [J]!",
	},
	{
		MinLevel = 90,
		Title = "Orbital Fleet Admiral",
		BadgeColor = Color3.fromRGB(195, 82, 255),
		MilestoneRewardNote = "Rank 90 Orbital Fleet Vault Ready in [J]!",
	},
	{
		MinLevel = 85,
		Title = "Ironhaven Titan",
		BadgeColor = Color3.fromRGB(132, 95, 255),
		MilestoneRewardNote = "Rank 85 Titan Crate & FREE Apex Commander War-Rig Ready in [J]!",
	},
	{
		MinLevel = 80,
		Title = "Dreadnought Bane",
		BadgeColor = Color3.fromRGB(255, 68, 88),
		MilestoneRewardNote = "Rank 80 Dreadnought Vault Ready in [J]!",
	},
	{
		MinLevel = 75,
		Title = "Thermal Lance General",
		BadgeColor = Color3.fromRGB(65, 240, 215),
		MilestoneRewardNote = "Rank 75 Crate & FREE Thermal Fusion Lance Ready in [J]!",
	},
	{
		MinLevel = 70,
		Title = "Aegis Bastion Brigadier",
		BadgeColor = Color3.fromRGB(58, 198, 255),
		MilestoneRewardNote = "Rank 70 Bastion Bullion Crate Ready in [J]!",
	},
	{
		MinLevel = 65,
		Title = "Skybreaker Marshal",
		BadgeColor = Color3.fromRGB(135, 232, 255),
		MilestoneRewardNote = "Rank 65 Crate & FREE Serrated Plasma Disc Launcher Ready in [J]!",
	},
	{
		MinLevel = 60,
		Title = "Cyber-Siege Breaker",
		BadgeColor = Color3.fromRGB(255, 138, 42),
		MilestoneRewardNote = "Rank 60 Cyber-Siege Vault Ready in [J]!",
	},
	{
		MinLevel = 55,
		Title = "Mothership Interceptor",
		BadgeColor = Color3.fromRGB(92, 245, 142),
		MilestoneRewardNote = "Rank 55 Interceptor Vault Ready in [J]!",
	},
	{
		MinLevel = 50,
		Title = "Quantum Aegis Sovereign",
		BadgeColor = Color3.fromRGB(255, 208, 46),
		MilestoneRewardNote = "Rank 50 Crate & FREE Quantum Aegis Reactor Suit Ready in [J]!",
	},
	{
		MinLevel = 45,
		Title = "Raid Commander",
		BadgeColor = Color3.fromRGB(255, 95, 45),
		MilestoneRewardNote = "Rank 45 Raid Command Vault Ready in [J]!",
	},
	{
		MinLevel = 40,
		Title = "Railgun Tank Colonel",
		BadgeColor = Color3.fromRGB(235, 58, 96),
		MilestoneRewardNote = "Rank 40 Crate & FREE Aegis Twin-Rail Battle Tank Ready in [J]!",
	},
	{
		MinLevel = 35,
		Title = "Xeno-Front Major",
		BadgeColor = Color3.fromRGB(198, 72, 255),
		MilestoneRewardNote = "Rank 35 Strike Command Cache Ready in [J]!",
	},
	{
		MinLevel = 30,
		Title = "Exo-Squad Captain",
		BadgeColor = Color3.fromRGB(148, 88, 255),
		MilestoneRewardNote = "Rank 30 Crate & FREE Reactor Shield Exo-Vest Ready in [J]!",
	},
	{
		MinLevel = 25,
		Title = "District Liberator",
		BadgeColor = Color3.fromRGB(80, 175, 255),
		MilestoneRewardNote = "Rank 25 District Vault Ready in [J]!",
	},
	{
		MinLevel = 20,
		Title = "Vanguard Specialist",
		BadgeColor = Color3.fromRGB(38, 210, 238),
		MilestoneRewardNote = "Rank 20 Crate & FREE Valkyrie Recon Buggy Ready in [J]!",
	},
	{
		MinLevel = 15,
		Title = "Bio-Hazard Operative",
		BadgeColor = Color3.fromRGB(48, 232, 148),
		MilestoneRewardNote = "Rank 15 Crate & FREE Xeno-Bio Corrosive Rifle Ready in [J]!",
	},
	{
		MinLevel = 10,
		Title = "Tactical Ranger",
		BadgeColor = Color3.fromRGB(92, 232, 58),
		MilestoneRewardNote = "Rank 10 Crate & FREE EMP Shock Carbine Ready in [J]!",
	},
	{
		MinLevel = 5,
		Title = "Street Sentinel",
		BadgeColor = Color3.fromRGB(245, 168, 28),
		MilestoneRewardNote = "Rank 5 Crate & FREE Recon Kevlar Vest Ready in [J]!",
	},
	{
		MinLevel = 1,
		Title = "Cadet Defender",
		BadgeColor = Color3.fromRGB(210, 220, 235),
		MilestoneRewardNote = "Welcome to Ironhaven Defense, Commander!",
	},
}

local function formatWithCommas(amount: number): string
	local n = math.max(0, math.floor(tonumber(amount) or 0))
	local s = tostring(n)
	local formatted = s
	while true do
		local nextStr, count = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1,%2")
		formatted = nextStr
		if count == 0 then
			break
		end
	end
	return formatted
end

local function getXPRequiredForLevel(level: number): number
	local clamped = math.clamp(math.floor(level), 1, MAX_LEVEL)
	if clamped >= MAX_LEVEL then
		return 0
	end
	return math.floor(360 + (clamped * 120) + math.pow(clamped, 1.88) * 18)
end

local function getRankInfoForLevel(level: number): (RankTier, RankTier?)
	local clamped = math.clamp(math.floor(level), 1, MAX_LEVEL)
	local currentTier = RANK_TIERS[#RANK_TIERS]
	local nextTier: RankTier? = nil

	for i, tier in ipairs(RANK_TIERS) do
		if clamped >= tier.MinLevel then
			currentTier = tier
			if i > 1 then
				nextTier = RANK_TIERS[i - 1]
			end
			break
		end
	end
	return currentTier, nextTier
end

-- Calibrated Automatic Rank-Up Bonus (`Level * 150` base + 5-Rank Bonus!)
local function getLevelUpCashReward(newLevel: number): number
	local clamped = math.clamp(math.floor(tonumber(newLevel) or 1), 1, MAX_LEVEL)
	local baseCash = clamped * RANK_CRATE_CASH_PER_LEVEL
	if clamped >= 5 and (clamped % 5 == 0) then
		return baseCash + (clamped * 200)
	end
	return baseCash
end

local function getLevelUpCoreReward(newLevel: number): number
	local clamped = math.clamp(math.floor(tonumber(newLevel) or 1), 1, MAX_LEVEL)
	if clamped <= 1 then
		return 0
	end
	if clamped % 5 == 0 then
		return math.max(6, math.floor(4 + clamped * 0.46))
	end
	return math.max(1, math.floor(1 + clamped * 0.05))
end

local MAX_LEVEL_WEAPON_UPGRADE_BONUS = 36
local function computeLevelWeaponUpgradeBonus(level: number): number
	local lvl = math.clamp(math.floor(tonumber(level) or 1), 1, MAX_LEVEL)
	if lvl <= 21 then
		return lvl - 1
	end
	return math.clamp(20 + math.floor((lvl - 20) / 5), 0, MAX_LEVEL_WEAPON_UPGRADE_BONUS)
end

--------------------------------------------------------------------------------
-- 25 Claimable Level Milestone Prize Crates (Lv.2 .. Lv.100)
--------------------------------------------------------------------------------
export type AwardTier = "Bronze" | "Silver" | "Gold" | "Apex"
export type GearUnlockKind = "ArmorVest" | "Weapon" | "Vehicle"

export type LevelMilestoneSpec = {
	Order: number,
	Id: string,
	Level: number,
	Title: string,
	Tier: AwardTier,
	CashReward: number,
	CoreReward: number,
	GearKind: GearUnlockKind?,
	GearId: string?,
	GearDefaultName: string?,
}

local LEVEL_MILESTONES: { LevelMilestoneSpec } = {
	{ Order = 1, Id = "Lv2", Level = 2, Title = "LV.2 RECRUIT CRATE", Tier = "Bronze", CashReward = 160, CoreReward = 2 },
	{ Order = 2, Id = "Lv3", Level = 3, Title = "LV.3 PATROL CACHE", Tier = "Bronze", CashReward = 260, CoreReward = 3 },
	{
		Order = 3,
		Id = "Lv5",
		Level = 5,
		Title = "LV.5 RECON CRATE",
		Tier = "Bronze",
		CashReward = 550,
		CoreReward = 5,
		GearKind = "ArmorVest",
		GearId = "LightKevlarVest",
		GearDefaultName = "Recon Kevlar Vest",
	},
	{ Order = 4, Id = "Lv8", Level = 8, Title = "LV.8 OUTPOST CACHE", Tier = "Bronze", CashReward = 1100, CoreReward = 8 },
	{
		Order = 5,
		Id = "Lv10",
		Level = 10,
		Title = "LV.10 RANGER CRATE",
		Tier = "Silver",
		CashReward = 6500,
		CoreReward = 20,
		GearKind = "Weapon",
		GearId = "EMPStunCarbine",
		GearDefaultName = "EMP Shock Carbine",
	},
	{ Order = 6, Id = "Lv12", Level = 12, Title = "LV.12 SHELTER CACHE", Tier = "Silver", CashReward = 8500, CoreReward = 24 },
	{
		Order = 7,
		Id = "Lv15",
		Level = 15,
		Title = "LV.15 BIO-HAZARD CRATE",
		Tier = "Silver",
		CashReward = 12000,
		CoreReward = 32,
		GearKind = "Weapon",
		GearId = "AcidBioRifle",
		GearDefaultName = "Xeno-Bio Corrosive Rifle",
	},
	{ Order = 8, Id = "Lv18", Level = 18, Title = "LV.18 FOUNDRY RESERVE", Tier = "Silver", CashReward = 16000, CoreReward = 40 },
	{
		Order = 9,
		Id = "Lv20",
		Level = 20,
		Title = "LV.20 VANGUARD CRATE",
		Tier = "Silver",
		CashReward = 22000,
		CoreReward = 50,
		GearKind = "Vehicle",
		GearId = "ValkyrieBuggy",
		GearDefaultName = "Valkyrie Recon Buggy",
	},
	{ Order = 10, Id = "Lv25", Level = 25, Title = "LV.25 DISTRICT VAULT", Tier = "Silver", CashReward = 28000, CoreReward = 60 },
	{
		Order = 11,
		Id = "Lv30",
		Level = 30,
		Title = "LV.30 EXO-CAPTAIN CRATE",
		Tier = "Gold",
		CashReward = 36000,
		CoreReward = 75,
		GearKind = "ArmorVest",
		GearId = "ExoShieldHarness",
		GearDefaultName = "Reactor Shield Exo-Vest",
	},
	{ Order = 12, Id = "Lv35", Level = 35, Title = "LV.35 STRIKE CACHE", Tier = "Gold", CashReward = 45000, CoreReward = 88 },
	{
		Order = 13,
		Id = "Lv40",
		Level = 40,
		Title = "LV.40 RAILGUN TANK CRATE",
		Tier = "Gold",
		CashReward = 58000,
		CoreReward = 105,
		GearKind = "Vehicle",
		GearId = "RailgunTank",
		GearDefaultName = "Aegis Twin-Rail Battle Tank",
	},
	{ Order = 14, Id = "Lv45", Level = 45, Title = "LV.45 RAID COMMAND VAULT", Tier = "Gold", CashReward = 70000, CoreReward = 120 },
	{
		Order = 15,
		Id = "Lv50",
		Level = 50,
		Title = "LV.50 QUANTUM AEGIS CRATE",
		Tier = "Gold",
		CashReward = 85000,
		CoreReward = 140,
		GearKind = "ArmorVest",
		GearId = "QuantumAegisRig",
		GearDefaultName = "Quantum Aegis Reactor Suit",
	},
	{ Order = 16, Id = "Lv55", Level = 55, Title = "LV.55 INTERCEPTOR VAULT", Tier = "Gold", CashReward = 98000, CoreReward = 155 },
	{ Order = 17, Id = "Lv60", Level = 60, Title = "LV.60 CYBER-SIEGE VAULT", Tier = "Gold", CashReward = 112000, CoreReward = 170 },
	{
		Order = 18,
		Id = "Lv65",
		Level = 65,
		Title = "LV.65 SKYBREAKER CRATE",
		Tier = "Gold",
		CashReward = 128000,
		CoreReward = 190,
		GearKind = "Weapon",
		GearId = "PlasmaDiscThrower",
		GearDefaultName = "Serrated Plasma Disc Launcher",
	},
	{ Order = 19, Id = "Lv70", Level = 70, Title = "LV.70 BASTION VAULT", Tier = "Gold", CashReward = 145000, CoreReward = 210 },
	{
		Order = 20,
		Id = "Lv75",
		Level = 75,
		Title = "LV.75 FUSION LANCE CRATE",
		Tier = "Apex",
		CashReward = 165000,
		CoreReward = 230,
		GearKind = "Weapon",
		GearId = "ThermalBeamLance",
		GearDefaultName = "Thermal Fusion Lance",
	},
	{ Order = 21, Id = "Lv80", Level = 80, Title = "LV.80 DREADNOUGHT VAULT", Tier = "Apex", CashReward = 185000, CoreReward = 250 },
	{
		Order = 22,
		Id = "Lv85",
		Level = 85,
		Title = "LV.85 TITAN WAR-RIG CRATE",
		Tier = "Apex",
		CashReward = 210000,
		CoreReward = 275,
		GearKind = "ArmorVest",
		GearId = "ApexCommanderExo",
		GearDefaultName = "Apex Commander War-Rig",
	},
	{ Order = 23, Id = "Lv90", Level = 90, Title = "LV.90 ORBITAL VAULT", Tier = "Apex", CashReward = 235000, CoreReward = 300 },
	{ Order = 24, Id = "Lv95", Level = 95, Title = "LV.95 STARFALL MEGA-VAULT", Tier = "Apex", CashReward = 265000, CoreReward = 330 },
	{
		Order = 25,
		Id = "Lv100",
		Level = 100,
		Title = "LV.100 APEX SAVIOR CRATE",
		Tier = "Apex",
		CashReward = 320000,
		CoreReward = 400,
		GearKind = "Vehicle",
		GearId = "OverlordCrawler",
		GearDefaultName = "Overlord Siege Crawler",
	},
}

local LEVEL_MILESTONE_BY_ID: { [string]: LevelMilestoneSpec } = {}
local LEVEL_MILESTONE_BY_LEVEL: { [number]: LevelMilestoneSpec } = {}
for _, m in ipairs(LEVEL_MILESTONES) do
	LEVEL_MILESTONE_BY_ID[m.Id] = m
	LEVEL_MILESTONE_BY_ID[string.lower(m.Id)] = m
	LEVEL_MILESTONE_BY_LEVEL[m.Level] = m
end

local function resolveGearDisplayName(gearKind: GearUnlockKind?, gearId: string?, fallbackName: string?): string?
	if not gearKind or not gearId then
		return nil
	end
	if gearKind == "Weapon" then
		local weps = (GameConfig :: any).Weapons
		local w = if type(weps) == "table" then weps[gearId] else nil
		if type(w) == "table" and type(w.Name) == "string" and w.Name ~= "" then
			return w.Name
		end
	elseif gearKind == "ArmorVest" then
		local vests = (GameConfig :: any).ArmorVests
		local v = if type(vests) == "table" then vests[gearId] else nil
		if type(v) == "table" then
			local nm = v.DisplayName or v.Name or v.Title
			if type(nm) == "string" and nm ~= "" then
				return nm
			end
		end
	elseif gearKind == "Vehicle" then
		local vCfg = if type(GameConfig.GetVehicleConfig) == "function" then GameConfig.GetVehicleConfig(gearId) else nil
		if type(vCfg) == "table" then
			local nm = vCfg.DisplayName or vCfg.Name
			if type(nm) == "string" and nm ~= "" then
				return nm
			end
		end
	end
	return fallbackName or gearId
end

local function formatMilestonePrizeText(spec: LevelMilestoneSpec): string
	local gearName = resolveGearDisplayName(spec.GearKind, spec.GearId, spec.GearDefaultName)
	if gearName then
		return string.format("FREE %s + $%s + %d Cores", gearName, formatWithCommas(spec.CashReward), spec.CoreReward)
	end
	return string.format("+$%s Cash + %d Alien Cores", formatWithCommas(spec.CashReward), spec.CoreReward)
end

--------------------------------------------------------------------------------
-- 30 Multi-Tier Trophies & Medals Across 5 Categories
--------------------------------------------------------------------------------
export type AchievementCategoryKey = "Hunter" | "BossWaves" | "Guardian" | "Arsenal" | "Engineer"
export type AchievementStatKey =
	"AliensDefeated"
	| "BestWave"
	| "BossesDefeated"
	| "CitizensSaved"
	| "SideChapters"
	| "OwnedWeapons"
	| "BestVestTier"
	| "OwnedVehicles"
	| "TotalUpgrades"

export type AchievementSpec = {
	Order: number,
	Id: string,
	Category: AchievementCategoryKey,
	CategoryLabel: string,
	Title: string,
	Description: string,
	Tier: AwardTier,
	StatKey: AchievementStatKey,
	Goal: number,
	CashReward: number,
	CoreReward: number,
}

local ACHIEVEMENTS_CATALOG: { AchievementSpec } = {
	-- 1. Alien Hunter (6 Trophies: 5, 25, 75, 200, 500, 1000 Aliens)
	{
		Order = 1,
		Id = "Hunter_5",
		Category = "Hunter",
		CategoryLabel = "Alien Hunter",
		Title = "First Contact",
		Description = "Defeat 5 Alien Invaders across Ironhaven",
		Tier = "Bronze",
		StatKey = "AliensDefeated",
		Goal = 5,
		CashReward = 220,
		CoreReward = 2,
	},
	{
		Order = 2,
		Id = "Hunter_25",
		Category = "Hunter",
		CategoryLabel = "Alien Hunter",
		Title = "Street Exterminator",
		Description = "Defeat 25 Alien Invaders with weapons or vehicles",
		Tier = "Bronze",
		StatKey = "AliensDefeated",
		Goal = 25,
		CashReward = 2500,
		CoreReward = 10,
	},
	{
		Order = 3,
		Id = "Hunter_75",
		Category = "Hunter",
		CategoryLabel = "Alien Hunter",
		Title = "Swarm Breaker",
		Description = "Defeat 75 Alien Invaders across districts & waves",
		Tier = "Silver",
		StatKey = "AliensDefeated",
		Goal = 75,
		CashReward = 6500,
		CoreReward = 22,
	},
	{
		Order = 4,
		Id = "Hunter_200",
		Category = "Hunter",
		CategoryLabel = "Alien Hunter",
		Title = "Xeno Purifier",
		Description = "Defeat 200 Alien Invaders in defense of Ironhaven",
		Tier = "Gold",
		StatKey = "AliensDefeated",
		Goal = 200,
		CashReward = 16000,
		CoreReward = 45,
	},
	{
		Order = 5,
		Id = "Hunter_500",
		Category = "Hunter",
		CategoryLabel = "Alien Hunter",
		Title = "Armada Reaper",
		Description = "Defeat 500 Alien Invaders across waves & patrols",
		Tier = "Gold",
		StatKey = "AliensDefeated",
		Goal = 500,
		CashReward = 40000,
		CoreReward = 95,
	},
	{
		Order = 6,
		Id = "Hunter_1000",
		Category = "Hunter",
		CategoryLabel = "Alien Hunter",
		Title = "Apex Xeno Annihilator",
		Description = "Defeat 1,000 Alien Invaders to become an Ironhaven Legend",
		Tier = "Apex",
		StatKey = "AliensDefeated",
		Goal = 1000,
		CashReward = 95000,
		CoreReward = 180,
	},

	-- 2. Wave & Boss Slayer (6 Trophies: Waves & Raid Bosses)
	{
		Order = 7,
		Id = "Wave_3",
		Category = "BossWaves",
		CategoryLabel = "Wave & Boss Slayer",
		Title = "Frontline Holdout",
		Description = "Clear 3 Alien Invasion Waves",
		Tier = "Bronze",
		StatKey = "BestWave",
		Goal = 3,
		CashReward = 1600,
		CoreReward = 8,
	},
	{
		Order = 8,
		Id = "Boss_1",
		Category = "BossWaves",
		CategoryLabel = "Wave & Boss Slayer",
		Title = "First Titan Slain",
		Description = "Defeat 1 Alien Overlord Raid Boss",
		Tier = "Bronze",
		StatKey = "BossesDefeated",
		Goal = 1,
		CashReward = 3500,
		CoreReward = 14,
	},
	{
		Order = 9,
		Id = "Wave_10",
		Category = "BossWaves",
		CategoryLabel = "Wave & Boss Slayer",
		Title = "Act I Siege Breaker",
		Description = "Clear 10 Alien Invasion Waves",
		Tier = "Silver",
		StatKey = "BestWave",
		Goal = 10,
		CashReward = 12000,
		CoreReward = 35,
	},
	{
		Order = 10,
		Id = "Boss_5",
		Category = "BossWaves",
		CategoryLabel = "Wave & Boss Slayer",
		Title = "Overlord Executioner",
		Description = "Defeat 5 Alien Overlord Raid Bosses",
		Tier = "Gold",
		StatKey = "BossesDefeated",
		Goal = 5,
		CashReward = 26000,
		CoreReward = 65,
	},
	{
		Order = 11,
		Id = "Boss_15",
		Category = "BossWaves",
		CategoryLabel = "Wave & Boss Slayer",
		Title = "Raid Boss Nemesis",
		Description = "Defeat 15 Alien Overlord Raid Bosses",
		Tier = "Gold",
		StatKey = "BossesDefeated",
		Goal = 15,
		CashReward = 58000,
		CoreReward = 120,
	},
	{
		Order = 12,
		Id = "Wave_50",
		Category = "BossWaves",
		CategoryLabel = "Wave & Boss Slayer",
		Title = "Wave 50 Finale Conqueror",
		Description = "Clear 50 Alien Invasion Waves across all 5 Campaign Acts",
		Tier = "Apex",
		StatKey = "BestWave",
		Goal = 50,
		CashReward = 125000,
		CoreReward = 225,
	},

	-- 3. City Guardian (6 Trophies: Citizen Rescues & Side-Story Chapters 1, 4, 8, 12, 16)
	{
		Order = 13,
		Id = "Guardian_Citizens5",
		Category = "Guardian",
		CategoryLabel = "City Guardian",
		Title = "Shelter Lifesaver",
		Description = "Rescue or Evacuate 5 Ironhaven Citizens to Safe Shelters",
		Tier = "Bronze",
		StatKey = "CitizensSaved",
		Goal = 5,
		CashReward = 1500,
		CoreReward = 8,
	},
	{
		Order = 14,
		Id = "Guardian_Story1",
		Category = "Guardian",
		CategoryLabel = "City Guardian",
		Title = "Chronicle Initiate",
		Description = "Complete Chapter 1 of any Connected Side-Story Arc",
		Tier = "Bronze",
		StatKey = "SideChapters",
		Goal = 1,
		CashReward = 2800,
		CoreReward = 12,
	},
	{
		Order = 15,
		Id = "Guardian_Story4",
		Category = "Guardian",
		CategoryLabel = "City Guardian",
		Title = "Arc Liberator",
		Description = "Complete 4 Connected Side-Story Chapters",
		Tier = "Silver",
		StatKey = "SideChapters",
		Goal = 4,
		CashReward = 9500,
		CoreReward = 30,
	},
	{
		Order = 16,
		Id = "Guardian_Story8",
		Category = "Guardian",
		CategoryLabel = "City Guardian",
		Title = "Resistance Envoy",
		Description = "Complete 8 Connected Side-Story Chapters",
		Tier = "Gold",
		StatKey = "SideChapters",
		Goal = 8,
		CashReward = 24000,
		CoreReward = 60,
	},
	{
		Order = 17,
		Id = "Guardian_Story12",
		Category = "Guardian",
		CategoryLabel = "City Guardian",
		Title = "Coalition Unifier",
		Description = "Complete 12 Connected Side-Story Chapters",
		Tier = "Gold",
		StatKey = "SideChapters",
		Goal = 12,
		CashReward = 50000,
		CoreReward = 110,
	},
	{
		Order = 18,
		Id = "Guardian_Story16",
		Category = "Guardian",
		CategoryLabel = "City Guardian",
		Title = "Champion of All 4 Chronicles",
		Description = "Complete all 16 Chapters across Ironhaven's 4 Story Arcs",
		Tier = "Apex",
		StatKey = "SideChapters",
		Goal = 16,
		CashReward = 115000,
		CoreReward = 210,
	},

	-- 4. Arsenal & Armor (6 Trophies: Own 3, 8, 16, 24 Weapons; Equip Tier 2+, Tier 6+ Armor Vest)
	{
		Order = 19,
		Id = "Arsenal_Wep3",
		Category = "Arsenal",
		CategoryLabel = "Arsenal & Armor",
		Title = "Armed Responder",
		Description = "Own 3 Handheld Weapons in your Armory",
		Tier = "Bronze",
		StatKey = "OwnedWeapons",
		Goal = 3,
		CashReward = 1600,
		CoreReward = 8,
	},
	{
		Order = 20,
		Id = "Arsenal_Vest2",
		Category = "Arsenal",
		CategoryLabel = "Arsenal & Armor",
		Title = "Kevlar Suited",
		Description = "Equip a Tier 2 or higher Tactical Armor Vest",
		Tier = "Bronze",
		StatKey = "BestVestTier",
		Goal = 2,
		CashReward = 3200,
		CoreReward = 12,
	},
	{
		Order = 21,
		Id = "Arsenal_Wep8",
		Category = "Arsenal",
		CategoryLabel = "Arsenal & Armor",
		Title = "Squad Quartermaster",
		Description = "Own 8 Handheld Weapons in your Armory",
		Tier = "Silver",
		StatKey = "OwnedWeapons",
		Goal = 8,
		CashReward = 10500,
		CoreReward = 30,
	},
	{
		Order = 22,
		Id = "Arsenal_Vest6",
		Category = "Arsenal",
		CategoryLabel = "Arsenal & Armor",
		Title = "Exo-Reactor Clad",
		Description = "Equip a Tier 6 or higher Reactor Armor Vest",
		Tier = "Gold",
		StatKey = "BestVestTier",
		Goal = 6,
		CashReward = 28000,
		CoreReward = 65,
	},
	{
		Order = 23,
		Id = "Arsenal_Wep16",
		Category = "Arsenal",
		CategoryLabel = "Arsenal & Armor",
		Title = "Heavy Ordnance Collector",
		Description = "Own 16 Handheld Weapons in your Armory",
		Tier = "Gold",
		StatKey = "OwnedWeapons",
		Goal = 16,
		CashReward = 56000,
		CoreReward = 115,
	},
	{
		Order = 24,
		Id = "Arsenal_Wep24",
		Category = "Arsenal",
		CategoryLabel = "Arsenal & Armor",
		Title = "Supreme Armory Master",
		Description = "Unlock all 24 Armory Weapons",
		Tier = "Apex",
		StatKey = "OwnedWeapons",
		Goal = 24,
		CashReward = 130000,
		CoreReward = 230,
	},

	-- 5. Master Engineer (6 Trophies: Unlock 3, 8, 14 Vehicles; Reach 15, 60, 150 Total Upgrade Levels)
	{
		Order = 25,
		Id = "Engineer_Veh3",
		Category = "Engineer",
		CategoryLabel = "Master Engineer",
		Title = "Motorpool Starter",
		Description = "Unlock 3 Combat Vehicles in your Garage",
		Tier = "Bronze",
		StatKey = "OwnedVehicles",
		Goal = 3,
		CashReward = 2000,
		CoreReward = 8,
	},
	{
		Order = 26,
		Id = "Engineer_Upg15",
		Category = "Engineer",
		CategoryLabel = "Master Engineer",
		Title = "Tuned Chassis",
		Description = "Reach 15 Total Upgrade Levels across all 16 tracks",
		Tier = "Bronze",
		StatKey = "TotalUpgrades",
		Goal = 15,
		CashReward = 4500,
		CoreReward = 16,
	},
	{
		Order = 27,
		Id = "Engineer_Veh8",
		Category = "Engineer",
		CategoryLabel = "Master Engineer",
		Title = "Heavy Fleet Captain",
		Description = "Unlock 8 Combat Vehicles in your Garage",
		Tier = "Silver",
		StatKey = "OwnedVehicles",
		Goal = 8,
		CashReward = 15000,
		CoreReward = 38,
	},
	{
		Order = 28,
		Id = "Engineer_Upg60",
		Category = "Engineer",
		CategoryLabel = "Master Engineer",
		Title = "Overclocked Foundry",
		Description = "Reach 60 Total Upgrade Levels across all 16 tracks",
		Tier = "Gold",
		StatKey = "TotalUpgrades",
		Goal = 60,
		CashReward = 34000,
		CoreReward = 78,
	},
	{
		Order = 29,
		Id = "Engineer_Veh14",
		Category = "Engineer",
		CategoryLabel = "Master Engineer",
		Title = "Grand Showroom Collector",
		Description = "Unlock 14 or more Combat Vehicles",
		Tier = "Gold",
		StatKey = "OwnedVehicles",
		Goal = 14,
		CashReward = 68000,
		CoreReward = 135,
	},
	{
		Order = 30,
		Id = "Engineer_Upg150",
		Category = "Engineer",
		CategoryLabel = "Master Engineer",
		Title = "Apex Chief Engineer",
		Description = "Reach 150 Total Upgrade Levels across all 16 tracks",
		Tier = "Apex",
		StatKey = "TotalUpgrades",
		Goal = 150,
		CashReward = 140000,
		CoreReward = 250,
	},
}

local ACHIEVEMENT_BY_ID: { [string]: AchievementSpec } = {}
for _, ach in ipairs(ACHIEVEMENTS_CATALOG) do
	ACHIEVEMENT_BY_ID[ach.Id] = ach
	ACHIEVEMENT_BY_ID[string.lower(ach.Id)] = ach
end

Workspace:SetAttribute("Wave18LevelMilestoneCount", #LEVEL_MILESTONES)
Workspace:SetAttribute("Wave18AchievementCount", #ACHIEVEMENTS_CATALOG)

--------------------------------------------------------------------------------
-- Connected Side-Story Chronicles Fallback & Live GameConfig Resolver
--------------------------------------------------------------------------------
type SideStoryChapterView = {
	Chapter: number,
	Title: string,
	Objective: string,
	Status: "Cleared" | "Active" | "Locked",
}

type SideStoryArcView = {
	Order: number,
	Id: string,
	Title: string,
	Callsign: string,
	NPCName: string,
	NPCRole: string,
	PassiveBonusText: string,
	AccentRGB: { number },
	CurrentChapter: number,
	TotalChapters: number,
	Completed: boolean,
	IsActiveArc: boolean,
	BonusActive: boolean,
	Chapters: { SideStoryChapterView },
}

local DEFAULT_SIDE_STORY_ARCS: { { [string]: any } } = {
	{
		Id = "VanceXenoLab",
		Title = "XENO-RESEARCH CHRONICLE",
		Callsign = "DR. VANCE // XENO-LAB",
		NPCName = "Dr. Elena Vance",
		NPCRole = "Chief Xenobiologist",
		PassiveBonusText = "+12% Weakpoint Critical Damage Permanently",
		AccentRGB = { 72, 236, 198 },
		Chapters = {
			{ Title = "Ch.1: Fallen Probe Telemetry", Objective = "Recover crashed Xeno-Probe cores near Midtown Lab" },
			{ Title = "Ch.2: Carapace Resonance Scan", Objective = "Eliminate Venom Spitters to calibrate weakpoint optics" },
			{ Title = "Ch.3: Hive Spores Quarantine", Objective = "Purge Bio-Crawler nests outside Tech Dome" },
			{ Title = "Ch.4: Lab Specimen Overlord", Objective = "Defeat the Alpha Lab Goliath & lock in Vance's Optic Mod" },
		},
	},
	{
		Id = "MetroSurvivors",
		Title = "METRO EVACUATION GRID",
		Callsign = "CAPT. HALE // METRO GRID",
		NPCName = "Capt. Marcus Hale",
		NPCRole = "Civilian Evacuation Commander",
		PassiveBonusText = "+15% Max Exo-Shield & Safe Shelter Regen Speed",
		AccentRGB = { 62, 198, 255 },
		Chapters = {
			{ Title = "Ch.1: Subway Concourse Breach", Objective = "Clear Skitter pack blocking Metro Shelter gates" },
			{ Title = "Ch.2: Medical Convoy Escort", Objective = "Secure emergency med-crates along Central Avenue" },
			{ Title = "Ch.3: Harbor Ferry Perimeter", Objective = "Repel UFO Scout Saucers over Deepwater Port" },
			{ Title = "Ch.4: Citadel Dome Defense", Objective = "Hold the Metro Safe Shelter against Siege Brutes" },
		},
	},
	{
		Id = "RogueMechSignal",
		Title = "ROGUE MECH SIGNAL",
		Callsign = "SPARKS-7 // MECH FOUNDRY",
		NPCName = "Chief Sparks & Unit-7",
		NPCRole = "Armored Robotics Engineer",
		PassiveBonusText = "+15% Auto Roof-Turret Damage & Target Range",
		AccentRGB = { 255, 168, 52 },
		Chapters = {
			{ Title = "Ch.1: Ghost Signal in Foundry", Objective = "Track corrupted mech transponder in Scrapyard Foundry" },
			{ Title = "Ch.2: Hijacked Servo Cores", Objective = "Salvage intact turret servos from Cyber-Mech patrols" },
			{ Title = "Ch.3: Firewall Override Relay", Objective = "Defend Sparks' relay uplink during signal decryption" },
			{ Title = "Ch.4: Reclaim Dreadnought Unit-7", Objective = "Break Mothership control over Behemoth Unit-7" },
		},
	},
	{
		Id = "OrbitalIonProject",
		Title = "ORBITAL ION PROJECT",
		Callsign = "CMDR. SOLIS // ION ARRAY",
		NPCName = "Commander Aria Solis",
		NPCRole = "Skywatch Orbital Director",
		PassiveBonusText = "+15% Alien Energy Cores & Wave Bounty Payouts",
		AccentRGB = { 188, 96, 255 },
		Chapters = {
			{ Title = "Ch.1: Observatory Power Cells", Objective = "Deliver charged Xeno-Cores to Stone Observatory" },
			{ Title = "Ch.2: Upper-Sky Jammer Sweep", Objective = "Shoot down Mothership jammer saucers over Northridge" },
			{ Title = "Ch.3: Capacitor Alignment", Objective = "Protect Orbital Ion dish conduits under heavy fire" },
			{ Title = "Ch.4: Skybreaker Firing Test", Objective = "Target-lock the Mothership Vanguard for Orbital Ion strike" },
		},
	},
}

local DEFAULT_ARC_BY_ID: { [string]: { [string]: any } } = {}
for _, a in ipairs(DEFAULT_SIDE_STORY_ARCS) do
	DEFAULT_ARC_BY_ID[tostring(a.Id)] = a
end

local function getCanonicalSideStoryOrder(): { string }
	local cfgOrder = (GameConfig :: any).SideStoryArcOrder
	if type(cfgOrder) == "table" and #cfgOrder > 0 then
		local out: { string } = {}
		for _, id in ipairs(cfgOrder) do
			if type(id) == "string" and id ~= "" then
				table.insert(out, id)
			end
		end
		if #out > 0 then
			return out
		end
	end
	return { "VanceXenoLab", "MetroSurvivors", "RogueMechSignal", "OrbitalIonProject" }
end

--------------------------------------------------------------------------------
-- Shared Infrastructure Helpers (Bindables & Remotes)
--------------------------------------------------------------------------------
local function ensureFolder(parent: Instance, name: string): Folder
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

local function ensureBindableEvent(parent: Instance, name: string): BindableEvent
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("BindableEvent") then
		return existing
	end
	local ev = Instance.new("BindableEvent")
	ev.Name = name
	ev.Parent = parent
	return ev
end

local function ensureBindableFunction(parent: Instance, name: string): BindableFunction
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("BindableFunction") then
		return existing
	end
	local fn = Instance.new("BindableFunction")
	fn.Name = name
	fn.Parent = parent
	return fn
end

local function ensureRemoteEvent(parent: Instance, name: string): RemoteEvent
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	local re = Instance.new("RemoteEvent")
	re.Name = name
	re.Parent = parent
	return re
end

local function ensureRemoteFunction(parent: Instance, name: string): RemoteFunction
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("RemoteFunction") then
		return existing
	end
	local rf = Instance.new("RemoteFunction")
	rf.Name = name
	rf.Parent = parent
	return rf
end

local serverEventsFolder = ensureFolder(ServerStorage, "Events")
local remotesFolder = ensureFolder(ReplicatedStorage, "Remotes")

-- Server Bindables
local DestructionBindable = ensureBindableEvent(ServerStorage, "DestructionEvent")
local AlienWeaponDamageBindable = ensureBindableEvent(ServerStorage, "AlienWeaponDamageBindable")
local OnObjectDestroyedBindable = ensureBindableEvent(ServerStorage, "OnObjectDestroyed")
local StuntBindable = ensureBindableEvent(ServerStorage, "StuntEvent")
local PoliceTakedownBindable = ensureBindableEvent(ServerStorage, "PoliceTakedownEvent")
local AddCashBindable = ensureBindableEvent(ServerStorage, "AddCashEvent")
local AwardXPBindable = ensureBindableEvent(ServerStorage, "AwardXPEvent")
local LevelUpBindable = ensureBindableEvent(ServerStorage, "PlayerLevelUpEvent")
local PlayerDataLoadedEvent = ensureBindableEvent(ServerStorage, "PlayerDataLoadedEvent")
local UpdatePlayerDataEvent = ensureBindableEvent(ServerStorage, "UpdatePlayerDataEvent")
local UnlockCustomizationBindable = ensureBindableEvent(ServerStorage, "UnlockVehicleCustomizationEvent")
local GetMilestonesAndAwardsServerFn = ensureBindableFunction(ServerStorage, "GetMilestonesAndAwardsServerFn")

local FolderDestructionBindable = ensureBindableEvent(serverEventsFolder, "DestructionEvent")
local FolderStuntBindable = ensureBindableEvent(serverEventsFolder, "StuntEvent")
local FolderPoliceTakedownBindable = ensureBindableEvent(serverEventsFolder, "PoliceTakedownEvent")
local FolderAwardXPBindable = ensureBindableEvent(serverEventsFolder, "AwardXPEvent")
local FolderLevelUpBindable = ensureBindableEvent(serverEventsFolder, "PlayerLevelUpEvent")
local FolderPlayerDataLoadedEvent = ensureBindableEvent(serverEventsFolder, "PlayerDataLoadedEvent")

-- Client Remotes
local LevelUpRemote = ensureRemoteEvent(remotesFolder, "LevelUp")
local XPGainedRemote = ensureRemoteEvent(remotesFolder, "XPGained")
local StyleCalloutRemote = ensureRemoteEvent(remotesFolder, "StyleCallout")
local WalletUpdatedRemote = ensureRemoteEvent(remotesFolder, "WalletUpdated")
local ProfileSyncRemote = ensureRemoteEvent(remotesFolder, "ProfileSync")
local GetProgressionTableRemote = ensureRemoteFunction(remotesFolder, "GetProgressionTable")

local GetMilestonesAndAwardsRemote = Remotes.GetFunction("GetMilestonesAndAwards")
local ClaimMilestonePrizeRemote = Remotes.GetFunction("ClaimMilestonePrize")
local MilestoneUnlockedRemote = Remotes.GetEvent("MilestoneUnlocked")
local SelectSideStoryArcRemote = Remotes.GetEvent("SelectSideStoryArc")
local SideStoryStateUpdatedRemote = Remotes.GetEvent("SideStoryStateUpdated")

-- Root Remote Aliases
local RootLevelUpRemote = ensureRemoteEvent(ReplicatedStorage, "LevelUpEvent")
local RootStyleCalloutRemote = ensureRemoteEvent(ReplicatedStorage, "StyleCalloutEvent")

--------------------------------------------------------------------------------
-- Per-Player Progression & Milestone Tracking State
--------------------------------------------------------------------------------
type PlayerProgressionState = {
	Level: number,
	XP: number,
	TotalXP: number,
	XPRequired: number,
	RankTitle: string,
	AppliedWeaponLevelBonus: number,
	LastDestructionXPAt: number,
	LastAlienKillXPAt: number,
	LastTakedownXPAt: number,
	TrackedDestructions: number,
	TrackedTakedowns: number,
	TrackedMissions: number,
	TrackedChampionships: number,
	PeakUnbankedComboCash: number,
	PeakComboChain: number,
	PeakVestTier: number,
	ClaimedMilestones: { [string]: boolean },
	ClaimedAchievements: { [string]: boolean },
	KnownUnlockedMilestones: { [string]: boolean },
	KnownUnlockedAchievements: { [string]: boolean },
	UnlockTrackingSeeded: boolean,
}

type QueuedXPEntry = {
	Amount: number,
	Reason: string?,
}

local playerProgression: { [number]: PlayerProgressionState } = {}
local playerConnections: { [number]: { RBXScriptConnection } } = {}
local pendingXPBeforeLoad: { [number]: { QueuedXPEntry } } = {}

local function getXPMultiplier(player: Player): number
	local mult = math.max(1.0, tonumber(player:GetAttribute("XPMultiplier")) or 1.0)
	if player:GetAttribute("Pass_VIP2xCash") == true or player:GetAttribute("VIP2xCash") == true then
		mult = math.max(mult, 2.0)
	end
	local avatarPerkMult = tonumber(player:GetAttribute("AvatarPerkXPMult")) or 1.0
	if avatarPerkMult > 1.0 then
		mult = mult * avatarPerkMult
	end
	if player:GetAttribute("OverdriveActive") == true or player:GetAttribute("OverdriveBoostActive") == true then
		local odMult = if GameConfig.Overdrive and type(GameConfig.Overdrive.XPMultiplier) == "number"
			then GameConfig.Overdrive.XPMultiplier
			else 1.35
		mult = mult * odMult
	end
	return math.clamp(mult, 1.0, 12.0)
end

local function fetchLivePlayerProfile(player: Player?): any?
	if not player then
		return nil
	end
	local fn = ServerStorage:FindFirstChild("GetPlayerDataFunction")
	if fn and fn:IsA("BindableFunction") then
		local ok, prof = pcall(function()
			return fn:Invoke(player)
		end)
		if ok and type(prof) == "table" then
			return prof
		end
	end
	return nil
end

--------------------------------------------------------------------------------
-- Next Vehicle Unlock & Milestone Ladder (Single Source: GameConfig.VehicleLadder sorted by Price)
--------------------------------------------------------------------------------
type SortedVehicleEntry = {
	Id: string,
	DisplayName: string,
	Price: number,
	SmashTier: number,
}

local SORTED_UNLOCKABLE_VEHICLES: { SortedVehicleEntry } = {}
do
	for _, entry in ipairs(GameConfig.VehicleLadder) do
		if entry.Price > 0 then
			local cfg = GameConfig.Vehicles[entry.Id]
			table.insert(SORTED_UNLOCKABLE_VEHICLES, {
				Id = entry.Id,
				DisplayName = if cfg then cfg.DisplayName else entry.Name,
				Price = entry.Price,
				SmashTier = entry.SmashTier,
			})
		end
	end
	table.sort(SORTED_UNLOCKABLE_VEHICLES, function(a, b)
		if a.Price == b.Price then
			return a.SmashTier < b.SmashTier
		end
		return a.Price < b.Price
	end)
end

local ALL_KNOWN_VEHICLE_IDS: { string } = {}
for _, vid in ipairs(GameConfig.VehicleOrder) do
	if not table.find(ALL_KNOWN_VEHICLE_IDS, tostring(vid)) then
		table.insert(ALL_KNOWN_VEHICLE_IDS, tostring(vid))
	end
end
if type((GameConfig :: any).RobuxVehicleOrder) == "table" then
	for _, rvid in ipairs((GameConfig :: any).RobuxVehicleOrder) do
		if not table.find(ALL_KNOWN_VEHICLE_IDS, tostring(rvid)) then
			table.insert(ALL_KNOWN_VEHICLE_IDS, tostring(rvid))
		end
	end
end
for _, specialVid in ipairs({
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
}) do
	if not table.find(ALL_KNOWN_VEHICLE_IDS, specialVid) then
		table.insert(ALL_KNOWN_VEHICLE_IDS, specialVid)
	end
end

local ALL_UPGRADE_TRACKS: { string } = {
	"Engine",
	"Turbo",
	"Armor",
	"Plow",
	"Nitro",
	"Tires",
	"BountyMagnet",
	"Rollcage",
	"ExoShield",
	"WeaponOverclock",
	"RoofTurretCore",
	"CoreExtractor",
	"VestPlating",
	"DashThrusters",
	"WeakpointOptics",
	"ReloadServos",
}
if type(GameConfig.UpgradeOrder) == "table" then
	for _, tid in ipairs(GameConfig.UpgradeOrder) do
		local s = tostring(tid)
		if not table.find(ALL_UPGRADE_TRACKS, s) then
			table.insert(ALL_UPGRADE_TRACKS, s)
		end
	end
end

local FALLBACK_VEST_TIERS: { [string]: number } = {
	StarterTacShirt = 1,
	LightKevlarVest = 2,
	RiotPlateCarrier = 3,
	PatrolPlateCarrier = 3,
	HazmatBioVest = 4,
	UrbanRiotRig = 4,
	ShockTrooperRig = 5,
	ExoShieldHarness = 6,
	CryoReactiveArmor = 7,
	HeavySiegeBreastplate = 7,
	TitanDefenderSuit = 8,
	QuantumAegisRig = 9,
	XenoCarapaceWarplate = 9,
	ApexCommanderExo = 10,
}

local function resolveVestTier(vestId: any): number
	if type(vestId) ~= "string" or vestId == "" then
		return 1
	end
	local vestsMap = (GameConfig :: any).ArmorVests
	if type(vestsMap) == "table" and type(vestsMap[vestId]) == "table" then
		local entry = vestsMap[vestId]
		local t = tonumber(entry.Tier or entry.Order or entry.VestTier or entry.Level)
		if t and t >= 1 then
			return math.clamp(math.floor(t), 1, 10)
		end
	end
	local vestOrder = (GameConfig :: any).ArmorVestOrder
	if type(vestOrder) == "table" then
		for idx, id in ipairs(vestOrder) do
			if tostring(id) == vestId then
				return math.clamp(idx, 1, 10)
			end
		end
	end
	return FALLBACK_VEST_TIERS[vestId] or 1
end

local function decodeOwnedVehicleSet(player: Player, profile: any?): { [string]: boolean }
	local owned: { [string]: boolean } = {
		Compact = true,
	}

	if type(profile) == "table" and type(profile.UnlockedVehicles) == "table" then
		for k, v in pairs(profile.UnlockedVehicles) do
			if type(k) == "string" and v == true then
				owned[k] = true
			end
		end
	end

	local equippedRaw = player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle")
	if type(equippedRaw) == "string" and equippedRaw ~= "" then
		local res = GameConfig.ResolveVehicleId(equippedRaw) or equippedRaw
		owned[res] = true
	end

	for _, vid in ipairs(ALL_KNOWN_VEHICLE_IDS) do
		if player:GetAttribute("Unlocked_" .. vid) == true or player:GetAttribute("Owned_" .. vid) == true then
			owned[vid] = true
		end
	end

	local rawJson = player:GetAttribute("UnlockedVehicles") or player:GetAttribute("OwnedVehicles")
	if type(rawJson) == "string" and rawJson ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(rawJson)
		end)
		if ok and type(decoded) == "table" then
			for k, v in pairs(decoded) do
				if type(k) == "number" and type(v) == "string" and v ~= "" then
					owned[GameConfig.ResolveVehicleId(v) or v] = true
				elseif type(k) == "string" and v == true and k ~= "" then
					owned[GameConfig.ResolveVehicleId(k) or k] = true
				end
			end
		else
			for token in string.gmatch(rawJson, "([^,%s\"'%[%]]+)") do
				if token ~= "" then
					owned[GameConfig.ResolveVehicleId(token) or token] = true
				end
			end
		end
	end

	return owned
end

local function decodeStringSetFromJsonOrCsv(raw: any): { [string]: boolean }
	local out: { [string]: boolean } = {}
	if type(raw) == "table" then
		for k, v in pairs(raw) do
			if type(k) == "string" and v == true and k ~= "" then
				out[k] = true
			elseif type(k) == "number" and type(v) == "string" and v ~= "" then
				out[v] = true
			end
		end
	elseif type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok and type(decoded) == "table" then
			return decodeStringSetFromJsonOrCsv(decoded)
		end
		for token in string.gmatch(raw, "([^,%s\"'%[%]]+)") do
			if token ~= "" then
				out[token] = true
			end
		end
	end
	return out
end

local function computePlayerStatsForAwards(player: Player?, profile: any?, state: PlayerProgressionState?): { [AchievementStatKey]: number }
	if not player then
		return {
			AliensDefeated = 0,
			BestWave = 0,
			BossesDefeated = 0,
			CitizensSaved = 0,
			SideChapters = 0,
			OwnedWeapons = 1,
			BestVestTier = 1,
			OwnedVehicles = 1,
			TotalUpgrades = 0,
		}
	end

	local prof = if type(profile) == "table" then profile else nil

	local aliens = math.max(
		if prof then (tonumber(prof.TotalAliensDefeated) or 0) else 0,
		tonumber(player:GetAttribute("TotalAliensDefeated")) or 0,
		tonumber(player:GetAttribute("AliensDefeated")) or 0
	)
	local bosses = math.max(
		if prof then (tonumber(prof.TotalBossesDefeated) or 0) else 0,
		tonumber(player:GetAttribute("TotalBossesDefeated")) or 0,
		tonumber(player:GetAttribute("BossesDefeated")) or 0
	)
	local curWaveAttr = math.max(
		0,
		(tonumber(player:GetAttribute("AlienWaveNumber") or player:GetAttribute("CurrentWave") or player:GetAttribute("MissionNumber")) or 1) - 1
	)
	local bestWave = math.max(
		if prof then (tonumber(prof.TotalWavesCleared) or 0) else 0,
		if prof then (tonumber(prof.AlienWavesCleared) or 0) else 0,
		if prof then (tonumber(prof.MissionsCompleted) or 0) else 0,
		tonumber(player:GetAttribute("TotalWavesCleared")) or 0,
		tonumber(player:GetAttribute("AlienWavesCleared")) or 0,
		tonumber(player:GetAttribute("MissionsCompleted")) or 0,
		curWaveAttr
	)
	local citizens = math.max(
		if prof then (tonumber(prof.TotalCitizensSaved) or 0) else 0,
		tonumber(player:GetAttribute("TotalCitizensSaved")) or 0,
		tonumber(player:GetAttribute("CitizensSaved")) or 0
	)

	local sideChapters = math.max(
		if prof then (tonumber(prof.TotalSideChaptersCleared) or 0) else 0,
		if prof and type(prof.SideStoryProgress) == "table" then (tonumber(prof.SideStoryProgress.TotalChaptersCleared) or 0) else 0,
		tonumber(player:GetAttribute("TotalSideChaptersCleared")) or 0
	)
	for _, rawSideJson in ipairs({ player:GetAttribute("SideStoryProgressJson"), player:GetAttribute("SideStoryArcsJson") }) do
		if type(rawSideJson) == "string" and rawSideJson ~= "" then
			local ok, decoded = pcall(function()
				return HttpService:JSONDecode(rawSideJson)
			end)
			if ok and type(decoded) == "table" then
				sideChapters = math.max(sideChapters, tonumber(decoded.TotalChaptersCleared) or 0)
				if type(decoded.ArcChapters) == "table" then
					local sumCleared = 0
					for _, ch in pairs(decoded.ArcChapters) do
						sumCleared += math.clamp((math.floor(tonumber(ch) or 1)) - 1, 0, 4)
					end
					sideChapters = math.max(sideChapters, sumCleared)
				end
			end
		end
	end

	-- Owned Weapons count (across OwnedWeapons profile map, CSV, JSON & UnlockedWeapon_<Id> attributes)
	local wepSet: { [string]: boolean } = { StarterBlaster = true }
	if prof and type(prof.OwnedWeapons) == "table" then
		for wid, ok in pairs(prof.OwnedWeapons) do
			if type(wid) == "string" and ok == true then
				wepSet[wid] = true
			end
		end
	end
	for _, rawWep in ipairs({ player:GetAttribute("OwnedWeaponsCSV"), player:GetAttribute("OwnedWeaponsJson") }) do
		for wid, ok in pairs(decodeStringSetFromJsonOrCsv(rawWep)) do
			if ok then
				wepSet[wid] = true
			end
		end
	end
	if type(GameConfig.WeaponOrder) == "table" then
		for _, wid in ipairs(GameConfig.WeaponOrder) do
			local s = tostring(wid)
			if player:GetAttribute("UnlockedWeapon_" .. s) == true or player:GetAttribute("OwnedWeapon_" .. s) == true then
				wepSet[s] = true
			end
		end
	end
	local eqWep = tostring(player:GetAttribute("EquippedWeapon") or "")
	if eqWep ~= "" then
		wepSet[eqWep] = true
	end
	local wepCount = 0
	for _, ok in pairs(wepSet) do
		if ok then
			wepCount += 1
		end
	end

	-- Best equipped/owned Armor Vest tier (persisted across sessions via BestVestTier & OwnedArmorVests)
	local eqVest = tostring(
		player:GetAttribute("EquippedArmorVest")
			or (if prof and type(prof.EquippedArmorVest) == "string" then prof.EquippedArmorVest else "StarterTacShirt")
	)
	local bestVestTier = math.max(
		resolveVestTier(eqVest),
		tonumber(player:GetAttribute("BestVestTier")) or 1,
		if prof then (tonumber(prof.BestVestTier) or 1) else 1
	)
	if prof and type(prof.OwnedArmorVests) == "table" then
		for vid, ok in pairs(prof.OwnedArmorVests) do
			if type(vid) == "string" and ok == true then
				bestVestTier = math.max(bestVestTier, resolveVestTier(vid))
			end
		end
	end
	for _, rawVestSet in ipairs({ player:GetAttribute("OwnedArmorVestsCSV"), player:GetAttribute("OwnedArmorVestsJson") }) do
		for vid, ok in pairs(decodeStringSetFromJsonOrCsv(rawVestSet)) do
			if ok then
				bestVestTier = math.max(bestVestTier, resolveVestTier(vid))
			end
		end
	end
	if state then
		if bestVestTier > state.PeakVestTier then
			state.PeakVestTier = bestVestTier
		else
			bestVestTier = math.max(bestVestTier, state.PeakVestTier)
		end
	end

	-- Owned Vehicles count
	local vehSet = decodeOwnedVehicleSet(player, prof)
	local vehCount = 0
	for _, ok in pairs(vehSet) do
		if ok then
			vehCount += 1
		end
	end

	-- Total Upgrade Levels across all 16 tracks
	local upgradesCfg = GameConfig.Upgrades
	local maxUpgCfg = tonumber(upgradesCfg and upgradesCfg.MaxLevel) or 30
	local oneIsFreeStock = type(upgradesCfg) == "table"
		and type(upgradesCfg.LevelCosts) == "table"
		and #upgradesCfg.LevelCosts == maxUpgCfg
		and tonumber(upgradesCfg.LevelCosts[1]) == 0

	local totalUpgrades = 0
	for _, tid in ipairs(ALL_UPGRADE_TRACKS) do
		local rawLvl = player:GetAttribute("Upgrade_" .. tid)
		if rawLvl == nil then
			rawLvl = player:GetAttribute(tid .. "Level")
		end
		if rawLvl == nil and prof and type(prof.Upgrades) == "table" then
			rawLvl = prof.Upgrades[tid]
		end
		local lvl = math.max(0, math.floor(tonumber(rawLvl) or 0))
		if oneIsFreeStock then
			totalUpgrades += math.max(0, lvl - 1)
		else
			totalUpgrades += lvl
		end
	end

	return {
		AliensDefeated = math.floor(aliens),
		BestWave = math.floor(bestWave),
		BossesDefeated = math.floor(bosses),
		CitizensSaved = math.floor(citizens),
		SideChapters = math.floor(sideChapters),
		OwnedWeapons = math.max(1, wepCount),
		BestVestTier = math.max(1, bestVestTier),
		OwnedVehicles = math.max(1, vehCount),
		TotalUpgrades = math.max(0, totalUpgrades),
	}
end

local function syncClaimedSetsIntoState(player: Player, profile: any?, state: PlayerProgressionState)
	if type(profile) == "table" then
		for _, mTbl in ipairs({ profile.ClaimedLevelMilestones, profile.ClaimedLevelCrates, profile.ClaimedMilestones }) do
			if type(mTbl) == "table" then
				for k, v in pairs(mTbl) do
					if type(k) == "string" and v == true then
						state.ClaimedMilestones[k] = true
					end
				end
			end
		end
		for _, aTbl in ipairs({ profile.ClaimedAchievements, profile.UnlockedAwards }) do
			if type(aTbl) == "table" then
				for k, v in pairs(aTbl) do
					if type(k) == "string" and v == true then
						state.ClaimedAchievements[k] = true
					end
				end
			end
		end
	end
	for _, attrName in ipairs({ "ClaimedLevelMilestonesJson", "ClaimedLevelCratesJson", "ClaimedMilestonesJson" }) do
		for k, v in pairs(decodeStringSetFromJsonOrCsv(player:GetAttribute(attrName))) do
			if v then
				state.ClaimedMilestones[k] = true
			end
		end
	end
	for _, attrName in ipairs({ "ClaimedAchievementsJson", "UnlockedAwardsJson" }) do
		for k, v in pairs(decodeStringSetFromJsonOrCsv(player:GetAttribute(attrName))) do
			if v then
				state.ClaimedAchievements[k] = true
			end
		end
	end
end

local function buildSideStoriesView(player: Player?, profile: any?): ({ SideStoryArcView }, string, number)
	local activeArcId = "VanceXenoLab"
	local arcChaptersMap: { [string]: number } = {}
	local completedMap: { [string]: boolean } = {}

	if type(profile) == "table" and type(profile.SideStoryProgress) == "table" then
		local ssp = profile.SideStoryProgress
		if type(ssp.ActiveArcId) == "string" and ssp.ActiveArcId ~= "" then
			activeArcId = ssp.ActiveArcId
		end
		if type(ssp.ArcChapters) == "table" then
			for k, v in pairs(ssp.ArcChapters) do
				if type(k) == "string" and tonumber(v) then
					arcChaptersMap[k] = math.floor(tonumber(v) :: number)
				end
			end
		end
		if type(ssp.CompletedArcs) == "table" then
			for k, v in pairs(ssp.CompletedArcs) do
				if type(k) == "string" and v == true then
					completedMap[k] = true
				end
			end
		end
	end

	if player then
		local attrArc = player:GetAttribute("ActiveSideStoryArc")
		if type(attrArc) == "string" and attrArc ~= "" then
			activeArcId = attrArc
		end
		local rawJson = player:GetAttribute("SideStoryProgressJson")
		if type(rawJson) == "string" and rawJson ~= "" then
			local ok, decoded = pcall(function()
				return HttpService:JSONDecode(rawJson)
			end)
			if ok and type(decoded) == "table" then
				if type(decoded.ActiveArcId) == "string" and decoded.ActiveArcId ~= "" and (attrArc == nil or attrArc == "") then
					activeArcId = decoded.ActiveArcId
				end
				if type(decoded.ArcChapters) == "table" then
					for k, v in pairs(decoded.ArcChapters) do
						if type(k) == "string" and tonumber(v) then
							arcChaptersMap[k] = math.max(arcChaptersMap[k] or 1, math.floor(tonumber(v) :: number))
						end
					end
				end
				if type(decoded.CompletedArcs) == "table" then
					for k, v in pairs(decoded.CompletedArcs) do
						if type(k) == "string" and v == true then
							completedMap[k] = true
						end
					end
				end
			end
		end
	end

	local arcOrder = getCanonicalSideStoryOrder()
	local cfgArcs = (GameConfig :: any).SideStoryArcs
	local views: { SideStoryArcView } = {}
	local totalCleared = 0

	local validActive = false
	for _, arcId in ipairs(arcOrder) do
		if arcId == activeArcId then
			validActive = true
			break
		end
	end
	if not validActive and #arcOrder > 0 then
		activeArcId = arcOrder[1]
	end

	for idx, arcId in ipairs(arcOrder) do
		local cfgArc = if type(cfgArcs) == "table" then cfgArcs[arcId] else nil
		if cfgArc == nil and type(cfgArcs) == "table" then
			for _, item in ipairs(cfgArcs) do
				if type(item) == "table" and tostring(item.Id or "") == arcId then
					cfgArc = item
					break
				end
			end
		end
		local defArc = DEFAULT_ARC_BY_ID[arcId] or DEFAULT_SIDE_STORY_ARCS[((idx - 1) % #DEFAULT_SIDE_STORY_ARCS) + 1]

		local title = tostring(
			(cfgArc and (cfgArc.Title or cfgArc.Name or cfgArc.DisplayName))
				or defArc.Title
				or arcId
		)
		local npcName = tostring(
			(cfgArc and (cfgArc.NPCName or cfgArc.MentorName or cfgArc.Speaker or cfgArc.CharacterName))
				or defArc.NPCName
				or "Ironhaven Commander"
		)
		local callsign = tostring(
			(cfgArc and (cfgArc.Callsign or cfgArc.NPCCallsign or cfgArc.ShortTitle))
				or defArc.Callsign
				or string.upper(npcName)
		)
		local npcRole = tostring(
			(cfgArc and (cfgArc.NPCRole or cfgArc.Role or cfgArc.Subtitle))
				or defArc.NPCRole
				or "Resistance Specialist"
		)
		local bonusText = tostring(
			(cfgArc and (cfgArc.PassiveBonusText or cfgArc.ArcBonusText or cfgArc.CompletionBonus or cfgArc.BonusDescription or cfgArc.PassivePerk))
				or defArc.PassiveBonusText
				or "+10% Tactical Combat Bonus"
		)

		local accentRGB = defArc.AccentRGB or { 65, 220, 255 }
		if cfgArc and typeof(cfgArc.Color) == "Color3" then
			local c: Color3 = cfgArc.Color
			accentRGB = { math.floor(c.R * 255), math.floor(c.G * 255), math.floor(c.B * 255) }
		elseif cfgArc and typeof(cfgArc.AccentColor) == "Color3" then
			local c: Color3 = cfgArc.AccentColor
			accentRGB = { math.floor(c.R * 255), math.floor(c.G * 255), math.floor(c.B * 255) }
		end

		local cfgChapters = if cfgArc and type(cfgArc.Chapters) == "table" then cfgArc.Chapters else nil
		local defChapters = defArc.Chapters or {}
		local numChapters = if cfgChapters and #cfgChapters > 0 then #cfgChapters else 4

		local rawCurChapter = math.clamp(math.floor(tonumber(arcChaptersMap[arcId]) or 1), 1, numChapters + 1)
		local isDone = (completedMap[arcId] == true) or (rawCurChapter > numChapters)
		if isDone then
			rawCurChapter = numChapters + 1
		end
		local clearedInArc = math.clamp(rawCurChapter - 1, 0, numChapters)
		totalCleared += clearedInArc

		local chapterViews: { SideStoryChapterView } = {}
		for chIdx = 1, numChapters do
			local cSrc = if cfgChapters and type(cfgChapters[chIdx]) == "table" then cfgChapters[chIdx] else nil
			local dSrc = if type(defChapters[chIdx]) == "table" then defChapters[chIdx] else nil
			local chTitle = tostring(
				(cSrc and (cSrc.Title or cSrc.Name))
					or (dSrc and dSrc.Title)
					or string.format("Ch.%d: Tactical Operation", chIdx)
			)
			local chObj = tostring(
				(cSrc and (cSrc.Objective or cSrc.Description or cSrc.GoalText or cSrc.Summary))
					or (dSrc and dSrc.Objective)
					or "Complete district tactical objective"
			)
			local chStatus: "Cleared" | "Active" | "Locked" = "Locked"
			if isDone or chIdx < rawCurChapter then
				chStatus = "Cleared"
			elseif chIdx == rawCurChapter then
				chStatus = "Active"
			end
			table.insert(chapterViews, {
				Chapter = chIdx,
				Title = chTitle,
				Objective = chObj,
				Status = chStatus,
			})
		end

		table.insert(views, {
			Order = idx,
			Id = arcId,
			Title = title,
			Callsign = callsign,
			NPCName = npcName,
			NPCRole = npcRole,
			PassiveBonusText = bonusText,
			AccentRGB = accentRGB,
			CurrentChapter = math.min(rawCurChapter, numChapters),
			TotalChapters = numChapters,
			Completed = isDone,
			IsActiveArc = (arcId == activeArcId),
			BonusActive = isDone,
			Chapters = chapterViews,
		})
	end

	return views, activeArcId, totalCleared
end

--------------------------------------------------------------------------------
-- Continuous Milestone & Trophy Evaluation + Attribute Replication
--------------------------------------------------------------------------------
local function evaluateAndSyncMilestonesForPlayer(player: Player, profileHint: any?, allowToastFire: boolean)
	if not player.Parent or player:GetAttribute("DataLoaded") ~= true then
		return
	end
	local state = playerProgression[player.UserId]
	if not state then
		return
	end

	local prof = if type(profileHint) == "table" then profileHint else fetchLivePlayerProfile(player)
	syncClaimedSetsIntoState(player, prof, state)

	local curLevel = state.Level
	local xpRatio = if curLevel < MAX_LEVEL and state.XPRequired > 0
		then math.clamp(state.XP / state.XPRequired, 0, 1)
		else 1.0
	local stats = computePlayerStatsForAwards(player, prof, state)

	local unclaimedCount = 0
	local nextMilestoneSpec: LevelMilestoneSpec? = nil
	local prevMilestoneLevel = 1

	for _, mSpec in ipairs(LEVEL_MILESTONES) do
		local isClaimed = state.ClaimedMilestones[mSpec.Id] == true
		local isEligible = curLevel >= mSpec.Level
		if isEligible then
			if not state.KnownUnlockedMilestones[mSpec.Id] then
				state.KnownUnlockedMilestones[mSpec.Id] = true
				if allowToastFire and state.UnlockTrackingSeeded and not isClaimed then
					MilestoneUnlockedRemote:FireClient(player, {
						Kind = "LevelMilestone",
						Id = mSpec.Id,
						Level = mSpec.Level,
						Title = mSpec.Title,
						PrizeText = formatMilestonePrizeText(mSpec),
						Tier = mSpec.Tier,
					})
				end
			end
			if not isClaimed then
				unclaimedCount += 1
				if not nextMilestoneSpec then
					nextMilestoneSpec = mSpec
				end
			end
		elseif not nextMilestoneSpec then
			nextMilestoneSpec = mSpec
		end

		if nextMilestoneSpec ~= mSpec then
			prevMilestoneLevel = mSpec.Level
		end
	end

	for _, ach in ipairs(ACHIEVEMENTS_CATALOG) do
		local isClaimed = state.ClaimedAchievements[ach.Id] == true
		local curVal = stats[ach.StatKey] or 0
		local isEligible = curVal >= ach.Goal
		if isEligible then
			if not state.KnownUnlockedAchievements[ach.Id] then
				state.KnownUnlockedAchievements[ach.Id] = true
				if allowToastFire and state.UnlockTrackingSeeded and not isClaimed then
					MilestoneUnlockedRemote:FireClient(player, {
						Kind = "Achievement",
						Id = ach.Id,
						Category = ach.CategoryLabel,
						Title = ach.Title,
						PrizeText = string.format("+$%s + %d Cores", formatWithCommas(ach.CashReward), ach.CoreReward),
						Tier = ach.Tier,
					})
				end
			end
			if not isClaimed then
				unclaimedCount += 1
			end
		end
	end

	state.UnlockTrackingSeeded = true

	local nextTitle = "ALL 25 CRATES CLAIMED"
	local nextPrizeText = "APEX SAVIOR OF IRONHAVEN"
	local nextProg = 1.0

	if nextMilestoneSpec then
		nextTitle = nextMilestoneSpec.Title
		nextPrizeText = formatMilestonePrizeText(nextMilestoneSpec)
		if curLevel >= nextMilestoneSpec.Level then
			nextProg = 1.0
		else
			local effectiveLvl = curLevel + xpRatio
			local span = math.max(1, nextMilestoneSpec.Level - prevMilestoneLevel)
			nextProg = math.clamp((effectiveLvl - prevMilestoneLevel) / span, 0, 1)
		end
	end

	local roundedNextProg = tonumber(string.format("%.3f", nextProg)) or nextProg

	player:SetAttribute("CommanderRankTitle", state.RankTitle)
	player:SetAttribute("UnclaimedMilestoneCount", unclaimedCount)
	player:SetAttribute("NextMilestoneTitle", nextTitle)
	player:SetAttribute("NextMilestonePrizeText", nextPrizeText)
	player:SetAttribute("NextMilestoneProgress", roundedNextProg)
end

-- Pure `cash / cost` clamped `0..1` across unowned vehicles sorted by price + live `NextMilestoneLabel`
local function syncNextVehicleUnlockProgress(player: Player)
	if player:GetAttribute("DataLoaded") ~= true then
		return
	end

	local cash = math.max(0, tonumber(player:GetAttribute("Cash")) or 0)
	local ownedSet = decodeOwnedVehicleSet(player, nil)
	local state = playerProgression[player.UserId]
	local curLevel = if state
		then state.Level
		else math.clamp(math.floor(tonumber(player:GetAttribute("Level")) or 1), 1, MAX_LEVEL)
	local curXP = if state
		then state.XP
		else math.max(0, math.floor(tonumber(player:GetAttribute("XP")) or 0))
	local xpReq = if state and state.XPRequired > 0
		then state.XPRequired
		else getXPRequiredForLevel(curLevel)
	local xpRatio = if curLevel < MAX_LEVEL and xpReq > 0
		then math.clamp(curXP / xpReq, 0, 1)
		else 0

	local nextRankNum = math.min(MAX_LEVEL, curLevel + 1)
	local nextCrateReward = if curLevel < MAX_LEVEL then getLevelUpCashReward(nextRankNum) else 0
	local nextCoreReward = if curLevel < MAX_LEVEL then getLevelUpCoreReward(nextRankNum) else 0
	player:SetAttribute("NextRankCrateReward", nextCrateReward)
	player:SetAttribute("NextRankCoreReward", nextCoreReward)
	player:SetAttribute("MaxCommanderRank", MAX_LEVEL)

	local targetVehicle: SortedVehicleEntry? = nil
	for _, entry in ipairs(SORTED_UNLOCKABLE_VEHICLES) do
		if not ownedSet[entry.Id] then
			targetVehicle = entry
			break
		end
	end

	if not targetVehicle then
		local top = SORTED_UNLOCKABLE_VEHICLES[#SORTED_UNLOCKABLE_VEHICLES]
		if top then
			player:SetAttribute("AllVehiclesUnlocked", true)
			player:SetAttribute("NextUnlockVehicleId", top.Id)
			player:SetAttribute("NextUnlockVehicleName", top.DisplayName)
			player:SetAttribute("NextUnlockVehicleCost", top.Price)
			player:SetAttribute("NextUnlockVehicleTier", top.SmashTier)
			player:SetAttribute("NextUnlockTierColor", GameConfig.GetSmashTierColor(top.SmashTier))
			player:SetAttribute("NextUnlockProgress", 1.0)
			player:SetAttribute("NextUnlockProgressRatio", 1.0)
			player:SetAttribute("CanAffordNextVehicle", false)
		end

		local milestoneLabel = if curLevel < MAX_LEVEL
			then (if nextRankNum % 5 == 0
				then string.format("RANK %d MILESTONE (+$%s +%d CORES)", nextRankNum, formatWithCommas(nextCrateReward), nextCoreReward)
				else string.format("RANK %d CRATE (+$%s +%d CORES)", nextRankNum, formatWithCommas(nextCrateReward), nextCoreReward))
			else "MAX RANK 100 COMMANDER!"
		player:SetAttribute("NextMilestoneLabel", milestoneLabel)
		return
	end

	local canAfford = cash >= targetVehicle.Price
	local progress = math.clamp(cash / math.max(1, targetVehicle.Price), 0, 1)
	if canAfford then
		progress = 1.0
	end
	local roundedProgress = tonumber(string.format("%.3f", progress)) or progress

	player:SetAttribute("AllVehiclesUnlocked", false)
	player:SetAttribute("NextUnlockVehicleId", targetVehicle.Id)
	player:SetAttribute("NextUnlockVehicleName", targetVehicle.DisplayName)
	player:SetAttribute("NextUnlockVehicleCost", targetVehicle.Price)
	player:SetAttribute("NextUnlockVehicleTier", targetVehicle.SmashTier)
	player:SetAttribute("NextUnlockTierColor", GameConfig.GetSmashTierColor(targetVehicle.SmashTier))
	player:SetAttribute("NextUnlockProgress", roundedProgress)
	player:SetAttribute("NextUnlockProgressRatio", roundedProgress)
	player:SetAttribute("CanAffordNextVehicle", canAfford)

	local formattedPrice = formatWithCommas(targetVehicle.Price)
	local milestoneLabel: string
	if canAfford then
		milestoneLabel = string.format("TAP TO UNLOCK: %s!", targetVehicle.DisplayName)
	elseif curLevel < MAX_LEVEL and xpRatio >= 0.85 and progress < xpRatio then
		milestoneLabel = string.format(
			"RANK %d CRATE (+$%s +%d CORES)",
			nextRankNum,
			formatWithCommas(nextCrateReward),
			nextCoreReward
		)
	else
		milestoneLabel = string.format("NEXT CAR: %s ($%s)", targetVehicle.DisplayName, formattedPrice)
	end

	player:SetAttribute("NextMilestoneLabel", milestoneLabel)
end

local function ensureLevelLeaderstat(player: Player, initialLevel: number): IntValue
	local ls = player:FindFirstChild("leaderstats")
	if not (ls and ls:IsA("Folder")) then
		ls = Instance.new("Folder")
		ls.Name = "leaderstats"
		ls.Parent = player
	end
	local lvlValue = ls:FindFirstChild("Level")
	if lvlValue and lvlValue:IsA("IntValue") then
		lvlValue.Value = initialLevel
		return lvlValue
	end
	local iv = Instance.new("IntValue")
	iv.Name = "Level"
	iv.Value = initialLevel
	iv.Parent = ls
	return iv
end

local function syncProgressionAttributes(player: Player, state: PlayerProgressionState)
	if player:GetAttribute("DataLoaded") ~= true then
		return
	end

	local currentTier, nextTier = getRankInfoForLevel(state.Level)
	state.RankTitle = currentTier.Title
	state.XPRequired = getXPRequiredForLevel(state.Level)

	local ratio = 1.0
	if state.Level < MAX_LEVEL and state.XPRequired > 0 then
		ratio = math.clamp(state.XP / state.XPRequired, 0, 1)
	end

	player:SetAttribute("Level", state.Level)
	player:SetAttribute("DefenderLevel", state.Level)
	local levelWeaponBonus = computeLevelWeaponUpgradeBonus(state.Level)
	local curWeaponBonus = tonumber(player:GetAttribute("WeaponUpgradeBonus"))
	local externalShopBonus = if curWeaponBonus ~= nil
		then math.max(0, math.floor(curWeaponBonus) - state.AppliedWeaponLevelBonus)
		else 0
	state.AppliedWeaponLevelBonus = levelWeaponBonus
	player:SetAttribute("WeaponUpgradeBonus", externalShopBonus + levelWeaponBonus)
	player:SetAttribute("XP", state.XP)
	player:SetAttribute("TotalXP", state.TotalXP)
	player:SetAttribute("XPRequired", state.XPRequired)
	player:SetAttribute("XPProgressRatio", tonumber(string.format("%.3f", ratio)) or ratio)
	player:SetAttribute("RankTitle", state.RankTitle)
	player:SetAttribute("CommanderRankTitle", state.RankTitle)
	player:SetAttribute("NextRankTitle", if nextTier then nextTier.Title else "MAX RANK")
	player:SetAttribute("NextRankLevel", if nextTier then nextTier.MinLevel else MAX_LEVEL)

	syncNextVehicleUnlockProgress(player)
	evaluateAndSyncMilestonesForPlayer(player, nil, true)

	local lvlStat = ensureLevelLeaderstat(player, state.Level)
	lvlStat.Value = state.Level
end

local function spawnCelebratoryLevelUpVFX(player: Player, newLevel: number, tier: RankTier)
	local character = player.Character
	if not character then
		return
	end
	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then
		return
	end

	local ring = Instance.new("Part")
	ring.Name = "RankUpCrateShockwave_" .. tostring(newLevel)
	ring.Shape = Enum.PartType.Cylinder
	ring.Material = Enum.Material.Neon
	ring.Color = tier.BadgeColor
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.Transparency = 0.15
	ring.Size = Vector3.new(0.6, 6, 6)
	ring.CFrame = CFrame.new(rootPart.Position) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = Workspace

	task.spawn(function()
		local steps = 20
		for i = 1, steps do
			local alpha = i / steps
			local radius = 6 + alpha * 38
			ring.Size = Vector3.new(math.max(0.15, 0.6 * (1 - alpha)), radius, radius)
			ring.Transparency = 0.15 + (0.85 * alpha)
			ring.CFrame = CFrame.new(rootPart.Position) * CFrame.Angles(0, 0, math.rad(90))
			task.wait(0.025)
		end
		ring:Destroy()
	end)
end

local function grantCashBonus(player: Player, cashBonus: number, reason: string)
	if cashBonus <= 0 or not player.Parent then
		return
	end
	local prevCash = tonumber(player:GetAttribute("Cash")) or 0
	AddCashBindable:Fire(player, cashBonus, reason)
	local afterCash = tonumber(player:GetAttribute("Cash")) or 0
	if afterCash < prevCash + cashBonus then
		local targetCash = prevCash + cashBonus
		player:SetAttribute("Cash", targetCash)
		UpdatePlayerDataEvent:Fire(player, { Cash = targetCash })
		WalletUpdatedRemote:FireClient(player, targetCash, cashBonus, reason)
	end
end

local function grantAlienCoreBonus(player: Player, coreBonus: number, reason: string)
	if coreBonus <= 0 or not player.Parent then
		return
	end
	local prevCores = tonumber(player:GetAttribute("AlienCores")) or 0
	local awardCoresEv = ServerStorage:FindFirstChild("AwardAlienCoresBindable")
	if awardCoresEv and awardCoresEv:IsA("BindableEvent") then
		awardCoresEv:Fire(player, coreBonus, reason)
		local afterCores = tonumber(player:GetAttribute("AlienCores")) or 0
		if afterCores < prevCores + coreBonus then
			local targetCores = prevCores + coreBonus
			player:SetAttribute("AlienCores", targetCores)
			UpdatePlayerDataEvent:Fire(player, { AlienCores = targetCores })
		end
	else
		local targetCores = prevCores + coreBonus
		player:SetAttribute("AlienCores", targetCores)
		UpdatePlayerDataEvent:Fire(player, { AlienCores = targetCores })
	end
end

local function appendCsvToken(rawCsv: string, defaultFirst: string, newToken: string): string
	local seen: { [string]: boolean } = {}
	local list: { string } = {}
	for tok in string.gmatch(rawCsv, "([^,%s]+)") do
		if tok ~= "" and not seen[tok] then
			seen[tok] = true
			table.insert(list, tok)
		end
	end
	if #list == 0 and defaultFirst ~= "" then
		seen[defaultFirst] = true
		table.insert(list, defaultFirst)
	end
	if newToken ~= "" and not seen[newToken] then
		seen[newToken] = true
		table.insert(list, newToken)
	end
	return table.concat(list, ",")
end

local function appendJsonStringArray(rawJson: any, defaultFirst: string, newToken: string): string
	local set = decodeStringSetFromJsonOrCsv(rawJson)
	if defaultFirst ~= "" then
		set[defaultFirst] = true
	end
	if newToken ~= "" then
		set[newToken] = true
	end
	local arr: { string } = {}
	for k, ok in pairs(set) do
		if ok then
			table.insert(arr, k)
		end
	end
	table.sort(arr)
	local okEnc, enc = pcall(function()
		return HttpService:JSONEncode(arr)
	end)
	return if okEnc then enc else "[]"
end

local function grantPermanentGearUnlock(player: Player, gearKind: GearUnlockKind?, gearId: string?): string?
	if not gearKind or not gearId or gearId == "" then
		return nil
	end
	local displayName = resolveGearDisplayName(gearKind, gearId, gearId) or gearId

	if gearKind == "Weapon" then
		local nextCsv = appendCsvToken(tostring(player:GetAttribute("OwnedWeaponsCSV") or "StarterBlaster"), "StarterBlaster", gearId)
		player:SetAttribute("UnlockedWeapon_" .. gearId, true)
		player:SetAttribute("OwnedWeaponsCSV", nextCsv)
		UpdatePlayerDataEvent:Fire(player, "UnlockWeapon", gearId)
		UnlockCustomizationBindable:Fire(player, "Weapon", gearId, false)
	elseif gearKind == "ArmorVest" then
		local nextCsv = appendCsvToken(tostring(player:GetAttribute("OwnedArmorVestsCSV") or "StarterTacShirt"), "StarterTacShirt", gearId)
		local nextJson = appendJsonStringArray(player:GetAttribute("OwnedArmorVestsJson"), "StarterTacShirt", gearId)
		player:SetAttribute("OwnedArmorVest_" .. gearId, true)
		player:SetAttribute("UnlockedArmorVest_" .. gearId, true)
		player:SetAttribute("OwnedArmorVestsCSV", nextCsv)
		player:SetAttribute("OwnedArmorVestsJson", nextJson)
		UpdatePlayerDataEvent:Fire(player, "UnlockArmorVest", gearId)
		UnlockCustomizationBindable:Fire(player, "ArmorVest", gearId, false)
	elseif gearKind == "Vehicle" then
		local nextJson = appendJsonStringArray(player:GetAttribute("UnlockedVehicles"), "Compact", gearId)
		player:SetAttribute("Unlocked_" .. gearId, true)
		player:SetAttribute("Owned_" .. gearId, true)
		player:SetAttribute("UnlockedVehicles", nextJson)
		player:SetAttribute("OwnedVehicles", nextJson)
		UpdatePlayerDataEvent:Fire(player, "UnlockVehicle", gearId)
		UnlockCustomizationBindable:Fire(player, "Vehicle", gearId, false)
	end

	return displayName
end

--------------------------------------------------------------------------------
-- Milestones, Awards & Side-Story Remote Handlers
--------------------------------------------------------------------------------
local function buildMilestonesAndAwardsPayload(player: Player?): { [string]: any }
	local state = if player then playerProgression[player.UserId] else nil
	local prof = fetchLivePlayerProfile(player)
	if player and state then
		syncClaimedSetsIntoState(player, prof, state)
	end

	local curLevel = if state
		then state.Level
		elseif player then math.clamp(math.floor(tonumber(player:GetAttribute("Level")) or 1), 1, MAX_LEVEL)
		else 1
	local curXP = if state
		then state.XP
		elseif player then math.max(0, math.floor(tonumber(player:GetAttribute("XP")) or 0))
		else 0
	local xpForNext = getXPRequiredForLevel(curLevel)
	local curTier, nextTier = getRankInfoForLevel(curLevel)
	local stats = computePlayerStatsForAwards(player, prof, state)

	local claimedMilestones: { [string]: boolean } = {}
	local claimedAchievements: { [string]: boolean } = {}
	if state then
		for k, v in pairs(state.ClaimedMilestones) do
			if v then
				claimedMilestones[k] = true
			end
		end
		for k, v in pairs(state.ClaimedAchievements) do
			if v then
				claimedAchievements[k] = true
			end
		end
	elseif type(prof) == "table" then
		if type(prof.ClaimedLevelMilestones) == "table" then
			for k, v in pairs(prof.ClaimedLevelMilestones) do
				if type(k) == "string" and v == true then
					claimedMilestones[k] = true
				end
			end
		end
		if type(prof.ClaimedAchievements) == "table" then
			for k, v in pairs(prof.ClaimedAchievements) do
				if type(k) == "string" and v == true then
					claimedAchievements[k] = true
				end
			end
		end
	end

	local unclaimedCount = 0
	local milestonesOut = {}
	for _, mSpec in ipairs(LEVEL_MILESTONES) do
		local claimed = claimedMilestones[mSpec.Id] == true
		local eligible = curLevel >= mSpec.Level
		if eligible and not claimed then
			unclaimedCount += 1
		end
		local gearName = resolveGearDisplayName(mSpec.GearKind, mSpec.GearId, mSpec.GearDefaultName)
		local prog = if curLevel >= mSpec.Level
			then 1.0
			else math.clamp(curLevel / math.max(1, mSpec.Level), 0, 1)
		table.insert(milestonesOut, {
			Order = mSpec.Order,
			Id = mSpec.Id,
			Level = mSpec.Level,
			Title = mSpec.Title,
			Tier = mSpec.Tier,
			CashReward = mSpec.CashReward,
			CoreReward = mSpec.CoreReward,
			GearKind = mSpec.GearKind,
			GearId = mSpec.GearId,
			GearName = gearName,
			PrizeText = formatMilestonePrizeText(mSpec),
			Progress = tonumber(string.format("%.3f", prog)) or prog,
			CurrentLevel = curLevel,
			Eligible = eligible,
			Unlocked = eligible,
			Claimed = claimed,
			CanClaim = eligible and not claimed,
		})
	end

	local achievementsOut = {}
	for _, ach in ipairs(ACHIEVEMENTS_CATALOG) do
		local claimed = claimedAchievements[ach.Id] == true
		local currentVal = math.max(0, stats[ach.StatKey] or 0)
		local eligible = currentVal >= ach.Goal
		if eligible and not claimed then
			unclaimedCount += 1
		end
		local prog = math.clamp(currentVal / math.max(1, ach.Goal), 0, 1)
		table.insert(achievementsOut, {
			Order = ach.Order,
			Id = ach.Id,
			Category = ach.Category,
			CategoryLabel = ach.CategoryLabel,
			Title = ach.Title,
			Description = ach.Description,
			Tier = ach.Tier,
			StatKey = ach.StatKey,
			Current = currentVal,
			Goal = ach.Goal,
			Progress = tonumber(string.format("%.3f", prog)) or prog,
			CashReward = ach.CashReward,
			CoreReward = ach.CoreReward,
			PrizeText = string.format("+$%s Cash + %d Cores", formatWithCommas(ach.CashReward), ach.CoreReward),
			Eligible = eligible,
			Unlocked = eligible,
			Claimed = claimed,
			CanClaim = eligible and not claimed,
		})
	end

	local sideStoriesOut, activeArcId, totalChaptersCleared = buildSideStoriesView(player, prof)

	return {
		Level = curLevel,
		MaxLevel = MAX_LEVEL,
		XP = curXP,
		XPForNext = xpForNext,
		RankTitle = curTier.Title,
		NextRankTitle = if nextTier then nextTier.Title else "MAX RANK",
		NextRankLevel = if nextTier then nextTier.MinLevel else MAX_LEVEL,
		Cash = if player then (tonumber(player:GetAttribute("Cash")) or 0) else 0,
		AlienCores = if player then (tonumber(player:GetAttribute("AlienCores")) or 0) else 0,
		UnclaimedCount = unclaimedCount,
		ActiveSideStoryArc = activeArcId,
		TotalSideChaptersCleared = math.max(stats.SideChapters, totalChaptersCleared),
		Stats = stats,
		LevelMilestones = milestonesOut,
		Achievements = achievementsOut,
		SideStories = sideStoriesOut,
	}
end

GetMilestonesAndAwardsRemote.OnServerInvoke = function(player: Player)
	return buildMilestonesAndAwardsPayload(player)
end

GetMilestonesAndAwardsServerFn.OnInvoke = function(playerOrNil: Player?)
	return buildMilestonesAndAwardsPayload(playerOrNil)
end

local claimingBusy: { [number]: boolean } = {}

local function resolveMilestoneSpec(rawId: any): LevelMilestoneSpec?
	if type(rawId) == "number" then
		return LEVEL_MILESTONE_BY_LEVEL[math.floor(rawId)]
	elseif type(rawId) == "string" and rawId ~= "" then
		local direct = LEVEL_MILESTONE_BY_ID[rawId] or LEVEL_MILESTONE_BY_ID[string.lower(rawId)]
		if direct then
			return direct
		end
		local numStr = string.match(rawId, "%d+")
		if numStr then
			local n = tonumber(numStr)
			if n then
				return LEVEL_MILESTONE_BY_LEVEL[math.floor(n)]
			end
		end
	end
	return nil
end

ClaimMilestonePrizeRemote.OnServerInvoke = function(player: Player, prizeKind: any, prizeId: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or not player.Parent then
		return { Success = false, Message = "Player unavailable", UnclaimedCount = 0 }
	end
	if player:GetAttribute("DataLoaded") ~= true then
		return { Success = false, Message = "Profile still loading", UnclaimedCount = 0 }
	end
	if claimingBusy[player.UserId] then
		return {
			Success = false,
			Message = "Claim in progress",
			UnclaimedCount = tonumber(player:GetAttribute("UnclaimedMilestoneCount")) or 0,
		}
	end

	claimingBusy[player.UserId] = true
	local state = playerProgression[player.UserId]
	local prof = fetchLivePlayerProfile(player)
	if state then
		syncClaimedSetsIntoState(player, prof, state)
	end

	local curLevel = if state
		then state.Level
		else math.clamp(math.floor(tonumber(player:GetAttribute("Level")) or 1), 1, MAX_LEVEL)
	local stats = computePlayerStatsForAwards(player, prof, state)

	local kindStr = string.lower(tostring(prizeKind or ""))
	local idStr = tostring(prizeId or "")

	local totalCashGranted = 0
	local totalCoresGranted = 0
	local unlockedGearNames: { string } = {}
	local newlyClaimedMilestones: { [string]: boolean } = {}
	local newlyClaimedAchievements: { [string]: boolean } = {}
	local claimedItemsCount = 0
	local singleTitle = ""

	if kindStr == "claimall" or kindStr == "all" or string.lower(idStr) == "all" then
		for _pass = 1, 3 do
			local passClaimed = 0
			for _, mSpec in ipairs(LEVEL_MILESTONES) do
				local already = newlyClaimedMilestones[mSpec.Id] == true
					or (state and state.ClaimedMilestones[mSpec.Id] == true)
					or (type(prof) == "table" and type(prof.ClaimedLevelMilestones) == "table" and prof.ClaimedLevelMilestones[mSpec.Id] == true)
				if not already and curLevel >= mSpec.Level then
					if state then
						state.ClaimedMilestones[mSpec.Id] = true
						state.KnownUnlockedMilestones[mSpec.Id] = true
					end
					newlyClaimedMilestones[mSpec.Id] = true
					claimedItemsCount += 1
					passClaimed += 1
					singleTitle = mSpec.Title
					totalCashGranted += mSpec.CashReward
					totalCoresGranted += mSpec.CoreReward
					local gName = grantPermanentGearUnlock(player, mSpec.GearKind, mSpec.GearId)
					if gName then
						table.insert(unlockedGearNames, gName)
					end
				end
			end
			prof = fetchLivePlayerProfile(player) or prof
			stats = computePlayerStatsForAwards(player, prof, state)
			for _, ach in ipairs(ACHIEVEMENTS_CATALOG) do
				local already = newlyClaimedAchievements[ach.Id] == true
					or (state and state.ClaimedAchievements[ach.Id] == true)
					or (type(prof) == "table" and type(prof.ClaimedAchievements) == "table" and prof.ClaimedAchievements[ach.Id] == true)
				local curVal = stats[ach.StatKey] or 0
				if not already and curVal >= ach.Goal then
					if state then
						state.ClaimedAchievements[ach.Id] = true
						state.KnownUnlockedAchievements[ach.Id] = true
					end
					newlyClaimedAchievements[ach.Id] = true
					claimedItemsCount += 1
					passClaimed += 1
					singleTitle = ach.Title
					totalCashGranted += ach.CashReward
					totalCoresGranted += ach.CoreReward
				end
			end
			if passClaimed == 0 then
				break
			end
		end

		if claimedItemsCount == 0 then
			claimingBusy[player.UserId] = false
			return {
				Success = false,
				Message = "No ready prizes to claim yet!",
				UnclaimedCount = tonumber(player:GetAttribute("UnclaimedMilestoneCount")) or 0,
			}
		end
	elseif kindStr == "levelmilestone" or kindStr == "milestone" or kindStr == "level" then
		local mSpec = resolveMilestoneSpec(prizeId)
		if not mSpec then
			claimingBusy[player.UserId] = false
			return {
				Success = false,
				Message = "Unknown milestone crate",
				UnclaimedCount = tonumber(player:GetAttribute("UnclaimedMilestoneCount")) or 0,
			}
		end
		local already = (state and state.ClaimedMilestones[mSpec.Id] == true)
			or (type(prof) == "table" and type(prof.ClaimedLevelMilestones) == "table" and prof.ClaimedLevelMilestones[mSpec.Id] == true)
		if already then
			claimingBusy[player.UserId] = false
			return {
				Success = false,
				Message = "Milestone crate already claimed",
				UnclaimedCount = tonumber(player:GetAttribute("UnclaimedMilestoneCount")) or 0,
			}
		end
		if curLevel < mSpec.Level then
			claimingBusy[player.UserId] = false
			return {
				Success = false,
				Message = string.format("Reach Commander Lv.%d to claim!", mSpec.Level),
				UnclaimedCount = tonumber(player:GetAttribute("UnclaimedMilestoneCount")) or 0,
			}
		end

		if state then
			state.ClaimedMilestones[mSpec.Id] = true
			state.KnownUnlockedMilestones[mSpec.Id] = true
		end
		newlyClaimedMilestones[mSpec.Id] = true
		claimedItemsCount = 1
		singleTitle = mSpec.Title
		totalCashGranted = mSpec.CashReward
		totalCoresGranted = mSpec.CoreReward
		local gName = grantPermanentGearUnlock(player, mSpec.GearKind, mSpec.GearId)
		if gName then
			table.insert(unlockedGearNames, gName)
		end
	elseif kindStr == "achievement" or kindStr == "trophy" or kindStr == "medal" then
		local ach = ACHIEVEMENT_BY_ID[idStr] or ACHIEVEMENT_BY_ID[string.lower(idStr)]
		if not ach then
			claimingBusy[player.UserId] = false
			return {
				Success = false,
				Message = "Unknown trophy",
				UnclaimedCount = tonumber(player:GetAttribute("UnclaimedMilestoneCount")) or 0,
			}
		end
		local already = (state and state.ClaimedAchievements[ach.Id] == true)
			or (type(prof) == "table" and type(prof.ClaimedAchievements) == "table" and prof.ClaimedAchievements[ach.Id] == true)
		if already then
			claimingBusy[player.UserId] = false
			return {
				Success = false,
				Message = "Trophy reward already claimed",
				UnclaimedCount = tonumber(player:GetAttribute("UnclaimedMilestoneCount")) or 0,
			}
		end
		local curVal = stats[ach.StatKey] or 0
		if curVal < ach.Goal then
			claimingBusy[player.UserId] = false
			return {
				Success = false,
				Message = string.format("Progress %d / %d required!", curVal, ach.Goal),
				UnclaimedCount = tonumber(player:GetAttribute("UnclaimedMilestoneCount")) or 0,
			}
		end

		if state then
			state.ClaimedAchievements[ach.Id] = true
			state.KnownUnlockedAchievements[ach.Id] = true
		end
		newlyClaimedAchievements[ach.Id] = true
		claimedItemsCount = 1
		singleTitle = ach.Title
		totalCashGranted = ach.CashReward
		totalCoresGranted = ach.CoreReward
	else
		claimingBusy[player.UserId] = false
		return {
			Success = false,
			Message = "Invalid prize category",
			UnclaimedCount = tonumber(player:GetAttribute("UnclaimedMilestoneCount")) or 0,
		}
	end

	-- Persist claimed sets, grant Cash & Alien Cores, fire ProfileSync & recalculate attributes
	local patch: { [string]: any } = {}
	if next(newlyClaimedMilestones) ~= nil then
		patch.ClaimedLevelMilestones = newlyClaimedMilestones
		patch.ClaimedLevelCrates = newlyClaimedMilestones
		patch.ClaimedMilestones = newlyClaimedMilestones
	end
	if next(newlyClaimedAchievements) ~= nil then
		patch.ClaimedAchievements = newlyClaimedAchievements
		patch.UnlockedAwards = newlyClaimedAchievements
	end
	if next(patch) ~= nil then
		UpdatePlayerDataEvent:Fire(player, patch)
	end
	local saveEv = ServerStorage:FindFirstChild("SavePlayerDataEvent")
	if saveEv and saveEv:IsA("BindableEvent") then
		saveEv:Fire(player)
	end

	if totalCashGranted > 0 then
		grantCashBonus(player, totalCashGranted, "ClaimMilestonePrize")
	end
	if totalCoresGranted > 0 then
		grantAlienCoreBonus(player, totalCoresGranted, "ClaimMilestonePrize")
	end

	local updatedProf = fetchLivePlayerProfile(player)
	if updatedProf then
		ProfileSyncRemote:FireClient(player, updatedProf)
	end

	syncNextVehicleUnlockProgress(player)
	evaluateAndSyncMilestonesForPlayer(player, updatedProf, false)

	local remainingUnclaimed = tonumber(player:GetAttribute("UnclaimedMilestoneCount")) or 0
	local gearSuffix = if #unlockedGearNames > 0
		then (" + UNLOCKED: " .. table.concat(unlockedGearNames, ", "))
		else ""
	local msg = if claimedItemsCount > 1
		then string.format(
			"CLAIMED %d PRIZES! +$%s +%d Cores%s",
			claimedItemsCount,
			formatWithCommas(totalCashGranted),
			totalCoresGranted,
			gearSuffix
		)
		else string.format(
			"CLAIMED %s! +$%s +%d Cores%s",
			singleTitle,
			formatWithCommas(totalCashGranted),
			totalCoresGranted,
			gearSuffix
		)

	StyleCalloutRemote:FireClient(player, {
		Callout = msg,
		Multiplier = tonumber(player:GetAttribute("ComboMultiplier")) or 1,
		ComboCount = tonumber(player:GetAttribute("ComboCount")) or 1,
		CashAwarded = totalCashGranted,
		CoreReward = totalCoresGranted,
		ChaosAwarded = claimedItemsCount * 200,
		IsLevelUpBanner = true,
	})

	claimingBusy[player.UserId] = false
	return {
		Success = true,
		ClaimedCount = claimedItemsCount,
		CashAwarded = totalCashGranted,
		CoresAwarded = totalCoresGranted,
		UnlockedGear = unlockedGearNames,
		Message = msg,
		UnclaimedCount = remainingUnclaimed,
	}
end

SelectSideStoryArcRemote.OnServerEvent:Connect(function(player: Player, requestedArcId: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or not player.Parent then
		return
	end
	if type(requestedArcId) ~= "string" or requestedArcId == "" then
		return
	end
	local matchedArc: string? = nil
	for _, arcId in ipairs(getCanonicalSideStoryOrder()) do
		if string.lower(arcId) == string.lower(requestedArcId) then
			matchedArc = arcId
			break
		end
	end
	if not matchedArc then
		return
	end

	player:SetAttribute("ActiveSideStoryArc", matchedArc)
	UpdatePlayerDataEvent:Fire(player, "SetActiveSideStoryArc", matchedArc)

	local prof = fetchLivePlayerProfile(player)
	local sideViews, activeId, totalCleared = buildSideStoriesView(player, prof)
	SideStoryStateUpdatedRemote:FireClient(player, {
		ActiveArcId = activeId,
		TotalChaptersCleared = totalCleared,
		SideStories = sideViews,
	})
end)

--------------------------------------------------------------------------------
-- Core XP Award & Level-Up Loop
--------------------------------------------------------------------------------
local function awardXP(player: Player, baseXP: number, sourceReason: string?)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end

	local rawXP = math.max(1, math.floor(tonumber(baseXP) or 0))
	if rawXP <= 0 then
		return
	end

	local state = playerProgression[player.UserId]
	if not state or player:GetAttribute("DataLoaded") ~= true then
		local queue = pendingXPBeforeLoad[player.UserId]
		if not queue then
			queue = {}
			pendingXPBeforeLoad[player.UserId] = queue
		end
		if #queue < 32 then
			table.insert(queue, { Amount = rawXP, Reason = sourceReason })
		end
		return
	end

	local mult = getXPMultiplier(player)
	local finalXP = math.max(1, math.floor(rawXP * mult))

	state.TotalXP += finalXP

	if state.Level >= MAX_LEVEL then
		state.XP = 0
		syncProgressionAttributes(player, state)
		UpdatePlayerDataEvent:Fire(player, {
			Level = state.Level,
			XP = state.XP,
			TotalXP = state.TotalXP,
		})
		return
	end

	state.XP += finalXP
	local leveledUpCount = 0
	local totalCashAwarded = 0
	local totalCoresAwarded = 0
	local hitFiveRankMilestone = false
	local latestMilestoneNote: string? = nil

	while state.Level < MAX_LEVEL do
		local req = getXPRequiredForLevel(state.Level)
		if state.XP >= req then
			state.XP -= req
			state.Level += 1
			leveledUpCount += 1

			local crateBonus = getLevelUpCashReward(state.Level)
			local coreBonus = getLevelUpCoreReward(state.Level)
			totalCashAwarded += crateBonus
			totalCoresAwarded += coreBonus
			if state.Level % 5 == 0 then
				hitFiveRankMilestone = true
			end

			local newTier = getRankInfoForLevel(state.Level)
			if newTier.MinLevel == state.Level and newTier.MilestoneRewardNote then
				latestMilestoneNote = newTier.MilestoneRewardNote
			end
		else
			break
		end
	end

	if state.Level >= MAX_LEVEL then
		state.XP = 0
	end

	UpdatePlayerDataEvent:Fire(player, {
		Level = state.Level,
		XP = state.XP,
		TotalXP = state.TotalXP,
	})
	syncProgressionAttributes(player, state)

	XPGainedRemote:FireClient(player, {
		Amount = finalXP,
		Reason = sourceReason or "ChaosAction",
		Level = state.Level,
		XP = state.XP,
		XPRequired = state.XPRequired,
		RankTitle = state.RankTitle,
	})

	if leveledUpCount > 0 then
		grantCashBonus(player, totalCashAwarded, "RankUpBonusCrate_" .. tostring(state.Level))
		if totalCoresAwarded > 0 then
			grantAlienCoreBonus(player, totalCoresAwarded, "RankUpCoreBonus_" .. tostring(state.Level))
		end
		local tier, nextTier = getRankInfoForLevel(state.Level)
		spawnCelebratoryLevelUpVFX(player, state.Level, tier)

		local formattedCrate = formatWithCommas(totalCashAwarded)
		local levelUpPayload = {
			NewLevel = state.Level,
			LevelsGained = leveledUpCount,
			RankTitle = tier.Title,
			RankColor = {
				R = math.floor(tier.BadgeColor.R * 255),
				G = math.floor(tier.BadgeColor.G * 255),
				B = math.floor(tier.BadgeColor.B * 255),
			},
			CashReward = totalCashAwarded,
			CrateReward = totalCashAwarded,
			CoreReward = totalCoresAwarded,
			IsMilestoneRank = hitFiveRankMilestone or (LEVEL_MILESTONE_BY_LEVEL[state.Level] ~= nil),
			MilestoneNote = latestMilestoneNote
				or string.format(
					"Rank %d Bonus (+$%s +%d Cores) - %s!",
					state.Level,
					formattedCrate,
					totalCoresAwarded,
					tier.Title
				),
			NextRankTitle = if nextTier then nextTier.Title else "MAX RANK",
			NextRankLevel = if nextTier then nextTier.MinLevel else MAX_LEVEL,
			XP = state.XP,
			XPRequired = state.XPRequired,
		}

		LevelUpRemote:FireClient(player, levelUpPayload)
		RootLevelUpRemote:FireClient(player, levelUpPayload)

		local calloutText = if LEVEL_MILESTONE_BY_LEVEL[state.Level] ~= nil
			then string.format(
				"RANK %d %s! +$%s +%d CORES // [J] PRIZE READY!",
				state.Level,
				string.upper(tier.Title),
				formattedCrate,
				totalCoresAwarded
			)
			else string.format(
				"RANK %d %s! +$%s +%d CORES",
				state.Level,
				string.upper(tier.Title),
				formattedCrate,
				totalCoresAwarded
			)
		local calloutBanner = {
			Callout = calloutText,
			Multiplier = tonumber(player:GetAttribute("ComboMultiplier")) or 1,
			ComboCount = tonumber(player:GetAttribute("ComboCount")) or 1,
			CashAwarded = totalCashAwarded,
			CoreReward = totalCoresAwarded,
			ChaosAwarded = leveledUpCount * 250,
			IsLevelUpBanner = true,
			NewLevel = state.Level,
			RankTitle = tier.Title,
		}
		StyleCalloutRemote:FireClient(player, calloutBanner)
		RootStyleCalloutRemote:FireClient(player, calloutBanner)

		LevelUpBindable:Fire(player, state.Level, tier.Title, totalCashAwarded)
		FolderLevelUpBindable:Fire(player, state.Level, tier.Title, totalCashAwarded)
	end
end

--------------------------------------------------------------------------------
-- Event Listeners for Alien Defeats, Bosses, Prop Destructions, Stunts & Takedowns
--------------------------------------------------------------------------------
local defeatedAlienInstances: { [Instance]: boolean } = setmetatable({} :: any, { __mode = "k" })

local function recordAlienDefeatForLifetimeStats(player: Player, targetInst: Instance?, archName: string)
	if not player.Parent or player:GetAttribute("DataLoaded") ~= true then
		return
	end
	local isBoss = false
	if targetInst then
		if
			targetInst:GetAttribute("IsBoss") == true
			or targetInst:GetAttribute("BossHP") ~= nil
			or CollectionService:HasTag(targetInst, "MissionBossTarget")
		then
			isBoss = true
		end
	end
	local upperArch = string.upper(archName)
	if string.find(upperArch, "BOSS", 1, true) ~= nil or string.find(upperArch, "OVERLORD", 1, true) ~= nil then
		isBoss = true
	end

	local beforeAliens = tonumber(player:GetAttribute("TotalAliensDefeated")) or 0
	local beforeBosses = tonumber(player:GetAttribute("TotalBossesDefeated")) or 0

	-- Defer 1 tick so if MissionService/DestructionService already incremented the attribute, we never double-count
	task.defer(function()
		if not player.Parent or player:GetAttribute("DataLoaded") ~= true then
			return
		end
		local nowAliens = tonumber(player:GetAttribute("TotalAliensDefeated")) or 0
		if nowAliens <= beforeAliens then
			player:SetAttribute("TotalAliensDefeated", beforeAliens + 1)
		end
		if isBoss then
			local nowBosses = tonumber(player:GetAttribute("TotalBossesDefeated")) or 0
			if nowBosses <= beforeBosses then
				player:SetAttribute("TotalBossesDefeated", beforeBosses + 1)
			end
		end
		evaluateAndSyncMilestonesForPlayer(player, nil, true)
	end)
end

local function resolveAlienArchetypeXP(rawKeyOrInst: any, fallbackCash: number?): (boolean, number, string)
	local archetypes: any = if type(GameConfig) == "table" then (GameConfig :: any).AlienArchetypes else nil
	local matchedId: string? = nil
	local explicitXP: number? = nil

	if typeof(rawKeyOrInst) == "Instance" then
		local inst = rawKeyOrInst :: Instance
		explicitXP = tonumber(inst:GetAttribute("XPReward") or inst:GetAttribute("AlienXPReward"))
		local attrArch = inst:GetAttribute("AlienArchetype")
			or inst:GetAttribute("Archetype")
			or inst:GetAttribute("AlienType")
			or inst:GetAttribute("MonsterType")
		if type(attrArch) == "string" and attrArch ~= "" then
			matchedId = attrArch
		elseif CollectionService:HasTag(inst, "AlienMonster") or inst:GetAttribute("IsAlienMonster") == true then
			matchedId = inst.Name
		end
	elseif type(rawKeyOrInst) == "table" then
		explicitXP = tonumber(rawKeyOrInst.XPReward or rawKeyOrInst.xpReward or rawKeyOrInst.XP)
		local tblArch = rawKeyOrInst.AlienArchetype
			or rawKeyOrInst.Archetype
			or rawKeyOrInst.archetype
			or rawKeyOrInst.AlienType
			or rawKeyOrInst.alienType
			or rawKeyOrInst.propType
			or rawKeyOrInst.Type
		if type(tblArch) == "string" and tblArch ~= "" then
			matchedId = tblArch
		end
	elseif type(rawKeyOrInst) == "string" and rawKeyOrInst ~= "" then
		matchedId = rawKeyOrInst
	end

	if matchedId and type(archetypes) == "table" then
		local direct = archetypes[matchedId]
		if type(direct) == "table" then
			return true, math.clamp(math.floor(tonumber(explicitXP or direct.XPReward) or 35), 15, 3500), matchedId
		end
		local upperKey = string.upper(matchedId)
		for archKey, archSpec in pairs(archetypes) do
			if type(archKey) == "string" and type(archSpec) == "table" then
				if string.find(upperKey, string.upper(archKey), 1, true) ~= nil then
					return true, math.clamp(math.floor(tonumber(explicitXP or archSpec.XPReward) or 35), 15, 3500), archKey
				end
			end
		end
		if
			string.find(upperKey, "ALIEN", 1, true) ~= nil
			or string.find(upperKey, "SAUCER", 1, true) ~= nil
			or string.find(upperKey, "UFO", 1, true) ~= nil
			or string.find(upperKey, "GUNSHIP", 1, true) ~= nil
			or string.find(upperKey, "CYBERMECH", 1, true) ~= nil
			or string.find(upperKey, "MECH", 1, true) ~= nil
			or string.find(upperKey, "BEHEMOTH", 1, true) ~= nil
			or string.find(upperKey, "OVERLORD", 1, true) ~= nil
			or string.find(upperKey, "BRUTE", 1, true) ~= nil
			or string.find(upperKey, "SKITTER", 1, true) ~= nil
			or string.find(upperKey, "SPIDER", 1, true) ~= nil
		then
			local xpFromCash = math.clamp(math.floor(25 + (tonumber(fallbackCash) or 75) * 0.25), 25, 1800)
			return true, math.clamp(math.floor(tonumber(explicitXP) or xpFromCash), 20, 3500), matchedId
		end
	end

	if explicitXP and explicitXP > 0 then
		return true, math.clamp(math.floor(explicitXP), 15, 3500), tostring(matchedId or "AlienMonster")
	end

	return false, 0, ""
end

local function onAlienWeaponDamage(arg1: any, arg2: any, arg3: any, arg4: any, arg5: any)
	local player: Player? = nil
	local targetInst: Instance? = nil
	local isKill = false
	local explicitXP: number? = nil
	local archetypeHint: any = nil
	local coinHint: number? = nil

	if typeof(arg1) == "Instance" and arg1:IsA("Player") then
		player = arg1
		if typeof(arg2) == "Instance" then
			targetInst = arg2
			archetypeHint = arg2
		else
			archetypeHint = arg2
		end

		if type(arg4) == "boolean" then
			isKill = arg4
			explicitXP = tonumber(arg5)
		elseif type(arg3) == "boolean" then
			isKill = arg3
			explicitXP = tonumber(arg4)
		elseif targetInst ~= nil then
			local instHP = tonumber(targetInst:GetAttribute("HP") or targetInst:GetAttribute("Health") or targetInst:GetAttribute("AlienHP") or targetInst:GetAttribute("BossHP"))
			local hum = if targetInst:IsA("Model") then targetInst:FindFirstChildOfClass("Humanoid") else nil
			if
				targetInst:GetAttribute("Destroyed") == true
				or targetInst:GetAttribute("Dead") == true
				or (instHP ~= nil and instHP <= 0)
				or (hum ~= nil and hum.Health <= 0)
			then
				isKill = true
				explicitXP = tonumber(arg4 or arg5)
			end
		elseif type(arg2) == "string" and arg4 ~= false then
			isKill = true
			explicitXP = tonumber(arg3)
		end
	elseif type(arg1) == "table" then
		local p = arg1.Player or arg1.player or arg1.Attacker or arg1.attacker
		if typeof(p) == "Instance" and p:IsA("Player") then
			player = p
		end
		local tgt = arg1.Target or arg1.target or arg1.Alien or arg1.alien or arg1.Monster or arg1.Model
		if typeof(tgt) == "Instance" then
			targetInst = tgt
		end
		explicitXP = tonumber(arg1.XPReward or arg1.xpReward or arg1.XP)
		coinHint = tonumber(arg1.CoinReward or arg1.CashReward or arg1.cashEarned)
		archetypeHint = targetInst or arg1

		local killFlag = arg1.Killed
		if killFlag == nil then
			killFlag = arg1.killed
		end
		if killFlag == nil then
			killFlag = arg1.IsKill
		end
		if killFlag == nil then
			killFlag = arg1.Defeated
		end
		if killFlag == nil then
			killFlag = arg1.Destroyed
		end

		local remHP = tonumber(arg1.RemainingHP or arg1.remainingHP or arg1.HP or arg1.hp)
		if killFlag == true or (remHP ~= nil and remHP <= 0) then
			isKill = true
		elseif killFlag == nil and remHP == nil and explicitXP ~= nil then
			isKill = true
		elseif killFlag == nil and targetInst ~= nil then
			local instHP = tonumber(targetInst:GetAttribute("HP") or targetInst:GetAttribute("Health") or targetInst:GetAttribute("AlienHP") or targetInst:GetAttribute("BossHP"))
			local hum = if targetInst:IsA("Model") then targetInst:FindFirstChildOfClass("Humanoid") else nil
			if
				targetInst:GetAttribute("Destroyed") == true
				or targetInst:GetAttribute("Dead") == true
				or (instHP ~= nil and instHP <= 0)
				or (hum ~= nil and hum.Health <= 0)
			then
				isKill = true
			end
		end
	end

	if not player or not isKill then
		return
	end
	if targetInst ~= nil then
		if defeatedAlienInstances[targetInst] then
			return
		end
		defeatedAlienInstances[targetInst] = true
	end

	local state = playerProgression[player.UserId]
	if state then
		state.LastAlienKillXPAt = os.clock()
	end

	local _isAlien, resolvedXP, archName = resolveAlienArchetypeXP(archetypeHint, coinHint)
	local finalBaseXP = math.clamp(
		math.floor(tonumber(explicitXP) or (if resolvedXP > 0 then resolvedXP else 35)),
		15,
		3500
	)
	local reasonLabel = if archName ~= "" then ("AlienDefeated:" .. archName) else "AlienDefeated"
	recordAlienDefeatForLifetimeStats(player, targetInst, archName)
	awardXP(player, finalBaseXP, reasonLabel)
end

local function onPropDestroyed(playerOrPayload: any, objectTypeOrInfo: any, baseCashReward: number?)
	local player: Player = playerOrPayload
	local targetInst: Instance? = nil
	if typeof(playerOrPayload) ~= "Instance" and type(playerOrPayload) == "table" and objectTypeOrInfo == nil then
		player = playerOrPayload.player or playerOrPayload.Player
		objectTypeOrInfo = playerOrPayload
		baseCashReward = tonumber(playerOrPayload.cashEarned or playerOrPayload.CashReward or playerOrPayload.CoinReward)
		local maybeInst = playerOrPayload.Target or playerOrPayload.target or playerOrPayload.Instance or playerOrPayload.Model
		if typeof(maybeInst) == "Instance" then
			targetInst = maybeInst
		end
	elseif typeof(objectTypeOrInfo) == "Instance" then
		targetInst = objectTypeOrInfo
	end
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end

	if targetInst ~= nil and defeatedAlienInstances[targetInst] then
		return
	end

	local cashVal = tonumber(baseCashReward) or 15
	if type(objectTypeOrInfo) == "table" then
		cashVal = tonumber(objectTypeOrInfo.CashReward or objectTypeOrInfo.cashEarned or objectTypeOrInfo.CoinReward or objectTypeOrInfo.Value) or cashVal
	elseif typeof(objectTypeOrInfo) == "Instance" then
		cashVal = tonumber(objectTypeOrInfo:GetAttribute("CashReward") or objectTypeOrInfo:GetAttribute("CoinReward")) or cashVal
	end

	local isAlienTarget, alienXP, alienArch = resolveAlienArchetypeXP(targetInst or objectTypeOrInfo, cashVal)
	if isAlienTarget then
		if targetInst ~= nil then
			defeatedAlienInstances[targetInst] = true
		end
		recordAlienDefeatForLifetimeStats(player, targetInst, alienArch)
		awardXP(player, alienXP, if alienArch ~= "" then ("AlienVehicleSmash:" .. alienArch) else "AlienVehicleSmash")
		return
	end

	local state = playerProgression[player.UserId]
	if state then
		local now = os.clock()
		if now - state.LastDestructionXPAt < 0.02 then
			return
		end
		state.LastDestructionXPAt = now
	end

	local xpReward = math.clamp(math.floor(10 + cashVal * 0.35), 12, 120)
	awardXP(player, xpReward, "PropDestroyed")
end

local function onStuntLanded(player: Player, stuntType: string?, rawValue: number?)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	local val = math.clamp(tonumber(rawValue) or 1, 0.5, 12)
	local xpReward = math.clamp(math.floor(18 + val * 10), 22, 110)
	awardXP(player, xpReward, "Stunt:" .. tostring(stuntType or "Jump"))
end

local function onPoliceTakedown(player: Player, _unitType: string?, _worldPos: Vector3?, customBonusCash: number?)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	local state = playerProgression[player.UserId]
	if state then
		local now = os.clock()
		if now - state.LastTakedownXPAt < 0.05 then
			return
		end
		state.LastTakedownXPAt = now
	end

	local bonus = tonumber(customBonusCash) or 140
	local xpReward = math.clamp(math.floor(65 + bonus * 0.25), 75, 220)
	awardXP(player, xpReward, "CopTakedown")
end

DestructionBindable.Event:Connect(onPropDestroyed)
OnObjectDestroyedBindable.Event:Connect(onPropDestroyed)
FolderDestructionBindable.Event:Connect(onPropDestroyed)

local serverEventsAlt = ensureFolder(ServerStorage, "ServerEvents")
local altDestructionBindable = ensureBindableEvent(serverEventsAlt, "DestructionOccurred")
altDestructionBindable.Event:Connect(onPropDestroyed)

local connectedAlienBindables: { [Instance]: boolean } = {}
local function hookAlienWeaponBindable(inst: Instance?)
	if not inst or not inst:IsA("BindableEvent") or connectedAlienBindables[inst] then
		return
	end
	if
		inst.Name == "AlienWeaponDamageBindable"
		or inst.Name == "AlienDefeatedEvent"
		or inst.Name == "AlienKilledEvent"
	then
		connectedAlienBindables[inst] = true
		inst.Event:Connect(onAlienWeaponDamage)
	end
end

hookAlienWeaponBindable(AlienWeaponDamageBindable)
hookAlienWeaponBindable(serverEventsAlt:FindFirstChild("AlienWeaponDamageBindable"))
hookAlienWeaponBindable(serverEventsFolder:FindFirstChild("AlienWeaponDamageBindable"))
ServerStorage.ChildAdded:Connect(hookAlienWeaponBindable)
serverEventsAlt.ChildAdded:Connect(hookAlienWeaponBindable)
serverEventsFolder.ChildAdded:Connect(hookAlienWeaponBindable)

StuntBindable.Event:Connect(onStuntLanded)
FolderStuntBindable.Event:Connect(onStuntLanded)

PoliceTakedownBindable.Event:Connect(onPoliceTakedown)
FolderPoliceTakedownBindable.Event:Connect(onPoliceTakedown)

AwardXPBindable.Event:Connect(function(player: Player, amount: number, reason: string?)
	awardXP(player, amount, reason)
end)
FolderAwardXPBindable.Event:Connect(function(player: Player, amount: number, reason: string?)
	awardXP(player, amount, reason)
end)

GetProgressionTableRemote.OnServerInvoke = function(player: Player)
	local state = playerProgression[player.UserId]
	local curLvl = if state then state.Level else math.clamp(math.floor(tonumber(player:GetAttribute("Level")) or 1), 1, MAX_LEVEL)
	local curTier = getRankInfoForLevel(curLvl)
	local ranksOut = {}
	for i = #RANK_TIERS, 1, -1 do
		local tier = RANK_TIERS[i]
		table.insert(ranksOut, {
			MinLevel = tier.MinLevel,
			Title = tier.Title,
			CashBonus = getLevelUpCashReward(tier.MinLevel),
			CoreBonus = getLevelUpCoreReward(tier.MinLevel),
			Note = tier.MilestoneRewardNote or "",
		})
	end
	return {
		MaxLevel = MAX_LEVEL,
		CurrentLevel = curLvl,
		DefenderLevel = curLvl,
		WeaponUpgradeBonus = tonumber(player:GetAttribute("WeaponUpgradeBonus")) or computeLevelWeaponUpgradeBonus(curLvl),
		CurrentXP = if state then state.XP else (tonumber(player:GetAttribute("XP")) or 0),
		XPRequired = if state then state.XPRequired else getXPRequiredForLevel(curLvl),
		RankTitle = if state then state.RankTitle else curTier.Title,
		CommanderRankTitle = if state then state.RankTitle else curTier.Title,
		UnclaimedMilestoneCount = tonumber(player:GetAttribute("UnclaimedMilestoneCount")) or 0,
		NextMilestoneTitle = tostring(player:GetAttribute("NextMilestoneTitle") or ""),
		NextMilestonePrizeText = tostring(player:GetAttribute("NextMilestonePrizeText") or ""),
		NextMilestoneProgress = tonumber(player:GetAttribute("NextMilestoneProgress")) or 0,
		NextMilestoneLabel = tostring(player:GetAttribute("NextMilestoneLabel") or ""),
		Ranks = ranksOut,
	}
end

--------------------------------------------------------------------------------
-- Player Setup (Strictly Gated Behind DataLoaded == true!)
--------------------------------------------------------------------------------
local function initializePlayerProgression(player: Player, loadedProfile: any?)
	if not player.Parent or player:GetAttribute("DataLoaded") ~= true then
		return
	end

	local prof = if type(loadedProfile) == "table" then loadedProfile else fetchLivePlayerProfile(player)

	local rawLevel = if type(prof) == "table" and tonumber(prof.Level)
		then tonumber(prof.Level)
		else tonumber(player:GetAttribute("Level"))
	local rawXP = if type(prof) == "table" and tonumber(prof.XP)
		then tonumber(prof.XP)
		else tonumber(player:GetAttribute("XP"))
	local rawTotalXP = if type(prof) == "table" and tonumber(prof.TotalXP)
		then tonumber(prof.TotalXP)
		else tonumber(player:GetAttribute("TotalXP"))

	local savedLevel = math.clamp(math.floor(rawLevel or 1), 1, MAX_LEVEL)
	local savedXP = math.max(0, math.floor(rawXP or 0))
	local savedTotalXP = math.max(savedXP, math.floor(rawTotalXP or 0))

	local existingState = playerProgression[player.UserId]
	if existingState then
		if savedLevel > existingState.Level or (savedLevel == existingState.Level and savedXP > existingState.XP) then
			existingState.Level = savedLevel
			existingState.XP = savedXP
			existingState.TotalXP = math.max(existingState.TotalXP, savedTotalXP)
			local tier = getRankInfoForLevel(existingState.Level)
			existingState.RankTitle = tier.Title
			existingState.XPRequired = getXPRequiredForLevel(existingState.Level)
		end
		syncClaimedSetsIntoState(player, prof, existingState)
		syncProgressionAttributes(player, existingState)
		return
	end

	local initialTier = getRankInfoForLevel(savedLevel)
	local initVest = tostring(
		player:GetAttribute("EquippedArmorVest")
			or (if type(prof) == "table" and type(prof.EquippedArmorVest) == "string" then prof.EquippedArmorVest else "StarterTacShirt")
	)

	local state: PlayerProgressionState = {
		Level = savedLevel,
		XP = savedXP,
		TotalXP = savedTotalXP,
		XPRequired = getXPRequiredForLevel(savedLevel),
		RankTitle = initialTier.Title,
		AppliedWeaponLevelBonus = 0,
		LastDestructionXPAt = 0,
		LastAlienKillXPAt = 0,
		LastTakedownXPAt = 0,
		TrackedDestructions = tonumber(player:GetAttribute("TotalDestructions")) or 0,
		TrackedTakedowns = tonumber(player:GetAttribute("CopTakedowns")) or 0,
		TrackedMissions = tonumber(player:GetAttribute("MissionsCompleted")) or 0,
		TrackedChampionships = tonumber(player:GetAttribute("ChampionshipsCompleted")) or 0,
		PeakUnbankedComboCash = 0,
		PeakComboChain = 0,
		PeakVestTier = resolveVestTier(initVest),
		ClaimedMilestones = {},
		ClaimedAchievements = {},
		KnownUnlockedMilestones = {},
		KnownUnlockedAchievements = {},
		UnlockTrackingSeeded = false,
	}
	syncClaimedSetsIntoState(player, prof, state)
	playerProgression[player.UserId] = state

	-- Seed initial unlocked baseline without firing celebratory toasts for pre-existing progress on join
	evaluateAndSyncMilestonesForPlayer(player, prof, false)
	syncProgressionAttributes(player, state)

	local conns: { RBXScriptConnection } = {}

	-- 0. Watch Cash & Vehicle ownership attributes to keep NextUnlockVehicle* and NextMilestoneLabel live
	for _, attrName in ipairs({ "Cash", "EquippedVehicle", "SelectedVehicle", "OwnedVehicles", "UnlockedVehicles" }) do
		table.insert(conns, player:GetAttributeChangedSignal(attrName):Connect(function()
			syncNextVehicleUnlockProgress(player)
			if attrName ~= "Cash" then
				evaluateAndSyncMilestonesForPlayer(player, nil, true)
			end
		end))
	end
	for _, vid in ipairs(ALL_KNOWN_VEHICLE_IDS) do
		table.insert(conns, player:GetAttributeChangedSignal("Unlocked_" .. vid):Connect(function()
			syncNextVehicleUnlockProgress(player)
			evaluateAndSyncMilestonesForPlayer(player, nil, true)
		end))
		table.insert(conns, player:GetAttributeChangedSignal("Owned_" .. vid):Connect(function()
			syncNextVehicleUnlockProgress(player)
			evaluateAndSyncMilestonesForPlayer(player, nil, true)
		end))
	end

	-- Watch Weapons, Armor Vests, Upgrades, Waves & Side-Story attributes for instant Trophy unlocks
	local awardWatchedAttrs = {
		"OwnedWeaponsCSV",
		"EquippedWeapon",
		"EquippedArmorVest",
		"OwnedArmorVestsCSV",
		"OwnedArmorVestsJson",
		"TotalAliensDefeated",
		"TotalBossesDefeated",
		"TotalCitizensSaved",
		"TotalWavesCleared",
		"TotalSideChaptersCleared",
		"SideStoryProgressJson",
		"AlienWaveNumber",
		"CurrentWave",
		"MissionNumber",
	}
	for _, tid in ipairs(ALL_UPGRADE_TRACKS) do
		table.insert(awardWatchedAttrs, "Upgrade_" .. tid)
	end
	for _, attrName in ipairs(awardWatchedAttrs) do
		table.insert(conns, player:GetAttributeChangedSignal(attrName):Connect(function()
			evaluateAndSyncMilestonesForPlayer(player, nil, true)
		end))
	end

	-- 1. Watch MissionsCompleted & ChampionshipsCompleted for Wave/District XP + Wave/Citizen stats
	table.insert(conns, player:GetAttributeChangedSignal("MissionsCompleted"):Connect(function()
		local currentMissions = tonumber(player:GetAttribute("MissionsCompleted")) or 0
		if currentMissions > state.TrackedMissions then
			local delta = currentMissions - state.TrackedMissions
			state.TrackedMissions = currentMissions
			local prevWaves = tonumber(player:GetAttribute("TotalWavesCleared")) or 0
			if currentMissions > prevWaves then
				player:SetAttribute("TotalWavesCleared", currentMissions)
			end
			local prevCitizens = tonumber(player:GetAttribute("TotalCitizensSaved")) or 0
			if prevCitizens < currentMissions * 2 then
				player:SetAttribute("TotalCitizensSaved", prevCitizens + delta * 2)
			end
			awardXP(player, delta * 240, "DistrictStageCompleted")
			evaluateAndSyncMilestonesForPlayer(player, nil, true)
		end
	end))

	table.insert(conns, player:GetAttributeChangedSignal("ChampionshipsCompleted"):Connect(function()
		local currentChamps = tonumber(player:GetAttribute("ChampionshipsCompleted")) or 0
		if currentChamps > state.TrackedChampionships then
			local delta = currentChamps - state.TrackedChampionships
			state.TrackedChampionships = currentChamps
			awardXP(player, delta * 1200, "ChampionshipVictory")
		end
	end))

	-- 2. Watch ComboCount & UnbankedComboCash to award Combo Banked XP when a combo finishes cleanly
	table.insert(conns, player:GetAttributeChangedSignal("ComboCount"):Connect(function()
		local chain = tonumber(player:GetAttribute("ComboCount")) or 0
		if chain > state.PeakComboChain then
			state.PeakComboChain = chain
		elseif chain == 0 and state.PeakComboChain >= 3 then
			local completedChain = state.PeakComboChain
			local bankedCash = state.PeakUnbankedComboCash
			state.PeakComboChain = 0
			state.PeakUnbankedComboCash = 0

			if player:GetAttribute("CurrentStreakName") ~= "BUSTED!" then
				local comboXP = math.clamp(math.floor(completedChain * 8 + bankedCash * 0.06), 20, 360)
				awardXP(player, comboXP, "ComboBanked_x" .. tostring(completedChain))
			end
		end
	end))

	table.insert(conns, player:GetAttributeChangedSignal("UnbankedComboCash"):Connect(function()
		local unbanked = tonumber(player:GetAttribute("UnbankedComboCash")) or 0
		if unbanked > state.PeakUnbankedComboCash then
			state.PeakUnbankedComboCash = unbanked
		end
	end))

	-- 3. Backup watcher on TotalDestructions
	table.insert(conns, player:GetAttributeChangedSignal("TotalDestructions"):Connect(function()
		local total = tonumber(player:GetAttribute("TotalDestructions")) or 0
		if total > state.TrackedDestructions then
			state.TrackedDestructions = total
			if os.clock() - state.LastDestructionXPAt > 0.15 then
				state.LastDestructionXPAt = os.clock()
				awardXP(player, 14, "PropDestroyed")
			end
		end
	end))

	-- 4. Backup watcher on CopTakedowns
	table.insert(conns, player:GetAttributeChangedSignal("CopTakedowns"):Connect(function()
		local takedowns = tonumber(player:GetAttribute("CopTakedowns")) or 0
		if takedowns > state.TrackedTakedowns then
			state.TrackedTakedowns = takedowns
			if os.clock() - state.LastTakedownXPAt > 0.15 then
				state.LastTakedownXPAt = os.clock()
				awardXP(player, 85, "CopTakedown")
			end
		end
	end))

	playerConnections[player.UserId] = conns

	-- Flush any XP queued during the brief async profile-load window
	local queued = pendingXPBeforeLoad[player.UserId]
	pendingXPBeforeLoad[player.UserId] = nil
	if queued then
		for _, entry in ipairs(queued) do
			awardXP(player, entry.Amount, entry.Reason)
		end
	end
end

local function onPlayerAdded(player: Player)
	if player:GetAttribute("DefenderLevel") == nil then
		player:SetAttribute("DefenderLevel", math.clamp(math.floor(tonumber(player:GetAttribute("Level")) or 1), 1, MAX_LEVEL))
	end
	if player:GetAttribute("WeaponUpgradeBonus") == nil then
		local initLvl = math.clamp(math.floor(tonumber(player:GetAttribute("DefenderLevel")) or 1), 1, MAX_LEVEL)
		player:SetAttribute("WeaponUpgradeBonus", computeLevelWeaponUpgradeBonus(initLvl))
	end

	if player:GetAttribute("DataLoaded") == true then
		initializePlayerProgression(player, nil)
		return
	end

	local conn: RBXScriptConnection? = nil
	conn = player:GetAttributeChangedSignal("DataLoaded"):Connect(function()
		if player:GetAttribute("DataLoaded") == true then
			if conn then
				conn:Disconnect()
				conn = nil
			end
			initializePlayerProgression(player, nil)
		end
	end)
end

local function onPlayerDataLoadedEvent(player: Player, profileSnapshot: any?)
	if typeof(player) == "Instance" and player:IsA("Player") then
		initializePlayerProgression(player, profileSnapshot)
	end
end

PlayerDataLoadedEvent.Event:Connect(onPlayerDataLoadedEvent)
FolderPlayerDataLoadedEvent.Event:Connect(onPlayerDataLoadedEvent)

local function cleanupPlayerProgression(player: Player)
	local conns = playerConnections[player.UserId]
	if conns then
		for _, conn in ipairs(conns) do
			conn:Disconnect()
		end
		playerConnections[player.UserId] = nil
	end
	playerProgression[player.UserId] = nil
	pendingXPBeforeLoad[player.UserId] = nil
	claimingBusy[player.UserId] = nil
end

for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, player)
end
Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(cleanupPlayerProgression)

-- Periodic 3-second milestone & achievement reconciliation sweep across all connected players
task.spawn(function()
	while true do
		task.wait(3.0)
		for _, player in ipairs(Players:GetPlayers()) do
			if player.Parent and player:GetAttribute("DataLoaded") == true and playerProgression[player.UserId] then
				evaluateAndSyncMilestonesForPlayer(player, nil, true)
			end
		end
	end
end)

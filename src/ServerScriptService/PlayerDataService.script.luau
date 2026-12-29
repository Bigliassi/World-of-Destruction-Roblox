--!strict
--[[
	PlayerDataService.script.luau
	World of Destruction (Ironhaven Edition v1.0 -- Schema v4)

	Persists and hydrates complete v4 player state via Roblox DataStoreService
	(with automatic in-memory Studio fallback, periodic autosave, and BindToClose):
	  - Economy & Ranks: Cash (starter $100; hyper-inflated pre-v4 test wallets > $50,000 cleanly reset),
	    Level (1..50), XP, TotalXP, ChaosScore, HighScore, MaxCombo
	  - 14-Vehicle Garage Roster: EquippedVehicle ("Compact"), UnlockedVehicles ({ Compact = true } ONLY on fresh start!)
	  - 8 Deep Upgrade Tracks x 10 Levels (1..10, default 1):
	      Engine, Turbo, Armor, Plow, Nitro, Tires, BountyMagnet (+ CashMagnet/Magnet aliases), Rollcage
	      (synced to BOTH `Upgrade_<Track>` and `<Track>Level`, plus live `SmashPowerTier` 1..6)
	  - 6 Demolition Gadgets:
	      UnlockedGadgets / UnlockedGadgetsJson, EquippedActiveGadget ([Q]), EquippedPassiveGadget
	  - Vibrant Starter & Expanded Car Customization:
	      * VehiclePaintIndex (1..16, default 1 = Apex Crimson Red RGB(214,38,46)), UnlockedPaints ({ [1]=true, [2]=true })
	      * VehicleFinish ("Metallic"), UnlockedFinishes ({ Metallic = true }) across 4 finishes
	      * VehicleRimIndex (1..6, default 1), UnlockedRims ({ [1]=true })
	      * VehicleUnderglowIndex (0..5, default 0), UnlockedUnderglows ({ [0]=true })
	  - 8-District Championship & Career Stats: MainMissionIndex (1..8), ChampionshipsCompleted (0),
	    MissionsCompleted (0), TotalDestructions (0), CopTakedowns (0), TutorialComplete (false)
	  - Wardrobe: UnlockedAvatarItems, AvatarLoadout, ShowCreatorOnStartup (false default so new players drop straight into action!)
]]

local AnalyticsService = game:GetService("AnalyticsService")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local TextService = game:GetService("TextService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local AvatarCatalog: any = nil
do
	local avMod = Shared:FindFirstChild("AvatarCatalog")
	if avMod and avMod:IsA("ModuleScript") then
		local ok, loaded = pcall(require, avMod)
		if ok then
			AvatarCatalog = loaded
		end
	end
end

--------------------------------------------------------------------------------
-- Constants & v4 Schema
--------------------------------------------------------------------------------
local DATASTORE_NAME = "WorldOfDestruction_PlayerData_v4"
local SCHEMA_VERSION = 4
local HYPER_INFLATION_RESET_THRESHOLD = 50000
local AUTOSAVE_INTERVAL = 45 -- seconds (periodic background autosave)
local DEBOUNCED_SAVE_DELAY = 6.0 -- seconds (debounced dirty-save after important changes)
local WORLD_POS_TRACK_INTERVAL = 4.0 -- seconds (live Leo's City world position tracker)
local MAX_CAMPAIGN_WAVES = math.max(
	50,
	tonumber((GameConfig :: any).TotalAlienWaves or (GameConfig :: any).MissionTotalCount)
		or (if type((GameConfig :: any).AlienWaves) == "table" and #(GameConfig :: any).AlienWaves > 0 then #(GameConfig :: any).AlienWaves else 50)
)
local STARTING_CASH = GameConfig.Economy.StartingCash or 100
local MAX_UPGRADE_LEVEL = math.max(30, tonumber(GameConfig.Upgrades and GameConfig.Upgrades.MaxLevel) or 30)
local MAX_PLAYER_LEVEL = math.max(100, tonumber(GameConfig.Progression and GameConfig.Progression.MaxLevel) or 100)
local PAINT_COUNT = math.max(16, #GameConfig.PaintPalette)
local RIM_COUNT = math.max(6, #GameConfig.RimPalette)
local MAX_UNDERGLOW_INDEX = 5

export type SavedWorldPosData = {
	X: number,
	Y: number,
	Z: number,
	Yaw: number,
}

export type VehicleCustomizationEntry = {
	Paint: number,
	Finish: string,
	Rims: number,
	Underglow: number,
}

export type UpgradeTracks = {
	Engine: number,
	Turbo: number,
	Armor: number,
	Plow: number,
	Nitro: number,
	Tires: number,
	BountyMagnet: number,
	Rollcage: number,
	ExoShield: number,
	WeaponOverclock: number,
	RoofTurretCore: number,
	CoreExtractor: number,
	VestPlating: number,
	DashThrusters: number,
	WeakpointOptics: number,
	ReloadServos: number,
	CashMagnet: number,
	Magnet: number,
}

export type SideStoryProgressData = {
	ActiveArcId: string,
	ArcChapters: { [string]: number },
	CompletedArcs: { [string]: boolean },
	TotalChaptersCleared: number,
}

export type PlayerProfile = {
	SchemaVersion: number,
	Cash: number,
	HighScore: number,
	ChaosScore: number,
	MaxCombo: number,
	TotalDestructions: number,
	TotalSmashed: number,
	CopTakedowns: number,
	MissionsCompleted: number,
	MainMissionIndex: number,
	ChampionshipsCompleted: number,
	TotalAliensDefeated: number,
	TotalBossesDefeated: number,
	TotalCitizensSaved: number,
	TotalWavesCleared: number,
	AlienWavesCleared: number,
	AlienWaveNumber: number,
	MissionNumber: number,
	MissionStep: number,
	StoryChapterNumber: number,
	StoryLiberatedCount: number,
	TotalSideChaptersCleared: number,
	Level: number,
	XP: number,
	TotalXP: number,
	Rebirths: number,
	BestVestTier: number,
	EquippedVehicle: string,
	UnlockedVehicles: { [string]: boolean },
	OwnedVehicles: { [string]: boolean },
	SmashPowerTier: number,
	Upgrades: UpgradeTracks,
	UnlockedGadgets: { [string]: boolean },
	OwnedGadgets: { [string]: boolean },
	EquippedActiveGadget: string,
	EquippedPassiveGadget: string,
	EquippedGadget: string,
	VehiclePaintIndex: number,
	SelectedPaint: number,
	UnlockedPaints: { [number]: boolean },
	VehicleFinish: string,
	UnlockedFinishes: { [string]: boolean },
	VehicleRimIndex: number,
	UnlockedRims: { [number]: boolean },
	VehicleUnderglowIndex: number,
	UnlockedUnderglows: { [number]: boolean },
	VehicleCustomizations: { [string]: VehicleCustomizationEntry },
	UnlockedAvatarItems: { [string]: boolean },
	AvatarLoadout: { [string]: string },
	AvatarOutfit: string,
	HasCustomizedCharacter: boolean,
	OwnedPasses: { [string]: boolean },
	ShowCreatorOnStartup: boolean,
	TutorialComplete: boolean,
	HasSeenOpeningStory: boolean,
	IntroCinemaSeenVersion: number,
	EquippedWeapon: string,
	OwnedWeapons: { [string]: boolean },
	EquippedArmorVest: string,
	OwnedArmorVests: { [string]: boolean },
	ClaimedLevelMilestones: { [string]: boolean },
	ClaimedLevelCrates: { [string]: boolean },
	ClaimedMilestones: { [string]: boolean },
	ClaimedAchievements: { [string]: boolean },
	UnlockedAwards: { [string]: boolean },
	SideStoryProgress: SideStoryProgressData,
	SideStoryArcsJson: string,
	SavedWorldPos: SavedWorldPosData?,
	LastDistrictId: string,
	LastSafeShelterId: string,
	AlienCores: number,
	DefenderShieldLevel: number,
	ShieldCoreLevel: number,
	FeedbackRewardClaimed: boolean,
	CoachV15Completed: boolean,
	DailyRewardDay: number,
	FreeGiftClaimed: boolean,
	OwnedSupplyBoxes: number,
	LastSaved: number,
}

local CANONICAL_VEHICLE_IDS: { string } = {}
for _, vid in ipairs(GameConfig.VehicleOrder) do
	table.insert(CANONICAL_VEHICLE_IDS, tostring(vid))
end
for _, exoticVid in ipairs({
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
	if not table.find(CANONICAL_VEHICLE_IDS, exoticVid) then
		table.insert(CANONICAL_VEHICLE_IDS, exoticVid)
	end
end
if type((GameConfig :: any).RobuxVehicleOrder) == "table" then
	for _, rvid in ipairs((GameConfig :: any).RobuxVehicleOrder) do
		local s = tostring(rvid)
		if not table.find(CANONICAL_VEHICLE_IDS, s) then
			table.insert(CANONICAL_VEHICLE_IDS, s)
		end
	end
end
if type((GameConfig :: any).RobuxVehicles) == "table" then
	for rvid, entry in pairs((GameConfig :: any).RobuxVehicles) do
		if type(rvid) == "string" and type(entry) == "table" and not table.find(CANONICAL_VEHICLE_IDS, rvid) then
			table.insert(CANONICAL_VEHICLE_IDS, rvid)
		end
	end
end

local function resolveAnyVehicleId(raw: any): string?
	if type(raw) ~= "string" or raw == "" then
		return nil
	end
	local direct = GameConfig.ResolveVehicleId(raw)
	if direct then
		return direct
	end
	if type(GameConfig.Vehicles) == "table" and GameConfig.Vehicles[raw] ~= nil then
		return raw
	end
	local robuxVehs = (GameConfig :: any).RobuxVehicles
	if type(robuxVehs) == "table" and robuxVehs[raw] ~= nil then
		return raw
	end
	local lower = string.lower(raw)
	for _, vid in ipairs(CANONICAL_VEHICLE_IDS) do
		if string.lower(vid) == lower then
			return vid
		end
	end
	return nil
end

local function normalizeAnyVehicleId(raw: any): string
	return resolveAnyVehicleId(raw) or GameConfig.NormalizeVehicleId(raw)
end

local CANONICAL_UPGRADE_TRACKS: { string } = {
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
		if not table.find(CANONICAL_UPGRADE_TRACKS, s) then
			table.insert(CANONICAL_UPGRADE_TRACKS, s)
		end
	end
end

local CANONICAL_GADGET_IDS: { string } = {}
for _, gid in ipairs(GameConfig.GadgetOrder) do
	table.insert(CANONICAL_GADGET_IDS, tostring(gid))
end

local CANONICAL_WEAPON_IDS: { string } = {}
if type(GameConfig.WeaponOrder) == "table" and #GameConfig.WeaponOrder > 0 then
	for _, wid in ipairs(GameConfig.WeaponOrder) do
		table.insert(CANONICAL_WEAPON_IDS, tostring(wid))
	end
else
	CANONICAL_WEAPON_IDS = {
		"StarterBlaster",
		"DualShockPistols",
		"PulseRifle",
		"ScatterShotgun",
		"EMPStunCarbine",
		"BurstMarksmanAR",
		"CryoBeam",
		"AcidBioRifle",
		"CryoFreezeCannon",
		"HeavyPlasmaCannon",
		"PlasmaDiscThrower",
		"NapalmFlamer",
		"TeslaCaster",
		"ClusterMortarLauncher",
		"LaserMinigun",
		"RocketPodLauncher",
		"QuantumRailgun",
		"ThermalBeamLance",
		"SniperGaussRifle",
		"NovaLauncher",
		"VoidSingularityRifle",
		"SolarAnnihilator",
		"OmegaDisruptor",
		"OrbitalStrikeDesignator",
	}
end
for _, extraWepId in ipairs({
	"StarterBlaster",
	"DualShockPistols",
	"PulseRifle",
	"ScatterShotgun",
	"EMPStunCarbine",
	"BurstMarksmanAR",
	"CryoBeam",
	"AcidBioRifle",
	"CryoFreezeCannon",
	"HeavyPlasmaCannon",
	"PlasmaDiscThrower",
	"NapalmFlamer",
	"TeslaCaster",
	"ClusterMortarLauncher",
	"LaserMinigun",
	"RocketPodLauncher",
	"QuantumRailgun",
	"ThermalBeamLance",
	"SniperGaussRifle",
	"NovaLauncher",
	"VoidSingularityRifle",
	"SolarAnnihilator",
	"OmegaDisruptor",
	"OrbitalStrikeDesignator",
}) do
	if not table.find(CANONICAL_WEAPON_IDS, extraWepId) then
		table.insert(CANONICAL_WEAPON_IDS, extraWepId)
	end
end
if type(GameConfig.Weapons) == "table" then
	for wid, entry in pairs(GameConfig.Weapons) do
		if type(wid) == "string" and type(entry) == "table" and not table.find(CANONICAL_WEAPON_IDS, wid) then
			table.insert(CANONICAL_WEAPON_IDS, wid)
		end
	end
end

local function resolveWeaponId(raw: any): string?
	if type(raw) ~= "string" or raw == "" then
		return nil
	end
	if type(GameConfig.Weapons) == "table" and GameConfig.Weapons[raw] ~= nil then
		return raw
	end
	local lower = string.lower(raw)
	for _, wid in ipairs(CANONICAL_WEAPON_IDS) do
		if string.lower(wid) == lower then
			return wid
		end
	end
	return nil
end

local function getConfiguredWeaponLevel(weaponId: string): number
	if type(GameConfig.GetWeaponConfig) == "function" then
		local ok, cfg = pcall(GameConfig.GetWeaponConfig, weaponId)
		if ok and type(cfg) == "table" and tonumber(cfg.Level) then
			return math.clamp(math.floor(tonumber(cfg.Level) :: number), 1, MAX_PLAYER_LEVEL)
		end
	end
	if type(GameConfig.Weapons) == "table" and type(GameConfig.Weapons[weaponId]) == "table" then
		local lvl = tonumber(GameConfig.Weapons[weaponId].Level)
		if lvl then
			return math.clamp(math.floor(lvl), 1, MAX_PLAYER_LEVEL)
		end
	end
	return 1
end

local CANONICAL_ARMOR_VEST_IDS: { string } = {
	"StarterTacShirt",
	"LightKevlarVest",
	"RiotPlateCarrier",
	"HazmatBioVest",
	"ShockTrooperRig",
	"ExoShieldHarness",
	"CryoReactiveArmor",
	"TitanDefenderSuit",
	"QuantumAegisRig",
	"ApexCommanderExo",
}
if type((GameConfig :: any).ArmorVestOrder) == "table" then
	for _, avid in ipairs((GameConfig :: any).ArmorVestOrder) do
		local s = tostring(avid)
		if s ~= "" and not table.find(CANONICAL_ARMOR_VEST_IDS, s) then
			table.insert(CANONICAL_ARMOR_VEST_IDS, s)
		end
	end
end
if type((GameConfig :: any).ArmorVests) == "table" then
	for avid, entry in pairs((GameConfig :: any).ArmorVests) do
		if type(avid) == "string" and type(entry) == "table" and not table.find(CANONICAL_ARMOR_VEST_IDS, avid) then
			table.insert(CANONICAL_ARMOR_VEST_IDS, avid)
		end
	end
end

local FALLBACK_VEST_TIER_BY_ID: { [string]: number } = {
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

local function getArmorVestTier(vestId: any): number
	if type(vestId) ~= "string" or vestId == "" then
		return 1
	end
	local vestsMap = (GameConfig :: any).ArmorVests
	if type(vestsMap) == "table" and type(vestsMap[vestId]) == "table" then
		local t = tonumber(vestsMap[vestId].Tier or vestsMap[vestId].Order)
		if t and t >= 1 then
			return math.clamp(math.floor(t), 1, 10)
		end
	end
	for idx, id in ipairs(CANONICAL_ARMOR_VEST_IDS) do
		if id == vestId then
			return math.clamp(idx, 1, 10)
		end
	end
	return FALLBACK_VEST_TIER_BY_ID[vestId] or 1
end

local function computeBestOwnedVestTier(ownedVests: { [string]: boolean }, equippedVest: string?, prevBest: number?): number
	local best = math.clamp(math.floor(tonumber(prevBest) or 1), 1, 10)
	if type(equippedVest) == "string" and equippedVest ~= "" then
		best = math.max(best, getArmorVestTier(equippedVest))
	end
	for avid, isOwned in pairs(ownedVests) do
		if isOwned == true then
			best = math.max(best, getArmorVestTier(avid))
		end
	end
	return math.clamp(best, 1, 10)
end

local CANONICAL_PASS_KEYS: { string } = {
	"VIPOmegaDisruptor",
	"OmegaDisruptorPass",
	"VoidSingularityPass",
	"SolarAnnihilatorPass",
	"ApexCommanderExo",
	"ExoticCyberHover",
	"ExoticPhantomBuggy",
	"ExoticGoldenDozer",
	"ExoticAlienMechAPC",
	"NebulaHypercar",
	"OverlordCrawler",
	"GoldenBulldozerPass",
	"GoldenBulldozerUnlocked",
	"DoubleCash",
	"DoubleCoresPass",
	"VIP2xCash",
	"TurretOverdrive",
	"VIPBundle",
	"UnlimitedNitro",
	"HeatShieldScanner",
	"MegaMagnetPass",
}

local function resolveArmorVestId(raw: any): string?
	if type(raw) ~= "string" or raw == "" then
		return nil
	end
	local vestsMap = (GameConfig :: any).ArmorVests
	if type(vestsMap) == "table" and vestsMap[raw] ~= nil then
		return raw
	end
	local lower = string.lower(raw)
	for _, avid in ipairs(CANONICAL_ARMOR_VEST_IDS) do
		if string.lower(avid) == lower then
			return avid
		end
	end
	if type(vestsMap) == "table" then
		for k in pairs(vestsMap) do
			if type(k) == "string" and string.lower(k) == lower then
				return k
			end
		end
	end
	if string.match(raw, "^[%w_]+$") ~= nil then
		return raw
	end
	return nil
end

local function parseOwnedArmorVests(raw: any): { [string]: boolean }
	local out: { [string]: boolean } = {
		StarterTacShirt = true,
	}
	local sourceTable: any = raw
	if type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok and type(decoded) == "table" then
			sourceTable = decoded
		else
			for token in string.gmatch(raw, "([^,%s\"'%[%]]+)") do
				local avid = resolveArmorVestId(token)
				if avid then
					out[avid] = true
				end
			end
		end
	end
	if type(sourceTable) == "table" then
		for k, v in pairs(sourceTable) do
			if type(k) == "number" and type(v) == "string" then
				local avid = resolveArmorVestId(v)
				if avid then
					out[avid] = true
				end
			elseif type(k) == "string" and v == true then
				local avid = resolveArmorVestId(k)
				if avid then
					out[avid] = true
				end
			end
		end
	end
	out.StarterTacShirt = true
	return out
end

local function encodeOwnedArmorVestsCSV(ownedMap: { [string]: boolean }): string
	local list: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, avid in ipairs(CANONICAL_ARMOR_VEST_IDS) do
		if (avid == "StarterTacShirt" or ownedMap[avid] == true) and not seen[avid] then
			seen[avid] = true
			table.insert(list, avid)
		end
	end
	for avid, isOwned in pairs(ownedMap) do
		if isOwned == true and not seen[avid] then
			local resolved = resolveArmorVestId(avid)
			if resolved and not seen[resolved] then
				seen[resolved] = true
				table.insert(list, resolved)
			end
		end
	end
	if #list == 0 then
		return "StarterTacShirt"
	end
	return table.concat(list, ",")
end

local CANONICAL_SIDE_STORY_ARC_IDS: { string } = {
	"VanceXenoLab",
	"MetroSurvivors",
	"RogueMechSignal",
	"OrbitalIonProject",
}
if type((GameConfig :: any).SideStoryArcOrder) == "table" then
	for _, arcId in ipairs((GameConfig :: any).SideStoryArcOrder) do
		local s = tostring(arcId)
		if s ~= "" and not table.find(CANONICAL_SIDE_STORY_ARC_IDS, s) then
			table.insert(CANONICAL_SIDE_STORY_ARC_IDS, s)
		end
	end
end

local function parseStringBoolMap(raw: any): { [string]: boolean }
	local out: { [string]: boolean } = {}
	local sourceTable: any = raw
	if type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok and type(decoded) == "table" then
			sourceTable = decoded
		else
			for token in string.gmatch(raw, "([^,%s\"'%[%]]+)") do
				if token ~= "" then
					out[token] = true
				end
			end
		end
	end
	if type(sourceTable) == "table" then
		for k, v in pairs(sourceTable) do
			if type(k) == "string" and v == true and k ~= "" then
				out[k] = true
			elseif type(k) == "number" and type(v) == "string" and v ~= "" then
				out[v] = true
			end
		end
	end
	return out
end

local function createDefaultSideStoryProgress(): SideStoryProgressData
	local arcChapters: { [string]: number } = {}
	for _, arcId in ipairs(CANONICAL_SIDE_STORY_ARC_IDS) do
		arcChapters[arcId] = 1
	end
	return {
		ActiveArcId = CANONICAL_SIDE_STORY_ARC_IDS[1] or "VanceXenoLab",
		ArcChapters = arcChapters,
		CompletedArcs = {},
		TotalChaptersCleared = 0,
	}
end

local function parseSideStoryProgress(raw: any): SideStoryProgressData
	local out = createDefaultSideStoryProgress()
	local sourceTable: any = raw
	if type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok and type(decoded) == "table" then
			sourceTable = decoded
		end
	end
	if type(sourceTable) ~= "table" then
		return out
	end

	if type(sourceTable.ActiveArcId) == "string" and sourceTable.ActiveArcId ~= "" then
		for _, arcId in ipairs(CANONICAL_SIDE_STORY_ARC_IDS) do
			if string.lower(arcId) == string.lower(sourceTable.ActiveArcId) then
				out.ActiveArcId = arcId
				break
			end
		end
	end

	if type(sourceTable.CompletedArcs) == "table" or type(sourceTable.CompletedArcs) == "string" then
		for k, v in pairs(parseStringBoolMap(sourceTable.CompletedArcs)) do
			if v == true then
				out.CompletedArcs[k] = true
			end
		end
	end

	if type(sourceTable.ArcChapters) == "table" then
		for k, v in pairs(sourceTable.ArcChapters) do
			if type(k) == "string" and tonumber(v) ~= nil then
				out.ArcChapters[k] = math.clamp(math.floor(tonumber(v) :: number), 1, 5)
			end
		end
	end

	local computedCleared = 0
	for _, arcId in ipairs(CANONICAL_SIDE_STORY_ARC_IDS) do
		local ch = math.clamp(math.floor(tonumber(out.ArcChapters[arcId]) or 1), 1, 5)
		if out.CompletedArcs[arcId] == true then
			ch = 5
		elseif ch >= 5 then
			out.CompletedArcs[arcId] = true
		end
		out.ArcChapters[arcId] = ch
		computedCleared += math.clamp(ch - 1, 0, 4)
	end

	local savedCleared = math.max(0, math.floor(tonumber(sourceTable.TotalChaptersCleared) or 0))
	out.TotalChaptersCleared = math.max(savedCleared, computedCleared)
	return out
end

local DEFENDER_BASE_SHIELD = 100
local DEFENDER_SHIELD_PER_CORE_LEVEL = 35
local SAFE_SHELTER_SHIELD_REGEN_PER_SEC = 35
local SAFE_SHELTER_SHIELD_REGEN_STEP_SEC = 0.20

local function computeDefenderMaxShield(defenderShieldLevel: number?, shieldCoreLevel: number?): number
	local fromDefLvl = math.max(0, math.floor(tonumber(defenderShieldLevel) or 1) - 1)
	local fromCoreLvl = math.max(0, math.floor(tonumber(shieldCoreLevel) or 0))
	local bonusSteps = math.clamp(math.max(fromDefLvl, fromCoreLvl), 0, 19)
	return DEFENDER_BASE_SHIELD + bonusSteps * DEFENDER_SHIELD_PER_CORE_LEVEL
end

local function resolvePlayerShieldLevels(player: Player?, profile: PlayerProfile?): (number, number, number)
	local rawCoreAttr = if player then (tonumber(player:GetAttribute("ShieldCoreLevel")) or tonumber(player:GetAttribute("Upgrade_ShieldCore"))) else nil
	local rawDefAttr = if player then tonumber(player:GetAttribute("DefenderShieldLevel")) else nil

	local profCore = if profile then math.max(0, math.floor(tonumber(profile.ShieldCoreLevel) or 0)) else 0
	local profDef = if profile then math.max(1, math.floor(tonumber(profile.DefenderShieldLevel) or 1)) else 1

	local coreSteps = profCore
	if rawCoreAttr ~= nil then
		coreSteps = math.max(0, math.floor(rawCoreAttr))
	end
	local defSteps = profDef - 1
	if rawDefAttr ~= nil then
		defSteps = math.max(0, math.floor(rawDefAttr) - 1)
	end

	local bonusSteps = math.clamp(math.max(coreSteps, defSteps), 0, 19)
	local resolvedDefLevel = bonusSteps + 1
	local maxShield = DEFENDER_BASE_SHIELD + bonusSteps * DEFENDER_SHIELD_PER_CORE_LEVEL
	return resolvedDefLevel, bonusSteps, maxShield
end

local function parseOwnedWeapons(raw: any): { [string]: boolean }
	local out: { [string]: boolean } = {
		StarterBlaster = true,
	}
	local sourceTable: any = raw
	if type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok and type(decoded) == "table" then
			sourceTable = decoded
		else
			for token in string.gmatch(raw, "([^,%s\"'%[%]]+)") do
				local wid = resolveWeaponId(token)
				if wid then
					out[wid] = true
				end
			end
		end
	end
	if type(sourceTable) == "table" then
		for k, v in pairs(sourceTable) do
			if type(k) == "number" and type(v) == "string" then
				local wid = resolveWeaponId(v)
				if wid then
					out[wid] = true
				end
			elseif type(k) == "string" and v == true then
				local wid = resolveWeaponId(k)
				if wid then
					out[wid] = true
				end
			end
		end
	end
	out.StarterBlaster = true
	return out
end

local function encodeOwnedWeaponsCSV(ownedMap: { [string]: boolean }): string
	local list: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, wid in ipairs(CANONICAL_WEAPON_IDS) do
		if (wid == "StarterBlaster" or ownedMap[wid] == true) and not seen[wid] then
			seen[wid] = true
			table.insert(list, wid)
		end
	end
	for wid, isOwned in pairs(ownedMap) do
		if isOwned == true and not seen[wid] then
			local resolved = resolveWeaponId(wid)
			if resolved and not seen[resolved] then
				seen[resolved] = true
				table.insert(list, resolved)
			end
		end
	end
	if #list == 0 then
		return "StarterBlaster"
	end
	return table.concat(list, ",")
end

local ORDERED_FINISH_IDS: { string } = {
	"Metallic",
	"Gloss",
	"MatteArmor",
	"NeonTrim",
}

local LEGACY_VEHICLE_ATTR_ALIASES: { [string]: string } = {
	hatchback = "Compact",
	sedan = "Sedan",
	muscle = "Muscle",
	rally = "Rally",
	suv = "SUV",
	pickup = "Pickup",
	sports = "Sports",
	motorcycle = "Sports",
	van = "Van",
	boxTruck = "Van",
	monsterTruck = "MonsterTruck",
	semiTruck = "SemiTruck",
	dumpTruck = "DumpTruck",
	bulldozer = "Bulldozer",
	Tank = "Bulldozer",
	ArmoredTank = "Bulldozer",
	goldenBulldozer = "Bulldozer",
	wreckerCrane = "WreckerCrane",
	apexLeviathan = "ApexLeviathan",
}

local VALID_FINISH_IDS: { [string]: string } = {
	metallic = "Metallic",
	metallicclearcoat = "Metallic",
	gloss = "Gloss",
	showroomgloss = "Gloss",
	mattearmor = "MatteArmor",
	matte = "MatteArmor",
	tacticalmattearmor = "MatteArmor",
	neontrim = "NeonTrim",
	cyberneontrim = "NeonTrim",
}

local function normalizeFinishId(raw: any): string
	if type(raw) == "string" then
		local stripped = string.lower((string.gsub(raw, "[^%w]", "")))
		local hit = VALID_FINISH_IDS[string.lower(raw)] or VALID_FINISH_IDS[stripped]
		if hit then
			return hit
		end
	elseif type(raw) == "number" then
		local opt = GameConfig.Finishes[math.clamp(math.floor(raw), 1, #GameConfig.Finishes)]
		if opt then
			return opt.Id
		end
	end
	return "Metallic"
end

local function resolveGadgetId(raw: any): string?
	local cfg = GameConfig.GetGadget(raw)
	if cfg and type(cfg.Id) == "string" then
		return tostring(cfg.Id)
	end
	return nil
end

local function createDefaultAvatarUnlocked(): { [string]: boolean }
	local unlocked: { [string]: boolean } = {}
	if AvatarCatalog and type(AvatarCatalog.Items) == "table" then
		for id, item in pairs(AvatarCatalog.Items) do
			if type(item) == "table" and item.Currency == "Free" then
				unlocked[tostring(id)] = true
			end
		end
	end
	return unlocked
end

local function createDefaultAvatarLoadout(): { [string]: string }
	local out: { [string]: string } = {}
	if AvatarCatalog and type(AvatarCatalog.GetDefaultLoadout) == "function" then
		local ok, def = pcall(AvatarCatalog.GetDefaultLoadout)
		if ok and type(def) == "table" then
			for k, v in pairs(def) do
				if type(k) == "string" and type(v) == "string" then
					out[k] = v
				end
			end
		end
	end
	return out
end

local function createDefaultProfile(): PlayerProfile
	local defaultLoadout = createDefaultAvatarLoadout()
	local defaultSideStories = createDefaultSideStoryProgress()
	local okSideJson, defaultSideJson = pcall(function()
		return HttpService:JSONEncode(defaultSideStories)
	end)
	return {
		SchemaVersion = SCHEMA_VERSION,
		Cash = STARTING_CASH,
		HighScore = 0,
		ChaosScore = 0,
		MaxCombo = 0,
		TotalDestructions = 0,
		TotalSmashed = 0,
		CopTakedowns = 0,
		MissionsCompleted = 0,
		MainMissionIndex = 1,
		ChampionshipsCompleted = 0,
		TotalAliensDefeated = 0,
		TotalBossesDefeated = 0,
		TotalCitizensSaved = 0,
		TotalWavesCleared = 0,
		AlienWavesCleared = 0,
		AlienWaveNumber = 1,
		MissionNumber = 1,
		MissionStep = 1,
		StoryChapterNumber = 1,
		StoryLiberatedCount = 0,
		TotalSideChaptersCleared = 0,
		Level = 1,
		XP = 0,
		TotalXP = 0,
		Rebirths = 0,
		BestVestTier = 1,
		EquippedVehicle = "Compact",
		UnlockedVehicles = {
			Compact = true,
		},
		OwnedVehicles = {
			Compact = true,
		},
		SmashPowerTier = 1,
		Upgrades = {
			Engine = 1,
			Turbo = 1,
			Armor = 1,
			Plow = 1,
			Nitro = 1,
			Tires = 1,
			BountyMagnet = 1,
			Rollcage = 1,
			ExoShield = 1,
			WeaponOverclock = 1,
			RoofTurretCore = 1,
			CoreExtractor = 1,
			VestPlating = 1,
			DashThrusters = 1,
			WeakpointOptics = 1,
			ReloadServos = 1,
			CashMagnet = 1,
			Magnet = 1,
		},
		UnlockedGadgets = {},
		OwnedGadgets = {},
		EquippedActiveGadget = "",
		EquippedPassiveGadget = "",
		EquippedGadget = "",
		VehiclePaintIndex = 1,
		SelectedPaint = 1,
		UnlockedPaints = {
			[1] = true,
			[2] = true,
			[3] = true,
		},
		VehicleFinish = "Metallic",
		UnlockedFinishes = {
			Metallic = true,
		},
		VehicleRimIndex = 1,
		UnlockedRims = {
			[1] = true,
		},
		VehicleUnderglowIndex = 0,
		UnlockedUnderglows = {
			[0] = true,
		},
		VehicleCustomizations = {},
		UnlockedAvatarItems = createDefaultAvatarUnlocked(),
		AvatarLoadout = defaultLoadout,
		AvatarOutfit = tostring(defaultLoadout.Outfit or ""),
		HasCustomizedCharacter = false,
		OwnedPasses = {},
		ShowCreatorOnStartup = false,
		TutorialComplete = false,
		HasSeenOpeningStory = false,
		IntroCinemaSeenVersion = 0,
		EquippedWeapon = "StarterBlaster",
		OwnedWeapons = {
			StarterBlaster = true,
		},
		EquippedArmorVest = "StarterTacShirt",
		OwnedArmorVests = {
			StarterTacShirt = true,
		},
		ClaimedLevelMilestones = {},
		ClaimedLevelCrates = {},
		ClaimedMilestones = {},
		ClaimedAchievements = {},
		UnlockedAwards = {},
		SideStoryProgress = defaultSideStories,
		SideStoryArcsJson = if okSideJson then defaultSideJson else "{}",
		SavedWorldPos = nil,
		LastDistrictId = "",
		LastSafeShelterId = "",
		AlienCores = 0,
		DefenderShieldLevel = 1,
		ShieldCoreLevel = 0,
		FeedbackRewardClaimed = false,
		CoachV15Completed = false,
		DailyRewardDay = 1,
		FreeGiftClaimed = false,
		OwnedSupplyBoxes = 0,
		LastSaved = os.time(),
	}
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

-- Root & Folder Bindables
local PlayerDataLoadedEvent = ensureBindableEvent(ServerStorage, "PlayerDataLoadedEvent")
local PlayerDataUpdatedEvent = ensureBindableEvent(ServerStorage, "PlayerDataUpdatedEvent")
local UpdatePlayerDataEvent = ensureBindableEvent(ServerStorage, "UpdatePlayerDataEvent")
local GetPlayerDataFunction = ensureBindableFunction(ServerStorage, "GetPlayerDataFunction")
local SavePlayerDataEvent = ensureBindableEvent(ServerStorage, "SavePlayerDataEvent")
local AwardAlienCoresBindable = ensureBindableEvent(ServerStorage, "AwardAlienCoresBindable")

local FolderPlayerDataLoadedEvent = ensureBindableEvent(serverEventsFolder, "PlayerDataLoadedEvent")
local FolderUpdatePlayerDataEvent = ensureBindableEvent(serverEventsFolder, "UpdatePlayerDataEvent")
local FolderAwardAlienCoresBindable = ensureBindableEvent(serverEventsFolder, "AwardAlienCoresBindable")

-- Client Remotes
local ProfileSyncRemote = ensureRemoteEvent(remotesFolder, "ProfileSync")
local WalletUpdatedRemote = ensureRemoteEvent(remotesFolder, "WalletUpdated")
local GetProfileRemote = ensureRemoteFunction(remotesFolder, "GetPlayerProfile")

--------------------------------------------------------------------------------
-- DataStore Initialization with Automatic Studio In-Memory Fallback
--------------------------------------------------------------------------------
local playerStore: GlobalDataStore? = nil
local usingInMemoryFallback = false
local inMemoryStore: { [string]: any } = {}
local activeProfiles: { [number]: PlayerProfile } = {}
local dirtyFlags: { [number]: boolean } = {}
local lastSaveClockByUser: { [number]: number } = {}
local pendingDebouncedSave: { [number]: boolean } = {}
local saveInFlightByUser: { [number]: boolean } = {}
local queuedSaveAfterFlight: { [number]: boolean } = {}
local attributeConnections: { [number]: { RBXScriptConnection } } = {}
local isApplyingProfileToPlayer: { [number]: boolean } = {}
local wasInsideShelter: { [number]: boolean } = {}
local lastShelterSaveClock: { [number]: number } = {}
local hasRestoredWorldPosThisSession: { [number]: boolean } = {}
local isAwaitingFirstDeployRestore: { [number]: boolean } = {}
local SHELTER_SAVE_COOLDOWN = 15.0

local function initDataStore()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(DATASTORE_NAME)
	end)
	if ok and result then
		playerStore = result
	else
		usingInMemoryFallback = true
		warn(string.format(
			"[PlayerDataService] DataStoreService unavailable (%s). Using automatic in-memory fallback store.",
			tostring(result)
		))
	end
end

initDataStore()

--------------------------------------------------------------------------------
-- Serialization & Sanitization Helpers
--------------------------------------------------------------------------------
local function roundFinite(val: any, decimals: number): number
	local n = tonumber(val)
	if n == nil or n ~= n or n == math.huge or n == -math.huge then
		return 0
	end
	local mult = 10 ^ math.max(0, math.floor(decimals))
	return math.floor(n * mult + 0.5) / mult
end

local function isValidCityWorldCoordinate(x: number, y: number, z: number): boolean
	if x ~= x or y ~= y or z ~= z then
		return false
	end
	return y > -1 and y < 220 and math.abs(x) <= 1680 and math.abs(z) <= 1680
end

local function parseSavedWorldPos(raw: any): SavedWorldPosData?
	if typeof(raw) == "Vector3" then
		local v: Vector3 = raw
		if isValidCityWorldCoordinate(v.X, v.Y, v.Z) then
			return {
				X = roundFinite(v.X, 1),
				Y = roundFinite(v.Y, 1),
				Z = roundFinite(v.Z, 1),
				Yaw = 0,
			}
		end
		return nil
	end
	local sourceTable: any = raw
	if type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok and type(decoded) == "table" then
			sourceTable = decoded
		end
	end
	if type(sourceTable) ~= "table" then
		return nil
	end
	local x = tonumber(sourceTable.X or sourceTable.x)
	local y = tonumber(sourceTable.Y or sourceTable.y)
	local z = tonumber(sourceTable.Z or sourceTable.z)
	if x == nil or y == nil or z == nil then
		return nil
	end
	if not isValidCityWorldCoordinate(x, y, z) then
		return nil
	end
	local yaw = roundFinite(sourceTable.Yaw or sourceTable.yaw or 0, 3)
	return {
		X = roundFinite(x, 1),
		Y = roundFinite(y, 1),
		Z = roundFinite(z, 1),
		Yaw = yaw,
	}
end

local function clampUpgrade(level: any): number
	local n = tonumber(level)
	if n == nil or n ~= n then
		return 1
	end
	return math.clamp(math.floor(n), 1, MAX_UPGRADE_LEVEL)
end

local function parseVehicleCustomizations(raw: any): { [string]: VehicleCustomizationEntry }
	local out: { [string]: VehicleCustomizationEntry } = {}
	local sourceTable: any = raw
	if type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok and type(decoded) == "table" then
			sourceTable = decoded
		end
	end
	if type(sourceTable) ~= "table" then
		return out
	end
	for rawVid, entry in pairs(sourceTable) do
		if type(rawVid) == "string" and type(entry) == "table" then
			local vid = resolveAnyVehicleId(rawVid)
			if vid then
				out[vid] = {
					Paint = math.clamp(math.floor(tonumber(entry.Paint or entry.PaintIndex) or 1), 1, PAINT_COUNT),
					Finish = normalizeFinishId(entry.Finish or entry.VehicleFinish),
					Rims = math.clamp(math.floor(tonumber(entry.Rims or entry.RimIndex) or 1), 1, RIM_COUNT),
					Underglow = math.clamp(math.floor(tonumber(entry.Underglow or entry.UnderglowIndex) or 0), 0, MAX_UNDERGLOW_INDEX),
				}
			end
		end
	end
	return out
end

local function countTrueEntries(map: { [any]: boolean }?): number
	if type(map) ~= "table" then
		return 0
	end
	local count = 0
	for _, v in pairs(map) do
		if v == true then
			count += 1
		end
	end
	return count
end

local function hasAnyUpgradeAboveStock(upgrades: UpgradeTracks?): boolean
	if type(upgrades) ~= "table" then
		return false
	end
	for _, trackId in ipairs(CANONICAL_UPGRADE_TRACKS) do
		if clampUpgrade((upgrades :: any)[trackId]) > 1 then
			return true
		end
	end
	return false
end

local function computeHasSavedProgress(profile: PlayerProfile): boolean
	if profile.TutorialComplete == true or profile.HasSeenOpeningStory == true then
		return true
	end
	if (tonumber(profile.IntroCinemaSeenVersion) or 0) > 0 then
		return true
	end
	if (tonumber(profile.AlienWaveNumber) or 1) > 1 or (tonumber(profile.MissionNumber) or 1) > 1 then
		return true
	end
	if (tonumber(profile.MissionsCompleted) or 0) > 0 or (tonumber(profile.AlienWavesCleared) or 0) > 0 then
		return true
	end
	if (tonumber(profile.Level) or 1) > 1 or (tonumber(profile.Rebirths) or 0) > 0 then
		return true
	end
	if countTrueEntries(profile.OwnedWeapons) > 1 or countTrueEntries(profile.UnlockedVehicles) > 1 then
		return true
	end
	if countTrueEntries(profile.OwnedArmorVests) > 1 or countTrueEntries(profile.UnlockedGadgets) > 0 then
		return true
	end
	if hasAnyUpgradeAboveStock(profile.Upgrades) then
		return true
	end
	if profile.SavedWorldPos ~= nil then
		return true
	end
	if (tonumber(profile.TotalAliensDefeated) or 0) > 0
		or (tonumber(profile.TotalDestructions) or 0) > 0
		or (tonumber(profile.TotalSideChaptersCleared) or 0) > 0
	then
		return true
	end
	return false
end

local function resolveNearestDistrictId(worldPos: Vector3): string
	local stages = GameConfig.DistrictStages
	if type(stages) ~= "table" or #stages == 0 then
		return "CentralPlaza"
	end
	local bestId = "CentralPlaza"
	local bestDistSq = math.huge
	for _, stage in ipairs(stages) do
		if type(stage) == "table" and typeof(stage.Position) == "Vector3" then
			local dx = worldPos.X - stage.Position.X
			local dz = worldPos.Z - stage.Position.Z
			local dSq = dx * dx + dz * dz
			if dSq < bestDistSq then
				bestDistSq = dSq
				bestId = tostring(stage.DistrictId or stage.Id or bestId)
			end
		end
	end
	return bestId
end

local function resolveNearestSafeShelterId(player: Player?, worldPos: Vector3?, prevId: string?): string
	if player then
		local explicitAttr = player:GetAttribute("LastSafeShelterId")
		local activeName = tostring(player:GetAttribute("ActiveShelterName") or "")
		local sheltersList = (GameConfig :: any).SafeShelters
		if activeName ~= "" and type(sheltersList) == "table" then
			for _, sh in ipairs(sheltersList) do
				if type(sh) == "table" then
					if string.lower(tostring(sh.Name or "")) == string.lower(activeName)
						or string.lower(tostring(sh.Id or "")) == string.lower(activeName)
					then
						return tostring(sh.Id or activeName)
					end
				end
			end
		end
		if worldPos and type(sheltersList) == "table" then
			local insideNow = (player:GetAttribute("InsideSafeShelter") == true)
			local bestShelterId: string? = nil
			local bestDistSq = math.huge
			for _, sh in ipairs(sheltersList) do
				if type(sh) == "table" and typeof(sh.Center) == "Vector3" then
					local dx = worldPos.X - sh.Center.X
					local dz = worldPos.Z - sh.Center.Z
					local dSq = dx * dx + dz * dz
					local rad = (tonumber(sh.Radius) or 30) + 14
					if (insideNow or dSq <= rad * rad) and dSq < bestDistSq then
						bestDistSq = dSq
						bestShelterId = tostring(sh.Id or "HQMainShelter")
					end
				end
			end
			if bestShelterId then
				return bestShelterId
			end
		end
		if type(explicitAttr) == "string" and explicitAttr ~= "" then
			return explicitAttr
		end
	end
	if type(prevId) == "string" and prevId ~= "" then
		return prevId
	end
	return "HQMainShelter"
end

-- Recursively guarantees 100% pure JSON-safe Roblox DataStore values:
-- Converts any Vector3/Color3/CFrame/EnumItem to plain numeric/string tables,
-- strips Instances/functions/threads/userdata, sanitizes NaN/Inf, and ensures
-- tables are either pure 1..N dense arrays or pure string-keyed dictionaries!
local function sanitizeForDataStoreValue(val: any, depth: number?): any
	local d = depth or 0
	if d > 12 or val == nil then
		return nil
	end
	local valType = typeof(val)
	if valType == "boolean" then
		return val
	elseif valType == "string" then
		return val
	elseif valType == "number" then
		if val ~= val or val == math.huge or val == -math.huge then
			return 0
		end
		return val
	elseif valType == "Vector3" then
		local v: Vector3 = val
		return {
			X = roundFinite(v.X, 3),
			Y = roundFinite(v.Y, 3),
			Z = roundFinite(v.Z, 3),
		}
	elseif valType == "Color3" then
		local c: Color3 = val
		return {
			R = roundFinite(c.R, 4),
			G = roundFinite(c.G, 4),
			B = roundFinite(c.B, 4),
		}
	elseif valType == "CFrame" then
		local cf: CFrame = val
		local look = cf.LookVector
		local flatMag = math.sqrt(look.X * look.X + look.Z * look.Z)
		local yaw = if flatMag > 0.001 then math.atan2(-look.X, -look.Z) else 0
		return {
			X = roundFinite(cf.Position.X, 3),
			Y = roundFinite(cf.Position.Y, 3),
			Z = roundFinite(cf.Position.Z, 3),
			Yaw = roundFinite(yaw, 3),
		}
	elseif valType == "EnumItem" then
		return (val :: EnumItem).Name
	elseif valType ~= "table" then
		-- Strip Instance, RBXScriptSignal, RBXScriptConnection, function, thread, userdata, etc.
		return nil
	end

	local rawTbl = val :: { [any]: any }
	local tempEntries: { { Key: any, Val: any } } = {}
	local allPosIntKeys = true
	local maxIntKey = 0
	local count = 0

	for k, rawV in pairs(rawTbl) do
		local kt = typeof(k)
		if kt == "string" or kt == "number" then
			local cleanV = sanitizeForDataStoreValue(rawV, d + 1)
			if cleanV ~= nil then
				count += 1
				table.insert(tempEntries, { Key = k, Val = cleanV })
				if kt == "number" and k >= 1 and math.floor(k) == k and k ~= math.huge then
					if k > maxIntKey then
						maxIntKey = k
					end
				else
					allPosIntKeys = false
				end
			end
		end
	end

	if count == 0 then
		return {}
	end

	-- Pure dense 1..N array
	if allPosIntKeys and maxIntKey == count then
		local arr = table.create(count)
		for _, pair in ipairs(tempEntries) do
			arr[pair.Key :: number] = pair.Val
		end
		return arr
	end

	-- Pure string-keyed dictionary (prevents sparse/0-indexed/mixed-key DataStore rejection!)
	local dict: { [string]: any } = {}
	for _, pair in ipairs(tempEntries) do
		local sk = tostring(pair.Key)
		if sk ~= "" then
			dict[sk] = pair.Val
		end
	end
	return dict
end

local function setUpgradeTrackOnProfile(upgrades: UpgradeTracks, rawTrack: string, level: any)
	local canonical = GameConfig.NormalizeUpgradeTrack(rawTrack)
	if not canonical then
		local stripped = string.lower((string.gsub(tostring(rawTrack or ""), "[^%w]", "")))
		for _, tid in ipairs(CANONICAL_UPGRADE_TRACKS) do
			if string.lower(tid) == stripped then
				canonical = tid
				break
			end
		end
	end
	if not canonical then
		return
	end
	local clamped = clampUpgrade(level)
	if canonical == "BountyMagnet" then
		upgrades.BountyMagnet = clamped
		upgrades.CashMagnet = clamped
		upgrades.Magnet = clamped
	else
		(upgrades :: any)[canonical] = clamped
	end
end

local function encodeNumberSetJson(numSet: { [number]: boolean }): string
	local arr: { number } = {}
	for k, enabled in pairs(numSet) do
		if enabled == true and type(k) == "number" then
			table.insert(arr, math.floor(k))
		end
	end
	table.sort(arr)
	local ok, encoded = pcall(function()
		return HttpService:JSONEncode(arr)
	end)
	return if ok then encoded else "[]"
end

local function parseNumberSet(raw: any, minVal: number, maxVal: number, defaults: { number }): { [number]: boolean }
	local out: { [number]: boolean } = {}
	for _, d in ipairs(defaults) do
		out[d] = true
	end

	local sourceTable: any = raw
	if type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok and type(decoded) == "table" then
			sourceTable = decoded
		end
	end

	if type(sourceTable) == "table" then
		for k, v in pairs(sourceTable) do
			if type(v) == "boolean" then
				local idx = tonumber(k)
				if v == true and idx ~= nil then
					local clamped = math.floor(idx)
					if clamped >= minVal and clamped <= maxVal then
						out[clamped] = true
					end
				end
			elseif type(k) == "number" and type(v) == "number" then
				local clamped = math.floor(v)
				if clamped >= minVal and clamped <= maxVal then
					out[clamped] = true
				end
			end
		end
	end

	return out
end

local function encodeStringSetJson(strSet: { [string]: boolean }, orderedKeys: { string }?): string
	local arr: { string } = {}
	if orderedKeys then
		for _, k in ipairs(orderedKeys) do
			if strSet[k] == true and not table.find(arr, k) then
				table.insert(arr, k)
			end
		end
	end
	local extras: { string } = {}
	for k, enabled in pairs(strSet) do
		if enabled == true and not table.find(arr, k) then
			table.insert(extras, k)
		end
	end
	table.sort(extras)
	for _, k in ipairs(extras) do
		table.insert(arr, k)
	end
	local ok, encoded = pcall(function()
		return HttpService:JSONEncode(arr)
	end)
	return if ok then encoded else "[]"
end

local function parseFinishSet(raw: any): { [string]: boolean }
	local out: { [string]: boolean } = { Metallic = true }
	local sourceTable: any = raw
	if type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok and type(decoded) == "table" then
			sourceTable = decoded
		end
	end
	if type(sourceTable) == "table" then
		for k, v in pairs(sourceTable) do
			if type(k) == "number" and type(v) == "string" then
				out[normalizeFinishId(v)] = true
			elseif type(k) == "string" and v == true then
				out[normalizeFinishId(k)] = true
			end
		end
	end
	return out
end

local function parseUnlockedGadgets(raw: any): { [string]: boolean }
	local out: { [string]: boolean } = {}
	local sourceTable: any = raw
	if type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok and type(decoded) == "table" then
			sourceTable = decoded
		else
			for token in string.gmatch(raw, "([^,%s\"'%[%]]+)") do
				local gid = resolveGadgetId(token)
				if gid then
					out[gid] = true
				end
			end
		end
	end

	if type(sourceTable) == "table" then
		for k, v in pairs(sourceTable) do
			if type(k) == "number" and type(v) == "string" then
				local gid = resolveGadgetId(v)
				if gid then
					out[gid] = true
				end
			elseif type(k) == "string" and v == true then
				local gid = resolveGadgetId(k)
				if gid then
					out[gid] = true
				end
			end
		end
	end

	return out
end

local function sanitizeEquippedGadget(rawGadgetId: any, expectedSlot: "Active" | "Passive", unlockedGadgets: { [string]: boolean }): string
	if type(rawGadgetId) ~= "string" or rawGadgetId == "" or string.lower(rawGadgetId) == "none" then
		return ""
	end
	local cfg = GameConfig.GetGadget(rawGadgetId)
	if not cfg then
		return ""
	end
	local gid = tostring(cfg.Id)
	if cfg.Slot ~= expectedSlot or unlockedGadgets[gid] ~= true then
		return ""
	end
	return gid
end

-- Normalizes vehicle unlock maps/arrays strictly to the canonical & special vehicle IDs.
-- NEVER grants Sedan, Sports, or any unowned car by default -- ONLY Compact is free!
local function parseUnlockedVehicles(raw: any): { [string]: boolean }
	local map: { [string]: boolean } = {
		Compact = true,
	}
	local sourceTable: any = raw
	if type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok and type(decoded) == "table" then
			sourceTable = decoded
		else
			for token in string.gmatch(raw, "([^,%s\"'%[%]]+)") do
				local canonical = resolveAnyVehicleId(token)
				if canonical then
					map[canonical] = true
				end
			end
		end
	end

	if type(sourceTable) == "table" then
		for k, v in pairs(sourceTable) do
			if type(k) == "number" and type(v) == "string" then
				local canonical = resolveAnyVehicleId(v)
				if canonical then
					map[canonical] = true
				end
			elseif type(k) == "string" and v == true then
				local canonical = resolveAnyVehicleId(k)
				if canonical then
					map[canonical] = true
				end
			end
		end
	end

	map.Compact = true
	return map
end

local function decodeUnlockedJson(jsonStr: string): { [string]: boolean }
	return parseUnlockedVehicles(jsonStr)
end

local function getUnlockedListJson(unlockedMap: { [string]: boolean }): string
	local normalized = parseUnlockedVehicles(unlockedMap)
	local encoded = encodeStringSetJson(normalized, CANONICAL_VEHICLE_IDS)
	return if encoded ~= "[]" then encoded else '["Compact"]'
end

local function parseAvatarUnlocked(raw: any): { [string]: boolean }
	local out = createDefaultAvatarUnlocked()
	local sourceTable: any = raw
	if type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok and type(decoded) == "table" then
			sourceTable = decoded
		end
	end
	if type(sourceTable) == "table" then
		for k, v in pairs(sourceTable) do
			if type(k) == "string" and v == true then
				out[k] = true
			elseif type(k) == "number" and type(v) == "string" then
				out[v] = true
			end
		end
	end
	return out
end

local function parseAvatarLoadout(raw: any): { [string]: string }
	local out = createDefaultAvatarLoadout()
	local sourceTable: any = raw
	if type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok and type(decoded) == "table" then
			sourceTable = decoded
		end
	end
	if type(sourceTable) == "table" then
		for k, v in pairs(sourceTable) do
			if type(k) == "string" and type(v) == "string" and v ~= "" then
				out[k] = v
			end
		end
	end
	return out
end

local function reconcileProfile(raw: any): PlayerProfile
	local profile = createDefaultProfile()
	if type(raw) ~= "table" then
		return profile
	end

	local rawSchema = tonumber(raw.SchemaVersion) or 0
	local rawCash = math.max(0, math.floor(tonumber(raw.Cash) or STARTING_CASH))

	-- Cleanly reset hyper-inflated v1/v2 test wallets (> $50,000) ONLY when migrating pre-v4 saves
	if rawSchema > 0 and rawSchema < 4 and rawCash > HYPER_INFLATION_RESET_THRESHOLD then
		return profile
	end

	profile.SchemaVersion = SCHEMA_VERSION
	profile.Cash = rawCash
	profile.ChaosScore = math.max(0, math.floor(tonumber(raw.ChaosScore) or 0))
	profile.HighScore = math.max(profile.ChaosScore, math.floor(tonumber(raw.HighScore) or 0))
	profile.MaxCombo = math.max(0, math.floor(tonumber(raw.MaxCombo) or 0))
	local totalSmashed = math.max(
		0,
		math.floor(tonumber(raw.TotalDestructions) or 0),
		math.floor(tonumber(raw.TotalSmashed) or 0)
	)
	profile.TotalDestructions = totalSmashed
	profile.TotalSmashed = totalSmashed
	profile.CopTakedowns = math.max(0, math.floor(tonumber(raw.CopTakedowns) or 0))
	profile.ChampionshipsCompleted = math.max(0, math.floor(tonumber(raw.ChampionshipsCompleted) or 0))
	profile.TotalAliensDefeated = math.max(0, math.floor(tonumber(raw.TotalAliensDefeated) or 0))
	profile.TotalBossesDefeated = math.max(0, math.floor(tonumber(raw.TotalBossesDefeated) or 0))
	profile.TotalCitizensSaved = math.max(0, math.floor(tonumber(raw.TotalCitizensSaved) or 0))
	profile.Rebirths = math.max(0, math.floor(tonumber(raw.Rebirths or raw.RebirthCount) or 0))

	local rawMissionsCompleted = math.max(0, math.floor(tonumber(raw.MissionsCompleted) or 0))
	local rawWavesCleared = math.max(
		rawMissionsCompleted,
		math.floor(tonumber(raw.TotalWavesCleared) or 0),
		math.floor(tonumber(raw.AlienWavesCleared) or 0)
	)
	local derivedWaveFromCompleted = if rawMissionsCompleted > 0
		then ((rawMissionsCompleted % MAX_CAMPAIGN_WAVES) + 1)
		else 1
	local rawWaveNum = math.max(
		1,
		math.floor(tonumber(raw.AlienWaveNumber) or 0),
		math.floor(tonumber(raw.MissionNumber) or 0),
		math.floor(tonumber(raw.StoryChapterNumber) or 0),
		math.floor(tonumber(raw.MainMissionIndex) or 0),
		derivedWaveFromCompleted
	)
	local clampedCampaignMission = math.clamp(rawWaveNum, 1, MAX_CAMPAIGN_WAVES)
	if rawMissionsCompleted == 0 and clampedCampaignMission > 1 then
		rawMissionsCompleted = clampedCampaignMission - 1
	end
	rawWavesCleared = math.max(rawWavesCleared, rawMissionsCompleted, clampedCampaignMission - 1)

	profile.MissionsCompleted = rawMissionsCompleted
	profile.MainMissionIndex = clampedCampaignMission
	profile.MissionNumber = clampedCampaignMission
	profile.AlienWaveNumber = math.max(clampedCampaignMission, rawWaveNum)
	profile.MissionStep = math.clamp(math.floor(tonumber(raw.MissionStep) or 1), 1, 3)
	profile.StoryChapterNumber = clampedCampaignMission
	profile.StoryLiberatedCount = math.max(
		math.floor(tonumber(raw.StoryLiberatedCount) or 0),
		if profile.ChampionshipsCompleted > 0 then MAX_CAMPAIGN_WAVES else math.clamp(clampedCampaignMission - 1, 0, MAX_CAMPAIGN_WAVES)
	)
	profile.TotalWavesCleared = rawWavesCleared
	profile.AlienWavesCleared = rawWavesCleared

	profile.Level = math.clamp(math.floor(tonumber(raw.Level) or 1), 1, MAX_PLAYER_LEVEL)
	profile.XP = math.max(0, math.floor(tonumber(raw.XP) or 0))
	profile.TotalXP = math.max(profile.XP, math.floor(tonumber(raw.TotalXP) or 0))

	-- Owned Passes / Product entitlements
	profile.OwnedPasses = parseStringBoolMap(raw.OwnedPasses)

	-- Roster: ONLY Compact is unlocked by default; union UnlockedVehicles and OwnedVehicles
	profile.UnlockedVehicles = parseUnlockedVehicles(raw.UnlockedVehicles)
	if raw.OwnedVehicles ~= nil then
		for vid, ok in pairs(parseUnlockedVehicles(raw.OwnedVehicles)) do
			if ok then
				profile.UnlockedVehicles[vid] = true
			end
		end
	end
	if profile.OwnedPasses.ExoticCyberHover then
		profile.UnlockedVehicles.CyberHover = true
	end
	if profile.OwnedPasses.ExoticPhantomBuggy then
		profile.UnlockedVehicles.PhantomBuggy = true
	end
	if profile.OwnedPasses.ExoticGoldenDozer then
		profile.UnlockedVehicles.GoldenDozer = true
	end
	if profile.OwnedPasses.ExoticAlienMechAPC then
		profile.UnlockedVehicles.AlienMechAPC = true
	end
	if profile.OwnedPasses.NebulaHypercar then
		profile.UnlockedVehicles.NebulaHypercar = true
	end
	if profile.OwnedPasses.OverlordCrawler then
		profile.UnlockedVehicles.OverlordCrawler = true
	end
	if profile.OwnedPasses.GoldenBulldozerPass or profile.OwnedPasses.GoldenBulldozerUnlocked then
		profile.UnlockedVehicles.Bulldozer = true
	end
	profile.OwnedVehicles = {}
	for vid, ok in pairs(profile.UnlockedVehicles) do
		if ok then
			profile.OwnedVehicles[vid] = true
		end
	end

	local equipped = normalizeAnyVehicleId(raw.EquippedVehicle or raw.SelectedVehicle)
	if not profile.UnlockedVehicles[equipped] then
		equipped = "Compact"
	end
	profile.EquippedVehicle = equipped

	-- 16 Upgrade Tracks x 30 Levels (1..30, migrating legacy 0 -> stock Lv. 1)
	if type(raw.Upgrades) == "table" then
		local bountyLvl = clampUpgrade(raw.Upgrades.BountyMagnet or raw.Upgrades.CashMagnet or raw.Upgrades.Magnet)
		for _, trackId in ipairs(CANONICAL_UPGRADE_TRACKS) do
			if trackId ~= "BountyMagnet" then
				(profile.Upgrades :: any)[trackId] = clampUpgrade((raw.Upgrades :: any)[trackId])
			end
		end
		profile.Upgrades.BountyMagnet = bountyLvl
		profile.Upgrades.CashMagnet = bountyLvl
		profile.Upgrades.Magnet = bountyLvl
	end

	local baseSmashTier = GameConfig.GetVehicleSmashTier(profile.EquippedVehicle)
	profile.SmashPowerTier = GameConfig.ComputeSmashPowerTier(baseSmashTier, math.max(1, profile.Upgrades.Plow))

	-- 6 Demolition Gadgets (3 Active [Q] + 3 Passive Mods)
	profile.UnlockedGadgets = parseUnlockedGadgets(raw.UnlockedGadgets)
	if raw.OwnedGadgets ~= nil then
		for gid, ok in pairs(parseUnlockedGadgets(raw.OwnedGadgets)) do
			if ok then
				profile.UnlockedGadgets[gid] = true
			end
		end
	end
	profile.OwnedGadgets = {}
	for gid, ok in pairs(profile.UnlockedGadgets) do
		if ok then
			profile.OwnedGadgets[gid] = true
		end
	end
	profile.EquippedActiveGadget = sanitizeEquippedGadget(raw.EquippedActiveGadget, "Active", profile.UnlockedGadgets)
	profile.EquippedPassiveGadget = sanitizeEquippedGadget(raw.EquippedPassiveGadget, "Passive", profile.UnlockedGadgets)
	if profile.EquippedActiveGadget == "" and profile.EquippedPassiveGadget == "" and type(raw.EquippedGadget) == "string" and raw.EquippedGadget ~= "" then
		local tryActive = sanitizeEquippedGadget(raw.EquippedGadget, "Active", profile.UnlockedGadgets)
		local tryPassive = sanitizeEquippedGadget(raw.EquippedGadget, "Passive", profile.UnlockedGadgets)
		if tryActive ~= "" then
			profile.EquippedActiveGadget = tryActive
		elseif tryPassive ~= "" then
			profile.EquippedPassiveGadget = tryPassive
		end
	end
	profile.EquippedGadget = if profile.EquippedActiveGadget ~= "" then profile.EquippedActiveGadget else profile.EquippedPassiveGadget

	-- Car Customization (Paint 1..16, Finish 1..4, Rims 1..6, Underglow 0..5 + Per-Vehicle Customizations)
	profile.UnlockedPaints = parseNumberSet(raw.UnlockedPaints, 1, PAINT_COUNT, { 1, 2, 3 })
	local rawPaint = tonumber(raw.VehiclePaintIndex or raw.SelectedPaint) or 1
	local paintIdx = math.clamp(math.floor(rawPaint), 1, PAINT_COUNT)
	if not profile.UnlockedPaints[paintIdx] then
		paintIdx = 1
	end
	profile.VehiclePaintIndex = paintIdx
	profile.SelectedPaint = paintIdx

	profile.UnlockedFinishes = parseFinishSet(raw.UnlockedFinishes)
	local finishId = normalizeFinishId(raw.VehicleFinish)
	if not profile.UnlockedFinishes[finishId] then
		finishId = "Metallic"
	end
	profile.VehicleFinish = finishId

	profile.UnlockedRims = parseNumberSet(raw.UnlockedRims, 1, RIM_COUNT, { 1 })
	local rimIdx = math.clamp(math.floor(tonumber(raw.VehicleRimIndex) or 1), 1, RIM_COUNT)
	if not profile.UnlockedRims[rimIdx] then
		rimIdx = 1
	end
	profile.VehicleRimIndex = rimIdx

	profile.UnlockedUnderglows = parseNumberSet(raw.UnlockedUnderglows, 0, MAX_UNDERGLOW_INDEX, { 0 })
	local underglowIdx = math.clamp(math.floor(tonumber(raw.VehicleUnderglowIndex) or 0), 0, MAX_UNDERGLOW_INDEX)
	if not profile.UnlockedUnderglows[underglowIdx] then
		underglowIdx = 0
	end
	profile.VehicleUnderglowIndex = underglowIdx

	profile.VehicleCustomizations = parseVehicleCustomizations(raw.VehicleCustomizations)
	profile.VehicleCustomizations[profile.EquippedVehicle] = {
		Paint = profile.VehiclePaintIndex,
		Finish = profile.VehicleFinish,
		Rims = profile.VehicleRimIndex,
		Underglow = profile.VehicleUnderglowIndex,
	}

	-- Wardrobe & Startup Flags
	local defaultLoadout = createDefaultAvatarLoadout()
	profile.UnlockedAvatarItems = parseAvatarUnlocked(raw.UnlockedAvatarItems)
	profile.AvatarLoadout = parseAvatarLoadout(raw.AvatarLoadout)
	if type(raw.AvatarOutfit) == "string" and raw.AvatarOutfit ~= "" then
		profile.AvatarLoadout.Outfit = raw.AvatarOutfit
		profile.UnlockedAvatarItems[raw.AvatarOutfit] = true
	end
	profile.AvatarOutfit = tostring(profile.AvatarLoadout.Outfit or defaultLoadout.Outfit or "")
	local hasCustomOutfit = (raw.HasCustomizedCharacter == true)
	if not hasCustomOutfit then
		for catKey, itemId in pairs(profile.AvatarLoadout) do
			if defaultLoadout[catKey] ~= itemId then
				hasCustomOutfit = true
				break
			end
		end
	end
	profile.HasCustomizedCharacter = hasCustomOutfit
	profile.ShowCreatorOnStartup = if type(raw.ShowCreatorOnStartup) == "boolean" then raw.ShowCreatorOnStartup else false
	profile.TutorialComplete = (raw.TutorialComplete == true)
	profile.IntroCinemaSeenVersion = math.max(0, math.floor(tonumber(raw.IntroCinemaSeenVersion) or 0))
	profile.HasSeenOpeningStory = (raw.HasSeenOpeningStory == true) or (profile.IntroCinemaSeenVersion > 0) or profile.TutorialComplete

	-- 24 Weapons & 10 Armor Vests
	profile.OwnedWeapons = parseOwnedWeapons(raw.OwnedWeapons)
	if profile.OwnedPasses.VIPOmegaDisruptor or profile.OwnedPasses.OmegaDisruptorPass then
		profile.OwnedWeapons.OmegaDisruptor = true
	end
	if profile.OwnedPasses.VoidSingularityPass then
		profile.OwnedWeapons.VoidSingularityRifle = true
	end
	if profile.OwnedPasses.SolarAnnihilatorPass then
		profile.OwnedWeapons.SolarAnnihilator = true
	end
	local resolvedWeapon = resolveWeaponId(raw.EquippedWeapon) or "StarterBlaster"
	if not profile.OwnedWeapons[resolvedWeapon] then
		resolvedWeapon = "StarterBlaster"
	end
	profile.EquippedWeapon = resolvedWeapon

	profile.OwnedArmorVests = parseOwnedArmorVests(raw.OwnedArmorVests)
	if profile.OwnedPasses.ApexCommanderExo then
		profile.OwnedArmorVests.ApexCommanderExo = true
	end
	local resolvedVest = resolveArmorVestId(raw.EquippedArmorVest) or "StarterTacShirt"
	if not profile.OwnedArmorVests[resolvedVest] then
		resolvedVest = "StarterTacShirt"
	end
	profile.EquippedArmorVest = resolvedVest
	profile.BestVestTier = computeBestOwnedVestTier(profile.OwnedArmorVests, profile.EquippedArmorVest, raw.BestVestTier)

	-- Milestones, Level Crates & Achievements / UnlockedAwards
	local mergedMilestones = parseStringBoolMap(raw.ClaimedLevelMilestones)
	for mid, ok in pairs(parseStringBoolMap(raw.ClaimedLevelCrates)) do
		if ok then
			mergedMilestones[mid] = true
		end
	end
	for mid, ok in pairs(parseStringBoolMap(raw.ClaimedMilestones)) do
		if ok then
			mergedMilestones[mid] = true
		end
	end
	profile.ClaimedLevelMilestones = mergedMilestones
	profile.ClaimedLevelCrates = {}
	profile.ClaimedMilestones = {}
	for mid, ok in pairs(mergedMilestones) do
		if ok then
			profile.ClaimedLevelCrates[mid] = true
			profile.ClaimedMilestones[mid] = true
		end
	end

	local mergedAwards = parseStringBoolMap(raw.ClaimedAchievements)
	for aid, ok in pairs(parseStringBoolMap(raw.UnlockedAwards)) do
		if ok then
			mergedAwards[aid] = true
		end
	end
	profile.ClaimedAchievements = mergedAwards
	profile.UnlockedAwards = {}
	for aid, ok in pairs(mergedAwards) do
		if ok then
			profile.UnlockedAwards[aid] = true
		end
	end

	-- Side-Story Chronicles
	local sideSource = if raw.SideStoryProgress ~= nil then raw.SideStoryProgress else raw.SideStoryArcsJson
	profile.SideStoryProgress = parseSideStoryProgress(sideSource)
	if type(raw.SideStoryArcsJson) == "string" and raw.SideStoryArcsJson ~= "" then
		local altSide = parseSideStoryProgress(raw.SideStoryArcsJson)
		for arcId, ch in pairs(altSide.ArcChapters) do
			profile.SideStoryProgress.ArcChapters[arcId] = math.max(tonumber(profile.SideStoryProgress.ArcChapters[arcId]) or 1, ch)
		end
		for arcId, done in pairs(altSide.CompletedArcs) do
			if done then
				profile.SideStoryProgress.CompletedArcs[arcId] = true
			end
		end
		profile.SideStoryProgress.TotalChaptersCleared = math.max(
			profile.SideStoryProgress.TotalChaptersCleared,
			altSide.TotalChaptersCleared
		)
	end
	profile.TotalSideChaptersCleared = math.max(
		profile.SideStoryProgress.TotalChaptersCleared,
		math.max(0, math.floor(tonumber(raw.TotalSideChaptersCleared) or 0))
	)
	profile.SideStoryProgress.TotalChaptersCleared = profile.TotalSideChaptersCleared
	if profile.SideStoryProgress.CompletedArcs.RogueMechSignal == true then
		profile.UnlockedVehicles.ValkyrieBuggy = true
		profile.OwnedVehicles.ValkyrieBuggy = true
	end
	local okSideJson, encodedSideJson = pcall(function()
		return HttpService:JSONEncode(profile.SideStoryProgress)
	end)
	profile.SideStoryArcsJson = if okSideJson then encodedSideJson else "{}"

	-- Exact World Position & District / Shelter Checkpoints
	profile.SavedWorldPos = parseSavedWorldPos(raw.SavedWorldPos)
	profile.LastDistrictId = if type(raw.LastDistrictId) == "string" then raw.LastDistrictId else ""
	profile.LastSafeShelterId = if type(raw.LastSafeShelterId) == "string" then raw.LastSafeShelterId else ""
	if profile.SavedWorldPos and profile.LastDistrictId == "" then
		profile.LastDistrictId = resolveNearestDistrictId(Vector3.new(profile.SavedWorldPos.X, profile.SavedWorldPos.Y, profile.SavedWorldPos.Z))
	end

	profile.AlienCores = math.max(0, math.floor(tonumber(raw.AlienCores) or 0))
	local loadedCoreLvl = math.max(0, math.floor(tonumber(raw.ShieldCoreLevel) or 0))
	local loadedDefLvl = math.clamp(math.floor(tonumber(raw.DefenderShieldLevel) or 1), 1, 20)
	local mergedBonusSteps = math.clamp(math.max(loadedCoreLvl, loadedDefLvl - 1), 0, 19)
	profile.ShieldCoreLevel = mergedBonusSteps
	profile.DefenderShieldLevel = mergedBonusSteps + 1
	profile.FeedbackRewardClaimed = (raw.FeedbackRewardClaimed == true)
	profile.CoachV15Completed = (raw.CoachV15Completed == true)
	profile.DailyRewardDay = math.clamp(math.floor(tonumber(raw.DailyRewardDay) or 1), 1, 7)
	profile.FreeGiftClaimed = (raw.FreeGiftClaimed == true)
	profile.OwnedSupplyBoxes = math.max(0, math.floor(tonumber(raw.OwnedSupplyBoxes) or 0))

	if computeHasSavedProgress(profile) then
		profile.TutorialComplete = true
		profile.HasSeenOpeningStory = true
		if profile.IntroCinemaSeenVersion <= 0 then
			profile.IntroCinemaSeenVersion = 18
		end
	end

	profile.LastSaved = tonumber(raw.LastSaved) or os.time()

	return profile
end

local function deepCopyProfile(src: PlayerProfile): PlayerProfile
	local copy = createDefaultProfile()
	copy.SchemaVersion = src.SchemaVersion
	copy.Cash = src.Cash
	copy.HighScore = src.HighScore
	copy.ChaosScore = src.ChaosScore
	copy.MaxCombo = src.MaxCombo
	local totalSmashed = math.max(
		0,
		math.floor(tonumber(src.TotalDestructions) or 0),
		math.floor(tonumber(src.TotalSmashed) or 0)
	)
	copy.TotalDestructions = totalSmashed
	copy.TotalSmashed = totalSmashed
	copy.CopTakedowns = src.CopTakedowns
	copy.MissionsCompleted = src.MissionsCompleted
	copy.MainMissionIndex = src.MainMissionIndex
	copy.ChampionshipsCompleted = src.ChampionshipsCompleted
	copy.TotalAliensDefeated = math.max(0, math.floor(tonumber(src.TotalAliensDefeated) or 0))
	copy.TotalBossesDefeated = math.max(0, math.floor(tonumber(src.TotalBossesDefeated) or 0))
	copy.TotalCitizensSaved = math.max(0, math.floor(tonumber(src.TotalCitizensSaved) or 0))
	local wavesCleared = math.max(
		0,
		math.floor(tonumber(src.TotalWavesCleared) or 0),
		math.floor(tonumber(src.AlienWavesCleared) or 0),
		math.floor(tonumber(src.MissionsCompleted) or 0)
	)
	copy.TotalWavesCleared = wavesCleared
	copy.AlienWavesCleared = wavesCleared
	copy.AlienWaveNumber = math.max(1, math.floor(tonumber(src.AlienWaveNumber) or 1))
	copy.MissionNumber = math.clamp(math.floor(tonumber(src.MissionNumber) or 1), 1, MAX_CAMPAIGN_WAVES)
	copy.MissionStep = math.clamp(math.floor(tonumber(src.MissionStep) or 1), 1, 3)
	copy.StoryChapterNumber = math.clamp(math.floor(tonumber(src.StoryChapterNumber) or copy.MissionNumber), 1, MAX_CAMPAIGN_WAVES)
	copy.StoryLiberatedCount = math.max(0, math.floor(tonumber(src.StoryLiberatedCount) or 0))
	copy.TotalSideChaptersCleared = math.max(0, math.floor(tonumber(src.TotalSideChaptersCleared) or 0))
	copy.Level = src.Level
	copy.XP = src.XP
	copy.TotalXP = src.TotalXP
	copy.Rebirths = math.max(0, math.floor(tonumber(src.Rebirths) or 0))
	copy.BestVestTier = math.clamp(math.floor(tonumber(src.BestVestTier) or 1), 1, 10)
	copy.EquippedVehicle = src.EquippedVehicle
	copy.SmashPowerTier = math.clamp(math.floor(tonumber(src.SmashPowerTier) or 1), 1, 6)
	copy.EquippedActiveGadget = src.EquippedActiveGadget
	copy.EquippedPassiveGadget = src.EquippedPassiveGadget
	copy.EquippedGadget = if src.EquippedActiveGadget ~= "" then src.EquippedActiveGadget else src.EquippedPassiveGadget
	copy.VehiclePaintIndex = src.VehiclePaintIndex
	copy.SelectedPaint = src.VehiclePaintIndex
	copy.VehicleFinish = src.VehicleFinish
	copy.VehicleRimIndex = src.VehicleRimIndex
	copy.VehicleUnderglowIndex = src.VehicleUnderglowIndex
	copy.ShowCreatorOnStartup = src.ShowCreatorOnStartup == true
	copy.TutorialComplete = src.TutorialComplete == true
	copy.HasSeenOpeningStory = src.HasSeenOpeningStory == true
	copy.IntroCinemaSeenVersion = math.max(0, math.floor(tonumber(src.IntroCinemaSeenVersion) or 0))
	copy.FeedbackRewardClaimed = src.FeedbackRewardClaimed == true
	copy.CoachV15Completed = src.CoachV15Completed == true
	copy.DailyRewardDay = math.clamp(math.floor(tonumber(src.DailyRewardDay) or 1), 1, 7)
	copy.FreeGiftClaimed = src.FreeGiftClaimed == true
	copy.OwnedSupplyBoxes = math.max(0, math.floor(tonumber(src.OwnedSupplyBoxes) or 0))
	copy.LastDistrictId = tostring(src.LastDistrictId or "")
	copy.LastSafeShelterId = tostring(src.LastSafeShelterId or "")
	copy.SavedWorldPos = if src.SavedWorldPos
		then {
			X = roundFinite(src.SavedWorldPos.X, 1),
			Y = roundFinite(src.SavedWorldPos.Y, 1),
			Z = roundFinite(src.SavedWorldPos.Z, 1),
			Yaw = roundFinite(src.SavedWorldPos.Yaw, 3),
		}
		else nil
	copy.LastSaved = src.LastSaved

	copy.OwnedPasses = {}
	if type(src.OwnedPasses) == "table" then
		for k, v in pairs(src.OwnedPasses) do
			if v == true then
				copy.OwnedPasses[k] = true
			end
		end
	end

	copy.UnlockedVehicles = {}
	copy.OwnedVehicles = {}
	for k, v in pairs(src.UnlockedVehicles) do
		if v == true then
			copy.UnlockedVehicles[k] = true
			copy.OwnedVehicles[k] = true
		end
	end
	if type(src.OwnedVehicles) == "table" then
		for k, v in pairs(src.OwnedVehicles) do
			if v == true then
				copy.UnlockedVehicles[k] = true
				copy.OwnedVehicles[k] = true
			end
		end
	end
	copy.UnlockedVehicles.Compact = true
	copy.OwnedVehicles.Compact = true

	local bountyLvl = clampUpgrade(src.Upgrades.BountyMagnet)
	copy.Upgrades = {
		Engine = clampUpgrade(src.Upgrades.Engine),
		Turbo = clampUpgrade(src.Upgrades.Turbo),
		Armor = clampUpgrade(src.Upgrades.Armor),
		Plow = clampUpgrade(src.Upgrades.Plow),
		Nitro = clampUpgrade(src.Upgrades.Nitro),
		Tires = clampUpgrade(src.Upgrades.Tires),
		BountyMagnet = bountyLvl,
		Rollcage = clampUpgrade(src.Upgrades.Rollcage),
		ExoShield = clampUpgrade(src.Upgrades.ExoShield),
		WeaponOverclock = clampUpgrade(src.Upgrades.WeaponOverclock),
		RoofTurretCore = clampUpgrade(src.Upgrades.RoofTurretCore),
		CoreExtractor = clampUpgrade(src.Upgrades.CoreExtractor),
		VestPlating = clampUpgrade(src.Upgrades.VestPlating),
		DashThrusters = clampUpgrade(src.Upgrades.DashThrusters),
		WeakpointOptics = clampUpgrade(src.Upgrades.WeakpointOptics),
		ReloadServos = clampUpgrade(src.Upgrades.ReloadServos),
		CashMagnet = bountyLvl,
		Magnet = bountyLvl,
	}
	for _, trackId in ipairs(CANONICAL_UPGRADE_TRACKS) do
		if trackId ~= "BountyMagnet" then
			(copy.Upgrades :: any)[trackId] = clampUpgrade((src.Upgrades :: any)[trackId])
		end
	end

	copy.UnlockedGadgets = {}
	copy.OwnedGadgets = {}
	for k, v in pairs(src.UnlockedGadgets) do
		if v == true then
			copy.UnlockedGadgets[k] = true
			copy.OwnedGadgets[k] = true
		end
	end

	copy.UnlockedPaints = {}
	for k, v in pairs(src.UnlockedPaints) do
		if v == true then
			copy.UnlockedPaints[k] = true
		end
	end

	copy.UnlockedFinishes = {}
	for k, v in pairs(src.UnlockedFinishes) do
		if v == true then
			copy.UnlockedFinishes[k] = true
		end
	end

	copy.UnlockedRims = {}
	for k, v in pairs(src.UnlockedRims) do
		if v == true then
			copy.UnlockedRims[k] = true
		end
	end

	copy.UnlockedUnderglows = {}
	for k, v in pairs(src.UnlockedUnderglows) do
		if v == true then
			copy.UnlockedUnderglows[k] = true
		end
	end

	copy.VehicleCustomizations = parseVehicleCustomizations(src.VehicleCustomizations)

	copy.UnlockedAvatarItems = {}
	for k, v in pairs(src.UnlockedAvatarItems) do
		if v == true then
			copy.UnlockedAvatarItems[k] = true
		end
	end

	copy.AvatarLoadout = {}
	for k, v in pairs(src.AvatarLoadout) do
		copy.AvatarLoadout[k] = v
	end
	copy.AvatarOutfit = tostring(src.AvatarOutfit or copy.AvatarLoadout.Outfit or "")
	copy.HasCustomizedCharacter = src.HasCustomizedCharacter == true

	copy.OwnedWeapons = {}
	for k, v in pairs(src.OwnedWeapons) do
		if v == true then
			copy.OwnedWeapons[k] = true
		end
	end
	copy.OwnedWeapons.StarterBlaster = true
	copy.EquippedWeapon = if copy.OwnedWeapons[src.EquippedWeapon] then src.EquippedWeapon else "StarterBlaster"

	copy.OwnedArmorVests = {}
	for k, v in pairs(src.OwnedArmorVests) do
		if v == true then
			copy.OwnedArmorVests[k] = true
		end
	end
	copy.OwnedArmorVests.StarterTacShirt = true
	copy.EquippedArmorVest = if copy.OwnedArmorVests[src.EquippedArmorVest] then src.EquippedArmorVest else "StarterTacShirt"
	copy.BestVestTier = computeBestOwnedVestTier(copy.OwnedArmorVests, copy.EquippedArmorVest, copy.BestVestTier)

	copy.ClaimedLevelMilestones = {}
	copy.ClaimedLevelCrates = {}
	copy.ClaimedMilestones = {}
	for k, v in pairs(src.ClaimedLevelMilestones) do
		if v == true then
			copy.ClaimedLevelMilestones[k] = true
			copy.ClaimedLevelCrates[k] = true
			copy.ClaimedMilestones[k] = true
		end
	end

	copy.ClaimedAchievements = {}
	copy.UnlockedAwards = {}
	for k, v in pairs(src.ClaimedAchievements) do
		if v == true then
			copy.ClaimedAchievements[k] = true
			copy.UnlockedAwards[k] = true
		end
	end

	copy.SideStoryProgress = parseSideStoryProgress(src.SideStoryProgress)
	copy.TotalSideChaptersCleared = math.max(copy.TotalSideChaptersCleared, copy.SideStoryProgress.TotalChaptersCleared)
	copy.SideStoryProgress.TotalChaptersCleared = copy.TotalSideChaptersCleared
	local okSide, sideJson = pcall(function()
		return HttpService:JSONEncode(copy.SideStoryProgress)
	end)
	copy.SideStoryArcsJson = if okSide then sideJson else "{}"

	copy.AlienCores = math.max(0, math.floor(tonumber(src.AlienCores) or 0))
	local copyBonusSteps = math.clamp(
		math.max(
			math.max(0, math.floor(tonumber(src.ShieldCoreLevel) or 0)),
			math.max(0, math.floor(tonumber(src.DefenderShieldLevel) or 1) - 1)
		),
		0,
		19
	)
	copy.ShieldCoreLevel = copyBonusSteps
	copy.DefenderShieldLevel = copyBonusSteps + 1

	return copy
end

-- Converts all sets, upgrades, loadouts, and world coordinates into 100% pure JSON-safe DataStore tables
-- (verified through sanitizeForDataStoreValue so zero raw Vector3/Color3/Instance/sparse-dict can EVER enter DataStore!).
local function serializeForDataStore(src: PlayerProfile): { [string]: any }
	local paintsArr: { number } = {}
	for idx, ok in pairs(src.UnlockedPaints) do
		if ok == true and type(idx) == "number" then
			table.insert(paintsArr, math.floor(idx))
		end
	end
	table.sort(paintsArr)

	local rimsArr: { number } = {}
	for idx, ok in pairs(src.UnlockedRims) do
		if ok == true and type(idx) == "number" then
			table.insert(rimsArr, math.floor(idx))
		end
	end
	table.sort(rimsArr)

	local underglowsArr: { number } = {}
	for idx, ok in pairs(src.UnlockedUnderglows) do
		if ok == true and type(idx) == "number" then
			table.insert(underglowsArr, math.floor(idx))
		end
	end
	table.sort(underglowsArr)

	local gadgetsArr: { string } = {}
	for _, gid in ipairs(CANONICAL_GADGET_IDS) do
		if src.UnlockedGadgets[gid] == true then
			table.insert(gadgetsArr, gid)
		end
	end
	for gid, ok in pairs(src.UnlockedGadgets) do
		if ok == true and type(gid) == "string" and not table.find(gadgetsArr, gid) then
			local resolved = resolveGadgetId(gid)
			if resolved and not table.find(gadgetsArr, resolved) then
				table.insert(gadgetsArr, resolved)
			end
		end
	end

	local vehiclesMap: { [string]: boolean } = {}
	for k, ok in pairs(src.UnlockedVehicles) do
		if ok == true then
			local canonical = resolveAnyVehicleId(k)
			if canonical then
				vehiclesMap[canonical] = true
			end
		end
	end
	if type(src.OwnedVehicles) == "table" then
		for k, ok in pairs(src.OwnedVehicles) do
			if ok == true then
				local canonical = resolveAnyVehicleId(k)
				if canonical then
					vehiclesMap[canonical] = true
				end
			end
		end
	end
	vehiclesMap.Compact = true

	local bountyLvl = clampUpgrade(src.Upgrades.BountyMagnet)
	local serializedUpgrades: { [string]: number } = {
		Engine = clampUpgrade(src.Upgrades.Engine),
		Turbo = clampUpgrade(src.Upgrades.Turbo),
		Armor = clampUpgrade(src.Upgrades.Armor),
		Plow = clampUpgrade(src.Upgrades.Plow),
		Nitro = clampUpgrade(src.Upgrades.Nitro),
		Tires = clampUpgrade(src.Upgrades.Tires),
		BountyMagnet = bountyLvl,
		Rollcage = clampUpgrade(src.Upgrades.Rollcage),
		ExoShield = clampUpgrade(src.Upgrades.ExoShield),
		WeaponOverclock = clampUpgrade(src.Upgrades.WeaponOverclock),
		RoofTurretCore = clampUpgrade(src.Upgrades.RoofTurretCore),
		CoreExtractor = clampUpgrade(src.Upgrades.CoreExtractor),
		VestPlating = clampUpgrade(src.Upgrades.VestPlating),
		DashThrusters = clampUpgrade(src.Upgrades.DashThrusters),
		WeakpointOptics = clampUpgrade(src.Upgrades.WeakpointOptics),
		ReloadServos = clampUpgrade(src.Upgrades.ReloadServos),
		CashMagnet = bountyLvl,
		Magnet = bountyLvl,
	}
	for _, trackId in ipairs(CANONICAL_UPGRADE_TRACKS) do
		if trackId ~= "BountyMagnet" then
			serializedUpgrades[trackId] = clampUpgrade((src.Upgrades :: any)[trackId])
		end
	end

	local sanitizedSideStories = parseSideStoryProgress(src.SideStoryProgress)
	local totalSideChapters = math.max(
		math.max(0, math.floor(tonumber(src.TotalSideChaptersCleared) or 0)),
		sanitizedSideStories.TotalChaptersCleared
	)
	sanitizedSideStories.TotalChaptersCleared = totalSideChapters
	local okSideJson, sideStoryJson = pcall(function()
		return HttpService:JSONEncode(sanitizedSideStories)
	end)

	local totalSmashed = math.max(
		0,
		math.floor(tonumber(src.TotalDestructions) or 0),
		math.floor(tonumber(src.TotalSmashed) or 0)
	)
	local wavesCleared = math.max(
		0,
		math.floor(tonumber(src.TotalWavesCleared) or 0),
		math.floor(tonumber(src.AlienWavesCleared) or 0),
		math.floor(tonumber(src.MissionsCompleted) or 0)
	)
	local equippedActive = sanitizeEquippedGadget(src.EquippedActiveGadget, "Active", src.UnlockedGadgets)
	local equippedPassive = sanitizeEquippedGadget(src.EquippedPassiveGadget, "Passive", src.UnlockedGadgets)
	local equippedAnyGadget = if equippedActive ~= "" then equippedActive else equippedPassive

	local ownedWeapons = parseOwnedWeapons(src.OwnedWeapons)
	local ownedVests = parseOwnedArmorVests(src.OwnedArmorVests)
	local claimedMilestones = parseStringBoolMap(src.ClaimedLevelMilestones)
	local claimedAwards = parseStringBoolMap(src.ClaimedAchievements)
	local savedPos = parseSavedWorldPos(src.SavedWorldPos)

	local vehicleCustoms = parseVehicleCustomizations(src.VehicleCustomizations)
	vehicleCustoms[src.EquippedVehicle] = {
		Paint = src.VehiclePaintIndex,
		Finish = src.VehicleFinish,
		Rims = src.VehicleRimIndex,
		Underglow = src.VehicleUnderglowIndex,
	}

	local baseTier = GameConfig.GetVehicleSmashTier(src.EquippedVehicle)
	local smashPowerTier = GameConfig.ComputeSmashPowerTier(baseTier, math.max(1, serializedUpgrades.Plow))

	local rawPayload: { [string]: any } = {
		SchemaVersion = SCHEMA_VERSION,
		Cash = math.max(0, math.floor(tonumber(src.Cash) or 0)),
		HighScore = math.max(0, math.floor(tonumber(src.HighScore) or 0)),
		ChaosScore = math.max(0, math.floor(tonumber(src.ChaosScore) or 0)),
		MaxCombo = math.max(0, math.floor(tonumber(src.MaxCombo) or 0)),
		TotalDestructions = totalSmashed,
		TotalSmashed = totalSmashed,
		CopTakedowns = math.max(0, math.floor(tonumber(src.CopTakedowns) or 0)),
		MissionsCompleted = math.max(0, math.floor(tonumber(src.MissionsCompleted) or 0)),
		MainMissionIndex = math.clamp(math.floor(tonumber(src.MainMissionIndex) or 1), 1, MAX_CAMPAIGN_WAVES),
		ChampionshipsCompleted = math.max(0, math.floor(tonumber(src.ChampionshipsCompleted) or 0)),
		TotalAliensDefeated = math.max(0, math.floor(tonumber(src.TotalAliensDefeated) or 0)),
		TotalBossesDefeated = math.max(0, math.floor(tonumber(src.TotalBossesDefeated) or 0)),
		TotalCitizensSaved = math.max(0, math.floor(tonumber(src.TotalCitizensSaved) or 0)),
		TotalWavesCleared = wavesCleared,
		AlienWavesCleared = wavesCleared,
		AlienWaveNumber = math.max(1, math.floor(tonumber(src.AlienWaveNumber) or 1)),
		MissionNumber = math.clamp(math.floor(tonumber(src.MissionNumber) or 1), 1, MAX_CAMPAIGN_WAVES),
		MissionStep = math.clamp(math.floor(tonumber(src.MissionStep) or 1), 1, 3),
		StoryChapterNumber = math.clamp(math.floor(tonumber(src.StoryChapterNumber) or 1), 1, MAX_CAMPAIGN_WAVES),
		StoryLiberatedCount = math.max(0, math.floor(tonumber(src.StoryLiberatedCount) or 0)),
		TotalSideChaptersCleared = totalSideChapters,
		Level = math.clamp(math.floor(tonumber(src.Level) or 1), 1, MAX_PLAYER_LEVEL),
		XP = math.max(0, math.floor(tonumber(src.XP) or 0)),
		TotalXP = math.max(0, math.floor(tonumber(src.TotalXP) or 0)),
		Rebirths = math.max(0, math.floor(tonumber(src.Rebirths) or 0)),
		BestVestTier = computeBestOwnedVestTier(ownedVests, src.EquippedArmorVest, src.BestVestTier),
		EquippedVehicle = src.EquippedVehicle,
		UnlockedVehicles = vehiclesMap,
		OwnedVehicles = vehiclesMap,
		SmashPowerTier = smashPowerTier,
		Upgrades = serializedUpgrades,
		UnlockedGadgets = gadgetsArr,
		OwnedGadgets = gadgetsArr,
		EquippedActiveGadget = equippedActive,
		EquippedPassiveGadget = equippedPassive,
		EquippedGadget = equippedAnyGadget,
		VehiclePaintIndex = src.VehiclePaintIndex,
		SelectedPaint = src.VehiclePaintIndex,
		UnlockedPaints = paintsArr,
		VehicleFinish = src.VehicleFinish,
		UnlockedFinishes = parseFinishSet(src.UnlockedFinishes),
		VehicleRimIndex = src.VehicleRimIndex,
		UnlockedRims = rimsArr,
		VehicleUnderglowIndex = src.VehicleUnderglowIndex,
		UnlockedUnderglows = underglowsArr,
		VehicleCustomizations = vehicleCustoms,
		UnlockedAvatarItems = parseStringBoolMap(src.UnlockedAvatarItems),
		AvatarLoadout = parseAvatarLoadout(src.AvatarLoadout),
		AvatarOutfit = tostring(src.AvatarOutfit or (src.AvatarLoadout and src.AvatarLoadout.Outfit) or ""),
		HasCustomizedCharacter = src.HasCustomizedCharacter == true,
		OwnedPasses = parseStringBoolMap(src.OwnedPasses),
		ShowCreatorOnStartup = src.ShowCreatorOnStartup == true,
		TutorialComplete = src.TutorialComplete == true,
		HasSeenOpeningStory = src.HasSeenOpeningStory == true,
		IntroCinemaSeenVersion = math.max(0, math.floor(tonumber(src.IntroCinemaSeenVersion) or 0)),
		EquippedWeapon = src.EquippedWeapon,
		OwnedWeapons = ownedWeapons,
		EquippedArmorVest = src.EquippedArmorVest,
		OwnedArmorVests = ownedVests,
		ClaimedLevelMilestones = claimedMilestones,
		ClaimedLevelCrates = claimedMilestones,
		ClaimedMilestones = claimedMilestones,
		ClaimedAchievements = claimedAwards,
		UnlockedAwards = claimedAwards,
		SideStoryProgress = sanitizedSideStories,
		SideStoryArcsJson = if okSideJson then sideStoryJson else "{}",
		SavedWorldPos = savedPos,
		LastDistrictId = tostring(src.LastDistrictId or ""),
		LastSafeShelterId = tostring(src.LastSafeShelterId or ""),
		AlienCores = math.max(0, math.floor(tonumber(src.AlienCores) or 0)),
		DefenderShieldLevel = math.clamp(math.floor(tonumber(src.DefenderShieldLevel) or 1), 1, 20),
		ShieldCoreLevel = math.clamp(math.floor(tonumber(src.ShieldCoreLevel) or 0), 0, 19),
		FeedbackRewardClaimed = src.FeedbackRewardClaimed == true,
		CoachV15Completed = src.CoachV15Completed == true,
		DailyRewardDay = math.clamp(math.floor(tonumber(src.DailyRewardDay) or 1), 1, 7),
		FreeGiftClaimed = src.FreeGiftClaimed == true,
		OwnedSupplyBoxes = math.max(0, math.floor(tonumber(src.OwnedSupplyBoxes) or 0)),
		LastSaved = roundFinite(src.LastSaved or os.time(), 0),
	}

	local sanitized = sanitizeForDataStoreValue(rawPayload, 0)
	return if type(sanitized) == "table" then (sanitized :: { [string]: any }) else {}
end

--------------------------------------------------------------------------------
-- Attribute & Leaderstats Synchronization
--------------------------------------------------------------------------------
local function ensureLeaderstats(player: Player): Folder
	local ls = player:FindFirstChild("leaderstats")
	if not (ls and ls:IsA("Folder")) then
		ls = Instance.new("Folder")
		ls.Name = "leaderstats"
		ls.Parent = player
	end

	local function ensureIntValue(name: string, defaultVal: number): IntValue
		local v = ls:FindFirstChild(name)
		if v and v:IsA("IntValue") then
			return v
		end
		local iv = Instance.new("IntValue")
		iv.Name = name
		iv.Value = defaultVal
		iv.Parent = ls
		return iv
	end

	ensureIntValue("Cash", STARTING_CASH)
	ensureIntValue("Level", 1)
	ensureIntValue("ChaosScore", 0)
	ensureIntValue("MaxCombo", 0)
	ensureIntValue("HeatLevel", 0)
	return ls
end

local function applyProfileToPlayer(player: Player, profile: PlayerProfile, markDataLoaded: boolean?)
	isApplyingProfileToPlayer[player.UserId] = true

	local ls = ensureLeaderstats(player)
	local cashVal = ls:FindFirstChild("Cash") :: IntValue?
	local levelVal = ls:FindFirstChild("Level") :: IntValue?
	local chaosVal = ls:FindFirstChild("ChaosScore") :: IntValue?
	local maxComboVal = ls:FindFirstChild("MaxCombo") :: IntValue?

	if cashVal then
		cashVal.Value = profile.Cash
	end
	if levelVal then
		levelVal.Value = profile.Level
	end
	if chaosVal then
		chaosVal.Value = profile.ChaosScore
	end
	if maxComboVal then
		maxComboVal.Value = profile.MaxCombo
	end

	-- 1. Core Economy, Ranks, Rebirths & Lifetime Stats Attributes
	local totalSmashed = math.max(0, profile.TotalDestructions, profile.TotalSmashed)
	profile.TotalDestructions = totalSmashed
	profile.TotalSmashed = totalSmashed
	local wavesCleared = math.max(0, profile.TotalWavesCleared, profile.AlienWavesCleared, profile.MissionsCompleted)
	profile.TotalWavesCleared = wavesCleared
	profile.AlienWavesCleared = wavesCleared

	player:SetAttribute("Cash", profile.Cash)
	player:SetAttribute("ChaosScore", profile.ChaosScore)
	player:SetAttribute("HighScore", profile.HighScore)
	player:SetAttribute("MaxCombo", profile.MaxCombo)
	player:SetAttribute("TotalDestructions", totalSmashed)
	player:SetAttribute("TotalSmashed", totalSmashed)
	player:SetAttribute("CopTakedowns", profile.CopTakedowns)
	player:SetAttribute("MissionsCompleted", profile.MissionsCompleted)
	player:SetAttribute("MainMissionIndex", profile.MainMissionIndex)
	player:SetAttribute("ChampionshipsCompleted", profile.ChampionshipsCompleted)
	player:SetAttribute("TotalAliensDefeated", profile.TotalAliensDefeated)
	player:SetAttribute("TotalBossesDefeated", profile.TotalBossesDefeated)
	player:SetAttribute("TotalCitizensSaved", profile.TotalCitizensSaved)
	player:SetAttribute("TotalWavesCleared", wavesCleared)
	player:SetAttribute("AlienWavesCleared", wavesCleared)
	player:SetAttribute("TotalSideChaptersCleared", profile.TotalSideChaptersCleared)
	player:SetAttribute("Level", profile.Level)
	player:SetAttribute("XP", profile.XP)
	player:SetAttribute("TotalXP", profile.TotalXP)
	player:SetAttribute("Rebirths", profile.Rebirths)
	player:SetAttribute("RebirthCount", profile.Rebirths)
	if profile.Rebirths > 0 then
		player:SetAttribute("RebirthMultiplier", 1 + profile.Rebirths * 0.5)
	end

	-- Restore saved GamePass / DevProduct entitlements on player attributes
	if type(profile.OwnedPasses) == "table" then
		for passKey, isOwned in pairs(profile.OwnedPasses) do
			if isOwned == true and type(passKey) == "string" and passKey ~= "" then
				player:SetAttribute(passKey, true)
				player:SetAttribute("Pass_" .. passKey, true)
			end
		end
	end

	-- 2. Garage & All 24 Vehicle Roster Attributes
	local canonicalEquipped = normalizeAnyVehicleId(profile.EquippedVehicle)
	if not profile.UnlockedVehicles[canonicalEquipped] then
		canonicalEquipped = "Compact"
	end
	profile.EquippedVehicle = canonicalEquipped
	profile.OwnedVehicles = {}
	for vid, ok in pairs(profile.UnlockedVehicles) do
		if ok then
			profile.OwnedVehicles[vid] = true
		end
	end
	profile.OwnedVehicles.Compact = true

	local unlockedVehiclesJson = getUnlockedListJson(profile.UnlockedVehicles)
	player:SetAttribute("EquippedVehicle", canonicalEquipped)
	player:SetAttribute("SelectedVehicle", canonicalEquipped)
	player:SetAttribute("UnlockedVehicles", unlockedVehiclesJson)
	player:SetAttribute("UnlockedVehiclesJson", unlockedVehiclesJson)
	player:SetAttribute("OwnedVehicles", unlockedVehiclesJson)
	player:SetAttribute("OwnedVehiclesJson", unlockedVehiclesJson)

	for _, vehicleId in ipairs(CANONICAL_VEHICLE_IDS) do
		local isUnlocked = profile.UnlockedVehicles[vehicleId] == true
		player:SetAttribute("Unlocked_" .. vehicleId, isUnlocked)
		player:SetAttribute("Owned_" .. vehicleId, isUnlocked)
	end
	for aliasKey, targetCanonical in pairs(LEGACY_VEHICLE_ATTR_ALIASES) do
		player:SetAttribute("Unlocked_" .. aliasKey, profile.UnlockedVehicles[targetCanonical] == true)
	end

	-- Seed immediate Top-Center Next-Car Progress Toy attributes on Frame 0
	do
		local nextVeh = GameConfig.GetNextUnlockVehicle(function(id: string): boolean
			return profile.UnlockedVehicles[id] == true
		end)
		if nextVeh then
			local canAfford = profile.Cash >= nextVeh.Price
			local prog = if canAfford then 1.0 else math.clamp(profile.Cash / math.max(1, nextVeh.Price), 0, 1)
			local roundedProg = tonumber(string.format("%.3f", prog)) or prog
			player:SetAttribute("AllVehiclesUnlocked", false)
			player:SetAttribute("NextUnlockVehicleId", nextVeh.Id)
			player:SetAttribute("NextUnlockVehicleName", nextVeh.DisplayName)
			player:SetAttribute("NextUnlockVehicleCost", nextVeh.Price)
			player:SetAttribute("NextUnlockVehicleTier", nextVeh.SmashTier)
			player:SetAttribute("NextUnlockTierColor", GameConfig.GetSmashTierColor(nextVeh.SmashTier))
			player:SetAttribute("NextUnlockProgress", roundedProg)
			player:SetAttribute("NextUnlockProgressRatio", roundedProg)
			player:SetAttribute("CanAffordNextVehicle", canAfford)
		else
			local topEntry = GameConfig.VehicleLadder[#GameConfig.VehicleLadder]
			if topEntry then
				player:SetAttribute("AllVehiclesUnlocked", true)
				player:SetAttribute("NextUnlockVehicleId", topEntry.Id)
				player:SetAttribute("NextUnlockVehicleName", topEntry.DisplayName)
				player:SetAttribute("NextUnlockVehicleCost", topEntry.Price)
				player:SetAttribute("NextUnlockVehicleTier", topEntry.SmashTier)
				player:SetAttribute("NextUnlockTierColor", GameConfig.GetSmashTierColor(topEntry.SmashTier))
				player:SetAttribute("NextUnlockProgress", 1.0)
				player:SetAttribute("NextUnlockProgressRatio", 1.0)
				player:SetAttribute("CanAffordNextVehicle", false)
			end
		end
	end

	-- 3. All 16 Upgrade Tracks x 30 Levels (1..30 synced to BOTH Upgrade_<Track> and <Track>Level!)
	local bountyLvl = clampUpgrade(profile.Upgrades.BountyMagnet)
	profile.Upgrades.BountyMagnet = bountyLvl
	profile.Upgrades.CashMagnet = bountyLvl
	profile.Upgrades.Magnet = bountyLvl

	for _, trackId in ipairs(CANONICAL_UPGRADE_TRACKS) do
		local lvl = clampUpgrade((profile.Upgrades :: any)[trackId])
		;(profile.Upgrades :: any)[trackId] = lvl
		player:SetAttribute("Upgrade_" .. trackId, lvl)
		player:SetAttribute(trackId .. "Level", lvl)
	end

	-- Backward-compatible CashMagnet / Magnet attribute aliases
	player:SetAttribute("Upgrade_CashMagnet", bountyLvl)
	player:SetAttribute("CashMagnetLevel", bountyLvl)
	player:SetAttribute("Upgrade_Magnet", bountyLvl)
	player:SetAttribute("MagnetLevel", bountyLvl)

	local baseTier = GameConfig.GetVehicleSmashTier(canonicalEquipped)
	local effectivePlowLvl = math.max(1, profile.Upgrades.Plow)
	local smashPowerTier = GameConfig.ComputeSmashPowerTier(baseTier, effectivePlowLvl)
	local plowDamageMult = GameConfig.ComputePlowDamageMultiplier(effectivePlowLvl)
	profile.SmashPowerTier = smashPowerTier
	player:SetAttribute("SmashPowerTier", smashPowerTier)
	player:SetAttribute("SmashTierColor", GameConfig.GetSmashTierColor(smashPowerTier))
	player:SetAttribute("PlowDamageMultiplier", plowDamageMult)

	-- 4. All 6 Demolition Gadgets (UnlockedGadgets / OwnedGadgets + Equipped Active, Passive & EquippedGadget)
	profile.EquippedActiveGadget = sanitizeEquippedGadget(profile.EquippedActiveGadget, "Active", profile.UnlockedGadgets)
	profile.EquippedPassiveGadget = sanitizeEquippedGadget(profile.EquippedPassiveGadget, "Passive", profile.UnlockedGadgets)
	profile.EquippedGadget = if profile.EquippedActiveGadget ~= "" then profile.EquippedActiveGadget else profile.EquippedPassiveGadget
	profile.OwnedGadgets = {}
	for gid, ok in pairs(profile.UnlockedGadgets) do
		if ok then
			profile.OwnedGadgets[gid] = true
		end
	end

	local gadgetsJson = encodeStringSetJson(profile.UnlockedGadgets, CANONICAL_GADGET_IDS)
	player:SetAttribute("UnlockedGadgets", gadgetsJson)
	player:SetAttribute("UnlockedGadgetsJson", gadgetsJson)
	player:SetAttribute("OwnedGadgets", gadgetsJson)
	player:SetAttribute("OwnedGadgetsJson", gadgetsJson)
	player:SetAttribute("EquippedActiveGadget", profile.EquippedActiveGadget)
	player:SetAttribute("ActiveGadget", profile.EquippedActiveGadget)
	player:SetAttribute("EquippedPassiveGadget", profile.EquippedPassiveGadget)
	player:SetAttribute("EquippedPassiveMod", profile.EquippedPassiveGadget)
	player:SetAttribute("PassiveGadget", profile.EquippedPassiveGadget)
	player:SetAttribute("EquippedGadget", profile.EquippedGadget)
	for _, gid in ipairs(CANONICAL_GADGET_IDS) do
		player:SetAttribute("UnlockedGadget_" .. gid, profile.UnlockedGadgets[gid] == true)
	end

	-- 5. Expanded Car Customization Attributes (16 Paints, 4 Finishes, 6 Rims, 0..5 Underglows + Per-Vehicle Customizations)
	profile.UnlockedPaints[1] = true
	profile.UnlockedPaints[2] = true
	profile.UnlockedPaints[3] = true
	local paintOpt = GameConfig.GetPaint(profile.VehiclePaintIndex)
	local paintsJson = encodeNumberSetJson(profile.UnlockedPaints)
	local finishesJson = encodeStringSetJson(profile.UnlockedFinishes, ORDERED_FINISH_IDS)
	local rimsJson = encodeNumberSetJson(profile.UnlockedRims)
	local underglowsJson = encodeNumberSetJson(profile.UnlockedUnderglows)

	player:SetAttribute("VehiclePaintIndex", paintOpt.Index)
	player:SetAttribute("SelectedPaint", paintOpt.Index)
	player:SetAttribute("VehiclePaintColor", paintOpt.Color)
	player:SetAttribute("SelectedPaintColor", paintOpt.Color)
	player:SetAttribute("UnlockedPaints", paintsJson)
	player:SetAttribute("UnlockedPaintsJson", paintsJson)

	player:SetAttribute("VehicleFinish", profile.VehicleFinish)
	player:SetAttribute("UnlockedFinishes", finishesJson)
	player:SetAttribute("UnlockedFinishesJson", finishesJson)
	for _, fid in ipairs(ORDERED_FINISH_IDS) do
		if profile.UnlockedFinishes[fid] == true then
			player:SetAttribute("UnlockedFinish_" .. fid, true)
		end
	end

	player:SetAttribute("VehicleRimIndex", profile.VehicleRimIndex)
	player:SetAttribute("UnlockedRims", rimsJson)
	player:SetAttribute("UnlockedRimsJson", rimsJson)

	player:SetAttribute("VehicleUnderglowIndex", profile.VehicleUnderglowIndex)
	player:SetAttribute("UnlockedUnderglows", underglowsJson)
	player:SetAttribute("UnlockedUnderglowsJson", underglowsJson)

	profile.VehicleCustomizations = parseVehicleCustomizations(profile.VehicleCustomizations)
	profile.VehicleCustomizations[canonicalEquipped] = {
		Paint = paintOpt.Index,
		Finish = profile.VehicleFinish,
		Rims = profile.VehicleRimIndex,
		Underglow = profile.VehicleUnderglowIndex,
	}
	local okVehCust, vehCustJson = pcall(function()
		return HttpService:JSONEncode(profile.VehicleCustomizations)
	end)
	player:SetAttribute("VehicleCustomizationsJson", if okVehCust then vehCustJson else "{}")

	-- 6. Wardrobe, Outfit & Returning Player / Onboarding Attributes
	profile.AvatarOutfit = tostring(profile.AvatarLoadout.Outfit or profile.AvatarOutfit or "")
	local okLoadout, avatarLoadoutJson = pcall(function()
		return HttpService:JSONEncode(profile.AvatarLoadout)
	end)
	local okUnlockedAv, avatarUnlockedJson = pcall(function()
		return HttpService:JSONEncode(profile.UnlockedAvatarItems)
	end)
	player:SetAttribute("AvatarLoadoutJson", if okLoadout then avatarLoadoutJson else "{}")
	player:SetAttribute("UnlockedAvatarItemsJson", if okUnlockedAv then avatarUnlockedJson else "{}")
	player:SetAttribute("AvatarOutfit", profile.AvatarOutfit)
	if profile.HasCustomizedCharacter then
		player:SetAttribute("HasCustomizedCharacter", true)
		if AvatarCatalog and type(AvatarCatalog.ComputePerks) == "function" then
			local okPerks, perks = pcall(AvatarCatalog.ComputePerks, profile.AvatarLoadout)
			if okPerks and type(perks) == "table" then
				if tonumber(perks.CashMult) then
					player:SetAttribute("AvatarPerkCashMult", perks.CashMult)
				end
				if tonumber(perks.XPMult) then
					player:SetAttribute("AvatarPerkXPMult", perks.XPMult)
				end
				if tonumber(perks.SprintMult) then
					player:SetAttribute("AvatarPerkSprintMult", perks.SprintMult)
				end
			end
		end
	end
	player:SetAttribute("ShowCreatorOnStartup", profile.ShowCreatorOnStartup == true)

	-- 7. All 24 Weapons, Alien Cores & Shield Attributes
	profile.OwnedWeapons = parseOwnedWeapons(profile.OwnedWeapons)
	if player:GetAttribute("VIPOmegaDisruptor") == true
		or player:GetAttribute("Pass_VIPOmegaDisruptor") == true
		or player:GetAttribute("OmegaDisruptorPass") == true
		or player:GetAttribute("Pass_OmegaDisruptorPass") == true
	then
		profile.OwnedWeapons.OmegaDisruptor = true
	end
	if player:GetAttribute("VoidSingularityPass") == true or player:GetAttribute("Pass_VoidSingularityPass") == true then
		profile.OwnedWeapons.VoidSingularityRifle = true
	end
	if player:GetAttribute("SolarAnnihilatorPass") == true or player:GetAttribute("Pass_SolarAnnihilatorPass") == true then
		profile.OwnedWeapons.SolarAnnihilator = true
	end
	local resolvedWeapon = resolveWeaponId(profile.EquippedWeapon) or "StarterBlaster"
	if not profile.OwnedWeapons[resolvedWeapon] then
		resolvedWeapon = "StarterBlaster"
	end
	profile.EquippedWeapon = resolvedWeapon
	profile.AlienCores = math.max(0, math.floor(tonumber(profile.AlienCores) or 0))
	local attrCoreRaw = tonumber(player:GetAttribute("ShieldCoreLevel")) or tonumber(player:GetAttribute("Upgrade_ShieldCore"))
	local profBonusSteps = math.clamp(
		math.max(
			math.max(0, math.floor(tonumber(profile.ShieldCoreLevel) or 0)),
			math.max(0, math.floor(tonumber(profile.DefenderShieldLevel) or 1) - 1),
			if attrCoreRaw ~= nil then math.max(0, math.floor(attrCoreRaw)) else 0
		),
		0,
		19
	)
	profile.ShieldCoreLevel = profBonusSteps
	profile.DefenderShieldLevel = profBonusSteps + 1

	local weaponLevel = getConfiguredWeaponLevel(profile.EquippedWeapon)
	local ownedWeaponsCsv = encodeOwnedWeaponsCSV(profile.OwnedWeapons)
	local ownedWeaponsJson = encodeStringSetJson(profile.OwnedWeapons, CANONICAL_WEAPON_IDS)
	local maxShield = computeDefenderMaxShield(profile.DefenderShieldLevel, profile.ShieldCoreLevel)
	local prevMaxShield = tonumber(player:GetAttribute("DefenderMaxShield"))
	local prevShield = tonumber(player:GetAttribute("DefenderShield"))
	local resolvedShield = maxShield
	if not markDataLoaded and prevShield ~= nil then
		if prevMaxShield ~= nil and maxShield > prevMaxShield then
			resolvedShield = math.clamp(prevShield + (maxShield - prevMaxShield), 0, maxShield)
		else
			resolvedShield = math.clamp(prevShield, 0, maxShield)
		end
	end
	resolvedShield = math.clamp(resolvedShield, 0, maxShield)

	player:SetAttribute("EquippedWeapon", profile.EquippedWeapon)
	player:SetAttribute("WeaponLevel", weaponLevel)
	player:SetAttribute("AlienCores", profile.AlienCores)
	player:SetAttribute("OwnedWeaponsCSV", ownedWeaponsCsv)
	player:SetAttribute("OwnedWeaponsJson", ownedWeaponsJson)
	player:SetAttribute("OwnedWeapons", ownedWeaponsJson)
	for _, wid in ipairs(CANONICAL_WEAPON_IDS) do
		local isOwnedWep = profile.OwnedWeapons[wid] == true
		player:SetAttribute("UnlockedWeapon_" .. wid, isOwnedWep)
		player:SetAttribute("OwnedWeapon_" .. wid, isOwnedWep)
	end
	for wid, isOwnedWep in pairs(profile.OwnedWeapons) do
		if isOwnedWep == true then
			player:SetAttribute("UnlockedWeapon_" .. wid, true)
			player:SetAttribute("OwnedWeapon_" .. wid, true)
		end
	end
	player:SetAttribute("DefenderShieldLevel", profile.DefenderShieldLevel)
	player:SetAttribute("ShieldCoreLevel", profile.ShieldCoreLevel)
	player:SetAttribute("DefenderMaxShield", maxShield)
	player:SetAttribute("DefenderShield", resolvedShield)

	-- 8. All 10 Tactical Armor Vests, Claimed Milestones/Achievements & Side-Story Chronicles
	profile.OwnedArmorVests = parseOwnedArmorVests(profile.OwnedArmorVests)
	if player:GetAttribute("ApexCommanderExo") == true or player:GetAttribute("Pass_ApexCommanderExo") == true then
		profile.OwnedArmorVests.ApexCommanderExo = true
	end
	local resolvedVest = resolveArmorVestId(profile.EquippedArmorVest) or "StarterTacShirt"
	if not profile.OwnedArmorVests[resolvedVest] then
		resolvedVest = "StarterTacShirt"
	end
	profile.EquippedArmorVest = resolvedVest
	profile.BestVestTier = computeBestOwnedVestTier(profile.OwnedArmorVests, profile.EquippedArmorVest, profile.BestVestTier)

	local ownedVestsCsv = encodeOwnedArmorVestsCSV(profile.OwnedArmorVests)
	local ownedVestsJson = encodeStringSetJson(profile.OwnedArmorVests, CANONICAL_ARMOR_VEST_IDS)
	player:SetAttribute("EquippedArmorVest", profile.EquippedArmorVest)
	player:SetAttribute("BestVestTier", profile.BestVestTier)
	player:SetAttribute("OwnedArmorVestsCSV", ownedVestsCsv)
	player:SetAttribute("OwnedArmorVestsJson", ownedVestsJson)
	player:SetAttribute("OwnedArmorVests", ownedVestsJson)
	for _, avid in ipairs(CANONICAL_ARMOR_VEST_IDS) do
		local isOwnedVest = profile.OwnedArmorVests[avid] == true
		player:SetAttribute("OwnedArmorVest_" .. avid, isOwnedVest)
		player:SetAttribute("UnlockedArmorVest_" .. avid, isOwnedVest)
	end
	for avid, isOwnedVest in pairs(profile.OwnedArmorVests) do
		if isOwnedVest == true then
			player:SetAttribute("OwnedArmorVest_" .. avid, true)
			player:SetAttribute("UnlockedArmorVest_" .. avid, true)
		end
	end

	profile.ClaimedLevelMilestones = parseStringBoolMap(profile.ClaimedLevelMilestones)
	profile.ClaimedLevelCrates = profile.ClaimedLevelMilestones
	profile.ClaimedMilestones = profile.ClaimedLevelMilestones
	profile.ClaimedAchievements = parseStringBoolMap(profile.ClaimedAchievements)
	profile.UnlockedAwards = profile.ClaimedAchievements
	local claimedMilesJson = encodeStringSetJson(profile.ClaimedLevelMilestones, nil)
	local claimedAwardsJson = encodeStringSetJson(profile.ClaimedAchievements, nil)
	player:SetAttribute("ClaimedLevelMilestonesJson", claimedMilesJson)
	player:SetAttribute("ClaimedLevelCratesJson", claimedMilesJson)
	player:SetAttribute("ClaimedMilestonesJson", claimedMilesJson)
	player:SetAttribute("ClaimedAchievementsJson", claimedAwardsJson)
	player:SetAttribute("UnlockedAwardsJson", claimedAwardsJson)

	profile.SideStoryProgress = parseSideStoryProgress(profile.SideStoryProgress)
	profile.TotalSideChaptersCleared = math.max(profile.TotalSideChaptersCleared, profile.SideStoryProgress.TotalChaptersCleared)
	profile.SideStoryProgress.TotalChaptersCleared = profile.TotalSideChaptersCleared
	player:SetAttribute("TotalSideChaptersCleared", profile.TotalSideChaptersCleared)
	player:SetAttribute("ActiveSideStoryArc", profile.SideStoryProgress.ActiveArcId)
	local okSideJson, sideStoryJson = pcall(function()
		return HttpService:JSONEncode(profile.SideStoryProgress)
	end)
	local safeSideJson = if okSideJson then sideStoryJson else "{}"
	profile.SideStoryArcsJson = safeSideJson
	player:SetAttribute("SideStoryProgressJson", safeSideJson)
	player:SetAttribute("SideStoryArcsJson", safeSideJson)
	for arcId, done in pairs(profile.SideStoryProgress.CompletedArcs) do
		if done == true then
			player:SetAttribute("StoryArcCompleted_" .. arcId, true)
			player:SetAttribute("CompletedStoryArc_" .. arcId, true)
			player:SetAttribute("SideStoryCompleted_" .. arcId, true)
		end
	end

	-- 9. Campaign Wave, Mission, Returning Player Detection & Exact World Position Restoration
	-- Buying starter upgrades/weapons in the Hangar on Wave 1 must NEVER skip Wave 1 or mark TutorialComplete prematurely!
	local hasCampaignWaveProgress = ((tonumber(profile.AlienWaveNumber) or 1) > 1)
		or ((tonumber(profile.MissionNumber) or 1) > 1)
		or ((tonumber(profile.MissionsCompleted) or 0) > 0)
		or ((tonumber(profile.AlienWavesCleared) or 0) > 0)
		or ((tonumber(profile.ChampionshipsCompleted) or 0) > 0)
		or ((tonumber(profile.Rebirths) or 0) > 0)
		or (profile.SavedWorldPos ~= nil)
	if hasCampaignWaveProgress then
		profile.TutorialComplete = true
		profile.HasSeenOpeningStory = true
		if (tonumber(profile.IntroCinemaSeenVersion) or 0) <= 0 then
			profile.IntroCinemaSeenVersion = 18
		end
	end

	local clampedMission = math.clamp(math.floor(tonumber(profile.MissionNumber) or 1), 1, MAX_CAMPAIGN_WAVES)
	local resolvedWave = math.max(1, math.floor(tonumber(profile.AlienWaveNumber) or clampedMission))
	local resolvedStep = math.clamp(math.floor(tonumber(profile.MissionStep) or 1), 1, 3)
	local resolvedChapter = math.clamp(math.floor(tonumber(profile.StoryChapterNumber) or clampedMission), 1, MAX_CAMPAIGN_WAVES)
	local resolvedLiberated = math.max(
		0,
		math.floor(tonumber(profile.StoryLiberatedCount) or 0),
		if profile.ChampionshipsCompleted > 0 then MAX_CAMPAIGN_WAVES else math.clamp(clampedMission - 1, 0, MAX_CAMPAIGN_WAVES)
	)
	profile.MissionNumber = clampedMission
	profile.AlienWaveNumber = resolvedWave
	profile.MissionStep = resolvedStep
	profile.StoryChapterNumber = resolvedChapter
	profile.StoryLiberatedCount = resolvedLiberated

	player:SetAttribute("IntroCinemaSeenVersion", tonumber(profile.IntroCinemaSeenVersion) or 0)
	if hasCampaignWaveProgress then
		player:SetAttribute("HasSavedProgress", true)
		player:SetAttribute("HasSeenOpeningStory", true)
		player:SetAttribute("TutorialComplete", true)
		player:SetAttribute("TutorialCompleted", true)
		player:SetAttribute("SavedAlienWaveNumber", resolvedWave)
		player:SetAttribute("AlienWaveNumber", resolvedWave)
		player:SetAttribute("SavedMissionNumber", clampedMission)
		player:SetAttribute("MissionNumber", clampedMission)
		player:SetAttribute("SavedMissionStep", resolvedStep)
		if markDataLoaded or player:GetAttribute("MissionStep") == nil then
			player:SetAttribute("MissionStep", resolvedStep)
		end
		player:SetAttribute("StoryChapterNumber", resolvedChapter)
		player:SetAttribute("StoryLiberatedCount", resolvedLiberated)
	else
		local _ = computeHasSavedProgress
		player:SetAttribute("HasSavedProgress", false)
		player:SetAttribute("HasSeenOpeningStory", profile.HasSeenOpeningStory == true)
		player:SetAttribute("TutorialComplete", profile.TutorialComplete == true)
		player:SetAttribute("TutorialCompleted", profile.TutorialComplete == true)
		if markDataLoaded then
			player:SetAttribute("SavedAlienWaveNumber", 1)
			player:SetAttribute("AlienWaveNumber", 1)
			player:SetAttribute("SavedMissionNumber", 1)
			player:SetAttribute("MissionNumber", 1)
			player:SetAttribute("SavedMissionStep", 1)
			player:SetAttribute("MissionStep", 1)
			player:SetAttribute("StoryChapterNumber", 1)
			player:SetAttribute("StoryLiberatedCount", 0)
		end
	end

	if profile.SavedWorldPos then
		local swp = profile.SavedWorldPos
		player:SetAttribute("SavedResumeWorldPos", Vector3.new(swp.X, swp.Y, swp.Z))
		player:SetAttribute("SavedResumeYaw", swp.Yaw or 0)
	end
	if profile.LastDistrictId ~= "" then
		player:SetAttribute("LastDistrictId", profile.LastDistrictId)
	end
	if profile.LastSafeShelterId ~= "" then
		player:SetAttribute("LastSafeShelterId", profile.LastSafeShelterId)
	end

	-- 10. Cloud v15 Interactive Spotlight Coach, Daily Rewards, Free Gift & Supply Boxes Attributes
	profile.CoachV15Completed = (profile.CoachV15Completed == true)
	profile.DailyRewardDay = math.clamp(math.floor(tonumber(profile.DailyRewardDay) or 1), 1, 7)
	profile.FreeGiftClaimed = (profile.FreeGiftClaimed == true)
	profile.OwnedSupplyBoxes = math.max(0, math.floor(tonumber(profile.OwnedSupplyBoxes) or 0))
	player:SetAttribute("CoachV15Completed", profile.CoachV15Completed)
	player:SetAttribute("DailyRewardDay", profile.DailyRewardDay)
	player:SetAttribute("FreeGiftClaimed", profile.FreeGiftClaimed)
	player:SetAttribute("OwnedSupplyBoxes", profile.OwnedSupplyBoxes)

	if markDataLoaded then
		player:SetAttribute("DataLoaded", true)
	end

	isApplyingProfileToPlayer[player.UserId] = false

	-- Notify client UI
	local snapshot = deepCopyProfile(profile)
	ProfileSyncRemote:FireClient(player, snapshot)
	WalletUpdatedRemote:FireClient(player, profile.Cash, 0, "ProfileLoaded")
end

local BOUNTY_MAGNET_ATTR_NAMES: { [string]: boolean } = {
	Upgrade_BountyMagnet = true,
	BountyMagnetLevel = true,
	Upgrade_CashMagnet = true,
	CashMagnetLevel = true,
	Upgrade_Magnet = true,
	MagnetLevel = true,
}

local function resolveChangedUpgradeAttr(player: Player, currentVal: number, candidateAttrs: { string }, changedAttrName: string?): number
	if changedAttrName then
		for _, attr in ipairs(candidateAttrs) do
			if attr == changedAttrName then
				local direct = player:GetAttribute(changedAttrName)
				if type(direct) == "number" then
					return clampUpgrade(direct)
				end
			end
		end
	end

	for _, attr in ipairs(candidateAttrs) do
		local val = player:GetAttribute(attr)
		if type(val) == "number" then
			local clamped = clampUpgrade(val)
			if clamped ~= currentVal then
				return clamped
			end
		end
	end

	return currentVal
end

-- Captures the player's live deployed Leo's City position & heading into profile.SavedWorldPos
local function harvestLiveWorldPosIntoProfile(player: Player, profile: PlayerProfile): boolean
	if not player.Parent or player:GetAttribute("DataLoaded") ~= true then
		return false
	end
	if player:GetAttribute("InCommandLobby") == true or isAwaitingFirstDeployRestore[player.UserId] == true then
		return false
	end
	local char = player.Character
	if not char then
		return false
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not (hum and hum.Health > 0 and hrp and hrp:IsA("BasePart")) then
		return false
	end

	local pos = hrp.Position
	if not isValidCityWorldCoordinate(pos.X, pos.Y, pos.Z) then
		return false
	end

	local look = hrp.CFrame.LookVector
	local flatMag = math.sqrt(look.X * look.X + look.Z * look.Z)
	local yaw = if flatMag > 0.001 then math.atan2(-look.X, -look.Z) else 0

	local rx = roundFinite(pos.X, 1)
	local ry = roundFinite(pos.Y, 1)
	local rz = roundFinite(pos.Z, 1)
	local ryaw = roundFinite(yaw, 3)

	local prev = profile.SavedWorldPos
	local movedSignificantly = (prev == nil)
		or (math.abs(prev.X - rx) >= 1.5)
		or (math.abs(prev.Y - ry) >= 1.5)
		or (math.abs(prev.Z - rz) >= 1.5)
		or (math.abs((prev.Yaw or 0) - ryaw) >= 0.15)

	profile.SavedWorldPos = {
		X = rx,
		Y = ry,
		Z = rz,
		Yaw = ryaw,
	}

	local districtAttr = player:GetAttribute("LastDistrictId") or player:GetAttribute("CurrentDistrictId")
	local nextDistrictId = if type(districtAttr) == "string" and districtAttr ~= ""
		then districtAttr
		else resolveNearestDistrictId(pos)
	local nextShelterId = resolveNearestSafeShelterId(player, pos, profile.LastSafeShelterId)

	if nextDistrictId ~= "" then
		profile.LastDistrictId = nextDistrictId
	end
	if nextShelterId ~= "" then
		profile.LastSafeShelterId = nextShelterId
	end

	local wasApplying = isApplyingProfileToPlayer[player.UserId] == true
	isApplyingProfileToPlayer[player.UserId] = true
	player:SetAttribute("SavedResumeWorldPos", Vector3.new(pos.X, pos.Y, pos.Z))
	player:SetAttribute("SavedResumeYaw", yaw)
	if profile.LastDistrictId ~= "" and player:GetAttribute("LastDistrictId") ~= profile.LastDistrictId then
		player:SetAttribute("LastDistrictId", profile.LastDistrictId)
	end
	if profile.LastSafeShelterId ~= "" and player:GetAttribute("LastSafeShelterId") ~= profile.LastSafeShelterId then
		player:SetAttribute("LastSafeShelterId", profile.LastSafeShelterId)
	end
	if player:GetAttribute("HasSavedProgress") ~= true then
		player:SetAttribute("HasSavedProgress", true)
	end
	isApplyingProfileToPlayer[player.UserId] = wasApplying

	return movedSignificantly
end

local function captureAttributesIntoProfile(player: Player, profile: PlayerProfile, changedAttrName: string?)
	if player:GetAttribute("DataLoaded") ~= true then
		return
	end

	local cashAttr = player:GetAttribute("Cash")
	if type(cashAttr) == "number" then
		profile.Cash = math.max(0, math.floor(cashAttr))
	end

	local chaosAttr = player:GetAttribute("ChaosScore")
	if type(chaosAttr) == "number" then
		profile.ChaosScore = math.max(0, math.floor(chaosAttr))
		if profile.ChaosScore > profile.HighScore then
			profile.HighScore = profile.ChaosScore
			player:SetAttribute("HighScore", profile.HighScore)
		end
	end

	local highScoreAttr = player:GetAttribute("HighScore")
	if type(highScoreAttr) == "number" and highScoreAttr > profile.HighScore then
		profile.HighScore = math.floor(highScoreAttr)
	end

	local maxComboAttr = player:GetAttribute("MaxCombo")
	if type(maxComboAttr) == "number" and maxComboAttr > profile.MaxCombo then
		profile.MaxCombo = math.floor(maxComboAttr)
	end

	local totalDestAttr = tonumber(player:GetAttribute("TotalDestructions"))
	local totalSmashedAttr = tonumber(player:GetAttribute("TotalSmashed"))
	if totalDestAttr ~= nil or totalSmashedAttr ~= nil then
		local bestSmashed = math.max(
			profile.TotalDestructions,
			profile.TotalSmashed,
			math.floor(totalDestAttr or 0),
			math.floor(totalSmashedAttr or 0)
		)
		profile.TotalDestructions = bestSmashed
		profile.TotalSmashed = bestSmashed
	end

	local copTakedownsAttr = player:GetAttribute("CopTakedowns")
	if type(copTakedownsAttr) == "number" then
		profile.CopTakedowns = math.max(profile.CopTakedowns, math.floor(copTakedownsAttr))
	end

	local rebirthAttr = if changedAttrName == "RebirthCount"
		then tonumber(player:GetAttribute("RebirthCount"))
		elseif changedAttrName == "Rebirths" then tonumber(player:GetAttribute("Rebirths"))
		else (tonumber(player:GetAttribute("Rebirths")) or tonumber(player:GetAttribute("RebirthCount")))
	if rebirthAttr ~= nil then
		profile.Rebirths = math.max(profile.Rebirths, math.floor(rebirthAttr))
	end

	local champAttr = player:GetAttribute("ChampionshipsCompleted")
	if type(champAttr) == "number" then
		profile.ChampionshipsCompleted = math.max(profile.ChampionshipsCompleted, math.floor(champAttr))
	end

	local missionsAttr = player:GetAttribute("MissionsCompleted")
	if type(missionsAttr) == "number" then
		profile.MissionsCompleted = math.max(profile.MissionsCompleted, math.floor(missionsAttr))
	end

	local mainMissionAttr = player:GetAttribute("MainMissionIndex")
	if type(mainMissionAttr) == "number" then
		profile.MainMissionIndex = math.clamp(math.floor(mainMissionAttr), 1, MAX_CAMPAIGN_WAVES)
	end

	local waveNumAttr = tonumber(player:GetAttribute("AlienWaveNumber"))
	local missionNumAttr = tonumber(player:GetAttribute("MissionNumber"))
	local storyChAttr = tonumber(player:GetAttribute("StoryChapterNumber"))
	if changedAttrName == "MissionNumber" and missionNumAttr ~= nil then
		local m = math.clamp(math.floor(missionNumAttr), 1, MAX_CAMPAIGN_WAVES)
		profile.MissionNumber = math.max(profile.MissionNumber, m)
		profile.MainMissionIndex = math.max(profile.MainMissionIndex, m)
		profile.StoryChapterNumber = math.max(profile.StoryChapterNumber, m)
		profile.AlienWaveNumber = math.max(profile.AlienWaveNumber, m)
		if profile.MissionsCompleted < (m - 1) then
			profile.MissionsCompleted = m - 1
		end
	elseif changedAttrName == "AlienWaveNumber" and waveNumAttr ~= nil then
		local w = math.max(1, math.floor(waveNumAttr))
		profile.AlienWaveNumber = math.max(profile.AlienWaveNumber, w)
		local clampedM = math.clamp(w, 1, MAX_CAMPAIGN_WAVES)
		profile.MissionNumber = math.max(profile.MissionNumber, clampedM)
		profile.MainMissionIndex = math.max(profile.MainMissionIndex, clampedM)
		profile.StoryChapterNumber = math.max(profile.StoryChapterNumber, clampedM)
		if profile.MissionsCompleted < (clampedM - 1) then
			profile.MissionsCompleted = clampedM - 1
		end
	else
		if missionNumAttr ~= nil then
			local m = math.clamp(math.floor(missionNumAttr), 1, MAX_CAMPAIGN_WAVES)
			profile.MissionNumber = math.max(profile.MissionNumber, m)
			profile.MainMissionIndex = math.max(profile.MainMissionIndex, m)
			if profile.MissionsCompleted < (m - 1) then
				profile.MissionsCompleted = m - 1
			end
		end
		if waveNumAttr ~= nil then
			local w = math.max(1, math.floor(waveNumAttr))
			profile.AlienWaveNumber = math.max(profile.AlienWaveNumber, w)
			local clampedW = math.clamp(w, 1, MAX_CAMPAIGN_WAVES)
			profile.MissionNumber = math.max(profile.MissionNumber, clampedW)
			profile.MainMissionIndex = math.max(profile.MainMissionIndex, clampedW)
			if profile.MissionsCompleted < (clampedW - 1) then
				profile.MissionsCompleted = clampedW - 1
			end
		end
		if storyChAttr ~= nil then
			profile.StoryChapterNumber = math.clamp(
				math.max(profile.StoryChapterNumber, math.floor(storyChAttr)),
				1,
				MAX_CAMPAIGN_WAVES
			)
		end
	end

	local missionStepAttr = tonumber(player:GetAttribute("MissionStep"))
	if missionStepAttr ~= nil then
		profile.MissionStep = math.clamp(math.floor(missionStepAttr), 1, 3)
	end

	local storyLibAttr = tonumber(player:GetAttribute("StoryLiberatedCount"))
	if storyLibAttr ~= nil then
		profile.StoryLiberatedCount = math.max(profile.StoryLiberatedCount, math.floor(storyLibAttr))
	end
	profile.StoryLiberatedCount = math.max(
		profile.StoryLiberatedCount,
		if profile.ChampionshipsCompleted > 0 then MAX_CAMPAIGN_WAVES else math.clamp(profile.MissionNumber - 1, 0, MAX_CAMPAIGN_WAVES)
	)

	local aliensDefAttr = player:GetAttribute("TotalAliensDefeated")
	if type(aliensDefAttr) == "number" then
		profile.TotalAliensDefeated = math.max(profile.TotalAliensDefeated, math.floor(aliensDefAttr))
	end

	local bossesDefAttr = player:GetAttribute("TotalBossesDefeated")
	if type(bossesDefAttr) == "number" then
		profile.TotalBossesDefeated = math.max(profile.TotalBossesDefeated, math.floor(bossesDefAttr))
	end

	local citizensAttr = player:GetAttribute("TotalCitizensSaved")
	if type(citizensAttr) == "number" then
		profile.TotalCitizensSaved = math.max(profile.TotalCitizensSaved, math.floor(citizensAttr))
	end

	local totalWavesAttr = tonumber(player:GetAttribute("TotalWavesCleared"))
	local alienWavesAttr = tonumber(player:GetAttribute("AlienWavesCleared"))
	local mergedWavesCleared = math.max(
		profile.TotalWavesCleared,
		profile.AlienWavesCleared,
		profile.MissionsCompleted,
		math.floor(totalWavesAttr or 0),
		math.floor(alienWavesAttr or 0)
	)
	profile.TotalWavesCleared = mergedWavesCleared
	profile.AlienWavesCleared = mergedWavesCleared

	local sideChAttr = player:GetAttribute("TotalSideChaptersCleared")
	if type(sideChAttr) == "number" then
		profile.TotalSideChaptersCleared = math.max(profile.TotalSideChaptersCleared, math.floor(sideChAttr))
	end

	local lvlAttr = player:GetAttribute("Level")
	if type(lvlAttr) == "number" then
		profile.Level = math.clamp(math.floor(lvlAttr), 1, MAX_PLAYER_LEVEL)
	end

	local xpAttr = player:GetAttribute("XP")
	if type(xpAttr) == "number" then
		profile.XP = math.max(0, math.floor(xpAttr))
	end

	local totalXpAttr = player:GetAttribute("TotalXP")
	if type(totalXpAttr) == "number" then
		profile.TotalXP = math.max(profile.TotalXP, math.floor(totalXpAttr))
	end

	-- Harvest owned passes / product unlocks
	for _, passKey in ipairs(CANONICAL_PASS_KEYS) do
		if player:GetAttribute(passKey) == true or player:GetAttribute("Pass_" .. passKey) == true then
			profile.OwnedPasses[passKey] = true
		end
	end

	-- All 24 Vehicles
	for _, rawVehJson in ipairs({
		player:GetAttribute("UnlockedVehicles"),
		player:GetAttribute("UnlockedVehiclesJson"),
		player:GetAttribute("OwnedVehicles"),
		player:GetAttribute("OwnedVehiclesJson"),
	}) do
		if type(rawVehJson) == "string" and rawVehJson ~= "" then
			for vid, ok in pairs(decodeUnlockedJson(rawVehJson)) do
				if ok then
					profile.UnlockedVehicles[vid] = true
				end
			end
		end
	end
	for _, vid in ipairs(CANONICAL_VEHICLE_IDS) do
		if player:GetAttribute("Unlocked_" .. vid) == true
			or player:GetAttribute("Owned_" .. vid) == true
			or player:GetAttribute("MilestoneUnlocked_" .. vid) == true
			or player:GetAttribute("StoryUnlocked_" .. vid) == true
		then
			profile.UnlockedVehicles[vid] = true
		end
	end
	profile.UnlockedVehicles.Compact = true
	profile.OwnedVehicles = {}
	for vid, ok in pairs(profile.UnlockedVehicles) do
		if ok then
			profile.OwnedVehicles[vid] = true
		end
	end

	local equippedAttr = if changedAttrName == "SelectedVehicle"
		then player:GetAttribute("SelectedVehicle")
		else (player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle"))
	if type(equippedAttr) == "string" and equippedAttr ~= "" then
		local canonical = normalizeAnyVehicleId(equippedAttr)
		if profile.UnlockedVehicles[canonical] then
			profile.EquippedVehicle = canonical
		end
	end

	-- All 16 Upgrade Tracks (1..30, resolving paired Upgrade_<Track> & <Track>Level cleanly)
	for _, trackId in ipairs(CANONICAL_UPGRADE_TRACKS) do
		if trackId ~= "BountyMagnet" then
			local cur = clampUpgrade((profile.Upgrades :: any)[trackId])
			local resolved = resolveChangedUpgradeAttr(
				player,
				cur,
				{ "Upgrade_" .. trackId, trackId .. "Level" },
				changedAttrName
			)
			;(profile.Upgrades :: any)[trackId] = resolved
		end
	end

	local curBounty = clampUpgrade(profile.Upgrades.BountyMagnet)
	local resolvedBounty = resolveChangedUpgradeAttr(
		player,
		curBounty,
		{
			"Upgrade_BountyMagnet",
			"BountyMagnetLevel",
			"Upgrade_CashMagnet",
			"CashMagnetLevel",
			"Upgrade_Magnet",
			"MagnetLevel",
		},
		changedAttrName
	)
	profile.Upgrades.BountyMagnet = resolvedBounty
	profile.Upgrades.CashMagnet = resolvedBounty
	profile.Upgrades.Magnet = resolvedBounty

	local baseSmashTier = GameConfig.GetVehicleSmashTier(profile.EquippedVehicle)
	profile.SmashPowerTier = GameConfig.ComputeSmashPowerTier(baseSmashTier, math.max(1, profile.Upgrades.Plow))

	-- All 6 Demolition Gadgets
	for _, rawGadJson in ipairs({
		player:GetAttribute("UnlockedGadgets"),
		player:GetAttribute("UnlockedGadgetsJson"),
		player:GetAttribute("OwnedGadgets"),
		player:GetAttribute("OwnedGadgetsJson"),
	}) do
		if type(rawGadJson) == "string" and rawGadJson ~= "" then
			for gid, ok in pairs(parseUnlockedGadgets(rawGadJson)) do
				if ok then
					profile.UnlockedGadgets[gid] = true
				end
			end
		end
	end
	for _, gid in ipairs(CANONICAL_GADGET_IDS) do
		if player:GetAttribute("UnlockedGadget_" .. gid) == true then
			profile.UnlockedGadgets[gid] = true
		end
	end
	profile.OwnedGadgets = {}
	for gid, ok in pairs(profile.UnlockedGadgets) do
		if ok then
			profile.OwnedGadgets[gid] = true
		end
	end

	local activeGadAttr = player:GetAttribute("EquippedActiveGadget")
	if type(activeGadAttr) == "string" then
		profile.EquippedActiveGadget = sanitizeEquippedGadget(activeGadAttr, "Active", profile.UnlockedGadgets)
	end
	local passiveGadAttr = player:GetAttribute("EquippedPassiveGadget")
	if type(passiveGadAttr) == "string" then
		profile.EquippedPassiveGadget = sanitizeEquippedGadget(passiveGadAttr, "Passive", profile.UnlockedGadgets)
	end
	if changedAttrName == "EquippedGadget" then
		local eqGad = player:GetAttribute("EquippedGadget")
		if type(eqGad) == "string" and eqGad ~= "" then
			local asAct = sanitizeEquippedGadget(eqGad, "Active", profile.UnlockedGadgets)
			local asPas = sanitizeEquippedGadget(eqGad, "Passive", profile.UnlockedGadgets)
			if asAct ~= "" then
				profile.EquippedActiveGadget = asAct
			elseif asPas ~= "" then
				profile.EquippedPassiveGadget = asPas
			end
		end
	end
	profile.EquippedGadget = if profile.EquippedActiveGadget ~= "" then profile.EquippedActiveGadget else profile.EquippedPassiveGadget

	-- Car Customization (union both Unlocked* and Unlocked*Json + Per-Vehicle Customizations)
	for _, rawPaints in ipairs({ player:GetAttribute("UnlockedPaints"), player:GetAttribute("UnlockedPaintsJson") }) do
		if type(rawPaints) == "string" and rawPaints ~= "" then
			for k, ok in pairs(parseNumberSet(rawPaints, 1, PAINT_COUNT, { 1, 2, 3 })) do
				if ok then
					profile.UnlockedPaints[k] = true
				end
			end
		end
	end
	local paintAttr = if changedAttrName == "SelectedPaint"
		then player:GetAttribute("SelectedPaint")
		else (player:GetAttribute("VehiclePaintIndex") or player:GetAttribute("SelectedPaint"))
	if type(paintAttr) == "number" then
		local clamped = math.clamp(math.floor(paintAttr), 1, PAINT_COUNT)
		profile.VehiclePaintIndex = clamped
		profile.SelectedPaint = clamped
	end

	for _, rawFinishes in ipairs({ player:GetAttribute("UnlockedFinishes"), player:GetAttribute("UnlockedFinishesJson") }) do
		if type(rawFinishes) == "string" and rawFinishes ~= "" then
			for fid, ok in pairs(parseFinishSet(rawFinishes)) do
				if ok then
					profile.UnlockedFinishes[fid] = true
				end
			end
		end
	end
	for _, fid in ipairs(ORDERED_FINISH_IDS) do
		if player:GetAttribute("UnlockedFinish_" .. fid) == true then
			profile.UnlockedFinishes[fid] = true
		end
	end
	local finishAttr = player:GetAttribute("VehicleFinish")
	if type(finishAttr) == "string" and finishAttr ~= "" then
		profile.VehicleFinish = normalizeFinishId(finishAttr)
	end

	for _, rawRims in ipairs({ player:GetAttribute("UnlockedRims"), player:GetAttribute("UnlockedRimsJson") }) do
		if type(rawRims) == "string" and rawRims ~= "" then
			for k, ok in pairs(parseNumberSet(rawRims, 1, RIM_COUNT, { 1 })) do
				if ok then
					profile.UnlockedRims[k] = true
				end
			end
		end
	end
	local rimAttr = player:GetAttribute("VehicleRimIndex")
	if type(rimAttr) == "number" then
		profile.VehicleRimIndex = math.clamp(math.floor(rimAttr), 1, RIM_COUNT)
	end

	for _, rawGlows in ipairs({ player:GetAttribute("UnlockedUnderglows"), player:GetAttribute("UnlockedUnderglowsJson") }) do
		if type(rawGlows) == "string" and rawGlows ~= "" then
			for k, ok in pairs(parseNumberSet(rawGlows, 0, MAX_UNDERGLOW_INDEX, { 0 })) do
				if ok then
					profile.UnlockedUnderglows[k] = true
				end
			end
		end
	end
	local underglowAttr = player:GetAttribute("VehicleUnderglowIndex")
	if type(underglowAttr) == "number" then
		profile.VehicleUnderglowIndex = math.clamp(math.floor(underglowAttr), 0, MAX_UNDERGLOW_INDEX)
	end

	local vehCustJsonAttr = player:GetAttribute("VehicleCustomizationsJson")
	if type(vehCustJsonAttr) == "string" and vehCustJsonAttr ~= "" then
		for vid, entry in pairs(parseVehicleCustomizations(vehCustJsonAttr)) do
			profile.VehicleCustomizations[vid] = entry
		end
	end
	profile.VehicleCustomizations[profile.EquippedVehicle] = {
		Paint = profile.VehiclePaintIndex,
		Finish = profile.VehicleFinish,
		Rims = profile.VehicleRimIndex,
		Underglow = profile.VehicleUnderglowIndex,
	}

	-- Wardrobe & Outfit (protect saved custom outfits from uncustomized default resets on startup)
	local playerCustomizedAttr = player:GetAttribute("HasCustomizedCharacter")
	local acceptWardrobeOverwrite = (playerCustomizedAttr == true) or (not profile.HasCustomizedCharacter)
	if playerCustomizedAttr == true then
		profile.HasCustomizedCharacter = true
	end
	local unlockedAvJson = player:GetAttribute("UnlockedAvatarItemsJson")
	if type(unlockedAvJson) == "string" and unlockedAvJson ~= "" then
		for itemId, isUnl in pairs(parseAvatarUnlocked(unlockedAvJson)) do
			if isUnl then
				profile.UnlockedAvatarItems[itemId] = true
			end
		end
	end
	if acceptWardrobeOverwrite then
		local loadoutJson = player:GetAttribute("AvatarLoadoutJson")
		if type(loadoutJson) == "string" and loadoutJson ~= "" then
			profile.AvatarLoadout = parseAvatarLoadout(loadoutJson)
		end
		local outfitAttr = player:GetAttribute("AvatarOutfit")
		if changedAttrName == "AvatarOutfit" and type(outfitAttr) == "string" and outfitAttr ~= "" then
			profile.AvatarLoadout.Outfit = outfitAttr
			profile.UnlockedAvatarItems[outfitAttr] = true
			profile.HasCustomizedCharacter = true
		end
		profile.AvatarOutfit = tostring(profile.AvatarLoadout.Outfit or profile.AvatarOutfit or "")
	end

	local showCreatorAttr = player:GetAttribute("ShowCreatorOnStartup")
	if type(showCreatorAttr) == "boolean" then
		profile.ShowCreatorOnStartup = showCreatorAttr
	end
	if player:GetAttribute("TutorialComplete") == true or player:GetAttribute("TutorialCompleted") == true then
		profile.TutorialComplete = true
		profile.HasSeenOpeningStory = true
	end
	if player:GetAttribute("HasSeenOpeningStory") == true then
		profile.HasSeenOpeningStory = true
	end
	local seenIntroAttr = tonumber(player:GetAttribute("IntroCinemaSeenVersion"))
	if seenIntroAttr ~= nil then
		profile.IntroCinemaSeenVersion = math.max(tonumber(profile.IntroCinemaSeenVersion) or 0, math.floor(seenIntroAttr))
		if profile.IntroCinemaSeenVersion > 0 then
			profile.HasSeenOpeningStory = true
		end
	end

	-- All 24 Weapons & Alien Cores
	for _, rawWepSrc in ipairs({
		player:GetAttribute("OwnedWeaponsCSV"),
		player:GetAttribute("OwnedWeaponsJson"),
		player:GetAttribute("OwnedWeapons"),
	}) do
		if type(rawWepSrc) == "string" and rawWepSrc ~= "" then
			for wid, isOwned in pairs(parseOwnedWeapons(rawWepSrc)) do
				if isOwned then
					profile.OwnedWeapons[wid] = true
				end
			end
		end
	end
	for _, wid in ipairs(CANONICAL_WEAPON_IDS) do
		if player:GetAttribute("UnlockedWeapon_" .. wid) == true or player:GetAttribute("OwnedWeapon_" .. wid) == true then
			profile.OwnedWeapons[wid] = true
		end
	end
	if player:GetAttribute("VIPOmegaDisruptor") == true
		or player:GetAttribute("Pass_VIPOmegaDisruptor") == true
		or player:GetAttribute("OmegaDisruptorPass") == true
		or player:GetAttribute("Pass_OmegaDisruptorPass") == true
	then
		profile.OwnedWeapons.OmegaDisruptor = true
	end
	if player:GetAttribute("VoidSingularityPass") == true or player:GetAttribute("Pass_VoidSingularityPass") == true then
		profile.OwnedWeapons.VoidSingularityRifle = true
	end
	if player:GetAttribute("SolarAnnihilatorPass") == true or player:GetAttribute("Pass_SolarAnnihilatorPass") == true then
		profile.OwnedWeapons.SolarAnnihilator = true
	end
	profile.OwnedWeapons.StarterBlaster = true

	local eqWepAttr = player:GetAttribute("EquippedWeapon")
	if type(eqWepAttr) == "string" and eqWepAttr ~= "" then
		local resolvedWep = resolveWeaponId(eqWepAttr)
		if resolvedWep and profile.OwnedWeapons[resolvedWep] == true then
			profile.EquippedWeapon = resolvedWep
		end
	end

	local coresAttr = player:GetAttribute("AlienCores")
	if type(coresAttr) == "number" then
		profile.AlienCores = math.max(0, math.floor(coresAttr))
	end

	if changedAttrName == "ShieldCoreLevel" or changedAttrName == "Upgrade_ShieldCore" then
		local coreVal = tonumber(player:GetAttribute(changedAttrName))
		if coreVal ~= nil then
			local steps = math.clamp(math.max(0, math.floor(coreVal)), 0, 19)
			profile.ShieldCoreLevel = steps
			profile.DefenderShieldLevel = steps + 1
		end
	elseif changedAttrName == "DefenderShieldLevel" then
		local defVal = tonumber(player:GetAttribute("DefenderShieldLevel"))
		if defVal ~= nil then
			local clampedDef = math.clamp(math.floor(defVal), 1, 20)
			profile.DefenderShieldLevel = clampedDef
			profile.ShieldCoreLevel = clampedDef - 1
		end
	else
		local shieldLvlAttr = player:GetAttribute("DefenderShieldLevel")
		local shieldCoreAttr = player:GetAttribute("ShieldCoreLevel") or player:GetAttribute("Upgrade_ShieldCore")
		local stepsFromDef = if type(shieldLvlAttr) == "number" then math.clamp(math.floor(shieldLvlAttr) - 1, 0, 19) else (profile.DefenderShieldLevel - 1)
		local stepsFromCore = if type(shieldCoreAttr) == "number" then math.clamp(math.floor(shieldCoreAttr), 0, 19) else profile.ShieldCoreLevel
		local bestSteps = math.clamp(math.max(stepsFromDef, stepsFromCore), 0, 19)
		profile.ShieldCoreLevel = bestSteps
		profile.DefenderShieldLevel = bestSteps + 1
	end

	-- All 10 Armor Vests, Claimed Milestones/Crates/Awards & Side-Story Progress
	for _, rawVests in ipairs({
		player:GetAttribute("OwnedArmorVestsCSV"),
		player:GetAttribute("OwnedArmorVestsJson"),
		player:GetAttribute("OwnedArmorVests"),
	}) do
		if type(rawVests) == "string" and rawVests ~= "" then
			for avid, isOwnedVest in pairs(parseOwnedArmorVests(rawVests)) do
				if isOwnedVest then
					profile.OwnedArmorVests[avid] = true
				end
			end
		end
	end
	for _, avid in ipairs(CANONICAL_ARMOR_VEST_IDS) do
		if player:GetAttribute("OwnedArmorVest_" .. avid) == true
			or player:GetAttribute("UnlockedArmorVest_" .. avid) == true
			or player:GetAttribute("MilestoneUnlocked_" .. avid) == true
		then
			profile.OwnedArmorVests[avid] = true
		end
	end
	if player:GetAttribute("ApexCommanderExo") == true or player:GetAttribute("Pass_ApexCommanderExo") == true then
		profile.OwnedArmorVests.ApexCommanderExo = true
	end
	profile.OwnedArmorVests.StarterTacShirt = true

	local eqVestAttr = player:GetAttribute("EquippedArmorVest")
	if type(eqVestAttr) == "string" and eqVestAttr ~= "" then
		local resolvedVest = resolveArmorVestId(eqVestAttr)
		if resolvedVest and profile.OwnedArmorVests[resolvedVest] == true then
			profile.EquippedArmorVest = resolvedVest
		end
	end
	local bestVestAttr = tonumber(player:GetAttribute("BestVestTier"))
	profile.BestVestTier = computeBestOwnedVestTier(
		profile.OwnedArmorVests,
		profile.EquippedArmorVest,
		math.max(profile.BestVestTier, math.floor(bestVestAttr or 1))
	)

	for _, rawMilesAttr in ipairs({
		player:GetAttribute("ClaimedLevelMilestonesJson"),
		player:GetAttribute("ClaimedLevelCratesJson"),
		player:GetAttribute("ClaimedMilestonesJson"),
	}) do
		if type(rawMilesAttr) == "string" and rawMilesAttr ~= "" then
			for mid, ok in pairs(parseStringBoolMap(rawMilesAttr)) do
				if ok then
					profile.ClaimedLevelMilestones[mid] = true
					profile.ClaimedLevelCrates[mid] = true
					profile.ClaimedMilestones[mid] = true
				end
			end
		end
	end

	for _, rawAchAttr in ipairs({
		player:GetAttribute("ClaimedAchievementsJson"),
		player:GetAttribute("UnlockedAwardsJson"),
	}) do
		if type(rawAchAttr) == "string" and rawAchAttr ~= "" then
			for aid, ok in pairs(parseStringBoolMap(rawAchAttr)) do
				if ok then
					profile.ClaimedAchievements[aid] = true
					profile.UnlockedAwards[aid] = true
				end
			end
		end
	end

	for _, sideAttrName in ipairs({ "SideStoryProgressJson", "SideStoryArcsJson" }) do
		local sideStoryJsonAttr = player:GetAttribute(sideAttrName)
		if type(sideStoryJsonAttr) == "string" and sideStoryJsonAttr ~= "" then
			local parsedSide = parseSideStoryProgress(sideStoryJsonAttr)
			if changedAttrName == sideAttrName then
				profile.SideStoryProgress.ActiveArcId = parsedSide.ActiveArcId
			end
			for arcId, ch in pairs(parsedSide.ArcChapters) do
				local curCh = tonumber(profile.SideStoryProgress.ArcChapters[arcId]) or 1
				profile.SideStoryProgress.ArcChapters[arcId] = math.max(curCh, ch)
			end
			for arcId, done in pairs(parsedSide.CompletedArcs) do
				if done then
					profile.SideStoryProgress.CompletedArcs[arcId] = true
				end
			end
			profile.SideStoryProgress.TotalChaptersCleared = math.max(
				profile.SideStoryProgress.TotalChaptersCleared,
				parsedSide.TotalChaptersCleared,
				profile.TotalSideChaptersCleared
			)
			profile.TotalSideChaptersCleared = profile.SideStoryProgress.TotalChaptersCleared
		end
	end

	local activeArcAttr = player:GetAttribute("ActiveSideStoryArc")
	if type(activeArcAttr) == "string" and activeArcAttr ~= "" then
		for _, arcId in ipairs(CANONICAL_SIDE_STORY_ARC_IDS) do
			if string.lower(arcId) == string.lower(activeArcAttr) then
				profile.SideStoryProgress.ActiveArcId = arcId
				break
			end
		end
	end
	local okSide, sideJsonStr = pcall(function()
		return HttpService:JSONEncode(profile.SideStoryProgress)
	end)
	if okSide then
		profile.SideStoryArcsJson = sideJsonStr
	end

	-- District & Safe Shelter attributes
	local distAttr = player:GetAttribute("LastDistrictId") or player:GetAttribute("CurrentDistrictId")
	if type(distAttr) == "string" and distAttr ~= "" then
		profile.LastDistrictId = distAttr
	end
	local shelterIdAttr = player:GetAttribute("LastSafeShelterId")
	if type(shelterIdAttr) == "string" and shelterIdAttr ~= "" then
		profile.LastSafeShelterId = shelterIdAttr
	end

	-- Direct SavedResumeWorldPos attribute mutation support (if another service sets SavedResumeWorldPos directly)
	if changedAttrName == "SavedResumeWorldPos" or changedAttrName == "SavedResumeYaw" then
		local resumeVec = player:GetAttribute("SavedResumeWorldPos")
		if typeof(resumeVec) == "Vector3" then
			local v: Vector3 = resumeVec
			if isValidCityWorldCoordinate(v.X, v.Y, v.Z) then
				profile.SavedWorldPos = {
					X = roundFinite(v.X, 1),
					Y = roundFinite(v.Y, 1),
					Z = roundFinite(v.Z, 1),
					Yaw = roundFinite(player:GetAttribute("SavedResumeYaw") or 0, 3),
				}
			end
		end
	end

	-- Cloud v15 Onboarding & Viral Retention attributes mirrored back into live profile
	local coachV15Attr = player:GetAttribute("CoachV15Completed")
	if type(coachV15Attr) == "boolean" then
		profile.CoachV15Completed = coachV15Attr
	end
	local dailyRewardDayAttr = tonumber(player:GetAttribute("DailyRewardDay"))
	if dailyRewardDayAttr ~= nil then
		profile.DailyRewardDay = math.clamp(math.floor(dailyRewardDayAttr), 1, 7)
	end
	local freeGiftAttr = player:GetAttribute("FreeGiftClaimed")
	if type(freeGiftAttr) == "boolean" then
		profile.FreeGiftClaimed = freeGiftAttr
	end
	local supplyBoxesAttr = tonumber(player:GetAttribute("OwnedSupplyBoxes"))
	if supplyBoxesAttr ~= nil then
		profile.OwnedSupplyBoxes = math.max(0, math.floor(supplyBoxesAttr))
	end
end

-- Full pre-save harvest combining live Player Attributes + live deployed Leo's City world position
local function harvestLivePlayerAttributesBeforeSave(player: Player, profile: PlayerProfile)
	if player:GetAttribute("DataLoaded") ~= true then
		return
	end
	captureAttributesIntoProfile(player, profile, nil)
	harvestLiveWorldPosIntoProfile(player, profile)
end

-- Keeps paired Upgrade_<Track> / <Track>Level / SmashPowerTier / Gadget / Weapon / Vest / Milestone attributes mirrored
local function mirrorDerivedAttributesFromProfile(player: Player, profile: PlayerProfile, changedAttrName: string)
	isApplyingProfileToPlayer[player.UserId] = true

	if changedAttrName == "TotalDestructions" or changedAttrName == "TotalSmashed" then
		local best = math.max(profile.TotalDestructions, profile.TotalSmashed)
		player:SetAttribute("TotalDestructions", best)
		player:SetAttribute("TotalSmashed", best)
	elseif changedAttrName == "Rebirths" or changedAttrName == "RebirthCount" then
		player:SetAttribute("Rebirths", profile.Rebirths)
		player:SetAttribute("RebirthCount", profile.Rebirths)
	elseif changedAttrName == "TotalWavesCleared" or changedAttrName == "AlienWavesCleared" then
		local bestW = math.max(profile.TotalWavesCleared, profile.AlienWavesCleared)
		player:SetAttribute("TotalWavesCleared", bestW)
		player:SetAttribute("AlienWavesCleared", bestW)
	elseif changedAttrName == "AvatarLoadoutJson" or changedAttrName == "AvatarOutfit" then
		if profile.HasCustomizedCharacter then
			local okLoadout, avatarLoadoutJson = pcall(function()
				return HttpService:JSONEncode(profile.AvatarLoadout)
			end)
			if okLoadout then
				player:SetAttribute("AvatarLoadoutJson", avatarLoadoutJson)
			end
			player:SetAttribute("AvatarOutfit", profile.AvatarOutfit)
			player:SetAttribute("HasCustomizedCharacter", true)
		end
	end

	if BOUNTY_MAGNET_ATTR_NAMES[changedAttrName] then
		local lvl = profile.Upgrades.BountyMagnet
		player:SetAttribute("Upgrade_BountyMagnet", lvl)
		player:SetAttribute("BountyMagnetLevel", lvl)
		player:SetAttribute("Upgrade_CashMagnet", lvl)
		player:SetAttribute("CashMagnetLevel", lvl)
		player:SetAttribute("Upgrade_Magnet", lvl)
		player:SetAttribute("MagnetLevel", lvl)
	else
		for _, trackId in ipairs(CANONICAL_UPGRADE_TRACKS) do
			if changedAttrName == "Upgrade_" .. trackId or changedAttrName == trackId .. "Level" then
				local lvl = (profile.Upgrades :: any)[trackId]
				player:SetAttribute("Upgrade_" .. trackId, lvl)
				player:SetAttribute(trackId .. "Level", lvl)
				break
			end
		end
	end

	if changedAttrName == "EquippedVehicle"
		or changedAttrName == "SelectedVehicle"
		or changedAttrName == "Upgrade_Plow"
		or changedAttrName == "PlowLevel"
	then
		local baseTier = GameConfig.GetVehicleSmashTier(profile.EquippedVehicle)
		local effectivePlowLvl = math.max(1, profile.Upgrades.Plow)
		local smashTier = GameConfig.ComputeSmashPowerTier(baseTier, effectivePlowLvl)
		profile.SmashPowerTier = smashTier
		player:SetAttribute("SmashPowerTier", smashTier)
		player:SetAttribute("SmashTierColor", GameConfig.GetSmashTierColor(smashTier))
		player:SetAttribute("PlowDamageMultiplier", GameConfig.ComputePlowDamageMultiplier(effectivePlowLvl))
	end

	if changedAttrName == "UnlockedVehicles"
		or changedAttrName == "OwnedVehicles"
		or string.sub(changedAttrName, 1, 9) == "Unlocked_"
		or string.sub(changedAttrName, 1, 6) == "Owned_"
	then
		local vehJson = getUnlockedListJson(profile.UnlockedVehicles)
		player:SetAttribute("UnlockedVehicles", vehJson)
		player:SetAttribute("UnlockedVehiclesJson", vehJson)
		player:SetAttribute("OwnedVehicles", vehJson)
		player:SetAttribute("OwnedVehiclesJson", vehJson)
		for _, vid in ipairs(CANONICAL_VEHICLE_IDS) do
			local isOwned = profile.UnlockedVehicles[vid] == true
			player:SetAttribute("Unlocked_" .. vid, isOwned)
			player:SetAttribute("Owned_" .. vid, isOwned)
		end
	end

	if changedAttrName == "UnlockedGadgets"
		or changedAttrName == "UnlockedGadgetsJson"
		or changedAttrName == "OwnedGadgets"
		or changedAttrName == "OwnedGadgetsJson"
		or changedAttrName == "EquippedActiveGadget"
		or changedAttrName == "EquippedPassiveGadget"
		or changedAttrName == "EquippedGadget"
		or string.sub(changedAttrName, 1, 15) == "UnlockedGadget_"
	then
		local gadgetsJson = encodeStringSetJson(profile.UnlockedGadgets, CANONICAL_GADGET_IDS)
		player:SetAttribute("UnlockedGadgets", gadgetsJson)
		player:SetAttribute("UnlockedGadgetsJson", gadgetsJson)
		player:SetAttribute("OwnedGadgets", gadgetsJson)
		player:SetAttribute("OwnedGadgetsJson", gadgetsJson)
		player:SetAttribute("EquippedGadget", profile.EquippedGadget)
		for _, gid in ipairs(CANONICAL_GADGET_IDS) do
			player:SetAttribute("UnlockedGadget_" .. gid, profile.UnlockedGadgets[gid] == true)
		end
	end

	if changedAttrName == "EquippedWeapon"
		or changedAttrName == "OwnedWeaponsCSV"
		or changedAttrName == "OwnedWeaponsJson"
		or changedAttrName == "OwnedWeapons"
		or changedAttrName == "VIPOmegaDisruptor"
		or string.sub(changedAttrName, 1, 15) == "UnlockedWeapon_"
		or string.sub(changedAttrName, 1, 12) == "OwnedWeapon_"
	then
		local wepJson = encodeStringSetJson(profile.OwnedWeapons, CANONICAL_WEAPON_IDS)
		player:SetAttribute("EquippedWeapon", profile.EquippedWeapon)
		player:SetAttribute("WeaponLevel", getConfiguredWeaponLevel(profile.EquippedWeapon))
		player:SetAttribute("OwnedWeaponsCSV", encodeOwnedWeaponsCSV(profile.OwnedWeapons))
		player:SetAttribute("OwnedWeaponsJson", wepJson)
		player:SetAttribute("OwnedWeapons", wepJson)
		for _, wid in ipairs(CANONICAL_WEAPON_IDS) do
			local isOwnedWep = profile.OwnedWeapons[wid] == true
			player:SetAttribute("UnlockedWeapon_" .. wid, isOwnedWep)
			player:SetAttribute("OwnedWeapon_" .. wid, isOwnedWep)
		end
	end

	if changedAttrName == "EquippedArmorVest"
		or changedAttrName == "OwnedArmorVestsCSV"
		or changedAttrName == "OwnedArmorVestsJson"
		or changedAttrName == "OwnedArmorVests"
		or changedAttrName == "ApexCommanderExo"
		or string.sub(changedAttrName, 1, 15) == "OwnedArmorVest_"
		or string.sub(changedAttrName, 1, 18) == "UnlockedArmorVest_"
	then
		local vestJson = encodeStringSetJson(profile.OwnedArmorVests, CANONICAL_ARMOR_VEST_IDS)
		player:SetAttribute("EquippedArmorVest", profile.EquippedArmorVest)
		player:SetAttribute("BestVestTier", profile.BestVestTier)
		player:SetAttribute("OwnedArmorVestsCSV", encodeOwnedArmorVestsCSV(profile.OwnedArmorVests))
		player:SetAttribute("OwnedArmorVestsJson", vestJson)
		player:SetAttribute("OwnedArmorVests", vestJson)
	end

	if changedAttrName == "ClaimedLevelMilestonesJson"
		or changedAttrName == "ClaimedLevelCratesJson"
		or changedAttrName == "ClaimedMilestonesJson"
	then
		local mJson = encodeStringSetJson(profile.ClaimedLevelMilestones, nil)
		player:SetAttribute("ClaimedLevelMilestonesJson", mJson)
		player:SetAttribute("ClaimedLevelCratesJson", mJson)
		player:SetAttribute("ClaimedMilestonesJson", mJson)
	end

	if changedAttrName == "ClaimedAchievementsJson" or changedAttrName == "UnlockedAwardsJson" then
		local aJson = encodeStringSetJson(profile.ClaimedAchievements, nil)
		player:SetAttribute("ClaimedAchievementsJson", aJson)
		player:SetAttribute("UnlockedAwardsJson", aJson)
	end

	if changedAttrName == "SideStoryProgressJson" or changedAttrName == "SideStoryArcsJson" or changedAttrName == "ActiveSideStoryArc" then
		player:SetAttribute("SideStoryProgressJson", profile.SideStoryArcsJson)
		player:SetAttribute("SideStoryArcsJson", profile.SideStoryArcsJson)
		player:SetAttribute("ActiveSideStoryArc", profile.SideStoryProgress.ActiveArcId)
	end

	if changedAttrName == "DefenderShieldLevel"
		or changedAttrName == "ShieldCoreLevel"
		or changedAttrName == "Upgrade_ShieldCore"
	then
		local maxShield = computeDefenderMaxShield(profile.DefenderShieldLevel, profile.ShieldCoreLevel)
		local prevMax = tonumber(player:GetAttribute("DefenderMaxShield")) or maxShield
		local prevCur = tonumber(player:GetAttribute("DefenderShield")) or maxShield
		player:SetAttribute("DefenderShieldLevel", profile.DefenderShieldLevel)
		player:SetAttribute("ShieldCoreLevel", profile.ShieldCoreLevel)
		player:SetAttribute("DefenderMaxShield", maxShield)
		if maxShield > prevMax then
			player:SetAttribute("DefenderShield", math.clamp(prevCur + (maxShield - prevMax), 0, maxShield))
		else
			player:SetAttribute("DefenderShield", math.clamp(prevCur, 0, maxShield))
		end
	elseif changedAttrName == "DefenderShield" then
		local maxShield = computeDefenderMaxShield(profile.DefenderShieldLevel, profile.ShieldCoreLevel)
		local rawCur = tonumber(player:GetAttribute("DefenderShield")) or 0
		local clampedCur = math.clamp(rawCur, 0, maxShield)
		if player:GetAttribute("DefenderMaxShield") ~= maxShield then
			player:SetAttribute("DefenderMaxShield", maxShield)
		end
		if rawCur ~= clampedCur then
			player:SetAttribute("DefenderShield", clampedCur)
		end
	elseif changedAttrName == "DailyRewardDay" then
		if player:GetAttribute("DailyRewardDay") ~= profile.DailyRewardDay then
			player:SetAttribute("DailyRewardDay", profile.DailyRewardDay)
		end
	elseif changedAttrName == "OwnedSupplyBoxes" then
		if player:GetAttribute("OwnedSupplyBoxes") ~= profile.OwnedSupplyBoxes then
			player:SetAttribute("OwnedSupplyBoxes", profile.OwnedSupplyBoxes)
		end
	end

	isApplyingProfileToPlayer[player.UserId] = false
end

--------------------------------------------------------------------------------
-- Load & Save Operations (Hardened JSON-Safe DataStore + Studio Fallback)
--------------------------------------------------------------------------------
local function getStoreKey(userId: number): string
	return "Player_" .. tostring(userId)
end

local function isPermanentStudioDataStoreBlock(errText: string): boolean
	if not RunService:IsStudio() then
		return false
	end
	local lower = string.lower(errText)
	return string.find(lower, "studioaccesstoapisnotallowed", 1, true) ~= nil
		or string.find(lower, "api services rejected", 1, true) ~= nil
		or string.find(lower, "must publish", 1, true) ~= nil
		or string.find(lower, "403", 1, true) ~= nil
		or string.find(lower, "502", 1, true) ~= nil
end

local function loadPlayerProfile(player: Player): PlayerProfile
	local key = getStoreKey(player.UserId)

	if not usingInMemoryFallback and playerStore then
		local ok, savedData = pcall(function()
			return playerStore:GetAsync(key)
		end)
		if not ok and not isPermanentStudioDataStoreBlock(tostring(savedData)) then
			task.wait(0.8)
			ok, savedData = pcall(function()
				return playerStore:GetAsync(key)
			end)
		end
		if ok then
			if savedData ~= nil then
				local profile = reconcileProfile(savedData)
				inMemoryStore[key] = serializeForDataStore(profile)
				return profile
			else
				local fresh = createDefaultProfile()
				inMemoryStore[key] = serializeForDataStore(fresh)
				return fresh
			end
		else
			local errMsg = tostring(savedData)
			warn(string.format(
				"[PlayerDataService] GetAsync failed for %s (%d): %s.",
				player.Name,
				player.UserId,
				errMsg
			))
			if isPermanentStudioDataStoreBlock(errMsg) then
				usingInMemoryFallback = true
			end
		end
	end

	if inMemoryStore[key] then
		return reconcileProfile(inMemoryStore[key])
	end

	local defaultProfile = createDefaultProfile()
	inMemoryStore[key] = serializeForDataStore(defaultProfile)
	return defaultProfile
end

local function savePlayerProfile(player: Player, isLeaving: boolean?): boolean
	local userId = player.UserId
	local profile = activeProfiles[userId]
	if not profile or player:GetAttribute("DataLoaded") ~= true then
		if isLeaving then
			activeProfiles[userId] = nil
			dirtyFlags[userId] = nil
			pendingDebouncedSave[userId] = nil
			saveInFlightByUser[userId] = nil
			queuedSaveAfterFlight[userId] = nil
		end
		return false
	end

	if saveInFlightByUser[userId] and not isLeaving then
		queuedSaveAfterFlight[userId] = true
		dirtyFlags[userId] = true
		return false
	end

	saveInFlightByUser[userId] = true
	harvestLivePlayerAttributesBeforeSave(player, profile)
	profile.LastSaved = os.time()

	local key = getStoreKey(userId)
	local storePayload = serializeForDataStore(profile)
	-- Pre-flight JSON check guarantees DataStore never rejects the payload
	local jsonOk, jsonErr = pcall(function()
		return HttpService:JSONEncode(storePayload)
	end)
	if not jsonOk then
		warn(string.format("[PlayerDataService] JSON pre-flight sanitized retry for %s: %s", player.Name, tostring(jsonErr)))
		local fallbackSanitized = sanitizeForDataStoreValue(storePayload, 0)
		storePayload = if type(fallbackSanitized) == "table" then fallbackSanitized else {}
	end

	inMemoryStore[key] = storePayload
	dirtyFlags[userId] = false
	lastSaveClockByUser[userId] = os.clock()

	local saveSucceeded = true
	if not usingInMemoryFallback and playerStore then
		local ok, err = pcall(function()
			playerStore:UpdateAsync(key, function(oldValue: any)
				local reconciledOld = if type(oldValue) == "table" then reconcileProfile(oldValue) else nil
				if reconciledOld then
					storePayload.HighScore = math.max(tonumber(storePayload.HighScore) or 0, reconciledOld.HighScore)
					storePayload.MaxCombo = math.max(tonumber(storePayload.MaxCombo) or 0, reconciledOld.MaxCombo)
					storePayload.ChampionshipsCompleted = math.max(
						tonumber(storePayload.ChampionshipsCompleted) or 0,
						reconciledOld.ChampionshipsCompleted
					)
				end
				return sanitizeForDataStoreValue(storePayload, 0)
			end)
		end)
		if not ok then
			local errText = tostring(err)
			if isPermanentStudioDataStoreBlock(errText) then
				usingInMemoryFallback = true
			else
				saveSucceeded = false
				dirtyFlags[userId] = true
				warn(string.format(
					"[PlayerDataService] UpdateAsync transient error for %s (%d): %s. Will retry.",
					player.Name,
					userId,
					errText
				))
				if isLeaving then
					task.wait(1.0)
					pcall(function()
						playerStore:SetAsync(key, sanitizeForDataStoreValue(storePayload, 0))
					end)
				end
			end
		end
	end

	saveInFlightByUser[userId] = nil

	if isLeaving then
		activeProfiles[userId] = nil
		dirtyFlags[userId] = nil
		pendingDebouncedSave[userId] = nil
		queuedSaveAfterFlight[userId] = nil
	elseif queuedSaveAfterFlight[userId] then
		queuedSaveAfterFlight[userId] = nil
		if player.Parent and dirtyFlags[userId] then
			task.delay(DEBOUNCED_SAVE_DELAY, function()
				if player.Parent and dirtyFlags[userId] and player:GetAttribute("DataLoaded") == true then
					savePlayerProfile(player, false)
				end
			end)
		end
	end

	return saveSucceeded
end

-- Debounced 6-second dirty-save after important purchases, upgrades, gear equips, level-ups & wave/mission completions
local function scheduleImportantDirtySave(player: Player)
	local userId = player.UserId
	dirtyFlags[userId] = true
	if pendingDebouncedSave[userId] then
		return
	end
	pendingDebouncedSave[userId] = true
	local elapsedSinceLast = os.clock() - (lastSaveClockByUser[userId] or -999)
	local waitSec = math.max(DEBOUNCED_SAVE_DELAY, (DEBOUNCED_SAVE_DELAY + 0.25) - elapsedSinceLast)
	task.delay(waitSec, function()
		pendingDebouncedSave[userId] = nil
		if player.Parent and dirtyFlags[userId] and player:GetAttribute("DataLoaded") == true then
			savePlayerProfile(player, false)
		end
	end)
end

--------------------------------------------------------------------------------
-- Player Attribute Listeners (Keep Profile Live-Synced ONLY After DataLoaded)
--------------------------------------------------------------------------------
local HIGH_FREQUENCY_NON_IMMEDIATE_SAVE_ATTRS: { [string]: boolean } = {
	Cash = true,
	XP = true,
	TotalXP = true,
	ChaosScore = true,
	HighScore = true,
	MaxCombo = true,
	TotalDestructions = true,
	TotalSmashed = true,
	CopTakedowns = true,
	TotalAliensDefeated = true,
	DefenderShield = true,
	SavedResumeWorldPos = true,
	SavedResumeYaw = true,
}

local WATCHED_ATTRIBUTES: { string } = {
	"Cash",
	"ChaosScore",
	"HighScore",
	"MaxCombo",
	"TotalDestructions",
	"TotalSmashed",
	"CopTakedowns",
	"MissionsCompleted",
	"MainMissionIndex",
	"ChampionshipsCompleted",
	"AlienWaveNumber",
	"AlienWavesCleared",
	"MissionNumber",
	"MissionStep",
	"StoryChapterNumber",
	"StoryLiberatedCount",
	"Level",
	"XP",
	"TotalXP",
	"Rebirths",
	"RebirthCount",
	"BestVestTier",
	"EquippedVehicle",
	"SelectedVehicle",
	"UnlockedVehicles",
	"UnlockedVehiclesJson",
	"OwnedVehicles",
	"OwnedVehiclesJson",
	"Upgrade_Engine",
	"Upgrade_Turbo",
	"Upgrade_Armor",
	"Upgrade_Plow",
	"Upgrade_Nitro",
	"Upgrade_Tires",
	"Upgrade_BountyMagnet",
	"Upgrade_Rollcage",
	"Upgrade_CashMagnet",
	"Upgrade_Magnet",
	"EngineLevel",
	"TurboLevel",
	"ArmorLevel",
	"PlowLevel",
	"NitroLevel",
	"TiresLevel",
	"BountyMagnetLevel",
	"RollcageLevel",
	"CashMagnetLevel",
	"MagnetLevel",
	"UnlockedGadgets",
	"UnlockedGadgetsJson",
	"OwnedGadgets",
	"OwnedGadgetsJson",
	"EquippedActiveGadget",
	"EquippedPassiveGadget",
	"EquippedGadget",
	"VehiclePaintIndex",
	"SelectedPaint",
	"UnlockedPaints",
	"UnlockedPaintsJson",
	"VehicleFinish",
	"UnlockedFinishes",
	"UnlockedFinishesJson",
	"VehicleRimIndex",
	"UnlockedRims",
	"UnlockedRimsJson",
	"VehicleUnderglowIndex",
	"UnlockedUnderglows",
	"UnlockedUnderglowsJson",
	"VehicleCustomizationsJson",
	"AvatarLoadoutJson",
	"UnlockedAvatarItemsJson",
	"AvatarOutfit",
	"HasCustomizedCharacter",
	"ShowCreatorOnStartup",
	"TutorialComplete",
	"TutorialCompleted",
	"HasSeenOpeningStory",
	"IntroCinemaSeenVersion",
	"EquippedWeapon",
	"OwnedWeaponsCSV",
	"OwnedWeaponsJson",
	"OwnedWeapons",
	"EquippedArmorVest",
	"OwnedArmorVestsCSV",
	"OwnedArmorVestsJson",
	"OwnedArmorVests",
	"ClaimedLevelMilestonesJson",
	"ClaimedLevelCratesJson",
	"ClaimedMilestonesJson",
	"ClaimedAchievementsJson",
	"UnlockedAwardsJson",
	"SideStoryProgressJson",
	"SideStoryArcsJson",
	"ActiveSideStoryArc",
	"LastDistrictId",
	"CurrentDistrictId",
	"LastSafeShelterId",
	"SavedResumeWorldPos",
	"SavedResumeYaw",
	"TotalAliensDefeated",
	"TotalBossesDefeated",
	"TotalCitizensSaved",
	"TotalWavesCleared",
	"TotalSideChaptersCleared",
	"AlienCores",
	"DefenderShieldLevel",
	"ShieldCoreLevel",
	"Upgrade_ShieldCore",
	"DefenderShield",
	"VIPOmegaDisruptor",
	"ApexCommanderExo",
}

for _, vid in ipairs(CANONICAL_VEHICLE_IDS) do
	if not table.find(WATCHED_ATTRIBUTES, "Unlocked_" .. vid) then
		table.insert(WATCHED_ATTRIBUTES, "Unlocked_" .. vid)
	end
	if not table.find(WATCHED_ATTRIBUTES, "Owned_" .. vid) then
		table.insert(WATCHED_ATTRIBUTES, "Owned_" .. vid)
	end
end
for _, wid in ipairs(CANONICAL_WEAPON_IDS) do
	if not table.find(WATCHED_ATTRIBUTES, "UnlockedWeapon_" .. wid) then
		table.insert(WATCHED_ATTRIBUTES, "UnlockedWeapon_" .. wid)
	end
	if not table.find(WATCHED_ATTRIBUTES, "OwnedWeapon_" .. wid) then
		table.insert(WATCHED_ATTRIBUTES, "OwnedWeapon_" .. wid)
	end
end
for _, avid in ipairs(CANONICAL_ARMOR_VEST_IDS) do
	if not table.find(WATCHED_ATTRIBUTES, "OwnedArmorVest_" .. avid) then
		table.insert(WATCHED_ATTRIBUTES, "OwnedArmorVest_" .. avid)
	end
	if not table.find(WATCHED_ATTRIBUTES, "UnlockedArmorVest_" .. avid) then
		table.insert(WATCHED_ATTRIBUTES, "UnlockedArmorVest_" .. avid)
	end
end
for _, gid in ipairs(CANONICAL_GADGET_IDS) do
	if not table.find(WATCHED_ATTRIBUTES, "UnlockedGadget_" .. gid) then
		table.insert(WATCHED_ATTRIBUTES, "UnlockedGadget_" .. gid)
	end
end
for _, fid in ipairs(ORDERED_FINISH_IDS) do
	if not table.find(WATCHED_ATTRIBUTES, "UnlockedFinish_" .. fid) then
		table.insert(WATCHED_ATTRIBUTES, "UnlockedFinish_" .. fid)
	end
end
for _, passKey in ipairs(CANONICAL_PASS_KEYS) do
	if not table.find(WATCHED_ATTRIBUTES, passKey) then
		table.insert(WATCHED_ATTRIBUTES, passKey)
	end
	if not table.find(WATCHED_ATTRIBUTES, "Pass_" .. passKey) then
		table.insert(WATCHED_ATTRIBUTES, "Pass_" .. passKey)
	end
end
for _, tid in ipairs(CANONICAL_UPGRADE_TRACKS) do
	if not table.find(WATCHED_ATTRIBUTES, "Upgrade_" .. tid) then
		table.insert(WATCHED_ATTRIBUTES, "Upgrade_" .. tid)
	end
	if not table.find(WATCHED_ATTRIBUTES, tid .. "Level") then
		table.insert(WATCHED_ATTRIBUTES, tid .. "Level")
	end
end

local function attachSavedOutfitToCharacterIfCustomized(player: Player, character: Model?)
	local profile = activeProfiles[player.UserId]
	if not profile or not profile.HasCustomizedCharacter then
		return
	end
	local char = character or player.Character
	if not char or not char.Parent then
		return
	end
	if AvatarCatalog and type(AvatarCatalog.ApplyLoadoutToCharacter) == "function" then
		pcall(AvatarCatalog.ApplyLoadoutToCharacter, char, profile.AvatarLoadout)
	end
	if AvatarCatalog and type(AvatarCatalog.ComputePerks) == "function" then
		local okPerks, perks = pcall(AvatarCatalog.ComputePerks, profile.AvatarLoadout)
		if okPerks and type(perks) == "table" then
			isApplyingProfileToPlayer[player.UserId] = true
			if tonumber(perks.CashMult) then
				player:SetAttribute("AvatarPerkCashMult", perks.CashMult)
			end
			if tonumber(perks.XPMult) then
				player:SetAttribute("AvatarPerkXPMult", perks.XPMult)
			end
			if tonumber(perks.SprintMult) then
				player:SetAttribute("AvatarPerkSprintMult", perks.SprintMult)
			end
			isApplyingProfileToPlayer[player.UserId] = false
		end
	end
end

local function findOwnedVehicleModelInWorkspace(player: Player): Model?
	for _, fName in ipairs({ "Vehicles", "PlayerVehicles" }) do
		local folder = Workspace:FindFirstChild(fName)
		if folder then
			for _, child in ipairs(folder:GetChildren()) do
				if child:IsA("Model")
					and child:GetAttribute("IsShowcaseDisplay") ~= true
					and (child:GetAttribute("OwnerUserId") == player.UserId or child:GetAttribute("Owner") == player.Name)
				then
					return child
				end
			end
		end
	end
	return nil
end

-- Restores a returning solo player's exact saved Leo's City world position on their first deploy from Command Lobby
local function tryRestoreSavedWorldPosOnFirstDeploy(player: Player)
	local userId = player.UserId
	if hasRestoredWorldPosThisSession[userId] then
		return
	end
	local profile = activeProfiles[userId]
	if not profile or not profile.SavedWorldPos then
		hasRestoredWorldPosThisSession[userId] = true
		return
	end

	local swp = profile.SavedWorldPos
	hasRestoredWorldPosThisSession[userId] = true
	isAwaitingFirstDeployRestore[userId] = true

	task.delay(0.18, function()
		isAwaitingFirstDeployRestore[userId] = false
		if not player.Parent or player:GetAttribute("InCommandLobby") == true then
			return
		end
		-- Only relocate solo deploys; multi-player squad deploys stay grouped together
		if (tonumber(player:GetAttribute("SquadSize")) or 1) > 1 then
			return
		end
		local char = player.Character
		local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if not (char and hum and hum.Health > 0 and hrp and hrp:IsA("BasePart")) then
			return
		end

		local targetPos = Vector3.new(swp.X, math.max(swp.Y, 3.1), swp.Z)
		local curPos = hrp.Position
		-- If another service already placed the player near SavedResumeWorldPos, skip
		if (Vector3.new(curPos.X, 0, curPos.Z) - Vector3.new(targetPos.X, 0, targetPos.Z)).Magnitude <= 18.0 then
			return
		end
		-- Only override if player was placed at the default HQ Plaza deploy pad (~0, Y, 8) while saved pos is elsewhere
		local distFromDefaultDeploy = (Vector3.new(curPos.X, 0, curPos.Z) - Vector3.new(0, 0, 8.0)).Magnitude
		local savedDistFromDefault = (Vector3.new(targetPos.X, 0, targetPos.Z) - Vector3.new(0, 0, 8.0)).Magnitude
		if distFromDefaultDeploy > 26.0 or savedDistFromDefault <= 18.0 then
			return
		end

		local rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		local excludeList: { Instance } = { char }
		local myVeh = findOwnedVehicleModelInWorkspace(player)
		if myVeh then
			table.insert(excludeList, myVeh)
		end
		rayParams.FilterDescendantsInstances = excludeList
		rayParams.IgnoreWater = true

		local groundHit = Workspace:Raycast(Vector3.new(targetPos.X, math.min(210, targetPos.Y + 24), targetPos.Z), Vector3.new(0, -80, 0), rayParams)
		local resolvedY = if groundHit then math.max(3.05, groundHit.Position.Y + 3.05) else math.max(3.1, targetPos.Y)
		if not isValidCityWorldCoordinate(targetPos.X, resolvedY, targetPos.Z) then
			return
		end

		local yaw = tonumber(swp.Yaw) or 0
		local resumeCF = CFrame.new(targetPos.X, resolvedY, targetPos.Z) * CFrame.Angles(0, yaw, 0)
		if hum.SeatPart ~= nil then
			hum.Sit = false
			task.wait(0.05)
		end
		if char.Parent and hrp.Parent then
			char:PivotTo(resumeCF)
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
		end

		-- Bring the player's parked vehicle alongside their resumed city location so they don't have to walk back to HQ!
		local veh = myVeh or findOwnedVehicleModelInWorkspace(player)
		if veh and veh.Parent then
			local rightVec = resumeCF.RightVector
			local lookVec = resumeCF.LookVector
			local carCandidate = Vector3.new(targetPos.X, resolvedY, targetPos.Z) + rightVec * 9.5 + lookVec * 3.0
			local carGround = Workspace:Raycast(Vector3.new(carCandidate.X, resolvedY + 22, carCandidate.Z), Vector3.new(0, -70, 0), rayParams)
			local carY = if carGround then math.max(2.8, carGround.Position.Y + 2.8) else math.max(2.8, resolvedY)
			local carCF = CFrame.new(carCandidate.X, carY, carCandidate.Z) * CFrame.Angles(0, yaw, 0)
			for _, desc in ipairs(veh:GetDescendants()) do
				if desc:IsA("BasePart") then
					desc.AssemblyLinearVelocity = Vector3.zero
					desc.AssemblyAngularVelocity = Vector3.zero
				end
			end
			pcall(function()
				veh:PivotTo(carCF)
			end)
		end
	end)
end

local CLOUD_V15_PROFILE_ATTRIBUTES: { [string]: boolean } = {
	CoachV15Completed = true,
	DailyRewardDay = true,
	FreeGiftClaimed = true,
	OwnedSupplyBoxes = true,
}

local function attachAttributeWatchers(player: Player)
	local conns: { RBXScriptConnection } = {}

	-- Mirror Cloud v15 attributes from OnboardingTutorialService & ViralRetentionAndZonesService back into profile for DataStore auto-save
	local cloudV15AttrConn = player.AttributeChanged:Connect(function(attrName: string)
		if not CLOUD_V15_PROFILE_ATTRIBUTES[attrName] then
			return
		end
		if isApplyingProfileToPlayer[player.UserId] or player:GetAttribute("DataLoaded") ~= true then
			return
		end
		local profile = activeProfiles[player.UserId]
		if not profile then
			return
		end
		captureAttributesIntoProfile(player, profile, attrName)
		mirrorDerivedAttributesFromProfile(player, profile, attrName)
		dirtyFlags[player.UserId] = true
		scheduleImportantDirtySave(player)
	end)
	table.insert(conns, cloudV15AttrConn)

	for _, attrName in ipairs(WATCHED_ATTRIBUTES) do
		local conn = player:GetAttributeChangedSignal(attrName):Connect(function()
			if isApplyingProfileToPlayer[player.UserId] or player:GetAttribute("DataLoaded") ~= true then
				return
			end
			local profile = activeProfiles[player.UserId]
			if not profile then
				return
			end
			captureAttributesIntoProfile(player, profile, attrName)
			mirrorDerivedAttributesFromProfile(player, profile, attrName)
			dirtyFlags[player.UserId] = true
			if not HIGH_FREQUENCY_NON_IMMEDIATE_SAVE_ATTRS[attrName] then
				scheduleImportantDirtySave(player)
			end

			local ls = player:FindFirstChild("leaderstats")
			if ls then
				if attrName == "Cash" then
					local v = ls:FindFirstChild("Cash") :: IntValue?
					if v and v.Value ~= profile.Cash then
						v.Value = profile.Cash
					end
				elseif attrName == "Level" then
					local v = ls:FindFirstChild("Level") :: IntValue?
					if v and v.Value ~= profile.Level then
						v.Value = profile.Level
					end
				elseif attrName == "ChaosScore" then
					local v = ls:FindFirstChild("ChaosScore") :: IntValue?
					if v and v.Value ~= profile.ChaosScore then
						v.Value = profile.ChaosScore
					end
				elseif attrName == "MaxCombo" then
					local v = ls:FindFirstChild("MaxCombo") :: IntValue?
					if v and v.Value ~= profile.MaxCombo then
						v.Value = profile.MaxCombo
					end
				end
			end
		end)
		table.insert(conns, conn)
	end

	-- Watch InCommandLobby transition to restore exact saved city position on first deploy & capture pos when returning to lobby
	local wasInLobby = (player:GetAttribute("InCommandLobby") == true)
	if not wasInLobby then
		tryRestoreSavedWorldPosOnFirstDeploy(player)
	end
	local lobbyConn = player:GetAttributeChangedSignal("InCommandLobby"):Connect(function()
		local nowInLobby = (player:GetAttribute("InCommandLobby") == true)
		if wasInLobby and not nowInLobby then
			tryRestoreSavedWorldPosOnFirstDeploy(player)
		elseif not wasInLobby and nowInLobby then
			local profile = activeProfiles[player.UserId]
			if profile and player:GetAttribute("DataLoaded") == true then
				scheduleImportantDirtySave(player)
			end
		end
		wasInLobby = nowInLobby
	end)
	table.insert(conns, lobbyConn)

	-- Re-apply saved customized outfit after AvatarCustomizationService's CharacterAdded (0.15s) hook
	local charConn = player.CharacterAdded:Connect(function(newChar: Model)
		task.delay(0.26, function()
			if player.Parent and newChar.Parent then
				attachSavedOutfitToCharacterIfCustomized(player, newChar)
			end
		end)
	end)
	table.insert(conns, charConn)
	if player.Character then
		task.delay(0.26, function()
			if player.Parent and player.Character then
				attachSavedOutfitToCharacterIfCustomized(player, player.Character)
			end
		end)
	end

	attributeConnections[player.UserId] = conns

	-- Safe Shelter transition watcher: ensure DefenderMaxShield/DefenderShield bounds & debounced checkpoint save (>= 15s)
	wasInsideShelter[player.UserId] = (player:GetAttribute("InsideSafeShelter") == true)
	do
		local defLvl, coreSteps, maxShield = resolvePlayerShieldLevels(player, activeProfiles[player.UserId])
		local curShield = math.clamp(tonumber(player:GetAttribute("DefenderShield")) or maxShield, 0, maxShield)
		isApplyingProfileToPlayer[player.UserId] = true
		player:SetAttribute("DefenderShieldLevel", defLvl)
		player:SetAttribute("ShieldCoreLevel", coreSteps)
		player:SetAttribute("DefenderMaxShield", maxShield)
		player:SetAttribute("DefenderShield", curShield)
		isApplyingProfileToPlayer[player.UserId] = false
	end
	local shelterConn = player:GetAttributeChangedSignal("InsideSafeShelter"):Connect(function()
		local userId = player.UserId
		local nowInside = (player:GetAttribute("InsideSafeShelter") == true)
		local prevInside = (wasInsideShelter[userId] == true)
		wasInsideShelter[userId] = nowInside

		if nowInside and not prevInside then
			local profile = activeProfiles[userId]
			local defLvl, coreSteps, maxShield = resolvePlayerShieldLevels(player, profile)
			local curShield = math.clamp(tonumber(player:GetAttribute("DefenderShield")) or 0, 0, maxShield)
			local stepGain = math.floor(SAFE_SHELTER_SHIELD_REGEN_PER_SEC * SAFE_SHELTER_SHIELD_REGEN_STEP_SEC + 0.5)
			isApplyingProfileToPlayer[userId] = true
			player:SetAttribute("DefenderShieldLevel", defLvl)
			player:SetAttribute("ShieldCoreLevel", coreSteps)
			player:SetAttribute("DefenderMaxShield", maxShield)
			player:SetAttribute("DefenderShield", math.clamp(curShield + stepGain, 0, maxShield))
			isApplyingProfileToPlayer[userId] = false

			if profile then
				harvestLiveWorldPosIntoProfile(player, profile)
			end

			local nowClock = os.clock()
			local lastSavedAt = lastShelterSaveClock[userId] or -999
			if (nowClock - lastSavedAt) >= SHELTER_SAVE_COOLDOWN and player:GetAttribute("DataLoaded") == true then
				lastShelterSaveClock[userId] = nowClock
				task.spawn(savePlayerProfile, player, false)
			end
		end
	end)
	table.insert(conns, shelterConn)
end

--------------------------------------------------------------------------------
-- Bindable & Remote Handlers
--------------------------------------------------------------------------------
GetPlayerDataFunction.OnInvoke = function(player: Player): PlayerProfile?
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return nil
	end
	local profile = activeProfiles[player.UserId]
	if profile then
		harvestLivePlayerAttributesBeforeSave(player, profile)
		return deepCopyProfile(profile)
	end
	return nil
end

GetProfileRemote.OnServerInvoke = function(player: Player): PlayerProfile?
	local profile = activeProfiles[player.UserId]
	if profile then
		harvestLivePlayerAttributesBeforeSave(player, profile)
		return deepCopyProfile(profile)
	end
	return nil
end

local function applyPatchTable(profile: PlayerProfile, patch: { [string]: any })
	-- First process unlock sets so subsequent Equip* fields in the same patch see newly unlocked items
	for _, vehPatch in ipairs({ patch.UnlockedVehicles, patch.OwnedVehicles }) do
		if vehPatch ~= nil then
			for vehId, unlocked in pairs(parseUnlockedVehicles(vehPatch)) do
				if unlocked then
					profile.UnlockedVehicles[vehId] = true
					profile.OwnedVehicles[vehId] = true
				end
			end
		end
	end
	for _, gadPatch in ipairs({ patch.UnlockedGadgets, patch.OwnedGadgets }) do
		if gadPatch ~= nil then
			for gid, unlocked in pairs(parseUnlockedGadgets(gadPatch)) do
				if unlocked then
					profile.UnlockedGadgets[gid] = true
					profile.OwnedGadgets[gid] = true
				end
			end
		end
	end
	if patch.OwnedWeapons ~= nil then
		for wid, owned in pairs(parseOwnedWeapons(patch.OwnedWeapons)) do
			if owned then
				profile.OwnedWeapons[wid] = true
			end
		end
	end
	if patch.OwnedArmorVests ~= nil then
		for avid, owned in pairs(parseOwnedArmorVests(patch.OwnedArmorVests)) do
			if owned then
				profile.OwnedArmorVests[avid] = true
			end
		end
	end

	for k, v in pairs(patch) do
		if k == "Cash" and type(v) == "number" then
			profile.Cash = math.max(0, math.floor(v))
		elseif k == "ChaosScore" and type(v) == "number" then
			profile.ChaosScore = math.max(0, math.floor(v))
			profile.HighScore = math.max(profile.HighScore, profile.ChaosScore)
		elseif k == "HighScore" and type(v) == "number" then
			profile.HighScore = math.max(profile.HighScore, math.floor(v))
		elseif k == "MaxCombo" and type(v) == "number" then
			profile.MaxCombo = math.max(profile.MaxCombo, math.floor(v))
		elseif (k == "TotalDestructions" or k == "TotalSmashed") and type(v) == "number" then
			local best = math.max(profile.TotalDestructions, profile.TotalSmashed, math.floor(v))
			profile.TotalDestructions = best
			profile.TotalSmashed = best
		elseif k == "CopTakedowns" and type(v) == "number" then
			profile.CopTakedowns = math.max(profile.CopTakedowns, math.floor(v))
		elseif (k == "Rebirths" or k == "RebirthCount") and type(v) == "number" then
			profile.Rebirths = math.max(profile.Rebirths, math.floor(v))
		elseif k == "MissionsCompleted" and type(v) == "number" then
			profile.MissionsCompleted = math.max(profile.MissionsCompleted, math.floor(v))
			profile.TotalWavesCleared = math.max(profile.TotalWavesCleared, profile.MissionsCompleted)
			profile.AlienWavesCleared = profile.TotalWavesCleared
			local nextWave = (profile.MissionsCompleted % MAX_CAMPAIGN_WAVES) + 1
			profile.MissionNumber = math.max(profile.MissionNumber, nextWave)
			profile.MainMissionIndex = math.max(profile.MainMissionIndex, nextWave)
			profile.AlienWaveNumber = math.max(profile.AlienWaveNumber, nextWave)
			profile.StoryChapterNumber = math.max(profile.StoryChapterNumber, nextWave)
		elseif k == "MainMissionIndex" and type(v) == "number" then
			local idx = math.clamp(math.floor(v), 1, MAX_CAMPAIGN_WAVES)
			profile.MainMissionIndex = math.max(profile.MainMissionIndex, idx)
			profile.MissionNumber = math.max(profile.MissionNumber, idx)
			profile.AlienWaveNumber = math.max(profile.AlienWaveNumber, idx)
			profile.StoryChapterNumber = math.max(profile.StoryChapterNumber, idx)
		elseif k == "MissionNumber" and type(v) == "number" then
			local m = math.clamp(math.floor(v), 1, MAX_CAMPAIGN_WAVES)
			profile.MissionNumber = math.max(profile.MissionNumber, m)
			profile.MainMissionIndex = math.max(profile.MainMissionIndex, m)
			profile.AlienWaveNumber = math.max(profile.AlienWaveNumber, m)
			profile.StoryChapterNumber = math.max(profile.StoryChapterNumber, m)
		elseif k == "AlienWaveNumber" and type(v) == "number" then
			local w = math.max(1, math.floor(v))
			profile.AlienWaveNumber = math.max(profile.AlienWaveNumber, w)
			local clampedM = math.clamp(w, 1, MAX_CAMPAIGN_WAVES)
			profile.MissionNumber = math.max(profile.MissionNumber, clampedM)
			profile.MainMissionIndex = math.max(profile.MainMissionIndex, clampedM)
			profile.StoryChapterNumber = math.max(profile.StoryChapterNumber, clampedM)
		elseif k == "MissionStep" and type(v) == "number" then
			profile.MissionStep = math.clamp(math.floor(v), 1, 3)
		elseif k == "StoryChapterNumber" and type(v) == "number" then
			profile.StoryChapterNumber = math.clamp(math.floor(v), 1, MAX_CAMPAIGN_WAVES)
		elseif k == "StoryLiberatedCount" and type(v) == "number" then
			profile.StoryLiberatedCount = math.max(profile.StoryLiberatedCount, math.floor(v))
		elseif k == "ChampionshipsCompleted" and type(v) == "number" then
			profile.ChampionshipsCompleted = math.max(profile.ChampionshipsCompleted, math.floor(v))
		elseif k == "TotalAliensDefeated" and type(v) == "number" then
			profile.TotalAliensDefeated = math.max(profile.TotalAliensDefeated, math.floor(v))
		elseif k == "TotalBossesDefeated" and type(v) == "number" then
			profile.TotalBossesDefeated = math.max(profile.TotalBossesDefeated, math.floor(v))
		elseif k == "TotalCitizensSaved" and type(v) == "number" then
			profile.TotalCitizensSaved = math.max(profile.TotalCitizensSaved, math.floor(v))
		elseif (k == "TotalWavesCleared" or k == "AlienWavesCleared") and type(v) == "number" then
			local bestW = math.max(profile.TotalWavesCleared, profile.AlienWavesCleared, math.floor(v))
			profile.TotalWavesCleared = bestW
			profile.AlienWavesCleared = bestW
		elseif k == "TotalSideChaptersCleared" and type(v) == "number" then
			profile.TotalSideChaptersCleared = math.max(profile.TotalSideChaptersCleared, math.floor(v))
			profile.SideStoryProgress.TotalChaptersCleared = math.max(
				profile.SideStoryProgress.TotalChaptersCleared,
				profile.TotalSideChaptersCleared
			)
		elseif k == "Level" and type(v) == "number" then
			profile.Level = math.clamp(math.floor(v), 1, MAX_PLAYER_LEVEL)
		elseif k == "XP" and type(v) == "number" then
			profile.XP = math.max(0, math.floor(v))
		elseif k == "TotalXP" and type(v) == "number" then
			profile.TotalXP = math.max(profile.TotalXP, math.floor(v))
		elseif (k == "EquippedVehicle" or k == "SelectedVehicle") and type(v) == "string" then
			local canonical = normalizeAnyVehicleId(v)
			if profile.UnlockedVehicles[canonical] then
				profile.EquippedVehicle = canonical
			end
		elseif (k == "EquippedActiveGadget" or k == "EquipActiveGadget" or k == "ActiveGadget") and type(v) == "string" then
			profile.EquippedActiveGadget = sanitizeEquippedGadget(v, "Active", profile.UnlockedGadgets)
			profile.EquippedGadget = if profile.EquippedActiveGadget ~= "" then profile.EquippedActiveGadget else profile.EquippedPassiveGadget
		elseif (k == "EquippedPassiveGadget" or k == "EquipPassiveGadget" or k == "EquippedPassiveMod" or k == "PassiveGadget") and type(v) == "string" then
			profile.EquippedPassiveGadget = sanitizeEquippedGadget(v, "Passive", profile.UnlockedGadgets)
			profile.EquippedGadget = if profile.EquippedActiveGadget ~= "" then profile.EquippedActiveGadget else profile.EquippedPassiveGadget
		elseif k == "EquippedGadget" and type(v) == "string" then
			local asAct = sanitizeEquippedGadget(v, "Active", profile.UnlockedGadgets)
			local asPas = sanitizeEquippedGadget(v, "Passive", profile.UnlockedGadgets)
			if asAct ~= "" then
				profile.EquippedActiveGadget = asAct
			elseif asPas ~= "" then
				profile.EquippedPassiveGadget = asPas
			end
			profile.EquippedGadget = if profile.EquippedActiveGadget ~= "" then profile.EquippedActiveGadget else profile.EquippedPassiveGadget
		elseif (k == "VehiclePaintIndex" or k == "SelectedPaint") and type(v) == "number" then
			local idx = math.clamp(math.floor(v), 1, PAINT_COUNT)
			profile.VehiclePaintIndex = idx
			profile.SelectedPaint = idx
		elseif k == "UnlockedPaints" and (type(v) == "table" or type(v) == "string") then
			for pk, pv in pairs(parseNumberSet(v, 1, PAINT_COUNT, { 1, 2, 3 })) do
				if pv then
					profile.UnlockedPaints[pk] = true
				end
			end
		elseif k == "VehicleFinish" and type(v) == "string" then
			profile.VehicleFinish = normalizeFinishId(v)
		elseif k == "UnlockedFinishes" and (type(v) == "table" or type(v) == "string") then
			for fk, fv in pairs(parseFinishSet(v)) do
				if fv then
					profile.UnlockedFinishes[fk] = true
				end
			end
		elseif k == "VehicleRimIndex" and type(v) == "number" then
			profile.VehicleRimIndex = math.clamp(math.floor(v), 1, RIM_COUNT)
		elseif k == "UnlockedRims" and (type(v) == "table" or type(v) == "string") then
			for rk, rv in pairs(parseNumberSet(v, 1, RIM_COUNT, { 1 })) do
				if rv then
					profile.UnlockedRims[rk] = true
				end
			end
		elseif k == "VehicleUnderglowIndex" and type(v) == "number" then
			profile.VehicleUnderglowIndex = math.clamp(math.floor(v), 0, MAX_UNDERGLOW_INDEX)
		elseif k == "UnlockedUnderglows" and (type(v) == "table" or type(v) == "string") then
			for uk, uv in pairs(parseNumberSet(v, 0, MAX_UNDERGLOW_INDEX, { 0 })) do
				if uv then
					profile.UnlockedUnderglows[uk] = true
				end
			end
		elseif k == "VehicleCustomizations" and (type(v) == "table" or type(v) == "string") then
			for vid, entry in pairs(parseVehicleCustomizations(v)) do
				profile.VehicleCustomizations[vid] = entry
			end
		elseif k == "UnlockedAvatarItems" and (type(v) == "table" or type(v) == "string") then
			for ak, av in pairs(parseAvatarUnlocked(v)) do
				if av then
					profile.UnlockedAvatarItems[ak] = true
				end
			end
		elseif k == "AvatarLoadout" and (type(v) == "table" or type(v) == "string") then
			for lk, lv in pairs(parseAvatarLoadout(v)) do
				profile.AvatarLoadout[lk] = lv
			end
			profile.AvatarOutfit = tostring(profile.AvatarLoadout.Outfit or profile.AvatarOutfit or "")
			profile.HasCustomizedCharacter = true
		elseif k == "AvatarOutfit" and type(v) == "string" and v ~= "" then
			profile.AvatarLoadout.Outfit = v
			profile.AvatarOutfit = v
			profile.UnlockedAvatarItems[v] = true
			profile.HasCustomizedCharacter = true
		elseif k == "HasCustomizedCharacter" and type(v) == "boolean" then
			profile.HasCustomizedCharacter = profile.HasCustomizedCharacter or v
		elseif k == "OwnedPasses" and (type(v) == "table" or type(v) == "string") then
			for pk, pv in pairs(parseStringBoolMap(v)) do
				if pv then
					profile.OwnedPasses[pk] = true
				end
			end
		elseif k == "ShowCreatorOnStartup" and type(v) == "boolean" then
			profile.ShowCreatorOnStartup = v
		elseif (k == "TutorialComplete" or k == "TutorialCompleted") and v == true then
			profile.TutorialComplete = true
			profile.HasSeenOpeningStory = true
		elseif k == "HasSeenOpeningStory" and v == true then
			profile.HasSeenOpeningStory = true
		elseif k == "IntroCinemaSeenVersion" and type(v) == "number" then
			profile.IntroCinemaSeenVersion = math.max(tonumber(profile.IntroCinemaSeenVersion) or 0, math.floor(v))
			if profile.IntroCinemaSeenVersion > 0 then
				profile.HasSeenOpeningStory = true
			end
		elseif k == "EquippedWeapon" and type(v) == "string" then
			local resolvedWep = resolveWeaponId(v)
			if resolvedWep and profile.OwnedWeapons[resolvedWep] == true then
				profile.EquippedWeapon = resolvedWep
			end
		elseif k == "EquippedArmorVest" and type(v) == "string" then
			local resolvedVest = resolveArmorVestId(v)
			if resolvedVest and profile.OwnedArmorVests[resolvedVest] == true then
				profile.EquippedArmorVest = resolvedVest
			end
			profile.BestVestTier = computeBestOwnedVestTier(profile.OwnedArmorVests, profile.EquippedArmorVest, profile.BestVestTier)
		elseif k == "BestVestTier" and type(v) == "number" then
			profile.BestVestTier = math.clamp(math.max(profile.BestVestTier, math.floor(v)), 1, 10)
		elseif (k == "ClaimedLevelMilestones" or k == "ClaimedLevelCrates" or k == "ClaimedMilestones") and (type(v) == "table" or type(v) == "string") then
			for mid, ok in pairs(parseStringBoolMap(v)) do
				if ok then
					profile.ClaimedLevelMilestones[mid] = true
					profile.ClaimedLevelCrates[mid] = true
					profile.ClaimedMilestones[mid] = true
				end
			end
		elseif (k == "ClaimedAchievements" or k == "UnlockedAwards") and (type(v) == "table" or type(v) == "string") then
			for aid, ok in pairs(parseStringBoolMap(v)) do
				if ok then
					profile.ClaimedAchievements[aid] = true
					profile.UnlockedAwards[aid] = true
				end
			end
		elseif (k == "SideStoryProgress" or k == "SideStoryArcsJson") and (type(v) == "table" or type(v) == "string") then
			local incoming = parseSideStoryProgress(v)
			if type(v) == "table" and type((v :: any).ActiveArcId) == "string" then
				profile.SideStoryProgress.ActiveArcId = incoming.ActiveArcId
			end
			for arcId, ch in pairs(incoming.ArcChapters) do
				local curCh = tonumber(profile.SideStoryProgress.ArcChapters[arcId]) or 1
				profile.SideStoryProgress.ArcChapters[arcId] = math.max(curCh, ch)
			end
			for arcId, done in pairs(incoming.CompletedArcs) do
				if done then
					profile.SideStoryProgress.CompletedArcs[arcId] = true
				end
			end
			profile.SideStoryProgress.TotalChaptersCleared = math.max(
				profile.SideStoryProgress.TotalChaptersCleared,
				incoming.TotalChaptersCleared
			)
			profile.TotalSideChaptersCleared = math.max(
				profile.TotalSideChaptersCleared,
				profile.SideStoryProgress.TotalChaptersCleared
			)
			local okS, sJson = pcall(function()
				return HttpService:JSONEncode(profile.SideStoryProgress)
			end)
			if okS then
				profile.SideStoryArcsJson = sJson
			end
		elseif k == "SavedWorldPos" then
			local parsedPos = parseSavedWorldPos(v)
			if parsedPos then
				profile.SavedWorldPos = parsedPos
			end
		elseif k == "LastDistrictId" and type(v) == "string" and v ~= "" then
			profile.LastDistrictId = v
		elseif k == "LastSafeShelterId" and type(v) == "string" and v ~= "" then
			profile.LastSafeShelterId = v
		elseif k == "AlienCores" and type(v) == "number" then
			profile.AlienCores = math.max(0, math.floor(v))
		elseif k == "DefenderShieldLevel" and type(v) == "number" then
			local clampedDef = math.clamp(math.floor(v), 1, 20)
			profile.DefenderShieldLevel = clampedDef
			profile.ShieldCoreLevel = clampedDef - 1
		elseif (k == "ShieldCoreLevel" or k == "Upgrade_ShieldCore") and type(v) == "number" then
			local steps = math.clamp(math.max(0, math.floor(v)), 0, 19)
			profile.ShieldCoreLevel = steps
			profile.DefenderShieldLevel = steps + 1
		elseif k == "CoachV15Completed" and type(v) == "boolean" then
			profile.CoachV15Completed = v
		elseif k == "DailyRewardDay" and type(v) == "number" then
			profile.DailyRewardDay = math.clamp(math.floor(v), 1, 7)
		elseif k == "FreeGiftClaimed" and type(v) == "boolean" then
			profile.FreeGiftClaimed = v
		elseif k == "OwnedSupplyBoxes" and type(v) == "number" then
			profile.OwnedSupplyBoxes = math.max(0, math.floor(v))
		elseif k == "Upgrades" and type(v) == "table" then
			for track, lvl in pairs(v) do
				if type(track) == "string" then
					setUpgradeTrackOnProfile(profile.Upgrades, track, lvl)
				end
			end
		end
	end

	profile.VehicleCustomizations[profile.EquippedVehicle] = {
		Paint = profile.VehiclePaintIndex,
		Finish = profile.VehicleFinish,
		Rims = profile.VehicleRimIndex,
		Underglow = profile.VehicleUnderglowIndex,
	}
end

local function handleExternalProfileUpdate(player: Player, keyOrTable: any, value: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	if player:GetAttribute("DataLoaded") ~= true then
		return
	end
	local profile = activeProfiles[player.UserId]
	if not profile then
		return
	end

	if type(keyOrTable) == "table" then
		applyPatchTable(profile, keyOrTable)
	elseif type(keyOrTable) == "string" then
		if keyOrTable == "UnlockVehicle" and type(value) == "string" then
			local canonical = resolveAnyVehicleId(value)
			if canonical then
				profile.UnlockedVehicles[canonical] = true
				profile.OwnedVehicles[canonical] = true
			end
		elseif keyOrTable == "UnlockAndEquipVehicle" and type(value) == "string" then
			local canonical = resolveAnyVehicleId(value)
			if canonical then
				profile.UnlockedVehicles[canonical] = true
				profile.OwnedVehicles[canonical] = true
				profile.EquippedVehicle = canonical
			end
		elseif keyOrTable == "EquipVehicle" and type(value) == "string" then
			local canonical = normalizeAnyVehicleId(value)
			if profile.UnlockedVehicles[canonical] then
				profile.EquippedVehicle = canonical
			end
		elseif keyOrTable == "UnlockGadget" and type(value) == "string" then
			local cfg = GameConfig.GetGadget(value)
			if cfg then
				local gid = tostring(cfg.Id)
				profile.UnlockedGadgets[gid] = true
				profile.OwnedGadgets[gid] = true
			end
		elseif keyOrTable == "UnlockAndEquipGadget" and type(value) == "string" then
			local cfg = GameConfig.GetGadget(value)
			if cfg then
				local gid = tostring(cfg.Id)
				profile.UnlockedGadgets[gid] = true
				profile.OwnedGadgets[gid] = true
				if cfg.Slot == "Active" then
					profile.EquippedActiveGadget = gid
				else
					profile.EquippedPassiveGadget = gid
				end
				profile.EquippedGadget = if profile.EquippedActiveGadget ~= "" then profile.EquippedActiveGadget else profile.EquippedPassiveGadget
			end
		elseif keyOrTable == "EquipActiveGadget" and type(value) == "string" then
			profile.EquippedActiveGadget = sanitizeEquippedGadget(value, "Active", profile.UnlockedGadgets)
			profile.EquippedGadget = if profile.EquippedActiveGadget ~= "" then profile.EquippedActiveGadget else profile.EquippedPassiveGadget
		elseif keyOrTable == "EquipPassiveGadget" and type(value) == "string" then
			profile.EquippedPassiveGadget = sanitizeEquippedGadget(value, "Passive", profile.UnlockedGadgets)
			profile.EquippedGadget = if profile.EquippedActiveGadget ~= "" then profile.EquippedActiveGadget else profile.EquippedPassiveGadget
		elseif keyOrTable == "EquipGadget" and type(value) == "string" then
			local cfg = GameConfig.GetGadget(value)
			if cfg then
				local gid = tostring(cfg.Id)
				if profile.UnlockedGadgets[gid] == true then
					if cfg.Slot == "Active" then
						profile.EquippedActiveGadget = gid
					else
						profile.EquippedPassiveGadget = gid
					end
					profile.EquippedGadget = if profile.EquippedActiveGadget ~= "" then profile.EquippedActiveGadget else profile.EquippedPassiveGadget
				end
			end
		elseif keyOrTable == "UnequipGadget" and type(value) == "string" then
			local lower = string.lower(value)
			if lower == "active" or profile.EquippedActiveGadget == value then
				profile.EquippedActiveGadget = ""
			end
			if lower == "passive" or profile.EquippedPassiveGadget == value then
				profile.EquippedPassiveGadget = ""
			end
			profile.EquippedGadget = if profile.EquippedActiveGadget ~= "" then profile.EquippedActiveGadget else profile.EquippedPassiveGadget
		elseif (keyOrTable == "SelectedPaint" or keyOrTable == "VehiclePaintIndex") and type(value) == "number" then
			local idx = math.clamp(math.floor(value), 1, PAINT_COUNT)
			profile.UnlockedPaints[idx] = true
			profile.VehiclePaintIndex = idx
			profile.SelectedPaint = idx
			profile.VehicleCustomizations[profile.EquippedVehicle] = {
				Paint = profile.VehiclePaintIndex,
				Finish = profile.VehicleFinish,
				Rims = profile.VehicleRimIndex,
				Underglow = profile.VehicleUnderglowIndex,
			}
		elseif keyOrTable == "UnlockPaint" and type(value) == "number" then
			local idx = math.clamp(math.floor(value), 1, PAINT_COUNT)
			profile.UnlockedPaints[idx] = true
			profile.VehiclePaintIndex = idx
			profile.SelectedPaint = idx
			profile.VehicleCustomizations[profile.EquippedVehicle] = {
				Paint = profile.VehiclePaintIndex,
				Finish = profile.VehicleFinish,
				Rims = profile.VehicleRimIndex,
				Underglow = profile.VehicleUnderglowIndex,
			}
		elseif (keyOrTable == "VehicleFinish" or keyOrTable == "UnlockFinish") and type(value) == "string" then
			local fid = normalizeFinishId(value)
			profile.UnlockedFinishes[fid] = true
			profile.VehicleFinish = fid
			profile.VehicleCustomizations[profile.EquippedVehicle] = {
				Paint = profile.VehiclePaintIndex,
				Finish = profile.VehicleFinish,
				Rims = profile.VehicleRimIndex,
				Underglow = profile.VehicleUnderglowIndex,
			}
		elseif (keyOrTable == "VehicleRimIndex" or keyOrTable == "UnlockRim") and type(value) == "number" then
			local idx = math.clamp(math.floor(value), 1, RIM_COUNT)
			profile.UnlockedRims[idx] = true
			profile.VehicleRimIndex = idx
			profile.VehicleCustomizations[profile.EquippedVehicle] = {
				Paint = profile.VehiclePaintIndex,
				Finish = profile.VehicleFinish,
				Rims = profile.VehicleRimIndex,
				Underglow = profile.VehicleUnderglowIndex,
			}
		elseif (keyOrTable == "VehicleUnderglowIndex" or keyOrTable == "UnlockUnderglow") and type(value) == "number" then
			local idx = math.clamp(math.floor(value), 0, MAX_UNDERGLOW_INDEX)
			profile.UnlockedUnderglows[idx] = true
			profile.VehicleUnderglowIndex = idx
			profile.VehicleCustomizations[profile.EquippedVehicle] = {
				Paint = profile.VehiclePaintIndex,
				Finish = profile.VehicleFinish,
				Rims = profile.VehicleRimIndex,
				Underglow = profile.VehicleUnderglowIndex,
			}
		elseif keyOrTable == "CustomizeVehicle" and type(value) == "table" then
			applyPatchTable(profile, value)
		elseif keyOrTable == "UpgradeTrack" and type(value) == "table" then
			local rawTrack = tostring(value.Track or "")
			setUpgradeTrackOnProfile(profile.Upgrades, rawTrack, value.Level)
		elseif keyOrTable == "UnlockWeapon" and type(value) == "string" then
			local resolvedWep = resolveWeaponId(value)
			if resolvedWep then
				profile.OwnedWeapons[resolvedWep] = true
			end
		elseif keyOrTable == "UnlockAndEquipWeapon" and type(value) == "string" then
			local resolvedWep = resolveWeaponId(value)
			if resolvedWep then
				profile.OwnedWeapons[resolvedWep] = true
				profile.EquippedWeapon = resolvedWep
			end
		elseif keyOrTable == "EquipWeapon" and type(value) == "string" then
			local resolvedWep = resolveWeaponId(value)
			if resolvedWep and profile.OwnedWeapons[resolvedWep] == true then
				profile.EquippedWeapon = resolvedWep
			end
		elseif keyOrTable == "UnlockArmorVest" and type(value) == "string" then
			local resolvedVest = resolveArmorVestId(value)
			if resolvedVest then
				profile.OwnedArmorVests[resolvedVest] = true
				profile.BestVestTier = computeBestOwnedVestTier(profile.OwnedArmorVests, profile.EquippedArmorVest, profile.BestVestTier)
			end
		elseif keyOrTable == "UnlockAndEquipArmorVest" and type(value) == "string" then
			local resolvedVest = resolveArmorVestId(value)
			if resolvedVest then
				profile.OwnedArmorVests[resolvedVest] = true
				profile.EquippedArmorVest = resolvedVest
				profile.BestVestTier = computeBestOwnedVestTier(profile.OwnedArmorVests, profile.EquippedArmorVest, profile.BestVestTier)
			end
		elseif keyOrTable == "EquipArmorVest" and type(value) == "string" then
			local resolvedVest = resolveArmorVestId(value)
			if resolvedVest and profile.OwnedArmorVests[resolvedVest] == true then
				profile.EquippedArmorVest = resolvedVest
				profile.BestVestTier = computeBestOwnedVestTier(profile.OwnedArmorVests, profile.EquippedArmorVest, profile.BestVestTier)
			end
		elseif (keyOrTable == "MarkLevelMilestoneClaimed" or keyOrTable == "MarkLevelCrateClaimed") and type(value) == "string" and value ~= "" then
			profile.ClaimedLevelMilestones[value] = true
			profile.ClaimedLevelCrates[value] = true
			profile.ClaimedMilestones[value] = true
		elseif (keyOrTable == "MarkAchievementClaimed" or keyOrTable == "MarkAwardUnlocked") and type(value) == "string" and value ~= "" then
			profile.ClaimedAchievements[value] = true
			profile.UnlockedAwards[value] = true
		elseif keyOrTable == "SetActiveSideStoryArc" and type(value) == "string" and value ~= "" then
			for _, arcId in ipairs(CANONICAL_SIDE_STORY_ARC_IDS) do
				if string.lower(arcId) == string.lower(value) then
					profile.SideStoryProgress.ActiveArcId = arcId
					break
				end
			end
			local okS, sJson = pcall(function()
				return HttpService:JSONEncode(profile.SideStoryProgress)
			end)
			if okS then
				profile.SideStoryArcsJson = sJson
			end
		elseif keyOrTable == "UpdateSideStoryProgress" and type(value) == "table" then
			applyPatchTable(profile, { SideStoryProgress = value })
		elseif keyOrTable == "AddAlienCores" and type(value) == "number" then
			profile.AlienCores = math.max(0, math.floor(profile.AlienCores + value))
		elseif keyOrTable == "SetAlienCores" and type(value) == "number" then
			profile.AlienCores = math.max(0, math.floor(value))
		elseif keyOrTable == "UpgradeDefenderShield" and type(value) == "number" then
			local clampedDef = math.clamp(math.floor(value), 1, 20)
			profile.DefenderShieldLevel = clampedDef
			profile.ShieldCoreLevel = clampedDef - 1
		elseif (keyOrTable == "UpgradeShieldCore" or keyOrTable == "ShieldCoreLevel") and type(value) == "number" then
			local steps = math.clamp(math.max(0, math.floor(value)), 0, 19)
			profile.ShieldCoreLevel = steps
			profile.DefenderShieldLevel = steps + 1
		else
			applyPatchTable(profile, { [keyOrTable] = value })
		end
	end

	dirtyFlags[player.UserId] = true
	applyProfileToPlayer(player, profile, false)
	PlayerDataUpdatedEvent:Fire(player, deepCopyProfile(profile))
	scheduleImportantDirtySave(player)
end

UpdatePlayerDataEvent.Event:Connect(handleExternalProfileUpdate)
FolderUpdatePlayerDataEvent.Event:Connect(handleExternalProfileUpdate)

SavePlayerDataEvent.Event:Connect(function(player: Player)
	if typeof(player) == "Instance" and player:IsA("Player") then
		local userId = player.UserId
		local sinceLast = os.clock() - (lastSaveClockByUser[userId] or -999)
		if sinceLast >= DEBOUNCED_SAVE_DELAY then
			task.spawn(savePlayerProfile, player, false)
		else
			scheduleImportantDirtySave(player)
		end
	end
end)

local function handleAwardAlienCores(player: Player, deltaCores: any, skipMultiplierOrReason: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or not player.Parent then
		return
	end
	local delta = math.floor(tonumber(deltaCores) or 0)
	if delta == 0 then
		return
	end
	if delta > 0 and skipMultiplierOrReason ~= true and tostring(skipMultiplierOrReason or "") ~= "RobuxGrant" then
		if player:GetAttribute("DoubleCoresPass") == true or player:GetAttribute("Pass_DoubleCoresPass") == true then
			delta *= 2
		end
	end

	local userId = player.UserId
	local profile = activeProfiles[userId]
	if profile and player:GetAttribute("DataLoaded") == true then
		captureAttributesIntoProfile(player, profile, nil)
		profile.AlienCores = math.max(0, profile.AlienCores + delta)
		dirtyFlags[userId] = true
		isApplyingProfileToPlayer[userId] = true
		player:SetAttribute("AlienCores", profile.AlienCores)
		isApplyingProfileToPlayer[userId] = false
		scheduleImportantDirtySave(player)
	else
		local cur = math.max(0, math.floor(tonumber(player:GetAttribute("AlienCores")) or 0))
		player:SetAttribute("AlienCores", math.max(0, cur + delta))
	end
end

AwardAlienCoresBindable.Event:Connect(handleAwardAlienCores)
FolderAwardAlienCoresBindable.Event:Connect(handleAwardAlienCores)

local serverCutsceneSafetyTokens: { [number]: number } = {}

Remotes.GetEvent("MarkIntroCinemaSeen").OnServerEvent:Connect(function(player: Player, ver: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or not player.Parent then
		return
	end
	local userId = player.UserId
	if ver == "CutsceneStarted" or ver == true then
		local nextTok = (serverCutsceneSafetyTokens[userId] or 0) + 1
		serverCutsceneSafetyTokens[userId] = nextTok
		if player:GetAttribute("StoryCutscenePlaying") ~= true then
			player:SetAttribute("StoryCutscenePlaying", true)
		end
		task.delay(16.0, function()
			if serverCutsceneSafetyTokens[userId] == nextTok and player.Parent == Players then
				if player:GetAttribute("StoryCutscenePlaying") == true then
					player:SetAttribute("StoryCutscenePlaying", false)
				end
			end
		end)
		return
	elseif ver == "CutsceneEnded" or ver == false then
		serverCutsceneSafetyTokens[userId] = (serverCutsceneSafetyTokens[userId] or 0) + 1
		if player:GetAttribute("StoryCutscenePlaying") ~= false then
			player:SetAttribute("StoryCutscenePlaying", false)
		end
		return
	end
	local profile = activeProfiles[userId]
	local requestedVer = math.floor(math.clamp(tonumber(ver) or 18, 1, 99))
	local seenVer = requestedVer
	if profile then
		seenVer = math.max(tonumber(profile.IntroCinemaSeenVersion) or 0, requestedVer)
		profile.IntroCinemaSeenVersion = seenVer
		profile.HasSeenOpeningStory = true
		dirtyFlags[userId] = true
		scheduleImportantDirtySave(player)
	else
		seenVer = math.max(tonumber(player:GetAttribute("IntroCinemaSeenVersion")) or 0, requestedVer)
	end
	isApplyingProfileToPlayer[userId] = true
	player:SetAttribute("IntroCinemaSeenVersion", seenVer)
	player:SetAttribute("HasSeenOpeningStory", true)
	isApplyingProfileToPlayer[userId] = false
end)

--------------------------------------------------------------------------------
-- Player Lifecycle Management
--------------------------------------------------------------------------------
local function onPlayerAdded(player: Player)
	player:SetAttribute("DataLoaded", false)
	player:SetAttribute("ShowCreatorOnStartup", false)

	local ls = ensureLeaderstats(player)
	if player:GetAttribute("Cash") == nil then
		player:SetAttribute("Cash", STARTING_CASH)
	end
	do
		local initDefLvl, initCoreSteps, initMaxShield = resolvePlayerShieldLevels(player, nil)
		if player:GetAttribute("DefenderShieldLevel") == nil then
			player:SetAttribute("DefenderShieldLevel", initDefLvl)
		end
		if player:GetAttribute("ShieldCoreLevel") == nil then
			player:SetAttribute("ShieldCoreLevel", initCoreSteps)
		end
		player:SetAttribute("DefenderMaxShield", initMaxShield)
		local existingShield = tonumber(player:GetAttribute("DefenderShield"))
		player:SetAttribute(
			"DefenderShield",
			if existingShield ~= nil then math.clamp(existingShield, 0, initMaxShield) else initMaxShield
		)
	end
	local cashVal = ls:FindFirstChild("Cash")
	if cashVal and cashVal:IsA("IntValue") and cashVal.Value <= 0 then
		cashVal.Value = STARTING_CASH
	end

	local profile = loadPlayerProfile(player)
	if not player.Parent then
		return
	end
	local preLoadIntroSeen = tonumber(player:GetAttribute("IntroCinemaSeenVersion"))
	if preLoadIntroSeen ~= nil and preLoadIntroSeen > (tonumber(profile.IntroCinemaSeenVersion) or 0) then
		profile.IntroCinemaSeenVersion = math.floor(preLoadIntroSeen)
		profile.HasSeenOpeningStory = true
	end

	activeProfiles[player.UserId] = profile
	dirtyFlags[player.UserId] = false

	-- Hydrate all attributes first, then flip DataLoaded = true at the end of applyProfileToPlayer
	applyProfileToPlayer(player, profile, true)
	attachAttributeWatchers(player)

	-- Fire PlayerDataLoadedEvent AFTER all attributes & DataLoaded == true are published
	local snapshot = deepCopyProfile(profile)
	PlayerDataLoadedEvent:Fire(player, snapshot)
	FolderPlayerDataLoadedEvent:Fire(player, snapshot)
end

local function onPlayerRemoving(player: Player)
	local userId = player.UserId
	local conns = attributeConnections[userId]
	if conns then
		for _, conn in ipairs(conns) do
			conn:Disconnect()
		end
		attributeConnections[userId] = nil
	end
	savePlayerProfile(player, true)
	isApplyingProfileToPlayer[userId] = nil
	wasInsideShelter[userId] = nil
	lastShelterSaveClock[userId] = nil
	lastSaveClockByUser[userId] = nil
	pendingDebouncedSave[userId] = nil
	saveInFlightByUser[userId] = nil
	queuedSaveAfterFlight[userId] = nil
	hasRestoredWorldPosThisSession[userId] = nil
	isAwaitingFirstDeployRestore[userId] = nil
end

for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, player)
end
Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)

--------------------------------------------------------------------------------
-- Public Release Creator Hub Analytics Funnel & In-Game Player Feedback Store
--------------------------------------------------------------------------------
local FEEDBACK_DATASTORE_NAME = "WOD_PlayerFeedback_v1"
local FEEDBACK_TopicsWhitelist: { [string]: boolean } = {
	["LOVE THE ACTION"] = true,
	["ALIENS & BOSSES"] = true,
	["GUNS & VESTS"] = true,
	["CARS & DRIVING"] = true,
	["TOO HARD / EASY"] = true,
	["FOUND A BUG"] = true,
}
local lastFeedbackSubmitClock: { [number]: number } = {}
local loggedFunnelSteps: { [number]: { [number]: boolean } } = {}

local function logOnboardingStepSafe(player: Player, stepNum: number, stepName: string)
	local uid = player.UserId
	if not loggedFunnelSteps[uid] then
		loggedFunnelSteps[uid] = {}
	end
	if loggedFunnelSteps[uid][stepNum] then
		return
	end
	loggedFunnelSteps[uid][stepNum] = true
	pcall(function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, stepNum, stepName)
	end)
end

local function attachReleaseAnalyticsTrackers(player: Player)
	logOnboardingStepSafe(player, 1, "JoinedServer")
	player:GetAttributeChangedSignal("HomeMenuActive"):Connect(function()
		if player:GetAttribute("HomeMenuActive") == false then
			logOnboardingStepSafe(player, 2, "StartedDefending")
		end
	end)
	player:GetAttributeChangedSignal("TotalWavesCleared"):Connect(function()
		local cleared = tonumber(player:GetAttribute("TotalWavesCleared")) or 0
		if cleared >= 1 then
			logOnboardingStepSafe(player, 3, "FirstWaveCleared")
		end
		if cleared > 0 then
			pcall(function()
				AnalyticsService:LogCustomEvent(player, "WaveCleared", cleared)
			end)
		end
	end)
	player:GetAttributeChangedSignal("EquippedWeapon"):Connect(function()
		local wep = tostring(player:GetAttribute("EquippedWeapon") or "")
		if wep ~= "" and wep ~= "StarterBlaster" then
			logOnboardingStepSafe(player, 4, "EquippedNewWeapon")
		end
	end)
	player:GetAttributeChangedSignal("EquippedArmorVest"):Connect(function()
		local vest = tostring(player:GetAttribute("EquippedArmorVest") or "")
		if vest ~= "" and vest ~= "StarterTacShirt" then
			logOnboardingStepSafe(player, 5, "EquippedArmorVest")
		end
	end)
end

for _, plr in ipairs(Players:GetPlayers()) do
	task.spawn(attachReleaseAnalyticsTrackers, plr)
end
Players.PlayerAdded:Connect(attachReleaseAnalyticsTrackers)
Players.PlayerRemoving:Connect(function(plr: Player)
	lastFeedbackSubmitClock[plr.UserId] = nil
	loggedFunnelSteps[plr.UserId] = nil
end)

do
	local submitFeedbackRemote = Remotes.GetFunction("SubmitPlayerFeedback")
	local feedbackStore: DataStore? = nil
	if not (RunService:IsStudio() and usingInMemoryFallback) then
		pcall(function()
			feedbackStore = DataStoreService:GetDataStore(FEEDBACK_DATASTORE_NAME)
		end)
	end

	submitFeedbackRemote.OnServerInvoke = function(player: Player, rawPayload: any)
		local uid = player.UserId
		local now = os.clock()
		if lastFeedbackSubmitClock[uid] and (now - lastFeedbackSubmitClock[uid]) < 30 then
			return {
				Success = false,
				Message = "Please wait 30s before sending another feedback note.",
			}
		end
		if type(rawPayload) ~= "table" then
			return { Success = false, Message = "Invalid feedback payload." }
		end

		local rating = math.clamp(math.floor(tonumber(rawPayload.Rating) or 5), 1, 5)
		local rawTopic = string.upper(tostring(rawPayload.Topic or "LOVE THE ACTION"))
		local topic = if FEEDBACK_TopicsWhitelist[rawTopic] then rawTopic else "LOVE THE ACTION"
		local rawNote = string.sub(tostring(rawPayload.Note or ""), 1, 180)
		rawNote = string.gsub(rawNote, "[%c]", " ")

		local filteredNote = ""
		if #string.gsub(rawNote, "%s+", "") > 0 then
			local okFilter, filterRes = pcall(function()
				local res = TextService:FilterStringAsync(rawNote, uid)
				return res:GetNonChatStringForBroadcastAsync()
			end)
			if okFilter and type(filterRes) == "string" then
				filteredNote = filterRes
			elseif RunService:IsStudio() then
				filteredNote = rawNote
			end
		end

		lastFeedbackSubmitClock[uid] = now

		pcall(function()
			AnalyticsService:LogCustomEvent(player, "PlayerFeedbackStars", rating)
		end)

		local entry = {
			UserId = uid,
			Username = player.Name,
			Rating = rating,
			Topic = topic,
			Note = filteredNote,
			Level = tonumber(player:GetAttribute("Level")) or 1,
			Wave = tonumber(player:GetAttribute("AlienWaveNumber")) or 1,
			Timestamp = os.time(),
		}

		if feedbackStore then
			task.spawn(function()
				pcall(function()
					feedbackStore:UpdateAsync("LatestFeedbackEntries", function(oldList: any)
						local list = if type(oldList) == "table" then oldList else {}
						table.insert(list, 1, entry)
						while #list > 100 do
							table.remove(list)
						end
						return list
					end)
				end)
			end)
		end

		local profile = activeProfiles[uid]
		local bonusGranted = false
		if profile and not profile.FeedbackRewardClaimed then
			profile.FeedbackRewardClaimed = true
			profile.Cash = math.max(0, (profile.Cash or 0) + 500)
			profile.AlienCores = math.max(0, (profile.AlienCores or 0) + 5)
			dirtyFlags[uid] = true
			player:SetAttribute("FeedbackRewardClaimed", true)
			player:SetAttribute("Cash", profile.Cash)
			player:SetAttribute("AlienCores", profile.AlienCores)
			local ls = player:FindFirstChild("leaderstats")
			local cashStat = ls and ls:FindFirstChild("Cash")
			if cashStat and cashStat:IsA("IntValue") then
				cashStat.Value = profile.Cash
			end
			pcall(function()
				Remotes.GetEvent("WalletUpdated"):FireClient(player, profile.Cash, 500, "FEEDBACK BONUS")
			end)
			bonusGranted = true
		end

		return {
			Success = true,
			BonusGranted = bonusGranted,
			Message = if bonusGranted
				then "THANK YOU! Feedback saved (+$500 Cash & +5 Alien Cores awarded!)"
				else "THANK YOU! Your feedback was sent to the developers!",
		}
	end
end

-- Rapid Safe-Shelter DefenderShield Regeneration Loop (+35/sec while InsideSafeShelter == true, strictly clamped [0, DefenderMaxShield])
task.spawn(function()
	local regenPerStep = math.floor(SAFE_SHELTER_SHIELD_REGEN_PER_SEC * SAFE_SHELTER_SHIELD_REGEN_STEP_SEC + 0.5)
	while true do
		task.wait(SAFE_SHELTER_SHIELD_REGEN_STEP_SEC)
		for _, player in ipairs(Players:GetPlayers()) do
			if player.Parent then
				local userId = player.UserId
				local profile = activeProfiles[userId]
				local _, _, maxShield = resolvePlayerShieldLevels(player, profile)
				if tonumber(player:GetAttribute("DefenderMaxShield")) ~= maxShield then
					isApplyingProfileToPlayer[userId] = true
					player:SetAttribute("DefenderMaxShield", maxShield)
					isApplyingProfileToPlayer[userId] = false
				end

				local rawCur = tonumber(player:GetAttribute("DefenderShield"))
				local curShield = if rawCur ~= nil then rawCur else maxShield
				local nextShield = math.clamp(curShield, 0, maxShield)

				if player:GetAttribute("InsideSafeShelter") == true and nextShield < maxShield then
					nextShield = math.clamp(nextShield + regenPerStep, 0, maxShield)
				end

				if rawCur == nil or nextShield ~= rawCur then
					isApplyingProfileToPlayer[userId] = true
					player:SetAttribute("DefenderShield", nextShield)
					isApplyingProfileToPlayer[userId] = false
				end
			end
		end
	end
end)

-- Lightweight 4-second Live World Position Tracker Loop (captures deployed Leo's City position & heading)
task.spawn(function()
	while true do
		task.wait(WORLD_POS_TRACK_INTERVAL)
		for _, player in ipairs(Players:GetPlayers()) do
			if player.Parent and player:GetAttribute("DataLoaded") == true then
				local profile = activeProfiles[player.UserId]
				if profile then
					if harvestLiveWorldPosIntoProfile(player, profile) then
						dirtyFlags[player.UserId] = true
					end
				end
			end
		end
	end
end)

-- Periodic 45-second Autosave Loop
task.spawn(function()
	while true do
		task.wait(AUTOSAVE_INTERVAL)
		for _, player in ipairs(Players:GetPlayers()) do
			if player.Parent and player:GetAttribute("DataLoaded") == true then
				local profile = activeProfiles[player.UserId]
				if profile and harvestLiveWorldPosIntoProfile(player, profile) then
					dirtyFlags[player.UserId] = true
				end
				if dirtyFlags[player.UserId] then
					task.spawn(savePlayerProfile, player, false)
				end
			end
		end
	end
end)

-- Parallel Save Flush for All Active Profiles on Server Shutdown
game:BindToClose(function()
	local currentPlayers = Players:GetPlayers()
	if #currentPlayers == 0 then
		return
	end

	if RunService:IsStudio() and usingInMemoryFallback then
		for _, player in ipairs(currentPlayers) do
			savePlayerProfile(player, true)
		end
		return
	end

	local remaining = 0
	for _, player in ipairs(currentPlayers) do
		remaining += 1
		task.spawn(function()
			pcall(savePlayerProfile, player, true)
			remaining -= 1
		end)
	end

	local deadline = os.clock() + 25
	while remaining > 0 and os.clock() < deadline do
		task.wait(0.05)
	end
end)

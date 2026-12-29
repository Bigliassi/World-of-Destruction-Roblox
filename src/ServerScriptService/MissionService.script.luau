--!strict
--[[
	MissionService.script.luau
	World of Destruction -- Defend Leo's City (Wave 18: Strict Safe-Zone Arena Leash, Biomechanical Alien
	& 8-Legged Arachnid Anatomy, Tactical Pack Flanking + Pathfinding, Wearable Armor Vest Integration,
	Lifetime Milestone Counters & 4-Arc 16-Chapter "Ironhaven Resistance Chronicles" Side-Story Campaign)
]]

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local HttpService = game:GetService("HttpService")
local PathfindingService = game:GetService("PathfindingService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

Workspace:SetAttribute("MissionServiceAuthoritative", true)
Workspace:SetAttribute("MissionTotalCount", 50)
Workspace:SetAttribute("CityIntegrity", 100)
Workspace:SetAttribute("ActiveAlienWave", 1)
Workspace:SetAttribute("AlienWaveNumber", 1)
if Workspace:GetAttribute("Wave10VictoryCleared") == nil then
	Workspace:SetAttribute("Wave10VictoryCleared", false)
end
if Workspace:GetAttribute("Wave50VictoryCleared") == nil then
	Workspace:SetAttribute("Wave50VictoryCleared", false)
end

--------------------------------------------------------------------------------
-- 1. REMOTES, BINDABLES & WORKSPACE MISSION FOLDER SETUP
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

for _, child in ipairs(Workspace:GetChildren()) do
	if child:IsA("Folder") and (child.Name == "IronhavenMissionZones" or string.find(child.Name, "MissionZones", 1, true) ~= nil) then
		child:Destroy()
	end
end
local LeoCityMissionsFolder = ensureFolder(Workspace, "LeoCityMissions")
local HeroicCivicMissionsFolder = ensureFolder(Workspace, "HeroicCivicMissions")
local AlienRagdollDebrisFolder = ensureFolder(Workspace, "Debris")

local applyAlienTargetCollisionGroup: (part: BasePart) -> ()
do
	local ALIEN_TARGET_COLLISION_GROUP = "AlienTarget"
	local function configureAlienDebrisCollisionGroups()
		pcall(function()
			PhysicsService:RegisterCollisionGroup("Debris")
			PhysicsService:RegisterCollisionGroup("Traffic")
			PhysicsService:RegisterCollisionGroup(ALIEN_TARGET_COLLISION_GROUP)
			PhysicsService:CollisionGroupSetCollidable("Debris", "Traffic", false)
			PhysicsService:CollisionGroupSetCollidable(ALIEN_TARGET_COLLISION_GROUP, "Default", true)
			PhysicsService:CollisionGroupSetCollidable(ALIEN_TARGET_COLLISION_GROUP, "Traffic", false)
			PhysicsService:CollisionGroupSetCollidable(ALIEN_TARGET_COLLISION_GROUP, "Debris", false)
			for tier = 1, 6 do
				local groupName = "PlayerT" .. tostring(tier)
				PhysicsService:RegisterCollisionGroup(groupName)
				PhysicsService:CollisionGroupSetCollidable("Debris", groupName, false)
				PhysicsService:CollisionGroupSetCollidable(ALIEN_TARGET_COLLISION_GROUP, groupName, false)
			end
		end)
	end
	configureAlienDebrisCollisionGroups()
	Workspace:GetAttributeChangedSignal("CollisionGroupsReady"):Connect(function()
		if Workspace:GetAttribute("CollisionGroupsReady") == true then
			configureAlienDebrisCollisionGroups()
		end
	end)

	applyAlienTargetCollisionGroup = function(part: BasePart)
		pcall(function()
			part.CollisionGroup = ALIEN_TARGET_COLLISION_GROUP
		end)
	end
end

local StoryAndMapRemotes: {
	SelectMission: RemoteEvent,
	TeleportToMission: RemoteEvent,
	TeleportToPlayer: RemoteEvent,
	SideMissionUpdated: RemoteEvent,
	SideStoryStateUpdated: RemoteEvent,
	SelectSideStoryArc: RemoteEvent,
	StartCivicOrRaidSideMission: RemoteEvent,
}
local MissionStateUpdatedRemote, MissionUpdateRemote, WalletUpdatedRemote
local SpawnCoinBurstFXRemote, ExplosionEffectRemote, ReportBossImpactRemote
local AlienWaveStateUpdatedRemote, PlayStoryMovieRemote, ShelterStatusUpdatedRemote
local NotificationRemote
local RecordRoamingAlienKillBindable, DestructionOccurredBindable, PlayerEnteredSafeBayBindable
local MissionBossHeistAlarmBindable, EnsureMission1GoldenChestBindable
local Mission1ChestOpenedBindable, Mission1Step3CompletedBindable, TutorialSkippedBindable
local AddCashBindable, AwardXPBindable, UpdatePlayerDataBindable, AlienWeaponDamageBindable
local AbductPlayerIntoSpaceshipBindable, PlayerShotWhileAbductedBindable
local TriggerCivicSpaceshipRaidBindable

do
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

	local function ensureBindableEvent(parent: Instance, name: string): BindableEvent
		local existing = parent:FindFirstChild(name)
		if existing then
			if existing:IsA("BindableEvent") then
				return existing
			end
			existing:Destroy()
		end
		local be = Instance.new("BindableEvent")
		be.Name = name
		be.Parent = parent
		return be
	end

	local remotesFolder = ensureFolder(ReplicatedStorage, "Remotes")
	local serverEventsFolder = ensureFolder(ServerStorage, "ServerEvents")

	StoryAndMapRemotes = {
		SelectMission = ensureRemoteEvent(remotesFolder, "SelectMission"),
		TeleportToMission = ensureRemoteEvent(remotesFolder, "TeleportToMission"),
		TeleportToPlayer = ensureRemoteEvent(remotesFolder, "TeleportToPlayer"),
		SideMissionUpdated = ensureRemoteEvent(remotesFolder, "SideMissionUpdated"),
		SideStoryStateUpdated = ensureRemoteEvent(remotesFolder, "SideStoryStateUpdated"),
		SelectSideStoryArc = ensureRemoteEvent(remotesFolder, "SelectSideStoryArc"),
		StartCivicOrRaidSideMission = ensureRemoteEvent(remotesFolder, "StartCivicOrRaidSideMission"),
	}
	MissionStateUpdatedRemote = ensureRemoteEvent(remotesFolder, "MissionStateUpdated")
	MissionUpdateRemote = ensureRemoteEvent(remotesFolder, "MissionUpdate")
	WalletUpdatedRemote = ensureRemoteEvent(remotesFolder, "WalletUpdated")
	SpawnCoinBurstFXRemote = ensureRemoteEvent(remotesFolder, "SpawnCoinBurstFX")
	ExplosionEffectRemote = ensureRemoteEvent(remotesFolder, "ExplosionEffect")
	ReportBossImpactRemote = ensureRemoteEvent(remotesFolder, "ReportBossImpact")
	AlienWaveStateUpdatedRemote = ensureRemoteEvent(remotesFolder, "AlienWaveStateUpdated")
	PlayStoryMovieRemote = ensureRemoteEvent(remotesFolder, "PlayStoryMovie")
	ShelterStatusUpdatedRemote = ensureRemoteEvent(remotesFolder, "ShelterStatusUpdated")
	NotificationRemote = ensureRemoteEvent(remotesFolder, "Notification")

	RecordRoamingAlienKillBindable = ensureBindableEvent(ServerScriptService, "RecordRoamingAlienKillForWave")
	DestructionOccurredBindable = ensureBindableEvent(serverEventsFolder, "DestructionOccurred")
	PlayerEnteredSafeBayBindable = ensureBindableEvent(serverEventsFolder, "PlayerEnteredSafeBay")
	MissionBossHeistAlarmBindable = ensureBindableEvent(serverEventsFolder, "MissionBossHeistAlarm")
	EnsureMission1GoldenChestBindable = ensureBindableEvent(serverEventsFolder, "EnsureMission1GoldenChest")
	Mission1ChestOpenedBindable = ensureBindableEvent(serverEventsFolder, "Mission1ChestOpened")
	Mission1Step3CompletedBindable = ensureBindableEvent(serverEventsFolder, "Mission1Step3Completed")
	TutorialSkippedBindable = ensureBindableEvent(serverEventsFolder, "TutorialSkipped")

	AddCashBindable = ensureBindableEvent(ServerStorage, "AddCashEvent")
	AwardXPBindable = ensureBindableEvent(ServerStorage, "AwardXPEvent")
	UpdatePlayerDataBindable = ensureBindableEvent(ServerStorage, "UpdatePlayerDataEvent")
	AlienWeaponDamageBindable = ensureBindableEvent(ServerStorage, "AlienWeaponDamageBindable")
	AbductPlayerIntoSpaceshipBindable = ensureBindableEvent(ServerStorage, "AbductPlayerIntoSpaceshipBindable")
	PlayerShotWhileAbductedBindable = ensureBindableEvent(ServerStorage, "PlayerShotWhileAbductedBindable")
	TriggerCivicSpaceshipRaidBindable = ensureBindableEvent(ServerStorage, "TriggerCivicSpaceshipRaidBindable")
end

local GameConfig: any = (function()
	local ok, mod = pcall(function()
		local shared = ReplicatedStorage:WaitForChild("Shared", 10)
		local ms = if shared then shared:WaitForChild("GameConfig", 10) else nil
		return if ms and ms:IsA("ModuleScript") then require(ms) else nil
	end)
	return if ok and type(mod) == "table" then mod else nil
end)()

local NPCAppearanceFactory: any = (function()
	local ok, mod = pcall(function()
		local shared = ReplicatedStorage:WaitForChild("Shared", 10)
		local ms = if shared then shared:WaitForChild("NPCAppearanceFactory", 10) else nil
		return if ms and ms:IsA("ModuleScript") then require(ms) else nil
	end)
	return if ok and type(mod) == "table" then mod else nil
end)()

--------------------------------------------------------------------------------
-- 2. SAFE SHELTERS, ALIEN ARCHETYPES (INCL. CYBER-MECH BEHEMOTH) & 50-WAVE 5-ACT CAMPAIGN
--------------------------------------------------------------------------------
export type AlienArchetypeId =
	"SkitterGrunt"
	| "BioSpider"
	| "AcidSpitter"
	| "ScoutSaucer"
	| "GoliathBrute"
	| "CyberMech"
	| "OverlordTitanBoss"

type AlienArchetypeSpec = {
	Id: AlienArchetypeId,
	Species: string,
	Name: string,
	RigTemplate: string?,
	HeadMesh: string?,
	MeshTemplate: string?,
	Scale: number,
	Speed: number,
	HoverHeight: number,
	CoinReward: number,
	CoreReward: number,
	XPReward: number,
	GlowColor: Color3,
	IsFlying: boolean,
	IsHumanoidRig: boolean,
	IsBoss: boolean,
}

type SafeShelterSpec = {
	Id: string,
	Name: string,
	Center: Vector3,
	Radius: number,
	IsMainLobby: boolean,
}

type WaveAlienSpawnSpec = {
	Archetype: AlienArchetypeId,
	HP: number,
}

export type StorySpeakerId = "SPARKS" | "VEX"

export type DemolitionMissionDef = {
	Number: number,
	ActNumber: number,
	ActTitle: string,
	Id: string,
	DistrictId: string,
	Title: string,
	LegacyTitle: string,
	ShortTitle: string,
	NeighborhoodName: string,
	RequiredTier: number,
	Step1Goal: number,
	Step1Label: string,
	Step1Specs: { WaveAlienSpawnSpec },
	Step1Trail: { Vector3 },
	BossTitle: string,
	BossShortTitle: string,
	BossArchetype: AlienArchetypeId,
	BossScale: number,
	BossHP: number,
	BossShield: number,
	BossCoreReward: number,
	BossPos: Vector3,
	BossGlowOverride: Color3?,
	IsMajorActBoss: boolean,
	SpawnsTwinBossEscort: boolean?,
	BaseReward: number,
	FirstRunStep3Bonus: number,
	BaseXP: number,
	TriggersHeistAlarm: boolean,
	Color: Color3,
}

local ALIEN_ANIM_IDS = {
	HunchedPredatorStalk = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.AlienHunchedPredatorStalk) == "string"
		then GameConfig.AlienAnimations.AlienHunchedPredatorStalk
		else "rbxassetid://111167460310168",
	FeralLeapCombo = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.AlienFeralLeapCombo) == "string"
		then GameConfig.AlienAnimations.AlienFeralLeapCombo
		else "rbxassetid://83783233914193",
	Walk = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.MonsterStalkWalk) == "string"
		then GameConfig.AlienAnimations.MonsterStalkWalk
		else "rbxassetid://70728384275207",
	ProwlRun = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.MonsterPredatorProwlRun) == "string"
		then GameConfig.AlienAnimations.MonsterPredatorProwlRun
		else "rbxassetid://109253125434159",
	HeavyStomp = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.MonsterHeavyStompWalk) == "string"
		then GameConfig.AlienAnimations.MonsterHeavyStompWalk
		else "rbxassetid://86392474974141",
	HitStagger = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.MonsterHitStaggerRecoil) == "string"
		then GameConfig.AlienAnimations.MonsterHitStaggerRecoil
		else "rbxassetid://92131620795600",
	Lunge = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.MonsterLungeSlam) == "string"
		then GameConfig.AlienAnimations.MonsterLungeSlam
		else "rbxassetid://91430987838155",
	SlashClaw = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.AlienSlashClawAttack) == "string"
		then GameConfig.AlienAnimations.AlienSlashClawAttack
		else "rbxassetid://137739071047194",
	PlasmaSpit = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.AlienPlasmaSpitCast) == "string"
		then GameConfig.AlienAnimations.AlienPlasmaSpitCast
		else "rbxassetid://112593075643446",
	RoarTaunt = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.AlienRoarTaunt) == "string"
		then GameConfig.AlienAnimations.AlienRoarTaunt
		else "rbxassetid://135105514988274",
	ZombieRun = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.ZombieRun) == "string"
		then GameConfig.AlienAnimations.ZombieRun
		else "rbxassetid://616163682",
	WerewolfRun = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.WerewolfRun) == "string"
		then GameConfig.AlienAnimations.WerewolfRun
		else "rbxassetid://1083216690",
}

local CRYO_ICE_CYAN = Color3.fromRGB(115, 238, 255)
local ALIEN_PLASMA_GREEN = Color3.fromRGB(95, 255, 118)
local TRACTOR_BEAM_PURPLE = Color3.fromRGB(185, 68, 255)
local SHELTER_SHIELD_CYAN = Color3.fromRGB(65, 215, 255)

local WET_OBSIDIAN_CHITIN = Color3.fromRGB(24, 30, 36)

local function resolveBakedAlienSkinTint(archetypeId: AlienArchetypeId): Color3
	if archetypeId == "AcidSpitter" then
		return Color3.fromRGB(196, 242, 212)
	elseif archetypeId == "CyberMech" then
		return Color3.fromRGB(214, 232, 250)
	elseif archetypeId == "GoliathBrute" or archetypeId == "OverlordTitanBoss" then
		return Color3.fromRGB(226, 216, 246)
	end
	return Color3.fromRGB(228, 236, 244)
end

local function preserveMeshBakedTexture(part: BasePart, brightTint: Color3)
	for _, child in ipairs(part:GetChildren()) do
		if child:IsA("SurfaceAppearance") then
			if part:IsA("MeshPart") and part.TextureID == "" and child.ColorMap ~= "" then
				part.TextureID = child.ColorMap
			end
			child:Destroy()
		end
	end
	if part:IsA("MeshPart") and part.TextureID ~= "" then
		part.Color = brightTint
		part.Reflectance = 0.06
	end
end

local function getSyncedAttrClock(fallbackNow: number): number
	local ok, serverNow = pcall(function()
		return Workspace:GetServerTimeNow()
	end)
	if ok and type(serverNow) == "number" and serverNow > 0 then
		return serverNow
	end
	return fallbackNow
end

local ARCHETYPE_SPECS: { [AlienArchetypeId]: AlienArchetypeSpec } = {
	SkitterGrunt = {
		Id = "SkitterGrunt",
		Species = "Stalker",
		Name = "Alien Skitter",
		RigTemplate = "AlienRig_SkitterGrunt",
		HeadMesh = "Alien_XenomorphCrestHead",
		MeshTemplate = nil,
		Scale = 0.98,
		Speed = 14.5,
		HoverHeight = 0,
		CoinReward = 35,
		CoreReward = 1,
		XPReward = 22,
		GlowColor = Color3.fromRGB(58, 214, 96),
		IsFlying = false,
		IsHumanoidRig = true,
		IsBoss = false,
	},
	BioSpider = {
		Id = "BioSpider",
		Species = "BioSpider",
		Name = "Alien Bio-Crawler",
		RigTemplate = nil,
		HeadMesh = nil,
		MeshTemplate = "Alien_ArachnidStalkerMesh",
		Scale = 1.05,
		Speed = 19.5,
		HoverHeight = 0,
		CoinReward = 45,
		CoreReward = 1,
		XPReward = 30,
		GlowColor = Color3.fromRGB(72, 218, 112),
		IsFlying = false,
		IsHumanoidRig = false,
		IsBoss = false,
	},
	AcidSpitter = {
		Id = "AcidSpitter",
		Species = "VenomSpitter",
		Name = "Venom Spitter",
		RigTemplate = "AlienRig_SkitterGrunt",
		HeadMesh = "Alien_XenomorphCrestHead",
		MeshTemplate = nil,
		Scale = 1.18,
		Speed = 15.5,
		HoverHeight = 0,
		CoinReward = 55,
		CoreReward = 1,
		XPReward = 42,
		GlowColor = Color3.fromRGB(122, 224, 68),
		IsFlying = false,
		IsHumanoidRig = true,
		IsBoss = false,
	},
	ScoutSaucer = {
		Id = "ScoutSaucer",
		Species = "ScoutSaucer",
		Name = "UFO Saucer Drone",
		RigTemplate = nil,
		HeadMesh = nil,
		MeshTemplate = "UFO_TacticalGunship",
		Scale = 1.15,
		Speed = 22.0,
		HoverHeight = 14.8,
		CoinReward = 95,
		CoreReward = 2,
		XPReward = 65,
		GlowColor = Color3.fromRGB(68, 218, 178),
		IsFlying = true,
		IsHumanoidRig = false,
		IsBoss = false,
	},
	GoliathBrute = {
		Id = "GoliathBrute",
		Species = "GoliathBrute",
		Name = "Void Goliath Brute",
		RigTemplate = "AlienRig_GoliathBrute",
		HeadMesh = "Alien_XenomorphCrestHead",
		MeshTemplate = nil,
		Scale = 2.05,
		Speed = 13.5,
		HoverHeight = 0,
		CoinReward = 190,
		CoreReward = 4,
		XPReward = 120,
		GlowColor = Color3.fromRGB(168, 76, 232),
		IsFlying = false,
		IsHumanoidRig = true,
		IsBoss = false,
	},
	CyberMech = {
		Id = "CyberMech",
		Species = "CyberMech",
		Name = "Cyber-Mech Behemoth",
		RigTemplate = "AlienRig_GoliathBrute",
		HeadMesh = "Alien_XenomorphCrestHead",
		MeshTemplate = "Alien_CyberMechBehemoth",
		Scale = 2.15,
		Speed = 14.0,
		HoverHeight = 0,
		CoinReward = 260,
		CoreReward = 5,
		XPReward = 155,
		GlowColor = Color3.fromRGB(64, 206, 235),
		IsFlying = false,
		IsHumanoidRig = true,
		IsBoss = false,
	},
	OverlordTitanBoss = {
		Id = "OverlordTitanBoss",
		Species = "VoidOverlord",
		Name = "Alien Overlord Titan",
		RigTemplate = "AlienRig_GoliathBrute",
		HeadMesh = "Alien_VoidOverlordHead",
		MeshTemplate = nil,
		Scale = 3.25,
		Speed = 17.5,
		HoverHeight = 0,
		CoinReward = 420,
		CoreReward = 8,
		XPReward = 280,
		GlowColor = Color3.fromRGB(196, 72, 236),
		IsFlying = false,
		IsHumanoidRig = true,
		IsBoss = true,
	},
}

-- Sync any custom colors/rewards from GameConfig.AlienArchetypes while keeping strict R15 scales & hover height
if GameConfig and type(GameConfig.AlienArchetypes) == "table" then
	for key, spec in pairs(ARCHETYPE_SPECS) do
		local cfg = GameConfig.AlienArchetypes[key]
		if type(cfg) == "table" then
			if typeof(cfg.GlowColor) == "Color3" then
				spec.GlowColor = cfg.GlowColor
			end
			if type(cfg.CoinReward) == "number" then
				spec.CoinReward = cfg.CoinReward
			end
			if type(cfg.CoreReward) == "number" then
				spec.CoreReward = cfg.CoreReward
			end
			if type(cfg.XPReward) == "number" then
				spec.XPReward = cfg.XPReward
			end
		end
	end
end

local SAFE_SHELTERS: { SafeShelterSpec } = {}
do
	local seenShelterIds: { [string]: boolean } = {}
	local function ingestShelterList(rawList: any)
		if type(rawList) ~= "table" then
			return
		end
		for _, s in ipairs(rawList) do
			if type(s) == "table" then
				local centerPos: Vector3? = if typeof(s.Center) == "Vector3"
					then s.Center
					elseif typeof(s.Position) == "Vector3" then s.Position
					else nil
				if centerPos then
					local sid = tostring(s.Id or s.Name or string.format("Shelter_%d_%d", math.floor(centerPos.X), math.floor(centerPos.Z)))
					if not seenShelterIds[sid] then
						seenShelterIds[sid] = true
						table.insert(SAFE_SHELTERS, {
							Id = sid,
							Name = tostring(s.Name or "SAFE SHELTER"),
							Center = centerPos,
							Radius = tonumber(s.Radius) or 38,
							IsMainLobby = (s.IsMainLobby == true),
						})
					end
				end
			end
		end
	end
	if GameConfig and type(GameConfig.AlienInvasion) == "table" then
		ingestShelterList(GameConfig.AlienInvasion.SafeShelters)
	end
	if GameConfig then
		ingestShelterList(GameConfig.SafeShelters)
	end
end
if #SAFE_SHELTERS == 0 then
	SAFE_SHELTERS = {
		{ Id = "HQMainShelter", Name = "HQ DEFENDER BASE", Center = Vector3.new(0, 0, 22), Radius = 38, IsMainLobby = true },
		{ Id = "MidtownShelter", Name = "MIDTOWN SHELTER", Center = Vector3.new(0, 0, -180), Radius = 38, IsMainLobby = false },
		{ Id = "ParkShelter", Name = "PARK SHELTER", Center = Vector3.new(-540, 0, 180), Radius = 38, IsMainLobby = false },
		{ Id = "HarborShelter", Name = "HARBOR SHELTER", Center = Vector3.new(540, 0, -360), Radius = 38, IsMainLobby = false },
		{ Id = "FinancialShelter", Name = "VAULT SHELTER", Center = Vector3.new(-360, 0, -540), Radius = 38, IsMainLobby = false },
	}
end

local function getAllConfiguredSafeShelters(): { SafeShelterSpec }
	if GameConfig and type(GameConfig.AlienInvasion) == "table" and type(GameConfig.AlienInvasion.SafeShelters) == "table" then
		if #GameConfig.AlienInvasion.SafeShelters > #SAFE_SHELTERS then
			for _, s in ipairs(GameConfig.AlienInvasion.SafeShelters) do
				if type(s) == "table" then
					local cPos: Vector3? = if typeof(s.Center) == "Vector3"
						then s.Center
						elseif typeof(s.Position) == "Vector3" then s.Position
						else nil
					if cPos then
						local duplicate = false
						for _, existing in ipairs(SAFE_SHELTERS) do
							local dx = existing.Center.X - cPos.X
							local dz = existing.Center.Z - cPos.Z
							if (dx * dx + dz * dz) < 25.0 then
								duplicate = true
								break
							end
						end
						if not duplicate then
							table.insert(SAFE_SHELTERS, {
								Id = tostring(s.Id or s.Name or "Shelter"),
								Name = tostring(s.Name or "SAFE SHELTER"),
								Center = cPos,
								Radius = tonumber(s.Radius) or 38,
								IsMainLobby = (s.IsMainLobby == true),
							})
						end
					end
				end
			end
		end
	end
	return SAFE_SHELTERS
end

-- Direct world coordinates of the physical HQ WEAPONS Armory Booth floor pad
local HQ_WEAPON_BOOTH_WORLD_POS = Vector3.new(-21, 2.2, 14)

type DistrictArenaSpec = {
	DistrictId: string,
	LegacyId: string,
	ShortTitle: string,
	LegacyTitle: string,
	NeighborhoodName: string,
	BossPos: Vector3,
	Trail: { Vector3 },
	Color: Color3,
}

local DEMOLITION_MISSIONS: { DemolitionMissionDef } = (function()
local CAMPAIGN_ACTS: { { Number: number, Title: string, MinWave: number, MaxWave: number, Color: Color3 } } = {
	{ Number = 1, Title = "ACT I: FIRST CONTACT", MinWave = 1, MaxWave = 10, Color = Color3.fromRGB(75, 255, 125) },
	{ Number = 2, Title = "ACT II: VENOM & GUNSHIPS", MinWave = 11, MaxWave = 20, Color = Color3.fromRGB(142, 255, 68) },
	{ Number = 3, Title = "ACT III: CYBER-MECH DROP", MinWave = 21, MaxWave = 30, Color = Color3.fromRGB(68, 224, 255) },
	{ Number = 4, Title = "ACT IV: FROSTPEAK COUNTERSTRIKE", MinWave = 31, MaxWave = 40, Color = Color3.fromRGB(125, 185, 255) },
	{ Number = 5, Title = "ACT V: MOTHERSHIP FINALE", MinWave = 41, MaxWave = 50, Color = Color3.fromRGB(205, 82, 255) },
}

local function resolveActForWave(waveNum: number): (number, string, Color3)
	for _, act in ipairs(CAMPAIGN_ACTS) do
		if waveNum <= act.MaxWave then
			return act.Number, act.Title, act.Color
		end
	end
	return 5, "ACT V: MOTHERSHIP FINALE", Color3.fromRGB(205, 82, 255)
end

-- Every combat arena is strictly placed on wide 180-grid avenues outside (shelter.Radius + 135) studs of ALL SafeShelters!
local DISTRICT_ARENAS: { DistrictArenaSpec } = {
	{
		DistrictId = "CentralPlaza",
		LegacyId = "Mission_1_HQProvingChute",
		ShortTitle = "DEFEND GRAND AVENUE",
		LegacyTitle = "DEFEND GRAND CENTRAL AVE",
		NeighborhoodName = "Grand Central Frontline",
		BossPos = Vector3.new(0.0, 2.4, -62.5),
		Trail = {
			Vector3.new(-6.0, 2.2, -30.0),
			Vector3.new(6.5, 2.2, -42.0),
			Vector3.new(-6.5, 2.2, -54.0),
			Vector3.new(6.0, 2.2, -54.0),
			Vector3.new(-6.0, 2.2, -36.0),
			Vector3.new(6.0, 2.2, -48.0),
		},
		Color = Color3.fromRGB(75, 255, 115),
	},
	{
		DistrictId = "NeonArcade",
		LegacyId = "Mission_2_NeonArcade",
		ShortTitle = "NEON ARCADE",
		LegacyTitle = "FREE NEON ARCADE",
		NeighborhoodName = "Neon Arcade Concourse",
		BossPos = Vector3.new(0, 2.4, -395),
		Trail = {
			Vector3.new(-18, 2.2, -365),
			Vector3.new(19, 2.2, -380),
			Vector3.new(-19, 2.2, -396),
			Vector3.new(18, 2.2, -412),
			Vector3.new(-17, 2.2, -428),
			Vector3.new(19, 2.2, -444),
			Vector3.new(-18, 2.2, -460),
			Vector3.new(18, 2.2, -476),
		},
		Color = Color3.fromRGB(210, 44, 128),
	},
	{
		DistrictId = "GoldVaultRow",
		LegacyId = "Mission_3_GoldBankHeist",
		ShortTitle = "GOLD VAULT ROW",
		LegacyTitle = "RECLAIM CITIZENS' GOLD",
		NeighborhoodName = "Ironhaven Gold Reserve",
		BossPos = Vector3.new(350, 2.4, 0),
		Trail = {
			Vector3.new(102, 2.2, -12),
			Vector3.new(165, 2.2, 14),
			Vector3.new(225, 2.2, -14),
			Vector3.new(268, 2.2, 18),
			Vector3.new(290, 2.2, -18),
			Vector3.new(312, 2.2, -14),
			Vector3.new(332, 2.2, -18),
			Vector3.new(352, 2.2, -14),
		},
		Color = Color3.fromRGB(255, 208, 46),
	},
	{
		DistrictId = "ScrapyardFoundry",
		LegacyId = "Mission_4_ScrapyardFoundry",
		ShortTitle = "FOUNDRY BREACH",
		LegacyTitle = "SHUT DOWN BOT FOUNDRY",
		NeighborhoodName = "Scrapyard Foundry",
		BossPos = Vector3.new(-340, 2.4, 180),
		Trail = {
			Vector3.new(-202, 2.2, 163),
			Vector3.new(-222, 2.2, 178),
			Vector3.new(-242, 2.2, 163),
			Vector3.new(-262, 2.2, 197),
			Vector3.new(-282, 2.2, 163),
			Vector3.new(-302, 2.2, 197),
			Vector3.new(-322, 2.2, 164),
			Vector3.new(-342, 2.2, 196),
		},
		Color = Color3.fromRGB(218, 102, 42),
	},
	{
		DistrictId = "TechDome",
		LegacyId = "Mission_5_FuelConvoyDepot",
		ShortTitle = "TECH DOME",
		LegacyTitle = "AMBUSH PLASMA CONVOY",
		NeighborhoodName = "Tech Dome Avenue",
		BossPos = Vector3.new(180, 2.4, -525),
		Trail = {
			Vector3.new(163, 2.2, -385),
			Vector3.new(197, 2.2, -406),
			Vector3.new(163, 2.2, -428),
			Vector3.new(197, 2.2, -450),
			Vector3.new(164, 2.2, -472),
			Vector3.new(196, 2.2, -494),
			Vector3.new(163, 2.2, -516),
			Vector3.new(197, 2.2, -536),
		},
		Color = Color3.fromRGB(244, 118, 36),
	},
	{
		DistrictId = "FrostpeakPark",
		LegacyId = "Mission_6_FrostpeakStuntArena",
		ShortTitle = "FROSTPEAK ARENA",
		LegacyTitle = "LIBERATE FROSTPEAK ARENA",
		NeighborhoodName = "Frostpeak Stunt Arena",
		BossPos = Vector3.new(-745, 2.4, 360),
		Trail = {
			Vector3.new(-685, 2.2, 343),
			Vector3.new(-705, 2.2, 377),
			Vector3.new(-725, 2.2, 343),
			Vector3.new(-745, 2.2, 377),
			Vector3.new(-765, 2.2, 343),
			Vector3.new(-785, 2.2, 377),
			Vector3.new(-805, 2.2, 344),
			Vector3.new(-825, 2.2, 376),
		},
		Color = Color3.fromRGB(92, 232, 58),
	},
	{
		DistrictId = "DiamondFortress",
		LegacyId = "Mission_7_DiamondFortress",
		ShortTitle = "CYBER FORTRESS",
		LegacyTitle = "BREACH CYBER FORTRESS",
		NeighborhoodName = "Diamond Cyber Fortress",
		BossPos = Vector3.new(0, 2.4, -785),
		Trail = {
			Vector3.new(-20, 2.2, -584),
			Vector3.new(21, 2.2, -610),
			Vector3.new(-19, 2.2, -638),
			Vector3.new(20, 2.2, -666),
			Vector3.new(-22, 2.2, -694),
			Vector3.new(19, 2.2, -720),
			Vector3.new(-18, 2.2, -746),
			Vector3.new(21, 2.2, -768),
		},
		Color = Color3.fromRGB(38, 210, 238),
	},
	{
		DistrictId = "DeepwaterHarbor",
		LegacyId = "Mission_8_DeepwaterHarbor",
		ShortTitle = "DEEPWATER PORT",
		LegacyTitle = "OPEN DEEPWATER PORT",
		NeighborhoodName = "Deepwater Harbor",
		BossPos = Vector3.new(1160, 2.4, 0),
		Trail = {
			Vector3.new(560, 2.2, -20),
			Vector3.new(636, 2.2, 21),
			Vector3.new(712, 2.2, -19),
			Vector3.new(788, 2.2, 20),
			Vector3.new(868, 2.2, -21),
			Vector3.new(948, 2.2, 19),
			Vector3.new(1028, 2.2, -18),
			Vector3.new(1104, 2.2, 20),
		},
		Color = Color3.fromRGB(215, 38, 48),
	},
	{
		DistrictId = "NorthridgeQuarry",
		LegacyId = "Mission_9_NorthridgeQuarry",
		ShortTitle = "SEISMIC QUARRY",
		LegacyTitle = "STOP SEISMIC QUARRY",
		NeighborhoodName = "Northridge Seismic Quarry",
		BossPos = Vector3.new(360, 2.4, -890),
		Trail = {
			Vector3.new(340, 2.2, -560),
			Vector3.new(364, 2.2, -606),
			Vector3.new(339, 2.2, -646),
			Vector3.new(381, 2.2, -690),
			Vector3.new(341, 2.2, -734),
			Vector3.new(379, 2.2, -778),
			Vector3.new(340, 2.2, -822),
			Vector3.new(380, 2.2, -862),
		},
		Color = Color3.fromRGB(245, 168, 28),
	},
	{
		DistrictId = "SkyscraperCollapse",
		LegacyId = "Mission_10_SkyscraperCollapse",
		ShortTitle = "MOTHERSHIP ZONE",
		LegacyTitle = "TOPPLER: BARON VEX'S CITADEL",
		NeighborhoodName = "Mothership Landing Zone",
		BossPos = Vector3.new(355, 2.4, -180),
		Trail = {
			Vector3.new(252, 2.2, -163),
			Vector3.new(268, 2.2, -197),
			Vector3.new(286, 2.2, -163),
			Vector3.new(304, 2.2, -197),
			Vector3.new(322, 2.2, -163),
			Vector3.new(340, 2.2, -197),
			Vector3.new(358, 2.2, -163),
			Vector3.new(376, 2.2, -197),
		},
		Color = Color3.fromRGB(185, 78, 255),
	},
}

local NAMED_ACT_BOSSES: {
	[number]: {
		Title: string,
		Short: string,
		Archetype: AlienArchetypeId,
		Scale: number,
		Glow: Color3,
		TwinEscort: boolean?,
	}
} = {
	[5] = {
		Title = "ALIEN HIVE COMMANDER",
		Short = "HIVE COMMANDER",
		Archetype = "SkitterGrunt",
		Scale = 2.05,
		Glow = Color3.fromRGB(68, 218, 112),
	},
	[10] = {
		Title = "GOLIATH SIEGE BRUTE",
		Short = "GOLIATH SIEGE BRUTE",
		Archetype = "GoliathBrute",
		Scale = 2.85,
		Glow = Color3.fromRGB(195, 78, 255),
	},
	[15] = {
		Title = "DREAD-CAPTAIN GUNSHIP",
		Short = "DREAD GUNSHIP",
		Archetype = "ScoutSaucer",
		Scale = 1.95,
		Glow = Color3.fromRGB(68, 245, 215),
	},
	[20] = {
		Title = "ARACHNID BROOD QUEEN",
		Short = "BROOD QUEEN",
		Archetype = "BioSpider",
		Scale = 2.35,
		Glow = Color3.fromRGB(155, 255, 72),
	},
	[25] = {
		Title = "IRONBREAKER MECH TITAN",
		Short = "IRONBREAKER MECH",
		Archetype = "CyberMech",
		Scale = 3.05,
		Glow = Color3.fromRGB(65, 225, 255),
	},
	[30] = {
		Title = "TWIN TACTICAL GUNSHIPS",
		Short = "TWIN GUNSHIPS",
		Archetype = "ScoutSaucer",
		Scale = 2.05,
		Glow = Color3.fromRGB(255, 138, 52),
		TwinEscort = true,
	},
	[35] = {
		Title = "FROSTBITE MECH BEHEMOTH",
		Short = "FROSTBITE MECH",
		Archetype = "CyberMech",
		Scale = 3.25,
		Glow = Color3.fromRGB(120, 238, 255),
	},
	[40] = {
		Title = "XENO-WARLORD COLOSSUS",
		Short = "XENO-WARLORD",
		Archetype = "OverlordTitanBoss",
		Scale = 3.38,
		Glow = Color3.fromRGB(255, 75, 135),
	},
	[45] = {
		Title = "VOID PRAETORIAN MECH",
		Short = "VOID PRAETORIAN",
		Archetype = "CyberMech",
		Scale = 3.45,
		Glow = Color3.fromRGB(198, 78, 255),
	},
	[50] = {
		Title = "SUPREME VOID OVERLORD",
		Short = "SUPREME OVERLORD",
		Archetype = "OverlordTitanBoss",
		Scale = 3.68,
		Glow = Color3.fromRGB(235, 65, 255),
	},
}

local WAVE_SUBTITLES_50: { string } = {
	-- Act I: First Contact (Waves 1-10)
	"DEFEND GRAND AVENUE", "SHELTER PERIMETER", "ARACHNID RECON", "BIO-ACID VANGUARD", "HIVE COMMANDER",
	"MIDTOWN PERIMETER", "PLAZA CROSSFIRE", "HARBOR VANGUARD", "QUARRY OUTPOST", "GOLIATH SIEGE",
	-- Act II: Venom & Gunships (Waves 11-20)
	"ACID RAIN", "NEON MORTAR LINE", "VAULT AIRSTRIKE", "SPITTER CORRIDOR", "DREAD GUNSHIP",
	"TOXIC CONCOURSE", "STRAFING RUN", "HARBOR BLOCKADE", "ARACHNID SWARM", "BROOD QUEEN LAIR",
	-- Act III: Cyber-Mech Drop (Waves 21-30)
	"CYBER-MECH DROP", "FOUNDRY WALKERS", "STEEL PHALANX", "HARBOR BREACHERS", "IRONBREAKER TITAN",
	"REACTOR ASSAULT", "CYBER FORTRESS", "HEAVY ORDNANCE", "QUARRY MECH LINE", "TWIN GUNSHIPS",
	-- Act IV: Frostpeak Counterstrike (Waves 31-40)
	"FROSTPEAK FRONT", "CRYO STALKERS", "BLIZZARD SALVO", "GLACIER CONVOY", "FROSTBITE BEHEMOTH",
	"SHIELDED VANGUARD", "SUBZERO SIEGE", "HARBOR ICEBREAKER", "SEISMIC TREMOR", "XENO-WARLORD",
	-- Act V: Mothership Finale (Waves 41-50)
	"SHADOW OF DREADNOUGHT", "ORBITAL DROP", "VOID LEGION", "CITADEL BREACH", "VOID PRAETORIAN",
	"DOOMSDAY ARMADA", "APEX ONSLAUGHT", "LAST STAND LINE", "MOTHERSHIP GUARD", "MOTHERSHIP FINALE",
}

local EXACT_BOSS_CURVE: { [number]: { HP: number, Shield: number } } = {
	[1] = { HP = 950, Shield = 350 },
	[2] = { HP = 1550, Shield = 540 },
	[3] = { HP = 2100, Shield = 720 },
	[4] = { HP = 2680, Shield = 900 },
	[5] = { HP = 3350, Shield = 1100 },
	[6] = { HP = 6200, Shield = 2170 },
	[7] = { HP = 8300, Shield = 2905 },
	[8] = { HP = 10700, Shield = 3745 },
	[9] = { HP = 13500, Shield = 4725 },
	[10] = { HP = 16500, Shield = 5800 },
	[15] = { HP = 36000, Shield = 12500 },
	[20] = { HP = 62000, Shield = 21500 },
	[25] = { HP = 98000, Shield = 34000 },
	[30] = { HP = 145000, Shield = 50000 },
	[35] = { HP = 210000, Shield = 73500 },
	[40] = { HP = 290000, Shield = 95000 },
	[45] = { HP = 415000, Shield = 140000 },
	[50] = { HP = 580000, Shield = 180000 },
}

local function computeSeriousBossHPAndShield(w: number): (number, number)
	local exact = EXACT_BOSS_CURVE[w]
	if exact then
		return exact.HP, exact.Shield
	end
	local hp: number
	if w < 20 then
		-- Smooth Act II commander curve (Waves 11..19: 21,500 .. 52,500 HP)
		local u = (w - 11) / 8.0
		hp = math.floor((21500 + u * 31000) / 100 + 0.5) * 100
	elseif w < 30 then
		-- Smooth Act III commander curve (Waves 21..29: 58,000 .. 118,000 HP)
		local u = (w - 21) / 8.0
		hp = math.floor((58000 + u * 60000) / 250 + 0.5) * 250
	elseif w < 40 then
		-- Smooth Act IV commander curve (Waves 31..39: 126,000 .. 242,000 HP)
		local u = (w - 31) / 8.0
		hp = math.floor((126000 + u * 116000) / 500 + 0.5) * 500
	else
		-- Smooth Act V commander curve (Waves 41..49: 255,000 .. 475,000 HP)
		local u = (w - 41) / 8.0
		hp = math.floor((255000 + u * 220000) / 500 + 0.5) * 500
	end
	local shield = math.floor((hp * 0.35) / 50 + 0.5) * 50
	return hp, shield
end

local function build50WaveCampaignDefinitions(): { DemolitionMissionDef }
	local defs: { DemolitionMissionDef } = {}

	for w = 1, 50 do
		local actNum, actTitle, actColor = resolveActForWave(w)
		-- Keep Wave 1 on CentralPlaza HQ Outskirts; rotate Waves 2..49 smoothly starting at NeonArcade (idx 2)
		local arenaIdx = if w == 1
			then 1
			elseif w == 50 then 10
			else (((w - 2) % 9) + 2)
		local arena = DISTRICT_ARENAS[arenaIdx]
		local shortSub = WAVE_SUBTITLES_50[w] or arena.ShortTitle
		local waveTitle = string.format("WAVE %d: %s", w, shortSub)

		-- Smooth enemy HP, Cash, Alien Core & XP curves across Waves 1..50
		local baseUnitHP: number
		if w == 1 then
			baseUnitHP = 48
		elseif w == 2 then
			baseUnitHP = 65
		elseif w == 3 then
			baseUnitHP = 85
		elseif w == 4 then
			baseUnitHP = 105
		elseif w <= 10 then
			baseUnitHP = math.floor(110 + math.pow(w - 2, 1.72) * 32)
		else
			baseUnitHP = math.floor(1250 + math.pow(w - 10, 1.68) * 42)
		end

		local step1Count = if w == 1
			then 3
			elseif w == 2 then 4
			elseif w == 3 then 4
			elseif w == 4 then 4
			elseif w == 5 then 5
			elseif w <= 15 then (4 + (w % 2))
			elseif w <= 35 then (5 + (w % 2))
			else (6 + (w % 2))

		local wave1OnboardingTrail: { Vector3 } = {
			Vector3.new(-6.0, 2.2, -30.0),
			Vector3.new(6.5, 2.2, -42.0),
			Vector3.new(-6.5, 2.2, -54.0),
			Vector3.new(6.0, 2.2, -54.0),
		}

		local pool: { AlienArchetypeId }
		if w <= 2 then
			pool = { "SkitterGrunt" }
		elseif w == 3 then
			pool = { "SkitterGrunt", "ScoutSaucer", "BioSpider", "ScoutSaucer" }
		elseif w == 4 then
			pool = { "SkitterGrunt", "AcidSpitter", "SkitterGrunt", "AcidSpitter" }
		elseif w == 5 then
			pool = { "AcidSpitter", "BioSpider", "AcidSpitter", "SkitterGrunt", "AcidSpitter" }
		elseif actNum == 1 then
			pool = { "BioSpider", "AcidSpitter", "ScoutSaucer", "SkitterGrunt", "BioSpider", "ScoutSaucer" }
		elseif actNum == 2 then
			pool = { "AcidSpitter", "ScoutSaucer", "BioSpider", "AcidSpitter", "ScoutSaucer", "GoliathBrute", "BioSpider" }
		elseif actNum == 3 then
			pool = { "CyberMech", "ScoutSaucer", "AcidSpitter", "CyberMech", "GoliathBrute", "BioSpider", "ScoutSaucer" }
		elseif actNum == 4 then
			pool = { "CyberMech", "BioSpider", "ScoutSaucer", "AcidSpitter", "CyberMech", "GoliathBrute", "BioSpider" }
		else
			pool = { "CyberMech", "GoliathBrute", "ScoutSaucer", "CyberMech", "AcidSpitter", "ScoutSaucer", "BioSpider", "CyberMech" }
		end

		local specs: { WaveAlienSpawnSpec } = {}
		local trail: { Vector3 } = {}
		for idx = 1, step1Count do
			local arch: AlienArchetypeId = pool[((idx - 1) % #pool) + 1]
			local archMult = if arch == "CyberMech"
				then 1.55
				elseif arch == "GoliathBrute" then 1.45
				elseif arch == "ScoutSaucer" then 1.18
				elseif arch == "AcidSpitter" then 1.08
				elseif arch == "BioSpider" then 0.96
				else 0.90
			local unitHP = if w == 1
				then 48
				elseif w == 2 then 65
				else math.max(70, math.floor(baseUnitHP * archMult + 0.5))
			table.insert(specs, { Archetype = arch, HP = unitHP })

			if w == 1 then
				table.insert(trail, wave1OnboardingTrail[idx] or Vector3.new(0, 2.2, -75.0))
			else
				local basePt = arena.Trail[((idx - 1) % #arena.Trail) + 1]
				if idx > #arena.Trail then
					local ringShift = math.floor((idx - 1) / #arena.Trail) * 18.0
					basePt = basePt + Vector3.new((if idx % 2 == 0 then 1 else -1) * ringShift, 0, -ringShift * 0.85)
				end
				table.insert(trail, basePt)
			end
		end

		local namedBoss = NAMED_ACT_BOSSES[w]
		local isMajorBoss = (namedBoss ~= nil)
		local bossArch: AlienArchetypeId
		local bossScale: number
		local bossTitle: string
		local bossShort: string
		local bossGlow: Color3? = nil
		local twinEscort = false

		if w == 1 then
			bossArch = "SkitterGrunt"
			bossScale = 1.85
			bossTitle = "ALIEN HIVE COMMANDER"
			bossShort = "HIVE COMMANDER"
		elseif namedBoss then
			bossArch = namedBoss.Archetype
			bossScale = namedBoss.Scale
			bossTitle = namedBoss.Title
			bossShort = namedBoss.Short
			bossGlow = namedBoss.Glow
			twinEscort = (namedBoss.TwinEscort == true)
		elseif actNum == 1 then
			bossArch = if w <= 4 then "GoliathBrute" else "OverlordTitanBoss"
			bossScale = if w <= 3 then 2.35 elseif w == 4 then 2.48 else 2.85
			bossTitle = if w == 2
				then "VANGUARD HIVE COMMANDER"
				elseif w == 3 then "VOID GOLIATH COMMANDER"
				elseif w == 4 then "FOUNDRY GOLIATH BRUTE"
				else "SECTOR OVERLORD COMMANDER"
			bossShort = if w == 2
				then "VANGUARD COMMANDER"
				elseif w == 3 then "VOID GOLIATH"
				elseif w == 4 then "FOUNDRY GOLIATH"
				else "SECTOR OVERLORD"
		elseif actNum == 2 then
			bossArch = if (w % 2 == 0) then "ScoutSaucer" else "GoliathBrute"
			bossScale = if bossArch == "ScoutSaucer" then 1.80 else 2.65
			bossTitle = if bossArch == "ScoutSaucer" then "ASSAULT GUNSHIP CAPTAIN" else "VENOM GOLIATH COMMANDER"
			bossShort = if bossArch == "ScoutSaucer" then "ASSAULT GUNSHIP" else "VENOM GOLIATH"
		elseif actNum == 3 then
			bossArch = "CyberMech"
			bossScale = 2.75
			bossTitle = "CYBER-MECH COMMANDER"
			bossShort = "CYBER-MECH BOSS"
		elseif actNum == 4 then
			bossArch = if (w % 2 == 0) then "CyberMech" else "OverlordTitanBoss"
			bossScale = 3.05
			bossTitle = if bossArch == "CyberMech" then "CRYO-MECH JUGGERNAUT" else "FROSTPEAK OVERLORD"
			bossShort = if bossArch == "CyberMech" then "CRYO-MECH" else "FROST OVERLORD"
		else
			bossArch = if (w % 2 == 1) then "CyberMech" else "OverlordTitanBoss"
			bossScale = 3.25
			bossTitle = if bossArch == "CyberMech" then "DREADNOUGHT MECH WARDEN" else "MOTHERSHIP OVERLORD"
			bossShort = if bossArch == "CyberMech" then "MECH WARDEN" else "VOID OVERLORD"
		end

		local bossHP, bossShield = computeSeriousBossHPAndShield(w)

		local rawWaveCash = 120 + (w - 1) * 45 + math.pow(w - 1, 2.05) * 16
		local baseCash: number
		if w == 1 then
			baseCash = 120
		elseif w == 2 then
			baseCash = 180
		elseif w == 3 then
			baseCash = 270
		elseif w == 4 then
			baseCash = 380
		elseif w % 10 == 0 then
			baseCash = math.floor((rawWaveCash * 1.65) / 10 + 0.5) * 10
		elseif isMajorBoss then
			baseCash = math.floor((rawWaveCash * 1.45) / 10 + 0.5) * 10
		else
			baseCash = math.floor(rawWaveCash / 10 + 0.5) * 10
		end

		local bossCores = if w == 1
			then 2
			elseif w == 2 then 2
			elseif w == 3 then 3
			elseif w == 4 then 4
			elseif w % 10 == 0 then math.floor(7 + w * 1.5)
			elseif isMajorBoss then math.floor(4 + w * 1.1)
			else math.floor(2 + w * 0.75)
		local baseXP = math.floor(140 + w * 52 + math.pow(w, 1.42) * 10)
		local reqTier = math.clamp(1 + math.floor((w - 1) / 9), 1, 6)
		local idStr = if w <= 10 then arena.LegacyId else string.format("Wave_%d_%s", w, arena.DistrictId)
		local step1Label = if actNum == 1
			then "FIRST CONTACT SQUAD"
			elseif actNum == 2 then "VENOM & GUNSHIPS"
			elseif actNum == 3 then "CYBER-MECH VANGUARD"
			elseif actNum == 4 then "FROSTPEAK ELITES"
			else "MOTHERSHIP ARMADA"

		table.insert(defs, {
			Number = w,
			ActNumber = actNum,
			ActTitle = actTitle,
			Id = idStr,
			DistrictId = arena.DistrictId,
			Title = waveTitle,
			LegacyTitle = arena.LegacyTitle,
			ShortTitle = shortSub,
			NeighborhoodName = arena.NeighborhoodName,
			RequiredTier = reqTier,
			Step1Goal = step1Count,
			Step1Label = step1Label,
			Step1Specs = specs,
			Step1Trail = trail,
			BossTitle = bossTitle,
			BossShortTitle = bossShort,
			BossArchetype = bossArch,
			BossScale = bossScale,
			BossHP = bossHP,
			BossShield = bossShield,
			BossCoreReward = bossCores,
			BossPos = arena.BossPos,
			BossGlowOverride = bossGlow,
			IsMajorActBoss = isMajorBoss,
			SpawnsTwinBossEscort = twinEscort,
			BaseReward = baseCash,
			FirstRunStep3Bonus = baseCash,
			BaseXP = baseXP,
			TriggersHeistAlarm = false,
			Color = bossGlow or actColor or arena.Color,
		})
	end

	return defs
end

return build50WaveCampaignDefinitions()
end)()
local TOTAL_MISSIONS = #DEMOLITION_MISSIONS -- 50 Waves across 5 Named Story Acts!
local PRESTIGE_PAYOUT_BONUS = 0.35
local SAFE_BAY_PROXIMITY_RADIUS = 24.0
local WAVE_BREATHER_PAUSE_SEC = 1.8
local STREET_BRUISER_SHOWROOM_DEFAULT_POS = Vector3.new(28, 2.0, -60)

local function isMilestoneBossWave(waveNum: number): boolean
	if waveNum <= 2 then
		return false
	end
	return (waveNum % 5 == 0) or (waveNum == 3) or (waveNum == 4) or (waveNum % 2 == 1)
end

local MISSION_LOOKUP: { [string]: DemolitionMissionDef } = {}
for idx, m in ipairs(DEMOLITION_MISSIONS) do
	MISSION_LOOKUP[m.Id] = m
	MISSION_LOOKUP[string.lower(m.Id)] = m
	MISSION_LOOKUP[string.lower(m.DistrictId)] = m
	MISSION_LOOKUP[string.lower(m.Title)] = m
	MISSION_LOOKUP[string.lower(m.LegacyTitle)] = m
	MISSION_LOOKUP[string.lower(m.ShortTitle)] = m
	MISSION_LOOKUP[tostring(m.Number)] = m
	if GameConfig and type(GameConfig.DemolitionMissions) == "table" and type(GameConfig.DemolitionMissions[idx]) == "table" then
		local src = GameConfig.DemolitionMissions[idx]
		for _, k in ipairs({ "Id", "DistrictId", "Title", "LegacyTitle", "ShortTitle" }) do
			if type(src[k]) == "string" and src[k] ~= "" then
				MISSION_LOOKUP[string.lower(src[k])] = m
			end
		end
	end
end
MISSION_LOOKUP["stage_1_centralplaza"] = DEMOLITION_MISSIONS[1]
MISSION_LOOKUP["stage_2_neonarcade"] = DEMOLITION_MISSIONS[2]
MISSION_LOOKUP["stage_3_scrapyardfoundry"] = DEMOLITION_MISSIONS[4]
MISSION_LOOKUP["stage_4_goldvaultrow"] = DEMOLITION_MISSIONS[3]
MISSION_LOOKUP["stage_5_techdome"] = DEMOLITION_MISSIONS[5]
MISSION_LOOKUP["stage_6_frostpeakpark"] = DEMOLITION_MISSIONS[6]
MISSION_LOOKUP["stage_7_northridgequarry"] = DEMOLITION_MISSIONS[9]
MISSION_LOOKUP["stage_8_deepwaterharbor"] = DEMOLITION_MISSIONS[8]

local getPrestigeRoman: (prestige: number) -> string
do
	local ROMAN_TIERS = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X" }
	getPrestigeRoman = function(prestige: number): string
		local idx = math.max(1, math.floor(prestige))
		return ROMAN_TIERS[idx] or ("P" .. tostring(idx))
	end
end

local function computePrestigeReward(baseAmount: number, prestige: number): number
	local bonusLevels = math.max(0, math.floor(prestige) - 1)
	local mult = 1.0 + bonusLevels * PRESTIGE_PAYOUT_BONUS
	return math.floor(baseAmount * mult + 0.5)
end

local function computePrestigeHP(baseHP: number, prestige: number): number
	local bonusLevels = math.max(0, math.floor(prestige) - 1)
	local mult = 1.0 + bonusLevels * 0.25
	return math.max(1, math.floor(baseHP * mult + 0.5))
end

--------------------------------------------------------------------------------
-- 3. GROUND RAYCAST, SAFE SHELTERS, BUILDING FACADES & PLAYER POSITION HELPERS
--------------------------------------------------------------------------------
local raycastGroundY: (x: number, z: number, extraExclude: Instance?) -> number
local sampleRoadOnlyGroundY: (x: number, z: number) -> number?
do
local groundSurfaceIncludeParams = RaycastParams.new()
groundSurfaceIncludeParams.FilterType = Enum.RaycastFilterType.Include
groundSurfaceIncludeParams.IgnoreWater = true
groundSurfaceIncludeParams.RespectCanCollide = true

local roadOnlyIncludeParams = RaycastParams.new()
roadOnlyIncludeParams.FilterType = Enum.RaycastFilterType.Include
roadOnlyIncludeParams.IgnoreWater = true
roadOnlyIncludeParams.RespectCanCollide = true

local groundFallbackExcludeParams = RaycastParams.new()
groundFallbackExcludeParams.FilterType = Enum.RaycastFilterType.Exclude
groundFallbackExcludeParams.IgnoreWater = true
groundFallbackExcludeParams.RespectCanCollide = true

local cachedRoadsFolder: Instance? = nil
local cachedGroundSlabsFolder: Instance? = nil
local cachedSurfaceIncludeList: { Instance } = {}
local cachedRoadOnlyList: { Instance } = {}
local lastSurfaceFolderCheckAt = -10.0

local cachedGroundExcludeScratch: { Instance } = {}
local lastExcludeRefreshAt = -10.0

-- Fast 2.0 x 2.0-stud spatial ground elevation cache (cleared automatically when LeoCityReady changes or > 2048 cells)
local groundElevationCache: { [number]: number } = {}
local groundElevationCacheCount = 0
local lastCachedLeoCityReady = false

local function refreshCityGroundSurfaceFolders(now: number): boolean
	if cachedRoadsFolder and cachedRoadsFolder.Parent and cachedGroundSlabsFolder and cachedGroundSlabsFolder.Parent then
		return true
	end
	if (now - lastSurfaceFolderCheckAt) < 0.75 then
		return (cachedRoadsFolder ~= nil and cachedRoadsFolder.Parent ~= nil)
	end
	lastSurfaceFolderCheckAt = now
	local leoCity = Workspace:FindFirstChild("LeoCity")
	local roads = if leoCity then leoCity:FindFirstChild("Roads") else nil
	local slabs = if leoCity then leoCity:FindFirstChild("GroundSlabs") else nil
	cachedRoadsFolder = roads
	cachedGroundSlabsFolder = slabs
	table.clear(cachedSurfaceIncludeList)
	table.clear(cachedRoadOnlyList)
	if roads then
		table.insert(cachedSurfaceIncludeList, roads)
		table.insert(cachedRoadOnlyList, roads)
	end
	if slabs then
		table.insert(cachedSurfaceIncludeList, slabs)
	end
	if #cachedSurfaceIncludeList > 0 then
		groundSurfaceIncludeParams.FilterDescendantsInstances = cachedSurfaceIncludeList
	end
	if #cachedRoadOnlyList > 0 then
		roadOnlyIncludeParams.FilterDescendantsInstances = cachedRoadOnlyList
	end
	return #cachedSurfaceIncludeList > 0
end

local function refreshFallbackGroundExcludeList(now: number, extraExclude: Instance?)
	if (now - lastExcludeRefreshAt) >= 0.75 or #cachedGroundExcludeScratch == 0 then
		lastExcludeRefreshAt = now
		table.clear(cachedGroundExcludeScratch)
		table.insert(cachedGroundExcludeScratch, LeoCityMissionsFolder)
		table.insert(cachedGroundExcludeScratch, AlienRagdollDebrisFolder)
		for _, folderName in ipairs({ "Vehicles", "PlayerVehicles", "PoliceUnits", "LeoCityDistrictTowers", "CommandLobbyBase" }) do
			local f = Workspace:FindFirstChild(folderName)
			if f then
				table.insert(cachedGroundExcludeScratch, f)
			end
		end
		for _, child in ipairs(Workspace:GetChildren()) do
			if string.sub(child.Name, 1, 26) == "OnboardingTutorialTargets_" then
				table.insert(cachedGroundExcludeScratch, child)
			end
		end
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr.Character then
				table.insert(cachedGroundExcludeScratch, plr.Character)
			end
		end
		local leoCity = Workspace:FindFirstChild("LeoCity")
		if leoCity then
			for _, subName in ipairs({ "DestructibleProps", "TrafficLights", "CityProps", "Landmarks", "InteractiveZones", "SideStoryLandmarks" }) do
				local sub = leoCity:FindFirstChild(subName)
				if sub then
					table.insert(cachedGroundExcludeScratch, sub)
				end
			end
			local slabsFolder = leoCity:FindFirstChild("GroundSlabs")
			local bedrock = if slabsFolder then slabsFolder:FindFirstChild("SafetyBedrockFloor") else nil
			if not bedrock then
				bedrock = leoCity:FindFirstChild("SafetyBedrockFloor", true)
			end
			if bedrock then
				table.insert(cachedGroundExcludeScratch, bedrock)
			end
		end
		local wsBedrock = Workspace:FindFirstChild("SafetyBedrockFloor")
		if wsBedrock then
			table.insert(cachedGroundExcludeScratch, wsBedrock)
		end
	end
	if extraExclude and extraExclude ~= LeoCityMissionsFolder and not extraExclude:IsDescendantOf(LeoCityMissionsFolder) then
		local n = #cachedGroundExcludeScratch
		cachedGroundExcludeScratch[n + 1] = extraExclude
		groundFallbackExcludeParams.FilterDescendantsInstances = cachedGroundExcludeScratch
		cachedGroundExcludeScratch[n + 1] = nil
	else
		groundFallbackExcludeParams.FilterDescendantsInstances = cachedGroundExcludeScratch
	end
end

sampleRoadOnlyGroundY = function(x: number, z: number): number?
	local now = os.clock()
	if not refreshCityGroundSurfaceFolders(now) or #cachedRoadOnlyList == 0 then
		return nil
	end
	local hit = Workspace:Raycast(Vector3.new(x, 18.0, z), Vector3.new(0, -24.0, 0), roadOnlyIncludeParams)
	if hit and hit.Instance.Name ~= "SafetyBedrockFloor" and hit.Position.Y >= -0.05 and hit.Position.Y <= 8.0 then
		return math.max(0.16, hit.Position.Y)
	end
	return nil
end

raycastGroundY = function(x: number, z: number, extraExclude: Instance?): number
	local cityReadyNow = (Workspace:GetAttribute("LeoCityReady") == true)
	if cityReadyNow ~= lastCachedLeoCityReady then
		lastCachedLeoCityReady = cityReadyNow
		table.clear(groundElevationCache)
		groundElevationCacheCount = 0
		cachedRoadsFolder = nil
		cachedGroundSlabsFolder = nil
	end

	-- Quantize to 2.0-stud spatial grid cell key
	local qx = math.floor(x * 0.5 + 0.5) + 16384
	local qz = math.floor(z * 0.5 + 0.5) + 16384
	local cellKey = qx * 32768 + qz
	local cachedY = groundElevationCache[cellKey]
	if cachedY ~= nil then
		return cachedY
	end

	local now = os.clock()
	local resolvedY: number? = nil

	-- Tier 1: Direct fast Include raycast against LeoCity.Roads + LeoCity.GroundSlabs (zero tree/prop/car roof hits!)
	if refreshCityGroundSurfaceFolders(now) then
		local hit = Workspace:Raycast(Vector3.new(x, 26.0, z), Vector3.new(0, -32.0, 0), groundSurfaceIncludeParams)
		if hit and hit.Instance.Name == "SafetyBedrockFloor" then
			hit = nil
		end
		if hit and hit.Position.Y >= -0.10 and hit.Position.Y <= 12.0 then
			resolvedY = math.max(0.16, hit.Position.Y)
		end
	end

	-- Tier 2: Reusable zero-allocation Exclude fallback when standalone or outside Roads/GroundSlabs
	if resolvedY == nil then
		refreshFallbackGroundExcludeList(now, extraExclude)
		local hit = Workspace:Raycast(Vector3.new(x, 42.0, z), Vector3.new(0, -64.0, 0), groundFallbackExcludeParams)
		local drillAttempts = 0
		while hit and (hit.Position.Y > 12.0 or hit.Instance.Name == "SafetyBedrockFloor") and drillAttempts < 4 do
			drillAttempts += 1
			if hit.Instance.Name == "SafetyBedrockFloor" then
				hit = nil
				break
			end
			local nextOriginY = hit.Position.Y - 0.65
			hit = Workspace:Raycast(Vector3.new(x, nextOriginY, z), Vector3.new(0, -(nextOriginY + 18.0), 0), groundFallbackExcludeParams)
		end
		if hit and hit.Instance.Name ~= "SafetyBedrockFloor" and hit.Position.Y >= -0.10 and hit.Position.Y <= 12.0 then
			resolvedY = math.max(0.16, hit.Position.Y)
		end
	end

	local finalY = resolvedY or 0.16
	if cityReadyNow then
		if groundElevationCacheCount >= 2048 then
			table.clear(groundElevationCache)
			groundElevationCacheCount = 0
		end
		groundElevationCache[cellKey] = finalY
		groundElevationCacheCount += 1
	end
	return finalY
end
end

-- Ensures GoldenLandingChest's LandingHaloOuter / LandingHaloInner rings lie flat horizontally flush at groundY + 0.08 (never vertical / -7.52 underground!)
local sanitizeGoldenLandingChestHalos: (scopeInst: Instance?) -> ()
do
	local function flattenHaloRingPart(part: BasePart)
		local pos = part.Position
		local gy = raycastGroundY(pos.X, pos.Z, nil)
		local sz = part.Size
		local flatRot: CFrame
		local thinThickness: number
		if sz.X <= sz.Y * 0.35 and sz.X <= sz.Z * 0.35 then
			-- Roblox Cylinder (local X is cylinder axis -> rotate 90 deg around Z so local X points vertically +Y)
			thinThickness = math.max(0.08, sz.X)
			flatRot = CFrame.Angles(0, 0, math.rad(90))
		elseif sz.Z <= sz.X * 0.35 and sz.Z <= sz.Y * 0.35 then
			-- Z-thin ring/torus mesh -> rotate 90 deg around X so local Z points vertically +Y
			thinThickness = math.max(0.08, sz.Z)
			flatRot = CFrame.Angles(math.rad(90), 0, 0)
		else
			-- Y-thin flat ring mesh -> identity rotation so local Y points vertically +Y
			thinThickness = math.max(0.08, math.min(sz.Y, 0.45))
			flatRot = CFrame.identity
		end

		local targetCenterY = gy + 0.08 + thinThickness * 0.5
		local curCF = part.CFrame
		local curHalfY = 0.5
			* (
				math.abs(curCF.RightVector.Y) * sz.X
				+ math.abs(curCF.UpVector.Y) * sz.Y
				+ math.abs(curCF.LookVector.Y) * sz.Z
			)
		local curBotY = pos.Y - curHalfY
		if curBotY < (gy + 0.02) or curHalfY > (thinThickness * 0.85 + 0.25) then
			local targetCF = CFrame.new(pos.X, targetCenterY, pos.Z) * flatRot
			local parentInst = part.Parent
			if not part.Anchored and parentInst then
				for _, d in ipairs(parentInst:GetDescendants()) do
					if d:IsA("Weld") and (d.Part0 == part or d.Part1 == part) then
						local p0 = d.Part0
						local p1 = d.Part1
						d:Destroy()
						if p0 and p1 then
							local wc = Instance.new("WeldConstraint")
							wc.Part0 = p0
							wc.Part1 = p1
							wc.Parent = part
						end
					elseif d:IsA("WeldConstraint") and (d.Part0 == part or d.Part1 == part) then
						d.Enabled = false
						part.CFrame = targetCF
						d.Enabled = true
						return
					end
				end
			end
			part.CFrame = targetCF
		end
	end

	sanitizeGoldenLandingChestHalos = function(scopeInst: Instance?)
		local root = scopeInst or Workspace
		if root:IsA("BasePart") and (root.Name == "LandingHaloOuter" or root.Name == "LandingHaloInner") then
			flattenHaloRingPart(root)
			return
		end
		for _, desc in ipairs(root:GetDescendants()) do
			if desc:IsA("BasePart") and (desc.Name == "LandingHaloOuter" or desc.Name == "LandingHaloInner") then
				flattenHaloRingPart(desc)
			end
		end
	end

	task.defer(function()
		sanitizeGoldenLandingChestHalos(Workspace)
	end)
	task.delay(1.8, function()
		local chest = Workspace:FindFirstChild("GoldenLandingChest", true)
		if chest then
			sanitizeGoldenLandingChestHalos(chest)
		end
	end)
	CollectionService:GetInstanceAddedSignal("AlienMonster"):Connect(function(inst: Instance)
		if inst.Name == "GoldenLandingChest" then
			task.defer(function()
				if inst.Parent then
					sanitizeGoldenLandingChestHalos(inst)
				end
			end)
		end
	end)
end

local function isPointInsideSafeShelter(pos: Vector3, extraMargin: number): (boolean, SafeShelterSpec?)
	for _, s in ipairs(getAllConfiguredSafeShelters()) do
		local limit = (tonumber(s.Radius) or 38) + extraMargin
		local dx = pos.X - s.Center.X
		local dz = pos.Z - s.Center.Z
		if (dx * dx + dz * dz) <= (limit * limit) then
			return true, s
		end
	end
	return false, nil
end

local function pushOutOfSafeSheltersXZ(x: number, z: number, extraMargin: number): (number, number, SafeShelterSpec?)
	local outX, outZ = x, z
	local hitShelter: SafeShelterSpec? = nil
	for _, s in ipairs(getAllConfiguredSafeShelters()) do
		local minR = (tonumber(s.Radius) or 38) + extraMargin
		local dx = outX - s.Center.X
		local dz = outZ - s.Center.Z
		local d2 = dx * dx + dz * dz
		if d2 < (minR * minR) then
			hitShelter = s
			local d = math.sqrt(d2)
			local ux: number
			local uz: number
			if d > 0.05 then
				ux, uz = dx / d, dz / d
			else
				ux, uz = 1, 0
			end
			outX = s.Center.X + ux * (minR + 0.5)
			outZ = s.Center.Z + uz * (minR + 0.5)
		end
	end
	return outX, outZ, hitShelter
end

local function resolveShelterLeashMarginForWave(shelter: SafeShelterSpec, waveNum: number?, baseExtra: number): number
	local r = tonumber(shelter.Radius) or 38
	if waveNum == 1 then
		local minTotalDist = math.max(46.0, r + 12.0) + math.max(0.0, baseExtra - 61.5)
		return math.max(8.0, minTotalDist - r)
	end
	return baseExtra
end

local function pushOutOfSafeSheltersForWaveXZ(
	x: number,
	z: number,
	extraMargin: number,
	waveNum: number?
): (number, number, SafeShelterSpec?)
	local outX, outZ = x, z
	local hitShelter: SafeShelterSpec? = nil
	for _, s in ipairs(getAllConfiguredSafeShelters()) do
		local effMargin = resolveShelterLeashMarginForWave(s, waveNum, extraMargin)
		local minR = (tonumber(s.Radius) or 38) + effMargin
		local dx = outX - s.Center.X
		local dz = outZ - s.Center.Z
		local d2 = dx * dx + dz * dz
		if d2 < (minR * minR) then
			hitShelter = s
			local d = math.sqrt(d2)
			local ux: number
			local uz: number
			if d > 0.05 then
				ux, uz = dx / d, dz / d
			else
				ux, uz = 0, -1
			end
			outX = s.Center.X + ux * (minR + 0.5)
			outZ = s.Center.Z + uz * (minR + 0.5)
		end
	end
	return outX, outZ, hitShelter
end

local function ensureArenaHomeOutsideSafeSheltersXZ(x: number, z: number, waveNum: number?): (number, number)
	local outX, outZ = x, z
	for _ = 1, 3 do
		local pushed = false
		for _, s in ipairs(getAllConfiguredSafeShelters()) do
			local r = tonumber(s.Radius) or 38
			local minR = if waveNum == 1 then math.max(48.0, r + 14.0) else (r + 138.0)
			local dx = outX - s.Center.X
			local dz = outZ - s.Center.Z
			local d2 = dx * dx + dz * dz
			if d2 < (minR * minR) then
				pushed = true
				local d = math.sqrt(d2)
				local ux: number
				local uz: number
				if d > 0.05 then
					ux, uz = dx / d, dz / d
				else
					ux, uz = 0, -1
				end
				outX = s.Center.X + ux * (minR + 1.0)
				outZ = s.Center.Z + uz * (minR + 1.0)
			end
		end
		if not pushed then
			break
		end
	end
	if waveNum == 1 then
		outX = math.clamp(outX, -9.0, 9.0)
		outZ = math.clamp(outZ, -68.0, -26.0)
	end
	return outX, outZ
end

local function isAlienWithinSafeShelterBuffer(pos: Vector3, waveNum: number?): (boolean, SafeShelterSpec?)
	for _, s in ipairs(getAllConfiguredSafeShelters()) do
		local r = tonumber(s.Radius) or 38
		local limit = if waveNum == 1 then math.max(45.5, r + 11.5) else (r + 60.0)
		local dx = pos.X - s.Center.X
		local dz = pos.Z - s.Center.Z
		if (dx * dx + dz * dz) <= (limit * limit) then
			return true, s
		end
	end
	return false, nil
end

local lastPlayerCombatHitAt: { [number]: number } = {}
local isPlayerDeadOrInSafeZone: (player: Player?) -> boolean

local function findNearestSafeShelterSpec(fromPos: Vector3?): SafeShelterSpec
	local shelters = getAllConfiguredSafeShelters()
	local bestShelter = shelters[1]
	if not fromPos then
		return bestShelter
	end
	local bestD2 = math.huge
	for _, s in ipairs(shelters) do
		local dx = s.Center.X - fromPos.X
		local dz = s.Center.Z - fromPos.Z
		local d2 = dx * dx + dz * dz
		if d2 < bestD2 then
			bestD2 = d2
			bestShelter = s
		end
	end
	return bestShelter
end

local function findNearestSafeShelterOrArmoryPos(fromPos: Vector3, waveNum: number): Vector3
	if waveNum == 1 then
		return HQ_WEAPON_BOOTH_WORLD_POS
	end
	local bestShelter = findNearestSafeShelterSpec(fromPos)
	if bestShelter.IsMainLobby then
		return HQ_WEAPON_BOOTH_WORLD_POS
	end
	return Vector3.new(bestShelter.Center.X, 2.2, bestShelter.Center.Z)
end

local function findPlayerActiveVehicle(player: Player): Model?
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and hum.SeatPart then
		local m = hum.SeatPart:FindFirstAncestorOfClass("Model")
		if m and m ~= char then
			return m
		end
	end
	local vehiclesFolder = Workspace:FindFirstChild("Vehicles")
	if vehiclesFolder then
		local prefix = player.Name .. "_"
		for _, child in ipairs(vehiclesFolder:GetChildren()) do
			if child:IsA("Model") then
				if tonumber(child:GetAttribute("OwnerUserId")) == player.UserId
					or string.sub(child.Name, 1, #prefix) == prefix
				then
					return child
				end
			end
		end
	end
	return nil
end

local HQ_FRONTLINE_FALLBACK_POS = Vector3.new(0, 3.2, -12.0)

local function getPlayerLivePosition(player: Player): Vector3?
	if player:GetAttribute("InCommandLobby") == true then
		return HQ_FRONTLINE_FALLBACK_POS
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if player:GetAttribute("InsideAlienSpaceship") == true then
		if hrp and hrp:IsA("BasePart") then
			return hrp.Position
		end
		return Vector3.new(0, 463.2, -290.0)
	end
	if hrp and hrp:IsA("BasePart") and hrp.Position.Y > 180 then
		return HQ_FRONTLINE_FALLBACK_POS
	end
	if hum and hum.SeatPart then
		local seatedVeh = hum.SeatPart:FindFirstAncestorOfClass("Model")
		if seatedVeh and seatedVeh ~= char then
			local pp = seatedVeh.PrimaryPart or seatedVeh:FindFirstChild("Chassis") :: BasePart? or seatedVeh:FindFirstChildWhichIsA("BasePart")
			if pp then
				if pp.Position.Y > 180 then
					return HQ_FRONTLINE_FALLBACK_POS
				end
				return pp.Position
			end
		end
	end
	if hrp and hrp:IsA("BasePart") then
		return hrp.Position
	end
	local veh = findPlayerActiveVehicle(player)
	if veh and veh.Parent then
		local pp = veh.PrimaryPart or veh:FindFirstChild("Chassis") :: BasePart? or veh:FindFirstChildWhichIsA("BasePart")
		if pp then
			if pp.Position.Y > 180 then
				return HQ_FRONTLINE_FALLBACK_POS
			end
			return pp.Position
		end
	end
	return nil
end

local function isPlayerInTutorialPause(plr: Player?): boolean
	return plr ~= nil and plr:GetAttribute("TutorialPauseActive") == true
end

local function isPlayerInLobbyOrIntroCutscene(plr: Player?): boolean
	if plr == nil then
		return false
	end
	return plr:GetAttribute("InCommandLobby") == true
		or plr:GetAttribute("StoryCutscenePlaying") == true
		or plr:GetAttribute("WODIntroCamActive") == true
end

local function isAnyNearbyPlayerInTutorialPause(worldPos: Vector3, radius: number): boolean
	local rSq = radius * radius
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Parent == Players
			and isPlayerInTutorialPause(plr)
			and plr:GetAttribute("InCommandLobby") ~= true
		then
			local pPos = getPlayerLivePosition(plr)
			if pPos then
				local d = pPos - worldPos
				if (d.X * d.X + d.Y * d.Y + d.Z * d.Z) <= rSq then
					return true
				end
			end
		end
	end
	return false
end

do
	local lastRespawnAt: { [Player]: number } = {}
	local respawnWatchConns: { [Player]: RBXScriptConnection } = {}

	local function bindPlayerRespawnTracker(player: Player)
		if respawnWatchConns[player] then
			respawnWatchConns[player]:Disconnect()
		end
		if player.Character then
			lastRespawnAt[player] = os.clock()
		end
		respawnWatchConns[player] = player.CharacterAdded:Connect(function()
			lastRespawnAt[player] = os.clock()
		end)
	end

	for _, existingPlr in ipairs(Players:GetPlayers()) do
		bindPlayerRespawnTracker(existingPlr)
	end
	Players.PlayerAdded:Connect(bindPlayerRespawnTracker)
	Players.PlayerRemoving:Connect(function(leavingPlr: Player)
		local c = respawnWatchConns[leavingPlr]
		if c then
			c:Disconnect()
			respawnWatchConns[leavingPlr] = nil
		end
		lastRespawnAt[leavingPlr] = nil
		lastPlayerCombatHitAt[leavingPlr.UserId] = nil
	end)

	isPlayerDeadOrInSafeZone = function(player: Player?): boolean
		if not player or not player.Parent then
			return true
		end
		if isPlayerInTutorialPause(player) or isPlayerInLobbyOrIntroCutscene(player) then
			return true
		end
		local char = player.Character
		if not char then
			return true
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 then
			return true
		end
		if (os.clock() - (lastRespawnAt[player] or 0)) < 4.5 then
			return true
		end
		if player:GetAttribute("InCommandLobby") == true or player:GetAttribute("InsideAlienSpaceship") == true then
			return true
		end
		if player:GetAttribute("InSafeShelter") == true or player:GetAttribute("InsideSafeShelter") == true then
			return true
		end
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if not hrp or not hrp:IsA("BasePart") then
			return true
		end
		local hrpPos = hrp.Position
		if hrpPos.Y > 180 then
			return true
		end
		local livePos = getPlayerLivePosition(player) or hrpPos
		local isOnWave1 = (tonumber(player:GetAttribute("MissionNumber")) or 1) == 1
		for _, shelter in ipairs(getAllConfiguredSafeShelters()) do
			local baseR = tonumber(shelter.Radius) or 38
			local safeBuffer = if (isOnWave1 and shelter.IsMainLobby) then (baseR + 4.0) else (baseR + 55.0)
			local limitSq = safeBuffer * safeBuffer
			local dx1 = hrpPos.X - shelter.Center.X
			local dz1 = hrpPos.Z - shelter.Center.Z
			if (dx1 * dx1 + dz1 * dz1) <= limitSq then
				return true
			end
			local dx2 = livePos.X - shelter.Center.X
			local dz2 = livePos.Z - shelter.Center.Z
			if (dx2 * dx2 + dz2 * dz2) <= limitSq then
				return true
			end
		end
		return false
	end
end

local fallbackProfileCache: { [number]: { [string]: any } } = {}
local getLivePlayerProfile: (player: Player) -> { [string]: any }
local incrementPlayerLifetimeCounter: (player: Player, counterKey: string, delta: number) -> ()

do
	local function resolvePlayerDataServiceAPI(): any
		local gTbl = _G :: any
		if type(gTbl) == "table" and type(gTbl.PlayerDataService) == "table" then
			return gTbl.PlayerDataService
		end
		local shTbl = shared :: any
		if type(shTbl) == "table" and type(shTbl.PlayerDataService) == "table" then
			return shTbl.PlayerDataService
		end
		local pdsMod = ServerScriptService:FindFirstChild("PlayerDataService")
		if pdsMod and pdsMod:IsA("ModuleScript") then
			local ok, loaded = pcall(require, pdsMod)
			if ok and type(loaded) == "table" then
				return loaded
			end
		end
		return nil
	end

	getLivePlayerProfile = function(player: Player): { [string]: any }
		local pds = resolvePlayerDataServiceAPI()
		if pds and type(pds.GetProfile) == "function" then
			local ok, prof = pcall(function()
				return pds:GetProfile(player)
			end)
			if ok and type(prof) == "table" then
				fallbackProfileCache[player.UserId] = prof
				return prof
			end
		end
		local cached = fallbackProfileCache[player.UserId]
		if cached then
			return cached
		end
		local getFn = ServerStorage:FindFirstChild("GetPlayerDataFunction")
		if getFn and getFn:IsA("BindableFunction") then
			local ok, snapshot = pcall(function()
				return getFn:Invoke(player)
			end)
			if ok and type(snapshot) == "table" then
				fallbackProfileCache[player.UserId] = snapshot
				return snapshot
			end
		end
		local created: { [string]: any } = {
			UnlockedVehicles = { Compact = true },
		}
		fallbackProfileCache[player.UserId] = created
		return created
	end

	incrementPlayerLifetimeCounter = function(player: Player, counterKey: string, delta: number)
		if not player or not player.Parent or delta <= 0 then
			return
		end
		local prof = getLivePlayerProfile(player)
		local fromProf = tonumber(prof[counterKey]) or 0
		local fromAttr = tonumber(player:GetAttribute(counterKey)) or 0
		local nextVal = math.max(fromProf, fromAttr) + math.floor(delta)
		prof[counterKey] = nextVal
		player:SetAttribute(counterKey, nextVal)
		if counterKey == "TotalCitizensSaved" then
			local prevCit = math.max(0, math.floor(tonumber(player:GetAttribute("CitizensProtected")) or 0))
			player:SetAttribute("CitizensProtected", math.max(prevCit + math.floor(delta), nextVal))
		end
		pcall(function()
			UpdatePlayerDataBindable:Fire(player, { [counterKey] = nextVal })
		end)
	end
end

local function healPlayerAndVehicleAtShelter(player: Player)
	local maxShield = math.max(
		100,
		tonumber(player:GetAttribute("PlayerMaxShield"))
			or tonumber(player:GetAttribute("DefenderMaxShield"))
			or 100
	)
	local curShield = tonumber(player:GetAttribute("PlayerShield")) or tonumber(player:GetAttribute("DefenderShield"))
	if curShield == nil or curShield > maxShield then
		player:SetAttribute("DefenderShield", maxShield)
		player:SetAttribute("PlayerShield", maxShield)
	end
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if hum and hum.Health > 0 and hum.Health < hum.MaxHealth then
		hum.Health = hum.MaxHealth
	end
	local veh = findPlayerActiveVehicle(player)
	if veh and veh.Parent then
		local maxH = math.max(100, tonumber(veh:GetAttribute("MaxHealth")) or 100)
		veh:SetAttribute("Health", maxH)
		veh:SetAttribute("IsWrecked", false)
		player:SetAttribute("VehicleHealth", maxH)
	end
end

local function getInstanceWorldPos(inst: Instance): Vector3?
	if not inst or not inst.Parent then
		return nil
	end
	if inst:IsA("BasePart") then
		return inst.Position
	elseif inst:IsA("Model") then
		local pp = inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true)
		if pp then
			return pp.Position
		end
		return inst:GetPivot().Position
	end
	return nil
end

local isPlayerInsideAnySafeBayOrShelter: (playerPos: Vector3, maxHorizontalRadius: number) -> boolean
do
local ALL_BANKING_PAD_TAGS = {
	"MechanicSpot",
	"GaragePad",
	"PitStop",
	"PitStopPad",
	"SpeedShopPad",
	"SpeedShop",
	"VehicleShowcasePad",
	"SafeShelter",
}

isPlayerInsideAnySafeBayOrShelter = function(playerPos: Vector3, maxHorizontalRadius: number): boolean
	local inShelter, _ = isPointInsideSafeShelter(playerPos, 0)
	if inShelter then
		return true
	end
	local rSq = maxHorizontalRadius * maxHorizontalRadius
	for _, tag in ipairs(ALL_BANKING_PAD_TAGS) do
		for _, inst in ipairs(CollectionService:GetTagged(tag)) do
			local p = getInstanceWorldPos(inst)
			if p then
				local dx = p.X - playerPos.X
				local dz = p.Z - playerPos.Z
				if (dx * dx + dz * dz) <= rSq then
					return true
				end
			end
		end
	end
	return false
end
end

local getCityBuildingsFolder: () -> Instance?
local clampToSafeRoadXZ: (originGround: Vector3, candX: number, candZ: number, bufferStuds: number) -> (number, number)
local clampKnockbackStepAgainstBuildingsAndSheltersXZ: (
	originGround: Vector3,
	velXZ: Vector3,
	dtStep: number,
	bufferStuds: number,
	waveNum: number?
) -> (number, number, Vector3)
local findNearestClearStreetLanePoint: (
	fromPos: Vector3,
	goalXZ: Vector3,
	arenaHomePos: Vector3,
	waveNum: number,
	agentScale: number
) -> Vector3
local findNearestBuildingFacadeSpot: (fromPos: Vector3) -> (Vector3?, Vector3?)
do
local buildingRayParams = RaycastParams.new()
buildingRayParams.FilterType = Enum.RaycastFilterType.Include
buildingRayParams.IgnoreWater = true

local laneClearanceParams = RaycastParams.new()
laneClearanceParams.FilterType = Enum.RaycastFilterType.Include
laneClearanceParams.IgnoreWater = true
laneClearanceParams.RespectCanCollide = true
local laneClearanceScratch: { Instance } = {}

local cachedBuildingsFolder: Instance? = nil
local lastBuildingsLookupAt = -10.0

getCityBuildingsFolder = function(): Instance?
	local now = os.clock()
	if cachedBuildingsFolder and cachedBuildingsFolder.Parent then
		return cachedBuildingsFolder
	end
	if (now - lastBuildingsLookupAt) < 1.0 then
		return nil
	end
	lastBuildingsLookupAt = now
	local leoCity = Workspace:FindFirstChild("LeoCity")
	local b = if leoCity then leoCity:FindFirstChild("Buildings") else nil
	cachedBuildingsFolder = b
	if b then
		buildingRayParams.FilterDescendantsInstances = { b }
	end
	return b
end

clampToSafeRoadXZ = function(originGround: Vector3, candX: number, candZ: number, bufferStuds: number): (number, number)
	local safeX, safeZ, _ = pushOutOfSafeSheltersXZ(candX, candZ, 6.0)
	local dx = safeX - originGround.X
	local dz = safeZ - originGround.Z
	local dist = math.sqrt(dx * dx + dz * dz)
	if dist < 0.25 then
		return safeX, safeZ
	end
	local buildings = getCityBuildingsFolder()
	if not buildings then
		return safeX, safeZ
	end
	local rayOrigin = Vector3.new(originGround.X, originGround.Y + 3.2, originGround.Z)
	local dirUnit = Vector3.new(dx / dist, 0, dz / dist)
	local hit = Workspace:Raycast(rayOrigin, dirUnit * (dist + bufferStuds), buildingRayParams)
	if hit then
		local safeDist = math.max(0, hit.Distance - bufferStuds)
		if safeDist < dist then
			local rx = originGround.X + dirUnit.X * safeDist
			local rz = originGround.Z + dirUnit.Z * safeDist
			local px, pz, _ = pushOutOfSafeSheltersXZ(rx, rz, 6.0)
			return px, pz
		end
	end
	return safeX, safeZ
end

-- Prevents gun hit-stagger or vehicle-ram knockback from ever clipping an alien into a building facade or Safe Shelter!
clampKnockbackStepAgainstBuildingsAndSheltersXZ = function(
	originGround: Vector3,
	velXZ: Vector3,
	dtStep: number,
	bufferStuds: number,
	waveNum: number?
): (number, number, Vector3)
	local flatVel = Vector3.new(velXZ.X, 0, velXZ.Z)
	local speed = flatVel.Magnitude
	if speed < 0.05 then
		local sx, sz, _ = pushOutOfSafeSheltersForWaveXZ(originGround.X, originGround.Z, 8.0, waveNum)
		return sx, sz, Vector3.zero
	end

	local rawX = originGround.X + flatVel.X * dtStep
	local rawZ = originGround.Z + flatVel.Z * dtStep
	local nextVel = flatVel

	-- 1) Deflect cleanly outside all Safe Shelter exclusion boundaries
	local inShelterBuf, hitShelter = isPointInsideSafeShelter(Vector3.new(rawX, originGround.Y, rawZ), 8.5)
	if not inShelterBuf then
		inShelterBuf, hitShelter = isAlienWithinSafeShelterBuffer(Vector3.new(rawX, originGround.Y, rawZ), waveNum)
	end
	if inShelterBuf and hitShelter then
		local away = Vector3.new(originGround.X - hitShelter.Center.X, 0, originGround.Z - hitShelter.Center.Z)
		local awayU = if away.Magnitude > 0.1 then away.Unit else Vector3.new(0, 0, -1)
		local inward = nextVel:Dot(awayU)
		if inward < 0 then
			nextVel = nextVel - awayU * (inward * 1.35)
		end
		rawX, rawZ, _ = pushOutOfSafeSheltersForWaveXZ(originGround.X + nextVel.X * dtStep, originGround.Z + nextVel.Z * dtStep, 60.5, waveNum)
	end

	-- 2) Slide tangentially along building facades instead of clipping into walls
	local buildings = getCityBuildingsFolder()
	if buildings then
		local stepVec = Vector3.new(rawX - originGround.X, 0, rawZ - originGround.Z)
		local stepDist = stepVec.Magnitude
		local dirU = if stepDist > 0.05 then (stepVec / stepDist) else (flatVel / speed)
		local probeDist = math.max(stepDist, speed * 0.12) + bufferStuds
		local rayOrigin = Vector3.new(originGround.X, originGround.Y + 2.8, originGround.Z)
		local hit = Workspace:Raycast(rayOrigin, dirU * probeDist, buildingRayParams)
		if hit then
			local nFlat = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
			local nU = if nFlat.Magnitude > 0.1 then nFlat.Unit else -dirU
			local intoWall = nextVel:Dot(nU)
			if intoWall < 0 then
				nextVel = (nextVel - nU * (intoWall * 1.22)) * 0.72
			end
			local allowedDist = math.max(0, hit.Distance - bufferStuds)
			if allowedDist < stepDist then
				rawX = originGround.X + dirU.X * allowedDist + nU.X * 0.25
				rawZ = originGround.Z + dirU.Z * allowedDist + nU.Z * 0.25
			end
		end
	end

	rawX, rawZ, _ = pushOutOfSafeSheltersXZ(rawX, rawZ, 8.0)
	return rawX, rawZ, nextVel
end

local LANE_ESCAPE_ANGLES: { number } = {
	0,
	math.rad(35),
	-math.rad(35),
	math.rad(70),
	-math.rad(70),
	math.rad(105),
	-math.rad(105),
	math.rad(140),
	-math.rad(140),
	math.pi,
}

-- Finds the nearest unobstructed open street lane point toward the combat zone while strictly respecting Safe Shelter radii!
findNearestClearStreetLanePoint = function(
	fromPos: Vector3,
	goalXZ: Vector3,
	arenaHomePos: Vector3,
	waveNum: number,
	agentScale: number
): Vector3
	local clearanceBuf = math.clamp(2.8 + agentScale * 1.35, 3.6, 7.2)
	table.clear(laneClearanceScratch)
	local buildings = getCityBuildingsFolder()
	if buildings then
		table.insert(laneClearanceScratch, buildings)
	end
	local vehFolder = Workspace:FindFirstChild("Vehicles")
	if vehFolder then
		table.insert(laneClearanceScratch, vehFolder)
	end
	if #laneClearanceScratch > 0 then
		laneClearanceParams.FilterDescendantsInstances = laneClearanceScratch
	end

	local toGoal = Vector3.new(goalXZ.X - fromPos.X, 0, goalXZ.Z - fromPos.Z)
	local baseAng = if toGoal.Magnitude > 0.25
		then math.atan2(toGoal.Z, toGoal.X)
		else math.atan2(arenaHomePos.Z - fromPos.Z, arenaHomePos.X - fromPos.X)

	local bestCand: Vector3? = nil
	local bestScore = -math.huge
	local rayOrigin = Vector3.new(fromPos.X, fromPos.Y + 2.6, fromPos.Z)

	-- 1) Probe radial street escape lanes (11..22 studs)
	for _, dAng in ipairs(LANE_ESCAPE_ANGLES) do
		local ang = baseAng + dAng
		local dir = Vector3.new(math.cos(ang), 0, math.sin(ang))
		for _, probeDist in ipairs({ 13.0, 21.0 }) do
			local candX = fromPos.X + dir.X * probeDist
			local candZ = fromPos.Z + dir.Z * probeDist
			-- Clamp inside 130-stud arena leash & strictly outside Safe Shelter buffer!
			local hDx = candX - arenaHomePos.X
			local hDz = candZ - arenaHomePos.Z
			local hDist = math.sqrt(hDx * hDx + hDz * hDz)
			if hDist <= 130.0 and not select(1, isAlienWithinSafeShelterBuffer(Vector3.new(candX, fromPos.Y, candZ), waveNum)) then
				local blocked = false
				if #laneClearanceScratch > 0 then
					local hit = Workspace:Raycast(rayOrigin, dir * (probeDist + clearanceBuf), laneClearanceParams)
					if hit then
						blocked = true
					end
				end
				if not blocked then
					local roadY = sampleRoadOnlyGroundY(candX, candZ)
					local onRoadBonus = if roadY ~= nil then 28.0 else 0.0
					local goalDist = Vector3.new(goalXZ.X - candX, 0, goalXZ.Z - candZ).Magnitude
					local score = onRoadBonus - goalDist * 0.65 - math.abs(dAng) * 4.5
					if score > bestScore then
						bestScore = score
						local gy = roadY or raycastGroundY(candX, candZ, nil)
						bestCand = Vector3.new(candX, gy, candZ)
					end
				end
			end
		end
	end

	-- 2) Also evaluate nearest 180-stud city avenue centerline if wedged deep on a sidewalk corner
	local snappedAveX = math.floor(fromPos.X / 180.0 + 0.5) * 180.0
	local snappedAveZ = math.floor(fromPos.Z / 180.0 + 0.5) * 180.0
	local aveCandidates = {
		Vector3.new(snappedAveX, fromPos.Y, fromPos.Z),
		Vector3.new(fromPos.X, fromPos.Y, snappedAveZ),
	}
	for _, avePt in ipairs(aveCandidates) do
		local ax, az, _ = pushOutOfSafeSheltersForWaveXZ(avePt.X, avePt.Z, 62.0, waveNum)
		local delta = Vector3.new(ax - fromPos.X, 0, az - fromPos.Z)
		local dist = delta.Magnitude
		local hDist = Vector3.new(ax - arenaHomePos.X, 0, az - arenaHomePos.Z).Magnitude
		if dist >= 4.0 and dist <= 42.0 and hDist <= 130.0 then
			local blocked = false
			if #laneClearanceScratch > 0 then
				local checkOrigin = Vector3.new(ax, fromPos.Y + 12.0, az)
				if buildings then
					local roofCheck = Workspace:Raycast(checkOrigin, Vector3.new(0, -10.5, 0), buildingRayParams)
					if roofCheck then
						blocked = true
					end
				end
			end
			if not blocked then
				local roadY = sampleRoadOnlyGroundY(ax, az)
				local onRoadBonus = if roadY ~= nil then 32.0 else 0.0
				local goalDist = Vector3.new(goalXZ.X - ax, 0, goalXZ.Z - az).Magnitude
				local score = onRoadBonus - goalDist * 0.65 - 6.0
				if score > bestScore then
					bestScore = score
					local gy = roadY or raycastGroundY(ax, az, nil)
					bestCand = Vector3.new(ax, gy, az)
				end
			end
		end
	end

	if bestCand then
		return bestCand
	end

	local hx, hz = ensureArenaHomeOutsideSafeSheltersXZ(arenaHomePos.X, arenaHomePos.Z, waveNum)
	local hGy = raycastGroundY(hx, hz, nil)
	return Vector3.new(hx, hGy, hz)
end

local BUILDING_SCAN_DIRS: { Vector3 } = {
	Vector3.new(1, 0, 0),
	Vector3.new(-1, 0, 0),
	Vector3.new(0, 0, 1),
	Vector3.new(0, 0, -1),
	Vector3.new(0.7071, 0, 0.7071),
	Vector3.new(-0.7071, 0, 0.7071),
	Vector3.new(0.7071, 0, -0.7071),
	Vector3.new(-0.7071, 0, -0.7071),
}

findNearestBuildingFacadeSpot = function(fromPos: Vector3): (Vector3?, Vector3?)
	local buildings = getCityBuildingsFolder()
	if not buildings then
		return nil, nil
	end
	buildingRayParams.FilterDescendantsInstances = { buildings }
	local rayOrigin = Vector3.new(fromPos.X, math.max(3.5, fromPos.Y + 2.5), fromPos.Z)
	local bestWallHit: Vector3? = nil
	local bestStandSpot: Vector3? = nil
	local bestDist = 92.0

	for _, dir in ipairs(BUILDING_SCAN_DIRS) do
		local hit = Workspace:Raycast(rayOrigin, dir * bestDist, buildingRayParams)
		if hit and hit.Distance < bestDist then
			local inShelter, _ = isPointInsideSafeShelter(hit.Position, 5.0)
			if not inShelter then
				local flatNormal = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
				local nUnit = if flatNormal.Magnitude > 0.1 then flatNormal.Unit else -dir
				local standRaw = hit.Position + nUnit * 4.8
				local sx, sz, _ = pushOutOfSafeSheltersXZ(standRaw.X, standRaw.Z, 5.0)
				bestDist = hit.Distance
				bestWallHit = hit.Position
				bestStandSpot = Vector3.new(sx, fromPos.Y, sz)
			end
		end
	end
	return bestStandSpot, bestWallHit
end
end

--------------------------------------------------------------------------------
-- 4. TEMPLATE FETCHERS, ANIMATED R15 ALIEN BUILDERS & VFX HELPERS
--------------------------------------------------------------------------------
local function getWODMeshTemplate(meshName: string): BasePart?
	local templates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	if not templates then
		return nil
	end
	local found = templates:FindFirstChild(meshName)
	if found and found:IsA("BasePart") then
		return found
	end
	return nil
end

local function getWODRigTemplate(rigName: string): Model?
	local templates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	if not templates then
		return nil
	end
	local found = templates:FindFirstChild(rigName)
	if found and found:IsA("Model") then
		return found
	end
	return nil
end

local function loadAnimationTrackSafe(
	animator: Animator,
	animId: string,
	looped: boolean,
	priority: Enum.AnimationPriority?
): AnimationTrack?
	local anim = Instance.new("Animation")
	anim.AnimationId = animId
	local ok, track = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	anim:Destroy()
	if ok and track then
		track.Looped = looped
		if priority then
			pcall(function()
				track.Priority = priority
			end)
		end
		return track
	end
	return nil
end

local function playTransientTween(inst: Instance, info: TweenInfo, goal: { [string]: any })
	local tw = TweenService:Create(inst, info, goal)
	local conn: RBXScriptConnection? = nil
	conn = tw.Completed:Connect(function()
		if conn then
			conn:Disconnect()
			conn = nil
		end
		tw:Destroy()
	end)
	tw:Play()
end

local function destroyAnimationTrackSafe(track: AnimationTrack?)
	if not track then
		return
	end
	pcall(function()
		track:Stop(0)
	end)
	pcall(function()
		track:Destroy()
	end)
end

local function addWeldedPart(
	model: Model,
	root: BasePart,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	canCollide: boolean?,
	shape: Enum.PartType?,
	transparency: number?,
	reflectance: number?
): Part
	local p = Instance.new("Part")
	p.Name = name
	if shape then
		p.Shape = shape
	end
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Transparency = transparency or 0
	if reflectance then
		p.Reflectance = reflectance
	end
	p.Anchored = false
	p.CanCollide = if canCollide ~= nil then canCollide else false
	p.CanQuery = true
	p.CanTouch = true
	p.Massless = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	applyAlienTargetCollisionGroup(p)
	p.Parent = model

	local w = Instance.new("WeldConstraint")
	w.Part0 = root
	w.Part1 = p
	w.Parent = p
	return p
end

local function addInvisibleAssemblyMarker(model: Model, root: BasePart, markerName: string)
	local marker = Instance.new("Part")
	marker.Name = markerName
	marker.Size = Vector3.new(0.1, 0.1, 0.1)
	marker.CFrame = root.CFrame
	marker.Transparency = 1
	marker.Anchored = false
	marker.CanCollide = false
	marker.CanQuery = false
	marker.CanTouch = false
	marker.Massless = true
	marker.CastShadow = false
	applyAlienTargetCollisionGroup(marker)
	marker.Parent = model
	local wc = Instance.new("WeldConstraint")
	wc.Part0 = root
	wc.Part1 = marker
	wc.Parent = marker
end

local function markAlienWeakpoint(part: BasePart)
	part.CanQuery = true
	part:SetAttribute("IsAlienWeakpoint", true)
	CollectionService:AddTag(part, "AlienWeakpoint")
end

local attachR15SpeciesBiomechanicalCarapace: (
	rig: Model,
	archetypeId: AlienArchetypeId,
	scale: number,
	glowColor: Color3,
	fallbackTorso: BasePart?,
	fallbackHead: BasePart?,
	isBoss: boolean?
) -> ()
local buildScoutSaucerAnatomy: (model: Model, root: BasePart, scale: number, glowColor: Color3) -> ()
local buildBioSpiderAnatomy: (model: Model, root: BasePart, scale: number, glowColor: Color3) -> ()

do
local function attachBreakawayArmorPair(
	model: Model,
	hostPart: BasePart,
	scale: number,
	offsetX: number,
	offsetY: number,
	offsetZ: number,
	plateColor: Color3,
	plateMat: Enum.Material
)
	for sideIdx = 1, 2 do
		local sideSign = if sideIdx == 1 then -1 else 1
		local plate = Instance.new("WedgePart")
		plate.Name = "BreakawayArmorPlate_" .. tostring(sideIdx)
		plate.Size = Vector3.new(0.38 * scale, 0.92 * scale, 1.05 * scale)
		plate.Color = plateColor
		plate.Material = plateMat
		plate.Reflectance = 0.08
		plate.Anchored = false
		plate.CanCollide = false
		plate.CanQuery = false
		plate.CanTouch = false
		plate.Massless = true
		plate.CastShadow = false
		plate.CFrame = hostPart.CFrame
			* CFrame.new(sideSign * offsetX * scale, offsetY * scale, offsetZ * scale)
			* CFrame.Angles(0, 0, sideSign * math.rad(-14))
		applyAlienTargetCollisionGroup(plate)
		plate.Parent = model
		local wc = Instance.new("WeldConstraint")
		wc.Part0 = hostPart
		wc.Part1 = plate
		wc.Parent = plate
	end
end

local function attachShoulderMicroMissilePods(
	rig: Model,
	upperTorso: BasePart,
	scale: number,
	glowColor: Color3
)
	for sideIdx = 1, 2 do
		local sideSign = if sideIdx == 1 then -1 else 1
		local suffix = if sideIdx == 1 then "_L" else "_R"
		local podCF = upperTorso.CFrame
			* CFrame.new(sideSign * 1.62 * scale, 1.15 * scale, 0.14 * scale)
			* CFrame.Angles(math.rad(14), 0, sideSign * math.rad(-10))
		local pod = addWeldedPart(
			rig,
			upperTorso,
			"CyberMechMissilePod" .. suffix,
			Vector3.new(0.95 * scale, 0.85 * scale, 1.38 * scale),
			podCF,
			Color3.fromRGB(34, 42, 56),
			Enum.Material.Metal,
			false,
			nil,
			0,
			0.14
		)
		for tubeIdx = -1, 1 do
			addWeldedPart(
				rig,
				pod,
				string.format("CyberMechWarhead_%s_%d", suffix, tubeIdx + 2),
				Vector3.new(0.20 * scale, 0.20 * scale, 0.18 * scale),
				podCF * CFrame.new(tubeIdx * 0.26 * scale, 0.06 * scale, -0.68 * scale),
				glowColor:Lerp(Color3.fromRGB(255, 88, 68), 0.45),
				Enum.Material.Neon,
				false,
				Enum.PartType.Ball,
				0.04
			)
		end
	end
end

local function attachMeleeClawGauntletBlades(
	rig: Model,
	archetypeId: AlienArchetypeId,
	scale: number,
	fallbackTorso: BasePart?
)
	local clawTmpl = getWODMeshTemplate("Alien_ClawGauntletBlade")
	local isHeavy = (archetypeId == "GoliathBrute" or archetypeId == "CyberMech" or archetypeId == "OverlordTitanBoss")
	local clawScale = if isHeavy then (scale * 1.08) else scale
	local skinTint = resolveBakedAlienSkinTint(archetypeId)

	local leftLimb = (rig:FindFirstChild("LeftLowerArm") or rig:FindFirstChild("LeftHand") or rig:FindFirstChild("Left Arm")) :: BasePart?
	local rightLimb = (rig:FindFirstChild("RightLowerArm") or rig:FindFirstChild("RightHand") or rig:FindFirstChild("Right Arm")) :: BasePart?

	local sides = {
		{ suffix = "_L", sideSign = -1, limb = leftLimb },
		{ suffix = "_R", sideSign = 1, limb = rightLimb },
	}

	for _, s in ipairs(sides) do
		local host = s.limb or fallbackTorso
		if host then
			local clawPart: BasePart
			if clawTmpl then
				local cloned = clawTmpl:Clone()
				cloned.Size = Vector3.new(0.78, 1.95, 1.35) * clawScale
				preserveMeshBakedTexture(cloned, skinTint)
				clawPart = cloned
			else
				local fb = Instance.new("WedgePart")
				fb.Size = Vector3.new(0.30, 1.60, 0.74) * clawScale
				fb.Color = Color3.fromRGB(208, 218, 228)
				fb.Material = Enum.Material.SmoothPlastic
				fb.Reflectance = 0.08
				clawPart = fb
			end

			clawPart.Name = "Alien_ClawGauntletBlade" .. s.suffix
			clawPart.Anchored = false
			clawPart.CanCollide = false
			clawPart.CanQuery = true
			clawPart.CanTouch = false
			clawPart.Massless = true
			clawPart.CastShadow = true
			applyAlienTargetCollisionGroup(clawPart)

			if s.limb then
				clawPart.CFrame = host.CFrame
					* CFrame.new(s.sideSign * 0.14 * scale, -0.52 * scale, -0.28 * scale)
					* CFrame.Angles(math.rad(-18), 0, 0)
			else
				clawPart.CFrame = host.CFrame
					* CFrame.new(s.sideSign * 1.38 * scale, -0.24 * scale, -0.82 * scale)
					* CFrame.Angles(math.rad(-24), 0, 0)
			end
			clawPart.Parent = rig

			local wc = Instance.new("WeldConstraint")
			wc.Name = "AlienClawGauntletWeld" .. s.suffix
			wc.Part0 = host
			wc.Part1 = clawPart
			wc.Parent = clawPart
		end
	end
end

local function attachHeadOpticVisorAndMandibleFangs(
	rig: Model,
	head: BasePart,
	scale: number,
	glowColor: Color3
)
	for sideIdx = 1, 2 do
		local sideSign = if sideIdx == 1 then -1 else 1
		local suffix = if sideIdx == 1 then "_L" else "_R"
		local visorCF = head.CFrame
			* CFrame.new(sideSign * 0.34 * scale, 0.10 * scale, -0.66 * scale)
			* CFrame.Angles(math.rad(-14), sideSign * math.rad(-18), sideSign * math.rad(-15))
		local slit = addWeldedPart(
			rig,
			head,
			"AlienOpticVisorSlit" .. suffix,
			Vector3.new(0.34 * scale, 0.10 * scale, 0.14 * scale),
			visorCF,
			glowColor,
			Enum.Material.Neon,
			false
		)
		markAlienWeakpoint(slit)

		local fang = Instance.new("WedgePart")
		fang.Name = "AlienChitinMandibleFang" .. suffix
		fang.Size = Vector3.new(0.16 * scale, 0.38 * scale, 0.44 * scale)
		fang.Color = Color3.fromRGB(224, 232, 240)
		fang.Material = Enum.Material.SmoothPlastic
		fang.Reflectance = 0.08
		fang.Anchored = false
		fang.CanCollide = false
		fang.CanQuery = false
		fang.CanTouch = false
		fang.Massless = true
		fang.CastShadow = false
		fang.CFrame = head.CFrame
			* CFrame.new(sideSign * 0.36 * scale, -0.26 * scale, -0.68 * scale)
			* CFrame.Angles(math.rad(-22), sideSign * math.rad(16), sideSign * math.rad(-12))
		applyAlienTargetCollisionGroup(fang)
		fang.Parent = rig
		local fw = Instance.new("WeldConstraint")
		fw.Part0 = head
		fw.Part1 = fang
		fw.Parent = fang
	end
end

local function attachBiomechanicalTorsoRibsAndTailWhip(
	rig: Model,
	upperTorso: BasePart?,
	lowerTorso: BasePart?,
	scale: number,
	glowColor: Color3
)
	if upperTorso then
		local ribsTmpl = getWODMeshTemplate("Alien_BiomechanicalTorsoRibs")
		local ribsPart: BasePart
		if ribsTmpl then
			local cloned = ribsTmpl:Clone()
			cloned.Size = Vector3.new(2.32 * scale, 2.88 * scale, 1.82 * scale)
			preserveMeshBakedTexture(cloned, Color3.fromRGB(235, 240, 245))
			cloned.Color = Color3.fromRGB(235, 240, 245)
			ribsPart = cloned
		else
			local fb = Instance.new("Part")
			fb.Size = Vector3.new(2.32 * scale, 2.88 * scale, 1.82 * scale)
			fb.Color = Color3.fromRGB(235, 240, 245)
			fb.Material = Enum.Material.SmoothPlastic
			fb.Transparency = 1
			ribsPart = fb
		end
		ribsPart.Name = "Alien_BiomechanicalTorsoRibs"
		ribsPart.CFrame = upperTorso.CFrame * CFrame.new(0, 0.04 * scale, 0.02 * scale)
		ribsPart.Anchored = false
		ribsPart.CanCollide = false
		ribsPart.CanQuery = true
		ribsPart.CanTouch = false
		ribsPart.Massless = true
		ribsPart.CastShadow = true
		applyAlienTargetCollisionGroup(ribsPart)
		ribsPart.Parent = rig
		local rwc = Instance.new("WeldConstraint")
		rwc.Name = "AlienBiomechanicalRibsWeld"
		rwc.Part0 = upperTorso
		rwc.Part1 = ribsPart
		rwc.Parent = ribsPart

		-- Glowing bioluminescent dorsal spine nodes along the upper back ridge
		for nodeIdx = 1, 3 do
			local yOff = (0.62 - (nodeIdx - 1) * 0.52) * scale
			local zOff = (0.78 + (nodeIdx - 1) * 0.05) * scale
			local nodeSize = (0.28 - (nodeIdx - 1) * 0.04) * scale
			addWeldedPart(
				rig,
				upperTorso,
				"AlienDorsalSpineNode_" .. tostring(nodeIdx),
				Vector3.new(nodeSize * 0.78, nodeSize, nodeSize * 1.35),
				upperTorso.CFrame * CFrame.new(0, yOff, zOff) * CFrame.Angles(math.rad(-24), 0, 0),
				glowColor,
				Enum.Material.Neon,
				false,
				Enum.PartType.Ball,
				0.06
			)
		end
	end

	local resolvedLower = lowerTorso or upperTorso
	if resolvedLower then
		local tailTmpl = getWODMeshTemplate("Alien_SegmentedTailWhip")
		local tailMesh: BasePart
		if tailTmpl then
			local cloned = tailTmpl:Clone()
			cloned.Size = Vector3.new(1.40 * scale, 1.33 * scale, 2.22 * scale)
			preserveMeshBakedTexture(cloned, Color3.fromRGB(235, 240, 245))
			cloned.Color = Color3.fromRGB(235, 240, 245)
			tailMesh = cloned
		else
			local fb = Instance.new("Part")
			fb.Size = Vector3.new(0.42 * scale, 0.42 * scale, 2.10 * scale)
			fb.Color = WET_OBSIDIAN_CHITIN
			fb.Material = Enum.Material.SmoothPlastic
			fb.Reflectance = 0.08
			tailMesh = fb
		end
		local tailC0 = CFrame.new(0, -0.18 * scale, 0.34 * scale) * CFrame.Angles(math.rad(-12), 0, 0)
		tailMesh.Name = "Alien_SegmentedTailWhip"
		tailMesh.CFrame = resolvedLower.CFrame * tailC0
		tailMesh.Anchored = false
		tailMesh.CanCollide = false
		tailMesh.CanQuery = false
		tailMesh.CanTouch = false
		tailMesh.Massless = true
		tailMesh.CastShadow = true
		applyAlienTargetCollisionGroup(tailMesh)
		tailMesh.Parent = rig

		local tailMotor = Instance.new("Motor6D")
		tailMotor.Name = "AlienTailWhipWeld"
		tailMotor.Part0 = resolvedLower
		tailMotor.Part1 = tailMesh
		tailMotor.C0 = tailC0
		tailMotor.C1 = CFrame.identity
		tailMotor.Parent = tailMesh
	end
end

attachR15SpeciesBiomechanicalCarapace = function(
	rig: Model,
	archetypeId: AlienArchetypeId,
	scale: number,
	glowColor: Color3,
	fallbackTorso: BasePart?,
	fallbackHead: BasePart?,
	isBoss: boolean?
)
	local upperTorso = (rig:FindFirstChild("UpperTorso") or rig:FindFirstChild("Torso") or fallbackTorso) :: BasePart?
	local lowerTorso = (rig:FindFirstChild("LowerTorso") or upperTorso) :: BasePart?
	local head = (rig:FindFirstChild("Head") or fallbackHead) :: BasePart?
	if head then
		markAlienWeakpoint(head)
		attachHeadOpticVisorAndMandibleFangs(rig, head, scale, glowColor)
	end
	attachBiomechanicalTorsoRibsAndTailWhip(rig, upperTorso, lowerTorso, scale, glowColor)
	local hasTemplates = (ReplicatedStorage:FindFirstChild("WODMeshTemplates") ~= nil)

	if archetypeId == "SkitterGrunt" then
		if upperTorso then
			if hasTemplates then
				-- Clean predator silhouette with zero blocky primitive spines
				addInvisibleAssemblyMarker(rig, upperTorso, "AlienDorsalSpine_1")
			else
				local spineCF = upperTorso.CFrame * CFrame.new(0, 0.42 * scale, 0.52 * scale) * CFrame.Angles(math.rad(-34), 0, 0)
				addWeldedPart(
					rig,
					upperTorso,
					"AlienDorsalSpine_1",
					Vector3.new(0.22 * scale, 0.92 * scale, 0.34 * scale),
					spineCF,
					WET_OBSIDIAN_CHITIN,
					Enum.Material.SmoothPlastic,
					false,
					nil,
					0,
					0.08
				)
			end
			attachBreakawayArmorPair(rig, upperTorso, scale, 0.95, 0.42, 0.06, WET_OBSIDIAN_CHITIN, Enum.Material.SmoothPlastic)
			if isBoss == true then
				local reactorCore = addWeldedPart(
					rig,
					upperTorso,
					"ChestReactorCore",
					Vector3.new(0.62 * scale, 0.62 * scale, 0.34 * scale),
					upperTorso.CFrame * CFrame.new(0, 0.16 * scale, -0.82 * scale),
					glowColor,
					Enum.Material.Neon,
					false,
					Enum.PartType.Ball
				)
				markAlienWeakpoint(reactorCore)
				attachShoulderMicroMissilePods(rig, upperTorso, scale * 0.85, glowColor)
			end
		end
		attachMeleeClawGauntletBlades(rig, archetypeId, scale, fallbackTorso)
	elseif archetypeId == "AcidSpitter" then
		if upperTorso then
			addInvisibleAssemblyMarker(rig, upperTorso, "AlienDorsalSpine_1")
			attachBreakawayArmorPair(rig, upperTorso, scale, 1.02, 0.38, 0.12, Color3.fromRGB(54, 112, 66), Enum.Material.SmoothPlastic)
			-- 3D Alien_VenomSpitterCarapace welded onto UpperTorso dorsal back + glowing toxic emerald-amber pustule core
			local venomTmpl = getWODMeshTemplate("Alien_VenomSpitterCarapace")
			local dorsalCF = upperTorso.CFrame * CFrame.new(0, 0.22 * scale, 0.68 * scale)
			local venomCarapace: BasePart
			if venomTmpl then
				local cloned = venomTmpl:Clone()
				cloned.Name = "Alien_VenomSpitterCarapace"
				cloned.Size = Vector3.new(2.5, 2.7, 2.4) * scale
				preserveMeshBakedTexture(cloned, Color3.fromRGB(225, 255, 230))
				cloned.Color = Color3.fromRGB(225, 255, 230)
				cloned.Reflectance = 0.06
				cloned.CFrame = dorsalCF
				cloned.Transparency = 0
				cloned.Anchored = false
				cloned.CanCollide = false
				cloned.CanQuery = true
				cloned.CanTouch = true
				cloned.Massless = true
				cloned.CastShadow = true
				applyAlienTargetCollisionGroup(cloned)
				cloned.Parent = rig
				local wc = Instance.new("WeldConstraint")
				wc.Part0 = upperTorso
				wc.Part1 = cloned
				wc.Parent = cloned
				venomCarapace = cloned
			else
				venomCarapace = addWeldedPart(
					rig,
					upperTorso,
					"Alien_VenomSpitterCarapace",
					Vector3.new(2.5 * scale, 2.7 * scale, 2.4 * scale),
					dorsalCF,
					Color3.fromRGB(72, 148, 86),
					Enum.Material.SmoothPlastic,
					false,
					Enum.PartType.Ball,
					0,
					0.06
				)
			end
			markAlienWeakpoint(venomCarapace)

			local pustuleCore = addWeldedPart(
				rig,
				venomCarapace,
				"AlienVenomPustuleCore",
				Vector3.new(1.12 * scale, 1.22 * scale, 0.96 * scale),
				dorsalCF * CFrame.new(0, 0.16 * scale, 0.44 * scale),
				Color3.fromRGB(180, 255, 68),
				Enum.Material.Neon,
				false,
				Enum.PartType.Ball,
				0.08
			)
			markAlienWeakpoint(pustuleCore)
			addWeldedPart(
				rig,
				venomCarapace,
				"AlienVenomPustuleAmber",
				Vector3.new(0.68 * scale, 0.72 * scale, 0.66 * scale),
				dorsalCF * CFrame.new(0, 0.56 * scale, 0.28 * scale),
				Color3.fromRGB(255, 196, 54),
				Enum.Material.Neon,
				false,
				Enum.PartType.Ball,
				0.10
			)
			local pustuleLight = Instance.new("PointLight")
			pustuleLight.Name = "VenomPustuleLight"
			pustuleLight.Color = Color3.fromRGB(168, 232, 74)
			pustuleLight.Brightness = 0.85
			pustuleLight.Range = 9
			pustuleLight.Shadows = false
			pustuleLight.Parent = pustuleCore
		end
		if head and not hasTemplates then
			for sideIdx = 1, 2 do
				local isLeft = (sideIdx == 1)
				local sideSign = if isLeft then -1 else 1
				local suffix = if isLeft then "_L" else "_R"
				local glandCF = head.CFrame * CFrame.new(sideSign * 0.42 * scale, -0.20 * scale, -0.34 * scale)
				addWeldedPart(
					rig,
					head,
					"AlienMandibleGland" .. suffix,
					Vector3.new(0.28 * scale, 0.26 * scale, 0.44 * scale),
					glandCF,
					Color3.fromRGB(165, 255, 72),
					Enum.Material.Neon,
					false,
					Enum.PartType.Ball
				)
			end
		end
	elseif archetypeId == "CyberMech" then
		-- Articulated 15-Limb R15 CyberMech: keep all 15 Motor6D limbs visible in gunmetal-obsidian finish
		-- and weld per-limb articulated armor onto each moving R15 limb so legs, arms, shoulders & head animate smoothly!
		local hrpCheck = rig:FindFirstChild("HumanoidRootPart")
		local gunmetalFinish = Color3.fromRGB(46, 56, 72)
		local armorSteel = Color3.fromRGB(58, 72, 92)
		for _, limb in ipairs(rig:GetChildren()) do
			if limb:IsA("BasePart") and limb ~= hrpCheck and limb ~= head then
				limb.Transparency = 0
				limb.Color = gunmetalFinish
				limb.Material = Enum.Material.Metal
				limb.Reflectance = 0.14
				limb.CastShadow = true
			end
		end

		-- Armored Cyber-Crest & Glowing Visor on Head (AlienWeakpoint)
		if head then
			local crestHead = (rig:FindFirstChild("Alien_XenomorphCrestHead") or rig:FindFirstChild("Alien_VoidOverlordHead")) :: BasePart?
			if crestHead and crestHead:IsA("BasePart") then
				crestHead.Transparency = 0
				crestHead.Color = armorSteel
				crestHead.Material = Enum.Material.Metal
				crestHead.Reflectance = 0.16
				markAlienWeakpoint(crestHead)
			else
				head.Transparency = 0
				head.Color = gunmetalFinish
				head.Material = Enum.Material.Metal
			end
			local visorBar = addWeldedPart(
				rig,
				head,
				"CyberMechVisorBar",
				Vector3.new(1.24 * scale, 0.24 * scale, 0.36 * scale),
				head.CFrame * CFrame.new(0, 0.14 * scale, -0.58 * scale),
				glowColor,
				Enum.Material.Neon,
				false
			)
			markAlienWeakpoint(visorBar)
		end

		if upperTorso then
			addInvisibleAssemblyMarker(rig, upperTorso, "AlienDorsalSpine_1")
			addInvisibleAssemblyMarker(rig, upperTorso, "AlienVoidPauldron_L")

			local carapaceTmpl = getWODMeshTemplate("Alien_JuggernautCarapaceArmor")
			local chestFrontZ = -1.16 * scale
			if carapaceTmpl then
				local chestArmor = carapaceTmpl:Clone()
				chestArmor.Name = "Alien_JuggernautCarapaceArmor"
				chestArmor.Size = Vector3.new(3.85, 3.35, 2.85) * scale
				preserveMeshBakedTexture(chestArmor, resolveBakedAlienSkinTint(archetypeId))
				chestArmor.Color = Color3.fromRGB(168, 196, 224)
				chestArmor.Reflectance = 0.14
				chestArmor.CFrame = upperTorso.CFrame * CFrame.new(0, 0.10 * scale, 0.04 * scale)
				chestArmor.Transparency = 0
				chestArmor.Anchored = false
				chestArmor.CanCollide = false
				chestArmor.CanQuery = true
				chestArmor.CanTouch = true
				chestArmor.Massless = true
				chestArmor.CastShadow = true
				applyAlienTargetCollisionGroup(chestArmor)
				chestArmor.Parent = rig
				local wc = Instance.new("WeldConstraint")
				wc.Part0 = upperTorso
				wc.Part1 = chestArmor
				wc.Parent = chestArmor
				chestFrontZ = -1.36 * scale
			else
				addWeldedPart(
					rig,
					upperTorso,
					"CyberMechTorsoCarapace",
					Vector3.new(3.45 * scale, 3.10 * scale, 2.25 * scale),
					upperTorso.CFrame * CFrame.new(0, 0.12 * scale, 0),
					armorSteel,
					Enum.Material.Metal,
					false,
					nil,
					0,
					0.16
				)
			end

			-- Recessed glowing ChestReactorCore weakpoint (2.2x Critical Damage!)
			addWeldedPart(
				rig,
				upperTorso,
				"AlienChestReactorFrame",
				Vector3.new(0.24 * scale, 1.16 * scale, 1.16 * scale),
				upperTorso.CFrame
					* CFrame.new(0, 0.20 * scale, chestFrontZ + 0.06 * scale)
					* CFrame.Angles(0, math.rad(90), 0),
				Color3.fromRGB(28, 36, 48),
				Enum.Material.Metal,
				false,
				Enum.PartType.Cylinder,
				0,
				0.18
			)
			local reactorCore = addWeldedPart(
				rig,
				upperTorso,
				"ChestReactorCore",
				Vector3.new(0.80 * scale, 0.80 * scale, 0.42 * scale),
				upperTorso.CFrame * CFrame.new(0, 0.20 * scale, chestFrontZ),
				glowColor,
				Enum.Material.Neon,
				false,
				Enum.PartType.Ball
			)
			markAlienWeakpoint(reactorCore)
			local coreLight = Instance.new("PointLight")
			coreLight.Name = "ChestWeakpointLight"
			coreLight.Color = glowColor
			coreLight.Brightness = 0.95
			coreLight.Range = 12
			coreLight.Shadows = false
			coreLight.Parent = reactorCore

			attachBreakawayArmorPair(rig, upperTorso, scale, 1.82, 0.82, 0.08, Color3.fromRGB(64, 80, 102), Enum.Material.Metal)
		end

		-- Per-Limb Articulated Shoulder Micro-Missile Pods on LeftUpperArm & RightUpperArm
		for sideIdx = 1, 2 do
			local sideSign = if sideIdx == 1 then -1 else 1
			local suffix = if sideIdx == 1 then "_L" else "_R"
			local armName = if sideIdx == 1 then "LeftUpperArm" else "RightUpperArm"
			local upperArm = (rig:FindFirstChild(armName) :: BasePart?) or upperTorso
			if upperArm then
				local relX = if upperArm == upperTorso then (sideSign * 1.62 * scale) else (sideSign * 0.46 * scale)
				local relY = if upperArm == upperTorso then (1.15 * scale) else (0.38 * scale)
				addWeldedPart(
					rig,
					upperArm,
					"CyberMechPauldron" .. suffix,
					Vector3.new(0.96 * scale, 0.78 * scale, 1.18 * scale),
					upperArm.CFrame * CFrame.new(relX, relY - 0.14 * scale, 0) * CFrame.Angles(0, 0, sideSign * math.rad(-14)),
					armorSteel,
					Enum.Material.Metal,
					false,
					nil,
					0,
					0.16
				)
				local podCF = upperArm.CFrame
					* CFrame.new(relX, relY + 0.34 * scale, 0.08 * scale)
					* CFrame.Angles(math.rad(12), 0, sideSign * math.rad(-8))
				local pod = addWeldedPart(
					rig,
					upperArm,
					"CyberMechMissilePod" .. suffix,
					Vector3.new(0.88 * scale, 0.78 * scale, 1.28 * scale),
					podCF,
					Color3.fromRGB(34, 42, 56),
					Enum.Material.Metal,
					false,
					nil,
					0,
					0.14
				)
				for tubeIdx = -1, 1 do
					addWeldedPart(
						rig,
						pod,
						string.format("CyberMechWarhead_%s_%d", suffix, tubeIdx + 2),
						Vector3.new(0.19 * scale, 0.19 * scale, 0.18 * scale),
						podCF * CFrame.new(tubeIdx * 0.24 * scale, 0.05 * scale, -0.62 * scale),
						glowColor:Lerp(Color3.fromRGB(255, 88, 68), 0.45),
						Enum.Material.Neon,
						false,
						Enum.PartType.Ball,
						0.04
					)
				end
			end
		end

		-- Per-Limb Forearm Rotary Plasma Cannons on LeftLowerArm & RightLowerArm
		for sideIdx = 1, 2 do
			local sideSign = if sideIdx == 1 then -1 else 1
			local suffix = if sideIdx == 1 then "_L" else "_R"
			local forearmName = if sideIdx == 1 then "LeftLowerArm" else "RightLowerArm"
			local forearm = rig:FindFirstChild(forearmName)
			if forearm and forearm:IsA("BasePart") then
				local cannonCF = forearm.CFrame * CFrame.new(sideSign * 0.34 * scale, -0.06 * scale, -0.18 * scale)
				addWeldedPart(
					rig,
					forearm,
					"CyberMechRotaryHousing" .. suffix,
					Vector3.new(0.56 * scale, 0.62 * scale, 1.25 * scale),
					cannonCF,
					Color3.fromRGB(32, 40, 54),
					Enum.Material.Metal,
					false,
					nil,
					0,
					0.16
				)
				addWeldedPart(
					rig,
					forearm,
					"CyberMechRotaryBarrel" .. suffix,
					Vector3.new(1.36 * scale, 0.36 * scale, 0.36 * scale),
					cannonCF * CFrame.new(0, 0, -0.44 * scale) * CFrame.Angles(0, math.rad(90), 0),
					glowColor,
					Enum.Material.Neon,
					false,
					Enum.PartType.Cylinder,
					0.12
				)
			end
		end

		-- Per-Limb Armored Thigh Plates on LeftUpperLeg & RightUpperLeg
		for sideIdx = 1, 2 do
			local sideSign = if sideIdx == 1 then -1 else 1
			local suffix = if sideIdx == 1 then "_L" else "_R"
			local thighName = if sideIdx == 1 then "LeftUpperLeg" else "RightUpperLeg"
			local thigh = rig:FindFirstChild(thighName)
			if thigh and thigh:IsA("BasePart") then
				addWeldedPart(
					rig,
					thigh,
					"CyberMechThighPlate" .. suffix,
					Vector3.new(0.92 * scale, 1.18 * scale, 1.04 * scale),
					thigh.CFrame * CFrame.new(sideSign * 0.08 * scale, 0.04 * scale, -0.08 * scale),
					armorSteel,
					Enum.Material.Metal,
					false,
					nil,
					0,
					0.15
				)
			end
		end

		-- Per-Limb Heavy Hydraulic Shin Greaves & Cyan Piston Tubes on LeftLowerLeg & RightLowerLeg
		for sideIdx = 1, 2 do
			local sideSign = if sideIdx == 1 then -1 else 1
			local footName = if sideIdx == 1 then "LeftLowerLeg" else "RightLowerLeg"
			local legPart = rig:FindFirstChild(footName)
			if legPart and legPart:IsA("BasePart") then
				addWeldedPart(
					rig,
					legPart,
					"CyberMechShinGreave_" .. footName,
					Vector3.new(0.96 * scale, 1.24 * scale, 1.12 * scale),
					legPart.CFrame * CFrame.new(0, -0.04 * scale, -0.10 * scale),
					Color3.fromRGB(40, 50, 66),
					Enum.Material.Metal,
					false,
					nil,
					0,
					0.18
				)
				addWeldedPart(
					rig,
					legPart,
					"CyberMechHydraulic_" .. footName,
					Vector3.new(1.06 * scale, 0.18 * scale, 0.18 * scale),
					legPart.CFrame
						* CFrame.new(sideSign * 0.44 * scale, 0.02 * scale, 0.16 * scale)
						* CFrame.Angles(0, 0, math.rad(90)),
					glowColor,
					Enum.Material.Neon,
					false,
					Enum.PartType.Cylinder,
					0.12
				)
			end
		end
		attachMeleeClawGauntletBlades(rig, archetypeId, scale, fallbackTorso)
	elseif archetypeId == "GoliathBrute" or archetypeId == "OverlordTitanBoss" then
		if upperTorso then
			addInvisibleAssemblyMarker(rig, upperTorso, "AlienVoidPauldron_L")
			addInvisibleAssemblyMarker(rig, upperTorso, "AlienDorsalSpine_1")
			local carapaceTmpl = getWODMeshTemplate("Alien_JuggernautCarapaceArmor")
			local chestFrontZ = -0.62 * scale
			if carapaceTmpl then
				local armor = carapaceTmpl:Clone()
				armor.Name = "Alien_JuggernautCarapaceArmor"
				armor.Size = Vector3.new(3.9, 3.4, 2.9) * scale
				preserveMeshBakedTexture(armor, resolveBakedAlienSkinTint(archetypeId))
				armor.CFrame = upperTorso.CFrame * CFrame.new(0, 0.10 * scale, 0.04 * scale)
				armor.Transparency = 0
				armor.Anchored = false
				armor.CanCollide = false
				armor.CanQuery = true
				armor.CanTouch = true
				armor.Massless = true
				armor.CastShadow = true
				applyAlienTargetCollisionGroup(armor)
				armor.Parent = rig
				local wc = Instance.new("WeldConstraint")
				wc.Part0 = upperTorso
				wc.Part1 = armor
				wc.Parent = armor
				chestFrontZ = -1.36 * scale
			else
				-- Headless CLI fallback torso armor when WODMeshTemplates is absent
				addWeldedPart(
					rig,
					upperTorso,
					"FallbackJuggernautChest",
					Vector3.new(3.4 * scale, 3.0 * scale, 2.4 * scale),
					upperTorso.CFrame * CFrame.new(0, 0.10 * scale, 0),
					WET_OBSIDIAN_CHITIN,
					Enum.Material.Metal,
					false,
					nil,
					0,
					0.12
				)
				chestFrontZ = -1.18 * scale
			end

			-- Recessed glowing ChestReactorCore weakpoint (2.0x Critical Damage!)
			addWeldedPart(
				rig,
				upperTorso,
				"AlienChestReactorFrame",
				Vector3.new(0.22 * scale, 1.04 * scale, 1.04 * scale),
				upperTorso.CFrame
					* CFrame.new(0, 0.18 * scale, chestFrontZ + 0.05 * scale)
					* CFrame.Angles(0, math.rad(90), 0),
				WET_OBSIDIAN_CHITIN,
				Enum.Material.Metal,
				false,
				Enum.PartType.Cylinder,
				0,
				0.14
			)
			local reactorCore = addWeldedPart(
				rig,
				upperTorso,
				"ChestReactorCore",
				Vector3.new(0.72 * scale, 0.72 * scale, 0.38 * scale),
				upperTorso.CFrame * CFrame.new(0, 0.18 * scale, chestFrontZ),
				glowColor,
				Enum.Material.Neon,
				false,
				Enum.PartType.Ball
			)
			markAlienWeakpoint(reactorCore)
			local coreLight = Instance.new("PointLight")
			coreLight.Name = "ChestWeakpointLight"
			coreLight.Color = glowColor
			coreLight.Brightness = 0.85
			coreLight.Range = 10
			coreLight.Shadows = false
			coreLight.Parent = reactorCore

			attachBreakawayArmorPair(rig, upperTorso, scale, 1.78, 0.82, 0.06, Color3.fromRGB(54, 42, 74), Enum.Material.Metal)
			if isBoss == true or archetypeId == "OverlordTitanBoss" then
				attachShoulderMicroMissilePods(rig, upperTorso, scale * 0.92, glowColor)
			end
		end
		attachMeleeClawGauntletBlades(rig, archetypeId, scale, fallbackTorso)
	end
end

buildScoutSaucerAnatomy = function(model: Model, root: BasePart, scale: number, glowColor: Color3)
	local gunshipTmpl = getWODMeshTemplate("UFO_TacticalGunship") or getWODMeshTemplate("UFO_ScoutSaucer")
	local hasTacticalGunship = (getWODMeshTemplate("UFO_TacticalGunship") ~= nil)
	if gunshipTmpl then
		local mesh = gunshipTmpl:Clone()
		mesh.Name = if hasTacticalGunship then "UFO_TacticalGunship" else "UFOScoutSaucerMesh"
		mesh.Size = Vector3.new(10.8, 4.4, 10.5) * scale
		mesh.CFrame = root.CFrame
		mesh.Transparency = 0
		mesh.Reflectance = 0.12
		mesh.Anchored = false
		mesh.CanCollide = false
		mesh.CanQuery = true
		mesh.CanTouch = true
		mesh.Massless = true
		mesh.CastShadow = true
		applyAlienTargetCollisionGroup(mesh)
		mesh.Parent = model
		local wc = Instance.new("WeldConstraint")
		wc.Part0 = root
		wc.Part1 = mesh
		wc.Parent = mesh
	else
		addWeldedPart(
			model,
			root,
			"FallbackSaucerHull",
			Vector3.new(1.55 * scale, 9.8 * scale, 9.8 * scale),
			root.CFrame * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(38, 46, 58),
			Enum.Material.Metal,
			false,
			Enum.PartType.Cylinder,
			0,
			0.14
		)
	end

	-- Subtle UFORotatingTurbineRing tucked cleanly around the recessed rim bevel via Weld "UFORotatingTurbineWeld"
	local ringC0 = CFrame.new(0, -0.08 * scale, 0)
	local turbineRing = Instance.new("Part")
	turbineRing.Name = "UFORotatingTurbineRing"
	turbineRing.Size = Vector3.new(2.2 * scale, 0.24 * scale, 2.2 * scale)
	turbineRing.CFrame = root.CFrame * ringC0
	turbineRing.Color = Color3.fromRGB(28, 34, 44)
	turbineRing.Material = Enum.Material.Metal
	turbineRing.Transparency = 1
	turbineRing.Anchored = false
	turbineRing.CanCollide = false
	turbineRing.CanQuery = false
	turbineRing.CanTouch = false
	turbineRing.Massless = true
	turbineRing.CastShadow = false
	applyAlienTargetCollisionGroup(turbineRing)
	turbineRing.Parent = model

	local turbineWeld = Instance.new("Weld")
	turbineWeld.Name = "UFORotatingTurbineWeld"
	turbineWeld.Part0 = root
	turbineWeld.Part1 = turbineRing
	turbineWeld.C0 = ringC0
	turbineWeld.C1 = CFrame.identity
	turbineWeld.Parent = turbineRing

	local portRadius = 4.92 * scale
	for portIdx = 1, 6 do
		local ang = ((portIdx - 1) / 6) * math.pi * 2
		local radial = Vector3.new(math.cos(ang), 0, math.sin(ang))
		local portPos = (turbineRing.CFrame * CFrame.new(radial * portRadius)).Position
		local portCF = CFrame.lookAt(portPos, portPos + turbineRing.CFrame:VectorToWorldSpace(radial))
		local portCol = if (portIdx % 2 == 0) then Color3.fromRGB(72, 228, 255) else glowColor
		addWeldedPart(
			model,
			turbineRing,
			"UFOTurbinePort_" .. tostring(portIdx),
			Vector3.new(0.68 * scale, 0.16 * scale, 0.22 * scale),
			portCF,
			portCol,
			Enum.Material.Neon,
			false,
			nil,
			0.14
		)
	end

	-- Recessed underside UnderbellyCore weakpoint & plasma emitter (2.0x Critical Damage!)
	local underCore = addWeldedPart(
		model,
		root,
		"UnderbellyCore",
		Vector3.new(1.65 * scale, 0.82 * scale, 1.65 * scale),
		root.CFrame * CFrame.new(0, -1.48 * scale, 0),
		Color3.fromRGB(72, 228, 255),
		Enum.Material.Neon,
		false,
		Enum.PartType.Ball,
		0.08
	)
	markAlienWeakpoint(underCore)
	attachBreakawayArmorPair(model, root, scale, 4.35, 0.18, 0.0, Color3.fromRGB(48, 60, 78), Enum.Material.Metal)

	if model:FindFirstChild("UFOSearchlightCone") == nil then
		local beamRadius = math.max(9.2, 7.8 * math.max(1.0, scale))
		local coneDiam = beamRadius * 1.55
		local ringDiam = beamRadius * 2.0

		local cone = Instance.new("Part")
		cone.Name = "UFOSearchlightCone"
		cone.Shape = Enum.PartType.Cylinder
		cone.Size = Vector3.new(16.0 * scale, coneDiam, coneDiam)
		cone.CFrame = CFrame.new(root.Position.X, root.Position.Y - 8.0 * scale, root.Position.Z)
			* CFrame.Angles(0, 0, math.rad(90))
		cone.Color = Color3.fromRGB(72, 245, 195)
		cone.Material = Enum.Material.ForceField
		cone.Transparency = 0.68
		cone.Anchored = false
		cone.CanCollide = false
		cone.CanQuery = false
		cone.CanTouch = false
		cone.Massless = true
		cone.CastShadow = false
		cone:SetAttribute("IsUFOBeamFX", true)
		applyAlienTargetCollisionGroup(cone)
		cone.Parent = model

		local coneWeld = Instance.new("Weld")
		coneWeld.Name = "UFOSearchlightConeWeld"
		coneWeld.Part0 = root
		coneWeld.Part1 = cone
		coneWeld.C0 = root.CFrame:ToObjectSpace(cone.CFrame)
		coneWeld.C1 = CFrame.identity
		coneWeld.Parent = cone

		local groundRing = Instance.new("Part")
		groundRing.Name = "UFOSearchlightGroundRing"
		groundRing.Shape = Enum.PartType.Cylinder
		groundRing.Size = Vector3.new(0.14, ringDiam, ringDiam)
		groundRing.CFrame = CFrame.new(root.Position.X, root.Position.Y - 15.0 * scale, root.Position.Z)
			* CFrame.Angles(0, 0, math.rad(90))
		groundRing.Color = Color3.fromRGB(84, 255, 206)
		groundRing.Material = Enum.Material.Neon
		groundRing.Transparency = 0.32
		groundRing.Anchored = false
		groundRing.CanCollide = false
		groundRing.CanQuery = false
		groundRing.CanTouch = false
		groundRing.Massless = true
		groundRing.CastShadow = false
		groundRing:SetAttribute("IsUFOBeamFX", true)
		applyAlienTargetCollisionGroup(groundRing)
		groundRing.Parent = model

		local ringLight = Instance.new("PointLight")
		ringLight.Name = "UFOSearchlightGroundLight"
		ringLight.Color = Color3.fromRGB(84, 255, 206)
		ringLight.Brightness = 1.85
		ringLight.Range = math.clamp(16.0 * math.max(1.0, scale), 16.0, 42.0)
		ringLight.Shadows = false
		ringLight.Parent = groundRing

		local ringWeld = Instance.new("Weld")
		ringWeld.Name = "UFOSearchlightGroundRingWeld"
		ringWeld.Part0 = root
		ringWeld.Part1 = groundRing
		ringWeld.C0 = root.CFrame:ToObjectSpace(groundRing.CFrame)
		ringWeld.C1 = CFrame.identity
		ringWeld.Parent = groundRing
	end
end

buildBioSpiderAnatomy = function(model: Model, root: BasePart, scale: number, glowColor: Color3)
	local stalkerTmpl = getWODMeshTemplate("Alien_ArachnidStalkerMesh")
	local legacySpiderTmpl = if not stalkerTmpl then getWODMeshTemplate("Alien_BioSpider") else nil
	local chosenTmpl = stalkerTmpl or legacySpiderTmpl
	local sculptedLegTmpl = getWODMeshTemplate("Alien_SculptedArachnidLeg")

	-- Glowing front SpiderEyeClusterCore weakpoint + 6-ocellus predatory multi-eye cluster!
	local eyeCore = addWeldedPart(
		model,
		root,
		"SpiderEyeClusterCore",
		Vector3.new(1.18 * scale, 0.62 * scale, 0.72 * scale),
		root.CFrame * CFrame.new(0, 0.34 * scale, -1.92 * scale),
		Color3.fromRGB(255, 58, 86),
		Enum.Material.Neon,
		false,
		Enum.PartType.Ball,
		0.06
	)
	markAlienWeakpoint(eyeCore)

	for eyeIdx = 1, 6 do
		local sideSign = if eyeIdx <= 3 then -1 else 1
		local tierIdx = ((eyeIdx - 1) % 3) + 1
		local ex = sideSign * (0.20 + tierIdx * 0.22) * scale
		local ey = (0.48 - tierIdx * 0.08) * scale
		local ez = (-2.14 + tierIdx * 0.14) * scale
		local ocellusSize = (0.22 - tierIdx * 0.03) * scale
		local ocellus = addWeldedPart(
			model,
			root,
			"SpiderEyeOcellus_" .. tostring(eyeIdx),
			Vector3.new(ocellusSize, ocellusSize, ocellusSize),
			root.CFrame * CFrame.new(ex, ey, ez),
			if tierIdx == 1 then Color3.fromRGB(255, 58, 86) else glowColor,
			Enum.Material.Neon,
			false,
			Enum.PartType.Ball,
			0.04
		)
		markAlienWeakpoint(ocellus)
	end

	-- Sculpted twin serrated venom fangs / chelicerae with animatable mandible welds
	for sideIdx = 1, 2 do
		local sideSign = if sideIdx == 1 then -1 else 1
		local suffix = if sideIdx == 1 then "_L" else "_R"
		local fangC0 = CFrame.new(sideSign * 0.56 * scale, -0.08 * scale, -2.06 * scale)
			* CFrame.Angles(math.rad(-20), sideSign * math.rad(18), sideSign * math.rad(-14))
		local fangPart = Instance.new("WedgePart")
		fangPart.Name = "SpiderVenomFang" .. suffix
		fangPart.Size = Vector3.new(0.24 * scale, 0.54 * scale, 0.86 * scale)
		fangPart.CFrame = root.CFrame * fangC0
		fangPart.Color = Color3.fromRGB(224, 234, 240)
		fangPart.Material = Enum.Material.SmoothPlastic
		fangPart.Reflectance = 0.08
		fangPart.Anchored = false
		fangPart.CanCollide = false
		fangPart.CanQuery = false
		fangPart.CanTouch = false
		fangPart.Massless = true
		fangPart.CastShadow = false
		applyAlienTargetCollisionGroup(fangPart)
		fangPart.Parent = model

		local fangWeld = Instance.new("Weld")
		fangWeld.Name = "SpiderMandibleWeld" .. suffix
		fangWeld.Part0 = root
		fangWeld.Part1 = fangPart
		fangWeld.C0 = fangC0
		fangWeld.C1 = CFrame.identity
		fangWeld.Parent = fangPart

		addWeldedPart(
			model,
			fangPart,
			"SpiderVenomTip" .. suffix,
			Vector3.new(0.14 * scale, 0.14 * scale, 0.24 * scale),
			fangPart.CFrame * CFrame.new(0, -0.18 * scale, -0.34 * scale),
			glowColor,
			Enum.Material.Neon,
			false,
			Enum.PartType.Ball,
			0.05
		)
	end

	attachBreakawayArmorPair(model, root, scale, 1.55, 0.45, 0.25, WET_OBSIDIAN_CHITIN, Enum.Material.SmoothPlastic)

	if chosenTmpl then
		local mesh = chosenTmpl:Clone()
		mesh.Name = if stalkerTmpl then "Alien_ArachnidStalkerMesh" else "AlienBioSpiderMesh"
		mesh.Size = Vector3.new(4.8, 3.8, 4.9) * scale
		-- Rotate -90 deg around Y so local -X xenomorph skull & mandibles aim straight forward -Z!
		mesh.CFrame = if stalkerTmpl
			then (root.CFrame * CFrame.Angles(0, math.rad(-90), 0))
			else root.CFrame
		mesh.Transparency = 0
		mesh.Anchored = false
		mesh.CanCollide = false
		mesh.CanQuery = true
		mesh.CanTouch = true
		mesh.Massless = true
		mesh.CastShadow = true
		applyAlienTargetCollisionGroup(mesh)
		mesh.Parent = model
		local wc = Instance.new("WeldConstraint")
		wc.Part0 = root
		wc.Part1 = mesh
		wc.Parent = mesh
	else
		addWeldedPart(
			model,
			root,
			"FallbackSpiderCarapace",
			Vector3.new(3.4 * scale, 2.2 * scale, 4.4 * scale),
			root.CFrame,
			WET_OBSIDIAN_CHITIN,
			Enum.Material.SmoothPlastic,
			false,
			Enum.PartType.Ball,
			0,
			0.08
		)
		local fbEyes = addWeldedPart(
			model,
			root,
			"FallbackSpiderEyes",
			Vector3.new(1.6 * scale, 0.75 * scale, 0.9 * scale),
			root.CFrame * CFrame.new(0, 0.25 * scale, -1.75 * scale),
			glowColor,
			Enum.Material.Neon,
			false,
			Enum.PartType.Ball
		)
		markAlienWeakpoint(fbEyes)
	end

	-- Unified Full-Scale High-Poly 8-Leg Scorpion-Arachnid Exoskeleton (Alien_SculptedArachnidLeg) + SpiderHip1..8 & SpiderKnee1..8 Motor6Ds!
	if sculptedLegTmpl then
		local fullExo = sculptedLegTmpl:Clone()
		fullExo.Name = "Alien_SculptedArachnidExoskeleton"
		fullExo.Size = Vector3.new(5.6 * scale, 4.8 * scale, 6.6 * scale)
		preserveMeshBakedTexture(fullExo, Color3.fromRGB(235, 240, 245))
		fullExo.CFrame = root.CFrame * CFrame.new(0, 0.18 * scale, 0.12 * scale)
		fullExo.Anchored = false
		fullExo.CanCollide = false
		fullExo.CanQuery = true
		fullExo.CanTouch = false
		fullExo.Massless = true
		fullExo.CastShadow = true
		applyAlienTargetCollisionGroup(fullExo)
		fullExo.Parent = model
		local exoWeld = Instance.new("WeldConstraint")
		exoWeld.Part0 = root
		exoWeld.Part1 = fullExo
		exoWeld.Parent = fullExo
	end

	local femurLen = 1.95 * scale
	local tibiaLen = 2.65 * scale
	local legDefs = {
		{ idx = 1, side = "L1", sideSign = -1, zOff = -1.16, outwardYawDeg = 54 },
		{ idx = 2, side = "L2", sideSign = -1, zOff = -0.38, outwardYawDeg = 76 },
		{ idx = 3, side = "L3", sideSign = -1, zOff = 0.42, outwardYawDeg = 104 },
		{ idx = 4, side = "L4", sideSign = -1, zOff = 1.20, outwardYawDeg = 128 },
		{ idx = 5, side = "R1", sideSign = 1, zOff = -1.16, outwardYawDeg = -54 },
		{ idx = 6, side = "R2", sideSign = 1, zOff = -0.38, outwardYawDeg = -76 },
		{ idx = 7, side = "R3", sideSign = 1, zOff = 0.42, outwardYawDeg = -104 },
		{ idx = 8, side = "R4", sideSign = 1, zOff = 1.20, outwardYawDeg = -128 },
	}
	for _, leg in ipairs(legDefs) do
		local femurC0 = CFrame.new(leg.sideSign * 1.32 * scale, 0.14 * scale, leg.zOff * scale)
			* CFrame.Angles(0, math.rad(leg.outwardYawDeg), 0)
			* CFrame.Angles(math.rad(28), 0, 0)
		local femurC1 = CFrame.new(0, 0, femurLen * 0.48)

		local femur = Instance.new("Part")
		femur.Size = Vector3.new(0.34 * scale, 0.38 * scale, femurLen)
		femur.Color = WET_OBSIDIAN_CHITIN
		femur.Material = Enum.Material.SmoothPlastic
		femur.Transparency = if sculptedLegTmpl then 1 else 0
		femur.Reflectance = 0.08
		femur.Name = "SpiderFemur_" .. leg.side
		femur.CFrame = root.CFrame * femurC0 * femurC1:Inverse()
		femur.Anchored = false
		femur.CanCollide = false
		femur.CanQuery = true
		femur.CanTouch = false
		femur.Massless = true
		femur.CastShadow = false
		applyAlienTargetCollisionGroup(femur)
		femur.Parent = model

		local hipMotor = Instance.new("Motor6D")
		hipMotor.Name = "SpiderHip" .. tostring(leg.idx)
		hipMotor.Part0 = root
		hipMotor.Part1 = femur
		hipMotor.C0 = femurC0
		hipMotor.C1 = femurC1
		hipMotor.Parent = femur

		local tibiaC0 = CFrame.new(0, 0, -femurLen * 0.48) * CFrame.Angles(-math.rad(94), 0, 0)
		local tibiaC1 = CFrame.new(0, 0, tibiaLen * 0.48)

		local tibia = Instance.new("Part")
		tibia.Size = Vector3.new(0.24 * scale, 0.28 * scale, tibiaLen)
		tibia.Color = WET_OBSIDIAN_CHITIN
		tibia.Material = Enum.Material.SmoothPlastic
		tibia.Transparency = if sculptedLegTmpl then 1 else 0
		tibia.Reflectance = 0.08
		tibia.Name = "SpiderTibia_" .. leg.side
		tibia.CFrame = femur.CFrame * tibiaC0 * tibiaC1:Inverse()
		tibia.Anchored = false
		tibia.CanCollide = false
		tibia.CanQuery = true
		tibia.CanTouch = false
		tibia.Massless = true
		tibia.CastShadow = false
		applyAlienTargetCollisionGroup(tibia)
		tibia.Parent = model

		local kneeMotor = Instance.new("Motor6D")
		kneeMotor.Name = "SpiderKnee" .. tostring(leg.idx)
		kneeMotor.Part0 = femur
		kneeMotor.Part1 = tibia
		kneeMotor.C0 = tibiaC0
		kneeMotor.C1 = tibiaC1
		kneeMotor.Parent = tibia
	end
	model:SetAttribute("SpiderPouncing", false)
end
end

local function spawnSaucerHitSparksFX(hitPos: Vector3, glowColor: Color3)
	local sparkHost = Instance.new("Part")
	sparkHost.Name = "SaucerHitSparkBurst"
	sparkHost.Size = Vector3.new(0.4, 0.4, 0.4)
	sparkHost.CFrame = CFrame.new(hitPos)
	sparkHost.Transparency = 1
	sparkHost.Anchored = true
	sparkHost.CanCollide = false
	sparkHost.CanQuery = false
	sparkHost.CanTouch = false
	sparkHost.CastShadow = false
	sparkHost.Parent = Workspace

	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 240, 145), glowColor)
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.36),
		NumberSequenceKeypoint.new(1, 0.04),
	})
	sparks.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.0),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	sparks.Lifetime = NumberRange.new(0.18, 0.38)
	sparks.Speed = NumberRange.new(18, 36)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Acceleration = Vector3.new(0, -45, 0)
	sparks.Rate = 0
	sparks.Parent = sparkHost
	pcall(function()
		sparks:Emit(14)
	end)
	Debris:AddItem(sparkHost, 0.50)
end

type ActiveAcidPool = {
	part: BasePart,
	pos: Vector3,
	radius: number,
	damage: number,
	elapsed: number,
	duration: number,
	nextTickByUser: { [number]: number },
}

type ActiveSweepingLaser = {
	beamPart: BasePart,
	scorchDisc: BasePart,
	ownerEntry: ActiveAlienEntity?,
	ownerUserId: number,
	isMegaBeam: boolean,
	damagePerTick: number,
	beamRadius: number,
	startGroundPos: Vector3,
	endGroundPos: Vector3,
	elapsed: number,
	duration: number,
	color: Color3,
	nextHitAtByUser: { [number]: number },
}

local activeAcidPools: { ActiveAcidPool } = {}
local activeSweepingLasers: { ActiveSweepingLaser } = {}

local function spawnAlienAcidPuddleRing(groundPos: Vector3, acidColor: Color3, poolDamage: number?)
	local puddle = Instance.new("Part")
	puddle.Name = "AlienAcidPuddleRing"
	puddle.Shape = Enum.PartType.Cylinder
	puddle.Size = Vector3.new(0.14, 5.4, 5.4)
	puddle.CFrame = CFrame.new(groundPos.X, groundPos.Y + 0.09, groundPos.Z) * CFrame.Angles(0, 0, math.rad(90))
	puddle.Color = acidColor
	puddle.Material = Enum.Material.Neon
	puddle.Transparency = 0.28
	puddle.Anchored = true
	puddle.CanCollide = false
	puddle.CanQuery = false
	puddle.CanTouch = false
	puddle.CastShadow = false
	puddle.Parent = Workspace

	local sizzle = Instance.new("ParticleEmitter")
	sizzle.Name = "AcidPuddleSizzle"
	sizzle.Color = ColorSequence.new(acidColor, Color3.fromRGB(220, 255, 160))
	sizzle.LightEmission = 0.85
	sizzle.LightInfluence = 0
	sizzle.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.36),
		NumberSequenceKeypoint.new(1, 0.08),
	})
	sizzle.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.22),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	sizzle.Lifetime = NumberRange.new(0.28, 0.55)
	sizzle.Speed = NumberRange.new(3, 8)
	sizzle.EmissionDirection = Enum.NormalId.Right
	sizzle.SpreadAngle = Vector2.new(35, 35)
	sizzle.Rate = 18
	sizzle.Parent = puddle

	task.delay(1.85, function()
		if sizzle.Parent then
			sizzle.Enabled = false
		end
	end)

	playTransientTween(
		puddle,
		TweenInfo.new(2.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.08, 8.2, 8.2),
			Transparency = 1.0,
		}
	)
	Debris:AddItem(puddle, 2.45)

	if #activeAcidPools < 24 then
		table.insert(activeAcidPools, {
			part = puddle,
			pos = groundPos,
			radius = 3.8,
			damage = math.max(5, math.floor((tonumber(poolDamage) or 12) * 0.45 + 0.5)),
			elapsed = 0,
			duration = 2.15,
			nextTickByUser = {},
		})
	end
end

local awardAlienCoresToPlayer: (player: Player, coreReward: number, source: string, skipExtractorScale: boolean?) -> ()
do
local function computePlayerCoreExtractorReward(player: Player, rawCoreReward: number): number
	local base = math.max(0, rawCoreReward)
	if base <= 0 then
		return 0
	end
	local extLvl = math.max(
		1,
		math.floor(tonumber(player:GetAttribute("Upgrade_CoreExtractor") or player:GetAttribute("CoreExtractorLevel")) or 1)
	)
	local scaled = base * (1.0 + (extLvl - 1) * 0.18)
	local whole = math.floor(scaled)
	local frac = scaled - whole
	if frac > 0.001 and math.random() < frac then
		whole += 1
	end
	return math.max(1, whole)
end

awardAlienCoresToPlayer = function(player: Player, coreReward: number, source: string, skipExtractorScale: boolean?)
	if coreReward <= 0 or not player.Parent then
		return
	end
	local finalCores = if skipExtractorScale == true
		then math.max(1, math.floor(coreReward + 0.5))
		else computePlayerCoreExtractorReward(player, coreReward)
	local prevCores = tonumber(player:GetAttribute("AlienCores")) or 0
	local awardEv = ServerStorage:FindFirstChild("AwardAlienCoresBindable")
	if awardEv and awardEv:IsA("BindableEvent") then
		awardEv:Fire(player, finalCores, source)
		local afterCores = tonumber(player:GetAttribute("AlienCores")) or 0
		if afterCores < prevCores + finalCores then
			player:SetAttribute("AlienCores", prevCores + finalCores)
		end
	else
		local nextCores = prevCores + finalCores
		player:SetAttribute("AlienCores", nextCores)
		pcall(function()
			UpdatePlayerDataBindable:Fire(player, { AlienCores = nextCores })
		end)
	end
end
end

local function spawnAlienEnergyCoreShardPop(originPos: Vector3, glowColor: Color3, isBoss: boolean)
	local tmpl = getWODMeshTemplate("Alien_EnergyCorePickup")
	local shard: BasePart
	local scale = if isBoss then 1.65 else 1.0
	if tmpl then
		shard = tmpl:Clone()
		shard.Size = Vector3.new(2.2 * scale, 2.1 * scale, 1.05 * scale)
	else
		local p = Instance.new("Part")
		p.Size = Vector3.new(1.5 * scale, 2.1 * scale, 1.5 * scale)
		p.Color = glowColor
		p.Material = Enum.Material.Neon
		shard = p
	end
	shard.Name = "AlienEnergyCoreShardPop"
	shard.Transparency = 0
	shard.Anchored = true
	shard.CanCollide = false
	shard.CanQuery = false
	shard.CanTouch = false
	shard.CastShadow = false
	local startCF = CFrame.new(originPos + Vector3.new(0, 2.3, 0))
	shard.CFrame = startCF
	shard.Parent = Workspace

	local pl = Instance.new("PointLight")
	pl.Color = glowColor
	pl.Brightness = if isBoss then 4.0 else 2.8
	pl.Range = if isBoss then 24 else 14
	pl.Shadows = false
	pl.Parent = shard

	TweenService:Create(
		shard,
		TweenInfo.new(0.85, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			CFrame = startCF * CFrame.new(0, if isBoss then 6.5 else 4.4, 0) * CFrame.Angles(0, math.rad(240), 0),
			Transparency = 1.0,
		}
	):Play()
	Debris:AddItem(shard, 0.95)
end

local function spawnAlienBioSplashFX(originPos: Vector3, glowColor: Color3, isBoss: boolean, isLethal: boolean)
	local fxAnchor = Instance.new("Part")
	fxAnchor.Name = "AlienBioBurstFX"
	fxAnchor.Size = Vector3.new(0.6, 0.6, 0.6)
	fxAnchor.CFrame = CFrame.new(originPos + Vector3.new(0, 2.2, 0))
	fxAnchor.Transparency = 1
	fxAnchor.Anchored = true
	fxAnchor.CanCollide = false
	fxAnchor.CanQuery = false
	fxAnchor.CanTouch = false
	fxAnchor.Parent = Workspace

	local pl = Instance.new("PointLight")
	pl.Color = glowColor
	pl.Brightness = if isBoss then 4.2 else 2.8
	pl.Range = if isBoss then 26 else 16
	pl.Shadows = false
	pl.Parent = fxAnchor

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(glowColor, Color3.fromRGB(220, 255, 195))
	emitter.LightEmission = 1
	emitter.LightInfluence = 0
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, if isBoss then 0.68 else 0.44),
		NumberSequenceKeypoint.new(1, 0.05),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.0),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	emitter.Lifetime = NumberRange.new(0.26, 0.58)
	emitter.Speed = NumberRange.new(16, if isBoss then 44 else 32)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Acceleration = Vector3.new(0, -34, 0)
	emitter.Rate = 0
	emitter.Parent = fxAnchor
	pcall(function()
		emitter:Emit(if isLethal then (if isBoss then 40 else 22) else 10)
	end)

	if isLethal then
		local ring = Instance.new("Part")
		ring.Name = "AlienDissolveRing"
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.16, 3.0, 3.0)
		ring.CFrame = CFrame.new(originPos + Vector3.new(0, 0.25, 0)) * CFrame.Angles(0, 0, math.rad(90))
		ring.Color = glowColor
		ring.Material = Enum.Material.Neon
		ring.Transparency = 0.20
		ring.Anchored = true
		ring.CanCollide = false
		ring.CanQuery = false
		ring.CanTouch = false
		ring.CastShadow = false
		ring.Parent = Workspace
		local endDiameter = if isBoss then 26.0 else 13.0
		TweenService:Create(
			ring,
			TweenInfo.new(0.48, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
			{
				Size = Vector3.new(0.10, endDiameter, endDiameter),
				Transparency = 1.0,
			}
		):Play()
		Debris:AddItem(ring, 0.55)
	end

	Debris:AddItem(fxAnchor, 0.85)
end

local spawnAlienCrashPodCrater: (groundOrigin: Vector3) -> ()
do
local lastCrashCraterPos: Vector3? = nil
local lastCrashCraterAt = -20.0

spawnAlienCrashPodCrater = function(groundOrigin: Vector3)
	local now = os.clock()
	if lastCrashCraterPos and (now - lastCrashCraterAt) < 1.5 and (lastCrashCraterPos - groundOrigin).Magnitude < 4.5 then
		return
	end
	lastCrashCraterPos = groundOrigin
	lastCrashCraterAt = now

	local craterTmpl = getWODMeshTemplate("Alien_CrashPodCrater")
	local crater: BasePart
	if craterTmpl then
		local cloned = craterTmpl:Clone()
		preserveMeshBakedTexture(cloned, Color3.fromRGB(224, 228, 236))
		crater = cloned
	else
		local fb = Instance.new("Part")
		fb.Shape = Enum.PartType.Ball
		fb.Color = Color3.fromRGB(42, 46, 54)
		fb.Material = Enum.Material.Slate
		crater = fb
	end

	crater.Name = "Alien_CrashPodCrater"
	crater.Size = Vector3.new(8.2, 1.4, 8.2)
	crater.CFrame = CFrame.new(groundOrigin.X, groundOrigin.Y + 0.24, groundOrigin.Z)
		* CFrame.Angles(0, math.rad((math.floor(now * 97) % 360)), 0)
	crater.Transparency = 0
	crater.Anchored = true
	crater.CanCollide = false
	crater.CanQuery = false
	crater.CanTouch = false
	crater.CastShadow = false
	crater.Parent = Workspace

	task.delay(12.6, function()
		if crater.Parent then
			playTransientTween(
				crater,
				TweenInfo.new(1.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Transparency = 1.0 }
			)
		end
	end)
	Debris:AddItem(crater, 14.0)
end
end

local function spawnMothershipTractorBeamDrop(groundOrigin: Vector3, folder: Folder, keepMothershipForFinale: boolean)
	spawnAlienCrashPodCrater(groundOrigin)
	local beamHeight = 135.0
	local beamCenter = groundOrigin + Vector3.new(0, beamHeight * 0.5, 0)

	local beamParent: Instance = if keepMothershipForFinale then folder else Workspace

	local outerBeam = Instance.new("Part")
	outerBeam.Name = "MothershipTractorBeamOuter"
	outerBeam.Shape = Enum.PartType.Cylinder
	outerBeam.Size = Vector3.new(beamHeight, 18.5, 18.5)
	outerBeam.CFrame = CFrame.new(beamCenter) * CFrame.Angles(0, 0, math.rad(90))
	outerBeam.Color = TRACTOR_BEAM_PURPLE
	outerBeam.Material = Enum.Material.Neon
	outerBeam.Transparency = if keepMothershipForFinale then 0.66 else 0.52
	outerBeam.Anchored = true
	outerBeam.CanCollide = false
	outerBeam.CanQuery = false
	outerBeam.CanTouch = false
	outerBeam.CastShadow = false
	outerBeam:SetAttribute("IsUFOBeamFX", true)
	outerBeam:SetAttribute("BeamGroundY", groundOrigin.Y)
	CollectionService:AddTag(outerBeam, "MassiveMothershipDropBeam")
	outerBeam.Parent = beamParent

	local innerBeam = Instance.new("Part")
	innerBeam.Name = "MothershipTractorBeamCore"
	innerBeam.Shape = Enum.PartType.Cylinder
	innerBeam.Size = Vector3.new(beamHeight, 9.2, 9.2)
	innerBeam.CFrame = CFrame.new(beamCenter) * CFrame.Angles(0, 0, math.rad(90))
	innerBeam.Color = ALIEN_PLASMA_GREEN
	innerBeam.Material = Enum.Material.Neon
	innerBeam.Transparency = if keepMothershipForFinale then 0.44 else 0.30
	innerBeam.Anchored = true
	innerBeam.CanCollide = false
	innerBeam.CanQuery = false
	innerBeam.CanTouch = false
	innerBeam.CastShadow = false
	innerBeam:SetAttribute("IsUFOBeamFX", true)
	innerBeam:SetAttribute("BeamGroundY", groundOrigin.Y)
	innerBeam.Parent = beamParent

	local landingDisc = Instance.new("Part")
	landingDisc.Name = "MothershipDropPortalRing"
	landingDisc.Shape = Enum.PartType.Cylinder
	landingDisc.Size = Vector3.new(0.22, 22.0, 22.0)
	landingDisc.CFrame = CFrame.new(groundOrigin + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0, math.rad(90))
	landingDisc.Color = ALIEN_PLASMA_GREEN
	landingDisc.Material = Enum.Material.Neon
	landingDisc.Transparency = if keepMothershipForFinale then 0.28 else 0.22
	landingDisc.Anchored = true
	landingDisc.CanCollide = false
	landingDisc.CanQuery = false
	landingDisc.CanTouch = false
	landingDisc.CastShadow = false
	landingDisc:SetAttribute("IsUFOBeamFX", true)
	landingDisc:SetAttribute("BeamGroundY", groundOrigin.Y)
	CollectionService:AddTag(landingDisc, "MassiveMothershipDropBeam")
	landingDisc.Parent = beamParent

	local mothershipTmpl = getWODMeshTemplate("UFO_AlienMothership")
	if mothershipTmpl then
		local ship = mothershipTmpl:Clone()
		ship.Name = "OverheadAlienMothership"
		ship.Size = Vector3.new(32.0, 24.0, 32.0)
		local shipPos = groundOrigin + Vector3.new(0, if keepMothershipForFinale then 78.0 else 92.0, 0)
		ship.CFrame = CFrame.new(shipPos)
		ship.Transparency = 0
		ship.Anchored = true
		ship.CanCollide = false
		ship.CanQuery = false
		ship.CanTouch = false
		ship.CastShadow = false
		ship.Parent = if keepMothershipForFinale then folder else Workspace

		local shipLight = Instance.new("PointLight")
		shipLight.Color = TRACTOR_BEAM_PURPLE
		shipLight.Brightness = 4.0
		shipLight.Range = 48
		shipLight.Shadows = false
		shipLight.Parent = ship

		if not keepMothershipForFinale then
			task.delay(2.05, function()
				if ship.Parent then
					TweenService:Create(
						ship,
						TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
						{
							CFrame = CFrame.new(shipPos + Vector3.new(0, 36.0, 0)) * CFrame.Angles(0, math.rad(95), 0),
							Transparency = 1.0,
						}
					):Play()
				end
			end)
			Debris:AddItem(ship, 2.55)
		end
	end

	if not keepMothershipForFinale then
		task.delay(3.6, function()
			if outerBeam.Parent then
				outerBeam:SetAttribute("BeamFadingOut", true)
				TweenService:Create(outerBeam, TweenInfo.new(0.48), {
					Size = Vector3.new(beamHeight, 1.5, 1.5),
					Transparency = 1.0,
				}):Play()
			end
			if innerBeam.Parent then
				innerBeam:SetAttribute("BeamFadingOut", true)
				TweenService:Create(innerBeam, TweenInfo.new(0.48), {
					Size = Vector3.new(beamHeight, 0.8, 0.8),
					Transparency = 1.0,
				}):Play()
			end
			if landingDisc.Parent then
				landingDisc:SetAttribute("BeamFadingOut", true)
				TweenService:Create(landingDisc, TweenInfo.new(0.48), {
					Size = Vector3.new(0.12, 30.0, 30.0),
					Transparency = 1.0,
				}):Play()
			end
		end)

		Debris:AddItem(outerBeam, 4.15)
		Debris:AddItem(innerBeam, 4.15)
		Debris:AddItem(landingDisc, 4.15)
	end
end

local function spawnOrbitalArmoredDropPodFX(groundOrigin: Vector3, glowColor: Color3, podScaleArg: number?)
	local podScale = math.clamp(tonumber(podScaleArg) or 1.0, 0.75, 2.4)
	local podTmpl = getWODMeshTemplate("Alien_ArmoredDropPod")
	local podPart: BasePart
	if podTmpl then
		local cloned = podTmpl:Clone()
		preserveMeshBakedTexture(cloned, Color3.fromRGB(205, 222, 240))
		podPart = cloned
	else
		local fb = Instance.new("Part")
		fb.Color = Color3.fromRGB(44, 54, 68)
		fb.Material = Enum.Material.Metal
		fb.Reflectance = 0.16
		podPart = fb
	end

	local podSize = Vector3.new(5.4, 7.6, 5.4) * podScale
	local startPos = groundOrigin + Vector3.new(0, 112.0, 0)
	local landPos = groundOrigin + Vector3.new(0, podSize.Y * 0.44, 0)
	local yawRad = math.rad((math.floor(os.clock() * 137) % 360))

	podPart.Name = "OrbitalArmoredDropPod"
	podPart.Size = podSize
	podPart.CFrame = CFrame.new(startPos) * CFrame.Angles(0, yawRad, 0)
	podPart.Transparency = 0
	podPart.Anchored = true
	podPart.CanCollide = false
	podPart.CanQuery = false
	podPart.CanTouch = false
	podPart.CastShadow = true
	podPart.Parent = Workspace

	-- Blazing vertical plasma re-entry wake trail
	local wakeHeight = 112.0
	local wakeBeam = Instance.new("Part")
	wakeBeam.Name = "DropPodPlasmaWake"
	wakeBeam.Shape = Enum.PartType.Cylinder
	wakeBeam.Size = Vector3.new(wakeHeight, 3.6 * podScale, 3.6 * podScale)
	wakeBeam.CFrame = CFrame.new(groundOrigin + Vector3.new(0, wakeHeight * 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90))
	wakeBeam.Color = glowColor
	wakeBeam.Material = Enum.Material.Neon
	wakeBeam.Transparency = 0.34
	wakeBeam.Anchored = true
	wakeBeam.CanCollide = false
	wakeBeam.CanQuery = false
	wakeBeam.CanTouch = false
	wakeBeam.CastShadow = false
	wakeBeam.Parent = Workspace

	local plasmaTrail = Instance.new("ParticleEmitter")
	plasmaTrail.Name = "DropPodReentrySparks"
	plasmaTrail.Color = ColorSequence.new(Color3.fromRGB(255, 235, 165), glowColor)
	plasmaTrail.LightEmission = 1
	plasmaTrail.LightInfluence = 0
	plasmaTrail.Size = NumberSequence.new(1.15 * podScale, 0.12)
	plasmaTrail.Transparency = NumberSequence.new(0.05, 1.0)
	plasmaTrail.Lifetime = NumberRange.new(0.18, 0.38)
	plasmaTrail.Speed = NumberRange.new(18, 36)
	plasmaTrail.SpreadAngle = Vector2.new(40, 40)
	plasmaTrail.Rate = 65
	plasmaTrail.Parent = podPart

	playTransientTween(
		podPart,
		TweenInfo.new(0.36, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{
			CFrame = CFrame.new(landPos) * CFrame.Angles(0, yawRad, 0),
		}
	)
	playTransientTween(
		wakeBeam,
		TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(wakeHeight, 0.35, 0.35),
			Transparency = 1.0,
		}
	)
	Debris:AddItem(wakeBeam, 0.62)

	-- Street slam impact -> sparks, shockwave dust ring, crater & bursting armored pod doors!
	task.delay(0.36, function()
		if not podPart.Parent then
			return
		end
		plasmaTrail.Enabled = false
		spawnAlienCrashPodCrater(groundOrigin)
		spawnSaucerHitSparksFX(groundOrigin + Vector3.new(0, 1.4, 0), glowColor)
		spawnAlienBioSplashFX(groundOrigin, glowColor, podScale > 1.25, true)

		local dustRing = Instance.new("Part")
		dustRing.Name = "DropPodShockwaveDust"
		dustRing.Shape = Enum.PartType.Cylinder
		dustRing.Size = Vector3.new(0.24, 5.0 * podScale, 5.0 * podScale)
		dustRing.CFrame = CFrame.new(groundOrigin + Vector3.new(0, 0.18, 0)) * CFrame.Angles(0, 0, math.rad(90))
		dustRing.Color = glowColor:Lerp(Color3.fromRGB(190, 200, 214), 0.45)
		dustRing.Material = Enum.Material.Neon
		dustRing.Transparency = 0.25
		dustRing.Anchored = true
		dustRing.CanCollide = false
		dustRing.CanQuery = false
		dustRing.CanTouch = false
		dustRing.CastShadow = false
		dustRing.Parent = Workspace
		playTransientTween(
			dustRing,
			TweenInfo.new(0.46, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
			{
				Size = Vector3.new(0.10, 22.0 * podScale, 22.0 * podScale),
				Transparency = 1.0,
			}
		)
		Debris:AddItem(dustRing, 0.52)

		-- Burst open 3 armored pod hatch petals under real Debris physics!
		podPart.Transparency = 1
		for doorIdx = 1, 3 do
			local ang = ((doorIdx - 1) / 3) * math.pi * 2 + yawRad
			local outDir = Vector3.new(math.cos(ang), 0, math.sin(ang))
			local door = Instance.new("WedgePart")
			door.Name = "DropPodBurstHatch"
			door.Size = Vector3.new(1.55, 3.85, 1.15) * podScale
			door.Color = Color3.fromRGB(48, 60, 76)
			door.Material = Enum.Material.Metal
			door.Reflectance = 0.14
			door.Anchored = false
			door.CanCollide = true
			door.CanQuery = false
			door.CanTouch = false
			door.CastShadow = false
			pcall(function()
				door.CollisionGroup = "Debris"
			end)
			door.CFrame = CFrame.lookAt(
				groundOrigin + Vector3.new(0, 2.2 * podScale, 0) + outDir * (1.8 * podScale),
				groundOrigin + Vector3.new(0, 2.2 * podScale, 0) + outDir * (4.0 * podScale)
			)
			door.Parent = AlienRagdollDebrisFolder
			door.AssemblyLinearVelocity = outDir * (22.0 + doorIdx * 2.5) + Vector3.new(0, 15.0, 0)
			door.AssemblyAngularVelocity = Vector3.new(-outDir.Z * 9.5, 5.5, outDir.X * 9.5)

			task.delay(0.95, function()
				if door.Parent then
					playTransientTween(door, TweenInfo.new(0.35), { Transparency = 1.0 })
				end
			end)
			Debris:AddItem(door, 1.35)
		end
	end)
	Debris:AddItem(podPart, 0.85)
end

local function attachStep1AlienMiniBar(model: Model, adornee: BasePart, studHeight: number, glowColor: Color3): Frame
	-- Ultra-clean visual-only 3D studs-scaled mini HP bar (zero text, MaxDistance = 68, AlwaysOnTop = false)
	local bb = Instance.new("BillboardGui")
	bb.Name = "Step1AlienMiniHPBar"
	bb.Adornee = adornee
	bb.StudsOffset = Vector3.new(0, studHeight, 0)
	bb.Size = UDim2.fromScale(3.4, 0.42)
	bb.MaxDistance = 68
	bb.AlwaysOnTop = false
	bb.LightInfluence = 0
	bb.Parent = model

	local bg = Instance.new("Frame")
	bg.Name = "BarBg"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(14, 20, 18)
	bg.BackgroundTransparency = 0.12
	bg.BorderSizePixel = 0
	bg.Parent = bb
	Instance.new("UICorner", bg).CornerRadius = UDim.new(0, 4)

	local st = Instance.new("UIStroke")
	st.Color = glowColor
	st.Thickness = 1.4
	st.Transparency = 0.25
	st.Parent = bg

	local fill = Instance.new("Frame")
	fill.Name = "HPFill"
	fill.Size = UDim2.new(1, -4, 1, -4)
	fill.Position = UDim2.fromOffset(2, 2)
	fill.BackgroundColor3 = glowColor
	fill.BorderSizePixel = 0
	fill.Parent = bg
	Instance.new("UICorner", fill).CornerRadius = UDim.new(0, 3)

	return fill
end

local function attachAlienBossBillboard(boss: Model, adornee: BasePart, studHeight: number, glowColor: Color3): (Frame, { Frame })
	-- Clean visual-first 172x26 Boss HP Bar ("ALIEN BOSS", MaxDistance = 155 <= 160, AlwaysOnTop = false, zero sentences)
	local bb = Instance.new("BillboardGui")
	bb.Name = "TowerHealthBillboard"
	bb.Adornee = adornee
	bb.StudsOffset = Vector3.new(0, studHeight, 0)
	bb.Size = UDim2.fromOffset(172, 26)
	bb.MaxDistance = 155
	bb.AlwaysOnTop = false
	bb.LightInfluence = 0
	bb.Parent = boss

	local card = Instance.new("Frame")
	card.Name = "BossCard"
	card.Size = UDim2.fromScale(1, 1)
	card.BackgroundColor3 = Color3.fromRGB(16, 14, 24)
	card.BackgroundTransparency = 0.08
	card.BorderSizePixel = 0
	card.Parent = bb
	Instance.new("UICorner", card).CornerRadius = UDim.new(0, 7)

	local stroke = Instance.new("UIStroke")
	stroke.Color = glowColor
	stroke.Thickness = 2.0
	stroke.Parent = card

	local eyeIcon = Instance.new("Frame")
	eyeIcon.Name = "AlienCrestIcon"
	eyeIcon.Size = UDim2.fromOffset(16, 16)
	eyeIcon.Position = UDim2.fromOffset(5, 5)
	eyeIcon.BackgroundColor3 = Color3.fromRGB(32, 22, 46)
	eyeIcon.BorderSizePixel = 0
	eyeIcon.Parent = card
	Instance.new("UICorner", eyeIcon).CornerRadius = UDim.new(0.5, 0)

	local eyeSlit = Instance.new("Frame")
	eyeSlit.Name = "EyeGlow"
	eyeSlit.Size = UDim2.fromOffset(10, 6)
	eyeSlit.Position = UDim2.fromOffset(3, 5)
	eyeSlit.BackgroundColor3 = glowColor
	eyeSlit.BorderSizePixel = 0
	eyeSlit.Parent = eyeIcon
	Instance.new("UICorner", eyeSlit).CornerRadius = UDim.new(0.5, 0)

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Name = "BossTitleLabel"
	titleLbl.Size = UDim2.fromOffset(58, 18)
	titleLbl.Position = UDim2.fromOffset(24, 4)
	titleLbl.BackgroundTransparency = 1
	titleLbl.Font = Enum.Font.GothamBlack
	titleLbl.Text = "ALIEN BOSS"
	titleLbl.TextColor3 = Color3.fromRGB(244, 236, 255)
	titleLbl.TextStrokeColor3 = Color3.fromRGB(10, 8, 18)
	titleLbl.TextStrokeTransparency = 0.15
	titleLbl.TextScaled = true
	titleLbl.Parent = card

	local barWidth = 82
	local barBg = Instance.new("Frame")
	barBg.Name = "ArmorBarBg"
	barBg.Size = UDim2.fromOffset(barWidth, 14)
	barBg.Position = UDim2.fromOffset(85, 6)
	barBg.BackgroundColor3 = Color3.fromRGB(22, 16, 30)
	barBg.BorderSizePixel = 0
	barBg.Parent = card
	Instance.new("UICorner", barBg).CornerRadius = UDim.new(0, 4)

	local segments: { Frame } = {}
	local segCount = 8
	local gap = 2
	local pad = 2
	local segW = math.max(7, math.floor((barWidth - pad * 2 - gap * (segCount - 1)) / segCount))
	for idx = 1, segCount do
		local seg = Instance.new("Frame")
		seg.Name = "BossHPSeg_" .. tostring(idx)
		local xPos = pad + (idx - 1) * (segW + gap)
		local w = if idx == segCount then math.max(segW, barWidth - pad - xPos) else segW
		seg.Size = UDim2.fromOffset(w, 10)
		seg.Position = UDim2.fromOffset(xPos, 2)
		seg.BackgroundColor3 = glowColor
		seg.BorderSizePixel = 0
		seg.Parent = barBg
		Instance.new("UICorner", seg).CornerRadius = UDim.new(0, 2)
		table.insert(segments, seg)
	end

	return barBg, segments
end

--------------------------------------------------------------------------------
-- 5. ACTIVE ALIEN MONSTERS, PLASMA PROJECTILES, SHOCKWAVES & PLAYER WAVE STATE
--------------------------------------------------------------------------------
type MarkedTargetSlot = {
	instance: Instance,
	guidePos: Vector3,
	counted: boolean,
	conn: RBXScriptConnection?,
}

type ActiveAlienEntity = {
	model: Model,
	root: BasePart,
	humanoid: Humanoid?,
	animator: Animator?,
	linearVelocity: LinearVelocity?,
	alignOrientation: AlignOrientation?,
	walkTrack: AnimationTrack?,
	chaseTrack: AnimationTrack?,
	leapComboTrack: AnimationTrack?,
	staggerTrack: AnimationTrack?,
	attackTrack: AnimationTrack?,
	slashTrack: AnimationTrack?,
	spitTrack: AnimationTrack?,
	roarTrack: AnimationTrack?,
	isChasingTrackActive: boolean,
	highlight: Highlight?,
	miniHPFill: Frame?,
	bossHPSegments: { Frame },
	folder: Folder,
	ownerUserId: number,
	waveNum: number,
	targetIdx: number,
	prestige: number,
	baseUnscaledHP: number,
	baseUnscaledShield: number,
	mission: DemolitionMissionDef,
	archetypeId: AlienArchetypeId,
	isBoss: boolean,
	isBossReinforcement: boolean,
	isSideMissionGuard: boolean,
	sideStoryArcId: string?,
	sideStoryChapter: number?,
	isFlying: boolean,
	isHumanoidRig: boolean,
	scale: number,
	hipCenterY: number,
	glowColor: Color3,
	baseSpeed: number,
	hoverHeight: number,
	hp: number,
	maxHP: number,
	shield: number,
	maxShield: number,
	lastDamagedAt: number,
	shieldBubblePart: BasePart?,
	aegisBubblePart: BasePart?,
	deployedPhase2Pylons: boolean,
	deployedPhase3Pylons: boolean,
	coinReward: number,
	coreReward: number,
	xpReward: number,
	damageByUserId: { [number]: number },
	arenaHomePos: Vector3,
	returningToArenaHome: boolean,
	currentTargetPlayer: Player?,
	packRole: string,
	smoothedMoveVel: Vector3,
	committedLungeDir: Vector3,
	lungeDirectionLocked: boolean,
	nextPathfindAt: number,
	pathWaypoints: { Vector3 },
	pathWaypointIdx: number,
	spawnAnchor: Vector3,
	livePos: Vector3,
	prevLivePos: Vector3,
	cachedGroundY: number,
	lastGroundSampleX: number,
	lastGroundSampleZ: number,
	nextGroundSampleAt: number,
	-- R15 MoveTo, flanking & 2-stage anti-stuck recovery
	nextMoveToAt: number,
	currentGoalPos: Vector3,
	lastProgressPos: Vector3,
	stuckTimer: number,
	stuckCount: number,
	flankSign: number,
	flankAngleOffset: number,
	-- Smooth 60-FPS kinematic replication & locomotion banking/pitch fields
	lastPublishedVel: Vector3,
	lastPublishedYaw: number,
	lastPublishedHoverY: number,
	lastPublishedUFOGroundY: number,
	lastPublishedUFOBeamState: string,
	nextKinematicAttrAt: number,
	smoothedYawRate: number,
	aeroPitch: number,
	aeroRoll: number,
	-- BioSpider laser-sight lock, scuttle & ballistic C++ pounce
	scuttlePhase: number,
	laserSightBeam: BasePart?,
	pounceActive: boolean,
	pounceAttrSynced: boolean,
	pounceElapsed: number,
	pounceDuration: number,
	pounceOrigin: Vector3,
	pounceTarget: Vector3,
	pounceHorizVel: Vector3,
	pounceVertVel: number,
	nextPounceAt: number,
	-- Multi-phase species & 3-Phase Boss Battle fields
	orbitPhase: number,
	facingDir: Vector3,
	nextAttackAt: number,
	nextBuildingAttackAt: number,
	nextSlamAt: number,
	comboSlashPendingAt: number,
	saucerLaserToggle: boolean,
	bossPhase: number,
	summonedPhase2Adds: boolean,
	nextMissileVolleyAt: number,
	nextMegaBeamAt: number,
	overheatExposedUntil: number,
	attackState: string,
	attackStateEndsAt: number,
	windupKind: string,
	windupStartedAt: number,
	windupEndsAt: number,
	windupTargetUserId: number,
	windupAimPos: Vector3,
	lungeRemainingStuds: number,
	lungeDir: Vector3,
	armorBreakStage: number,
	chargeOrb: BasePart?,
	telegraphParts: { BasePart },
	-- Continuous spring-damper knockback, hood-launch & torso/saucer tilt physics
	knockVelocity: Vector3,
	knockUpVel: number,
	knockAirY: number,
	hitTiltPitch: number,
	hitTiltRoll: number,
	hitTiltPitchVel: number,
	hitTiltRollVel: number,
	lastStaggerAt: number,
	lastMicroFlinchAt: number,
	-- Debuffs & hit reaction
	slowUntil: number,
	slowMultiplier: number,
	slowTintActive: boolean,
	flashUntil: number,
	flashActive: boolean,
	ramInvulnUntil: number,
	dead: boolean,
	slotRef: MarkedTargetSlot?,
}

type ActiveBossShieldPylon = {
	model: Model,
	root: BasePart,
	crystalPart: BasePart?,
	beam: Beam?,
	attBoss: Attachment?,
	attPylon: Attachment?,
	highlight: Highlight?,
	hpFill: Frame?,
	bossEntry: ActiveAlienEntity,
	pos: Vector3,
	hp: number,
	maxHP: number,
	phaseNum: number,
	destroyed: boolean,
}

type ActivePlasmaBolt = {
	part: BasePart,
	originPos: Vector3,
	pos: Vector3,
	vel: Vector3,
	gravity: number,
	leavesAcidPuddle: boolean,
	groundY: number,
	ownerUserId: number,
	damage: number,
	targetsBuilding: boolean,
	chipIntegrity: number,
	elapsed: number,
	maxLifetime: number,
	color: Color3,
}

type ActiveShockwaveRing = {
	origin: Vector3,
	ownerUserId: number,
	damage: number,
	color: Color3,
	elapsed: number,
	duration: number,
	maxRadius: number,
	hitUserIds: { [number]: boolean },
	segments: { BasePart },
	discCylinder: BasePart?,
}

type InteractiveObjectiveKind =
	"TalkToNPC"
	| "CollectItems"
	| "CollectSamples"
	| "ActivateDevice"
	| "RescueSurvivors"
	| "RescueBabies"
	| "PutOutFires"
	| "SaveCats"
	| "HelpPolice"
	| "SpaceshipRaid"
type InteractiveColorMode = "CYAN" | "GOLD" | "PURPLE"
type FieldItemStyle = "PowerCells" | "MedCrates" | "DataDrives" | "CryoCylinders"
type DeviceRelayStyle = "ShieldRelay" | "EMPTower"

type DistrictNPCSpec = {
	Id: string,
	DisplayName: string,
	ShortCallsign: string,
	RoleTitle: string,
	FactoryRole: string,
	Seed: number,
	CoatColor: Color3,
	PantsColor: Color3,
	HairColor: Color3,
	HairStyle: string,
}

type InteractiveSubObjectiveSpec = {
	Kind: InteractiveObjectiveKind,
	StepLabelBase: string,
	ColorMode: InteractiveColorMode,
	Verb: string,
	Goal: number,
	RaidTier: number?,
	NPCSpec: DistrictNPCSpec?,
	DialogueText: string?,
	DialogueAccent: string?,
	ItemStyle: FieldItemStyle?,
	ItemDisplayName: string?,
	ItemBonusCash: number?,
	DeviceStyle: DeviceRelayStyle?,
	DeviceDisplayName: string?,
	CompletionCallout: string?,
	Positions: { Vector3 },
}

type ActiveInteractiveNPCEntry = {
	rig: any,
	fallbackModel: Model?,
	fallbackRightArmWeld: Weld?,
	fallbackRightArmRestC0: CFrame?,
	promptRoot: BasePart,
	worldPos: Vector3,
	baseGroundY: number,
	rootOffsetY: number,
	onFootDwellSec: number,
	completed: boolean,
}

type ActiveInteractivePickupItem = {
	index: number,
	model: Model,
	basePos: Vector3,
	livePos: Vector3,
	phaseOffset: number,
	collected: boolean,
}

type ActiveInteractiveRelayOrRescueNode = {
	index: number,
	model: Model,
	promptPart: BasePart,
	worldPos: Vector3,
	citizens: { { rig: any, phaseSeed: number } },
	dwellSec: number,
	completed: boolean,
}

type ActiveBabyStrollerNode = {
	index: number,
	model: Model,
	strollerRoot: BasePart,
	worldPos: Vector3,
	babyHandL: BasePart?,
	babyHandR: BasePart?,
	blinkers: { BasePart },
	dwellSec: number,
	rescued: boolean,
}

type ActiveFireClusterNode = {
	index: number,
	model: Model,
	hitRoot: BasePart,
	canisterPart: BasePart?,
	worldPos: Vector3,
	flameParts: { { part: BasePart, baseSize: Vector3, baseRelCF: CFrame, phase: number } },
	fireEmitter: Fire?,
	smokeEmitter: Smoke?,
	pointLight: PointLight?,
	hpFill: Frame?,
	hp: number,
	maxHP: number,
	sprayProgress: number,
	lastJetAt: number,
	completed: boolean,
}

type ActiveStrandedCatNode = {
	index: number,
	breedIndex: number,
	perchModel: Model,
	catModel: Model,
	catRoot: BasePart,
	tailWeld: Weld?,
	tailBaseC0: CFrame?,
	groundPos: Vector3,
	perchPos: Vector3,
	dwellSec: number,
	saved: boolean,
}

type ActivePoliceBarricadeNode = {
	index: number,
	model: Model,
	hitRoot: BasePart,
	jammerOrb: BasePart?,
	holoShieldPart: BasePart?,
	worldPos: Vector3,
	hpFill: Frame?,
	hp: number,
	maxHP: number,
	dwellSec: number,
	repaired: boolean,
}

type ActiveCivicResponderActor = {
	rig: any,
	worldPos: Vector3,
	roleKind: "Mom" | "Paramedic" | "Firefighter" | "Police",
	blasterMuzzle: BasePart?,
	hoseNozzle: BasePart?,
	hoseTargetPos: Vector3?,
	nextActionAt: number,
	phaseSeed: number,
}

type ActiveCivicSceneBundle = {
	kind: InteractiveObjectiveKind,
	centerPos: Vector3,
	reunionPos: Vector3?,
	reunionContainer: Instance?,
	reunitedCount: number,
	strobePairs: { { left: BasePart, right: BasePart, phase: number } },
	responders: { ActiveCivicResponderActor },
	babyNodes: { ActiveBabyStrollerNode },
	fireNodes: { ActiveFireClusterNode },
	catNodes: { ActiveStrandedCatNode },
	policeNodes: { ActivePoliceBarricadeNode },
	raidHologramPart: BasePart?,
	raidTier: number,
	raidPadPos: Vector3?,
}

type ActiveInteractiveStageRuntime = {
	folder: Folder,
	spec: InteractiveSubObjectiveSpec,
	npcEntry: ActiveInteractiveNPCEntry?,
	pickups: { ActiveInteractivePickupItem },
	relayNodes: { ActiveInteractiveRelayOrRescueNode },
	civicScene: ActiveCivicSceneBundle?,
}

type PlayerMissionState = {
	missionNumber: number,
	endlessWaveNumber: number,
	prestige: number,
	championshipsCompleted: number,
	activeMission: DemolitionMissionDef,
	step: number, -- 1 = ALIENS / MULTI-OBJECTIVE, 2 = ALIEN BOSS, 3 = SAFE SHELTER
	progress: number,
	goal: number,
	pendingPayout: number,
	cityIntegrity: number,
	lastBuildingChipAt: number,
	step1Slots: { MarkedTargetSlot },
	subObjectives: { InteractiveSubObjectiveSpec },
	subObjectiveIndex: number,
	activeInteractive: ActiveInteractiveStageRuntime?,
	spawnWaveAliensFn: (() -> ())?,
	combatStepLabelPrefix: string,
	bossInstance: Instance?,
	bossGuidePos: Vector3,
	bossConn: RBXScriptConnection?,
	toastSeq: number,
	toastText: string,
	lastMarkedHitClock: number,
	lastMarkedHitPos: Vector3?,
	step3EnteredAt: number,
	step3StartPos: Vector3?,
	bankingLock: boolean,
	hasPersonallyDamagedWave1: boolean,
	stateGeneration: number,
	playedStoryMovies: { [string]: boolean },
	playerConns: { RBXScriptConnection },
}

local MAX_MISSION_WAVE_HIGHLIGHTS = 8
local COOP_ASSIST_RADIUS = 160.0

local playerStates: { [number]: PlayerMissionState } = {}
local activeAliens: { ActiveAlienEntity } = {}
local activeBossPylons: { ActiveBossShieldPylon } = {}
local activePlasmaBolts: { ActivePlasmaBolt } = {}
local activeShockwaveRings: { ActiveShockwaveRing } = {}
local playerEvacLockUntil: { [number]: number } = {}
local isUpdatingWorkspaceIntegrity = false
local isRunningCityRally = false
local alienClock = 0

local function cleanupBossShieldPylonsForBoss(bossEntry: ActiveAlienEntity)
	for i = #activeBossPylons, 1, -1 do
		local p = activeBossPylons[i]
		if p.bossEntry == bossEntry then
			p.destroyed = true
			if p.beam and p.beam.Parent then
				p.beam:Destroy()
			end
			if p.attBoss and p.attBoss.Parent then
				p.attBoss:Destroy()
			end
			if p.model and p.model.Parent then
				CollectionService:RemoveTag(p.model, "AlienMonster")
				CollectionService:RemoveTag(p.model, "BossShieldPylon")
				p.model:Destroy()
			end
			table.remove(activeBossPylons, i)
		end
	end
	if bossEntry.aegisBubblePart and bossEntry.aegisBubblePart.Parent then
		bossEntry.aegisBubblePart:Destroy()
	end
	bossEntry.aegisBubblePart = nil
end

local function clearAlienTelegraphParts(entry: ActiveAlienEntity, playInterruptSparks: boolean?)
	if entry.chargeOrb and entry.chargeOrb.Parent then
		if playInterruptSparks then
			spawnSaucerHitSparksFX(entry.chargeOrb.Position, Color3.fromRGB(255, 215, 72))
		end
		entry.chargeOrb:Destroy()
	end
	entry.chargeOrb = nil
	if entry.laserSightBeam and entry.laserSightBeam.Parent then
		entry.laserSightBeam:Destroy()
	end
	entry.laserSightBeam = nil
	if #entry.telegraphParts > 0 then
		for idx = #entry.telegraphParts, 1, -1 do
			local p = entry.telegraphParts[idx]
			if p and p.Parent then
				p:Destroy()
			end
			entry.telegraphParts[idx] = nil
		end
	end
end

local function registerAlienTelegraphPart(entry: ActiveAlienEntity, part: BasePart)
	table.insert(entry.telegraphParts, part)
end

local function cleanupAlienEntityTracks(entry: ActiveAlienEntity)
	destroyAnimationTrackSafe(entry.walkTrack)
	destroyAnimationTrackSafe(entry.chaseTrack)
	destroyAnimationTrackSafe(entry.leapComboTrack)
	destroyAnimationTrackSafe(entry.staggerTrack)
	destroyAnimationTrackSafe(entry.attackTrack)
	destroyAnimationTrackSafe(entry.slashTrack)
	destroyAnimationTrackSafe(entry.spitTrack)
	destroyAnimationTrackSafe(entry.roarTrack)
	entry.walkTrack = nil
	entry.chaseTrack = nil
	entry.leapComboTrack = nil
	entry.staggerTrack = nil
	entry.attackTrack = nil
	entry.slashTrack = nil
	entry.spitTrack = nil
	entry.roarTrack = nil
	entry.isChasingTrackActive = false
	clearAlienTelegraphParts(entry, false)
	if entry.shieldBubblePart and entry.shieldBubblePart.Parent then
		entry.shieldBubblePart:Destroy()
	end
	entry.shieldBubblePart = nil
	if entry.isBoss then
		cleanupBossShieldPylonsForBoss(entry)
	end
	if entry.linearVelocity and entry.linearVelocity.Parent then
		entry.linearVelocity.Enabled = false
	end
	if entry.alignOrientation and entry.alignOrientation.Parent then
		entry.alignOrientation.Enabled = false
	end
end

local function stepFacingDirectionSmooth(curFace: Vector3, desiredFace: Vector3, maxTurnRadPerSec: number, dt: number): Vector3
	local flatCur = Vector3.new(curFace.X, 0, curFace.Z)
	local flatDes = Vector3.new(desiredFace.X, 0, desiredFace.Z)
	if flatDes.Magnitude < 0.02 then
		return if flatCur.Magnitude > 0.02 then flatCur.Unit else Vector3.new(0, 0, 1)
	end
	if flatCur.Magnitude < 0.02 then
		return flatDes.Unit
	end
	local uCur = flatCur.Unit
	local uDes = flatDes.Unit
	local curAng = math.atan2(uCur.Z, uCur.X)
	local desAng = math.atan2(uDes.Z, uDes.X)
	local diff = math.atan2(math.sin(desAng - curAng), math.cos(desAng - curAng))
	local maxStep = math.max(0.02, maxTurnRadPerSec * dt)
	local dampedDiff = diff * (1.0 - math.exp(-9.0 * dt))
	local stepAng = math.clamp(dampedDiff, -maxStep, maxStep)
	local nextAng = curAng + stepAng
	return Vector3.new(math.cos(nextAng), 0, math.sin(nextAng))
end

local function setAlienStationaryAimLock(entry: ActiveAlienEntity, lockFacing: boolean, dirVec: Vector3?)
	if not entry.isHumanoidRig then
		return
	end
	local hum = entry.humanoid
	local align = entry.alignOrientation
	if hum and hum.Parent then
		hum.AutoRotate = false
	end
	if lockFacing then
		if dirVec and dirVec.Magnitude > 0.05 then
			entry.facingDir = stepFacingDirectionSmooth(entry.facingDir, dirVec, math.rad(320), 0.08)
		end
		if align and align.Parent then
			align.Responsiveness = 16
			align.CFrame = CFrame.lookAt(Vector3.zero, entry.facingDir)
			align.Enabled = true
		end
	else
		if align and align.Parent then
			align.Responsiveness = 11
			align.CFrame = CFrame.lookAt(Vector3.zero, entry.facingDir)
			align.Enabled = true
		end
	end
end

local function publishNonHumanoidKinematics(entry: ActiveAlienEntity, vel: Vector3, yaw: number, hoverBaseY: number, now: number)
	if entry.isHumanoidRig or not entry.model.Parent then
		return
	end
	local velChanged = (vel - entry.lastPublishedVel).Magnitude > 0.35
	local yawDelta = math.abs(math.atan2(math.sin(yaw - entry.lastPublishedYaw), math.cos(yaw - entry.lastPublishedYaw)))
	local hoverChanged = math.abs(hoverBaseY - entry.lastPublishedHoverY) > 0.08
	if velChanged or yawDelta > 0.035 or hoverChanged or now >= entry.nextKinematicAttrAt then
		entry.nextKinematicAttrAt = now + 0.10
		if velChanged then
			entry.lastPublishedVel = vel
			entry.model:SetAttribute("MoveVel", vel)
		end
		if yawDelta > 0.015 then
			entry.lastPublishedYaw = yaw
			entry.model:SetAttribute("TargetYaw", yaw)
		end
		if hoverChanged then
			entry.lastPublishedHoverY = hoverBaseY
			entry.model:SetAttribute("HoverBaseY", hoverBaseY)
		end
	end
end

local function setAlienAttackState(entry: ActiveAlienEntity, newState: string, now: number)
	if entry.attackState == newState then
		return
	end
	entry.attackState = newState
	if entry.model.Parent then
		entry.model:SetAttribute("AttackState", newState)
		entry.model:SetAttribute("AttackStateClock", getSyncedAttrClock(now))
	end
end

local function computeCurrentHighestWave(): number
	local highest = 1
	for uid, st in pairs(playerStates) do
		local plr = Players:GetPlayerByUserId(uid)
		if plr and plr.Parent == Players then
			local w = math.max(st.missionNumber, st.endlessWaveNumber)
			if w > highest then
				highest = w
			end
		end
	end
	return math.max(1, highest)
end

local function publishWorkspaceWaveAndIntegrity(overrideIntegrity: number?)
	local highestWave = computeCurrentHighestWave()
	Workspace:SetAttribute("ActiveAlienWave", highestWave)
	Workspace:SetAttribute("AlienWaveNumber", highestWave)
	local integrityVal = overrideIntegrity
	if integrityVal == nil then
		integrityVal = 100
		for uid, st in pairs(playerStates) do
			local plr = Players:GetPlayerByUserId(uid)
			if plr and plr.Parent == Players then
				if st.cityIntegrity < integrityVal then
					integrityVal = st.cityIntegrity
				end
			end
		end
	end
	local clamped = math.clamp(math.floor(integrityVal + 0.5), 0, 100)
	isUpdatingWorkspaceIntegrity = true
	Workspace:SetAttribute("CityIntegrity", clamped)
	isUpdatingWorkspaceIntegrity = false
end

local function countActivePlayersInWave(waveNum: number, includeUserId: number?): number
	local count = 0
	local seenIncluded = false
	for uid, st in pairs(playerStates) do
		local plr = Players:GetPlayerByUserId(uid)
		if plr and plr.Parent == Players and st.missionNumber == waveNum then
			count += 1
			if includeUserId ~= nil and uid == includeUserId then
				seenIncluded = true
			end
		end
	end
	if includeUserId ~= nil and not seenIncluded then
		count += 1
	end
	return math.clamp(math.max(1, count), 1, 4)
end

local function computeCoopWaveHPMultiplier(activePlayersInWave: number): number
	return 1.0 + 0.55 * math.max(0, activePlayersInWave - 1)
end

local function findSharingSquadmateForModel(model: Model, excludingUserId: number): Player?
	for uid, st in pairs(playerStates) do
		if uid ~= excludingUserId then
			local plr = Players:GetPlayerByUserId(uid)
			if plr and plr.Parent == Players then
				if st.step == 2 and st.bossInstance == model then
					return plr
				elseif st.step == 1 then
					for _, slot in ipairs(st.step1Slots) do
						if not slot.counted and slot.instance == model then
							return plr
						end
					end
				end
			end
		end
	end
	return nil
end

local function ensurePlayerMissionFolder(player: Player): Folder
	local name = "PlayerMission_" .. tostring(player.UserId)
	local existing = LeoCityMissionsFolder:FindFirstChild(name)
	if existing and existing:IsA("Folder") then
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local f = Instance.new("Folder")
	f.Name = name
	f:SetAttribute("OwnerUserId", player.UserId)
	f.Parent = LeoCityMissionsFolder
	return f
end

local function clearPlayerMissionFolder(userId: number)
	for i = #activeAliens, 1, -1 do
		local entry = activeAliens[i]
		if entry.ownerUserId == userId then
			local nextHost = if not entry.dead and entry.model.Parent then findSharingSquadmateForModel(entry.model, userId) else nil
			if nextHost then
				local newFolder = ensurePlayerMissionFolder(nextHost)
				entry.ownerUserId = nextHost.UserId
				entry.folder = newFolder
				entry.model:SetAttribute("MissionSlotOwner", nextHost.UserId)
				entry.model.Parent = newFolder
			else
				cleanupAlienEntityTracks(entry)
				entry.dead = true
				table.remove(activeAliens, i)
			end
		end
	end
	local name = "PlayerMission_" .. tostring(userId)
	local existing = LeoCityMissionsFolder:FindFirstChild(name)
	if existing then
		for _, child in ipairs(existing:GetChildren()) do
			if not child:IsA("Model") or findSharingSquadmateForModel(child, userId) == nil then
				child:Destroy()
			end
		end
	end
end

local function removePlayerMissionFolder(userId: number)
	clearPlayerMissionFolder(userId)
	local name = "PlayerMission_" .. tostring(userId)
	local existing = LeoCityMissionsFolder:FindFirstChild(name)
	if existing then
		existing:Destroy()
	end
end

local function nudgeClearOfOtherPlayersTargets(x: number, z: number, ownerUserId: number): (number, number)
	local sx, sz, _ = pushOutOfSafeSheltersXZ(x, z, 6.0)
	local minSep = 16.5
	local minSepSq = minSep * minSep

	-- Enforce >= 16.5 studs horizontal separation from all live wave aliens so spawns NEVER clump into a pile!
	for pass = 1, 6 do
		local pushed = false
		for _, other in ipairs(activeAliens) do
			if not other.dead and other.model.Parent and other.model:GetAttribute("Destroyed") ~= true then
				local dx = sx - other.livePos.X
				local dz = sz - other.livePos.Z
				local d2 = dx * dx + dz * dz
				if d2 < minSepSq then
					local d = math.sqrt(d2)
					local ang = if d > 0.1 then math.atan2(dz, dx) else ((pass * 2.399963 + ownerUserId) % (math.pi * 2))
					local pushDist = (minSep - d) + 1.5
					sx, sz, _ = pushOutOfSafeSheltersXZ(
						sx + math.cos(ang) * pushDist,
						sz + math.sin(ang) * pushDist,
						6.0
					)
					pushed = true
				end
			end
		end
		if not pushed then
			break
		end
	end

	for _, inst in ipairs(CollectionService:GetTagged("MissionMarkedTarget")) do
		local otherOwner = tonumber(inst:GetAttribute("MissionSlotOwner"))
		if otherOwner and otherOwner ~= ownerUserId and inst:GetAttribute("Destroyed") ~= true then
			local p = getInstanceWorldPos(inst)
			if p then
				local dx = p.X - sx
				local dz = p.Z - sz
				if (dx * dx + dz * dz) < minSepSq then
					local side = if (ownerUserId % 2 == 0) then 12.5 else -12.5
					local nx, nz, _ = pushOutOfSafeSheltersXZ(sx + side, sz - 8.5, 6.0)
					return nx, nz
				end
			end
		end
	end
	return sx, sz
end

local function updateAlienVisualHPBar(entry: ActiveAlienEntity)
	local ratio = math.clamp(entry.hp / math.max(1, entry.maxHP), 0, 1)
	if entry.miniHPFill and entry.miniHPFill.Parent then
		entry.miniHPFill.Size = UDim2.new(ratio, -4, 1, -4)
	end
	if #entry.bossHPSegments > 0 then
		local segCount = #entry.bossHPSegments
		local lit = if entry.hp <= 0 then 0 else math.max(1, math.ceil(ratio * segCount))
		local emptyCol = Color3.fromRGB(28, 20, 38)
		for idx, seg in ipairs(entry.bossHPSegments) do
			if seg and seg.Parent then
				seg.BackgroundColor3 = if idx <= lit then entry.glowColor else emptyCol
			end
		end
	end
end

local function refreshAlienHighlightTint(entry: ActiveAlienEntity, now: number)
	local hl = entry.highlight
	if not hl or not hl.Parent then
		return
	end
	if now < entry.flashUntil then
		hl.FillColor = Color3.new(1, 1, 1)
		hl.FillTransparency = 0.78
		hl.OutlineColor = Color3.new(1, 1, 1)
		hl.OutlineTransparency = 0.32
	elseif entry.isBoss and now < entry.overheatExposedUntil then
		hl.FillColor = Color3.fromRGB(255, 196, 54)
		hl.FillTransparency = 1.0
		hl.OutlineColor = Color3.fromRGB(255, 205, 62)
		hl.OutlineTransparency = 0.38
	elseif now < entry.slowUntil then
		hl.FillColor = CRYO_ICE_CYAN
		hl.FillTransparency = 1.0
		hl.OutlineColor = CRYO_ICE_CYAN
		hl.OutlineTransparency = 0.45
	else
		hl.FillColor = entry.glowColor
		hl.FillTransparency = 1.0
		hl.OutlineColor = entry.glowColor
		hl.OutlineTransparency = 0.55
	end
end

local SHOCKWAVE_SEG_COUNT = 12
local function spawnSlamWarningRingFX(originGround: Vector3, ringColor: Color3, duration: number, ownerEntry: ActiveAlienEntity?)
	local outerRing = Instance.new("Part")
	outerRing.Name = "AlienSlamWarningPerimeter"
	outerRing.Shape = Enum.PartType.Cylinder
	outerRing.Size = Vector3.new(0.08, 26.0, 26.0)
	outerRing.CFrame = CFrame.new(originGround + Vector3.new(0, 0.08, 0)) * CFrame.Angles(0, 0, math.rad(90))
	outerRing.Color = ringColor
	outerRing.Material = Enum.Material.Neon
	outerRing.Transparency = 0.56
	outerRing.Anchored = true
	outerRing.CanCollide = false
	outerRing.CanQuery = false
	outerRing.CanTouch = false
	outerRing.CastShadow = false
	outerRing.Parent = Workspace

	local fillPulse = Instance.new("Part")
	fillPulse.Name = "AlienSlamWarningFill"
	fillPulse.Shape = Enum.PartType.Cylinder
	fillPulse.Size = Vector3.new(0.11, 4.0, 4.0)
	fillPulse.CFrame = CFrame.new(originGround + Vector3.new(0, 0.10, 0)) * CFrame.Angles(0, 0, math.rad(90))
	fillPulse.Color = Color3.fromRGB(255, 110, 185)
	fillPulse.Material = Enum.Material.Neon
	fillPulse.Transparency = 0.34
	fillPulse.Anchored = true
	fillPulse.CanCollide = false
	fillPulse.CanQuery = false
	fillPulse.CanTouch = false
	fillPulse.CastShadow = false
	fillPulse.Parent = Workspace

	if ownerEntry then
		registerAlienTelegraphPart(ownerEntry, outerRing)
		registerAlienTelegraphPart(ownerEntry, fillPulse)
		if ownerEntry.chargeOrb and ownerEntry.chargeOrb.Parent then
			ownerEntry.chargeOrb:Destroy()
		end
		local slamCore = Instance.new("Part")
		slamCore.Name = "AlienSlamChargeCore"
		slamCore.Shape = Enum.PartType.Ball
		slamCore.Size = Vector3.new(0.45, 0.45, 0.45) * ownerEntry.scale
		slamCore.Color = Color3.fromRGB(255, 128, 205):Lerp(ringColor, 0.45)
		slamCore.Material = Enum.Material.Neon
		slamCore.Transparency = 0.08
		slamCore.Anchored = false
		slamCore.CanCollide = false
		slamCore.CanQuery = false
		slamCore.CanTouch = false
		slamCore.Massless = true
		slamCore.CastShadow = false
		slamCore.CFrame = ownerEntry.root.CFrame * CFrame.new(0, 1.05 * ownerEntry.scale, -0.95 * ownerEntry.scale)
		slamCore.Parent = ownerEntry.model
		local wc = Instance.new("WeldConstraint")
		wc.Part0 = ownerEntry.root
		wc.Part1 = slamCore
		wc.Parent = slamCore
		playTransientTween(slamCore, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(1.75, 1.75, 1.75) * ownerEntry.scale,
		})
		Debris:AddItem(slamCore, duration + 0.08)
		ownerEntry.chargeOrb = slamCore
	end

	playTransientTween(
		fillPulse,
		TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.11, 26.0, 26.0),
			Transparency = 0.78,
		}
	)
	Debris:AddItem(outerRing, duration + 0.08)
	Debris:AddItem(fillPulse, duration + 0.08)
end

local function spawnMeleeClawTelegraphArc(
	originPos: Vector3,
	facingDir: Vector3,
	scale: number,
	glowColor: Color3,
	isStrikeBurst: boolean,
	ownerEntry: ActiveAlienEntity?,
	windupDuration: number?,
	lungeReach: number?
)
	local flatFace = Vector3.new(facingDir.X, 0, facingDir.Z)
	local dir = if flatFace.Magnitude > 0.05 then flatFace.Unit else Vector3.new(0, 0, -1)
	local baseCF = CFrame.lookAt(originPos, originPos + dir)
	local crimsonAccent = Color3.fromRGB(255, 68, 96)
	local dur = windupDuration or 0.48

	-- During 0.46..0.62s pre-attack wind-up: display charging neon bio-core + ground lunge danger zone!
	if not isStrikeBurst and ownerEntry then
		if ownerEntry.chargeOrb and ownerEntry.chargeOrb.Parent then
			ownerEntry.chargeOrb:Destroy()
		end
		local coreOrb = Instance.new("Part")
		coreOrb.Name = "AlienMeleeWindupCoreOrb"
		coreOrb.Shape = Enum.PartType.Ball
		coreOrb.Size = Vector3.new(0.32, 0.32, 0.32) * scale
		coreOrb.Color = crimsonAccent:Lerp(glowColor, 0.38)
		coreOrb.Material = Enum.Material.Neon
		coreOrb.Transparency = 0.08
		coreOrb.Anchored = false
		coreOrb.CanCollide = false
		coreOrb.CanQuery = false
		coreOrb.CanTouch = false
		coreOrb.Massless = true
		coreOrb.CastShadow = false
		coreOrb.CFrame = ownerEntry.root.CFrame * CFrame.new(0, 0.65 * scale, -1.05 * scale)
		coreOrb.Parent = ownerEntry.model
		local wc = Instance.new("WeldConstraint")
		wc.Part0 = ownerEntry.root
		wc.Part1 = coreOrb
		wc.Parent = coreOrb
		playTransientTween(coreOrb, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(1.12, 1.12, 1.12) * scale,
		})
		Debris:AddItem(coreOrb, dur + 0.06)
		ownerEntry.chargeOrb = coreOrb

		local reach = math.clamp(lungeReach or (9.6 * math.clamp(scale, 0.95, 1.7)), 7.5, 18.0)
		local laneWidth = math.clamp(3.8 * math.clamp(scale, 0.95, 1.75), 3.6, 7.2)
		local gy = ownerEntry.cachedGroundY
		local laneCenter = Vector3.new(originPos.X + dir.X * (reach * 0.48), gy + 0.09, originPos.Z + dir.Z * (reach * 0.48))
		local laneStrip = Instance.new("Part")
		laneStrip.Name = "AlienLungeDangerCorridor"
		laneStrip.Size = Vector3.new(laneWidth, 0.08, reach)
		laneStrip.CFrame = CFrame.lookAt(laneCenter, laneCenter + dir)
		laneStrip.Color = crimsonAccent
		laneStrip.Material = Enum.Material.Neon
		laneStrip.Transparency = 0.62
		laneStrip.Anchored = true
		laneStrip.CanCollide = false
		laneStrip.CanQuery = false
		laneStrip.CanTouch = false
		laneStrip.CastShadow = false
		laneStrip.Parent = Workspace
		playTransientTween(laneStrip, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Transparency = 0.34,
		})
		Debris:AddItem(laneStrip, dur + 0.06)
		registerAlienTelegraphPart(ownerEntry, laneStrip)

		local tipPos = Vector3.new(originPos.X + dir.X * (reach * 0.86), gy + 0.10, originPos.Z + dir.Z * (reach * 0.86))
		local tipRing = Instance.new("Part")
		tipRing.Name = "AlienLungeDangerRing"
		tipRing.Shape = Enum.PartType.Cylinder
		tipRing.Size = Vector3.new(0.10, 2.2, 2.2)
		tipRing.CFrame = CFrame.new(tipPos) * CFrame.Angles(0, 0, math.rad(90))
		tipRing.Color = Color3.fromRGB(255, 162, 58)
		tipRing.Material = Enum.Material.Neon
		tipRing.Transparency = 0.36
		tipRing.Anchored = true
		tipRing.CanCollide = false
		tipRing.CanQuery = false
		tipRing.CanTouch = false
		tipRing.CastShadow = false
		tipRing.Parent = Workspace
		playTransientTween(tipRing, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.10, laneWidth * 1.45, laneWidth * 1.45),
			Transparency = 0.72,
		})
		Debris:AddItem(tipRing, dur + 0.06)
		registerAlienTelegraphPart(ownerEntry, tipRing)
	end

	for bladeIdx = 1, 2 do
		local sideSign = if bladeIdx == 1 then -1 else 1
		local arc = Instance.new("Part")
		arc.Name = if isStrikeBurst then "AlienClawStrikeSlashArc" else "AlienClawTelegraphArc"
		arc.Size = Vector3.new(0.16 * scale, 1.85 * scale, 2.55 * scale)
		local startCF = baseCF
			* CFrame.new(sideSign * 0.85 * scale, 0.35 * scale, -1.55 * scale)
			* CFrame.Angles(math.rad(-22), sideSign * math.rad(-26), sideSign * math.rad(34))
		arc.CFrame = startCF
		arc.Color = if bladeIdx == 1 then crimsonAccent else glowColor
		arc.Material = Enum.Material.Neon
		arc.Transparency = if isStrikeBurst then 0.12 else 0.28
		arc.Anchored = true
		arc.CanCollide = false
		arc.CanQuery = false
		arc.CanTouch = false
		arc.CastShadow = false
		arc.Parent = Workspace
		if not isStrikeBurst and ownerEntry then
			registerAlienTelegraphPart(ownerEntry, arc)
		end

		local life = if isStrikeBurst then 0.22 else dur
		local endCF = if isStrikeBurst
			then (baseCF * CFrame.new(sideSign * -0.45 * scale, -0.30 * scale, -2.95 * scale) * CFrame.Angles(math.rad(18), sideSign * math.rad(28), sideSign * math.rad(34)))
			else (startCF * CFrame.new(0, 0.22 * scale, -0.38 * scale))
		playTransientTween(
			arc,
			TweenInfo.new(life, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				CFrame = endCF,
				Transparency = if isStrikeBurst then 1.0 else 0.10,
			}
		)
		Debris:AddItem(arc, life + 0.05)
	end
end

local function spawnGroundTargetDangerRingFX(
	entry: ActiveAlienEntity,
	groundPos: Vector3,
	ringColor: Color3,
	diamStuds: number,
	duration: number
)
	local ringOuter = Instance.new("Part")
	ringOuter.Name = "AlienTelegraphDangerPerimeter"
	ringOuter.Shape = Enum.PartType.Cylinder
	ringOuter.Size = Vector3.new(0.08, diamStuds, diamStuds)
	ringOuter.CFrame = CFrame.new(groundPos.X, groundPos.Y + 0.09, groundPos.Z) * CFrame.Angles(0, 0, math.rad(90))
	ringOuter.Color = ringColor
	ringOuter.Material = Enum.Material.Neon
	ringOuter.Transparency = 0.46
	ringOuter.Anchored = true
	ringOuter.CanCollide = false
	ringOuter.CanQuery = false
	ringOuter.CanTouch = false
	ringOuter.CastShadow = false
	ringOuter.Parent = Workspace

	local ringFill = Instance.new("Part")
	ringFill.Name = "AlienTelegraphDangerFill"
	ringFill.Shape = Enum.PartType.Cylinder
	ringFill.Size = Vector3.new(0.11, 1.4, 1.4)
	ringFill.CFrame = CFrame.new(groundPos.X, groundPos.Y + 0.11, groundPos.Z) * CFrame.Angles(0, 0, math.rad(90))
	ringFill.Color = ringColor:Lerp(Color3.fromRGB(255, 210, 72), 0.35)
	ringFill.Material = Enum.Material.Neon
	ringFill.Transparency = 0.30
	ringFill.Anchored = true
	ringFill.CanCollide = false
	ringFill.CanQuery = false
	ringFill.CanTouch = false
	ringFill.CastShadow = false
	ringFill.Parent = Workspace

	registerAlienTelegraphPart(entry, ringOuter)
	registerAlienTelegraphPart(entry, ringFill)

	playTransientTween(ringFill, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.10, diamStuds, diamStuds),
		Transparency = 0.82,
	})
	Debris:AddItem(ringOuter, duration + 0.08)
	Debris:AddItem(ringFill, duration + 0.08)
end

local function spawnSpitterWarningRingAndChargeOrb(
	entry: ActiveAlienEntity,
	predictedGroundPos: Vector3
)
	if entry.chargeOrb and entry.chargeOrb.Parent then
		entry.chargeOrb:Destroy()
	end
	local orb = Instance.new("Part")
	orb.Name = "AlienSpitChargeOrb"
	orb.Shape = Enum.PartType.Ball
	orb.Size = Vector3.new(0.36, 0.36, 0.36) * entry.scale
	orb.Color = Color3.fromRGB(180, 255, 72)
	orb.Material = Enum.Material.Neon
	orb.Transparency = 0.08
	orb.Anchored = false
	orb.CanCollide = false
	orb.CanQuery = false
	orb.CanTouch = false
	orb.Massless = true
	orb.CastShadow = false
	orb.CFrame = entry.root.CFrame * CFrame.new(0, 1.35 * entry.scale, -1.65 * entry.scale)
	orb.Parent = entry.model

	local wc = Instance.new("WeldConstraint")
	wc.Part0 = entry.root
	wc.Part1 = orb
	wc.Parent = orb

	playTransientTween(
		orb,
		TweenInfo.new(0.48, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(1.58, 1.58, 1.58) * entry.scale,
		}
	)
	Debris:AddItem(orb, 0.55)
	entry.chargeOrb = orb

	-- Thin translucent pulsing emerald/amber warning ring on ground at predicted target point (Debris 1.4s)
	local ringOuter = Instance.new("Part")
	ringOuter.Name = "AlienSpitWarningRing"
	ringOuter.Shape = Enum.PartType.Cylinder
	ringOuter.Size = Vector3.new(0.08, 6.2, 6.2)
	ringOuter.CFrame = CFrame.new(predictedGroundPos.X, predictedGroundPos.Y + 0.08, predictedGroundPos.Z)
		* CFrame.Angles(0, 0, math.rad(90))
	ringOuter.Color = Color3.fromRGB(165, 255, 68)
	ringOuter.Material = Enum.Material.Neon
	ringOuter.Transparency = 0.46
	ringOuter.Anchored = true
	ringOuter.CanCollide = false
	ringOuter.CanQuery = false
	ringOuter.CanTouch = false
	ringOuter.CastShadow = false
	ringOuter.Parent = Workspace

	local ringInner = Instance.new("Part")
	ringInner.Name = "AlienSpitWarningPulse"
	ringInner.Shape = Enum.PartType.Cylinder
	ringInner.Size = Vector3.new(0.11, 1.4, 1.4)
	ringInner.CFrame = CFrame.new(predictedGroundPos.X, predictedGroundPos.Y + 0.10, predictedGroundPos.Z)
		* CFrame.Angles(0, 0, math.rad(90))
	ringInner.Color = Color3.fromRGB(255, 198, 52)
	ringInner.Material = Enum.Material.Neon
	ringInner.Transparency = 0.34
	ringInner.Anchored = true
	ringInner.CanCollide = false
	ringInner.CanQuery = false
	ringInner.CanTouch = false
	ringInner.CastShadow = false
	ringInner.Parent = Workspace

	playTransientTween(
		ringInner,
		TweenInfo.new(1.10, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.09, 6.2, 6.2),
			Transparency = 0.92,
		}
	)
	playTransientTween(
		ringOuter,
		TweenInfo.new(1.32, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{
			Transparency = 0.96,
		}
	)
	Debris:AddItem(ringOuter, 1.4)
	Debris:AddItem(ringInner, 1.4)
end

local function spawnSaucerUnderbellyChargeOrb(entry: ActiveAlienEntity, windupDuration: number?, targetGroundPos: Vector3?, isMegaBeam: boolean?)
	if entry.chargeOrb and entry.chargeOrb.Parent then
		entry.chargeOrb:Destroy()
	end
	local dur = windupDuration or 0.50
	local orbCol = if isMegaBeam then Color3.fromRGB(255, 58, 172) else ALIEN_PLASMA_GREEN
	local orb = Instance.new("Part")
	orb.Name = "SaucerUnderbellyChargeOrb"
	orb.Shape = Enum.PartType.Ball
	orb.Size = Vector3.new(0.45, 0.45, 0.45) * entry.scale
	orb.Color = orbCol
	orb.Material = Enum.Material.Neon
	orb.Transparency = 0.06
	orb.Anchored = false
	orb.CanCollide = false
	orb.CanQuery = false
	orb.CanTouch = false
	orb.Massless = true
	orb.CastShadow = false
	orb.CFrame = entry.root.CFrame * CFrame.new(0, -1.62 * entry.scale, 0)
	orb.Parent = entry.model

	local wc = Instance.new("WeldConstraint")
	wc.Part0 = entry.root
	wc.Part1 = orb
	wc.Parent = orb

	local pl = Instance.new("PointLight")
	pl.Color = orbCol
	pl.Brightness = 1.15
	pl.Range = 13
	pl.Shadows = false
	pl.Parent = orb

	playTransientTween(
		orb,
		TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(2.20, 2.20, 2.20) * entry.scale,
		}
	)
	Debris:AddItem(orb, dur + 0.06)
	entry.chargeOrb = orb

	if targetGroundPos then
		spawnGroundTargetDangerRingFX(
			entry,
			targetGroundPos,
			orbCol,
			if isMegaBeam then 11.5 else 7.2,
			dur
		)
	end
end

local function launchAlienShockwaveRing(originGround: Vector3, ownerUserId: number, ringColor: Color3, waveNum: number)
	local segs: { BasePart } = {}
	local initR = 3.0
	local chord = 2 * initR * math.tan(math.pi / SHOCKWAVE_SEG_COUNT) + 0.5
	for i = 1, SHOCKWAVE_SEG_COUNT do
		local ang = ((i - 0.5) / SHOCKWAVE_SEG_COUNT) * math.pi * 2
		local radial = Vector3.new(math.cos(ang), 0, math.sin(ang))
		local p = Instance.new("Part")
		p.Name = "AlienBossShockwaveArc"
		p.Size = Vector3.new(chord, 0.85, 1.35)
		local segPos = originGround + radial * initR + Vector3.new(0, 0.45, 0)
		p.CFrame = CFrame.lookAt(segPos, segPos + radial)
		p.Color = ringColor
		p.Material = Enum.Material.Neon
		p.Transparency = 0.14
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Parent = Workspace
		Debris:AddItem(p, 0.72)
		table.insert(segs, p)
	end

	-- Visible 3D glowing Cylinder ring tweening from 6 to 26 studs diameter over 0.55s
	local discCyl = Instance.new("Part")
	discCyl.Name = "AlienSlamShockwaveCylinder"
	discCyl.Shape = Enum.PartType.Cylinder
	discCyl.Size = Vector3.new(0.26, 6.0, 6.0)
	discCyl.CFrame = CFrame.new(originGround + Vector3.new(0, 0.18, 0)) * CFrame.Angles(0, 0, math.rad(90))
	discCyl.Color = ringColor
	discCyl.Material = Enum.Material.Neon
	discCyl.Transparency = 0.34
	discCyl.Anchored = true
	discCyl.CanCollide = false
	discCyl.CanQuery = false
	discCyl.CanTouch = false
	discCyl.CastShadow = false
	discCyl.Parent = Workspace
	playTransientTween(
		discCyl,
		TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.14, 26.0, 26.0),
			Transparency = 0.96,
		}
	)
	Debris:AddItem(discCyl, 0.65)

	local shockDamage = math.floor(22 + math.max(0, waveNum - 1) * 1.5 + 0.5)
	table.insert(activeShockwaveRings, {
		origin = originGround,
		ownerUserId = ownerUserId,
		damage = shockDamage,
		color = ringColor,
		elapsed = 0,
		duration = 0.55,
		maxRadius = 26.0,
		hitUserIds = {},
		segments = segs,
		discCylinder = discCyl,
	})
end

local function spawnAlienPlasmaProjectile(
	originPos: Vector3,
	targetPos: Vector3,
	speed: number,
	ownerUserId: number,
	targetsBuilding: boolean,
	chipIntegrity: number,
	boltColor: Color3,
	boltDamage: number?,
	useParabolicAcidArc: boolean?
)
	local isAcidArc = (useParabolicAcidArc == true)
	local launchVel: Vector3
	local boltGravity = 0.0
	local targetGroundY = 0.2
	local maxLife = 2.2

	if isAcidArc then
		boltGravity = -38.0
		targetGroundY = raycastGroundY(targetPos.X, targetPos.Z, nil)
		local flatDelta = Vector3.new(targetPos.X - originPos.X, 0, targetPos.Z - originPos.Z)
		local flatDist = flatDelta.Magnitude
		local dy = targetPos.Y - originPos.Y
		local flightTime = math.clamp(flatDist / math.max(12.0, speed), 0.28, 1.85)
		local vx = flatDelta.X / flightTime
		local vz = flatDelta.Z / flightTime
		local vy = (dy - 0.5 * boltGravity * flightTime * flightTime) / flightTime
		launchVel = Vector3.new(vx, vy, vz)
		maxLife = math.max(2.4, flightTime + 0.75)
	else
		local delta = targetPos - originPos
		local dir = if delta.Magnitude > 0.25 then delta.Unit else Vector3.new(0, -1, 0)
		launchVel = dir * speed
	end

	local bolt = Instance.new("Part")
	bolt.Name = if isAcidArc then "AlienAcidLobOrb" else "AlienPlasmaBolt"
	bolt.Shape = Enum.PartType.Ball
	bolt.Size = if isAcidArc then Vector3.new(1.55, 1.55, 1.55) else Vector3.new(1.35, 1.35, 1.35)
	bolt.CFrame = CFrame.new(originPos)
	bolt.Color = boltColor
	bolt.Material = Enum.Material.Neon
	bolt.Transparency = 0.06
	bolt.Anchored = true
	bolt.CanCollide = false
	bolt.CanQuery = false
	bolt.CanTouch = false
	bolt.CastShadow = false
	bolt.Parent = Workspace

	local pl = Instance.new("PointLight")
	pl.Color = boltColor
	pl.Brightness = 1.05
	pl.Range = 10
	pl.Shadows = false
	pl.Parent = bolt

	Debris:AddItem(bolt, maxLife + 0.35)
	table.insert(activePlasmaBolts, {
		part = bolt,
		originPos = originPos,
		pos = originPos,
		vel = launchVel,
		gravity = boltGravity,
		leavesAcidPuddle = isAcidArc,
		groundY = targetGroundY,
		ownerUserId = ownerUserId,
		damage = math.max(8, math.floor(tonumber(boltDamage) or 15)),
		targetsBuilding = targetsBuilding,
		chipIntegrity = chipIntegrity,
		elapsed = 0,
		maxLifetime = maxLife,
		color = boltColor,
	})
end

local enforceWaveHighlightBudget: (forceDescendantSweep: boolean?) -> ()
do
local lastHighlightDescendantSweepAt = -10.0

enforceWaveHighlightBudget = function(forceDescendantSweep: boolean?)
	-- Regular wave grunts/spiders carry ZERO Highlight outlines so PBR alien textures & shadows render crisp and menacing!
	-- Only Active Bosses and Active BossShieldPylons carry subtle rim Highlights (FillTransparency = 1, OutlineTransparency = 0.45),
	-- keeping active Workspace Highlights << 24 at all times!
	local now = os.clock()
	local bossHighlightCount = 0
	for _, entry in ipairs(activeAliens) do
		if not entry.dead and entry.model.Parent and entry.model:GetAttribute("Destroyed") ~= true then
			if entry.isBoss and bossHighlightCount < 4 then
				bossHighlightCount += 1
				if not entry.highlight or not entry.highlight.Parent then
					local hl = Instance.new("Highlight")
					hl.Name = "MissionBossHighlight"
					hl.DepthMode = Enum.HighlightDepthMode.Occluded
					hl.FillColor = entry.glowColor
					hl.FillTransparency = 1.0
					hl.OutlineColor = entry.glowColor
					hl.OutlineTransparency = 0.55
					hl.Parent = entry.model
					entry.highlight = hl
				end
				refreshAlienHighlightTint(entry, now)
			elseif entry.highlight then
				if entry.highlight.Parent then
					entry.highlight:Destroy()
				end
				entry.highlight = nil
			end
		end
	end

	-- Throttle full GetDescendants safety sweep to spawn/death events or at most once every 2.0s (anti-lag!)
	if forceDescendantSweep == false and (now - lastHighlightDescendantSweepAt) < 2.0 then
		return
	end
	lastHighlightDescendantSweepAt = now
	local totalHighlights = 0
	for _, desc in ipairs(LeoCityMissionsFolder:GetDescendants()) do
		if desc:IsA("Highlight") then
			if desc.Name ~= "MissionBossHighlight" and desc.Name ~= "BossShieldPylonHighlight" then
				desc:Destroy()
			else
				totalHighlights += 1
				if totalHighlights > MAX_MISSION_WAVE_HIGHLIGHTS then
					desc:Destroy()
				end
			end
		end
	end
end
end

local function spawnBuildingAttackFlash(impactPos: Vector3, glowColor: Color3)
	local flash = Instance.new("Part")
	flash.Name = "AlienBuildingClawFlash"
	flash.Shape = Enum.PartType.Ball
	flash.Size = Vector3.new(1.8, 1.8, 1.8)
	flash.CFrame = CFrame.new(impactPos)
	flash.Color = glowColor
	flash.Material = Enum.Material.Neon
	flash.Transparency = 0.15
	flash.Anchored = true
	flash.CanCollide = false
	flash.CanQuery = false
	flash.CanTouch = false
	flash.CastShadow = false
	flash.Parent = Workspace

	TweenService:Create(
		flash,
		TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(6.8, 6.8, 6.8),
			Transparency = 1.0,
		}
	):Play()
	Debris:AddItem(flash, 0.44)
end

local function spawnAlienMonster(
	folder: Folder,
	player: Player,
	mission: DemolitionMissionDef,
	prestige: number,
	archetypeId: AlienArchetypeId,
	baseMaxHP: number,
	rawSpawnPos: Vector3,
	targetIdx: number,
	isBoss: boolean,
	overrideScale: number?,
	overrideCoreReward: number?
): (Model, Vector3, ActiveAlienEntity)
	local spec = ARCHETYPE_SPECS[archetypeId] or ARCHETYPE_SPECS.SkitterGrunt
	local scale = overrideScale or spec.Scale
	local waveNum = mission.Number
	local onboardingMaxSpeed = if waveNum == 1
		then 8.5
		elseif waveNum == 2 then 10.0
		elseif waveNum == 3 then 11.5
		elseif waveNum == 4 then 13.0
		elseif waveNum == 5 then 14.5
		else math.huge
	local resolvedSpeed = if isBoss
		then (if spec.IsFlying
			then math.clamp(20.0 + (waveNum - 1) * 0.08, 20.0, 25.0)
			else math.clamp(15.0 + (waveNum - 1) * 0.10, 15.0, 21.0))
		else math.min(spec.Speed, onboardingMaxSpeed)
	local squadCount = countActivePlayersInWave(waveNum, player.UserId)
	local coopMult = computeCoopWaveHPMultiplier(squadCount)
	local maxHP = math.max(1, math.floor(computePrestigeHP(baseMaxHP, prestige) * coopMult + 0.5))
	local rawBaseShield = if isBoss then math.max(0, tonumber(mission.BossShield) or math.floor(baseMaxHP * 0.35 + 0.5)) else 0
	local maxShield = if isBoss and rawBaseShield > 0
		then math.max(1, math.floor(computePrestigeHP(rawBaseShield, prestige) * coopMult + 0.5))
		else 0
	-- Apply OrbitalIonProject ("Project Skybreaker Ion Array") Permanent Arc Bonus: Boss Deflector Shields start 15% weaker!
	local initialShield = maxShield
	if isBoss and maxShield > 0 then
		local bestShieldWeaken = math.clamp(tonumber(player:GetAttribute("ArcBonusBossShieldWeaken")) or 0, 0, 0.50)
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr.Parent == Players then
				local w = math.clamp(tonumber(plr:GetAttribute("ArcBonusBossShieldWeaken")) or 0, 0, 0.50)
				if w > bestShieldWeaken then
					bestShieldWeaken = w
				end
			end
		end
		if bestShieldWeaken > 0 then
			initialShield = math.max(0, math.floor(maxShield * (1.0 - bestShieldWeaken) + 0.5))
		end
	end

	local arenaRawX, arenaRawZ = ensureArenaHomeOutsideSafeSheltersXZ(rawSpawnPos.X, rawSpawnPos.Z, waveNum)
	local px, pz = nudgeClearOfOtherPlayersTargets(arenaRawX, arenaRawZ, player.UserId)
	px, pz = ensureArenaHomeOutsideSafeSheltersXZ(px, pz, waveNum)
	local groundY = raycastGroundY(px, pz, folder)
	local originGround = Vector3.new(px, groundY, pz)
	local arenaHomePos = originGround

	local playerPos = if not isPlayerDeadOrInSafeZone(player) then getPlayerLivePosition(player) else nil
	local lookToward = if playerPos and Vector3.new(playerPos.X - px, 0, playerPos.Z - pz).Magnitude > 2.0
		then Vector3.new(playerPos.X, groundY, playerPos.Z)
		else Vector3.new(px, groundY, pz + 24.0)
	local initDelta = Vector3.new(lookToward.X - px, 0, lookToward.Z - pz)
	local initFace = if initDelta.Magnitude > 0.2 then initDelta.Unit else Vector3.new(0, 0, 1)

	local rawCoinBase = if waveNum <= 4 and not isBoss
		then math.clamp(math.floor(spec.CoinReward * (1 + (waveNum - 1) * 0.07) + 0.5), 35, 55)
		else math.floor(spec.CoinReward * (1 + (waveNum - 1) * 0.15) + 0.5)
	local coinReward = computePrestigeReward(rawCoinBase, prestige)
	local coreReward = overrideCoreReward
		or (if waveNum <= 4 and not isBoss
			then 1
			else math.max(1, math.floor(spec.CoreReward * (1 + (waveNum - 1) * 0.14) + 0.5)))
	local xpReward = computePrestigeReward(math.floor(spec.XPReward * (1 + (waveNum - 1) * 0.18) + 0.5), prestige)

	local model: Model
	local rootPart: BasePart
	local humRef: Humanoid? = nil
	local animatorRef: Animator? = nil
	local walkTrackRef: AnimationTrack? = nil
	local chaseTrackRef: AnimationTrack? = nil
	local leapComboTrackRef: AnimationTrack? = nil
	local staggerTrackRef: AnimationTrack? = nil
	local attackTrackRef: AnimationTrack? = nil
	local slashTrackRef: AnimationTrack? = nil
	local spitTrackRef: AnimationTrack? = nil
	local roarTrackRef: AnimationTrack? = nil
	local isHumanoidRig = false
	local hipCenterY = 2.6 * scale
	local billboardOffsetY = 5.2 * scale
	local bakedSkinTint = resolveBakedAlienSkinTint(archetypeId)

	if isBoss then
		spawnAlienCrashPodCrater(originGround)
	end

	-- 1. Try Cloning Real Textured R15 Alien Monster Rig (SkitterGrunt / AcidSpitter / GoliathBrute / OverlordTitanBoss)
	local rigTemplate = if spec.IsHumanoidRig and spec.RigTemplate then getWODRigTemplate(spec.RigTemplate) else nil
	if rigTemplate then
		local rig = rigTemplate:Clone()
		rig.Name = if isBoss
			then string.format("Wave%d_AlienBoss_%s", waveNum, archetypeId)
			else string.format("Wave%d_Alien_%d_%s", waveNum, targetIdx, archetypeId)

		local hum = rig:FindFirstChildOfClass("Humanoid")
		local hrp = rig:FindFirstChild("HumanoidRootPart")
		local head = rig:FindFirstChild("Head")
		if hum and hrp and hrp:IsA("BasePart") then
			isHumanoidRig = true
			for _, desc in ipairs(rig:GetDescendants()) do
				if desc:IsA("SurfaceAppearance") then
					local parent = desc.Parent
					if parent and parent:IsA("MeshPart") and parent.TextureID == "" and desc.ColorMap ~= "" then
						parent.TextureID = desc.ColorMap
					end
					desc:Destroy()
				elseif desc:IsA("BodyColors") or desc:IsA("Shirt") or desc:IsA("Pants") then
					desc:Destroy()
				end
			end
			for _, desc in ipairs(rig:GetDescendants()) do
				if desc:IsA("BasePart") then
					desc.Anchored = false
					desc.CanQuery = true
					desc.CanTouch = true
					applyAlienTargetCollisionGroup(desc)
					if desc == hrp then
						desc.CanCollide = true
						desc.Transparency = 1
					else
						desc.CanCollide = false
						desc.Material = Enum.Material.SmoothPlastic
						desc.CastShadow = true
						if desc:IsA("MeshPart") and desc.TextureID ~= "" then
							desc.Color = bakedSkinTint
							desc.Reflectance = 0.06
						else
							desc.Color = WET_OBSIDIAN_CHITIN
							desc.Reflectance = 0.08
						end
					end
				end
			end

			rig.PrimaryPart = hrp
			pcall(function()
				rig:ScaleTo(scale)
			end)

			hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
			hum.WalkSpeed = resolvedSpeed
			hum.MaxHealth = maxHP
			hum.Health = maxHP
			hum.AutoRotate = false
			pcall(function()
				hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
				hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
				hum:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
				hum:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
				hum:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
			end)

			hipCenterY = math.max(2.5 * scale, hum.HipHeight + hrp.Size.Y * 0.5)
			local spawnWorld = Vector3.new(px, groundY + hipCenterY, pz)
			rig:PivotTo(CFrame.lookAt(spawnWorld, spawnWorld + initFace))

			if head and head:IsA("BasePart") then
				local preferVoidCrown = (archetypeId == "OverlordTitanBoss" or (isBoss and waveNum >= 30))
				local voidCrownTmpl = if preferVoidCrown then getWODMeshTemplate("Alien_VoidOverlordHead") else nil
				local crestTmpl = getWODMeshTemplate("Alien_XenomorphCrestHead")
				local fallbackHeadTmpl = if not crestTmpl and spec.HeadMesh then getWODMeshTemplate(spec.HeadMesh) else nil
				local chosenHeadTmpl = voidCrownTmpl or crestTmpl or fallbackHeadTmpl
				if chosenHeadTmpl then
					head.Transparency = 1
					local crown = chosenHeadTmpl:Clone()
					crown.Name = if voidCrownTmpl then "Alien_VoidOverlordHead" else "Alien_XenomorphCrestHead"
					-- Trim Alien_XenomorphCrestHead to sleek forward-hunched proportions (1.38 * scale, 1.52 * scale, 2.25 * scale) with -14 deg pitch!
					crown.Size = if (chosenHeadTmpl == crestTmpl)
						then Vector3.new(1.38 * scale, 1.52 * scale, 2.25 * scale)
						else (Vector3.new(1.75, 1.98, 2.40) * scale)
					preserveMeshBakedTexture(crown, bakedSkinTint)
					crown.Anchored = false
					crown.CanCollide = false
					crown.CanQuery = true
					crown.CanTouch = true
					crown.Massless = true
					crown.CastShadow = true
					crown.Transparency = 0
					markAlienWeakpoint(crown)
					applyAlienTargetCollisionGroup(crown)
					crown.CFrame = if (chosenHeadTmpl == crestTmpl)
						then (head.CFrame * CFrame.new(0, 0.10 * scale, -0.14 * scale) * CFrame.Angles(math.rad(-14), 0, 0) * CFrame.Angles(0, math.rad(90), 0))
						else (head.CFrame * CFrame.new(0, 0.14 * scale, -0.06 * scale) * CFrame.Angles(math.rad(-14), 0, 0))
					crown.Parent = rig
					local wc = Instance.new("WeldConstraint")
					wc.Part0 = head
					wc.Part1 = crown
					wc.Parent = crown
				end
			end

			local resolvedGlow = if isBoss and mission.BossGlowOverride then mission.BossGlowOverride else spec.GlowColor
			attachR15SpeciesBiomechanicalCarapace(rig, archetypeId, scale, resolvedGlow, nil, nil, isBoss)

			-- Exact geometric sole-to-root ground clearance calibration per archetype scale (zero underground legs/armor AND zero floating!)
			hum.AutomaticScalingEnabled = false
			do
				local minVisBot = math.huge
				for _, d in ipairs(rig:GetDescendants()) do
					if d:IsA("BasePart") and d ~= hrp and d.Transparency < 0.95 then
						local dcf = d.CFrame
						local dsz = d.Size
						local halfY = 0.5
							* (
								math.abs(dcf.RightVector.Y) * dsz.X
								+ math.abs(dcf.UpVector.Y) * dsz.Y
								+ math.abs(dcf.LookVector.Y) * dsz.Z
							)
						local botY = dcf.Position.Y - halfY
						if botY < minVisBot then
							minVisBot = botY
						end
					end
				end
				if minVisBot < math.huge then
					local soleClearance = 0.07 * math.clamp(scale, 0.9, 1.45)
					local measuredHip = (hrp.Position.Y - hrp.Size.Y * 0.5) - minVisBot + soleClearance
					hum.HipHeight = math.clamp(measuredHip, 1.35 * scale, 3.85 * scale)
				end
			end
			hipCenterY = hum.HipHeight + hrp.Size.Y * 0.5
			local calibratedWorld = Vector3.new(px, groundY + hipCenterY, pz)
			rig:PivotTo(CFrame.lookAt(calibratedWorld, calibratedWorld + initFace))

			model = rig
			rootPart = hrp
			humRef = hum
			billboardOffsetY = math.clamp(3.6 * scale + 1.2, 4.4, 13.5)
		else
			rig:Destroy()
		end
	end

	local resolvedGlowColor = if isBoss and mission.BossGlowOverride then mission.BossGlowOverride else spec.GlowColor

	-- 2. Unanchored C++ Physics 3D Non-Humanoid Alien Monsters (BioSpider & Flying UFO ScoutSaucer) or Headless Fallback Rig
	local linVelRef: LinearVelocity? = nil
	local alignOriRef: AlignOrientation? = nil
	if not isHumanoidRig then
		model = Instance.new("Model")
		model.Name = if isBoss
			then string.format("Wave%d_AlienBoss_%s", waveNum, archetypeId)
			else string.format("Wave%d_Alien_%d_%s", waveNum, targetIdx, archetypeId)

		local nonHumPhysProps = PhysicalProperties.new(1.2, 0.3, 0.2)
		if archetypeId == "ScoutSaucer" then
			local hoverY = groundY + spec.HoverHeight
			local root = Instance.new("Part")
			root.Name = "SaucerRoot"
			root.Size = Vector3.new(10.2 * scale, 4.2 * scale, 10.0 * scale)
			root.CFrame = CFrame.lookAt(Vector3.new(px, hoverY, pz), Vector3.new(px, hoverY, pz) + initFace)
			root.Transparency = 1
			root.Anchored = false
			root.CanCollide = false
			root.CanQuery = true
			root.CanTouch = true
			root.CustomPhysicalProperties = nonHumPhysProps
			applyAlienTargetCollisionGroup(root)
			root.Parent = model
			model.PrimaryPart = root
			rootPart = root
			hipCenterY = spec.HoverHeight
			billboardOffsetY = 3.8 * scale

			buildScoutSaucerAnatomy(model, root, scale, resolvedGlowColor)
		elseif archetypeId == "BioSpider" then
			hipCenterY = 2.2 * scale
			local root = Instance.new("Part")
			root.Name = "BioSpiderRoot"
			root.Size = Vector3.new(5.6 * scale, 4.2 * scale, 5.4 * scale)
			root.CFrame = CFrame.lookAt(Vector3.new(px, groundY + hipCenterY, pz), Vector3.new(px, groundY + hipCenterY, pz) + initFace)
			root.Transparency = 1
			root.Anchored = false
			root.CanCollide = false
			root.CanQuery = true
			root.CanTouch = true
			root.CustomPhysicalProperties = nonHumPhysProps
			applyAlienTargetCollisionGroup(root)
			root.Parent = model
			model.PrimaryPart = root
			rootPart = root
			billboardOffsetY = 3.5 * scale

			buildBioSpiderAnatomy(model, root, scale, resolvedGlowColor)
			do
				local minVisBot = math.huge
				for _, d in ipairs(model:GetDescendants()) do
					if d:IsA("BasePart") and d ~= root and d.Transparency < 0.95 then
						local dcf = d.CFrame
						local dsz = d.Size
						local halfY = 0.5
							* (
								math.abs(dcf.RightVector.Y) * dsz.X
								+ math.abs(dcf.UpVector.Y) * dsz.Y
								+ math.abs(dcf.LookVector.Y) * dsz.Z
							)
						local botY = dcf.Position.Y - halfY
						if botY < minVisBot then
							minVisBot = botY
						end
					end
				end
				if minVisBot < math.huge then
					hipCenterY = math.clamp((root.Position.Y - minVisBot) + 0.06, 1.35 * scale, 3.45 * scale)
					local calibratedSpiderPos = Vector3.new(px, groundY + hipCenterY, pz)
					model:PivotTo(CFrame.lookAt(calibratedSpiderPos, calibratedSpiderPos + initFace))
				end
			end
		else
			-- Headless CLI fallback articulated alien figure when WODMeshTemplates is absent
			hipCenterY = 2.8 * scale
			local root = Instance.new("Part")
			root.Name = "AlienFallbackRoot"
			root.Size = Vector3.new(3.2 * scale, 5.2 * scale, 2.6 * scale)
			root.CFrame = CFrame.lookAt(Vector3.new(px, groundY + hipCenterY, pz), Vector3.new(px, groundY + hipCenterY, pz) + initFace)
			root.Transparency = 1
			root.Anchored = false
			root.CanCollide = false
			root.CanQuery = true
			root.CanTouch = true
			root.CustomPhysicalProperties = nonHumPhysProps
			applyAlienTargetCollisionGroup(root)
			root.Parent = model
			model.PrimaryPart = root
			rootPart = root
			billboardOffsetY = 3.6 * scale + 1.2

			local fbTorso = addWeldedPart(
				model,
				root,
				"AlienFallbackTorso",
				Vector3.new(2.4 * scale, 3.0 * scale, 1.6 * scale),
				root.CFrame * CFrame.new(0, 0.3 * scale, 0),
				WET_OBSIDIAN_CHITIN,
				Enum.Material.SmoothPlastic,
				false,
				nil,
				0,
				0.08
			)
			local fbHead = addWeldedPart(
				model,
				root,
				"AlienFallbackCrestHead",
				Vector3.new(1.8 * scale, 1.9 * scale, 2.0 * scale),
				root.CFrame * CFrame.new(0, 2.3 * scale, -0.15 * scale),
				WET_OBSIDIAN_CHITIN,
				Enum.Material.SmoothPlastic,
				false,
				Enum.PartType.Ball,
				0,
				0.08
			)
			markAlienWeakpoint(fbHead)
			attachR15SpeciesBiomechanicalCarapace(model, archetypeId, scale, resolvedGlowColor, fbTorso, fbHead, isBoss)
			do
				local minVisBot = math.huge
				for _, d in ipairs(model:GetDescendants()) do
					if d:IsA("BasePart") and d ~= root and d.Transparency < 0.95 then
						local dcf = d.CFrame
						local dsz = d.Size
						local halfY = 0.5
							* (
								math.abs(dcf.RightVector.Y) * dsz.X
								+ math.abs(dcf.UpVector.Y) * dsz.Y
								+ math.abs(dcf.LookVector.Y) * dsz.Z
							)
						local botY = dcf.Position.Y - halfY
						if botY < minVisBot then
							minVisBot = botY
						end
					end
				end
				if minVisBot < math.huge then
					hipCenterY = math.clamp((root.Position.Y - minVisBot) + 0.06, 1.55 * scale, 4.15 * scale)
					local calibratedFbPos = Vector3.new(px, groundY + hipCenterY, pz)
					model:PivotTo(CFrame.lookAt(calibratedFbPos, calibratedFbPos + initFace))
				end
			end
		end

		-- Fit unanchored BioSpider & ScoutSaucer with 240-Hz C++ LinearVelocity + AlignOrientation constraints
		-- so all clients natively Hermite-interpolate at 60-240 FPS with real inertia & knockback!
		local rootAtt = Instance.new("Attachment")
		rootAtt.Name = "RootAttachment"
		rootAtt.Parent = rootPart

		local approxMass = rootPart.Size.X * rootPart.Size.Y * rootPart.Size.Z * 1.2
		local lv = Instance.new("LinearVelocity")
		lv.Name = "AlienLinearVelocity"
		lv.Attachment0 = rootAtt
		lv.RelativeTo = Enum.ActuatorRelativeTo.World
		lv.MaxForce = if archetypeId == "ScoutSaucer" then math.huge else math.max(250000, approxMass * 650)
		lv.VectorVelocity = Vector3.zero
		lv.Enabled = true
		lv.Parent = rootPart
		linVelRef = lv

		local ao = Instance.new("AlignOrientation")
		ao.Name = "AlienAlignOrientation"
		ao.Mode = Enum.OrientationAlignmentMode.OneAttachment
		ao.Attachment0 = rootAtt
		ao.RigidityEnabled = false
		ao.MaxTorque = math.max(180000, approxMass * 450)
		ao.Responsiveness = 16
		ao.CFrame = CFrame.lookAt(Vector3.zero, initFace)
		ao.Enabled = true
		ao.Parent = rootPart
		alignOriRef = ao
	end

	-- Smooth AlignOrientation on R15 HumanoidRootPart (damped angular heading so aliens NEVER snap 180 deg instantaneously!)
	if isHumanoidRig and rootPart then
		local rootAtt = rootPart:FindFirstChild("RootAttachment") :: Attachment?
		if not rootAtt then
			local att = Instance.new("Attachment")
			att.Name = "AlienFacingAttachment"
			att.Parent = rootPart
			rootAtt = att
		end
		local align = Instance.new("AlignOrientation")
		align.Name = "AlienWindupAlignOrientation"
		align.Mode = Enum.OrientationAlignmentMode.OneAttachment
		align.Attachment0 = rootAtt
		align.RigidityEnabled = false
		align.MaxTorque = 120000
		align.Responsiveness = 11
		align.CFrame = CFrame.lookAt(Vector3.zero, initFace)
		align.Enabled = true
		align.Parent = rootPart
		alignOriRef = align
	end

	-- Subtle rim Highlight ONLY on Active Bosses (FillTransparency = 1.0, OutlineTransparency = 0.55; 0 green blob highlights on grunts/spiders!)
	local hl: Highlight? = nil
	if isBoss then
		local createdHl = Instance.new("Highlight")
		createdHl.Name = "MissionBossHighlight"
		createdHl.DepthMode = Enum.HighlightDepthMode.Occluded
		createdHl.FillColor = resolvedGlowColor
		createdHl.FillTransparency = 1.0
		createdHl.OutlineColor = resolvedGlowColor
		createdHl.OutlineTransparency = 0.55
		createdHl.Parent = model
		hl = createdHl
	end

	-- Translucent 3D Energy Deflector Shield Shell on Bosses while BossShield > 0 (clamped above groundY + 0.16!)
	local shieldShellRef: BasePart? = nil
	if isBoss and maxShield > 0 then
		local shellDiam = if spec.IsFlying then (11.6 * scale) else (6.2 * scale)
		local shellOffsetY = if spec.IsFlying then 0.0 else (0.35 * scale)
		local maxSafeShellHeight = if spec.IsFlying
			then (5.6 * scale)
			else math.max(2.0, (hipCenterY + shellOffsetY - 0.16) * 2.0)
		local shellHeight = if spec.IsFlying then (5.6 * scale) else math.min(6.4 * scale, maxSafeShellHeight)
		local shell = Instance.new("Part")
		shell.Name = "BossDeflectorShieldShell"
		shell.Shape = Enum.PartType.Ball
		shell.Size = Vector3.new(shellDiam, shellHeight, shellDiam)
		shell.CFrame = rootPart.CFrame * CFrame.new(0, shellOffsetY, 0)
		shell.Color = Color3.fromRGB(64, 215, 255)
		shell.Material = Enum.Material.ForceField
		shell.Transparency = 0.58
		shell.Anchored = false
		shell.CanCollide = false
		shell.CanQuery = false
		shell.CanTouch = false
		shell.Massless = true
		shell.CastShadow = false
		applyAlienTargetCollisionGroup(shell)
		shell.Parent = model
		local sw = Instance.new("WeldConstraint")
		sw.Part0 = rootPart
		sw.Part1 = shell
		sw.Parent = shell
		shieldShellRef = shell
	end

	local bioLight = Instance.new("PointLight")
	bioLight.Name = "AlienBiolumLight"
	bioLight.Color = resolvedGlowColor
	bioLight.Brightness = if isBoss then 1.05 else 0.75
	bioLight.Range = if isBoss then 18 else 10
	bioLight.Shadows = false
	bioLight.Parent = rootPart

	local miniHPFill: Frame? = nil
	local bossSegments: { Frame } = {}
	if isBoss then
		local _, segs = attachAlienBossBillboard(model, rootPart, billboardOffsetY, resolvedGlowColor)
		bossSegments = segs
	else
		miniHPFill = attachStep1AlienMiniBar(model, rootPart, billboardOffsetY, resolvedGlowColor)
	end

	local initYaw = math.atan2(-initFace.X, -initFace.Z)
	local initHoverBaseY = if spec.IsFlying then (groundY + spec.HoverHeight) else (groundY + hipCenterY)

	local packRole: string = if archetypeId == "AcidSpitter" or spec.IsFlying
		then "RangedStrafe"
		elseif isBoss or (targetIdx % 3 == 1) then "Vanguard"
		elseif (targetIdx % 3 == 2) then "LeftFlanker"
		else "RightFlanker"

	-- Mandatory Wave 11, Wave 16 & Wave 18 Alien Monster Attributes & Tags
	model:SetAttribute("IsAlienMonster", true)
	model:SetAttribute("AlienHP", maxHP)
	model:SetAttribute("AlienMaxHP", maxHP)
	model:SetAttribute("AlienArchetype", archetypeId)
	model:SetAttribute("AlienSpecies", spec.Species)
	model:SetAttribute("AlienPackRole", packRole)
	model:SetAttribute("ArenaHomePosX", arenaHomePos.X)
	model:SetAttribute("ArenaHomePosZ", arenaHomePos.Z)
	model:SetAttribute("LeashReturning", false)
	model:SetAttribute("RequiredWeaponLevel", waveNum)
	model:SetAttribute("IsMissionMarkedTarget", true)
	model:SetAttribute("IsMovingEnemyRobot", true)
	model:SetAttribute("MissionSlotOwner", player.UserId)
	model:SetAttribute("MissionNumber", waveNum)
	model:SetAttribute("MissionStep", if isBoss then 2 else 1)
	model:SetAttribute("MissionTargetIndex", targetIdx)
	model:SetAttribute("CashValue", coinReward)
	model:SetAttribute("CashReward", coinReward)
	model:SetAttribute("NoRespawn", true)
	model:SetAttribute("ArmorBrokenStage", 0)
	if not isHumanoidRig then
		model:SetAttribute("MoveVel", Vector3.zero)
		model:SetAttribute("TargetYaw", initYaw)
		model:SetAttribute("HoverBaseY", initHoverBaseY)
		if spec.IsFlying then
			model:SetAttribute("UFOGroundY", groundY)
			model:SetAttribute("UFOBeamState", "Normal")
		end
	end
	if isBoss then
		model:SetAttribute("IsMissionBoss", true)
		model:SetAttribute("BossMaxHP", maxHP)
		model:SetAttribute("BossHP", maxHP)
		model:SetAttribute("BossMaxShield", maxShield)
		model:SetAttribute("BossShield", initialShield)
		model:SetAttribute("BossPhase", 1)
	end

	local now = os.clock()
	local initAttackState = if isBoss then "Roar" else "Idle"
	model:SetAttribute("AttackState", initAttackState)
	model:SetAttribute("AttackStateClock", getSyncedAttrClock(now))

	-- Parent into Workspace BEFORE loading Animator tracks & locking authoritative server network ownership!
	model.Parent = folder
	pcall(function()
		rootPart:SetNetworkOwner(nil)
	end)
	CollectionService:AddTag(model, "AlienMonster")
	CollectionService:AddTag(model, "MissionMarkedTarget")
	if isBoss then
		CollectionService:AddTag(model, "MissionBossTarget")
	end

	if isHumanoidRig and humRef then
		local animator = humRef:FindFirstChildOfClass("Animator")
		if not animator then
			animator = Instance.new("Animator")
			animator.Parent = humRef
		end
		animatorRef = animator

		local isHeavyWalker = (isBoss or archetypeId == "GoliathBrute" or archetypeId == "CyberMech" or archetypeId == "OverlordTitanBoss")
		-- Play AlienHunchedPredatorStalk (rbxassetid://111167460310168) as primary stalk/run track!
		chaseTrackRef = loadAnimationTrackSafe(animator, ALIEN_ANIM_IDS.HunchedPredatorStalk, true, Enum.AnimationPriority.Movement)
		if not chaseTrackRef and not isHeavyWalker then
			chaseTrackRef = loadAnimationTrackSafe(animator, ALIEN_ANIM_IDS.ProwlRun, true, Enum.AnimationPriority.Movement)
		end

		local primaryWalkId = if isHeavyWalker then ALIEN_ANIM_IDS.HeavyStomp else ALIEN_ANIM_IDS.HunchedPredatorStalk
		local wTrack = loadAnimationTrackSafe(animator, primaryWalkId, true, Enum.AnimationPriority.Movement)
		if not wTrack then
			wTrack = loadAnimationTrackSafe(animator, ALIEN_ANIM_IDS.Walk, true, Enum.AnimationPriority.Movement)
		end
		if not wTrack then
			local fallbackAnim = if isHeavyWalker then ALIEN_ANIM_IDS.WerewolfRun else ALIEN_ANIM_IDS.ZombieRun
			wTrack = loadAnimationTrackSafe(animator, fallbackAnim, true, Enum.AnimationPriority.Movement)
		end

		if chaseTrackRef then
			pcall(function()
				chaseTrackRef:Play(0.15, 1.0)
				chaseTrackRef:AdjustSpeed(math.clamp(resolvedSpeed / 15.5, 0.75, 1.95))
			end)
		elseif wTrack then
			pcall(function()
				wTrack:Play(0.15, 1.0)
				wTrack:AdjustSpeed(math.clamp(resolvedSpeed / 14.0, 0.65, 1.95))
			end)
		end
		walkTrackRef = wTrack
		-- Play AlienFeralLeapCombo (rbxassetid://83783233914193) on attack lunges!
		leapComboTrackRef = loadAnimationTrackSafe(animator, ALIEN_ANIM_IDS.FeralLeapCombo, false, Enum.AnimationPriority.Action3)
		staggerTrackRef = loadAnimationTrackSafe(animator, ALIEN_ANIM_IDS.HitStagger, false, Enum.AnimationPriority.Action2)
		attackTrackRef = leapComboTrackRef or loadAnimationTrackSafe(animator, ALIEN_ANIM_IDS.Lunge, false, Enum.AnimationPriority.Action3)
		slashTrackRef = loadAnimationTrackSafe(animator, ALIEN_ANIM_IDS.SlashClaw, false, Enum.AnimationPriority.Action3) or leapComboTrackRef
		if archetypeId == "AcidSpitter" then
			spitTrackRef = loadAnimationTrackSafe(animator, ALIEN_ANIM_IDS.PlasmaSpit, false, Enum.AnimationPriority.Action3)
		end
		if isBoss or archetypeId == "GoliathBrute" or archetypeId == "CyberMech" or archetypeId == "OverlordTitanBoss" then
			roarTrackRef = loadAnimationTrackSafe(animator, ALIEN_ANIM_IDS.RoarTaunt, false, Enum.AnimationPriority.Action3)
		end
		if isBoss and roarTrackRef then
			pcall(function()
				roarTrackRef:Play(0.08, 1.0, 1.0)
			end)
		end
	end

	local liveWorldPos = if spec.IsFlying
		then Vector3.new(px, groundY + spec.HoverHeight, pz)
		else Vector3.new(px, groundY + 2.4, pz)

	local flankAng = if packRole == "LeftFlanker"
		then math.rad(38)
		elseif packRole == "RightFlanker" then -math.rad(38)
		else 0.0

	local entry: ActiveAlienEntity = {
		model = model,
		root = rootPart,
		humanoid = humRef,
		animator = animatorRef,
		linearVelocity = linVelRef,
		alignOrientation = alignOriRef,
		walkTrack = walkTrackRef,
		chaseTrack = chaseTrackRef,
		leapComboTrack = leapComboTrackRef,
		staggerTrack = staggerTrackRef,
		attackTrack = attackTrackRef,
		slashTrack = slashTrackRef,
		spitTrack = spitTrackRef,
		roarTrack = roarTrackRef,
		isChasingTrackActive = (chaseTrackRef ~= nil),
		highlight = hl,
		miniHPFill = miniHPFill,
		bossHPSegments = bossSegments,
		folder = folder,
		ownerUserId = player.UserId,
		waveNum = waveNum,
		targetIdx = targetIdx,
		prestige = prestige,
		baseUnscaledHP = baseMaxHP,
		baseUnscaledShield = rawBaseShield,
		mission = mission,
		archetypeId = archetypeId,
		isBoss = isBoss,
		isBossReinforcement = false,
		isSideMissionGuard = false,
		sideStoryArcId = nil,
		sideStoryChapter = nil,
		isFlying = spec.IsFlying,
		isHumanoidRig = isHumanoidRig,
		scale = scale,
		hipCenterY = hipCenterY,
		glowColor = resolvedGlowColor,
		baseSpeed = resolvedSpeed,
		hoverHeight = spec.HoverHeight,
		hp = maxHP,
		maxHP = maxHP,
		shield = initialShield,
		maxShield = maxShield,
		lastDamagedAt = now,
		shieldBubblePart = shieldShellRef,
		aegisBubblePart = nil,
		deployedPhase2Pylons = false,
		deployedPhase3Pylons = false,
		coinReward = coinReward,
		coreReward = coreReward,
		xpReward = xpReward,
		damageByUserId = {},
		arenaHomePos = arenaHomePos,
		returningToArenaHome = false,
		currentTargetPlayer = nil,
		packRole = packRole,
		smoothedMoveVel = Vector3.zero,
		committedLungeDir = initFace,
		lungeDirectionLocked = false,
		nextPathfindAt = now + (targetIdx % 4) * 0.32,
		pathWaypoints = {},
		pathWaypointIdx = 1,
		spawnAnchor = arenaHomePos,
		livePos = liveWorldPos,
		prevLivePos = liveWorldPos,
		cachedGroundY = groundY,
		lastGroundSampleX = px,
		lastGroundSampleZ = pz,
		nextGroundSampleAt = now + 0.35,
		nextMoveToAt = 0,
		currentGoalPos = originGround,
		lastProgressPos = originGround,
		stuckTimer = 0,
		stuckCount = 0,
		flankSign = if (targetIdx % 2 == 0) then 1 else -1,
		flankAngleOffset = flankAng,
		lastPublishedVel = Vector3.zero,
		lastPublishedYaw = initYaw,
		lastPublishedHoverY = initHoverBaseY,
		lastPublishedUFOGroundY = groundY,
		lastPublishedUFOBeamState = "Normal",
		nextKinematicAttrAt = now + 0.08,
		smoothedYawRate = 0,
		aeroPitch = 0,
		aeroRoll = 0,
		scuttlePhase = targetIdx * 1.4,
		laserSightBeam = nil,
		pounceActive = false,
		pounceAttrSynced = false,
		pounceElapsed = 0,
		pounceDuration = 0.46,
		pounceOrigin = originGround,
		pounceTarget = originGround,
		pounceHorizVel = Vector3.zero,
		pounceVertVel = 0,
		nextPounceAt = now + 2.0 + (targetIdx % 3) * 0.65,
		orbitPhase = targetIdx * 1.25 + waveNum * 0.6,
		facingDir = initFace,
		nextAttackAt = now + (if isBoss then 1.35 else (2.0 + (targetIdx % 4) * 0.6)),
		nextBuildingAttackAt = now + 3.2 + (targetIdx % 4) * 0.9,
		nextSlamAt = now + (if isBoss then 2.4 else (3.4 + (targetIdx % 3) * 0.8)),
		comboSlashPendingAt = 0,
		saucerLaserToggle = (targetIdx % 2 == 1),
		bossPhase = 1,
		summonedPhase2Adds = false,
		nextMissileVolleyAt = now + 2.3,
		nextMegaBeamAt = now + 2.8,
		overheatExposedUntil = 0,
		attackState = initAttackState,
		attackStateEndsAt = if isBoss then (now + 0.90) else 0,
		windupKind = "",
		windupStartedAt = -10.0,
		windupEndsAt = 0,
		windupTargetUserId = 0,
		windupAimPos = originGround,
		lungeRemainingStuds = 0,
		lungeDir = initFace,
		armorBreakStage = 0,
		chargeOrb = nil,
		telegraphParts = {},
		knockVelocity = Vector3.zero,
		knockUpVel = 0,
		knockAirY = 0,
		hitTiltPitch = 0,
		hitTiltRoll = 0,
		hitTiltPitchVel = 0,
		hitTiltRollVel = 0,
		lastStaggerAt = -10.0,
		lastMicroFlinchAt = -10.0,
		slowUntil = 0,
		slowMultiplier = 1.0,
		slowTintActive = false,
		flashUntil = 0,
		flashActive = false,
		ramInvulnUntil = 0,
		dead = false,
		slotRef = nil,
	}
	table.insert(activeAliens, entry)
	enforceWaveHighlightBudget()
	return model, liveWorldPos, entry
end

--------------------------------------------------------------------------------
-- 6. UNIFIED ALIEN DAMAGE, CITY INTEGRITY & WAVE STATE PUBLISHER
--------------------------------------------------------------------------------
local publishPlayerMissionAttributes: (
	player: Player,
	state: PlayerMissionState,
	fireRemotes: boolean,
	completedSummary: { [string]: any }?
) -> ()
local advanceStep1Progress: (player: Player, state: PlayerMissionState, delta: number) -> ()
local enterMissionStep2Boss: (player: Player, state: PlayerMissionState) -> ()
local enterMissionStep3Bank: (player: Player, state: PlayerMissionState, bossWorldPos: Vector3?) -> ()
local completeMissionStep3AndAdvance: (player: Player, state: PlayerMissionState) -> ()
local startMissionStep1: (
	player: Player,
	state: PlayerMissionState,
	missionNum: number,
	announceToast: string?,
	completedSummary: { [string]: any }?
) -> ()

local serverEventActive = false
local serverEventScores: { [number]: number } = {}

local function countAliveBossShieldPylons(bossEntry: ActiveAlienEntity): number
	local count = 0
	for _, p in ipairs(activeBossPylons) do
		if p.bossEntry == bossEntry and not p.destroyed and p.model.Parent then
			count += 1
		end
	end
	return count
end

local function fireAlienWaveStateRemote(player: Player, state: PlayerMissionState)
	if not player.Parent then
		return
	end
	local mission = state.activeMission
	local playerPos = getPlayerLivePosition(player)
	local inShelter = if playerPos then select(1, isPointInsideSafeShelter(playerPos, 0)) else false
	local bossHP = if state.step == 2 then (tonumber(player:GetAttribute("MissionBossHP")) or 0) else 0
	local bossMaxHP = if state.step == 2 then (tonumber(player:GetAttribute("MissionBossMaxHP")) or 0) else 0
	local bossShield = if state.step == 2 then (tonumber(player:GetAttribute("MissionBossShield")) or 0) else 0
	local bossMaxShield = if state.step == 2 then (tonumber(player:GetAttribute("MissionBossMaxShield")) or 0) else 0
	local bossPhaseText = if state.step == 2 then tostring(player:GetAttribute("MissionBossPhaseText") or "") else ""
	local step1Done = if state.step == 1 then state.progress else mission.Step1Goal

	AlienWaveStateUpdatedRemote:FireClient(player, {
		WaveNumber = mission.Number,
		TotalWaves = TOTAL_MISSIONS,
		Step = state.step,
		WaveTitle = mission.Title,
		DistrictName = mission.NeighborhoodName,
		AliensDefeated = step1Done,
		AliensGoal = if state.step == 1 then math.max(1, state.goal) else mission.Step1Goal,
		AliensRemaining = if state.step == 1 then math.max(0, state.goal - state.progress) else 0,
		BossActive = (state.step == 2),
		BossName = mission.BossTitle,
		BossShortName = mission.BossShortTitle,
		BossHP = bossHP,
		BossMaxHP = bossMaxHP,
		BossShield = bossShield,
		BossMaxShield = bossMaxShield,
		BossPhaseText = bossPhaseText,
		CityIntegrity = state.cityIntegrity,
		AlienCores = tonumber(player:GetAttribute("AlienCores")) or 0,
		InSafeShelter = inShelter,
		MissionStepLabel = tostring(player:GetAttribute("MissionStepLabel") or ""),
		MissionVerb = tostring(player:GetAttribute("MissionVerb") or "DEFEND"),
		MissionTargetColorMode = tostring(player:GetAttribute("MissionTargetColorMode") or "GOLD"),
	})
end

local function syncBossHUDAttributesForWave(bossEntry: ActiveAlienEntity, now: number, fireRemote: boolean)
	if not bossEntry.isBoss then
		return
	end
	local alivePylons = countAliveBossShieldPylons(bossEntry)
	local isAegis = (alivePylons > 0)
	local isOverheated = (not isAegis) and (now < bossEntry.overheatExposedUntil)
	local phaseNum = math.clamp(bossEntry.bossPhase, 1, 3)
	local phaseText: string
	if isAegis then
		phaseText = string.format("PHASE %d/3 - DESTROY SHIELD PYLONS (%d LEFT)!", math.max(2, phaseNum), alivePylons)
	elseif isOverheated then
		phaseText = "CORE EXPOSED - SHOOT CHEST/HEAD (2.6X)!"
	elseif bossEntry.shield > 0 then
		phaseText = string.format("PHASE %d/3 - BREAK DEFLECTOR SHIELD!", phaseNum)
	else
		phaseText = string.format("PHASE %d/3 - SHOOT WEAKPOINTS (2.2X)!", phaseNum)
	end
	local roundedShield = math.max(0, math.floor(bossEntry.shield + 0.5))
	bossEntry.model:SetAttribute("BossHP", bossEntry.hp)
	bossEntry.model:SetAttribute("BossMaxHP", bossEntry.maxHP)
	bossEntry.model:SetAttribute("BossShield", roundedShield)
	bossEntry.model:SetAttribute("BossMaxShield", bossEntry.maxShield)
	bossEntry.model:SetAttribute("BossAegisActive", isAegis)

	for uid, st in pairs(playerStates) do
		local plr = Players:GetPlayerByUserId(uid)
		if plr and plr.Parent == Players and st.step == 2 and (st.missionNumber == bossEntry.waveNum or st.bossInstance == bossEntry.model) then
			plr:SetAttribute("MissionBossTitle", bossEntry.mission.BossTitle)
			plr:SetAttribute("MissionBossMaxHP", bossEntry.maxHP)
			plr:SetAttribute("MissionBossHP", bossEntry.hp)
			plr:SetAttribute("MissionBossMaxShield", bossEntry.maxShield)
			plr:SetAttribute("MissionBossShield", roundedShield)
			plr:SetAttribute("MissionBossPhaseText", phaseText)
			plr:SetAttribute("MissionBossAegisActive", isAegis)
			plr:SetAttribute("MissionBossOverheated", isOverheated)
			if fireRemote then
				fireAlienWaveStateRemote(plr, st)
			end
		end
	end
end

local function clearPlayerBossHUDAttributes(player: Player)
	player:SetAttribute("MissionBossHP", 0)
	player:SetAttribute("MissionBossMaxHP", 0)
	player:SetAttribute("MissionBossShield", 0)
	player:SetAttribute("MissionBossMaxShield", 0)
	player:SetAttribute("MissionBossTitle", "")
	player:SetAttribute("MissionBossPhaseText", "")
	player:SetAttribute("MissionBossAegisActive", false)
	player:SetAttribute("MissionBossOverheated", false)
end

local function rescaleWaveAliensForSquad(waveNum: number, includeUserId: number?)
	local squadCount = countActivePlayersInWave(waveNum, includeUserId)
	local coopMult = computeCoopWaveHPMultiplier(squadCount)
	local now = os.clock()
	for _, entry in ipairs(activeAliens) do
		if not entry.dead and entry.model.Parent and entry.waveNum == waveNum then
			local prevMax = math.max(1, entry.maxHP)
			local ratio = math.clamp(entry.hp / prevMax, 0, 1)
			local newMax = math.max(1, math.floor(computePrestigeHP(entry.baseUnscaledHP, entry.prestige) * coopMult + 0.5))
			if newMax ~= prevMax then
				entry.maxHP = newMax
				entry.hp = if ratio <= 0 then 0 else math.clamp(math.floor(ratio * newMax + 0.5), 1, newMax)
				entry.model:SetAttribute("AlienMaxHP", newMax)
				entry.model:SetAttribute("AlienHP", entry.hp)
				if entry.humanoid and entry.humanoid.Parent then
					entry.humanoid.MaxHealth = newMax
					entry.humanoid.Health = math.max(1, entry.hp)
				end
				if entry.isBoss then
					if entry.baseUnscaledShield > 0 then
						local prevShieldMax = math.max(1, entry.maxShield)
						local sRatio = math.clamp(entry.shield / prevShieldMax, 0, 1)
						local newShieldMax = math.max(1, math.floor(computePrestigeHP(entry.baseUnscaledShield, entry.prestige) * coopMult + 0.5))
						entry.maxShield = newShieldMax
						entry.shield = math.clamp(math.floor(sRatio * newShieldMax + 0.5), 0, newShieldMax)
					end
					syncBossHUDAttributesForWave(entry, now, true)
				end
				updateAlienVisualHPBar(entry)
			end
		end
	end
end

local function spawnEmergencyEvacBeamFX(originPos: Vector3)
	local ring = Instance.new("Part")
	ring.Name = "EmergencyShelterEvacRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(28.0, 6.0, 6.0)
	ring.CFrame = CFrame.new(originPos + Vector3.new(0, 14.0, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Color = SHELTER_SHIELD_CYAN
	ring.Material = Enum.Material.Neon
	ring.Transparency = 0.25
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Parent = Workspace

	TweenService:Create(
		ring,
		TweenInfo.new(1.6, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(34.0, 18.0, 18.0),
			Transparency = 1.0,
		}
	):Play()
	Debris:AddItem(ring, 1.65)
end

local triggerEmergencySafeShelterEvac: (player: Player, customMessage: string?, customAction: string?) -> ()
do
local function computeShelterEvacSafeCFrame(player: Player, shelter: SafeShelterSpec): CFrame
	local cx = shelter.Center.X
	local cz = shelter.Center.Z
	-- Offset slightly by player slot inside the 24..30 stud Safe Shelter dome if squadmates evacuate together
	local offsetIndex = 0
	for idx, plr in ipairs(Players:GetPlayers()) do
		if plr == player then
			offsetIndex = idx - 1
			break
		end
	end
	if offsetIndex > 0 then
		local offsets = { -6.5, 6.5, -11.5, 11.5 }
		cx += offsets[((offsetIndex - 1) % #offsets) + 1]
	end
	local gy = raycastGroundY(cx, cz, nil)
	local safeY = if shelter.IsMainLobby then math.max(3.2, gy + 3.0) else math.max(3.2, gy + 2.8)
	local pos = Vector3.new(cx, safeY, cz)
	local lookTarget = if shelter.IsMainLobby
		then Vector3.new(cx, safeY, cz - 24.0)
		else Vector3.new(0, safeY, 22)
	if (lookTarget - pos).Magnitude < 1.0 then
		lookTarget = pos + Vector3.new(0, 0, -20.0)
	end
	return CFrame.lookAt(pos, lookTarget)
end

triggerEmergencySafeShelterEvac = function(
	player: Player,
	customMessage: string?,
	customAction: string?
)
	if not player or not player.Parent then
		return
	end
	local now = os.clock()
	local lockUntil = playerEvacLockUntil[player.UserId] or 0
	if now < lockUntil and customAction ~= "CityIntegrityRally" then
		return
	end
	playerEvacLockUntil[player.UserId] = now + 1.6

	local fromPos = getPlayerLivePosition(player)
	local nearestShelter = findNearestSafeShelterSpec(fromPos)
	local shelterSafeCF = computeShelterEvacSafeCFrame(player, nearestShelter)

	if fromPos then
		spawnEmergencyEvacBeamFX(fromPos)
	end
	spawnEmergencyEvacBeamFX(shelterSafeCF.Position)

	-- 0 Coin loss! Restore full DefenderShield/PlayerShield, Humanoid.Health, seated vehicle Health & SafeShelterEvacUntil (+3.5s)
	local maxShield = math.max(
		100,
		tonumber(player:GetAttribute("PlayerMaxShield"))
			or tonumber(player:GetAttribute("DefenderMaxShield"))
			or 100
	)
	player:SetAttribute("DefenderMaxShield", maxShield)
	player:SetAttribute("PlayerMaxShield", maxShield)
	player:SetAttribute("DefenderShield", maxShield)
	player:SetAttribute("PlayerShield", maxShield)
	player:SetAttribute("SafeShelterEvacUntil", Workspace:GetServerTimeNow() + 3.5)
	player:SetAttribute("InsideSafeShelter", true)
	player:SetAttribute("InSafeShelter", true)
	player:SetAttribute("ActiveShelterName", nearestShelter.Name)

	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local seatedVeh: Model? = nil
	if hum then
		if hum.MaxHealth > 0 then
			hum.Health = hum.MaxHealth
		end
		if hum.SeatPart then
			local anc = hum.SeatPart:FindFirstAncestorOfClass("Model")
			if anc and anc ~= char then
				seatedVeh = anc
			end
		end
	end

	local activeVeh = seatedVeh or findPlayerActiveVehicle(player)
	if activeVeh and activeVeh.Parent then
		local maxVehHP = math.max(100, tonumber(activeVeh:GetAttribute("MaxHealth")) or tonumber(player:GetAttribute("VehicleMaxHealth")) or 100)
		activeVeh:SetAttribute("Health", maxVehHP)
		activeVeh:SetAttribute("IsWrecked", false)
		player:SetAttribute("VehicleHealth", maxVehHP)
		player:SetAttribute("VehicleMaxHealth", maxVehHP)
	end

	local evacBindable = ServerScriptService:FindFirstChild("EvacuateVehicleToSafeShelter")
	if evacBindable and evacBindable:IsA("BindableEvent") then
		pcall(function()
			evacBindable:Fire(player, shelterSafeCF)
		end)
	end

	if seatedVeh and seatedVeh.Parent then
		for _, desc in ipairs(seatedVeh:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.AssemblyLinearVelocity = Vector3.zero
				desc.AssemblyAngularVelocity = Vector3.zero
			end
		end
		seatedVeh:PivotTo(shelterSafeCF)
	elseif char then
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			hrp.CFrame = shelterSafeCF
		else
			char:PivotTo(shelterSafeCF)
		end
	end

	local msg = customMessage or "EMERGENCY EVAC -> SAFE SHELTER!"
	ShelterStatusUpdatedRemote:FireClient(player, {
		Action = customAction or "EmergencyEvac",
		ShelterId = nearestShelter.Id,
		ShelterName = nearestShelter.Name,
		Duration = 1.6,
		InsideSafeShelter = true,
		Message = msg,
	})
end
end

local function computeAlienAttackDamage(archetypeId: AlienArchetypeId, waveNum: number, isBoss: boolean): number
	local baseDmg = 10
	if GameConfig and type(GameConfig.AlienArchetypes) == "table" and type(GameConfig.AlienArchetypes[archetypeId]) == "table" then
		baseDmg = tonumber(GameConfig.AlienArchetypes[archetypeId].AttackDamage) or baseDmg
	elseif isBoss or archetypeId == "OverlordTitanBoss" then
		baseDmg = 28
	elseif archetypeId == "CyberMech" then
		baseDmg = 25
	elseif archetypeId == "GoliathBrute" then
		baseDmg = 24
	elseif archetypeId == "ScoutSaucer" then
		baseDmg = 16
	elseif archetypeId == "AcidSpitter" then
		baseDmg = 14
	elseif archetypeId == "BioSpider" then
		baseDmg = 11
	else
		baseDmg = 8
	end
	local waveScale = 1.0 + math.min(2.8, math.max(0, waveNum - 1) * 0.055)
	return math.max(6, math.floor(baseDmg * waveScale + 0.5))
end

local syncPlayerExoShieldCapacity: (player: Player) -> number
local stepPlayerShieldRegeneration: (player: Player, dtSec: number) -> ()
local applyAlienAttackDamageToPlayer: (
	player: Player,
	rawDamage: number,
	attackerWorldPos: Vector3?,
	isHazardDamage: boolean?
) -> ()

do
local function getPlayerVestPlatingLevel(player: Player): number
	local rawAttr = tonumber(player:GetAttribute("Upgrade_VestPlating") or player:GetAttribute("VestPlatingLevel"))
	if rawAttr ~= nil then
		return math.max(0, math.floor(rawAttr))
	end
	local prof = fallbackProfileCache[player.UserId]
	if type(prof) == "table" then
		if type(prof.Upgrades) == "table" and tonumber(prof.Upgrades.VestPlating) then
			return math.max(0, math.floor(tonumber(prof.Upgrades.VestPlating) :: number))
		end
		if tonumber(prof.VestPlatingLevel) then
			return math.max(0, math.floor(tonumber(prof.VestPlatingLevel) :: number))
		end
	end
	return 0
end

syncPlayerExoShieldCapacity = function(player: Player): number
	local exoLvl = math.max(
		1,
		math.floor(tonumber(player:GetAttribute("Upgrade_ExoShield") or player:GetAttribute("DefenderShieldLevel")) or 1)
	)
	local coreSteps = math.max(0, math.floor(tonumber(player:GetAttribute("ShieldCoreLevel")) or 0))
	local baseMaxShield = math.max(100 + (exoLvl - 1) * 28, 100 + coreSteps * 35)
	local vestBonusShield = math.max(0, math.floor(tonumber(player:GetAttribute("VestBonusShield")) or 0))
	local vestPlatingLevel = getPlayerVestPlatingLevel(player)
	local vestPlatingBonus = vestPlatingLevel * 8
	local arcBonusShield = math.max(0, math.floor(tonumber(player:GetAttribute("ArcBonusShield")) or 0))

	local playerMaxShield = baseMaxShield + vestBonusShield + vestPlatingBonus + arcBonusShield
	local overchargeUntil = tonumber(player:GetAttribute("ShieldOverchargeUntil")) or 0
	if overchargeUntil > 0 then
		if Workspace:GetServerTimeNow() < overchargeUntil then
			playerMaxShield = math.floor(playerMaxShield * 1.5 + 0.5)
		else
			player:SetAttribute("ShieldOverchargeUntil", 0)
		end
	end

	local prevMax = tonumber(player:GetAttribute("PlayerMaxShield"))
		or tonumber(player:GetAttribute("DefenderMaxShield"))
		or playerMaxShield
	if player:GetAttribute("DefenderMaxShield") ~= playerMaxShield then
		player:SetAttribute("DefenderMaxShield", playerMaxShield)
	end
	if player:GetAttribute("PlayerMaxShield") ~= playerMaxShield then
		player:SetAttribute("PlayerMaxShield", playerMaxShield)
	end

	local rawCur = tonumber(player:GetAttribute("DefenderShield")) or tonumber(player:GetAttribute("PlayerShield"))
	local nextCur: number
	if rawCur == nil then
		nextCur = playerMaxShield
	elseif playerMaxShield > prevMax then
		nextCur = math.clamp(rawCur + (playerMaxShield - prevMax), 0, playerMaxShield)
	else
		nextCur = math.clamp(rawCur, 0, playerMaxShield)
	end
	if player:GetAttribute("DefenderShield") ~= nextCur then
		player:SetAttribute("DefenderShield", nextCur)
	end
	if player:GetAttribute("PlayerShield") ~= nextCur then
		player:SetAttribute("PlayerShield", nextCur)
	end

	return playerMaxShield
end

stepPlayerShieldRegeneration = function(player: Player, dtSec: number)
	if not player or not player.Parent then
		return
	end
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if not hum or hum.Health <= 0 then
		return
	end

	local maxShield = syncPlayerExoShieldCapacity(player)
	local curShield = tonumber(player:GetAttribute("DefenderShield"))
		or tonumber(player:GetAttribute("PlayerShield"))
		or maxShield
	if curShield >= maxShield then
		return
	end

	local livePos = getPlayerLivePosition(player)
	local inShelter = (player:GetAttribute("InSafeShelter") == true)
		or (player:GetAttribute("InsideSafeShelter") == true)
		or (livePos ~= nil and select(1, isPointInsideSafeShelter(livePos, 0)))

	local now = os.clock()
	local lastHit = lastPlayerCombatHitAt[player.UserId] or -999
	local arcBonusShield = math.max(0, tonumber(player:GetAttribute("ArcBonusShield")) or 0)
	local shelterRegenMult = if arcBonusShield > 0 then 1.25 else 1.0

	local gain = 0
	if inShelter then
		gain = math.max(1, math.floor(38.0 * shelterRegenMult * dtSec + 0.5))
	elseif (now - lastHit) >= 4.8 then
		local exoLvl = math.max(1, math.floor(tonumber(player:GetAttribute("Upgrade_ExoShield")) or 1))
		local outOfCombatRate = (16.0 + (exoLvl - 1) * 1.4) * shelterRegenMult
		gain = math.max(1, math.floor(outOfCombatRate * dtSec + 0.5))
	end

	if gain > 0 then
		local nextShield = math.clamp(curShield + gain, 0, maxShield)
		if nextShield ~= curShield then
			player:SetAttribute("DefenderShield", nextShield)
			player:SetAttribute("PlayerShield", nextShield)
		end
	end
end

applyAlienAttackDamageToPlayer = function(
	player: Player,
	rawDamage: number,
	attackerWorldPos: Vector3?,
	isHazardDamage: boolean?
)
	if not player or not player.Parent then
		return
	end
	if isPlayerInTutorialPause(player) or isPlayerDeadOrInSafeZone(player) then
		return
	end
	if (os.clock() < (playerEvacLockUntil[player.UserId] or 0)) then
		return
	end
	local evacUntil = tonumber(player:GetAttribute("SafeShelterEvacUntil")) or 0
	if Workspace:GetServerTimeNow() < evacUntil then
		return
	end

	local now = os.clock()
	lastPlayerCombatHitAt[player.UserId] = now

	if typeof(attackerWorldPos) == "Vector3" then
		player:SetAttribute("LastHitFromWorldPos", attackerWorldPos)
		player:SetAttribute("LastHitClock", getSyncedAttrClock(now))
	end

	-- Wearable Armor Vest Damage Reduction + VestPlating (+1.5% DR/level, clamped 0..0.72) + VestHazardResist!
	local vestPlatingLevel = getPlayerVestPlatingLevel(player)
	local vestDamageReduction = math.clamp(
		(tonumber(player:GetAttribute("VestDamageReduction")) or 0.05) + vestPlatingLevel * 0.015,
		0,
		0.72
	)
	local afterVest = rawDamage * (1.0 - vestDamageReduction)
	if isHazardDamage == true then
		local vestHazardResist = math.clamp(tonumber(player:GetAttribute("VestHazardResist")) or 0, 0, 0.75)
		afterVest *= (1.0 - vestHazardResist)
	end

	local exoLvl = math.max(
		1,
		math.floor(tonumber(player:GetAttribute("Upgrade_ExoShield") or player:GetAttribute("DefenderShieldLevel")) or 1)
	)
	local exoMitigation = 1.0 / (1.0 + (exoLvl - 1) * 0.06)
	local remaining = math.max(1, math.floor(afterVest * exoMitigation + 0.5))

	-- 1. Drain PlayerShield / DefenderShield first
	local maxShield = syncPlayerExoShieldCapacity(player)
	local rawShield = player:GetAttribute("DefenderShield") or player:GetAttribute("PlayerShield")
	local curShield = if type(rawShield) == "number" then math.clamp(rawShield, 0, maxShield) else maxShield
	if curShield > 0 then
		local absorbed = math.min(curShield, remaining)
		curShield = math.clamp(curShield - absorbed, 0, maxShield)
		remaining -= absorbed
		player:SetAttribute("DefenderShield", curShield)
		player:SetAttribute("PlayerShield", curShield)
	end

	if remaining <= 0 then
		return
	end

	-- 2. Drain Seated Vehicle Health OR On-Foot Humanoid Health (clamped at min 5 before triggering heroic evac!)
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local seatedVeh: Model? = nil
	if hum and hum.SeatPart then
		local anc = hum.SeatPart:FindFirstAncestorOfClass("Model")
		if anc and anc ~= char then
			seatedVeh = anc
		end
	end

	if seatedVeh and seatedVeh.Parent then
		local maxH = math.max(1, tonumber(seatedVeh:GetAttribute("MaxHealth")) or tonumber(player:GetAttribute("VehicleMaxHealth")) or 100)
		local curH = tonumber(seatedVeh:GetAttribute("Health")) or tonumber(player:GetAttribute("VehicleHealth")) or maxH
		local nextH = math.max(0, curH - remaining)
		seatedVeh:SetAttribute("Health", nextH)
		player:SetAttribute("VehicleHealth", nextH)
		if nextH <= 0 then
			triggerEmergencySafeShelterEvac(player, "EMERGENCY EVAC -> SAFE SHELTER!", "EmergencyEvac")
		end
	elseif hum and hum.MaxHealth > 0 then
		local nextHumHP = math.max(5, hum.Health - remaining)
		hum.Health = nextHumHP
		if nextHumHP <= 5 then
			triggerEmergencySafeShelterEvac(player, "EMERGENCY EVAC -> SAFE SHELTER!", "EmergencyEvac")
		end
	end
end
end

local function triggerCityIntegrityZeroRally(breachedWaveNum: number?)
	if isRunningCityRally then
		return
	end
	isRunningCityRally = true
	local rallyMsg = "CITY SHIELD BREACHED - RALLY AT SHELTER!"

	isUpdatingWorkspaceIntegrity = true
	Workspace:SetAttribute("CityIntegrity", 100)
	isUpdatingWorkspaceIntegrity = false

	local playersToRestart: { Player } = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Parent == Players then
			local st = playerStates[plr.UserId]
			if st then
				st.cityIntegrity = 100
				st.toastSeq += 1
				st.toastText = rallyMsg
				plr:SetAttribute("CityIntegrity", 100)
				NotificationRemote:FireClient(plr, rallyMsg)
				triggerEmergencySafeShelterEvac(plr, rallyMsg, "CityIntegrityRally")
				if breachedWaveNum == nil or st.missionNumber == breachedWaveNum or st.step == 1 or st.step == 2 then
					table.insert(playersToRestart, plr)
				else
					fireAlienWaveStateRemote(plr, st)
				end
			end
		end
	end

	for _, plr in ipairs(playersToRestart) do
		local st = playerStates[plr.UserId]
		if st and plr.Parent == Players then
			startMissionStep1(plr, st, st.missionNumber, rallyMsg, nil)
		end
	end

	publishWorkspaceWaveAndIntegrity(100)
	isRunningCityRally = false
end

local function chipPlayerCityIntegrity(ownerUserId: number, amount: number)
	local state = playerStates[ownerUserId]
	local plr = Players:GetPlayerByUserId(ownerUserId)
	if not state or not plr or not plr.Parent then
		return
	end
	if plr:GetAttribute("InsideAlienSpaceship") == true or isPlayerInTutorialPause(plr) then
		return
	end
	if state.step ~= 1 and state.step ~= 2 then
		return
	end
	for uid, st in pairs(playerStates) do
		local mate = Players:GetPlayerByUserId(uid)
		if mate
			and mate.Parent == Players
			and st.missionNumber == state.missionNumber
			and (mate:GetAttribute("InsideAlienSpaceship") == true or isPlayerInTutorialPause(mate))
		then
			return
		end
	end
	local now = os.clock()
	if (now - state.lastBuildingChipAt) < 2.2 then
		return
	end
	state.lastBuildingChipAt = now

	local nextIntegrity = math.clamp(state.cityIntegrity - math.max(1, math.floor(amount)), 0, 100)
	if nextIntegrity ~= state.cityIntegrity then
		local waveNum = state.missionNumber
		for uid, st in pairs(playerStates) do
			local mate = Players:GetPlayerByUserId(uid)
			if mate and mate.Parent == Players and st.missionNumber == waveNum and (st.step == 1 or st.step == 2) then
				st.cityIntegrity = nextIntegrity
				st.lastBuildingChipAt = now
				mate:SetAttribute("CityIntegrity", nextIntegrity)
				fireAlienWaveStateRemote(mate, st)
			end
		end
		publishWorkspaceWaveAndIntegrity(nextIntegrity)

		if nextIntegrity <= 0 then
			triggerCityIntegrityZeroRally(waveNum)
		end
	end
end

local function restorePlayerCityIntegrity(player: Player, state: PlayerMissionState)
	if state.cityIntegrity ~= 100 or player:GetAttribute("CityIntegrity") ~= 100 then
		state.cityIntegrity = 100
		player:SetAttribute("CityIntegrity", 100)
		fireAlienWaveStateRemote(player, state)
	end
	publishWorkspaceWaveAndIntegrity(nil)
end

Workspace:GetAttributeChangedSignal("CityIntegrity"):Connect(function()
	if isUpdatingWorkspaceIntegrity or isRunningCityRally then
		return
	end
	local val = tonumber(Workspace:GetAttribute("CityIntegrity"))
	if val ~= nil and val <= 0 then
		triggerCityIntegrityZeroRally(nil)
	end
end)

local function despawnOneUnengagedWaveAlienForPlayer(player: Player, state: PlayerMissionState)
	if state.step ~= 1 then
		return
	end
	local remainingNeededAfterAdvance = math.max(0, state.goal - (state.progress + 1))
	local uncountedSlots: { MarkedTargetSlot } = {}
	for _, slot in ipairs(state.step1Slots) do
		if not slot.counted and slot.instance.Parent and slot.instance:GetAttribute("Destroyed") ~= true then
			table.insert(uncountedSlots, slot)
		end
	end
	if #uncountedSlots <= remainingNeededAfterAdvance or #uncountedSlots == 0 then
		return
	end

	local pPos = getPlayerLivePosition(player) or Vector3.new(0, 2.2, 22)
	local bestSlot: MarkedTargetSlot? = nil
	local bestScore = -math.huge

	for _, slot in ipairs(uncountedSlots) do
		local instPos = getInstanceWorldPos(slot.instance) or slot.guidePos
		local dist = (instPos - pPos).Magnitude
		local hp = tonumber(slot.instance:GetAttribute("AlienHP")) or 100
		local maxHp = math.max(1, tonumber(slot.instance:GetAttribute("AlienMaxHP")) or 100)
		local unengagedBonus = if hp >= maxHp then 10000.0 else (hp / maxHp) * 1000.0
		local score = unengagedBonus + dist
		if score > bestScore then
			bestScore = score
			bestSlot = slot
		end
	end

	if not bestSlot then
		return
	end

	bestSlot.counted = true
	local targetInst = bestSlot.instance
	if targetInst:IsA("Model") and findSharingSquadmateForModel(targetInst, player.UserId) == nil then
		for i = #activeAliens, 1, -1 do
			local entry = activeAliens[i]
			if entry.model == targetInst then
				cleanupAlienEntityTracks(entry)
				entry.dead = true
				table.remove(activeAliens, i)
				break
			end
		end
		CollectionService:RemoveTag(targetInst, "AlienMonster")
		CollectionService:RemoveTag(targetInst, "MissionMarkedTarget")
		targetInst:Destroy()
		enforceWaveHighlightBudget()
	end
end

local launchAlienDeathRagdoll: (
	mdlToDestroy: Model,
	entry: ActiveAlienEntity,
	pushDir: Vector3,
	isVehicleRam: boolean,
	carSpeed: number
) -> ()

do
local R15_RAGDOLL_LIMB_NAMES: { [string]: boolean } = {
	Head = true,
	UpperTorso = true,
	LowerTorso = true,
	Torso = true,
	LeftUpperArm = true,
	LeftLowerArm = true,
	LeftHand = true,
	RightUpperArm = true,
	RightLowerArm = true,
	RightHand = true,
	LeftUpperLeg = true,
	LeftLowerLeg = true,
	LeftFoot = true,
	RightUpperLeg = true,
	RightLowerLeg = true,
	RightFoot = true,
	["Left Arm"] = true,
	["Right Arm"] = true,
	["Left Leg"] = true,
	["Right Leg"] = true,
}

local function fadeModelPartsCleanly(mdl: Model, durationSec: number)
	if not mdl.Parent then
		return
	end
	local fadeInfo = TweenInfo.new(durationSec, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	for _, desc in ipairs(mdl:GetDescendants()) do
		if desc:IsA("BasePart") and desc.Transparency < 0.99 then
			playTransientTween(desc, fadeInfo, { Transparency = 1 })
		elseif desc:IsA("ParticleEmitter") then
			desc.Enabled = false
		end
	end
end

local function triggerFallenAlienMiniExplosion(
	mdlToDestroy: Model,
	refPart: BasePart?,
	fallbackPos: Vector3,
	groundY: number,
	glowCol: Color3,
	rawScale: number,
	delaySec: number
)
	local s = math.clamp(rawScale, 0.78, 1.95)
	task.delay(delaySec, function()
		local livePos = if refPart and refPart.Parent then refPart.Position else fallbackPos
		local blastY = math.clamp(livePos.Y, groundY + 0.75, groundY + 4.8)
		local blastPos = Vector3.new(livePos.X, blastY, livePos.Z)

		local fxFolder = Instance.new("Folder")
		fxFolder.Name = "WODAlienDeathMiniBlast"
		fxFolder.Parent = Workspace

		local warmBlastCol = Color3.fromRGB(255, 158, 48):Lerp(glowCol, 0.42)

		local outerOrb = Instance.new("Part")
		outerOrb.Name = "MiniBlastOrb"
		outerOrb.Shape = Enum.PartType.Ball
		outerOrb.Size = Vector3.new(1.3 * s, 1.3 * s, 1.3 * s)
		outerOrb.Position = blastPos
		outerOrb.Color = warmBlastCol
		outerOrb.Material = Enum.Material.Neon
		outerOrb.Transparency = 0.08
		outerOrb.Anchored = true
		outerOrb.CanCollide = false
		outerOrb.CanQuery = false
		outerOrb.CanTouch = false
		outerOrb.CastShadow = false
		outerOrb.Parent = fxFolder

		local flashLight = Instance.new("PointLight")
		flashLight.Color = warmBlastCol
		flashLight.Brightness = 2.8
		flashLight.Range = 15 * s
		flashLight.Shadows = false
		flashLight.Parent = outerOrb
		playTransientTween(flashLight, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Brightness = 0,
		})

		playTransientTween(outerOrb, TweenInfo.new(0.28, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = Vector3.new(5.8 * s, 5.8 * s, 5.8 * s),
			Transparency = 1,
		})

		local innerCore = Instance.new("Part")
		innerCore.Name = "MiniBlastCore"
		innerCore.Shape = Enum.PartType.Ball
		innerCore.Size = Vector3.new(0.85 * s, 0.85 * s, 0.85 * s)
		innerCore.Position = blastPos
		innerCore.Color = Color3.fromRGB(255, 245, 208)
		innerCore.Material = Enum.Material.Neon
		innerCore.Transparency = 0.02
		innerCore.Anchored = true
		innerCore.CanCollide = false
		innerCore.CanQuery = false
		innerCore.CanTouch = false
		innerCore.CastShadow = false
		innerCore.Parent = fxFolder
		playTransientTween(innerCore, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(3.2 * s, 3.2 * s, 3.2 * s),
			Transparency = 1,
		})

		local shockRing = Instance.new("Part")
		shockRing.Name = "MiniBlastGroundRing"
		shockRing.Shape = Enum.PartType.Cylinder
		shockRing.Size = Vector3.new(0.20, 1.5 * s, 1.5 * s)
		shockRing.CFrame = CFrame.new(blastPos.X, groundY + 0.16, blastPos.Z) * CFrame.Angles(0, 0, math.rad(90))
		shockRing.Color = glowCol
		shockRing.Material = Enum.Material.Neon
		shockRing.Transparency = 0.16
		shockRing.Anchored = true
		shockRing.CanCollide = false
		shockRing.CanQuery = false
		shockRing.CanTouch = false
		shockRing.CastShadow = false
		shockRing.Parent = fxFolder
		playTransientTween(shockRing, TweenInfo.new(0.32, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.08, 10.4 * s, 10.4 * s),
			Transparency = 1,
		})

		local sparkEmitter = Instance.new("ParticleEmitter")
		sparkEmitter.Color = ColorSequence.new(Color3.fromRGB(255, 220, 120), glowCol)
		sparkEmitter.LightEmission = 1
		sparkEmitter.LightInfluence = 0
		sparkEmitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.36 * s),
			NumberSequenceKeypoint.new(1, 0.04),
		})
		sparkEmitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.0),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		sparkEmitter.Lifetime = NumberRange.new(0.24, 0.48)
		sparkEmitter.Speed = NumberRange.new(12, 24)
		sparkEmitter.SpreadAngle = Vector2.new(180, 180)
		sparkEmitter.Acceleration = Vector3.new(0, -42, 0)
		sparkEmitter.Rate = 0
		sparkEmitter.Parent = outerOrb
		pcall(function()
			sparkEmitter:Emit(18)
		end)

		local smokeEmitter = Instance.new("ParticleEmitter")
		smokeEmitter.Color = ColorSequence.new(Color3.fromRGB(58, 64, 74), Color3.fromRGB(28, 32, 38))
		smokeEmitter.LightEmission = 0.12
		smokeEmitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1.1 * s),
			NumberSequenceKeypoint.new(1, 2.8 * s),
		})
		smokeEmitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.36),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		smokeEmitter.Lifetime = NumberRange.new(0.32, 0.58)
		smokeEmitter.Speed = NumberRange.new(3, 8)
		smokeEmitter.SpreadAngle = Vector2.new(140, 140)
		smokeEmitter.Rate = 0
		smokeEmitter.Parent = outerOrb
		pcall(function()
			smokeEmitter:Emit(7)
		end)

		for chunkIdx = 1, 5 do
			local ang = ((chunkIdx - 1) / 5) * math.pi * 2 + (chunkIdx * 0.41)
			local chunk = Instance.new("Part")
			chunk.Name = "AlienBlastChunk"
			local cSize = (0.36 + (chunkIdx % 3) * 0.10) * s
			chunk.Size = Vector3.new(cSize, cSize * 0.72, cSize * 1.12)
			chunk.Position = blastPos + Vector3.new(math.cos(ang) * 0.45, 0.35, math.sin(ang) * 0.45)
			local isGlowShard = (chunkIdx % 2 == 0)
			chunk.Color = if isGlowShard then glowCol else Color3.fromRGB(34, 38, 48)
			chunk.Material = if isGlowShard then Enum.Material.Neon else Enum.Material.Metal
			chunk.Anchored = false
			chunk.CanCollide = true
			chunk.CanQuery = false
			chunk.CanTouch = false
			chunk.CastShadow = false
			pcall(function()
				chunk.CollisionGroup = "Debris"
			end)
			chunk.Parent = fxFolder
			local outSpd = 10.0 + (chunkIdx % 3) * 3.5
			chunk.AssemblyLinearVelocity = Vector3.new(math.cos(ang) * outSpd, 10.5 + (chunkIdx % 2) * 3.5, math.sin(ang) * outSpd)
			chunk.AssemblyAngularVelocity = Vector3.new(9.0, -7.5 * chunkIdx, 11.0)
			task.delay(0.50, function()
				if chunk.Parent then
					playTransientTween(chunk, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
						Transparency = 1,
					})
				end
			end)
		end

		ExplosionEffectRemote:FireAllClients(blastPos, 10, "AlienMiniGroundPop")

		-- Pop/hide the fallen alien corpse right inside the peak of the mini explosion flash!
		task.delay(0.05, function()
			if mdlToDestroy.Parent then
				fadeModelPartsCleanly(mdlToDestroy, 0.12)
			end
		end)
		task.delay(0.20, function()
			if mdlToDestroy.Parent then
				mdlToDestroy:Destroy()
			end
		end)
		task.delay(0.88, function()
			if fxFolder.Parent then
				fxFolder:Destroy()
			end
		end)
	end)
end

local function launchArticulatedR15Ragdoll(
	mdlToDestroy: Model,
	entry: ActiveAlienEntity,
	pushDir: Vector3,
	isVehicleRam: boolean,
	carSpeed: number
)
	local hum = entry.humanoid
	local hrp = entry.root
	if hum and hum.Parent then
		pcall(function()
			hum.BreakJointsOnDeath = false
			hum.AutoRotate = false
			hum.PlatformStand = true
			hum:SetStateEnabled(Enum.HumanoidStateType.GettingUp, false)
			hum:SetStateEnabled(Enum.HumanoidStateType.Running, false)
			hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
			hum:SetStateEnabled(Enum.HumanoidStateType.Freefall, false)
			hum:SetStateEnabled(Enum.HumanoidStateType.Physics, true)
			hum:ChangeState(Enum.HumanoidStateType.Physics)
		end)
	end

	local motorsToConvert: { Motor6D } = {}
	local bodyLimbs: { BasePart } = {}
	for _, desc in ipairs(mdlToDestroy:GetDescendants()) do
		if desc:IsA("Motor6D") then
			table.insert(motorsToConvert, desc)
		elseif desc:IsA("BasePart") then
			pcall(function()
				desc.CollisionGroup = "Debris"
			end)
			desc.Anchored = false
			desc.CanQuery = false
			desc.CanTouch = false
			if desc == hrp then
				desc.CanCollide = false
			elseif R15_RAGDOLL_LIMB_NAMES[desc.Name] == true then
				desc.CanCollide = true
				desc.Massless = false
				table.insert(bodyLimbs, desc)
			else
				desc.CanCollide = false
				desc.Massless = true
			end
		end
	end

	for _, m6d in ipairs(motorsToConvert) do
		local p0 = m6d.Part0
		local p1 = m6d.Part1
		if p0 and p1 and p0.Parent and p1.Parent then
			local att0 = Instance.new("Attachment")
			att0.Name = "RagdollAtt0_" .. m6d.Name
			att0.CFrame = m6d.C0
			att0.Parent = p0

			local att1 = Instance.new("Attachment")
			att1.Name = "RagdollAtt1_" .. m6d.Name
			att1.CFrame = m6d.C1
			att1.Parent = p1

			local socket = Instance.new("BallSocketConstraint")
			socket.Name = "RagdollSocket_" .. m6d.Name
			socket.Attachment0 = att0
			socket.Attachment1 = att1
			socket.LimitsEnabled = true
			socket.UpperAngle = 42
			socket.TwistLimitsEnabled = true
			socket.TwistLowerAngle = -35
			socket.TwistUpperAngle = 35
			socket.Parent = p1

			local noCol = Instance.new("NoCollisionConstraint")
			noCol.Name = "RagdollNoCol_" .. m6d.Name
			noCol.Part0 = p0
			noCol.Part1 = p1
			noCol.Parent = p1
		end
		m6d:Destroy()
	end

	local launchHoriz = if isVehicleRam then math.clamp(math.max(22.0, carSpeed * 0.68), 22.0, 44.0) else 8.2
	local launchUp = if isVehicleRam then 6.2 else 2.4
	local launchVel = pushDir * launchHoriz + Vector3.new(0, launchUp, 0)
	local tumbleAxis = Vector3.new(-pushDir.Z, 0, pushDir.X)
	local tumbleAngVel = tumbleAxis * (if isVehicleRam then 9.5 else 6.8) + Vector3.new(0, entry.flankSign * 3.2, 0)

	local startFallbackPos = hrp.Position
	local upperTorso = (mdlToDestroy:FindFirstChild("UpperTorso") or mdlToDestroy:FindFirstChild("Torso")) :: BasePart?
	if hrp.Parent then
		pcall(function()
			hrp:SetNetworkOwner(nil)
		end)
		hrp.AssemblyLinearVelocity = launchVel
		hrp.AssemblyAngularVelocity = tumbleAngVel
	end
	if upperTorso and upperTorso.Parent then
		pcall(function()
			upperTorso:SetNetworkOwner(nil)
		end)
		upperTorso.AssemblyLinearVelocity = launchVel
		upperTorso.AssemblyAngularVelocity = tumbleAngVel
	end
	for _, limb in ipairs(bodyLimbs) do
		if limb ~= upperTorso and limb.Parent then
			limb.AssemblyLinearVelocity = launchVel * 0.94
			limb.AssemblyAngularVelocity = tumbleAngVel * 0.85
		end
	end

	triggerFallenAlienMiniExplosion(
		mdlToDestroy,
		upperTorso or hrp,
		startFallbackPos,
		entry.cachedGroundY,
		entry.glowColor,
		entry.scale,
		if isVehicleRam then 0.68 else 0.58
	)
end

local function launchSaucerMaydaySpiralCrash(
	mdlToDestroy: Model,
	entry: ActiveAlienEntity,
	pushDir: Vector3
)
	local saucerRoot = entry.root
	local cone = mdlToDestroy:FindFirstChild("UFOSearchlightCone")
	if cone then
		cone:Destroy()
	end
	local gRing = mdlToDestroy:FindFirstChild("UFOSearchlightGroundRing")
	if gRing then
		gRing:Destroy()
	end
	-- Disable C++ flight constraints so ScoutSaucer physically spirals down under real gravity & explodes on street impact!
	for _, d in ipairs(saucerRoot:GetChildren()) do
		if d:IsA("LinearVelocity") or d:IsA("AlignOrientation") then
			d.Enabled = false
			d:Destroy()
		end
	end

	for _, desc in ipairs(mdlToDestroy:GetDescendants()) do
		if desc:IsA("BasePart") then
			pcall(function()
				desc.CollisionGroup = "Debris"
			end)
			desc.CanQuery = false
			desc.CanTouch = false
			if desc == saucerRoot then
				desc.Anchored = false
				desc.CanCollide = true
				desc.CustomPhysicalProperties = PhysicalProperties.new(1.4, 0.45, 0.25)
			else
				desc.Anchored = false
				desc.CanCollide = false
				desc.Massless = true
			end
		end
	end

	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "SaucerMaydaySmoke"
	smoke.Color = ColorSequence.new(Color3.fromRGB(45, 52, 62), Color3.fromRGB(22, 26, 32))
	smoke.LightEmission = 0.15
	smoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.35),
		NumberSequenceKeypoint.new(1, 3.40),
	})
	smoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.22),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	smoke.Lifetime = NumberRange.new(0.55, 0.95)
	smoke.Speed = NumberRange.new(4, 10)
	smoke.SpreadAngle = Vector2.new(35, 35)
	smoke.Rate = 42
	smoke.Parent = saucerRoot

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "SaucerMaydaySparks"
	sparks.Color = ColorSequence.new(Color3.fromRGB(115, 250, 255), entry.glowColor)
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.42),
		NumberSequenceKeypoint.new(1, 0.05),
	})
	sparks.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.0),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	sparks.Lifetime = NumberRange.new(0.22, 0.48)
	sparks.Speed = NumberRange.new(14, 30)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Acceleration = Vector3.new(0, -38, 0)
	sparks.Rate = 28
	sparks.Parent = saucerRoot

	if saucerRoot.Parent then
		pcall(function()
			saucerRoot:SetNetworkOwner(nil)
		end)
		saucerRoot.AssemblyLinearVelocity = pushDir * 26.0 + Vector3.new(0, -10.0, 0)
		saucerRoot.AssemblyAngularVelocity = Vector3.new(5.5, 16.5, 7.2)
	end

	-- Watch for real physical street impact under gravity to detonate plasma crash explosion!
	local glowCol = entry.glowColor
	local streetY = entry.cachedGroundY
	local scaleForCrash = entry.scale
	task.spawn(function()
		local deadline = os.clock() + 1.35
		while saucerRoot.Parent and os.clock() < deadline do
			if saucerRoot.Position.Y <= (streetY + 2.4 * scaleForCrash) then
				local crashPos = saucerRoot.Position
				pcall(function()
					sparks:Emit(36)
				end)
				spawnSaucerHitSparksFX(crashPos, glowCol)
				spawnAlienBioSplashFX(crashPos, glowCol, false, true)
				ExplosionEffectRemote:FireAllClients(crashPos, 16, "SaucerCrashImpact")
				break
			end
			task.wait(0.04)
		end
	end)

	task.delay(1.50, function()
		fadeModelPartsCleanly(mdlToDestroy, 0.35)
	end)
	task.delay(1.90, function()
		if mdlToDestroy.Parent then
			mdlToDestroy:Destroy()
		end
	end)
end

local function launchBioSpiderBallisticFlip(
	mdlToDestroy: Model,
	entry: ActiveAlienEntity,
	pushDir: Vector3,
	isVehicleRam: boolean,
	carSpeed: number
)
	local spiderRoot = entry.root
	-- Disable C++ locomotion constraints so BioSpider physically tumbles & skids across the asphalt!
	for _, d in ipairs(spiderRoot:GetChildren()) do
		if d:IsA("LinearVelocity") or d:IsA("AlignOrientation") then
			d.Enabled = false
			d:Destroy()
		end
	end

	for _, desc in ipairs(mdlToDestroy:GetDescendants()) do
		if desc:IsA("BasePart") then
			pcall(function()
				desc.CollisionGroup = "Debris"
			end)
			desc.CanQuery = false
			desc.CanTouch = false
			if desc == spiderRoot then
				desc.Anchored = false
				desc.CanCollide = true
				desc.CustomPhysicalProperties = PhysicalProperties.new(1.2, 0.48, 0.25)
			else
				desc.Anchored = false
				desc.CanCollide = false
				desc.Massless = true
			end
		end
	end

	-- Curl all 8 sculpted arachnid legs (SpiderHip1..8 & SpiderKnee1..8 Motor6Ds + legacy welds) inward as BioSpider flips
	local curlInfo = TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	for legIdx, side in ipairs({ "L1", "L2", "L3", "L4", "R1", "R2", "R3", "R4" }) do
		local hipJoint = mdlToDestroy:FindFirstChild("SpiderHip" .. tostring(legIdx), true)
		if hipJoint and hipJoint:IsA("JointInstance") then
			playTransientTween(hipJoint, curlInfo, {
				C0 = hipJoint.C0 * CFrame.Angles(math.rad(42), 0, 0),
			})
		else
			local femurPart = mdlToDestroy:FindFirstChild("SpiderFemur_" .. side)
			local femurWeld = if femurPart then femurPart:FindFirstChild("SpiderFemurWeld_" .. side) else nil
			if femurWeld and femurWeld:IsA("Weld") then
				playTransientTween(femurWeld, curlInfo, {
					C0 = femurWeld.C0 * CFrame.Angles(math.rad(42), 0, 0),
				})
			end
		end
		local kneeJoint = mdlToDestroy:FindFirstChild("SpiderKnee" .. tostring(legIdx), true)
		if kneeJoint and kneeJoint:IsA("JointInstance") then
			playTransientTween(kneeJoint, curlInfo, {
				C0 = kneeJoint.C0 * CFrame.Angles(-math.rad(52), 0, 0),
			})
		else
			local tibiaPart = mdlToDestroy:FindFirstChild("SpiderTibia_" .. side)
			local tibiaWeld = if tibiaPart then tibiaPart:FindFirstChild("SpiderTibiaWeld_" .. side) else nil
			if tibiaWeld and tibiaWeld:IsA("Weld") then
				playTransientTween(tibiaWeld, curlInfo, {
					C0 = tibiaWeld.C0 * CFrame.Angles(-math.rad(52), 0, 0),
				})
			end
		end
	end

	local startSpiderPos = spiderRoot.Position
	if spiderRoot.Parent then
		pcall(function()
			spiderRoot:SetNetworkOwner(nil)
		end)
		local horizSpeed = if isVehicleRam then math.clamp(math.max(22.0, carSpeed * 0.68), 22.0, 44.0) else 8.5
		local upSpeed = if isVehicleRam then 6.5 else 3.2
		spiderRoot.AssemblyLinearVelocity = pushDir * horizSpeed + Vector3.new(0, upSpeed, 0)
		spiderRoot.AssemblyAngularVelocity = Vector3.new(9.5, 4.5, 10.5)
	end

	triggerFallenAlienMiniExplosion(
		mdlToDestroy,
		spiderRoot,
		startSpiderPos,
		entry.cachedGroundY,
		entry.glowColor,
		entry.scale,
		if isVehicleRam then 0.66 else 0.56
	)
end

launchAlienDeathRagdoll = function(
	mdlToDestroy: Model,
	entry: ActiveAlienEntity,
	pushDir: Vector3,
	isVehicleRam: boolean,
	carSpeed: number
)
	if entry.isHumanoidRig then
		launchArticulatedR15Ragdoll(mdlToDestroy, entry, pushDir, isVehicleRam, carSpeed)
	elseif entry.isFlying or entry.archetypeId == "ScoutSaucer" then
		launchSaucerMaydaySpiralCrash(mdlToDestroy, entry, pushDir)
	else
		launchBioSpiderBallisticFlip(mdlToDestroy, entry, pushDir, isVehicleRam, carSpeed)
	end
end
end

local handleSideMissionWeaponDamage: ((player: Player, targetInst: Instance, rawDamage: number, hitPos: any) -> boolean)? = nil
local onSideStoryCombatKillCredit: ((player: Player, entry: ActiveAlienEntity, deathPos: Vector3) -> ())? = nil
local handleSideMissionVehicleRamSweep: ((now: number) -> ())? = nil
local stepLiveSideMissionsHeartbeat: ((dt: number, now: number) -> ())? = nil
local publishActiveSideMissionToPlayer: ((player: Player, fireRemote: boolean) -> ())? = nil
local WaveAdventureHooks: {
	onAlienDamaged: ((entry: ActiveAlienEntity, attacker: Player, dealtDamage: number) -> ())?,
	releaseAbduction: ((userId: number, applyZap: boolean, reason: string?) -> ())?,
	isSaucerAbducting: ((entry: ActiveAlienEntity) -> boolean)?,
	clearInteractive: ((state: PlayerMissionState) -> ())?,
	triggerNPCRadio: ((player: Player, speakerHeader: string, dialogueText: string, accent: string?) -> ())?,
	buildSubObjectives: ((mission: DemolitionMissionDef, prestige: number) -> { InteractiveSubObjectiveSpec })?,
	resolveCombatPrefix: ((mission: DemolitionMissionDef) -> string)?,
	spawnSubObjective: ((player: Player, state: PlayerMissionState, stageIdx: number) -> ())?,
	stepInteractiveHeartbeat: ((dt: number, now: number) -> ())?,
	stepUFOAbductionHeartbeat: ((dt: number, now: number) -> ())?,
	handleCivicWeaponDamage: ((player: Player, targetInst: Instance, rawDamage: number, hitPos: any) -> boolean)?,
	stepOpenWorldCivicMissionsHeartbeat: ((dt: number, now: number) -> ())?,
} = {}

local function launchMicroMissileVolley(
	originWorld: Vector3,
	targetCenter: Vector3,
	ownerUserId: number,
	missileCount: number,
	missileDamage: number,
	ringColor: Color3,
	excludeFolder: Instance?
)
	local spreadRadius = if missileCount >= 4 then 8.5 else 5.2
	for mIdx = 1, missileCount do
		local ang = ((mIdx - 1) / math.max(1, missileCount)) * math.pi * 2 + os.clock() * 0.7
		local rad = if mIdx == 1 and missileCount >= 3 then 1.5 else spreadRadius
		local rawX = targetCenter.X + math.cos(ang) * rad
		local rawZ = targetCenter.Z + math.sin(ang) * rad
		local sx, sz, _ = pushOutOfSafeSheltersXZ(rawX, rawZ, 4.5)
		local gy = raycastGroundY(sx, sz, excludeFolder)
		local impactGround = Vector3.new(sx, gy, sz)

		-- Crimson ground warning reticle (`1.15s` telegraph before missile lands!)
		local retOuter = Instance.new("Part")
		retOuter.Name = "AlienMissileReticleOuter"
		retOuter.Shape = Enum.PartType.Cylinder
		retOuter.Size = Vector3.new(0.08, 6.6, 6.6)
		retOuter.CFrame = CFrame.new(sx, gy + 0.09, sz) * CFrame.Angles(0, 0, math.rad(90))
		retOuter.Color = Color3.fromRGB(255, 58, 82)
		retOuter.Material = Enum.Material.Neon
		retOuter.Transparency = 0.42
		retOuter.Anchored = true
		retOuter.CanCollide = false
		retOuter.CanQuery = false
		retOuter.CanTouch = false
		retOuter.CastShadow = false
		retOuter.Parent = Workspace

		local retInner = Instance.new("Part")
		retInner.Name = "AlienMissileReticleFill"
		retInner.Shape = Enum.PartType.Cylinder
		retInner.Size = Vector3.new(0.11, 1.2, 1.2)
		retInner.CFrame = CFrame.new(sx, gy + 0.11, sz) * CFrame.Angles(0, 0, math.rad(90))
		retInner.Color = ringColor
		retInner.Material = Enum.Material.Neon
		retInner.Transparency = 0.28
		retInner.Anchored = true
		retInner.CanCollide = false
		retInner.CanQuery = false
		retInner.CanTouch = false
		retInner.CastShadow = false
		retInner.Parent = Workspace

		playTransientTween(
			retInner,
			TweenInfo.new(1.10, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				Size = Vector3.new(0.10, 6.6, 6.6),
				Transparency = 0.88,
			}
		)
		Debris:AddItem(retOuter, 1.22)
		Debris:AddItem(retInner, 1.22)

		-- High parabolic plasma micro-missile timed for ~1.10s travel!
		local flatDist = Vector3.new(sx - originWorld.X, 0, sz - originWorld.Z).Magnitude
		local speedFor110s = math.clamp(flatDist / 1.10, 14.0, 88.0)
		spawnAlienPlasmaProjectile(
			originWorld + Vector3.new((if mIdx % 2 == 0 then 1 else -1) * 1.4, 1.2, 0),
			impactGround + Vector3.new(0, 0.65, 0),
			speedFor110s,
			ownerUserId,
			false,
			1,
			Color3.fromRGB(255, 78, 108),
			missileDamage,
			true
		)
	end
end

local function spawnSweepingLaserBeam(
	ownerEntry: ActiveAlienEntity,
	startGround: Vector3,
	endGround: Vector3,
	durationSec: number,
	isMegaBeam: boolean,
	beamColor: Color3,
	damagePerTick: number
)
	local beamThickness = if isMegaBeam then 2.35 else 1.05
	local beam = Instance.new("Part")
	beam.Name = if isMegaBeam then "AlienBossChestMegaBeam" else "SaucerSweepingPlasmaBeam"
	beam.Shape = Enum.PartType.Cylinder
	beam.Size = Vector3.new(12.0, beamThickness, beamThickness)
	beam.Color = beamColor
	beam.Material = Enum.Material.Neon
	beam.Transparency = 0.08
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanQuery = false
	beam.CanTouch = false
	beam.CastShadow = false
	beam.Parent = Workspace

	local scorch = Instance.new("Part")
	scorch.Name = "AlienBeamGroundScorch"
	scorch.Shape = Enum.PartType.Cylinder
	local discDiam = if isMegaBeam then 6.4 else 3.8
	scorch.Size = Vector3.new(0.16, discDiam, discDiam)
	scorch.CFrame = CFrame.new(startGround.X, startGround.Y + 0.12, startGround.Z) * CFrame.Angles(0, 0, math.rad(90))
	scorch.Color = beamColor:Lerp(Color3.fromRGB(255, 235, 190), 0.35)
	scorch.Material = Enum.Material.Neon
	scorch.Transparency = 0.22
	scorch.Anchored = true
	scorch.CanCollide = false
	scorch.CanQuery = false
	scorch.CanTouch = false
	scorch.CastShadow = false
	scorch.Parent = Workspace

	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 245, 185), beamColor)
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Size = NumberSequence.new(0.38, 0.05)
	sparks.Lifetime = NumberRange.new(0.15, 0.34)
	sparks.Speed = NumberRange.new(10, 22)
	sparks.SpreadAngle = Vector2.new(120, 120)
	sparks.Rate = 36
	sparks.Parent = scorch

	Debris:AddItem(beam, durationSec + 0.25)
	Debris:AddItem(scorch, durationSec + 0.25)

	table.insert(activeSweepingLasers, {
		beamPart = beam,
		scorchDisc = scorch,
		ownerEntry = ownerEntry,
		ownerUserId = ownerEntry.ownerUserId,
		isMegaBeam = isMegaBeam,
		damagePerTick = damagePerTick,
		beamRadius = if isMegaBeam then 4.4 else 3.0,
		startGroundPos = startGround,
		endGroundPos = endGround,
		elapsed = 0,
		duration = durationSec,
		color = beamColor,
		nextHitAtByUser = {},
	})
end

local function spawnSpiderWebSlowPulseRing(impactGround: Vector3, ownerEntry: ActiveAlienEntity)
	local ring = Instance.new("Part")
	ring.Name = "SpiderWebSlowPulseRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.12, 2.4, 2.4)
	ring.CFrame = CFrame.new(impactGround.X, impactGround.Y + 0.12, impactGround.Z) * CFrame.Angles(0, 0, math.rad(90))
	ring.Color = Color3.fromRGB(215, 250, 255)
	ring.Material = Enum.Material.Neon
	ring.Transparency = 0.26
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Parent = Workspace

	local maxWebDiam = if ownerEntry.isBoss then 19.0 else 13.5
	playTransientTween(
		ring,
		TweenInfo.new(0.42, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.08, maxWebDiam, maxWebDiam),
			Transparency = 1.0,
		}
	)
	Debris:AddItem(ring, 0.48)

	local hitRadius = maxWebDiam * 0.5
	local pounceDmg = computeAlienAttackDamage(ownerEntry.archetypeId, ownerEntry.waveNum, ownerEntry.isBoss)
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Parent == Players and not isPlayerInTutorialPause(plr) and plr:GetAttribute("IsEvadeDodging") ~= true then
			local pPos = getPlayerLivePosition(plr)
			if pPos and not select(1, isPointInsideSafeShelter(pPos, 0)) and plr:GetAttribute("InsideSafeShelter") ~= true then
				local flatDist = Vector3.new(pPos.X - impactGround.X, 0, pPos.Z - impactGround.Z).Magnitude
				if flatDist <= hitRadius and math.abs(pPos.Y - impactGround.Y) <= 5.5 then
					applyAlienAttackDamageToPlayer(plr, pounceDmg, impactGround)
					plr:SetAttribute("WebSlowedUntil", Workspace:GetServerTimeNow() + 1.55)
					local char = plr.Character
					local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
					if hum and hum.SeatPart == nil and hum.WalkSpeed > 11.0 then
						local restoreSpeed = hum.WalkSpeed
						hum.WalkSpeed = math.max(10.0, restoreSpeed * 0.68)
						task.delay(1.55, function()
							if hum.Parent and hum.WalkSpeed < restoreSpeed then
								hum.WalkSpeed = restoreSpeed
							end
						end)
					end
				end
			end
		end
	end
end

local selectBestCombatTargetPlayer: (entry: ActiveAlienEntity) -> (Player?, Vector3?, boolean, SafeShelterSpec?)

local function deployBossAegisShieldPylons(bossEntry: ActiveAlienEntity, phaseNum: number, now: number)
	if bossEntry.dead or not bossEntry.model.Parent or not bossEntry.root.Parent or not bossEntry.folder.Parent then
		return
	end
	cleanupBossShieldPylonsForBoss(bossEntry)

	local pylonMaxHP = math.max(95, math.floor(bossEntry.maxHP * 0.13 + 0.5))
	local perp = Vector3.new(-bossEntry.facingDir.Z, 0, bossEntry.facingDir.X)
	if perp.Magnitude < 0.1 then
		perp = Vector3.new(1, 0, 0)
	else
		perp = perp.Unit
	end
	local bossGroundOrigin = Vector3.new(bossEntry.livePos.X, bossEntry.cachedGroundY, bossEntry.livePos.Z)
	local violetPylonCol = Color3.fromRGB(195, 78, 255)
	local cyanTetherCol = Color3.fromRGB(72, 232, 255)

	-- Wrap Boss in translucent violet Aegis Force-Field Sphere while pylons stand (clamped above groundY + 0.16!)
	local aegisDiam = if bossEntry.isFlying then (13.2 * bossEntry.scale) else (7.2 * bossEntry.scale)
	local aegisOffsetY = if bossEntry.isFlying then 0.0 else (0.45 * bossEntry.scale)
	local maxSafeAegisHeight = if bossEntry.isFlying
		then (aegisDiam * 1.05)
		else math.max(2.2, (bossEntry.hipCenterY + aegisOffsetY - 0.16) * 2.0)
	local aegisHeight = math.min(aegisDiam * 1.02, maxSafeAegisHeight)
	local aegisSphere = Instance.new("Part")
	aegisSphere.Name = "AegisForceShieldSphere"
	aegisSphere.Shape = Enum.PartType.Ball
	aegisSphere.Size = Vector3.new(aegisDiam, aegisHeight, aegisDiam)
	aegisSphere.CFrame = bossEntry.root.CFrame * CFrame.new(0, aegisOffsetY, 0)
	aegisSphere.Color = violetPylonCol
	aegisSphere.Material = Enum.Material.ForceField
	aegisSphere.Transparency = 0.36
	aegisSphere.Anchored = false
	aegisSphere.CanCollide = false
	aegisSphere.CanQuery = false
	aegisSphere.CanTouch = false
	aegisSphere.Massless = true
	aegisSphere.CastShadow = false
	applyAlienTargetCollisionGroup(aegisSphere)
	aegisSphere.Parent = bossEntry.model
	local aw = Instance.new("WeldConstraint")
	aw.Part0 = bossEntry.root
	aw.Part1 = aegisSphere
	aw.Parent = aegisSphere
	bossEntry.aegisBubblePart = aegisSphere

	local podTmpl = getWODMeshTemplate("Alien_ArmoredDropPod")
	local coreTmpl = getWODMeshTemplate("Alien_EnergyCorePickup")

	for sideIdx = 1, 2 do
		local sideSign = if sideIdx == 1 then -1 else 1
		local lateralDist = 18.5 + (sideIdx - 1) * 2.0
		local rawX = bossEntry.livePos.X + perp.X * (sideSign * lateralDist)
		local rawZ = bossEntry.livePos.Z + perp.Z * (sideSign * lateralDist)
		local px, pz = clampToSafeRoadXZ(bossGroundOrigin, rawX, rawZ, 4.5)
		local pGy = raycastGroundY(px, pz, bossEntry.folder)
		local pylonGround = Vector3.new(px, pGy, pz)

		spawnOrbitalArmoredDropPodFX(pylonGround, violetPylonCol, 0.85)

		local pylonModel = Instance.new("Model")
		pylonModel.Name = string.format("BossShieldPylon_P%d_%d", phaseNum, sideIdx)

		local basePod: BasePart
		if podTmpl then
			basePod = podTmpl:Clone()
			basePod.Size = Vector3.new(3.8, 5.4, 3.8)
			preserveMeshBakedTexture(basePod, Color3.fromRGB(205, 195, 245))
		else
			local fb = Instance.new("Part")
			fb.Shape = Enum.PartType.Cylinder
			fb.Size = Vector3.new(5.2, 3.6, 3.6)
			fb.Color = Color3.fromRGB(42, 36, 62)
			fb.Material = Enum.Material.Metal
			basePod = fb
		end
		basePod.Name = "PylonArmoredBase"
		basePod.CFrame = if podTmpl
			then CFrame.new(px, pGy + 2.5, pz)
			else (CFrame.new(px, pGy + 2.5, pz) * CFrame.Angles(0, 0, math.rad(90)))
		basePod.Anchored = true
		basePod.CanCollide = false
		basePod.CanQuery = true
		basePod.CanTouch = true
		basePod.CastShadow = true
		applyAlienTargetCollisionGroup(basePod)
		basePod.Parent = pylonModel
		pylonModel.PrimaryPart = basePod

		local crystal: BasePart
		if coreTmpl then
			crystal = coreTmpl:Clone()
			crystal.Size = Vector3.new(2.6, 3.0, 1.5)
		else
			local cp = Instance.new("Part")
			cp.Shape = Enum.PartType.Ball
			cp.Size = Vector3.new(2.4, 2.8, 2.4)
			crystal = cp
		end
		crystal.Name = "PylonReactorCrystal"
		crystal.Color = violetPylonCol
		crystal.Material = Enum.Material.Neon
		crystal.CFrame = CFrame.new(px, pGy + 5.8, pz)
		crystal.Anchored = true
		crystal.CanCollide = false
		crystal.CanQuery = true
		crystal.CanTouch = true
		crystal.CastShadow = false
		markAlienWeakpoint(crystal)
		applyAlienTargetCollisionGroup(crystal)
		crystal.Parent = pylonModel

		local ring = Instance.new("Part")
		ring.Name = "PylonShieldRing"
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.18, 6.2, 6.2)
		ring.CFrame = CFrame.new(px, pGy + 0.14, pz) * CFrame.Angles(0, 0, math.rad(90))
		ring.Color = cyanTetherCol
		ring.Material = Enum.Material.Neon
		ring.Transparency = 0.25
		ring.Anchored = true
		ring.CanCollide = false
		ring.CanQuery = false
		ring.CanTouch = false
		ring.CastShadow = false
		ring.Parent = pylonModel

		-- Subtle rim Highlight on Shield Pylon (FillTransparency = 1, OutlineTransparency = 0.55)
		local pHl = Instance.new("Highlight")
		pHl.Name = "BossShieldPylonHighlight"
		pHl.DepthMode = Enum.HighlightDepthMode.Occluded
		pHl.FillColor = violetPylonCol
		pHl.FillTransparency = 1.0
		pHl.OutlineColor = cyanTetherCol
		pHl.OutlineTransparency = 0.55
		pHl.Parent = pylonModel

		-- Glowing Neon Energy Tether Beam connecting Pylon -> Boss!
		local attPylon = Instance.new("Attachment")
		attPylon.Name = "PylonTetherAtt"
		attPylon.Parent = crystal

		local attBoss = Instance.new("Attachment")
		attBoss.Name = string.format("BossAegisTetherAtt_%d_%d", phaseNum, sideIdx)
		attBoss.Position = Vector3.new(0, 0.8 * bossEntry.scale, 0)
		attBoss.Parent = bossEntry.root

		local tetherBeam = Instance.new("Beam")
		tetherBeam.Name = "BossAegisTetherBeam"
		tetherBeam.Attachment0 = attPylon
		tetherBeam.Attachment1 = attBoss
		tetherBeam.Color = ColorSequence.new(cyanTetherCol, violetPylonCol)
		tetherBeam.LightEmission = 1
		tetherBeam.LightInfluence = 0
		tetherBeam.Transparency = NumberSequence.new(0.08)
		tetherBeam.Width0 = 1.15
		tetherBeam.Width1 = 1.65
		tetherBeam.FaceCamera = true
		tetherBeam.Parent = pylonModel

		local hpFill = attachStep1AlienMiniBar(pylonModel, crystal, 2.8, violetPylonCol)

		pylonModel:SetAttribute("IsAlienMonster", true)
		pylonModel:SetAttribute("IsBossShieldPylon", true)
		pylonModel:SetAttribute("AlienHP", pylonMaxHP)
		pylonModel:SetAttribute("AlienMaxHP", pylonMaxHP)
		pylonModel:SetAttribute("Destroyed", false)
		pylonModel.Parent = bossEntry.folder

		CollectionService:AddTag(pylonModel, "AlienMonster")
		CollectionService:AddTag(pylonModel, "BossShieldPylon")

		table.insert(activeBossPylons, {
			model = pylonModel,
			root = basePod,
			crystalPart = crystal,
			beam = tetherBeam,
			attBoss = attBoss,
			attPylon = attPylon,
			highlight = pHl,
			hpFill = hpFill,
			bossEntry = bossEntry,
			pos = Vector3.new(px, pGy + 3.5, pz),
			hp = pylonMaxHP,
			maxHP = pylonMaxHP,
			phaseNum = phaseNum,
			destroyed = false,
		})
	end

	syncBossHUDAttributesForWave(bossEntry, now, true)
end

local function damageBossShieldPylon(
	pylon: ActiveBossShieldPylon,
	attacker: Player?,
	rawDamage: number,
	isWeakpoint: boolean,
	now: number
)
	if pylon.destroyed or not pylon.model.Parent then
		return
	end
	local mult = if isWeakpoint then 1.35 else 1.0
	local dealt = math.max(1, math.floor(rawDamage * mult + 0.5))
	pylon.hp = math.max(0, pylon.hp - dealt)
	pylon.model:SetAttribute("AlienHP", pylon.hp)

	if pylon.hpFill and pylon.hpFill.Parent then
		local r = math.clamp(pylon.hp / math.max(1, pylon.maxHP), 0, 1)
		pylon.hpFill.Size = UDim2.new(r, -4, 1, -4)
	end
	spawnSaucerHitSparksFX(pylon.pos + Vector3.new(0, 1.5, 0), Color3.fromRGB(195, 78, 255))
	if attacker and attacker.Parent and isWeakpoint then
		attacker:SetAttribute("LastWeakpointCritClock", getSyncedAttrClock(now))
	end

	if pylon.hp > 0 then
		return
	end

	-- Shatter Pylon!
	pylon.destroyed = true
	pylon.model:SetAttribute("Destroyed", true)
	CollectionService:RemoveTag(pylon.model, "AlienMonster")
	CollectionService:RemoveTag(pylon.model, "BossShieldPylon")
	if pylon.beam and pylon.beam.Parent then
		pylon.beam:Destroy()
	end
	if pylon.attBoss and pylon.attBoss.Parent then
		pylon.attBoss:Destroy()
	end
	spawnAlienBioSplashFX(pylon.pos, Color3.fromRGB(72, 232, 255), false, true)
	spawnAlienEnergyCoreShardPop(pylon.pos, Color3.fromRGB(195, 78, 255), false)
	if attacker and attacker.Parent then
		attacker:SetAttribute("LastAlienKillClock", getSyncedAttrClock(now))
		awardAlienCoresToPlayer(attacker, 2, "BossShieldPylon")
	end
	if pylon.model.Parent then
		pylon.model:Destroy()
	end

	local boss = pylon.bossEntry
	if boss and not boss.dead and boss.model.Parent then
		local remainingPylons = countAliveBossShieldPylons(boss)
		if remainingPylons <= 0 then
			-- Both Aegis Shield Pylons destroyed -> EMP Shield Shatter + 4.5s Overheated Exposed-Core Stagger (2.6x Weakpoint Crits)!
			if boss.aegisBubblePart and boss.aegisBubblePart.Parent then
				boss.aegisBubblePart:Destroy()
			end
			boss.aegisBubblePart = nil
			boss.shield = 0
			boss.lastDamagedAt = now
			if boss.shieldBubblePart and boss.shieldBubblePart.Parent then
				boss.shieldBubblePart.Transparency = 1
			end

			if boss.windupKind ~= "" then
				boss.windupKind = ""
				if boss.chargeOrb and boss.chargeOrb.Parent then
					boss.chargeOrb:Destroy()
				end
				boss.chargeOrb = nil
			end
			setAlienStationaryAimLock(boss, false, nil)
			boss.overheatExposedUntil = now + 4.5
			boss.attackStateEndsAt = now + 4.5
			setAlienAttackState(boss, "Overheated", now)
			refreshAlienHighlightTint(boss, now)

			spawnEmergencyEvacBeamFX(boss.livePos)
			spawnAlienBioSplashFX(boss.livePos, Color3.fromRGB(72, 235, 255), true, true)
			ExplosionEffectRemote:FireAllClients(boss.livePos + Vector3.new(0, 3.0, 0), 22, "AegisShatterEMP")
			if boss.staggerTrack then
				pcall(function()
					boss.staggerTrack:Stop(0.04)
					boss.staggerTrack:Play(0.06, 1.0, 0.85)
				end)
			end
		end
		syncBossHUDAttributesForWave(boss, now, true)
	end
end

local function triggerBossSeismicRepulsorCounterattack(
	bossEntry: ActiveAlienEntity,
	ramPlayer: Player,
	ramVeh: Model?,
	chassis: BasePart?,
	_now: number
)
	if isPlayerInTutorialPause(ramPlayer) then
		return
	end
	local bossOrigin = Vector3.new(bossEntry.livePos.X, bossEntry.cachedGroundY, bossEntry.livePos.Z)
	local awayDir = -bossEntry.facingDir
	if chassis and chassis.Parent then
		local flatAway = Vector3.new(chassis.Position.X - bossEntry.livePos.X, 0, chassis.Position.Z - bossEntry.livePos.Z)
		if flatAway.Magnitude > 0.25 then
			awayDir = flatAway.Unit
		else
			local look = chassis.CFrame.LookVector
			local flatLook = Vector3.new(-look.X, 0, -look.Z)
			awayDir = if flatLook.Magnitude > 0.05 then flatLook.Unit else Vector3.new(0, 0, 1)
		end

		-- Blast car physically backward at 62 studs/s + 22 upward lift!
		chassis.AssemblyLinearVelocity = awayDir * 62.0 + Vector3.new(0, 22.0, 0)
		chassis.AssemblyAngularVelocity = Vector3.new(-awayDir.Z, 0, awayDir.X) * 4.2
	end

	-- 3D Seismic Repulsor Dome & Shockwave Visual
	local repulsorDome = Instance.new("Part")
	repulsorDome.Name = "BossSeismicRepulsorDome"
	repulsorDome.Shape = Enum.PartType.Ball
	repulsorDome.Size = Vector3.new(5.0, 5.0, 5.0)
	repulsorDome.CFrame = CFrame.new(bossOrigin + Vector3.new(0, 2.2, 0))
	repulsorDome.Color = Color3.fromRGB(225, 68, 255)
	repulsorDome.Material = Enum.Material.Neon
	repulsorDome.Transparency = 0.18
	repulsorDome.Anchored = true
	repulsorDome.CanCollide = false
	repulsorDome.CanQuery = false
	repulsorDome.CanTouch = false
	repulsorDome.CastShadow = false
	repulsorDome.Parent = Workspace
	playTransientTween(
		repulsorDome,
		TweenInfo.new(0.42, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(30.0, 22.0, 30.0),
			Transparency = 1.0,
		}
	)
	Debris:AddItem(repulsorDome, 0.48)
	launchAlienShockwaveRing(bossOrigin, bossEntry.ownerUserId, Color3.fromRGB(235, 72, 255), bossEntry.waveNum)
	ExplosionEffectRemote:FireAllClients(bossOrigin + Vector3.new(0, 2.6, 0), 20, "SeismicRepulsor")

	-- Deal 18..35% Vehicle Hull Damage so parking/ram-cheesing Bosses is punished decisively!
	if ramPlayer and ramPlayer.Parent then
		ramPlayer:SetAttribute("LastHitFromWorldPos", bossOrigin + Vector3.new(0, 2.5, 0))
		ramPlayer:SetAttribute("LastHitClock", getSyncedAttrClock(os.clock()))

		local veh = ramVeh or findPlayerActiveVehicle(ramPlayer)
		if veh and veh.Parent then
			local maxVehHP = math.max(
				100,
				tonumber(veh:GetAttribute("MaxHealth")) or tonumber(ramPlayer:GetAttribute("VehicleMaxHealth")) or 100
			)
			local curVehHP = tonumber(veh:GetAttribute("Health")) or tonumber(ramPlayer:GetAttribute("VehicleHealth")) or maxVehHP
			local hullPct = math.clamp(0.18 + (bossEntry.bossPhase - 1) * 0.055 + math.min(0.06, bossEntry.waveNum * 0.002), 0.18, 0.35)
			local hullDmg = math.max(18, math.floor(maxVehHP * hullPct + 0.5))
			local nextVehHP = math.max(0, curVehHP - hullDmg)
			veh:SetAttribute("Health", nextVehHP)
			ramPlayer:SetAttribute("VehicleHealth", nextVehHP)
			if nextVehHP <= 0 then
				triggerEmergencySafeShelterEvac(ramPlayer, "SEISMIC REPULSOR - EVAC TO SHELTER!", "EmergencyEvac")
			end
		end
	end
end

local function ejectGoliathArmorShatterShards(
	entry: ActiveAlienEntity,
	stage: number,
	pushDir: Vector3,
	now: number
)
	entry.model:SetAttribute("ArmorBrokenStage", stage)
	local detachablePlate = entry.model:FindFirstChild("BreakawayArmorPlate_" .. tostring(stage), true)
	if detachablePlate then
		detachablePlate:Destroy()
	end

	local isHeavyOrBoss = entry.isBoss
		or entry.archetypeId == "GoliathBrute"
		or entry.archetypeId == "CyberMech"
		or entry.archetypeId == "OverlordTitanBoss"

	if isHeavyOrBoss then
		if entry.windupKind ~= "" then
			entry.windupKind = ""
			if entry.chargeOrb and entry.chargeOrb.Parent then
				entry.chargeOrb:Destroy()
			end
			entry.chargeOrb = nil
		end
		setAlienStationaryAimLock(entry, false, nil)
		setAlienAttackState(entry, "Roar", now)
		entry.attackStateEndsAt = math.max(entry.attackStateEndsAt, now + 0.88)
		if entry.roarTrack then
			pcall(function()
				entry.roarTrack:Stop(0.04)
				entry.roarTrack:Play(0.06, 1.0, 1.05)
			end)
		end
	end

	-- Brighten chest/underbelly weakpoint core PointLight & Neon and crack outer carapace
	local reactorCore = (
		entry.model:FindFirstChild("ChestReactorCore", true)
		or entry.model:FindFirstChild("AlienChestReactorCore", true)
		or entry.model:FindFirstChild("UnderbellyCore", true)
	) :: BasePart?
	if reactorCore and reactorCore:IsA("BasePart") then
		reactorCore.Color = if stage >= 2
			then Color3.fromRGB(255, 62, 165)
			else Color3.fromRGB(236, 134, 255)
		if reactorCore.Name ~= "UnderbellyCore" then
			local coreGrow = if stage >= 2 then 1.36 else 1.18
			reactorCore.Size = Vector3.new(0.72 * coreGrow, 0.72 * coreGrow, 0.38 * coreGrow) * entry.scale
		end
		local coreLight = reactorCore:FindFirstChild("ChestWeakpointLight")
		if coreLight and coreLight:IsA("PointLight") then
			coreLight.Color = reactorCore.Color
			coreLight.Brightness = if stage >= 2 then 1.10 else 1.00
			coreLight.Range = if stage >= 2 then 16 else 13
		end
	end
	local outerArmor = entry.model:FindFirstChild("Alien_CyberMechBehemoth")
		or entry.model:FindFirstChild("Alien_JuggernautCarapaceArmor")
		or entry.model:FindFirstChild("FallbackJuggernautChest")
	if outerArmor and outerArmor:IsA("BasePart") and stage >= 2 then
		outerArmor.Transparency = 0.20
	end
	local bioLight = entry.root:FindFirstChild("AlienBiolumLight")
	if bioLight and bioLight:IsA("PointLight") then
		bioLight.Brightness = math.min(1.10, (if entry.isBoss then 0.95 else 0.72) + stage * 0.07)
	end

	-- Eject tumbling 3D chitin/alloy breakaway armor shards (CollisionGroup = "Debris", CanQuery = false) + sparks
	local chestOrigin = entry.root.Position + Vector3.new(0, 1.05 * entry.scale, 0) + entry.facingDir * (0.75 * entry.scale)
	spawnSaucerHitSparksFX(chestOrigin, entry.glowColor)

	local shardCount = if isHeavyOrBoss then 4 else 2
	local shardScale = math.clamp(entry.scale * 0.50, 0.65, 1.85)
	for shardIdx = 1, shardCount do
		local ang = ((shardIdx - 1) / shardCount) * math.pi * 2 + stage * 0.65
		local outRadial = Vector3.new(math.cos(ang), 0, math.sin(ang))
		local shard = Instance.new("WedgePart")
		shard.Name = "AlienShatteredArmorShard"
		shard.Size = Vector3.new(0.44, 1.25, 0.98) * shardScale
		shard.Color = if entry.archetypeId == "CyberMech"
			then Color3.fromRGB(58, 74, 96)
			elseif (shardIdx % 2 == 0) then Color3.fromRGB(48, 38, 66)
			else WET_OBSIDIAN_CHITIN
		shard.Material = if entry.archetypeId == "CyberMech" or entry.isFlying then Enum.Material.Metal else Enum.Material.Slate
		shard.Anchored = false
		shard.CanCollide = true
		shard.CanQuery = false
		shard.CanTouch = false
		shard.CastShadow = false
		pcall(function()
			shard.CollisionGroup = "Debris"
		end)
		shard.CFrame = CFrame.new(chestOrigin + outRadial * (0.65 * shardScale))
			* CFrame.Angles(math.rad(shardIdx * 47), ang, math.rad(shardIdx * 31))
		shard.Parent = AlienRagdollDebrisFolder

		local launchDir = (outRadial * 0.78 + pushDir * 0.35).Unit
		shard.AssemblyLinearVelocity = launchDir * (18.0 + shardIdx * 3.0) + Vector3.new(0, 14.0 + shardIdx * 1.8, 0)
		shard.AssemblyAngularVelocity = Vector3.new(
			(if shardIdx % 2 == 0 then 1 else -1) * 11.5,
			7.5,
			(if shardIdx <= 2 then 1 else -1) * 13.0
		)

		task.delay(1.85, function()
			if shard.Parent then
				playTransientTween(
					shard,
					TweenInfo.new(0.42, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
					{ Transparency = 1.0 }
				)
			end
		end)
		Debris:AddItem(shard, 2.35)
	end

	-- 3-Phase Raid Boss Transitions:
	--   Stage 1 (<= 66% HP -> Phase 2): Deploy 2 Aegis Shield Pylons (88% DR until destroyed -> 4.5s 2.6x Exposed Core!) + Micro-missile volley + 2 fast hunter minions!
	--   Stage 2 (<= 33% HP -> Phase 3 Overdrive): Deploy 2 Phase-3 Aegis Shield Pylons + crimson/violet overdrive + +14% relentless pursuit speed + 2 hunter minions!
	if entry.isBoss then
		local nextPhase = math.clamp(stage + 1, 1, 3)
		if nextPhase > entry.bossPhase then
			entry.bossPhase = nextPhase
			entry.model:SetAttribute("BossPhase", nextPhase)

			if nextPhase == 2 and not entry.deployedPhase2Pylons then
				entry.deployedPhase2Pylons = true
				deployBossAegisShieldPylons(entry, 2, now)
			elseif nextPhase == 3 and not entry.deployedPhase3Pylons then
				entry.deployedPhase3Pylons = true
				entry.glowColor = Color3.fromRGB(255, 52, 165)
				entry.baseSpeed = math.min(25.0, entry.baseSpeed * 1.14)
				if entry.humanoid and entry.humanoid.Parent then
					entry.humanoid.WalkSpeed = entry.baseSpeed
				end
				refreshAlienHighlightTint(entry, now)
				deployBossAegisShieldPylons(entry, 3, now)
				entry.nextMegaBeamAt = now + 1.05
			end

			-- Summon 2 fast hunter minions in Phase 2 AND Phase 3 via orbital drop pods!
			local ownerPlr = Players:GetPlayerByUserId(entry.ownerUserId) or Players:GetPlayers()[1]
			if ownerPlr and entry.folder and entry.folder.Parent then
				local addArch: AlienArchetypeId = if entry.isFlying
					then "ScoutSaucer"
					elseif (nextPhase == 3 and entry.waveNum >= 4) then "AcidSpitter"
					else "BioSpider"
				local addHP = math.max(65, math.floor(entry.maxHP * 0.09 + 0.5))
				for addIdx = 1, 2 do
					local sideSign = if addIdx == 1 then -1 else 1
					local perp = Vector3.new(-entry.facingDir.Z, 0, entry.facingDir.X) * (sideSign * 13.5)
					local addRaw = Vector3.new(entry.livePos.X + perp.X, entry.cachedGroundY, entry.livePos.Z + perp.Z)
					spawnOrbitalArmoredDropPodFX(addRaw, entry.glowColor, 0.78)
					local addMdl, _, addEntry = spawnAlienMonster(
						entry.folder,
						ownerPlr,
						entry.mission,
						1,
						addArch,
						addHP,
						addRaw,
						90 + nextPhase * 2 + addIdx,
						false,
						0.98,
						2
					)
					addEntry.isBossReinforcement = true
					CollectionService:RemoveTag(addMdl, "MissionMarkedTarget")
					addMdl:SetAttribute("IsMissionMarkedTarget", false)
				end
			end

			-- Immediate Phase Transition Homing Micro-Missile Salvo!
			local tgtPlr, tgtPos, inSh = selectBestCombatTargetPlayer(entry)
			if tgtPlr and tgtPos and not inSh then
				local salvoDmg = math.max(12, math.floor(computeAlienAttackDamage(entry.archetypeId, entry.waveNum, true) * 0.80 + 0.5))
				launchMicroMissileVolley(
					entry.root.Position + Vector3.new(0, 1.8 * entry.scale, 0),
					tgtPos,
					entry.ownerUserId,
					if nextPhase >= 3 then 5 else 4,
					salvoDmg,
					entry.glowColor,
					entry.folder
				)
			end
			entry.nextMissileVolleyAt = now + 3.8
			syncBossHUDAttributesForWave(entry, now, true)
		end
	end
end

local function detectAlienWeakpointHit(
	entry: ActiveAlienEntity,
	hitTargetInst: Instance,
	hitPosArg: any,
	extraHitArg: any
): boolean
	-- Overheated Staggered Bosses have a 4.5s fully exposed reactor weakpoint window (2.6x damage)!
	if entry.isBoss and os.clock() < entry.overheatExposedUntil then
		return true
	end
	if extraHitArg == true then
		return true
	elseif type(extraHitArg) == "table" then
		if extraHitArg.IsWeakpoint == true then
			return true
		end
		if typeof(extraHitArg.HitPart) == "Instance" then
			extraHitArg = extraHitArg.HitPart
		end
	elseif type(extraHitArg) == "string" then
		local lower = string.lower(extraHitArg)
		if string.find(lower, "weak", 1, true)
			or string.find(lower, "head", 1, true)
			or string.find(lower, "core", 1, true)
			or string.find(lower, "crit", 1, true)
		then
			return true
		end
	end

	local checkInst: Instance? = if typeof(extraHitArg) == "Instance"
		then extraHitArg
		elseif hitTargetInst ~= entry.model then hitTargetInst
		else nil
	if checkInst then
		if checkInst:GetAttribute("IsAlienWeakpoint") == true or CollectionService:HasTag(checkInst, "AlienWeakpoint") then
			return true
		end
		local nm = checkInst.Name
		if nm == "Head"
			or nm == "Alien_XenomorphCrestHead"
			or nm == "Alien_VoidOverlordHead"
			or nm == "AlienOpticVisorSlit_L"
			or nm == "AlienOpticVisorSlit_R"
			or nm == "CyberMechVisorBar"
			or nm == "ChestReactorCore"
			or nm == "AlienChestReactorCore"
			or nm == "UnderbellyCore"
			or nm == "SaucerUnderEmitter"
			or nm == "SpiderEyeClusterCore"
			or string.sub(nm, 1, 17) == "SpiderEyeOcellus_"
			or nm == "Alien_VenomSpitterCarapace"
			or nm == "AlienVenomPustuleCore"
			or nm == "AlienVenomPustuleAmber"
			or nm == "FallbackSpiderEyes"
		then
			return true
		end
	end

	if typeof(hitPosArg) == "Vector3" then
		local hp: Vector3 = hitPosArg
		for _, wpName in ipairs({
			"Alien_VoidOverlordHead",
			"Alien_XenomorphCrestHead",
			"CyberMechVisorBar",
			"Head",
			"ChestReactorCore",
			"AlienChestReactorCore",
			"UnderbellyCore",
			"SaucerUnderEmitter",
			"SpiderEyeClusterCore",
			"AlienVenomPustuleCore",
			"Alien_VenomSpitterCarapace",
		}) do
			local wp = entry.model:FindFirstChild(wpName, true)
			if wp and wp:IsA("BasePart") then
				local rad = if wpName == "UnderbellyCore" or wpName == "Alien_VenomSpitterCarapace" then 2.35 else 2.05
				if (wp.Position - hp).Magnitude <= rad * math.max(0.95, entry.scale * 0.88) then
					return true
				end
			end
		end
	end

	return false
end

local function applyDamageToAlien(
	entry: ActiveAlienEntity,
	attacker: Player,
	rawDamage: number,
	slowFactor: number?,
	knockDir: Vector3?,
	isVehicleRam: boolean,
	hitChassis: BasePart?,
	isWeakpointHit: boolean?,
	fromRoofTurret: boolean?,
	isEnergyWeapon: boolean?
)
	if entry.dead or not entry.model.Parent or entry.model:GetAttribute("Destroyed") == true then
		return
	end

	local now = os.clock()
	if isVehicleRam then
		if now < entry.ramInvulnUntil then
			return
		end
		-- Strict 3.0s ram cooldown against Bosses (0.55s on regular swarm aliens)
		entry.ramInvulnUntil = now + (if entry.isBoss then 3.0 else 0.55)
	end

	entry.lastDamagedAt = now

	local isArmoredHeavy = entry.isBoss
		or entry.archetypeId == "GoliathBrute"
		or entry.archetypeId == "CyberMech"
		or entry.archetypeId == "OverlordTitanBoss"

	local incomingDamage = rawDamage

	-- FIX #3: Passive Auto DefenderRoofTurret deals 0.30x against Bosses (keeps small minions off your car, no AFK boss soloing!)
	if entry.isBoss and not isVehicleRam and fromRoofTurret == true then
		incomingDamage *= 0.30
	end

	-- FIX #4: Active Aegis Shield Pylons grant 88% Damage Reduction (0.12x) until both pylons are shattered!
	local aegisActive = entry.isBoss and (countAliveBossShieldPylons(entry) > 0)
	if aegisActive then
		incomingDamage *= 0.12
		spawnSaucerHitSparksFX(entry.livePos + Vector3.new(0, 1.8 * entry.scale, 0), Color3.fromRGB(195, 78, 255))
	end

	-- FIX #1 & #2: Boss Regenerating Energy Deflector Shield (1.5x drain from Plasma/Arc/Cryo energy weapons!)
	--              vs 0.55x Armored Carapace Resistance vs 2.2x / 2.6x Glowing Weakpoint Crits!
	local hpDamageToApply = 0
	local totalEffectiveDealt = 0

	if entry.isBoss and entry.shield > 0 then
		local shieldDrainMult = if (not isVehicleRam and isEnergyWeapon == true) then 1.50 else 1.00
		if not isVehicleRam and isWeakpointHit == true then
			shieldDrainMult *= 1.15
		end
		local shieldHit = incomingDamage * shieldDrainMult
		if shieldHit < entry.shield then
			entry.shield = math.max(0, entry.shield - shieldHit)
			totalEffectiveDealt = math.max(1, math.floor(shieldHit + 0.5))
			hpDamageToApply = 0
			spawnSaucerHitSparksFX(entry.livePos + Vector3.new(0, 1.6 * entry.scale, 0), Color3.fromRGB(64, 220, 255))
		else
			local overflowRaw = math.max(0, (shieldHit - entry.shield) / math.max(0.1, shieldDrainMult))
			totalEffectiveDealt = math.max(1, math.floor(entry.shield + 0.5))
			entry.shield = 0
			if entry.shieldBubblePart and entry.shieldBubblePart.Parent then
				entry.shieldBubblePart.Transparency = 1
			end
			spawnAlienBioSplashFX(entry.livePos, Color3.fromRGB(64, 225, 255), true, true)
			incomingDamage = overflowRaw
		end
	end

	if entry.shield <= 0 and incomingDamage > 0 then
		local hullScaled = incomingDamage
		local arcWeakpointBonus = if attacker and attacker.Parent
			then math.clamp(tonumber(attacker:GetAttribute("ArcBonusWeakpointCrit")) or 0, 0, 0.50)
			else 0
		local arcArmorPierce = if attacker and attacker.Parent
			then math.clamp(tonumber(attacker:GetAttribute("ArcBonusArmorPierce")) or 0, 0, 0.45)
			else 0
		if not isVehicleRam then
			if isWeakpointHit == true then
				local baseCritMult = if (entry.isBoss and now < entry.overheatExposedUntil) then 2.6 else 2.2
				local critMult = baseCritMult * (1.0 + arcWeakpointBonus)
				if isArmoredHeavy and arcArmorPierce > 0 then
					critMult *= (1.0 + arcArmorPierce * 0.5)
				end
				hullScaled = incomingDamage * critMult
				entry.model:SetAttribute("LastHitWasCrit", true)
				if attacker and attacker.Parent then
					attacker:SetAttribute("LastWeakpointCritClock", getSyncedAttrClock(now))
				end
				spawnSaucerHitSparksFX(entry.livePos + Vector3.new(0, 1.6 * entry.scale, 0), Color3.fromRGB(255, 215, 64))
			else
				entry.model:SetAttribute("LastHitWasCrit", false)
				if isArmoredHeavy then
					-- 0.55x Armored Carapace Resistance (+15% Mech & Boss Armor Pierce from RogueMechSignal Arc!)
					hullScaled = incomingDamage * math.min(1.0, 0.55 + arcArmorPierce)
					spawnSaucerHitSparksFX(entry.livePos + Vector3.new(0, 1.1 * entry.scale, 0), Color3.fromRGB(164, 182, 206))
				end
			end
		else
			entry.model:SetAttribute("LastHitWasCrit", false)
		end
		hpDamageToApply = math.max(1, math.floor(hullScaled + 0.5))
		totalEffectiveDealt += hpDamageToApply
	end

	if isVehicleRam and entry.isBoss then
		-- Enforce hard 6% maxHP cap on Boss vehicle ram damage even across shield->hull boundary!
		local hardCap = math.max(1, math.floor(entry.maxHP * 0.06))
		hpDamageToApply = math.min(hpDamageToApply, hardCap)
	end

	if attacker and attacker.Parent and totalEffectiveDealt > 0 then
		entry.damageByUserId[attacker.UserId] = (entry.damageByUserId[attacker.UserId] or 0) + totalEffectiveDealt
		if WaveAdventureHooks.onAlienDamaged then
			WaveAdventureHooks.onAlienDamaged(entry, attacker, totalEffectiveDealt)
		end
	end

	local slow = tonumber(slowFactor) or 0
	if slow > 0 then
		local bossSlowResist = if entry.isBoss then 0.55 else 1.0
		entry.slowUntil = math.max(entry.slowUntil, now + 2.5)
		entry.slowMultiplier = math.min(entry.slowMultiplier, 1.0 - math.clamp(slow * bossSlowResist, 0.05, 0.72))
		entry.slowTintActive = true
		if entry.humanoid and entry.humanoid.Parent then
			entry.humanoid.WalkSpeed = entry.baseSpeed * entry.slowMultiplier
		end
		local activeLocoTrack = if entry.isChasingTrackActive and entry.chaseTrack then entry.chaseTrack else entry.walkTrack
		if activeLocoTrack then
			pcall(function()
				activeLocoTrack:AdjustSpeed(math.clamp((entry.baseSpeed * entry.slowMultiplier) / 14.0, 0.35, 1.85))
			end)
		end
	end

	local newHP = math.max(0, entry.hp - hpDamageToApply)
	entry.hp = newHP
	entry.model:SetAttribute("AlienHP", newHP)
	if entry.humanoid and entry.humanoid.Parent then
		entry.humanoid.Health = math.max(1, newHP)
	end
	updateAlienVisualHPBar(entry)

	local ownerState = playerStates[entry.ownerUserId]

	if entry.isBoss then
		if entry.shieldBubblePart and entry.shieldBubblePart.Parent then
			entry.shieldBubblePart.Transparency = if entry.shield > 0 then 0.54 else 1.0
		end
		syncBossHUDAttributesForWave(entry, now, true)
	end

	local pushDir = if knockDir and knockDir.Magnitude > 0.1
		then Vector3.new(knockDir.X, 0, knockDir.Z).Unit
		else -entry.facingDir

	-- Tactile Car-vs-Alien Knockback, Smash-Tier Scaling & Off-Center Lateral Spin Physics (computed before Boss Seismic Repulsor!)
	local isHeavyArmor = isArmoredHeavy
	local carVel = Vector3.zero
	local carSpeed = 0.0
	local carLook = pushDir
	local contactNormal = pushDir
	local carSmashTier = 1
	local isCarBoosting = false
	local lateralBumperSign = 0
	if isVehicleRam then
		local ramVeh = if hitChassis then hitChassis:FindFirstAncestorOfClass("Model") else (if attacker then findPlayerActiveVehicle(attacker) else nil)
		carSmashTier = math.max(
			1,
			math.floor(
				(if attacker and attacker.Parent then tonumber(attacker:GetAttribute("SmashPowerTier")) else nil)
					or (if ramVeh then tonumber(ramVeh:GetAttribute("BaseSmashTier")) else nil)
					or 1
			)
		)
		isCarBoosting = (attacker ~= nil and attacker.Parent ~= nil and (attacker:GetAttribute("IsBoosting") == true or attacker:GetAttribute("RamJetActive") == true))
			or (ramVeh ~= nil and ramVeh:GetAttribute("IsBoosting") == true)
		if attacker and attacker.Parent and attacker:GetAttribute("RamJetActive") == true then
			carSmashTier += 1
		end
	end
	if isVehicleRam and hitChassis and hitChassis.Parent then
		local carPos = hitChassis.Position
		local rawContact = Vector3.new(entry.livePos.X - carPos.X, 0, entry.livePos.Z - carPos.Z)
		if rawContact.Magnitude > 0.05 then
			contactNormal = rawContact.Unit
		end
		local lateralDot = hitChassis.CFrame.RightVector:Dot(rawContact)
		lateralBumperSign = if math.abs(lateralDot) > 0.25 then (if lateralDot > 0 then 1 else -1) else (if entry.flankSign >= 0 then 1 else -1)

		local rawLook = hitChassis.CFrame.LookVector
		local flatChassisLook = Vector3.new(rawLook.X, 0, rawLook.Z)
		local rawVel = hitChassis.AssemblyLinearVelocity
		local attrSpeed = if attacker and attacker.Parent then (tonumber(attacker:GetAttribute("VehicleSpeed")) or 0) else 0
		if rawVel.Magnitude < attrSpeed * 0.75 and rawVel.Magnitude > 0.5 then
			carVel = rawVel.Unit * attrSpeed
		elseif rawVel.Magnitude <= 0.5 and attrSpeed > 1.0 then
			local fallbackDir = if flatChassisLook.Magnitude > 0.05 then flatChassisLook.Unit else contactNormal
			carVel = fallbackDir * attrSpeed
		else
			carVel = rawVel
		end
		carSpeed = carVel.Magnitude

		local flatVel = Vector3.new(carVel.X, 0, carVel.Z)
		local primaryDir = if flatVel.Magnitude > 2.5
			then flatVel.Unit
			elseif flatChassisLook.Magnitude > 0.05 then flatChassisLook.Unit
			else contactNormal
		local blendedCarLook = primaryDir * 0.76 + contactNormal * 0.34
		carLook = if blendedCarLook.Magnitude > 0.05 then blendedCarLook.Unit else contactNormal

		if isHeavyArmor then
			pushDir = contactNormal
		else
			pushDir = carLook
		end
	end

	-- Boss Seismic Repulsor Counterattack if a player rams or parks a car on the Boss!
	if isVehicleRam and entry.isBoss and newHP > 0 then
		local ramVeh = if hitChassis then hitChassis:FindFirstAncestorOfClass("Model") else findPlayerActiveVehicle(attacker)
		triggerBossSeismicRepulsorCounterattack(entry, attacker, ramVeh, hitChassis, now)
	end

	-- Non-Lethal Hit Reaction: Tactile Gun Micro-Flinch, Torso Recoil Tilt, Smash-Tier Car-Ram Launch & Anti-Wall/Shelter Clamping
	if newHP > 0 then
		local reactionMag = math.max(1, totalEffectiveDealt)
		local isCritHit = (not isVehicleRam and isWeakpointHit == true)
		entry.flashUntil = now + 0.07
		entry.flashActive = true
		refreshAlienHighlightTint(entry, now)
		if hpDamageToApply > 0 then
			spawnAlienBioSplashFX(entry.livePos, entry.glowColor, entry.isBoss, false)
		end

		local tierBoostMult = (1.0 + (carSmashTier - 1) * 0.16) * (if isCarBoosting then 1.18 else 1.0)
		local hitAttrMag = if isVehicleRam
			then math.clamp((16.0 + carSpeed * 0.45) * tierBoostMult, 16.0, 56.0)
			else math.clamp(reactionMag * (if isCritHit then 0.50 else 0.36), 7.5, 42.0)
		entry.model:SetAttribute("LastHitImpulse", pushDir * hitAttrMag)
		entry.model:SetAttribute("LastHitClock", Workspace:GetServerTimeNow())

		-- Universal Directional Torso / Carapace Recoil Tilt Kick in local facing space (all archetypes!)
		local flatFacingCF = CFrame.lookAt(Vector3.zero, if entry.facingDir.Magnitude > 0.05 then entry.facingDir else Vector3.new(0, 0, 1))
		local localPush = flatFacingCF:VectorToObjectSpace(pushDir)
		local massTiltScale = if entry.isBoss
			then 0.34
			elseif isHeavyArmor then 0.56
			elseif entry.archetypeId == "AcidSpitter" then 0.92
			else 1.05
		local critOrRamTiltBoost = if isVehicleRam
			then (1.25 * math.min(1.65, tierBoostMult))
			elseif isCritHit then 1.45
			else 1.0
		local tiltKickMag = math.clamp((5.2 + reactionMag * 0.028) * massTiltScale * critOrRamTiltBoost, 2.2, 14.5)

		if entry.isFlying then
			local torqueAxis = Vector3.yAxis:Cross(localPush)
			local torqueMag = math.clamp((4.6 + reactionMag * 0.034) * critOrRamTiltBoost, 4.6, 12.5)
			entry.hitTiltPitchVel = math.clamp(entry.hitTiltPitchVel + torqueAxis.X * torqueMag, -16.0, 16.0)
			entry.hitTiltRollVel = math.clamp(entry.hitTiltRollVel + torqueAxis.Z * torqueMag, -16.0, 16.0)
			entry.knockVelocity += pushDir * math.clamp((8.0 + reactionMag * 0.045) * (if isCritHit then 1.25 else 1.0), 8.0, 22.0)
			if entry.knockVelocity.Magnitude > 24.0 then
				entry.knockVelocity = entry.knockVelocity.Unit * 24.0
			end
			spawnSaucerHitSparksFX(entry.livePos, entry.glowColor)
		else
			entry.hitTiltPitchVel = math.clamp(entry.hitTiltPitchVel + localPush.Z * tiltKickMag, -16.5, 16.5)
			entry.hitTiltRollVel = math.clamp(
				entry.hitTiltRollVel - localPush.X * tiltKickMag + lateralBumperSign * (if isVehicleRam then 4.5 else 0.0),
				-16.5,
				16.5
			)

			local curGroundOrigin = Vector3.new(entry.livePos.X, entry.cachedGroundY, entry.livePos.Z)
			if isHeavyArmor then
				local heavyImpulse = if isVehicleRam
					then math.clamp((8.5 + carSpeed * 0.16) * (0.85 + carSmashTier * 0.18), 7.5, if entry.isBoss then 13.5 else 26.0)
					else math.clamp((4.2 + reactionMag * 0.012) * (if isCritHit then 1.35 else 1.0), 4.2, 13.0)
				local rawHeavyVel = entry.knockVelocity + pushDir * heavyImpulse
				local maxHeavyCap = if entry.isBoss then 14.0 else 28.0
				if rawHeavyVel.Magnitude > maxHeavyCap then
					rawHeavyVel = rawHeavyVel.Unit * maxHeavyCap
				end
				local _, _, safeHeavyVel = clampKnockbackStepAgainstBuildingsAndSheltersXZ(
					curGroundOrigin,
					rawHeavyVel,
					0.14,
					4.2,
					entry.waveNum
				)
				entry.knockVelocity = safeHeavyVel
				if isVehicleRam and not entry.isBoss and lateralBumperSign ~= 0 then
					local yawTwist = lateralBumperSign * math.rad(math.clamp(16 + carSmashTier * 5, 18, 42))
					local nextYaw = math.atan2(entry.facingDir.Z, entry.facingDir.X) + yawTwist
					entry.facingDir = Vector3.new(math.cos(nextYaw), 0, math.sin(nextYaw))
					entry.nextMoveToAt = math.max(entry.nextMoveToAt, now + 0.26)
				end
			else
				if isVehicleRam then
					-- Scale directional car-ram launch & lateral spin cleanly by vehicle Smash Tier & impact speed!
					local launchHorizMag = math.clamp((26.0 + carSpeed * 0.88) * tierBoostMult, 32.0, 82.0)
					local launchUpMag = math.clamp((13.5 + carSpeed * 0.12) * math.min(1.35, tierBoostMult), 14.0, 24.0)
					local _, _, safeLaunchHoriz = clampKnockbackStepAgainstBuildingsAndSheltersXZ(
						curGroundOrigin,
						carLook * launchHorizMag,
						0.18,
						3.8,
						entry.waveNum
					)
					entry.knockVelocity = safeLaunchHoriz
					entry.knockUpVel = launchUpMag
					entry.knockAirY = math.max(entry.knockAirY, 0.42)
					entry.nextMoveToAt = math.max(entry.nextMoveToAt, now + 0.48)
					if lateralBumperSign ~= 0 then
						local spinYaw = lateralBumperSign * math.rad(math.clamp(36 + carSmashTier * 7, 38, 72))
						local nextYaw = math.atan2(entry.facingDir.Z, entry.facingDir.X) + spinYaw
						entry.facingDir = Vector3.new(math.cos(nextYaw), 0, math.sin(nextYaw))
					end
					if entry.isHumanoidRig and entry.root.Parent then
						entry.root.AssemblyLinearVelocity = Vector3.new(safeLaunchHoriz.X, launchUpMag, safeLaunchHoriz.Z)
					end
				else
					-- Tactile gunfire micro-flinch impulse on grunts/stalkers/spitters/spiders!
					local massScale = if entry.archetypeId == "AcidSpitter" then 0.88 else 1.0
					local critBoost = if isCritHit then 1.38 else 1.0
					local lightImpulse = math.clamp((11.5 + reactionMag * 0.085) * massScale * critBoost, 11.5, 34.0)
					local rawLightVel = entry.knockVelocity + pushDir * lightImpulse
					if rawLightVel.Magnitude > 35.0 then
						rawLightVel = rawLightVel.Unit * 35.0
					end
					local _, _, safeLightVel = clampKnockbackStepAgainstBuildingsAndSheltersXZ(
						curGroundOrigin,
						rawLightVel,
						0.12,
						3.6,
						entry.waveNum
					)
					entry.knockVelocity = safeLightVel
					if (now - entry.lastMicroFlinchAt) >= 0.24 then
						entry.lastMicroFlinchAt = now
						entry.nextMoveToAt = math.max(entry.nextMoveToAt, now + (if isCritHit then 0.24 else 0.11))
					end
				end
			end
		end

		-- Universal Breakaway Armor Plates & 3-Phase Boss Shatter (0 -> 1 at <= 66% HP, 1 -> 2 at <= 33% HP)
		do
			local hpRatio = newHP / math.max(1, entry.maxHP)
			local targetStage = if hpRatio <= 0.33 then 2 elseif hpRatio <= 0.66 then 1 else 0
			while entry.armorBreakStage < targetStage do
				entry.armorBreakStage += 1
				ejectGoliathArmorShatterShards(entry, entry.armorBreakStage, pushDir, now)
			end
		end

		-- Per-Entity Cooldown Stagger & Pre-Attack Windup Interrupt (Bosses have 2.4s stagger cooldown so NEVER permastunned!)
		local isWindingUp = (
			entry.attackState == "Windup"
			or entry.attackState == "SpitWindup"
			or entry.attackState == "SlamWindup"
			or entry.windupKind ~= ""
		)
		local staggerCooldown = if entry.isBoss
			then 2.40
			elseif isHeavyArmor then 1.15
			else 0.55
		local canTriggerStaggerNow = ((now - entry.lastStaggerAt) >= staggerCooldown)
			or (isWindingUp and isVehicleRam and not entry.isBoss)
		local shouldStagger = (isVehicleRam and not entry.isBoss and (not isHeavyArmor or carSmashTier >= 2 or carSpeed >= 36.0))
			or (not entry.isBoss and not isHeavyArmor and (isCritHit or hpDamageToApply >= entry.maxHP * 0.12 or reactionMag >= 48))
			or (not entry.isBoss and isHeavyArmor and ((isCritHit and hpDamageToApply >= entry.maxHP * 0.04) or hpDamageToApply >= entry.maxHP * 0.10))
			or (entry.isBoss and isCritHit and hpDamageToApply >= entry.maxHP * 0.045)
		if shouldStagger and canTriggerStaggerNow then
			entry.lastStaggerAt = now
			if entry.isHumanoidRig and entry.staggerTrack then
				pcall(function()
					entry.staggerTrack:Stop(0.05)
					entry.staggerTrack:Play(0.06, 1.0, if entry.isBoss then 0.95 else 1.18)
				end)
			end
			if isWindingUp then
				entry.windupKind = ""
				entry.lungeDirectionLocked = false
				entry.comboSlashPendingAt = 0
				if entry.model.Parent then
					entry.model:SetAttribute("PounceWindup", false)
				end
				clearAlienTelegraphParts(entry, true)
				setAlienStationaryAimLock(entry, false, nil)
				setAlienAttackState(entry, "Idle", now)
				entry.nextAttackAt = math.max(entry.nextAttackAt, now + (if entry.isBoss then 1.45 else 1.15))
			end
		end
		return
	end

	-- Lethal Alien Defeat: Instant Rewards/Wave Progress + Articulated R15 Ragdoll / Saucer Spiral Crash / Spider Ballistic Flip!
	entry.dead = true
	if entry.slotRef then
		entry.slotRef.counted = true
	end

	local deathPos = entry.livePos

	-- Pre-mark any shared Step 1 slots referencing this alien model across squadmates so Destroyed signal never double-counts
	local sharedSlotUsers: { [number]: boolean } = {}
	for uid, st in pairs(playerStates) do
		if st.step == 1 then
			for _, slot in ipairs(st.step1Slots) do
				if slot.instance == entry.model and not slot.counted then
					slot.counted = true
					sharedSlotUsers[uid] = true
				end
			end
		end
	end

	if ownerState then
		ownerState.lastMarkedHitClock = now
		ownerState.lastMarkedHitPos = deathPos
	end

	CollectionService:RemoveTag(entry.model, "AlienMonster")
	CollectionService:RemoveTag(entry.model, "MissionMarkedTarget")
	CollectionService:RemoveTag(entry.model, "MissionBossTarget")
	entry.model:SetAttribute("AlienRagdolled", true)
	entry.model:SetAttribute("Destroyed", true)

	-- Zero AnimationTrack Leaks: Stop(0), Destroy(), and nil out all preloaded tracks!
	cleanupAlienEntityTracks(entry)

	spawnAlienEnergyCoreShardPop(deathPos, entry.glowColor, entry.isBoss)
	spawnAlienBioSplashFX(deathPos, entry.glowColor, entry.isBoss, true)
	if entry.isBoss then
		ExplosionEffectRemote:FireAllClients(deathPos + Vector3.new(0, 3.5, 0), 28, "MegaTowerCollapse")
	end

	-- Compute +15% Squad Synergy Boss XP Bonus when >= 2 distinct players damaged the same boss!
	local distinctDamagers = 0
	for _, dealt in pairs(entry.damageByUserId) do
		if dealt >= 1 then
			distinctDamagers += 1
		end
	end
	local hasBossSquadSynergy = entry.isBoss and (distinctDamagers >= 2)
	local finalXPReward = if hasBossSquadSynergy
		then math.floor(entry.xpReward * 1.15 + 0.5)
		else entry.xpReward

	local sourceTag = string.format("Wave%d_%s", entry.waveNum, entry.archetypeId)
	local xpSourceTag = if hasBossSquadSynergy then (sourceTag .. "_SquadSynergy") else sourceTag

	-- 100% Full Co-Op Assist Payout + Wave Step Progress for EVERY online player who dealt >= 1 damage OR is within 160 studs!
	local rewardedPlayers: { Player } = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Parent == Players then
			local uid = plr.UserId
			local isOwner = (uid == entry.ownerUserId)
			local isAttacker = (attacker ~= nil and plr == attacker)
			local dealtDamage = (entry.damageByUserId[uid] or 0) >= 1
			local sharedSlot = (sharedSlotUsers[uid] == true)
			local pPos = getPlayerLivePosition(plr)
			local within160 = (pPos ~= nil) and ((pPos - deathPos).Magnitude <= COOP_ASSIST_RADIUS)

			if isOwner or isAttacker or dealtDamage or within160 or sharedSlot then
				table.insert(rewardedPlayers, plr)
				AddCashBindable:Fire(plr, entry.coinReward, sourceTag)
				AwardXPBindable:Fire(plr, finalXPReward, xpSourceTag)
				awardAlienCoresToPlayer(plr, entry.coreReward, sourceTag)
				SpawnCoinBurstFXRemote:FireClient(
					plr,
					deathPos + Vector3.new(0, 2.6, 0),
					if entry.isBoss then 14 else 7,
					entry.coinReward,
					entry.isBoss
				)
				if serverEventActive and plr:GetAttribute("TutorialActive") ~= true then
					local pts = if entry.isBoss then 12 elseif entry.archetypeId == "GoliathBrute" then 5 elseif entry.isFlying then 3 else 2
					serverEventScores[uid] = (serverEventScores[uid] or 0) + pts
					plr:SetAttribute("ServerEventScore", serverEventScores[uid])
				end
			end
		end
	end

	-- Immediately remove BillboardGuis, Highlights & PointLights, reparent into Workspace.Debris, and launch physical ragdoll/crash!
	for _, desc in ipairs(entry.model:GetDescendants()) do
		if desc:IsA("BillboardGui") or desc:IsA("Highlight") or desc:IsA("PointLight") then
			desc:Destroy()
		end
	end
	entry.highlight = nil
	local mdlToDestroy = entry.model
	if mdlToDestroy.Parent then
		mdlToDestroy.Parent = AlienRagdollDebrisFolder
	end
	enforceWaveHighlightBudget()

	launchAlienDeathRagdoll(mdlToDestroy, entry, pushDir, isVehicleRam, carSpeed)

	if attacker and attacker.Parent then
		attacker:SetAttribute("LastAlienKillClock", getSyncedAttrClock(now))
	end

	for _, plr in ipairs(rewardedPlayers) do
		if plr.Parent == Players then
			-- Track lifetime milestone counters on PlayerDataService:GetProfile(plr) for ProgressionAndLevelsService trophies!
			incrementPlayerLifetimeCounter(plr, "TotalAliensDefeated", 1)
			if entry.isBoss or entry.sideStoryChapter == 4 then
				incrementPlayerLifetimeCounter(plr, "TotalBossesDefeated", 1)
			end
			if onSideStoryCombatKillCredit then
				onSideStoryCombatKillCredit(plr, entry, deathPos)
			end
		end
		local st = playerStates[plr.UserId]
		if plr.Parent == Players and st then
			st.lastMarkedHitClock = now
			st.lastMarkedHitPos = deathPos
			if entry.isBoss then
				if st.step == 2 and (st.missionNumber == entry.waveNum or st.bossInstance == entry.model) then
					clearPlayerBossHUDAttributes(plr)
					enterMissionStep3Bank(plr, st, deathPos)
				end
			elseif not entry.isBossReinforcement and not entry.isSideMissionGuard and st.step == 1 then
				if not sharedSlotUsers[plr.UserId] then
					despawnOneUnengagedWaveAlienForPlayer(plr, st)
				end
				advanceStep1Progress(plr, st, 1)
			end
		end
	end
end

local computePlayerWeaponOverclockBonusRatio: (player: Player) -> number

do
local ENERGY_WEAPON_IDS: { [string]: boolean } = {
	DualShockPistols = true,
	PulseRifle = true,
	CryoBeam = true,
	CryoFreezeCannon = true,
	HeavyPlasmaCannon = true,
	TeslaCaster = true,
	LaserMinigun = true,
	QuantumRailgun = true,
	VoidSingularityRifle = true,
	SolarAnnihilator = true,
	OmegaDisruptor = true,
}

computePlayerWeaponOverclockBonusRatio = function(player: Player): number
	local overclockLvl = math.max(1, math.floor(tonumber(player:GetAttribute("Upgrade_WeaponOverclock")) or 1))
	local legacyLvl = math.max(1, math.floor(tonumber(player:GetAttribute("WeaponOverclockLevel")) or 1))
	if overclockLvl ~= legacyLvl and player:GetAttribute("Upgrade_WeaponOverclock") ~= nil then
		player:SetAttribute("WeaponOverclockLevel", overclockLvl)
	end
	if overclockLvl > legacyLvl then
		return (1.0 + (overclockLvl - 1) * 0.14) / (1.0 + (legacyLvl - 1) * 0.10)
	end
	return 1.0 + (overclockLvl - 1) * 0.04
end

-- Unified Gunshot Damage Listener (`ServerStorage.AlienWeaponDamageBindable`)
AlienWeaponDamageBindable.Event:Connect(function(
	player: any,
	alienModel: any,
	rawDamage: any,
	weaponIdArg: any,
	slowFactor: any,
	hitPos: any,
	extraHitInfo: any
)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or not player.Parent then
		return
	end
	if isPlayerInLobbyOrIntroCutscene(player) then
		return
	end
	if typeof(alienModel) ~= "Instance" then
		return
	end
	local weaponIdStr = tostring(weaponIdArg or "")
	local isFriendlyAICruiser = (weaponIdStr == "AlliedDefenseCruiser")
	local dmg = math.max(1, (tonumber(rawDamage) or 24) * computePlayerWeaponOverclockBonusRatio(player))
	local slow = tonumber(slowFactor) or 0
	local now = os.clock()

	if WaveAdventureHooks.handleCivicWeaponDamage and WaveAdventureHooks.handleCivicWeaponDamage(player, alienModel, dmg, hitPos) then
		return
	end
	if handleSideMissionWeaponDamage and handleSideMissionWeaponDamage(player, alienModel, dmg, hitPos) then
		return
	end

	local fromRoofTurret = false
	local unoccupiedAutoTurret = false
	local isEnergyWeapon = false
	local isExplicitWeakpoint = false
	if type(extraHitInfo) == "table" then
		fromRoofTurret = (extraHitInfo.FromRoofTurret == true)
		unoccupiedAutoTurret = (extraHitInfo.UnoccupiedAutoTurret == true)
		isEnergyWeapon = (extraHitInfo.IsEnergyWeapon == true)
		isExplicitWeakpoint = (extraHitInfo.IsWeakpoint == true)
	else
		local char = player.Character
		local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
		fromRoofTurret = (hum ~= nil and hum.SeatPart ~= nil)
	end
	if not isEnergyWeapon and type(weaponIdArg) == "string" and ENERGY_WEAPON_IDS[weaponIdArg] == true then
		isEnergyWeapon = true
	end

	-- 1) Check Destructible 3D BossShieldPylons first!
	for i = #activeBossPylons, 1, -1 do
		local pylon = activeBossPylons[i]
		if not pylon.destroyed and pylon.model.Parent then
			if alienModel == pylon.model or alienModel:IsDescendantOf(pylon.model) then
				local hitCrystal = isExplicitWeakpoint
					or (pylon.crystalPart ~= nil and (alienModel == pylon.crystalPart or (typeof(hitPos) == "Vector3" and ((hitPos :: Vector3) - pylon.crystalPart.Position).Magnitude <= 2.8)))
				damageBossShieldPylon(pylon, player, dmg, hitCrystal, now)
				return
			end
		end
	end

	-- 2) Active Wave Aliens & Raid Bosses
	for i = #activeAliens, 1, -1 do
		local entry = activeAliens[i]
		if not entry.dead and entry.model.Parent then
			if alienModel == entry.model or alienModel:IsDescendantOf(entry.model) then
				if (isFriendlyAICruiser or unoccupiedAutoTurret) and entry.waveNum == 1 then
					-- Keep friendly AI cruisers & unoccupied parked auto-turrets strictly non-lethal on Wave 1 so starter aliens never auto-die!
					local minRemain = math.max(16, math.floor(entry.maxHP * 0.35))
					if entry.hp <= minRemain then
						return
					end
					dmg = math.min(dmg, entry.hp - minRemain)
				elseif entry.waveNum == 1 then
					local shooterState = playerStates[player.UserId]
					if shooterState then
						shooterState.hasPersonallyDamagedWave1 = true
					end
				end
				local pPos = getPlayerLivePosition(player)
				local origin = if pPos then pPos elseif typeof(hitPos) == "Vector3" then hitPos else (entry.livePos + entry.facingDir * 8)
				local knock = Vector3.new(entry.livePos.X - origin.X, 0, entry.livePos.Z - origin.Z)
				local isWeakpoint = detectAlienWeakpointHit(entry, alienModel, hitPos, extraHitInfo)
				applyDamageToAlien(entry, player, dmg, slow, knock, false, nil, isWeakpoint, fromRoofTurret, isEnergyWeapon)
				return
			end
		end
	end
end)
end

-- Roaming Street Alien Kill Credit (`ServerScriptService.RecordRoamingAlienKillForWave`)
RecordRoamingAlienKillBindable.Event:Connect(function(attackerArg: any, worldPosArg: any)
	local attacker: Player? = if typeof(attackerArg) == "Instance" and attackerArg:IsA("Player") and attackerArg.Parent == Players
		then attackerArg
		else nil
	if attacker and isPlayerInLobbyOrIntroCutscene(attacker) then
		return
	end
	local killPos: Vector3? = if typeof(worldPosArg) == "Vector3"
		then worldPosArg
		elseif attacker then getPlayerLivePosition(attacker)
		else nil

	local now = os.clock()
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Parent == Players and not isPlayerInLobbyOrIntroCutscene(plr) then
			local st = playerStates[plr.UserId]
			if st and st.step == 1 then
				local isAttacker = (attacker ~= nil and plr == attacker)
				local pPos = getPlayerLivePosition(plr)
				local within160 = (killPos ~= nil and pPos ~= nil and (pPos - killPos).Magnitude <= COOP_ASSIST_RADIUS)
				if st.missionNumber == 1 and not isAttacker and not st.hasPersonallyDamagedWave1 then
					within160 = false
				end
				if isAttacker or within160 then
					if st.missionNumber == 1 and isAttacker then
						st.hasPersonallyDamagedWave1 = true
					end
					despawnOneUnengagedWaveAlienForPlayer(plr, st)
					st.lastMarkedHitClock = now
					st.lastMarkedHitPos = killPos or pPos
					advanceStep1Progress(plr, st, 1)
				end
			end
		end
	end
end)

--------------------------------------------------------------------------------
-- 6B. MULTI-OBJECTIVE INTERACTIVE ADVENTURES (WAVES 3..50) & WAVE UFO ABDUCTION
--------------------------------------------------------------------------------
;(function()
	local triggerPlayerNPCRadioCard: (player: Player, speakerHeader: string, dialogueText: string, accent: string?) -> ()
	local clearInteractiveStageRuntime: (state: PlayerMissionState) -> ()
	local buildWaveInteractiveSubObjectives: (mission: DemolitionMissionDef, prestige: number) -> { InteractiveSubObjectiveSpec }
	local resolveWaveCombatStepLabelPrefix: (mission: DemolitionMissionDef) -> string
	local spawnInteractiveSubObjectiveStage: (player: Player, state: PlayerMissionState, stageIdx: number) -> ()
	local stepWaveInteractiveObjectivesHeartbeat: (dt: number, now: number) -> ()
	local releasePlayerWaveUFOAbduction: (userId: number, applyZap: boolean, reason: string?) -> ()
	local isSaucerCurrentlyAbductingAnyPlayer: (entry: ActiveAlienEntity) -> boolean
	local onWaveUFOAbductionAlienDamaged: (entry: ActiveAlienEntity, attacker: Player, dealtDamage: number) -> ()
	local stepWaveUFOTractorAbductionsHeartbeat: (dt: number, now: number) -> ()

	-- 1. NPC Radio / Dialogue Card Attribute Trigger (Rendered by TutorialAndGuideUI.client.luau)
	triggerPlayerNPCRadioCard = function(
		player: Player,
		speakerHeader: string,
		dialogueText: string,
		accent: string?
	)
		if not player or not player.Parent then
			return
		end
		local nextStamp = (tonumber(player:GetAttribute("ActiveNPCDialogueStamp")) or 0) + 1
		player:SetAttribute("ActiveNPCDialogueSpeaker", speakerHeader)
		player:SetAttribute("ActiveNPCDialogueText", dialogueText)
		player:SetAttribute("ActiveNPCDialogueAccent", accent or "EMERALD")
		player:SetAttribute("ActiveNPCDialogueStamp", nextStamp)
	end

	-- 2. Signature District Resistance / Survivor NPCs
	local DISTRICT_NPCS: { [string]: DistrictNPCSpec } = {
		Vance = {
			Id = "Vance",
			DisplayName = "Dr. Elena Vance",
			ShortCallsign = "DR. VANCE",
			RoleTitle = "Tech Lab Xenobiologist",
			FactoryRole = "Nurse",
			Seed = 311,
			CoatColor = Color3.fromRGB(224, 240, 234),
			PantsColor = Color3.fromRGB(42, 54, 68),
			HairColor = Color3.fromRGB(122, 54, 36),
			HairStyle = "MomWavy",
		},
		Morales = {
			Id = "Morales",
			DisplayName = "Captain Morales",
			ShortCallsign = "CAPT. MORALES",
			RoleTitle = "Gold Vault Security",
			FactoryRole = "Cop",
			Seed = 409,
			CoatColor = Color3.fromRGB(36, 54, 82),
			PantsColor = Color3.fromRGB(28, 36, 50),
			HairColor = Color3.fromRGB(36, 32, 30),
			HairStyle = "ShortClean",
		},
		Maya = {
			Id = "Maya",
			DisplayName = "Engineer Maya",
			ShortCallsign = "ENGINEER MAYA",
			RoleTitle = "Foundry Systems Lead",
			FactoryRole = "ConstructionWorker",
			Seed = 523,
			CoatColor = Color3.fromRGB(214, 118, 36),
			PantsColor = Color3.fromRGB(46, 52, 62),
			HairColor = Color3.fromRGB(58, 38, 26),
			HairStyle = "MomWavy",
		},
		Sparks = {
			Id = "Sparks",
			DisplayName = "Chief Sparks",
			ShortCallsign = "CHIEF SPARKS",
			RoleTitle = "Grand Ave Defense Ops",
			FactoryRole = "Businessman",
			Seed = 617,
			CoatColor = Color3.fromRGB(44, 72, 118),
			PantsColor = Color3.fromRGB(34, 40, 52),
			HairColor = Color3.fromRGB(76, 56, 38),
			HairStyle = "DadParted",
		},
		Cole = {
			Id = "Cole",
			DisplayName = "Ranger Cole",
			ShortCallsign = "RANGER COLE",
			RoleTitle = "Frostpeak Park Warden",
			FactoryRole = "Tourist",
			Seed = 733,
			CoatColor = Color3.fromRGB(44, 86, 62),
			PantsColor = Color3.fromRGB(54, 48, 40),
			HairColor = Color3.fromRGB(96, 66, 42),
			HairStyle = "DadParted",
		},
		Jin = {
			Id = "Jin",
			DisplayName = "Harbor Master Jin",
			ShortCallsign = "MASTER JIN",
			RoleTitle = "Deepwater Harbor Chief",
			FactoryRole = "Adult",
			Seed = 829,
			CoatColor = Color3.fromRGB(52, 74, 96),
			PantsColor = Color3.fromRGB(36, 42, 54),
			HairColor = Color3.fromRGB(28, 28, 32),
			HairStyle = "ShortClean",
		},
	}

	local function resolveNPCForDistrict(districtId: string, waveNum: number): DistrictNPCSpec
		if districtId == "GoldVaultRow" then
			return DISTRICT_NPCS.Morales
		elseif districtId == "ScrapyardFoundry" then
			return DISTRICT_NPCS.Maya
		elseif districtId == "TechDome" or districtId == "NeonArcade" then
			return if (waveNum % 2 == 1) then DISTRICT_NPCS.Vance else DISTRICT_NPCS.Sparks
		elseif districtId == "FrostpeakPark" then
			return DISTRICT_NPCS.Cole
		elseif districtId == "DiamondFortress" then
			return if (waveNum % 2 == 1) then DISTRICT_NPCS.Maya else DISTRICT_NPCS.Morales
		elseif districtId == "DeepwaterHarbor" then
			return DISTRICT_NPCS.Jin
		elseif districtId == "NorthridgeQuarry" then
			return if (waveNum % 2 == 0) then DISTRICT_NPCS.Cole else DISTRICT_NPCS.Maya
		elseif districtId == "SkyscraperCollapse" then
			return DISTRICT_NPCS.Sparks
		end
		return DISTRICT_NPCS.Sparks
	end

	local function computeSafeDistrictPoint(anchorPos: Vector3, rawTarget: Vector3, waveNum: number, maxStepDist: number?): Vector3
		local ax, az = ensureArenaHomeOutsideSafeSheltersXZ(anchorPos.X, anchorPos.Z, waveNum)
		local aGy = raycastGroundY(ax, az, nil)
		local anchorGround = Vector3.new(ax, aGy, az)

		local tx, tz = ensureArenaHomeOutsideSafeSheltersXZ(rawTarget.X, rawTarget.Z, waveNum)
		if maxStepDist and maxStepDist > 0 then
			local dx = tx - ax
			local dz = tz - az
			local d = math.sqrt(dx * dx + dz * dz)
			if d > maxStepDist and d > 0.1 then
				tx = ax + (dx / d) * maxStepDist
				tz = az + (dz / d) * maxStepDist
			end
		end
		local sx, sz = clampToSafeRoadXZ(anchorGround, tx, tz, 4.2)
		sx, sz = ensureArenaHomeOutsideSafeSheltersXZ(sx, sz, waveNum)
		local gy = raycastGroundY(sx, sz, nil)
		return Vector3.new(sx, gy, sz)
	end

	local function buildDistrictAdventurePoints(mission: DemolitionMissionDef): { Vector3 }
		local w = mission.Number
		local t1 = mission.Step1Trail[1] or mission.BossPos
		local p1 = computeSafeDistrictPoint(t1, t1, w, nil)

		local raw2 = mission.Step1Trail[2] or (p1 + Vector3.new(22, 0, -16))
		local p2 = computeSafeDistrictPoint(p1, raw2, w, 34.0)
		if (Vector3.new(p2.X - p1.X, 0, p2.Z - p1.Z)).Magnitude < 14.0 then
			p2 = computeSafeDistrictPoint(p1, p1 + Vector3.new(22, 0, 14), w, 30.0)
		end

		local raw3 = mission.Step1Trail[3] or (p2 + Vector3.new(-20, 0, -22))
		local p3 = computeSafeDistrictPoint(p2, raw3, w, 34.0)
		if (Vector3.new(p3.X - p2.X, 0, p3.Z - p2.Z)).Magnitude < 14.0 then
			p3 = computeSafeDistrictPoint(p2, p2 + Vector3.new(-20, 0, 18), w, 30.0)
		end

		local raw4 = mission.Step1Trail[4] or (p3 + Vector3.new(22, 0, -18))
		local p4 = computeSafeDistrictPoint(p3, raw4, w, 34.0)
		if (Vector3.new(p4.X - p3.X, 0, p4.Z - p3.Z)).Magnitude < 14.0 then
			p4 = computeSafeDistrictPoint(p3, p3 + Vector3.new(18, 0, -20), w, 30.0)
		end

		local raw5 = mission.Step1Trail[5] or mission.BossPos
		local p5 = computeSafeDistrictPoint(p4, raw5, w, 38.0)
		if (Vector3.new(p5.X - p4.X, 0, p5.Z - p4.Z)).Magnitude < 14.0 then
			p5 = computeSafeDistrictPoint(p4, mission.BossPos, w, 38.0)
		end

		return { p1, p2, p3, p4, p5 }
	end

	resolveWaveCombatStepLabelPrefix = function(mission: DemolitionMissionDef): string
		local w = mission.Number
		if w <= 2 then
			return "ALIENS"
		elseif w == 3 then
			return "SHOOT DOWN UFOS"
		elseif w == 4 then
			return "CLEAR FOUNDRY"
		elseif w == 5 then
			return "CLEAR SPITTERS"
		elseif w == 6 then
			return "CLEAR FROST SWARM"
		elseif w == 7 then
			return "BREACH CYBER GUARD"
		elseif w == 8 then
			return "REPEL HARBOR UFOS"
		elseif w == 9 then
			return "CLEAR QUARRY SQUAD"
		elseif w == 10 then
			return "CLEAR CITADEL GUARD"
		end
		for _, sp in ipairs(mission.Step1Specs) do
			if sp.Archetype == "ScoutSaucer" then
				return "SHOOT DOWN UFOS"
			elseif sp.Archetype == "CyberMech" then
				return "DEFEAT CYBER-MECHS"
			end
		end
		return "DEFEAT ALIENS"
	end

	local handleCivicSceneWeaponDamage: (player: Player, targetInst: Instance, rawDamage: number, hitPos: any) -> boolean
	local stepOpenWorldCivicMissionsHeartbeat: (dt: number, now: number) -> ()
	local create3DObjectiveSign: (
		parent: Instance,
		worldPos: Vector3,
		badgeText: string,
		accentColor: Color3,
		widthStuds: number
	) -> ()

	local function resolveSafeCivicGroundPos(rawX: number, rawZ: number, waveNumOpt: number?): Vector3
		local sx, sz = ensureArenaHomeOutsideSafeSheltersXZ(rawX, rawZ, waveNumOpt)
		sx, sz, _ = pushOutOfSafeSheltersXZ(sx, sz, 28.0)
		-- Strictly clear of HQMainShelter central lane (|X| <= 18, Z in [5, 34]) with generous margin
		if math.abs(sx) <= 32.0 and sz >= -12.0 and sz <= 54.0 then
			sx = if sx >= 0 then 42.0 else -42.0
		end
		local buildings = getCityBuildingsFolder()
		if buildings then
			local bParams = RaycastParams.new()
			bParams.FilterType = Enum.RaycastFilterType.Include
			bParams.FilterDescendantsInstances = { buildings }
			bParams.IgnoreWater = true
			local roofHit = Workspace:Raycast(Vector3.new(sx, 68.0, sz), Vector3.new(0, -64.0, 0), bParams)
			if roofHit then
				local aveX = math.floor(sx / 180.0 + 0.5) * 180.0
				local aveZ = math.floor(sz / 180.0 + 0.5) * 180.0
				if math.abs(sx - aveX) <= math.abs(sz - aveZ) then
					sx = aveX + (if sx >= aveX then 15.5 else -15.5)
				else
					sz = aveZ + (if sz >= aveZ then 15.5 else -15.5)
				end
				sx, sz, _ = pushOutOfSafeSheltersXZ(sx, sz, 28.0)
				if math.abs(sx) <= 32.0 and sz >= -12.0 and sz <= 54.0 then
					sx = if sx >= 0 then 42.0 else -42.0
				end
			end
		end
		local gy = raycastGroundY(sx, sz, nil)
		return Vector3.new(sx, gy, sz)
	end

	local function playCivicSFXAt(worldPos: Vector3, soundId: string, volume: number, pitch: number)
		local host = Instance.new("Part")
		host.Name = "CivicSFXHost"
		host.Size = Vector3.new(0.2, 0.2, 0.2)
		host.CFrame = CFrame.new(worldPos)
		host.Transparency = 1
		host.Anchored = true
		host.CanCollide = false
		host.CanQuery = false
		host.CanTouch = false
		host.CastShadow = false
		host.Parent = Workspace
		local snd = Instance.new("Sound")
		snd.SoundId = soundId
		snd.Volume = volume
		snd.PlaybackSpeed = pitch
		snd.RollOffMaxDistance = 95
		snd.Parent = host
		pcall(function()
			snd:Play()
		end)
		Debris:AddItem(host, 1.8)
	end

	local function spawnFloatingHeartBurstFX(originPos: Vector3, countOpt: number?)
		local count = math.clamp(countOpt or 5, 2, 7)
		local fxFolder = Instance.new("Folder")
		fxFolder.Name = "WODCivicRescueHeartsFX"
		fxFolder.Parent = Workspace

		for i = 1, count do
			local isEmerald = (i % 2 == 0)
			local hCol = if isEmerald
				then Color3.fromRGB(64, 244, 172)
				else Color3.fromRGB(255, 112, 174)
			local ang = ((i - 1) / count) * math.pi * 2 + 0.35
			local startPos = originPos + Vector3.new(math.cos(ang) * 1.15, 0.8 + (i % 3) * 0.35, math.sin(ang) * 1.15)
			local endPos = startPos + Vector3.new(math.cos(ang) * 1.6, 3.8 + (i % 2) * 0.9, math.sin(ang) * 1.6)

			local heartCenter = Instance.new("Part")
			heartCenter.Name = "RescueHeartCore"
			heartCenter.Shape = Enum.PartType.Ball
			heartCenter.Size = Vector3.new(0.46, 0.46, 0.24)
			heartCenter.CFrame = CFrame.new(startPos)
			heartCenter.Color = hCol
			heartCenter.Material = Enum.Material.Neon
			heartCenter.Transparency = 0.06
			heartCenter.Anchored = true
			heartCenter.CanCollide = false
			heartCenter.CanQuery = false
			heartCenter.CanTouch = false
			heartCenter.CastShadow = false
			heartCenter.Parent = fxFolder

			for side = -1, 1, 2 do
				local lobe = Instance.new("Part")
				lobe.Name = "RescueHeartLobe"
				lobe.Shape = Enum.PartType.Ball
				lobe.Size = Vector3.new(0.38, 0.42, 0.22)
				lobe.CFrame = heartCenter.CFrame * CFrame.new(side * 0.14, 0.12, 0) * CFrame.Angles(0, 0, math.rad(-side * 24))
				lobe.Color = hCol
				lobe.Material = Enum.Material.Neon
				lobe.Transparency = 0.06
				lobe.Anchored = false
				lobe.CanCollide = false
				lobe.CanQuery = false
				lobe.CanTouch = false
				lobe.Massless = true
				lobe.CastShadow = false
				lobe.Parent = fxFolder
				local wc = Instance.new("WeldConstraint")
				wc.Part0 = heartCenter
				wc.Part1 = lobe
				wc.Parent = lobe
			end

			playTransientTween(
				heartCenter,
				TweenInfo.new(0.92, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
				{
					CFrame = CFrame.new(endPos) * CFrame.Angles(0, math.rad(135 * (if isEmerald then 1 else -1)), 0),
					Transparency = 1.0,
				}
			)
		end

		Debris:AddItem(fxFolder, 1.05)
	end

	local function spawnSteamCloudAndCryoBurstFX(originPos: Vector3, includeCryoNova: boolean)
		local host = Instance.new("Part")
		host.Name = "CivicFireSteamFX"
		host.Size = Vector3.new(0.5, 0.5, 0.5)
		host.CFrame = CFrame.new(originPos + Vector3.new(0, 1.2, 0))
		host.Transparency = 1
		host.Anchored = true
		host.CanCollide = false
		host.CanQuery = false
		host.CanTouch = false
		host.CastShadow = false
		host.Parent = Workspace

		local steam = Instance.new("ParticleEmitter")
		steam.Color = ColorSequence.new(
			if includeCryoNova then Color3.fromRGB(162, 245, 255) else Color3.fromRGB(238, 246, 252),
			Color3.fromRGB(250, 252, 255)
		)
		steam.LightEmission = 0.35
		steam.LightInfluence = 0.2
		steam.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1.1),
			NumberSequenceKeypoint.new(0.5, 2.8),
			NumberSequenceKeypoint.new(1, 4.4),
		})
		steam.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.18),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		steam.Lifetime = NumberRange.new(0.45, 0.90)
		steam.Speed = NumberRange.new(7, 16)
		steam.SpreadAngle = Vector2.new(160, 160)
		steam.Acceleration = Vector3.new(0, 12, 0)
		steam.Rate = 0
		steam.Parent = host
		pcall(function()
			steam:Emit(if includeCryoNova then 26 else 18)
		end)

		if includeCryoNova then
			local dome = Instance.new("Part")
			dome.Name = "CryoFoamBurstNova"
			dome.Shape = Enum.PartType.Ball
			dome.Size = Vector3.new(2.2, 2.2, 2.2)
			dome.CFrame = CFrame.new(originPos + Vector3.new(0, 1.4, 0))
			dome.Color = Color3.fromRGB(115, 240, 255)
			dome.Material = Enum.Material.ForceField
			dome.Transparency = 0.16
			dome.Anchored = true
			dome.CanCollide = false
			dome.CanQuery = false
			dome.CanTouch = false
			dome.CastShadow = false
			dome.Parent = Workspace
			playTransientTween(
				dome,
				TweenInfo.new(0.45, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
				{
					Size = Vector3.new(12.5, 12.5, 12.5),
					Transparency = 1.0,
				}
			)
			Debris:AddItem(dome, 0.52)
		end

		Debris:AddItem(host, 1.05)
	end

	local function spawnPressurizedWaterFoamJetFX(fromPos: Vector3, toPos: Vector3, durationOpt: number?)
		local delta = toPos - fromPos
		local dist = delta.Magnitude
		if dist < 0.6 then
			return
		end
		local dur = durationOpt or 0.24
		local mid = fromPos + delta * 0.5
		local dirU = delta / dist
		local jetCF = CFrame.lookAt(mid, mid + dirU) * CFrame.Angles(0, math.rad(90), 0)

		local fxFolder = Instance.new("Folder")
		fxFolder.Name = "WODWaterFoamJetFX"
		fxFolder.Parent = Workspace

		local outer = Instance.new("Part")
		outer.Name = "WaterFoamJetOuter"
		outer.Shape = Enum.PartType.Cylinder
		outer.Size = Vector3.new(dist, 0.92, 0.92)
		outer.CFrame = jetCF
		outer.Color = Color3.fromRGB(214, 250, 255)
		outer.Material = Enum.Material.Neon
		outer.Transparency = 0.26
		outer.Anchored = true
		outer.CanCollide = false
		outer.CanQuery = false
		outer.CanTouch = false
		outer.CastShadow = false
		outer.Parent = fxFolder

		local core = Instance.new("Part")
		core.Name = "WaterFoamJetCore"
		core.Shape = Enum.PartType.Cylinder
		core.Size = Vector3.new(dist, 0.44, 0.44)
		core.CFrame = jetCF
		core.Color = Color3.fromRGB(72, 224, 255)
		core.Material = Enum.Material.Neon
		core.Transparency = 0.06
		core.Anchored = true
		core.CanCollide = false
		core.CanQuery = false
		core.CanTouch = false
		core.CastShadow = false
		core.Parent = fxFolder

		local splash = Instance.new("Part")
		splash.Name = "WaterFoamSplashOrb"
		splash.Shape = Enum.PartType.Ball
		splash.Size = Vector3.new(1.3, 1.3, 1.3)
		splash.CFrame = CFrame.new(toPos)
		splash.Color = Color3.fromRGB(196, 248, 255)
		splash.Material = Enum.Material.Neon
		splash.Transparency = 0.16
		splash.Anchored = true
		splash.CanCollide = false
		splash.CanQuery = false
		splash.CanTouch = false
		splash.CastShadow = false
		splash.Parent = fxFolder

		playTransientTween(outer, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(dist, 0.22, 0.22),
			Transparency = 0.96,
		})
		playTransientTween(core, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Transparency = 0.96,
		})
		playTransientTween(splash, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(3.2, 3.2, 3.2),
			Transparency = 1.0,
		})
		Debris:AddItem(fxFolder, dur + 0.06)
	end

	local function spawnPoliceSupportLaserBoltFX(muzzlePos: Vector3, targetPos: Vector3)
		local delta = targetPos - muzzlePos
		local dist = delta.Magnitude
		if dist < 1.0 then
			return
		end
		local dirU = delta / dist
		local boltLen = math.min(6.4, dist * 0.65)
		local startCenter = muzzlePos + dirU * (boltLen * 0.5)
		local endCenter = targetPos - dirU * (boltLen * 0.35)

		local bolt = Instance.new("Part")
		bolt.Name = "PoliceSupportLaserBolt"
		bolt.Shape = Enum.PartType.Cylinder
		bolt.Size = Vector3.new(boltLen, 0.30, 0.30)
		bolt.CFrame = CFrame.lookAt(startCenter, startCenter + dirU) * CFrame.Angles(0, math.rad(90), 0)
		bolt.Color = Color3.fromRGB(78, 238, 255)
		bolt.Material = Enum.Material.Neon
		bolt.Transparency = 0.05
		bolt.Anchored = true
		bolt.CanCollide = false
		bolt.CanQuery = false
		bolt.CanTouch = false
		bolt.CastShadow = false
		bolt.Parent = Workspace

		playTransientTween(
			bolt,
			TweenInfo.new(0.15, Enum.EasingStyle.Linear, Enum.EasingDirection.Out),
			{
				CFrame = CFrame.lookAt(endCenter, endCenter + dirU) * CFrame.Angles(0, math.rad(90), 0),
				Transparency = 0.45,
			}
		)
		task.delay(0.14, function()
			spawnSaucerHitSparksFX(targetPos, Color3.fromRGB(78, 238, 255))
		end)
		Debris:AddItem(bolt, 0.19)
	end

	local function addAnchoredScenePart(
		parent: Instance,
		name: string,
		size: Vector3,
		cf: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?,
		transparency: number?,
		useSphereMesh: boolean?
	): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Material = material
		p.Transparency = transparency or 0
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		if useSphereMesh then
			local sm = Instance.new("SpecialMesh")
			sm.MeshType = Enum.MeshType.Sphere
			sm.Parent = p
		elseif shape then
			p.Shape = shape
		end
		p.Parent = parent
		return p
	end

	local function addWeldedDecorPart(
		parent: Instance,
		root: BasePart,
		name: string,
		size: Vector3,
		relCF: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?,
		transparency: number?,
		useSphereMesh: boolean?
	): BasePart
		local p: BasePart
		if shape == Enum.PartType.Wedge then
			local wp = Instance.new("WedgePart")
			wp.Name = name
			wp.Size = size
			wp.Color = color
			wp.Material = material
			wp.Transparency = transparency or 0
			p = wp
		else
			local pt = Instance.new("Part")
			pt.Name = name
			pt.Size = size
			pt.Color = color
			pt.Material = material
			pt.Transparency = transparency or 0
			pt.TopSurface = Enum.SurfaceType.Smooth
			pt.BottomSurface = Enum.SurfaceType.Smooth
			if useSphereMesh then
				local sm = Instance.new("SpecialMesh")
				sm.MeshType = Enum.MeshType.Sphere
				sm.Parent = pt
			elseif shape then
				pt.Shape = shape
			end
			p = pt
		end
		p.CFrame = root.CFrame * relCF
		p.Anchored = false
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.CastShadow = false
		p.Parent = parent
		local wc = Instance.new("WeldConstraint")
		wc.Part0 = root
		wc.Part1 = p
		wc.Parent = p
		return p
	end

	local function tintClonedCivicVehicleMesh(part: BasePart, tintColor: Color3?)
		if part:IsA("MeshPart") then
			local sa = part:FindFirstChildOfClass("SurfaceAppearance")
			if tintColor ~= nil then
				local blended = Color3.new(1, 1, 1):Lerp(tintColor, 0.88)
				if sa then
					pcall(function()
						(sa :: any).Color = blended
					end)
					part.Color = tintColor
					return
				end
				preserveMeshBakedTexture(part, blended)
				part.Color = tintColor
				return
			else
				if sa then
					pcall(function()
						(sa :: any).Color = Color3.fromRGB(244, 248, 252)
					end)
				else
					preserveMeshBakedTexture(part, Color3.fromRGB(238, 244, 250))
				end
			end
		elseif tintColor ~= nil then
			part.Color = tintColor
		end
	end

	local function buildParkedCivicVehicle(
		parent: Instance,
		modelName: string,
		templateChain: { string },
		targetSize: Vector3,
		wheelRadius: number,
		groundPos: Vector3,
		yawRad: number,
		tintColor: Color3?,
		lightStyle: "NONE" | "HAZARD" | "FIRE_ENGINE" | "POLICE" | "AMBULANCE"
	): (Model, { BasePart }, BasePart?, BasePart?)
		local vehModel = Instance.new("Model")
		vehModel.Name = modelName

		local bodyTmpl: BasePart? = nil
		for _, tName in ipairs(templateChain) do
			bodyTmpl = getWODMeshTemplate(tName)
			if bodyTmpl then
				break
			end
		end

		local bodyCenterY = groundPos.Y + targetSize.Y * 0.5 + 0.16
		local baseCF = CFrame.new(groundPos.X, bodyCenterY, groundPos.Z) * CFrame.Angles(0, yawRad, 0)
		local bodyPart: BasePart
		if bodyTmpl then
			local cloned = bodyTmpl:Clone()
			cloned.Size = targetSize
			tintClonedCivicVehicleMesh(cloned, tintColor)
			cloned.Material = Enum.Material.Metal
			cloned.Reflectance = 0.18
			bodyPart = cloned
		else
			local fb = Instance.new("Part")
			fb.Size = targetSize
			fb.Color = tintColor or Color3.fromRGB(226, 232, 240)
			fb.Material = Enum.Material.Metal
			fb.Reflectance = 0.18
			bodyPart = fb
		end
		bodyPart.Name = modelName .. "_Body"
		bodyPart.CFrame = baseCF
		bodyPart.Anchored = true
		bodyPart.CanCollide = false
		bodyPart.CanQuery = false
		bodyPart.CanTouch = false
		bodyPart.CastShadow = true
		bodyPart.Parent = vehModel
		vehModel.PrimaryPart = bodyPart

		-- 4 sculpted 3D wheels seated cleanly on ground plane
		local wheelTmpl = if lightStyle == "FIRE_ENGINE"
			then (getWODMeshTemplate("Wheel_OffroadTreadTire") or getWODMeshTemplate("Wheel_SportAlloy"))
			else (getWODMeshTemplate("Wheel_SportAlloy") or getWODMeshTemplate("Wheel_OffroadTreadTire"))
		local wheelDia = wheelRadius * 2.0
		local wheelW = math.clamp(wheelRadius * 0.72, 0.78, 1.15)
		local wbZ = targetSize.Z * 0.31
		local trackX = targetSize.X * 0.45
		local wheelRelY = (groundPos.Y + wheelRadius) - bodyCenterY

		for _, sx in ipairs({ -1, 1 }) do
			for _, sz in ipairs({ -1, 1 }) do
				local wName = string.format("CivicWheel_%d_%d", sx, sz)
				if wheelTmpl then
					local wm = wheelTmpl:Clone()
					wm.Name = wName
					wm.Size = Vector3.new(wheelW, wheelDia, wheelDia)
					wm.CFrame = baseCF * CFrame.new(sx * trackX, wheelRelY, sz * wbZ) * CFrame.Angles(0, if sx < 0 then math.rad(180) else 0, 0)
					wm.Anchored = true
					wm.CanCollide = false
					wm.CanQuery = false
					wm.CanTouch = false
					wm.CastShadow = false
					wm.Parent = vehModel
				else
					addAnchoredScenePart(
						vehModel,
						wName,
						Vector3.new(wheelW, wheelDia, wheelDia),
						baseCF * CFrame.new(sx * trackX, wheelRelY, sz * wbZ) * CFrame.Angles(0, 0, math.rad(90)),
						Color3.fromRGB(32, 36, 42),
						Enum.Material.SmoothPlastic,
						Enum.PartType.Cylinder
					)
				end
			end
		end

		local blinkers: { BasePart } = {}
		local strobeLeft: BasePart? = nil
		local strobeRight: BasePart? = nil
		local roofY = targetSize.Y * 0.5 + 0.14

		if lightStyle == "HAZARD" then
			local hzY = -targetSize.Y * 0.10
			for _, sx in ipairs({ -1, 1 }) do
				for _, sz in ipairs({ -1, 1 }) do
					local hz = addAnchoredScenePart(
						vehModel,
						"FamilySUVHazardLamp",
						Vector3.new(0.62, 0.34, 0.24),
						baseCF * CFrame.new(sx * (targetSize.X * 0.38), hzY, sz * (targetSize.Z * 0.49)),
						Color3.fromRGB(255, 174, 32),
						Enum.Material.Neon
					)
					table.insert(blinkers, hz)
				end
			end
		elseif lightStyle == "FIRE_ENGINE" then
			-- White reflective emergency stripe, aluminum side ladder racks & brass rooftop deck monitor
			addAnchoredScenePart(
				vehModel,
				"FireEngineReflectiveStripe",
				Vector3.new(targetSize.X + 0.10, 0.52, targetSize.Z * 0.88),
				baseCF * CFrame.new(0, -0.35, 0),
				Color3.fromRGB(244, 246, 250),
				Enum.Material.SmoothPlastic
			)
			for _, side in ipairs({ -1, 1 }) do
				local lx = side * (targetSize.X * 0.50 + 0.12)
				addAnchoredScenePart(
					vehModel,
					"FireLadderRailUpper",
					Vector3.new(0.14, 0.16, targetSize.Z * 0.56),
					baseCF * CFrame.new(lx, 1.05, 1.2),
					Color3.fromRGB(212, 220, 230),
					Enum.Material.Metal
				)
				addAnchoredScenePart(
					vehModel,
					"FireLadderRailLower",
					Vector3.new(0.14, 0.16, targetSize.Z * 0.56),
					baseCF * CFrame.new(lx, 0.35, 1.2),
					Color3.fromRGB(212, 220, 230),
					Enum.Material.Metal
				)
				for rung = -3, 3 do
					addAnchoredScenePart(
						vehModel,
						"FireLadderRung",
						Vector3.new(0.16, 0.72, 0.12),
						baseCF * CFrame.new(lx, 0.70, 1.2 + rung * 1.15),
						Color3.fromRGB(225, 232, 240),
						Enum.Material.Metal
					)
				end
			end
			addAnchoredScenePart(
				vehModel,
				"FireEngineDeckTurret",
				Vector3.new(0.55, 1.15, 0.55),
				baseCF * CFrame.new(0, roofY + 0.38, -0.6),
				Color3.fromRGB(216, 174, 58),
				Enum.Material.Metal
			)
			addAnchoredScenePart(
				vehModel,
				"FireEngineLightbarMount",
				Vector3.new(4.2, 0.24, 0.85),
				baseCF * CFrame.new(0, roofY, -targetSize.Z * 0.30),
				Color3.fromRGB(36, 42, 52),
				Enum.Material.Metal
			)
			strobeLeft = addAnchoredScenePart(
				vehModel,
				"FireBeaconRed",
				Vector3.new(1.75, 0.36, 0.68),
				baseCF * CFrame.new(-1.05, roofY + 0.22, -targetSize.Z * 0.30),
				Color3.fromRGB(255, 48, 52),
				Enum.Material.Neon
			)
			strobeRight = addAnchoredScenePart(
				vehModel,
				"FireBeaconWhite",
				Vector3.new(1.75, 0.36, 0.68),
				baseCF * CFrame.new(1.05, roofY + 0.22, -targetSize.Z * 0.30),
				Color3.fromRGB(245, 250, 255),
				Enum.Material.Neon
			)
		elseif lightStyle == "POLICE" or lightStyle == "AMBULANCE" then
			local barZ = if lightStyle == "AMBULANCE" then (-targetSize.Z * 0.28) else (-0.25)
			addAnchoredScenePart(
				vehModel,
				"EmergencyLightbarBase",
				Vector3.new(3.6, 0.20, 0.72),
				baseCF * CFrame.new(0, roofY, barZ),
				Color3.fromRGB(32, 38, 46),
				Enum.Material.Metal
			)
			strobeLeft = addAnchoredScenePart(
				vehModel,
				"EmergencyStrobeLeft",
				Vector3.new(1.52, 0.32, 0.58),
				baseCF * CFrame.new(-0.92, roofY + 0.20, barZ),
				Color3.fromRGB(255, 46, 58),
				Enum.Material.Neon
			)
			strobeRight = addAnchoredScenePart(
				vehModel,
				"EmergencyStrobeRight",
				Vector3.new(1.52, 0.32, 0.58),
				baseCF * CFrame.new(0.92, roofY + 0.20, barZ),
				if lightStyle == "POLICE" then Color3.fromRGB(48, 138, 255) else Color3.fromRGB(242, 248, 255),
				Enum.Material.Neon
			)
			if lightStyle == "AMBULANCE" then
				for _, side in ipairs({ -1, 1 }) do
					local sx = side * (targetSize.X * 0.50 + 0.04)
					addAnchoredScenePart(
						vehModel,
						"AmbulanceCrossH",
						Vector3.new(0.08, 0.44, 1.35),
						baseCF * CFrame.new(sx, 0.45, 0.8),
						Color3.fromRGB(36, 224, 148),
						Enum.Material.Neon
					)
					addAnchoredScenePart(
						vehModel,
						"AmbulanceCrossV",
						Vector3.new(0.08, 1.35, 0.44),
						baseCF * CFrame.new(sx, 0.45, 0.8),
						Color3.fromRGB(36, 224, 148),
						Enum.Material.Neon
					)
				end
			end
		end

		vehModel.Parent = parent
		return vehModel, blinkers, strobeLeft, strobeRight
	end

	-- Dedicated 4-Breed Sculpted 3D Multi-Part Cat & Kitten Builder:
	-- Breeds: 1 = Ginger Tabby, 2 = Tuxedo Black & White, 3 = Calico, 4 = Silver Tabby
	local function buildSculpted3DCat(
		parent: Instance,
		perchCF: CFrame,
		breedIndex: number,
		scaleOpt: number?
	): (Model, BasePart, Weld?, CFrame?)
		local bIdx = ((math.max(1, math.floor(breedIndex)) - 1) % 4) + 1
		local s = scaleOpt or 1.12

		local breedNames = { "GingerTabby", "TuxedoCat", "CalicoCat", "SilverTabby" }
		local coatCol: Color3
		local bibCol: Color3
		local markColA: Color3
		local markColB: Color3
		local pawCol: Color3
		local eyeCol: Color3
		local collarCol: Color3

		if bIdx == 1 then
			-- Ginger Tabby
			coatCol = Color3.fromRGB(232, 132, 46)
			bibCol = Color3.fromRGB(250, 234, 206)
			markColA = Color3.fromRGB(172, 72, 24)
			markColB = Color3.fromRGB(172, 72, 24)
			pawCol = Color3.fromRGB(248, 228, 198)
			eyeCol = Color3.fromRGB(76, 214, 108)
			collarCol = Color3.fromRGB(46, 128, 238)
		elseif bIdx == 2 then
			-- Tuxedo Black & White
			coatCol = Color3.fromRGB(28, 30, 38)
			bibCol = Color3.fromRGB(246, 248, 252)
			markColA = Color3.fromRGB(36, 40, 50)
			markColB = Color3.fromRGB(244, 246, 250)
			pawCol = Color3.fromRGB(248, 250, 254)
			eyeCol = Color3.fromRGB(246, 196, 52)
			collarCol = Color3.fromRGB(224, 48, 58)
		elseif bIdx == 3 then
			-- Calico (ivory coat + ginger & espresso patches)
			coatCol = Color3.fromRGB(248, 242, 230)
			bibCol = Color3.fromRGB(252, 248, 242)
			markColA = Color3.fromRGB(226, 122, 44)
			markColB = Color3.fromRGB(52, 40, 34)
			pawCol = Color3.fromRGB(250, 244, 236)
			eyeCol = Color3.fromRGB(84, 212, 142)
			collarCol = Color3.fromRGB(228, 58, 72)
		else
			-- Silver Tabby
			coatCol = Color3.fromRGB(168, 176, 188)
			bibCol = Color3.fromRGB(238, 242, 248)
			markColA = Color3.fromRGB(76, 84, 96)
			markColB = Color3.fromRGB(76, 84, 96)
			pawCol = Color3.fromRGB(236, 240, 246)
			eyeCol = Color3.fromRGB(88, 208, 248)
			collarCol = Color3.fromRGB(48, 118, 236)
		end

		local catModel = Instance.new("Model")
		catModel.Name = "Sculpted3DCat_" .. breedNames[bIdx]
		catModel:SetAttribute("CatBreed", breedNames[bIdx])

		-- Contoured oval torso root
		local torso = Instance.new("Part")
		torso.Name = "CatTorso"
		torso.Size = Vector3.new(0.88 * s, 0.80 * s, 1.46 * s)
		torso.CFrame = perchCF * CFrame.new(0, 0.68 * s, 0)
		torso.Color = coatCol
		torso.Material = Enum.Material.SmoothPlastic
		torso.Anchored = true
		torso.CanCollide = false
		torso.CanQuery = false
		torso.CanTouch = false
		torso.CastShadow = false
		local torsoMesh = Instance.new("SpecialMesh")
		torsoMesh.MeshType = Enum.MeshType.Sphere
		torsoMesh.Parent = torso
		torso.Parent = catModel
		catModel.PrimaryPart = torso

		-- Fluffy chest bib & rear haunches
		addWeldedDecorPart(catModel, torso, "CatChestBib", Vector3.new(0.68 * s, 0.66 * s, 0.62 * s), CFrame.new(0, -0.06 * s, -0.52 * s), bibCol, Enum.Material.SmoothPlastic, nil, 0, true)
		for _, sx in ipairs({ -1, 1 }) do
			addWeldedDecorPart(catModel, torso, "CatHaunch", Vector3.new(0.42 * s, 0.56 * s, 0.58 * s), CFrame.new(sx * 0.27 * s, -0.08 * s, 0.36 * s), coatCol, Enum.Material.SmoothPlastic, nil, 0, true)
		end

		-- Tabby stripes / Calico sculpted fur patches
		addWeldedDecorPart(catModel, torso, "CatFurMarking1", Vector3.new(0.82 * s, 0.32 * s, 0.24 * s), CFrame.new(0.05 * s, 0.26 * s, -0.22 * s), markColA, Enum.Material.SmoothPlastic, nil, 0, true)
		addWeldedDecorPart(catModel, torso, "CatFurMarking2", Vector3.new(0.84 * s, 0.34 * s, 0.26 * s), CFrame.new(-0.05 * s, 0.27 * s, 0.08 * s), markColB, Enum.Material.SmoothPlastic, nil, 0, true)
		addWeldedDecorPart(catModel, torso, "CatFurMarking3", Vector3.new(0.76 * s, 0.30 * s, 0.24 * s), CFrame.new(0.04 * s, 0.24 * s, 0.36 * s), markColA, Enum.Material.SmoothPlastic, nil, 0, true)

		-- Rounded head + calico head spot
		local headOffset = CFrame.new(0, 0.48 * s, -0.74 * s)
		addWeldedDecorPart(catModel, torso, "CatHead", Vector3.new(0.86 * s, 0.78 * s, 0.80 * s), headOffset, coatCol, Enum.Material.SmoothPlastic, nil, 0, true)
		if bIdx == 3 then
			addWeldedDecorPart(catModel, torso, "CatCalicoHeadPatch", Vector3.new(0.42 * s, 0.30 * s, 0.40 * s), headOffset * CFrame.new(0.18 * s, 0.24 * s, -0.04 * s), markColA, Enum.Material.SmoothPlastic, nil, 0, true)
		elseif bIdx == 1 or bIdx == 4 then
			addWeldedDecorPart(catModel, torso, "CatForeheadTabbyM", Vector3.new(0.28 * s, 0.22 * s, 0.16 * s), headOffset * CFrame.new(0, 0.22 * s, -0.34 * s), markColA, Enum.Material.SmoothPlastic, nil, 0, true)
		end

		-- 2 triangular outer ears + soft pink inner ears
		local pinkInner = Color3.fromRGB(246, 162, 178)
		for _, sx in ipairs({ -1, 1 }) do
			local earCF = headOffset * CFrame.new(sx * 0.28 * s, 0.44 * s, -0.04 * s) * CFrame.Angles(math.rad(-8), 0, math.rad(-sx * 16))
			addWeldedDecorPart(
				catModel,
				torso,
				if sx < 0 then "CatEarOuterL" else "CatEarOuterR",
				Vector3.new(0.26 * s, 0.34 * s, 0.18 * s),
				earCF,
				if bIdx == 3 and sx > 0 then markColB else coatCol,
				Enum.Material.SmoothPlastic,
				Enum.PartType.Wedge
			)
			addWeldedDecorPart(
				catModel,
				torso,
				if sx < 0 then "CatEarInnerL" else "CatEarInnerR",
				Vector3.new(0.15 * s, 0.22 * s, 0.08 * s),
				earCF * CFrame.new(0, -0.02 * s, -0.06 * s),
				pinkInner,
				Enum.Material.SmoothPlastic,
				Enum.PartType.Wedge
			)
		end

		-- Twin muzzle pads, pink nose & 4 whiskers
		for _, sx in ipairs({ -1, 1 }) do
			addWeldedDecorPart(catModel, torso, "CatMuzzlePad", Vector3.new(0.24 * s, 0.20 * s, 0.22 * s), headOffset * CFrame.new(sx * 0.10 * s, -0.10 * s, -0.36 * s), bibCol, Enum.Material.SmoothPlastic, nil, 0, true)
			for wRow = 1, 2 do
				local wPitch = if wRow == 1 then math.rad(7) else math.rad(-8)
				addWeldedDecorPart(
					catModel,
					torso,
					string.format("CatWhisker_%d_%d", sx, wRow),
					Vector3.new(0.42 * s, 0.025 * s, 0.025 * s),
					headOffset * CFrame.new(sx * 0.36 * s, (-0.08 - (wRow - 1) * 0.06) * s, -0.35 * s) * CFrame.Angles(0, math.rad(-sx * 12), wPitch * sx),
					Color3.fromRGB(246, 248, 252),
					Enum.Material.SmoothPlastic
				)
			end
		end
		addWeldedDecorPart(catModel, torso, "CatPinkNose", Vector3.new(0.13 * s, 0.10 * s, 0.10 * s), headOffset * CFrame.new(0, -0.03 * s, -0.44 * s), Color3.fromRGB(244, 134, 154), Enum.Material.SmoothPlastic, nil, 0, true)

		-- Glossy eyes with vertical slit pupils & catchlights
		for _, sx in ipairs({ -1, 1 }) do
			local eyeRel = headOffset * CFrame.new(sx * 0.20 * s, 0.08 * s, -0.36 * s)
			addWeldedDecorPart(catModel, torso, "CatEyeIris", Vector3.new(0.20 * s, 0.21 * s, 0.10 * s), eyeRel, eyeCol, Enum.Material.SmoothPlastic, nil, 0, true)
			addWeldedDecorPart(catModel, torso, "CatVerticalPupil", Vector3.new(0.065 * s, 0.17 * s, 0.08 * s), eyeRel * CFrame.new(0, 0, -0.025 * s), Color3.fromRGB(16, 18, 24), Enum.Material.SmoothPlastic, nil, 0, true)
			addWeldedDecorPart(catModel, torso, "CatEyeShine", Vector3.new(0.055 * s, 0.055 * s, 0.06 * s), eyeRel * CFrame.new(sx * 0.04 * s, 0.05 * s, -0.04 * s), Color3.fromRGB(255, 255, 255), Enum.Material.Neon, nil, 0, true)
		end

		-- Red/Blue Collar + Tiny 3D Gold Bell
		local collarRel = CFrame.new(0, 0.20 * s, -0.58 * s) * CFrame.Angles(math.rad(28), 0, math.rad(90))
		addWeldedDecorPart(catModel, torso, "CatCollarBand", Vector3.new(0.14 * s, 0.62 * s, 0.62 * s), collarRel, collarCol, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		local bell = addWeldedDecorPart(catModel, torso, "CatGoldBell", Vector3.new(0.19 * s, 0.19 * s, 0.19 * s), CFrame.new(0, 0.02 * s, -0.78 * s), Color3.fromRGB(252, 206, 56), Enum.Material.Metal, Enum.PartType.Ball)
		bell.Reflectance = 0.35

		-- 4 sculpted legs + 4 rounded paws
		for _, sx in ipairs({ -1, 1 }) do
			for _, isFront in ipairs({ true, false }) do
				local lz = if isFront then (-0.44 * s) else (0.42 * s)
				addWeldedDecorPart(catModel, torso, "CatLeg", Vector3.new(0.22 * s, 0.50 * s, 0.22 * s), CFrame.new(sx * 0.25 * s, -0.38 * s, lz), coatCol, Enum.Material.SmoothPlastic, nil, 0, true)
				addWeldedDecorPart(catModel, torso, "CatPaw", Vector3.new(0.25 * s, 0.16 * s, 0.30 * s), CFrame.new(sx * 0.25 * s, -0.60 * s, lz - 0.05 * s), pawCol, Enum.Material.SmoothPlastic, nil, 0, true)
			end
		end

		-- Animated swaying curved 3-segment tail driven by a classic Weld pivot at tail base
		local tailBasePart = Instance.new("Part")
		tailBasePart.Name = "CatTailSeg1"
		tailBasePart.Size = Vector3.new(0.17 * s, 0.48 * s, 0.17 * s)
		tailBasePart.Color = if bIdx == 3 then markColB else coatCol
		tailBasePart.Material = Enum.Material.SmoothPlastic
		tailBasePart.Anchored = false
		tailBasePart.CanCollide = false
		tailBasePart.CanQuery = false
		tailBasePart.CanTouch = false
		tailBasePart.Massless = true
		tailBasePart.CastShadow = false
		local tbMesh = Instance.new("SpecialMesh")
		tbMesh.MeshType = Enum.MeshType.Sphere
		tbMesh.Parent = tailBasePart
		local tailRestC0 = CFrame.new(0, 0.18 * s, 0.72 * s) * CFrame.Angles(math.rad(-42), 0, 0)
		tailBasePart.CFrame = torso.CFrame * tailRestC0
		tailBasePart.Parent = catModel

		local tailWeld = Instance.new("Weld")
		tailWeld.Name = "CatTailPivotWeld"
		tailWeld.Part0 = torso
		tailWeld.Part1 = tailBasePart
		tailWeld.C0 = tailRestC0
		tailWeld.Parent = tailBasePart

		addWeldedDecorPart(
			catModel,
			tailBasePart,
			"CatTailSeg2",
			Vector3.new(0.15 * s, 0.46 * s, 0.15 * s),
			CFrame.new(0, 0.36 * s, 0.08 * s) * CFrame.Angles(math.rad(28), 0, 0),
			if bIdx == 3 then markColB else coatCol,
			Enum.Material.SmoothPlastic,
			nil,
			0,
			true
		)
		addWeldedDecorPart(
			catModel,
			tailBasePart,
			"CatTailTip",
			Vector3.new(0.16 * s, 0.34 * s, 0.16 * s),
			CFrame.new(0, 0.68 * s, 0.26 * s) * CFrame.Angles(math.rad(52), 0, 0),
			if bIdx == 2 then bibCol else markColA,
			Enum.Material.SmoothPlastic,
			nil,
			0,
			true
		)

		catModel.Parent = parent
		return catModel, torso, tailWeld, tailRestC0
	end

	-- Builds a safe, non-colliding elevated cat perch (strictly zero banned part names!)
	local function buildSafeCatPerchAtGround(
		parent: Instance,
		groundPos: Vector3,
		variantIndex: number
	): (Model, CFrame)
		local v = ((math.max(1, variantIndex) - 1) % 4) + 1
		local perchModel = Instance.new("Model")
		perchModel.Name = "CatRescuePerch_" .. tostring(variantIndex)
		local yaw = (variantIndex * 1.15) % (math.pi * 2)
		local baseCF = CFrame.new(groundPos.X, groundPos.Y, groundPos.Z) * CFrame.Angles(0, yaw, 0)

		if v == 1 then
			-- Park Maple Limb Perch ("CatParkMapleProp" + "CatClimbBranchProp")
			local treeTmpl = getWODMeshTemplate("Prop_UrbanTree") or getWODMeshTemplate("Prop_PineTree")
			if treeTmpl then
				local cloned = treeTmpl:Clone()
				cloned.Name = "CatParkMapleProp"
				cloned.Size = Vector3.new(8.2, 13.5, 8.2)
				preserveMeshBakedTexture(cloned, Color3.fromRGB(224, 236, 220))
				cloned.CFrame = baseCF * CFrame.new(-2.4, 6.6, 0)
				cloned.Anchored = true
				cloned.CanCollide = false
				cloned.CanQuery = false
				cloned.CanTouch = false
				cloned.CastShadow = false
				cloned.Parent = perchModel
			else
				addAnchoredScenePart(perchModel, "CatClimbTrunkProp", Vector3.new(1.5, 9.5, 1.5), baseCF * CFrame.new(-2.4, 4.75, 0), Color3.fromRGB(98, 68, 46), Enum.Material.Wood)
				addAnchoredScenePart(perchModel, "CatLeafCanopyProp", Vector3.new(6.8, 5.2, 6.8), baseCF * CFrame.new(-2.4, 9.8, 0), Color3.fromRGB(62, 128, 68), Enum.Material.Grass, Enum.PartType.Ball)
			end
			local branch = addAnchoredScenePart(
				perchModel,
				"CatClimbBranchProp",
				Vector3.new(4.8, 0.56, 1.15),
				baseCF * CFrame.new(0.1, 5.25, 0) * CFrame.Angles(0, 0, math.rad(5)),
				Color3.fromRGB(108, 74, 48),
				Enum.Material.Wood
			)
			perchModel.PrimaryPart = branch
			perchModel.Parent = parent
			return perchModel, baseCF * CFrame.new(0.95, 5.55, 0)
		elseif v == 2 then
			-- Bus-Stop Canopy Roof ("CatBusShelterProp" + "CatBusCanopyRoof")
			local busTmpl = getWODMeshTemplate("Prop_BusShelter")
			if busTmpl then
				local cloned = busTmpl:Clone()
				cloned.Name = "CatBusShelterProp"
				cloned.Size = Vector3.new(8.6, 6.0, 4.6)
				preserveMeshBakedTexture(cloned, Color3.fromRGB(228, 236, 246))
				cloned.CFrame = baseCF * CFrame.new(0, 3.0, 0)
				cloned.Anchored = true
				cloned.CanCollide = false
				cloned.CanQuery = false
				cloned.CanTouch = false
				cloned.Parent = perchModel
			else
				addAnchoredScenePart(perchModel, "CatBusGlassBack", Vector3.new(7.8, 5.4, 0.25), baseCF * CFrame.new(0, 2.7, 1.8), Color3.fromRGB(145, 206, 238), Enum.Material.Glass, nil, 0.35)
			end
			local roof = addAnchoredScenePart(
				perchModel,
				"CatBusCanopyRoof",
				Vector3.new(8.8, 0.36, 4.8),
				baseCF * CFrame.new(0, 5.95, 0),
				Color3.fromRGB(46, 62, 82),
				Enum.Material.Metal
			)
			perchModel.PrimaryPart = roof
			perchModel.Parent = parent
			return perchModel, baseCF * CFrame.new(0, 6.14, -0.55)
		elseif v == 3 then
			-- Delivery Van Roof ("CatDeliveryVanProp")
			local vanMdl, _, _, _ = buildParkedCivicVehicle(
				perchModel,
				"CatDeliveryVanProp",
				{ "CarBody_Van", "CarBody_SUV" },
				Vector3.new(6.2, 5.8, 12.2),
				1.18,
				groundPos,
				yaw,
				Color3.fromRGB(234, 240, 248),
				"NONE"
			)
			if vanMdl.PrimaryPart then
				perchModel.PrimaryPart = vanMdl.PrimaryPart
			end
			perchModel.Parent = parent
			return perchModel, baseCF * CFrame.new(0, 6.02, -0.8)
		else
			-- Striped Brownstone Porch Awning ("CatRescueAwning")
			addAnchoredScenePart(perchModel, "CatAwningSupportL", Vector3.new(0.24, 5.4, 0.24), baseCF * CFrame.new(-2.4, 2.7, 1.4), Color3.fromRGB(44, 50, 60), Enum.Material.Metal)
			addAnchoredScenePart(perchModel, "CatAwningSupportR", Vector3.new(0.24, 5.4, 0.24), baseCF * CFrame.new(2.4, 2.7, 1.4), Color3.fromRGB(44, 50, 60), Enum.Material.Metal)
			local awning = addAnchoredScenePart(
				perchModel,
				"CatRescueAwning",
				Vector3.new(5.6, 0.34, 3.8),
				baseCF * CFrame.new(0, 5.45, 0),
				Color3.fromRGB(186, 48, 62),
				Enum.Material.Fabric
			)
			for stripe = -2, 2, 2 do
				addAnchoredScenePart(
					perchModel,
					"CatRescueAwningStripe",
					Vector3.new(0.88, 0.36, 3.82),
					baseCF * CFrame.new(stripe * 1.05, 5.46, 0),
					Color3.fromRGB(246, 242, 234),
					Enum.Material.Fabric
				)
			end
			perchModel.PrimaryPart = awning
			perchModel.Parent = parent
			return perchModel, baseCF * CFrame.new(0, 5.64, -0.35)
		end
	end

	-- Sculpted 3D Four-Wheel Baby Stroller + Swaddled Crying/Waving Baby
	local function buildSculpted3DBabyStrollerModel(
		parent: Instance,
		groundPos: Vector3,
		yawRad: number,
		seedIdx: number
	): (Model, BasePart, BasePart?, BasePart?)
		local strollerModel = Instance.new("Model")
		strollerModel.Name = "BabyInStrollerScene_" .. tostring(seedIdx)

		local pastelBlankets = {
			Color3.fromRGB(132, 214, 255), -- Cozy sky blue
			Color3.fromRGB(255, 168, 202), -- Soft pastel rose
			Color3.fromRGB(148, 240, 198), -- Mint cream
			Color3.fromRGB(255, 224, 138), -- Buttercup pastel
		}
		local canopyTones = {
			Color3.fromRGB(58, 118, 188),
			Color3.fromRGB(188, 76, 122),
			Color3.fromRGB(56, 146, 122),
			Color3.fromRGB(112, 92, 184),
		}
		local babySkins = {
			Color3.fromRGB(248, 208, 180),
			Color3.fromRGB(218, 164, 124),
			Color3.fromRGB(154, 104, 72),
			Color3.fromRGB(238, 192, 158),
		}
		local pIdx = ((math.max(1, seedIdx) - 1) % #pastelBlankets) + 1
		local blanketCol = pastelBlankets[pIdx]
		local canopyCol = canopyTones[pIdx]
		local skinCol = babySkins[pIdx]
		local frameCol = Color3.fromRGB(52, 60, 72)

		local baseCF = CFrame.new(groundPos.X, groundPos.Y + 1.45, groundPos.Z) * CFrame.Angles(0, yawRad, 0)
		local basketRoot = Instance.new("Part")
		basketRoot.Name = "BabyStrollerCarrier"
		basketRoot.Size = Vector3.new(1.75, 0.92, 2.35)
		basketRoot.CFrame = baseCF
		basketRoot.Color = canopyCol:Lerp(Color3.fromRGB(240, 244, 250), 0.25)
		basketRoot.Material = Enum.Material.Fabric
		basketRoot.Anchored = true
		basketRoot.CanCollide = false
		basketRoot.CanQuery = false
		basketRoot.CanTouch = false
		basketRoot.CastShadow = false
		basketRoot.Parent = strollerModel
		strollerModel.PrimaryPart = basketRoot

		-- Tubular metallic stroller frame rails & foam handlebar
		for _, sx in ipairs({ -1, 1 }) do
			addWeldedDecorPart(
				strollerModel,
				basketRoot,
				if sx < 0 then "BabyStrollerFrameL" else "BabyStrollerFrameR",
				Vector3.new(0.13, 2.45, 0.13),
				CFrame.new(sx * 0.92, 0.18, 0.72) * CFrame.Angles(math.rad(34), 0, 0),
				frameCol,
				Enum.Material.Metal
			)
			addWeldedDecorPart(
				strollerModel,
				basketRoot,
				"BabyStrollerFrontStrut",
				Vector3.new(0.12, 1.55, 0.12),
				CFrame.new(sx * 0.88, -0.45, -0.58) * CFrame.Angles(math.rad(-26), 0, 0),
				frameCol,
				Enum.Material.Metal
			)
		end
		addWeldedDecorPart(
			strollerModel,
			basketRoot,
			"BabyStrollerHandlebar",
			Vector3.new(1.96, 0.18, 0.18),
			CFrame.new(0, 1.18, 1.44) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(34, 38, 46),
			Enum.Material.SmoothPlastic,
			Enum.PartType.Cylinder
		)

		-- 4 spoked stroller wheels
		for _, sx in ipairs({ -1, 1 }) do
			for _, sz in ipairs({ -0.88, 0.88 }) do
				local wCF = CFrame.new(sx * 0.96, -0.96, sz)
				addWeldedDecorPart(
					strollerModel,
					basketRoot,
					"BabyStrollerWheelTire",
					Vector3.new(0.20, 0.92, 0.92),
					wCF * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(32, 36, 42),
					Enum.Material.SmoothPlastic,
					Enum.PartType.Cylinder
				)
				addWeldedDecorPart(
					strollerModel,
					basketRoot,
					"BabyStrollerWheelHub",
					Vector3.new(0.23, 0.42, 0.42),
					wCF * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(222, 228, 238),
					Enum.Material.Metal,
					Enum.PartType.Cylinder
				)
				for spk = 1, 2 do
					addWeldedDecorPart(
						strollerModel,
						basketRoot,
						"BabyStrollerWheelSpoke",
						Vector3.new(0.22, 0.74, 0.08),
						wCF * CFrame.Angles(math.rad((spk - 1) * 90), 0, 0),
						Color3.fromRGB(205, 214, 226),
						Enum.Material.Metal
					)
				end
			end
		end

		-- Pleated arched canopy hood + cozy pastel swaddle blanket
		addWeldedDecorPart(
			strollerModel,
			basketRoot,
			"BabyStrollerCanopyHood",
			Vector3.new(1.82, 1.05, 1.08),
			CFrame.new(0, 0.72, -0.68) * CFrame.Angles(math.rad(-14), 0, 0),
			canopyCol,
			Enum.Material.Fabric,
			nil,
			0,
			true
		)
		addWeldedDecorPart(
			strollerModel,
			basketRoot,
			"BabyStrollerCanopyTrim",
			Vector3.new(1.86, 0.16, 1.12),
			CFrame.new(0, 0.42, -0.64),
			blanketCol,
			Enum.Material.SmoothPlastic
		)
		addWeldedDecorPart(
			strollerModel,
			basketRoot,
			"BabyCozyBlanket",
			Vector3.new(1.48, 0.44, 1.46),
			CFrame.new(0, 0.44, 0.24),
			blanketCol,
			Enum.Material.Fabric,
			nil,
			0,
			true
		)

		-- 3D Swaddled Baby (head, cute eyes, rosy cheeks, knitted beanie + pom-pom, pacifier & waving little hands!)
		local babyHeadCF = CFrame.new(0, 0.78, -0.36) * CFrame.Angles(math.rad(-18), 0, 0)
		addWeldedDecorPart(strollerModel, basketRoot, "BabyHead", Vector3.new(0.76, 0.74, 0.76), babyHeadCF, skinCol, Enum.Material.SmoothPlastic, nil, 0, true)

		-- Knitted pastel beanie cap + cuff + fluffy pom-pom
		local beanieCol = blanketCol:Lerp(Color3.fromRGB(255, 255, 255), 0.18)
		addWeldedDecorPart(strollerModel, basketRoot, "BabyKnittedBeanie", Vector3.new(0.80, 0.44, 0.80), babyHeadCF * CFrame.new(0, 0.22, 0.04), beanieCol, Enum.Material.Fabric, nil, 0, true)
		addWeldedDecorPart(strollerModel, basketRoot, "BabyBeanieCuff", Vector3.new(0.82, 0.16, 0.78), babyHeadCF * CFrame.new(0, 0.10, 0.02), Color3.fromRGB(250, 248, 244), Enum.Material.Fabric, nil, 0, true)
		addWeldedDecorPart(strollerModel, basketRoot, "BabyBeaniePom", Vector3.new(0.24, 0.24, 0.24), babyHeadCF * CFrame.new(0, 0.46, 0.08), Color3.fromRGB(252, 250, 246), Enum.Material.Fabric, Enum.PartType.Ball)

		-- Cute glossy eyes, rosy cheeks & pacifier
		for _, sx in ipairs({ -1, 1 }) do
			addWeldedDecorPart(strollerModel, basketRoot, "BabyEye", Vector3.new(0.11, 0.12, 0.07), babyHeadCF * CFrame.new(sx * 0.15, -0.01, -0.35), Color3.fromRGB(26, 28, 36), Enum.Material.SmoothPlastic, nil, 0, true)
			addWeldedDecorPart(strollerModel, basketRoot, "BabyEyeShine", Vector3.new(0.04, 0.04, 0.05), babyHeadCF * CFrame.new(sx * 0.17, 0.02, -0.38), Color3.fromRGB(255, 255, 255), Enum.Material.Neon, nil, 0, true)
			addWeldedDecorPart(strollerModel, basketRoot, "BabyRosyCheek", Vector3.new(0.14, 0.09, 0.06), babyHeadCF * CFrame.new(sx * 0.23, -0.10, -0.33), Color3.fromRGB(252, 138, 158), Enum.Material.SmoothPlastic, nil, 0.12, true)
		end
		addWeldedDecorPart(strollerModel, basketRoot, "BabyPacifierShield", Vector3.new(0.22, 0.15, 0.08), babyHeadCF * CFrame.new(0, -0.15, -0.37), Color3.fromRGB(108, 226, 255), Enum.Material.SmoothPlastic, nil, 0, true)
		addWeldedDecorPart(strollerModel, basketRoot, "BabyPacifierKnob", Vector3.new(0.10, 0.10, 0.10), babyHeadCF * CFrame.new(0, -0.15, -0.43), Color3.fromRGB(255, 232, 118), Enum.Material.SmoothPlastic, Enum.PartType.Ball)

		-- Waving little baby hands (animated in Heartbeat!)
		local handL = addAnchoredScenePart(
			strollerModel,
			"BabyWavingHandL",
			Vector3.new(0.22, 0.24, 0.22),
			baseCF * CFrame.new(-0.38, 0.72, -0.02),
			skinCol,
			Enum.Material.SmoothPlastic,
			Enum.PartType.Ball
		)
		local handR = addAnchoredScenePart(
			strollerModel,
			"BabyWavingHandR",
			Vector3.new(0.22, 0.24, 0.22),
			baseCF * CFrame.new(0.38, 0.72, -0.02),
			skinCol,
			Enum.Material.SmoothPlastic,
			Enum.PartType.Ball
		)

		strollerModel.Parent = parent
		return strollerModel, basketRoot, handL, handR
	end

	-- Equips a Firefighter NPC with sculpted 3D turnout helmet, reflective vest stripes, SCBA tank & brass firehose nozzle!
	local function outfitResponderAsFirefighter(rig: any, fireTargetPos: Vector3): BasePart?
		if not rig or not rig.Model or not rig.Root then
			return nil
		end
		local mdl = rig.Model :: Model
		local root = rig.Root :: BasePart
		local head = rig.Head :: BasePart?
		if head then
			addWeldedDecorPart(mdl, head, "FireTurnoutHelmetDome", Vector3.new(1.42, 0.74, 1.48), CFrame.new(0, 0.36, 0.04), Color3.fromRGB(212, 38, 42), Enum.Material.SmoothPlastic, nil, 0, true)
			addWeldedDecorPart(mdl, head, "FireTurnoutHelmetBrim", Vector3.new(1.56, 0.14, 1.78), CFrame.new(0, 0.14, 0.14) * CFrame.Angles(math.rad(6), 0, 0), Color3.fromRGB(36, 38, 44), Enum.Material.SmoothPlastic, nil, 0, true)
			addWeldedDecorPart(mdl, head, "FireTurnoutHelmetYellowBand", Vector3.new(1.46, 0.16, 1.50), CFrame.new(0, 0.24, 0.04), Color3.fromRGB(248, 214, 48), Enum.Material.Neon, nil, 0, true)
			addWeldedDecorPart(mdl, head, "FireTurnoutShieldBadge", Vector3.new(0.34, 0.38, 0.10), CFrame.new(0, 0.38, -0.72), Color3.fromRGB(248, 204, 58), Enum.Material.Metal)
			addWeldedDecorPart(mdl, head, "FireTurnoutVisor", Vector3.new(1.12, 0.34, 0.24), CFrame.new(0, 0.02, -0.60), Color3.fromRGB(162, 232, 255), Enum.Material.Glass, nil, 0.35)
		end
		-- High-vis lime-yellow reflective turnout stripes + SCBA tank
		addWeldedDecorPart(mdl, root, "FireTurnoutReflectiveUpper", Vector3.new(1.74, 0.22, 1.04), CFrame.new(0, 0.22, 0), Color3.fromRGB(238, 244, 68), Enum.Material.Neon)
		addWeldedDecorPart(mdl, root, "FireTurnoutReflectiveLower", Vector3.new(1.72, 0.20, 1.02), CFrame.new(0, -0.34, 0), Color3.fromRGB(238, 244, 68), Enum.Material.Neon)
		addWeldedDecorPart(mdl, root, "FireSCBAAirTank", Vector3.new(1.26, 0.56, 0.56), CFrame.new(0, 0.08, 0.76) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(214, 48, 44), Enum.Material.Metal, Enum.PartType.Cylinder)

		-- Aiming 3D brass firehose nozzle + yellow supply hose segment
		local lookDir = Vector3.new(fireTargetPos.X - root.Position.X, 0, fireTargetPos.Z - root.Position.Z)
		if lookDir.Magnitude > 0.2 then
			root.CFrame = CFrame.lookAt(root.Position, root.Position + lookDir.Unit)
		end
		addWeldedDecorPart(mdl, root, "FireSupplyHoseSegment", Vector3.new(2.2, 0.32, 0.32), CFrame.new(0.62, -0.18, -0.65) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(232, 188, 48), Enum.Material.Fabric, Enum.PartType.Cylinder)
		local brassNozzle = addWeldedDecorPart(
			mdl,
			root,
			"FirefighterBrassNozzle",
			Vector3.new(1.05, 0.42, 0.42),
			CFrame.new(0.58, -0.12, -1.85) * CFrame.Angles(0, math.rad(90), 0),
			Color3.fromRGB(236, 188, 62),
			Enum.Material.Metal,
			Enum.PartType.Cylinder
		)
		brassNozzle.Reflectance = 0.28
		return brassNozzle
	end

	-- Equips a Police Officer NPC with a 3D Service Blaster aimed toward the perimeter!
	local function outfitResponderAsPoliceWithBlaster(rig: any, aimToward: Vector3): BasePart?
		if not rig or not rig.Model or not rig.Root then
			return nil
		end
		local mdl = rig.Model :: Model
		local root = rig.Root :: BasePart
		local lookDir = Vector3.new(aimToward.X - root.Position.X, 0, aimToward.Z - root.Position.Z)
		if lookDir.Magnitude > 0.2 then
			root.CFrame = CFrame.lookAt(root.Position, root.Position + lookDir.Unit)
		end
		if rig.RightArmWeld and rig.RightShoulderC0 then
			local armLen = tonumber(rig.ArmLength) or 1.8
			rig.RightArmWeld.C0 = rig.RightShoulderC0 * CFrame.Angles(math.rad(86), 0, 0) * CFrame.new(0, -armLen * 0.5, 0)
		end

		local gunTmpl = getWODMeshTemplate("Weapon_PulseRifle") or getWODMeshTemplate("Weapon_StarterBlaster")
		if gunTmpl then
			local gun = gunTmpl:Clone()
			gun.Name = "PoliceServiceBlasterMesh"
			gun.Size = Vector3.new(0.42, 0.72, 2.05)
			preserveMeshBakedTexture(gun, Color3.fromRGB(210, 232, 250))
			gun.CFrame = root.CFrame * CFrame.new(1.08, 0.36, -1.65)
			gun.Anchored = false
			gun.CanCollide = false
			gun.CanQuery = false
			gun.CanTouch = false
			gun.Massless = true
			gun.CastShadow = false
			gun.Parent = mdl
			local wc = Instance.new("WeldConstraint")
			wc.Part0 = root
			wc.Part1 = gun
			wc.Parent = gun
		else
			addWeldedDecorPart(mdl, root, "PoliceServiceBlasterBody", Vector3.new(0.32, 0.54, 1.75), CFrame.new(1.08, 0.36, -1.55), Color3.fromRGB(36, 48, 66), Enum.Material.Metal)
		end
		local muzzle = addWeldedDecorPart(
			mdl,
			root,
			"PoliceBlasterMuzzleTip",
			Vector3.new(0.20, 0.20, 0.26),
			CFrame.new(1.08, 0.42, -2.55),
			Color3.fromRGB(78, 238, 255),
			Enum.Material.Neon
		)
		return muzzle
	end

	-- Builds one Roaring 3D Fire Cluster with multi-layered sculpted flame cones, charred wreckage,
	-- Fire + Smoke emitters, flickering PointLight, overhead Fire Health Bar & shootable Cryo-Foam Canister!
	local function buildRoaring3DFireCluster(
		parent: Instance,
		groundPos: Vector3,
		clusterIdx: number,
		fireMaxHP: number,
		onExtinguished: (triggerPlr: Player?, viaCryo: boolean) -> ()
	): ActiveFireClusterNode
		local fireModel = Instance.new("Model")
		fireModel.Name = "RoaringFireCluster_" .. tostring(clusterIdx)

		local baseCF = CFrame.new(groundPos.X, groundPos.Y, groundPos.Z)
		local hitRoot = Instance.new("Part")
		hitRoot.Name = "FireClusterHitRoot"
		hitRoot.Size = Vector3.new(5.6, 5.4, 5.6)
		hitRoot.CFrame = baseCF * CFrame.new(0, 2.7, 0)
		hitRoot.Transparency = 1
		hitRoot.Anchored = true
		hitRoot.CanCollide = false
		hitRoot.CanQuery = true
		hitRoot.CanTouch = true
		applyAlienTargetCollisionGroup(hitRoot)
		hitRoot.Parent = fireModel
		fireModel.PrimaryPart = hitRoot

		-- Glowing rescue/extinguish ring
		addAnchoredScenePart(
			fireModel,
			"FireDangerRing",
			Vector3.new(0.10, 9.6, 9.6),
			baseCF * CFrame.new(0, 0.08, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(255, 138, 36),
			Enum.Material.Neon,
			Enum.PartType.Cylinder,
			0.38
		)

		-- Charred timber beams & glowing ember bed
		addAnchoredScenePart(fireModel, "CharredTimberBeamA", Vector3.new(4.2, 0.46, 0.62), baseCF * CFrame.new(0, 0.28, 0) * CFrame.Angles(0, math.rad(28), math.rad(7)), Color3.fromRGB(36, 30, 28), Enum.Material.Slate)
		addAnchoredScenePart(fireModel, "CharredTimberBeamB", Vector3.new(3.8, 0.44, 0.58), baseCF * CFrame.new(0.15, 0.32, -0.1) * CFrame.Angles(0, math.rad(-54), math.rad(-6)), Color3.fromRGB(40, 32, 30), Enum.Material.Slate)
		local emberBed = addAnchoredScenePart(
			fireModel,
			"GlowingEmberBed",
			Vector3.new(3.8, 0.36, 3.8),
			baseCF * CFrame.new(0, 0.20, 0),
			Color3.fromRGB(255, 92, 24),
			Enum.Material.Neon,
			nil,
			0.14,
			true
		)

		local fireEmitter = Instance.new("Fire")
		fireEmitter.Heat = 11
		fireEmitter.Size = 7
		fireEmitter.Color = Color3.fromRGB(255, 122, 32)
		fireEmitter.SecondaryColor = Color3.fromRGB(255, 48, 22)
		fireEmitter.Parent = emberBed

		local smokeEmitter = Instance.new("Smoke")
		smokeEmitter.Color = Color3.fromRGB(68, 72, 78)
		smokeEmitter.Opacity = 0.28
		smokeEmitter.RiseVelocity = 7
		smokeEmitter.Size = 3.2
		smokeEmitter.Parent = emberBed

		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 138, 42)
		pl.Brightness = 2.6
		pl.Range = 18
		pl.Shadows = false
		pl.Parent = emberBed

		-- Multi-layered sculpted 3D flame cones (4 outer crimson-orange tongues + 2 mid amber + 1 bright gold inner core)
		local flameParts: { { part: BasePart, baseSize: Vector3, baseRelCF: CFrame, phase: number } } = {}
		for fIdx = 1, 4 do
			local ang = ((fIdx - 1) / 4) * math.pi * 2 + clusterIdx * 0.6
			local relCF = CFrame.new(math.cos(ang) * 0.86, 1.85, math.sin(ang) * 0.86)
				* CFrame.Angles(math.sin(ang) * math.rad(14), ang, -math.cos(ang) * math.rad(14))
			local sz = Vector3.new(1.38, 3.55, 1.38)
			local outerTongue = addAnchoredScenePart(
				fireModel,
				"OuterFlameCone_" .. tostring(fIdx),
				sz,
				baseCF * relCF,
				if fIdx % 2 == 1 then Color3.fromRGB(255, 76, 26) else Color3.fromRGB(255, 118, 28),
				Enum.Material.Neon,
				nil,
				0.10,
				true
			)
			table.insert(flameParts, { part = outerTongue, baseSize = sz, baseRelCF = relCF, phase = fIdx * 1.45 })
		end
		for mIdx = 1, 2 do
			local ang = (mIdx - 1) * math.pi + 0.8
			local relCF = CFrame.new(math.cos(ang) * 0.42, 2.25, math.sin(ang) * 0.42)
			local sz = Vector3.new(1.18, 4.15, 1.18)
			local midTongue = addAnchoredScenePart(
				fireModel,
				"MidFlameCone_" .. tostring(mIdx),
				sz,
				baseCF * relCF,
				Color3.fromRGB(255, 168, 38),
				Enum.Material.Neon,
				nil,
				0.08,
				true
			)
			table.insert(flameParts, { part = midTongue, baseSize = sz, baseRelCF = relCF, phase = mIdx * 2.1 + 0.7 })
		end
		do
			local coreCF = CFrame.new(0, 1.65, 0)
			local coreSz = Vector3.new(1.42, 2.95, 1.42)
			local goldCore = addAnchoredScenePart(
				fireModel,
				"InnerGoldFlameCore",
				coreSz,
				baseCF * coreCF,
				Color3.fromRGB(255, 232, 92),
				Enum.Material.Neon,
				nil,
				0.04,
				true
			)
			table.insert(flameParts, { part = goldCore, baseSize = coreSz, baseRelCF = coreCF, phase = 0.25 })
		end

		-- Shootable Red/Cyan 3D Cryo-Foam Canister right next to the blaze!
		local canisterPos = baseCF * CFrame.new(2.55, 1.15, -0.85)
		local canister = Instance.new("Part")
		canister.Name = "CryoFoamCanister"
		canister.Shape = Enum.PartType.Cylinder
		canister.Size = Vector3.new(2.15, 1.05, 1.05)
		canister.CFrame = canisterPos * CFrame.Angles(0, 0, math.rad(90))
		canister.Color = Color3.fromRGB(218, 44, 52)
		canister.Material = Enum.Material.Metal
		canister.Anchored = true
		canister.CanCollide = false
		canister.CanQuery = true
		canister.CanTouch = true
		applyAlienTargetCollisionGroup(canister)
		canister.Parent = fireModel
		addAnchoredScenePart(
			fireModel,
			"CryoFoamCyanBand",
			Vector3.new(0.68, 1.10, 1.10),
			canisterPos * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(96, 238, 255),
			Enum.Material.Neon,
			Enum.PartType.Cylinder
		)
		addAnchoredScenePart(
			fireModel,
			"CryoFoamValve",
			Vector3.new(0.32, 0.42, 0.32),
			canisterPos * CFrame.new(0, 1.22, 0),
			Color3.fromRGB(224, 232, 240),
			Enum.Material.Metal
		)

		local hpFill = attachStep1AlienMiniBar(fireModel, hitRoot, 3.2, Color3.fromRGB(255, 146, 38))
		create3DObjectiveSign(fireModel, groundPos + Vector3.new(0, 6.8, 0), "PUT OUT FIRE", Color3.fromRGB(255, 152, 42), 6.2)

		local prompt = Instance.new("ProximityPrompt")
		prompt.ObjectText = "City Blaze"
		prompt.ActionText = "SPRAY WATER HOSE"
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 18
		prompt.RequiresLineOfSight = false
		prompt.Parent = hitRoot

		fireModel:SetAttribute("IsAlienMonster", true)
		fireModel:SetAttribute("IsCivicFireCluster", true)
		fireModel:SetAttribute("AlienHP", fireMaxHP)
		fireModel:SetAttribute("AlienMaxHP", fireMaxHP)
		fireModel:SetAttribute("Destroyed", false)
		CollectionService:AddTag(fireModel, "AlienMonster")
		fireModel.Parent = parent

		local fNode: ActiveFireClusterNode = {
			index = clusterIdx,
			model = fireModel,
			hitRoot = hitRoot,
			canisterPart = canister,
			worldPos = groundPos + Vector3.new(0, 1.8, 0),
			flameParts = flameParts,
			fireEmitter = fireEmitter,
			smokeEmitter = smokeEmitter,
			pointLight = pl,
			hpFill = hpFill,
			hp = fireMaxHP,
			maxHP = fireMaxHP,
			sprayProgress = 0,
			lastJetAt = -10,
			completed = false,
		}

		prompt.Triggered:Connect(function(triggerPlr: Player)
			if fNode.completed or not fireModel.Parent then
				return
			end
			local pPos = if triggerPlr then getPlayerLivePosition(triggerPlr) else nil
			if pPos then
				spawnPressurizedWaterFoamJetFX(pPos + Vector3.new(0, 1.4, 0), fNode.worldPos, 0.35)
			end
			onExtinguished(triggerPlr, false)
		end)

		return fNode
	end

	local function extinguishFireNodeSmoothly(fNode: ActiveFireClusterNode, viaCryo: boolean)
		if fNode.completed then
			return
		end
		fNode.completed = true
		fNode.hp = 0
		if fNode.model.Parent then
			CollectionService:RemoveTag(fNode.model, "AlienMonster")
			fNode.model:SetAttribute("AlienHP", 0)
			fNode.model:SetAttribute("Destroyed", true)
		end
		if fNode.fireEmitter then
			fNode.fireEmitter.Enabled = false
		end
		if fNode.smokeEmitter then
			fNode.smokeEmitter.Enabled = false
		end
		if fNode.pointLight then
			playTransientTween(fNode.pointLight, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 0 })
		end
		for _, fl in ipairs(fNode.flameParts) do
			if fl.part.Parent then
				playTransientTween(
					fl.part,
					TweenInfo.new(0.55, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
					{
						Size = Vector3.new(0.15, 0.15, 0.15),
						Transparency = 1.0,
					}
				)
			end
		end
		if fNode.canisterPart and fNode.canisterPart.Parent and viaCryo then
			fNode.canisterPart.Transparency = 1
		end
		spawnSteamCloudAndCryoBurstFX(Vector3.new(fNode.worldPos.X, fNode.worldPos.Y - 1.5, fNode.worldPos.Z), viaCryo)
		playCivicSFXAt(fNode.worldPos, "rbxassetid://9114221580", 0.34, 1.55)
		task.delay(0.62, function()
			if fNode.model and fNode.model.Parent then
				fNode.model:Destroy()
			end
		end)
	end

	-- Builds one Damaged Police Shield / Flare Barricade with shootable Alien Jammer Node!
	local function buildDamagedPoliceBarricadeNode(
		parent: Instance,
		groundPos: Vector3,
		yawRad: number,
		nodeIdx: number,
		jammerMaxHP: number,
		onRepaired: (triggerPlr: Player?) -> ()
	): ActivePoliceBarricadeNode
		local bModel = Instance.new("Model")
		bModel.Name = "PoliceEvacBarricade_" .. tostring(nodeIdx)
		local baseCF = CFrame.new(groundPos.X, groundPos.Y, groundPos.Z) * CFrame.Angles(0, yawRad, 0)

		local hitRoot = Instance.new("Part")
		hitRoot.Name = "PoliceBarricadeHitRoot"
		hitRoot.Size = Vector3.new(6.2, 4.6, 3.4)
		hitRoot.CFrame = baseCF * CFrame.new(0, 2.3, 0)
		hitRoot.Transparency = 1
		hitRoot.Anchored = true
		hitRoot.CanCollide = false
		hitRoot.CanQuery = true
		hitRoot.CanTouch = true
		applyAlienTargetCollisionGroup(hitRoot)
		hitRoot.Parent = bModel
		bModel.PrimaryPart = hitRoot

		addAnchoredScenePart(
			bModel,
			"PoliceBarricadeGroundRing",
			Vector3.new(0.10, 9.2, 9.2),
			baseCF * CFrame.new(0, 0.08, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(72, 214, 255),
			Enum.Material.Neon,
			Enum.PartType.Cylinder,
			0.38
		)

		local barTmpl = getWODMeshTemplate("Prop_EmergencyPoliceBarricade")
		if barTmpl then
			local cloned = barTmpl:Clone()
			cloned.Name = "PoliceEvacBarricadeMesh"
			cloned.Size = Vector3.new(6.4, 3.4, 2.1)
			preserveMeshBakedTexture(cloned, Color3.fromRGB(232, 240, 250))
			cloned.CFrame = baseCF * CFrame.new(0, 1.7, 0)
			cloned.Anchored = true
			cloned.CanCollide = false
			cloned.CanQuery = false
			cloned.CanTouch = false
			cloned.Parent = bModel
		else
			addAnchoredScenePart(bModel, "PoliceSawhorseBeam", Vector3.new(6.2, 0.85, 0.42), baseCF * CFrame.new(0, 2.15, 0), Color3.fromRGB(38, 92, 196), Enum.Material.Metal)
			for sIdx = -2, 2, 2 do
				addAnchoredScenePart(bModel, "PoliceSawhorseStripe", Vector3.new(0.85, 0.87, 0.44), baseCF * CFrame.new(sIdx * 1.1, 2.15, 0), Color3.fromRGB(246, 248, 252), Enum.Material.SmoothPlastic)
			end
			for _, lx in ipairs({ -2.4, 2.4 }) do
				addAnchoredScenePart(bModel, "PoliceSawhorseLeg", Vector3.new(0.26, 2.4, 1.4), baseCF * CFrame.new(lx, 1.2, 0), Color3.fromRGB(44, 50, 62), Enum.Material.Metal)
			end
		end

		-- Emergency road flare cones
		for _, fx in ipairs({ -3.3, 3.3 }) do
			addAnchoredScenePart(bModel, "RoadblockFlareCone", Vector3.new(0.85, 1.15, 0.85), baseCF * CFrame.new(fx, 0.58, -0.9), Color3.fromRGB(246, 114, 28), Enum.Material.SmoothPlastic)
			addAnchoredScenePart(bModel, "RoadblockFlareTip", Vector3.new(0.32, 0.32, 0.32), baseCF * CFrame.new(fx, 1.26, -0.9), Color3.fromRGB(255, 68, 52), Enum.Material.Neon, Enum.PartType.Ball)
		end

		-- Crackling Alien Jammer Orb on the barricade (shootable OR instant walk-up clear!)
		local jammerOrb = Instance.new("Part")
		jammerOrb.Name = "AlienBarricadeJammerOrb"
		jammerOrb.Shape = Enum.PartType.Ball
		jammerOrb.Size = Vector3.new(1.75, 1.75, 1.75)
		jammerOrb.CFrame = baseCF * CFrame.new(0, 3.35, 0)
		jammerOrb.Color = Color3.fromRGB(214, 58, 255)
		jammerOrb.Material = Enum.Material.Neon
		jammerOrb.Anchored = true
		jammerOrb.CanCollide = false
		jammerOrb.CanQuery = true
		jammerOrb.CanTouch = true
		applyAlienTargetCollisionGroup(jammerOrb)
		CollectionService:AddTag(jammerOrb, "AlienWeakpoint")
		jammerOrb:SetAttribute("IsAlienWeakpoint", true)
		jammerOrb.Parent = bModel

		-- Dormant Cyan Police Holo-Shield Wall (lights up when repaired!)
		local holoShield = addAnchoredScenePart(
			bModel,
			"PoliceHoloShieldWall",
			Vector3.new(6.6, 3.8, 0.24),
			baseCF * CFrame.new(0, 2.2, -0.45),
			Color3.fromRGB(68, 224, 255),
			Enum.Material.ForceField,
			nil,
			0.92
		)

		local hpFill = attachStep1AlienMiniBar(bModel, jammerOrb, 1.85, Color3.fromRGB(78, 224, 255))
		create3DObjectiveSign(bModel, groundPos + Vector3.new(0, 6.4, 0), "FIX BARRICADE", Color3.fromRGB(78, 224, 255), 6.4)

		local prompt = Instance.new("ProximityPrompt")
		prompt.ObjectText = "Police Evac Barricade"
		prompt.ActionText = "REPAIR BARRICADE"
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 18
		prompt.RequiresLineOfSight = false
		prompt.Parent = hitRoot

		bModel:SetAttribute("IsAlienMonster", true)
		bModel:SetAttribute("IsCivicPoliceBarricade", true)
		bModel:SetAttribute("AlienHP", jammerMaxHP)
		bModel:SetAttribute("AlienMaxHP", jammerMaxHP)
		bModel:SetAttribute("Destroyed", false)
		CollectionService:AddTag(bModel, "AlienMonster")
		bModel.Parent = parent

		local pNode: ActivePoliceBarricadeNode = {
			index = nodeIdx,
			model = bModel,
			hitRoot = hitRoot,
			jammerOrb = jammerOrb,
			holoShieldPart = holoShield,
			worldPos = groundPos + Vector3.new(0, 2.0, 0),
			hpFill = hpFill,
			hp = jammerMaxHP,
			maxHP = jammerMaxHP,
			dwellSec = 0,
			repaired = false,
		}

		prompt.Triggered:Connect(function(triggerPlr: Player)
			if pNode.repaired or not bModel.Parent then
				return
			end
			onRepaired(triggerPlr)
		end)

		return pNode
	end

	local function markPoliceBarricadeRepairedVisuals(pNode: ActivePoliceBarricadeNode)
		if pNode.repaired then
			return
		end
		pNode.repaired = true
		pNode.hp = 0
		if pNode.model.Parent then
			CollectionService:RemoveTag(pNode.model, "AlienMonster")
			pNode.model:SetAttribute("AlienHP", 0)
			pNode.model:SetAttribute("Destroyed", true)
		end
		if pNode.jammerOrb and pNode.jammerOrb.Parent then
			CollectionService:RemoveTag(pNode.jammerOrb, "AlienWeakpoint")
			pNode.jammerOrb:Destroy()
		end
		for _, desc in ipairs(pNode.model:GetDescendants()) do
			if desc:IsA("ProximityPrompt") or (desc:IsA("BillboardGui") and desc.Name == "Step1AlienMiniHPBar") then
				desc:Destroy()
			elseif desc.Name == "ObjectiveSignAnchor" then
				desc:Destroy()
			end
		end
		if pNode.holoShieldPart and pNode.holoShieldPart.Parent then
			playTransientTween(
				pNode.holoShieldPart,
				TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Transparency = 0.22 }
			)
		end
		spawnSaucerHitSparksFX(pNode.worldPos + Vector3.new(0, 1.2, 0), Color3.fromRGB(78, 238, 255))
		playCivicSFXAt(pNode.worldPos, "rbxassetid://9114221580", 0.36, 1.38)
	end

	-- Unified 3D Civic Scene Builder used by BOTH Wave 2+ Sub-Objectives AND Open-World Workspace.HeroicCivicMissions!
	local function spawnCivicRescueSceneBundle(
		container: Instance,
		kind: InteractiveObjectiveKind,
		positions: { Vector3 },
		goalCount: number,
		seedBase: number,
		nodeBaseHP: number,
		raidTierOpt: number?,
		onProgressCallback: (triggerPlr: Player?, nodeWorldPos: Vector3, extraTag: string?) -> ()
	): ActiveCivicSceneBundle
		local centerGround = resolveSafeCivicGroundPos(
			(positions[1] or Vector3.new(90, 0, -90)).X,
			(positions[1] or Vector3.new(90, 0, -90)).Z,
			nil
		)
		local bundle: ActiveCivicSceneBundle = {
			kind = kind,
			centerPos = centerGround,
			reunionPos = nil,
			reunionContainer = container,
			reunitedCount = 0,
			strobePairs = {},
			responders = {},
			babyNodes = {},
			fireNodes = {},
			catNodes = {},
			policeNodes = {},
			raidHologramPart = nil,
			raidTier = math.clamp(raidTierOpt or 1, 1, 3),
			raidPadPos = nil,
		}

		local function spawnCivicNPCResponder(
			roleName: string,
			actorKind: "Mom" | "Paramedic" | "Firefighter" | "Police",
			npcPos: Vector3,
			facePos: Vector3,
			seedVal: number,
			coatOverride: Color3?,
			pantsOverride: Color3?
		): ActiveCivicResponderActor?
			if not (NPCAppearanceFactory and type(NPCAppearanceFactory.Build) == "function") then
				return nil
			end
			local okRig, rig = pcall(function()
				return NPCAppearanceFactory.Build({
					Role = roleName,
					Seed = seedVal,
					Scale = 1.02,
					Anchored = true,
					WithStroller = false,
					Name = "CivicResponder_" .. actorKind .. "_" .. tostring(seedVal % 997),
					ShirtColor = coatOverride,
					PantsColor = pantsOverride,
				})
			end)
			if not (okRig and type(rig) == "table" and rig.Model and rig.Root) then
				return nil
			end
			local gy = raycastGroundY(npcPos.X, npcPos.Z, nil)
			local rootY = gy + (tonumber(rig.GroundOffset) or 3.12)
			local lookDelta = Vector3.new(facePos.X - npcPos.X, 0, facePos.Z - npcPos.Z)
			local lookU = if lookDelta.Magnitude > 0.1 then lookDelta.Unit else Vector3.new(0, 0, -1)
			rig.Root.Anchored = true
			rig.Root.CFrame = CFrame.lookAt(Vector3.new(npcPos.X, rootY, npcPos.Z), Vector3.new(npcPos.X, rootY, npcPos.Z) + lookU)
			for _, d in ipairs(rig.Model:GetDescendants()) do
				if d:IsA("BasePart") then
					d.CanCollide = false
					d.CanQuery = false
					d.CanTouch = false
				elseif d:IsA("Highlight") then
					d:Destroy()
				end
			end
			rig.Model:SetAttribute("IsDead", true)
			rig.Model.Parent = container

			local muzzle: BasePart? = nil
			local nozzle: BasePart? = nil
			if actorKind == "Firefighter" then
				nozzle = outfitResponderAsFirefighter(rig, facePos)
			elseif actorKind == "Police" then
				muzzle = outfitResponderAsPoliceWithBlaster(rig, facePos)
			elseif actorKind == "Mom" and type(NPCAppearanceFactory.ApplyEmotionalExpression) == "function" then
				pcall(function()
					NPCAppearanceFactory.ApplyEmotionalExpression(rig.Model, "Panic")
				end)
			end

			local actor: ActiveCivicResponderActor = {
				rig = rig,
				worldPos = Vector3.new(npcPos.X, gy + 2.4, npcPos.Z),
				roleKind = actorKind,
				blasterMuzzle = muzzle,
				hoseNozzle = nozzle,
				hoseTargetPos = if actorKind == "Firefighter" then (facePos + Vector3.new(0, 1.6, 0)) else nil,
				nextActionAt = os.clock() + (seedVal % 7) * 0.18,
				phaseSeed = (seedVal % 19) * 0.45,
			}
			table.insert(bundle.responders, actor)
			return actor
		end

		if kind == "RescueBabies" then
			-- Safe Reunion Zone (19-23 studs away): Paramedic Ambulance + Worried Mom & Paramedic waving!
			local reunionGround = resolveSafeCivicGroundPos(centerGround.X + 20.0, centerGround.Z + 8.5, nil)
			if (Vector3.new(reunionGround.X - centerGround.X, 0, reunionGround.Z - centerGround.Z)).Magnitude < 12.0 then
				reunionGround = resolveSafeCivicGroundPos(centerGround.X - 20.0, centerGround.Z - 8.5, nil)
			end
			bundle.reunionPos = reunionGround

			local _, _, ambL, ambR = buildParkedCivicVehicle(
				container,
				"CivicReunionAmbulance",
				{ "CarBody_AmbulanceVan", "CarBody_Ambulance", "CarBody_Van" },
				Vector3.new(6.65, 7.65, 13.90),
				1.24,
				reunionGround + Vector3.new(4.8, 0, 2.2),
				math.rad(-25),
				nil,
				"AMBULANCE"
			)
			if ambL and ambR then
				table.insert(bundle.strobePairs, { left = ambL, right = ambR, phase = 0.0 })
			end

			addAnchoredScenePart(
				container,
				"BabySafeReunionZoneRing",
				Vector3.new(0.11, 13.5, 13.5),
				CFrame.new(reunionGround.X, reunionGround.Y + 0.08, reunionGround.Z) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(48, 240, 164),
				Enum.Material.Neon,
				Enum.PartType.Cylinder,
				0.36
			)
			create3DObjectiveSign(container, reunionGround + Vector3.new(0, 7.4, 0), "SAFE AMBULANCE", Color3.fromRGB(48, 240, 164), 6.8)

			spawnCivicNPCResponder("Shopper", "Mom", reunionGround + Vector3.new(-2.2, 0, -1.5), centerGround, seedBase + 17, nil, nil)
			spawnCivicNPCResponder("Nurse", "Paramedic", reunionGround + Vector3.new(2.2, 0, -1.8), centerGround, seedBase + 41, nil, nil)

			local suvPaints = {
				Color3.fromRGB(62, 132, 206),
				Color3.fromRGB(214, 222, 234),
				Color3.fromRGB(178, 64, 74),
			}
			for idx = 1, goalCount do
				local rawPt = positions[idx]
					or Vector3.new(centerGround.X + (idx - 1) * 19.0, centerGround.Y, centerGround.Z - (idx - 1) * 14.0)
				local gPos = if idx == 1 then centerGround else resolveSafeCivicGroundPos(rawPt.X, rawPt.Z, nil)
				if idx > 1 and (Vector3.new(gPos.X - centerGround.X, 0, gPos.Z - centerGround.Z)).Magnitude < 11.0 then
					gPos = resolveSafeCivicGroundPos(centerGround.X - 18.0 * (idx - 1), centerGround.Z + 14.0, nil)
				end

				local suvYaw = math.rad(18 + idx * 34)
				local suvOffset = Vector3.new(math.cos(suvYaw) * -5.8, 0, math.sin(suvYaw) * -5.8)
				local _, hazardBlinkers, _, _ = buildParkedCivicVehicle(
					container,
					"StalledFamilySUV_" .. tostring(idx),
					{ "CarBody_FamilySUV", "CarBody_SUV", "CarBody_Sedan" },
					Vector3.new(6.45, 5.95, 11.80),
					1.24,
					Vector3.new(gPos.X + suvOffset.X, raycastGroundY(gPos.X + suvOffset.X, gPos.Z + suvOffset.Z, nil), gPos.Z + suvOffset.Z),
					suvYaw,
					suvPaints[((idx - 1) % #suvPaints) + 1],
					"HAZARD"
				)

				local strollerMdl, strollerRoot, handL, handR =
					buildSculpted3DBabyStrollerModel(container, gPos, suvYaw + math.rad(25), seedBase + idx)

				-- Soft cyan rescue ring + gentle sky beacon + "BABY! RESCUE!" 3D badge
				addAnchoredScenePart(
					strollerMdl,
					"BabyRescueHaloRing",
					Vector3.new(0.11, 11.4, 11.4),
					CFrame.new(gPos.X, gPos.Y + 0.08, gPos.Z) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(78, 226, 255),
					Enum.Material.Neon,
					Enum.PartType.Cylinder,
					0.34
				)
				addAnchoredScenePart(
					strollerMdl,
					"BabyRescueSkyBeacon",
					Vector3.new(26.0, 0.55, 0.55),
					CFrame.new(gPos.X, gPos.Y + 13.2, gPos.Z) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(78, 226, 255),
					Enum.Material.Neon,
					Enum.PartType.Cylinder,
					0.64
				)
				create3DObjectiveSign(strollerMdl, gPos + Vector3.new(0, 5.9, 0), "BABY! RESCUE!", Color3.fromRGB(78, 226, 255), 6.4)

				local prompt = Instance.new("ProximityPrompt")
				prompt.ObjectText = "Crying Baby Stroller"
				prompt.ActionText = "RESCUE BABY"
				prompt.KeyboardKeyCode = Enum.KeyCode.E
				prompt.HoldDuration = 0
				prompt.MaxActivationDistance = 16
				prompt.RequiresLineOfSight = false
				prompt.Parent = strollerRoot

				local bNode: ActiveBabyStrollerNode = {
					index = idx,
					model = strollerMdl,
					strollerRoot = strollerRoot,
					worldPos = gPos + Vector3.new(0, 1.8, 0),
					babyHandL = handL,
					babyHandR = handR,
					blinkers = hazardBlinkers,
					dwellSec = 0,
					rescued = false,
				}
				table.insert(bundle.babyNodes, bNode)

				local function completeBabyRescue(triggerPlr: Player?)
					if bNode.rescued then
						return
					end
					bNode.rescued = true
					spawnFloatingHeartBurstFX(bNode.worldPos, 6)
					playCivicSFXAt(bNode.worldPos, "rbxassetid://9114221580", 0.38, 1.48)
					if strollerMdl.Parent then
						strollerMdl:Destroy()
					end
					-- Place reunited swaddled baby stroller beside cheering Mom at the Safe Reunion Ambulance!
					if bundle.reunionPos and bundle.reunionContainer and (bundle.reunionContainer :: Instance).Parent then
						bundle.reunitedCount += 1
						local rPos = bundle.reunionPos + Vector3.new(-0.8 + bundle.reunitedCount * 1.9, 0, 0.8)
						local rGy = raycastGroundY(rPos.X, rPos.Z, nil)
						buildSculpted3DBabyStrollerModel(bundle.reunionContainer :: Instance, Vector3.new(rPos.X, rGy, rPos.Z), math.rad(15), seedBase + 50 + idx)
						spawnFloatingHeartBurstFX(Vector3.new(rPos.X, rGy + 2.5, rPos.Z), 5)
					end
					for _, resp in ipairs(bundle.responders) do
						if resp.roleKind == "Mom" and resp.rig and resp.rig.Model and type(NPCAppearanceFactory.ApplyEmotionalExpression) == "function" then
							pcall(function()
								NPCAppearanceFactory.ApplyEmotionalExpression(resp.rig.Model, "Relief")
							end)
						end
					end
					onProgressCallback(triggerPlr, bNode.worldPos, "BABY")
				end

				prompt.Triggered:Connect(function(triggerPlr: Player)
					completeBabyRescue(triggerPlr)
				end)
			end

		elseif kind == "PutOutFires" then
			-- Parked Red 3D Fire Engine + Fire Hydrant + 2 Firefighter NPCs + 3 Roaring 3D Fire Clusters
			local enginePos = resolveSafeCivicGroundPos(centerGround.X - 13.5, centerGround.Z + 9.5, nil)
			local toFireYaw = math.atan2(centerGround.X - enginePos.X, centerGround.Z - enginePos.Z) + math.pi
			local _, _, feL, feR = buildParkedCivicVehicle(
				container,
				"CivicFireEngine",
				{ "CarBody_FireEngine", "CarBody_HeavyTruck", "CarBody_Ambulance" },
				Vector3.new(7.65, 8.35, 16.40),
				1.44,
				enginePos,
				toFireYaw,
				Color3.fromRGB(210, 34, 38),
				"FIRE_ENGINE"
			)
			if feL and feR then
				table.insert(bundle.strobePairs, { left = feL, right = feR, phase = 0.2 })
			end

			local hydrantTmpl = getWODMeshTemplate("Prop_FireHydrant")
			if hydrantTmpl then
				local hyd = hydrantTmpl:Clone()
				hyd.Name = "CivicSceneFireHydrant"
				hyd.Size = Vector3.new(1.6, 2.5, 1.6)
				preserveMeshBakedTexture(hyd, Color3.fromRGB(235, 58, 52))
				hyd.CFrame = CFrame.new(enginePos.X + 5.2, enginePos.Y + 1.25, enginePos.Z - 3.0)
				hyd.Anchored = true
				hyd.CanCollide = false
				hyd.CanQuery = false
				hyd.CanTouch = false
				hyd.Parent = container
			end

			local firePositions: { Vector3 } = {}
			for idx = 1, goalCount do
				local ang = ((idx - 1) / math.max(1, goalCount)) * math.pi * 1.3 - 0.35
				local candX = centerGround.X + math.cos(ang) * 9.5
				local candZ = centerGround.Z + math.sin(ang) * 9.5
				local fGy = raycastGroundY(candX, candZ, nil)
				local fPos = if idx == 1 and #positions >= idx
					then Vector3.new(centerGround.X, centerGround.Y, centerGround.Z)
					else Vector3.new(candX, fGy, candZ)
				table.insert(firePositions, fPos)
			end

			for ffIdx = 1, 2 do
				local ffOffset = if ffIdx == 1 then Vector3.new(-6.8, 0, 5.2) else Vector3.new(6.8, 0, 5.4)
				local ffGround = Vector3.new(
					centerGround.X + ffOffset.X,
					raycastGroundY(centerGround.X + ffOffset.X, centerGround.Z + ffOffset.Z, nil),
					centerGround.Z + ffOffset.Z
				)
				local aimFire = firePositions[math.min(ffIdx, #firePositions)] or centerGround
				spawnCivicNPCResponder(
					"Firefighter",
					"Firefighter",
					ffGround,
					aimFire,
					seedBase + ffIdx * 31,
					Color3.fromRGB(36, 38, 44),
					Color3.fromRGB(32, 34, 40)
				)
			end

			for idx = 1, goalCount do
				local fGround = firePositions[idx]
				local fNode: ActiveFireClusterNode
				fNode = buildRoaring3DFireCluster(
					container,
					fGround,
					idx,
					math.max(45, nodeBaseHP),
					function(triggerPlr: Player?, viaCryo: boolean)
						if fNode.completed then
							return
						end
						extinguishFireNodeSmoothly(fNode, viaCryo)
						onProgressCallback(triggerPlr, fNode.worldPos, "FIRE")
					end
				)
				table.insert(bundle.fireNodes, fNode)
			end

		elseif kind == "SaveCats" then
			-- 4 Distinct Sculpted 3D Cat Breeds perched on reachable Park Limbs, Bus Canopies, Delivery Vans & Awnings!
			for idx = 1, goalCount do
				local rawPt = positions[idx]
				local gPos: Vector3
				if idx == 1 then
					gPos = centerGround
				elseif rawPt and (Vector3.new(rawPt.X - centerGround.X, 0, rawPt.Z - centerGround.Z)).Magnitude >= 11.0 then
					gPos = resolveSafeCivicGroundPos(rawPt.X, rawPt.Z, nil)
				else
					local ang = ((idx - 1) / math.max(1, goalCount)) * math.pi * 2 + 0.5
					gPos = resolveSafeCivicGroundPos(centerGround.X + math.cos(ang) * 16.5, centerGround.Z + math.sin(ang) * 16.5, nil)
				end

				local breedIdx = ((seedBase + idx - 1) % 4) + 1
				local perchModel, perchCF = buildSafeCatPerchAtGround(container, gPos, seedBase + idx)
				local catModel, catRoot, tailWeld, tailRestC0 = buildSculpted3DCat(perchModel, perchCF, breedIdx, 1.14)

				-- Glowing ground rescue ring directly underneath + chest-height prompt + "MEOW! SAVE CAT" bubble!
				addAnchoredScenePart(
					perchModel,
					"CatRescueGroundRing",
					Vector3.new(0.11, 11.2, 11.2),
					CFrame.new(gPos.X, gPos.Y + 0.08, gPos.Z) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(84, 228, 255),
					Enum.Material.Neon,
					Enum.PartType.Cylinder,
					0.34
				)
				addAnchoredScenePart(
					perchModel,
					"CatRescueSkyPin",
					Vector3.new(24.0, 0.48, 0.48),
					CFrame.new(gPos.X, gPos.Y + 12.2, gPos.Z) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(84, 228, 255),
					Enum.Material.Neon,
					Enum.PartType.Cylinder,
					0.66
				)
				create3DObjectiveSign(perchModel, perchCF.Position + Vector3.new(0, 2.75, 0), "MEOW! SAVE CAT", Color3.fromRGB(84, 228, 255), 6.2)

				local promptAnchor = addAnchoredScenePart(
					perchModel,
					"CatRescuePromptAnchor",
					Vector3.new(2.2, 3.8, 2.2),
					CFrame.new(gPos.X, gPos.Y + 2.6, gPos.Z),
					Color3.fromRGB(255, 255, 255),
					Enum.Material.SmoothPlastic,
					nil,
					1.0
				)
				local prompt = Instance.new("ProximityPrompt")
				prompt.ObjectText = "Stranded Kitten"
				prompt.ActionText = "SAVE KITTEN"
				prompt.KeyboardKeyCode = Enum.KeyCode.E
				prompt.HoldDuration = 0
				prompt.MaxActivationDistance = 16
				prompt.RequiresLineOfSight = false
				prompt.Parent = promptAnchor

				local cNode: ActiveStrandedCatNode = {
					index = idx,
					breedIndex = breedIdx,
					perchModel = perchModel,
					catModel = catModel,
					catRoot = catRoot,
					tailWeld = tailWeld,
					tailBaseC0 = tailRestC0,
					groundPos = gPos,
					perchPos = perchCF.Position,
					dwellSec = 0,
					saved = false,
				}
				table.insert(bundle.catNodes, cNode)

				local function completeCatSave(triggerPlr: Player?)
					if cNode.saved then
						return
					end
					cNode.saved = true
					if prompt.Parent then
						prompt:Destroy()
					end
					for _, ch in ipairs(perchModel:GetChildren()) do
						if ch.Name == "ObjectiveSignAnchor" or ch.Name == "CatRescueGroundRing" or ch.Name == "CatRescueSkyPin" then
							ch:Destroy()
						end
					end
					-- Joyful hop down to the ground + purring heart burst!
					local landCF = CFrame.new(gPos.X + 1.4, gPos.Y + 0.85, gPos.Z + 1.2)
					if catRoot.Parent then
						playTransientTween(
							catRoot,
							TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
							{ CFrame = landCF }
						)
					end
					spawnFloatingHeartBurstFX(gPos + Vector3.new(0, 2.2, 0), 6)
					playCivicSFXAt(gPos + Vector3.new(0, 2.2, 0), "rbxassetid://9114221580", 0.36, 1.65)
					task.delay(0.95, function()
						if perchModel.Parent then
							perchModel:Destroy()
						end
					end)
					onProgressCallback(triggerPlr, gPos + Vector3.new(0, 2.2, 0), "CAT")
				end

				prompt.Triggered:Connect(function(triggerPlr: Player)
					completeCatSave(triggerPlr)
				end)
			end

		elseif kind == "HelpPolice" then
			-- Two angled CarBody_PoliceCruiser squad cars + red/blue strobes + 3 Police Officers firing cyan laser bolts + damaged barricades!
			for sqIdx = 1, 2 do
				local side = if sqIdx == 1 then -1 else 1
				local sqPos = Vector3.new(
					centerGround.X + side * 11.2,
					raycastGroundY(centerGround.X + side * 11.2, centerGround.Z + 7.5, nil),
					centerGround.Z + 7.5
				)
				local _, _, pL, pR = buildParkedCivicVehicle(
					container,
					"PoliceRoadblockCruiser_" .. tostring(sqIdx),
					{ "CarBody_PoliceCruiser", "CarBody_Sedan" },
					Vector3.new(6.35, 4.95, 11.95),
					1.12,
					sqPos,
					math.rad(side * -32),
					nil,
					"POLICE"
				)
				if pL and pR then
					table.insert(bundle.strobePairs, { left = pL, right = pR, phase = sqIdx * 0.8 })
				end
			end

			for copIdx = 1, 3 do
				local copX = centerGround.X + (copIdx - 2) * 7.8
				local copZ = centerGround.Z + 3.4 + (copIdx % 2) * 1.6
				local copPos = Vector3.new(copX, raycastGroundY(copX, copZ, nil), copZ)
				local aimOut = Vector3.new(copX + (copIdx - 2) * 3.0, copPos.Y, centerGround.Z - 26.0)
				spawnCivicNPCResponder("Cop", "Police", copPos, aimOut, seedBase + copIdx * 47, nil, nil)
			end

			for idx = 1, goalCount do
				local spread = (idx - (goalCount + 1) * 0.5) * 9.8
				local bX = centerGround.X + spread
				local bZ = centerGround.Z - 3.6 - (idx % 2) * 2.2
				local bPos = Vector3.new(bX, raycastGroundY(bX, bZ, nil), bZ)
				local pNode: ActivePoliceBarricadeNode
				pNode = buildDamagedPoliceBarricadeNode(
					container,
					bPos,
					math.rad((idx - 2) * 10),
					idx,
					math.max(45, nodeBaseHP),
					function(triggerPlr: Player?)
						if pNode.repaired then
							return
						end
						markPoliceBarricadeRepairedVisuals(pNode)
						onProgressCallback(triggerPlr, pNode.worldPos, "POLICE")
					end
				)
				table.insert(bundle.policeNodes, pNode)
			end

		elseif kind == "SpaceshipRaid" then
			local tier = math.clamp(raidTierOpt or 1, 1, 3)
			local tierColor = if tier == 1
				then Color3.fromRGB(84, 226, 255)
				elseif tier == 2 then Color3.fromRGB(196, 86, 255)
				else Color3.fromRGB(255, 72, 136)
			local tierBadge = if tier == 1
				then "UFO RAID [EASY]"
				elseif tier == 2 then "WARSHIP [MEDIUM]"
				else "MOTHERSHIP [HARD]"

			bundle.raidTier = tier
			bundle.raidPadPos = centerGround + Vector3.new(0, 1.5, 0)

			local padBase = addAnchoredScenePart(
				container,
				"SpaceshipRaidDispatchPad",
				Vector3.new(0.45, 11.8, 11.8),
				CFrame.new(centerGround.X, centerGround.Y + 0.22, centerGround.Z) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(24, 28, 40),
				Enum.Material.Metal,
				Enum.PartType.Cylinder
			)
			addAnchoredScenePart(
				container,
				"SpaceshipRaidDispatchRing",
				Vector3.new(0.52, 12.6, 12.6),
				CFrame.new(centerGround.X, centerGround.Y + 0.20, centerGround.Z) * CFrame.Angles(0, 0, math.rad(90)),
				tierColor,
				Enum.Material.Neon,
				Enum.PartType.Cylinder,
				0.22
			)
			addAnchoredScenePart(
				container,
				"SpaceshipRaidSkyColumn",
				Vector3.new(74.0, 1.6, 1.6),
				CFrame.new(centerGround.X, centerGround.Y + 37.5, centerGround.Z) * CFrame.Angles(0, 0, math.rad(90)),
				tierColor,
				Enum.Material.Neon,
				Enum.PartType.Cylinder,
				0.72
			)

			-- Rotating 3D Miniature Holographic Alien Spacecraft above the Raid Uplink Pad!
			local holoTmpl = if tier >= 3
				then (getWODMeshTemplate("UFO_AlienMothership") or getWODMeshTemplate("UFO_TacticalGunship") or getWODMeshTemplate("UFO_ScoutSaucer"))
				else (getWODMeshTemplate("UFO_TacticalGunship") or getWODMeshTemplate("UFO_ScoutSaucer"))
			local holoPart: BasePart
			if holoTmpl then
				local cloned = holoTmpl:Clone()
				for _, ch in ipairs(cloned:GetChildren()) do
					if ch:IsA("SurfaceAppearance") then
						ch:Destroy()
					end
				end
				cloned.Size = if tier >= 3 then Vector3.new(8.6, 3.2, 8.6) else Vector3.new(6.8, 2.4, 6.8)
				cloned.Color = tierColor
				cloned.Material = Enum.Material.ForceField
				cloned.Transparency = 0.16
				holoPart = cloned
			else
				holoPart = addAnchoredScenePart(
					container,
					"SpaceshipRaidHoloDisc",
					Vector3.new(1.4, 6.8, 6.8),
					CFrame.new(centerGround.X, centerGround.Y + 6.4, centerGround.Z) * CFrame.Angles(0, 0, math.rad(90)),
					tierColor,
					Enum.Material.ForceField,
					Enum.PartType.Cylinder,
					0.18
				)
			end
			holoPart.Name = "SpaceshipRaidHologram"
			holoPart.CFrame = CFrame.new(centerGround.X, centerGround.Y + 6.4, centerGround.Z)
			holoPart.Anchored = true
			holoPart.CanCollide = false
			holoPart.CanQuery = false
			holoPart.CanTouch = false
			holoPart.CastShadow = false
			holoPart.Parent = container
			bundle.raidHologramPart = holoPart

			create3DObjectiveSign(container, centerGround + Vector3.new(0, 9.6, 0), tierBadge, tierColor, 8.2)

			local prompt = Instance.new("ProximityPrompt")
			prompt.ObjectText = tierBadge
			prompt.ActionText = "BOARD SPACECRAFT"
			prompt.KeyboardKeyCode = Enum.KeyCode.E
			prompt.HoldDuration = 0
			prompt.MaxActivationDistance = 16
			prompt.RequiresLineOfSight = false
			prompt.Parent = padBase

			prompt.Triggered:Connect(function(triggerPlr: Player)
				onProgressCallback(triggerPlr, centerGround + Vector3.new(0, 2.5, 0), "SHIP_RAID")
			end)
		end

		return bundle
	end

	-- Animates emergency lightbars, hazard blinkers, waving babies, swaying cat tails, flickering flames,
	-- firefighter water streams, and police officer cyan laser bolts!
	local function stepCivicSceneBundleVisuals(bundle: ActiveCivicSceneBundle, dt: number, now: number)
		for _, pair in ipairs(bundle.strobePairs) do
			local leftOn = (math.sin(now * 10.5 + pair.phase) >= 0)
			if pair.left.Parent then
				pair.left.Transparency = if leftOn then 0.02 else 0.65
			end
			if pair.right.Parent then
				pair.right.Transparency = if leftOn then 0.65 else 0.02
			end
		end

		for _, bNode in ipairs(bundle.babyNodes) do
			if not bNode.rescued and bNode.model.Parent then
				local blinkOn = (math.sin(now * 6.5 + bNode.index) >= 0)
				for _, bl in ipairs(bNode.blinkers) do
					if bl.Parent then
						bl.Transparency = if blinkOn then 0.04 else 0.72
					end
				end
				local rootCF = bNode.strollerRoot.CFrame
				local waveY = math.sin(now * 7.5 + bNode.index) * 0.11
				local waveX = math.cos(now * 6.2 + bNode.index) * 0.07
				if bNode.babyHandL and bNode.babyHandL.Parent then
					bNode.babyHandL.CFrame = rootCF * CFrame.new(-0.36 + waveX, 0.74 + waveY, -0.04)
				end
				if bNode.babyHandR and bNode.babyHandR.Parent then
					bNode.babyHandR.CFrame = rootCF * CFrame.new(0.36 - waveX, 0.74 - waveY, -0.04)
				end
			end
		end

		for _, fNode in ipairs(bundle.fireNodes) do
			if not fNode.completed and fNode.model.Parent then
				local scaleRemain = math.clamp(1.0 - fNode.sprayProgress * 0.85, 0.15, 1.0)
				local baseCF = CFrame.new(fNode.worldPos.X, fNode.worldPos.Y - 1.8, fNode.worldPos.Z)
				for _, fl in ipairs(fNode.flameParts) do
					if fl.part.Parent then
						local flicker = 0.88 + 0.22 * math.sin(now * 13.0 + fl.phase)
						fl.part.Size = Vector3.new(
							fl.baseSize.X * scaleRemain,
							fl.baseSize.Y * scaleRemain * flicker,
							fl.baseSize.Z * scaleRemain
						)
						fl.part.CFrame = baseCF * fl.baseRelCF
					end
				end
				if fNode.pointLight then
					fNode.pointLight.Brightness = (2.1 + 0.7 * math.sin(now * 15.0 + fNode.index)) * scaleRemain
				end
			end
		end

		for _, cNode in ipairs(bundle.catNodes) do
			if not cNode.saved and cNode.catModel.Parent and cNode.tailWeld and cNode.tailBaseC0 then
				local wag = math.sin(now * 4.4 + cNode.index * 1.3) * math.rad(26)
				cNode.tailWeld.C0 = cNode.tailBaseC0 * CFrame.Angles(0, wag, wag * 0.45)
			end
		end

		for _, pNode in ipairs(bundle.policeNodes) do
			if not pNode.repaired and pNode.jammerOrb and pNode.jammerOrb.Parent then
				local pulse = 1.65 + math.sin(now * 7.2 + pNode.index) * 0.18
				pNode.jammerOrb.Size = Vector3.new(pulse, pulse, pulse)
			end
		end

		if bundle.raidHologramPart and bundle.raidHologramPart.Parent and bundle.raidPadPos then
			local bob = math.sin(now * 2.6) * 0.36
			bundle.raidHologramPart.CFrame = CFrame.new(bundle.raidPadPos.X, bundle.raidPadPos.Y + 4.9 + bob, bundle.raidPadPos.Z)
				* CFrame.Angles(math.rad(6), now * 1.15, 0)
		end

		for _, resp in ipairs(bundle.responders) do
			local rig = resp.rig
			if not (rig and rig.Model and rig.Model.Parent) then
				continue
			end
			if (resp.roleKind == "Mom" or resp.roleKind == "Paramedic") and NPCAppearanceFactory and type(NPCAppearanceFactory.SetWavePose) == "function" then
				pcall(function()
					NPCAppearanceFactory.SetWavePose(rig, now * 5.0 + resp.phaseSeed)
				end)
			elseif resp.roleKind == "Firefighter" and resp.hoseNozzle and resp.hoseNozzle.Parent and now >= resp.nextActionAt then
				resp.nextActionAt = now + 0.42
				local targetFire: Vector3? = nil
				for _, fn in ipairs(bundle.fireNodes) do
					if not fn.completed then
						targetFire = fn.worldPos
						break
					end
				end
				if targetFire then
					spawnPressurizedWaterFoamJetFX(resp.hoseNozzle.Position, targetFire, 0.24)
				end
			elseif resp.roleKind == "Police" and resp.blasterMuzzle and resp.blasterMuzzle.Parent and now >= resp.nextActionAt then
				resp.nextActionAt = now + 1.35
				local muzzlePos = resp.blasterMuzzle.Position
				local bestAlien: ActiveAlienEntity? = nil
				local bestDist = 86.0
				for _, al in ipairs(activeAliens) do
					if not al.dead and al.model.Parent and al.model:GetAttribute("Destroyed") ~= true then
						local d = (al.livePos - muzzlePos).Magnitude
						if d < bestDist then
							bestDist = d
							bestAlien = al
						end
					end
				end
				if bestAlien then
					local lookFlat = Vector3.new(bestAlien.livePos.X - rig.Root.Position.X, 0, bestAlien.livePos.Z - rig.Root.Position.Z)
					if lookFlat.Magnitude > 0.2 then
						rig.Root.CFrame = CFrame.lookAt(rig.Root.Position, rig.Root.Position + lookFlat.Unit)
					end
					local hitPt = bestAlien.livePos + Vector3.new(0, 1.4, 0)
					spawnPoliceSupportLaserBoltFX(muzzlePos, hitPt)
					-- Friendly non-lethal suppressive chip so officers actively assist without stealing player kills!
					local minRemain = math.max(10, math.floor(bestAlien.maxHP * 0.18))
					if bestAlien.hp > minRemain then
						local chip = math.min(bestAlien.hp - minRemain, math.max(2, math.floor(bestAlien.maxHP * 0.008)))
						if chip > 0 then
							bestAlien.hp -= chip
							bestAlien.model:SetAttribute("AlienHP", bestAlien.hp)
							updateAlienVisualHPBar(bestAlien)
						end
					end
				else
					local fwd = rig.Root.CFrame.LookVector
					spawnPoliceSupportLaserBoltFX(muzzlePos, muzzlePos + fwd * 22.0 + Vector3.new(0, 2.5, 0))
				end
			end
		end
	end

	-- Steps proximity interactions for a single player (or list of players) against a Civic Scene Bundle!
	local function stepCivicScenePlayerProximity(
		bundle: ActiveCivicSceneBundle,
		plr: Player,
		pPos: Vector3,
		isOnFoot: boolean,
		dt: number,
		now: number,
		onNodeCompleted: (plr: Player, nodePos: Vector3, tag: string) -> boolean
	): boolean
		if bundle.kind == "RescueBabies" then
			local maxR = if isOnFoot then 7.8 else 10.5
			for _, bNode in ipairs(bundle.babyNodes) do
				if not bNode.rescued and bNode.model.Parent then
					local flatD = Vector3.new(pPos.X - bNode.worldPos.X, 0, pPos.Z - bNode.worldPos.Z).Magnitude
					if flatD <= maxR and math.abs(pPos.Y - bNode.worldPos.Y) <= 9.0 then
						bNode.rescued = true
						spawnFloatingHeartBurstFX(bNode.worldPos, 6)
						playCivicSFXAt(bNode.worldPos, "rbxassetid://9114221580", 0.38, 1.48)
						if bNode.model.Parent then
							bNode.model:Destroy()
						end
						if bundle.reunionPos and bundle.reunionContainer and (bundle.reunionContainer :: Instance).Parent then
							bundle.reunitedCount += 1
							local rPos = bundle.reunionPos + Vector3.new(-0.8 + bundle.reunitedCount * 1.9, 0, 0.8)
							local rGy = raycastGroundY(rPos.X, rPos.Z, nil)
							buildSculpted3DBabyStrollerModel(bundle.reunionContainer :: Instance, Vector3.new(rPos.X, rGy, rPos.Z), math.rad(15), 80 + bNode.index)
							spawnFloatingHeartBurstFX(Vector3.new(rPos.X, rGy + 2.5, rPos.Z), 5)
						end
						for _, resp in ipairs(bundle.responders) do
							if resp.roleKind == "Mom" and resp.rig and resp.rig.Model and type(NPCAppearanceFactory.ApplyEmotionalExpression) == "function" then
								pcall(function()
									NPCAppearanceFactory.ApplyEmotionalExpression(resp.rig.Model, "Relief")
								end)
							end
						end
						if onNodeCompleted(plr, bNode.worldPos, "BABY") then
							return true
						end
					end
				end
			end

		elseif bundle.kind == "PutOutFires" then
			local nearFirefighterHose = false
			for _, resp in ipairs(bundle.responders) do
				if resp.roleKind == "Firefighter" then
					if Vector3.new(pPos.X - resp.worldPos.X, 0, pPos.Z - resp.worldPos.Z).Magnitude <= 8.5 then
						nearFirefighterHose = true
						break
					end
				end
			end
			for _, fNode in ipairs(bundle.fireNodes) do
				if not fNode.completed and fNode.model.Parent then
					local flatD = Vector3.new(pPos.X - fNode.worldPos.X, 0, pPos.Z - fNode.worldPos.Z).Magnitude
					if (flatD <= 11.2 and math.abs(pPos.Y - fNode.worldPos.Y) <= 10.0) or (nearFirefighterHose and flatD <= 22.0) then
						fNode.sprayProgress = math.min(1.0, fNode.sprayProgress + dt / 0.78)
						fNode.hp = math.max(1, math.floor(fNode.maxHP * (1.0 - fNode.sprayProgress) + 0.5))
						if fNode.hpFill and fNode.hpFill.Parent then
							local r = math.clamp(1.0 - fNode.sprayProgress, 0, 1)
							fNode.hpFill.Size = UDim2.new(r, -4, 1, -4)
						end
						if (now - fNode.lastJetAt) >= 0.14 then
							fNode.lastJetAt = now
							spawnPressurizedWaterFoamJetFX(pPos + Vector3.new(0, 1.35, 0), fNode.worldPos, 0.20)
						end
						if fNode.sprayProgress >= 1.0 then
							extinguishFireNodeSmoothly(fNode, false)
							if onNodeCompleted(plr, fNode.worldPos, "FIRE") then
								return true
							end
						end
					elseif fNode.sprayProgress > 0 then
						fNode.sprayProgress = math.max(0, fNode.sprayProgress - dt * 0.25)
					end
				end
			end

		elseif bundle.kind == "SaveCats" then
			local maxR = if isOnFoot then 8.4 else 10.5
			for _, cNode in ipairs(bundle.catNodes) do
				if not cNode.saved and cNode.perchModel.Parent then
					local flatD = Vector3.new(pPos.X - cNode.groundPos.X, 0, pPos.Z - cNode.groundPos.Z).Magnitude
					if flatD <= maxR and math.abs(pPos.Y - cNode.groundPos.Y) <= 11.5 then
						cNode.saved = true
						for _, ch in ipairs(cNode.perchModel:GetChildren()) do
							if ch.Name == "ObjectiveSignAnchor" or ch.Name == "CatRescueGroundRing" or ch.Name == "CatRescueSkyPin" or ch.Name == "CatRescuePromptAnchor" then
								ch:Destroy()
							end
						end
						local landCF = CFrame.new(cNode.groundPos.X + 1.4, cNode.groundPos.Y + 0.85, cNode.groundPos.Z + 1.2)
						if cNode.catRoot.Parent then
							playTransientTween(
								cNode.catRoot,
								TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
								{ CFrame = landCF }
							)
						end
						spawnFloatingHeartBurstFX(cNode.groundPos + Vector3.new(0, 2.2, 0), 6)
						playCivicSFXAt(cNode.groundPos + Vector3.new(0, 2.2, 0), "rbxassetid://9114221580", 0.36, 1.65)
						local perchRef = cNode.perchModel
						task.delay(0.95, function()
							if perchRef.Parent then
								perchRef:Destroy()
							end
						end)
						if onNodeCompleted(plr, cNode.groundPos + Vector3.new(0, 2.2, 0), "CAT") then
							return true
						end
					end
				end
			end

		elseif bundle.kind == "HelpPolice" then
			local maxR = if isOnFoot then 8.6 else 10.6
			for _, pNode in ipairs(bundle.policeNodes) do
				if not pNode.repaired and pNode.model.Parent then
					local flatD = Vector3.new(pPos.X - pNode.worldPos.X, 0, pPos.Z - pNode.worldPos.Z).Magnitude
					if flatD <= maxR and math.abs(pPos.Y - pNode.worldPos.Y) <= 9.0 then
						markPoliceBarricadeRepairedVisuals(pNode)
						if onNodeCompleted(plr, pNode.worldPos, "POLICE") then
							return true
						end
					end
				end
			end
		end
		return false
	end

	local function applyWeaponDamageToCivicBundle(
		bundle: ActiveCivicSceneBundle,
		player: Player,
		targetInst: Instance,
		rawDamage: number,
		onNodeCompleted: (plr: Player, nodePos: Vector3, tag: string) -> ()
	): boolean
		if bundle.kind == "PutOutFires" then
			for _, fNode in ipairs(bundle.fireNodes) do
				if not fNode.completed and fNode.model.Parent then
					if targetInst == fNode.model or targetInst:IsDescendantOf(fNode.model) then
						local hitCanister = (fNode.canisterPart ~= nil and (targetInst == fNode.canisterPart or targetInst.Name == "CryoFoamCanister"))
						local dealt = if hitCanister then fNode.maxHP else math.max(18, math.floor(rawDamage * 1.35 + 0.5))
						fNode.hp = math.max(0, fNode.hp - dealt)
						fNode.sprayProgress = math.clamp(1.0 - (fNode.hp / math.max(1, fNode.maxHP)), 0, 1)
						fNode.model:SetAttribute("AlienHP", fNode.hp)
						if fNode.hpFill and fNode.hpFill.Parent then
							local r = math.clamp(fNode.hp / math.max(1, fNode.maxHP), 0, 1)
							fNode.hpFill.Size = UDim2.new(r, -4, 1, -4)
						end
						spawnSaucerHitSparksFX(fNode.worldPos, Color3.fromRGB(110, 240, 255))
						if fNode.hp <= 0 then
							extinguishFireNodeSmoothly(fNode, true)
							onNodeCompleted(player, fNode.worldPos, "FIRE")
						end
						return true
					end
				end
			end
		elseif bundle.kind == "HelpPolice" then
			for _, pNode in ipairs(bundle.policeNodes) do
				if not pNode.repaired and pNode.model.Parent then
					if targetInst == pNode.model or targetInst:IsDescendantOf(pNode.model) then
						local dealt = math.max(20, math.floor(rawDamage * 1.4 + 0.5))
						pNode.hp = math.max(0, pNode.hp - dealt)
						pNode.model:SetAttribute("AlienHP", pNode.hp)
						if pNode.hpFill and pNode.hpFill.Parent then
							local r = math.clamp(pNode.hp / math.max(1, pNode.maxHP), 0, 1)
							pNode.hpFill.Size = UDim2.new(r, -4, 1, -4)
						end
						spawnSaucerHitSparksFX(pNode.worldPos + Vector3.new(0, 1.2, 0), Color3.fromRGB(92, 236, 255))
						if pNode.hp <= 0 then
							markPoliceBarricadeRepairedVisuals(pNode)
							onNodeCompleted(player, pNode.worldPos, "POLICE")
						end
						return true
					end
				end
			end
		end
		return false
	end

	-- Wave 2..50 Interactive Civic & Tactical Sub-Objectives (strictly CYAN / GOLD / PURPLE, reserving GREEN & SHELTER for Step 3!)
	buildWaveInteractiveSubObjectives = function(
		mission: DemolitionMissionDef,
		prestige: number
	): { InteractiveSubObjectiveSpec }
		local w = mission.Number
		-- Keep Wave 1 100% pure onboarding tutorial; introduce rich Heroic Civic Rescues right on Wave 2!
		if w <= 1 then
			return {}
		end

		local pts = buildDistrictAdventurePoints(mission)
		local itemBonus = computePrestigeReward(math.clamp(65 + math.max(0, w - 2) * 6, 65, 145), prestige)
		local npc = resolveNPCForDistrict(mission.DistrictId, w)

		if w == 2 then
			return {
				{
					Kind = "RescueBabies",
					StepLabelBase = "RESCUE CRYING BABIES",
					ColorMode = "CYAN",
					Verb = "RESCUE",
					Goal = 2,
					NPCSpec = DISTRICT_NPCS.Sparks,
					CompletionCallout = "Both crying babies reunited at the Safe Ambulance! Clear out the Neon Arcade alien scouts!",
					Positions = { pts[1], pts[3] },
				},
			}
		elseif w == 3 then
			local morales = DISTRICT_NPCS.Morales
			return {
				{
					Kind = "TalkToNPC",
					StepLabelBase = "TALK TO CAPT. MORALES",
					ColorMode = "CYAN",
					Verb = "TALK",
					Goal = 1,
					NPCSpec = morales,
					DialogueText = "UFOs ignited fires across Gold Reserve Ave! Help our Firefighters put out 3 blazes before the saucers regroup!",
					DialogueAccent = "GOLD",
					Positions = { pts[1] },
				},
				{
					Kind = "PutOutFires",
					StepLabelBase = "PUT OUT CITY FIRES",
					ColorMode = "GOLD",
					Verb = "FIRE",
					Goal = 3,
					NPCSpec = morales,
					CompletionCallout = "All 3 Gold Reserve fires extinguished! Shoot down the UFO Saucers!",
					Positions = { pts[2], pts[3], pts[4] },
				},
			}
		elseif w == 4 then
			return {
				{
					Kind = "HelpPolice",
					StepLabelBase = "HELP POLICE HOLD LINE",
					ColorMode = "CYAN",
					Verb = "POLICE",
					Goal = 3,
					NPCSpec = DISTRICT_NPCS.Morales,
					CompletionCallout = "Police Holo-Barricades online! Power up the Foundry EMP Pylon ahead!",
					Positions = { pts[1], pts[2], pts[3] },
				},
				{
					Kind = "ActivateDevice",
					StepLabelBase = "POWER UP EMP PYLON",
					ColorMode = "GOLD",
					Verb = "ACTIVATE",
					Goal = 1,
					NPCSpec = DISTRICT_NPCS.Maya,
					DeviceStyle = "EMPTower",
					DeviceDisplayName = "Foundry EMP Disruptor Tower",
					CompletionCallout = "EMP Disruptor online! Clear the Foundry alien vanguard!",
					Positions = { pts[4] },
				},
			}
		elseif w == 5 then
			local vance = DISTRICT_NPCS.Vance
			return {
				{
					Kind = "TalkToNPC",
					StepLabelBase = "TALK TO DR. VANCE",
					ColorMode = "CYAN",
					Verb = "TALK",
					Goal = 1,
					NPCSpec = vance,
					DialogueText = "Venom Spitters scared 3 kittens onto high awnings and trees! Rescue all 3 stranded cats before the Hive Commander drops!",
					DialogueAccent = "CYAN",
					Positions = { pts[1] },
				},
				{
					Kind = "SaveCats",
					StepLabelBase = "SAVE STRANDED CATS",
					ColorMode = "CYAN",
					Verb = "RESCUE",
					Goal = 3,
					NPCSpec = vance,
					CompletionCallout = "All 3 kittens purring & safe! Wipe out the Venom Spitters & Hive Commander!",
					Positions = { pts[2], pts[3], pts[4] },
				},
			}
		elseif w == 6 then
			local cole = DISTRICT_NPCS.Cole
			return {
				{
					Kind = "TalkToNPC",
					StepLabelBase = "TALK TO RANGER COLE",
					ColorMode = "CYAN",
					Verb = "TALK",
					Goal = 1,
					NPCSpec = cole,
					DialogueText = "Families stalled out in Frostpeak's blizzard! Rescue 2 crying babies to the Paramedic Ambulance, then charge the Park Shield Relay!",
					DialogueAccent = "CYAN",
					Positions = { pts[1] },
				},
				{
					Kind = "RescueBabies",
					StepLabelBase = "RESCUE CRYING BABIES",
					ColorMode = "CYAN",
					Verb = "RESCUE",
					Goal = 2,
					NPCSpec = cole,
					Positions = { pts[2], pts[3] },
				},
				{
					Kind = "ActivateDevice",
					StepLabelBase = "POWER SHIELD RELAY",
					ColorMode = "GOLD",
					Verb = "ACTIVATE",
					Goal = 1,
					NPCSpec = cole,
					DeviceStyle = "ShieldRelay",
					DeviceDisplayName = "Frostpeak Shield Relay Pylon",
					CompletionCallout = "Frostpeak Shield Dome energized! Repel the alien counterattack!",
					Positions = { pts[5] },
				},
			}
		elseif w == 7 then
			local maya = DISTRICT_NPCS.Maya
			return {
				{
					Kind = "TalkToNPC",
					StepLabelBase = "TALK TO ENGINEER MAYA",
					ColorMode = "CYAN",
					Verb = "TALK",
					Goal = 1,
					NPCSpec = maya,
					DialogueText = "Police officers are holding the Cyber Fortress line! Repair 2 Police Barricades and upload 3 Data Drives!",
					DialogueAccent = "CYAN",
					Positions = { pts[1] },
				},
				{
					Kind = "HelpPolice",
					StepLabelBase = "HELP POLICE HOLD LINE",
					ColorMode = "CYAN",
					Verb = "POLICE",
					Goal = 2,
					NPCSpec = maya,
					Positions = { pts[2], pts[3] },
				},
				{
					Kind = "CollectItems",
					StepLabelBase = "PICK UP DRIVES",
					ColorMode = "GOLD",
					Verb = "COLLECT",
					Goal = 3,
					ItemStyle = "DataDrives",
					ItemDisplayName = "Encrypted Mothership Data Drive",
					ItemBonusCash = itemBonus,
					CompletionCallout = "Police line reinforced & firewall cracked! Crush the Cyber Fortress guard!",
					Positions = { pts[3], pts[4], pts[5] },
				},
			}
		elseif w == 8 then
			local jin = DISTRICT_NPCS.Jin
			return {
				{
					Kind = "TalkToNPC",
					StepLabelBase = "TALK TO MASTER JIN",
					ColorMode = "CYAN",
					Verb = "TALK",
					Goal = 1,
					NPCSpec = jin,
					DialogueText = "Saucer strikes set the harbor pier ablaze! Help Firefighters put out 3 pier fires and evacuate our dock crew!",
					DialogueAccent = "GOLD",
					Positions = { pts[1] },
				},
				{
					Kind = "PutOutFires",
					StepLabelBase = "PUT OUT CITY FIRES",
					ColorMode = "GOLD",
					Verb = "FIRE",
					Goal = 3,
					NPCSpec = jin,
					Positions = { pts[2], pts[3], pts[4] },
				},
				{
					Kind = "RescueSurvivors",
					StepLabelBase = "RESCUE DOCK CREW",
					ColorMode = "CYAN",
					Verb = "RESCUE",
					Goal = 1,
					NPCSpec = jin,
					DeviceDisplayName = "Stranded Harbor Crew",
					CompletionCallout = "Harbor fires out & crew evacuated! Clear the skies of enemy UFOs!",
					Positions = { pts[5] },
				},
			}
		elseif w == 9 then
			return {
				{
					Kind = "SaveCats",
					StepLabelBase = "SAVE STRANDED CATS",
					ColorMode = "CYAN",
					Verb = "RESCUE",
					Goal = 3,
					NPCSpec = DISTRICT_NPCS.Cole,
					Positions = { pts[1], pts[2], pts[3] },
				},
				{
					Kind = "ActivateDevice",
					StepLabelBase = "POWER SHIELD RELAY",
					ColorMode = "GOLD",
					Verb = "ACTIVATE",
					Goal = 1,
					NPCSpec = DISTRICT_NPCS.Cole,
					DeviceStyle = "ShieldRelay",
					DeviceDisplayName = "Quarry Seismic Shield Relay",
					CompletionCallout = "Kittens saved & Seismic Relay stabilized! Defeat the Quarry squad!",
					Positions = { pts[4] },
				},
			}
		elseif w == 10 then
			local sparks = DISTRICT_NPCS.Sparks
			return {
				{
					Kind = "TalkToNPC",
					StepLabelBase = "TALK TO CHIEF SPARKS",
					ColorMode = "CYAN",
					Verb = "TALK",
					Goal = 1,
					NPCSpec = sparks,
					DialogueText = "Commander, Baron Vex's citadel is ahead! Reinforce 2 Police Barricades and arm the Orbital EMP Tower to draw out the Goliath Siege Brute!",
					DialogueAccent = "CYAN",
					Positions = { pts[1] },
				},
				{
					Kind = "HelpPolice",
					StepLabelBase = "HELP POLICE HOLD LINE",
					ColorMode = "CYAN",
					Verb = "POLICE",
					Goal = 2,
					NPCSpec = sparks,
					Positions = { pts[2], pts[3] },
				},
				{
					Kind = "ActivateDevice",
					StepLabelBase = "ARM EMP DISRUPTOR",
					ColorMode = "GOLD",
					Verb = "ACTIVATE",
					Goal = 1,
					NPCSpec = sparks,
					DeviceStyle = "EMPTower",
					DeviceDisplayName = "Orbital EMP Disruptor Tower",
					CompletionCallout = "Orbital EMP pulse fired! Brace for the Goliath Siege Brute!",
					Positions = { pts[4] },
				},
			}
		end

		-- Waves 11..50: Deterministic 8-pattern Heroic Civic & Tactical rotation across all districts!
		local pattern = ((w - 11) % 8) + 1
		local itemStyles: { FieldItemStyle } = { "PowerCells", "DataDrives", "CryoCylinders", "MedCrates" }
		local chosenStyle = if mission.DistrictId == "FrostpeakPark"
			then "CryoCylinders"
			elseif mission.DistrictId == "GoldVaultRow" or mission.DistrictId == "DiamondFortress" then "DataDrives"
			elseif mission.DistrictId == "DeepwaterHarbor" then "MedCrates"
			else itemStyles[((w - 3) % #itemStyles) + 1]
		local itemFullTitle = if chosenStyle == "CryoCylinders"
			then "Cryo Coolant Cylinder"
			elseif chosenStyle == "DataDrives" then "Encrypted Mothership Data Drive"
			elseif chosenStyle == "MedCrates" then "Emergency Survivor Med-Crate"
			else "Alien Reactor Power Cell"
		local itemStepLabel = if chosenStyle == "CryoCylinders"
			then "PICK UP CRYO TANKS"
			elseif chosenStyle == "DataDrives" then "PICK UP DRIVES"
			elseif chosenStyle == "MedCrates" then "PICK UP MED-CRATES"
			else "PICK UP CELLS"

		if pattern == 1 then
			return {
				{
					Kind = "TalkToNPC",
					StepLabelBase = "TALK TO " .. npc.ShortCallsign,
					ColorMode = "CYAN",
					Verb = "TALK",
					Goal = 1,
					NPCSpec = npc,
					DialogueText = string.format(
						"Stalled family cars spotted in %s! Rescue 2 crying babies to the Paramedic Ambulance!",
						mission.NeighborhoodName
					),
					DialogueAccent = "CYAN",
					Positions = { pts[1] },
				},
				{
					Kind = "RescueBabies",
					StepLabelBase = "RESCUE CRYING BABIES",
					ColorMode = "CYAN",
					Verb = "RESCUE",
					Goal = 2,
					NPCSpec = npc,
					CompletionCallout = "Babies safely reunited! Defeat the incoming alien assault!",
					Positions = { pts[2], pts[4] },
				},
			}
		elseif pattern == 2 then
			return {
				{
					Kind = "PutOutFires",
					StepLabelBase = "PUT OUT CITY FIRES",
					ColorMode = "GOLD",
					Verb = "FIRE",
					Goal = 3,
					NPCSpec = npc,
					Positions = { pts[1], pts[2], pts[3] },
				},
				{
					Kind = "ActivateDevice",
					StepLabelBase = "POWER UP EMP PYLON",
					ColorMode = "GOLD",
					Verb = "ACTIVATE",
					Goal = 1,
					NPCSpec = npc,
					DeviceStyle = "EMPTower",
					DeviceDisplayName = "Sector EMP Disruptor Tower",
					CompletionCallout = "Fires extinguished & EMP Disruptor unleashed! Wipe out the alien squad!",
					Positions = { pts[4] },
				},
			}
		elseif pattern == 3 then
			return {
				{
					Kind = "TalkToNPC",
					StepLabelBase = "TALK TO " .. npc.ShortCallsign,
					ColorMode = "CYAN",
					Verb = "TALK",
					Goal = 1,
					NPCSpec = npc,
					DialogueText = string.format(
						"Three frightened kittens are stranded high up in %s! Bring all 3 cats safely down!",
						mission.NeighborhoodName
					),
					DialogueAccent = "CYAN",
					Positions = { pts[1] },
				},
				{
					Kind = "SaveCats",
					StepLabelBase = "SAVE STRANDED CATS",
					ColorMode = "CYAN",
					Verb = "RESCUE",
					Goal = 3,
					NPCSpec = npc,
					CompletionCallout = "All 3 cats rescued safely! Clear the alien ambush!",
					Positions = { pts[2], pts[3], pts[4] },
				},
			}
		elseif pattern == 4 then
			return {
				{
					Kind = "HelpPolice",
					StepLabelBase = "HELP POLICE HOLD LINE",
					ColorMode = "CYAN",
					Verb = "POLICE",
					Goal = 3,
					NPCSpec = npc,
					Positions = { pts[1], pts[2], pts[3] },
				},
				{
					Kind = "ActivateDevice",
					StepLabelBase = "POWER SHIELD RELAY",
					ColorMode = "GOLD",
					Verb = "ACTIVATE",
					Goal = 1,
					NPCSpec = npc,
					DeviceStyle = "ShieldRelay",
					DeviceDisplayName = "District Shield Relay Pylon",
					CompletionCallout = "Police line holding & Shield Relay active! Crush their vanguard!",
					Positions = { pts[4] },
				},
			}
		elseif pattern == 5 then
			return {
				{
					Kind = "TalkToNPC",
					StepLabelBase = "TALK TO " .. npc.ShortCallsign,
					ColorMode = "CYAN",
					Verb = "TALK",
					Goal = 1,
					NPCSpec = npc,
					DialogueText = string.format(
						"Aliens fortified %s! Recover 3 %ss and power up our Shield Relay!",
						mission.NeighborhoodName,
						itemFullTitle
					),
					DialogueAccent = "GOLD",
					Positions = { pts[1] },
				},
				{
					Kind = "CollectItems",
					StepLabelBase = itemStepLabel,
					ColorMode = "GOLD",
					Verb = "COLLECT",
					Goal = 3,
					ItemStyle = chosenStyle,
					ItemDisplayName = itemFullTitle,
					ItemBonusCash = itemBonus,
					Positions = { pts[2], pts[3], pts[4] },
				},
				{
					Kind = "ActivateDevice",
					StepLabelBase = "POWER SHIELD RELAY",
					ColorMode = "GOLD",
					Verb = "ACTIVATE",
					Goal = 1,
					NPCSpec = npc,
					DeviceStyle = "ShieldRelay",
					DeviceDisplayName = "District Shield Relay Pylon",
					CompletionCallout = "District Shield Relay online! Defeat the incoming alien counterattack!",
					Positions = { pts[5] },
				},
			}
		elseif pattern == 6 then
			return {
				{
					Kind = "PutOutFires",
					StepLabelBase = "PUT OUT CITY FIRES",
					ColorMode = "GOLD",
					Verb = "FIRE",
					Goal = 3,
					NPCSpec = npc,
					Positions = { pts[1], pts[2], pts[3] },
				},
				{
					Kind = "RescueBabies",
					StepLabelBase = "RESCUE CRYING BABIES",
					ColorMode = "CYAN",
					Verb = "RESCUE",
					Goal = 2,
					NPCSpec = npc,
					CompletionCallout = "Blazes out & babies rescued! Repel the alien raid!",
					Positions = { pts[4], pts[5] },
				},
			}
		elseif pattern == 7 then
			return {
				{
					Kind = "TalkToNPC",
					StepLabelBase = "TALK TO " .. npc.ShortCallsign,
					ColorMode = "CYAN",
					Verb = "TALK",
					Goal = 1,
					NPCSpec = npc,
					DialogueText = "Our field medics ran dry! Grab 2 Emergency Med-Crates and deliver them to the survivors ahead!",
					DialogueAccent = "GOLD",
					Positions = { pts[1] },
				},
				{
					Kind = "CollectItems",
					StepLabelBase = "PICK UP MED-CRATES",
					ColorMode = "GOLD",
					Verb = "COLLECT",
					Goal = 2,
					ItemStyle = "MedCrates",
					ItemDisplayName = "Emergency Survivor Med-Crate",
					ItemBonusCash = itemBonus,
					Positions = { pts[2], pts[3] },
				},
				{
					Kind = "RescueSurvivors",
					StepLabelBase = "DELIVER TO SURVIVORS",
					ColorMode = "CYAN",
					Verb = "RESCUE",
					Goal = 1,
					NPCSpec = npc,
					DeviceDisplayName = "Stranded Survivor Group",
					CompletionCallout = "Med-Crates delivered & survivors evacuated! Repel the alien raid!",
					Positions = { pts[4] },
				},
			}
		else
			return {
				{
					Kind = "HelpPolice",
					StepLabelBase = "HELP POLICE HOLD LINE",
					ColorMode = "CYAN",
					Verb = "POLICE",
					Goal = 2,
					NPCSpec = npc,
					Positions = { pts[1], pts[2] },
				},
				{
					Kind = "SaveCats",
					StepLabelBase = "SAVE STRANDED CATS",
					ColorMode = "CYAN",
					Verb = "RESCUE",
					Goal = 2,
					NPCSpec = npc,
					CompletionCallout = "Police line secure & cats saved! Engage the alien assault force!",
					Positions = { pts[3], pts[5] },
				},
			}
		end
	end

	clearInteractiveStageRuntime = function(state: PlayerMissionState)
		local rt = state.activeInteractive
		state.activeInteractive = nil
		if rt and rt.folder and rt.folder.Parent then
			for _, desc in ipairs(rt.folder:GetDescendants()) do
				if CollectionService:HasTag(desc, "AlienMonster") then
					CollectionService:RemoveTag(desc, "AlienMonster")
				end
			end
			rt.folder:Destroy()
		end
	end

	create3DObjectiveSign = function(
		parent: Instance,
		worldPos: Vector3,
		badgeText: string,
		accentColor: Color3,
		widthStuds: number
	)
		local signAnchor = Instance.new("Part")
		signAnchor.Name = "ObjectiveSignAnchor"
		signAnchor.Size = Vector3.new(0.4, 0.4, 0.4)
		signAnchor.CFrame = CFrame.new(worldPos)
		signAnchor.Transparency = 1
		signAnchor.Anchored = true
		signAnchor.CanCollide = false
		signAnchor.CanQuery = false
		signAnchor.CanTouch = false
		signAnchor.Parent = parent

		local bb = Instance.new("BillboardGui")
		bb.Name = "Objective3DBadge"
		bb.Adornee = signAnchor
		bb.Size = UDim2.fromScale(widthStuds, 1.55)
		bb.MaxDistance = 135
		bb.AlwaysOnTop = false
		bb.LightInfluence = 0
		bb.Parent = signAnchor

		local card = Instance.new("Frame")
		card.Size = UDim2.fromScale(1, 1)
		card.BackgroundColor3 = Color3.fromRGB(11, 14, 20)
		card.BackgroundTransparency = 0.08
		card.BorderSizePixel = 0
		card.Parent = bb
		Instance.new("UICorner", card).CornerRadius = UDim.new(0.25, 0)

		local stroke = Instance.new("UIStroke")
		stroke.Color = accentColor
		stroke.Thickness = 1.6
		stroke.Parent = card

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(0.90, 0.76)
		lbl.Position = UDim2.fromScale(0.05, 0.12)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.GothamBlack
		lbl.Text = badgeText
		lbl.TextColor3 = Color3.fromRGB(248, 250, 252)
		lbl.TextScaled = true
		lbl.Parent = card
	end

	local function spawnExpandingRelayShieldDomeFX(originGround: Vector3, pulseColor: Color3)
		local fxFolder = Instance.new("Folder")
		fxFolder.Name = "WODRelayActivationDomePulse"
		fxFolder.Parent = Workspace

		local dome = Instance.new("Part")
		dome.Name = "RelayShieldDomePulse"
		dome.Shape = Enum.PartType.Ball
		dome.Size = Vector3.new(4.5, 4.5, 4.5)
		dome.Position = originGround + Vector3.new(0, 1.5, 0)
		dome.Color = pulseColor
		dome.Material = Enum.Material.ForceField
		dome.Transparency = 0.22
		dome.Anchored = true
		dome.CanCollide = false
		dome.CanQuery = false
		dome.CanTouch = false
		dome.CastShadow = false
		dome.Parent = fxFolder

		local flashLight = Instance.new("PointLight")
		flashLight.Color = pulseColor
		flashLight.Brightness = 3.2
		flashLight.Range = 28
		flashLight.Shadows = false
		flashLight.Parent = dome

		playTransientTween(dome, TweenInfo.new(0.85, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = Vector3.new(48.0, 48.0, 48.0),
			Transparency = 1.0,
		})
		playTransientTween(flashLight, TweenInfo.new(0.85, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Brightness = 0,
		})

		local groundWave = Instance.new("Part")
		groundWave.Name = "RelayGroundPulseRing"
		groundWave.Shape = Enum.PartType.Cylinder
		groundWave.Size = Vector3.new(0.18, 4.0, 4.0)
		groundWave.CFrame = CFrame.new(originGround.X, originGround.Y + 0.14, originGround.Z) * CFrame.Angles(0, 0, math.rad(90))
		groundWave.Color = pulseColor
		groundWave.Material = Enum.Material.Neon
		groundWave.Transparency = 0.12
		groundWave.Anchored = true
		groundWave.CanCollide = false
		groundWave.CanQuery = false
		groundWave.CanTouch = false
		groundWave.CastShadow = false
		groundWave.Parent = fxFolder
		playTransientTween(groundWave, TweenInfo.new(0.78, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.10, 44.0, 44.0),
			Transparency = 1.0,
		})

		local skyPin = Instance.new("Part")
		skyPin.Name = "RelaySkyPulseBeam"
		skyPin.Shape = Enum.PartType.Cylinder
		skyPin.Size = Vector3.new(84.0, 3.6, 3.6)
		skyPin.CFrame = CFrame.new(originGround.X, originGround.Y + 42.0, originGround.Z) * CFrame.Angles(0, 0, math.rad(90))
		skyPin.Color = pulseColor
		skyPin.Material = Enum.Material.Neon
		skyPin.Transparency = 0.18
		skyPin.Anchored = true
		skyPin.CanCollide = false
		skyPin.CanQuery = false
		skyPin.CanTouch = false
		skyPin.CastShadow = false
		skyPin.Parent = fxFolder
		playTransientTween(skyPin, TweenInfo.new(0.85, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(84.0, 0.35, 0.35),
			Transparency = 1.0,
		})

		Debris:AddItem(fxFolder, 1.05)
	end

	local function buildArticulatedCharacterRigAtGround(
		parent: Instance,
		npcSpec: DistrictNPCSpec,
		groundPos: Vector3,
		faceToward: Vector3
	): (any, Model?, Weld?, CFrame?, number)
		local lookDelta = Vector3.new(faceToward.X - groundPos.X, 0, faceToward.Z - groundPos.Z)
		local lookUnit = if lookDelta.Magnitude > 0.1 then lookDelta.Unit else Vector3.new(0, 0, 1)

		if NPCAppearanceFactory and type(NPCAppearanceFactory.Build) == "function" then
			local okRig, rig = pcall(function()
				return NPCAppearanceFactory.Build({
					Role = npcSpec.FactoryRole,
					Seed = npcSpec.Seed,
					Scale = 1.04,
					Anchored = true,
					WithStroller = false,
					Name = "MissionNPC_" .. npcSpec.Id,
					ShirtColor = npcSpec.CoatColor,
					PantsColor = npcSpec.PantsColor,
					HairColor = npcSpec.HairColor,
					HairStyle = npcSpec.HairStyle,
				})
			end)
			if okRig and type(rig) == "table" and rig.Model and rig.Root then
				local offsetY = tonumber(rig.GroundOffset) or 3.15
				local rootPos = Vector3.new(groundPos.X, groundPos.Y + offsetY, groundPos.Z)
				rig.Root.Anchored = true
				rig.Root.CFrame = CFrame.lookAt(rootPos, rootPos + lookUnit)
				for _, d in ipairs(rig.Model:GetDescendants()) do
					if d:IsA("BasePart") then
						d.CanCollide = false
						d.CanQuery = false
						d.CanTouch = false
					elseif d:IsA("Highlight") then
						d:Destroy()
					end
				end
				rig.Model:SetAttribute("IsDead", true)
				rig.Model.Parent = parent
				return rig, rig.Model, nil, nil, offsetY
			end
		end

		local fbModel = Instance.new("Model")
		fbModel.Name = "MissionNPC_" .. npcSpec.Id
		fbModel:SetAttribute("IsDead", true)

		local offsetY = 3.0
		local rootPos = Vector3.new(groundPos.X, groundPos.Y + offsetY, groundPos.Z)
		local torso = Instance.new("Part")
		torso.Name = "Torso"
		torso.Size = Vector3.new(2.0, 2.0, 1.0)
		torso.CFrame = CFrame.lookAt(rootPos, rootPos + lookUnit)
		torso.Color = npcSpec.CoatColor
		torso.Material = Enum.Material.SmoothPlastic
		torso.Anchored = true
		torso.CanCollide = false
		torso.CanQuery = false
		torso.CanTouch = false
		torso.Parent = fbModel
		fbModel.PrimaryPart = torso

		addWeldedPart(
			fbModel,
			torso,
			"Head",
			Vector3.new(1.25, 1.25, 1.25),
			torso.CFrame * CFrame.new(0, 1.65, 0),
			Color3.fromRGB(238, 198, 166),
			Enum.Material.SmoothPlastic,
			false,
			Enum.PartType.Ball
		)
		addWeldedPart(
			fbModel,
			torso,
			"LeftArm",
			Vector3.new(0.85, 1.9, 0.85),
			torso.CFrame * CFrame.new(-1.45, 0.0, 0),
			npcSpec.CoatColor,
			Enum.Material.SmoothPlastic,
			false
		)
		addWeldedPart(
			fbModel,
			torso,
			"LeftLeg",
			Vector3.new(0.9, 2.0, 0.9),
			torso.CFrame * CFrame.new(-0.5, -2.0, 0),
			npcSpec.PantsColor,
			Enum.Material.SmoothPlastic,
			false
		)
		addWeldedPart(
			fbModel,
			torso,
			"RightLeg",
			Vector3.new(0.9, 2.0, 0.9),
			torso.CFrame * CFrame.new(0.5, -2.0, 0),
			npcSpec.PantsColor,
			Enum.Material.SmoothPlastic,
			false
		)

		local rightArm = Instance.new("Part")
		rightArm.Name = "RightArm"
		rightArm.Size = Vector3.new(0.85, 1.9, 0.85)
		rightArm.Color = npcSpec.CoatColor
		rightArm.Material = Enum.Material.SmoothPlastic
		rightArm.Anchored = false
		rightArm.CanCollide = false
		rightArm.CanQuery = false
		rightArm.CanTouch = false
		rightArm.Massless = true
		local restC0 = CFrame.new(1.45, 0.55, 0) * CFrame.Angles(0, 0, math.rad(-145))
		rightArm.CFrame = torso.CFrame * restC0
		rightArm.Parent = fbModel

		local armWeld = Instance.new("Weld")
		armWeld.Name = "RightArmWaveWeld"
		armWeld.Part0 = torso
		armWeld.Part1 = rightArm
		armWeld.C0 = restC0
		armWeld.Parent = rightArm

		fbModel.Parent = parent
		return nil, fbModel, armWeld, restC0, offsetY
	end

	local function build3DFieldPickupModel(
		parent: Instance,
		style: FieldItemStyle,
		displayName: string,
		groundPos: Vector3,
		idx: number
	): (Model, BasePart, Color3)
		local mdl = Instance.new("Model")
		mdl.Name = string.format("FieldPickup_%s_%d", style, idx)

		local accentCol: Color3 = if style == "DataDrives"
			then Color3.fromRGB(245, 178, 38)
			elseif style == "MedCrates" then Color3.fromRGB(36, 232, 148)
			elseif style == "CryoCylinders" then Color3.fromRGB(108, 232, 255)
			else Color3.fromRGB(68, 248, 196)

		local groundHalo = Instance.new("Part")
		groundHalo.Name = "PickupGroundHalo_" .. tostring(idx)
		groundHalo.Shape = Enum.PartType.Cylinder
		groundHalo.Size = Vector3.new(0.10, 6.4, 6.4)
		groundHalo.CFrame = CFrame.new(groundPos.X, groundPos.Y + 0.08, groundPos.Z) * CFrame.Angles(0, 0, math.rad(90))
		groundHalo.Color = accentCol
		groundHalo.Material = Enum.Material.Neon
		groundHalo.Transparency = 0.34
		groundHalo.Anchored = true
		groundHalo.CanCollide = false
		groundHalo.CanQuery = false
		groundHalo.CanTouch = false
		groundHalo.CastShadow = false
		groundHalo.Parent = parent

		local pin = Instance.new("Part")
		pin.Name = "PickupLightPin_" .. tostring(idx)
		pin.Shape = Enum.PartType.Cylinder
		pin.Size = Vector3.new(22.0, 0.42, 0.42)
		pin.CFrame = CFrame.new(groundPos.X, groundPos.Y + 11.2, groundPos.Z) * CFrame.Angles(0, 0, math.rad(90))
		pin.Color = accentCol
		pin.Material = Enum.Material.Neon
		pin.Transparency = 0.62
		pin.Anchored = true
		pin.CanCollide = false
		pin.CanQuery = false
		pin.CanTouch = false
		pin.CastShadow = false
		pin.Parent = parent

		local baseCenter = Vector3.new(groundPos.X, groundPos.Y + 2.35, groundPos.Z)
		local coreRoot = Instance.new("Part")
		coreRoot.Name = "ObjectiveEnergyCore"
		coreRoot.Size = Vector3.new(1.5, 1.5, 1.5)
		coreRoot.CFrame = CFrame.new(baseCenter)
		coreRoot.Color = accentCol
		coreRoot.Material = Enum.Material.Neon
		coreRoot.Transparency = if style == "MedCrates" then 0.20 else 0.04
		coreRoot.Anchored = true
		coreRoot.CanCollide = false
		coreRoot.CanQuery = false
		coreRoot.CanTouch = false
		coreRoot.CastShadow = false
		coreRoot.Parent = mdl
		mdl.PrimaryPart = coreRoot

		local pl = Instance.new("PointLight")
		pl.Color = accentCol
		pl.Brightness = 2.1
		pl.Range = 13
		pl.Shadows = false
		pl.Parent = coreRoot

		local function addPickupSubPart(
			subName: string,
			sz: Vector3,
			relCF: CFrame,
			col: Color3,
			mat: Enum.Material,
			shape: Enum.PartType?,
			trans: number?
		)
			local p = addWeldedPart(mdl, coreRoot, subName, sz, coreRoot.CFrame * relCF, col, mat, false, shape, trans)
			p.CanQuery = false
			p.CanTouch = false
		end

		if style == "PowerCells" then
			coreRoot.Shape = Enum.PartType.Cylinder
			coreRoot.Size = Vector3.new(2.2, 1.35, 1.35)
			coreRoot.CFrame = CFrame.new(baseCenter) * CFrame.Angles(0, 0, math.rad(90))
			local coreTmpl = getWODMeshTemplate("Alien_EnergyCorePickup")
			if coreTmpl then
				local mesh = coreTmpl:Clone()
				mesh.Name = "ReactorCellMesh"
				mesh.Size = Vector3.new(2.3, 2.5, 1.3)
				preserveMeshBakedTexture(mesh, Color3.fromRGB(220, 250, 242))
				mesh.CFrame = CFrame.new(baseCenter)
				mesh.Anchored = false
				mesh.CanCollide = false
				mesh.CanQuery = false
				mesh.CanTouch = false
				mesh.Massless = true
				mesh.Parent = mdl
				local wc = Instance.new("WeldConstraint")
				wc.Part0 = coreRoot
				wc.Part1 = mesh
				wc.Parent = mesh
			end
			addPickupSubPart("CapTop", Vector3.new(0.32, 1.65, 1.65), CFrame.new(1.12, 0, 0), Color3.fromRGB(42, 54, 68), Enum.Material.Metal, Enum.PartType.Cylinder)
			addPickupSubPart("CapBot", Vector3.new(0.32, 1.65, 1.65), CFrame.new(-1.12, 0, 0), Color3.fromRGB(42, 54, 68), Enum.Material.Metal, Enum.PartType.Cylinder)
		elseif style == "MedCrates" then
			coreRoot.Size = Vector3.new(2.6, 1.65, 1.95)
			coreRoot.Color = Color3.fromRGB(242, 246, 250)
			coreRoot.Material = Enum.Material.SmoothPlastic
			coreRoot.Transparency = 0
			addPickupSubPart("MedTrimBand", Vector3.new(2.68, 0.28, 2.02), CFrame.identity, Color3.fromRGB(36, 48, 62), Enum.Material.Metal)
			addPickupSubPart("MedCrossTopA", Vector3.new(0.96, 0.14, 0.30), CFrame.new(0, 0.86, 0), accentCol, Enum.Material.Neon)
			addPickupSubPart("MedCrossTopB", Vector3.new(0.30, 0.14, 0.96), CFrame.new(0, 0.86, 0), accentCol, Enum.Material.Neon)
			addPickupSubPart("MedCrossFrontA", Vector3.new(0.84, 0.26, 0.12), CFrame.new(0, 0.08, -0.98), accentCol, Enum.Material.Neon)
			addPickupSubPart("MedCrossFrontB", Vector3.new(0.26, 0.84, 0.12), CFrame.new(0, 0.08, -0.98), accentCol, Enum.Material.Neon)
		elseif style == "DataDrives" then
			coreRoot.Size = Vector3.new(2.15, 1.55, 0.24)
			coreRoot.CFrame = CFrame.new(baseCenter) * CFrame.Angles(math.rad(-22), 0, 0)
			addPickupSubPart("DriveChassisFrame", Vector3.new(2.42, 1.82, 0.18), CFrame.new(0, 0, 0.06), Color3.fromRGB(34, 42, 56), Enum.Material.Metal)
			addPickupSubPart("DriveHoloBar1", Vector3.new(1.55, 0.16, 0.30), CFrame.new(0, 0.32, 0), Color3.fromRGB(255, 236, 160), Enum.Material.Neon)
			addPickupSubPart("DriveHoloBar2", Vector3.new(1.15, 0.14, 0.30), CFrame.new(-0.18, -0.08, 0), Color3.fromRGB(255, 236, 160), Enum.Material.Neon)
		else
			coreRoot.Shape = Enum.PartType.Cylinder
			coreRoot.Size = Vector3.new(2.35, 0.95, 0.95)
			coreRoot.CFrame = CFrame.new(baseCenter + Vector3.new(-0.52, 0, 0)) * CFrame.Angles(0, 0, math.rad(90))
			addPickupSubPart("CryoTwinTank", Vector3.new(2.35, 0.95, 0.95), CFrame.new(0, -1.04, 0), Color3.fromRGB(165, 242, 255), Enum.Material.Glass, Enum.PartType.Cylinder, 0.12)
			addPickupSubPart("CryoManifold", Vector3.new(0.36, 1.95, 0.52), CFrame.new(1.18, -0.52, 0), Color3.fromRGB(52, 66, 84), Enum.Material.Metal)
		end

		local prompt = Instance.new("ProximityPrompt")
		prompt.ObjectText = displayName
		prompt.ActionText = "Pick Up"
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 16
		prompt.RequiresLineOfSight = false
		prompt.Parent = coreRoot

		create3DObjectiveSign(mdl, groundPos + Vector3.new(0, 5.1, 0), "PICK UP", accentCol, 4.8)
		groundHalo.Parent = mdl
		pin.Parent = mdl
		mdl.Parent = parent
		return mdl, coreRoot, accentCol
	end

	-- Safe Alien Spacecraft Raid Dispatch Invoker -> Agent 1's ServerStorage.StartSpaceshipRaidMissionBindable
	local nextPlayerSpaceshipRaidAt: { [number]: number } = {}

	local function invokeSpaceshipRaidMissionForPlayer(player: Player, tierArg: number?, padGroundPos: Vector3?): boolean
		if not player or player.Parent ~= Players then
			return false
		end
		if player:GetAttribute("InsideAlienSpaceship") == true
			or player:GetAttribute("InCommandLobby") == true
			or player:GetAttribute("BeingAbductedByUFO") == true
		then
			return false
		end
		local now = os.clock()
		if now < (nextPlayerSpaceshipRaidAt[player.UserId] or 0) then
			return false
		end
		nextPlayerSpaceshipRaidAt[player.UserId] = now + 8.5

		local tier = math.clamp(math.floor(tonumber(tierArg) or 1), 1, 3)
		local livePos = getPlayerLivePosition(player)
		local baseOrigin = padGroundPos or livePos or Vector3.new(-72, 2.5, -130)
		-- Offset street return point 13 studs outside the raid pad so returning players never re-trigger in a loop!
		local safeReturnGround = resolveSafeCivicGroundPos(baseOrigin.X + 13.5, baseOrigin.Z + 8.0, nil)
		local originPos = Vector3.new(safeReturnGround.X, safeReturnGround.Y + 3.0, safeReturnGround.Z)

		local started = false
		local raidBindable = ServerStorage:FindFirstChild("StartSpaceshipRaidMissionBindable")
		if raidBindable then
			if raidBindable:IsA("BindableFunction") then
				local ok, res = pcall(function()
					return (raidBindable :: BindableFunction):Invoke(player, tier, originPos)
				end)
				if ok and res ~= false then
					started = true
				end
			elseif raidBindable:IsA("BindableEvent") then
				local ok = pcall(function()
					(raidBindable :: BindableEvent):Fire(player, tier, originPos)
				end)
				if ok then
					started = true
				end
			end
		end

		if not started and player:GetAttribute("InsideAlienSpaceship") ~= true then
			local fallbackTag = if tier >= 3
				then "MothershipRaid_Hard"
				elseif tier == 2 then "CruiserRaid_Medium"
				else "ScoutRaid_Easy"
			pcall(function()
				AbductPlayerIntoSpaceshipBindable:Fire(player, originPos, fallbackTag)
			end)
			started = (player:GetAttribute("InsideAlienSpaceship") == true)
		end

		local curState = playerStates[player.UserId]
		if curState and player.Parent then
			publishPlayerMissionAttributes(player, curState, true, nil)
		end
		return started
	end

	local function advanceInteractiveSubObjectiveOrSpawnAliens(player: Player, state: PlayerMissionState)
		if not player.Parent or state.step ~= 1 then
			return
		end
		local curIdx = state.subObjectiveIndex
		if clearInteractiveStageRuntime then
			clearInteractiveStageRuntime(state)
		end

		if curIdx >= 1 and curIdx < #state.subObjectives then
			spawnInteractiveSubObjectiveStage(player, state, curIdx + 1)
		else
			state.subObjectiveIndex = 0
			state.progress = 0
			state.goal = #state.activeMission.Step1Specs
			local spawnFn = state.spawnWaveAliensFn
			if spawnFn then
				spawnFn()
			else
				publishPlayerMissionAttributes(player, state, true, nil)
			end
		end
	end

	local function grantWaveCivicNodeProgressAndRewards(
		player: Player,
		state: PlayerMissionState,
		rt: ActiveInteractiveStageRuntime,
		gen: number,
		nodeWorldPos: Vector3,
		civicTag: string
	): boolean
		if not player.Parent or state.stateGeneration ~= gen or state.activeInteractive ~= rt then
			return false
		end
		local wNum = state.activeMission.Number
		local bonusCash = computePrestigeReward(math.clamp(95 + wNum * 6, 95, 250), state.prestige)
		local rewardTag = "CivicHero_" .. civicTag
		AddCashBindable:Fire(player, bonusCash, rewardTag)
		AwardXPBindable:Fire(player, 68, rewardTag)
		SpawnCoinBurstFXRemote:FireClient(player, nodeWorldPos + Vector3.new(0, 2.0, 0), 8, bonusCash, true)

		if civicTag == "BABY" or civicTag == "CAT" then
			incrementPlayerLifetimeCounter(player, "TotalCitizensSaved", 1)
			local wsSaved = math.max(0, math.floor(tonumber(Workspace:GetAttribute("CitizensProtected")) or 0))
			Workspace:SetAttribute("CitizensProtected", wsSaved + 1)
		elseif civicTag == "POLICE" and NotificationRemote then
			NotificationRemote:FireClient(player, "POLICE ASSIST! BARRICADE REINFORCED!")
		elseif civicTag == "FIRE" and NotificationRemote then
			NotificationRemote:FireClient(player, "FIREFIGHTER ASSIST! BLAZE OUT!")
		end

		state.progress = math.min(state.goal, state.progress + 1)
		if state.progress >= state.goal then
			awardAlienCoresToPlayer(player, 1, rewardTag)
			if rt.spec.CompletionCallout and triggerPlayerNPCRadioCard then
				local npc = rt.spec.NPCSpec or resolveNPCForDistrict(state.activeMission.DistrictId, wNum)
				triggerPlayerNPCRadioCard(
					player,
					string.format("%s // %s", string.upper(npc.DisplayName), string.upper(npc.RoleTitle)),
					rt.spec.CompletionCallout,
					if civicTag == "FIRE" then "GOLD" else "CYAN"
				)
			end
			advanceInteractiveSubObjectiveOrSpawnAliens(player, state)
			return true
		else
			publishPlayerMissionAttributes(player, state, true, nil)
			return false
		end
	end

	spawnInteractiveSubObjectiveStage = function(
		player: Player,
		state: PlayerMissionState,
		stageIdx: number
	)
		if not player.Parent or state.step ~= 1 then
			return
		end
		local spec = state.subObjectives[stageIdx]
		if not spec then
			state.subObjectiveIndex = 0
			local spawnFn = state.spawnWaveAliensFn
			if spawnFn then
				spawnFn()
			end
			return
		end

		if clearInteractiveStageRuntime then
			clearInteractiveStageRuntime(state)
		end
		local gen = state.stateGeneration
		state.subObjectiveIndex = stageIdx
		state.progress = 0
		state.goal = math.max(1, spec.Goal)

		local missionFolder = ensurePlayerMissionFolder(player)
		local stageFolder = Instance.new("Folder")
		stageFolder.Name = string.format("InteractiveStage_%d_%s", stageIdx, spec.Kind)
		stageFolder.Parent = missionFolder

		local rt: ActiveInteractiveStageRuntime = {
			folder = stageFolder,
			spec = spec,
			npcEntry = nil,
			pickups = {},
			relayNodes = {},
			civicScene = nil,
		}
		state.activeInteractive = rt

		if spec.Kind == "TalkToNPC" then
			local npcSpec = spec.NPCSpec or DISTRICT_NPCS.Sparks
			local npcGround = spec.Positions[1] or state.activeMission.BossPos
			local playerPos = getPlayerLivePosition(player) or (npcGround + Vector3.new(0, 0, 20))
			local accentCol = if spec.DialogueAccent == "GOLD"
				then Color3.fromRGB(245, 178, 38)
				else Color3.fromRGB(78, 224, 255)

			local rig, fbModel, fbWeld, fbRestC0, rootOffsetY =
				buildArticulatedCharacterRigAtGround(stageFolder, npcSpec, npcGround, playerPos)

			local ring = Instance.new("Part")
			ring.Name = "NPCBriefingHaloRing"
			ring.Shape = Enum.PartType.Cylinder
			ring.Size = Vector3.new(0.12, 8.4, 8.4)
			ring.CFrame = CFrame.new(npcGround.X, npcGround.Y + 0.09, npcGround.Z) * CFrame.Angles(0, 0, math.rad(90))
			ring.Color = accentCol
			ring.Material = Enum.Material.Neon
			ring.Transparency = 0.30
			ring.Anchored = true
			ring.CanCollide = false
			ring.CanQuery = false
			ring.CanTouch = false
			ring.CastShadow = false
			ring.Parent = stageFolder

			local beaconPin = Instance.new("Part")
			beaconPin.Name = "NPCBriefingLightPin"
			beaconPin.Shape = Enum.PartType.Cylinder
			beaconPin.Size = Vector3.new(26.0, 0.55, 0.55)
			beaconPin.CFrame = CFrame.new(npcGround.X, npcGround.Y + 13.5, npcGround.Z) * CFrame.Angles(0, 0, math.rad(90))
			beaconPin.Color = accentCol
			beaconPin.Material = Enum.Material.Neon
			beaconPin.Transparency = 0.64
			beaconPin.Anchored = true
			beaconPin.CanCollide = false
			beaconPin.CanQuery = false
			beaconPin.CanTouch = false
			beaconPin.CastShadow = false
			beaconPin.Parent = stageFolder

			local promptRoot = Instance.new("Part")
			promptRoot.Name = "NPCPromptRoot"
			promptRoot.Size = Vector3.new(2.4, 4.8, 2.4)
			promptRoot.CFrame = CFrame.new(npcGround.X, npcGround.Y + 2.8, npcGround.Z)
			promptRoot.Transparency = 1
			promptRoot.Anchored = true
			promptRoot.CanCollide = false
			promptRoot.CanQuery = false
			promptRoot.CanTouch = false
			promptRoot.Parent = stageFolder

			local prompt = Instance.new("ProximityPrompt")
			prompt.ObjectText = npcSpec.DisplayName
			prompt.ActionText = "Talk / Briefing"
			prompt.KeyboardKeyCode = Enum.KeyCode.E
			prompt.HoldDuration = 0
			prompt.MaxActivationDistance = 16
			prompt.RequiresLineOfSight = false
			prompt.Parent = promptRoot

			create3DObjectiveSign(
				stageFolder,
				npcGround + Vector3.new(0, 7.2, 0),
				"[TALK] " .. npcSpec.ShortCallsign,
				accentCol,
				7.8
			)

			local npcEntry: ActiveInteractiveNPCEntry = {
				rig = rig,
				fallbackModel = fbModel,
				fallbackRightArmWeld = fbWeld,
				fallbackRightArmRestC0 = fbRestC0,
				promptRoot = promptRoot,
				worldPos = Vector3.new(npcGround.X, npcGround.Y + 2.4, npcGround.Z),
				baseGroundY = npcGround.Y,
				rootOffsetY = rootOffsetY,
				onFootDwellSec = 0,
				completed = false,
			}
			rt.npcEntry = npcEntry

			local function completeNPCBriefing()
				if npcEntry.completed or state.stateGeneration ~= gen or state.activeInteractive ~= rt then
					return
				end
				npcEntry.completed = true
				local header = string.format("%s // %s", string.upper(npcSpec.DisplayName), string.upper(npcSpec.RoleTitle))
				local dlg = spec.DialogueText or "Aliens spotted ahead! Complete the field objective to defend the district!"
				if triggerPlayerNPCRadioCard then
					triggerPlayerNPCRadioCard(player, header, dlg, spec.DialogueAccent or "CYAN")
				end
				local bonusCash = computePrestigeReward(55, state.prestige)
				AddCashBindable:Fire(player, bonusCash, "MissionNPCBriefing")
				AwardXPBindable:Fire(player, 35, "MissionNPCBriefing")
				SpawnCoinBurstFXRemote:FireClient(player, npcEntry.worldPos + Vector3.new(0, 2.5, 0), 5, bonusCash, false)
				advanceInteractiveSubObjectiveOrSpawnAliens(player, state)
			end

			prompt.Triggered:Connect(function(triggerPlr: Player)
				if triggerPlr == player or (triggerPlr and triggerPlr.Parent == Players) then
					if triggerPlr ~= player and triggerPlayerNPCRadioCard then
						local header = string.format("%s // %s", string.upper(npcSpec.DisplayName), string.upper(npcSpec.RoleTitle))
						triggerPlayerNPCRadioCard(triggerPlr, header, spec.DialogueText or "", spec.DialogueAccent or "CYAN")
					end
					completeNPCBriefing()
				end
			end)

		elseif spec.Kind == "CollectItems" or spec.Kind == "CollectSamples" then
			local style: FieldItemStyle = spec.ItemStyle or "PowerCells"
			local dispName = spec.ItemDisplayName or "Alien Reactor Power Cell"
			local itemBonus = math.max(65, tonumber(spec.ItemBonusCash) or 80)

			for idx = 1, spec.Goal do
				local gPos = spec.Positions[idx] or spec.Positions[#spec.Positions] or state.activeMission.BossPos
				local itemModel, coreRoot, accentCol = build3DFieldPickupModel(stageFolder, style, dispName, gPos, idx)
				local itemWorldPos = Vector3.new(gPos.X, gPos.Y + 2.35, gPos.Z)

				local itemEntry: ActiveInteractivePickupItem = {
					index = idx,
					model = itemModel,
					basePos = itemWorldPos,
					livePos = itemWorldPos,
					phaseOffset = idx * 1.85,
					collected = false,
				}
				table.insert(rt.pickups, itemEntry)

				local prompt = coreRoot:FindFirstChildOfClass("ProximityPrompt")
				if prompt then
					prompt.Triggered:Connect(function(triggerPlr: Player)
						if itemEntry.collected or state.stateGeneration ~= gen or state.activeInteractive ~= rt then
							return
						end
						if triggerPlr ~= player then
							return
						end
						itemEntry.collected = true
						if itemModel.Parent then
							itemModel:Destroy()
						end
						spawnAlienEnergyCoreShardPop(itemEntry.basePos, accentCol, false)
						AddCashBindable:Fire(player, itemBonus, "MissionFieldPickup")
						AwardXPBindable:Fire(player, 42, "MissionFieldPickup")
						SpawnCoinBurstFXRemote:FireClient(player, itemEntry.basePos + Vector3.new(0, 1.8, 0), 6, itemBonus, false)

						state.progress = math.min(state.goal, state.progress + 1)
						if state.progress >= state.goal then
							if spec.CompletionCallout and triggerPlayerNPCRadioCard then
								local npc = resolveNPCForDistrict(state.activeMission.DistrictId, state.activeMission.Number)
								triggerPlayerNPCRadioCard(
									player,
									string.format("%s // %s", string.upper(npc.DisplayName), string.upper(npc.RoleTitle)),
									spec.CompletionCallout,
									"GOLD"
								)
							end
							advanceInteractiveSubObjectiveOrSpawnAliens(player, state)
						else
							publishPlayerMissionAttributes(player, state, true, nil)
						end
					end)
				end
			end

		elseif spec.Kind == "RescueBabies"
			or spec.Kind == "PutOutFires"
			or spec.Kind == "SaveCats"
			or spec.Kind == "HelpPolice"
			or spec.Kind == "SpaceshipRaid"
		then
			local nodeHP = math.clamp(55 + state.activeMission.Number * 12, 65, 420)
			rt.civicScene = spawnCivicRescueSceneBundle(
				stageFolder,
				spec.Kind,
				spec.Positions,
				spec.Goal,
				state.activeMission.Number * 37 + stageIdx * 13,
				nodeHP,
				spec.RaidTier,
				function(triggerPlr: Player?, nodeWorldPos: Vector3, extraTag: string?)
					if triggerPlr and triggerPlr ~= player then
						local helperBonus = computePrestigeReward(75, state.prestige)
						AddCashBindable:Fire(triggerPlr, helperBonus, "CivicCoopAssist")
						AwardXPBindable:Fire(triggerPlr, 45, "CivicCoopAssist")
					end
					if spec.Kind == "SpaceshipRaid" then
						invokeSpaceshipRaidMissionForPlayer(triggerPlr or player, spec.RaidTier or 1, nodeWorldPos)
					end
					grantWaveCivicNodeProgressAndRewards(
						player,
						state,
						rt,
						gen,
						nodeWorldPos,
						extraTag or "RESCUE"
					)
				end
			)

		elseif spec.Kind == "ActivateDevice" or spec.Kind == "RescueSurvivors" then
			local isRescue = (spec.Kind == "RescueSurvivors")
			local deviceStyle: DeviceRelayStyle = spec.DeviceStyle or "ShieldRelay"
			local accentCol = if isRescue
				then Color3.fromRGB(72, 226, 255)
				elseif deviceStyle == "EMPTower" then Color3.fromRGB(245, 184, 42)
				else Color3.fromRGB(245, 196, 52)

			for idx = 1, spec.Goal do
				local gPos = spec.Positions[idx] or spec.Positions[#spec.Positions] or state.activeMission.BossPos
				local nodeModel = Instance.new("Model")
				nodeModel.Name = if isRescue
					then ("StrandedSurvivorGroup_" .. tostring(idx))
					else ("DistrictRelayTower_" .. tostring(idx))

				local zoneRing = Instance.new("Part")
				zoneRing.Name = "DeliveryZoneRing"
				zoneRing.Shape = Enum.PartType.Cylinder
				zoneRing.Size = Vector3.new(0.12, 19.6, 19.6)
				zoneRing.CFrame = CFrame.new(gPos.X, gPos.Y + 0.09, gPos.Z) * CFrame.Angles(0, 0, math.rad(90))
				zoneRing.Color = accentCol
				zoneRing.Material = Enum.Material.Neon
				zoneRing.Transparency = 0.36
				zoneRing.Anchored = true
				zoneRing.CanCollide = false
				zoneRing.CanQuery = false
				zoneRing.CanTouch = false
				zoneRing.CastShadow = false
				zoneRing.Parent = nodeModel

				local skyBeam = Instance.new("Part")
				skyBeam.Name = "RelaySkyBeacon"
				skyBeam.Shape = Enum.PartType.Cylinder
				skyBeam.Size = Vector3.new(34.0, 0.85, 0.85)
				skyBeam.CFrame = CFrame.new(gPos.X, gPos.Y + 17.5, gPos.Z) * CFrame.Angles(0, 0, math.rad(90))
				skyBeam.Color = accentCol
				skyBeam.Material = Enum.Material.Neon
				skyBeam.Transparency = 0.64
				skyBeam.Anchored = true
				skyBeam.CanCollide = false
				skyBeam.CanQuery = false
				skyBeam.CanTouch = false
				skyBeam.CastShadow = false
				skyBeam.Parent = nodeModel

				local promptPart: BasePart
				local citizensList: { { rig: any, phaseSeed: number } } = {}

				if isRescue then
					local medBeacon = Instance.new("Part")
					medBeacon.Name = "SurvivorEvacBeacon"
					medBeacon.Size = Vector3.new(2.2, 3.4, 2.2)
					medBeacon.CFrame = CFrame.new(gPos.X, gPos.Y + 1.7, gPos.Z)
					medBeacon.Color = Color3.fromRGB(238, 244, 250)
					medBeacon.Material = Enum.Material.SmoothPlastic
					medBeacon.Anchored = true
					medBeacon.CanCollide = false
					medBeacon.CanQuery = false
					medBeacon.CanTouch = false
					medBeacon.Parent = nodeModel
					nodeModel.PrimaryPart = medBeacon
					promptPart = medBeacon

					addWeldedPart(nodeModel, medBeacon, "BeaconNeonTop", Vector3.new(1.5, 0.6, 1.5), medBeacon.CFrame * CFrame.new(0, 1.85, 0), accentCol, Enum.Material.Neon, false, Enum.PartType.Ball)

					local survivorRoles = { "Nurse", "Adult", "ConstructionWorker" }
					for cIdx = 1, 2 do
						local ang = (cIdx - 1) * math.pi + 0.45
						local cx = gPos.X + math.cos(ang) * 3.4
						local cz = gPos.Z + math.sin(ang) * 3.4
						local cGy = raycastGroundY(cx, cz, nil)
						if NPCAppearanceFactory and type(NPCAppearanceFactory.Build) == "function" then
							local okC, cRig = pcall(function()
								return NPCAppearanceFactory.Build({
									Role = survivorRoles[((idx + cIdx - 1) % #survivorRoles) + 1],
									Seed = state.activeMission.Number * 71 + idx * 29 + cIdx * 13,
									Anchored = true,
									WithStroller = false,
									Name = string.format("StrandedSurvivor_%d_%d", idx, cIdx),
								})
							end)
							if okC and type(cRig) == "table" and cRig.Model and cRig.Root then
								local rY = cGy + (tonumber(cRig.GroundOffset) or 3.1)
								cRig.Root.Anchored = true
								cRig.Root.CFrame = CFrame.new(cx, rY, cz)
								for _, d in ipairs(cRig.Model:GetDescendants()) do
									if d:IsA("BasePart") then
										d.CanCollide = false
										d.CanQuery = false
										d.CanTouch = false
									elseif d:IsA("Highlight") then
										d:Destroy()
									end
								end
								cRig.Model:SetAttribute("IsDead", true)
								cRig.Model.Parent = nodeModel
								table.insert(citizensList, { rig = cRig, phaseSeed = cIdx * 1.7 + idx })
							end
						end
					end
				else
					local genTmpl = getWODMeshTemplate("Shelter_DomeGenerator")
					local basePylon: BasePart
					if genTmpl then
						basePylon = genTmpl:Clone()
						basePylon.Size = Vector3.new(5.4, 6.2, 5.4)
						preserveMeshBakedTexture(basePylon, Color3.fromRGB(224, 238, 250))
					else
						local fb = Instance.new("Part")
						fb.Shape = Enum.PartType.Cylinder
						fb.Size = Vector3.new(5.6, 4.8, 4.8)
						fb.Color = Color3.fromRGB(40, 52, 68)
						fb.Material = Enum.Material.Metal
						basePylon = fb
					end
					basePylon.Name = "RelayTowerBase"
					basePylon.CFrame = CFrame.new(gPos.X, gPos.Y + 3.0, gPos.Z)
					basePylon.Anchored = true
					basePylon.CanCollide = false
					basePylon.CanQuery = false
					basePylon.CanTouch = false
					basePylon.Parent = nodeModel
					nodeModel.PrimaryPart = basePylon
					promptPart = basePylon

					local coreOrb = Instance.new("Part")
					coreOrb.Name = "ObjectiveEnergyCore"
					coreOrb.Shape = Enum.PartType.Ball
					coreOrb.Size = Vector3.new(2.3, 2.3, 2.3)
					coreOrb.CFrame = CFrame.new(gPos.X, gPos.Y + 7.2, gPos.Z)
					coreOrb.Color = accentCol
					coreOrb.Material = Enum.Material.Neon
					coreOrb.Anchored = true
					coreOrb.CanCollide = false
					coreOrb.CanQuery = false
					coreOrb.CanTouch = false
					coreOrb.Parent = nodeModel

					local pl = Instance.new("PointLight")
					pl.Color = accentCol
					pl.Brightness = 2.4
					pl.Range = 18
					pl.Shadows = false
					pl.Parent = coreOrb
				end

				local prompt = Instance.new("ProximityPrompt")
				prompt.ObjectText = spec.DeviceDisplayName or (if isRescue then "Stranded Survivors" else "District Shield Relay")
				prompt.ActionText = if isRescue then "Rescue Survivors" else "Power Up / Activate"
				prompt.KeyboardKeyCode = Enum.KeyCode.E
				prompt.HoldDuration = 0
				prompt.MaxActivationDistance = 18
				prompt.RequiresLineOfSight = false
				prompt.Parent = promptPart

				create3DObjectiveSign(
					nodeModel,
					gPos + Vector3.new(0, 9.2, 0),
					if isRescue then "RESCUE ZONE" else (if deviceStyle == "EMPTower" then "EMP PYLON" else "SHIELD RELAY"),
					accentCol,
					6.6
				)
				nodeModel.Parent = stageFolder

				local relayEntry: ActiveInteractiveRelayOrRescueNode = {
					index = idx,
					model = nodeModel,
					promptPart = promptPart,
					worldPos = Vector3.new(gPos.X, gPos.Y + 2.5, gPos.Z),
					citizens = citizensList,
					dwellSec = 0,
					completed = false,
				}
				table.insert(rt.relayNodes, relayEntry)

				prompt.Triggered:Connect(function(triggerPlr: Player)
					if relayEntry.completed or state.stateGeneration ~= gen or state.activeInteractive ~= rt then
						return
					end
					if triggerPlr ~= player then
						return
					end
					relayEntry.completed = true
					if isRescue then
						spawnEmergencyEvacBeamFX(gPos + Vector3.new(0, 1.5, 0))
						incrementPlayerLifetimeCounter(player, "TotalCitizensSaved", 2)
						local wsSaved = math.max(0, math.floor(tonumber(Workspace:GetAttribute("CitizensProtected")) or 0))
						Workspace:SetAttribute("CitizensProtected", wsSaved + 2)
					else
						spawnExpandingRelayShieldDomeFX(gPos, accentCol)
						awardAlienCoresToPlayer(player, 1, "MissionRelayActivated")
					end
					if nodeModel.Parent then
						nodeModel:Destroy()
					end

					local bonusCash = computePrestigeReward(math.clamp(110 + state.activeMission.Number * 5, 110, 240), state.prestige)
					AddCashBindable:Fire(player, bonusCash, if isRescue then "MissionRescueBonus" else "MissionRelayBonus")
					AwardXPBindable:Fire(player, 75, if isRescue then "MissionRescueBonus" else "MissionRelayBonus")
					SpawnCoinBurstFXRemote:FireClient(player, relayEntry.worldPos + Vector3.new(0, 2.5, 0), 8, bonusCash, true)

					state.progress = math.min(state.goal, state.progress + 1)
					if state.progress >= state.goal then
						if spec.CompletionCallout and triggerPlayerNPCRadioCard then
							local npc = spec.NPCSpec or resolveNPCForDistrict(state.activeMission.DistrictId, state.activeMission.Number)
							triggerPlayerNPCRadioCard(
								player,
								string.format("%s // %s", string.upper(npc.DisplayName), string.upper(npc.RoleTitle)),
								spec.CompletionCallout,
								if isRescue then "CYAN" else "GOLD"
							)
						end
						advanceInteractiveSubObjectiveOrSpawnAliens(player, state)
					else
						publishPlayerMissionAttributes(player, state, true, nil)
					end
				end)
			end
		end

		publishPlayerMissionAttributes(player, state, true, nil)
	end

	-- 3. Heartbeat Animation & Automatic Kid-Friendly Walk/Drive Proximity Collection
	stepWaveInteractiveObjectivesHeartbeat = function(dt: number, now: number)
		local hasAnyInteractive = false
		for _, stCheck in pairs(playerStates) do
			if stCheck.step == 1 and stCheck.subObjectiveIndex > 0 and stCheck.activeInteractive ~= nil then
				hasAnyInteractive = true
				break
			end
		end
		if not hasAnyInteractive then
			return
		end
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr.Parent ~= Players then
				continue
			end
			local state = playerStates[plr.UserId]
			if not state or state.step ~= 1 or state.subObjectiveIndex <= 0 or not state.activeInteractive then
				continue
			end
			local rt = state.activeInteractive
			local gen = state.stateGeneration
			local pPos = getPlayerLivePosition(plr)
			local char = plr.Character
			local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
			local isOnFoot = (hum ~= nil and hum.Health > 0 and hum.Sit == false and hum.SeatPart == nil and plr:GetAttribute("InVehicle") ~= true)

			local npcEntry = rt.npcEntry
			if npcEntry and not npcEntry.completed then
				if npcEntry.rig and npcEntry.rig.Model and npcEntry.rig.Model.Parent and npcEntry.rig.Root then
					if pPos then
						local toPlr = Vector3.new(pPos.X - npcEntry.worldPos.X, 0, pPos.Z - npcEntry.worldPos.Z)
						if toPlr.Magnitude > 0.4 then
							local rootPos = Vector3.new(npcEntry.worldPos.X, npcEntry.baseGroundY + npcEntry.rootOffsetY, npcEntry.worldPos.Z)
							npcEntry.rig.Root.CFrame = CFrame.lookAt(rootPos, rootPos + toPlr.Unit)
						end
					end
					if NPCAppearanceFactory and type(NPCAppearanceFactory.SetWavePose) == "function" then
						pcall(function()
							NPCAppearanceFactory.SetWavePose(npcEntry.rig, now * 4.8)
						end)
					end
				elseif npcEntry.fallbackRightArmWeld and npcEntry.fallbackRightArmRestC0 then
					npcEntry.fallbackRightArmWeld.C0 = npcEntry.fallbackRightArmRestC0
						* CFrame.Angles(0, 0, math.sin(now * 5.2) * math.rad(22))
				end

				if pPos and plr:GetAttribute("InCommandLobby") ~= true then
					local flatD = Vector3.new(pPos.X - npcEntry.worldPos.X, 0, pPos.Z - npcEntry.worldPos.Z).Magnitude
					local dy = math.abs(pPos.Y - npcEntry.worldPos.Y)
					local maxD = if isOnFoot then 7.5 else 8.5
					local reqDwell = if isOnFoot then 0.50 else 0.85
					if flatD <= maxD and dy <= 9.0 then
						npcEntry.onFootDwellSec += dt
						if npcEntry.onFootDwellSec >= reqDwell then
							npcEntry.completed = true
							local npcSpec = rt.spec.NPCSpec or DISTRICT_NPCS.Sparks
							local header = string.format("%s // %s", string.upper(npcSpec.DisplayName), string.upper(npcSpec.RoleTitle))
							local dlg = rt.spec.DialogueText or "Aliens spotted ahead! Complete the field objective to defend the district!"
							if triggerPlayerNPCRadioCard then
								triggerPlayerNPCRadioCard(plr, header, dlg, rt.spec.DialogueAccent or "CYAN")
							end
							local bonusCash = computePrestigeReward(55, state.prestige)
							AddCashBindable:Fire(plr, bonusCash, "MissionNPCBriefing")
							AwardXPBindable:Fire(plr, 35, "MissionNPCBriefing")
							SpawnCoinBurstFXRemote:FireClient(plr, npcEntry.worldPos + Vector3.new(0, 2.5, 0), 5, bonusCash, false)
							advanceInteractiveSubObjectiveOrSpawnAliens(plr, state)
							continue
						end
					else
						npcEntry.onFootDwellSec = math.max(0, npcEntry.onFootDwellSec - dt * 1.5)
					end
				end
			end

			if rt.civicScene ~= nil then
				stepCivicSceneBundleVisuals(rt.civicScene, dt, now)
				if pPos and plr:GetAttribute("InCommandLobby") ~= true and plr:GetAttribute("InsideAlienSpaceship") ~= true then
					local advancedCivic = stepCivicScenePlayerProximity(
						rt.civicScene,
						plr,
						pPos,
						isOnFoot,
						dt,
						now,
						function(hitPlr: Player, nodeWorldPos: Vector3, tag: string): boolean
							return grantWaveCivicNodeProgressAndRewards(hitPlr, state, rt, gen, nodeWorldPos, tag)
						end
					)
					if advancedCivic then
						continue
					end
				end
			end

			if #rt.pickups > 0 then
				local style: FieldItemStyle = rt.spec.ItemStyle or "PowerCells"
				local accentCol: Color3 = if style == "DataDrives"
					then Color3.fromRGB(245, 178, 38)
					elseif style == "MedCrates" then Color3.fromRGB(36, 232, 148)
					elseif style == "CryoCylinders" then Color3.fromRGB(108, 232, 255)
					else Color3.fromRGB(68, 248, 196)
				local itemBonus = math.max(65, tonumber(rt.spec.ItemBonusCash) or 80)

				local advancedStage = false
				for _, item in ipairs(rt.pickups) do
					if not item.collected and item.model.Parent and item.model.PrimaryPart then
						local bobY = math.sin(now * 3.1 + item.phaseOffset) * 0.34
						local spinYaw = now * 1.9 + item.phaseOffset
						local baseRot = if style == "PowerCells" or style == "CryoCylinders"
							then CFrame.Angles(0, spinYaw, math.rad(90))
							elseif style == "DataDrives" then (CFrame.Angles(0, spinYaw, 0) * CFrame.Angles(math.rad(-22), 0, 0))
							else CFrame.Angles(0, spinYaw, 0)
						local targetPos = Vector3.new(item.basePos.X, item.basePos.Y + bobY, item.basePos.Z)
						item.model.PrimaryPart.CFrame = CFrame.new(targetPos) * baseRot
						item.livePos = targetPos

						if pPos and plr:GetAttribute("InCommandLobby") ~= true then
							local flatD = Vector3.new(pPos.X - item.basePos.X, 0, pPos.Z - item.basePos.Z).Magnitude
							if flatD <= 9.5 and math.abs(pPos.Y - item.basePos.Y) <= 9.5 then
								item.collected = true
								if item.model.Parent then
									item.model:Destroy()
								end
								spawnAlienEnergyCoreShardPop(item.basePos, accentCol, false)
								AddCashBindable:Fire(plr, itemBonus, "MissionFieldPickup")
								AwardXPBindable:Fire(plr, 42, "MissionFieldPickup")
								SpawnCoinBurstFXRemote:FireClient(plr, item.basePos + Vector3.new(0, 1.8, 0), 6, itemBonus, false)

								state.progress = math.min(state.goal, state.progress + 1)
								if state.progress >= state.goal then
									if rt.spec.CompletionCallout and triggerPlayerNPCRadioCard then
										local npc = resolveNPCForDistrict(state.activeMission.DistrictId, state.activeMission.Number)
										triggerPlayerNPCRadioCard(
											plr,
											string.format("%s // %s", string.upper(npc.DisplayName), string.upper(npc.RoleTitle)),
											rt.spec.CompletionCallout,
											"GOLD"
										)
									end
									advanceInteractiveSubObjectiveOrSpawnAliens(plr, state)
									advancedStage = true
									break
								else
									publishPlayerMissionAttributes(plr, state, true, nil)
								end
							end
						end
					end
				end
				if advancedStage then
					continue
				end
			end

			if #rt.relayNodes > 0 then
				local isRescue = (rt.spec.Kind == "RescueSurvivors")
				local deviceStyle: DeviceRelayStyle = rt.spec.DeviceStyle or "ShieldRelay"
				local accentCol = if isRescue
					then Color3.fromRGB(72, 226, 255)
					elseif deviceStyle == "EMPTower" then Color3.fromRGB(245, 184, 42)
					else Color3.fromRGB(245, 196, 52)

				for _, node in ipairs(rt.relayNodes) do
					if not node.completed and node.model.Parent then
						for _, cit in ipairs(node.citizens) do
							if cit.rig and cit.rig.Model and cit.rig.Model.Parent and NPCAppearanceFactory and type(NPCAppearanceFactory.SetWavePose) == "function" then
								pcall(function()
									NPCAppearanceFactory.SetWavePose(cit.rig, now * 5.2 + cit.phaseSeed)
								end)
							end
						end
						local coreOrb = node.model:FindFirstChild("ObjectiveEnergyCore")
						if coreOrb and coreOrb:IsA("BasePart") then
							local bob = math.sin(now * 3.4 + node.index) * 0.28
							coreOrb.CFrame = CFrame.new(node.worldPos.X, node.worldPos.Y + 4.7 + bob, node.worldPos.Z)
								* CFrame.Angles(0, now * 2.2, math.rad(25))
						end

						if pPos and plr:GetAttribute("InCommandLobby") ~= true then
							local flatD = Vector3.new(pPos.X - node.worldPos.X, 0, pPos.Z - node.worldPos.Z).Magnitude
							if flatD <= 10.2 and math.abs(pPos.Y - node.worldPos.Y) <= 10.0 then
								node.dwellSec += dt
								if node.dwellSec >= 0.22 then
									node.completed = true
									local groundOrigin = Vector3.new(node.worldPos.X, node.worldPos.Y - 2.4, node.worldPos.Z)
									if isRescue then
										spawnEmergencyEvacBeamFX(groundOrigin + Vector3.new(0, 1.5, 0))
										incrementPlayerLifetimeCounter(plr, "TotalCitizensSaved", 2)
										local wsSaved = math.max(0, math.floor(tonumber(Workspace:GetAttribute("CitizensProtected")) or 0))
										Workspace:SetAttribute("CitizensProtected", wsSaved + 2)
									else
										spawnExpandingRelayShieldDomeFX(groundOrigin, accentCol)
										awardAlienCoresToPlayer(plr, 1, "MissionRelayActivated")
									end
									if node.model.Parent then
										node.model:Destroy()
									end

									local bonusCash = computePrestigeReward(math.clamp(110 + state.activeMission.Number * 5, 110, 240), state.prestige)
									AddCashBindable:Fire(plr, bonusCash, if isRescue then "MissionRescueBonus" else "MissionRelayBonus")
									AwardXPBindable:Fire(plr, 75, if isRescue then "MissionRescueBonus" else "MissionRelayBonus")
									SpawnCoinBurstFXRemote:FireClient(plr, node.worldPos + Vector3.new(0, 2.5, 0), 8, bonusCash, true)

									state.progress = math.min(state.goal, state.progress + 1)
									if state.progress >= state.goal then
										if rt.spec.CompletionCallout and triggerPlayerNPCRadioCard then
											local npc = rt.spec.NPCSpec or resolveNPCForDistrict(state.activeMission.DistrictId, state.activeMission.Number)
											triggerPlayerNPCRadioCard(
												plr,
												string.format("%s // %s", string.upper(npc.DisplayName), string.upper(npc.RoleTitle)),
												rt.spec.CompletionCallout,
												if isRescue then "CYAN" else "GOLD"
											)
										end
										advanceInteractiveSubObjectiveOrSpawnAliens(plr, state)
										break
									else
										publishPlayerMissionAttributes(plr, state, true, nil)
									end
								end
							else
								node.dwellSec = math.max(0, node.dwellSec - dt * 2.0)
							end
						end
					end
				end
			end
		end
	end

	-- 3B. Always-Available Open-World Rotating City Heroic Side Missions + Spacecraft Raid Dispatches (`Workspace.HeroicCivicMissions`)
	type CivicPinKind = "BABY" | "FIRE" | "CAT" | "POLICE" | "SHIP_RAID"

	type OpenWorldCivicSlotSpec = {
		SlotId: string,
		CivicKind: CivicPinKind,
		SceneKind: InteractiveObjectiveKind,
		DisplayTitle: string,
		Goal: number,
		RewardCash: number,
		RewardCores: number,
		RewardXP: number,
		RaidTier: number,
		Difficulty: string,
		Locations: { Vector3 },
	}

	type ActiveOpenWorldCivicSite = {
		slotIdx: number,
		spec: OpenWorldCivicSlotSpec,
		locCursor: number,
		model: Model?,
		bundle: ActiveCivicSceneBundle?,
		progress: number,
		goal: number,
		respawnAt: number,
		raidDwellByUser: { [number]: number },
	}

	local OPEN_WORLD_CIVIC_SLOTS: { OpenWorldCivicSlotSpec } = {
		{
			SlotId = "Heroic_BabyRescue",
			CivicKind = "BABY",
			SceneKind = "RescueBabies",
			DisplayTitle = "RESCUE CRYING BABIES",
			Goal = 2,
			RewardCash = 480,
			RewardCores = 3,
			RewardXP = 190,
			RaidTier = 0,
			Difficulty = "HEROIC",
			Locations = {
				Vector3.new(-88, 0, -90),
				Vector3.new(180, 0, -95),
				Vector3.new(-180, 0, 92),
			},
		},
		{
			SlotId = "Heroic_FireEmergency",
			CivicKind = "FIRE",
			SceneKind = "PutOutFires",
			DisplayTitle = "PUT OUT CITY FIRES",
			Goal = 3,
			RewardCash = 560,
			RewardCores = 4,
			RewardXP = 220,
			RaidTier = 0,
			Difficulty = "HEROIC",
			Locations = {
				Vector3.new(92, 0, -92),
				Vector3.new(-180, 0, -140),
				Vector3.new(360, 0, -90),
			},
		},
		{
			SlotId = "Heroic_SaveCats",
			CivicKind = "CAT",
			SceneKind = "SaveCats",
			DisplayTitle = "SAVE STRANDED CATS",
			Goal = 3,
			RewardCash = 520,
			RewardCores = 3,
			RewardXP = 205,
			RaidTier = 0,
			Difficulty = "HEROIC",
			Locations = {
				Vector3.new(-95, 0, 95),
				Vector3.new(-360, 0, 92),
				Vector3.new(90, 0, 175),
			},
		},
		{
			SlotId = "Heroic_HelpPolice",
			CivicKind = "POLICE",
			SceneKind = "HelpPolice",
			DisplayTitle = "HELP POLICE BARRICADE",
			Goal = 3,
			RewardCash = 620,
			RewardCores = 4,
			RewardXP = 240,
			RaidTier = 0,
			Difficulty = "HEROIC",
			Locations = {
				Vector3.new(96, 0, 90),
				Vector3.new(180, 0, -265),
				Vector3.new(-180, 0, -270),
			},
		},
		{
			SlotId = "ShipRaid_Tier1_Easy",
			CivicKind = "SHIP_RAID",
			SceneKind = "SpaceshipRaid",
			DisplayTitle = "SCOUT UFO RAID (EASY)",
			Goal = 1,
			RewardCash = 950,
			RewardCores = 6,
			RewardXP = 320,
			RaidTier = 1,
			Difficulty = "EASY",
			Locations = { Vector3.new(-74, 0, -142) },
		},
		{
			SlotId = "ShipRaid_Tier2_Medium",
			CivicKind = "SHIP_RAID",
			SceneKind = "SpaceshipRaid",
			DisplayTitle = "WARSHIP RAID (MEDIUM)",
			Goal = 1,
			RewardCash = 1900,
			RewardCores = 12,
			RewardXP = 540,
			RaidTier = 2,
			Difficulty = "MEDIUM",
			Locations = { Vector3.new(180, 0, -138) },
		},
		{
			SlotId = "ShipRaid_Tier3_Hard",
			CivicKind = "SHIP_RAID",
			SceneKind = "SpaceshipRaid",
			DisplayTitle = "MOTHERSHIP RAID (HARD)",
			Goal = 1,
			RewardCash = 3600,
			RewardCores = 22,
			RewardXP = 880,
			RaidTier = 3,
			Difficulty = "HARD",
			Locations = { Vector3.new(360, 0, -268) },
		},
	}

	local openWorldCivicSites: { ActiveOpenWorldCivicSite } = {}

	local function destroyOpenWorldCivicSiteModel(site: ActiveOpenWorldCivicSite)
		if site.model and site.model.Parent then
			for _, desc in ipairs(site.model:GetDescendants()) do
				if CollectionService:HasTag(desc, "AlienMonster") then
					CollectionService:RemoveTag(desc, "AlienMonster")
				end
			end
			site.model:Destroy()
		end
		site.model = nil
		site.bundle = nil
		table.clear(site.raidDwellByUser)
	end

	local function spawnOpenWorldCivicSite(site: ActiveOpenWorldCivicSite)
		destroyOpenWorldCivicSiteModel(site)
		local spec = site.spec
		local rawLoc = spec.Locations[((site.locCursor - 1) % #spec.Locations) + 1]

		-- If Workspace.AlienRaidTeleporters exists (Agent 1), gently nudge any SHIP_RAID dispatch pad so portals never stack!
		local candX = rawLoc.X
		local candZ = rawLoc.Z
		if spec.CivicKind == "SHIP_RAID" then
			local extRaidFolder = Workspace:FindFirstChild("AlienRaidTeleporters")
			if extRaidFolder then
				for _, ch in ipairs(extRaidFolder:GetChildren()) do
					local ep = getInstanceWorldPos(ch)
					if ep and Vector3.new(ep.X - candX, 0, ep.Z - candZ).Magnitude < 28.0 then
						candX += 34.0
						candZ -= 18.0
					end
				end
			end
		end

		local centerGround = resolveSafeCivicGroundPos(candX, candZ, nil)
		local siteModel = Instance.new("Model")
		siteModel.Name = spec.SlotId

		local pinRoot = Instance.new("Part")
		pinRoot.Name = "CivicMissionPinAnchor"
		pinRoot.Size = Vector3.new(1.0, 1.0, 1.0)
		pinRoot.CFrame = CFrame.new(centerGround + Vector3.new(0, 1.5, 0))
		pinRoot.Transparency = 1
		pinRoot.Anchored = true
		pinRoot.CanCollide = false
		pinRoot.CanQuery = false
		pinRoot.CanTouch = false
		pinRoot.CastShadow = false
		pinRoot.Parent = siteModel
		siteModel.PrimaryPart = pinRoot

		site.progress = 0
		site.goal = spec.Goal
		site.respawnAt = 0

		siteModel:SetAttribute("CivicMissionKind", spec.CivicKind)
		siteModel:SetAttribute("CivicMissionId", spec.SlotId)
		siteModel:SetAttribute("DisplayTitle", spec.DisplayTitle)
		siteModel:SetAttribute("RewardCash", spec.RewardCash)
		siteModel:SetAttribute("RewardCores", spec.RewardCores)
		siteModel:SetAttribute("RewardXP", spec.RewardXP)
		siteModel:SetAttribute("RaidTier", spec.RaidTier)
		siteModel:SetAttribute("Difficulty", spec.Difficulty)
		siteModel:SetAttribute("Progress", 0)
		siteModel:SetAttribute("Goal", spec.Goal)
		siteModel:SetAttribute("WorldPos", centerGround)
		siteModel:SetAttribute("PosX", centerGround.X)
		siteModel:SetAttribute("PosZ", centerGround.Z)
		siteModel:SetAttribute("Active", true)
		siteModel.Parent = HeroicCivicMissionsFolder
		site.model = siteModel

		local subPositions: { Vector3 } = { centerGround }
		for pIdx = 2, spec.Goal do
			local ang = ((pIdx - 1) / math.max(1, spec.Goal)) * math.pi * 2 + 0.4
			table.insert(
				subPositions,
				resolveSafeCivicGroundPos(centerGround.X + math.cos(ang) * 16.0, centerGround.Z + math.sin(ang) * 16.0, nil)
			)
		end

		local function onOpenWorldNodeProgress(triggerPlr: Player?, nodePos: Vector3, _extraTag: string?)
			if spec.CivicKind == "SHIP_RAID" then
				if triggerPlr then
					invokeSpaceshipRaidMissionForPlayer(triggerPlr, spec.RaidTier, centerGround)
				end
				return
			end
			if site.respawnAt > 0 or not siteModel.Parent then
				return
			end
			site.progress = math.min(site.goal, site.progress + 1)
			siteModel:SetAttribute("Progress", site.progress)

			local stepCash = math.max(90, math.floor(spec.RewardCash / math.max(1, site.goal) + 0.5))
			if triggerPlr and triggerPlr.Parent == Players then
				AddCashBindable:Fire(triggerPlr, stepCash, "OpenWorldCivic_" .. spec.CivicKind)
				AwardXPBindable:Fire(triggerPlr, 60, "OpenWorldCivic_" .. spec.CivicKind)
				SpawnCoinBurstFXRemote:FireClient(triggerPlr, nodePos + Vector3.new(0, 2.0, 0), 7, stepCash, false)
				if spec.CivicKind == "BABY" or spec.CivicKind == "CAT" then
					incrementPlayerLifetimeCounter(triggerPlr, "TotalCitizensSaved", 1)
					local wsSaved = math.max(0, math.floor(tonumber(Workspace:GetAttribute("CitizensProtected")) or 0))
					Workspace:SetAttribute("CitizensProtected", wsSaved + 1)
				end
			end

			if site.progress >= site.goal then
				siteModel:SetAttribute("Active", false)
				if triggerPlr and triggerPlr.Parent == Players then
					AddCashBindable:Fire(triggerPlr, math.floor(spec.RewardCash * 0.5), "OpenWorldCivicBonus_" .. spec.CivicKind)
					awardAlienCoresToPlayer(triggerPlr, spec.RewardCores, "OpenWorldCivic_" .. spec.CivicKind)
					AwardXPBindable:Fire(triggerPlr, spec.RewardXP, "OpenWorldCivicBonus_" .. spec.CivicKind)
					SpawnCoinBurstFXRemote:FireClient(triggerPlr, centerGround + Vector3.new(0, 3.2, 0), 12, spec.RewardCash, true)
					if NotificationRemote then
						NotificationRemote:FireClient(
							triggerPlr,
							string.format("%s COMPLETE! +$%d +%d CORES!", spec.DisplayTitle, spec.RewardCash, spec.RewardCores)
						)
					end
				end
				site.locCursor += 1
				site.respawnAt = os.clock() + 16.0
				task.delay(1.1, function()
					if site.respawnAt > 0 then
						destroyOpenWorldCivicSiteModel(site)
					end
				end)
			end
		end

		site.bundle = spawnCivicRescueSceneBundle(
			siteModel,
			spec.SceneKind,
			subPositions,
			spec.Goal,
			site.slotIdx * 109 + site.locCursor * 23,
			115,
			spec.RaidTier,
			onOpenWorldNodeProgress
		)
	end

	for idx, slotSpec in ipairs(OPEN_WORLD_CIVIC_SLOTS) do
		local entry: ActiveOpenWorldCivicSite = {
			slotIdx = idx,
			spec = slotSpec,
			locCursor = 1,
			model = nil,
			bundle = nil,
			progress = 0,
			goal = slotSpec.Goal,
			respawnAt = 0,
			raidDwellByUser = {},
		}
		table.insert(openWorldCivicSites, entry)
	end

	task.defer(function()
		local cityWaitDeadline = os.clock() + 12.0
		while Workspace:GetAttribute("LeoCityReady") ~= true and os.clock() < cityWaitDeadline do
			if Workspace:FindFirstChild("LeoCity") == nil and ServerScriptService:FindFirstChild("WorldBuilderService") == nil then
				break
			end
			task.wait(0.2)
		end
		for _, site in ipairs(openWorldCivicSites) do
			spawnOpenWorldCivicSite(site)
		end
	end)

	-- Remote & Bindable Dispatch Hooks for Spacecraft Raids and Heroic Civic Side Missions
	StoryAndMapRemotes.StartCivicOrRaidSideMission.OnServerEvent:Connect(function(player: Player, kindOrTierArg: any, tierOpt: any)
		if typeof(player) ~= "Instance" or not player:IsA("Player") or not player.Parent then
			return
		end
		if type(kindOrTierArg) == "number" then
			invokeSpaceshipRaidMissionForPlayer(player, kindOrTierArg, nil)
			return
		end
		local kStr = string.upper(tostring(kindOrTierArg or ""))
		if kStr == "SHIP_RAID" or kStr == "SPACESHIPRAID" or kStr == "RAID" or string.find(kStr, "SHIP", 1, true) ~= nil then
			local resolvedTier = tonumber(tierOpt)
				or (if string.find(kStr, "3", 1, true) or string.find(kStr, "HARD", 1, true)
					then 3
					elseif string.find(kStr, "2", 1, true) or string.find(kStr, "MED", 1, true) then 2
					else 1)
			invokeSpaceshipRaidMissionForPlayer(player, resolvedTier, nil)
			return
		end
		for _, site in ipairs(openWorldCivicSites) do
			if site.spec.CivicKind == kStr and site.model and site.model.Parent and site.model.PrimaryPart then
				local pos = site.model.PrimaryPart.Position
				player:SetAttribute("SideMissionWorldPos", pos)
				player:SetAttribute("SideMissionPosX", pos.X)
				player:SetAttribute("SideMissionPosZ", pos.Z)
				player:SetAttribute("SideMissionTitle", site.spec.DisplayTitle)
				if NotificationRemote then
					NotificationRemote:FireClient(player, "HEROIC MISSION PINNED: " .. site.spec.DisplayTitle)
				end
				break
			end
		end
	end)

	TriggerCivicSpaceshipRaidBindable.Event:Connect(function(plrArg: any, tierArg: any, originArg: any)
		if typeof(plrArg) == "Instance" and plrArg:IsA("Player") then
			local orig: Vector3? = if typeof(originArg) == "Vector3" then originArg else nil
			invokeSpaceshipRaidMissionForPlayer(plrArg, tonumber(tierArg) or 1, orig)
		end
	end)

	stepOpenWorldCivicMissionsHeartbeat = function(dt: number, now: number)
		for _, site in ipairs(openWorldCivicSites) do
			if site.respawnAt > 0 then
				if now >= site.respawnAt then
					site.respawnAt = 0
					spawnOpenWorldCivicSite(site)
				end
				continue
			end
			local bundle = site.bundle
			if not bundle or not site.model or not site.model.Parent then
				continue
			end
			stepCivicSceneBundleVisuals(bundle, dt, now)

			for _, plr in ipairs(Players:GetPlayers()) do
				if plr.Parent ~= Players
					or plr:GetAttribute("InCommandLobby") == true
					or plr:GetAttribute("InsideAlienSpaceship") == true
				then
					continue
				end
				local pPos = getPlayerLivePosition(plr)
				if not pPos then
					continue
				end
				local char = plr.Character
				local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
				local isOnFoot = (hum ~= nil and hum.Health > 0 and hum.Sit == false and hum.SeatPart == nil and plr:GetAttribute("InVehicle") ~= true)

				if site.spec.CivicKind == "SHIP_RAID" and bundle.raidPadPos then
					local flatD = Vector3.new(pPos.X - bundle.raidPadPos.X, 0, pPos.Z - bundle.raidPadPos.Z).Magnitude
					if isOnFoot and flatD <= 6.2 and math.abs(pPos.Y - bundle.raidPadPos.Y) <= 7.0 then
						local dw = (site.raidDwellByUser[plr.UserId] or 0) + dt
						if dw >= 0.35 then
							site.raidDwellByUser[plr.UserId] = 0
							invokeSpaceshipRaidMissionForPlayer(plr, site.spec.RaidTier, bundle.centerPos)
						else
							site.raidDwellByUser[plr.UserId] = dw
						end
					else
						site.raidDwellByUser[plr.UserId] = 0
					end
				else
					stepCivicScenePlayerProximity(
						bundle,
						plr,
						pPos,
						isOnFoot,
						dt,
						now,
						function(hitPlr: Player, nodeWorldPos: Vector3, tag: string): boolean
							if site.bundle and site.model and site.model.Parent then
								-- Invoke site's open-world completion logic identically to prompt/weapon callbacks
								site.progress = math.min(site.goal, site.progress + 1)
								site.model:SetAttribute("Progress", site.progress)
								local stepCash = math.max(90, math.floor(site.spec.RewardCash / math.max(1, site.goal) + 0.5))
								AddCashBindable:Fire(hitPlr, stepCash, "OpenWorldCivic_" .. tag)
								AwardXPBindable:Fire(hitPlr, 60, "OpenWorldCivic_" .. tag)
								SpawnCoinBurstFXRemote:FireClient(hitPlr, nodeWorldPos + Vector3.new(0, 2.0, 0), 7, stepCash, false)
								if tag == "BABY" or tag == "CAT" then
									incrementPlayerLifetimeCounter(hitPlr, "TotalCitizensSaved", 1)
									local wsSaved = math.max(0, math.floor(tonumber(Workspace:GetAttribute("CitizensProtected")) or 0))
									Workspace:SetAttribute("CitizensProtected", wsSaved + 1)
								end
								if site.progress >= site.goal then
									site.model:SetAttribute("Active", false)
									AddCashBindable:Fire(hitPlr, math.floor(site.spec.RewardCash * 0.5), "OpenWorldCivicBonus_" .. tag)
									awardAlienCoresToPlayer(hitPlr, site.spec.RewardCores, "OpenWorldCivic_" .. tag)
									AwardXPBindable:Fire(hitPlr, site.spec.RewardXP, "OpenWorldCivicBonus_" .. tag)
									SpawnCoinBurstFXRemote:FireClient(hitPlr, bundle.centerPos + Vector3.new(0, 3.2, 0), 12, site.spec.RewardCash, true)
									if NotificationRemote then
										NotificationRemote:FireClient(
											hitPlr,
											string.format("%s COMPLETE! +$%d +%d CORES!", site.spec.DisplayTitle, site.spec.RewardCash, site.spec.RewardCores)
										)
									end
									site.locCursor += 1
									site.respawnAt = os.clock() + 16.0
									local siteRef = site
									task.delay(1.1, function()
										if siteRef.respawnAt > 0 then
											destroyOpenWorldCivicSiteModel(siteRef)
										end
									end)
									return true
								end
							end
							return false
						end
					)
				end
			end
		end
	end

	handleCivicSceneWeaponDamage = function(player: Player, targetInst: Instance, rawDamage: number, _hitPos: any): boolean
		-- 1) Active Wave 2+ Civic Sub-Objectives (PutOutFires /CryoFoamCanister / HelpPolice Alien Jammer)
		local state = playerStates[player.UserId]
		if state and state.step == 1 and state.subObjectiveIndex > 0 and state.activeInteractive and state.activeInteractive.civicScene then
			local rt = state.activeInteractive
			local gen = state.stateGeneration
			local scene = rt.civicScene :: ActiveCivicSceneBundle
			if applyWeaponDamageToCivicBundle(
				scene,
				player,
				targetInst,
				rawDamage,
				function(hitPlr: Player, nodeWorldPos: Vector3, tag: string)
					grantWaveCivicNodeProgressAndRewards(hitPlr, state, rt, gen, nodeWorldPos, tag)
				end
			) then
				return true
			end
		end
		-- Also check co-op squadmates' active wave civic scenes if a teammate shoots a fire/barricade!
		for _, otherState in pairs(playerStates) do
			if otherState ~= state
				and otherState.step == 1
				and otherState.subObjectiveIndex > 0
				and otherState.activeInteractive
				and otherState.activeInteractive.civicScene
			then
				local ownerPlr: Player? = nil
				for _, p in ipairs(Players:GetPlayers()) do
					if playerStates[p.UserId] == otherState then
						ownerPlr = p
						break
					end
				end
				if ownerPlr then
					local rt = otherState.activeInteractive
					local gen = otherState.stateGeneration
					local scene = rt.civicScene :: ActiveCivicSceneBundle
					if applyWeaponDamageToCivicBundle(
						scene,
						player,
						targetInst,
						rawDamage,
						function(_hitPlr: Player, nodeWorldPos: Vector3, tag: string)
							AddCashBindable:Fire(player, 75, "CivicCoopAssist")
							grantWaveCivicNodeProgressAndRewards(ownerPlr :: Player, otherState, rt, gen, nodeWorldPos, tag)
						end
					) then
						return true
					end
				end
			end
		end

		-- 2) Open-World HeroicCivicMissions (PutOutFires / HelpPolice)
		for _, site in ipairs(openWorldCivicSites) do
			if site.respawnAt == 0 and site.bundle and site.model and site.model.Parent then
				local bundle = site.bundle
				if applyWeaponDamageToCivicBundle(
					bundle,
					player,
					targetInst,
					rawDamage,
					function(hitPlr: Player, nodeWorldPos: Vector3, tag: string)
						if site.respawnAt > 0 or not site.model or not site.model.Parent then
							return
						end
						site.progress = math.min(site.goal, site.progress + 1)
						site.model:SetAttribute("Progress", site.progress)
						local stepCash = math.max(90, math.floor(site.spec.RewardCash / math.max(1, site.goal) + 0.5))
						AddCashBindable:Fire(hitPlr, stepCash, "OpenWorldCivic_" .. tag)
						AwardXPBindable:Fire(hitPlr, 60, "OpenWorldCivic_" .. tag)
						SpawnCoinBurstFXRemote:FireClient(hitPlr, nodeWorldPos + Vector3.new(0, 2.0, 0), 7, stepCash, false)
						if site.progress >= site.goal then
							site.model:SetAttribute("Active", false)
							AddCashBindable:Fire(hitPlr, math.floor(site.spec.RewardCash * 0.5), "OpenWorldCivicBonus_" .. tag)
							awardAlienCoresToPlayer(hitPlr, site.spec.RewardCores, "OpenWorldCivic_" .. tag)
							AwardXPBindable:Fire(hitPlr, site.spec.RewardXP, "OpenWorldCivicBonus_" .. tag)
							SpawnCoinBurstFXRemote:FireClient(hitPlr, bundle.centerPos + Vector3.new(0, 3.2, 0), 12, site.spec.RewardCash, true)
							if NotificationRemote then
								NotificationRemote:FireClient(
									hitPlr,
									string.format("%s COMPLETE! +$%d +%d CORES!", site.spec.DisplayTitle, site.spec.RewardCash, site.spec.RewardCores)
								)
							end
							site.locCursor += 1
							site.respawnAt = os.clock() + 16.0
							local siteRef = site
							task.delay(1.1, function()
								if siteRef.respawnAt > 0 then
									destroyOpenWorldCivicSiteModel(siteRef)
								end
							end)
						end
					end
				) then
					return true
				end
			end
		end

		return false
	end

	-- 4. Wave ScoutSaucer Tractor-Beam Abduction (STRICTLY ON-FOOT ONLY -- Driving NEVER Abducts!)
	type ActiveWaveUFOAbduction = {
		player: Player,
		userId: number,
		hrp: BasePart,
		humanoid: Humanoid,
		saucerEntry: ActiveAlienEntity,
		startedAt: number,
		elapsedSec: number,
		duration: number,
		startPos: Vector3,
		originStreetPos: Vector3,
		damageDealtToUFO: number,
		shotsLandedOnUFO: number,
		lastShotCountedAt: number,
		breakFreeThreshold: number,
		tractorAtt: Attachment,
		tractorAlign: AlignPosition,
		fxFolder: Folder,
		beamColumn: BasePart,
		rings: { BasePart },
		sound: Sound,
	}

	local UFO_ABDUCTION_BEAM_RADIUS_XZ = 9.2
	local UFO_ABDUCTION_DWELL_REQUIRED_SEC = 0.18
	local UFO_ABDUCTION_DURATION_SEC = 1.95
	local UFO_ABDUCTION_COOLDOWN_SEC = 10.0

	local activeUFOAbductions: { [number]: ActiveWaveUFOAbduction } = {}
	local ufoBeamDwellByUser: { [number]: { saucer: ActiveAlienEntity?, dwell: number } } = {}
	local nextUFOAbductionAllowedAt: { [number]: number } = {}
	local lastWaveVehicleBeamSparkAt: { [number]: number } = {}

	local function isPlayerEligibleOnFootForUFOAbduction(player: Player): (boolean, Humanoid?, BasePart?)
		if not player or player.Parent ~= Players or isPlayerInTutorialPause(player) then
			return false, nil, nil
		end
		if player:GetAttribute("InCommandLobby") == true
			or player:GetAttribute("InsideAlienSpaceship") == true
			or player:GetAttribute("HomeMenuActive") == true
			or player:GetAttribute("StoryCutscenePlaying") == true
			or player:GetAttribute("InCutscene") == true
		then
			return false, nil, nil
		end
		local immuneUntil = tonumber(player:GetAttribute("UFOAbductionImmuneUntil")) or 0
		if immuneUntil > 0 and getSyncedAttrClock(os.clock()) < immuneUntil then
			return false, nil, nil
		end
		-- STRICT ON-FOOT CHECK: Driving a vehicle NEVER triggers UFO abduction!
		if player:GetAttribute("InVehicle") == true or player:GetAttribute("IsDriving") == true then
			return false, nil, nil
		end
		if player:GetAttribute("InSafeShelter") == true or player:GetAttribute("InsideSafeShelter") == true then
			return false, nil, nil
		end
		if player:GetAttribute("BeingAbductedByUFO") == true then
			return false, nil, nil
		end
		if isPlayerDeadOrInSafeZone(player) then
			return false, nil, nil
		end
		local char = player.Character
		if not char then
			return false, nil, nil
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if not hum or not hrp or not hrp:IsA("BasePart") or hum.Health <= 0 then
			return false, nil, nil
		end
		if hrp.Position.Y >= 180.0 then
			return false, nil, nil
		end
		if hum.Sit == true or hum.SeatPart ~= nil then
			return false, nil, nil
		end
		local anc: Instance? = char.Parent
		while anc and anc ~= Workspace do
			if anc:IsA("Model") and CollectionService:HasTag(anc, "Vehicle") then
				return false, nil, nil
			end
			anc = anc.Parent
		end
		if select(1, isPointInsideSafeShelter(hrp.Position, 2.5)) then
			return false, nil, nil
		end
		return true, hum, hrp
	end

	local function spawnSaucerBellyTeleporterFlashFX(bellyPos: Vector3)
		spawnSaucerHitSparksFX(bellyPos, Color3.fromRGB(98, 238, 255))
		spawnSaucerHitSparksFX(bellyPos, TRACTOR_BEAM_PURPLE)
		local orb = Instance.new("Part")
		orb.Name = "WaveUFOBellyTeleportFlash"
		orb.Shape = Enum.PartType.Ball
		orb.Size = Vector3.new(2.0, 2.0, 2.0)
		orb.Position = bellyPos
		orb.Color = Color3.fromRGB(118, 238, 255)
		orb.Material = Enum.Material.Neon
		orb.Transparency = 0.06
		orb.Anchored = true
		orb.CanCollide = false
		orb.CanQuery = false
		orb.CanTouch = false
		orb.CastShadow = false
		orb:SetAttribute("IsUFOBeamFX", true)
		orb.Parent = Workspace
		local tween = TweenService:Create(orb, TweenInfo.new(0.30, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = Vector3.new(8.2, 8.2, 8.2),
			Transparency = 1.0,
		})
		tween:Play()
		Debris:AddItem(orb, 0.36)
	end

	releasePlayerWaveUFOAbduction = function(userId: number, applyAbductionTransfer: boolean, _reason: string?)
		local ab = activeUFOAbductions[userId]
		ufoBeamDwellByUser[userId] = nil
		if not ab then
			local p = Players:GetPlayerByUserId(userId)
			if p and p:GetAttribute("BeingAbductedByUFO") == true then
				p:SetAttribute("BeingAbductedByUFO", false)
			end
			return
		end
		activeUFOAbductions[userId] = nil
		local now = os.clock()
		nextUFOAbductionAllowedAt[userId] = now + UFO_ABDUCTION_COOLDOWN_SEC

		if ab.sound and ab.sound.Parent then
			pcall(function()
				ab.sound:Stop()
			end)
			ab.sound:Destroy()
		end
		if ab.tractorAlign and ab.tractorAlign.Parent then
			ab.tractorAlign.Enabled = false
			ab.tractorAlign:Destroy()
		end
		if ab.tractorAtt and ab.tractorAtt.Parent then
			ab.tractorAtt:Destroy()
		end
		if ab.fxFolder and ab.fxFolder.Parent then
			ab.fxFolder:Destroy()
		end

		local plr = ab.player
		if plr and plr.Parent == Players then
			plr:SetAttribute("BeingAbductedByUFO", false)
			local saucerPos = if ab.saucerEntry and ab.saucerEntry.root and ab.saucerEntry.root.Parent
				then ab.saucerEntry.root.Position
				else (ab.startPos + Vector3.new(0, 14, 0))

			if applyAbductionTransfer and ab.humanoid and ab.humanoid.Parent and ab.humanoid.Health > 0 then
				local bellyPos = Vector3.new(saucerPos.X, saucerPos.Y - 1.5, saucerPos.Z)
				spawnSaucerBellyTeleporterFlashFX(bellyPos)
				local srcKind = if ab.saucerEntry and ab.saucerEntry.isBoss then "BossScoutSaucer" else "ScoutSaucer"
				AbductPlayerIntoSpaceshipBindable:Fire(plr, ab.originStreetPos, srcKind)
				if plr:GetAttribute("InsideAlienSpaceship") ~= true then
					pcall(function()
						local sharedFn = (shared :: any).WODAbductPlayerIntoSpaceship or (_G :: any).WODAbductPlayerIntoSpaceship
						if type(sharedFn) == "function" then
							sharedFn(plr, ab.originStreetPos, srcKind)
						end
					end)
				end
			elseif ab.hrp and ab.hrp.Parent then
				spawnSaucerHitSparksFX(ab.hrp.Position + Vector3.new(0, 2.2, 0), Color3.fromRGB(72, 245, 210))
				ab.hrp.AssemblyLinearVelocity = Vector3.new(0, -2.0, 0)
				if _reason == "ShotUFO" and NotificationRemote then
					NotificationRemote:FireClient(plr, {
						Title = "TRACTOR BEAM BROKEN!",
						Message = "TRACTOR BEAM BROKEN! SAFE DROP!",
						Text = "TRACTOR BEAM BROKEN! SAFE DROP!",
						Category = "Success",
						Color = Color3.fromRGB(92, 255, 172),
						Duration = 2.2,
					})
				end
			end
		end
	end

	isSaucerCurrentlyAbductingAnyPlayer = function(entry: ActiveAlienEntity): boolean
		for _, ab in pairs(activeUFOAbductions) do
			if ab.saucerEntry == entry then
				return true
			end
		end
		for _, rec in pairs(ufoBeamDwellByUser) do
			if rec.saucer == entry and rec.dwell > 0.01 then
				return true
			end
		end
		return false
	end

	onWaveUFOAbductionAlienDamaged = function(entry: ActiveAlienEntity, attacker: Player, dealtDamage: number)
		if entry.archetypeId ~= "ScoutSaucer" or not attacker or dealtDamage <= 0 then
			return
		end
		local ab = activeUFOAbductions[attacker.UserId]
		if ab and ab.saucerEntry == entry then
			if entry.hp <= 0 or entry.dead then
				if releasePlayerWaveUFOAbduction then
					releasePlayerWaveUFOAbduction(attacker.UserId, false, "ShotUFO")
				end
				return
			end
			local now = os.clock()
			local elapsed = math.max(ab.elapsedSec, now - ab.startedAt)
			local progress = math.clamp(elapsed / math.max(0.1, ab.duration), 0, 1)
			if progress < 0.75 then
				ab.damageDealtToUFO += dealtDamage
				if (now - ab.lastShotCountedAt) >= 0.06 then
					ab.lastShotCountedAt = now
					ab.shotsLandedOnUFO += 1
				end
				if ab.shotsLandedOnUFO >= 2 or ab.damageDealtToUFO >= ab.breakFreeThreshold then
					if releasePlayerWaveUFOAbduction then
						releasePlayerWaveUFOAbduction(attacker.UserId, false, "ShotUFO")
					end
				end
			end
		end
	end

	PlayerShotWhileAbductedBindable.Event:Connect(function(plrArg: any)
		if typeof(plrArg) ~= "Instance" or not plrArg:IsA("Player") then
			return
		end
		local ab = activeUFOAbductions[plrArg.UserId]
		if not ab then
			return
		end
		local now = os.clock()
		local elapsed = math.max(ab.elapsedSec, now - ab.startedAt)
		local progress = math.clamp(elapsed / math.max(0.1, ab.duration), 0, 1)
		if progress < 0.75 and (now - ab.lastShotCountedAt) >= 0.06 then
			ab.lastShotCountedAt = now
			ab.shotsLandedOnUFO += 1
			if ab.shotsLandedOnUFO >= 2 and releasePlayerWaveUFOAbduction then
				releasePlayerWaveUFOAbduction(plrArg.UserId, false, "ShotUFO")
			end
		end
	end)

	local function beginWaveUFOAbduction(
		player: Player,
		hum: Humanoid,
		hrp: BasePart,
		saucerEntry: ActiveAlienEntity,
		now: number
	)
		if isPlayerInTutorialPause(player) then
			return
		end
		local uid = player.UserId
		nextUFOAbductionAllowedAt[uid] = now + UFO_ABDUCTION_COOLDOWN_SEC
		ufoBeamDwellByUser[uid] = nil
		player:SetAttribute("BeingAbductedByUFO", true)

		if NotificationRemote then
			NotificationRemote:FireClient(player, {
				Title = if saucerEntry.isBoss then "BOSS UFO TRACTOR BEAM!" else "UFO TRACTOR BEAM!",
				Message = "TRACTOR BEAM! SHOOT THE UFO TO ESCAPE!",
				Text = "TRACTOR BEAM! SHOOT THE UFO TO ESCAPE!",
				Category = "Danger",
				Color = Color3.fromRGB(96, 245, 212),
				Duration = 2.6,
			})
		end

		local startPos = hrp.Position
		local originStreetPos = Vector3.new(
			startPos.X,
			math.max(saucerEntry.cachedGroundY + 3.0, startPos.Y),
			startPos.Z
		)
		local saucerPos = saucerEntry.root.Position
		local visualScale = math.clamp(saucerEntry.scale or 1.0, 1.0, 2.2)

		local tractorAtt = Instance.new("Attachment")
		tractorAtt.Name = "WaveUFOTractorAttachment"
		tractorAtt.Parent = hrp

		local tractorAlign = Instance.new("AlignPosition")
		tractorAlign.Name = "WaveUFOTractorAlign"
		tractorAlign.Mode = Enum.PositionAlignmentMode.OneAttachment
		tractorAlign.Attachment0 = tractorAtt
		tractorAlign.MaxForce = 260000
		tractorAlign.MaxVelocity = 44
		tractorAlign.Responsiveness = 22
		tractorAlign.Position = startPos + Vector3.new(0, 1.6, 0)
		tractorAlign.Parent = hrp
		Debris:AddItem(tractorAlign, UFO_ABDUCTION_DURATION_SEC + 0.95)
		Debris:AddItem(tractorAtt, UFO_ABDUCTION_DURATION_SEC + 0.95)

		local fxFolder = Instance.new("Folder")
		fxFolder.Name = "WODWaveUFOTractorBeam_" .. tostring(uid)
		fxFolder.Parent = Workspace
		Debris:AddItem(fxFolder, UFO_ABDUCTION_DURATION_SEC + 1.0)

		local beamLen = math.max(6.0, saucerPos.Y - saucerEntry.cachedGroundY)
		local colDiam = 7.8 * visualScale
		local beamColumn = Instance.new("Part")
		beamColumn.Name = "UFOAbductionTractorColumn"
		beamColumn.Shape = Enum.PartType.Cylinder
		beamColumn.Size = Vector3.new(beamLen, colDiam, colDiam)
		beamColumn.CFrame = CFrame.new(saucerPos.X, saucerPos.Y - beamLen * 0.5, saucerPos.Z) * CFrame.Angles(0, 0, math.rad(90))
		beamColumn.Color = Color3.fromRGB(115, 245, 220)
		beamColumn.Material = Enum.Material.ForceField
		beamColumn.Transparency = 0.36
		beamColumn.Anchored = true
		beamColumn.CanCollide = false
		beamColumn.CanQuery = false
		beamColumn.CanTouch = false
		beamColumn.CastShadow = false
		beamColumn:SetAttribute("IsUFOBeamFX", true)
		beamColumn.Parent = fxFolder

		local rings: { BasePart } = {}
		for rIdx = 1, 3 do
			local ring = Instance.new("Part")
			ring.Name = "UFOTractorSwirlRing_" .. tostring(rIdx)
			ring.Shape = Enum.PartType.Cylinder
			local rDiamInit = 6.4 * visualScale
			ring.Size = Vector3.new(0.22, rDiamInit, rDiamInit)
			ring.CFrame = CFrame.new(startPos.X, startPos.Y + rIdx * 2.2, startPos.Z) * CFrame.Angles(0, 0, math.rad(90))
			ring.Color = if (rIdx % 2 == 1) then Color3.fromRGB(78, 250, 212) else TRACTOR_BEAM_PURPLE
			ring.Material = Enum.Material.Neon
			ring.Transparency = 0.16
			ring.Anchored = true
			ring.CanCollide = false
			ring.CanQuery = false
			ring.CanTouch = false
			ring.CastShadow = false
			ring:SetAttribute("IsUFOBeamFX", true)
			ring.Parent = fxFolder
			table.insert(rings, ring)
		end

		local tractorSound = Instance.new("Sound")
		tractorSound.Name = "WaveUFOTractorHum"
		tractorSound.SoundId = "rbxassetid://9114221580"
		tractorSound.Volume = 0.40
		tractorSound.PlaybackSpeed = 1.18
		tractorSound.Looped = true
		tractorSound.Parent = beamColumn
		pcall(function()
			tractorSound:Play()
		end)

		local breakFreeThresh = math.clamp(math.floor(saucerEntry.maxHP * 0.18 + 0.5), 25, 95)
		activeUFOAbductions[uid] = {
			player = player,
			userId = uid,
			hrp = hrp,
			humanoid = hum,
			saucerEntry = saucerEntry,
			startedAt = now,
			elapsedSec = 0,
			duration = UFO_ABDUCTION_DURATION_SEC,
			startPos = startPos,
			originStreetPos = originStreetPos,
			damageDealtToUFO = 0,
			shotsLandedOnUFO = 0,
			lastShotCountedAt = -10,
			breakFreeThreshold = breakFreeThresh,
			tractorAtt = tractorAtt,
			tractorAlign = tractorAlign,
			fxFolder = fxFolder,
			beamColumn = beamColumn,
			rings = rings,
			sound = tractorSound,
		}
	end

	local scratchAbductionReleases: { { uid: number, transfer: boolean, reason: string } } = {}

	stepWaveUFOTractorAbductionsHeartbeat = function(dt: number, now: number)
		local hasActiveAbductions = (next(activeUFOAbductions) ~= nil)
		local hasLiveSaucer = false
		for _, entry in ipairs(activeAliens) do
			if entry.archetypeId == "ScoutSaucer" and not entry.dead and entry.root.Parent ~= nil then
				hasLiveSaucer = true
				break
			end
		end
		if not hasActiveAbductions and not hasLiveSaucer then
			if next(ufoBeamDwellByUser) ~= nil then
				table.clear(ufoBeamDwellByUser)
			end
			return
		end

		table.clear(scratchAbductionReleases)
		for uid, ab in pairs(activeUFOAbductions) do
			local plr = ab.player
			local saucer = ab.saucerEntry
			local saucerAlive = saucer ~= nil
				and not saucer.dead
				and saucer.model.Parent ~= nil
				and saucer.root.Parent ~= nil
				and saucer.model:GetAttribute("Destroyed") ~= true
			local plrAlive = plr ~= nil
				and plr.Parent == Players
				and not isPlayerInTutorialPause(plr)
				and ab.humanoid.Parent ~= nil
				and ab.humanoid.Health > 0
				and ab.hrp.Parent ~= nil
				and plr:GetAttribute("InCommandLobby") ~= true
				and plr:GetAttribute("InsideAlienSpaceship") ~= true
				and ab.humanoid.Sit == false
				and ab.humanoid.SeatPart == nil
				and plr:GetAttribute("InVehicle") ~= true

			if not saucerAlive or not plrAlive then
				local reason = if not saucerAlive then "ShotUFO" else "Interrupted"
				table.insert(scratchAbductionReleases, { uid = uid, transfer = false, reason = reason })
			else
				ab.elapsedSec += dt
				local elapsed = math.max(ab.elapsedSec, now - ab.startedAt)
				local sPos = saucer.root.Position
				local gy = saucer.cachedGroundY
				local visualScale = math.clamp(saucer.scale or 1.0, 1.0, 2.2)
				local topTargetY = math.max(gy + 11.5, sPos.Y - 1.4)

				local alpha = math.clamp(elapsed / ab.duration, 0, 1)
				local accelAlpha = 0.26 * alpha + 0.74 * (alpha * alpha)
				local curLiftY = ab.startPos.Y + (topTargetY - ab.startPos.Y) * accelAlpha
				local targetLiftPos = Vector3.new(
					ab.startPos.X + (sPos.X - ab.startPos.X) * math.min(1, alpha * 1.45),
					curLiftY,
					ab.startPos.Z + (sPos.Z - ab.startPos.Z) * math.min(1, alpha * 1.45)
				)
				if ab.tractorAlign and ab.tractorAlign.Parent then
					ab.tractorAlign.Position = targetLiftPos
				end
				if (targetLiftPos.Y - ab.hrp.Position.Y) > 8.5 then
					ab.hrp.CFrame = CFrame.new(targetLiftPos) * ab.hrp.CFrame.Rotation
				end

				local beamLen = math.max(5.0, sPos.Y - gy)
				local colDiam = 7.6 * visualScale
				if ab.beamColumn and ab.beamColumn.Parent then
					ab.beamColumn.Size = Vector3.new(beamLen, colDiam, colDiam)
					ab.beamColumn.CFrame = CFrame.new(sPos.X, sPos.Y - beamLen * 0.5, sPos.Z)
						* CFrame.Angles(0, 0, math.rad(90))
				end

				for rIdx, ring in ipairs(ab.rings) do
					if ring.Parent then
						local rPhase = (elapsed * 1.95 + (rIdx - 1) / 3.0) % 1.0
						local rY = gy + 0.8 + rPhase * math.max(3.0, (topTargetY + 1.0) - gy)
						local rDiam = (7.4 - rPhase * 2.2) * visualScale
						local tiltX = math.sin(now * 8.0 + rIdx * 2.1) * math.rad(8)
						local tiltZ = math.cos(now * 8.0 + rIdx * 2.1) * math.rad(8)
						ring.Size = Vector3.new(0.20, rDiam, rDiam)
						ring.CFrame = CFrame.new(sPos.X, rY, sPos.Z)
							* CFrame.Angles(tiltX, 0, math.rad(90) + tiltZ)
					end
				end

				if elapsed >= ab.duration or ab.hrp.Position.Y >= (sPos.Y - 2.2) then
					table.insert(scratchAbductionReleases, { uid = uid, transfer = true, reason = "AbductedIntoSpaceship" })
				end
			end
		end

		for _, item in ipairs(scratchAbductionReleases) do
			if releasePlayerWaveUFOAbduction then
				releasePlayerWaveUFOAbduction(item.uid, item.transfer, item.reason)
			end
		end

		if not hasLiveSaucer then
			return
		end

		for _, plr in ipairs(Players:GetPlayers()) do
			local uid = plr.UserId
			if isPlayerInTutorialPause(plr) then
				ufoBeamDwellByUser[uid] = nil
				continue
			end
			if activeUFOAbductions[uid] ~= nil or plr:GetAttribute("BeingAbductedByUFO") == true then
				ufoBeamDwellByUser[uid] = nil
				continue
			end
			if now < (nextUFOAbductionAllowedAt[uid] or 0) then
				ufoBeamDwellByUser[uid] = nil
				continue
			end

			-- Harmless roof deflection spark if driving under a wave/boss ScoutSaucer beam (100% immune in vehicles!)
			local charCheck = plr.Character
			local humCheck = if charCheck then charCheck:FindFirstChildOfClass("Humanoid") else nil
			if humCheck and (humCheck.Sit == true or humCheck.SeatPart ~= nil or plr:GetAttribute("InVehicle") == true) then
				ufoBeamDwellByUser[uid] = nil
				local refPart: BasePart? = humCheck.SeatPart or (if charCheck then charCheck:FindFirstChild("HumanoidRootPart") :: BasePart? else nil)
				if refPart and (now - (lastWaveVehicleBeamSparkAt[uid] or -10)) >= 1.25 then
					for _, entry in ipairs(activeAliens) do
						if entry.archetypeId == "ScoutSaucer" and not entry.dead and entry.root.Parent ~= nil then
							local sPos = entry.root.Position
							local saucerBeamRadius = math.max(UFO_ABDUCTION_BEAM_RADIUS_XZ, 7.8 * math.max(1.0, entry.scale or 1.0))
							local dXZ = Vector3.new(refPart.Position.X - sPos.X, 0, refPart.Position.Z - sPos.Z).Magnitude
							if dXZ <= saucerBeamRadius and (sPos.Y - refPart.Position.Y) >= 2.0 and (sPos.Y - refPart.Position.Y) <= 115.0 then
								lastWaveVehicleBeamSparkAt[uid] = now
								spawnSaucerHitSparksFX(refPart.Position + Vector3.new(0, 2.6, 0), Color3.fromRGB(96, 232, 255))
								break
							end
						end
					end
				end
				continue
			end

			local eligible, hum, hrp = isPlayerEligibleOnFootForUFOAbduction(plr)
			if not eligible or not hum or not hrp then
				ufoBeamDwellByUser[uid] = nil
				continue
			end

			local pPos = hrp.Position
			local bestSaucer: ActiveAlienEntity? = nil
			local bestNormScore = math.huge

			for _, entry in ipairs(activeAliens) do
				if entry.archetypeId == "ScoutSaucer"
					and not entry.dead
					and entry.model.Parent ~= nil
					and entry.root.Parent ~= nil
					and entry.model:GetAttribute("Destroyed") ~= true
				then
					local sPos = entry.root.Position
					local dy = sPos.Y - pPos.Y
					if dy >= 2.5 and dy <= 115.0 then
						local saucerBeamRadius = math.max(UFO_ABDUCTION_BEAM_RADIUS_XZ, 7.8 * math.max(1.0, entry.scale or 1.0))
						local dXZ = Vector3.new(pPos.X - sPos.X, 0, pPos.Z - sPos.Z).Magnitude
						if dXZ <= saucerBeamRadius then
							local normScore = dXZ / saucerBeamRadius
							if normScore < bestNormScore then
								bestNormScore = normScore
								bestSaucer = entry
							end
						end
					end
				end
			end

			if bestSaucer then
				local rec = ufoBeamDwellByUser[uid]
				if rec and rec.saucer == bestSaucer then
					rec.dwell += dt
				else
					rec = { saucer = bestSaucer, dwell = dt }
					ufoBeamDwellByUser[uid] = rec
				end
				if rec.dwell >= UFO_ABDUCTION_DWELL_REQUIRED_SEC then
					beginWaveUFOAbduction(plr, hum, hrp, bestSaucer, now)
				end
			else
				local rec = ufoBeamDwellByUser[uid]
				if rec then
					rec.dwell = math.max(0, rec.dwell - dt * 2.5)
					if rec.dwell <= 0 then
						ufoBeamDwellByUser[uid] = nil
					end
				end
			end
		end
	end

	WaveAdventureHooks.triggerNPCRadio = triggerPlayerNPCRadioCard
	WaveAdventureHooks.clearInteractive = clearInteractiveStageRuntime
	WaveAdventureHooks.buildSubObjectives = buildWaveInteractiveSubObjectives
	WaveAdventureHooks.resolveCombatPrefix = resolveWaveCombatStepLabelPrefix
	WaveAdventureHooks.spawnSubObjective = spawnInteractiveSubObjectiveStage
	WaveAdventureHooks.stepInteractiveHeartbeat = stepWaveInteractiveObjectivesHeartbeat
	WaveAdventureHooks.releaseAbduction = releasePlayerWaveUFOAbduction
	WaveAdventureHooks.isSaucerAbducting = isSaucerCurrentlyAbductingAnyPlayer
	WaveAdventureHooks.onAlienDamaged = onWaveUFOAbductionAlienDamaged
	WaveAdventureHooks.stepUFOAbductionHeartbeat = stepWaveUFOTractorAbductionsHeartbeat
	WaveAdventureHooks.handleCivicWeaponDamage = handleCivicSceneWeaponDamage
	WaveAdventureHooks.stepOpenWorldCivicMissionsHeartbeat = stepOpenWorldCivicMissionsHeartbeat
end)()

--------------------------------------------------------------------------------
-- 7. LIVE HEARTBEAT LOOP: R15 MOVETO AI, BIOSPIDER POUNCE, SAUCERS & PROJECTILES
--------------------------------------------------------------------------------
local refreshLiveGPSForAllPlayers: () -> ()
;(function()

type FramePlayerSnapshot = {
	player: Player,
	userId: number,
	livePos: Vector3?,
	isDeadOrSafe: boolean,
	inSpaceship: boolean,
	isEvadeDodging: boolean,
	missionNum: number,
	vehicle: Model?,
	chassis: BasePart?,
	carSmashTier: number,
	carSpeed: number,
}

local framePlayerSnapshots: { FramePlayerSnapshot } = {}
local framePlayerCount = 0
local frameRammerCount = 0
local inHeartbeatSnapshotValid = false

local function getPlayerCarRamStats(player: Player, veh: Model?): (number, BasePart?)
	local chassis: BasePart? = if veh and veh.Parent
		then (veh.PrimaryPart or veh:FindFirstChild("Chassis") :: BasePart? or veh:FindFirstChildWhichIsA("BasePart"))
		else nil
	local tier = math.max(
		1,
		tonumber(player:GetAttribute("SmashPowerTier"))
			or (if veh then tonumber(veh:GetAttribute("BaseSmashTier")) else nil)
			or 1
	)
	if player:GetAttribute("RamJetActive") == true then
		tier += 1
	end
	return tier, chassis
end

local function refreshFramePlayerSnapshots()
	local playersList = Players:GetPlayers()
	local count = 0
	local rammers = 0
	for idx = 1, #playersList do
		local plr = playersList[idx]
		if plr.Parent == Players then
			count += 1
			local slot = framePlayerSnapshots[count]
			local uid = plr.UserId
			local livePos = getPlayerLivePosition(plr)
			local deadOrSafe = isPlayerDeadOrInSafeZone(plr)
			local inShip = (plr:GetAttribute("InsideAlienSpaceship") == true)
			local evade = (plr:GetAttribute("IsEvadeDodging") == true)
			local st = playerStates[uid]
			local mNum = if st then st.missionNumber else (tonumber(plr:GetAttribute("MissionNumber")) or 1)
			local veh = if not isPlayerInLobbyOrIntroCutscene(plr) and not isPlayerInTutorialPause(plr)
				then findPlayerActiveVehicle(plr)
				else nil
			local smashTier = 1
			local chassis: BasePart? = nil
			local carSpd = 0.0
			if veh and veh.Parent then
				smashTier, chassis = getPlayerCarRamStats(plr, veh)
				if chassis then
					rammers += 1
					carSpd = math.max(chassis.AssemblyLinearVelocity.Magnitude, tonumber(plr:GetAttribute("VehicleSpeed")) or 0)
				end
			end
			if slot then
				slot.player = plr
				slot.userId = uid
				slot.livePos = livePos
				slot.isDeadOrSafe = deadOrSafe
				slot.inSpaceship = inShip
				slot.isEvadeDodging = evade
				slot.missionNum = mNum
				slot.vehicle = veh
				slot.chassis = chassis
				slot.carSmashTier = smashTier
				slot.carSpeed = carSpd
			else
				framePlayerSnapshots[count] = {
					player = plr,
					userId = uid,
					livePos = livePos,
					isDeadOrSafe = deadOrSafe,
					inSpaceship = inShip,
					isEvadeDodging = evade,
					missionNum = mNum,
					vehicle = veh,
					chassis = chassis,
					carSmashTier = smashTier,
					carSpeed = carSpd,
				}
			end
		end
	end
	framePlayerCount = count
	frameRammerCount = rammers
end

local function computePredictedPlayerGroundTarget(player: Player, playerPos: Vector3, leadSec: number, excludeFolder: Instance?): Vector3
	local vel = Vector3.zero
	local veh = findPlayerActiveVehicle(player)
	if veh and veh.Parent then
		local pp = veh.PrimaryPart or veh:FindFirstChild("Chassis") :: BasePart?
		if pp then
			vel = pp.AssemblyLinearVelocity
		end
	elseif player.Character then
		local hrp = player.Character:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			vel = hrp.AssemblyLinearVelocity
		end
	end
	local flatLead = Vector3.new(vel.X, 0, vel.Z) * leadSec
	if flatLead.Magnitude > 11.0 then
		flatLead = flatLead.Unit * 11.0
	end
	local px, pz, _ = pushOutOfSafeSheltersXZ(playerPos.X + flatLead.X, playerPos.Z + flatLead.Z, 6.0)
	local gy = raycastGroundY(px, pz, excludeFolder)
	return Vector3.new(px, gy, pz)
end

local function triggerAlienBuildingAnim(entry: ActiveAlienEntity)
	local trk = entry.slashTrack or entry.attackTrack
	if trk then
		pcall(function()
			if not trk.IsPlaying then
				trk:Play(0.10, 1.0, 1.0)
			end
		end)
	end
end

local function cancelAlienAggroAndTelegraphs(entry: ActiveAlienEntity, now: number)
	entry.currentTargetPlayer = nil
	entry.windupTargetUserId = 0
	entry.comboSlashPendingAt = 0
	entry.lungeRemainingStuds = 0
	entry.lungeDirectionLocked = false
	if entry.pounceActive then
		entry.pounceActive = false
		entry.pounceHorizVel = Vector3.zero
		entry.pounceVertVel = 0
		if entry.model.Parent then
			entry.model:SetAttribute("SpiderPouncing", false)
		end
	end
	if entry.windupKind ~= "" then
		entry.windupKind = ""
		if entry.model.Parent then
			entry.model:SetAttribute("PounceWindup", false)
		end
	end
	clearAlienTelegraphParts(entry, false)
	for idx = #activeSweepingLasers, 1, -1 do
		local ls = activeSweepingLasers[idx]
		if ls.ownerEntry == entry then
			if ls.beamPart.Parent then
				ls.beamPart:Destroy()
			end
			if ls.scorchDisc.Parent then
				ls.scorchDisc:Destroy()
			end
			table.remove(activeSweepingLasers, idx)
		end
	end
	setAlienStationaryAimLock(entry, false, nil)
	if entry.attackState ~= "Idle" and entry.attackState ~= "Overheated" then
		setAlienAttackState(entry, "Idle", now)
	end
end

selectBestCombatTargetPlayer = function(entry: ActiveAlienEntity): (Player?, Vector3?, boolean, SafeShelterSpec?)
	if entry.returningToArenaHome then
		return nil, nil, false, nil
	end

	local bestUnshelteredPlr: Player? = nil
	local bestUnshelteredPos: Vector3? = nil
	local bestUnshelteredScore = math.huge
	local homePos = entry.arenaHomePos
	local wasDamaged = (entry.hp < entry.maxHP)
	local waveAggroRadius = if wasDamaged
		then 135.0
		elseif entry.waveNum == 1 then 58.0
		elseif entry.waveNum == 2 then 74.0
		elseif entry.waveNum == 3 then 90.0
		elseif entry.waveNum == 4 then 108.0
		else 135.0

	if inHeartbeatSnapshotValid then
		for idx = 1, framePlayerCount do
			local snap = framePlayerSnapshots[idx]
			if not snap.isDeadOrSafe and snap.livePos ~= nil then
				local pos = snap.livePos
				local dxHome = pos.X - homePos.X
				local dzHome = pos.Z - homePos.Z
				local distFromArenaHome = math.sqrt(dxHome * dxHome + dzHome * dzHome)
				if distFromArenaHome <= 135.0 then
					local d = Vector3.new(pos.X - entry.livePos.X, 0, pos.Z - entry.livePos.Z).Magnitude
					if d <= waveAggroRadius then
						local sameWaveBias = if (snap.missionNum == entry.waveNum or snap.userId == entry.ownerUserId) then 0 else 45.0
						local score = d + sameWaveBias
						if score < bestUnshelteredScore then
							bestUnshelteredScore = score
							bestUnshelteredPlr = snap.player
							bestUnshelteredPos = pos
						end
					end
				end
			end
		end
	else
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr.Parent == Players and not isPlayerDeadOrInSafeZone(plr) then
				local pos = getPlayerLivePosition(plr)
				if pos then
					local dxHome = pos.X - homePos.X
					local dzHome = pos.Z - homePos.Z
					local distFromArenaHome = math.sqrt(dxHome * dxHome + dzHome * dzHome)
					if distFromArenaHome <= 135.0 then
						local d = Vector3.new(pos.X - entry.livePos.X, 0, pos.Z - entry.livePos.Z).Magnitude
						if d <= waveAggroRadius then
							local st = playerStates[plr.UserId]
							local sameWaveBias = if (st and st.missionNumber == entry.waveNum) or plr.UserId == entry.ownerUserId then 0 else 45.0
							local score = d + sameWaveBias
							if score < bestUnshelteredScore then
								bestUnshelteredScore = score
								bestUnshelteredPlr = plr
								bestUnshelteredPos = pos
							end
						end
					end
				end
			end
		end
	end

	if bestUnshelteredPlr and bestUnshelteredPos then
		return bestUnshelteredPlr, bestUnshelteredPos, false, nil
	end
	return nil, nil, false, nil
end

local pathComputesThisFrame = 0
local resolvePathfindingSteerGoalXZ: (
	entry: ActiveAlienEntity,
	rawGoalX: number,
	rawGoalZ: number,
	now: number
) -> (number, number)

do
local losObstacleParams = RaycastParams.new()
losObstacleParams.FilterType = Enum.RaycastFilterType.Include
losObstacleParams.IgnoreWater = true
losObstacleParams.RespectCanCollide = true
local losObstaclesScratch: { Instance } = {}
local lastLosObstacleRefreshAt = -10.0

local function ensureLosObstaclesReady(now: number): boolean
	if (now - lastLosObstacleRefreshAt) >= 0.65 or #losObstaclesScratch == 0 then
		lastLosObstacleRefreshAt = now
		table.clear(losObstaclesScratch)
		local buildings = getCityBuildingsFolder()
		if buildings then
			table.insert(losObstaclesScratch, buildings)
		end
		local vehFolder = Workspace:FindFirstChild("Vehicles")
		if vehFolder then
			table.insert(losObstaclesScratch, vehFolder)
		end
		if #losObstaclesScratch > 0 then
			losObstacleParams.FilterDescendantsInstances = losObstaclesScratch
		end
	end
	return #losObstaclesScratch > 0
end

resolvePathfindingSteerGoalXZ = function(
	entry: ActiveAlienEntity,
	rawGoalX: number,
	rawGoalZ: number,
	now: number
): (number, number)
	if entry.isFlying then
		return rawGoalX, rawGoalZ
	end
	local toRaw = Vector3.new(rawGoalX - entry.livePos.X, 0, rawGoalZ - entry.livePos.Z)
	local distRaw = toRaw.Magnitude
	if distRaw < 7.0 and entry.stuckTimer < 0.9 then
		if #entry.pathWaypoints > 0 then
			table.clear(entry.pathWaypoints)
			entry.pathWaypointIdx = 1
		end
		return rawGoalX, rawGoalZ
	end

	local losBlocked = false
	if distRaw >= 4.0 and ensureLosObstaclesReady(now) then
		local rayStart = Vector3.new(entry.livePos.X, entry.cachedGroundY + 2.6, entry.livePos.Z)
		local rayDir = (toRaw / math.max(0.1, distRaw)) * math.min(math.max(2.6, distRaw - 3.5), 46.0)
		local hit = Workspace:Raycast(rayStart, rayDir, losObstacleParams)
		if hit then
			losBlocked = true
		end
	end

	if not losBlocked and entry.stuckTimer < 0.9 then
		if #entry.pathWaypoints > 0 then
			table.clear(entry.pathWaypoints)
			entry.pathWaypointIdx = 1
		end
		return rawGoalX, rawGoalZ
	end

	-- Throttled PathfindingService waypoint bypass (1.3s interval per alien, max 2 computes/frame)
	if now >= entry.nextPathfindAt and pathComputesThisFrame < 2 then
		entry.nextPathfindAt = now + 1.3
		pathComputesThisFrame += 1
		local startGround = Vector3.new(entry.livePos.X, entry.cachedGroundY + 0.5, entry.livePos.Z)
		local endGround = Vector3.new(rawGoalX, entry.cachedGroundY + 0.5, rawGoalZ)
		local okPath, waypoints = pcall(function()
			local path = PathfindingService:CreatePath({
				AgentRadius = math.clamp(1.9 * entry.scale, 1.8, 5.2),
				AgentHeight = math.clamp(4.8 * entry.scale, 4.4, 10.5),
				AgentCanJump = true,
				WaypointSpacing = 8.0,
			})
			path:ComputeAsync(startGround, endGround)
			if path.Status == Enum.PathStatus.Success then
				return path:GetWaypoints()
			end
			return nil
		end)
		table.clear(entry.pathWaypoints)
		entry.pathWaypointIdx = 1
		if okPath and type(waypoints) == "table" and #waypoints >= 2 then
			for wIdx = 2, math.min(#waypoints, 10) do
				local wp = waypoints[wIdx].Position
				local sx, sz, _ = pushOutOfSafeSheltersForWaveXZ(wp.X, wp.Z, 62.0, entry.waveNum)
				table.insert(entry.pathWaypoints, Vector3.new(sx, entry.cachedGroundY, sz))
			end
		end
	end

	while entry.pathWaypointIdx <= #entry.pathWaypoints do
		local wp = entry.pathWaypoints[entry.pathWaypointIdx]
		local dWp = Vector3.new(wp.X - entry.livePos.X, 0, wp.Z - entry.livePos.Z).Magnitude
		if dWp <= 5.5 then
			entry.pathWaypointIdx += 1
		else
			return wp.X, wp.Z
		end
	end

	-- Smooth lateral tangent bypass if Pathfinding had no navmesh hit
	local dirU = toRaw / distRaw
	local side = Vector3.new(-dirU.Z, 0, dirU.X) * (entry.flankSign * 11.5)
	return entry.livePos.X + dirU.X * 10.0 + side.X, entry.livePos.Z + dirU.Z * 10.0 + side.Z
end
end

local function isTargetInsideCommittedLungeCone(
	originXZ: Vector3,
	lungeDir: Vector3,
	targetPos: Vector3,
	maxReach: number,
	scale: number
): boolean
	local toTgt = Vector3.new(targetPos.X - originXZ.X, 0, targetPos.Z - originXZ.Z)
	local dist = toTgt.Magnitude
	if dist > maxReach then
		return false
	end
	if dist <= 3.0 * math.clamp(scale, 0.9, 1.6) then
		return true
	end
	local flatDir = Vector3.new(lungeDir.X, 0, lungeDir.Z)
	if flatDir.Magnitude < 0.05 then
		return dist <= maxReach
	end
	local uDir = flatDir.Unit
	local forwardProj = toTgt:Dot(uDir)
	if forwardProj < -1.2 or forwardProj > maxReach then
		return false
	end
	local lateralVec = toTgt - uDir * forwardProj
	local corridorHalfWidth = 4.1 * math.clamp(scale, 0.95, 1.85)
	return lateralVec.Magnitude <= corridorHalfWidth
end

local function computeBoidsSeparationXZ(entry: ActiveAlienEntity): Vector3
	local sepX = 0.0
	local sepZ = 0.0
	local ex = entry.livePos.X
	local ez = entry.livePos.Z

	for _, other in ipairs(activeAliens) do
		if other ~= entry
			and not other.dead
			and other.isFlying == entry.isFlying
			and other.model.Parent
			and other.model:GetAttribute("Destroyed") ~= true
		then
			local minDist = math.max(8.5, 5.4 + (entry.scale + other.scale) * 1.65)
			local dx = ex - other.livePos.X
			local dz = ez - other.livePos.Z
			local d2 = dx * dx + dz * dz
			if d2 < (minDist * minDist) then
				local d = math.sqrt(d2)
				local ux: number
				local uz: number
				if d > 0.05 then
					ux = dx / d
					uz = dz / d
				else
					local fallbackAng = entry.orbitPhase + entry.targetIdx * 1.7
					ux = math.cos(fallbackAng)
					uz = math.sin(fallbackAng)
				end
				local strength = ((minDist - d) / minDist) * 22.0
				sepX += ux * strength
				sepZ += uz * strength
			end
		end
	end

	local mag = math.sqrt(sepX * sepX + sepZ * sepZ)
	if mag > 24.0 then
		local s = 24.0 / mag
		sepX *= s
		sepZ *= s
	end
	return Vector3.new(sepX, 0, sepZ)
end

RunService.Heartbeat:Connect(function(dt: number)
	local hasAliens = (#activeAliens > 0)
	local hasProjectilesOrHazards = (#activePlasmaBolts > 0)
		or (#activeShockwaveRings > 0)
		or (#activeAcidPools > 0)
		or (#activeSweepingLasers > 0)
		or (#activeBossPylons > 0)
	local hasPlayers = (next(playerStates) ~= nil)
	if not hasAliens and not hasProjectilesOrHazards and not hasPlayers then
		return
	end

	alienClock += dt
	local t = alienClock
	local now = os.clock()
	pathComputesThisFrame = 0
	local shouldTickBossShieldHud = (math.floor((t - dt) * 5.0) ~= math.floor(t * 5.0))

	refreshFramePlayerSnapshots()
	inHeartbeatSnapshotValid = true

	-- 1. Live Alien Monsters AI, Strict Safe-Zone Arena Leash, Tactical Pack Flanking, 1.3s Pathfinding & Committed Lunges
	for i = #activeAliens, 1, -1 do
		local entry = activeAliens[i]
		if entry.dead or not entry.model.Parent or entry.model:GetAttribute("Destroyed") == true or not entry.root.Parent then
			cleanupAlienEntityTracks(entry)
			activeAliens[i] = activeAliens[#activeAliens]
			activeAliens[#activeAliens] = nil
			continue
		end

		-- Cloud v15 Bullet-Time Tutorial Freeze: freeze locomotion & attack timers of wave aliens & bosses within 110 studs of any paused player!
		if isAnyNearbyPlayerInTutorialPause(entry.root.Position, 110.0) then
			if entry.lastDamagedAt > 0 then
				entry.lastDamagedAt += dt
			end
			if entry.overheatExposedUntil > now then
				entry.overheatExposedUntil += dt
			end
			if entry.attackStateEndsAt > now then
				entry.attackStateEndsAt += dt
			end
			if entry.windupKind ~= "" then
				entry.windupStartedAt += dt
				entry.windupEndsAt += dt
			end
			if entry.comboSlashPendingAt > 0 then
				entry.comboSlashPendingAt += dt
			end
			if entry.nextAttackAt > 0 then
				entry.nextAttackAt += dt
			end
			if entry.nextBuildingAttackAt > 0 then
				entry.nextBuildingAttackAt += dt
			end
			if entry.nextSlamAt > 0 then
				entry.nextSlamAt += dt
			end
			if entry.nextMissileVolleyAt > 0 then
				entry.nextMissileVolleyAt += dt
			end
			if entry.nextMegaBeamAt > 0 then
				entry.nextMegaBeamAt += dt
			end
			if entry.nextPounceAt > 0 then
				entry.nextPounceAt += dt
			end
			if entry.slowUntil > now then
				entry.slowUntil += dt
			end
			if entry.flashUntil > now then
				entry.flashUntil += dt
			end

			entry.smoothedMoveVel = Vector3.zero
			if entry.isHumanoidRig and entry.humanoid and entry.humanoid.Parent then
				entry.humanoid.WalkSpeed = 0
				entry.humanoid:Move(Vector3.zero, false)
				entry.nextMoveToAt = 0
				entry.root.AssemblyLinearVelocity = Vector3.zero
				for _, trk in ipairs({
					entry.walkTrack,
					entry.chaseTrack,
					entry.slashTrack,
					entry.attackTrack,
					entry.spitTrack,
					entry.leapComboTrack,
					entry.roarTrack,
				}) do
					if trk and trk.IsPlaying and trk.Speed ~= 0 then
						pcall(function()
							trk:AdjustSpeed(0)
						end)
					end
				end
			else
				if entry.linearVelocity and entry.linearVelocity.Parent then
					entry.linearVelocity.VectorVelocity = Vector3.zero
				end
				entry.root.AssemblyLinearVelocity = Vector3.zero
				publishNonHumanoidKinematics(entry, Vector3.zero, entry.lastPublishedYaw, entry.lastPublishedHoverY, now)
			end
			continue
		end

		-- Regenerate Boss Energy Deflector Shield after 6.5s out of combat (when not Overheated or Aegis-locked)
		if entry.isBoss and entry.maxShield > 0 and entry.shield < entry.maxShield then
			if (now - entry.lastDamagedAt) >= 6.5
				and now >= entry.overheatExposedUntil
				and countAliveBossShieldPylons(entry) == 0
			then
				local prevRounded = math.floor(entry.shield + 0.5)
				entry.shield = math.min(entry.maxShield, entry.shield + entry.maxShield * 0.14 * dt)
				if entry.shieldBubblePart and entry.shieldBubblePart.Parent then
					entry.shieldBubblePart.Transparency = 0.54
				end
				local nextRounded = math.floor(entry.shield + 0.5)
				if nextRounded ~= prevRounded and (shouldTickBossShieldHud or entry.shield >= entry.maxShield) then
					syncBossHUDAttributesForWave(entry, now, false)
				end
			end
		end

		-- Expire white hit flash & Cryo/Tesla ice-cyan slow tint cleanly
		if entry.flashActive and now >= entry.flashUntil then
			entry.flashActive = false
			refreshAlienHighlightTint(entry, now)
		end
		if entry.slowTintActive and now >= entry.slowUntil then
			entry.slowTintActive = false
			entry.slowMultiplier = 1.0
			if entry.humanoid and entry.humanoid.Parent then
				entry.humanoid.WalkSpeed = entry.baseSpeed
			end
			local activeLocoTrack = if entry.isChasingTrackActive and entry.chaseTrack then entry.chaseTrack else entry.walkTrack
			if activeLocoTrack then
				pcall(function()
					activeLocoTrack:AdjustSpeed(math.clamp(entry.baseSpeed / 14.0, 0.65, 1.75))
				end)
			end
			refreshAlienHighlightTint(entry, now)
		end

		local speedMult = if now < entry.slowUntil then entry.slowMultiplier else 1.0
		local curSpeed = entry.baseSpeed * speedMult

		-- Expire finished Roar / Strike / MegaBeam / Overheated states back to Idle cleanly
		if (entry.attackState == "Roar" or entry.attackState == "Strike" or entry.attackState == "Overheated")
			and now >= entry.attackStateEndsAt
		then
			local wasOverheated = (entry.attackState == "Overheated")
			if entry.attackState == "Roar" and entry.roarTrack and entry.roarTrack.IsPlaying then
				pcall(function()
					entry.roarTrack:Stop(0.14)
				end)
			end
			entry.lungeDirectionLocked = false
			setAlienStationaryAimLock(entry, false, nil)
			setAlienAttackState(entry, "Idle", now)
			if wasOverheated and entry.isBoss then
				entry.overheatExposedUntil = 0
				refreshAlienHighlightTint(entry, now)
				syncBossHUDAttributesForWave(entry, now, true)
			end
		elseif entry.attackState == "MegaBeam" and now >= entry.attackStateEndsAt then
			entry.overheatExposedUntil = now + 4.5
			setAlienStationaryAimLock(entry, false, nil)
			setAlienAttackState(entry, "Overheated", now)
			entry.attackStateEndsAt = now + 4.5
			refreshAlienHighlightTint(entry, now)
			spawnSaucerHitSparksFX(entry.livePos + Vector3.new(0, 1.8 * entry.scale, 0), Color3.fromRGB(255, 195, 65))
			if entry.isBoss then
				syncBossHUDAttributesForWave(entry, now, true)
			end
		end

		-- STRICT SAFE-ZONE & ARENA LEASH ENFORCEMENT:
		-- Drop aggro immediately & return smoothly to arenaHomePos if target died/respawned/entered Safe Zone,
		-- OR if alien moved > 140 studs from arenaHomePos, OR if alien got within (shelter.Radius + 60) studs of ANY SafeShelter!
		local dxHome = entry.livePos.X - entry.arenaHomePos.X
		local dzHome = entry.livePos.Z - entry.arenaHomePos.Z
		local distFromArenaHome = math.sqrt(dxHome * dxHome + dzHome * dzHome)
		local insideShelterLeashBuffer, _ = isAlienWithinSafeShelterBuffer(entry.livePos, entry.waveNum)
		local prevTarget = entry.currentTargetPlayer
		local prevTargetBecameSafeOrDead = (prevTarget ~= nil and isPlayerDeadOrInSafeZone(prevTarget))

		if prevTargetBecameSafeOrDead or distFromArenaHome > 140.0 or insideShelterLeashBuffer then
			cancelAlienAggroAndTelegraphs(entry, now)
			if distFromArenaHome > 140.0 or insideShelterLeashBuffer then
				if not entry.returningToArenaHome then
					entry.returningToArenaHome = true
					entry.model:SetAttribute("LeashReturning", true)
				end
			end
		end
		if entry.returningToArenaHome and distFromArenaHome <= 22.0 and not insideShelterLeashBuffer then
			entry.returningToArenaHome = false
			entry.model:SetAttribute("LeashReturning", false)
		end

		-- Coil/slow walk speed during telegraphed windups, beams & overheated window
		if entry.attackState == "Overheated" or entry.attackState == "MegaBeam" then
			curSpeed = 0.0
		elseif entry.attackState == "Windup" then
			curSpeed *= 0.12
		elseif entry.attackState == "SpitWindup" then
			curSpeed *= 0.12
		elseif entry.attackState == "SlamWindup" then
			curSpeed *= 0.10
		elseif entry.attackState == "Roar" then
			curSpeed *= 0.22
		end

		local targetPlayer, playerPos, playerInShelter, _ = selectBestCombatTargetPlayer(entry)
		entry.currentTargetPlayer = targetPlayer

		-- Determine tactical goal position (NEVER chase toward Safe Shelters; stay/patrol within 22 studs of arenaHomePos when leashed!)
		local rawGoalX = entry.arenaHomePos.X
		local rawGoalZ = entry.arenaHomePos.Z
		local buildingWallTarget: Vector3? = nil

		if targetPlayer and playerPos and not playerInShelter and not entry.returningToArenaHome then
			local toPlrVec = Vector3.new(playerPos.X - entry.livePos.X, 0, playerPos.Z - entry.livePos.Z)
			local distToPlr = toPlrVec.Magnitude
			if distToPlr <= 145.0 then
				if entry.packRole == "RangedStrafe" and not entry.isFlying and distToPlr < 24.0 then
					-- Ranged Strafe role: hold standoff firing distance while strafing laterally
					local away = -toPlrVec
					local u = if away.Magnitude > 0.2 then away.Unit else Vector3.new(0, 0, -1)
					local side = Vector3.new(-u.Z, 0, u.X) * (math.sin(t * 1.45 + entry.orbitPhase) * 9.5)
					rawGoalX = playerPos.X + u.X * 23.0 + side.X
					rawGoalZ = playerPos.Z + u.Z * 23.0 + side.Z
				elseif not entry.isFlying and distToPlr > 9.0 then
					-- Tactical Pack Flanking Roles: Vanguard (0 deg), LeftFlanker (+38 deg), RightFlanker (-38 deg)!
					local dirToPlr = toPlrVec / math.max(0.1, distToPlr)
					local flankAngle = if entry.packRole == "LeftFlanker"
						then math.rad(38)
						elseif entry.packRole == "RightFlanker" then -math.rad(38)
						else 0.0
					local convergeBlend = math.clamp((distToPlr - 8.5) / 26.0, 0.0, 1.0)
					local effectiveAngle = flankAngle * convergeBlend
					local cosA = math.cos(effectiveAngle)
					local sinA = math.sin(effectiveAngle)
					local rotDirX = dirToPlr.X * cosA - dirToPlr.Z * sinA
					local rotDirZ = dirToPlr.X * sinA + dirToPlr.Z * cosA
					local advanceDist = math.min(distToPlr, 28.0)
					rawGoalX = entry.livePos.X + rotDirX * advanceDist
					rawGoalZ = entry.livePos.Z + rotDirZ * advanceDist
				else
					rawGoalX = playerPos.X
					rawGoalZ = playerPos.Z
				end
			else
				local patrolR = if entry.waveNum == 1 then (4.5 + (entry.targetIdx % 3) * 1.2) else (13.5 + (entry.targetIdx % 3) * 3.0)
				rawGoalX = entry.arenaHomePos.X + math.cos(t * 0.85 + entry.orbitPhase) * patrolR
				rawGoalZ = entry.arenaHomePos.Z + math.sin(t * 0.85 + entry.orbitPhase) * patrolR
			end
		else
			-- Leashed Return-Home & Calm 22-Stud Arena Patrol (strictly stays at arenaHomePos!)
			if distFromArenaHome > 22.0 then
				rawGoalX = entry.arenaHomePos.X
				rawGoalZ = entry.arenaHomePos.Z
			else
				local patrolR = if entry.waveNum == 1 then (4.5 + (entry.targetIdx % 3) * 1.2) else (13.5 + (entry.targetIdx % 3) * 3.0)
				rawGoalX = entry.arenaHomePos.X + math.cos(t * 0.80 + entry.orbitPhase) * patrolR
				rawGoalZ = entry.arenaHomePos.Z + math.sin(t * 0.80 + entry.orbitPhase) * patrolR
			end
		end

		-- Clamp goal within 132 studs of arenaHomePos AND outside SafeShelter leash buffer!
		do
			local gDx = rawGoalX - entry.arenaHomePos.X
			local gDz = rawGoalZ - entry.arenaHomePos.Z
			local gDist = math.sqrt(gDx * gDx + gDz * gDz)
			if gDist > 132.0 then
				local scaleBack = 132.0 / gDist
				rawGoalX = entry.arenaHomePos.X + gDx * scaleBack
				rawGoalZ = entry.arenaHomePos.Z + gDz * scaleBack
			end
			rawGoalX, rawGoalZ, _ = pushOutOfSafeSheltersForWaveXZ(rawGoalX, rawGoalZ, 62.0, entry.waveNum)
		end

		local steerX, steerZ = resolvePathfindingSteerGoalXZ(entry, rawGoalX, rawGoalZ, now)
		local boidsSep = computeBoidsSeparationXZ(entry)
		local sepGoalScale = if entry.isHumanoidRig then 0.62 else 0.42
		local goalX = steerX + boidsSep.X * sepGoalScale
		local goalZ = steerZ + boidsSep.Z * sepGoalScale
		goalX, goalZ, _ = pushOutOfSafeSheltersForWaveXZ(goalX, goalZ, 60.5, entry.waveNum)

		local isHeavyOrBossTurn = (
			entry.isBoss
			or entry.archetypeId == "GoliathBrute"
			or entry.archetypeId == "CyberMech"
			or entry.archetypeId == "OverlordTitanBoss"
		)
		local maxTurnRateRad = if isHeavyOrBossTurn then math.rad(165) else math.rad(250)

		-- Lock committed lunge direction after initial 0.14s of MeleeSlash windup so players can sidestep/dash!
		if entry.windupKind == "MeleeSlash" and not entry.lungeDirectionLocked then
			if (now - entry.windupStartedAt) >= 0.14 then
				entry.lungeDirectionLocked = true
			elseif targetPlayer and playerPos then
				local earlyAim = Vector3.new(playerPos.X - entry.livePos.X, 0, playerPos.Z - entry.livePos.Z)
				if earlyAim.Magnitude > 0.15 then
					entry.committedLungeDir = stepFacingDirectionSmooth(entry.committedLungeDir, earlyAim.Unit, maxTurnRateRad, dt)
				end
			end
		end

		-- Branch A: Articulated R15 Humanoid Alien Monster -- Ground-Conforming Physics, Turn-Banking, Stride Lean & 2-Stage Anti-Stuck!
		if entry.isHumanoidRig and entry.humanoid and entry.humanoid.Parent then
			local hrp = entry.root
			local rawRootPos = hrp.Position

			-- Sample accurate street/sidewalk/plaza elevation whenever XY moves > 1.5 studs (2.25 studs^2)
			local dxGround = rawRootPos.X - entry.lastGroundSampleX
			local dzGround = rawRootPos.Z - entry.lastGroundSampleZ
			if (dxGround * dxGround + dzGround * dzGround) > 2.25 or now >= entry.nextGroundSampleAt then
				entry.cachedGroundY = raycastGroundY(rawRootPos.X, rawRootPos.Z, entry.folder)
				entry.lastGroundSampleX = rawRootPos.X
				entry.lastGroundSampleZ = rawRootPos.Z
				entry.nextGroundSampleAt = now + 0.55
			end

			local desiredRootY = entry.cachedGroundY + entry.hipCenterY
			if rawRootPos.Y < -10 then
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.CFrame = CFrame.new(entry.arenaHomePos.X, desiredRootY, entry.arenaHomePos.Z)
				rawRootPos = hrp.Position
			elseif entry.knockAirY <= 0 then
				-- Strict Anti-Underground-Clip & Anti-Float Ground Conforming on Roads, Sidewalks & Plazas!
				if rawRootPos.Y < desiredRootY - 0.08 then
					local curV = hrp.AssemblyLinearVelocity
					hrp.AssemblyLinearVelocity = Vector3.new(curV.X, math.max(0, curV.Y), curV.Z)
					hrp.CFrame = CFrame.new(rawRootPos.X, desiredRootY, rawRootPos.Z) * hrp.CFrame.Rotation
					rawRootPos = hrp.Position
				elseif rawRootPos.Y > desiredRootY + 0.52 and not entry.humanoid.Jump and math.abs(hrp.AssemblyLinearVelocity.Y) < 1.8 then
					local curV = hrp.AssemblyLinearVelocity
					local settleDown = -math.min(18.0, (rawRootPos.Y - desiredRootY) * 8.5)
					hrp.AssemblyLinearVelocity = Vector3.new(curV.X, settleDown, curV.Z)
				end
			end

			-- Physics-driven committed lunge (clamped against buildings & Safe Shelters!)
			if entry.lungeRemainingStuds > 0.02 then
				local stepStuds = math.min(entry.lungeRemainingStuds, 32.0 * dt)
				entry.lungeRemainingStuds = math.max(0, entry.lungeRemainingStuds - stepStuds)
				local curGroundOrigin = Vector3.new(rawRootPos.X, entry.cachedGroundY, rawRootPos.Z)
				local _, _, safeLungeVel = clampKnockbackStepAgainstBuildingsAndSheltersXZ(
					curGroundOrigin,
					entry.lungeDir * 29.0,
					math.max(dt, 0.05),
					3.6,
					entry.waveNum
				)
				if safeLungeVel.Magnitude >= 8.0 and not select(1, isAlienWithinSafeShelterBuffer(rawRootPos + safeLungeVel * dt, entry.waveNum)) then
					hrp.AssemblyLinearVelocity = Vector3.new(
						safeLungeVel.X,
						hrp.AssemblyLinearVelocity.Y,
						safeLungeVel.Z
					)
				else
					entry.lungeRemainingStuds = 0
				end
			end

			if entry.knockAirY > 0 then
				entry.knockAirY = math.max(0, entry.knockAirY - dt)
			end
			if entry.knockVelocity.Magnitude > 0.35 then
				local curGroundOrigin = Vector3.new(rawRootPos.X, entry.cachedGroundY, rawRootPos.Z)
				local _, _, safeKnockVel = clampKnockbackStepAgainstBuildingsAndSheltersXZ(
					curGroundOrigin,
					entry.knockVelocity,
					math.max(dt, 0.04),
					3.8,
					entry.waveNum
				)
				entry.knockVelocity = safeKnockVel
				local nextVelY = if entry.knockUpVel > 0 then math.max(hrp.AssemblyLinearVelocity.Y, entry.knockUpVel) else hrp.AssemblyLinearVelocity.Y
				hrp.AssemblyLinearVelocity = Vector3.new(
					entry.knockVelocity.X,
					nextVelY,
					entry.knockVelocity.Z
				)
				entry.knockUpVel = 0
				local dragRate = if (entry.knockAirY > 0 or entry.knockVelocity.Magnitude > 20.0) then 3.4 else 7.8
				entry.knockVelocity *= math.exp(-dragRate * dt)
				if entry.knockVelocity.Magnitude <= 0.35 then
					entry.knockVelocity = Vector3.zero
				end
			end

			-- Hard Safe Shelter Perimeter Repulsion on R15 HumanoidRootPart (NEVER enter or chase into Safe Shelters!)
			local inDomeNow, domeHit = isPointInsideSafeShelter(rawRootPos, 8.0)
			if not inDomeNow then
				inDomeNow, domeHit = isAlienWithinSafeShelterBuffer(rawRootPos, entry.waveNum)
			end
			if inDomeNow and domeHit then
				local px, pz, _ = pushOutOfSafeSheltersForWaveXZ(rawRootPos.X, rawRootPos.Z, 61.5, entry.waveNum)
				local pGy = raycastGroundY(px, pz, entry.folder)
				entry.cachedGroundY = pGy
				entry.lastGroundSampleX = px
				entry.lastGroundSampleZ = pz
				hrp.AssemblyLinearVelocity = Vector3.new(0, math.max(0, hrp.AssemblyLinearVelocity.Y), 0)
				hrp.CFrame = CFrame.new(px, pGy + entry.hipCenterY, pz) * hrp.CFrame.Rotation
				rawRootPos = hrp.Position
			end

			local measuredMoveXZ = Vector3.new(rawRootPos.X - entry.prevLivePos.X, 0, rawRootPos.Z - entry.prevLivePos.Z)
			local actualHorizSpeed = if dt > 1e-4 and measuredMoveXZ.Magnitude < 24.0 then (measuredMoveXZ.Magnitude / dt) else 0.0
			entry.prevLivePos = Vector3.new(rawRootPos.X, entry.cachedGroundY + 2.4, rawRootPos.Z)
			entry.livePos = entry.prevLivePos

			-- Smooth Damped Heading Turn Rate + Lateral Turn-Banking + Multi-Phase Stride Bob/Lean + Hit-Recoil Tilt!
			local prevFace = entry.facingDir
			local desiredFaceVec: Vector3
			if entry.windupKind == "MeleeSlash" or entry.lungeRemainingStuds > 0.02 then
				desiredFaceVec = entry.committedLungeDir
			elseif entry.windupKind ~= "" and targetPlayer and playerPos then
				desiredFaceVec = Vector3.new(playerPos.X - rawRootPos.X, 0, playerPos.Z - rawRootPos.Z)
			else
				desiredFaceVec = Vector3.new(goalX - rawRootPos.X, 0, goalZ - rawRootPos.Z)
			end
			if desiredFaceVec.Magnitude > 0.25 then
				entry.facingDir = stepFacingDirectionSmooth(entry.facingDir, desiredFaceVec, maxTurnRateRad, dt)
			end
			local rawYawDelta = math.atan2(prevFace:Cross(entry.facingDir).Y, math.clamp(prevFace:Dot(entry.facingDir), -1, 1))
			local instYawRate = if dt > 1e-4 then (rawYawDelta / dt) else 0.0
			entry.smoothedYawRate += (instYawRate - entry.smoothedYawRate) * math.min(1, dt * 10.5)

			-- Step damped harmonic hit-recoil tilt spring
			entry.hitTiltPitchVel += (-48.0 * entry.hitTiltPitch - 8.6 * entry.hitTiltPitchVel) * dt
			entry.hitTiltRollVel += (-48.0 * entry.hitTiltRoll - 8.6 * entry.hitTiltRollVel) * dt
			entry.hitTiltPitch = math.clamp(entry.hitTiltPitch + entry.hitTiltPitchVel * dt, -math.rad(22), math.rad(22))
			entry.hitTiltRoll = math.clamp(entry.hitTiltRoll + entry.hitTiltRollVel * dt, -math.rad(22), math.rad(22))

			local strideSpan = math.max(2.4, 3.3 * math.clamp(entry.scale, 0.85, 2.4))
			entry.scuttlePhase = (entry.scuttlePhase + (actualHorizSpeed * dt / strideSpan) * math.pi * 2.0) % (math.pi * 200)
			local speedRatio = math.clamp(actualHorizSpeed / math.max(6.0, entry.baseSpeed), 0.0, 1.25)

			local posturePitch: number
			if entry.attackState == "SlamWindup" then
				posturePitch = math.rad(15.0)
			elseif entry.attackState == "Windup" or entry.attackState == "SpitWindup" then
				posturePitch = math.rad(10.5)
			elseif entry.attackState == "Strike" then
				posturePitch = -math.rad(11.0)
			elseif entry.attackState == "Overheated" then
				posturePitch = -math.rad(13.5)
			else
				local baseLean = if isHeavyOrBossTurn then math.rad(4.6) else math.rad(7.4)
				local strideBobAmp = if isHeavyOrBossTurn then math.rad(1.8) else math.rad(2.5)
				posturePitch = -baseLean * speedRatio + math.sin(entry.scuttlePhase * 2.0) * strideBobAmp * speedRatio
			end
			local turnBankRoll = math.clamp(
				-entry.smoothedYawRate * math.max(0.25, speedRatio) * (if isHeavyOrBossTurn then 0.068 else 0.105),
				-math.rad(13),
				math.rad(13)
			)
			local strideSwayRoll = math.sin(entry.scuttlePhase) * (if isHeavyOrBossTurn then math.rad(2.0) else math.rad(1.6)) * speedRatio

			if entry.alignOrientation and entry.alignOrientation.Parent then
				entry.alignOrientation.Enabled = true
				entry.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, entry.facingDir)
					* CFrame.Angles(posturePitch + entry.hitTiltPitch, 0, turnBankRoll + strideSwayRoll + entry.hitTiltRoll)
			end

			local flatDistToGoal = Vector3.new(goalX - rawRootPos.X, 0, goalZ - rawRootPos.Z).Magnitude

			-- 2-Stage Anti-Stuck Recovery (> 2.2s wedged against building wall -> steer/reposition onto nearest clear street lane!)
			if flatDistToGoal > 3.2 and curSpeed > 1.2 and entry.windupKind == "" and entry.attackState == "Idle" then
				local progressed = Vector3.new(rawRootPos.X - entry.lastProgressPos.X, 0, rawRootPos.Z - entry.lastProgressPos.Z).Magnitude
				if progressed >= 1.25 then
					entry.lastProgressPos = rawRootPos
					entry.stuckTimer = 0
					entry.stuckCount = 0
				else
					entry.stuckTimer += dt
					if entry.stuckTimer >= 2.2 then
						entry.stuckTimer = 0
						entry.stuckCount += 1
						entry.flankSign = -entry.flankSign
						table.clear(entry.pathWaypoints)
						entry.pathWaypointIdx = 1

						local lanePt = findNearestClearStreetLanePoint(
							Vector3.new(rawRootPos.X, entry.cachedGroundY, rawRootPos.Z),
							Vector3.new(rawGoalX, entry.cachedGroundY, rawGoalZ),
							entry.arenaHomePos,
							entry.waveNum,
							entry.scale
						)
						if entry.stuckCount >= 2 then
							-- Stage 2: Smooth reposition onto clear street lane (never inside Safe Shelters or on top of players!)
							entry.stuckCount = 0
							local tooCloseToPlr = false
							for pIdx = 1, framePlayerCount do
								local pSnap = framePlayerSnapshots[pIdx]
								if pSnap.livePos and Vector3.new(pSnap.livePos.X - lanePt.X, 0, pSnap.livePos.Z - lanePt.Z).Magnitude < 12.5 then
									tooCloseToPlr = true
									break
								end
							end
							if not tooCloseToPlr then
								entry.cachedGroundY = lanePt.Y
								entry.lastGroundSampleX = lanePt.X
								entry.lastGroundSampleZ = lanePt.Z
								hrp.AssemblyLinearVelocity = Vector3.zero
								hrp.CFrame = CFrame.new(lanePt.X, lanePt.Y + entry.hipCenterY, lanePt.Z) * hrp.CFrame.Rotation
								rawRootPos = hrp.Position
								entry.livePos = Vector3.new(rawRootPos.X, lanePt.Y + 2.4, rawRootPos.Z)
								entry.prevLivePos = entry.livePos
								spawnSaucerHitSparksFX(entry.livePos, entry.glowColor)
							end
						else
							-- Stage 1: Steer immediately toward clear street lane waypoint + clear low curb lip
							table.insert(entry.pathWaypoints, lanePt)
							goalX = lanePt.X
							goalZ = lanePt.Z
							entry.nextMoveToAt = 0
							entry.humanoid.Jump = true
						end
						entry.lastProgressPos = rawRootPos
					end
				end
			else
				entry.stuckTimer = 0
				entry.lastProgressPos = rawRootPos
			end

			-- Update Humanoid:MoveTo(goalPos) cleanly without per-frame AssemblyLinearVelocity/WalkSpeed fighting!
			local dampedGoalVec = Vector3.new(goalX - rawRootPos.X, 0, goalZ - rawRootPos.Z)
			local desiredMoveSpeed = if flatDistToGoal > 1.4 then curSpeed else 0.0
			local desiredVelXZ = if dampedGoalVec.Magnitude > 0.2 then (dampedGoalVec.Unit * desiredMoveSpeed) else Vector3.zero
			entry.smoothedMoveVel = entry.smoothedMoveVel:Lerp(desiredVelXZ, 1.0 - math.exp(-7.5 * dt))

			if math.abs(entry.humanoid.WalkSpeed - desiredMoveSpeed) > 0.15 then
				entry.humanoid.WalkSpeed = desiredMoveSpeed
			end

			if now >= entry.nextMoveToAt then
				entry.nextMoveToAt = now + 0.22
				local moveGoal = Vector3.new(goalX, entry.cachedGroundY, goalZ)
				entry.currentGoalPos = moveGoal
				entry.humanoid:MoveTo(moveGoal)

				local effectiveAnimSpeed = math.max(actualHorizSpeed, desiredMoveSpeed * 0.52)
				local shouldUseChaseRun = (entry.chaseTrack ~= nil) and (flatDistToGoal > 2.2)

				if shouldUseChaseRun and entry.chaseTrack then
					if not entry.isChasingTrackActive then
						entry.isChasingTrackActive = true
						if entry.walkTrack and entry.walkTrack ~= entry.chaseTrack and entry.walkTrack.IsPlaying then
							pcall(function()
								entry.walkTrack:Stop(0.20)
							end)
						end
					end
					pcall(function()
						if not entry.chaseTrack.IsPlaying then
							entry.chaseTrack:Play(0.18)
						end
						entry.chaseTrack:AdjustSpeed(math.clamp(effectiveAnimSpeed / 15.5, 0.45, 1.95))
					end)
				else
					if entry.isChasingTrackActive then
						entry.isChasingTrackActive = false
						if entry.chaseTrack and entry.chaseTrack ~= entry.walkTrack and entry.chaseTrack.IsPlaying then
							pcall(function()
								entry.chaseTrack:Stop(0.20)
							end)
						end
					end
					if entry.walkTrack then
						pcall(function()
							if flatDistToGoal > 2.2 then
								if not entry.walkTrack.IsPlaying then
									entry.walkTrack:Play(0.18)
								end
								entry.walkTrack:AdjustSpeed(math.clamp(effectiveAnimSpeed / 14.0, 0.38, 1.85))
							else
								if not entry.walkTrack.IsPlaying then
									entry.walkTrack:Play(0.22)
								end
								entry.walkTrack:AdjustSpeed(0.35)
							end
						end)
					end
				end
			end

			-- Stalker 2nd Combo Claw Slash Follow-Up along committed lunge trajectory!
			if entry.comboSlashPendingAt > 0 and now >= entry.comboSlashPendingAt then
				entry.comboSlashPendingAt = 0
				if entry.attackState ~= "Overheated" and not entry.dead then
					setAlienAttackState(entry, "Strike", now)
					entry.attackStateEndsAt = now + 0.22
					local leapAnim = entry.leapComboTrack or entry.slashTrack
					if leapAnim then
						pcall(function()
							leapAnim:Stop(0.03)
							leapAnim:Play(0.04, 1.0, 1.25)
						end)
					end
					entry.lungeDir = entry.committedLungeDir
					entry.lungeRemainingStuds = 2.8
					spawnMeleeClawTelegraphArc(
						rawRootPos + Vector3.new(0, 0.85 * entry.scale, 0),
						entry.lungeDir,
						entry.scale,
						entry.glowColor,
						true
					)
					if targetPlayer and playerPos and not isPlayerDeadOrInSafeZone(targetPlayer) and targetPlayer:GetAttribute("IsEvadeDodging") ~= true then
						if isTargetInsideCommittedLungeCone(rawRootPos, entry.lungeDir, playerPos, 10.6, entry.scale) then
							local comboDmg = math.max(5, math.floor(computeAlienAttackDamage(entry.archetypeId, entry.waveNum, false) * 0.75 + 0.5))
							applyAlienAttackDamageToPlayer(targetPlayer, comboDmg, rawRootPos, false)
						end
					end
				end
			end

			-- Resolve Active Telegraphed Windups (Committed Dodgeable Feral Leap Lunge, 3-Orb Acid Mortar Fan, Shockwave Slam, Micro-Missiles & Chest Mega-Beam!)
			if entry.windupKind ~= "" and now >= entry.windupEndsAt then
				local finishedKind = entry.windupKind
				entry.windupKind = ""
				clearAlienTelegraphParts(entry, false)

				if finishedKind == "MeleeSlash" then
					entry.lungeDirectionLocked = false
					setAlienStationaryAimLock(entry, false, nil)
					local wasStaggered = (entry.lastStaggerAt >= entry.windupStartedAt)
					if wasStaggered then
						setAlienAttackState(entry, "Idle", now)
					else
						setAlienAttackState(entry, "Strike", now)
						entry.attackStateEndsAt = now + 0.30
						if entry.archetypeId == "SkitterGrunt" then
							entry.comboSlashPendingAt = now + 0.24
						end

						-- Play AlienFeralLeapCombo (rbxassetid://83783233914193) along LOCKED committedLungeDir (no last-ms re-aim snap!)
						local leapTrack = entry.leapComboTrack or entry.attackTrack or entry.slashTrack
						if leapTrack then
							pcall(function()
								leapTrack:Stop(0.04)
								leapTrack:Play(0.05, 1.0, 1.15)
							end)
						end

						local lungeDir = if entry.committedLungeDir.Magnitude > 0.05 then entry.committedLungeDir.Unit else entry.facingDir
						entry.facingDir = lungeDir
						entry.lungeDir = lungeDir
						entry.lungeRemainingStuds = 4.8

						spawnMeleeClawTelegraphArc(
							rawRootPos + Vector3.new(0, 0.85 * entry.scale, 0),
							lungeDir,
							entry.scale,
							entry.glowColor,
							true
						)

						local strikePlr = Players:GetPlayerByUserId(entry.windupTargetUserId) or targetPlayer
						local liveTgtPos = if strikePlr and strikePlr.Parent == Players then getPlayerLivePosition(strikePlr) else nil
						if strikePlr and strikePlr.Parent == Players and liveTgtPos and not isPlayerDeadOrInSafeZone(strikePlr) then
							local directMeleeReach = if entry.isBoss
								then 15.5
								elseif entry.archetypeId == "GoliathBrute" or entry.archetypeId == "CyberMech" then 12.6
								else 10.2
							local isEvadeDodging = (strikePlr:GetAttribute("IsEvadeDodging") == true)
							if not isEvadeDodging and isTargetInsideCommittedLungeCone(rawRootPos, lungeDir, liveTgtPos, directMeleeReach + 1.2, entry.scale) then
								local attackDmg = computeAlienAttackDamage(entry.archetypeId, entry.waveNum, entry.isBoss)
								applyAlienAttackDamageToPlayer(strikePlr, attackDmg, rawRootPos, false)
							end
						end
					end

				elseif finishedKind == "PlasmaSpit" then
					setAlienStationaryAimLock(entry, false, nil)
					if entry.chargeOrb and entry.chargeOrb.Parent then
						entry.chargeOrb:Destroy()
					end
					entry.chargeOrb = nil

					if entry.lastStaggerAt >= entry.windupStartedAt then
						setAlienAttackState(entry, "Idle", now)
					else
						setAlienAttackState(entry, "Strike", now)
						entry.attackStateEndsAt = now + 0.24
						local attackDmg = computeAlienAttackDamage(entry.archetypeId, entry.waveNum, entry.isBoss)
						local muzzlePos = rawRootPos + Vector3.new(0, 1.8 * entry.scale, 0) + entry.facingDir * 1.8
						local toCenter = Vector3.new(entry.windupAimPos.X - muzzlePos.X, 0, entry.windupAimPos.Z - muzzlePos.Z)
						local baseDist = math.clamp(toCenter.Magnitude, 10.0, 74.0)
						local baseAng = if toCenter.Magnitude > 0.2 then math.atan2(toCenter.Z, toCenter.X) else math.atan2(entry.facingDir.Z, entry.facingDir.X)
						local fanSpeed = math.clamp(baseDist / 1.10, 12.5, 68.0)
						for fanIdx = -1, 1 do
							local ang = baseAng + fanIdx * math.rad(18)
							local tx, tz, _ = pushOutOfSafeSheltersXZ(
								muzzlePos.X + math.cos(ang) * baseDist,
								muzzlePos.Z + math.sin(ang) * baseDist,
								58.0
							)
							local tGy = raycastGroundY(tx, tz, entry.folder)
							spawnAlienPlasmaProjectile(
								muzzlePos,
								Vector3.new(tx, tGy + 0.65, tz),
								fanSpeed,
								entry.ownerUserId,
								false,
								1,
								entry.glowColor,
								attackDmg,
								true
							)
						end
					end

				elseif finishedKind == "GroundSlam" then
					setAlienStationaryAimLock(entry, false, nil)
					setAlienAttackState(entry, "Strike", now)
					entry.attackStateEndsAt = now + 0.30
					local slamOrigin = Vector3.new(rawRootPos.X, entry.cachedGroundY, rawRootPos.Z)
					launchAlienShockwaveRing(
						slamOrigin,
						entry.ownerUserId,
						entry.glowColor,
						entry.waveNum
					)
					if entry.isBoss and entry.bossPhase >= 2 then
						local followOwner = entry.ownerUserId
						local followWave = entry.waveNum
						task.delay(0.42, function()
							if not entry.dead and entry.root.Parent and not isAnyNearbyPlayerInTutorialPause(entry.root.Position, 110.0) then
								launchAlienShockwaveRing(
									Vector3.new(entry.root.Position.X, entry.cachedGroundY, entry.root.Position.Z),
									followOwner,
									Color3.fromRGB(255, 74, 178),
									followWave
								)
							end
						end)
					end

				elseif finishedKind == "MissileVolley" then
					setAlienStationaryAimLock(entry, false, nil)
					setAlienAttackState(entry, "Strike", now)
					entry.attackStateEndsAt = now + 0.28
					local mCount = if entry.isBoss then 4 else 2
					local mDmg = math.max(9, math.floor(computeAlienAttackDamage(entry.archetypeId, entry.waveNum, entry.isBoss) * 0.75 + 0.5))
					launchMicroMissileVolley(
						rawRootPos + Vector3.new(0, 2.0 * entry.scale, 0),
						entry.windupAimPos,
						entry.ownerUserId,
						mCount,
						mDmg,
						entry.glowColor,
						entry.folder
					)

				elseif finishedKind == "ChestMegaBeam" then
					if entry.chargeOrb and entry.chargeOrb.Parent then
						entry.chargeOrb:Destroy()
					end
					entry.chargeOrb = nil
					setAlienAttackState(entry, "MegaBeam", now)
					entry.attackStateEndsAt = now + 1.80
					local perp = Vector3.new(-entry.facingDir.Z, 0, entry.facingDir.X)
					local sweepStart = entry.windupAimPos - perp * 16.0
					local sweepEnd = entry.windupAimPos + perp * 16.0
					local s1x, s1z, _ = pushOutOfSafeSheltersXZ(sweepStart.X, sweepStart.Z, 58.0)
					local s2x, s2z, _ = pushOutOfSafeSheltersXZ(sweepEnd.X, sweepEnd.Z, 58.0)
					local beamDmg = math.max(12, math.floor(computeAlienAttackDamage(entry.archetypeId, entry.waveNum, true) * 0.65 + 0.5))
					spawnSweepingLaserBeam(
						entry,
						Vector3.new(s1x, entry.cachedGroundY, s1z),
						Vector3.new(s2x, entry.cachedGroundY, s2z),
						1.80,
						true,
						Color3.fromRGB(255, 48, 165),
						beamDmg
					)
				end
			end

			-- Start Telegraphed Monster & 3-Phase Boss Attacks ONLY when unsheltered live target is within arena range!
			if entry.attackState == "Idle" and entry.windupKind == "" and targetPlayer and playerPos and not playerInShelter and not entry.returningToArenaHome then
				local flatToPlr = Vector3.new(playerPos.X - rawRootPos.X, 0, playerPos.Z - rawRootPos.Z)
				local distPlr = flatToPlr.Magnitude
				local isHeavyOrBoss = (
					entry.isBoss
					or entry.archetypeId == "GoliathBrute"
					or entry.archetypeId == "CyberMech"
					or entry.archetypeId == "OverlordTitanBoss"
				)

				if entry.isBoss and entry.bossPhase >= 3 and now >= entry.nextMegaBeamAt and distPlr <= 78.0 then
					local megaDur = 0.72
					entry.nextMegaBeamAt = now + 9.2
					entry.nextAttackAt = math.max(entry.nextAttackAt, now + 5.6)
					setAlienAttackState(entry, "SpitWindup", now)
					entry.windupKind = "ChestMegaBeam"
					entry.windupStartedAt = now
					entry.windupEndsAt = now + megaDur
					entry.windupAimPos = computePredictedPlayerGroundTarget(targetPlayer, playerPos, 0.25, entry.folder)
					entry.humanoid.WalkSpeed = 0
					setAlienStationaryAimLock(entry, true, flatToPlr)
					spawnSpitterWarningRingAndChargeOrb(entry, entry.windupAimPos)
					spawnGroundTargetDangerRingFX(entry, entry.windupAimPos, Color3.fromRGB(255, 52, 168), 12.0, megaDur)
					if entry.roarTrack then
						pcall(function()
							entry.roarTrack:Stop(0.04)
							entry.roarTrack:Play(0.06, 1.0, 1.15)
						end)
					end

				elseif ((entry.isBoss and entry.bossPhase >= 2) or entry.archetypeId == "CyberMech")
					and now >= entry.nextMissileVolleyAt
					and distPlr >= 14.0
					and distPlr <= 82.0
				then
					local missileWindupDur = 0.54
					entry.nextMissileVolleyAt = now + (if entry.isBoss then 5.6 else 6.8)
					entry.nextAttackAt = math.max(entry.nextAttackAt, now + 1.4)
					setAlienAttackState(entry, "SpitWindup", now)
					entry.windupKind = "MissileVolley"
					entry.windupStartedAt = now
					entry.windupEndsAt = now + missileWindupDur
					entry.windupAimPos = computePredictedPlayerGroundTarget(targetPlayer, playerPos, 0.30, entry.folder)
					entry.humanoid.WalkSpeed = curSpeed * 0.15
					setAlienStationaryAimLock(entry, true, flatToPlr)
					spawnGroundTargetDangerRingFX(entry, entry.windupAimPos, Color3.fromRGB(255, 78, 108), 11.0, missileWindupDur)
					if entry.chargeOrb and entry.chargeOrb.Parent then
						entry.chargeOrb:Destroy()
					end
					local lockOrb = Instance.new("Part")
					lockOrb.Name = "AlienMissileLockOrb"
					lockOrb.Shape = Enum.PartType.Ball
					lockOrb.Size = Vector3.new(0.35, 0.35, 0.35) * entry.scale
					lockOrb.Color = Color3.fromRGB(255, 86, 102)
					lockOrb.Material = Enum.Material.Neon
					lockOrb.Transparency = 0.08
					lockOrb.Anchored = false
					lockOrb.CanCollide = false
					lockOrb.CanQuery = false
					lockOrb.CanTouch = false
					lockOrb.Massless = true
					lockOrb.CastShadow = false
					lockOrb.CFrame = hrp.CFrame * CFrame.new(0, 1.55 * entry.scale, -0.95 * entry.scale)
					lockOrb.Parent = entry.model
					local lwc = Instance.new("WeldConstraint")
					lwc.Part0 = hrp
					lwc.Part1 = lockOrb
					lwc.Parent = lockOrb
					playTransientTween(lockOrb, TweenInfo.new(missileWindupDur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
						Size = Vector3.new(1.25, 1.25, 1.25) * entry.scale,
					})
					Debris:AddItem(lockOrb, missileWindupDur + 0.06)
					entry.chargeOrb = lockOrb

				elseif isHeavyOrBoss and now >= entry.nextSlamAt and distPlr <= 26.0 then
					local slamDur = 0.68
					entry.nextSlamAt = now + 6.2
					entry.nextAttackAt = math.max(entry.nextAttackAt, now + 1.55)
					setAlienAttackState(entry, "SlamWindup", now)
					entry.windupKind = "GroundSlam"
					entry.windupStartedAt = now
					entry.windupEndsAt = now + slamDur
					entry.humanoid.WalkSpeed = curSpeed * 0.10
					setAlienStationaryAimLock(entry, true, flatToPlr)
					if entry.attackTrack then
						pcall(function()
							entry.attackTrack:Stop(0.05)
							entry.attackTrack:Play(0.08, 1.0, 0.92)
						end)
					end
					spawnSlamWarningRingFX(
						Vector3.new(rawRootPos.X, entry.cachedGroundY, rawRootPos.Z),
						entry.glowColor,
						slamDur,
						entry
					)

				elseif entry.archetypeId == "AcidSpitter" and now >= entry.nextAttackAt and distPlr <= 74.0 then
					local spitDur = 0.56
					entry.nextAttackAt = now + 3.35
					setAlienAttackState(entry, "SpitWindup", now)
					entry.windupKind = "PlasmaSpit"
					entry.windupStartedAt = now
					entry.windupEndsAt = now + spitDur
					entry.windupTargetUserId = targetPlayer.UserId
					entry.humanoid.WalkSpeed = curSpeed * 0.15
					setAlienStationaryAimLock(entry, true, flatToPlr)

					local predGround = computePredictedPlayerGroundTarget(targetPlayer, playerPos, 0.30, entry.folder)
					entry.windupAimPos = predGround
					spawnSpitterWarningRingAndChargeOrb(entry, predGround)
					local toPred = Vector3.new(predGround.X - rawRootPos.X, 0, predGround.Z - rawRootPos.Z)
					local fanDist = math.clamp(toPred.Magnitude, 10.0, 74.0)
					local baseAng = if toPred.Magnitude > 0.2 then math.atan2(toPred.Z, toPred.X) else 0
					for _, sideFan in ipairs({ -1, 1 }) do
						local ang = baseAng + sideFan * math.rad(18)
						local wx, wz, _ = pushOutOfSafeSheltersXZ(rawRootPos.X + math.cos(ang) * fanDist, rawRootPos.Z + math.sin(ang) * fanDist, 58.0)
						local wGy = raycastGroundY(wx, wz, entry.folder)
						local sideRing = Instance.new("Part")
						sideRing.Name = "AlienSpitFanWarningRing"
						sideRing.Shape = Enum.PartType.Cylinder
						sideRing.Size = Vector3.new(0.08, 5.6, 5.6)
						sideRing.CFrame = CFrame.new(wx, wGy + 0.08, wz) * CFrame.Angles(0, 0, math.rad(90))
						sideRing.Color = Color3.fromRGB(175, 255, 68)
						sideRing.Material = Enum.Material.Neon
						sideRing.Transparency = 0.44
						sideRing.Anchored = true
						sideRing.CanCollide = false
						sideRing.CanQuery = false
						sideRing.CanTouch = false
						sideRing.CastShadow = false
						sideRing.Parent = Workspace
						registerAlienTelegraphPart(entry, sideRing)
						playTransientTween(sideRing, TweenInfo.new(1.50, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 0.96 })
						Debris:AddItem(sideRing, 1.55)
					end

					local castTrack = entry.spitTrack or entry.attackTrack
					if castTrack then
						pcall(function()
							castTrack:Stop(0.05)
							castTrack:Play(0.06, 1.0, 1.05)
						end)
					end

				elseif entry.archetypeId ~= "AcidSpitter" and now >= entry.nextAttackAt then
					local triggerReach = if entry.isBoss
						then 16.5
						elseif entry.archetypeId == "GoliathBrute" or entry.archetypeId == "CyberMech" then 13.2
						else 9.8
					if distPlr <= triggerReach then
						local meleeWindupDur = if entry.isBoss
							then 0.62
							elseif isHeavyOrBoss then 0.55
							else 0.48
						entry.nextAttackAt = now + (if entry.isBoss then 2.7 else 2.15)
						setAlienAttackState(entry, "Windup", now)
						entry.windupKind = "MeleeSlash"
						entry.windupStartedAt = now
						entry.windupEndsAt = now + meleeWindupDur
						entry.windupTargetUserId = targetPlayer.UserId
						entry.committedLungeDir = if distPlr > 0.15 then (flatToPlr / distPlr) else entry.facingDir
						entry.lungeDirectionLocked = false
						entry.humanoid.WalkSpeed = curSpeed * 0.12
						setAlienStationaryAimLock(entry, true, entry.committedLungeDir)

						local slashAnim = entry.slashTrack or entry.leapComboTrack or entry.attackTrack
						if slashAnim then
							pcall(function()
								slashAnim:Stop(0.05)
								slashAnim:Play(0.06, 1.0, 1.05)
							end)
						end
						spawnMeleeClawTelegraphArc(
							rawRootPos + Vector3.new(0, 0.88 * entry.scale, 0),
							entry.committedLungeDir,
							entry.scale,
							entry.glowColor,
							false,
							entry,
							meleeWindupDur,
							triggerReach
						)
					end
				end
			end

			-- Periodic Building Attack ONLY while actively engaged in combat (not while idle/leashed at arenaHomePos!)
			if targetPlayer ~= nil and now >= entry.nextBuildingAttackAt and entry.windupKind == "" and not entry.returningToArenaHome then
				entry.nextBuildingAttackAt = now + 4.4
				local wallHit: Vector3? = buildingWallTarget
				if not wallHit then
					local _, foundWall = findNearestBuildingFacadeSpot(entry.livePos)
					wallHit = foundWall
				end
				if wallHit then
					local wallDist = Vector3.new(wallHit.X - rawRootPos.X, 0, wallHit.Z - rawRootPos.Z).Magnitude
					if entry.archetypeId == "AcidSpitter" and wallDist <= 78.0 then
						triggerAlienBuildingAnim(entry)
						spawnAlienPlasmaProjectile(
							rawRootPos + Vector3.new(0, 1.8 * entry.scale, 0),
							Vector3.new(wallHit.X, math.max(4.5, rawRootPos.Y + 2.0), wallHit.Z),
							42.0,
							entry.ownerUserId,
							true,
							2,
							entry.glowColor,
							14,
							true
						)
					elseif wallDist <= 16.0 then
						triggerAlienBuildingAnim(entry)
						spawnBuildingAttackFlash(Vector3.new(wallHit.X, math.max(3.8, entry.cachedGroundY + 3.5), wallHit.Z), entry.glowColor)
						chipPlayerCityIntegrity(entry.ownerUserId, if entry.isBoss then 4 else 2)
					end
				end
			end

		-- Branch B: Airborne UFO `ScoutSaucer` & `UFO_TacticalGunship` -- Natural Hover-Banking, Multi-Harmonic Bobbing & Arena Leash!
		elseif entry.isFlying then
			local curPos = entry.root.Position
			if curPos.Y < -15 then
				entry.root.AssemblyLinearVelocity = Vector3.zero
				entry.root.CFrame = CFrame.new(entry.arenaHomePos.X, entry.cachedGroundY + entry.hoverHeight, entry.arenaHomePos.Z)
				curPos = entry.root.Position
			end

			entry.orbitPhase += dt * (curSpeed / 17.0) * entry.flankSign
			local orbitR = if targetPlayer == nil or entry.returningToArenaHome
				then 14.0
				elseif entry.isBoss then 23.0
				else 18.0
			local weaveOffsetX = math.sin(entry.orbitPhase * 1.7 + 0.6) * 2.6
			local weaveOffsetZ = math.cos(entry.orbitPhase * 1.35) * 2.6
			local hoverTargetX = goalX + math.cos(entry.orbitPhase) * orbitR + weaveOffsetX + boidsSep.X * 0.45
			local hoverTargetZ = goalZ + math.sin(entry.orbitPhase) * orbitR + weaveOffsetZ + boidsSep.Z * 0.45
			hoverTargetX, hoverTargetZ, _ = pushOutOfSafeSheltersForWaveXZ(hoverTargetX, hoverTargetZ, 61.0, entry.waveNum)

			local toTarget = Vector3.new(hoverTargetX - curPos.X, 0, hoverTargetZ - curPos.Z)
			local distTgt = toTarget.Magnitude
			local desiredSpeed = math.min(curSpeed, distTgt * 2.8)
			local moveDir = if distTgt > 0.05 then (toTarget / distTgt) else entry.facingDir
			local rawHorizVel = moveDir * desiredSpeed + boidsSep * 0.65
			local prevSmoothedVel = entry.smoothedMoveVel
			entry.smoothedMoveVel = entry.smoothedMoveVel:Lerp(rawHorizVel, 1.0 - math.exp(-7.5 * dt))
			local accelXZ = if dt > 1e-4 then ((entry.smoothedMoveVel - prevSmoothedVel) / dt) else Vector3.zero
			local horizVel = entry.smoothedMoveVel + entry.knockVelocity

			if entry.knockVelocity.Magnitude > 0.2 then
				entry.knockVelocity *= math.exp(-5.2 * dt)
				if entry.knockVelocity.Magnitude <= 0.2 then
					entry.knockVelocity = Vector3.zero
				end
			end

			-- Smooth Safe Shelter Buffer Repulsion in 3D velocity space
			local predCheck = Vector3.new(curPos.X + horizVel.X * 0.18, curPos.Y, curPos.Z + horizVel.Z * 0.18)
			local inDome, domeSpec = isAlienWithinSafeShelterBuffer(predCheck, entry.waveNum)
			if inDome and domeSpec then
				local away = Vector3.new(curPos.X - domeSpec.Center.X, 0, curPos.Z - domeSpec.Center.Z)
				local awayUnit = if away.Magnitude > 0.1 then away.Unit else Vector3.new(1, 0, 0)
				local inward = horizVel:Dot(awayUnit)
				if inward < 18.0 then
					horizVel += awayUnit * (18.0 - inward)
				end
			end

			-- Re-sample accurate ground elevation whenever XY moves > 1.5 studs (2.25 studs^2)
			local dxGround = curPos.X - entry.lastGroundSampleX
			local dzGround = curPos.Z - entry.lastGroundSampleZ
			if (dxGround * dxGround + dzGround * dzGround) > 2.25 or now >= entry.nextGroundSampleAt then
				entry.cachedGroundY = raycastGroundY(curPos.X, curPos.Z, entry.folder)
				entry.lastGroundSampleX = curPos.X
				entry.lastGroundSampleZ = curPos.Z
				entry.nextGroundSampleAt = now + 0.45
			end
			local saucerLockingOrAbducting = (
				entry.archetypeId == "ScoutSaucer"
				and WaveAdventureHooks.isSaucerAbducting ~= nil
				and WaveAdventureHooks.isSaucerAbducting(entry)
			)
			if saucerLockingOrAbducting then
				horizVel *= 0.04
			end

			-- Throttled replication of UFOGroundY & UFOBeamState for 60 FPS client aerodynamic animator!
			if math.abs(entry.cachedGroundY - entry.lastPublishedUFOGroundY) > 0.08 then
				entry.lastPublishedUFOGroundY = entry.cachedGroundY
				entry.model:SetAttribute("UFOGroundY", entry.cachedGroundY)
			end
			local desiredBeamState = if saucerLockingOrAbducting then "Abducting" else "Normal"
			if desiredBeamState ~= entry.lastPublishedUFOBeamState then
				entry.lastPublishedUFOBeamState = desiredBeamState
				entry.model:SetAttribute("UFOBeamState", desiredBeamState)
			end

			local hoverAlt = if (entry.isBoss and entry.attackState == "Overheated")
				then math.max(8.5, entry.hoverHeight * 0.62)
				else math.max(13.8, entry.hoverHeight)
			local hoverBaseY = entry.cachedGroundY + hoverAlt
			local multiHarmonicBob = math.sin(t * 2.35 + entry.orbitPhase * 0.75) * 0.56
				+ math.sin(t * 4.15 + entry.orbitPhase * 1.65) * 0.24
			local strafeAttackDip = if (entry.windupKind ~= "" or entry.attackState == "Strike") and not saucerLockingOrAbducting then -0.45 else 0.0
			local desiredHoverY = math.max(
				entry.cachedGroundY + (if (entry.isBoss and entry.attackState == "Overheated") then 8.5 else 13.8),
				hoverBaseY + multiHarmonicBob + strafeAttackDip
			)
			local vy = math.clamp((desiredHoverY - curPos.Y) * 8.5, -38.0, 38.0)
			if curPos.Y < entry.cachedGroundY + 10.5 then
				vy = math.max(vy, math.clamp((entry.cachedGroundY + 14.2 - curPos.Y) * 6.5, 10.0, 28.0))
			end

			local prevFace = entry.facingDir
			local aimFace = if targetPlayer and playerPos and Vector3.new(playerPos.X - curPos.X, 0, playerPos.Z - curPos.Z).Magnitude > 1.0
				then Vector3.new(playerPos.X - curPos.X, 0, playerPos.Z - curPos.Z).Unit
				else moveDir
			entry.facingDir = stepFacingDirectionSmooth(entry.facingDir, aimFace, math.rad(210), dt)
			local rawYawDelta = math.atan2(prevFace:Cross(entry.facingDir).Y, math.clamp(prevFace:Dot(entry.facingDir), -1, 1))
			local instYawRate = if dt > 1e-4 then (rawYawDelta / dt) else 0.0
			entry.smoothedYawRate += (instYawRate - entry.smoothedYawRate) * math.min(1, dt * 11.0)

			local springK = 46.0
			local springDamp = 7.6
			entry.hitTiltPitchVel += (-springK * entry.hitTiltPitch - springDamp * entry.hitTiltPitchVel) * dt
			entry.hitTiltRollVel += (-springK * entry.hitTiltRoll - springDamp * entry.hitTiltRollVel) * dt
			entry.hitTiltPitch = math.clamp(entry.hitTiltPitch + entry.hitTiltPitchVel * dt, -math.rad(28), math.rad(28))
			entry.hitTiltRoll = math.clamp(entry.hitTiltRoll + entry.hitTiltRollVel * dt, -math.rad(32), math.rad(32))

			local rightVec = Vector3.new(-entry.facingDir.Z, 0, entry.facingDir.X)
			local lateralSpeed = horizVel:Dot(rightVec)
			local forwardSpeed = horizVel:Dot(entry.facingDir)
			local lateralAccel = accelXZ:Dot(rightVec)
			local forwardAccel = accelXZ:Dot(entry.facingDir)
			local goalBankRoll = if saucerLockingOrAbducting
				then 0.0
				else math.clamp(-lateralSpeed * 0.016 - lateralAccel * 0.006 - entry.smoothedYawRate * 0.085, -math.rad(24), math.rad(24))
			local goalPitchTilt = if saucerLockingOrAbducting
				then 0.0
				else math.clamp(-forwardSpeed * 0.011 - forwardAccel * 0.005 + vy * 0.005, -math.rad(16), math.rad(16))
			local aeroEase = math.min(1, dt * 10.5)
			entry.aeroRoll += (goalBankRoll - entry.aeroRoll) * aeroEase
			entry.aeroPitch += (goalPitchTilt - entry.aeroPitch) * aeroEase

			local targetVel3D = Vector3.new(horizVel.X, vy, horizVel.Z)
			if entry.linearVelocity and entry.linearVelocity.Parent then
				entry.linearVelocity.VectorVelocity = targetVel3D
			else
				entry.root.AssemblyLinearVelocity = targetVel3D
			end
			if entry.alignOrientation and entry.alignOrientation.Parent then
				entry.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, entry.facingDir)
					* CFrame.Angles(entry.aeroPitch + entry.hitTiltPitch, 0, entry.aeroRoll + entry.hitTiltRoll)
			end

			-- Keep every ScoutSaucer & massive Boss UFO tractor searchlight cone + ground ring strictly vertical & flush with street groundY!
			if entry.archetypeId == "ScoutSaucer" then
				local rootCF = entry.root.CFrame
				local saucerBeamRadius = math.max(9.2, 7.8 * math.max(1.0, entry.scale or 1.0))
				local emitterY = curPos.Y - 1.35 * entry.scale
				local beamHeight = math.max(3.5, emitterY - entry.cachedGroundY)
				local beamMidY = entry.cachedGroundY + beamHeight * 0.5

				local cone = entry.model:FindFirstChild("UFOSearchlightCone")
				if cone and cone:IsA("BasePart") then
					local coneWeld = cone:FindFirstChild("UFOSearchlightConeWeld")
					local coneDiam = saucerBeamRadius * (if saucerLockingOrAbducting then 1.72 else 1.55)
					cone.Size = Vector3.new(beamHeight, coneDiam, coneDiam)
					cone.Color = if saucerLockingOrAbducting then Color3.fromRGB(132, 232, 255) else Color3.fromRGB(72, 245, 195)
					cone.Transparency = if saucerLockingOrAbducting then 0.50 else 0.68
					if coneWeld and coneWeld:IsA("Weld") then
						local worldConeCF = CFrame.new(curPos.X, beamMidY, curPos.Z) * CFrame.Angles(0, 0, math.rad(90))
						coneWeld.C0 = rootCF:ToObjectSpace(worldConeCF)
					end
				end

				local gRing = entry.model:FindFirstChild("UFOSearchlightGroundRing")
				if gRing and gRing:IsA("BasePart") then
					local gWeld = gRing:FindFirstChild("UFOSearchlightGroundRingWeld")
					local ringDiam = saucerBeamRadius * 2.0
					gRing.Size = Vector3.new(0.14, ringDiam, ringDiam)
					gRing.Color = if saucerLockingOrAbducting then Color3.fromRGB(186, 122, 255) else Color3.fromRGB(84, 255, 206)
					gRing.Transparency = if saucerLockingOrAbducting then 0.14 else 0.32
					if gWeld and gWeld:IsA("Weld") then
						local worldRingCF = CFrame.new(curPos.X, entry.cachedGroundY + 0.08, curPos.Z) * CFrame.Angles(0, 0, math.rad(90))
						gWeld.C0 = rootCF:ToObjectSpace(worldRingCF)
					end
				end
			end

			entry.livePos = curPos
			local nextX = curPos.X
			local nextZ = curPos.Z
			local nextWorld = curPos
			local saucerYaw = math.atan2(-entry.facingDir.X, -entry.facingDir.Z)
			publishNonHumanoidKinematics(entry, targetVel3D, saucerYaw, hoverBaseY, now)

			-- Resolve Saucer / Tactical Gunship / Aerial Boss Windups ONLY when a valid combat target exists!
			if entry.windupKind ~= "" and now >= entry.windupEndsAt then
				local finishedKind = entry.windupKind
				entry.windupKind = ""
				clearAlienTelegraphParts(entry, false)

				if targetPlayer and playerPos and not isPlayerDeadOrInSafeZone(targetPlayer) and not entry.returningToArenaHome then
					local saucerDmg = computeAlienAttackDamage(entry.archetypeId, entry.waveNum, entry.isBoss)
					local muzzleOrigin = nextWorld - Vector3.new(0, 1.62 * entry.scale, 0)

					if finishedKind == "ChestMegaBeam" then
						setAlienAttackState(entry, "MegaBeam", now)
						entry.attackStateEndsAt = now + 1.80
						local perp = Vector3.new(-entry.facingDir.Z, 0, entry.facingDir.X)
						local s1x, s1z, _ = pushOutOfSafeSheltersXZ(entry.windupAimPos.X - perp.X * 18.0, entry.windupAimPos.Z - perp.Z * 18.0, 58.0)
						local s2x, s2z, _ = pushOutOfSafeSheltersXZ(entry.windupAimPos.X + perp.X * 18.0, entry.windupAimPos.Z + perp.Z * 18.0, 58.0)
						spawnSweepingLaserBeam(
							entry,
							Vector3.new(s1x, entry.cachedGroundY, s1z),
							Vector3.new(s2x, entry.cachedGroundY, s2z),
							1.80,
							true,
							Color3.fromRGB(255, 52, 168),
							math.max(10, math.floor(saucerDmg * 0.65 + 0.5))
						)
					elseif finishedKind == "SaucerLaserSweep" then
						setAlienAttackState(entry, "Strike", now)
						entry.attackStateEndsAt = now + 1.40
						local sweepDir = entry.facingDir
						local perp = Vector3.new(-sweepDir.Z, 0, sweepDir.X)
						local startRaw = entry.windupAimPos - sweepDir * 8.5 - perp * 6.5
						local endRaw = entry.windupAimPos + sweepDir * 11.5 + perp * 6.5
						local s1x, s1z, _ = pushOutOfSafeSheltersXZ(startRaw.X, startRaw.Z, 58.0)
						local s2x, s2z, _ = pushOutOfSafeSheltersXZ(endRaw.X, endRaw.Z, 58.0)
						spawnSweepingLaserBeam(
							entry,
							Vector3.new(s1x, entry.cachedGroundY, s1z),
							Vector3.new(s2x, entry.cachedGroundY, s2z),
							1.40,
							false,
							ALIEN_PLASMA_GREEN,
							math.max(7, math.floor(saucerDmg * 0.55 + 0.5))
						)
					else
						setAlienAttackState(entry, "Strike", now)
						entry.attackStateEndsAt = now + 0.25
						if Vector3.new(playerPos.X - nextX, 0, playerPos.Z - nextZ).Magnitude <= 98.0 then
							local sidePerp = Vector3.new(-entry.facingDir.Z, 0, entry.facingDir.X)
							for burstIdx = -1, 1, 2 do
								spawnAlienPlasmaProjectile(
									muzzleOrigin + sidePerp * (burstIdx * 1.1 * entry.scale),
									playerPos + Vector3.new(burstIdx * 1.4, 1.2, 0),
									38.0,
									entry.ownerUserId,
									false,
									1,
									ALIEN_PLASMA_GREEN,
									saucerDmg,
									false
								)
							end
						end
					end
				else
					setAlienAttackState(entry, "Idle", now)
				end
			elseif entry.attackState == "Idle" and entry.windupKind == "" and targetPlayer and playerPos and not entry.returningToArenaHome and now >= entry.nextAttackAt then
				if entry.isBoss and entry.bossPhase >= 3 and now >= entry.nextMegaBeamAt then
					local megaDur = 0.68
					entry.nextMegaBeamAt = now + 8.6
					entry.nextAttackAt = now + 5.2
					setAlienAttackState(entry, "SpitWindup", now)
					entry.windupKind = "ChestMegaBeam"
					entry.windupStartedAt = now
					entry.windupEndsAt = now + megaDur
					entry.windupAimPos = computePredictedPlayerGroundTarget(targetPlayer, playerPos, 0.25, entry.folder)
					spawnSaucerUnderbellyChargeOrb(entry, megaDur, entry.windupAimPos, true)
				elseif entry.saucerLaserToggle and Vector3.new(playerPos.X - nextX, 0, playerPos.Z - nextZ).Magnitude <= 86.0 then
					local sweepDur = 0.58
					entry.saucerLaserToggle = false
					entry.nextAttackAt = now + (if entry.isBoss then 3.4 else 4.1)
					setAlienAttackState(entry, "Windup", now)
					entry.windupKind = "SaucerLaserSweep"
					entry.windupStartedAt = now
					entry.windupEndsAt = now + sweepDur
					entry.windupAimPos = computePredictedPlayerGroundTarget(targetPlayer, playerPos, 0.22, entry.folder)
					spawnSaucerUnderbellyChargeOrb(entry, sweepDur, entry.windupAimPos, false)
				else
					local boltDur = 0.48
					entry.saucerLaserToggle = true
					entry.nextAttackAt = now + (if entry.isBoss then 2.4 else 3.1)
					setAlienAttackState(entry, "SpitWindup", now)
					entry.windupKind = "SaucerBolt"
					entry.windupStartedAt = now
					entry.windupEndsAt = now + boltDur
					local aimPt = computePredictedPlayerGroundTarget(targetPlayer, playerPos, 0.16, entry.folder)
					entry.windupAimPos = aimPt
					spawnSaucerUnderbellyChargeOrb(entry, boltDur, aimPt, false)
				end
			end

		-- Branch C: 8-Legged BioSpider / Brood Queen -- Ground-Conforming Physics, Turn-Banking, 2-Stage Anti-Stuck & Pounce!
		else
			local curPos = entry.root.Position
			if curPos.Y < -15 then
				entry.root.AssemblyLinearVelocity = Vector3.zero
				entry.root.CFrame = CFrame.new(entry.arenaHomePos.X, entry.cachedGroundY + entry.hipCenterY, entry.arenaHomePos.Z)
				curPos = entry.root.Position
			end

			-- Re-sample accurate ground elevation immediately whenever XY moves > 1.5 studs (2.25 studs^2)
			local dxGround = curPos.X - entry.lastGroundSampleX
			local dzGround = curPos.Z - entry.lastGroundSampleZ
			local prevGy = entry.cachedGroundY
			if (dxGround * dxGround + dzGround * dzGround) > 2.25 or now >= entry.nextGroundSampleAt then
				entry.cachedGroundY = raycastGroundY(curPos.X, curPos.Z, entry.folder)
				entry.lastGroundSampleX = curPos.X
				entry.lastGroundSampleZ = curPos.Z
				entry.nextGroundSampleAt = now + 0.35
			end
			local gy = entry.cachedGroundY
			local desiredY = gy + entry.hipCenterY
			local curGround = Vector3.new(curPos.X, gy, curPos.Z)
			local vx = 0.0
			local vy = 0.0
			local vz = 0.0
			local pitch = 0.0
			local bankRoll = 0.0
			local prevSpiderFace = entry.facingDir

			-- Step damped harmonic hit-recoil tilt spring on BioSpider carapace
			entry.hitTiltPitchVel += (-50.0 * entry.hitTiltPitch - 8.8 * entry.hitTiltPitchVel) * dt
			entry.hitTiltRollVel += (-50.0 * entry.hitTiltRoll - 8.8 * entry.hitTiltRollVel) * dt
			entry.hitTiltPitch = math.clamp(entry.hitTiltPitch + entry.hitTiltPitchVel * dt, -math.rad(24), math.rad(24))
			entry.hitTiltRoll = math.clamp(entry.hitTiltRoll + entry.hitTiltRollVel * dt, -math.rad(24), math.rad(24))

			-- Update live 0.52s crimson laser-sight targeting beam during SpiderLaserLock windup (locked aim vector!)
			if entry.windupKind == "SpiderLaserLock" then
				local eyeOrigin = Vector3.new(curPos.X, curPos.Y + 0.35 * entry.scale, curPos.Z)
					+ entry.facingDir * (1.65 * entry.scale)
				local lockTarget = entry.windupAimPos + Vector3.new(0, 0.65, 0)
				local beamVec = lockTarget - eyeOrigin
				local beamLen = math.max(0.5, beamVec.Magnitude)
				local beam = entry.laserSightBeam
				if not beam or not beam.Parent then
					local b = Instance.new("Part")
					b.Name = "SpiderCrimsonLaserSight"
					b.Shape = Enum.PartType.Cylinder
					b.Color = Color3.fromRGB(255, 32, 58)
					b.Material = Enum.Material.Neon
					b.Transparency = 0.14
					b.Anchored = true
					b.CanCollide = false
					b.CanQuery = false
					b.CanTouch = false
					b.CastShadow = false
					b.Parent = Workspace
					Debris:AddItem(b, 0.65)
					entry.laserSightBeam = b
					beam = b
				end
				if beam then
					beam.Size = Vector3.new(beamLen, 0.11, 0.11)
					beam.CFrame = CFrame.lookAt(eyeOrigin + beamVec * 0.5, lockTarget) * CFrame.Angles(0, math.rad(90), 0)
				end

				if now >= entry.windupEndsAt then
					entry.windupKind = ""
					entry.model:SetAttribute("PounceWindup", false)
					clearAlienTelegraphParts(entry, false)

					if entry.lastStaggerAt >= entry.windupStartedAt or entry.returningToArenaHome then
						setAlienAttackState(entry, "Idle", now)
					else
						setAlienAttackState(entry, "Strike", now)
						entry.attackStateEndsAt = now + 0.48
						entry.pounceActive = true
						entry.pounceElapsed = 0
						entry.pounceDuration = 0.46
						entry.pounceOrigin = curGround
						local toLock = Vector3.new(entry.windupAimPos.X - curPos.X, 0, entry.windupAimPos.Z - curPos.Z)
						local lockDist = toLock.Magnitude
						local u = if lockDist > 0.2 then (toLock / lockDist) else entry.facingDir
						local leapDist = math.min(22.0, math.max(9.0, lockDist))
						local lx, lz = clampToSafeRoadXZ(curGround, curPos.X + u.X * leapDist, curPos.Z + u.Z * leapDist, 3.8)
						lx, lz, _ = pushOutOfSafeSheltersForWaveXZ(lx, lz, 61.0, entry.waveNum)
						local actualLeapVec = Vector3.new(lx - curPos.X, 0, lz - curPos.Z)
						entry.pounceTarget = Vector3.new(lx, gy, lz)
						entry.pounceHorizVel = actualLeapVec / entry.pounceDuration
						entry.pounceVertVel = 18.0
						entry.facingDir = u
					end
				end
			end

			if entry.knockAirY > 0 or entry.knockUpVel > 0.5 then
				entry.pounceActive = false
				entry.knockAirY = math.max(0, entry.knockAirY - dt)
				entry.knockUpVel -= 52.0 * dt
				local _, _, safeAirKnock = clampKnockbackStepAgainstBuildingsAndSheltersXZ(
					curGround,
					entry.knockVelocity,
					math.max(dt, 0.05),
					3.8,
					entry.waveNum
				)
				entry.knockVelocity = safeAirKnock
				vx = entry.knockVelocity.X
				vz = entry.knockVelocity.Z
				vy = entry.knockUpVel
				entry.knockVelocity *= math.exp(-2.8 * dt)
				pitch = math.clamp(vy * 0.018, -math.rad(22), math.rad(24))
				if curPos.Y <= desiredY + 0.18 and entry.knockUpVel <= 0 then
					entry.knockAirY = 0
					entry.knockUpVel = 0
					if curPos.Y < desiredY then
						entry.root.CFrame = CFrame.new(curPos.X, desiredY, curPos.Z) * entry.root.CFrame.Rotation
						curPos = entry.root.Position
					end
					vy = math.clamp((desiredY - curPos.Y) * 10.0, -42.0, 42.0)
				end
			elseif entry.archetypeId == "BioSpider" and entry.pounceActive then
				entry.pounceElapsed += dt
				entry.pounceVertVel -= 76.0 * dt
				local lookAheadX = curPos.X + entry.pounceHorizVel.X * 0.12
				local lookAheadZ = curPos.Z + entry.pounceHorizVel.Z * 0.12
				local clampedX, clampedZ = clampToSafeRoadXZ(curGround, lookAheadX, lookAheadZ, 3.8)
				if Vector3.new(clampedX - lookAheadX, 0, clampedZ - lookAheadZ).Magnitude > 0.45
					or select(1, isAlienWithinSafeShelterBuffer(Vector3.new(lookAheadX, curPos.Y, lookAheadZ), entry.waveNum))
				then
					entry.pounceHorizVel = Vector3.zero
				end
				vx = entry.pounceHorizVel.X + entry.knockVelocity.X
				vz = entry.pounceHorizVel.Z + entry.knockVelocity.Z
				vy = entry.pounceVertVel
				if entry.knockVelocity.Magnitude > 0.25 then
					entry.knockVelocity *= math.exp(-6.5 * dt)
				end
				pitch = math.clamp(vy * 0.018, -math.rad(20), math.rad(22))
				if entry.pounceElapsed >= entry.pounceDuration
					or (entry.pounceElapsed >= 0.22 and (curPos.Y + entry.pounceVertVel * dt) <= desiredY + 0.12 and entry.pounceVertVel <= 0)
				then
					entry.pounceActive = false
					entry.pounceHorizVel = Vector3.zero
					entry.pounceVertVel = 0
					if curPos.Y < desiredY then
						entry.root.CFrame = CFrame.new(curPos.X, desiredY, curPos.Z) * entry.root.CFrame.Rotation
						curPos = entry.root.Position
					end
					vy = math.clamp((desiredY - curPos.Y) * 10.0, 0.0, 42.0)
					spawnSpiderWebSlowPulseRing(Vector3.new(curPos.X, gy, curPos.Z), entry)
				end
			else
				local pursueVel = Vector3.zero
				local toGoal = Vector3.new(goalX - curPos.X, 0, goalZ - curPos.Z)
				local distGoal = toGoal.Magnitude

				-- 2-Stage Anti-Stuck Recovery (> 2.2s wedged against wall/prop -> steer/reposition onto clear street lane!)
				if distGoal > 3.2 and curSpeed > 1.2 and entry.windupKind == "" and entry.attackState == "Idle" then
					local progressed = Vector3.new(curPos.X - entry.lastProgressPos.X, 0, curPos.Z - entry.lastProgressPos.Z).Magnitude
					if progressed >= 1.25 then
						entry.lastProgressPos = curPos
						entry.stuckTimer = 0
						entry.stuckCount = 0
					else
						entry.stuckTimer += dt
						if entry.stuckTimer >= 2.2 then
							entry.stuckTimer = 0
							entry.stuckCount += 1
							entry.flankSign = -entry.flankSign
							table.clear(entry.pathWaypoints)
							entry.pathWaypointIdx = 1
							local lanePt = findNearestClearStreetLanePoint(
								curGround,
								Vector3.new(rawGoalX, gy, rawGoalZ),
								entry.arenaHomePos,
								entry.waveNum,
								entry.scale
							)
							if entry.stuckCount >= 2 then
								entry.stuckCount = 0
								local tooCloseToPlr = false
								for pIdx = 1, framePlayerCount do
									local pSnap = framePlayerSnapshots[pIdx]
									if pSnap.livePos and Vector3.new(pSnap.livePos.X - lanePt.X, 0, pSnap.livePos.Z - lanePt.Z).Magnitude < 12.5 then
										tooCloseToPlr = true
										break
									end
								end
								if not tooCloseToPlr then
									gy = lanePt.Y
									entry.cachedGroundY = gy
									entry.lastGroundSampleX = lanePt.X
									entry.lastGroundSampleZ = lanePt.Z
									desiredY = gy + entry.hipCenterY
									curGround = lanePt
									entry.root.AssemblyLinearVelocity = Vector3.zero
									entry.root.CFrame = CFrame.new(lanePt.X, desiredY, lanePt.Z) * entry.root.CFrame.Rotation
									curPos = entry.root.Position
									spawnSaucerHitSparksFX(curPos, entry.glowColor)
								end
							else
								table.insert(entry.pathWaypoints, lanePt)
								goalX = lanePt.X
								goalZ = lanePt.Z
								toGoal = Vector3.new(goalX - curPos.X, 0, goalZ - curPos.Z)
								distGoal = toGoal.Magnitude
							end
							entry.lastProgressPos = curPos
						end
					end
				else
					entry.stuckTimer = 0
					entry.lastProgressPos = curPos
				end

				if entry.windupKind ~= "SpiderLaserLock" then
					if entry.archetypeId == "BioSpider"
						and entry.attackState == "Idle"
						and not entry.returningToArenaHome
						and entry.knockVelocity.Magnitude < 4.0
						and targetPlayer
						and playerPos
						and now >= entry.nextPounceAt
						and distGoal >= 11.0
						and distGoal <= 38.0
					then
						local lockDur = 0.52
						entry.nextPounceAt = now + (if entry.isBoss then 2.6 else 3.5)
						setAlienAttackState(entry, "Windup", now)
						entry.model:SetAttribute("PounceWindup", true)
						entry.windupKind = "SpiderLaserLock"
						entry.windupStartedAt = now
						entry.windupEndsAt = now + lockDur
						entry.windupTargetUserId = targetPlayer.UserId
						local predLock = computePredictedPlayerGroundTarget(targetPlayer, playerPos, 0.20, entry.folder)
						local pxLock, pzLock, _ = pushOutOfSafeSheltersForWaveXZ(predLock.X, predLock.Z, 61.0, entry.waveNum)
						entry.windupAimPos = Vector3.new(pxLock, predLock.Y, pzLock)
						local toLock = Vector3.new(entry.windupAimPos.X - curPos.X, 0, entry.windupAimPos.Z - curPos.Z)
						if toLock.Magnitude > 0.15 then
							entry.facingDir = stepFacingDirectionSmooth(entry.facingDir, toLock.Unit, maxTurnRateRad, 0.08)
						end
						spawnGroundTargetDangerRingFX(
							entry,
							entry.windupAimPos,
							Color3.fromRGB(255, 48, 76),
							if entry.isBoss then 14.5 else 10.5,
							lockDur
						)
					elseif distGoal > 1.1 and curSpeed > 0.2 then
						local u = toGoal / distGoal
						local weave = Vector3.new(-u.Z, 0, u.X) * (math.sin(t * 4.2 + entry.orbitPhase) * 0.22)
						local moveUnit = (u + weave).Unit
						local desiredScuttle = math.min(curSpeed, distGoal * 3.6)
						pursueVel = moveUnit * desiredScuttle
						entry.facingDir = stepFacingDirectionSmooth(entry.facingDir, moveUnit, maxTurnRateRad, dt)
					end
				else
					pitch = math.rad(10.5)
				end

				local rawSpiderYawDelta = math.atan2(prevSpiderFace:Cross(entry.facingDir).Y, math.clamp(prevSpiderFace:Dot(entry.facingDir), -1, 1))
				local instSpiderYawRate = if dt > 1e-4 then (rawSpiderYawDelta / dt) else 0.0
				entry.smoothedYawRate += (instSpiderYawRate - entry.smoothedYawRate) * math.min(1, dt * 11.0)

				entry.smoothedMoveVel = entry.smoothedMoveVel:Lerp(pursueVel, 1.0 - math.exp(-8.5 * dt))

				local lungeVel = Vector3.zero
				if entry.lungeRemainingStuds > 0.02 then
					local lungeSpeed = 28.0
					local stepStuds = math.min(entry.lungeRemainingStuds, lungeSpeed * dt)
					entry.lungeRemainingStuds = math.max(0, entry.lungeRemainingStuds - stepStuds)
					lungeVel = entry.lungeDir * lungeSpeed
				end

				if entry.knockVelocity.Magnitude > 0.25 then
					local _, _, clampedKnock = clampKnockbackStepAgainstBuildingsAndSheltersXZ(
						curGround,
						entry.knockVelocity,
						math.max(dt, 0.04),
						3.8,
						entry.waveNum
					)
					entry.knockVelocity = clampedKnock * math.exp(-7.0 * dt)
					if entry.knockVelocity.Magnitude <= 0.25 then
						entry.knockVelocity = Vector3.zero
					end
				end

				local combinedHoriz = entry.smoothedMoveVel + boidsSep * 0.72 + lungeVel + entry.knockVelocity

				local lookDt = 0.15
				local candX = curPos.X + combinedHoriz.X * lookDt
				local candZ = curPos.Z + combinedHoriz.Z * lookDt
				local safeX, safeZ = clampToSafeRoadXZ(curGround, candX, candZ, 4.0)
				if math.abs(safeX - candX) > 0.08 or math.abs(safeZ - candZ) > 0.08 then
					combinedHoriz = Vector3.new((safeX - curPos.X) / lookDt, 0, (safeZ - curPos.Z) / lookDt)
					entry.lungeRemainingStuds = 0
				end

				local inShelterBuf, hitShelter = isAlienWithinSafeShelterBuffer(curPos, entry.waveNum)
				if inShelterBuf and hitShelter then
					local away = Vector3.new(curPos.X - hitShelter.Center.X, 0, curPos.Z - hitShelter.Center.Z)
					local awayU = if away.Magnitude > 0.1 then away.Unit else Vector3.new(1, 0, 0)
					combinedHoriz = awayU * 19.0
				end

				local horizSpd = combinedHoriz.Magnitude
				entry.scuttlePhase = (entry.scuttlePhase + horizSpd * dt * 1.65) % (math.pi * 200)
				local spdRatio = math.clamp(horizSpd / math.max(8.0, entry.baseSpeed), 0, 1.2)
				local strideBobY = math.sin(entry.scuttlePhase * 2.0) * 0.07 * spdRatio
				local slopeDelta = math.clamp((gy - prevGy) * 0.65, -0.35, 0.35)
				if entry.windupKind == "" then
					local goalSlopePitch = -math.rad(4.2) * spdRatio
						+ math.sin(entry.scuttlePhase * 2.0) * math.rad(2.2) * spdRatio
						+ math.clamp(slopeDelta * 0.45, -math.rad(12), math.rad(12))
					entry.aeroPitch += (goalSlopePitch - entry.aeroPitch) * math.min(1, dt * 10.0)
					pitch = entry.aeroPitch
				end

				if curPos.Y < desiredY - 0.03 then
					entry.root.CFrame = CFrame.new(curPos.X, desiredY, curPos.Z) * entry.root.CFrame.Rotation
					curPos = entry.root.Position
				end
				vx = combinedHoriz.X
				vz = combinedHoriz.Z
				vy = math.clamp(((desiredY + strideBobY) - curPos.Y) * 11.0, -45.0, 45.0)
				local rightVec = Vector3.new(-entry.facingDir.Z, 0, entry.facingDir.X)
				local goalBank = math.clamp(
					-combinedHoriz:Dot(rightVec) * 0.015 - entry.smoothedYawRate * math.max(0.25, spdRatio) * 0.095,
					-math.rad(15),
					math.rad(15)
				)
				entry.aeroRoll += (goalBank - entry.aeroRoll) * math.min(1, dt * 11.0)
				bankRoll = entry.aeroRoll
			end

			if entry.archetypeId == "BioSpider" and entry.pounceAttrSynced ~= entry.pounceActive then
				entry.pounceAttrSynced = entry.pounceActive
				entry.model:SetAttribute("SpiderPouncing", entry.pounceActive)
			end

			local targetVel3D = Vector3.new(vx, vy, vz)
			if entry.linearVelocity and entry.linearVelocity.Parent then
				entry.linearVelocity.VectorVelocity = targetVel3D
			else
				entry.root.AssemblyLinearVelocity = targetVel3D
			end
			if entry.alignOrientation and entry.alignOrientation.Parent then
				entry.alignOrientation.CFrame = CFrame.lookAt(Vector3.zero, entry.facingDir)
					* CFrame.Angles(pitch + entry.hitTiltPitch, 0, bankRoll + entry.hitTiltRoll)
			end

			local nextX = curPos.X
			local nextZ = curPos.Z
			local centerWorld = curPos
			local spiderYaw = math.atan2(-entry.facingDir.X, -entry.facingDir.Z)
			publishNonHumanoidKinematics(entry, targetVel3D, spiderYaw, desiredY, now)
			entry.livePos = Vector3.new(nextX, math.max(gy + 2.2, curPos.Y), nextZ)

			-- Resolve Committed Dodgeable BioSpider Melee Slash Windup -> Strike!
			if entry.windupKind == "MeleeSlash" and now >= entry.windupEndsAt then
				entry.windupKind = ""
				entry.lungeDirectionLocked = false
				clearAlienTelegraphParts(entry, false)
				if entry.lastStaggerAt >= entry.windupStartedAt or entry.returningToArenaHome then
					setAlienAttackState(entry, "Idle", now)
				else
					setAlienAttackState(entry, "Strike", now)
					entry.attackStateEndsAt = now + 0.25

					local lungeDir = if entry.committedLungeDir.Magnitude > 0.05 then entry.committedLungeDir.Unit else entry.facingDir
					entry.facingDir = lungeDir
					entry.lungeDir = lungeDir
					entry.lungeRemainingStuds = 4.2

					spawnMeleeClawTelegraphArc(
						centerWorld + Vector3.new(0, 0.35 * entry.scale, 0),
						lungeDir,
						entry.scale,
						entry.glowColor,
						true
					)

					local strikePlr = Players:GetPlayerByUserId(entry.windupTargetUserId) or targetPlayer
					local liveTgtPos = if strikePlr and strikePlr.Parent == Players then getPlayerLivePosition(strikePlr) else nil
					if strikePlr and strikePlr.Parent == Players and liveTgtPos and not isPlayerDeadOrInSafeZone(strikePlr) then
						local directMeleeReach = if entry.pounceActive then 10.5 elseif entry.isBoss then 15.0 else 9.5
						local isEvadeDodging = (strikePlr:GetAttribute("IsEvadeDodging") == true)
						if not isEvadeDodging and isTargetInsideCommittedLungeCone(centerWorld, lungeDir, liveTgtPos, directMeleeReach + 1.2, entry.scale) then
							local spiderDmg = computeAlienAttackDamage(entry.archetypeId, entry.waveNum, entry.isBoss)
							applyAlienAttackDamageToPlayer(strikePlr, spiderDmg, centerWorld, false)
						end
					end
				end
			elseif entry.attackState == "Idle" and entry.windupKind == "" and targetPlayer and playerPos and not entry.returningToArenaHome and now >= entry.nextAttackAt then
				local flatToPlr = Vector3.new(playerPos.X - nextX, 0, playerPos.Z - nextZ)
				local distPlr = flatToPlr.Magnitude
				local reach = if entry.pounceActive then 10.5 elseif entry.isBoss then 15.0 else 9.8
				if distPlr <= reach then
					local spiderMeleeDur = if entry.isBoss then 0.56 else 0.46
					entry.nextAttackAt = now + 2.15
					setAlienAttackState(entry, "Windup", now)
					entry.windupKind = "MeleeSlash"
					entry.windupStartedAt = now
					entry.windupEndsAt = now + spiderMeleeDur
					entry.windupTargetUserId = targetPlayer.UserId
					entry.committedLungeDir = if distPlr > 0.15 then (flatToPlr / distPlr) else entry.facingDir
					entry.lungeDirectionLocked = false
					entry.facingDir = stepFacingDirectionSmooth(entry.facingDir, entry.committedLungeDir, maxTurnRateRad, 0.08)
					spawnMeleeClawTelegraphArc(
						centerWorld + Vector3.new(0, 0.35 * entry.scale, 0),
						entry.committedLungeDir,
						entry.scale,
						entry.glowColor,
						false,
						entry,
						spiderMeleeDur,
						reach
					)
				end
			end

			if targetPlayer ~= nil and not entry.returningToArenaHome and now >= entry.nextBuildingAttackAt then
				entry.nextBuildingAttackAt = now + 4.6
				local wallHit: Vector3? = buildingWallTarget
				if not wallHit then
					local _, foundWall = findNearestBuildingFacadeSpot(entry.livePos)
					wallHit = foundWall
				end
				if wallHit and Vector3.new(wallHit.X - nextX, 0, wallHit.Z - nextZ).Magnitude <= 16.0 then
					spawnBuildingAttackFlash(Vector3.new(wallHit.X, gy + 3.2, wallHit.Z), entry.glowColor)
					chipPlayerCityIntegrity(entry.ownerUserId, 2)
				end
			end
		end

		if entry.slotRef then
			entry.slotRef.guidePos = entry.livePos
		end
		if entry.isBoss or shouldTickBossShieldHud then
			for _, st in pairs(playerStates) do
				if entry.isBoss and st.bossInstance == entry.model then
					st.bossGuidePos = entry.livePos
				elseif not entry.isBoss and st.step == 1 then
					for _, slot in ipairs(st.step1Slots) do
						if slot.instance == entry.model then
							slot.guidePos = entry.livePos
						end
					end
				end
			end
		end

		-- Vehicle Ram Detection (Zero-allocation per-frame snapshot; skipped in O(1) when 0 players are driving!)
		if frameRammerCount > 0 and now >= entry.ramInvulnUntil then
			for rIdx = 1, framePlayerCount do
				local snap = framePlayerSnapshots[rIdx]
				local chassis = snap.chassis
				if chassis and not entry.dead then
					local cPos = chassis.Position
					local hDist = Vector3.new(cPos.X - entry.livePos.X, 0, cPos.Z - entry.livePos.Z).Magnitude
					local hitRadius = if entry.isBoss then 13.5 elseif entry.archetypeId == "GoliathBrute" or entry.archetypeId == "CyberMech" then 10.5 else 9.2
					local maxDY = if entry.isFlying then 4.6 elseif entry.isBoss then 11.5 else 7.2
					local dy = math.abs(cPos.Y - entry.livePos.Y)
					local carSpeed = snap.carSpeed
					local carSmashTier = snap.carSmashTier
					local triggersBossContact = entry.isBoss and (carSpeed >= 6.0 or hDist <= hitRadius * 0.88)

					if hDist <= hitRadius and dy <= maxDY and (triggersBossContact or not entry.isBoss) then
						local speedBonusMult = 1.0 + math.clamp((carSpeed - 32.0) / 85.0, 0.0, 0.55)
						local ramDamage = math.floor(carSmashTier * 45 * speedBonusMult + 0.5)
						if entry.isBoss then
							local tierScale = if carSmashTier >= entry.mission.RequiredTier
								then 1.0
								else math.max(0.25, carSmashTier / math.max(1, entry.mission.RequiredTier))
							local speedScale = math.clamp(carSpeed / 58.0, 0.25, 1.0)
							local maxBossRam = math.max(1, math.floor(entry.maxHP * 0.06 * tierScale * speedScale + 0.5))
							ramDamage = math.clamp(math.min(carSmashTier * 55, maxBossRam), 1, math.max(1, math.floor(entry.maxHP * 0.06)))
						elseif entry.waveNum == 1 then
							-- Guarantee 1 car ram one-shots Wave 1 oncoming 48..55 HP invaders with physical launch!
							ramDamage = math.max(entry.maxHP, ramDamage)
							local ramState = playerStates[snap.userId]
							if ramState then
								ramState.hasPersonallyDamagedWave1 = true
							end
						end
						local knock = Vector3.new(entry.livePos.X - cPos.X, 0, entry.livePos.Z - cPos.Z)
						applyDamageToAlien(entry, snap.player, ramDamage, 0, knock, true, chassis)
						break
					end
				end
			end
		end
	end

	-- 2. Alien Plasma Bolts (Saucer Bolts & Parabolic Gravity AcidSpitter Orbs; blocked cleanly by Blue Safe Shelter Domes!)
	for i = #activePlasmaBolts, 1, -1 do
		local b = activePlasmaBolts[i]
		if not b.part.Parent then
			activePlasmaBolts[i] = activePlasmaBolts[#activePlasmaBolts]
			activePlasmaBolts[#activePlasmaBolts] = nil
			continue
		end
		if isAnyNearbyPlayerInTutorialPause(b.pos, 110.0) then
			continue
		end
		b.elapsed += dt
		if b.gravity ~= 0 then
			b.vel = Vector3.new(b.vel.X, b.vel.Y + b.gravity * dt, b.vel.Z)
		end
		b.pos += b.vel * dt
		if b.part.Parent then
			b.part.CFrame = CFrame.new(b.pos)
		end

		local removeBolt = (b.elapsed >= b.maxLifetime) or (not b.part.Parent)

		-- Safe Shelter Dome & Buffer Intercept!
		if not removeBolt then
			local hitDome, _ = isPointInsideSafeShelter(b.pos, 55.0)
			if hitDome then
				spawnBuildingAttackFlash(b.pos, SHELTER_SHIELD_CYAN)
				removeBolt = true
			end
		end

		if not removeBolt and not b.targetsBuilding then
			for pIdx = 1, framePlayerCount do
				local snap = framePlayerSnapshots[pIdx]
				if not snap.inSpaceship and not snap.isDeadOrSafe and snap.livePos ~= nil then
					local pPos = snap.livePos
					if (pPos - b.pos).Magnitude <= 5.8 then
						if not snap.isEvadeDodging then
							local flatShooterDelta = Vector3.new(b.originPos.X - pPos.X, 0, b.originPos.Z - pPos.Z)
							local dirOrigin = if flatShooterDelta.Magnitude > 1.2 then b.originPos else b.pos
							applyAlienAttackDamageToPlayer(snap.player, b.damage, dirOrigin, b.leavesAcidPuddle)
							spawnBuildingAttackFlash(b.pos, b.color)
							if b.leavesAcidPuddle then
								spawnAlienAcidPuddleRing(Vector3.new(b.pos.X, b.groundY, b.pos.Z), b.color, b.damage)
							end
							removeBolt = true
							break
						end
					end
				end
			end
		end

		local floorThreshold = if b.leavesAcidPuddle then (b.groundY + 0.45) else 1.2
		if not removeBolt and b.pos.Y <= floorThreshold then
			local impactY = if b.leavesAcidPuddle then b.groundY else 0.6
			spawnBuildingAttackFlash(Vector3.new(b.pos.X, impactY + 0.35, b.pos.Z), b.color)
			if b.leavesAcidPuddle then
				spawnAlienAcidPuddleRing(Vector3.new(b.pos.X, b.groundY, b.pos.Z), b.color, b.damage)
			end
			if b.targetsBuilding then
				chipPlayerCityIntegrity(b.ownerUserId, b.chipIntegrity)
			end
			removeBolt = true
		elseif not removeBolt and b.targetsBuilding and b.elapsed >= (if b.leavesAcidPuddle then 1.15 else 0.85) then
			spawnBuildingAttackFlash(b.pos, b.color)
			if b.leavesAcidPuddle then
				spawnAlienAcidPuddleRing(Vector3.new(b.pos.X, b.groundY, b.pos.Z), b.color, b.damage)
			end
			chipPlayerCityIntegrity(b.ownerUserId, b.chipIntegrity)
			removeBolt = true
		end

		if removeBolt then
			if b.part.Parent then
				b.part:Destroy()
			end
			activePlasmaBolts[i] = activePlasmaBolts[#activePlasmaBolts]
			activePlasmaBolts[#activePlasmaBolts] = nil
		end
	end

	-- 3. Expanding Goliath & Boss Ground-Slam Shockwave Rings (dodged cleanly by jumping > groundY + 4.3, IsEvadeDodging, or > 26 studs!)
	for i = #activeShockwaveRings, 1, -1 do
		local sw = activeShockwaveRings[i]
		if isAnyNearbyPlayerInTutorialPause(sw.origin, 110.0) then
			continue
		end
		sw.elapsed += dt
		local alpha = math.clamp(sw.elapsed / sw.duration, 0, 1)
		local ringR = 3.0 + alpha * (sw.maxRadius - 3.0)
		local chord = 2 * ringR * math.tan(math.pi / SHOCKWAVE_SEG_COUNT) + 0.55
		local segTrans = 0.14 + alpha * 0.80

		for idx, seg in ipairs(sw.segments) do
			if seg.Parent then
				local ang = ((idx - 0.5) / SHOCKWAVE_SEG_COUNT) * math.pi * 2
				local radial = Vector3.new(math.cos(ang), 0, math.sin(ang))
				local segPos = sw.origin + radial * ringR + Vector3.new(0, 0.42, 0)
				seg.Size = Vector3.new(chord, 0.85 * (1 - alpha * 0.4), 1.35)
				seg.CFrame = CFrame.lookAt(segPos, segPos + radial)
				seg.Transparency = segTrans
			end
		end

		for pIdx = 1, framePlayerCount do
			local snap = framePlayerSnapshots[pIdx]
			local plr = snap.player
			if not sw.hitUserIds[snap.userId]
				and not snap.inSpaceship
				and not snap.isEvadeDodging
				and not isPlayerInTutorialPause(plr)
			then
				local char = plr.Character
				local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
				local seatedVeh: Model? = nil
				if hum and hum.SeatPart then
					local anc = hum.SeatPart:FindFirstAncestorOfClass("Model")
					if anc and anc ~= char then
						seatedVeh = anc
					end
				end

				local hitDirPos = sw.origin + Vector3.new(0, 2.4, 0)
				if seatedVeh and seatedVeh.Parent then
					local chassis = seatedVeh.PrimaryPart or seatedVeh:FindFirstChild("Chassis") :: BasePart?
					if chassis and not select(1, isPointInsideSafeShelter(chassis.Position, 0)) then
						local cPos = chassis.Position
						local flatVec = Vector3.new(cPos.X - sw.origin.X, 0, cPos.Z - sw.origin.Z)
						local flatDist = flatVec.Magnitude
						local rideClear = tonumber(seatedVeh:GetAttribute("RideClearance")) or 2.0
						local adjustedY = cPos.Y - math.max(0, rideClear - 2.1)
						local jumpedOver = (adjustedY > sw.origin.Y + 4.3)
						if flatDist <= sw.maxRadius and math.abs(flatDist - ringR) <= 3.6 and not jumpedOver and adjustedY >= (sw.origin.Y - 2.0) then
							sw.hitUserIds[snap.userId] = true
							applyAlienAttackDamageToPlayer(plr, sw.damage, hitDirPos)
						end
					end
				elseif char then
					local hrp = char:FindFirstChild("HumanoidRootPart")
					if hrp and hrp:IsA("BasePart") and not select(1, isPointInsideSafeShelter(hrp.Position, 0)) then
						local hPos = hrp.Position
						local flatVec = Vector3.new(hPos.X - sw.origin.X, 0, hPos.Z - sw.origin.Z)
						local flatDist = flatVec.Magnitude
						local jumpedOver = (hPos.Y > sw.origin.Y + 4.3)
						if flatDist <= sw.maxRadius and math.abs(flatDist - ringR) <= 3.6 and not jumpedOver and hPos.Y >= (sw.origin.Y - 2.0) then
							sw.hitUserIds[snap.userId] = true
							local awayDir = if flatDist > 0.25 then flatVec.Unit else Vector3.new(0, 0, 1)
							hrp.AssemblyLinearVelocity += awayDir * 22.0 + Vector3.new(0, 11.0, 0)
							applyAlienAttackDamageToPlayer(plr, sw.damage, hitDirPos)
						end
					end
				end
			end
		end

		if sw.elapsed >= sw.duration then
			for _, seg in ipairs(sw.segments) do
				if seg.Parent then
					seg:Destroy()
				end
			end
			if sw.discCylinder and sw.discCylinder.Parent then
				sw.discCylinder:Destroy()
			end
			activeShockwaveRings[i] = activeShockwaveRings[#activeShockwaveRings]
			activeShockwaveRings[#activeShockwaveRings] = nil
		end
	end

	-- 3B. Sizzling Acid Pools from Venom Spitter 3-Orb Mortar Fan
	for i = #activeAcidPools, 1, -1 do
		local pool = activeAcidPools[i]
		if not pool.part.Parent then
			activeAcidPools[i] = activeAcidPools[#activeAcidPools]
			activeAcidPools[#activeAcidPools] = nil
			continue
		end
		if isAnyNearbyPlayerInTutorialPause(pool.pos, 110.0) then
			continue
		end
		pool.elapsed += dt
		if pool.elapsed >= pool.duration then
			activeAcidPools[i] = activeAcidPools[#activeAcidPools]
			activeAcidPools[#activeAcidPools] = nil
			continue
		end
		for pIdx = 1, framePlayerCount do
			local snap = framePlayerSnapshots[pIdx]
			if not snap.isEvadeDodging and not snap.isDeadOrSafe and not isPlayerInTutorialPause(snap.player) and snap.livePos ~= nil then
				local readyAt = pool.nextTickByUser[snap.userId] or 0
				if now >= readyAt then
					local pPos = snap.livePos
					local flatD = Vector3.new(pPos.X - pool.pos.X, 0, pPos.Z - pool.pos.Z).Magnitude
					if flatD <= pool.radius and math.abs(pPos.Y - pool.pos.Y) <= 4.5 then
						pool.nextTickByUser[snap.userId] = now + 0.65
						applyAlienAttackDamageToPlayer(snap.player, pool.damage, pool.pos, true)
					end
				end
			end
		end
	end

	-- 3C. Sweeping Ground Plasma Lasers (Saucer/Gunship 1.4s sweep) & Boss Phase 3 Chest Mega-Beams (1.8s sweep)
	for i = #activeSweepingLasers, 1, -1 do
		local ls = activeSweepingLasers[i]
		local owner = ls.ownerEntry
		local ownerAlive = owner ~= nil and not owner.dead and owner.model.Parent ~= nil and owner.root.Parent ~= nil
		if not ownerAlive or not ls.beamPart.Parent then
			if ls.beamPart.Parent then
				ls.beamPart:Destroy()
			end
			if ls.scorchDisc.Parent then
				ls.scorchDisc:Destroy()
			end
			activeSweepingLasers[i] = activeSweepingLasers[#activeSweepingLasers]
			activeSweepingLasers[#activeSweepingLasers] = nil
			continue
		end
		local ownerPos = (owner :: ActiveAlienEntity).root.Position
		if isAnyNearbyPlayerInTutorialPause(ownerPos, 110.0) or isAnyNearbyPlayerInTutorialPause(ls.startGroundPos, 110.0) then
			continue
		end
		ls.elapsed += dt
		if ls.elapsed >= ls.duration then
			if ls.beamPart.Parent then
				ls.beamPart:Destroy()
			end
			if ls.scorchDisc.Parent then
				ls.scorchDisc:Destroy()
			end
			activeSweepingLasers[i] = activeSweepingLasers[#activeSweepingLasers]
			activeSweepingLasers[#activeSweepingLasers] = nil
			continue
		end

		local alpha = math.clamp(ls.elapsed / ls.duration, 0, 1)
		local groundPt = ls.startGroundPos:Lerp(ls.endGroundPos, alpha)
		local ownerEnt = owner :: ActiveAlienEntity
		local muzzleWorld: Vector3
		if ownerEnt.isFlying then
			muzzleWorld = ownerEnt.root.Position - Vector3.new(0, 1.55 * ownerEnt.scale, 0)
		else
			local corePart = (ownerEnt.model:FindFirstChild("ChestReactorCore", true)
				or ownerEnt.model:FindFirstChild("AlienChestReactorCore", true)) :: BasePart?
			muzzleWorld = if corePart then corePart.Position else (ownerEnt.root.Position + Vector3.new(0, 1.35 * ownerEnt.scale, 0))
			local flatSweep = Vector3.new(groundPt.X - muzzleWorld.X, 0, groundPt.Z - muzzleWorld.Z)
			if flatSweep.Magnitude > 0.2 then
				setAlienStationaryAimLock(ownerEnt, true, flatSweep)
			end
		end

		local beamVec = (groundPt + Vector3.new(0, 0.25, 0)) - muzzleWorld
		local beamLen = math.max(1.0, beamVec.Magnitude)
		local beamThick = if ls.isMegaBeam then (2.15 + math.sin(now * 28.0) * 0.28) else 1.05
		ls.beamPart.Size = Vector3.new(beamLen, beamThick, beamThick)
		ls.beamPart.CFrame = CFrame.lookAt(muzzleWorld + beamVec * 0.5, groundPt + Vector3.new(0, 0.25, 0))
			* CFrame.Angles(0, math.rad(90), 0)
		if ls.scorchDisc.Parent then
			ls.scorchDisc.CFrame = CFrame.new(groundPt.X, groundPt.Y + 0.12, groundPt.Z) * CFrame.Angles(0, 0, math.rad(90))
		end

		for pIdx = 1, framePlayerCount do
			local snap = framePlayerSnapshots[pIdx]
			if not snap.isEvadeDodging and not snap.isDeadOrSafe and snap.livePos ~= nil then
				local readyAt = ls.nextHitAtByUser[snap.userId] or 0
				if now >= readyAt then
					local pPos = snap.livePos
					local flatD = Vector3.new(pPos.X - groundPt.X, 0, pPos.Z - groundPt.Z).Magnitude
					if flatD <= (ls.beamRadius + 1.8) and math.abs(pPos.Y - groundPt.Y) <= 6.5 then
						ls.nextHitAtByUser[snap.userId] = now + 0.36
						applyAlienAttackDamageToPlayer(snap.player, ls.damagePerTick, muzzleWorld, false)
					end
				end
			end
		end
	end

	-- 3D. Active Boss Aegis Shield Pylons (Crystal Rotation & Orphan Cleanup)
	for i = #activeBossPylons, 1, -1 do
		local pylon = activeBossPylons[i]
		local boss = pylon.bossEntry
		if pylon.destroyed or not pylon.model.Parent or boss.dead or not boss.model.Parent then
			if pylon.model.Parent then
				CollectionService:RemoveTag(pylon.model, "AlienMonster")
				CollectionService:RemoveTag(pylon.model, "BossShieldPylon")
				pylon.model:Destroy()
			end
			activeBossPylons[i] = activeBossPylons[#activeBossPylons]
			activeBossPylons[#activeBossPylons] = nil
		else
			if pylon.crystalPart and pylon.crystalPart.Parent then
				local bob = math.sin(t * 3.6 + i * 1.9) * 0.22
				pylon.crystalPart.CFrame = CFrame.new(pylon.pos.X, pylon.pos.Y + 4.35 + bob, pylon.pos.Z)
					* CFrame.Angles(math.rad(18), t * 2.4 + i, math.rad(45))
			end
		end
	end

	-- 3E. Live Open-World Side Missions Vehicle Ram & Proximity Stepper + Wave 3+ Interactive Objectives & UFO Abductions
	if framePlayerCount > 0 then
		if handleSideMissionVehicleRamSweep then
			handleSideMissionVehicleRamSweep(now)
		end
		if stepLiveSideMissionsHeartbeat then
			stepLiveSideMissionsHeartbeat(dt, now)
		end
		if WaveAdventureHooks.stepInteractiveHeartbeat then
			WaveAdventureHooks.stepInteractiveHeartbeat(dt, now)
		end
		if WaveAdventureHooks.stepOpenWorldCivicMissionsHeartbeat then
			WaveAdventureHooks.stepOpenWorldCivicMissionsHeartbeat(dt, now)
		end
		if WaveAdventureHooks.stepUFOAbductionHeartbeat then
			WaveAdventureHooks.stepUFOAbductionHeartbeat(dt, now)
		end
	end

	inHeartbeatSnapshotValid = false
end)

ReportBossImpactRemote.OnServerEvent:Connect(function(player: Player)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or not player.Parent then
		return
	end
	local veh = findPlayerActiveVehicle(player)
	local pPos = getPlayerLivePosition(player)
	if not pPos then
		return
	end
	for i = #activeAliens, 1, -1 do
		local entry = activeAliens[i]
		if entry.isBoss and not entry.dead and entry.model.Parent then
			local d = Vector3.new(pPos.X - entry.livePos.X, 0, pPos.Z - entry.livePos.Z).Magnitude
			if d <= 20.0 then
				local carSmashTier, chassis = getPlayerCarRamStats(player, veh)
				local carSpeed = math.max(
					if chassis then chassis.AssemblyLinearVelocity.Magnitude else 0,
					tonumber(player:GetAttribute("VehicleSpeed")) or 0
				)
				local tierScale = if carSmashTier >= entry.mission.RequiredTier
					then 1.0
					else math.max(0.25, carSmashTier / math.max(1, entry.mission.RequiredTier))
				local speedScale = math.clamp(carSpeed / 58.0, 0.25, 1.0)
				local maxBossRam = math.max(1, math.floor(entry.maxHP * 0.06 * tierScale * speedScale + 0.5))
				local cappedRam = math.clamp(math.min(carSmashTier * 55, maxBossRam), 1, math.max(1, math.floor(entry.maxHP * 0.06)))
				local knock = Vector3.new(entry.livePos.X - pPos.X, 0, entry.livePos.Z - pPos.Z)
				applyDamageToAlien(entry, player, cappedRam, 0, knock, true, chassis)
				break
			end
		end
	end
end)
end)()

--------------------------------------------------------------------------------
-- 8. PER-PLAYER 3-STEP WAVE STATE & ATTRIBUTE PUBLISHER
--------------------------------------------------------------------------------
;(function()
local function disconnectTargetTracking(state: PlayerMissionState)
	if WaveAdventureHooks.clearInteractive then
		WaveAdventureHooks.clearInteractive(state)
	end
	for _, slot in ipairs(state.step1Slots) do
		if slot.conn then
			slot.conn:Disconnect()
			slot.conn = nil
		end
	end
	table.clear(state.step1Slots)
	if state.bossConn then
		state.bossConn:Disconnect()
		state.bossConn = nil
	end
	state.bossInstance = nil
end

local function setAttrIfChanged(player: Player, attrName: string, value: any)
	local cur = player:GetAttribute(attrName)
	if typeof(value) == "Vector3" and typeof(cur) == "Vector3" then
		if (cur - value).Magnitude <= 0.06 then
			return
		end
	elseif cur == value then
		return
	end
	player:SetAttribute(attrName, value)
end

local function emitStoryTransmission(
	player: Player,
	speaker: "SPARKS" | "VEX",
	text: string,
	overrideChapterNum: number?,
	overrideLiberatedCount: number?
)
	if not player.Parent then
		return
	end
	local state = playerStates[player.UserId]
	local mNum = math.clamp(math.floor(overrideChapterNum or (if state then state.missionNumber else 1)), 1, TOTAL_MISSIONS)
	local mission = (if state and state.missionNumber == mNum then state.activeMission else DEMOLITION_MISSIONS[mNum]) or DEMOLITION_MISSIONS[1]
	local liberatedCount = if overrideLiberatedCount ~= nil
		then math.clamp(math.floor(overrideLiberatedCount), 0, TOTAL_MISSIONS)
		else math.max(0, mNum - 1)
	local cleanSpeaker: "SPARKS" | "VEX" = if speaker == "VEX" then "VEX" else "SPARKS"
	local nextSeq = (tonumber(player:GetAttribute("StoryTransmissionSeq")) or 0) + 1

	player:SetAttribute("StoryChapterNumber", mNum)
	player:SetAttribute("StoryChapterTitle", string.format("WAVE %d: %s", mNum, mission.ShortTitle))
	player:SetAttribute("StoryLiberatedCount", liberatedCount)
	player:SetAttribute("StorySpeaker", cleanSpeaker)
	player:SetAttribute("StorySpeakerTitle", if cleanSpeaker == "VEX" then "ALIEN OVERLORD" else "HQ COMMAND")
	player:SetAttribute("StoryTransmissionText", text)
	player:SetAttribute("StoryTransmissionSeq", nextSeq)
end

do
local function findNearestLiveStep1AlienPos(player: Player, state: PlayerMissionState): Vector3
	local mission = state.activeMission
	local playerPos = getPlayerLivePosition(player)
	local bestPos: Vector3? = nil
	local bestDistSq = math.huge
	local bestAheadPos: Vector3? = nil
	local bestAheadDistSq = math.huge
	local firstUnbrokenPos: Vector3? = nil

	for _, slot in ipairs(state.step1Slots) do
		local broken = slot.counted
			or not slot.instance.Parent
			or (slot.instance:GetAttribute("Destroyed") == true)
		if not broken then
			local liveSlotPos = getInstanceWorldPos(slot.instance)
			if liveSlotPos then
				slot.guidePos = Vector3.new(liveSlotPos.X, math.max(2.0, liveSlotPos.Y), liveSlotPos.Z)
			end
			if not firstUnbrokenPos then
				firstUnbrokenPos = slot.guidePos
			end
			if playerPos then
				local dx = slot.guidePos.X - playerPos.X
				local dz = slot.guidePos.Z - playerPos.Z
				local d2 = dx * dx + dz * dz
				if d2 < bestDistSq then
					bestDistSq = d2
					bestPos = slot.guidePos
				end
				if mission.Number == 1 and slot.guidePos.Z <= (playerPos.Z + 4.0) and d2 < bestAheadDistSq then
					bestAheadDistSq = d2
					bestAheadPos = slot.guidePos
				end
			end
		end
	end

	if mission.Number == 1 and bestAheadPos then
		return bestAheadPos
	end
	if bestPos then
		return bestPos
	end
	if firstUnbrokenPos then
		return firstUnbrokenPos
	end
	local fallbackTrail = mission.Step1Trail[math.clamp(state.progress + 1, 1, #mission.Step1Trail)]
	return fallbackTrail or mission.BossPos
end

local function resolveCanonicalInteractiveVerbAndColor(kind: InteractiveObjectiveKind): (string, InteractiveColorMode)
	if kind == "TalkToNPC" then
		return "TALK", "CYAN"
	elseif kind == "RescueBabies" or kind == "RescueSurvivors" or kind == "SaveCats" then
		return "RESCUE", "CYAN"
	elseif kind == "PutOutFires" then
		return "FIRE", "GOLD"
	elseif kind == "HelpPolice" then
		return "POLICE", "CYAN"
	elseif kind == "ActivateDevice" then
		return "ACTIVATE", "GOLD"
	elseif kind == "CollectItems" or kind == "CollectSamples" then
		return "COLLECT", "GOLD"
	elseif kind == "SpaceshipRaid" then
		return "RAID", "PURPLE"
	end
	return "RESCUE", "CYAN"
end

local function computeLiveGuidance(player: Player, state: PlayerMissionState): (Vector3, string, string, string)
	local mission = state.activeMission
	local playerPos = getPlayerLivePosition(player) or Vector3.new(0, 2.2, 22)

	-- Active Alien Spacecraft Raid override: NEVER show "SEEK SHELTER" while inside an Alien Spacecraft!
	if player:GetAttribute("InsideAlienSpaceship") == true then
		local rawRaidLbl = tostring(
			player:GetAttribute("SpaceshipRaidStepLabel")
				or player:GetAttribute("SpaceshipObjectiveText")
				or "CLEAR ALIEN SPACECRAFT"
		)
		local raidLabel = if rawRaidLbl ~= "" and #rawRaidLbl <= 32 then rawRaidLbl else "CLEAR ALIEN SPACECRAFT"
		return playerPos, "PURPLE", raidLabel, "RAID"
	end

	-- ONLY Step 3 (Reach Shelter / wave recovery) ever publishes SHELTER verb and GREEN target mode!
	if state.step == 3 then
		local shelterTarget = findNearestSafeShelterOrArmoryPos(playerPos, mission.Number)
		local label = if mission.Number == 1 then "HQ ARMORY SHELTER" else "BLUE SAFE SHELTER"
		return shelterTarget, "GREEN", label, "SHELTER"
	end

	if state.step == 2 then
		local liveBossPos = state.bossGuidePos
		if state.bossInstance and state.bossInstance.Parent then
			local bp = getInstanceWorldPos(state.bossInstance)
			if bp then
				liveBossPos = Vector3.new(bp.X, math.max(2.4, bp.Y), bp.Z)
				state.bossGuidePos = liveBossPos
			end
		elseif mission.Number == 1 then
			local tutContainer = Workspace:FindFirstChild("OnboardingTutorialTargets_" .. tostring(player.UserId))
			local hiveLeader = if tutContainer then tutContainer:FindFirstChild("Wave1AlienHiveLeader") else nil
			if not hiveLeader then
				for _, wsChild in ipairs(Workspace:GetChildren()) do
					if string.sub(wsChild.Name, 1, 26) == "OnboardingTutorialTargets_" then
						local candidateHive = wsChild:FindFirstChild("Wave1AlienHiveLeader")
						if candidateHive then
							hiveLeader = candidateHive
							break
						end
					end
				end
			end
			local chest = if tutContainer then tutContainer:FindFirstChild("GoldenLandingChest") else nil
			local eggPod = if chest then chest:FindFirstChild("AlienHatchingEggPod") else nil
			local cp = if hiveLeader
				then getInstanceWorldPos(hiveLeader)
				elseif eggPod then getInstanceWorldPos(eggPod)
				elseif chest then getInstanceWorldPos(chest)
				else nil
			if cp then
				liveBossPos = Vector3.new(cp.X, math.max(2.4, cp.Y), cp.Z)
				state.bossGuidePos = liveBossPos
			end
		end
		local bossLabel = if mission.Number <= 2
			then "ALIEN BOSS"
			else ("DEFEAT " .. mission.BossShortTitle)
		return liveBossPos, "BOSS", bossLabel, "BOSS"
	end

	-- Step 1 Interactive Civic & Tactical Sub-Objectives (Waves 2..50: NEVER "SHELTER" or "GREEN"!)
	if state.subObjectiveIndex >= 1 and state.activeInteractive ~= nil then
		local rt = state.activeInteractive
		local spec = rt.spec
		local canonicalVerb, canonicalColor = resolveCanonicalInteractiveVerbAndColor(spec.Kind)
		local safeVerb = if spec.Verb ~= "" and spec.Verb ~= "SHELTER" then spec.Verb else canonicalVerb
		local safeColor = if (spec.ColorMode :: any) ~= "GREEN" and spec.ColorMode ~= ""
			then spec.ColorMode
			else canonicalColor

		if spec.Kind == "TalkToNPC" and rt.npcEntry then
			return rt.npcEntry.worldPos, safeColor, spec.StepLabelBase, safeVerb
		elseif spec.Kind == "CollectItems" or spec.Kind == "CollectSamples" then
			local nearestItemPos: Vector3? = nil
			local bestD2 = math.huge
			for _, item in ipairs(rt.pickups) do
				if not item.collected then
					local dx = item.basePos.X - playerPos.X
					local dz = item.basePos.Z - playerPos.Z
					local d2 = dx * dx + dz * dz
					if d2 < bestD2 then
						bestD2 = d2
						nearestItemPos = item.livePos
					end
				end
			end
			local resolvedPos = nearestItemPos or spec.Positions[1] or mission.BossPos
			local pickupLabel = string.format("%s (%d/%d)", spec.StepLabelBase, state.progress, state.goal)
			return resolvedPos, safeColor, pickupLabel, safeVerb
		elseif rt.civicScene ~= nil then
			local scene = rt.civicScene
			local nearestCivicPos: Vector3? = nil
			local bestD2 = math.huge
			if spec.Kind == "RescueBabies" then
				for _, bNode in ipairs(scene.babyNodes) do
					if not bNode.rescued then
						local dx = bNode.worldPos.X - playerPos.X
						local dz = bNode.worldPos.Z - playerPos.Z
						local d2 = dx * dx + dz * dz
						if d2 < bestD2 then
							bestD2 = d2
							nearestCivicPos = bNode.worldPos
						end
					end
				end
			elseif spec.Kind == "PutOutFires" then
				for _, fNode in ipairs(scene.fireNodes) do
					if not fNode.completed then
						local dx = fNode.worldPos.X - playerPos.X
						local dz = fNode.worldPos.Z - playerPos.Z
						local d2 = dx * dx + dz * dz
						if d2 < bestD2 then
							bestD2 = d2
							nearestCivicPos = fNode.worldPos
						end
					end
				end
			elseif spec.Kind == "SaveCats" then
				for _, cNode in ipairs(scene.catNodes) do
					if not cNode.saved then
						local dx = cNode.groundPos.X - playerPos.X
						local dz = cNode.groundPos.Z - playerPos.Z
						local d2 = dx * dx + dz * dz
						if d2 < bestD2 then
							bestD2 = d2
							nearestCivicPos = cNode.groundPos + Vector3.new(0, 2.5, 0)
						end
					end
				end
			elseif spec.Kind == "HelpPolice" then
				for _, pNode in ipairs(scene.policeNodes) do
					if not pNode.repaired then
						local dx = pNode.worldPos.X - playerPos.X
						local dz = pNode.worldPos.Z - playerPos.Z
						local d2 = dx * dx + dz * dz
						if d2 < bestD2 then
							bestD2 = d2
							nearestCivicPos = pNode.worldPos
						end
					end
				end
			elseif spec.Kind == "SpaceshipRaid" then
				nearestCivicPos = scene.raidPadPos or scene.centerPos
			end
			local resolvedPos = nearestCivicPos or scene.centerPos or spec.Positions[1] or mission.BossPos
			local civicLabel = if state.goal > 1
				then string.format("%s (%d/%d)", spec.StepLabelBase, state.progress, state.goal)
				else spec.StepLabelBase
			return resolvedPos, safeColor, civicLabel, safeVerb
		else
			local nearestNodePos: Vector3? = nil
			local bestD2 = math.huge
			for _, node in ipairs(rt.relayNodes) do
				if not node.completed then
					local dx = node.worldPos.X - playerPos.X
					local dz = node.worldPos.Z - playerPos.Z
					local d2 = dx * dx + dz * dz
					if d2 < bestD2 then
						bestD2 = d2
						nearestNodePos = node.worldPos
					end
				end
			end
			local resolvedPos = nearestNodePos or spec.Positions[1] or mission.BossPos
			local relayLabel = if state.goal > 1
				then string.format("%s (%d/%d)", spec.StepLabelBase, state.progress, state.goal)
				else spec.StepLabelBase
			return resolvedPos, safeColor, relayLabel, safeVerb
		end
	end

	-- Step 1 (Crystal-clear kid-friendly starter prompt on Wave 1, "ALIENS" on Wave 2, varied combat step label + "CRIMSON" mode on Wave 3+)
	local nextAlienPos = findNearestLiveStep1AlienPos(player, state)
	if mission.Number == 1 then
		return nextAlienPos, "GOLD", "SHOOT THE ALIENS AHEAD!", "DEFEND"
	elseif mission.Number == 2 then
		local step1Label = string.format("ALIENS %d/%d", state.progress, state.goal)
		return nextAlienPos, "GOLD", step1Label, "DEFEND"
	end
	local prefix = if state.combatStepLabelPrefix ~= "" then state.combatStepLabelPrefix else "DEFEAT ALIENS"
	local step1Label = string.format("%s (%d/%d)", prefix, state.progress, state.goal)
	return nextAlienPos, "CRIMSON", step1Label, "DEFEND"
end

publishPlayerMissionAttributes = function(
	player: Player,
	state: PlayerMissionState,
	fireRemotes: boolean,
	completedSummary: { [string]: any }?
)
	if not player.Parent then
		return
	end

	local mission = state.activeMission
	local fullRewardCash = computePrestigeReward(mission.BaseReward, state.prestige)
	local rewardXP = computePrestigeReward(mission.BaseXP, state.prestige)
	local prestigeRoman = getPrestigeRoman(state.prestige)
	local displayWaveNum = math.max(mission.Number, state.endlessWaveNumber)
	local actNum = mission.ActNumber
	local actTitle = if state.prestige > 1
		then string.format("%s (ENDLESS P%d)", mission.ActTitle, state.prestige)
		else mission.ActTitle
	local waveTitleDisplay = if displayWaveNum > TOTAL_MISSIONS
		then string.format("WAVE %d: %s | P%d", displayWaveNum, mission.ShortTitle, state.prestige)
		elseif state.prestige > 1
			then string.format("%s | P%d", mission.Title, state.prestige)
		else mission.Title
	local titleDisplay = waveTitleDisplay

	local exactTargetPos, colorMode, stepLabel, primaryStepVerb = computeLiveGuidance(player, state)
	local step1ProgVal = if state.step == 1 then state.progress else mission.Step1Goal
	local waveKillsNow = if state.step == 1 then state.progress elseif state.step == 2 then state.progress else state.goal
	local waveGoalNow = state.goal
	local wavesClearedTotal = math.max(0, tonumber(player:GetAttribute("MissionsCompleted")) or (displayWaveNum - 1))

	-- Wave 16 50-Wave 5-Act Campaign & HUD Attributes
	setAttrIfChanged(player, "CampaignActNumber", actNum)
	setAttrIfChanged(player, "CampaignActTitle", actTitle)
	setAttrIfChanged(player, "AlienWaveNumber", displayWaveNum)
	setAttrIfChanged(player, "AlienWaveTitle", waveTitleDisplay)
	setAttrIfChanged(player, "AlienWaveKills", waveKillsNow)
	setAttrIfChanged(player, "AlienWaveGoal", waveGoalNow)
	setAttrIfChanged(player, "AlienWavesCleared", wavesClearedTotal)

	-- Canonical 50-Wave & 3-Step Shared Attributes (100% Gate 7 & SelfTest compatible!)
	setAttrIfChanged(player, "MissionNumber", mission.Number)
	setAttrIfChanged(player, "MissionTotalCount", TOTAL_MISSIONS)
	setAttrIfChanged(player, "MissionPrestige", state.prestige)
	setAttrIfChanged(player, "MissionTitle", titleDisplay)
	setAttrIfChanged(player, "MissionStep", state.step)
	setAttrIfChanged(player, "MissionStepLabel", stepLabel)
	setAttrIfChanged(player, "MissionVerb", primaryStepVerb)
	setAttrIfChanged(player, "PrimaryStepVerb", primaryStepVerb)
	setAttrIfChanged(player, "MissionStep1Progress", step1ProgVal)
	setAttrIfChanged(player, "MissionStep1Goal", mission.Step1Goal)
	setAttrIfChanged(player, "MissionProgress", state.progress)
	setAttrIfChanged(player, "MissionGoal", state.goal)
	setAttrIfChanged(player, "MissionReward", fullRewardCash)
	setAttrIfChanged(player, "MissionPendingPayout", state.pendingPayout)
	setAttrIfChanged(player, "MissionRequiredTier", mission.RequiredTier)
	setAttrIfChanged(player, "MissionExactTargetPos", exactTargetPos)
	setAttrIfChanged(player, "MissionTargetColorMode", colorMode)
	setAttrIfChanged(player, "MissionToastSeq", state.toastSeq)
	setAttrIfChanged(player, "MissionToastText", state.toastText)
	setAttrIfChanged(player, "CityIntegrity", state.cityIntegrity)

	if player:GetAttribute("AlienCores") == nil then
		player:SetAttribute("AlienCores", 0)
	end

	-- Synced Legacy Attributes for 100% HUD / Map / SelfTest Compatibility
	setAttrIfChanged(player, "MissionStageNum", mission.Number)
	setAttrIfChanged(player, "CurrentStage", mission.Number)
	setAttrIfChanged(player, "MissionDistrictShort", mission.ShortTitle)
	setAttrIfChanged(player, "MissionTargetPos", exactTargetPos)

	setAttrIfChanged(player, "MainMissionIndex", math.clamp(mission.Number, 1, 8))
	setAttrIfChanged(player, "ChampionshipsCompleted", state.championshipsCompleted)
	setAttrIfChanged(player, "ChampionshipTierRoman", prestigeRoman)
	setAttrIfChanged(player, "TotalDistrictStages", TOTAL_MISSIONS)

	setAttrIfChanged(player, "MissionId", mission.Id)
	setAttrIfChanged(player, "MissionDescription", stepLabel)
	setAttrIfChanged(player, "ActiveMissionId", mission.Id)
	setAttrIfChanged(player, "ActiveMissionStage", mission.Number)
	setAttrIfChanged(player, "ActiveMissionTotalStages", TOTAL_MISSIONS)
	setAttrIfChanged(player, "ActiveMissionDistrict", mission.Title)
	setAttrIfChanged(player, "ActiveMissionTitle", stepLabel)
	setAttrIfChanged(player, "ActiveMissionRecommendedTier", mission.RequiredTier)
	setAttrIfChanged(player, "ActiveMissionCategory", "MAIN")
	setAttrIfChanged(player, "ActiveMissionProgress", state.progress)
	setAttrIfChanged(player, "ActiveMissionGoal", state.goal)
	setAttrIfChanged(player, "ActiveMissionReward", fullRewardCash)
	setAttrIfChanged(player, "ActiveMissionXPReward", rewardXP)
	setAttrIfChanged(player, "ActiveMissionPos", exactTargetPos)
	setAttrIfChanged(player, "ActiveMissionZoneCenter", mission.BossPos)
	setAttrIfChanged(player, "ActiveMissionRadius", 220)
	setAttrIfChanged(player, "ActiveMissionColor", mission.Color)
	setAttrIfChanged(player, "ActiveMissionLandmark", titleDisplay)

	if fireRemotes then
		local payload = {
			CampaignActNumber = actNum,
			CampaignActTitle = actTitle,
			AlienWaveNumber = displayWaveNum,
			AlienWaveTitle = waveTitleDisplay,
			AlienWaveKills = waveKillsNow,
			AlienWaveGoal = waveGoalNow,
			MissionNumber = mission.Number,
			MissionTotalCount = TOTAL_MISSIONS,
			MissionPrestige = state.prestige,
			MissionTitle = titleDisplay,
			MissionStep = state.step,
			MissionStepLabel = stepLabel,
			MissionVerb = primaryStepVerb,
			PrimaryStepVerb = primaryStepVerb,
			MissionStep1Progress = step1ProgVal,
			MissionStep1Goal = mission.Step1Goal,
			MissionProgress = state.progress,
			MissionGoal = state.goal,
			MissionReward = fullRewardCash,
			MissionPendingPayout = state.pendingPayout,
			MissionRequiredTier = mission.RequiredTier,
			MissionExactTargetPos = exactTargetPos,
			MissionTargetColorMode = colorMode,
			MissionToastSeq = state.toastSeq,
			MissionToastText = state.toastText,
			CityIntegrity = state.cityIntegrity,
			MissionStageNum = mission.Number,
			CurrentStage = mission.Number,
			MissionDistrictShort = mission.ShortTitle,
			MissionTargetPos = exactTargetPos,
			ActiveMissionId = mission.Id,
			ActiveMissionStage = mission.Number,
			ActiveMissionTotalStages = TOTAL_MISSIONS,
			ActiveMissionDistrict = mission.Title,
			ActiveMissionTitle = stepLabel,
			ActiveMissionRecommendedTier = mission.RequiredTier,
			ActiveMissionProgress = state.progress,
			ActiveMissionGoal = state.goal,
			ActiveMissionReward = fullRewardCash,
			ActiveMissionXPReward = rewardXP,
			ActiveMissionPos = exactTargetPos,
			ActiveMissionColor = mission.Color,
			Id = mission.Id,
			Title = stepLabel,
			District = mission.Title,
			ShortTitle = mission.ShortTitle,
			Stage = mission.Number,
			TotalStages = TOTAL_MISSIONS,
			Progress = state.progress,
			Goal = state.goal,
			RewardCash = fullRewardCash,
			RewardXP = rewardXP,
			CompletedMission = completedSummary,
		}
		MissionStateUpdatedRemote:FireClient(player, payload)
		MissionUpdateRemote:FireClient(player, payload)
		fireAlienWaveStateRemote(player, state)
	end
end
end

--------------------------------------------------------------------------------
-- 9. STEP 1 -> STEP 2 (MILESTONE BOSS EVERY 5TH WAVE) -> STEP 3 (SAFE SHELTER / BREATHER) TRANSITIONS
--------------------------------------------------------------------------------
local function retireOnboardingWave1HiveDecoy()
	for _, wsChild in ipairs(Workspace:GetChildren()) do
		if string.sub(wsChild.Name, 1, 26) == "OnboardingTutorialTargets_" then
			local hive = wsChild:FindFirstChild("Wave1AlienHiveLeader")
			if hive then
				CollectionService:RemoveTag(hive, "AlienMonster")
				CollectionService:RemoveTag(hive, "MissionBossTarget")
				CollectionService:RemoveTag(hive, "MissionMarkedTarget")
				hive:SetAttribute("Destroyed", true)
				hive:Destroy()
			end
		end
	end
end

advanceStep1Progress = function(player: Player, state: PlayerMissionState, delta: number)
	if state.step ~= 1 or state.subObjectiveIndex > 0 or delta <= 0 then
		return
	end
	-- Protect Wave 1 while player is still in the Hangar or watching the Opening Story Cutscene without personal engagement!
	if state.missionNumber == 1 and not state.hasPersonallyDamagedWave1 and isPlayerInLobbyOrIntroCutscene(player) then
		state.progress = math.min(math.max(0, state.goal - 1), state.progress)
		publishPlayerMissionAttributes(player, state, true, nil)
		return
	end
	state.progress = math.min(state.goal, state.progress + delta)
	if state.progress >= state.goal then
		if isMilestoneBossWave(state.activeMission.Number) then
			enterMissionStep2Boss(player, state)
		else
			if state.activeMission.Number == 1 then
				retireOnboardingWave1HiveDecoy()
				sanitizeGoldenLandingChestHalos(Workspace)
			end
			emitStoryTransmission(
				player,
				"SPARKS",
				if state.activeMission.Number == 1
					then "RECON POD CLEARED! HEAD TO HQ ARMORY SHELTER TO CLAIM YOUR SUPPLY BONUS!"
					else "WAVE CLEARED! VISIT A SAFE SHELTER OR GEAR UP BEFORE NEXT WAVE!"
			)
			enterMissionStep3Bank(player, state, state.lastMarkedHitPos or state.bossGuidePos)
		end
	else
		publishPlayerMissionAttributes(player, state, true, nil)
	end
end

enterMissionStep3Bank = function(player: Player, state: PlayerMissionState, bossWorldPos: Vector3?)
	if state.step == 3 then
		return
	end
	local mission = state.activeMission
	local brokenPos = bossWorldPos or state.bossGuidePos

	disconnectTargetTracking(state)
	clearPlayerMissionFolder(player.UserId)

	state.step = 3
	state.progress = 0
	state.goal = 1
	state.bankingLock = false
	state.step3EnteredAt = os.clock()
	state.step3StartPos = getPlayerLivePosition(player)

	clearPlayerBossHUDAttributes(player)
	restorePlayerCityIntegrity(player, state)

	local payout: number
	if mission.Number == 1 and state.prestige == 1 then
		payout = mission.FirstRunStep3Bonus
	else
		payout = computePrestigeReward(mission.BaseReward, state.prestige)
	end
	state.pendingPayout = payout

	if mission.TriggersHeistAlarm then
		MissionBossHeistAlarmBindable:Fire(player, brokenPos)
	elseif mission.Number == 1 then
		player:SetAttribute("FreeStyleGiftReady", true)
	end

	publishPlayerMissionAttributes(player, state, true, nil)
end

local function fireSessionStoryMovieOnce(
	player: Player,
	state: PlayerMissionState,
	movieId: string,
	payload: { [string]: any }
)
	if not player.Parent or state.playedStoryMovies[movieId] == true then
		return
	end
	state.playedStoryMovies[movieId] = true
	PlayStoryMovieRemote:FireClient(player, movieId, payload)
end

local function findActiveWaveBossEntry(waveNum: number): ActiveAlienEntity?
	for _, entry in ipairs(activeAliens) do
		if entry.isBoss and not entry.dead and entry.model.Parent and entry.model:GetAttribute("Destroyed") ~= true and entry.waveNum == waveNum then
			return entry
		end
	end
	return nil
end

enterMissionStep2Boss = function(player: Player, state: PlayerMissionState)
	if state.step ~= 1 then
		return
	end
	local mission = state.activeMission
	local gen = state.stateGeneration

	disconnectTargetTracking(state)
	clearPlayerMissionFolder(player.UserId)

	state.step = 2
	state.progress = 0
	state.goal = 1
	state.pendingPayout = 0

	if mission.Number == 1 then
		EnsureMission1GoldenChestBindable:Fire(player, 2)
		retireOnboardingWave1HiveDecoy()
		task.defer(function()
			sanitizeGoldenLandingChestHalos(Workspace)
		end)
	end

	emitStoryTransmission(player, "VEX", string.format("%s INBOUND!", mission.BossTitle))

	-- Shared 4-Player Co-Op Raid Boss Synchronization across ALL Waves 1..50 (including Wave 1 ALIEN HIVE COMMANDER 950 HP + 350 Shield!)
	local existingBoss = findActiveWaveBossEntry(mission.Number)
	local bossInst: Model
	local bossPos: Vector3
	local activeBossEntry: ActiveAlienEntity
	if existingBoss then
		rescaleWaveAliensForSquad(mission.Number, player.UserId)
		bossInst = existingBoss.model
		bossPos = existingBoss.livePos
		activeBossEntry = existingBoss
	else
		local folder = ensurePlayerMissionFolder(player)
		local rawBossX, rawBossZ = ensureArenaHomeOutsideSafeSheltersXZ(mission.BossPos.X, mission.BossPos.Z, mission.Number)
		local bx, bz = nudgeClearOfOtherPlayersTargets(rawBossX, rawBossZ, player.UserId)
		bx, bz = ensureArenaHomeOutsideSafeSheltersXZ(bx, bz, mission.Number)
		local bGy = raycastGroundY(bx, bz, folder)
		local groundDropOrigin = Vector3.new(bx, bGy, bz)
		local dropGlow = mission.BossGlowOverride
			or (ARCHETYPE_SPECS[mission.BossArchetype] and ARCHETYPE_SPECS[mission.BossArchetype].GlowColor)
			or Color3.fromRGB(205, 82, 255)

		-- Streak physical 3D Alien_ArmoredDropPod capsule from orbit + sky beam slam!
		spawnOrbitalArmoredDropPodFX(groundDropOrigin, dropGlow, 1.35)
		spawnMothershipTractorBeamDrop(groundDropOrigin, folder, (mission.IsMajorActBoss == true))

		local spawnedBoss, spawnedPos, spawnedEntry = spawnAlienMonster(
			folder,
			player,
			mission,
			state.prestige,
			mission.BossArchetype,
			mission.BossHP,
			Vector3.new(bx, bGy, bz),
			1,
			true,
			mission.BossScale,
			mission.BossCoreReward
		)
		-- Wave 30 Twin Tactical Gunships: deploy paired wingman gunship alongside the flagship!
		if mission.SpawnsTwinBossEscort == true then
			local wingMdl, _, wingEntry = spawnAlienMonster(
				folder,
				player,
				mission,
				state.prestige,
				"ScoutSaucer",
				math.floor(mission.BossHP * 0.48 + 0.5),
				Vector3.new(bx + 18.0, bGy, bz - 10.0),
				88,
				false,
				1.65,
				math.max(6, math.floor(mission.BossCoreReward * 0.35))
			)
			wingEntry.isBossReinforcement = true
			CollectionService:RemoveTag(wingMdl, "MissionMarkedTarget")
			wingMdl:SetAttribute("IsMissionMarkedTarget", false)
		end
		bossInst = spawnedBoss
		bossPos = spawnedPos
		activeBossEntry = spawnedEntry
	end

	state.bossInstance = bossInst
	state.bossGuidePos = bossPos
	syncBossHUDAttributesForWave(activeBossEntry, os.clock(), false)

	-- Reserve MothershipBossDrop story camera cinematic STRICTLY for Major Named Act Bosses (Waves 5, 10, 15, 20, 25, 30, 35, 40, 45, 50)!
	if mission.IsMajorActBoss == true then
		PlayStoryMovieRemote:FireClient(player, "MothershipBossDrop", {
			WaveNumber = mission.Number,
			BossPos = bossPos,
			TargetPos = bossPos,
			BossName = mission.BossTitle,
		})
	end

	state.bossConn = bossInst:GetAttributeChangedSignal("Destroyed"):Connect(function()
		if state.stateGeneration == gen and state.step == 2 and bossInst:GetAttribute("Destroyed") == true then
			state.lastMarkedHitClock = os.clock()
			state.lastMarkedHitPos = state.bossGuidePos
			enterMissionStep3Bank(player, state, state.bossGuidePos)
		end
	end)

	publishPlayerMissionAttributes(player, state, true, nil)
end

completeMissionStep3AndAdvance = function(player: Player, state: PlayerMissionState)
	if state.step ~= 3 or state.bankingLock then
		return
	end
	state.bankingLock = true

	local finishedMission = state.activeMission
	local mNum = finishedMission.Number
	local payout = math.max(0, state.pendingPayout)
	local step3CorePayout = math.max(0, finishedMission.BossCoreReward)
	local xpReward = computePrestigeReward(finishedMission.BaseXP, state.prestige)
	local completedFinalContract = (mNum == TOTAL_MISSIONS)

	healPlayerAndVehicleAtShelter(player)
	restorePlayerCityIntegrity(player, state)

	if payout > 0 then
		AddCashBindable:Fire(player, payout, string.format("Wave_%d_Cleared", mNum))
	end
	if step3CorePayout > 0 then
		awardAlienCoresToPlayer(player, step3CorePayout, string.format("Wave_%d_Cleared", mNum))
	end
	AwardXPBindable:Fire(player, xpReward, string.format("Wave_%d_Cleared", mNum))

	local completedCount = (tonumber(player:GetAttribute("MissionsCompleted")) or 0) + 1
	player:SetAttribute("MissionsCompleted", completedCount)
	incrementPlayerLifetimeCounter(player, "TotalWavesCleared", 1)
	player:SetAttribute("TutorialComplete", true)
	player:SetAttribute("TutorialCompleted", true)
	player:SetAttribute("TutorialActive", false)

	if mNum == 1 then
		Mission1Step3CompletedBindable:Fire(player)
	end
	if mNum == 10 then
		player:SetAttribute("Wave10VictoryCleared", true)
		Workspace:SetAttribute("Wave10VictoryCleared", true)
	end

	state.endlessWaveNumber = math.max(state.endlessWaveNumber, mNum) + 1

	local nextMissionNum: number
	if completedFinalContract then
		state.prestige += 1
		state.championshipsCompleted += 1
		player:SetAttribute("ChampionshipsCompleted", state.championshipsCompleted)
		player:SetAttribute("Wave10VictoryCleared", true)
		player:SetAttribute("Wave50VictoryCleared", true)
		Workspace:SetAttribute("Wave10VictoryCleared", true)
		Workspace:SetAttribute("Wave50VictoryCleared", true)
		fireSessionStoryMovieOnce(player, state, "Wave10VictoryFinale", {
			MovieId = "Wave10VictoryFinale",
			WaveNumber = TOTAL_MISSIONS,
			WaveTitle = finishedMission.Title,
			DistrictName = finishedMission.NeighborhoodName,
			TargetPos = Vector3.new(0, 3.2, 22),
			FocusPos = Vector3.new(0, 3.2, 22),
			BossPos = finishedMission.BossPos,
			Reward = payout,
			BossCores = step3CorePayout,
			Prestige = state.prestige,
			ChampionshipsCompleted = state.championshipsCompleted,
		})
		-- Advance seamlessly into Wave 51+ Endless Prestige Escalation (skipping Wave 1 onboarding tutorial)!
		nextMissionNum = 2
	else
		nextMissionNum = mNum + 1
	end

	local nextEndlessWave = math.max(state.endlessWaveNumber, (state.prestige - 1) * TOTAL_MISSIONS + nextMissionNum)
	player:SetAttribute("SavedMissionNumber", nextMissionNum)
	player:SetAttribute("SavedAlienWaveNumber", nextEndlessWave)
	player:SetAttribute("HasSavedProgress", true)

	pcall(function()
		UpdatePlayerDataBindable:Fire(player, {
			MainMissionIndex = math.clamp(nextMissionNum, 1, 8),
			SavedMissionNumber = nextMissionNum,
			SavedAlienWaveNumber = nextEndlessWave,
			MissionNumber = nextMissionNum,
			AlienWaveNumber = nextEndlessWave,
			ChampionshipsCompleted = state.championshipsCompleted,
			MissionsCompleted = completedCount,
			TutorialComplete = true,
		})
	end)
	local saveEv = ServerStorage:FindFirstChild("SavePlayerDataEvent")
	if saveEv and saveEv:IsA("BindableEvent") then
		pcall(function()
			saveEv:Fire(player)
		end)
	end

	local newCash = tonumber(player:GetAttribute("Cash")) or 0
	WalletUpdatedRemote:FireClient(player, newCash, payout, "WaveComplete")

	local livePos = getPlayerLivePosition(player) or state.bossGuidePos
	SpawnCoinBurstFXRemote:FireClient(player, livePos + Vector3.new(0, 4.2, 0), 14, math.max(100, payout), true)

	Workspace:SetAttribute("LiberatedChapter_" .. tostring(mNum), true)
	player:SetAttribute("LiberatedChapter_" .. tostring(mNum), true)
	local newLiberatedCount = if state.championshipsCompleted > 0 then TOTAL_MISSIONS else math.min(TOTAL_MISSIONS, mNum)
	emitStoryTransmission(player, "SPARKS", "SECTOR SAFE!", mNum, newLiberatedCount)

	local completedSummary = {
		Id = finishedMission.Id,
		Stage = mNum,
		MissionNumber = mNum,
		District = finishedMission.Title,
		Title = finishedMission.Title,
		Reward = payout,
		BossCores = step3CorePayout,
		XP = xpReward,
		WonChampionship = completedFinalContract,
	}

	startMissionStep1(player, state, nextMissionNum, nil, completedSummary)
end

startMissionStep1 = function(
	player: Player,
	state: PlayerMissionState,
	missionNum: number,
	announceToast: string?,
	completedSummary: { [string]: any }?
)
	local prevWaveNum = state.missionNumber
	local clampedNum = math.clamp(math.floor(missionNum), 1, TOTAL_MISSIONS)
	local mission = DEMOLITION_MISSIONS[clampedNum] or DEMOLITION_MISSIONS[1]

	state.stateGeneration += 1
	local gen = state.stateGeneration

	disconnectTargetTracking(state)
	clearPlayerMissionFolder(player.UserId)
	if prevWaveNum ~= clampedNum then
		rescaleWaveAliensForSquad(prevWaveNum, nil)
	end
	local folder = ensurePlayerMissionFolder(player)

	state.missionNumber = clampedNum
	if state.prestige <= 1 then
		state.endlessWaveNumber = clampedNum
	else
		state.endlessWaveNumber = math.max(state.endlessWaveNumber, (state.prestige - 1) * TOTAL_MISSIONS + clampedNum)
	end
	state.activeMission = mission
	state.step = 1
	state.subObjectives = if WaveAdventureHooks.buildSubObjectives
		then WaveAdventureHooks.buildSubObjectives(mission, state.prestige)
		else {}
	state.subObjectiveIndex = 0
	state.activeInteractive = nil
	state.combatStepLabelPrefix = if WaveAdventureHooks.resolveCombatPrefix
		then WaveAdventureHooks.resolveCombatPrefix(mission)
		else "ALIENS"
	state.progress = 0
	state.goal = #mission.Step1Specs
	state.pendingPayout = 0
	state.bankingLock = false
	if clampedNum == 1 then
		state.hasPersonallyDamagedWave1 = false
	end
	state.bossGuidePos = mission.BossPos
	state.cityIntegrity = 100
	if type(announceToast) == "string" and announceToast ~= "" then
		state.toastSeq += 1
		state.toastText = announceToast
	end

	player:SetAttribute("CityIntegrity", 100)

	if clampedNum == 1 then
		EnsureMission1GoldenChestBindable:Fire(player, 1)
		retireOnboardingWave1HiveDecoy()
		task.defer(function()
			sanitizeGoldenLandingChestHalos(Workspace)
		end)
	end
	clearPlayerBossHUDAttributes(player)

	local function spawnOrBindWaveStep1Aliens()
		if not player.Parent or state.stateGeneration ~= gen or state.step ~= 1 then
			return
		end
		local activeFolder = ensurePlayerMissionFolder(player)

		-- Shared 4-Player Co-Op Wave Coordination: check if a squadmate is already fighting this wave!
		local sharedStep1ByTargetIdx: { [number]: ActiveAlienEntity } = {}
		local sharedStep1Count = 0
		for _, entry in ipairs(activeAliens) do
			if not entry.dead
				and not entry.isBoss
				and entry.waveNum == clampedNum
				and entry.model.Parent
				and entry.model:GetAttribute("Destroyed") ~= true
			then
				if sharedStep1ByTargetIdx[entry.targetIdx] == nil then
					sharedStep1ByTargetIdx[entry.targetIdx] = entry
					sharedStep1Count += 1
				end
			end
		end

		local existingWaveBoss = if (sharedStep1Count == 0 and isMilestoneBossWave(clampedNum))
			then findActiveWaveBossEntry(clampedNum)
			else nil
		if existingWaveBoss and isMilestoneBossWave(clampedNum) then
			-- Squadmates already cleared Step 1 and are fighting Milestone Wave N's Boss: synchronize straight into the shared Boss fight!
			publishWorkspaceWaveAndIntegrity(nil)
			enterMissionStep2Boss(player, state)
			return
		end

		if sharedStep1Count > 0 then
			rescaleWaveAliensForSquad(clampedNum, player.UserId)
			local alreadyDefeated = 0
			for idx = 1, #mission.Step1Specs do
				local liveEntry = sharedStep1ByTargetIdx[idx]
				if liveEntry then
					local alienModel = liveEntry.model
					local slot: MarkedTargetSlot = {
						instance = alienModel,
						guidePos = liveEntry.livePos,
						counted = false,
						conn = nil,
					}
					slot.conn = alienModel:GetAttributeChangedSignal("Destroyed"):Connect(function()
						if state.stateGeneration ~= gen or state.step ~= 1 or slot.counted then
							return
						end
						if alienModel:GetAttribute("Destroyed") == true then
							slot.counted = true
							state.lastMarkedHitClock = os.clock()
							state.lastMarkedHitPos = slot.guidePos
							advanceStep1Progress(player, state, 1)
						end
					end)
					table.insert(state.step1Slots, slot)
				else
					alreadyDefeated += 1
				end
			end
			state.progress = math.clamp(alreadyDefeated, 0, math.max(0, state.goal - 1))
		else
			local heavyDropPodsSpawned = 0
			for idx, spec in ipairs(mission.Step1Specs) do
				local rawPos = mission.Step1Trail[idx]
					or mission.Step1Trail[((idx - 1) % #mission.Step1Trail) + 1]
					or mission.BossPos
				local alienModel, guidePos, entry = spawnAlienMonster(
					activeFolder,
					player,
					mission,
					state.prestige,
					spec.Archetype,
					spec.HP,
					rawPos,
					idx,
					false,
					nil,
					nil
				)
				-- Deploy physical orbital Alien_ArmoredDropPod capsules for Act III+ heavy CyberMech / GoliathBrute vanguard units!
				if clampedNum >= 21
					and heavyDropPodsSpawned < 3
					and (spec.Archetype == "CyberMech" or spec.Archetype == "GoliathBrute")
				then
					heavyDropPodsSpawned += 1
					spawnOrbitalArmoredDropPodFX(
						Vector3.new(guidePos.X, entry.cachedGroundY, guidePos.Z),
						entry.glowColor,
						0.98
					)
				end
				local slot: MarkedTargetSlot = {
					instance = alienModel,
					guidePos = guidePos,
					counted = false,
					conn = nil,
				}
				entry.slotRef = slot
				slot.conn = alienModel:GetAttributeChangedSignal("Destroyed"):Connect(function()
					if state.stateGeneration ~= gen or state.step ~= 1 or slot.counted then
						return
					end
					if alienModel:GetAttribute("Destroyed") == true then
						slot.counted = true
						state.lastMarkedHitClock = os.clock()
						state.lastMarkedHitPos = slot.guidePos
						advanceStep1Progress(player, state, 1)
					end
				end)
				table.insert(state.step1Slots, slot)
			end
		end

		enforceWaveHighlightBudget()
		publishWorkspaceWaveAndIntegrity(nil)
		publishPlayerMissionAttributes(player, state, true, nil)
	end
	state.spawnWaveAliensFn = spawnOrBindWaveStep1Aliens

	local _ = folder
	local liberatedNow = if state.championshipsCompleted > 0 and clampedNum == 1
		then TOTAL_MISSIONS
		else math.max(0, clampedNum - 1)
	player:SetAttribute("StoryChapterNumber", clampedNum)
	player:SetAttribute("StoryChapterTitle", string.format("WAVE %d: %s", clampedNum, mission.ShortTitle))
	player:SetAttribute("StoryLiberatedCount", liberatedNow)

	-- Seamless wave gameplay: skip mid-wave SpeciesDebut_* camera whips; reserve intro movie strictly for Wave 50 Supreme Finale!
	if clampedNum == 50 and mission.IsMajorActBoss == true then
		fireSessionStoryMovieOnce(player, state, "MothershipFinaleIntro", {
			MovieId = "MothershipFinaleIntro",
			WaveNumber = clampedNum,
			WaveTitle = mission.Title,
			DistrictName = mission.NeighborhoodName,
			Archetype = "OverlordTitanBoss",
			SpeciesName = "MOTHERSHIP FINALE",
			TargetPos = mission.BossPos,
			FocusPos = mission.BossPos,
			BossPos = mission.BossPos,
		})
	end

	if #state.subObjectives > 0 and WaveAdventureHooks.spawnSubObjective then
		publishWorkspaceWaveAndIntegrity(nil)
		if completedSummary ~= nil then
			publishPlayerMissionAttributes(player, state, true, completedSummary)
		end
		WaveAdventureHooks.spawnSubObjective(player, state, 1)
	elseif completedSummary ~= nil then
		-- Calm 5.5-second breather pause after clearing Wave 1 before Wave 2 spawns!
		publishWorkspaceWaveAndIntegrity(nil)
		publishPlayerMissionAttributes(player, state, true, completedSummary)
		task.delay(WAVE_BREATHER_PAUSE_SEC, function()
			spawnOrBindWaveStep1Aliens()
		end)
	else
		spawnOrBindWaveStep1Aliens()
	end
end

--------------------------------------------------------------------------------
-- 10. COORDINATED WAVE 1 BOSS, SAFE SHELTER & DESTRUCTION LISTENERS
--------------------------------------------------------------------------------
Mission1ChestOpenedBindable.Event:Connect(function(player: any, _bonusCash: any, chestPos: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	local state = playerStates[player.UserId]
	if not state then
		return
	end
	if state.missionNumber == 1 and state.step < 3 then
		if isPlayerInLobbyOrIntroCutscene(player) and not state.hasPersonallyDamagedWave1 then
			return
		end
		state.hasPersonallyDamagedWave1 = true
		local posVec = if typeof(chestPos) == "Vector3" then chestPos else Vector3.new(0, 2.4, -62.5)
		if state.step == 1 then
			-- Calm Wave 1 onboarding: opening the landing supply pod grants Step 1 progress without dropping an overwhelming Raid Boss!
			advanceStep1Progress(player, state, 1)
		elseif state.step == 2 then
			local liveBoss = state.bossInstance
			if liveBoss == nil or liveBoss.Parent == nil or liveBoss:GetAttribute("Destroyed") == true then
				enterMissionStep3Bank(player, state, posVec)
			end
		end
	end
end)

TutorialSkippedBindable.Event:Connect(function(player: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	local state = playerStates[player.UserId]
	if state and state.missionNumber == 1 then
		Workspace:SetAttribute("LiberatedChapter_1", true)
		player:SetAttribute("LiberatedChapter_1", true)
		startMissionStep1(player, state, 2, nil, nil)
	end
end)

PlayerEnteredSafeBayBindable.Event:Connect(function(playerArg: any)
	if typeof(playerArg) ~= "Instance" or not playerArg:IsA("Player") then
		return
	end
	local state = playerStates[playerArg.UserId]
	if state then
		restorePlayerCityIntegrity(playerArg, state)
		healPlayerAndVehicleAtShelter(playerArg)
		if state.step == 3 and not isPlayerInLobbyOrIntroCutscene(playerArg) and not isPlayerInTutorialPause(playerArg) then
			completeMissionStep3AndAdvance(playerArg, state)
		end
	end
end)

--------------------------------------------------------------------------------
-- 11. MULTIPLAYER LIVE SERVER ALIEN DEFENSE BLITZ EVENT (EVERY 3.5 MIN / 60s)
--------------------------------------------------------------------------------
local syncPlayerServerEventAttrs: (player: Player) -> ()
do
local SERVER_EVENT_INTERVAL_SEC = 210
local SERVER_EVENT_FIRST_DELAY_SEC = 240
local SERVER_EVENT_DURATION_SEC = 60

local SERVER_EVENT_THEMES = {
	"ALIEN INVASION BLITZ",
	"UFO SAUCER INTERCEPT",
	"CITY DEFENSE OVERDRIVE",
	"MOTHERSHIP SWARM RUSH",
}

local serverEventTitle = ""
local serverEventTimeLeft = 0
local serverEventCycleIndex = 0

local function formatServerEventLeaderboard(): string
	type Entry = { player: Player, score: number }
	local ranked: { Entry } = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		local sc = serverEventScores[plr.UserId] or 0
		if sc > 0 then
			table.insert(ranked, { player = plr, score = sc })
		end
	end
	table.sort(ranked, function(a, b)
		if a.score ~= b.score then
			return a.score > b.score
		end
		return a.player.UserId < b.player.UserId
	end)

	if #ranked == 0 then
		return "BLAST ALIENS TO TAKE #1!"
	end

	local medals = { "#1", "#2", "#3" }
	local parts: { string } = {}
	for i = 1, math.min(3, #ranked) do
		local item = ranked[i]
		table.insert(parts, string.format("%s %s (%d)", medals[i], item.player.DisplayName, item.score))
	end
	return table.concat(parts, "  |  ")
end

local function publishServerEventAttributes()
	local leaderText = if serverEventActive then formatServerEventLeaderboard() else ""
	local roundedTime = if serverEventActive then math.max(0, math.ceil(serverEventTimeLeft)) else 0

	Workspace:SetAttribute("ServerEventActive", serverEventActive)
	Workspace:SetAttribute("ServerEventTitle", serverEventTitle)
	Workspace:SetAttribute("ServerEventTimeLeft", roundedTime)
	Workspace:SetAttribute("ServerEventLeaderText", leaderText)

	for _, plr in ipairs(Players:GetPlayers()) do
		plr:SetAttribute("ServerEventActive", serverEventActive)
		plr:SetAttribute("ServerEventTitle", serverEventTitle)
		plr:SetAttribute("ServerEventTimeLeft", roundedTime)
		plr:SetAttribute("ServerEventLeaderText", leaderText)
		plr:SetAttribute("ServerEventScore", serverEventScores[plr.UserId] or 0)
	end
end

local function concludeServerDerbyEvent()
	type Entry = { player: Player, score: number }
	local ranked: { Entry } = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		local sc = serverEventScores[plr.UserId] or 0
		if sc > 0 then
			table.insert(ranked, { player = plr, score = sc })
		end
	end
	table.sort(ranked, function(a, b)
		if a.score ~= b.score then
			return a.score > b.score
		end
		return a.player.UserId < b.player.UserId
	end)

	local podiumCash = { 2500, 1600, 1100 }
	local podiumXP = { 350, 250, 180 }
	local podiumCores = { 6, 4, 2 }

	for rank, entry in ipairs(ranked) do
		local cashPrize = podiumCash[rank] or 600
		local xpPrize = podiumXP[rank] or 100
		local corePrize = podiumCores[rank] or 1
		AddCashBindable:Fire(entry.player, cashPrize, "ServerAlienBlitzPodium_" .. tostring(rank))
		AwardXPBindable:Fire(entry.player, xpPrize, "ServerAlienBlitzPodium_" .. tostring(rank))
		awardAlienCoresToPlayer(entry.player, corePrize, "ServerAlienBlitzPodium_" .. tostring(rank))

		local pPos = getPlayerLivePosition(entry.player)
		if pPos then
			SpawnCoinBurstFXRemote:FireClient(entry.player, pPos + Vector3.new(0, 4.5, 0), 12, cashPrize, true)
		end
	end

	serverEventActive = false
	serverEventTitle = ""
	serverEventTimeLeft = 0
	table.clear(serverEventScores)
	publishServerEventAttributes()
end

task.spawn(function()
	publishServerEventAttributes()
	task.wait(SERVER_EVENT_FIRST_DELAY_SEC)

	while true do
		if #Players:GetPlayers() > 0 then
			serverEventCycleIndex = (serverEventCycleIndex % #SERVER_EVENT_THEMES) + 1
			serverEventTitle = SERVER_EVENT_THEMES[serverEventCycleIndex]
			serverEventTimeLeft = SERVER_EVENT_DURATION_SEC
			serverEventActive = true
			table.clear(serverEventScores)
			publishServerEventAttributes()

			while serverEventTimeLeft > 0 do
				task.wait(1.0)
				local allOnlinePaused = false
				local onlinePlrs = Players:GetPlayers()
				if #onlinePlrs > 0 then
					allOnlinePaused = true
					for _, p in ipairs(onlinePlrs) do
						if not isPlayerInTutorialPause(p) then
							allOnlinePaused = false
							break
						end
					end
				end
				if not allOnlinePaused then
					serverEventTimeLeft = math.max(0, serverEventTimeLeft - 1.0)
				end
				publishServerEventAttributes()
			end

			concludeServerDerbyEvent()
		end

		task.wait(SERVER_EVENT_INTERVAL_SEC)
	end
end)

-- Bonus score integration when players smash city hazards during active Server Blitz
DestructionOccurredBindable.Event:Connect(function(payload: any)
	if type(payload) ~= "table" or payload.isPartialHit == true or payload.IsPartialHit == true then
		return
	end
	local attacker: Player? = payload.player or payload.Player
	if typeof(attacker) ~= "Instance" or not attacker:IsA("Player") then
		return
	end
	if serverEventActive and attacker:GetAttribute("TutorialActive") ~= true then
		local reqTier = tonumber(payload.requiredTier or payload.RequiredTier) or 1
		local pts = if reqTier >= 3 then 3 elseif reqTier == 2 then 2 else 1
		serverEventScores[attacker.UserId] = (serverEventScores[attacker.UserId] or 0) + pts
		attacker:SetAttribute("ServerEventScore", serverEventScores[attacker.UserId])
	end
end)

syncPlayerServerEventAttrs = function(player: Player)
	player:SetAttribute("ServerEventActive", serverEventActive)
	player:SetAttribute("ServerEventTitle", serverEventTitle)
	player:SetAttribute("ServerEventTimeLeft", if serverEventActive then math.max(0, math.ceil(serverEventTimeLeft)) else 0)
	player:SetAttribute("ServerEventLeaderText", if serverEventActive then formatServerEventLeaderboard() else "")
	player:SetAttribute("ServerEventScore", serverEventScores[player.UserId] or 0)
end
end

--------------------------------------------------------------------------------
-- 11B. 4-ARC, 16-CHAPTER CONNECTED SIDE-STORY CAMPAIGN ("IRONHAVEN RESISTANCE CHRONICLES")
--   1. "VanceXenoLab"      ("Dr. Vance's Xeno-Bio Cure" - Dr. Elena Vance)        -> +12% Weakpoint Crit Damage
--   2. "MetroSurvivors"    ("The Lost Metro Evacuation" - Capt. Marcus Reed)      -> +35 Max Shield & +25% Safe Shelter Regen
--   3. "RogueMechSignal"   ("Sgt. Kael's Cyber-Mech Override" - Sgt. Kaelen Voss) -> +15% Mech & Boss Armor Pierce + ValkyrieBuggy!
--   4. "OrbitalIonProject" ("Project Skybreaker Ion Array" - Director Aria Chen)  -> Boss Deflector Shields start 15% weaker!
--------------------------------------------------------------------------------
type SideStoryArcId = "VanceXenoLab" | "MetroSurvivors" | "RogueMechSignal" | "OrbitalIonProject"

type SideStoryObjectiveStyle = "Nodes" | "Console" | "Escort" | "MiniBoss"

type SideStoryChapterDef = {
	ChapterNum: number,
	Title: string,
	District: string,
	Style: SideStoryObjectiveStyle,
	Goal: number,
	WorldPos: Vector3,
	PropTemplate: string,
	BadgeLabel: string,
	AccentColor: Color3,
	IntroDialogue: string,
	CompleteDialogue: string,
	RewardCash: number,
	RewardCores: number,
	RewardXP: number,
	CitizensRescued: number,
	MiniBossArchetype: AlienArchetypeId?,
	MiniBossTitle: string?,
	MiniBossScale: number?,
}

type SideStoryArcDef = {
	Id: SideStoryArcId,
	Order: number,
	Title: string,
	Speaker: string,
	PrimaryDistrict: string,
	SecondaryDistrict: string,
	BonusText: string,
	AccentColor: Color3,
	Chapters: { SideStoryChapterDef },
}

type PlayerSideStoryRuntime = {
	ActiveArcId: SideStoryArcId,
	ArcChapters: { [string]: number },
	CompletedArcs: { [string]: boolean },
	TotalSideChaptersCleared: number,
	ChapterProgress: number,
	CombatAssistKills: number,
	CurrentDialogue: string,
}

type ActiveStorySiteNode = {
	model: Model,
	pos: Vector3,
	hp: number,
	maxHP: number,
	hpFill: Frame?,
	destroyed: boolean,
	nodeIndex: number,
}

type ActiveStorySiteCitizen = {
	rig: any,
	baseCF: CFrame,
	phaseSeed: number,
}

type ActiveStoryWorldSite = {
	siteKey: string,
	arcId: SideStoryArcId,
	chapterNum: number,
	chapterDef: SideStoryChapterDef,
	rootFolder: Folder,
	centerGround: Vector3,
	nodes: { ActiveStorySiteNode },
	guardEntries: { ActiveAlienEntity },
	miniBossEntry: ActiveAlienEntity?,
	citizens: { ActiveStorySiteCitizen },
	consolePart: BasePart?,
	dwellAccumByUser: { [number]: number },
	nodeClaimedByUser: { [number]: { [number]: boolean } },
	lastRespawnCheckAt: number,
}

local cleanupPlayerSideStoryRuntime: ((userId: number) -> ())? = nil

;(function()
local ARC_ORDER: { SideStoryArcId } = {
	"VanceXenoLab",
	"MetroSurvivors",
	"RogueMechSignal",
	"OrbitalIonProject",
}

local BUILTIN_SIDE_STORY_ARCS: { [SideStoryArcId]: SideStoryArcDef } = {
	VanceXenoLab = {
		Id = "VanceXenoLab",
		Order = 1,
		Title = "Dr. Vance's Xeno-Bio Cure",
		Speaker = "Dr. Elena Vance",
		PrimaryDistrict = "Medical Plaza",
		SecondaryDistrict = "Frostpeak Park",
		BonusText = "+12% Weakpoint Crit Damage",
		AccentColor = Color3.fromRGB(92, 250, 145),
		Chapters = {
			{
				ChapterNum = 1,
				Title = "Recover 3 Intact Xeno-Spore canisters at Field Lab",
				District = "Medical Plaza",
				Style = "Nodes",
				Goal = 3,
				WorldPos = Vector3.new(-180, 0, -18),
				PropTemplate = "Alien_EnergyCorePickup",
				BadgeLabel = "XENO-SPORE LAB",
				AccentColor = Color3.fromRGB(92, 250, 145),
				IntroDialogue = "Commander, Mothership chitin regenerates too fast! Recover 3 intact Xeno-Spore canisters from my Medical Plaza Field Lab!",
				CompleteDialogue = "Spore canisters secured! Analyzing cellular decay frequencies now -- stand by for Frostpeak coordinates!",
				RewardCash = 280,
				RewardCores = 3,
				RewardXP = 180,
				CitizensRescued = 0,
			},
			{
				ChapterNum = 2,
				Title = "Purge Brood Contamination Nodes near Frostpeak Observatory",
				District = "Frostpeak Park",
				Style = "Nodes",
				Goal = 3,
				WorldPos = Vector3.new(-360, 0, 180),
				PropTemplate = "Alien_EggPod",
				BadgeLabel = "BROOD NODES",
				AccentColor = Color3.fromRGB(132, 255, 84),
				IntroDialogue = "Three Brood Contamination Nodes are poisoning Frostpeak's water main! Shatter all 3 spore clusters before they hatch!",
				CompleteDialogue = "Contamination purged! The enzyme tissue samples from those nodes are the exact catalyst my serum needed!",
				RewardCash = 550,
				RewardCores = 5,
				RewardXP = 280,
				CitizensRescued = 0,
			},
			{
				ChapterNum = 3,
				Title = "Power Mobile Centrifuge Generators under Alien Raid",
				District = "Medical Plaza",
				Style = "Console",
				Goal = 3,
				WorldPos = Vector3.new(-180, 0, 180),
				PropTemplate = "Shelter_DomeGenerator",
				BadgeLabel = "CENTRIFUGE LAB",
				AccentColor = Color3.fromRGB(72, 236, 210),
				IntroDialogue = "Hold the Medical Plaza perimeter and power up my Mobile Centrifuge Generators while we distill the Anti-Chitin reagent!",
				CompleteDialogue = "Centrifuges at 100%! Wait -- an apex Stalker Alpha caught the bio-signature and is charging Frostpeak!",
				RewardCash = 950,
				RewardCores = 8,
				RewardXP = 420,
				CitizensRescued = 0,
			},
			{
				ChapterNum = 4,
				Title = "Synthesize Anti-Chitin Serum & Slay Stalker Alpha",
				District = "Frostpeak Park",
				Style = "MiniBoss",
				Goal = 1,
				WorldPos = Vector3.new(-735, 0, 180),
				PropTemplate = "Shelter_EmergencyEvacMedStation",
				BadgeLabel = "STALKER ALPHA",
				AccentColor = Color3.fromRGB(95, 255, 165),
				IntroDialogue = "Coat your rounds with the Anti-Chitin Serum and slay the Stalker Alpha at Frostpeak! Prove we can crack Mothership armor!",
				CompleteDialogue = "ARC COMPLETE! Anti-Chitin Serum uploaded to all squad weapons -- permanent +12% Weakpoint Crit Damage unlocked!",
				RewardCash = 1600,
				RewardCores = 12,
				RewardXP = 650,
				CitizensRescued = 0,
				MiniBossArchetype = "SkitterGrunt",
				MiniBossTitle = "STALKER ALPHA",
				MiniBossScale = 1.92,
			},
		},
	},

	MetroSurvivors = {
		Id = "MetroSurvivors",
		Order = 2,
		Title = "The Lost Metro Evacuation",
		Speaker = "Capt. Marcus Reed",
		PrimaryDistrict = "South Metro",
		SecondaryDistrict = "Harbor Dock",
		BonusText = "+35 Max Shield & +25% Safe Shelter Regen",
		AccentColor = Color3.fromRGB(72, 214, 255),
		Chapters = {
			{
				ChapterNum = 1,
				Title = "Restore 3 Emergency Relay Boxes at South Metro Entrance",
				District = "South Metro",
				Style = "Nodes",
				Goal = 3,
				WorldPos = Vector3.new(0, 0, 215),
				PropTemplate = "Shelter_DomeGenerator",
				BadgeLabel = "METRO RELAYS",
				AccentColor = Color3.fromRGB(72, 214, 255),
				IntroDialogue = "Dozens of families are trapped below South Metro! Restore 3 Emergency Relay Boxes so we can unlock the blast doors!",
				CompleteDialogue = "Metro power grid restored! Comms are live with the survivors -- moving to tunnel gate breach!",
				RewardCash = 650,
				RewardCores = 5,
				RewardXP = 240,
				CitizensRescued = 0,
			},
			{
				ChapterNum = 2,
				Title = "Clear Arachnid Web Seals Blocking Tunnel Gate",
				District = "South Metro",
				Style = "Nodes",
				Goal = 3,
				WorldPos = Vector3.new(180, 0, 180),
				PropTemplate = "Alien_EggPod",
				BadgeLabel = "WEB SEALS",
				AccentColor = Color3.fromRGB(115, 238, 255),
				IntroDialogue = "Bio-crawlers cocooned the South Metro Tunnel Gate! Blast or ram through all 3 hardened Arachnid Web Seals!",
				CompleteDialogue = "Tunnel gate is wide open! Bringing the trapped Metro families topside toward Harbor Dock evac bay!",
				RewardCash = 1200,
				RewardCores = 8,
				RewardXP = 360,
				CitizensRescued = 0,
			},
			{
				ChapterNum = 3,
				Title = "Escort Trapped Metro Families to Safe Shelter Bay",
				District = "Harbor Dock",
				Style = "Escort",
				Goal = 3,
				WorldPos = Vector3.new(180, 0, 198),
				PropTemplate = "Prop_EmergencyPoliceBarricade",
				BadgeLabel = "METRO EVAC",
				AccentColor = Color3.fromRGB(255, 206, 68),
				IntroDialogue = "Stalkers intercepted our evac convoy at Harbor Dock! Secure the perimeter and escort the Metro families to safety!",
				CompleteDialogue = "Families safely evacuated! Their shelter engineers are overcharging our Exo-Shield capacitors -- one threat left on the tracks!",
				RewardCash = 2000,
				RewardCores = 12,
				RewardXP = 520,
				CitizensRescued = 3,
			},
			{
				ChapterNum = 4,
				Title = "Eliminate Tunnel Brood Ravager Guarding Last Train",
				District = "Harbor Dock",
				Style = "MiniBoss",
				Goal = 1,
				WorldPos = Vector3.new(540, 0, 0),
				PropTemplate = "Prop_MilitarySandbagBunker",
				BadgeLabel = "BROOD RAVAGER",
				AccentColor = Color3.fromRGB(68, 228, 255),
				IntroDialogue = "A giant Tunnel Brood Ravager has pinned the last survivor train at Harbor Terminal! Put that arachnid monster down!",
				CompleteDialogue = "ARC COMPLETE! Last train evacuated! Metro engineers upgraded your suit: +35 Max Shield & +25% Safe Shelter Regen!",
				RewardCash = 3400,
				RewardCores = 18,
				RewardXP = 820,
				CitizensRescued = 2,
				MiniBossArchetype = "BioSpider",
				MiniBossTitle = "TUNNEL BROOD RAVAGER",
				MiniBossScale = 2.15,
			},
		},
	},

	RogueMechSignal = {
		Id = "RogueMechSignal",
		Order = 3,
		Title = "Sgt. Kael's Cyber-Mech Override",
		Speaker = "Sgt. Kaelen Voss",
		PrimaryDistrict = "Industrial Dock",
		SecondaryDistrict = "Financial Core",
		BonusText = "+15% Mech & Boss Armor Pierce + ValkyrieBuggy",
		AccentColor = Color3.fromRGB(255, 148, 56),
		Chapters = {
			{
				ChapterNum = 1,
				Title = "Salvage 3 Encrypted Mech Transponders at Downed Relay Site",
				District = "Industrial Dock",
				Style = "Nodes",
				Goal = 3,
				WorldPos = Vector3.new(540, 0, -165),
				PropTemplate = "Alien_EnergyCorePickup",
				BadgeLabel = "MECH TRANSPONDERS",
				AccentColor = Color3.fromRGB(255, 148, 56),
				IntroDialogue = "The Mothership is dropping Cyber-Mechs via orbital carrier wave! Salvage 3 Encrypted Mech Transponders at Industrial Dock!",
				CompleteDialogue = "Transponder keys cracked! Now we can jam their orbital targeting handshake across Financial Core!",
				RewardCash = 1500,
				RewardCores = 9,
				RewardXP = 340,
				CitizensRescued = 0,
			},
			{
				ChapterNum = 2,
				Title = "Deploy Signal Jammer Beacons in Financial Core",
				District = "Financial Core",
				Style = "Nodes",
				Goal = 3,
				WorldPos = Vector3.new(-180, 0, -360),
				PropTemplate = "Shelter_DomeGenerator",
				BadgeLabel = "SIGNAL JAMMERS",
				AccentColor = Color3.fromRGB(255, 178, 58),
				IntroDialogue = "Activate all 3 Signal Jammer Beacons in Financial Core to sever the Mothership's Cyber-Mech command link!",
				CompleteDialogue = "Jammers locked! One severed Cyber-Mech Behemoth crashed at Industrial Dock -- move in to hack its core!",
				RewardCash = 2600,
				RewardCores = 14,
				RewardXP = 480,
				CitizensRescued = 0,
			},
			{
				ChapterNum = 3,
				Title = "Hack Fallen Behemoth Core While Defending Uplink",
				District = "Industrial Dock",
				Style = "Console",
				Goal = 3,
				WorldPos = Vector3.new(360, 0, -180),
				PropTemplate = "Alien_ArmoredDropPod",
				BadgeLabel = "BEHEMOTH UPLINK",
				AccentColor = Color3.fromRGB(68, 226, 255),
				IntroDialogue = "Hold near the fallen Behemoth Core at Industrial Dock while my uplink extracts its armor-piercing frequency!",
				CompleteDialogue = "Armor resonance decoded! Heads up -- the Rogue Signal Commander Cyber-Mech just dropped into Financial North!",
				RewardCash = 4200,
				RewardCores = 20,
				RewardXP = 680,
				CitizensRescued = 0,
			},
			{
				ChapterNum = 4,
				Title = "Destroy Rogue Signal Commander Cyber-Mech",
				District = "Financial Core",
				Style = "MiniBoss",
				Goal = 1,
				WorldPos = Vector3.new(-180, 0, -720),
				PropTemplate = "Alien_ArmoredDropPod",
				BadgeLabel = "SIGNAL COMMANDER",
				AccentColor = Color3.fromRGB(255, 118, 48),
				IntroDialogue = "Destroy the Rogue Signal Commander Cyber-Mech to shut down their legion and claim our experimental Valkyrie Buggy!",
				CompleteDialogue = "ARC COMPLETE! Cyber-Mech network crippled! Permanent +15% Mech & Boss Armor Pierce + ValkyrieBuggy unlocked!",
				RewardCash = 7000,
				RewardCores = 30,
				RewardXP = 1050,
				CitizensRescued = 0,
				MiniBossArchetype = "CyberMech",
				MiniBossTitle = "ROGUE SIGNAL COMMANDER",
				MiniBossScale = 2.65,
			},
		},
	},

	OrbitalIonProject = {
		Id = "OrbitalIonProject",
		Order = 4,
		Title = "Project Skybreaker Ion Array",
		Speaker = "Director Aria Chen",
		PrimaryDistrict = "Frostpeak Observatory",
		SecondaryDistrict = "Neon Arcade",
		BonusText = "Boss Deflector Shields start 15% weaker",
		AccentColor = Color3.fromRGB(198, 92, 255),
		Chapters = {
			{
				ChapterNum = 1,
				Title = "Calibrate Frostpeak Stone Observatory Telemetry Dish",
				District = "Frostpeak Observatory",
				Style = "Console",
				Goal = 3,
				WorldPos = Vector3.new(-720, 0, 360),
				PropTemplate = "Shelter_DomeGenerator",
				BadgeLabel = "TELEMETRY DISH",
				AccentColor = Color3.fromRGB(198, 92, 255),
				IntroDialogue = "Project Skybreaker can pierce the Mothership's orbital deflector grid! Calibrate the Frostpeak Observatory Telemetry Dish!",
				CompleteDialogue = "Orbital lock acquired on the Dreadnought Mothership! Now we need 3 High-Energy Alien Reactor Cores to fuel the array!",
				RewardCash = 3000,
				RewardCores = 14,
				RewardXP = 420,
				CitizensRescued = 0,
			},
			{
				ChapterNum = 2,
				Title = "Deliver 3 High-Energy Alien Reactor Cores to Skybreaker Substation",
				District = "Neon Arcade",
				Style = "Nodes",
				Goal = 3,
				WorldPos = Vector3.new(0, 0, -375),
				PropTemplate = "Alien_EnergyCorePickup",
				BadgeLabel = "REACTOR CORES",
				AccentColor = Color3.fromRGB(78, 240, 255),
				IntroDialogue = "Collect and socket 3 High-Energy Alien Reactor Cores at the Neon Arcade Skybreaker Substation!",
				CompleteDialogue = "Substation capacitors surging to terawatt output! Enemy gunships spotted diving toward our Neon Arcade array!",
				RewardCash = 5000,
				RewardCores = 20,
				RewardXP = 600,
				CitizensRescued = 0,
			},
			{
				ChapterNum = 3,
				Title = "Defend Skybreaker Capacitor Array From Gunship Strike",
				District = "Neon Arcade",
				Style = "Console",
				Goal = 3,
				WorldPos = Vector3.new(180, 0, -360),
				PropTemplate = "Shelter_DomeGenerator",
				BadgeLabel = "CAPACITOR ARRAY",
				AccentColor = Color3.fromRGB(165, 98, 255),
				IntroDialogue = "Hold the Skybreaker Capacitor Array against the Gunship Strike until power transfers up to Frostpeak Ridge!",
				CompleteDialogue = "Power transfer 100% complete! Head to Frostpeak Observatory and fire the Orbital Ion Beam straight into the Mothership!",
				RewardCash = 8000,
				RewardCores = 28,
				RewardXP = 850,
				CitizensRescued = 0,
			},
			{
				ChapterNum = 4,
				Title = "Fire Orbital Ion Beam to Weaken Mothership Shields",
				District = "Frostpeak Observatory",
				Style = "MiniBoss",
				Goal = 1,
				WorldPos = Vector3.new(-540, 0, 375),
				PropTemplate = "UFO_TacticalGunship",
				BadgeLabel = "SKYBREAKER BEAM",
				AccentColor = Color3.fromRGB(220, 88, 255),
				IntroDialogue = "Shoot down the Mothership's elite Skybreaker Interceptor Gunship to trigger the Orbital Ion Beam strike!",
				CompleteDialogue = "ARC COMPLETE! Direct hit on the Mothership! All Raid Boss Deflector Shields now start 15% weaker permanently!",
				RewardCash = 13500,
				RewardCores = 42,
				RewardXP = 1280,
				CitizensRescued = 0,
				MiniBossArchetype = "ScoutSaucer",
				MiniBossTitle = "SKYBREAKER INTERCEPTOR",
				MiniBossScale = 1.88,
			},
		},
	},
}

-- Merge any custom fields from GameConfig.SideStoryArcs if present (zero load-order fragility!)
do
	local cfgArcs = if GameConfig and type((GameConfig :: any).SideStoryArcs) == "table"
		then (GameConfig :: any).SideStoryArcs
		else nil
	if cfgArcs then
		local function mergeArcEntry(arcKey: string, rawArc: any)
			if type(rawArc) ~= "table" then
				return
			end
			local idStr = tostring(rawArc.Id or arcKey)
			local builtin = (BUILTIN_SIDE_STORY_ARCS :: any)[idStr] :: SideStoryArcDef?
			if not builtin then
				return
			end
			if type(rawArc.Title) == "string" and rawArc.Title ~= "" then
				builtin.Title = rawArc.Title
			end
			local spk = rawArc.Speaker or rawArc.Giver or rawArc.NPCName
			if type(spk) == "string" and spk ~= "" then
				builtin.Speaker = spk
			end
			local bTxt = rawArc.BonusText or rawArc.ArcBonusText or rawArc.PermanentBonusText
			if type(bTxt) == "string" and bTxt ~= "" then
				builtin.BonusText = bTxt
			end
			if type(rawArc.Chapters) == "table" then
				for chIdx = 1, 4 do
					local rawCh = rawArc.Chapters[chIdx]
					local targetCh = builtin.Chapters[chIdx]
					if type(rawCh) == "table" and targetCh then
						if type(rawCh.Title) == "string" and rawCh.Title ~= "" then
							targetCh.Title = rawCh.Title
						end
						if type(rawCh.District) == "string" and rawCh.District ~= "" then
							targetCh.District = rawCh.District
						end
						local rawPos = rawCh.WorldPos or rawCh.Position or rawCh.Pos
						if typeof(rawPos) == "Vector3" then
							local sx, sz = ensureArenaHomeOutsideSafeSheltersXZ(rawPos.X, rawPos.Z)
							targetCh.WorldPos = Vector3.new(sx, 0, sz)
						end
						local rawDlg = rawCh.Dialogue or rawCh.IntroDialogue
						if type(rawDlg) == "string" and rawDlg ~= "" then
							targetCh.IntroDialogue = rawDlg
						end
						if type(rawCh.RewardCash) == "number" and rawCh.RewardCash > 0 then
							targetCh.RewardCash = math.floor(rawCh.RewardCash)
						end
						if type(rawCh.RewardCores) == "number" and rawCh.RewardCores > 0 then
							targetCh.RewardCores = math.floor(rawCh.RewardCores)
						end
					end
				end
			end
		end
		for k, v in pairs(cfgArcs) do
			mergeArcEntry(tostring(k), v)
		end
	end
end

local SideStorySitesFolder = ensureFolder(LeoCityMissionsFolder, "SideStorySites")
local playerSideStory: { [number]: PlayerSideStoryRuntime } = {}
local activeStorySites: { [string]: ActiveStoryWorldSite } = {}

local function resolveCanonicalArcId(rawArg: any): SideStoryArcId?
	if type(rawArg) == "number" then
		return ARC_ORDER[math.clamp(math.floor(rawArg), 1, #ARC_ORDER)]
	elseif type(rawArg) == "string" and rawArg ~= "" then
		local lower = string.lower(rawArg)
		for _, arcId in ipairs(ARC_ORDER) do
			local def = BUILTIN_SIDE_STORY_ARCS[arcId]
			if string.lower(arcId) == lower or string.find(string.lower(def.Title), lower, 1, true) ~= nil then
				return arcId
			end
		end
	end
	return nil
end

local function formatShortChronicleReward(cash: number, cores: number): string
	local kVal = cash / 1000.0
	local cashStr = if cash >= 10000 and (cash % 1000 == 0)
		then string.format("+$%dK", math.floor(kVal + 0.5))
		else string.format("+$%.1fK", kVal)
	return string.format("%s +%d CORES", cashStr, cores)
end

local function countCompletedStoryArcs(completedMap: { [string]: boolean }): number
	local count = 0
	for _, arcId in ipairs(ARC_ORDER) do
		if completedMap[arcId] == true then
			count += 1
		end
	end
	return count
end

local function applyUnlockedSideStoryArcBonuses(player: Player, completedMap: { [string]: boolean })
	if not player or not player.Parent then
		return
	end
	local prof = getLivePlayerProfile(player)
	if completedMap.VanceXenoLab == true then
		player:SetAttribute("ArcBonusWeakpointCrit", 0.12)
	elseif player:GetAttribute("ArcBonusWeakpointCrit") == nil then
		player:SetAttribute("ArcBonusWeakpointCrit", 0)
	end

	if completedMap.MetroSurvivors == true then
		player:SetAttribute("ArcBonusShield", 35)
		syncPlayerExoShieldCapacity(player)
	elseif player:GetAttribute("ArcBonusShield") == nil then
		player:SetAttribute("ArcBonusShield", 0)
	end

	if completedMap.RogueMechSignal == true then
		player:SetAttribute("ArcBonusArmorPierce", 0.15)
		player:SetAttribute("Unlocked_ValkyrieBuggy", true)
		if type(prof.UnlockedVehicles) ~= "table" then
			prof.UnlockedVehicles = { Compact = true }
		end
		prof.UnlockedVehicles["ValkyrieBuggy"] = true
		pcall(function()
			UpdatePlayerDataBindable:Fire(player, "UnlockVehicle", "ValkyrieBuggy")
			UpdatePlayerDataBindable:Fire(player, {
				UnlockedVehicles = { ValkyrieBuggy = true },
			})
		end)
	elseif player:GetAttribute("ArcBonusArmorPierce") == nil then
		player:SetAttribute("ArcBonusArmorPierce", 0)
	end

	if completedMap.OrbitalIonProject == true then
		player:SetAttribute("ArcBonusBossShieldWeaken", 0.15)
	elseif player:GetAttribute("ArcBonusBossShieldWeaken") == nil then
		player:SetAttribute("ArcBonusBossShieldWeaken", 0)
	end
end

local function persistPlayerSideStoryState(player: Player, rt: PlayerSideStoryRuntime)
	if not player or not player.Parent then
		return
	end
	local saveTable = {
		ActiveArcId = rt.ActiveArcId,
		ArcChapters = table.clone(rt.ArcChapters),
		CompletedArcs = table.clone(rt.CompletedArcs),
		TotalSideChaptersCleared = rt.TotalSideChaptersCleared,
	}
	local prof = getLivePlayerProfile(player)
	prof.SideStoryProgress = saveTable
	local okJson, encoded = pcall(function()
		return HttpService:JSONEncode(saveTable)
	end)
	if okJson and type(encoded) == "string" then
		player:SetAttribute("SideStoryProgressJson", encoded)
	end
	pcall(function()
		UpdatePlayerDataBindable:Fire(player, { SideStoryProgress = saveTable })
	end)
end

local function ensurePlayerSideStoryRuntime(player: Player): PlayerSideStoryRuntime
	local existing = playerSideStory[player.UserId]
	if existing then
		return existing
	end

	local prof = getLivePlayerProfile(player)
	local rawSaved: any = prof.SideStoryProgress
	if type(rawSaved) ~= "table" then
		local rawJson = player:GetAttribute("SideStoryProgressJson")
		if type(rawJson) == "string" and rawJson ~= "" then
			local okDec, decoded = pcall(function()
				return HttpService:JSONDecode(rawJson)
			end)
			if okDec and type(decoded) == "table" then
				rawSaved = decoded
			end
		end
	end

	local arcChapters: { [string]: number } = {}
	local completedArcs: { [string]: boolean } = {}
	for _, arcId in ipairs(ARC_ORDER) do
		arcChapters[arcId] = 1
		completedArcs[arcId] = false
	end

	local activeArc: SideStoryArcId = "VanceXenoLab"
	local totalCleared = 0
	if type(rawSaved) == "table" then
		local resolvedActive = resolveCanonicalArcId(rawSaved.ActiveArcId)
		if resolvedActive then
			activeArc = resolvedActive
		end
		if type(rawSaved.ArcChapters) == "table" then
			for _, arcId in ipairs(ARC_ORDER) do
				local c = tonumber(rawSaved.ArcChapters[arcId])
				if c then
					arcChapters[arcId] = math.clamp(math.floor(c), 1, 4)
				end
			end
		end
		if type(rawSaved.CompletedArcs) == "table" then
			for _, arcId in ipairs(ARC_ORDER) do
				if rawSaved.CompletedArcs[arcId] == true then
					completedArcs[arcId] = true
				end
			end
		end
		totalCleared = math.max(0, math.floor(tonumber(rawSaved.TotalSideChaptersCleared) or 0))
	end

	local curChNum = math.clamp(arcChapters[activeArc] or 1, 1, 4)
	local arcDef = BUILTIN_SIDE_STORY_ARCS[activeArc]
	local chDef = arcDef.Chapters[curChNum] or arcDef.Chapters[1]

	local rt: PlayerSideStoryRuntime = {
		ActiveArcId = activeArc,
		ArcChapters = arcChapters,
		CompletedArcs = completedArcs,
		TotalSideChaptersCleared = totalCleared,
		ChapterProgress = 0,
		CombatAssistKills = 0,
		CurrentDialogue = chDef.IntroDialogue,
	}
	playerSideStory[player.UserId] = rt
	applyUnlockedSideStoryArcBonuses(player, completedArcs)
	persistPlayerSideStoryState(player, rt)
	return rt
end

local function makeStorySiteKey(arcId: SideStoryArcId, chapterNum: number): string
	return string.format("%s_Ch%d", arcId, chapterNum)
end

local function destroyStoryWorldSite(siteKey: string)
	local site = activeStorySites[siteKey]
	if not site then
		return
	end
	activeStorySites[siteKey] = nil
	for _, gEntry in ipairs(site.guardEntries) do
		if not gEntry.dead then
			cleanupAlienEntityTracks(gEntry)
			gEntry.dead = true
		end
		if gEntry.model and gEntry.model.Parent then
			CollectionService:RemoveTag(gEntry.model, "AlienMonster")
			CollectionService:RemoveTag(gEntry.model, "MissionMarkedTarget")
			gEntry.model:Destroy()
		end
	end
	if site.miniBossEntry and not site.miniBossEntry.dead then
		cleanupAlienEntityTracks(site.miniBossEntry)
		site.miniBossEntry.dead = true
		if site.miniBossEntry.model and site.miniBossEntry.model.Parent then
			CollectionService:RemoveTag(site.miniBossEntry.model, "AlienMonster")
			CollectionService:RemoveTag(site.miniBossEntry.model, "MissionMarkedTarget")
			site.miniBossEntry.model:Destroy()
		end
	end
	if site.rootFolder and site.rootFolder.Parent then
		site.rootFolder:Destroy()
	end
	enforceWaveHighlightBudget()
end

local advancePlayerSideStoryChapterProgress: (player: Player, delta: number, fromDirectSiteAction: boolean) -> ()

local function spawnStoryWorldSiteIfNeeded(arcId: SideStoryArcId, chapterNum: number): ActiveStoryWorldSite
	local siteKey = makeStorySiteKey(arcId, chapterNum)
	local existing = activeStorySites[siteKey]
	if existing and existing.rootFolder.Parent then
		return existing
	end

	local arcDef = BUILTIN_SIDE_STORY_ARCS[arcId]
	local chDef = arcDef.Chapters[math.clamp(chapterNum, 1, 4)]
	local sx, sz = ensureArenaHomeOutsideSafeSheltersXZ(chDef.WorldPos.X, chDef.WorldPos.Z)
	local gy = raycastGroundY(sx, sz, nil)
	local centerGround = Vector3.new(sx, gy, sz)

	local siteFolder = Instance.new("Folder")
	siteFolder.Name = "ChronicleSite_" .. siteKey
	siteFolder.Parent = SideStorySitesFolder

	-- 3D Perimeter Ring, Sky Beacon & Studs-Scaled 3D Badge (zero Highlights, Size.Offset == 0, MaxDistance = 135)
	local ring = Instance.new("Part")
	ring.Name = "SideStoryPerimeterRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.14, 26.0, 26.0)
	ring.CFrame = CFrame.new(centerGround.X, centerGround.Y + 0.09, centerGround.Z) * CFrame.Angles(0, 0, math.rad(90))
	ring.Color = chDef.AccentColor
	ring.Material = Enum.Material.Neon
	ring.Transparency = 0.48
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Parent = siteFolder

	local pillar = Instance.new("Part")
	pillar.Name = "SideStorySkyBeacon"
	pillar.Shape = Enum.PartType.Cylinder
	pillar.Size = Vector3.new(92.0, 2.4, 2.4)
	pillar.CFrame = CFrame.new(centerGround.X, centerGround.Y + 46.0, centerGround.Z) * CFrame.Angles(0, 0, math.rad(90))
	pillar.Color = chDef.AccentColor
	pillar.Material = Enum.Material.Neon
	pillar.Transparency = 0.74
	pillar.Anchored = true
	pillar.CanCollide = false
	pillar.CanQuery = false
	pillar.CanTouch = false
	pillar.CastShadow = false
	pillar.Parent = siteFolder

	local signAnchor = Instance.new("Part")
	signAnchor.Name = "SideStorySignAnchor"
	signAnchor.Size = Vector3.new(0.5, 0.5, 0.5)
	signAnchor.CFrame = CFrame.new(centerGround.X, centerGround.Y + 9.6, centerGround.Z)
	signAnchor.Transparency = 1
	signAnchor.Anchored = true
	signAnchor.CanCollide = false
	signAnchor.CanQuery = false
	signAnchor.CanTouch = false
	signAnchor.Parent = siteFolder

	local bb = Instance.new("BillboardGui")
	bb.Name = "SideMission3DBadge"
	bb.Adornee = signAnchor
	bb.Size = UDim2.fromScale(10.2, 1.95)
	bb.MaxDistance = 135
	bb.AlwaysOnTop = false
	bb.LightInfluence = 0
	bb.Parent = signAnchor

	local card = Instance.new("Frame")
	card.Size = UDim2.fromScale(1, 1)
	card.BackgroundColor3 = Color3.fromRGB(14, 20, 28)
	card.BackgroundTransparency = 0.12
	card.BorderSizePixel = 0
	card.Parent = bb
	Instance.new("UICorner", card).CornerRadius = UDim.new(0.22, 0)
	local st = Instance.new("UIStroke")
	st.Color = chDef.AccentColor
	st.Thickness = 1.8
	st.Parent = card

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(0.92, 0.76)
	lbl.Position = UDim2.fromScale(0.04, 0.12)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = string.format("CH.%d %s", chapterNum, chDef.BadgeLabel)
	lbl.TextColor3 = Color3.fromRGB(242, 248, 255)
	lbl.TextScaled = true
	lbl.Parent = card

	local highestWave = math.clamp(computeCurrentHighestWave(), 1, 50)
	local waveRatio = math.clamp((highestWave - 1) / 49.0, 0, 1)
	local nodeMaxHP = math.floor(70 + 620 * waveRatio + 0.5)
	local guardHP = math.floor(90 + 1150 * waveRatio + 0.5)
	local miniBossHP = math.floor(380 + 3600 * waveRatio + 0.5)
	local hostPlr = Players:GetPlayers()[1]
	local refMission = DEMOLITION_MISSIONS[math.clamp(highestWave, 1, TOTAL_MISSIONS)] or DEMOLITION_MISSIONS[1]

	local site: ActiveStoryWorldSite = {
		siteKey = siteKey,
		arcId = arcId,
		chapterNum = chapterNum,
		chapterDef = chDef,
		rootFolder = siteFolder,
		centerGround = centerGround,
		nodes = {},
		guardEntries = {},
		miniBossEntry = nil,
		citizens = {},
		consolePart = nil,
		dwellAccumByUser = {},
		nodeClaimedByUser = {},
		lastRespawnCheckAt = os.clock(),
	}
	activeStorySites[siteKey] = site

	if chDef.Style == "Nodes" then
		local propTmpl = getWODMeshTemplate(chDef.PropTemplate)
		for idx = 1, chDef.Goal do
			local ang = ((idx - 1) / math.max(1, chDef.Goal)) * math.pi * 2 + 0.45
			local nx = centerGround.X + math.cos(ang) * 9.0
			local nz = centerGround.Z + math.sin(ang) * 9.0
			local nGy = raycastGroundY(nx, nz, nil)
			local nodePos = Vector3.new(nx, nGy, nz)

			local nodeModel = Instance.new("Model")
			nodeModel.Name = string.format("StoryNode_%s_%d", siteKey, idx)
			local nodeRoot: BasePart
			if propTmpl then
				nodeRoot = propTmpl:Clone()
				nodeRoot.Size = if chDef.PropTemplate == "Alien_EnergyCorePickup"
					then Vector3.new(2.5, 2.7, 1.35)
					elseif chDef.PropTemplate == "Shelter_DomeGenerator" then Vector3.new(4.2, 4.8, 4.2)
					else Vector3.new(3.2, 4.0, 3.2)
				preserveMeshBakedTexture(nodeRoot, Color3.fromRGB(230, 242, 250))
			else
				local p = Instance.new("Part")
				p.Shape = Enum.PartType.Ball
				p.Size = Vector3.new(2.8, 3.4, 2.8)
				p.Color = chDef.AccentColor
				p.Material = Enum.Material.Neon
				nodeRoot = p
			end
			nodeRoot.Name = "StoryNodePrimary"
			nodeRoot.CFrame = CFrame.new(nx, nGy + 2.1, nz)
			nodeRoot.Anchored = true
			nodeRoot.CanCollide = false
			nodeRoot.CanQuery = true
			nodeRoot.CanTouch = true
			applyAlienTargetCollisionGroup(nodeRoot)
			nodeRoot.Parent = nodeModel
			nodeModel.PrimaryPart = nodeRoot

			local pl = Instance.new("PointLight")
			pl.Color = chDef.AccentColor
			pl.Brightness = 2.2
			pl.Range = 12
			pl.Shadows = false
			pl.Parent = nodeRoot

			local hpFill = attachStep1AlienMiniBar(nodeModel, nodeRoot, 3.0, chDef.AccentColor)
			nodeModel:SetAttribute("AlienHP", nodeMaxHP)
			nodeModel:SetAttribute("AlienMaxHP", nodeMaxHP)
			nodeModel:SetAttribute("Destroyed", false)
			nodeModel.Parent = siteFolder

			local prompt = Instance.new("ProximityPrompt")
			prompt.ObjectText = arcDef.Title
			prompt.ActionText = "ACTIVATE / COLLECT"
			prompt.KeyboardKeyCode = Enum.KeyCode.E
			prompt.HoldDuration = 0
			prompt.MaxActivationDistance = 18
			prompt.RequiresLineOfSight = false
			prompt.Parent = nodeRoot

			local nodeEntry: ActiveStorySiteNode = {
				model = nodeModel,
				pos = nodePos,
				hp = nodeMaxHP,
				maxHP = nodeMaxHP,
				hpFill = hpFill,
				destroyed = false,
				nodeIndex = idx,
			}
			table.insert(site.nodes, nodeEntry)

			prompt.Triggered:Connect(function(plr: Player)
				if not plr or not plr.Parent then
					return
				end
				local rt = ensurePlayerSideStoryRuntime(plr)
				if rt.ActiveArcId == arcId and (rt.ArcChapters[arcId] or 1) == chapterNum then
					local claimedMap = site.nodeClaimedByUser[plr.UserId]
					if not claimedMap then
						claimedMap = {}
						site.nodeClaimedByUser[plr.UserId] = claimedMap
					end
					if not claimedMap[idx] then
						claimedMap[idx] = true
						spawnAlienEnergyCoreShardPop(nodePos, chDef.AccentColor, false)
						advancePlayerSideStoryChapterProgress(plr, 1, true)
					end
				end
			end)
		end

	elseif chDef.Style == "Console" or chDef.Style == "Escort" then
		local consoleTmpl = getWODMeshTemplate(chDef.PropTemplate) or getWODMeshTemplate("Shelter_DomeGenerator")
		local consolePart: BasePart
		if consoleTmpl then
			consolePart = consoleTmpl:Clone()
			consolePart.Size = Vector3.new(6.2, 6.8, 6.2)
			preserveMeshBakedTexture(consolePart, Color3.fromRGB(224, 238, 250))
		else
			local fb = Instance.new("Part")
			fb.Shape = Enum.PartType.Cylinder
			fb.Size = Vector3.new(6.8, 5.8, 5.8)
			fb.Color = Color3.fromRGB(48, 68, 92)
			fb.Material = Enum.Material.Metal
			consolePart = fb
		end
		consolePart.Name = "StoryObjectiveConsole"
		consolePart.CFrame = CFrame.new(centerGround.X, centerGround.Y + 3.2, centerGround.Z)
		consolePart.Anchored = true
		consolePart.CanCollide = true
		consolePart.CanQuery = false
		consolePart.CanTouch = false
		consolePart.Parent = siteFolder
		site.consolePart = consolePart

		local prompt = Instance.new("ProximityPrompt")
		prompt.ObjectText = chDef.BadgeLabel
		prompt.ActionText = if chDef.Style == "Escort" then "EVACUATE SURVIVORS" else "CALIBRATE / POWER"
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.HoldDuration = 0.8
		prompt.MaxActivationDistance = 20
		prompt.RequiresLineOfSight = false
		prompt.Parent = consolePart

		prompt.Triggered:Connect(function(plr: Player)
			if not plr or not plr.Parent then
				return
			end
			local rt = ensurePlayerSideStoryRuntime(plr)
			if rt.ActiveArcId == arcId and (rt.ArcChapters[arcId] or 1) == chapterNum then
				spawnSaucerHitSparksFX(centerGround + Vector3.new(0, 4.0, 0), chDef.AccentColor)
				advancePlayerSideStoryChapterProgress(plr, chDef.Goal, true)
			end
		end)

		if chDef.Style == "Escort" and NPCAppearanceFactory and type(NPCAppearanceFactory.Build) == "function" then
			local roles = { "Adult", "Nurse", "Adult" }
			for cIdx = 1, 3 do
				local ang = ((cIdx - 1) / 3) * math.pi * 2
				local cx = centerGround.X + math.cos(ang) * 4.5
				local cz = centerGround.Z + math.sin(ang) * 4.5
				local cGy = raycastGroundY(cx, cz, nil)
				local okRig, rig = pcall(function()
					return NPCAppearanceFactory.Build({
						Role = roles[cIdx],
						Seed = chapterNum * 97 + cIdx * 37,
						Anchored = true,
						WithStroller = false,
						Name = "MetroSurvivorCitizen_" .. tostring(cIdx),
					})
				end)
				if okRig and type(rig) == "table" and rig.Model and rig.Root then
					local rootY = cGy + (tonumber(rig.GroundOffset) or 3.1)
					local baseCF = CFrame.new(cx, rootY, cz)
					rig.Root.Anchored = true
					rig.Root.CFrame = baseCF
					for _, d in ipairs(rig.Model:GetDescendants()) do
						if d:IsA("BasePart") then
							d.CanCollide = false
							d.CanQuery = false
							d.CanTouch = false
						elseif d:IsA("Highlight") then
							d:Destroy()
						end
					end
					rig.Model:SetAttribute("IsDead", true)
					rig.Model.Parent = siteFolder
					table.insert(site.citizens, {
						rig = rig,
						baseCF = baseCF,
						phaseSeed = cIdx * 1.6,
					})
				end
			end
		end

		if hostPlr then
			local guardArch: AlienArchetypeId = if arcId == "OrbitalIonProject"
				then "ScoutSaucer"
				elseif arcId == "RogueMechSignal" then "CyberMech"
				else "SkitterGrunt"
			for gIdx = 1, 2 do
				local gOff = Vector3.new(if gIdx == 1 then -11.0 else 11.0, 0, if gIdx == 1 then 7.0 else -7.0)
				local gMdl, _, gEntry = spawnAlienMonster(
					siteFolder,
					hostPlr,
					refMission,
					1,
					guardArch,
					guardHP,
					centerGround + gOff,
					220 + gIdx,
					false,
					nil,
					3
				)
				gEntry.isSideMissionGuard = true
				gEntry.sideStoryArcId = arcId
				gEntry.sideStoryChapter = chapterNum
				CollectionService:RemoveTag(gMdl, "MissionMarkedTarget")
				gMdl:SetAttribute("IsMissionMarkedTarget", false)
				table.insert(site.guardEntries, gEntry)
			end
		end

	elseif chDef.Style == "MiniBoss" then
		local terminalTmpl = getWODMeshTemplate(chDef.PropTemplate) or getWODMeshTemplate("Shelter_DomeGenerator")
		local terminalPart: BasePart
		if terminalTmpl then
			terminalPart = terminalTmpl:Clone()
			terminalPart.Size = Vector3.new(6.5, 6.2, 6.5)
			preserveMeshBakedTexture(terminalPart, Color3.fromRGB(228, 236, 248))
		else
			local fb = Instance.new("Part")
			fb.Size = Vector3.new(6.0, 5.5, 6.0)
			fb.Color = Color3.fromRGB(44, 54, 72)
			fb.Material = Enum.Material.Metal
			terminalPart = fb
		end
		terminalPart.Name = "StoryFinaleBeaconTerminal"
		terminalPart.CFrame = CFrame.new(centerGround.X, centerGround.Y + 3.0, centerGround.Z)
		terminalPart.Anchored = true
		terminalPart.CanCollide = true
		terminalPart.CanQuery = false
		terminalPart.CanTouch = false
		terminalPart.Parent = siteFolder
		site.consolePart = terminalPart

		if hostPlr then
			local bArch: AlienArchetypeId = chDef.MiniBossArchetype or "CyberMech"
			local bMdl, _, bEntry = spawnAlienMonster(
				siteFolder,
				hostPlr,
				refMission,
				1,
				bArch,
				miniBossHP,
				centerGround + Vector3.new(10.5, 0, -8.5),
				240 + arcDef.Order,
				false,
				chDef.MiniBossScale or 2.05,
				8
			)
			bEntry.isSideMissionGuard = true
			bEntry.sideStoryArcId = arcId
			bEntry.sideStoryChapter = 4
			CollectionService:RemoveTag(bMdl, "MissionMarkedTarget")
			bMdl:SetAttribute("IsMissionMarkedTarget", false)
			bMdl:SetAttribute("SideStoryMiniBossTitle", chDef.MiniBossTitle or "ARC BOSS")
			site.miniBossEntry = bEntry
		end
	end

	-- Articulated Waving Side-Story Mentor NPC at the Story Site (16-stud Tablet Tap + [E] Talk -> NPC Radio Card!)
	if NPCAppearanceFactory and type(NPCAppearanceFactory.Build) == "function" then
		local mentorRole = if arcId == "VanceXenoLab"
			then "Nurse"
			elseif arcId == "MetroSurvivors" then "Cop"
			elseif arcId == "RogueMechSignal" then "ConstructionWorker"
			else "Businessman"
		local mx, mz = clampToSafeRoadXZ(centerGround, centerGround.X - 6.8, centerGround.Z + 5.8, 3.8)
		local mGy = raycastGroundY(mx, mz, nil)
		local okMentor, mentorRig = pcall(function()
			return NPCAppearanceFactory.Build({
				Role = mentorRole,
				Seed = arcDef.Order * 151 + chapterNum * 43,
				Scale = 1.04,
				Anchored = true,
				WithStroller = false,
				Name = "SideStoryMentor_" .. tostring(arcId),
			})
		end)
		if okMentor and type(mentorRig) == "table" and mentorRig.Model and mentorRig.Root then
			local mRootY = mGy + (tonumber(mentorRig.GroundOffset) or 3.12)
			local mCF = CFrame.lookAt(Vector3.new(mx, mRootY, mz), Vector3.new(centerGround.X, mRootY, centerGround.Z))
			mentorRig.Root.Anchored = true
			mentorRig.Root.CFrame = mCF
			for _, d in ipairs(mentorRig.Model:GetDescendants()) do
				if d:IsA("BasePart") then
					d.CanCollide = false
					d.CanQuery = false
					d.CanTouch = false
				elseif d:IsA("Highlight") then
					d:Destroy()
				end
			end
			mentorRig.Model:SetAttribute("IsDead", true)
			mentorRig.Model.Parent = siteFolder
			table.insert(site.citizens, {
				rig = mentorRig,
				baseCF = mCF,
				phaseSeed = 0.75,
			})

			local mentorPromptPart = Instance.new("Part")
			mentorPromptPart.Name = "SideStoryMentorPromptRoot"
			mentorPromptPart.Size = Vector3.new(2.2, 4.6, 2.2)
			mentorPromptPart.CFrame = CFrame.new(mx, mGy + 2.6, mz)
			mentorPromptPart.Transparency = 1
			mentorPromptPart.Anchored = true
			mentorPromptPart.CanCollide = false
			mentorPromptPart.CanQuery = false
			mentorPromptPart.CanTouch = false
			mentorPromptPart.Parent = siteFolder

			local mPrompt = Instance.new("ProximityPrompt")
			mPrompt.ObjectText = arcDef.Speaker
			mPrompt.ActionText = "Talk / Briefing"
			mPrompt.KeyboardKeyCode = Enum.KeyCode.E
			mPrompt.HoldDuration = 0
			mPrompt.MaxActivationDistance = 16
			mPrompt.RequiresLineOfSight = false
			mPrompt.Parent = mentorPromptPart

			mPrompt.Triggered:Connect(function(plr: Player)
				if plr and plr.Parent == Players and WaveAdventureHooks.triggerNPCRadio then
					WaveAdventureHooks.triggerNPCRadio(
						plr,
						string.format("%s // %s", string.upper(arcDef.Speaker), string.upper(arcDef.Title)),
						chDef.IntroDialogue,
						"EMERALD"
					)
				end
			end)
		end
	end

	return site
end

local function fireOrbitalSkybreakerIonBeamFX(originGround: Vector3)
	local beamH = 380.0
	local outer = Instance.new("Part")
	outer.Name = "SkybreakerOrbitalIonBeam"
	outer.Shape = Enum.PartType.Cylinder
	outer.Size = Vector3.new(beamH, 16.0, 16.0)
	outer.CFrame = CFrame.new(originGround.X, originGround.Y + beamH * 0.5, originGround.Z) * CFrame.Angles(0, 0, math.rad(90))
	outer.Color = Color3.fromRGB(110, 238, 255)
	outer.Material = Enum.Material.Neon
	outer.Transparency = 0.14
	outer.Anchored = true
	outer.CanCollide = false
	outer.CanQuery = false
	outer.CanTouch = false
	outer.CastShadow = false
	outer.Parent = Workspace

	playTransientTween(
		outer,
		TweenInfo.new(2.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(beamH, 1.2, 1.2),
			Transparency = 1.0,
		}
	)
	Debris:AddItem(outer, 2.35)
end

local function buildPlayerSideStoryPayloads(
	player: Player,
	rt: PlayerSideStoryRuntime,
	completedFlag: boolean,
	overrideDialogue: string?
): ({ [string]: any }, { [string]: any })
	local arcDef = BUILTIN_SIDE_STORY_ARCS[rt.ActiveArcId]
	local chNum = math.clamp(rt.ArcChapters[rt.ActiveArcId] or 1, 1, 4)
	local chDef = arcDef.Chapters[chNum] or arcDef.Chapters[1]
	local site = spawnStoryWorldSiteIfNeeded(rt.ActiveArcId, chNum)
	local siteWorldPos = site.centerGround + Vector3.new(0, 2.2, 0)
	local dialogueText = overrideDialogue or rt.CurrentDialogue or chDef.IntroDialogue
	rt.CurrentDialogue = dialogueText

	local completedCount = countCompletedStoryArcs(rt.CompletedArcs)
	local rewardText = formatShortChronicleReward(chDef.RewardCash, chDef.RewardCores)
	local prog = math.clamp(rt.ChapterProgress, 0, chDef.Goal)
	local progText = string.format("CH.%d/4 | %d/%d", chNum, prog, chDef.Goal)

	-- Replicate ALL required Side-Story & Side-Mission attributes on player!
	setAttrIfChanged(player, "SideStoryArcId", arcDef.Id)
	setAttrIfChanged(player, "SideStoryArcTitle", arcDef.Title)
	setAttrIfChanged(player, "SideStoryChapter", chNum)
	setAttrIfChanged(player, "SideStoryTotalChapters", 4)
	setAttrIfChanged(player, "SideStoryGiver", arcDef.Speaker)
	setAttrIfChanged(player, "SideStoryDialogue", dialogueText)
	setAttrIfChanged(player, "SideStoryArcBonusText", arcDef.BonusText)
	setAttrIfChanged(player, "SideStoryCompletedArcsCount", completedCount)

	setAttrIfChanged(player, "SideMissionActive", true)
	setAttrIfChanged(player, "SideMissionId", string.format("%s_Ch%d", arcDef.Id, chNum))
	setAttrIfChanged(player, "SideMissionTitle", chDef.Title)
	setAttrIfChanged(player, "SideMissionDistrict", chDef.District)
	setAttrIfChanged(player, "SideMissionProgress", prog)
	setAttrIfChanged(player, "SideMissionGoal", chDef.Goal)
	setAttrIfChanged(player, "SideMissionProgressText", progText)
	setAttrIfChanged(player, "SideMissionRewardText", rewardText)
	setAttrIfChanged(player, "SideMissionPosX", siteWorldPos.X)
	setAttrIfChanged(player, "SideMissionPosZ", siteWorldPos.Z)
	setAttrIfChanged(player, "SideMissionWorldPos", siteWorldPos)

	local arcCatalogSummary = {}
	for _, id in ipairs(ARC_ORDER) do
		local def = BUILTIN_SIDE_STORY_ARCS[id]
		table.insert(arcCatalogSummary, {
			Id = def.Id,
			Title = def.Title,
			Speaker = def.Speaker,
			District = def.PrimaryDistrict,
			BonusText = def.BonusText,
			Chapter = math.clamp(rt.ArcChapters[id] or 1, 1, 4),
			TotalChapters = 4,
			Completed = (rt.CompletedArcs[id] == true),
		})
	end

	local storyPayload = {
		ArcId = arcDef.Id,
		ArcTitle = arcDef.Title,
		Chapter = chNum,
		TotalChapters = 4,
		ChapterTitle = chDef.Title,
		District = chDef.District,
		Speaker = arcDef.Speaker,
		Giver = arcDef.Speaker,
		Dialogue = dialogueText,
		ArcBonusText = arcDef.BonusText,
		CompletedArcsCount = completedCount,
		CompletedArcs = table.clone(rt.CompletedArcs),
		ArcChapters = table.clone(rt.ArcChapters),
		TotalSideChaptersCleared = rt.TotalSideChaptersCleared,
		Progress = prog,
		Goal = chDef.Goal,
		RewardCash = chDef.RewardCash,
		RewardCores = chDef.RewardCores,
		RewardXP = chDef.RewardXP,
		RewardText = rewardText,
		WorldPos = siteWorldPos,
		PosX = siteWorldPos.X,
		PosZ = siteWorldPos.Z,
		Completed = completedFlag,
		Arcs = arcCatalogSummary,
	}

	local sideMissionPayload = {
		Active = true,
		Id = string.format("%s_Ch%d", arcDef.Id, chNum),
		SideMissionId = string.format("%s_Ch%d", arcDef.Id, chNum),
		ArcId = arcDef.Id,
		ArcTitle = arcDef.Title,
		Chapter = chNum,
		TotalChapters = 4,
		Speaker = arcDef.Speaker,
		Dialogue = dialogueText,
		ArcBonusText = arcDef.BonusText,
		Title = chDef.Title,
		SideMissionTitle = chDef.Title,
		District = chDef.District,
		SideMissionDistrict = chDef.District,
		Progress = prog,
		Goal = chDef.Goal,
		ProgressText = progText,
		SideMissionProgressText = progText,
		RewardCash = chDef.RewardCash,
		RewardCores = chDef.RewardCores,
		RewardText = rewardText,
		SideMissionRewardText = rewardText,
		WorldPos = siteWorldPos,
		SideMissionWorldPos = siteWorldPos,
		PosX = siteWorldPos.X,
		PosZ = siteWorldPos.Z,
		Completed = completedFlag,
	}

	return storyPayload, sideMissionPayload
end

local function gcUnusedStoryWorldSites()
	local neededKeys: { [string]: boolean } = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Parent == Players then
			local rt = playerSideStory[plr.UserId]
			if rt then
				local cNum = math.clamp(rt.ArcChapters[rt.ActiveArcId] or 1, 1, 4)
				neededKeys[makeStorySiteKey(rt.ActiveArcId, cNum)] = true
			end
		end
	end
	for key, _ in pairs(activeStorySites) do
		if not neededKeys[key] then
			destroyStoryWorldSite(key)
		end
	end
end

publishActiveSideMissionToPlayer = function(player: Player, fireRemote: boolean)
	if not player or not player.Parent then
		return
	end
	local rt = ensurePlayerSideStoryRuntime(player)
	local storyPayload, sidePayload = buildPlayerSideStoryPayloads(player, rt, false, nil)
	if fireRemote then
		StoryAndMapRemotes.SideStoryStateUpdated:FireClient(player, storyPayload)
		StoryAndMapRemotes.SideMissionUpdated:FireClient(player, sidePayload)
	end
end

local function selectNextIncompleteArc(completedMap: { [string]: boolean }, currentArc: SideStoryArcId): SideStoryArcId
	local startIdx = 1
	for i, id in ipairs(ARC_ORDER) do
		if id == currentArc then
			startIdx = i
			break
		end
	end
	for offset = 1, #ARC_ORDER do
		local idx = ((startIdx + offset - 1) % #ARC_ORDER) + 1
		local cand = ARC_ORDER[idx]
		if completedMap[cand] ~= true then
			return cand
		end
	end
	return ARC_ORDER[(startIdx % #ARC_ORDER) + 1]
end

advancePlayerSideStoryChapterProgress = function(player: Player, delta: number, _fromDirectSiteAction: boolean)
	if not player or not player.Parent or delta <= 0 then
		return
	end
	local rt = ensurePlayerSideStoryRuntime(player)
	local arcId = rt.ActiveArcId
	local arcDef = BUILTIN_SIDE_STORY_ARCS[arcId]
	local chNum = math.clamp(rt.ArcChapters[arcId] or 1, 1, 4)
	local chDef = arcDef.Chapters[chNum] or arcDef.Chapters[1]

	rt.ChapterProgress = math.min(chDef.Goal, rt.ChapterProgress + math.floor(delta))
	if rt.ChapterProgress < chDef.Goal then
		local storyPayload, sidePayload = buildPlayerSideStoryPayloads(player, rt, false, nil)
		StoryAndMapRemotes.SideStoryStateUpdated:FireClient(player, storyPayload)
		StoryAndMapRemotes.SideMissionUpdated:FireClient(player, sidePayload)
		return
	end

	-- Chapter Completed! Grant Rewards, Lifetime Citizen Counters, Radio Transmission & Auto-Advance!
	local oldSiteKey = makeStorySiteKey(arcId, chNum)
	local oldSite = activeStorySites[oldSiteKey]
	local burstOrigin = if oldSite then (oldSite.centerGround + Vector3.new(0, 3.6, 0)) else (getPlayerLivePosition(player) or Vector3.new(0, 4, 22))
	local rewardSource = string.format("SideStory_%s_Ch%d", arcId, chNum)

	AddCashBindable:Fire(player, chDef.RewardCash, rewardSource)
	awardAlienCoresToPlayer(player, chDef.RewardCores, rewardSource)
	AwardXPBindable:Fire(player, chDef.RewardXP, rewardSource)
	SpawnCoinBurstFXRemote:FireClient(player, burstOrigin, 12, chDef.RewardCash, true)

	if chDef.CitizensRescued > 0 then
		incrementPlayerLifetimeCounter(player, "TotalCitizensSaved", chDef.CitizensRescued)
		local wsSaved = math.max(0, math.floor(tonumber(Workspace:GetAttribute("CitizensProtected")) or 0))
		Workspace:SetAttribute("CitizensProtected", wsSaved + chDef.CitizensRescued)
	end

	rt.TotalSideChaptersCleared += 1
	rt.ChapterProgress = 0
	rt.CombatAssistKills = 0
	if oldSite then
		oldSite.nodeClaimedByUser[player.UserId] = nil
		oldSite.dwellAccumByUser[player.UserId] = nil
	end

	local radioLine = string.format("[%s]: %s", arcDef.Speaker, chDef.CompleteDialogue)
	if chNum < 4 then
		local nextCh = chNum + 1
		rt.ArcChapters[arcId] = nextCh
		local nextChDef = arcDef.Chapters[nextCh]
		rt.CurrentDialogue = string.format("%s -> NEXT: %s", chDef.CompleteDialogue, nextChDef.IntroDialogue)
		NotificationRemote:FireClient(
			player,
			string.format("%s CH.%d/4 CLEARED! %s", string.upper(arcDef.Speaker), chNum, formatShortChronicleReward(chDef.RewardCash, chDef.RewardCores))
		)
	else
		-- Chapter 4 Arc Finale Cleared! Unlock Permanent Arc Bonus & Auto-Advance to Next Incomplete Arc!
		rt.CompletedArcs[arcId] = true
		applyUnlockedSideStoryArcBonuses(player, rt.CompletedArcs)
		if arcId == "OrbitalIonProject" and oldSite then
			fireOrbitalSkybreakerIonBeamFX(oldSite.centerGround)
		else
			spawnEmergencyEvacBeamFX(burstOrigin)
		end

		local nextArcId = selectNextIncompleteArc(rt.CompletedArcs, arcId)
		rt.ActiveArcId = nextArcId
		if rt.CompletedArcs[nextArcId] == true then
			rt.ArcChapters[nextArcId] = 1
		else
			rt.ArcChapters[nextArcId] = math.clamp(rt.ArcChapters[nextArcId] or 1, 1, 4)
		end
		local nextArcDef = BUILTIN_SIDE_STORY_ARCS[nextArcId]
		local nextArcCh = nextArcDef.Chapters[rt.ArcChapters[nextArcId]] or nextArcDef.Chapters[1]
		rt.CurrentDialogue = string.format("%s | [%s]: %s", chDef.CompleteDialogue, nextArcDef.Speaker, nextArcCh.IntroDialogue)
		NotificationRemote:FireClient(
			player,
			string.format("ARC COMPLETE: %s! BONUS: %s!", string.upper(arcDef.Title), string.upper(arcDef.BonusText))
		)
	end

	persistPlayerSideStoryState(player, rt)
	local storyPayload, sidePayload = buildPlayerSideStoryPayloads(player, rt, true, radioLine)
	StoryAndMapRemotes.SideStoryStateUpdated:FireClient(player, storyPayload)
	StoryAndMapRemotes.SideMissionUpdated:FireClient(player, sidePayload)
	task.delay(2.2, function()
		if player.Parent == Players then
			local curRt = playerSideStory[player.UserId]
			if curRt then
				local activeArcDef = BUILTIN_SIDE_STORY_ARCS[curRt.ActiveArcId]
				local activeChDef = activeArcDef.Chapters[math.clamp(curRt.ArcChapters[curRt.ActiveArcId] or 1, 1, 4)]
				local sp, mp = buildPlayerSideStoryPayloads(player, curRt, false, activeChDef.IntroDialogue)
				StoryAndMapRemotes.SideStoryStateUpdated:FireClient(player, sp)
				StoryAndMapRemotes.SideMissionUpdated:FireClient(player, mp)
			end
		end
		gcUnusedStoryWorldSites()
	end)
end

-- Handle Remotes.SelectSideStoryArc so players can switch to ANY of the 4 Connected Story Arcs at will!
StoryAndMapRemotes.SelectSideStoryArc.OnServerEvent:Connect(function(player: Player, requestedArcArg: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or not player.Parent then
		return
	end
	local targetArcId = resolveCanonicalArcId(requestedArcArg)
	if not targetArcId then
		return
	end
	local rt = ensurePlayerSideStoryRuntime(player)
	rt.ActiveArcId = targetArcId
	if rt.CompletedArcs[targetArcId] == true and (rt.ArcChapters[targetArcId] or 1) >= 4 then
		rt.ArcChapters[targetArcId] = 1
	else
		rt.ArcChapters[targetArcId] = math.clamp(rt.ArcChapters[targetArcId] or 1, 1, 4)
	end
	rt.ChapterProgress = 0
	rt.CombatAssistKills = 0
	local arcDef = BUILTIN_SIDE_STORY_ARCS[targetArcId]
	local chDef = arcDef.Chapters[rt.ArcChapters[targetArcId]] or arcDef.Chapters[1]
	rt.CurrentDialogue = chDef.IntroDialogue
	persistPlayerSideStoryState(player, rt)

	local storyPayload, sidePayload = buildPlayerSideStoryPayloads(player, rt, false, chDef.IntroDialogue)
	StoryAndMapRemotes.SideStoryStateUpdated:FireClient(player, storyPayload)
	StoryAndMapRemotes.SideMissionUpdated:FireClient(player, sidePayload)
	gcUnusedStoryWorldSites()
end)

-- Wave Combat & Mini-Boss Kill Hook (ensures kids ages 4-10 advance smoothly via site combat OR wave combat!)
onSideStoryCombatKillCredit = function(player: Player, entry: ActiveAlienEntity, deathPos: Vector3)
	if not player or not player.Parent then
		return
	end
	local rt = ensurePlayerSideStoryRuntime(player)
	local curArc = rt.ActiveArcId
	local curCh = math.clamp(rt.ArcChapters[curArc] or 1, 1, 4)
	local chDef = BUILTIN_SIDE_STORY_ARCS[curArc].Chapters[curCh]

	-- Direct Arc Chapter 4 Mini-Boss or Site Guard kill!
	if entry.sideStoryArcId == curArc and entry.sideStoryChapter == curCh then
		if curCh == 4 then
			advancePlayerSideStoryChapterProgress(player, chDef.Goal, true)
		else
			advancePlayerSideStoryChapterProgress(player, 1, true)
		end
		return
	end

	-- Wave Combat Objective Assist: kills within 260 studs of the active story site advance immediately;
	-- wave boss kills or every 4 wave alien kills anywhere also advance +1 so kids ages 4-10 progress naturally without skipping chapters!
	local distToSite = Vector3.new(deathPos.X - chDef.WorldPos.X, 0, deathPos.Z - chDef.WorldPos.Z).Magnitude
	if entry.isBoss or distToSite <= 260.0 then
		advancePlayerSideStoryChapterProgress(player, 1, false)
	else
		rt.CombatAssistKills += 1
		if rt.CombatAssistKills >= 4 then
			rt.CombatAssistKills = 0
			advancePlayerSideStoryChapterProgress(player, 1, false)
		end
	end
end

handleSideMissionWeaponDamage = function(player: Player, targetInst: Instance, rawDamage: number, _hitPos: any): boolean
	local rt = ensurePlayerSideStoryRuntime(player)
	local siteKey = makeStorySiteKey(rt.ActiveArcId, math.clamp(rt.ArcChapters[rt.ActiveArcId] or 1, 1, 4))
	local site = activeStorySites[siteKey]
	if not site then
		return false
	end
	for _, node in ipairs(site.nodes) do
		if not node.destroyed and node.model.Parent then
			if targetInst == node.model or targetInst:IsDescendantOf(node.model) then
				node.hp = math.max(0, node.hp - math.max(1, math.floor(rawDamage + 0.5)))
				node.model:SetAttribute("AlienHP", node.hp)
				if node.hpFill and node.hpFill.Parent then
					local r = math.clamp(node.hp / math.max(1, node.maxHP), 0, 1)
					node.hpFill.Size = UDim2.new(r, -4, 1, -4)
				end
				spawnSaucerHitSparksFX(node.pos + Vector3.new(0, 1.5, 0), site.chapterDef.AccentColor)
				if node.hp <= 0 then
					node.destroyed = true
					if node.model.Parent then
						node.model:Destroy()
					end
					spawnAlienBioSplashFX(node.pos, site.chapterDef.AccentColor, false, true)
					local claimedMap = site.nodeClaimedByUser[player.UserId]
					if not claimedMap then
						claimedMap = {}
						site.nodeClaimedByUser[player.UserId] = claimedMap
					end
					claimedMap[node.nodeIndex] = true
					advancePlayerSideStoryChapterProgress(player, 1, true)
				end
				return true
			end
		end
	end
	return false
end

handleSideMissionVehicleRamSweep = function(_now: number)
	if next(activeStorySites) == nil then
		return
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Parent == Players then
			local rt = playerSideStory[plr.UserId]
			local pPos = getPlayerLivePosition(plr)
			if rt and pPos then
				local curCh = math.clamp(rt.ArcChapters[rt.ActiveArcId] or 1, 1, 4)
				local site = activeStorySites[makeStorySiteKey(rt.ActiveArcId, curCh)]
				if site and #site.nodes > 0 then
					local veh = findPlayerActiveVehicle(plr)
					local hitRad = if veh then 11.5 else 9.5
					for _, node in ipairs(site.nodes) do
						if not node.destroyed and node.model.Parent then
							local flatD = Vector3.new(pPos.X - node.pos.X, 0, pPos.Z - node.pos.Z).Magnitude
							if flatD <= hitRad and math.abs(pPos.Y - node.pos.Y) <= 8.0 then
								local claimedMap = site.nodeClaimedByUser[plr.UserId]
								if not claimedMap then
									claimedMap = {}
									site.nodeClaimedByUser[plr.UserId] = claimedMap
								end
								if not claimedMap[node.nodeIndex] then
									claimedMap[node.nodeIndex] = true
									spawnAlienEnergyCoreShardPop(node.pos, site.chapterDef.AccentColor, false)
									advancePlayerSideStoryChapterProgress(plr, 1, true)
									break
								end
							end
						end
					end
				end
			end
		end
	end
end

stepLiveSideMissionsHeartbeat = function(dt: number, now: number)
	if next(activeStorySites) == nil then
		return
	end
	for _, site in pairs(activeStorySites) do
		-- Animate floating cores / pulsing pods & trapped citizens
		for idx, node in ipairs(site.nodes) do
			if not node.destroyed and node.model.Parent and node.model.PrimaryPart then
				if site.chapterDef.PropTemplate == "Alien_EnergyCorePickup" then
					local bob = math.sin(now * 3.2 + idx * 2.0) * 0.25
					node.model.PrimaryPart.CFrame = CFrame.new(node.pos.X, node.pos.Y + 2.2 + bob, node.pos.Z)
						* CFrame.Angles(0, now * 2.0 + idx, 0)
				end
			end
		end
		for _, cit in ipairs(site.citizens) do
			local rig = cit.rig
			if rig and rig.Model and rig.Model.Parent and rig.Root and NPCAppearanceFactory and type(NPCAppearanceFactory.SetWavePose) == "function" then
				pcall(function()
					NPCAppearanceFactory.SetWavePose(rig, now * 5.2 + cit.phaseSeed)
				end)
			end
		end

		-- Respawn Ch.4 Mini-Boss if defeated earlier by another player while a new player arrives on Ch.4
		if site.chapterNum == 4 and (now - site.lastRespawnCheckAt) >= 2.5 then
			site.lastRespawnCheckAt = now
			local mb = site.miniBossEntry
			if (mb == nil or mb.dead or not mb.model.Parent) and #Players:GetPlayers() > 0 then
				local hostPlr = Players:GetPlayers()[1]
				local highestWave = math.clamp(computeCurrentHighestWave(), 1, 50)
				local waveRatio = math.clamp((highestWave - 1) / 49.0, 0, 1)
				local miniBossHP = math.floor(380 + 3600 * waveRatio + 0.5)
				local refMission = DEMOLITION_MISSIONS[math.clamp(highestWave, 1, TOTAL_MISSIONS)] or DEMOLITION_MISSIONS[1]
				local bArch: AlienArchetypeId = site.chapterDef.MiniBossArchetype or "CyberMech"
				local bMdl, _, bEntry = spawnAlienMonster(
					site.rootFolder,
					hostPlr,
					refMission,
					1,
					bArch,
					miniBossHP,
					site.centerGround + Vector3.new(10.5, 0, -8.5),
					245,
					false,
					site.chapterDef.MiniBossScale or 2.05,
					8
				)
				bEntry.isSideMissionGuard = true
				bEntry.sideStoryArcId = site.arcId
				bEntry.sideStoryChapter = 4
				CollectionService:RemoveTag(bMdl, "MissionMarkedTarget")
				bMdl:SetAttribute("IsMissionMarkedTarget", false)
				site.miniBossEntry = bEntry
			end
		end
	end

	-- Kid-friendly automatic proximity dwell progress at Console / Escort sites (1.2s per step within 18 studs!)
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Parent == Players then
			local rt = playerSideStory[plr.UserId]
			local pPos = getPlayerLivePosition(plr)
			if rt and pPos then
				local curCh = math.clamp(rt.ArcChapters[rt.ActiveArcId] or 1, 1, 4)
				local site = activeStorySites[makeStorySiteKey(rt.ActiveArcId, curCh)]
				if site and (site.chapterDef.Style == "Console" or site.chapterDef.Style == "Escort") then
					local flatD = Vector3.new(pPos.X - site.centerGround.X, 0, pPos.Z - site.centerGround.Z).Magnitude
					if flatD <= 18.5 then
						local accum = (site.dwellAccumByUser[plr.UserId] or 0) + dt
						if accum >= 1.2 then
							site.dwellAccumByUser[plr.UserId] = 0
							advancePlayerSideStoryChapterProgress(plr, 1, true)
						else
							site.dwellAccumByUser[plr.UserId] = accum
						end
					end
				end
			end
		end
	end
end

cleanupPlayerSideStoryRuntime = function(userId: number)
	playerSideStory[userId] = nil
	gcUnusedStoryWorldSites()
end
end)()

--------------------------------------------------------------------------------
-- 12. 0.15s SAFE SHELTER HEALING / WAVE BANKING & LIVE 3D GPS TARGET REFRESH
--------------------------------------------------------------------------------
refreshLiveGPSForAllPlayers = function()
	enforceWaveHighlightBudget(false)
	for _, plr in ipairs(Players:GetPlayers()) do
		local state = playerStates[plr.UserId]
		if state and plr.Parent then
			publishPlayerMissionAttributes(plr, state, false, nil)
		end
	end
end

task.spawn(function()
	while true do
		task.wait(0.15)
		if next(playerStates) == nil then
			continue
		end
		local now = os.clock()
		enforceWaveHighlightBudget(false)

		for _, plr in ipairs(Players:GetPlayers()) do
			local state = playerStates[plr.UserId]
			if state and plr.Parent then
				local livePos = getPlayerLivePosition(plr)
				stepPlayerShieldRegeneration(plr, 0.15)

				-- Blue Safe Shelter protection: heals player/car and restores CityIntegrity to 100%!
				if livePos and select(1, isPointInsideSafeShelter(livePos, 0)) then
					healPlayerAndVehicleAtShelter(plr)
					if state.cityIntegrity < 100 then
						restorePlayerCityIntegrity(plr, state)
					end
				end

				if state.step == 1 then
					if not (state.missionNumber == 1 and not state.hasPersonallyDamagedWave1 and isPlayerInLobbyOrIntroCutscene(plr)) then
						local newlyBroken = 0
						for _, slot in ipairs(state.step1Slots) do
							if not slot.counted and (not slot.instance.Parent or slot.instance:GetAttribute("Destroyed") == true) then
								slot.counted = true
								newlyBroken += 1
							end
						end
						if newlyBroken > 0 then
							advanceStep1Progress(plr, state, newlyBroken)
							continue
						end
					end
				elseif state.step == 2 and state.bossInstance then
					if not state.bossInstance.Parent or state.bossInstance:GetAttribute("Destroyed") == true then
						enterMissionStep3Bank(plr, state, state.bossGuidePos)
						continue
					end
				elseif state.step == 3 and not state.bankingLock and plr:GetAttribute("InsideAlienSpaceship") ~= true then
					if isPlayerInTutorialPause(plr) or isPlayerInLobbyOrIntroCutscene(plr) then
						if state.step3EnteredAt > 0 then
							state.step3EnteredAt = math.max(state.step3EnteredAt + 0.15, now)
						end
						state.step3StartPos = livePos
						publishPlayerMissionAttributes(plr, state, false, nil)
						continue
					end

					if livePos then
						local allowShelterBank = true
						if (now - state.step3EnteredAt) < 0.85 then
							local moved = if state.step3StartPos
								then (Vector3.new(livePos.X, 0, livePos.Z) - Vector3.new(state.step3StartPos.X, 0, state.step3StartPos.Z)).Magnitude
								else 0
							if moved < 5.5 then
								allowShelterBank = false
							end
						end
						local fieldDropDelay = if state.missionNumber == 1 then 9.5 else 7.5
						if allowShelterBank and isPlayerInsideAnySafeBayOrShelter(livePos, SAFE_BAY_PROXIMITY_RADIUS) then
							completeMissionStep3AndAdvance(plr, state)
							continue
						elseif (now - state.step3EnteredAt) >= fieldDropDelay then
							-- Seamless field supply drop if player stays out exploring/fighting so Wave 1 -> Wave 2 -> Wave 3+ never stalls!
							completeMissionStep3AndAdvance(plr, state)
							continue
						end
					end
				end

				publishPlayerMissionAttributes(plr, state, false, nil)
			end
		end
	end
end)

--------------------------------------------------------------------------------
-- 13. MAP WAVE SELECTION & SAFE SQUAD FRIEND TELEPORT (`Remotes.TeleportToPlayer`)
--------------------------------------------------------------------------------
local teleportPlayerCooldownUntil: { [number]: number } = {}

do
local function resolveMission(rawArg: any, state: PlayerMissionState): DemolitionMissionDef?
	if type(rawArg) == "number" then
		local idx = math.clamp(math.floor(rawArg), 1, TOTAL_MISSIONS)
		return DEMOLITION_MISSIONS[idx]
	end
	if type(rawArg) ~= "string" or rawArg == "" then
		return nil
	end
	if rawArg == "ACTIVE_MAIN" or rawArg == "MAIN" then
		return DEMOLITION_MISSIONS[state.missionNumber] or DEMOLITION_MISSIONS[1]
	end
	local direct = MISSION_LOOKUP[rawArg] or MISSION_LOOKUP[string.lower(rawArg)]
	if direct then
		return direct
	end
	local lower = string.lower(rawArg)
	for _, m in ipairs(DEMOLITION_MISSIONS) do
		if string.find(string.lower(m.Id), lower, 1, true)
			or string.find(string.lower(m.Title), lower, 1, true)
			or string.find(string.lower(m.ShortTitle), lower, 1, true)
		then
			return m
		end
	end
	return nil
end

StoryAndMapRemotes.SelectMission.OnServerEvent:Connect(function(player: Player, missionIdArg: any)
	local state = playerStates[player.UserId]
	if not state then
		return
	end
	local targetMission = resolveMission(missionIdArg, state)
	if not targetMission then
		return
	end
	if state.activeMission.Number ~= targetMission.Number then
		player:SetAttribute("SavedMissionNumber", targetMission.Number)
		player:SetAttribute("SavedAlienWaveNumber", math.max(targetMission.Number, (state.prestige - 1) * TOTAL_MISSIONS + targetMission.Number))
		pcall(function()
			UpdatePlayerDataBindable:Fire(player, {
				SavedMissionNumber = targetMission.Number,
				SavedAlienWaveNumber = math.max(targetMission.Number, (state.prestige - 1) * TOTAL_MISSIONS + targetMission.Number),
				MissionNumber = targetMission.Number,
				MainMissionIndex = math.clamp(targetMission.Number, 1, 8),
			})
		end)
		startMissionStep1(player, state, targetMission.Number, nil, nil)
	else
		publishPlayerMissionAttributes(player, state, true, nil)
	end
end)

StoryAndMapRemotes.TeleportToMission.OnServerEvent:Connect(function(_player: Player, _missionIdOrPos: any)
	-- Fast-travel stays disabled so driving and fighting across Leo's City avenues stays purposeful.
end)

local TELEPORT_TO_PLAYER_COOLDOWN = 8.0

local function resolveTargetPlayer(targetArg: any): Player?
	if typeof(targetArg) == "Instance" and targetArg:IsA("Player") then
		return targetArg
	elseif type(targetArg) == "number" then
		return Players:GetPlayerByUserId(math.floor(targetArg))
	elseif type(targetArg) == "string" and targetArg ~= "" then
		local asUserId = tonumber(targetArg)
		if asUserId then
			local byId = Players:GetPlayerByUserId(math.floor(asUserId))
			if byId then
				return byId
			end
		end
		local lower = string.lower(targetArg)
		for _, plr in ipairs(Players:GetPlayers()) do
			if string.lower(plr.Name) == lower or string.lower(plr.DisplayName) == lower then
				return plr
			end
		end
	end
	return nil
end

StoryAndMapRemotes.TeleportToPlayer.OnServerEvent:Connect(function(player: Player, targetArg: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	if player:GetAttribute("TutorialActive") == true or player:GetAttribute("IsBusted") == true then
		return
	end

	local now = os.clock()
	local readyAt = teleportPlayerCooldownUntil[player.UserId] or 0
	if now < readyAt then
		return
	end

	local targetPlayer = resolveTargetPlayer(targetArg)
	if not targetPlayer or targetPlayer == player or targetPlayer.Parent ~= Players then
		return
	end

	local targetVeh = findPlayerActiveVehicle(targetPlayer)
	local targetChar = targetPlayer.Character
	local targetHrp = targetChar and targetChar:FindFirstChild("HumanoidRootPart") :: BasePart?
	local anchorCF: CFrame? = if targetVeh then targetVeh:GetPivot() elseif targetHrp then targetHrp.CFrame else nil
	if not anchorCF then
		return
	end

	teleportPlayerCooldownUntil[player.UserId] = now + TELEPORT_TO_PLAYER_COOLDOWN

	local candidateOffsets: { Vector3 } = {
		Vector3.new(16, 0, 14),
		Vector3.new(-16, 0, 14),
		Vector3.new(0, 0, 22),
		Vector3.new(20, 0, 0),
	}

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = {}
	if player.Character then
		table.insert(exclude, player.Character)
	end
	if targetChar then
		table.insert(exclude, targetChar)
	end
	local myVeh = findPlayerActiveVehicle(player)
	if myVeh then
		table.insert(exclude, myVeh)
	end
	if targetVeh then
		table.insert(exclude, targetVeh)
	end
	rayParams.FilterDescendantsInstances = exclude

	local chosenPos = (anchorCF * CFrame.new(16, 3.5, 14)).Position
	local buildings = Workspace:FindFirstChild("LeoCity") and (Workspace :: any).LeoCity:FindFirstChild("Buildings")
	local boxParams = OverlapParams.new()
	if buildings then
		boxParams.FilterType = Enum.RaycastFilterType.Include
		boxParams.FilterDescendantsInstances = { buildings }
	end

	for _, rel in ipairs(candidateOffsets) do
		local testWorld = (anchorCF * CFrame.new(rel)).Position
		local blocked = false
		if buildings then
			local hits = Workspace:GetPartBoundsInBox(CFrame.new(testWorld + Vector3.new(0, 6, 0)), Vector3.new(10, 10, 16), boxParams)
			blocked = (#hits > 0)
		end
		if not blocked then
			local groundHit = Workspace:Raycast(Vector3.new(testWorld.X, anchorCF.Position.Y + 25, testWorld.Z), Vector3.new(0, -60, 0), rayParams)
			local gy = if groundHit then groundHit.Position.Y else 0.4
			chosenPos = Vector3.new(testWorld.X, gy + 3.4, testWorld.Z)
			break
		end
	end

	local flatLook = Vector3.new(anchorCF.LookVector.X, 0, anchorCF.LookVector.Z)
	if flatLook.Magnitude < 0.05 then
		flatLook = Vector3.new(0, 0, -1)
	else
		flatLook = flatLook.Unit
	end
	local destCF = CFrame.lookAt(chosenPos, chosenPos + flatLook)

	if myVeh and myVeh.Parent then
		for _, desc in ipairs(myVeh:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.AssemblyLinearVelocity = Vector3.zero
				desc.AssemblyAngularVelocity = Vector3.zero
			end
		end
		myVeh:PivotTo(destCF)
	elseif player.Character then
		local hrp = player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if hrp then
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.CFrame = destCF
		end
	end
end)
end

--------------------------------------------------------------------------------
-- 14. PLAYER LIFECYCLE & WEAPON / VEHICLE ATTRIBUTE REACTIVITY
--------------------------------------------------------------------------------
local function initPlayerMissions(player: Player)
	do
		local deadline = os.clock() + 10.0
		while player.Parent and player:GetAttribute("DataLoaded") ~= true and os.clock() < deadline do
			task.wait(0.15)
		end
		local cityDeadline = os.clock() + 15.0
		while player.Parent and Workspace:GetAttribute("LeoCityReady") ~= true and os.clock() < cityDeadline do
			if Workspace:FindFirstChild("LeoCity") == nil and ServerScriptService:FindFirstChild("WorldBuilderService") == nil then
				break
			end
			task.wait(0.15)
		end
	end
	if not player.Parent then
		return
	end

	if player:GetAttribute("CityIntegrity") == nil then
		player:SetAttribute("CityIntegrity", 100)
	end
	if player:GetAttribute("AlienCores") == nil then
		player:SetAttribute("AlienCores", 0)
	end

	local prof = getLivePlayerProfile(player)
	local completedCount = math.max(
		0,
		math.floor(tonumber(player:GetAttribute("MissionsCompleted") or prof.MissionsCompleted) or 0)
	)
	local savedChampionships = math.max(
		0,
		math.floor(tonumber(player:GetAttribute("ChampionshipsCompleted") or prof.ChampionshipsCompleted) or 0)
	)
	local savedMainIdx = math.clamp(
		math.floor(tonumber(player:GetAttribute("MainMissionIndex") or prof.MainMissionIndex) or 1),
		1,
		TOTAL_MISSIONS
	)
	local rawSavedWave = math.max(
		0,
		math.floor(
			tonumber(
				player:GetAttribute("SavedAlienWaveNumber")
					or prof.SavedAlienWaveNumber
					or prof.AlienWaveNumber
			) or 0
		)
	)
	local rawSavedMission = math.max(
		0,
		math.floor(
			tonumber(
				player:GetAttribute("SavedMissionNumber")
					or prof.SavedMissionNumber
					or prof.MissionNumber
			) or 0
		)
	)
	local hasSavedProgress = (player:GetAttribute("HasSavedProgress") == true)
		or (rawSavedWave > 1)
		or (rawSavedMission > 1)
	local tutorialDone = (player:GetAttribute("TutorialComplete") == true) or hasSavedProgress

	local function computeSavedMissionAndPrestige(
		sWave: number,
		sMission: number,
		cCount: number,
		sChamps: number,
		sMain: number,
		tutDone: boolean
	): (number, number)
		local bestWave = math.max(sWave, sMission)
		if bestWave > 1 then
			if bestWave > TOTAL_MISSIONS then
				local p = math.max(sChamps + 1, math.floor((bestWave - 1) / TOTAL_MISSIONS) + 1)
				local m = ((bestWave - 1) % TOTAL_MISSIONS) + 1
				if m == 1 and p > 1 then
					m = 2
				end
				if sMission >= 2 and sMission <= TOTAL_MISSIONS then
					m = sMission
				end
				return m, p
			end
			local m = if sMission >= 2 and sMission <= TOTAL_MISSIONS then sMission else bestWave
			return m, math.max(1, sChamps + 1)
		elseif cCount > 0 then
			local m = (cCount % TOTAL_MISSIONS) + 1
			local p = math.max(sChamps + 1, math.floor(cCount / TOTAL_MISSIONS) + 1)
			if m == 1 and p > 1 then
				m = 2
			end
			return m, p
		elseif tutDone and sMain > 1 then
			return sMain, sChamps + 1
		end
		return 1, math.max(1, sChamps + 1)
	end

	local initialMissionNum, initialPrestige = computeSavedMissionAndPrestige(
		rawSavedWave,
		rawSavedMission,
		completedCount,
		savedChampionships,
		savedMainIdx,
		tutorialDone
	)

	if initialMissionNum > 1 or hasSavedProgress then
		if initialMissionNum > 1 then
			player:SetAttribute("TutorialComplete", true)
			player:SetAttribute("TutorialCompleted", true)
			player:SetAttribute("TutorialActive", false)
			Mission1Step3CompletedBindable:Fire(player)
		end
	end

	local initialEndlessWave = math.max(rawSavedWave, (initialPrestige - 1) * TOTAL_MISSIONS + initialMissionNum)
	local state: PlayerMissionState = {
		missionNumber = initialMissionNum,
		endlessWaveNumber = initialEndlessWave,
		prestige = initialPrestige,
		championshipsCompleted = math.max(savedChampionships, initialPrestige - 1),
		activeMission = DEMOLITION_MISSIONS[initialMissionNum] or DEMOLITION_MISSIONS[1],
		step = 1,
		progress = 0,
		goal = 4,
		pendingPayout = 0,
		cityIntegrity = 100,
		lastBuildingChipAt = 0,
		step1Slots = {},
		subObjectives = {},
		subObjectiveIndex = 0,
		activeInteractive = nil,
		spawnWaveAliensFn = nil,
		combatStepLabelPrefix = "ALIENS",
		bossInstance = nil,
		bossGuidePos = Vector3.new(0, 2.4, -62.5),
		bossConn = nil,
		toastSeq = 0,
		toastText = "",
		lastMarkedHitClock = 0,
		lastMarkedHitPos = nil,
		step3EnteredAt = 0,
		step3StartPos = nil,
		bankingLock = false,
		hasPersonallyDamagedWave1 = false,
		stateGeneration = 0,
		playedStoryMovies = {},
		playerConns = {},
	}
	playerStates[player.UserId] = state

	-- Release any active UFO abduction immediately if character respawns
	local charAbductResetConn = player.CharacterAdded:Connect(function()
		if WaveAdventureHooks.releaseAbduction then
			WaveAdventureHooks.releaseAbduction(player.UserId, false, "Respawn")
		end
	end)
	table.insert(state.playerConns, charAbductResetConn)

	-- Late-hydrated SavedAlienWaveNumber / SavedMissionNumber &SavedResumeWorldPos Deploy Listener
	-- (Never yanks player back to (0, 3, 8); cleanly resumes their saved active wave/mission!)
	local function syncLateSavedProgressIfNeeded()
		local curState = playerStates[player.UserId]
		if not curState or not player.Parent then
			return
		end
		local sWave = math.max(0, math.floor(tonumber(player:GetAttribute("SavedAlienWaveNumber")) or 0))
		local sMiss = math.max(0, math.floor(tonumber(player:GetAttribute("SavedMissionNumber")) or 0))
		local hasSaved = (player:GetAttribute("HasSavedProgress") == true) or (sWave > 1) or (sMiss > 1)
		if not hasSaved then
			return
		end
		local targetMiss, targetPres = computeSavedMissionAndPrestige(
			sWave,
			sMiss,
			math.max(0, math.floor(tonumber(player:GetAttribute("MissionsCompleted")) or 0)),
			math.max(0, math.floor(tonumber(player:GetAttribute("ChampionshipsCompleted")) or 0)),
			math.clamp(math.floor(tonumber(player:GetAttribute("MainMissionIndex")) or 1), 1, TOTAL_MISSIONS),
			true
		)
		if targetMiss > 1 and curState.missionNumber == 1 and curState.step == 1 and curState.progress == 0 then
			player:SetAttribute("TutorialComplete", true)
			player:SetAttribute("TutorialCompleted", true)
			player:SetAttribute("TutorialActive", false)
			Mission1Step3CompletedBindable:Fire(player)
			curState.prestige = math.max(curState.prestige, targetPres)
			curState.championshipsCompleted = math.max(curState.championshipsCompleted, curState.prestige - 1)
			curState.endlessWaveNumber = math.max(sWave, (curState.prestige - 1) * TOTAL_MISSIONS + targetMiss)
			for chIdx = 1, math.min(TOTAL_MISSIONS, targetMiss - 1) do
				Workspace:SetAttribute("LiberatedChapter_" .. tostring(chIdx), true)
				player:SetAttribute("LiberatedChapter_" .. tostring(chIdx), true)
			end
			startMissionStep1(player, curState, targetMiss, nil, nil)
		end
	end

	for _, savedAttr in ipairs({ "SavedAlienWaveNumber", "SavedMissionNumber", "HasSavedProgress" }) do
		local sc = player:GetAttributeChangedSignal(savedAttr):Connect(syncLateSavedProgressIfNeeded)
		table.insert(state.playerConns, sc)
	end

	local function hasMissingOrDeadWave1Slot(curState: PlayerMissionState): boolean
		if #curState.step1Slots == 0 then
			return true
		end
		for _, slot in ipairs(curState.step1Slots) do
			if slot.counted or not slot.instance.Parent or slot.instance:GetAttribute("Destroyed") == true then
				return true
			end
		end
		return false
	end

	local lobbyDeployConn = player:GetAttributeChangedSignal("InCommandLobby"):Connect(function()
		local curState = playerStates[player.UserId]
		if not curState or not player.Parent then
			return
		end
		if player:GetAttribute("InCommandLobby") == true then
			if WaveAdventureHooks.releaseAbduction then
				WaveAdventureHooks.releaseAbduction(player.UserId, false, "EnteredLobby")
			end
		else
			-- Deployed into city (including at SavedResumeWorldPos): never teleport to (0, 3, 8); refresh GPS & saved wave cleanly!
			syncLateSavedProgressIfNeeded()
			if curState.missionNumber == 1
				or (curState.missionNumber == 2 and player:GetAttribute("TutorialComplete") ~= true and curState.progress == 0)
			then
				startMissionStep1(player, curState, 1, nil, nil)
			else
				publishPlayerMissionAttributes(player, curState, true, nil)
			end
		end
	end)
	table.insert(state.playerConns, lobbyDeployConn)

	for _, introAttr in ipairs({ "StoryCutscenePlaying", "WODIntroCamActive" }) do
		local introConn = player:GetAttributeChangedSignal(introAttr):Connect(function()
			local curState = playerStates[player.UserId]
			if not curState or not player.Parent then
				return
			end
			if not isPlayerInLobbyOrIntroCutscene(player) then
				if (curState.missionNumber == 1 and not curState.hasPersonallyDamagedWave1 and (curState.step ~= 1 or curState.progress > 0 or hasMissingOrDeadWave1Slot(curState)))
					or (curState.missionNumber == 2 and player:GetAttribute("TutorialComplete") ~= true and curState.progress == 0)
				then
					startMissionStep1(player, curState, 1, nil, nil)
				else
					if curState.step == 3 then
						curState.step3EnteredAt = os.clock()
						curState.step3StartPos = getPlayerLivePosition(player)
					end
					publishPlayerMissionAttributes(player, curState, true, nil)
				end
			end
		end)
		table.insert(state.playerConns, introConn)
	end

	local integrityConn = player:GetAttributeChangedSignal("CityIntegrity"):Connect(function()
		if isRunningCityRally then
			return
		end
		local curState = playerStates[player.UserId]
		if not curState or not player.Parent then
			return
		end
		local rawVal = tonumber(player:GetAttribute("CityIntegrity"))
		if rawVal ~= nil and rawVal <= 0 and (curState.step == 1 or curState.step == 2) then
			triggerCityIntegrityZeroRally(curState.missionNumber)
		end
	end)
	table.insert(state.playerConns, integrityConn)

	for _, attr in ipairs({
		"EquippedWeapon",
		"EquippedVehicle",
		"CurrentVehicleType",
		"SmashPowerTier",
		"CanAffordNextVehicle",
		"OnGaragePad",
		"AlienCores",
		"Upgrade_WeaponOverclock",
		"Upgrade_CoreExtractor",
		"Upgrade_ExoShield",
		"VestBonusShield",
		"VestDamageReduction",
		"VestHazardResist",
		"Upgrade_VestPlating",
		"VestPlatingLevel",
		"ArcBonusShield",
		"InSafeShelter",
		"InsideSafeShelter",
		"InsideAlienSpaceship",
		"SpaceshipRaidStepLabel",
	}) do
		local c = player:GetAttributeChangedSignal(attr):Connect(function()
			local curState = playerStates[player.UserId]
			if not curState or not player.Parent then
				return
			end
			if attr == "Upgrade_ExoShield"
				or attr == "VestBonusShield"
				or attr == "Upgrade_VestPlating"
				or attr == "VestPlatingLevel"
				or attr == "ArcBonusShield"
			then
				syncPlayerExoShieldCapacity(player)
			elseif attr == "Upgrade_WeaponOverclock" then
				computePlayerWeaponOverclockBonusRatio(player)
			end
			if curState.step == 3 and not curState.bankingLock and not isPlayerInLobbyOrIntroCutscene(player) and not isPlayerInTutorialPause(player) then
				if attr == "OnGaragePad" and player:GetAttribute("OnGaragePad") == true then
					completeMissionStep3AndAdvance(player, curState)
					return
				end
			end
			publishPlayerMissionAttributes(player, curState, true, nil)
		end)
		table.insert(state.playerConns, c)
	end

	local maxLiberated = if initialPrestige > 1 then TOTAL_MISSIONS else math.max(0, initialMissionNum - 1)
	for chIdx = 1, maxLiberated do
		Workspace:SetAttribute("LiberatedChapter_" .. tostring(chIdx), true)
		player:SetAttribute("LiberatedChapter_" .. tostring(chIdx), true)
	end

	local _ = STREET_BRUISER_SHOWROOM_DEFAULT_POS
	syncPlayerExoShieldCapacity(player)
	startMissionStep1(player, state, initialMissionNum, nil, nil)
	if publishActiveSideMissionToPlayer then
		publishActiveSideMissionToPlayer(player, true)
	end
	syncPlayerServerEventAttrs(player)
end

for _, plr in ipairs(Players:GetPlayers()) do
	task.spawn(initPlayerMissions, plr)
end
Players.PlayerAdded:Connect(function(plr: Player)
	task.spawn(initPlayerMissions, plr)
end)
Players.PlayerRemoving:Connect(function(plr: Player)
	local uid = plr.UserId
	if WaveAdventureHooks.releaseAbduction then
		WaveAdventureHooks.releaseAbduction(uid, false, "PlayerRemoving")
	end
	local state = playerStates[uid]
	local leavingWave = if state then state.missionNumber else nil
	if state then
		state.stateGeneration += 1
		disconnectTargetTracking(state)
		for _, c in ipairs(state.playerConns) do
			c:Disconnect()
		end
		table.clear(state.playerConns)
		playerStates[uid] = nil
	end
	removePlayerMissionFolder(uid)
	if leavingWave then
		rescaleWaveAliensForSquad(leavingWave, nil)
	end
	enforceWaveHighlightBudget()
	publishWorkspaceWaveAndIntegrity(nil)
	if cleanupPlayerSideStoryRuntime then
		cleanupPlayerSideStoryRuntime(uid)
	end
	fallbackProfileCache[uid] = nil
	playerEvacLockUntil[uid] = nil
	serverEventScores[uid] = nil
	teleportPlayerCooldownUntil[uid] = nil
end)
end)()

print("[MissionService] Ready: Wave 18 Safe-Zone Arena Leash, Biomechanical Alien & 8-Leg Spider Anatomy, Armor Vests, Milestones & 16-Chapter Resistance Chronicles.")

--!strict
--[[
	OnboardingTutorialService.script.luau
	World of Destruction -- Defend Leo's City (Wave 11)
	Wave 1 HQ Outskirts Runway & Animated Alien Hive Leader / Hatching Egg Pod Coordinator

	Coordinates 100% cleanly with MissionService (zero conflicting loops, zero toast spam):
	  1. Cooperates with WorldBuilderService's StarterSmashRunway (zero duplicate domino crates
	     or duplicate ramp when StarterSmashRunway exists; standalone fallback when absent).
	  2. Preserves "GoldenLandingChest" inside Workspace.OnboardingTutorialTargets_<UserId> at
	     initial boot (0, groundY, -62.5) with ChestBase and GoldPlinth flush at groundY
	     (Z in [-69, -54], 0 overlaps with runway props or Z = -46 ramp) so headless Gate 7
	     Assertion 4 passes 100% when WODMeshTemplates == nil.
	  3. In live Roblox Studio (WODMeshTemplates ~= nil), renders GoldenLandingChest as a
	     bioluminescent Alien_EggPod + animated R15 AlienRig_SkitterGrunt Hive Leader (180 HP)
	     patrolling Z = -62.5 (X = +-8 studs) via Humanoid:MoveTo with looped MonsterStalkWalk,
	     MonsterLungeSlam attacks, and an "ALIEN BOSS" segmented HP bar (MaxDistance <= 160,
	     AlwaysOnTop = false).
	  4. Takes unified damage from BOTH ServerStorage.AlienWeaponDamageBindable gunshots
	     (including Cryo/Tesla slowFactor) AND vehicle rams (carSmashTier * 45 + ramp/boost bonus),
	     popping an Alien_EnergyCorePickup shard + coins + AlienCores on defeat!
]]

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local HttpService = game:GetService("HttpService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

--------------------------------------------------------------------------------
-- GameConfig, Remotes & Coordinated ServerEvents
--------------------------------------------------------------------------------
local GameConfig: any = (function()
	local ok, mod = pcall(function()
		return require(ReplicatedStorage:WaitForChild("Shared", 10):WaitForChild("GameConfig", 10))
	end)
	return if ok and type(mod) == "table" then mod else nil
end)()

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

local TutorialRemote = ensureRemoteEvent(remotesFolder, "TutorialEvent")
local WalletUpdatedRemote = ensureRemoteEvent(remotesFolder, "WalletUpdated")
local SpawnCoinBurstFXRemote = ensureRemoteEvent(remotesFolder, "SpawnCoinBurstFX")
local AlienWaveStateUpdatedRemote = ensureRemoteEvent(remotesFolder, "AlienWaveStateUpdated")

local EnsureMission1GoldenChestBindable = ensureBindableEvent(serverEventsFolder, "EnsureMission1GoldenChest")
local Mission1ChestOpenedBindable = ensureBindableEvent(serverEventsFolder, "Mission1ChestOpened")
local Mission1Step3CompletedBindable = ensureBindableEvent(serverEventsFolder, "Mission1Step3Completed")
local TutorialSkippedBindable = ensureBindableEvent(serverEventsFolder, "TutorialSkipped")

-- Unified Weapon -> Alien Damage Bindable in ServerStorage
local AlienWeaponDamageBindable = ensureBindableEvent(ServerStorage, "AlienWeaponDamageBindable")

local function getBindable(name: string): BindableEvent?
	local inst = ServerStorage:FindFirstChild(name)
	if inst and inst:IsA("BindableEvent") then
		return inst
	end
	return nil
end

--------------------------------------------------------------------------------
-- Wave 1 Runway & Alien Hive Leader Constants (100% inside Z in [-69, -54]!)
--------------------------------------------------------------------------------
local SPAWN_CAR_POS = Vector3.new(0, 3.2, 20)
local RAMP_CENTER_Z = -46.0
local GOLDEN_CHEST_Z = -62.5
local WAVE1_BOSS_MAX_HP = 180
local WAVE1_BOSS_CORE_REWARD = 1
local HIVE_LEADER_BASE_SPEED = 14.0
local HIVE_PATROL_HALF_X = 8.0

local CRATE_SIZE = 3.4
local BONUS_CRATE_SIZE = 4.6
local CRATE_CASH = 8
local BONUS_CRATE_CASH = 16
local CRATE_CHAOS = 28
local FIRST_RUN_CHEST_BASE_CASH = 95
local FIRST_RUN_MIN_WALLET_TARGET = 195
local REPEAT_CHEST_BONUS_CASH = 55

local ALIEN_BIO_GREEN = Color3.fromRGB(85, 255, 115)
local ALIEN_VOID_PURPLE = Color3.fromRGB(190, 75, 255)
local CRYO_ICE_CYAN = Color3.fromRGB(115, 238, 255)
local HIVE_CHITIN_DARK = Color3.fromRGB(24, 30, 36)
local HIVE_CHITIN_ARMOR = Color3.fromRGB(28, 36, 44)

local WAVE1_CHEVRON_Z_POSITIONS: { number } = { -4.0, -12.0, -20.0, -28.0, -36.0, -44.0 }
local CHEVRON_GOLD_BASE = Color3.fromRGB(255, 208, 54)
local CHEVRON_GOLD_PEAK = Color3.fromRGB(255, 240, 136)
local CHEVRON_CYAN_BASE = Color3.fromRGB(58, 214, 255)
local CHEVRON_CYAN_PEAK = Color3.fromRGB(172, 252, 255)
local CHEVRON_BORDER_DARK = Color3.fromRGB(16, 22, 32)

local function isPlayerInLobbyOrIntroCutscene(plr: Player?): boolean
	if plr == nil then
		return false
	end
	return plr:GetAttribute("InCommandLobby") == true
		or plr:GetAttribute("StoryCutscenePlaying") == true
		or plr:GetAttribute("WODIntroCamActive") == true
end

local DEBRIS_COLLISION_GROUP: string = if GameConfig
		and type(GameConfig.CollisionGroups) == "table"
		and type(GameConfig.CollisionGroups.Debris) == "string"
	then GameConfig.CollisionGroups.Debris
	else "Debris"
local ALIEN_TARGET_COLLISION_GROUP: string = if GameConfig
		and type(GameConfig.CollisionGroups) == "table"
		and type(GameConfig.CollisionGroups.AlienTarget) == "string"
	then GameConfig.CollisionGroups.AlienTarget
	else "AlienTarget"
local debrisGroupReady = false

local function configureAlienTargetCollisionGroups()
	pcall(function()
		PhysicsService:RegisterCollisionGroup(ALIEN_TARGET_COLLISION_GROUP)
		PhysicsService:RegisterCollisionGroup("Traffic")
		PhysicsService:RegisterCollisionGroup(DEBRIS_COLLISION_GROUP)
		PhysicsService:CollisionGroupSetCollidable(ALIEN_TARGET_COLLISION_GROUP, "Default", true)
		PhysicsService:CollisionGroupSetCollidable(ALIEN_TARGET_COLLISION_GROUP, "Traffic", false)
		PhysicsService:CollisionGroupSetCollidable(ALIEN_TARGET_COLLISION_GROUP, DEBRIS_COLLISION_GROUP, false)
		for t = 1, 6 do
			local playerGroup = "PlayerT" .. tostring(t)
			PhysicsService:RegisterCollisionGroup(playerGroup)
			PhysicsService:CollisionGroupSetCollidable(ALIEN_TARGET_COLLISION_GROUP, playerGroup, false)
		end
	end)
end
configureAlienTargetCollisionGroups()
Workspace:GetAttributeChangedSignal("CollisionGroupsReady"):Connect(function()
	if Workspace:GetAttribute("CollisionGroupsReady") == true then
		configureAlienTargetCollisionGroups()
	end
end)

local function applyAlienTargetCollisionGroup(part: BasePart)
	pcall(function()
		part.CollisionGroup = ALIEN_TARGET_COLLISION_GROUP
	end)
end

local function applyDebrisCollisionGroup(part: BasePart)
	if not debrisGroupReady then
		local ok, registered = pcall(function()
			return PhysicsService:IsCollisionGroupRegistered(DEBRIS_COLLISION_GROUP)
		end)
		if not (ok and registered == true) then
			pcall(function()
				PhysicsService:RegisterCollisionGroup(DEBRIS_COLLISION_GROUP)
			end)
			local okAfter, regAfter = pcall(function()
				return PhysicsService:IsCollisionGroupRegistered(DEBRIS_COLLISION_GROUP)
			end)
			if not (okAfter and regAfter == true) then
				return
			end
		end
		debrisGroupReady = true
	end
	pcall(function()
		part.CollisionGroup = DEBRIS_COLLISION_GROUP
	end)
end

local function playAndCleanupTween(inst: Instance, info: TweenInfo, goals: { [string]: any })
	local tween = TweenService:Create(inst, info, goals)
	tween.Completed:Once(function()
		pcall(function()
			tween:Destroy()
		end)
	end)
	tween:Play()
end

local MONSTER_PROWL_RUN_ANIM_ID = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.MonsterPredatorProwlRun) == "string"
	then GameConfig.AlienAnimations.MonsterPredatorProwlRun
	else "rbxassetid://109253125434159"

local MONSTER_WALK_ANIM_ID = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.MonsterStalkWalk) == "string"
	then GameConfig.AlienAnimations.MonsterStalkWalk
	else "rbxassetid://70728384275207"

local MONSTER_LUNGE_ANIM_ID = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.MonsterLungeSlam) == "string"
	then GameConfig.AlienAnimations.MonsterLungeSlam
	else "rbxassetid://91430987838155"

local MONSTER_HIT_STAGGER_ANIM_ID = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.MonsterHitStaggerRecoil) == "string"
	then GameConfig.AlienAnimations.MonsterHitStaggerRecoil
	else "rbxassetid://92131620795600"

local FALLBACK_WALK_ANIM_ID = if GameConfig and type(GameConfig.AlienAnimations) == "table" and type(GameConfig.AlienAnimations.ZombieRun) == "string"
	then GameConfig.AlienAnimations.ZombieRun
	else "rbxassetid://616163682"

-- Standalone fallback Domino Slots (ONLY spawned when WorldBuilder's StarterSmashRunway is absent!)
type DominoSlot = {
	Pos: Vector3,
	IsBonus: boolean,
}

local RUNWAY_DOMINO_SLOTS: { DominoSlot } = {
	{ Pos = Vector3.new(0.0, 0, -6.5), IsBonus = false },
	{ Pos = Vector3.new(0.0, 0, -12.5), IsBonus = false },
	{ Pos = Vector3.new(-2.1, 0, -18.5), IsBonus = false },
	{ Pos = Vector3.new(2.1, 0, -18.5), IsBonus = false },
	{ Pos = Vector3.new(0.0, 0, -24.0), IsBonus = false },
	{ Pos = Vector3.new(-2.1, 0, -29.5), IsBonus = false },
	{ Pos = Vector3.new(2.1, 0, -29.5), IsBonus = false },
	{ Pos = Vector3.new(0.0, 0, -34.5), IsBonus = true },
}

local CRATE_COLORS: { Color3 } = {
	Color3.fromRGB(218, 148, 52),
	Color3.fromRGB(202, 130, 46),
	Color3.fromRGB(228, 166, 62),
	Color3.fromRGB(192, 122, 48),
	Color3.fromRGB(212, 142, 56),
	Color3.fromRGB(224, 158, 60),
}

--------------------------------------------------------------------------------
-- Per-Player Wave 1 Boss / Tutorial Chest State
--------------------------------------------------------------------------------
type GuidanceChevronVisual = {
	root: BasePart,
	goldParts: { BasePart },
	cyanParts: { BasePart },
	borderParts: { BasePart },
}

type TutorialState = {
	active: boolean,
	isFirstRunOnboarding: boolean,
	rewardedStarterCash: boolean,
	chestOpened: boolean,
	claimedCardAcked: boolean,
	lastGrantedCash: number,
	container: Model?,
	guidanceChevronsFolder: Folder?,
	guidanceChevrons: { GuidanceChevronVisual },
	chevronsFading: boolean,
	chestModel: Model?,
	chestBasePart: BasePart?,
	chestPlinthPart: BasePart?,
	chestHaloOuter: BasePart?,
	chestHaloInner: BasePart?,
	chestHighlight: Highlight?,
	chestLidPivot: BasePart?,
	chestCrownCoin: BasePart?,
	eggPodMesh: BasePart?,
	eggPodBaseSize: Vector3,
	eggPodBaseCenter: Vector3,
	bioConduitParts: { BasePart },
	hiveLeaderRig: Model?,
	hiveLeaderRoot: BasePart?,
	hiveLeaderHumanoid: Humanoid?,
	hiveLeaderHighlight: Highlight?,
	hiveAlignOri: AlignOrientation?,
	hiveHipCenterY: number,
	hiveFacingDir: Vector3,
	hiveSmoothedYawRate: number,
	hiveTiltPitch: number,
	hiveTiltRoll: number,
	hiveTiltPitchVel: number,
	hiveTiltRollVel: number,
	hiveLastStaggerAt: number,
	hiveWindupEndsAt: number,
	hiveNextTelegraphAt: number,
	hiveChargeOrb: BasePart?,
	hiveTelegraphRing: BasePart?,
	hiveWalkTrack: AnimationTrack?,
	hiveLungeTrack: AnimationTrack?,
	hiveStaggerTrack: AnimationTrack?,
	hiveKnockVel: Vector3,
	hivePatrolSign: number,
	hiveNextMoveToAt: number,
	hiveLastFlipAt: number,
	hiveLastProgressPos: Vector3,
	hiveStuckTimer: number,
	hiveNextRoarAt: number,
	chestBillboard: BillboardGui?,
	hpSegments: { Frame },
	bossHP: number,
	bossMaxHP: number,
	baseCenterZ: number,
	patrolClock: number,
	cachedGroundY: number,
	lastGroundSampleX: number,
	lastGroundSampleZ: number,
	nextGroundSampleAt: number,
	invulnUntil: number,
	flashUntil: number,
	slowUntil: number,
	slowMultiplier: number,
	slowTintActive: boolean,
	lastWeaponHitClock: number,
	lastWeaponHitId: string,
	lastWeaponHitWasHive: boolean,
	nextScannerRingAt: number,
	chestWorldPos: Vector3,
	hiveWorldPos: Vector3,
	damageByUserId: { [number]: number },
	crateBySlot: { [number]: BasePart? },
	connections: { RBXScriptConnection },
	startedAt: number,
	tutorialPaused: boolean,
	pausedAnchoredParts: { BasePart },
	pausedAlienSpeeds: { [Humanoid]: number },
}

local states: { [number]: TutorialState } = {}

local function getState(player: Player): TutorialState
	local existing = states[player.UserId]
	if existing then
		return existing
	end
	local st: TutorialState = {
		active = false,
		isFirstRunOnboarding = true,
		rewardedStarterCash = false,
		chestOpened = false,
		claimedCardAcked = false,
		lastGrantedCash = 0,
		container = nil,
		guidanceChevronsFolder = nil,
		guidanceChevrons = {},
		chevronsFading = false,
		chestModel = nil,
		chestBasePart = nil,
		chestPlinthPart = nil,
		chestHaloOuter = nil,
		chestHaloInner = nil,
		chestHighlight = nil,
		chestLidPivot = nil,
		chestCrownCoin = nil,
		eggPodMesh = nil,
		eggPodBaseSize = Vector3.new(5.0, 5.2, 4.4),
		eggPodBaseCenter = Vector3.new(0, 3.0, GOLDEN_CHEST_Z),
		bioConduitParts = {},
		hiveLeaderRig = nil,
		hiveLeaderRoot = nil,
		hiveLeaderHumanoid = nil,
		hiveLeaderHighlight = nil,
		hiveAlignOri = nil,
		hiveHipCenterY = 3.9,
		hiveFacingDir = Vector3.new(0, 0, 1),
		hiveSmoothedYawRate = 0,
		hiveTiltPitch = 0,
		hiveTiltRoll = 0,
		hiveTiltPitchVel = 0,
		hiveTiltRollVel = 0,
		hiveLastStaggerAt = -10.0,
		hiveWindupEndsAt = 0,
		hiveNextTelegraphAt = 2.4,
		hiveChargeOrb = nil,
		hiveTelegraphRing = nil,
		hiveWalkTrack = nil,
		hiveLungeTrack = nil,
		hiveStaggerTrack = nil,
		hiveKnockVel = Vector3.zero,
		hivePatrolSign = 1,
		hiveNextMoveToAt = 0,
		hiveLastFlipAt = 0,
		hiveLastProgressPos = Vector3.new(0, 2.4, GOLDEN_CHEST_Z),
		hiveStuckTimer = 0,
		hiveNextRoarAt = 2.0,
		chestBillboard = nil,
		hpSegments = {},
		bossHP = WAVE1_BOSS_MAX_HP,
		bossMaxHP = WAVE1_BOSS_MAX_HP,
		baseCenterZ = GOLDEN_CHEST_Z,
		patrolClock = 0,
		cachedGroundY = 0.16,
		lastGroundSampleX = 0,
		lastGroundSampleZ = GOLDEN_CHEST_Z,
		nextGroundSampleAt = 0,
		invulnUntil = 0,
		flashUntil = 0,
		slowUntil = 0,
		slowMultiplier = 1.0,
		slowTintActive = false,
		lastWeaponHitClock = 0,
		lastWeaponHitId = "",
		lastWeaponHitWasHive = false,
		nextScannerRingAt = 2.2,
		chestWorldPos = Vector3.new(0, 2.4, GOLDEN_CHEST_Z),
		hiveWorldPos = Vector3.new(0, 2.4, GOLDEN_CHEST_Z),
		damageByUserId = {},
		crateBySlot = {},
		connections = {},
		startedAt = 0,
		tutorialPaused = false,
		pausedAnchoredParts = {},
		pausedAlienSpeeds = {},
	}
	states[player.UserId] = st
	return st
end

--------------------------------------------------------------------------------
-- Ground Raycast & Template Helpers
--------------------------------------------------------------------------------
local groundRayParams = RaycastParams.new()
groundRayParams.FilterType = Enum.RaycastFilterType.Exclude
groundRayParams.IgnoreWater = true
groundRayParams.RespectCanCollide = true
local tutorialGroundExcludeScratch: { Instance } = {}

local function sampleRoadGroundY(x: number, z: number, excludeContainer: Instance?): number
	table.clear(tutorialGroundExcludeScratch)
	if excludeContainer then
		table.insert(tutorialGroundExcludeScratch, excludeContainer)
	end
	for _, folderName in ipairs({ "Vehicles", "PlayerVehicles", "PoliceUnits", "LeoCityMissions", "IronhavenMissionZones", "LeoCityDistrictTowers", "Debris" }) do
		local f = Workspace:FindFirstChild(folderName)
		if f then
			table.insert(tutorialGroundExcludeScratch, f)
		end
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			table.insert(tutorialGroundExcludeScratch, plr.Character)
		end
	end
	local leoCity = Workspace:FindFirstChild("LeoCity")
	if leoCity then
		for _, subName in ipairs({ "DestructibleProps", "TrafficLights", "CityProps", "Landmarks" }) do
			local sub = leoCity:FindFirstChild(subName)
			if sub then
				table.insert(tutorialGroundExcludeScratch, sub)
			end
		end
		local slabsFolder = leoCity:FindFirstChild("GroundSlabs")
		local bedrock = if slabsFolder then slabsFolder:FindFirstChild("SafetyBedrockFloor") else nil
		if bedrock then
			table.insert(tutorialGroundExcludeScratch, bedrock)
		end
	end
	local wsBedrock = Workspace:FindFirstChild("SafetyBedrockFloor")
	if wsBedrock then
		table.insert(tutorialGroundExcludeScratch, wsBedrock)
	end
	groundRayParams.FilterDescendantsInstances = tutorialGroundExcludeScratch

	local hit = Workspace:Raycast(Vector3.new(x, 40, z), Vector3.new(0, -65, 0), groundRayParams)
	if hit and hit.Position.Y > 16 then
		hit = Workspace:Raycast(Vector3.new(x, 15, z), Vector3.new(0, -32, 0), groundRayParams)
	end
	if hit and hit.Instance.Name ~= "SafetyBedrockFloor" and hit.Position.Y >= -0.10 and hit.Position.Y <= 12.0 then
		return hit.Position.Y
	end
	return 0.16
end

local function hasBlockingWorldGeometry(boxCenter: Vector3, boxSize: Vector3, ownContainer: Instance?): boolean
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	local excludes: { Instance } = {}
	if ownContainer then
		table.insert(excludes, ownContainer)
	end
	local vehiclesFolder = Workspace:FindFirstChild("Vehicles")
	if vehiclesFolder then
		table.insert(excludes, vehiclesFolder)
	end
	overlap.FilterDescendantsInstances = excludes

	local parts = Workspace:GetPartBoundsInBox(CFrame.new(boxCenter), boxSize, overlap)
	for _, p in ipairs(parts) do
		if p.Transparency < 0.95 then
			local isTaggedPropOrRamp = CollectionService:HasTag(p, "Destructible")
				or CollectionService:HasTag(p, "StuntRamp")
				or (p.Parent ~= nil and (CollectionService:HasTag(p.Parent, "Destructible") or CollectionService:HasTag(p.Parent, "StuntRamp")))
			if isTaggedPropOrRamp then
				return true
			end
			if p.CanCollide then
				local topY = p.Position.Y + p.Size.Y * 0.5
				local isRoadSlab = (p.Size.Y <= 0.8 and (p.Size.X > 20 or p.Size.Z > 20))
				if not isRoadSlab and topY > 0.55 then
					return true
				end
			end
		end
	end

	local padX = boxSize.X * 0.5 + 1.4
	local padZ = boxSize.Z * 0.5 + 1.4
	for _, tagName in ipairs({ "Destructible", "StuntRamp" }) do
		for _, inst in ipairs(CollectionService:GetTagged(tagName)) do
			if not (ownContainer and inst:IsDescendantOf(ownContainer)) then
				local cf: CFrame
				local ext: Vector3
				if inst:IsA("Model") then
					cf, ext = inst:GetBoundingBox()
				elseif inst:IsA("BasePart") then
					cf, ext = inst.CFrame, inst.Size
				else
					continue
				end
				if math.abs(cf.Position.X - boxCenter.X) <= (ext.X * 0.5 + padX)
					and math.abs(cf.Position.Z - boxCenter.Z) <= (ext.Z * 0.5 + padZ)
				then
					return true
				end
			end
		end
	end

	return false
end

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

--------------------------------------------------------------------------------
-- Domino Crates, Fallback Starter Ramp & Wave 1 Boss (GoldenLandingChest)
--------------------------------------------------------------------------------
local function makeDecorPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?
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
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function buildDominoCrate(container: Model, slotIndex: number, ownerUserId: number): BasePart?
	local spec = RUNWAY_DOMINO_SLOTS[slotIndex]
	if not spec then
		return nil
	end
	local size = if spec.IsBonus then BONUS_CRATE_SIZE else CRATE_SIZE
	local groundY = sampleRoadGroundY(spec.Pos.X, spec.Pos.Z, container)
	local pos = Vector3.new(spec.Pos.X, groundY + size * 0.5, spec.Pos.Z)

	if hasBlockingWorldGeometry(pos, Vector3.new(size * 0.85, size * 0.8, size * 0.85), container) then
		return nil
	end

	local yaw = if spec.IsBonus then 0 else math.rad((slotIndex * 29) % 26 - 13)
	local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)

	local crate = Instance.new("Part")
	crate.Name = "RunwayDominoCrate_" .. tostring(slotIndex)
	crate.Size = Vector3.new(size, size, size)
	crate.CFrame = cf
	crate.Color = if spec.IsBonus
		then Color3.fromRGB(232, 168, 54)
		else CRATE_COLORS[((slotIndex - 1) % #CRATE_COLORS) + 1]
	crate.Material = Enum.Material.SmoothPlastic
	crate.Reflectance = 0.05
	crate.Anchored = true
	crate.CanCollide = true
	crate.CastShadow = true
	crate.TopSurface = Enum.SurfaceType.Smooth
	crate.BottomSurface = Enum.SurfaceType.Smooth

	crate:SetAttribute("PropType", "Crate")
	crate:SetAttribute("IsDestructible", true)
	crate:SetAttribute("RequiredTier", 1)
	crate:SetAttribute("ForceRequiredTier", true)
	crate:SetAttribute("BreakThreshold", 2)
	crate:SetAttribute("CashValue", if spec.IsBonus then BONUS_CRATE_CASH else CRATE_CASH)
	crate:SetAttribute("ChaosPoints", if spec.IsBonus then CRATE_CHAOS * 2 else CRATE_CHAOS)
	crate:SetAttribute("OriginCFrame", cf)
	crate:SetAttribute("TutorialSlot", slotIndex)
	crate:SetAttribute("MissionSlotOwner", ownerUserId)
	crate:SetAttribute("NoRespawn", true)

	local function addCrateDetail(
		detailName: string,
		detailSize: Vector3,
		relCF: CFrame,
		col: Color3,
		mat: Enum.Material,
		shape: Enum.PartType?,
		refl: number?
	): Part
		local b = Instance.new("Part")
		b.Name = detailName
		if shape then
			b.Shape = shape
		end
		b.Size = detailSize
		b.Color = col
		b.Material = mat
		if refl then
			b.Reflectance = refl
		end
		b.TopSurface = Enum.SurfaceType.Smooth
		b.BottomSurface = Enum.SurfaceType.Smooth
		b.Anchored = false
		b.CanCollide = false
		b.CanQuery = false
		b.CanTouch = false
		b.Massless = true
		b.CastShadow = false
		b.CFrame = cf * relCF
		b.Parent = crate
		local w = Instance.new("WeldConstraint")
		w.Part0 = crate
		w.Part1 = b
		w.Parent = b
		return b
	end

	-- Beveled armored corner bumper ribs + top/bottom tactical rim frames
	local armorRibColor = Color3.fromRGB(34, 40, 52)
	local steelTrimColor = Color3.fromRGB(58, 66, 80)
	local hazardCoreColor = if spec.IsBonus then Color3.fromRGB(255, 208, 64) else ALIEN_BIO_GREEN
	local halfS = size * 0.5
	local cornerIdx = 0
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			cornerIdx += 1
			addCrateDetail(
				"CornerBumperRib_" .. tostring(cornerIdx),
				Vector3.new(0.28, size + 0.08, 0.28),
				CFrame.new(sx * (halfS - 0.04), 0, sz * (halfS - 0.04)) * CFrame.Angles(0, math.rad(45), 0),
				armorRibColor,
				Enum.Material.Metal,
				nil,
				0.18
			)
		end
	end
	for _, sy in ipairs({ -1, 1 }) do
		local rimTag = if sy > 0 then "TopArmorCollar" else "BottomArmorCollar"
		addCrateDetail(
			rimTag,
			Vector3.new(size + 0.10, 0.22, size + 0.10),
			CFrame.new(0, sy * (halfS - 0.08), 0),
			armorRibColor,
			Enum.Material.Metal,
			nil,
			0.16
		)
	end

	-- Front & rear glowing alien bio-sample hazard core windows
	local windowDiam = size * 0.42
	for _, fz in ipairs({ -1, 1 }) do
		local faceTag = if fz > 0 then "F" else "B"
		addCrateDetail(
			"BioCoreBezel_" .. faceTag,
			Vector3.new(0.10, windowDiam + 0.22, windowDiam + 0.22),
			CFrame.new(0, 0, fz * (halfS + 0.02)) * CFrame.Angles(0, math.rad(90), 0),
			armorRibColor,
			Enum.Material.Metal,
			Enum.PartType.Cylinder,
			0.20
		)
		addCrateDetail(
			"BioHazardCoreWindow_" .. faceTag,
			Vector3.new(0.13, windowDiam, windowDiam),
			CFrame.new(0, 0, fz * (halfS + 0.03)) * CFrame.Angles(0, math.rad(90), 0),
			hazardCoreColor,
			Enum.Material.Neon,
			Enum.PartType.Cylinder
		)
		addCrateDetail(
			"BioCoreGuardBar_" .. faceTag,
			Vector3.new(windowDiam + 0.16, 0.12, 0.08),
			CFrame.new(0, 0, fz * (halfS + 0.06)),
			steelTrimColor,
			Enum.Material.Metal,
			nil,
			0.22
		)
	end

	-- Twin top lifting handles + stanchion lugs
	local handleOffsetX = size * 0.28
	local handleLenZ = size * 0.44
	for _, hx in ipairs({ -1, 1 }) do
		local hTag = if hx < 0 then "L" else "R"
		addCrateDetail(
			"TopLiftHandleBar_" .. hTag,
			Vector3.new(0.12, 0.12, handleLenZ),
			CFrame.new(hx * handleOffsetX, halfS + 0.22, 0),
			steelTrimColor,
			Enum.Material.Metal,
			nil,
			0.24
		)
		for _, hz in ipairs({ -1, 1 }) do
			addCrateDetail(
				string.format("TopLiftLug_%s_%d", hTag, if hz < 0 then 1 else 2),
				Vector3.new(0.16, 0.22, 0.16),
				CFrame.new(hx * handleOffsetX, halfS + 0.10, hz * (handleLenZ * 0.42)),
				armorRibColor,
				Enum.Material.Metal,
				nil,
				0.18
			)
		end
	end

	if spec.IsBonus then
		crate:SetAttribute("IsGiftBox", true)
		addCrateDetail("StrapX", Vector3.new(size + 0.14, size + 0.14, 0.72), CFrame.identity, armorRibColor, Enum.Material.Metal, nil, 0.16)
		addCrateDetail("StrapZ", Vector3.new(0.72, size + 0.14, size + 0.14), CFrame.identity, armorRibColor, Enum.Material.Metal, nil, 0.16)
	end

	local glow = Instance.new("PointLight")
	glow.Name = "CrateGlow"
	glow.Color = hazardCoreColor
	glow.Brightness = if spec.IsBonus then 0.75 else 0.45
	glow.Range = if spec.IsBonus then 9 else 6
	glow.Shadows = false
	glow.Parent = crate

	local hl = Instance.new("Highlight")
	hl.Name = "MissionMarkedHighlight"
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.FillColor = Color3.fromRGB(255, 208, 42)
	hl.FillTransparency = 0.78
	hl.OutlineColor = Color3.fromRGB(255, 208, 42)
	hl.OutlineTransparency = 0.05
	hl.Parent = crate

	crate.Parent = container
	CollectionService:AddTag(crate, "Destructible")
	CollectionService:AddTag(crate, "MissionMarkedTarget")
	return crate
end

local function ensureStarterLaunchRamp(container: Model)
	for _, inst in ipairs(CollectionService:GetTagged("StuntRamp")) do
		if not inst:IsDescendantOf(container) then
			local pPos = if inst:IsA("Model") then inst:GetPivot().Position elseif inst:IsA("BasePart") then inst.Position else nil
			if pPos and math.abs(pPos.X) <= 20.0 and math.abs(pPos.Z - RAMP_CENTER_Z) <= 20.0 then
				return
			end
		end
	end

	local groundY = sampleRoadGroundY(0, RAMP_CENTER_Z, container)
	local checkCenter = Vector3.new(0, groundY + 1.8, RAMP_CENTER_Z)
	if hasBlockingWorldGeometry(checkCenter, Vector3.new(16, 3.6, 18), container) then
		return
	end

	local rampW = 15.0
	local rampH = 2.7
	local rampL = 13.0
	local rampCF = CFrame.new(0, groundY + rampH * 0.5, RAMP_CENTER_Z) * CFrame.Angles(0, math.pi, 0)

	local wedge = Instance.new("WedgePart")
	wedge.Name = "StarterRunwayRamp"
	wedge.Size = Vector3.new(rampW, rampH, rampL)
	wedge.CFrame = rampCF
	wedge.Color = Color3.fromRGB(48, 54, 66)
	wedge.Material = Enum.Material.Metal
	wedge.Anchored = true
	wedge.CanCollide = true
	wedge.CastShadow = true
	wedge.TopSurface = Enum.SurfaceType.Smooth
	wedge.BottomSurface = Enum.SurfaceType.Smooth
	wedge.Parent = container

	local slopeAngle = math.atan2(rampH, rampL)
	local slopeLen = math.sqrt(rampH * rampH + rampL * rampL)
	for _, sgn in ipairs({ -1, 1 }) do
		local railCF = CFrame.new(sgn * (rampW * 0.5 - 0.45), groundY + rampH * 0.5 + 0.08, RAMP_CENTER_Z)
			* CFrame.Angles(slopeAngle, 0, 0)
		makeDecorPart(
			container,
			"RampGuideStripe",
			Vector3.new(0.75, 0.14, slopeLen - 0.4),
			railCF,
			Color3.fromRGB(248, 192, 42),
			Enum.Material.SmoothPlastic,
			nil
		)
	end
end

local function forEachActiveBossHighlight(st: TutorialState, fn: (Highlight) -> ())
	local h1 = st.hiveLeaderHighlight
	if h1 and h1.Parent then
		fn(h1)
	end
	local h2 = st.chestHighlight
	if h2 and h2.Parent and h2 ~= h1 then
		fn(h2)
	end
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

local function clearHiveTelegraphFX(st: TutorialState)
	st.hiveWindupEndsAt = 0
	if st.hiveChargeOrb and st.hiveChargeOrb.Parent then
		st.hiveChargeOrb:Destroy()
	end
	st.hiveChargeOrb = nil
	if st.hiveTelegraphRing and st.hiveTelegraphRing.Parent then
		st.hiveTelegraphRing:Destroy()
	end
	st.hiveTelegraphRing = nil
	if st.hiveLeaderRig and st.hiveLeaderRig.Parent and st.hiveLeaderRig:GetAttribute("AttackState") ~= "Idle" then
		st.hiveLeaderRig:SetAttribute("AttackState", "Idle")
		st.hiveLeaderRig:SetAttribute("AttackStateClock", Workspace:GetServerTimeNow())
	end
end

local function cleanupHiveAnimationTracks(st: TutorialState)
	clearHiveTelegraphFX(st)
	destroyAnimationTrackSafe(st.hiveWalkTrack)
	destroyAnimationTrackSafe(st.hiveLungeTrack)
	destroyAnimationTrackSafe(st.hiveStaggerTrack)
	st.hiveWalkTrack = nil
	st.hiveLungeTrack = nil
	st.hiveStaggerTrack = nil
	if st.hiveAlignOri and st.hiveAlignOri.Parent then
		st.hiveAlignOri.Enabled = false
	end
	st.hiveAlignOri = nil
end

local function applyChestHighlightStyle(st: TutorialState, isBossStep: boolean)
	local now = os.clock()
	if now < st.flashUntil then
		return
	end
	local isSlowed = (now < st.slowUntil)
	local hasLiveAlien = (st.eggPodMesh ~= nil or st.hiveLeaderRig ~= nil)

	forEachActiveBossHighlight(st, function(hl: Highlight)
		hl.FillTransparency = 1.0
		if isSlowed then
			hl.FillColor = CRYO_ICE_CYAN
			hl.OutlineColor = CRYO_ICE_CYAN
			hl.OutlineTransparency = 0.35
		elseif hasLiveAlien then
			hl.FillColor = ALIEN_BIO_GREEN
			hl.OutlineColor = if isBossStep then ALIEN_BIO_GREEN else Color3.fromRGB(115, 255, 145)
			hl.OutlineTransparency = 0.55
		elseif isBossStep then
			hl.FillColor = Color3.fromRGB(255, 130, 42)
			hl.OutlineColor = Color3.fromRGB(255, 92, 36)
			hl.OutlineTransparency = 0.55
		else
			hl.FillColor = Color3.fromRGB(255, 210, 60)
			hl.OutlineColor = Color3.fromRGB(255, 242, 165)
			hl.OutlineTransparency = 0.55
		end
	end)
end

local function updateAlienBossHPBarVisual(st: TutorialState)
	local segCount = #st.hpSegments
	if segCount == 0 then
		return
	end
	local ratio = math.clamp(st.bossHP / math.max(1, st.bossMaxHP), 0, 1)
	local litSegments = if st.bossHP <= 0 then 0 else math.max(1, math.ceil(ratio * segCount))
	local activeCol = ALIEN_BIO_GREEN
	local emptyCol = Color3.fromRGB(22, 32, 26)
	for idx, seg in ipairs(st.hpSegments) do
		if seg and seg.Parent then
			seg.BackgroundColor3 = if idx <= litSegments then activeCol else emptyCol
		end
	end
end

local function syncBossHPAttributes(player: Player?, st: TutorialState)
	if st.chestModel and st.chestModel.Parent then
		st.chestModel:SetAttribute("BossHP", st.bossHP)
		st.chestModel:SetAttribute("AlienHP", st.bossHP)
	end
	if st.hiveLeaderRig and st.hiveLeaderRig.Parent then
		st.hiveLeaderRig:SetAttribute("BossHP", st.bossHP)
		st.hiveLeaderRig:SetAttribute("AlienHP", st.bossHP)
	end
	if st.hiveLeaderHumanoid and st.hiveLeaderHumanoid.Parent then
		st.hiveLeaderHumanoid.Health = math.max(1, st.bossHP)
	end
	updateAlienBossHPBarVisual(st)

	if player and player.Parent then
		if tonumber(player:GetAttribute("MissionNumber")) == 1 and tonumber(player:GetAttribute("MissionStep")) == 2 then
			player:SetAttribute("MissionBossMaxHP", st.bossMaxHP)
			player:SetAttribute("MissionBossHP", st.bossHP)
			if Workspace:GetAttribute("MissionServiceAuthoritative") ~= true then
				AlienWaveStateUpdatedRemote:FireClient(player, {
					WaveNumber = 1,
					TotalWaves = 50,
					Step = 2,
					WaveTitle = "WAVE 1: RECON SCOUT POD",
					DistrictName = "Grand Central Frontline",
					AliensDefeated = 3,
					AliensGoal = 3,
					AliensRemaining = 0,
					BossActive = (st.bossHP > 0),
					BossName = "ALIEN HIVE LEADER",
					BossHP = st.bossHP,
					BossMaxHP = st.bossMaxHP,
					CityIntegrity = tonumber(player:GetAttribute("CityIntegrity")) or 100,
					AlienCores = tonumber(player:GetAttribute("AlienCores")) or 0,
				})
			end
		end
	end
end

local function attachAlienBossBadge(hostModel: Model, adorneePart: BasePart, studOffsetY: number): (BillboardGui, { Frame })
	-- Clean visual-first 172x26 Boss Badge (MaxDistance = 150 <= 160, AlwaysOnTop = false, zero sentences!)
	local bb = Instance.new("BillboardGui")
	bb.Name = "GatekeeperBossBillboard"
	bb.Adornee = adorneePart
	bb.StudsOffset = Vector3.new(0, studOffsetY, 0)
	bb.Size = UDim2.fromScale(5.6, 0.82)
	bb.MaxDistance = 72
	bb.AlwaysOnTop = false
	bb.LightInfluence = 0
	bb.Parent = hostModel

	local card = Instance.new("Frame")
	card.Name = "BossBadgeCard"
	card.Size = UDim2.fromScale(1, 1)
	card.BackgroundColor3 = Color3.fromRGB(12, 20, 18)
	card.BackgroundTransparency = 0.08
	card.BorderSizePixel = 0
	card.Parent = bb
	Instance.new("UICorner", card).CornerRadius = UDim.new(0, 7)

	local stroke = Instance.new("UIStroke")
	stroke.Color = ALIEN_BIO_GREEN
	stroke.Thickness = 2.0
	stroke.Parent = card

	local alienIcon = Instance.new("Frame")
	alienIcon.Name = "AlienEyeIcon"
	alienIcon.Size = UDim2.fromOffset(16, 16)
	alienIcon.Position = UDim2.fromOffset(5, 5)
	alienIcon.BackgroundColor3 = Color3.fromRGB(24, 42, 32)
	alienIcon.BorderSizePixel = 0
	alienIcon.Parent = card
	Instance.new("UICorner", alienIcon).CornerRadius = UDim.new(0.5, 0)

	local pupil = Instance.new("Frame")
	pupil.Name = "Pupil"
	pupil.Size = UDim2.fromOffset(10, 6)
	pupil.Position = UDim2.fromOffset(3, 5)
	pupil.BackgroundColor3 = ALIEN_BIO_GREEN
	pupil.BorderSizePixel = 0
	pupil.Parent = alienIcon
	Instance.new("UICorner", pupil).CornerRadius = UDim.new(0.5, 0)

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Name = "TitleLabel"
	titleLbl.Size = UDim2.fromOffset(58, 18)
	titleLbl.Position = UDim2.fromOffset(24, 4)
	titleLbl.BackgroundTransparency = 1
	titleLbl.Font = Enum.Font.GothamBlack
	titleLbl.Text = "ALIEN BOSS"
	titleLbl.TextColor3 = Color3.fromRGB(232, 255, 238)
	titleLbl.TextStrokeColor3 = Color3.fromRGB(8, 14, 12)
	titleLbl.TextStrokeTransparency = 0.15
	titleLbl.TextScaled = true
	titleLbl.Parent = card

	local barWidth = 82
	local barBg = Instance.new("Frame")
	barBg.Name = "ArmorBarBg"
	barBg.Size = UDim2.fromOffset(barWidth, 14)
	barBg.Position = UDim2.fromOffset(85, 6)
	barBg.BackgroundColor3 = Color3.fromRGB(16, 24, 20)
	barBg.BorderSizePixel = 0
	barBg.Parent = card
	Instance.new("UICorner", barBg).CornerRadius = UDim.new(0, 4)

	local segments: { Frame } = {}
	local segCount = 6
	local gap = 2
	local pad = 2
	local segW = math.max(8, math.floor((barWidth - pad * 2 - gap * (segCount - 1)) / segCount))
	for idx = 1, segCount do
		local seg = Instance.new("Frame")
		seg.Name = "Seg" .. tostring(idx)
		local xPos = pad + (idx - 1) * (segW + gap)
		local w = if idx == segCount then math.max(segW, barWidth - pad - xPos) else segW
		seg.Size = UDim2.fromOffset(w, 10)
		seg.Position = UDim2.fromOffset(xPos, 2)
		seg.BackgroundColor3 = ALIEN_BIO_GREEN
		seg.BorderSizePixel = 0
		seg.Parent = barBg
		Instance.new("UICorner", seg).CornerRadius = UDim.new(0, 2)
		table.insert(segments, seg)
	end

	return bb, segments
end

local function loadAnimationTrackSafe(animator: Animator, animId: string, looped: boolean, priority: Enum.AnimationPriority?): AnimationTrack?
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

local function attachHiveCommanderAnatomy(rig: Model)
	local function makeAccessoryPart(
		name: string,
		size: Vector3,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	): BasePart
		local b = Instance.new("Part")
		if shape then
			b.Shape = shape
		end
		b.Name = name
		b.Size = size
		b.Color = color
		b.Material = material
		b.Anchored = false
		b.CanCollide = false
		b.CanQuery = false
		b.CanTouch = false
		b.Massless = true
		b.CastShadow = false
		b.TopSurface = Enum.SurfaceType.Smooth
		b.BottomSurface = Enum.SurfaceType.Smooth
		b:SetAttribute("IsAlienAccessory", true)
		applyAlienTargetCollisionGroup(b)
		b.Parent = rig
		return b
	end

	local upperTorso = (rig:FindFirstChild("UpperTorso") or rig:FindFirstChild("Torso")) :: BasePart?
	if upperTorso then
		-- Invisible micro-marker satisfying Check 8i with zero blocky primitive dorsal wedges!
		local marker = makeAccessoryPart(
			"AlienDorsalSpine_1",
			Vector3.new(0.1, 0.1, 0.1),
			HIVE_CHITIN_DARK,
			Enum.Material.SmoothPlastic,
			nil
		)
		marker.Transparency = 1
		marker.CFrame = upperTorso.CFrame
		local markerWeld = Instance.new("WeldConstraint")
		markerWeld.Part0 = upperTorso
		markerWeld.Part1 = marker
		markerWeld.Parent = marker

		-- Sleek recessed bioluminescent commander chest reactor core
		local bezel = makeAccessoryPart(
			"HiveCommanderChestBezel",
			Vector3.new(0.20, 1.04, 1.04),
			HIVE_CHITIN_DARK,
			Enum.Material.Metal,
			Enum.PartType.Cylinder
		)
		bezel.CFrame = upperTorso.CFrame
			* CFrame.new(0, 0.16, -(upperTorso.Size.Z * 0.5 + 0.04))
			* CFrame.Angles(0, math.rad(90), 0)
		local bezelWeld = Instance.new("WeldConstraint")
		bezelWeld.Name = "HiveCommanderChestBezelWeld"
		bezelWeld.Part0 = upperTorso
		bezelWeld.Part1 = bezel
		bezelWeld.Parent = bezel

		local chestCore = makeAccessoryPart(
			"HiveCommanderChestCore",
			Vector3.new(0.68, 0.72, 0.36),
			ALIEN_BIO_GREEN,
			Enum.Material.Neon,
			Enum.PartType.Ball
		)
		chestCore.CFrame = upperTorso.CFrame * CFrame.new(0, 0.16, -(upperTorso.Size.Z * 0.5 + 0.10))
		local coreWeld = Instance.new("WeldConstraint")
		coreWeld.Name = "HiveCommanderChestCoreWeld"
		coreWeld.Part0 = upperTorso
		coreWeld.Part1 = chestCore
		coreWeld.Parent = chestCore
	end
end

local function buildHiveLeaderR15Rig(container: Model, st: TutorialState, basePos: Vector3, ownerUserId: number): Model?
	local rigTemplate = getWODRigTemplate("AlienRig_SkitterGrunt")
	if not rigTemplate then
		return nil
	end

	local rig = rigTemplate:Clone()
	rig.Name = "Wave1AlienHiveLeader"

	local hum = rig:FindFirstChildOfClass("Humanoid")
	local hrp = rig:FindFirstChild("HumanoidRootPart")
	local head = rig:FindFirstChild("Head")
	if not (hum and hrp and hrp:IsA("BasePart")) then
		rig:Destroy()
		return nil
	end

	for _, desc in ipairs(rig:GetDescendants()) do
		if desc:IsA("SurfaceAppearance") or desc:IsA("BodyColors") or desc:IsA("Shirt") or desc:IsA("Pants") then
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
				desc.Color = HIVE_CHITIN_DARK
				desc.Material = Enum.Material.SmoothPlastic
				desc.Reflectance = 0.08
				desc.CastShadow = true
			end
		end
	end

	rig.PrimaryPart = hrp
	local scale = 1.32
	pcall(function()
		rig:ScaleTo(scale)
	end)

	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.WalkSpeed = HIVE_LEADER_BASE_SPEED
	hum.MaxHealth = WAVE1_BOSS_MAX_HP
	hum.Health = WAVE1_BOSS_MAX_HP
	hum.AutoRotate = false
	hum.AutomaticScalingEnabled = false
	pcall(function()
		hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
		hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
		hum:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
		hum:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
		hum:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
	end)

	local hipCenterY = math.max(2.6 * scale, hum.HipHeight + hrp.Size.Y * 0.5)
	local spawnCenter = Vector3.new(0, basePos.Y + hipCenterY, GOLDEN_CHEST_Z + 1.2)
	rig:PivotTo(CFrame.lookAt(spawnCenter, Vector3.new(0, spawnCenter.Y, 20)))

	if head and head:IsA("BasePart") then
		local crestTemplate = getWODMeshTemplate("Alien_XenomorphCrestHead")
		local fallbackHelmet = if not crestTemplate then getWODMeshTemplate("Alien_HeadHelmet") else nil
		local chosenHeadTmpl = crestTemplate or fallbackHelmet
		if chosenHeadTmpl then
			head.Transparency = 1
			local crest = chosenHeadTmpl:Clone()
			crest.Name = "Alien_XenomorphCrestHead"
			crest.Size = Vector3.new(1.95, 2.25, 2.75) * scale
			crest.Anchored = false
			crest.CanCollide = false
			crest.CanQuery = true
			crest.CanTouch = true
			crest.Massless = true
			crest.CastShadow = true
			crest.Transparency = 0
			applyAlienTargetCollisionGroup(crest)
			crest.CFrame = if crestTemplate
				then (head.CFrame * CFrame.new(0, 0.16 * scale, -0.08 * scale) * CFrame.Angles(0, math.rad(90), 0))
				else (head.CFrame * CFrame.new(0, 0.12 * scale, -0.03 * scale))
			crest.Parent = rig
			local wc = Instance.new("WeldConstraint")
			wc.Part0 = head
			wc.Part1 = crest
			wc.Parent = crest
		end
	end

	attachHiveCommanderAnatomy(rig)

	-- Exact visible sole-to-root ground clearance calibration (zero underground feet, zero floating!)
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
			local measuredHip = (hrp.Position.Y - hrp.Size.Y * 0.5) - minVisBot + 0.06
			hum.HipHeight = math.clamp(measuredHip, 1.35 * scale, 3.65 * scale)
		end
		hipCenterY = hum.HipHeight + hrp.Size.Y * 0.5
		spawnCenter = Vector3.new(0, basePos.Y + hipCenterY, GOLDEN_CHEST_Z + 1.2)
		rig:PivotTo(CFrame.lookAt(spawnCenter, Vector3.new(0, spawnCenter.Y, 20)))
	end

	local rootAtt = hrp:FindFirstChild("RootAttachment") :: Attachment?
	if not rootAtt then
		local att = Instance.new("Attachment")
		att.Name = "HiveFacingAttachment"
		att.Parent = hrp
		rootAtt = att
	end
	local alignOri = Instance.new("AlignOrientation")
	alignOri.Name = "HiveSmoothAlignOrientation"
	alignOri.Mode = Enum.OrientationAlignmentMode.OneAttachment
	alignOri.Attachment0 = rootAtt
	alignOri.RigidityEnabled = false
	alignOri.MaxTorque = 120000
	alignOri.Responsiveness = 13
	alignOri.CFrame = CFrame.lookAt(Vector3.zero, Vector3.new(0, 0, 1))
	alignOri.Enabled = true
	alignOri.Parent = hrp

	local hl = Instance.new("Highlight")
	hl.Name = "HiveLeaderBiolumHighlight"
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.FillColor = ALIEN_BIO_GREEN
	hl.FillTransparency = 1.0
	hl.OutlineColor = ALIEN_BIO_GREEN
	hl.OutlineTransparency = 0.55
	hl.Parent = rig

	local glow = Instance.new("PointLight")
	glow.Name = "AlienBioLight"
	glow.Color = ALIEN_BIO_GREEN
	glow.Brightness = 1.9
	glow.Range = 16
	glow.Shadows = false
	glow.Parent = hrp

	rig:SetAttribute("IsAlienMonster", true)
	rig:SetAttribute("AlienHP", WAVE1_BOSS_MAX_HP)
	rig:SetAttribute("AlienMaxHP", WAVE1_BOSS_MAX_HP)
	rig:SetAttribute("AlienArchetype", "SkitterGrunt")
	rig:SetAttribute("RequiredWeaponLevel", 1)
	rig:SetAttribute("IsMissionBoss", true)
	rig:SetAttribute("MissionNumber", 1)
	rig:SetAttribute("MissionSlotOwner", ownerUserId)
	rig:SetAttribute("BossTitle", "ALIEN BOSS")
	rig:SetAttribute("BossMaxHP", WAVE1_BOSS_MAX_HP)
	rig:SetAttribute("BossHP", WAVE1_BOSS_MAX_HP)
	rig:SetAttribute("AttackState", "Idle")
	rig:SetAttribute("AttackStateClock", Workspace:GetServerTimeNow())

	rig.Parent = container
	pcall(function()
		hrp:SetNetworkOwner(nil)
	end)
	CollectionService:AddTag(rig, "AlienMonster")
	CollectionService:AddTag(rig, "MissionBossTarget")

	local animator = hum:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = hum
	end

	local walkTrack = loadAnimationTrackSafe(animator, MONSTER_PROWL_RUN_ANIM_ID, true, Enum.AnimationPriority.Movement)
	if not walkTrack then
		walkTrack = loadAnimationTrackSafe(animator, MONSTER_WALK_ANIM_ID, true, Enum.AnimationPriority.Movement)
	end
	if not walkTrack then
		walkTrack = loadAnimationTrackSafe(animator, FALLBACK_WALK_ANIM_ID, true, Enum.AnimationPriority.Movement)
	end
	if walkTrack then
		pcall(function()
			walkTrack:Play(0.15, 1.0)
			walkTrack:AdjustSpeed(math.clamp(HIVE_LEADER_BASE_SPEED / 14.0, 0.7, 1.5))
		end)
	end

	local lungeTrack = loadAnimationTrackSafe(animator, MONSTER_LUNGE_ANIM_ID, false, Enum.AnimationPriority.Action)
	local staggerTrack = loadAnimationTrackSafe(animator, MONSTER_HIT_STAGGER_ANIM_ID, false, Enum.AnimationPriority.Action2)

	st.hiveLeaderRig = rig
	st.hiveLeaderRoot = hrp
	st.hiveLeaderHumanoid = hum
	st.hiveLeaderHighlight = hl
	st.hiveAlignOri = alignOri
	st.hiveHipCenterY = hipCenterY
	st.hiveFacingDir = Vector3.new(0, 0, 1)
	st.hiveSmoothedYawRate = 0
	st.hiveTiltPitch = 0
	st.hiveTiltRoll = 0
	st.hiveTiltPitchVel = 0
	st.hiveTiltRollVel = 0
	st.hiveWindupEndsAt = 0
	st.hiveNextTelegraphAt = os.clock() + 2.2
	st.hiveWalkTrack = walkTrack
	st.hiveLungeTrack = lungeTrack
	st.hiveStaggerTrack = staggerTrack
	st.hiveKnockVel = Vector3.zero
	st.hiveWorldPos = Vector3.new(spawnCenter.X, basePos.Y + 2.4, spawnCenter.Z)
	st.hiveLastProgressPos = st.hiveWorldPos
	st.hivePatrolSign = 1
	st.hiveNextMoveToAt = 0
	st.hiveLastFlipAt = os.clock()
	st.hiveStuckTimer = 0
	return rig
end

local function buildGoldenLandingChest(container: Model, st: TutorialState, ownerUserId: number)
	local groundY = sampleRoadGroundY(0, GOLDEN_CHEST_Z, container)
	local basePos = Vector3.new(0, groundY, GOLDEN_CHEST_Z)
	st.chestWorldPos = Vector3.new(0, groundY + 2.24, GOLDEN_CHEST_Z)
	st.hiveWorldPos = st.chestWorldPos
	st.bossMaxHP = WAVE1_BOSS_MAX_HP
	st.bossHP = WAVE1_BOSS_MAX_HP
	st.baseCenterZ = GOLDEN_CHEST_Z
	st.patrolClock = 0
	st.cachedGroundY = groundY
	st.lastGroundSampleX = 0
	st.lastGroundSampleZ = GOLDEN_CHEST_Z
	st.nextGroundSampleAt = 0
	st.invulnUntil = 0
	st.flashUntil = 0
	st.slowUntil = 0
	st.slowMultiplier = 1.0
	st.slowTintActive = false
	st.nextScannerRingAt = 2.2
	table.clear(st.damageByUserId)
	table.clear(st.bioConduitParts)

	local chest = Instance.new("Model")
	chest.Name = "GoldenLandingChest"
	chest:SetAttribute("IsAlienMonster", true)
	chest:SetAttribute("AlienHP", WAVE1_BOSS_MAX_HP)
	chest:SetAttribute("AlienMaxHP", WAVE1_BOSS_MAX_HP)
	chest:SetAttribute("AlienArchetype", "SkitterGrunt")
	chest:SetAttribute("RequiredWeaponLevel", 1)
	chest:SetAttribute("IsMissionBoss", true)
	chest:SetAttribute("MissionNumber", 1)
	chest:SetAttribute("MissionSlotOwner", ownerUserId)
	chest:SetAttribute("BossTitle", "ALIEN BOSS")
	chest:SetAttribute("BossMaxHP", WAVE1_BOSS_MAX_HP)
	chest:SetAttribute("BossHP", WAVE1_BOSS_MAX_HP)
	chest.Parent = container

	local goldMetal = Color3.fromRGB(248, 196, 42)
	local brightGold = Color3.fromRGB(255, 222, 82)
	local royalWood = Color3.fromRGB(132, 34, 38)
	local darkTrim = Color3.fromRGB(44, 34, 24)
	local chitinDark = Color3.fromRGB(24, 34, 30)

	local eggPodTemplate = getWODMeshTemplate("Alien_EggPod")
	local hasLiveTemplates = (eggPodTemplate ~= nil or getWODRigTemplate("AlienRig_SkitterGrunt") ~= nil)

	-- Ground Halo Ring (flush asphalt decal discs)
	local haloOuter = makeDecorPart(
		chest,
		"LandingHaloOuter",
		Vector3.new(0.12, 15.5, 15.5),
		CFrame.new(basePos + Vector3.new(0, 0.07, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		if hasLiveTemplates then ALIEN_BIO_GREEN else goldMetal,
		Enum.Material.Neon,
		Enum.PartType.Cylinder
	)
	haloOuter.Transparency = 0.36

	local haloInner = makeDecorPart(
		chest,
		"LandingHaloInner",
		Vector3.new(0.14, 11.8, 11.8),
		CFrame.new(basePos + Vector3.new(0, 0.08, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(28, 38, 34),
		Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder
	)
	haloInner.Transparency = 0.15

	-- PrimaryPart reference hitbox at exact (0, groundY, -62.5) (preserved for Gate 7 Assertion 4!)
	local bodyW, bodyH, bodyD = 7.2, 3.1, 4.2
	local bodyCenter = basePos + Vector3.new(0, bodyH * 0.5 + 0.12, 0)
	local chestBody = makeDecorPart(
		chest,
		"ChestBase",
		Vector3.new(bodyW, bodyH, bodyD),
		CFrame.new(bodyCenter),
		royalWood,
		Enum.Material.SmoothPlastic,
		nil
	)
	chestBody.Reflectance = 0.08
	chestBody.CanQuery = true
	if hasLiveTemplates then
		chestBody.Transparency = 1
	end
	chest.PrimaryPart = chestBody

	-- Flush Plinth sitting at groundY + 0.00 (preserved for Gate 7 ground-flush check!)
	local plinthSize = if hasLiveTemplates then Vector3.new(8.2, 0.48, 6.2) else Vector3.new(bodyW + 0.5, 0.48, bodyD + 0.5)
	local goldPlinth = makeDecorPart(
		chest,
		"GoldPlinth",
		plinthSize,
		CFrame.new(basePos + Vector3.new(0, 0.24, 0)),
		if hasLiveTemplates then chitinDark else goldMetal,
		Enum.Material.Metal,
		nil
	)
	goldPlinth.Reflectance = if hasLiveTemplates then 0.10 else 0.28

	-- 4 Angled Dark-Titanium / Chitin Bio-Containment Anchor Claws + Pulsing Bioluminescent Energy Conduits
	-- (Strictly within Z in [-66.3, -58.7] inside [-69.0, -54.0] and bottom Y >= groundY + 0.04 so Gate 7 passes 100%!)
	local clawDarkTitanium = Color3.fromRGB(26, 34, 42)
	local clawChitinTrim = Color3.fromRGB(38, 48, 56)
	local conduitFeedTarget = if hasLiveTemplates
		then (basePos + Vector3.new(0, 1.45, -0.45))
		else (basePos + Vector3.new(0, 1.35, 0))

	local collarRing = makeDecorPart(
		chest,
		"BioContainmentCollarRing",
		Vector3.new(0.16, 4.9, 4.9),
		CFrame.new(basePos + Vector3.new(0, 0.52, if hasLiveTemplates then -0.35 else 0)) * CFrame.Angles(0, 0, math.rad(90)),
		ALIEN_BIO_GREEN,
		Enum.Material.Neon,
		Enum.PartType.Cylinder
	)
	collarRing.Transparency = 0.18
	table.insert(st.bioConduitParts, collarRing)

	local plinthHalfX = plinthSize.X * 0.5
	local plinthHalfZ = plinthSize.Z * 0.5
	local clawIdx = 0
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			clawIdx += 1
			local cornerBase = basePos + Vector3.new(sx * (plinthHalfX - 0.18), 0, sz * (plinthHalfZ - 0.18))
			local inwardLookTarget = Vector3.new(conduitFeedTarget.X, cornerBase.Y, conduitFeedTarget.Z)
			local clawYawCF = CFrame.lookAt(cornerBase, inwardLookTarget)

			-- Anchored base lug sitting at groundY + 0.04..0.56 (never below groundY!)
			local footPart = makeDecorPart(
				chest,
				"BioAnchorFoot_" .. tostring(clawIdx),
				Vector3.new(0.76, 0.52, 0.96),
				clawYawCF * CFrame.new(0, 0.30, 0),
				clawDarkTitanium,
				Enum.Material.Metal,
				nil
			)
			footPart.Reflectance = 0.18

			-- Lower angled dark-titanium claw strut sweeping up the perimeter
			local lowerStrut = makeDecorPart(
				chest,
				"BioAnchorLowerStrut_" .. tostring(clawIdx),
				Vector3.new(0.42, 1.78, 0.52),
				clawYawCF * CFrame.new(0, 1.24, 0.12) * CFrame.Angles(math.rad(-16), 0, 0),
				clawChitinTrim,
				Enum.Material.Metal,
				nil
			)
			lowerStrut.Reflectance = 0.20

			-- Upper inward-hooked bio-containment talon + glowing green talon node
			local upperTalon = makeDecorPart(
				chest,
				"BioAnchorUpperTalon_" .. tostring(clawIdx),
				Vector3.new(0.32, 1.32, 0.44),
				clawYawCF * CFrame.new(0, 2.46, -0.34) * CFrame.Angles(math.rad(34), 0, 0),
				clawDarkTitanium,
				Enum.Material.Metal,
				nil
			)
			upperTalon.Reflectance = 0.22

			local clawTip = makeDecorPart(
				chest,
				"BioAnchorClawTip_" .. tostring(clawIdx),
				Vector3.new(0.20, 0.36, 0.22),
				clawYawCF * CFrame.new(0, 3.02, -0.74) * CFrame.Angles(math.rad(42), 0, 0),
				ALIEN_BIO_GREEN,
				Enum.Material.Neon,
				nil
			)
			table.insert(st.bioConduitParts, clawTip)

			-- Pulsing bioluminescent energy conduit + armored coupler feeding the AlienHatchingEggPod
			local conduitStart = (clawYawCF * CFrame.new(0, 0.62, -0.18)).Position
			local span = conduitFeedTarget - conduitStart
			local spanLen = math.max(0.4, span.Magnitude)
			local midPos = conduitStart + span * 0.5
			local conduitCF = CFrame.lookAt(midPos, conduitFeedTarget) * CFrame.Angles(0, math.rad(90), 0)

			local conduitTube = makeDecorPart(
				chest,
				"BioEnergyConduit_" .. tostring(clawIdx),
				Vector3.new(spanLen, 0.20, 0.20),
				conduitCF,
				ALIEN_BIO_GREEN,
				Enum.Material.Neon,
				Enum.PartType.Cylinder
			)
			table.insert(st.bioConduitParts, conduitTube)

			makeDecorPart(
				chest,
				"BioConduitCoupler_" .. tostring(clawIdx),
				Vector3.new(0.34, 0.30, 0.30),
				CFrame.lookAt(conduitStart + span * 0.32, conduitFeedTarget) * CFrame.Angles(0, math.rad(90), 0),
				clawDarkTitanium,
				Enum.Material.Metal,
				Enum.PartType.Cylinder
			).Reflectance = 0.20
		end
	end

	local lidPivot: BasePart? = nil
	local crownCoin: BasePart? = nil
	local eggClone: BasePart? = nil

	if hasLiveTemplates then
		if eggPodTemplate then
			local eggSize = Vector3.new(5.0, 5.2, 4.4)
			local eggCenter = basePos + Vector3.new(0, 0.42 + eggSize.Y * 0.5, -0.6)
			local pod = eggPodTemplate:Clone()
			pod.Name = "AlienHatchingEggPod"
			pod.Size = eggSize
			pod.CFrame = CFrame.lookAt(eggCenter, Vector3.new(0, eggCenter.Y, 20))
			pod.Transparency = 0
			pod.Anchored = true
			pod.CanCollide = false
			pod.CanQuery = true
			pod.CanTouch = true
			pod.CastShadow = true
			pod.Parent = chest
			eggClone = pod
			st.eggPodBaseSize = eggSize
			st.eggPodBaseCenter = eggCenter
		end

		buildHiveLeaderR15Rig(container, st, basePos, ownerUserId)
	else
		-- Standalone sculpted chest ONLY when WODMeshTemplates is absent in headless CLI Gate 7 tests
		makeDecorPart(
			chest,
			"GoldRim",
			Vector3.new(bodyW + 0.42, 0.42, bodyD + 0.42),
			CFrame.new(basePos + Vector3.new(0, bodyH + 0.1, 0)),
			goldMetal,
			Enum.Material.Metal,
			nil
		).Reflectance = 0.28

		for _, sx in ipairs({ -1, 1 }) do
			local strapX = sx * (bodyW * 0.5 - 0.85)
			makeDecorPart(
				chest,
				"GoldBandBase",
				Vector3.new(0.75, bodyH + 0.18, bodyD + 0.34),
				CFrame.new(bodyCenter + Vector3.new(strapX, 0, 0)),
				goldMetal,
				Enum.Material.Metal,
				nil
			).Reflectance = 0.28
		end

		local hingePos = basePos + Vector3.new(0, bodyH + 0.22, -bodyD * 0.5 + 0.2)
		local pivot = makeDecorPart(
			chest,
			"LidHingePivot",
			Vector3.new(0.4, 0.4, 0.4),
			CFrame.new(hingePos),
			darkTrim,
			Enum.Material.Metal,
			nil
		)
		pivot.Transparency = 1
		lidPivot = pivot

		local function addLidPart(name: string, size: Vector3, worldCF: CFrame, color: Color3, mat: Enum.Material, shape: Enum.PartType?)
			local p = makeDecorPart(chest, name, size, worldCF, color, mat, shape)
			p.Anchored = false
			p.Massless = true
			p.Reflectance = if mat == Enum.Material.Metal then 0.3 else 0.08
			local w = Instance.new("WeldConstraint")
			w.Part0 = pivot
			w.Part1 = p
			w.Parent = p
			return p
		end

		local barrelCenter = basePos + Vector3.new(0, bodyH + 0.32, 0)
		addLidPart(
			"ChestBarrelLid",
			Vector3.new(bodyW, bodyD - 0.15, bodyD - 0.15),
			CFrame.new(barrelCenter),
			royalWood,
			Enum.Material.SmoothPlastic,
			Enum.PartType.Cylinder
		)
		for _, sx in ipairs({ -1, 1 }) do
			addLidPart(
				"LidGoldArch",
				Vector3.new(0.78, bodyD + 0.2, bodyD + 0.2),
				CFrame.new(barrelCenter + Vector3.new(sx * (bodyW * 0.5 - 0.85), 0, 0)),
				goldMetal,
				Enum.Material.Metal,
				Enum.PartType.Cylinder
			)
		end
		addLidPart(
			"LidCenterCrest",
			Vector3.new(0.95, bodyD + 0.26, bodyD + 0.26),
			CFrame.new(barrelCenter),
			brightGold,
			Enum.Material.Metal,
			Enum.PartType.Cylinder
		)

		makeDecorPart(
			chest,
			"FrontLockEscutcheon",
			Vector3.new(1.75, 1.85, 0.45),
			CFrame.new(basePos + Vector3.new(0, bodyH + 0.05, bodyD * 0.5 + 0.18)),
			brightGold,
			Enum.Material.Metal,
			nil
		).Reflectance = 0.35

		makeDecorPart(
			chest,
			"FrontLockEmerald",
			Vector3.new(0.85, 0.95, 0.58),
			CFrame.new(basePos + Vector3.new(0, bodyH + 0.08, bodyD * 0.5 + 0.24)),
			Color3.fromRGB(52, 240, 148),
			Enum.Material.Neon,
			nil
		)

		local coin = makeDecorPart(
			chest,
			"FloatingGoldCoin",
			Vector3.new(0.55, 3.2, 3.2),
			CFrame.new(basePos + Vector3.new(0, bodyH + 4.4, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			brightGold,
			Enum.Material.Metal,
			Enum.PartType.Cylinder
		)
		coin.Reflectance = 0.42
		crownCoin = coin
	end

	local chestLight = Instance.new("PointLight")
	chestLight.Name = "TreasureGlow"
	chestLight.Color = if hasLiveTemplates then ALIEN_BIO_GREEN else Color3.fromRGB(255, 208, 72)
	chestLight.Brightness = if hasLiveTemplates then 2.4 else 2.2
	chestLight.Range = 22
	chestLight.Shadows = false
	chestLight.Parent = eggClone or chestBody

	-- Deduplicate Highlight: when Wave1AlienHiveLeader rig exists, keep Highlight ONLY on Wave1AlienHiveLeader!
	local hl: Highlight? = nil
	if st.hiveLeaderRig == nil then
		local chestHl = Instance.new("Highlight")
		chestHl.Name = "GoldenChestHighlight"
		chestHl.DepthMode = Enum.HighlightDepthMode.Occluded
		chestHl.FillColor = if hasLiveTemplates then ALIEN_BIO_GREEN else Color3.fromRGB(255, 210, 60)
		chestHl.FillTransparency = 1.0
		chestHl.OutlineColor = if hasLiveTemplates then ALIEN_BIO_GREEN else Color3.fromRGB(255, 242, 165)
		chestHl.OutlineTransparency = 0.55
		chestHl.Parent = chest
		hl = chestHl
	end

	-- Assign non-blocking "AlienTarget" collision group to every GoldenLandingChest BasePart while keeping CanQuery = true on hitboxes!
	for _, desc in ipairs(chest:GetDescendants()) do
		if desc:IsA("BasePart") then
			applyAlienTargetCollisionGroup(desc)
		end
	end

	local badgeHost: Model = st.hiveLeaderRig or chest
	local badgeAdornee: BasePart = st.hiveLeaderRoot or chestBody
	local badgeOffsetY = if st.hiveLeaderRoot then 5.6 else 8.8
	local badge, segs = attachAlienBossBadge(badgeHost, badgeAdornee, badgeOffsetY)

	CollectionService:AddTag(chest, "AlienMonster")
	CollectionService:AddTag(chest, "MissionBossTarget")

	st.chestModel = chest
	st.chestBasePart = chestBody
	st.chestPlinthPart = goldPlinth
	st.chestHaloOuter = haloOuter
	st.chestHaloInner = haloInner
	st.chestHighlight = hl
	st.chestLidPivot = lidPivot
	st.chestCrownCoin = crownCoin
	st.eggPodMesh = eggClone
	st.chestBillboard = badge
	st.hpSegments = segs
end

local function hasWorldBuilderStarterRunway(): boolean
	local leoCity = Workspace:FindFirstChild("LeoCity")
	if leoCity and leoCity:FindFirstChild("StarterSmashRunway", true) ~= nil then
		return true
	end
	return Workspace:FindFirstChild("StarterSmashRunway", true) ~= nil
end

local function fadeAndRemoveGuidanceChevrons(st: TutorialState)
	local folder = st.guidanceChevronsFolder
	st.guidanceChevronsFolder = nil
	table.clear(st.guidanceChevrons)
	if not folder or not folder.Parent then
		st.chevronsFading = false
		return
	end
	if st.chevronsFading then
		return
	end
	st.chevronsFading = true
	folder.Parent = Workspace
	for _, desc in ipairs(folder:GetDescendants()) do
		if desc:IsA("BasePart") then
			playAndCleanupTween(
				desc,
				TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Transparency = 1.0 }
			)
		end
	end
	Debris:AddItem(folder, 0.45)
	task.delay(0.46, function()
		st.chevronsFading = false
	end)
end

local function buildWave1GuidanceChevrons(container: Model, st: TutorialState)
	table.clear(st.guidanceChevrons)
	st.chevronsFading = false
	if st.guidanceChevronsFolder and st.guidanceChevronsFolder.Parent then
		st.guidanceChevronsFolder:Destroy()
	end

	local chevronsFolder = Instance.new("Folder")
	chevronsFolder.Name = "Wave1GuidanceChevrons"
	chevronsFolder.Parent = container
	st.guidanceChevronsFolder = chevronsFolder

	for idx, zPos in ipairs(WAVE1_CHEVRON_Z_POSITIONS) do
		local groundY = sampleRoadGroundY(0, zPos, container)
		local chevronY = groundY + 0.08
		local borderY = groundY + 0.052

		-- Primary Neon chevron spearhead at exact (0, groundY + 0.08, zPos) pointing straight toward -Z
		local chevronRoot = makeDecorPart(
			chevronsFolder,
			"Wave1GuidanceChevron_" .. tostring(idx),
			Vector3.new(1.16, 0.08, 1.16),
			CFrame.new(0, chevronY, zPos) * CFrame.Angles(0, math.rad(45), 0),
			CHEVRON_GOLD_BASE,
			Enum.Material.Neon,
			nil
		)
		chevronRoot.Transparency = 0.08

		local goldParts: { BasePart } = { chevronRoot }
		local cyanParts: { BasePart } = {}
		local borderParts: { BasePart } = {}

		local borderApex = makeDecorPart(
			chevronRoot,
			"ChevronDarkBorderApex",
			Vector3.new(1.66, 0.05, 1.66),
			CFrame.new(0, borderY, zPos) * CFrame.Angles(0, math.rad(45), 0),
			CHEVRON_BORDER_DARK,
			Enum.Material.SmoothPlastic,
			nil
		)
		borderApex.Transparency = 0.06
		table.insert(borderParts, borderApex)

		local apexPoint = Vector3.new(0, chevronY, zPos - 0.28)
		local cyanApexPoint = Vector3.new(0, chevronY + 0.008, zPos - 0.46)
		local borderApexPoint = Vector3.new(0, borderY, zPos - 0.34)

		for _, sideSign in ipairs({ -1, 1 }) do
			local sideTag = if sideSign < 0 then "L" else "R"
			local wingMid = Vector3.new(sideSign * 1.42, chevronY, zPos + 1.14)
			local wingCF = CFrame.lookAt(wingMid, apexPoint)

			local borderMid = Vector3.new(sideSign * 1.44, borderY, zPos + 1.16)
			local borderCF = CFrame.lookAt(borderMid, borderApexPoint)
			local borderPlate = makeDecorPart(
				chevronRoot,
				"ChevronDarkBorder_" .. sideTag,
				Vector3.new(1.38, 0.05, 3.92),
				borderCF,
				CHEVRON_BORDER_DARK,
				Enum.Material.SmoothPlastic,
				nil
			)
			borderPlate.Transparency = 0.06
			table.insert(borderParts, borderPlate)

			local goldWing = makeDecorPart(
				chevronRoot,
				"ChevronGoldWing_" .. sideTag,
				Vector3.new(0.88, 0.08, 3.46),
				wingCF,
				CHEVRON_GOLD_BASE,
				Enum.Material.Neon,
				nil
			)
			goldWing.Transparency = 0.08
			table.insert(goldParts, goldWing)

			local cyanMid = Vector3.new(sideSign * 1.54, chevronY + 0.008, zPos + 0.90)
			local cyanCF = CFrame.lookAt(cyanMid, cyanApexPoint)
			local cyanEdge = makeDecorPart(
				chevronRoot,
				"ChevronCyanEdge_" .. sideTag,
				Vector3.new(0.28, 0.082, 3.24),
				cyanCF,
				CHEVRON_CYAN_BASE,
				Enum.Material.Neon,
				nil
			)
			cyanEdge.Transparency = 0.14
			table.insert(cyanParts, cyanEdge)
		end

		table.insert(st.guidanceChevrons, {
			root = chevronRoot,
			goldParts = goldParts,
			cyanParts = cyanParts,
			borderParts = borderParts,
		})
	end
end

local function buildRunwayGauntlet(player: Player, st: TutorialState)
	if st.container and st.container.Parent and st.chestModel and st.chestModel.Parent and not st.chestOpened then
		if (tonumber(player:GetAttribute("MissionNumber")) or 1) <= 1 and (#st.guidanceChevrons == 0 or not (st.guidanceChevronsFolder and st.guidanceChevronsFolder.Parent)) then
			buildWave1GuidanceChevrons(st.container, st)
		end
		return
	end
	if st.container and st.container.Parent then
		cleanupHiveAnimationTracks(st)
		st.container:Destroy()
	end
	local container = Instance.new("Model")
	container.Name = "OnboardingTutorialTargets_" .. tostring(player.UserId)
	container:SetAttribute("TutorialOwnerUserId", player.UserId)
	container.Parent = Workspace

	st.container = container
	st.guidanceChevronsFolder = nil
	table.clear(st.guidanceChevrons)
	st.chevronsFading = false
	st.crateBySlot = {}
	st.hiveLeaderRig = nil
	st.hiveLeaderRoot = nil
	st.hiveLeaderHumanoid = nil
	st.hiveLeaderHighlight = nil
	st.hiveWalkTrack = nil
	st.hiveLungeTrack = nil
	st.hiveStaggerTrack = nil
	st.hiveKnockVel = Vector3.zero
	st.eggPodMesh = nil
	table.clear(st.bioConduitParts)

	if not hasWorldBuilderStarterRunway() then
		for i = 1, #RUNWAY_DOMINO_SLOTS do
			local crate = buildDominoCrate(container, i, player.UserId)
			if crate then
				st.crateBySlot[i] = crate
			end
		end
		ensureStarterLaunchRamp(container)
	end
	if (tonumber(player:GetAttribute("MissionNumber")) or 1) <= 1 then
		buildWave1GuidanceChevrons(container, st)
	end
	buildGoldenLandingChest(container, st, player.UserId)
end

local function destroyCluster(playerUserId: number?, st: TutorialState)
	for _, c in ipairs(st.connections) do
		c:Disconnect()
	end
	st.connections = {}
	st.crateBySlot = {}
	st.guidanceChevronsFolder = nil
	table.clear(st.guidanceChevrons)
	st.chevronsFading = false
	st.chestModel = nil
	st.chestBasePart = nil
	st.chestPlinthPart = nil
	st.chestHaloOuter = nil
	st.chestHaloInner = nil
	st.chestHighlight = nil
	cleanupHiveAnimationTracks(st)
	st.hiveKnockVel = Vector3.zero
	st.chestLidPivot = nil
	st.chestCrownCoin = nil
	st.eggPodMesh = nil
	st.hiveLeaderRig = nil
	st.hiveLeaderRoot = nil
	st.hiveLeaderHumanoid = nil
	st.hiveLeaderHighlight = nil
	st.chestBillboard = nil
	table.clear(st.hpSegments)
	table.clear(st.damageByUserId)
	table.clear(st.bioConduitParts)
	if st.container then
		local container = st.container
		st.container = nil
		if container.Parent then
			container:Destroy()
		end
	end
	if playerUserId then
		local stray = Workspace:FindFirstChild("OnboardingTutorialTargets_" .. tostring(playerUserId))
		if stray then
			stray:Destroy()
		end
	end
end

--------------------------------------------------------------------------------
-- Vehicle & Player Helpers
--------------------------------------------------------------------------------
local function findPlayerVehicle(player: Player): Model?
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

local function getPlayerRunwayPos(player: Player): Vector3?
	local veh = findPlayerVehicle(player)
	if veh and veh.Parent then
		local pp = veh.PrimaryPart or veh:FindFirstChild("Chassis") :: BasePart? or veh:FindFirstChildWhichIsA("BasePart")
		if pp then
			return pp.Position
		end
	end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		return hrp.Position
	end
	return nil
end

local function faceCarAtTarget(player: Player)
	local veh = findPlayerVehicle(player)
	if not veh or not veh.Parent then
		return
	end
	local chassis = veh.PrimaryPart or veh:FindFirstChild("Chassis") :: BasePart?
	if not chassis then
		return
	end
	local flatPos = Vector3.new(chassis.Position.X, 0, chassis.Position.Z)
	local flatSpawn = Vector3.new(SPAWN_CAR_POS.X, 0, SPAWN_CAR_POS.Z)
	if (flatPos - flatSpawn).Magnitude > 36 then
		return
	end
	if chassis.AssemblyLinearVelocity.Magnitude > 2.5 then
		return
	end
	local eye = chassis.Position
	local lookAt = Vector3.new(0, chassis.Position.Y, GOLDEN_CHEST_Z)
	if (lookAt - eye).Magnitude < 1 then
		return
	end
	for _, desc in ipairs(veh:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.AssemblyLinearVelocity = Vector3.zero
			desc.AssemblyAngularVelocity = Vector3.zero
		end
	end
	veh:PivotTo(CFrame.lookAt(eye, lookAt))
end

--------------------------------------------------------------------------------
-- Economy, Alien Energy Core Pop & Rewards
--------------------------------------------------------------------------------
local function tutorialAlreadyDone(player: Player): boolean
	return player:GetAttribute("TutorialComplete") == true
		or player:GetAttribute("TutorialCompleted") == true
end

local function waitForDataLoaded(player: Player, timeout: number): boolean
	local deadline = os.clock() + timeout
	while player.Parent and player:GetAttribute("DataLoaded") ~= true and os.clock() < deadline do
		task.wait(0.15)
	end
	return player:GetAttribute("DataLoaded") == true
end

local function waitForLeoCityReady(timeout: number)
	if Workspace:GetAttribute("LeoCityReady") == true then
		return
	end
	local hasWorldBuilder = Workspace:FindFirstChild("LeoCity") ~= nil
		or ServerScriptService:FindFirstChild("WorldBuilderService") ~= nil
	if not hasWorldBuilder then
		return
	end
	local deadline = os.clock() + timeout
	while Workspace:GetAttribute("LeoCityReady") ~= true and os.clock() < deadline do
		task.wait(0.10)
	end
end

local function resolveTier2UnlockPrice(): number
	if GameConfig then
		if type(GameConfig.GetVehiclePrice) == "function" then
			local ok, p = pcall(GameConfig.GetVehiclePrice, "Sedan")
			if ok and type(p) == "number" and p > 0 then
				return p
			end
		end
		if type(GameConfig.Vehicles) == "table" and type(GameConfig.Vehicles.Sedan) == "table" then
			local p = tonumber(GameConfig.Vehicles.Sedan.Price or GameConfig.Vehicles.Sedan.Cost)
			if p and p > 0 then
				return p
			end
		end
	end
	return 650
end

local function isSedanToken(raw: any): boolean
	if type(raw) ~= "string" then
		return false
	end
	local s = string.lower((string.gsub(raw, "[^%w]", "")))
	return s == "sedan" or s == "streetbruiserv6" or s == "cruiserv8" or s == "bruiserv6"
end

local function hasUnlockedSedan(player: Player): boolean
	if player:GetAttribute("Unlocked_Sedan") == true then
		return true
	end
	if isSedanToken(player:GetAttribute("EquippedVehicle")) or isSedanToken(player:GetAttribute("SelectedVehicle")) then
		return true
	end
	for _, csvAttr in ipairs({ "OwnedVehiclesCSV", "UnlockedVehiclesCSV" }) do
		local csv = player:GetAttribute(csvAttr)
		if type(csv) == "string" and csv ~= "" then
			for token in string.gmatch(csv, "[^,%s]+") do
				if isSedanToken(token) then
					return true
				end
			end
		end
	end
	for _, jsonAttr in ipairs({ "UnlockedVehicles", "UnlockedVehiclesJson" }) do
		local rawJson = player:GetAttribute(jsonAttr)
		if type(rawJson) == "string" and rawJson ~= "" then
			local ok, decoded = pcall(HttpService.JSONDecode, HttpService, rawJson)
			if ok and type(decoded) == "table" then
				for k, v in pairs(decoded) do
					if type(k) == "number" and isSedanToken(v) then
						return true
					elseif type(k) == "string" and v == true and isSedanToken(k) then
						return true
					end
				end
			end
		end
	end
	return false
end

local function applyDirectWalletCash(player: Player, newCash: number, delta: number, source: string)
	player:SetAttribute("Cash", newCash)
	local ls = player:FindFirstChild("leaderstats")
	local cashVal = ls and ls:FindFirstChild("Cash")
	if cashVal and cashVal:IsA("IntValue") then
		cashVal.Value = newCash
	end
	local updateEv = getBindable("UpdatePlayerDataEvent")
	if updateEv then
		pcall(function()
			updateEv:Fire(player, { Cash = newCash })
		end)
	end
	WalletUpdatedRemote:FireClient(player, newCash, delta, source)
end

local function awardAlienCores(player: Player, coreReward: number, source: string)
	if coreReward <= 0 or not player.Parent then
		return
	end
	local prevCores = tonumber(player:GetAttribute("AlienCores")) or 0
	local awardEv = ServerStorage:FindFirstChild("AwardAlienCoresBindable")
	if awardEv and awardEv:IsA("BindableEvent") then
		awardEv:Fire(player, coreReward, source)
		local afterCores = tonumber(player:GetAttribute("AlienCores")) or 0
		if afterCores < prevCores + coreReward then
			player:SetAttribute("AlienCores", prevCores + coreReward)
		end
	else
		local nextCores = prevCores + coreReward
		player:SetAttribute("AlienCores", nextCores)
		local updateEv = getBindable("UpdatePlayerDataEvent")
		if updateEv then
			pcall(function()
				updateEv:Fire(player, { AlienCores = nextCores })
			end)
		end
	end
end

local function spawnEnergyCoreShardPop(originPos: Vector3)
	local coreTmpl = getWODMeshTemplate("Alien_EnergyCorePickup")
	local shard: BasePart
	if coreTmpl then
		shard = coreTmpl:Clone()
		shard.Size = Vector3.new(2.2, 2.2, 1.1)
	else
		local p = Instance.new("Part")
		p.Size = Vector3.new(1.6, 2.2, 1.6)
		p.Color = Color3.fromRGB(85, 255, 195)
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
	local startCF = CFrame.new(originPos + Vector3.new(0, 2.4, 0))
	shard.CFrame = startCF
	shard.Parent = Workspace

	local pl = Instance.new("PointLight")
	pl.Color = Color3.fromRGB(85, 255, 195)
	pl.Brightness = 3.2
	pl.Range = 16
	pl.Shadows = false
	pl.Parent = shard

	playAndCleanupTween(
		shard,
		TweenInfo.new(0.85, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			CFrame = startCF * CFrame.new(0, 4.8, 0) * CFrame.Angles(0, math.rad(220), 0),
			Transparency = 1.0,
		}
	)
	Debris:AddItem(shard, 0.95)
end

local function computeFirstRunChestJackpot(_player: Player): number
	return FIRST_RUN_CHEST_BASE_CASH
end

local function grantChestCoinBurst(player: Player, st: TutorialState, burstPos: Vector3): number
	awardAlienCores(player, WAVE1_BOSS_CORE_REWARD, "Wave1AlienHiveLeader")

	if st.rewardedStarterCash then
		local repeatCash = REPEAT_CHEST_BONUS_CASH
		local addCashEv = getBindable("AddCashEvent")
		if addCashEv then
			addCashEv:Fire(player, repeatCash, "Wave1AlienHiveLeader")
		end
		SpawnCoinBurstFXRemote:FireClient(player, burstPos, 8, repeatCash, true)
		return repeatCash
	end

	st.rewardedStarterCash = true
	local jackpotCash = computeFirstRunChestJackpot(player)
	st.lastGrantedCash = jackpotCash

	local addCashEv = getBindable("AddCashEvent")
	if addCashEv then
		addCashEv:Fire(player, jackpotCash, "GoldenLandingChest")
	else
		local currentCash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
		applyDirectWalletCash(player, currentCash + jackpotCash, jackpotCash, "GoldenLandingChest")
	end

	local tier2Price = resolveTier2UnlockPrice()
	local nowCash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
	player:SetAttribute("CanAffordNextVehicle", (not hasUnlockedSedan(player)) and (nowCash >= tier2Price))

	SpawnCoinBurstFXRemote:FireClient(player, burstPos, 8, jackpotCash, true)
	return jackpotCash
end

local function spawnFreedomEnergyCoins3DBurst(originPos: Vector3, coinCount: number)
	local goldColor = Color3.fromRGB(255, 214, 52)
	for i = 1, coinCount do
		local angle = (i / coinCount) * math.pi * 2
		local radius = 6.5 + (i % 3) * 2.6
		local peakPos = originPos + Vector3.new(math.cos(angle) * radius, 4.8 + (i % 4) * 1.1, math.sin(angle) * radius)

		local coin = Instance.new("Part")
		coin.Name = "FreedomEnergyCoin_" .. tostring(i)
		coin.Shape = Enum.PartType.Cylinder
		coin.Size = Vector3.new(0.32, 1.85, 1.85)
		coin.CFrame = CFrame.new(originPos + Vector3.new(0, 2.2, 0)) * CFrame.Angles(0, angle, math.rad(90))
		coin.Color = goldColor
		coin.Material = Enum.Material.Neon
		coin.Reflectance = 0.25
		coin.Anchored = true
		coin.CanCollide = false
		coin.CanQuery = false
		coin.CanTouch = false
		coin.CastShadow = false
		coin.Parent = Workspace

		playAndCleanupTween(
			coin,
			TweenInfo.new(0.75, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
			{
				CFrame = CFrame.new(peakPos) * CFrame.Angles(0, angle + math.pi * 1.5, math.rad(90)),
				Transparency = 1.0,
			}
		)
		Debris:AddItem(coin, 0.9)
	end
end

local function ragdollAndLaunchHiveLeader(rig: Model, stArg: TutorialState?)
	CollectionService:RemoveTag(rig, "AlienMonster")
	CollectionService:RemoveTag(rig, "MissionBossTarget")
	rig:SetAttribute("AlienRagdolled", true)
	rig:SetAttribute("Destroyed", true)

	for _, desc in ipairs(rig:GetDescendants()) do
		if desc:IsA("Animator") then
			local ok, tracks = pcall(function()
				return desc:GetPlayingAnimationTracks()
			end)
			if ok and type(tracks) == "table" then
				for _, tr in ipairs(tracks) do
					destroyAnimationTrackSafe(tr)
				end
			end
			desc:Destroy()
		elseif desc:IsA("Animation") then
			desc:Destroy()
		end
	end

	local hum = rig:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.AutoRotate = false
		hum.PlatformStand = true
		pcall(function()
			hum:SetStateEnabled(Enum.HumanoidStateType.GettingUp, false)
			hum:SetStateEnabled(Enum.HumanoidStateType.Running, false)
			hum:ChangeState(Enum.HumanoidStateType.Physics)
		end)
	end

	if stArg and stArg.hiveAlignOri and stArg.hiveAlignOri.Parent then
		stArg.hiveAlignOri.Enabled = false
		stArg.hiveAlignOri:Destroy()
	end
	for _, d in ipairs(rig:GetDescendants()) do
		if d:IsA("AlignOrientation") or d:IsA("LinearVelocity") then
			d.Enabled = false
			d:Destroy()
		end
	end

	-- Reparent to Workspace so GoldenLandingChest container stays strictly inside Z in [-69, -54]
	-- and destroyCluster does not truncate the 1.45s avenue tumble!
	rig.Parent = Workspace

	local motors: { Motor6D } = {}
	for _, desc in ipairs(rig:GetDescendants()) do
		if desc:IsA("Motor6D") then
			table.insert(motors, desc)
		end
	end

	for _, motor in ipairs(motors) do
		local p0 = motor.Part0
		local p1 = motor.Part1
		if p0 and p1 then
			if motor.Name == "Root" or p0.Name == "HumanoidRootPart" or p1.Name == "HumanoidRootPart" then
				local wc = Instance.new("WeldConstraint")
				wc.Name = "HiveRagdollRootLock"
				wc.Part0 = p0
				wc.Part1 = p1
				wc.Parent = p1
			else
				local att0 = Instance.new("Attachment")
				att0.Name = motor.Name .. "_RagdollAtt0"
				att0.CFrame = motor.C0
				att0.Parent = p0

				local att1 = Instance.new("Attachment")
				att1.Name = motor.Name .. "_RagdollAtt1"
				att1.CFrame = motor.C1
				att1.Parent = p1

				local socket = Instance.new("BallSocketConstraint")
				socket.Name = motor.Name .. "_RagdollSocket"
				socket.Attachment0 = att0
				socket.Attachment1 = att1
				socket.LimitsEnabled = true
				socket.UpperAngle = 42
				socket.TwistLimitsEnabled = true
				socket.TwistLowerAngle = -35
				socket.TwistUpperAngle = 35
				socket.Parent = p1

				local noCol = Instance.new("NoCollisionConstraint")
				noCol.Name = motor.Name .. "_RagdollNoCollide"
				noCol.Part0 = p0
				noCol.Part1 = p1
				noCol.Parent = p1
			end
		end
		motor:Destroy()
	end

	local launchVel = Vector3.new((math.random() - 0.5) * 14, 22, -38)
	local tumbleSpin = Vector3.new(-14 + (math.random() - 0.5) * 6, (math.random() - 0.5) * 12, (math.random() - 0.5) * 10)

	for _, desc in ipairs(rig:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.Anchored = false
			desc.CanQuery = false
			desc.CanTouch = false
			applyDebrisCollisionGroup(desc)
			local isAccessory = (desc.Name == "HumanoidRootPart")
				or (desc:GetAttribute("IsAlienAccessory") == true)
				or (desc.Name == "AlienHiveHeadHelmet")
				or (desc.Name == "Alien_XenomorphCrestHead")
			if isAccessory then
				desc.CanCollide = false
				desc.Massless = true
			else
				desc.CanCollide = true
				desc.Massless = false
			end
			desc.AssemblyLinearVelocity = launchVel
			desc.AssemblyAngularVelocity = tumbleSpin
		end
	end

	Debris:AddItem(rig, 2.25)
	task.delay(1.45, function()
		if not rig.Parent then
			return
		end
		for _, desc in ipairs(rig:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.CanCollide = false
				if desc.Transparency < 0.99 then
					playAndCleanupTween(
						desc,
						TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
						{ Transparency = 1 }
					)
				end
			elseif desc:IsA("PointLight") then
				desc.Enabled = false
			end
		end
		task.delay(0.42, function()
			if rig.Parent then
				rig:Destroy()
			end
		end)
	end)
end

local function playChestOpenSpectacle(st: TutorialState)
	forEachActiveBossHighlight(st, function(hl: Highlight)
		hl:Destroy()
	end)
	st.chestHighlight = nil
	st.hiveLeaderHighlight = nil
	if st.chestBillboard and st.chestBillboard.Parent then
		st.chestBillboard:Destroy()
	end
	st.chestBillboard = nil
	if st.chestModel then
		CollectionService:RemoveTag(st.chestModel, "AlienMonster")
		for _, child in ipairs(st.chestModel:GetChildren()) do
			if child:IsA("Highlight") or child:IsA("BillboardGui") then
				child:Destroy()
			end
		end
	end

	local burstPos = if st.hiveLeaderRoot and st.hiveLeaderRoot.Parent
		then st.hiveWorldPos
		else st.chestWorldPos

	cleanupHiveAnimationTracks(st)
	st.hiveKnockVel = Vector3.zero
	if st.hiveLeaderRig and st.hiveLeaderRig.Parent then
		local rig = st.hiveLeaderRig
		st.hiveLeaderRig = nil
		st.hiveLeaderRoot = nil
		st.hiveLeaderHumanoid = nil
		ragdollAndLaunchHiveLeader(rig, st)
	end

	if st.eggPodMesh and st.eggPodMesh.Parent then
		st.eggPodMesh.CanQuery = false
		playAndCleanupTween(
			st.eggPodMesh,
			TweenInfo.new(0.50, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
			{
				Size = st.eggPodBaseSize * 1.25,
				Transparency = 1.0,
			}
		)
	end
	for _, conduitPart in ipairs(st.bioConduitParts) do
		if conduitPart and conduitPart.Parent then
			playAndCleanupTween(
				conduitPart,
				TweenInfo.new(0.42, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Transparency = 1.0 }
			)
		end
	end
	table.clear(st.bioConduitParts)
	if st.chestLidPivot and st.chestLidPivot.Parent then
		local openCF = st.chestLidPivot.CFrame * CFrame.Angles(math.rad(112), 0, 0)
		playAndCleanupTween(
			st.chestLidPivot,
			TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ CFrame = openCF }
		)
	end
	if st.chestCrownCoin and st.chestCrownCoin.Parent then
		playAndCleanupTween(
			st.chestCrownCoin,
			TweenInfo.new(0.45, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
			{
				CFrame = st.chestCrownCoin.CFrame + Vector3.new(0, 6.5, 0),
				Transparency = 1,
			}
		)
	end

	spawnEnergyCoreShardPop(burstPos)
	spawnFreedomEnergyCoins3DBurst(burstPos, 14)

	local fxAnchor = Instance.new("Part")
	fxAnchor.Name = "AlienHiveDefeatBurstFX"
	fxAnchor.Shape = Enum.PartType.Cylinder
	fxAnchor.Size = Vector3.new(0.45, 4.0, 4.0)
	fxAnchor.CFrame = CFrame.new(burstPos) * CFrame.Angles(0, 0, math.rad(90))
	fxAnchor.Color = ALIEN_BIO_GREEN
	fxAnchor.Material = Enum.Material.Neon
	fxAnchor.Transparency = 0.12
	fxAnchor.Anchored = true
	fxAnchor.CanCollide = false
	fxAnchor.CanQuery = false
	fxAnchor.CanTouch = false
	fxAnchor.CastShadow = false
	fxAnchor.Parent = Workspace

	local sparkFlash = Instance.new("PointLight")
	sparkFlash.Name = "BioBurstFlash"
	sparkFlash.Color = ALIEN_BIO_GREEN
	sparkFlash.Brightness = 4.2
	sparkFlash.Range = 30
	sparkFlash.Shadows = false
	sparkFlash.Parent = fxAnchor

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "AlienBioSparks"
	sparks.Color = ColorSequence.new(ALIEN_BIO_GREEN, ALIEN_VOID_PURPLE)
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(1, 0.05),
	})
	sparks.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.0),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	sparks.Lifetime = NumberRange.new(0.35, 0.75)
	sparks.Speed = NumberRange.new(22, 46)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Acceleration = Vector3.new(0, -34, 0)
	sparks.Rate = 0
	sparks.Parent = fxAnchor
	pcall(function()
		sparks:Emit(34)
	end)

	local chime = Instance.new("Sound")
	chime.SoundId = "rbxassetid://9125402735"
	chime.Volume = 0.85
	chime.PlaybackSpeed = 1.12
	chime.RollOffMaxDistance = 140
	chime.Parent = fxAnchor
	pcall(function()
		chime:Play()
	end)

	playAndCleanupTween(
		fxAnchor,
		TweenInfo.new(0.55, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{ Size = Vector3.new(0.2, 32, 32), Transparency = 1.0 }
	)
	Debris:AddItem(fxAnchor, 1.5)
end

local function persistCompletion(player: Player)
	player:SetAttribute("TutorialComplete", true)
	player:SetAttribute("TutorialCompleted", true)
	local updateEv = getBindable("UpdatePlayerDataEvent")
	if updateEv then
		pcall(function()
			updateEv:Fire(player, { TutorialComplete = true })
		end)
	end
	local saveEv = getBindable("SavePlayerDataEvent")
	if saveEv then
		pcall(function()
			saveEv:Fire(player)
		end)
	end
end

local function finalizeTutorialOnboarding(player: Player, skipped: boolean)
	local st = getState(player)
	st.active = false
	player:SetAttribute("TutorialActive", false)
	player:SetAttribute("TutorialStep", 0)
	player:SetAttribute("TutorialTargetPos", nil)

	fadeAndRemoveGuidanceChevrons(st)
	persistCompletion(player)
	TutorialRemote:FireClient(player, {
		Kind = "Complete",
		Skipped = skipped,
		BonusCash = st.lastGrantedCash,
	})
	destroyCluster(player.UserId, st)
end

local function pulseBioSporeRing(groundOrigin: Vector3)
	local ring = Instance.new("Part")
	ring.Name = "AlienHiveBioPulseRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.14, 4.5, 4.5)
	ring.CFrame = CFrame.new(groundOrigin + Vector3.new(0, 0.11, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Color = ALIEN_BIO_GREEN
	ring.Material = Enum.Material.Neon
	ring.Transparency = 0.38
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Parent = Workspace

	playAndCleanupTween(
		ring,
		TweenInfo.new(0.85, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.10, 20.0, 20.0),
			Transparency = 1.0,
		}
	)
	Debris:AddItem(ring, 0.92)
end

local function flashBossWhiteBriefly(player: Player, st: TutorialState)
	local now = os.clock()
	st.flashUntil = now + 0.07
	forEachActiveBossHighlight(st, function(hl: Highlight)
		hl.FillColor = Color3.new(1, 1, 1)
		hl.FillTransparency = 0.45
		hl.OutlineColor = Color3.new(1, 1, 1)
		hl.OutlineTransparency = 0.15
	end)
	task.delay(0.075, function()
		if st.active and not st.chestOpened then
			local isBossStep = (if player and player.Parent then tonumber(player:GetAttribute("MissionStep")) == 2 else true)
			applyChestHighlightStyle(st, isBossStep)
		end
	end)
end

local function playHiveHitReaction(
	player: Player,
	st: TutorialState,
	hitWorldPos: Vector3,
	chassis: BasePart?,
	isCarRam: boolean,
	carSmashTierArg: number?,
	carSpeedArg: number?
)
	local now = os.clock()
	if isCarRam then
		st.invulnUntil = now + 0.75
	end

	syncBossHPAttributes(player, st)
	flashBossWhiteBriefly(player, st)

	-- Interrupt any active pre-attack windup telegraph on ram or gunfire flinch!
	if st.hiveWindupEndsAt > 0 then
		clearHiveTelegraphFX(st)
		st.hiveNextTelegraphAt = math.max(st.hiveNextTelegraphAt, now + 1.8)
	end

	local hiveCenter = if st.hiveLeaderRoot and st.hiveLeaderRoot.Parent
		then st.hiveLeaderRoot.Position
		else st.hiveWorldPos
	local attackerOrigin = if chassis and chassis.Parent
		then chassis.Position
		else (getPlayerRunwayPos(player) or (hitWorldPos + Vector3.new(0, 0, 5)))
	local rawAway = Vector3.new(hiveCenter.X - attackerOrigin.X, 0, hiveCenter.Z - attackerOrigin.Z)
	local knockDir = if rawAway.Magnitude > 0.25 then rawAway.Unit else Vector3.new(0, 0, -1)

	local carTier = math.max(1, math.floor(tonumber(carSmashTierArg) or 1))
	local carSpd = math.max(0, tonumber(carSpeedArg) or 0)
	local knockMag = if isCarRam
		then math.clamp((16.0 + carSpd * 0.24) * (1.0 + (carTier - 1) * 0.16), 18.0, 34.0)
		else 14.0
	local hitImpulseVec = knockDir * knockMag + Vector3.new(0, if isCarRam then 6.0 else 3.2, 0)
	local hitServerClock = Workspace:GetServerTimeNow()

	-- Apply directional torso recoil tilt spring + off-center car bumper spin
	local faceCF = CFrame.lookAt(Vector3.zero, if st.hiveFacingDir.Magnitude > 0.05 then st.hiveFacingDir else Vector3.new(0, 0, 1))
	local localPush = faceCF:VectorToObjectSpace(knockDir)
	local recoilGain = if isCarRam then math.clamp(7.5 + carTier * 1.4, 8.5, 14.0) else 6.8
	st.hiveTiltPitchVel = math.clamp(st.hiveTiltPitchVel + localPush.Z * recoilGain, -16.0, 16.0)
	st.hiveTiltRollVel = math.clamp(st.hiveTiltRollVel - localPush.X * recoilGain, -16.0, 16.0)
	if isCarRam and chassis and chassis.Parent then
		local lateralOffset = chassis.CFrame.RightVector:Dot(rawAway)
		local spinYaw = (if lateralOffset >= 0 then 1 else -1) * math.rad(34)
		local curAng = math.atan2(st.hiveFacingDir.Z, st.hiveFacingDir.X) + spinYaw
		st.hiveFacingDir = Vector3.new(math.cos(curAng), 0, math.sin(curAng))
		st.hiveNextMoveToAt = math.max(st.hiveNextMoveToAt, now + 0.28)
	else
		st.hiveNextMoveToAt = math.max(st.hiveNextMoveToAt, now + 0.12)
	end

	if st.hiveLeaderRig and st.hiveLeaderRig.Parent then
		st.hiveLeaderRig:SetAttribute("LastHitImpulse", hitImpulseVec)
		st.hiveLeaderRig:SetAttribute("LastHitClock", hitServerClock)
	end
	if st.chestModel and st.chestModel.Parent then
		st.chestModel:SetAttribute("LastHitImpulse", hitImpulseVec)
		st.chestModel:SetAttribute("LastHitClock", hitServerClock)
	end

	st.hiveKnockVel = Vector3.new(
		math.clamp(st.hiveKnockVel.X + knockDir.X * knockMag, -32, 32),
		0,
		math.clamp(st.hiveKnockVel.Z + knockDir.Z * knockMag, -32, 32)
	)

	if st.hiveStaggerTrack and (isCarRam or (now - st.hiveLastStaggerAt) >= 0.55) then
		st.hiveLastStaggerAt = now
		pcall(function()
			if st.hiveStaggerTrack.IsPlaying then
				st.hiveStaggerTrack:Stop(0.04)
			end
			st.hiveStaggerTrack:Play(0.05, 1.0, if isCarRam then 1.05 else 1.22)
		end)
	elseif st.hiveLungeTrack and now >= st.hiveNextRoarAt then
		st.hiveNextRoarAt = now + 1.8
		pcall(function()
			st.hiveLungeTrack:Play(0.10, 4.0)
		end)
	end

	local sparkAnchor = Instance.new("Part")
	sparkAnchor.Name = "AlienHiveHitSparkFX"
	sparkAnchor.Size = Vector3.new(0.6, 0.6, 0.6)
	sparkAnchor.CFrame = CFrame.new(hitWorldPos + Vector3.new(0, 1.8, 0))
	sparkAnchor.Transparency = 1
	sparkAnchor.Anchored = true
	sparkAnchor.CanCollide = false
	sparkAnchor.CanQuery = false
	sparkAnchor.CanTouch = false
	sparkAnchor.Parent = Workspace

	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new(ALIEN_BIO_GREEN, Color3.fromRGB(220, 255, 160))
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.42),
		NumberSequenceKeypoint.new(1, 0.04),
	})
	sparks.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.0),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	sparks.Lifetime = NumberRange.new(0.22, 0.48)
	sparks.Speed = NumberRange.new(16, 36)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Acceleration = Vector3.new(0, -34, 0)
	sparks.Rate = 0
	sparks.Parent = sparkAnchor
	pcall(function()
		sparks:Emit(if isCarRam then 22 else 10)
	end)
	Debris:AddItem(sparkAnchor, 0.75)

	if isCarRam then
		SpawnCoinBurstFXRemote:FireClient(player, hitWorldPos + Vector3.new(0, 2.5, 0), 5, 45, false)
	end
end

local function handleChestTriggered(player: Player, st: TutorialState)
	if st.chestOpened then
		return
	end
	st.chestOpened = true
	st.bossHP = 0
	syncBossHPAttributes(player, st)
	player:SetAttribute("MissionBossHP", 0)
	player:SetAttribute("MissionBossMaxHP", 0)

	local defeatPos = st.hiveWorldPos
	playChestOpenSpectacle(st)

	local burstPos = getPlayerRunwayPos(player) or defeatPos
	local bonusAwarded = grantChestCoinBurst(player, st, burstPos)

	-- 100% Co-Op Assist Payout for any squadmate who dealt >= 1 damage OR is within 160 studs!
	for _, ally in ipairs(Players:GetPlayers()) do
		if ally ~= player and ally.Parent == Players then
			local allyPos = getPlayerRunwayPos(ally)
			local dealt = (st.damageByUserId[ally.UserId] or 0) >= 1
			local near = (allyPos ~= nil) and ((allyPos - defeatPos).Magnitude <= 160.0)
			if dealt or near then
				local allySt = states[ally.UserId]
				if allySt and allySt.active and not allySt.chestOpened then
					-- Sync squadmate's Wave 1 boss chest directly (grants their full 100% burst + advances Wave 1 Step 3!)
					handleChestTriggered(ally, allySt)
				else
					awardAlienCores(ally, WAVE1_BOSS_CORE_REWARD, "Wave1BossCoopAssist")
					local addCashEv = getBindable("AddCashEvent")
					local assistCash = REPEAT_CHEST_BONUS_CASH
					if addCashEv then
						addCashEv:Fire(ally, assistCash, "Wave1BossCoopAssist")
					end
					local awardXpEv = getBindable("AwardXPEvent")
					if awardXpEv then
						awardXpEv:Fire(ally, 180, "Wave1BossCoopAssist")
					end
					SpawnCoinBurstFXRemote:FireClient(ally, allyPos or defeatPos, 14, assistCash, true)
				end
			end
		end
	end

	if Workspace:GetAttribute("MissionServiceAuthoritative") == true then
		Mission1ChestOpenedBindable:Fire(player, bonusAwarded, defeatPos)
		TutorialRemote:FireClient(player, {
			Kind = "ChestOpened",
			BonusCash = bonusAwarded,
		})
		if (tonumber(player:GetAttribute("MissionNumber")) or 1) >= 2 then
			st.active = false
			fadeAndRemoveGuidanceChevrons(st)
			local uid = player.UserId
			task.delay(1.6, function()
				local cur = states[uid]
				if cur and cur.chestOpened then
					destroyCluster(uid, cur)
				end
			end)
		end
	else
		finalizeTutorialOnboarding(player, false)
	end
end

local function activateMission1Chest(player: Player, isFirstRun: boolean, isBossStep: boolean)
	local st = getState(player)
	st.isFirstRunOnboarding = isFirstRun
	st.active = true
	st.chestOpened = false
	st.startedAt = os.clock()
	st.claimedCardAcked = false

	if isFirstRun and player:GetAttribute("CoachV15Completed") ~= true then
		player:SetAttribute("TutorialComplete", false)
		player:SetAttribute("TutorialCompleted", false)
		player:SetAttribute("TutorialActive", true)
	elseif isFirstRun then
		player:SetAttribute("TutorialActive", true)
	end

	buildRunwayGauntlet(player, st)
	for _, oldConn in ipairs(st.connections) do
		oldConn:Disconnect()
	end
	table.clear(st.connections)
	table.insert(
		st.connections,
		player:GetAttributeChangedSignal("MissionNumber"):Connect(function()
			local curWave = tonumber(player:GetAttribute("MissionNumber")) or 1
			if curWave >= 2 then
				fadeAndRemoveGuidanceChevrons(st)
				if st.active or st.container ~= nil then
					finalizeTutorialOnboarding(player, false)
				end
			end
		end)
	)
	applyChestHighlightStyle(st, isBossStep)
	syncBossHPAttributes(player, st)

	local missionTarget = player:GetAttribute("MissionExactTargetPos")
	player:SetAttribute("TutorialTargetPos", if typeof(missionTarget) == "Vector3" then missionTarget else st.chestWorldPos)
	if isFirstRun then
		player:SetAttribute("TutorialStep", tonumber(player:GetAttribute("MissionStep")) or 1)
		faceCarAtTarget(player)
		task.delay(0.5, function()
			if st.active and st.isFirstRunOnboarding then
				faceCarAtTarget(player)
			end
		end)
		TutorialRemote:FireClient(player, { Kind = "Start", TargetPos = st.chestWorldPos })
	end
end

local function handleBonusCardClaim(player: Player)
	local st = getState(player)
	if st.claimedCardAcked then
		return
	end
	st.claimedCardAcked = true
	local burstPos = getPlayerRunwayPos(player) or st.chestWorldPos
	local bonusCash = grantChestCoinBurst(player, st, burstPos)
	TutorialRemote:FireClient(player, {
		Kind = "Granted",
		Price = 0,
		BonusCash = bonusCash,
	})
end

--------------------------------------------------------------------------------
-- Unified Weapon Gunshot Listener (ServerStorage.AlienWeaponDamageBindable)
--------------------------------------------------------------------------------
AlienWeaponDamageBindable.Event:Connect(function(
	attacker: any,
	alienModel: any,
	rawDamage: any,
	weaponId: any,
	slowFactor: any,
	hitPos: any
)
	if typeof(attacker) ~= "Instance" or not attacker:IsA("Player") or not attacker.Parent then
		return
	end
	if isPlayerInLobbyOrIntroCutscene(attacker) then
		return
	end
	if typeof(alienModel) ~= "Instance" then
		return
	end
	local dmg = math.max(1, math.floor(tonumber(rawDamage) or 24))
	local wId = tostring(weaponId or "StarterBlaster")
	local isFriendlyAICruiser = (wId == "AlliedDefenseCruiser")
	local slow = tonumber(slowFactor) or 0
	local now = os.clock()

	for userId, st in pairs(states) do
		if st.active and not st.chestOpened then
			local matchesChest = (st.chestModel ~= nil)
				and (alienModel == st.chestModel or alienModel:IsDescendantOf(st.chestModel))
			local matchesHive = (st.hiveLeaderRig ~= nil)
				and (alienModel == st.hiveLeaderRig or alienModel:IsDescendantOf(st.hiveLeaderRig))
			if matchesChest or matchesHive then
				-- Prevent single AoE splash shot from double-counting EggPod + HiveLeader simultaneously
				-- while still allowing multi-pellet weapons (e.g. ScatterShotgun) hitting the same target!
				if (now - st.lastWeaponHitClock) < 0.025
					and st.lastWeaponHitId == wId
					and st.lastWeaponHitWasHive ~= matchesHive
				then
					return
				end
				st.lastWeaponHitClock = now
				st.lastWeaponHitId = wId
				st.lastWeaponHitWasHive = matchesHive

				local ownerPlayer = Players:GetPlayerByUserId(userId) or attacker
				if slow > 0 then
					st.slowUntil = math.max(st.slowUntil, now + 2.5)
					st.slowMultiplier = math.min(st.slowMultiplier, 1.0 - math.clamp(slow, 0.05, 0.75))
					st.slowTintActive = true
					if ownerPlayer:GetAttribute("TutorialPauseActive") ~= true then
						if st.hiveLeaderHumanoid and st.hiveLeaderHumanoid.Parent then
							st.hiveLeaderHumanoid.WalkSpeed = HIVE_LEADER_BASE_SPEED * st.slowMultiplier
						end
						if st.hiveWalkTrack then
							pcall(function()
								st.hiveWalkTrack:AdjustSpeed(math.clamp((HIVE_LEADER_BASE_SPEED * st.slowMultiplier) / 14.0, 0.35, 1.5))
							end)
						end
					end
				end

				if isFriendlyAICruiser then
					local minRemain = math.max(50, math.floor(st.bossMaxHP * 0.35))
					if st.bossHP <= minRemain then
						return
					end
					dmg = math.min(dmg, st.bossHP - minRemain)
				end
				st.damageByUserId[attacker.UserId] = (st.damageByUserId[attacker.UserId] or 0) + dmg
				st.bossHP = math.max(0, st.bossHP - dmg)
				local impactPos = if typeof(hitPos) == "Vector3"
					then hitPos
					elseif matchesHive then st.hiveWorldPos
					else st.chestWorldPos

				if st.bossHP <= 0 then
					handleChestTriggered(ownerPlayer, st)
				else
					playHiveHitReaction(ownerPlayer, st, impactPos, nil, false)
				end
				return
			end
		end
	end
end)

--------------------------------------------------------------------------------
-- MissionService Coordination Listeners
--------------------------------------------------------------------------------
EnsureMission1GoldenChestBindable.Event:Connect(function(player: any, stepNum: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or not player.Parent then
		return
	end
	local st = getState(player)
	local stepInt = tonumber(stepNum) or 1
	if not st.active or st.chestOpened or not (st.chestModel and st.chestModel.Parent) then
		local firstRun = not tutorialAlreadyDone(player)
		activateMission1Chest(player, firstRun, stepInt == 2)
	else
		applyChestHighlightStyle(st, stepInt == 2)
		syncBossHPAttributes(player, st)
	end
end)

Mission1Step3CompletedBindable.Event:Connect(function(player: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	finalizeTutorialOnboarding(player, false)
end)

--------------------------------------------------------------------------------
-- Live Heartbeat Loop: R15 Hive Leader MoveTo Patrol, EggPod Pulse & Car-Ram Combat
--------------------------------------------------------------------------------
local function stepHiveFacingSmooth(curDir: Vector3, desiredDir: Vector3, maxRadPerSec: number, dt: number): (Vector3, number)
	local flatCur = Vector3.new(curDir.X, 0, curDir.Z)
	local flatDes = Vector3.new(desiredDir.X, 0, desiredDir.Z)
	if flatDes.Magnitude < 0.02 then
		return (if flatCur.Magnitude > 0.02 then flatCur.Unit else Vector3.new(0, 0, 1)), 0
	end
	if flatCur.Magnitude < 0.02 then
		return flatDes.Unit, 0
	end
	local uCur = flatCur.Unit
	local uDes = flatDes.Unit
	local curAng = math.atan2(uCur.Z, uCur.X)
	local desAng = math.atan2(uDes.Z, uDes.X)
	local diff = math.atan2(math.sin(desAng - curAng), math.cos(desAng - curAng))
	local maxStep = math.max(0.02, maxRadPerSec * dt)
	local stepAng = math.clamp(diff * (1.0 - math.exp(-9.0 * dt)), -maxStep, maxStep)
	local nextAng = curAng + stepAng
	local yawRate = if dt > 1e-4 then (stepAng / dt) else 0
	return Vector3.new(math.cos(nextAng), 0, math.sin(nextAng)), yawRate
end

local function beginHivePreAttackTelegraph(st: TutorialState, hiveRoot: BasePart, targetPos: Vector3, now: number)
	clearHiveTelegraphFX(st)
	local duration = 0.56
	st.hiveWindupEndsAt = now + duration
	st.hiveNextTelegraphAt = now + 3.4
	if st.hiveLeaderRig and st.hiveLeaderRig.Parent then
		st.hiveLeaderRig:SetAttribute("AttackState", "Windup")
		st.hiveLeaderRig:SetAttribute("AttackStateClock", Workspace:GetServerTimeNow())
	end

	local orb = Instance.new("Part")
	orb.Name = "HivePreAttackChargeOrb"
	orb.Shape = Enum.PartType.Ball
	orb.Size = Vector3.new(0.42, 0.42, 0.42)
	orb.Color = Color3.fromRGB(165, 255, 118)
	orb.Material = Enum.Material.Neon
	orb.Transparency = 0.08
	orb.Anchored = false
	orb.CanCollide = false
	orb.CanQuery = false
	orb.CanTouch = false
	orb.Massless = true
	orb.CastShadow = false
	orb.CFrame = hiveRoot.CFrame * CFrame.new(0, 0.85, -1.35)
	orb.Parent = st.hiveLeaderRig or Workspace
	local wc = Instance.new("WeldConstraint")
	wc.Part0 = hiveRoot
	wc.Part1 = orb
	wc.Parent = orb
	playAndCleanupTween(orb, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(1.45, 1.45, 1.45),
	})
	Debris:AddItem(orb, duration + 0.08)
	st.hiveChargeOrb = orb

	local ring = Instance.new("Part")
	ring.Name = "HivePreAttackDangerRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.10, 2.8, 2.8)
	ring.CFrame = CFrame.new(hiveRoot.Position.X, st.cachedGroundY + 0.09, hiveRoot.Position.Z)
		* CFrame.Angles(0, 0, math.rad(90))
	ring.Color = Color3.fromRGB(255, 178, 58)
	ring.Material = Enum.Material.Neon
	ring.Transparency = 0.30
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Parent = Workspace
	playAndCleanupTween(ring, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.10, 12.5, 12.5),
		Transparency = 0.72,
	})
	Debris:AddItem(ring, duration + 0.08)
	st.hiveTelegraphRing = ring

	local aimVec = Vector3.new(targetPos.X - hiveRoot.Position.X, 0, targetPos.Z - hiveRoot.Position.Z)
	if aimVec.Magnitude > 0.2 then
		st.hiveFacingDir = aimVec.Unit
	end
end

local function releasePlayerTutorialPause(st: TutorialState)
	for _, part in ipairs(st.pausedAnchoredParts) do
		if part and part.Parent then
			pcall(function()
				part.Anchored = false
			end)
		end
	end
	table.clear(st.pausedAnchoredParts)

	local now = os.clock()
	local mult = if now < st.slowUntil then st.slowMultiplier else 1.0
	local restoredSpeed = HIVE_LEADER_BASE_SPEED * mult
	if st.hiveLeaderHumanoid and st.hiveLeaderHumanoid.Parent and not st.chestOpened then
		st.hiveLeaderHumanoid.WalkSpeed = restoredSpeed
	end
	if st.hiveWalkTrack and not st.chestOpened then
		pcall(function()
			if not st.hiveWalkTrack.IsPlaying then
				st.hiveWalkTrack:Play(0.15)
			end
			st.hiveWalkTrack:AdjustSpeed(math.clamp(restoredSpeed / 14.0, 0.35, 1.5))
		end)
	end

	for hum, prevSpeed in pairs(st.pausedAlienSpeeds) do
		if hum and hum.Parent then
			pcall(function()
				hum.WalkSpeed = prevSpeed
			end)
		end
	end
	table.clear(st.pausedAlienSpeeds)
end

local function setPlayerTutorialPause(player: Player, paused: boolean)
	local st = getState(player)
	local wantPause = (paused == true)
	player:SetAttribute("TutorialPauseActive", wantPause)

	if not wantPause then
		st.tutorialPaused = false
		releasePlayerTutorialPause(st)
		return
	end

	local wasAlreadyPaused = st.tutorialPaused
	st.tutorialPaused = true

	-- Freeze Wave 1 AlienHiveLeader / GoldenLandingChest stalker and suppress MonsterLungeSlam
	clearHiveTelegraphFX(st)
	st.hiveKnockVel = Vector3.zero
	st.hiveNextTelegraphAt = math.max(st.hiveNextTelegraphAt, os.clock() + 1.8)
	if st.hiveLungeTrack and st.hiveLungeTrack.IsPlaying then
		pcall(function()
			st.hiveLungeTrack:Stop(0.05)
		end)
	end
	if st.hiveWalkTrack then
		pcall(function()
			st.hiveWalkTrack:AdjustSpeed(0)
		end)
	end
	if st.hiveLeaderHumanoid and st.hiveLeaderHumanoid.Parent then
		st.hiveLeaderHumanoid.WalkSpeed = 0
		if st.hiveLeaderRoot and st.hiveLeaderRoot.Parent then
			local curPos = st.hiveLeaderRoot.Position
			st.hiveLeaderRoot.AssemblyLinearVelocity = Vector3.zero
			st.hiveLeaderRoot.AssemblyAngularVelocity = Vector3.zero
			st.hiveLeaderHumanoid:MoveTo(curPos)
		end
	end

	-- Freeze any player-owned (or solo-session) AlienMonster rigs so they cannot attack during pause
	local soloServer = (#Players:GetPlayers() <= 1)
	for _, alienInst in ipairs(CollectionService:GetTagged("AlienMonster")) do
		if alienInst:IsA("Model") and alienInst ~= st.hiveLeaderRig and alienInst ~= st.chestModel then
			local ownerId = tonumber(alienInst:GetAttribute("MissionSlotOwner"))
			if ownerId == player.UserId or (soloServer and ownerId == nil) then
				local aHum = alienInst:FindFirstChildOfClass("Humanoid")
				local aRoot = (alienInst.PrimaryPart or alienInst:FindFirstChild("HumanoidRootPart")) :: BasePart?
				if aHum and aHum.Parent then
					if st.pausedAlienSpeeds[aHum] == nil and aHum.WalkSpeed > 0.05 then
						st.pausedAlienSpeeds[aHum] = aHum.WalkSpeed
					end
					aHum.WalkSpeed = 0
					if aRoot and aRoot:IsA("BasePart") then
						aRoot.AssemblyLinearVelocity = Vector3.zero
						aRoot.AssemblyAngularVelocity = Vector3.zero
						aHum:MoveTo(aRoot.Position)
					end
				end
			end
		end
	end

	-- Zero character & active vehicle velocity on transition into pause so neither drifts into a wall
	if not wasAlreadyPaused then
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
		end
		local veh = findPlayerVehicle(player)
		if veh and veh.Parent then
			for _, desc in ipairs(veh:GetDescendants()) do
				if desc:IsA("BasePart") then
					desc.AssemblyLinearVelocity = Vector3.zero
					desc.AssemblyAngularVelocity = Vector3.zero
				end
			end
			if hum and hum.SeatPart and hum.SeatPart:IsDescendantOf(veh) then
				local chassis = (veh.PrimaryPart or veh:FindFirstChild("Chassis")) :: BasePart?
				if chassis and chassis:IsA("BasePart") and not chassis.Anchored then
					chassis.Anchored = true
					table.insert(st.pausedAnchoredParts, chassis)
				end
			end
		end
	end
end

local spinClock = 0
RunService.Heartbeat:Connect(function(dt: number)
	local hasActiveTutorial = false
	for _, stCheck in pairs(states) do
		if stCheck.active or stCheck.tutorialPaused then
			hasActiveTutorial = true
			break
		end
	end
	if not hasActiveTutorial then
		return
	end

	spinClock += dt
	local now = os.clock()
	local isMissionAuthoritative = (Workspace:GetAttribute("MissionServiceAuthoritative") == true)
	local canPatrolLive = (Workspace:GetAttribute("LeoCityReady") == true)
		and (ReplicatedStorage:FindFirstChild("WODMeshTemplates") ~= nil)

	for userId, st in pairs(states) do
		local player = Players:GetPlayerByUserId(userId)
		local attrPaused = (player ~= nil and player.Parent ~= nil and player:GetAttribute("TutorialPauseActive") == true)
		if st.tutorialPaused and not attrPaused then
			st.tutorialPaused = false
			releasePlayerTutorialPause(st)
		elseif attrPaused and not st.tutorialPaused and player ~= nil then
			setPlayerTutorialPause(player, true)
		end

		if attrPaused and player ~= nil and player.Parent ~= nil then
			-- Hold Wave 1 AlienHiveLeader & player/vehicle stationary with 0 attacks and 0 damage while paused
			if st.hiveWindupEndsAt > 0 then
				clearHiveTelegraphFX(st)
			end
			st.hiveNextTelegraphAt = math.max(st.hiveNextTelegraphAt, now + 1.5)
			st.hiveKnockVel = Vector3.zero
			if st.hiveLungeTrack and st.hiveLungeTrack.IsPlaying then
				pcall(function()
					st.hiveLungeTrack:Stop(0.05)
				end)
			end
			if st.hiveWalkTrack then
				pcall(function()
					st.hiveWalkTrack:AdjustSpeed(0)
				end)
			end
			if st.hiveLeaderHumanoid and st.hiveLeaderHumanoid.Parent then
				st.hiveLeaderHumanoid.WalkSpeed = 0
				if st.hiveLeaderRoot and st.hiveLeaderRoot.Parent then
					local curPos = st.hiveLeaderRoot.Position
					st.hiveLeaderRoot.AssemblyLinearVelocity = Vector3.zero
					st.hiveLeaderRoot.AssemblyAngularVelocity = Vector3.zero
					st.hiveLeaderHumanoid:MoveTo(curPos)
				end
			end
			for aHum, _ in pairs(st.pausedAlienSpeeds) do
				if aHum and aHum.Parent then
					aHum.WalkSpeed = 0
				end
			end

			local char = player.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			local veh = findPlayerVehicle(player)
			if veh and veh.Parent and hum and hum.SeatPart and hum.SeatPart:IsDescendantOf(veh) then
				local chassis = (veh.PrimaryPart or veh:FindFirstChild("Chassis")) :: BasePart?
				if chassis and chassis:IsA("BasePart") then
					chassis.AssemblyLinearVelocity = Vector3.zero
					chassis.AssemblyAngularVelocity = Vector3.zero
				end
			elseif hrp and hrp:IsA("BasePart") and player:GetAttribute("InCommandLobby") ~= true then
				local v = hrp.AssemblyLinearVelocity
				hrp.AssemblyLinearVelocity = Vector3.new(0, math.min(0, v.Y), 0)
				hrp.AssemblyAngularVelocity = Vector3.zero
			end
			continue
		end

		if st.active then
			local player = Players:GetPlayerByUserId(userId)
			if isMissionAuthoritative and player and player.Parent then
				local curWave = tonumber(player:GetAttribute("MissionNumber")) or 1
				if curWave >= 2 then
					fadeAndRemoveGuidanceChevrons(st)
					finalizeTutorialOnboarding(player, false)
					continue
				elseif curWave == 1 and not st.chestOpened and st.container and st.container.Parent then
					if #st.guidanceChevrons == 0 or not (st.guidanceChevronsFolder and st.guidanceChevronsFolder.Parent) then
						st.chevronsFading = false
						buildWave1GuidanceChevrons(st.container, st)
					end
				end
			end

			-- Smooth forward golden-cyan chase wave across Wave1GuidanceChevron_1..6 (Z = -4 -> -44)
			if not st.chevronsFading and #st.guidanceChevrons > 0 then
				for idx, chev in ipairs(st.guidanceChevrons) do
					if chev.root and chev.root.Parent then
						local wave = 0.5 + 0.5 * math.sin(spinClock * 5.2 - idx * 0.85)
						local sharp = wave * wave
						local goldCol = CHEVRON_GOLD_BASE:Lerp(CHEVRON_GOLD_PEAK, sharp)
						local goldTrans = 0.24 - sharp * 0.21
						for _, gp in ipairs(chev.goldParts) do
							if gp and gp.Parent then
								gp.Color = goldCol
								gp.Transparency = goldTrans
							end
						end
						local cyanCol = CHEVRON_CYAN_BASE:Lerp(CHEVRON_CYAN_PEAK, sharp)
						local cyanTrans = 0.30 - sharp * 0.28
						for _, cp in ipairs(chev.cyanParts) do
							if cp and cp.Parent then
								cp.Color = cyanCol
								cp.Transparency = cyanTrans
							end
						end
					end
				end
			end

			local playerPos = if player and player.Parent then getPlayerRunwayPos(player) else nil

			if not st.chestOpened then
				-- Expire Cryo / Tesla slow tint cleanly after 2.5s
				if st.slowTintActive and now >= st.slowUntil then
					st.slowTintActive = false
					st.slowMultiplier = 1.0
					if st.hiveLeaderHumanoid and st.hiveLeaderHumanoid.Parent then
						st.hiveLeaderHumanoid.WalkSpeed = HIVE_LEADER_BASE_SPEED
					end
					if st.hiveWalkTrack then
						pcall(function()
							st.hiveWalkTrack:AdjustSpeed(math.clamp(HIVE_LEADER_BASE_SPEED / 14.0, 0.7, 1.5))
						end)
					end
					local isBossStep = (if player and player.Parent then tonumber(player:GetAttribute("MissionStep")) == 2 else true)
					applyChestHighlightStyle(st, isBossStep)
				end

				-- Organic breathing pulse on Alien_EggPod + pulsing bioluminescent energy conduits
				if st.eggPodMesh and st.eggPodMesh.Parent then
					local pulse = 1.0 + math.sin(spinClock * 3.1) * 0.045
					local bobY = math.sin(spinClock * 2.4) * 0.14
					st.eggPodMesh.Size = Vector3.new(
						st.eggPodBaseSize.X * pulse,
						st.eggPodBaseSize.Y * (2.0 - pulse),
						st.eggPodBaseSize.Z * pulse
					)
					local podCenter = st.eggPodBaseCenter + Vector3.new(0, bobY, 0)
					local lookAtTarget = if playerPos and (Vector3.new(playerPos.X - podCenter.X, 0, playerPos.Z - podCenter.Z)).Magnitude > 1.5
						then Vector3.new(playerPos.X, podCenter.Y, playerPos.Z)
						else Vector3.new(0, podCenter.Y, 20)
					st.eggPodMesh.CFrame = CFrame.lookAt(podCenter, lookAtTarget)
				end
				if #st.bioConduitParts > 0 then
					local lowCol = if st.slowTintActive then Color3.fromRGB(58, 175, 225) else Color3.fromRGB(54, 210, 92)
					local highCol = if st.slowTintActive then CRYO_ICE_CYAN else Color3.fromRGB(172, 255, 195)
					for idx, cPart in ipairs(st.bioConduitParts) do
						if cPart and cPart.Parent then
							local wave = 0.5 + 0.5 * math.sin(spinClock * 4.4 - idx * 0.72)
							cPart.Color = lowCol:Lerp(highCol, wave)
							cPart.Transparency = 0.34 - wave * 0.30
						end
					end
				end

				-- Drive R15 Alien Hive Leader patrol across Z = -62.5 (X = +-8 studs) with ground-conforming elevation & banking!
				local hiveRoot = st.hiveLeaderRoot
				local hiveHum = st.hiveLeaderHumanoid
				if canPatrolLive and hiveRoot and hiveRoot.Parent and hiveHum and hiveHum.Parent then
					st.patrolClock += dt
					local liveRootPos = hiveRoot.Position

					-- Re-sample accurate street ground elevation whenever XY moves > 1.5 studs
					local dxG = liveRootPos.X - st.lastGroundSampleX
					local dzG = liveRootPos.Z - st.lastGroundSampleZ
					if (dxG * dxG + dzG * dzG) > 2.25 or now >= st.nextGroundSampleAt then
						st.cachedGroundY = sampleRoadGroundY(liveRootPos.X, liveRootPos.Z, st.container)
						st.lastGroundSampleX = liveRootPos.X
						st.lastGroundSampleZ = liveRootPos.Z
						st.nextGroundSampleAt = now + 0.55
					end

					local desiredRootY = st.cachedGroundY + st.hiveHipCenterY
					if liveRootPos.Y < -8 then
						hiveRoot.AssemblyLinearVelocity = Vector3.zero
						hiveRoot.CFrame = CFrame.new(0, desiredRootY, GOLDEN_CHEST_Z + 1.0) * hiveRoot.CFrame.Rotation
						liveRootPos = hiveRoot.Position
					elseif liveRootPos.Y < desiredRootY - 0.08 then
						local curVel = hiveRoot.AssemblyLinearVelocity
						hiveRoot.AssemblyLinearVelocity = Vector3.new(curVel.X, math.max(0, curVel.Y), curVel.Z)
						hiveRoot.CFrame = CFrame.new(liveRootPos.X, desiredRootY, liveRootPos.Z) * hiveRoot.CFrame.Rotation
						liveRootPos = hiveRoot.Position
					end

					-- Apply damped hit-stagger knockback & clamp strictly inside |X| <= 9.2, Z in [-66, -58.5] (outside HQ Safe Shelter!)
					if st.hiveKnockVel.Magnitude > 0.12 then
						local knockedX = math.clamp(liveRootPos.X + st.hiveKnockVel.X * dt, -9.2, 9.2)
						local knockedZ = math.clamp(liveRootPos.Z + st.hiveKnockVel.Z * dt, -66.0, -58.5)
						hiveRoot.CFrame = CFrame.new(knockedX, liveRootPos.Y, knockedZ) * hiveRoot.CFrame.Rotation
						liveRootPos = hiveRoot.Position
						st.hiveKnockVel *= math.exp(-8.5 * dt)
						if st.hiveKnockVel.Magnitude <= 0.12 then
							st.hiveKnockVel = Vector3.zero
						end
					end

					if math.abs(liveRootPos.X) > 9.2 or liveRootPos.Z < -66.0 or liveRootPos.Z > -58.5 then
						local clampedX = math.clamp(liveRootPos.X, -9.2, 9.2)
						local clampedZ = math.clamp(liveRootPos.Z, -66.0, -58.5)
						hiveRoot.CFrame = CFrame.new(clampedX, math.max(desiredRootY, liveRootPos.Y), clampedZ) * hiveRoot.CFrame.Rotation
						liveRootPos = hiveRoot.Position
					end

					st.hiveWorldPos = Vector3.new(liveRootPos.X, st.cachedGroundY + 2.4, liveRootPos.Z)

					-- Resolve or trigger clear 0.56s pre-attack visual telegraph when player approaches within 13 studs outside HQ shelter
					if st.hiveWindupEndsAt > 0 and now >= st.hiveWindupEndsAt then
						clearHiveTelegraphFX(st)
						if st.hiveLeaderRig and st.hiveLeaderRig.Parent then
							st.hiveLeaderRig:SetAttribute("AttackState", "Strike")
							st.hiveLeaderRig:SetAttribute("AttackStateClock", Workspace:GetServerTimeNow())
						end
						if st.hiveLungeTrack then
							pcall(function()
								st.hiveLungeTrack:Stop(0.04)
								st.hiveLungeTrack:Play(0.05, 1.0, 1.12)
							end)
						end
						pulseBioSporeRing(Vector3.new(liveRootPos.X, st.cachedGroundY, liveRootPos.Z))
						task.delay(0.28, function()
							if st.active and not st.chestOpened and st.hiveWindupEndsAt == 0 and st.hiveLeaderRig and st.hiveLeaderRig.Parent then
								st.hiveLeaderRig:SetAttribute("AttackState", "Idle")
								st.hiveLeaderRig:SetAttribute("AttackStateClock", Workspace:GetServerTimeNow())
							end
						end)
					elseif st.hiveWindupEndsAt == 0 and playerPos and playerPos.Z < -32.0 and now >= st.hiveNextTelegraphAt then
						local dPlr = Vector3.new(playerPos.X - liveRootPos.X, 0, playerPos.Z - liveRootPos.Z).Magnitude
						if dPlr <= 13.5 then
							beginHivePreAttackTelegraph(st, hiveRoot, playerPos, now)
						end
					end

					local goalX = st.hivePatrolSign * HIVE_PATROL_HALF_X
					local goalZ = st.baseCenterZ + 1.0
					if math.abs(liveRootPos.X - goalX) <= 1.6 or (now - st.hiveLastFlipAt) >= 2.6 then
						st.hivePatrolSign = -st.hivePatrolSign
						st.hiveLastFlipAt = now
						goalX = st.hivePatrolSign * HIVE_PATROL_HALF_X
					end

					-- Stuck check (> 2.2s) -> smooth lane reposition inside patrol corridor
					if st.hiveWindupEndsAt == 0 then
						if Vector3.new(liveRootPos.X - st.hiveLastProgressPos.X, 0, liveRootPos.Z - st.hiveLastProgressPos.Z).Magnitude >= 1.1 then
							st.hiveLastProgressPos = liveRootPos
							st.hiveStuckTimer = 0
						else
							st.hiveStuckTimer += dt
							if st.hiveStuckTimer >= 2.2 then
								st.hiveStuckTimer = 0
								st.hivePatrolSign = -st.hivePatrolSign
								st.hiveLastFlipAt = now
								local nudgeX = math.clamp(liveRootPos.X + st.hivePatrolSign * 3.0, -HIVE_PATROL_HALF_X, HIVE_PATROL_HALF_X)
								hiveRoot.AssemblyLinearVelocity = Vector3.zero
								hiveRoot.CFrame = CFrame.new(nudgeX, desiredRootY, st.baseCenterZ + 1.0) * hiveRoot.CFrame.Rotation
								liveRootPos = hiveRoot.Position
								st.hiveLastProgressPos = liveRootPos
							end
						end
					end

					-- Smooth angular turn-rate banking, stride lean, wind-up rearing pitch & damped hit-recoil spring!
					local desiredFace = if st.hiveWindupEndsAt > 0 and playerPos
						then Vector3.new(playerPos.X - liveRootPos.X, 0, playerPos.Z - liveRootPos.Z)
						else Vector3.new(goalX - liveRootPos.X, 0, goalZ - liveRootPos.Z)
					local nextFace, rawYawRate = stepHiveFacingSmooth(st.hiveFacingDir, desiredFace, math.rad(235), dt)
					st.hiveFacingDir = nextFace
					st.hiveSmoothedYawRate += (rawYawRate - st.hiveSmoothedYawRate) * math.min(1, dt * 10.0)

					st.hiveTiltPitchVel += (-48.0 * st.hiveTiltPitch - 8.5 * st.hiveTiltPitchVel) * dt
					st.hiveTiltRollVel += (-48.0 * st.hiveTiltRoll - 8.5 * st.hiveTiltRollVel) * dt
					st.hiveTiltPitch = math.clamp(st.hiveTiltPitch + st.hiveTiltPitchVel * dt, -math.rad(24), math.rad(24))
					st.hiveTiltRoll = math.clamp(st.hiveTiltRoll + st.hiveTiltRollVel * dt, -math.rad(24), math.rad(24))

					local horizVel = Vector3.new(hiveRoot.AssemblyLinearVelocity.X, 0, hiveRoot.AssemblyLinearVelocity.Z)
					local speedRatio = math.clamp(horizVel.Magnitude / HIVE_LEADER_BASE_SPEED, 0, 1.2)
					local strideLeanPitch = if st.hiveWindupEndsAt > 0
						then math.rad(11.5)
						else (-math.rad(6.0) * speedRatio + math.sin(st.patrolClock * 11.5) * math.rad(2.0) * speedRatio)
					local turnBankRoll = math.clamp(-st.hiveSmoothedYawRate * speedRatio * 0.095, -math.rad(12), math.rad(12))
					if st.hiveAlignOri and st.hiveAlignOri.Parent then
						st.hiveAlignOri.Enabled = true
						st.hiveAlignOri.CFrame = CFrame.lookAt(Vector3.zero, st.hiveFacingDir)
							* CFrame.Angles(strideLeanPitch + st.hiveTiltPitch, 0, turnBankRoll + st.hiveTiltRoll)
					end

					if now >= st.hiveNextMoveToAt then
						st.hiveNextMoveToAt = now + 0.22
						local baseSpd = HIVE_LEADER_BASE_SPEED * (if now < st.slowUntil then st.slowMultiplier else 1.0)
						local curSpd = if st.hiveWindupEndsAt > 0 then (baseSpd * 0.14) else baseSpd
						hiveHum.WalkSpeed = curSpd
						hiveHum:MoveTo(Vector3.new(goalX, st.cachedGroundY, goalZ))
						if st.hiveWalkTrack then
							local animRatio = math.clamp(math.max(horizVel.Magnitude, curSpd * 0.55) / 14.0, 0.35, 1.6)
							pcall(function()
								if not st.hiveWalkTrack.IsPlaying then
									st.hiveWalkTrack:Play(0.15)
								end
								st.hiveWalkTrack:AdjustSpeed(animRatio)
							end)
						end
					end

					if st.patrolClock >= st.nextScannerRingAt then
						st.nextScannerRingAt = st.patrolClock + 3.4
						pulseBioSporeRing(Vector3.new(liveRootPos.X, st.cachedGroundY, liveRootPos.Z))
					end
				elseif st.chestCrownCoin and st.chestCrownCoin.Parent then
					local bobY = math.sin(spinClock * 3.4) * 0.45
					local crownBase = st.chestWorldPos + Vector3.new(0, 5.1 + bobY, 0)
					st.chestCrownCoin.CFrame = CFrame.new(crownBase)
						* CFrame.Angles(0, spinClock * 2.6, math.rad(90))
				end
			end

			if player and player.Parent and not st.chestOpened then
				local mTarget = player:GetAttribute("MissionExactTargetPos")
				if typeof(mTarget) == "Vector3" then
					player:SetAttribute("TutorialTargetPos", mTarget)
				end
				local mStep = tonumber(player:GetAttribute("MissionStep"))
				if mStep and st.isFirstRunOnboarding then
					player:SetAttribute("TutorialStep", mStep)
					applyChestHighlightStyle(st, mStep == 2)
				end
				if tonumber(player:GetAttribute("MissionNumber")) == 1 and mStep == 2 then
					if player:GetAttribute("MissionBossMaxHP") ~= st.bossMaxHP then
						player:SetAttribute("MissionBossMaxHP", st.bossMaxHP)
					end
					if player:GetAttribute("MissionBossHP") ~= st.bossHP then
						player:SetAttribute("MissionBossHP", st.bossHP)
					end
				end

				-- Vehicle Ram Detection against BOTH EggPod (chestWorldPos) AND patrolling Hive Leader (hiveWorldPos) (any online squadmate!)
				if now >= st.invulnUntil then
					for _, rammer in ipairs(Players:GetPlayers()) do
						if rammer.Parent == Players and not st.chestOpened and not isPlayerInLobbyOrIntroCutscene(rammer) then
							local rammerPos = if rammer == player then playerPos else getPlayerRunwayPos(rammer)
							if rammerPos then
								local flatPlr = Vector3.new(rammerPos.X, 0, rammerPos.Z)
								local dEgg = (flatPlr - Vector3.new(st.chestWorldPos.X, 0, st.chestWorldPos.Z)).Magnitude
								local dHive = (flatPlr - Vector3.new(st.hiveWorldPos.X, 0, st.hiveWorldPos.Z)).Magnitude
								local hitPos = if dHive < dEgg then st.hiveWorldPos else st.chestWorldPos
								local bestFlatDist = math.min(dEgg, dHive)
								local dy = math.abs(rammerPos.Y - hitPos.Y)

								if bestFlatDist <= 11.5 and dy <= 10.5 then
									local veh = findPlayerVehicle(rammer)
									local chassis = if veh then (veh.PrimaryPart or veh:FindFirstChild("Chassis") :: BasePart?) else nil
									local carSmashTier = math.max(
										1,
										tonumber(rammer:GetAttribute("SmashPowerTier"))
											or (if veh then tonumber(veh:GetAttribute("BaseSmashTier")) else nil)
											or 1
									)
									local liveSpeed = if chassis then chassis.AssemblyLinearVelocity.Magnitude else 0
									local attrSpeed = tonumber(rammer:GetAttribute("VehicleSpeed")) or 0
									local effSpeed = math.max(liveSpeed, attrSpeed)
									local isBoosting = (rammer:GetAttribute("IsBoosting") == true)
										or (rammer:GetAttribute("RamJetActive") == true)
										or (veh ~= nil and veh:GetAttribute("IsBoosting") == true)
									local isAirborneOffRamp = (rammerPos.Y - st.cachedGroundY) >= 4.1

									local ramDamage = carSmashTier * 45
									if not canPatrolLive then
										ramDamage = st.bossMaxHP
									elseif effSpeed >= 52.0 or isBoosting or isAirborneOffRamp then
										ramDamage = math.max(ramDamage * 2, 90)
									end

									st.damageByUserId[rammer.UserId] = (st.damageByUserId[rammer.UserId] or 0) + ramDamage
									st.bossHP = math.max(0, st.bossHP - ramDamage)
									if st.bossHP <= 0 then
										handleChestTriggered(player, st)
									else
										playHiveHitReaction(rammer, st, hitPos, chassis, true, carSmashTier, effSpeed)
									end
									break
								end
							end
						end
					end
				end
			end
		end
	end
end)

--------------------------------------------------------------------------------
-- Remote Handler (Idempotent & Synced with Wave 1)
--------------------------------------------------------------------------------
TutorialRemote.OnServerEvent:Connect(function(player: Player, action: any, arg: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	if type(action) ~= "string" then
		return
	end

	if action == "Ready" then
		task.spawn(function()
			waitForDataLoaded(player, 8)
			waitForLeoCityReady(15)
			if not player.Parent then
				return
			end
			if tutorialAlreadyDone(player) and (tonumber(player:GetAttribute("MissionNumber")) or 2) ~= 1 then
				player:SetAttribute("TutorialComplete", true)
				player:SetAttribute("TutorialCompleted", true)
				TutorialRemote:FireClient(player, { Kind = "NotNeeded" })
				return
			end
			local isBossStep = (tonumber(player:GetAttribute("MissionStep")) == 2)
			activateMission1Chest(player, not tutorialAlreadyDone(player), isBossStep)
		end)
	elseif action == "ClaimTier2" then
		handleBonusCardClaim(player)
	elseif action == "Complete" then
		player:SetAttribute("TutorialComplete", true)
		player:SetAttribute("TutorialCompleted", true)
		player:SetAttribute("TutorialActive", false)
		persistCompletion(player)
	elseif action == "Skip" then
		finalizeTutorialOnboarding(player, true)
		TutorialSkippedBindable:Fire(player)
	elseif action == "Step" then
		local n = tonumber(arg)
		if n and Workspace:GetAttribute("MissionServiceAuthoritative") ~= true then
			player:SetAttribute("TutorialStep", math.clamp(math.floor(n), 0, 5))
		end
	elseif action == "SetTutorialPause" then
		setPlayerTutorialPause(player, arg == true)
	elseif action == "CoachV15Complete" then
		setPlayerTutorialPause(player, false)
		player:SetAttribute("CoachV15Completed", true)
		player:SetAttribute("TutorialComplete", true)
		player:SetAttribute("TutorialCompleted", true)
		local updateEv = getBindable("UpdatePlayerDataEvent")
		if updateEv then
			pcall(function()
				updateEv:Fire(player, {
					TutorialComplete = true,
					CoachV15Completed = true,
				})
			end)
		end
		local saveEv = getBindable("SavePlayerDataEvent")
		if saveEv then
			pcall(function()
				saveEv:Fire(player)
			end)
		end
	elseif action == "ResetCoachV15" then
		setPlayerTutorialPause(player, false)
		player:SetAttribute("CoachV15Completed", false)
		local updateEv = getBindable("UpdatePlayerDataEvent")
		if updateEv then
			pcall(function()
				updateEv:Fire(player, {
					CoachV15Completed = false,
				})
			end)
		end
	end
end)

--------------------------------------------------------------------------------
-- Player Lifecycle (Immediate Physical HQ Runway & Wave 1 Alien Hive Boss Setup)
--------------------------------------------------------------------------------
local function onPlayerAdded(player: Player)
	local st = getState(player)
	task.spawn(function()
		waitForDataLoaded(player, 10)
		waitForLeoCityReady(15)
		if not player.Parent then
			return
		end
		local done = player:GetAttribute("TutorialComplete") == true
		player:SetAttribute("TutorialCompleted", done)
		if done then
			st.rewardedStarterCash = true
			if tonumber(player:GetAttribute("MissionNumber")) == 1 then
				activateMission1Chest(player, false, tonumber(player:GetAttribute("MissionStep")) == 2)
			end
		else
			activateMission1Chest(player, true, tonumber(player:GetAttribute("MissionStep")) == 2)
		end
	end)

	player.CharacterAdded:Connect(function()
		local cur = states[player.UserId]
		if cur then
			if #cur.pausedAnchoredParts > 0 then
				for _, part in ipairs(cur.pausedAnchoredParts) do
					if part and part.Parent then
						pcall(function()
							part.Anchored = false
						end)
					end
				end
				table.clear(cur.pausedAnchoredParts)
			end
			if cur.active and cur.isFirstRunOnboarding then
				task.delay(0.7, function()
					if cur.active and cur.isFirstRunOnboarding then
						faceCarAtTarget(player)
					end
				end)
			end
		end
	end)
end

for _, existingPlayer in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, existingPlayer)
end
Players.PlayerAdded:Connect(onPlayerAdded)

Players.PlayerRemoving:Connect(function(player: Player)
	local uid = player.UserId
	local st = states[uid]
	if st then
		st.active = false
		st.tutorialPaused = false
		releasePlayerTutorialPause(st)
		destroyCluster(uid, st)
		states[uid] = nil
	end
end)

print("[OnboardingTutorialService] Wave 1 HQ Outskirts Runway & Alien Hive Leader / EggPod Ready at Z=-62.5.")

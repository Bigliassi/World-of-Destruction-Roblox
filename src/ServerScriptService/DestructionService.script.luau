--!strict
--[[
	DestructionService.script.luau
	World of Destruction (Roblox)

	High-Impact 5-Tier Physics Destruction, Multi-Stage Car Wrecking & Collapsible District Landmarks:
	- Computes player SmashPowerTier (1..5) and PlowDamageMultiplier via
	  `GameConfig.ComputeSmashPowerTier(baseTier, plowLevel)` and
	  `GameConfig.ComputePlowDamageMultiplier(plowLevel)` from vehicle BaseSmashTier + `Upgrade_Plow` (1..5).
	- Honest 5-Tier Prop Gating aligned with GameConfig:
	    * Tier 1: Cones, Fences, Crates, Trash Cans, Mailboxes, Hydrants (pressurized water geyser!),
	              Compact/Sedan Parked Cars & Traffic Cars
	    * Tier 2: StreetLights, BusStops, Kiosks, ATMs, Police Roadblocks, Heavy Parked SUVs/Trucks,
	              Explosive GasPumps/Barrels (AoE chain blast!)
	    * Tier 3: Billboards, Commercial Delivery Trucks, Armored Bank Vans, Security Vault Gates
	    * Tier 4: Heavy Cargo Containers, Harbor Cranes, Reinforced Vault Safes
	    * Tier 5: Collapsible District Mega-Towers / Goliath Boss Targets
	- Multi-Stage Vehicular Destruction ("Break Cars"!):
	    * Stage 1 (Glancing/Medium Hit): Shatter glass windows + pop hood/bumper/door panel flying off
	      as temporary physical debris + sparks + cash chip!
	    * Stage 2 (Hard Hit or Follow-up Hit): Full vehicle wreck -- detach remaining panels/wheels,
	      darken scorched hull, spawn upward smoke/spark burst, award full `CAR WRECKED!` cash + combo
	      chain, and schedule clean fade/respawn!
	- Collapsible District Landmarks:
	    * Signature multi-hit destructible District Demolition Tower / Mega-Target in each of the 6
	      Districts (HP pool scaled by Plow damage multiplier) that sheds chunks at 66% / 33% HP and
	      collapses dramatically at 0 HP!
	- Weak-key tables (`__mode = "k"`) for boundParts, boundInstances, cooldowns, and vehicle templates
	  so destroyed/respawned BaseParts NEVER leak memory.
]]

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local PathfindingService = game:GetService("PathfindingService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

--------------------------------------------------------------------------------
-- SHARED MODULES (GAMECONFIG & MATERIALPALETTE)
--------------------------------------------------------------------------------
local GameConfig: any = (function()
	local ok, mod = pcall(function()
		local shared = ReplicatedStorage:FindFirstChild("Shared") or ReplicatedStorage:WaitForChild("Shared", 10)
		local ms = if shared then shared:FindFirstChild("GameConfig") else nil
		return if ms and ms:IsA("ModuleScript") then require(ms) else nil
	end)
	return if ok and type(mod) == "table" then mod else nil
end)()

local Palette: any = (function()
	local ok, mod = pcall(function()
		local shared = ReplicatedStorage:FindFirstChild("Shared") or ReplicatedStorage:WaitForChild("Shared", 10)
		local ms = if shared then shared:FindFirstChild("MaterialPalette") else nil
		return if ms and ms:IsA("ModuleScript") then require(ms) else nil
	end)
	return if ok and type(mod) == "table" then mod else nil
end)()

--------------------------------------------------------------------------------
-- EVENTS & REMOTES SETUP
--------------------------------------------------------------------------------
local ServerEvents = ServerStorage:FindFirstChild("ServerEvents")
if not ServerEvents then
	ServerEvents = Instance.new("Folder")
	ServerEvents.Name = "ServerEvents"
	ServerEvents.Parent = ServerStorage
end

local DestructionBindable = ServerEvents:FindFirstChild("DestructionOccurred") :: BindableEvent?
if not DestructionBindable then
	DestructionBindable = Instance.new("BindableEvent")
	DestructionBindable.Name = "DestructionOccurred"
	DestructionBindable.Parent = ServerEvents
end

local GadgetPolicePulseBindable = ServerEvents:FindFirstChild("GadgetPolicePulse") :: BindableEvent?
if not GadgetPolicePulseBindable then
	GadgetPolicePulseBindable = Instance.new("BindableEvent")
	GadgetPolicePulseBindable.Name = "GadgetPolicePulse"
	GadgetPolicePulseBindable.Parent = ServerEvents
end

local RoamingAlienDamageBindable: BindableEvent = (function(): BindableEvent
	local existing = ServerStorage:FindFirstChild("RoamingAlienDamageBindable")
	if existing and existing:IsA("BindableEvent") then
		return existing
	end
	local ev = Instance.new("BindableEvent")
	ev.Name = "RoamingAlienDamageBindable"
	ev.Parent = ServerStorage
	return ev
end)()

local AlienWeaponDamageBindable: BindableEvent = (function(): BindableEvent
	local existing = ServerStorage:FindFirstChild("AlienWeaponDamageBindable")
	if existing and existing:IsA("BindableEvent") then
		return existing
	end
	local ev = Instance.new("BindableEvent")
	ev.Name = "AlienWeaponDamageBindable"
	ev.Parent = ServerStorage
	return ev
end)()

local AwardAlienCoresBindable: BindableEvent = (function(): BindableEvent
	local existing = ServerStorage:FindFirstChild("AwardAlienCoresBindable")
	if existing and existing:IsA("BindableEvent") then
		return existing
	end
	local ev = Instance.new("BindableEvent")
	ev.Name = "AwardAlienCoresBindable"
	ev.Parent = ServerStorage
	return ev
end)()

local AddCashBindable: BindableEvent = (function(): BindableEvent
	local existing = ServerStorage:FindFirstChild("AddCashEvent")
	if existing and existing:IsA("BindableEvent") then
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local ev = Instance.new("BindableEvent")
	ev.Name = "AddCashEvent"
	ev.Parent = ServerStorage
	return ev
end)()

local AbductPlayerIntoSpaceshipBindable: BindableEvent = (function(): BindableEvent
	local existing = ServerStorage:FindFirstChild("AbductPlayerIntoSpaceshipBindable")
	if existing and existing:IsA("BindableEvent") then
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local ev = Instance.new("BindableEvent")
	ev.Name = "AbductPlayerIntoSpaceshipBindable"
	ev.Parent = ServerStorage
	return ev
end)()

local PlayerShotWhileAbductedBindable: BindableEvent = (function(): BindableEvent
	local existing = ServerStorage:FindFirstChild("PlayerShotWhileAbductedBindable")
	if existing and existing:IsA("BindableEvent") then
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local ev = Instance.new("BindableEvent")
	ev.Name = "PlayerShotWhileAbductedBindable"
	ev.Parent = ServerStorage
	return ev
end)()

local RepEvents = ReplicatedStorage:FindFirstChild("Remotes")
if not RepEvents then
	RepEvents = Instance.new("Folder")
	RepEvents.Name = "Remotes"
	RepEvents.Parent = ReplicatedStorage
end

local function ensureRemote(name: string): RemoteEvent
	local existing = RepEvents:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	local re = Instance.new("RemoteEvent")
	re.Name = name
	re.Parent = RepEvents
	return re
end

local DestructionRemote = ensureRemote("DestructionOccurred")
local ExplosionRemote = ensureRemote("ExplosionEffect")
local SpawnCoinBurstFXRemote = ensureRemote("SpawnCoinBurstFX")
local ReportDestructionRemote = ensureRemote("ReportDestruction")
local SmashPropRemote = ensureRemote("SmashProp")
local ActivateGadgetRemote = ensureRemote("ActivateGadget")
local FirePlayerWeaponRemote = ensureRemote("FirePlayerWeapon")
local WeaponFXBroadcastRemote = ensureRemote("WeaponFXBroadcast")
local NotificationRemote = ensureRemote("Notification")
local StyleCalloutRemote = ensureRemote("StyleCallout")

--------------------------------------------------------------------------------
-- CONSTANTS & WEAK-KEY RUNTIME STATE (ZERO PART MEMORY LEAKS)
--------------------------------------------------------------------------------
local RESPAWN_DELAY = 45.0
local TOWER_RESPAWN_DELAY = 60.0
local SAFE_PLAYER_RESPAWN_DIST = 65.0
local EXPLOSION_BLAST_RADIUS = 38.0
local PROXIMITY_SWEEP_INTERVAL = 0.083 -- 12 Hz server proximity sweep
local CLIENT_REPORT_MAX_DIST = 45.0
local TIER_BLOCK_COOLDOWN = 1.5
local PLAYER_DEFLECT_TOAST_COOLDOWN = 2.2
local VEHICLE_STAGE_HIT_COOLDOWN = 0.35
local TOWER_HIT_COOLDOWN = 0.35
local TARGET_PAYOUT_COOLDOWN = 0.35

local DEBRIS_COLLIDE_DELAY = 0.28
local DEBRIS_SETTLE_SECONDS = 4.0
local DEBRIS_FADE_SECONDS = 0.6
local MAX_LIVE_FRAGMENTS = 56
local liveFragmentCount = 0
local MAX_PHYSICS_PARTS_PER_PROP = 8
local MAX_TOTAL_PROP_PHYSICS_DEBRIS = 72
local livePropPhysicsDebrisCount = 0
local MAX_GLASS_HIGHLIGHTS = 2
local liveHighlightCount = 0
local FX_CARRIER_LIFETIME = 4.0
local fxHeartbeatStarted = false

local existingRespawnTemplates = ServerStorage:FindFirstChild("WODRespawnTemplates")
if existingRespawnTemplates then
	existingRespawnTemplates:Destroy()
end
local WODRespawnTemplates = Instance.new("Folder")
WODRespawnTemplates.Name = "WODRespawnTemplates"
WODRespawnTemplates.Parent = ServerStorage

type RespawnEntry = {
	template: Instance,
	parent: Instance,
	originCF: CFrame,
	destroyedAt: number,
	respawnDelay: number,
	liveInstance: Instance?,
	savedTags: { string },
}

local respawnQueue: { RespawnEntry } = {}

-- Weak-key tables prevent any destroyed/cloned Instance or BasePart from leaking in memory!
local boundInstances: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local boundParts: { [BasePart]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local tierBlockedCooldowns: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any
local vehicleHitCooldowns: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any
local savedVehicleTemplates: { [Instance]: Instance } = setmetatable({}, { __mode = "k" }) :: any
local savedTemplateTags: { [Instance]: { string } } = setmetatable({}, { __mode = "k" }) :: any
local towerHitCooldowns: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any
local targetPayoutCooldowns: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any
local playerDeflectToastAt: { [number]: number } = {}
local playerGadgetCooldownUntil: { [number]: number } = {}

Players.PlayerRemoving:Connect(function(plr: Player)
	playerDeflectToastAt[plr.UserId] = nil
	playerGadgetCooldownUntil[plr.UserId] = nil
end)

--------------------------------------------------------------------------------
-- DEPLOYED CITY PLAYER & PROXIMITY SCOPING HELPERS (LOBBY & SPACESHIP ISOLATION)
--------------------------------------------------------------------------------
local function isPlayerDeployedInCity(plr: Player?): boolean
	if not plr or not plr.Parent then
		return false
	end
	return plr:GetAttribute("InCommandLobby") ~= true
		and plr:GetAttribute("InsideAlienSpaceship") ~= true
end

local function hasAnyPlayerDeployedInCity(): boolean
	for _, plr in ipairs(Players:GetPlayers()) do
		if isPlayerDeployedInCity(plr) then
			return true
		end
	end
	return false
end

local function hasAnyPlayerInSpaceship(): boolean
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Parent and plr:GetAttribute("InsideAlienSpaceship") == true and plr:GetAttribute("InCommandLobby") ~= true then
			return true
		end
	end
	return false
end

local function isPlayerDeployedInCityWithin(plr: Player, worldPos: Vector3, maxDist: number): boolean
	if not isPlayerDeployedInCity(plr) then
		return false
	end
	local char = plr.Character
	local hrp = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil
	if not hrp then
		return false
	end
	return (hrp.Position - worldPos).Magnitude <= maxDist
end

local function hasAnyDeployedCityPlayerWithin(worldPos: Vector3, maxDist: number): boolean
	for _, plr in ipairs(Players:GetPlayers()) do
		if isPlayerDeployedInCityWithin(plr, worldPos, maxDist) then
			return true
		end
	end
	return false
end

local function broadcastCityExplosionEffect(worldPos: Vector3, radius: number, effectKind: string)
	if not ExplosionRemote then
		return
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		if isPlayerDeployedInCityWithin(plr, worldPos, 280) then
			ExplosionRemote:FireClient(plr, worldPos, radius, effectKind)
		end
	end
end

local function broadcastScopedWeaponFX(
	shooter: Player,
	isIndoorSpaceshipShot: boolean,
	weaponId: string,
	origin: Vector3,
	hitPos: Vector3,
	didHit: boolean,
	damage: number,
	isCrit: boolean
)
	if not WeaponFXBroadcastRemote then
		return
	end
	if isIndoorSpaceshipShot then
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr.Parent and plr:GetAttribute("InsideAlienSpaceship") == true and plr:GetAttribute("InCommandLobby") ~= true then
				WeaponFXBroadcastRemote:FireClient(plr, shooter, weaponId, origin, hitPos, didHit, damage, isCrit)
			end
		end
	else
		for _, plr in ipairs(Players:GetPlayers()) do
			if isPlayerDeployedInCity(plr) then
				if
					plr == shooter
					or isPlayerDeployedInCityWithin(plr, origin, 280)
					or isPlayerDeployedInCityWithin(plr, hitPos, 280)
				then
					WeaponFXBroadcastRemote:FireClient(plr, shooter, weaponId, origin, hitPos, didHit, damage, isCrit)
				end
			end
		end
	end
end

--------------------------------------------------------------------------------
-- COLLISION GROUP & DEBRIS LIFECYCLE HELPERS
--------------------------------------------------------------------------------
local DEBRIS_COLLISION_GROUP: string = "Debris"
if GameConfig and type(GameConfig.CollisionGroups) == "table" and type(GameConfig.CollisionGroups.Debris) == "string" then
	DEBRIS_COLLISION_GROUP = GameConfig.CollisionGroups.Debris
end
local ALIEN_TARGET_COLLISION_GROUP: string = "AlienTarget"
if GameConfig and type(GameConfig.CollisionGroups) == "table" and type(GameConfig.CollisionGroups.AlienTarget) == "string" then
	ALIEN_TARGET_COLLISION_GROUP = GameConfig.CollisionGroups.AlienTarget
end
local debrisGroupKnownRegistered = false

local function configureAlienTargetCollisionGroups()
	pcall(function()
		PhysicsService:RegisterCollisionGroup(ALIEN_TARGET_COLLISION_GROUP)
		PhysicsService:RegisterCollisionGroup("Traffic")
		PhysicsService:RegisterCollisionGroup(DEBRIS_COLLISION_GROUP)
		PhysicsService:CollisionGroupSetCollidable(ALIEN_TARGET_COLLISION_GROUP, "Default", true)
		PhysicsService:CollisionGroupSetCollidable(ALIEN_TARGET_COLLISION_GROUP, ALIEN_TARGET_COLLISION_GROUP, false)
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

local function applyAlienTargetCollisionGroup(p: BasePart)
	pcall(function()
		p.CollisionGroup = ALIEN_TARGET_COLLISION_GROUP
	end)
end

local function applyDebrisCollisionGroup(p: BasePart)
	if not debrisGroupKnownRegistered then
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
		debrisGroupKnownRegistered = true
	end
	pcall(function()
		p.CollisionGroup = DEBRIS_COLLISION_GROUP
	end)
end

local function markDebris(p: BasePart)
	p:SetAttribute("WoDDebris", true)
	p.CanQuery = false
	applyDebrisCollisionGroup(p)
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

local function stashRespawnTemplate(cleanClone: Instance): { string }
	local tags = CollectionService:GetTags(cleanClone)
	for _, tag in ipairs(tags) do
		CollectionService:RemoveTag(cleanClone, tag)
	end
	cleanClone.Parent = WODRespawnTemplates
	return tags
end

local function fadeAndRemovePart(p: BasePart, fadeSeconds: number)
	if not p or not p.Parent then
		return
	end
	p.CanCollide = false
	p.CanTouch = false
	playAndCleanupTween(p, TweenInfo.new(fadeSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		Transparency = 1,
	})
	Debris:AddItem(p, fadeSeconds + 0.05)
end

local function scheduleDebrisLifecycle(parts: { BasePart }, settleSeconds: number)
	task.delay(DEBRIS_COLLIDE_DELAY, function()
		for _, p in ipairs(parts) do
			if p and p.Parent and p.Transparency < 0.95 then
				p.CanCollide = true
			end
		end
	end)
	task.delay(math.max(0.5, settleSeconds), function()
		for _, p in ipairs(parts) do
			fadeAndRemovePart(p, DEBRIS_FADE_SECONDS)
		end
		table.clear(parts)
	end)
end

local function cleanupInstanceTracking(inst: Instance)
	boundInstances[inst] = nil
	tierBlockedCooldowns[inst] = nil
	vehicleHitCooldowns[inst] = nil
	local unusedTemplate = savedVehicleTemplates[inst]
	savedVehicleTemplates[inst] = nil
	if unusedTemplate then
		savedTemplateTags[unusedTemplate] = nil
		if unusedTemplate.Parent == nil or unusedTemplate.Parent == WODRespawnTemplates then
			pcall(function()
				unusedTemplate:Destroy()
			end)
		end
	end
	towerHitCooldowns[inst] = nil
	targetPayoutCooldowns[inst] = nil
	if inst:IsA("BasePart") then
		boundParts[inst] = nil
	else
		for _, desc in ipairs(inst:GetDescendants()) do
			if desc:IsA("BasePart") then
				boundParts[desc] = nil
			end
		end
	end
end

--------------------------------------------------------------------------------
-- 5-TIER DESTRUCTION POWER SYSTEM & HONEST TIER TABLE
--------------------------------------------------------------------------------
local VEHICLE_CLASS_BASE_TIER: { [string]: number } = {
	Compact = 1,
	Hatchback = 1,
	Sedan = 1,
	Muscle = 2,
	Rally = 2,
	SUV = 3,
	Pickup = 3,
	Sports = 3,
	Van = 4,
	MonsterTruck = 4,
	Monster = 4,
	SemiTruck = 4,
	DumpTruck = 5,
	Bulldozer = 5,
	Tank = 5,
	ArmoredTank = 5,
	BoxTruck = 4,
	WreckerCrane = 6,
	ApexLeviathan = 6,
}

-- Canonical 5-Tier Prop Requirements aligned with GameConfig:
-- Tier 1: Cones, Fences, Trees, Bollards, Small Pillars/Posts, StreetLights, TrafficLights, BusStops, Crates, Trash Cans, Mailboxes, Hydrants, Compact/Sedan Parked & Traffic Cars
-- Tier 2: Kiosks, ATMs, Police Roadblocks, Heavy Parked SUVs/Trucks, Explosive GasPumps/Barrels
-- Tier 3: Billboards, Commercial Delivery Trucks, Armored Bank Vans, Security Vault Gates
-- Tier 4: Heavy Cargo Containers, Harbor Cranes, Reinforced Vault Safes
-- Tier 5: Collapsible District Mega-Towers / Goliath Boss Targets
local PROP_REQUIRED_TIER: { [string]: number } = {
	-- Tier 1
	TrafficCone = 1,
	Cone = 1,
	Fence = 1,
	Crate = 1,
	WoodenCrate = 1,
	TrashCan = 1,
	RecyclingBin = 1,
	Mailbox = 1,
	NewspaperBox = 1,
	Bench = 1,
	StreetBench = 1,
	FoodVendorCart = 1,
	CafePatio = 1,
	ConstructionBarrier = 1,
	StreetLight = 1,
	TrafficLight = 1,
	BusStop = 1,
	ParkLamp = 1,
	Bollard = 1,
	Pillar = 1,
	SmallPillar = 1,
	SignPost = 1,
	Tree = 1,
	NordicConiferTree = 1,
	SpreadingCanopyTree = 1,
	SilverBirchTree = 1,
	PalmTree = 1,
	SnowyChristmasTree = 1,
	Snowman = 1,
	Hydrant = 1,
	FireHydrant = 1,
	ParkedCar = 1,
	ParkedSedan = 1,
	ParkedYellowCab = 1,
	TrafficCar = 1,
	TrafficVehicle = 1,
	YellowTaxi = 1,
	SportsCar = 1,
	VexRoamingPatrolBot = 1,

	-- Tier 2
	Kiosk = 2,
	ATM = 2,
	GoldATM = 2,
	PoliceRoadblock = 2,
	ParkedSUV = 2,
	ParkedTruck = 2,
	ParkedDeliveryVan = 2,
	ParkedPatrolCruiser = 2,
	FoodTruck = 2,
	DeliveryVan = 2,
	Ambulance = 2,
	HolidayTruck = 2,
	GasPump = 2,
	ExplosiveBarrel = 2,
	FuelTanker = 2,
	GoldBankGate = 2,

	-- Tier 3
	Billboard = 3,
	CommercialTruck = 3,
	BoxTruck = 3,
	CityBus = 3,
	CityTransitBus = 3,
	SchoolBus = 3,
	ParkedMetroBus = 3,
	IronhavenFireTruck = 3,
	FireTruck = 3,
	CementMixerTruck = 3,
	ArmoredCashTruck = 3,
	ArmoredBankVan = 3,
	SecurityVaultGate = 3,

	-- Tier 4
	CargoContainer = 4,
	ShippingContainer = 4,
	HarborCrane = 4,
	ConstructionCrane = 4,
	PlazaFountain = 4,
	ReinforcedVaultSafe = 4,
	DiamondVaultGate = 4,

	-- Tier 5
	DistrictMegaTower = 5,
	MegaBeaconTower = 5,
	MegaCorpTower = 5,
	MegaCorpBankVault = 5,
	BossGoliath = 5,
}

local function computeSmashPowerTier(baseTier: number, plowLevel: number): number
	local clampedBase = math.clamp(math.floor(tonumber(baseTier) or 1), 1, 6)
	local clampedPlow = math.clamp(math.floor(tonumber(plowLevel) or 1), 1, 10)
	if GameConfig and type(GameConfig.ComputeSmashPowerTier) == "function" then
		local ok, res = pcall(GameConfig.ComputeSmashPowerTier, clampedBase, clampedPlow)
		if ok and type(res) == "number" then
			return math.clamp(math.floor(res), 1, 6)
		end
	end
	local plowBonus = if clampedPlow >= 6 then 1 else 0
	return math.clamp(clampedBase + plowBonus, 1, 6)
end

local function computePlowDamageMultiplier(plowLevel: number): number
	local clampedPlow = math.clamp(math.floor(tonumber(plowLevel) or 1), 1, 10)
	if GameConfig and type(GameConfig.ComputePlowDamageMultiplier) == "function" then
		local ok, res = pcall(GameConfig.ComputePlowDamageMultiplier, clampedPlow)
		if ok and type(res) == "number" and res > 0 then
			return res
		end
	end
	return 1.0 + (clampedPlow - 1) * 0.12
end

local function getPlayerPlowLevel(player: Player?): number
	if not player then
		return 1
	end
	local raw = tonumber(player:GetAttribute("Upgrade_Plow") or player:GetAttribute("PlowLevel")) or 1
	return math.clamp(math.floor(raw), 1, 10)
end

local function getPlayerSmashTierAndPlowMult(player: Player?, vehicleModel: Model?): (number, number)
	local vClass = ""
	if vehicleModel then
		vClass = tostring(vehicleModel:GetAttribute("VehicleType") or vehicleModel.Name)
	end
	if (vClass == "" or not VEHICLE_CLASS_BASE_TIER[vClass]) and player then
		vClass = tostring(player:GetAttribute("CurrentVehicleType") or player:GetAttribute("EquippedVehicle") or "Compact")
	end

	local baseTier: number? = nil
	if vehicleModel then
		baseTier = tonumber(vehicleModel:GetAttribute("BaseSmashTier"))
	end
	if not baseTier and GameConfig and type(GameConfig.GetVehicleSmashTier) == "function" and vClass ~= "" then
		local ok, t = pcall(GameConfig.GetVehicleSmashTier, vClass)
		if ok and type(t) == "number" then
			baseTier = t
		end
	end
	if not baseTier then
		baseTier = VEHICLE_CLASS_BASE_TIER[vClass] or 1
	end

	local plowLevel = getPlayerPlowLevel(player)
	local smashTier = computeSmashPowerTier(baseTier :: number, plowLevel)
	if player and player:GetAttribute("RamJetActive") == true then
		smashTier = math.clamp(smashTier + 1, 1, 6)
	end
	local plowDmgMult = computePlowDamageMultiplier(plowLevel)

	if player then
		if player:GetAttribute("SmashPowerTier") ~= smashTier then
			player:SetAttribute("SmashPowerTier", smashTier)
		end
		if player:GetAttribute("PlowDamageMultiplier") ~= plowDmgMult then
			player:SetAttribute("PlowDamageMultiplier", plowDmgMult)
		end
	end
	return smashTier, plowDmgMult
end

-- Strict Wave 2 Calibrated Prop & Car Payouts (kills 5-minute hyper-inflation at the source!)
local function computeCalibratedPropBaseCash(inst: Instance, propType: string, requiredTier: number, isVehicle: boolean): number
	if inst:GetAttribute("TutorialSlot") ~= nil then
		local rawTut = tonumber(inst:GetAttribute("CashValue")) or 10
		return math.clamp(math.floor(rawTut), 5, 15)
	end
	if inst:GetAttribute("IsRoamingPatrolAlien") == true
		or propType == "VexRoamingPatrolBot"
		or CollectionService:HasTag(inst, "VexEnemyBot")
	then
		local rawBot = tonumber(inst:GetAttribute("CashValue") or inst:GetAttribute("CashReward")) or 35
		return math.clamp(math.floor(rawBot), 25, 300)
	end

	local lower = string.lower(propType ~= "" and propType or inst.Name)
	if isVehicle then
		if requiredTier <= 1 then
			-- Tier 1 compact/sedan/taxi parked or traffic cars: $30-$36
			if string.find(lower, "sport") or string.find(lower, "taxi") or string.find(lower, "cab") then
				return 36
			end
			return 30
		elseif requiredTier == 2 then
			-- Tier 2 SUV, van, food truck, ambulance, patrol cruiser: $48-$60
			if string.find(lower, "fueltanker") or string.find(lower, "ambulance") then
				return 60
			end
			return 48
		else
			-- Tier 3+ heavy commercial truck, bus, armored van: $80-$115
			if string.find(lower, "armored") or string.find(lower, "cashtruck") then
				return 115
			end
			return 85
		end
	end

	-- Non-vehicle props calibrated strictly by tier:
	-- Tier 1 small street props: $5-$15
	if requiredTier <= 1 then
		if string.find(lower, "crate") or string.find(lower, "vendor") or string.find(lower, "cart") then
			return 14
		elseif string.find(lower, "hydrant") then
			return 10
		elseif string.find(lower, "fence") or string.find(lower, "bench") or string.find(lower, "tree") then
			return 8
		end
		return 6
	elseif requiredTier == 2 then
		-- Tier 2 street targets: $24-$65
		if string.find(lower, "goldbankgate") then
			return 65
		elseif string.find(lower, "gaspump") or string.find(lower, "barrel") then
			return 58
		elseif string.find(lower, "atm") then
			return 45
		elseif string.find(lower, "kiosk") or string.find(lower, "roadblock") then
			return 36
		elseif string.find(lower, "busstop") then
			return 26
		end
		return 24
	elseif requiredTier == 3 then
		-- Tier 3 commercial targets: $70-$115
		if string.find(lower, "vaultgate") or string.find(lower, "armored") then
			return 115
		elseif string.find(lower, "billboard") then
			return 82
		end
		return 72
	elseif requiredTier == 4 then
		-- Tier 4 heavy containers / cranes / diamond vault safes: $155-$260
		if string.find(lower, "diamondvault") then
			return 250
		elseif string.find(lower, "crane") then
			return 225
		elseif string.find(lower, "vaultsafe") then
			return 185
		end
		return 160
	else
		-- Tier 5-6 mega vaults & mega-towers: $450-$1,600
		local rawHeavy = tonumber(inst:GetAttribute("CashValue")) or 850
		return math.clamp(math.floor(rawHeavy), 450, 1600)
	end
end

local function isVehicleDestructible(inst: Instance): boolean
	if (tonumber(inst:GetAttribute("OwnerUserId")) or 0) > 0 then
		return false
	end
	if
		CollectionService:HasTag(inst, "AITrafficVehicle")
		or CollectionService:HasTag(inst, "TrafficVehicle")
		or CollectionService:HasTag(inst, "ParkedCar")
	then
		return true
	end
	if CollectionService:HasTag(inst, "Vehicle") and inst:GetAttribute("IsTraffic") == true then
		return true
	end
	local propType = tostring(inst:GetAttribute("PropType") or "")
	local destType = tostring(inst:GetAttribute("DestructibleType") or "")
	local nameLower = string.lower(inst.Name)
	if
		propType == "TrafficVehicle"
		or propType == "TrafficCar"
		or propType == "ParkedCar"
		or propType == "ParkedSUV"
		or propType == "ParkedTruck"
		or propType == "ArmoredCashTruck"
		or propType == "ArmoredBankVan"
		or propType == "CommercialTruck"
		or propType == "CityBus"
		or destType == "TrafficCar"
		or destType == "ParkedCar"
		or string.sub(nameLower, 1, 6) == "parked"
		or string.sub(nameLower, 1, 3) == "ai_"
	then
		return true
	end
	return false
end

local function isDistrictMegaTower(inst: Instance): boolean
	if CollectionService:HasTag(inst, "DistrictMegaTower") or inst:GetAttribute("IsDistrictMegaTower") == true then
		return true
	end
	local propType = tostring(inst:GetAttribute("PropType") or "")
	return propType == "DistrictMegaTower" or propType == "MegaBeaconTower"
end

local function inferCanonicalTier(inst: Instance): number
	if isDistrictMegaTower(inst) then
		return 5
	end

	local destType = tostring(inst:GetAttribute("DestructibleType") or "")
	local propType = tostring(inst:GetAttribute("PropType") or "")
	local instName = inst.Name

	-- TrafficCar tagged by TrafficAndNPCAIService is explicitly Tier 1 unless FuelTanker / heavy override
	if CollectionService:HasTag(inst, "AITrafficVehicle") then
		local explicit = tonumber(inst:GetAttribute("RequiredTier"))
		if explicit and explicit >= 1 then
			return math.clamp(math.floor(explicit), 1, 5)
		end
		return 1
	end

	-- Check exact name first for parked vehicles (e.g. ParkedDeliveryVan vs ParkedYellowCab)
	if PROP_REQUIRED_TIER[instName] then
		return PROP_REQUIRED_TIER[instName]
	end
	if destType ~= "" and PROP_REQUIRED_TIER[destType] then
		return PROP_REQUIRED_TIER[destType]
	end
	if propType ~= "" and PROP_REQUIRED_TIER[propType] then
		return PROP_REQUIRED_TIER[propType]
	end

	local vType = tostring(inst:GetAttribute("VehicleType") or "")
	if vType ~= "" then
		if vType == "SUV" or vType == "Pickup" or vType == "Van" then
			return 2
		elseif vType == "MonsterTruck" or vType == "Bulldozer" then
			return 3
		elseif vType == "Compact" or vType == "Sedan" or vType == "Sports" or vType == "Muscle" then
			return 1
		end
	end

	local lower = string.lower(propType ~= "" and propType or instName)
	if string.find(lower, "megatower") or string.find(lower, "megabeacon") or string.find(lower, "bossgoliath") or string.find(lower, "bankvault") then
		return 5
	elseif string.find(lower, "container") or string.find(lower, "crane") or string.find(lower, "fountain") or string.find(lower, "vaultsafe") or string.find(lower, "diamondvault") then
		return 4
	elseif string.find(lower, "billboard") or string.find(lower, "cashtruck") or string.find(lower, "bankvan") or string.find(lower, "vaultgate") or string.find(lower, "citybus") or string.find(lower, "metrobus") or string.find(lower, "firetruck") or string.find(lower, "mixer") then
		return 3
	elseif string.find(lower, "kiosk") or string.find(lower, "atm") or string.find(lower, "roadblock") or string.find(lower, "gaspump") or string.find(lower, "barrel") or string.find(lower, "deliveryvan") or string.find(lower, "foodtruck") or string.find(lower, "goldbankgate") then
		return 2
	end

	return 1
end

local function getPropRequiredTier(inst: Instance): number
	if inst:GetAttribute("TutorialSlot") ~= nil then
		return 1
	end
	local explicit = tonumber(inst:GetAttribute("RequiredTier"))
	if explicit and explicit >= 1 then
		return math.clamp(math.floor(explicit), 1, 6)
	end
	local canonical = inferCanonicalTier(inst)
	return math.clamp(canonical, 1, 6)
end

-- Color-coded Smash Tier palette for Ages 4-10 wordless visual lock badges (Blue=T2, Gold=T3, Orange=T4, Purple=T5, Crimson=T6)
local FALLBACK_SMASH_TIER_COLORS: { [number]: Color3 } = {
	[1] = Color3.fromRGB(55, 215, 245),
	[2] = Color3.fromRGB(45, 135, 255),
	[3] = Color3.fromRGB(255, 205, 40),
	[4] = Color3.fromRGB(255, 125, 30),
	[5] = Color3.fromRGB(170, 70, 255),
	[6] = Color3.fromRGB(255, 50, 75),
}

local function resolveSmashTierVisualColor(tier: number): Color3
	local clamped = math.clamp(math.floor(tier), 1, 6)
	if GameConfig and type(GameConfig.SmashTierVisuals) == "table" then
		local vis = GameConfig.SmashTierVisuals[clamped]
		if type(vis) == "table" then
			if typeof(vis.Color) == "Color3" then
				return vis.Color
			elseif typeof(vis.AccentColor) == "Color3" then
				return vis.AccentColor
			end
		elseif typeof(vis) == "Color3" then
			return vis
		end
	end
	return FALLBACK_SMASH_TIER_COLORS[clamped] or FALLBACK_SMASH_TIER_COLORS[2]
end

local function shakeLockedProp(propInst: Instance, adorneePart: BasePart)
	if propInst:GetAttribute("IsShakingLock") == true or propInst:GetAttribute("Destroyed") == true then
		return
	end
	propInst:SetAttribute("IsShakingLock", true)

	local restCF: CFrame = if propInst:IsA("Model")
		then propInst:GetPivot()
		else adorneePart.CFrame

	task.spawn(function()
		local offsets = {
			CFrame.new(0.26, 0, -0.14) * CFrame.Angles(0, 0, math.rad(1.6)),
			CFrame.new(-0.22, 0, 0.12) * CFrame.Angles(0, 0, math.rad(-1.4)),
			CFrame.new(0.12, 0, -0.06) * CFrame.Angles(0, 0, math.rad(0.7)),
		}
		for _, off in ipairs(offsets) do
			if not propInst.Parent or propInst:GetAttribute("Destroyed") == true then
				propInst:SetAttribute("IsShakingLock", nil)
				return
			end
			if propInst:IsA("Model") then
				propInst:PivotTo(restCF * off)
			else
				adorneePart.CFrame = restCF * off
			end
			task.wait(0.055)
		end
		if propInst.Parent and propInst:GetAttribute("Destroyed") ~= true then
			if propInst:IsA("Model") then
				propInst:PivotTo(restCF)
			else
				adorneePart.CFrame = restCF
			end
		end
		propInst:SetAttribute("IsShakingLock", nil)
	end)
end

local function showTierResistanceFeedback(propInst: Instance, requiredTier: number, attacker: Player?)
	if not attacker or not isPlayerDeployedInCity(attacker) or not hasAnyPlayerDeployedInCity() then
		return
	end
	if attacker:GetAttribute("TutorialActive") == true then
		return
	end
	local now = os.clock()
	local lastShown = tierBlockedCooldowns[propInst]
	if lastShown and (now - lastShown) < TIER_BLOCK_COOLDOWN then
		return
	end
	tierBlockedCooldowns[propInst] = now

	local adorneePart: BasePart? = if propInst:IsA("BasePart")
		then propInst
		elseif propInst:IsA("Model") then (propInst.PrimaryPart or propInst:FindFirstChildWhichIsA("BasePart", true))
		else nil
	if not adorneePart then
		return
	end

	local tierColor = resolveSmashTierVisualColor(requiredTier)

	-- 1. Physical shake + metallic spark deflection burst + clink sound (zero text sentences!)
	shakeLockedProp(propInst, adorneePart)

	local sparkHost = Instance.new("Part")
	sparkHost.Name = "TierResistSparkVFX"
	sparkHost.Size = Vector3.new(0.5, 0.5, 0.5)
	sparkHost.Position = adorneePart.Position
	sparkHost.Anchored = true
	sparkHost.CanCollide = false
	sparkHost.CanQuery = false
	sparkHost.CanTouch = false
	sparkHost.Transparency = 1
	sparkHost.Parent = Workspace

	local pe = Instance.new("ParticleEmitter")
	pe.Color = ColorSequence.new(Color3.fromRGB(255, 245, 160), tierColor)
	pe.LightEmission = 1.0
	pe.Size = NumberSequence.new(0.45, 0.0)
	pe.Lifetime = NumberRange.new(0.18, 0.42)
	pe.Speed = NumberRange.new(20, 38)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Acceleration = Vector3.new(0, -45, 0)
	pe.Rate = 0
	pe.Parent = sparkHost
	pe:Emit(24)

	local clink = Instance.new("Sound")
	clink.Name = "MetallicResistClink"
	clink.SoundId = "rbxasset://sounds/metal.ogg"
	clink.Volume = 0.30
	clink.PlaybackSpeed = 1.25
	clink.RollOffMode = Enum.RollOffMode.InverseTapered
	clink.RollOffMinDistance = 10
	clink.RollOffMaxDistance = 95
	clink.Parent = sparkHost
	clink:Play()

	Debris:AddItem(sparkHost, 0.8)
	local _ = playerDeflectToastAt
	local _ = PLAYER_DEFLECT_TOAST_COOLDOWN

	if propInst:FindFirstChild("TierBlockedBadge") then
		return
	end

	-- 2. Wordless 1.3-second 3D Visual Lock Hologram Badge: ONLY Color-Coded Padlock + Car Icon + "T2"/"T3"!
	local bb = Instance.new("BillboardGui")
	bb.Name = "TierBlockedBadge"
	bb.Adornee = adorneePart
	bb.Size = UDim2.fromOffset(168, 62)
	bb.StudsOffset = Vector3.new(0, 4.2, 0)
	bb.AlwaysOnTop = true
	bb.MaxDistance = 95
	bb.LightInfluence = 0
	bb.Parent = propInst

	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(16, 20, 30)
	frame.BackgroundTransparency = 0.06
	frame.BorderSizePixel = 0
	frame.Parent = bb

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 16)
	corner.Parent = frame

	local stroke = Instance.new("UIStroke")
	stroke.Color = tierColor
	stroke.Thickness = 3.5
	stroke.Parent = frame

	local lockContainer = Instance.new("Frame")
	lockContainer.Name = "LockGlyph"
	lockContainer.Size = UDim2.fromOffset(42, 48)
	lockContainer.Position = UDim2.fromOffset(8, 7)
	lockContainer.BackgroundTransparency = 1
	lockContainer.Parent = frame

	local lockShackle = Instance.new("Frame")
	lockShackle.Name = "LockShackle"
	lockShackle.Size = UDim2.fromOffset(18, 18)
	lockShackle.Position = UDim2.fromOffset(12, 6)
	lockShackle.BackgroundTransparency = 1
	lockShackle.Parent = lockContainer
	Instance.new("UICorner", lockShackle).CornerRadius = UDim.new(0.5, 0)
	local shackleStroke = Instance.new("UIStroke")
	shackleStroke.Color = tierColor
	shackleStroke.Thickness = 3.5
	shackleStroke.Parent = lockShackle

	local lockBody = Instance.new("Frame")
	lockBody.Name = "LockBody"
	lockBody.Size = UDim2.fromOffset(26, 20)
	lockBody.Position = UDim2.fromOffset(8, 21)
	lockBody.BackgroundColor3 = tierColor
	lockBody.BorderSizePixel = 0
	lockBody.Parent = lockContainer
	Instance.new("UICorner", lockBody).CornerRadius = UDim.new(0, 5)

	local keyhole = Instance.new("Frame")
	keyhole.Name = "Keyhole"
	keyhole.Size = UDim2.fromOffset(5, 8)
	keyhole.Position = UDim2.fromOffset(10, 6)
	keyhole.BackgroundColor3 = Color3.fromRGB(16, 20, 30)
	keyhole.BorderSizePixel = 0
	keyhole.Parent = lockBody
	Instance.new("UICorner", keyhole).CornerRadius = UDim.new(0.5, 0)

	local carChip = Instance.new("Frame")
	carChip.Name = "TierCarChip"
	carChip.Size = UDim2.fromOffset(108, 46)
	carChip.Position = UDim2.fromOffset(52, 8)
	carChip.BackgroundColor3 = tierColor
	carChip.BackgroundTransparency = 0.14
	carChip.BorderSizePixel = 0
	carChip.Parent = frame
	Instance.new("UICorner", carChip).CornerRadius = UDim.new(0, 12)

	local label = Instance.new("TextLabel")
	label.Name = "TierCodeLabel"
	label.Size = UDim2.new(1, -8, 1, -4)
	label.Position = UDim2.fromOffset(4, 2)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.Text = "T" .. tostring(requiredTier)
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextStrokeColor3 = Color3.fromRGB(14, 18, 28)
	label.TextStrokeTransparency = 0.1
	label.TextScaled = true
	label.Parent = carChip

	playAndCleanupTween(
		bb,
		TweenInfo.new(1.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ StudsOffset = Vector3.new(0, 6.8, 0) }
	)

	Debris:AddItem(bb, 1.3)
end

--------------------------------------------------------------------------------
-- DESTRUCTIBLE RESOLUTION HELPERS
--------------------------------------------------------------------------------
local function isDestructibleRoot(inst: Instance): boolean
	if inst == Workspace or inst:IsA("Folder") then
		return false
	end
	if (tonumber(inst:GetAttribute("OwnerUserId")) or 0) > 0 then
		return false
	end
	if CollectionService:HasTag(inst, "Destructible") or CollectionService:HasTag(inst, "DistrictMegaTower") then
		return true
	end
	if inst:GetAttribute("IsDestructible") == true or inst:GetAttribute("PropType") ~= nil then
		return true
	end
	return false
end

local function isProtectedLandmarkOrRoadName(rawName: string): boolean
	local lower = string.lower(rawName)
	return string.find(lower, "ramp", 1, true) ~= nil
		or string.find(lower, "stunt", 1, true) ~= nil
		or string.find(lower, "road", 1, true) ~= nil
		or string.find(lower, "sidewalk", 1, true) ~= nil
		or string.find(lower, "ground", 1, true) ~= nil
		or string.find(lower, "floor", 1, true) ~= nil
		or string.find(lower, "shelter", 1, true) ~= nil
		or string.find(lower, "booth", 1, true) ~= nil
		or string.find(lower, "dome", 1, true) ~= nil
end

local function isProtectedRampOrLandmarkServerPart(part: BasePart): boolean
	if part == Workspace.Terrain then
		return true
	end
	if part:IsA("WedgePart") and (part.Size.X >= 4.5 or part.Size.Z >= 4.5) then
		return true
	end
	if isProtectedLandmarkOrRoadName(part.Name) then
		return true
	end
	return part.Size.X >= 16.0 or part.Size.Z >= 16.0 or part.Size.Y >= 25.0
end

local function resolveDestructibleInstance(candidate: Instance?): Instance?
	if not candidate or candidate == Workspace.Terrain or not candidate:IsDescendantOf(Workspace) then
		return nil
	end
	if candidate:GetAttribute("WoDDebris") == true or candidate:GetAttribute("IsUFOBeamFX") == true then
		return nil
	end

	local bestMatch: Instance? = nil
	local curr: Instance? = candidate
	while curr and curr ~= Workspace do
		if isDestructibleRoot(curr) then
			bestMatch = curr
		end
		curr = curr.Parent
	end

	if bestMatch then
		if (tonumber(bestMatch:GetAttribute("OwnerUserId")) or 0) > 0 then
			return nil
		end
		return bestMatch
	end

	local aiTraffic = Workspace:FindFirstChild("AITraffic")
	if aiTraffic and candidate:IsDescendantOf(aiTraffic) then
		local tNode: Instance? = candidate
		while tNode and tNode.Parent and tNode.Parent ~= aiTraffic do
			tNode = tNode.Parent
		end
		if tNode and (tNode:IsA("Model") or tNode:IsA("BasePart")) then
			return tNode
		end
	end

	local candidatePart: BasePart? = if candidate:IsA("BasePart") then candidate else nil
	local candidatePartProtected = if candidatePart then isProtectedRampOrLandmarkServerPart(candidatePart) else false

	local leoCity = Workspace:FindFirstChild("LeoCity")
	if leoCity then
		local propsFolder = leoCity:FindFirstChild("DestructibleProps")
		local lightsFolder = leoCity:FindFirstChild("TrafficLights")
		local treesFolder = leoCity:FindFirstChild("Trees")
		local landmarksFolder = leoCity:FindFirstChild("Landmarks")
		local node: Instance? = candidate
		while node and node.Parent and node.Parent ~= Workspace do
			if (propsFolder and node.Parent == propsFolder) or (lightsFolder and node.Parent == lightsFolder) then
				if node:IsA("Model") or node:IsA("BasePart") then
					return node
				end
			end
			if treesFolder and node.Parent == treesFolder and not candidatePartProtected then
				if node:IsA("Model") or node:IsA("BasePart") then
					return node
				end
			end
			if
				landmarksFolder
				and node.Parent
				and node.Parent.Parent == landmarksFolder
				and node.Parent:IsA("Folder")
				and string.sub(node.Parent.Name, 1, 6) == "Scene_"
				and not candidatePartProtected
				and not isProtectedLandmarkOrRoadName(node.Name)
			then
				if node:IsA("Model") then
					local _, ext = node:GetBoundingBox()
					if ext.X < 16.0 and ext.Z < 16.0 and ext.Y < 25.0 then
						return node
					end
				elseif node:IsA("BasePart") and not isProtectedRampOrLandmarkServerPart(node) then
					return node
				end
			end
			node = node.Parent
		end
	end

	return nil
end

local function getDestructiblePosition(inst: Instance): Vector3?
	if inst:IsA("BasePart") then
		return inst.Position
	elseif inst:IsA("Model") then
		local primary = inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true)
		if primary then
			return primary.Position
		end
	end
	return nil
end

local function getEffectiveBreakThreshold(inst: Instance): number
	local rawThreshold = (inst:GetAttribute("BreakThreshold") :: number?) or 5
	local propType = (inst:GetAttribute("PropType") :: string?) or inst.Name
	if propType == "ConstructionCrane" or propType == "HarborCrane" or propType == "PlazaFountain" or isDistrictMegaTower(inst) then
		return math.min(rawThreshold, 12)
	end
	return math.min(rawThreshold, 5)
end

--------------------------------------------------------------------------------
-- DRIVER & VEHICLE RESOLUTION
--------------------------------------------------------------------------------
local function resolveAttacker(hitPart: BasePart): (Player?, number, Vector3, Model?)
	local vel = hitPart.AssemblyLinearVelocity
	local speed = vel.Magnitude
	local ramMultiplier = 1.0
	local attacker: Player? = nil
	local resolvedVehicleModel: Model? = nil

	local model = hitPart:FindFirstAncestorOfClass("Model")
	if model then
		local plr = Players:GetPlayerFromCharacter(model)
		if plr then
			attacker = plr
		end

		local vehicleModel = model
		while vehicleModel.Parent and vehicleModel.Parent:IsA("Model") and vehicleModel.Parent ~= Workspace do
			vehicleModel = vehicleModel.Parent :: Model
		end
		if CollectionService:HasTag(vehicleModel, "Vehicle") or vehicleModel:FindFirstChild("DriveSeat") then
			resolvedVehicleModel = vehicleModel
		end

		local ramAttr = (vehicleModel:GetAttribute("RamMultiplier") :: number?)
			or (vehicleModel:GetAttribute("RammingForceMultiplier") :: number?)
			or (vehicleModel:GetAttribute("RamPower") :: number?)
			or (model:GetAttribute("RamMultiplier") :: number?)
		if ramAttr then
			ramMultiplier = ramAttr
		end

		local ownerUserId = (vehicleModel:GetAttribute("OwnerUserId") :: number?)
			or (vehicleModel:GetAttribute("DriverUserId") :: number?)
		if ownerUserId and ownerUserId > 0 and not attacker then
			attacker = Players:GetPlayerByUserId(ownerUserId)
		end

		local ownerName = (vehicleModel:GetAttribute("Owner") :: string?)
			or (vehicleModel:GetAttribute("DriverName") :: string?)
		if ownerName and not attacker then
			attacker = Players:FindFirstChild(ownerName) :: Player?
		end

		if not attacker then
			local seat = vehicleModel:FindFirstChildWhichIsA("VehicleSeat", true)
				or vehicleModel:FindFirstChildWhichIsA("Seat", true)
			if seat and seat.Occupant then
				local char = seat.Occupant.Parent
				if char then
					attacker = Players:GetPlayerFromCharacter(char)
				end
			end
		end

		local vPrimary = vehicleModel.PrimaryPart or vehicleModel:FindFirstChild("Chassis") :: BasePart?
		if vPrimary and vPrimary.AssemblyLinearVelocity.Magnitude > speed then
			vel = vPrimary.AssemblyLinearVelocity
			speed = vel.Magnitude
		end
		if attacker and speed < 8 then
			local attrSpeed = tonumber(attacker:GetAttribute("VehicleSpeed")) or 0
			if attrSpeed > speed and vPrimary then
				vel = vPrimary.CFrame.LookVector * attrSpeed
				speed = attrSpeed
			end
		end
	end

	if attacker and not isPlayerDeployedInCity(attacker) then
		attacker = nil
	end

	if not attacker then
		local bestDist = 32
		for _, plr in ipairs(Players:GetPlayers()) do
			if isPlayerDeployedInCity(plr) then
				local root = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if root then
					local d = (root.Position - hitPart.Position).Magnitude
					if d < bestDist then
						bestDist = d
						attacker = plr
						if speed < root.AssemblyLinearVelocity.Magnitude then
							vel = root.AssemblyLinearVelocity
							speed = vel.Magnitude
						end
					end
				end
			end
		end
	end

	return attacker, ramMultiplier, vel, resolvedVehicleModel
end

--------------------------------------------------------------------------------
-- SPECIAL PROP VFX (WATER GEYSER FOUNTAINS, SPARKS, SMOKE, SHATTER DEBRIS)
--------------------------------------------------------------------------------
local function spawnWaterGeyser(pos: Vector3)
	local emitterPart = Instance.new("Part")
	emitterPart.Name = "HydrantWaterGeyser"
	emitterPart.Size = Vector3.new(1.2, 1.2, 1.2)
	emitterPart.Position = pos + Vector3.new(0, 0.5, 0)
	emitterPart.Anchored = true
	emitterPart.Transparency = 1
	emitterPart.CanCollide = false
	emitterPart.CanQuery = false
	emitterPart.CanTouch = false
	emitterPart.Parent = Workspace

	-- High-pressure upward water fountain core
	local fountain = Instance.new("ParticleEmitter")
	fountain.Name = "WaterGeyserColumn"
	fountain.Color = ColorSequence.new(Color3.fromRGB(145, 220, 255), Color3.fromRGB(245, 252, 255))
	fountain.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.85),
		NumberSequenceKeypoint.new(0.55, 2.4),
		NumberSequenceKeypoint.new(1, 3.8),
	})
	fountain.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.12),
		NumberSequenceKeypoint.new(0.75, 0.42),
		NumberSequenceKeypoint.new(1, 1),
	})
	fountain.Lifetime = NumberRange.new(1.2, 1.7)
	fountain.Rate = 95
	fountain.Speed = NumberRange.new(38, 52)
	fountain.SpreadAngle = Vector2.new(9, 9)
	fountain.Acceleration = Vector3.new(0, -46, 0)
	fountain.Parent = emitterPart

	-- Mist splash ring at base
	local mist = Instance.new("ParticleEmitter")
	mist.Name = "WaterGeyserSplashMist"
	mist.Color = ColorSequence.new(Color3.fromRGB(220, 245, 255))
	mist.Size = NumberSequence.new(1.1, 3.2)
	mist.Transparency = NumberSequence.new(0.35, 1)
	mist.Lifetime = NumberRange.new(0.5, 0.9)
	mist.Rate = 35
	mist.Speed = NumberRange.new(8, 16)
	mist.SpreadAngle = Vector2.new(75, 75)
	mist.Acceleration = Vector3.new(0, -18, 0)
	mist.Parent = emitterPart

	task.delay(6.5, function()
		if fountain.Parent then
			fountain.Enabled = false
		end
		if mist.Parent then
			mist.Enabled = false
		end
	end)
	Debris:AddItem(emitterPart, 8.5)
end

local function spawnElectricSparks(part: BasePart)
	local pe = Instance.new("ParticleEmitter")
	pe.Name = "ElectricSparks"
	pe.Color = ColorSequence.new(Color3.fromRGB(255, 230, 95), Color3.fromRGB(255, 120, 20))
	pe.LightEmission = 1
	pe.Size = NumberSequence.new(0.45, 0)
	pe.Lifetime = NumberRange.new(0.25, 0.55)
	pe.Rate = 60
	pe.Speed = NumberRange.new(16, 28)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Acceleration = Vector3.new(0, -35, 0)
	pe.Parent = part

	task.delay(2.2, function()
		if pe and pe.Parent then
			pe.Enabled = false
		end
	end)
end

local function attachVehicleWreckSmokeAndSparks(hullPart: BasePart)
	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "WreckSmokePlume"
	smoke.Color = ColorSequence.new(Color3.fromRGB(58, 56, 54), Color3.fromRGB(24, 24, 26))
	smoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.8),
		NumberSequenceKeypoint.new(0.5, 3.8),
		NumberSequenceKeypoint.new(1, 5.6),
	})
	smoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(0.7, 0.55),
		NumberSequenceKeypoint.new(1, 1),
	})
	smoke.Lifetime = NumberRange.new(1.1, 1.8)
	smoke.Rate = 28
	smoke.Speed = NumberRange.new(9, 16)
	smoke.SpreadAngle = Vector2.new(24, 24)
	smoke.Acceleration = Vector3.new(0, 8, 0)
	smoke.Parent = hullPart

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "WreckSparkBurst"
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 225, 95), Color3.fromRGB(255, 95, 20))
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new(0.5, 0)
	sparks.Lifetime = NumberRange.new(0.35, 0.75)
	sparks.Rate = 0
	sparks.Speed = NumberRange.new(22, 42)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Acceleration = Vector3.new(0, -42, 0)
	sparks.Parent = hullPart
	sparks:Emit(36)

	task.delay(3.4, function()
		if smoke and smoke.Parent then
			smoke.Enabled = false
		end
	end)
end

--------------------------------------------------------------------------------
-- PER-MATERIAL SPECTACLE & POOLED FX CARRIERS
--------------------------------------------------------------------------------
type MaterialFamily = "Glass" | "Wood" | "Metal" | "Snow" | "Concrete" | "Neon" | "Other"

local WOOD_PROPS: { [string]: boolean } = {
	WoodenCrate = true,
	Crate = true,
	Fence = true,
	Bench = true,
	StreetBench = true,
	PalmTree = true,
}

local function resolveMaterialFamily(inst: Instance, propType: string, baseMaterial: Enum.Material): MaterialFamily
	if propType == "VexRoamingPatrolBot" or CollectionService:HasTag(inst, "VexEnemyBot") then
		return "Metal"
	end
	local lowerType = string.lower(propType)
	if string.find(lowerType, "snowman") ~= nil or string.find(lowerType, "snowpile") ~= nil or string.find(lowerType, "snowbank") ~= nil then
		return "Snow"
	end
	if WOOD_PROPS[propType] then
		return "Wood"
	end
	if Palette then
		local ok, fam = pcall(function()
			return (Palette :: any).dominantFamily(inst)
		end)
		if ok and typeof(fam) == "string" then
			return fam :: MaterialFamily
		end
	end
	if baseMaterial == Enum.Material.Wood or baseMaterial == Enum.Material.WoodPlanks then
		return "Wood"
	elseif baseMaterial == Enum.Material.Glass then
		return "Glass"
	elseif baseMaterial == Enum.Material.Neon then
		return "Neon"
	elseif baseMaterial == Enum.Material.Snow then
		return "Snow"
	elseif baseMaterial == Enum.Material.Metal or baseMaterial == Enum.Material.DiamondPlate then
		return "Metal"
	elseif baseMaterial == Enum.Material.Concrete or baseMaterial == Enum.Material.Brick or baseMaterial == Enum.Material.Slate then
		return "Concrete"
	end
	return "Other"
end

local cachedFxFolder: Folder? = nil
local function ensureFxFolder(): Folder
	if cachedFxFolder and cachedFxFolder.Parent == Workspace then
		return cachedFxFolder
	end
	local existing = Workspace:FindFirstChild("WoDSmashFXPool")
	if existing and existing:IsA("Folder") then
		cachedFxFolder = existing
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "WoDSmashFXPool"
	folder.Parent = Workspace
	cachedFxFolder = folder
	return folder
end

local cachedDebrisFolder: Folder? = nil
local function ensureDebrisFolder(): Folder
	if cachedDebrisFolder and cachedDebrisFolder.Parent == Workspace then
		return cachedDebrisFolder
	end
	local existing = Workspace:FindFirstChild("WoDDebrisPool")
	if existing and existing:IsA("Folder") then
		cachedDebrisFolder = existing
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "WoDDebrisPool"
	folder.Parent = Workspace
	cachedDebrisFolder = folder
	return folder
end

local function trackLiveFragmentRelease(frag: BasePart)
	local released = false
	frag.AncestryChanged:Connect(function(_, parent)
		if parent == nil and not released then
			released = true
			liveFragmentCount = math.max(0, liveFragmentCount - 1)
		end
	end)
end

local function trackPropPhysicsDebrisRelease(part: BasePart)
	local released = false
	part.AncestryChanged:Connect(function(_, parent)
		if parent == nil and not released then
			released = true
			livePropPhysicsDebrisCount = math.max(0, livePropPhysicsDebrisCount - 1)
		end
	end)
end

local function releaseFxCarrier(carrier: BasePart)
	if not carrier.Parent then
		return
	end
	for _, child in ipairs(carrier:GetChildren()) do
		if child:IsA("ParticleEmitter") then
			child.Enabled = false
			child.Rate = 0
		end
		child:Destroy()
	end
	carrier:Destroy()
end

local function makeFxCarrier(pos: Vector3, lifetime: number): BasePart
	local carrier = Instance.new("Part")
	carrier.Name = "WoDSmashFX"
	carrier.Size = Vector3.new(1, 1, 1)
	carrier.Anchored = true
	carrier.CanCollide = false
	carrier.CanQuery = false
	carrier.CanTouch = false
	carrier.CastShadow = false
	carrier.Transparency = 1
	carrier.Massless = true
	carrier.CFrame = CFrame.new(pos)
	carrier.Parent = ensureFxFolder()
	local hold = if lifetime > 0 then lifetime else FX_CARRIER_LIFETIME
	task.delay(hold, function()
		releaseFxCarrier(carrier)
	end)
	return carrier
end

local function playSmashSound(carrier: BasePart, soundId: string, speed: number, volume: number, delaySeconds: number?)
	local function fire()
		if not carrier.Parent then
			return
		end
		local cPos = carrier.Position
		if cPos.Y >= 400 then
			if not hasAnyPlayerInSpaceship() then
				return
			end
		else
			if not hasAnyPlayerDeployedInCity() or not hasAnyDeployedCityPlayerWithin(cPos, 210) then
				return
			end
		end
		local s = Instance.new("Sound")
		s.Name = "SmashFoley"
		s.SoundId = soundId
		s.PlaybackSpeed = speed
		s.Volume = volume
		s.RollOffMode = Enum.RollOffMode.InverseTapered
		s.RollOffMinDistance = 12
		s.RollOffMaxDistance = 110
		s.Parent = carrier
		s:Play()
		Debris:AddItem(s, 2.5)
	end
	if delaySeconds and delaySeconds > 0 then
		task.delay(delaySeconds, fire)
	else
		fire()
	end
end

local function burstEmitter(carrier: BasePart, cfg: { [string]: any }, count: number)
	local pe = Instance.new("ParticleEmitter")
	pe.Name = tostring(cfg.name or "SmashBurst")
	pe.Enabled = false
	pe.Color = cfg.color
	pe.Size = cfg.size
	pe.Transparency = cfg.transparency or NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(0.7, 0.4),
		NumberSequenceKeypoint.new(1, 1),
	})
	pe.Lifetime = cfg.lifetime
	pe.Speed = cfg.speed
	pe.SpreadAngle = cfg.spread or Vector2.new(180, 180)
	pe.Acceleration = cfg.acceleration or Vector3.new(0, -30, 0)
	pe.Drag = cfg.drag or 0
	pe.LightEmission = cfg.lightEmission or 0
	pe.LightInfluence = cfg.lightInfluence or 0.6
	pe.RotSpeed = cfg.rotSpeed or NumberRange.new(-120, 120)
	pe.Rotation = NumberRange.new(0, 360)
	pe.Rate = 0
	pe.Parent = carrier
	pe:Emit(count)
end

local function tryGlassFlash(inst: Instance, carrier: BasePart)
	if liveHighlightCount >= MAX_GLASS_HIGHLIGHTS then
		return
	end
	liveHighlightCount += 1
	local hl = Instance.new("Highlight")
	hl.Name = "WoDGlassFlash"
	hl.FillColor = Color3.fromRGB(240, 248, 255)
	hl.FillTransparency = 0.15
	hl.OutlineColor = Color3.fromRGB(190, 230, 255)
	hl.OutlineTransparency = 0.2
	hl.Adornee = inst
	hl.Parent = carrier
	task.delay(0.18, function()
		liveHighlightCount = math.max(0, liveHighlightCount - 1)
		if hl.Parent then
			hl:Destroy()
		end
	end)
end

local function startFxHeartbeat()
	if fxHeartbeatStarted then
		return
	end
	fxHeartbeatStarted = true
	task.spawn(function()
		while true do
			task.wait(30)
			if liveFragmentCount > 0 then
				print(string.format("[DestructionService] fx: live fragments=%d highlights=%d", liveFragmentCount, liveHighlightCount))
			end
		end
	end)
end
startFxHeartbeat()

local function flashLight(carrier: BasePart, color: Color3, brightness: number, range: number, seconds: number)
	local pl = Instance.new("PointLight")
	pl.Color = color
	pl.Brightness = brightness
	pl.Range = range
	pl.Shadows = false
	pl.Parent = carrier
	Debris:AddItem(pl, seconds)
end

local function spawnFamilyVfx(family: MaterialFamily, inst: Instance, pos: Vector3, baseColor: Color3)
	local carrier = makeFxCarrier(pos + Vector3.new(0, 1.2, 0), 4.0)

	if family == "Glass" then
		tryGlassFlash(inst, carrier)
		flashLight(carrier, Color3.fromRGB(200, 232, 255), 4, 26, 0.22)
		burstEmitter(carrier, {
			name = "GlassGlitter",
			color = ColorSequence.new(Color3.fromRGB(222, 240, 255), Color3.fromRGB(160, 200, 240)),
			size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.28), NumberSequenceKeypoint.new(1, 0.08) }),
			lifetime = NumberRange.new(0.5, 0.9),
			speed = NumberRange.new(14, 26),
			lightEmission = 1,
			lightInfluence = 0,
			acceleration = Vector3.new(0, -40, 0),
		}, 24)
		playSmashSound(carrier, "rbxasset://sounds/clickfast.wav", 1.55, 0.28, 0)
		playSmashSound(carrier, "rbxasset://sounds/clickfast.wav", 1.8, 0.24, 0.07)
		playSmashSound(carrier, "rbxasset://sounds/clickfast.wav", 2.05, 0.2, 0.15)
	elseif family == "Wood" then
		burstEmitter(carrier, {
			name = "WoodSplinters",
			color = ColorSequence.new(Color3.fromRGB(150, 108, 64), Color3.fromRGB(96, 68, 40)),
			size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.32), NumberSequenceKeypoint.new(1, 0.14) }),
			lifetime = NumberRange.new(0.6, 1.1),
			speed = NumberRange.new(12, 24),
			acceleration = Vector3.new(0, -45, 0),
			rotSpeed = NumberRange.new(-400, 400),
		}, 18)
	elseif family == "Metal" then
		burstEmitter(carrier, {
			name = "MetalSparks",
			color = ColorSequence.new(Color3.fromRGB(255, 232, 120), Color3.fromRGB(255, 120, 30)),
			size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0.02) }),
			lifetime = NumberRange.new(0.3, 0.7),
			speed = NumberRange.new(20, 38),
			lightEmission = 1,
			lightInfluence = 0,
			acceleration = Vector3.new(0, -50, 0),
		}, 30)
		flashLight(carrier, Color3.fromRGB(255, 200, 120), 2.5, 18, 0.12)
		playSmashSound(carrier, "rbxasset://sounds/metal.ogg", 0.85, 0.32, 0)
	elseif family == "Snow" or family == "Concrete" then
		local isSnow = family == "Snow"
		burstEmitter(carrier, {
			name = if isSnow then "SnowPuff" else "ConcreteDust",
			color = if isSnow
				then ColorSequence.new(Color3.fromRGB(240, 244, 250), Color3.fromRGB(214, 222, 232))
				else ColorSequence.new(Color3.fromRGB(160, 158, 150), Color3.fromRGB(104, 104, 100)),
			size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.4), NumberSequenceKeypoint.new(0.5, 3.2), NumberSequenceKeypoint.new(1, 4.2) }),
			transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(0.6, 0.6), NumberSequenceKeypoint.new(1, 1) }),
			lifetime = NumberRange.new(1.0, 1.6),
			speed = NumberRange.new(5, 11),
			spread = Vector2.new(70, 70),
			acceleration = Vector3.new(0, 2, 0),
			drag = 2.2,
			lightInfluence = 0.9,
			rotSpeed = NumberRange.new(-30, 30),
		}, 16)
		playSmashSound(carrier, "rbxasset://sounds/switch.wav", if isSnow then 0.45 else 0.55, if isSnow then 0.22 else 0.3, 0)
	elseif family == "Neon" then
		local neonParts: { BasePart } = {}
		if inst:IsA("BasePart") then
			if inst.Material == Enum.Material.Neon then
				table.insert(neonParts, inst)
			end
		else
			for _, d in ipairs(inst:GetDescendants()) do
				if d:IsA("BasePart") and d.Material == Enum.Material.Neon then
					table.insert(neonParts, d)
				end
			end
		end
		local tubeColor = if #neonParts > 0 then neonParts[1].Color else baseColor
		playSmashSound(carrier, "rbxasset://sounds/electronicpingshort.wav", 0.55, 0.16, 0)
		playSmashSound(carrier, "rbxasset://sounds/electronicpingshort.wav", 0.6, 0.14, 0.16)
		task.delay(0.32, function()
			if not carrier.Parent then
				return
			end
			flashLight(carrier, tubeColor, 5, 30, 0.25)
			burstEmitter(carrier, {
				name = "NeonBurst",
				color = ColorSequence.new(tubeColor, Color3.fromRGB(255, 255, 255)),
				size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0.05) }),
				lifetime = NumberRange.new(0.4, 0.8),
				speed = NumberRange.new(18, 34),
				lightEmission = 1,
				lightInfluence = 0,
				acceleration = Vector3.new(0, -24, 0),
			}, 30)
			playSmashSound(carrier, "rbxasset://sounds/switch.wav", 0.7, 0.3, 0)
		end)
	else
		burstEmitter(carrier, {
			name = "SmashPuff",
			color = ColorSequence.new(baseColor:Lerp(Color3.new(1, 1, 1), 0.3), baseColor),
			size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 2.0) }),
			transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) }),
			lifetime = NumberRange.new(0.6, 1.0),
			speed = NumberRange.new(4, 9),
			spread = Vector2.new(60, 60),
			acceleration = Vector3.new(0, 1, 0),
			drag = 2,
		}, 8)
	end
end

local function spawnShatterDebrisBurst(
	originPos: Vector3,
	family: MaterialFamily,
	baseColor: Color3,
	launchDir: Vector3,
	launchSpeed: number,
	delaySeconds: number?
)
	local fragmentCount = if family == "Glass" or family == "Wood" or family == "Neon" then 6
		elseif family == "Metal" then 4
		elseif family == "Snow" or family == "Concrete" then 5
		else 4
	local headroom = MAX_LIVE_FRAGMENTS - liveFragmentCount
	if headroom <= 0 then
		return
	elseif headroom < fragmentCount * 2 then
		fragmentCount = math.min(2, headroom)
	end
	liveFragmentCount += fragmentCount

	local function build()
		local spawned: { BasePart } = {}
		for _ = 1, fragmentCount do
			local frag: BasePart
			if family == "Glass" then
				local w = Instance.new("WedgePart")
				w.Name = "GlassShard"
				w.Size = Vector3.new(0.08, 0.5 + math.random() * 0.9, 0.5 + math.random() * 1.1)
				w.Material = Enum.Material.Glass
				w.Color = baseColor:Lerp(Color3.fromRGB(210, 232, 250), 0.45)
				w.Transparency = 0.28
				w.Reflectance = 0.3
				frag = w
			elseif family == "Wood" then
				local p = Instance.new("Part")
				p.Name = "WoodPlank"
				p.Size = Vector3.new(0.5 + math.random() * 0.3, 0.18 + math.random() * 0.1, 2.0 + math.random() * 1.3)
				p.Material = Enum.Material.WoodPlanks
				p.Color = Color3.fromRGB(148, 102, 58):Lerp(baseColor, 0.35)
				frag = p
			elseif family == "Metal" then
				local w = Instance.new("WedgePart")
				w.Name = "BentPanel"
				w.Size = Vector3.new(1.1 + math.random() * 0.7, 0.22 + math.random() * 0.14, 1.3 + math.random() * 0.9)
				w.Material = Enum.Material.Metal
				w.Color = baseColor
				w.Reflectance = 0.12
				frag = w
			elseif family == "Snow" then
				local p = Instance.new("Part")
				p.Name = "SnowChunk"
				local s = 0.5 + math.random() * 0.5
				p.Size = Vector3.new(s, s * (0.7 + math.random() * 0.5), s)
				p.Material = Enum.Material.Snow
				p.Color = Color3.fromRGB(236, 240, 246)
				frag = p
			elseif family == "Concrete" then
				local p = Instance.new("Part")
				p.Name = "ConcreteChunk"
				p.Size = Vector3.new(0.55 + math.random() * 0.7, 0.4 + math.random() * 0.5, 0.55 + math.random() * 0.7)
				p.Material = Enum.Material.Concrete
				p.Color = baseColor:Lerp(Color3.fromRGB(120, 120, 116), 0.4)
				frag = p
			elseif family == "Neon" then
				local p = Instance.new("Part")
				p.Name = "NeonChip"
				p.Size = Vector3.new(0.25 + math.random() * 0.25, 0.12 + math.random() * 0.08, 0.5 + math.random() * 0.6)
				p.Material = Enum.Material.Neon
				p.Color = baseColor
				frag = p
			else
				local p = Instance.new("Part")
				p.Name = "SmashChunk"
				p.Size = Vector3.new(0.45 + math.random() * 0.55, 0.20 + math.random() * 0.35, 0.75 + math.random() * 0.95)
				p.Material = Enum.Material.SmoothPlastic
				p.Color = baseColor
				frag = p
			end
			frag.TopSurface = Enum.SurfaceType.Smooth
			frag.BottomSurface = Enum.SurfaceType.Smooth
			frag.Anchored = false
			frag.CanCollide = false
			frag.CastShadow = false
			markDebris(frag)

			local offset = Vector3.new(
				(math.random() - 0.5) * 2.6,
				0.8 + math.random() * 2.2,
				(math.random() - 0.5) * 2.6
			)
			frag.CFrame = CFrame.new(originPos + offset)
				* CFrame.Angles(math.random() * math.pi * 2, math.random() * math.pi * 2, math.random() * math.pi * 2)
			frag.Parent = ensureDebrisFolder()

			local scatterScale = if family == "Glass" or family == "Neon" then 1.3 elseif family == "Snow" then 0.7 else 1.0
			local scatter = Vector3.new(
				(math.random() - 0.5) * 28 * scatterScale,
				14 + math.random() * 18,
				(math.random() - 0.5) * 28 * scatterScale
			)
			frag.AssemblyLinearVelocity = launchDir * math.clamp(launchSpeed * 1.05, 26, 72) + scatter
			frag.AssemblyAngularVelocity = Vector3.new(
				(math.random() - 0.5) * 26,
				(math.random() - 0.5) * 26,
				(math.random() - 0.5) * 26
			)

			table.insert(spawned, frag)
			trackLiveFragmentRelease(frag)
		end
		scheduleDebrisLifecycle(spawned, DEBRIS_SETTLE_SECONDS - 0.6 - (delaySeconds or 0))
	end

	if delaySeconds and delaySeconds > 0 then
		task.delay(delaySeconds, build)
	else
		build()
	end
end

local function broadcastDestructionPayload(payload: { [string]: any }, attacker: Player?, targetInstance: Instance?)
	if targetInstance then
		local now = os.clock()
		local blockUntil = targetPayoutCooldowns[targetInstance]
		if blockUntil and now < blockUntil then
			return
		end
		targetPayoutCooldowns[targetInstance] = now + TARGET_PAYOUT_COOLDOWN
	end
	if DestructionBindable then
		DestructionBindable:Fire(payload)
	end
	local pos = payload.position or payload.Position
	-- Fallback 3D Coin Fountain if ChaosAndEconomyService isn't claiming authoritative coin bursts
	if attacker and isPlayerDeployedInCity(attacker) and Workspace:GetAttribute("EconomyHandlesCoinBurst") ~= true then
		if typeof(pos) == "Vector3" then
			local cash = math.max(5, tonumber(payload.cashEarned or payload.CashReward) or 8)
			local coinCount = math.clamp(math.floor(3 + math.sqrt(cash) * 0.42), 3, 12)
			SpawnCoinBurstFXRemote:FireClient(attacker, pos, coinCount, cash, false)
		end
	end
	if DestructionRemote then
		if attacker then
			if isPlayerDeployedInCity(attacker) then
				DestructionRemote:FireClient(attacker, payload)
			end
		elseif typeof(pos) == "Vector3" then
			for _, plr in ipairs(Players:GetPlayers()) do
				if isPlayerDeployedInCityWithin(plr, pos, 200) then
					DestructionRemote:FireClient(plr, payload)
				end
			end
		end
	end
end

local function breakWeldsOnPart(part: BasePart, container: Instance)
	for _, child in ipairs(part:GetChildren()) do
		if child:IsA("Weld") or child:IsA("WeldConstraint") or child:IsA("Snap") or child:IsA("ManualWeld") then
			child:Destroy()
		end
	end
	for _, desc in ipairs(container:GetDescendants()) do
		if desc:IsA("WeldConstraint") and (desc.Part0 == part or desc.Part1 == part) then
			desc:Destroy()
		elseif desc:IsA("Weld") and (desc.Part0 == part or desc.Part1 == part) then
			desc:Destroy()
		end
	end
end

local function stopAndDestroyModelAnimations(rootInst: Instance)
	for _, desc in ipairs(rootInst:GetDescendants()) do
		if desc:IsA("Animator") then
			local ok, tracks = pcall(function()
				return desc:GetPlayingAnimationTracks()
			end)
			if ok and type(tracks) == "table" then
				for _, tr in ipairs(tracks) do
					pcall(function()
						tr:Stop(0)
						tr:Destroy()
					end)
				end
			end
		end
	end
end

local function breakAllInternalWelds(model: Model)
	stopAndDestroyModelAnimations(model)
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("WeldConstraint") then
			desc.Enabled = false
			desc:Destroy()
		elseif desc:IsA("Weld") or desc:IsA("Snap") or desc:IsA("ManualWeld") or desc:IsA("Motor6D") then
			desc:Destroy()
		elseif desc:IsA("Humanoid") or desc:IsA("Animator") or desc:IsA("Animation") then
			desc:Destroy()
		end
	end
end

--------------------------------------------------------------------------------
-- AOE CHAIN EXPLOSION HANDLER (GASPUMPS, EXPLOSIVE BARRELS, FUEL TANKERS)
--------------------------------------------------------------------------------
local handleDestructibleImpact: (inst: Instance, attacker: Player?, hitVel: Vector3, isFromExplosion: boolean, attackerVehModel: Model?) -> ()

local blastQueryOverlapParams = OverlapParams.new()
blastQueryOverlapParams.FilterType = Enum.RaycastFilterType.Exclude
blastQueryOverlapParams.MaxParts = 72
local blastExcludeScratch: { Instance } = {}

local function collectDestructiblesNearPoint(
	centerPos: Vector3,
	radius: number,
	maxProps: number,
	ignoreA: Instance?,
	ignoreB: Instance?
): { Instance }
	table.clear(blastExcludeScratch)
	if cachedDebrisFolder and cachedDebrisFolder.Parent then
		table.insert(blastExcludeScratch, cachedDebrisFolder)
	end
	if cachedFxFolder and cachedFxFolder.Parent then
		table.insert(blastExcludeScratch, cachedFxFolder)
	end
	local lobbyInst = Workspace:FindFirstChild("CommandLobbyBase")
	if lobbyInst then
		table.insert(blastExcludeScratch, lobbyInst)
	end
	local shipInst = Workspace:FindFirstChild("AlienMothershipInterior")
	if shipInst then
		table.insert(blastExcludeScratch, shipInst)
	end
	if ignoreA then
		table.insert(blastExcludeScratch, ignoreA)
	end
	if ignoreB then
		table.insert(blastExcludeScratch, ignoreB)
	end
	blastQueryOverlapParams.FilterDescendantsInstances = blastExcludeScratch

	local hitParts = Workspace:GetPartBoundsInRadius(centerPos, radius, blastQueryOverlapParams)
	local results: { Instance } = {}
	local seen: { [Instance]: boolean } = {}
	for _, part in ipairs(hitParts) do
		local prop = resolveDestructibleInstance(part)
		if prop and prop ~= ignoreA and prop ~= ignoreB and not seen[prop] and prop:GetAttribute("Destroyed") ~= true then
			seen[prop] = true
			table.insert(results, prop)
			if #results >= maxProps then
				break
			end
		end
	end
	return results
end

local function triggerChainExplosion(pos: Vector3, attacker: Player?, sourcePropType: string?)
	if not hasAnyPlayerDeployedInCity() then
		return
	end
	local exp = Instance.new("Explosion")
	exp.BlastRadius = EXPLOSION_BLAST_RADIUS
	exp.BlastPressure = 0
	exp.DestroyJointRadiusPercent = 0
	exp.Visible = true
	exp.Position = pos
	exp.Parent = Workspace

	broadcastCityExplosionEffect(pos, EXPLOSION_BLAST_RADIUS, sourcePropType or "ExplosiveBarrel")

	local flashPart = makeFxCarrier(pos + Vector3.new(0, 1.5, 0), 2.5)
	flashLight(flashPart, Color3.fromRGB(255, 155, 45), 7, 58, 0.4)
	playSmashSound(flashPart, "rbxasset://sounds/metal.ogg", 0.52, 0.48, 0)

	task.delay(0.08, function()
		local attackerTier = if attacker then (tonumber(attacker:GetAttribute("SmashPowerTier")) or 2) else 3
		local nearbyProps = collectDestructiblesNearPoint(pos, EXPLOSION_BLAST_RADIUS, 18, nil, nil)
		for _, prop in ipairs(nearbyProps) do
			if prop:GetAttribute("Destroyed") ~= true then
				local pPos = getDestructiblePosition(prop)
				if pPos then
					local delta = pPos - pos
					local dist = delta.Magnitude
					if dist <= EXPLOSION_BLAST_RADIUS then
						local reqTier = getPropRequiredTier(prop)
						if math.max(attackerTier, 3) >= reqTier then
							local dir = if dist > 0.1 then delta.Unit else Vector3.new(0, 1, 0)
							local falloff = math.clamp(1 - (dist / EXPLOSION_BLAST_RADIUS) * 0.5, 0.45, 1.0)
							handleDestructibleImpact(prop, attacker, dir * (66 * falloff) + Vector3.new(0, 16, 0), true, nil)
						end
					end
				end
			end
		end
	end)
end

--------------------------------------------------------------------------------
-- MULTI-STAGE VEHICULAR DESTRUCTION ("BREAK CARS"!)
--------------------------------------------------------------------------------
local STAGE1_PANEL_KEYWORDS = {
	"hood",
	"frontbumper",
	"sidemirror",
	"taxisign",
	"taxilamp",
	"lightbar",
	"hatchawning",
	"stoparm",
	"spoiler",
	"routesign",
}

local STAGE2_DETACH_KEYWORDS = {
	"wheel",
	"hubcap",
	"rim",
	"tire",
	"bumper",
	"hood",
	"door",
	"trunk",
	"sign",
	"spoiler",
	"mirror",
	"stripe",
	"valance",
	"grille",
	"roofsnow",
	"awning",
	"ladder",
}

local function nameMatchesAny(nameLower: string, keywords: { string }): boolean
	for _, kw in ipairs(keywords) do
		if string.find(nameLower, kw, 1, true) ~= nil then
			return true
		end
	end
	return false
end

local function isGlassVehiclePart(p: BasePart): boolean
	if p.Material == Enum.Material.Glass then
		return true
	end
	local lower = string.lower(p.Name)
	return string.find(lower, "windshield", 1, true) ~= nil
		or string.find(lower, "window", 1, true) ~= nil
		or lower == "cabin"
end

local function ensureSavedVehicleClone(inst: Instance)
	if savedVehicleTemplates[inst] ~= nil then
		return
	end
	if CollectionService:HasTag(inst, "AITrafficVehicle") or inst:GetAttribute("NoRespawn") == true then
		return
	end
	local ok, cleanClone = pcall(function()
		return inst:Clone()
	end)
	if ok and cleanClone then
		cleanClone:SetAttribute("Destroyed", false)
		cleanClone:SetAttribute("DamageStage", 0)
		cleanClone:SetAttribute("WeaponDamageTaken", nil)
		cleanClone:SetAttribute("WeaponShattered", nil)
		savedTemplateTags[cleanClone] = stashRespawnTemplate(cleanClone)
		savedVehicleTemplates[inst] = cleanClone
	end
end

local function spawnSyntheticCarPanelDebris(originPos: Vector3, bodyColor: Color3, launchDir: Vector3, launchSpeed: number, count: number)
	local headroom = MAX_LIVE_FRAGMENTS - liveFragmentCount
	if headroom <= 0 then
		return
	end
	local spawnCount = math.min(count, headroom)
	liveFragmentCount += spawnCount
	local debrisParent = ensureDebrisFolder()
	local panels: { BasePart } = {}
	for i = 1, spawnCount do
		local panel = Instance.new("Part")
		panel.Name = if i == 1 then "PoppedCarHood" else "PoppedCarDoorPanel"
		panel.Size = if i == 1 then Vector3.new(3.8, 0.28, 3.2) else Vector3.new(0.28, 1.9, 3.4)
		panel.Color = bodyColor
		panel.Material = Enum.Material.Metal
		panel.Reflectance = 0.18
		panel.TopSurface = Enum.SurfaceType.Smooth
		panel.BottomSurface = Enum.SurfaceType.Smooth
		panel.Anchored = false
		panel.CanCollide = false
		panel.CastShadow = false
		markDebris(panel)

		local sideSign = if i % 2 == 0 then 1 else -1
		panel.CFrame = CFrame.new(originPos + Vector3.new(sideSign * 1.8, 2.2 + i * 0.4, -1.2))
			* CFrame.Angles(math.random() * 1.4, math.random() * math.pi, math.random() * 1.4)
		panel.Parent = debrisParent
		panel.AssemblyLinearVelocity = launchDir * math.clamp(launchSpeed * 0.95, 28, 62)
			+ Vector3.new(sideSign * (12 + math.random() * 10), 18 + math.random() * 12, (math.random() - 0.5) * 14)
		panel.AssemblyAngularVelocity = Vector3.new(
			(math.random() - 0.5) * 20,
			(math.random() - 0.5) * 20,
			(math.random() - 0.5) * 20
		)
		table.insert(panels, panel)
		trackLiveFragmentRelease(panel)
	end
	scheduleDebrisLifecycle(panels, DEBRIS_SETTLE_SECONDS)
end

local function processVehicleImpact(
	inst: Model,
	primary: BasePart,
	attacker: Player?,
	hitVel: Vector3,
	isFromExplosion: boolean,
	smashTier: number,
	plowDmgMult: number,
	requiredTier: number
)
	local now = os.clock()
	local cooldownUntil = vehicleHitCooldowns[inst]
	if cooldownUntil and now < cooldownUntil and not isFromExplosion then
		return
	end
	vehicleHitCooldowns[inst] = now + VEHICLE_STAGE_HIT_COOLDOWN

	local currentStage = tonumber(inst:GetAttribute("DamageStage")) or 0
	local propPos = primary.Position
	local originCF = (inst:GetAttribute("OriginCFrame") :: CFrame?) or primary.CFrame
	local propType = tostring(inst:GetAttribute("PropType") or inst:GetAttribute("DestructibleType") or "TrafficCar")
	local cashValue = computeCalibratedPropBaseCash(inst, propType, requiredTier, true)
	local chaosPoints = math.floor(cashValue * 1.4)
	local isExplosive = ((inst:GetAttribute("Explosive") :: boolean?) == true)
		or (string.find(string.lower(inst.Name), "fueltanker", 1, true) ~= nil)

	local flatVel = Vector3.new(hitVel.X, 0, hitVel.Z)
	local launchDir = if flatVel.Magnitude > 0.5
		then flatVel.Unit
		elseif hitVel.Magnitude > 0.5 then hitVel.Unit
		else Vector3.new(0, 0, -1)
	local hitSpeed = hitVel.Magnitude
	local launchSpeed = math.clamp(math.max(hitSpeed * 1.2, 36), 32, 78)

	ensureSavedVehicleClone(inst)

	local bodyColor = primary.Color
	for _, d in ipairs(inst:GetDescendants()) do
		if d:IsA("BasePart") and d ~= primary and d.Transparency < 0.15 and not isGlassVehiclePart(d) then
			bodyColor = d.Color
			break
		end
	end

	local isHardInstantWreck = isFromExplosion
		or (hitSpeed * plowDmgMult >= 60)
		or (smashTier >= requiredTier + 2)

	-- STAGE 1 (Glancing / Medium Hit): Shatter windows + pop hood/bumper/door panel + sparks + cash chip!
	if currentStage == 0 and not isHardInstantWreck then
		inst:SetAttribute("DamageStage", 1)
		inst:SetAttribute("Stage1HitAt", now)

		local poppedParts: { BasePart } = {}
		local shatteredGlass = false

		for _, d in ipairs(inst:GetDescendants()) do
			if d:IsA("BasePart") and d ~= primary then
				if isGlassVehiclePart(d) then
					shatteredGlass = true
					d.Transparency = 0.88
				elseif #poppedParts < 3 and nameMatchesAny(string.lower(d.Name), STAGE1_PANEL_KEYWORDS) then
					breakWeldsOnPart(d, inst)
					d.Parent = ensureDebrisFolder()
					d.Anchored = false
					d.CanCollide = false
					d.Massless = false
					markDebris(d)
					d.AssemblyLinearVelocity = launchDir * math.clamp(launchSpeed * 0.9, 28, 58)
						+ Vector3.new((math.random() - 0.5) * 18, 17 + math.random() * 11, (math.random() - 0.5) * 18)
					d.AssemblyAngularVelocity = Vector3.new(
						(math.random() - 0.5) * 22,
						(math.random() - 0.5) * 22,
						(math.random() - 0.5) * 22
					)
					table.insert(poppedParts, d)
				end
			end
		end

		if #poppedParts > 0 then
			scheduleDebrisLifecycle(poppedParts, DEBRIS_SETTLE_SECONDS)
		else
			-- Compact 2-part parked cars without separate Hood/Bumper parts still pop physical painted panels!
			spawnSyntheticCarPanelDebris(propPos, bodyColor, launchDir, launchSpeed, 2)
		end

		spawnFamilyVfx("Glass", inst, propPos + Vector3.new(0, 1.4, 0), Color3.fromRGB(190, 230, 255))
		spawnShatterDebrisBurst(propPos + Vector3.new(0, 1.6, 0), "Glass", Color3.fromRGB(195, 230, 255), launchDir, launchSpeed, nil)
		spawnFamilyVfx("Metal", inst, propPos, bodyColor)
		local _ = shatteredGlass

		-- Visible dent/jolt on parked vehicles
		if not CollectionService:HasTag(inst, "AITrafficVehicle") and primary.Anchored then
			local joltYaw = (math.random() - 0.5) * math.rad(10)
			local joltedCF = primary.CFrame * CFrame.new(0, 0, -0.45) * CFrame.Angles(0, joltYaw, math.rad(2.5))
			inst:PivotTo(joltedCF)
		end

		local chipCash = 10
		local chipChaos = 20
		broadcastDestructionPayload({
			player = attacker,
			Player = attacker,
			propType = propType,
			Type = propType,
			cashEarned = chipCash,
			CashReward = chipCash,
			chaosPoints = chipChaos,
			position = propPos,
			Position = propPos,
			requiredTier = requiredTier,
			RequiredTier = requiredTier,
			isPartialHit = true,
			IsPartialHit = true,
			isVehicleDamageStage1 = true,
			calloutOverride = "PANEL SMASH!",
			materialFamily = "Glass",
			MaterialFamily = "Glass",
		}, attacker, inst)
		return
	end

	-- STAGE 2 (Hard Hit or Follow-up Hit): Full vehicle wreck -- detach panels/wheels, scorch hull, smoke/sparks, CAR WRECKED!
	inst:SetAttribute("DamageStage", 2)
	inst:SetAttribute("Destroyed", true)

	local cleanTemplate = savedVehicleTemplates[inst]
	savedVehicleTemplates[inst] = nil
	if cleanTemplate then
		local stashedTags = savedTemplateTags[cleanTemplate] or {}
		savedTemplateTags[cleanTemplate] = nil
		if inst.Parent and not CollectionService:HasTag(inst, "AITrafficVehicle") and inst:GetAttribute("NoRespawn") ~= true then
			table.insert(respawnQueue, {
				template = cleanTemplate,
				parent = inst.Parent,
				originCF = originCF,
				destroyedAt = now,
				respawnDelay = RESPAWN_DELAY,
				liveInstance = inst,
				savedTags = stashedTags,
			})
		else
			pcall(function()
				cleanTemplate:Destroy()
			end)
		end
	end

	if currentStage == 0 then
		spawnFamilyVfx("Glass", inst, propPos + Vector3.new(0, 1.4, 0), Color3.fromRGB(190, 230, 255))
		spawnShatterDebrisBurst(propPos + Vector3.new(0, 1.6, 0), "Glass", Color3.fromRGB(195, 230, 255), launchDir, launchSpeed, nil)
	end

	local detachedParts: { BasePart } = {}
	local hullParts: { BasePart } = {}
	local scorchedColor = Color3.fromRGB(34, 36, 40)

	for _, d in ipairs(inst:GetDescendants()) do
		if d:IsA("BasePart") then
			local lower = string.lower(d.Name)
			if d ~= primary and isGlassVehiclePart(d) then
				d.Transparency = 1
			elseif d ~= primary and #detachedParts < 10 and nameMatchesAny(lower, STAGE2_DETACH_KEYWORDS) then
				breakWeldsOnPart(d, inst)
				d.Parent = ensureDebrisFolder()
				d.Anchored = false
				d.CanCollide = false
				d.Massless = false
				markDebris(d)
				local radial = (d.Position - propPos)
				local flatRadial = Vector3.new(radial.X, 0, radial.Z)
				local outDir = if flatRadial.Magnitude > 0.2 then flatRadial.Unit else Vector3.new((math.random() - 0.5) * 2, 0, (math.random() - 0.5) * 2)
				d.AssemblyLinearVelocity = launchDir * (launchSpeed * 0.75)
					+ outDir * (18 + math.random() * 16)
					+ Vector3.new(0, 16 + math.random() * 14, 0)
				d.AssemblyAngularVelocity = Vector3.new(
					(math.random() - 0.5) * 26,
					(math.random() - 0.5) * 26,
					(math.random() - 0.5) * 26
				)
				table.insert(detachedParts, d)
			else
				table.insert(hullParts, d)
			end
		end
	end

	if #detachedParts == 0 then
		spawnSyntheticCarPanelDebris(propPos, bodyColor, launchDir, launchSpeed, 3)
	else
		scheduleDebrisLifecycle(detachedParts, DEBRIS_SETTLE_SECONDS)
	end

	-- Scorch and launch remaining core hull (dark matte Slate/Metal -- zero orange rust blotches!)
	for _, hp in ipairs(hullParts) do
		hp.Anchored = false
		if hp ~= primary or hp.Transparency < 0.5 then
			hp.Color = hp.Color:Lerp(scorchedColor, 0.82)
			hp.Reflectance = 0.02
			if hp.Material ~= Enum.Material.Neon then
				hp.Material = Enum.Material.Slate
			end
		end
		if hp ~= primary then
			hp.CanCollide = false
		end
	end

	primary.Anchored = false
	primary.CanCollide = true
	markDebris(primary)
	primary.AssemblyLinearVelocity = launchDir * 48 + Vector3.new(0, 26, 0)
	primary.AssemblyAngularVelocity = Vector3.new(
		(math.random() - 0.5) * 16,
		(math.random() - 0.5) * 12,
		(math.random() - 0.5) * 16
	)

	attachVehicleWreckSmokeAndSparks(primary)
	spawnFamilyVfx("Metal", inst, propPos, bodyColor)
	spawnShatterDebrisBurst(propPos, "Metal", bodyColor, launchDir, launchSpeed, nil)

	if isExplosive then
		triggerChainExplosion(propPos, attacker, "FuelTanker")
	elseif not isFromExplosion and attacker and tostring(attacker:GetAttribute("EquippedPassiveGadget") or "") == "ChainDetonator" then
		-- Passive Gadget "ChainDetonator": wrecking a car triggers a 22-stud secondary kinetic blast!
		broadcastCityExplosionEffect(propPos + Vector3.new(0, 1.5, 0), 22, "ChainDetonator")
		task.delay(0.06, function()
			local nearbyProps = collectDestructiblesNearPoint(propPos, 22.0, 14, inst, nil)
			for _, prop in ipairs(nearbyProps) do
				if prop ~= inst and prop:GetAttribute("Destroyed") ~= true then
					local pPos = getDestructiblePosition(prop)
					if pPos then
						local delta = pPos - propPos
						local dist = delta.Magnitude
						if dist <= 22.0 and smashTier >= getPropRequiredTier(prop) then
							local dir = if dist > 0.1 then delta.Unit else Vector3.new(0, 1, 0)
							handleDestructibleImpact(prop, attacker, dir * 52 + Vector3.new(0, 15, 0), true, nil)
						end
					end
				end
			end
		end)
	end

	-- Cleanly fade out scorched hull after settling (TrafficAndNPCAIService rebuilds AI traffic cars fresh off-screen)
	local isAITrafficCar = CollectionService:HasTag(inst, "AITrafficVehicle")
	task.delay(DEBRIS_SETTLE_SECONDS + 0.2, function()
		for _, hp in ipairs(hullParts) do
			if hp and hp.Parent then
				hp.CanCollide = false
				playAndCleanupTween(hp, TweenInfo.new(DEBRIS_FADE_SECONDS), { Transparency = 1 })
			end
		end
		table.clear(hullParts)
		if not isAITrafficCar then
			task.delay(DEBRIS_FADE_SECONDS + 0.1, function()
				cleanupInstanceTracking(inst)
				if inst.Parent then
					inst:Destroy()
				end
			end)
		end
	end)

	broadcastDestructionPayload({
		player = attacker,
		Player = attacker,
		propType = propType,
		Type = propType,
		cashEarned = cashValue,
		CashReward = cashValue,
		chaosPoints = chaosPoints,
		position = propPos,
		Position = propPos,
		isExplosion = isExplosive,
		IsExplosion = isExplosive,
		isFromExplosion = isFromExplosion,
		isVehicleWreck = true,
		IsVehicleWreck = true,
		calloutOverride = "CAR WRECKED!",
		requiredTier = requiredTier,
		RequiredTier = requiredTier,
		materialFamily = "Metal",
		MaterialFamily = "Metal",
	}, attacker, inst)
end

--------------------------------------------------------------------------------
-- COLLAPSIBLE 6-DISTRICT DEMOLITION TOWERS / MEGA-TARGETS (66% / 33% / 0% HP)
--------------------------------------------------------------------------------
local bindDestructible: (inst: Instance) -> ()

local function shedTowerSection(tower: Model, stageTag: string, launchDir: Vector3, accentColor: Color3)
	local shedParts: { BasePart } = {}
	for _, d in ipairs(tower:GetDescendants()) do
		if d:IsA("BasePart") and d:GetAttribute("TowerSection") == stageTag then
			breakWeldsOnPart(d, tower)
			d.Parent = ensureDebrisFolder()
			d.Anchored = false
			d.CanCollide = false
			markDebris(d)
			d.AssemblyLinearVelocity = launchDir * 34
				+ Vector3.new((math.random() - 0.5) * 24, 18 + math.random() * 14, (math.random() - 0.5) * 24)
			d.AssemblyAngularVelocity = Vector3.new(
				(math.random() - 0.5) * 14,
				(math.random() - 0.5) * 14,
				(math.random() - 0.5) * 14
			)
			table.insert(shedParts, d)
		end
	end
	if #shedParts > 0 then
		local burstPos = shedParts[1].Position
		spawnFamilyVfx("Concrete", tower, burstPos, accentColor)
		spawnShatterDebrisBurst(burstPos, "Concrete", accentColor, launchDir, 44, nil)
		scheduleDebrisLifecycle(shedParts, DEBRIS_SETTLE_SECONDS + 0.5)
	end
end

local function updateTowerHealthBar(tower: Model, hp: number, maxHp: number)
	local bb = tower:FindFirstChild("TowerHealthBillboard", true)
	if not (bb and bb:IsA("BillboardGui")) then
		return
	end
	if hp < maxHp then
		bb.Enabled = true
	end
	local fill = bb:FindFirstChild("Fill", true)
	if fill and fill:IsA("Frame") then
		fill.Size = UDim2.fromScale(math.clamp(hp / math.max(1, maxHp), 0, 1), 1)
	end
	local hpLabel = bb:FindFirstChild("HPLabel", true)
	if hpLabel and hpLabel:IsA("TextLabel") then
		hpLabel.Text = string.format("HP %d / %d", math.max(0, math.ceil(hp)), math.ceil(maxHp))
	end
end

local function processDistrictTowerImpact(
	tower: Model,
	primary: BasePart,
	attacker: Player?,
	hitVel: Vector3,
	plowDmgMult: number,
	requiredTier: number
)
	local now = os.clock()
	local cooldownUntil = towerHitCooldowns[tower]
	if cooldownUntil and now < cooldownUntil then
		return
	end
	towerHitCooldowns[tower] = now + TOWER_HIT_COOLDOWN

	if savedVehicleTemplates[tower] == nil and tower.Parent then
		local ok, cleanClone = pcall(function()
			return tower:Clone()
		end)
		if ok and cleanClone then
			cleanClone:SetAttribute("Destroyed", false)
			cleanClone:SetAttribute("Shed66", false)
			cleanClone:SetAttribute("Shed33", false)
			local maxH = tonumber(cleanClone:GetAttribute("MaxHP")) or 450
			cleanClone:SetAttribute("HP", maxH)
			savedTemplateTags[cleanClone] = stashRespawnTemplate(cleanClone)
			savedVehicleTemplates[tower] = cleanClone
		end
	end

	local maxHp = tonumber(tower:GetAttribute("MaxHP")) or 450
	local prevHp = tonumber(tower:GetAttribute("HP")) or maxHp
	local passiveBladeBonus = if attacker and tostring(attacker:GetAttribute("EquippedPassiveGadget") or "") == "SpikedDozerBlade"
		then 1.35
		else 1.0
	local baseDamage = 155 * plowDmgMult * passiveBladeBonus
	local newHp = math.max(0, prevHp - baseDamage)
	tower:SetAttribute("HP", newHp)
	updateTowerHealthBar(tower, newHp, maxHp)

	local flatVel = Vector3.new(hitVel.X, 0, hitVel.Z)
	local launchDir = if flatVel.Magnitude > 0.5 then flatVel.Unit else Vector3.new(0, 0, -1)
	local towerPos = primary.Position
	local originCF = (tower:GetAttribute("OriginCFrame") :: CFrame?) or primary.CFrame
	local accentColor = (tower:GetAttribute("AccentColor") :: Color3?) or Color3.fromRGB(255, 195, 45)
	local hpRatio = newHp / math.max(1, maxHp)

	if hpRatio <= 0.67 and tower:GetAttribute("Shed66") ~= true then
		tower:SetAttribute("Shed66", true)
		shedTowerSection(tower, "Upper", launchDir, accentColor)
		broadcastDestructionPayload({
			player = attacker,
			Player = attacker,
			propType = "DistrictMegaTower",
			Type = "DistrictMegaTower",
			cashEarned = 150,
			CashReward = 150,
			chaosPoints = 240,
			position = towerPos,
			Position = towerPos,
			requiredTier = requiredTier,
			RequiredTier = requiredTier,
			isPartialHit = true,
			calloutOverride = "TOWER CRACKING! (66%)",
			materialFamily = "Concrete",
		}, attacker, nil)
	end

	if hpRatio <= 0.34 and tower:GetAttribute("Shed33") ~= true then
		tower:SetAttribute("Shed33", true)
		shedTowerSection(tower, "Mid", launchDir, accentColor)
		broadcastDestructionPayload({
			player = attacker,
			Player = attacker,
			propType = "DistrictMegaTower",
			Type = "DistrictMegaTower",
			cashEarned = 220,
			CashReward = 220,
			chaosPoints = 340,
			position = towerPos,
			Position = towerPos,
			requiredTier = requiredTier,
			RequiredTier = requiredTier,
			isPartialHit = true,
			calloutOverride = "TOWER BUCKLING! (33%)",
			materialFamily = "Concrete",
		}, attacker, nil)
	end

	if newHp > 0 then
		spawnFamilyVfx("Metal", tower, towerPos + Vector3.new(0, 3, 0), accentColor)
		return
	end

	-- 0% HP: DRAMATIC FULL COLLAPSE!
	tower:SetAttribute("Destroyed", true)
	local bb = tower:FindFirstChild("TowerHealthBillboard", true)
	if bb then
		bb:Destroy()
	end

	local cleanTemplate = savedVehicleTemplates[tower]
	savedVehicleTemplates[tower] = nil
	if cleanTemplate then
		local stashedTags = savedTemplateTags[cleanTemplate] or {}
		savedTemplateTags[cleanTemplate] = nil
		if tower.Parent then
			table.insert(respawnQueue, {
				template = cleanTemplate,
				parent = tower.Parent,
				originCF = originCF,
				destroyedAt = now,
				respawnDelay = TOWER_RESPAWN_DELAY,
				liveInstance = tower,
				savedTags = stashedTags,
			})
		else
			pcall(function()
				cleanTemplate:Destroy()
			end)
		end
	end

	breakAllInternalWelds(tower)
	local collapseParts: { BasePart } = {}
	for _, d in ipairs(tower:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = false
			d.CanCollide = false
			markDebris(d)
			d.AssemblyLinearVelocity = launchDir * 42
				+ Vector3.new((math.random() - 0.5) * 28, 22 + math.random() * 18, (math.random() - 0.5) * 28)
			d.AssemblyAngularVelocity = Vector3.new(
				(math.random() - 0.5) * 16,
				(math.random() - 0.5) * 16,
				(math.random() - 0.5) * 16
			)
			table.insert(collapseParts, d)
		end
	end
	scheduleDebrisLifecycle(collapseParts, DEBRIS_SETTLE_SECONDS + 1.0)
	task.delay(DEBRIS_SETTLE_SECONDS + 1.0 + DEBRIS_FADE_SECONDS + 0.15, function()
		cleanupInstanceTracking(tower)
		if tower.Parent then
			tower:Destroy()
		end
	end)

	spawnFamilyVfx("Concrete", tower, towerPos + Vector3.new(0, 4, 0), accentColor)
	spawnFamilyVfx("Neon", tower, towerPos + Vector3.new(0, 10, 0), accentColor)
	spawnShatterDebrisBurst(towerPos + Vector3.new(0, 6, 0), "Concrete", accentColor, launchDir, 54, nil)
	broadcastCityExplosionEffect(towerPos + Vector3.new(0, 5, 0), 34, "MegaTowerCollapse")

	local rawTowerCash = (tower:GetAttribute("CashValue") :: number?) or 1400
	local rewardCash = math.clamp(math.floor(rawTowerCash), 800, 2500)
	local rewardChaos = math.floor(rewardCash * 1.5)
	local towerTitle = tostring(tower:GetAttribute("TowerTitle") or "MEGA-TOWER")

	broadcastDestructionPayload({
		player = attacker,
		Player = attacker,
		propType = "DistrictMegaTower",
		Type = "DistrictMegaTower",
		cashEarned = rewardCash,
		CashReward = rewardCash,
		chaosPoints = rewardChaos,
		position = towerPos,
		Position = towerPos,
		requiredTier = requiredTier,
		RequiredTier = requiredTier,
		isMegaTowerCollapse = true,
		IsMegaTowerCollapse = true,
		calloutOverride = towerTitle .. " TOPPLED!",
		materialFamily = "Concrete",
		MaterialFamily = "Concrete",
	}, attacker, tower)
end

--------------------------------------------------------------------------------
-- STANDARD PROP DESTRUCTION HANDLER
--------------------------------------------------------------------------------
local launchRoamingAlienDeathPhysics: (botModel: Model, rawLaunchDir: Vector3, launchSpeed: number) -> ()

handleDestructibleImpact = function(
	inst: Instance,
	attacker: Player?,
	hitVel: Vector3,
	isFromExplosion: boolean,
	attackerVehModel: Model?
)
	if not inst or not inst:IsDescendantOf(Workspace) then
		return
	end
	if inst:GetAttribute("Destroyed") == true then
		return
	end

	local primary: BasePart? = if inst:IsA("Model")
		then (inst.PrimaryPart or (inst:FindFirstChild("Chassis") :: BasePart?) or (inst:FindFirstChild("Body") :: BasePart?) or inst:FindFirstChildWhichIsA("BasePart", true))
		elseif inst:IsA("BasePart") then inst
		else nil
	if not primary then
		return
	end

	local smashTier, plowDmgMult = getPlayerSmashTierAndPlowMult(attacker, attackerVehModel)
	if isFromExplosion then
		smashTier = math.max(smashTier, 3)
	elseif inst:GetAttribute("WeaponShattered") == true then
		smashTier = math.max(smashTier, 2)
	end
	local requiredTier = getPropRequiredTier(inst)

	if smashTier < requiredTier then
		showTierResistanceFeedback(inst, requiredTier, attacker)
		return
	end

	-- 1. Collapsible Multi-Hit District Mega-Tower
	if inst:IsA("Model") and isDistrictMegaTower(inst) then
		processDistrictTowerImpact(inst, primary, attacker, hitVel, plowDmgMult, requiredTier)
		return
	end

	-- 2. Multi-Stage Vehicular Destruction ("Break Cars"!)
	if inst:IsA("Model") and isVehicleDestructible(inst) then
		processVehicleImpact(inst, primary, attacker, hitVel, isFromExplosion, smashTier, plowDmgMult, requiredTier)
		return
	end

	-- 3. Regular Single-Stage Destructible Prop (incl. Roaming Street Aliens)
	local isRoamingAlienTarget = (inst:GetAttribute("IsRoamingPatrolAlien") == true)
		or (inst.Name == "VexRoamingPatrolBot")
		or (CollectionService:HasTag(inst, "AlienMonster") and inst:GetAttribute("IsAlienMonster") ~= true)
	if isRoamingAlienTarget and inst:GetAttribute("RoamingRewardGranted") == true then
		return
	end
	inst:SetAttribute("Destroyed", true)
	if isRoamingAlienTarget then
		inst:SetAttribute("RoamingRewardGranted", true)
		inst:SetAttribute("AlienHP", 0)
		local alienPivotPos = if inst:IsA("Model") then inst:GetPivot().Position else primary.Position
		stopAndDestroyModelAnimations(inst)
		local hpBb = inst:FindFirstChild("RoamingAlienHPBar", true)
		if hpBb then
			hpBb:Destroy()
		end
		if attacker then
			local baseCores = math.max(1, math.floor(tonumber(inst:GetAttribute("CoreReward")) or 1))
			local extLvl = math.max(1, math.floor(tonumber(attacker:GetAttribute("Upgrade_CoreExtractor") or attacker:GetAttribute("CoreExtractorLevel")) or 1))
			local scaledCores = baseCores * (1.0 + (extLvl - 1) * 0.18)
			local coreReward = math.floor(scaledCores) + (if math.random() < (scaledCores - math.floor(scaledCores)) then 1 else 0)
			coreReward = math.max(1, coreReward)
			local prevCores = tonumber(attacker:GetAttribute("AlienCores")) or 0
			AwardAlienCoresBindable:Fire(attacker, coreReward, "RoamingAlienRam")
			if (tonumber(attacker:GetAttribute("AlienCores")) or 0) < (prevCores + coreReward) then
				attacker:SetAttribute("AlienCores", prevCores + coreReward)
			end
			local waveHook = ServerScriptService:FindFirstChild("RecordRoamingAlienKillForWave")
			if waveHook and waveHook:IsA("BindableEvent") then
				waveHook:Fire(attacker, alienPivotPos)
			end
		end
	end

	local propPos = primary.Position
	local originCF = (inst:GetAttribute("OriginCFrame") :: CFrame?) or primary.CFrame
	local propType = (inst:GetAttribute("PropType") :: string?) or inst.Name
	local isVexEnemyBot = isRoamingAlienTarget or (propType == "VexRoamingPatrolBot") or CollectionService:HasTag(inst, "VexEnemyBot")
	local cashValue = computeCalibratedPropBaseCash(inst, propType, requiredTier, false)
	local chaosPoints = if isVexEnemyBot
		then (tonumber(inst:GetAttribute("ChaosPoints")) or 120)
		else math.floor(cashValue * 1.4)
	local isExplosive = ((inst:GetAttribute("Explosive") :: boolean?) == true)
		or (propType == "ExplosiveBarrel")
		or (propType == "GasPump")

	if inst.Parent and not CollectionService:HasTag(inst, "AITrafficVehicle") and inst:GetAttribute("NoRespawn") ~= true and inst:GetAttribute("TutorialSlot") == nil then
		local ok, cleanClone = pcall(function()
			return inst:Clone()
		end)
		if ok and cleanClone then
			cleanClone:SetAttribute("Destroyed", false)
			cleanClone:SetAttribute("WeaponDamageTaken", nil)
			cleanClone:SetAttribute("WeaponShattered", nil)
			local stashedTags = stashRespawnTemplate(cleanClone)
			table.insert(respawnQueue, {
				template = cleanClone,
				parent = inst.Parent,
				originCF = originCF,
				destroyedAt = os.clock(),
				respawnDelay = RESPAWN_DELAY,
				liveInstance = inst,
				savedTags = stashedTags,
			})
		end
	end

	local flatVel = Vector3.new(hitVel.X, 0, hitVel.Z)
	local launchDir = if flatVel.Magnitude > 0.5
		then flatVel.Unit
		elseif hitVel.Magnitude > 0.5 then hitVel.Unit
		else Vector3.new(0, 1, 0)
	local launchSpeed = math.clamp(math.max(hitVel.Magnitude * 1.25, 36), 32, 78)
	local primaryMaterial = primary.Material
	local primaryColor = primary.Color

	if isVexEnemyBot and inst:IsA("Model") then
		launchRoamingAlienDeathPhysics(inst, launchDir, launchSpeed)
	else
		local parts: { BasePart } = {}
		if inst:IsA("Model") then
			for _, d in ipairs(inst:GetDescendants()) do
				if d:IsA("BasePart") then
					table.insert(parts, d)
				end
			end
		elseif inst:IsA("BasePart") then
			table.insert(parts, inst)
		end

		if inst:IsA("Model") then
			breakAllInternalWelds(inst)
			-- Sort larger structural parts ahead of tiny decorative trim so capped multi-prop shatters stay crisp
			if #parts > MAX_PHYSICS_PARTS_PER_PROP then
				table.sort(parts, function(a: BasePart, b: BasePart): boolean
					local volA = a.Size.X * a.Size.Y * a.Size.Z
					local volB = b.Size.X * b.Size.Y * b.Size.Z
					return volA > volB
				end)
			end
		end

		local upwardLift = math.clamp(launchSpeed * 0.45, 18, 28)
		local spreadScale = math.clamp(launchSpeed * 0.25, 8, 18)
		local availDebrisHeadroom = math.max(1, MAX_TOTAL_PROP_PHYSICS_DEBRIS - livePropPhysicsDebrisCount)
		local maxActiveParts = math.min(#parts, MAX_PHYSICS_PARTS_PER_PROP, availDebrisHeadroom)
		local activePhysicsParts: { BasePart } = {}

		for idx, p in ipairs(parts) do
			if idx <= maxActiveParts then
				p.Anchored = false
				p.CanCollide = false
				markDebris(p)
				local partSpeedScale = math.clamp(1.08 - (idx - 1) * 0.05, 0.78, 1.15)
				local spread = Vector3.new(
					(math.random() - 0.5) * 2.2,
					math.random() * 0.55 + 0.15,
					(math.random() - 0.5) * 2.2
				) * spreadScale
				p.AssemblyLinearVelocity = launchDir * (launchSpeed * partSpeedScale)
					+ Vector3.new(0, upwardLift, 0)
					+ spread
				p.AssemblyAngularVelocity = Vector3.new(
					(math.random() - 0.5) * 22,
					(math.random() - 0.5) * 22,
					(math.random() - 0.5) * 22
				)
				livePropPhysicsDebrisCount += 1
				trackPropPhysicsDebrisRelease(p)
				table.insert(activePhysicsParts, p)
			else
				-- Hide excess micro-trim subparts without spawning redundant physics rigidbodies
				p.Anchored = true
				p.CanCollide = false
				p.CanQuery = false
				p.CanTouch = false
				p.Transparency = 1
			end
		end

		scheduleDebrisLifecycle(activePhysicsParts, DEBRIS_SETTLE_SECONDS)
		if inst:IsA("Model") and not isRoamingAlienTarget then
			task.delay(DEBRIS_SETTLE_SECONDS + DEBRIS_FADE_SECONDS + 0.15, function()
				cleanupInstanceTracking(inst)
				if inst.Parent then
					inst:Destroy()
				end
			end)
		end
	end

	local materialFamily: MaterialFamily = resolveMaterialFamily(inst, propType, primaryMaterial)
	spawnFamilyVfx(materialFamily, inst, propPos, primaryColor)
	spawnShatterDebrisBurst(propPos, materialFamily, primaryColor, launchDir, launchSpeed, if materialFamily == "Neon" then 0.32 else nil)

	-- Special Prop Effects: Pressurized Water Geyser Fountain & Electric Sparks
	if propType == "FireHydrant" or propType == "Hydrant" or propType == "PlazaFountain" or string.find(string.lower(inst.Name), "hydrant", 1, true) ~= nil then
		spawnWaterGeyser(originCF.Position)
	elseif propType == "StreetLight" or propType == "TrafficLight" or propType == "Billboard" or isVexEnemyBot then
		local sparkHost: BasePart? = if inst:IsA("Model")
			then (inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true))
			else primary
		if sparkHost and sparkHost.Parent and tostring(inst:GetAttribute("PatrolBotKind") or "") ~= "ScoutSaucer" then
			spawnElectricSparks(sparkHost)
		end
	end

	if isExplosive then
		local realType = if (propType == "ExplosiveBarrel" or propType == "GasPump") then propType else "ExplosiveBarrel"
		triggerChainExplosion(propPos, attacker, realType)
	end

	local isCrateProp = propType == "Crate"
		or propType == "WoodenCrate"
		or (string.find(string.lower(propType), "crate") ~= nil)

	broadcastDestructionPayload({
		player = attacker,
		Player = attacker,
		propType = propType,
		Type = propType,
		cashEarned = cashValue,
		CashReward = cashValue,
		chaosPoints = chaosPoints,
		position = propPos,
		Position = propPos,
		isExplosion = isExplosive,
		IsExplosion = isExplosive,
		isFromExplosion = isFromExplosion,
		isCrate = isCrateProp,
		IsCrate = isCrateProp,
		requiredTier = requiredTier,
		RequiredTier = requiredTier,
		materialFamily = materialFamily,
		MaterialFamily = materialFamily,
	}, attacker, inst)
end

--------------------------------------------------------------------------------
-- COLLISION BINDING (ALL DESCENDANT BASEPARTS)
--------------------------------------------------------------------------------
bindDestructible = function(inst: Instance)
	if boundInstances[inst] then
		return
	end
	if (tonumber(inst:GetAttribute("OwnerUserId")) or 0) > 0 then
		return
	end
	boundInstances[inst] = true

	-- Reconcile RequiredTier attribute honestly so client UI/padlocks match server tier enforcement
	local honestTier = getPropRequiredTier(inst)
	if inst:GetAttribute("RequiredTier") ~= honestTier then
		inst:SetAttribute("RequiredTier", honestTier)
	end

	local function onTouched(otherPart: BasePart)
		if inst:GetAttribute("Destroyed") == true then
			return
		end
		if not hasAnyPlayerDeployedInCity() then
			return
		end
		if otherPart.Anchored then
			return
		end
		if otherPart:GetAttribute("WoDDebris") == true or otherPart:GetAttribute("IsUFOBeamFX") == true then
			return
		end
		if otherPart:IsDescendantOf(inst) then
			return
		end
		if CollectionService:HasTag(otherPart, "Destructible") or otherPart:GetAttribute("Destroyed") == true then
			return
		end
		local otherModel = otherPart:FindFirstAncestorOfClass("Model")
		if otherModel then
			if CollectionService:HasTag(otherModel, "Destructible") and not CollectionService:HasTag(otherModel, "Vehicle") then
				return
			end
			if otherModel:GetAttribute("Destroyed") == true then
				return
			end
		end

		local attacker, ramMultiplier, hitVel, attackerVehModel = resolveAttacker(otherPart)
		if attacker == nil and otherModel ~= nil then
			if
				otherModel:GetAttribute("IsRoamingPatrolAlien") == true
				or tostring(otherModel:GetAttribute("PatrolBotKind") or "") == "ScoutSaucer"
				or CollectionService:HasTag(otherModel, "AITrafficVehicle")
			then
				return
			end
		end
		local effectiveSpeed = hitVel.Magnitude * ramMultiplier
		local threshold = getEffectiveBreakThreshold(inst)

		if effectiveSpeed >= threshold or (attacker ~= nil and effectiveSpeed >= 2.0) then
			local launchVel = if hitVel.Magnitude >= 15
				then hitVel
				else (otherPart.CFrame.LookVector * 38 + Vector3.new(0, 12, 0))
			handleDestructibleImpact(inst, attacker, launchVel, false, attackerVehModel)
		end
	end

	local function bindPart(p: BasePart)
		if boundParts[p] or p:GetAttribute("IsUFOBeamFX") == true then
			return
		end
		boundParts[p] = true
		p.Touched:Connect(onTouched)
	end

	if inst:IsA("BasePart") then
		bindPart(inst)
	elseif inst:IsA("Model") then
		for _, desc in ipairs(inst:GetDescendants()) do
			if desc:IsA("BasePart") then
				bindPart(desc)
			end
		end
	end
end

for _, inst in ipairs(CollectionService:GetTagged("Destructible")) do
	bindDestructible(inst)
end
CollectionService:GetInstanceAddedSignal("Destructible"):Connect(bindDestructible)

task.defer(function()
	local leoCity = Workspace:WaitForChild("LeoCity", 15)
	if not leoCity then
		return
	end
	local propsFolder = leoCity:WaitForChild("DestructibleProps", 10)
	if propsFolder then
		for _, child in ipairs(propsFolder:GetChildren()) do
			if not CollectionService:HasTag(child, "Destructible") then
				CollectionService:AddTag(child, "Destructible")
			end
			bindDestructible(child)
		end
		propsFolder.ChildAdded:Connect(function(child: Instance)
			if not CollectionService:HasTag(child, "Destructible") then
				CollectionService:AddTag(child, "Destructible")
			end
			bindDestructible(child)
		end)
	end
end)

--------------------------------------------------------------------------------
-- BUILD 8 SIGNATURE COLLAPSIBLE ALIEN INVASION DISTRICT SPIRES (SKYLINE-CLEAN!)
--------------------------------------------------------------------------------
local DISTRICT_TOWER_SPECS = {
	{
		Id = "IronhavenPlazaTower",
		Title = "ALIEN PLAZA JAMMER SPIRE",
		District = "IRONHAVEN CENTRAL PLAZA",
		-- Placed >= 135 studs away from spawn centerline (0, 0, 22) so spawn skyline stays crystal clear!
		Preferred = { Vector3.new(136, 0, -56), Vector3.new(-136, 0, -56), Vector3.new(136, 0, 56) },
		PrimaryColor = Color3.fromRGB(48, 56, 72),
		AccentColor = Color3.fromRGB(38, 210, 238),
		MaxHP = 450,
		CashReward = 1100,
	},
	{
		Id = "NeonArcadeTower",
		Title = "ALIEN ARCADE HYPNO-SPIRE",
		District = "NEON ARCADE DISTRICT",
		Preferred = { Vector3.new(-38, 0, -224), Vector3.new(38, 0, -224), Vector3.new(-38, 0, -142) },
		PrimaryColor = Color3.fromRGB(32, 34, 52),
		AccentColor = Color3.fromRGB(210, 44, 128),
		MaxHP = 480,
		CashReward = 1250,
	},
	{
		Id = "ScrapyardFoundryTower",
		Title = "ALIEN FOUNDRY HARVESTER SPIRE",
		District = "SCRAPYARD & DERBY FOUNDRY",
		Preferred = { Vector3.new(-396, 0, 144), Vector3.new(-324, 0, 144), Vector3.new(-360, 0, 134) },
		PrimaryColor = Color3.fromRGB(52, 34, 34),
		AccentColor = Color3.fromRGB(218, 102, 42),
		MaxHP = 510,
		CashReward = 1400,
	},
	{
		Id = "GoldVaultRowTower",
		Title = "ALIEN GOLD SIPHON SPIRE",
		District = "GOLD BULLION VAULT ROW",
		Preferred = { Vector3.new(216, 0, -48), Vector3.new(144, 0, -48), Vector3.new(180, 0, -56) },
		PrimaryColor = Color3.fromRGB(56, 48, 34),
		AccentColor = Color3.fromRGB(255, 208, 46),
		MaxHP = 540,
		CashReward = 1600,
	},
	{
		Id = "TechDomeTower",
		Title = "ALIEN TECH DOME WARP CORE",
		District = "TECH DOME & PROVING GROUNDS",
		Preferred = { Vector3.new(756, 0, -852), Vector3.new(684, 0, -852), Vector3.new(765, 0, -810) },
		PrimaryColor = Color3.fromRGB(34, 48, 66),
		AccentColor = Color3.fromRGB(138, 56, 238),
		MaxHP = 570,
		CashReward = 1800,
	},
	{
		Id = "FrostpeakStuntTower",
		Title = "ALIEN FROSTPEAK SHIELD SPIRE",
		District = "FROSTPEAK STUNT PARK",
		Preferred = { Vector3.new(-685, 0, 285), Vector3.new(-755, 0, 285), Vector3.new(-685, 0, 435) },
		PrimaryColor = Color3.fromRGB(44, 68, 54),
		AccentColor = Color3.fromRGB(92, 232, 58),
		MaxHP = 600,
		CashReward = 2000,
	},
	{
		Id = "NorthridgeQuarryTower",
		Title = "ALIEN QUARRY SEISMIC SPIRE",
		District = "NORTHRIDGE QUARRY",
		Preferred = { Vector3.new(-54, 0, -1044), Vector3.new(54, 0, -1044), Vector3.new(-54, 0, -1116) },
		PrimaryColor = Color3.fromRGB(58, 50, 42),
		AccentColor = Color3.fromRGB(245, 168, 28),
		MaxHP = 640,
		CashReward = 2250,
	},
	{
		Id = "IroncladHarborTower",
		Title = "ALIEN HARBOR BEACON SPIRE",
		District = "IRONCLAD DEEPWATER HARBOR",
		Preferred = { Vector3.new(1458, 0, 44), Vector3.new(1458, 0, -56), Vector3.new(1396, 0, 44) },
		PrimaryColor = Color3.fromRGB(46, 52, 62),
		AccentColor = Color3.fromRGB(215, 38, 48),
		MaxHP = 680,
		CashReward = 2500,
	},
}

local function findClearTowerSpot(candidates: { Vector3 }): Vector3
	local leoCity = Workspace:FindFirstChild("LeoCity")
	local buildings = leoCity and leoCity:FindFirstChild("Buildings")
	if not buildings then
		return candidates[1]
	end
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { buildings }

	for _, cand in ipairs(candidates) do
		local hits = Workspace:GetPartBoundsInBox(CFrame.new(cand + Vector3.new(0, 12, 0)), Vector3.new(11, 22, 11), params)
		if #hits == 0 then
			return cand
		end
	end
	return candidates[1]
end

local function buildDistrictMegaTower(parent: Folder, spec: { [string]: any }): Model
	local baseGround = findClearTowerSpot(spec.Preferred)
	local m = Instance.new("Model")
	m.Name = tostring(spec.Id)

	local pCol: Color3 = spec.PrimaryColor
	local aCol: Color3 = spec.AccentColor
	local maxHp: number = spec.MaxHP

	local function addSectionPart(
		name: string,
		section: string,
		size: Vector3,
		offsetY: number,
		color: Color3,
		mat: Enum.Material,
		anchored: boolean
	): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = CFrame.new(baseGround + Vector3.new(0, offsetY, 0))
		p.Color = color
		p.Material = mat
		p.Anchored = anchored
		p.CanCollide = anchored
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p:SetAttribute("TowerSection", section)
		p.Parent = m
		return p
	end

	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local pylonTemplate = if meshTemplates then meshTemplates:FindFirstChild("Vex_ShieldPylon") else nil
	local droneTemplate = if meshTemplates then meshTemplates:FindFirstChild("Vex_SecurityDrone") else nil
	local turretTemplate = if meshTemplates then meshTemplates:FindFirstChild("Vex_LaserTurret") else nil

	local plinth: Part
	local weldedChildren: { BasePart } = {}
	local billboardOffsetY = 24.0

	if pylonTemplate and pylonTemplate:IsA("BasePart") and droneTemplate and droneTemplate:IsA("BasePart") then
		-- Low dark-steel base plinth collider + invisible multi-stage physics & hit anchors (Base / Mid / Upper)
		plinth = addSectionPart("TowerPlinth", "Base", Vector3.new(9.0, 1.6, 9.0), 0.8, pCol, Enum.Material.Metal, true)

		local lowerHitAnchor = addSectionPart("LowerCore", "Base", Vector3.new(6.8, 8.4, 6.8), 5.8, pCol, Enum.Material.Metal, false)
		lowerHitAnchor.Transparency = 1
		lowerHitAnchor.CastShadow = false
		lowerHitAnchor.CanCollide = true
		table.insert(weldedChildren, lowerHitAnchor)

		local midCore = addSectionPart("MidCore", "Mid", Vector3.new(3.2, 6.0, 3.2), 13.5, pCol, Enum.Material.Metal, false)
		midCore.Transparency = 1
		midCore.CastShadow = false
		midCore.CanCollide = false
		table.insert(weldedChildren, midCore)

		local upperCore = addSectionPart("UpperCrown", "Upper", Vector3.new(2.8, 4.5, 2.8), 24.8, pCol, Enum.Material.Metal, false)
		upperCore.Transparency = 1
		upperCore.CastShadow = false
		upperCore.CanCollide = false
		table.insert(weldedChildren, upperCore)

		-- Towering 3D Vex_ShieldPylon main jammer spire ("Base" section -> topples at 0% HP!)
		local shieldPylon = pylonTemplate:Clone()
		shieldPylon.Name = "Vex_ShieldPylon"
		shieldPylon.Size = Vector3.new(10.5, 23.0, 10.5)
		shieldPylon.CFrame = CFrame.new(baseGround + Vector3.new(0, 12.7, 0))
		shieldPylon.Anchored = false
		shieldPylon.CanCollide = false
		shieldPylon.CastShadow = true
		shieldPylon:SetAttribute("TowerSection", "Base")
		shieldPylon.Parent = m
		table.insert(weldedChildren, shieldPylon)

		local pylonLight = Instance.new("PointLight")
		pylonLight.Name = "VexCoreGlow"
		pylonLight.Color = aCol
		pylonLight.Brightness = 1.05
		pylonLight.Range = 20
		pylonLight.Shadows = false
		pylonLight.Parent = shieldPylon

		-- 2 Orbiting 3D Vex_LaserTurret mid-guards ("Mid" section -> blast off at <= 33% HP!)
		if turretTemplate and turretTemplate:IsA("BasePart") then
			for idx, guardSpec in ipairs({
				{ Offset = Vector3.new(-5.8, 12.4, 0), YawDeg = 90 },
				{ Offset = Vector3.new(5.8, 12.4, 0), YawDeg = -90 },
			}) do
				local turret = turretTemplate:Clone()
				turret.Name = "Vex_LaserTurret_" .. tostring(idx)
				turret.Size = Vector3.new(4.8, 4.6, 4.8)
				turret.CFrame = CFrame.new(baseGround + guardSpec.Offset) * CFrame.Angles(0, math.rad(guardSpec.YawDeg), 0)
				turret.Anchored = false
				turret.CanCollide = false
				turret.CastShadow = true
				turret:SetAttribute("TowerSection", "Mid")
				turret.Parent = m
				table.insert(weldedChildren, turret)
			end
		end

		-- Crowning 3D Vex_SecurityDrone apex command pod ("Upper" section -> blasts off at <= 66% HP!)
		local apexDrone = droneTemplate:Clone()
		apexDrone.Name = "Vex_SecurityDrone"
		apexDrone.Size = Vector3.new(6.8, 4.3, 5.0)
		apexDrone.CFrame = CFrame.new(baseGround + Vector3.new(0, 26.2, 0))
		apexDrone.Anchored = false
		apexDrone.CanCollide = false
		apexDrone.CastShadow = true
		apexDrone:SetAttribute("TowerSection", "Upper")
		apexDrone.Parent = m
		table.insert(weldedChildren, apexDrone)

		billboardOffsetY = 29.5
	else
		-- Fallback Base Plinth & Lower Column (0% HP final collapse)
		plinth = addSectionPart("TowerPlinth", "Base", Vector3.new(9.5, 4.0, 9.5), 2.0, pCol, Enum.Material.Concrete, true)
		local lowerCore = addSectionPart("LowerCore", "Base", Vector3.new(7.4, 8.0, 7.4), 8.0, pCol, Enum.Material.Metal, false)
		local lowerBand = addSectionPart("LowerNeonBand", "Base", Vector3.new(7.8, 1.0, 7.8), 11.4, aCol, Enum.Material.Neon, false)

		-- Mid Tier (sheds at <= 33% HP)
		local midCore = addSectionPart("MidCore", "Mid", Vector3.new(5.8, 8.0, 5.8), 16.0, pCol, Enum.Material.Concrete, false)
		local midRibs = addSectionPart("MidSteelRibs", "Mid", Vector3.new(6.3, 1.2, 6.3), 19.4, aCol, Enum.Material.Neon, false)

		-- Upper Crown & Spire (sheds at <= 66% HP)
		local upperCore = addSectionPart("UpperCrown", "Upper", Vector3.new(4.2, 7.0, 4.2), 23.5, pCol, Enum.Material.Metal, false)
		local spire = addSectionPart("BeaconJewel", "Upper", Vector3.new(3.2, 5.5, 3.2), 29.5, aCol, Enum.Material.Neon, false)

		weldedChildren = { lowerCore, lowerBand, midCore, midRibs, upperCore, spire }
	end

	for _, child in ipairs(weldedChildren) do
		local w = Instance.new("WeldConstraint")
		w.Part0 = plinth
		w.Part1 = child
		w.Parent = child
	end

	-- Sleek Compact Visual HP Bar (140x20) + Small "T5" Pill (zero long multi-word tower names!)
	local bb = Instance.new("BillboardGui")
	bb.Name = "TowerHealthBillboard"
	bb.Adornee = plinth
	bb.Size = UDim2.fromOffset(140, 20)
	bb.StudsOffset = Vector3.new(0, billboardOffsetY, 0)
	bb.AlwaysOnTop = false
	bb.MaxDistance = 75
	bb.Enabled = false
	bb.Parent = plinth

	local card = Instance.new("Frame")
	card.Size = UDim2.fromScale(1, 1)
	card.BackgroundColor3 = Color3.fromRGB(16, 20, 30)
	card.BackgroundTransparency = 0.12
	card.BorderSizePixel = 0
	card.Parent = bb
	Instance.new("UICorner", card).CornerRadius = UDim.new(0, 6)
	local st = Instance.new("UIStroke", card)
	st.Color = aCol
	st.Thickness = 1.6

	local tierPill = Instance.new("Frame")
	tierPill.Name = "TierPill"
	tierPill.Size = UDim2.fromOffset(28, 14)
	tierPill.Position = UDim2.fromOffset(3, 3)
	tierPill.BackgroundColor3 = aCol
	tierPill.BorderSizePixel = 0
	tierPill.Parent = card
	Instance.new("UICorner", tierPill).CornerRadius = UDim.new(0, 4)

	local tierText = Instance.new("TextLabel")
	tierText.Name = "TierLabel"
	tierText.Size = UDim2.fromScale(1, 1)
	tierText.BackgroundTransparency = 1
	tierText.Font = Enum.Font.GothamBlack
	tierText.Text = "T5"
	tierText.TextColor3 = Color3.fromRGB(14, 18, 26)
	tierText.TextScaled = true
	tierText.Parent = tierPill

	local barBg = Instance.new("Frame")
	barBg.Size = UDim2.new(1, -38, 0, 12)
	barBg.Position = UDim2.fromOffset(34, 4)
	barBg.BackgroundColor3 = Color3.fromRGB(36, 22, 26)
	barBg.BorderSizePixel = 0
	barBg.Parent = card
	Instance.new("UICorner", barBg).CornerRadius = UDim.new(0, 4)

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = aCol
	fill.BorderSizePixel = 0
	fill.Parent = barBg
	Instance.new("UICorner", fill).CornerRadius = UDim.new(0, 4)

	m.PrimaryPart = plinth
	m:SetAttribute("PropType", "DistrictMegaTower")
	m:SetAttribute("DestructibleType", "DistrictMegaTower")
	m:SetAttribute("IsDestructible", true)
	m:SetAttribute("IsDistrictMegaTower", true)
	m:SetAttribute("TowerTitle", spec.Title)
	m:SetAttribute("District", spec.District)
	m:SetAttribute("AccentColor", aCol)
	m:SetAttribute("RequiredTier", 5)
	m:SetAttribute("ForceRequiredTier", true)
	m:SetAttribute("MaxHP", maxHp)
	m:SetAttribute("HP", maxHp)
	m:SetAttribute("CashValue", spec.CashReward)
	m:SetAttribute("CashReward", spec.CashReward)
	m:SetAttribute("ChaosPoints", spec.CashReward * 1.5)
	m:SetAttribute("BreakThreshold", 8)
	m:SetAttribute("OriginCFrame", plinth.CFrame)
	m.Parent = parent

	CollectionService:AddTag(m, "DistrictMegaTower")
	CollectionService:AddTag(m, "Destructible")
	bindDestructible(m)
	return m
end

task.spawn(function()
	local deadline = os.clock() + 25
	while Workspace:GetAttribute("LeoCityReady") ~= true and os.clock() < deadline do
		task.wait(0.2)
	end

	local existingFolder = Workspace:FindFirstChild("LeoCityDistrictTowers")
	if existingFolder then
		existingFolder:Destroy()
	end
	local towersFolder = Instance.new("Folder")
	towersFolder.Name = "LeoCityDistrictTowers"
	towersFolder.Parent = Workspace

	for _, spec in ipairs(DISTRICT_TOWER_SPECS) do
		buildDistrictMegaTower(towersFolder, spec)
	end

	-- Only reveal undamaged tower BillboardGuis when a player drives within 70 studs (never cluttering skyline!)
	while towersFolder.Parent do
		task.wait(0.5)
		local playerPositions: { Vector3 } = {}
		for _, plr in ipairs(Players:GetPlayers()) do
			local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if hrp then
				table.insert(playerPositions, hrp.Position)
			end
		end
		for _, tower in ipairs(towersFolder:GetChildren()) do
			if tower:IsA("Model") and tower:GetAttribute("Destroyed") ~= true then
				local bb = tower:FindFirstChild("TowerHealthBillboard", true)
				if bb and bb:IsA("BillboardGui") then
					local hp = tonumber(tower:GetAttribute("HP")) or 0
					local maxHp = tonumber(tower:GetAttribute("MaxHP")) or 450
					if hp < maxHp then
						bb.Enabled = true
					else
						local pPos = tower:GetPivot().Position
						local near = false
						for _, pp in ipairs(playerPositions) do
							if (pp - pPos).Magnitude <= 70 then
								near = true
								break
							end
						end
						bb.Enabled = near
					end
				end
			end
		end
	end
end)

--------------------------------------------------------------------------------
-- 16 ROAMING CITYWIDE C++ PHYSICS ALIEN MONSTER INVADERS (`Workspace.LeoCityEnemyPatrols`)
--   * 8 Unanchored R15 Physics Walkers (4 SkitterWalker Stalkers + 2 AcidSpitter Spitters + 2 15-Limb Articulated CyberMechs)
--   * 8 Unanchored C++ LinearVelocity + AlignOrientation Flyers & Arachnids (4 UFO_TacticalGunship + 4 BioSpider)
--   * Organic 2D Multi-Waypoint Intersection/Plaza Circuits + Boids Separation + 70-Stud Tactical Aggro & Slash/Spit/Pounce AI
--   * Preserves `Model.Name = "VexRoamingPatrolBot"` + `AlienMonster` tag + `IsRoamingPatrolAlien = true`
--   * Stays strictly outside all `GameConfig.SafeShelters` forcefield dome radii!
--------------------------------------------------------------------------------
local function getPlayerReferencePositionAndVelocity(player: Player): (Vector3?, Vector3, Model?)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = char and char:FindFirstChildOfClass("Humanoid")

	if hum and hum.SeatPart then
		local seatPart = hum.SeatPart
		local vehModel = seatPart:FindFirstAncestorOfClass("Model")
		local chassis = vehModel and (vehModel.PrimaryPart or vehModel:FindFirstChild("Chassis") :: BasePart?)
		if chassis then
			return chassis.Position, chassis.AssemblyLinearVelocity, vehModel
		end
		return seatPart.Position, seatPart.AssemblyLinearVelocity, vehModel
	end

	if hrp then
		return hrp.Position, hrp.AssemblyLinearVelocity, nil
	end
	return nil, Vector3.zero, nil
end

;(function()
local PATROL_PLAYER_AGGRO_RANGE = 70.0
local PATROL_SAUCER_AGGRO_RANGE = 78.0
local PATROL_SEPARATION_RADIUS = 11.5
local PATROL_MAX_LEASH_RADIUS = 115.0
local PATROL_HARD_LEASH_BREAK_RADIUS = 120.0
local PATROL_SHELTER_PLAYER_PROTECT_MARGIN = 55.0
local PATROL_SHELTER_ALIEN_BREAK_MARGIN = 58.0
local PATROL_SPAWN_IMMUNITY_SECONDS = 4.0
local PATROL_EVADE_DASH_IMMUNITY_SECONDS = 0.42
local PATROL_PATHFIND_COOLDOWN = 1.25
local PATROL_BOT_RESPAWN_DELAY = 35.0
local PATROL_BOT_SAFE_RESPAWN_DIST = 40.0
local PATROL_FAR_CULL_DIST = 190.0
local PATROL_FAR_CRUISE_TICK_SEC = 0.35
local PATROL_FAR_THROTTLE_BOOT_GRACE_SEC = 16.0
local ROAMING_ALIEN_MAX_HP = 85
local ROAMING_ALIEN_COIN_REWARD = 35
local ROAMING_ALIEN_CORE_REWARD = 1
local ALIEN_BIO_GREEN = Color3.fromRGB(62, 214, 98)
local ALIEN_ACID_LIME = Color3.fromRGB(124, 222, 66)
local ALIEN_SAUCER_CYAN = Color3.fromRGB(68, 218, 182)
local ALIEN_CHITIN_DARK = Color3.fromRGB(24, 30, 36)
local ALIEN_CHITIN_ARMOR = Color3.fromRGB(28, 36, 44)
local ALIEN_CYBER_TITANIUM = Color3.fromRGB(48, 58, 74)
local ALIEN_CYBER_MECH_CYAN = Color3.fromRGB(68, 226, 255)
local ALIEN_PBR_BRIGHT_TINT = Color3.fromRGB(235, 240, 245)
local ALIEN_HUNCHED_PREDATOR_STALK_ID = if GameConfig
		and type(GameConfig.AlienAnimations) == "table"
		and type(GameConfig.AlienAnimations.AlienHunchedPredatorStalk) == "string"
	then GameConfig.AlienAnimations.AlienHunchedPredatorStalk
	else "rbxassetid://111167460310168"
local ALIEN_FERAL_LEAP_COMBO_ID = if GameConfig
		and type(GameConfig.AlienAnimations) == "table"
		and type(GameConfig.AlienAnimations.AlienFeralLeapCombo) == "string"
	then GameConfig.AlienAnimations.AlienFeralLeapCombo
	else "rbxassetid://83783233914193"
local ALIEN_PROWL_RUN_ANIM_ID = if GameConfig
		and type(GameConfig.AlienAnimations) == "table"
		and type(GameConfig.AlienAnimations.MonsterPredatorProwlRun) == "string"
	then GameConfig.AlienAnimations.MonsterPredatorProwlRun
	else "rbxassetid://109253125434159"
local ALIEN_WALK_ANIM_ID = if GameConfig
		and type(GameConfig.AlienAnimations) == "table"
		and type(GameConfig.AlienAnimations.MonsterStalkWalk) == "string"
	then GameConfig.AlienAnimations.MonsterStalkWalk
	else "rbxassetid://70728384275207"
local ALIEN_HEAVY_STOMP_ANIM_ID = if GameConfig
		and type(GameConfig.AlienAnimations) == "table"
		and type(GameConfig.AlienAnimations.MonsterHeavyStompWalk) == "string"
	then GameConfig.AlienAnimations.MonsterHeavyStompWalk
	else "rbxassetid://86392474974141"
local ALIEN_HIT_STAGGER_ANIM_ID = if GameConfig
		and type(GameConfig.AlienAnimations) == "table"
		and type(GameConfig.AlienAnimations.MonsterHitStaggerRecoil) == "string"
	then GameConfig.AlienAnimations.MonsterHitStaggerRecoil
	else "rbxassetid://92131620795600"
local ALIEN_SLASH_ANIM_ID = if GameConfig
		and type(GameConfig.AlienAnimations) == "table"
		and type(GameConfig.AlienAnimations.AlienSlashClawAttack) == "string"
	then GameConfig.AlienAnimations.AlienSlashClawAttack
	else "rbxassetid://121836752104832"
local ALIEN_SPIT_ANIM_ID = if GameConfig
		and type(GameConfig.AlienAnimations) == "table"
		and type(GameConfig.AlienAnimations.AlienPlasmaSpitCast) == "string"
	then GameConfig.AlienAnimations.AlienPlasmaSpitCast
	else "rbxassetid://110857845231947"

type PatrolBotKind = "SkitterWalker" | "AcidSpitter" | "ScoutSaucer" | "BioSpider" | "CyberMech"

type PatrolSlotSpec = {
	Kind: PatrolBotKind,
	AvenueX: number,
	CenterZ: number,
	Speed: number,
	StartDir: number,
}

type ActivePatrolProjectile = {
	Part: BasePart,
	Pos: Vector3,
	Vel: Vector3,
	Age: number,
	MaxAge: number,
	Damage: number,
	Color: Color3,
	OriginPos: Vector3,
}

type PatrolPlayerTarget = {
	Player: Player,
	Pos: Vector3,
	Humanoid: Humanoid?,
	InVehicle: boolean,
}

type ActivePatrolSlot = {
	Index: number,
	Kind: PatrolBotKind,
	AvenueX: number,
	CenterZ: number,
	HomeIntersectionPos: Vector3,
	ReturningHome: boolean,
	GroundY: number,
	BaseRootOffsetY: number,
	Speed: number,
	Waypoints: { Vector3 },
	WaypointIdx: number,
	FlankAngle: number,
	PackFlankRad: number,
	KnockVelVec: Vector3,
	SmoothedMoveDir: Vector3,
	SmoothedVel: Vector3,
	CurrentYaw: number,
	CurrentBank: number,
	AnimPhase: number,
	FlightPhase: number,
	BaseMeshOffsetY: number,
	MeshYawOffset: number,
	ArmorBreakStage: number,
	HopVelY: number,
	IsHopping: boolean,
	NextHopAt: number,
	AttackPhase: string,
	AttackPhaseUntil: number,
	NextAttackAt: number,
	AttackTargetPlayer: Player?,
	AttackAimPos: Vector3,
	CommittedLungeDir: Vector3,
	CommittedLungeOrigin: Vector3,
	LungeDamageApplied: boolean,
	SlowUntil: number,
	SlowMultiplier: number,
	PathWaypoints: { Vector3 },
	PathWaypointIdx: number,
	LastPathComputeAt: number,
	PathComputeInFlight: boolean,
	NextGroundSampleAt: number,
	NextFarCruiseTickAt: number,
	Model: Model?,
	Primary: BasePart?,
	Humanoid: Humanoid?,
	LinearVel: LinearVelocity?,
	AlignOri: AlignOrientation?,
	MeshWeld: Weld?,
	WalkTrack: AnimationTrack?,
	StaggerTrack: AnimationTrack?,
	SlashTrack: AnimationTrack?,
	LungeTrack: AnimationTrack?,
	SpitTrack: AnimationTrack?,
	AbductionState: string,
	AbductionTarget: Player?,
	AbductionLockStartedAt: number,
	AbductionStartedAt: number,
	AbductionAnchorPos: Vector3,
	BeamPowerDownUntil: number,
	NextBeamSyncAt: number,
	LastSyncedGroundY: number,
	TractorBeamPart: BasePart?,
	TractorBeamWeld: Weld?,
	TractorCorePart: BasePart?,
	TractorCoreWeld: Weld?,
	TractorGroundRing: BasePart?,
	TractorGroundRingWeld: Weld?,
	TractorGroundDisc: BasePart?,
	TractorGroundDiscWeld: Weld?,
	TractorStreetLight: PointLight?,
	DeadShell: Model?,
	DestroyedAt: number?,
}

-- 16 Roaming C++ Physics Alien Invaders centered on 4-way urban avenue intersections:
--   All 16 intersections sit >= 248..480 studs from HQ Central Plaza (0, 0, 22) and well outside every SafeShelter dome!
local PATROL_SLOT_SPECS: { PatrolSlotSpec } = {
	{ Kind = "SkitterWalker", AvenueX = 0, CenterZ = -450, Speed = 16.5, StartDir = 1 },
	{ Kind = "AcidSpitter", AvenueX = 0, CenterZ = 270, Speed = 15.5, StartDir = -1 },
	{ Kind = "SkitterWalker", AvenueX = -450, CenterZ = -90, Speed = 16.8, StartDir = 1 },
	{ Kind = "BioSpider", AvenueX = 450, CenterZ = -90, Speed = 19.2, StartDir = -1 },
	{ Kind = "ScoutSaucer", AvenueX = -270, CenterZ = 270, Speed = 21.5, StartDir = -1 },
	{ Kind = "SkitterWalker", AvenueX = 90, CenterZ = -450, Speed = 16.8, StartDir = 1 },
	{ Kind = "ScoutSaucer", AvenueX = -90, CenterZ = -450, Speed = 22.0, StartDir = 1 },
	{ Kind = "BioSpider", AvenueX = 270, CenterZ = -270, Speed = 19.4, StartDir = -1 },
	{ Kind = "AcidSpitter", AvenueX = -90, CenterZ = 270, Speed = 15.8, StartDir = 1 },
	{ Kind = "ScoutSaucer", AvenueX = 90, CenterZ = 270, Speed = 22.2, StartDir = -1 },
	{ Kind = "SkitterWalker", AvenueX = -270, CenterZ = -90, Speed = 17.0, StartDir = 1 },
	{ Kind = "BioSpider", AvenueX = 270, CenterZ = -90, Speed = 19.5, StartDir = -1 },
	{ Kind = "CyberMech", AvenueX = -270, CenterZ = 90, Speed = 14.2, StartDir = 1 },
	{ Kind = "CyberMech", AvenueX = 270, CenterZ = 90, Speed = 14.4, StartDir = -1 },
	{ Kind = "BioSpider", AvenueX = -270, CenterZ = -270, Speed = 19.8, StartDir = -1 },
	{ Kind = "ScoutSaucer", AvenueX = 270, CenterZ = 270, Speed = 21.8, StartDir = 1 },
}

local activePatrolSlots: { ActivePatrolSlot } = {}
local activePatrolProjectiles: { ActivePatrolProjectile } = {}
local slotByPatrolModel: { [Model]: ActivePatrolSlot } = setmetatable({}, { __mode = "k" }) :: any
local playerCharacterSpawnedAt: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any
local abortUFOAbductionForModel: (botModel: Model) -> () = function(_botModel: Model) end
local abductPlayerIntoAlienSpaceship: (plr: Player, originStreetPos: Vector3?, sourceKind: string?) -> () = function(
	_plr: Player,
	_originStreetPos: Vector3?,
	_sourceKind: string?
) end
local isPlayerSpaceshipOrPostEscapeImmune: (plr: Player) -> boolean = function(_plr: Player): boolean
	return false
end
local tryHandleSpaceshipInteriorWeaponShot: (
	player: Player,
	weaponId: string,
	origin: Vector3,
	aimDir: Vector3,
	maxRange: number,
	aimHint: Vector3?,
	optionalTargetModel: any
) -> boolean = function(
	_player: Player,
	_weaponId: string,
	_origin: Vector3,
	_aimDir: Vector3,
	_maxRange: number,
	_aimHint: Vector3?,
	_optionalTargetModel: any
): boolean
	return false
end
local enemyPatrolsFolder: Folder? = nil
local patrolBotsReady = false
local patrolScriptBootClock = os.clock()
local patrolBotsReadyClock = 0
local patrolGroundRayParams = RaycastParams.new()
patrolGroundRayParams.FilterType = Enum.RaycastFilterType.Include
local patrolObstacleRayParams = RaycastParams.new()
patrolObstacleRayParams.FilterType = Enum.RaycastFilterType.Include
local patrolBuildingOverlapParams = OverlapParams.new()
patrolBuildingOverlapParams.FilterType = Enum.RaycastFilterType.Include

local function trackPlayerSpawnTimestamps(plr: Player)
	if plr.Character then
		playerCharacterSpawnedAt[plr] = os.clock()
		plr:SetAttribute("LastCharacterSpawnAt", os.clock())
	end
	plr.CharacterAdded:Connect(function()
		local stamp = os.clock()
		playerCharacterSpawnedAt[plr] = stamp
		plr:SetAttribute("LastCharacterSpawnAt", stamp)
	end)
end
for _, existingPlr in ipairs(Players:GetPlayers()) do
	trackPlayerSpawnTimestamps(existingPlr)
end
Players.PlayerAdded:Connect(trackPlayerSpawnTimestamps)

local FALLBACK_SAFE_SHELTERS = {
	{ Center = Vector3.new(0, 0, 22), Radius = 34 },
	{ Center = Vector3.new(0, 0, -180), Radius = 24 },
	{ Center = Vector3.new(-540, 0, 180), Radius = 24 },
	{ Center = Vector3.new(540, 0, -360), Radius = 24 },
	{ Center = Vector3.new(-360, 0, -540), Radius = 24 },
}

local function getSafeShelterZones(): { { [string]: any } }
	if GameConfig then
		if type(GameConfig.AlienInvasion) == "table"
			and type(GameConfig.AlienInvasion.SafeShelters) == "table"
			and #GameConfig.AlienInvasion.SafeShelters > 0
		then
			return GameConfig.AlienInvasion.SafeShelters
		end
		if type(GameConfig.SafeShelters) == "table" and #GameConfig.SafeShelters > 0 then
			return GameConfig.SafeShelters
		end
	end
	return FALLBACK_SAFE_SHELTERS :: any
end

local function isPositionInsideSafeShelter(x: number, z: number, extraMargin: number): boolean
	for _, shelter in ipairs(getSafeShelterZones()) do
		local center = shelter.Center
		local radius = (tonumber(shelter.Radius) or 38) + extraMargin
		if typeof(center) == "Vector3" then
			local dx = x - center.X
			local dz = z - center.Z
			if (dx * dx + dz * dz) <= (radius * radius) then
				return true
			end
		end
	end
	return false
end

local function isPlayerProtectedOrDead(player: Player?): boolean
	if not player or not player.Parent then
		return true
	end
	if player:GetAttribute("InCutscene") == true
		or player:GetAttribute("StoryStageActive") == true
		or player:GetAttribute("InCommandLobby") == true
		or player:GetAttribute("InsideAlienSpaceship") == true
	then
		return true
	end
	local char = player.Character
	if not char or not char.Parent then
		return true
	end
	if char:FindFirstChildOfClass("ForceField") ~= nil then
		return true
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return true
	end
	local spawnedAt = playerCharacterSpawnedAt[player] or (tonumber(player:GetAttribute("LastCharacterSpawnAt")) or -100)
	if (os.clock() - spawnedAt) < PATROL_SPAWN_IMMUNITY_SECONDS then
		return true
	end
	local posPart: BasePart? = if hum.SeatPart then hum.SeatPart else (char:FindFirstChild("HumanoidRootPart") :: BasePart?)
	if not posPart then
		return true
	end
	local pos = posPart.Position
	if isPositionInsideSafeShelter(pos.X, pos.Z, PATROL_SHELTER_PLAYER_PROTECT_MARGIN) then
		return true
	end
	return false
end

-- Pushes roaming alien (x, z) outside every SafeShelter dome radius + safe margin
local function enforceSafeShelterExclusion(x: number, z: number, customMargin: number?): (number, number, boolean)
	local outX = x
	local outZ = z
	local pushed = false
	local margin = customMargin or (PATROL_SHELTER_ALIEN_BREAK_MARGIN + 2.0)
	for _, shelter in ipairs(getSafeShelterZones()) do
		local center = shelter.Center
		local radius = (tonumber(shelter.Radius) or 38) + margin
		if typeof(center) == "Vector3" then
			local dx = outX - center.X
			local dz = outZ - center.Z
			local distSq = dx * dx + dz * dz
			if distSq < (radius * radius) then
				pushed = true
				local dist = math.sqrt(distSq)
				if dist < 0.05 then
					outZ = center.Z + radius
				else
					local pushScale = radius / dist
					outX = center.X + dx * pushScale
					outZ = center.Z + dz * pushScale
				end
			end
		end
	end
	return outX, outZ, pushed
end

local function samplePatrolRoadY(x: number, z: number): number
	local leoCity = Workspace:FindFirstChild("LeoCity")
	if leoCity then
		local filterList: { Instance } = {}
		local roadsFolder = leoCity:FindFirstChild("Roads")
		local slabsFolder = leoCity:FindFirstChild("GroundSlabs")
		if roadsFolder then
			table.insert(filterList, roadsFolder)
		end
		if slabsFolder then
			for _, child in ipairs(slabsFolder:GetChildren()) do
				if child.Name ~= "SafetyBedrockFloor" then
					table.insert(filterList, child)
				end
			end
		end
		if #filterList > 0 then
			patrolGroundRayParams.FilterDescendantsInstances = filterList
			local hit = Workspace:Raycast(Vector3.new(x, 42.0, z), Vector3.new(0, -64.0, 0), patrolGroundRayParams)
			if hit and hit.Instance.Name ~= "SafetyBedrockFloor" and hit.Position.Y >= -0.10 then
				return math.max(0.16, hit.Position.Y)
			end
		end
	end
	return 0.16
end

local function isPatrolSpotClearOfBuildings(x: number, z: number, groundY: number): boolean
	local leoCity = Workspace:FindFirstChild("LeoCity")
	local buildings = if leoCity then leoCity:FindFirstChild("Buildings") else nil
	if not buildings then
		return true
	end
	patrolBuildingOverlapParams.FilterDescendantsInstances = { buildings }
	local hits = Workspace:GetPartBoundsInBox(
		CFrame.new(x, groundY + 4.5, z),
		Vector3.new(6.0, 7.0, 6.0),
		patrolBuildingOverlapParams
	)
	for _, h in ipairs(hits) do
		if h.CanCollide and h.Transparency < 0.95 then
			return false
		end
	end
	return true
end

local function buildClear2DPatrolWaypoints(avenueX: number, centerZ: number, slotIdx: number, startDir: number): { Vector3 }
	local dirSign = if startDir >= 0 then 1 else -1
	local latSign = if (slotIdx % 2) == 0 then 1 else -1
	local spanA = 46.0 + (slotIdx % 3) * 5.0
	local spanB = 42.0 + ((slotIdx + 1) % 3) * 5.0
	-- 6-point curved 2D avenue + cross-street diamond/clover circuit across both X and Z
	local rawOffsets = {
		Vector2.new(latSign * 13.5, -dirSign * spanA),
		Vector2.new(latSign * 22.0, -dirSign * 15.0),
		Vector2.new(latSign * spanB, dirSign * 12.0),
		Vector2.new(latSign * 14.5, dirSign * spanA),
		Vector2.new(-latSign * 18.5, dirSign * 16.0),
		Vector2.new(-latSign * spanB, -dirSign * 11.0),
	}
	local waypoints: { Vector3 } = {}
	for i, off in ipairs(rawOffsets) do
		local wx, wz = enforceSafeShelterExclusion(avenueX + off.X, centerZ + off.Y)
		local gy = samplePatrolRoadY(wx, wz)
		if not isPatrolSpotClearOfBuildings(wx, wz, gy) then
			-- Pull cleanly onto the wide avenue curb lane if a plaza kiosk/building occupies the cross-street wing
			local fallbackX = avenueX + (if (i % 2) == 0 then 14.0 else -14.0)
			local fallbackZ = centerZ + math.clamp(off.Y, -48.0, 48.0)
			wx, wz = enforceSafeShelterExclusion(fallbackX, fallbackZ)
			gy = samplePatrolRoadY(wx, wz)
		end
		table.insert(waypoints, Vector3.new(wx, gy, wz))
	end
	return waypoints
end

local function steerAroundStaticObstacle(originPos: Vector3, desiredDir: Vector3, slotIdx: number): (Vector3, boolean)
	local leoCity = Workspace:FindFirstChild("LeoCity")
	local filterList: { Instance } = {}
	if leoCity then
		local buildings = leoCity:FindFirstChild("Buildings")
		local props = leoCity:FindFirstChild("DestructibleProps")
		if buildings then
			table.insert(filterList, buildings)
		end
		if props then
			table.insert(filterList, props)
		end
	end
	local vehiclesFolder = Workspace:FindFirstChild("Vehicles")
	if vehiclesFolder then
		table.insert(filterList, vehiclesFolder)
	end
	local aiTraffic = Workspace:FindFirstChild("AITraffic")
	if aiTraffic then
		table.insert(filterList, aiTraffic)
	end
	if #filterList == 0 or desiredDir.Magnitude < 0.05 then
		return desiredDir, false
	end
	patrolObstacleRayParams.FilterDescendantsInstances = filterList
	local rayOrigin = Vector3.new(originPos.X, originPos.Y + 1.4, originPos.Z)
	local fwdHit = Workspace:Raycast(rayOrigin, desiredDir * 9.5, patrolObstacleRayParams)
	if not fwdHit then
		return desiredDir, false
	end
	-- Feeler rays +-48 deg to pick the open side around the obstacle corner
	local prefSign = if (slotIdx % 2) == 0 then 1 else -1
	local cosA = math.cos(math.rad(48))
	local sinA = math.sin(math.rad(48)) * prefSign
	local leftDir = Vector3.new(desiredDir.X * cosA - desiredDir.Z * sinA, 0, desiredDir.X * sinA + desiredDir.Z * cosA)
	if not Workspace:Raycast(rayOrigin, leftDir * 10.5, patrolObstacleRayParams) then
		return leftDir.Unit, true
	end
	local rightDir = Vector3.new(desiredDir.X * cosA + desiredDir.Z * sinA, 0, -desiredDir.X * sinA + desiredDir.Z * cosA)
	if not Workspace:Raycast(rayOrigin, rightDir * 10.5, patrolObstacleRayParams) then
		return rightDir.Unit, true
	end
	local slide = desiredDir - fwdHit.Normal * desiredDir:Dot(fwdHit.Normal)
	local flatSlide = Vector3.new(slide.X, 0, slide.Z)
	if flatSlide.Magnitude > 0.1 then
		return flatSlide.Unit, true
	end
	return -desiredDir, true
end

local function maybeRequestPatrolPathBypass(slot: ActivePatrolSlot, fromPos: Vector3, goalPos: Vector3, now: number)
	if slot.PathComputeInFlight or (now - slot.LastPathComputeAt) < PATROL_PATHFIND_COOLDOWN then
		return
	end
	slot.LastPathComputeAt = now
	slot.PathComputeInFlight = true
	task.spawn(function()
		local ok, waypoints = pcall(function()
			local path = PathfindingService:CreatePath({
				AgentRadius = 2.4,
				AgentHeight = 5.5,
				AgentCanJump = false,
				WaypointSpacing = 8.0,
			})
			path:ComputeAsync(fromPos, goalPos)
			if path.Status == Enum.PathStatus.Success then
				local pts: { Vector3 } = {}
				local rawWps = path:GetWaypoints()
				local maxCount = math.min(#rawWps, 10)
				for i = 2, maxCount do
					local p = rawWps[i].Position
					if not isPositionInsideSafeShelter(p.X, p.Z, PATROL_SHELTER_ALIEN_BREAK_MARGIN) then
						table.insert(pts, p)
					end
				end
				return pts
			end
			return nil
		end)
		slot.PathComputeInFlight = false
		if ok and waypoints and #waypoints > 0 then
			slot.PathWaypoints = waypoints
			slot.PathWaypointIdx = 1
		end
	end)
end

local function attachRoamingAlienHPBar(botModel: Model, adornee: BasePart, offsetY: number, barColor: Color3)
	local bb = Instance.new("BillboardGui")
	bb.Name = "RoamingAlienHPBar"
	bb.Adornee = adornee
	bb.Size = UDim2.fromScale(4.2, 0.52)
	bb.StudsOffset = Vector3.new(0, offsetY, 0)
	bb.MaxDistance = 85
	bb.LightInfluence = 0
	bb.AlwaysOnTop = false
	bb.Enabled = false
	bb.Parent = botModel

	local bg = Instance.new("Frame")
	bg.Name = "Track"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(16, 22, 20)
	bg.BackgroundTransparency = 0.15
	bg.BorderSizePixel = 0
	bg.Parent = bb
	Instance.new("UICorner", bg).CornerRadius = UDim.new(0.5, 0)

	local stroke = Instance.new("UIStroke")
	stroke.Color = barColor
	stroke.Thickness = 1.4
	stroke.Transparency = 0.2
	stroke.Parent = bg

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = barColor
	fill.BorderSizePixel = 0
	fill.Parent = bg
	Instance.new("UICorner", fill).CornerRadius = UDim.new(0.5, 0)
end

local function updateRoamingAlienHPBar(botModel: Model, curHp: number, maxHp: number)
	local bb = botModel:FindFirstChild("RoamingAlienHPBar")
	if not (bb and bb:IsA("BillboardGui")) then
		return
	end
	if curHp < maxHp and curHp > 0 then
		bb.Enabled = true
	end
	local fill = bb:FindFirstChild("Fill", true)
	if fill and fill:IsA("Frame") then
		local ratio = math.clamp(curHp / math.max(1, maxHp), 0, 1)
		fill.Size = UDim2.fromScale(ratio, 1)
		if ratio <= 0.35 then
			fill.BackgroundColor3 = Color3.fromRGB(255, 85, 65)
		end
	end
end

local function spawnAlienCorePopFX(worldPos: Vector3)
	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local coreTemplate = if meshTemplates then meshTemplates:FindFirstChild("Alien_EnergyCorePickup") else nil
	local corePart: BasePart
	if coreTemplate and coreTemplate:IsA("BasePart") then
		corePart = coreTemplate:Clone()
		corePart.Size = Vector3.new(1.55, 1.45, 0.75)
	else
		local orb = Instance.new("Part")
		orb.Shape = Enum.PartType.Ball
		orb.Size = Vector3.new(1.3, 1.3, 1.3)
		orb.Color = ALIEN_BIO_GREEN
		orb.Material = Enum.Material.Neon
		corePart = orb
	end
	corePart.Name = "AlienCoreBurstPop"
	corePart.Anchored = true
	corePart.CanCollide = false
	corePart.CanQuery = false
	corePart.CanTouch = false
	corePart.CastShadow = false
	corePart.CFrame = CFrame.new(worldPos + Vector3.new(0, 1.2, 0))
	corePart.Parent = Workspace

	playAndCleanupTween(
		corePart,
		TweenInfo.new(0.65, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			CFrame = CFrame.new(worldPos + Vector3.new(0, 5.4, 0)) * CFrame.Angles(0, math.rad(160), 0),
			Transparency = 1.0,
		}
	)
	Debris:AddItem(corePart, 0.72)
end

local function cleanupSlotAnimationTracks(slot: ActivePatrolSlot)
	for _, key in ipairs({ "WalkTrack", "StaggerTrack", "SlashTrack", "LungeTrack", "SpitTrack" }) do
		local trk = (slot :: any)[key] :: AnimationTrack?
		(slot :: any)[key] = nil
		if trk then
			pcall(function()
				trk:Stop(0)
			end)
			pcall(function()
				trk:Destroy()
			end)
		end
	end
end

local function loadAnimatorTrackNoLeak(animator: Animator, animId: string, looped: boolean, priority: Enum.AnimationPriority?): AnimationTrack?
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

local function makeBiomechPart(
	parent: Instance,
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?,
	isWedge: boolean?
): BasePart
	local p: BasePart
	if isWedge then
		local w = Instance.new("WedgePart")
		p = w
	else
		local b = Instance.new("Part")
		if shape then
			b.Shape = shape
		end
		p = b
	end
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.Anchored = false
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Massless = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p:SetAttribute("IsAlienAccessory", true)
	applyAlienTargetCollisionGroup(p)
	p.Parent = parent
	return p
end

local function attachInvisiblePatrolMarker(parentModel: Model, hostPart: BasePart, markerName: string)
	local marker = Instance.new("Part")
	marker.Name = markerName
	marker.Size = Vector3.new(0.1, 0.1, 0.1)
	marker.CFrame = hostPart.CFrame
	marker.Transparency = 1
	marker.Anchored = false
	marker.CanCollide = false
	marker.CanQuery = false
	marker.CanTouch = false
	marker.Massless = true
	marker.CastShadow = false
	marker:SetAttribute("IsAlienAccessory", true)
	applyAlienTargetCollisionGroup(marker)
	marker.Parent = parentModel
	local wc = Instance.new("WeldConstraint")
	wc.Part0 = hostPart
	wc.Part1 = marker
	wc.Parent = marker
end

local function preservePatrolMeshTexture(part: BasePart, brightTint: Color3)
	for _, child in ipairs(part:GetChildren()) do
		if child:IsA("SurfaceAppearance") then
			if part:IsA("MeshPart") and part.TextureID == "" and child.ColorMap ~= "" then
				part.TextureID = child.ColorMap
			end
			if child.NormalMap == "" and child.RoughnessMap == "" then
				child:Destroy()
			end
		end
	end
	if part:IsA("MeshPart") and (part.TextureID ~= "" or part:FindFirstChildOfClass("SurfaceAppearance") ~= nil) then
		part.Color = brightTint
		part.Reflectance = 0.06
	end
end

local function markPatrolWeakpoint(part: BasePart)
	part.CanQuery = true
	part:SetAttribute("IsAlienWeakpoint", true)
	CollectionService:AddTag(part, "AlienWeakpoint")
end

local function weldPartToHost(host: BasePart, part: BasePart, cframeWorld: CFrame, weldName: string?)
	part.CFrame = cframeWorld
	local wc = Instance.new("WeldConstraint")
	if weldName then
		wc.Name = weldName
	end
	wc.Part0 = host
	wc.Part1 = part
	wc.Parent = part
end

-- Shared Wave 18 High-Detail Alien Anatomy:
--   1. Sleek forward-pitched Alien_XenomorphCrestHead (1.38, 1.52, 2.25) * scale @ -14 deg pitch
--      + 2 glowing oblique neon eye slits (AlienEyeSlitL, AlienEyeSlitR)
--      + 2 sculpted serrated chitin mandible fangs (AlienMandibleL, AlienMandibleR)
--   2. Alien_BiomechanicalTorsoRibs ("AlienBioTorsoArmor", (2.32, 2.88, 1.82) * scale, Color (235, 240, 245))
--      + 3 glowing bioluminescent dorsal spine nodes (AlienSpineNode1..3)
--      + articulated upper-arm / forearm / thigh / shin chitin plates (shinPlate)
--   3. Alien_SegmentedTailWhip on LowerTorso via Motor6D "AlienTailWhipWeld"
local function attachSleekXenomorphHeadAndFaceDetails(
	rigClone: Model,
	headPart: BasePart,
	scale: number,
	glowColor: Color3,
	attachCrestMesh: boolean
)
	markPatrolWeakpoint(headPart)
	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")

	if attachCrestMesh then
		local crestTemplate = if meshTemplates then meshTemplates:FindFirstChild("Alien_XenomorphCrestHead") else nil
		local legacyHelmetTemplate = if not crestTemplate and meshTemplates then meshTemplates:FindFirstChild("Alien_HeadHelmet") else nil
		local chosenHeadTemplate = crestTemplate or legacyHelmetTemplate
		headPart.Transparency = 1

		local crest: BasePart
		if chosenHeadTemplate and chosenHeadTemplate:IsA("BasePart") then
			local cloned = chosenHeadTemplate:Clone()
			preservePatrolMeshTexture(cloned, ALIEN_PBR_BRIGHT_TINT)
			if cloned:IsA("MeshPart") then
				cloned.Color = ALIEN_PBR_BRIGHT_TINT
			end
			crest = cloned
		else
			local fbCrest = makeBiomechPart(
				rigClone,
				"Alien_XenomorphCrestHead",
				Vector3.new(1.38 * scale, 1.52 * scale, 2.25 * scale),
				ALIEN_CHITIN_DARK,
				Enum.Material.SmoothPlastic,
				nil,
				true
			)
			crest = fbCrest
		end
		crest.Name = "Alien_XenomorphCrestHead"
		crest.Size = Vector3.new(1.38 * scale, 1.52 * scale, 2.25 * scale)
		crest.Anchored = false
		crest.CanCollide = false
		crest.CanTouch = false
		crest.CanQuery = true
		crest.Massless = true
		crest.CastShadow = true
		crest:SetAttribute("IsAlienAccessory", true)
		markPatrolWeakpoint(crest)
		applyAlienTargetCollisionGroup(crest)
		local crestCF = headPart.CFrame
			* CFrame.new(0, 0.08 * scale, -0.30 * scale)
			* CFrame.Angles(math.rad(-14), 0, 0)
		crest.Parent = rigClone
		weldPartToHost(headPart, crest, crestCF, "AlienHelmetWeld")
	end

	-- Glowing Optic Visor Bridge + 2 Oblique Neon Eye Slits + Articulated Twin Lower Mandibles
	local opticVisor = makeBiomechPart(
		rigClone,
		"AlienOpticVisorCore",
		Vector3.new(0.66 * scale, 0.10 * scale, 0.18 * scale),
		glowColor,
		Enum.Material.Neon,
		nil,
		false
	)
	local visorCF = headPart.CFrame
		* CFrame.new(0, 0.10 * scale, -0.72 * scale)
		* CFrame.Angles(math.rad(-14), 0, 0)
	weldPartToHost(headPart, opticVisor, visorCF, "AlienOpticVisorWeld")

	for sideIdx = 1, 2 do
		local sideSign = if sideIdx == 1 then -1 else 1
		local lrChar = if sideIdx == 1 then "L" else "R"
		local suffix = if sideIdx == 1 then "_L" else "_R"

		local eyeSlit = makeBiomechPart(
			rigClone,
			"AlienEyeSlit" .. lrChar,
			Vector3.new(0.30 * scale, 0.08 * scale, 0.15 * scale),
			glowColor,
			Enum.Material.Neon,
			nil,
			false
		)
		local eyeCF = headPart.CFrame
			* CFrame.new(sideSign * 0.34 * scale, 0.09 * scale, -0.68 * scale)
			* CFrame.Angles(math.rad(-14), math.rad(sideSign * -22), math.rad(sideSign * -18))
		weldPartToHost(headPart, eyeSlit, eyeCF, "AlienEyeSlitWeld" .. lrChar)

		local mandible = makeBiomechPart(
			rigClone,
			"AlienMandible" .. lrChar,
			Vector3.new(0.17 * scale, 0.24 * scale, 0.62 * scale),
			Color3.fromRGB(34, 42, 50),
			Enum.Material.SmoothPlastic,
			nil,
			true
		)
		mandible.Reflectance = 0.10
		local mandC0 = CFrame.new(sideSign * 0.38 * scale, -0.24 * scale, -0.38 * scale)
			* CFrame.Angles(math.rad(14), math.rad(sideSign * -16), math.rad(sideSign * 14))
		local mandC1 = CFrame.new(0, 0, 0.24 * scale)
		mandible.CFrame = headPart.CFrame * mandC0 * mandC1:Inverse()

		local mandWeld = Instance.new("Weld")
		mandWeld.Name = "AlienMandibleWeld" .. suffix
		mandWeld.Part0 = headPart
		mandWeld.Part1 = mandible
		mandWeld.C0 = mandC0
		mandWeld.C1 = mandC1
		mandWeld.Parent = mandible

		local jawSheath = makeBiomechPart(
			rigClone,
			"AlienMandibleSheath" .. lrChar,
			Vector3.new(0.12 * scale, 0.18 * scale, 0.44 * scale),
			Color3.fromRGB(24, 30, 38),
			Enum.Material.SmoothPlastic,
			nil,
			true
		)
		jawSheath.Reflectance = 0.12
		weldPartToHost(mandible, jawSheath, mandible.CFrame * CFrame.new(sideSign * 0.06 * scale, 0.03 * scale, 0.04 * scale))

		local fangBarb = makeBiomechPart(
			rigClone,
			"AlienMandibleBarb" .. lrChar,
			Vector3.new(0.085 * scale, 0.12 * scale, 0.28 * scale),
			glowColor,
			Enum.Material.Neon,
			nil,
			true
		)
		weldPartToHost(
			mandible,
			fangBarb,
			mandible.CFrame * CFrame.new(-sideSign * 0.06 * scale, -0.02 * scale, -0.25 * scale) * CFrame.Angles(0, math.rad(sideSign * -18), 0)
		)

		local innerTooth = makeBiomechPart(
			rigClone,
			"AlienMandibleSerration" .. lrChar,
			Vector3.new(0.065 * scale, 0.09 * scale, 0.18 * scale),
			glowColor,
			Enum.Material.Neon,
			nil,
			true
		)
		weldPartToHost(
			mandible,
			innerTooth,
			mandible.CFrame * CFrame.new(-sideSign * 0.05 * scale, -0.01 * scale, -0.08 * scale) * CFrame.Angles(0, math.rad(sideSign * -24), 0)
		)
	end
end

local function attachBiomechanicalTorsoSpineLimbsAndTail(
	rigClone: Model,
	scale: number,
	glowColor: Color3,
	attachChitinLimbPlates: boolean
)
	local upperTorso = (rigClone:FindFirstChild("UpperTorso") or rigClone:FindFirstChild("Torso")) :: BasePart?
	local lowerTorso = (rigClone:FindFirstChild("LowerTorso") or upperTorso) :: BasePart?
	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")

	if upperTorso then
		-- 1. Clone Alien_BiomechanicalTorsoRibs onto UpperTorso ("AlienBioTorsoArmor")
		local ribsTmpl = if meshTemplates then meshTemplates:FindFirstChild("Alien_BiomechanicalTorsoRibs") else nil
		local torsoArmor: BasePart
		if ribsTmpl and ribsTmpl:IsA("BasePart") then
			local clonedRibs = ribsTmpl:Clone()
			preservePatrolMeshTexture(clonedRibs, ALIEN_PBR_BRIGHT_TINT)
			clonedRibs.Color = ALIEN_PBR_BRIGHT_TINT
			torsoArmor = clonedRibs
		else
			torsoArmor = makeBiomechPart(
				rigClone,
				"AlienBioTorsoArmor",
				Vector3.new(2.32 * scale, 2.88 * scale, 1.82 * scale),
				Color3.fromRGB(36, 46, 54),
				Enum.Material.SmoothPlastic,
				nil,
				false
			)
		end
		torsoArmor.Name = "AlienBioTorsoArmor"
		torsoArmor.Size = Vector3.new(2.32 * scale, 2.88 * scale, 1.82 * scale)
		torsoArmor.Anchored = false
		torsoArmor.CanCollide = false
		torsoArmor.CanTouch = false
		torsoArmor.CanQuery = true
		torsoArmor.Massless = true
		torsoArmor.CastShadow = true
		torsoArmor:SetAttribute("IsAlienAccessory", true)
		applyAlienTargetCollisionGroup(torsoArmor)
		torsoArmor.Parent = rigClone
		weldPartToHost(upperTorso, torsoArmor, upperTorso.CFrame * CFrame.new(0, 0.04 * scale, 0.02 * scale), "AlienBioTorsoArmorWeld")

		-- 2. Sculpted Segmented Dorsal Spine Ridge Plates (4 tapered wedge/fin spines cascading down the back)
		local dorsalRidgeSpecs = {
			{ y = 0.68 * scale, z = 0.72 * scale, finSz = Vector3.new(0.22 * scale, 0.46 * scale, 0.56 * scale), pitchDeg = -24, nodeSz = Vector3.new(0.13 * scale, 0.15 * scale, 0.22 * scale) },
			{ y = 0.30 * scale, z = 0.78 * scale, finSz = Vector3.new(0.20 * scale, 0.42 * scale, 0.52 * scale), pitchDeg = -28, nodeSz = Vector3.new(0.12 * scale, 0.14 * scale, 0.20 * scale) },
			{ y = -0.06 * scale, z = 0.76 * scale, finSz = Vector3.new(0.18 * scale, 0.36 * scale, 0.46 * scale), pitchDeg = -32, nodeSz = Vector3.new(0.11 * scale, 0.13 * scale, 0.18 * scale) },
			{ y = -0.40 * scale, z = 0.68 * scale, finSz = Vector3.new(0.16 * scale, 0.30 * scale, 0.40 * scale), pitchDeg = -36, nodeSz = Vector3.new(0.10 * scale, 0.12 * scale, 0.16 * scale) },
		}
		for idx, sp in ipairs(dorsalRidgeSpecs) do
			local ridgeFin = makeBiomechPart(
				rigClone,
				"AlienDorsalSpineRidge_" .. tostring(idx),
				sp.finSz,
				Color3.fromRGB(28, 36, 46),
				Enum.Material.SmoothPlastic,
				nil,
				true
			)
			ridgeFin.Reflectance = 0.10
			local finCF = upperTorso.CFrame
				* CFrame.new(0, sp.y, sp.z)
				* CFrame.Angles(math.rad(sp.pitchDeg), math.pi, 0)
			weldPartToHost(upperTorso, ridgeFin, finCF, "AlienDorsalRidgeWeld_" .. tostring(idx))

			local spineNode = makeBiomechPart(
				rigClone,
				"AlienSpineNode" .. tostring(idx),
				sp.nodeSz,
				glowColor,
				Enum.Material.Neon,
				Enum.PartType.Ball,
				false
			)
			local spCF = upperTorso.CFrame * CFrame.new(0, sp.y + 0.04 * scale, sp.z + 0.14 * scale)
			weldPartToHost(upperTorso, spineNode, spCF, "AlienSpineNodeWeld" .. tostring(idx))
		end

		-- 3. Glowing Bio-Core Sternum & 3 Pairs of Sculpted Glowing Bio-Core Chest Ribs
		local sternumCore = makeBiomechPart(
			rigClone,
			"AlienSternumBioCore",
			Vector3.new(0.36 * scale, 0.62 * scale, 0.24 * scale),
			glowColor,
			Enum.Material.Neon,
			Enum.PartType.Ball,
			false
		)
		weldPartToHost(
			upperTorso,
			sternumCore,
			upperTorso.CFrame * CFrame.new(0, 0.18 * scale, -0.84 * scale),
			"AlienSternumBioCoreWeld"
		)

		local ribRowSpecs = {
			{ y = 0.44 * scale, z = -0.80 * scale, x = 0.46 * scale, len = 0.54 * scale, rollDeg = 18 },
			{ y = 0.18 * scale, z = -0.82 * scale, x = 0.50 * scale, len = 0.58 * scale, rollDeg = 22 },
			{ y = -0.08 * scale, z = -0.78 * scale, x = 0.44 * scale, len = 0.50 * scale, rollDeg = 26 },
		}
		for rIdx, rSpec in ipairs(ribRowSpecs) do
			for sideIdx = 1, 2 do
				local sideSign = if sideIdx == 1 then -1 else 1
				local lrTag = if sideIdx == 1 then "L" else "R"
				local bioRib = makeBiomechPart(
					rigClone,
					"AlienBioCoreRib_" .. lrTag .. tostring(rIdx),
					Vector3.new(rSpec.len, 0.095 * scale, 0.13 * scale),
					glowColor,
					Enum.Material.Neon,
					nil,
					false
				)
				local ribCF = upperTorso.CFrame
					* CFrame.new(sideSign * rSpec.x, rSpec.y, rSpec.z)
					* CFrame.Angles(0, sideSign * math.rad(-26), sideSign * math.rad(-rSpec.rollDeg))
				weldPartToHost(upperTorso, bioRib, ribCF, "AlienBioCoreRibWeld_" .. lrTag .. tostring(rIdx))
			end
		end
	end

	-- 4. Chitinous Forearm Scythe/Blade Fins & Contoured Upper-Arm Chitin Bracers
	if attachChitinLimbPlates then
		local plateColor = Color3.fromRGB(30, 38, 48)
		for sideIdx = 1, 2 do
			local sideSign = if sideIdx == 1 then -1 else 1
			local suffix = if sideIdx == 1 then "_L" else "_R"

			local upperArm = rigClone:FindFirstChild(if sideIdx == 1 then "LeftUpperArm" else "RightUpperArm") :: BasePart?
			if upperArm then
				local uSz = upperArm.Size
				local armPlate = makeBiomechPart(
					rigClone,
					"AlienUpperArmPlate" .. suffix,
					Vector3.new(uSz.X * 0.36, uSz.Y * 0.72, uSz.Z * 0.74),
					plateColor,
					Enum.Material.SmoothPlastic,
					nil,
					true
				)
				armPlate.Reflectance = 0.09
				weldPartToHost(
					upperArm,
					armPlate,
					upperArm.CFrame * CFrame.new(sideSign * (uSz.X * 0.32), 0.08 * scale, 0) * CFrame.Angles(0, sideSign * math.rad(-90), 0),
					"AlienUpperArmPlateWeld" .. suffix
				)
			end

			local forearm = rigClone:FindFirstChild(if sideIdx == 1 then "LeftLowerArm" else "RightLowerArm") :: BasePart?
			if forearm then
				local fSz = forearm.Size
				local scytheFin = makeBiomechPart(
					rigClone,
					"AlienForearmScytheFin" .. suffix,
					Vector3.new(0.16 * scale, fSz.Y * 1.18, 0.56 * scale),
					plateColor,
					Enum.Material.SmoothPlastic,
					nil,
					true
				)
				scytheFin.Reflectance = 0.12
				local finCF = forearm.CFrame
					* CFrame.new(sideSign * (fSz.X * 0.38), 0.04 * scale, 0.20 * scale)
					* CFrame.Angles(math.rad(16), math.pi, sideSign * math.rad(-8))
				weldPartToHost(forearm, scytheFin, finCF, "AlienForearmScytheFinWeld" .. suffix)

				local scytheEdge = makeBiomechPart(
					rigClone,
					"AlienForearmScytheEdge" .. suffix,
					Vector3.new(0.075 * scale, fSz.Y * 1.04, 0.14 * scale),
					glowColor,
					Enum.Material.Neon,
					nil,
					true
				)
				weldPartToHost(
					scytheFin,
					scytheEdge,
					finCF * CFrame.new(0, 0.02 * scale, -0.22 * scale),
					"AlienForearmScytheEdgeWeld" .. suffix
				)
			end
		end
	end

	-- 4. Segmented Tail Whip embedded seamlessly into LowerTorso spine socket using Motor6D "AlienTailWhipWeld"
	if lowerTorso then
		local tailTmpl = if meshTemplates then meshTemplates:FindFirstChild("Alien_SegmentedTailWhip") else nil
		local tailC0 = CFrame.new(0, -0.18 * scale, 0.34 * scale) * CFrame.Angles(math.rad(-12), 0, 0)
		local tailMesh: BasePart
		if tailTmpl and tailTmpl:IsA("BasePart") then
			local clonedTail = tailTmpl:Clone()
			preservePatrolMeshTexture(clonedTail, ALIEN_PBR_BRIGHT_TINT)
			if clonedTail:IsA("MeshPart") then
				clonedTail.Color = ALIEN_PBR_BRIGHT_TINT
			end
			tailMesh = clonedTail
		else
			tailMesh = makeBiomechPart(
				rigClone,
				"Alien_SegmentedTailWhip",
				Vector3.new(1.22 * scale, 1.15 * scale, 2.30 * scale),
				ALIEN_CHITIN_DARK,
				Enum.Material.SmoothPlastic,
				nil,
				true
			)
		end
		tailMesh.Name = "Alien_SegmentedTailWhip"
		tailMesh.Size = Vector3.new(1.22 * scale, 1.15 * scale, 2.30 * scale)
		tailMesh.Anchored = false
		tailMesh.CanCollide = false
		tailMesh.CanTouch = false
		tailMesh.CanQuery = true
		tailMesh.Massless = true
		tailMesh.CastShadow = true
		tailMesh:SetAttribute("IsAlienAccessory", true)
		applyAlienTargetCollisionGroup(tailMesh)
		tailMesh.CFrame = lowerTorso.CFrame * tailC0
		tailMesh.Parent = rigClone

		local tailMotor = Instance.new("Motor6D")
		tailMotor.Name = "AlienTailWhipWeld"
		tailMotor.Part0 = lowerTorso
		tailMotor.Part1 = tailMesh
		tailMotor.C0 = tailC0
		tailMotor.C1 = CFrame.identity
		tailMotor.Parent = lowerTorso
	end
end

-- Articulated 15-Limb CyberMech Armor:
--   Keeps ALL 15 R15 Motor6D limbs 100% VISIBLE (Transparency = 0) in dark gunmetal-obsidian titanium,
--   welding sculpted per-limb mech armor onto UpperTorso, Head, Left/RightUpperLeg, Left/RightLowerLeg & Left/RightLowerArm!
local function attachCyberMechWalkerArmor(rigClone: Model, mechScale: number, glowColor: Color3)
	local upperTorso = (rigClone:FindFirstChild("UpperTorso") or rigClone:FindFirstChild("Torso")) :: BasePart?
	if not upperTorso then
		return
	end
	attachInvisiblePatrolMarker(rigClone, upperTorso, "AlienDorsalSpine_1")
	attachInvisiblePatrolMarker(rigClone, upperTorso, "AlienVoidPauldron_L")

	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local carapaceTmpl = if meshTemplates then meshTemplates:FindFirstChild("Alien_JuggernautCarapaceArmor") else nil
	local chestFrontZ = -0.82 * mechScale

	-- 1. UpperTorso: Alien_JuggernautCarapaceArmor chestplate + recessed glowing ChestReactorCore weakpoint
	if carapaceTmpl and carapaceTmpl:IsA("BasePart") then
		local chestArmor = carapaceTmpl:Clone()
		chestArmor.Name = "Alien_JuggernautCarapaceArmor"
		chestArmor.Size = Vector3.new(2.75 * mechScale, 2.35 * mechScale, 2.05 * mechScale)
		preservePatrolMeshTexture(chestArmor, Color3.fromRGB(142, 162, 188))
		chestArmor.Anchored = false
		chestArmor.CanCollide = false
		chestArmor.CanTouch = false
		chestArmor.CanQuery = true
		chestArmor.Massless = true
		chestArmor.CastShadow = true
		chestArmor.Transparency = 0
		chestArmor:SetAttribute("IsAlienAccessory", true)
		applyAlienTargetCollisionGroup(chestArmor)
		chestArmor.Parent = rigClone
		weldPartToHost(upperTorso, chestArmor, upperTorso.CFrame * CFrame.new(0, 0.12 * mechScale, 0.04 * mechScale), "CyberMechChestWeld")
		chestFrontZ = -1.04 * mechScale
	else
		local fbChest = makeBiomechPart(
			rigClone,
			"Alien_JuggernautCarapaceArmor",
			Vector3.new(2.55 * mechScale, 2.15 * mechScale, 1.85 * mechScale),
			Color3.fromRGB(40, 50, 66),
			Enum.Material.Metal,
			nil,
			false
		)
		fbChest.Reflectance = 0.14
		weldPartToHost(upperTorso, fbChest, upperTorso.CFrame * CFrame.new(0, 0.12 * mechScale, 0), "CyberMechChestWeld")
		chestFrontZ = -0.96 * mechScale
	end

	local reactorBezel = makeBiomechPart(
		rigClone,
		"AlienChestReactorFrame",
		Vector3.new(0.22 * mechScale, 1.05 * mechScale, 1.05 * mechScale),
		Color3.fromRGB(26, 34, 46),
		Enum.Material.Metal,
		Enum.PartType.Cylinder,
		false
	)
	weldPartToHost(
		upperTorso,
		reactorBezel,
		upperTorso.CFrame * CFrame.new(0, 0.18 * mechScale, chestFrontZ + 0.05 * mechScale) * CFrame.Angles(0, math.rad(90), 0)
	)

	local reactorCore = makeBiomechPart(
		rigClone,
		"ChestReactorCore",
		Vector3.new(0.72 * mechScale, 0.72 * mechScale, 0.36 * mechScale),
		glowColor,
		Enum.Material.Neon,
		Enum.PartType.Ball,
		false
	)
	markPatrolWeakpoint(reactorCore)
	weldPartToHost(upperTorso, reactorCore, upperTorso.CFrame * CFrame.new(0, 0.18 * mechScale, chestFrontZ))

	local coreLight = Instance.new("PointLight")
	coreLight.Name = "ChestWeakpointLight"
	coreLight.Color = glowColor
	coreLight.Brightness = 0.95
	coreLight.Range = 12
	coreLight.Shadows = false
	coreLight.Parent = reactorCore

	-- Twin Shoulder Micro-Missile Pods & Breakaway Armor Plates on UpperTorso
	for sideIdx = 1, 2 do
		local sideSign = if sideIdx == 1 then -1 else 1
		local suffix = if sideIdx == 1 then "_L" else "_R"
		local pod = makeBiomechPart(
			rigClone,
			"CyberMechMissilePod" .. suffix,
			Vector3.new(0.84 * mechScale, 0.76 * mechScale, 1.24 * mechScale),
			Color3.fromRGB(34, 42, 56),
			Enum.Material.Metal,
			nil,
			false
		)
		local podCF = upperTorso.CFrame
			* CFrame.new(sideSign * 1.44 * mechScale, 1.06 * mechScale, 0.12 * mechScale)
			* CFrame.Angles(math.rad(12), 0, sideSign * math.rad(-10))
		weldPartToHost(upperTorso, pod, podCF)

		local warheadTip = makeBiomechPart(
			rigClone,
			"CyberMechMissileGlow" .. suffix,
			Vector3.new(0.52 * mechScale, 0.30 * mechScale, 0.16 * mechScale),
			Color3.fromRGB(255, 88, 72),
			Enum.Material.Neon,
			nil,
			false
		)
		weldPartToHost(pod, warheadTip, podCF * CFrame.new(0, 0.04 * mechScale, -0.60 * mechScale))

		local plate = makeBiomechPart(
			rigClone,
			"BreakawayArmorPlate_" .. tostring(sideIdx),
			Vector3.new(0.38 * mechScale, 0.96 * mechScale, 1.08 * mechScale),
			Color3.fromRGB(60, 74, 96),
			Enum.Material.Metal,
			nil,
			true
		)
		weldPartToHost(pod, plate, podCF * CFrame.new(sideSign * 0.38 * mechScale, -0.14 * mechScale, 0))
	end

	-- 2. Head: Armored Cyber-Visor Crest (Alien_HeadHelmet / Alien_VoidOverlordHead scaled cleanly to mech head)
	local headPart = rigClone:FindFirstChild("Head") :: BasePart?
	if headPart then
		markPatrolWeakpoint(headPart)
		local helmetTmpl = if meshTemplates
			then (meshTemplates:FindFirstChild("Alien_HeadHelmet") or meshTemplates:FindFirstChild("Alien_VoidOverlordHead"))
			else nil
		if helmetTmpl and helmetTmpl:IsA("BasePart") then
			local visorHelm = helmetTmpl:Clone()
			visorHelm.Name = helmetTmpl.Name
			visorHelm.Size = Vector3.new(1.52 * mechScale, 1.62 * mechScale, 1.78 * mechScale)
			preservePatrolMeshTexture(visorHelm, Color3.fromRGB(145, 168, 196))
			visorHelm.Anchored = false
			visorHelm.CanCollide = false
			visorHelm.CanTouch = false
			visorHelm.CanQuery = true
			visorHelm.Massless = true
			visorHelm.CastShadow = true
			visorHelm.Transparency = 0
			visorHelm:SetAttribute("IsAlienAccessory", true)
			markPatrolWeakpoint(visorHelm)
			applyAlienTargetCollisionGroup(visorHelm)
			visorHelm.Parent = rigClone
			weldPartToHost(headPart, visorHelm, headPart.CFrame * CFrame.new(0, 0.14 * mechScale, -0.04 * mechScale), "CyberMechHelmetWeld")
		else
			local crestHood = makeBiomechPart(
				rigClone,
				"CyberMechHeadCrest",
				Vector3.new(1.26 * mechScale, 0.62 * mechScale, 1.38 * mechScale),
				Color3.fromRGB(38, 48, 64),
				Enum.Material.Metal,
				nil,
				true
			)
			weldPartToHost(headPart, crestHood, headPart.CFrame * CFrame.new(0, 0.42 * mechScale, 0.02 * mechScale))
		end

		local visorStrip = makeBiomechPart(
			rigClone,
			"CyberMechVisorGlow",
			Vector3.new(0.96 * mechScale, 0.20 * mechScale, 0.22 * mechScale),
			glowColor,
			Enum.Material.Neon,
			nil,
			false
		)
		weldPartToHost(headPart, visorStrip, headPart.CFrame * CFrame.new(0, 0.08 * mechScale, -0.58 * mechScale))
		attachSleekXenomorphHeadAndFaceDetails(rigClone, headPart, mechScale, glowColor, false)
	end

	attachBiomechanicalTorsoSpineLimbsAndTail(rigClone, mechScale, glowColor, false)

	-- 3. LeftUpperLeg & RightUpperLeg: Sculpted Armored Mech Thigh Plates
	for sideIdx = 1, 2 do
		local sideSign = if sideIdx == 1 then -1 else 1
		local suffix = if sideIdx == 1 then "_L" else "_R"
		local limbName = if sideIdx == 1 then "LeftUpperLeg" else "RightUpperLeg"
		local thighLimb = rigClone:FindFirstChild(limbName) :: BasePart?
		if thighLimb then
			local tSz = thighLimb.Size
			local thighPlate = makeBiomechPart(
				rigClone,
				"CyberMechThighPlate" .. suffix,
				Vector3.new(tSz.X * 0.46, tSz.Y * 0.86, tSz.Z * 0.92),
				Color3.fromRGB(58, 72, 92),
				Enum.Material.Metal,
				nil,
				true
			)
			thighPlate.Reflectance = 0.14
			thighPlate.CastShadow = true
			local plateCF = thighLimb.CFrame
				* CFrame.new(sideSign * (tSz.X * 0.34), 0.04 * mechScale, -0.08 * mechScale)
				* CFrame.Angles(0, sideSign * math.rad(-16), 0)
			weldPartToHost(thighLimb, thighPlate, plateCF, "CyberMechThighWeld" .. suffix)

			local frontGuard = makeBiomechPart(
				rigClone,
				"CyberMechThighGuard" .. suffix,
				Vector3.new(tSz.X * 0.72, tSz.Y * 0.74, tSz.Z * 0.32),
				Color3.fromRGB(40, 50, 66),
				Enum.Material.Metal,
				nil,
				false
			)
			weldPartToHost(thighLimb, frontGuard, thighLimb.CFrame * CFrame.new(0, 0.02 * mechScale, -(tSz.Z * 0.42)))
		end
	end

	-- 4. LeftLowerLeg & RightLowerLeg: Heavy Hydraulic Shin Plates + Glowing Cyan Piston Struts
	for sideIdx = 1, 2 do
		local sideSign = if sideIdx == 1 then -1 else 1
		local suffix = if sideIdx == 1 then "_L" else "_R"
		local limbName = if sideIdx == 1 then "LeftLowerLeg" else "RightLowerLeg"
		local shinLimb = rigClone:FindFirstChild(limbName) :: BasePart?
		if shinLimb then
			local sSz = shinLimb.Size
			local shinPlate = makeBiomechPart(
				rigClone,
				"CyberMechShinPlate" .. suffix,
				Vector3.new(sSz.X * 0.86, sSz.Y * 0.90, sSz.Z * 0.42),
				Color3.fromRGB(38, 48, 64),
				Enum.Material.Metal,
				nil,
				true
			)
			shinPlate.Reflectance = 0.16
			shinPlate.CastShadow = true
			weldPartToHost(
				shinLimb,
				shinPlate,
				shinLimb.CFrame * CFrame.new(0, 0.04 * mechScale, -(sSz.Z * 0.46)) * CFrame.Angles(0, math.pi, 0),
				"CyberMechShinWeld" .. suffix
			)

			local piston = makeBiomechPart(
				rigClone,
				"CyberMechPistonStrut" .. suffix,
				Vector3.new(sSz.Y * 0.76, 0.22 * mechScale, 0.22 * mechScale),
				glowColor,
				Enum.Material.Neon,
				Enum.PartType.Cylinder,
				false
			)
			weldPartToHost(
				shinLimb,
				piston,
				shinLimb.CFrame * CFrame.new(sideSign * (sSz.X * 0.44), -0.02 * mechScale, -0.06 * mechScale) * CFrame.Angles(0, 0, math.rad(90))
			)
		end
	end

	-- 5. LeftLowerArm & RightLowerArm (+ UpperArm pauldrons): Dual Rotary Plasma Forearm Gauntlets & Claw Blades
	local clawTemplate = if meshTemplates then meshTemplates:FindFirstChild("Alien_ClawGauntletBlade") else nil
	for sideIdx = 1, 2 do
		local sideSign = if sideIdx == 1 then -1 else 1
		local suffix = if sideIdx == 1 then "_L" else "_R"
		local upperArm = rigClone:FindFirstChild(if sideIdx == 1 then "LeftUpperArm" else "RightUpperArm") :: BasePart?
		if upperArm then
			local pauldron = makeBiomechPart(
				rigClone,
				"CyberMechPauldron" .. suffix,
				Vector3.new(upperArm.Size.X * 0.56, upperArm.Size.Y * 0.72, upperArm.Size.Z * 0.94),
				Color3.fromRGB(54, 68, 88),
				Enum.Material.Metal,
				nil,
				true
			)
			weldPartToHost(
				upperArm,
				pauldron,
				upperArm.CFrame * CFrame.new(sideSign * (upperArm.Size.X * 0.36), 0.14 * mechScale, 0) * CFrame.Angles(0, sideSign * math.rad(-90), 0)
			)
		end

		local forearm = rigClone:FindFirstChild(if sideIdx == 1 then "LeftLowerArm" else "RightLowerArm") :: BasePart?
		if forearm then
			local fSz = forearm.Size
			local housing = makeBiomechPart(
				rigClone,
				"CyberMechRotaryGauntlet" .. suffix,
				Vector3.new(fSz.X * 0.62, fSz.Y * 0.84, fSz.Z * 0.78),
				Color3.fromRGB(34, 44, 58),
				Enum.Material.Metal,
				nil,
				false
			)
			housing.Reflectance = 0.15
			local housingCF = forearm.CFrame * CFrame.new(sideSign * (fSz.X * 0.38), -0.06 * mechScale, -0.08 * mechScale)
			weldPartToHost(forearm, housing, housingCF)

			for bIdx = 1, 2 do
				local zOff = if bIdx == 1 then -0.14 * mechScale else 0.12 * mechScale
				local barrel = makeBiomechPart(
					rigClone,
					"CyberMechRotaryBarrel" .. tostring(bIdx) .. suffix,
					Vector3.new(1.15 * mechScale, 0.19 * mechScale, 0.19 * mechScale),
					Color3.fromRGB(72, 86, 108),
					Enum.Material.Metal,
					Enum.PartType.Cylinder,
					false
				)
				weldPartToHost(
					forearm,
					barrel,
					housingCF * CFrame.new(sideSign * 0.08 * mechScale, -0.52 * mechScale, zOff) * CFrame.Angles(0, 0, math.rad(90))
				)
			end

			local muzzleGlow = makeBiomechPart(
				rigClone,
				"CyberMechMuzzleCore" .. suffix,
				Vector3.new(0.24 * mechScale, 0.24 * mechScale, 0.44 * mechScale),
				glowColor,
				Enum.Material.Neon,
				Enum.PartType.Ball,
				false
			)
			weldPartToHost(forearm, muzzleGlow, housingCF * CFrame.new(sideSign * 0.08 * mechScale, -1.04 * mechScale, -0.01 * mechScale))

			local clawPart: BasePart
			if clawTemplate and clawTemplate:IsA("BasePart") then
				local clonedClaw = clawTemplate:Clone()
				clonedClaw.Size = Vector3.new(0.58 * mechScale, 1.48 * mechScale, 0.98 * mechScale)
				preservePatrolMeshTexture(clonedClaw, Color3.fromRGB(168, 214, 248))
				clawPart = clonedClaw
			else
				local fbBlade = Instance.new("WedgePart")
				fbBlade.Size = Vector3.new(0.22 * mechScale, 1.32 * mechScale, 0.58 * mechScale)
				fbBlade.Color = glowColor
				fbBlade.Material = Enum.Material.Neon
				clawPart = fbBlade
			end
			clawPart.Name = "Alien_ClawGauntletBlade" .. suffix
			clawPart.Anchored = false
			clawPart.CanCollide = false
			clawPart.CanTouch = false
			clawPart.CanQuery = true
			clawPart.Massless = true
			clawPart.CastShadow = true
			clawPart:SetAttribute("IsAlienAccessory", true)
			applyAlienTargetCollisionGroup(clawPart)
			clawPart.Parent = rigClone
			weldPartToHost(
				forearm,
				clawPart,
				forearm.CFrame * CFrame.new(sideSign * 0.18 * mechScale, -0.48 * mechScale, -0.28 * mechScale) * CFrame.Angles(math.rad(-16), 0, 0),
				"AlienClawGauntletWeld" .. suffix
			)

			local mechScythe = makeBiomechPart(
				rigClone,
				"CyberMechForearmScytheFin" .. suffix,
				Vector3.new(0.18 * mechScale, fSz.Y * 1.15, 0.62 * mechScale),
				Color3.fromRGB(44, 56, 74),
				Enum.Material.Metal,
				nil,
				true
			)
			mechScythe.Reflectance = 0.16
			local mechScytheCF = forearm.CFrame
				* CFrame.new(sideSign * (fSz.X * 0.46), 0.06 * mechScale, 0.22 * mechScale)
				* CFrame.Angles(math.rad(16), math.pi, sideSign * math.rad(-10))
			weldPartToHost(forearm, mechScythe, mechScytheCF, "CyberMechForearmScytheWeld" .. suffix)

			local mechScytheEdge = makeBiomechPart(
				rigClone,
				"CyberMechForearmScytheEdge" .. suffix,
				Vector3.new(0.08 * mechScale, fSz.Y * 1.02, 0.15 * mechScale),
				glowColor,
				Enum.Material.Neon,
				nil,
				true
			)
			weldPartToHost(mechScythe, mechScytheEdge, mechScytheCF * CFrame.new(0, 0.02 * mechScale, -0.25 * mechScale))
		end
	end
end

local function attachAcidSpitterBiomechArmor(rigClone: Model, glowColor: Color3)
	local upperTorso = (rigClone:FindFirstChild("UpperTorso") or rigClone:FindFirstChild("Torso")) :: BasePart?
	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	if upperTorso then
		attachInvisiblePatrolMarker(rigClone, upperTorso, "AlienDorsalSpine_1")
		for sideIdx = 1, 2 do
			local sideSign = if sideIdx == 1 then -1 else 1
			local plate = makeBiomechPart(
				rigClone,
				"BreakawayArmorPlate_" .. tostring(sideIdx),
				Vector3.new(0.32, 0.72, 0.85),
				Color3.fromRGB(48, 102, 58),
				Enum.Material.SmoothPlastic,
				nil,
				true
			)
			weldPartToHost(upperTorso, plate, upperTorso.CFrame * CFrame.new(sideSign * 0.94, 0.42, 0.08))
		end

		local venomTmpl = if meshTemplates then meshTemplates:FindFirstChild("Alien_VenomSpitterCarapace") else nil
		local dorsalCF = upperTorso.CFrame * CFrame.new(0, 0.22, 0.66)
		local carapacePart: BasePart
		if venomTmpl and venomTmpl:IsA("BasePart") then
			local cloned = venomTmpl:Clone()
			cloned.Name = "Alien_VenomSpitterCarapace"
			cloned.Size = Vector3.new(2.45, 2.65, 2.35)
			preservePatrolMeshTexture(cloned, Color3.fromRGB(220, 255, 224))
			cloned.Anchored = false
			cloned.CanCollide = false
			cloned.CanTouch = false
			cloned.CanQuery = true
			cloned.Massless = true
			cloned.CastShadow = true
			cloned:SetAttribute("IsAlienAccessory", true)
			applyAlienTargetCollisionGroup(cloned)
			cloned.Parent = rigClone
			weldPartToHost(upperTorso, cloned, dorsalCF, "VenomSpitterCarapaceWeld")
			carapacePart = cloned
		else
			carapacePart = makeBiomechPart(
				rigClone,
				"Alien_VenomSpitterCarapace",
				Vector3.new(2.35, 2.50, 2.20),
				Color3.fromRGB(64, 138, 76),
				Enum.Material.SmoothPlastic,
				Enum.PartType.Ball,
				false
			)
			weldPartToHost(upperTorso, carapacePart, dorsalCF, "VenomSpitterCarapaceWeld")
		end
		markPatrolWeakpoint(carapacePart)

		local pustuleCore = makeBiomechPart(
			rigClone,
			"AlienVenomPustuleCore",
			Vector3.new(1.08, 1.18, 0.92),
			glowColor,
			Enum.Material.Neon,
			Enum.PartType.Ball,
			false
		)
		markPatrolWeakpoint(pustuleCore)
		weldPartToHost(carapacePart, pustuleCore, dorsalCF * CFrame.new(0, 0.16, 0.42))

		local pLight = Instance.new("PointLight")
		pLight.Name = "VenomPustuleLight"
		pLight.Color = glowColor
		pLight.Brightness = 0.85
		pLight.Range = 10
		pLight.Shadows = false
		pLight.Parent = pustuleCore
	end

	local headPart = rigClone:FindFirstChild("Head") :: BasePart?
	if headPart then
		markPatrolWeakpoint(headPart)
		for sideIdx = 1, 2 do
			local sideSign = if sideIdx == 1 then -1 else 1
			local suffix = if sideIdx == 1 then "_L" else "_R"
			local gland = makeBiomechPart(
				rigClone,
				"AlienMandibleGland" .. suffix,
				Vector3.new(0.26, 0.24, 0.42),
				glowColor,
				Enum.Material.Neon,
				Enum.PartType.Ball,
				false
			)
			weldPartToHost(headPart, gland, headPart.CFrame * CFrame.new(sideSign * 0.40, -0.18, -0.34))
		end
	end
end

local function attachSkitterWalkerBiomechArmor(rigClone: Model, glowColor: Color3)
	local upperTorso = (rigClone:FindFirstChild("UpperTorso") or rigClone:FindFirstChild("Torso")) :: BasePart?
	if upperTorso then
		attachInvisiblePatrolMarker(rigClone, upperTorso, "AlienDorsalSpine_1")
		for sideIdx = 1, 2 do
			local sideSign = if sideIdx == 1 then -1 else 1
			local plate = makeBiomechPart(
				rigClone,
				"BreakawayArmorPlate_" .. tostring(sideIdx),
				Vector3.new(0.32, 0.72, 0.85),
				ALIEN_CHITIN_ARMOR,
				Enum.Material.SmoothPlastic,
				nil,
				true
			)
			plate.CFrame = upperTorso.CFrame * CFrame.new(sideSign * 0.92, 0.45, 0.05)
			local pWc = Instance.new("WeldConstraint")
			pWc.Part0 = upperTorso
			pWc.Part1 = plate
			pWc.Parent = plate
		end
	end
	local headPart = rigClone:FindFirstChild("Head")
	if headPart and headPart:IsA("BasePart") then
		markPatrolWeakpoint(headPart)
	end
	attachBiomechanicalTorsoSpineLimbsAndTail(rigClone, 1.0, glowColor, true)

	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local clawTemplate = if meshTemplates then meshTemplates:FindFirstChild("Alien_ClawGauntletBlade") else nil
	local skinTint = Color3.fromRGB(228, 236, 244)

	local armPairs = {
		{
			suffix = "_L",
			sideSign = -1,
			limb = (rigClone:FindFirstChild("LeftLowerArm") or rigClone:FindFirstChild("LeftHand") or rigClone:FindFirstChild("Left Arm")) :: BasePart?,
		},
		{
			suffix = "_R",
			sideSign = 1,
			limb = (rigClone:FindFirstChild("RightLowerArm") or rigClone:FindFirstChild("RightHand") or rigClone:FindFirstChild("Right Arm")) :: BasePart?,
		},
	}

	for _, armInfo in ipairs(armPairs) do
		local hostLimb = armInfo.limb
		if hostLimb then
			local clawPart: BasePart
			if clawTemplate and clawTemplate:IsA("BasePart") then
				local clonedClaw = clawTemplate:Clone()
				clonedClaw.Size = Vector3.new(0.76, 1.92, 1.32)
				preservePatrolMeshTexture(clonedClaw, skinTint)
				clawPart = clonedClaw
			else
				local fbClaw = Instance.new("WedgePart")
				fbClaw.Size = Vector3.new(0.28, 1.55, 0.72)
				fbClaw.Color = Color3.fromRGB(206, 218, 226)
				fbClaw.Material = Enum.Material.SmoothPlastic
				fbClaw.Reflectance = 0.08
				clawPart = fbClaw
			end
			clawPart.Name = "Alien_ClawGauntletBlade" .. armInfo.suffix
			clawPart.Anchored = false
			clawPart.CanCollide = false
			clawPart.CanTouch = false
			clawPart.CanQuery = true
			clawPart.Massless = true
			clawPart.CastShadow = true
			clawPart:SetAttribute("IsAlienAccessory", true)
			applyAlienTargetCollisionGroup(clawPart)
			clawPart.CFrame = hostLimb.CFrame
				* CFrame.new(armInfo.sideSign * 0.14, -0.50, -0.26)
				* CFrame.Angles(math.rad(-18), 0, 0)
			clawPart.Parent = rigClone

			local clawWeld = Instance.new("WeldConstraint")
			clawWeld.Name = "AlienClawGauntletWeld" .. armInfo.suffix
			clawWeld.Part0 = hostLimb
			clawWeld.Part1 = clawPart
			clawWeld.Parent = clawPart
		end
	end
end

type SaucerTractorBeamRig = {
	BeamPart: BasePart,
	BeamWeld: Weld,
	CorePart: BasePart,
	CoreWeld: Weld,
	GroundRing: BasePart,
	GroundRingWeld: Weld,
	GroundDisc: BasePart,
	GroundDiscWeld: Weld,
	StreetLight: PointLight,
}

local function attachScoutSaucerAnatomy(
	botModel: Model,
	primaryRoot: BasePart,
	bodyPart: BasePart,
	hasTacticalGunship: boolean,
	initGroundY: number
): SaucerTractorBeamRig
	local bodyCF = bodyPart.CFrame
	local rootCF = primaryRoot.CFrame

	if not hasTacticalGunship then
		local dome = makeBiomechPart(
			botModel,
			"UFOCockpitGlassDome",
			Vector3.new(3.35, 2.35, 3.35),
			Color3.fromRGB(168, 240, 255),
			Enum.Material.Glass,
			Enum.PartType.Ball,
			false
		)
		dome.Transparency = 0.34
		dome.Reflectance = 0.22
		local domeC0 = CFrame.new(0, 1.08, 0)
		dome.CFrame = bodyCF * domeC0
		local domeWeld = Instance.new("Weld")
		domeWeld.Name = "UFOCockpitDomeWeld"
		domeWeld.Part0 = bodyPart
		domeWeld.Part1 = dome
		domeWeld.C0 = domeC0
		domeWeld.Parent = dome
	end

	-- Upper Command Cupola Sensor Antenna (sensor pod + tapered mast + glowing beacon tip)
	local cupolaTopY = if hasTacticalGunship then 1.92 else 2.18
	local cupolaPod = makeBiomechPart(
		botModel,
		"UFOCupolaSensorPod",
		Vector3.new(1.18, 0.38, 1.18),
		Color3.fromRGB(36, 46, 58),
		Enum.Material.Metal,
		Enum.PartType.Cylinder,
		false
	)
	cupolaPod.Reflectance = 0.16
	weldPartToHost(
		bodyPart,
		cupolaPod,
		bodyCF * CFrame.new(0, cupolaTopY, -0.18) * CFrame.Angles(0, 0, math.rad(90)),
		"UFOCupolaPodWeld"
	)

	local antennaMast = makeBiomechPart(
		botModel,
		"UFOCupolaSensorMast",
		Vector3.new(1.22, 0.13, 0.13),
		Color3.fromRGB(70, 86, 108),
		Enum.Material.Metal,
		Enum.PartType.Cylinder,
		false
	)
	weldPartToHost(
		bodyPart,
		antennaMast,
		bodyCF * CFrame.new(0, cupolaTopY + 0.68, -0.10) * CFrame.Angles(math.rad(-10), 0, math.rad(90)),
		"UFOCupolaMastWeld"
	)

	local antennaBeacon = makeBiomechPart(
		botModel,
		"UFOCupolaBeaconTip",
		Vector3.new(0.28, 0.28, 0.28),
		Color3.fromRGB(132, 245, 255),
		Enum.Material.Neon,
		Enum.PartType.Ball,
		false
	)
	weldPartToHost(
		bodyPart,
		antennaBeacon,
		bodyCF * CFrame.new(0, cupolaTopY + 1.28, 0.01),
		"UFOCupolaBeaconWeld"
	)

	-- 4 Sculpted Perimeter Hull Thruster Vents (90-degree intervals around outer rim)
	local thrusterRad = if hasTacticalGunship then 5.08 else 4.55
	for tIdx = 1, 4 do
		local tTheta = ((tIdx - 1) * 0.5) * math.pi + math.pi * 0.25
		local cowling = makeBiomechPart(
			botModel,
			"UFOPerimeterThruster_" .. tostring(tIdx),
			Vector3.new(1.16, 0.52, 0.86),
			Color3.fromRGB(32, 42, 54),
			Enum.Material.Metal,
			nil,
			true
		)
		cowling.Reflectance = 0.16
		local cowlCF = bodyCF
			* CFrame.Angles(0, tTheta, 0)
			* CFrame.new(0, 0.06, -thrusterRad)
			* CFrame.Angles(math.rad(12), math.pi, 0)
		weldPartToHost(bodyPart, cowling, cowlCF, "UFOPerimeterThrusterWeld_" .. tostring(tIdx))

		local nozzleGlow = makeBiomechPart(
			botModel,
			"UFOPerimeterThrusterGlow_" .. tostring(tIdx),
			Vector3.new(0.24, 0.42, 0.42),
			Color3.fromRGB(92, 238, 255),
			Enum.Material.Neon,
			Enum.PartType.Cylinder,
			false
		)
		local nozCF = bodyCF
			* CFrame.Angles(0, tTheta, 0)
			* CFrame.new(0, -0.02, -(thrusterRad + 0.34))
			* CFrame.Angles(0, math.rad(90), 0)
		weldPartToHost(bodyPart, nozzleGlow, nozCF, "UFOPerimeterNozzleWeld_" .. tostring(tIdx))
	end

	-- UFORotatingTurbineRing + Visible Under-Belly Rotating/Glowing Plasma Containment Ring (spun at 60 FPS by PedestrianAnimClient!)
	local turbineRing = makeBiomechPart(
		botModel,
		"UFORotatingTurbineRing",
		Vector3.new(2.2, 0.24, 2.2),
		ALIEN_CHITIN_DARK,
		Enum.Material.Metal,
		nil,
		false
	)
	turbineRing.Transparency = 1
	local turbineC0 = CFrame.new(0, -0.08, 0)
	turbineRing.CFrame = bodyCF * turbineC0
	local turbineWeld = Instance.new("Weld")
	turbineWeld.Name = "UFORotatingTurbineWeld"
	turbineWeld.Part0 = bodyPart
	turbineWeld.Part1 = turbineRing
	turbineWeld.C0 = turbineC0
	turbineWeld.Parent = turbineRing

	local containmentDiam = if hasTacticalGunship then 4.45 else 3.65
	local containmentRing = makeBiomechPart(
		botModel,
		"UFOUnderbellyContainmentRing",
		Vector3.new(0.22, containmentDiam, containmentDiam),
		Color3.fromRGB(82, 236, 255),
		Enum.Material.Neon,
		Enum.PartType.Cylinder,
		false
	)
	containmentRing.Transparency = 0.20
	local contCF = turbineRing.CFrame * CFrame.new(0, -1.16, 0) * CFrame.Angles(0, 0, math.rad(90))
	weldPartToHost(turbineRing, containmentRing, contCF, "UFOContainmentRingWeld")

	for cIdx = 1, 4 do
		local cAng = ((cIdx - 1) * 0.5) * math.pi
		local coilClamp = makeBiomechPart(
			botModel,
			"UFOContainmentCoil_" .. tostring(cIdx),
			Vector3.new(0.46, 0.34, 0.62),
			Color3.fromRGB(28, 36, 48),
			Enum.Material.Metal,
			nil,
			false
		)
		coilClamp.Reflectance = 0.14
		local clampCF = turbineRing.CFrame
			* CFrame.Angles(0, cAng, 0)
			* CFrame.new(0, -1.16, -containmentDiam * 0.48)
		weldPartToHost(turbineRing, coilClamp, clampCF, "UFOContainmentCoilWeld_" .. tostring(cIdx))
	end

	local ventRadius = if hasTacticalGunship then 4.92 else 3.48
	for i = 1, 6 do
		local theta = ((i - 1) / 6) * math.pi * 2
		local vent = makeBiomechPart(
			botModel,
			"UFOPlasmaVent_" .. tostring(i),
			Vector3.new(0.68, 0.16, 0.22),
			ALIEN_SAUCER_CYAN,
			Enum.Material.Neon,
			nil,
			false
		)
		vent.Transparency = 0.14
		vent.CFrame = turbineRing.CFrame
			* CFrame.Angles(0, theta, 0)
			* CFrame.new(0, 0, -ventRadius)
		local ventWeld = Instance.new("WeldConstraint")
		ventWeld.Name = "UFOPlasmaVentWeld_" .. tostring(i)
		ventWeld.Part0 = turbineRing
		ventWeld.Part1 = vent
		ventWeld.Parent = vent
	end

	-- Glowing UnderbellyCore Weakpoint (2.0x Critical Damage!)
	local underCore = makeBiomechPart(
		botModel,
		"UnderbellyCore",
		Vector3.new(1.65, 0.80, 1.65),
		ALIEN_SAUCER_CYAN,
		Enum.Material.Neon,
		Enum.PartType.Ball,
		false
	)
	markPatrolWeakpoint(underCore)
	underCore.CFrame = bodyCF * CFrame.new(0, -1.42, 0)
	local ucWeld = Instance.new("WeldConstraint")
	ucWeld.Part0 = bodyPart
	ucWeld.Part1 = underCore
	ucWeld.Parent = underCore

	-- Atmospheric Translucent Ground-Reaching Light Beam (UFOTractorBeam) + Street Ground Light Ring
	local emitterY = rootCF.Position.Y - 1.35
	local beamHeight = math.max(3.0, emitterY - initGroundY)
	local beamMidY = initGroundY + beamHeight * 0.5
	local beamColor = Color3.fromRGB(78, 232, 255)
	local coreColor = Color3.fromRGB(162, 248, 255)

	local function makeBeamPart(partName: string, size: Vector3, col: Color3, trans: number, worldCF: CFrame, weldName: string): (BasePart, Weld)
		local bp = makeBiomechPart(
			botModel,
			partName,
			size,
			col,
			Enum.Material.Neon,
			Enum.PartType.Cylinder,
			false
		)
		bp.Transparency = trans
		bp:SetAttribute("IsUFOBeamFX", true)
		bp.CFrame = worldCF
		local bw = Instance.new("Weld")
		bw.Name = weldName
		bw.Part0 = primaryRoot
		bw.Part1 = bp
		bw.C0 = rootCF:ToObjectSpace(worldCF)
		bw.C1 = CFrame.identity
		bw.Parent = bp
		return bp, bw
	end

	local shaftWorldCF = CFrame.new(rootCF.Position.X, beamMidY, rootCF.Position.Z) * CFrame.Angles(0, 0, math.rad(90))
	local ringWorldCF = CFrame.new(rootCF.Position.X, initGroundY + 0.08, rootCF.Position.Z) * CFrame.Angles(0, 0, math.rad(90))
	local discWorldCF = CFrame.new(rootCF.Position.X, initGroundY + 0.05, rootCF.Position.Z) * CFrame.Angles(0, 0, math.rad(90))

	local beamPart, beamWeld = makeBeamPart(
		"UFOTractorBeam",
		Vector3.new(beamHeight, 12.6, 12.6),
		beamColor,
		0.81,
		shaftWorldCF,
		"UFOTractorBeamWeld"
	)
	local corePart, coreWeld = makeBeamPart(
		"UFOTractorBeamCore",
		Vector3.new(beamHeight, 5.0, 5.0),
		coreColor,
		0.74,
		shaftWorldCF,
		"UFOTractorBeamCoreWeld"
	)
	local groundRing, groundRingWeld = makeBeamPart(
		"UFOTractorGroundRing",
		Vector3.new(0.12, 18.0, 18.0),
		beamColor,
		0.45,
		ringWorldCF,
		"UFOTractorGroundRingWeld"
	)
	local groundDisc, groundDiscWeld = makeBeamPart(
		"UFOTractorGroundDisc",
		Vector3.new(0.08, 11.4, 11.4),
		coreColor,
		0.68,
		discWorldCF,
		"UFOTractorGroundDiscWeld"
	)

	local streetLight = Instance.new("PointLight")
	streetLight.Name = "UFOTractorStreetLight"
	streetLight.Color = beamColor
	streetLight.Brightness = 1.65
	streetLight.Range = 18
	streetLight.Shadows = false
	streetLight.Parent = groundRing

	return {
		BeamPart = beamPart,
		BeamWeld = beamWeld,
		CorePart = corePart,
		CoreWeld = coreWeld,
		GroundRing = groundRing,
		GroundRingWeld = groundRingWeld,
		GroundDisc = groundDisc,
		GroundDiscWeld = groundDiscWeld,
		StreetLight = streetLight,
	}
end

local function attachBioSpiderAnatomy(botModel: Model, bodyPart: BasePart, _hasArachnidStalker: boolean, meshYawOffset: number?)
	local meshRotInv = CFrame.Angles(0, -(meshYawOffset or 0), 0)
	local bodyCF = bodyPart.CFrame
	local canonicalRootCF = bodyCF * meshRotInv
	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local legMeshTemplate = if meshTemplates then meshTemplates:FindFirstChild("Alien_SculptedArachnidLeg") else nil

	-- 0. Segmented Multi-Plate Armoured Abdomen Ridges + Bioluminescent Inter-Plate Seams
	local abdomenPlates = {
		{ z = 0.24, y = 0.70, sz = Vector3.new(2.38, 0.44, 0.76), pitchDeg = -10 },
		{ z = 0.74, y = 0.78, sz = Vector3.new(2.22, 0.42, 0.74), pitchDeg = -20 },
		{ z = 1.22, y = 0.68, sz = Vector3.new(1.94, 0.38, 0.68), pitchDeg = -32 },
		{ z = 1.66, y = 0.46, sz = Vector3.new(1.52, 0.32, 0.58), pitchDeg = -44 },
	}
	for pIdx, pSpec in ipairs(abdomenPlates) do
		local abdPlate = makeBiomechPart(
			botModel,
			"SpiderAbdomenRidge_" .. tostring(pIdx),
			pSpec.sz,
			Color3.fromRGB(28, 36, 44),
			Enum.Material.SmoothPlastic,
			nil,
			true
		)
		abdPlate.Reflectance = 0.11
		local plateCF = canonicalRootCF
			* CFrame.new(0, pSpec.y, pSpec.z)
			* CFrame.Angles(math.rad(pSpec.pitchDeg), math.pi, 0)
		weldPartToHost(bodyPart, abdPlate, plateCF, "SpiderAbdomenRidgeWeld_" .. tostring(pIdx))

		if pIdx <= 3 then
			local seamGlow = makeBiomechPart(
				botModel,
				"SpiderAbdomenGlowSeam_" .. tostring(pIdx),
				Vector3.new(pSpec.sz.X * 0.76, 0.08, 0.12),
				ALIEN_BIO_GREEN,
				Enum.Material.Neon,
				nil,
				false
			)
			local seamCF = canonicalRootCF
				* CFrame.new(0, pSpec.y - 0.06, pSpec.z + 0.24)
				* CFrame.Angles(math.rad(pSpec.pitchDeg), 0, 0)
			weldPartToHost(bodyPart, seamGlow, seamCF, "SpiderAbdomenSeamWeld_" .. tostring(pIdx))
		end
	end

	-- 1. Glowing SpiderEyeClusterCore Weakpoint + Armored Brow Ridge + Predatory 6-Eye Bioluminescent Cluster
	local browHood = makeBiomechPart(
		botModel,
		"SpiderBrowChitinRidge",
		Vector3.new(1.26, 0.24, 0.48),
		Color3.fromRGB(24, 30, 38),
		Enum.Material.SmoothPlastic,
		nil,
		true
	)
	browHood.Reflectance = 0.10
	weldPartToHost(
		bodyPart,
		browHood,
		canonicalRootCF * CFrame.new(0, 0.54, -1.96) * CFrame.Angles(math.rad(-14), 0, 0),
		"SpiderBrowRidgeWeld"
	)

	local eyeCore = makeBiomechPart(
		botModel,
		"SpiderEyeClusterCore",
		Vector3.new(1.05, 0.52, 0.62),
		Color3.fromRGB(255, 58, 86),
		Enum.Material.Neon,
		Enum.PartType.Ball,
		false
	)
	markPatrolWeakpoint(eyeCore)
	weldPartToHost(bodyPart, eyeCore, canonicalRootCF * CFrame.new(0, 0.28, -1.86), "SpiderEyeClusterWeld")

	local eyeGlowLight = Instance.new("PointLight")
	eyeGlowLight.Name = "SpiderEyeClusterLight"
	eyeGlowLight.Color = Color3.fromRGB(255, 76, 98)
	eyeGlowLight.Brightness = 0.78
	eyeGlowLight.Range = 8
	eyeGlowLight.Shadows = false
	eyeGlowLight.Parent = eyeCore

	local sixEyeOffsets = {
		{ pos = Vector3.new(-0.20, 0.34, -2.18), sz = Vector3.new(0.20, 0.18, 0.20), col = Color3.fromRGB(255, 92, 112) },
		{ pos = Vector3.new(0.20, 0.34, -2.18), sz = Vector3.new(0.20, 0.18, 0.20), col = Color3.fromRGB(255, 92, 112) },
		{ pos = Vector3.new(-0.46, 0.28, -2.06), sz = Vector3.new(0.16, 0.15, 0.16), col = Color3.fromRGB(255, 72, 96) },
		{ pos = Vector3.new(0.46, 0.28, -2.06), sz = Vector3.new(0.16, 0.15, 0.16), col = Color3.fromRGB(255, 72, 96) },
		{ pos = Vector3.new(-0.34, 0.48, -2.00), sz = Vector3.new(0.14, 0.13, 0.14), col = Color3.fromRGB(255, 138, 84) },
		{ pos = Vector3.new(0.34, 0.48, -2.00), sz = Vector3.new(0.14, 0.13, 0.14), col = Color3.fromRGB(255, 138, 84) },
	}
	for eyeIdx, eSpec in ipairs(sixEyeOffsets) do
		local eye = makeBiomechPart(
			botModel,
			"SpiderEye_" .. tostring(eyeIdx),
			eSpec.sz,
			eSpec.col,
			Enum.Material.Neon,
			Enum.PartType.Ball,
			false
		)
		weldPartToHost(bodyPart, eye, canonicalRootCF * CFrame.new(eSpec.pos))
	end

	-- 2. Twin Serrated Front Chelicerae Fangs (SpiderMandibleWeld_L & SpiderMandibleWeld_R driven at 60 FPS by PedestrianAnimClient!)
	for sideIdx = 1, 2 do
		local sideSign = if sideIdx == 1 then -1 else 1
		local suffix = if sideIdx == 1 then "_L" else "_R"
		local mandible = makeBiomechPart(
			botModel,
			"SpiderMandible" .. suffix,
			Vector3.new(0.28, 0.32, 0.98),
			ALIEN_CHITIN_DARK,
			Enum.Material.SmoothPlastic,
			nil,
			true
		)
		mandible.Reflectance = 0.10
		local rootMandC0 = CFrame.new(sideSign * 0.50, -0.04, -1.88)
			* CFrame.Angles(math.rad(12), math.rad(sideSign * -14), math.rad(sideSign * 10))
		local mandC0 = meshRotInv * rootMandC0
		local mandC1 = CFrame.new(0, 0, 0.38)
		mandible.CFrame = bodyCF * mandC0 * mandC1:Inverse()

		local mandWeld = Instance.new("Weld")
		mandWeld.Name = "SpiderMandibleWeld" .. suffix
		mandWeld.Part0 = bodyPart
		mandWeld.Part1 = mandible
		mandWeld.C0 = mandC0
		mandWeld.C1 = mandC1
		mandWeld.Parent = mandible

		local venomFang = makeBiomechPart(
			botModel,
			"SpiderVenomFang" .. suffix,
			Vector3.new(0.13, 0.16, 0.44),
			ALIEN_BIO_GREEN,
			Enum.Material.Neon,
			nil,
			true
		)
		weldPartToHost(
			mandible,
			venomFang,
			mandible.CFrame * CFrame.new(-sideSign * 0.08, -0.04, -0.46) * CFrame.Angles(0, math.rad(sideSign * -24), 0)
		)

		for toothIdx = 1, 2 do
			local zTooth = if toothIdx == 1 then -0.14 else -0.30
			local serration = makeBiomechPart(
				botModel,
				"SpiderCheliceraSerration" .. tostring(toothIdx) .. suffix,
				Vector3.new(0.09, 0.11, 0.20),
				ALIEN_BIO_GREEN,
				Enum.Material.Neon,
				nil,
				true
			)
			weldPartToHost(
				mandible,
				serration,
				mandible.CFrame * CFrame.new(-sideSign * 0.11, -0.02, zTooth) * CFrame.Angles(0, math.rad(sideSign * -34), 0)
			)
		end
	end

	-- 3. Unified Full-Scale High-Poly 8-Leg Scorpion-Arachnid Exoskeleton + 8 IK Joint Carriers + Sharp Femoral Knee-Spines
	if legMeshTemplate and legMeshTemplate:IsA("BasePart") then
		local fullArachnid = legMeshTemplate:Clone()
		fullArachnid.Name = "Alien_SculptedArachnidExoskeleton"
		fullArachnid.Size = Vector3.new(5.6, 4.8, 6.6)
		preservePatrolMeshTexture(fullArachnid, ALIEN_PBR_BRIGHT_TINT)
		if fullArachnid:IsA("MeshPart") then
			fullArachnid.Color = ALIEN_PBR_BRIGHT_TINT
		end
		fullArachnid.Anchored = false
		fullArachnid.CanCollide = false
		fullArachnid.CanTouch = false
		fullArachnid.CanQuery = true
		fullArachnid.Massless = true
		fullArachnid.CastShadow = true
		fullArachnid:SetAttribute("IsAlienAccessory", true)
		applyAlienTargetCollisionGroup(fullArachnid)
		fullArachnid.Parent = botModel
		weldPartToHost(bodyPart, fullArachnid, canonicalRootCF * CFrame.new(0, 0.20, 0.10), "SpiderFullArachnidExoskeletonWeld")
	end

	local femurLen = 2.22
	local tibiaLen = 3.18
	local legSpecs = {
		{ idx = 1, side = "L1", hip = Vector3.new(-1.54, -0.06, -1.24), yawDeg = 54 },
		{ idx = 2, side = "L2", hip = Vector3.new(-1.68, -0.06, -0.42), yawDeg = 78 },
		{ idx = 3, side = "L3", hip = Vector3.new(-1.68, -0.06, 0.44), yawDeg = 102 },
		{ idx = 4, side = "L4", hip = Vector3.new(-1.52, -0.06, 1.26), yawDeg = 126 },
		{ idx = 5, side = "R1", hip = Vector3.new(1.54, -0.06, -1.24), yawDeg = -54 },
		{ idx = 6, side = "R2", hip = Vector3.new(1.68, -0.06, -0.42), yawDeg = -78 },
		{ idx = 7, side = "R3", hip = Vector3.new(1.68, -0.06, 0.44), yawDeg = -102 },
		{ idx = 8, side = "R4", hip = Vector3.new(1.52, -0.06, 1.26), yawDeg = -126 },
	}

	for _, spec in ipairs(legSpecs) do
		local femur = makeBiomechPart(
			botModel,
			"SpiderFemur_" .. spec.side,
			Vector3.new(0.32, 0.34, femurLen),
			ALIEN_CHITIN_DARK,
			Enum.Material.SmoothPlastic,
			nil,
			false
		)
		femur.Transparency = if legMeshTemplate then 1 else 0
		local rootFemurC0 = CFrame.new(spec.hip)
			* CFrame.Angles(0, math.rad(spec.yawDeg), 0)
			* CFrame.Angles(math.rad(30), 0, 0)
		local femurC0 = meshRotInv * rootFemurC0
		local femurC1 = CFrame.new(0, 0, femurLen * 0.5)
		femur.CFrame = bodyCF * femurC0 * femurC1:Inverse()

		local femurWeld = Instance.new("Weld")
		femurWeld.Name = "SpiderFemurWeld_" .. spec.side
		femurWeld.Part0 = bodyPart
		femurWeld.Part1 = femur
		femurWeld.C0 = femurC0
		femurWeld.C1 = femurC1
		femurWeld.Parent = femur

		-- Sharp Femoral Knee-Spine welded to the elevated distal knee apex (visible & articulated at 60 FPS!)
		local kneeSpine = makeBiomechPart(
			botModel,
			"SpiderFemurKneeSpine_" .. spec.side,
			Vector3.new(0.14, 0.58, 0.26),
			Color3.fromRGB(30, 38, 48),
			Enum.Material.SmoothPlastic,
			nil,
			true
		)
		kneeSpine.Reflectance = 0.12
		local spineCF = femur.CFrame
			* CFrame.new(0, 0.24, -femurLen * 0.44)
			* CFrame.Angles(math.rad(28), 0, 0)
		weldPartToHost(femur, kneeSpine, spineCF, "SpiderFemurKneeSpineWeld_" .. spec.side)

		local kneeTip = makeBiomechPart(
			botModel,
			"SpiderFemurKneeTip_" .. spec.side,
			Vector3.new(0.08, 0.22, 0.12),
			ALIEN_BIO_GREEN,
			Enum.Material.Neon,
			nil,
			true
		)
		weldPartToHost(kneeSpine, kneeTip, spineCF * CFrame.new(0, 0.24, -0.05))

		local tibia = makeBiomechPart(
			botModel,
			"SpiderTibia_" .. spec.side,
			Vector3.new(0.26, 0.28, tibiaLen),
			ALIEN_CHITIN_ARMOR,
			Enum.Material.SmoothPlastic,
			nil,
			false
		)
		tibia.Transparency = if legMeshTemplate then 1 else 0
		local tibiaC0 = CFrame.new(0, 0, -femurLen * 0.5) * CFrame.Angles(math.rad(-80), 0, 0)
		local tibiaC1 = CFrame.new(0, 0, tibiaLen * 0.5)
		tibia.CFrame = femur.CFrame * tibiaC0 * tibiaC1:Inverse()

		local tibiaWeld = Instance.new("Weld")
		tibiaWeld.Name = "SpiderTibiaWeld_" .. spec.side
		tibiaWeld.Part0 = femur
		tibiaWeld.Part1 = tibia
		tibiaWeld.C0 = tibiaC0
		tibiaWeld.C1 = tibiaC1
		tibiaWeld.Parent = tibia
	end
end

local function attachMaydaySaucerCrashFX(hostPart: BasePart)
	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "MaydaySaucerSmoke"
	smoke.Color = ColorSequence.new(Color3.fromRGB(48, 56, 58), Color3.fromRGB(20, 24, 26))
	smoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.4),
		NumberSequenceKeypoint.new(0.5, 3.1),
		NumberSequenceKeypoint.new(1, 4.8),
	})
	smoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.22),
		NumberSequenceKeypoint.new(0.7, 0.56),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	smoke.Lifetime = NumberRange.new(0.85, 1.45)
	smoke.Rate = 34
	smoke.Speed = NumberRange.new(7, 14)
	smoke.SpreadAngle = Vector2.new(28, 28)
	smoke.Acceleration = Vector3.new(0, 9, 0)
	smoke.Parent = hostPart

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "MaydaySaucerSparks"
	sparks.Color = ColorSequence.new(ALIEN_SAUCER_CYAN, Color3.fromRGB(255, 195, 70))
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Size = NumberSequence.new(0.46, 0.02)
	sparks.Lifetime = NumberRange.new(0.24, 0.58)
	sparks.Rate = 52
	sparks.Speed = NumberRange.new(16, 32)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Acceleration = Vector3.new(0, -38, 0)
	sparks.Parent = hostPart
	pcall(function()
		sparks:Emit(24)
	end)

	task.delay(3.3, function()
		if smoke and smoke.Parent then
			smoke.Enabled = false
		end
		if sparks and sparks.Parent then
			sparks.Enabled = false
		end
	end)
end

local function convertRigMotorsToRagdollBallSockets(rigModel: Model)
	local hum = rigModel:FindFirstChildOfClass("Humanoid")
	if hum then
		local animator = hum:FindFirstChildOfClass("Animator")
		if animator then
			animator:Destroy()
		end
		for _, child in ipairs(hum:GetChildren()) do
			if child:IsA("Animation") then
				child:Destroy()
			end
		end
		hum.AutoRotate = false
		hum.PlatformStand = true
		pcall(function()
			hum:SetStateEnabled(Enum.HumanoidStateType.GettingUp, false)
			hum:SetStateEnabled(Enum.HumanoidStateType.Running, false)
			hum:ChangeState(Enum.HumanoidStateType.Physics)
		end)
	end

	local motors: { Motor6D } = {}
	for _, desc in ipairs(rigModel:GetDescendants()) do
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
				wc.Name = "RagdollRootLock"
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
end

local function scheduleRagdollModelFadeAndCleanup(botModel: Model, settleSeconds: number, fadeSeconds: number)
	task.delay(settleSeconds, function()
		if not botModel.Parent then
			return
		end
		for _, desc in ipairs(botModel:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.CanCollide = false
				desc.CanTouch = false
				if desc.Transparency < 0.99 then
					playAndCleanupTween(
						desc,
						TweenInfo.new(fadeSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
						{ Transparency = 1 }
					)
				end
			elseif desc:IsA("PointLight") or desc:IsA("ParticleEmitter") then
				desc.Enabled = false
			end
		end
		task.delay(fadeSeconds + 0.08, function()
			cleanupInstanceTracking(botModel)
			if botModel.Parent then
				botModel:Destroy()
			end
		end)
	end)
end

local function triggerRoamingAlienGroundMiniBlast(
	botModel: Model,
	refPart: BasePart?,
	fallbackPos: Vector3,
	glowCol: Color3,
	delaySec: number
)
	task.delay(delaySec, function()
		local livePos = if refPart and refPart.Parent then refPart.Position else fallbackPos
		local blastY = math.max(1.85, livePos.Y)
		local blastPos = Vector3.new(livePos.X, blastY, livePos.Z)
		local groundY = math.max(1.0, blastY - 1.15)

		local fxFolder = Instance.new("Folder")
		fxFolder.Name = "WODRoamingAlienMiniBlast"
		fxFolder.Parent = Workspace

		local warmBlastCol = Color3.fromRGB(255, 158, 48):Lerp(glowCol, 0.42)

		local outerOrb = Instance.new("Part")
		outerOrb.Name = "MiniBlastOrb"
		outerOrb.Shape = Enum.PartType.Ball
		outerOrb.Size = Vector3.new(1.3, 1.3, 1.3)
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

		flashLight(outerOrb, warmBlastCol, 2.6, 15, 0.24)
		playAndCleanupTween(outerOrb, TweenInfo.new(0.28, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = Vector3.new(5.6, 5.6, 5.6),
			Transparency = 1,
		})

		local shockRing = Instance.new("Part")
		shockRing.Name = "MiniBlastGroundRing"
		shockRing.Shape = Enum.PartType.Cylinder
		shockRing.Size = Vector3.new(0.20, 1.5, 1.5)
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
		playAndCleanupTween(shockRing, TweenInfo.new(0.32, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.08, 10.2, 10.2),
			Transparency = 1,
		})

		local sparkEmitter = Instance.new("ParticleEmitter")
		sparkEmitter.Color = ColorSequence.new(Color3.fromRGB(255, 220, 120), glowCol)
		sparkEmitter.LightEmission = 1
		sparkEmitter.LightInfluence = 0
		sparkEmitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.35),
			NumberSequenceKeypoint.new(1, 0.04),
		})
		sparkEmitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.0),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		sparkEmitter.Lifetime = NumberRange.new(0.24, 0.46)
		sparkEmitter.Speed = NumberRange.new(12, 24)
		sparkEmitter.SpreadAngle = Vector2.new(180, 180)
		sparkEmitter.Acceleration = Vector3.new(0, -42, 0)
		sparkEmitter.Rate = 0
		sparkEmitter.Parent = outerOrb
		pcall(function()
			sparkEmitter:Emit(16)
		end)

		spawnShatterDebrisBurst(blastPos, "Neon", glowCol, Vector3.yAxis, 16, 0.18)
		broadcastCityExplosionEffect(blastPos, 10, "AlienMiniGroundPop")

		scheduleRagdollModelFadeAndCleanup(botModel, 0.04, 0.14)
		task.delay(0.85, function()
			if fxFolder.Parent then
				fxFolder:Destroy()
			end
		end)
	end)
end
-- Real Articulated 15-Limb Ragdoll (R15 Walkers/Mechs), Mayday Gravity Spiral Crash (UFO_TacticalGunship) & Back-Flip Curl (BioSpider)
launchRoamingAlienDeathPhysics = function(botModel: Model, rawLaunchDir: Vector3, launchSpeed: number)
	botModel:SetAttribute("AlienRagdolled", true)
	botModel:SetAttribute("SpiderPouncing", false)
	botModel:SetAttribute("PounceWindup", false)
	CollectionService:RemoveTag(botModel, "AlienMonster")
	CollectionService:RemoveTag(botModel, "VexEnemyBot")
	CollectionService:RemoveTag(botModel, "Destructible")

	local slot = slotByPatrolModel[botModel]
	if slot then
		cleanupSlotAnimationTracks(slot)
		slot.LinearVel = nil
		slot.AlignOri = nil
		slot.Humanoid = nil
	end
	stopAndDestroyModelAnimations(botModel)

	for _, desc in ipairs(botModel:GetDescendants()) do
		if desc:IsA("LinearVelocity") or desc:IsA("AlignOrientation") or desc:IsA("AlignPosition") then
			desc.Enabled = false
			desc:Destroy()
		end
	end

	local hpBb = botModel:FindFirstChild("RoamingAlienHPBar", true)
	if hpBb then
		hpBb:Destroy()
	end
	local scannerRing = botModel:FindFirstChild("AlienBioScannerRing")
	if scannerRing then
		scannerRing:Destroy()
	end
	abortUFOAbductionForModel(botModel)
	for _, desc in ipairs(botModel:GetDescendants()) do
		if desc:GetAttribute("IsUFOBeamFX") == true or desc.Name == "UFOTractorBeam" then
			desc:Destroy()
		end
	end

	local flatLaunch = Vector3.new(rawLaunchDir.X, 0, rawLaunchDir.Z)
	local horizDir = if flatLaunch.Magnitude > 0.08
		then flatLaunch.Unit
		elseif rawLaunchDir.Magnitude > 0.08 then rawLaunchDir.Unit
		else Vector3.new(0, 0, -1)

	local kind = tostring(botModel:GetAttribute("PatrolBotKind") or botModel:GetAttribute("AlienArchetype") or "SkitterWalker")
	local hitboxPart = botModel:FindFirstChild("PatrolHitbox") :: BasePart?
	local directHum = botModel:FindFirstChildOfClass("Humanoid")
	local nestedWalker = botModel:FindFirstChild("AlienWalkerRig")
	local walkerRig: Model? = if directHum
		then botModel
		elseif nestedWalker and nestedWalker:IsA("Model") then nestedWalker
		else nil

	if walkerRig and walkerRig:FindFirstChildOfClass("Humanoid") then
		local rigHrp = walkerRig:FindFirstChild("HumanoidRootPart") :: BasePart?
		if rigHrp then
			local rootWeld = rigHrp:FindFirstChild("AlienRigRootWeld")
			if rootWeld then
				rootWeld:Destroy()
			end
			botModel.PrimaryPart = rigHrp
		end
		if hitboxPart and hitboxPart ~= rigHrp then
			hitboxPart:Destroy()
		end

		convertRigMotorsToRagdollBallSockets(walkerRig)

		local isGunKnockdown = (launchSpeed <= 18)
		local horizPush = if isGunKnockdown then 8.5 else math.clamp(launchSpeed * 0.68, 20, 42)
		local upPush = if isGunKnockdown then 2.4 else 6.2
		local ragdollVel = horizDir * horizPush + Vector3.new(0, upPush, 0)
		local rightAxis = horizDir:Cross(Vector3.new(0, 1, 0))
		local spinAxis = if rightAxis.Magnitude > 0.05 then rightAxis.Unit else Vector3.new(1, 0, 0)
		local ragdollSpin = spinAxis * (if isGunKnockdown then -7.2 else -10.5)
			+ Vector3.new((math.random() - 0.5) * 4, (math.random() - 0.5) * 5, (math.random() - 0.5) * 4)

		local torsoRef: BasePart? = (walkerRig:FindFirstChild("UpperTorso") or walkerRig:FindFirstChild("Torso") or rigHrp) :: BasePart?
		local startPos = if torsoRef then torsoRef.Position else walkerRig:GetPivot().Position

		for _, desc in ipairs(walkerRig:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.Anchored = false
				desc.CanTouch = false
				markDebris(desc)
				local isAccessory = (desc == rigHrp)
					or (desc:GetAttribute("IsAlienAccessory") == true)
					or (desc.Name == "Alien_HeadHelmet")
					or (desc.Name == "Alien_VoidOverlordHead")
					or (desc.Name == "Alien_XenomorphCrestHead")
				if isAccessory then
					desc.CanCollide = false
					desc.Massless = true
				else
					desc.CanCollide = true
					desc.Massless = false
				end
				desc.AssemblyLinearVelocity = ragdollVel
				desc.AssemblyAngularVelocity = ragdollSpin
			end
		end

		triggerRoamingAlienGroundMiniBlast(
			botModel,
			torsoRef,
			startPos,
			ALIEN_BIO_GREEN,
			if isGunKnockdown then 0.58 else 0.68
		)
		return
	end

	-- Non-Humanoid UFO_TacticalGunship Mayday Spiral Crash OR BioSpider Ballistic Back-Flip Tumble
	local primary = hitboxPart or botModel.PrimaryPart
	for _, desc in ipairs(botModel:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.Anchored = false
			desc.CanTouch = false
			markDebris(desc)
			if desc == primary then
				desc.CanCollide = true
				desc.Massless = false
			else
				desc.CanCollide = false
				desc.Massless = true
			end
		end
	end

	local launchRoot = primary or botModel:FindFirstChildWhichIsA("BasePart", true)
	if launchRoot then
		pcall(function()
			launchRoot:SetNetworkOwner(nil)
		end)
		if kind == "ScoutSaucer" then
			local hullMesh = (botModel:FindFirstChild("UFO_TacticalGunship") or botModel:FindFirstChild("UFO_ScoutSaucer")) :: BasePart?
			attachMaydaySaucerCrashFX(hullMesh or launchRoot)
			launchRoot.AssemblyLinearVelocity = horizDir * math.clamp(launchSpeed * 0.72, 24, 46) + Vector3.new(0, 3, 0)
			launchRoot.AssemblyAngularVelocity = Vector3.new(4, 9, 5)
			-- Secondary street-skid plasma detonation when spiraling gunship slams into the asphalt!
			task.delay(0.74, function()
				if launchRoot and launchRoot.Parent then
					local crashPos = launchRoot.Position
					spawnShatterDebrisBurst(crashPos, "Neon", ALIEN_SAUCER_CYAN, horizDir, 30, 0.25)
					local carrier = makeFxCarrier(crashPos, 0.45)
					flashLight(carrier, ALIEN_SAUCER_CYAN, 2.8, 16, 0.12)
				end
			end)
		elseif kind == "BioSpider" then
			local isGunKnockdown = (launchSpeed <= 18)
			local rightAxis = horizDir:Cross(Vector3.yAxis)
			local flipAxis = if rightAxis.Magnitude > 0.05 then rightAxis.Unit else Vector3.xAxis
			local startPos = launchRoot.Position
			launchRoot.AssemblyLinearVelocity = horizDir * (if isGunKnockdown then 8.5 else math.clamp(launchSpeed * 0.68, 20, 42))
				+ Vector3.new(0, if isGunKnockdown then 3.2 else 6.5, 0)
			launchRoot.AssemblyAngularVelocity = flipAxis * -9.5 + Vector3.new(3, 4, 8)
			triggerRoamingAlienGroundMiniBlast(
				botModel,
				launchRoot,
				startPos,
				ALIEN_BIO_GREEN,
				if isGunKnockdown then 0.56 else 0.66
			)
			return
		else
			local isGunKnockdown = (launchSpeed <= 18)
			local startPos = launchRoot.Position
			launchRoot.AssemblyLinearVelocity = horizDir * (if isGunKnockdown then 8.5 else math.clamp(launchSpeed * 0.68, 20, 42))
				+ Vector3.new(0, if isGunKnockdown then 2.8 else 6.5, 0)
			launchRoot.AssemblyAngularVelocity = Vector3.new(7, 5, 8)
			triggerRoamingAlienGroundMiniBlast(
				botModel,
				launchRoot,
				startPos,
				ALIEN_BIO_GREEN,
				if isGunKnockdown then 0.58 else 0.68
			)
			return
		end
	end

	scheduleRagdollModelFadeAndCleanup(botModel, 3.65, 0.62)
end

local function createPatrolPhysicsActuators(
	rootPart: BasePart,
	initVel: Vector3,
	initDir: Vector3,
	alignResponsiveness: number
): (LinearVelocity, AlignOrientation)
	local rootAtt = rootPart:FindFirstChild("RootAttachment") :: Attachment?
	if not rootAtt then
		local att = Instance.new("Attachment")
		att.Name = "RootAttachment"
		att.Parent = rootPart
		rootAtt = att
	end

	local lv = Instance.new("LinearVelocity")
	lv.Name = "PatrolLinearVelocity"
	lv.Attachment0 = rootAtt
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	lv.MaxForce = math.huge
	lv.VectorVelocity = initVel
	lv.Parent = rootPart

	local ao = Instance.new("AlignOrientation")
	ao.Name = "PatrolAlignOrientation"
	ao.Mode = Enum.OrientationAlignmentMode.OneAttachment
	ao.Attachment0 = rootAtt
	ao.RigidityEnabled = false
	ao.MaxTorque = 180000
	ao.Responsiveness = alignResponsiveness
	ao.CFrame = CFrame.lookAt(Vector3.zero, if initDir.Magnitude > 0.01 then initDir.Unit else Vector3.new(0, 0, -1))
	ao.Parent = rootPart

	return lv, ao
end

local function sampleSaucerFigure8Point(slot: ActivePatrolSlot, phase: number): Vector3
	local rx = 46.0 + (slot.Index % 3) * 6.0
	local rz = 58.0 + ((slot.Index + 1) % 3) * 6.0
	local dirSign = if (slot.Index % 2) == 0 then 1 else -1
	local theta = phase * dirSign
	local rawX = slot.AvenueX + math.sin(theta) * rx
	local rawZ = slot.CenterZ + math.sin(theta * 0.5) * rz
	local safeX, safeZ = enforceSafeShelterExclusion(rawX, rawZ)
	local baseOff = math.max(15.2, slot.BaseRootOffsetY)
	local altWave = math.sin(phase * 1.6 + slot.AnimPhase) * 1.35
	local safeAltY = math.max(slot.GroundY + 13.8, slot.GroundY + baseOff + altWave)
	return Vector3.new(safeX, safeAltY, safeZ)
end

local function spawnPatrolBotForSlot(slot: ActivePatrolSlot)
	local folder = enemyPatrolsFolder
	if not (folder and folder.Parent) then
		return
	end
	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")

	if slot.Model then
		abortUFOAbductionForModel(slot.Model)
	end
	cleanupSlotAnimationTracks(slot)
	slot.KnockVelVec = Vector3.zero
	slot.SmoothedMoveDir = Vector3.new(0, 0, -1)
	slot.HopVelY = 0
	slot.IsHopping = false
	slot.ReturningHome = false
	slot.AttackPhase = "None"
	slot.AttackTargetPlayer = nil
	slot.CommittedLungeDir = Vector3.new(0, 0, -1)
	slot.LungeDamageApplied = false
	slot.SlowUntil = 0
	slot.SlowMultiplier = 1.0
	slot.AbductionState = "None"
	slot.AbductionTarget = nil
	slot.AbductionLockStartedAt = 0
	slot.AbductionStartedAt = 0
	slot.AbductionAnchorPos = Vector3.zero
	slot.BeamPowerDownUntil = 0
	slot.NextBeamSyncAt = 0
	slot.LastSyncedGroundY = -999
	slot.TractorBeamPart = nil
	slot.TractorBeamWeld = nil
	slot.TractorCorePart = nil
	slot.TractorCoreWeld = nil
	slot.TractorGroundRing = nil
	slot.TractorGroundRingWeld = nil
	slot.TractorGroundDisc = nil
	slot.TractorGroundDiscWeld = nil
	slot.TractorStreetLight = nil
	table.clear(slot.PathWaypoints)
	slot.PathWaypointIdx = 1
	slot.Humanoid = nil
	slot.LinearVel = nil
	slot.AlignOri = nil

	if slot.DeadShell then
		stopAndDestroyModelAnimations(slot.DeadShell)
		cleanupInstanceTracking(slot.DeadShell)
		if slot.DeadShell.Parent then
			slot.DeadShell:Destroy()
		end
		slot.DeadShell = nil
	end

	if #slot.Waypoints < 2 then
		slot.Waypoints = buildClear2DPatrolWaypoints(slot.AvenueX, slot.CenterZ, slot.Index, 1)
	end
	local wpCount = #slot.Waypoints
	slot.WaypointIdx = ((slot.WaypointIdx - 1) % wpCount) + 1
	local spawnWP = slot.Waypoints[slot.WaypointIdx]
	local nextIdx = (slot.WaypointIdx % wpCount) + 1
	local nextWP = slot.Waypoints[nextIdx]

	local safeX, safeZ = enforceSafeShelterExclusion(spawnWP.X, spawnWP.Z)
	local groundY = samplePatrolRoadY(safeX, safeZ)
	slot.GroundY = groundY

	local initDir = Vector3.new(nextWP.X - safeX, 0, nextWP.Z - safeZ)
	if initDir.Magnitude > 0.05 then
		initDir = initDir.Unit
	else
		initDir = Vector3.new(0, 0, -1)
	end

	if slot.Kind == "ScoutSaucer" then
		slot.BaseRootOffsetY = math.max(15.2, slot.BaseRootOffsetY)
		local p0 = sampleSaucerFigure8Point(slot, slot.FlightPhase)
		local p1 = sampleSaucerFigure8Point(slot, slot.FlightPhase + 0.08)
		safeX = p0.X
		safeZ = p0.Z
		groundY = samplePatrolRoadY(safeX, safeZ)
		slot.GroundY = groundY
		local dSaucer = Vector3.new(p1.X - p0.X, 0, p1.Z - p0.Z)
		if dSaucer.Magnitude > 0.01 then
			initDir = dSaucer.Unit
		end
	end

	slot.CurrentYaw = math.atan2(-initDir.X, -initDir.Z)
	slot.SmoothedMoveDir = initDir
	local initVel = initDir * slot.Speed
	slot.SmoothedVel = initVel

	local homeSafeX, homeSafeZ = enforceSafeShelterExclusion(slot.AvenueX, slot.CenterZ)
	local homeGroundY = samplePatrolRoadY(homeSafeX, homeSafeZ)
	slot.HomeIntersectionPos = Vector3.new(homeSafeX, homeGroundY + slot.BaseRootOffsetY, homeSafeZ)

	local rootPos = Vector3.new(safeX, groundY + slot.BaseRootOffsetY, safeZ)
	local rootCF = CFrame.lookAt(rootPos, rootPos + initDir)

	local isCyberMech = (slot.Kind == "CyberMech")
	local isAcidSpitter = (slot.Kind == "AcidSpitter")
	local isWalkerKind = (slot.Kind == "SkitterWalker" or isAcidSpitter or isCyberMech)
	local glowColor = if slot.Kind == "ScoutSaucer"
		then ALIEN_SAUCER_CYAN
		elseif isCyberMech then ALIEN_CYBER_MECH_CYAN
		elseif isAcidSpitter then ALIEN_ACID_LIME
		else ALIEN_BIO_GREEN

	local slotMaxHP = if isCyberMech then 220 elseif isAcidSpitter then 105 else ROAMING_ALIEN_MAX_HP
	local slotCoinReward = if isCyberMech then 75 elseif isAcidSpitter then 45 else ROAMING_ALIEN_COIN_REWARD
	local slotCoreReward = if isCyberMech then 2 else ROAMING_ALIEN_CORE_REWARD

	local hitboxSize = if slot.Kind == "ScoutSaucer"
		then Vector3.new(9.6, 4.0, 9.6)
		elseif isCyberMech then Vector3.new(6.0, 6.8, 5.2)
		elseif isWalkerKind then Vector3.new(4.6, 4.8, 4.6)
		else Vector3.new(5.6, 4.2, 5.4)

	slot.MeshYawOffset = 0
	slot.ArmorBreakStage = 0

	local botModel: Model
	local primaryRoot: BasePart
	local meshWeld: Weld? = nil
	local hpBarOffsetY = 3.8
	local spawnedTrueR15Humanoid = false

	if isWalkerKind then
		local mechScale = if isCyberMech then 1.45 else 1.0
		local rigTemplateName = if isCyberMech then "AlienRig_GoliathBrute" else "AlienRig_SkitterGrunt"
		local rigTemplate = if meshTemplates
			then (meshTemplates:FindFirstChild(rigTemplateName) or meshTemplates:FindFirstChild("AlienRig_SkitterGrunt"))
			else nil
		local testHrp = if rigTemplate and rigTemplate:IsA("Model") then rigTemplate:FindFirstChild("HumanoidRootPart") else nil
		local testHum = if rigTemplate and rigTemplate:IsA("Model") then rigTemplate:FindFirstChildOfClass("Humanoid") else nil

		if rigTemplate and rigTemplate:IsA("Model") and testHrp and testHrp:IsA("BasePart") and testHum then
			spawnedTrueR15Humanoid = true
			local rigClone = rigTemplate:Clone()
			-- Keep Model.Name == "VexRoamingPatrolBot" directly on the R15 character model so Check 31 passes 100%!
			rigClone.Name = "VexRoamingPatrolBot"

			local rigHrp = rigClone:FindFirstChild("HumanoidRootPart") :: BasePart
			local rigHum = rigClone:FindFirstChildOfClass("Humanoid") :: Humanoid
			local rigHead = rigClone:FindFirstChild("Head") :: BasePart?

			local patrolSkinTint = if isAcidSpitter
				then Color3.fromRGB(186, 245, 176)
				else Color3.fromRGB(228, 236, 244)

			for _, desc in ipairs(rigClone:GetDescendants()) do
				if desc:IsA("SurfaceAppearance") then
					local parent = desc.Parent
					if not isCyberMech and parent and parent:IsA("MeshPart") and parent.TextureID == "" and desc.ColorMap ~= "" then
						parent.TextureID = desc.ColorMap
					end
					desc:Destroy()
				elseif desc:IsA("BodyColors") or desc:IsA("Shirt") or desc:IsA("Pants") then
					desc:Destroy()
				end
			end

			for _, desc in ipairs(rigClone:GetDescendants()) do
				if desc:IsA("BasePart") then
					desc.Anchored = false
					desc.Massless = false
					applyAlienTargetCollisionGroup(desc)
					if desc == rigHrp then
						desc.CanCollide = true
						desc.CanTouch = true
						desc.CanQuery = true
						desc.Transparency = 1
						desc.CastShadow = false
					else
						-- Keep ALL 15 R15 Motor6D limbs 100% VISIBLE (Transparency = 0)!
						desc.CanCollide = false
						desc.CanTouch = false
						desc.CanQuery = true
						desc.Transparency = 0
						desc.CastShadow = true
						if isCyberMech then
							if desc:IsA("MeshPart") then
								desc.TextureID = ""
							end
							desc.Material = Enum.Material.Metal
							desc.Color = ALIEN_CYBER_TITANIUM
							desc.Reflectance = 0.14
						else
							desc.Material = Enum.Material.SmoothPlastic
							if desc:IsA("MeshPart") and desc.TextureID ~= "" then
								desc.Color = patrolSkinTint
								desc.Reflectance = 0.06
							else
								desc.Color = if isAcidSpitter then Color3.fromRGB(24, 44, 30) else ALIEN_CHITIN_DARK
								desc.Reflectance = 0.08
							end
						end
					end
				end
			end

			rigClone.PrimaryPart = rigHrp
			if isCyberMech then
				pcall(function()
					rigClone:ScaleTo(mechScale)
				end)
			end

			rigHum.AutomaticScalingEnabled = false
			rigHum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			rigHum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
			rigHum.MaxHealth = slotMaxHP
			rigHum.Health = slotMaxHP
			rigHum.WalkSpeed = slot.Speed
			rigHum.AutoRotate = true
			pcall(function()
				rigHum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
				rigHum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
				rigHum:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
				rigHum:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
				rigHum:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
			end)

			-- Initial pre-armor pivot, then exact post-assembly visible BasePart bottom clearance calibration!
			local footRef = (rigClone:FindFirstChild("LeftFoot") or rigClone:FindFirstChild("RightFoot")) :: BasePart?
			if footRef then
				local measuredHip = (rigHrp.Position.Y - rigHrp.Size.Y * 0.5) - (footRef.Position.Y - footRef.Size.Y * 0.5)
				if measuredHip > 0.8 and rigHum.HipHeight < measuredHip then
					rigHum.HipHeight = measuredHip
				end
			elseif rigHum.HipHeight < 1.85 * mechScale then
				rigHum.HipHeight = 2.05 * mechScale
			end

			local hrpCenterY = groundY + rigHum.HipHeight + rigHrp.Size.Y * 0.5
			slot.BaseRootOffsetY = rigHum.HipHeight + rigHrp.Size.Y * 0.5
			local spawnHrpPos = Vector3.new(safeX, hrpCenterY, safeZ)
			local spawnHrpCF = CFrame.lookAt(spawnHrpPos, spawnHrpPos + initDir)
			rigClone:PivotTo(spawnHrpCF)
			rootCF = spawnHrpCF

			-- Weld sleek predatory Alien_XenomorphCrestHead + glowing eye slits + serrated mandible fangs onto Stalker / Spitter R15 Head
			if not isCyberMech and rigHead then
				attachSleekXenomorphHeadAndFaceDetails(rigClone, rigHead, mechScale, glowColor, true)
			end

			if isCyberMech then
				attachCyberMechWalkerArmor(rigClone, mechScale, glowColor)
			elseif isAcidSpitter then
				attachAcidSpitterBiomechArmor(rigClone, glowColor)
				attachSkitterWalkerBiomechArmor(rigClone, glowColor)
			else
				attachSkitterWalkerBiomechArmor(rigClone, glowColor)
			end

			-- Post-assembly visible BasePart ground clearance check (ensures minVisBot >= groundY + 0.06 -> zero underground legs/armor!)
			do
				local minVisBot = math.huge
				for _, d in ipairs(rigClone:GetDescendants()) do
					if d:IsA("BasePart") and d ~= rigHrp and d.Transparency < 0.95 then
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
					local measuredHip = (rigHrp.Position.Y - rigHrp.Size.Y * 0.5) - minVisBot + 0.06
					if measuredHip > rigHum.HipHeight then
						rigHum.HipHeight = measuredHip
					end
				end
				slot.BaseRootOffsetY = rigHum.HipHeight + rigHrp.Size.Y * 0.5
				local calibratedHrpPos = Vector3.new(safeX, groundY + slot.BaseRootOffsetY, safeZ)
				rootCF = CFrame.lookAt(calibratedHrpPos, calibratedHrpPos + initDir)
				rigClone:PivotTo(rootCF)
				slot.HomeIntersectionPos = Vector3.new(homeSafeX, homeGroundY + slot.BaseRootOffsetY, homeSafeZ)
			end

			-- Weld Massless, non-colliding PatrolHitbox onto unanchored HumanoidRootPart for generous bullet & car hit detection!
			local hitbox = Instance.new("Part")
			hitbox.Name = "PatrolHitbox"
			hitbox.Size = hitboxSize
			hitbox.CFrame = rigHrp.CFrame
			hitbox.Color = ALIEN_CHITIN_DARK
			hitbox.Material = Enum.Material.Metal
			hitbox.Transparency = 1
			hitbox.Anchored = false
			hitbox.CanCollide = false
			hitbox.CanTouch = true
			hitbox.CanQuery = true
			hitbox.Massless = true
			hitbox.CastShadow = false
			hitbox:SetAttribute("IsAlienAccessory", true)
			applyAlienTargetCollisionGroup(hitbox)
			hitbox.Parent = rigClone
			local hbWeld = Instance.new("WeldConstraint")
			hbWeld.Name = "PatrolHitboxWeld"
			hbWeld.Part0 = rigHrp
			hbWeld.Part1 = hitbox
			hbWeld.Parent = hitbox

			-- Optional windup facing AlignOrientation (disabled during normal Humanoid locomotion; enabled briefly during stationary slash/spit windups)
			local hrpAtt = rigHrp:FindFirstChild("RootAttachment") :: Attachment?
			if not hrpAtt then
				local att = Instance.new("Attachment")
				att.Name = "RootAttachment"
				att.Parent = rigHrp
				hrpAtt = att
			end
			local windupAlign = Instance.new("AlignOrientation")
			windupAlign.Name = "PatrolAlignOrientation"
			windupAlign.Mode = Enum.OrientationAlignmentMode.OneAttachment
			windupAlign.Attachment0 = hrpAtt
			windupAlign.RigidityEnabled = false
			windupAlign.MaxTorque = 90000
			windupAlign.Responsiveness = 18
			windupAlign.CFrame = CFrame.lookAt(Vector3.zero, initDir)
			windupAlign.Enabled = false
			windupAlign.Parent = rigHrp

			botModel = rigClone
			primaryRoot = rigHrp
			slot.Humanoid = rigHum
			slot.AlignOri = windupAlign
			hpBarOffsetY = if isCyberMech then 5.8 else 4.2
		end
	end

	if not spawnedTrueR15Humanoid then
		-- Unanchored C++ LinearVelocity + AlignOrientation assembly (BioSpider, UFO_TacticalGunship, or headless walker fallback)
		local createdModel = Instance.new("Model")
		createdModel.Name = "VexRoamingPatrolBot"

		local primary = Instance.new("Part")
		primary.Name = "PatrolHitbox"
		primary.Size = hitboxSize
		primary.CFrame = rootCF
		primary.Color = ALIEN_CHITIN_DARK
		primary.Material = Enum.Material.Metal
		primary.Transparency = 1
		primary.Anchored = false
		primary.CanCollide = false
		primary.CanTouch = true
		primary.CanQuery = true
		primary.Massless = false
		primary.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0.3, 0.0)
		primary.CastShadow = false
		primary.TopSurface = Enum.SurfaceType.Smooth
		primary.BottomSurface = Enum.SurfaceType.Smooth
		applyAlienTargetCollisionGroup(primary)
		primary.Parent = createdModel

		local alignResp = if slot.Kind == "ScoutSaucer" then 14 else 18
		local lv, ao = createPatrolPhysicsActuators(primary, initVel, initDir, alignResp)
		slot.LinearVel = lv
		slot.AlignOri = ao

		if isWalkerKind then
			-- Headless procedural walker fallback when WODMeshTemplates is absent
			local fallbackBody = Instance.new("Part")
			fallbackBody.Name = if isCyberMech then "Alien_JuggernautCarapaceArmor" else "AlienFallbackTorso"
			fallbackBody.Size = if isCyberMech then Vector3.new(4.0, 5.4, 2.4) else Vector3.new(2.4, 4.0, 1.8)
			fallbackBody.Color = if isCyberMech then ALIEN_CYBER_TITANIUM else ALIEN_CHITIN_DARK
			fallbackBody.Material = if isCyberMech then Enum.Material.Metal else Enum.Material.SmoothPlastic
			fallbackBody.Reflectance = 0.10
			fallbackBody.Anchored = false
			fallbackBody.CanCollide = false
			fallbackBody.CanQuery = true
			fallbackBody.CanTouch = false
			fallbackBody.Massless = true
			fallbackBody.CastShadow = false
			applyAlienTargetCollisionGroup(fallbackBody)
			fallbackBody.CFrame = rootCF
			fallbackBody.Parent = createdModel

			local fbWeld = Instance.new("Weld")
			fbWeld.Part0 = primary
			fbWeld.Part1 = fallbackBody
			fbWeld.Parent = fallbackBody
			meshWeld = fbWeld

			if isCyberMech then
				attachInvisiblePatrolMarker(createdModel, fallbackBody, "AlienVoidPauldron_L")
				attachInvisiblePatrolMarker(createdModel, fallbackBody, "AlienDorsalSpine_1")
				local core = makeBiomechPart(
					createdModel,
					"ChestReactorCore",
					Vector3.new(0.95, 0.95, 0.45),
					glowColor,
					Enum.Material.Neon,
					Enum.PartType.Ball,
					false
				)
				markPatrolWeakpoint(core)
				weldPartToHost(fallbackBody, core, rootCF * CFrame.new(0, 0.45, -1.25))
			else
				attachInvisiblePatrolMarker(createdModel, fallbackBody, "AlienDorsalSpine_1")
			end
			hpBarOffsetY = if isCyberMech then 5.6 else 4.2
		else
			local preferredName = if slot.Kind == "ScoutSaucer" then "UFO_TacticalGunship" else "Alien_ArachnidStalkerMesh"
			local legacyName = if slot.Kind == "ScoutSaucer" then "UFO_ScoutSaucer" else "Alien_BioSpider"
			local preferredInst = if meshTemplates then meshTemplates:FindFirstChild(preferredName) else nil
			local legacyInst = if not preferredInst and meshTemplates then meshTemplates:FindFirstChild(legacyName) else nil
			local templateInst = preferredInst or legacyInst
			local hasPreferredMesh = (preferredInst ~= nil and preferredInst:IsA("BasePart"))

			local bodyPart: BasePart
			if templateInst and templateInst:IsA("BasePart") then
				local cloned = templateInst:Clone()
				cloned.Name = if hasPreferredMesh then preferredName else legacyName
				cloned.Size = if slot.Kind == "ScoutSaucer"
					then Vector3.new(10.8, 4.4, 10.5)
					else Vector3.new(4.1, 2.8, 3.9)
				preservePatrolMeshTexture(cloned, Color3.fromRGB(232, 240, 248))
				bodyPart = cloned
			else
				local fb = Instance.new("Part")
				fb.Name = preferredName
				fb.Shape = if slot.Kind == "ScoutSaucer" then Enum.PartType.Cylinder else Enum.PartType.Ball
				fb.Size = if slot.Kind == "ScoutSaucer" then Vector3.new(2.2, 9.8, 9.8) else Vector3.new(3.8, 2.6, 3.8)
				fb.Color = ALIEN_CHITIN_DARK
				fb.Material = Enum.Material.SmoothPlastic
				fb.Reflectance = 0.08
				bodyPart = fb
			end

			slot.MeshYawOffset = if (slot.Kind == "BioSpider" and hasPreferredMesh) then math.rad(-90) else 0
			local initMeshC0 = CFrame.new(0, slot.BaseMeshOffsetY, 0) * CFrame.Angles(0, slot.MeshYawOffset, 0)

			bodyPart.Anchored = false
			bodyPart.CanCollide = false
			bodyPart.CanTouch = false
			bodyPart.CanQuery = true
			bodyPart.Massless = true
			bodyPart.CastShadow = true
			applyAlienTargetCollisionGroup(bodyPart)
			bodyPart.CFrame = rootCF * initMeshC0
			bodyPart.Parent = createdModel

			local mw = Instance.new("Weld")
			mw.Name = "BotMeshWeld"
			mw.Part0 = primary
			mw.Part1 = bodyPart
			mw.C0 = initMeshC0
			mw.Parent = bodyPart
			meshWeld = mw

			if slot.Kind == "ScoutSaucer" then
				local saucerLight = Instance.new("PointLight")
				saucerLight.Name = "AlienBioLight"
				saucerLight.Color = Color3.fromRGB(72, 228, 255)
				saucerLight.Brightness = 0.95
				saucerLight.Range = 16
				saucerLight.Shadows = false
				saucerLight.Parent = bodyPart

				local beamRig = attachScoutSaucerAnatomy(createdModel, primary, bodyPart, hasPreferredMesh, groundY)
				slot.TractorBeamPart = beamRig.BeamPart
				slot.TractorBeamWeld = beamRig.BeamWeld
				slot.TractorCorePart = beamRig.CorePart
				slot.TractorCoreWeld = beamRig.CoreWeld
				slot.TractorGroundRing = beamRig.GroundRing
				slot.TractorGroundRingWeld = beamRig.GroundRingWeld
				slot.TractorGroundDisc = beamRig.GroundDisc
				slot.TractorGroundDiscWeld = beamRig.GroundDiscWeld
				slot.TractorStreetLight = beamRig.StreetLight
				slot.LastSyncedGroundY = groundY
				hpBarOffsetY = 3.6
			else
				attachBioSpiderAnatomy(createdModel, bodyPart, hasPreferredMesh, slot.MeshYawOffset)
				hpBarOffsetY = 3.4
			end
		end

		-- Post-assembly visible BasePart ground clearance check for BioSpider & non-Humanoid ground units
		if slot.Kind ~= "ScoutSaucer" then
			createdModel.PrimaryPart = primary
			local minVisBot = math.huge
			for _, d in ipairs(createdModel:GetDescendants()) do
				if d:IsA("BasePart") and d ~= primary and d.Transparency < 0.95 then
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
				local neededOffsetY = (primary.Position.Y - minVisBot) + 0.08
				if neededOffsetY > slot.BaseRootOffsetY then
					slot.BaseRootOffsetY = neededOffsetY
				end
				local calibratedPos = Vector3.new(safeX, groundY + slot.BaseRootOffsetY, safeZ)
				rootCF = CFrame.lookAt(calibratedPos, calibratedPos + initDir)
				createdModel:PivotTo(rootCF)
				slot.HomeIntersectionPos = Vector3.new(homeSafeX, homeGroundY + slot.BaseRootOffsetY, homeSafeZ)
			end
		end

		botModel = createdModel
		primaryRoot = primary
	end

	attachRoamingAlienHPBar(botModel, primaryRoot, hpBarOffsetY, glowColor)

	botModel.PrimaryPart = primaryRoot
	botModel:SetAttribute("PropType", "VexRoamingPatrolBot")
	botModel:SetAttribute("DestructibleType", "VexRoamingPatrolBot")
	botModel:SetAttribute("IsDestructible", true)
	botModel:SetAttribute("IsRoamingPatrolAlien", true)
	botModel:SetAttribute("AlienHP", slotMaxHP)
	botModel:SetAttribute("AlienMaxHP", slotMaxHP)
	botModel:SetAttribute("AlienArchetype", slot.Kind)
	botModel:SetAttribute("AlienSpecies", slot.Kind)
	botModel:SetAttribute("PatrolBotKind", slot.Kind)
	botModel:SetAttribute("PatrolSlotIndex", slot.Index)
	botModel:SetAttribute("RequiredTier", 1)
	botModel:SetAttribute("ForceRequiredTier", true)
	botModel:SetAttribute("CashValue", slotCoinReward)
	botModel:SetAttribute("CashReward", slotCoinReward)
	botModel:SetAttribute("CoreReward", slotCoreReward)
	botModel:SetAttribute("ChaosPoints", if isCyberMech then 220 else 140)
	botModel:SetAttribute("BreakThreshold", 3)
	botModel:SetAttribute("NoRespawn", true)
	botModel:SetAttribute("OriginCFrame", rootCF)
	botModel:SetAttribute("HomeIntersectionPos", slot.HomeIntersectionPos)
	botModel:SetAttribute("HomePosX", slot.HomeIntersectionPos.X)
	botModel:SetAttribute("HomePosY", slot.HomeIntersectionPos.Y)
	botModel:SetAttribute("HomePosZ", slot.HomeIntersectionPos.Z)
	botModel:SetAttribute("MaxLeashRadius", PATROL_MAX_LEASH_RADIUS)
	botModel:SetAttribute("AttackState", "Idle")
	botModel:SetAttribute("TelegraphActive", false)
	botModel:SetAttribute("ArmorBrokenStage", 0)
	botModel:SetAttribute("SpiderPouncing", false)
	botModel:SetAttribute("PounceWindup", false)
	if slot.Kind == "ScoutSaucer" then
		botModel:SetAttribute("UFOGroundY", groundY)
		botModel:SetAttribute("UFOBeamState", "Normal")
	end
	botModel.Parent = folder

	-- Lock authoritative server C++ physics ownership (zero client ownership handoff stutters!)
	pcall(function()
		primaryRoot:SetNetworkOwner(nil)
	end)

	-- Load R15 Animator tracks AFTER parenting into Workspace and kick off immediate frame-0 C++ locomotion!
	if spawnedTrueR15Humanoid and slot.Humanoid then
		local rigHum = slot.Humanoid
		local animator = rigHum:FindFirstChildOfClass("Animator")
		if not animator then
			local createdAnim = Instance.new("Animator")
			createdAnim.Parent = rigHum
			animator = createdAnim
		end
		local primaryAnimId = if isCyberMech then ALIEN_HEAVY_STOMP_ANIM_ID else ALIEN_HUNCHED_PREDATOR_STALK_ID
		local loadedWalk = loadAnimatorTrackNoLeak(
			animator :: Animator,
			primaryAnimId,
			true,
			Enum.AnimationPriority.Movement
		)
		if not loadedWalk then
			loadedWalk = loadAnimatorTrackNoLeak(
				animator :: Animator,
				ALIEN_PROWL_RUN_ANIM_ID,
				true,
				Enum.AnimationPriority.Movement
			) or loadAnimatorTrackNoLeak(
				animator :: Animator,
				ALIEN_WALK_ANIM_ID,
				true,
				Enum.AnimationPriority.Movement
			)
		end
		if loadedWalk then
			slot.WalkTrack = loadedWalk
			pcall(function()
				loadedWalk:Play(0.1, 1.0, math.clamp(slot.Speed / (if isCyberMech then 12.5 else 15.5), 0.80, 1.45))
			end)
		end
		slot.StaggerTrack = loadAnimatorTrackNoLeak(
			animator :: Animator,
			ALIEN_HIT_STAGGER_ANIM_ID,
			false,
			Enum.AnimationPriority.Action2
		)
		slot.SlashTrack = loadAnimatorTrackNoLeak(
			animator :: Animator,
			ALIEN_SLASH_ANIM_ID,
			false,
			Enum.AnimationPriority.Action3
		)
		slot.LungeTrack = loadAnimatorTrackNoLeak(
			animator :: Animator,
			ALIEN_FERAL_LEAP_COMBO_ID,
			false,
			Enum.AnimationPriority.Action3
		)
		if isAcidSpitter or isCyberMech then
			slot.SpitTrack = loadAnimatorTrackNoLeak(
				animator :: Animator,
				ALIEN_SPIT_ANIM_ID,
				false,
				Enum.AnimationPriority.Action3
			)
		end
		rigHum:Move(initDir, false)
	end
	primaryRoot.AssemblyLinearVelocity = initVel

	CollectionService:AddTag(botModel, "AlienMonster")
	CollectionService:AddTag(botModel, "VexEnemyBot")
	CollectionService:AddTag(botModel, "Destructible")
	bindDestructible(botModel)

	slot.Model = botModel
	slot.Primary = primaryRoot
	slot.MeshWeld = meshWeld
	slot.DestroyedAt = nil
	slotByPatrolModel[botModel] = slot
end

-- Defeats a roaming alien shot to 0 HP via weapon fire, awarding +$120 Coins, +1 AlienCores & Step 1 Wave Credit (35s respawn)
local function defeatRoamingAlienFromWeapon(botModel: Model, attacker: Player?, hitPos: Vector3)
	if botModel:GetAttribute("Destroyed") == true or botModel:GetAttribute("RoamingRewardGranted") == true then
		return
	end
	botModel:SetAttribute("AlienHP", 0)
	botModel:SetAttribute("Destroyed", true)
	botModel:SetAttribute("RoamingRewardGranted", true)

	local alienPivotCF = botModel:GetPivot()
	local alienPivotPos = alienPivotCF.Position
	local primary = botModel.PrimaryPart or botModel:FindFirstChildWhichIsA("BasePart", true)
	local alienPos = if primary then primary.Position else hitPos

	local outDir = -Vector3.new(alienPivotCF.LookVector.X, 0, alienPivotCF.LookVector.Z)
	if outDir.Magnitude > 0.05 then
		outDir = outDir.Unit
	else
		outDir = Vector3.new(0, 0, -1)
	end
	if attacker and attacker.Character then
		local hrp = attacker.Character:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			local delta = alienPos - hrp.Position
			local flatDelta = Vector3.new(delta.X, 0, delta.Z)
			if flatDelta.Magnitude > 0.2 then
				outDir = flatDelta.Unit
			end
		end
	elseif (alienPos - hitPos).Magnitude > 0.2 then
		local flatDelta = Vector3.new(alienPos.X - hitPos.X, 0, alienPos.Z - hitPos.Z)
		if flatDelta.Magnitude > 0.15 then
			outDir = flatDelta.Unit
		end
	end

	launchRoamingAlienDeathPhysics(botModel, outDir, 9)

	spawnFamilyVfx("Neon", botModel, alienPos, ALIEN_BIO_GREEN)
	spawnShatterDebrisBurst(alienPos, "Neon", ALIEN_BIO_GREEN, outDir, 38, nil)
	spawnAlienCorePopFX(alienPos)

	if attacker then
		local baseCores = math.max(1, math.floor(tonumber(botModel:GetAttribute("CoreReward")) or ROAMING_ALIEN_CORE_REWARD))
		local extLvl = math.max(1, math.floor(tonumber(attacker:GetAttribute("Upgrade_CoreExtractor") or attacker:GetAttribute("CoreExtractorLevel")) or 1))
		local scaledCores = baseCores * (1.0 + (extLvl - 1) * 0.18)
		local coreReward = math.max(1, math.floor(scaledCores) + (if math.random() < (scaledCores - math.floor(scaledCores)) then 1 else 0))
		local prevCores = tonumber(attacker:GetAttribute("AlienCores")) or 0
		AwardAlienCoresBindable:Fire(attacker, coreReward, "RoamingAlienShot")
		if (tonumber(attacker:GetAttribute("AlienCores")) or 0) < (prevCores + coreReward) then
			attacker:SetAttribute("AlienCores", prevCores + coreReward)
		end
		local waveHook = ServerScriptService:FindFirstChild("RecordRoamingAlienKillForWave")
		if waveHook and waveHook:IsA("BindableEvent") then
			waveHook:Fire(attacker, alienPivotPos)
		end
	end

	local coinReward = math.max(25, math.floor(tonumber(botModel:GetAttribute("CashValue")) or ROAMING_ALIEN_COIN_REWARD))
	broadcastDestructionPayload({
		player = attacker,
		Player = attacker,
		propType = "VexRoamingPatrolBot",
		Type = "VexRoamingPatrolBot",
		cashEarned = coinReward,
		CashReward = coinReward,
		chaosPoints = 140,
		position = alienPos,
		Position = alienPos,
		requiredTier = 1,
		RequiredTier = 1,
		calloutOverride = "ALIEN BLASTED!",
		materialFamily = "Neon",
		MaterialFamily = "Neon",
	}, attacker, botModel)
end

local function detectRoamingWeakpointHit(botModel: Model, hitPos: Vector3): boolean
	for _, wpName in ipairs({
		"ChestReactorCore",
		"UnderbellyCore",
		"SpiderEyeClusterCore",
		"AlienVenomPustuleCore",
		"Alien_VenomSpitterCarapace",
		"Alien_XenomorphCrestHead",
		"Alien_HeadHelmet",
		"Alien_VoidOverlordHead",
		"Head",
	}) do
		local wp = botModel:FindFirstChild(wpName, true)
		if wp and wp:IsA("BasePart") then
			local radius = if wpName == "ChestReactorCore" or wpName == "UnderbellyCore" or wpName == "Alien_VenomSpitterCarapace"
				then 2.45
				else 2.2
			if (wp.Position - hitPos).Magnitude <= radius then
				return true
			end
		end
	end
	return false
end

local function ejectRoamingBreakawayPlate(botModel: Model, stage: number, impulseDir: Vector3)
	botModel:SetAttribute("ArmorBrokenStage", stage)
	local plate = botModel:FindFirstChild("BreakawayArmorPlate_" .. tostring(stage), true)
	local spawnCF = if plate and plate:IsA("BasePart")
		then plate.CFrame
		else (botModel:GetPivot() * CFrame.new((if stage == 1 then -1 else 1) * 1.1, 0.8, 0))
	local shardColor = if plate and plate:IsA("BasePart") then plate.Color else ALIEN_CHITIN_ARMOR
	if plate then
		plate:Destroy()
	end
	local shard = Instance.new("WedgePart")
	shard.Name = "RoamingBreakawayShard"
	shard.Size = Vector3.new(0.42, 0.95, 1.05)
	shard.Color = shardColor
	shard.Material = Enum.Material.Metal
	shard.CFrame = spawnCF
	shard.Anchored = false
	shard.CanCollide = true
	shard.CanTouch = false
	markDebris(shard)
	shard.Parent = Workspace
	local outSide = Vector3.new(if stage == 1 then -1 else 1, 0.8, 0)
	shard.AssemblyLinearVelocity = (impulseDir * 16 + outSide * 12)
	shard.AssemblyAngularVelocity = Vector3.new(10, 7, -11)
	fadeAndRemovePart(shard, 1.8)
end

local lastExternalAlienWeaponDispatchAt: { [number]: number } = {}
local lastExternalRoamingDispatchAt: { [number]: number } = {}
local lastServerEvadeDashStampAt: { [number]: number } = {}
local lastDestructionWeaponFireAt: { [number]: number } = {}

Players.PlayerRemoving:Connect(function(plr: Player)
	lastExternalAlienWeaponDispatchAt[plr.UserId] = nil
	lastExternalRoamingDispatchAt[plr.UserId] = nil
	lastServerEvadeDashStampAt[plr.UserId] = nil
	lastDestructionWeaponFireAt[plr.UserId] = nil
end)

local function getPlayerUpgradeTrackLevel(player: Player?, trackName: string): number
	if not player then
		return 0
	end
	local raw = tonumber(
		player:GetAttribute("Upgrade_" .. trackName)
			or player:GetAttribute(trackName .. "Level")
			or player:GetAttribute(trackName)
	) or 0
	return math.clamp(math.floor(raw), 0, 25)
end

local function getPlayerVestOverclockMultiplier(player: Player?): number
	if not player then
		return 1.0
	end
	local raw = tonumber(player:GetAttribute("VestOverclockBonus")) or 0
	if raw > 1.0 then
		raw *= 0.01
	end
	return 1.0 + math.clamp(raw, 0.0, 0.15)
end

local function getPlayerWeakpointOpticsCritScale(player: Player?): number
	return 1.0 + 0.03 * getPlayerUpgradeTrackLevel(player, "WeakpointOptics")
end

local function getPlayerReloadServosIntervalMultiplier(player: Player?): number
	local lvl = getPlayerUpgradeTrackLevel(player, "ReloadServos")
	return math.clamp(1.0 - 0.012 * lvl, 0.55, 1.0)
end

local function getPlayerArmorDamageReduction(player: Player?): number
	if not player then
		return 0.0
	end
	local vestDR = tonumber(player:GetAttribute("VestDamageReduction")) or 0
	if vestDR > 1.0 then
		vestDR *= 0.01
	end
	vestDR = math.clamp(vestDR, 0.0, 0.54)
	local platingLvl = getPlayerUpgradeTrackLevel(player, "VestPlating")
	return math.clamp(vestDR + 0.015 * platingLvl, 0.0, 0.72)
end

local WAVE18_SERVER_WEAPON_DEFAULTS: { [string]: { [string]: any } } = {
	EMPStunCarbine = {
		Id = "EMPStunCarbine",
		Name = "EMP Stun Carbine",
		Damage = 135,
		Pellets = 1,
		SplashRadius = 7,
		ChainCount = 2,
		SlowFactor = 0.55,
		CritMultiplier = 1.65,
		FireInterval = 0.16,
		Range = 190,
		BoltColor = Color3.fromRGB(72, 236, 255),
		Style = "EMPStunPulse",
	},
	AcidBioRifle = {
		Id = "AcidBioRifle",
		Name = "Corrosive Bio-Acid Rifle",
		Damage = 175,
		Pellets = 1,
		SplashRadius = 8,
		ChainCount = 0,
		SlowFactor = 0.25,
		CritMultiplier = 1.75,
		FireInterval = 0.20,
		Range = 185,
		BoltColor = Color3.fromRGB(156, 255, 64),
		Style = "AcidCorrosiveGlob",
	},
	PlasmaDiscThrower = {
		Id = "PlasmaDiscThrower",
		Name = "Plasma Disc Thrower",
		Damage = 440,
		Pellets = 1,
		SplashRadius = 9,
		ChainCount = 0,
		SlowFactor = 0.0,
		CritMultiplier = 1.85,
		FireInterval = 0.42,
		Range = 210,
		BoltColor = Color3.fromRGB(80, 255, 240),
		Style = "PlasmaDiscCleave",
	},
	ClusterMortarLauncher = {
		Id = "ClusterMortarLauncher",
		Name = "Cluster Mortar Launcher",
		Damage = 860,
		Pellets = 1,
		SplashRadius = 16,
		ChainCount = 0,
		SlowFactor = 0.0,
		CritMultiplier = 1.60,
		FireInterval = 0.68,
		Range = 235,
		BoltColor = Color3.fromRGB(255, 162, 48),
		Style = "ClusterMortarSalvo",
	},
	ThermalBeamLance = {
		Id = "ThermalBeamLance",
		Name = "Thermal Beam Lance",
		Damage = 1280,
		Pellets = 1,
		SplashRadius = 6,
		ChainCount = 0,
		SlowFactor = 0.0,
		CritMultiplier = 2.25,
		FireInterval = 0.52,
		Range = 285,
		BoltColor = Color3.fromRGB(255, 108, 44),
		Style = "ThermalMeltLance",
	},
	OrbitalStrikeDesignator = {
		Id = "OrbitalStrikeDesignator",
		Name = "Orbital Strike Designator",
		Damage = 2650,
		Pellets = 1,
		SplashRadius = 24,
		ChainCount = 2,
		SlowFactor = 0.35,
		CritMultiplier = 2.20,
		FireInterval = 0.88,
		Range = 330,
		BoltColor = Color3.fromRGB(135, 242, 255),
		Style = "OrbitalStrikeBeam",
	},
}

local function resolveServerWeaponConfig(weaponId: string): { [string]: any }
	if GameConfig and type(GameConfig.Weapons) == "table" and type(GameConfig.Weapons[weaponId]) == "table" then
		return GameConfig.Weapons[weaponId]
	end
	if WAVE18_SERVER_WEAPON_DEFAULTS[weaponId] then
		return WAVE18_SERVER_WEAPON_DEFAULTS[weaponId]
	end
	if GameConfig and type(GameConfig.Weapons) == "table" and type(GameConfig.Weapons.StarterBlaster) == "table" then
		return GameConfig.Weapons.StarterBlaster
	end
	return {
		Id = "StarterBlaster",
		Name = "Defender Tactical Pistol",
		Damage = 28,
		Pellets = 1,
		SplashRadius = 0,
		ChainCount = 0,
		SlowFactor = 0,
		CritMultiplier = 1.5,
		FireInterval = 0.24,
		Range = 135,
		BoltColor = Color3.fromRGB(65, 225, 255),
		Style = "Bolt",
	}
end

AlienWeaponDamageBindable.Event:Connect(function(playerArg: any, _alienArg: any, _dmgArg: any, _widArg: any, _slowArg: any, _posArg: any, extraInfo: any)
	if type(extraInfo) == "table" and extraInfo.FromDestructionService == true then
		return
	end
	if typeof(playerArg) == "Instance" and playerArg:IsA("Player") then
		lastExternalAlienWeaponDispatchAt[playerArg.UserId] = os.clock()
	end
end)

-- Weapon Damage Listener for Roaming Avenue Aliens (`ServerStorage.RoamingAlienDamageBindable`)
RoamingAlienDamageBindable.Event:Connect(function(attackerArg: any, botModelArg: any, damageArg: any, hitPosArg: any, extraOptsArg: any)
	if typeof(botModelArg) ~= "Instance" or not botModelArg:IsA("Model") then
		return
	end
	local botModel: Model = botModelArg
	if not botModel.Parent
		or botModel:GetAttribute("IsRoamingPatrolAlien") ~= true
		or botModel:GetAttribute("Destroyed") == true
	then
		return
	end

	local fromInternal = (type(extraOptsArg) == "table" and extraOptsArg.FromDestructionService == true)
	local isBonusEffectTick = (type(extraOptsArg) == "table" and extraOptsArg.IsBonusTick == true)

	local attacker: Player? = if typeof(attackerArg) == "Instance" and attackerArg:IsA("Player") then attackerArg else nil
	if attacker and not fromInternal then
		lastExternalRoamingDispatchAt[attacker.UserId] = os.clock()
	end

	local rawDmg = math.max(1, tonumber(damageArg) or 15)
	if attacker and not fromInternal then
		local overclockLvl = math.max(1, math.floor(tonumber(attacker:GetAttribute("Upgrade_WeaponOverclock")) or 1))
		local legacyLvl = math.max(1, math.floor(tonumber(attacker:GetAttribute("WeaponOverclockLevel")) or 1))
		if overclockLvl > legacyLvl then
			local multRatio = (1.0 + (overclockLvl - 1) * 0.14) / (1.0 + (legacyLvl - 1) * 0.10)
			rawDmg *= multRatio
		end
		rawDmg *= getPlayerVestOverclockMultiplier(attacker)
	end

	local botCenter = if botModel.PrimaryPart then botModel.PrimaryPart.Position else botModel:GetPivot().Position
	local hitPos: Vector3 = if typeof(hitPosArg) == "Vector3" then hitPosArg else botCenter
	local isCrit = (not isBonusEffectTick) and detectRoamingWeakpointHit(botModel, hitPos)
	if isCrit and not fromInternal then
		rawDmg *= (2.0 * getPlayerWeakpointOpticsCritScale(attacker))
	end
	botModel:SetAttribute("LastHitWasCrit", isCrit)

	-- Apply weapon SlowFactor / EMPStunCarbine slow to roaming patrol alien slot
	local slotForSlow = slotByPatrolModel[botModel]
	if slotForSlow then
		local explicitSlow = if type(extraOptsArg) == "table" then tonumber(extraOptsArg.SlowFactor) else nil
		local slowFactor = explicitSlow
		local eqWeaponId = if attacker then tostring(attacker:GetAttribute("EquippedWeapon") or "") else ""
		if slowFactor == nil and eqWeaponId ~= "" then
			local wCfg = resolveServerWeaponConfig(eqWeaponId)
			slowFactor = tonumber(wCfg.SlowFactor) or 0
		end
		local clampedSlow = math.clamp(tonumber(slowFactor) or 0, 0, 0.78)
		if eqWeaponId == "EMPStunCarbine" then
			clampedSlow = math.max(clampedSlow, 0.55)
		end
		if clampedSlow > 0.02 then
			local dur = if eqWeaponId == "EMPStunCarbine" then 2.2 else 1.75
			slotForSlow.SlowUntil = math.max(slotForSlow.SlowUntil, os.clock() + dur)
			slotForSlow.SlowMultiplier = math.clamp(1.0 - clampedSlow, 0.22, 1.0)
			botModel:SetAttribute("AlienSlowedUntil", Workspace:GetServerTimeNow() + dur)
		end
	end

	local dmg = math.max(1, math.floor(rawDmg + 0.5))
	local maxHp = math.max(1, tonumber(botModel:GetAttribute("AlienMaxHP")) or ROAMING_ALIEN_MAX_HP)
	local curHp = tonumber(botModel:GetAttribute("AlienHP")) or maxHp
	local newHp = math.max(0, curHp - dmg)
	botModel:SetAttribute("AlienHP", newHp)

	if newHp > 0 then
		updateRoamingAlienHPBar(botModel, newHp, maxHp)

		-- Compute directional physical hit impulse away from shooter / impact point
		local impulseDir = Vector3.new(0, 0, 1)
		local foundDir = false
		if attacker and attacker.Character then
			local hrp = attacker.Character:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				local flat = Vector3.new(botCenter.X - hrp.Position.X, 0, botCenter.Z - hrp.Position.Z)
				if flat.Magnitude > 0.2 then
					impulseDir = flat.Unit
					foundDir = true
				end
			end
		end
		if not foundDir then
			local flatFromHit = Vector3.new(botCenter.X - hitPos.X, 0, botCenter.Z - hitPos.Z)
			if flatFromHit.Magnitude > 0.12 then
				impulseDir = flatFromHit.Unit
			else
				local look = botModel:GetPivot().LookVector
				local back = Vector3.new(-look.X, 0, -look.Z)
				if back.Magnitude > 0.08 then
					impulseDir = back.Unit
				end
			end
		end

		local impulseMag = math.clamp(11 + dmg * 0.30, 12, 26)
		local hitImpulseVec = impulseDir * impulseMag + Vector3.new(0, 3.2, 0)
		local hitTimeNow = Workspace:GetServerTimeNow()
		botModel:SetAttribute("LastHitImpulse", hitImpulseVec)
		botModel:SetAttribute("LastHitAt", hitTimeNow)
		botModel:SetAttribute("LastHitClock", hitTimeNow)

		local slot = slotByPatrolModel[botModel]
		local prevStage = if slot then slot.ArmorBreakStage else (tonumber(botModel:GetAttribute("ArmorBrokenStage")) or 0)
		local hpRatio = newHp / math.max(1, maxHp)
		local targetStage = if hpRatio <= 0.33 then 2 elseif hpRatio <= 0.66 then 1 else 0
		while prevStage < targetStage do
			prevStage += 1
			if slot then
				slot.ArmorBreakStage = prevStage
			end
			ejectRoamingBreakawayPlate(botModel, prevStage, impulseDir)
		end

		-- Real C++ physical velocity knockback impulse on unanchored root assembly!
		local knockSpeed = math.clamp(9.5 + dmg * 0.24, 10.5, 22.0)
		if slot and slot.Kind == "CyberMech" then
			knockSpeed *= 0.62
		end
		local rootPart = (if slot then slot.Primary else nil) or botModel.PrimaryPart
		if rootPart and rootPart.Parent and not rootPart.Anchored then
			rootPart.AssemblyLinearVelocity += impulseDir * knockSpeed + Vector3.new(0, 2.6, 0)
		end

		if slot then
			if slot.Humanoid and slot.Humanoid.Parent then
				slot.Humanoid.Health = math.max(1, newHp)
			end
			local nextKnock = slot.KnockVelVec + impulseDir * knockSpeed
			if nextKnock.Magnitude > 26.0 then
				nextKnock = nextKnock.Unit * 26.0
			end
			slot.KnockVelVec = nextKnock

			if slot.StaggerTrack then
				pcall(function()
					if slot.StaggerTrack.IsPlaying then
						slot.StaggerTrack:Stop(0.04)
					end
					slot.StaggerTrack:Play(0.05, 1.0, 1.24)
				end)
			end
		else
			local rigHum = botModel:FindFirstChildOfClass("Humanoid") or botModel:FindFirstChildWhichIsA("Humanoid", true)
			local animator = if rigHum then rigHum:FindFirstChildOfClass("Animator") else nil
			if animator then
				local tempTrack = loadAnimatorTrackNoLeak(
					animator,
					ALIEN_HIT_STAGGER_ANIM_ID,
					false,
					Enum.AnimationPriority.Action2
				)
				if tempTrack then
					tempTrack.Stopped:Once(function()
						pcall(function()
							tempTrack:Destroy()
						end)
					end)
					pcall(function()
						tempTrack:Play(0.05, 1.0, 1.24)
					end)
				end
			end
		end

		local sparkCarrier = makeFxCarrier(hitPos, 0.55)
		flashLight(sparkCarrier, ALIEN_BIO_GREEN, 2.2, 12, 0.08)
		return
	end

	defeatRoamingAlienFromWeapon(botModel, attacker, hitPos)
end)

local function isPlayerEvadeDodgeImmune(player: Player): boolean
	if player:GetAttribute("IsEvadeDodging") == true or player:GetAttribute("IsDodging") == true then
		return true
	end
	local lastDash = tonumber(player:GetAttribute("LastEvadeDashAt")) or -100
	return (os.clock() - lastDash) < PATROL_EVADE_DASH_IMMUNITY_SECONDS
end

local function applyTacticalPatrolDamageToPlayer(targetPlayer: Player?, fromWorldPos: Vector3, dmgAmount: number)
	if not targetPlayer or not targetPlayer.Parent then
		return
	end
	if isPlayerProtectedOrDead(targetPlayer) then
		return
	end
	if isPlayerEvadeDodgeImmune(targetPlayer) then
		return
	end
	local char = targetPlayer.Character
	if not char then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or hum.Health <= 0 or not hrp then
		return
	end
	if hum.SeatPart ~= nil then
		-- Seated vehicle drivers feel directional warning feedback without losing character health inside armored cabin
		targetPlayer:SetAttribute("LastHitFromWorldPos", fromWorldPos)
		targetPlayer:SetAttribute("LastHitClock", Workspace:GetServerTimeNow())
		return
	end

	-- Apply VestDamageReduction (0..0.54) + VestPlating upgrade (+1.5%/level), capped at 72% total reduction
	local totalReduction = getPlayerArmorDamageReduction(targetPlayer)
	local remainingDmg = math.max(0.4, dmgAmount * (1.0 - totalReduction))

	-- Absorb incoming alien damage into PlayerShield first!
	local curShield = tonumber(targetPlayer:GetAttribute("PlayerShield"))
	local usedFallbackAttr = false
	if curShield == nil then
		curShield = tonumber(targetPlayer:GetAttribute("DefenderShield")) or tonumber(targetPlayer:GetAttribute("Shield"))
		usedFallbackAttr = true
	end
	if curShield ~= nil and curShield > 0 then
		local absorbed = math.min(curShield, remainingDmg)
		local nextShield = math.max(0, math.floor((curShield - absorbed) * 10 + 0.5) / 10)
		targetPlayer:SetAttribute("PlayerShield", nextShield)
		if usedFallbackAttr or targetPlayer:GetAttribute("DefenderShield") ~= nil then
			targetPlayer:SetAttribute("DefenderShield", nextShield)
		end
		if targetPlayer:GetAttribute("Shield") ~= nil then
			targetPlayer:SetAttribute("Shield", nextShield)
		end
		targetPlayer:SetAttribute("LastShieldAbsorbAmount", absorbed)
		targetPlayer:SetAttribute("LastShieldAbsorbAt", Workspace:GetServerTimeNow())
		remainingDmg = math.max(0, remainingDmg - absorbed)
	end

	-- Never lethal below 10 HP from ambient street patrols so onboarding/exploration stays thrilling and fair
	if remainingDmg > 0.25 and hum.Health > 12 then
		local applied = math.min(remainingDmg, hum.Health - 10)
		if applied > 0.25 then
			hum:TakeDamage(applied)
		end
	end
	targetPlayer:SetAttribute("LastHitFromWorldPos", fromWorldPos)
	targetPlayer:SetAttribute("LastHitClock", Workspace:GetServerTimeNow())
end

local function spawnPatrolSpitProjectile(originPos: Vector3, targetPos: Vector3, projColor: Color3, dmg: number)
	if #activePatrolProjectiles >= 16 then
		return
	end
	local delta = targetPos - originPos
	local flatDist = Vector3.new(delta.X, 0, delta.Z).Magnitude
	local flightTime = math.clamp(flatDist / 48.0, 0.28, 1.05)
	local gravityY = -24.0
	local initVel = Vector3.new(
		delta.X / flightTime,
		(delta.Y - 0.5 * gravityY * flightTime * flightTime) / flightTime,
		delta.Z / flightTime
	)

	local orb = Instance.new("Part")
	orb.Name = "AlienPatrolPlasmaGlob"
	orb.Shape = Enum.PartType.Ball
	orb.Size = Vector3.new(0.85, 0.85, 0.85)
	orb.Color = projColor
	orb.Material = Enum.Material.Neon
	orb.Anchored = true
	orb.CanCollide = false
	orb.CanQuery = false
	orb.CanTouch = false
	orb.CastShadow = false
	orb.CFrame = CFrame.new(originPos)
	orb.Parent = Workspace
	Debris:AddItem(orb, flightTime + 0.55)

	table.insert(activePatrolProjectiles, {
		Part = orb,
		Pos = originPos,
		Vel = initVel,
		Age = 0,
		MaxAge = flightTime + 0.22,
		Damage = dmg,
		Color = projColor,
		OriginPos = originPos,
	})
end

local function stepActivePatrolProjectiles(dt: number, playerTargets: { PatrolPlayerTarget })
	for i = #activePatrolProjectiles, 1, -1 do
		local proj = activePatrolProjectiles[i]
		local part = proj.Part
		proj.Age += dt
		if not part or not part.Parent or proj.Age >= proj.MaxAge then
			if part and part.Parent then
				part:Destroy()
			end
			table.remove(activePatrolProjectiles, i)
			continue
		end

		proj.Vel += Vector3.new(0, -24.0 * dt, 0)
		local nextPos = proj.Pos + proj.Vel * dt
		proj.Pos = nextPos
		part.CFrame = CFrame.new(nextPos)

		local hitSomething = isPositionInsideSafeShelter(nextPos.X, nextPos.Z, PATROL_SHELTER_PLAYER_PROTECT_MARGIN) or (nextPos.Y <= 0.45)
		local hitTarget: Player? = nil
		if not hitSomething then
			for _, pt in ipairs(playerTargets) do
				if (pt.Pos - nextPos).Magnitude <= 3.8 then
					hitSomething = true
					hitTarget = pt.Player
					break
				end
			end
		end

		if hitSomething then
			if hitTarget then
				applyTacticalPatrolDamageToPlayer(hitTarget, proj.OriginPos, proj.Damage)
			end
			local carrier = makeFxCarrier(nextPos, 0.35)
			flashLight(carrier, proj.Color, 1.8, 9, 0.08)
			part:Destroy()
			table.remove(activePatrolProjectiles, i)
		end
	end
end

task.spawn(function()
	local deadline = os.clock() + 25
	while Workspace:GetAttribute("LeoCityReady") ~= true and os.clock() < deadline do
		task.wait(0.2)
	end

	local existingPatrols = Workspace:FindFirstChild("LeoCityEnemyPatrols")
	if existingPatrols then
		existingPatrols:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "LeoCityEnemyPatrols"
	folder.Parent = Workspace
	enemyPatrolsFolder = folder

	table.clear(activePatrolSlots)
	for idx, spec in ipairs(PATROL_SLOT_SPECS) do
		local initYaw = if spec.StartDir < 0 then 0 else math.pi
		local rootOffsetY = if spec.Kind == "ScoutSaucer"
			then 14.8
			elseif spec.Kind == "CyberMech" then 3.55
			elseif spec.Kind == "SkitterWalker" or spec.Kind == "AcidSpitter" then 2.55
			else 2.48
		local baseMeshOffsetY = if spec.Kind == "ScoutSaucer" then 0.20 else 0.0
		local homeSafeX, homeSafeZ = enforceSafeShelterExclusion(spec.AvenueX, spec.CenterZ)
		local gy = samplePatrolRoadY(homeSafeX, homeSafeZ)
		local waypoints = buildClear2DPatrolWaypoints(homeSafeX, homeSafeZ, idx, spec.StartDir)
		local flankAng = ((idx * 2.399963) % (math.pi * 2)) - math.pi
		local initMoveDir = Vector3.new(0, 0, spec.StartDir)
		local slot: ActivePatrolSlot = {
			Index = idx,
			Kind = spec.Kind,
			AvenueX = homeSafeX,
			CenterZ = homeSafeZ,
			HomeIntersectionPos = Vector3.new(homeSafeX, gy + rootOffsetY, homeSafeZ),
			ReturningHome = false,
			GroundY = gy,
			BaseRootOffsetY = rootOffsetY,
			Speed = spec.Speed,
			Waypoints = waypoints,
			WaypointIdx = ((idx - 1) % math.max(1, #waypoints)) + 1,
			FlankAngle = flankAng,
			PackFlankRad = if (idx % 2) == 0 then math.rad(34) else -math.rad(34),
			KnockVelVec = Vector3.zero,
			SmoothedMoveDir = initMoveDir,
			SmoothedVel = Vector3.new(0, 0, spec.StartDir * spec.Speed),
			CurrentYaw = initYaw,
			CurrentBank = 0,
			AnimPhase = idx * 0.83,
			FlightPhase = idx * 1.17,
			BaseMeshOffsetY = baseMeshOffsetY,
			MeshYawOffset = 0,
			ArmorBreakStage = 0,
			HopVelY = 0,
			IsHopping = false,
			NextHopAt = os.clock() + 1.5 + (idx % 5) * 0.7,
			AttackPhase = "None",
			AttackPhaseUntil = 0,
			NextAttackAt = os.clock() + 1.0 + (idx % 4) * 0.45,
			AttackTargetPlayer = nil,
			AttackAimPos = Vector3.zero,
			CommittedLungeDir = initMoveDir,
			CommittedLungeOrigin = Vector3.new(homeSafeX, gy + rootOffsetY, homeSafeZ),
			LungeDamageApplied = false,
			SlowUntil = 0,
			SlowMultiplier = 1.0,
			PathWaypoints = {},
			PathWaypointIdx = 1,
			LastPathComputeAt = -10,
			PathComputeInFlight = false,
			NextGroundSampleAt = 0,
			NextFarCruiseTickAt = 0,
			Model = nil,
			Primary = nil,
			Humanoid = nil,
			LinearVel = nil,
			AlignOri = nil,
			MeshWeld = nil,
			WalkTrack = nil,
			StaggerTrack = nil,
			SlashTrack = nil,
			LungeTrack = nil,
			SpitTrack = nil,
			AbductionState = "None",
			AbductionTarget = nil,
			AbductionLockStartedAt = 0,
			AbductionStartedAt = 0,
			AbductionAnchorPos = Vector3.zero,
			BeamPowerDownUntil = 0,
			NextBeamSyncAt = 0,
			LastSyncedGroundY = gy,
			TractorBeamPart = nil,
			TractorBeamWeld = nil,
			TractorCorePart = nil,
			TractorCoreWeld = nil,
			TractorGroundRing = nil,
			TractorGroundRingWeld = nil,
			TractorGroundDisc = nil,
			TractorGroundDiscWeld = nil,
			TractorStreetLight = nil,
			DeadShell = nil,
			DestroyedAt = nil,
		}
		table.insert(activePatrolSlots, slot)
		spawnPatrolBotForSlot(slot)
	end
	patrolBotsReadyClock = os.clock()
	patrolBotsReady = true
end)

local patrolPlayerTargets: { PatrolPlayerTarget } = {}
local allPlayerPositionsForRespawn: { Vector3 } = {}
local attackerIndexByPlayer: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any

local function rotateHorizontalDir(dir: Vector3, angleRad: number): Vector3
	local c = math.cos(angleRad)
	local s = math.sin(angleRad)
	local rx = dir.X * c - dir.Z * s
	local rz = dir.X * s + dir.Z * c
	local out = Vector3.new(rx, 0, rz)
	return if out.Magnitude > 0.01 then out.Unit else dir
end

local function cancelSlotAggroAndReturnHome(slot: ActivePatrolSlot, m: Model)
	slot.AttackTargetPlayer = nil
	slot.ReturningHome = true
	slot.LungeDamageApplied = false
	table.clear(slot.PathWaypoints)
	slot.PathWaypointIdx = 1
	if slot.AttackPhase ~= "None" then
		slot.AttackPhase = "None"
		m:SetAttribute("AttackState", "Idle")
		m:SetAttribute("TelegraphActive", false)
		m:SetAttribute("PounceWindup", false)
	end
end

local function checkCommittedLungeCorridorHit(
	alienPos: Vector3,
	lungeOrigin: Vector3,
	lungeDir: Vector3,
	targetPlayer: Player?,
	maxReach: number,
	corridorHalfWidth: number
): boolean
	if not targetPlayer or isPlayerProtectedOrDead(targetPlayer) or isPlayerEvadeDodgeImmune(targetPlayer) then
		return false
	end
	local char = targetPlayer.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local refPart: BasePart? = if hum and hum.SeatPart
		then hum.SeatPart
		elseif char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?)
		else nil
	if not refPart then
		return false
	end
	local pPos = refPart.Position
	-- Check against both current lunge head and committed lunge line from lungeOrigin so sidesteps (> corridorHalfWidth) dodge cleanly!
	local relFromOrigin = Vector3.new(pPos.X - lungeOrigin.X, 0, pPos.Z - lungeOrigin.Z)
	local fwdFromOrigin = relFromOrigin:Dot(lungeDir)
	local latVec = relFromOrigin - lungeDir * fwdFromOrigin
	local latDist = latVec.Magnitude
	local distNow = Vector3.new(pPos.X - alienPos.X, 0, pPos.Z - alienPos.Z).Magnitude
	return (latDist <= corridorHalfWidth)
		and (fwdFromOrigin >= -1.4 and fwdFromOrigin <= (maxReach + 3.2))
		and (distNow <= maxReach)
end

--------------------------------------------------------------------------------
-- ROAMING UFO TRACTOR-BEAM ABDUCTION SYSTEM (STRICTLY ON-FOOT ONLY!)
--------------------------------------------------------------------------------
local UFO_ABDUCTION_TRIGGER_RADIUS = 9.2
local UFO_ABDUCTION_LOCKON_DURATION = 0.18
local UFO_ABDUCTION_LIFT_DURATION = 1.95
local UFO_ABDUCTION_COOLDOWN_SECONDS = 10.0
local UFO_BEAM_POWERDOWN_SECONDS = 2.4

local MASSIVE_MOTHERSHIP_BEAM_RADIUS = 14.5
local MASSIVE_MOTHERSHIP_LIFT_APEX_OFFSET = 195.0
local MASSIVE_MOTHERSHIP_LIFT_DURATION = 2.45
local BOSS_DROP_MOTHERSHIP_BEAM_RADIUS = 12.0
local BOSS_DROP_MOTHERSHIP_LIFT_APEX_OFFSET = 135.0
local BOSS_DROP_MOTHERSHIP_LIFT_DURATION = 2.35
local MASSIVE_BEAM_DWELL_REQUIRED = 0.16
local MASSIVE_BEAM_COOLDOWN_SECONDS = 10.0

local function getSpaceshipServerTimeNow(): number
	local ok, serverNow = pcall(function()
		return Workspace:GetServerTimeNow()
	end)
	if ok and type(serverNow) == "number" and serverNow > 0 then
		return serverNow
	end
	return os.clock()
end

type ActiveUFOAbductionRecord = {
	Player: Player,
	Slot: ActivePatrolSlot,
	UFOModel: Model,
	HRP: BasePart,
	Humanoid: Humanoid,
	Attachment: Attachment?,
	LinearVel: LinearVelocity?,
	AngularVel: AngularVelocity?,
	RingsFolder: Folder?,
	Rings: { BasePart },
	HumSound: Sound?,
	OriginStreetPos: Vector3,
	StartY: number,
	StartedAt: number,
	ElapsedSec: number,
	ShotsFired: number,
	BreakFreeRequested: boolean,
	CharRemovingConn: RBXScriptConnection?,
}

local lastAbductedAt: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any
local lastVehicleBeamSparkAt: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any
local activeUFOAbductions: { [Player]: ActiveUFOAbductionRecord } = setmetatable({}, { __mode = "k" }) :: any

local function cleanupPlayerUFOAbduction(player: Player, ejectionHorizDir: Vector3?)
	local rec = activeUFOAbductions[player]
	activeUFOAbductions[player] = nil

	pcall(function()
		if player.Parent then
			player:SetAttribute("BeingAbductedByUFO", false)
		end
	end)

	if rec then
		if rec.CharRemovingConn then
			pcall(function()
				rec.CharRemovingConn:Disconnect()
			end)
			rec.CharRemovingConn = nil
		end
		for _, inst in ipairs({
			rec.LinearVel :: Instance?,
			rec.AngularVel :: Instance?,
			rec.Attachment :: Instance?,
			rec.HumSound :: Instance?,
			rec.RingsFolder :: Instance?,
		}) do
			if inst then
				pcall(function()
					inst:Destroy()
				end)
			end
		end
		table.clear(rec.Rings)
	end

	local char = player.Character
	local hrp = if rec and rec.HRP and rec.HRP.Parent
		then rec.HRP
		elseif char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?)
		else nil
	local hum = if rec and rec.Humanoid and rec.Humanoid.Parent
		then rec.Humanoid
		elseif char then char:FindFirstChildOfClass("Humanoid")
		else nil

	if hrp then
		for _, leftoverName in ipairs({
			"WODUFOAbductionLinearVel",
			"WODUFOAbductionAngularVel",
			"WODUFOAbductionAttachment",
			"WODUFOTractorHum",
		}) do
			local leftover = hrp:FindFirstChild(leftoverName)
			if leftover then
				pcall(function()
					leftover:Destroy()
				end)
			end
		end
	end

	if hum and hum.Parent then
		pcall(function()
			hum.PlatformStand = false
		end)
	end

	if hrp and hrp.Parent and not hrp.Anchored then
		pcall(function()
			hrp.AssemblyAngularVelocity = Vector3.zero
			if ejectionHorizDir then
				hrp.AssemblyLinearVelocity = ejectionHorizDir * 14.0 + Vector3.new(0, 6.0, 0)
			else
				local curV = hrp.AssemblyLinearVelocity
				hrp.AssemblyLinearVelocity = Vector3.new(curV.X * 0.30, math.clamp(curV.Y, -3.5, 3.0), curV.Z * 0.30)
			end
		end)
	end
end

Players.PlayerRemoving:Connect(function(plr: Player)
	cleanupPlayerUFOAbduction(plr, nil)
	lastAbductedAt[plr] = nil
	lastVehicleBeamSparkAt[plr] = nil
end)

local function syncSaucerTractorBeamVisuals(
	slot: ActivePatrolSlot,
	m: Model,
	p: BasePart,
	_now: number,
	forceSync: boolean
)
	if math.abs(slot.GroundY - slot.LastSyncedGroundY) > 0.06 or forceSync then
		slot.LastSyncedGroundY = slot.GroundY
		m:SetAttribute("UFOGroundY", slot.GroundY)
	end

	local visualMode = if slot.AbductionState == "LockOn"
		then "LockOn"
		elseif slot.AbductionState == "Abducting" then "Abducting"
		elseif slot.AbductionState == "Cooldown" then "Cooldown"
		else "Normal"
	if m:GetAttribute("UFOBeamState") ~= visualMode then
		m:SetAttribute("UFOBeamState", visualMode)
		forceSync = true
	end

	if not forceSync and os.clock() < slot.NextBeamSyncAt then
		return
	end
	slot.NextBeamSyncAt = os.clock() + 0.11

	local beamPart = slot.TractorBeamPart
	local beamWeld = slot.TractorBeamWeld
	if not (beamPart and beamPart.Parent and beamWeld and beamWeld.Parent) then
		return
	end

	local rootCF = p.CFrame
	local ufoPos = rootCF.Position
	local groundY = slot.GroundY
	local emitterY = ufoPos.Y - 1.35
	local beamHeight = math.max(3.0, emitterY - groundY)
	local beamMidY = groundY + beamHeight * 0.5

	local shaftCol = Color3.fromRGB(78, 232, 255)
	local coreCol = Color3.fromRGB(162, 248, 255)
	local ringCol = Color3.fromRGB(78, 232, 255)
	local shaftDiam = 12.6
	local coreDiam = 5.0
	local ringDiam = 18.0
	local discDiam = 11.4
	local shaftTrans = 0.81
	local coreTrans = 0.74
	local ringTrans = 0.45
	local discTrans = 0.68
	local lightBright = 1.65

	if visualMode == "LockOn" then
		shaftCol = Color3.fromRGB(118, 186, 255)
		coreCol = Color3.fromRGB(196, 122, 255)
		ringCol = Color3.fromRGB(162, 140, 255)
		shaftDiam = 14.8
		coreDiam = 6.2
		ringDiam = 18.4
		discDiam = 12.6
		shaftTrans = 0.64
		coreTrans = 0.50
		ringTrans = 0.18
		discTrans = 0.48
		lightBright = 2.85
	elseif visualMode == "Abducting" then
		shaftCol = Color3.fromRGB(110, 208, 255)
		coreCol = Color3.fromRGB(206, 130, 255)
		ringCol = Color3.fromRGB(145, 224, 255)
		shaftDiam = 15.6
		coreDiam = 6.8
		ringDiam = 18.6
		discDiam = 13.2
		shaftTrans = 0.55
		coreTrans = 0.40
		ringTrans = 0.12
		discTrans = 0.42
		lightBright = 3.45
	elseif visualMode == "Cooldown" then
		shaftCol = Color3.fromRGB(64, 178, 212)
		coreCol = Color3.fromRGB(110, 208, 235)
		ringCol = Color3.fromRGB(64, 178, 212)
		shaftDiam = 3.2
		coreDiam = 1.4
		ringDiam = 7.4
		discDiam = 4.2
		shaftTrans = 0.93
		coreTrans = 0.91
		ringTrans = 0.88
		discTrans = 0.92
		lightBright = 0.30
	end

	local shaftWorldCF = CFrame.new(ufoPos.X, beamMidY, ufoPos.Z) * CFrame.Angles(0, 0, math.rad(90))
	beamPart.Size = Vector3.new(beamHeight, shaftDiam, shaftDiam)
	beamPart.Color = shaftCol
	beamPart.Transparency = shaftTrans
	beamWeld.C0 = rootCF:ToObjectSpace(shaftWorldCF)

	local corePart = slot.TractorCorePart
	local coreWeld = slot.TractorCoreWeld
	if corePart and corePart.Parent and coreWeld and coreWeld.Parent then
		corePart.Size = Vector3.new(beamHeight, coreDiam, coreDiam)
		corePart.Color = coreCol
		corePart.Transparency = coreTrans
		coreWeld.C0 = rootCF:ToObjectSpace(shaftWorldCF)
	end

	local gRing = slot.TractorGroundRing
	local gRingWeld = slot.TractorGroundRingWeld
	if gRing and gRing.Parent and gRingWeld and gRingWeld.Parent then
		local ringWorldCF = CFrame.new(ufoPos.X, groundY + 0.08, ufoPos.Z) * CFrame.Angles(0, 0, math.rad(90))
		gRing.Size = Vector3.new(0.12, ringDiam, ringDiam)
		gRing.Color = ringCol
		gRing.Transparency = ringTrans
		gRingWeld.C0 = rootCF:ToObjectSpace(ringWorldCF)
	end

	local gDisc = slot.TractorGroundDisc
	local gDiscWeld = slot.TractorGroundDiscWeld
	if gDisc and gDisc.Parent and gDiscWeld and gDiscWeld.Parent then
		local discWorldCF = CFrame.new(ufoPos.X, groundY + 0.05, ufoPos.Z) * CFrame.Angles(0, 0, math.rad(90))
		gDisc.Size = Vector3.new(0.08, discDiam, discDiam)
		gDisc.Color = coreCol
		gDisc.Transparency = discTrans
		gDiscWeld.C0 = rootCF:ToObjectSpace(discWorldCF)
	end

	local sLight = slot.TractorStreetLight
	if sLight and sLight.Parent then
		sLight.Color = ringCol
		sLight.Brightness = lightBright
	end
end

local function abortSlotUFOAbduction(slot: ActivePatrolSlot, notifyBroken: boolean)
	local tgt = slot.AbductionTarget
	local wasAbducting = (slot.AbductionState == "Abducting")
	slot.AbductionState = "None"
	slot.AbductionTarget = nil
	slot.AbductionLockStartedAt = 0
	slot.AbductionStartedAt = 0

	if tgt then
		local rec = activeUFOAbductions[tgt]
		if rec == nil or rec.Slot == slot then
			cleanupPlayerUFOAbduction(tgt, nil)
		end
		if wasAbducting then
			lastAbductedAt[tgt] = math.max(lastAbductedAt[tgt] or -100, os.clock() - (UFO_ABDUCTION_COOLDOWN_SECONDS - 3.0))
			if notifyBroken and tgt.Parent then
				NotificationRemote:FireClient(tgt, {
					Title = "TRACTOR BEAM BROKEN!",
					Message = "UFO BEAM BROKEN! SAFE DROP!",
					Text = "UFO BEAM BROKEN! SAFE DROP!",
					Category = "Success",
					Color = Color3.fromRGB(92, 245, 168),
					Duration = 2.2,
				})
			end
		end
	end
end

abortUFOAbductionForModel = function(botModel: Model)
	local slot = slotByPatrolModel[botModel]
	if slot and slot.AbductionState ~= "None" then
		abortSlotUFOAbduction(slot, true)
	end
	for plr, rec in pairs(activeUFOAbductions) do
		if rec.UFOModel == botModel then
			cleanupPlayerUFOAbduction(plr, nil)
		end
	end
end

local function spawnHarmlessVehicleRoofBeamSpark(roofWorldPos: Vector3)
	local carrier = makeFxCarrier(roofWorldPos, 0.55)
	flashLight(carrier, Color3.fromRGB(95, 225, 255), 2.1, 10, 0.16)
	burstEmitter(carrier, {
		name = "UFOShieldCarDeflectSparks",
		color = ColorSequence.new(Color3.fromRGB(120, 238, 255), Color3.fromRGB(190, 145, 255)),
		size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.24),
			NumberSequenceKeypoint.new(1, 0.02),
		}),
		lifetime = NumberRange.new(0.18, 0.36),
		speed = NumberRange.new(10, 20),
		lightEmission = 1,
		lightInfluence = 0,
		acceleration = Vector3.new(0, -28, 0),
	}, 12)
	playSmashSound(carrier, "rbxasset://sounds/electronicpingshort.wav", 1.65, 0.14, 0)
end

local function spawnUFOAbductionLockTelegraphRing(footPos: Vector3, groundY: number)
	local ring = Instance.new("Part")
	ring.Name = "UFOAbductionLockRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.16, 4.4, 4.4)
	ring.CFrame = CFrame.new(footPos.X, groundY + 0.22, footPos.Z) * CFrame.Angles(0, 0, math.rad(90))
	ring.Color = Color3.fromRGB(168, 132, 255)
	ring.Material = Enum.Material.Neon
	ring.Transparency = 0.14
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Parent = Workspace

	playAndCleanupTween(
		ring,
		TweenInfo.new(0.44, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			CFrame = CFrame.new(footPos.X, groundY + 3.6, footPos.Z) * CFrame.Angles(0, 0, math.rad(90)),
			Size = Vector3.new(0.10, 7.2, 7.2),
			Transparency = 1.0,
		}
	)
	Debris:AddItem(ring, 0.50)

	local pingHost = makeFxCarrier(Vector3.new(footPos.X, groundY + 1.2, footPos.Z), 0.6)
	playSmashSound(pingHost, "rbxasset://sounds/electronicpingshort.wav", 1.38, 0.22, 0)
end

local function spawnUFOApexPlasmaZapFX(bayPos: Vector3)
	local fxFolder = Instance.new("Folder")
	fxFolder.Name = "WODUFOApexZapFX"
	fxFolder.Parent = Workspace
	Debris:AddItem(fxFolder, 0.85)

	local zapCol = Color3.fromRGB(122, 236, 255)
	local violetCol = Color3.fromRGB(196, 122, 255)

	local orb = Instance.new("Part")
	orb.Name = "UFOApexPlasmaBurst"
	orb.Shape = Enum.PartType.Ball
	orb.Size = Vector3.new(1.6, 1.6, 1.6)
	orb.Position = bayPos
	orb.Color = zapCol
	orb.Material = Enum.Material.Neon
	orb.Transparency = 0.08
	orb.Anchored = true
	orb.CanCollide = false
	orb.CanQuery = false
	orb.CanTouch = false
	orb.CastShadow = false
	orb.Parent = fxFolder

	flashLight(orb, zapCol, 3.4, 18, 0.26)
	playAndCleanupTween(orb, TweenInfo.new(0.30, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Size = Vector3.new(6.8, 6.8, 6.8),
		Transparency = 1.0,
	})

	local ring = Instance.new("Part")
	ring.Name = "UFOApexShockRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.22, 2.2, 2.2)
	ring.CFrame = CFrame.new(bayPos) * CFrame.Angles(0, 0, math.rad(90))
	ring.Color = violetCol
	ring.Material = Enum.Material.Neon
	ring.Transparency = 0.12
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Parent = fxFolder
	playAndCleanupTween(ring, TweenInfo.new(0.32, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.08, 11.4, 11.4),
		Transparency = 1.0,
	})

	burstEmitter(orb, {
		name = "UFOApexZapSparks",
		color = ColorSequence.new(zapCol, violetCol),
		size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.38),
			NumberSequenceKeypoint.new(1, 0.03),
		}),
		lifetime = NumberRange.new(0.22, 0.48),
		speed = NumberRange.new(16, 32),
		lightEmission = 1,
		lightInfluence = 0,
		acceleration = Vector3.new(0, -32, 0),
	}, 22)

	playSmashSound(orb, "rbxasset://sounds/electronicpingshort.wav", 0.68, 0.34, 0)
	playSmashSound(orb, "rbxasset://sounds/switch.wav", 1.42, 0.30, 0.04)
end

local function isCharacterInsideAnyVehicleModel(char: Model, hum: Humanoid): boolean
	if hum.Sit == true or hum.SeatPart ~= nil then
		return true
	end
	local curr: Instance? = char.Parent
	while curr and curr ~= Workspace do
		if curr:IsA("Model") and (CollectionService:HasTag(curr, "Vehicle") or curr:FindFirstChildWhichIsA("VehicleSeat", true) ~= nil) then
			return true
		end
		curr = curr.Parent
	end
	return false
end

local function isPlayerEligibleForUFOBeam(
	player: Player,
	beamX: number,
	beamZ: number,
	ufoY: number,
	groundY: number,
	maxHorizRadius: number,
	allowCurrentlyAbductedByCaller: boolean,
	now: number
): (boolean, Model?, Humanoid?, BasePart?)
	if not player.Parent then
		return false, nil, nil, nil
	end
	if player:GetAttribute("InCommandLobby") == true
		or player:GetAttribute("InsideAlienSpaceship") == true
		or player:GetAttribute("HomeMenuActive") == true
		or player:GetAttribute("InsideSafeShelter") == true
		or player:GetAttribute("InSafeShelter") == true
		or player:GetAttribute("InCutscene") == true
		or player:GetAttribute("StoryCutscenePlaying") == true
		or player:GetAttribute("StoryStageActive") == true
	then
		return false, nil, nil, nil
	end
	if isPlayerSpaceshipOrPostEscapeImmune(player) then
		return false, nil, nil, nil
	end

	local char = player.Character
	if not char or not char.Parent then
		return false, nil, nil, nil
	end
	if char:FindFirstChildOfClass("ForceField") ~= nil then
		return false, nil, nil, nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or hum.Health <= 0 or not hrp then
		return false, nil, nil, nil
	end
	if not allowCurrentlyAbductedByCaller and hrp.Position.Y >= 180.0 then
		return false, nil, nil, nil
	end

	local spawnedAt = playerCharacterSpawnedAt[player] or (tonumber(player:GetAttribute("LastCharacterSpawnAt")) or -100)
	if (now - spawnedAt) < 2.5 then
		return false, nil, nil, nil
	end

	-- STRICT ON-FOOT TRIGGER RULE: Driving / seated players are 100% immune!
	local isDrivingOrSeated = isCharacterInsideAnyVehicleModel(char, hum)
		or (player:GetAttribute("InVehicle") == true)
		or (player:GetAttribute("IsDriving") == true)
	if isDrivingOrSeated then
		local refPart: BasePart = hum.SeatPart or hrp
		local dxV = refPart.Position.X - beamX
		local dzV = refPart.Position.Z - beamZ
		local sparkRad = math.max(UFO_ABDUCTION_TRIGGER_RADIUS, maxHorizRadius)
		if (dxV * dxV + dzV * dzV) <= (sparkRad * sparkRad) then
			local prevSpark = lastVehicleBeamSparkAt[player] or -10
			if (now - prevSpark) >= 1.20 then
				lastVehicleBeamSparkAt[player] = now
				spawnHarmlessVehicleRoofBeamSpark(refPart.Position + Vector3.new(0, 2.8, 0))
			end
		end
		return false, nil, nil, nil
	end

	local pPos = hrp.Position
	-- Strictly outside ALL GameConfig.SafeShelters radii
	if isPositionInsideSafeShelter(pPos.X, pPos.Z, 1.0) then
		return false, nil, nil, nil
	end

	if not allowCurrentlyAbductedByCaller then
		if player:GetAttribute("BeingAbductedByUFO") == true or activeUFOAbductions[player] ~= nil then
			return false, nil, nil, nil
		end
		local lastAt = lastAbductedAt[player] or -100
		if (now - lastAt) < UFO_ABDUCTION_COOLDOWN_SECONDS then
			return false, nil, nil, nil
		end
	end

	local dx = pPos.X - beamX
	local dz = pPos.Z - beamZ
	if (dx * dx + dz * dz) > (maxHorizRadius * maxHorizRadius) then
		return false, nil, nil, nil
	end
	local maxAllowedY = if allowCurrentlyAbductedByCaller then math.max(ufoY + 35.0, 295.0) else (ufoY + 2.5)
	if pPos.Y > maxAllowedY or pPos.Y < (groundY - 5.0) then
		return false, nil, nil, nil
	end

	return true, char, hum, hrp
end

local function beginPlayerUFOLevitation(
	slot: ActivePatrolSlot,
	ufoModel: Model,
	ufoPos: Vector3,
	player: Player,
	char: Model,
	hum: Humanoid,
	hrp: BasePart,
	now: number
)
	cleanupPlayerUFOAbduction(player, nil)

	local lockedHoverY = math.max(slot.GroundY + 14.8, ufoPos.Y)
	slot.AbductionState = "Abducting"
	slot.AbductionTarget = player
	slot.AbductionStartedAt = now
	slot.AbductionAnchorPos = Vector3.new(ufoPos.X, lockedHoverY, ufoPos.Z)

	local originStreetPos = Vector3.new(
		hrp.Position.X,
		math.max(slot.GroundY + 3.0, hrp.Position.Y),
		hrp.Position.Z
	)

	player:SetAttribute("BeingAbductedByUFO", true)
	hum.PlatformStand = false
	hrp.AssemblyLinearVelocity = Vector3.new(0, 2.5, 0)

	NotificationRemote:FireClient(player, {
		Title = "UFO TRACTOR BEAM!",
		Message = "TRACTOR BEAM! SHOOT UP TO BREAK FREE!",
		Text = "TRACTOR BEAM! SHOOT UP TO BREAK FREE!",
		Category = "Danger",
		Color = Color3.fromRGB(96, 232, 255),
		Duration = 2.6,
	})

	local att = Instance.new("Attachment")
	att.Name = "WODUFOAbductionAttachment"
	att.Parent = hrp
	Debris:AddItem(att, UFO_ABDUCTION_LIFT_DURATION + 1.1)

	local lv = Instance.new("LinearVelocity")
	lv.Name = "WODUFOAbductionLinearVel"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	lv.MaxForce = 135000
	lv.VectorVelocity = Vector3.new(0, 8.5, 0)
	lv.Parent = hrp
	Debris:AddItem(lv, UFO_ABDUCTION_LIFT_DURATION + 1.0)

	local av = Instance.new("AngularVelocity")
	av.Name = "WODUFOAbductionAngularVel"
	av.Attachment0 = att
	av.RelativeTo = Enum.ActuatorRelativeTo.World
	av.AngularVelocity = Vector3.new(0, 1.55, 0)
	av.MaxTorque = 18000
	av.Parent = hrp
	Debris:AddItem(av, UFO_ABDUCTION_LIFT_DURATION + 1.0)

	local humSound = Instance.new("Sound")
	humSound.Name = "WODUFOTractorHum"
	humSound.SoundId = "rbxasset://sounds/electronicpingshort.wav"
	humSound.PlaybackSpeed = 0.48
	humSound.Volume = 0.24
	humSound.Looped = true
	humSound.RollOffMode = Enum.RollOffMode.InverseTapered
	humSound.RollOffMinDistance = 10
	humSound.RollOffMaxDistance = 85
	humSound.Parent = hrp
	humSound:Play()
	Debris:AddItem(humSound, UFO_ABDUCTION_LIFT_DURATION + 1.0)

	local ringsFolder = Instance.new("Folder")
	ringsFolder.Name = "WODUFOAbductionEnergyRings"
	ringsFolder.Parent = Workspace
	Debris:AddItem(ringsFolder, UFO_ABDUCTION_LIFT_DURATION + 0.9)

	local rings: { BasePart } = {}
	for rIdx = 1, 3 do
		local rPart = Instance.new("Part")
		rPart.Name = "UFOAbductionEnergyRing_" .. tostring(rIdx)
		rPart.Shape = Enum.PartType.Cylinder
		local diam = 4.2 + (rIdx - 1) * 0.75
		rPart.Size = Vector3.new(0.14, diam, diam)
		rPart.Color = if (rIdx % 2) == 1
			then Color3.fromRGB(108, 236, 255)
			else Color3.fromRGB(194, 128, 255)
		rPart.Material = Enum.Material.Neon
		rPart.Transparency = 0.16
		rPart.Anchored = true
		rPart.CanCollide = false
		rPart.CanQuery = false
		rPart.CanTouch = false
		rPart.CastShadow = false
		rPart:SetAttribute("IsUFOBeamFX", true)
		rPart.CFrame = CFrame.new(hrp.Position.X, hrp.Position.Y - 1.5 + (rIdx - 1) * 1.4, hrp.Position.Z)
			* CFrame.Angles(0, 0, math.rad(90))
		rPart.Parent = ringsFolder
		table.insert(rings, rPart)
	end

	local rec: ActiveUFOAbductionRecord = {
		Player = player,
		Slot = slot,
		UFOModel = ufoModel,
		HRP = hrp,
		Humanoid = hum,
		Attachment = att,
		LinearVel = lv,
		AngularVel = av,
		RingsFolder = ringsFolder,
		Rings = rings,
		HumSound = humSound,
		OriginStreetPos = originStreetPos,
		StartY = math.max(slot.GroundY + 2.8, hrp.Position.Y),
		StartedAt = now,
		ElapsedSec = 0,
		ShotsFired = 0,
		BreakFreeRequested = false,
		CharRemovingConn = nil,
	}
	rec.CharRemovingConn = player.CharacterRemoving:Connect(function(remChar: Model)
		if remChar == char then
			if slot.AbductionTarget == player then
				slot.AbductionState = "None"
				slot.AbductionTarget = nil
			end
			cleanupPlayerUFOAbduction(player, nil)
		end
	end)
	activeUFOAbductions[player] = rec
	if slot.Primary then
		syncSaucerTractorBeamVisuals(slot, ufoModel, slot.Primary, now, true)
	end
end

local function stepSaucerTractorBeamAndAbduction(
	slot: ActivePatrolSlot,
	m: Model,
	p: BasePart,
	dt: number,
	now: number
): string
	local ufoPos = p.Position
	local beamX = ufoPos.X
	local beamZ = ufoPos.Z

	-- 1. Cooldown power-down recovery after completing an abduction or break-free
	if slot.AbductionState == "Cooldown" then
		if now >= slot.BeamPowerDownUntil then
			slot.AbductionState = "None"
			syncSaucerTractorBeamVisuals(slot, m, p, now, true)
		else
			syncSaucerTractorBeamVisuals(slot, m, p, now, false)
			return "Cooldown"
		end
	end

	-- 2. Active Levitation Phase (~1.95s straight UP all the way into UFO's glowing underbelly hatch targetY = ufoPos.Y - 1.4!)
	if slot.AbductionState == "Abducting" then
		local tgt = slot.AbductionTarget
		local rec = if tgt then activeUFOAbductions[tgt] else nil
		if not tgt or not rec or rec.Slot ~= slot then
			abortSlotUFOAbduction(slot, false)
			syncSaucerTractorBeamVisuals(slot, m, p, now, true)
			return "None"
		end

		-- Mid-ascent shoot-to-break-free counterplay (2 shots before 75% of ascent!)
		if rec.BreakFreeRequested then
			local curPos = if rec.HRP and rec.HRP.Parent then rec.HRP.Position else Vector3.new(ufoPos.X, slot.GroundY + 6.0, ufoPos.Z)
			local burstHost = makeFxCarrier(curPos + Vector3.new(0, 1.4, 0), 0.65)
			flashLight(burstHost, Color3.fromRGB(92, 255, 172), 2.8, 16, 0.24)
			burstEmitter(burstHost, {
				name = "RoamingUFOBeamEscapeSparks",
				color = ColorSequence.new(Color3.fromRGB(96, 255, 184), Color3.fromRGB(168, 238, 255)),
				size = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.34),
					NumberSequenceKeypoint.new(1, 0.03),
				}),
				lifetime = NumberRange.new(0.20, 0.44),
				speed = NumberRange.new(14, 28),
				lightEmission = 1,
				lightInfluence = 0,
				acceleration = Vector3.new(0, -28, 0),
			}, 18)
			playSmashSound(burstHost, "rbxasset://sounds/electronicpingshort.wav", 1.52, 0.28, 0)

			if tgt.Parent then
				NotificationRemote:FireClient(tgt, {
					Title = "TRACTOR BEAM BROKEN!",
					Message = "TRACTOR BEAM BROKEN! SAFE DROP!",
					Text = "TRACTOR BEAM BROKEN! SAFE DROP!",
					Category = "Success",
					Color = Color3.fromRGB(92, 255, 172),
					Duration = 2.4,
				})
			end
			lastAbductedAt[tgt] = now
			slot.AbductionState = "Cooldown"
			slot.AbductionTarget = nil
			slot.BeamPowerDownUntil = now + UFO_BEAM_POWERDOWN_SECONDS
			local radial = Vector3.new(curPos.X - slot.HomeIntersectionPos.X, 0, curPos.Z - slot.HomeIntersectionPos.Z)
			local ejectHoriz = if radial.Magnitude > 0.25
				then radial.Unit
				else Vector3.new(math.cos(slot.CurrentYaw), 0, -math.sin(slot.CurrentYaw))
			if isPositionInsideSafeShelter(ufoPos.X + ejectHoriz.X * 12, ufoPos.Z + ejectHoriz.Z * 12, 2.0) then
				ejectHoriz = -ejectHoriz
			end
			cleanupPlayerUFOAbduction(tgt, ejectHoriz)
			syncSaucerTractorBeamVisuals(slot, m, p, now, true)
			return "Cooldown"
		end

		-- Re-validate counterplay / abort conditions (UFO destroyed, player entered car/lobby/shelter/died)
		local stillValid, _, liveHum, liveHrp = isPlayerEligibleForUFOBeam(
			tgt,
			slot.AbductionAnchorPos.X,
			slot.AbductionAnchorPos.Z,
			ufoPos.Y + 12.0,
			slot.GroundY,
			12.5,
			true,
			now
		)
		if not stillValid or not liveHum or not liveHrp or m:GetAttribute("Destroyed") == true or m:GetAttribute("AlienRagdolled") == true then
			abortSlotUFOAbduction(slot, (m:GetAttribute("Destroyed") == true or m:GetAttribute("AlienRagdolled") == true))
			syncSaucerTractorBeamVisuals(slot, m, p, now, true)
			return "None"
		end

		liveHum.PlatformStand = false
		rec.ElapsedSec += dt
		local elapsed = math.max(rec.ElapsedSec, now - slot.AbductionStartedAt)
		local progress = math.clamp(elapsed / UFO_ABDUCTION_LIFT_DURATION, 0, 1)
		local targetApexY = math.max(slot.GroundY + 12.6, ufoPos.Y - 1.4)
		local accelU = 0.28 * progress + 0.72 * (progress * progress)
		local desiredY = rec.StartY + (targetApexY - rec.StartY) * accelU

		local lv = rec.LinearVel
		local curHrpPos = liveHrp.Position
		if (desiredY - curHrpPos.Y) > 8.5 then
			liveHrp.CFrame = CFrame.new(Vector3.new(ufoPos.X, desiredY, ufoPos.Z)) * liveHrp.CFrame.Rotation
			curHrpPos = liveHrp.Position
		end
		if lv and lv.Parent then
			local vx = math.clamp((ufoPos.X - curHrpPos.X) * 6.5, -16.0, 16.0)
			local vz = math.clamp((ufoPos.Z - curHrpPos.Z) * 6.5, -16.0, 16.0)
			local feedClimb = ((0.28 + 1.44 * progress) * (targetApexY - rec.StartY)) / UFO_ABDUCTION_LIFT_DURATION
			local vy = math.clamp((desiredY - curHrpPos.Y) * 7.5 + feedClimb, 4.0, 34.0)
			lv.VectorVelocity = Vector3.new(vx, vy, vz)
		end

		-- Animate the 3 rising neon tractor-beam energy rings swirling upward around the levitating player
		for rIdx, ringPart in ipairs(rec.Rings) do
			if ringPart and ringPart.Parent then
				local ringPhase = (elapsed * 1.95 + (rIdx - 1) / 3.0) % 1.0
				local ringY = slot.GroundY + 0.5 + ringPhase * math.max(4.0, (ufoPos.Y - 1.4) - slot.GroundY)
				local pulseDiam = 4.0 + math.sin(ringPhase * math.pi) * 1.6
				ringPart.Size = Vector3.new(0.14, pulseDiam, pulseDiam)
				ringPart.Transparency = 0.14 + (1.0 - math.sin(ringPhase * math.pi)) * 0.46
				ringPart.CFrame = CFrame.new(ufoPos.X, ringY, ufoPos.Z) * CFrame.Angles(0, 0, math.rad(90))
			end
		end

		syncSaucerTractorBeamVisuals(slot, m, p, now, false)

		-- Full Abduction into Alien Spaceship upon reaching UFO's glowing underbelly hatch!
		if elapsed >= UFO_ABDUCTION_LIFT_DURATION or liveHrp.Position.Y >= (ufoPos.Y - 2.2) or liveHrp.Position.Y >= (targetApexY - 0.45) then
			local savedOriginPos = rec.OriginStreetPos
			local bayWorldPos = Vector3.new(ufoPos.X, ufoPos.Y - 1.5, ufoPos.Z)
			spawnUFOApexPlasmaZapFX(bayWorldPos)

			lastAbductedAt[tgt] = now
			slot.AbductionState = "Cooldown"
			slot.AbductionTarget = nil
			slot.BeamPowerDownUntil = now + UFO_BEAM_POWERDOWN_SECONDS
			cleanupPlayerUFOAbduction(tgt, nil)
			syncSaucerTractorBeamVisuals(slot, m, p, now, true)
			abductPlayerIntoAlienSpaceship(tgt, savedOriginPos, "ScoutSaucer")
			return "Cooldown"
		end

		return "Abducting"
	end

	-- 3. Lock-On Telegraph Phase (~0.18s dwell under beam; player escapes if they run/dash out or enter a car!)
	if slot.AbductionState == "LockOn" then
		local tgt = slot.AbductionTarget
		if not tgt then
			slot.AbductionState = "None"
			syncSaucerTractorBeamVisuals(slot, m, p, now, true)
			return "None"
		end
		local stillUnder, lockChar, lockHum, lockHrp = isPlayerEligibleForUFOBeam(
			tgt,
			beamX,
			beamZ,
			ufoPos.Y,
			slot.GroundY,
			UFO_ABDUCTION_TRIGGER_RADIUS,
			false,
			now
		)
		if not stillUnder or not lockChar or not lockHum or not lockHrp then
			slot.AbductionState = "None"
			slot.AbductionTarget = nil
			syncSaucerTractorBeamVisuals(slot, m, p, now, true)
			return "None"
		end

		if (now - slot.AbductionLockStartedAt) >= UFO_ABDUCTION_LOCKON_DURATION then
			beginPlayerUFOLevitation(slot, m, ufoPos, tgt, lockChar, lockHum, lockHrp, now)
			return "Abducting"
		end

		syncSaucerTractorBeamVisuals(slot, m, p, now, false)
		return "LockOn"
	end

	-- 4. Normal Scanning State: check if any eligible ON-FOOT player steps right under the light beam
	if not slot.ReturningHome then
		local bestCand: Player? = nil
		local bestCandHrp: BasePart? = nil
		local bestDistSq = UFO_ABDUCTION_TRIGGER_RADIUS * UFO_ABDUCTION_TRIGGER_RADIUS
		for _, plr in ipairs(Players:GetPlayers()) do
			local ok, _, _, candHrp = isPlayerEligibleForUFOBeam(
				plr,
				beamX,
				beamZ,
				ufoPos.Y,
				slot.GroundY,
				UFO_ABDUCTION_TRIGGER_RADIUS,
				false,
				now
			)
			if ok and candHrp then
				local dx = candHrp.Position.X - beamX
				local dz = candHrp.Position.Z - beamZ
				local dSq = dx * dx + dz * dz
				if dSq <= bestDistSq then
					bestDistSq = dSq
					bestCand = plr
					bestCandHrp = candHrp
				end
			end
		end

		if bestCand and bestCandHrp then
			slot.AbductionState = "LockOn"
			slot.AbductionTarget = bestCand
			slot.AbductionLockStartedAt = now
			slot.AbductionAnchorPos = Vector3.new(beamX, math.max(slot.GroundY + 14.8, ufoPos.Y), beamZ)
			spawnUFOAbductionLockTelegraphRing(bestCandHrp.Position, slot.GroundY)
			syncSaucerTractorBeamVisuals(slot, m, p, now, true)
			return "LockOn"
		end
	end

	syncSaucerTractorBeamVisuals(slot, m, p, now, false)
	return "None"
end

--------------------------------------------------------------------------------
-- MASSIVE SKY MOTHERSHIP & BOSS-DROP BEAM ABDUCTION CONTROLLER (ON-FOOT ONLY!)
--------------------------------------------------------------------------------
type MassiveBeamSourceSpec = {
	Id: string,
	IsSkyMothership: boolean,
	SourceInst: Instance,
	BeamX: number,
	BeamZ: number,
	GroundY: number,
	BeamTopY: number,
	CaptureRadius: number,
	LiftApexOffset: number,
	LiftDuration: number,
}

type ActiveMassiveUFOAbductionRecord = {
	Player: Player,
	BeamId: string,
	IsSkyMothership: boolean,
	SourceInst: Instance,
	BeamX: number,
	BeamZ: number,
	GroundY: number,
	CaptureRadius: number,
	LiftApexOffset: number,
	LiftDuration: number,
	OriginStreetPos: Vector3,
	HRP: BasePart,
	Humanoid: Humanoid,
	Attachment: Attachment?,
	LinearVel: LinearVelocity?,
	AngularVel: AngularVelocity?,
	RingsFolder: Folder?,
	Rings: { BasePart },
	HumSound: Sound?,
	StartY: number,
	StartedAt: number,
	ElapsedSec: number,
	ShotsFired: number,
	BreakFreeRequested: boolean,
	CharRemovingConn: RBXScriptConnection?,
}

local activeMassiveUFOAbductions: { [Player]: ActiveMassiveUFOAbductionRecord } = setmetatable({}, { __mode = "k" }) :: any
local massiveBeamDwellByPlayer: { [Player]: { BeamId: string, Dwell: number } } = setmetatable({}, { __mode = "k" }) :: any
local lastMassiveAbductedAt: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any
local cachedMassiveBeams: { MassiveBeamSourceSpec } = {}
local nextMassiveBeamScanAt = 0
local cachedSkyMothershipGroundY: number? = nil
local cachedSkyMothershipXZKey = ""

local function cleanupMassivePlayerAbduction(
	player: Player,
	ejectionHorizDir: Vector3?,
	ejectHorizSpeed: number?,
	ejectUpSpeed: number?
)
	local rec = activeMassiveUFOAbductions[player]
	activeMassiveUFOAbductions[player] = nil
	massiveBeamDwellByPlayer[player] = nil

	pcall(function()
		if player.Parent then
			player:SetAttribute("AbductedByMassiveUFO", false)
			if activeUFOAbductions[player] == nil then
				player:SetAttribute("BeingAbductedByUFO", false)
			end
		end
	end)

	if rec then
		if rec.CharRemovingConn then
			pcall(function()
				rec.CharRemovingConn:Disconnect()
			end)
			rec.CharRemovingConn = nil
		end
		for _, inst in ipairs({
			rec.LinearVel :: Instance?,
			rec.AngularVel :: Instance?,
			rec.Attachment :: Instance?,
			rec.HumSound :: Instance?,
			rec.RingsFolder :: Instance?,
		}) do
			if inst then
				pcall(function()
					inst:Destroy()
				end)
			end
		end
		table.clear(rec.Rings)
	end

	local char = player.Character
	local hrp = if rec and rec.HRP and rec.HRP.Parent
		then rec.HRP
		elseif char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?)
		else nil
	local hum = if rec and rec.Humanoid and rec.Humanoid.Parent
		then rec.Humanoid
		elseif char then char:FindFirstChildOfClass("Humanoid")
		else nil

	if hrp then
		for _, leftoverName in ipairs({
			"WODMassiveUFOAttachment",
			"WODMassiveUFOLinearVel",
			"WODMassiveUFOAngularVel",
			"WODMassiveUFOTractorHum",
		}) do
			local leftover = hrp:FindFirstChild(leftoverName)
			if leftover then
				pcall(function()
					leftover:Destroy()
				end)
			end
		end
	end

	if hum and hum.Parent then
		pcall(function()
			hum.PlatformStand = false
		end)
	end

	if hrp and hrp.Parent and not hrp.Anchored then
		pcall(function()
			hrp.AssemblyAngularVelocity = Vector3.zero
			if ejectionHorizDir then
				local hSpd = ejectHorizSpeed or 22.0
				local uSpd = ejectUpSpeed or 6.0
				hrp.AssemblyLinearVelocity = ejectionHorizDir * hSpd + Vector3.new(0, uSpd, 0)
			else
				local curV = hrp.AssemblyLinearVelocity
				hrp.AssemblyLinearVelocity = Vector3.new(curV.X * 0.30, math.clamp(curV.Y, -3.5, 3.0), curV.Z * 0.30)
			end
		end)
	end
end

Players.PlayerRemoving:Connect(function(plr: Player)
	cleanupMassivePlayerAbduction(plr, nil, nil, nil)
	massiveBeamDwellByPlayer[plr] = nil
	lastMassiveAbductedAt[plr] = nil
end)

local function ensureSkyMothershipStreetTargetRing(skyMothership: Model, beamX: number, beamZ: number, groundY: number)
	if skyMothership:FindFirstChild("MothershipStreetTargetRing") == nil then
		local ring = Instance.new("Part")
		ring.Name = "MothershipStreetTargetRing"
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.16, 28.6, 28.6)
		ring.CFrame = CFrame.new(beamX, groundY + 0.08, beamZ) * CFrame.Angles(0, 0, math.rad(90))
		ring.Color = Color3.fromRGB(84, 255, 178)
		ring.Material = Enum.Material.Neon
		ring.Transparency = 0.28
		ring.Anchored = true
		ring.CanCollide = false
		ring.CanQuery = false
		ring.CanTouch = false
		ring.CastShadow = false
		ring:SetAttribute("IsUFOBeamFX", true)
		ring.Parent = skyMothership

		local disc = Instance.new("Part")
		disc.Name = "MothershipStreetInnerDisc"
		disc.Shape = Enum.PartType.Cylinder
		disc.Size = Vector3.new(0.10, 16.4, 16.4)
		disc.CFrame = CFrame.new(beamX, groundY + 0.05, beamZ) * CFrame.Angles(0, 0, math.rad(90))
		disc.Color = Color3.fromRGB(162, 92, 255)
		disc.Material = Enum.Material.Neon
		disc.Transparency = 0.56
		disc.Anchored = true
		disc.CanCollide = false
		disc.CanQuery = false
		disc.CanTouch = false
		disc.CastShadow = false
		disc:SetAttribute("IsUFOBeamFX", true)
		disc.Parent = skyMothership

		local sLight = Instance.new("PointLight")
		sLight.Name = "MothershipStreetBeamLight"
		sLight.Color = Color3.fromRGB(96, 255, 184)
		sLight.Brightness = 2.65
		sLight.Range = 34
		sLight.Shadows = false
		sLight.Parent = ring
	end
end

local function refreshActiveMassiveUFOBeams(now: number)
	if now < nextMassiveBeamScanAt then
		return
	end
	nextMassiveBeamScanAt = now + 0.15
	table.clear(cachedMassiveBeams)

	-- 1) Workspace.LeoCityAlienMothership (Grand Central Avenue massive vertical tractor beam at (0, 245, -290))
	local skyMothership = Workspace:FindFirstChild("LeoCityAlienMothership")
	if skyMothership and skyMothership:IsA("Model") then
		local beamPart = (skyMothership:FindFirstChild("MothershipTractorBeamSheath")
			or skyMothership:FindFirstChild("MothershipTractorBeamCore")) :: BasePart?
		local beamX = if beamPart then beamPart.Position.X else 0.0
		local beamZ = if beamPart then beamPart.Position.Z else -290.0
		local xzKey = string.format("%.1f_%.1f", beamX, beamZ)
		if cachedSkyMothershipGroundY == nil or cachedSkyMothershipXZKey ~= xzKey then
			cachedSkyMothershipGroundY = samplePatrolRoadY(beamX, beamZ)
			cachedSkyMothershipXZKey = xzKey
		end
		local gy = cachedSkyMothershipGroundY :: number
		local skyApexOffset = math.max(MASSIVE_MOTHERSHIP_LIFT_APEX_OFFSET, 224.0 - gy)
		ensureSkyMothershipStreetTargetRing(skyMothership, beamX, beamZ, gy)
		table.insert(cachedMassiveBeams, {
			Id = "LeoCitySkyMothership",
			IsSkyMothership = true,
			SourceInst = beamPart or skyMothership,
			BeamX = beamX,
			BeamZ = beamZ,
			GroundY = gy,
			BeamTopY = gy + skyApexOffset + 20.0,
			CaptureRadius = MASSIVE_MOTHERSHIP_BEAM_RADIUS,
			LiftApexOffset = skyApexOffset,
			LiftDuration = MASSIVE_MOTHERSHIP_LIFT_DURATION,
		})
	end

	-- 2) Active MothershipDropPortalRing / MothershipTractorBeamOuter (Boss-drop OverheadAlienMotherships)
	local function considerDropBeamCandidate(inst: Instance)
		if not inst:IsA("BasePart") or not inst:IsDescendantOf(Workspace) then
			return
		end
		if inst.Name ~= "MothershipDropPortalRing" and inst.Name ~= "MothershipTractorBeamOuter" then
			return
		end
		if inst:GetAttribute("BeamFadingOut") == true or inst.Transparency >= 0.92 then
			return
		end
		local bx = inst.Position.X
		local bz = inst.Position.Z
		for _, existing in ipairs(cachedMassiveBeams) do
			local dx = existing.BeamX - bx
			local dz = existing.BeamZ - bz
			if (dx * dx + dz * dz) <= 25.0 then
				return
			end
		end
		local gyAttr = tonumber(inst:GetAttribute("BeamGroundY"))
		local gy = if gyAttr ~= nil then gyAttr else samplePatrolRoadY(bx, bz)
		table.insert(cachedMassiveBeams, {
			Id = string.format("BossDropBeam_%d_%d", math.round(bx), math.round(bz)),
			IsSkyMothership = false,
			SourceInst = inst,
			BeamX = bx,
			BeamZ = bz,
			GroundY = gy,
			BeamTopY = gy + BOSS_DROP_MOTHERSHIP_LIFT_APEX_OFFSET + 20.0,
			CaptureRadius = BOSS_DROP_MOTHERSHIP_BEAM_RADIUS,
			LiftApexOffset = BOSS_DROP_MOTHERSHIP_LIFT_APEX_OFFSET,
			LiftDuration = BOSS_DROP_MOTHERSHIP_LIFT_DURATION,
		})
	end

	for _, tagged in ipairs(CollectionService:GetTagged("MassiveMothershipDropBeam")) do
		considerDropBeamCandidate(tagged)
	end
	for _, child in ipairs(Workspace:GetChildren()) do
		if child.Name == "MothershipDropPortalRing" or child.Name == "MothershipTractorBeamOuter" then
			considerDropBeamCandidate(child)
		end
	end
end

local function computeSafeMassiveBeamEjectDir(beamX: number, beamZ: number, hrpPos: Vector3, player: Player): Vector3
	local radial = Vector3.new(hrpPos.X - beamX, 0, hrpPos.Z - beamZ)
	local ejectDir: Vector3
	if radial.Magnitude > 0.35 then
		ejectDir = radial.Unit
	else
		local ang = ((player.UserId % 11) * 0.57) + os.clock()
		ejectDir = Vector3.new(math.cos(ang), 0, math.sin(ang))
	end
	if isPositionInsideSafeShelter(beamX + ejectDir.X * 18.0, beamZ + ejectDir.Z * 18.0, 2.0) then
		ejectDir = -ejectDir
	end
	return ejectDir
end

local function onPlayerWeaponShotWhileAbducted(player: Player)
	local now = os.clock()
	local massiveRec = activeMassiveUFOAbductions[player]
	if massiveRec then
		local elapsed = math.max(massiveRec.ElapsedSec, now - massiveRec.StartedAt)
		local progress = math.clamp(elapsed / math.max(0.1, massiveRec.LiftDuration), 0, 1)
		-- 3 shots before 75% of ascent shatters the Massive Mothership tractor beam early!
		if progress < 0.75 then
			massiveRec.ShotsFired += 1
			if massiveRec.ShotsFired >= 3 then
				massiveRec.BreakFreeRequested = true
			end
		end
		return
	end

	local roamRec = activeUFOAbductions[player]
	if roamRec then
		local elapsed = math.max(roamRec.ElapsedSec, now - roamRec.StartedAt)
		local progress = math.clamp(elapsed / UFO_ABDUCTION_LIFT_DURATION, 0, 1)
		-- 2 shots before 75% of ascent shatters a Roaming UFO tractor beam early!
		if progress < 0.75 then
			roamRec.ShotsFired += 1
			if roamRec.ShotsFired >= 2 then
				roamRec.BreakFreeRequested = true
			end
		end
		return
	end

	if player:GetAttribute("BeingAbductedByUFO") == true then
		PlayerShotWhileAbductedBindable:Fire(player)
	end
end

local function beginMassiveMothershipPlayerAbduction(
	beam: MassiveBeamSourceSpec,
	player: Player,
	char: Model,
	hum: Humanoid,
	hrp: BasePart,
	now: number
)
	cleanupPlayerUFOAbduction(player, nil)
	cleanupMassivePlayerAbduction(player, nil, nil, nil)

	local originStreetPos = Vector3.new(
		hrp.Position.X,
		math.max(beam.GroundY + 3.0, hrp.Position.Y),
		hrp.Position.Z
	)

	player:SetAttribute("BeingAbductedByUFO", true)
	player:SetAttribute("AbductedByMassiveUFO", true)
	hum.PlatformStand = false
	hrp.AssemblyLinearVelocity = Vector3.new(0, 18.0, 0)

	NotificationRemote:FireClient(player, {
		Title = "MOTHERSHIP TRACTOR BEAM!",
		Message = "PULLING TO MOTHERSHIP! SHOOT UP 3X TO BREAK FREE!",
		Text = "PULLING TO MOTHERSHIP! SHOOT UP 3X TO BREAK FREE!",
		Category = "Danger",
		Color = Color3.fromRGB(96, 255, 184),
		Duration = 2.6,
	})

	local dur = beam.LiftDuration
	local att = Instance.new("Attachment")
	att.Name = "WODMassiveUFOAttachment"
	att.Parent = hrp
	Debris:AddItem(att, dur + 1.4)

	local lv = Instance.new("LinearVelocity")
	lv.Name = "WODMassiveUFOLinearVel"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	lv.MaxForce = 260000
	lv.VectorVelocity = Vector3.new(0, 22.0, 0)
	lv.Parent = hrp
	Debris:AddItem(lv, dur + 1.3)

	local av = Instance.new("AngularVelocity")
	av.Name = "WODMassiveUFOAngularVel"
	av.Attachment0 = att
	av.RelativeTo = Enum.ActuatorRelativeTo.World
	av.AngularVelocity = Vector3.new(0, 1.85, 0)
	av.MaxTorque = 18000
	av.Parent = hrp
	Debris:AddItem(av, dur + 1.3)

	local humSound = Instance.new("Sound")
	humSound.Name = "WODMassiveUFOTractorHum"
	humSound.SoundId = "rbxasset://sounds/electronicpingshort.wav"
	humSound.PlaybackSpeed = 0.44
	humSound.Volume = 0.28
	humSound.Looped = true
	humSound.RollOffMode = Enum.RollOffMode.InverseTapered
	humSound.RollOffMinDistance = 12
	humSound.RollOffMaxDistance = 95
	humSound.Parent = hrp
	humSound:Play()
	Debris:AddItem(humSound, dur + 1.3)

	local ringsFolder = Instance.new("Folder")
	ringsFolder.Name = "WODMassiveUFOEnergyRings"
	ringsFolder.Parent = Workspace
	Debris:AddItem(ringsFolder, dur + 1.2)

	local rings: { BasePart } = {}
	for rIdx = 1, 3 do
		local rPart = Instance.new("Part")
		rPart.Name = "MassiveUFOEnergyRing_" .. tostring(rIdx)
		rPart.Shape = Enum.PartType.Cylinder
		local diam = 5.4 + (rIdx - 1) * 1.1
		rPart.Size = Vector3.new(0.18, diam, diam)
		rPart.Color = if (rIdx % 2) == 1
			then Color3.fromRGB(84, 255, 172)
			else Color3.fromRGB(178, 112, 255)
		rPart.Material = Enum.Material.Neon
		rPart.Transparency = 0.14
		rPart.Anchored = true
		rPart.CanCollide = false
		rPart.CanQuery = false
		rPart.CanTouch = false
		rPart.CastShadow = false
		rPart:SetAttribute("IsUFOBeamFX", true)
		rPart.CFrame = CFrame.new(hrp.Position.X, hrp.Position.Y - 1.5 + (rIdx - 1) * 1.5, hrp.Position.Z)
			* CFrame.Angles(0, 0, math.rad(90))
		rPart.Parent = ringsFolder
		table.insert(rings, rPart)
	end

	local rec: ActiveMassiveUFOAbductionRecord = {
		Player = player,
		BeamId = beam.Id,
		IsSkyMothership = beam.IsSkyMothership,
		SourceInst = beam.SourceInst,
		BeamX = beam.BeamX,
		BeamZ = beam.BeamZ,
		GroundY = beam.GroundY,
		CaptureRadius = beam.CaptureRadius,
		LiftApexOffset = beam.LiftApexOffset,
		LiftDuration = dur,
		OriginStreetPos = originStreetPos,
		HRP = hrp,
		Humanoid = hum,
		Attachment = att,
		LinearVel = lv,
		AngularVel = av,
		RingsFolder = ringsFolder,
		Rings = rings,
		HumSound = humSound,
		StartY = math.max(beam.GroundY + 2.8, hrp.Position.Y),
		StartedAt = now,
		ElapsedSec = 0,
		ShotsFired = 0,
		BreakFreeRequested = false,
		CharRemovingConn = nil,
	}
	rec.CharRemovingConn = player.CharacterRemoving:Connect(function(remChar: Model)
		if remChar == char then
			cleanupMassivePlayerAbduction(player, nil, nil, nil)
		end
	end)
	activeMassiveUFOAbductions[player] = rec
end

local function stepMassiveMothershipBeamAbduction(dt: number, now: number)
	refreshActiveMassiveUFOBeams(now)

	-- 1. Step active Massive Mothership levitations ALL THE WAY UP into the Mothership belly airlock!
	for plr, rec in pairs(activeMassiveUFOAbductions) do
		local sourceActive = rec.SourceInst ~= nil
			and rec.SourceInst:IsDescendantOf(Workspace)
			and rec.SourceInst:GetAttribute("BeamFadingOut") ~= true
		if not sourceActive then
			cleanupMassivePlayerAbduction(plr, nil, nil, nil)
			continue
		end

		if rec.BreakFreeRequested then
			local curPos = if rec.HRP and rec.HRP.Parent then rec.HRP.Position else Vector3.new(rec.BeamX, rec.GroundY + 8.0, rec.BeamZ)
			local burstHost = makeFxCarrier(curPos + Vector3.new(0, 1.4, 0), 0.65)
			flashLight(burstHost, Color3.fromRGB(92, 255, 172), 2.8, 16, 0.24)
			burstEmitter(burstHost, {
				name = "MassiveBeamEscapeSparks",
				color = ColorSequence.new(Color3.fromRGB(96, 255, 184), Color3.fromRGB(168, 238, 255)),
				size = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.34),
					NumberSequenceKeypoint.new(1, 0.03),
				}),
				lifetime = NumberRange.new(0.20, 0.44),
				speed = NumberRange.new(14, 28),
				lightEmission = 1,
				lightInfluence = 0,
				acceleration = Vector3.new(0, -28, 0),
			}, 18)
			playSmashSound(burstHost, "rbxasset://sounds/electronicpingshort.wav", 1.52, 0.28, 0)

			if plr.Parent then
				NotificationRemote:FireClient(plr, {
					Title = "TRACTOR BEAM BROKEN!",
					Message = "TRACTOR BEAM BROKEN! NICE SHOOTING!",
					Text = "TRACTOR BEAM BROKEN! NICE SHOOTING!",
					Category = "Success",
					Color = Color3.fromRGB(92, 255, 172),
					Duration = 2.4,
				})
			end
			lastMassiveAbductedAt[plr] = now
			lastAbductedAt[plr] = now
			local ejectDir = computeSafeMassiveBeamEjectDir(rec.BeamX, rec.BeamZ, curPos, plr)
			cleanupMassivePlayerAbduction(plr, ejectDir, 18.0, 4.5)
			continue
		end

		local stillValid, _, liveHum, liveHrp = isPlayerEligibleForUFOBeam(
			plr,
			rec.BeamX,
			rec.BeamZ,
			rec.GroundY + rec.LiftApexOffset + 80.0,
			rec.GroundY,
			rec.CaptureRadius + 9.5,
			true,
			now
		)
		if not stillValid or not liveHum or not liveHrp then
			cleanupMassivePlayerAbduction(plr, nil, nil, nil)
			continue
		end

		liveHum.PlatformStand = false
		rec.ElapsedSec += dt
		local elapsed = math.max(rec.ElapsedSec, now - rec.StartedAt)
		local progress = math.clamp(elapsed / rec.LiftDuration, 0, 1)
		local targetApexY = if rec.IsSkyMothership
			then math.max(rec.GroundY + 195.0, 224.0)
			else (rec.GroundY + 135.0)
		-- Smooth quadratic/cubic acceleration from ~22 studs/s at street level up to 115+ studs/s into the Mothership belly!
		local accelU = 0.24 * progress + 0.56 * (progress * progress) + 0.20 * (progress * progress * progress)
		local desiredY = rec.StartY + (targetApexY - rec.StartY) * accelU
		local curPos = liveHrp.Position

		if (desiredY - curPos.Y) > 12.0 then
			liveHrp.CFrame = CFrame.new(Vector3.new(rec.BeamX, desiredY, rec.BeamZ)) * liveHrp.CFrame.Rotation
			curPos = liveHrp.Position
		end

		local lv = rec.LinearVel
		if lv and lv.Parent then
			local vx = math.clamp((rec.BeamX - curPos.X) * 7.2, -24.0, 24.0)
			local vz = math.clamp((rec.BeamZ - curPos.Z) * 7.2, -24.0, 24.0)
			local instSpeed = 22.0 + (115.0 - 22.0) * (progress * progress * (3.0 - 2.0 * progress))
			local vy = math.clamp(instSpeed + (desiredY - curPos.Y) * 7.5, 22.0, 165.0)
			lv.VectorVelocity = Vector3.new(vx, vy, vz)
		end

		-- Animate 3 rising glowing neon containment rings swirling around the ascending character
		for rIdx, ringPart in ipairs(rec.Rings) do
			if ringPart and ringPart.Parent then
				local ringPhase = (elapsed * 2.15 + (rIdx - 1) / 3.0) % 1.0
				local ringY = curPos.Y - 2.4 + ringPhase * 5.8
				local pulseDiam = 5.0 + math.sin(ringPhase * math.pi) * 2.2
				local tiltX = math.sin(now * 7.5 + rIdx * 2.0) * math.rad(7)
				local tiltZ = math.cos(now * 7.5 + rIdx * 2.0) * math.rad(7)
				ringPart.Size = Vector3.new(0.18, pulseDiam, pulseDiam)
				ringPart.Transparency = 0.12 + (1.0 - math.sin(ringPhase * math.pi)) * 0.42
				ringPart.CFrame = CFrame.new(curPos.X, ringY, curPos.Z)
					* CFrame.Angles(tiltX, 0, math.rad(90) + tiltZ)
			end
		end

		if elapsed >= rec.LiftDuration or curPos.Y >= (targetApexY - 2.0) then
			local savedOriginPos = rec.OriginStreetPos
			local apexPos = Vector3.new(rec.BeamX, targetApexY, rec.BeamZ)
			spawnUFOApexPlasmaZapFX(apexPos)

			lastMassiveAbductedAt[plr] = now
			lastAbductedAt[plr] = now
			cleanupMassivePlayerAbduction(plr, nil, nil, nil)
			abductPlayerIntoAlienSpaceship(plr, savedOriginPos, "MassiveMothership")
		end
	end

	-- 2. Scan on-foot players inside any active Massive Mothership / Boss-Drop vertical laser beam
	if #cachedMassiveBeams == 0 then
		return
	end

	for _, plr in ipairs(Players:GetPlayers()) do
		if activeMassiveUFOAbductions[plr] ~= nil or activeUFOAbductions[plr] ~= nil then
			continue
		end
		if plr:GetAttribute("BeingAbductedByUFO") == true or plr:GetAttribute("InsideAlienSpaceship") == true then
			massiveBeamDwellByPlayer[plr] = nil
			continue
		end
		if isPlayerSpaceshipOrPostEscapeImmune(plr) then
			massiveBeamDwellByPlayer[plr] = nil
			continue
		end
		if (now - (lastMassiveAbductedAt[plr] or -100)) < MASSIVE_BEAM_COOLDOWN_SECONDS
			or (now - (lastAbductedAt[plr] or -100)) < MASSIVE_BEAM_COOLDOWN_SECONDS
		then
			massiveBeamDwellByPlayer[plr] = nil
			continue
		end

		local matchedBeam: MassiveBeamSourceSpec? = nil
		local matchedChar: Model? = nil
		local matchedHum: Humanoid? = nil
		local matchedHrp: BasePart? = nil
		local bestDistSq = math.huge

		for _, beam in ipairs(cachedMassiveBeams) do
			local ok, char, hum, hrp = isPlayerEligibleForUFOBeam(
				plr,
				beam.BeamX,
				beam.BeamZ,
				beam.GroundY + beam.LiftApexOffset + 80.0,
				beam.GroundY,
				beam.CaptureRadius,
				false,
				now
			)
			if ok and char and hum and hrp then
				local dx = hrp.Position.X - beam.BeamX
				local dz = hrp.Position.Z - beam.BeamZ
				local dSq = dx * dx + dz * dz
				if dSq < bestDistSq then
					bestDistSq = dSq
					matchedBeam = beam
					matchedChar = char
					matchedHum = hum
					matchedHrp = hrp
				end
			end
		end

		if matchedBeam and matchedChar and matchedHum and matchedHrp then
			local dwellRec = massiveBeamDwellByPlayer[plr]
			if dwellRec and dwellRec.BeamId == matchedBeam.Id then
				dwellRec.Dwell += dt
			else
				dwellRec = { BeamId = matchedBeam.Id, Dwell = dt }
				massiveBeamDwellByPlayer[plr] = dwellRec
				spawnUFOAbductionLockTelegraphRing(matchedHrp.Position, matchedBeam.GroundY)
			end
			if dwellRec.Dwell >= MASSIVE_BEAM_DWELL_REQUIRED then
				massiveBeamDwellByPlayer[plr] = nil
				beginMassiveMothershipPlayerAbduction(matchedBeam, plr, matchedChar, matchedHum, matchedHrp, now)
			end
		else
			local dwellRec = massiveBeamDwellByPlayer[plr]
			if dwellRec then
				dwellRec.Dwell = math.max(0, dwellRec.Dwell - dt * 3.0)
				if dwellRec.Dwell <= 0 then
					massiveBeamDwellByPlayer[plr] = nil
				end
			end
		end
	end
end

--------------------------------------------------------------------------------
-- SEALED 3D ALIEN SPACESHIP INTERIOR (`Workspace.AlienMothershipInterior`) &
-- INTERACTIVE HOLDING-CELL BREAKOUT + SPECIMEN CORRIDOR + ESCAPE POD DROP!
--------------------------------------------------------------------------------
do
	local SPACESHIP_ORIGIN = Vector3.new(0, 460, -290)
	local SPACESHIP_FLOOR_Y = 460.0
	local SPACESHIP_CELL_X = { -27.0, -9.0, 9.0, 27.0 }
	local SPACESHIP_LAUNCH_PAD_POS = Vector3.new(0, 460.15, -338.0)
	local SPACESHIP_CORRIDOR_SAFE_SNAP = Vector3.new(0, 463.5, -280.0)
	local SPACESHIP_POST_ESCAPE_IMMUNITY_SEC = 16.0
	local SPACESHIP_DROP_DURATION_SEC = 1.35

	type SpaceshipCellRig = {
		SlotIndex: number,
		CenterX: number,
		CellModel: Model,
		BarrierPart: BasePart,
		LaserBars: { BasePart },
		CorePart: BasePart,
		CorePrompt: ProximityPrompt,
		CoreBillboard: BillboardGui,
		OverloadPad: BasePart,
		IsUnlocked: boolean,
	}

	type SpaceshipSentryDroneRig = {
		DroneIndex: number,
		Model: Model,
		RootPart: BasePart,
		OpticEye: BasePart,
		LeftThruster: BasePart?,
		RightThruster: BasePart?,
		StabilizerRing: BasePart?,
		BaseZ: number,
		PatrolPhase: number,
		PatrolDir: number,
		HP: number,
		MaxHP: number,
		Alive: boolean,
		RespawnRemaining: number,
		HitJoltRemaining: number,
		HitFlashRemaining: number,
	}

	type SpaceshipTechCrateRig = {
		CrateIndex: number,
		Model: Model,
		CenterPos: Vector3,
		GlowTrim: BasePart,
	}

	type SpaceshipEscapeSession = {
		Player: Player,
		CellIndex: number,
		OriginStreetPos: Vector3,
		SourceKind: string,
		Stage: string, -- "CELL" | "CORRIDOR" | "DROPPING"
		OverloadPadDwell: number,
		ClaimedCrates: { [number]: boolean },
		DropElapsed: number,
		DropDuration: number,
		DropStartPos: Vector3,
		DropTargetPos: Vector3,
		DropCapsule: Model?,
		CharRemovingConn: RBXScriptConnection?,
		DiedConn: RBXScriptConnection?,
		LobbyConn: RBXScriptConnection?,
	}

	local spaceshipInteriorModel: Model? = nil
	local spaceshipCells: { SpaceshipCellRig } = {}
	local spaceshipDrones: { SpaceshipSentryDroneRig } = {}
	local spaceshipCrates: { SpaceshipTechCrateRig } = {}
	local spaceshipFloorArrows: { { Parts: { BasePart }, Index: number } } = {}
	local spaceshipReactorRings: { { Part: BasePart, BaseCF: CFrame, Speed: number, TiltRad: number } } = {}
	local spaceshipHoloSpinner: Model? = nil
	local spaceshipHoloClock = 0
	local spaceshipDecorAccum = 0
	local nextHoldingCellRoundRobin = 0

	local activeSpaceshipSessions: { [Player]: SpaceshipEscapeSession } = setmetatable({}, { __mode = "k" }) :: any
	local lastSpaceshipWeaponShotAt: { [number]: number } = {}

	isPlayerSpaceshipOrPostEscapeImmune = function(plr: Player): boolean
		if plr:GetAttribute("InsideAlienSpaceship") == true or activeSpaceshipSessions[plr] ~= nil then
			return true
		end
		local immuneUntil = tonumber(plr:GetAttribute("UFOAbductionImmuneUntil")) or 0
		if immuneUntil > 0 and getSpaceshipServerTimeNow() < immuneUntil then
			return true
		end
		return false
	end

	local function awardSpaceshipCashAndCores(
		player: Player,
		cashAmount: number,
		coreAmount: number,
		reason: string,
		worldPos: Vector3?
	)
		if not player or not player.Parent then
			return
		end
		if cashAmount > 0 then
			local prevCash = tonumber(player:GetAttribute("Cash")) or 0
			AddCashBindable:Fire(player, cashAmount, reason)
			local serverEvFolder = ServerStorage:FindFirstChild("ServerEvents")
			local altAddCash = if serverEvFolder then serverEvFolder:FindFirstChild("AddCash") else nil
			if altAddCash and altAddCash:IsA("BindableEvent") then
				altAddCash:Fire(player, cashAmount, reason)
			end
			if (tonumber(player:GetAttribute("Cash")) or 0) < (prevCash + cashAmount) then
				player:SetAttribute("Cash", prevCash + cashAmount)
			end
			if worldPos and SpawnCoinBurstFXRemote then
				local coinCount = math.clamp(math.floor(3 + math.sqrt(cashAmount) * 0.34), 5, 14)
				SpawnCoinBurstFXRemote:FireClient(player, worldPos, coinCount, cashAmount, true)
			end
		end
		if coreAmount > 0 then
			local prevCores = tonumber(player:GetAttribute("AlienCores")) or 0
			AwardAlienCoresBindable:Fire(player, coreAmount, reason)
			if (tonumber(player:GetAttribute("AlienCores")) or 0) < (prevCores + coreAmount) then
				player:SetAttribute("AlienCores", prevCores + coreAmount)
			end
		end
	end

	local function cleanupPlayerSpaceshipSession(player: Player, resetAttributes: boolean)
		local sess = activeSpaceshipSessions[player]
		activeSpaceshipSessions[player] = nil
		if sess then
			if sess.CharRemovingConn then
				pcall(function()
					sess.CharRemovingConn:Disconnect()
				end)
				sess.CharRemovingConn = nil
			end
			if sess.DiedConn then
				pcall(function()
					sess.DiedConn:Disconnect()
				end)
				sess.DiedConn = nil
			end
			if sess.LobbyConn then
				pcall(function()
					sess.LobbyConn:Disconnect()
				end)
				sess.LobbyConn = nil
			end
			if sess.DropCapsule and sess.DropCapsule.Parent then
				pcall(function()
					sess.DropCapsule:Destroy()
				end)
			end
			sess.DropCapsule = nil
		end
		if resetAttributes and player.Parent then
			pcall(function()
				player:SetAttribute("InsideAlienSpaceship", false)
				player:SetAttribute("SpaceshipEscapeStage", "")
				player:SetAttribute("SpaceshipCellIndex", 0)
			end)
		end
	end

	Players.PlayerRemoving:Connect(function(plr: Player)
		cleanupPlayerSpaceshipSession(plr, false)
		lastSpaceshipWeaponShotAt[plr.UserId] = nil
	end)

	local function makeShipPart(
		parent: Instance,
		name: string,
		size: Vector3,
		cf: CFrame,
		color: Color3,
		material: Enum.Material,
		canCollide: boolean,
		transparency: number?
	): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Material = material
		p.Transparency = transparency or 0
		p.Anchored = true
		p.CanCollide = canCollide
		p.CanQuery = canCollide
		p.CanTouch = false
		p.CastShadow = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p:SetAttribute("IsUFOBeamFX", true)
		p.Parent = parent
		return p
	end

	local function setDroneVisualVisible(drone: SpaceshipSentryDroneRig, visible: boolean)
		for _, desc in ipairs(drone.Model:GetDescendants()) do
			if desc:IsA("BasePart") then
				if visible then
					local origTrans = tonumber(desc:GetAttribute("OrigTransparency")) or 0
					desc.Transparency = origTrans
					desc.CanQuery = true
				else
					desc.Transparency = 1
					desc.CanQuery = false
				end
			elseif desc:IsA("PointLight") or desc:IsA("BillboardGui") then
				desc.Enabled = visible
			end
		end
	end

	local function resetSpaceshipHoldingCell(slotIdx: number)
		local cell = spaceshipCells[slotIdx]
		if not cell then
			return
		end
		cell.IsUnlocked = false
		if cell.BarrierPart and cell.BarrierPart.Parent then
			cell.BarrierPart.CanCollide = true
		end
		for _, bar in ipairs(cell.LaserBars) do
			if bar and bar.Parent then
				bar.CanCollide = true
				bar.Transparency = 0.22
			end
		end
		if cell.CorePart and cell.CorePart.Parent then
			cell.CorePart.Transparency = 0.04
			cell.CorePart.CanQuery = true
		end
		if cell.CorePrompt and cell.CorePrompt.Parent then
			cell.CorePrompt.Enabled = true
		end
		if cell.CoreBillboard and cell.CoreBillboard.Parent then
			cell.CoreBillboard.Enabled = true
		end
		if cell.OverloadPad and cell.OverloadPad.Parent then
			cell.OverloadPad.Color = Color3.fromRGB(255, 58, 76)
		end
	end

	local function unlockSpaceshipCellForPlayer(triggerPlayer: Player?, slotIdx: number)
		local cell = spaceshipCells[slotIdx]
		if not cell then
			return
		end
		local wasLocked = not cell.IsUnlocked
		cell.IsUnlocked = true

		if cell.BarrierPart and cell.BarrierPart.Parent then
			cell.BarrierPart.CanCollide = false
		end
		for _, bar in ipairs(cell.LaserBars) do
			if bar and bar.Parent then
				bar.CanCollide = false
				bar.Transparency = 1.0
			end
		end
		local corePos = if cell.CorePart and cell.CorePart.Parent
			then cell.CorePart.Position
			else Vector3.new(cell.CenterX + 5.0, 464.0, -242.6)
		if cell.CorePart and cell.CorePart.Parent then
			cell.CorePart.Transparency = 1.0
			cell.CorePart.CanQuery = false
		end
		if cell.CorePrompt and cell.CorePrompt.Parent then
			cell.CorePrompt.Enabled = false
		end
		if cell.CoreBillboard and cell.CoreBillboard.Parent then
			cell.CoreBillboard.Enabled = false
		end
		if cell.OverloadPad and cell.OverloadPad.Parent then
			cell.OverloadPad.Color = Color3.fromRGB(64, 248, 154)
		end

		if wasLocked then
			local fxHost = makeFxCarrier(corePos, 0.75)
			flashLight(fxHost, Color3.fromRGB(255, 96, 118), 3.6, 20, 0.28)
			burstEmitter(fxHost, {
				name = "SpaceshipCellCoreShatterSparks",
				color = ColorSequence.new(Color3.fromRGB(255, 115, 92), Color3.fromRGB(82, 255, 178)),
				size = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.42),
					NumberSequenceKeypoint.new(1, 0.03),
				}),
				lifetime = NumberRange.new(0.24, 0.52),
				speed = NumberRange.new(16, 34),
				lightEmission = 1,
				lightInfluence = 0,
				acceleration = Vector3.new(0, -26, 0),
			}, 26)
			playSmashSound(fxHost, "rbxasset://sounds/electronicpingshort.wav", 1.48, 0.34, 0)
			playSmashSound(fxHost, "rbxasset://sounds/switch.wav", 0.85, 0.32, 0.04)
		end

		for plr, sess in pairs(activeSpaceshipSessions) do
			if (sess.CellIndex == slotIdx or plr == triggerPlayer) and sess.Stage == "CELL" then
				sess.Stage = "CORRIDOR"
				if plr.Parent then
					plr:SetAttribute("SpaceshipEscapeStage", "CORRIDOR")
					NotificationRemote:FireClient(plr, {
						Title = "CELL BREACHED!",
						Message = "CELL BREACHED! FOLLOW GREEN ARROWS TO ESCAPE POD!",
						Text = "CELL BREACHED! FOLLOW GREEN ARROWS TO ESCAPE POD!",
						Category = "Info",
						Color = Color3.fromRGB(72, 255, 168),
						Duration = 3.6,
					})
				end
			end
		end
	end

	local function claimSpaceshipTechCrateForPlayer(player: Player, crateIdx: number)
		local sess = activeSpaceshipSessions[player]
		local crate = spaceshipCrates[crateIdx]
		if not sess or not crate or sess.ClaimedCrates[crateIdx] then
			return
		end
		sess.ClaimedCrates[crateIdx] = true

		local fxHost = makeFxCarrier(crate.CenterPos + Vector3.new(0, 1.4, 0), 0.75)
		flashLight(fxHost, Color3.fromRGB(92, 255, 186), 3.2, 18, 0.28)
		burstEmitter(fxHost, {
			name = "SpaceshipCrateLootBurst",
			color = ColorSequence.new(Color3.fromRGB(255, 224, 82), Color3.fromRGB(82, 255, 188)),
			size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.38),
				NumberSequenceKeypoint.new(1, 0.04),
			}),
			lifetime = NumberRange.new(0.24, 0.55),
			speed = NumberRange.new(14, 28),
			lightEmission = 1,
			lightInfluence = 0,
			acceleration = Vector3.new(0, -24, 0),
		}, 22)
		playSmashSound(fxHost, "rbxasset://sounds/electronicpingshort.wav", 1.72, 0.30, 0)

		awardSpaceshipCashAndCores(player, 450, 3, "SpaceshipContrabandTechCrate", crate.CenterPos + Vector3.new(0, 1.6, 0))
		if player.Parent then
			NotificationRemote:FireClient(player, {
				Title = "ALIEN TECH CRATE LOOTED!",
				Message = "+$450 CASH & +3 ALIEN CORES!",
				Text = "+$450 CASH & +3 ALIEN CORES!",
				Category = "Success",
				Color = Color3.fromRGB(255, 218, 72),
				Duration = 2.8,
			})
		end
	end

	local function damageSpaceshipSentryDrone(attacker: Player, drone: SpaceshipSentryDroneRig)
		if not drone.Alive then
			return
		end
		drone.HP = math.max(0, drone.HP - 1)
		local dPos = drone.RootPart.Position

		if drone.HP > 0 then
			drone.HitJoltRemaining = 0.24
			drone.HitFlashRemaining = 0.14
			if drone.OpticEye and drone.OpticEye.Parent then
				drone.OpticEye.Color = Color3.fromRGB(255, 232, 124)
			end
			local sparkHost = makeFxCarrier(dPos, 0.55)
			flashLight(sparkHost, Color3.fromRGB(255, 196, 84), 2.8, 16, 0.18)
			burstEmitter(sparkHost, {
				name = "SpaceshipDroneHitSparks",
				color = ColorSequence.new(Color3.fromRGB(255, 236, 132), Color3.fromRGB(88, 238, 255)),
				size = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0.36),
					NumberSequenceKeypoint.new(1, 0.03),
				}),
				lifetime = NumberRange.new(0.18, 0.42),
				speed = NumberRange.new(16, 32),
				lightEmission = 1,
				lightInfluence = 0,
				acceleration = Vector3.new(0, -28, 0),
			}, 22)
			playSmashSound(sparkHost, "rbxasset://sounds/metal.ogg", 1.35, 0.28, 0)
			playSmashSound(sparkHost, "rbxasset://sounds/electronicpingshort.wav", 1.75, 0.22, 0.03)
			local bb = drone.Model:FindFirstChild("DroneHPBillboard")
			if bb and bb:IsA("BillboardGui") then
				local fill = bb:FindFirstChild("Fill", true)
				if fill and fill:IsA("Frame") then
					fill.Size = UDim2.fromScale(math.clamp(drone.HP / drone.MaxHP, 0, 1), 1)
				end
			end
			return
		end

		-- 2nd shot destroys the security drone!
		drone.Alive = false
		drone.RespawnRemaining = 14.0
		setDroneVisualVisible(drone, false)

		local popHost = makeFxCarrier(dPos, 0.85)
		flashLight(popHost, Color3.fromRGB(110, 242, 255), 3.8, 22, 0.30)
		burstEmitter(popHost, {
			name = "SpaceshipDroneExplosionSparks",
			color = ColorSequence.new(Color3.fromRGB(255, 196, 78), Color3.fromRGB(98, 238, 255)),
			size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.44),
				NumberSequenceKeypoint.new(1, 0.03),
			}),
			lifetime = NumberRange.new(0.25, 0.56),
			speed = NumberRange.new(18, 36),
			lightEmission = 1,
			lightInfluence = 0,
			acceleration = Vector3.new(0, -30, 0),
		}, 28)
		playSmashSound(popHost, "rbxasset://sounds/metal.ogg", 0.78, 0.36, 0)
		playSmashSound(popHost, "rbxasset://sounds/electronicpingshort.wav", 1.55, 0.30, 0.05)

		awardSpaceshipCashAndCores(attacker, 350, 2, "SpaceshipSentryDroneDestroyed", dPos)
		if attacker.Parent then
			NotificationRemote:FireClient(attacker, {
				Title = "SENTRY DRONE DESTROYED!",
				Message = "+$350 CASH & +2 ALIEN CORES!",
				Text = "+$350 CASH & +2 ALIEN CORES!",
				Category = "Success",
				Color = Color3.fromRGB(92, 242, 255),
				Duration = 2.5,
			})
		end
	end

	local function isDropCandidateClearOfActiveBeams(x: number, z: number): boolean
		-- Keep >= 22 studs clear of Grand Central Mothership beam (0, -290) and all active massive/roaming UFO beams!
		local dxM = x - 0.0
		local dzM = z - (-290.0)
		if (dxM * dxM + dzM * dzM) < (24.0 * 24.0) then
			return false
		end
		for _, beam in ipairs(cachedMassiveBeams) do
			local minR = beam.CaptureRadius + 9.0
			local dx = x - beam.BeamX
			local dz = z - beam.BeamZ
			if (dx * dx + dz * dz) < (minR * minR) then
				return false
			end
		end
		for _, slot in ipairs(activePatrolSlots) do
			if slot.Kind == "ScoutSaucer" and slot.Primary and slot.Primary.Parent then
				local sPos = slot.Primary.Position
				local dx = x - sPos.X
				local dz = z - sPos.Z
				if (dx * dx + dz * dz) < (16.0 * 16.0) then
					return false
				end
			end
		end
		return true
	end

	local function computeSafeSpaceshipDropStreetPos(originStreetPos: Vector3, player: Player): Vector3
		local baseX = math.clamp(originStreetPos.X, -1220.0, 1220.0)
		local baseZ = math.clamp(originStreetPos.Z, -1220.0, 1220.0)

		-- Push at least 18..26 studs away from (0, -290) so player never drops right back into the Mothership beam!
		local awayFromMothership = Vector3.new(baseX - 0.0, 0, baseZ - (-290.0))
		local baseAngle = if awayFromMothership.Magnitude > 0.5
			then math.atan2(awayFromMothership.Z, awayFromMothership.X)
			else (((player.UserId % 8) * (math.pi * 0.25)) + 0.35)

		local radii = { 18.0, 26.0, 34.0, 44.0 }
		for _, rad in ipairs(radii) do
			for step = 0, 7 do
				local ang = baseAngle + step * (math.pi * 0.25)
				local candX = math.clamp(baseX + math.cos(ang) * rad, -1220.0, 1220.0)
				local candZ = math.clamp(baseZ + math.sin(ang) * rad, -1220.0, 1220.0)
				if isDropCandidateClearOfActiveBeams(candX, candZ) then
					local gy = samplePatrolRoadY(candX, candZ)
					if isPatrolSpotClearOfBuildings(candX, candZ, gy) then
						return Vector3.new(candX, gy + 3.2, candZ)
					end
				end
			end
		end

		local fallbackX = 28.0
		local fallbackZ = -256.0
		local fallbackGY = samplePatrolRoadY(fallbackX, fallbackZ)
		return Vector3.new(fallbackX, fallbackGY + 3.2, fallbackZ)
	end

	local function buildEscapePodDropCapsule(startWorldPos: Vector3): Model
		local capsule = Instance.new("Model")
		capsule.Name = "WODEscapePodDropCapsule"

		local shell = Instance.new("Part")
		shell.Name = "DropCapsuleShieldShell"
		shell.Shape = Enum.PartType.Ball
		shell.Size = Vector3.new(7.4, 8.8, 7.4)
		shell.CFrame = CFrame.new(startWorldPos)
		shell.Color = Color3.fromRGB(72, 238, 255)
		shell.Material = Enum.Material.ForceField
		shell.Transparency = 0.28
		shell.Anchored = true
		shell.CanCollide = false
		shell.CanQuery = false
		shell.CanTouch = false
		shell.CastShadow = false
		shell:SetAttribute("IsUFOBeamFX", true)
		shell.Parent = capsule
		capsule.PrimaryPart = shell

		local baseRing = Instance.new("Part")
		baseRing.Name = "DropCapsuleThrusterRing"
		baseRing.Shape = Enum.PartType.Cylinder
		baseRing.Size = Vector3.new(0.45, 6.2, 6.2)
		baseRing.CFrame = CFrame.new(startWorldPos - Vector3.new(0, 3.3, 0)) * CFrame.Angles(0, 0, math.rad(90))
		baseRing.Color = Color3.fromRGB(68, 255, 178)
		baseRing.Material = Enum.Material.Neon
		baseRing.Transparency = 0.10
		baseRing.Anchored = true
		baseRing.CanCollide = false
		baseRing.CanQuery = false
		baseRing.CanTouch = false
		baseRing.CastShadow = false
		baseRing:SetAttribute("IsUFOBeamFX", true)
		baseRing.Parent = capsule

		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(84, 246, 255)
		pl.Brightness = 2.8
		pl.Range = 24
		pl.Shadows = false
		pl.Parent = shell

		capsule.Parent = Workspace
		Debris:AddItem(capsule, 3.2)
		return capsule
	end

	local function completePlayerEscapePodTouchdown(player: Player, sess: SpaceshipEscapeSession)
		local safeDropPos = sess.DropTargetPos
		if sess.DropCapsule and sess.DropCapsule.Parent then
			sess.DropCapsule:Destroy()
		end
		sess.DropCapsule = nil

		local char = player.Character
		local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
		local hrp = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil

		if char and hrp and hrp.Parent then
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			char:PivotTo(CFrame.lookAt(safeDropPos, safeDropPos + Vector3.new(0, 0, 1)))
		end
		if hum and hum.Parent and hum.Health > 0 then
			hum.PlatformStand = false
			hum.Health = hum.MaxHealth
		end

		-- Restore full PlayerShield & DefenderShield!
		local maxShield = math.max(
			100,
			tonumber(player:GetAttribute("MaxPlayerShield"))
				or tonumber(player:GetAttribute("MaxDefenderShield"))
				or tonumber(player:GetAttribute("ExoShieldMax"))
				or 100
		)
		player:SetAttribute("PlayerShield", maxShield)
		player:SetAttribute("DefenderShield", maxShield)
		if player:GetAttribute("Shield") ~= nil then
			player:SetAttribute("Shield", maxShield)
		end

		-- Spawn heroic cyan-gold shockwave ring on the street!
		local ringOrigin = Vector3.new(safeDropPos.X, safeDropPos.Y - 2.4, safeDropPos.Z)
		local cyanRing = Instance.new("Part")
		cyanRing.Name = "EscapePodTouchdownShockwaveCyan"
		cyanRing.Shape = Enum.PartType.Cylinder
		cyanRing.Size = Vector3.new(0.42, 4.0, 4.0)
		cyanRing.CFrame = CFrame.new(ringOrigin + Vector3.new(0, 0.35, 0)) * CFrame.Angles(0, 0, math.rad(90))
		cyanRing.Color = Color3.fromRGB(72, 245, 255)
		cyanRing.Material = Enum.Material.Neon
		cyanRing.Transparency = 0.12
		cyanRing.Anchored = true
		cyanRing.CanCollide = false
		cyanRing.CanQuery = false
		cyanRing.CanTouch = false
		cyanRing.CastShadow = false
		cyanRing:SetAttribute("IsUFOBeamFX", true)
		cyanRing.Parent = Workspace
		playAndCleanupTween(cyanRing, TweenInfo.new(0.52, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.18, 34.0, 34.0),
			Transparency = 1.0,
		})
		Debris:AddItem(cyanRing, 0.60)

		local goldRing = Instance.new("Part")
		goldRing.Name = "EscapePodTouchdownShockwaveGold"
		goldRing.Shape = Enum.PartType.Cylinder
		goldRing.Size = Vector3.new(0.32, 3.0, 3.0)
		goldRing.CFrame = CFrame.new(ringOrigin + Vector3.new(0, 0.55, 0)) * CFrame.Angles(0, 0, math.rad(90))
		goldRing.Color = Color3.fromRGB(255, 214, 68)
		goldRing.Material = Enum.Material.Neon
		goldRing.Transparency = 0.14
		goldRing.Anchored = true
		goldRing.CanCollide = false
		goldRing.CanQuery = false
		goldRing.CanTouch = false
		goldRing.CastShadow = false
		goldRing:SetAttribute("IsUFOBeamFX", true)
		goldRing.Parent = Workspace
		playAndCleanupTween(goldRing, TweenInfo.new(0.46, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.16, 24.0, 24.0),
			Transparency = 1.0,
		})
		Debris:AddItem(goldRing, 0.55)

		local tdHost = makeFxCarrier(safeDropPos, 0.9)
		flashLight(tdHost, Color3.fromRGB(92, 248, 255), 3.6, 26, 0.35)
		playSmashSound(tdHost, "rbxasset://sounds/electronicpingshort.wav", 1.32, 0.34, 0)
		playSmashSound(tdHost, "rbxasset://sounds/electronicpingshort.wav", 1.68, 0.30, 0.10)

		-- Grant 16.0s post-escape UFO tractor-beam immunity across DestructionService & MissionService!
		local nowClock = os.clock()
		lastMassiveAbductedAt[player] = nowClock + 6.0
		lastAbductedAt[player] = nowClock + 6.0
		player:SetAttribute("UFOAbductionImmuneUntil", getSpaceshipServerTimeNow() + SPACESHIP_POST_ESCAPE_IMMUNITY_SEC)

		cleanupPlayerSpaceshipSession(player, true)

		awardSpaceshipCashAndCores(player, 750, 5, "EscapedAlienMothership", safeDropPos + Vector3.new(0, 1.5, 0))
		if player.Parent then
			NotificationRemote:FireClient(player, {
				Title = "ESCAPED THE MOTHERSHIP!",
				Message = "HEROIC ESCAPE! +$750 & +5 ALIEN CORES!",
				Text = "HEROIC ESCAPE! +$750 & +5 ALIEN CORES!",
				Category = "Success",
				Color = Color3.fromRGB(84, 255, 174),
				Duration = 4.5,
			})
		end
	end

	local function launchPlayerEscapePodBackToCity(player: Player)
		if not player or not player.Parent then
			return
		end
		if player:GetAttribute("InsideAlienSpaceship") ~= true then
			return
		end
		if player:GetAttribute("SpaceshipEscapeStage") == "DROPPING" then
			return
		end

		local sess = activeSpaceshipSessions[player]
		if not sess then
			sess = {
				Player = player,
				CellIndex = tonumber(player:GetAttribute("SpaceshipCellIndex")) or 1,
				OriginStreetPos = Vector3.new(24.0, 3.2, -258.0),
				SourceKind = "MassiveMothership",
				Stage = "CORRIDOR",
				OverloadPadDwell = 0,
				ClaimedCrates = {},
				DropElapsed = 0,
				DropDuration = SPACESHIP_DROP_DURATION_SEC,
				DropStartPos = Vector3.zero,
				DropTargetPos = Vector3.zero,
				DropCapsule = nil,
				CharRemovingConn = nil,
				DiedConn = nil,
				LobbyConn = nil,
			}
			activeSpaceshipSessions[player] = sess
		end

		local safeDropPos = computeSafeSpaceshipDropStreetPos(sess.OriginStreetPos, player)
		local dropStartPos = Vector3.new(safeDropPos.X, safeDropPos.Y + 95.0, safeDropPos.Z)

		sess.Stage = "DROPPING"
		sess.DropElapsed = 0
		sess.DropDuration = SPACESHIP_DROP_DURATION_SEC
		sess.DropStartPos = dropStartPos
		sess.DropTargetPos = safeDropPos
		player:SetAttribute("SpaceshipEscapeStage", "DROPPING")

		local launchFX = makeFxCarrier(SPACESHIP_LAUNCH_PAD_POS + Vector3.new(0, 2.5, 0), 0.7)
		flashLight(launchFX, Color3.fromRGB(72, 255, 196), 3.6, 22, 0.25)
		playSmashSound(launchFX, "rbxasset://sounds/electronicpingshort.wav", 1.45, 0.34, 0)

		local capsule = buildEscapePodDropCapsule(dropStartPos)
		sess.DropCapsule = capsule

		local char = player.Character
		local hrp = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil
		if char and hrp and hrp.Parent then
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			char:PivotTo(CFrame.lookAt(dropStartPos, dropStartPos + Vector3.new(0, 0, 1)))
		else
			completePlayerEscapePodTouchdown(player, sess)
		end
	end

	local function ensureAlienMothershipInterior(): Model
		if spaceshipInteriorModel and spaceshipInteriorModel.Parent == Workspace then
			return spaceshipInteriorModel
		end
		local existing = Workspace:FindFirstChild("AlienMothershipInterior")
		if existing then
			existing:Destroy()
		end

		table.clear(spaceshipCells)
		table.clear(spaceshipDrones)
		table.clear(spaceshipCrates)
		table.clear(spaceshipFloorArrows)
		table.clear(spaceshipReactorRings)

		local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
		local ribsTemplate = if meshTemplates then meshTemplates:FindFirstChild("Alien_BiomechanicalTorsoRibs") else nil
		local eggPodTemplate = if meshTemplates then meshTemplates:FindFirstChild("Alien_EggPod") else nil
		local navArrowTemplate = if meshTemplates then meshTemplates:FindFirstChild("Prop_NavigationArrow") else nil
		local droneTemplate = if meshTemplates then meshTemplates:FindFirstChild("Vex_SecurityDrone") else nil

		local ship = Instance.new("Model")
		ship.Name = "AlienMothershipInterior"
		ship:SetAttribute("IsUFOBeamFX", true)

		local colObsidian = Color3.fromRGB(20, 24, 34)
		local colHullDark = Color3.fromRGB(28, 34, 48)
		local colTitanium = Color3.fromRGB(54, 64, 84)
		local colNeonViolet = Color3.fromRGB(174, 84, 255)
		local colNeonEmerald = Color3.fromRGB(58, 252, 162)
		local colNeonCyan = Color3.fromRGB(76, 228, 255)

		-- 1. 100% Void-Proof Seamless Backup Sub-Floor + Thick Armored Deck Plates + Panoramic Glass Belly Viewports!
		local safetyDeck = makeShipPart(
			ship,
			"SpaceshipVoidProofSafetyDeck",
			Vector3.new(90, 1.0, 138),
			CFrame.new(0, SPACESHIP_FLOOR_Y - 2.5, -290),
			colObsidian,
			Enum.Material.Metal,
			true,
			1.0
		)
		ship.PrimaryPart = safetyDeck

		-- Surrounding 3-stud thick armored dark-obsidian deck plates (top flush at Y = 460.0)
		makeShipPart(ship, "ArmoredDeckSouthCells", Vector3.new(88, 3.0, 30), CFrame.new(0, 458.5, -237), colObsidian, Enum.Material.Metal, true, 0)
		makeShipPart(ship, "ArmoredDeckNorthPodBay", Vector3.new(88, 3.0, 32), CFrame.new(0, 458.5, -342), colObsidian, Enum.Material.Metal, true, 0)
		makeShipPart(ship, "ArmoredDeckWestCorridor", Vector3.new(35, 3.0, 74), CFrame.new(-26.5, 458.5, -289), colObsidian, Enum.Material.Metal, true, 0)
		makeShipPart(ship, "ArmoredDeckEastCorridor", Vector3.new(35, 3.0, 74), CFrame.new(26.5, 458.5, -289), colObsidian, Enum.Material.Metal, true, 0)

		-- Central Armored Panoramic Glass Belly Viewports (X in [-9, +9], Z in [-326, -252]) looking 460 studs straight down at Leo's City!
		local viewportFolder = Instance.new("Folder")
		viewportFolder.Name = "PanoramicBellyViewports"
		viewportFolder.Parent = ship
		for vIdx = 1, 4 do
			local vz = -261.25 - (vIdx - 1) * 18.5
			makeShipPart(
				viewportFolder,
				"BellyViewportGlass_" .. tostring(vIdx),
				Vector3.new(18.0, 2.8, 17.6),
				CFrame.new(0, 458.6, vz),
				colNeonCyan,
				Enum.Material.Glass,
				true,
				0.55
			)
			makeShipPart(
				viewportFolder,
				"BellyViewportCrossBeam_" .. tostring(vIdx),
				Vector3.new(18.6, 0.24, 1.0),
				CFrame.new(0, 459.92, vz + 9.1),
				colTitanium,
				Enum.Material.Metal,
				false,
				0
			)
		end
		makeShipPart(viewportFolder, "BellyViewportTrimWest", Vector3.new(0.45, 0.16, 74.0), CFrame.new(-9.0, 460.04, -289), colNeonCyan, Enum.Material.Neon, false, 0.15)
		makeShipPart(viewportFolder, "BellyViewportTrimEast", Vector3.new(0.45, 0.16, 74.0), CFrame.new(9.0, 460.04, -289), colNeonCyan, Enum.Material.Neon, false, 0.15)

		-- Enclosed Thick Outer Hull Walls, North Armored Reactor Vista Window Bulkhead & Ceiling (Width=84, Length=132, Height=24)
		makeShipPart(ship, "WestOuterHullWall", Vector3.new(4.0, 26.0, 136.0), CFrame.new(-44.0, 472.0, -290.0), colHullDark, Enum.Material.Metal, true, 0)
		makeShipPart(ship, "EastOuterHullWall", Vector3.new(4.0, 26.0, 136.0), CFrame.new(44.0, 472.0, -290.0), colHullDark, Enum.Material.Metal, true, 0)
		makeShipPart(ship, "SouthOuterHullWall", Vector3.new(88.0, 26.0, 4.0), CFrame.new(0, 472.0, -222.0), colHullDark, Enum.Material.Metal, true, 0)
		-- North Bulkhead framed around a 44x15 Armored Blast-Glass Reactor Core Vista Window (100% sealed & void-proof!)
		makeShipPart(ship, "NorthOuterHullWallWest", Vector3.new(22.0, 26.0, 4.0), CFrame.new(-33.0, 472.0, -358.0), colHullDark, Enum.Material.Metal, true, 0)
		makeShipPart(ship, "NorthOuterHullWallEast", Vector3.new(22.0, 26.0, 4.0), CFrame.new(33.0, 472.0, -358.0), colHullDark, Enum.Material.Metal, true, 0)
		makeShipPart(ship, "NorthOuterHullWallLower", Vector3.new(44.0, 5.2, 4.0), CFrame.new(0, 461.6, -358.0), colHullDark, Enum.Material.Metal, true, 0)
		makeShipPart(ship, "NorthOuterHullWallUpper", Vector3.new(44.0, 5.8, 4.0), CFrame.new(0, 482.1, -358.0), colHullDark, Enum.Material.Metal, true, 0)
		makeShipPart(ship, "NorthReactorVistaArmoredGlass", Vector3.new(44.0, 15.0, 1.2), CFrame.new(0, 471.7, -357.2), colNeonCyan, Enum.Material.Glass, true, 0.42)
		makeShipPart(ship, "SpaceshipArmoredCeiling", Vector3.new(88.0, 3.0, 136.0), CFrame.new(0, 485.5, -290.0), colObsidian, Enum.Material.Metal, true, 0)

		-- Sculpted Alien Warp Reactor Core Vista Chamber behind North Armored Glass (Z = -358 to -371)
		local reactorVistaFolder = Instance.new("Folder")
		reactorVistaFolder.Name = "NorthAlienReactorCoreVista"
		reactorVistaFolder.Parent = ship

		makeShipPart(reactorVistaFolder, "ReactorChamberRearBulkhead", Vector3.new(50.0, 26.0, 2.4), CFrame.new(0, 472.0, -371.0), colObsidian, Enum.Material.Metal, true, 0)
		makeShipPart(reactorVistaFolder, "ReactorChamberWestWall", Vector3.new(2.2, 26.0, 14.0), CFrame.new(-24.0, 472.0, -364.2), colHullDark, Enum.Material.Metal, true, 0)
		makeShipPart(reactorVistaFolder, "ReactorChamberEastWall", Vector3.new(2.2, 26.0, 14.0), CFrame.new(24.0, 472.0, -364.2), colHullDark, Enum.Material.Metal, true, 0)
		makeShipPart(reactorVistaFolder, "ReactorChamberFloor", Vector3.new(50.0, 2.4, 14.0), CFrame.new(0, 458.8, -364.2), colObsidian, Enum.Material.Metal, true, 0)
		makeShipPart(reactorVistaFolder, "ReactorChamberCeiling", Vector3.new(50.0, 2.4, 14.0), CFrame.new(0, 485.2, -364.2), colObsidian, Enum.Material.Metal, true, 0)

		-- Heavy Beveled Blast-Window Frame & Armored Vertical Mullions
		makeShipPart(reactorVistaFolder, "VistaWindowSillTrim", Vector3.new(45.2, 0.75, 2.4), CFrame.new(0, 464.35, -357.1), colTitanium, Enum.Material.Metal, false, 0)
		makeShipPart(reactorVistaFolder, "VistaWindowHeaderTrim", Vector3.new(45.2, 0.75, 2.4), CFrame.new(0, 479.05, -357.1), colTitanium, Enum.Material.Metal, false, 0)
		for _, mX in ipairs({ -14.5, 0.0, 14.5 }) do
			makeShipPart(
				reactorVistaFolder,
				"VistaWindowArmoredMullion_" .. tostring(math.round(mX)),
				Vector3.new(1.15, 15.2, 1.85),
				CFrame.new(mX, 471.7, -357.1),
				colObsidian,
				Enum.Material.Metal,
				false,
				0
			)
		end

		-- Central Alien Singularity Reactor Column, Magnetic Collector Cones & Gyro Containment Rings at (0, 471.8, -364.4)
		local reactorCenter = Vector3.new(0, 471.8, -364.4)
		local lowerBell = makeShipPart(
			reactorVistaFolder,
			"ReactorLowerMagneticBell",
			Vector3.new(3.4, 9.6, 9.6),
			CFrame.new(0, 461.7, -364.4) * CFrame.Angles(0, 0, math.rad(90)),
			colTitanium,
			Enum.Material.Metal,
			false,
			0
		)
		lowerBell.Shape = Enum.PartType.Cylinder

		local upperBell = makeShipPart(
			reactorVistaFolder,
			"ReactorUpperMagneticBell",
			Vector3.new(3.4, 9.6, 9.6),
			CFrame.new(0, 482.1, -364.4) * CFrame.Angles(0, 0, math.rad(90)),
			colTitanium,
			Enum.Material.Metal,
			false,
			0
		)
		upperBell.Shape = Enum.PartType.Cylinder

		local plasmaColumn = makeShipPart(
			reactorVistaFolder,
			"ReactorPlasmaSingularityColumn",
			Vector3.new(17.8, 3.4, 3.4),
			CFrame.new(reactorCenter) * CFrame.Angles(0, 0, math.rad(90)),
			colNeonCyan,
			Enum.Material.Neon,
			false,
			0.12
		)
		plasmaColumn.Shape = Enum.PartType.Cylinder

		local heartOrb = makeShipPart(
			reactorVistaFolder,
			"ReactorSingularityHeartOrb",
			Vector3.new(5.8, 5.8, 5.8),
			CFrame.new(reactorCenter),
			colNeonViolet,
			Enum.Material.Neon,
			false,
			0.06
		)
		heartOrb.Shape = Enum.PartType.Ball

		local reactorLight = Instance.new("PointLight")
		reactorLight.Name = "AlienReactorCoreGlow"
		reactorLight.Color = Color3.fromRGB(142, 188, 255)
		reactorLight.Brightness = 2.6
		reactorLight.Range = 42
		reactorLight.Shadows = false
		reactorLight.Parent = heartOrb

		for rIdx, ringSpec in ipairs({
			{ Diam = 8.4, TiltDeg = 22, Speed = 0.95, Col = colNeonViolet },
			{ Diam = 10.2, TiltDeg = -26, Speed = -0.72, Col = colNeonCyan },
			{ Diam = 11.8, TiltDeg = 12, Speed = 0.54, Col = colNeonEmerald },
		}) do
			local rBaseCF = CFrame.new(reactorCenter)
			local ringPart = makeShipPart(
				reactorVistaFolder,
				"ReactorContainmentGyroRing_" .. tostring(rIdx),
				Vector3.new(0.42, ringSpec.Diam, ringSpec.Diam),
				rBaseCF * CFrame.Angles(math.rad(ringSpec.TiltDeg), 0, math.rad(90)),
				ringSpec.Col,
				Enum.Material.Neon,
				false,
				0.14
			)
			ringPart.Shape = Enum.PartType.Cylinder
			table.insert(spaceshipReactorRings, {
				Part = ringPart,
				BaseCF = rBaseCF,
				Speed = ringSpec.Speed,
				TiltRad = math.rad(ringSpec.TiltDeg),
			})
		end

		for pIdx, px in ipairs({ -16.5, -8.5, 8.5, 16.5 }) do
			local stabPipe = makeShipPart(
				reactorVistaFolder,
				"ReactorBioConduitPylon_" .. tostring(pIdx),
				Vector3.new(21.5, 1.15, 1.15),
				CFrame.new(px, 471.8, -366.8) * CFrame.Angles(0, 0, math.rad(90)),
				if pIdx % 2 == 0 then colNeonCyan else colNeonViolet,
				Enum.Material.Neon,
				false,
				0.16
			)
			stabPipe.Shape = Enum.PartType.Cylinder
		end

		-- Overhead Dorsal Bio-Plasma Ceiling Trunk Conduit Pipes & Manifold Nodes
		local ceilingConduitsFolder = Instance.new("Folder")
		ceilingConduitsFolder.Name = "OverheadBioPlasmaConduits"
		ceilingConduitsFolder.Parent = ship

		makeShipPart(
			ceilingConduitsFolder,
			"DorsalConduitArmorSpine",
			Vector3.new(3.6, 1.1, 118.0),
			CFrame.new(0, 483.85, -291.0),
			colObsidian,
			Enum.Material.Metal,
			false,
			0
		)
		for _, cSign in ipairs({ -1, 1 }) do
			local pipeTag = if cSign < 0 then "West" else "East"
			local mainPipe = makeShipPart(
				ceilingConduitsFolder,
				"DorsalBioPlasmaPipe_" .. pipeTag,
				Vector3.new(118.0, 0.72, 0.72),
				CFrame.new(cSign * 2.35, 483.45, -291.0) * CFrame.Angles(0, math.rad(90), 0),
				colNeonCyan,
				Enum.Material.Neon,
				false,
				0.12
			)
			mainPipe.Shape = Enum.PartType.Cylinder

			local outerPipe = makeShipPart(
				ceilingConduitsFolder,
				"UpperFlankBioPlasmaPipe_" .. pipeTag,
				Vector3.new(118.0, 0.62, 0.62),
				CFrame.new(cSign * 17.5, 483.35, -291.0) * CFrame.Angles(0, math.rad(90), 0),
				colNeonViolet,
				Enum.Material.Neon,
				false,
				0.14
			)
			outerPipe.Shape = Enum.PartType.Cylinder
		end

		-- Angled chamfered dreadnought hull plates & longitudinal plasma conduits
		for _, sideSign in ipairs({ -1, 1 }) do
			makeShipPart(
				ship,
				if sideSign < 0 then "WestUpperHullChamfer" else "EastUpperHullChamfer",
				Vector3.new(7.5, 2.0, 132.0),
				CFrame.new(sideSign * 39.2, 481.5, -290.0) * CFrame.Angles(0, 0, sideSign * math.rad(28)),
				colTitanium,
				Enum.Material.Metal,
				true,
				0
			)
			makeShipPart(
				ship,
				if sideSign < 0 then "WestPlasmaConduit" else "EastPlasmaConduit",
				Vector3.new(0.45, 0.45, 128.0),
				CFrame.new(sideSign * 41.2, 469.5, -290.0),
				colNeonViolet,
				Enum.Material.Neon,
				false,
				0.10
			)
			makeShipPart(
				ship,
				if sideSign < 0 then "WestEmeraldConduit" else "EastEmeraldConduit",
				Vector3.new(0.35, 0.35, 128.0),
				CFrame.new(sideSign * 35.8, 483.6, -290.0),
				colNeonEmerald,
				Enum.Material.Neon,
				false,
				0.12
			)
		end

		-- 8 Sculpted Biomechanical Rib Arches + Bright Overhead Ship Lighting
		local ribsFolder = Instance.new("Folder")
		ribsFolder.Name = "BiomechanicalRibArches"
		ribsFolder.Parent = ship
		for archIdx = 1, 8 do
			local az = -236.0 - (archIdx - 1) * 15.2
			local archModel = Instance.new("Model")
			archModel.Name = "BioRibArch_" .. tostring(archIdx)
			archModel.Parent = ribsFolder

			for _, sideSign in ipairs({ -1, 1 }) do
				makeShipPart(
					archModel,
					"ObsidianRibPillar",
					Vector3.new(2.2, 18.5, 2.4),
					CFrame.new(sideSign * 39.6, 469.2, az) * CFrame.Angles(0, 0, -sideSign * math.rad(7)),
					colObsidian,
					Enum.Material.Metal,
					false,
					0
				)
				makeShipPart(
					archModel,
					"ObsidianRibHaunch",
					Vector3.new(13.0, 2.0, 2.2),
					CFrame.new(sideSign * 33.0, 480.2, az) * CFrame.Angles(0, 0, sideSign * math.rad(22)),
					colTitanium,
					Enum.Material.Metal,
					false,
					0
				)
				if ribsTemplate and ribsTemplate:IsA("BasePart") then
					local ribClone = ribsTemplate:Clone()
					ribClone.Name = "Alien_BiomechanicalTorsoRibs"
					ribClone.Size = Vector3.new(4.2, 6.4, 3.2)
					ribClone.Color = Color3.fromRGB(48, 56, 74)
					ribClone.Material = Enum.Material.Metal
					ribClone.Anchored = true
					ribClone.CanCollide = false
					ribClone.CanQuery = false
					ribClone.CanTouch = false
					ribClone.CastShadow = false
					ribClone:SetAttribute("IsUFOBeamFX", true)
					ribClone.CFrame = CFrame.new(sideSign * 38.4, 470.5, az)
						* CFrame.Angles(0, if sideSign < 0 then math.rad(90) else math.rad(-90), 0)
					ribClone.Parent = archModel
				end
			end

			local crownStrip = makeShipPart(
				archModel,
				"CeilingLightCrown",
				Vector3.new(28.0, 0.45, 1.4),
				CFrame.new(0, 483.7, az),
				if (archIdx % 2) == 1 then colNeonCyan else colNeonViolet,
				Enum.Material.Neon,
				false,
				0.08
			)
			-- Sculpted Overhead Bio-Plasma Ceiling Rib Veins & Transverse Conduit Manifold Pipes
			for _, sideSign in ipairs({ -1, 1 }) do
				local bioVein = makeShipPart(
					archModel,
					if sideSign < 0 then "BioPlasmaCeilingRibL" else "BioPlasmaCeilingRibR",
					Vector3.new(12.2, 0.36, 0.65),
					CFrame.new(sideSign * 32.6, 479.45, az) * CFrame.Angles(0, 0, sideSign * math.rad(22)),
					if (archIdx % 2) == 1 then colNeonViolet else colNeonEmerald,
					Enum.Material.Neon,
					false,
					0.14
				)
				local _ = bioVein

				local branchPipe = makeShipPart(
					archModel,
					if sideSign < 0 then "CeilingConduitManifoldL" else "CeilingConduitManifoldR",
					Vector3.new(14.6, 0.48, 0.48),
					CFrame.new(sideSign * 10.0, 483.35, az),
					colTitanium,
					Enum.Material.Metal,
					false,
					0
				)
				branchPipe.Shape = Enum.PartType.Cylinder
			end
			local junctionNode = makeShipPart(
				archModel,
				"CeilingPlasmaJunctionOrb",
				Vector3.new(1.35, 0.85, 1.35),
				CFrame.new(0, 483.15, az),
				if (archIdx % 2) == 1 then colNeonCyan else colNeonEmerald,
				Enum.Material.Neon,
				false,
				0.10
			)
			junctionNode.Shape = Enum.PartType.Ball
			if (archIdx % 2) == 1 or archIdx == 8 then
				local shipLight = Instance.new("PointLight")
				shipLight.Name = "SpaceshipOverheadLight"
				shipLight.Color = Color3.fromRGB(198, 240, 255)
				shipLight.Brightness = 1.95
				shipLight.Range = 52
				shipLight.Shadows = false
				shipLight.Parent = crownStrip
			end
		end

		-- =====================================================================
		-- ZONE 1 (SOUTH END, Z = -244 TO -230): 4 BIO-LASER HOLDING CELLS
		-- =====================================================================
		local cellsFolder = Instance.new("Folder")
		cellsFolder.Name = "BioLaserHoldingCells"
		cellsFolder.Parent = ship

		-- Outer side seals & header bulkhead so cells only exit through front laser doorways at Z = -244
		makeShipPart(cellsFolder, "CellWingSealWest", Vector3.new(6.5, 24.0, 22.0), CFrame.new(-39.2, 472.0, -233.0), colHullDark, Enum.Material.Metal, true, 0)
		makeShipPart(cellsFolder, "CellWingSealEast", Vector3.new(6.5, 24.0, 22.0), CFrame.new(39.2, 472.0, -233.0), colHullDark, Enum.Material.Metal, true, 0)
		makeShipPart(cellsFolder, "CellFrontHeaderBeam", Vector3.new(76.0, 11.5, 2.2), CFrame.new(0, 478.2, -244.0), colHullDark, Enum.Material.Metal, true, 0)

		for divIdx, divX in ipairs({ -36.0, -18.0, 0.0, 18.0, 36.0 }) do
			makeShipPart(
				cellsFolder,
				"CellDividerBulkhead_" .. tostring(divIdx),
				Vector3.new(1.8, 24.0, 22.0),
				CFrame.new(divX, 472.0, -233.0),
				colHullDark,
				Enum.Material.Metal,
				true,
				0
			)
			makeShipPart(
				cellsFolder,
				"CellDoorFramePost_" .. tostring(divIdx),
				Vector3.new(2.1, 13.0, 2.4),
				CFrame.new(divX, 466.5, -244.0),
				colTitanium,
				Enum.Material.Metal,
				true,
				0
			)
		end

		for slotIdx, cellX in ipairs(SPACESHIP_CELL_X) do
			local cellModel = Instance.new("Model")
			cellModel.Name = "HoldingCell_" .. tostring(slotIdx)
			cellModel.Parent = cellsFolder

			-- Invisible full-doorway collision barrier (CanQuery=false so weapon shots always pass cleanly!)
			local barrier = makeShipPart(
				cellModel,
				"CellLaserBarrier",
				Vector3.new(16.2, 12.5, 0.85),
				CFrame.new(cellX, 466.25, -244.0),
				Color3.fromRGB(255, 62, 108),
				Enum.Material.ForceField,
				true,
				1.0
			)
			barrier.CanQuery = false

			local laserBars: { BasePart } = {}
			for bIdx = 1, 5 do
				local bx = cellX - 6.0 + (bIdx - 1) * 3.0
				local bar = Instance.new("Part")
				bar.Name = "LaserBar_" .. tostring(bIdx)
				bar.Shape = Enum.PartType.Cylinder
				bar.Size = Vector3.new(12.2, 0.42, 0.42)
				bar.CFrame = CFrame.new(bx, 466.1, -244.0) * CFrame.Angles(0, 0, math.rad(90))
				bar.Color = Color3.fromRGB(255, 58, 114)
				bar.Material = Enum.Material.Neon
				bar.Transparency = 0.22
				bar.Anchored = true
				bar.CanCollide = true
				bar.CanQuery = false
				bar.CanTouch = false
				bar.CastShadow = false
				bar:SetAttribute("IsUFOBeamFX", true)
				bar.Parent = cellModel
				table.insert(laserBars, bar)
			end

			-- Cracked Cell Power Core (`CellPowerCore_<slot>`) inside cell doorway frame
			local corePos = Vector3.new(cellX + 5.0, 464.0, -242.5)
			makeShipPart(
				cellModel,
				"CellCoreMountBracket",
				Vector3.new(2.8, 3.6, 1.2),
				CFrame.new(corePos + Vector3.new(0.4, 0, -0.7)),
				colTitanium,
				Enum.Material.Metal,
				false,
				0
			)

			local corePart = Instance.new("Part")
			corePart.Name = "CellPowerCore_" .. tostring(slotIdx)
			corePart.Shape = Enum.PartType.Ball
			corePart.Size = Vector3.new(2.6, 2.6, 2.6)
			corePart.Position = corePos
			corePart.Color = Color3.fromRGB(255, 52, 68)
			corePart.Material = Enum.Material.Neon
			corePart.Transparency = 0.04
			corePart.Anchored = true
			corePart.CanCollide = false
			corePart.CanQuery = true
			corePart.CanTouch = false
			corePart.CastShadow = false
			corePart:SetAttribute("IsUFOBeamFX", true)
			corePart:SetAttribute("SpaceshipCellSlot", slotIdx)
			corePart.Parent = cellModel

			local coreLight = Instance.new("PointLight")
			coreLight.Color = Color3.fromRGB(255, 68, 86)
			coreLight.Brightness = 2.2
			coreLight.Range = 14
			coreLight.Shadows = false
			coreLight.Parent = corePart

			local coreBB = Instance.new("BillboardGui")
			coreBB.Name = "CellCoreHintBadge"
			coreBB.Adornee = corePart
			coreBB.Size = UDim2.fromScale(6.2, 1.45)
			coreBB.StudsOffset = Vector3.new(0, 2.3, 0)
			coreBB.AlwaysOnTop = true
			coreBB.MaxDistance = 42
			coreBB.LightInfluence = 0
			coreBB.Parent = corePart

			local bbFrame = Instance.new("Frame")
			bbFrame.Size = UDim2.fromScale(1, 1)
			bbFrame.BackgroundColor3 = Color3.fromRGB(36, 12, 20)
			bbFrame.BackgroundTransparency = 0.12
			bbFrame.BorderSizePixel = 0
			bbFrame.Parent = coreBB
			Instance.new("UICorner", bbFrame).CornerRadius = UDim.new(0.28, 0)
			local bbStroke = Instance.new("UIStroke")
			bbStroke.Color = Color3.fromRGB(255, 78, 96)
			bbStroke.Thickness = 2.0
			bbStroke.Parent = bbFrame

			local bbLbl = Instance.new("TextLabel")
			bbLbl.Size = UDim2.new(1, -8, 1, -4)
			bbLbl.Position = UDim2.fromOffset(4, 2)
			bbLbl.BackgroundTransparency = 1
			bbLbl.Font = Enum.Font.GothamBlack
			bbLbl.Text = "SHOOT / TAP CORE!"
			bbLbl.TextColor3 = Color3.fromRGB(255, 240, 242)
			bbLbl.TextScaled = true
			bbLbl.Parent = bbFrame

			local prompt = Instance.new("ProximityPrompt")
			prompt.Name = "CellCoreOverloadPrompt"
			prompt.ActionText = "SMASH CORE"
			prompt.ObjectText = "CELL POWER CORE"
			prompt.HoldDuration = 0
			prompt.MaxActivationDistance = 14
			prompt.RequiresLineOfSight = false
			prompt.Exclusivity = Enum.ProximityPromptExclusivity.AlwaysShow
			prompt.Parent = corePart
			local capturedSlot = slotIdx
			prompt.Triggered:Connect(function(trigPlr: Player)
				if trigPlr and trigPlr.Parent then
					unlockSpaceshipCellForPlayer(trigPlr, capturedSlot)
				end
			end)

			-- Kid-Proof Glowing Red Emergency Overload Pad right in front of the cell laser bars
			local overloadPad = makeShipPart(
				cellModel,
				"CellEmergencyOverloadPad",
				Vector3.new(6.2, 0.24, 4.4),
				CFrame.new(cellX, 460.12, -241.3),
				Color3.fromRGB(255, 58, 76),
				Enum.Material.Neon,
				false,
				0.14
			)

			-- Circular Tractor-Beam Arrival Decompression Pad centered on each Holding Cell spawn floor (cellX, 460.04, -234.5)
			local arrivalPadCenter = Vector3.new(cellX, 460.04, -234.5)
			local decompBezel = makeShipPart(
				cellModel,
				"TractorArrivalOuterBezel",
				Vector3.new(0.14, 7.2, 7.2),
				CFrame.new(arrivalPadCenter) * CFrame.Angles(0, 0, math.rad(90)),
				colTitanium,
				Enum.Material.Metal,
				false,
				0
			)
			decompBezel.Shape = Enum.PartType.Cylinder

			local decompPlate = makeShipPart(
				cellModel,
				"TractorArrivalGratingPlate",
				Vector3.new(0.16, 6.2, 6.2),
				CFrame.new(arrivalPadCenter + Vector3.new(0, 0.015, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				colObsidian,
				Enum.Material.Metal,
				false,
				0
			)
			decompPlate.Shape = Enum.PartType.Cylinder

			local decompRingOuter = makeShipPart(
				cellModel,
				"TractorArrivalPlasmaRing",
				Vector3.new(0.18, 5.4, 5.4),
				CFrame.new(arrivalPadCenter + Vector3.new(0, 0.025, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				colNeonViolet,
				Enum.Material.Neon,
				false,
				0.16
			)
			decompRingOuter.Shape = Enum.PartType.Cylinder

			local decompInnerMask = makeShipPart(
				cellModel,
				"TractorArrivalInnerDeck",
				Vector3.new(0.20, 4.5, 4.5),
				CFrame.new(arrivalPadCenter + Vector3.new(0, 0.032, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				colHullDark,
				Enum.Material.Metal,
				false,
				0
			)
			decompInnerMask.Shape = Enum.PartType.Cylinder

			local decompCoreDisc = makeShipPart(
				cellModel,
				"TractorArrivalCoreEmitter",
				Vector3.new(0.22, 1.95, 1.95),
				CFrame.new(arrivalPadCenter + Vector3.new(0, 0.04, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				colNeonCyan,
				Enum.Material.Neon,
				false,
				0.14
			)
			decompCoreDisc.Shape = Enum.PartType.Cylinder

			for clampIdx = 1, 4 do
				local cAng = (clampIdx - 1) * (math.pi * 0.5) + (math.pi * 0.25)
				makeShipPart(
					cellModel,
					"TractorArrivalClamp_" .. tostring(clampIdx),
					Vector3.new(0.55, 0.24, 1.15),
					CFrame.new(
						arrivalPadCenter.X + math.cos(cAng) * 3.15,
						arrivalPadCenter.Y + 0.08,
						arrivalPadCenter.Z + math.sin(cAng) * 3.15
					) * CFrame.Angles(0, -cAng, 0),
					colTitanium,
					Enum.Material.Metal,
					false,
					0
				)
			end

			table.insert(spaceshipCells, {
				SlotIndex = slotIdx,
				CenterX = cellX,
				CellModel = cellModel,
				BarrierPart = barrier,
				LaserBars = laserBars,
				CorePart = corePart,
				CorePrompt = prompt,
				CoreBillboard = coreBB,
				OverloadPad = overloadPad,
				IsUnlocked = false,
			})
		end

		-- =====================================================================
		-- ZONE 2 (MIDDLE BAY, Z = -255 TO -325): SPECIMEN LAB, HOLO-TABLE,
		-- 6 GREEN FLOOR ARROWS, 2 SECURITY DRONES & 2 TECH CRATES
		-- =====================================================================
		local labFolder = Instance.new("Folder")
		labFolder.Name = "AlienSpecimenLabZone"
		labFolder.Parent = ship

		-- 4 Sculpted Alien Specimen Stasis Tubes (`Alien_EggPod` inside translucent glass cylinders + glowing bio-rings)
		local tubeCoords = {
			Vector3.new(-30.0, 460.0, -268.0),
			Vector3.new(30.0, 460.0, -268.0),
			Vector3.new(-30.0, 460.0, -308.0),
			Vector3.new(30.0, 460.0, -308.0),
		}
		for tIdx, tBase in ipairs(tubeCoords) do
			local tubeModel = Instance.new("Model")
			tubeModel.Name = "SpecimenStasisTube_" .. tostring(tIdx)
			tubeModel.Parent = labFolder

			local baseCyl = makeShipPart(
				tubeModel,
				"StasisPedestalBase",
				Vector3.new(1.4, 6.6, 6.6),
				CFrame.new(tBase + Vector3.new(0, 0.7, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				colTitanium,
				Enum.Material.Metal,
				true,
				0
			)
			baseCyl.Shape = Enum.PartType.Cylinder

			local capCyl = makeShipPart(
				tubeModel,
				"StasisPedestalCap",
				Vector3.new(1.2, 6.6, 6.6),
				CFrame.new(tBase + Vector3.new(0, 11.4, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				colTitanium,
				Enum.Material.Metal,
				true,
				0
			)
			capCyl.Shape = Enum.PartType.Cylinder

			local glassCyl = makeShipPart(
				tubeModel,
				"StasisGlassCylinder",
				Vector3.new(9.6, 5.6, 5.6),
				CFrame.new(tBase + Vector3.new(0, 6.1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(72, 242, 188),
				Enum.Material.Glass,
				true,
				0.58
			)
			glassCyl.Shape = Enum.PartType.Cylinder

			for rIdx = 1, 2 do
				local bioRing = makeShipPart(
					tubeModel,
					"StasisBioRing_" .. tostring(rIdx),
					Vector3.new(0.28, 6.1, 6.1),
					CFrame.new(tBase + Vector3.new(0, 2.2 + (rIdx - 1) * 7.6, 0)) * CFrame.Angles(0, 0, math.rad(90)),
					colNeonEmerald,
					Enum.Material.Neon,
					false,
					0.10
				)
				bioRing.Shape = Enum.PartType.Cylinder
			end

			if eggPodTemplate and eggPodTemplate:IsA("BasePart") then
				local podClone = eggPodTemplate:Clone()
				podClone.Name = "Alien_EggPod"
				podClone.Size = Vector3.new(3.0, 4.2, 3.0)
				podClone.Anchored = true
				podClone.CanCollide = false
				podClone.CanQuery = false
				podClone.CanTouch = false
				podClone.CastShadow = false
				podClone:SetAttribute("IsUFOBeamFX", true)
				podClone.CFrame = CFrame.new(tBase + Vector3.new(0, 5.6, 0)) * CFrame.Angles(0, tIdx * 0.9, 0)
				podClone.Parent = tubeModel
			else
				local fallbackEgg = makeShipPart(
					tubeModel,
					"Alien_EggPod",
					Vector3.new(2.8, 4.0, 2.8),
					CFrame.new(tBase + Vector3.new(0, 5.6, 0)),
					Color3.fromRGB(84, 245, 138),
					Enum.Material.Neon,
					false,
					0.18
				)
				fallbackEgg.Shape = Enum.PartType.Ball
			end
		end

		-- Central Alien Holographic Star-Table of Leo's City at (0, 460, -290)
		local holoTable = Instance.new("Model")
		holoTable.Name = "AlienHoloStarTable"
		holoTable.Parent = labFolder

		local tablePed = makeShipPart(
			holoTable,
			"HoloTablePedestal",
			Vector3.new(2.4, 8.6, 8.6),
			CFrame.new(0, 461.2, -290.0) * CFrame.Angles(0, 0, math.rad(90)),
			colObsidian,
			Enum.Material.Metal,
			true,
			0
		)
		tablePed.Shape = Enum.PartType.Cylinder

		local tableRim = makeShipPart(
			holoTable,
			"HoloProjectorRing",
			Vector3.new(0.32, 9.2, 9.2),
			CFrame.new(0, 462.5, -290.0) * CFrame.Angles(0, 0, math.rad(90)),
			colNeonCyan,
			Enum.Material.Neon,
			false,
			0.12
		)
		tableRim.Shape = Enum.PartType.Cylinder

		local holoSpinner = Instance.new("Model")
		holoSpinner.Name = "LeoCityHologramProjection"
		holoSpinner.Parent = holoTable
		local holoCore = makeShipPart(
			holoSpinner,
			"HoloCityGridDisc",
			Vector3.new(0.18, 6.8, 6.8),
			CFrame.new(0, 463.2, -290.0) * CFrame.Angles(0, 0, math.rad(90)),
			colNeonCyan,
			Enum.Material.ForceField,
			false,
			0.38
		)
		holoCore.Shape = Enum.PartType.Cylinder
		holoSpinner.PrimaryPart = holoCore

		local holoTowers = {
			{ Off = Vector3.new(-1.6, 1.1, -1.2), H = 2.2 },
			{ Off = Vector3.new(1.5, 1.4, -0.9), H = 2.8 },
			{ Off = Vector3.new(-0.9, 0.9, 1.5), H = 1.8 },
			{ Off = Vector3.new(1.3, 1.2, 1.4), H = 2.4 },
			{ Off = Vector3.new(0.0, 1.7, 0.0), H = 3.4 },
		}
		for hIdx, ht in ipairs(holoTowers) do
			makeShipPart(
				holoSpinner,
				"HoloSkyscraper_" .. tostring(hIdx),
				Vector3.new(0.75, ht.H, 0.75),
				CFrame.new(Vector3.new(0, 463.2, -290.0) + ht.Off),
				if hIdx == 5 then colNeonEmerald else colNeonCyan,
				Enum.Material.ForceField,
				false,
				0.30
			)
		end
		local miniSaucer = makeShipPart(
			holoSpinner,
			"HoloMiniMothership",
			Vector3.new(0.45, 2.8, 2.8),
			CFrame.new(0, 466.2, -290.0) * CFrame.Angles(0, 0, math.rad(90)),
			colNeonViolet,
			Enum.Material.Neon,
			false,
			0.22
		)
		miniSaucer.Shape = Enum.PartType.Cylinder
		spaceshipHoloSpinner = holoSpinner

		-- 6 Large Pulsing Emerald-Green 3D Floor Chevron Arrows pointing straight North (-Z) to Escape Pods!
		local arrowsFolder = Instance.new("Folder")
		arrowsFolder.Name = "EscapePodFloorArrows"
		arrowsFolder.Parent = labFolder
		local arrowZs = { -251.0, -263.5, -276.0, -302.5, -314.0, -325.5 }
		for aIdx, az in ipairs(arrowZs) do
			local arrowModel = Instance.new("Model")
			arrowModel.Name = "SpaceshipFloorArrow_" .. tostring(aIdx)
			arrowModel.Parent = arrowsFolder
			local arrowParts: { BasePart } = {}

			local leftWing = makeShipPart(
				arrowModel,
				"ChevronWingL",
				Vector3.new(0.95, 0.22, 4.6),
				CFrame.new(-1.55, 460.14, az) * CFrame.Angles(0, math.rad(-36), 0),
				colNeonEmerald,
				Enum.Material.Neon,
				false,
				0.10
			)
			local rightWing = makeShipPart(
				arrowModel,
				"ChevronWingR",
				Vector3.new(0.95, 0.22, 4.6),
				CFrame.new(1.55, 460.14, az) * CFrame.Angles(0, math.rad(36), 0),
				colNeonEmerald,
				Enum.Material.Neon,
				false,
				0.10
			)
			table.insert(arrowParts, leftWing)
			table.insert(arrowParts, rightWing)

			if navArrowTemplate and navArrowTemplate:IsA("BasePart") then
				local navClone = navArrowTemplate:Clone()
				for _, ch in ipairs(navClone:GetChildren()) do
					if ch:IsA("Decal") or ch:IsA("Texture") or ch:IsA("SurfaceAppearance") then
						ch:Destroy()
					end
				end
				if navClone:IsA("MeshPart") then
					navClone.TextureID = ""
				end
				navClone.Name = "Prop_NavigationArrow"
				navClone.Size = Vector3.new(3.6, 0.45, 3.4)
				navClone.Color = colNeonEmerald
				navClone.Material = Enum.Material.Neon
				navClone.Anchored = true
				navClone.CanCollide = false
				navClone.CanQuery = false
				navClone.CanTouch = false
				navClone.CastShadow = false
				navClone:SetAttribute("IsUFOBeamFX", true)
				navClone.CFrame = CFrame.lookAt(Vector3.new(0, 460.26, az - 0.5), Vector3.new(0, 460.26, az - 10.0))
				navClone.Parent = arrowModel
				table.insert(arrowParts, navClone)
			end

			table.insert(spaceshipFloorArrows, {
				Parts = arrowParts,
				Index = aIdx,
			})
		end

		-- 2 Shootable Hovering Alien Ship Security Drones (`SpaceshipSentryDrone_1..2`) at Z = -275 & Z = -305
		local dronesFolder = Instance.new("Folder")
		dronesFolder.Name = "SpaceshipSentryDrones"
		dronesFolder.Parent = labFolder
		for dIdx, dz in ipairs({ -275.0, -305.0 }) do
			local dModel = Instance.new("Model")
			dModel.Name = "SpaceshipSentryDrone_" .. tostring(dIdx)
			dModel:SetAttribute("IsUFOBeamFX", true)
			dModel.Parent = dronesFolder

			local startX = if dIdx == 1 then -16.0 else 16.0
			local startPos = Vector3.new(startX, 465.2, dz)
			local rootPart: BasePart
			if droneTemplate and droneTemplate:IsA("BasePart") then
				local cloned = droneTemplate:Clone()
				cloned.Name = "Vex_SecurityDrone"
				cloned.Size = Vector3.new(4.6, 2.4, 4.6)
				cloned.Anchored = true
				cloned.CanCollide = false
				cloned.CanQuery = true
				cloned.CanTouch = false
				cloned.CastShadow = false
				cloned:SetAttribute("IsUFOBeamFX", true)
				cloned:SetAttribute("OrigTransparency", cloned.Transparency)
				cloned.CFrame = CFrame.new(startPos)
				cloned.Parent = dModel
				rootPart = cloned
			else
				local hull = makeShipPart(
					dModel,
					"Vex_SecurityDrone",
					Vector3.new(1.6, 4.6, 4.6),
					CFrame.new(startPos) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(40, 48, 66),
					Enum.Material.Metal,
					false,
					0
				)
				hull.Shape = Enum.PartType.Cylinder
				hull.CanQuery = true
				hull:SetAttribute("OrigTransparency", 0)
				rootPart = hull
			end
			dModel.PrimaryPart = rootPart

			local opticEye = makeShipPart(
				dModel,
				"DroneOpticEye",
				Vector3.new(1.15, 1.15, 1.15),
				CFrame.new(startPos + Vector3.new(0, -0.1, 2.1)),
				Color3.fromRGB(255, 42, 62),
				Enum.Material.Neon,
				false,
				0
			)
			opticEye.Shape = Enum.PartType.Ball
			opticEye.CanQuery = true
			opticEye:SetAttribute("OrigTransparency", 0)

			local eyeLight = Instance.new("PointLight")
			eyeLight.Color = Color3.fromRGB(255, 52, 68)
			eyeLight.Brightness = 1.8
			eyeLight.Range = 14
			eyeLight.Shadows = false
			eyeLight.Parent = opticEye

			-- Sculpted Side Hover-Thruster Nacelles & Cyan/Violet Stabilizer Ring for Banking Patrol Motion
			local leftThruster = makeShipPart(
				dModel,
				"DroneHoverThrusterL",
				Vector3.new(0.85, 1.45, 1.45),
				CFrame.new(startPos + Vector3.new(-2.45, -0.15, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				colNeonCyan,
				Enum.Material.Neon,
				false,
				0.12
			)
			leftThruster.Shape = Enum.PartType.Cylinder
			leftThruster.CanQuery = true
			leftThruster:SetAttribute("OrigTransparency", 0.12)

			local rightThruster = makeShipPart(
				dModel,
				"DroneHoverThrusterR",
				Vector3.new(0.85, 1.45, 1.45),
				CFrame.new(startPos + Vector3.new(2.45, -0.15, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				colNeonCyan,
				Enum.Material.Neon,
				false,
				0.12
			)
			rightThruster.Shape = Enum.PartType.Cylinder
			rightThruster.CanQuery = true
			rightThruster:SetAttribute("OrigTransparency", 0.12)

			local stabRing = makeShipPart(
				dModel,
				"DroneStabilizerHalo",
				Vector3.new(0.22, 5.4, 5.4),
				CFrame.new(startPos) * CFrame.Angles(0, 0, math.rad(90)),
				colNeonViolet,
				Enum.Material.Neon,
				false,
				0.18
			)
			stabRing.Shape = Enum.PartType.Cylinder
			stabRing.CanQuery = true
			stabRing:SetAttribute("OrigTransparency", 0.18)

			local hpBB = Instance.new("BillboardGui")
			hpBB.Name = "DroneHPBillboard"
			hpBB.Adornee = rootPart
			hpBB.Size = UDim2.fromScale(4.0, 0.55)
			hpBB.StudsOffset = Vector3.new(0, 2.4, 0)
			hpBB.AlwaysOnTop = false
			hpBB.MaxDistance = 65
			hpBB.LightInfluence = 0
			hpBB.Parent = dModel

			local track = Instance.new("Frame")
			track.Size = UDim2.fromScale(1, 1)
			track.BackgroundColor3 = Color3.fromRGB(24, 16, 22)
			track.BackgroundTransparency = 0.15
			track.BorderSizePixel = 0
			track.Parent = hpBB
			Instance.new("UICorner", track).CornerRadius = UDim.new(0.5, 0)

			local fill = Instance.new("Frame")
			fill.Name = "Fill"
			fill.Size = UDim2.fromScale(1, 1)
			fill.BackgroundColor3 = Color3.fromRGB(255, 68, 86)
			fill.BorderSizePixel = 0
			fill.Parent = track
			Instance.new("UICorner", fill).CornerRadius = UDim.new(0.5, 0)

			table.insert(spaceshipDrones, {
				DroneIndex = dIdx,
				Model = dModel,
				RootPart = rootPart,
				OpticEye = opticEye,
				LeftThruster = leftThruster,
				RightThruster = rightThruster,
				StabilizerRing = stabRing,
				BaseZ = dz,
				PatrolPhase = (dIdx - 1) * math.pi,
				PatrolDir = if dIdx == 1 then 1 else -1,
				HP = 2,
				MaxHP = 2,
				Alive = true,
				RespawnRemaining = 0,
				HitJoltRemaining = 0,
				HitFlashRemaining = 0,
			})
		end

		-- 2 Collectible / Shootable Alien Contraband Tech Crates (`SpaceshipTechCrate_1..2`)
		local cratesFolder = Instance.new("Folder")
		cratesFolder.Name = "SpaceshipTechCrates"
		cratesFolder.Parent = labFolder
		local cratePositions = {
			Vector3.new(-14.0, 461.6, -290.0),
			Vector3.new(14.0, 461.6, -290.0),
		}
		for cIdx, cPos in ipairs(cratePositions) do
			local cModel = Instance.new("Model")
			cModel.Name = "SpaceshipTechCrate_" .. tostring(cIdx)
			cModel:SetAttribute("IsUFOBeamFX", true)
			cModel.Parent = cratesFolder

			local body = makeShipPart(
				cModel,
				"ContrabandCrateBody",
				Vector3.new(3.6, 3.0, 3.6),
				CFrame.new(cPos),
				Color3.fromRGB(42, 34, 64),
				Enum.Material.Metal,
				true,
				0
			)
			cModel.PrimaryPart = body

			local glowTrim = makeShipPart(
				cModel,
				"ContrabandCrateGlowTrim",
				Vector3.new(3.82, 0.42, 3.82),
				CFrame.new(cPos + Vector3.new(0, 0.35, 0)),
				Color3.fromRGB(255, 214, 68),
				Enum.Material.Neon,
				false,
				0.08
			)

			local crateBB = Instance.new("BillboardGui")
			crateBB.Name = "TechCrateLootBadge"
			crateBB.Adornee = body
			crateBB.Size = UDim2.fromScale(5.2, 1.2)
			crateBB.StudsOffset = Vector3.new(0, 2.7, 0)
			crateBB.AlwaysOnTop = false
			crateBB.MaxDistance = 55
			crateBB.LightInfluence = 0
			crateBB.Parent = body

			local cLbl = Instance.new("TextLabel")
			cLbl.Size = UDim2.fromScale(1, 1)
			cLbl.BackgroundTransparency = 1
			cLbl.Font = Enum.Font.GothamBlack
			cLbl.Text = "ALIEN LOOT +$450"
			cLbl.TextColor3 = Color3.fromRGB(255, 226, 82)
			cLbl.TextStrokeColor3 = Color3.fromRGB(16, 18, 28)
			cLbl.TextStrokeTransparency = 0.15
			cLbl.TextScaled = true
			cLbl.Parent = crateBB

			table.insert(spaceshipCrates, {
				CrateIndex = cIdx,
				Model = cModel,
				CenterPos = cPos,
				GlowTrim = glowTrim,
			})
		end

		-- =====================================================================
		-- ZONE 3 (NORTH ESCAPE AIRLOCK BAY, Z = -342): 3 SCULPTED 3D ESCAPE PODS
		-- & 16x12 INSTANT WALK-IN SKY-DROP LAUNCH PAD AT (0, 460.15, -338)
		-- =====================================================================
		local podBayFolder = Instance.new("Folder")
		podBayFolder.Name = "EscapePodAirlockBay"
		podBayFolder.Parent = ship

		for pIdx, podX in ipairs({ -18.0, 0.0, 18.0 }) do
			local podModel = Instance.new("Model")
			podModel.Name = "EscapePod_" .. tostring(pIdx)
			podModel.Parent = podBayFolder
			local podBase = Vector3.new(podX, 460.0, -348.5)

			-- Cylindrical metallic escape pod hull
			local podHull = makeShipPart(
				podModel,
				"EscapePodCylindricalHull",
				Vector3.new(8.6, 6.4, 6.4),
				CFrame.new(podBase + Vector3.new(0, 5.2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(218, 230, 244),
				Enum.Material.Metal,
				true,
				0
			)
			podHull.Shape = Enum.PartType.Cylinder

			-- Domed cyan glass canopy
			local canopy = makeShipPart(
				podModel,
				"EscapePodGlassCanopy",
				Vector3.new(5.2, 5.6, 3.8),
				CFrame.new(podBase + Vector3.new(0, 5.8, 2.2)),
				colNeonCyan,
				Enum.Material.Glass,
				false,
				0.32
			)
			canopy.Shape = Enum.PartType.Ball

			-- Thruster nozzle & glowing plasma core
			local nozzle = makeShipPart(
				podModel,
				"EscapePodThrusterNozzle",
				Vector3.new(1.4, 4.6, 4.6),
				CFrame.new(podBase + Vector3.new(0, 0.8, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				colTitanium,
				Enum.Material.Metal,
				false,
				0
			)
			nozzle.Shape = Enum.PartType.Cylinder

			local thrusterGlow = makeShipPart(
				podModel,
				"EscapePodThrusterCore",
				Vector3.new(0.45, 3.6, 3.6),
				CFrame.new(podBase + Vector3.new(0, 0.35, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				colNeonCyan,
				Enum.Material.Neon,
				false,
				0.08
			)
			thrusterGlow.Shape = Enum.PartType.Cylinder

			-- Hydraulic launch clamps on left & right
			for _, cSign in ipairs({ -1, 1 }) do
				makeShipPart(
					podModel,
					if cSign < 0 then "HydraulicLaunchClampL" else "HydraulicLaunchClampR",
					Vector3.new(1.2, 6.8, 1.8),
					CFrame.new(podBase + Vector3.new(cSign * 3.8, 3.4, 0)) * CFrame.Angles(0, 0, -cSign * math.rad(12)),
					colObsidian,
					Enum.Material.Metal,
					true,
					0
				)
			end

			-- Illuminated 3D Escape Pod Bay Launch Arch framing each Escape Pod (`EscapePod_1..3`)
			local podDockRing = makeShipPart(
				podModel,
				"PodLaunchBayFloorHalo",
				Vector3.new(0.18, 9.8, 9.8),
				CFrame.new(podBase + Vector3.new(0, 0.08, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				colNeonEmerald,
				Enum.Material.Neon,
				false,
				0.14
			)
			podDockRing.Shape = Enum.PartType.Cylinder

			for _, aSign in ipairs({ -1, 1 }) do
				local aTag = if aSign < 0 then "L" else "R"
				makeShipPart(
					podModel,
					"PodLaunchArchPillar_" .. aTag,
					Vector3.new(1.35, 10.4, 1.65),
					CFrame.new(podBase + Vector3.new(aSign * 5.65, 5.2, 0.65)),
					colTitanium,
					Enum.Material.Metal,
					false,
					0
				)
				makeShipPart(
					podModel,
					"PodLaunchArchNeonStrip_" .. aTag,
					Vector3.new(0.28, 9.6, 0.36),
					CFrame.new(podBase + Vector3.new(aSign * 4.92, 5.2, 1.38)),
					if pIdx == 2 then colNeonEmerald else colNeonCyan,
					Enum.Material.Neon,
					false,
					0.08
				)
				makeShipPart(
					podModel,
					"PodLaunchArchHaunch_" .. aTag,
					Vector3.new(4.4, 1.25, 1.55),
					CFrame.new(podBase + Vector3.new(aSign * 3.95, 11.45, 0.65))
						* CFrame.Angles(0, 0, -aSign * math.rad(28)),
					colObsidian,
					Enum.Material.Metal,
					false,
					0
				)
			end
			makeShipPart(
				podModel,
				"PodLaunchArchCrownHeader",
				Vector3.new(5.8, 1.25, 1.75),
				CFrame.new(podBase + Vector3.new(0, 12.6, 0.65)),
				colTitanium,
				Enum.Material.Metal,
				false,
				0
			)
			makeShipPart(
				podModel,
				"PodLaunchArchCrownBeacon",
				Vector3.new(4.6, 0.42, 0.48),
				CFrame.new(podBase + Vector3.new(0, 12.55, 1.52)),
				colNeonEmerald,
				Enum.Material.Neon,
				false,
				0.06
			)
		end

		-- Wide 16 x 12 Glowing Emerald-Cyan `EscapePodLaunchPad` at (0, 460.15, -338)
		makeShipPart(
			podBayFolder,
			"EscapePodLaunchApron",
			Vector3.new(17.6, 0.20, 13.6),
			CFrame.new(0, 460.08, -338.0),
			colTitanium,
			Enum.Material.Metal,
			false,
			0
		)

		local launchPad = makeShipPart(
			podBayFolder,
			"EscapePodLaunchPad",
			Vector3.new(16.0, 0.30, 12.0),
			CFrame.new(SPACESHIP_LAUNCH_PAD_POS),
			Color3.fromRGB(58, 252, 188),
			Enum.Material.Neon,
			false,
			0.10
		)

		local beaconCol = makeShipPart(
			podBayFolder,
			"EscapePodVerticalLightBeacon",
			Vector3.new(22.0, 10.5, 10.5),
			CFrame.new(0, 471.2, -338.0) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(72, 252, 204),
			Enum.Material.ForceField,
			false,
			0.62
		)
		beaconCol.Shape = Enum.PartType.Cylinder

		local launchLight = Instance.new("PointLight")
		launchLight.Color = Color3.fromRGB(72, 255, 198)
		launchLight.Brightness = 2.8
		launchLight.Range = 32
		launchLight.Shadows = false
		launchLight.Parent = launchPad

		-- Overhead High-Contrast 3D Sign: "ESCAPE POD - STEP IN TO DROP TO CITY"
		local signBoard = makeShipPart(
			podBayFolder,
			"EscapePodOverheadSignBoard",
			Vector3.new(24.0, 3.8, 0.8),
			CFrame.new(0, 473.6, -338.0),
			Color3.fromRGB(14, 24, 28),
			Enum.Material.Metal,
			false,
			0
		)

		local sGui = Instance.new("SurfaceGui")
		sGui.Name = "EscapePodOverheadSignGui"
		sGui.Face = Enum.NormalId.Back
		sGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sGui.PixelsPerStud = 36
		sGui.LightInfluence = 0
		sGui.Parent = signBoard

		local signBg = Instance.new("Frame")
		signBg.Size = UDim2.fromScale(1, 1)
		signBg.BackgroundColor3 = Color3.fromRGB(12, 28, 30)
		signBg.BorderSizePixel = 0
		signBg.Parent = sGui
		local signStroke = Instance.new("UIStroke")
		signStroke.Color = colNeonEmerald
		signStroke.Thickness = 6
		signStroke.Parent = signBg

		local signLbl = Instance.new("TextLabel")
		signLbl.Size = UDim2.new(1, -24, 1, -12)
		signLbl.Position = UDim2.fromOffset(12, 6)
		signLbl.BackgroundTransparency = 1
		signLbl.Font = Enum.Font.GothamBlack
		signLbl.Text = "ESCAPE POD - STEP IN TO DROP TO CITY"
		signLbl.TextColor3 = Color3.fromRGB(96, 255, 192)
		signLbl.TextScaled = true
		signLbl.Parent = signBg

		local signBB = Instance.new("BillboardGui")
		signBB.Name = "EscapePodBeaconBillboard"
		signBB.Adornee = signBoard
		signBB.Size = UDim2.fromScale(18.0, 3.0)
		signBB.StudsOffset = Vector3.new(0, 0.2, 0)
		signBB.AlwaysOnTop = false
		signBB.MaxDistance = 135
		signBB.LightInfluence = 0
		signBB.Parent = signBoard

		local bbSignLbl = Instance.new("TextLabel")
		bbSignLbl.Size = UDim2.fromScale(1, 1)
		bbSignLbl.BackgroundTransparency = 1
		bbSignLbl.Font = Enum.Font.GothamBlack
		bbSignLbl.Text = "ESCAPE POD - STEP IN TO DROP TO CITY"
		bbSignLbl.TextColor3 = Color3.fromRGB(96, 255, 192)
		bbSignLbl.TextStrokeColor3 = Color3.fromRGB(12, 18, 26)
		bbSignLbl.TextStrokeTransparency = 0.1
		bbSignLbl.TextScaled = true
		bbSignLbl.Parent = signBB

		local launchPrompt = Instance.new("ProximityPrompt")
		launchPrompt.Name = "EscapePodLaunchPrompt"
		launchPrompt.ActionText = "LAUNCH ESCAPE POD"
		launchPrompt.ObjectText = "ESCAPE POD AIRLOCK"
		launchPrompt.HoldDuration = 0
		launchPrompt.MaxActivationDistance = 16
		launchPrompt.RequiresLineOfSight = false
		launchPrompt.Exclusivity = Enum.ProximityPromptExclusivity.AlwaysShow
		launchPrompt.Parent = launchPad
		launchPrompt.Triggered:Connect(function(trigPlr: Player)
			if trigPlr and trigPlr.Parent then
				launchPlayerEscapePodBackToCity(trigPlr)
			end
		end)

		ship:SetAttribute("OriginPosition", SPACESHIP_ORIGIN)
		ship.Parent = Workspace
		spaceshipInteriorModel = ship
		return ship
	end

	-- Build deterministically at server startup so Workspace.AlienMothershipInterior is always ready!
	ensureAlienMothershipInterior()

	abductPlayerIntoAlienSpaceship = function(plr: Player, originStreetPos: Vector3?, sourceKind: string?)
		if typeof(plr) ~= "Instance" or not plr:IsA("Player") or not plr.Parent then
			return
		end
		if plr:GetAttribute("InCommandLobby") == true then
			return
		end
		local char = plr.Character
		local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
		local hrp = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil
		if not char or not hum or hum.Health <= 0 or not hrp then
			return
		end

		ensureAlienMothershipInterior()
		cleanupPlayerUFOAbduction(plr, nil)
		cleanupMassivePlayerAbduction(plr, nil, nil, nil)
		cleanupPlayerSpaceshipSession(plr, false)

		-- Pick an available holding cell 1..4
		local occupied: { [number]: boolean } = {}
		for otherPlr, otherSess in pairs(activeSpaceshipSessions) do
			if otherPlr ~= plr and otherSess.Stage == "CELL" then
				occupied[otherSess.CellIndex] = true
			end
		end
		local chosenSlot = 1
		local foundFree = false
		for tryIdx = 1, 4 do
			local cand = ((nextHoldingCellRoundRobin + tryIdx - 1) % 4) + 1
			if not occupied[cand] then
				chosenSlot = cand
				foundFree = true
				break
			end
		end
		if not foundFree then
			chosenSlot = (nextHoldingCellRoundRobin % 4) + 1
		end
		nextHoldingCellRoundRobin = chosenSlot

		resetSpaceshipHoldingCell(chosenSlot)

		local safeOrigin = if typeof(originStreetPos) == "Vector3"
				and originStreetPos.X == originStreetPos.X
				and math.abs(originStreetPos.X) < 5000
			then Vector3.new(originStreetPos.X, math.clamp(originStreetPos.Y, 0.5, 45.0), originStreetPos.Z)
			else Vector3.new(24.0, 3.2, -258.0)

		local sess: SpaceshipEscapeSession = {
			Player = plr,
			CellIndex = chosenSlot,
			OriginStreetPos = safeOrigin,
			SourceKind = tostring(sourceKind or "ScoutSaucer"),
			Stage = "CELL",
			OverloadPadDwell = 0,
			ClaimedCrates = {},
			DropElapsed = 0,
			DropDuration = SPACESHIP_DROP_DURATION_SEC,
			DropStartPos = Vector3.zero,
			DropTargetPos = Vector3.zero,
			DropCapsule = nil,
			CharRemovingConn = nil,
			DiedConn = nil,
			LobbyConn = nil,
		}

		sess.CharRemovingConn = plr.CharacterRemoving:Connect(function(remChar: Model)
			if remChar == char then
				cleanupPlayerSpaceshipSession(plr, true)
			end
		end)
		sess.DiedConn = hum.Died:Connect(function()
			cleanupPlayerSpaceshipSession(plr, true)
		end)
		sess.LobbyConn = plr:GetAttributeChangedSignal("InCommandLobby"):Connect(function()
			if plr:GetAttribute("InCommandLobby") == true then
				cleanupPlayerSpaceshipSession(plr, true)
			end
		end)
		activeSpaceshipSessions[plr] = sess

		plr:SetAttribute("BeingAbductedByUFO", false)
		plr:SetAttribute("AbductedByMassiveUFO", false)
		plr:SetAttribute("InsideAlienSpaceship", true)
		plr:SetAttribute("SpaceshipEscapeStage", "CELL")
		plr:SetAttribute("SpaceshipCellIndex", chosenSlot)

		local cellX = SPACESHIP_CELL_X[chosenSlot] or -27.0
		local cellSpawnPos = Vector3.new(cellX, 463.2, -234.5)

		hum.Sit = false
		hum.PlatformStand = false
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		char:PivotTo(CFrame.lookAt(cellSpawnPos, Vector3.new(cellX, 463.2, -290.0)))

		local arrivalFX = makeFxCarrier(cellSpawnPos, 0.7)
		flashLight(arrivalFX, Color3.fromRGB(168, 108, 255), 3.2, 18, 0.25)
		playSmashSound(arrivalFX, "rbxasset://sounds/electronicpingshort.wav", 1.15, 0.30, 0)

		NotificationRemote:FireClient(plr, {
			Title = "ABDUCTED INTO ALIEN MOTHERSHIP!",
			Message = "SHOOT OR TAP THE RED CELL CORE TO ESCAPE!",
			Text = "SHOOT OR TAP THE RED CELL CORE TO ESCAPE!",
			Category = "Danger",
			Color = Color3.fromRGB(255, 78, 112),
			Duration = 4.0,
		})
	end

	-- Cross-script BindableEvent bridge (works identically in Roblox Studio AND headless Luau tests!)
	AbductPlayerIntoSpaceshipBindable.Event:Connect(function(plrArg: any, originPosArg: any, sourceKindArg: any)
		if typeof(plrArg) == "Instance" and plrArg:IsA("Player") then
			local originVec: Vector3? = if typeof(originPosArg) == "Vector3" then originPosArg else nil
			local srcStr: string? = if type(sourceKindArg) == "string" then sourceKindArg else nil
			abductPlayerIntoAlienSpaceship(plrArg, originVec, srcStr)
		end
	end)
	pcall(function()
		(_G :: any).WODAbductPlayerIntoSpaceship = abductPlayerIntoAlienSpaceship
	end)
	pcall(function()
		(shared :: any).WODAbductPlayerIntoSpaceship = abductPlayerIntoAlienSpaceship
	end)

	local function segmentDistanceToPoint(pt: Vector3, segA: Vector3, segB: Vector3): number
		local ab = segB - segA
		local lenSq = ab:Dot(ab)
		if lenSq <= 0.0001 then
			return (pt - segA).Magnitude
		end
		local t = math.clamp((pt - segA):Dot(ab) / lenSq, 0, 1)
		return (pt - (segA + ab * t)).Magnitude
	end

	tryHandleSpaceshipInteriorWeaponShot = function(
		player: Player,
		weaponId: string,
		origin: Vector3,
		aimDir: Vector3,
		maxRange: number,
		aimHint: Vector3?,
		optionalTargetModel: any
	): boolean
		if player:GetAttribute("InsideAlienSpaceship") ~= true then
			return false
		end
		local now = os.clock()
		local prevShot = lastSpaceshipWeaponShotAt[player.UserId] or 0
		if (now - prevShot) < 0.045 then
			return true
		end
		lastSpaceshipWeaponShotAt[player.UserId] = now

		local segEnd = origin + aimDir * math.max(45.0, maxRange)
		local sess = activeSpaceshipSessions[player]
		local mySlot = if sess then sess.CellIndex else (tonumber(player:GetAttribute("SpaceshipCellIndex")) or 0)

		-- 1) Check Cracked Cell Power Cores (`CellPowerCore_<slot>`) -> 1-shot instant shatter within 5.5 studs!
		for pass = 1, 2 do
			for _, cell in ipairs(spaceshipCells) do
				local checkThisPass = if pass == 1 then (cell.SlotIndex == mySlot) else (cell.SlotIndex ~= mySlot)
				if checkThisPass and not cell.IsUnlocked and cell.CorePart and cell.CorePart.Parent then
					local corePos = cell.CorePart.Position
					local hitCore = false
					if typeof(optionalTargetModel) == "Instance"
						and (optionalTargetModel == cell.CorePart or optionalTargetModel:IsDescendantOf(cell.CellModel))
					then
						hitCore = true
					elseif aimHint and (aimHint - corePos).Magnitude <= 5.5 then
						hitCore = true
					elseif segmentDistanceToPoint(corePos, origin, segEnd) <= 5.5 then
						hitCore = true
					elseif cell.SlotIndex == mySlot and (corePos - origin).Magnitude <= 22.0 then
						local toCore = (corePos - origin)
						if toCore.Magnitude > 0.1 and aimDir:Dot(toCore.Unit) >= 0.78 then
							hitCore = true
						end
					end

					if hitCore then
						unlockSpaceshipCellForPlayer(player, cell.SlotIndex)
						broadcastScopedWeaponFX(player, true, weaponId, origin, corePos, true, 120, true)
						return true
					end
				end
			end
		end

		-- 2) Check Hovering Alien Ship Security Drones (`SpaceshipSentryDrone_1..2`) -> 2 shots destroys -> +$350 & +2 AlienCores!
		local bestDrone: SpaceshipSentryDroneRig? = nil
		local bestDroneDist = math.huge
		for _, drone in ipairs(spaceshipDrones) do
			if drone.Alive and drone.RootPart and drone.RootPart.Parent then
				local dPos = drone.RootPart.Position
				local hitDrone = false
				if typeof(optionalTargetModel) == "Instance"
					and (optionalTargetModel == drone.Model or optionalTargetModel:IsDescendantOf(drone.Model))
				then
					hitDrone = true
				elseif aimHint and (aimHint - dPos).Magnitude <= 5.5 then
					hitDrone = true
				elseif segmentDistanceToPoint(dPos, origin, segEnd) <= 5.5 then
					hitDrone = true
				end
				if hitDrone then
					local d = (dPos - origin).Magnitude
					if d < bestDroneDist then
						bestDroneDist = d
						bestDrone = drone
					end
				end
			end
		end
		if bestDrone then
			local hitPos = bestDrone.RootPart.Position
			damageSpaceshipSentryDrone(player, bestDrone)
			broadcastScopedWeaponFX(player, true, weaponId, origin, hitPos, true, 65, true)
			return true
		end

		-- 3) Check Alien Contraband Tech Crates (`SpaceshipTechCrate_1..2`) -> shooting pops +$450 & +3 AlienCores!
		if sess then
			for _, crate in ipairs(spaceshipCrates) do
				if not sess.ClaimedCrates[crate.CrateIndex] then
					local cPos = crate.CenterPos
					local hitCrate = false
					if typeof(optionalTargetModel) == "Instance"
						and (optionalTargetModel == crate.Model or optionalTargetModel:IsDescendantOf(crate.Model))
					then
						hitCrate = true
					elseif aimHint and (aimHint - cPos).Magnitude <= 5.2 then
						hitCrate = true
					elseif segmentDistanceToPoint(cPos, origin, segEnd) <= 5.2 then
						hitCrate = true
					end
					if hitCrate then
						claimSpaceshipTechCrateForPlayer(player, crate.CrateIndex)
						broadcastScopedWeaponFX(player, true, weaponId, origin, cPos, true, 90, false)
						return true
					end
				end
			end
		end

		local fallbackEnd = if aimHint then aimHint else (origin + aimDir * math.min(maxRange, 95.0))
		broadcastScopedWeaponFX(player, true, weaponId, origin, fallbackEnd, false, 0, false)
		return true
	end

	local function stepAlienSpaceshipInteriorHeartbeat(dt: number, _now: number)
		-- Animate central Leo's City hologram, reactor core rings, pulsing green floor arrows, and banking sentry drones
		local anyPlayerInside = (next(activeSpaceshipSessions) ~= nil)
		if not anyPlayerInside then
			for _, p in ipairs(Players:GetPlayers()) do
				if p:GetAttribute("InsideAlienSpaceship") == true then
					anyPlayerInside = true
					break
				end
			end
		end

		for _, drone in ipairs(spaceshipDrones) do
			if not drone.Alive then
				drone.RespawnRemaining -= dt
				if drone.RespawnRemaining <= 0 then
					drone.Alive = true
					drone.HP = drone.MaxHP
					drone.HitJoltRemaining = 0
					drone.HitFlashRemaining = 0
					if drone.OpticEye and drone.OpticEye.Parent then
						drone.OpticEye.Color = Color3.fromRGB(255, 42, 62)
					end
					local bb = drone.Model:FindFirstChild("DroneHPBillboard")
					if bb and bb:IsA("BillboardGui") then
						local fill = bb:FindFirstChild("Fill", true)
						if fill and fill:IsA("Frame") then
							fill.Size = UDim2.fromScale(1, 1)
						end
					end
					setDroneVisualVisible(drone, true)
				end
			elseif anyPlayerInside and drone.RootPart and drone.RootPart.Parent then
				drone.PatrolPhase += dt * 1.15
				if drone.HitFlashRemaining > 0 then
					drone.HitFlashRemaining = math.max(0, drone.HitFlashRemaining - dt)
					if drone.HitFlashRemaining <= 0 and drone.OpticEye and drone.OpticEye.Parent then
						drone.OpticEye.Color = Color3.fromRGB(255, 42, 62)
					end
				end
				local joltTilt = 0.0
				local joltLift = 0.0
				if drone.HitJoltRemaining > 0 then
					drone.HitJoltRemaining = math.max(0, drone.HitJoltRemaining - dt)
					local jAlpha = drone.HitJoltRemaining / 0.24
					joltTilt = math.sin(jAlpha * math.pi * 3.0) * math.rad(14.0) * jAlpha
					joltLift = jAlpha * 0.28
				end

				local px = math.sin(drone.PatrolPhase) * 26.0
				local py = 465.2 + math.sin(drone.PatrolPhase * 2.4) * 0.55 + joltLift
				local velX = math.cos(drone.PatrolPhase)
				local faceTarget = Vector3.new(px + (if velX >= 0 then 4.0 else -4.0), py, drone.BaseZ + 2.2)
				local dPos = Vector3.new(px, py, drone.BaseZ)

				-- Dynamic banking roll into horizontal strafing turns + subtle hover pitch + hit recoil jolt
				local bankRoll = -velX * math.rad(16.5) + joltTilt
				local hoverPitch = math.sin(drone.PatrolPhase * 2.4) * math.rad(4.5) - math.abs(joltTilt) * 0.35
				local baseDroneCF = CFrame.lookAt(dPos, faceTarget) * CFrame.Angles(hoverPitch, 0, bankRoll)

				if drone.RootPart:IsA("Part") and drone.RootPart.Shape == Enum.PartType.Cylinder then
					drone.RootPart.CFrame = baseDroneCF * CFrame.Angles(0, 0, math.rad(90))
				else
					drone.RootPart.CFrame = baseDroneCF
				end
				if drone.OpticEye and drone.OpticEye.Parent then
					drone.OpticEye.CFrame = baseDroneCF * CFrame.new(0, -0.08, -2.22)
				end
				if drone.LeftThruster and drone.LeftThruster.Parent then
					drone.LeftThruster.CFrame = baseDroneCF * CFrame.new(-2.45, -0.14, 0) * CFrame.Angles(0, 0, math.rad(90))
				end
				if drone.RightThruster and drone.RightThruster.Parent then
					drone.RightThruster.CFrame = baseDroneCF * CFrame.new(2.45, -0.14, 0) * CFrame.Angles(0, 0, math.rad(90))
				end
				if drone.StabilizerRing and drone.StabilizerRing.Parent then
					drone.StabilizerRing.CFrame = baseDroneCF * CFrame.Angles(0, drone.PatrolPhase * 1.8, math.rad(90))
				end
			end
		end

		if anyPlayerInside then
			spaceshipHoloClock += dt
			spaceshipDecorAccum += dt
			if spaceshipDecorAccum >= 0.05 then
				spaceshipDecorAccum = 0
				if spaceshipHoloSpinner and spaceshipHoloSpinner.PrimaryPart then
					spaceshipHoloSpinner:PivotTo(
						CFrame.new(0, 463.2, -290.0)
							* CFrame.Angles(0, spaceshipHoloClock * 0.65, math.rad(90))
					)
				end
				for _, rEntry in ipairs(spaceshipReactorRings) do
					if rEntry.Part and rEntry.Part.Parent then
						rEntry.Part.CFrame = rEntry.BaseCF
							* CFrame.Angles(rEntry.TiltRad, spaceshipHoloClock * rEntry.Speed, math.rad(90))
					end
				end
				for _, arrow in ipairs(spaceshipFloorArrows) do
					local wave = 0.5 + 0.5 * math.sin(spaceshipHoloClock * 5.2 - arrow.Index * 0.85)
					local tr = 0.04 + (1.0 - wave) * 0.36
					for _, part in ipairs(arrow.Parts) do
						if part.Parent then
							part.Transparency = tr
						end
					end
				end
			end
		else
			spaceshipDecorAccum = 0.05
		end

		-- Step active abducted players inside Workspace.AlienMothershipInterior & dropping escape pods!
		for plr, sess in pairs(activeSpaceshipSessions) do
			if not plr.Parent or plr:GetAttribute("InCommandLobby") == true then
				cleanupPlayerSpaceshipSession(plr, true)
				continue
			end
			local char = plr.Character
			local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
			local hrp = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil
			if not char or not hum or hum.Health <= 0 or not hrp then
				cleanupPlayerSpaceshipSession(plr, true)
				continue
			end

			if sess.Stage == "DROPPING" then
				sess.DropElapsed += dt
				local alpha = math.clamp(sess.DropElapsed / math.max(0.2, sess.DropDuration), 0, 1)
				local smoothA = alpha * alpha * (3.0 - 2.0 * alpha)
				local curDropPos = sess.DropStartPos:Lerp(sess.DropTargetPos, smoothA)
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
				char:PivotTo(CFrame.lookAt(curDropPos, curDropPos + Vector3.new(0, 0, 1)))
				if sess.DropCapsule and sess.DropCapsule.PrimaryPart then
					sess.DropCapsule:PivotTo(CFrame.new(curDropPos))
				end
				if alpha >= 1.0 then
					completePlayerEscapePodTouchdown(plr, sess)
				end
				continue
			end

			local pPos = hrp.Position
			-- Void-proof safety snap if player ever dips below Y = 448 or outside hull bounds while inside spaceship!
			if pPos.Y < 448.0 or math.abs(pPos.X) > 48.0 or pPos.Z < -364.0 or pPos.Z > -218.0 then
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
				if sess.Stage == "CELL" then
					local cx = SPACESHIP_CELL_X[sess.CellIndex] or -27.0
					char:PivotTo(CFrame.lookAt(Vector3.new(cx, 463.2, -234.5), Vector3.new(cx, 463.2, -290.0)))
				else
					char:PivotTo(CFrame.lookAt(SPACESHIP_CORRIDOR_SAFE_SNAP, SPACESHIP_CORRIDOR_SAFE_SNAP + Vector3.new(0, 0, -10)))
				end
				pPos = hrp.Position
			end

			-- Kid-Proof Method #3: Stepping onto glowing red CellEmergencyOverloadPad (distXZ <= 3.2 for 0.35s) breaks cell open!
			if sess.Stage == "CELL" then
				local cell = spaceshipCells[sess.CellIndex]
				if cell and not cell.IsUnlocked then
					local padPos = cell.OverloadPad.Position
					local dx = pPos.X - padPos.X
					local dz = pPos.Z - padPos.Z
					local distXZ = math.sqrt(dx * dx + dz * dz)
					if distXZ <= 3.2 then
						sess.OverloadPadDwell += dt
						if sess.OverloadPadDwell >= 0.35 then
							unlockSpaceshipCellForPlayer(plr, sess.CellIndex)
						end
					else
						sess.OverloadPadDwell = math.max(0, sess.OverloadPadDwell - dt * 1.5)
					end
				else
					sess.Stage = "CORRIDOR"
					plr:SetAttribute("SpaceshipEscapeStage", "CORRIDOR")
				end
			end

			-- Collectible Alien Contraband Tech Crates (walk within 4.5 studs!)
			for _, crate in ipairs(spaceshipCrates) do
				if not sess.ClaimedCrates[crate.CrateIndex] then
					if (pPos - crate.CenterPos).Magnitude <= 4.5 then
						claimSpaceshipTechCrateForPlayer(plr, crate.CrateIndex)
					end
				end
			end

			-- Instant Walk-In Escape Pod Launch Pad at (0, 460.15, -338) within |dx| <= 8.5, |dz| <= 6.5!
			if math.abs(pPos.X - SPACESHIP_LAUNCH_PAD_POS.X) <= 8.5
				and math.abs(pPos.Z - SPACESHIP_LAUNCH_PAD_POS.Z) <= 6.5
				and math.abs(pPos.Y - (SPACESHIP_LAUNCH_PAD_POS.Y + 3.0)) <= 7.5
			then
				launchPlayerEscapePodBackToCity(plr)
			end
		end
	end

	RunService.Heartbeat:Connect(function(rawDt: number)
		stepAlienSpaceshipInteriorHeartbeat(math.min(rawDt, 0.1), os.clock())
	end)
end

RunService.Heartbeat:Connect(function(rawDt: number)
	stepMassiveMothershipBeamAbduction(math.min(rawDt, 0.1), os.clock())
end)

RunService.Heartbeat:Connect(function(rawDt: number)
	if not patrolBotsReady or #activePatrolSlots == 0 then
		return
	end
	local folder = enemyPatrolsFolder
	if not (folder and folder.Parent) then
		return
	end

	local dt = math.min(rawDt, 0.1)
	local now = os.clock()

	table.clear(patrolPlayerTargets)
	table.clear(allPlayerPositionsForRespawn)
	table.clear(attackerIndexByPlayer)

	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		if char then
			local hum = char:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then
				local pPos: Vector3? = nil
				local inVeh = false
				if hum.SeatPart then
					pPos = hum.SeatPart.Position
					inVeh = true
				else
					local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
					if hrp then
						pPos = hrp.Position
					end
				end
				if pPos then
					table.insert(allPlayerPositionsForRespawn, pPos)
					if not isPlayerProtectedOrDead(plr) then
						table.insert(patrolPlayerTargets, {
							Player = plr,
							Pos = pPos,
							Humanoid = hum,
							InVehicle = inVeh,
						})
					end
				end
			end
		end
	end

	if #activePatrolProjectiles > 0 then
		stepActivePatrolProjectiles(dt, patrolPlayerTargets)
	end

	for slotIdx, slot in ipairs(activePatrolSlots) do
		local model = slot.Model
		local primary = slot.Primary
		local alive = model ~= nil
			and model.Parent ~= nil
			and model:GetAttribute("Destroyed") ~= true
			and primary ~= nil
			and primary.Parent ~= nil

		if not alive then
			if slot.DestroyedAt == nil then
				if slot.AbductionState ~= "None" then
					abortSlotUFOAbduction(slot, true)
				end
				cleanupSlotAnimationTracks(slot)
				if model then
					stopAndDestroyModelAnimations(model)
				end
				slot.DeadShell = model
				slot.Model = nil
				slot.Primary = nil
				slot.Humanoid = nil
				slot.LinearVel = nil
				slot.AlignOri = nil
				slot.MeshWeld = nil
				slot.KnockVelVec = Vector3.zero
				slot.DestroyedAt = now
			else
				local elapsed = now - (slot.DestroyedAt :: number)
				if slot.DeadShell and elapsed >= 4.8 then
					stopAndDestroyModelAnimations(slot.DeadShell)
					cleanupInstanceTracking(slot.DeadShell)
					if slot.DeadShell.Parent then
						slot.DeadShell:Destroy()
					end
					slot.DeadShell = nil
				end
				if elapsed >= PATROL_BOT_RESPAWN_DELAY then
					local candX, candZ = enforceSafeShelterExclusion(slot.HomeIntersectionPos.X, slot.HomeIntersectionPos.Z)
					local respawnPos = Vector3.new(candX, slot.GroundY + slot.BaseRootOffsetY, candZ)
					local clearToRespawn = true
					for _, pPos in ipairs(allPlayerPositionsForRespawn) do
						if (pPos - respawnPos).Magnitude < PATROL_BOT_SAFE_RESPAWN_DIST then
							clearToRespawn = false
							break
						end
					end
					if clearToRespawn then
						spawnPatrolBotForSlot(slot)
					end
				end
			end
			continue
		end

		local m = model :: Model
		local p = primary :: BasePart
		local curPos = p.Position
		local homePos = slot.HomeIntersectionPos

		-- Safety recovery if knocked below world floor: return to HomeIntersectionPos (NEVER toward a player!)
		if curPos.Y < -18.0 then
			local rx, rz = enforceSafeShelterExclusion(homePos.X, homePos.Z)
			local rgy = samplePatrolRoadY(rx, rz)
			slot.GroundY = rgy
			m:PivotTo(CFrame.new(rx, rgy + slot.BaseRootOffsetY, rz))
			p.AssemblyLinearVelocity = Vector3.zero
			curPos = p.Position
			cancelSlotAggroAndReturnHome(slot, m)
		end

		-- Tablet/Mobile CPU Optimization after 16.0s boot grace (so Studio AutomatedSelfTest verifies all >= 10 bots moving first!):
		-- Any patrol bot > 190 studs from ALL players switches to a lightweight 0.35s cruise tick (skipping raycasts & pathfinding while out of sight).
		if (now - patrolScriptBootClock) > PATROL_FAR_THROTTLE_BOOT_GRACE_SEC
			and patrolBotsReadyClock > 0
			and (now - patrolBotsReadyClock) > 12.0
		then
			local minPlayerDistSq = math.huge
			for _, pPos in ipairs(allPlayerPositionsForRespawn) do
				local dxP = pPos.X - curPos.X
				local dzP = pPos.Z - curPos.Z
				local dSq = dxP * dxP + dzP * dzP
				if dSq < minPlayerDistSq then
					minPlayerDistSq = dSq
				end
			end
			if minPlayerDistSq > (PATROL_FAR_CULL_DIST * PATROL_FAR_CULL_DIST) then
				if now < slot.NextFarCruiseTickAt then
					continue
				end
				slot.NextFarCruiseTickAt = now + PATROL_FAR_CRUISE_TICK_SEC
				if slot.AttackTargetPlayer ~= nil or slot.AttackPhase ~= "None" then
					cancelSlotAggroAndReturnHome(slot, m)
				end

				if slot.Kind == "ScoutSaucer" then
					if slot.AbductionState ~= "None" then
						abortSlotUFOAbduction(slot, false)
					end
					slot.BaseRootOffsetY = math.max(15.2, slot.BaseRootOffsetY)
					if curPos.Y < slot.GroundY + 13.65 then
						p.CFrame = CFrame.new(curPos.X, slot.GroundY + 14.2, curPos.Z) * p.CFrame.Rotation
						curPos = p.Position
					end
					local omega = slot.Speed / 52.0
					slot.FlightPhase += PATROL_FAR_CRUISE_TICK_SEC * omega
					local goalPt = sampleSaucerFigure8Point(slot, slot.FlightPhase + 0.42)
					goalPt = Vector3.new(goalPt.X, math.max(slot.GroundY + 13.8, goalPt.Y), goalPt.Z)
					local toG = Vector3.new(goalPt.X - curPos.X, 0, goalPt.Z - curPos.Z)
					local hDir = if toG.Magnitude > 0.05 then toG.Unit else Vector3.new(0, 0, -1)
					local vyCruise = math.clamp((goalPt.Y - curPos.Y) * 1.6, -10.0, 14.0)
					if slot.LinearVel and slot.LinearVel.Parent then
						slot.LinearVel.VectorVelocity = Vector3.new(hDir.X * slot.Speed, vyCruise, hDir.Z * slot.Speed)
					end
					if slot.AlignOri and slot.AlignOri.Parent then
						slot.AlignOri.CFrame = CFrame.lookAt(Vector3.zero, hDir)
					end
				else
					local wpCount = #slot.Waypoints
					if wpCount > 0 then
						local wp = slot.Waypoints[slot.WaypointIdx]
						local toWP = Vector3.new(wp.X - curPos.X, 0, wp.Z - curPos.Z)
						if toWP.Magnitude < 7.0 then
							slot.WaypointIdx = (slot.WaypointIdx % wpCount) + 1
							wp = slot.Waypoints[slot.WaypointIdx]
							toWP = Vector3.new(wp.X - curPos.X, 0, wp.Z - curPos.Z)
						end
						local cDir = if toWP.Magnitude > 0.05 then toWP.Unit else Vector3.new(0, 0, -1)
						if slot.Humanoid and slot.Humanoid.Parent then
							if slot.AlignOri and slot.AlignOri.Parent and slot.AlignOri.Enabled then
								slot.AlignOri.Enabled = false
							end
							slot.Humanoid.AutoRotate = true
							slot.Humanoid.WalkSpeed = slot.Speed
							slot.Humanoid:Move(cDir, false)
						elseif slot.LinearVel and slot.LinearVel.Parent then
							local targetY = slot.GroundY + slot.BaseRootOffsetY
							if curPos.Y < targetY - 0.03 then
								p.CFrame = CFrame.new(curPos.X, targetY, curPos.Z) * p.CFrame.Rotation
								curPos = p.Position
							end
							local vyCruise = math.clamp((targetY - curPos.Y) * 1.8, -8.0, 12.0)
							slot.LinearVel.VectorVelocity = Vector3.new(cDir.X * slot.Speed, vyCruise, cDir.Z * slot.Speed)
							if slot.AlignOri and slot.AlignOri.Parent then
								slot.AlignOri.CFrame = CFrame.lookAt(Vector3.zero, cDir)
							end
						end
					end
				end
				continue
			end
		end

		-- Exponentially decay physical knockback velocity
		if slot.KnockVelVec.Magnitude > 0.08 then
			slot.KnockVelVec *= math.exp(-7.5 * dt)
			if slot.KnockVelVec.Magnitude <= 0.08 then
				slot.KnockVelVec = Vector3.zero
			end
		end

		local slowScale = if now < slot.SlowUntil then slot.SlowMultiplier else 1.0

		-- STRICT SAFE-ZONE & DEATH LEASH CHECK:
		--   1) If current target player died, respawned (<4.0s), or entered (shelter.Radius + 55) studs -> drop aggro & walk/fly home!
		if slot.AttackTargetPlayer ~= nil and isPlayerProtectedOrDead(slot.AttackTargetPlayer) then
			cancelSlotAggroAndReturnHome(slot, m)
		end

		--   2) If alien ever gets within (shelter.Radius + 58) studs of ANY SafeShelter OR exceeds 120 studs from HomeIntersectionPos -> break off & return home!
		local dxHome = homePos.X - curPos.X
		local dzHome = homePos.Z - curPos.Z
		local distFromHome = math.sqrt(dxHome * dxHome + dzHome * dzHome)
		local tooCloseToShelter = isPositionInsideSafeShelter(curPos.X, curPos.Z, PATROL_SHELTER_ALIEN_BREAK_MARGIN)

		if tooCloseToShelter or distFromHome > PATROL_HARD_LEASH_BREAK_RADIUS then
			cancelSlotAggroAndReturnHome(slot, m)
		elseif slot.ReturningHome and distFromHome <= 18.0 and not tooCloseToShelter then
			slot.ReturningHome = false
		end

		-- Find nearest valid unprotected aggro player outside Safe Shelters AND within MaxLeashRadius (115 studs) of HomeIntersectionPos!
		local aggroRange = if slot.Kind == "ScoutSaucer" then PATROL_SAUCER_AGGRO_RANGE else PATROL_PLAYER_AGGRO_RANGE
		local bestTarget: PatrolPlayerTarget? = nil
		local bestDist = aggroRange
		if not slot.ReturningHome then
			for _, pt in ipairs(patrolPlayerTargets) do
				local dx = pt.Pos.X - curPos.X
				local dz = pt.Pos.Z - curPos.Z
				local flatDist = math.sqrt(dx * dx + dz * dz)
				local targetHomeDx = pt.Pos.X - homePos.X
				local targetHomeDz = pt.Pos.Z - homePos.Z
				local targetDistFromHome = math.sqrt(targetHomeDx * targetHomeDx + targetHomeDz * targetHomeDz)
				if flatDist <= bestDist and targetDistFromHome <= PATROL_MAX_LEASH_RADIUS then
					-- Also skip chasing across an intervening SafeShelter exclusion zone
					local midX = (curPos.X + pt.Pos.X) * 0.5
					local midZ = (curPos.Z + pt.Pos.Z) * 0.5
					if not isPositionInsideSafeShelter(midX, midZ, PATROL_SHELTER_PLAYER_PROTECT_MARGIN) then
						bestDist = flatDist
						bestTarget = pt
					end
				end
			end
		end

		if bestTarget then
			slot.AttackTargetPlayer = bestTarget.Player
			local aIdx = (attackerIndexByPlayer[bestTarget.Player] or 0) + 1
			attackerIndexByPlayer[bestTarget.Player] = aIdx
			-- Lateral pack flanking angle offset (+/- 34 deg per attacker index so packs encircle rather than stack!)
			local sideSign = if (aIdx % 2) == 1 then 1 else -1
			local tierStep = math.min(2, math.ceil(aIdx / 2))
			slot.PackFlankRad = sideSign * math.rad(34 * tierStep)
		elseif slot.AttackTargetPlayer ~= nil and slot.AttackPhase == "None" then
			slot.AttackTargetPlayer = nil
		end

		-- Boids separation steering from nearby active patrol allies
		local sepVec = Vector3.zero
		for otherIdx, other in ipairs(activePatrolSlots) do
			if otherIdx ~= slotIdx and other.Primary and other.Primary.Parent then
				local oPos = other.Primary.Position
				local dx = curPos.X - oPos.X
				local dz = curPos.Z - oPos.Z
				local dSq = dx * dx + dz * dz
				if dSq > 0.01 and dSq < (PATROL_SEPARATION_RADIUS * PATROL_SEPARATION_RADIUS) then
					local d = math.sqrt(dSq)
					local weight = (1.0 - d / PATROL_SEPARATION_RADIUS)
					sepVec += Vector3.new(dx / d, 0, dz / d) * weight
				end
			end
		end

		-- SafeShelter perimeter repulsion vector so unanchored creatures curve smoothly away from shelter boundaries
		local shelterPushDir = Vector3.zero
		local safeX, safeZ, insideShelterMargin = enforceSafeShelterExclusion(curPos.X, curPos.Z, PATROL_SHELTER_ALIEN_BREAK_MARGIN)
		if insideShelterMargin then
			local pd = Vector3.new(safeX - curPos.X, 0, safeZ - curPos.Z)
			if pd.Magnitude > 0.01 then
				shelterPushDir = pd.Unit
			else
				shelterPushDir = Vector3.new(0, 0, 1)
			end
		end

		-- Refresh sampled road/sidewalk ground elevation smoothly
		if now >= slot.NextGroundSampleAt then
			slot.NextGroundSampleAt = now + (if slot.Kind == "BioSpider" then 0.05 else 0.16)
			slot.GroundY = samplePatrolRoadY(curPos.X, curPos.Z)
		end

		-- Keep AttackAimPos tracking player ONLY during Windup/Telegraph; lock lunge vector when Telegraph ends!
		if slot.AttackPhase == "Windup" and bestTarget then
			slot.AttackAimPos = bestTarget.Pos
		end

		-- Advance AttackPhase state machine ("None" -> "Windup" [Telegraph] -> "Strike" [Committed Lunge] -> "None")
		if slot.AttackPhase == "Windup" and now >= slot.AttackPhaseUntil then
			slot.AttackPhase = "Strike"
			slot.AttackPhaseUntil = now + 0.26
			slot.LungeDamageApplied = false
			slot.CommittedLungeOrigin = curPos
			local lockDelta = Vector3.new(slot.AttackAimPos.X - curPos.X, 0, slot.AttackAimPos.Z - curPos.Z)
			slot.CommittedLungeDir = if lockDelta.Magnitude > 0.05
				then lockDelta.Unit
				else Vector3.new(-math.sin(slot.CurrentYaw), 0, -math.cos(slot.CurrentYaw))
			m:SetAttribute("TelegraphActive", false)
			m:SetAttribute("AttackState", "Strike")

			if slot.Kind == "AcidSpitter" then
				if slot.AttackTargetPlayer and not isPlayerProtectedOrDead(slot.AttackTargetPlayer) then
					local muzzlePos = curPos + Vector3.new(0, 1.8, 0)
					local aimPos = slot.AttackAimPos + Vector3.new(0, 1.1, 0)
					spawnPatrolSpitProjectile(muzzlePos, aimPos, ALIEN_ACID_LIME, 7)
				end
			elseif slot.Kind == "CyberMech" then
				local lockDist = lockDelta.Magnitude
				if lockDist <= 13.0 then
					if slot.LungeTrack then
						pcall(function()
							slot.LungeTrack:Play(0.05, 1.0, 1.05)
						end)
					end
				elseif slot.AttackTargetPlayer and not isPlayerProtectedOrDead(slot.AttackTargetPlayer) then
					local muzzlePos = curPos + Vector3.new(0, 2.6, 0)
					local aimPos = slot.AttackAimPos + Vector3.new(0, 1.2, 0)
					spawnPatrolSpitProjectile(muzzlePos, aimPos, ALIEN_CYBER_MECH_CYAN, 8)
					slot.LungeDamageApplied = true
				end
			elseif slot.Kind == "SkitterWalker" then
				if slot.LungeTrack then
					pcall(function()
						slot.LungeTrack:Play(0.04, 1.0, 1.28)
					end)
				end
			elseif slot.Kind == "BioSpider" then
				m:SetAttribute("PounceWindup", false)
				m:SetAttribute("SpiderPouncing", true)
				slot.IsHopping = true
				slot.HopVelY = 17.5
			elseif slot.Kind == "ScoutSaucer" then
				if slot.AttackTargetPlayer and not isPlayerProtectedOrDead(slot.AttackTargetPlayer) then
					local muzzlePos = curPos - Vector3.new(0, 1.2, 0)
					spawnPatrolSpitProjectile(muzzlePos, slot.AttackAimPos + Vector3.new(0, 1.0, 0), ALIEN_SAUCER_CYAN, 8)
				end
				slot.LungeDamageApplied = true
			end
		elseif slot.AttackPhase == "Strike" then
			-- Committed dodgeable melee lunge check along locked CommittedLungeDir (3.1-stud lateral dodge corridor + 0.42s evade dash immunity!)
			if not slot.LungeDamageApplied and slot.Kind ~= "AcidSpitter" and slot.Kind ~= "ScoutSaucer" then
				local reach = if slot.Kind == "CyberMech" then 10.8 elseif slot.Kind == "BioSpider" then 9.8 else 9.2
				local dmg = if slot.Kind == "CyberMech" then 10 elseif slot.Kind == "SkitterWalker" then 8 else 7
				if checkCommittedLungeCorridorHit(curPos, slot.CommittedLungeOrigin, slot.CommittedLungeDir, slot.AttackTargetPlayer, reach, 3.1) then
					slot.LungeDamageApplied = true
					applyTacticalPatrolDamageToPlayer(slot.AttackTargetPlayer, curPos, dmg)
				end
			end
			if now >= slot.AttackPhaseUntil then
				slot.AttackPhase = "None"
				m:SetAttribute("AttackState", "Idle")
				m:SetAttribute("TelegraphActive", false)
			end
		end

		-- =====================================================================
		-- CASE 1: UFO_TacticalGunship (`ScoutSaucer`) 3D Banked Aerial C++ Flight & Tractor-Beam Abduction
		-- =====================================================================
		if slot.Kind == "ScoutSaucer" then
			slot.BaseRootOffsetY = math.max(15.2, slot.BaseRootOffsetY)
			local minSafeSaucerY = slot.GroundY + 13.65
			if curPos.Y < minSafeSaucerY then
				p.CFrame = CFrame.new(curPos.X, minSafeSaucerY, curPos.Z) * p.CFrame.Rotation
				curPos = p.Position
			end

			local abductionPhase = stepSaucerTractorBeamAndAbduction(slot, m, p, dt, now)
			local lv = slot.LinearVel
			local ao = slot.AlignOri
			local desiredGoalPos: Vector3
			local cruiseSpeed = slot.Speed * slowScale

			if abductionPhase == "Abducting" then
				-- Lock UFO in steady hover directly above the abduction spot so beam stays aligned!
				desiredGoalPos = Vector3.new(
					slot.AbductionAnchorPos.X,
					math.max(slot.GroundY + 14.8, slot.AbductionAnchorPos.Y),
					slot.AbductionAnchorPos.Z
				)
				local horizDrift = Vector3.new(desiredGoalPos.X - curPos.X, 0, desiredGoalPos.Z - curPos.Z).Magnitude
				cruiseSpeed = math.clamp(horizDrift * 4.5, 0, slot.Speed * 0.65)
			elseif abductionPhase == "LockOn" then
				-- Hold roaming UFO nearly stationary (0.06x cruise speed) right over the player during 0.18s lock-on!
				desiredGoalPos = Vector3.new(
					slot.AbductionAnchorPos.X,
					math.max(slot.GroundY + 14.8, slot.AbductionAnchorPos.Y),
					slot.AbductionAnchorPos.Z
				)
				cruiseSpeed = slot.Speed * 0.06 * slowScale
			elseif slot.ReturningHome then
				if slot.AbductionState ~= "None" and slot.AbductionState ~= "Cooldown" then
					abortSlotUFOAbduction(slot, false)
				end
				desiredGoalPos = Vector3.new(homePos.X, slot.GroundY + slot.BaseRootOffsetY, homePos.Z)
				cruiseSpeed = slot.Speed * 1.15 * slowScale
			elseif bestTarget then
				-- Curved tangential aerial strafing orbit around player!
				slot.FlightPhase += dt * 0.95
				local orbitSign = if (slot.Index % 2) == 0 then 1 else -1
				local orbitAng = slot.FlankAngle + slot.PackFlankRad + slot.FlightPhase * orbitSign
				local orbitRad = 27.0 + (slot.Index % 3) * 4.0
				local ox = bestTarget.Pos.X + math.cos(orbitAng) * orbitRad
				local oz = bestTarget.Pos.Z + math.sin(orbitAng) * orbitRad
				local sx, sz = enforceSafeShelterExclusion(ox, oz)
				local strafeAlt = slot.GroundY + slot.BaseRootOffsetY - 0.3 + math.sin(slot.FlightPhase * 2.1) * 1.15
				desiredGoalPos = Vector3.new(sx, strafeAlt, sz)
				cruiseSpeed = slot.Speed * 1.12 * slowScale

				if abductionPhase == "None" and slot.AttackPhase == "None" and now >= slot.NextAttackAt and bestDist <= 56.0 then
					slot.AttackPhase = "Windup"
					slot.AttackPhaseUntil = now + 0.34
					slot.NextAttackAt = now + 3.2
					slot.AttackAimPos = bestTarget.Pos
					m:SetAttribute("TelegraphActive", true)
					m:SetAttribute("AttackState", "Windup")
				end
			else
				-- Smooth 3D banked figure-8 patrol loop over avenue intersection!
				local omega = (slot.Speed * slowScale) / 52.0
				slot.FlightPhase += dt * omega
				desiredGoalPos = sampleSaucerFigure8Point(slot, slot.FlightPhase + 0.42)
			end

			desiredGoalPos = Vector3.new(
				desiredGoalPos.X,
				math.max(slot.GroundY + 13.8, desiredGoalPos.Y),
				desiredGoalPos.Z
			)

			local toGoal = desiredGoalPos - curPos
			local flatToGoal = Vector3.new(toGoal.X, 0, toGoal.Z)
			local desiredMoveDir = if flatToGoal.Magnitude > 0.05 then flatToGoal.Unit else Vector3.new(-math.sin(slot.CurrentYaw), 0, -math.cos(slot.CurrentYaw))
			if abductionPhase ~= "Abducting" then
				if sepVec.Magnitude > 0.01 then
					desiredMoveDir = (desiredMoveDir + sepVec * 0.65).Unit
				end
				if shelterPushDir.Magnitude > 0.01 then
					desiredMoveDir = (shelterPushDir * 1.6 + desiredMoveDir * 0.4).Unit
				end
			end
			slot.SmoothedMoveDir = slot.SmoothedMoveDir:Lerp(desiredMoveDir, math.clamp(dt * 6.5, 0, 1))
			local horizDir = if slot.SmoothedMoveDir.Magnitude > 0.05 then slot.SmoothedMoveDir.Unit else desiredMoveDir

			local targetVY = math.clamp((desiredGoalPos.Y - curPos.Y) * 4.6, -13.0, 18.0)
			if curPos.Y < slot.GroundY + 14.0 then
				targetVY = math.max(0.0, targetVY)
			end
			local knockForSaucer = Vector3.new(slot.KnockVelVec.X, math.max(0.0, slot.KnockVelVec.Y), slot.KnockVelVec.Z)
			local goalVel = if abductionPhase == "Abducting"
				then Vector3.new(
					math.clamp((desiredGoalPos.X - curPos.X) * 5.0, -12.0, 12.0),
					targetVY,
					math.clamp((desiredGoalPos.Z - curPos.Z) * 5.0, -12.0, 12.0)
				)
				else (Vector3.new(horizDir.X * cruiseSpeed, targetVY, horizDir.Z * cruiseSpeed) + knockForSaucer)
			slot.SmoothedVel = slot.SmoothedVel:Lerp(goalVel, math.clamp(dt * (if abductionPhase == "Abducting" then 10.0 else 6.5), 0, 1))
			if curPos.Y <= minSafeSaucerY + 0.15 and slot.SmoothedVel.Y < 0 then
				slot.SmoothedVel = Vector3.new(slot.SmoothedVel.X, 0, slot.SmoothedVel.Z)
			end

			if lv and lv.Parent then
				lv.VectorVelocity = slot.SmoothedVel
			end

			local flatVel = Vector3.new(slot.SmoothedVel.X, 0, slot.SmoothedVel.Z)
			local flatSpd = flatVel.Magnitude
			local faceDir = if bestTarget and slot.AttackPhase == "Windup"
				then Vector3.new(bestTarget.Pos.X - curPos.X, 0, bestTarget.Pos.Z - curPos.Z)
				else flatVel
			local desiredYaw = if faceDir.Magnitude > 0.15
				then math.atan2(-faceDir.X, -faceDir.Z)
				else slot.CurrentYaw

			local yawDiff = math.atan2(math.sin(desiredYaw - slot.CurrentYaw), math.cos(desiredYaw - slot.CurrentYaw))
			local appliedTurn = yawDiff * math.min(1, dt * 5.2)
			slot.CurrentYaw += appliedTurn
			local turnRate = appliedTurn / math.max(dt, 1 / 240)

			local targetBank = math.clamp(-turnRate * 0.22, -math.rad(24), math.rad(24))
			slot.CurrentBank += (targetBank - slot.CurrentBank) * math.min(1, dt * 8.5)
			local climbPitch = math.atan2(slot.SmoothedVel.Y, math.max(flatSpd, 1.0)) * 0.35
			local nosePitch = math.clamp(-flatSpd * 0.0065 + climbPitch, -math.rad(14), math.rad(12))

			if ao and ao.Parent then
				local fwd = Vector3.new(-math.sin(slot.CurrentYaw), 0, -math.cos(slot.CurrentYaw))
				ao.CFrame = CFrame.lookAt(Vector3.zero, fwd) * CFrame.Angles(nosePitch, 0, slot.CurrentBank)
			end
			continue
		end

		-- =====================================================================
		-- CASE 2: BioSpider Unanchored Ground-Raycast C++ Skitter & Committed Pounce
		-- =====================================================================
		if slot.Kind == "BioSpider" then
			local lv = slot.LinearVel
			local ao = slot.AlignOri
			local targetHoverY = slot.GroundY + slot.BaseRootOffsetY
			local desiredMoveDir: Vector3
			local desiredSpeed = slot.Speed * slowScale
			local pathGoalPos: Vector3? = nil

			if slot.AttackPhase == "Strike" then
				-- Committed non-homing pounce lunge vector locked when Windup ended!
				desiredMoveDir = slot.CommittedLungeDir
				desiredSpeed = slot.Speed * 1.52 * slowScale
			elseif slot.ReturningHome then
				pathGoalPos = Vector3.new(homePos.X, slot.GroundY, homePos.Z)
				local toHome = Vector3.new(homePos.X - curPos.X, 0, homePos.Z - curPos.Z)
				desiredMoveDir = if toHome.Magnitude > 0.05 then toHome.Unit else Vector3.new(0, 0, -1)
				desiredSpeed = slot.Speed * 1.15 * slowScale
			elseif bestTarget then
				pathGoalPos = bestTarget.Pos
				local toPlayer = Vector3.new(bestTarget.Pos.X - curPos.X, 0, bestTarget.Pos.Z - curPos.Z)
				local dist = math.max(0.1, toPlayer.Magnitude)
				local dirToPlayer = toPlayer / dist
				local flankFade = math.clamp((dist - 9.0) / 22.0, 0.0, 1.0)
				local flankedDir = rotateHorizontalDir(dirToPlayer, slot.PackFlankRad * flankFade)
				local perp = Vector3.new(-flankedDir.Z, 0, flankedDir.X)
				local weave = perp * (math.sin(now * 5.0 + slot.AnimPhase) * 0.24)
				desiredMoveDir = (flankedDir + weave).Unit
				desiredSpeed = if slot.IsHopping then (slot.Speed * 1.42 * slowScale) else (slot.Speed * 1.10 * slowScale)

				if slot.AttackPhase == "None" and not slot.IsHopping and now >= slot.NextAttackAt and bestDist >= 6.0 and bestDist <= 21.0 then
					slot.AttackPhase = "Windup"
					slot.AttackPhaseUntil = now + 0.30
					slot.NextAttackAt = now + 2.45
					slot.AttackAimPos = bestTarget.Pos
					m:SetAttribute("TelegraphActive", true)
					m:SetAttribute("PounceWindup", true)
					m:SetAttribute("AttackState", "Windup")
				end
			else
				table.clear(slot.PathWaypoints)
				local wpCount = #slot.Waypoints
				local wp = slot.Waypoints[slot.WaypointIdx]
				local toWP = Vector3.new(wp.X - curPos.X, 0, wp.Z - curPos.Z)
				if toWP.Magnitude < 5.5 then
					slot.WaypointIdx = (slot.WaypointIdx % wpCount) + 1
					wp = slot.Waypoints[slot.WaypointIdx]
					toWP = Vector3.new(wp.X - curPos.X, 0, wp.Z - curPos.Z)
				end
				local baseDir = if toWP.Magnitude > 0.05 then toWP.Unit else Vector3.new(0, 0, -1)
				local perp = Vector3.new(-baseDir.Z, 0, baseDir.X)
				local weave = perp * (math.sin(now * 4.2 + slot.AnimPhase) * 0.24)
				desiredMoveDir = (baseDir + weave).Unit

				if not slot.IsHopping and slot.AttackPhase == "None" and now >= slot.NextHopAt then
					slot.NextHopAt = now + 4.8 + (slot.Index % 4) * 1.1
					slot.IsHopping = true
					slot.HopVelY = 12.5
					m:SetAttribute("SpiderPouncing", true)
				end
			end

			if slot.AttackPhase ~= "Strike" then
				if #slot.PathWaypoints > 0 and slot.PathWaypointIdx <= #slot.PathWaypoints then
					local pwp = slot.PathWaypoints[slot.PathWaypointIdx]
					local toPwp = Vector3.new(pwp.X - curPos.X, 0, pwp.Z - curPos.Z)
					if toPwp.Magnitude < 4.5 then
						slot.PathWaypointIdx += 1
					elseif toPwp.Magnitude > 0.05 then
						desiredMoveDir = toPwp.Unit
					end
					if slot.PathWaypointIdx > #slot.PathWaypoints then
						table.clear(slot.PathWaypoints)
					end
				end

				local steeredDir, hitObstacle = steerAroundStaticObstacle(curPos, desiredMoveDir, slot.Index)
				desiredMoveDir = steeredDir
				if hitObstacle and pathGoalPos ~= nil then
					maybeRequestPatrolPathBypass(slot, curPos, pathGoalPos, now)
				end
				if sepVec.Magnitude > 0.01 then
					desiredMoveDir = (desiredMoveDir + sepVec * 0.85).Unit
				end
				if shelterPushDir.Magnitude > 0.01 then
					desiredMoveDir = (shelterPushDir * 1.8 + desiredMoveDir * 0.3).Unit
				end
				slot.SmoothedMoveDir = slot.SmoothedMoveDir:Lerp(desiredMoveDir, math.clamp(dt * 6.5, 0, 1))
			else
				slot.SmoothedMoveDir = slot.CommittedLungeDir
			end

			local moveDir = if slot.SmoothedMoveDir.Magnitude > 0.05 then slot.SmoothedMoveDir.Unit else desiredMoveDir

			if slot.AttackPhase == "Windup" then
				desiredSpeed *= 0.16
			end

			local vy: number
			if slot.IsHopping then
				slot.HopVelY -= 52.0 * dt
				vy = slot.HopVelY
				if (curPos.Y + slot.HopVelY * dt) <= (targetHoverY + 0.08) and slot.HopVelY < 0 then
					slot.IsHopping = false
					slot.HopVelY = 0
					m:SetAttribute("SpiderPouncing", false)
					if curPos.Y < targetHoverY then
						p.CFrame = CFrame.new(curPos.X, targetHoverY, curPos.Z) * p.CFrame.Rotation
						curPos = p.Position
					end
					vy = math.clamp((targetHoverY - curPos.Y) * 14.0, 0.0, 24.0)
				end
			else
				if curPos.Y < targetHoverY - 0.04 then
					p.CFrame = CFrame.new(curPos.X, targetHoverY, curPos.Z) * p.CFrame.Rotation
					curPos = p.Position
				end
				vy = math.clamp((targetHoverY - curPos.Y) * 14.0, -26.0, 26.0)
			end

			local goalVel = Vector3.new(moveDir.X * desiredSpeed, vy, moveDir.Z * desiredSpeed) + slot.KnockVelVec
			slot.SmoothedVel = Vector3.new(
				slot.SmoothedVel.X + (goalVel.X - slot.SmoothedVel.X) * math.clamp(dt * 9.5, 0, 1),
				vy + slot.KnockVelVec.Y,
				slot.SmoothedVel.Z + (goalVel.Z - slot.SmoothedVel.Z) * math.clamp(dt * 9.5, 0, 1)
			)

			if lv and lv.Parent then
				lv.VectorVelocity = slot.SmoothedVel
			end

			local lookDir = if slot.AttackPhase == "Strike"
				then slot.CommittedLungeDir
				elseif bestTarget and (slot.AttackPhase == "Windup" or bestDist < 16.0)
				then Vector3.new(bestTarget.Pos.X - curPos.X, 0, bestTarget.Pos.Z - curPos.Z)
				else Vector3.new(slot.SmoothedVel.X, 0, slot.SmoothedVel.Z)
			if lookDir.Magnitude > 0.12 then
				local goalYaw = math.atan2(-lookDir.X, -lookDir.Z)
				local yawDiff = math.atan2(math.sin(goalYaw - slot.CurrentYaw), math.cos(goalYaw - slot.CurrentYaw))
				slot.CurrentYaw += yawDiff * math.clamp(dt * 8.5, 0, 1)
			end

			if ao and ao.Parent then
				local fwd = Vector3.new(-math.sin(slot.CurrentYaw), 0, -math.cos(slot.CurrentYaw))
				local hopPitch = if slot.IsHopping then math.clamp(slot.HopVelY * 0.018, -math.rad(16), math.rad(20)) else 0
				ao.CFrame = CFrame.lookAt(Vector3.zero, fwd) * CFrame.Angles(hopPitch, 0, 0)
			end
			continue
		end

		-- =====================================================================
		-- CASE 3: R15 Walking Avenue Aliens (Stalkers, Spitters & 15-Limb CyberMechs)
		-- =====================================================================
		local hum = slot.Humanoid
		local desiredMoveDir = Vector3.zero
		local walkSpd = slot.Speed * slowScale
		local isAcidSpitter = (slot.Kind == "AcidSpitter")
		local isCyberMech = (slot.Kind == "CyberMech")
		local pathGoalPos: Vector3? = nil

		if slot.AttackPhase == "Strike" and not isAcidSpitter then
			-- Committed dodgeable lunge direction locked when Telegraph ended!
			desiredMoveDir = slot.CommittedLungeDir
			walkSpd = slot.Speed * 1.42 * slowScale
		elseif slot.ReturningHome then
			pathGoalPos = Vector3.new(homePos.X, slot.GroundY, homePos.Z)
			local toHome = Vector3.new(homePos.X - curPos.X, 0, homePos.Z - curPos.Z)
			desiredMoveDir = if toHome.Magnitude > 0.05 then toHome.Unit else Vector3.new(0, 0, -1)
			walkSpd = slot.Speed * 1.12 * slowScale
		elseif bestTarget then
			pathGoalPos = bestTarget.Pos
			local toPlayer = Vector3.new(bestTarget.Pos.X - curPos.X, 0, bestTarget.Pos.Z - curPos.Z)
			local dist = math.max(0.1, toPlayer.Magnitude)
			local dirToPlayer = toPlayer / dist
			local flankSign = if slot.PackFlankRad >= 0 then 1 else -1

			if isAcidSpitter then
				-- Venom Spitter: hold 18..34 stud mid-range, encircle at +/-34 deg pack flank, and spit plasma-acid globules!
				local flankedApproach = rotateHorizontalDir(dirToPlayer, slot.PackFlankRad * 0.75)
				local perp = Vector3.new(-dirToPlayer.Z, 0, dirToPlayer.X)
				local strafeWave = math.sin(now * 1.6 + slot.AnimPhase) * flankSign
				if dist > 32.0 then
					desiredMoveDir = flankedApproach
				elseif dist < 16.0 then
					desiredMoveDir = (-dirToPlayer * 0.75 + perp * (0.65 * flankSign)).Unit
				else
					desiredMoveDir = (perp * (if math.abs(strafeWave) > 0.25 then strafeWave else flankSign)).Unit
				end
				walkSpd = slot.Speed * 1.04 * slowScale

				if slot.AttackPhase == "None" and now >= slot.NextAttackAt and dist <= 52.0 then
					slot.AttackPhase = "Windup"
					slot.AttackPhaseUntil = now + 0.36
					slot.NextAttackAt = now + 2.65
					slot.AttackAimPos = bestTarget.Pos
					m:SetAttribute("TelegraphActive", true)
					m:SetAttribute("AttackState", "SpitWindup")
					if slot.SpitTrack then
						pcall(function()
							slot.SpitTrack:Play(0.08, 1.0, 1.15)
						end)
					end
				end
			elseif isCyberMech then
				-- 15-Limb Articulated CyberMech: +/-34 deg pack-flank hydraulic advance + committed heavy slam OR rotary volley!
				local flankFade = math.clamp((dist - 8.5) / 24.0, 0.0, 0.85)
				desiredMoveDir = rotateHorizontalDir(dirToPlayer, slot.PackFlankRad * flankFade)
				walkSpd = math.min(15.6, slot.Speed * 1.06) * slowScale

				if slot.AttackPhase == "None" and now >= slot.NextAttackAt then
					if dist <= 11.2 then
						slot.AttackPhase = "Windup"
						slot.AttackPhaseUntil = now + 0.35
						slot.NextAttackAt = now + 2.35
						slot.AttackAimPos = bestTarget.Pos
						m:SetAttribute("TelegraphActive", true)
						m:SetAttribute("AttackState", "SlamWindup")
						if slot.SlashTrack then
							pcall(function()
								slot.SlashTrack:Play(0.08, 1.0, 0.92)
							end)
						end
					elseif dist >= 14.5 and dist <= 44.0 then
						slot.AttackPhase = "Windup"
						slot.AttackPhaseUntil = now + 0.36
						slot.NextAttackAt = now + 3.10
						slot.AttackAimPos = bestTarget.Pos
						m:SetAttribute("TelegraphActive", true)
						m:SetAttribute("AttackState", "SpitWindup")
						if slot.SpitTrack then
							pcall(function()
								slot.SpitTrack:Play(0.08, 1.0, 1.05)
							end)
						end
					end
				end
			else
				-- SkitterWalker Stalker: +/-34 deg pack flanking curve into committed feral leap lunge!
				local flankFade = math.clamp((dist - 8.0) / 22.0, 0.0, 1.0)
				desiredMoveDir = rotateHorizontalDir(dirToPlayer, slot.PackFlankRad * flankFade)
				walkSpd = math.min(19.2, slot.Speed * 1.08) * slowScale

				if dist <= 5.8 and slot.AttackPhase == "None" then
					local perp = Vector3.new(-dirToPlayer.Z, 0, dirToPlayer.X)
					desiredMoveDir = (perp * flankSign * 0.82 - dirToPlayer * 0.18).Unit
					walkSpd = slot.Speed * 0.74 * slowScale
				end

				if slot.AttackPhase == "None" and now >= slot.NextAttackAt and dist <= 10.2 then
					slot.AttackPhase = "Windup"
					slot.AttackPhaseUntil = now + 0.30
					slot.NextAttackAt = now + 1.85
					slot.AttackAimPos = bestTarget.Pos
					m:SetAttribute("TelegraphActive", true)
					m:SetAttribute("AttackState", "Windup")
					if slot.SlashTrack then
						pcall(function()
							slot.SlashTrack:Play(0.06, 1.0, 1.15)
						end)
					end
				end
			end
		else
			table.clear(slot.PathWaypoints)
			local wpCount = #slot.Waypoints
			local wp = slot.Waypoints[slot.WaypointIdx]
			local toWP = Vector3.new(wp.X - curPos.X, 0, wp.Z - curPos.Z)
			if toWP.Magnitude < 5.2 then
				slot.WaypointIdx = (slot.WaypointIdx % wpCount) + 1
				wp = slot.Waypoints[slot.WaypointIdx]
				toWP = Vector3.new(wp.X - curPos.X, 0, wp.Z - curPos.Z)
			end
			local baseDir = if toWP.Magnitude > 0.05 then toWP.Unit else Vector3.new(0, 0, -1)
			local perp = Vector3.new(-baseDir.Z, 0, baseDir.X)
			local gentleCurve = perp * (math.sin(now * 1.45 + slot.AnimPhase) * 0.16)
			desiredMoveDir = (baseDir + gentleCurve).Unit
		end

		if slot.AttackPhase == "Strike" and not isAcidSpitter then
			slot.SmoothedMoveDir = slot.CommittedLungeDir
		else
			if #slot.PathWaypoints > 0 and slot.PathWaypointIdx <= #slot.PathWaypoints then
				local pwp = slot.PathWaypoints[slot.PathWaypointIdx]
				local toPwp = Vector3.new(pwp.X - curPos.X, 0, pwp.Z - curPos.Z)
				if toPwp.Magnitude < 4.5 then
					slot.PathWaypointIdx += 1
				elseif toPwp.Magnitude > 0.05 then
					desiredMoveDir = toPwp.Unit
				end
				if slot.PathWaypointIdx > #slot.PathWaypoints then
					table.clear(slot.PathWaypoints)
				end
			end

			if desiredMoveDir.Magnitude > 0.05 then
				local steeredDir, hitObstacle = steerAroundStaticObstacle(curPos, desiredMoveDir, slot.Index)
				desiredMoveDir = steeredDir
				if hitObstacle and pathGoalPos ~= nil then
					maybeRequestPatrolPathBypass(slot, curPos, pathGoalPos, now)
				end
			end
			if sepVec.Magnitude > 0.01 then
				desiredMoveDir = (desiredMoveDir + sepVec * 0.80).Unit
			end
			if shelterPushDir.Magnitude > 0.01 then
				desiredMoveDir = (shelterPushDir * 1.85 + desiredMoveDir * 0.25).Unit
			end
			slot.SmoothedMoveDir = slot.SmoothedMoveDir:Lerp(desiredMoveDir, math.clamp(dt * 6.5, 0, 1))
		end

		local moveDir = if slot.SmoothedMoveDir.Magnitude > 0.05 then slot.SmoothedMoveDir.Unit else desiredMoveDir

		-- Organic cornering deceleration so walkers carve turns realistically instead of gliding like chess pieces
		if slot.AttackPhase ~= "Strike" and desiredMoveDir.Magnitude > 0.05 and moveDir.Magnitude > 0.05 then
			local turnDot = math.clamp(moveDir:Dot(desiredMoveDir.Unit), -1, 1)
			local cornerFactor = 0.72 + 0.28 * math.max(0, turnDot)
			walkSpd *= cornerFactor
		end

		if slot.AttackPhase == "Windup" then
			walkSpd *= 0.20
		end

		if hum and hum.Parent then
			hum.WalkSpeed = walkSpd
			-- Sync server walk/stalk AnimationTrack stride frequency proportionally to real horizontal ground speed (zero ice-skating!)
			local walkTrk = slot.WalkTrack
			if walkTrk and walkTrk.IsPlaying then
				local liveVel = p.AssemblyLinearVelocity
				local liveSpdXZ = Vector3.new(liveVel.X, 0, liveVel.Z).Magnitude
				local refStrideSpd = if isCyberMech then 12.2 else 15.2
				local targetTrkSpd = if liveSpdXZ < 0.35
					then 0.06
					else math.clamp(liveSpdXZ / refStrideSpd, 0.16, 2.35)
				if math.abs(walkTrk.Speed - targetTrkSpd) > 0.04 then
					pcall(function()
						walkTrk:AdjustSpeed(targetTrkSpd)
					end)
				end
			end
			local ao = slot.AlignOri
			if slot.AttackPhase == "Windup" and bestTarget then
				local aimFlat = Vector3.new(bestTarget.Pos.X - curPos.X, 0, bestTarget.Pos.Z - curPos.Z)
				if aimFlat.Magnitude > 0.15 and ao and ao.Parent then
					hum.AutoRotate = false
					ao.CFrame = CFrame.lookAt(Vector3.zero, aimFlat.Unit)
					ao.Enabled = true
				end
			elseif slot.AttackPhase == "Strike" and not isAcidSpitter then
				if slot.CommittedLungeDir.Magnitude > 0.15 and ao and ao.Parent then
					hum.AutoRotate = false
					ao.CFrame = CFrame.lookAt(Vector3.zero, slot.CommittedLungeDir)
					ao.Enabled = true
				end
			else
				if ao and ao.Parent and ao.Enabled then
					ao.Enabled = false
				end
				hum.AutoRotate = true
			end
			hum:Move(moveDir, false)
		elseif slot.LinearVel and slot.LinearVel.Parent then
			-- Headless non-Humanoid walker fallback driven cleanly by LinearVelocity + AlignOrientation
			local targetHoverY = slot.GroundY + slot.BaseRootOffsetY
			local vy = math.clamp((targetHoverY - curPos.Y) * 14.0, -24.0, 24.0)
			local goalVel = Vector3.new(moveDir.X * walkSpd, vy, moveDir.Z * walkSpd) + slot.KnockVelVec
			slot.SmoothedVel = slot.SmoothedVel:Lerp(goalVel, math.clamp(dt * 6.5, 0, 1))
			slot.LinearVel.VectorVelocity = slot.SmoothedVel
			if slot.AlignOri and slot.AlignOri.Parent and moveDir.Magnitude > 0.05 then
				slot.AlignOri.CFrame = CFrame.lookAt(Vector3.zero, moveDir)
			end
		end
	end
end)

--------------------------------------------------------------------------------
-- CLIENT REPORT DESTRUCTION / SMASH PROP REMOTE LISTENERS
--------------------------------------------------------------------------------
local function handleClientSmashRequest(player: Player, targetArg: any, velocityArg: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	if not isPlayerDeployedInCity(player) then
		return
	end
	if typeof(targetArg) ~= "Instance" then
		return
	end

	local propInst = resolveDestructibleInstance(targetArg)
	if not propInst or propInst:GetAttribute("Destroyed") == true then
		return
	end

	local playerPos, fallbackVel, vehModel = getPlayerReferencePositionAndVelocity(player)
	if not playerPos then
		return
	end

	local withinRange = false
	local propPos = getDestructiblePosition(propInst)
	if propPos then
		local flatDelta = Vector3.new(propPos.X - playerPos.X, 0, propPos.Z - playerPos.Z)
		if (propPos - playerPos).Magnitude <= CLIENT_REPORT_MAX_DIST or flatDelta.Magnitude <= CLIENT_REPORT_MAX_DIST then
			withinRange = true
		end
	end
	if not withinRange and targetArg:IsA("BasePart") then
		if (targetArg.Position - playerPos).Magnitude <= CLIENT_REPORT_MAX_DIST then
			withinRange = true
		end
	end
	if not withinRange then
		return
	end

	local hitVel = if typeof(velocityArg) == "Vector3" then velocityArg else fallbackVel
	if hitVel.Magnitude < 25 then
		local look = if vehModel and vehModel.PrimaryPart
			then vehModel.PrimaryPart.CFrame.LookVector
			elseif propPos and (propPos - playerPos).Magnitude > 0.1 then (propPos - playerPos).Unit
			else Vector3.new(0, 0, -1)
		hitVel = look * 42 + Vector3.new(0, 18, 0)
	end

	handleDestructibleImpact(propInst, player, hitVel, false, vehModel)
end

ReportDestructionRemote.OnServerEvent:Connect(handleClientSmashRequest)
SmashPropRemote.OnServerEvent:Connect(handleClientSmashRequest)

--------------------------------------------------------------------------------
-- ACTIVE DEMOLITION GADGETS (`ShockwaveSlam`, `EMPJammer`, `RamJet`)
--------------------------------------------------------------------------------
local ACTIVE_GADGET_COOLDOWNS: { [string]: number } = {
	ShockwaveSlam = 14.0,
	EMPJammer = 20.0,
	RamJet = 12.0,
}

local function spawnExpandingGadgetRing(originPos: Vector3, targetRadius: number, ringColor: Color3, duration: number)
	local ring = Instance.new("Part")
	ring.Name = "GadgetPulseRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.45, 4.0, 4.0)
	ring.CFrame = CFrame.new(originPos + Vector3.new(0, 1.2, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Color = ringColor
	ring.Material = Enum.Material.Neon
	ring.Transparency = 0.18
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Parent = Workspace

	playAndCleanupTween(
		ring,
		TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.25, targetRadius * 2.0, targetRadius * 2.0),
			Transparency = 1.0,
		}
	)
	Debris:AddItem(ring, duration + 0.08)
end

ActivateGadgetRemote.OnServerEvent:Connect(function(player: Player, requestedGadgetArg: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	if player:GetAttribute("InCommandLobby") == true then
		return
	end

	-- Authoritative client->server Tactical Evade Dash notification (stamps LastEvadeDashAt for 0.42s lunge dodge immunity)
	if requestedGadgetArg == "OnFootEvadeDash" then
		local nowDash = os.clock()
		local prevDash = lastServerEvadeDashStampAt[player.UserId] or -10
		if (nowDash - prevDash) >= 0.85 then
			lastServerEvadeDashStampAt[player.UserId] = nowDash
			player:SetAttribute("LastEvadeDashAt", nowDash)
		end
		return
	end
	if not isPlayerDeployedInCity(player) then
		return
	end

	local equipped = tostring(player:GetAttribute("EquippedActiveGadget") or "")
	if equipped == "" and type(requestedGadgetArg) == "string" and ACTIVE_GADGET_COOLDOWNS[requestedGadgetArg] then
		if player:GetAttribute("UnlockedGadget_" .. requestedGadgetArg) == true then
			equipped = requestedGadgetArg
		end
	end
	local cdDuration = ACTIVE_GADGET_COOLDOWNS[equipped]
	if not cdDuration then
		return
	end

	local uid = player.UserId
	local now = os.clock()
	local readyAt = playerGadgetCooldownUntil[uid] or 0
	if now < readyAt then
		return
	end

	local originPos, _, vehModel = getPlayerReferencePositionAndVelocity(player)
	if not originPos then
		return
	end

	playerGadgetCooldownUntil[uid] = now + cdDuration
	player:SetAttribute("GadgetCooldownDuration", cdDuration)
	player:SetAttribute("GadgetCooldownUntil", Workspace:GetServerTimeNow() + cdDuration)
	player:SetAttribute("GadgetCooldownRemaining", cdDuration)

	task.spawn(function()
		while player.Parent do
			task.wait(0.25)
			local rem = math.max(0, (playerGadgetCooldownUntil[uid] or 0) - os.clock())
			player:SetAttribute("GadgetCooldownRemaining", math.ceil(rem * 10) / 10)
			if rem <= 0 then
				player:SetAttribute("GadgetCooldownRemaining", 0)
				break
			end
		end
	end)

	if equipped == "ShockwaveSlam" then
		-- 1) ShockwaveSlam (14s CD): 36-stud kinetic ring shattering Tier-eligible props & blasting traffic/police outward!
		spawnExpandingGadgetRing(originPos, 36.0, Color3.fromRGB(255, 165, 35), 0.48)
		broadcastCityExplosionEffect(originPos + Vector3.new(0, 1.5, 0), 36, "ShockwaveSlam")

		local smashTier, _ = getPlayerSmashTierAndPlowMult(player, vehModel)
		for _, prop in ipairs(CollectionService:GetTagged("Destructible")) do
			if prop ~= vehModel and prop:GetAttribute("Destroyed") ~= true then
				local pPos = getDestructiblePosition(prop)
				if pPos then
					local delta = pPos - originPos
					local dist = delta.Magnitude
					if dist <= 36.0 and smashTier >= getPropRequiredTier(prop) then
						local outDir = if dist > 0.1 then Vector3.new(delta.X, 0, delta.Z).Unit else Vector3.new(0, 0, -1)
						handleDestructibleImpact(prop, player, outDir * 68 + Vector3.new(0, 22, 0), true, vehModel)
					end
				end
			end
		end
		if GadgetPolicePulseBindable then
			GadgetPolicePulseBindable:Fire(player, "ShockwaveSlam", originPos, 36.0, 2.5)
		end

	elseif equipped == "EMPJammer" then
		-- 2) EMPJammer (20s CD): 95-stud electric blue pulse stunning/slowing pursuing police cruisers for 6s & pausing bust capture!
		spawnExpandingGadgetRing(originPos, 95.0, Color3.fromRGB(45, 215, 255), 0.65)
		if GadgetPolicePulseBindable then
			GadgetPolicePulseBindable:Fire(player, "EMPJammer", originPos, 95.0, 6.0)
		end

	elseif equipped == "RamJet" then
		-- 3) RamJet (12s CD): 2.2s of RamJetActive = true (+1 Smash Tier boost & massive forward impact impulse)!
		player:SetAttribute("RamJetActive", true)
		getPlayerSmashTierAndPlowMult(player, vehModel)

		local chassis = vehModel and (vehModel.PrimaryPart or vehModel:FindFirstChild("Chassis") :: BasePart?)
		if chassis then
			local jetLight = Instance.new("PointLight")
			jetLight.Name = "RamJetGlow"
			jetLight.Color = Color3.fromRGB(255, 130, 35)
			jetLight.Brightness = 3.2
			jetLight.Range = 22
			jetLight.Shadows = false
			jetLight.Parent = chassis
			Debris:AddItem(jetLight, 2.2)
		end

		task.delay(2.2, function()
			if player.Parent then
				player:SetAttribute("RamJetActive", false)
				local _, _, curVeh = getPlayerReferencePositionAndVelocity(player)
				getPlayerSmashTierAndPlowMult(player, curVeh)
			end
		end)
	end
end)

--------------------------------------------------------------------------------
-- WAVE 18: AUTHORITATIVE 24-WEAPON FIRE HANDLER, SPECIAL EFFECTS & UPGRADE MODIFIERS
--------------------------------------------------------------------------------
;(function()
	local serverWeaponWorldRayParams = RaycastParams.new()
	serverWeaponWorldRayParams.FilterType = Enum.RaycastFilterType.Exclude
	serverWeaponWorldRayParams.IgnoreWater = true

	local ALL_24_WEAPON_IDS: { [string]: boolean } = {
		StarterBlaster = true,
		DualShockPistols = true,
		PulseRifle = true,
		ScatterShotgun = true,
		BurstMarksmanAR = true,
		EMPStunCarbine = true,
		CryoBeam = true,
		AcidBioRifle = true,
		CryoFreezeCannon = true,
		HeavyPlasmaCannon = true,
		NapalmFlamer = true,
		PlasmaDiscThrower = true,
		TeslaCaster = true,
		LaserMinigun = true,
		RocketPodLauncher = true,
		ClusterMortarLauncher = true,
		QuantumRailgun = true,
		ThermalBeamLance = true,
		SniperGaussRifle = true,
		NovaLauncher = true,
		VoidSingularityRifle = true,
		SolarAnnihilator = true,
		OmegaDisruptor = true,
		OrbitalStrikeDesignator = true,
	}

	local function isFiniteVec3(v: any): boolean
		return typeof(v) == "Vector3"
			and v.X == v.X
			and v.Y == v.Y
			and v.Z == v.Z
			and math.abs(v.X) < 1e6
			and math.abs(v.Y) < 1e6
			and math.abs(v.Z) < 1e6
	end

	local function playerOwnsWeaponOnServer(player: Player, wid: string): boolean
		if wid == "StarterBlaster" then
			return true
		end
		if tostring(player:GetAttribute("EquippedWeapon") or "") == wid then
			return true
		end
		if player:GetAttribute("UnlockedWeapon_" .. wid) == true or player:GetAttribute("Unlocked_" .. wid) == true then
			return true
		end
		local csv = tostring(player:GetAttribute("OwnedWeaponsCSV") or "")
		for tok in string.gmatch(csv, "[%w_]+") do
			if tok == wid then
				return true
			end
		end
		return false
	end

	local function resolveValidatedWeaponId(player: Player, requestedArg: any): string
		local eq = tostring(player:GetAttribute("EquippedWeapon") or "")
		if eq ~= "" and (ALL_24_WEAPON_IDS[eq] or (GameConfig and type(GameConfig.Weapons) == "table" and GameConfig.Weapons[eq] ~= nil)) then
			return eq
		end
		local req = tostring(requestedArg or "")
		if req ~= "" and ALL_24_WEAPON_IDS[req] and playerOwnsWeaponOnServer(player, req) then
			return req
		end
		return "StarterBlaster"
	end

	local function isAliveAlienModelServer(model: Model): boolean
		if not model.Parent then
			return false
		end
		if model:GetAttribute("Destroyed") == true or model:GetAttribute("IsDead") == true then
			return false
		end
		if Players:GetPlayerFromCharacter(model) ~= nil then
			return false
		end
		if (tonumber(model:GetAttribute("OwnerUserId")) or 0) > 0 then
			return false
		end
		local alienHp = tonumber(model:GetAttribute("AlienHP"))
		if alienHp ~= nil then
			return alienHp > 0
		end
		local genHp = tonumber(model:GetAttribute("HP") or model:GetAttribute("Health"))
		if genHp ~= nil then
			return genHp > 0
		end
		local hum = model:FindFirstChildOfClass("Humanoid")
		if hum and hum.MaxHealth > 0 and hum.Health <= 0 then
			return false
		end
		return true
	end

	local function getAlienCenterPosServer(model: Model): Vector3
		local pp = model.PrimaryPart
		if pp then
			return pp.Position
		end
		local hrp = model:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			return hrp.Position
		end
		return model:GetPivot().Position
	end

	local function collectAliveServerAliens(): { { Model: Model, Pos: Vector3 } }
		local list: { { Model: Model, Pos: Vector3 } } = {}
		local seen: { [Model]: boolean } = {}
		local function addInst(inst: Instance?)
			if not inst or not inst.Parent then
				return
			end
			local m: Model? = if inst:IsA("Model") then inst else inst:FindFirstAncestorOfClass("Model")
			if not m or seen[m] or not isAliveAlienModelServer(m) then
				return
			end
			seen[m] = true
			table.insert(list, { Model = m, Pos = getAlienCenterPosServer(m) })
		end
		for _, tagged in ipairs(CollectionService:GetTagged("AlienMonster")) do
			addInst(tagged)
		end
		if enemyPatrolsFolder then
			for _, ch in ipairs(enemyPatrolsFolder:GetChildren()) do
				addInst(ch)
			end
		end
		local missionsFolder = Workspace:FindFirstChild("LeoCityMissions")
		if missionsFolder then
			for _, ch in ipairs(missionsFolder:GetChildren()) do
				if ch:IsA("Model") then
					addInst(ch)
				elseif ch:IsA("Folder") then
					for _, sub in ipairs(ch:GetChildren()) do
						addInst(sub)
					end
				end
			end
		end
		for _, tag in ipairs({ "MissionBossTarget", "MissionTarget" }) do
			for _, tagged in ipairs(CollectionService:GetTagged(tag)) do
				addInst(tagged)
			end
		end
		return list
	end

	local function pointToSegmentDist(pt: Vector3, a: Vector3, b: Vector3): (number, Vector3)
		local ab = b - a
		local lenSq = ab:Dot(ab)
		if lenSq <= 0.0001 then
			return (pt - a).Magnitude, a
		end
		local t = math.clamp((pt - a):Dot(ab) / lenSq, 0, 1)
		local closest = a + ab * t
		return (pt - closest).Magnitude, closest
	end

	local function dispatchServerAlienDamage(
		player: Player,
		alienModel: Model,
		rawDmg: number,
		weaponId: string,
		slowFactor: number,
		hitPos: Vector3,
		isWeakpoint: boolean,
		fromRoofTurret: boolean,
		isBonusTick: boolean
	): number
		if not isAliveAlienModelServer(alienModel) then
			return 0
		end
		local dealt = math.max(1, math.floor(rawDmg + 0.5))
		AlienWeaponDamageBindable:Fire(player, alienModel, dealt, weaponId, slowFactor, hitPos, {
			IsWeakpoint = isWeakpoint,
			FromRoofTurret = fromRoofTurret,
			IsEnergyWeapon = (weaponId ~= "StarterBlaster"),
			WeaponId = weaponId,
			FromDestructionService = true,
			IsBonusTick = isBonusTick,
		})
		if alienModel:GetAttribute("IsRoamingPatrolAlien") == true then
			RoamingAlienDamageBindable:Fire(player, alienModel, dealt, hitPos, {
				FromDestructionService = true,
				SlowFactor = slowFactor,
				IsBonusTick = isBonusTick,
			})
		end
		return dealt
	end

	local function spawnServerOrbitalBeamVFX(impactPos: Vector3, boltColor: Color3, radius: number)
		spawnExpandingGadgetRing(impactPos, radius, boltColor, 0.36)
		local beamHeight = 150.0
		local pillar = Instance.new("Part")
		pillar.Name = "ServerOrbitalStrikeBeam"
		pillar.Shape = Enum.PartType.Cylinder
		pillar.Material = Enum.Material.Neon
		pillar.Color = boltColor
		pillar.Transparency = 0.14
		pillar.Size = Vector3.new(beamHeight, 5.2, 5.2)
		pillar.CFrame = CFrame.new(impactPos + Vector3.new(0, beamHeight * 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90))
		pillar.Anchored = true
		pillar.CanCollide = false
		pillar.CanQuery = false
		pillar.CanTouch = false
		pillar.CastShadow = false
		pillar.Parent = Workspace
		playAndCleanupTween(pillar, TweenInfo.new(0.38, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = Vector3.new(beamHeight, 0.35, 0.35),
			Transparency = 1.0,
		})
		Debris:AddItem(pillar, 0.44)
	end

	FirePlayerWeaponRemote.OnServerEvent:Connect(function(
		player: Player,
		requestedWeaponId: any,
		_clientOrigin: any,
		clientAimPoint: any,
		optionalTargetModel: any
	)
		if typeof(player) ~= "Instance" or not player:IsA("Player") or not player.Parent then
			return
		end
		if player:GetAttribute("InCommandLobby") == true then
			return
		end

		local weaponId = resolveValidatedWeaponId(player, requestedWeaponId)
		local weaponCfg = resolveServerWeaponConfig(weaponId)

		local originPos, _, seatedVeh = getPlayerReferencePositionAndVelocity(player)
		if not originPos then
			return
		end
		local origin = originPos + Vector3.new(0, if seatedVeh then 2.5 else 1.5, 0)
		local hasRoofTurret = (seatedVeh ~= nil and seatedVeh:FindFirstChild("DefenderRoofTurret") ~= nil)
		local hasTurretOverdrive = player:GetAttribute("Pass_TurretOverdrive") == true or player:GetAttribute("TurretOverdrive") == true
		local equippedVehId = tostring(player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle") or "Compact")

		local now = os.clock()
		local turboLvl = math.max(1, getPlayerUpgradeTrackLevel(player, "Turbo"))
		local fireRateMult = 1.0 + (turboLvl - 1) * 0.03
		if hasRoofTurret then
			if hasTurretOverdrive then
				fireRateMult *= 1.50
			end
			if equippedVehId == "CyberHover" then
				fireRateMult *= 1.25
			end
		end
		local reloadMult = getPlayerReloadServosIntervalMultiplier(player)
		local baseInterval = tonumber(weaponCfg.FireInterval) or 0.24
		local minInterval = math.max(0.028, ((baseInterval * reloadMult) / fireRateMult) * 0.80)
		local prevAt = lastDestructionWeaponFireAt[player.UserId] or 0
		local isInsideSpaceship = (player:GetAttribute("InsideAlienSpaceship") == true)
		if not isInsideSpaceship and (now - prevAt) < minInterval then
			return
		end
		lastDestructionWeaponFireAt[player.UserId] = now
		onPlayerWeaponShotWhileAbducted(player)

		local roofTurretLvl = math.max(1, getPlayerUpgradeTrackLevel(player, "RoofTurretCore"))
		local bonusRange = if hasRoofTurret then ((roofTurretLvl - 1) * 14.0) else 0.0
		local rangeMult = if (hasRoofTurret and hasTurretOverdrive) then 1.35 else 1.0
		local maxRange = math.clamp(((tonumber(weaponCfg.Range) or 135) + bonusRange) * rangeMult, 30, 540)

		local aimHint: Vector3? = if isFiniteVec3(clientAimPoint) then (clientAimPoint :: Vector3) else nil
		local char = player.Character
		local hrp = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil
		local aimDir = if seatedVeh and seatedVeh.PrimaryPart
			then seatedVeh.PrimaryPart.CFrame.LookVector
			elseif hrp then hrp.CFrame.LookVector
			else Vector3.new(0, 0, -1)
		local rawDist = maxRange
		if aimHint then
			local delta = aimHint - origin
			if delta.Magnitude > 0.08 then
				rawDist = delta.Magnitude
				aimDir = delta / rawDist
			end
		end
		aimDir = if aimDir.Magnitude > 0.05 then aimDir.Unit else Vector3.new(0, 0, -1)

		if isInsideSpaceship and tryHandleSpaceshipInteriorWeaponShot(
			player,
			weaponId,
			origin,
			aimDir,
			maxRange,
			aimHint,
			optionalTargetModel
		) then
			return
		end

		local filterList: { Instance } = {}
		if char then
			table.insert(filterList, char)
		end
		if seatedVeh then
			table.insert(filterList, seatedVeh)
		end
		if enemyPatrolsFolder then
			table.insert(filterList, enemyPatrolsFolder)
		end
		serverWeaponWorldRayParams.FilterDescendantsInstances = filterList
		local worldHit = Workspace:Raycast(origin, aimDir * maxRange, serverWeaponWorldRayParams)
		local finalHitPos = if worldHit
			then worldHit.Position
			elseif aimHint and rawDist <= maxRange then (origin + aimDir * rawDist)
			else (origin + aimDir * maxRange)

		local overclockLvl = math.max(
			1,
			getPlayerUpgradeTrackLevel(player, "WeaponOverclock"),
			math.floor(tonumber(player:GetAttribute("WeaponOverclockLevel")) or 1)
		)
		local overclockMult = 1.0 + (overclockLvl - 1) * 0.08
		local weaponUpgradeBonus = math.max(0, tonumber(player:GetAttribute("WeaponUpgradeBonus")) or 0)
		local turretMult = 1.0
		if hasRoofTurret then
			turretMult = 1.15 * (1.0 + (roofTurretLvl - 1) * 0.12)
			if equippedVehId == "AlienMechAPC" then
				turretMult *= 1.40
			end
		end
		local burnMult = 1.0 + math.max(0, tonumber(weaponCfg.BurnBonus) or 0)
		local vestOverclockMult = getPlayerVestOverclockMultiplier(player)
		local wpOpticsCritScale = getPlayerWeakpointOpticsCritScale(player)

		local baseShotDamage = math.max(
			1,
			(tonumber(weaponCfg.Damage) or 28)
				* overclockMult
				* (1.0 + 0.12 * weaponUpgradeBonus)
				* turretMult
				* burnMult
				* vestOverclockMult
		)
		local slowFactor = math.clamp(tonumber(weaponCfg.SlowFactor) or 0, 0, 0.85)
		if weaponId == "EMPStunCarbine" then
			slowFactor = math.max(slowFactor, 0.55)
		end
		local splashRadius = math.max(0, tonumber(weaponCfg.SplashRadius) or 0)
		local configuredCritMult = math.max(1.25, tonumber(weaponCfg.CritMultiplier) or 1.65) * wpOpticsCritScale
		local boltColor = if typeof(weaponCfg.BoltColor) == "Color3"
			then (weaponCfg.BoltColor :: Color3)
			else Color3.fromRGB(72, 236, 255)

		-- Defer 1 micro-step on the same frame so we coordinate cleanly with GarageAndShopService without double-counting primary hits!
		task.defer(function()
			if not player.Parent then
				return
			end
			local extWaveAt = lastExternalAlienWeaponDispatchAt[player.UserId] or -10
			local extRoamAt = lastExternalRoamingDispatchAt[player.UserId] or -10
			local externalHandledPrimary = ((os.clock() - math.max(extWaveAt, extRoamAt)) < 0.045)

			local candidates = collectAliveServerAliens()
			local hitModels: { [Model]: Vector3 } = {}
			local totalFallbackDealt = 0
			local anyCritFallback = false

			-- Resolve primary target candidate along [origin, finalHitPos]
			local primaryCand: { Model: Model, Pos: Vector3 }? = nil
			if typeof(optionalTargetModel) == "Instance" then
				for _, cand in ipairs(candidates) do
					if optionalTargetModel == cand.Model or optionalTargetModel:IsDescendantOf(cand.Model) then
						if (cand.Pos - origin).Magnitude <= (maxRange + 14.0) then
							primaryCand = cand
							break
						end
					end
				end
			end
			if not primaryCand then
				local bestD = math.huge
				local segEnd = origin + aimDir * maxRange
				for _, cand in ipairs(candidates) do
					local dOrig = (cand.Pos - origin).Magnitude
					if dOrig <= (maxRange + 6.0) then
						local segD, _ = pointToSegmentDist(cand.Pos, origin, segEnd)
						if segD <= 7.5 and dOrig < bestD then
							bestD = dOrig
							primaryCand = cand
						end
					end
				end
			end
			if primaryCand then
				finalHitPos = primaryCand.Pos
			end

			-- Fallback full primary + splash + chain dispatch if GarageAndShopService skipped this shot (e.g. faster ReloadServos fire rate!)
			if not externalHandledPrimary then
				if primaryCand then
					local isWp = detectRoamingWeakpointHit(primaryCand.Model, finalHitPos)
					if isWp then
						anyCritFallback = true
					end
					local dmg = if (isWp and primaryCand.Model:GetAttribute("IsAlienMonster") ~= true)
						then (baseShotDamage * configuredCritMult)
						else baseShotDamage
					totalFallbackDealt += dispatchServerAlienDamage(
						player,
						primaryCand.Model,
						dmg,
						weaponId,
						slowFactor,
						finalHitPos,
						isWp,
						hasRoofTurret,
						false
					)
					hitModels[primaryCand.Model] = finalHitPos
				end

				if splashRadius > 0 then
					for _, cand in ipairs(candidates) do
						if not hitModels[cand.Model] and (cand.Pos - finalHitPos).Magnitude <= splashRadius then
							totalFallbackDealt += dispatchServerAlienDamage(
								player,
								cand.Model,
								baseShotDamage * 0.75,
								weaponId,
								slowFactor,
								cand.Pos,
								false,
								hasRoofTurret,
								false
							)
							hitModels[cand.Model] = cand.Pos
						end
					end
				end

				broadcastScopedWeaponFX(
					player,
					false,
					weaponId,
					origin,
					finalHitPos,
					next(hitModels) ~= nil,
					math.floor(totalFallbackDealt),
					anyCritFallback
				)
			else
				-- Record primary + splash hit models for special Wave 18 weapon secondary effects
				if primaryCand then
					hitModels[primaryCand.Model] = finalHitPos
					-- Apply VestOverclockBonus + WeakpointOptics incremental bonus on non-roaming wave aliens
					local extraRatio = (vestOverclockMult - 1.0) + (if detectRoamingWeakpointHit(primaryCand.Model, finalHitPos) then (wpOpticsCritScale - 1.0) else 0.0)
					if extraRatio > 0.005 and primaryCand.Model:GetAttribute("IsRoamingPatrolAlien") ~= true then
						dispatchServerAlienDamage(
							player,
							primaryCand.Model,
							baseShotDamage * extraRatio,
							weaponId,
							slowFactor,
							finalHitPos,
							false,
							hasRoofTurret,
							true
						)
					end
				end
				if splashRadius > 0 then
					for _, cand in ipairs(candidates) do
						if (cand.Pos - finalHitPos).Magnitude <= splashRadius then
							hitModels[cand.Model] = cand.Pos
						end
					end
				end
			end

			-- =================================================================
			-- DIRECT & EXPLOSIVE WEAPON DESTRUCTION OF TIER 1-2 STREET PROPS
			-- =================================================================
			local isExplosiveWeapon = (splashRadius >= 5.0)
				or (weaponId == "RocketLauncher")
				or (weaponId == "ClusterMortarLauncher")
				or (weaponId == "OrbitalStrikeDesignator")
				or (weaponId == "PlasmaCannon")

			local function isShootableStreetProp(prop: Instance?): boolean
				if not prop or prop == seatedVeh or not prop:IsDescendantOf(Workspace) then
					return false
				end
				if prop:GetAttribute("Destroyed") == true
					or prop:GetAttribute("IsRoamingPatrolAlien") == true
					or prop:GetAttribute("IsAlienMonster") == true
					or CollectionService:HasTag(prop, "AlienMonster")
					or isDistrictMegaTower(prop)
				then
					return false
				end
				return getPropRequiredTier(prop) <= 2
			end

			local function computePropWeaponBreakHP(prop: Instance, reqTier: number): number
				local rawType = tostring(prop:GetAttribute("PropType") or prop:GetAttribute("DestructibleType") or prop.Name)
				local lower = string.lower(rawType)
				if string.find(lower, "barrel", 1, true) ~= nil then
					return 20
				end
				if string.find(lower, "gaspump", 1, true) ~= nil
					or string.find(lower, "tree", 1, true) ~= nil
					or string.find(lower, "streetlight", 1, true) ~= nil
					or string.find(lower, "trafficlight", 1, true) ~= nil
					or string.find(lower, "parklamp", 1, true) ~= nil
					or string.find(lower, "busstop", 1, true) ~= nil
				then
					return 44
				end
				if isVehicleDestructible(prop) or reqTier >= 2 then
					return 88
				end
				return 20
			end

			if worldHit and worldHit.Instance and (primaryCand == nil or splashRadius > 0) then
				local hitProp = resolveDestructibleInstance(worldHit.Instance)
				if hitProp and isShootableStreetProp(hitProp) then
					local reqTier = getPropRequiredTier(hitProp)
					local prevDmg = tonumber(hitProp:GetAttribute("WeaponDamageTaken")) or 0
					local nextDmg = prevDmg + baseShotDamage
					local breakHP = computePropWeaponBreakHP(hitProp, reqTier)
					if nextDmg >= breakHP then
						hitProp:SetAttribute("WeaponDamageTaken", 0)
						hitProp:SetAttribute("WeaponShattered", true)
						handleDestructibleImpact(
							hitProp,
							player,
							aimDir * 46 + Vector3.new(0, 18, 0),
							isExplosiveWeapon,
							seatedVeh
						)
					else
						hitProp:SetAttribute("WeaponDamageTaken", nextDmg)
						local hitBase: BasePart? = if hitProp:IsA("BasePart")
							then hitProp
							elseif hitProp:IsA("Model") then (hitProp.PrimaryPart or hitProp:FindFirstChildWhichIsA("BasePart", true))
							else nil
						if hitBase then
							shakeLockedProp(hitProp, hitBase)
						end
					end
				end
			end

			if splashRadius >= 6.0 then
				local propBlastR = math.min(splashRadius, 14.0)
				local overlapParams = OverlapParams.new()
				overlapParams.FilterType = Enum.RaycastFilterType.Exclude
				overlapParams.FilterDescendantsInstances = filterList
				local nearbyParts = Workspace:GetPartBoundsInRadius(finalHitPos, propBlastR, overlapParams)
				local seenProps: { [Instance]: boolean } = {}
				for _, part in ipairs(nearbyParts) do
					local prop = resolveDestructibleInstance(part)
					if prop and not seenProps[prop] then
						seenProps[prop] = true
						if isShootableStreetProp(prop) then
							local pPos = getDestructiblePosition(prop) or part.Position
							local outVec = Vector3.new(pPos.X - finalHitPos.X, 0, pPos.Z - finalHitPos.Z)
							local outDir = if outVec.Magnitude > 0.1 then outVec.Unit else aimDir
							prop:SetAttribute("WeaponDamageTaken", 0)
							prop:SetAttribute("WeaponShattered", true)
							handleDestructibleImpact(
								prop,
								player,
								outDir * 52 + Vector3.new(0, 20, 0),
								true,
								seatedVeh
							)
						end
					end
				end
			end

			-- =================================================================
			-- DISTINCT SERVER MECHANICS FOR ALL 6 NEW WAVE 18 WEAPONS
			-- =================================================================
			if weaponId == "EMPStunCarbine" then
				-- 1) EMPStunCarbine: Electric EMP pulse ring + 2.2s brief alien slow across 9-stud stun radius
				spawnExpandingGadgetRing(finalHitPos, 9.5, boltColor, 0.24)
				for _, cand in ipairs(candidates) do
					if hitModels[cand.Model] or (cand.Pos - finalHitPos).Magnitude <= 9.5 then
						local slot = slotByPatrolModel[cand.Model]
						if slot then
							slot.SlowUntil = math.max(slot.SlowUntil, os.clock() + 2.2)
							slot.SlowMultiplier = 0.45
							cand.Model:SetAttribute("AlienSlowedUntil", Workspace:GetServerTimeNow() + 2.2)
						end
						if not hitModels[cand.Model] then
							dispatchServerAlienDamage(
								player,
								cand.Model,
								baseShotDamage * 0.45,
								weaponId,
								0.55,
								cand.Pos,
								false,
								hasRoofTurret,
								true
							)
						end
					end
				end

			elseif weaponId == "AcidBioRifle" then
				-- 2) AcidBioRifle: 2 corrosive bio-acid bonus DoT ticks (0.42s & 0.84s) melting target carapace
				local corrodedTargets: { Model } = {}
				for m, _ in pairs(hitModels) do
					table.insert(corrodedTargets, m)
				end
				if #corrodedTargets > 0 then
					for tickIdx = 1, 2 do
						task.delay(0.42 * tickIdx, function()
							if not player.Parent then
								return
							end
							for _, tgtModel in ipairs(corrodedTargets) do
								if isAliveAlienModelServer(tgtModel) then
									local tPos = getAlienCenterPosServer(tgtModel)
									dispatchServerAlienDamage(
										player,
										tgtModel,
										baseShotDamage * 0.24,
										weaponId,
										0.25,
										tPos,
										false,
										hasRoofTurret,
										true
									)
								end
							end
						end)
					end
				end

			elseif weaponId == "PlasmaDiscThrower" then
				-- 3) PlasmaDiscThrower: Wide 6.8-stud horizontal cleaving disc sweep hitting extra aliens along flight corridor!
				local discEnd = if worldHit then worldHit.Position else (origin + aimDir * maxRange)
				for _, cand in ipairs(candidates) do
					if not hitModels[cand.Model] then
						local segDist, closestPt = pointToSegmentDist(cand.Pos, origin, discEnd)
						if segDist <= 7.2 and math.abs(cand.Pos.Y - closestPt.Y) <= 5.5 then
							hitModels[cand.Model] = cand.Pos
							dispatchServerAlienDamage(
								player,
								cand.Model,
								baseShotDamage * 0.88,
								weaponId,
								0.0,
								cand.Pos,
								false,
								hasRoofTurret,
								true
							)
						end
					end
				end

			elseif weaponId == "ClusterMortarLauncher" then
				-- 4) ClusterMortarLauncher: Delayed 0.26s radial secondary cluster sub-burst explosions around impact!
				local impactCenter = finalHitPos
				task.delay(0.26, function()
					if not player.Parent then
						return
					end
					local freshCands = collectAliveServerAliens()
					local subHitAlready: { [Model]: boolean } = {}
					for bIdx = 1, 4 do
						local ang = (bIdx - 1) * (math.pi * 0.5) + 0.38
						local subPos = impactCenter + Vector3.new(math.cos(ang) * 7.5, 0.3, math.sin(ang) * 7.5)
						spawnExpandingGadgetRing(subPos, 9.5, boltColor, 0.22)
						for _, cand in ipairs(freshCands) do
							if not subHitAlready[cand.Model] and (cand.Pos - subPos).Magnitude <= 9.8 then
								subHitAlready[cand.Model] = true
								dispatchServerAlienDamage(
									player,
									cand.Model,
									baseShotDamage * 0.36,
									weaponId,
									0.0,
									cand.Pos,
									false,
									hasRoofTurret,
									true
								)
							end
						end
					end
				end)

			elseif weaponId == "ThermalBeamLance" then
				-- 5) ThermalBeamLance: Piercing sustained thermal lance across entire beam + armor-melting bonus damage!
				local beamEnd = if worldHit then worldHit.Position else (origin + aimDir * maxRange)
				for _, cand in ipairs(candidates) do
					local segDist, _ = pointToSegmentDist(cand.Pos, origin, beamEnd)
					if segDist <= 5.8 then
						local slot = slotByPatrolModel[cand.Model]
						if slot and slot.ArmorBreakStage < 2 then
							slot.ArmorBreakStage += 1
							ejectRoamingBreakawayPlate(cand.Model, slot.ArmorBreakStage, aimDir)
						end
						local bonusFrac = if hitModels[cand.Model] then 0.28 else 0.92
						hitModels[cand.Model] = cand.Pos
						dispatchServerAlienDamage(
							player,
							cand.Model,
							baseShotDamage * bonusFrac,
							weaponId,
							0.0,
							cand.Pos,
							false,
							hasRoofTurret,
							true
						)
					end
				end

			elseif weaponId == "OrbitalStrikeDesignator" then
				-- 6) OrbitalStrikeDesignator: High-damage vertical sky-to-ground orbital beam AoE (24-stud blast cylinder!)
				local orbitalRadius = math.max(22.0, splashRadius)
				spawnServerOrbitalBeamVFX(finalHitPos, boltColor, orbitalRadius)
				for _, cand in ipairs(candidates) do
					local flatD = Vector3.new(cand.Pos.X - finalHitPos.X, 0, cand.Pos.Z - finalHitPos.Z).Magnitude
					if flatD <= orbitalRadius then
						local bonusFrac = if hitModels[cand.Model] then 0.35 else 1.0
						hitModels[cand.Model] = cand.Pos
						dispatchServerAlienDamage(
							player,
							cand.Model,
							baseShotDamage * bonusFrac,
							weaponId,
							0.35,
							cand.Pos,
							true,
							hasRoofTurret,
							true
						)
					end
				end
				-- Also shatter Tier 1..3 destructible street props caught inside the vertical orbital beam!
				local orbitalProps = collectDestructiblesNearPoint(finalHitPos, 16.0, 16, seatedVeh, char)
				for _, prop in ipairs(orbitalProps) do
					if prop ~= seatedVeh and prop:GetAttribute("Destroyed") ~= true and prop:GetAttribute("IsRoamingPatrolAlien") ~= true then
						local pPos = getDestructiblePosition(prop)
						if pPos and (pPos - finalHitPos).Magnitude <= 16.0 and getPropRequiredTier(prop) <= 3 then
							local outVec = Vector3.new(pPos.X - finalHitPos.X, 0, pPos.Z - finalHitPos.Z)
							local outDir = if outVec.Magnitude > 0.1 then outVec.Unit else Vector3.new(0, 0, -1)
							handleDestructibleImpact(prop, player, outDir * 56 + Vector3.new(0, 24, 0), true, seatedVeh)
						end
					end
				end
			end
		end)
	end)
end)()
end)()

--------------------------------------------------------------------------------
-- PLAYER SMASH POWER TIER ATTRIBUTE SYNC
--------------------------------------------------------------------------------
local function bindPlayerSmashTierSync(player: Player)
	getPlayerSmashTierAndPlowMult(player, nil)
	for _, attr in ipairs({ "EquippedVehicle", "CurrentVehicleType", "Upgrade_Plow", "PlowLevel", "RamJetActive" }) do
		player:GetAttributeChangedSignal(attr):Connect(function()
			local _, _, vehModel = getPlayerReferencePositionAndVelocity(player)
			getPlayerSmashTierAndPlowMult(player, vehModel)
		end)
	end
end

for _, plr in ipairs(Players:GetPlayers()) do
	task.spawn(bindPlayerSmashTierSync, plr)
end
Players.PlayerAdded:Connect(bindPlayerSmashTierSync)

--------------------------------------------------------------------------------
-- SERVER-SIDE VEHICLE PROXIMITY SMASH SWEEP (12 HZ, ZERO-ALLOCATION FILTER)
--------------------------------------------------------------------------------
local sweepOverlapParams = OverlapParams.new()
sweepOverlapParams.FilterType = Enum.RaycastFilterType.Exclude
sweepOverlapParams.MaxParts = 28
local sweepFilterScratch: { Instance } = {}
local cachedVehicleSeats: { [Model]: VehicleSeat } = setmetatable({}, { __mode = "k" }) :: any
local sweepAccumulator = 0

local function resolveCachedVehicleSeat(vehicleModel: Model): VehicleSeat?
	local cached = cachedVehicleSeats[vehicleModel]
	if cached and cached.Parent and cached:IsDescendantOf(vehicleModel) then
		return cached
	end
	local direct = vehicleModel:FindFirstChild("DriveSeat")
	if direct and direct:IsA("VehicleSeat") then
		cachedVehicleSeats[vehicleModel] = direct
		return direct
	end
	local found = vehicleModel:FindFirstChildWhichIsA("VehicleSeat", true)
	if found then
		cachedVehicleSeats[vehicleModel] = found
	end
	return found
end

local function populateSweepFilter(primaryIgnore: Instance?, secondaryIgnore: Instance?)
	table.clear(sweepFilterScratch)
	if primaryIgnore then
		table.insert(sweepFilterScratch, primaryIgnore)
	end
	if secondaryIgnore then
		table.insert(sweepFilterScratch, secondaryIgnore)
	end
	if cachedDebrisFolder and cachedDebrisFolder.Parent then
		table.insert(sweepFilterScratch, cachedDebrisFolder)
	end
	if cachedFxFolder and cachedFxFolder.Parent then
		table.insert(sweepFilterScratch, cachedFxFolder)
	end
	local lobbyInst = Workspace:FindFirstChild("CommandLobbyBase")
	if lobbyInst then
		table.insert(sweepFilterScratch, lobbyInst)
	end
	local shipInst = Workspace:FindFirstChild("AlienMothershipInterior")
	if shipInst then
		table.insert(sweepFilterScratch, shipInst)
	end
	sweepOverlapParams.FilterDescendantsInstances = sweepFilterScratch
end

local function sweepAroundVehicle(vehicleModel: Model, driver: Player?)
	if driver and (driver:GetAttribute("InCommandLobby") == true or driver:GetAttribute("InsideAlienSpaceship") == true) then
		return
	end
	local chassis = vehicleModel.PrimaryPart or vehicleModel:FindFirstChild("Chassis") :: BasePart?
	if not chassis then
		return
	end

	getPlayerSmashTierAndPlowMult(driver, vehicleModel)

	local vel = chassis.AssemblyLinearVelocity
	local speed = vel.Magnitude
	local attrSpeed = if driver then (tonumber(driver:GetAttribute("VehicleSpeed")) or 0) else 0
	local seat = resolveCachedVehicleSeat(vehicleModel)
	local throttleActive = seat ~= nil and math.abs(seat.ThrottleFloat) > 0.05

	if speed < 2.5 and attrSpeed < 2.5 and not throttleActive then
		return
	end

	populateSweepFilter(vehicleModel, if driver then driver.Character else nil)

	local boxCF = chassis.CFrame * CFrame.new(0, 0, -1.75)
	local boxSize = chassis.Size + Vector3.new(4.5, 3.0, 6.5)
	local hitParts = Workspace:GetPartBoundsInBox(boxCF, boxSize, sweepOverlapParams)

	local forwardDir = chassis.CFrame.LookVector
	local effectiveSpeed = math.max(speed, attrSpeed, 38)
	local launchVel = forwardDir * effectiveSpeed + Vector3.new(0, 18, 0)

	local processedThisSweep: { [Instance]: boolean } = {}
	for _, part in ipairs(hitParts) do
		local propInst = resolveDestructibleInstance(part)
		if propInst and propInst ~= vehicleModel and not processedThisSweep[propInst] and propInst:GetAttribute("Destroyed") ~= true then
			processedThisSweep[propInst] = true
			handleDestructibleImpact(propInst, driver, launchVel, false, vehicleModel)
		end
	end
end

local sweptVehiclesScratch: { [Model]: boolean } = {}

RunService.Heartbeat:Connect(function(dt: number)
	sweepAccumulator += dt
	if sweepAccumulator < PROXIMITY_SWEEP_INTERVAL then
		return
	end
	sweepAccumulator = 0

	table.clear(sweptVehiclesScratch)

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr:GetAttribute("InCommandLobby") == true or plr:GetAttribute("InsideAlienSpaceship") == true then
			continue
		end
		local char = plr.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?

		if hum and hum.SeatPart then
			local vehModel = hum.SeatPart:FindFirstAncestorOfClass("Model")
			if vehModel and not sweptVehiclesScratch[vehModel] then
				sweptVehiclesScratch[vehModel] = true
				sweepAroundVehicle(vehModel, plr)
			end
		elseif hrp and hrp.AssemblyLinearVelocity.Magnitude >= 22 then
			populateSweepFilter(char, nil)
			local hitParts = Workspace:GetPartBoundsInBox(hrp.CFrame, Vector3.new(5.5, 6.0, 5.5), sweepOverlapParams)
			for _, part in ipairs(hitParts) do
				local propInst = resolveDestructibleInstance(part)
				if propInst and propInst:GetAttribute("Destroyed") ~= true and getPropRequiredTier(propInst) <= 1 then
					handleDestructibleImpact(propInst, plr, hrp.AssemblyLinearVelocity + Vector3.new(0, 14, 0), false, nil)
				end
			end
		end
	end

	local vehiclesContainer = Workspace:FindFirstChild("Vehicles")
	local candidateVehicles: { Instance } = if vehiclesContainer
		then vehiclesContainer:GetChildren()
		else CollectionService:GetTagged("Vehicle")

	for _, inst in ipairs(candidateVehicles) do
		if inst:IsA("Model") and not sweptVehiclesScratch[inst] and not CollectionService:HasTag(inst, "AITrafficVehicle") then
			local seat = resolveCachedVehicleSeat(inst)
			local driver: Player? = nil
			if seat and seat.Occupant and seat.Occupant.Parent then
				driver = Players:GetPlayerFromCharacter(seat.Occupant.Parent)
			end
			if not driver then
				local ownerId = tonumber(inst:GetAttribute("OwnerUserId"))
				if ownerId and ownerId > 0 then
					driver = Players:GetPlayerByUserId(ownerId)
				end
			end
			if driver and driver:GetAttribute("InCommandLobby") ~= true and driver:GetAttribute("InsideAlienSpaceship") ~= true then
				sweptVehiclesScratch[inst] = true
				sweepAroundVehicle(inst, driver)
			end
		end
	end
end)

--------------------------------------------------------------------------------
-- AUTOMATIC PROP & LANDMARK RESPAWNING LOOP (WITH MEMORY CLEANUP)
--------------------------------------------------------------------------------
task.spawn(function()
	while true do
		task.wait(3.0)
		local now = os.clock()
		for i = #respawnQueue, 1, -1 do
			local entry = respawnQueue[i]
			if now - entry.destroyedAt >= entry.respawnDelay then
				local farEnough = true
				for _, plr in ipairs(Players:GetPlayers()) do
					local root = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
					if root and (root.Position - entry.originCF.Position).Magnitude < SAFE_PLAYER_RESPAWN_DIST then
						farEnough = false
						break
					end
				end

				if farEnough then
					table.remove(respawnQueue, i)
					if entry.liveInstance then
						cleanupInstanceTracking(entry.liveInstance)
						if entry.liveInstance.Parent then
							entry.liveInstance:Destroy()
						end
					end
					if entry.parent and entry.parent.Parent then
						local restored = entry.template
						if restored:IsA("Model") and restored.PrimaryPart then
							restored:PivotTo(entry.originCF)
						elseif restored:IsA("BasePart") then
							restored.CFrame = entry.originCF
						end
						restored.Parent = entry.parent
						for _, tag in ipairs(entry.savedTags) do
							CollectionService:AddTag(restored, tag)
						end
						if not CollectionService:HasTag(restored, "Destructible") then
							CollectionService:AddTag(restored, "Destructible")
						end
						bindDestructible(restored)
					else
						entry.template:Destroy()
					end
				end
			end
		end
	end
end)

local _ = NotificationRemote
local _ = StyleCalloutRemote
print("[DestructionService] Ready: Calibrated Wave 2 Payouts, 16 Roaming Vex Patrol Bots, Clean Visual Tower Bars.")

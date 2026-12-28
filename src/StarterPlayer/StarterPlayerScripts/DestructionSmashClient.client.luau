--!strict
--[[
	DestructionSmashClient.client.luau
	World of Destruction - Defend Leo's City (Wave 11)

	1. Zero-Resistance, Zero-Latency Client Bumper Smash Sweep & 5-Tier Destruction Power System:
	   - Single Vehicle Physics Writer Compliance (VehicleClientController owns driving velocity, brake lights & drift trails).
	   - Shared GameConfig.ComputeSmashPowerTier(baseTier, plowLevel) formula.
	   - Single Server Remote (Remotes.SmashProp) + Frame-0 WODClientPredictedImpact BindableEvent.
	2. Responsive Auto-Fire Weapon Shooting Both On-Foot AND In-Car:
	   - Fires equipped weapon (localPlayer:GetAttribute("EquippedWeapon") or "StarterBlaster") seamlessly
	     while walking on foot OR seated in a vehicle (shooting from DefenderRoofTurret!).
	   - Inputs: MouseButton1 hold (when not clicking a GUI button), [F] hold, Gamepad ButtonR1 hold,
	     TouchFireWeapon == true hold, and single-shot TriggerWeaponShot attribute.
	   - Kid-Friendly Smart Aim-Assist (Ages 4-10):
	     * Camera ray through mouse cursor on PC (on foot / mouse-aim) or screen center on Gamepad / Mobile / Driving.
	     * Scans CollectionService:GetTagged("AlienMonster") within weaponCfg.Range: locks onto alive aliens
	       directly under cursor ray OR within a forgiving 14-degree cone (18-degree cone ahead when driving!),
	       setting WeaponTargetLocked = true/false for GameHUD's green reticle.
	     * Smoothly rotates on-foot character horizontally toward aim direction while firing and smoothly pivots
	       vehicle's DefenderRoofTurret toward the target alien!
	3. Juicy 3D Sci-Fi Laser, Plasma, Cryo & Tesla Lightning VFX + Clean Floating Damage Numbers:
	   - Instant local frame-0 muzzle flash & beam/bolt prediction for localPlayer + remote squadmate VFX
	     via Remotes.WeaponFXBroadcast (skipping duplicate bolt geometry when shooter == localPlayer while
	     always showing server-confirmed "-36" / "-210" floating damage pops on hit!).
]]

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer

if localPlayer:GetAttribute("OnFootCameraMode") == nil then
	localPlayer:SetAttribute("OnFootCameraMode", "FirstPerson")
end
if localPlayer:GetAttribute("IsAimingDownSights") == nil then
	localPlayer:SetAttribute("IsAimingDownSights", false)
end
localPlayer:SetAttribute("WeaponClientControllerActive", true)

local GameConfig: any = nil
local Remotes: any = nil
do
	local shared = ReplicatedStorage:WaitForChild("Shared", 10)
	if shared then
		local gcMod = shared:FindFirstChild("GameConfig") or shared:WaitForChild("GameConfig", 5)
		if gcMod and gcMod:IsA("ModuleScript") then
			local ok, mod = pcall(require, gcMod)
			if ok then
				GameConfig = mod
			end
		end
		local remMod = shared:FindFirstChild("Remotes") or shared:WaitForChild("Remotes", 5)
		if remMod and remMod:IsA("ModuleScript") then
			local okR, modR = pcall(require, remMod)
			if okR then
				Remotes = modR
			end
		end
	end
end

-- Shared client BindableEvent for zero-latency frame-0 impact sound & camera trauma in CameraAndFXController
local predictedImpactBE: BindableEvent = (function()
	local existing = SoundService:FindFirstChild("WODClientPredictedImpact")
	if existing and existing:IsA("BindableEvent") then
		return existing
	end
	local be = Instance.new("BindableEvent")
	be.Name = "WODClientPredictedImpact"
	be.Parent = SoundService
	return be
end)()

-- Shared client BindableEvent for instant FPS X-hitmarker feedback in GameHUD
local hitmarkerBE: BindableEvent = (function()
	local existing = SoundService:FindFirstChild("WODClientHitmarker")
	if existing and existing:IsA("BindableEvent") then
		return existing
	end
	local be = Instance.new("BindableEvent")
	be.Name = "WODClientHitmarker"
	be.Parent = SoundService
	return be
end)()

local function getRemoteEvent(name: string): RemoteEvent?
	if Remotes and type(Remotes.GetEvent) == "function" then
		local ok, ev = pcall(function()
			return Remotes:GetEvent(name)
		end)
		if ok and ev and ev:IsA("RemoteEvent") then
			return ev
		end
	end
	local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
	if remotesFolder then
		local found = remotesFolder:FindFirstChild(name)
		if found and found:IsA("RemoteEvent") then
			return found
		end
	end
	local rootFound = ReplicatedStorage:FindFirstChild(name)
	if rootFound and rootFound:IsA("RemoteEvent") then
		return rootFound
	end
	return nil
end

local function getRemoteFunction(name: string): RemoteFunction?
	if Remotes and type(Remotes.GetFunction) == "function" then
		local ok, fn = pcall(function()
			return Remotes:GetFunction(name)
		end)
		if ok and fn and fn:IsA("RemoteFunction") then
			return fn
		end
	end
	local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
	if remotesFolder then
		local found = remotesFolder:FindFirstChild(name)
		if found and found:IsA("RemoteFunction") then
			return found
		end
	end
	local rootFound = ReplicatedStorage:FindFirstChild(name)
	if rootFound and rootFound:IsA("RemoteFunction") then
		return rootFound
	end
	return nil
end

--------------------------------------------------------------------------------
-- State & Folders
--------------------------------------------------------------------------------
local locallySmashedProps: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any
local tierBlockedCooldowns: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any
local locallyRammedAliens: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local SMASH_CACHE_TTL = 8.0
local TIER_BLOCK_COOLDOWN = 1.35
local ALIEN_BUMPER_COOLDOWN = 0.28
local WEAKPOINT_CRIT_COS = math.cos(math.rad(6.0))
local lastChitinChipSpawnAt = 0.0

local predictBumperAlienHitFrame0: (
	hitPart: BasePart?,
	explicitAlien: Model?,
	myVehicle: Model,
	chassis: BasePart,
	travelDir: Vector3,
	effectiveSpeed: number,
	playerSmashTier: number
) -> (boolean, boolean)
local scanNearbyCachedAliensForBumperRam: (
	myVehicle: Model,
	chassis: BasePart,
	travelDir: Vector3,
	effectiveSpeed: number,
	playerSmashTier: number
) -> (boolean, boolean)

local overlapParams = OverlapParams.new()
overlapParams.FilterType = Enum.RaycastFilterType.Exclude
local staticOverlapFilter: { Instance } = {}
local cachedOverlapVehicle: Model? = nil
local cachedOverlapChar: Model? = nil

local lastVehicleModel: Model? = nil
local lastRecordedHealth: number = 100
local lastChassisSpeed: number = 0
local lastPreImpactVelocity: Vector3 = Vector3.zero
local lastFrame0SmashAt: number = -10.0
local lastImpactSparkAt: number = 0

local debrisFolder: Folder = (function()
	local f = Workspace:FindFirstChild("WODClientDebris")
	if f and f:IsA("Folder") then
		return f
	end
	local created = Instance.new("Folder")
	created.Name = "WODClientDebris"
	created.Parent = Workspace
	return created
end)()

local weaponVfxFolder: Folder = (function()
	local f = Workspace:FindFirstChild("WODWeaponVFX")
	if f and f:IsA("Folder") then
		return f
	end
	local created = Instance.new("Folder")
	created.Name = "WODWeaponVFX"
	created.Parent = Workspace
	return created
end)()

-- Rolling Frame-Time / FPS Budget Guard + O(1) Event-Driven Folder Child Counters
-- (Eliminates repeated :GetChildren() table allocations and scales secondary sparks/shards on tablets!)
local frameBudget = {
	emaDt = 1 / 60,
	cosmeticScale = 1.0,
	debrisCount = #debrisFolder:GetChildren(),
	weaponVfxCount = #weaponVfxFolder:GetChildren(),
}

debrisFolder.ChildAdded:Connect(function()
	frameBudget.debrisCount += 1
end)
debrisFolder.ChildRemoved:Connect(function()
	frameBudget.debrisCount = math.max(0, frameBudget.debrisCount - 1)
end)
weaponVfxFolder.ChildAdded:Connect(function()
	frameBudget.weaponVfxCount += 1
end)
weaponVfxFolder.ChildRemoved:Connect(function()
	frameBudget.weaponVfxCount = math.max(0, frameBudget.weaponVfxCount - 1)
end)

local function updateCosmeticFrameBudget(rawDt: number)
	local sampleDt = math.clamp(rawDt, 1 / 240, 0.12)
	-- Fast attack on frame spikes (> 26 ms), smooth recovery when framerate stabilizes
	local alpha = if sampleDt > frameBudget.emaDt then 0.24 else 0.08
	frameBudget.emaDt += (sampleDt - frameBudget.emaDt) * alpha

	local tier = tostring(localPlayer:GetAttribute("ActiveGraphicsTier") or "High")
	local tierMult = if tier == "Low" then 0.45 elseif tier == "Medium" then 0.78 else 1.0

	-- 16.7ms (60 FPS) -> 1.0; 24ms (~41 FPS) -> 0.70; 33ms (30 FPS) -> 0.35; >= 42ms -> 0.18
	local perfScale = 1.0
	if frameBudget.emaDt > 0.019 then
		perfScale = math.clamp(1.0 - ((frameBudget.emaDt - 0.019) / 0.025) * 0.82, 0.18, 1.0)
	end
	if sampleDt > 0.036 then
		perfScale = math.min(perfScale, 0.25)
	end
	frameBudget.cosmeticScale = math.clamp(perfScale * tierMult, 0.15, 1.0)
end

local function getActiveDebrisCap(): number
	return math.floor(14 + 34 * frameBudget.cosmeticScale)
end

local function getActiveWeaponVfxCap(): number
	return math.floor(52 + 98 * frameBudget.cosmeticScale)
end

local function scaleCosmeticCount(baseCount: number, minKeep: number): number
	if frameBudget.cosmeticScale >= 0.92 then
		return baseCount
	end
	return math.max(minKeep, math.floor(baseCount * frameBudget.cosmeticScale + 0.5))
end

--------------------------------------------------------------------------------
-- 5-Tier Destruction Power System (Shared GameConfig.ComputeSmashPowerTier)
--------------------------------------------------------------------------------
local VEHICLE_CLASS_BASE_TIER: { [string]: number } = {
	Compact = 1,
	Hatchback = 1,
	Sedan = 2,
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
	CyberHover = 5,
	PhantomBuggy = 5,
	GoldenDozer = 6,
	AlienMechAPC = 6,
}

local PROP_REQUIRED_TIER: { [string]: number } = {
	-- Tier 1
	Crate = 1,
	WoodenCrate = 1,
	JackpotCrate = 1,
	TrafficCone = 1,
	Cone = 1,
	Bollard = 1,
	MedianSafetyBollard = 1,
	PlazaArchBollard = 1,
	Fence = 1,
	FrostpeakParkFenceWall = 1,
	FrostpeakFenceGatePillar = 1,
	Pillar = 1,
	SignPost = 1,
	SceneSignPost = 1,
	ParkingLotSignPost = 1,
	StreetSign = 1,
	Bench = 1,
	StreetBench = 1,
	TrashCan = 1,
	RecyclingBin = 1,
	Mailbox = 1,
	NewspaperBox = 1,
	FoodVendorCart = 1,
	CafePatio = 1,
	ConstructionBarrier = 1,
	FireHydrant = 1,
	Hydrant = 1,
	Tree = 1,
	PalmTree = 1,
	SnowyChristmasTree = 1,
	NordicConiferTree = 1,
	LushPlazaSpruce = 1,
	SpreadingCanopyTree = 1,
	SilverBirchTree = 1,
	Snowman = 1,
	StreetLight = 1,
	ParkLamp = 1,
	TrafficLight = 1,
	BusStop = 1,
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

local MAX_SMASH_TIER = (GameConfig and tonumber(GameConfig.MaxSmashTier)) or 6

local function computeSmashPowerTierShared(baseTier: number, plowLevel: number): number
	if GameConfig and type(GameConfig.ComputeSmashPowerTier) == "function" then
		local ok, res = pcall(GameConfig.ComputeSmashPowerTier, baseTier, plowLevel)
		if ok and type(res) == "number" then
			return math.clamp(math.floor(res), 1, MAX_SMASH_TIER)
		end
	end
	local bonus = if plowLevel >= 4 then 1 else 0
	return math.clamp(math.floor(baseTier + bonus), 1, MAX_SMASH_TIER)
end

local function getPlayerSmashTier(plr: Player?, vehicleModel: Model?): number
	local vClass = ""
	if vehicleModel then
		vClass = tostring(vehicleModel:GetAttribute("VehicleType") or vehicleModel.Name)
	end
	if (vClass == "" or not VEHICLE_CLASS_BASE_TIER[vClass]) and plr then
		vClass = tostring(
			plr:GetAttribute("CurrentVehicleType")
				or plr:GetAttribute("EquippedVehicle")
				or plr:GetAttribute("SelectedVehicle")
				or "Compact"
		)
	end

	local baseTier = VEHICLE_CLASS_BASE_TIER[vClass]
	if not baseTier and GameConfig and type(GameConfig.GetVehicleSmashTier) == "function" then
		baseTier = GameConfig.GetVehicleSmashTier(vClass)
	end
	if not baseTier and vehicleModel then
		baseTier = tonumber(vehicleModel:GetAttribute("BaseSmashTier"))
	end
	baseTier = baseTier or 1

	local plowLevel = 1
	if plr then
		plowLevel = tonumber(plr:GetAttribute("PlowLevel") or plr:GetAttribute("Upgrade_Plow")) or 1
	end
	local tier = computeSmashPowerTierShared(baseTier, plowLevel)

	if plr and plr:GetAttribute("SmashPowerTier") ~= tier then
		plr:SetAttribute("SmashPowerTier", tier)
	end
	return tier
end

local function isVehicleTarget(inst: Instance): boolean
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
	return propType == "TrafficVehicle"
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
end

local function getPropRequiredTier(inst: Instance): number
	local explicit = tonumber(inst:GetAttribute("RequiredTier"))
	if explicit and explicit >= 1 then
		return math.clamp(math.floor(explicit), 1, MAX_SMASH_TIER)
	end

	if CollectionService:HasTag(inst, "DistrictMegaTower") or inst:GetAttribute("IsDistrictMegaTower") == true then
		return 5
	end

	if CollectionService:HasTag(inst, "AITrafficVehicle") or CollectionService:HasTag(inst, "TrafficVehicle") then
		return 1
	end

	local instName = inst.Name
	local destType = tostring(inst:GetAttribute("DestructibleType") or "")
	local propType = tostring(inst:GetAttribute("PropType") or "")

	if PROP_REQUIRED_TIER[instName] then
		return PROP_REQUIRED_TIER[instName]
	end
	if destType ~= "" and PROP_REQUIRED_TIER[destType] then
		return PROP_REQUIRED_TIER[destType]
	end
	if propType ~= "" and PROP_REQUIRED_TIER[propType] then
		return PROP_REQUIRED_TIER[propType]
	end

	local lower = string.lower(if propType ~= "" then propType else instName)
	if string.find(lower, "bankvault") or string.find(lower, "megatower") or string.find(lower, "megacorptower") or string.find(lower, "bossgoliath") then
		return 5
	elseif string.find(lower, "crane") or string.find(lower, "fountain") or string.find(lower, "container") then
		return 4
	elseif string.find(lower, "cashtruck") or string.find(lower, "citybus") or string.find(lower, "schoolbus") or string.find(lower, "firetruck") or string.find(lower, "billboard") then
		return 3
	elseif string.find(lower, "atm") or string.find(lower, "gaspump") or string.find(lower, "barrel") or string.find(lower, "kiosk") then
		return 2
	end
	return 1
end

local function detectMaterialFamily(propInst: Instance, samplePart: BasePart?): string
	local pType = string.lower(tostring(propInst:GetAttribute("PropType") or propInst.Name))
	if string.find(pType, "hydrant") then
		return "hydrant"
	elseif string.find(pType, "gaspump") or string.find(pType, "explosive") or string.find(pType, "barrel") then
		return "explosion"
	elseif string.find(pType, "snow") then
		return "snow"
	end
	if samplePart then
		local mat = samplePart.Material
		if mat == Enum.Material.Wood or mat == Enum.Material.WoodPlanks then
			return "wood"
		elseif mat == Enum.Material.Glass then
			return "glass"
		elseif mat == Enum.Material.Snow or mat == Enum.Material.Ice then
			return "snow"
		elseif mat == Enum.Material.Neon then
			return "neon"
		end
	end
	if string.find(pType, "crate") or string.find(pType, "fence") or string.find(pType, "bench") or string.find(pType, "tree") then
		return "wood"
	end
	return "metal"
end

--------------------------------------------------------------------------------
-- Active Seated Vehicle & Destructible Prop Resolution
--------------------------------------------------------------------------------
local function getActiveVehicleAndChassis(): (VehicleSeat?, Model?, BasePart?)
	local char = localPlayer.Character
	if not char then
		return nil, nil, nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or not hum.SeatPart or not hum.SeatPart:IsA("VehicleSeat") then
		return nil, nil, nil
	end

	local seat = hum.SeatPart :: VehicleSeat
	local model = seat:FindFirstAncestorOfClass("Model")
	if not model then
		return nil, nil, nil
	end
	local chassis = model.PrimaryPart or (model:FindFirstChild("Chassis") :: BasePart?)
	if not chassis then
		return nil, nil, nil
	end
	return seat, model, chassis
end

local function isProtectedRampOrLandmarkPart(part: BasePart): boolean
	if part == Workspace.Terrain then
		return true
	end
	if part:IsA("WedgePart") and (part.Size.X >= 4.5 or part.Size.Z >= 4.5) then
		return true
	end
	local lower = string.lower(part.Name)
	if
		string.find(lower, "ramp", 1, true) ~= nil
		or string.find(lower, "stunt", 1, true) ~= nil
		or string.find(lower, "road", 1, true) ~= nil
		or string.find(lower, "sidewalk", 1, true) ~= nil
		or string.find(lower, "ground", 1, true) ~= nil
		or string.find(lower, "floor", 1, true) ~= nil
		or string.find(lower, "shelter", 1, true) ~= nil
		or string.find(lower, "booth", 1, true) ~= nil
		or string.find(lower, "dome", 1, true) ~= nil
	then
		return true
	end
	return part.Size.X >= 15.5 or part.Size.Z >= 15.5 or part.Size.Y >= 25.0
end

local function resolveDestructibleProp(part: BasePart, myVehicle: Model): (Instance?, boolean)
	if part == Workspace.Terrain or part:IsDescendantOf(myVehicle) then
		return nil, false
	end
	if localPlayer.Character and part:IsDescendantOf(localPlayer.Character) then
		return nil, false
	end

	local bestMatch: Instance? = nil
	local curr: Instance? = part
	while curr and curr ~= Workspace do
		if not curr:IsA("Folder") then
			if
				CollectionService:HasTag(curr, "Destructible")
				or CollectionService:HasTag(curr, "DistrictMegaTower")
				or CollectionService:HasTag(curr, "AITrafficVehicle")
				or CollectionService:HasTag(curr, "ParkedCar")
				or curr:GetAttribute("IsDestructible") == true
				or curr:GetAttribute("PropType") ~= nil
			then
				bestMatch = curr
			end
		end
		curr = curr.Parent
	end

	if bestMatch then
		if (tonumber(bestMatch:GetAttribute("OwnerUserId")) or 0) > 0 then
			return nil, false
		end
		return bestMatch, false
	end

	local aiTraffic = Workspace:FindFirstChild("AITraffic")
	if aiTraffic and part:IsDescendantOf(aiTraffic) then
		local tNode: Instance? = part
		while tNode and tNode.Parent and tNode.Parent ~= aiTraffic do
			tNode = tNode.Parent
		end
		if tNode and (tNode:IsA("Model") or tNode:IsA("BasePart")) then
			return tNode, false
		end
	end

	local leoCity = Workspace:FindFirstChild("LeoCity")
	if leoCity then
		local propsFolder = leoCity:FindFirstChild("DestructibleProps")
		local lightsFolder = leoCity:FindFirstChild("TrafficLights")
		local landmarksFolder = leoCity:FindFirstChild("Landmarks")
		local treesFolder = leoCity:FindFirstChild("Trees")

		local node: Instance? = part
		while node and node.Parent and node.Parent ~= Workspace do
			if (propsFolder and node.Parent == propsFolder) or (lightsFolder and node.Parent == lightsFolder) then
				if node:IsA("Model") or node:IsA("BasePart") then
					return node, false
				end
			end
			if treesFolder and node.Parent == treesFolder and not isProtectedRampOrLandmarkPart(part) then
				if node:IsA("Model") or node:IsA("BasePart") then
					return node, true
				end
			end
			if
				landmarksFolder
				and node.Parent
				and node.Parent.Parent == landmarksFolder
				and node.Parent:IsA("Folder")
				and string.sub(node.Parent.Name, 1, 6) == "Scene_"
				and not isProtectedRampOrLandmarkPart(part)
			then
				if node:IsA("Model") then
					local _, ext = node:GetBoundingBox()
					if ext.X < 15.5 and ext.Z < 15.5 and ext.Y < 25.0 then
						return node, true
					end
				elseif node:IsA("BasePart") then
					return node, true
				end
			end
			node = node.Parent
		end
	end

	return nil, false
end

--------------------------------------------------------------------------------
-- Frame-0 Client-Side Sparks, Directional 3D Debris Chunks & Tier-Blocked Feedback
--------------------------------------------------------------------------------
local function spawnDirectionalDebrisBurst(
	worldPos: Vector3,
	launchDir: Vector3,
	lateralVec: Vector3,
	speed: number,
	baseColor: Color3,
	baseMaterial: Enum.Material,
	count: number
)
	local debrisCap = getActiveDebrisCap()
	if frameBudget.debrisCount >= debrisCap then
		return
	end
	local scaledCount = math.min(scaleCosmeticCount(count, if frameBudget.cosmeticScale < 0.30 then 0 else 1), debrisCap - frameBudget.debrisCount)
	if scaledCount <= 0 then
		return
	end
	local burstSpeed = math.clamp(speed * 1.12, 26, 80)
	for i = 1, scaledCount do
		local shard = Instance.new("Part")
		shard.Name = "SmashShard"
		shard.Size = Vector3.new(0.42 + math.random() * 0.52, 0.22 + math.random() * 0.34, 0.52 + math.random() * 0.72)
		shard.Color = baseColor
		shard.Material = baseMaterial
		shard.Position = worldPos + Vector3.new((math.random() - 0.5) * 1.5, 0.45 + math.random() * 1.0, (math.random() - 0.5) * 1.5)
		shard.CanCollide = false
		shard.CanQuery = false
		shard.CanTouch = false
		shard.CastShadow = false
		shard.Anchored = false
		shard.Parent = debrisFolder

		local spread = Vector3.new((math.random() - 0.5) * 16, 6 + math.random() * 11, (math.random() - 0.5) * 16)
		shard.AssemblyLinearVelocity = launchDir * burstSpeed + lateralVec * (0.45 + math.random() * 0.5) + spread
		shard.AssemblyAngularVelocity = Vector3.new(
			(math.random() - 0.5) * 30,
			(math.random() - 0.5) * 30,
			(math.random() - 0.5) * 30
		)
		Debris:AddItem(shard, 0.68 + (i % 3) * 0.14)
	end
end

local function spawnClientImpactSparks(worldPos: Vector3, isWood: boolean, playMetallicClink: boolean?)
	if localPlayer:GetAttribute("InCommandLobby") == true then
		return
	end
	local now = os.clock()
	local minGap = if frameBudget.cosmeticScale < 0.55 then 0.10 else 0.05
	if not playMetallicClink and (now - lastImpactSparkAt < minGap or frameBudget.debrisCount > getActiveDebrisCap() + 12) then
		return
	end
	lastImpactSparkAt = now

	local host = Instance.new("Part")
	host.Name = "ClientImpactVFX"
	host.Size = Vector3.new(0.5, 0.5, 0.5)
	host.Position = worldPos
	host.Anchored = true
	host.CanCollide = false
	host.CanQuery = false
	host.CanTouch = false
	host.Transparency = 1
	host.Parent = debrisFolder

	local pe = Instance.new("ParticleEmitter")
	if isWood then
		pe.Color = ColorSequence.new(Color3.fromRGB(205, 152, 88), Color3.fromRGB(135, 90, 46))
		pe.LightEmission = 0.25
		pe.Size = NumberSequence.new(0.42, 0.08)
	else
		pe.Color = ColorSequence.new(Color3.fromRGB(255, 240, 120), Color3.fromRGB(255, 115, 25))
		pe.LightEmission = 1.0
		pe.Size = NumberSequence.new(0.46, 0.0)
	end
	pe.Squash = NumberSequence.new(0.6)
	pe.Lifetime = NumberRange.new(0.18, 0.42)
	pe.Speed = NumberRange.new(24, 44)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Acceleration = Vector3.new(0, -48, 0)
	pe.Rate = 0
	pe.Parent = host
	pe:Emit(scaleCosmeticCount(if playMetallicClink then 28 else 20, 6))

	if playMetallicClink then
		local sfxScale = tonumber(localPlayer:GetAttribute("SFXVolume")) or 1.0
		if sfxScale > 0.001 then
			local clink = Instance.new("Sound")
			clink.Name = "MetallicResistClink"
			clink.SoundId = "rbxasset://sounds/metal.ogg"
			clink.Volume = 0.40 * sfxScale
			clink.PlaybackSpeed = 1.28
			local grp = SoundService:FindFirstChild("WODClientSFXGroup")
			if grp and grp:IsA("SoundGroup") then
				clink.SoundGroup = grp
			end
			clink.Parent = host
			clink:Play()
		end
	end

	Debris:AddItem(host, 0.8)
end

-- Non-intrusive tier resistance feedback: metallic sparks + clink + compact HUD pill above speedometer
local function showTierResistanceBadge(propInst: Instance, requiredTier: number, impactPos: Vector3)
	if localPlayer:GetAttribute("InCommandLobby") == true then
		return
	end
	local now = os.clock()
	local lastShown = tierBlockedCooldowns[propInst]
	if lastShown and (now - lastShown) < TIER_BLOCK_COOLDOWN then
		return
	end
	tierBlockedCooldowns[propInst] = now

	local legacyBb = propInst:FindFirstChild("TierBlockedBadge")
	if legacyBb then
		legacyBb:Destroy()
	end

	spawnClientImpactSparks(impactPos, false, true)
	predictedImpactBE:Fire({
		Kind = "Resist",
		Position = impactPos,
		RequiredTier = requiredTier,
		Trauma = 0.16,
	})

	localPlayer:SetAttribute("WODTierResistTier", requiredTier)
	localPlayer:SetAttribute("WODTierResistAt", now)
end

--------------------------------------------------------------------------------
-- Zero-Resistance Client Bumper Smash Sweep (Frame-0 Predicted FX + Single Remote)
--------------------------------------------------------------------------------
-- Compute realistic bumper-relative directional launch vector, lateral deflection & off-center angular spin torque
local function computeBumperSmashKinematics(
	chassis: BasePart,
	impactCenter: Vector3,
	travelDir: Vector3,
	carVelocity: Vector3,
	effectiveSpeed: number
): (Vector3, Vector3, number, Vector3)
	local fwd = if travelDir.Magnitude > 0.05 then travelDir.Unit else Vector3.new(0, 0, -1)
	local rawRight = Vector3.new(chassis.CFrame.RightVector.X, 0, chassis.CFrame.RightVector.Z)
	local rightAxis = if rawRight.Magnitude > 0.01 then rawRight.Unit else fwd:Cross(Vector3.yAxis).Unit

	local localHit = chassis.CFrame:PointToObjectSpace(impactCenter)
	local halfBumperW = math.max(1.6, chassis.Size.X * 0.5)
	local normLat = math.clamp(localHit.X / halfBumperW, -1.35, 1.35)
	-- Deterministic slight off-bow bias when struck dead-center so props clear the hood cleanly
	local signedLat = if math.abs(normLat) >= 0.08
		then normLat
		else ((if ((math.floor(impactCenter.X * 7 + impactCenter.Z * 11) % 2) == 0) then 1 else -1) * 0.14)

	local flatCarVel = Vector3.new(carVelocity.X, 0, carVelocity.Z)
	local carrierSpeed = math.max(30, effectiveSpeed * 1.18, flatCarVel.Magnitude * 1.08)
	local forwardVec = if flatCarVel.Magnitude > 8.0 and flatCarVel:Dot(fwd) > 0
		then (flatCarVel.Unit * 0.62 + fwd * 0.38).Unit * carrierSpeed
		else (fwd * carrierSpeed)

	-- Lateral deflection pushes struck props outward away from the bumper centerline
	local lateralMag = carrierSpeed * (0.18 + 0.36 * math.abs(signedLat))
	local lateralVec = rightAxis * ((if signedLat >= 0 then 1 else -1) * lateralMag)

	-- Forward tumble axis: Cross(yAxis, travelDir) pitches top of prop forward along travel vector!
	local tumbleAxisRaw = Vector3.yAxis:Cross(fwd)
	local tumbleAxis = if tumbleAxisRaw.Magnitude > 0.01 then tumbleAxisRaw.Unit else rightAxis

	return forwardVec, lateralVec, signedLat, tumbleAxis
end

-- Frame-0 smash-through for untagged small street/sidewalk scene props (`Scene_*`) so cars never brick-wall!
local function smashUntaggedSceneClutterLocally(
	propInst: Instance,
	chassis: BasePart,
	carForward: Vector3,
	speed: number,
	carVelocity: Vector3
)
	local now = os.clock()
	if locallySmashedProps[propInst] and (now - locallySmashedProps[propInst]) < SMASH_CACHE_TTL then
		return
	end
	locallySmashedProps[propInst] = now
	lastFrame0SmashAt = now

	local launchDir = if carForward.Magnitude > 0.05 then carForward.Unit else Vector3.new(0, 0, -1)
	local hiddenParts: { BasePart } = {}

	local function hideScenePartFrame0(p: BasePart)
		if isProtectedRampOrLandmarkPart(p) then
			return
		end
		p.CanCollide = false
		p.CanTouch = false
		p.LocalTransparencyModifier = 1
		table.insert(hiddenParts, p)
	end

	if propInst:IsA("BasePart") then
		hideScenePartFrame0(propInst)
		local parentFolder = propInst.Parent
		if parentFolder and parentFolder:IsA("Folder") and string.sub(parentFolder.Name, 1, 6) == "Scene_" then
			local basePos = propInst.Position
			for _, sib in ipairs(parentFolder:GetChildren()) do
				if sib ~= propInst and sib:IsA("BasePart") and (sib.Position - basePos).Magnitude <= 2.9 then
					if not locallySmashedProps[sib] then
						locallySmashedProps[sib] = now
						hideScenePartFrame0(sib)
					end
				end
			end
		end
	elseif propInst:IsA("Model") then
		for _, desc in ipairs(propInst:GetDescendants()) do
			if desc:IsA("BasePart") then
				hideScenePartFrame0(desc)
			end
		end
	end

	local samplePart = hiddenParts[1]
	if samplePart then
		local pos = samplePart.Position
		local fwdVec, latVec, _, _ = computeBumperSmashKinematics(chassis, pos, launchDir, carVelocity, speed)
		local combinedDir = if (fwdVec + latVec).Magnitude > 0.05 then (fwdVec + latVec).Unit else launchDir
		local matFamily = detectMaterialFamily(propInst, samplePart)
		spawnClientImpactSparks(pos, matFamily == "wood", false)
		spawnDirectionalDebrisBurst(pos, combinedDir, latVec, speed, samplePart.Color, samplePart.Material, 4)
		predictedImpactBE:Fire({
			Kind = "Smash",
			Position = pos,
			MaterialFamily = matFamily,
			RequiredTier = 1,
			PredictedCoins = 1,
			Trauma = 0.14,
		})
	end

	if #hiddenParts > 0 then
		task.delay(14.0, function()
			for _, p in ipairs(hiddenParts) do
				if p.Parent then
					p.LocalTransparencyModifier = 0
					p.CanCollide = true
				end
			end
		end)
	end
end

local function classifyPropPhysicsKind(propInst: Instance, spanY: number): string
	local key = string.lower(tostring(propInst:GetAttribute("PropType") or propInst:GetAttribute("DestructibleType") or propInst.Name))
	if
		string.find(key, "tree", 1, true) ~= nil
		or string.find(key, "spruce", 1, true) ~= nil
		or string.find(key, "birch", 1, true) ~= nil
		or string.find(key, "streetlight", 1, true) ~= nil
		or string.find(key, "lamp", 1, true) ~= nil
		or string.find(key, "trafficlight", 1, true) ~= nil
		or string.find(key, "sign", 1, true) ~= nil
		or string.find(key, "billboard", 1, true) ~= nil
		or spanY >= 7.5
	then
		return "tall_pole_or_tree"
	elseif
		string.find(key, "fence", 1, true) ~= nil
		or string.find(key, "barrier", 1, true) ~= nil
		or string.find(key, "roadblock", 1, true) ~= nil
		or string.find(key, "gate", 1, true) ~= nil
		or string.find(key, "bench", 1, true) ~= nil
	then
		return "fence_or_barrier"
	elseif
		string.find(key, "bollard", 1, true) ~= nil
		or string.find(key, "cone", 1, true) ~= nil
		or string.find(key, "hydrant", 1, true) ~= nil
		or string.find(key, "mailbox", 1, true) ~= nil
		or string.find(key, "trash", 1, true) ~= nil
		or string.find(key, "bin", 1, true) ~= nil
	then
		return "bollard_or_post"
	end
	return "general_prop"
end

local function smashPropLocallyAndNotifyServer(
	propInst: Instance,
	chassis: BasePart,
	carForward: Vector3,
	speed: number,
	carVelocity: Vector3,
	requiredTier: number
)
	local now = os.clock()
	if locallySmashedProps[propInst] and (now - locallySmashedProps[propInst]) < SMASH_CACHE_TTL then
		return
	end
	locallySmashedProps[propInst] = now
	lastFrame0SmashAt = now

	-- IMMEDIATELY on Frame 0 disable CanCollide across EVERY BasePart BEFORE the C++ physics solver can brick-wall the car!
	local allPropParts: { BasePart } = {}
	local sumPos = Vector3.zero
	local minY = math.huge
	local maxY = -math.huge

	local function collectAndReleasePart(p: BasePart)
		p.CanCollide = false
		p.CanTouch = false
		p.Anchored = false
		table.insert(allPropParts, p)
		local pos = p.Position
		sumPos += pos
		local halfH = p.Size.Y * 0.5
		if pos.Y - halfH < minY then
			minY = pos.Y - halfH
		end
		if pos.Y + halfH > maxY then
			maxY = pos.Y + halfH
		end
	end

	local isVehicle = isVehicleTarget(propInst)
	local propJoints: { Instance } = {}

	if propInst:IsA("BasePart") then
		collectAndReleasePart(propInst)
	elseif propInst:IsA("Model") then
		for _, desc in ipairs(propInst:GetDescendants()) do
			if desc:IsA("BasePart") then
				collectAndReleasePart(desc)
			elseif not isVehicle and (desc:IsA("WeldConstraint") or desc:IsA("Weld") or desc:IsA("Snap") or desc:IsA("ManualWeld")) then
				table.insert(propJoints, desc)
			end
		end
	end

	local partCount = #allPropParts
	local propCenter = if partCount > 0 then (sumPos / partCount) else chassis.Position
	local spanY = if maxY > minY then (maxY - minY) else 2.0
	local launchDir = if carForward.Magnitude > 0.05 then carForward.Unit else Vector3.new(0, 0, -1)
	local fwdVec, latVec, signedLat, tumbleAxis = computeBumperSmashKinematics(
		chassis,
		propCenter,
		launchDir,
		carVelocity,
		speed
	)
	local combinedHoriz = fwdVec + latVec
	local combinedDir = if combinedHoriz.Magnitude > 0.05 then combinedHoriz.Unit else launchDir

	if isVehicle then
		local targetChassis: BasePart? = if propInst:IsA("Model")
			then (propInst.PrimaryPart or (propInst:FindFirstChild("Chassis") :: BasePart?) or allPropParts[1])
			elseif propInst:IsA("BasePart") then propInst
			else nil

		local impactPos = if targetChassis then targetChassis.Position else propCenter
		local vFwd, vLat, vSignedLat, vTumbleAxis = computeBumperSmashKinematics(
			chassis,
			impactPos,
			launchDir,
			carVelocity,
			speed
		)
		-- Realistic directional vehicle shunt: strong forward/lateral momentum transfer + low bumper wedge lift (not flat +34 pop!)
		local wedgeLift = math.clamp(9.5 + speed * 0.19, 10.0, 23.0)
		local launchVel = vFwd * 1.12 + vLat * 1.32 + Vector3.new(0, wedgeLift, 0)

		-- Off-center impact torque: struck corner spins violently away (yaw) while rolling away from bumper impact side
		local speedFactor = math.clamp(speed / 55.0, 0.55, 1.55)
		local yawTorque = -vSignedLat * (12.5 * speedFactor)
		local rollTorque = vSignedLat * (10.5 * speedFactor)
		local pitchTorque = 5.5 * speedFactor
		local spinVel = vTumbleAxis * pitchTorque
			+ Vector3.new(0, yawTorque, 0)
			+ launchDir * (-rollTorque)

		if targetChassis then
			targetChassis.AssemblyLinearVelocity = launchVel
			targetChassis.AssemblyAngularVelocity = spinVel
			spawnClientImpactSparks(impactPos, false, false)
			spawnDirectionalDebrisBurst(impactPos, combinedDir, vLat, speed, targetChassis.Color, Enum.Material.Metal, 4)
		end

		predictedImpactBE:Fire({
			Kind = "Smash",
			Position = impactPos,
			MaterialFamily = "metal",
			RequiredTier = requiredTier,
			PredictedCoins = 2,
			Trauma = 0.24,
		})

		local smashRemote = getRemoteEvent("SmashProp")
		if smashRemote then
			smashRemote:FireServer(propInst, launchVel)
		end
		return
	end

	for i = 1, #propJoints do
		local j = propJoints[i]
		if j:IsA("WeldConstraint") then
			j.Enabled = false
		end
		j:Destroy()
	end

	local propKind = classifyPropPhysicsKind(propInst, spanY)
	local speedNorm = math.clamp(speed / 52.0, 0.50, 1.65)
	local upLift = if propKind == "tall_pole_or_tree"
		then math.clamp(5.5 + speed * 0.11, 5.5, 13.5)
		elseif propKind == "bollard_or_post"
		then math.clamp(7.0 + speed * 0.15, 7.0, 16.5)
		else math.clamp(8.0 + speed * 0.16, 8.0, 18.0)

	local baseLaunchVel = fwdVec * 1.15 + latVec * 1.22 + Vector3.new(0, upLift, 0)
	local firstPart: BasePart? = allPropParts[1]
	local firstPos: Vector3? = if firstPart then firstPart.Position else nil
	local matFamily = detectMaterialFamily(propInst, firstPart)
	local isWood = (matFamily == "wood")

	-- Coherent directional angular torque: forward end-over-end tumble + off-center yaw spin + lateral bank roll
	local baseTumbleOmega = (if propKind == "bollard_or_post" then 18.5 elseif propKind == "tall_pole_or_tree" then 12.5 else 15.0) * speedNorm
	local baseYawOmega = -signedLat * 14.5 * speedNorm
	local baseRollOmega = -signedLat * 9.5 * speedNorm
	local coherentAngVel = tumbleAxis * baseTumbleOmega
		+ Vector3.new(0, baseYawOmega, 0)
		+ launchDir * baseRollOmega

	for idx, p in ipairs(allPropParts) do
		local relFromCenter = p.Position - propCenter
		local heightFrac = if spanY > 0.5 then math.clamp((p.Position.Y - minY) / spanY, 0.0, 1.0) else 0.5

		-- Radial scatter pushes broken sub-pieces outward from prop centroid rather than upward into a uniform column
		local flatRadial = Vector3.new(relFromCenter.X, 0, relFromCenter.Z)
		local radialOut = if flatRadial.Magnitude > 0.12 then (flatRadial.Unit * (6.5 + math.random() * 7.5)) else Vector3.zero

		-- Tall trees / lampposts tip top-over-base along the bumper impact direction; bollards/fences whip forward-and-sideways
		local tipWhip = if propKind == "tall_pole_or_tree"
			then (combinedDir * ((heightFrac - 0.25) * 22.0 * speedNorm))
			else (combinedDir * ((0.5 - math.abs(heightFrac - 0.5)) * 6.0))

		local jitter = Vector3.new(
			(math.random() - 0.5) * 9.5,
			(math.random() - 0.25) * 5.0,
			(math.random() - 0.5) * 9.5
		)
		local scale = math.clamp(1.06 - (idx - 1) * 0.035, 0.84, 1.10)
		p.AssemblyLinearVelocity = baseLaunchVel * scale + radialOut + tipWhip + jitter
		p.AssemblyAngularVelocity = coherentAngVel + Vector3.new(
			(math.random() - 0.5) * 11.0,
			(math.random() - 0.5) * 11.0,
			(math.random() - 0.5) * 11.0
		)
	end

	if firstPos and firstPart then
		spawnClientImpactSparks(firstPos, isWood, false)
		spawnDirectionalDebrisBurst(propCenter, combinedDir, latVec, speed, firstPart.Color, firstPart.Material, 5)
		predictedImpactBE:Fire({
			Kind = "Smash",
			Position = propCenter,
			MaterialFamily = matFamily,
			RequiredTier = requiredTier,
			PredictedCoins = 2,
			Trauma = if matFamily == "explosion" then 0.42 else 0.20,
		})
	end

	local outboundVel = baseLaunchVel
	local smashRemote = getRemoteEvent("SmashProp")
	if smashRemote then
		smashRemote:FireServer(propInst, outboundVel)
	end
end

local function readSimpleThrottleHint(seat: VehicleSeat): number
	local kb = 0
	if not UserInputService:GetFocusedTextBox() then
		if UserInputService:IsKeyDown(Enum.KeyCode.W) or UserInputService:IsKeyDown(Enum.KeyCode.Up) then
			kb += 1
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.S) or UserInputService:IsKeyDown(Enum.KeyCode.Down) then
			kb -= 1
		end
	end
	local rawTouchT = localPlayer:GetAttribute("TouchThrottle")
	local rawTouchB = localPlayer:GetAttribute("TouchBrake")
	local touch = (if rawTouchT == true then 1 elseif type(rawTouchT) == "number" then rawTouchT else 0)
		- (if rawTouchB == true then 1 elseif type(rawTouchB) == "number" then math.abs(rawTouchB) else 0)
	if math.abs(touch) > math.abs(kb) then
		kb = touch
	end
	if math.abs(seat.ThrottleFloat) > math.abs(kb) then
		kb = seat.ThrottleFloat
	end
	return kb
end

local function performBumperSmashSweep(model: Model, chassis: BasePart, throttleInput: number)
	if localPlayer:GetAttribute("InCommandLobby") == true then
		return
	end
	local playerSmashTier = getPlayerSmashTier(localPlayer, model)

	local vel = chassis.AssemblyLinearVelocity
	local speed = vel.Magnitude
	local attrSpeed = tonumber(localPlayer:GetAttribute("VehicleSpeed")) or 0
	local effectiveSpeed = math.max(speed, attrSpeed, lastPreImpactVelocity.Magnitude)

	if effectiveSpeed < 2.8 and math.abs(throttleInput) < 0.04 then
		return
	end

	local curChar = localPlayer.Character
	if model ~= cachedOverlapVehicle or curChar ~= cachedOverlapChar then
		cachedOverlapVehicle = model
		cachedOverlapChar = curChar
		table.clear(staticOverlapFilter)
		table.insert(staticOverlapFilter, model)
		table.insert(staticOverlapFilter, debrisFolder)
		table.insert(staticOverlapFilter, weaponVfxFolder)
		if curChar then
			table.insert(staticOverlapFilter, curChar)
		end
		overlapParams.FilterDescendantsInstances = staticOverlapFilter
	end

	local lookVec = chassis.CFrame.LookVector
	local flatForward = Vector3.new(lookVec.X, 0, lookVec.Z)
	flatForward = if flatForward.Magnitude < 0.01 then Vector3.new(0, 0, -1) else flatForward.Unit

	local flatVel = Vector3.new(vel.X, 0, vel.Z)
	local isReversing = throttleInput < -0.1 and vel:Dot(flatForward) < -1.2
	local travelDir: Vector3
	if isReversing then
		travelDir = if flatVel.Magnitude > 5.0 then flatVel.Unit else -flatForward
	elseif flatVel.Magnitude > 6.5 and flatVel:Dot(flatForward) > 0 then
		local blended = flatVel.Unit * 0.68 + flatForward * 0.32
		travelDir = if blended.Magnitude > 0.01 then blended.Unit else flatForward
	else
		travelDir = flatForward
	end

	-- Expand forward bumper lookahead (`chassis.Size.Z * 0.5 + 3.2` + speed lookahead along velocity/LookVector)
	local extraLookahead = 3.2 + math.clamp(effectiveSpeed * 0.048, 0, 5.2)
	local sweepBaseCF = CFrame.lookAt(chassis.Position, chassis.Position + travelDir, chassis.CFrame.UpVector)
	local sweepCF = sweepBaseCF * CFrame.new(0, 0.25, -extraLookahead * 0.5)
	local sweepSize = Vector3.new(
		chassis.Size.X + 4.2,
		chassis.Size.Y + 3.2,
		chassis.Size.Z + extraLookahead + 2.4
	)
	local hitParts = Workspace:GetPartBoundsInBox(sweepCF, sweepSize, overlapParams)

	local smashedAny = false
	local rammedLightAlien = false
	for _, part in ipairs(hitParts) do
		local wasAlienPart, isHeavyAlien = predictBumperAlienHitFrame0(
			part,
			nil,
			model,
			chassis,
			travelDir,
			effectiveSpeed,
			playerSmashTier
		)
		if wasAlienPart then
			if not isHeavyAlien then
				rammedLightAlien = true
			end
			continue
		end

		local propInst, isUntaggedSceneClutter = resolveDestructibleProp(part, model)
		if propInst and propInst:GetAttribute("Destroyed") ~= true then
			if isUntaggedSceneClutter then
				smashedAny = true
				smashUntaggedSceneClutterLocally(propInst, chassis, travelDir, effectiveSpeed, vel)
			else
				local requiredTier = getPropRequiredTier(propInst)
				if playerSmashTier >= requiredTier then
					smashedAny = true
					smashPropLocallyAndNotifyServer(propInst, chassis, travelDir, effectiveSpeed, vel, requiredTier)
				else
					showTierResistanceBadge(propInst, requiredTier, part.Position)
				end
			end
		end
	end

	local scannedHit, scannedHeavy = scanNearbyCachedAliensForBumperRam(
		model,
		chassis,
		travelDir,
		effectiveSpeed,
		playerSmashTier
	)
	if scannedHit and not scannedHeavy then
		rammedLightAlien = true
	end

	local recentSmash = (os.clock() - lastFrame0SmashAt) < 0.09
	local preHoriz = Vector3.new(lastPreImpactVelocity.X, 0, lastPreImpactVelocity.Z)
	local curHoriz = Vector3.new(vel.X, 0, vel.Z)
	if (smashedAny or rammedLightAlien or recentSmash) and preHoriz.Magnitude > 5.0 and curHoriz.Magnitude < preHoriz.Magnitude * 0.96 then
		local keepFactor = if (smashedAny or recentSmash) then 0.98 else 0.95
		chassis.AssemblyLinearVelocity = Vector3.new(
			lastPreImpactVelocity.X * keepFactor,
			vel.Y,
			lastPreImpactVelocity.Z * keepFactor
		)
	end
end

--------------------------------------------------------------------------------
-- WAVE 11: CLIENT WEAPON AIMING, SHOOTING, ROOF TURRET & 3D SCI-FI LASER/PLASMA VFX
--------------------------------------------------------------------------------
;(function()
type WeaponConfigData = {
	Id: string,
	Name: string,
	MeshTemplate: string,
	AttachmentStyle: string,
	AccentColor: Color3,
	ReceiverColor: Color3,
	Damage: number,
	FireInterval: number,
	Range: number,
	BoltColor: Color3,
	Style: string,
	Pellets: number,
	SplashRadius: number,
	ChainCount: number,
	CritMultiplier: number,
}

local FALLBACK_STARTER_WEAPON: WeaponConfigData = {
	Id = "StarterBlaster",
	Name = "Defender Tactical Pistol",
	MeshTemplate = "Weapon_StarterBlaster",
	AttachmentStyle = "TacticalLaserSidearm",
	AccentColor = Color3.fromRGB(65, 225, 255),
	ReceiverColor = Color3.fromRGB(58, 68, 84),
	Damage = 28,
	FireInterval = 0.24,
	Range = 135,
	BoltColor = Color3.fromRGB(65, 225, 255),
	Style = "Bolt",
	Pellets = 1,
	SplashRadius = 0,
	ChainCount = 0,
	CritMultiplier = 2.20,
}

local WAVE18_WEAPON_FALLBACKS: { [string]: WeaponConfigData } = {
	EMPStunCarbine = {
		Id = "EMPStunCarbine",
		Name = "EMP Stun Carbine",
		MeshTemplate = "Weapon_PulseRifle",
		AttachmentStyle = "EMPArcDisruptorCoils",
		AccentColor = Color3.fromRGB(52, 226, 255),
		ReceiverColor = Color3.fromRGB(26, 40, 58),
		Damage = 135,
		FireInterval = 0.16,
		Range = 190,
		BoltColor = Color3.fromRGB(72, 236, 255),
		Style = "EMPStunPulse",
		Pellets = 1,
		SplashRadius = 7,
		ChainCount = 2,
		CritMultiplier = 1.65,
	},
	AcidBioRifle = {
		Id = "AcidBioRifle",
		Name = "Corrosive Bio-Acid Rifle",
		MeshTemplate = "Weapon_FPSAssaultRifle",
		AttachmentStyle = "CorrosiveBioCanister",
		AccentColor = Color3.fromRGB(142, 255, 54),
		ReceiverColor = Color3.fromRGB(30, 46, 32),
		Damage = 175,
		FireInterval = 0.20,
		Range = 185,
		BoltColor = Color3.fromRGB(156, 255, 64),
		Style = "AcidCorrosiveGlob",
		Pellets = 1,
		SplashRadius = 8,
		ChainCount = 0,
		CritMultiplier = 1.75,
	},
	PlasmaDiscThrower = {
		Id = "PlasmaDiscThrower",
		Name = "Plasma Disc Thrower",
		MeshTemplate = "Weapon_PlasmaDiscThrower",
		AttachmentStyle = "SpinningPlasmaDiscRail",
		AccentColor = Color3.fromRGB(64, 248, 232),
		ReceiverColor = Color3.fromRGB(28, 44, 54),
		Damage = 440,
		FireInterval = 0.42,
		Range = 210,
		BoltColor = Color3.fromRGB(80, 255, 240),
		Style = "PlasmaDiscCleave",
		Pellets = 1,
		SplashRadius = 9,
		ChainCount = 0,
		CritMultiplier = 1.85,
	},
	ClusterMortarLauncher = {
		Id = "ClusterMortarLauncher",
		Name = "Cluster Mortar Launcher",
		MeshTemplate = "Weapon_RocketPodLauncher",
		AttachmentStyle = "ClusterSubmunitionDrum",
		AccentColor = Color3.fromRGB(255, 148, 38),
		ReceiverColor = Color3.fromRGB(52, 38, 28),
		Damage = 860,
		FireInterval = 0.68,
		Range = 235,
		BoltColor = Color3.fromRGB(255, 162, 48),
		Style = "ClusterMortarSalvo",
		Pellets = 1,
		SplashRadius = 16,
		ChainCount = 0,
		CritMultiplier = 1.60,
	},
	ThermalBeamLance = {
		Id = "ThermalBeamLance",
		Name = "Thermal Beam Lance",
		MeshTemplate = "Weapon_ThermalBeamLance",
		AttachmentStyle = "ThermalLanceEmitter",
		AccentColor = Color3.fromRGB(255, 86, 36),
		ReceiverColor = Color3.fromRGB(54, 28, 24),
		Damage = 1280,
		FireInterval = 0.52,
		Range = 285,
		BoltColor = Color3.fromRGB(255, 108, 44),
		Style = "ThermalMeltLance",
		Pellets = 1,
		SplashRadius = 6,
		ChainCount = 0,
		CritMultiplier = 2.25,
	},
	OrbitalStrikeDesignator = {
		Id = "OrbitalStrikeDesignator",
		Name = "Orbital Strike Designator",
		MeshTemplate = "Weapon_SniperGaussRifle",
		AttachmentStyle = "OrbitalLaserUplink",
		AccentColor = Color3.fromRGB(115, 232, 255),
		ReceiverColor = Color3.fromRGB(26, 36, 54),
		Damage = 2650,
		FireInterval = 0.88,
		Range = 330,
		BoltColor = Color3.fromRGB(135, 242, 255),
		Style = "OrbitalStrikeBeam",
		Pellets = 1,
		SplashRadius = 24,
		ChainCount = 2,
		CritMultiplier = 2.20,
	},
}

local function getPlayerUpgradeTrackLevel(trackName: string): number
	local raw = tonumber(
		localPlayer:GetAttribute("Upgrade_" .. trackName)
			or localPlayer:GetAttribute(trackName .. "Level")
			or localPlayer:GetAttribute(trackName)
	) or 0
	return math.clamp(math.floor(raw), 0, 25)
end

local function getReloadServosIntervalMultiplier(): number
	local lvl = getPlayerUpgradeTrackLevel("ReloadServos")
	return math.clamp(1.0 - 0.012 * lvl, 0.55, 1.0)
end

local function getVestOverclockMultiplier(): number
	local raw = tonumber(localPlayer:GetAttribute("VestOverclockBonus")) or 0
	if raw > 1.0 then
		raw *= 0.01
	end
	return 1.0 + math.clamp(raw, 0.0, 0.15)
end

local AIM_CONE_ON_FOOT_FPS_DEG = 5.0
local AIM_CONE_ON_FOOT_FREE_DEG = 12.0
local AIM_CONE_DRIVING_DEG = 18.0
local MAX_WEAPON_VFX_CHILDREN = 150
local IDLE_AIM_RAYCAST_INTERVAL = 0.066 -- 15 Hz idle aim-lock raycasts; full 60 Hz while firing

local mouseFireHeld = false
local mouseAdsHeld = false
local pendingSingleShot = false
local lastTriggerShotTrueAt = 0
local lastWeaponFireAt = 0
local lastActiveFiringAt = -10
local lastWeaponSfxAt = 0
local lastWeaponCycleAt = -10
local optimisticWeaponId: string? = nil
local optimisticWeaponSetAt = -10.0
local lastAdsAttributeState: boolean? = nil
local lastTargetLockedState: boolean? = nil
local autoRotateOverriddenHum: Humanoid? = nil

-- Throttled idle aim-lock & smooth reticle interpolation state
local lastAimRaycastAt = -10
local lastAimWeaponId = ""
local cachedRawAimPoint: Vector3? = nil
local smoothedAimPoint: Vector3? = nil
local cachedLockedAlienModel: Model? = nil
local cachedPrimaryRayDir = Vector3.new(0, 0, -1)

-- Event-cached AlienMonster targets (zero per-frame CollectionService:GetTagged allocations)
local cachedAlienTargets: { Instance } = {}
local cachedAlienIndex: { [Instance]: number } = {}

local function addCachedAlienTarget(inst: Instance)
	if cachedAlienIndex[inst] ~= nil then
		return
	end
	table.insert(cachedAlienTargets, inst)
	cachedAlienIndex[inst] = #cachedAlienTargets
end

local function removeCachedAlienTarget(inst: Instance)
	local idx = cachedAlienIndex[inst]
	if not idx then
		return
	end
	local lastIdx = #cachedAlienTargets
	if idx ~= lastIdx then
		local lastInst = cachedAlienTargets[lastIdx]
		cachedAlienTargets[idx] = lastInst
		cachedAlienIndex[lastInst] = idx
	end
	cachedAlienTargets[lastIdx] = nil
	cachedAlienIndex[inst] = nil
end

for _, inst in ipairs(CollectionService:GetTagged("AlienMonster")) do
	addCachedAlienTarget(inst)
end
CollectionService:GetInstanceAddedSignal("AlienMonster"):Connect(addCachedAlienTarget)
CollectionService:GetInstanceRemovedSignal("AlienMonster"):Connect(removeCachedAlienTarget)

-- Event-driven Cached DefenderRoofTurret + Character EquippedDefenderWeapon + Mothership Target Cache
-- (Eliminates ALL per-frame :GetDescendants() and recursive FindFirstChild(..., true) scans!)
type TurretWeldEntry = {
	weld: JointInstance,
	part: BasePart,
	origC0: CFrame,
}

local MUZZLE_NODE_NAMES = { "MuzzleAttachment", "TurretMuzzle", "MuzzlePoint", "Muzzle", "BarrelTip", "FirePoint" }
local MUZZLE_NAME_PRIORITY: { [string]: number } = {
	MuzzleAttachment = 1,
	TurretMuzzle = 2,
	MuzzlePoint = 3,
	Muzzle = 4,
	BarrelTip = 5,
	FirePoint = 6,
}

local cachedTurretInstance: Instance? = nil
local cachedTurretChassis: BasePart? = nil
local cachedTurretPivotLocal = Vector3.new(0, 3.0, 0)
local cachedTurretOrigLocalCF = CFrame.new(0, 3.0, 0)
local cachedTurretWelds: { TurretWeldEntry } = {}
local currentTurretYaw = 0
local currentTurretPitch = 0

local rigCache = {
	-- Character EquippedDefenderWeapon / Tool cache
	boundChar = nil :: Model?,
	charConns = {} :: { RBXScriptConnection },
	weaponDescConns = {} :: { RBXScriptConnection },
	charWeaponParts = {} :: { BasePart },
	charWeaponMuzzle = nil :: Instance?,
	charWeaponPrimaryContainer = nil :: Instance?,
	charWeaponDirty = true,
	charVisDirty = true,
	lastVisModifier = -1,

	-- Vehicle DefenderRoofTurret lookup & recoil cache
	boundVehicle = nil :: Model?,
	vehicleConns = {} :: { RBXScriptConnection },
	resolvedTurret = nil :: Instance?,
	turretLookupDirty = true,
	turretMuzzle = nil :: Instance?,
	turretRecoilBack = 0.0,
	turretRecoilPitch = 0.0,

	-- Weak-keyed Alien Weakpoint Part cache & Event-driven Mothership target cache
	alienWeakpointByModel = (setmetatable({}, { __mode = "k" }) :: any) :: { [Model]: BasePart | boolean },
	mothershipTargets = {} :: { Instance },
	mothershipTargetIdx = {} :: { [Instance]: number },
	mothershipScanned = false,
}

local function disconnectConnArray(arr: { RBXScriptConnection })
	for i = #arr, 1, -1 do
		arr[i]:Disconnect()
		arr[i] = nil :: any
	end
end

local function registerMothershipTarget(inst: Instance)
	if rigCache.mothershipTargetIdx[inst] ~= nil then
		return
	end
	local nm = inst.Name
	local isCore = inst:IsA("BasePart")
		and (string.sub(nm, 1, 14) == "CellPowerCore_" or inst:GetAttribute("SpaceshipCellSlot") ~= nil)
	local isDrone = inst:IsA("Model") and string.sub(nm, 1, 21) == "SpaceshipSentryDrone_"
	if isCore or isDrone then
		table.insert(rigCache.mothershipTargets, inst)
		rigCache.mothershipTargetIdx[inst] = #rigCache.mothershipTargets
	end
end

local function unregisterMothershipTarget(inst: Instance)
	local idx = rigCache.mothershipTargetIdx[inst]
	if not idx then
		return
	end
	local lastIdx = #rigCache.mothershipTargets
	if idx ~= lastIdx then
		local tail = rigCache.mothershipTargets[lastIdx]
		rigCache.mothershipTargets[idx] = tail
		rigCache.mothershipTargetIdx[tail] = idx
	end
	rigCache.mothershipTargets[lastIdx] = nil
	rigCache.mothershipTargetIdx[inst] = nil
end

Workspace.DescendantAdded:Connect(function(desc: Instance)
	local nm = desc.Name
	if string.sub(nm, 1, 14) == "CellPowerCore_" or string.sub(nm, 1, 21) == "SpaceshipSentryDrone_" then
		registerMothershipTarget(desc)
	end
end)
Workspace.DescendantRemoving:Connect(function(desc: Instance)
	if rigCache.mothershipTargetIdx[desc] ~= nil then
		unregisterMothershipTarget(desc)
	end
end)

local function ensureMothershipTargetsSeeded()
	if rigCache.mothershipScanned then
		return
	end
	rigCache.mothershipScanned = true
	for _, rootChild in ipairs(Workspace:GetChildren()) do
		local rName = rootChild.Name
		if
			string.find(rName, "Spaceship", 1, true) ~= nil
			or string.find(rName, "Mothership", 1, true) ~= nil
			or string.find(rName, "UFO", 1, true) ~= nil
			or string.find(rName, "Abduction", 1, true) ~= nil
			or rootChild:GetAttribute("IsUFOBeamFX") == true
		then
			for _, desc in ipairs(rootChild:GetDescendants()) do
				registerMothershipTarget(desc)
			end
		end
	end
end
if localPlayer:GetAttribute("InsideAlienSpaceship") == true then
	ensureMothershipTargetsSeeded()
end
localPlayer:GetAttributeChangedSignal("InsideAlienSpaceship"):Connect(function()
	if localPlayer:GetAttribute("InsideAlienSpaceship") == true then
		rigCache.mothershipScanned = false
		ensureMothershipTargetsSeeded()
	end
end)

local weaponRayParams = RaycastParams.new()
weaponRayParams.FilterType = Enum.RaycastFilterType.Exclude
weaponRayParams.IgnoreWater = true

local staticWeaponFilter: { Instance } = { debrisFolder, weaponVfxFolder }
local cachedFilterLocalChar: Model? = nil
local cachedFilterVehicle: Model? = nil
local weaponFilterDirty = true

local EXTRA_EXCLUDED_WORKSPACE_FOLDERS: { [string]: boolean } = {
	WoDDebris = true,
	WODClientMagnetCoins = true,
	WODGroundGuide = true,
	WODTutorial3DGuide = true,
}

local function clearCachedTurretRig()
	cachedTurretInstance = nil
	cachedTurretChassis = nil
	rigCache.turretMuzzle = nil
	rigCache.turretRecoilBack = 0.0
	rigCache.turretRecoilPitch = 0.0
	table.clear(cachedTurretWelds)
	currentTurretYaw = 0
	currentTurretPitch = 0
end

local function clearBoundVehicleTurretWatcher()
	disconnectConnArray(rigCache.vehicleConns)
	rigCache.boundVehicle = nil
	rigCache.resolvedTurret = nil
	rigCache.turretLookupDirty = true
	clearCachedTurretRig()
end

local function resetOverlapFilter()
	if cachedOverlapVehicle ~= nil or cachedOverlapChar ~= nil then
		cachedOverlapVehicle = nil
		cachedOverlapChar = nil
		table.clear(staticOverlapFilter)
		table.insert(staticOverlapFilter, debrisFolder)
		table.insert(staticOverlapFilter, weaponVfxFolder)
		overlapParams.FilterDescendantsInstances = staticOverlapFilter
	end
end

local function ensureStaticWeaponRayFilter(activeVehicle: Model?)
	local curChar = localPlayer.Character
	local vehValid = if activeVehicle and activeVehicle.Parent then activeVehicle else nil
	local charValid = if curChar and curChar.Parent then curChar else nil
	if not weaponFilterDirty and charValid == cachedFilterLocalChar and vehValid == cachedFilterVehicle then
		return
	end

	cachedFilterLocalChar = charValid
	cachedFilterVehicle = vehValid
	weaponFilterDirty = false

	table.clear(staticWeaponFilter)
	if not debrisFolder.Parent then
		debrisFolder.Parent = Workspace
	end
	if not weaponVfxFolder.Parent then
		weaponVfxFolder.Parent = Workspace
	end
	table.insert(staticWeaponFilter, debrisFolder)
	table.insert(staticWeaponFilter, weaponVfxFolder)
	if vehValid then
		table.insert(staticWeaponFilter, vehValid)
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		local c = plr.Character
		if c and c.Parent then
			table.insert(staticWeaponFilter, c)
		end
	end
	for folderName, _ in pairs(EXTRA_EXCLUDED_WORKSPACE_FOLDERS) do
		local f = Workspace:FindFirstChild(folderName)
		if f then
			table.insert(staticWeaponFilter, f)
		end
	end
	weaponRayParams.FilterDescendantsInstances = staticWeaponFilter
end

local function bindPlayerCharacterFilterSignals(plr: Player)
	plr.CharacterAdded:Connect(function()
		weaponFilterDirty = true
	end)
	plr.CharacterRemoving:Connect(function()
		weaponFilterDirty = true
	end)
end

for _, plr in ipairs(Players:GetPlayers()) do
	bindPlayerCharacterFilterSignals(plr)
end
Players.PlayerAdded:Connect(function(plr: Player)
	weaponFilterDirty = true
	bindPlayerCharacterFilterSignals(plr)
end)
Players.PlayerRemoving:Connect(function()
	weaponFilterDirty = true
end)
Workspace.ChildAdded:Connect(function(child: Instance)
	if EXTRA_EXCLUDED_WORKSPACE_FOLDERS[child.Name] then
		weaponFilterDirty = true
	end
end)
Workspace.ChildRemoved:Connect(function(child: Instance)
	if EXTRA_EXCLUDED_WORKSPACE_FOLDERS[child.Name] then
		weaponFilterDirty = true
	end
end)

local function getEquippedWeaponId(): string
	if optimisticWeaponId ~= nil and (os.clock() - optimisticWeaponSetAt) < 1.1 then
		return optimisticWeaponId
	end
	local raw = localPlayer:GetAttribute("EquippedWeapon")
	if type(raw) == "string" and raw ~= "" then
		return raw
	end
	if GameConfig and type(GameConfig.StarterWeapon) == "string" then
		return GameConfig.StarterWeapon
	end
	return "StarterBlaster"
end

local function resolveWeaponConfig(weaponId: string): WeaponConfigData
	local w18Default = WAVE18_WEAPON_FALLBACKS[weaponId]
	local function hydrateCfg(cfg: any): WeaponConfigData
		local defBolt = if w18Default then w18Default.BoltColor else Color3.fromRGB(65, 225, 255)
		local boltCol = if typeof(cfg.BoltColor) == "Color3" then cfg.BoltColor else defBolt
		local defMesh = if w18Default then w18Default.MeshTemplate else "Weapon_StarterBlaster"
		local defAttach = if w18Default then w18Default.AttachmentStyle else "TacticalLaserSidearm"
		local defStyle = if w18Default then w18Default.Style else "Bolt"
		return {
			Id = tostring(cfg.Id or weaponId),
			Name = tostring(cfg.Name or (if w18Default then w18Default.Name else weaponId)),
			MeshTemplate = tostring(cfg.MeshTemplate or defMesh),
			AttachmentStyle = tostring(cfg.AttachmentStyle or defAttach),
			AccentColor = if typeof(cfg.AccentColor) == "Color3"
				then cfg.AccentColor
				elseif w18Default then w18Default.AccentColor
				else boltCol,
			ReceiverColor = if typeof(cfg.ReceiverColor) == "Color3"
				then cfg.ReceiverColor
				elseif w18Default then w18Default.ReceiverColor
				else Color3.fromRGB(32, 39, 52),
			Damage = math.max(1, tonumber(cfg.Damage) or (if w18Default then w18Default.Damage else 28)),
			FireInterval = math.max(0.04, tonumber(cfg.FireInterval) or (if w18Default then w18Default.FireInterval else 0.24)),
			Range = math.max(30, tonumber(cfg.Range) or (if w18Default then w18Default.Range else 135)),
			BoltColor = boltCol,
			Style = tostring(cfg.Style or defStyle),
			Pellets = math.max(1, math.floor(tonumber(cfg.Pellets) or (if w18Default then w18Default.Pellets else 1))),
			SplashRadius = tonumber(cfg.SplashRadius) or (if w18Default then w18Default.SplashRadius else 0),
			ChainCount = math.floor(tonumber(cfg.ChainCount) or (if w18Default then w18Default.ChainCount else 0)),
			CritMultiplier = math.max(1.20, tonumber(cfg.CritMultiplier) or (if w18Default then w18Default.CritMultiplier else 1.50)),
		}
	end

	if GameConfig then
		if type(GameConfig.Weapons) == "table" and type(GameConfig.Weapons[weaponId]) == "table" then
			return hydrateCfg(GameConfig.Weapons[weaponId])
		end
		if type(GameConfig.GetWeaponConfig) == "function" then
			local ok, cfg = pcall(GameConfig.GetWeaponConfig, weaponId)
			if ok and type(cfg) == "table" and (tostring(cfg.Id or "") == weaponId or w18Default == nil) then
				return hydrateCfg(cfg)
			end
		end
	end
	if w18Default then
		return w18Default
	end
	return FALLBACK_STARTER_WEAPON
end

local function setWeaponTargetLocked(locked: boolean)
	if lastTargetLockedState ~= locked then
		lastTargetLockedState = locked
		localPlayer:SetAttribute("WeaponTargetLocked", locked)
	end
end

local function restoreAutoRotateIfNeeded()
	if autoRotateOverriddenHum then
		if autoRotateOverriddenHum.Parent then
			autoRotateOverriddenHum.AutoRotate = true
		end
		autoRotateOverriddenHum = nil
	end
end

local function isGuiChainVisible(obj: GuiObject, rootStop: Instance): boolean
	local cur: Instance? = obj
	while cur and cur ~= rootStop do
		if cur:IsA("ScreenGui") then
			if cur.Enabled == false then
				return false
			end
		elseif cur:IsA("LayerCollector") then
			if cur.Enabled == false then
				return false
			end
		elseif cur:IsA("GuiObject") then
			if cur.Visible == false then
				return false
			end
		end
		cur = cur.Parent
	end
	return cur == rootStop
end

local function isInCommandLobby(): boolean
	return localPlayer:GetAttribute("InCommandLobby") == true
end

local function isSeatedInVehicle(): boolean
	local seat, _, _ = getActiveVehicleAndChassis()
	if seat ~= nil then
		return true
	end
	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum ~= nil and (hum.Sit == true or hum.SeatPart ~= nil) then
		return true
	end
	return localPlayer:GetAttribute("InVehicle") == true or localPlayer:GetAttribute("IsDriving") == true
end

local function isCombatBlockedByUI(): boolean
	if UserInputService:GetFocusedTextBox() ~= nil then
		return true
	end
	if
		localPlayer:GetAttribute("UIModalOpen") == true
		or localPlayer:GetAttribute("HomeMenuActive") == true
		or localPlayer:GetAttribute("HomeMenuCameraActive") == true
		or localPlayer:GetAttribute("StoryCutscenePlaying") == true
		or localPlayer:GetAttribute("TriggerStoryCutscene") == true
		or localPlayer:GetAttribute("StoryMoviePlaying") == true
		or localPlayer:GetAttribute("CutsceneActive") == true
		or localPlayer:GetAttribute("WODModalOpen_Garage") == true
		or localPlayer:GetAttribute("WODModalOpen_Map") == true
		or localPlayer:GetAttribute("WODModalOpen_Wardrobe") == true
		or localPlayer:GetAttribute("WODModalOpen_Settings") == true
		or localPlayer:GetAttribute("WODModalOpen_Guide") == true
		or tostring(localPlayer:GetAttribute("ActiveModal") or "") ~= ""
	then
		return true
	end
	local lastClosed = tonumber(localPlayer:GetAttribute("LastModalClosedAt")) or 0
	if (os.clock() - lastClosed) < 0.16 then
		return true
	end
	local pGui = localPlayer:FindFirstChild("PlayerGui")
	if pGui then
		for _, modalName in ipairs({
			"HomeMenuOverlay",
			"SettingsModalBackdrop",
			"SettingsModal",
			"SpeedShopModal",
			"CreatorModal",
			"ModalBackdrop",
			"MapModalBackdrop",
			"InteractiveIronhavenMapModal",
			"GrandFinaleVictoryModal",
			"StoryMovieOverlay",
		}) do
			local found = pGui:FindFirstChild(modalName, true)
			if found and found:IsA("GuiObject") and isGuiChainVisible(found, pGui) then
				return true
			end
		end
	end
	return false
end

local function isUiBlockingWeaponFire(): boolean
	return isCombatBlockedByUI()
end

local function isClickingInteractiveGuiButton(screenPos: Vector2): boolean
	local pGui = localPlayer:FindFirstChild("PlayerGui")
	if not (pGui and pGui:IsA("BasePlayerGui")) then
		return false
	end
	local inset = Vector2.zero
	local okInset, rawInset = pcall(function()
		return GuiService:GetGuiInset()
	end)
	if okInset and typeof(rawInset) == "Vector2" then
		inset = rawInset
	end
	for _, queryPt in ipairs({ screenPos, Vector2.new(screenPos.X, math.max(0, screenPos.Y - inset.Y)) }) do
		local okList, hits = pcall(function()
			return pGui:GetGuiObjectsAtPosition(queryPt.X, queryPt.Y)
		end)
		if okList and hits then
			for _, guiObj in ipairs(hits) do
				if (guiObj:IsA("GuiButton") or guiObj:IsA("TextBox")) and isGuiChainVisible(guiObj, pGui) then
					return true
				end
			end
		end
	end
	return false
end

local CANONICAL_WEAPON_ORDER: { string } = (function()
	local baseOrder = {
		"StarterBlaster",
		"DualShockPistols",
		"PulseRifle",
		"ScatterShotgun",
		"BurstMarksmanAR",
		"EMPStunCarbine",
		"CryoBeam",
		"AcidBioRifle",
		"CryoFreezeCannon",
		"HeavyPlasmaCannon",
		"NapalmFlamer",
		"PlasmaDiscThrower",
		"TeslaCaster",
		"LaserMinigun",
		"RocketPodLauncher",
		"ClusterMortarLauncher",
		"QuantumRailgun",
		"ThermalBeamLance",
		"SniperGaussRifle",
		"NovaLauncher",
		"VoidSingularityRifle",
		"SolarAnnihilator",
		"OmegaDisruptor",
		"OrbitalStrikeDesignator",
	}
	if GameConfig and type(GameConfig.WeaponOrder) == "table" and #GameConfig.WeaponOrder > 0 then
		local out: { string } = {}
		local seen: { [string]: boolean } = {}
		for _, wid in ipairs(GameConfig.WeaponOrder) do
			local s = tostring(wid)
			if not seen[s] then
				seen[s] = true
				table.insert(out, s)
			end
		end
		for _, wid in ipairs(baseOrder) do
			if not seen[wid] then
				seen[wid] = true
				table.insert(out, wid)
			end
		end
		return out
	end
	return baseOrder
end)()

local WEAPON_SLOT_KEYS: { [Enum.KeyCode]: number } = {
	[Enum.KeyCode.One] = 1,
	[Enum.KeyCode.Two] = 2,
	[Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.Five] = 5,
	[Enum.KeyCode.Six] = 6,
	[Enum.KeyCode.Seven] = 7,
	[Enum.KeyCode.Eight] = 8,
	[Enum.KeyCode.Nine] = 9,
	[Enum.KeyCode.Zero] = 10,
}

local function getOwnedWeaponsOrdered(): { string }
	local ownedSet: { [string]: boolean } = {
		StarterBlaster = true,
	}
	local curEq = tostring(localPlayer:GetAttribute("EquippedWeapon") or "")
	if curEq ~= "" then
		ownedSet[curEq] = true
	end
	if
		localPlayer:GetAttribute("VIPOmegaDisruptor") == true
		or localPlayer:GetAttribute("Pass_VIPOmegaDisruptor") == true
		or localPlayer:GetAttribute("OmegaDisruptorPass") == true
		or localPlayer:GetAttribute("Pass_OmegaDisruptorPass") == true
	then
		ownedSet.OmegaDisruptor = true
	end
	if
		localPlayer:GetAttribute("VoidSingularityPass") == true
		or localPlayer:GetAttribute("Pass_VoidSingularityPass") == true
	then
		ownedSet.VoidSingularityRifle = true
	end
	if
		localPlayer:GetAttribute("SolarAnnihilatorPass") == true
		or localPlayer:GetAttribute("Pass_SolarAnnihilatorPass") == true
	then
		ownedSet.SolarAnnihilator = true
	end
	for _, wid in ipairs(CANONICAL_WEAPON_ORDER) do
		if
			localPlayer:GetAttribute("UnlockedWeapon_" .. wid) == true
			or localPlayer:GetAttribute("Unlocked_" .. wid) == true
		then
			ownedSet[wid] = true
		end
	end
	for _, attrKey in ipairs({ "OwnedWeaponsCSV", "UnlockedWeapons", "UnlockedWeaponsJson", "OwnedWeapons" }) do
		local raw = localPlayer:GetAttribute(attrKey)
		if type(raw) == "string" and raw ~= "" then
			local firstChar = string.sub(raw, 1, 1)
			if firstChar == "[" or firstChar == "{" then
				local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
				if ok and type(decoded) == "table" then
					for k, v in pairs(decoded) do
						if type(k) == "number" and type(v) == "string" then
							ownedSet[v] = true
						elseif type(k) == "string" and v == true then
							ownedSet[k] = true
						end
					end
				end
			else
				for tok in string.gmatch(raw, "[%w_]+") do
					ownedSet[tok] = true
				end
			end
		end
	end

	local ordered: { string } = {}
	for _, wid in ipairs(CANONICAL_WEAPON_ORDER) do
		if ownedSet[wid] == true then
			table.insert(ordered, wid)
		end
	end
	if #ordered == 0 then
		table.insert(ordered, "StarterBlaster")
	end
	return ordered
end

local triggerViewmodelEquipSpring: (() -> ())? = nil
local rebuildViewmodelForWeapon: ((weaponId: string) -> ())? = nil

local function requestQuickEquipWeapon(targetWeaponId: string)
	if targetWeaponId == "" or targetWeaponId == getEquippedWeaponId() then
		return
	end
	local now = os.clock()
	if (now - lastWeaponCycleAt) < 0.09 then
		return
	end
	lastWeaponCycleAt = now
	optimisticWeaponId = targetWeaponId
	optimisticWeaponSetAt = now
	lastAimRaycastAt = -10

	if rebuildViewmodelForWeapon then
		rebuildViewmodelForWeapon(targetWeaponId)
	end
	if triggerViewmodelEquipSpring then
		triggerViewmodelEquipSpring()
	end

	task.spawn(function()
		local equipFn = getRemoteFunction("PurchaseOrEquipWeapon")
		if equipFn then
			pcall(function()
				equipFn:InvokeServer("Equip", targetWeaponId)
			end)
		end
	end)
end

local function cycleOwnedWeaponByDelta(stepDir: number)
	local owned = getOwnedWeaponsOrdered()
	if #owned <= 1 then
		return
	end
	local curId = getEquippedWeaponId()
	local curIdx = 1
	for i, wid in ipairs(owned) do
		if wid == curId then
			curIdx = i
			break
		end
	end
	local nextIdx = ((curIdx - 1 + stepDir) % #owned) + 1
	local nextId = owned[nextIdx]
	if nextId and nextId ~= curId then
		requestQuickEquipWeapon(nextId)
	end
end

local vmMouseSwayTargetX = 0.0
local vmMouseSwayTargetY = 0.0

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if isInCommandLobby() then
		mouseFireHeld = false
		mouseAdsHeld = false
		pendingSingleShot = false
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		if gameProcessed or isUiBlockingWeaponFire() then
			return
		end
		local mouseLocked = (UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter)
		if not mouseLocked then
			local pos2D = Vector2.new(input.Position.X, input.Position.Y)
			if isClickingInteractiveGuiButton(pos2D) then
				return
			end
		end
		mouseFireHeld = true
	elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
		if not gameProcessed and not isUiBlockingWeaponFire() then
			mouseAdsHeld = true
		end
	elseif not gameProcessed and not isUiBlockingWeaponFire() then
		if input.KeyCode == Enum.KeyCode.R then
			return
		end
		local slotIdx = WEAPON_SLOT_KEYS[input.KeyCode]
		if slotIdx then
			if not isSeatedInVehicle() then
				local owned = getOwnedWeaponsOrdered()
				local targetId = owned[slotIdx]
				if targetId then
					requestQuickEquipWeapon(targetId)
				end
			end
		end
	end
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		mouseFireHeld = false
	elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
		mouseAdsHeld = false
	end
end)

UserInputService.InputChanged:Connect(function(input: InputObject, gameProcessed: boolean)
	if input.UserInputType == Enum.UserInputType.MouseMovement then
		vmMouseSwayTargetX = math.clamp(vmMouseSwayTargetX - input.Delta.X * 0.0020, -0.065, 0.065)
		vmMouseSwayTargetY = math.clamp(vmMouseSwayTargetY + input.Delta.Y * 0.0018, -0.055, 0.055)
	elseif input.UserInputType == Enum.UserInputType.MouseWheel and not gameProcessed and not isUiBlockingWeaponFire() and not isInCommandLobby() then
		if not isSeatedInVehicle() and math.abs(input.Position.Z) > 0.01 then
			local stepDir = if input.Position.Z > 0 then -1 else 1
			cycleOwnedWeaponByDelta(stepDir)
		end
	end
end)

localPlayer:GetAttributeChangedSignal("TriggerWeaponShot"):Connect(function()
	local val = localPlayer:GetAttribute("TriggerWeaponShot")
	if val == nil then
		return
	end
	local now = os.clock()
	if type(val) == "boolean" then
		if val == true then
			lastTriggerShotTrueAt = now
		elseif (now - lastTriggerShotTrueAt) < 0.16 then
			return
		end
	elseif type(val) == "number" and val <= 0 then
		return
	end
	if not isUiBlockingWeaponFire() and not isInCommandLobby() then
		pendingSingleShot = true
	end
end)

--------------------------------------------------------------------------------
-- WAVE 14: HIGH-DETAIL 3D FIRST-PERSON WEAPON VIEWMODEL & 60-FPS KINEMATICS
--------------------------------------------------------------------------------
type ViewmodelPartEntry = {
	part: BasePart,
	localCF: CFrame,
}

local HIP_VIEWMODEL_OFFSET = CFrame.new(0.42, -0.38, -1.05)
local ADS_VIEWMODEL_OFFSET = CFrame.new(0.0, -0.255, -0.84)
local SPRINT_CARRY_OFFSET = CFrame.new(-0.08, -0.07, 0.04)
	* CFrame.Angles(math.rad(-10), math.rad(22), math.rad(-12))

local fpsViewmodelModel: Model? = nil
local fpsViewmodelWeaponId = ""
local fpsViewmodelParts: { BasePart } = {}
local fpsViewmodelLocalOffsets: { CFrame } = {}
local fpsViewmodelWorldCFrames: { CFrame } = {}
local fpsMuzzleLocalOffset = CFrame.new(0, 0.05, -0.84)
local fpsMuzzleWorldPos: Vector3? = nil
local fpsFlashParts: { BasePart } = {}
local fpsFlashBaseLocalOffsets: { CFrame } = {}
local fpsFlashPartIndices: { number } = {}
local fpsSlidePartIndices: { number } = {}
local fpsSlideBaseLocalOffsets: { CFrame } = {}
local fpsFlashLight: PointLight? = nil
local fpsFlashHideAt = -10.0

local vmAdsAlpha = 0.0
local vmSprintAlpha = 0.0
local vmEvadeShiftX = 0.0
local vmEvadeDropY = 0.0
local vmEvadePitch = 0.0
local vmEvadeRoll = 0.0
local vmBreathClock = 0.0
local vmBobPhase = 0.0
local vmBobAmp = 0.0
local vmSmoothSwayX = 0.0
local vmSmoothSwayY = 0.0
local vmLastCamLook: Vector3? = nil
local vmEquipElapsed = 1.0
local VM_EQUIP_DURATION = 0.22
local vmWasVisibleLastFrame = false

-- 2nd-order snappy viewmodel recoil spring (+Z kickback 0.11..0.22 studs + upward pitch climb + mechanical slide blowback)
local vmRecoilZ = 0.0
local vmRecoilVelZ = 0.0
local vmRecoilPitch = 0.0
local vmRecoilVelPitch = 0.0
local vmRecoilRoll = 0.0
local vmRecoilVelRoll = 0.0
local vmSlideKickZ = 0.0
local lastArmorCalloutAt = -10.0
local lastCritCalloutAt = -10.0

local VM_SIDEARM_FAMILY: { [string]: boolean } = {
	StarterBlaster = true,
	DualShockPistols = true,
}
local VM_ASSAULT_FAMILY: { [string]: boolean } = {
	PulseRifle = true,
	BurstMarksmanAR = true,
	EMPStunCarbine = true,
	CryoBeam = true,
	AcidBioRifle = true,
	TeslaCaster = true,
}
local VM_SHOTGUN_PLASMA_FAMILY: { [string]: boolean } = {
	ScatterShotgun = true,
	CryoFreezeCannon = true,
	HeavyPlasmaCannon = true,
	NapalmFlamer = true,
	PlasmaDiscThrower = true,
	ClusterMortarLauncher = true,
	NovaLauncher = true,
	SolarAnnihilator = true,
}
local VM_HEAVY_SPECIAL_FAMILY: { [string]: boolean } = {
	LaserMinigun = true,
	RocketPodLauncher = true,
	QuantumRailgun = true,
	ThermalBeamLance = true,
	SniperGaussRifle = true,
	VoidSingularityRifle = true,
	OmegaDisruptor = true,
	OrbitalStrikeDesignator = true,
}

local function configureViewmodelPart(p: BasePart)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
end

local function addViewmodelPart(container: Model, p: BasePart, localCF: CFrame): number
	configureViewmodelPart(p)
	p.CFrame = localCF
	p.Parent = container
	table.insert(fpsViewmodelParts, p)
	table.insert(fpsViewmodelLocalOffsets, localCF)
	table.insert(fpsViewmodelWorldCFrames, localCF)
	return #fpsViewmodelParts
end

local function createSpanningLimbPart(
	name: string,
	pStart: Vector3,
	pEnd: Vector3,
	widthX: number,
	heightY: number,
	color: Color3,
	mat: Enum.Material
): (Part, CFrame)
	local span = pEnd - pStart
	local len = math.max(0.08, span.Magnitude)
	local mid = (pStart + pEnd) * 0.5
	local p = Instance.new("Part")
	p.Name = name
	p.Size = Vector3.new(widthX, heightY, len)
	p.Color = color
	p.Material = mat
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	local cf = CFrame.lookAt(mid, pEnd)
	return p, cf
end

local function findFirstWeaponTemplate(templateNames: { string }): BasePart?
	local folder = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	if not folder then
		return nil
	end
	for _, nm in ipairs(templateNames) do
		local found = folder:FindFirstChild(nm)
		if found then
			if found:IsA("BasePart") then
				return found
			elseif found:IsA("Model") then
				local bp = found.PrimaryPart or found:FindFirstChildWhichIsA("BasePart", true)
				if bp then
					return bp
				end
			end
		end
	end
	return nil
end

local function destroyFpsViewmodel()
	if fpsViewmodelModel then
		fpsViewmodelModel:Destroy()
		fpsViewmodelModel = nil
	end
	fpsViewmodelWeaponId = ""
	table.clear(fpsViewmodelParts)
	table.clear(fpsViewmodelLocalOffsets)
	table.clear(fpsViewmodelWorldCFrames)
	table.clear(fpsFlashParts)
	table.clear(fpsFlashBaseLocalOffsets)
	table.clear(fpsFlashPartIndices)
	table.clear(fpsSlidePartIndices)
	table.clear(fpsSlideBaseLocalOffsets)
	fpsFlashLight = nil
	fpsMuzzleWorldPos = nil
end

local function attachDistinct3DWeaponAttachmentsToViewmodel(
	vm: Model,
	cfg: WeaponConfigData,
	barrelFrontZ: number,
	targetLenZ: number
): number
	local style = cfg.AttachmentStyle
	local accent = cfg.AccentColor
	local bolt = cfg.BoltColor
	local darkMetal = Color3.fromRGB(22, 27, 36)
	local slateMetal = Color3.fromRGB(36, 44, 58)
	local goldMetal = Color3.fromRGB(245, 198, 44)
	local finalFrontZ = barrelFrontZ

	local function makePart(name: string, size: Vector3, cf: CFrame, col: Color3, mat: Enum.Material, shape: Enum.PartType?, refl: number?, transp: number?): Part
		local p = Instance.new("Part")
		p.Name = name
		if shape then
			p.Shape = shape
		end
		p.Size = size
		p.Color = col
		p.Material = mat
		p.Reflectance = refl or 0
		p.Transparency = transp or 0
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		addViewmodelPart(vm, p, cf)
		return p
	end

	if style == "TacticalLaserSidearm" then
		-- Underbarrel brushed gunmetal tactical laser module + dark textured grip frame + metallic barrel shroud
		makePart("SidearmBarrelShroud", Vector3.new(0.145, 0.145, 0.48), CFrame.new(0, 0.035, barrelFrontZ + 0.24), Color3.fromRGB(68, 78, 94), Enum.Material.Metal, nil, 0.20)
		makePart("SidearmMuzzleCrown", Vector3.new(0.08, 0.105, 0.105), CFrame.new(0, 0.04, barrelFrontZ - 0.01) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(44, 52, 64), Enum.Material.Metal, Enum.PartType.Cylinder, 0.24)
		makePart("SidearmDarkGripFrame", Vector3.new(0.128, 0.26, 0.155), CFrame.new(0, -0.175, 0.075) * CFrame.Angles(math.rad(-15), 0, 0), Color3.fromRGB(28, 32, 38), Enum.Material.Leather)
		makePart("SidearmMagBaseplate", Vector3.new(0.136, 0.045, 0.175), CFrame.new(0, -0.30, 0.11) * CFrame.Angles(math.rad(-15), 0, 0), Color3.fromRGB(58, 66, 80), Enum.Material.Metal, nil, 0.18)
		makePart("SidearmTriggerGuard", Vector3.new(0.045, 0.075, 0.14), CFrame.new(0, -0.105, -0.04), Color3.fromRGB(46, 54, 68), Enum.Material.Metal, nil, 0.16)
		makePart("SidearmLaserBox", Vector3.new(0.088, 0.078, 0.25), CFrame.new(0, -0.075, barrelFrontZ + 0.17), Color3.fromRGB(42, 50, 62), Enum.Material.Metal, nil, 0.18)
		makePart("SidearmLaserEmitter", Vector3.new(0.04, 0.032, 0.032), CFrame.new(0, -0.075, barrelFrontZ + 0.03) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		finalFrontZ = barrelFrontZ - 0.03
	elseif style == "AkimboTwinBarrel" then
		-- True Akimbo Left-Hand Shock Pistol + twin glowing side shock capacitors on BOTH pistols!
		makePart("LeftAkimboReceiver", Vector3.new(0.16, 0.23, 0.78), CFrame.new(-0.52, -0.03, -0.18), cfg.ReceiverColor, Enum.Material.Metal, nil, 0.20)
		makePart("LeftAkimboGrip", Vector3.new(0.11, 0.28, 0.15), CFrame.new(-0.52, -0.19, 0.06) * CFrame.Angles(math.rad(-15), 0, 0), darkMetal, Enum.Material.SmoothPlastic)
		makePart("LeftAkimboMuzzle", Vector3.new(0.08, 0.08, 0.08), CFrame.new(-0.52, 0.02, -0.60) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		for _, xOff in ipairs({ 0, -0.52 }) do
			for _, side in ipairs({ -1, 1 }) do
				makePart("ShockArcCapacitor", Vector3.new(0.32, 0.042, 0.042), CFrame.new(xOff + side * 0.095, 0.04, -0.28) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
			end
		end
	elseif style == "CompactSuppressorSMG" then
		-- Fluted tactical suppressor can + angled foregrip + side energy mag
		makePart("FlutedSuppressor", Vector3.new(0.36, 0.125, 0.125), CFrame.new(0, 0.04, barrelFrontZ - 0.15) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.14)
		makePart("SuppressorGlowRing", Vector3.new(0.03, 0.135, 0.135), CFrame.new(0, 0.04, barrelFrontZ - 0.04) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		makePart("AngledForegrip", Vector3.new(0.075, 0.19, 0.095), CFrame.new(0, -0.17, -0.38) * CFrame.Angles(math.rad(24), 0, 0), darkMetal, Enum.Material.SmoothPlastic)
		makePart("SidePulseCellMag", Vector3.new(0.18, 0.07, 0.11), CFrame.new(0.13, -0.02, -0.18), accent, Enum.Material.Neon)
		finalFrontZ = barrelFrontZ - 0.32
	elseif style == "BreacherPump" then
		-- Ribbed under-barrel pump action + 4-shell plasma saddle + wide breacher choke
		makePart("BreacherPumpSlide", Vector3.new(0.16, 0.11, 0.38), CFrame.new(0, -0.09, -0.44), slateMetal, Enum.Material.Metal, nil, 0.12)
		makePart("WideBreacherChoke", Vector3.new(0.19, 0.15, 0.14), CFrame.new(0, 0.05, barrelFrontZ - 0.05), darkMetal, Enum.Material.Metal, nil, 0.22)
		for shellIdx = 1, 4 do
			makePart("PlasmaShell_" .. tostring(shellIdx), Vector3.new(0.11, 0.036, 0.036), CFrame.new(0.115, 0.05, -0.08 - (shellIdx - 1) * 0.065) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
		finalFrontZ = barrelFrontZ - 0.11
	elseif style == "MarksmanACOGBarrel" then
		-- Illuminated 4x ACOG scope + extended fluted marksman barrel + folded bipod legs
		makePart("MarksmanACOGTube", Vector3.new(0.34, 0.11, 0.11), CFrame.new(0, 0.225, -0.11) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.18)
		makePart("ACOGFiberStrip", Vector3.new(0.024, 0.022, 0.22), CFrame.new(0, 0.288, -0.12), accent, Enum.Material.Neon)
		makePart("ExtendedMarksmanBarrel", Vector3.new(0.28, 0.068, 0.068), CFrame.new(0, 0.05, barrelFrontZ - 0.13) * CFrame.Angles(0, math.rad(90), 0), slateMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.22)
		for _, side in ipairs({ -1, 1 }) do
			makePart("FoldedBipodLeg", Vector3.new(0.26, 0.035, 0.035), CFrame.new(side * 0.075, -0.11, -0.52) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		finalFrontZ = barrelFrontZ - 0.26
	elseif style == "HoloTacticalAR" then
		-- Boxed Holo sight + frosted cryo side coolant tubes + top heat-sink fins
		makePart("BoxedHoloHousing", Vector3.new(0.11, 0.105, 0.15), CFrame.new(0, 0.215, -0.09), slateMetal, Enum.Material.Metal, nil, 0.15, 0.20)
		for _, side in ipairs({ -1, 1 }) do
			makePart("CryoCoolantLine", Vector3.new(0.46, 0.044, 0.044), CFrame.new(side * 0.105, 0.01, -0.34) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
	elseif style == "CryoFrostCanister" then
		-- Twin pressurized sub-zero liquid-nitrogen canisters + frost diffuser bell
		for _, side in ipairs({ -1, 1 }) do
			makePart("SubZeroNitrogenTank", Vector3.new(0.44, 0.145, 0.145), CFrame.new(side * 0.145, -0.05, -0.26) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(115, 232, 255), Enum.Material.Neon, Enum.PartType.Cylinder)
			makePart("CryoTankBand", Vector3.new(0.06, 0.158, 0.158), CFrame.new(side * 0.145, -0.05, -0.26) * CFrame.Angles(0, math.rad(90), 0), slateMetal, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		makePart("FrostDiffuserBell", Vector3.new(0.14, 0.21, 0.21), CFrame.new(0, 0.05, barrelFrontZ - 0.05) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Glass, Enum.PartType.Cylinder, 0.2, 0.22)
		finalFrontZ = barrelFrontZ - 0.12
	elseif style == "OverchargedPlasmaCoils" then
		-- 4 glowing amber toroidal plasma containment coils + dorsal carry bar
		for cIdx = 1, 4 do
			makePart("PlasmaToroid_" .. tostring(cIdx), Vector3.new(0.045, 0.25, 0.25), CFrame.new(0, 0.04, -0.22 - (cIdx - 1) * 0.14) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
		makePart("HeavyCarryHandle", Vector3.new(0.06, 0.045, 0.36), CFrame.new(0, 0.23, -0.18), darkMetal, Enum.Material.Metal)
	elseif style == "IncendiaryFuelTorch" then
		-- Twin blazing orange promethium fuel cylinders + bronze thermal shroud + pilot-flame igniter
		for _, side in ipairs({ -1, 1 }) do
			makePart("PromethiumFuelTank", Vector3.new(0.48, 0.15, 0.15), CFrame.new(side * 0.15, -0.06, -0.24) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(255, 96, 24), Enum.Material.Neon, Enum.PartType.Cylinder)
			makePart("FuelTankCap", Vector3.new(0.05, 0.16, 0.16), CFrame.new(side * 0.15, -0.06, -0.46) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(68, 38, 24), Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		makePart("ThermalHeatShroud", Vector3.new(0.22, 0.19, 0.42), CFrame.new(0, 0.05, -0.52), Color3.fromRGB(78, 42, 26), Enum.Material.Metal, nil, 0.18)
		makePart("PilotFlameTip", Vector3.new(0.075, 0.075, 0.075), CFrame.new(0, -0.06, barrelFrontZ - 0.07), Color3.fromRGB(255, 196, 54), Enum.Material.Neon, Enum.PartType.Ball)
		finalFrontZ = barrelFrontZ - 0.09
	elseif style == "TriProngTeslaEmitter" then
		-- 3 angled high-voltage tuning-fork lightning prongs + violet arc core
		for pIdx = 1, 3 do
			local ang = (pIdx - 1) * ((math.pi * 2) / 3) - math.pi * 0.5
			local rx = math.cos(ang) * 0.105
			local ry = 0.05 + math.sin(ang) * 0.105
			makePart("TeslaForkProng_" .. tostring(pIdx), Vector3.new(0.036, 0.036, 0.34), CFrame.new(rx, ry, barrelFrontZ - 0.08), accent, Enum.Material.Neon)
		end
		makePart("TeslaArcSphere", Vector3.new(0.11, 0.11, 0.11), CFrame.new(0, 0.05, barrelFrontZ - 0.06), bolt, Enum.Material.Neon, Enum.PartType.Ball)
		finalFrontZ = barrelFrontZ - 0.22
	elseif style == "RotarySixBarrelGatling" then
		-- 6-barrel rotary gatling cluster + top chainsaw bar + underslung gold power drum
		for bIdx = 1, 6 do
			local ang = (bIdx - 1) * (math.pi / 3)
			makePart(
				"GatlingRotaryBarrel_" .. tostring(bIdx),
				Vector3.new(0.46, 0.042, 0.042),
				CFrame.new(math.cos(ang) * 0.076, 0.04 + math.sin(ang) * 0.076, barrelFrontZ - 0.06) * CFrame.Angles(0, math.rad(90), 0),
				if bIdx % 2 == 0 then accent else slateMetal,
				if bIdx % 2 == 0 then Enum.Material.Neon else Enum.Material.Metal,
				Enum.PartType.Cylinder
			)
		end
		makePart("GatlingClampRing", Vector3.new(0.05, 0.22, 0.22), CFrame.new(0, 0.04, barrelFrontZ - 0.18) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder)
		makePart("GatlingPowerDrum", Vector3.new(0.24, 0.24, 0.24), CFrame.new(0, -0.19, -0.22) * CFrame.Angles(0, math.rad(90), 0), goldMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.28)
		finalFrontZ = barrelFrontZ - 0.26
	elseif style == "QuadMissilePodRack" then
		-- 4-tube armored box rocket pod + side laser rangefinder
		makePart("QuadPodHousing", Vector3.new(0.30, 0.28, 0.62), CFrame.new(0, 0.08, -0.44), Color3.fromRGB(44, 48, 56), Enum.Material.Metal, nil, 0.12)
		for _, sx in ipairs({ -0.072, 0.072 }) do
			for _, sy in ipairs({ 0.015, 0.145 }) do
				makePart("WarheadTip", Vector3.new(0.095, 0.095, 0.095), CFrame.new(sx, sy, -0.75), accent, Enum.Material.Neon, Enum.PartType.Ball)
			end
		end
		makePart("PodLaserRangefinder", Vector3.new(0.08, 0.09, 0.22), CFrame.new(0.185, 0.10, -0.38), slateMetal, Enum.Material.Metal)
		makePart("RangefinderLens", Vector3.new(0.03, 0.05, 0.05), CFrame.new(0.185, 0.10, -0.50) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
	elseif style == "QuantumAcceleratorRails" then
		-- Twin elongated floating magenta electromagnetic rail blades + 4 accelerator rings
		for _, side in ipairs({ -1, 1 }) do
			makePart("QuantumFloatingRail", Vector3.new(0.038, 0.085, targetLenZ * 0.68), CFrame.new(side * 0.115, 0.05, barrelFrontZ + 0.24), accent, Enum.Material.Neon)
		end
		for rIdx = 1, 4 do
			makePart("QuantumRing_" .. tostring(rIdx), Vector3.new(0.04, 0.27, 0.27), CFrame.new(0, 0.05, -0.26 - (rIdx - 1) * 0.17) * CFrame.Angles(0, math.rad(90), 0), bolt, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
		finalFrontZ = barrelFrontZ - 0.18
	elseif style == "LongRangeGaussOptic" then
		-- Long dual-objective variable-zoom sniper scope + ultra-long fluted gauss barrel + muzzle brake
		makePart("SniperMainScope", Vector3.new(0.56, 0.115, 0.115), CFrame.new(0, 0.24, -0.14) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.22)
		makePart("SniperObjectiveBell", Vector3.new(0.12, 0.145, 0.145), CFrame.new(0, 0.24, -0.44) * CFrame.Angles(0, math.rad(90), 0), slateMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.24)
		makePart("SniperLensGlow", Vector3.new(0.02, 0.125, 0.125), CFrame.new(0, 0.24, -0.50) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		makePart("UltraLongGaussBarrel", Vector3.new(0.42, 0.064, 0.064), CFrame.new(0, 0.05, barrelFrontZ - 0.19) * CFrame.Angles(0, math.rad(90), 0), slateMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.25)
		makePart("ChevronMuzzleBrake", Vector3.new(0.16, 0.095, 0.13), CFrame.new(0, 0.05, barrelFrontZ - 0.41), darkMetal, Enum.Material.Metal, nil, 0.22)
		finalFrontZ = barrelFrontZ - 0.46
	elseif style == "SupernovaSiegeMortar" then
		-- Oversized flared siege blast mortar bell + dorsal twin glowing fusion spheres
		makePart("SupernovaMortarBell", Vector3.new(0.24, 0.28, 0.28), CFrame.new(0, 0.06, barrelFrontZ - 0.08) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.20)
		makePart("SupernovaCoreGlow", Vector3.new(0.08, 0.24, 0.24), CFrame.new(0, 0.06, barrelFrontZ - 0.18) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		for _, side in ipairs({ -1, 1 }) do
			makePart("DorsalFusionOrb", Vector3.new(0.135, 0.135, 0.135), CFrame.new(side * 0.13, 0.16, -0.30), Color3.fromRGB(255, 168, 52), Enum.Material.Neon, Enum.PartType.Ball)
		end
		finalFrontZ = barrelFrontZ - 0.20
	elseif style == "VoidSingularityOrb" then
		-- Levitating dark-matter violet singularity sphere suspended inside curved xeno-ribs
		makePart("SingularityDarkCore", Vector3.new(0.19, 0.19, 0.19), CFrame.new(0, 0.11, -0.44), Color3.fromRGB(168, 68, 255), Enum.Material.Neon, Enum.PartType.Ball)
		makePart("SingularityEventHorizon", Vector3.new(0.03, 0.30, 0.30), CFrame.new(0, 0.11, -0.44) * CFrame.Angles(math.rad(28), 0, math.rad(90)), Color3.fromRGB(224, 152, 255), Enum.Material.Neon, Enum.PartType.Cylinder, 0, 0.20)
		for _, side in ipairs({ -1, 1 }) do
			makePart("XenoContainmentRib", Vector3.new(0.035, 0.075, 0.56), CFrame.new(side * 0.135, 0.08, -0.46) * CFrame.Angles(0, math.rad(side * -8), 0), Color3.fromRGB(36, 20, 58), Enum.Material.Metal, nil, 0.25)
		end
		finalFrontZ = barrelFrontZ - 0.14
	elseif style == "SolarGoldPrisms" then
		-- 24K sovereign gold armor shroud + 4 floating radiant solar prism wings + blazing sun core
		makePart("Sovereign24KShroud", Vector3.new(0.25, 0.18, 0.68), CFrame.new(0, 0.07, -0.38), goldMetal, Enum.Material.Metal, nil, 0.38)
		makePart("BlazingSunCore", Vector3.new(0.16, 0.16, 0.16), CFrame.new(0, 0.08, barrelFrontZ - 0.06), Color3.fromRGB(255, 236, 128), Enum.Material.Neon, Enum.PartType.Ball)
		for _, side in ipairs({ -1, 1 }) do
			for _, ySign in ipairs({ -1, 1 }) do
				makePart(
					"SolarPrismWing",
					Vector3.new(0.032, 0.11, 0.52),
					CFrame.new(side * 0.165, 0.06 + ySign * 0.095, -0.44) * CFrame.Angles(0, 0, math.rad(side * ySign * 26)),
					accent,
					Enum.Material.Neon
				)
			end
		end
		finalFrontZ = barrelFrontZ - 0.15
	elseif style == "OmegaApexCrown" then
		-- Crowned 6-fin cyan-gold apex halo array + dual floating xeno-accelerator rails + diamond core
		for finIdx = 1, 6 do
			local ang = (finIdx - 1) * (math.pi / 3)
			-- Keep top-center ADS sightline completely unobstructed by offsetting angles by 30 deg!
			local safeAng = ang + (math.pi / 6)
			local rx = math.cos(safeAng) * 0.165
			local ry = 0.05 + math.sin(safeAng) * 0.155
			makePart(
				"OmegaApexCrownFin_" .. tostring(finIdx),
				Vector3.new(0.028, 0.078, 0.48),
				CFrame.new(rx, ry, -0.48) * CFrame.Angles(0, 0, safeAng),
				if finIdx % 2 == 0 then goldMetal else accent,
				if finIdx % 2 == 0 then Enum.Material.Metal else Enum.Material.Neon,
				nil,
				if finIdx % 2 == 0 then 0.36 else 0
			)
		end
		makePart("OmegaDiamondCore", Vector3.new(0.15, 0.15, 0.15), CFrame.new(0, 0.05, barrelFrontZ - 0.08), accent, Enum.Material.Neon, Enum.PartType.Ball)
		finalFrontZ = barrelFrontZ - 0.18
	elseif style == "EMPArcDisruptorCoils" or cfg.Id == "EMPStunCarbine" then
		-- Dual side magnetic EMP induction coils + split flux-capacitor muzzle fork + top EMP status strip
		for _, side in ipairs({ -1, 1 }) do
			for cIdx = 1, 3 do
				makePart(
					"EMPInductionCoil_" .. tostring(cIdx),
					Vector3.new(0.042, 0.086, 0.086),
					CFrame.new(side * 0.108, 0.04, -0.22 - (cIdx - 1) * 0.13) * CFrame.Angles(0, 0, math.rad(90)),
					accent,
					Enum.Material.Neon,
					Enum.PartType.Cylinder
				)
			end
			makePart("EMPMuzzleForkProng", Vector3.new(0.032, 0.048, 0.22), CFrame.new(side * 0.062, 0.045, barrelFrontZ - 0.09), bolt, Enum.Material.Neon)
		end
		makePart("EMPChargeRail", Vector3.new(0.044, 0.018, 0.34), CFrame.new(0, 0.165, -0.34), accent, Enum.Material.Neon)
		finalFrontZ = barrelFrontZ - 0.19
	elseif style == "CorrosiveBioCanister" or cfg.Id == "AcidBioRifle" then
		-- Pressurized glowing toxic-lime bio-acid under-barrel canister + ribbed chitin shroud + dripping bio-nozzle
		makePart("BioAcidReservoir", Vector3.new(0.46, 0.138, 0.138), CFrame.new(0, -0.095, -0.34) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(142, 255, 54), Enum.Material.Neon, Enum.PartType.Cylinder)
		makePart("BioAcidGlassSleeve", Vector3.new(0.48, 0.156, 0.156), CFrame.new(0, -0.095, -0.34) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(185, 255, 130), Enum.Material.Glass, Enum.PartType.Cylinder, 0.18, 0.35)
		for rIdx = 1, 3 do
			makePart("BioChitinRib_" .. tostring(rIdx), Vector3.new(0.19, 0.17, 0.042), CFrame.new(0, 0.045, -0.24 - (rIdx - 1) * 0.13), Color3.fromRGB(32, 52, 34), Enum.Material.Metal, nil, 0.14)
		end
		makePart("AcidAtomizerNozzle", Vector3.new(0.13, 0.12, 0.12), CFrame.new(0, 0.048, barrelFrontZ - 0.06) * CFrame.Angles(0, math.rad(90), 0), bolt, Enum.Material.Neon, Enum.PartType.Cylinder)
		finalFrontZ = barrelFrontZ - 0.12
	elseif style == "SpinningPlasmaDiscRail" or cfg.Id == "PlasmaDiscThrower" then
		-- Horizontal magnetic disc launch slot + glowing cyan-teal plasma saw-disc seated in twin launch rails
		for _, side in ipairs({ -1, 1 }) do
			makePart("MagneticDiscGuideRail", Vector3.new(0.036, 0.052, 0.56), CFrame.new(side * 0.135, 0.05, barrelFrontZ + 0.16), slateMetal, Enum.Material.Metal, nil, 0.22)
			makePart("DiscRailNeonTrim", Vector3.new(0.016, 0.022, 0.52), CFrame.new(side * 0.152, 0.05, barrelFrontZ + 0.16), accent, Enum.Material.Neon)
		end
		makePart("ChamberedPlasmaDisc", Vector3.new(0.028, 0.29, 0.29), CFrame.new(0, 0.052, barrelFrontZ - 0.04) * CFrame.Angles(0, 0, math.rad(90)), bolt, Enum.Material.Neon, Enum.PartType.Cylinder)
		makePart("ChamberedDiscHub", Vector3.new(0.042, 0.11, 0.11), CFrame.new(0, 0.052, barrelFrontZ - 0.04) * CFrame.Angles(0, 0, math.rad(90)), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.24)
		finalFrontZ = barrelFrontZ - 0.18
	elseif style == "ClusterSubmunitionDrum" or cfg.Id == "ClusterMortarLauncher" then
		-- Heavy rotary 6-chamber sub-munition drum + perforated siege mortar tube + side ballistic quadrant
		makePart("ClusterRotaryDrum", Vector3.new(0.26, 0.27, 0.27), CFrame.new(0, -0.04, -0.24) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(54, 42, 32), Enum.Material.Metal, Enum.PartType.Cylinder, 0.16)
		for pIdx = 1, 4 do
			local ang = (pIdx - 1) * (math.pi * 0.5) + math.pi * 0.25
			makePart("DrumClusterCell_" .. tostring(pIdx), Vector3.new(0.27, 0.052, 0.052), CFrame.new(math.cos(ang) * 0.088, -0.04 + math.sin(ang) * 0.088, -0.24) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
		makePart("MortarBlastBell", Vector3.new(0.24, 0.22, 0.22), CFrame.new(0, 0.06, barrelFrontZ - 0.08) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.20)
		makePart("MortarMuzzleRing", Vector3.new(0.04, 0.23, 0.23), CFrame.new(0, 0.06, barrelFrontZ - 0.18) * CFrame.Angles(0, math.rad(90), 0), bolt, Enum.Material.Neon, Enum.PartType.Cylinder)
		finalFrontZ = barrelFrontZ - 0.20
	elseif style == "ThermalLanceEmitter" or cfg.Id == "ThermalBeamLance" then
		-- Vented tungsten heat-sink fins + blazing white-hot/crimson thermal focusing crystal + side coolant pipes
		for fIdx = 1, 4 do
			makePart("ThermalHeatSinkFin_" .. tostring(fIdx), Vector3.new(0.24, 0.19, 0.026), CFrame.new(0, 0.05, -0.28 - (fIdx - 1) * 0.13), Color3.fromRGB(64, 34, 28), Enum.Material.Metal, nil, 0.20)
		end
		for _, side in ipairs({ -1, 1 }) do
			makePart("ThermalPlasmaConduit", Vector3.new(0.58, 0.042, 0.042), CFrame.new(side * 0.118, 0.045, -0.42) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
		makePart("ThermalFocusingCrystal", Vector3.new(0.11, 0.11, 0.24), CFrame.new(0, 0.055, barrelFrontZ - 0.10), Color3.fromRGB(255, 214, 138), Enum.Material.Neon)
		finalFrontZ = barrelFrontZ - 0.22
	elseif style == "OrbitalLaserUplink" or cfg.Id == "OrbitalStrikeDesignator" then
		-- Precision orbital target-lock scope + folding satellite uplink fins + holographic sky-grid screen
		makePart("OrbitalDesignatorOptic", Vector3.new(0.42, 0.105, 0.105), CFrame.new(0, 0.235, -0.14) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.22)
		makePart("OrbitalOpticBeaconLens", Vector3.new(0.024, 0.115, 0.115), CFrame.new(0, 0.235, -0.35) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		makePart("OrbitalUplinkScreen", Vector3.new(0.11, 0.075, 0.014), CFrame.new(-0.125, 0.135, -0.16) * CFrame.Angles(0, math.rad(22), 0), Color3.fromRGB(88, 228, 255), Enum.Material.Neon, nil, 0, 0.18)
		for _, side in ipairs({ -1, 1 }) do
			makePart("SatelliteUplinkWing", Vector3.new(0.024, 0.11, 0.34), CFrame.new(side * 0.135, 0.10, -0.44) * CFrame.Angles(0, 0, math.rad(side * -32)), accent, Enum.Material.Neon)
		end
		makePart("DesignatorLaserBarrel", Vector3.new(0.28, 0.062, 0.062), CFrame.new(0, 0.05, barrelFrontZ - 0.13) * CFrame.Angles(0, math.rad(90), 0), slateMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.24)
		finalFrontZ = barrelFrontZ - 0.26
	end

	return finalFrontZ
end

local function buildArmoredTacticalForearmAndGlove(
	vm: Model,
	armPrefix: string,
	elbowPos: Vector3,
	wristPos: Vector3,
	gloveCF: CFrame,
	isLeftArm: boolean,
	isPistolGrip: boolean,
	accentColor: Color3
)
	local sleeveFabricCol = Color3.fromRGB(34, 38, 46)
	local sleeveQuiltRibCol = Color3.fromRGB(48, 54, 64)
	local titaniumBracerCol = Color3.fromRGB(64, 74, 88)
	local titaniumEdgeCol = Color3.fromRGB(94, 106, 124)
	local cuffGunmetalCol = Color3.fromRGB(54, 64, 78)
	local gloveLeatherCol = Color3.fromRGB(24, 27, 32)
	local fingerPadCol = Color3.fromRGB(32, 36, 44)

	-- 1) Dark Charcoal Quilted Ballistic Fabric Sleeve + Quilted Rib Bands
	local sleevePart, sleeveCF = createSpanningLimbPart(
		armPrefix .. "Forearm",
		elbowPos,
		wristPos,
		0.148,
		0.144,
		sleeveFabricCol,
		Enum.Material.Fabric
	)
	addViewmodelPart(vm, sleevePart, sleeveCF)

	local armSpanLen = math.max(0.16, (wristPos - elbowPos).Magnitude)
	for ribIdx = -1, 1 do
		local rib = Instance.new("Part")
		rib.Name = string.format("%sQuiltedSleeveRib_%d", armPrefix, ribIdx + 2)
		rib.Size = Vector3.new(0.154, 0.149, 0.032)
		rib.Color = sleeveQuiltRibCol
		rib.Material = Enum.Material.Fabric
		rib.TopSurface = Enum.SurfaceType.Smooth
		rib.BottomSurface = Enum.SurfaceType.Smooth
		addViewmodelPart(vm, rib, sleeveCF * CFrame.new(0, 0, ribIdx * (armSpanLen * 0.24)))
	end

	-- 2) Sculpted Gunmetal Titanium Forearm Armor Bracer + Bevel Rails
	local bracerLen = armSpanLen * 0.64
	local dorsalBracer = Instance.new("Part")
	dorsalBracer.Name = armPrefix .. "TitaniumArmorBracer"
	dorsalBracer.Size = Vector3.new(0.136, 0.046, bracerLen)
	dorsalBracer.Color = titaniumBracerCol
	dorsalBracer.Material = Enum.Material.Metal
	dorsalBracer.Reflectance = 0.16
	dorsalBracer.TopSurface = Enum.SurfaceType.Smooth
	dorsalBracer.BottomSurface = Enum.SurfaceType.Smooth
	addViewmodelPart(vm, dorsalBracer, sleeveCF * CFrame.new(0, 0.062, -0.01))

	local outerSideSign = if isLeftArm then -1 else 1
	local cheekPlate = Instance.new("Part")
	cheekPlate.Name = armPrefix .. "BracerCheekPlate"
	cheekPlate.Size = Vector3.new(0.032, 0.104, bracerLen * 0.88)
	cheekPlate.Color = titaniumBracerCol
	cheekPlate.Material = Enum.Material.Metal
	cheekPlate.Reflectance = 0.16
	cheekPlate.TopSurface = Enum.SurfaceType.Smooth
	cheekPlate.BottomSurface = Enum.SurfaceType.Smooth
	addViewmodelPart(
		vm,
		cheekPlate,
		sleeveCF * CFrame.new(outerSideSign * 0.068, 0.014, -0.01) * CFrame.Angles(0, 0, math.rad(-outerSideSign * 14))
	)

	for _, railSign in ipairs({ -1, 1 }) do
		local bevelRail = Instance.new("Part")
		bevelRail.Name = armPrefix .. (if railSign < 0 then "BracerRailL" else "BracerRailR")
		bevelRail.Size = Vector3.new(0.018, 0.020, bracerLen * 0.92)
		bevelRail.Color = titaniumEdgeCol
		bevelRail.Material = Enum.Material.Metal
		bevelRail.Reflectance = 0.20
		bevelRail.TopSurface = Enum.SurfaceType.Smooth
		bevelRail.BottomSurface = Enum.SurfaceType.Smooth
		addViewmodelPart(vm, bevelRail, sleeveCF * CFrame.new(railSign * 0.056, 0.080, -0.01))
	end

	-- Recessed Glowing Cyan Micro-Wrist-Comms Strip on the Left Arm
	if isLeftArm then
		local commsBezel = Instance.new("Part")
		commsBezel.Name = "LeftWristCommsBezel"
		commsBezel.Size = Vector3.new(0.072, 0.018, 0.135)
		commsBezel.Color = Color3.fromRGB(22, 26, 34)
		commsBezel.Material = Enum.Material.Metal
		commsBezel.Reflectance = 0.12
		commsBezel.TopSurface = Enum.SurfaceType.Smooth
		commsBezel.BottomSurface = Enum.SurfaceType.Smooth
		addViewmodelPart(vm, commsBezel, sleeveCF * CFrame.new(0.012, 0.084, -armSpanLen * 0.12))

		local commsStrip = Instance.new("Part")
		commsStrip.Name = "LeftWristCommsCyanStrip"
		commsStrip.Size = Vector3.new(0.044, 0.008, 0.098)
		commsStrip.Color = Color3.fromRGB(68, 232, 255)
		commsStrip.Material = Enum.Material.Neon
		commsStrip.Transparency = 0.08
		commsStrip.TopSurface = Enum.SurfaceType.Smooth
		commsStrip.BottomSurface = Enum.SurfaceType.Smooth
		addViewmodelPart(vm, commsStrip, sleeveCF * CFrame.new(0.012, 0.091, -armSpanLen * 0.11))

		local commsPip = Instance.new("Part")
		commsPip.Name = "LeftWristCommsPip"
		commsPip.Shape = Enum.PartType.Ball
		commsPip.Size = Vector3.new(0.014, 0.014, 0.014)
		commsPip.Color = accentColor
		commsPip.Material = Enum.Material.Neon
		addViewmodelPart(vm, commsPip, sleeveCF * CFrame.new(0.012, 0.092, -armSpanLen * 0.175))
	end

	-- 3) Reinforced Multi-Ring Tactical Wrist Cuff
	local cuffPos = elbowPos:Lerp(wristPos, 0.88)
	local cuffCF = CFrame.lookAt(cuffPos, wristPos)
	local cuff = Instance.new("Part")
	cuff.Name = armPrefix .. "WristCuff"
	cuff.Size = Vector3.new(0.156, 0.152, 0.044)
	cuff.Color = cuffGunmetalCol
	cuff.Material = Enum.Material.Metal
	cuff.Reflectance = 0.18
	cuff.TopSurface = Enum.SurfaceType.Smooth
	cuff.BottomSurface = Enum.SurfaceType.Smooth
	addViewmodelPart(vm, cuff, cuffCF)

	local cuffAccent = Instance.new("Part")
	cuffAccent.Name = armPrefix .. "WristCuffTrim"
	cuffAccent.Size = Vector3.new(0.160, 0.156, 0.012)
	cuffAccent.Color = titaniumEdgeCol
	cuffAccent.Material = Enum.Material.Metal
	cuffAccent.Reflectance = 0.22
	cuffAccent.TopSurface = Enum.SurfaceType.Smooth
	cuffAccent.BottomSurface = Enum.SurfaceType.Smooth
	addViewmodelPart(vm, cuffAccent, cuffCF * CFrame.new(0, 0, -0.022))

	-- 4) Dark Leather Tactical Combat Glove Palm + Raised Titanium Knuckle Guard + Articulated Thumb & Curved Finger Grip
	local glovePalm = Instance.new("Part")
	glovePalm.Name = armPrefix .. "Glove"
	glovePalm.Size = Vector3.new(0.128, 0.126, 0.148)
	glovePalm.Color = gloveLeatherCol
	glovePalm.Material = Enum.Material.Leather
	glovePalm.TopSurface = Enum.SurfaceType.Smooth
	glovePalm.BottomSurface = Enum.SurfaceType.Smooth
	addViewmodelPart(vm, glovePalm, gloveCF)

	local knuckleArmor = Instance.new("Part")
	knuckleArmor.Name = armPrefix .. "GloveKnuckleGuard"
	knuckleArmor.Size = Vector3.new(0.118, 0.026, 0.088)
	knuckleArmor.Color = titaniumBracerCol
	knuckleArmor.Material = Enum.Material.Metal
	knuckleArmor.Reflectance = 0.18
	knuckleArmor.TopSurface = Enum.SurfaceType.Smooth
	knuckleArmor.BottomSurface = Enum.SurfaceType.Smooth
	addViewmodelPart(vm, knuckleArmor, gloveCF * CFrame.new(outerSideSign * 0.008, 0.056, -0.018))

	-- Articulated 2-Segment Thumb wrapping around upper grip tang / forend rail
	local thumbSide = if isLeftArm then 1 else -1
	local thumbBase = Instance.new("Part")
	thumbBase.Name = armPrefix .. "GloveThumbProximal"
	thumbBase.Size = Vector3.new(0.038, 0.040, 0.074)
	thumbBase.Color = gloveLeatherCol
	thumbBase.Material = Enum.Material.Leather
	thumbBase.TopSurface = Enum.SurfaceType.Smooth
	thumbBase.BottomSurface = Enum.SurfaceType.Smooth
	local thumbBaseCF = gloveCF
		* CFrame.new(thumbSide * 0.056, 0.034, -0.036)
		* CFrame.Angles(math.rad(14), math.rad(-thumbSide * 24), math.rad(thumbSide * 18))
	addViewmodelPart(vm, thumbBase, thumbBaseCF)

	local thumbTip = Instance.new("Part")
	thumbTip.Name = armPrefix .. "GloveThumbDistal"
	thumbTip.Size = Vector3.new(0.034, 0.034, 0.058)
	thumbTip.Color = fingerPadCol
	thumbTip.Material = Enum.Material.Leather
	thumbTip.TopSurface = Enum.SurfaceType.Smooth
	thumbTip.BottomSurface = Enum.SurfaceType.Smooth
	addViewmodelPart(
		vm,
		thumbTip,
		thumbBaseCF * CFrame.new(0, -0.004, -0.052) * CFrame.Angles(math.rad(-16), math.rad(-thumbSide * 22), 0)
	)

	-- Curved 4-Finger Grip Assembly wrapping cleanly around pistol grip or rifle forend
	for fIdx = 1, 4 do
		local isTriggerFinger = (isPistolGrip and fIdx == 1)
		local fingerY = 0.038 - (fIdx - 1) * 0.028
		local fingerLen = if isTriggerFinger then 0.086 else 0.078
		local prox = Instance.new("Part")
		prox.Name = string.format("%sGloveFingerProx_%d", armPrefix, fIdx)
		prox.Size = Vector3.new(0.028, 0.026, fingerLen)
		prox.Color = gloveLeatherCol
		prox.Material = Enum.Material.Leather
		prox.TopSurface = Enum.SurfaceType.Smooth
		prox.BottomSurface = Enum.SurfaceType.Smooth

		local proxCF: CFrame
		if isTriggerFinger then
			proxCF = gloveCF
				* CFrame.new(thumbSide * 0.024, fingerY + 0.012, -0.098)
				* CFrame.Angles(math.rad(-6), math.rad(-thumbSide * 14), 0)
		elseif isPistolGrip then
			proxCF = gloveCF
				* CFrame.new(outerSideSign * 0.020, fingerY, -0.078)
				* CFrame.Angles(math.rad(-10), math.rad(outerSideSign * 32), 0)
		else
			-- C-clamp curved forend grip wrapping underneath & around handguard
			proxCF = gloveCF
				* CFrame.new(0.014 + (fIdx - 2.5) * 0.004, -0.044, -0.055 + (fIdx - 2.5) * 0.026)
				* CFrame.Angles(math.rad(-22), math.rad(-28), math.rad(16))
		end
		addViewmodelPart(vm, prox, proxCF)

		local distTip = Instance.new("Part")
		distTip.Name = string.format("%sGloveFingerTip_%d", armPrefix, fIdx)
		distTip.Size = Vector3.new(0.025, 0.024, 0.056)
		distTip.Color = fingerPadCol
		distTip.Material = Enum.Material.Leather
		distTip.TopSurface = Enum.SurfaceType.Smooth
		distTip.BottomSurface = Enum.SurfaceType.Smooth
		local curlYaw = if isTriggerFinger
			then math.rad(-thumbSide * 38)
			elseif isPistolGrip then math.rad(outerSideSign * 58)
			else math.rad(-52)
		addViewmodelPart(
			vm,
			distTip,
			proxCF * CFrame.new(0, 0, -fingerLen * 0.48 - 0.016) * CFrame.Angles(0, curlYaw, 0)
		)
	end
end

local function ensureFpsViewmodelBuilt(weaponId: string)
	if fpsViewmodelModel and fpsViewmodelWeaponId == weaponId then
		return
	end
	destroyFpsViewmodel()

	local cfg = resolveWeaponConfig(weaponId)
	local boltColor = cfg.BoltColor
	local vm = Instance.new("Model")
	vm.Name = "WODFirstPersonViewmodel"
	vm:SetAttribute("WeaponId", weaponId)

	local isSidearm = VM_SIDEARM_FAMILY[weaponId] == true
	local templateCandidates: { string } = { cfg.MeshTemplate }
	local targetLenZ = 1.34
	if isSidearm then
		table.insert(templateCandidates, "Weapon_StarterBlaster")
		targetLenZ = 0.96
	elseif VM_ASSAULT_FAMILY[weaponId] then
		table.insert(templateCandidates, "Weapon_FPSAssaultRifle")
		table.insert(templateCandidates, "Weapon_PulseRifle")
		targetLenZ = 1.34
	elseif VM_SHOTGUN_PLASMA_FAMILY[weaponId] then
		if weaponId == "PlasmaDiscThrower" then
			table.insert(templateCandidates, "Weapon_PlasmaDiscThrower")
		elseif weaponId == "ClusterMortarLauncher" then
			table.insert(templateCandidates, "Weapon_RocketPodLauncher")
		end
		table.insert(templateCandidates, "Weapon_FPSPlasmaShotgun")
		table.insert(templateCandidates, "Weapon_HeavyPlasmaCannon")
		targetLenZ = if weaponId == "PlasmaDiscThrower" then 1.44 else 1.38
	elseif VM_HEAVY_SPECIAL_FAMILY[weaponId] then
		if weaponId == "ThermalBeamLance" then
			table.insert(templateCandidates, "Weapon_ThermalBeamLance")
		elseif weaponId == "OrbitalStrikeDesignator" then
			table.insert(templateCandidates, "Weapon_SniperGaussRifle")
		end
		table.insert(templateCandidates, "Weapon_TeslaRailgun")
		table.insert(templateCandidates, "Weapon_HeavyPlasmaCannon")
		targetLenZ = if (weaponId == "SniperGaussRifle" or weaponId == "ThermalBeamLance" or weaponId == "OrbitalStrikeDesignator")
			then 1.56
			else 1.48
	end

	local tplPart = findFirstWeaponTemplate(templateCandidates)
	local receiverCenterZ = if isSidearm then -0.08 else -0.15
	local receiverCenterY = -0.08
	local barrelFrontZ = receiverCenterZ - targetLenZ * 0.5

	if tplPart then
		local gunMesh = tplPart:Clone()
		gunMesh.Name = "ViewmodelWeaponMesh"
		for _, ch in ipairs(gunMesh:GetDescendants()) do
			if ch:IsA("Script") or ch:IsA("LocalScript") or ch:IsA("ProximityPrompt") or ch:IsA("WeldConstraint") or ch:IsA("Weld") then
				ch:Destroy()
			elseif ch:IsA("BasePart") then
				configureViewmodelPart(ch)
			end
		end
		local orig = gunMesh.Size
		local zScale = targetLenZ / math.max(0.5, orig.Z)
		local maxScaledX = if (weaponId == "ThermalBeamLance" or weaponId == "PlasmaDiscThrower") then 0.34 else 0.30
		local scaledX = math.clamp(orig.X * zScale, 0.16, maxScaledX)
		local scaledY = math.clamp(orig.Y * zScale, 0.52, 0.86)
		gunMesh.Size = Vector3.new(scaledX, scaledY, targetLenZ)
		gunMesh.Material = Enum.Material.Metal
		if cfg.AttachmentStyle == "SolarGoldPrisms" then
			gunMesh.Color = Color3.fromRGB(245, 198, 44)
			gunMesh.Reflectance = 0.28
		elseif cfg.AttachmentStyle == "IncendiaryFuelTorch" or weaponId == "ThermalBeamLance" then
			gunMesh.Color = Color3.fromRGB(168, 132, 122)
			gunMesh.Reflectance = 0.18
		elseif weaponId == "AcidBioRifle" then
			gunMesh.Color = Color3.fromRGB(142, 178, 146)
			gunMesh.Reflectance = 0.16
		elseif weaponId == "PlasmaDiscThrower" or weaponId == "EMPStunCarbine" or weaponId == "OrbitalStrikeDesignator" then
			gunMesh.Color = Color3.fromRGB(196, 214, 232)
			gunMesh.Reflectance = 0.18
		elseif isSidearm or tplPart.Name == "Weapon_StarterBlaster" then
			-- Tint white/baby-blue plastic blaster texture into realistic anodized gunmetal-titanium steel!
			gunMesh.Color = Color3.fromRGB(108, 120, 138)
			gunMesh.Reflectance = 0.18
		else
			gunMesh.Color = Color3.fromRGB(176, 186, 200)
			gunMesh.Reflectance = 0.16
		end
		addViewmodelPart(vm, gunMesh, CFrame.new(0, receiverCenterY, receiverCenterZ))
		barrelFrontZ = receiverCenterZ - targetLenZ * 0.5
	else
		local body = Instance.new("Part")
		body.Name = "ViewmodelReceiver"
		body.Size = Vector3.new(0.22, 0.30, targetLenZ * 0.78)
		body.Color = cfg.ReceiverColor
		body.Material = Enum.Material.Metal
		body.Reflectance = 0.18
		addViewmodelPart(vm, body, CFrame.new(0, 0.02, -0.12))

		local barrel = Instance.new("Part")
		barrel.Name = "ViewmodelBarrelShroud"
		barrel.Size = Vector3.new(0.14, 0.16, targetLenZ * 0.48)
		barrel.Color = Color3.fromRGB(54, 64, 78)
		barrel.Material = Enum.Material.Metal
		barrel.Reflectance = 0.20
		addViewmodelPart(vm, barrel, CFrame.new(0, 0.05, -0.54))

		local grip = Instance.new("Part")
		grip.Name = "ViewmodelPistolGrip"
		grip.Size = Vector3.new(0.13, 0.32, 0.16)
		grip.Color = Color3.fromRGB(26, 30, 36)
		grip.Material = Enum.Material.Leather
		addViewmodelPart(vm, grip, CFrame.new(0, -0.17, 0.10) * CFrame.Angles(math.rad(-16), 0, 0))
		barrelFrontZ = -0.12 - targetLenZ * 0.64
	end

	-- Reciprocating Metallic Upper Slide / Bolt Carrier + Brushed Steel Slide Rails (Reflectance = 0.18..0.22)
	local slideLen = if isSidearm then (targetLenZ * 0.66) else (targetLenZ * 0.36)
	local slideCenterZ = if isSidearm then (receiverCenterZ - 0.04) else -0.16
	local slideTop = Instance.new("Part")
	slideTop.Name = "ViewmodelReciprocatingSlide"
	slideTop.Size = Vector3.new(if isSidearm then 0.142 else 0.164, 0.072, slideLen)
	slideTop.Color = Color3.fromRGB(74, 84, 100)
	slideTop.Material = Enum.Material.Metal
	slideTop.Reflectance = 0.20
	slideTop.TopSurface = Enum.SurfaceType.Smooth
	slideTop.BottomSurface = Enum.SurfaceType.Smooth
	local slideBaseCF = CFrame.new(0, 0.118, slideCenterZ)
	local slideIdx = addViewmodelPart(vm, slideTop, slideBaseCF)
	table.insert(fpsSlidePartIndices, slideIdx)
	table.insert(fpsSlideBaseLocalOffsets, slideBaseCF)

	for _, sideSign in ipairs({ -1, 1 }) do
		local rail = Instance.new("Part")
		rail.Name = if sideSign < 0 then "MetallicSlideRailL" else "MetallicSlideRailR"
		rail.Size = Vector3.new(0.016, 0.026, slideLen * 0.96)
		rail.Color = Color3.fromRGB(118, 130, 148)
		rail.Material = Enum.Material.Metal
		rail.Reflectance = 0.22
		rail.TopSurface = Enum.SurfaceType.Smooth
		rail.BottomSurface = Enum.SurfaceType.Smooth
		local railBaseCF = CFrame.new(sideSign * (if isSidearm then 0.074 else 0.086), 0.086, slideCenterZ)
		local railIdx = addViewmodelPart(vm, rail, railBaseCF)
		table.insert(fpsSlidePartIndices, railIdx)
		table.insert(fpsSlideBaseLocalOffsets, railBaseCF)

		local strip = Instance.new("Part")
		strip.Name = if sideSign < 0 then "TierGlowTrimL" else "TierGlowTrimR"
		strip.Size = Vector3.new(0.008, 0.014, targetLenZ * 0.32)
		strip.Color = cfg.AccentColor
		strip.Material = Enum.Material.Neon
		strip.Transparency = 0.32
		addViewmodelPart(vm, strip, CFrame.new(sideSign * 0.078, 0.02, -0.18))
	end

	-- Real 3D Open-Window Holographic Reflex Sight Housing + Translucent Cyan Reflex Lens + Glowing Micro-Dot
	local opticZ = -0.075
	local opticBaseY = 0.168
	local opticCenterY = 0.245
	local reflexMount = Instance.new("Part")
	reflexMount.Name = "HoloReflexBaseMount"
	reflexMount.Size = Vector3.new(0.096, 0.032, 0.145)
	reflexMount.Color = Color3.fromRGB(48, 56, 70)
	reflexMount.Material = Enum.Material.Metal
	reflexMount.Reflectance = 0.18
	reflexMount.TopSurface = Enum.SurfaceType.Smooth
	reflexMount.BottomSurface = Enum.SurfaceType.Smooth
	addViewmodelPart(vm, reflexMount, CFrame.new(0, opticBaseY, opticZ))

	if cfg.AttachmentStyle ~= "MarksmanACOGBarrel"
		and cfg.AttachmentStyle ~= "LongRangeGaussOptic"
		and cfg.AttachmentStyle ~= "OrbitalLaserUplink"
		and cfg.Id ~= "OrbitalStrikeDesignator"
	then
		for _, sideSign in ipairs({ -1, 1 }) do
			local hoodWall = Instance.new("Part")
			hoodWall.Name = if sideSign < 0 then "HoloReflexHoodWallL" else "HoloReflexHoodWallR"
			hoodWall.Size = Vector3.new(0.013, 0.106, 0.118)
			hoodWall.Color = Color3.fromRGB(62, 72, 88)
			hoodWall.Material = Enum.Material.Metal
			hoodWall.Reflectance = 0.18
			hoodWall.TopSurface = Enum.SurfaceType.Smooth
			hoodWall.BottomSurface = Enum.SurfaceType.Smooth
			addViewmodelPart(vm, hoodWall, CFrame.new(sideSign * 0.048, opticCenterY - 0.008, opticZ))
		end

		local hoodTop = Instance.new("Part")
		hoodTop.Name = "HoloReflexHoodTop"
		hoodTop.Size = Vector3.new(0.108, 0.013, 0.118)
		hoodTop.Color = Color3.fromRGB(62, 72, 88)
		hoodTop.Material = Enum.Material.Metal
		hoodTop.Reflectance = 0.18
		hoodTop.TopSurface = Enum.SurfaceType.Smooth
		hoodTop.BottomSurface = Enum.SurfaceType.Smooth
		addViewmodelPart(vm, hoodTop, CFrame.new(0, opticCenterY + 0.048, opticZ))

		local reflexLens = Instance.new("Part")
		reflexLens.Name = "HoloReflexOpticalLens"
		reflexLens.Size = Vector3.new(0.082, 0.092, 0.006)
		reflexLens.Color = Color3.fromRGB(88, 226, 255)
		reflexLens.Material = Enum.Material.Glass
		reflexLens.Transparency = 0.74
		reflexLens.Reflectance = 0.14
		reflexLens.TopSurface = Enum.SurfaceType.Smooth
		reflexLens.BottomSurface = Enum.SurfaceType.Smooth
		addViewmodelPart(vm, reflexLens, CFrame.new(0, opticCenterY - 0.006, opticZ - 0.012) * CFrame.Angles(math.rad(-8), 0, 0))
	end

	local reticleDot = Instance.new("Part")
	reticleDot.Name = "HoloOpticReticleDot"
	reticleDot.Shape = Enum.PartType.Ball
	reticleDot.Size = Vector3.new(0.010, 0.010, 0.010)
	reticleDot.Color = Color3.fromRGB(72, 238, 255)
	reticleDot.Material = Enum.Material.Neon
	reticleDot.Transparency = 0.14
	addViewmodelPart(vm, reticleDot, CFrame.new(0, opticCenterY, opticZ))

	-- Build unique 3D attachment hardware so ALL 18 weapons have zero duplicate silhouettes!
	barrelFrontZ = attachDistinct3DWeaponAttachmentsToViewmodel(vm, cfg, barrelFrontZ, targetLenZ)

	-- Multi-Part 3D Armored Tactical Defender Forearms & Combat Gloves
	buildArmoredTacticalForearmAndGlove(
		vm,
		"Right",
		Vector3.new(0.26, -0.39, 0.46),
		Vector3.new(0.025, -0.185, 0.115),
		CFrame.new(0.016, -0.162, 0.086) * CFrame.Angles(math.rad(14), math.rad(6), 0),
		false,
		true,
		cfg.AccentColor
	)

	local isAkimbo = (cfg.AttachmentStyle == "AkimboTwinBarrel")
	local lWristEnd = if isAkimbo
		then Vector3.new(-0.52, -0.20, 0.08)
		elseif isSidearm
		then Vector3.new(-0.042, -0.205, 0.075)
		else Vector3.new(-0.048, -0.120, -0.37)
	local lGloveCF = if isAkimbo
		then CFrame.new(-0.52, -0.17, 0.06) * CFrame.Angles(math.rad(14), math.rad(-4), 0)
		elseif isSidearm
		then CFrame.new(-0.032, -0.188, 0.056) * CFrame.Angles(math.rad(16), math.rad(-18), math.rad(8))
		else CFrame.new(-0.022, -0.098, -0.40) * CFrame.Angles(math.rad(8), math.rad(-14), math.rad(12))

	buildArmoredTacticalForearmAndGlove(
		vm,
		"Left",
		Vector3.new(-0.34, -0.41, 0.36),
		lWristEnd,
		lGloveCF,
		true,
		isAkimbo or isSidearm,
		cfg.AccentColor
	)

	-- Barrel Tip Muzzle Emitter & Reusable 0.045s 3D Muzzle Flash Cone + PointLight
	local muzzleZ = barrelFrontZ - 0.04
	fpsMuzzleLocalOffset = CFrame.new(0, 0.05, muzzleZ)

	local muzzleCore = Instance.new("Part")
	muzzleCore.Name = "MuzzlePoint"
	muzzleCore.Shape = Enum.PartType.Cylinder
	muzzleCore.Size = Vector3.new(0.06, 0.10, 0.10)
	muzzleCore.Color = boltColor
	muzzleCore.Material = Enum.Material.Neon
	addViewmodelPart(vm, muzzleCore, fpsMuzzleLocalOffset * CFrame.Angles(0, math.rad(90), 0))

	local flashConeCF = CFrame.new(0, 0.05, muzzleZ - 0.13)
	local flashOrb = Instance.new("Part")
	flashOrb.Name = "ViewmodelMuzzleFlashConeCore"
	flashOrb.Shape = Enum.PartType.Ball
	flashOrb.Size = Vector3.new(0.24, 0.24, 0.36)
	flashOrb.Color = boltColor:Lerp(Color3.fromRGB(255, 255, 255), 0.45)
	flashOrb.Material = Enum.Material.Neon
	flashOrb.Transparency = 1
	local idxOrb = addViewmodelPart(vm, flashOrb, flashConeCF)

	local pl = Instance.new("PointLight")
	pl.Color = boltColor
	pl.Brightness = 0
	pl.Range = 11
	pl.Shadows = true
	pl.Enabled = false
	pl.Parent = flashOrb
	fpsFlashLight = pl

	local flashBladeA = Instance.new("Part")
	flashBladeA.Name = "ViewmodelMuzzleFlashBladeA"
	flashBladeA.Size = Vector3.new(0.46, 0.06, 0.24)
	flashBladeA.Color = boltColor:Lerp(Color3.fromRGB(255, 250, 220), 0.35)
	flashBladeA.Material = Enum.Material.Neon
	flashBladeA.Transparency = 1
	local idxBladeA = addViewmodelPart(vm, flashBladeA, flashConeCF)

	local flashBladeB = Instance.new("Part")
	flashBladeB.Name = "ViewmodelMuzzleFlashBladeB"
	flashBladeB.Size = Vector3.new(0.06, 0.46, 0.24)
	flashBladeB.Color = boltColor:Lerp(Color3.fromRGB(255, 250, 220), 0.35)
	flashBladeB.Material = Enum.Material.Neon
	flashBladeB.Transparency = 1
	local idxBladeB = addViewmodelPart(vm, flashBladeB, flashConeCF)

	table.insert(fpsFlashParts, flashOrb)
	table.insert(fpsFlashBaseLocalOffsets, flashConeCF)
	table.insert(fpsFlashPartIndices, idxOrb)

	table.insert(fpsFlashParts, flashBladeA)
	table.insert(fpsFlashBaseLocalOffsets, flashConeCF)
	table.insert(fpsFlashPartIndices, idxBladeA)

	table.insert(fpsFlashParts, flashBladeB)
	table.insert(fpsFlashBaseLocalOffsets, flashConeCF)
	table.insert(fpsFlashPartIndices, idxBladeB)

	vm:SetAttribute("UsedMeshTemplate", tplPart ~= nil)
	fpsViewmodelModel = vm
	fpsViewmodelWeaponId = weaponId
end

ReplicatedStorage.ChildAdded:Connect(function(ch: Instance)
	if ch.Name == "WODMeshTemplates" then
		if fpsViewmodelModel and fpsViewmodelModel:GetAttribute("UsedMeshTemplate") ~= true then
			destroyFpsViewmodel()
		end
	end
end)

local function pulseViewmodelRecoilAndMuzzleFlash(cfg: WeaponConfigData)
	local heavy = (cfg.Id == "ScatterShotgun"
		or cfg.Id == "CryoFreezeCannon"
		or cfg.Id == "HeavyPlasmaCannon"
		or cfg.Id == "PlasmaDiscThrower"
		or cfg.Id == "RocketPodLauncher"
		or cfg.Id == "ClusterMortarLauncher"
		or cfg.Id == "QuantumRailgun"
		or cfg.Id == "ThermalBeamLance"
		or cfg.Id == "SniperGaussRifle"
		or cfg.Id == "NovaLauncher"
		or cfg.Id == "VoidSingularityRifle"
		or cfg.Id == "SolarAnnihilator"
		or cfg.Id == "OmegaDisruptor"
		or cfg.Id == "OrbitalStrikeDesignator")
	local targetKickZ = if heavy
		then 0.21
		elseif cfg.Id == "TeslaCaster" then 0.16
		elseif cfg.Id == "LaserMinigun" then 0.11
		else 0.135
	local targetPitchDeg = if heavy
		then 5.4
		elseif cfg.Id == "LaserMinigun" then 2.2
		else 3.4

	local adsDamp = 1.0 - vmAdsAlpha * 0.38
	vmRecoilVelZ = math.clamp(vmRecoilVelZ + targetKickZ * 26.0 * adsDamp, 0, 7.2)
	vmRecoilVelPitch = math.clamp(vmRecoilVelPitch + math.rad(targetPitchDeg) * 24.0 * adsDamp, 0, math.rad(210))
	local rollDir = if math.random() < 0.5 then -1 else 1
	vmRecoilVelRoll = math.clamp(vmRecoilVelRoll + rollDir * math.rad(if heavy then 2.4 else 1.4) * 20.0 * adsDamp, -math.rad(95), math.rad(95))
	vmSlideKickZ = if VM_SIDEARM_FAMILY[cfg.Id] then 0.105 else 0.085

	fpsFlashHideAt = os.clock() + 0.048
	local spinRoll = math.random() * math.pi * 2
	for i, fp in ipairs(fpsFlashParts) do
		fp.Transparency = 0.04
		local pIdx = fpsFlashPartIndices[i]
		local baseCF = fpsFlashBaseLocalOffsets[i]
		if pIdx and baseCF then
			fpsViewmodelLocalOffsets[pIdx] = baseCF * CFrame.Angles(0, 0, spinRoll)
		end
	end
	if fpsFlashLight then
		fpsFlashLight.Enabled = true
		fpsFlashLight.Brightness = 3.6
	end
end

triggerViewmodelEquipSpring = function()
	vmEquipElapsed = 0.0
end

rebuildViewmodelForWeapon = function(wId: string)
	ensureFpsViewmodelBuilt(wId)
end

local function syncAdsAttribute(adsNow: boolean)
	if lastAdsAttributeState ~= adsNow then
		lastAdsAttributeState = adsNow
		localPlayer:SetAttribute("IsAimingDownSights", adsNow)
	end
end

local function isGamepadAdsPressed(): boolean
	if UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonL2) then
		return true
	end
	local okPad, padState = pcall(function()
		return UserInputService:GetGamepadState(Enum.UserInputType.Gamepad1)
	end)
	if okPad and padState then
		for _, st in ipairs(padState) do
			if st.KeyCode == Enum.KeyCode.ButtonL2 and st.Position.Z > 0.25 then
				return true
			end
		end
	end
	return false
end

local wasHidingCharacterWeaponInLobby = false

local function isCharacterEquippedWeaponContainer(child: Instance): boolean
	return child.Name == "EquippedDefenderWeapon"
		or child.Name == "EquippedWeaponModel"
		or child.Name == "WeaponModel"
		or string.sub(child.Name, 1, 7) == "Weapon_"
		or child:GetAttribute("IsWeaponModel") == true
		or child:IsA("Tool")
end

local function clearBoundCharacterWeaponCache()
	disconnectConnArray(rigCache.charConns)
	disconnectConnArray(rigCache.weaponDescConns)
	rigCache.boundChar = nil
	table.clear(rigCache.charWeaponParts)
	rigCache.charWeaponMuzzle = nil
	rigCache.charWeaponPrimaryContainer = nil
	rigCache.charWeaponDirty = true
	rigCache.charVisDirty = true
	rigCache.lastVisModifier = -1
end

local function rebuildCharacterWeaponCache(char: Model)
	disconnectConnArray(rigCache.weaponDescConns)
	table.clear(rigCache.charWeaponParts)
	rigCache.charWeaponMuzzle = nil
	rigCache.charWeaponPrimaryContainer = nil
	rigCache.charWeaponDirty = false
	rigCache.charVisDirty = true

	local bestMuzzlePrio = 999
	local function inspectWeaponNode(node: Instance)
		if node:IsA("BasePart") then
			table.insert(rigCache.charWeaponParts, node)
		end
		local prio = MUZZLE_NAME_PRIORITY[node.Name]
		if prio and prio < bestMuzzlePrio and (node:IsA("Attachment") or node:IsA("BasePart")) then
			bestMuzzlePrio = prio
			rigCache.charWeaponMuzzle = node
		end
	end

	for _, child in ipairs(char:GetChildren()) do
		if isCharacterEquippedWeaponContainer(child) then
			if rigCache.charWeaponPrimaryContainer == nil or child.Name == "EquippedDefenderWeapon" then
				rigCache.charWeaponPrimaryContainer = child
			end
			inspectWeaponNode(child)
			for _, desc in ipairs(child:GetDescendants()) do
				inspectWeaponNode(desc)
			end
			table.insert(
				rigCache.weaponDescConns,
				child.DescendantAdded:Connect(function(desc: Instance)
					if desc:IsA("BasePart") or MUZZLE_NAME_PRIORITY[desc.Name] ~= nil then
						rigCache.charWeaponDirty = true
						rigCache.charVisDirty = true
					end
				end)
			)
			table.insert(
				rigCache.weaponDescConns,
				child.DescendantRemoving:Connect(function(desc: Instance)
					if desc:IsA("BasePart") or desc == rigCache.charWeaponMuzzle then
						rigCache.charWeaponDirty = true
						rigCache.charVisDirty = true
					end
				end)
			)
		end
	end
end

local function ensureCharacterWeaponPartsCached(char: Model?): { BasePart }
	if not char or not char.Parent then
		if rigCache.boundChar ~= nil then
			clearBoundCharacterWeaponCache()
		end
		return rigCache.charWeaponParts
	end
	if rigCache.boundChar ~= char then
		clearBoundCharacterWeaponCache()
		rigCache.boundChar = char
		rigCache.charWeaponDirty = true
		table.insert(
			rigCache.charConns,
			char.ChildAdded:Connect(function(child: Instance)
				if isCharacterEquippedWeaponContainer(child) then
					rigCache.charWeaponDirty = true
					rigCache.charVisDirty = true
				end
			end)
		)
		table.insert(
			rigCache.charConns,
			char.ChildRemoved:Connect(function(child: Instance)
				if isCharacterEquippedWeaponContainer(child) or child == rigCache.charWeaponPrimaryContainer then
					rigCache.charWeaponDirty = true
					rigCache.charVisDirty = true
				end
			end)
		)
	end
	if rigCache.charWeaponDirty then
		rebuildCharacterWeaponCache(char)
	end
	return rigCache.charWeaponParts
end

local function applyCachedCharacterWeaponTransparency(char: Model?, targetMod: number, forceWrite: boolean)
	local parts = ensureCharacterWeaponPartsCached(char)
	if not forceWrite and not rigCache.charVisDirty and rigCache.lastVisModifier == targetMod then
		return
	end
	rigCache.charVisDirty = false
	rigCache.lastVisModifier = targetMod
	for i = 1, #parts do
		local p = parts[i]
		if p.Parent and math.abs(p.LocalTransparencyModifier - targetMod) > 0.01 then
			p.LocalTransparencyModifier = targetMod
		end
	end
end

local function restoreLobbyHiddenCharacterWeapons(restoreTransparencyMod: number)
	wasHidingCharacterWeaponInLobby = false
	rigCache.charVisDirty = true
	applyCachedCharacterWeaponTransparency(localPlayer.Character, restoreTransparencyMod, true)
end

local function syncLobbyCharacterWeaponVisibility(char: Model?, inLobby: boolean)
	if inLobby then
		wasHidingCharacterWeaponInLobby = true
		applyCachedCharacterWeaponTransparency(char, 1, false)
	elseif wasHidingCharacterWeaponInLobby then
		local onFootMode = tostring(localPlayer:GetAttribute("OnFootCameraMode") or "FirstPerson")
		local effFps = localPlayer:GetAttribute("EffectiveFirstPersonActive")
		local useThirdPerson = (onFootMode == "ThirdPerson") or (effFps == false)
		restoreLobbyHiddenCharacterWeapons(if useThirdPerson then 0 else 1)
	end
end

local function hideFpsViewmodelImmediately()
	vmWasVisibleLastFrame = false
	fpsMuzzleWorldPos = nil
	if fpsViewmodelModel and fpsViewmodelModel.Parent ~= nil then
		fpsViewmodelModel.Parent = nil
	end
	local camNow = Workspace.CurrentCamera
	if camNow then
		local stray = camNow:FindFirstChild("WODFirstPersonViewmodel")
		if stray then
			stray.Parent = nil
		end
	end
end

localPlayer:GetAttributeChangedSignal("InCommandLobby"):Connect(function()
	if isInCommandLobby() then
		mouseFireHeld = false
		mouseAdsHeld = false
		pendingSingleShot = false
		syncAdsAttribute(false)
		hideFpsViewmodelImmediately()
		syncLobbyCharacterWeaponVisibility(localPlayer.Character, true)
	else
		restoreLobbyHiddenCharacterWeapons(0)
	end
end)

localPlayer:GetAttributeChangedSignal("EffectiveFirstPersonActive"):Connect(function()
	rigCache.charVisDirty = true
	if localPlayer:GetAttribute("EffectiveFirstPersonActive") == false then
		hideFpsViewmodelImmediately()
	end
end)

localPlayer:GetAttributeChangedSignal("OnFootCameraMode"):Connect(function()
	rigCache.charVisDirty = true
	if tostring(localPlayer:GetAttribute("OnFootCameraMode") or "FirstPerson") == "ThirdPerson" then
		hideFpsViewmodelImmediately()
	end
end)

-- 60 FPS Procedural Viewmodel Update right AFTER CameraAndFXController (`Camera.Value + 2`)
RunService:BindToRenderStep("WODFirstPersonViewmodelStep", Enum.RenderPriority.Camera.Value + 2, function(rawDt: number)
	local dt = math.clamp(rawDt, 1 / 240, 0.1)
	local cam = Workspace.CurrentCamera

	if mouseAdsHeld and not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
		mouseAdsHeld = false
	end

	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local inCommandLobby = isInCommandLobby()
	syncLobbyCharacterWeaponVisibility(char, inCommandLobby)
	local isSeated = isSeatedInVehicle()
	local uiBlocked = isUiBlockingWeaponFire()
	if uiBlocked or inCommandLobby then
		mouseAdsHeld = false
		mouseFireHeld = false
		pendingSingleShot = false
	end
	local onFootMode = tostring(localPlayer:GetAttribute("OnFootCameraMode") or "FirstPerson")
	local effectiveFirstPersonActive = localPlayer:GetAttribute("EffectiveFirstPersonActive")

	local adsDesired = (not inCommandLobby)
		and (not isSeated)
		and (not uiBlocked)
		and (hum ~= nil and hum.Health > 0)
		and (mouseAdsHeld or isGamepadAdsPressed() or localPlayer:GetAttribute("TouchADS") == true)
	syncAdsAttribute(adsDesired)

	local shouldHideViewmodel = inCommandLobby
		or (effectiveFirstPersonActive == false)
		or (onFootMode == "ThirdPerson")
		or isSeated
		or uiBlocked
		or (localPlayer:GetAttribute("HomeMenuActive") == true)
		or (localPlayer:GetAttribute("StoryCutscenePlaying") == true)
		or (cam == nil)
		or (hum == nil or hum.Health <= 0)
		or (hrp == nil)

	if shouldHideViewmodel or not cam or not hrp or not hum then
		hideFpsViewmodelImmediately()
		return
	end

	local equippedId = getEquippedWeaponId()
	ensureFpsViewmodelBuilt(equippedId)
	local vm = fpsViewmodelModel
	if not vm then
		return
	end

	if not vmWasVisibleLastFrame then
		vmWasVisibleLastFrame = true
		vmEquipElapsed = 0.0
	end
	if vm.Parent ~= cam then
		vm.Parent = cam
	end

	local now = os.clock()
	if fpsFlashLight and fpsFlashLight.Brightness > 0 and now >= fpsFlashHideAt then
		fpsFlashLight.Brightness = 0
		fpsFlashLight.Enabled = false
		for _, fp in ipairs(fpsFlashParts) do
			fp.Transparency = 1
		end
	end

	-- 1) Hip-fire <-> Centered ADS Optic Lerp
	local targetAds = if adsDesired then 1.0 else 0.0
	vmAdsAlpha += (targetAds - vmAdsAlpha) * math.min(1, dt * 14.5)
	local baseOffsetCF = HIP_VIEWMODEL_OFFSET:Lerp(ADS_VIEWMODEL_OFFSET, vmAdsAlpha)

	-- 2) Idle Breathing Sway
	vmBreathClock += dt * 1.85
	local breathScale = 1.0 - vmAdsAlpha * 0.72
	local breathX = math.cos(vmBreathClock * 0.5) * 0.0055 * breathScale
	local breathY = math.sin(vmBreathClock) * 0.0085 * breathScale
	local breathPitch = math.sin(vmBreathClock) * math.rad(0.38) * breathScale

	-- 3) Smooth Camera & Mouse-Delta Rotational Lag Sway (works across Mouse Lock, Gamepad & Touch!)
	local curCamLook = cam.CFrame.LookVector
	if vmLastCamLook ~= nil then
		local camRight = cam.CFrame.RightVector
		local camUp = cam.CFrame.UpVector
		local lookDelta = curCamLook - vmLastCamLook
		local yawTurn = lookDelta:Dot(camRight)
		local pitchTurn = lookDelta:Dot(camUp)
		vmMouseSwayTargetX = math.clamp(vmMouseSwayTargetX - yawTurn * 0.28, -0.072, 0.072)
		vmMouseSwayTargetY = math.clamp(vmMouseSwayTargetY - pitchTurn * 0.24, -0.062, 0.062)
	end
	vmLastCamLook = curCamLook
	vmSmoothSwayX += (vmMouseSwayTargetX - vmSmoothSwayX) * math.min(1, dt * 15.5)
	vmSmoothSwayY += (vmMouseSwayTargetY - vmSmoothSwayY) * math.min(1, dt * 15.5)
	vmMouseSwayTargetX += (0 - vmMouseSwayTargetX) * math.min(1, dt * 11.5)
	vmMouseSwayTargetY += (0 - vmMouseSwayTargetY) * math.min(1, dt * 11.5)
	local swayDamp = 1.0 - vmAdsAlpha * 0.68
	local lagX = vmSmoothSwayX * swayDamp
	local lagY = vmSmoothSwayY * swayDamp
	local lagYaw = vmSmoothSwayX * 0.95 * swayDamp
	local lagPitch = -vmSmoothSwayY * 0.85 * swayDamp
	local lagRoll = -vmSmoothSwayX * 1.30 * swayDamp

	-- 4) Walk / Sprint Figure-8 Step Bob + Tactical Sprint Low-Ready Carry Pose + Evade Dash Banking Tilt
	local vel = hrp.AssemblyLinearVelocity
	local horizSpeed = Vector3.new(vel.X, 0, vel.Z).Magnitude
	local grounded = (hum.FloorMaterial ~= Enum.Material.Air)
	local isSprinting = (not adsDesired)
		and (
			localPlayer:GetAttribute("IsOnFootSprinting") == true
			or (
				localPlayer:GetAttribute("IsOnFootSprinting") == nil
				and localPlayer:GetAttribute("IsSprinting") == true
				and horizSpeed > 18.0
			)
		)
	local gamepadTriggerFire = UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonR1)
		or UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonR2)
	if not gamepadTriggerFire then
		local okG, states = pcall(function()
			return UserInputService:GetGamepadState(Enum.UserInputType.Gamepad1)
		end)
		if okG and type(states) == "table" then
			for _, st in ipairs(states) do
				if st.KeyCode == Enum.KeyCode.ButtonR2 and st.Position.Z > 0.22 then
					gamepadTriggerFire = true
					break
				end
			end
		end
	end
	local firePressedNow = mouseFireHeld
		or (not UserInputService:GetFocusedTextBox() and UserInputService:IsKeyDown(Enum.KeyCode.F))
		or gamepadTriggerFire
		or (localPlayer:GetAttribute("TouchFireWeapon") == true)
		or (localPlayer:GetAttribute("TouchFire") == true)
		or (localPlayer:GetAttribute("WODHudFireHeld") == true)
		or pendingSingleShot
	local activelyShooting = firePressedNow or ((now - lastActiveFiringAt) < 0.20)

	local targetBobAmp = if (grounded and horizSpeed > 1.2)
		then math.clamp(horizSpeed / 26.0, 0.22, 1.15)
		else 0.0
	vmBobAmp += (targetBobAmp - vmBobAmp) * math.min(1, dt * 10.0)
	if vmBobAmp > 0.01 then
		local bobFreq = if isSprinting then 14.2 else 9.4
		vmBobPhase += dt * bobFreq
	end
	local bobScale = vmBobAmp * (1.0 - vmAdsAlpha * 0.78)
	-- True Lissajous Figure-8 Walk/Sprint Stride Bob (2 vertical footfalls per left-right stride!)
	local bobX = math.sin(vmBobPhase * 0.5) * 0.026 * bobScale
	local bobY = -math.abs(math.sin(vmBobPhase)) * 0.025 * bobScale
	local bobPitch = -math.abs(math.sin(vmBobPhase)) * math.rad(0.95) * bobScale
	local bobRoll = math.sin(vmBobPhase * 0.5) * math.rad(1.45) * bobScale

	local wantSprintCarry = if (isSprinting and not activelyShooting and not adsDesired) then 1.0 else 0.0
	if wantSprintCarry > vmSprintAlpha then
		vmSprintAlpha += (wantSprintCarry - vmSprintAlpha) * math.min(1, dt * 11.5)
	elseif firePressedNow or activelyShooting or adsDesired then
		-- Snap back to crisp forward ready in < 0.08s the instant the player presses Fire or Right-Click ADS!
		vmSprintAlpha = math.max(0.0, math.min(vmSprintAlpha * math.exp(-dt * 42.0), vmSprintAlpha - dt * 16.5))
	else
		vmSprintAlpha += (0.0 - vmSprintAlpha) * math.min(1, dt * 13.5)
		if vmSprintAlpha < 0.001 then
			vmSprintAlpha = 0.0
		end
	end

	-- Natural sprint figure-8 carry sway layered smoothly while in tactical sprint low-ready
	local sprintFig8X = math.sin(vmBobPhase * 0.5) * 0.018 * vmSprintAlpha
	local sprintFig8Y = -math.abs(math.cos(vmBobPhase * 0.5)) * 0.015 * vmSprintAlpha
	local sprintFig8Yaw = math.sin(vmBobPhase * 0.5) * math.rad(2.1) * vmSprintAlpha

	-- Subtle banking tilt on the 3D viewmodel during Tactical Evade Dash (IsEvadeDodging)
	local isEvadeDodging = (localPlayer:GetAttribute("IsEvadeDodging") == true)
		or (localPlayer:GetAttribute("IsDodging") == true)
	local targetEvadeX = 0.0
	local targetEvadeY = 0.0
	local targetEvadePitch = 0.0
	local targetEvadeRoll = 0.0
	if isEvadeDodging then
		local localHorizVel = cam.CFrame:VectorToObjectSpace(Vector3.new(vel.X, 0, vel.Z))
		local latNorm = math.clamp(localHorizVel.X / 52.0, -1.0, 1.0)
		local fwdNorm = math.clamp(-localHorizVel.Z / 52.0, -1.0, 1.0)
		local evadeAdsDamp = 1.0 - vmAdsAlpha * 0.65
		targetEvadeX = -latNorm * 0.036 * evadeAdsDamp
		targetEvadeY = -0.026 * evadeAdsDamp
		targetEvadePitch = math.rad(-3.2) * fwdNorm * evadeAdsDamp
		local bankRad = if math.abs(latNorm) > 0.12
			then -latNorm * math.rad(5.4)
			else math.rad(-2.2)
		targetEvadeRoll = bankRad * evadeAdsDamp
	end
	local evadeLerp = math.min(1, dt * 16.5)
	vmEvadeShiftX += (targetEvadeX - vmEvadeShiftX) * evadeLerp
	vmEvadeDropY += (targetEvadeY - vmEvadeDropY) * evadeLerp
	vmEvadePitch += (targetEvadePitch - vmEvadePitch) * evadeLerp
	vmEvadeRoll += (targetEvadeRoll - vmEvadeRoll) * evadeLerp

	-- 5) Equip Raise Spring (0.22s smooth ease-out scaled by ReloadServos)
	local equipDropY = 0.0
	local equipBackZ = 0.0
	local equipPitch = 0.0
	local equipRoll = 0.0
	local effectiveEquipDur = math.max(0.11, VM_EQUIP_DURATION * getReloadServosIntervalMultiplier())
	if vmEquipElapsed < effectiveEquipDur then
		vmEquipElapsed = math.min(effectiveEquipDur, vmEquipElapsed + dt)
		local u = 1.0 - (vmEquipElapsed / effectiveEquipDur)
		local ease = u * u * (2.6 * u - 1.6)
		local k = math.max(0, u * u) * 0.7 + math.max(0, ease) * 0.3
		equipDropY = -0.38 * k
		equipBackZ = 0.14 * k
		equipPitch = math.rad(-24.0) * k
		equipRoll = math.rad(7.5) * k
	end

	-- 6) Snappy 2nd-Order Recoil Kickback Spring + Mechanical Slide/Bolt Blowback
	do
		local substeps = math.clamp(math.ceil(dt / (1 / 120)), 1, 6)
		local h = dt / substeps
		local stiffZ = 34.0 * 34.0
		local dampZ = 2.0 * 0.82 * 34.0
		local stiffP = 30.0 * 30.0
		local dampP = 2.0 * 0.80 * 30.0
		local stiffR = 28.0 * 28.0
		local dampR = 2.0 * 0.82 * 28.0
		for _ = 1, substeps do
			local accZ = -vmRecoilZ * stiffZ - vmRecoilVelZ * dampZ
			vmRecoilVelZ += accZ * h
			vmRecoilZ += vmRecoilVelZ * h

			local accP = -vmRecoilPitch * stiffP - vmRecoilVelPitch * dampP
			vmRecoilVelPitch += accP * h
			vmRecoilPitch += vmRecoilVelPitch * h

			local accR = -vmRecoilRoll * stiffR - vmRecoilVelRoll * dampR
			vmRecoilVelRoll += accR * h
			vmRecoilRoll += vmRecoilVelRoll * h
		end
		vmRecoilZ = math.clamp(vmRecoilZ, -0.03, 0.24)
		vmRecoilPitch = math.clamp(vmRecoilPitch, -math.rad(2.0), math.rad(11.0))
		vmRecoilRoll = math.clamp(vmRecoilRoll, -math.rad(4.5), math.rad(4.5))
	end

	if vmSlideKickZ > 0.0005 then
		vmSlideKickZ = math.max(0.0, vmSlideKickZ * math.exp(-dt * 36.0) - dt * 0.18)
		for i, pIdx in ipairs(fpsSlidePartIndices) do
			local baseCF = fpsSlideBaseLocalOffsets[i]
			if pIdx and baseCF then
				fpsViewmodelLocalOffsets[pIdx] = baseCF * CFrame.new(0, 0, vmSlideKickZ)
			end
		end
	elseif #fpsSlidePartIndices > 0 and vmSlideKickZ > 0.0 then
		vmSlideKickZ = 0.0
		for i, pIdx in ipairs(fpsSlidePartIndices) do
			local baseCF = fpsSlideBaseLocalOffsets[i]
			if pIdx and baseCF then
				fpsViewmodelLocalOffsets[pIdx] = baseCF
			end
		end
	end

	local sprintPoseCF = if vmSprintAlpha > 0.0005
		then CFrame.identity:Lerp(SPRINT_CARRY_OFFSET, vmSprintAlpha)
		else CFrame.identity

	local kinematicCF = baseOffsetCF
		* sprintPoseCF
		* CFrame.new(
			breathX + lagX + bobX + sprintFig8X + vmEvadeShiftX,
			breathY + lagY + bobY + sprintFig8Y + equipDropY + vmEvadeDropY,
			vmRecoilZ + equipBackZ
		)
		* CFrame.Angles(
			breathPitch + lagPitch + bobPitch + vmRecoilPitch + equipPitch + vmEvadePitch,
			lagYaw + sprintFig8Yaw,
			lagRoll + bobRoll + vmRecoilRoll + equipRoll + vmEvadeRoll
		)

	local worldOriginCF = cam.CFrame * kinematicCF
	fpsMuzzleWorldPos = (worldOriginCF * fpsMuzzleLocalOffset).Position

	for i = 1, #fpsViewmodelParts do
		fpsViewmodelWorldCFrames[i] = worldOriginCF * fpsViewmodelLocalOffsets[i]
	end
	Workspace:BulkMoveTo(fpsViewmodelParts, fpsViewmodelWorldCFrames, Enum.BulkMoveMode.FireCFrameChanged)
end)

--------------------------------------------------------------------------------
-- 3D Sci-Fi Laser, Plasma, Cryo, Tesla Lightning VFX & Floating Damage Popups
--------------------------------------------------------------------------------
local function makeNeonCylinder(name: string, pA: Vector3, pB: Vector3, thickness: number, color: Color3, transparency: number): Part
	local delta = pB - pA
	local length = math.max(0.15, delta.Magnitude)
	local mid = (pA + pB) * 0.5
	local lookTarget = if delta.Magnitude > 0.005 then pB else (pA + Vector3.new(0, 0, -1))

	local part = Instance.new("Part")
	part.Name = name
	part.Shape = Enum.PartType.Cylinder
	part.Material = Enum.Material.Neon
	part.Color = color
	part.Transparency = transparency
	part.Size = Vector3.new(length, thickness, thickness)
	part.CFrame = CFrame.lookAt(mid, lookTarget) * CFrame.Angles(0, math.rad(90), 0)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Parent = weaponVfxFolder
	return part
end

local function spawnMuzzleFlash(muzzlePos: Vector3, boltColor: Color3)
	if frameBudget.weaponVfxCount > getActiveWeaponVfxCap() then
		return
	end
	local flash = Instance.new("Part")
	flash.Name = "WeaponMuzzleFlash"
	flash.Shape = Enum.PartType.Ball
	flash.Material = Enum.Material.Neon
	flash.Color = boltColor:Lerp(Color3.fromRGB(255, 255, 255), 0.35)
	flash.Size = Vector3.new(1.15, 1.15, 1.15)
	flash.Transparency = 0.08
	flash.Position = muzzlePos
	flash.Anchored = true
	flash.CanCollide = false
	flash.CanQuery = false
	flash.CanTouch = false
	flash.CastShadow = false
	flash.Parent = weaponVfxFolder

	local light = Instance.new("PointLight")
	light.Color = boltColor
	light.Brightness = 2.6
	light.Range = 9
	light.Shadows = false
	light.Parent = flash

	TweenService:Create(flash, TweenInfo.new(0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.22, 0.22, 0.22),
		Transparency = 1,
	}):Play()
	Debris:AddItem(flash, 0.09)
end

local function spawnImpactPointSpark(hitPos: Vector3, boltColor: Color3, lightRange: number, duration: number)
	if frameBudget.weaponVfxCount > getActiveWeaponVfxCap() then
		return
	end
	local spark = Instance.new("Part")
	spark.Name = "WeaponImpactSpark"
	spark.Shape = Enum.PartType.Ball
	spark.Material = Enum.Material.Neon
	spark.Color = boltColor:Lerp(Color3.fromRGB(255, 255, 255), 0.3)
	spark.Size = Vector3.new(1.3, 1.3, 1.3)
	spark.Transparency = 0.05
	spark.Position = hitPos
	spark.Anchored = true
	spark.CanCollide = false
	spark.CanQuery = false
	spark.CanTouch = false
	spark.CastShadow = false
	spark.Parent = weaponVfxFolder

	local pl = Instance.new("PointLight")
	pl.Color = boltColor
	pl.Brightness = 3.4
	pl.Range = lightRange
	pl.Shadows = false
	pl.Parent = spark

	TweenService:Create(spark, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(2.8, 2.8, 2.8),
		Transparency = 1,
	}):Play()
	Debris:AddItem(spark, duration + 0.04)
end

local function spawnExpandingShockRing(hitPos: Vector3, aimDir: Vector3, boltColor: Color3, endDiameter: number, duration: number)
	if frameBudget.weaponVfxCount > getActiveWeaponVfxCap() then
		return
	end
	local normalDir = if aimDir.Magnitude > 0.01 then aimDir.Unit else Vector3.new(0, 1, 0)
	local ring = Instance.new("Part")
	ring.Name = "WeaponShockRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Material = Enum.Material.Neon
	ring.Color = boltColor
	ring.Transparency = 0.14
	ring.Size = Vector3.new(0.22, 1.4, 1.4)
	ring.CFrame = CFrame.lookAt(hitPos, hitPos + normalDir) * CFrame.Angles(0, math.rad(90), 0)
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Parent = weaponVfxFolder

	TweenService:Create(ring, TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.10, endDiameter, endDiameter),
		Transparency = 1,
	}):Play()
	Debris:AddItem(ring, duration + 0.04)
end

-- Crisp 3D surface-normal impact sparks & material-matched dust/snow/wood/asphalt puff on world/prop impacts
local function spawnSurfaceNormalImpactSparksAndDust(
	hitPos: Vector3,
	rawNormal: Vector3,
	rawShotDir: Vector3,
	hitPart: BasePart?,
	cfg: WeaponConfigData
)
	if frameBudget.weaponVfxCount > getActiveWeaponVfxCap() then
		return
	end
	local shotDir = if rawShotDir.Magnitude > 0.005 then rawShotDir.Unit else Vector3.new(0, 0, -1)
	local hitNormal = if rawNormal.Magnitude > 0.005 then rawNormal.Unit else -shotDir
	if hitNormal:Dot(shotDir) > 0.05 then
		hitNormal = -hitNormal
	end
	local reflectRaw = shotDir - 2 * shotDir:Dot(hitNormal) * hitNormal
	local reflectDir = if reflectRaw.Magnitude > 0.005 then reflectRaw.Unit else hitNormal
	local outVec = (hitNormal * 0.62 + reflectDir * 0.38)
	local outDir = if outVec.Magnitude > 0.01 then outVec.Unit else hitNormal

	local host = Instance.new("Part")
	host.Name = "WeaponSurfaceImpactHost"
	host.Size = Vector3.new(0.2, 0.2, 0.2)
	host.Transparency = 1
	host.Anchored = true
	host.CanCollide = false
	host.CanQuery = false
	host.CanTouch = false
	host.CastShadow = false
	host.CFrame = CFrame.lookAt(hitPos + hitNormal * 0.06, hitPos + hitNormal * 0.06 + outDir)
	host.Parent = weaponVfxFolder

	local sparkPE = Instance.new("ParticleEmitter")
	sparkPE.Name = "SurfaceNormalSparks"
	sparkPE.EmissionDirection = Enum.NormalId.Front
	sparkPE.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 245)),
		ColorSequenceKeypoint.new(0.4, cfg.BoltColor:Lerp(Color3.fromRGB(255, 224, 130), 0.45)),
		ColorSequenceKeypoint.new(1, cfg.BoltColor),
	})
	sparkPE.LightEmission = 1.0
	sparkPE.LightInfluence = 0
	sparkPE.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.30),
		NumberSequenceKeypoint.new(0.55, 0.16),
		NumberSequenceKeypoint.new(1, 0.0),
	})
	sparkPE.Squash = NumberSequence.new(0.85)
	sparkPE.Lifetime = NumberRange.new(0.14, 0.30)
	sparkPE.Speed = NumberRange.new(20, 42)
	sparkPE.SpreadAngle = Vector2.new(38, 38)
	sparkPE.Acceleration = Vector3.new(0, -64, 0)
	sparkPE.Rate = 0
	sparkPE.Parent = host
	sparkPE:Emit(scaleCosmeticCount(12, 4))

	if frameBudget.cosmeticScale >= 0.40 then
		local mat = if hitPart then hitPart.Material else Enum.Material.Concrete
		local dustColorA = Color3.fromRGB(168, 174, 184)
		local dustColorB = Color3.fromRGB(108, 114, 124)
		if mat == Enum.Material.Snow or mat == Enum.Material.Ice or mat == Enum.Material.Glacier then
			dustColorA = Color3.fromRGB(224, 232, 242)
			dustColorB = Color3.fromRGB(184, 196, 212)
		elseif mat == Enum.Material.Wood or mat == Enum.Material.WoodPlanks then
			dustColorA = Color3.fromRGB(198, 152, 96)
			dustColorB = Color3.fromRGB(134, 96, 54)
		elseif mat == Enum.Material.Grass or mat == Enum.Material.LeafyGrass or mat == Enum.Material.Ground then
			dustColorA = Color3.fromRGB(136, 146, 118)
			dustColorB = Color3.fromRGB(88, 94, 76)
		elseif mat == Enum.Material.Asphalt then
			dustColorA = Color3.fromRGB(124, 130, 140)
			dustColorB = Color3.fromRGB(76, 82, 92)
		end

		if mat ~= Enum.Material.Metal and mat ~= Enum.Material.DiamondPlate and mat ~= Enum.Material.Neon then
			local dustPE = Instance.new("ParticleEmitter")
			dustPE.Name = "SurfaceImpactDustBurst"
			dustPE.EmissionDirection = Enum.NormalId.Front
			dustPE.Color = ColorSequence.new(dustColorA, dustColorB)
			dustPE.LightEmission = 0.06
			dustPE.LightInfluence = 0.85
			dustPE.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.42),
				NumberSequenceKeypoint.new(0.55, 0.68),
				NumberSequenceKeypoint.new(1, 1.0),
			})
			dustPE.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.45),
				NumberSequenceKeypoint.new(1, 1.85),
			})
			dustPE.Lifetime = NumberRange.new(0.22, 0.42)
			dustPE.Speed = NumberRange.new(6, 15)
			dustPE.SpreadAngle = Vector2.new(54, 54)
			dustPE.Drag = 2.2
			dustPE.Acceleration = Vector3.new(0, 2.5, 0)
			dustPE.Rate = 0
			dustPE.Parent = host
			dustPE:Emit(scaleCosmeticCount(7, 2))
		end

		-- Surface-normal impact flash disc flush against hit normal
		spawnExpandingShockRing(hitPos + hitNormal * 0.05, hitNormal, cfg.BoltColor, 2.6, 0.12)
	end

	Debris:AddItem(host, 0.48)
end

local function spawnSinglePlasmaBolt(
	startPos: Vector3,
	hitPos: Vector3,
	boltColor: Color3,
	thickness: number,
	skipGenericHitSpark: boolean?
)
	local delta = hitPos - startPos
	local dist = delta.Magnitude
	local dir = if dist > 0.05 then delta.Unit else Vector3.new(0, 0, -1)
	local boltLen = math.clamp(dist * 0.38, 3.6, 11.5)

	local startMid = startPos + dir * math.min(boltLen * 0.5, dist * 0.5)
	local endMid = hitPos - dir * math.min(boltLen * 0.5, dist * 0.5)
	local startCF = CFrame.lookAt(startMid, startMid + dir) * CFrame.Angles(0, math.rad(90), 0)
	local endCF = CFrame.lookAt(endMid, endMid + dir) * CFrame.Angles(0, math.rad(90), 0)

	local bolt = Instance.new("Part")
	bolt.Name = "PlasmaBolt"
	bolt.Shape = Enum.PartType.Cylinder
	bolt.Material = Enum.Material.Neon
	bolt.Color = boltColor
	bolt.Transparency = 0.08
	bolt.Size = Vector3.new(boltLen, thickness, thickness)
	bolt.CFrame = startCF
	bolt.Anchored = true
	bolt.CanCollide = false
	bolt.CanQuery = false
	bolt.CanTouch = false
	bolt.CastShadow = false
	bolt.Parent = weaponVfxFolder

	TweenService:Create(bolt, TweenInfo.new(0.085, Enum.EasingStyle.Linear), {
		CFrame = endCF,
	}):Play()
	Debris:AddItem(bolt, 0.10)

	-- Crisp white-hot 3D tracer filament core + full-span tracer beam wake (scaled cleanly by frame budget)
	local vfxCap = getActiveWeaponVfxCap()
	if frameBudget.cosmeticScale >= 0.50 and frameBudget.weaponVfxCount < vfxCap - 4 then
		local coreFilament = Instance.new("Part")
		coreFilament.Name = "PlasmaBoltHotCore"
		coreFilament.Shape = Enum.PartType.Cylinder
		coreFilament.Material = Enum.Material.Neon
		coreFilament.Color = boltColor:Lerp(Color3.fromRGB(250, 254, 255), 0.72)
		coreFilament.Transparency = 0.0
		coreFilament.Size = Vector3.new(boltLen * 0.88, thickness * 0.44, thickness * 0.44)
		coreFilament.CFrame = startCF
		coreFilament.Anchored = true
		coreFilament.CanCollide = false
		coreFilament.CanQuery = false
		coreFilament.CanTouch = false
		coreFilament.CastShadow = false
		coreFilament.Parent = weaponVfxFolder
		TweenService:Create(coreFilament, TweenInfo.new(0.085, Enum.EasingStyle.Linear), {
			CFrame = endCF,
		}):Play()
		Debris:AddItem(coreFilament, 0.10)
	end

	if frameBudget.weaponVfxCount < vfxCap then
		local wake = makeNeonCylinder("BoltTracerWake", startPos, hitPos, thickness * 0.42, boltColor:Lerp(Color3.fromRGB(235, 248, 255), 0.25), 0.34)
		TweenService:Create(wake, TweenInfo.new(0.095, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(wake.Size.X, 0.03, 0.03),
			Transparency = 1,
		}):Play()
		Debris:AddItem(wake, 0.11)
	end

	if not skipGenericHitSpark then
		task.delay(0.072, function()
			spawnImpactPointSpark(hitPos, boltColor, 11, 0.12)
		end)
	end
end

local function spawnInstantLaserBeam(
	startPos: Vector3,
	hitPos: Vector3,
	boltColor: Color3,
	style: string,
	skipGenericHitSpark: boolean?
)
	local isHeavyBeam = (style == "RailBeam" or style == "OmegaBeam")
	local outerDia = if isHeavyBeam then 0.66 else 0.40
	local coreDia = if isHeavyBeam then 0.28 else 0.16

	local outerBeam = makeNeonCylinder("LaserOuterBeam", startPos, hitPos, outerDia, boltColor, 0.08)
	local coreBeam = makeNeonCylinder("LaserCoreBeam", startPos, hitPos, coreDia, Color3.fromRGB(245, 252, 255), 0.02)

	local fadeInfo = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(outerBeam, fadeInfo, {
		Size = Vector3.new(outerBeam.Size.X, 0.05, 0.05),
		Transparency = 1,
	}):Play()
	TweenService:Create(coreBeam, fadeInfo, {
		Size = Vector3.new(coreBeam.Size.X, 0.02, 0.02),
		Transparency = 1,
	}):Play()
	Debris:AddItem(outerBeam, 0.16)
	Debris:AddItem(coreBeam, 0.16)

	if not skipGenericHitSpark then
		local dir = hitPos - startPos
		local ringDia = if style == "OmegaBeam" then 11.5 elseif style == "RailBeam" then 9.5 else 5.8
		spawnExpandingShockRing(hitPos, dir, boltColor, ringDia, 0.18)
		spawnImpactPointSpark(hitPos, boltColor, if isHeavyBeam then 16 else 11, 0.15)
	end
end

local function spawnPlasmaBlastSphere(
	startPos: Vector3,
	hitPos: Vector3,
	cfg: WeaponConfigData,
	skipGenericHitSpark: boolean?
)
	local isNova = (cfg.Style == "NovaBlast")
	local blastColor = if isNova then Color3.fromRGB(255, 115, 45) else cfg.BoltColor
	local coreColor = Color3.fromRGB(255, 225, 110)

	-- Fast plasma carrier streak into expanding glowing orange/gold blast sphere at hitPos
	spawnSinglePlasmaBolt(startPos, hitPos, blastColor, if isNova then 0.68 else 0.52, skipGenericHitSpark)

	local maxDia = math.clamp((if cfg.SplashRadius > 0 then cfg.SplashRadius * 1.45 else 18), 14, 34)
	local blastSphere = Instance.new("Part")
	blastSphere.Name = "PlasmaBlastSphere"
	blastSphere.Shape = Enum.PartType.Ball
	blastSphere.Material = Enum.Material.Neon
	blastSphere.Color = blastColor
	blastSphere.Size = Vector3.new(2.2, 2.2, 2.2)
	blastSphere.Transparency = 0.14
	blastSphere.Position = hitPos
	blastSphere.Anchored = true
	blastSphere.CanCollide = false
	blastSphere.CanQuery = false
	blastSphere.CanTouch = false
	blastSphere.CastShadow = false
	blastSphere.Parent = weaponVfxFolder

	local pl = Instance.new("PointLight")
	pl.Color = coreColor
	pl.Brightness = if isNova then 4.5 else 3.6
	pl.Range = if isNova then 26 else 19
	pl.Shadows = false
	pl.Parent = blastSphere

	local coreSphere = Instance.new("Part")
	coreSphere.Name = "PlasmaBlastCore"
	coreSphere.Shape = Enum.PartType.Ball
	coreSphere.Material = Enum.Material.Neon
	coreSphere.Color = coreColor
	coreSphere.Size = Vector3.new(1.4, 1.4, 1.4)
	coreSphere.Transparency = 0.05
	coreSphere.Position = hitPos
	coreSphere.Anchored = true
	coreSphere.CanCollide = false
	coreSphere.CanQuery = false
	coreSphere.CanTouch = false
	coreSphere.CastShadow = false
	coreSphere.Parent = weaponVfxFolder

	local dur = if isNova then 0.28 else 0.22
	TweenService:Create(blastSphere, TweenInfo.new(dur, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Size = Vector3.new(maxDia, maxDia, maxDia),
		Transparency = 1,
	}):Play()
	TweenService:Create(coreSphere, TweenInfo.new(dur * 0.85, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(maxDia * 0.58, maxDia * 0.58, maxDia * 0.58),
		Transparency = 1,
	}):Play()
	Debris:AddItem(blastSphere, dur + 0.04)
	Debris:AddItem(coreSphere, dur + 0.04)

	spawnExpandingShockRing(hitPos, Vector3.yAxis, coreColor, maxDia * 1.15, dur)
end

local function spawnJaggedLightningArc(pStart: Vector3, pEnd: Vector3, boltColor: Color3, thickness: number)
	local span = pEnd - pStart
	local dist = span.Magnitude
	local dir = if dist > 0.05 then span.Unit else Vector3.new(0, 0, -1)
	local refUp = if math.abs(dir.Y) > 0.92 then Vector3.xAxis else Vector3.yAxis
	local sideA = dir:Cross(refUp).Unit
	local sideB = dir:Cross(sideA).Unit

	local jitterAmp = math.clamp(dist * 0.08, 0.85, 2.75)
	local j1 = (sideA * ((math.random() - 0.5) * 2.0) + sideB * ((math.random() - 0.5) * 1.6)) * jitterAmp
	local j2 = (-j1 * 0.72) + (sideA * ((math.random() - 0.5) * 1.4) + sideB * ((math.random() - 0.5) * 1.4)) * jitterAmp

	local p1 = pStart:Lerp(pEnd, 0.34) + j1
	local p2 = pStart:Lerp(pEnd, 0.68) + j2

	local nodes = { pStart, p1, p2, pEnd }
	local fadeInfo = TweenInfo.new(0.13, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	for i = 1, 3 do
		local seg = makeNeonCylinder("TeslaLightningSeg", nodes[i], nodes[i + 1], thickness, boltColor, 0.04)
		TweenService:Create(seg, fadeInfo, {
			Size = Vector3.new(seg.Size.X, 0.04, 0.04),
			Transparency = 1,
		}):Play()
		Debris:AddItem(seg, 0.15)
	end
end

local function spawnChainLightningVFX(
	startPos: Vector3,
	hitPos: Vector3,
	cfg: WeaponConfigData,
	skipGenericHitSpark: boolean?
)
	local electricColor = cfg.BoltColor
	local brightArcColor = electricColor:Lerp(Color3.fromRGB(235, 215, 255), 0.42)
	spawnJaggedLightningArc(startPos, hitPos, electricColor, 0.36)
	if frameBudget.weaponVfxCount < getActiveWeaponVfxCap() then
		spawnJaggedLightningArc(startPos, hitPos, brightArcColor, 0.16)
	end
	if not skipGenericHitSpark then
		spawnImpactPointSpark(hitPos, electricColor, 14, 0.15)
	end

	-- Visual chain arcs jumping from hitPos to nearby alive AlienMonster targets
	local maxChains = math.clamp(cfg.ChainCount, 1, 3)
	if maxChains > 0 and frameBudget.weaponVfxCount < getActiveWeaponVfxCap() - 12 then
		local chained = 0
		for _, alienInst in ipairs(cachedAlienTargets) do
			if chained >= maxChains then
				break
			end
			if alienInst:IsA("Model") and alienInst.Parent then
				local center = (alienInst:FindFirstChild("HumanoidRootPart") :: BasePart?) or alienInst.PrimaryPart
				if center then
					local d = (center.Position - hitPos).Magnitude
					if d > 2.8 and d <= 22.0 then
						local alienHum = alienInst:FindFirstChildOfClass("Humanoid")
						local hpAttr = alienInst:GetAttribute("AlienHP") or alienInst:GetAttribute("HP") or alienInst:GetAttribute("Health")
						local alive = (not alienHum or alienHum.Health > 0) and (type(hpAttr) ~= "number" or hpAttr > 0)
						if alive then
							chained += 1
							spawnJaggedLightningArc(hitPos, center.Position, brightArcColor, 0.24)
						end
					end
				end
			end
		end
	end
end

local function playLocalWeaponFireSound(cfg: WeaponConfigData)
	if localPlayer:GetAttribute("InCommandLobby") == true then
		return
	end
	local now = os.clock()
	if (now - lastWeaponSfxAt) < 0.055 then
		return
	end
	lastWeaponSfxAt = now

	local sfxScale = tonumber(localPlayer:GetAttribute("SFXVolume")) or 1.0
	if sfxScale <= 0.001 then
		return
	end

	local style = cfg.Style
	local sound = Instance.new("Sound")
	sound.Name = "WODWeaponFireSFX"
	if style == "PlasmaSplash" or style == "NovaBlast" or style == "ClusterMortarSalvo" or cfg.Id == "ClusterMortarLauncher" then
		sound.SoundId = "rbxasset://sounds/bass.mp3"
		sound.Volume = 0.24 * sfxScale
		sound.PlaybackSpeed = if (style == "NovaBlast" or cfg.Id == "ClusterMortarLauncher") then 0.90 else 1.18
	elseif style == "OrbitalStrikeBeam" or cfg.Id == "OrbitalStrikeDesignator" then
		sound.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		sound.Volume = 0.25 * sfxScale
		sound.PlaybackSpeed = 0.66
	elseif style == "ThermalMeltLance" or cfg.Id == "ThermalBeamLance" then
		sound.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		sound.Volume = 0.23 * sfxScale
		sound.PlaybackSpeed = 0.86
	elseif style == "PlasmaDiscCleave" or cfg.Id == "PlasmaDiscThrower" then
		sound.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		sound.Volume = 0.21 * sfxScale
		sound.PlaybackSpeed = 1.54
	elseif style == "RailBeam" or style == "OmegaBeam" then
		sound.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		sound.Volume = 0.22 * sfxScale
		sound.PlaybackSpeed = 0.78
	elseif style == "ChainLightning" or style == "EMPStunPulse" or cfg.Id == "EMPStunCarbine" then
		sound.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		sound.Volume = 0.20 * sfxScale
		sound.PlaybackSpeed = if cfg.Id == "EMPStunCarbine" then 1.72 else 1.62
	elseif style == "Spread" then
		sound.SoundId = "rbxasset://sounds/bass.mp3"
		sound.Volume = 0.22 * sfxScale
		sound.PlaybackSpeed = 1.45
	else
		sound.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		sound.Volume = 0.16 * sfxScale
		sound.PlaybackSpeed = if style == "RapidBeam" then 1.48 elseif (style == "CryoBeam" or cfg.Id == "AcidBioRifle") then 1.24 else 1.36
	end

	local grp = SoundService:FindFirstChild("WODClientSFXGroup")
	if grp and grp:IsA("SoundGroup") then
		sound.SoundGroup = grp
	end
	sound.Parent = SoundService
	sound:Play()
	Debris:AddItem(sound, 0.45)
end

local function spawnPlasmaDiscThrowerVFX(
	startPos: Vector3,
	hitPos: Vector3,
	cfg: WeaponConfigData,
	skipGenericHitSpark: boolean?
)
	local delta = hitPos - startPos
	local dist = math.max(1.5, delta.Magnitude)
	local dir = if delta.Magnitude > 0.05 then delta.Unit else Vector3.new(0, 0, -1)
	local flightDur = math.clamp(dist / 210.0, 0.06, 0.17)

	local disc = Instance.new("Part")
	disc.Name = "CleavingPlasmaDisc"
	disc.Shape = Enum.PartType.Cylinder
	disc.Material = Enum.Material.Neon
	disc.Color = cfg.BoltColor
	disc.Size = Vector3.new(0.16, 3.4, 3.4)
	disc.Transparency = 0.04
	disc.CFrame = CFrame.lookAt(startPos, startPos + dir) * CFrame.Angles(0, 0, math.rad(90))
	disc.Anchored = true
	disc.CanCollide = false
	disc.CanQuery = false
	disc.CanTouch = false
	disc.CastShadow = false
	disc.Parent = weaponVfxFolder

	local endCF = CFrame.lookAt(hitPos, hitPos + dir) * CFrame.Angles(0, math.rad(180), math.rad(90))
	TweenService:Create(disc, TweenInfo.new(flightDur, Enum.EasingStyle.Linear), {
		CFrame = endCF,
	}):Play()
	Debris:AddItem(disc, flightDur + 0.04)

	if frameBudget.weaponVfxCount < getActiveWeaponVfxCap() then
		local ribbon = Instance.new("Part")
		ribbon.Name = "PlasmaDiscRibbonWake"
		ribbon.Material = Enum.Material.Neon
		ribbon.Color = cfg.AccentColor
		ribbon.Transparency = 0.36
		ribbon.Size = Vector3.new(2.2, 0.09, dist)
		ribbon.CFrame = CFrame.lookAt((startPos + hitPos) * 0.5, hitPos)
		ribbon.Anchored = true
		ribbon.CanCollide = false
		ribbon.CanQuery = false
		ribbon.CanTouch = false
		ribbon.CastShadow = false
		ribbon.Parent = weaponVfxFolder
		TweenService:Create(ribbon, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.3, 0.03, dist),
			Transparency = 1,
		}):Play()
		Debris:AddItem(ribbon, 0.16)
	end

	task.delay(flightDur * 0.85, function()
		spawnExpandingShockRing(hitPos, Vector3.yAxis, cfg.BoltColor, 13.5, 0.20)
		if not skipGenericHitSpark then
			spawnImpactPointSpark(hitPos, cfg.BoltColor, 14, 0.16)
		end
	end)
end

local function spawnThermalBeamLanceVFX(
	startPos: Vector3,
	hitPos: Vector3,
	cfg: WeaponConfigData,
	skipGenericHitSpark: boolean?
)
	local outerLance = makeNeonCylinder("ThermalLanceOuterBeam", startPos, hitPos, 0.78, cfg.BoltColor, 0.08)
	local midLance = makeNeonCylinder("ThermalLanceMidBeam", startPos, hitPos, 0.44, Color3.fromRGB(255, 192, 68), 0.04)
	local hotCore = makeNeonCylinder("ThermalLanceWhiteCore", startPos, hitPos, 0.20, Color3.fromRGB(255, 252, 240), 0.0)

	local fadeInfo = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	for _, b in ipairs({ outerLance, midLance, hotCore }) do
		TweenService:Create(b, fadeInfo, {
			Size = Vector3.new(b.Size.X, 0.03, 0.03),
			Transparency = 1,
		}):Play()
		Debris:AddItem(b, 0.24)
	end

	local dir = hitPos - startPos
	spawnExpandingShockRing(hitPos, dir, Color3.fromRGB(255, 174, 58), 10.5, 0.22)
	if not skipGenericHitSpark then
		spawnImpactPointSpark(hitPos, cfg.BoltColor, 17, 0.20)
	end
end

local function spawnOrbitalStrikeBeamVFX(
	startPos: Vector3,
	hitPos: Vector3,
	cfg: WeaponConfigData
)
	-- 1) Pinpoint target-designator laser from weapon muzzle to designated coordinates
	local designatorRay = makeNeonCylinder("OrbitalTargetDesignatorLaser", startPos, hitPos, 0.16, cfg.BoltColor, 0.12)
	TweenService:Create(designatorRay, TweenInfo.new(0.20, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(designatorRay.Size.X, 0.02, 0.02),
		Transparency = 1,
	}):Play()
	Debris:AddItem(designatorRay, 0.22)

	-- 2) Ground target-lock ring + towering vertical sky-to-ground orbital plasma beam!
	spawnExpandingShockRing(hitPos + Vector3.new(0, 0.15, 0), Vector3.yAxis, cfg.BoltColor, 26.0, 0.34)
	spawnExpandingShockRing(hitPos + Vector3.new(0, 0.25, 0), Vector3.yAxis, Color3.fromRGB(235, 252, 255), 16.0, 0.26)

	if frameBudget.weaponVfxCount < getActiveWeaponVfxCap() then
		local skyTop = hitPos + Vector3.new(0, 155, 0)
		local outerPillar = makeNeonCylinder("OrbitalSkyPillarOuter", skyTop, hitPos, 5.4, cfg.BoltColor, 0.16)
		local innerPillar = makeNeonCylinder("OrbitalSkyPillarCore", skyTop, hitPos, 2.2, Color3.fromRGB(240, 254, 255), 0.02)
		local pillarFade = TweenInfo.new(0.38, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		TweenService:Create(outerPillar, pillarFade, {
			Size = Vector3.new(outerPillar.Size.X, 0.35, 0.35),
			Transparency = 1,
		}):Play()
		TweenService:Create(innerPillar, pillarFade, {
			Size = Vector3.new(innerPillar.Size.X, 0.12, 0.12),
			Transparency = 1,
		}):Play()
		Debris:AddItem(outerPillar, 0.42)
		Debris:AddItem(innerPillar, 0.42)
	end
	spawnImpactPointSpark(hitPos + Vector3.new(0, 0.6, 0), cfg.BoltColor, 28, 0.32)
end

local function spawnClusterMortarSalvoVFX(
	startPos: Vector3,
	hitPos: Vector3,
	cfg: WeaponConfigData,
	skipGenericHitSpark: boolean?
)
	spawnPlasmaBlastSphere(startPos, hitPos, cfg, skipGenericHitSpark)
	-- 4 radial secondary sub-burst bomblets detonating around impact center
	for bIdx = 1, 4 do
		local ang = (bIdx - 1) * (math.pi * 0.5) + 0.38
		local subOffset = Vector3.new(math.cos(ang) * 7.2, 0.4, math.sin(ang) * 7.2)
		local subPos = hitPos + subOffset
		if frameBudget.weaponVfxCount < getActiveWeaponVfxCap() then
			local bomblet = Instance.new("Part")
			bomblet.Name = "ClusterSubBomblet"
			bomblet.Shape = Enum.PartType.Ball
			bomblet.Material = Enum.Material.Neon
			bomblet.Color = cfg.BoltColor
			bomblet.Size = Vector3.new(0.62, 0.62, 0.62)
			bomblet.Position = hitPos + Vector3.new(0, 0.8, 0)
			bomblet.Anchored = true
			bomblet.CanCollide = false
			bomblet.CanQuery = false
			bomblet.CanTouch = false
			bomblet.CastShadow = false
			bomblet.Parent = weaponVfxFolder
			TweenService:Create(bomblet, TweenInfo.new(0.20, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = subPos,
			}):Play()
			Debris:AddItem(bomblet, 0.23)
		end
		task.delay(0.20, function()
			spawnExpandingShockRing(subPos, Vector3.yAxis, cfg.BoltColor, 11.5, 0.20)
			spawnImpactPointSpark(subPos, cfg.AccentColor, 14, 0.18)
		end)
	end
end

local function renderWeaponShotVFX(
	cfg: WeaponConfigData,
	startPos: Vector3,
	hitPos: Vector3,
	isLocalShooter: boolean,
	skipGenericHitSpark: boolean?
)
	spawnMuzzleFlash(startPos, cfg.BoltColor)
	if isLocalShooter then
		playLocalWeaponFireSound(cfg)
	end

	local style = cfg.Style
	if cfg.Id == "PlasmaDiscThrower" or style == "PlasmaDiscCleave" or style == "DiscCleave" then
		spawnPlasmaDiscThrowerVFX(startPos, hitPos, cfg, skipGenericHitSpark)
	elseif cfg.Id == "ThermalBeamLance" or style == "ThermalMeltLance" or style == "ThermalLance" then
		spawnThermalBeamLanceVFX(startPos, hitPos, cfg, skipGenericHitSpark)
	elseif cfg.Id == "OrbitalStrikeDesignator" or style == "OrbitalStrikeBeam" or style == "OrbitalBeam" then
		spawnOrbitalStrikeBeamVFX(startPos, hitPos, cfg)
	elseif cfg.Id == "ClusterMortarLauncher" or style == "ClusterMortarSalvo" or style == "ClusterMortar" then
		spawnClusterMortarSalvoVFX(startPos, hitPos, cfg, skipGenericHitSpark)
	elseif cfg.Id == "EMPStunCarbine" or style == "EMPStunPulse" then
		spawnSinglePlasmaBolt(startPos, hitPos, cfg.BoltColor, 0.34, skipGenericHitSpark)
		spawnChainLightningVFX(startPos, hitPos, cfg, true)
		spawnExpandingShockRing(hitPos, Vector3.yAxis, cfg.BoltColor, 11.0, 0.20)
	elseif cfg.Id == "AcidBioRifle" or style == "AcidCorrosiveGlob" then
		spawnSinglePlasmaBolt(startPos, hitPos, cfg.BoltColor, 0.44, skipGenericHitSpark)
		spawnExpandingShockRing(hitPos + Vector3.new(0, 0.12, 0), Vector3.yAxis, Color3.fromRGB(142, 255, 54), 9.5, 0.24)
		if not skipGenericHitSpark then
			spawnImpactPointSpark(hitPos, Color3.fromRGB(170, 255, 76), 12, 0.18)
		end
	elseif style == "Spread" then
		local span = hitPos - startPos
		local dist = math.max(4, span.Magnitude)
		local dir = span.Unit
		local refUp = if math.abs(dir.Y) > 0.92 then Vector3.xAxis else Vector3.yAxis
		local right = dir:Cross(refUp).Unit
		local up = right:Cross(dir).Unit
		local pelletCount = math.clamp(cfg.Pellets, 3, 6)
		local coneRadius = dist * 0.065

		spawnSinglePlasmaBolt(startPos, hitPos, cfg.BoltColor, 0.34, skipGenericHitSpark)
		for i = 2, pelletCount do
			local angle = ((i - 2) / math.max(1, pelletCount - 1)) * math.pi * 2 + 0.35
			local offset = (right * math.cos(angle) + up * math.sin(angle)) * coneRadius
			spawnSinglePlasmaBolt(startPos, hitPos + offset, cfg.BoltColor, 0.28, skipGenericHitSpark)
		end
	elseif style == "Bolt" or style == "RapidBolt" then
		spawnSinglePlasmaBolt(startPos, hitPos, cfg.BoltColor, if style == "RapidBolt" then 0.32 else 0.38, skipGenericHitSpark)
	elseif style == "CryoBeam" or style == "RapidBeam" or style == "RailBeam" or style == "OmegaBeam" then
		spawnInstantLaserBeam(startPos, hitPos, cfg.BoltColor, style, skipGenericHitSpark)
		if style == "OmegaBeam" and cfg.ChainCount > 0 then
			spawnChainLightningVFX(startPos, hitPos, cfg, skipGenericHitSpark)
		end
	elseif style == "PlasmaSplash" or style == "NovaBlast" then
		spawnPlasmaBlastSphere(startPos, hitPos, cfg, skipGenericHitSpark)
	elseif style == "ChainLightning" then
		spawnChainLightningVFX(startPos, hitPos, cfg, skipGenericHitSpark)
	else
		spawnSinglePlasmaBolt(startPos, hitPos, cfg.BoltColor, 0.36, skipGenericHitSpark)
	end
end

local function spawnTacticalHitFeedbackTag(
	hitPos: Vector3,
	tagText: string,
	textColor: Color3,
	strokeColor: Color3,
	isCritCallout: boolean
)
	if localPlayer:GetAttribute("InCommandLobby") == true then
		return
	end
	if frameBudget.weaponVfxCount > getActiveWeaponVfxCap() + 28 then
		return
	end
	local now = os.clock()
	if isCritCallout then
		if (now - lastCritCalloutAt) < 0.075 then
			return
		end
		lastCritCalloutAt = now
	else
		if (now - lastArmorCalloutAt) < 0.14 then
			return
		end
		lastArmorCalloutAt = now
	end

	local host = Instance.new("Part")
	host.Name = if isCritCallout then "WeakpointCritCalloutHost" else "ArmorRicochetCalloutHost"
	host.Size = Vector3.new(0.2, 0.2, 0.2)
	host.Position = hitPos + Vector3.new((math.random() - 0.5) * 0.9, if isCritCallout then 1.85 else 1.45, (math.random() - 0.5) * 0.9)
	host.Transparency = 1
	host.Anchored = true
	host.CanCollide = false
	host.CanQuery = false
	host.CanTouch = false
	host.CastShadow = false
	host.Parent = weaponVfxFolder

	local bb = Instance.new("BillboardGui")
	bb.Name = "TacticalHitFeedbackBillboard"
	bb.AlwaysOnTop = false
	bb.MaxDistance = 140
	bb.LightInfluence = 0
	bb.Size = if isCritCallout then UDim2.fromOffset(118, 32) else UDim2.fromOffset(92, 26)
	bb.StudsOffset = Vector3.new(0, 0.45, 0)
	bb.Parent = host

	local lbl = Instance.new("TextLabel")
	lbl.Name = "HitCalloutLabel"
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = tagText
	lbl.TextColor3 = textColor
	lbl.TextSize = if isCritCallout then 20 else 16
	lbl.TextStrokeColor3 = strokeColor
	lbl.TextStrokeTransparency = 0.12
	lbl.Parent = bb

	local dur = if isCritCallout then 0.58 else 0.46
	TweenService:Create(bb, TweenInfo.new(dur, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		StudsOffset = Vector3.new(0, if isCritCallout then 3.65 else 2.65, 0),
	}):Play()

	task.delay(dur * 0.36, function()
		if lbl.Parent then
			TweenService:Create(lbl, TweenInfo.new(dur * 0.64, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				TextTransparency = 1,
				TextStrokeTransparency = 1,
			}):Play()
		end
	end)
	Debris:AddItem(host, dur + 0.05)

	local sfxScale = tonumber(localPlayer:GetAttribute("SFXVolume")) or 1.0
	if sfxScale > 0.001 then
		local hitSfx = Instance.new("Sound")
		local grp = SoundService:FindFirstChild("WODClientSFXGroup")
		if grp and grp:IsA("SoundGroup") then
			hitSfx.SoundGroup = grp
		end
		if isCritCallout then
			hitSfx.Name = "WeakpointCritPunchSFX"
			hitSfx.SoundId = "rbxasset://sounds/electronicpingshort.wav"
			hitSfx.Volume = 0.24 * sfxScale
			hitSfx.PlaybackSpeed = 1.74
		else
			hitSfx.Name = "ArmorRicochetSteelSFX"
			hitSfx.SoundId = "rbxasset://sounds/metal.ogg"
			hitSfx.Volume = 0.22 * sfxScale
			hitSfx.PlaybackSpeed = 1.48
		end
		hitSfx.Parent = SoundService
		hitSfx:Play()
		Debris:AddItem(hitSfx, 0.45)
	end
end

-- Clean Floating Damage Numbers (Visual, 0 Clutter: AlwaysOnTop = false, MaxDistance = 140, 0.55s upward float & fade)
local function spawnFloatingDamageNumber(hitPos: Vector3, damageAmount: number, boltColor: Color3)
	local rounded = math.floor(damageAmount + 0.5)
	if rounded <= 0 then
		return
	end
	if frameBudget.weaponVfxCount > getActiveWeaponVfxCap() + 30 then
		return
	end

	local jitter = Vector3.new((math.random() - 0.5) * 1.3, 1.1 + math.random() * 0.5, (math.random() - 0.5) * 1.3)
	local host = Instance.new("Part")
	host.Name = "WeaponDamageNumberHost"
	host.Size = Vector3.new(0.2, 0.2, 0.2)
	host.Position = hitPos + jitter
	host.Transparency = 1
	host.Anchored = true
	host.CanCollide = false
	host.CanQuery = false
	host.CanTouch = false
	host.CastShadow = false
	host.Parent = weaponVfxFolder

	local bb = Instance.new("BillboardGui")
	bb.Name = "WeaponDamageBillboard"
	bb.AlwaysOnTop = false
	bb.MaxDistance = 140
	bb.LightInfluence = 0
	bb.Size = UDim2.fromOffset(82, 30)
	bb.StudsOffset = Vector3.new(0, 0.35, 0)
	bb.Parent = host

	local lbl = Instance.new("TextLabel")
	lbl.Name = "DamageValue"
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = "-" .. tostring(rounded)
	lbl.TextColor3 = boltColor
	lbl.TextSize = 19
	lbl.TextStrokeColor3 = Color3.fromRGB(10, 14, 24)
	lbl.TextStrokeTransparency = 0.18
	lbl.Parent = bb

	TweenService:Create(bb, TweenInfo.new(0.55, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		StudsOffset = Vector3.new(0, 3.25, 0),
	}):Play()

	task.delay(0.20, function()
		if lbl.Parent then
			TweenService:Create(lbl, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				TextTransparency = 1,
				TextStrokeTransparency = 1,
			}):Play()
		end
	end)

	Debris:AddItem(host, 0.60)
end

--------------------------------------------------------------------------------
-- Smart Aim-Assist (Ages 4-10), Muzzle Discovery & DefenderRoofTurret Tracking
--------------------------------------------------------------------------------
local function resolveAliveAlienModelAndCenter(taggedInst: Instance): (Model?, BasePart?)
	local alienModel: Model? = nil
	if taggedInst:IsA("Model") then
		alienModel = taggedInst
	elseif taggedInst:IsA("BasePart") and taggedInst.Parent and taggedInst.Parent:IsA("Model") and taggedInst.Parent ~= Workspace then
		alienModel = taggedInst.Parent
	end
	if not alienModel or not alienModel.Parent then
		return nil, nil
	end
	if
		alienModel:GetAttribute("IsDead") == true
		or alienModel:GetAttribute("Dead") == true
		or alienModel:GetAttribute("Destroyed") == true
	then
		return nil, nil
	end
	local hpAttr = alienModel:GetAttribute("AlienHP") or alienModel:GetAttribute("HP") or alienModel:GetAttribute("Health")
	if type(hpAttr) == "number" and hpAttr <= 0 then
		return nil, nil
	end
	local hum = alienModel:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health <= 0 then
		return nil, nil
	end
	local centerPart = (alienModel:FindFirstChild("HumanoidRootPart") :: BasePart?)
		or alienModel.PrimaryPart
		or (alienModel:FindFirstChild("UpperTorso") :: BasePart?)
		or (alienModel:FindFirstChild("Torso") :: BasePart?)
		or alienModel:FindFirstChildWhichIsA("BasePart", true)
	if not centerPart then
		return nil, nil
	end
	return alienModel, centerPart
end

local function findAncestorAlienModel(hitInst: Instance): Model?
	local curr: Instance? = hitInst
	while curr and curr ~= Workspace do
		if CollectionService:HasTag(curr, "AlienMonster") or curr:GetAttribute("IsAlienMonster") == true then
			local m, _ = resolveAliveAlienModelAndCenter(curr)
			if m then
				return m
			end
		end
		curr = curr.Parent
	end
	return nil
end

--------------------------------------------------------------------------------
-- WAVE 13: FRAME-0 ALIEN/UFO RECOIL PREDICTION & DIRECTIONAL HIT PHYSICS VFX
--------------------------------------------------------------------------------
local function isScoutSaucerAlien(alienModel: Model, hitPart: BasePart?): boolean
	local archetype = tostring(alienModel:GetAttribute("AlienArchetype") or "")
	if archetype == "ScoutSaucer" then
		return true
	end
	if hitPart and (hitPart.Name == "UFOScoutSaucerMesh" or hitPart.Name == "FallbackSaucerHull" or hitPart.Name == "SaucerRoot") then
		return true
	end
	if string.find(alienModel.Name, "ScoutSaucer", 1, true) ~= nil then
		return true
	end
	return alienModel:FindFirstChild("UFOScoutSaucerMesh", true) ~= nil
end

local function isHeavyArmoredAlien(alienModel: Model): boolean
	local archetype = tostring(alienModel:GetAttribute("AlienArchetype") or "")
	return archetype == "GoliathBrute"
		or archetype == "OverlordTitanBoss"
		or archetype == "CyberMechBehemoth"
		or alienModel:GetAttribute("IsMissionBoss") == true
		or alienModel:GetAttribute("IsBoss") == true
end

local function isHeavyWeaponCaliber(cfg: WeaponConfigData?): boolean
	if not cfg then
		return false
	end
	local id = cfg.Id
	local st = cfg.Style
	return id == "ScatterShotgun"
		or id == "CryoFreezeCannon"
		or id == "HeavyPlasmaCannon"
		or id == "PlasmaDiscThrower"
		or id == "RocketPodLauncher"
		or id == "ClusterMortarLauncher"
		or id == "QuantumRailgun"
		or id == "ThermalBeamLance"
		or id == "SniperGaussRifle"
		or id == "NovaLauncher"
		or id == "VoidSingularityRifle"
		or id == "SolarAnnihilator"
		or id == "OmegaDisruptor"
		or id == "OrbitalStrikeDesignator"
		or st == "Spread"
		or st == "PlasmaSplash"
		or st == "PlasmaDiscCleave"
		or st == "ClusterMortarSalvo"
		or st == "ThermalMeltLance"
		or st == "OrbitalStrikeBeam"
		or st == "RailBeam"
		or st == "NovaBlast"
		or st == "OmegaBeam"
end

local function computeWeaponRecoilImpulseMag(cfg: WeaponConfigData, isWeakpointCrit: boolean): number
	local id = cfg.Id
	local mag = 18.0
	if id == "StarterBlaster" or id == "PulseRifle" then
		mag = 17.0
	elseif id == "EMPStunCarbine" or id == "AcidBioRifle" then
		mag = 22.0
	elseif id == "LaserMinigun" then
		mag = 14.0
	elseif id == "CryoBeam" then
		mag = 19.0
	elseif id == "TeslaCaster" then
		mag = 26.0
	elseif id == "PlasmaDiscThrower" then
		mag = 36.0
	elseif id == "ScatterShotgun" then
		mag = 35.0
	elseif id == "HeavyPlasmaCannon" or id == "ClusterMortarLauncher" then
		mag = 41.0
	elseif id == "QuantumRailgun" or id == "ThermalBeamLance" then
		mag = 47.0
	elseif id == "NovaLauncher" or id == "OmegaDisruptor" or id == "OrbitalStrikeDesignator" then
		mag = 52.0
	elseif isHeavyWeaponCaliber(cfg) then
		mag = 38.0
	end
	if isWeakpointCrit then
		mag *= 1.25
	end
	return mag
end

local function applyFrame0AlienRecoilPrediction(hitAlienModel: Model, rawShotDir: Vector3, impulseMag: number)
	local unitDir = if rawShotDir.Magnitude > 0.001 then rawShotDir.Unit else Vector3.new(0, 0, -1)
	hitAlienModel:SetAttribute("LastHitImpulse", unitDir * impulseMag)
	hitAlienModel:SetAttribute("LastHitClock", Workspace:GetServerTimeNow())
end

local function computeCurvedAlienSurfaceNormal(
	alienModel: Model,
	hitPos: Vector3,
	rawHitNormal: Vector3,
	shotDir: Vector3,
	isSaucer: boolean,
	hitPart: BasePart?
): Vector3
	local n = if rawHitNormal.Magnitude > 0.001 then rawHitNormal.Unit else -shotDir
	local _, centerPart = resolveAliveAlienModelAndCenter(alienModel)
	if isSaucer and centerPart then
		local rel = hitPos - centerPart.Position
		local ellip = Vector3.new(rel.X / 3.7, (rel.Y + 0.32) / 1.85, rel.Z / 3.7)
		if ellip.Magnitude > 0.05 then
			local curved = ellip.Unit
			if hitPart == nil or hitPart.Transparency >= 0.90 then
				n = curved
			else
				local blended = n * 0.55 + curved * 0.45
				if blended.Magnitude > 0.01 then
					n = blended.Unit
				end
			end
		end
	elseif centerPart and (hitPart == nil or hitPart.Transparency >= 0.90) then
		local radial = hitPos - centerPart.Position
		if radial.Magnitude > 0.15 then
			local blended = radial.Unit * 0.65 - shotDir * 0.35
			if blended.Magnitude > 0.01 then
				n = blended.Unit
			end
		end
	end
	if n:Dot(shotDir) > 0.05 then
		n = -n
	end
	return if n.Magnitude > 0.001 then n.Unit else -shotDir
end

local function isPartWeakpointHit(hitPart: BasePart?): boolean
	if not hitPart then
		return false
	end
	local nm = hitPart.Name
	if
		nm == "AlienChestReactorCore"
		or nm == "Head"
		or nm == "AlienHeadCrown"
		or nm == "AlienFallbackCrestHead"
		or hitPart:GetAttribute("IsWeakpoint") == true
	then
		return true
	end
	return string.find(nm, "ReactorCore", 1, true) ~= nil or string.find(nm, "Weakpoint", 1, true) ~= nil
end

local function resolveCachedAlienWeakpoint(alienModel: Model): BasePart?
	local cached = rigCache.alienWeakpointByModel[alienModel]
	if typeof(cached) == "Instance" then
		local bp = cached :: BasePart
		if bp.Parent and bp:IsDescendantOf(alienModel) then
			return bp
		end
	elseif cached == false then
		return nil
	end
	local reactorInst = alienModel:FindFirstChild("AlienChestReactorCore", true)
	if reactorInst and reactorInst:IsA("BasePart") then
		rigCache.alienWeakpointByModel[alienModel] = reactorInst
		return reactorInst
	end
	local headInst = (alienModel:FindFirstChild("Head") or alienModel:FindFirstChild("AlienFallbackCrestHead")) :: BasePart?
	if headInst and headInst:IsA("BasePart") then
		rigCache.alienWeakpointByModel[alienModel] = headInst
		return headInst
	end
	rigCache.alienWeakpointByModel[alienModel] = false
	return nil
end

local function checkWeakpointCritOnAlien(
	alienModel: Model,
	rayOrigin: Vector3,
	rayDir: Vector3,
	hitPart: BasePart?
): boolean
	if isPartWeakpointHit(hitPart) then
		return true
	end
	if rayDir.Magnitude < 0.001 then
		return false
	end
	local unitRay = rayDir.Unit

	local wpPart = resolveCachedAlienWeakpoint(alienModel)
	if wpPart then
		local toWp = wpPart.Position - rayOrigin
		if toWp.Magnitude > 0.1 and unitRay:Dot(toWp.Unit) >= WEAKPOINT_CRIT_COS then
			return true
		end
	end

	local headInst = (alienModel:FindFirstChild("Head") or alienModel:FindFirstChild("AlienFallbackCrestHead")) :: BasePart?
	if headInst and headInst ~= wpPart and headInst:IsA("BasePart") then
		local toHead = headInst.Position - rayOrigin
		if toHead.Magnitude > 0.1 and unitRay:Dot(toHead.Unit) >= WEAKPOINT_CRIT_COS then
			return true
		end
	end

	local _, centerPart = resolveAliveAlienModelAndCenter(alienModel)
	if centerPart then
		local toCenter = centerPart.Position - rayOrigin
		if toCenter.Magnitude > 0.1 and unitRay:Dot(toCenter.Unit) >= WEAKPOINT_CRIT_COS then
			return true
		end
	end
	return false
end

local function spawnDirectionalAlienHitPhysicsFX(
	alienModel: Model,
	hitPos: Vector3,
	rawHitNormal: Vector3,
	rawShotDir: Vector3,
	isWeakpointCrit: boolean,
	weaponCfg: WeaponConfigData?,
	isVehicleRam: boolean,
	hitPart: BasePart?
)
	if frameBudget.weaponVfxCount > getActiveWeaponVfxCap() then
		return
	end

	local shotDir = if rawShotDir.Magnitude > 0.001 then rawShotDir.Unit else Vector3.new(0, 0, -1)
	local isSaucer = isScoutSaucerAlien(alienModel, hitPart)
	local hitNormal = computeCurvedAlienSurfaceNormal(alienModel, hitPos, rawHitNormal, shotDir, isSaucer, hitPart)

	-- Exact specular reflection vector along curved saucer hull / carapace
	local reflectRaw = shotDir - 2 * shotDir:Dot(hitNormal) * hitNormal
	local reflectDir = if reflectRaw.Magnitude > 0.001 then reflectRaw.Unit else hitNormal
	local heavyHit = isVehicleRam or isHeavyWeaponCaliber(weaponCfg)

	local host = Instance.new("Part")
	host.Size = Vector3.new(0.24, 0.24, 0.24)
	host.Transparency = 1
	host.Anchored = true
	host.CanCollide = false
	host.CanQuery = false
	host.CanTouch = false
	host.CastShadow = false

	if isSaucer then
		-- 1) UFO_ScoutSaucer: White-hot tangential metallic ricochet sparks along reflection vector,
		--    crackling cyan plasma shield arcs, and dark thruster smoke puff when HP < 50%!
		host.Name = "UFOHullRicochetFX"
		host.CFrame = CFrame.lookAt(hitPos, hitPos + reflectDir)
		host.Parent = weaponVfxFolder

		local sparkPE = Instance.new("ParticleEmitter")
		sparkPE.Name = "MetallicRicochetSparks"
		sparkPE.EmissionDirection = Enum.NormalId.Front
		sparkPE.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 245)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 218, 115)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 110, 28)),
		})
		sparkPE.LightEmission = 1.0
		sparkPE.LightInfluence = 0
		sparkPE.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.34),
			NumberSequenceKeypoint.new(0.55, 0.20),
			NumberSequenceKeypoint.new(1, 0.0),
		})
		sparkPE.Squash = NumberSequence.new(0.85)
		sparkPE.Lifetime = NumberRange.new(0.20, 0.44)
		sparkPE.Speed = NumberRange.new(28, 54)
		sparkPE.SpreadAngle = Vector2.new(22, 22)
		sparkPE.Acceleration = Vector3.new(0, -68, 0)
		sparkPE.Rate = 0
		sparkPE.Parent = host
		sparkPE:Emit(scaleCosmeticCount(if heavyHit then 24 else 16, 6))

		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(130, 245, 255)
		pl.Brightness = 3.0
		pl.Range = 10
		pl.Shadows = false
		pl.Parent = host
		TweenService:Create(pl, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Brightness = 0,
		}):Play()

		-- Tangential ricochet tracer streaks & crackling cyan plasma shield arcs across curved hull
		local refAxis = if math.abs(hitNormal.Y) > 0.90 then Vector3.xAxis else Vector3.yAxis
		local tangentA = hitNormal:Cross(refAxis).Unit
		local tangentB = hitNormal:Cross(tangentA).Unit
		if frameBudget.cosmeticScale >= 0.40 and frameBudget.weaponVfxCount < getActiveWeaponVfxCap() - 6 then
			local streakEnd = hitPos + reflectDir * (3.6 + math.random() * 2.2) + tangentA * ((math.random() - 0.5) * 1.1)
			local streak = makeNeonCylinder("UFORicochetStreak", hitPos, streakEnd, 0.14, Color3.fromRGB(255, 244, 185), 0.06)
			TweenService:Create(streak, TweenInfo.new(0.11, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = Vector3.new(streak.Size.X, 0.02, 0.02),
				Transparency = 1,
			}):Play()
			Debris:AddItem(streak, 0.13)

			local arcSpanA = hitPos + (tangentA * ((math.random() - 0.5) * 3.4) + tangentB * 1.85) + hitNormal * 0.22
			local arcSpanB = hitPos + (-tangentA * 1.9 + tangentB * ((math.random() - 0.5) * 3.2)) + hitNormal * 0.22
			spawnJaggedLightningArc(hitPos + hitNormal * 0.12, arcSpanA, Color3.fromRGB(75, 245, 255), 0.15)
			spawnJaggedLightningArc(hitPos + hitNormal * 0.12, arcSpanB, Color3.fromRGB(165, 252, 255), 0.11)
			spawnExpandingShockRing(hitPos + hitNormal * 0.10, hitNormal, Color3.fromRGB(80, 240, 255), 3.8, 0.14)
		end

		-- Brief dark thruster smoke puff when UFO HP < 50%
		local curHP = tonumber(alienModel:GetAttribute("AlienHP") or alienModel:GetAttribute("HP") or alienModel:GetAttribute("Health"))
		local maxHP = tonumber(alienModel:GetAttribute("AlienMaxHP") or alienModel:GetAttribute("MaxHealth"))
		if curHP and maxHP and maxHP > 0 and (curHP / maxHP) < 0.50 then
			local smokePE = Instance.new("ParticleEmitter")
			smokePE.Name = "UFODamagedThrusterSmoke"
			smokePE.EmissionDirection = Enum.NormalId.Top
			smokePE.Color = ColorSequence.new(Color3.fromRGB(42, 46, 54), Color3.fromRGB(16, 18, 22))
			smokePE.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.26),
				NumberSequenceKeypoint.new(0.65, 0.58),
				NumberSequenceKeypoint.new(1, 1.0),
			})
			smokePE.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.85),
				NumberSequenceKeypoint.new(1, 2.50),
			})
			smokePE.Lifetime = NumberRange.new(0.32, 0.58)
			smokePE.Speed = NumberRange.new(5, 12)
			smokePE.SpreadAngle = Vector2.new(52, 52)
			smokePE.Acceleration = Vector3.new(0, 11, 0)
			smokePE.Rate = 0
			smokePE.Parent = host
			smokePE:Emit(7)
		end
	else
		-- 2) Organic Biomechanical Aliens (SkitterGrunt, BioSpider, AcidSpitter, GoliathBrute, OverlordTitanBoss):
		--    Pressurized bioluminescent toxic-green / void-violet alien ichor droplets under gravity
		--    + 2-3 tiny spinning chitin carapace shell chips (CollisionGroup = "Debris", CanCollide = true for 0.55s)!
		local archetype = tostring(alienModel:GetAttribute("AlienArchetype") or "")
		local isVoid = isHeavyArmoredAlien(alienModel)
		local ichorBright: Color3
		local ichorDeep: Color3
		local carapaceColor: Color3
		if isVoid then
			ichorBright = Color3.fromRGB(205, 92, 255)
			ichorDeep = Color3.fromRGB(122, 32, 208)
			carapaceColor = Color3.fromRGB(46, 28, 66)
		elseif archetype == "AcidSpitter" then
			ichorBright = Color3.fromRGB(168, 255, 62)
			ichorDeep = Color3.fromRGB(64, 205, 52)
			carapaceColor = Color3.fromRGB(34, 52, 32)
		else
			ichorBright = Color3.fromRGB(92, 255, 108)
			ichorDeep = Color3.fromRGB(30, 196, 78)
			carapaceColor = Color3.fromRGB(28, 46, 36)
		end

		local sprayVec = hitNormal * 0.58 + reflectDir * 0.42 + Vector3.new(0, 0.28, 0)
		local sprayDir = if sprayVec.Magnitude > 0.01 then sprayVec.Unit else Vector3.yAxis

		host.Name = "AlienBioIchorFX"
		host.CFrame = CFrame.lookAt(hitPos, hitPos + sprayDir)
		host.Parent = weaponVfxFolder

		local ichorPE = Instance.new("ParticleEmitter")
		ichorPE.Name = "BioIchorDroplets"
		ichorPE.EmissionDirection = Enum.NormalId.Front
		ichorPE.Color = ColorSequence.new(ichorBright, ichorDeep)
		ichorPE.LightEmission = 0.84
		ichorPE.LightInfluence = 0.15
		ichorPE.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.04),
			NumberSequenceKeypoint.new(0.75, 0.22),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		ichorPE.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.36),
			NumberSequenceKeypoint.new(0.55, 0.24),
			NumberSequenceKeypoint.new(1, 0.05),
		})
		ichorPE.Squash = NumberSequence.new(0.45)
		ichorPE.Lifetime = NumberRange.new(0.28, 0.54)
		ichorPE.Speed = NumberRange.new(18, 36)
		ichorPE.SpreadAngle = Vector2.new(34, 34)
		ichorPE.Acceleration = Vector3.new(0, -68, 0)
		ichorPE.Rate = 0
		ichorPE.Parent = host
		ichorPE:Emit(scaleCosmeticCount(if heavyHit then 20 else 14, 5))

		local bioFlash = Instance.new("PointLight")
		bioFlash.Color = ichorBright
		bioFlash.Brightness = 2.5
		bioFlash.Range = 8.5
		bioFlash.Shadows = false
		bioFlash.Parent = host
		TweenService:Create(bioFlash, TweenInfo.new(0.13, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Brightness = 0,
		}):Play()

		local now = os.clock()
		local debrisCount = frameBudget.debrisCount
		local debrisCap = getActiveDebrisCap()
		local isArmoredTarget = isVoid
			or alienModel:GetAttribute("IsArmored") == true
			or (tonumber(alienModel:GetAttribute("ArmorRating")) or 0) > 0

		if debrisCount < debrisCap + 10 and (debrisCount < debrisCap * 0.65 or isVehicleRam or isWeakpointCrit or isArmoredTarget or (now - lastChitinChipSpawnAt) >= 0.055) then
			lastChitinChipSpawnAt = now
			local chipCount = scaleCosmeticCount(if (isWeakpointCrit or isArmoredTarget or heavyHit) then 4 else 2, 1)
			for chipIdx = 1, chipCount do
				local chip = Instance.new("Part")
				local isEnergizedSparkShard = (isWeakpointCrit or isArmoredTarget) and (chipIdx % 2 == 0)
				chip.Name = if isWeakpointCrit
					then "WeakpointCritSparkShard"
					elseif isArmoredTarget then "ArmorShatterSparkShard"
					else "AlienChitinChip"
				chip.Size = if isEnergizedSparkShard
					then Vector3.new(0.10 + math.random() * 0.08, 0.08 + math.random() * 0.06, 0.42 + math.random() * 0.26)
					else Vector3.new(0.24 + math.random() * 0.18, 0.10 + math.random() * 0.08, 0.30 + math.random() * 0.22)
				if isWeakpointCrit then
					chip.Color = if isEnergizedSparkShard
						then Color3.fromRGB(255, 224, 72)
						else Color3.fromRGB(85, 245, 255)
					chip.Material = if isEnergizedSparkShard then Enum.Material.Neon else Enum.Material.Metal
				elseif isArmoredTarget then
					chip.Color = if isEnergizedSparkShard
						then Color3.fromRGB(206, 138, 255)
						else Color3.fromRGB(82, 62, 118)
					chip.Material = if isEnergizedSparkShard then Enum.Material.Neon else Enum.Material.Metal
				else
					chip.Color = carapaceColor
					chip.Material = Enum.Material.Slate
				end
				chip.Reflectance = if chip.Material == Enum.Material.Metal then 0.32 else 0.12
				chip.Anchored = false
				chip.CanCollide = false
				chip.CanQuery = false
				chip.CanTouch = false
				chip.CastShadow = false
				local spawnJitter = Vector3.new((math.random() - 0.5) * 0.42, 0.14, (math.random() - 0.5) * 0.42)
				local launchDir = (sprayDir + Vector3.new((math.random() - 0.5) * 0.65, 0.25 + math.random() * 0.45, (math.random() - 0.5) * 0.65)).Unit
				chip.CFrame = CFrame.lookAt(
					hitPos + hitNormal * 0.30 + spawnJitter,
					hitPos + hitNormal * 0.30 + spawnJitter + launchDir
				)
				chip.Parent = debrisFolder

				chip.AssemblyLinearVelocity = launchDir * (20 + math.random() * 18)
				chip.AssemblyAngularVelocity = Vector3.new(
					(math.random() - 0.5) * 42,
					(math.random() - 0.5) * 42,
					(math.random() - 0.5) * 42
				)
				TweenService:Create(chip, TweenInfo.new(0.42, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
					Transparency = 1,
					Size = chip.Size * 0.35,
				}):Play()
				Debris:AddItem(chip, 0.45)
			end
		end

		-- Armored Goliath / Boss Armor-Ricochet Feedback: Crisp steel shock ring + metallic steel spark burst!
		if isArmoredTarget and not isWeakpointCrit then
			local armorRingColor = Color3.fromRGB(196, 212, 232)
			spawnExpandingShockRing(hitPos + hitNormal * 0.12, hitNormal, armorRingColor, if heavyHit then 5.8 else 4.4, 0.16)

			local armorSparkPE = Instance.new("ParticleEmitter")
			armorSparkPE.Name = "ArmorShatterMetallicSparks"
			armorSparkPE.EmissionDirection = Enum.NormalId.Front
			armorSparkPE.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 250, 224)),
				ColorSequenceKeypoint.new(0.45, Color3.fromRGB(204, 220, 240)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 168, 72)),
			})
			armorSparkPE.LightEmission = 1.0
			armorSparkPE.LightInfluence = 0
			armorSparkPE.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.38),
				NumberSequenceKeypoint.new(0.55, 0.20),
				NumberSequenceKeypoint.new(1, 0.0),
			})
			armorSparkPE.Squash = NumberSequence.new(0.8)
			armorSparkPE.Lifetime = NumberRange.new(0.18, 0.36)
			armorSparkPE.Speed = NumberRange.new(24, 46)
			armorSparkPE.SpreadAngle = Vector2.new(64, 64)
			armorSparkPE.Acceleration = Vector3.new(0, -68, 0)
			armorSparkPE.Rate = 0
			armorSparkPE.Parent = host
			armorSparkPE:Emit(if heavyHit then 18 else 12)
		end
	end

	-- 3) Chest Reactor / Head Weakpoint Crit: Extra bright golden-cyan Weakpoint Core Rupture spark ring + directional crit shards!
	if isWeakpointCrit then
		spawnExpandingShockRing(hitPos + hitNormal * 0.12, hitNormal, Color3.fromRGB(75, 248, 255), 6.8, 0.19)
		spawnExpandingShockRing(hitPos + hitNormal * 0.16, hitNormal, Color3.fromRGB(255, 222, 65), 4.5, 0.15)

		if isSaucer and frameBudget.debrisCount < getActiveDebrisCap() + 10 then
			for _sIdx = 1, scaleCosmeticCount(3, 1) do
				local critShard = Instance.new("Part")
				critShard.Name = "SaucerWeakpointSparkShard"
				critShard.Size = Vector3.new(0.10, 0.08, 0.44)
				critShard.Color = Color3.fromRGB(255, 224, 72)
				critShard.Material = Enum.Material.Neon
				critShard.Anchored = false
				critShard.CanCollide = false
				critShard.CanQuery = false
				critShard.CanTouch = false
				critShard.CastShadow = false
				local dirOut = (reflectDir + Vector3.new((math.random() - 0.5) * 0.7, 0.35, (math.random() - 0.5) * 0.7)).Unit
				critShard.CFrame = CFrame.lookAt(hitPos + hitNormal * 0.25, hitPos + hitNormal * 0.25 + dirOut)
				critShard.Parent = debrisFolder
				critShard.AssemblyLinearVelocity = dirOut * (24 + math.random() * 16)
				TweenService:Create(critShard, TweenInfo.new(0.36, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
					Transparency = 1,
					Size = Vector3.new(0.04, 0.04, 0.14),
				}):Play()
				Debris:AddItem(critShard, 0.40)
			end
		end

		local critPE = Instance.new("ParticleEmitter")
		critPE.Name = "WeakpointCoreRuptureSparks"
		critPE.EmissionDirection = Enum.NormalId.Front
		critPE.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 242, 130)),
			ColorSequenceKeypoint.new(0.48, Color3.fromRGB(255, 205, 55)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(65, 245, 255)),
		})
		critPE.LightEmission = 1.0
		critPE.LightInfluence = 0
		critPE.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.42),
			NumberSequenceKeypoint.new(0.5, 0.24),
			NumberSequenceKeypoint.new(1, 0.0),
		})
		critPE.Squash = NumberSequence.new(0.75)
		critPE.Lifetime = NumberRange.new(0.20, 0.42)
		critPE.Speed = NumberRange.new(24, 46)
		critPE.SpreadAngle = Vector2.new(78, 78)
		critPE.Acceleration = Vector3.new(0, -68, 0)
		critPE.Rate = 0
		critPE.Parent = host
		critPE:Emit(15)
	end

	Debris:AddItem(host, 0.65)
end

predictBumperAlienHitFrame0 = function(
	hitPart: BasePart?,
	explicitAlien: Model?,
	myVehicle: Model,
	chassis: BasePart,
	travelDir: Vector3,
	effectiveSpeed: number,
	playerSmashTier: number
): (boolean, boolean)
	if hitPart and hitPart:IsDescendantOf(myVehicle) then
		return false, false
	end
	if hitPart and localPlayer.Character and hitPart:IsDescendantOf(localPlayer.Character) then
		return false, false
	end

	local alienModel = explicitAlien or (if hitPart then findAncestorAlienModel(hitPart) else nil)
	if not alienModel then
		return false, false
	end
	local aliveModel, centerPart = resolveAliveAlienModelAndCenter(alienModel)
	if not aliveModel or not centerPart then
		return true, false
	end

	local isHeavy = isHeavyArmoredAlien(aliveModel)
	local now = os.clock()
	local lastRamAt = locallyRammedAliens[aliveModel]
	if lastRamAt and (now - lastRamAt) < ALIEN_BUMPER_COOLDOWN then
		return true, isHeavy
	end
	locallyRammedAliens[aliveModel] = now

	local impactPos = if hitPart then hitPart.Position else centerPart.Position
	local toAlien = Vector3.new(centerPart.Position.X - chassis.Position.X, 0, centerPart.Position.Z - chassis.Position.Z)
	local toAlienUnit = if toAlien.Magnitude > 0.05 then toAlien.Unit else travelDir
	local ramDirRaw = travelDir * 0.62 + toAlienUnit * 0.38
	local ramDir = if ramDirRaw.Magnitude > 0.01 then ramDirRaw.Unit else travelDir
	local hitNormal = -ramDir

	local impulseMag = math.clamp(effectiveSpeed * 0.58 + playerSmashTier * 6.5, 24, 68)
	applyFrame0AlienRecoilPrediction(aliveModel, ramDir, impulseMag)
	spawnDirectionalAlienHitPhysicsFX(aliveModel, impactPos, hitNormal, ramDir, false, nil, true, hitPart)

	local archetype = tostring(aliveModel:GetAttribute("AlienArchetype") or "")
	predictedImpactBE:Fire({
		Kind = "AlienRam",
		AlienModel = aliveModel,
		AlienArchetype = archetype,
		IsHeavyArmor = isHeavy,
		Position = impactPos,
		ImpactDir = ramDir,
		Speed = effectiveSpeed,
		SmashTier = playerSmashTier,
		Trauma = if isHeavy then 0.40 else 0.22,
	})

	return true, isHeavy
end

scanNearbyCachedAliensForBumperRam = function(
	myVehicle: Model,
	chassis: BasePart,
	travelDir: Vector3,
	effectiveSpeed: number,
	playerSmashTier: number
): (boolean, boolean)
	if effectiveSpeed < 6.0 then
		return false, false
	end
	local halfX = chassis.Size.X * 0.5 + 2.4
	local frontReachZ = chassis.Size.Z * 0.5 + 4.2
	local rearReachZ = chassis.Size.Z * 0.35
	local hitAny = false
	local hitHeavy = false

	for idx = #cachedAlienTargets, 1, -1 do
		local tagged = cachedAlienTargets[idx]
		if tagged.Parent then
			local alienModel, centerPart = resolveAliveAlienModelAndCenter(tagged)
			if alienModel and centerPart then
				local localPos = chassis.CFrame:PointToObjectSpace(centerPart.Position)
				local maxY = if isHeavyArmoredAlien(alienModel) then 8.5 else 5.2
				if
					math.abs(localPos.X) <= halfX
					and localPos.Z >= -frontReachZ
					and localPos.Z <= rearReachZ
					and math.abs(localPos.Y) <= maxY
				then
					local didHit, wasHeavy = predictBumperAlienHitFrame0(
						centerPart,
						alienModel,
						myVehicle,
						chassis,
						travelDir,
						effectiveSpeed,
						playerSmashTier
					)
					if didHit then
						hitAny = true
						if wasHeavy then
							hitHeavy = true
						end
					end
				end
			end
		end
	end
	return hitAny, hitHeavy
end

-- Remote Squadmate Broadcast & Authoritative Hit Damage Popups
task.spawn(function()
	local fxRemote = getRemoteEvent("WeaponFXBroadcast")
	if not fxRemote then
		local remFolder = ReplicatedStorage:WaitForChild("Remotes", 15)
		local found = remFolder and remFolder:WaitForChild("WeaponFXBroadcast", 10)
		if found and found:IsA("RemoteEvent") then
			fxRemote = found
		end
	end
	if not fxRemote then
		return
	end

	fxRemote.OnClientEvent:Connect(function(
		shooterPlayer: any,
		weaponId: any,
		startPos: any,
		hitPos: any,
		hitAlien: any,
		damage: any
	)
		if localPlayer:GetAttribute("InCommandLobby") == true then
			return
		end
		if typeof(startPos) == "Vector3" then
			local inShip = (localPlayer:GetAttribute("InsideAlienSpaceship") == true)
			if inShip and startPos.Y < 380 then
				return
			elseif not inShip and startPos.Y >= 420 then
				return
			end
		end
		local cfg = resolveWeaponConfig(tostring(weaponId or "StarterBlaster"))
		local sPos = if typeof(startPos) == "Vector3" then startPos else Vector3.zero
		local hPos = if typeof(hitPos) == "Vector3" then hitPos else sPos
		local didHitAlien = (hitAlien == true) or (typeof(hitAlien) == "Instance")

		-- Render remote squadmates' shots + directional hit splatter & recoil; skip duplicate geometry when shooter == localPlayer
		if shooterPlayer ~= localPlayer and typeof(startPos) == "Vector3" and typeof(hitPos) == "Vector3" then
			local remoteAlien: Model? = nil
			if typeof(hitAlien) == "Instance" then
				remoteAlien = findAncestorAlienModel(hitAlien)
			elseif didHitAlien then
				local bestDist = 11.0
				for _, tagged in ipairs(cachedAlienTargets) do
					local m, c = resolveAliveAlienModelAndCenter(tagged)
					if m and c then
						local d = (c.Position - hPos).Magnitude
						if d < bestDist then
							bestDist = d
							remoteAlien = m
						end
					end
				end
			end

			renderWeaponShotVFX(cfg, sPos, hPos, false, remoteAlien ~= nil)
			if remoteAlien then
				local shotSpan = hPos - sPos
				local shotDir = if shotSpan.Magnitude > 0.01 then shotSpan.Unit else Vector3.new(0, 0, -1)
				local isCrit = checkWeakpointCritOnAlien(remoteAlien, sPos, shotDir, nil)
				applyFrame0AlienRecoilPrediction(remoteAlien, shotDir, computeWeaponRecoilImpulseMag(cfg, isCrit))
				spawnDirectionalAlienHitPhysicsFX(remoteAlien, hPos, -shotDir, shotDir, isCrit, cfg, false, nil)
			end
		end

		-- Show crisp floating "-36" / "-210" damage pop on confirmed Alien hit for both localPlayer and squadmates
		local dmgNum = tonumber(damage) or 0
		if didHitAlien and dmgNum > 0 and typeof(hitPos) == "Vector3" then
			spawnFloatingDamageNumber(hPos, dmgNum, cfg.BoltColor)
		end
	end)
end)

local function resolveLiveMothershipTarget(hitOrTagged: Instance): (Instance?, BasePart?, Vector3?)
	local cur: Instance? = hitOrTagged
	while cur and cur ~= Workspace do
		local nm = cur.Name
		if cur:IsA("BasePart") and (string.sub(nm, 1, 14) == "CellPowerCore_" or cur:GetAttribute("SpaceshipCellSlot") ~= nil) then
			if cur.Parent and cur.Transparency < 0.88 then
				return cur, cur, cur.Position
			end
			return nil, nil, nil
		elseif cur:IsA("Model") and string.sub(nm, 1, 21) == "SpaceshipSentryDrone_" then
			local root = cur.PrimaryPart or (cur:FindFirstChild("Vex_SecurityDrone") :: BasePart?) or cur:FindFirstChildWhichIsA("BasePart")
			if root and root.Parent and root.Transparency < 0.88 then
				local eye = cur:FindFirstChild("DroneOpticEye") :: BasePart?
				local aimPart = if eye and eye.Transparency < 0.88 then eye else root
				return cur, aimPart, aimPart.Position
			end
			return nil, nil, nil
		end
		cur = cur.Parent
	end
	return nil, nil, nil
end

local function shouldPierceWeaponRayObstacle(hitPart: BasePart): boolean
	if hitPart == Workspace.Terrain then
		return false
	end
	-- NEVER pierce Mothership CellPowerCore or SpaceshipSentryDrone targets (they have CanCollide = false, CanQuery = true!)
	local msTarget, _, _ = resolveLiveMothershipTarget(hitPart)
	if msTarget ~= nil then
		return false
	end
	-- Pierce Safe Shelter ForceField domes, non-collidable sensors/triggers, and translucent shields!
	if hitPart.CanCollide == false or hitPart.Material == Enum.Material.ForceField or hitPart.Transparency >= 0.55 then
		return true
	end
	local curr: Instance? = hitPart
	while curr and curr ~= Workspace do
		local nm = curr.Name
		if
			CollectionService:HasTag(curr, "SafeShelter")
			or string.find(nm, "Shelter", 1, true) ~= nil
			or string.find(nm, "Dome", 1, true) ~= nil
		then
			if hitPart.Material == Enum.Material.ForceField or hitPart.Material == Enum.Material.Glass or hitPart.Transparency > 0.15 then
				return true
			end
		end
		curr = curr.Parent
	end
	return false
end

local function castPiercingWeaponRay(origin: Vector3, direction: Vector3, maxDist: number): (Vector3?, Instance?)
	if direction.Magnitude < 0.001 or maxDist <= 0.5 then
		return nil, nil
	end
	local unitDir = direction.Unit
	local curOrigin = origin
	local remDist = maxDist

	for _ = 1, 5 do
		if remDist <= 0.25 then
			break
		end
		local hit = Workspace:Raycast(curOrigin, unitDir * remDist, weaponRayParams)
		if not hit then
			return nil, nil
		end
		local alienHit = findAncestorAlienModel(hit.Instance)
		if alienHit then
			local _, center = resolveAliveAlienModelAndCenter(alienHit)
			return (if hit.Instance:IsA("BasePart") and hit.Instance.Transparency < 0.90 then hit.Position elseif center then center.Position else hit.Position), alienHit
		end
		local msTarget, _, msPos = resolveLiveMothershipTarget(hit.Instance)
		if msTarget and msPos then
			return hit.Position, msTarget
		end
		if hit.Instance:IsA("BasePart") and shouldPierceWeaponRayObstacle(hit.Instance) then
			local step = math.max(0.22, hit.Distance + 0.22)
			curOrigin = curOrigin + unitDir * step
			remDist -= step
		else
			return hit.Position, nil
		end
	end

	return nil, nil
end

local function isDestructibleOrVehiclePart(hitPart: BasePart): boolean
	if not hitPart.Anchored or CollectionService:HasTag(hitPart, "Destructible") then
		return true
	end
	local anc: Instance? = hitPart.Parent
	while anc and anc ~= Workspace do
		if CollectionService:HasTag(anc, "Destructible") or CollectionService:HasTag(anc, "Vehicle") then
			return true
		end
		anc = anc.Parent
	end
	return false
end

local function hasClearShotToAlien(fromOrigin: Vector3, alienModel: Model, alienPos: Vector3): boolean
	local span = alienPos - fromOrigin
	local dist = span.Magnitude
	if dist < 1.5 then
		return true
	end
	local unitDir = span.Unit
	local curOrigin = fromOrigin
	local remDist = dist - 1.2

	for _ = 1, 5 do
		if remDist <= 0.25 then
			return true
		end
		local hit = Workspace:Raycast(curOrigin, unitDir * remDist, weaponRayParams)
		if not hit then
			return true
		end
		if hit.Instance:IsDescendantOf(alienModel) or findAncestorAlienModel(hit.Instance) ~= nil then
			return true
		end
		if hit.Instance:IsA("BasePart") and (shouldPierceWeaponRayObstacle(hit.Instance) or isDestructibleOrVehiclePart(hit.Instance)) then
			local step = math.max(0.25, hit.Distance + 0.25)
			curOrigin = curOrigin + unitDir * step
			remDist -= step
		else
			return false
		end
	end
	return true
end

local function resolveMuzzleWorldPos(muzzleInst: Instance?, fallbackContainer: Instance?): Vector3?
	if muzzleInst and muzzleInst.Parent then
		if muzzleInst:IsA("Attachment") then
			return muzzleInst.WorldPosition
		elseif muzzleInst:IsA("BasePart") then
			return muzzleInst.Position
		end
	end
	if fallbackContainer and fallbackContainer.Parent then
		if fallbackContainer:IsA("BasePart") then
			local halfLen = math.max(fallbackContainer.Size.X, fallbackContainer.Size.Z) * 0.5
			return (fallbackContainer.CFrame * CFrame.new(0, 0.1, -halfLen)).Position
		elseif fallbackContainer:IsA("Model") then
			local cf, sz = fallbackContainer:GetBoundingBox()
			return (cf * CFrame.new(0, 0.15, -(sz.Z * 0.5 + 0.25))).Position
		end
	end
	return nil
end

-- Event-driven DefenderRoofTurret lookup per vehicleModel (0 per-frame FindFirstChild(..., true) tree scans!)
local function resolveCachedVehicleTurret(vehicleModel: Model): Instance?
	if rigCache.boundVehicle ~= vehicleModel then
		clearBoundVehicleTurretWatcher()
		rigCache.boundVehicle = vehicleModel
		rigCache.turretLookupDirty = true
		table.insert(
			rigCache.vehicleConns,
			vehicleModel.DescendantAdded:Connect(function(desc: Instance)
				if desc.Name == "DefenderRoofTurret" or (rigCache.resolvedTurret and desc:IsDescendantOf(rigCache.resolvedTurret)) then
					rigCache.turretLookupDirty = true
					clearCachedTurretRig()
				end
			end)
		)
		table.insert(
			rigCache.vehicleConns,
			vehicleModel.DescendantRemoving:Connect(function(desc: Instance)
				if desc == rigCache.resolvedTurret or desc.Name == "DefenderRoofTurret" then
					rigCache.turretLookupDirty = true
					rigCache.resolvedTurret = nil
					clearCachedTurretRig()
				end
			end)
		)
	end
	if rigCache.turretLookupDirty then
		rigCache.turretLookupDirty = false
		rigCache.resolvedTurret = vehicleModel:FindFirstChild("DefenderRoofTurret", true)
	end
	local t = rigCache.resolvedTurret
	if t and not t:IsDescendantOf(vehicleModel) then
		rigCache.resolvedTurret = nil
		return nil
	end
	return rigCache.resolvedTurret
end

local function ensureTurretRigCached(turret: Instance, vehicleModel: Model, chassis: BasePart)
	if not turret:IsDescendantOf(Workspace) or not chassis:IsDescendantOf(Workspace) then
		clearCachedTurretRig()
		return
	end
	if cachedTurretInstance == turret and cachedTurretChassis == chassis then
		local weldsValid = true
		for _, entry in ipairs(cachedTurretWelds) do
			if not entry.weld.Parent or not entry.part.Parent then
				weldsValid = false
				break
			end
		end
		if weldsValid then
			return
		end
	end
	clearCachedTurretRig()
	cachedTurretInstance = turret
	cachedTurretChassis = chassis

	local turretParts: { BasePart } = {}
	local bestMuzzlePrio = 999
	local function inspectTurretNode(node: Instance)
		if node:IsA("BasePart") then
			table.insert(turretParts, node)
		end
		local prio = MUZZLE_NAME_PRIORITY[node.Name]
		if prio and prio < bestMuzzlePrio and (node:IsA("Attachment") or node:IsA("BasePart")) then
			bestMuzzlePrio = prio
			rigCache.turretMuzzle = node
		end
	end

	inspectTurretNode(turret)
	for _, desc in ipairs(turret:GetDescendants()) do
		inspectTurretNode(desc)
	end

	for _, p in ipairs(turretParts) do
		p.CanCollide = false
		p.CanQuery = false
		p.Massless = true
		p:SetAttribute("TurretControlled", true)
	end

	if turret:IsA("Model") then
		cachedTurretOrigLocalCF = chassis.CFrame:ToObjectSpace(turret:GetPivot())
		cachedTurretPivotLocal = cachedTurretOrigLocalCF.Position
	elseif turret:IsA("BasePart") then
		cachedTurretOrigLocalCF = chassis.CFrame:ToObjectSpace(turret.CFrame)
		cachedTurretPivotLocal = cachedTurretOrigLocalCF.Position
	end

	local turretPartSet: { [BasePart]: boolean } = {}
	for _, p in ipairs(turretParts) do
		turretPartSet[p] = true
	end

	for _, inst in ipairs(vehicleModel:GetDescendants()) do
		if (inst:IsA("Weld") or inst:IsA("Motor6D")) and inst.Part0 == chassis and inst.Part1 ~= nil then
			local p1 = inst.Part1 :: BasePart
			if turretPartSet[p1] then
				local lowerName = string.lower(p1.Name)
				local isStaticPedestal = string.find(lowerName, "pedestal", 1, true) ~= nil
					or string.find(lowerName, "mount", 1, true) ~= nil
				if not isStaticPedestal then
					local orig = p1:GetAttribute("TurretOrigC0")
					if typeof(orig) ~= "CFrame" then
						orig = inst.C0
						p1:SetAttribute("TurretOrigC0", orig)
					end
					table.insert(cachedTurretWelds, {
						weld = inst,
						part = p1,
						origC0 = orig :: CFrame,
					})
				end
			end
		end
	end

	if #cachedTurretWelds > 0 then
		cachedTurretPivotLocal = cachedTurretWelds[1].origC0.Position
	end
end

local function computeMuzzleOrigin(char: Model, hrp: BasePart, vehicleModel: Model?, chassis: BasePart?, aimDirFallback: Vector3): Vector3
	if vehicleModel and chassis then
		local turret = resolveCachedVehicleTurret(vehicleModel)
		if turret then
			ensureTurretRigCached(turret, vehicleModel, chassis)
			local turretMuzzle = resolveMuzzleWorldPos(rigCache.turretMuzzle, turret)
			if turretMuzzle then
				return turretMuzzle
			end
		end
		return (chassis.CFrame * CFrame.new(0, chassis.Size.Y * 0.5 + 2.5, -0.9)).Position
	end

	-- On foot in First-Person mode: spawn tracer directly from 3D FPS viewmodel's exact barrel muzzle tip!
	if fpsMuzzleWorldPos ~= nil and fpsViewmodelModel ~= nil and fpsViewmodelModel.Parent ~= nil then
		return fpsMuzzleWorldPos
	end

	-- On foot 3rd-person: O(1) read from event-cached EquippedDefenderWeapon muzzle (zero per-shot recursive search!)
	ensureCharacterWeaponPartsCached(char)
	local cachedMuzzlePos = resolveMuzzleWorldPos(rigCache.charWeaponMuzzle, rigCache.charWeaponPrimaryContainer)
	if cachedMuzzlePos then
		return cachedMuzzlePos
	end

	local rightHand = (char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm")) :: BasePart?
	if rightHand then
		local fwd = if aimDirFallback.Magnitude > 0.05 then aimDirFallback.Unit else hrp.CFrame.LookVector
		return rightHand.Position + Vector3.new(0, 0.22, 0) + fwd * 1.15
	end

	return (hrp.CFrame * CFrame.new(1.15, 1.1, -1.55)).Position
end

local function updateDefenderRoofTurretAim(vehicleModel: Model, chassis: BasePart, targetWorldPos: Vector3?, dt: number)
	local turret = resolveCachedVehicleTurret(vehicleModel)
	if not turret then
		clearCachedTurretRig()
		return
	end

	ensureTurretRigCached(turret, vehicleModel, chassis)
	if not cachedTurretInstance then
		return
	end

	local desiredYaw = 0
	local desiredPitch = 0
	if targetWorldPos then
		local localTarget = chassis.CFrame:PointToObjectSpace(targetWorldPos) - cachedTurretPivotLocal
		if Vector3.new(localTarget.X, 0, localTarget.Z).Magnitude > 0.4 then
			desiredYaw = math.atan2(-localTarget.X, -localTarget.Z)
			local horiz = math.sqrt(localTarget.X * localTarget.X + localTarget.Z * localTarget.Z)
			desiredPitch = math.clamp(math.atan2(localTarget.Y, math.max(0.5, horiz)), math.rad(-22), math.rad(42))
		end
	end

	-- Decay snappy tactile roof-turret recoil kickback & barrel pitch kick
	if rigCache.turretRecoilBack > 0.001 or rigCache.turretRecoilPitch > 0.0005 then
		local decay = math.exp(-22.0 * dt)
		rigCache.turretRecoilBack *= decay
		rigCache.turretRecoilPitch *= decay
		if rigCache.turretRecoilBack < 0.001 then
			rigCache.turretRecoilBack = 0.0
		end
		if rigCache.turretRecoilPitch < 0.0005 then
			rigCache.turretRecoilPitch = 0.0
		end
	end

	-- Shortest-angle wrap for smooth 360-degree roof turret slewing
	local yawDiff = (desiredYaw - currentTurretYaw + math.pi) % (math.pi * 2) - math.pi
	local lerpAlpha = math.min(1, dt * 16.5)
	currentTurretYaw = currentTurretYaw + yawDiff * lerpAlpha
	currentTurretPitch += (desiredPitch - currentTurretPitch) * lerpAlpha

	local pivotCF = CFrame.new(cachedTurretPivotLocal)
	local rotTransform = pivotCF
		* CFrame.Angles(0, currentTurretYaw, 0)
		* CFrame.Angles(currentTurretPitch + rigCache.turretRecoilPitch, 0, 0)
		* CFrame.new(0, 0, rigCache.turretRecoilBack)
		* pivotCF:Inverse()

	if #cachedTurretWelds > 0 then
		for _, entry in ipairs(cachedTurretWelds) do
			if entry.weld.Parent and entry.part.Parent then
				entry.weld.C0 = rotTransform * entry.origC0
			end
		end
	elseif turret:IsA("Model") then
		local worldCF = chassis.CFrame * (rotTransform * cachedTurretOrigLocalCF)
		turret:PivotTo(worldCF)
	elseif turret:IsA("BasePart") then
		turret.CFrame = chassis.CFrame * (rotTransform * cachedTurretOrigLocalCF)
	end
end

local function computeAimAndSmartTargetLock(
	weaponCfg: WeaponConfigData,
	shooterPos: Vector3,
	vehicleModel: Model?,
	chassis: BasePart?
): (Vector3, Instance?, Vector3)
	local cam = Workspace.CurrentCamera
	if not cam then
		setWeaponTargetLocked(false)
		local fwd = if chassis then chassis.CFrame.LookVector else Vector3.new(0, 0, -1)
		return shooterPos + fwd * weaponCfg.Range, nil, fwd
	end

	local isSeatedInCar = (vehicleModel ~= nil and chassis ~= nil)
	local rawPlatform = tostring(localPlayer:GetAttribute("ActiveInputPlatform") or "")
	local isTouchDevice = (rawPlatform == "Touch")
		or (rawPlatform == "" and UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)
	local isGamepadDevice = (rawPlatform == "Console" or rawPlatform == "Gamepad")
		or (not isTouchDevice and UserInputService.GamepadEnabled and UserInputService.PreferredInput == Enum.PreferredInput.Gamepad)
	local isKidAssistInput = isTouchDevice or isGamepadDevice
	local platform = if isTouchDevice then "Touch" elseif isGamepadDevice then "Console" else (if rawPlatform ~= "" then rawPlatform else "PC")
	local vp = cam.ViewportSize
	local mouseCenterLocked = (UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter)

	-- True First-Person / Center-Locked Over-the-Shoulder Shooter / Gamepad / Mobile:
	-- Fire from the true camera center ray (`cam.CFrame.Position`, `cam.CFrame.LookVector`)!
	local useCenterCameraRay = (not isSeatedInCar) and (mouseCenterLocked or platform ~= "PC")
	local rayOrigin: Vector3
	local rayDirection: Vector3
	if useCenterCameraRay then
		rayOrigin = cam.CFrame.Position
		rayDirection = cam.CFrame.LookVector
	elseif (platform == "PC") and ((not isSeatedInCar) or mouseFireHeld) then
		local mouseLoc = UserInputService:GetMouseLocation()
		local mRay = cam:ViewportPointToRay(mouseLoc.X, mouseLoc.Y)
		rayOrigin = mRay.Origin
		rayDirection = mRay.Direction
	else
		local cRay = cam:ViewportPointToRay(vp.X * 0.5, vp.Y * 0.5)
		rayOrigin = cRay.Origin
		rayDirection = cRay.Direction
	end

	ensureStaticWeaponRayFilter(vehicleModel)
	local rayHitPos, directHitTarget = castPiercingWeaponRay(
		rayOrigin,
		rayDirection,
		weaponCfg.Range + 55
	)

	-- Direct center-crosshair ray hit on an alive AlienMonster OR Mothership CellPowerCore / SpaceshipSentryDrone!
	if directHitTarget then
		if directHitTarget:IsA("Model") and (CollectionService:HasTag(directHitTarget, "AlienMonster") or directHitTarget:GetAttribute("IsAlienMonster") == true) then
			local _, centerPart = resolveAliveAlienModelAndCenter(directHitTarget)
			if centerPart and (centerPart.Position - shooterPos).Magnitude <= weaponCfg.Range + 6 then
				setWeaponTargetLocked(true)
				return (rayHitPos or centerPart.Position), directHitTarget, rayDirection
			end
		else
			local msTarget, _, msPos = resolveLiveMothershipTarget(directHitTarget)
			if msTarget and msPos and (msPos - shooterPos).Magnitude <= weaponCfg.Range + 10 then
				setWeaponTargetLocked(true)
				return (rayHitPos or msPos), msTarget, rayDirection
			end
		end
	end

	-- Device-Adaptive Magnetized Soft Aim-Assist Cone for Ages 4-10 (Touch / Gamepad / Roof Turret):
	-- Pinpoint 5.0 deg on PC mouse, forgiving 9.8 deg on Console/Gamepad, 12.0 deg on Touch/Tablet, 18.0 deg driving!
	local isAds = (not isSeatedInCar) and (localPlayer:GetAttribute("IsAimingDownSights") == true)
	local baseFpsCone = if isTouchDevice
		then (if isAds then 8.5 else 12.0)
		elseif isGamepadDevice then (if isAds then 7.0 else 9.8)
		else (if isAds then 3.8 else AIM_CONE_ON_FOOT_FPS_DEG)
	local coneLimitDeg = if isSeatedInCar
		then AIM_CONE_DRIVING_DEG
		elseif useCenterCameraRay then baseFpsCone
		else AIM_CONE_ON_FOOT_FREE_DEG
	local carForwardDir: Vector3? = nil
	if chassis then
		local lk = chassis.CFrame.LookVector
		local flat = Vector3.new(lk.X, 0, lk.Z)
		carForwardDir = if flat.Magnitude > 0.01 then flat.Unit else Vector3.new(0, 0, -1)
	end

	local bestTarget: Instance? = nil
	local bestTargetPos: Vector3? = nil
	local bestScore = math.huge

	-- 1) Scan active AlienMonsters (with fast-mover cone forgiveness & soft weakpoint magnetism on Touch/Gamepad!)
	for idx = #cachedAlienTargets, 1, -1 do
		local tagged = cachedAlienTargets[idx]
		if not tagged.Parent then
			removeCachedAlienTarget(tagged)
			continue
		end
		local alienModel, centerPart = resolveAliveAlienModelAndCenter(tagged)
		if alienModel and centerPart then
			local alienPos = centerPart.Position
			local dist = (alienPos - shooterPos).Magnitude
			if dist <= weaponCfg.Range and dist > 0.2 then
				-- Fast-moving aliens / ScoutSaucers get up to +2.4 deg extra soft magnetism on Touch/Gamepad
				local alienSpeed = centerPart.AssemblyLinearVelocity.Magnitude
				local moverBonusDeg = if (isKidAssistInput or isSeatedInCar)
					then math.clamp((alienSpeed - 12.0) * 0.10, 0.0, 2.4)
					else 0.0

				local candidatePos = alienPos
				-- Soft weakpoint magnetism for ages 4-10 when aiming near chest reactor / head weakpoint
				local wpPart = resolveCachedAlienWeakpoint(alienModel)
				if wpPart and (isKidAssistInput or isSeatedInCar) then
					local toWp = (wpPart.Position - rayOrigin)
					if toWp.Magnitude > 0.2 then
						local wpAngle = math.deg(math.acos(math.clamp(rayDirection:Dot(toWp.Unit), -1, 1)))
						if wpAngle <= math.min(coneLimitDeg, 6.2) then
							candidatePos = alienPos:Lerp(wpPart.Position, 0.78)
						end
					end
				end

				local toAlienFromCam = (candidatePos - rayOrigin).Unit
				local dotCam = math.clamp(rayDirection:Dot(toAlienFromCam), -1, 1)
				local bestAngleDeg = math.deg(math.acos(dotCam))

				-- When driving a car, also check 18-degree cone ahead of car heading & screen-center camera!
				if isSeatedInCar and carForwardDir then
					local toAlienFromCar = (candidatePos - shooterPos).Unit
					local carAimRef = Vector3.new(carForwardDir.X, toAlienFromCar.Y, carForwardDir.Z)
					if carAimRef.Magnitude > 0.01 then
						local dotCar = math.clamp(carAimRef.Unit:Dot(toAlienFromCar), -1, 1)
						local carAngleDeg = math.deg(math.acos(dotCar))
						if carAngleDeg < bestAngleDeg then
							bestAngleDeg = carAngleDeg
						end
					end
				end

				if bestAngleDeg <= (coneLimitDeg + moverBonusDeg) then
					local score = bestAngleDeg + (dist / weaponCfg.Range) * 4.2
					local clearOrigin = if isSeatedInCar then shooterPos else rayOrigin
					if score < bestScore and hasClearShotToAlien(clearOrigin, alienModel, candidatePos) then
						bestScore = score
						bestTarget = alienModel
						bestTargetPos = candidatePos
					end
				end
			end
		end
	end

	-- 2) Scan Mothership CellPowerCore_<slot> & SpaceshipSentryDrone_1..2 targets!
	if localPlayer:GetAttribute("InsideAlienSpaceship") == true or #rigCache.mothershipTargets > 0 then
		ensureMothershipTargetsSeeded()
		local msConeDeg = coneLimitDeg + (if isKidAssistInput then 3.5 else 1.5)
		for idx = #rigCache.mothershipTargets, 1, -1 do
			local rawMs = rigCache.mothershipTargets[idx]
			if not rawMs.Parent then
				unregisterMothershipTarget(rawMs)
				continue
			end
			local msInst, _, msPos = resolveLiveMothershipTarget(rawMs)
			if msInst and msPos then
				local dist = (msPos - shooterPos).Magnitude
				if dist <= weaponCfg.Range and dist > 0.2 then
					local toMs = (msPos - rayOrigin).Unit
					local angDeg = math.deg(math.acos(math.clamp(rayDirection:Dot(toMs), -1, 1)))
					if angDeg <= msConeDeg then
						local score = angDeg + (dist / weaponCfg.Range) * 3.2
						if score < bestScore then
							bestScore = score
							bestTarget = msInst
							bestTargetPos = msPos
						end
					end
				end
			end
		end
	end

	if bestTarget and bestTargetPos then
		setWeaponTargetLocked(true)
		return bestTargetPos, bestTarget, rayDirection
	end

	setWeaponTargetLocked(false)
	local fallbackPoint = rayHitPos or (rayOrigin + rayDirection * weaponCfg.Range)
	local fromShooter = fallbackPoint - shooterPos
	if fromShooter.Magnitude > weaponCfg.Range then
		fallbackPoint = shooterPos + fromShooter.Unit * weaponCfg.Range
	end
	return fallbackPoint, nil, rayDirection
end

local function clearTransientWeaponClientRefs()
	clearBoundVehicleTurretWatcher()
	clearBoundCharacterWeaponCache()
	restoreAutoRotateIfNeeded()
	cachedLockedAlienModel = nil
	cachedRawAimPoint = nil
	smoothedAimPoint = nil
	lastVehicleModel = nil
	cachedFilterLocalChar = nil
	cachedFilterVehicle = nil
	weaponFilterDirty = true
	resetOverlapFilter()
	table.clear(staticWeaponFilter)
	if debrisFolder.Parent then
		table.insert(staticWeaponFilter, debrisFolder)
	end
	if weaponVfxFolder.Parent then
		table.insert(staticWeaponFilter, weaponVfxFolder)
	end
	weaponRayParams.FilterDescendantsInstances = staticWeaponFilter
end

localPlayer.CharacterAdded:Connect(function()
	clearTransientWeaponClientRefs()
end)
localPlayer.CharacterRemoving:Connect(function()
	clearTransientWeaponClientRefs()
end)
localPlayer:GetAttributeChangedSignal("EquippedWeapon"):Connect(function()
	-- Server replaces EquippedDefenderWeapon and DefenderRoofTurret on weapon swap; drop stale Part/Model/Weld refs
	local authoritativeId = tostring(localPlayer:GetAttribute("EquippedWeapon") or "")
	if authoritativeId ~= "" and authoritativeId == optimisticWeaponId then
		optimisticWeaponId = nil
	elseif authoritativeId ~= "" then
		optimisticWeaponId = nil
		if triggerViewmodelEquipSpring then
			triggerViewmodelEquipSpring()
		end
	end
	rigCache.charWeaponDirty = true
	rigCache.charVisDirty = true
	rigCache.turretLookupDirty = true
	clearCachedTurretRig()
	lastAimRaycastAt = -10
end)

-- Per-Frame Responsive Auto-Fire, Throttled Idle Aim-Assist (15 Hz idle / 60 Hz firing), On-Foot Aim Rotation & DefenderRoofTurret Pivoting
RunService.RenderStepped:Connect(function(dt: number)
	if dt <= 0 or dt > 0.2 then
		return
	end
	updateCosmeticFrameBudget(dt)

	if mouseFireHeld and not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
		mouseFireHeld = false
	end

	if isUiBlockingWeaponFire() or isInCommandLobby() then
		mouseFireHeld = false
		mouseAdsHeld = false
		pendingSingleShot = false
		cachedLockedAlienModel = nil
		setWeaponTargetLocked(false)
		clearCachedTurretRig()
		restoreAutoRotateIfNeeded()
		return
	end

	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not char or not hum or not hrp or hum.Health <= 0 then
		cachedLockedAlienModel = nil
		setWeaponTargetLocked(false)
		clearCachedTurretRig()
		restoreAutoRotateIfNeeded()
		return
	end

	local _seat, vehicleModel, chassis = getActiveVehicleAndChassis()
	local isSeatedInCar = (vehicleModel ~= nil and chassis ~= nil)
	if isSeatedInCar then
		restoreAutoRotateIfNeeded()
		if vehicleModel and vehicleModel:GetAttribute("IsWrecked") == true then
			cachedLockedAlienModel = nil
			setWeaponTargetLocked(false)
			clearCachedTurretRig()
			return
		end
	else
		if cachedTurretInstance ~= nil or #cachedTurretWelds > 0 then
			clearCachedTurretRig()
		end
	end

	local equippedId = getEquippedWeaponId()
	local weaponCfg = resolveWeaponConfig(equippedId)
	if isSeatedInCar then
		local bonusTurretStuds = tonumber(localPlayer:GetAttribute("RoofTurretBonusRangeStuds")) or 0
		local rangeMult = if (localPlayer:GetAttribute("Pass_TurretOverdrive") == true or localPlayer:GetAttribute("TurretOverdrive") == true)
			then 1.35
			else 1.0
		weaponCfg.Range = math.clamp((weaponCfg.Range + bonusTurretStuds) * rangeMult, 30, 520)
	end
	local fireRateMult = math.max(1.0, tonumber(localPlayer:GetAttribute("WeaponFireRateMultiplier")) or 1.0)
	if isSeatedInCar then
		if localPlayer:GetAttribute("Pass_TurretOverdrive") == true or localPlayer:GetAttribute("TurretOverdrive") == true then
			fireRateMult *= 1.50
		end
		local eqVeh = tostring(localPlayer:GetAttribute("EquippedVehicle") or "")
		if eqVeh == "CyberHover" then
			fireRateMult *= 1.25
		end
	end
	local reloadServosMult = getReloadServosIntervalMultiplier()
	local effectiveFireInterval = math.max(0.032, (weaponCfg.FireInterval * reloadServosMult) / fireRateMult)
	local shooterCenter = if chassis then chassis.Position else hrp.Position

	local keyFHeld = not UserInputService:GetFocusedTextBox() and UserInputService:IsKeyDown(Enum.KeyCode.F)
	local gamepadR1Held = UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonR1)
		or (not chassis and UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonR2))
	if not gamepadR1Held and not chassis then
		local okG, states = pcall(function()
			return UserInputService:GetGamepadState(Enum.UserInputType.Gamepad1)
		end)
		if okG and type(states) == "table" then
			for _, st in ipairs(states) do
				if st.KeyCode == Enum.KeyCode.ButtonR2 and st.Position.Z > 0.22 then
					gamepadR1Held = true
					break
				end
			end
		end
	end
	local touchFireHeld = (localPlayer:GetAttribute("TouchFireWeapon") == true)
		or (localPlayer:GetAttribute("TouchFire") == true)
		or (localPlayer:GetAttribute("WODHudFireHeld") == true)
	local isFiringNow = mouseFireHeld or keyFHeld or gamepadR1Held or touchFireHeld or pendingSingleShot

	local now = os.clock()
	if isFiringNow then
		lastActiveFiringAt = now
	end

	-- Full 60 Hz aim raycast while actively firing; throttled 15 Hz (0.066s) when idle with smooth interpolation!
	local shouldRunAimRaycast = isFiringNow
		or cachedRawAimPoint == nil
		or equippedId ~= lastAimWeaponId
		or (now - lastAimRaycastAt) >= IDLE_AIM_RAYCAST_INTERVAL
		or (cachedLockedAlienModel ~= nil and not cachedLockedAlienModel.Parent)

	if shouldRunAimRaycast then
		lastAimRaycastAt = now
		lastAimWeaponId = equippedId
		local rawPt, lockedTarget, pRayDir = computeAimAndSmartTargetLock(
			weaponCfg,
			shooterCenter,
			vehicleModel,
			chassis
		)
		cachedRawAimPoint = rawPt
		cachedLockedAlienModel = lockedTarget :: any
		cachedPrimaryRayDir = pRayDir
	elseif cachedLockedAlienModel then
		-- Between 15 Hz idle ticks, cheaply track locked alien or Mothership core/drone live position with zero raycasts
		local lockedInst: Instance = cachedLockedAlienModel :: any
		local aliveModel, centerPart = resolveAliveAlienModelAndCenter(lockedInst)
		if aliveModel and centerPart and (centerPart.Position - shooterCenter).Magnitude <= weaponCfg.Range then
			cachedRawAimPoint = centerPart.Position
			setWeaponTargetLocked(true)
		else
			local msInst, _, msPos = resolveLiveMothershipTarget(lockedInst)
			if msInst and msPos and (msPos - shooterCenter).Magnitude <= weaponCfg.Range then
				cachedRawAimPoint = msPos
				setWeaponTargetLocked(true)
			else
				cachedLockedAlienModel = nil
				setWeaponTargetLocked(false)
			end
		end
	end

	local rawAimPoint = cachedRawAimPoint or (shooterCenter + cachedPrimaryRayDir * weaponCfg.Range)
	if smoothedAimPoint == nil or isFiringNow then
		smoothedAimPoint = rawAimPoint
	else
		smoothedAimPoint = (smoothedAimPoint :: Vector3):Lerp(rawAimPoint, math.min(1, dt * 24))
	end

	local aimPoint = smoothedAimPoint :: Vector3
	local lockedTargetInst: Instance? = cachedLockedAlienModel :: any
	local lockedAlienModel: Model? = if lockedTargetInst and lockedTargetInst:IsA("Model") and (CollectionService:HasTag(lockedTargetInst, "AlienMonster") or lockedTargetInst:GetAttribute("IsAlienMonster") == true)
		then lockedTargetInst
		else nil
	local rayDir = cachedPrimaryRayDir

	-- Smoothly pivot car's DefenderRoofTurret toward locked AlienMonster (or aimPoint while firing).
	-- On-foot character yaw alignment is owned cleanly by CameraAndFXController (FirstPerson & ThirdPerson OTS).
	if isSeatedInCar and vehicleModel and chassis then
		local turretTarget: Vector3? = if lockedTargetInst
			then aimPoint
			elseif (now - lastActiveFiringAt) < 0.28 then aimPoint
			else nil
		updateDefenderRoofTurretAim(vehicleModel, chassis, turretTarget, dt)
	else
		restoreAutoRotateIfNeeded()
	end

	-- Fire weapon respecting effectiveFireInterval cooldown
	if isFiringNow and (now - lastWeaponFireAt) >= effectiveFireInterval then
		lastWeaponFireAt = now
		pendingSingleShot = false
		localPlayer:SetAttribute("LastWeaponFiredClock", now)

		-- Trigger 3D FPS viewmodel recoil kickback spring + 3rd-person arm recoil + roof-turret barrel recoil!
		if not isSeatedInCar then
			pulseViewmodelRecoilAndMuzzleFlash(weaponCfg)
			;(shared :: any).WODTpsRecoilKickAt = now
		else
			local heavyTurret = isHeavyWeaponCaliber(weaponCfg)
			rigCache.turretRecoilBack = math.clamp(rigCache.turretRecoilBack + (if heavyTurret then 0.30 else 0.18), 0, 0.36)
			rigCache.turretRecoilPitch = math.clamp(rigCache.turretRecoilPitch + math.rad(if heavyTurret then 3.2 else 1.8), 0, math.rad(5.0))
		end

		local muzzleOrigin = computeMuzzleOrigin(char, hrp, vehicleModel, chassis, rayDir)
		local finalAimPoint = rawAimPoint
		if not lockedTargetInst then
			local delta = finalAimPoint - muzzleOrigin
			if delta.Magnitude > weaponCfg.Range then
				finalAimPoint = muzzleOrigin + delta.Unit * weaponCfg.Range
			elseif delta.Magnitude < 1.0 then
				finalAimPoint = muzzleOrigin + rayDir.Unit * math.min(35, weaponCfg.Range)
			end
		end

		local shotSpan = finalAimPoint - muzzleOrigin
		local shotDir = if shotSpan.Magnitude > 0.005 then shotSpan.Unit else rayDir.Unit

		-- Trace exact surface hit point, normal & weakpoint part on fire frame from camera center ray on foot (parallax-free!)
		ensureStaticWeaponRayFilter(vehicleModel)
		local camNowForTrace = Workspace.CurrentCamera
		local traceOrigin = if (not isSeatedInCar and camNowForTrace) then camNowForTrace.CFrame.Position else muzzleOrigin
		local traceSpan = finalAimPoint - traceOrigin
		local traceDir = if traceSpan.Magnitude > 0.005 then traceSpan.Unit else shotDir

		local hitAlienModel: Model? = lockedAlienModel
		local hitMothershipTarget: Instance? = if lockedTargetInst and lockedAlienModel == nil then lockedTargetInst else nil
		local hitSurfacePos = finalAimPoint
		local hitSurfaceNormal = -shotDir
		local hitSurfacePart: BasePart? = nil
		local didHitSolidWorldSurface = false

		do
			local curOrig = traceOrigin
			local remDist = math.min(weaponCfg.Range + 25, traceSpan.Magnitude + 12)
			for _step = 1, 6 do
				if remDist <= 0.2 then
					break
				end
				local hit = Workspace:Raycast(curOrig, traceDir * remDist, weaponRayParams)
				if not hit then
					break
				end
				local hitAlien = findAncestorAlienModel(hit.Instance)
				if hitAlien then
					if hitAlienModel == nil then
						hitAlienModel = hitAlien
					end
					if hitAlien == hitAlienModel then
						hitSurfacePos = hit.Position
						hitSurfaceNormal = hit.Normal
						if hit.Instance:IsA("BasePart") then
							hitSurfacePart = hit.Instance
							-- Step past invisible outer root bounding boxes (Transparency >= 0.95) to hit true hull/reactor mesh if present
							if hit.Instance.Transparency >= 0.95 then
								local stepPast = math.max(0.18, hit.Distance + 0.18)
								curOrig = curOrig + traceDir * stepPast
								remDist -= stepPast
								continue
							end
						end
						break
					end
				end
				local msHit, msPart, _ = resolveLiveMothershipTarget(hit.Instance)
				if msHit then
					hitMothershipTarget = msHit
					hitSurfacePos = hit.Position
					hitSurfaceNormal = hit.Normal
					hitSurfacePart = msPart
					break
				end
				if hit.Instance:IsA("BasePart") and shouldPierceWeaponRayObstacle(hit.Instance) then
					local step = math.max(0.22, hit.Distance + 0.22)
					curOrig = curOrig + traceDir * step
					remDist -= step
				else
					-- Record exact world wall/street/prop hit point & surface normal for directional impact sparks/dust!
					if hitAlienModel == nil and hitMothershipTarget == nil then
						hitSurfacePos = hit.Position
						hitSurfaceNormal = hit.Normal
						if hit.Instance:IsA("BasePart") then
							hitSurfacePart = hit.Instance
						end
						didHitSolidWorldSurface = true
					end
					break
				end
			end
		end

		local isWeakpointCrit = false
		local hitScoutSaucer = false
		if hitAlienModel then
			local camNow = Workspace.CurrentCamera
			local aimRayOrigin = if camNow then camNow.CFrame.Position else muzzleOrigin
			local aimRayUnit = if rayDir.Magnitude > 0.005 then rayDir.Unit else shotDir
			isWeakpointCrit = checkWeakpointCritOnAlien(hitAlienModel, aimRayOrigin, aimRayUnit, hitSurfacePart)
				or checkWeakpointCritOnAlien(hitAlienModel, muzzleOrigin, shotDir, hitSurfacePart)
			hitScoutSaucer = isScoutSaucerAlien(hitAlienModel, hitSurfacePart)

			-- 1) Frame-0 Local Alien/UFO Recoil Prediction (0 ms perceived latency in PedestrianAnimClient!)
			local impulseMag = computeWeaponRecoilImpulseMag(weaponCfg, isWeakpointCrit)
			applyFrame0AlienRecoilPrediction(hitAlienModel, shotDir, impulseMag)

			-- 1b) Fire SoundService.WODClientHitmarker BindableEvent + distinct "CRIT 2.2X" vs "ARMOR" tactile feedback!
			local isArmoredRicochet = (not isWeakpointCrit)
				and (
					isHeavyArmoredAlien(hitAlienModel)
					or hitAlienModel:GetAttribute("IsArmored") == true
					or (tonumber(hitAlienModel:GetAttribute("ArmorRating")) or 0) > 0
				)
			local baseDmg = weaponCfg.Damage * math.max(1, weaponCfg.Pellets) * getVestOverclockMultiplier()
			local wpOpticsBonus = 1.0 + 0.03 * getPlayerUpgradeTrackLevel("WeakpointOptics")
			local critMultEst = 2.2 * wpOpticsBonus
			local critLabelText = string.format("CRIT %.1fX", critMultEst)
			local estDmg = math.floor(
				baseDmg * (if isWeakpointCrit then critMultEst elseif isArmoredRicochet then 0.75 else 1.0) + 0.5
			)
			local curAlienHP = tonumber(
				hitAlienModel:GetAttribute("AlienHP")
					or hitAlienModel:GetAttribute("HP")
					or hitAlienModel:GetAttribute("Health")
			)
			if curAlienHP == nil then
				local alienHum = hitAlienModel:FindFirstChildOfClass("Humanoid")
				if alienHum then
					curAlienHP = alienHum.Health
				end
			end
			local predictedKill = (curAlienHP ~= nil and curAlienHP > 0 and (curAlienHP - estDmg) <= 0)
			if isWeakpointCrit then
				spawnTacticalHitFeedbackTag(
					hitSurfacePos,
					critLabelText,
					Color3.fromRGB(255, 226, 68),
					Color3.fromRGB(16, 56, 74),
					true
				)
			elseif isArmoredRicochet then
				spawnTacticalHitFeedbackTag(
					hitSurfacePos,
					"ARMOR",
					Color3.fromRGB(204, 218, 236),
					Color3.fromRGB(20, 26, 36),
					false
				)
			end
			hitmarkerBE:Fire({
				IsCrit = isWeakpointCrit,
				IsArmor = isArmoredRicochet,
				IsKill = predictedKill,
				Damage = estDmg,
				Label = if isWeakpointCrit then critLabelText elseif isArmoredRicochet then "ARMOR" else "",
			})
		elseif hitMothershipTarget then
			local isCellCore = hitMothershipTarget:IsA("BasePart")
			hitmarkerBE:Fire({
				IsCrit = isCellCore,
				IsArmor = false,
				IsKill = isCellCore,
				Damage = if isCellCore then 120 else 65,
				Label = if isCellCore then "CORE!" else "",
			})
		end

		-- 2) Frame-0 local muzzle flash + 3D tracer/plasma/cryo/lightning VFX + Directional Alien or Surface Normal Sparks/Dust
		local hasCustomImpactFX = (hitAlienModel ~= nil) or (hitMothershipTarget ~= nil) or didHitSolidWorldSurface
		renderWeaponShotVFX(weaponCfg, muzzleOrigin, hitSurfacePos, true, hasCustomImpactFX)
		if hitAlienModel then
			spawnDirectionalAlienHitPhysicsFX(
				hitAlienModel,
				hitSurfacePos,
				hitSurfaceNormal,
				shotDir,
				isWeakpointCrit,
				weaponCfg,
				false,
				hitSurfacePart
			)
		elseif hitMothershipTarget or didHitSolidWorldSurface then
			spawnSurfaceNormalImpactSparksAndDust(
				hitSurfacePos,
				hitSurfaceNormal,
				shotDir,
				hitSurfacePart,
				weaponCfg
			)
		end

		-- 3) Frame-0 Directional Spring-Damper Gunfire Recoil Kick & Hull/Weakpoint Foley Hook
		predictedImpactBE:Fire({
			Kind = "WeaponFire",
			WeaponId = weaponCfg.Id,
			Style = weaponCfg.Style,
			ShotDir = shotDir,
			Position = hitSurfacePos,
			HitAlien = (hitAlienModel ~= nil or hitMothershipTarget ~= nil),
			IsScoutSaucer = hitScoutSaucer,
			IsWeakpointCrit = isWeakpointCrit,
		})

		local fireRemote = getRemoteEvent("FirePlayerWeapon")
		if fireRemote then
			fireRemote:FireServer(equippedId, muzzleOrigin, hitSurfacePos, lockedTargetInst or hitAlienModel or hitMothershipTarget)
		end
	end
end)

--------------------------------------------------------------------------------
-- Pre-Physics Stepped & Post-Physics Heartbeat Loops (Zero-Resistance Frame-0 Smash + Smooth 3rd-Person Gun Aim Pose!)
--------------------------------------------------------------------------------
local tpsPose = {
	smoothRelYaw = 0.0,
	smoothRelPitch = 0.0,
	recoilPitch = 0.0,
	lastRecoilStamp = -10.0,
	poseWeight = 0.0,
	sidearmWeight = 1.0,
	akimboWeight = 0.0,
	lastWeaponId = "",
	swapDipTimer = 0.0,
}

local function updateThirdPersonCharacterWeaponAimPose(dt: number)
	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not char or not hum or not hrp or hum.Health <= 0 or hum.Sit or hum.SeatPart ~= nil then
		tpsPose.poseWeight = 0.0
		return
	end

	local inLobby = isInCommandLobby()
	local uiBlocked = isUiBlockingWeaponFire()
	local onFootMode = tostring(localPlayer:GetAttribute("OnFootCameraMode") or "FirstPerson")
	local effFps = localPlayer:GetAttribute("EffectiveFirstPersonActive")
	local inThirdPersonMode = (not inLobby) and (onFootMode == "ThirdPerson" or effFps == false)

	-- Ensure 3rd-person EquippedDefenderWeapon parts are 100% visible using event-cached BasePart array (0 GetDescendants!)
	if inThirdPersonMode then
		applyCachedCharacterWeaponTransparency(char, 0, false)
	end

	local now = os.clock()
	local isAdsNow = (localPlayer:GetAttribute("IsAimingDownSights") == true)
	local recentlyFiring = ((now - lastActiveFiringAt) < 0.42)
	local vel = hrp.AssemblyLinearVelocity
	local horizSpeed = Vector3.new(vel.X, 0, vel.Z).Magnitude
	local isSprinting = (not isAdsNow)
		and (not recentlyFiring)
		and (
			localPlayer:GetAttribute("IsOnFootSprinting") == true
			or (localPlayer:GetAttribute("IsSprinting") == true and horizSpeed > 18.0)
		)

	-- Smoothly blend upper-body aim pose weight in/out so sprinting, weapon switching, or modal opening NEVER snaps the spine!
	local targetPoseWeight = if (not inThirdPersonMode or uiBlocked)
		then 0.0
		elseif (isAdsNow or recentlyFiring) then 1.0
		elseif isSprinting then 0.24
		else 0.88

	local blendRate = if targetPoseWeight > tpsPose.poseWeight then 16.5 else 10.5
	tpsPose.poseWeight += (targetPoseWeight - tpsPose.poseWeight) * (1.0 - math.exp(-blendRate * dt))
	if tpsPose.poseWeight < 0.002 then
		tpsPose.poseWeight = 0.0
		return
	end

	local equippedId = getEquippedWeaponId()
	if tpsPose.lastWeaponId ~= "" and tpsPose.lastWeaponId ~= equippedId then
		tpsPose.swapDipTimer = 0.20
	end
	tpsPose.lastWeaponId = equippedId

	local swapDipAngle = 0.0
	if tpsPose.swapDipTimer > 0 then
		tpsPose.swapDipTimer = math.max(0.0, tpsPose.swapDipTimer - dt)
		local u = tpsPose.swapDipTimer / 0.20
		swapDipAngle = math.sin(u * math.pi) * math.rad(-18.0)
	end

	local wantAkimbo = if equippedId == "DualShockPistols" then 1.0 else 0.0
	local wantSidearm = if (VM_SIDEARM_FAMILY[equippedId] == true and equippedId ~= "DualShockPistols") then 1.0 else 0.0
	local gripEase = 1.0 - math.exp(-14.0 * dt)
	tpsPose.akimboWeight += (wantAkimbo - tpsPose.akimboWeight) * gripEase
	tpsPose.sidearmWeight += (wantSidearm - tpsPose.sidearmWeight) * gripEase

	-- Decay & pulse snappy 3rd-person gunfire arm recoil
	local shotStamp = tonumber((shared :: any).WODTpsRecoilKickAt) or -10.0
	if shotStamp > tpsPose.lastRecoilStamp then
		tpsPose.lastRecoilStamp = shotStamp
		tpsPose.recoilPitch = math.min(math.rad(11.0), tpsPose.recoilPitch + math.rad(6.8))
	end
	tpsPose.recoilPitch *= math.exp(-20.0 * dt)
	if tpsPose.recoilPitch < 0.0005 then
		tpsPose.recoilPitch = 0.0
	end

	-- Compute exact 3D convergence direction from character's right shoulder to the live crosshair aimPoint!
	local cam = Workspace.CurrentCamera
	local shoulderWorld = (hrp.CFrame * CFrame.new(1.05, 1.32, -0.15)).Position
	local fallbackTarget = if cam
		then (cam.CFrame.Position + cam.CFrame.LookVector * 95.0)
		else (shoulderWorld + hrp.CFrame.LookVector * 60.0)
	local targetWorld = smoothedAimPoint or cachedRawAimPoint or fallbackTarget
	local toTarget = targetWorld - shoulderWorld
	if toTarget.Magnitude < 5.5 and cam then
		toTarget = (cam.CFrame.Position + cam.CFrame.LookVector * 65.0) - shoulderWorld
	end

	local hrpLook = hrp.CFrame.LookVector
	local hrpYaw = math.atan2(-hrpLook.X, -hrpLook.Z)
	local localAim = hrp.CFrame:VectorToObjectSpace(if toTarget.Magnitude > 0.05 then toTarget.Unit else Vector3.new(0, 0, -1))
	local fwdComp = math.max(0.18, -localAim.Z)
	local desiredRelYaw = math.clamp(math.atan2(-localAim.X, fwdComp), math.rad(-36), math.rad(36))
	local horizLen = math.sqrt(localAim.X * localAim.X + fwdComp * fwdComp)
	local desiredRelPitch = math.clamp(math.atan2(localAim.Y, math.max(0.1, horizLen)), math.rad(-64), math.rad(72))

	local smoothAlpha = 1.0 - math.exp(-22.0 * dt)
	tpsPose.smoothRelYaw += (desiredRelYaw - tpsPose.smoothRelYaw) * smoothAlpha
	tpsPose.smoothRelPitch += (desiredRelPitch - tpsPose.smoothRelPitch) * smoothAlpha

	local aimYawWorld = hrpYaw + tpsPose.smoothRelYaw
	local aimPitchWorld = math.clamp(tpsPose.smoothRelPitch + tpsPose.recoilPitch + swapDipAngle, math.rad(-68), math.rad(76))
	local aimWorldRot = CFrame.Angles(0, aimYawWorld, 0) * CFrame.Angles(aimPitchWorld, 0, 0)
	local w = tpsPose.poseWeight

	local lowerTorso = char:FindFirstChild("LowerTorso") :: BasePart?
	local upperTorso = char:FindFirstChild("UpperTorso") :: BasePart?
	local rightUpperArm = char:FindFirstChild("RightUpperArm") :: BasePart?
	local rightLowerArm = char:FindFirstChild("RightLowerArm") :: BasePart?
	local rightHand = char:FindFirstChild("RightHand") :: BasePart?

	if lowerTorso and upperTorso and rightUpperArm and rightLowerArm and rightHand then
		local function findRigJoint(parentPart: Instance, jointName: string): Instance?
			local j = parentPart:FindFirstChild(jointName)
			if j and (j:IsA("Motor6D") or j:IsA("AnimationConstraint")) then
				return j
			end
			return nil
		end

		local function solveBlendedJointTransform(part0CF: CFrame, jointInst: Instance, desiredWorldRot: CFrame, weight: number): CFrame
			if jointInst:IsA("Motor6D") then
				local c0 = jointInst.C0
				local c1 = jointInst.C1
				local origTransform = jointInst.Transform
				local baseRot = (part0CF * c0).Rotation
				local targetTransform = CFrame.new(origTransform.Position) * baseRot:Inverse() * desiredWorldRot * c1.Rotation
				local blended = if weight >= 0.998 then targetTransform else origTransform:Lerp(targetTransform, weight)
				jointInst.Transform = blended
				return part0CF * c0 * blended * c1:Inverse()
			elseif jointInst:IsA("AnimationConstraint") then
				local a0 = jointInst.Attachment0
				local a1 = jointInst.Attachment1
				if not a0 or not a1 then
					return part0CF
				end
				local c0 = a0.CFrame
				local c1 = a1.CFrame
				local origTransform = jointInst.Transform
				local baseRot = (part0CF * c0).Rotation
				local targetTransform = CFrame.new(origTransform.Position) * baseRot:Inverse() * desiredWorldRot * c1.Rotation
				local blended = if weight >= 0.998 then targetTransform else origTransform:Lerp(targetTransform, weight)
				jointInst.Transform = blended
				return part0CF * c0 * blended * c1:Inverse()
			end
			return part0CF
		end

		local ltCF = lowerTorso.CFrame
		local utCF = upperTorso.CFrame
		local waist = findRigJoint(upperTorso, "Waist")
		if waist then
			local desiredTorsoRot = CFrame.Angles(0, hrpYaw + tpsPose.smoothRelYaw * 0.35, 0)
				* CFrame.Angles(tpsPose.smoothRelPitch * 0.20, 0, 0)
			utCF = solveBlendedJointTransform(ltCF, waist, desiredTorsoRot, w)
		end

		local head = char:FindFirstChild("Head") :: BasePart?
		local neck = if head then findRigJoint(head, "Neck") else nil
		if neck then
			local desiredHeadRot = CFrame.Angles(0, hrpYaw + tpsPose.smoothRelYaw * 0.85, 0)
				* CFrame.Angles(tpsPose.smoothRelPitch * 0.72, 0, 0)
			solveBlendedJointTransform(utCF, neck, desiredHeadRot, math.min(1.0, w * 1.08))
		end

		-- Right Arm: extend smoothly from shoulder toward aimWorldRot (relaxes gracefully during sprint carry)
		local rShoulder = findRigJoint(rightUpperArm, "RightShoulder")
		local rElbow = findRigJoint(rightLowerArm, "RightElbow")
		local rWrist = findRigJoint(rightHand, "RightWrist")
		if rShoulder and rElbow and rWrist then
			local upperPitchDeg = if isAdsNow then 88 else 85
			local ruaCF = solveBlendedJointTransform(
				utCF,
				rShoulder,
				aimWorldRot * CFrame.Angles(0, math.rad(if isAdsNow then 3 else 1), 0) * CFrame.Angles(math.rad(upperPitchDeg), 0, math.rad(-3)),
				w
			)
			local rlaCF = solveBlendedJointTransform(
				ruaCF,
				rElbow,
				aimWorldRot * CFrame.Angles(0, math.rad(if isAdsNow then 5 else 2), 0) * CFrame.Angles(math.rad(94), 0, math.rad(-2)),
				w
			)
			solveBlendedJointTransform(rlaCF, rWrist, aimWorldRot, w)
		end

		-- Left Arm: smoothly interpolate across single-pistol low guard <-> Akimbo dual raise <-> 2H rifle foregrip!
		local leftUpperArm = char:FindFirstChild("LeftUpperArm") :: BasePart?
		local leftLowerArm = char:FindFirstChild("LeftLowerArm") :: BasePart?
		local leftHand = char:FindFirstChild("LeftHand") :: BasePart?
		local lShoulder = if leftUpperArm then findRigJoint(leftUpperArm, "LeftShoulder") else nil
		local lElbow = if leftLowerArm then findRigJoint(leftLowerArm, "LeftElbow") else nil
		local lWrist = if leftHand then findRigJoint(leftHand, "LeftWrist") else nil
		if lShoulder and lElbow then
			local wAkimbo = tpsPose.akimboWeight
			local wSidearm = tpsPose.sidearmWeight

			local rifleShoulderRot = aimWorldRot * CFrame.Angles(0, math.rad(-34), 0) * CFrame.Angles(math.rad(78), 0, math.rad(8))
			local sidearmShoulderRot = aimWorldRot * CFrame.Angles(0, math.rad(-16), 0) * CFrame.Angles(math.rad(26), 0, math.rad(-6))
			local akimboShoulderRot = aimWorldRot * CFrame.Angles(0, math.rad(-2), 0) * CFrame.Angles(math.rad(86), 0, math.rad(3))
			local targetLShoulder = rifleShoulderRot:Lerp(sidearmShoulderRot, wSidearm):Lerp(akimboShoulderRot, wAkimbo)

			local rifleElbowRot = aimWorldRot * CFrame.Angles(0, math.rad(-22), 0) * CFrame.Angles(math.rad(94), 0, math.rad(6))
			local sidearmElbowRot = aimWorldRot * CFrame.Angles(0, math.rad(-24), 0) * CFrame.Angles(math.rad(56), 0, 0)
			local akimboElbowRot = aimWorldRot * CFrame.Angles(0, math.rad(-2), 0) * CFrame.Angles(math.rad(94), 0, math.rad(2))
			local targetLElbow = rifleElbowRot:Lerp(sidearmElbowRot, wSidearm):Lerp(akimboElbowRot, wAkimbo)

			local leftArmWeight = w * (1.0 - 0.35 * wSidearm)
			local luaCF = solveBlendedJointTransform(utCF, lShoulder, targetLShoulder, leftArmWeight)
			local llaCF = solveBlendedJointTransform(luaCF, lElbow, targetLElbow, leftArmWeight)
			if lWrist then
				local targetLWrist = (aimWorldRot * CFrame.Angles(0, math.rad(-16), math.rad(14))):Lerp(aimWorldRot, wAkimbo)
				solveBlendedJointTransform(llaCF, lWrist, targetLWrist, leftArmWeight * (1.0 - wSidearm))
			end
		end
		return
	end

	-- R6 Fallback ("Torso" + "Right Shoulder" + "Left Shoulder") with smooth poseWeight blend
	local r6Torso = char:FindFirstChild("Torso") :: BasePart?
	if r6Torso then
		local r6RS = r6Torso:FindFirstChild("Right Shoulder") :: Motor6D?
		if r6RS and r6RS:IsA("Motor6D") then
			local baseRot = (r6Torso.CFrame * r6RS.C0).Rotation
			local desiredArm = aimWorldRot * CFrame.Angles(math.rad(90), 0, 0)
			local targetT = CFrame.new(r6RS.Transform.Position) * baseRot:Inverse() * desiredArm * r6RS.C1.Rotation
			r6RS.Transform = r6RS.Transform:Lerp(targetT, w)
		end
		local r6LS = r6Torso:FindFirstChild("Left Shoulder") :: Motor6D?
		if r6LS and r6LS:IsA("Motor6D") then
			local baseRot = (r6Torso.CFrame * r6LS.C0).Rotation
			local desiredArm = aimWorldRot * CFrame.Angles(math.rad(82), math.rad(-28), math.rad(12))
			local targetT = CFrame.new(r6LS.Transform.Position) * baseRot:Inverse() * desiredArm * r6LS.C1.Rotation
			r6LS.Transform = r6LS.Transform:Lerp(targetT, w * (1.0 - tpsPose.sidearmWeight * 0.6))
		end
	end
end

-- Runs BEFORE the C++ physics solver (and AFTER Animator steps animations!) on every frame so:
--   1) In Third-Person on foot, upper body & arms raise and point EquippedDefenderWeapon directly at the crosshair target!
--   2) While driving, smashable street props, parked cars & traffic get CanCollide = false BEFORE rigid-body impact!
RunService.Stepped:Connect(function(_time: number, dt: number)
	if dt <= 0 or dt > 0.2 then
		return
	end
	local seat, model, chassis = getActiveVehicleAndChassis()
	if not seat or not model or not chassis then
		updateThirdPersonCharacterWeaponAimPose(dt)
		return
	end
	local vel = chassis.AssemblyLinearVelocity
	if vel.Magnitude >= 4.0 and (os.clock() - lastFrame0SmashAt) >= 0.06 then
		lastPreImpactVelocity = vel
	end
	local throttleInput = readSimpleThrottleHint(seat)
	performBumperSmashSweep(model, chassis, throttleInput)
end)

RunService.Heartbeat:Connect(function(dt: number)
	if dt <= 0 or dt > 0.2 then
		return
	end

	local seat, model, chassis = getActiveVehicleAndChassis()
	if not seat or not model or not chassis then
		getPlayerSmashTier(localPlayer, nil)
		if lastVehicleModel ~= nil then
			lastVehicleModel = nil
			weaponFilterDirty = true
		end
		resetOverlapFilter()
		lastChassisSpeed = 0
		lastPreImpactVelocity = Vector3.zero
		return
	end

	local currentHealth = tonumber(model:GetAttribute("Health")) or 100
	if model ~= lastVehicleModel then
		lastVehicleModel = model
		lastRecordedHealth = currentHealth
		lastChassisSpeed = chassis.AssemblyLinearVelocity.Magnitude
		lastPreImpactVelocity = chassis.AssemblyLinearVelocity
	end

	if currentHealth ~= lastRecordedHealth then
		if currentHealth < lastRecordedHealth then
			local frontPos = (chassis.CFrame * CFrame.new(0, 0.2, -chassis.Size.Z * 0.5)).Position
			spawnClientImpactSparks(frontPos, false, false)
		end
		lastRecordedHealth = currentHealth
	end

	local throttleInput = readSimpleThrottleHint(seat)
	performBumperSmashSweep(model, chassis, throttleInput)

	local newSpeed = chassis.AssemblyLinearVelocity.Magnitude
	if (lastChassisSpeed - newSpeed) > 34 and lastChassisSpeed > 42 and throttleInput >= -0.05 then
		local frontPos = (chassis.CFrame * CFrame.new(0, 0.2, -chassis.Size.Z * 0.5)).Position
		spawnClientImpactSparks(frontPos, false, false)
	end

	lastChassisSpeed = newSpeed
	if newSpeed >= 4.0 then
		lastPreImpactVelocity = chassis.AssemblyLinearVelocity
	end
end)

-- Periodic cache cleanup
task.spawn(function()
	while true do
		task.wait(10.0)
		local now = os.clock()
		for inst, ts in pairs(locallySmashedProps) do
			if not inst.Parent or (now - ts) > SMASH_CACHE_TTL then
				locallySmashedProps[inst] = nil
			end
		end
		for inst, ts in pairs(tierBlockedCooldowns) do
			if not inst.Parent or (now - ts) > SMASH_CACHE_TTL then
				tierBlockedCooldowns[inst] = nil
			end
		end
		for alienInst, ts in pairs(locallyRammedAliens) do
			if not alienInst.Parent or (now - ts) > SMASH_CACHE_TTL then
				locallyRammedAliens[alienInst] = nil
			end
		end
	end
end)

--------------------------------------------------------------------------------
-- WAVE 18: TACTICAL CYAN EDGE PULSE ON ARMOR VEST / PLAYERSHIELD ABSORPTION
--------------------------------------------------------------------------------
;(function()
	local shieldPulseGui: ScreenGui? = nil
	local shieldEdgeBars: { Frame } = {}
	local shieldBorderStroke: UIStroke? = nil
	local lastShieldPulseAt = -10.0
	local lastKnownPlayerShield: number? = tonumber(localPlayer:GetAttribute("PlayerShield"))
		or tonumber(localPlayer:GetAttribute("DefenderShield"))
	local lastSeenAbsorbStamp = tonumber(localPlayer:GetAttribute("LastShieldAbsorbAt")) or 0

	local function ensureShieldPulseOverlay(): boolean
		if shieldPulseGui and shieldPulseGui.Parent then
			return true
		end
		local pGui = localPlayer:FindFirstChild("PlayerGui")
		if not pGui then
			return false
		end
		local existing = pGui:FindFirstChild("WODArmorShieldPulseGui")
		if existing then
			existing:Destroy()
		end
		table.clear(shieldEdgeBars)

		local sg = Instance.new("ScreenGui")
		sg.Name = "WODArmorShieldPulseGui"
		sg.IgnoreGuiInset = true
		sg.ResetOnSpawn = false
		sg.DisplayOrder = -2
		sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		sg.Parent = pGui

		local borderFrame = Instance.new("Frame")
		borderFrame.Name = "ShieldPerimeterFrame"
		borderFrame.Size = UDim2.fromScale(1, 1)
		borderFrame.BackgroundTransparency = 1
		borderFrame.Active = false
		borderFrame.Parent = sg

		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(72, 238, 255)
		stroke.Thickness = 3
		stroke.Transparency = 1
		stroke.Parent = borderFrame
		shieldBorderStroke = stroke

		local edgeSpecs = {
			{ name = "TopEdge", pos = UDim2.fromScale(0, 0), sz = UDim2.new(1, 0, 0, 42), rot = 90 },
			{ name = "BottomEdge", pos = UDim2.new(0, 0, 1, -42), sz = UDim2.new(1, 0, 0, 42), rot = 270 },
			{ name = "LeftEdge", pos = UDim2.fromScale(0, 0), sz = UDim2.new(0, 42, 1, 0), rot = 0 },
			{ name = "RightEdge", pos = UDim2.new(1, -42, 0, 0), sz = UDim2.new(0, 42, 1, 0), rot = 180 },
		}

		for _, spec in ipairs(edgeSpecs) do
			local bar = Instance.new("Frame")
			bar.Name = spec.name
			bar.Position = spec.pos
			bar.Size = spec.sz
			bar.BorderSizePixel = 0
			bar.BackgroundColor3 = Color3.fromRGB(52, 226, 255)
			bar.BackgroundTransparency = 1
			bar.Active = false
			bar.Parent = sg

			local grad = Instance.new("UIGradient")
			grad.Rotation = spec.rot
			grad.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.0),
				NumberSequenceKeypoint.new(0.55, 0.45),
				NumberSequenceKeypoint.new(1, 1.0),
			})
			grad.Parent = bar
			table.insert(shieldEdgeBars, bar)
		end

		shieldPulseGui = sg
		return true
	end

	local function triggerArmorShieldCyanEdgePulse()
		local now = os.clock()
		if (now - lastShieldPulseAt) < 0.14 then
			return
		end
		if
			localPlayer:GetAttribute("InCommandLobby") == true
			or localPlayer:GetAttribute("HomeMenuActive") == true
			or localPlayer:GetAttribute("StoryCutscenePlaying") == true
			or localPlayer:GetAttribute("StoryMoviePlaying") == true
		then
			return
		end
		local char = localPlayer.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 then
			return
		end
		if not ensureShieldPulseOverlay() then
			return
		end
		lastShieldPulseAt = now

		local hasArmorVest = (tonumber(localPlayer:GetAttribute("VestDamageReduction")) or 0) > 0
			or tostring(localPlayer:GetAttribute("EquippedArmorVest") or "") ~= ""
		local peakTrans = if hasArmorVest then 0.44 else 0.56
		local fadeInfo = TweenInfo.new(0.36, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)

		for _, bar in ipairs(shieldEdgeBars) do
			bar.BackgroundTransparency = peakTrans
			TweenService:Create(bar, fadeInfo, {
				BackgroundTransparency = 1.0,
			}):Play()
		end
		if shieldBorderStroke then
			shieldBorderStroke.Transparency = if hasArmorVest then 0.22 else 0.38
			TweenService:Create(shieldBorderStroke, fadeInfo, {
				Transparency = 1.0,
			}):Play()
		end

		local sfxScale = tonumber(localPlayer:GetAttribute("SFXVolume")) or 1.0
		if sfxScale > 0.001 then
			local ping = Instance.new("Sound")
			ping.Name = "WODArmorShieldDeflectSFX"
			ping.SoundId = "rbxasset://sounds/electronicpingshort.wav"
			ping.Volume = 0.13 * sfxScale
			ping.PlaybackSpeed = 1.92
			local grp = SoundService:FindFirstChild("WODClientSFXGroup")
			if grp and grp:IsA("SoundGroup") then
				ping.SoundGroup = grp
			end
			ping.Parent = SoundService
			ping:Play()
			Debris:AddItem(ping, 0.35)
		end
	end

	local function onShieldAttributeChanged()
		local cur = tonumber(localPlayer:GetAttribute("PlayerShield"))
			or tonumber(localPlayer:GetAttribute("DefenderShield"))
		if cur == nil then
			return
		end
		if lastKnownPlayerShield ~= nil and cur < (lastKnownPlayerShield - 0.1) then
			triggerArmorShieldCyanEdgePulse()
		end
		lastKnownPlayerShield = cur
	end

	localPlayer:GetAttributeChangedSignal("PlayerShield"):Connect(onShieldAttributeChanged)
	localPlayer:GetAttributeChangedSignal("DefenderShield"):Connect(onShieldAttributeChanged)
	localPlayer:GetAttributeChangedSignal("LastShieldAbsorbAt"):Connect(function()
		local stamp = tonumber(localPlayer:GetAttribute("LastShieldAbsorbAt")) or 0
		if stamp > lastSeenAbsorbStamp then
			lastSeenAbsorbStamp = stamp
			triggerArmorShieldCyanEdgePulse()
		end
	end)
end)()
end)()

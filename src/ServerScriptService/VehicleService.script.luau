--!strict
--[[
	VehicleService.script.luau
	Server-side vehicle lifecycle, resting wheel-collider physics, ownership validation,
	live 14-vehicle customization & 10-level upgrade integration, instant void rescue,
	anti-upside-down auto-righting, damage/smoke/fire states, safe Pit-Stop / GaragePad
	repairs, and city curb vehicles for World of Destruction (Ironhaven City).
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
local Workspace = game:GetService("Workspace")

local sharedFolder = ReplicatedStorage:WaitForChild("Shared", 10)
if not sharedFolder then
	sharedFolder = Instance.new("Folder")
	sharedFolder.Name = "Shared"
	sharedFolder.Parent = ReplicatedStorage
end

local Palette = require(sharedFolder:WaitForChild("MaterialPalette"))
local VehicleCatalog = require(sharedFolder:WaitForChild("VehicleCatalog"))

-- Optional GameConfig & AvatarCatalog modules
local GameConfig: any = nil
pcall(function()
	local mod = sharedFolder:FindFirstChild("GameConfig")
	if mod and mod:IsA("ModuleScript") then
		GameConfig = require(mod)
	end
end)

local AvatarCatalog: any = nil
pcall(function()
	local mod = sharedFolder:FindFirstChild("AvatarCatalog")
	if mod and mod:IsA("ModuleScript") then
		AvatarCatalog = require(mod)
	end
end)

--------------------------------------------------------------------------------
-- Collision Groups (Round 3 contract)
--------------------------------------------------------------------------------
local function collisionGroupName(key: string): string
	local cfg = if GameConfig then GameConfig.CollisionGroups else nil
	if type(cfg) == "table" then
		local direct = cfg[key]
		if type(direct) == "string" and direct ~= "" then
			return direct
		end
		if string.sub(key, 1, 7) == "PlayerT" then
			local prefix = cfg.PlayerTierPrefix or cfg.PlayerPrefix
			if type(prefix) == "string" and prefix ~= "" then
				return prefix .. string.sub(key, 8)
			end
		end
	end
	return key
end

local function isCollisionGroupRegistered(name: string): boolean
	local ok, registered = pcall(function()
		return PhysicsService:IsCollisionGroupRegistered(name)
	end)
	return ok and registered == true
end

local function configureVehicleAndAlienCollisionGroups()
	local alienGroup = collisionGroupName("AlienTarget")
	local trafficGroup = collisionGroupName("Traffic")
	local debrisGroup = collisionGroupName("Debris")
	pcall(function()
		PhysicsService:RegisterCollisionGroup("AlienTarget")
		if alienGroup ~= "AlienTarget" then
			PhysicsService:RegisterCollisionGroup(alienGroup)
		end
		PhysicsService:RegisterCollisionGroup(trafficGroup)
		PhysicsService:RegisterCollisionGroup("Debris")
		if debrisGroup ~= "Debris" then
			PhysicsService:RegisterCollisionGroup(debrisGroup)
		end
		PhysicsService:CollisionGroupSetCollidable(trafficGroup, "Debris", false)
		PhysicsService:CollisionGroupSetCollidable(trafficGroup, debrisGroup, false)
	end)
	for t = 1, 6 do
		local rawTierGroup = "PlayerT" .. tostring(t)
		local tierGroup = collisionGroupName(rawTierGroup)
		pcall(function()
			PhysicsService:RegisterCollisionGroup(rawTierGroup)
			if tierGroup ~= rawTierGroup then
				PhysicsService:RegisterCollisionGroup(tierGroup)
			end
			PhysicsService:CollisionGroupSetCollidable(rawTierGroup, "AlienTarget", false)
			PhysicsService:CollisionGroupSetCollidable(tierGroup, alienGroup, false)
			PhysicsService:CollisionGroupSetCollidable(tierGroup, trafficGroup, false)
			PhysicsService:CollisionGroupSetCollidable(rawTierGroup, "Debris", false)
			PhysicsService:CollisionGroupSetCollidable(rawTierGroup, debrisGroup, false)
			PhysicsService:CollisionGroupSetCollidable(tierGroup, "Debris", false)
			PhysicsService:CollisionGroupSetCollidable(tierGroup, debrisGroup, false)
		end)
	end
end
configureVehicleAndAlienCollisionGroups()

local function setPartCollisionGroup(part: BasePart, groupName: string)
	pcall(function()
		part.CollisionGroup = groupName
	end)
end

local getCachedVehicleBaseParts: ((Model) -> { BasePart })? = nil

local function setModelCollisionGroup(model: Model, groupName: string): boolean
	local resolvedGroup = groupName
	if not isCollisionGroupRegistered(resolvedGroup) then
		-- Graceful fallback if Tier 6 group is not yet registered in PhysicsService
		if resolvedGroup == collisionGroupName("PlayerT6") and isCollisionGroupRegistered(collisionGroupName("PlayerT5")) then
			resolvedGroup = collisionGroupName("PlayerT5")
		else
			return false
		end
	end
	if getCachedVehicleBaseParts then
		local parts = getCachedVehicleBaseParts(model)
		for i = 1, #parts do
			local p = parts[i]
			if p.Parent then
				setPartCollisionGroup(p, resolvedGroup)
			end
		end
	else
		for _, desc in ipairs(model:GetDescendants()) do
			if desc:IsA("BasePart") then
				setPartCollisionGroup(desc, resolvedGroup)
			end
		end
	end
	model:SetAttribute("CollisionGroupName", resolvedGroup)
	return true
end

local function playerTierCollisionGroup(player: Player, model: Model?): string
	local tier = tonumber(player:GetAttribute("SmashPowerTier"))
	if not tier and model then
		tier = tonumber(model:GetAttribute("BaseSmashTier"))
	end
	tier = math.clamp(math.floor(tier or 1), 1, 6)
	if GameConfig and type(GameConfig.GetPlayerCollisionGroup) == "function" then
		local ok, name = pcall(GameConfig.GetPlayerCollisionGroup, tier)
		if ok and type(name) == "string" and name ~= "" then
			return name
		end
	end
	return collisionGroupName("PlayerT" .. tostring(tier))
end

local function applyPlayerVehicleCollisionGroup(player: Player, model: Model, attempt: number?)
	if not model.Parent or not player.Parent then
		return
	end
	if setModelCollisionGroup(model, playerTierCollisionGroup(player, model)) then
		return
	end
	local n = (attempt or 0) + 1
	if n <= 6 then
		task.delay(1.5, applyPlayerVehicleCollisionGroup, player, model, n)
	end
end

local function applyTrafficCollisionGroup(model: Model, attempt: number?)
	if not model.Parent then
		return
	end
	if setModelCollisionGroup(model, collisionGroupName("Traffic")) then
		return
	end
	local n = (attempt or 0) + 1
	if n <= 6 then
		task.delay(1.5, applyTrafficCollisionGroup, model, n)
	end
end

local function isTrafficLikeVehicle(model: Model): boolean
	return model:GetAttribute("IsTraffic") == true
		or CollectionService:HasTag(model, "TrafficVehicle")
		or CollectionService:HasTag(model, "AITrafficVehicle")
		or CollectionService:HasTag(model, "PoliceUnit")
end

--------------------------------------------------------------------------------
-- Folders, RemoteEvents & BindableEvents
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
	if existing and existing:IsA("BindableEvent") then
		return existing
	end
	local be = Instance.new("BindableEvent")
	be.Name = name
	be.Parent = parent
	return be
end

local remotesFolder = ensureFolder(ReplicatedStorage, "Remotes")
local vehiclesFolder = ensureFolder(Workspace, "Vehicles")
local parkedVehiclesFolder = ensureFolder(Workspace, "ParkedVehicles")
local serverEventsFolder = ensureFolder(ServerStorage, "Events")

-- Core RemoteEvents
local VehicleEnteredRemote = ensureRemoteEvent(remotesFolder, "VehicleEntered")
local VehicleExitedRemote = ensureRemoteEvent(remotesFolder, "VehicleExited")
local SpawnVehicleRemote = ensureRemoteEvent(remotesFolder, "SpawnVehicle")
local RequestSpawnVehicleRemote = ensureRemoteEvent(remotesFolder, "RequestSpawnVehicle")
local SummonVehicleRemote = ensureRemoteEvent(remotesFolder, "SummonVehicle")
local RepairVehicleRemote = ensureRemoteEvent(remotesFolder, "RepairVehicle")
local EnterNearestVehicleRemote = ensureRemoteEvent(remotesFolder, "EnterNearestVehicle")
local ToggleHeadlightsRemote = ensureRemoteEvent(remotesFolder, "ToggleHeadlights")
local VehicleDamageRemote = ensureRemoteEvent(remotesFolder, "VehicleDamage")
local VehicleVFXRemote = ensureRemoteEvent(remotesFolder, "VehicleVFX")
local NotificationRemote = ensureRemoteEvent(remotesFolder, "Notification")
local OpenSpeedShopRemote = ensureRemoteEvent(remotesFolder, "OpenSpeedShop")
local ExplosionEffectRemote = ensureRemoteEvent(remotesFolder, "ExplosionEffect")
local WeaponFXBroadcastRemote = ensureRemoteEvent(remotesFolder, "WeaponFXBroadcast")

-- Server BindableEvents (including VehicleSpawnRequestEvent alias from GarageAndShopService)
local DamageVehicleBindable = ensureBindableEvent(ServerStorage, "DamageVehicleEvent")
local SpawnPlayerVehicleBindable = ensureBindableEvent(ServerStorage, "SpawnPlayerVehicleEvent")
local VehicleSpawnRequestBindable = ensureBindableEvent(ServerStorage, "VehicleSpawnRequestEvent")
local DeploySquadVehicleNearPlayerBindable = ensureBindableEvent(ServerStorage, "DeploySquadVehicleNearPlayer")
local UpdatePlayerDataBindable = ensureBindableEvent(ServerStorage, "UpdatePlayerDataEvent")
local RepairPlayerVehicleBindable = ensureBindableEvent(ServerStorage, "RepairPlayerVehicleEvent")
local DestructionBindable = ensureBindableEvent(ServerStorage, "DestructionEvent")
local AlienWeaponDamageBindable = ensureBindableEvent(ServerStorage, "AlienWeaponDamageBindable")
local RoamingAlienDamageBindable = ensureBindableEvent(ServerStorage, "RoamingAlienDamageBindable")
local EvacuateVehicleToSafeShelterBindable = ensureBindableEvent(ServerScriptService, "EvacuateVehicleToSafeShelter")

local FolderDamageVehicleBindable = ensureBindableEvent(serverEventsFolder, "DamageVehicleEvent")
local FolderSpawnPlayerVehicleBindable = ensureBindableEvent(serverEventsFolder, "SpawnPlayerVehicleEvent")
local FolderVehicleSpawnRequestBindable = ensureBindableEvent(serverEventsFolder, "VehicleSpawnRequestEvent")
local FolderDeploySquadVehicleNearPlayerBindable = ensureBindableEvent(serverEventsFolder, "DeploySquadVehicleNearPlayer")

--------------------------------------------------------------------------------
-- State & Constants
--------------------------------------------------------------------------------
local playerVehicles: { [number]: Model } = {}
local hookedVehicles: { [Model]: { RBXScriptConnection } } = {}
local lastMechanicHealAt: { [number]: number } = {}
local lastSummonAt: { [number]: number } = {}
local lastHotSwapAt: { [number]: number } = {}
local lastHotSwapType: { [number]: string } = {}
local lastHotSwapAutoSit: { [number]: boolean } = {}
local initialJoinSpawnComplete: { [number]: boolean } = {}
local initialJoinCompletedAt: { [number]: number } = {}
local lastExplicitVehicleActionAt: { [number]: number } = {}
local lastLockedWarnAt: { [number]: number } = {}
local lastVehicleExitAt: { [number]: number } = {}
local lastDamageAt: { [Model]: number } = {}
local lastBossKnockbackAt: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local flippedSinceByVehicle: { [Model]: number } = {}
local lastUpgradesStamp: { [Model]: { UserId: number, At: number } } = setmetatable({}, { __mode = "k" }) :: any

local MECHANIC_HEAL_RADIUS = (GameConfig and GameConfig.City and GameConfig.City.MechanicHealRadius) or 28
local MECHANIC_COOLDOWN = (GameConfig and GameConfig.City and GameConfig.City.RepairCooldown) or 4.5
local VOID_RESCUE_THRESHOLD_Y = -3.0
local PROACTIVE_RIGHTING_UP_Y = 0.616         -- cos(52 deg): proactive server self-righting torque threshold
local FLIP_UPVECTOR_THRESHOLD = 0.38          -- inverted / deeply rolled threshold
local FLIP_AUTORIGHT_DELAY_UNOCCUPIED = 0.52  -- < 0.65s automatic flip recovery on unoccupied cars
local FLIP_AUTORIGHT_DELAY_OCCUPIED = 0.62    -- < 0.65s server backup behind client's 0.36s smooth slerp

local RESTING_WHEEL_PROPS = PhysicalProperties.new(0.7, 0.85, 0.05, 100, 100)

--------------------------------------------------------------------------------
-- Zero-Lag Event-Driven World Caches & Per-Vehicle Part Cache Registry
--------------------------------------------------------------------------------
local SERVER_BRAKE_IDLE_COLOR = Color3.fromRGB(182, 26, 34)
local SERVER_BRAKE_HOT_COLOR = Color3.fromRGB(255, 58, 58)
local SERVER_REVERSE_HOT_COLOR = Color3.fromRGB(248, 252, 255)

local SERVER_BRAKE_PART_NAMES: { [string]: boolean } = {
	TaillightL = true,
	TaillightR = true,
	TaillightCenterBar = true,
	TaillightBar = true,
	TaillightInnerBarL = true,
	TaillightInnerBarR = true,
	ThirdBrakeLight = true,
	TaillightClusterL = true,
	TaillightClusterR = true,
}

type ServerBrakeLampEntry = {
	Part: BasePart,
	Light: PointLight?,
	RestTransparency: number,
}

type ServerReverseLampEntry = {
	Part: BasePart,
	Light: PointLight?,
	RestMaterial: Enum.Material,
	RestColor: Color3,
	RestTransparency: number,
}

type ServerVehiclePartCache = {
	Dirty: boolean,
	ConnsBound: boolean,
	Conns: { RBXScriptConnection },
	BaseParts: { BasePart },
	BodyPaintParts: { BasePart },
	Joints: { Instance },
	WheelColliders: { BasePart },
	Headlights: { { Part: BasePart, Spot: SpotLight? } },
	HeadlightPools: { SpotLight },
	BrakeLamps: { ServerBrakeLampEntry },
	ReverseLamps: { ServerReverseLampEntry },
	NitroFlames: { ParticleEmitter },
	NitroLights: { PointLight },
	DriftSmokes: { ParticleEmitter },
	SkidTrails: { Trail },
	DamageEmitters: { ParticleEmitter },
}

local serverVehicleCaches: { [Model]: ServerVehiclePartCache } = setmetatable({}, { __mode = "k" }) :: any

local function getOrBuildServerVehicleCache(model: Model): ServerVehiclePartCache
	local entry = serverVehicleCaches[model]
	if not entry then
		entry = {
			Dirty = true,
			ConnsBound = false,
			Conns = {},
			BaseParts = {},
			BodyPaintParts = {},
			Joints = {},
			WheelColliders = {},
			Headlights = {},
			HeadlightPools = {},
			BrakeLamps = {},
			ReverseLamps = {},
			NitroFlames = {},
			NitroLights = {},
			DriftSmokes = {},
			SkidTrails = {},
			DamageEmitters = {},
		}
		serverVehicleCaches[model] = entry
	end

	if not entry.ConnsBound then
		entry.ConnsBound = true
		table.insert(
			entry.Conns,
			model.DescendantAdded:Connect(function()
				entry.Dirty = true
			end)
		)
		table.insert(
			entry.Conns,
			model.DescendantRemoving:Connect(function()
				entry.Dirty = true
			end)
		)
		table.insert(
			entry.Conns,
			model.AncestryChanged:Connect(function(_, parent)
				if not parent then
					for i = 1, #entry.Conns do
						entry.Conns[i]:Disconnect()
					end
					table.clear(entry.Conns)
					serverVehicleCaches[model] = nil
				end
			end)
		)
	end

	if not entry.Dirty then
		return entry
	end

	table.clear(entry.BaseParts)
	table.clear(entry.BodyPaintParts)
	table.clear(entry.Joints)
	table.clear(entry.WheelColliders)
	table.clear(entry.Headlights)
	table.clear(entry.HeadlightPools)
	table.clear(entry.BrakeLamps)
	table.clear(entry.ReverseLamps)
	table.clear(entry.NitroFlames)
	table.clear(entry.NitroLights)
	table.clear(entry.DriftSmokes)
	table.clear(entry.SkidTrails)
	table.clear(entry.DamageEmitters)

	local chassis = model.PrimaryPart or (model:FindFirstChild("Chassis") :: BasePart?)
	local descendants = model:GetDescendants()
	for i = 1, #descendants do
		local desc = descendants[i]
		if desc:IsA("BasePart") then
			table.insert(entry.BaseParts, desc)
			if desc:GetAttribute("BodyPaint") == true then
				table.insert(entry.BodyPaintParts, desc)
			end
			local dName = desc.Name
			if string.sub(dName, 1, 14) == "WheelCollider_" then
				table.insert(entry.WheelColliders, desc)
			elseif dName == "HeadlightL" or dName == "HeadlightR" then
				table.insert(entry.Headlights, {
					Part = desc,
					Spot = desc:FindFirstChildOfClass("SpotLight"),
				})
			elseif SERVER_BRAKE_PART_NAMES[dName] then
				table.insert(entry.BrakeLamps, {
					Part = desc,
					Light = desc:FindFirstChildOfClass("PointLight"),
					RestTransparency = math.clamp(desc.Transparency, 0, 0.25),
				})
			elseif dName == "ReverseLightL" or dName == "ReverseLightR" then
				table.insert(entry.ReverseLamps, {
					Part = desc,
					Light = desc:FindFirstChildOfClass("PointLight"),
					RestMaterial = if desc.Material == Enum.Material.Neon then Enum.Material.Glass else desc.Material,
					RestColor = if desc.Color == SERVER_REVERSE_HOT_COLOR then Color3.fromRGB(214, 222, 232) else desc.Color,
					RestTransparency = if desc.Transparency < 0.05 then 0.20 else desc.Transparency,
				})
			end
		elseif desc:IsA("JointInstance") or desc:IsA("WeldConstraint") then
			table.insert(entry.Joints, desc)
		elseif desc:IsA("Attachment") and desc.Parent == chassis then
			local aName = desc.Name
			if aName == "HeadlightPoolAttachmentL" or aName == "HeadlightPoolAttachmentR" then
				local pool = desc:FindFirstChildOfClass("SpotLight")
				if pool then
					table.insert(entry.HeadlightPools, pool)
				end
			elseif aName == "ExhaustAttachmentL" or aName == "ExhaustAttachmentR" then
				local flame = desc:FindFirstChild("NitroFlame")
				if flame and flame:IsA("ParticleEmitter") then
					table.insert(entry.NitroFlames, flame)
				end
				local nLight = desc:FindFirstChild("NitroExhaustLight") :: PointLight?
				if not nLight then
					local created = Instance.new("PointLight")
					created.Name = "NitroExhaustLight"
					created.Color = Color3.fromRGB(72, 168, 255)
					created.Brightness = 2.4
					created.Range = 11
					created.Shadows = false
					created.Enabled = false
					created.Parent = desc
					nLight = created
				end
				table.insert(entry.NitroLights, nLight :: PointLight)
			elseif aName == "DriftAttachmentL" or aName == "DriftAttachmentR" then
				local smoke = desc:FindFirstChild("DriftSmoke")
				if smoke and smoke:IsA("ParticleEmitter") then
					table.insert(entry.DriftSmokes, smoke)
				end
			end
		elseif desc:IsA("Trail") and desc.Parent == chassis then
			if desc.Name == "SkidTrailL" or desc.Name == "SkidTrailR" then
				table.insert(entry.SkidTrails, desc)
			end
		elseif desc:IsA("ParticleEmitter") then
			if desc.Name == "DamageSmoke" or desc.Name == "DamageFire" then
				table.insert(entry.DamageEmitters, desc)
			end
		end
	end

	entry.Dirty = false
	return entry
end

getCachedVehicleBaseParts = function(model: Model): { BasePart }
	return getOrBuildServerVehicleCache(model).BaseParts
end

local function setServerVehicleVFXState(model: Model, kind: string, isOn: boolean)
	if not model or not model.Parent then
		return
	end
	local cache = getOrBuildServerVehicleCache(model)
	if kind == "Nitro" then
		for i = 1, #cache.NitroFlames do
			local em = cache.NitroFlames[i]
			if em.Parent then
				em.Enabled = isOn
			end
		end
		for i = 1, #cache.NitroLights do
			local lt = cache.NitroLights[i]
			if lt.Parent then
				lt.Enabled = isOn
			end
		end
	elseif kind == "Drift" then
		for i = 1, #cache.DriftSmokes do
			local em = cache.DriftSmokes[i]
			if em.Parent then
				em.Enabled = isOn
			end
		end
		for i = 1, #cache.SkidTrails do
			local tr = cache.SkidTrails[i]
			if tr.Parent then
				tr.Enabled = isOn
			end
		end
	elseif kind == "Brake" then
		for i = 1, #cache.BrakeLamps do
			local bl = cache.BrakeLamps[i]
			if bl.Part.Parent then
				bl.Part.Material = Enum.Material.Neon
				bl.Part.Color = if isOn then SERVER_BRAKE_HOT_COLOR else SERVER_BRAKE_IDLE_COLOR
				bl.Part.Transparency = if isOn then 0 else bl.RestTransparency
			end
			if bl.Light and bl.Light.Parent then
				bl.Light.Enabled = true
				bl.Light.Color = if isOn then SERVER_BRAKE_HOT_COLOR else SERVER_BRAKE_IDLE_COLOR
				bl.Light.Brightness = if isOn then 2.6 else 0.65
				bl.Light.Range = if isOn then 12 else 6
			end
		end
	elseif kind == "Reverse" then
		for i = 1, #cache.ReverseLamps do
			local rl = cache.ReverseLamps[i]
			if rl.Part.Parent then
				rl.Part.Material = if isOn then Enum.Material.Neon else rl.RestMaterial
				rl.Part.Color = if isOn then SERVER_REVERSE_HOT_COLOR else rl.RestColor
				rl.Part.Transparency = if isOn then 0 else rl.RestTransparency
			end
			if rl.Light and rl.Light.Parent then
				rl.Light.Enabled = isOn
			end
		end
	end
end

local function resetServerVehicleVFX(model: Model)
	if not model or not model.Parent then
		return
	end
	setServerVehicleVFXState(model, "Nitro", false)
	setServerVehicleVFXState(model, "Drift", false)
	setServerVehicleVFXState(model, "Brake", false)
	setServerVehicleVFXState(model, "Reverse", false)
end

-- Event-cached AlienMonster models + weak-key root BasePart lookup (zero GetTagged in 10 Hz Heartbeat!)
local cachedServerAliens: { Model } = {}
local cachedServerAlienIndex: { [Model]: number } = {}
local cachedAlienRootByModel: { [Model]: BasePart } = setmetatable({}, { __mode = "k" }) :: any

local function addCachedServerAlien(inst: Instance)
	if not inst:IsA("Model") or cachedServerAlienIndex[inst] ~= nil then
		return
	end
	table.insert(cachedServerAliens, inst)
	cachedServerAlienIndex[inst] = #cachedServerAliens
end

local function removeCachedServerAlien(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	cachedAlienRootByModel[inst] = nil
	local idx = cachedServerAlienIndex[inst]
	if not idx then
		return
	end
	local lastIdx = #cachedServerAliens
	if idx ~= lastIdx then
		local moved = cachedServerAliens[lastIdx]
		cachedServerAliens[idx] = moved
		cachedServerAlienIndex[moved] = idx
	end
	cachedServerAliens[lastIdx] = nil
	cachedServerAlienIndex[inst] = nil
end

for _, inst in ipairs(CollectionService:GetTagged("AlienMonster")) do
	addCachedServerAlien(inst)
end
CollectionService:GetInstanceAddedSignal("AlienMonster"):Connect(addCachedServerAlien)
CollectionService:GetInstanceRemovedSignal("AlienMonster"):Connect(removeCachedServerAlien)

local function resolveCachedServerAlienRoot(alien: Model): BasePart?
	local cached = cachedAlienRootByModel[alien]
	if cached and cached.Parent then
		return cached
	end
	local root = alien.PrimaryPart
		or (alien:FindFirstChild("HumanoidRootPart") :: BasePart?)
		or (alien:FindFirstChild("UpperTorso") :: BasePart?)
		or alien:FindFirstChildWhichIsA("BasePart")
	if root then
		cachedAlienRootByModel[alien] = root
	end
	return root
end

-- Event-cached MechanicSpot / GaragePad / PitStop instances (zero GetTagged in Heartbeat!)
local cachedServicePadList: { Instance } = {}
local cachedServicePadRefCounts: { [Instance]: number } = {}
local cachedServicePadIndex: { [Instance]: number } = {}

local function addCachedServicePad(inst: Instance)
	local count = (cachedServicePadRefCounts[inst] or 0) + 1
	cachedServicePadRefCounts[inst] = count
	if cachedServicePadIndex[inst] == nil then
		table.insert(cachedServicePadList, inst)
		cachedServicePadIndex[inst] = #cachedServicePadList
	end
end

local function removeCachedServicePad(inst: Instance)
	local count = (cachedServicePadRefCounts[inst] or 0) - 1
	if count > 0 then
		cachedServicePadRefCounts[inst] = count
		return
	end
	cachedServicePadRefCounts[inst] = nil
	local idx = cachedServicePadIndex[inst]
	if not idx then
		return
	end
	local lastIdx = #cachedServicePadList
	if idx ~= lastIdx then
		local moved = cachedServicePadList[lastIdx]
		cachedServicePadList[idx] = moved
		cachedServicePadIndex[moved] = idx
	end
	cachedServicePadList[lastIdx] = nil
	cachedServicePadIndex[inst] = nil
end

for _, padTag in ipairs({ "MechanicSpot", "GaragePad", "PitStop" }) do
	for _, inst in ipairs(CollectionService:GetTagged(padTag)) do
		addCachedServicePad(inst)
	end
	CollectionService:GetInstanceAddedSignal(padTag):Connect(addCachedServicePad)
	CollectionService:GetInstanceRemovedSignal(padTag):Connect(removeCachedServicePad)
end

-- Event-cached Vehicle models for instant EnterNearestVehicle lookup
local cachedServerVehicles: { Model } = {}
local cachedServerVehicleIndex: { [Model]: number } = {}

local function addCachedServerVehicle(inst: Instance)
	if not inst:IsA("Model") or cachedServerVehicleIndex[inst] ~= nil then
		return
	end
	table.insert(cachedServerVehicles, inst)
	cachedServerVehicleIndex[inst] = #cachedServerVehicles
end

local function removeCachedServerVehicle(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	local idx = cachedServerVehicleIndex[inst]
	if not idx then
		return
	end
	local lastIdx = #cachedServerVehicles
	if idx ~= lastIdx then
		local moved = cachedServerVehicles[lastIdx]
		cachedServerVehicles[idx] = moved
		cachedServerVehicleIndex[moved] = idx
	end
	cachedServerVehicles[lastIdx] = nil
	cachedServerVehicleIndex[inst] = nil
end

for _, inst in ipairs(CollectionService:GetTagged("Vehicle")) do
	addCachedServerVehicle(inst)
end
CollectionService:GetInstanceAddedSignal("Vehicle"):Connect(addCachedServerVehicle)
CollectionService:GetInstanceRemovedSignal("Vehicle"):Connect(removeCachedServerVehicle)

-- Default Mechanic & Pit-Stop service bay coordinates in Ironhaven City
local DEFAULT_MECHANIC_SPOTS: { { Name: string, Position: Vector3 } } = {
	{ Name = "Central Plaza Mechanic Garage", Position = Vector3.new(-52, 2, -22) },
	{ Name = "West Midtown Service Bay", Position = Vector3.new(-180, 2, 0) },
	{ Name = "North Gas & Service Bay", Position = Vector3.new(-44, 2, -360) },
}

-- HQ Command Lobby Plaza on-foot spawn facing -Z + outer HQ Vehicle Bay parking slots (clear of walking booths and Z = 0.5 Squad Booths!)
local HQ_ON_FOOT_SPAWN_POS = Vector3.new(0, 3.2, 26)
local HQ_ON_FOOT_LOOK_TARGET = Vector3.new(0, 3.2, -20)
local HQ_VEHICLE_BAY_PRIMARY_CF = CFrame.lookAt(Vector3.new(22.5, 2.5, -14.0), Vector3.new(22.5, 2.5, -52.0))
local HQ_VEHICLE_BAY_SLOTS: { Vector3 } = {
	Vector3.new(22.5, 2.5, -14.0),
	Vector3.new(-22.5, 2.5, -14.0),
	Vector3.new(22.5, 2.5, -26.0),
	Vector3.new(-22.5, 2.5, -26.0),
	Vector3.new(22.5, 2.5, -20.0),
	Vector3.new(-22.5, 2.5, -20.0),
}

-- Staggered HQ Command Lobby Plaza player spawn slots (primary slot at (0, y, 26) facing -Z)
local PLAZA_SPAWN_SLOTS: { Vector3 } = {
	Vector3.new(0, 0, 26),
	Vector3.new(0, 0, 38),
	Vector3.new(-8, 0, 26),
	Vector3.new(8, 0, 26),
	Vector3.new(-8, 0, 38),
	Vector3.new(8, 0, 38),
	Vector3.new(0, 0, 50),
	Vector3.new(-8, 0, 50),
}

-- Street-curb vehicles: Tier-1 Compact loaners around Central Plaza + locked district showcase rigs
-- (ownership is strictly verified on seat entry so players cannot hijack unowned endgame cars!)
local PARKED_SPAWN_SPOTS: { { Archetype: string, Position: Vector3, YawDeg: number, PaintIndex: number?, Showcase: boolean? } } = {
	{ Archetype = "Compact", Position = Vector3.new(34, 0, 48), YawDeg = 15, PaintIndex = 2 },
	{ Archetype = "Compact", Position = Vector3.new(24, 0, 66), YawDeg = -90, PaintIndex = 3 },
	{ Archetype = "Compact", Position = Vector3.new(76, 0, 42), YawDeg = 0, PaintIndex = 4 },
	{ Archetype = "Compact", Position = Vector3.new(-76, 0, 42), YawDeg = 0, PaintIndex = 1 },
	{ Archetype = "Compact", Position = Vector3.new(104, 0, 22), YawDeg = 180, PaintIndex = 9 },
	{ Archetype = "Compact", Position = Vector3.new(-104, 0, -22), YawDeg = 0, PaintIndex = 15 },
	-- District showcase vehicles (locked unless player unlocked them in the Garage!)
	{ Archetype = "Sports", Position = Vector3.new(164, 0, -158), YawDeg = -35, PaintIndex = 6, Showcase = true },
	{ Archetype = "MonsterTruck", Position = Vector3.new(-254, 0, 24), YawDeg = 0, PaintIndex = 7, Showcase = true },
	{ Archetype = "Bulldozer", Position = Vector3.new(-254, 0, -155), YawDeg = 0, PaintIndex = 3, Showcase = true },
	{ Archetype = "ApexLeviathan", Position = Vector3.new(254, 0, -155), YawDeg = 180, PaintIndex = 13, Showcase = true },
}

local PRETTY_VEHICLE_NAMES: { [string]: string } = {
	Compact = "Ironhaven Turbo Hatch",
	Sedan = "Street Bruiser V6",
	Muscle = "Tempest V8 Muscle",
	Rally = "Frostbite AWD Rally",
	SUV = "Sentinel 4x4 Armored",
	Pickup = "Tundra Rammer 6x6",
	Sports = "Vortex GT Hypercar",
	Van = "Vaultbreaker Heavy Rig",
	MonsterTruck = "Glacier XL Monster",
	SemiTruck = "Colossal Wedge Semi",
	DumpTruck = "Quarry Titan Hauler",
	Bulldozer = "Goliath Tracked Dozer",
	WreckerCrane = "Ironclad Siege Wrecker",
	ApexLeviathan = "Leviathan Twin-Track",
	CyberHover = "Cyber Hover-Interceptor",
	PhantomBuggy = "Phantom Stealth Striker",
	GoldenDozer = "Sovereign 24K Siege Dozer",
	AlienMechAPC = "Xeno-Tech Dreadnought APC",
	ValkyrieBuggy = "Valkyrie Recon Buggy",
	InterceptorAPC = "Vanguard 6x6 Tactical APC",
	CryoHalftrack = "Frostbite Armored Halftrack",
	RailgunTank = "Aegis Twin-Rail Battle Tank",
	NebulaHypercar = "Nebula Plasma Hypercar",
	OverlordCrawler = "Overlord Siege Crawler",
}

type ExoticCombatStatSpec = {
	TopSpeed: number,
	MaxHealth: number,
	Tier: number,
	Acceleration: number,
	RamMultiplier: number,
	NitroCapacity: number,
	BuiltInAutoTurret: boolean,
	TurretFireRateMult: number,
	TurretDamageMult: number,
	TurretRangeBonus: number,
}

local ROBUX_EXOTIC_FALLBACK_STATS: { [string]: ExoticCombatStatSpec } = {
	CyberHover = {
		TopSpeed = 172,
		MaxHealth = 1450,
		Tier = 5,
		Acceleration = 56,
		RamMultiplier = 3.95,
		NitroCapacity = 6.2,
		BuiltInAutoTurret = true,
		TurretFireRateMult = 1.65,
		TurretDamageMult = 1.35,
		TurretRangeBonus = 22,
	},
	PhantomBuggy = {
		TopSpeed = 184,
		MaxHealth = 1650,
		Tier = 5,
		Acceleration = 60,
		RamMultiplier = 4.20,
		NitroCapacity = 6.6,
		BuiltInAutoTurret = true,
		TurretFireRateMult = 1.30,
		TurretDamageMult = 1.25,
		TurretRangeBonus = 16,
	},
	GoldenDozer = {
		TopSpeed = 142,
		MaxHealth = 2600,
		Tier = 6,
		Acceleration = 46,
		RamMultiplier = 5.85,
		NitroCapacity = 6.0,
		BuiltInAutoTurret = true,
		TurretFireRateMult = 1.25,
		TurretDamageMult = 1.35,
		TurretRangeBonus = 14,
	},
	AlienMechAPC = {
		TopSpeed = 156,
		MaxHealth = 3200,
		Tier = 6,
		Acceleration = 50,
		RamMultiplier = 6.25,
		NitroCapacity = 6.5,
		BuiltInAutoTurret = true,
		TurretFireRateMult = 1.55,
		TurretDamageMult = 1.50,
		TurretRangeBonus = 26,
	},
	ValkyrieBuggy = {
		TopSpeed = 168,
		MaxHealth = 1550,
		Tier = 5,
		Acceleration = 54,
		RamMultiplier = 4.10,
		NitroCapacity = 5.8,
		BuiltInAutoTurret = true,
		TurretFireRateMult = 1.25,
		TurretDamageMult = 1.20,
		TurretRangeBonus = 16,
	},
	InterceptorAPC = {
		TopSpeed = 152,
		MaxHealth = 2100,
		Tier = 5,
		Acceleration = 48,
		RamMultiplier = 4.55,
		NitroCapacity = 5.9,
		BuiltInAutoTurret = true,
		TurretFireRateMult = 1.25,
		TurretDamageMult = 1.30,
		TurretRangeBonus = 18,
	},
	CryoHalftrack = {
		TopSpeed = 146,
		MaxHealth = 2350,
		Tier = 5,
		Acceleration = 46,
		RamMultiplier = 4.85,
		NitroCapacity = 6.0,
		BuiltInAutoTurret = true,
		TurretFireRateMult = 1.30,
		TurretDamageMult = 1.30,
		TurretRangeBonus = 20,
	},
	RailgunTank = {
		TopSpeed = 140,
		MaxHealth = 2850,
		Tier = 6,
		Acceleration = 45,
		RamMultiplier = 5.45,
		NitroCapacity = 6.2,
		BuiltInAutoTurret = true,
		TurretFireRateMult = 1.25,
		TurretDamageMult = 1.40,
		TurretRangeBonus = 24,
	},
	NebulaHypercar = {
		TopSpeed = 192,
		MaxHealth = 1950,
		Tier = 6,
		Acceleration = 64,
		RamMultiplier = 5.15,
		NitroCapacity = 6.8,
		BuiltInAutoTurret = true,
		TurretFireRateMult = 1.45,
		TurretDamageMult = 1.35,
		TurretRangeBonus = 22,
	},
	OverlordCrawler = {
		TopSpeed = 148,
		MaxHealth = 3600,
		Tier = 6,
		Acceleration = 48,
		RamMultiplier = 6.80,
		NitroCapacity = 6.8,
		BuiltInAutoTurret = true,
		TurretFireRateMult = 1.50,
		TurretDamageMult = 1.55,
		TurretRangeBonus = 28,
	},
}

local function resolveAuthoritativeVehicleStats(
	archetypeId: string,
	cfg: VehicleCatalog.VehicleArchetypeConfig
): (number, number, number, number, number, number, ExoticCombatStatSpec?)
	local resolved = VehicleCatalog.ResolveArchetypeId(archetypeId)
	local gcEntry: any = nil
	if GameConfig then
		if type(GameConfig.Vehicles) == "table" and GameConfig.Vehicles[resolved] then
			gcEntry = GameConfig.Vehicles[resolved]
		elseif type(GameConfig.RobuxVehicles) == "table" and GameConfig.RobuxVehicles[resolved] then
			gcEntry = GameConfig.RobuxVehicles[resolved]
		end
	end
	local exoticSpec = ROBUX_EXOTIC_FALLBACK_STATS[resolved]

	local baseSpeed = tonumber(gcEntry and (gcEntry.MaxSpeed or gcEntry.TopSpeed))
		or (exoticSpec and exoticSpec.TopSpeed)
		or cfg.MaxSpeed
	local baseAccel = tonumber(gcEntry and (gcEntry.Acceleration or gcEntry.Accel))
		or (exoticSpec and exoticSpec.Acceleration)
		or cfg.Acceleration
	local baseMaxHealth = tonumber(gcEntry and (gcEntry.MaxHealth or gcEntry.Health))
		or (exoticSpec and exoticSpec.MaxHealth)
		or cfg.MaxHealth
	local baseTier = math.clamp(
		math.floor(
			tonumber(gcEntry and (gcEntry.BaseSmashTier or gcEntry.SmashTier or gcEntry.Tier))
				or (exoticSpec and exoticSpec.Tier)
				or cfg.BaseSmashTier
				or 1
		),
		1,
		6
	)
	local baseRamMult = tonumber(gcEntry and (gcEntry.SmashPower or gcEntry.DamageMultiplier))
		or (exoticSpec and exoticSpec.RamMultiplier)
		or cfg.RamMultiplier
	local baseNitroCap = tonumber(gcEntry and (gcEntry.NitroDuration or gcEntry.BoostDuration))
		or (exoticSpec and exoticSpec.NitroCapacity)
		or cfg.NitroCapacity

	return baseSpeed, baseAccel, baseMaxHealth, baseTier, baseRamMult, baseNitroCap, exoticSpec
end

local function getPrettyVehicleName(archetypeId: string, model: Model?): string
	local resolved = VehicleCatalog.ResolveArchetypeId(archetypeId)
	if PRETTY_VEHICLE_NAMES[resolved] then
		return PRETTY_VEHICLE_NAMES[resolved]
	end
	if model then
		local dn = model:GetAttribute("DisplayName")
		if type(dn) == "string" and dn ~= "" then
			return dn
		end
	end
	return resolved
end

--------------------------------------------------------------------------------
-- Resting Wheel-Collider Toggle & Ground Elevation Sampling
--------------------------------------------------------------------------------
local function setWheelCollidersResting(model: Model, resting: boolean)
	local cache = getOrBuildServerVehicleCache(model)
	if #cache.WheelColliders > 0 then
		for i = 1, #cache.WheelColliders do
			local part = cache.WheelColliders[i]
			if part.Parent then
				if resting then
					part.CustomPhysicalProperties = RESTING_WHEEL_PROPS
					part.CanCollide = true
				else
					part.CanCollide = false
				end
			end
		end
	else
		for _, colName in ipairs(VehicleCatalog.WheelColliderNames) do
			local part = model:FindFirstChild(colName)
			if part and part:IsA("BasePart") then
				if resting then
					part.CustomPhysicalProperties = RESTING_WHEEL_PROPS
					part.CanCollide = true
				else
					part.CanCollide = false
				end
			end
		end
	end
	model:SetAttribute("WheelCollidersResting", resting)
end

-- Measures the exact distance from Chassis center to the lowest wheel/collider/track contact plane
-- so newly spawned vehicles sit flush on the road with zero post-spawn drop, bounce, or grass sink!
local function measureExactServerRideClearance(model: Model, chassis: BasePart, fallbackClearance: number): number
	local cache = getOrBuildServerVehicleCache(model)
	local lowestContact = -fallbackClearance
	local foundContactPart = false
	for i = 1, #cache.BaseParts do
		local desc = cache.BaseParts[i]
		if desc ~= chassis and desc.Parent then
			local dName = desc.Name
			local isColliderOrTrack = (string.sub(dName, 1, 14) == "WheelCollider_")
				or (string.sub(dName, 1, 15) == "TrackBeltBottom")
			local isPrimaryWheel = (not isColliderOrTrack)
				and (string.sub(dName, 1, 5) == "Wheel")
				and (string.find(dName, "_", 1, true) == nil)
			if isColliderOrTrack or isPrimaryWheel then
				local halfH = if desc.Shape == Enum.PartType.Cylinder or isPrimaryWheel
					then (math.max(desc.Size.Y, desc.Size.Z) * 0.5)
					else (desc.Size.Y * 0.5)
				local baseY = tonumber(desc:GetAttribute("BaseY"))
				if baseY == nil then
					local baseC0 = desc:GetAttribute("BaseC0")
					if typeof(baseC0) == "CFrame" then
						baseY = (baseC0 :: CFrame).Position.Y
					else
						baseY = chassis.CFrame:PointToObjectSpace(desc.Position).Y
					end
				end
				local contactY = (baseY :: number) - halfH
				if (not foundContactPart) or contactY < lowestContact then
					lowestContact = contactY
					foundContactPart = true
				end
			end
		end
	end
	if not foundContactPart then
		return fallbackClearance
	end
	return math.max(-lowestContact, chassis.Size.Y * 0.5 + 0.38)
end

local groundRayParams = RaycastParams.new()
groundRayParams.FilterType = Enum.RaycastFilterType.Exclude
groundRayParams.RespectCanCollide = true
groundRayParams.IgnoreWater = true

local EXCLUDED_GROUND_FOLDER_NAMES = {
	"Debris",
	"DebrisFolder",
	"DestructionDebris",
	"VFX",
	"Effects",
	"Coins",
	"Pickups",
	"OnboardingRunwayProps",
	"CommandLobbyBase",
}

local function buildGroundRaycastFilter(ignoreVehicle: Instance?): { Instance }
	local filter: { Instance } = { vehiclesFolder, parkedVehiclesFolder }
	if ignoreVehicle then
		table.insert(filter, ignoreVehicle)
	end
	for _, folderName in ipairs(EXCLUDED_GROUND_FOLDER_NAMES) do
		local found = Workspace:FindFirstChild(folderName)
		if found then
			table.insert(filter, found)
		end
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			table.insert(filter, plr.Character)
		end
	end
	return filter
end

local function probeRoadHitWithFilter(x: number, z: number, startY: number, filter: { Instance }): RaycastResult?
	groundRayParams.FilterDescendantsInstances = filter
	groundRayParams.IgnoreWater = true

	local hit = Workspace:Raycast(Vector3.new(x, startY, z), Vector3.new(0, -(startY + 25), 0), groundRayParams)
	if hit and hit.Normal.Y > 0.35 and hit.Material ~= Enum.Material.Water and hit.Position.Y >= -0.5 then
		return hit
	end
	return nil
end

local function probeRoadHit(x: number, z: number, startY: number, ignoreVehicle: Instance?): RaycastResult?
	return probeRoadHitWithFilter(x, z, startY, buildGroundRaycastFilter(ignoreVehicle))
end

local function probeSingleGroundColumnY(x: number, z: number, refY: number?, filter: { Instance }): number?
	local baseRef = refY or 4
	local startY = math.max(baseRef + 18, 24)
	local hit = probeRoadHitWithFilter(x, z, startY, filter)
	if hit then
		-- Guard against overhead awnings/overpasses if a street-level reference Y was provided
		if refY ~= nil and hit.Position.Y > baseRef + 11 then
			local underHit = probeRoadHitWithFilter(x, z, baseRef + 8, filter)
			if underHit then
				return math.max(underHit.Position.Y, 0.0)
			end
		end
		return math.max(hit.Position.Y, 0.0)
	end
	-- Wide-range fallback for elevated hills/terrain mounds above Y = 24
	local highHit = probeRoadHitWithFilter(x, z, math.max(baseRef + 48, 72), filter)
	if highHit then
		return math.max(highHit.Position.Y, 0.0)
	end
	return nil
end

-- Raycasts downward at ALL 4 wheel corners (+ chassis center) against all world parts + Terrain
-- (IgnoreWater = true, excluding vehicles/debris/characters) and returns maxWheelHitY so NO tire
-- ever sinks into grass lawns, park verges, curbs, or uneven Terrain!
local function sampleFourCornerGroundY(
	centerX: number,
	centerZ: number,
	flatLookOrYaw: Vector3 | number?,
	archetypeId: string?,
	bulkScale: number?,
	refY: number?,
	ignoreVehicle: Instance?
): number
	local flatLook = Vector3.new(0, 0, -1)
	if typeof(flatLookOrYaw) == "Vector3" then
		local horiz = Vector3.new(flatLookOrYaw.X, 0, flatLookOrYaw.Z)
		if horiz.Magnitude >= 0.05 then
			flatLook = horiz.Unit
		end
	elseif type(flatLookOrYaw) == "number" then
		local yawRad = flatLookOrYaw
		flatLook = Vector3.new(-math.sin(yawRad), 0, -math.cos(yawRad))
	end
	local flatRight = flatLook:Cross(Vector3.yAxis)
	if flatRight.Magnitude < 0.05 then
		flatRight = Vector3.xAxis
	else
		flatRight = flatRight.Unit
	end

	local cfg = VehicleCatalog.GetConfig(archetypeId)
	local scale = math.clamp(tonumber(bulkScale) or 1.0, 0.75, 2.0)
	local trackX = (cfg.TrackOffsetX or (cfg.Size.X * 0.48)) * scale
	local wbZ = (cfg.WheelbaseOffsetZ or (cfg.Size.Z * 0.34)) * scale

	local filter = buildGroundRaycastFilter(ignoreVehicle)
	local maxHitY: number? = nil

	local sampleOffsets = {
		{ r = -trackX, f = wbZ },  -- Front-Left wheel corner
		{ r = trackX, f = wbZ },   -- Front-Right wheel corner
		{ r = -trackX, f = -wbZ }, -- Rear-Left wheel corner
		{ r = trackX, f = -wbZ },  -- Rear-Right wheel corner
		{ r = 0, f = 0 },          -- Chassis belly center
	}

	for _, off in ipairs(sampleOffsets) do
		local wx = centerX + flatRight.X * off.r + flatLook.X * off.f
		local wz = centerZ + flatRight.Z * off.r + flatLook.Z * off.f
		local colY = probeSingleGroundColumnY(wx, wz, refY, filter)
		if colY ~= nil and (maxHitY == nil or colY > maxHitY) then
			maxHitY = colY
		end
	end

	if maxHitY ~= nil then
		return math.max(maxHitY, 0.0)
	end
	return 0.5
end

local function sampleSafeRoadGroundY(x: number, z: number, refY: number?, _ignoreWater: boolean?): number
	local filter = buildGroundRaycastFilter(nil)
	local colY = probeSingleGroundColumnY(x, z, refY, filter)
	if colY ~= nil then
		return colY
	end
	return 0.5
end

-- Finds the nearest solid road (X, groundY, Z) when rescuing a vehicle from void or water
local function findNearestSafeRoadLocation(pos: Vector3, archetypeId: string?, bulkScale: number?, flatLook: Vector3?): (number, number, number)
	local direct = probeRoadHit(pos.X, pos.Z, math.max(pos.Y + 48, 96))
	if direct then
		local cornerY = sampleFourCornerGroundY(pos.X, pos.Z, flatLook, archetypeId, bulkScale, direct.Position.Y, nil)
		return pos.X, math.max(direct.Position.Y, cornerY, 0.5), pos.Z
	end
	for _, radius in ipairs({ 18, 36, 72, 120 }) do
		for step = 0, 7 do
			local ang = step * (math.pi * 0.25)
			local tx = pos.X + math.cos(ang) * radius
			local tz = pos.Z + math.sin(ang) * radius
			local hit = probeRoadHit(tx, tz, 96)
			if hit then
				local cornerY = sampleFourCornerGroundY(tx, tz, flatLook, archetypeId, bulkScale, hit.Position.Y, nil)
				return tx, math.max(hit.Position.Y, cornerY, 0.5), tz
			end
		end
	end
	-- Guaranteed fallback on HQ Launch Chute origin (0, y, 20)
	local fallbackY = sampleFourCornerGroundY(0, 20, flatLook, archetypeId, bulkScale, 4, nil)
	return 0, math.max(fallbackY, 0.5), 20
end

local function isSpawnSpotClear(pos: Vector3, ignoreVehicle: Model?, minClearance: number): boolean
	local minD2 = minClearance * minClearance
	for _, folder in ipairs({ vehiclesFolder, parkedVehiclesFolder }) do
		for _, child in ipairs(folder:GetChildren()) do
			if child ~= ignoreVehicle and child:IsA("Model") then
				local primary = child.PrimaryPart or child:FindFirstChild("Chassis") :: BasePart?
				if primary then
					local dx = primary.Position.X - pos.X
					local dz = primary.Position.Z - pos.Z
					if dx * dx + dz * dz < minD2 then
						return false
					end
				end
			end
		end
	end
	return true
end

local function resolveHQVehicleBayCFrame(player: Player, ignoreVehicle: Model?): CFrame
	for idx = 1, #HQ_VEHICLE_BAY_SLOTS do
		local slot = HQ_VEHICLE_BAY_SLOTS[idx]
		if isSpawnSpotClear(slot, ignoreVehicle, 9.5) then
			if idx == 1 then
				return HQ_VEHICLE_BAY_PRIMARY_CF
			end
			return CFrame.lookAt(slot, Vector3.new(slot.X, slot.Y, slot.Z - 38.0))
		end
	end
	local sideX = if player.UserId % 2 == 0 then 22.5 else -22.5
	local fallbackZ = -12.0 - ((math.abs(player.UserId) % 3) * 8.0)
	return CFrame.lookAt(Vector3.new(sideX, 2.5, fallbackZ), Vector3.new(sideX, 2.5, fallbackZ - 38.0))
end

local SKY_COMMAND_LOBBY_SPAWN_Y = 323.55
local SKY_COMMAND_LOBBY_SPAWN_Z = 480.0
local SKY_COMMAND_LOBBY_LOOK_Z = 380.5
local SKY_COMMAND_LOBBY_SLOTS_X: { number } = { 0.0, -5.0, 5.0, -10.0, 10.0 }

local function isPlayerInSkyCommandLobby(player: Player): boolean
	if player:GetAttribute("InCommandLobby") == true then
		return true
	end
	local char = player.Character
	local hrp = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil
	if hrp and hrp.Position.Y > 240.0 then
		return true
	end
	return false
end

local function resolveSkyCommandLobbySpawnCFrame(player: Player, character: Model): CFrame
	if player:GetAttribute("HangarWalkMode") ~= true then
		return CFrame.lookAt(
			Vector3.new(155.2, SKY_COMMAND_LOBBY_SPAWN_Y, 441.2),
			Vector3.new(160.0, SKY_COMMAND_LOBBY_SPAWN_Y, 456.0)
		)
	end
	local chosenX = SKY_COMMAND_LOBBY_SLOTS_X[1]
	local foundClear = false
	for _, slotX in ipairs(SKY_COMMAND_LOBBY_SLOTS_X) do
		local occupied = false
		for _, otherPlr in ipairs(Players:GetPlayers()) do
			if otherPlr ~= player and otherPlr.Character and otherPlr.Character ~= character then
				local otherHrp = otherPlr.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if otherHrp and otherHrp.Position.Y > 240.0 then
					local dx = otherHrp.Position.X - slotX
					local dz = otherHrp.Position.Z - SKY_COMMAND_LOBBY_SPAWN_Z
					if (dx * dx + dz * dz) < 5.5 then
						occupied = true
						break
					end
				end
			end
		end
		if not occupied then
			chosenX = slotX
			foundClear = true
			break
		end
	end
	if not foundClear then
		chosenX = SKY_COMMAND_LOBBY_SLOTS_X[(math.abs(player.UserId) % #SKY_COMMAND_LOBBY_SLOTS_X) + 1]
	end
	return CFrame.lookAt(
		Vector3.new(chosenX, SKY_COMMAND_LOBBY_SPAWN_Y, SKY_COMMAND_LOBBY_SPAWN_Z),
		Vector3.new(chosenX, SKY_COMMAND_LOBBY_SPAWN_Y, SKY_COMMAND_LOBBY_LOOK_Z)
	)
end

local function resolveHQOnFootSpawnCFrame(player: Player, character: Model): CFrame
	local baseX = HQ_ON_FOOT_SPAWN_POS.X
	local baseY = HQ_ON_FOOT_SPAWN_POS.Y
	local baseZ = HQ_ON_FOOT_SPAWN_POS.Z
	local spotOccupied = false
	for _, otherPlr in ipairs(Players:GetPlayers()) do
		if otherPlr ~= player and otherPlr.Character and otherPlr.Character ~= character then
			local otherHrp = otherPlr.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if otherHrp then
				local dx = otherHrp.Position.X - baseX
				local dz = otherHrp.Position.Z - baseZ
				if (dx * dx + dz * dz) < 9.0 then
					spotOccupied = true
					break
				end
			end
		end
	end
	if not spotOccupied then
		return CFrame.lookAt(HQ_ON_FOOT_SPAWN_POS, HQ_ON_FOOT_LOOK_TARGET)
	end
	local offsetIndex = (math.abs(player.UserId) % 4) + 1
	local altX = (if offsetIndex % 2 == 0 then 1 else -1) * (3.5 * math.ceil(offsetIndex * 0.5))
	return CFrame.lookAt(Vector3.new(altX, baseY, baseZ), Vector3.new(altX, baseY, HQ_ON_FOOT_LOOK_TARGET.Z))
end

local function resolveStaggeredPlazaSpawnCFrame(
	player: Player,
	rideClearance: number,
	ignoreVehicle: Model?,
	archetypeId: string?
): CFrame
	local forwardNegZ = Vector3.new(0, 0, -1)
	-- Always prioritize primary HQ Launch Chute origin (0, y, 20) facing -Z first!
	for idx = 1, #PLAZA_SPAWN_SLOTS do
		local slot = PLAZA_SPAWN_SLOTS[idx]
		if isSpawnSpotClear(slot, ignoreVehicle, 11.0) then
			local maxWheelHitY = sampleFourCornerGroundY(slot.X, slot.Z, forwardNegZ, archetypeId, 1.0, 4, ignoreVehicle)
			local spawnY = math.max(maxWheelHitY, 0.0) + rideClearance + 0.08
			return CFrame.new(slot.X, spawnY, slot.Z)
		end
	end
	-- Overflow behind Z = 20 if all 8 primary Plaza slots are simultaneously occupied
	local extraZ = 20 + ((math.abs(player.UserId) % 3) + 1) * 14
	local extraX = if player.UserId % 2 == 0 then -8 else 8
	local maxWheelHitY = sampleFourCornerGroundY(extraX, extraZ, forwardNegZ, archetypeId, 1.0, 4, ignoreVehicle)
	local spawnY = math.max(maxWheelHitY, 0.0) + rideClearance + 0.08
	return CFrame.new(extraX, spawnY, extraZ)
end

--------------------------------------------------------------------------------
-- Player Ownership, Upgrades & Customization Helpers
--------------------------------------------------------------------------------
local function isVehicleUnlockedForPlayer(player: Player, rawArchetype: string): boolean
	local archetypeId = VehicleCatalog.ResolveArchetypeId(rawArchetype)
	if archetypeId == "Compact" then
		return true
	end
	if player:GetAttribute("Unlocked_" .. archetypeId) == true
		or player:GetAttribute("Owned_" .. archetypeId) == true
		or player:GetAttribute("MilestoneUnlocked_" .. archetypeId) == true
		or player:GetAttribute("StoryUnlocked_" .. archetypeId) == true
		or player:GetAttribute(archetypeId) == true
		or player:GetAttribute("Pass_" .. archetypeId) == true
		or player:GetAttribute("Pass_Exotic" .. archetypeId) == true
		or player:GetAttribute("Pass_Exotic_" .. archetypeId) == true
		or player:GetAttribute("RobuxVehicle_" .. archetypeId) == true
	then
		return true
	end
	if archetypeId == "ValkyrieBuggy"
		and (
			player:GetAttribute("StoryArcCompleted_RogueMechSignal") == true
			or player:GetAttribute("CompletedStoryArc_RogueMechSignal") == true
			or player:GetAttribute("SideStoryCompleted_RogueMechSignal") == true
		)
	then
		return true
	end
	if archetypeId == "GoldenDozer"
		and (player:GetAttribute("Pass_GoldenBulldozer") == true or player:GetAttribute("Unlocked_GoldenBulldozer") == true)
	then
		return true
	end
	if archetypeId == "Bulldozer" and (player:GetAttribute("Unlocked_Tank") == true or player:GetAttribute("Unlocked_ArmoredTank") == true) then
		return true
	end
	local equipped = player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle")
	if type(equipped) == "string" and equipped ~= "" and VehicleCatalog.ResolveArchetypeId(equipped) == archetypeId then
		return true
	end
	for _, csvAttr in ipairs({ "OwnedVehiclesCSV", "UnlockedVehiclesCSV", "OwnedRobuxVehiclesCSV", "UnlockedRobuxVehiclesCSV" }) do
		local csv = player:GetAttribute(csvAttr)
		if type(csv) == "string" and csv ~= "" then
			for token in string.gmatch(csv, "[^,%s]+") do
				if VehicleCatalog.ResolveArchetypeId(token) == archetypeId then
					return true
				end
			end
		end
	end
	for _, jsonAttr in ipairs({ "UnlockedVehicles", "OwnedVehicles", "OwnedRobuxVehicles", "UnlockedRobuxVehicles" }) do
		local rawJson = player:GetAttribute(jsonAttr)
		if type(rawJson) == "string" and rawJson ~= "" then
			local ok, decoded = pcall(function()
				return HttpService:JSONDecode(rawJson)
			end)
			if ok and type(decoded) == "table" then
				for k, v in pairs(decoded) do
					if type(k) == "number" and type(v) == "string" then
						if VehicleCatalog.ResolveArchetypeId(v) == archetypeId then
							return true
						end
					elseif type(k) == "string" and v == true then
						if VehicleCatalog.ResolveArchetypeId(k) == archetypeId then
							return true
						end
					end
				end
			end
		end
	end
	return false
end

local function notifyLockedVehicle(player: Player, archetypeId: string, model: Model?)
	local now = os.clock()
	if lastLockedWarnAt[player.UserId] and now - lastLockedWarnAt[player.UserId] < 1.2 then
		return
	end
	lastLockedWarnAt[player.UserId] = now
	local prettyName = getPrettyVehicleName(archetypeId, model)
	NotificationRemote:FireClient(player, {
		Title = "VEHICLE LOCKED",
		Message = string.format("[LOCKED] Unlock %s in the Garage [B]!", prettyName),
		Category = "Warning",
		Color = Color3.fromRGB(255, 195, 55),
		Duration = 3.0,
	})
end

local MAX_UPGRADE_LEVEL = if GameConfig and type(GameConfig.Upgrades) == "table" and tonumber(GameConfig.Upgrades.MaxLevel)
	then math.max(10, math.floor(tonumber(GameConfig.Upgrades.MaxLevel) :: number))
	else 30

local function getPlayerUpgradeLevel(player: Player, track: string): number
	local val = player:GetAttribute("Upgrade_" .. track) or player:GetAttribute(track .. "Level")
	if val == nil and (track == "Magnet" or track == "BountyMagnet") then
		val = player:GetAttribute("Upgrade_BountyMagnet")
			or player:GetAttribute("BountyMagnetLevel")
			or player:GetAttribute("Upgrade_CashMagnet")
			or player:GetAttribute("CashMagnetLevel")
			or player:GetAttribute("Upgrade_Magnet")
			or player:GetAttribute("MagnetLevel")
	elseif val == nil and track == "RoofTurretCore" then
		val = player:GetAttribute("Upgrade_RoofTurret")
			or player:GetAttribute("RoofTurretLevel")
			or player:GetAttribute("WeaponOverclockLevel")
	end
	local n = tonumber(val) or 1
	return math.clamp(math.floor(n), 1, MAX_UPGRADE_LEVEL)
end

local function hasPlayerTurretGadget(player: Player): boolean
	if player:GetAttribute("RoofTurret") == true
		or player:GetAttribute("AutoTurret") == true
		or player:GetAttribute("Gadget_RoofTurret") == true
		or player:GetAttribute("Gadget_AutoTurret") == true
	then
		return true
	end
	for _, attrName in ipairs({ "EquippedGadget", "PassiveGadget", "EquippedPassiveGadget", "ActiveGadgetsCSV", "EquippedGadgetsCSV" }) do
		local raw = player:GetAttribute(attrName)
		if type(raw) == "string" then
			local low = string.lower(raw)
			if string.find(low, "turret", 1, true) ~= nil then
				return true
			end
		end
	end
	return false
end

local function hasPlayerSpikedDozerBlade(player: Player): boolean
	if player:GetAttribute("SpikedDozerBlade") == true or player:GetAttribute("Gadget_SpikedDozerBlade") == true then
		return true
	end
	for _, attrName in ipairs({ "EquippedGadget", "PassiveGadget", "EquippedPassiveGadget", "ActiveGadgetsCSV", "EquippedGadgetsCSV" }) do
		local raw = player:GetAttribute(attrName)
		if type(raw) == "string" and string.find(string.lower(raw), "spikeddozerblade", 1, true) ~= nil then
			return true
		end
	end
	return false
end

local function getPlayerEquippedArchetype(player: Player): string
	local raw = player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle")
	if type(raw) == "string" and raw ~= "" then
		local resolved = VehicleCatalog.ResolveArchetypeId(raw)
		if isVehicleUnlockedForPlayer(player, resolved) then
			return resolved
		end
	end
	return "Compact"
end

local REBIRTH_GOLD_PAINT = Color3.fromRGB(232, 186, 58)
local REBIRTH_GOLD_OUTLINE = Color3.fromRGB(255, 215, 80)

local function getPlayerCustomizationOptions(player: Player, cfg: VehicleCatalog.VehicleArchetypeConfig): VehicleCatalog.CustomizationOptions
	local paintIndexAttr = tonumber(player:GetAttribute("VehiclePaintIndex") or player:GetAttribute("PaintIndex"))
	local legacyPaintIdx = tonumber(player:GetAttribute("SelectedPaint"))
	local selectedPaintColor = player:GetAttribute("SelectedPaintColor")

	local paintIndex: number? = nil
	local primaryColor: Color3 = cfg.PrimaryColor
	local keepExoticDefaultPaint = (cfg.Id == "GoldenDozer" or cfg.Id == "PhantomBuggy")

	if (tonumber(player:GetAttribute("RebirthCount")) or 0) >= 1 then
		primaryColor = REBIRTH_GOLD_PAINT
	elseif paintIndexAttr and paintIndexAttr >= 1 then
		paintIndex = math.clamp(math.floor(paintIndexAttr), 1, 16)
		if keepExoticDefaultPaint and paintIndex == 1 then
			primaryColor = cfg.PrimaryColor
		else
			primaryColor = VehicleCatalog.GetPaintColor(paintIndex, cfg.PrimaryColor)
		end
	elseif typeof(selectedPaintColor) == "Color3" and not keepExoticDefaultPaint then
		primaryColor = selectedPaintColor
	elseif legacyPaintIdx and legacyPaintIdx >= 1 and legacyPaintIdx <= 16 then
		paintIndex = math.floor(legacyPaintIdx)
		if keepExoticDefaultPaint and paintIndex == 1 then
			primaryColor = cfg.PrimaryColor
		else
			primaryColor = VehicleCatalog.GetPaintColor(paintIndex, cfg.PrimaryColor)
		end
	end

	local rawFinish = player:GetAttribute("VehicleFinish") or player:GetAttribute("SelectedFinish")
	local finish = if type(rawFinish) == "string" and rawFinish ~= "" then rawFinish else (cfg.DefaultFinish or "Metallic")
	local rimIndex = math.clamp(math.floor(tonumber(player:GetAttribute("VehicleRimIndex") or player:GetAttribute("SelectedRim")) or 1), 1, 6)
	local underglowIndex = math.clamp(math.floor(tonumber(player:GetAttribute("VehicleUnderglowIndex") or player:GetAttribute("SelectedUnderglow")) or 0), 0, 5)

	return {
		PaintIndex = paintIndex,
		PrimaryColor = primaryColor,
		Finish = finish,
		RimIndex = rimIndex,
		UnderglowIndex = underglowIndex,
	}
end

local function applyRebirthLook(player: Player, model: Model)
	if not model or not model.Parent then
		return
	end
	local cache = getOrBuildServerVehicleCache(model)
	local rebirths = tonumber(player:GetAttribute("RebirthCount")) or 0
	local existing = model:FindFirstChild("RebirthGoldHighlight")
	if rebirths < 1 then
		if existing then
			existing:Destroy()
		end
		for i = 1, #cache.BaseParts do
			local desc = cache.BaseParts[i]
			if desc.Parent and desc:GetAttribute("RebirthGoldApplied") == true then
				local restColor = desc:GetAttribute("RebirthRestColor")
				if typeof(restColor) == "Color3" then
					desc.Color = restColor
				end
				local restMat = desc:GetAttribute("RebirthRestMaterial")
				if type(restMat) == "string" then
					pcall(function()
						desc.Material = (Enum.Material :: any)[restMat]
					end)
				end
				local restRefl = tonumber(desc:GetAttribute("RebirthRestReflectance"))
				if restRefl then
					desc.Reflectance = restRefl
				end
				desc:SetAttribute("RebirthGoldApplied", nil)
			end
		end
		return
	end
	if not existing or not existing:IsA("Highlight") then
		if existing then
			existing:Destroy()
		end
		local hl = Instance.new("Highlight")
		hl.Name = "RebirthGoldHighlight"
		hl.FillColor = REBIRTH_GOLD_OUTLINE
		hl.OutlineColor = REBIRTH_GOLD_OUTLINE
		hl.FillTransparency = 0.85
		hl.OutlineTransparency = 0
		hl.DepthMode = Enum.HighlightDepthMode.Occluded
		hl.Parent = model
	end
	for i = 1, #cache.BodyPaintParts do
		local desc = cache.BodyPaintParts[i]
		if desc.Parent then
			if desc:GetAttribute("RebirthGoldApplied") ~= true then
				desc:SetAttribute("RebirthRestColor", desc.Color)
				desc:SetAttribute("RebirthRestMaterial", desc.Material.Name)
				desc:SetAttribute("RebirthRestReflectance", desc.Reflectance)
			end
			desc.Color = REBIRTH_GOLD_PAINT
			desc.Material = Enum.Material.Metal
			desc.Reflectance = 0.36
			desc:SetAttribute("RebirthGoldApplied", true)
		end
	end
end

local function unanchorModel(model: Model)
	local cache = getOrBuildServerVehicleCache(model)
	for i = 1, #cache.BaseParts do
		local desc = cache.BaseParts[i]
		if desc.Parent and desc.Anchored then
			desc.Anchored = false
		end
	end
end

local function setModelNetworkOwner(model: Model, owner: Player?)
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	if not chassis or chassis.Anchored then
		return
	end
	pcall(function()
		if owner then
			chassis:SetNetworkOwner(owner)
		else
			chassis:SetNetworkOwnershipAuto()
		end
	end)
	local bumper = model:FindFirstChild("FrontBumper") :: BasePart?
	if bumper and bumper:GetAttribute("PanelHinged") == true and not bumper.Anchored then
		pcall(function()
			if owner then
				bumper:SetNetworkOwner(owner)
			else
				bumper:SetNetworkOwnershipAuto()
			end
		end)
	end
end

--------------------------------------------------------------------------------
-- Seated Driver Figure
--------------------------------------------------------------------------------
local DRIVER_PART_NAMES: { string } = VehicleCatalog.DriverPartNames or { "DriverSilhouetteHelmet", "DriverSilhouetteTorso" }
local DRIVER_SKIN_PART_NAMES: { string } = VehicleCatalog.DriverSkinPartNames or { "DriverSilhouetteHelmet" }
local DEFAULT_DRIVER_SKIN: Color3 = VehicleCatalog.DefaultDriverSkin or Color3.fromRGB(217, 160, 115)

local function getPlayerSkinColor(player: Player?): Color3
	if not player then
		return DEFAULT_DRIVER_SKIN
	end
	local skinId: string? = nil
	local raw = player:GetAttribute("AvatarLoadoutJson")
	if type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
		if ok and type(decoded) == "table" and type(decoded.SkinTone) == "string" then
			skinId = decoded.SkinTone
		end
	end
	if AvatarCatalog and skinId and AvatarCatalog.Items then
		local item = AvatarCatalog.Items[skinId]
		if item and item.Style ~= "Native" and typeof(item.PrimaryColor) == "Color3" then
			return item.PrimaryColor
		end
	end
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head.Color
	end
	return DEFAULT_DRIVER_SKIN
end

local function setDriverFigureVisible(model: Model, visible: boolean, skin: Color3?)
	for _, name in ipairs(DRIVER_PART_NAMES) do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			part.Transparency = if visible then 0 else 1
		end
	end
	if visible and skin then
		for _, name in ipairs(DRIVER_SKIN_PART_NAMES) do
			local part = model:FindFirstChild(name)
			if part and part:IsA("BasePart") then
				part.Color = skin
			end
		end
	end
	model:SetAttribute("DriverFigureVisible", visible)
end

--------------------------------------------------------------------------------
-- Panel Damage (< 0.6 bumper hinge, < 0.5 cracked glass, < 0.3 hood fly-off)
--------------------------------------------------------------------------------
local PANEL_BUMPER_RATIO = 0.6
local PANEL_GLASS_RATIO = 0.5
local PANEL_HOOD_RATIO = 0.3
local HOOD_DEBRIS_LIFETIME = 4.0
local BUMPER_SAG_DEG = 22

local function vehicleGroupFor(model: Model): string?
	local name = model:GetAttribute("CollisionGroupName")
	return if type(name) == "string" then name else nil
end

local function hingeFrontBumper(model: Model, driver: Player?)
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	local bumper = model:FindFirstChild("FrontBumper") :: BasePart?
	if not chassis or not bumper or bumper:GetAttribute("PanelHinged") == true then
		return
	end
	local weld = bumper:FindFirstChild("FrontBumper_Weld") :: Weld?
	if not weld then
		return
	end
	local restC0 = weld.C0
	bumper:SetAttribute("PanelRestC0", restC0)
	weld:Destroy()

	local pivotLocal = CFrame.new(-bumper.Size.X * 0.5 + 0.2, bumper.Size.Y * 0.5, bumper.Size.Z * 0.5) * CFrame.Angles(0, math.rad(-90), 0)
	local a0 = Instance.new("Attachment")
	a0.Name = "FrontBumperHingeA0"
	a0.CFrame = restC0 * pivotLocal
	a0.Parent = chassis
	local a1 = Instance.new("Attachment")
	a1.Name = "FrontBumperHingeA1"
	a1.CFrame = pivotLocal
	a1.Parent = bumper

	local hinge = Instance.new("HingeConstraint")
	hinge.Name = "FrontBumperHinge"
	hinge.Attachment0 = a0
	hinge.Attachment1 = a1
	hinge.LimitsEnabled = true
	hinge.LowerAngle = -BUMPER_SAG_DEG
	hinge.UpperAngle = BUMPER_SAG_DEG
	hinge.Restitution = 0.35
	hinge.ActuatorType = Enum.ActuatorType.None
	hinge.Parent = bumper

	bumper.CanCollide = false
	bumper.Massless = false
	bumper:SetAttribute("PanelHinged", true)
	for _, wheelName in ipairs({ "WheelFL", "WheelFR", "WheelRL", "WheelRR" }) do
		local wheel = model:FindFirstChild(wheelName)
		if wheel and wheel:IsA("BasePart") then
			wheel.CanCollide = false
		end
	end
	local group = vehicleGroupFor(model)
	if group then
		setPartCollisionGroup(bumper, group)
	end
	bumper.AssemblyAngularVelocity = chassis.CFrame.LookVector * 3
	if driver then
		pcall(function()
			bumper:SetNetworkOwner(driver)
		end)
	end
end

local function restoreFrontBumper(model: Model)
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	local bumper = model:FindFirstChild("FrontBumper") :: BasePart?
	if not chassis or not bumper or bumper:GetAttribute("PanelHinged") ~= true then
		return
	end
	local hinge = bumper:FindFirstChild("FrontBumperHinge")
	if hinge then
		hinge:Destroy()
	end
	local a1 = bumper:FindFirstChild("FrontBumperHingeA1")
	if a1 then
		a1:Destroy()
	end
	local a0 = chassis:FindFirstChild("FrontBumperHingeA0")
	if a0 then
		a0:Destroy()
	end
	local restC0 = bumper:GetAttribute("PanelRestC0")
	if typeof(restC0) ~= "CFrame" then
		restC0 = (bumper:GetAttribute("BaseC0") :: any) :: CFrame
	end
	if typeof(restC0) ~= "CFrame" then
		restC0 = CFrame.identity
	end
	bumper.CFrame = chassis.CFrame * (restC0 :: CFrame)
	bumper.Massless = true
	bumper.CanCollide = false
	local weld = Instance.new("Weld")
	weld.Name = "FrontBumper_Weld"
	weld.Part0 = chassis
	weld.Part1 = bumper
	weld.C0 = restC0 :: CFrame
	weld.C1 = CFrame.identity
	weld.Parent = bumper
	bumper:SetAttribute("PanelHinged", false)
	local group = vehicleGroupFor(model)
	if group then
		setPartCollisionGroup(bumper, group)
	end
end

local function parkHoodHidden(model: Model, hood: BasePart)
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	if not chassis or not hood.Parent then
		return
	end
	local restC0 = hood:GetAttribute("PanelRestC0")
	if typeof(restC0) ~= "CFrame" then
		restC0 = (hood:GetAttribute("BaseC0") :: any) :: CFrame
	end
	if typeof(restC0) ~= "CFrame" then
		restC0 = CFrame.identity
	end
	local old = hood:FindFirstChild("Hood_Weld")
	if old then
		old:Destroy()
	end
	hood.CanCollide = false
	hood.Massless = true
	hood.Transparency = 1
	hood.AssemblyLinearVelocity = Vector3.zero
	hood.AssemblyAngularVelocity = Vector3.zero
	hood.CFrame = chassis.CFrame * (restC0 :: CFrame)
	local weld = Instance.new("Weld")
	weld.Name = "Hood_Weld"
	weld.Part0 = chassis
	weld.Part1 = hood
	weld.C0 = restC0 :: CFrame
	weld.C1 = CFrame.identity
	weld.Parent = hood
	hood:SetAttribute("PanelParked", true)
	local group = vehicleGroupFor(model)
	if group then
		setPartCollisionGroup(hood, group)
	end
end

local function dropHood(model: Model)
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	local hood = model:FindFirstChild("Hood") :: BasePart?
	if not chassis or not hood or hood:GetAttribute("PanelDropped") == true then
		return
	end
	local weld = hood:FindFirstChild("Hood_Weld") :: Weld?
	if not weld then
		return
	end
	hood:SetAttribute("PanelRestC0", weld.C0)
	hood:SetAttribute("PanelDropped", true)
	hood:SetAttribute("PanelParked", false)
	weld:Destroy()

	for _, domeName in ipairs({ "HoodPowerDome", "HoodPowerDomeLead" }) do
		local dome = model:FindFirstChild(domeName) :: BasePart?
		if dome then
			dome.Transparency = 1
		end
	end

	hood.Massless = false
	hood.CanCollide = true
	hood.Transparency = 0
	local debrisGroup = collisionGroupName("Debris")
	if isCollisionGroupRegistered(debrisGroup) then
		setPartCollisionGroup(hood, debrisGroup)
	end
	pcall(function()
		hood:SetNetworkOwnershipAuto()
	end)
	local look = chassis.CFrame.LookVector
	hood.AssemblyLinearVelocity = chassis.AssemblyLinearVelocity * 0.6 + Vector3.new(0, 24, 0) - look * 4
	hood.AssemblyAngularVelocity = Vector3.new(math.random(-6, 6), math.random(-3, 3), math.random(-6, 6))

	task.delay(2.2, function()
		for step = 1, 8 do
			if not hood.Parent or hood:GetAttribute("PanelParked") == true then
				return
			end
			hood.Transparency = step / 8
			task.wait(0.2)
		end
	end)
	task.delay(HOOD_DEBRIS_LIFETIME, function()
		if hood.Parent and hood:GetAttribute("PanelDropped") == true and hood:GetAttribute("PanelParked") ~= true then
			parkHoodHidden(model, hood)
		end
	end)
end

local function restoreHood(model: Model)
	local hood = model:FindFirstChild("Hood") :: BasePart?
	if not hood then
		return
	end
	if hood:GetAttribute("PanelDropped") == true then
		if hood:GetAttribute("PanelParked") ~= true then
			parkHoodHidden(model, hood)
		end
		hood:SetAttribute("PanelDropped", false)
		hood:SetAttribute("PanelParked", false)
	end
	hood.Transparency = 0
	for _, domeName in ipairs({ "HoodPowerDome", "HoodPowerDomeLead" }) do
		local dome = model:FindFirstChild(domeName) :: BasePart?
		if dome then
			dome.Transparency = 0
		end
	end
end

local function addWindshieldCracks(model: Model)
	local windshield = model:FindFirstChild("Windshield") :: BasePart?
	if not windshield or model:FindFirstChild("WindshieldCracks") then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "WindshieldCracks"
	folder.Parent = model

	local sizeW, glassH, wsLen = windshield.Size.X, windshield.Size.Y, windshield.Size.Z
	local slopeLen = math.sqrt(glassH * glassH + wsLen * wsLen)
	local onSlope = CFrame.Angles(-math.atan2(glassH, wsLen), 0, 0)
	local impact = CFrame.new(-sizeW * 0.18, 0.035, 0)
	local specs = {
		{ Yaw = 22, Len = slopeLen * 0.55, Shift = 0.18 },
		{ Yaw = -48, Len = slopeLen * 0.42, Shift = 0.14 },
		{ Yaw = 78, Len = sizeW * 0.38, Shift = 0.16 },
	}
	for i, spec in ipairs(specs) do
		local line = Instance.new("Part")
		line.Name = "WindshieldCrack_" .. tostring(i)
		line.Size = Vector3.new(spec.Len, 0.04, 0.06)
		line.Color = Color3.fromRGB(10, 12, 16)
		line.Material = Enum.Material.SmoothPlastic
		line.Transparency = 0.2
		line.CanCollide = false
		line.Massless = true
		line.CastShadow = false
		line.TopSurface = Enum.SurfaceType.Smooth
		line.BottomSurface = Enum.SurfaceType.Smooth
		local c0 = onSlope * impact * CFrame.Angles(0, math.rad(spec.Yaw), 0) * CFrame.new(spec.Len * 0.5 - spec.Shift, 0, 0)
		line.CFrame = windshield.CFrame * c0
		line.Parent = folder
		local weld = Instance.new("Weld")
		weld.Name = line.Name .. "_Weld"
		weld.Part0 = windshield
		weld.Part1 = line
		weld.C0 = c0
		weld.C1 = CFrame.identity
		weld.Parent = line
		local group = vehicleGroupFor(model)
		if group then
			setPartCollisionGroup(line, group)
		end
	end
end

local function removeWindshieldCracks(model: Model)
	local folder = model:FindFirstChild("WindshieldCracks")
	if folder then
		folder:Destroy()
	end
end

local function publishDamageRatio(model: Model, driver: Player?): number
	local health = tonumber(model:GetAttribute("Health")) or 100
	local maxHealth = math.max(1, tonumber(model:GetAttribute("MaxHealth")) or 100)
	local healthRatio = math.clamp(health / maxHealth, 0, 1)
	local damageRatio = 1 - healthRatio
	model:SetAttribute("VehicleDamageRatio", damageRatio)
	if driver then
		driver:SetAttribute("VehicleDamageRatio", damageRatio)
	end
	return healthRatio
end

local function updatePanelDamage(model: Model, driver: Player?)
	local healthRatio = publishDamageRatio(model, driver)
	if healthRatio < PANEL_BUMPER_RATIO then
		hingeFrontBumper(model, driver)
	end
	if healthRatio < PANEL_GLASS_RATIO then
		addWindshieldCracks(model)
	end
	if healthRatio < PANEL_HOOD_RATIO then
		dropHood(model)
	end
end

local function restorePanels(model: Model, driver: Player?)
	restoreFrontBumper(model)
	restoreHood(model)
	removeWindshieldCracks(model)
	publishDamageRatio(model, driver)
end

--------------------------------------------------------------------------------
-- Damage VFX, Upright Repair & Live Upgrade/Customization Application
--------------------------------------------------------------------------------
local function updateDamageVFX(model: Model)
	local health = tonumber(model:GetAttribute("Health")) or 100
	local maxHealth = math.max(1, tonumber(model:GetAttribute("MaxHealth")) or 100)
	local ratio = math.clamp(health / maxHealth, 0, 1)

	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	if not chassis then
		return
	end

	local engineAtt = chassis:FindFirstChild("EngineVFXAttachment")
	if not engineAtt then
		return
	end

	local smoke = engineAtt:FindFirstChild("DamageSmoke") :: ParticleEmitter?
	local fire = engineAtt:FindFirstChild("DamageFire") :: ParticleEmitter?

	if smoke then
		smoke.Enabled = ratio <= 0.55
		if ratio <= 0.25 then
			smoke.Rate = 45
			smoke.Color = ColorSequence.new(Color3.fromRGB(25, 25, 30))
		else
			smoke.Rate = 22
			smoke.Color = ColorSequence.new(Color3.fromRGB(95, 95, 105))
		end
	end

	if fire then
		fire.Enabled = ratio <= 0.25
	end
end

local function getDriverFromVehicle(model: Model): Player?
	local seat = model:FindFirstChild("DriveSeat") :: VehicleSeat?
	if not seat or not seat.Occupant then
		return nil
	end
	local char = seat.Occupant.Parent
	if not char then
		return nil
	end
	return Players:GetPlayerFromCharacter(char)
end

local function hasActiveBossRepulsorKnockback(model: Model, chassis: BasePart?, now: number?): boolean
	local t = now or os.clock()
	local lastAt = lastBossKnockbackAt[model]
	if lastAt and (t - lastAt) < 0.85 then
		return true
	end
	local repulsorUntil = tonumber(model:GetAttribute("SeismicRepulsorUntil") or model:GetAttribute("BossKnockbackUntil"))
	if repulsorUntil and repulsorUntil > t then
		return true
	end
	if chassis then
		local vel = chassis.AssemblyLinearVelocity
		if vel.Y > 5.5 and vel.Magnitude > 16.0 then
			return true
		end
	end
	return false
end

local function applyBossSeismicRepulsorImpulseToVehicle(model: Model, impulseVec: Vector3)
	if not model or not model.Parent then
		return
	end
	local chassis = model.PrimaryPart or (model:FindFirstChild("Chassis") :: BasePart?)
	if not chassis or chassis.Anchored then
		return
	end
	if impulseVec.Magnitude < 0.5 then
		return
	end
	local now = os.clock()
	lastBossKnockbackAt[model] = now
	flippedSinceByVehicle[model] = nil
	model:SetAttribute("SeismicRepulsorUntil", now + 0.85)

	local seat = model:FindFirstChild("DriveSeat") :: VehicleSeat?
	local driver = if seat and seat.Occupant and seat.Occupant.Parent
		then Players:GetPlayerFromCharacter(seat.Occupant.Parent)
		else nil

	setWheelCollidersResting(model, false)
	if driver then
		-- Briefly hand server physics authority for 0.28s so the parabolic Seismic Repulsor impulse
		-- lifts the chassis cleanly without being overwritten by grounded client hover velocity on frame 0!
		setModelNetworkOwner(model, nil)
	end

	local curVel = chassis.AssemblyLinearVelocity
	local liftY = math.max(curVel.Y, impulseVec.Y, 9.5)
	if chassis.Position.Y < 6.0 then
		model:PivotTo(model:GetPivot() + Vector3.new(0, 0.35, 0))
	end
	chassis.AssemblyLinearVelocity = Vector3.new(
		curVel.X * 0.35 + impulseVec.X,
		liftY,
		curVel.Z * 0.35 + impulseVec.Z
	)

	task.delay(0.28, function()
		if not model.Parent then
			return
		end
		local curSeat = model:FindFirstChild("DriveSeat") :: VehicleSeat?
		local curOcc = if curSeat then curSeat.Occupant else nil
		local curDriver = if curOcc and curOcc.Parent then Players:GetPlayerFromCharacter(curOcc.Parent) else nil
		if curDriver then
			setModelNetworkOwner(model, curDriver)
		elseif not isTrafficLikeVehicle(model) then
			task.delay(0.35, function()
				if model.Parent and (curSeat == nil or curSeat.Occupant == nil) then
					setWheelCollidersResting(model, true)
				end
			end)
		end
	end)
end

local function uprightVehicleCFrame(model: Model, forceLift: number?)
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	if not chassis then
		return
	end
	local pos = chassis.Position
	local look = chassis.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	if flatLook.Magnitude < 0.05 then
		flatLook = Vector3.new(0, 0, -1)
	else
		flatLook = flatLook.Unit
	end

	local vType = tostring(model:GetAttribute("VehicleType") or model.Name)
	local scale = tonumber(model:GetAttribute("BulkScale")) or 1.0
	local rideClearance = tonumber(model:GetAttribute("RideClearance")) or VehicleCatalog.GetRideClearance(vType, scale)

	local isFlipped = chassis.CFrame.UpVector.Y < 0.50
	local isVoidOrSunk = pos.Y < VOID_RESCUE_THRESHOLD_Y or pos.Y < -1.0
	if not isVoidOrSunk and hasActiveBossRepulsorKnockback(model, chassis) then
		return
	end
	if not isFlipped and not isVoidOrSunk and not forceLift then
		-- Vehicle is already upright and above road level: never snap CFrame or trap driver on GaragePads!
		return
	end

	local safeX, groundY, safeZ = findNearestSafeRoadLocation(pos, vType, scale, flatLook)
	local lift = forceLift or (if isFlipped then 1.5 else 0.25)
	local targetY = math.max(groundY, 0.5) + rideClearance + lift
	local uprightPos = Vector3.new(safeX, targetY, safeZ)
	model:PivotTo(CFrame.lookAt(uprightPos, uprightPos + flatLook))

	local vel = chassis.AssemblyLinearVelocity
	if isVoidOrSunk then
		chassis.AssemblyLinearVelocity = Vector3.new(vel.X * 0.2, math.max(0, vel.Y), vel.Z * 0.2)
	else
		chassis.AssemblyLinearVelocity = Vector3.new(vel.X * 0.35, 0, vel.Z * 0.35)
	end
	chassis.AssemblyAngularVelocity = Vector3.zero
	flippedSinceByVehicle[model] = nil
end

local function repairVehicle(model: Model, notifyDriver: boolean?)
	if not model or not model.Parent then
		return
	end
	local wasWrecked = model:GetAttribute("IsWrecked") == true or model:GetAttribute("IsDestroyed") == true
	local maxHealth = math.max(1, tonumber(model:GetAttribute("MaxHealth")) or 100)
	model:SetAttribute("Health", maxHealth)
	model:SetAttribute("VehicleHealth", maxHealth)
	model:SetAttribute("Damage", 0)
	model:SetAttribute("IsWrecked", false)
	model:SetAttribute("IsDestroyed", false)
	updateDamageVFX(model)

	local driver = getDriverFromVehicle(model)
	restorePanels(model, driver)
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	local activeKnockback = hasActiveBossRepulsorKnockback(model, chassis)
	if not activeKnockback then
		uprightVehicleCFrame(model, if wasWrecked then 0.35 else nil)
	end
	if wasWrecked and not activeKnockback then
		if chassis then
			chassis.AssemblyLinearVelocity = Vector3.zero
			chassis.AssemblyAngularVelocity = Vector3.zero
		end
	end

	local ownerId = tonumber(model:GetAttribute("OwnerUserId")) or 0
	local owner = if ownerId > 0 then Players:GetPlayerByUserId(ownerId) else driver
	if owner then
		applyRebirthLook(owner, model)
	end
	if driver then
		driver:SetAttribute("VehicleHealth", maxHealth)
		driver:SetAttribute("VehicleMaxHealth", maxHealth)
		if notifyDriver then
			NotificationRemote:FireClient(driver, {
				Title = "MECHANIC GARAGE",
				Message = "Vehicle Upright, Repaired & Tuned!",
				Category = "Success",
				Color = Color3.fromRGB(65, 240, 120),
				Duration = 2.5,
			})
		end
	end

	local highlight = Instance.new("Highlight")
	highlight.Name = "RepairFlash"
	highlight.FillColor = Color3.fromRGB(60, 255, 130)
	highlight.OutlineColor = Color3.fromRGB(180, 255, 210)
	highlight.FillTransparency = 0.55
	highlight.OutlineTransparency = 0.1
	highlight.Parent = model
	task.delay(0.8, function()
		if highlight.Parent then
			highlight:Destroy()
		end
	end)
end

--------------------------------------------------------------------------------
-- 3D Armored Dual-Barrel Gimbal Roof Turret (RWS) & RoofTurretCore Defense
--------------------------------------------------------------------------------
local WEAPON_ACCENT_BY_ID: { [string]: { Color: Color3, Damage: number, Range: number, FireInterval: number, Level: number } } = {
	StarterBlaster = { Color = Color3.fromRGB(65, 225, 255), Damage = 26, Range = 115, FireInterval = 0.28, Level = 1 },
	DualShockPistols = { Color = Color3.fromRGB(108, 206, 255), Damage = 30, Range = 118, FireInterval = 0.24, Level = 2 },
	PulseRifle = { Color = Color3.fromRGB(72, 238, 196), Damage = 34, Range = 128, FireInterval = 0.22, Level = 3 },
	ScatterShotgun = { Color = Color3.fromRGB(255, 178, 66), Damage = 44, Range = 104, FireInterval = 0.34, Level = 4 },
	EMPStunCarbine = { Color = Color3.fromRGB(72, 215, 255), Damage = 42, Range = 132, FireInterval = 0.22, Level = 5 },
	BurstMarksmanAR = { Color = Color3.fromRGB(92, 242, 168), Damage = 48, Range = 142, FireInterval = 0.24, Level = 6 },
	CryoBeam = { Color = Color3.fromRGB(145, 238, 255), Damage = 50, Range = 134, FireInterval = 0.22, Level = 7 },
	CryoFreezer = { Color = Color3.fromRGB(115, 220, 255), Damage = 38, Range = 125, FireInterval = 0.24, Level = 3 },
	AcidBioRifle = { Color = Color3.fromRGB(132, 255, 72), Damage = 56, Range = 138, FireInterval = 0.25, Level = 8 },
	CryoFreezeCannon = { Color = Color3.fromRGB(96, 224, 255), Damage = 60, Range = 125, FireInterval = 0.30, Level = 9 },
	HeavyPlasmaCannon = { Color = Color3.fromRGB(92, 242, 148), Damage = 66, Range = 142, FireInterval = 0.32, Level = 10 },
	PlasmaDiscThrower = { Color = Color3.fromRGB(64, 245, 225), Damage = 70, Range = 140, FireInterval = 0.26, Level = 11 },
	NapalmFlamer = { Color = Color3.fromRGB(255, 94, 28), Damage = 68, Range = 116, FireInterval = 0.24, Level = 12 },
	TeslaCaster = { Color = Color3.fromRGB(190, 95, 255), Damage = 74, Range = 146, FireInterval = 0.26, Level = 13 },
	TeslaRailgun = { Color = Color3.fromRGB(132, 196, 255), Damage = 72, Range = 155, FireInterval = 0.30, Level = 6 },
	ClusterMortarLauncher = { Color = Color3.fromRGB(255, 162, 48), Damage = 82, Range = 152, FireInterval = 0.36, Level = 14 },
	LaserMinigun = { Color = Color3.fromRGB(255, 215, 60), Damage = 58, Range = 148, FireInterval = 0.16, Level = 15 },
	RocketPodLauncher = { Color = Color3.fromRGB(255, 128, 56), Damage = 88, Range = 154, FireInterval = 0.36, Level = 16 },
	QuantumRailgun = { Color = Color3.fromRGB(255, 75, 220), Damage = 98, Range = 168, FireInterval = 0.32, Level = 17 },
	ThermalBeamLance = { Color = Color3.fromRGB(255, 118, 42), Damage = 102, Range = 172, FireInterval = 0.24, Level = 18 },
	SniperGaussRifle = { Color = Color3.fromRGB(168, 118, 255), Damage = 108, Range = 178, FireInterval = 0.34, Level = 19 },
	NovaLauncher = { Color = Color3.fromRGB(255, 95, 55), Damage = 116, Range = 168, FireInterval = 0.36, Level = 20 },
	VoidSingularityRifle = { Color = Color3.fromRGB(168, 68, 255), Damage = 124, Range = 174, FireInterval = 0.26, Level = 21 },
	SolarAnnihilator = { Color = Color3.fromRGB(255, 208, 46), Damage = 132, Range = 176, FireInterval = 0.25, Level = 22 },
	OmegaDisruptor = { Color = Color3.fromRGB(95, 255, 240), Damage = 140, Range = 180, FireInterval = 0.23, Level = 23 },
	OrbitalStrikeDesignator = { Color = Color3.fromRGB(82, 232, 255), Damage = 152, Range = 188, FireInterval = 0.24, Level = 24 },
	AlienSingularityGun = { Color = Color3.fromRGB(78, 248, 176), Damage = 145, Range = 178, FireInterval = 0.22, Level = 10 },
}

local lastAutoTurretShotAt: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local nextTurretBarrelSide: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local upgradingTurretGuard: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function configureNonPhysicalTurretPart(part: BasePart)
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.FrontSurface = Enum.SurfaceType.Smooth
	part.BackSurface = Enum.SurfaceType.Smooth
	part.LeftSurface = Enum.SurfaceType.Smooth
	part.RightSurface = Enum.SurfaceType.Smooth
end

local function resolveEquippedWeaponSpec(player: Player?, existingWeaponId: string?): (string, Color3, number, number, number, number)
	local rawId: any = nil
	if player then
		rawId = player:GetAttribute("EquippedWeapon")
			or player:GetAttribute("EquippedWeaponId")
			or player:GetAttribute("SelectedWeapon")
			or player:GetAttribute("EquippedDefenderWeaponId")
	end
	if type(rawId) ~= "string" or rawId == "" then
		rawId = existingWeaponId
	end
	local weaponId = if type(rawId) == "string" and rawId ~= "" then rawId else "StarterBlaster"
	local spec = WEAPON_ACCENT_BY_ID[weaponId]
	if spec then
		if GameConfig and type(GameConfig.Weapons) == "table" and type(GameConfig.Weapons[weaponId]) == "table" then
			local gcW = GameConfig.Weapons[weaponId]
			local col = if typeof(gcW.AccentColor) == "Color3"
				then gcW.AccentColor
				elseif typeof(gcW.BoltColor) == "Color3" then gcW.BoltColor
				else spec.Color
			return weaponId, col, spec.Damage, spec.Range, spec.FireInterval, tonumber(gcW.Level) or spec.Level
		end
		return weaponId, spec.Color, spec.Damage, spec.Range, spec.FireInterval, spec.Level
	end
	if GameConfig and type(GameConfig.Weapons) == "table" and type(GameConfig.Weapons[weaponId]) == "table" then
		local gcW = GameConfig.Weapons[weaponId]
		local col = if typeof(gcW.AccentColor) == "Color3"
			then gcW.AccentColor
			elseif typeof(gcW.BoltColor) == "Color3" then gcW.BoltColor
			else Color3.fromRGB(65, 225, 255)
		local lvl = math.clamp(math.floor(tonumber(gcW.Level) or 1), 1, 24)
		local dmg = math.clamp(24 + lvl * 5, 26, 155)
		local rng = math.clamp(math.floor(tonumber(gcW.Range) or 135), 100, 195)
		local iv = math.clamp(tonumber(gcW.Cooldown or gcW.FireInterval) or 0.26, 0.14, 0.38)
		return weaponId, col, dmg, rng, iv, lvl
	end
	return weaponId, Color3.fromRGB(65, 225, 255), 32, 125, 0.26, 1
end

type CachedTurretRefs = {
	SwivelHub: BasePart,
	SwivelWeld: Weld,
	BarrelL: BasePart?,
	BarrelWeldL: Weld?,
	BarrelR: BasePart?,
	BarrelWeldR: Weld?,
	Muzzle: BasePart,
	MuzzleGlow: PointLight,
	MuzzleFlash: ParticleEmitter,
}

local turretRefCache: { [Model]: CachedTurretRefs } = setmetatable({}, { __mode = "k" }) :: any

local function enforceSmoothVehicleSurfacesAndPurgeForeignJoints(model: Model)
	if not model or not model.Parent then
		return
	end
	local seat = model:FindFirstChild("DriveSeat") :: VehicleSeat?
	local driverChar: Instance? = if seat and seat.Occupant then seat.Occupant.Parent else nil
	local cache = getOrBuildServerVehicleCache(model)

	for i = 1, #cache.BaseParts do
		local desc = cache.BaseParts[i]
		if desc.Parent then
			if desc.TopSurface ~= Enum.SurfaceType.Smooth then
				desc.TopSurface = Enum.SurfaceType.Smooth
			end
			if desc.BottomSurface ~= Enum.SurfaceType.Smooth then
				desc.BottomSurface = Enum.SurfaceType.Smooth
			end
			if desc.FrontSurface ~= Enum.SurfaceType.Smooth then
				desc.FrontSurface = Enum.SurfaceType.Smooth
			end
			if desc.BackSurface ~= Enum.SurfaceType.Smooth then
				desc.BackSurface = Enum.SurfaceType.Smooth
			end
			if desc.LeftSurface ~= Enum.SurfaceType.Smooth then
				desc.LeftSurface = Enum.SurfaceType.Smooth
			end
			if desc.RightSurface ~= Enum.SurfaceType.Smooth then
				desc.RightSurface = Enum.SurfaceType.Smooth
			end
		end
	end

	for i = 1, #cache.Joints do
		local desc = cache.Joints[i]
		if desc.Parent then
			local p0 = (desc :: any).Part0 :: BasePart?
			local p1 = (desc :: any).Part1 :: BasePart?
			local p0Foreign = (p0 ~= nil and not p0:IsDescendantOf(model))
			local p1Foreign = (p1 ~= nil and not p1:IsDescendantOf(model))
			if p0Foreign or p1Foreign then
				local isDriverSeatWeld = (desc.Name == "SeatWeld")
					and driverChar ~= nil
					and ((p0 ~= nil and p0:IsDescendantOf(driverChar)) or (p1 ~= nil and p1:IsDescendantOf(driverChar)))
				if not isDriverSeatWeld then
					desc:Destroy()
				end
			end
		end
	end
end

local function pulseArmoredTurretRecoilAndFlash(turret: Model, sideOverride: number?, allowBarrelWeldRecoil: boolean?)
	local side = sideOverride or (nextTurretBarrelSide[turret] or -1)
	nextTurretBarrelSide[turret] = -side
	local refs = turretRefCache[turret]

	if allowBarrelWeldRecoil == true then
		local barrel: BasePart?
		local bWeld: Weld?
		if refs then
			barrel = if side < 0 then refs.BarrelL else refs.BarrelR
			bWeld = if side < 0 then refs.BarrelWeldL else refs.BarrelWeldR
		else
			local barrelName = if side < 0 then "TurretBarrelL" else "TurretBarrelR"
			local weldName = if side < 0 then "TurretBarrelWeldL" else "TurretBarrelWeldR"
			barrel = turret:FindFirstChild(barrelName) :: BasePart?
			bWeld = if barrel then (barrel:FindFirstChild(weldName) :: Weld?) else nil
		end
		if barrel and bWeld then
			local restC0 = barrel:GetAttribute("RestBarrelC0")
			if typeof(restC0) == "CFrame" then
				bWeld.C0 = (restC0 :: CFrame) * CFrame.new(0.18, 0, 0)
				task.delay(0.065, function()
					if bWeld.Parent and barrel.Parent then
						bWeld.C0 = restC0 :: CFrame
					end
				end)
			end
		end
	end

	if refs then
		local glow = refs.MuzzleGlow
		if glow.Parent then
			glow.Brightness = 2.2
			task.delay(0.055, function()
				if glow.Parent then
					glow.Brightness = 0
				end
			end)
		end
		if refs.MuzzleFlash.Parent then
			refs.MuzzleFlash:Emit(3)
		end
		return
	end

	local muzzle = turret:FindFirstChild("TurretMuzzle") :: BasePart?
	if muzzle then
		local glow = muzzle:FindFirstChild("TurretMuzzleGlow") :: PointLight?
		if glow then
			glow.Brightness = 2.2
			task.delay(0.055, function()
				if glow.Parent then
					glow.Brightness = 0
				end
			end)
		end
		local att = muzzle:FindFirstChild("MuzzleAttachment")
		local emitter = if att then (att:FindFirstChild("TurretMuzzleFlash") :: ParticleEmitter?) else nil
		if emitter then
			emitter:Emit(3)
		end
	end
end

local function isCompactRoofTurretUnlocked(ownerPlr: Player?, veh: Model): boolean
	if ownerPlr then
		if getPlayerUpgradeLevel(ownerPlr, "RoofTurretCore") >= 2 then
			return true
		end
		if (tonumber(ownerPlr:GetAttribute("Upgrade_RoofTurretCore")) or 1) >= 2 then
			return true
		end
		if (tonumber(ownerPlr:GetAttribute("RoofTurretCoreLevel")) or 1) >= 2 then
			return true
		end
		if (tonumber(ownerPlr:GetAttribute("Upgrade_RoofTurret")) or 1) >= 2 then
			return true
		end
		if (tonumber(ownerPlr:GetAttribute("RoofTurretLevel")) or 1) >= 2 then
			return true
		end
		if ownerPlr:GetAttribute("Pass_TurretOverdrive") == true then
			return true
		end
		return false
	end
	return (tonumber(veh:GetAttribute("RoofTurretCoreLevel")) or 1) >= 2
		or (veh:GetAttribute("Pass_TurretOverdrive") == true)
end

local function attachOrUpdateArmoredRoofTurret(player: Player?, vehicleModelArg: Model?)
	local veh: Model? = vehicleModelArg
	if not veh and player then
		veh = playerVehicles[player.UserId]
	end
	if not veh or not veh.Parent then
		return
	end
	if veh:GetAttribute("IsShowcaseDisplay") == true
		or veh:GetAttribute("IsShowroom") == true
		or veh:GetAttribute("StreetPropVehicle") == true
		or isTrafficLikeVehicle(veh)
		or CollectionService:HasTag(veh, "ShowcaseDisplayCar")
		or CollectionService:HasTag(veh, "ShowroomVehicle")
		or CollectionService:HasTag(veh, "ShowroomDisplay")
	then
		return
	end
	if upgradingTurretGuard[veh] then
		return
	end

	local chassis = veh.PrimaryPart or (veh:FindFirstChild("Chassis") :: BasePart?)
	if not chassis or not chassis.Parent then
		return
	end

	local ownerPlr: Player? = player
	if not ownerPlr then
		local ownerId = tonumber(veh:GetAttribute("OwnerUserId")) or 0
		if ownerId > 0 then
			ownerPlr = Players:GetPlayerByUserId(ownerId)
		end
	end

	local existingTurret = veh:FindFirstChild("DefenderRoofTurret")
	local hintedWeaponId: string? = nil
	if existingTurret then
		local wAttr = existingTurret:GetAttribute("WeaponId")
		if type(wAttr) == "string" and wAttr ~= "" then
			hintedWeaponId = wAttr
		end
	end

	local weaponId, accentColor, baseDamage, baseRange, baseInterval, weaponLevel = resolveEquippedWeaponSpec(ownerPlr, hintedWeaponId)
	local turretCoreLvl = if ownerPlr then getPlayerUpgradeLevel(ownerPlr, "RoofTurretCore") else (tonumber(veh:GetAttribute("RoofTurretCoreLevel")) or 1)
	local reloadServosLvl = if ownerPlr then getPlayerUpgradeLevel(ownerPlr, "ReloadServos") else 1
	local vestOverclockBonus = if ownerPlr then math.max(0, tonumber(ownerPlr:GetAttribute("VestOverclockBonus")) or 0) else 0
	local vehicleType = VehicleCatalog.ResolveArchetypeId(tostring(veh:GetAttribute("VehicleType") or veh.Name))
	local exoticSpec = ROBUX_EXOTIC_FALLBACK_STATS[vehicleType]

	local coreDamageMult = (1.0 + (turretCoreLvl - 1) * 0.14) * (1.0 + vestOverclockBonus)
	local exoticDmgMult = if exoticSpec then exoticSpec.TurretDamageMult else 1.0
	local exoticFireRateMult = (if exoticSpec then exoticSpec.TurretFireRateMult else 1.0) * (1.0 + (reloadServosLvl - 1) * 0.012)
	local exoticRangeBonus = if exoticSpec then exoticSpec.TurretRangeBonus else 0

	local effectiveTurretDamage = math.round(baseDamage * coreDamageMult * exoticDmgMult)
	local effectiveTurretRange = math.round(baseRange + (turretCoreLvl - 1) * 6 + exoticRangeBonus)
	local effectiveFireInterval = math.max(0.09, (baseInterval / exoticFireRateMult) * math.max(0.55, 1.0 - (turretCoreLvl - 1) * 0.018))

	veh:SetAttribute("RoofTurretCoreLevel", turretCoreLvl)
	veh:SetAttribute("RoofTurretDamage", effectiveTurretDamage)
	veh:SetAttribute("RoofTurretRange", effectiveTurretRange)
	veh:SetAttribute("RoofTurretFireInterval", effectiveFireInterval)

	-- Starter "Compact" hatchback only mounts/enables its auto-firing roof turret once upgraded (Lv.2+) or Pass_TurretOverdrive is owned.
	-- Tier 2+ vehicles (Sedan, Muscle, Rally, SUV, etc.) always include their active roof turret!
	if vehicleType == "Compact" and not isCompactRoofTurretUnlocked(ownerPlr, veh) then
		veh:SetAttribute("RoofTurretActive", false)
		if existingTurret then
			existingTurret:Destroy()
		end
		return
	end
	veh:SetAttribute("RoofTurretActive", true)

	if existingTurret
		and existingTurret:IsA("Model")
		and existingTurret:GetAttribute("IsArmoredDualBarrelRWS") == true
		and existingTurret:GetAttribute("WeaponId") == weaponId
		and existingTurret:GetAttribute("RoofTurretCoreLevel") == turretCoreLvl
		and existingTurret.PrimaryPart ~= nil
	then
		existingTurret:SetAttribute("TurretDamage", effectiveTurretDamage)
		existingTurret:SetAttribute("TurretRange", effectiveTurretRange)
		existingTurret:SetAttribute("TurretFireInterval", effectiveFireInterval)
		return
	end

	upgradingTurretGuard[veh] = true
	if existingTurret then
		existingTurret:Destroy()
	end

	local roofTopY = tonumber(veh:GetAttribute("RoofTopY")) or 2.4
	local ringBaseY = math.max(1.96, roofTopY + 0.06)
	local hubPivotY = ringBaseY + 0.36
	local compatMountOffsetY = hubPivotY - 0.50
	local barrelScale = 1.0 + math.min(20, turretCoreLvl - 1) * 0.015

	local gunmetalRingCol = Color3.fromRGB(38, 44, 54)
	local armorHousingCol = Color3.fromRGB(48, 56, 68)
	local slopedGlacisCol = Color3.fromRGB(56, 64, 78)
	local cheekArmorCol = Color3.fromRGB(40, 47, 58)
	local barrelSteelCol = Color3.fromRGB(32, 38, 48)
	local pipColor = if vehicleType == "AlienMechAPC" then Color3.fromRGB(46, 236, 156) else accentColor

	local turretModel = Instance.new("Model")
	turretModel.Name = "DefenderRoofTurret"
	turretModel:SetAttribute("IsArmoredDualBarrelRWS", true)
	turretModel:SetAttribute("WeaponId", weaponId)
	turretModel:SetAttribute("WeaponLevel", weaponLevel)
	turretModel:SetAttribute("RoofTurretCoreLevel", turretCoreLvl)
	turretModel:SetAttribute("MountOffsetY", compatMountOffsetY)
	turretModel:SetAttribute("TurretDamage", effectiveTurretDamage)
	turretModel:SetAttribute("TurretRange", effectiveTurretRange)
	turretModel:SetAttribute("TurretFireInterval", effectiveFireInterval)

	-- 1. Low-profile gunmetal armored ring mount (NO giant glowing flat cyan disc!)
	local pedestal = Instance.new("Part")
	pedestal.Name = "TurretMountPedestal"
	pedestal.Shape = Enum.PartType.Cylinder
	pedestal.Size = Vector3.new(0.20, 1.92, 1.92)
	pedestal.Color = gunmetalRingCol
	pedestal.Material = Enum.Material.Metal
	pedestal.Reflectance = 0.16
	configureNonPhysicalTurretPart(pedestal)
	pedestal.CFrame = chassis.CFrame * CFrame.new(0, ringBaseY, 0.15) * CFrame.Angles(0, 0, math.rad(90))
	pedestal.Parent = turretModel

	local pedestalWeld = Instance.new("WeldConstraint")
	pedestalWeld.Name = "PedestalChassisWeld"
	pedestalWeld.Part0 = chassis
	pedestalWeld.Part1 = pedestal
	pedestalWeld.Parent = pedestal

	local bearingRace = Instance.new("Part")
	bearingRace.Name = "TurretMountBearingRace"
	bearingRace.Shape = Enum.PartType.Cylinder
	bearingRace.Size = Vector3.new(0.26, 1.44, 1.44)
	bearingRace.Color = Color3.fromRGB(26, 31, 40)
	bearingRace.Material = Enum.Material.Metal
	bearingRace.Reflectance = 0.14
	configureNonPhysicalTurretPart(bearingRace)
	bearingRace.CFrame = chassis.CFrame * CFrame.new(0, ringBaseY + 0.04, 0.15) * CFrame.Angles(0, 0, math.rad(90))
	bearingRace.Parent = turretModel

	local raceWeld = Instance.new("WeldConstraint")
	raceWeld.Name = "BearingPedestalWeld"
	raceWeld.Part0 = pedestal
	raceWeld.Part1 = bearingRace
	raceWeld.Parent = bearingRace

	-- 4 subtle recessed status pips around the gunmetal ring mount
	for pipIdx = 0, 3 do
		local ang = math.rad(pipIdx * 90 + 45)
		local pip = Instance.new("Part")
		pip.Name = "TurretMountStatusPip_" .. tostring(pipIdx + 1)
		pip.Size = Vector3.new(0.16, 0.05, 0.07)
		pip.Color = pipColor
		pip.Material = Enum.Material.Neon
		configureNonPhysicalTurretPart(pip)
		pip.CFrame = chassis.CFrame
			* CFrame.new(math.cos(ang) * 0.88, ringBaseY + 0.08, 0.15 + math.sin(ang) * 0.88)
			* CFrame.Angles(0, -ang, 0)
		pip.Parent = turretModel

		local pipWeld = Instance.new("WeldConstraint")
		pipWeld.Name = pip.Name .. "_Weld"
		pipWeld.Part0 = pedestal
		pipWeld.Part1 = pip
		pipWeld.Parent = pip
	end

	-- 2. Gimbal Swivel Hub (PrimaryPart, welded via TurretSwivelWeld for 360-deg yaw & pitch)
	local swivelHub = Instance.new("Part")
	swivelHub.Name = "TurretSwivelHub"
	swivelHub.Size = Vector3.new(0.94, 0.50, 1.04)
	swivelHub.Color = cheekArmorCol
	swivelHub.Material = Enum.Material.Metal
	swivelHub.Reflectance = 0.18
	configureNonPhysicalTurretPart(swivelHub)
	local hubOffset = CFrame.new(0, hubPivotY, 0.15)
	swivelHub.CFrame = chassis.CFrame * hubOffset
	swivelHub.Parent = turretModel

	local swivelWeld = Instance.new("Weld")
	swivelWeld.Name = "TurretSwivelWeld"
	swivelWeld.Part0 = chassis
	swivelWeld.Part1 = swivelHub
	swivelWeld.C0 = hubOffset
	swivelWeld.Parent = swivelHub

	local function addHubPart(
		className: string,
		partName: string,
		size: Vector3,
		color: Color3,
		material: Enum.Material,
		relCF: CFrame,
		refl: number?,
		shape: Enum.PartType?
	): BasePart
		local p = Instance.new(className) :: BasePart
		p.Name = partName
		p.Size = size
		p.Color = color
		p.Material = material
		p.Reflectance = refl or 0
		if shape and p:IsA("Part") then
			p.Shape = shape
		end
		configureNonPhysicalTurretPart(p)
		p.CFrame = swivelHub.CFrame * relCF
		p.Parent = turretModel
		local wc = Instance.new("WeldConstraint")
		wc.Name = partName .. "_Weld"
		wc.Part0 = swivelHub
		wc.Part1 = p
		wc.Parent = p
		return p
	end

	-- 3. Sculpted Sloped Armored Turret Housing, Side Optical Targeting Pod & Ammo Feed Drum
	addHubPart("Part", "TurretArmoredHousing", Vector3.new(1.22, 0.52, 1.52), armorHousingCol, Enum.Material.Metal, CFrame.new(0, 0.34, -0.04), 0.18)
	addHubPart("WedgePart", "TurretFrontGlacis", Vector3.new(1.16, 0.42, 0.58), slopedGlacisCol, Enum.Material.Metal, CFrame.new(0, 0.30, -1.06), 0.20)
	addHubPart(
		"WedgePart",
		"TurretUpperCrown",
		Vector3.new(1.02, 0.20, 1.28),
		slopedGlacisCol,
		Enum.Material.Metal,
		CFrame.new(0, 0.70, -0.02) * CFrame.Angles(0, math.rad(180), 0),
		0.20
	)
	addHubPart(
		"WedgePart",
		"TurretRearBustle",
		Vector3.new(1.08, 0.40, 0.44),
		gunmetalRingCol,
		Enum.Material.Metal,
		CFrame.new(0, 0.34, 0.92) * CFrame.Angles(0, math.rad(180), 0),
		0.16
	)

	for _, sx in ipairs({ -1, 1 }) do
		local sideTag = if sx < 0 then "L" else "R"
		addHubPart(
			"Part",
			"TurretCheekArmor" .. sideTag,
			Vector3.new(0.15, 0.46, 1.34),
			cheekArmorCol,
			Enum.Material.Metal,
			CFrame.new(sx * 0.64, 0.34, -0.06) * CFrame.Angles(0, 0, math.rad(-sx * 8)),
			0.16
		)
	end

	-- Right-side electro-optical targeting pod + recessed glowing lens
	addHubPart("Part", "TurretOpticsPod", Vector3.new(0.34, 0.32, 0.66), gunmetalRingCol, Enum.Material.Metal, CFrame.new(0.84, 0.38, -0.22), 0.16)
	addHubPart(
		"Part",
		"TurretOpticsHood",
		Vector3.new(0.10, 0.24, 0.24),
		Color3.fromRGB(22, 26, 34),
		Enum.Material.Metal,
		CFrame.new(0.84, 0.38, -0.56) * CFrame.Angles(0, math.rad(90), 0),
		0.10,
		Enum.PartType.Cylinder
	)
	addHubPart(
		"Part",
		"TurretOpticsLens",
		Vector3.new(0.05, 0.16, 0.16),
		pipColor,
		Enum.Material.Neon,
		CFrame.new(0.84, 0.38, -0.59) * CFrame.Angles(0, math.rad(90), 0),
		0,
		Enum.PartType.Cylinder
	)

	-- Left-side armored ammo feed drum + ribbed feed chute
	addHubPart(
		"Part",
		"TurretAmmoDrum",
		Vector3.new(0.70, 0.58, 0.58),
		gunmetalRingCol,
		Enum.Material.Metal,
		CFrame.new(-0.88, 0.30, 0.08) * CFrame.Angles(0, math.rad(90), 0),
		0.15,
		Enum.PartType.Cylinder
	)
	addHubPart("Part", "TurretAmmoFeedChute", Vector3.new(0.30, 0.20, 0.44), slopedGlacisCol, Enum.Material.DiamondPlate, CFrame.new(-0.68, 0.40, -0.02), 0.12)

	-- 4. Dual Gunmetal Rotary/Rail Barrels with Cooling Shrouds, Muzzle Brakes & Independent Recoil Welds
	local barrelLen = 1.78 * barrelScale
	local barrelCenterZ = -(1.42 + barrelLen * 0.42)
	for _, sx in ipairs({ -1, 1 }) do
		local sideTag = if sx < 0 then "L" else "R"
		local bx = sx * 0.25

		addHubPart(
			"Part",
			"TurretBarrelShroud" .. sideTag,
			Vector3.new(0.96 * barrelScale, 0.23, 0.23),
			cheekArmorCol,
			Enum.Material.Metal,
			CFrame.new(bx, 0.34, -1.26) * CFrame.Angles(0, math.rad(90), 0),
			0.18,
			Enum.PartType.Cylinder
		)

		local barrel = Instance.new("Part")
		barrel.Name = "TurretBarrel" .. sideTag
		barrel.Shape = Enum.PartType.Cylinder
		barrel.Size = Vector3.new(barrelLen, 0.14, 0.14)
		barrel.Color = barrelSteelCol
		barrel.Material = Enum.Material.Metal
		barrel.Reflectance = 0.24
		configureNonPhysicalTurretPart(barrel)
		local restBarrelC0 = CFrame.new(bx, 0.34, barrelCenterZ) * CFrame.Angles(0, math.rad(90), 0)
		barrel.CFrame = swivelHub.CFrame * restBarrelC0
		barrel:SetAttribute("RestBarrelC0", restBarrelC0)
		barrel.Parent = turretModel

		local bWeld = Instance.new("Weld")
		bWeld.Name = "TurretBarrelWeld" .. sideTag
		bWeld.Part0 = swivelHub
		bWeld.Part1 = barrel
		bWeld.C0 = restBarrelC0
		bWeld.Parent = barrel

		local muzzleBrake = Instance.new("Part")
		muzzleBrake.Name = "TurretMuzzleBrake" .. sideTag
		muzzleBrake.Size = Vector3.new(0.28, 0.20, 0.20)
		muzzleBrake.Color = slopedGlacisCol
		muzzleBrake.Material = Enum.Material.Metal
		muzzleBrake.Reflectance = 0.22
		configureNonPhysicalTurretPart(muzzleBrake)
		muzzleBrake.CFrame = barrel.CFrame * CFrame.new(-barrelLen * 0.5 - 0.08, 0, 0)
		muzzleBrake.Parent = turretModel

		local brakeWeld = Instance.new("WeldConstraint")
		brakeWeld.Name = muzzleBrake.Name .. "_Weld"
		brakeWeld.Part0 = barrel
		brakeWeld.Part1 = muzzleBrake
		brakeWeld.Parent = muzzleBrake

		addHubPart(
			"Part",
			"TurretRailCoil" .. sideTag,
			Vector3.new(0.04, 0.04, 0.72 * barrelScale),
			pipColor,
			Enum.Material.Neon,
			CFrame.new(bx, 0.46, -1.28),
			0
		)
	end

	-- 5. Centered Authoritative TurretMuzzle + MuzzleAttachment + MuzzleFlash Emitter
	local muzzleZ = barrelCenterZ - barrelLen * 0.5 - 0.22
	local muzzle = Instance.new("Part")
	muzzle.Name = "TurretMuzzle"
	muzzle.Size = Vector3.new(0.22, 0.16, 0.18)
	muzzle.Color = pipColor
	muzzle.Material = Enum.Material.Neon
	muzzle.Transparency = 1
	configureNonPhysicalTurretPart(muzzle)
	muzzle.CFrame = swivelHub.CFrame * CFrame.new(0, 0.34, muzzleZ)
	muzzle.Parent = turretModel

	local muzzleWeld = Instance.new("WeldConstraint")
	muzzleWeld.Name = "TurretMuzzle_Weld"
	muzzleWeld.Part0 = swivelHub
	muzzleWeld.Part1 = muzzle
	muzzleWeld.Parent = muzzle

	local muzzleAtt = Instance.new("Attachment")
	muzzleAtt.Name = "MuzzleAttachment"
	muzzleAtt.Parent = muzzle

	local flashEmitter = Instance.new("ParticleEmitter")
	flashEmitter.Name = "TurretMuzzleFlash"
	flashEmitter.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(245, 250, 255)),
		ColorSequenceKeypoint.new(0.4, pipColor),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 168, 54)),
	})
	flashEmitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.42),
		NumberSequenceKeypoint.new(0.5, 0.75),
		NumberSequenceKeypoint.new(1, 0.08),
	})
	flashEmitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.08),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	flashEmitter.LightEmission = 0.9
	flashEmitter.Lifetime = NumberRange.new(0.05, 0.09)
	flashEmitter.Speed = NumberRange.new(10, 18)
	flashEmitter.SpreadAngle = Vector2.new(14, 14)
	flashEmitter.EmissionDirection = Enum.NormalId.Front
	flashEmitter.Enabled = false
	flashEmitter.Parent = muzzleAtt

	local muzzleGlow = Instance.new("PointLight")
	muzzleGlow.Name = "TurretMuzzleGlow"
	muzzleGlow.Color = pipColor
	muzzleGlow.Brightness = 0
	muzzleGlow.Range = 10
	muzzleGlow.Shadows = false
	muzzleGlow.Parent = muzzle

	turretModel.PrimaryPart = swivelHub
	turretRefCache[turretModel] = {
		SwivelHub = swivelHub,
		SwivelWeld = swivelWeld,
		BarrelL = turretModel:FindFirstChild("TurretBarrelL") :: BasePart?,
		BarrelWeldL = nil,
		BarrelR = turretModel:FindFirstChild("TurretBarrelR") :: BasePart?,
		BarrelWeldR = nil,
		Muzzle = muzzle,
		MuzzleGlow = muzzleGlow,
		MuzzleFlash = flashEmitter,
	}
	do
		local refs = turretRefCache[turretModel]
		if refs.BarrelL then
			refs.BarrelWeldL = refs.BarrelL:FindFirstChild("TurretBarrelWeldL") :: Weld?
		end
		if refs.BarrelR then
			refs.BarrelWeldR = refs.BarrelR:FindFirstChild("TurretBarrelWeldR") :: Weld?
		end
	end
	local group = vehicleGroupFor(veh)
	if group then
		for _, ch in ipairs(turretModel:GetChildren()) do
			if ch:IsA("BasePart") then
				setPartCollisionGroup(ch, group)
			end
		end
	end
	turretModel.Parent = veh
	upgradingTurretGuard[veh] = nil
end

local function installSharedRoofTurretHook()
	local sharedTbl = shared :: any
	sharedTbl._attachWoDRoofTurret = attachOrUpdateArmoredRoofTurret
end
installSharedRoofTurretHook()
task.defer(installSharedRoofTurretHook)
task.delay(0.35, installSharedRoofTurretHook)

local function aimAndAutoFireArmoredRoofTurret(player: Player, veh: Model, now: number)
	if not veh or not veh.Parent or veh:GetAttribute("IsWrecked") == true then
		return
	end
	local chassis = veh.PrimaryPart or (veh:FindFirstChild("Chassis") :: BasePart?)
	if not chassis then
		return
	end

	local vType = VehicleCatalog.ResolveArchetypeId(tostring(veh:GetAttribute("VehicleType") or veh.Name))
	if vType == "Compact" and not isCompactRoofTurretUnlocked(player, veh) then
		local lockedTurret = veh:FindFirstChild("DefenderRoofTurret")
		if lockedTurret then
			lockedTurret:Destroy()
		end
		return
	end

	local turret = veh:FindFirstChild("DefenderRoofTurret")
	if not (turret and turret:IsA("Model") and turret:GetAttribute("IsArmoredDualBarrelRWS") == true) then
		attachOrUpdateArmoredRoofTurret(player, veh)
		turret = veh:FindFirstChild("DefenderRoofTurret")
	end
	if not (turret and turret:IsA("Model")) then
		return
	end

	local hasAutoFireEnabled = (vType ~= "Compact") or isCompactRoofTurretUnlocked(player, veh)

	if
		player:GetAttribute("InCommandLobby") == true
		or player:GetAttribute("StoryCutscenePlaying") == true
		or player:GetAttribute("WODIntroCamActive") == true
		or player:GetAttribute("TutorialPauseActive") == true
	then
		if turret:GetAttribute("TargetAimPos") ~= nil then
			turret:SetAttribute("TargetAimPos", nil)
		end
		return
	end

	local driver = getDriverFromVehicle(veh)
	local hasHumanDriver = (driver ~= nil)
	if driver ~= player then
		-- Never auto-fire an unoccupied parked vehicle turret during Wave 1 / onboarding tutorial
		-- so the player's parked car at HQ never steals their starter Wave 1 kills!
		local curWaveNum = tonumber(player:GetAttribute("MissionNumber")) or 1
		if not hasAutoFireEnabled or curWaveNum <= 1 or player:GetAttribute("CoachV15Completed") ~= true then
			if turret:GetAttribute("TargetAimPos") ~= nil then
				turret:SetAttribute("TargetAimPos", nil)
			end
			return
		end
		local char = player.Character
		local hrp = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil
		if not hrp or (hrp.Position - chassis.Position).Magnitude > 48 then
			if turret:GetAttribute("TargetAimPos") ~= nil then
				turret:SetAttribute("TargetAimPos", nil)
			end
			return
		end
	end

	local maxRange = tonumber(turret:GetAttribute("TurretRange")) or tonumber(veh:GetAttribute("RoofTurretRange")) or 115
	local maxRangeSq = maxRange * maxRange
	local chassisPos = chassis.Position

	local bestMinion: Model? = nil
	local bestMinionPos: Vector3? = nil
	local bestMinionDistSq = maxRangeSq

	local bestElite: Model? = nil
	local bestElitePos: Vector3? = nil
	local bestEliteDistSq = maxRangeSq

	local bestBoss: Model? = nil
	local bestBossPos: Vector3? = nil
	local bestBossDistSq = maxRangeSq

	for i = 1, #cachedServerAliens do
		local inst = cachedServerAliens[i]
		if inst.Parent ~= nil and inst:GetAttribute("IsDestroyed") ~= true then
			local hp = tonumber(inst:GetAttribute("AlienHP") or inst:GetAttribute("Health") or inst:GetAttribute("BossHP"))
			if hp == nil or hp > 0 then
				local root = resolveCachedServerAlienRoot(inst)
				if root then
					local aimPos = root.Position + Vector3.new(0, math.min(2.2, root.Size.Y * 0.35), 0)
					local dx = aimPos.X - chassisPos.X
					local dy = aimPos.Y - chassisPos.Y
					local dz = aimPos.Z - chassisPos.Z
					local dSq = dx * dx + dy * dy + dz * dz
					if dSq <= maxRangeSq then
						local archetype = tostring(inst:GetAttribute("AlienArchetype") or "")
						local isBossTarget = (inst:GetAttribute("IsBoss") == true)
							or (inst:GetAttribute("IsMissionBoss") == true)
							or (inst:GetAttribute("IsBossTarget") == true)
							or (inst:GetAttribute("BossHP") ~= nil)
							or CollectionService:HasTag(inst, "MissionBossTarget")
							or (archetype == "OverlordTitanBoss")
							or (archetype == "CyberMechBehemoth")
							or (string.find(inst.Name, "Boss", 1, true) ~= nil)
						local isHeavyElite = (not isBossTarget)
							and (archetype == "GoliathBrute" or inst:GetAttribute("IsHeavyElite") == true)

						if isBossTarget then
							if dSq <= bestBossDistSq then
								bestBossDistSq = dSq
								bestBoss = inst
								bestBossPos = aimPos
							end
						elseif isHeavyElite then
							if dSq <= bestEliteDistSq then
								bestEliteDistSq = dSq
								bestElite = inst
								bestElitePos = aimPos
							end
						else
							-- Always prioritize nearby small swarm minions first so players actively engage Bosses themselves!
							if dSq <= bestMinionDistSq then
								bestMinionDistSq = dSq
								bestMinion = inst
								bestMinionPos = aimPos
							end
						end
					end
				end
			end
		end
	end

	local bestAlien: Model? = bestMinion or bestElite or bestBoss
	local bestPos: Vector3? = if bestMinion
		then bestMinionPos
		elseif bestElite then bestElitePos
		else bestBossPos
	local targetIsBoss = (bestAlien ~= nil and bestAlien == bestBoss and bestMinion == nil and bestElite == nil)

	if not bestAlien or not bestPos then
		if turret:GetAttribute("TargetAimPos") ~= nil then
			turret:SetAttribute("TargetAimPos", nil)
		end
		return
	end

	-- Publish TargetAimPos when moved by > 0.5 studs. NEVER mutate swivelWeld.C0 or TurretBarrelWeld.C0 on the Server
	-- when a human driver owns network physics of the vehicle (eliminates live PS5/Tablet server-replication rubber-banding)!
	local prevAimPos = turret:GetAttribute("TargetAimPos")
	if typeof(prevAimPos) ~= "Vector3" or ((prevAimPos :: Vector3) - bestPos).Magnitude > 0.5 then
		turret:SetAttribute("TargetAimPos", bestPos)
	end

	local refs = turretRefCache[turret]
	local mountOffsetY = tonumber(turret:GetAttribute("MountOffsetY")) or 2.0
	local hubLocalPos = Vector3.new(0, mountOffsetY + 0.50, 0.15)
	if not hasHumanDriver then
		local swivelWeld: Weld? = if refs then refs.SwivelWeld else nil
		if not swivelWeld then
			local hub = turret:FindFirstChild("TurretSwivelHub") :: BasePart?
			swivelWeld = if hub then (hub:FindFirstChild("TurretSwivelWeld") :: Weld?) else nil
		end
		if swivelWeld then
			local localTarget = chassis.CFrame:PointToObjectSpace(bestPos) - hubLocalPos
			local horizDist = math.sqrt(localTarget.X * localTarget.X + localTarget.Z * localTarget.Z)
			if horizDist > 0.35 then
				local yaw = math.atan2(-localTarget.X, -localTarget.Z)
				local pitch = math.clamp(math.atan2(localTarget.Y, math.max(0.5, horizDist)), math.rad(-18), math.rad(50))
				swivelWeld.C0 = CFrame.new(hubLocalPos) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)
			end
		end
	end

	if not hasAutoFireEnabled then
		return
	end

	local fireInterval = tonumber(turret:GetAttribute("TurretFireInterval"))
		or tonumber(veh:GetAttribute("RoofTurretFireInterval"))
		or 0.28
	local lastShot = lastAutoTurretShotAt[veh] or 0
	if (now - lastShot) < fireInterval then
		return
	end
	lastAutoTurretShotAt[veh] = now

	local muzzle: BasePart? = if refs then refs.Muzzle else (turret:FindFirstChild("TurretMuzzle") :: BasePart?)
	local origin: Vector3
	if hasHumanDriver then
		local hubWorld = chassis.CFrame:PointToWorldSpace(hubLocalPos + Vector3.new(0, 0.34, 0))
		local toTarget = bestPos - hubWorld
		origin = if toTarget.Magnitude > 0.5 then (hubWorld + toTarget.Unit * 2.05) else hubWorld
	else
		origin = if muzzle then muzzle.Position else (chassis.Position + Vector3.new(0, 3.2, 0))
	end
	local weaponId = tostring(turret:GetAttribute("WeaponId") or "StarterBlaster")
	local rawTurretDmg = tonumber(turret:GetAttribute("TurretDamage")) or 28
	local bossScale = if targetIsBoss then 0.45 else 1.0
	local dealt = math.max(1, math.floor(rawTurretDmg * bossScale + 0.5))

	pulseArmoredTurretRecoilAndFlash(turret, nil, not hasHumanDriver)
	if muzzle then
		local zap = Instance.new("Sound")
		zap.Name = "RWSAutoTurretShot"
		zap.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		zap.Volume = 0.16
		zap.PlaybackSpeed = 1.38 + (math.random() - 0.5) * 0.08
		zap.RollOffMaxDistance = 85
		zap.Parent = muzzle
		zap:Play()
		Debris:AddItem(zap, 0.55)
	end

	AlienWeaponDamageBindable:Fire(player, bestAlien, dealt, weaponId, 0, bestPos, {
		FromRoofTurret = true,
		UnoccupiedAutoTurret = (not hasHumanDriver),
	})
	if bestAlien:GetAttribute("IsRoamingPatrolAlien") == true then
		RoamingAlienDamageBindable:Fire(player, bestAlien, dealt, bestPos)
	end
	WeaponFXBroadcastRemote:FireAllClients(player, weaponId, origin, bestPos, true, dealt)
end

function ApplyCustomizationToVehicle(player: Player, model: Model)
	if not model or not model.Parent then
		return
	end
	local vehicleType = tostring(model:GetAttribute("VehicleType") or "Compact")
	local cfg = VehicleCatalog.GetConfig(vehicleType)
	local cOpts = getPlayerCustomizationOptions(player, cfg)
	VehicleCatalog.ApplyCustomization(model, cOpts)
	applyRebirthLook(player, model)
	applyPlayerVehicleCollisionGroup(player, model)
end

-- Applies live Garage Upgrades (1-based Lv.1..10; stock Lv.1 adds zero unowned visual meshes!)
function ApplyUpgradesToVehicle(player: Player, model: Model)
	if not model or not model.Parent then
		return
	end
	local vehicleType = VehicleCatalog.ResolveArchetypeId(tostring(model:GetAttribute("VehicleType") or "Compact"))
	local cfg = VehicleCatalog.GetConfig(vehicleType)
	local baseSpeed, baseAccel, baseMaxHealth, baseSmashTier, baseRamMult, baseNitroCap, exoticSpec =
		resolveAuthoritativeVehicleStats(vehicleType, cfg)

	local engineLvl = getPlayerUpgradeLevel(player, "Engine")
	local armorLvl = getPlayerUpgradeLevel(player, "Armor")
	local nitroLvl = getPlayerUpgradeLevel(player, "Nitro")
	local plowLvl = getPlayerUpgradeLevel(player, "Plow")
	local magnetLvl = getPlayerUpgradeLevel(player, "Magnet")
	local turretCoreLvl = getPlayerUpgradeLevel(player, "RoofTurretCore")
	local spikedGadget = hasPlayerSpikedDozerBlade(player)

	local engineSteps = math.max(0, engineLvl - 1)
	local armorSteps = math.max(0, armorLvl - 1)
	local nitroSteps = math.max(0, nitroLvl - 1)
	local plowSteps = math.max(0, plowLvl - 1)
	local turboSteps = math.max(0, getPlayerUpgradeLevel(player, "Turbo") - 1)

	local effectiveMaxSpeed = math.round(baseSpeed * (1 + engineSteps * 0.03))
	local effectiveAccel = math.round(baseAccel * (1 + turboSteps * 0.04 + engineSteps * 0.015))
	local effectiveMaxHealth = math.round(baseMaxHealth * (1 + armorSteps * 0.12))
	local effectiveNitroCap = baseNitroCap * (1 + nitroSteps * 0.06)
	local effectiveRamMult = baseRamMult * (1 + plowSteps * 0.10) + (if spikedGadget then 0.25 else 0)

	local prevMax = tonumber(model:GetAttribute("MaxHealth")) or baseMaxHealth
	local prevHealth = tonumber(model:GetAttribute("Health")) or prevMax
	local healthRatio = math.clamp(prevHealth / math.max(1, prevMax), 0.1, 1)
	local newHealth = math.round(effectiveMaxHealth * healthRatio)

	model:SetAttribute("EngineLevel", engineLvl)
	model:SetAttribute("ArmorLevel", armorLvl)
	model:SetAttribute("NitroLevel", nitroLvl)
	model:SetAttribute("PlowLevel", plowLvl)
	model:SetAttribute("MagnetLevel", magnetLvl)
	model:SetAttribute("RoofTurretCoreLevel", turretCoreLvl)
	model:SetAttribute("SpikedDozerBlade", spikedGadget)
	model:SetAttribute("BaseSmashTier", baseSmashTier)
	model:SetAttribute("MaxSpeed", effectiveMaxSpeed)
	model:SetAttribute("TopSpeed", effectiveMaxSpeed)
	model:SetAttribute("Acceleration", effectiveAccel)
	model:SetAttribute("MaxHealth", effectiveMaxHealth)
	model:SetAttribute("Health", newHealth)
	model:SetAttribute("NitroCapacity", effectiveNitroCap)
	model:SetAttribute("RamMultiplier", effectiveRamMult)
	if exoticSpec then
		model:SetAttribute("IsRobuxExotic", true)
		model:SetAttribute("BuiltInAutoTurret", exoticSpec.BuiltInAutoTurret)
		model:SetAttribute("ExoticTurretFireRateMult", exoticSpec.TurretFireRateMult)
		model:SetAttribute("ExoticTurretDamageMult", exoticSpec.TurretDamageMult)
	end

	local seat = model:FindFirstChild("DriveSeat") :: VehicleSeat?
	if seat then
		seat.MaxSpeed = 0
		seat.Torque = 0
		seat.TurnSpeed = cfg.TurnSpeed
	end

	-- Pass 1-based levels (1..10): VehicleCatalog normalizes Lv.1 -> 0 meshes, Lv.2..10 -> 4 subtle visual stages
	VehicleCatalog.AttachVisualUpgrades(model, {
		Engine = engineLvl,
		Armor = armorLvl,
		Nitro = nitroLvl,
		Plow = plowLvl,
		Magnet = magnetLvl,
		SpikedDozerBlade = spikedGadget,
		IsZeroBased = false,
		AccentColor = cfg.AccentColor,
	})

	attachOrUpdateArmoredRoofTurret(player, model)
	enforceSmoothVehicleSurfacesAndPurgeForeignJoints(model)

	local driver = getDriverFromVehicle(model)
	if driver == player then
		player:SetAttribute("VehicleMaxHealth", effectiveMaxHealth)
		player:SetAttribute("VehicleHealth", newHealth)
	end
	ApplyCustomizationToVehicle(player, model)
	lastUpgradesStamp[model] = { UserId = player.UserId, At = os.clock() }
end

local function applyDamageToVehicle(model: Model, amount: number, attacker: Player?)
	if not model or not model.Parent then
		return
	end
	if model:GetAttribute("IsWrecked") == true then
		return
	end

	local now = os.clock()
	if lastDamageAt[model] and now - lastDamageAt[model] < 0.08 then
		return
	end
	lastDamageAt[model] = now

	local armorLvl = tonumber(model:GetAttribute("ArmorLevel")) or 1
	local damageReduction = math.clamp(1.0 - (armorLvl - 1) * 0.08, 0.55, 1.0)
	local finalDamage = math.max(1, math.round(amount * damageReduction))

	local currentHealth = tonumber(model:GetAttribute("Health")) or 100
	local maxHealth = tonumber(model:GetAttribute("MaxHealth")) or 100
	local newHealth = math.max(0, currentHealth - finalDamage)
	model:SetAttribute("Health", newHealth)

	updateDamageVFX(model)

	local driver = getDriverFromVehicle(model)
	if driver then
		driver:SetAttribute("VehicleHealth", newHealth)
		driver:SetAttribute("VehicleMaxHealth", maxHealth)
	end
	updatePanelDamage(model, driver)

	if newHealth <= 0 then
		model:SetAttribute("IsWrecked", true)
		model:SetAttribute("IsDestroyed", true)
		local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
		local pos = if chassis then chassis.Position else Vector3.new(0, 5, 0)

		ExplosionEffectRemote:FireAllClients(pos, 18)

		if attacker then
			local coinReward = tonumber(model:GetAttribute("CoinReward")) or 25
			DestructionBindable:Fire(attacker, {
				Type = tostring(model:GetAttribute("DisplayName") or model.Name),
				CashReward = coinReward * 2,
				Position = pos,
				IsExplosion = true,
				Heat = 15,
			})
		end

		local seat = model:FindFirstChild("DriveSeat") :: VehicleSeat?
		if seat and seat.Occupant then
			local hum = seat.Occupant
			hum.Sit = false
			local hrp = hum.Parent and hum.Parent:FindFirstChild("HumanoidRootPart") :: BasePart?
			if hrp then
				hrp.AssemblyLinearVelocity = Vector3.new(0, 42, 0)
			end
		end

		if chassis then
			chassis.AssemblyLinearVelocity = Vector3.new(math.random(-18, 18), 32, math.random(-18, 18))
		end

		local ownerId = tonumber(model:GetAttribute("OwnerUserId")) or 0
		if ownerId > 0 then
			task.delay(4.0, function()
				if model.Parent then
					repairVehicle(model, true)
				end
			end)
		else
			task.delay(8.0, function()
				if model.Parent then
					repairVehicle(model, false)
				end
			end)
		end
	end
end

--------------------------------------------------------------------------------
-- Seated Character Visibility & Cabin Silhouette
--------------------------------------------------------------------------------
local function ensureCabinDriverSilhouette(model: Model)
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	if not chassis then
		return
	end
	if model:FindFirstChild("DriverSilhouetteHelmet") then
		return
	end
	local h = chassis.Size.Y
	local cabH = math.max(3.4, h * 1.38)
	local seat = model:FindFirstChild("DriveSeat") :: BasePart?
	local seatZ = if seat then chassis.CFrame:PointToObjectSpace(seat.Position).Z else 0

	local helmet = Instance.new("Part")
	helmet.Name = "DriverSilhouetteHelmet"
	helmet.Shape = Enum.PartType.Ball
	helmet.Size = Vector3.new(1.1, 1.1, 1.1)
	helmet.Color = DEFAULT_DRIVER_SKIN
	helmet.Material = Enum.Material.SmoothPlastic
	helmet.TopSurface = Enum.SurfaceType.Smooth
	helmet.BottomSurface = Enum.SurfaceType.Smooth
	helmet.CanCollide = false
	helmet.Massless = true
	helmet.Transparency = 1
	helmet:SetAttribute("DriverFigure", true)
	helmet.CFrame = chassis.CFrame * CFrame.new(0, h * 0.5 + cabH * 0.56, seatZ + 0.04)
	helmet.Parent = model

	local weld = Instance.new("Weld")
	weld.Name = "DriverSilhouetteHelmet_Weld"
	weld.Part0 = chassis
	weld.Part1 = helmet
	weld.C0 = CFrame.new(0, h * 0.5 + cabH * 0.56, seatZ + 0.04)
	weld.Parent = helmet
end

local function shouldHideSeatedCharacterPart(inst: Instance, character: Model): boolean
	if inst:IsA("BasePart") then
		if inst.Name == "HumanoidRootPart" then
			return false
		end
		if inst.Name == "Head"
			or inst.Name == "UpperTorso"
			or inst.Name == "Torso"
			or inst.Name:find("Arm") ~= nil
			or inst.Name:find("Hand") ~= nil
		then
			return true
		end
		if inst:FindFirstAncestorOfClass("Accessory") or inst:FindFirstAncestorOfClass("Hat") or inst:FindFirstAncestorOfClass("Tool") then
			return true
		end
		for _, weaponContainerName in ipairs({ "EquippedDefenderWeapon", "EquippedWeaponModel", "WeaponModel", "ArmorVest3DModel" }) do
			local wContainer = character:FindFirstChild(weaponContainerName)
			if wContainer and inst:IsDescendantOf(wContainer) then
				return true
			end
		end
		if inst:GetAttribute("IsWeaponModel") == true or inst:GetAttribute("WeaponId") ~= nil or inst:GetAttribute("ArmorVestId") ~= nil then
			return true
		end
		local wodFolder = character:FindFirstChild("WODAvatarAttachments")
		if wodFolder and inst:IsDescendantOf(wodFolder) then
			return true
		end
		if inst.Name:find("AvatarCustomAccessory") ~= nil or inst:GetAttribute("AvatarCustomAccessory") == true then
			return true
		end
		if CollectionService:HasTag(inst, "AvatarCustomAccessory") then
			return true
		end
	elseif inst:IsA("Decal") or inst:IsA("Texture") then
		local parent = inst.Parent
		if parent and (parent.Name == "Head" or parent:FindFirstAncestorOfClass("Accessory") ~= nil) then
			return true
		end
	end
	return false
end

local function setSeatedCharacterHidden(character: Model?, vehicleModel: Model?, hide: boolean)
	if vehicleModel and hide then
		ensureCabinDriverSilhouette(vehicleModel)
	end
	if not character then
		return
	end
	for _, desc in ipairs(character:GetDescendants()) do
		if shouldHideSeatedCharacterPart(desc, character) then
			if desc:IsA("BasePart") or desc:IsA("Decal") or desc:IsA("Texture") then
				local target = desc :: any
				if hide then
					if desc:GetAttribute("PreSeatTransparency") == nil and target.Transparency < 0.99 then
						desc:SetAttribute("PreSeatTransparency", target.Transparency)
					end
					target.Transparency = 1
				else
					local saved = tonumber(desc:GetAttribute("PreSeatTransparency"))
					if saved == nil or saved >= 0.99 then
						saved = 0
					end
					target.Transparency = saved
					desc:SetAttribute("PreSeatTransparency", nil)
				end
			end
		end
	end
end

--------------------------------------------------------------------------------
-- Hook Vehicle Seat Occupancy, Resting Colliders, Ownership Gate & Prompts
--------------------------------------------------------------------------------
local function canPlayerDriveVehicle(player: Player, model: Model): (boolean, string)
	local vType = VehicleCatalog.ResolveArchetypeId(tostring(model:GetAttribute("VehicleType") or model.Name))
	local ownerId = tonumber(model:GetAttribute("OwnerUserId")) or 0
	if ownerId == player.UserId then
		return true, vType
	end
	if not isVehicleUnlockedForPlayer(player, vType) then
		return false, vType
	end
	return true, vType
end

-- Returns true for anchored turntable display cars, podium statues & anchored street props
-- so VehicleService never unanchors or enables resting wheel colliders on rotating displays!
local function isNonDrivableShowcaseDisplay(model: Model): boolean
	if not model or not model.Parent then
		return true
	end
	if model:GetAttribute("IsShowcaseDisplay") == true
		or model:GetAttribute("IsPodiumStatue") == true
		or model:GetAttribute("StreetPropVehicle") == true
	then
		return true
	end
	if CollectionService:HasTag(model, "ShowcaseDisplayCar")
		or CollectionService:HasTag(model, "RebirthPodiumStatue")
		or CollectionService:HasTag(model, "ShowroomDisplay")
	then
		return true
	end
	if not CollectionService:HasTag(model, "Vehicle") then
		return true
	end
	local p = model.Parent
	while p and p ~= Workspace do
		if CollectionService:HasTag(p, "VehicleShowcasePad")
			or CollectionService:HasTag(p, "ShowroomTurntable")
			or p:GetAttribute("ShowcaseVehicleId") ~= nil
		then
			return true
		end
		p = p.Parent
	end
	return false
end

local function hookVehicleModel(model: Model)
	if hookedVehicles[model] or isNonDrivableShowcaseDisplay(model) then
		return
	end
	local conns: { RBXScriptConnection } = {}
	hookedVehicles[model] = conns

	local seat = model:FindFirstChild("DriveSeat") :: VehicleSeat?
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	if not seat or not chassis or seat.Disabled then
		hookedVehicles[model] = nil
		return
	end

	unanchorModel(model)
	enforceSmoothVehicleSurfacesAndPurgeForeignJoints(model)
	ensureCabinDriverSilhouette(model)
	setDriverFigureVisible(model, seat.Occupant ~= nil)

	table.insert(
		conns,
		model.ChildAdded:Connect(function(child: Instance)
			if child.Name == "DefenderRoofTurret" and child:GetAttribute("IsArmoredDualBarrelRWS") ~= true then
				task.defer(function()
					if model.Parent and child.Parent == model and child:GetAttribute("IsArmoredDualBarrelRWS") ~= true then
						local ownerId = tonumber(model:GetAttribute("OwnerUserId")) or 0
						local ownerPlr = if ownerId > 0 then Players:GetPlayerByUserId(ownerId) else getDriverFromVehicle(model)
						attachOrUpdateArmoredRoofTurret(ownerPlr, model)
					end
				end)
			end
		end)
	)

	local isTraffic = isTrafficLikeVehicle(model)
	if isTraffic then
		setWheelCollidersResting(model, false)
		applyTrafficCollisionGroup(model)
	else
		setWheelCollidersResting(model, seat.Occupant == nil)
	end

	local prompt = seat:FindFirstChild("EnterVehiclePrompt") :: ProximityPrompt?
	if prompt then
		table.insert(
			conns,
			prompt.Triggered:Connect(function(player: Player)
				local char = player.Character
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				if not hum or hum.Health <= 0 then
					return
				end
				local allowed, vType = canPlayerDriveVehicle(player, model)
				if not allowed then
					notifyLockedVehicle(player, vType, model)
					return
				end
				if seat.Occupant and seat.Occupant ~= hum then
					local occPlayer = Players:GetPlayerFromCharacter(seat.Occupant.Parent)
					if not occPlayer then
						seat.Occupant.Sit = false
					else
						return
					end
				end
				seat:Sit(hum)
			end)
		)
	end

	local currentDriver: Player? = nil
	local currentDriverChar: Model? = nil
	local charDescendantConn: RBXScriptConnection? = nil

	table.insert(
		conns,
		seat:GetPropertyChangedSignal("Occupant"):Connect(function()
			local occupant = seat.Occupant
			if occupant then
				local char = occupant.Parent :: Model?
				local player = if char then Players:GetPlayerFromCharacter(char) else nil

				-- Enforce ownership gate even if player walked directly onto the seat TouchTransmitter!
				if player then
					local allowed, lockedType = canPlayerDriveVehicle(player, model)
					if not allowed then
						notifyLockedVehicle(player, lockedType, model)
						occupant.Sit = false
						setWheelCollidersResting(model, not isTrafficLikeVehicle(model))
						if char then
							local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
							if hrp then
								local sideOut = chassis.CFrame * CFrame.new(-(chassis.Size.X * 0.5 + 3.4), 1.6, 0)
								hrp.CFrame = CFrame.new(sideOut.Position, sideOut.Position + chassis.CFrame.LookVector)
								hrp.AssemblyLinearVelocity = Vector3.zero
							end
						end
						return
					end
				end

				-- Occupied: disable resting wheel colliders so client hover suspension glides smoothly over curbs!
				setWheelCollidersResting(model, false)

				if char then
					currentDriverChar = char
					setSeatedCharacterHidden(char, model, true)
					setDriverFigureVisible(model, true, getPlayerSkinColor(player))
					if charDescendantConn then
						charDescendantConn:Disconnect()
					end
					charDescendantConn = char.DescendantAdded:Connect(function()
						if seat.Occupant == occupant then
							task.defer(setSeatedCharacterHidden, char, model, true)
						end
					end)
				end

				if player then
					currentDriver = player
					if prompt then
						prompt.Enabled = false
					end

					unanchorModel(model)
					setModelNetworkOwner(model, player)

					local ownerId = tonumber(model:GetAttribute("OwnerUserId")) or 0
					if ownerId == 0 or ownerId == player.UserId then
						model:SetAttribute("OwnerUserId", player.UserId)
						model:SetAttribute("OwnerName", player.Name)
						model:SetAttribute("Owner", player.Name)
						model:SetAttribute("IsTraffic", false)
						CollectionService:RemoveTag(model, "TrafficVehicle")
						CollectionService:RemoveTag(model, "AITrafficVehicle")
						playerVehicles[player.UserId] = model
						local stamp = lastUpgradesStamp[model]
						if not (stamp and stamp.UserId == player.UserId and (os.clock() - stamp.At) < 0.75) then
							ApplyUpgradesToVehicle(player, model)
						end
					end
					publishDamageRatio(model, player)

					local vType = tostring(model:GetAttribute("VehicleType") or model.Name)
					local vName = tostring(model:GetAttribute("DisplayName") or vType)
					local hp = tonumber(model:GetAttribute("Health")) or 100
					local maxHp = tonumber(model:GetAttribute("MaxHealth")) or 100
					local topSpeed = tonumber(model:GetAttribute("MaxSpeed")) or 64
					local nitroCap = tonumber(model:GetAttribute("NitroCapacity")) or 4.0

					player:SetAttribute("InVehicle", true)
					player:SetAttribute("IsDriving", true)
					player:SetAttribute("CurrentVehicleType", vType)
					player:SetAttribute("CurrentVehicleName", vName)
					player:SetAttribute("VehicleHealth", hp)
					player:SetAttribute("VehicleMaxHealth", maxHp)

					VehicleEnteredRemote:FireClient(player, {
						VehicleClass = vType,
						VehicleName = vName,
						Health = hp,
						MaxHealth = maxHp,
						TopSpeed = topSpeed,
						NitroDuration = nitroCap,
						NitroCooldown = 4.0,
						Model = model,
					})
				end
			else
				if charDescendantConn then
					charDescendantConn:Disconnect()
					charDescendantConn = nil
				end
				if currentDriverChar and currentDriverChar.Parent then
					setSeatedCharacterHidden(currentDriverChar, model, false)
				end
				currentDriverChar = nil
				setDriverFigureVisible(model, false)

				-- Unoccupied: reset active VFX, damp residual spin, enable resting wheel colliders, and hand off ownership cleanly
				resetServerVehicleVFX(model)
				if chassis.Parent then
					chassis.AssemblyAngularVelocity = Vector3.zero
					local curVel = chassis.AssemblyLinearVelocity
					local horizMag = Vector3.new(curVel.X, 0, curVel.Z).Magnitude
					if horizMag < 6.5 then
						chassis.AssemblyLinearVelocity = Vector3.new(0, math.min(0, curVel.Y), 0)
					end
				end
				if model.Parent and not isTrafficLikeVehicle(model) then
					if hasActiveBossRepulsorKnockback(model, chassis) then
						task.delay(0.45, function()
							if model.Parent and seat.Occupant == nil and not isTrafficLikeVehicle(model) then
								setWheelCollidersResting(model, true)
							end
						end)
					else
						setWheelCollidersResting(model, true)
					end
				end

				if prompt then
					prompt.Enabled = true
				end
				setModelNetworkOwner(model, nil)

				if currentDriver and currentDriver.Parent then
					currentDriver:SetAttribute("InVehicle", false)
					currentDriver:SetAttribute("IsDriving", false)
					VehicleExitedRemote:FireClient(currentDriver, model)
				end
				currentDriver = nil
			end
		end)
	)

	for _, repulsorAttr in ipairs({ "SeismicRepulsorImpulse", "BossRepulsorImpulse", "RepulsorKnockbackVelocity" }) do
		table.insert(
			conns,
			model:GetAttributeChangedSignal(repulsorAttr):Connect(function()
				local rawImp = model:GetAttribute(repulsorAttr)
				if typeof(rawImp) == "Vector3" and (rawImp :: Vector3).Magnitude > 0.5 then
					applyBossSeismicRepulsorImpulseToVehicle(model, rawImp :: Vector3)
				end
			end)
		)
	end

	table.insert(
		conns,
		model:GetAttributeChangedSignal("Health"):Connect(function()
			updateDamageVFX(model)
			local hp = tonumber(model:GetAttribute("Health")) or 100
			local maxHp = math.max(1, tonumber(model:GetAttribute("MaxHealth")) or 100)
			local driver = getDriverFromVehicle(model)
			if hp >= maxHp - 0.001 then
				restorePanels(model, driver)
			else
				updatePanelDamage(model, driver)
			end
		end)
	)

	table.insert(
		conns,
		model.AncestryChanged:Connect(function(_, parent)
			if not parent then
				if charDescendantConn then
					charDescendantConn:Disconnect()
					charDescendantConn = nil
				end
				if currentDriverChar and currentDriverChar.Parent then
					setSeatedCharacterHidden(currentDriverChar, model, false)
					currentDriverChar = nil
				end
				local list = hookedVehicles[model]
				if list then
					for _, c in ipairs(list) do
						c:Disconnect()
					end
					hookedVehicles[model] = nil
				end
				lastDamageAt[model] = nil
				flippedSinceByVehicle[model] = nil
			end
		end)
	)
end

--------------------------------------------------------------------------------
-- Spawning Player Vehicles (Staggered, Grounded, Hot-Swap Safe) & Curb Fleet
--------------------------------------------------------------------------------
function SpawnPlayerVehicle(
	player: Player,
	requestedType: string?,
	spawnCFrame: CFrame?,
	autoSit: boolean?
): Model?
	if not player or not player.Parent then
		return nil
	end

	local resolvedReq = if requestedType and requestedType ~= ""
		then VehicleCatalog.ResolveArchetypeId(requestedType)
		else nil

	local archetypeId: string
	if resolvedReq then
		if isVehicleUnlockedForPlayer(player, resolvedReq) then
			archetypeId = resolvedReq
		else
			notifyLockedVehicle(player, resolvedReq, nil)
			archetypeId = getPlayerEquippedArchetype(player)
		end
	else
		archetypeId = getPlayerEquippedArchetype(player)
	end

	local cfg = VehicleCatalog.GetConfig(archetypeId)
	local rideClearance = VehicleCatalog.GetRideClearance(archetypeId, 1.0)
	local existing = playerVehicles[player.UserId]

	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?

	local wasSeatedInOld = false
	if existing and existing.Parent then
		local oldSeat = existing:FindFirstChild("DriveSeat") :: VehicleSeat?
		if oldSeat and hum and oldSeat.Occupant == hum then
			wasSeatedInOld = true
		end
	end
	local shouldAutoSit = if autoSit ~= nil then autoSit else wasSeatedInOld
	if isPlayerInSkyCommandLobby(player) then
		shouldAutoSit = false
		if typeof(spawnCFrame) ~= "CFrame" or (spawnCFrame :: CFrame).Position.Y > 180.0 then
			spawnCFrame = resolveHQVehicleBayCFrame(player, existing)
		end
	end

	-- Resolve safe 4-wheel-corner grounded CFrame (exact tire/collider bottom flush +0.02 studs -> ZERO bounce or sink!)
	local sampledGroundY = 0.5
	local targetFlatLook = Vector3.new(0, 0, -1)
	local targetX = 0.0
	local targetZ = 20.0
	if typeof(spawnCFrame) == "CFrame" then
		local pos = spawnCFrame.Position
		local look = spawnCFrame.LookVector
		local flatLook = Vector3.new(look.X, 0, look.Z)
		targetFlatLook = if flatLook.Magnitude >= 0.05 then flatLook.Unit else Vector3.new(0, 0, -1)
		sampledGroundY = math.max(sampleFourCornerGroundY(pos.X, pos.Z, targetFlatLook, archetypeId, 1.0, pos.Y, existing), 0.0)
		targetX, targetZ = pos.X, pos.Z
	elseif wasSeatedInOld and existing and existing.PrimaryPart then
		local oldPos = existing.PrimaryPart.Position
		local look = existing.PrimaryPart.CFrame.LookVector
		local flatLook = Vector3.new(look.X, 0, look.Z)
		targetFlatLook = if flatLook.Magnitude >= 0.05 then flatLook.Unit else Vector3.new(0, 0, -1)
		sampledGroundY = math.max(sampleFourCornerGroundY(oldPos.X, oldPos.Z, targetFlatLook, archetypeId, 1.0, oldPos.Y, existing), 0.0)
		targetX, targetZ = oldPos.X, oldPos.Z
	elseif hrp then
		local look = hrp.CFrame.LookVector
		local flatLook = Vector3.new(look.X, 0, look.Z)
		targetFlatLook = if flatLook.Magnitude >= 0.05 then flatLook.Unit else Vector3.new(0, 0, -1)
		if shouldAutoSit then
			sampledGroundY = math.max(sampleFourCornerGroundY(hrp.Position.X, hrp.Position.Z, targetFlatLook, archetypeId, 1.0, hrp.Position.Y, existing), 0.0)
			targetX, targetZ = hrp.Position.X, hrp.Position.Z
		else
			local inPlazaSpawn = math.abs(hrp.Position.X) < 38 and hrp.Position.Z > -30 and hrp.Position.Z < 62
			if inPlazaSpawn then
				local bayCF = resolveHQVehicleBayCFrame(player, existing)
				local bayPos = bayCF.Position
				local bayLook = Vector3.new(bayCF.LookVector.X, 0, bayCF.LookVector.Z)
				targetFlatLook = if bayLook.Magnitude >= 0.05 then bayLook.Unit else Vector3.new(0, 0, -1)
				sampledGroundY = math.max(sampleFourCornerGroundY(bayPos.X, bayPos.Z, targetFlatLook, archetypeId, 1.0, bayPos.Y, existing), 0.0)
				targetX, targetZ = bayPos.X, bayPos.Z
			else
				local candidatePos = hrp.Position + targetFlatLook * 14
				sampledGroundY = math.max(sampleFourCornerGroundY(candidatePos.X, candidatePos.Z, targetFlatLook, archetypeId, 1.0, hrp.Position.Y, existing), 0.0)
				targetX, targetZ = candidatePos.X, candidatePos.Z
			end
		end
	else
		local fallbackCF = resolveStaggeredPlazaSpawnCFrame(player, rideClearance, existing, archetypeId)
		targetX, targetZ = fallbackCF.Position.X, fallbackCF.Position.Z
		sampledGroundY = math.max(fallbackCF.Position.Y - rideClearance - 0.08, 0.0)
	end

	local initialPos = Vector3.new(targetX, sampledGroundY + rideClearance + 0.02, targetZ)
	local targetCF = CFrame.lookAt(initialPos, initialPos + targetFlatLook)

	-- Cleanly destroy SeatWeld, unseat & restore character transparency BEFORE destroying the old vehicle
	local preservedHorizVel = Vector3.zero
	if existing and existing.Parent then
		if wasSeatedInOld and existing.PrimaryPart then
			local oldVel = existing.PrimaryPart.AssemblyLinearVelocity
			preservedHorizVel = Vector3.new(oldVel.X, 0, oldVel.Z)
		end
		local oldSeat = existing:FindFirstChild("DriveSeat") :: VehicleSeat?
		if oldSeat then
			for _, ch in ipairs(oldSeat:GetChildren()) do
				if ch.Name == "SeatWeld" and (ch:IsA("JointInstance") or ch:IsA("WeldConstraint")) then
					ch:Destroy()
				end
			end
			if oldSeat.Occupant then
				local occChar = oldSeat.Occupant.Parent :: Model?
				if occChar then
					setSeatedCharacterHidden(occChar, existing, false)
				end
				oldSeat.Occupant.Sit = false
			end
		end
		existing:Destroy()
	end

	local cOpts = getPlayerCustomizationOptions(player, cfg)
	local engineLvl = getPlayerUpgradeLevel(player, "Engine")
	local armorLvl = getPlayerUpgradeLevel(player, "Armor")
	local nitroLvl = getPlayerUpgradeLevel(player, "Nitro")
	local plowLvl = getPlayerUpgradeLevel(player, "Plow")
	local magnetLvl = getPlayerUpgradeLevel(player, "Magnet")
	local spikedGadget = hasPlayerSpikedDozerBlade(player)

	local vehicle = VehicleCatalog.BuildVehicle(archetypeId, {
		PaintIndex = cOpts.PaintIndex,
		PrimaryColor = cOpts.PrimaryColor,
		Finish = cOpts.Finish,
		RimIndex = cOpts.RimIndex,
		UnderglowIndex = cOpts.UnderglowIndex,
		OwnerUserId = player.UserId,
		OwnerName = player.Name,
		EngineLevel = engineLvl,
		ArmorLevel = armorLvl,
		NitroLevel = nitroLvl,
		PlowLevel = plowLvl,
		MagnetLevel = magnetLvl,
		SpikedDozerBlade = spikedGadget,
		IsZeroBasedUpgrades = false,
		CFrame = targetCF,
		SkinColor = getPlayerSkinColor(player),
	})
	vehicle.Name = player.Name .. "_" .. archetypeId
	vehicle:SetAttribute("OwnerUserId", player.UserId)
	vehicle:SetAttribute("OwnerName", player.Name)
	vehicle:SetAttribute("Owner", player.Name)
	vehicle:SetAttribute("IsDestroyed", false)
	vehicle.Parent = vehiclesFolder

	playerVehicles[player.UserId] = vehicle
	lastHotSwapAt[player.UserId] = os.clock()
	lastHotSwapType[player.UserId] = archetypeId
	lastHotSwapAutoSit[player.UserId] = shouldAutoSit

	hookVehicleModel(vehicle)
	ApplyUpgradesToVehicle(player, vehicle)
	publishDamageRatio(vehicle, player)

	-- Refine exact post-build ground placement & zero assembly velocities so spawn has ZERO bounce or sink!
	local spawnedChassis = vehicle.PrimaryPart or (vehicle:FindFirstChild("Chassis") :: BasePart?)
	if spawnedChassis then
		local exactClearance = measureExactServerRideClearance(vehicle, spawnedChassis, rideClearance)
		vehicle:SetAttribute("RideClearance", exactClearance)
		local flushPos = Vector3.new(targetX, sampledGroundY + exactClearance + 0.02, targetZ)
		vehicle:PivotTo(CFrame.lookAt(flushPos, flushPos + targetFlatLook))
		spawnedChassis.AssemblyLinearVelocity = if shouldAutoSit and wasSeatedInOld then preservedHorizVel else Vector3.zero
		spawnedChassis.AssemblyAngularVelocity = Vector3.zero
	end

	if shouldAutoSit then
		local seat = vehicle:FindFirstChild("DriveSeat") :: VehicleSeat?
		if seat and hum and hum.Health > 0 then
			if not wasSeatedInOld and not hum.Sit then
				-- Instant Frame-0 mount when standing on foot: zero Heartbeat delay, zero unseated gravity sink!
				if hrp and hrp.Parent and (hrp.Position - seat.Position).Magnitude > 12 then
					hrp.CFrame = seat.CFrame + Vector3.new(0, 1.15, 0)
					hrp.AssemblyLinearVelocity = Vector3.zero
					hrp.AssemblyAngularVelocity = Vector3.zero
				end
				setWheelCollidersResting(vehicle, false)
				setModelNetworkOwner(vehicle, player)
				seat:Sit(hum)
				if seat.Occupant ~= hum then
					-- Fallback 1-frame retry only if Humanoid was mid-state (e.g., jumping)
					setWheelCollidersResting(vehicle, true)
					task.spawn(function()
						RunService.Heartbeat:Wait()
						if not vehicle.Parent or not seat.Parent or not hum.Parent or hum.Health <= 0 then
							return
						end
						setWheelCollidersResting(vehicle, false)
						setModelNetworkOwner(vehicle, player)
						seat:Sit(hum)
						if vehicle.Parent and seat.Occupant == nil then
							setWheelCollidersResting(vehicle, true)
							setModelNetworkOwner(vehicle, nil)
						end
					end)
				end
			else
				-- Hot-swapping from an occupied seat: keep resting wheel colliders enabled during the 1-frame
				-- old-SeatWeld teardown so the new car NEVER drops under gravity before the driver mounts!
				setWheelCollidersResting(vehicle, true)
				task.spawn(function()
					if hum.Sit then
						hum.Sit = false
					end
					RunService.Heartbeat:Wait()
					if not vehicle.Parent or not seat.Parent or not hum.Parent or hum.Health <= 0 then
						return
					end
					if hrp and hrp.Parent and (hrp.Position - seat.Position).Magnitude > 14 then
						hrp.CFrame = seat.CFrame + Vector3.new(0, 1.15, 0)
						hrp.AssemblyLinearVelocity = Vector3.zero
					end
					setWheelCollidersResting(vehicle, false)
					setModelNetworkOwner(vehicle, player)
					seat:Sit(hum)
					if seat.Occupant ~= hum then
						RunService.Heartbeat:Wait()
						if vehicle.Parent and seat.Parent and hum.Parent and hum.Health > 0 then
							seat:Sit(hum)
						end
					end
					if vehicle.Parent and seat.Occupant == nil then
						setWheelCollidersResting(vehicle, true)
						setModelNetworkOwner(vehicle, nil)
					end
				end)
			end
		else
			setWheelCollidersResting(vehicle, true)
			setModelNetworkOwner(vehicle, nil)
		end
	else
		setWheelCollidersResting(vehicle, true)
		setModelNetworkOwner(vehicle, nil)
		if not (hum and hum.Sit) then
			player:SetAttribute("InVehicle", false)
			player:SetAttribute("IsDriving", false)
		end
	end

	return vehicle
end

local function handleHotSwapRequest(player: Player, rawVehicleType: any, maybeCF: any, maybeAutoSit: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or not player.Parent then
		return
	end
	local reqType = if type(rawVehicleType) == "string" and rawVehicleType ~= ""
		then VehicleCatalog.ResolveArchetypeId(rawVehicleType)
		else getPlayerEquippedArchetype(player)

	local autoSit: boolean = if type(maybeAutoSit) == "boolean" then maybeAutoSit else true
	if isPlayerInSkyCommandLobby(player) then
		autoSit = false
		if typeof(maybeCF) ~= "CFrame" or (maybeCF :: CFrame).Position.Y > 180.0 then
			maybeCF = resolveHQVehicleBayCFrame(player, playerVehicles[player.UserId])
		end
	end
	local now = os.clock()
	if autoSit then
		lastExplicitVehicleActionAt[player.UserId] = now
	end

	local currentVeh = playerVehicles[player.UserId]
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local hrp = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil
	local wasSeatedInCurrent = false
	if currentVeh and currentVeh.Parent and hum then
		local curSeat = currentVeh:FindFirstChild("DriveSeat") :: VehicleSeat?
		if curSeat and curSeat.Occupant == hum then
			wasSeatedInCurrent = true
		end
	end

	-- Debounce duplicate fire when EquippedVehicle attribute + VehicleSpawnRequestEvent fire on the same tick,
	-- while NEVER blocking an autoSit=true request if the current car was only spawned parked with autoSit=false!
	if currentVeh
		and currentVeh.Parent
		and lastHotSwapType[player.UserId] == reqType
		and lastHotSwapAt[player.UserId]
		and (now - lastHotSwapAt[player.UserId]) < 0.18
		and (not autoSit or lastHotSwapAutoSit[player.UserId] == true or wasSeatedInCurrent)
	then
		ApplyUpgradesToVehicle(player, currentVeh)
		return
	end

	local spawnCF: CFrame? = if typeof(maybeCF) == "CFrame" then maybeCF else nil
	-- If player is on foot and equips/spawns from the VEHICLES shop/booth, summon right to their character
	-- instead of teleporting them back to where an unoccupied parked car was sitting!
	if autoSit and not wasSeatedInCurrent and hrp and spawnCF then
		if (hrp.Position - spawnCF.Position).Magnitude > 10.0 then
			spawnCF = nil
		end
	end
	SpawnPlayerVehicle(player, reqType, spawnCF, autoSit)
end

-- Midtown Dealership Plaza 3D Turntable fallback pads (relocated to Z = -215 out of the HQ Z = -60 sightline;
-- only spawned if WorldBuilder hasn't already placed VehicleShowcasePads!)
local CENTRAL_PLAZA_DEALERSHIP_PADS: { { ShowcaseVehicleId: string, Position: Vector3, PaintIndex: number } } = {
	{ ShowcaseVehicleId = "Sports", Position = Vector3.new(-34, 0, -215), PaintIndex = 6 },
	{ ShowcaseVehicleId = "Muscle", Position = Vector3.new(-26, 0, -215), PaintIndex = 3 },
	{ ShowcaseVehicleId = "Sedan", Position = Vector3.new(26, 0, -215), PaintIndex = 2 },
	{ ShowcaseVehicleId = "Bulldozer", Position = Vector3.new(34, 0, -215), PaintIndex = 16 },
}

local fallbackRotatingDisplays: { { Car: Model, BasePos: Vector3, YawDeg: number } } = {}

local function tagShowcaseDisplayModel(displayModel: Model)
	displayModel:SetAttribute("ShowcaseVehicle", true)
	displayModel:SetAttribute("DealershipShowcase", true)
	CollectionService:AddTag(displayModel, "ShowcaseVehicle")
	CollectionService:AddTag(displayModel, "DealershipShowcase")
end

local function spawnParkedCityVehicles()
	for idx, spec in ipairs(PARKED_SPAWN_SPOTS) do
		local rideClearance = VehicleCatalog.GetRideClearance(spec.Archetype, 1.0)
		local yawRad = math.rad(spec.YawDeg)
		local maxWheelHitY = sampleFourCornerGroundY(spec.Position.X, spec.Position.Z, yawRad, spec.Archetype, 1.0, 4, nil)
		local cf = CFrame.new(spec.Position.X, math.max(maxWheelHitY, 0.0) + rideClearance + 0.08, spec.Position.Z)
			* CFrame.Angles(0, yawRad, 0)

		local model = VehicleCatalog.BuildVehicle(spec.Archetype, {
			PaintIndex = spec.PaintIndex,
			Finish = if spec.Showcase then "Metallic" else "Gloss",
			RimIndex = if spec.Showcase then 3 else 1,
			UnderglowIndex = if spec.Showcase then 1 else 0,
			IsTraffic = false,
			CFrame = cf,
		})
		model.Name = string.format("Parked_%s_%d", spec.Archetype, idx)
		if spec.Showcase then
			tagShowcaseDisplayModel(model)
		end
		model.Parent = parkedVehiclesFolder
		hookVehicleModel(model)
	end
end

local function ensureCentralPlazaDealershipShowcases()
	-- Tag any ShowcaseDisplayCar already mounted by GarageAndShopService / WorldBuilderService
	for _, disp in ipairs(CollectionService:GetTagged("ShowcaseDisplayCar")) do
		if disp:IsA("Model") then
			tagShowcaseDisplayModel(disp)
		end
	end

	-- Check if any VehicleShowcasePad pedestals already exist in Workspace (bounded top-level check, never 30k-part GetDescendants!)
	local existingPads = CollectionService:GetTagged("VehicleShowcasePad")
	if #existingPads == 0 then
		for _, folderName in ipairs({ "DealershipShowcases", "LeoCity", "IronhavenCity" }) do
			local topFolder = Workspace:FindFirstChild(folderName)
			if topFolder then
				for _, child in ipairs(topFolder:GetChildren()) do
					if child:GetAttribute("ShowcaseVehicleId") ~= nil then
						table.insert(existingPads, child)
					elseif child:IsA("Folder") or child:IsA("Model") then
						for _, grand in ipairs(child:GetChildren()) do
							if grand:GetAttribute("ShowcaseVehicleId") ~= nil then
								table.insert(existingPads, grand)
							end
						end
					end
				end
			end
		end
	end

	if #existingPads == 0 then
		local showcaseFolder = ensureFolder(Workspace, "DealershipShowcases")
		for idx, padSpec in ipairs(CENTRAL_PLAZA_DEALERSHIP_PADS) do
			local maxGroundY = sampleFourCornerGroundY(
				padSpec.Position.X,
				padSpec.Position.Z,
				0,
				padSpec.ShowcaseVehicleId,
				1.0,
				4,
				nil
			)
			local padHeight = 0.42
			local padDiam = 14.0
			local padModel = Instance.new("Model")
			padModel.Name = string.format("CentralPlazaShowcasePad_%d_%s", idx, padSpec.ShowcaseVehicleId)
			padModel:SetAttribute("ShowcaseVehicleId", padSpec.ShowcaseVehicleId)

			local padBase = Instance.new("Part")
			padBase.Name = "TurntableBase"
			padBase.Shape = Enum.PartType.Cylinder
			padBase.Size = Vector3.new(padHeight, padDiam, padDiam)
			padBase.Anchored = true
			padBase.CanCollide = true
			padBase.TopSurface = Enum.SurfaceType.Smooth
			padBase.BottomSurface = Enum.SurfaceType.Smooth
			Palette.applyCarbonSteel(padBase)
			padBase.CFrame = CFrame.new(padSpec.Position.X, math.max(maxGroundY, 0.0) + padHeight * 0.5, padSpec.Position.Z)
				* CFrame.Angles(0, 0, math.rad(90))
			padBase:SetAttribute("ShowcaseVehicleId", padSpec.ShowcaseVehicleId)
			padBase.Parent = padModel

			padModel.PrimaryPart = padBase
			padModel.Parent = showcaseFolder
			CollectionService:AddTag(padModel, "VehicleShowcasePad")
			table.insert(existingPads, padModel)
		end
	end

	-- Give GarageAndShopService a brief moment to bind & mount its interactive ShowcaseDisplayCar;
	-- if a pad still lacks a 3D display car (e.g. standalone test), mount a gleaming fallback car grounded at +0.08!
	task.delay(0.55, function()
		for idx, padInst in ipairs(existingPads) do
			if not padInst or not padInst.Parent then
				continue
			end
			local hasDisplay = false
			if padInst:IsA("Model") then
				for _, ch in ipairs(padInst:GetChildren()) do
					if ch:IsA("Model") and (
						ch:GetAttribute("IsShowcaseDisplay") == true
						or CollectionService:HasTag(ch, "ShowcaseDisplayCar")
					) then
						hasDisplay = true
						tagShowcaseDisplayModel(ch)
						break
					end
				end
			end
			if not hasDisplay then
				local basePart: BasePart? = if padInst:IsA("BasePart")
					then padInst
					elseif padInst:IsA("Model") then (padInst.PrimaryPart or padInst:FindFirstChildWhichIsA("BasePart", true))
					else nil
				if basePart then
					local rawVehId = tostring(
						padInst:GetAttribute("ShowcaseVehicleId")
							or basePart:GetAttribute("ShowcaseVehicleId")
							or "Sports"
					)
					local vehId = VehicleCatalog.ResolveArchetypeId(rawVehId)
					local clearance = VehicleCatalog.GetRideClearance(vehId, 1.0)
					local padTopY = basePart.Position.Y + math.min(basePart.Size.X, basePart.Size.Y) * 0.5
					local mountPos = Vector3.new(basePart.Position.X, padTopY + clearance + 0.08, basePart.Position.Z)
					local yawDeg = (idx - 1) * 35.0
					local displayCar = VehicleCatalog.BuildVehicle(vehId, {
						PaintIndex = (idx * 3) % 16 + 1,
						Finish = "Metallic",
						RimIndex = 3,
						UnderglowIndex = 1,
						PlowLevel = 2,
						IsShowcaseDisplay = true,
						CFrame = CFrame.new(mountPos) * CFrame.Angles(0, math.rad(yawDeg), 0),
					})
					displayCar.Name = "ShowcaseDisplay_" .. vehId
					tagShowcaseDisplayModel(displayCar)
					displayCar.Parent = if padInst:IsA("Model") then padInst else (basePart.Parent or Workspace)
					table.insert(fallbackRotatingDisplays, {
						Car = displayCar,
						BasePos = mountPos,
						YawDeg = yawDeg,
					})
				end
			end
		end
	end)
end

--------------------------------------------------------------------------------
-- Remote & Bindable Listeners
--------------------------------------------------------------------------------
local function handleExplicitVehicleSummon(player: Player, vehicleType: any, autoSit: any, showToast: boolean)
	if isPlayerInSkyCommandLobby(player) then
		OpenSpeedShopRemote:FireClient(player, "Vehicles")
		return
	end
	local now = os.clock()
	if lastSummonAt[player.UserId] and now - lastSummonAt[player.UserId] < 0.85 then
		return
	end
	lastSummonAt[player.UserId] = now
	lastExplicitVehicleActionAt[player.UserId] = now

	local reqType = if type(vehicleType) == "string" then vehicleType else nil
	local shouldSit = if type(autoSit) == "boolean" then autoSit else true
	local model = SpawnPlayerVehicle(player, reqType, nil, shouldSit)
	if showToast and model then
		NotificationRemote:FireClient(player, {
			Title = "VEHICLE DELIVERED",
			Message = string.format("%s summoned!", tostring(model:GetAttribute("DisplayName") or model.Name)),
			Category = "Info",
			Color = Color3.fromRGB(80, 195, 255),
			Duration = 2.0,
		})
	end
end

SpawnVehicleRemote.OnServerEvent:Connect(function(player: Player, vehicleType: any, autoSit: any)
	handleExplicitVehicleSummon(player, vehicleType, autoSit, false)
end)

RequestSpawnVehicleRemote.OnServerEvent:Connect(function(player: Player, vehicleType: any, autoSit: any)
	handleExplicitVehicleSummon(player, vehicleType, autoSit, false)
end)

SummonVehicleRemote.OnServerEvent:Connect(function(player: Player, vehicleType: any, autoSit: any)
	handleExplicitVehicleSummon(player, vehicleType, autoSit, true)
end)

RepairVehicleRemote.OnServerEvent:Connect(function(player: Player)
	local vehicle = playerVehicles[player.UserId]
	if vehicle and vehicle.Parent then
		repairVehicle(vehicle, true)
	end
end)

--------------------------------------------------------------------------------
-- Server-Authoritative [V] / HUD CAR-FOOT Vehicle Exit & Safe Shelter Evac
--------------------------------------------------------------------------------
local exitOverlapParams = OverlapParams.new()
exitOverlapParams.FilterType = Enum.RaycastFilterType.Exclude
exitOverlapParams.RespectCanCollide = true

local function isFiniteVec3(v: any): boolean
	if typeof(v) ~= "Vector3" then
		return false
	end
	return v.X == v.X and v.Y == v.Y and v.Z == v.Z and math.abs(v.X) < 1e6 and math.abs(v.Y) < 1e6 and math.abs(v.Z) < 1e6
end

local function isCharacterExitSpotClear(groundPos: Vector3, filter: { Instance }): boolean
	exitOverlapParams.FilterDescendantsInstances = filter
	local checkBoxCF = CFrame.new(groundPos.X, groundPos.Y + 2.75, groundPos.Z)
	local hits = Workspace:GetPartBoundsInBox(checkBoxCF, Vector3.new(2.1, 4.3, 2.1), exitOverlapParams)
	for _, part in ipairs(hits) do
		if part.CanCollide and part.Transparency < 0.96 then
			return false
		end
	end
	return true
end

local function resolveActiveSeatedVehicleAndSeat(player: Player, char: Model, hum: Humanoid): (Model?, BasePart?)
	local seatPart = hum.SeatPart
	if seatPart then
		local seatModel = seatPart:FindFirstAncestorOfClass("Model")
		if seatModel and seatModel ~= char then
			return seatModel, seatPart
		end
	end

	local ownedVeh = playerVehicles[player.UserId]
	if ownedVeh and ownedVeh.Parent then
		local ds = ownedVeh:FindFirstChild("DriveSeat")
		if ds and ds:IsA("BasePart") then
			local seatWeld = ds:FindFirstChild("SeatWeld")
			if (ds:IsA("VehicleSeat") and ds.Occupant == hum)
				or (seatWeld and seatWeld:IsA("JointInstance") and seatWeld.Part1 and seatWeld.Part1:IsDescendantOf(char))
				or player:GetAttribute("InVehicle") == true
				or player:GetAttribute("IsDriving") == true
			then
				return ownedVeh, ds
			end
		end
	end

	for _, folder in ipairs({ vehiclesFolder, parkedVehiclesFolder }) do
		for _, child in ipairs(folder:GetChildren()) do
			if child:IsA("Model") then
				local ds = child:FindFirstChild("DriveSeat")
				if ds and ds:IsA("BasePart") then
					local sw = ds:FindFirstChild("SeatWeld")
					if (ds:IsA("VehicleSeat") and ds.Occupant == hum)
						or (sw and sw:IsA("JointInstance") and sw.Part1 and sw.Part1:IsDescendantOf(char))
					then
						return child, ds
					end
				end
			end
		end
	end

	return nil, nil
end

local function computeSafeVehicleExitCFrame(
	vehModel: Model?,
	fallbackOrigin: Vector3,
	fallbackLook: Vector3,
	requestedExitPos: any
): CFrame
	local chassis: BasePart? = if vehModel then (vehModel.PrimaryPart or vehModel:FindFirstChild("Chassis") :: BasePart?) else nil
	local vehCF = if chassis then chassis.CFrame elseif vehModel then vehModel:GetPivot() else CFrame.lookAt(fallbackOrigin, fallbackOrigin + fallbackLook)
	local vehPos = vehCF.Position
	local flatLook = Vector3.new(vehCF.LookVector.X, 0, vehCF.LookVector.Z)
	if flatLook.Magnitude < 0.05 then
		flatLook = Vector3.new(0, 0, -1)
	else
		flatLook = flatLook.Unit
	end
	local flatRight = flatLook:Cross(Vector3.yAxis)
	if flatRight.Magnitude < 0.05 then
		flatRight = Vector3.xAxis
	else
		flatRight = flatRight.Unit
	end

	local filter = buildGroundRaycastFilter(vehModel)
	local refY = math.max(1.5, vehPos.Y)

	-- 1) If client supplied a valid requestedExitPos within 18 studs, raycast onto ground & verify clearance
	if isFiniteVec3(requestedExitPos) then
		local reqVec = requestedExitPos :: Vector3
		if (reqVec - vehPos).Magnitude <= 18.0 then
			local gY = probeSingleGroundColumnY(reqVec.X, reqVec.Z, refY, filter) or math.max(0.4, vehPos.Y - 1.5)
			local safeGround = Vector3.new(reqVec.X, math.max(0.2, gY), reqVec.Z)
			if isCharacterExitSpotClear(safeGround, filter) then
				local standPos = safeGround + Vector3.new(0, 3.05, 0)
				return CFrame.lookAt(standPos, standPos + flatLook)
			end
		end
	end

	-- 2) Probe safe door offsets (4.5..6.5 studs beside left/right car door, plus rear/front fallbacks)
	local halfWidth = if chassis then chassis.Size.X * 0.5 else 3.4
	local nearSide = math.clamp(halfWidth + 1.8, 4.5, 6.5)
	local wideSide = math.max(nearSide + 0.9, 6.5)
	local halfLength = if chassis then chassis.Size.Z * 0.5 else 7.0

	local candidates: { Vector3 } = {
		vehPos - flatRight * nearSide,
		vehPos + flatRight * nearSide,
		vehPos - flatRight * wideSide,
		vehPos + flatRight * wideSide,
		vehPos - flatRight * nearSide - flatLook * 2.2,
		vehPos + flatRight * nearSide - flatLook * 2.2,
		vehPos - flatLook * (halfLength + 3.2),
		vehPos + flatLook * (halfLength + 3.2),
	}

	local fallbackStandPos: Vector3? = nil
	for _, cand in ipairs(candidates) do
		local gY = probeSingleGroundColumnY(cand.X, cand.Z, refY, filter)
		local resolvedGroundY = math.max(0.2, gY or math.max(0.4, vehPos.Y - 1.5))
		local groundPt = Vector3.new(cand.X, resolvedGroundY, cand.Z)
		if not fallbackStandPos then
			fallbackStandPos = groundPt + Vector3.new(0, 3.05, 0)
		end
		if isCharacterExitSpotClear(groundPt, filter) then
			local standPos = groundPt + Vector3.new(0, 3.05, 0)
			return CFrame.lookAt(standPos, standPos + flatLook)
		end
	end

	local finalStand = fallbackStandPos or (vehPos - flatRight * 5.4 + Vector3.new(0, 2.5, 0))
	return CFrame.lookAt(finalStand, finalStand + flatLook)
end

VehicleExitedRemote.OnServerEvent:Connect(function(player: Player, requestedExitPos: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or not player.Parent then
		return
	end
	local now = os.clock()
	if lastVehicleExitAt[player.UserId] and (now - lastVehicleExitAt[player.UserId]) < 0.20 then
		return
	end
	lastVehicleExitAt[player.UserId] = now

	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local hrp = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil
	if not char or not hum or not hrp or hum.Health <= 0 then
		player:SetAttribute("InVehicle", false)
		player:SetAttribute("IsDriving", false)
		return
	end

	local vehModel, seatPart = resolveActiveSeatedVehicleAndSeat(player, char, hum)

	-- Destroy SeatWeld on the Server so Humanoid never stays welded to DriveSeat (direct child check, zero char:GetDescendants!)
	if seatPart then
		for _, child in ipairs(seatPart:GetChildren()) do
			if child.Name == "SeatWeld" and (child:IsA("JointInstance") or child:IsA("WeldConstraint")) then
				child:Destroy()
			end
		end
	end
	if vehModel then
		local ds = vehModel:FindFirstChild("DriveSeat")
		if ds then
			for _, child in ipairs(ds:GetChildren()) do
				if child.Name == "SeatWeld" and (child:IsA("JointInstance") or child:IsA("WeldConstraint")) then
					child:Destroy()
				end
			end
		end
	end
	for _, child in ipairs(hrp:GetChildren()) do
		if child.Name == "SeatWeld" and (child:IsA("JointInstance") or child:IsA("WeldConstraint")) then
			child:Destroy()
		end
	end

	hum.Sit = false

	local safeExitCF = computeSafeVehicleExitCFrame(vehModel, hrp.Position, hrp.CFrame.LookVector, requestedExitPos)
	char:PivotTo(safeExitCF)
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.AssemblyAngularVelocity = Vector3.zero

	if vehModel and vehModel.Parent then
		resetServerVehicleVFX(vehModel)
		setSeatedCharacterHidden(char, vehModel, false)
		setDriverFigureVisible(vehModel, false)
		local chassis = vehModel.PrimaryPart or (vehModel:FindFirstChild("Chassis") :: BasePart?)
		if chassis then
			chassis.AssemblyAngularVelocity = Vector3.zero
			local curVel = chassis.AssemblyLinearVelocity
			if Vector3.new(curVel.X, 0, curVel.Z).Magnitude < 6.5 then
				chassis.AssemblyLinearVelocity = Vector3.new(0, math.min(0, curVel.Y), 0)
			end
		end
		if not isTrafficLikeVehicle(vehModel) then
			setWheelCollidersResting(vehModel, true)
		end
		local ds = vehModel:FindFirstChild("DriveSeat")
		local prompt = if ds then (ds:FindFirstChild("EnterVehiclePrompt") :: ProximityPrompt?) else nil
		if prompt then
			prompt.Enabled = true
		end
		setModelNetworkOwner(vehModel, nil)
	else
		setSeatedCharacterHidden(char, nil, false)
	end

	player:SetAttribute("InVehicle", false)
	player:SetAttribute("IsDriving", false)
	VehicleExitedRemote:FireClient(player, vehModel)
end)

local function resolvePlayerActiveVehicleForEvac(player: Player): Model?
	local existing = playerVehicles[player.UserId]
	if existing and existing.Parent then
		return existing
	end
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if hum and hum.SeatPart then
		local seatModel = hum.SeatPart:FindFirstAncestorOfClass("Model")
		if seatModel and seatModel ~= char then
			return seatModel
		end
	end
	local prefix = player.Name .. "_"
	for _, folderName in ipairs({ "Vehicles", "PlayerVehicles" }) do
		local vf = Workspace:FindFirstChild(folderName)
		if vf then
			for _, child in ipairs(vf:GetChildren()) do
				if child:IsA("Model") then
					if tonumber(child:GetAttribute("OwnerUserId")) == player.UserId
						or string.sub(child.Name, 1, #prefix) == prefix
					then
						return child
					end
				end
			end
		end
	end
	return nil
end

EvacuateVehicleToSafeShelterBindable.Event:Connect(function(playerArg: any, targetCFArg: any)
	if typeof(playerArg) ~= "Instance" or not playerArg:IsA("Player") or not playerArg.Parent then
		return
	end
	local player: Player = playerArg
	local targetCF: CFrame = if typeof(targetCFArg) == "CFrame"
		then targetCFArg
		else CFrame.new(0, 3.2, 22)

	local veh = resolvePlayerActiveVehicleForEvac(player)
	if not veh or not veh.Parent then
		veh = SpawnPlayerVehicle(player, getPlayerEquippedArchetype(player), targetCF, false)
	end
	if not veh or not veh.Parent then
		return
	end

	local maxHealth = math.max(1, tonumber(veh:GetAttribute("MaxHealth")) or 100)
	veh:SetAttribute("Health", maxHealth)
	veh:SetAttribute("VehicleHealth", maxHealth)
	veh:SetAttribute("Damage", 0)
	veh:SetAttribute("IsDestroyed", false)
	veh:SetAttribute("IsWrecked", false)
	flippedSinceByVehicle[veh] = nil

	updateDamageVFX(veh)
	resetServerVehicleVFX(veh)
	local evacCache = getOrBuildServerVehicleCache(veh)
	for i = 1, #evacCache.DamageEmitters do
		local em = evacCache.DamageEmitters[i]
		if em.Parent then
			em.Enabled = false
		end
	end
	for i = 1, #evacCache.BaseParts do
		local bp = evacCache.BaseParts[i]
		if bp.Parent then
			bp.AssemblyLinearVelocity = Vector3.zero
			bp.AssemblyAngularVelocity = Vector3.zero
		end
	end
	restorePanels(veh, player)

	player:SetAttribute("VehicleHealth", maxHealth)
	player:SetAttribute("VehicleMaxHealth", maxHealth)
	player:SetAttribute("VehicleDamageRatio", 0)

	veh:PivotTo(targetCF)

	local chassis = veh.PrimaryPart or (veh:FindFirstChild("Chassis") :: BasePart?)
	if chassis then
		chassis.AssemblyLinearVelocity = Vector3.zero
		chassis.AssemblyAngularVelocity = Vector3.zero
	end
end)

EnterNearestVehicleRemote.OnServerEvent:Connect(function(player: Player, targetModel: any)
	if isPlayerInSkyCommandLobby(player) then
		return
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or not hrp or hum.Health <= 0 or hum.Sit then
		return
	end

	local bestSeat: VehicleSeat? = nil
	local bestModel: Model? = nil
	local bestDist = 24

	if typeof(targetModel) == "Instance" and targetModel:IsA("Model") then
		local s = targetModel:FindFirstChild("DriveSeat") :: VehicleSeat?
		if s and (s.Position - hrp.Position).Magnitude <= 26 then
			bestSeat = s
			bestModel = targetModel
		end
	end

	if not bestSeat then
		local bestDistSq = bestDist * bestDist
		local hrpPos = hrp.Position
		for i = 1, #cachedServerVehicles do
			local veh = cachedServerVehicles[i]
			if veh.Parent and not isNonDrivableShowcaseDisplay(veh) then
				local s = veh:FindFirstChild("DriveSeat") :: VehicleSeat?
				if s and not s.Disabled then
					local dx = s.Position.X - hrpPos.X
					local dy = s.Position.Y - hrpPos.Y
					local dz = s.Position.Z - hrpPos.Z
					local dSq = dx * dx + dy * dy + dz * dz
					if dSq < bestDistSq then
						bestDistSq = dSq
						bestSeat = s
						bestModel = veh
					end
				end
			end
		end
	end

	if bestSeat and bestModel then
		local allowed, lockedType = canPlayerDriveVehicle(player, bestModel)
		if not allowed then
			notifyLockedVehicle(player, lockedType, bestModel)
			return
		end
		if bestSeat.Occupant and bestSeat.Occupant ~= hum then
			local occPlayer = Players:GetPlayerFromCharacter(bestSeat.Occupant.Parent)
			if not occPlayer then
				bestSeat.Occupant.Sit = false
			else
				return
			end
		end
		setWheelCollidersResting(bestModel, false)
		bestSeat:Sit(hum)
	end
end)

ToggleHeadlightsRemote.OnServerEvent:Connect(function(player: Player, stateOverride: any)
	local vehicle = playerVehicles[player.UserId]
	if not vehicle or not vehicle.Parent then
		return
	end
	local current = vehicle:GetAttribute("HeadlightsOn") == true
	local nextState = if type(stateOverride) == "boolean" then stateOverride else not current
	vehicle:SetAttribute("HeadlightsOn", nextState)

	local cache = getOrBuildServerVehicleCache(vehicle)
	for i = 1, #cache.Headlights do
		local entry = cache.Headlights[i]
		if entry.Part.Parent then
			if nextState then
				Palette.applyHeadlightLens(entry.Part)
			else
				entry.Part.Material = Enum.Material.SmoothPlastic
				entry.Part.Color = Color3.fromRGB(95, 102, 114)
			end
		end
		if entry.Spot and entry.Spot.Parent then
			entry.Spot.Enabled = nextState
		end
	end
	for i = 1, #cache.HeadlightPools do
		local pool = cache.HeadlightPools[i]
		if pool.Parent then
			pool.Enabled = nextState
		end
	end
end)

VehicleDamageRemote.OnServerEvent:Connect(function(player: Player, amount: any)
	local vehicle = playerVehicles[player.UserId]
	if not vehicle or not vehicle.Parent then
		return
	end
	local dmg = math.clamp(tonumber(amount) or 5, 1, 80)
	applyDamageToVehicle(vehicle, dmg, nil)
end)

VehicleVFXRemote.OnServerEvent:Connect(function(player: Player, vfxKind: any, enabled: any)
	local vehicle = playerVehicles[player.UserId]
	if not vehicle or not vehicle.Parent then
		return
	end
	local kind = tostring(vfxKind or "")
	if kind == "Nitro" or kind == "Drift" or kind == "Brake" or kind == "Reverse" then
		setServerVehicleVFXState(vehicle, kind, enabled == true)
	end
end)

local function onDamageBindable(vehicle: Model, amount: number, attacker: Player?, knockbackImpulse: any)
	if typeof(vehicle) == "Instance" and vehicle:IsA("Model") then
		if typeof(knockbackImpulse) == "Vector3" and (knockbackImpulse :: Vector3).Magnitude > 0.5 then
			applyBossSeismicRepulsorImpulseToVehicle(vehicle, knockbackImpulse :: Vector3)
		end
		applyDamageToVehicle(vehicle, tonumber(amount) or 10, attacker)
	end
end
DamageVehicleBindable.Event:Connect(onDamageBindable)
FolderDamageVehicleBindable.Event:Connect(onDamageBindable)

local function handleDeploySquadVehicleNearPlayer(playerArg: any, arg2: any, arg3: any, arg4: any)
	if typeof(playerArg) ~= "Instance" or not playerArg:IsA("Player") or not playerArg.Parent then
		return
	end
	local player: Player = playerArg
	local reqType: string = if type(arg2) == "string" and arg2 ~= ""
		then VehicleCatalog.ResolveArchetypeId(arg2)
		else getPlayerEquippedArchetype(player)
	local autoSit: boolean = if type(arg3) == "boolean"
		then arg3
		elseif type(arg4) == "boolean" then arg4
		else false

	local locArg: any = if typeof(arg2) == "CFrame" or typeof(arg2) == "Vector3"
		then arg2
		elseif typeof(arg3) == "CFrame" or typeof(arg3) == "Vector3" then arg3
		else nil

	local char = player.Character
	local hrp = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil
	local existing = playerVehicles[player.UserId]
	local rideClearance = VehicleCatalog.GetRideClearance(reqType, 1.0)

	local basePos: Vector3
	local flatLook = Vector3.new(0, 0, -1)
	if typeof(locArg) == "CFrame" then
		local cf = locArg :: CFrame
		basePos = cf.Position
		local lk = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
		if lk.Magnitude >= 0.05 then
			flatLook = lk.Unit
		end
		-- If caller passed an already-offset vehicle bay CFrame (> 5 studs from standing player), honor it directly!
		if autoSit or not hrp or (hrp.Position - basePos).Magnitude > 5.0 then
			if isSpawnSpotClear(basePos, existing, 8.5) then
				SpawnPlayerVehicle(player, reqType, CFrame.lookAt(basePos, basePos + flatLook), autoSit)
				return
			end
		end
	elseif typeof(locArg) == "Vector3" then
		basePos = locArg :: Vector3
		if hrp then
			local lk = Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z)
			if lk.Magnitude >= 0.05 then
				flatLook = lk.Unit
			end
		end
	elseif hrp then
		basePos = hrp.Position
		local lk = Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z)
		if lk.Magnitude >= 0.05 then
			flatLook = lk.Unit
		end
	else
		SpawnPlayerVehicle(player, reqType, nil, autoSit)
		return
	end

	local flatRight = flatLook:Cross(Vector3.yAxis)
	flatRight = if flatRight.Magnitude >= 0.05 then flatRight.Unit else Vector3.xAxis
	local sideSign = if player.UserId % 2 == 0 then 1 else -1

	local candidates: { Vector3 } = {
		basePos + flatRight * (10.5 * sideSign),
		basePos - flatRight * (10.5 * sideSign),
		basePos + flatRight * (10.5 * sideSign) + flatLook * 12.0,
		basePos - flatRight * (10.5 * sideSign) + flatLook * 12.0,
		basePos + flatRight * (18.5 * sideSign),
		basePos - flatRight * (18.5 * sideSign),
	}

	local chosenPos = candidates[1]
	for _, cand in ipairs(candidates) do
		if isSpawnSpotClear(cand, existing, 9.5) then
			chosenPos = cand
			break
		end
	end

	local maxWheelHitY = sampleFourCornerGroundY(chosenPos.X, chosenPos.Z, flatLook, reqType, 1.0, basePos.Y, existing)
	local parkedPos = Vector3.new(chosenPos.X, math.max(maxWheelHitY, 0.0) + rideClearance + 0.08, chosenPos.Z)
	local parkedCF = CFrame.lookAt(parkedPos, parkedPos + flatLook)
	SpawnPlayerVehicle(player, reqType, parkedCF, autoSit)
end

SpawnPlayerVehicleBindable.Event:Connect(handleHotSwapRequest)
FolderSpawnPlayerVehicleBindable.Event:Connect(handleHotSwapRequest)
VehicleSpawnRequestBindable.Event:Connect(handleHotSwapRequest)
FolderVehicleSpawnRequestBindable.Event:Connect(handleHotSwapRequest)
DeploySquadVehicleNearPlayerBindable.Event:Connect(handleDeploySquadVehicleNearPlayer)
FolderDeploySquadVehicleNearPlayerBindable.Event:Connect(handleDeploySquadVehicleNearPlayer)

UpdatePlayerDataBindable.Event:Connect(function(playerArg: any, actionArg: any, vehicleIdArg: any)
	if actionArg == "EquipVehicle" and typeof(playerArg) == "Instance" and playerArg:IsA("Player") then
		handleHotSwapRequest(playerArg, vehicleIdArg, nil, true)
	end
end)

RepairPlayerVehicleBindable.Event:Connect(function(player: Player)
	if typeof(player) == "Instance" and player:IsA("Player") then
		local veh = playerVehicles[player.UserId]
		if veh then
			repairVehicle(veh, true)
		end
	end
end)

--------------------------------------------------------------------------------
-- Player Lifecycle, Live Customization & Garage Upgrade Attribute Sync
--------------------------------------------------------------------------------
local UPGRADE_ATTRS = {
	"Upgrade_Engine",
	"Upgrade_Turbo",
	"Upgrade_Armor",
	"Upgrade_Nitro",
	"Upgrade_Plow",
	"Upgrade_Tires",
	"Upgrade_BountyMagnet",
	"Upgrade_Rollcage",
	"Upgrade_Magnet",
	"Upgrade_CashMagnet",
	"Upgrade_RoofTurretCore",
	"Upgrade_RoofTurret",
	"Pass_TurretOverdrive",
	"Upgrade_WeaponOverclock",
	"Upgrade_VestPlating",
	"Upgrade_DashThrusters",
	"Upgrade_WeakpointOptics",
	"Upgrade_ReloadServos",
	"EngineLevel",
	"TurboLevel",
	"ArmorLevel",
	"NitroLevel",
	"PlowLevel",
	"TiresLevel",
	"BountyMagnetLevel",
	"RollcageLevel",
	"MagnetLevel",
	"CashMagnetLevel",
	"RoofTurretCoreLevel",
	"RoofTurretLevel",
	"WeaponOverclockLevel",
	"ReloadServosLevel",
	"VestOverclockBonus",
	"EquippedWeapon",
	"EquippedWeaponId",
	"SelectedWeapon",
	"SpikedDozerBlade",
	"Gadget_SpikedDozerBlade",
	"RoofTurret",
	"AutoTurret",
	"Gadget_RoofTurret",
	"Gadget_AutoTurret",
	"EquippedGadget",
	"PassiveGadget",
	"EquippedPassiveGadget",
	"ActiveGadgetsCSV",
	"EquippedGadgetsCSV",
}

local CUSTOMIZATION_ATTRS = {
	"VehiclePaintIndex",
	"PaintIndex",
	"SelectedPaint",
	"SelectedPaintColor",
	"VehicleFinish",
	"SelectedFinish",
	"VehicleRimIndex",
	"SelectedRim",
	"VehicleUnderglowIndex",
	"SelectedUnderglow",
}

local function onPlayerAdded(player: Player)
	player:SetAttribute("InVehicle", false)
	player:SetAttribute("IsDriving", false)

	local function onCharacterAdded(character: Model)
		local isInitialJoin = not initialJoinSpawnComplete[player.UserId]
		if isInitialJoin then
			task.wait(0.20)
			local dataDeadline = os.clock() + 0.45
			while player.Parent and player.Character == character and player:GetAttribute("DataLoaded") ~= true and os.clock() < dataDeadline do
				task.wait(0.05)
			end
		else
			task.wait(0.25)
		end

		if not player.Parent or player.Character ~= character then
			return
		end

		local hum = character:FindFirstChildOfClass("Humanoid")
		local hrp = (character:FindFirstChild("HumanoidRootPart") or character:WaitForChild("HumanoidRootPart", 3)) :: BasePart?
		if not hrp or not hrp.Parent then
			initialJoinSpawnComplete[player.UserId] = true
			initialJoinCompletedAt[player.UserId] = os.clock()
			return
		end

		-- If player already explicitly summoned/equipped a car while waiting, respect that active seat session!
		local explicitAt = lastExplicitVehicleActionAt[player.UserId]
		if explicitAt and (os.clock() - explicitAt) < 1.5 and hum and hum.Sit then
			initialJoinSpawnComplete[player.UserId] = true
			initialJoinCompletedAt[player.UserId] = os.clock()
			return
		end

		if hum and hum.Sit then
			hum.Sit = false
		end

		local shouldSpawnInSkyLobby = (player:GetAttribute("HasDeployedOnce") ~= true)
			or (player:GetAttribute("InCommandLobby") == true)
		local inHQSpawnArea = isInitialJoin or (math.abs(hrp.Position.X) < 48 and hrp.Position.Z > -35 and hrp.Position.Z < 68)
		local archetypeId = getPlayerEquippedArchetype(player)
		local bayOrSideCF: CFrame

		if shouldSpawnInSkyLobby then
			local skyLobbyCF = resolveSkyCommandLobbySpawnCFrame(player, character)
			character:PivotTo(skyLobbyCF)
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			bayOrSideCF = resolveHQVehicleBayCFrame(player, playerVehicles[player.UserId])
		elseif inHQSpawnArea then
			-- Already-deployed player respawning on ground HQ Safe Shelter Plaza (InCommandLobby stays false!)
			local onFootCF = resolveHQOnFootSpawnCFrame(player, character)
			character:PivotTo(onFootCF)
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			bayOrSideCF = resolveHQVehicleBayCFrame(player, playerVehicles[player.UserId])
		else
			local rideClearance = VehicleCatalog.GetRideClearance(archetypeId, 1.0)
			local look = hrp.CFrame.LookVector
			local flatLook = Vector3.new(look.X, 0, look.Z)
			if flatLook.Magnitude < 0.05 then
				flatLook = Vector3.new(0, 0, -1)
			else
				flatLook = flatLook.Unit
			end
			local sideRight = flatLook:Cross(Vector3.yAxis)
			sideRight = if sideRight.Magnitude >= 0.05 then sideRight.Unit else Vector3.xAxis
			local sidePos = hrp.Position + sideRight * 10.5
			local maxWheelHitY = sampleFourCornerGroundY(sidePos.X, sidePos.Z, flatLook, archetypeId, 1.0, hrp.Position.Y, playerVehicles[player.UserId])
			local spawnPos = Vector3.new(sidePos.X, math.max(maxWheelHitY, 0.0) + rideClearance + 0.08, sidePos.Z)
			bayOrSideCF = CFrame.lookAt(spawnPos, spawnPos + flatLook)
		end

		player:SetAttribute("InVehicle", false)
		player:SetAttribute("IsDriving", false)
		SpawnPlayerVehicle(player, archetypeId, bayOrSideCF, false)
		initialJoinSpawnComplete[player.UserId] = true
		initialJoinCompletedAt[player.UserId] = os.clock()
	end

	player.CharacterAdded:Connect(onCharacterAdded)
	if player.Character then
		task.spawn(onCharacterAdded, player.Character)
	end

	-- Live-update vehicle stats & 3D upgrade kits
	for _, attr in ipairs(UPGRADE_ATTRS) do
		player:GetAttributeChangedSignal(attr):Connect(function()
			local veh = playerVehicles[player.UserId]
			if veh and veh.Parent then
				ApplyUpgradesToVehicle(player, veh)
				applyPlayerVehicleCollisionGroup(player, veh)
			end
		end)
	end

	-- Live-update paint, finish, rims & underglow without needing to destroy/respawn the car!
	for _, attr in ipairs(CUSTOMIZATION_ATTRS) do
		player:GetAttributeChangedSignal(attr):Connect(function()
			local veh = playerVehicles[player.UserId]
			if veh and veh.Parent then
				ApplyCustomizationToVehicle(player, veh)
			end
		end)
	end

	player:GetAttributeChangedSignal("SmashPowerTier"):Connect(function()
		local veh = playerVehicles[player.UserId]
		if veh and veh.Parent then
			applyPlayerVehicleCollisionGroup(player, veh)
		end
	end)

	player:GetAttributeChangedSignal("RebirthCount"):Connect(function()
		local veh = playerVehicles[player.UserId]
		if veh and veh.Parent then
			applyRebirthLook(player, veh)
		end
	end)

	player:GetAttributeChangedSignal("EquippedVehicle"):Connect(function()
		if not initialJoinSpawnComplete[player.UserId] then
			return
		end
		local newType = getPlayerEquippedArchetype(player)
		local currentVeh = playerVehicles[player.UserId]
		local now = os.clock()
		local joinDoneAt = initialJoinCompletedAt[player.UserId] or 0
		local explicitAt = lastExplicitVehicleActionAt[player.UserId] or 0
		local isLateProfileHydration = (now - joinDoneAt) < 1.5 and (now - explicitAt) > 1.0

		if currentVeh and currentVeh.Parent then
			local currentType = tostring(currentVeh:GetAttribute("VehicleType") or "")
			if currentType ~= newType then
				local seat = currentVeh:FindFirstChild("DriveSeat") :: VehicleSeat?
				local char = player.Character
				local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
				local isSeatedInCurrent = (seat ~= nil and hum ~= nil and seat.Occupant == hum)
				local chassis = currentVeh.PrimaryPart
				if isLateProfileHydration and not isSeatedInCurrent then
					local bayCF = if chassis then chassis.CFrame else resolveHQVehicleBayCFrame(player, currentVeh)
					SpawnPlayerVehicle(player, newType, bayCF, false)
				else
					local cf = if isSeatedInCurrent and chassis then chassis.CFrame else nil
					handleHotSwapRequest(player, newType, cf, true)
				end
			end
		elseif not isLateProfileHydration then
			handleHotSwapRequest(player, newType, nil, true)
		end
	end)
end

local function onPlayerRemoving(player: Player)
	local veh = playerVehicles[player.UserId]
	if veh and veh.Parent then
		veh:Destroy()
	end
	playerVehicles[player.UserId] = nil
	lastMechanicHealAt[player.UserId] = nil
	lastSummonAt[player.UserId] = nil
	lastHotSwapAt[player.UserId] = nil
	lastHotSwapType[player.UserId] = nil
	lastHotSwapAutoSit[player.UserId] = nil
	initialJoinSpawnComplete[player.UserId] = nil
	initialJoinCompletedAt[player.UserId] = nil
	lastExplicitVehicleActionAt[player.UserId] = nil
	lastLockedWarnAt[player.UserId] = nil
	lastVehicleExitAt[player.UserId] = nil
end

for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, player)
end
Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)

CollectionService:GetInstanceAddedSignal("Vehicle"):Connect(function(inst: Instance)
	if inst:IsA("Model") and not isNonDrivableShowcaseDisplay(inst) then
		task.spawn(hookVehicleModel, inst)
	end
end)

for _, unit in ipairs(CollectionService:GetTagged("PoliceUnit")) do
	if unit:IsA("Model") then
		applyTrafficCollisionGroup(unit)
	end
end
CollectionService:GetInstanceAddedSignal("PoliceUnit"):Connect(function(inst: Instance)
	if inst:IsA("Model") then
		task.spawn(applyTrafficCollisionGroup, inst)
	end
end)

local reapplyCollisionPending = false
local function reapplyAllCollisionGroups()
	configureVehicleAndAlienCollisionGroups()
	for userId, model in pairs(playerVehicles) do
		local plr = Players:GetPlayerByUserId(userId)
		if plr and model and model.Parent then
			applyPlayerVehicleCollisionGroup(plr, model)
		end
	end
	for _, unit in ipairs(CollectionService:GetTagged("PoliceUnit")) do
		if unit:IsA("Model") and unit.Parent then
			applyTrafficCollisionGroup(unit)
		end
	end
	for _, veh in ipairs(CollectionService:GetTagged("Vehicle")) do
		if veh:IsA("Model") and veh.Parent and isTrafficLikeVehicle(veh) then
			applyTrafficCollisionGroup(veh)
		end
	end
end
local function scheduleReapplyAllCollisionGroups()
	if reapplyCollisionPending then
		return
	end
	reapplyCollisionPending = true
	task.spawn(function()
		reapplyCollisionPending = false
		reapplyAllCollisionGroups()
	end)
end
Workspace:GetAttributeChangedSignal("CollisionGroupsReady"):Connect(function()
	if Workspace:GetAttribute("CollisionGroupsReady") == true then
		scheduleReapplyAllCollisionGroups()
	end
end)
if Workspace:GetAttribute("CollisionGroupsReady") == true then
	scheduleReapplyAllCollisionGroups()
end

-- Defer parked vehicle placement slightly if city geometry is still streaming in so ground raycasts hit real asphalt
local function isCityWorldReady(): boolean
	return Workspace:GetAttribute("IronhavenReady") == true
		or Workspace:GetAttribute("CityReady") == true
		or Workspace:GetAttribute("WorldReady") == true
		or Workspace:GetAttribute("LeoCityReady") == true
end

CollectionService:GetInstanceAddedSignal("ShowcaseDisplayCar"):Connect(function(inst: Instance)
	if inst:IsA("Model") then
		tagShowcaseDisplayModel(inst)
	end
end)

task.spawn(function()
	local hasWorldBuilder = Workspace:FindFirstChild("LeoCity") ~= nil
		or game:GetService("ServerScriptService"):FindFirstChild("WorldBuilderService") ~= nil
	local waitBudget = if hasWorldBuilder then 20.0 else 3.0
	local waitDeadline = os.clock() + waitBudget
	while not isCityWorldReady() and os.clock() < waitDeadline do
		task.wait(0.15)
	end
	spawnParkedCityVehicles()
	task.wait(0.25)
	ensureCentralPlazaDealershipShowcases()
end)

--------------------------------------------------------------------------------
-- Heartbeat (10 Hz Throttled Loop, accum >= 0.10):
--   1. Instant Void Rescue (Chassis.Position.Y < -3)
--   2. Proactive >52-Degree Server Anti-Flip & Fast (<0.65s) Auto-Righting
--   3. Safe Mechanic / GaragePad / Pit-Stop Proximity Auto-Repair (Event-Cached)
--------------------------------------------------------------------------------
local safetyCheckAccumulator = 0
local MECHANIC_HEAL_RADIUS_SQ = MECHANIC_HEAL_RADIUS * MECHANIC_HEAL_RADIUS

local function rescueOrAutoRightVehicle(veh: Model, now: number)
	if not veh.Parent or veh:GetAttribute("IsWrecked") == true then
		flippedSinceByVehicle[veh] = nil
		return
	end
	local chassis = veh.PrimaryPart or veh:FindFirstChild("Chassis") :: BasePart?
	if not chassis or chassis.Anchored then
		return
	end

	local pos = chassis.Position
	local vType = tostring(veh:GetAttribute("VehicleType") or veh.Name)
	local scale = tonumber(veh:GetAttribute("BulkScale")) or 1.0
	local rideClearance = tonumber(veh:GetAttribute("RideClearance")) or VehicleCatalog.GetRideClearance(vType, scale)

	-- 1. INSTANT VOID RESCUE (Y < -3): immediately rescue onto nearest valid road before falling into void!
	if pos.Y < VOID_RESCUE_THRESHOLD_Y then
		local look = chassis.CFrame.LookVector
		local flatLook = Vector3.new(look.X, 0, look.Z)
		if flatLook.Magnitude < 0.05 then
			flatLook = Vector3.new(0, 0, -1)
		else
			flatLook = flatLook.Unit
		end
		local safeX, groundY, safeZ = findNearestSafeRoadLocation(pos, vType, scale, flatLook)
		local rescuePos = Vector3.new(safeX, math.max(groundY, 0.5) + rideClearance + 0.25, safeZ)
		veh:PivotTo(CFrame.lookAt(rescuePos, rescuePos + flatLook))
		local vel = chassis.AssemblyLinearVelocity
		chassis.AssemblyLinearVelocity = Vector3.new(vel.X * 0.2, 0, vel.Z * 0.2)
		chassis.AssemblyAngularVelocity = Vector3.zero
		flippedSinceByVehicle[veh] = nil
		return
	end

	-- 2. PROACTIVE >52 DEG STABILIZATION & FAST (<0.65s) SERVER AUTO-RIGHTING
	if hasActiveBossRepulsorKnockback(veh, chassis, now) then
		flippedSinceByVehicle[veh] = nil
		return
	end

	local upVec = chassis.CFrame.UpVector
	local upY = upVec.Y
	local seat = veh:FindFirstChild("DriveSeat") :: VehicleSeat?
	local hasDriver = (seat ~= nil and seat.Occupant ~= nil)

	-- Proactive self-righting torque for unoccupied server-simulated vehicles tilted past 52 degrees
	if (not hasDriver) and upY < PROACTIVE_RIGHTING_UP_Y and upY >= FLIP_UPVECTOR_THRESHOLD then
		local restoreCross = upVec:Cross(Vector3.yAxis)
		if restoreCross.Magnitude > 0.05 then
			local tiltExcess = math.clamp((PROACTIVE_RIGHTING_UP_Y - upY) / PROACTIVE_RIGHTING_UP_Y, 0.1, 1.0)
			local curAng = chassis.AssemblyAngularVelocity
			chassis.AssemblyAngularVelocity = curAng:Lerp(restoreCross.Unit * (5.2 * tiltExcess), 0.55)
		end
	end

	if upY < FLIP_UPVECTOR_THRESHOLD then
		local since = flippedSinceByVehicle[veh]
		local triggerDelay = if hasDriver then FLIP_AUTORIGHT_DELAY_OCCUPIED else FLIP_AUTORIGHT_DELAY_UNOCCUPIED
		if since == nil then
			flippedSinceByVehicle[veh] = now
		elseif (now - since) >= triggerDelay then
			local look = chassis.CFrame.LookVector
			local flatLook = Vector3.new(look.X, 0, look.Z)
			if flatLook.Magnitude < 0.05 then
				flatLook = Vector3.new(0, 0, -1)
			else
				flatLook = flatLook.Unit
			end
			local safeX, groundY, safeZ = findNearestSafeRoadLocation(pos, vType, scale, flatLook)
			local uprightPos = Vector3.new(safeX, math.max(groundY, 0.5) + rideClearance + 1.25, safeZ)
			veh:PivotTo(CFrame.lookAt(uprightPos, uprightPos + flatLook))
			local vel = chassis.AssemblyLinearVelocity
			chassis.AssemblyLinearVelocity = Vector3.new(vel.X * 0.25, 0, vel.Z * 0.25)
			chassis.AssemblyAngularVelocity = Vector3.zero
			flippedSinceByVehicle[veh] = nil
		end
	elseif upY >= 0.50 then
		flippedSinceByVehicle[veh] = nil
	end
end

RunService.Heartbeat:Connect(function(dt: number)
	safetyCheckAccumulator += dt
	if safetyCheckAccumulator < 0.10 then
		return
	end
	safetyCheckAccumulator = 0

	local now = os.clock()

	-- A. Fast void-rescue & anti-flip auto-righting across ALL active vehicles
	for _, veh in ipairs(vehiclesFolder:GetChildren()) do
		if veh:IsA("Model") then
			rescueOrAutoRightVehicle(veh, now)
		end
	end
	for _, veh in ipairs(parkedVehiclesFolder:GetChildren()) do
		if veh:IsA("Model") then
			rescueOrAutoRightVehicle(veh, now)
		end
	end

	-- B. Safe Mechanic / GaragePad / PitStop auto-repair + Armored Roof Turret Defense (zero GetTagged!)
	for _, player in ipairs(Players:GetPlayers()) do
		local veh = playerVehicles[player.UserId]
		if not veh or not veh.Parent then
			continue
		end
		local chassis = veh.PrimaryPart
		if not chassis then
			continue
		end

		aimAndAutoFireArmoredRoofTurret(player, veh, now)

		local hp = tonumber(veh:GetAttribute("Health")) or 100
		local maxHp = tonumber(veh:GetAttribute("MaxHealth")) or 100
		local isFlipped = chassis.CFrame.UpVector.Y < 0.50
		if hp >= maxHp and veh:GetAttribute("IsWrecked") ~= true and veh:GetAttribute("IsDestroyed") ~= true and not isFlipped then
			continue
		end

		if lastMechanicHealAt[player.UserId] and now - lastMechanicHealAt[player.UserId] < MECHANIC_COOLDOWN then
			continue
		end

		local pos = chassis.Position
		local nearMechanic = false

		for i = 1, #DEFAULT_MECHANIC_SPOTS do
			local spot = DEFAULT_MECHANIC_SPOTS[i]
			local dx = pos.X - spot.Position.X
			local dz = pos.Z - spot.Position.Z
			if (dx * dx + dz * dz) <= MECHANIC_HEAL_RADIUS_SQ then
				nearMechanic = true
				break
			end
		end

		if not nearMechanic then
			for i = 1, #cachedServicePadList do
				local tagged = cachedServicePadList[i]
				if tagged.Parent then
					local spotPos: Vector3? = nil
					if tagged:IsA("BasePart") then
						spotPos = tagged.Position
					elseif tagged:IsA("Model") and tagged.PrimaryPart then
						spotPos = tagged.PrimaryPart.Position
					end
					if spotPos then
						local dx = pos.X - spotPos.X
						local dy = pos.Y - spotPos.Y
						local dz = pos.Z - spotPos.Z
						if (dx * dx + dy * dy + dz * dz) <= MECHANIC_HEAL_RADIUS_SQ then
							nearMechanic = true
							break
						end
					end
				end
			end
		end

		if nearMechanic then
			lastMechanicHealAt[player.UserId] = now
			repairVehicle(veh, true)
		end
	end
end)

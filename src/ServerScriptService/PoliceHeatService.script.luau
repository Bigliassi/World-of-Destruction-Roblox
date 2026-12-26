--!strict
--[[
	PoliceHeatService.script.luau
	World of Destruction (Roblox) -- Wave 11 Allied City Defense Patrols

	Reframed for Wave 11 "Defend Leo's City":
	- Police are Allied City Defense Patrols protecting Leo's City alongside players
	  against Alien Monster Destroyers!
	- Automatic Wanted Heat Star accumulation and player busting/fining are disabled
	  during normal Alien Defense gameplay (`HeatStars` stays `0` so no confusing
	  wanted-bounty bar clutters the HUD and police never arrest the heroes defending
	  the city!).
	- All Remotes, Bindables, attributes, and opt-in legacy pursuit handlers
	  (`Workspace:GetAttribute("EnableLegacyWantedPursuit") == true`) remain 100%
	  intact for backward compatibility so zero callers ever error.
]]

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local VehicleCatalog: any = (function()
	local ok, mod = pcall(function()
		return require(ReplicatedStorage:WaitForChild("Shared", 10):WaitForChild("VehicleCatalog", 10))
	end)
	return if ok and type(mod) == "table" then mod else nil
end)()

--------------------------------------------------------------------------------
-- Constants & 5-Star Heat Configuration
--------------------------------------------------------------------------------
local HEAT_POINTS_PER_STAR = 100
local MAX_HEAT_STARS = 5
local MAX_TOTAL_HEAT = HEAT_POINTS_PER_STAR * MAX_HEAT_STARS -- 500

local LINE_OF_SIGHT_RANGE = 155 -- studs within which police maintain active sight
local EVADE_COOLDOWN_DELAY = 4.0 -- seconds out of sight before heat begins decaying
local HEAT_DECAY_PER_SECOND = 22.0 -- heat points drained per second while evading
local WARNING_DECAY_DELAY = 3.5 -- seconds of not smashing before 0-Star warning heat decays
local WARNING_DECAY_PER_SECOND = 10.0 -- heat points/sec drained during 0-Star warning (< 100 heat)
local FIRST_STAR_DISPATCH_DELAY = 3.5 -- seconds dispatch delay when first crossing TotalHeat >= 100
local PURSUIT_SPAWN_MIN_DIST = 150 -- minimum road corridor spawn distance (studs)
local PURSUIT_SPAWN_MAX_DIST = 190 -- maximum road corridor spawn distance (studs)

local BUSTED_RANGE = 18.0 -- studs proximity for boxing in / arresting player
local BUSTED_MAX_PLAYER_SPEED = 16.0 -- studs/sec considered immobilized / boxed in
local BUSTED_HOLD_DURATION = 4.0 -- 4 seconds immobilized/boxed in -> "BUSTED!"
local BUSTED_DECAY_RATE = 1.6 -- how quickly the busted meter drains when breaking free

local TAKEDOWN_CONTACT_RANGE = 13.5 -- studs proximity for vehicle-vs-cop collision check
local TAKEDOWN_MIN_SPEED = 42.0 -- studs/sec minimum ramming speed to damage police unit
local TAKEDOWN_INSTANT_WRECK_SPEED = 78.0 -- studs/sec instant smash threshold

local ROADBLOCK_COOLDOWN = 16.0 -- seconds between roadblock deployments (Star 3+)
local SPIKESTRIP_COOLDOWN = 14.0 -- seconds between spike strip deployments (Star 4+)

local DEFAULT_POLICE_STATION_CFRAME = CFrame.new(0, 4.5, 0)

-- Wave 11 Allied City Defense Framing:
-- Police are allies helping protect Leo's City! Wanted Heat Stars and player busting
-- stay disabled during normal Alien Defense gameplay unless explicitly opted in.
Workspace:SetAttribute("AlliedCityDefensePatrols", true)

local function isAlliedCityDefenseMode(player: Player?): boolean
	if Workspace:GetAttribute("EnableLegacyWantedPursuit") == true then
		return false
	end
	if player and player:GetAttribute("EnableLegacyWantedPursuit") == true then
		return false
	end
	return true
end

export type PoliceUnitKind = "Cruiser" | "InterceptorSUV" | "SWATEnforcer"

type UnitArchetype = {
	Kind: PoliceUnitKind,
	DisplayName: string,
	BodySize: Vector3,
	BodyColor: Color3,
	AccentColor: Color3,
	Speed: number,
	TurnRate: number,
	MaxHP: number,
	TakedownCash: number,
	RamAggression: number,
}

local UNIT_ARCHETYPES: { [PoliceUnitKind]: UnitArchetype } = {
	Cruiser = {
		Kind = "Cruiser",
		DisplayName = "Patrol Cruiser",
		BodySize = Vector3.new(6.2, 3.2, 13.5),
		BodyColor = Color3.fromRGB(238, 240, 246),
		AccentColor = Color3.fromRGB(16, 28, 78),
		Speed = 62,
		TurnRate = 2.4,
		MaxHP = 100,
		TakedownCash = 350,
		RamAggression = 1.0,
	},
	InterceptorSUV = {
		Kind = "InterceptorSUV",
		DisplayName = "Patrol SUV Interceptor",
		BodySize = Vector3.new(6.8, 4.2, 14.8),
		BodyColor = Color3.fromRGB(22, 26, 36),
		AccentColor = Color3.fromRGB(230, 235, 245),
		Speed = 70,
		TurnRate = 2.6,
		MaxHP = 150,
		TakedownCash = 650,
		RamAggression = 1.35,
	},
	SWATEnforcer = {
		Kind = "SWATEnforcer",
		DisplayName = "Heavy Tactical Enforcer",
		BodySize = Vector3.new(8.2, 5.8, 18.5),
		BodyColor = Color3.fromRGB(28, 36, 52),
		AccentColor = Color3.fromRGB(12, 16, 24),
		Speed = 56,
		TurnRate = 1.85,
		MaxHP = 260,
		TakedownCash = 1100,
		RamAggression = 1.75,
	},
}

local HEAT_BOUNTY_MULTIPLIERS: { [number]: number } = {
	[0] = 1.00,
	[1] = 1.25,
	[2] = 1.50,
	[3] = 2.00,
	[4] = 2.75,
	[5] = 3.50,
}

-- Star-by-Star Force Roster
local STAR_ROSTER: { [number]: { Units: { PoliceUnitKind }, EnableRoadblocks: boolean, EnableSpikeStrips: boolean, EnableHelicopter: boolean } } = {
	[1] = {
		Units = { "Cruiser" },
		EnableRoadblocks = false,
		EnableSpikeStrips = false,
		EnableHelicopter = false,
	},
	[2] = {
		Units = { "Cruiser", "Cruiser" },
		EnableRoadblocks = false,
		EnableSpikeStrips = false,
		EnableHelicopter = false,
	},
	[3] = {
		Units = { "Cruiser", "Cruiser", "InterceptorSUV" },
		EnableRoadblocks = true,
		EnableSpikeStrips = false,
		EnableHelicopter = false,
	},
	[4] = {
		Units = { "Cruiser", "InterceptorSUV", "SWATEnforcer", "SWATEnforcer" },
		EnableRoadblocks = true,
		EnableSpikeStrips = true,
		EnableHelicopter = false,
	},
	[5] = {
		Units = { "Cruiser", "InterceptorSUV", "InterceptorSUV", "SWATEnforcer", "SWATEnforcer" },
		EnableRoadblocks = true,
		EnableSpikeStrips = true,
		EnableHelicopter = true,
	},
}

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

local serverEventsFolder = ensureFolder(ServerStorage, "Events")
local destructionServerEventsFolder = ensureFolder(ServerStorage, "ServerEvents")
local remotesFolder = ensureFolder(ReplicatedStorage, "Remotes")
local policeWorldFolder = ensureFolder(Workspace, "PoliceUnits")

-- ServerStorage Bindables
local AddHeatBindable = ensureBindableEvent(ServerStorage, "AddHeatEvent")
local ClearHeatBindable = ensureBindableEvent(ServerStorage, "ClearHeatEvent")
local PoliceTakedownBindable = ensureBindableEvent(ServerStorage, "PoliceTakedownEvent")
local PlayerBustedBindable = ensureBindableEvent(ServerStorage, "PlayerBustedEvent")
local PoliceEvadedBindable = ensureBindableEvent(ServerStorage, "PoliceEvadedEvent")
local AddCashBindable = ensureBindableEvent(ServerStorage, "AddCashEvent")
local _ = AddCashBindable
local AlienWeaponDamageBindable = ensureBindableEvent(ServerStorage, "AlienWeaponDamageBindable")
local RoamingAlienDamageBindable = ensureBindableEvent(ServerStorage, "RoamingAlienDamageBindable")
local VehicleRepairedBindable = ensureBindableEvent(ServerStorage, "VehicleRepairedEvent")
local GadgetPolicePulseBindable = ensureBindableEvent(destructionServerEventsFolder, "GadgetPolicePulse")
local MissionBossHeistAlarmBindable = ensureBindableEvent(destructionServerEventsFolder, "MissionBossHeistAlarm")
local PlayerEnteredSafeBayBindable = ensureBindableEvent(destructionServerEventsFolder, "PlayerEnteredSafeBay")

local FolderAddHeatBindable = ensureBindableEvent(serverEventsFolder, "AddHeatEvent")
local FolderClearHeatBindable = ensureBindableEvent(serverEventsFolder, "ClearHeatEvent")

-- ReplicatedStorage Remotes
local PoliceAlertRemote = ensureRemoteEvent(remotesFolder, "PoliceAlert")
local HeatUpdateRemote = ensureRemoteEvent(remotesFolder, "HeatUpdate")
local PlayerBustedRemote = ensureRemoteEvent(remotesFolder, "PlayerBusted")
local ReportCopImpactRemote = ensureRemoteEvent(remotesFolder, "ReportCopImpact")
local StyleCalloutRemote = ensureRemoteEvent(remotesFolder, "StyleCallout")
local NotificationRemote = ensureRemoteEvent(remotesFolder, "Notification")
local _ = StyleCalloutRemote
local _ = NotificationRemote

local RootPoliceAlertRemote = ensureRemoteEvent(ReplicatedStorage, "PoliceAlertEvent")
local RootPlayerBustedRemote = ensureRemoteEvent(ReplicatedStorage, "PlayerBustedEvent")
local RootReportCopImpactRemote = ensureRemoteEvent(ReplicatedStorage, "PoliceTakedown")

--------------------------------------------------------------------------------
-- Active Pursuit Data Structures
--------------------------------------------------------------------------------
type CopPartOffset = {
	Part: BasePart,
	Offset: CFrame,
}

type CopWheelEntry = {
	Tire: BasePart,
	Rim: BasePart,
	Spoke: BasePart,
	BaseOffset: CFrame,
}

type CopWheelWeldEntry = {
	Weld: Weld,
	BaseC0: CFrame,
}

type ActiveCopUnit = {
	Id: string,
	Kind: PoliceUnitKind,
	Archetype: UnitArchetype,
	Model: Model,
	Chassis: BasePart,
	RedSiren: Part,
	BlueSiren: Part,
	RedLight: PointLight,
	BlueLight: PointLight,
	PartOffsets: { CopPartOffset },
	Wheels: { CopWheelEntry },
	WheelWelds: { CopWheelWeldEntry },
	WheelRadius: number,
	WheelClearance: number,
	HalfWheelbase: number,
	VehicleLength: number,
	WheelSpin: number,
	Heading: number,
	HP: number,
	StunTimer: number,
	RamPhase: number,
	SlotIndex: number,
}

type ActiveRoadblock = {
	Model: Model,
	SpawnedAt: number,
}

type ActiveSpikeStrip = {
	Model: Model,
	TriggerPart: Part,
	Triggered: boolean,
	SpawnedAt: number,
}

type ActiveHelicopter = {
	Model: Model,
	Hull: Part,
	Rotor: Part,
	SearchlightBeam: Beam?,
	SpotLight: SpotLight,
	GroundSpot: Part,
	OrbitAngle: number,
}

type PlayerHeatState = {
	TotalHeat: number, -- 0..500
	HeatStars: number, -- 0..5
	HeatProgress: number, -- 0..100 within current star (or 0..99% warning toward Star 1)
	LastCrimeAt: number,
	LastSeenByPoliceAt: number,
	InLineOfSight: boolean,
	BustedTimer: number, -- 0..4.0 seconds
	ReachedFiveStarBanner: boolean,
	PursuitDispatchPending: boolean,
	PursuitDispatchReadyAt: number,
	Units: { ActiveCopUnit },
	Roadblocks: { ActiveRoadblock },
	SpikeStrips: { ActiveSpikeStrip },
	Helicopter: ActiveHelicopter?,
	LastRoadblockAt: number,
	LastSpikeStripAt: number,
	LastImpactReportAt: number,
	ShownFirstChaseTip: boolean,
	BustPausedUntil: number,
}

local playerHeatStates: { [number]: PlayerHeatState } = {}

--------------------------------------------------------------------------------
-- Player & Vehicle Pose / Velocity Helpers
--------------------------------------------------------------------------------
local function getPlayerVehicleOrRoot(player: Player): (BasePart?, Model?)
	local character = player.Character
	if character then
		local hum = character:FindFirstChildOfClass("Humanoid")
		if hum and hum.SeatPart then
			local seatModel = hum.SeatPart:FindFirstAncestorOfClass("Model")
			if seatModel and seatModel ~= character then
				local primary = seatModel.PrimaryPart or seatModel:FindFirstChild("Chassis") :: BasePart? or hum.SeatPart
				return primary, seatModel
			end
		end
	end

	local namePrefix = player.Name .. "_"
	for _, folderName in ipairs({ "Vehicles", "PlayerVehicles" }) do
		local vehiclesFolder = Workspace:FindFirstChild(folderName)
		if vehiclesFolder then
			for _, child in ipairs(vehiclesFolder:GetChildren()) do
				if child:IsA("Model") then
					local ownerId = tonumber(child:GetAttribute("OwnerUserId"))
					if
						ownerId == player.UserId
						or string.sub(child.Name, 1, #namePrefix) == namePrefix
						or child.Name == player.Name
					then
						local primary = child.PrimaryPart or child:FindFirstChild("Chassis") :: BasePart? or child:FindFirstChildWhichIsA("BasePart")
						if primary then
							return primary, child
						end
					end
				end
			end
		end
	end

	if character then
		local hrp = character:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			return hrp, character
		end
	end
	return nil, nil
end

local function getPlayerMotion(player: Player): (Vector3, Vector3, number, Vector3, number)
	local rootPart, model = getPlayerVehicleOrRoot(player)
	if not rootPart then
		return Vector3.new(0, 3, 0), Vector3.new(0, 0, -1), 0, Vector3.zero, 13.6
	end

	local pos = rootPart.Position
	local look = rootPart.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	if flatLook.Magnitude > 0.001 then
		flatLook = flatLook.Unit
	else
		flatLook = Vector3.new(0, 0, -1)
	end

	local vel = rootPart.AssemblyLinearVelocity
	local speed = vel.Magnitude

	-- Also support kinematic vehicle controllers that store speed as an attribute
	local attrSpeed = tonumber(
		rootPart:GetAttribute("CurrentSpeed")
		or (if model then model:GetAttribute("CurrentSpeed") or model:GetAttribute("Speed") else nil)
		or player:GetAttribute("VehicleSpeed")
	)
	if attrSpeed and math.abs(attrSpeed) > speed then
		speed = math.abs(attrSpeed)
		vel = flatLook * attrSpeed
	end

	local playerLen = math.clamp(math.max(rootPart.Size.X, rootPart.Size.Z), 10.5, 28.0)
	return pos, flatLook, speed, vel, playerLen
end

--------------------------------------------------------------------------------
-- Ground-Raycast Tire-Flush Pose & Nearest Green Pit-Stop Safe-Arch Cache
--------------------------------------------------------------------------------
local policeGroundRayParams = RaycastParams.new()
policeGroundRayParams.FilterType = Enum.RaycastFilterType.Exclude
policeGroundRayParams.IgnoreWater = true

local lastGroundFilterRefreshAt = 0

local function refreshPoliceGroundRayFilter()
	local now = os.clock()
	if now - lastGroundFilterRefreshAt < 0.75 then
		return
	end
	lastGroundFilterRefreshAt = now

	local excludeList: { Instance } = { policeWorldFolder }
	for _, folderName in ipairs({
		"Vehicles",
		"PlayerVehicles",
		"PoliceVehicles",
		"TrafficVehicles",
		"ParkedVehicles",
		"LeoCityAI",
		"Pedestrians",
		"IronhavenLootDrops",
		"WoDSmashFXPool",
		"WoDDebris",
	}) do
		local f = Workspace:FindFirstChild(folderName)
		if f then
			table.insert(excludeList, f)
		end
	end
	local leoCity = Workspace:FindFirstChild("LeoCity")
	if leoCity then
		for _, subName in ipairs({ "ParkedVehicles", "TrafficVehicles", "Pedestrians" }) do
			local sub = leoCity:FindFirstChild(subName)
			if sub then
				table.insert(excludeList, sub)
			end
		end
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			table.insert(excludeList, plr.Character)
		end
	end
	policeGroundRayParams.FilterDescendantsInstances = excludeList
end

local function sampleRawGroundY(x: number, z: number): number
	local startY = 60.0
	for _ = 1, 3 do
		local hit = Workspace:Raycast(Vector3.new(x, startY, z), Vector3.new(0, -(startY + 25.0), 0), policeGroundRayParams)
		if not hit then
			break
		end
		local inst = hit.Instance
		local isTerrain = (inst == Workspace.Terrain)
		local isDestructibleProp = not isTerrain
			and (
				inst:GetAttribute("IsDestructible") == true
				or CollectionService:HasTag(inst, "Destructible")
				or (inst.Parent ~= nil and CollectionService:HasTag(inst.Parent, "Destructible"))
			)
		local isNonSurface = not isTerrain and (not inst.CanCollide or (inst.Size.X < 9.0 and inst.Size.Z < 9.0 and inst.Size.Y > 1.2))
		if isDestructibleProp or isNonSurface then
			startY = hit.Position.Y - 0.25
			if startY <= -15.0 then
				break
			end
		else
			return hit.Position.Y
		end
	end
	return 0.16
end

local function samplePoliceGroundPose(
	nx: number,
	nz: number,
	heading: number,
	halfWheelbase: number,
	wheelClearance: number
): (CFrame, Vector3)
	refreshPoliceGroundRayFilter()
	local wb = math.max(2.5, halfWheelbase)
	local fwdX = -math.sin(heading)
	local fwdZ = -math.cos(heading)
	local frontGroundY = sampleRawGroundY(nx + fwdX * wb, nz + fwdZ * wb)
	local rearGroundY = sampleRawGroundY(nx - fwdX * wb, nz - fwdZ * wb)
	local centerGroundY = sampleRawGroundY(nx, nz)

	-- Ensure chassis never dips into crest ridges while matching front/rear axle slope smoothly
	local avgAxleY = 0.5 * (frontGroundY + rearGroundY)
	local groundY = math.max(avgAxleY, centerGroundY - 0.12)
	local chassisY = groundY + wheelClearance
	local pitch = math.clamp(math.atan2(frontGroundY - rearGroundY, wb * 2.0), -math.rad(24), math.rad(24))
	local poseCF = CFrame.new(nx, chassisY, nz) * CFrame.Angles(0, heading, 0) * CFrame.Angles(pitch, 0, 0)
	return poseCF, Vector3.new(nx, chassisY, nz)
end

local cachedPitStopPositions: { Vector3 } = {}
local lastPitStopRefreshAt = 0

local function extractWorldPosition(inst: Instance): Vector3?
	if inst:IsA("BasePart") then
		return inst.Position
	elseif inst:IsA("Model") then
		local pp = inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true)
		if pp then
			return pp.Position
		end
	end
	return nil
end

local function refreshPitStopPositions()
	local now = os.clock()
	if now - lastPitStopRefreshAt < 3.0 and #cachedPitStopPositions > 0 then
		return
	end
	lastPitStopRefreshAt = now
	table.clear(cachedPitStopPositions)

	for _, tagName in ipairs({ "GreenSafeBay", "GaragePad", "PitStop", "PitStopPad", "MechanicSpot", "MechanicPad", "SpeedShopPad", "RepairArch" }) do
		for _, inst in ipairs(CollectionService:GetTagged(tagName)) do
			local p = extractWorldPosition(inst)
			if p then
				table.insert(cachedPitStopPositions, Vector3.new(p.X, math.max(0.5, p.Y), p.Z))
			end
		end
	end
	local spotsFolder = Workspace:FindFirstChild("GarageSpots")
	if spotsFolder then
		for _, child in ipairs(spotsFolder:GetChildren()) do
			local p = extractWorldPosition(child)
			if p then
				table.insert(cachedPitStopPositions, Vector3.new(p.X, math.max(0.5, p.Y), p.Z))
			end
		end
	end
	if #cachedPitStopPositions == 0 then
		-- Fallback Ironhaven Central Plaza flush East/West Pit-Stop Arches
		table.insert(cachedPitStopPositions, Vector3.new(-46, 0.5, -38))
		table.insert(cachedPitStopPositions, Vector3.new(46, 0.5, -38))
	end
end

local function findNearestPitStopPos(playerPos: Vector3): Vector3
	refreshPitStopPositions()
	local bestPos = cachedPitStopPositions[1] or Vector3.new(-46, 0.5, -38)
	local bestDistSq = math.huge
	for _, p in ipairs(cachedPitStopPositions) do
		local dx = p.X - playerPos.X
		local dz = p.Z - playerPos.Z
		local dSq = dx * dx + dz * dz
		if dSq < bestDistSq then
			bestDistSq = dSq
			bestPos = p
		end
	end
	return bestPos
end

local function updatePlayerNearestPitStopBeacon(player: Player, state: PlayerHeatState, playerPos: Vector3)
	local unbanked = tonumber(player:GetAttribute("UnbankedBounty")) or 0
	if state.HeatStars > 0 or unbanked > 0 then
		local nearest = findNearestPitStopPos(playerPos)
		local cur = player:GetAttribute("NearestPitStopPos")
		if typeof(cur) ~= "Vector3" or (cur - nearest).Magnitude > 1.5 then
			player:SetAttribute("NearestPitStopPos", nearest)
		end
	else
		if player:GetAttribute("NearestPitStopPos") ~= nil then
			player:SetAttribute("NearestPitStopPos", nil)
		end
	end
end

--------------------------------------------------------------------------------
-- Building Obstacle Filters & Road Grid Navigation Helpers
-- Note: Grand Central Ave runs NS at X = 0, while there is NO EW road at Z = 0
-- (Z = 0 cuts across Plaza, Bank, Park, and University blocks).
--------------------------------------------------------------------------------
local nsRoadCoords: { number } = { -810, -630, -450, -270, -90, 0, 90, 270, 450, 630, 810 }
local ewRoadCoords: { number } = { -810, -630, -450, -270, -90, 90, 270, 450, 630, 810 }
local ROAD_CLAMP_EXTENT = 810
local FEELER_ANGLES_RAD: { number } = {
	0,
	math.rad(-25),
	math.rad(25),
	math.rad(-55),
	math.rad(55),
}
local FEELER_RAY_LENGTH = 26.0
local BUMPER_RAY_Y = 2.5

local obstacleRayParams = RaycastParams.new()
obstacleRayParams.IgnoreWater = true
obstacleRayParams.RespectCanCollide = true

local obstacleOverlapParams = OverlapParams.new()
obstacleOverlapParams.RespectCanCollide = true

local lastFilterRefreshAt = 0

local function refreshObstacleFilters()
	local now = os.clock()
	if now - lastFilterRefreshAt < 1.0 then
		return
	end
	lastFilterRefreshAt = now

	local leoCity = Workspace:FindFirstChild("LeoCity")
	local buildingsFolder = if leoCity then leoCity:FindFirstChild("Buildings") else nil
	local landmarksFolder = if leoCity then leoCity:FindFirstChild("Landmarks") else nil

	if buildingsFolder or landmarksFolder then
		local includeList: { Instance } = {}
		if buildingsFolder then
			table.insert(includeList, buildingsFolder)
		end
		if landmarksFolder then
			table.insert(includeList, landmarksFolder)
		end
		obstacleRayParams.FilterType = Enum.RaycastFilterType.Include
		obstacleRayParams.FilterDescendantsInstances = includeList
		obstacleOverlapParams.FilterType = Enum.RaycastFilterType.Include
		obstacleOverlapParams.FilterDescendantsInstances = includeList
	else
		local excludeList: { Instance } = { policeWorldFolder }
		for _, folderName in ipairs({ "Vehicles", "PlayerVehicles", "ParkedVehicles", "LeoCityAI" }) do
			local f = Workspace:FindFirstChild(folderName)
			if f then
				table.insert(excludeList, f)
			end
		end
		if leoCity then
			for _, subName in ipairs({ "DestructibleProps", "Roads", "Sidewalks", "Trees" }) do
				local sub = leoCity:FindFirstChild(subName)
				if sub then
					table.insert(excludeList, sub)
				end
			end
		end
		local baseplate = Workspace:FindFirstChild("Baseplate")
		if baseplate then
			table.insert(excludeList, baseplate)
		end
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr.Character then
				table.insert(excludeList, plr.Character)
			end
		end
		obstacleRayParams.FilterType = Enum.RaycastFilterType.Exclude
		obstacleRayParams.FilterDescendantsInstances = excludeList
		obstacleOverlapParams.FilterType = Enum.RaycastFilterType.Exclude
		obstacleOverlapParams.FilterDescendantsInstances = excludeList
	end
end

local function nearestCoordInList(val: number, coords: { number }): number
	local best = coords[1]
	local bestDiff = math.abs(val - best)
	for i = 2, #coords do
		local c = coords[i]
		local diff = math.abs(val - c)
		if diff < bestDiff then
			bestDiff = diff
			best = c
		end
	end
	return best
end

local function nearestNSRoadCoord(val: number): number
	return nearestCoordInList(val, nsRoadCoords)
end

local function nearestEWRoadCoord(val: number): number
	return nearestCoordInList(val, ewRoadCoords)
end

local function checkBuildingOverlapAt(pos: Vector3, heading: number, bodySize: Vector3): (boolean, BasePart?)
	refreshObstacleFilters()
	local boxCF = CFrame.new(pos) * CFrame.Angles(0, heading, 0)
	local hitParts = Workspace:GetPartBoundsInBox(boxCF, bodySize * 0.9, obstacleOverlapParams)
	for _, part in ipairs(hitParts) do
		-- Ignore flat ground slabs; any vertical wall / building structure extends above Y = 1.4
		if (part.Position.Y + part.Size.Y * 0.5) > 1.4 then
			return true, part
		end
	end
	return false, nil
end

local function computeOutwardNormalFromPart(unitPos: Vector3, part: BasePart): Vector3
	local localPos = part.CFrame:PointToObjectSpace(unitPos)
	local halfX = math.max(0.5, part.Size.X * 0.5)
	local halfZ = math.max(0.5, part.Size.Z * 0.5)
	local nx = localPos.X / halfX
	local nz = localPos.Z / halfZ
	local worldNormal: Vector3
	if math.abs(nx) >= math.abs(nz) then
		local signX = if nx >= 0 then 1 else -1
		worldNormal = part.CFrame.RightVector * signX
	else
		local signZ = if nz >= 0 then 1 else -1
		worldNormal = -part.CFrame.LookVector * signZ
	end
	local flat = Vector3.new(worldNormal.X, 0, worldNormal.Z)
	if flat.Magnitude > 0.01 then
		return flat.Unit
	end
	local fallback = Vector3.new(unitPos.X - part.Position.X, 0, unitPos.Z - part.Position.Z)
	if fallback.Magnitude > 0.01 then
		return fallback.Unit
	end
	return Vector3.new(0, 0, 1)
end

local function findRoadSnapSpawn(rawPos: Vector3, playerPos: Vector3, bodySize: Vector3): (Vector3, number)
	refreshObstacleFilters()
	local spawnY = bodySize.Y * 0.5 + 0.5
	local nearX = nearestNSRoadCoord(rawPos.X)
	local nearZ = nearestEWRoadCoord(rawPos.Z)
	local distToRoadX = math.abs(rawPos.X - nearX)
	local distToRoadZ = math.abs(rawPos.Z - nearZ)

	local candidates: { Vector3 } = {}
	if distToRoadX <= distToRoadZ then
		table.insert(candidates, Vector3.new(nearX, spawnY, math.clamp(rawPos.Z, -ROAD_CLAMP_EXTENT, ROAD_CLAMP_EXTENT)))
		table.insert(candidates, Vector3.new(math.clamp(rawPos.X, -ROAD_CLAMP_EXTENT, ROAD_CLAMP_EXTENT), spawnY, nearZ))
	else
		table.insert(candidates, Vector3.new(math.clamp(rawPos.X, -ROAD_CLAMP_EXTENT, ROAD_CLAMP_EXTENT), spawnY, nearZ))
		table.insert(candidates, Vector3.new(nearX, spawnY, math.clamp(rawPos.Z, -ROAD_CLAMP_EXTENT, ROAD_CLAMP_EXTENT)))
	end
	table.insert(candidates, Vector3.new(nearX, spawnY, nearZ))

	-- Additional road intersection & boulevard fallbacks around playerPos (150..190 studs out; EW roads never use Z = 0!)
	local playerRoadX = nearestNSRoadCoord(playerPos.X)
	local playerRoadZ = nearestEWRoadCoord(playerPos.Z)
	for _, offset in ipairs({ -185, -155, 155, 185 }) do
		table.insert(candidates, Vector3.new(playerRoadX, spawnY, math.clamp(playerPos.Z + offset, -ROAD_CLAMP_EXTENT, ROAD_CLAMP_EXTENT)))
		table.insert(candidates, Vector3.new(math.clamp(playerPos.X + offset, -ROAD_CLAMP_EXTENT, ROAD_CLAMP_EXTENT), spawnY, playerRoadZ))
	end
	for _, rx in ipairs(nsRoadCoords) do
		for _, rz in ipairs(ewRoadCoords) do
			local p = Vector3.new(rx, spawnY, rz)
			local d = (p - playerPos).Magnitude
			if d >= 140 and d <= 205 then
				table.insert(candidates, p)
			end
		end
	end

	-- Prefer road corridor candidates >= 135 studs away so pursuit units arrive from a fair distance
	for _, cand in ipairs(candidates) do
		local toPlayer = Vector3.new(playerPos.X - cand.X, 0, playerPos.Z - cand.Z)
		local heading = if toPlayer.Magnitude > 0.1 then math.atan2(-toPlayer.X, -toPlayer.Z) else 0
		local blocked = checkBuildingOverlapAt(cand, heading, bodySize)
		if not blocked and toPlayer.Magnitude >= 135 then
			return cand, heading
		end
	end

	for _, cand in ipairs(candidates) do
		local toPlayer = Vector3.new(playerPos.X - cand.X, 0, playerPos.Z - cand.Z)
		local heading = if toPlayer.Magnitude > 0.1 then math.atan2(-toPlayer.X, -toPlayer.Z) else 0
		local blocked = checkBuildingOverlapAt(cand, heading, bodySize)
		if not blocked and toPlayer.Magnitude >= 85 then
			return cand, heading
		end
	end

	local fallbackPos = Vector3.new(playerRoadX, spawnY, math.clamp(playerPos.Z + 165, -ROAD_CLAMP_EXTENT, ROAD_CLAMP_EXTENT))
	local toPlayer = Vector3.new(playerPos.X - fallbackPos.X, 0, playerPos.Z - fallbackPos.Z)
	local fallbackHeading = if toPlayer.Magnitude > 0.1 then math.atan2(-toPlayer.X, -toPlayer.Z) else 0
	return fallbackPos, fallbackHeading
end

local function selectRoadWaypointToward(unitPos: Vector3, seekTarget: Vector3): Vector3
	refreshObstacleFilters()
	local origin = Vector3.new(unitPos.X, BUMPER_RAY_Y, unitPos.Z)
	local targetRayPos = Vector3.new(seekTarget.X, BUMPER_RAY_Y, seekTarget.Z)
	local toTarget = targetRayPos - origin
	if toTarget.Magnitude <= 6 then
		return seekTarget
	end

	-- Cast direct line-of-sight ray from unitPos to seekTarget
	local directHit = Workspace:Raycast(origin, toTarget, obstacleRayParams)
	if not directHit then
		return seekTarget
	end

	-- Building blocks line-of-sight: evaluate nearest Road Intersections & Boulevard corridors (Z ~= 0 for EW roads!)
	local unitRoadX = nearestNSRoadCoord(unitPos.X)
	local unitRoadZ = nearestEWRoadCoord(unitPos.Z)
	local targetRoadX = nearestNSRoadCoord(seekTarget.X)
	local targetRoadZ = nearestEWRoadCoord(seekTarget.Z)

	local waypoints: { Vector3 } = {
		Vector3.new(unitRoadX, unitPos.Y, unitRoadZ),
		Vector3.new(unitRoadX, unitPos.Y, targetRoadZ),
		Vector3.new(targetRoadX, unitPos.Y, unitRoadZ),
		Vector3.new(unitRoadX, unitPos.Y, seekTarget.Z),
		Vector3.new(seekTarget.X, unitPos.Y, unitRoadZ),
		Vector3.new(0, unitPos.Y, unitRoadZ),
	}

	for _, rx in ipairs(nsRoadCoords) do
		if math.abs(rx - unitPos.X) <= 220 then
			table.insert(waypoints, Vector3.new(rx, unitPos.Y, unitRoadZ))
			table.insert(waypoints, Vector3.new(rx, unitPos.Y, targetRoadZ))
		end
	end
	for _, rz in ipairs(ewRoadCoords) do
		if math.abs(rz - unitPos.Z) <= 220 then
			table.insert(waypoints, Vector3.new(unitRoadX, unitPos.Y, rz))
			table.insert(waypoints, Vector3.new(targetRoadX, unitPos.Y, rz))
		end
	end

	local bestWP = Vector3.new(unitRoadX, unitPos.Y, unitRoadZ)
	local bestScore = math.huge

	for _, wp in ipairs(waypoints) do
		local flatToWP = Vector3.new(wp.X - unitPos.X, 0, wp.Z - unitPos.Z)
		local distToWP = flatToWP.Magnitude
		if distToWP >= 10 then
			local wpOrigin = Vector3.new(wp.X, BUMPER_RAY_Y, wp.Z)
			local hitToWP = Workspace:Raycast(origin, wpOrigin - origin, obstacleRayParams)
			if not hitToWP then
				local distWPToGoal = Vector3.new(seekTarget.X - wp.X, 0, seekTarget.Z - wp.Z).Magnitude
				local hitWPToGoal = Workspace:Raycast(wpOrigin, targetRayPos - wpOrigin, obstacleRayParams)
				local losBonus = if not hitWPToGoal then -45 else 0
				local score = distWPToGoal + distToWP * 0.55 + losBonus
				if score < bestScore then
					bestScore = score
					bestWP = wp
				end
			end
		end
	end

	return bestWP
end

--------------------------------------------------------------------------------
-- Model Builders: High-Detail Police Cruisers, SUV Interceptors, SWAT Trucks,
-- Roadblocks, Spike Strips & Star-5 Police Helicopter with Spotlight!
--------------------------------------------------------------------------------
local unitSerial = 0

local function addCopSubPart(
	model: Model,
	chassisCF: CFrame,
	offsets: { CopPartOffset },
	className: string,
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	relCF: CFrame,
	transparency: number?
): BasePart
	local part = Instance.new(className) :: BasePart
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = material
	part.Transparency = transparency or 0
	part.Anchored = true
	part.CanCollide = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CFrame = chassisCF * relCF
	part.Parent = model
	table.insert(offsets, {
		Part = part,
		Offset = relCF,
	})
	return part
end

local function attachDoorMarking(doorPart: BasePart, face: Enum.NormalId, labelText: string, textColor: Color3)
	local sg = Instance.new("SurfaceGui")
	sg.Name = "PoliceDoorMarking"
	sg.Face = face
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 36
	sg.LightInfluence = 0.25
	sg.Parent = doorPart

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.Text = labelText
	lbl.TextColor3 = textColor
	lbl.TextScaled = true
	lbl.Font = Enum.Font.GothamBlack
	lbl.Parent = sg
end

local function weldCopAccessory(chassis: BasePart, part: BasePart, relCF: CFrame)
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CFrame = chassis.CFrame * relCF
	local w = Instance.new("Weld")
	w.Name = part.Name .. "_Weld"
	w.Part0 = chassis
	w.Part1 = part
	w.C0 = relCF
	w.Parent = part
end

local function tryBuildContouredCatalogPoliceVehicle(
	kind: PoliceUnitKind,
	spawnPos: Vector3,
	heading: number,
	slotIndex: number
): ActiveCopUnit?
	if not VehicleCatalog or type(VehicleCatalog.BuildVehicle) ~= "function" then
		return nil
	end

	local arch = UNIT_ARCHETYPES[kind]
	local isCruiser = (kind == "Cruiser")
	local isSUV = (kind == "InterceptorSUV")
	local catalogArchetype = if isCruiser then "Sedan" elseif isSUV then "SUV" else "Van"

	local buildOpts = {
		IsTraffic = true,
		PrimaryColor = if isCruiser
			then Color3.fromRGB(240, 244, 252)
			elseif isSUV then Color3.fromRGB(22, 26, 36)
			else Color3.fromRGB(26, 34, 50),
		SecondaryColor = if isCruiser
			then Color3.fromRGB(20, 26, 40)
			elseif isSUV then Color3.fromRGB(236, 240, 248)
			else Color3.fromRGB(16, 20, 28),
		AccentColor = if isCruiser
			then Color3.fromRGB(36, 108, 235)
			elseif isSUV then Color3.fromRGB(48, 132, 248)
			else Color3.fromRGB(185, 198, 220),
		Finish = if kind == "SWATEnforcer" then "MatteArmor" elseif isSUV then "Metallic" else "Gloss",
		RimIndex = if kind == "SWATEnforcer" then 6 else 2,
		PlowLevel = if kind == "SWATEnforcer" then 3 else 2,
	}

	local okBuild, builtModel = pcall(VehicleCatalog.BuildVehicle, catalogArchetype, buildOpts)
	if not okBuild or typeof(builtModel) ~= "Instance" or not builtModel:IsA("Model") then
		return nil
	end

	local chassis = (builtModel.PrimaryPart or builtModel:FindFirstChild("Chassis")) :: BasePart?
	if not chassis then
		builtModel:Destroy()
		return nil
	end

	-- Strip player seating & tags so autonomous Police Cruisers are never confused with player/traffic cars
	CollectionService:RemoveTag(builtModel, "Vehicle")
	CollectionService:RemoveTag(builtModel, "TrafficVehicle")
	builtModel:SetAttribute("IsTraffic", false)
	builtModel:SetAttribute("IsPoliceUnit", true)
	builtModel:SetAttribute("PoliceUnitKind", kind)
	builtModel:SetAttribute("MaxHP", arch.MaxHP)
	builtModel:SetAttribute("HP", arch.MaxHP)
	builtModel.Name = string.format("Police_%s_%d", kind, unitSerial)

	for _, desc in ipairs(builtModel:GetDescendants()) do
		if desc:IsA("VehicleSeat") or desc:IsA("Seat") or desc:IsA("ProximityPrompt") then
			desc:Destroy()
		elseif desc:IsA("BasePart") and desc ~= chassis then
			desc.Anchored = false
			desc.CanCollide = false
			desc.Massless = true
		end
	end

	chassis.Anchored = true
	chassis.CanCollide = true
	chassis.Transparency = 1

	-- Compute exact tire-bottom clearance & wheelbase directly from the contoured 3D wheels!
	local wheelRadius = 1.5
	local halfWheelbase = chassis.Size.Z * 0.33
	local wheelClearance = tonumber(builtModel:GetAttribute("RideClearance")) or (chassis.Size.Y * 0.5 + 0.45)
	local wheelWelds: { CopWheelWeldEntry } = {}

	for _, wName in ipairs({ "WheelFL", "WheelFR", "WheelRL", "WheelRR", "WheelML", "WheelMR" }) do
		local wPart = builtModel:FindFirstChild(wName)
		if wPart and wPart:IsA("BasePart") then
			local wWeld = wPart:FindFirstChildOfClass("Weld")
			if wWeld and wWeld.Part0 == chassis then
				table.insert(wheelWelds, {
					Weld = wWeld,
					BaseC0 = wWeld.C0,
				})
				if wName == "WheelFL" then
					wheelRadius = math.max(0.9, wPart.Size.Y * 0.5)
					halfWheelbase = math.max(2.5, math.abs(wWeld.C0.Z))
					-- Exact vertical distance from Chassis center down to tire bottom!
					wheelClearance = math.max(1.1, -wWeld.C0.Y + wheelRadius)
				end
			end
		end
	end

	-- Weld iconic Patrol Side Door Shields + Flashing Red/Blue Roof Lightbar directly to Chassis!
	local cSize = chassis.Size
	local roofTopY = tonumber(builtModel:GetAttribute("RoofTopY")) or (cSize.Y * 0.5 + 1.45)
	local cabFrontZ = tonumber(builtModel:GetAttribute("CabinFrontZ")) or (-cSize.Z * 0.16)
	local cabRearZ = tonumber(builtModel:GetAttribute("CabinRearZ")) or (cSize.Z * 0.16)
	local cabCenterZ = 0.5 * (cabFrontZ + cabRearZ)
	local cabW = cSize.X * 0.80

	-- Swap sculpted body mesh to dedicated CarBody_PoliceCruiser 3D MeshPart when available!
	local hasDedicatedPoliceMesh = false
	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local policeMeshSrc = if meshTemplates and isCruiser then meshTemplates:FindFirstChild("CarBody_PoliceCruiser") else nil
	if policeMeshSrc and policeMeshSrc:IsA("MeshPart") then
		local existingBodyMesh = builtModel:FindFirstChild("WODSculptedBodyMesh")
		local targetSize = if existingBodyMesh and existingBodyMesh:IsA("BasePart")
			then existingBodyMesh.Size
			else Vector3.new(cSize.X * 1.05, wheelClearance + cSize.Y * 0.95, cSize.Z * 1.04)
		if existingBodyMesh then
			existingBodyMesh:Destroy()
		end
		local copMesh = policeMeshSrc:Clone()
		copMesh.Name = "WODSculptedBodyMesh"
		copMesh.Size = targetSize
		copMesh.Anchored = false
		copMesh.CanCollide = false
		copMesh.Massless = true
		copMesh.Parent = builtModel
		weldCopAccessory(chassis, copMesh, CFrame.new(0, -wheelClearance + targetSize.Y * 0.5 + 0.04, 0))
		hasDedicatedPoliceMesh = true
	end

	local sidePanel = Instance.new("Part")
	sidePanel.Name = "PatrolLiveryBadge"
	sidePanel.Size = Vector3.new(cSize.X * 0.99, cSize.Y * 0.34, math.max(3.6, (cabRearZ - cabFrontZ) * 0.88))
	sidePanel.Color = if isCruiser then Color3.fromRGB(24, 32, 52) elseif isSUV then Color3.fromRGB(238, 242, 250) else Color3.fromRGB(22, 28, 42)
	sidePanel.Material = Enum.Material.SmoothPlastic
	sidePanel.Transparency = if hasDedicatedPoliceMesh or builtModel:FindFirstChild("WODSculptedBodyMesh") ~= nil then 1 else 0
	sidePanel.Parent = builtModel
	weldCopAccessory(chassis, sidePanel, CFrame.new(0, 0.05, cabCenterZ))

	if sidePanel.Transparency < 1 then
		local badgeText = if kind == "SWATEnforcer" then "TACTICAL" else "PATROL"
		local badgeTextColor = if isSUV then Color3.fromRGB(18, 24, 36) else Color3.fromRGB(240, 245, 255)
		attachDoorMarking(sidePanel, Enum.NormalId.Left, badgeText, badgeTextColor)
		attachDoorMarking(sidePanel, Enum.NormalId.Right, badgeText, badgeTextColor)
	end

	local barY = roofTopY + 0.24
	local barZ = cabCenterZ - 0.35

	local bridge = Instance.new("Part")
	bridge.Name = "LightbarBridge"
	bridge.Size = Vector3.new(cabW * 0.88, 0.15, 0.92)
	bridge.Color = Color3.fromRGB(24, 28, 36)
	bridge.Material = Enum.Material.Metal
	bridge.Transparency = if hasDedicatedPoliceMesh then 1 else 0
	bridge.Parent = builtModel
	weldCopAccessory(chassis, bridge, CFrame.new(0, barY - 0.16, barZ))

	local speaker = Instance.new("Part")
	speaker.Name = "SirenSpeakerBox"
	speaker.Size = Vector3.new(cabW * 0.18, 0.38, 0.94)
	speaker.Color = Color3.fromRGB(20, 24, 30)
	speaker.Material = Enum.Material.Metal
	speaker.Transparency = if hasDedicatedPoliceMesh then 1 else 0
	speaker.Parent = builtModel
	weldCopAccessory(chassis, speaker, CFrame.new(0, barY, barZ))

	local redSiren = Instance.new("Part")
	redSiren.Name = "SirenRed"
	redSiren.Size = Vector3.new(cabW * 0.34, 0.36, 0.86)
	redSiren.Color = Color3.fromRGB(255, 38, 38)
	redSiren.Material = Enum.Material.Neon
	redSiren.Parent = builtModel
	weldCopAccessory(chassis, redSiren, CFrame.new(-cabW * 0.27, barY, barZ))

	local redLight = Instance.new("PointLight")
	redLight.Color = Color3.fromRGB(255, 42, 42)
	redLight.Range = 28
	redLight.Brightness = 3.6
	redLight.Shadows = false
	redLight.Parent = redSiren

	local blueSiren = Instance.new("Part")
	blueSiren.Name = "SirenBlue"
	blueSiren.Size = Vector3.new(cabW * 0.34, 0.36, 0.86)
	blueSiren.Color = Color3.fromRGB(38, 115, 255)
	blueSiren.Material = Enum.Material.Neon
	blueSiren.Parent = builtModel
	weldCopAccessory(chassis, blueSiren, CFrame.new(cabW * 0.27, barY, barZ))

	local blueLight = Instance.new("PointLight")
	blueLight.Color = Color3.fromRGB(42, 125, 255)
	blueLight.Range = 28
	blueLight.Brightness = 0.5
	blueLight.Shadows = false
	blueLight.Parent = blueSiren

	local groundPoseCF = samplePoliceGroundPose(spawnPos.X, spawnPos.Z, heading, halfWheelbase, wheelClearance)
	chassis.CFrame = groundPoseCF

	CollectionService:AddTag(builtModel, "PoliceUnit")
	builtModel.Parent = policeWorldFolder

	return {
		Id = builtModel.Name,
		Kind = kind,
		Archetype = arch,
		Model = builtModel,
		Chassis = chassis,
		RedSiren = redSiren,
		BlueSiren = blueSiren,
		RedLight = redLight,
		BlueLight = blueLight,
		PartOffsets = {},
		Wheels = {},
		WheelWelds = wheelWelds,
		WheelRadius = wheelRadius,
		WheelClearance = wheelClearance,
		HalfWheelbase = halfWheelbase,
		VehicleLength = cSize.Z,
		WheelSpin = 0,
		Heading = heading,
		HP = arch.MaxHP,
		StunTimer = 0,
		RamPhase = math.random() * math.pi * 2,
		SlotIndex = slotIndex,
	}
end

local function buildPoliceVehicle(kind: PoliceUnitKind, spawnPos: Vector3, heading: number, slotIndex: number): ActiveCopUnit
	unitSerial += 1
	local catalogUnit = tryBuildContouredCatalogPoliceVehicle(kind, spawnPos, heading, slotIndex)
	if catalogUnit then
		return catalogUnit
	end

	local arch = UNIT_ARCHETYPES[kind]
	local w = arch.BodySize.X
	local h = arch.BodySize.Y
	local len = arch.BodySize.Z

	local model = Instance.new("Model")
	model.Name = string.format("Police_%s_%d", kind, unitSerial)
	model:SetAttribute("IsPoliceUnit", true)
	model:SetAttribute("PoliceUnitKind", kind)
	model:SetAttribute("MaxHP", arch.MaxHP)
	model:SetAttribute("HP", arch.MaxHP)

	local chassisCF = CFrame.new(spawnPos) * CFrame.Angles(0, heading, 0)
	local partOffsets: { CopPartOffset } = {}
	local wheels: { CopWheelEntry } = {}

	-- Livery per Police Unit Archetype
	local isCruiser = kind == "Cruiser"
	local isSUV = kind == "InterceptorSUV"
	local isSWAT = kind == "SWATEnforcer"
	local bodyColor = if isCruiser then Color3.fromRGB(242, 245, 250) elseif isSUV then Color3.fromRGB(20, 24, 32) else Color3.fromRGB(28, 36, 52)
	local doorPanelColor = if isCruiser then Color3.fromRGB(242, 245, 250) elseif isSUV then Color3.fromRGB(238, 241, 247) else Color3.fromRGB(24, 32, 48)
	local stripeColor = if isCruiser then Color3.fromRGB(26, 62, 158) elseif isSUV then Color3.fromRGB(238, 241, 247) else Color3.fromRGB(185, 195, 215)
	local roofColor = if isCruiser then Color3.fromRGB(242, 245, 250) elseif isSUV then Color3.fromRGB(20, 24, 32) else Color3.fromRGB(26, 34, 50)
	local trimColor = Color3.fromRGB(22, 24, 30)
	local chromeColor = Color3.fromRGB(205, 212, 224)
	local glassColor = Color3.fromRGB(26, 34, 46)
	local hullMaterial = if isSWAT then Enum.Material.Metal else Enum.Material.SmoothPlastic
	local okRubber, rubberMat = pcall(function()
		return (Enum.Material :: any).Rubber
	end)
	local tireMaterial: Enum.Material = if okRubber and typeof(rubberMat) == "EnumItem" then rubberMat else Enum.Material.SmoothPlastic

	-- 1. Invisible collision chassis (same size / center the pursuit AI drives)
	local chassis = Instance.new("Part")
	chassis.Name = "Chassis"
	chassis.Size = Vector3.new(w, h * 0.50, len)
	chassis.Color = bodyColor
	chassis.Material = hullMaterial
	chassis.Transparency = 1
	chassis.Anchored = true
	chassis.CanCollide = true
	chassis.TopSurface = Enum.SurfaceType.Smooth
	chassis.BottomSurface = Enum.SurfaceType.Smooth
	chassis.CFrame = chassisCF
	chassis.Parent = model
	model.PrimaryPart = chassis

	local function add(className: string, name: string, size: Vector3, color: Color3, material: Enum.Material, relCF: CFrame, transparency: number?, reflectance: number?): BasePart
		local p = addCopSubPart(model, chassisCF, partOffsets, className, name, size, color, material, relCF, transparency)
		p.Reflectance = reflectance or 0
		return p
	end
	local function body(name: string, size: Vector3, relCF: CFrame, color: Color3?): BasePart
		return add("Part", name, size, color or bodyColor, hullMaterial, relCF, 0, 0.2)
	end
	local function glass(name: string, size: Vector3, relCF: CFrame, isWedge: boolean?): BasePart
		return add(if isWedge then "WedgePart" else "Part", name, size, glassColor, Enum.Material.Glass, relCF, 0.35, 0.3)
	end
	local function dark(name: string, size: Vector3, relCF: CFrame, material: Enum.Material?): BasePart
		return add("Part", name, size, trimColor, material or Enum.Material.Metal, relCF, 0, 0.05)
	end
	local function chrome(name: string, size: Vector3, relCF: CFrame): BasePart
		return add("Part", name, size, chromeColor, Enum.Material.Metal, relCF, 0, 0.6)
	end

	-- 2. Body lines (chassis spans Y -h*0.25 .. +h*0.25)
	local lowerBottom = -h * 0.25 + 0.1
	local lowerTop = h * 0.25
	local bandH = h * 0.2
	local bandY = lowerTop + bandH * 0.5
	local sillTopY = lowerTop + bandH
	local glassH = if isCruiser then h * 0.36 elseif isSUV then h * 0.36 else h * 0.34
	local glassY = sillTopY + glassH * 0.5
	local roofY = sillTopY + glassH
	local cabW = w * (if isSWAT then 0.92 else 0.86)
	local cabLen = if isCruiser then len * 0.34 elseif isSUV then len * 0.52 else len * 0.58
	local cabZ = if isCruiser then 0.3 elseif isSUV then len * 0.1 else len * 0.12
	local cabFront = cabZ - cabLen * 0.5
	local cabRear = cabZ + cabLen * 0.5
	local wsLen = if isCruiser then glassH / math.tan(math.rad(34)) elseif isSUV then glassH / math.tan(math.rad(46)) else glassH / math.tan(math.rad(58))
	local rwLen = if isCruiser then glassH / math.tan(math.rad(36)) else glassH * 0.3
	local bodyFront = -len * 0.5 * 0.985
	local bodyRear = len * 0.5 * 0.985

	-- 3. Lower body, door panels (with POLICE / SWAT markings), stripe, rockers
	body("BodyLower", Vector3.new(w * 0.98, lowerTop - lowerBottom, len * 0.97), CFrame.new(0, (lowerTop + lowerBottom) * 0.5, 0))
	local doorLen = if isSWAT then len * 0.6 else len * 0.44
	local doorPanel = add("Part", "PursuitDoorPanels", Vector3.new(w * 1.0, (lowerTop - lowerBottom) * 0.8 + bandH, doorLen), doorPanelColor, hullMaterial, CFrame.new(0, (lowerTop + lowerBottom) * 0.5 + bandH * 0.5, cabZ + 0.1), 0, 0.2)
	local doorLabelText = if isSWAT then "SWAT" else "POLICE"
	local doorTextColor = if isCruiser then Color3.fromRGB(16, 28, 78) elseif isSUV then Color3.fromRGB(16, 20, 28) else Color3.fromRGB(235, 240, 252)
	attachDoorMarking(doorPanel, Enum.NormalId.Left, doorLabelText, doorTextColor)
	attachDoorMarking(doorPanel, Enum.NormalId.Right, doorLabelText, doorTextColor)
	add("Part", "TacticalSideStripe", Vector3.new(w * 1.03, h * 0.07, len * 0.9), stripeColor, Enum.Material.SmoothPlastic, CFrame.new(0, lowerTop - h * 0.06, 0), 0, 0.15)
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		dark("RockerPanel" .. tag, Vector3.new(0.22, 0.35, len * 0.5), CFrame.new(sx * (w * 0.49 + 0.03), lowerBottom + 0.15, 0.2), Enum.Material.SmoothPlastic)
		dark("DoorSeam" .. tag .. "_1", Vector3.new(0.07, (lowerTop - lowerBottom) * 0.75 + bandH, 0.07), CFrame.new(sx * (w * 0.505), (lowerTop + lowerBottom) * 0.5 + bandH * 0.5 + 0.1, cabFront - 0.1), Enum.Material.SmoothPlastic)
		dark("DoorSeam" .. tag .. "_2", Vector3.new(0.07, (lowerTop - lowerBottom) * 0.75 + bandH, 0.07), CFrame.new(sx * (w * 0.505), (lowerTop + lowerBottom) * 0.5 + bandH * 0.5 + 0.1, cabZ + 0.2), Enum.Material.SmoothPlastic)
		chrome("DoorHandle" .. tag, Vector3.new(0.08, 0.1, 0.5), CFrame.new(sx * (w * 0.505), sillTopY - bandH * 0.4, cabZ + 1.1))
		for _, wz in ipairs({ -len * 0.33, len * 0.33 }) do
			dark("ArchLip" .. tag, Vector3.new(0.32, 0.14, (if isSWAT then 4.2 elseif isSUV then 3.6 else 3.2)), CFrame.new(sx * (w * 0.49 + 0.08), lowerBottom + (if isSWAT then 1.9 elseif isSUV then 1.6 else 1.4), wz), Enum.Material.SmoothPlastic)
		end
	end

	-- 4. Hood (wedge nose + deck), sill under the glass, trunk / cargo deck
	local hoodTotal = (cabFront - wsLen) - bodyFront
	local noseLen = math.clamp(hoodTotal * 0.5, 0.6, 3.0)
	body("Hood", Vector3.new(w * 0.94, bandH, math.max(0.4, hoodTotal - noseLen)), CFrame.new(0, bandY, bodyFront + noseLen + (hoodTotal - noseLen) * 0.5))
	if isSWAT then
		body("HoodNose", Vector3.new(w * 0.94, bandH, noseLen), CFrame.new(0, bandY, bodyFront + noseLen * 0.5))
	else
		add("WedgePart", "SlopedHood", Vector3.new(w * 0.94, bandH, noseLen), bodyColor, hullMaterial, CFrame.new(0, bandY, bodyFront + noseLen * 0.5), 0, 0.2)
	end
	body("CabinSill", Vector3.new(w * 0.94, bandH, cabLen + wsLen + rwLen), CFrame.new(0, bandY, cabZ + (rwLen - wsLen) * 0.5))
	local trunkLen = bodyRear - (cabRear + rwLen)
	if trunkLen > 0.2 then
		body("TrunkDeck", Vector3.new(w * 0.94, bandH, trunkLen), CFrame.new(0, bandY, cabRear + rwLen + trunkLen * 0.5))
	end

	-- 5. Greenhouse: tinted cabin, raked windshield, rear glass, pillars, painted roof
	glass("Cabin", Vector3.new(cabW, glassH, cabLen - 0.1), CFrame.new(0, glassY, cabZ))
	glass("FrontWindshield", Vector3.new(cabW * 0.98, glassH, wsLen), CFrame.new(0, glassY, cabFront - wsLen * 0.5), true)
	glass("RearWindow", Vector3.new(cabW * 0.96, glassH, rwLen), CFrame.new(0, glassY, cabRear + rwLen * 0.5) * CFrame.Angles(0, math.rad(180), 0), true)
	body("PaintedRoof", Vector3.new(cabW + 0.1, 0.22, cabLen + 0.16), CFrame.new(0, roofY - 0.11, cabZ), roofColor)
	local wsPillar = math.sqrt(glassH * glassH + wsLen * wsLen)
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		dark("APillar" .. tag, Vector3.new(0.15, wsPillar, 0.18), CFrame.new(sx * (cabW * 0.5 - 0.04), glassY, cabFront - wsLen * 0.5) * CFrame.Angles(math.atan2(wsLen, glassH), 0, 0), Enum.Material.SmoothPlastic)
		dark("BPillar" .. tag, Vector3.new(0.13, glassH, 0.16), CFrame.new(sx * (cabW * 0.5), glassY, cabZ + 0.15), Enum.Material.SmoothPlastic)
		dark("CPillar" .. tag, Vector3.new(0.15, glassH, 0.18), CFrame.new(sx * (cabW * 0.5), glassY, cabRear - 0.05), Enum.Material.SmoothPlastic)
		body("SideMirror" .. tag, Vector3.new(0.3, 0.34, 0.5), CFrame.new(sx * (w * 0.47 + 0.42), sillTopY + glassH * 0.3, cabFront - 0.15))
		dark("SideMirrorArm" .. tag, Vector3.new(0.4, 0.1, 0.14), CFrame.new(sx * (w * 0.47 + 0.18), sillTopY + glassH * 0.3, cabFront - 0.15))
	end
	-- A-pillar pursuit spotlight (driver side) + rear antenna
	dark("PillarSpotlightArm", Vector3.new(0.12, 0.12, 0.5), CFrame.new(-cabW * 0.5 - 0.3, sillTopY + glassH * 0.55, cabFront - wsLen * 0.3))
	add("Part", "PillarSpotlight", Vector3.new(0.45, 0.45, 0.4), Color3.fromRGB(240, 248, 255), Enum.Material.Neon, CFrame.new(-cabW * 0.5 - 0.3, sillTopY + glassH * 0.55, cabFront - wsLen * 0.3 - 0.3))
	dark("RoofAntenna", Vector3.new(0.05, 0.9, 0.05), CFrame.new(cabW * 0.3, roofY + 0.4, cabRear - 0.4) * CFrame.Angles(math.rad(-15), 0, 0), Enum.Material.SmoothPlastic)

	-- 6. Dashboard / interior silhouette (visible through tint)
	dark("Dashboard", Vector3.new(cabW * 0.9, bandH * 0.5, 0.6), CFrame.new(0, sillTopY - bandH * 0.25, cabFront + 0.35), Enum.Material.SmoothPlastic)
	dark("OfficerSilhouette", Vector3.new(1.3, glassH * 0.85, 0.6), CFrame.new(-w * 0.18, glassY - glassH * 0.05, cabZ + 0.2), Enum.Material.SmoothPlastic)
	dark("OfficerHelmet", Vector3.new(0.9, 0.9, 0.9), CFrame.new(-w * 0.18, glassY + glassH * 0.32, cabZ + 0.2), Enum.Material.SmoothPlastic)

	-- 7. Push bumper / PIT bullbar, grille, headlights (with SpotLights), front strobes
	local bumperZ = bodyFront - 0.25
	body("FrontBumper", Vector3.new(w * 1.02, h * 0.12, 0.55), CFrame.new(0, lowerBottom + h * 0.08, bumperZ))
	dark("FrontValance", Vector3.new(w * 0.96, h * 0.06, 0.5), CFrame.new(0, lowerBottom + 0.05, bumperZ), Enum.Material.SmoothPlastic)
	dark("PushBumper", Vector3.new(w * 0.76, h * 0.14, 0.4), CFrame.new(0, lowerBottom + h * 0.1, bumperZ - 0.5))
	dark("BullbarCrossTube", Vector3.new(w * 0.62, 0.22, 0.3), CFrame.new(0, lowerTop + bandH * 0.3, bumperZ - 0.55))
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		dark("RamGuard" .. tag, Vector3.new(0.3, lowerTop + bandH * 0.3 - lowerBottom, 0.4), CFrame.new(sx * (w * 0.22), (lowerTop + bandH * 0.3 + lowerBottom) * 0.5, bumperZ - 0.55))
		dark("HeadlightHousing" .. tag, Vector3.new(w * 0.24, h * 0.1, 0.14), CFrame.new(sx * (w * 0.34), lowerTop - h * 0.08, bodyFront - 0.08), Enum.Material.SmoothPlastic)
		local headlight = add("Part", "Headlight" .. tag, Vector3.new(w * 0.18, h * 0.07, 0.16), Color3.fromRGB(240, 248, 255), Enum.Material.Neon, CFrame.new(sx * (w * 0.33), lowerTop - h * 0.075, bodyFront - 0.12))
		local spot = Instance.new("SpotLight")
		spot.Name = "HeadlightSpot"
		spot.Face = Enum.NormalId.Front
		spot.Brightness = 2.6
		spot.Range = 54
		spot.Angle = 55
		spot.Color = Color3.fromRGB(245, 250, 255)
		spot.Parent = headlight
		add("Part", "GrilleStrobe" .. tag, Vector3.new(w * 0.08, h * 0.04, 0.14), if sx < 0 then Color3.fromRGB(255, 50, 50) else Color3.fromRGB(50, 120, 255), Enum.Material.Neon, CFrame.new(sx * (w * 0.1), lowerTop - h * 0.04, bodyFront - 0.13))
		add("Part", "Taillight" .. tag, Vector3.new(w * 0.22, h * 0.07, 0.14), Color3.fromRGB(255, 32, 32), Enum.Material.Neon, CFrame.new(sx * (w * 0.33), lowerTop - h * 0.075, bodyRear + 0.1))
		dark("TaillightHousing" .. tag, Vector3.new(w * 0.26, h * 0.1, 0.12), CFrame.new(sx * (w * 0.33), lowerTop - h * 0.08, bodyRear + 0.07), Enum.Material.SmoothPlastic)
	end
	dark("FrontGrille", Vector3.new(w * 0.42, h * 0.1, 0.14), CFrame.new(0, lowerTop - h * 0.1, bodyFront - 0.1), Enum.Material.DiamondPlate)
	chrome("GrilleTrim", Vector3.new(w * 0.46, 0.06, 0.12), CFrame.new(0, lowerTop - h * 0.045, bodyFront - 0.1))

	-- 8. Rear bumper, plate, exhaust
	body("RearBumper", Vector3.new(w * 1.02, h * 0.12, 0.5), CFrame.new(0, lowerBottom + h * 0.08, bodyRear + 0.2))
	dark("RearValance", Vector3.new(w * 0.96, h * 0.06, 0.46), CFrame.new(0, lowerBottom + 0.05, bodyRear + 0.18), Enum.Material.SmoothPlastic)
	local plate = add("Part", "LicensePlate", Vector3.new(1.4, 0.65, 0.1), Color3.fromRGB(240, 240, 245), Enum.Material.SmoothPlastic, CFrame.new(0, lowerBottom + h * 0.17, bodyRear + 0.12))
	attachDoorMarking(plate, Enum.NormalId.Back, string.format("IPD-%d", 1000 + unitSerial), Color3.fromRGB(20, 24, 32))
	chrome("Exhaust", Vector3.new(0.45, 0.3, 0.3), CFrame.new(w * 0.3, lowerBottom + 0.2, bodyRear + 0.3) * CFrame.Angles(0, math.rad(90), 0))
	local exhaust = partOffsets[#partOffsets].Part
	if exhaust:IsA("Part") then
		exhaust.Shape = Enum.PartType.Cylinder
	end

	-- 9. Class extras
	if isSUV then
		for _, sx in ipairs({ -1, 1 }) do
			dark(if sx < 0 then "RoofRailL" else "RoofRailR", Vector3.new(0.16, 0.2, cabLen * 0.8), CFrame.new(sx * (cabW * 0.44), roofY + 0.1, cabZ))
			dark(if sx < 0 then "SideStepL" else "SideStepR", Vector3.new(0.5, 0.14, len * 0.45), CFrame.new(sx * (w * 0.52 + 0.1), lowerBottom - 0.05, 0.2), Enum.Material.DiamondPlate)
		end
		add("Part", "SpareTire", Vector3.new(0.8, 2.2, 2.2), Color3.fromRGB(18, 19, 22), tireMaterial, CFrame.new(w * 0.22, glassY - glassH * 0.2, bodyRear + 0.5) * CFrame.Angles(0, math.rad(90), 0))
		local spare = partOffsets[#partOffsets].Part
		if spare:IsA("Part") then
			spare.Shape = Enum.PartType.Cylinder
		end
	elseif isSWAT then
		for _, sx in ipairs({ -1, 1 }) do
			dark(if sx < 0 then "ArmorSkirtL" else "ArmorSkirtR", Vector3.new(0.35, h * 0.3, len * 0.84), CFrame.new(sx * (w * 0.51), lowerBottom + h * 0.16, 0), Enum.Material.DiamondPlate)
			dark(if sx < 0 then "SideStepL" else "SideStepR", Vector3.new(0.6, 0.16, len * 0.5), CFrame.new(sx * (w * 0.52 + 0.15), lowerBottom - 0.05, 0.2), Enum.Material.DiamondPlate)
			for rivetIdx = -2, 2 do
				chrome("Rivet", Vector3.new(0.12, 0.2, 0.2), CFrame.new(sx * (w * 0.51 + 0.2), lowerBottom + h * 0.16, rivetIdx * len * 0.15))
			end
		end
		dark("RoofTurretHatch", Vector3.new(cabW * 0.4, 0.3, cabLen * 0.25), CFrame.new(0, roofY + 0.15, cabZ + cabLen * 0.15), Enum.Material.DiamondPlate)
		dark("GrilleGuard", Vector3.new(w * 0.9, bandH + h * 0.2, 0.2), CFrame.new(0, lowerTop, bumperZ - 0.75), Enum.Material.DiamondPlate)
		dark("RoofRackFrame", Vector3.new(cabW * 0.95, 0.14, cabLen * 0.8), CFrame.new(0, roofY + 0.07, cabZ + cabLen * 0.2))
		for _, fx in ipairs({ -0.3, 0, 0.3 }) do
			add("Part", "RoofFloodlight", Vector3.new(0.5, 0.35, 0.3), Color3.fromRGB(255, 240, 210), Enum.Material.Neon, CFrame.new(cabW * fx, roofY + 0.3, cabFront + 0.4))
		end
	end

	-- 10. Wheels (WheelFL, WheelFR, WheelRL, WheelRR) with alloy rims & spokes that spin
	local wheelRadius = if isCruiser then 1.35 elseif isSUV then 1.55 else 1.85
	local wheelDiameter = wheelRadius * 2.0
	local wheelWidth = if isSWAT then 1.45 else 1.15
	local chassisCenterY = h * 0.5 + 0.5
	local wheelLocalY = -chassisCenterY + wheelRadius
	local wheelTrackX = w * 0.5 + wheelWidth * 0.28
	local wheelBaseZ = len * 0.33

	local wheelSpecs = {
		{ Name = "WheelFL", X = -wheelTrackX, Z = -wheelBaseZ },
		{ Name = "WheelFR", X = wheelTrackX, Z = -wheelBaseZ },
		{ Name = "WheelRL", X = -wheelTrackX, Z = wheelBaseZ },
		{ Name = "WheelRR", X = wheelTrackX, Z = wheelBaseZ },
	}

	for _, ws in ipairs(wheelSpecs) do
		local baseOffset = CFrame.new(ws.X, wheelLocalY, ws.Z)

		local tire = Instance.new("Part")
		tire.Name = ws.Name
		tire.Shape = Enum.PartType.Cylinder
		tire.Size = Vector3.new(wheelWidth, wheelDiameter, wheelDiameter)
		tire.Color = Color3.fromRGB(18, 19, 22)
		tire.Material = tireMaterial
		tire.Anchored = true
		tire.CanCollide = false
		tire.TopSurface = Enum.SurfaceType.Smooth
		tire.BottomSurface = Enum.SurfaceType.Smooth
		tire.CFrame = chassisCF * baseOffset
		tire.Parent = model

		local rim = Instance.new("Part")
		rim.Name = ws.Name .. "_Rim"
		rim.Shape = Enum.PartType.Cylinder
		rim.Size = Vector3.new(wheelWidth + 0.12, wheelDiameter * 0.56, wheelDiameter * 0.56)
		rim.Color = Color3.fromRGB(190, 198, 212)
		rim.Material = Enum.Material.Metal
		rim.Reflectance = 0.35
		rim.Anchored = true
		rim.CanCollide = false
		rim.TopSurface = Enum.SurfaceType.Smooth
		rim.BottomSurface = Enum.SurfaceType.Smooth
		rim.CFrame = tire.CFrame
		rim.Parent = model

		local spoke = Instance.new("Part")
		spoke.Name = ws.Name .. "_Spoke"
		spoke.Size = Vector3.new(wheelWidth + 0.18, wheelDiameter * 0.48, 0.22)
		spoke.Color = Color3.fromRGB(95, 102, 118)
		spoke.Material = Enum.Material.Metal
		spoke.Anchored = true
		spoke.CanCollide = false
		spoke.CFrame = tire.CFrame
		spoke.Parent = model

		table.insert(wheels, {
			Tire = tire,
			Rim = rim,
			Spoke = spoke,
			BaseOffset = baseOffset,
		})
	end

	-- 11. Roof Lightbar: bridge, speaker, red/blue strobe lenses (alternated by the pursuit loop)
	local barY = roofY + 0.3
	local barZ = cabZ - cabLen * 0.1

	dark("LightbarBridge", Vector3.new(cabW * 0.9, 0.16, 0.95), CFrame.new(0, barY - 0.2, barZ))
	for _, sx in ipairs({ -1, 1 }) do
		dark(if sx < 0 then "LightbarFootL" else "LightbarFootR", Vector3.new(0.2, 0.2, 0.3), CFrame.new(sx * (cabW * 0.35), roofY + 0.05, barZ))
	end
	dark("SirenSpeakerBox", Vector3.new(cabW * 0.18, 0.42, 0.96), CFrame.new(0, barY, barZ))

	local redOffset = CFrame.new(-cabW * 0.27, barY, barZ)
	local redSiren = add("Part", "SirenRed", Vector3.new(cabW * 0.34, 0.4, 0.88), Color3.fromRGB(255, 35, 35), Enum.Material.Neon, redOffset) :: Part

	local redLight = Instance.new("PointLight")
	redLight.Color = Color3.fromRGB(255, 40, 40)
	redLight.Range = 28
	redLight.Brightness = 3.5
	redLight.Parent = redSiren

	local blueOffset = CFrame.new(cabW * 0.27, barY, barZ)
	local blueSiren = add("Part", "SirenBlue", Vector3.new(cabW * 0.34, 0.4, 0.88), Color3.fromRGB(35, 110, 255), Enum.Material.Neon, blueOffset) :: Part

	local blueLight = Instance.new("PointLight")
	blueLight.Color = Color3.fromRGB(40, 120, 255)
	blueLight.Range = 28
	blueLight.Brightness = 0.5
	blueLight.Parent = blueSiren

	local fallbackClearance = chassisCenterY
	local fallbackHalfWB = wheelBaseZ
	local groundPoseCF = samplePoliceGroundPose(spawnPos.X, spawnPos.Z, heading, fallbackHalfWB, fallbackClearance)
	chassis.CFrame = groundPoseCF

	CollectionService:AddTag(model, "PoliceUnit")
	model.Parent = policeWorldFolder

	return {
		Id = model.Name,
		Kind = kind,
		Archetype = arch,
		Model = model,
		Chassis = chassis,
		RedSiren = redSiren,
		BlueSiren = blueSiren,
		RedLight = redLight,
		BlueLight = blueLight,
		PartOffsets = partOffsets,
		Wheels = wheels,
		WheelWelds = {},
		WheelRadius = wheelRadius,
		WheelClearance = fallbackClearance,
		HalfWheelbase = fallbackHalfWB,
		VehicleLength = len,
		WheelSpin = 0,
		Heading = heading,
		HP = arch.MaxHP,
		StunTimer = 0,
		RamPhase = math.random() * math.pi * 2,
		SlotIndex = slotIndex,
	}
end

local function updateCopModelTransform(unit: ActiveCopUnit, pos: Vector3, heading: number, distanceTraveled: number?)
	local cf = samplePoliceGroundPose(pos.X, pos.Z, heading, unit.HalfWheelbase, unit.WheelClearance)
	unit.Chassis.CFrame = cf

	for _, entry in ipairs(unit.PartOffsets) do
		if entry.Part and entry.Part.Parent then
			entry.Part.CFrame = cf * entry.Offset
		end
	end

	local stepDist = distanceTraveled or 0
	if stepDist ~= 0 and unit.WheelRadius > 0.1 then
		unit.WheelSpin = (unit.WheelSpin - stepDist / unit.WheelRadius) % (math.pi * 2)
	end
	local spinCF = CFrame.Angles(unit.WheelSpin, 0, 0)

	for _, ww in ipairs(unit.WheelWelds) do
		if ww.Weld and ww.Weld.Parent then
			ww.Weld.C0 = ww.BaseC0 * spinCF
		end
	end

	for _, wEntry in ipairs(unit.Wheels) do
		local wCF = cf * wEntry.BaseOffset * spinCF
		if wEntry.Tire and wEntry.Tire.Parent then
			wEntry.Tire.CFrame = wCF
		end
		if wEntry.Rim and wEntry.Rim.Parent then
			wEntry.Rim.CFrame = wCF
		end
		if wEntry.Spoke and wEntry.Spoke.Parent then
			wEntry.Spoke.CFrame = wCF
		end
	end
end

local function spawnDebrisBurst(position: Vector3, tint: Color3)
	for i = 1, 7 do
		local chunk = Instance.new("Part")
		chunk.Name = "CopDebris"
		chunk.Size = Vector3.new(1.2 + math.random(), 0.8 + math.random(), 1.4 + math.random())
		chunk.Color = if i % 2 == 0 then tint else Color3.fromRGB(45, 50, 60)
		chunk.Material = Enum.Material.Metal
		chunk.Position = position + Vector3.new(math.random(-3, 3), 2 + math.random() * 2, math.random(-3, 3))
		chunk.Anchored = false
		chunk.CanCollide = false
		chunk.AssemblyLinearVelocity = Vector3.new(math.random(-38, 38), math.random(24, 52), math.random(-38, 38))
		chunk.AssemblyAngularVelocity = Vector3.new(math.random(-8, 8), math.random(-8, 8), math.random(-8, 8))
		chunk.Parent = policeWorldFolder
		Debris:AddItem(chunk, 2.2)
	end
end

local function deployRoadblockAhead(playerPos: Vector3, playerForward: Vector3): ActiveRoadblock
	refreshPoliceGroundRayFilter()
	local targetXZ = Vector3.new(playerPos.X, 0, playerPos.Z) + playerForward * 115
	local rbGroundY = sampleRawGroundY(targetXZ.X, targetXZ.Z)
	local centerPos = Vector3.new(targetXZ.X, rbGroundY + 1.9, targetXZ.Z)
	local facingCF = CFrame.lookAt(centerPos, centerPos - playerForward)
	local rightVec = facingCF.RightVector

	local rbModel = Instance.new("Model")
	rbModel.Name = "PoliceRoadblock"
	rbModel:SetAttribute("IsPoliceRoadblock", true)
	rbModel:SetAttribute("IsDestructible", true)
	rbModel:SetAttribute("PropType", "PoliceRoadblock")
	rbModel:SetAttribute("DestructibleType", "PoliceRoadblock")
	rbModel:SetAttribute("RequiredTier", 2)
	rbModel:SetAttribute("CashValue", 250)
	rbModel:SetAttribute("CashReward", 250)
	rbModel:SetAttribute("ChaosPoints", 180)
	rbModel:SetAttribute("BreakThreshold", 5)
	rbModel:SetAttribute("NoRespawn", true)

	local primaryBarrier: Part? = nil
	-- Two angled Interceptor barriers + hazard sawhorses in the gap
	for _, offset in ipairs({ -11, 11 }) do
		local cruiserBarrier = Instance.new("Part")
		cruiserBarrier.Name = "RoadblockInterceptor"
		cruiserBarrier.Size = Vector3.new(6.5, 3.8, 14.0)
		cruiserBarrier.Color = Color3.fromRGB(25, 30, 44)
		cruiserBarrier.Material = Enum.Material.Metal
		cruiserBarrier.Anchored = true
		cruiserBarrier.CanCollide = true
		cruiserBarrier.CFrame = CFrame.new(centerPos + rightVec * offset)
			* CFrame.Angles(0, math.rad(if offset < 0 then 72 else -72), 0)
		cruiserBarrier.Parent = rbModel
		if not primaryBarrier then
			primaryBarrier = cruiserBarrier
		end
	end

	for _, barricadeOffset in ipairs({ -3.5, 3.5 }) do
		local barrier = Instance.new("Part")
		barrier.Name = "PoliceBarricade"
		barrier.Size = Vector3.new(5.5, 3.0, 1.8)
		barrier.Color = Color3.fromRGB(255, 140, 20)
		barrier.Material = Enum.Material.SmoothPlastic
		barrier.Anchored = true
		barrier.CanCollide = true
		barrier.CFrame = facingCF * CFrame.new(barricadeOffset, -0.3, 0)
		barrier.Parent = rbModel
	end

	rbModel.PrimaryPart = primaryBarrier
	rbModel.Parent = policeWorldFolder
	CollectionService:AddTag(rbModel, "Destructible")
	return {
		Model = rbModel,
		SpawnedAt = os.clock(),
	}
end

local function deploySpikeStripAhead(targetPlayer: Player, playerPos: Vector3, playerForward: Vector3): ActiveSpikeStrip
	refreshPoliceGroundRayFilter()
	local stripXZ = Vector3.new(playerPos.X, 0, playerPos.Z) + playerForward * 92
	local stripGroundY = sampleRawGroundY(stripXZ.X, stripXZ.Z)
	local stripPos = Vector3.new(stripXZ.X, stripGroundY + 0.23, stripXZ.Z)
	local stripCF = CFrame.lookAt(stripPos, stripPos + playerForward)

	local stripModel = Instance.new("Model")
	stripModel.Name = "PoliceSpikeStrip"
	stripModel:SetAttribute("IsSpikeStrip", true)

	local basePart = Instance.new("Part")
	basePart.Name = "SpikeStripBar"
	basePart.Size = Vector3.new(22, 0.45, 2.2)
	basePart.Color = Color3.fromRGB(250, 200, 30)
	basePart.Material = Enum.Material.Metal
	basePart.Anchored = true
	basePart.CanCollide = false
	basePart.CFrame = stripCF
	basePart.Parent = stripModel
	stripModel.PrimaryPart = basePart

	local stateRecord: ActiveSpikeStrip = {
		Model = stripModel,
		TriggerPart = basePart,
		Triggered = false,
		SpawnedAt = os.clock(),
	}

	basePart.Touched:Connect(function(hit: BasePart)
		if stateRecord.Triggered then
			return
		end
		local rootPart, vehicleModel = getPlayerVehicleOrRoot(targetPlayer)
		if not rootPart then
			return
		end
		if hit == rootPart or (vehicleModel and hit:IsDescendantOf(vehicleModel)) or (targetPlayer.Character and hit:IsDescendantOf(targetPlayer.Character)) then
			stateRecord.Triggered = true
			targetPlayer:SetAttribute("TiresPopped", true)
			targetPlayer:SetAttribute("SpikeStripSlowUntil", os.clock() + 3.8)
			targetPlayer:SetAttribute("SpikeStripDragMultiplier", 0.52)

			-- Apply clean velocity drag impulse without mutating VehicleSeat.MaxSpeed!
			local vel = rootPart.AssemblyLinearVelocity
			rootPart.AssemblyLinearVelocity = Vector3.new(vel.X * 0.48, vel.Y, vel.Z * 0.48)

			if vehicleModel then
				vehicleModel:SetAttribute("TiresPopped", true)
				vehicleModel:SetAttribute("SpikeStripDragMultiplier", 0.52)
			end
			task.delay(3.8, function()
				if vehicleModel and vehicleModel.Parent then
					vehicleModel:SetAttribute("TiresPopped", false)
					vehicleModel:SetAttribute("SpikeStripDragMultiplier", 1.0)
				end
				if targetPlayer.Parent then
					targetPlayer:SetAttribute("TiresPopped", false)
					targetPlayer:SetAttribute("SpikeStripDragMultiplier", 1.0)
				end
			end)
		end
	end)

	stripModel.Parent = policeWorldFolder
	return stateRecord
end

local function spawnPoliceHelicopter(playerPos: Vector3): ActiveHelicopter
	local heliModel = Instance.new("Model")
	heliModel.Name = "PoliceChopper_Star5"
	heliModel:SetAttribute("IsPoliceHelicopter", true)

	local hull = Instance.new("Part")
	hull.Name = "HeliHull"
	hull.Size = Vector3.new(7.5, 5.2, 18.0)
	hull.Color = Color3.fromRGB(18, 26, 48)
	hull.Material = Enum.Material.Metal
	hull.Anchored = true
	hull.CanCollide = false
	hull.Position = playerPos + Vector3.new(0, 82, 0)
	hull.Parent = heliModel
	heliModel.PrimaryPart = hull

	local rotor = Instance.new("Part")
	rotor.Name = "MainRotor"
	rotor.Size = Vector3.new(26.0, 0.25, 1.8)
	rotor.Color = Color3.fromRGB(220, 225, 235)
	rotor.Material = Enum.Material.Metal
	rotor.Anchored = true
	rotor.CanCollide = false
	rotor.Position = hull.Position + Vector3.new(0, 3.1, 0)
	rotor.Parent = heliModel

	local spotLight = Instance.new("SpotLight")
	spotLight.Name = "ChopperSearchlight"
	spotLight.Face = Enum.NormalId.Bottom
	spotLight.Angle = 45
	spotLight.Brightness = 6.0
	spotLight.Range = 120
	spotLight.Color = Color3.fromRGB(255, 250, 215)
	spotLight.Parent = hull

	local groundSpot = Instance.new("Part")
	groundSpot.Name = "SearchlightPool"
	groundSpot.Shape = Enum.PartType.Cylinder
	groundSpot.Size = Vector3.new(0.3, 28, 28)
	groundSpot.Color = Color3.fromRGB(255, 250, 200)
	groundSpot.Material = Enum.Material.Neon
	groundSpot.Transparency = 0.68
	groundSpot.Anchored = true
	groundSpot.CanCollide = false
	groundSpot.CFrame = CFrame.new(playerPos.X, 0.3, playerPos.Z) * CFrame.Angles(0, 0, math.rad(90))
	groundSpot.Parent = heliModel

	-- Visible Volumetric Spotlight Beam from Helicopter to Ground Pool
	local attachTop = Instance.new("Attachment")
	attachTop.Name = "BeamTop"
	attachTop.Position = Vector3.new(0, -2.4, -3.0)
	attachTop.Parent = hull

	local attachBottom = Instance.new("Attachment")
	attachBottom.Name = "BeamBottom"
	attachBottom.Parent = groundSpot

	local beam = Instance.new("Beam")
	beam.Name = "SpotlightBeam"
	beam.Attachment0 = attachTop
	beam.Attachment1 = attachBottom
	beam.Width0 = 2.2
	beam.Width1 = 22.0
	beam.FaceCamera = true
	beam.LightEmission = 1.0
	beam.Color = ColorSequence.new(Color3.fromRGB(255, 252, 215))
	beam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(1, 0.88),
	})
	beam.Parent = hull

	heliModel.Parent = policeWorldFolder

	return {
		Model = heliModel,
		Hull = hull,
		Rotor = rotor,
		SearchlightBeam = beam,
		SpotLight = spotLight,
		GroundSpot = groundSpot,
		OrbitAngle = 0,
	}
end

--------------------------------------------------------------------------------
-- State Synchronization & Force Spawning
--------------------------------------------------------------------------------
local function syncHeatAttributes(player: Player, state: PlayerHeatState)
	-- Paced 5-Star Heat Calculation:
	--   0..99   Heat = 0 Stars (HEAT WARNING / RADAR ALERT, 0..99% gauge toward Star 1)
	--   100..199 Heat = 1 Star  (1 Patrol Cruiser)
	--   200..299 Heat = 2 Stars (2 Cruisers)
	--   300..399 Heat = 3 Stars (Cruisers + SUV Interceptor + Roadblocks)
	--   400..499 Heat = 4 Stars (SWAT Enforcer + Spike Strips)
	--   500     Heat = 5 Stars (Full Force + Helicopter Spotlight)
	local stars = 0
	if state.TotalHeat >= HEAT_POINTS_PER_STAR then
		stars = math.clamp(math.floor(state.TotalHeat / HEAT_POINTS_PER_STAR), 1, MAX_HEAT_STARS)
	end
	state.HeatStars = stars

	local progressInStar = 0
	if stars == 0 then
		-- 0..99% Radar Warning gauge toward 1 Star
		progressInStar = math.clamp((state.TotalHeat / HEAT_POINTS_PER_STAR) * 100, 0, 99)
	elseif stars >= MAX_HEAT_STARS then
		progressInStar = 100
	else
		local starFloor = stars * HEAT_POINTS_PER_STAR
		progressInStar = math.clamp(((state.TotalHeat - starFloor) / HEAT_POINTS_PER_STAR) * 100, 0, 100)
	end
	state.HeatProgress = math.floor(progressInStar + 0.5)

	local bustedRatio = math.clamp(state.BustedTimer / BUSTED_HOLD_DURATION, 0, 1)
	local isEvading = stars > 0 and not state.InLineOfSight and (os.clock() - state.LastSeenByPoliceAt >= EVADE_COOLDOWN_DELAY)
	local isWarning = stars == 0 and state.TotalHeat > 0

	local heatBountyMult = HEAT_BOUNTY_MULTIPLIERS[stars] or 1.00

	player:SetAttribute("TotalHeat", math.floor(state.TotalHeat + 0.5))
	player:SetAttribute("HeatStars", stars)
	player:SetAttribute("HeatLevel", stars)
	player:SetAttribute("WantedLevel", stars)
	player:SetAttribute("HeatBountyMultiplier", heatBountyMult)
	player:SetAttribute("HeatProgress", state.HeatProgress)
	player:SetAttribute("HeatProgressNormalized", tonumber(string.format("%.3f", state.HeatProgress / 100)))
	player:SetAttribute("HeatWarning", isWarning)
	player:SetAttribute("PoliceDispatchPending", state.PursuitDispatchPending)
	player:SetAttribute("PoliceInSight", state.InLineOfSight)
	player:SetAttribute("PoliceEvading", isEvading)
	player:SetAttribute("BustedProgress", tonumber(string.format("%.3f", bustedRatio)))

	local ls = player:FindFirstChild("leaderstats")
	if ls then
		local heatVal = ls:FindFirstChild("HeatLevel") :: IntValue?
		if heatVal and heatVal.Value ~= stars then
			heatVal.Value = stars
		end
	end
end

local function clearAllPursuitAssets(state: PlayerHeatState)
	for _, unit in ipairs(state.Units) do
		if unit.Model and unit.Model.Parent then
			unit.Model:Destroy()
		end
	end
	table.clear(state.Units)

	for _, rb in ipairs(state.Roadblocks) do
		if rb.Model and rb.Model.Parent then
			rb.Model:Destroy()
		end
	end
	table.clear(state.Roadblocks)

	for _, ss in ipairs(state.SpikeStrips) do
		if ss.Model and ss.Model.Parent then
			ss.Model:Destroy()
		end
	end
	table.clear(state.SpikeStrips)

	if state.Helicopter then
		if state.Helicopter.Model and state.Helicopter.Model.Parent then
			state.Helicopter.Model:Destroy()
		end
		state.Helicopter = nil
	end
end

local function reconcilePoliceForceForStars(player: Player, state: PlayerHeatState)
	local stars = state.HeatStars
	if stars <= 0 then
		clearAllPursuitAssets(state)
		return
	end

	local roster = STAR_ROSTER[stars]
	if not roster then
		return
	end

	local playerPos, _playerFwd = getPlayerMotion(player)

	-- Count currently active units by kind
	local desiredCounts: { [PoliceUnitKind]: number } = {
		Cruiser = 0,
		InterceptorSUV = 0,
		SWATEnforcer = 0,
	}
	for _, kind in ipairs(roster.Units) do
		desiredCounts[kind] = (desiredCounts[kind] or 0) + 1
	end

	local currentCounts: { [PoliceUnitKind]: number } = {
		Cruiser = 0,
		InterceptorSUV = 0,
		SWATEnforcer = 0,
	}
	for _, u in ipairs(state.Units) do
		currentCounts[u.Kind] = (currentCounts[u.Kind] or 0) + 1
	end

	-- Spawn missing units snapped to the nearest clear Road Line (150..190 studs out)
	for _, kind in ipairs({ "Cruiser", "InterceptorSUV", "SWATEnforcer" } :: { PoliceUnitKind }) do
		local needed = (desiredCounts[kind] or 0) - (currentCounts[kind] or 0)
		for _ = 1, needed do
			local angle = math.random() * math.pi * 2
			local dist = math.random(PURSUIT_SPAWN_MIN_DIST, PURSUIT_SPAWN_MAX_DIST)
			local rawSpawnPos = Vector3.new(
				playerPos.X + math.cos(angle) * dist,
				UNIT_ARCHETYPES[kind].BodySize.Y * 0.5 + 0.5,
				playerPos.Z + math.sin(angle) * dist
			)
			local spawnPos, spawnHeading = findRoadSnapSpawn(rawSpawnPos, playerPos, UNIT_ARCHETYPES[kind].BodySize)
			local slotIndex = #state.Units + 1
			local newUnit = buildPoliceVehicle(kind, spawnPos, spawnHeading, slotIndex)
			table.insert(state.Units, newUnit)
		end
	end

	-- Star 5 Helicopter Spotlight from above!
	if roster.EnableHelicopter and not state.Helicopter then
		state.Helicopter = spawnPoliceHelicopter(playerPos)
		PoliceAlertRemote:FireClient(player, {
			HeatStars = 5,
			Headline = "5-STAR MAXIMUM HEAT! POLICE CHOPPER INBOUND!",
			UnitType = "Helicopter",
		})
	elseif not roster.EnableHelicopter and state.Helicopter then
		if state.Helicopter.Model and state.Helicopter.Model.Parent then
			state.Helicopter.Model:Destroy()
		end
		state.Helicopter = nil
	end
end

--------------------------------------------------------------------------------
-- Cop Takedowns & "BUSTED!" Sequence
--------------------------------------------------------------------------------
local function destroyPoliceUnit(player: Player, state: PlayerHeatState, unitIndex: number)
	local unit = state.Units[unitIndex]
	if not unit then
		return
	end

	local crashPos = unit.Chassis.Position
	local kindName = unit.Archetype.DisplayName
	local takedownBonus = unit.Archetype.TakedownCash

	spawnDebrisBurst(crashPos, unit.Archetype.BodyColor)
	if unit.Model and unit.Model.Parent then
		unit.Model:Destroy()
	end
	table.remove(state.Units, unitIndex)

	-- Grant slight heat relief when wrecking a pursuer, while firing COP TAKEDOWN! (Fire ONLY ONCE!)
	state.TotalHeat = math.max(HEAT_POINTS_PER_STAR, state.TotalHeat - 30)
	syncHeatAttributes(player, state)

	PoliceTakedownBindable:Fire(player, kindName, crashPos, takedownBonus)
end

local function findRespawnLocation(player: Player): (CFrame, string)
	-- Check for a Police Station or Garage spawn point in Workspace
	for _, desc in ipairs(Workspace:GetDescendants()) do
		if desc:IsA("BasePart") then
			local lower = string.lower(desc.Name)
			if string.find(lower, "policestation") or string.find(lower, "precinct") then
				return desc.CFrame + Vector3.new(0, 4.5, 0), "Police Station Precinct"
			end
		end
	end

	local lastMechanicCF = player:GetAttribute("LastMechanicRespawnCFrame")
	if typeof(lastMechanicCF) == "CFrame" then
		return lastMechanicCF, "Mechanic Garage"
	end

	local spotsFolder = Workspace:FindFirstChild("GarageSpots")
	if spotsFolder then
		local firstSpot = spotsFolder:FindFirstChildWhichIsA("BasePart")
		if firstSpot then
			return firstSpot.CFrame + Vector3.new(0, 4.5, 0), firstSpot.Name
		end
	end

	local spawnLoc = Workspace:FindFirstChildOfClass("SpawnLocation")
	if spawnLoc then
		return spawnLoc.CFrame + Vector3.new(0, 4.5, 0), "Central Police Station"
	end

	return DEFAULT_POLICE_STATION_CFRAME, "Central Police Station"
end

local function triggerPlayerBusted(player: Player, state: PlayerHeatState)
	if isAlliedCityDefenseMode(player) then
		state.BustedTimer = 0
		player:SetAttribute("IsBusted", false)
		syncHeatAttributes(player, state)
		return
	end

	player:SetAttribute("IsBusted", true)

	local currentCash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
	-- Tiny $100 tow fee (never touches banked savings; getting busted forfeits UnbankedBounty!)
	local confiscated = if currentCash < 200 then 0 else 100
	local forfeitedBounty = math.max(0, math.floor(tonumber(player:GetAttribute("UnbankedBounty")) or 0))

	local respawnCF, locationName = findRespawnLocation(player)

	-- Reset heat and clear all police units
	state.TotalHeat = 0
	state.HeatStars = 0
	state.HeatProgress = 0
	state.BustedTimer = 0
	state.BustPausedUntil = 0
	state.InLineOfSight = false
	state.ReachedFiveStarBanner = false
	state.PursuitDispatchPending = false
	state.PursuitDispatchReadyAt = 0
	clearAllPursuitAssets(state)
	syncHeatAttributes(player, state)

	-- Notify ChaosAndEconomyService ONCE to forfeit UnbankedBounty, apply $100 tow fee & reset combo
	PlayerBustedBindable:Fire(player, confiscated, respawnCF, forfeitedBounty)

	-- Repair & teleport player vehicle or character to Police Station / Garage
	local maxHealth = tonumber(player:GetAttribute("VehicleMaxHealth")) or 100
	player:SetAttribute("VehicleHealth", maxHealth)
	player:SetAttribute("TiresPopped", false)

	local rootPart, vehicleModel = getPlayerVehicleOrRoot(player)
	if vehicleModel and vehicleModel:IsA("Model") then
		vehicleModel:SetAttribute("Health", maxHealth)
		vehicleModel:SetAttribute("Damage", 0)
		vehicleModel:PivotTo(respawnCF)
		if rootPart then
			rootPart.AssemblyLinearVelocity = Vector3.zero
			rootPart.AssemblyAngularVelocity = Vector3.zero
		end
	elseif rootPart then
		rootPart.CFrame = respawnCF
		rootPart.AssemblyLinearVelocity = Vector3.zero
	end

	VehicleRepairedBindable:Fire(player, locationName, 0)

	local bustPayload = {
		Banner = "BUSTED!",
		ConfiscatedCash = confiscated,
		ForfeitedBounty = forfeitedBounty,
		RespawnLocation = locationName,
	}
	PlayerBustedRemote:FireClient(player, bustPayload)
	RootPlayerBustedRemote:FireClient(player, bustPayload)

	task.delay(2.0, function()
		if player.Parent then
			player:SetAttribute("IsBusted", false)
		end
	end)
end

--------------------------------------------------------------------------------
-- Heat Escalation, Mission 1-2 Protection, Boss Heist Alarm & Green Safe Bay Escape
--------------------------------------------------------------------------------
local function getPlayerMissionNumber(player: Player): number
	return tonumber(player:GetAttribute("MissionNumber")) or 1
end

local function isPlayerInProtectedEarlyMissions(player: Player): boolean
	-- Missions 1 & 2 are 100% stress-free so new players internalize:
	-- 1. Smash Marked Targets -> 2. Smash Boss -> 3. Drive Thru Green Safe Bay
	return getPlayerMissionNumber(player) <= 2
end

local function clearPlayerHeat(player: Player, _reason: string?)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	local state = playerHeatStates[player.UserId]
	if not state then
		return
	end
	state.TotalHeat = 0
	state.HeatStars = 0
	state.HeatProgress = 0
	state.BustedTimer = 0
	state.InLineOfSight = false
	state.ReachedFiveStarBanner = false
	state.PursuitDispatchPending = false
	state.PursuitDispatchReadyAt = 0
	clearAllPursuitAssets(state)
	syncHeatAttributes(player, state)
	HeatUpdateRemote:FireClient(player, 0, 0, "CLEARED", 0)
end

ClearHeatBindable.Event:Connect(clearPlayerHeat)
FolderClearHeatBindable.Event:Connect(clearPlayerHeat)

-- Entering ANY Green Safe Bay immediately clears Police Heat & despawns chasing cruisers!
PlayerEnteredSafeBayBindable.Event:Connect(function(player: Player, _padPos: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	local state = playerHeatStates[player.UserId]
	if not state then
		return
	end
	local hadActiveHeatOrPursuit = state.TotalHeat > 0
		or state.HeatStars > 0
		or state.PursuitDispatchPending
		or #state.Units > 0
		or #state.Roadblocks > 0
		or #state.SpikeStrips > 0
		or state.Helicopter ~= nil
	if hadActiveHeatOrPursuit then
		clearPlayerHeat(player, "GreenSafeBay")
	end
end)

-- Mission 3+ Boss Heist Alarm: immediately launches >= 1-Star Patrol Pursuit while racing back to Green Safe Bay!
local function triggerMissionBossHeistAlarm(player: Player, _extraArg: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	if isAlliedCityDefenseMode(player) then
		return
	end
	if player:GetAttribute("IsBusted") == true then
		return
	end
	if isPlayerInProtectedEarlyMissions(player) then
		return
	end

	local state = playerHeatStates[player.UserId]
	if not state then
		return
	end

	local now = os.clock()
	local missionNum = getPlayerMissionNumber(player)
	local minPursuitStars = if missionNum >= 9 then 3 elseif missionNum >= 6 then 2 else 1
	local minPursuitHeat = minPursuitStars * HEAT_POINTS_PER_STAR + 35

	if state.TotalHeat < minPursuitHeat then
		state.TotalHeat = math.clamp(minPursuitHeat, HEAT_POINTS_PER_STAR, MAX_TOTAL_HEAT)
	end
	state.LastCrimeAt = now
	state.LastSeenByPoliceAt = now
	state.InLineOfSight = true
	state.PursuitDispatchPending = false
	state.PursuitDispatchReadyAt = 0

	syncHeatAttributes(player, state)
	reconcilePoliceForceForStars(player, state)

	if not state.ShownFirstChaseTip and player:GetAttribute("ShownFirstPoliceTip") ~= true then
		state.ShownFirstChaseTip = true
		player:SetAttribute("ShownFirstPoliceTip", true)
	end

	local heistHeadline = string.format("%d-STAR PURSUIT", state.HeatStars)
	PoliceAlertRemote:FireClient(player, {
		HeatStars = state.HeatStars,
		HeatProgress = state.HeatProgress,
		Headline = heistHeadline,
	})
	RootPoliceAlertRemote:FireClient(player, {
		HeatStars = state.HeatStars,
		HeatProgress = state.HeatProgress,
		Headline = heistHeadline,
	})
end

MissionBossHeistAlarmBindable.Event:Connect(triggerMissionBossHeistAlarm)

local lastAddHeatToken: { [Player]: number } = {}

local function addHeatToPlayer(player: Player, heatDelta: number, _reason: string?)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	if isAlliedCityDefenseMode(player) then
		local existingState = playerHeatStates[player.UserId]
		if existingState and (existingState.TotalHeat > 0 or existingState.HeatStars > 0) then
			clearPlayerHeat(player, "AlliedCityDefense")
		end
		return
	end
	if player:GetAttribute("IsBusted") == true then
		return
	end
	-- Suppress Wanted Heat buildup & patrol cruisers during Mission 1 and Mission 2!
	if isPlayerInProtectedEarlyMissions(player) then
		return
	end

	local now = os.clock()
	if lastAddHeatToken[player] and (now - lastAddHeatToken[player]) < 0.005 then
		return
	end
	lastAddHeatToken[player] = now

	local state = playerHeatStates[player.UserId]
	if not state then
		return
	end

	local buildupMult = math.clamp(tonumber(player:GetAttribute("HeatBuildupMultiplier")) or 1.0, 0.2, 2.0)
	local delta = math.max(0.25, (tonumber(heatDelta) or 3.5) * buildupMult)
	local prevStars = state.HeatStars

	state.TotalHeat = math.clamp(state.TotalHeat + delta, 0, MAX_TOTAL_HEAT)
	state.LastCrimeAt = now

	syncHeatAttributes(player, state)

	if state.HeatStars > prevStars then
		state.LastSeenByPoliceAt = now
		state.InLineOfSight = true

		if prevStars == 0 and state.HeatStars >= 1 then
			-- Crossing TotalHeat >= 100 (1 Star) for the first time in a pursuit:
			-- Wait a 3.5s dispatch delay before spawning police units 150..190 studs out!
			state.PursuitDispatchPending = true
			state.PursuitDispatchReadyAt = now + FIRST_STAR_DISPATCH_DELAY
			syncHeatAttributes(player, state)

			if not state.ShownFirstChaseTip and player:GetAttribute("ShownFirstPoliceTip") ~= true then
				state.ShownFirstChaseTip = true
				player:SetAttribute("ShownFirstPoliceTip", true)
			end

			local dispatchAlert = "PATROL DISPATCHED"
			PoliceAlertRemote:FireClient(player, {
				HeatStars = state.HeatStars,
				HeatProgress = state.HeatProgress,
				Headline = dispatchAlert,
				DispatchDelay = FIRST_STAR_DISPATCH_DELAY,
			})
			RootPoliceAlertRemote:FireClient(player, {
				HeatStars = state.HeatStars,
				HeatProgress = state.HeatProgress,
				Headline = dispatchAlert,
				DispatchDelay = FIRST_STAR_DISPATCH_DELAY,
			})
		else
			if not state.PursuitDispatchPending then
				reconcilePoliceForceForStars(player, state)
			end

			local starMessages = {
				[1] = "1-STAR HEAT: PATROL CRUISER DISPATCHED!",
				[2] = "2-STAR HEAT: CRUISER SQUAD INBOUND!",
				[3] = "3-STAR HEAT: SUV INTERCEPTOR & ROADBLOCKS ACTIVE!",
				[4] = "4-STAR HEAT: HEAVY SWAT ENFORCERS & SPIKE STRIPS!",
				[5] = "5-STAR MAXIMUM WANTED: ALL UNITS + HELICOPTER SPOTLIGHT!",
			}
			local alertMsg = starMessages[state.HeatStars] or "WANTED LEVEL INCREASED!"
			PoliceAlertRemote:FireClient(player, {
				HeatStars = state.HeatStars,
				HeatProgress = state.HeatProgress,
				Headline = alertMsg,
			})
			RootPoliceAlertRemote:FireClient(player, {
				HeatStars = state.HeatStars,
				HeatProgress = state.HeatProgress,
				Headline = alertMsg,
			})
		end
	elseif state.HeatStars > 0 then
		state.LastSeenByPoliceAt = now
		state.InLineOfSight = true
	end
end

AddHeatBindable.Event:Connect(addHeatToPlayer)
FolderAddHeatBindable.Event:Connect(addHeatToPlayer)

-- Client Remote for reporting high-speed police impacts
local function onClientReportCopImpact(player: Player, targetUnitOrId: any, impactSpeed: any)
	local state = playerHeatStates[player.UserId]
	if not state or #state.Units == 0 then
		return
	end
	local now = os.clock()
	if now - state.LastImpactReportAt < 0.15 then
		return
	end
	state.LastImpactReportAt = now

	local playerPos, _playerFwd, measuredSpeed, _playerVel, playerLength = getPlayerMotion(player)
	local basePlowMult = tonumber(player:GetAttribute("PlowDamageMultiplier") or player:GetAttribute("RammingForceMultiplier")) or 1.0
	local bladeBonus = if tostring(player:GetAttribute("EquippedPassiveGadget") or "") == "SpikedDozerBlade" then 1.35 else 1.0
	local plowMult = basePlowMult * bladeBonus
	local effSpeed = math.max(measuredSpeed, math.min(130, tonumber(impactSpeed) or 0)) * plowMult

	for i, u in ipairs(state.Units) do
		local matches = (u.Model == targetUnitOrId) or (u.Id == targetUnitOrId)
		local dist = (u.Chassis.Position - playerPos).Magnitude
		local minSep = 0.5 * (u.VehicleLength + playerLength) + 0.6
		local maxHitDist = math.max(26, minSep + 8.0)
		if (matches or dist <= math.max(TAKEDOWN_CONTACT_RANGE * 1.45, minSep + 4.0)) and dist <= maxHitDist then
			if effSpeed >= TAKEDOWN_INSTANT_WRECK_SPEED then
				destroyPoliceUnit(player, state, i)
			elseif effSpeed >= TAKEDOWN_MIN_SPEED * 0.75 then
				u.HP -= 55 * plowMult
				u.StunTimer = 1.8
				if u.HP <= 0 then
					destroyPoliceUnit(player, state, i)
				end
			end
			break
		end
	end
end

ReportCopImpactRemote.OnServerEvent:Connect(onClientReportCopImpact)
RootReportCopImpactRemote.OnServerEvent:Connect(onClientReportCopImpact)

-- Active Gadget Pulses from DestructionService (`EMPJammer` & `ShockwaveSlam`)
type StunnedAlienEntry = {
	Model: Model,
	Root: BasePart?,
	Humanoid: Humanoid?,
	HeldCF: CFrame,
	OrigWalkSpeed: number,
	StunUntil: number,
}

local activeStunnedAliens: { [Model]: StunnedAlienEntry } = {}

local function collectAliveAlienModels(): { { Model: Model, Pos: Vector3 } }
	local out: { { Model: Model, Pos: Vector3 } } = {}
	local seen: { [Model]: boolean } = {}

	local function consider(inst: Instance?)
		if not inst or not inst.Parent then
			return
		end
		local mdl: Model? = if inst:IsA("Model") then inst else inst:FindFirstAncestorOfClass("Model")
		if not mdl or seen[mdl] then
			return
		end
		if mdl:GetAttribute("Destroyed") == true or mdl:GetAttribute("IsDead") == true then
			return
		end
		if Players:GetPlayerFromCharacter(mdl) ~= nil or (tonumber(mdl:GetAttribute("OwnerUserId")) or 0) > 0 then
			return
		end
		local hp = tonumber(mdl:GetAttribute("AlienHP") or mdl:GetAttribute("BossHP") or mdl:GetAttribute("HP"))
		if hp ~= nil and hp <= 0 then
			return
		end
		seen[mdl] = true
		local root = mdl.PrimaryPart or (mdl:FindFirstChild("HumanoidRootPart") :: BasePart?)
		local pos = if root then root.Position else mdl:GetPivot().Position
		table.insert(out, { Model = mdl, Pos = pos })
	end

	for _, tagged in ipairs(CollectionService:GetTagged("AlienMonster")) do
		consider(tagged)
	end
	for _, folderName in ipairs({ "LeoCityMissions", "LeoCityEnemyPatrols" }) do
		local f = Workspace:FindFirstChild(folderName)
		if f then
			for _, ch in ipairs(f:GetChildren()) do
				if ch:IsA("Model") then
					consider(ch)
				elseif ch:IsA("Folder") then
					for _, sub in ipairs(ch:GetChildren()) do
						if sub:IsA("Model") then
							consider(sub)
						end
					end
				end
			end
		end
	end
	return out
end

local function stunNearbyAliensWithEMP(player: Player, originPos: Vector3, radius: number, stunDurationSec: number)
	local now = os.clock()
	local stunUntil = now + stunDurationSec
	local effRadius = math.max(65.0, tonumber(radius) or 95.0)

	for _, cand in ipairs(collectAliveAlienModels()) do
		if (cand.Pos - originPos).Magnitude <= effRadius then
			local mdl = cand.Model
			local root = mdl.PrimaryPart or (mdl:FindFirstChild("HumanoidRootPart") :: BasePart?)
			local hum = mdl:FindFirstChildOfClass("Humanoid")

			mdl:SetAttribute("EMPStunned", true)
			mdl:SetAttribute("StunnedUntil", stunUntil)
			mdl:SetAttribute("AlienStunUntil", stunUntil)

			local existing = activeStunnedAliens[mdl]
			local origSpeed = if existing
				then existing.OrigWalkSpeed
				elseif hum and hum.WalkSpeed > 0.5 then hum.WalkSpeed
				else 16.0
			if hum then
				hum.WalkSpeed = 0
			end

			activeStunnedAliens[mdl] = {
				Model = mdl,
				Root = root,
				Humanoid = hum,
				HeldCF = if root then root.CFrame else mdl:GetPivot(),
				OrigWalkSpeed = origSpeed,
				StunUntil = stunUntil,
			}

			if root and root.Parent then
				local empSpark = Instance.new("ParticleEmitter")
				empSpark.Name = "AlienEMPStunSparks"
				empSpark.Color = ColorSequence.new(Color3.fromRGB(70, 235, 255), Color3.fromRGB(175, 248, 255))
				empSpark.LightEmission = 1
				empSpark.Size = NumberSequence.new(0.45, 0)
				empSpark.Lifetime = NumberRange.new(0.22, 0.48)
				empSpark.Speed = NumberRange.new(8, 18)
				empSpark.SpreadAngle = Vector2.new(180, 180)
				empSpark.Rate = 24
				empSpark.Parent = root
				Debris:AddItem(empSpark, stunDurationSec)
			end

			AlienWeaponDamageBindable:Fire(player, mdl, 25, "EMPJammer", 0.75, cand.Pos)
			if mdl:GetAttribute("IsRoamingPatrolAlien") == true then
				RoamingAlienDamageBindable:Fire(player, mdl, 25, cand.Pos)
			end
		end
	end
end

GadgetPolicePulseBindable.Event:Connect(function(player: Player, gadgetKind: string, originPos: Vector3, radius: number, duration: number)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end

	-- Wave 12 EMPJammer Stun: stuns nearby AlienMonsters & UFOs for 4.5s even when WantedLevel = 0!
	if gadgetKind == "EMPJammer" then
		stunNearbyAliensWithEMP(player, originPos, tonumber(radius) or 95.0, 4.5)
	end

	local state = playerHeatStates[player.UserId]
	if not state then
		return
	end

	if gadgetKind == "EMPJammer" then
		state.BustPausedUntil = os.clock() + (tonumber(duration) or 6.0)
		state.BustedTimer = 0
		syncHeatAttributes(player, state)
		for _, unit in ipairs(state.Units) do
			if unit.Chassis and unit.Chassis.Parent then
				local dist = (unit.Chassis.Position - originPos).Magnitude
				if dist <= (tonumber(radius) or 95.0) then
					unit.StunTimer = math.max(unit.StunTimer, tonumber(duration) or 6.0)
					local empSpark = Instance.new("ParticleEmitter")
					empSpark.Color = ColorSequence.new(Color3.fromRGB(70, 230, 255), Color3.fromRGB(165, 245, 255))
					empSpark.LightEmission = 1
					empSpark.Size = NumberSequence.new(0.45, 0)
					empSpark.Lifetime = NumberRange.new(0.25, 0.5)
					empSpark.Speed = NumberRange.new(10, 22)
					empSpark.SpreadAngle = Vector2.new(180, 180)
					empSpark.Rate = 28
					empSpark.Parent = unit.Chassis
					Debris:AddItem(empSpark, tonumber(duration) or 6.0)
				end
			end
		end
	elseif gadgetKind == "ShockwaveSlam" then
		local toDestroy: { number } = {}
		for idx, unit in ipairs(state.Units) do
			if unit.Chassis and unit.Chassis.Parent then
				local delta = unit.Chassis.Position - originPos
				local dist = delta.Magnitude
				if dist <= (tonumber(radius) or 36.0) then
					unit.HP -= 95
					if unit.HP <= 0 then
						table.insert(toDestroy, idx)
					else
						unit.StunTimer = math.max(unit.StunTimer, 2.6)
						local pushDir = if dist > 0.2 then Vector3.new(delta.X, 0, delta.Z).Unit else Vector3.new(1, 0, 0)
						local pushedPos = unit.Chassis.Position + pushDir * 14
						if not checkBuildingOverlapAt(pushedPos, unit.Heading, unit.Archetype.BodySize) then
							updateCopModelTransform(unit, pushedPos, unit.Heading, 14)
						end
					end
				end
			end
		end
		for idx = #toDestroy, 1, -1 do
			destroyPoliceUnit(player, state, toDestroy[idx])
		end
	end
end)

--------------------------------------------------------------------------------
-- Player Lifecycle
--------------------------------------------------------------------------------
local function onPlayerAdded(player: Player)
	playerHeatStates[player.UserId] = {
		TotalHeat = 0,
		HeatStars = 0,
		HeatProgress = 0,
		LastCrimeAt = 0,
		LastSeenByPoliceAt = 0,
		InLineOfSight = false,
		BustedTimer = 0,
		ReachedFiveStarBanner = false,
		PursuitDispatchPending = false,
		PursuitDispatchReadyAt = 0,
		Units = {},
		Roadblocks = {},
		SpikeStrips = {},
		Helicopter = nil,
		LastRoadblockAt = 0,
		LastSpikeStripAt = 0,
		LastImpactReportAt = 0,
		ShownFirstChaseTip = false,
		BustPausedUntil = 0,
	}
	player:SetAttribute("TotalHeat", 0)
	player:SetAttribute("HeatStars", 0)
	player:SetAttribute("HeatLevel", 0)
	player:SetAttribute("WantedLevel", 0)
	player:SetAttribute("HeatBountyMultiplier", 1.0)
	player:SetAttribute("HeatProgress", 0)
	player:SetAttribute("HeatWarning", false)
	player:SetAttribute("PoliceDispatchPending", false)
	player:SetAttribute("PoliceInSight", false)
	player:SetAttribute("PoliceEvading", false)
	player:SetAttribute("BustedProgress", 0)
	player:SetAttribute("IsBusted", false)
	player:SetAttribute("AlliedDefensePatrols", true)
	player:SetAttribute("NearestPitStopPos", nil)
end

local function onPlayerRemoving(player: Player)
	lastAddHeatToken[player] = nil
	local state = playerHeatStates[player.UserId]
	if state then
		clearAllPursuitAssets(state)
		playerHeatStates[player.UserId] = nil
	end
end

for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, player)
end
Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)

--------------------------------------------------------------------------------
-- Friendly Blue-Light Allied City Defense Cruisers (2 Avenue Patrols, 0 Highlights)
--------------------------------------------------------------------------------
type AlliedPatrolCruiser = {
	Unit: ActiveCopUnit,
	Axis: "X" | "Z",
	FixedCoord: number,
	MinCoord: number,
	MaxCoord: number,
	TravelCoord: number,
	Direction: number,
	Speed: number,
	NextLaserShotAt: number,
}

local alliedPatrolCruisers: { AlliedPatrolCruiser } = {}

local function configureFriendlyBlueLightCruiser(unit: ActiveCopUnit, cruiserName: string)
	unit.Model.Name = cruiserName
	unit.Model:SetAttribute("IsAlliedDefenseCruiser", true)
	unit.Model:SetAttribute("AlliedCityDefense", true)
	unit.Model:SetAttribute("IsTraffic", true)

	-- Friendly Defender Cyan + Royal Blue lightbars (zero red arrest lights, zero Highlights!)
	local friendlyCyan = Color3.fromRGB(65, 228, 255)
	local friendlyBlue = Color3.fromRGB(38, 124, 255)
	unit.RedSiren.Color = friendlyCyan
	unit.RedLight.Color = friendlyCyan
	unit.BlueSiren.Color = friendlyBlue
	unit.BlueLight.Color = friendlyBlue

	if unit.Chassis then
		unit.Chassis.CanCollide = false
	end
	for _, desc in ipairs(unit.Model:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.CanCollide = false
			desc.CastShadow = (desc.Name == "WODSculptedBodyMesh" or desc.Name == "BodyLower")
		elseif desc:IsA("Highlight") then
			desc:Destroy()
		end
	end
end

local function spawnAlliedCityDefenseCruisers()
	local deadline = os.clock() + 12.0
	while Workspace:GetAttribute("LeoCityReady") ~= true and os.clock() < deadline do
		task.wait(0.2)
	end

	for _, old in ipairs(alliedPatrolCruisers) do
		if old.Unit.Model and old.Unit.Model.Parent then
			old.Unit.Model:Destroy()
		end
	end
	table.clear(alliedPatrolCruisers)

	-- Cruiser 1: East-West HQ North / Midtown Avenue (Z = -90 corridor, X in [-165, 165])
	local c1Start = Vector3.new(-120, 2.2, -94)
	local c1Heading = -math.pi * 0.5 -- facing +X
	local unit1 = buildPoliceVehicle("Cruiser", c1Start, c1Heading, 101)
	configureFriendlyBlueLightCruiser(unit1, "AlliedDefenseCruiser_1")
	updateCopModelTransform(unit1, c1Start, c1Heading, 0)
	table.insert(alliedPatrolCruisers, {
		Unit = unit1,
		Axis = "X",
		FixedCoord = -94,
		MinCoord = -165,
		MaxCoord = 165,
		TravelCoord = -120,
		Direction = 1,
		Speed = 38,
		NextLaserShotAt = os.clock() + 0.9,
	})

	-- Cruiser 2: North-South West HQ / Midtown Boulevard (X = -90 corridor, Z in [-252, 72])
	local c2Start = Vector3.new(-86, 2.2, 36)
	local c2Heading = 0 -- facing -Z
	local unit2 = buildPoliceVehicle("Cruiser", c2Start, c2Heading, 102)
	configureFriendlyBlueLightCruiser(unit2, "AlliedDefenseCruiser_2")
	updateCopModelTransform(unit2, c2Start, c2Heading, 0)
	table.insert(alliedPatrolCruisers, {
		Unit = unit2,
		Axis = "Z",
		FixedCoord = -86,
		MinCoord = -252,
		MaxCoord = 72,
		TravelCoord = 36,
		Direction = -1,
		Speed = 38,
		NextLaserShotAt = os.clock() + 1.55,
	})
end

task.spawn(spawnAlliedCityDefenseCruisers)

local function fireAlliedCruiserLaserTracer(cruiserPos: Vector3, alienModel: Model, alienPos: Vector3)
	local muzzlePos = cruiserPos + Vector3.new(0, 3.35, 0)
	local delta = alienPos - muzzlePos
	local dist = delta.Magnitude
	if dist < 1.5 or dist > 160 then
		return
	end

	local beam = Instance.new("Part")
	beam.Name = "AlliedCruiserLaserTracer"
	beam.Size = Vector3.new(0.20, 0.20, dist)
	beam.Color = Color3.fromRGB(80, 238, 255)
	beam.Material = Enum.Material.Neon
	beam.Transparency = 0.15
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanQuery = false
	beam.CanTouch = false
	beam.CastShadow = false
	beam.CFrame = CFrame.lookAt(muzzlePos + delta * 0.5, alienPos)
	beam.Parent = policeWorldFolder
	Debris:AddItem(beam, 0.15)

	local spark = Instance.new("Part")
	spark.Name = "AlliedCruiserLaserHit"
	spark.Shape = Enum.PartType.Ball
	spark.Size = Vector3.new(0.85, 0.85, 0.85)
	spark.Color = Color3.fromRGB(145, 248, 255)
	spark.Material = Enum.Material.Neon
	spark.Transparency = 0.18
	spark.Anchored = true
	spark.CanCollide = false
	spark.CanQuery = false
	spark.CanTouch = false
	spark.CastShadow = false
	spark.CFrame = CFrame.new(alienPos)
	spark.Parent = policeWorldFolder
	Debris:AddItem(spark, 0.15)

	-- Helpful non-kill-stealing atmospheric support chip when alien HP > 35
	local curHp = tonumber(alienModel:GetAttribute("AlienHP") or alienModel:GetAttribute("BossHP"))
	if curHp ~= nil and curHp > 35 then
		local online = Players:GetPlayers()
		if #online > 0 then
			local nearestPlr = online[1]
			local bestD = math.huge
			for _, plr in ipairs(online) do
				local pPos = getPlayerMotion(plr)
				local d = (pPos - alienPos).Magnitude
				if d < bestD then
					bestD = d
					nearestPlr = plr
				end
			end
			AlienWeaponDamageBindable:Fire(nearestPlr, alienModel, 6, "AlliedDefenseCruiser", 0, alienPos)
			if alienModel:GetAttribute("IsRoamingPatrolAlien") == true then
				RoamingAlienDamageBindable:Fire(nearestPlr, alienModel, 6, alienPos)
			end
		end
	end
end

local function stepAlliedDefenseCruisersAndEMPStuns(dt: number, now: number, toggledSiren: boolean)
	-- 1. Hold & release EMPJammer-stunned AlienMonsters (4.5s stun window)
	for mdl, entry in pairs(activeStunnedAliens) do
		if not mdl.Parent or mdl:GetAttribute("Destroyed") == true or now >= entry.StunUntil then
			if mdl.Parent then
				mdl:SetAttribute("EMPStunned", false)
				if entry.Humanoid and entry.Humanoid.Parent and entry.Humanoid.Health > 0 then
					entry.Humanoid.WalkSpeed = entry.OrigWalkSpeed
				end
			end
			activeStunnedAliens[mdl] = nil
		else
			if entry.Humanoid and entry.Humanoid.Parent then
				entry.Humanoid.WalkSpeed = 0
			end
			if entry.Root and entry.Root.Parent then
				entry.Root.CFrame = entry.HeldCF
				entry.Root.AssemblyLinearVelocity = Vector3.zero
			end
		end
	end

	-- 2. Advance the 2 friendly blue-light Allied City Defense Cruisers & fire periodic cyan laser tracers
	if #alliedPatrolCruisers == 0 then
		return
	end
	local cachedAliens: { { Model: Model, Pos: Vector3 } }? = nil

	for idx, patrol in ipairs(alliedPatrolCruisers) do
		local u = patrol.Unit
		if not (u.Model and u.Model.Parent and u.Chassis and u.Chassis.Parent) then
			continue
		end

		if toggledSiren then
			local phaseA = if idx % 2 == 1 then sirenPhaseOn else not sirenPhaseOn
			u.RedLight.Brightness = if phaseA then 2.8 else 0.45
			u.BlueLight.Brightness = if phaseA then 0.45 else 2.8
			u.RedSiren.Transparency = if phaseA then 0.05 else 0.42
			u.BlueSiren.Transparency = if phaseA then 0.42 else 0.05
		end

		local stepDist = patrol.Speed * dt
		patrol.TravelCoord += patrol.Direction * stepDist
		if patrol.TravelCoord >= patrol.MaxCoord then
			patrol.TravelCoord = patrol.MaxCoord
			patrol.Direction = -1
		elseif patrol.TravelCoord <= patrol.MinCoord then
			patrol.TravelCoord = patrol.MinCoord
			patrol.Direction = 1
		end

		local nextPos: Vector3
		local heading: number
		if patrol.Axis == "X" then
			local laneZ = if patrol.Direction > 0 then -94 else -86
			nextPos = Vector3.new(patrol.TravelCoord, u.WheelClearance, laneZ)
			heading = if patrol.Direction > 0 then (-math.pi * 0.5) else (math.pi * 0.5)
		else
			local laneX = if patrol.Direction < 0 then -86 else -94
			nextPos = Vector3.new(laneX, u.WheelClearance, patrol.TravelCoord)
			heading = if patrol.Direction < 0 then 0 else math.pi
		end
		u.Heading = heading
		updateCopModelTransform(u, nextPos, heading, stepDist)

		if now >= patrol.NextLaserShotAt then
			patrol.NextLaserShotAt = now + 1.35 + (idx - 1) * 0.22
			local aliens = cachedAliens or collectAliveAlienModels()
			cachedAliens = aliens
			local cPos = u.Chassis.Position
			local bestAlien: Model? = nil
			local bestPos: Vector3? = nil
			local bestDist = 145.0
			for _, cand in ipairs(aliens) do
				local d = (cand.Pos - cPos).Magnitude
				if d < bestDist then
					bestDist = d
					bestAlien = cand.Model
					bestPos = cand.Pos
				end
			end
			if bestAlien and bestPos then
				fireAlliedCruiserLaserTracer(cPos, bestAlien, bestPos)
			end
		end
	end
end

--------------------------------------------------------------------------------
-- Autonomous AI Pursuit, Tactical Deployments, Siren Strobe & Busted Loop
--------------------------------------------------------------------------------
local sirenClock = 0
local sirenPhaseOn = true

RunService.Heartbeat:Connect(function(dt: number)
	local now = os.clock()

	-- Toggle lightbars ~6 times a second
	sirenClock += dt
	local toggledSiren = false
	if sirenClock >= 0.16 then
		sirenClock = 0
		sirenPhaseOn = not sirenPhaseOn
		toggledSiren = true
	end

	stepAlliedDefenseCruisersAndEMPStuns(dt, now, toggledSiren)

	for _, player in ipairs(Players:GetPlayers()) do
		local state = playerHeatStates[player.UserId]
		if not state then
			continue
		end

		-- Wave 11 Allied City Defense Patrols: never accumulate Wanted Heat Stars or bust city defenders!
		if isAlliedCityDefenseMode(player) then
			if
				state.TotalHeat > 0
				or state.HeatStars > 0
				or state.PursuitDispatchPending
				or #state.Units > 0
				or #state.Roadblocks > 0
				or #state.SpikeStrips > 0
				or state.Helicopter ~= nil
			then
				clearPlayerHeat(player, "AlliedCityDefense")
			else
				if (tonumber(player:GetAttribute("HeatStars")) or 0) ~= 0 then
					player:SetAttribute("HeatStars", 0)
				end
				if (tonumber(player:GetAttribute("WantedLevel")) or 0) ~= 0 then
					player:SetAttribute("WantedLevel", 0)
				end
				if player:GetAttribute("IsBusted") == true then
					player:SetAttribute("IsBusted", false)
				end
				updatePlayerNearestPitStopBeacon(player, state, getPlayerMotion(player))
			end
			continue
		end

		-- Mission 1 & Mission 2 Stress-Free Protection: never build heat or maintain patrol cruisers
		if isPlayerInProtectedEarlyMissions(player) then
			if
				state.TotalHeat > 0
				or state.HeatStars > 0
				or state.PursuitDispatchPending
				or #state.Units > 0
				or #state.Roadblocks > 0
				or #state.SpikeStrips > 0
				or state.Helicopter ~= nil
			then
				clearPlayerHeat(player, "Mission1And2Protected")
			else
				updatePlayerNearestPitStopBeacon(player, state, getPlayerMotion(player))
			end
			continue
		end

		-- 0-Star Warning Phase (0..99 Heat): no police spawned; decays at 10 heat/sec after 3.5s of not smashing
		if state.HeatStars <= 0 then
			local curPlayerPos = getPlayerMotion(player)
			updatePlayerNearestPitStopBeacon(player, state, curPlayerPos)
			if #state.Units > 0 or #state.Roadblocks > 0 or #state.SpikeStrips > 0 or state.Helicopter then
				clearAllPursuitAssets(state)
			end
			state.PursuitDispatchPending = false
			state.PursuitDispatchReadyAt = 0
			state.InLineOfSight = false
			if state.TotalHeat > 0 and (now - state.LastCrimeAt >= WARNING_DECAY_DELAY) then
				state.TotalHeat = math.max(0, state.TotalHeat - WARNING_DECAY_PER_SECOND * dt)
				syncHeatAttributes(player, state)
			end
			continue
		end

		-- Driving onto any Green Pit-Stop Safe-Zone Pad immediately shakes off the cops!
		if player:GetAttribute("OnGaragePad") == true then
			clearPlayerHeat(player, "PitStopSafeArch")
			continue
		end

		local stars = state.HeatStars
		local roster = STAR_ROSTER[stars]
		local playerPos, playerFwd, playerSpeed, _playerVel, playerLength = getPlayerMotion(player)
		updatePlayerNearestPitStopBeacon(player, state, playerPos)
		local playerRight = Vector3.new(-playerFwd.Z, 0, playerFwd.X)
		local plowMult = tonumber(player:GetAttribute("PlowDamageMultiplier") or player:GetAttribute("RammingForceMultiplier")) or 1.0

		-- Handle 3.5s first-star dispatch delay before spawning pursuit units 150..190 studs away
		if state.PursuitDispatchPending then
			if now >= state.PursuitDispatchReadyAt then
				state.PursuitDispatchPending = false
				state.LastSeenByPoliceAt = now
				reconcilePoliceForceForStars(player, state)
				syncHeatAttributes(player, state)

				local arrivedMsg = "1-STAR HEAT: PATROL CRUISER DISPATCHED!"
				PoliceAlertRemote:FireClient(player, {
					HeatStars = state.HeatStars,
					HeatProgress = state.HeatProgress,
					Headline = arrivedMsg,
				})
				RootPoliceAlertRemote:FireClient(player, {
					HeatStars = state.HeatStars,
					HeatProgress = state.HeatProgress,
					Headline = arrivedMsg,
				})
			else
				state.LastSeenByPoliceAt = now
				syncHeatAttributes(player, state)
				continue
			end
		end

		-- Ensure unit count stays topped up during active chase
		if #state.Units < #roster.Units then
			reconcilePoliceForceForStars(player, state)
		end

		-- Deploy Star 3+ Roadblocks ahead of fast-moving player
		if roster.EnableRoadblocks and playerSpeed > 28 and (now - state.LastRoadblockAt >= ROADBLOCK_COOLDOWN) then
			state.LastRoadblockAt = now
			if #state.Roadblocks >= 2 then
				local oldest = table.remove(state.Roadblocks, 1)
				if oldest and oldest.Model and oldest.Model.Parent then
					oldest.Model:Destroy()
				end
			end
			table.insert(state.Roadblocks, deployRoadblockAhead(playerPos, playerFwd))
		end

		-- Deploy Star 4+ Spike Strips ahead of player
		if roster.EnableSpikeStrips and playerSpeed > 32 and (now - state.LastSpikeStripAt >= SPIKESTRIP_COOLDOWN) then
			state.LastSpikeStripAt = now
			if #state.SpikeStrips >= 2 then
				local oldest = table.remove(state.SpikeStrips, 1)
				if oldest and oldest.Model and oldest.Model.Parent then
					oldest.Model:Destroy()
				end
			end
			table.insert(state.SpikeStrips, deploySpikeStripAhead(player, playerPos, playerFwd))
		end

		-- Update Star 5 Police Helicopter + Spotlight from above
		local heliInSight = false
		if state.Helicopter and state.Helicopter.Model.Parent then
			local heli = state.Helicopter
			heli.OrbitAngle += dt * 0.65
			local targetHeliPos = Vector3.new(
				playerPos.X + math.cos(heli.OrbitAngle) * 26,
				playerPos.Y + 78,
				playerPos.Z + math.sin(heli.OrbitAngle) * 26
			)
			local nextHeliPos = heli.Hull.Position:Lerp(targetHeliPos, math.clamp(dt * 4.5, 0, 1))
			local lookAtTarget = Vector3.new(playerPos.X, nextHeliPos.Y - 12, playerPos.Z)
			heli.Hull.CFrame = CFrame.lookAt(nextHeliPos, lookAtTarget)
			heli.Rotor.CFrame = CFrame.new(nextHeliPos + Vector3.new(0, 3.1, 0))
				* CFrame.Angles(0, now * 18.0, 0)
			heli.GroundSpot.CFrame = CFrame.new(playerPos.X, 0.3, playerPos.Z)
				* CFrame.Angles(0, 0, math.rad(90))
			heliInSight = true
		end

		-- Update Autonomous Ground Police Units
		local anyCopInLineOfSight = heliInSight
		local anyCopBoxingInPlayer = false
		local unitsToDestroy: { number } = {}

		for i, unit in ipairs(state.Units) do
			if not (unit.Model and unit.Model.Parent) then
				table.insert(unitsToDestroy, i)
				continue
			end

			if toggledSiren then
				unit.RedLight.Brightness = if sirenPhaseOn then 3.8 else 0.4
				unit.BlueLight.Brightness = if sirenPhaseOn then 0.4 else 3.8
				unit.RedSiren.Transparency = if sirenPhaseOn then 0.0 else 0.45
				unit.BlueSiren.Transparency = if sirenPhaseOn then 0.45 else 0.0
			end

			local unitPos = unit.Chassis.Position
			local toPlayer = Vector3.new(playerPos.X - unitPos.X, 0, playerPos.Z - unitPos.Z)
			local dist = toPlayer.Magnitude

			-- Teleport far-behind police closer along pursuit perimeter snapped to nearest clear Road Line (150..190 studs)
			if dist > 280 then
				local respawnAngle = math.random() * math.pi * 2
				local respawnDist = math.random(PURSUIT_SPAWN_MIN_DIST, PURSUIT_SPAWN_MAX_DIST)
				local rawRespawnPos = Vector3.new(
					playerPos.X + math.cos(respawnAngle) * respawnDist,
					unit.WheelClearance,
					playerPos.Z + math.sin(respawnAngle) * respawnDist
				)
				local snappedPos, snappedHeading = findRoadSnapSpawn(rawRespawnPos, playerPos, unit.Archetype.BodySize)
				unitPos = snappedPos
				unit.Heading = snappedHeading
				updateCopModelTransform(unit, unitPos, unit.Heading, 0)
				unitPos = unit.Chassis.Position
				toPlayer = Vector3.new(playerPos.X - unitPos.X, 0, playerPos.Z - unitPos.Z)
				dist = toPlayer.Magnitude
			end

			if dist <= LINE_OF_SIGHT_RANGE then
				anyCopInLineOfSight = true
			end

			-- Exact bumper separation standoff so cruisers NEVER clip inside the player's trunk!
			local minPlayerSep = 0.5 * (unit.VehicleLength + playerLength) + 0.6
			local takedownContactDist = math.max(TAKEDOWN_CONTACT_RANGE, minPlayerSep + 2.4)
			local bustedContactDist = math.max(BUSTED_RANGE, minPlayerSep + 5.0)

			-- Stunned spin-out state after glancing hit (still prevented from entering buildings)
			if unit.StunTimer > 0 then
				unit.StunTimer = math.max(0, unit.StunTimer - dt)
				unit.Heading += dt * 4.5
				local coastFwd = Vector3.new(-math.sin(unit.Heading), 0, -math.cos(unit.Heading))
				local coastStep = unit.Archetype.Speed * 0.25 * dt
				local nextPos = unitPos + coastFwd * coastStep
				local blocked = checkBuildingOverlapAt(nextPos, unit.Heading, unit.Archetype.BodySize)
				if blocked then
					nextPos = unitPos
				end
				updateCopModelTransform(unit, nextPos, unit.Heading, (nextPos - unitPos).Magnitude)
				continue
			end

			-- Check High-Speed Player Ram -> COP TAKEDOWN! (+35% damage with SpikedDozerBlade passive gadget!)
			local passiveBladeMult = if tostring(player:GetAttribute("EquippedPassiveGadget") or "") == "SpikedDozerBlade" then 1.35 else 1.0
			local effRamSpeed = playerSpeed * plowMult * passiveBladeMult
			if dist <= takedownContactDist and effRamSpeed >= TAKEDOWN_MIN_SPEED then
				if effRamSpeed >= TAKEDOWN_INSTANT_WRECK_SPEED then
					table.insert(unitsToDestroy, i)
					continue
				else
					unit.HP -= 55 * plowMult * passiveBladeMult
					unit.Model:SetAttribute("HP", math.max(0, unit.HP))
					if unit.HP <= 0 then
						table.insert(unitsToDestroy, i)
						continue
					end
					unit.StunTimer = 2.0
					continue
				end
			end

			-- Check close-range boxing in / immobilization for BUSTED timer
			if dist <= bustedContactDist and playerSpeed <= BUSTED_MAX_PLAYER_SPEED then
				anyCopBoxingInPlayer = true
			end

			-- Tactical Steering Target:
			-- Star 1: Direct pursuit
			-- Star 2+: Aggressive ramming weave + flanking / PIT intercept ahead of player
			local seekTarget = Vector3.new(playerPos.X, unitPos.Y, playerPos.Z)
			if stars >= 2 and i > 1 then
				local flankSide = if i % 2 == 0 then 1 else -1
				local leadDistance = if unit.Kind == "InterceptorSUV" then 26 elseif unit.Kind == "SWATEnforcer" then 34 else 14
				local weaveOffset = math.sin(now * 2.6 + unit.RamPhase) * 6 * unit.Archetype.RamAggression
				seekTarget = seekTarget
					+ playerFwd * leadDistance
					+ playerRight * (flankSide * 11 + weaveOffset)
			end

			-- Smart Road Waypoint Navigation: if a building blocks line-of-sight to seekTarget,
			-- steer toward the nearest clear Road Intersection / Boulevard corridor leading to player
			local steerTarget = selectRoadWaypointToward(unitPos, seekTarget)
			local toSeek = Vector3.new(steerTarget.X - unitPos.X, 0, steerTarget.Z - unitPos.Z)
			local desiredHeading = unit.Heading
			if toSeek.Magnitude > 0.1 then
				local desiredDir = toSeek.Unit
				desiredHeading = math.atan2(-desiredDir.X, -desiredDir.Z)
			end

			-- 5-Ray Forward Feeler Obstacle Avoidance (0, -25, +25, -55, +55 deg up to 26 studs at Y = 2.5)
			refreshObstacleFilters()
			local feelerOrigin = Vector3.new(unitPos.X, BUMPER_RAY_Y, unitPos.Z)
			local centerOrInnerBlocked = false
			local bestOpenHeading = desiredHeading
			local bestOpenScore = -math.huge

			for rayIdx, angleOffset in ipairs(FEELER_ANGLES_RAD) do
				local rayHeading = unit.Heading + angleOffset
				local rayDir = Vector3.new(-math.sin(rayHeading), 0, -math.cos(rayHeading))
				local rayHit = Workspace:Raycast(feelerOrigin, rayDir * FEELER_RAY_LENGTH, obstacleRayParams)
				local clearDist = if rayHit then (rayHit.Position - feelerOrigin).Magnitude else FEELER_RAY_LENGTH
				if rayHit and rayIdx <= 3 then
					centerOrInnerBlocked = true
				end

				-- Score candidate feeler directions by open distance and alignment with desiredHeading
				local headingDiff = math.abs(math.atan2(math.sin(rayHeading - desiredHeading), math.cos(rayHeading - desiredHeading)))
				local score = clearDist * 2.2 - headingDiff * 5.0
				if score > bestOpenScore then
					bestOpenScore = score
					bestOpenHeading = rayHeading
				end
			end

			local turnRateMultiplier = 1.0
			local avoidanceSpeedScale = 1.0
			if centerOrInnerBlocked then
				-- Also sample wide escape angles (-85, +85 deg) in case all 5 forward feelers face a wide wall
				for _, wideOffset in ipairs({ math.rad(-85), math.rad(85) }) do
					local wideHeading = unit.Heading + wideOffset
					local wideDir = Vector3.new(-math.sin(wideHeading), 0, -math.cos(wideHeading))
					local wideHit = Workspace:Raycast(feelerOrigin, wideDir * FEELER_RAY_LENGTH, obstacleRayParams)
					local clearDist = if wideHit then (wideHit.Position - feelerOrigin).Magnitude else FEELER_RAY_LENGTH
					local headingDiff = math.abs(math.atan2(math.sin(wideHeading - desiredHeading), math.cos(wideHeading - desiredHeading)))
					local score = clearDist * 2.1 - headingDiff * 4.0
					if score > bestOpenScore then
						bestOpenScore = score
						bestOpenHeading = wideHeading
					end
				end
				desiredHeading = bestOpenHeading
				turnRateMultiplier = 2.65
				avoidanceSpeedScale = 0.78
			end

			local deltaAngle = math.atan2(math.sin(desiredHeading - unit.Heading), math.cos(desiredHeading - unit.Heading))
			local maxStep = unit.Archetype.TurnRate * turnRateMultiplier * (1 + (stars - 1) * 0.05) * dt
			unit.Heading += math.clamp(deltaAngle, -maxStep, maxStep)

			local moveFwd = Vector3.new(-math.sin(unit.Heading), 0, -math.cos(unit.Heading))
			local speedBoost = (1.0 + (stars - 1) * 0.04) * avoidanceSpeedScale
			-- Slight ram burst when closing in at Star 2+
			if not centerOrInnerBlocked and stars >= 2 and dist < 38 and dist > 9 then
				speedBoost *= (1.0 + 0.12 * unit.Archetype.RamAggression)
			end

			local stepDist = unit.Archetype.Speed * speedBoost * dt
			local targetY = unitPos.Y
			local nextPos = Vector3.new(
				unitPos.X + moveFwd.X * stepDist,
				targetY,
				unitPos.Z + moveFwd.Z * stepDist
			)

			-- Bumper Separation Standoff: ram cleanly against player's bumper without intersecting inside trunk!
			local dxP = nextPos.X - playerPos.X
			local dzP = nextPos.Z - playerPos.Z
			local dP = math.sqrt(dxP * dxP + dzP * dzP)
			if dP < minPlayerSep then
				if dP > 0.01 then
					nextPos = Vector3.new(
						playerPos.X + (dxP / dP) * minPlayerSep,
						nextPos.Y,
						playerPos.Z + (dzP / dP) * minPlayerSep
					)
				else
					nextPos = Vector3.new(
						playerPos.X - playerFwd.X * minPlayerSep,
						nextPos.Y,
						playerPos.Z - playerFwd.Z * minPlayerSep
					)
				end
			end

			-- Separation between fellow police units so they form a surrounding box without interpenetrating
			for j = 1, i - 1 do
				local other = state.Units[j]
				if other and other.Chassis and other.Chassis.Parent then
					local oPos = other.Chassis.Position
					local dxC = nextPos.X - oPos.X
					local dzC = nextPos.Z - oPos.Z
					local dC = math.sqrt(dxC * dxC + dzC * dzC)
					local minCopSep = 0.5 * (unit.VehicleLength + other.VehicleLength) + 0.5
					if dC < minCopSep and dC > 0.01 then
						nextPos = Vector3.new(
							oPos.X + (dxC / dC) * minCopSep,
							nextPos.Y,
							oPos.Z + (dzC / dC) * minCopSep
						)
					end
				end
			end

			-- Hard Wall Collision Prevention:
			-- Cast a short sweep ray from unitPos to nextPos (+ 4 stud margin) and verify via GetPartBoundsInBox
			local moveVec = Vector3.new(nextPos.X - unitPos.X, 0, nextPos.Z - unitPos.Z)
			local moveLen = moveVec.Magnitude
			local sweepHit: RaycastResult? = nil
			if moveLen > 0.01 then
				local sweepDir = moveVec / moveLen
				local halfFrontExtent = unit.Archetype.BodySize.Z * 0.5
				sweepHit = Workspace:Raycast(
					feelerOrigin,
					sweepDir * (moveLen + halfFrontExtent + 4.0),
					obstacleRayParams
				)
			end
			local boxBlocked, hitBuildingPart = checkBuildingOverlapAt(nextPos, unit.Heading, unit.Archetype.BodySize)

			if sweepHit or boxBlocked then
				local wallNormal: Vector3
				if sweepHit then
					local flatN = Vector3.new(sweepHit.Normal.X, 0, sweepHit.Normal.Z)
					wallNormal = if flatN.Magnitude > 0.01 then flatN.Unit else -moveFwd
				elseif hitBuildingPart then
					wallNormal = computeOutwardNormalFromPart(unitPos, hitBuildingPart)
				else
					wallNormal = -moveFwd
				end

				-- Pick the wall tangent pointing toward steerTarget / open road
				local tangentA = Vector3.new(-wallNormal.Z, 0, wallNormal.X)
				local tangentB = -tangentA
				local toGoal = Vector3.new(steerTarget.X - unitPos.X, 0, steerTarget.Z - unitPos.Z)
				local chosenTangent = if tangentA:Dot(toGoal) >= tangentB:Dot(toGoal) then tangentA else tangentB

				local slidePos = Vector3.new(
					unitPos.X + (chosenTangent.X * stepDist * 0.72) + wallNormal.X * 1.1,
					targetY,
					unitPos.Z + (chosenTangent.Z * stepDist * 0.72) + wallNormal.Z * 1.1
				)
				local slideHeading = math.atan2(-chosenTangent.X, -chosenTangent.Z)

				if not checkBuildingOverlapAt(slidePos, slideHeading, unit.Archetype.BodySize) then
					nextPos = slidePos
					unit.Heading = slideHeading
				else
					-- Try opposite tangent or push cleanly away from wall normal toward road
					local altSlidePos = Vector3.new(
						unitPos.X - (chosenTangent.X * stepDist * 0.65) + wallNormal.X * 1.5,
						targetY,
						unitPos.Z - (chosenTangent.Z * stepDist * 0.65) + wallNormal.Z * 1.5
					)
					local altHeading = math.atan2(chosenTangent.X, chosenTangent.Z)
					if not checkBuildingOverlapAt(altSlidePos, altHeading, unit.Archetype.BodySize) then
						nextPos = altSlidePos
						unit.Heading = altHeading
					else
						local pushOutPos = Vector3.new(
							unitPos.X + wallNormal.X * 2.2,
							targetY,
							unitPos.Z + wallNormal.Z * 2.2
						)
						if not checkBuildingOverlapAt(pushOutPos, slideHeading, unit.Archetype.BodySize) then
							nextPos = pushOutPos
						else
							nextPos = unitPos
						end
						unit.Heading = slideHeading
					end
				end
			end

			local actualStep = (nextPos - unitPos).Magnitude
			updateCopModelTransform(unit, nextPos, unit.Heading, actualStep)
		end

		-- Process wrecked police units in reverse index order
		for idx = #unitsToDestroy, 1, -1 do
			destroyPoliceUnit(player, state, unitsToDestroy[idx])
		end

		-- Update Line-of-Sight & Cooldown / Evade Heat Decay
		state.InLineOfSight = anyCopInLineOfSight
		if anyCopInLineOfSight then
			state.LastSeenByPoliceAt = now
		elseif now - state.LastSeenByPoliceAt >= EVADE_COOLDOWN_DELAY and now - state.LastCrimeAt >= EVADE_COOLDOWN_DELAY then
			local prevStars = state.HeatStars
			local evadeMult = math.clamp(tonumber(player:GetAttribute("HeatEvadeMultiplier")) or 1.0, 0.5, 3.0)
			state.TotalHeat = math.max(0, state.TotalHeat - (HEAT_DECAY_PER_SECOND * evadeMult) * dt)
			syncHeatAttributes(player, state)

			if state.HeatStars <= 0 then
				-- Player successfully evaded the pursuit! Bank 100% of UnbankedBounty + Escape Bonus via PoliceEvadedEvent!
				state.TotalHeat = 0
				state.PursuitDispatchPending = false
				state.PursuitDispatchReadyAt = 0
				local escapeBonus = math.max(120, prevStars * 140)
				clearAllPursuitAssets(state)
				syncHeatAttributes(player, state)
				PoliceEvadedBindable:Fire(player, prevStars, escapeBonus)
				HeatUpdateRemote:FireClient(player, 0, 0, "ESCAPED", 0)
				continue
			end
		end

		-- Update 4-Second "BUSTED!" Immobilized / Boxed-In Timer (paused while EMPJammer stun is active!)
		if now < state.BustPausedUntil then
			state.BustedTimer = 0
		elseif anyCopBoxingInPlayer then
			state.BustedTimer = math.min(BUSTED_HOLD_DURATION, state.BustedTimer + dt)
			if state.BustedTimer >= BUSTED_HOLD_DURATION then
				triggerPlayerBusted(player, state)
				continue
			end
		else
			state.BustedTimer = math.max(0, state.BustedTimer - dt * BUSTED_DECAY_RATE)
		end

		syncHeatAttributes(player, state)
	end
end)

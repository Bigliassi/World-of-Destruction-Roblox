--!strict
-- TrafficAndNPCAIService.script.luau
-- Manages Ironhaven City's living traffic and pedestrian world:
-- 1. Synchronized intersection traffic light cycling (Green -> Yellow -> Red) with orthogonal NS/EW phases.
-- 2. 52 Autonomous AI traffic vehicles (51 lane cars + 1 Grand Central Transit Bus) welded with rigid C0/C1 Welds
--    so they NEVER separate into planks! Vehicles follow road centrelines at +-8 (curb lane left free).
-- 3. 54 Articulated Ironhaven pedestrians walking in family/tourist/commuter groups on the sidewalk strip, with
--    animated arm/leg swing cycles and clean dodge leaps (zero overhead speech/exclamation BillboardGuis).
-- 4. Near-player recycling: cars/peds far from every player are moved onto roads near one, so any avenue
--    in view shows 3-6 moving vehicles without a huge global count.

local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

--------------------------------------------------------------------------------
-- CITY GRID CONFIG (Standardized on 180-stud blocks)
-- WorldBuilderService is parented later in the place, so wait until the city
-- finishes before snapshotting the grid the traffic lanes drive on.
--------------------------------------------------------------------------------
do
	local deadline = os.clock() + 30
	while Workspace:GetAttribute("LeoCityReady") ~= true and os.clock() < deadline do
		task.wait(0.1)
	end
end
local BLOCK_SIZE = (Workspace:GetAttribute("LeoCityBlockSize") :: number?) or 180
local ROAD_WIDTH = (Workspace:GetAttribute("LeoCityRoadWidth") :: number?) or 38
local GRID_RADIUS = (Workspace:GetAttribute("LeoCityGridRadius") :: number?) or 4
local LANE_OFFSET = 8.0 -- driving lanes at centre +-8 so the curb lane (edge 19 .. 11) stays free for parked cars
-- Permanent HQ Plaza & Launch Corridor Exclusion Box ([-88..88] x [-108..88]):
-- Keeps ALL AI traffic vehicles & transit buses permanently off Grand Central Ave (X = 0) through the HQ block
-- and off the Z = -90 cross-street across the HQ Launch Chute, Golden Chest, and Dealership Forecourt.
local HQ_SAFE_X = 88
local HQ_SAFE_Z_LO = -108
local HQ_SAFE_Z_HI = 88
-- Sidewalk walking band clamped strictly outside brick building facades (which reach +-64..65 on GrandAveGas* and +-60 elsewhere)
-- and cleanly inside the +-19.0 road curb: 21.0..23.4 studs from road center!
local SIDEWALK_CURB_MIN_OFFSET = ROAD_WIDTH * 0.5 + 2.0 -- 21.0 studs from road center (2.0 studs inside curb)
local SIDEWALK_WALL_MAX_OFFSET = ROAD_WIDTH * 0.5 + 4.4 -- 23.4 studs from road center (>=1.6 studs clear of +-65 brick walls!)
local SIDEWALK_OFFSET = ROAD_WIDTH * 0.5 + 3.2 -- 22.2: crisp middle of clear bluestone sidewalk lane

-- R3-A4: every AI traffic part lives in collision group "Traffic" (GameConfig.CollisionGroups.Traffic). WorldBuilder
-- registers the groups and makes Traffic ignore GateT2..T4, so AI cars drive straight through the tier-gate arches
-- on Grand Central Ave whether anchored (cruising) or unanchored (smashed). The spacing logic below is lane-bucket
-- based (no raycasts), so a barrier can never read as a "lead car" either. Registration here is idempotent.
local TRAFFIC_COLLISION_GROUP = "Traffic"
local PLAYER_TIER_GROUP_PREFIX = "PlayerT"
local function configureTrafficCollisionGroups()
	pcall(function()
		PhysicsService:RegisterCollisionGroup(TRAFFIC_COLLISION_GROUP)
	end)
	for m = 1, 6 do
		local rawPlayerGroup = "PlayerT" .. tostring(m)
		local mappedPlayerGroup = PLAYER_TIER_GROUP_PREFIX .. tostring(m)
		pcall(function()
			PhysicsService:RegisterCollisionGroup(rawPlayerGroup)
			PhysicsService:CollisionGroupSetCollidable(TRAFFIC_COLLISION_GROUP, rawPlayerGroup, false)
			if mappedPlayerGroup ~= rawPlayerGroup then
				PhysicsService:RegisterCollisionGroup(mappedPlayerGroup)
				PhysicsService:CollisionGroupSetCollidable(TRAFFIC_COLLISION_GROUP, mappedPlayerGroup, false)
			end
		end)
	end
end
do
	local ok, cfg = pcall(function()
		local shared = game:GetService("ReplicatedStorage"):FindFirstChild("Shared")
		local gc = if shared then shared:FindFirstChild("GameConfig") else nil
		return if gc then require(gc) else nil
	end)
	if ok and type(cfg) == "table" and type(cfg.CollisionGroups) == "table" then
		if type(cfg.CollisionGroups.Traffic) == "string" and cfg.CollisionGroups.Traffic ~= "" then
			TRAFFIC_COLLISION_GROUP = cfg.CollisionGroups.Traffic
		end
		if type(cfg.CollisionGroups.PlayerTierPrefix) == "string" and cfg.CollisionGroups.PlayerTierPrefix ~= "" then
			PLAYER_TIER_GROUP_PREFIX = cfg.CollisionGroups.PlayerTierPrefix
		end
	end
	configureTrafficCollisionGroups()
	Workspace:GetAttributeChangedSignal("CollisionGroupsReady"):Connect(function()
		if Workspace:GetAttribute("CollisionGroupsReady") == true then
			configureTrafficCollisionGroups()
		end
	end)
end
local function setTrafficGroup(part: BasePart)
	pcall(function()
		part.CollisionGroup = TRAFFIC_COLLISION_GROUP
	end)
end

-- Density knobs. Vehicles/peds far from every player are recycled onto roads near a player, so a
-- clean low-clutter total still reads as 2-4 moving cars on any avenue in view without visual chaos.
local TRAFFIC_CAR_COUNT = 51 -- + 1 GrandCentralBus = 52 active AI vehicles total
local PEDESTRIAN_COUNT = 54
local PED_GROUP_SIZES = { 1, 2, 3, 2, 4, 2, 3, 1, 2, 5 } -- commuters, couples, families, tour groups
local CAR_RECYCLE_DIST = 700 -- studs from every player before a car is moved near one
local PED_RECYCLE_DIST = 480
local RECYCLE_INTERVAL = 2.0

local existingAI = Workspace:FindFirstChild("LeoCityAI")
if existingAI then
	existingAI:Destroy()
end

local AIFolder = Instance.new("Folder")
AIFolder.Name = "LeoCityAI"
AIFolder.Parent = Workspace

local TrafficFolder = Instance.new("Folder")
TrafficFolder.Name = "AITraffic"
TrafficFolder.Parent = AIFolder

local HarborBoatsFolder = Instance.new("Folder")
HarborBoatsFolder.Name = "AIHarborBoats"
HarborBoatsFolder.Parent = AIFolder

local PedestriansFolder = Instance.new("Folder")
PedestriansFolder.Name = "AIPedestrians"
PedestriansFolder.Parent = AIFolder

local PartyCrowdsFolder = Instance.new("Folder")
PartyCrowdsFolder.Name = "AIPartyCrowds"
PartyCrowdsFolder.Parent = AIFolder

-- Off-render ServerStorage pool for inactive LOD pedestrian rigs so 0 unparented Models ever sit in Luau tables!
local existingTrafficPool = ServerStorage:FindFirstChild("WODTrafficPool")
if existingTrafficPool then
	existingTrafficPool:Destroy()
end
local WODTrafficPool = Instance.new("Folder")
WODTrafficPool.Name = "WODTrafficPool"
WODTrafficPool.Parent = ServerStorage

local pedBuildingOverlapParams = OverlapParams.new()
pedBuildingOverlapParams.FilterType = Enum.RaycastFilterType.Include
local cachedLeoCityBuildingsFolder: Instance? = nil
local CITY_LIMIT = (GRID_RADIUS + 1) * BLOCK_SIZE - 20

local function clampPedOutsideBuildings(pos: Vector3, axis: string, roadLine: number, side: number): (Vector3, number)
	local signSide = if side >= 0 then 1 else -1
	local across = if axis == "NS" then (pos.X - roadLine) * signSide else (pos.Z - roadLine) * signSide
	local clampedAcross = math.clamp(across, SIDEWALK_CURB_MIN_OFFSET, SIDEWALK_WALL_MAX_OFFSET)
	local along = if axis == "NS" then pos.Z else pos.X
	local outPos = if axis == "NS"
		then Vector3.new(roadLine + signSide * clampedAcross, pos.Y, along)
		else Vector3.new(along, pos.Y, roadLine + signSide * clampedAcross)

	if not cachedLeoCityBuildingsFolder or not cachedLeoCityBuildingsFolder.Parent then
		local leoCity = Workspace:FindFirstChild("LeoCity")
		cachedLeoCityBuildingsFolder = if leoCity then leoCity:FindFirstChild("Buildings") else nil
		if cachedLeoCityBuildingsFolder then
			pedBuildingOverlapParams.FilterDescendantsInstances = { cachedLeoCityBuildingsFolder }
		end
	end

	if cachedLeoCityBuildingsFolder then
		local probeBox = Vector3.new(2.4, 3.6, 2.4)
		local hits = Workspace:GetPartBoundsInBox(CFrame.new(outPos.X, 2.4, outPos.Z), probeBox, pedBuildingOverlapParams)
		if #hits > 0 then
			-- Pull pedestrian toward curb edge of sidewalk first
			clampedAcross = SIDEWALK_CURB_MIN_OFFSET
			outPos = if axis == "NS"
				then Vector3.new(roadLine + signSide * clampedAcross, pos.Y, along)
				else Vector3.new(along, pos.Y, roadLine + signSide * clampedAcross)
			local curbHits = Workspace:GetPartBoundsInBox(CFrame.new(outPos.X, 2.4, outPos.Z), probeBox, pedBuildingOverlapParams)
			if #curbHits > 0 then
				for _, shift in ipairs({ 10.0, -10.0, 20.0, -20.0 }) do
					local tryAlong = math.clamp(along + shift, -CITY_LIMIT + 10, CITY_LIMIT - 10)
					local cand = if axis == "NS"
						then Vector3.new(roadLine + signSide * clampedAcross, pos.Y, tryAlong)
						else Vector3.new(tryAlong, pos.Y, roadLine + signSide * clampedAcross)
					if #Workspace:GetPartBoundsInBox(CFrame.new(cand.X, 2.4, cand.Z), probeBox, pedBuildingOverlapParams) == 0 then
						return cand, tryAlong
					end
				end
			end
		end
	end

	return outPos, along
end

local roadCoords: { number } = { 0 }
for i = -GRID_RADIUS - 1, GRID_RADIUS do
	table.insert(roadCoords, (i + 0.5) * BLOCK_SIZE)
end

-- North-south roads exist at every roadCoords X (including Grand Central Ave at X = 0), but there is NO
-- east-west road at Z = 0 -- that line runs straight through the plaza, bank, park and hospital blocks.
-- Cars/peds on the EW axis must therefore never use roadLine 0, and NS cars only stop at EW crossings.
local nsRoadCoords: { number } = roadCoords
local ewRoadCoords: { number } = {}
for _, c in ipairs(roadCoords) do
	if c ~= 0 then
		table.insert(ewRoadCoords, c)
	end
end
local function roadCoordsForAxis(axis: string): { number }
	return if axis == "NS" then nsRoadCoords else ewRoadCoords
end
local function crossingCoordsForAxis(axis: string): { number }
	return if axis == "NS" then ewRoadCoords else nsRoadCoords
end

--------------------------------------------------------------------------------
-- RIGID WELD HELPER (Uses classic Weld C0 so moving PrimaryPart.CFrame ALWAYS moves all children!)
--------------------------------------------------------------------------------
local function weldToPrimary(primary: BasePart, child: BasePart, offsetCF: CFrame): Weld
	child.Anchored = false
	child.Massless = true
	child.CFrame = primary.CFrame * offsetCF
	local w = Instance.new("Weld")
	w.Name = child.Name .. "_Weld"
	w.Part0 = primary
	w.Part1 = child
	w.C0 = offsetCF
	w.Parent = child
	return w
end

--------------------------------------------------------------------------------
-- 1. SYNCHRONIZED TRAFFIC LIGHT CYCLING (GREEN -> YELLOW -> RED)
--------------------------------------------------------------------------------
local nsPhase = "Green"
local ewPhase = "Red"
local phaseChangedAt = os.clock() -- R2-W3: crosswalk peds only step off the curb early in a red

local function applyTrafficLightVisuals(model: Instance, state: string)
	if model:GetAttribute("Destroyed") == true then
		return
	end
	model:SetAttribute("LightState", state)
	local red = model:FindFirstChild("RedLens") :: BasePart?
	local yellow = model:FindFirstChild("YellowLens") :: BasePart?
	local green = model:FindFirstChild("GreenLens") :: BasePart?

	if red then
		red.Material = if state == "Red" then Enum.Material.Neon else Enum.Material.SmoothPlastic
		red.Color = if state == "Red" then Color3.fromRGB(255, 50, 50) else Color3.fromRGB(95, 25, 25)
	end
	if yellow then
		yellow.Material = if state == "Yellow" then Enum.Material.Neon else Enum.Material.SmoothPlastic
		yellow.Color = if state == "Yellow" then Color3.fromRGB(255, 210, 40) else Color3.fromRGB(95, 80, 20)
	end
	if green then
		green.Material = if state == "Green" then Enum.Material.Neon else Enum.Material.SmoothPlastic
		green.Color = if state == "Green" then Color3.fromRGB(45, 255, 95) else Color3.fromRGB(20, 85, 35)
	end
end

local function updateAllTrafficLights()
	phaseChangedAt = os.clock()
	Workspace:SetAttribute("TrafficPhaseNS", nsPhase)
	Workspace:SetAttribute("TrafficPhaseEW", ewPhase)
	for _, light in ipairs(CollectionService:GetTagged("TrafficLight")) do
		local axis = (light:GetAttribute("TrafficAxis") :: string?) or "NS"
		applyTrafficLightVisuals(light, if axis == "NS" then nsPhase else ewPhase)
	end
end

task.spawn(function()
	while true do
		nsPhase, ewPhase = "Green", "Red"
		updateAllTrafficLights()
		task.wait(7.0)

		nsPhase, ewPhase = "Yellow", "Red"
		updateAllTrafficLights()
		task.wait(2.0)

		nsPhase, ewPhase = "Red", "Green"
		updateAllTrafficLights()
		task.wait(7.0)

		nsPhase, ewPhase = "Red", "Yellow"
		updateAllTrafficLights()
		task.wait(2.0)
	end
end)

--------------------------------------------------------------------------------
-- 2. AUTONOMOUS AI TRAFFIC VEHICLES (IRONHAVEN VEHICLES WITH RIGID WELDS)
--------------------------------------------------------------------------------
type AICar = {
	model: Model,
	primary: BasePart,
	surfaceAppearances: { SurfaceAppearance },
	doorParts: { BasePart },
	vehicleRole: string,
	axis: string, -- "NS" or "EW"
	dir: number, -- 1 or -1
	roadLine: number,
	posAlong: number,
	baseSpeed: number,
	currentSpeed: number,
	panicTimer: number,
	swerveAngle: number,
	lastDamageStage: number,
	smoothedY: number?,
	smoothedPitch: number,
	smashed: boolean,
	-- R4-A1: intersection turns (1.5 s yaw lerp) + taxi curb dwell
	turnSeed: number,
	turnT: number, -- 0 = not turning; (0, TURN_DURATION] while lerping
	turnFrom: CFrame,
	turnTo: CFrame,
	lastInter: number,
	pendingTurn: boolean,
	pendingAxis: string,
	pendingDir: number,
	pendingRoadLine: number,
	pendingPosAlong: number,
	curbPull: number, -- 0..1 extra toward the curb
	curbWait: number,
	curbPhase: string, -- "none" | "pull" | "wait" | "rejoin"
	nextCurb: number,
	isRouteBus: boolean,
}

local aiCars: { AICar } = {}

local VEHICLE_TYPES = {
	"YellowTaxi",
	"YellowTaxi",
	"SchoolBus",
	"Ambulance",
	"HolidayTruck",
	"CityTransitBus",
	"SportsCar",
	"DeliveryVan",
	"FuelTanker",
}

local SPORTS_CAR_COLORS = {
	Color3.fromRGB(168, 36, 44), -- Deep crimson metallic
	Color3.fromRGB(46, 86, 138), -- Steel cobalt metallic
	Color3.fromRGB(184, 94, 38), -- Burnt copper metallic
	Color3.fromRGB(40, 96, 68), -- Heritage racing green metallic
	Color3.fromRGB(92, 52, 108), -- Aubergine metallic
	Color3.fromRGB(142, 150, 162), -- Graphite silver metallic
	Color3.fromRGB(48, 58, 74), -- Midnight slate metallic
}

local DELIVERY_VAN_COLORS = {
	Color3.fromRGB(238, 242, 248), -- Fleet parcel ivory-white
	Color3.fromRGB(164, 182, 204), -- Metro courier steel-slate
	Color3.fromRGB(118, 158, 206), -- Express sky-blue
	Color3.fromRGB(148, 180, 166), -- Urban sage fleet
	Color3.fromRGB(216, 198, 168), -- Sandstone parcel
}

type SportsMeshVariant = {
	templateName: string,
	size: Vector3,
	tintWithPalette: boolean,
	fallbackColor: Color3,
}

local SPORTS_CAR_MESH_VARIANTS: { SportsMeshVariant } = {
	{
		templateName = "CarBody_Supercar",
		size = Vector3.new(6.0, 3.35, 10.6),
		tintWithPalette = false,
		fallbackColor = Color3.fromRGB(206, 42, 46),
	},
	{
		templateName = "CarBody_Sedan",
		size = Vector3.new(5.7, 3.95, 10.8),
		tintWithPalette = false,
		fallbackColor = Color3.fromRGB(48, 88, 148),
	},
	{
		templateName = "CarBody_Muscle",
		size = Vector3.new(5.8, 3.85, 10.0),
		tintWithPalette = true,
		fallbackColor = Color3.fromRGB(168, 36, 44),
	},
	{
		templateName = "CarBody_SUV",
		size = Vector3.new(5.7, 5.00, 9.6),
		tintWithPalette = false,
		fallbackColor = Color3.fromRGB(58, 72, 92),
	},
}

-- Tire-bottom clearance below Chassis center (Chassis sits at groundY + TRAFFIC_WHEEL_CLEARANCE)
local TRAFFIC_WHEEL_CLEARANCE = 1.745

local MeshTemplates: Instance? = ReplicatedStorage:FindFirstChild("WODMeshTemplates")

local function getMeshTemplate(templateName: string): MeshPart?
	if MeshTemplates == nil or MeshTemplates.Parent == nil then
		MeshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	end
	if MeshTemplates == nil then
		return nil
	end
	local found = MeshTemplates:FindFirstChild(templateName)
	if found and found:IsA("MeshPart") then
		return found
	end
	return nil
end

local function addWeldedCarPart(
	parentModel: Model,
	primary: BasePart,
	className: string,
	name: string,
	size: Vector3,
	offsetCF: CFrame,
	color: Color3,
	material: Enum.Material,
	transparency: number?,
	shape: Enum.PartType?
): BasePart
	local p = Instance.new(className) :: BasePart
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.Transparency = transparency or 0
	p.CanCollide = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape and p:IsA("Part") then
		p.Shape = shape
	end
	setTrafficGroup(p)
	p.Parent = parentModel
	weldToPrimary(primary, p, offsetCF)
	return p
end

type SurfaceLabelOpts = {
	pos: UDim2?,
	size: UDim2?,
	anchorPoint: Vector2?,
	maxTextSize: number?,
	minTextSize: number?,
	padX: number?,
	padY: number?,
	strokeTransparency: number?,
	bgColor: Color3?,
	bgTransparency: number?,
	font: Enum.Font?,
}

local function addSurfaceLabel(part: BasePart, text: string, textColor: Color3, face: Enum.NormalId, opts: SurfaceLabelOpts?)
	local cfg: SurfaceLabelOpts = opts or {}
	local sg = Instance.new("SurfaceGui")
	sg.Face = face
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 36
	sg.LightInfluence = 0.25
	sg.ClipsDescendants = true
	sg.Parent = part

	local frame = Instance.new("Frame")
	frame.AnchorPoint = cfg.anchorPoint or Vector2.new(0, 0)
	frame.Position = cfg.pos or UDim2.fromScale(0, 0)
	frame.Size = cfg.size or UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = cfg.bgColor or Color3.new(0, 0, 0)
	frame.BackgroundTransparency = cfg.bgTransparency or 1
	frame.BorderSizePixel = 0
	frame.ClipsDescendants = true
	frame.Parent = sg

	local pad = Instance.new("UIPadding")
	local px = cfg.padX or 0.06
	local py = cfg.padY or 0.08
	pad.PaddingLeft = UDim.new(px, 0)
	pad.PaddingRight = UDim.new(px, 0)
	pad.PaddingTop = UDim.new(py, 0)
	pad.PaddingBottom = UDim.new(py, 0)
	pad.Parent = frame

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.Text = text
	lbl.TextColor3 = textColor
	lbl.TextScaled = true
	lbl.TextWrapped = false
	lbl.TextXAlignment = Enum.TextXAlignment.Center
	lbl.TextYAlignment = Enum.TextYAlignment.Center
	lbl.Font = cfg.font or Enum.Font.GothamBlack
	lbl.TextStrokeTransparency = cfg.strokeTransparency or 0.65
	lbl.TextStrokeColor3 = Color3.fromRGB(16, 18, 22)
	lbl.Parent = frame

	if cfg.maxTextSize or cfg.minTextSize then
		local constraint = Instance.new("UITextSizeConstraint")
		if cfg.maxTextSize then
			constraint.MaxTextSize = cfg.maxTextSize
		end
		if cfg.minTextSize then
			constraint.MinTextSize = cfg.minTextSize
		end
		constraint.Parent = lbl
	end
end

local function buildTrafficVehicleByType(
	vehicleType: string,
	idx: number,
	initialCF: CFrame
): (Model, BasePart, { SurfaceAppearance }, { BasePart })
	local m = Instance.new("Model")
	m.Name = "AI_" .. vehicleType
	local cachedSurfaceAppearances: { SurfaceAppearance } = {}
	local cachedDoorParts: { BasePart } = {}

	local color = Color3.fromRGB(245, 192, 32)
	local chassisLen = 12.6
	local chassisWidth = 6.0
	local cashVal = 110
	local chaosPts = 75
	local breakThresh = 5
	local explosive = false
	local reqTier = 1

	if vehicleType == "YellowTaxi" then
		color = Color3.fromRGB(224, 172, 34) -- Grounded Ironhaven amber cab finish
		cashVal = 120
		reqTier = 1
	elseif vehicleType == "SchoolBus" then
		color = Color3.fromRGB(226, 166, 28) -- Fleet golden school bus yellow
		chassisLen = 18.8
		chassisWidth = 6.8
		cashVal = 420
		chaosPts = 240
		reqTier = 3
	elseif vehicleType == "Ambulance" then
		color = Color3.fromRGB(232, 236, 240) -- Fleet off-white enamel
		chassisLen = 14.8
		chassisWidth = 6.4
		cashVal = 300
		chaosPts = 180
		reqTier = 2
	elseif vehicleType == "HolidayTruck" then
		color = Color3.fromRGB(154, 34, 40) -- Rich burgundy-crimson freight paint
		chassisLen = 16.5
		chassisWidth = 6.5
		cashVal = 360
		chaosPts = 210
		reqTier = 2
	elseif vehicleType == "CityTransitBus" then
		color = Color3.fromRGB(44, 88, 146) -- Municipal steel blue transit paint
		chassisLen = 18.5
		chassisWidth = 6.8
		cashVal = 400
		chaosPts = 220
		reqTier = 3
	elseif vehicleType == "DeliveryVan" then
		color = Color3.fromRGB(222, 226, 232) -- Warm fleet silver-white
		chassisLen = 14.2
		chassisWidth = 6.2
		cashVal = 160
		chaosPts = 110
		reqTier = 1
	elseif vehicleType == "FuelTanker" then
		color = Color3.fromRGB(168, 42, 38) -- Industrial crimson cab
		chassisLen = 17.5
		chassisWidth = 6.6
		cashVal = 350
		chaosPts = 240
		explosive = true
		reqTier = 2
	else
		color = SPORTS_CAR_COLORS[(idx % #SPORTS_CAR_COLORS) + 1]
		cashVal = 150
		chaosPts = 95
		reqTier = 1
	end

	local function finalizeTrafficVehicleModel(
		chassisPart: BasePart
	): (Model, BasePart, { SurfaceAppearance }, { BasePart })
		m:SetAttribute("PropType", "TrafficCar")
		m:SetAttribute("DestructibleType", "TrafficCar")
		m:SetAttribute("VehicleArchetype", vehicleType)
		m:SetAttribute("IsDestructible", true)
		m:SetAttribute("RequiredTier", 1)
		m:SetAttribute("DamageStage", 0)
		m:SetAttribute("CashValue", cashVal)
		m:SetAttribute("CashReward", cashVal)
		m:SetAttribute("ChaosPoints", chaosPts)
		m:SetAttribute("BreakThreshold", breakThresh)
		m:SetAttribute("Explosive", explosive)
		CollectionService:AddTag(m, "AITrafficVehicle")
		CollectionService:AddTag(m, "Destructible")
		m.Parent = TrafficFolder
		local _ = reqTier
		return m, chassisPart, cachedSurfaceAppearances, cachedDoorParts
	end

	-- True 3D MeshPart vehicle shell path when ReplicatedStorage.WODMeshTemplates is present
	if MeshTemplates == nil or MeshTemplates.Parent == nil then
		MeshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	end
	if MeshTemplates ~= nil then
		local templateName = "CarBody_YellowTaxi"
		local meshSize = Vector3.new(5.4, 4.2, 11.2)
		local meshBottomAboveRoad = 0.0
		local shouldTint = false
		local meshColor = color
		local useSeparateAlloyWheels = false
		local wheelTemplateName = "Wheel_SportAlloy"
		local customWheelSize: Vector3? = nil

		if vehicleType == "YellowTaxi" then
			templateName = "CarBody_YellowTaxi"
			meshSize = Vector3.new(5.4, 4.2, 11.2)
		elseif vehicleType == "SportsCar" then
			local variant = SPORTS_CAR_MESH_VARIANTS[((idx - 1) % #SPORTS_CAR_MESH_VARIANTS) + 1]
			templateName = variant.templateName
			meshSize = variant.size
			shouldTint = variant.tintWithPalette
			if variant.tintWithPalette then
				local colorIdx = (math.floor((idx - 1) / #SPORTS_CAR_MESH_VARIANTS) % #SPORTS_CAR_COLORS) + 1
				meshColor = SPORTS_CAR_COLORS[colorIdx]
			else
				meshColor = variant.fallbackColor
			end
		elseif vehicleType == "Ambulance" then
			templateName = "CarBody_Ambulance"
			meshSize = Vector3.new(6.0, 6.2, 12.6)
		elseif vehicleType == "DeliveryVan" then
			if getMeshTemplate("CarBody_Van") ~= nil then
				templateName = "CarBody_Van"
				meshSize = Vector3.new(5.8, 5.6, 10.6)
				meshBottomAboveRoad = 0
				useSeparateAlloyWheels = true
			else
				templateName = "CarBody_HeavyTruck"
				meshSize = Vector3.new(6.4, 6.4, 12.8)
				useSeparateAlloyWheels = true
				wheelTemplateName = "Wheel_OffroadTreadTire"
				customWheelSize = Vector3.new(2.38, 2.38, 1.02)
			end
			shouldTint = true
			meshColor = DELIVERY_VAN_COLORS[((idx - 1) % #DELIVERY_VAN_COLORS) + 1]
		elseif vehicleType == "HolidayTruck" then
			templateName = "CarBody_HeavyTruck"
			meshSize = Vector3.new(6.8, 6.8, 13.6)
			shouldTint = true
			meshColor = Color3.fromRGB(168, 38, 46) -- Rich burgundy freight finish
			useSeparateAlloyWheels = true
			wheelTemplateName = "Wheel_OffroadTreadTire"
			customWheelSize = Vector3.new(2.48, 2.48, 1.06)
		elseif vehicleType == "FuelTanker" then
			templateName = "CarBody_HeavyTruck"
			meshSize = Vector3.new(6.2, 5.65, 13.6)
			shouldTint = true
			meshColor = Color3.fromRGB(178, 42, 38) -- Industrial crimson tanker cab
			useSeparateAlloyWheels = true
			wheelTemplateName = "Wheel_OffroadTreadTire"
			customWheelSize = Vector3.new(2.48, 2.48, 1.06)
		elseif vehicleType == "CityTransitBus" then
			templateName = "CarBody_CityBus"
			meshSize = Vector3.new(7.4, 7.8, 17.5)
		elseif vehicleType == "SchoolBus" then
			templateName = "CarBody_CityBus"
			meshSize = Vector3.new(7.4, 7.8, 17.5)
			shouldTint = true
			meshColor = Color3.fromRGB(235, 178, 38) -- Warm school-bus golden amber shuttle coach
			useSeparateAlloyWheels = true
			wheelTemplateName = "Wheel_SportAlloy"
			customWheelSize = Vector3.new(2.44, 2.44, 1.02)
		end

		local srcMesh = getMeshTemplate(templateName)
		if srcMesh ~= nil then
			local meshChassis = Instance.new("Part")
			meshChassis.Name = "Chassis"
			meshChassis.Size = Vector3.new(meshSize.X, 1.4, meshSize.Z)
			meshChassis.CFrame = initialCF
			meshChassis.Color = meshColor
			meshChassis.Material = Enum.Material.SmoothPlastic
			meshChassis.Transparency = 1
			meshChassis.Anchored = true
			meshChassis.CanCollide = false
			meshChassis.CanQuery = true
			meshChassis.CanTouch = true
			meshChassis.TopSurface = Enum.SurfaceType.Smooth
			meshChassis.BottomSurface = Enum.SurfaceType.Smooth
			setTrafficGroup(meshChassis)
			meshChassis.Parent = m
			m.PrimaryPart = meshChassis

			local bodyShell = srcMesh:Clone()
			bodyShell.Name = "VehicleBodyMesh"
			bodyShell.Size = meshSize
			bodyShell.Color = if shouldTint then meshColor else Color3.fromRGB(255, 255, 255)
			local existingSA = bodyShell:FindFirstChildOfClass("SurfaceAppearance")
			if shouldTint then
				bodyShell.Material = Enum.Material.SmoothPlastic
				bodyShell.Reflectance = 0.08
				local softTint = Color3.new(1, 1, 1):Lerp(meshColor, 0.80)
				if existingSA then
					pcall(function()
						(existingSA :: any).Color = softTint
					end)
					table.insert(cachedSurfaceAppearances, existingSA)
				end
			elseif existingSA then
				pcall(function()
					(existingSA :: any).Color = Color3.fromRGB(255, 255, 255)
				end)
				table.insert(cachedSurfaceAppearances, existingSA)
			end
			bodyShell.CanCollide = false
			bodyShell.Massless = true
			bodyShell.CastShadow = true
			setTrafficGroup(bodyShell)
			bodyShell.Parent = m
			local roadY = -TRAFFIC_WHEEL_CLEARANCE
			local bodyCenterY = roadY + meshBottomAboveRoad + meshSize.Y * 0.5
			weldToPrimary(meshChassis, bodyShell, CFrame.new(0, bodyCenterY, 0))

			local function addMeshTrim(
				className: string,
				partName: string,
				size: Vector3,
				offsetCF: CFrame,
				col: Color3,
				mat: Enum.Material,
				trans: number?,
				shape: Enum.PartType?,
				refl: number?
			): BasePart
				local p = addWeldedCarPart(m, meshChassis, className, partName, size, offsetCF, col, mat, trans, shape)
				p.CanCollide = false
				p.Massless = true
				p.CastShadow = false
				if refl then
					p.Reflectance = refl
				end
				return p
			end

			if useSeparateAlloyWheels then
				local wheelSrc = getMeshTemplate(wheelTemplateName) or getMeshTemplate("Wheel_SportAlloy")
				if wheelSrc ~= nil then
					local wheelSize = customWheelSize or Vector3.new(2.20, 2.20, 0.92)
					local wheelCenterY = roadY + wheelSize.Y * 0.5
					local wheelX = if vehicleType == "FuelTanker"
						then 3.12
						else (meshSize.X * 0.5 - 0.34)
					local wheelZF = -meshSize.Z * 0.30
					local wheelZR = meshSize.Z * 0.30
					local wheelSpecs = {
						{ Name = "WheelFL", X = -wheelX, Z = wheelZF, Yaw = math.rad(90) },
						{ Name = "WheelFR", X = wheelX, Z = wheelZF, Yaw = math.rad(-90) },
						{ Name = "WheelRL", X = -wheelX, Z = wheelZR, Yaw = math.rad(90) },
						{ Name = "WheelRR", X = wheelX, Z = wheelZR, Yaw = math.rad(-90) },
					}
					for _, ws in ipairs(wheelSpecs) do
						local wMesh = wheelSrc:Clone()
						wMesh.Name = ws.Name
						wMesh.Size = wheelSize
						wMesh.Color = Color3.fromRGB(255, 255, 255)
						wMesh.CanCollide = false
						wMesh.Massless = true
						wMesh.CastShadow = false
						local wSA = wMesh:FindFirstChildOfClass("SurfaceAppearance")
						if wSA then
							pcall(function()
								(wSA :: any).Color = Color3.fromRGB(255, 255, 255)
							end)
							table.insert(cachedSurfaceAppearances, wSA)
						end
						setTrafficGroup(wMesh)
						wMesh.Parent = m
						weldToPrimary(meshChassis, wMesh, CFrame.new(ws.X, wheelCenterY, ws.Z) * CFrame.Angles(0, ws.Yaw, 0))
					end
				end
			end

			-- Invisible forward headlamp anchor so VehicleClientController attaches ClientDuskBeam cleanly
			local lampName = if vehicleType == "CityTransitBus" then "BusHeadlightL" else "HeadlightL"
			local headlamp = addMeshTrim(
				"Part",
				lampName,
				Vector3.new(0.5, 0.3, 0.2),
				CFrame.new(-meshSize.X * 0.28, roadY + 1.45, -meshSize.Z * 0.5 + 0.08),
				Color3.fromRGB(246, 238, 214),
				Enum.Material.SmoothPlastic,
				1
			)
			local _ = headlamp

			if vehicleType == "Ambulance" then
				-- Subtle emergency red/white roof glow nested along the rescue lightbar
				local roofGlowY = roadY + meshSize.Y - 0.08
				local sirenRed = addMeshTrim(
					"Part",
					"SirenLightBarRed",
					Vector3.new(1.10, 0.16, 0.36),
					CFrame.new(-0.95, roofGlowY, -2.35),
					Color3.fromRGB(224, 38, 42),
					Enum.Material.Neon,
					0.24
				)
				local emergencyGlow = Instance.new("PointLight")
				emergencyGlow.Name = "RescueRoofGlow"
				emergencyGlow.Color = Color3.fromRGB(235, 58, 58)
				emergencyGlow.Brightness = 0.75
				emergencyGlow.Range = 9
				emergencyGlow.Shadows = false
				emergencyGlow.Parent = sirenRed

				addMeshTrim(
					"Part",
					"SirenLightBarWhite",
					Vector3.new(1.10, 0.16, 0.36),
					CFrame.new(0.95, roofGlowY, -2.35),
					Color3.fromRGB(238, 244, 250),
					Enum.Material.Neon,
					0.24
				)
			elseif vehicleType == "FuelTanker" then
				-- Pressurized Fuel Tank Trailer Drum superstructure mounted cleanly on the rear bed frame
				local tankZ = 2.58
				local tankLen = 8.46
				local tankDia = 6.12
				local tankY = roadY + 4.22
				local darkSteel = Color3.fromRGB(42, 48, 58)
				local brushedSilver = Color3.fromRGB(206, 214, 226)
				local bandSilver = Color3.fromRGB(154, 164, 178)
				local hazmatRed = Color3.fromRGB(198, 34, 36)

				addMeshTrim("Part", "FuelTankCradleBed", Vector3.new(6.58, 0.68, 8.36), CFrame.new(0, roadY + 1.98, tankZ), darkSteel, Enum.Material.Metal, 0, nil, 0.08)
				for sIdx, sz in ipairs({ -0.68, 5.84 }) do
					addMeshTrim("Part", "FuelTankSaddle_" .. tostring(sIdx), Vector3.new(6.52, 1.32, 0.68), CFrame.new(0, roadY + 2.56, sz), darkSteel, Enum.Material.Metal, 0, nil, 0.10)
				end

				local tankDrum = addMeshTrim(
					"Part",
					"PressurizedFuelTankDrum",
					Vector3.new(tankLen, tankDia, tankDia),
					CFrame.new(0, tankY, tankZ) * CFrame.Angles(0, math.rad(90), 0),
					brushedSilver,
					Enum.Material.Metal,
					0,
					Enum.PartType.Cylinder,
					0.34
				)
				local _ = tankDrum
				for rIdx, rz in ipairs({ -1.52, tankZ, 6.68 }) do
					addMeshTrim(
						"Part",
						"FuelTankHoopRing_" .. tostring(rIdx),
						Vector3.new(0.32, tankDia + 0.14, tankDia + 0.14),
						CFrame.new(0, tankY, rz) * CFrame.Angles(0, math.rad(90), 0),
						if rIdx == 2 then darkSteel else bandSilver,
						Enum.Material.Metal,
						0,
						Enum.PartType.Cylinder,
						0.24
					)
				end

				-- Upper safety catwalk strip + 3 top inspection dome valves
				addMeshTrim(
					"Part",
					"TankUpperCatwalk",
					Vector3.new(1.68, 0.14, 7.90),
					CFrame.new(0, tankY + tankDia * 0.5 + 0.06, tankZ),
					Color3.fromRGB(78, 86, 100),
					Enum.Material.DiamondPlate,
					0,
					nil,
					0.12
				)
				for _, sx in ipairs({ -0.88, 0.88 }) do
					addMeshTrim(
						"Part",
						if sx < 0 then "TankCatwalkRailL" else "TankCatwalkRailR",
						Vector3.new(0.10, 0.24, 7.82),
						CFrame.new(sx, tankY + tankDia * 0.5 + 0.18, tankZ),
						darkSteel,
						Enum.Material.Metal
					)
				end
				for vIdx, vz in ipairs({ 0.22, tankZ, 4.94 }) do
					addMeshTrim(
						"Part",
						"TankInspectionDome_" .. tostring(vIdx),
						Vector3.new(0.32, 1.06, 1.06),
						CFrame.new(0, tankY + tankDia * 0.5 + 0.20, vz) * CFrame.Angles(0, 0, math.rad(90)),
						bandSilver,
						Enum.Material.Metal,
						0,
						Enum.PartType.Cylinder,
						0.26
					)
					addMeshTrim(
						"Part",
						"TankDomeReliefValve_" .. tostring(vIdx),
						Vector3.new(0.24, 0.44, 0.44),
						CFrame.new(0, tankY + tankDia * 0.5 + 0.42, vz) * CFrame.Angles(0, 0, math.rad(90)),
						hazmatRed,
						Enum.Material.Metal,
						0,
						Enum.PartType.Cylinder,
						0.18
					)
				end

				-- Rear discharge manifold box, dual valve couplings & underride bumper
				addMeshTrim("Part", "RearDischargeManifold", Vector3.new(2.85, 1.42, 0.76), CFrame.new(0, roadY + 2.45, 6.94), darkSteel, Enum.Material.Metal, 0, nil, 0.12)
				for _, vx in ipairs({ -0.76, 0.76 }) do
					addMeshTrim(
						"Part",
						if vx < 0 then "ManifoldValveL" else "ManifoldValveR",
						Vector3.new(0.34, 0.46, 0.46),
						CFrame.new(vx, roadY + 2.45, 7.36) * CFrame.Angles(0, math.rad(90), 0),
						Color3.fromRGB(214, 174, 66),
						Enum.Material.Metal,
						0,
						Enum.PartType.Cylinder,
						0.28
					)
				end
				addMeshTrim("Part", "RearUnderrideGuard", Vector3.new(5.95, 0.30, 0.32), CFrame.new(0, roadY + 1.32, 7.04), darkSteel, Enum.Material.Metal)

				-- Crimson hazmat warning placards on flanks and rear bulkhead
				for _, sx in ipairs({ -1, 1 }) do
					local placard = addMeshTrim(
						"Part",
						if sx < 0 then "HazmatPlacardL" else "HazmatPlacardR",
						Vector3.new(0.12, 1.12, 4.10),
						CFrame.new(sx * (tankDia * 0.5 + 0.05), tankY, tankZ),
						hazmatRed,
						Enum.Material.SmoothPlastic
					)
					addSurfaceLabel(placard, "FLAMMABLE 1203", Color3.fromRGB(252, 238, 186), if sx < 0 then Enum.NormalId.Left else Enum.NormalId.Right, {
						maxTextSize = 22,
						minTextSize = 8,
						padX = 0.06,
						padY = 0.14,
						strokeTransparency = 0.75,
					})
				end
				local rearPlacard = addMeshTrim(
					"Part",
					"HazmatPlacardRear",
					Vector3.new(2.25, 0.94, 0.12),
					CFrame.new(0, tankY + 0.10, 6.86),
					hazmatRed,
					Enum.Material.SmoothPlastic
				)
				addSurfaceLabel(rearPlacard, "HAZMAT FUEL", Color3.fromRGB(252, 238, 186), Enum.NormalId.Back, {
					maxTextSize = 20,
					minTextSize = 8,
					padX = 0.08,
					padY = 0.16,
					strokeTransparency = 0.75,
				})
			elseif vehicleType == "HolidayTruck" then
				-- Commercial Freight Box Truck: ribbed cargo box cap/trim rails, aero wind deflector, chrome bull-bar & rear roll-up door latch frame
				local boxZ = 2.42
				local boxLen = 8.66
				local alumTrim = Color3.fromRGB(210, 218, 228)
				local goldBelt = Color3.fromRGB(214, 174, 68)
				local darkFrame = Color3.fromRGB(40, 46, 56)

				-- Aerodynamic cab-roof wind deflector fairing
				addMeshTrim(
					"WedgePart",
					"CabWindDeflector",
					Vector3.new(5.55, 1.32, 2.45),
					CFrame.new(0, roadY + 6.18, -3.12),
					meshColor,
					Enum.Material.Metal,
					0,
					nil,
					0.16
				)

				-- Sculpted 3D ribbed cargo freight box cap, cant-rails, vertical ribs & livery belt rails
				addMeshTrim("Part", "FreightBoxRoofCap", Vector3.new(6.62, 0.22, boxLen), CFrame.new(0, roadY + 6.90, boxZ), alumTrim, Enum.Material.Metal, 0, nil, 0.22)
				for _, sx in ipairs({ -1, 1 }) do
					local sideTag = if sx < 0 then "L" else "R"
					addMeshTrim("Part", "FreightCantRail" .. sideTag, Vector3.new(0.20, 0.28, boxLen + 0.08), CFrame.new(sx * 3.36, roadY + 6.78, boxZ), alumTrim, Enum.Material.Metal, 0, nil, 0.24)
					local belt = addMeshTrim("Part", "FreightBeltRail" .. sideTag, Vector3.new(0.14, 0.62, boxLen - 0.12), CFrame.new(sx * 3.43, roadY + 3.82, boxZ), goldBelt, Enum.Material.Metal, 0, nil, 0.22)
					addSurfaceLabel(belt, "IRONHAVEN FREIGHT", Color3.fromRGB(32, 22, 24), if sx < 0 then Enum.NormalId.Left else Enum.NormalId.Right, {
						maxTextSize = 20,
						minTextSize = 8,
						padX = 0.05,
						padY = 0.12,
						strokeTransparency = 0.88,
					})
					for rIdx = 1, 5 do
						local rz = -0.95 + (rIdx - 1) * 1.68
						addMeshTrim("Part", "FreightSideRib_" .. sideTag .. tostring(rIdx), Vector3.new(0.12, 3.80, 0.20), CFrame.new(sx * 3.41, roadY + 4.82, rz), alumTrim, Enum.Material.Metal, 0, nil, 0.18)
					end
				end

				-- Front chrome grille bull-bar
				addMeshTrim("Part", "FrontBullBarLower", Vector3.new(6.05, 0.26, 0.32), CFrame.new(0, roadY + 1.48, -6.94), alumTrim, Enum.Material.Metal, 0, nil, 0.42)
				addMeshTrim("Part", "FrontBullBarUpper", Vector3.new(5.65, 0.22, 0.28), CFrame.new(0, roadY + 2.24, -6.92), alumTrim, Enum.Material.Metal, 0, nil, 0.42)
				for _, sx in ipairs({ -1.62, 1.62 }) do
					addMeshTrim("Part", if sx < 0 then "FrontBullUprightL" else "FrontBullUprightR", Vector3.new(0.26, 1.32, 0.34), CFrame.new(sx, roadY + 1.84, -6.94), alumTrim, Enum.Material.Metal, 0, nil, 0.42)
				end

				-- Rear roll-up freight door latch frame
				addMeshTrim("Part", "RearDoorHeader", Vector3.new(6.28, 0.30, 0.22), CFrame.new(0, roadY + 6.58, 6.84), darkFrame, Enum.Material.Metal)
				for _, sx in ipairs({ -3.00, 3.00 }) do
					addMeshTrim("Part", if sx < 0 then "RearDoorJambL" else "RearDoorJambR", Vector3.new(0.28, 4.10, 0.22), CFrame.new(sx, roadY + 4.50, 6.84), darkFrame, Enum.Material.Metal)
				end
				addMeshTrim("Part", "RearRollUpShutter", Vector3.new(5.72, 3.82, 0.12), CFrame.new(0, roadY + 4.52, 6.82), Color3.fromRGB(196, 204, 214), Enum.Material.DiamondPlate, 0, nil, 0.14)
				addMeshTrim("Part", "RearDoorLatchBar", Vector3.new(0.16, 2.95, 0.16), CFrame.new(0, roadY + 4.45, 6.90), darkFrame, Enum.Material.Metal, 0, nil, 0.24)
				addMeshTrim("Part", "RearDoorLatchHandle", Vector3.new(0.86, 0.18, 0.20), CFrame.new(0.32, roadY + 3.36, 6.94), goldBelt, Enum.Material.Metal, 0, nil, 0.28)
			elseif vehicleType == "DeliveryVan" then
				-- Rooftop compact courier refrigeration/AC unit + crisp courier side livery belt stripe
				local acWhite = Color3.fromRGB(236, 240, 246)
				local courierOrange = Color3.fromRGB(232, 134, 38)
				local courierNavy = Color3.fromRGB(30, 52, 88)

				addMeshTrim("Part", "CourierRoofACPod", Vector3.new(3.10, 0.58, 2.50), CFrame.new(0, roadY + meshSize.Y + 0.25, -0.45), acWhite, Enum.Material.SmoothPlastic)
				addMeshTrim("WedgePart", "CourierRoofACNose", Vector3.new(3.04, 0.54, 0.85), CFrame.new(0, roadY + meshSize.Y + 0.23, -2.12), acWhite, Enum.Material.SmoothPlastic)
				for _, fx in ipairs({ -0.80, 0.80 }) do
					addMeshTrim(
						"Part",
						if fx < 0 then "CourierACFanL" else "CourierACFanR",
						Vector3.new(0.10, 0.94, 0.94),
						CFrame.new(fx, roadY + meshSize.Y + 0.56, -0.45) * CFrame.Angles(0, 0, math.rad(90)),
						Color3.fromRGB(38, 44, 54),
						Enum.Material.DiamondPlate,
						0,
						Enum.PartType.Cylinder
					)
				end

				local flankX = meshSize.X * 0.5 + 0.03
				for _, sx in ipairs({ -1, 1 }) do
					local tag = if sx < 0 then "L" else "R"
					local stripe = addMeshTrim(
						"Part",
						"CourierBeltStripe" .. tag,
						Vector3.new(0.08, 0.52, meshSize.Z * 0.72),
						CFrame.new(sx * flankX, roadY + 3.06, 0.85),
						courierOrange,
						Enum.Material.SmoothPlastic
					)
					addMeshTrim(
						"Part",
						"CourierSubStripe" .. tag,
						Vector3.new(0.08, 0.16, meshSize.Z * 0.72),
						CFrame.new(sx * flankX, roadY + 2.70, 0.85),
						courierNavy,
						Enum.Material.SmoothPlastic
					)
					addSurfaceLabel(stripe, "IRONHAVEN PARCEL", Color3.fromRGB(248, 250, 252), if sx < 0 then Enum.NormalId.Left else Enum.NormalId.Right, {
						maxTextSize = 20,
						minTextSize = 8,
						padX = 0.06,
						padY = 0.12,
						strokeTransparency = 0.78,
					})
				end
			elseif vehicleType == "SchoolBus" then
				-- Differentiate cleanly from municipal CityTransitBus: black steel safety rub-rails, overhead amber/red flasher visors, STOP paddle & white roof escape hatch
				local rubBlack = Color3.fromRGB(24, 26, 32)
				local flankX = meshSize.X * 0.5 + 0.03
				local halfBusZ = meshSize.Z * 0.5

				for _, sx in ipairs({ -1, 1 }) do
					local tag = if sx < 0 then "L" else "R"
					addMeshTrim("Part", "SchoolRubRailUpper" .. tag, Vector3.new(0.12, 0.24, 15.8), CFrame.new(sx * flankX, roadY + 3.74, 0.25), rubBlack, Enum.Material.Metal)
					addMeshTrim("Part", "SchoolRubRailLower" .. tag, Vector3.new(0.12, 0.24, 15.8), CFrame.new(sx * flankX, roadY + 2.46, 0.25), rubBlack, Enum.Material.Metal)
					local beltPlaque = addMeshTrim(
						"Part",
						"SchoolBeltPlaque" .. tag,
						Vector3.new(0.08, 0.84, 11.6),
						CFrame.new(sx * (flankX - 0.01), roadY + 3.10, 0.35),
						Color3.fromRGB(238, 180, 38),
						Enum.Material.SmoothPlastic
					)
					addSurfaceLabel(beltPlaque, "IRONHAVEN SCHOOL SHUTTLE", rubBlack, if sx < 0 then Enum.NormalId.Left else Enum.NormalId.Right, {
						maxTextSize = 22,
						minTextSize = 8,
						padX = 0.06,
						padY = 0.14,
						strokeTransparency = 0.92,
					})
				end

				-- Front & rear overhead amber & red warning flasher hood visors
				for _, sz in ipairs({ -1, 1 }) do
					local endTag = if sz < 0 then "Front" else "Rear"
					local zBase = sz * (halfBusZ + 0.04)
					addMeshTrim("Part", "SchoolFlasherVisor" .. endTag, Vector3.new(6.20, 0.54, 0.34), CFrame.new(0, roadY + 7.42, zBase), rubBlack, Enum.Material.Metal)
					for _, lx in ipairs({ -2.35, 2.35 }) do
						addMeshTrim(
							"Part",
							"SchoolFlasherRed_" .. endTag .. (if lx < 0 then "L" else "R"),
							Vector3.new(0.56, 0.34, 0.14),
							CFrame.new(lx, roadY + 7.38, zBase + sz * 0.14),
							Color3.fromRGB(232, 38, 42),
							Enum.Material.Neon
						)
					end
					for _, ax in ipairs({ -1.36, 1.36 }) do
						addMeshTrim(
							"Part",
							"SchoolFlasherAmber_" .. endTag .. (if ax < 0 then "L" else "R"),
							Vector3.new(0.56, 0.34, 0.14),
							CFrame.new(ax, roadY + 7.38, zBase + sz * 0.14),
							Color3.fromRGB(252, 184, 34),
							Enum.Material.Neon
						)
					end
				end

				-- Driver-side red STOP safety paddle sign
				addMeshTrim("Part", "SchoolStopHinge", Vector3.new(0.22, 0.42, 0.24), CFrame.new(-flankX - 0.06, roadY + 3.92, -5.25), rubBlack, Enum.Material.Metal)
				addMeshTrim("Part", "SchoolStopBorder", Vector3.new(0.08, 1.22, 1.22), CFrame.new(-flankX - 0.15, roadY + 3.92, -5.12), Color3.fromRGB(246, 248, 252), Enum.Material.SmoothPlastic)
				local stopPaddle = addMeshTrim("Part", "SchoolStopPaddle", Vector3.new(0.10, 1.10, 1.10), CFrame.new(-flankX - 0.16, roadY + 3.92, -5.12), Color3.fromRGB(208, 30, 34), Enum.Material.SmoothPlastic)
				for _, face in ipairs({ Enum.NormalId.Left, Enum.NormalId.Right }) do
					addSurfaceLabel(stopPaddle, "STOP", Color3.fromRGB(248, 248, 252), face, {
						maxTextSize = 20,
						minTextSize = 8,
						padX = 0.10,
						padY = 0.18,
						strokeTransparency = 0.72,
					})
				end

				-- White rooftop emergency escape hatch
				addMeshTrim("Part", "SchoolRoofHatchGasket", Vector3.new(2.50, 0.12, 2.50), CFrame.new(0, roadY + meshSize.Y + 0.04, 0.40), rubBlack, Enum.Material.Metal)
				addMeshTrim("Part", "SchoolRoofEscapeHatch", Vector3.new(2.34, 0.20, 2.34), CFrame.new(0, roadY + meshSize.Y + 0.14, 0.40), Color3.fromRGB(242, 245, 250), Enum.Material.SmoothPlastic)
				addMeshTrim("Part", "SchoolRoofHatchLatch", Vector3.new(0.96, 0.10, 0.20), CFrame.new(0, roadY + meshSize.Y + 0.26, 0.40), Color3.fromRGB(208, 34, 38), Enum.Material.Metal)
			elseif vehicleType == "CityTransitBus" then
				-- Curb-side boarding portal for setBusDoors (invisible while cruising, emerald glow when open at stops)
				local busDoor = addMeshTrim(
					"Part",
					"BusDoorR",
					Vector3.new(0.06, 3.2, 1.85),
					CFrame.new(meshSize.X * 0.5 + 0.02, roadY + 2.35, -5.2),
					Color3.fromRGB(28, 34, 46),
					Enum.Material.Glass,
					1
				)
				busDoor:SetAttribute("MeshDoor", true)
				table.insert(cachedDoorParts, busDoor)
			end

			return finalizeTrafficVehicleModel(meshChassis)
		end
	end

	-- Collision chassis: same size / position the AI lane logic expects. Invisible; the body kit draws the vehicle.
	local chassis = Instance.new("Part")
	chassis.Name = "Chassis"
	chassis.Size = Vector3.new(chassisWidth, 1.4, chassisLen)
	chassis.CFrame = initialCF
	chassis.Color = color
	chassis.Material = Enum.Material.SmoothPlastic
	chassis.Transparency = 1
	chassis.Anchored = true
	chassis.CanCollide = false
	chassis.CanQuery = true
	chassis.CanTouch = true
	chassis.TopSurface = Enum.SurfaceType.Smooth
	chassis.BottomSurface = Enum.SurfaceType.Smooth
	setTrafficGroup(chassis)
	chassis.Parent = m
	m.PrimaryPart = chassis

	local w = chassisWidth
	local halfZ = chassisLen * 0.5
	local halfW = w * 0.5
	local trimColor = Color3.fromRGB(30, 33, 39)
	local chromeColor = Color3.fromRGB(182, 189, 200)
	local glassColor = Color3.fromRGB(22, 30, 42)
	local rubberColor = Color3.fromRGB(36, 39, 44) -- Lifted dark rubber readable on wet overcast asphalt
	local headlightColor = Color3.fromRGB(246, 238, 214) -- Warm halogen lens
	local taillightColor = Color3.fromRGB(212, 36, 38) -- Deep brake lens
	local okRubber, rubberMat = pcall(function()
		return (Enum.Material :: any).Rubber
	end)
	local tireMaterial: Enum.Material = if okRubber and typeof(rubberMat) == "EnumItem" then rubberMat else Enum.Material.Plastic

	local function body(name: string, size: Vector3, offset: CFrame, col: Color3?, refl: number?): BasePart
		local p = addWeldedCarPart(m, chassis, "Part", name, size, offset, col or color, Enum.Material.Metal)
		p.Reflectance = refl or 0.14
		return p
	end
	local function bodyWedge(name: string, size: Vector3, offset: CFrame, col: Color3?, refl: number?): BasePart
		local p = addWeldedCarPart(m, chassis, "WedgePart", name, size, offset, col or color, Enum.Material.Metal)
		p.Reflectance = refl or 0.14
		return p
	end
	local function glass(name: string, size: Vector3, offset: CFrame, isWedge: boolean?): BasePart
		local p = addWeldedCarPart(m, chassis, if isWedge then "WedgePart" else "Part", name, size, offset, glassColor, Enum.Material.Glass, 0.22)
		p.Reflectance = 0.25
		return p
	end
	local function dark(name: string, size: Vector3, offset: CFrame, mat: Enum.Material?): BasePart
		local p = addWeldedCarPart(m, chassis, "Part", name, size, offset, trimColor, mat or Enum.Material.Metal)
		p.Reflectance = 0.06
		return p
	end
	local function chrome(name: string, size: Vector3, offset: CFrame, shape: Enum.PartType?): BasePart
		local p = addWeldedCarPart(m, chassis, "Part", name, size, offset, chromeColor, Enum.Material.Metal, 0, shape)
		p.Reflectance = 0.42
		return p
	end
	local function neon(name: string, size: Vector3, offset: CFrame, col: Color3): BasePart
		return addWeldedCarPart(m, chassis, "Part", name, size, offset, col, Enum.Material.Neon)
	end

	-- Shared lower body: floor tub + bumpers + rocker trim (chassis spans Y -0.7..0.7)
	local lowerBottom = -0.6
	local lowerTop = 0.7
	body("BodyLower", Vector3.new(w * 0.98, lowerTop - lowerBottom, chassisLen * 0.97), CFrame.new(0, (lowerTop + lowerBottom) * 0.5, 0), nil, 0.16)
	body("FrontBumper", Vector3.new(w * 1.01, 0.46, 0.52), CFrame.new(0, -0.32, -halfZ * 0.985 - 0.20), nil, 0.12)
	body("RearBumper", Vector3.new(w * 1.01, 0.46, 0.48), CFrame.new(0, -0.32, halfZ * 0.985 + 0.18), nil, 0.12)
	dark("FrontValance", Vector3.new(w * 0.96, 0.24, 0.48), CFrame.new(0, -0.60, -halfZ * 0.985 - 0.18), Enum.Material.Plastic)
	dark("RearValance", Vector3.new(w * 0.96, 0.24, 0.44), CFrame.new(0, -0.60, halfZ * 0.985 + 0.16), Enum.Material.Plastic)

	local isBoxVan = vehicleType == "DeliveryVan" or vehicleType == "Ambulance" or vehicleType == "HolidayTruck" or vehicleType == "FuelTanker"
	local isBus = vehicleType == "SchoolBus" or vehicleType == "CityTransitBus"

	if vehicleType == "CityTransitBus" then
		-- Municipal transit coach: refined steel-blue body, recessed dark window band, clean low-profile roof HVAC pods
		local coachH = 4.6
		local busCream = Color3.fromRGB(224, 228, 234)
		local busRoofPod = Color3.fromRGB(168, 174, 184)
		local coach = body("BusCoachBody", Vector3.new(w, coachH, chassisLen * 0.97), CFrame.new(0, lowerTop + coachH * 0.5, 0), nil, 0.14)
		glass("BusWindowBandL", Vector3.new(0.14, 1.85, chassisLen * 0.84), CFrame.new(-halfW + 0.01, lowerTop + 3.08, 0.4))
		glass("BusWindowBandR", Vector3.new(0.14, 1.85, chassisLen * 0.84), CFrame.new(halfW - 0.01, lowerTop + 3.08, 0.4))
		glass("BusWindshield", Vector3.new(w * 0.90, 2.45, 0.16), CFrame.new(0, lowerTop + 2.85, -halfZ * 0.97 - 0.02))
		glass("BusRearWindow", Vector3.new(w * 0.78, 1.45, 0.16), CFrame.new(0, lowerTop + 3.25, halfZ * 0.97 + 0.02))
		body("RoofCap", Vector3.new(w * 0.96, 0.22, chassisLen * 0.96), CFrame.new(0, lowerTop + coachH + 0.08, 0), busCream, 0.08)
		-- Sleek twin low-profile HVAC pods replacing awkward white side roof tubes
		body("BusRoofAC", Vector3.new(w * 0.54, 0.42, 3.8), CFrame.new(0, lowerTop + coachH + 0.34, 1.8), busRoofPod, 0.08)
		dark("BusRoofACFascia", Vector3.new(w * 0.50, 0.20, 0.20), CFrame.new(0, lowerTop + coachH + 0.34, -0.10), Enum.Material.DiamondPlate)
		dark("BusRoofGutterL", Vector3.new(0.18, 0.16, chassisLen * 0.95), CFrame.new(-halfW + 0.08, lowerTop + coachH + 0.04, 0), Enum.Material.Metal)
		dark("BusRoofGutterR", Vector3.new(0.18, 0.16, chassisLen * 0.95), CFrame.new(halfW - 0.08, lowerTop + coachH + 0.04, 0), Enum.Material.Metal)
		neon("DestinationSign", Vector3.new(w * 0.68, 0.46, 0.12), CFrame.new(0, lowerTop + 4.18, -halfZ * 0.97 - 0.06), Color3.fromRGB(228, 156, 42))
		-- Doors placed fore & aft of the center beltline so IRONHAVEN TRANSIT never collides with a door
		for _, dz in ipairs({ -halfZ * 0.68, halfZ * 0.62 }) do
			local procDoor = dark("BusDoorR", Vector3.new(0.10, 3.45, 2.05), CFrame.new(halfW + 0.03, lowerTop + 1.75, dz), Enum.Material.Glass)
			table.insert(cachedDoorParts, procDoor)
		end
		body("BusSkirtStripe", Vector3.new(w * 1.01, 0.38, chassisLen * 0.94), CFrame.new(0, 0.92, 0), busCream, 0.10)
		addSurfaceLabel(coach, "IRONHAVEN TRANSIT", Color3.fromRGB(238, 224, 158), Enum.NormalId.Left, {
			pos = UDim2.fromScale(0.20, 0.58),
			size = UDim2.fromScale(0.60, 0.21),
			maxTextSize = 26,
			minTextSize = 8,
			padX = 0.05,
			padY = 0.08,
			strokeTransparency = 0.72,
		})
		addSurfaceLabel(coach, "IRONHAVEN TRANSIT", Color3.fromRGB(238, 224, 158), Enum.NormalId.Right, {
			pos = UDim2.fromScale(0.24, 0.58),
			size = UDim2.fromScale(0.52, 0.21),
			maxTextSize = 26,
			minTextSize = 8,
			padX = 0.05,
			padY = 0.08,
			strokeTransparency = 0.72,
		})
		dark("BusMirrorL", Vector3.new(0.24, 0.68, 0.34), CFrame.new(-halfW - 0.26, lowerTop + 2.85, -halfZ * 0.88), Enum.Material.Metal)
		dark("BusMirrorR", Vector3.new(0.24, 0.68, 0.34), CFrame.new(halfW + 0.26, lowerTop + 2.85, -halfZ * 0.88), Enum.Material.Metal)
		neon("BusHeadlightL", Vector3.new(0.84, 0.32, 0.14), CFrame.new(-w * 0.32, 0.28, -halfZ * 0.985 - 0.08), headlightColor)
		neon("BusHeadlightR", Vector3.new(0.84, 0.32, 0.14), CFrame.new(w * 0.32, 0.28, -halfZ * 0.985 - 0.08), headlightColor)
		neon("BusTaillightL", Vector3.new(0.42, 1.05, 0.14), CFrame.new(-w * 0.40, lowerTop + 0.95, halfZ * 0.985 + 0.08), taillightColor)
		neon("BusTaillightR", Vector3.new(0.42, 1.05, 0.14), CFrame.new(w * 0.40, lowerTop + 0.95, halfZ * 0.985 + 0.08), taillightColor)
	elseif vehicleType == "SchoolBus" then
		-- Conventional golden school bus: hood nose, window band, thin black rub rails, clean beltline sign, front-mounted stop arm
		local hoodLen = 3.4
		local coachLen = chassisLen * 0.97 - hoodLen
		local coachZ = -halfZ * 0.97 + hoodLen + coachLen * 0.5
		local coachH = 4.4
		local coach = body("SchoolBusCoach", Vector3.new(w, coachH, coachLen), CFrame.new(0, lowerTop + coachH * 0.5, coachZ), nil, 0.12)
		body("SchoolBusHood", Vector3.new(w * 0.9, 1.2, hoodLen * 0.5), CFrame.new(0, lowerTop + 0.6, -halfZ * 0.97 + hoodLen * 0.75), nil, 0.14)
		bodyWedge("SchoolBusHoodNose", Vector3.new(w * 0.9, 1.2, hoodLen * 0.5), CFrame.new(0, lowerTop + 0.6, -halfZ * 0.97 + hoodLen * 0.25), nil, 0.14)
		glass("SchoolBusWindshield", Vector3.new(w * 0.9, 1.75, 0.16), CFrame.new(0, lowerTop + 2.6, coachZ - coachLen * 0.5 - 0.02))
		glass("SchoolBusWindowsL", Vector3.new(0.14, 1.48, coachLen * 0.84), CFrame.new(-halfW + 0.01, lowerTop + 2.9, coachZ + 0.2))
		glass("SchoolBusWindowsR", Vector3.new(0.14, 1.48, coachLen * 0.84), CFrame.new(halfW - 0.01, lowerTop + 2.9, coachZ + 0.2))
		glass("SchoolBusRearWindow", Vector3.new(w * 0.58, 1.28, 0.16), CFrame.new(0, lowerTop + 3.0, halfZ * 0.97 + 0.02))
		body("RoofCap", Vector3.new(w * 0.94, 0.24, coachLen + 0.04), CFrame.new(0, lowerTop + coachH + 0.08, coachZ), nil, 0.10)
		for _, sx in ipairs({ -1, 1 }) do
			addWeldedCarPart(
				m,
				chassis,
				"Part",
				if sx < 0 then "SchoolRoofFilletL" else "SchoolRoofFilletR",
				Vector3.new(coachLen + 0.02, 0.24, 0.24),
				CFrame.new(sx * (halfW - 0.14), lowerTop + coachH + 0.06, coachZ) * CFrame.Angles(0, math.rad(90), 0),
				color,
				Enum.Material.Metal,
				0,
				Enum.PartType.Cylinder
			)
		end
		-- Thin realistic rub rails bracketing a dedicated yellow beltline panel (Y 1.70..2.65)
		for _, ry in ipairs({ 0.90, 2.02 }) do
			dark("RubRail", Vector3.new(w + 0.10, 0.16, coachLen - 0.35), CFrame.new(0, lowerTop + ry, coachZ), Enum.Material.Plastic)
		end
		neon("StopFlasherRedL", Vector3.new(0.46, 0.34, 0.14), CFrame.new(-w * 0.30, lowerTop + coachH - 0.36, coachZ - coachLen * 0.5 - 0.08), Color3.fromRGB(224, 42, 42))
		neon("StopFlasherRedR", Vector3.new(0.46, 0.34, 0.14), CFrame.new(w * 0.30, lowerTop + coachH - 0.36, coachZ - coachLen * 0.5 - 0.08), Color3.fromRGB(224, 42, 42))
		-- Stop arm mounted strictly at the driver front corner pillar, completely clear of the beltline text
		local stopSign = addWeldedCarPart(m, chassis, "Part", "StopArm", Vector3.new(0.10, 0.96, 0.96), CFrame.new(-halfW - 0.16, lowerTop + 1.85, coachZ - coachLen * 0.45), Color3.fromRGB(192, 34, 34), Enum.Material.SmoothPlastic)
		addSurfaceLabel(stopSign, "STOP", Color3.fromRGB(246, 246, 248), Enum.NormalId.Left, {
			maxTextSize = 18,
			minTextSize = 8,
			padX = 0.12,
			padY = 0.18,
			strokeTransparency = 0.75,
		})
		addSurfaceLabel(coach, "IRONHAVEN SHUTTLE", Color3.fromRGB(24, 26, 30), Enum.NormalId.Left, {
			pos = UDim2.fromScale(0.19, 0.575),
			size = UDim2.fromScale(0.62, 0.18),
			maxTextSize = 24,
			minTextSize = 8,
			padX = 0.06,
			padY = 0.10,
			strokeTransparency = 0.92,
		})
		addSurfaceLabel(coach, "IRONHAVEN SHUTTLE", Color3.fromRGB(24, 26, 30), Enum.NormalId.Right, {
			pos = UDim2.fromScale(0.19, 0.575),
			size = UDim2.fromScale(0.62, 0.18),
			maxTextSize = 24,
			minTextSize = 8,
			padX = 0.06,
			padY = 0.10,
			strokeTransparency = 0.92,
		})
		neon("HeadlightL", Vector3.new(0.64, 0.42, 0.14), CFrame.new(-w * 0.32, 0.28, -halfZ * 0.985 - 0.08), headlightColor)
		neon("HeadlightR", Vector3.new(0.64, 0.42, 0.14), CFrame.new(w * 0.32, 0.28, -halfZ * 0.985 - 0.08), headlightColor)
		neon("TaillightL", Vector3.new(0.42, 0.42, 0.14), CFrame.new(-w * 0.38, lowerTop + 0.65, halfZ * 0.985 + 0.08), taillightColor)
		neon("TaillightR", Vector3.new(0.42, 0.42, 0.14), CFrame.new(w * 0.38, lowerTop + 0.65, halfZ * 0.985 + 0.08), taillightColor)
		chrome("Grille", Vector3.new(w * 0.48, 0.72, 0.14), CFrame.new(0, 0.34, -halfZ * 0.985 - 0.08))
	elseif isBoxVan then
		-- Cab-over / van front + cargo box (delivery, ambulance, holiday express, fuel tanker)
		local cabLen = 4.2
		local cabFrontZ = -halfZ * 0.97
		local cabZ = cabFrontZ + cabLen * 0.5
		local cabH = 2.4
		local hoodLen = 1.4
		local cabColor = if vehicleType == "FuelTanker" then Color3.fromRGB(168, 42, 38) else color
		body("Hood", Vector3.new(w * 0.92, 0.6, hoodLen), CFrame.new(0, lowerTop + 0.3, cabFrontZ + hoodLen * 0.5), cabColor)
		body("CabinSill", Vector3.new(w * 0.94, 0.6, cabLen - hoodLen), CFrame.new(0, lowerTop + 0.3, cabFrontZ + hoodLen + (cabLen - hoodLen) * 0.5), cabColor)
		local glassH = cabH - 0.6
		local glassY = lowerTop + 0.6 + glassH * 0.5
		local wsLen = 1.3
		glass("Windshield", Vector3.new(w * 0.86, glassH, wsLen), CFrame.new(0, glassY, cabFrontZ + hoodLen + wsLen * 0.5), true)
		glass("Cabin", Vector3.new(w * 0.86, glassH, cabLen - hoodLen - wsLen), CFrame.new(0, glassY, cabFrontZ + hoodLen + wsLen + (cabLen - hoodLen - wsLen) * 0.5))
		body("RoofCap", Vector3.new(w * 0.9, 0.2, cabLen - hoodLen - wsLen + 0.2), CFrame.new(0, lowerTop + cabH + 0.1, cabFrontZ + hoodLen + wsLen + (cabLen - hoodLen - wsLen) * 0.5), cabColor)
		dark("APillarL", Vector3.new(0.14, math.sqrt(glassH * glassH + wsLen * wsLen), 0.16), CFrame.new(-w * 0.43, glassY, cabFrontZ + hoodLen + wsLen * 0.5) * CFrame.Angles(math.atan2(wsLen, glassH), 0, 0), Enum.Material.Metal)
		dark("APillarR", Vector3.new(0.14, math.sqrt(glassH * glassH + wsLen * wsLen), 0.16), CFrame.new(w * 0.43, glassY, cabFrontZ + hoodLen + wsLen * 0.5) * CFrame.Angles(math.atan2(wsLen, glassH), 0, 0), Enum.Material.Metal)
		dark("SideMirrorL", Vector3.new(0.24, 0.52, 0.32), CFrame.new(-w * 0.5 - 0.24, glassY, cabFrontZ + hoodLen + 0.2), Enum.Material.Metal)
		dark("SideMirrorR", Vector3.new(0.24, 0.52, 0.32), CFrame.new(w * 0.5 + 0.24, glassY, cabFrontZ + hoodLen + 0.2), Enum.Material.Metal)
		neon("HeadlightL", Vector3.new(w * 0.2, 0.26, 0.14), CFrame.new(-w * 0.34, 0.28, -halfZ * 0.985 - 0.08), headlightColor)
		neon("HeadlightR", Vector3.new(w * 0.2, 0.26, 0.14), CFrame.new(w * 0.34, 0.28, -halfZ * 0.985 - 0.08), headlightColor)
		dark("Grille", Vector3.new(w * 0.42, 0.38, 0.14), CFrame.new(0, 0.3, -halfZ * 0.985 - 0.08), Enum.Material.DiamondPlate)
		neon("TaillightL", Vector3.new(0.36, 0.85, 0.14), CFrame.new(-w * 0.42, lowerTop + 0.8, halfZ * 0.985 + 0.08), taillightColor)
		neon("TaillightR", Vector3.new(0.36, 0.85, 0.14), CFrame.new(w * 0.42, lowerTop + 0.8, halfZ * 0.985 + 0.08), taillightColor)

		local boxFrontZ = cabFrontZ + cabLen + 0.3
		local boxLen = halfZ * 0.97 - boxFrontZ
		local boxZ = boxFrontZ + boxLen * 0.5
		if vehicleType == "FuelTanker" then
			local tank = addWeldedCarPart(m, chassis, "Part", "FuelTankCylinder", Vector3.new(boxLen - 0.4, 4.6, 4.6), CFrame.new(0, lowerTop + 2.5, boxZ) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(192, 198, 208), Enum.Material.Metal, 0, Enum.PartType.Cylinder)
			tank.Reflectance = 0.28
			dark("TankSaddleFront", Vector3.new(w * 0.9, 1.0, 0.6), CFrame.new(0, lowerTop + 0.5, boxFrontZ + 0.8), Enum.Material.Metal)
			dark("TankSaddleRear", Vector3.new(w * 0.9, 1.0, 0.6), CFrame.new(0, lowerTop + 0.5, boxFrontZ + boxLen - 0.8), Enum.Material.Metal)
			body("HazardStripe", Vector3.new(w * 0.18, 4.68, 0.52), CFrame.new(0, lowerTop + 2.5, boxZ) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(214, 162, 36), 0.10)
			dark("TankManhole", Vector3.new(1.2, 0.38, 1.2), CFrame.new(0, lowerTop + 4.9, boxZ), Enum.Material.Metal)
			addSurfaceLabel(tank, "FLAMMABLE FUEL", Color3.fromRGB(184, 34, 36), Enum.NormalId.Top, {
				pos = UDim2.fromScale(0.16, 0.22),
				size = UDim2.fromScale(0.68, 0.56),
				maxTextSize = 24,
				minTextSize = 8,
				padX = 0.08,
				padY = 0.12,
				strokeTransparency = 0.88,
			})
			dark("RearGuardBar", Vector3.new(w * 0.9, 0.3, 0.3), CFrame.new(0, -0.1, halfZ * 0.985 + 0.1), Enum.Material.Metal)
		else
			local boxH = if vehicleType == "Ambulance" then 4.4 elseif vehicleType == "HolidayTruck" then 4.8 else 4.2
			local boxColor = if vehicleType == "HolidayTruck" then Color3.fromRGB(150, 32, 38) else Color3.fromRGB(228, 232, 236)
			local box = body("CargoBox", Vector3.new(w + 0.14, boxH, boxLen), CFrame.new(0, lowerTop + boxH * 0.5, boxZ), boxColor, 0.12)
			body("CargoBoxRoof", Vector3.new(w - 0.14, 0.20, boxLen + 0.04), CFrame.new(0, lowerTop + boxH + 0.07, boxZ), boxColor, 0.08)
			for _, sx in ipairs({ -1, 1 }) do
				addWeldedCarPart(
					m,
					chassis,
					"Part",
					if sx < 0 then "CargoRoofFilletL" else "CargoRoofFilletR",
					Vector3.new(boxLen + 0.02, 0.22, 0.22),
					CFrame.new(sx * (halfW - 0.02), lowerTop + boxH + 0.05, boxZ) * CFrame.Angles(0, math.rad(90), 0),
					boxColor,
					Enum.Material.Metal,
					0,
					Enum.PartType.Cylinder
				)
			end
			dark("CargoRearDoorSeam", Vector3.new(0.08, boxH * 0.9, 0.08), CFrame.new(0, lowerTop + boxH * 0.5, halfZ * 0.97 + 0.04), Enum.Material.Plastic)
			dark("CargoDoorSeamL", Vector3.new(0.08, boxH * 0.85, 0.08), CFrame.new(-halfW - 0.09, lowerTop + boxH * 0.45, boxFrontZ + 0.8), Enum.Material.Plastic)
			dark("RearStepBumper", Vector3.new(w * 0.98, 0.3, 0.6), CFrame.new(0, -0.15, halfZ * 0.985 + 0.25), Enum.Material.DiamondPlate)
			if vehicleType == "Ambulance" then
				body("EmergencyStripeRed", Vector3.new(w + 0.24, 0.62, boxLen - 0.2), CFrame.new(0, lowerTop + 1.55, boxZ), Color3.fromRGB(192, 36, 40), 0.14)
				neon("SirenLightBarRed", Vector3.new(1.9, 0.28, 0.68), CFrame.new(-1.15, lowerTop + boxH + 0.28, boxFrontZ + 0.7), Color3.fromRGB(224, 38, 42))
				neon("SirenLightBarWhite", Vector3.new(1.9, 0.28, 0.68), CFrame.new(1.15, lowerTop + boxH + 0.28, boxFrontZ + 0.7), Color3.fromRGB(238, 244, 250))
				glass("AmbulanceSideWindow", Vector3.new(w + 0.22, 0.76, 1.55), CFrame.new(0, lowerTop + boxH - 0.95, boxZ + boxLen * 0.2))
				addSurfaceLabel(box, "+ IRONHAVEN RESCUE +", Color3.fromRGB(186, 30, 36), Enum.NormalId.Left, {
					pos = UDim2.fromScale(0.09, 0.34),
					size = UDim2.fromScale(0.82, 0.20),
					maxTextSize = 24,
					minTextSize = 8,
					padX = 0.05,
					padY = 0.08,
					strokeTransparency = 0.92,
				})
				addSurfaceLabel(box, "+ IRONHAVEN RESCUE +", Color3.fromRGB(186, 30, 36), Enum.NormalId.Right, {
					pos = UDim2.fromScale(0.09, 0.34),
					size = UDim2.fromScale(0.82, 0.20),
					maxTextSize = 24,
					minTextSize = 8,
					padX = 0.05,
					padY = 0.08,
					strokeTransparency = 0.92,
				})
			elseif vehicleType == "HolidayTruck" then
				body("GoldRibbonH", Vector3.new(w + 0.26, 0.56, boxLen - 0.3), CFrame.new(0, lowerTop + 1.9, boxZ), Color3.fromRGB(198, 158, 62), 0.26)
				body("GoldRibbonV", Vector3.new(0.62, boxH + 0.16, boxLen - 0.3), CFrame.new(0, lowerTop + boxH * 0.5, boxZ), Color3.fromRGB(198, 158, 62), 0.26)
				body("GreenGarlandRoof", Vector3.new(w + 0.28, 0.28, boxLen - 0.55), CFrame.new(0, lowerTop + boxH + 0.24, boxZ), Color3.fromRGB(40, 92, 58), 0.04)
				addSurfaceLabel(box, "IRONHAVEN EXPRESS", Color3.fromRGB(238, 212, 132), Enum.NormalId.Left, {
					pos = UDim2.fromScale(0.09, 0.14),
					size = UDim2.fromScale(0.82, 0.26),
					maxTextSize = 26,
					minTextSize = 8,
					padX = 0.05,
					padY = 0.08,
					strokeTransparency = 0.72,
				})
				addSurfaceLabel(box, "IRONHAVEN EXPRESS", Color3.fromRGB(238, 212, 132), Enum.NormalId.Right, {
					pos = UDim2.fromScale(0.09, 0.14),
					size = UDim2.fromScale(0.82, 0.26),
					maxTextSize = 26,
					minTextSize = 8,
					padX = 0.05,
					padY = 0.08,
					strokeTransparency = 0.72,
				})
			else
				body("AccentStripe", Vector3.new(w + 0.24, 0.50, boxLen - 0.2), CFrame.new(0, lowerTop + 1.45, boxZ), Color3.fromRGB(196, 112, 44), 0.12)
				dark("RollUpDoorRibs", Vector3.new(w * 0.9, boxH * 0.7, 0.08), CFrame.new(0, lowerTop + boxH * 0.5, halfZ * 0.97 + 0.08), Enum.Material.DiamondPlate)
				addSurfaceLabel(box, "IRONHAVEN PARCEL", Color3.fromRGB(38, 48, 66), Enum.NormalId.Left, {
					pos = UDim2.fromScale(0.09, 0.16),
					size = UDim2.fromScale(0.82, 0.28),
					maxTextSize = 26,
					minTextSize = 8,
					padX = 0.05,
					padY = 0.08,
					strokeTransparency = 0.92,
				})
				addSurfaceLabel(box, "IRONHAVEN PARCEL", Color3.fromRGB(38, 48, 66), Enum.NormalId.Right, {
					pos = UDim2.fromScale(0.09, 0.16),
					size = UDim2.fromScale(0.82, 0.28),
					maxTextSize = 26,
					minTextSize = 8,
					padX = 0.05,
					padY = 0.08,
					strokeTransparency = 0.92,
				})
			end
		end
	else
		-- Three-box sedan (taxi) or low coupe (sports car) with hood, raked glass, roof, pillars, trunk
		local isSports = vehicleType == "SportsCar"
		local bandH = if isSports then 0.42 else 0.55
		local bandY = lowerTop + bandH * 0.5
		local glassH = if isSports then 1.0 else 1.25
		local glassY = lowerTop + bandH + glassH * 0.5
		local cabLen = if isSports then 3.4 else 4.0
		local cabZ = if isSports then 0.3 else 0.1
		local cabFront = cabZ - cabLen * 0.5
		local cabRear = cabZ + cabLen * 0.5
		local wsLen = if isSports then 2.4 else 1.7
		local rwLen = if isSports then 2.6 else 1.7
		local cabW = w * 0.84
		local bodyFront = -halfZ * 0.985
		local bodyRear = halfZ * 0.985

		local hoodTotal = (cabFront - wsLen) - bodyFront
		local noseLen = hoodTotal * 0.5
		body("Hood", Vector3.new(w * 0.94, bandH, hoodTotal - noseLen), CFrame.new(0, bandY, bodyFront + noseLen + (hoodTotal - noseLen) * 0.5))
		bodyWedge("HoodNoseWedge", Vector3.new(w * 0.94, bandH, noseLen), CFrame.new(0, bandY, bodyFront + noseLen * 0.5))
		body("CabinSill", Vector3.new(w * 0.94, bandH, cabLen + wsLen + rwLen), CFrame.new(0, bandY, cabZ + (rwLen - wsLen) * 0.5))
		local trunkLen = bodyRear - (cabRear + rwLen)
		if trunkLen > 0.2 then
			body("TrunkDeck", Vector3.new(w * 0.94, bandH, trunkLen), CFrame.new(0, bandY, cabRear + rwLen + trunkLen * 0.5))
		end
		glass("Cabin", Vector3.new(cabW - 0.16, glassH, cabLen - 0.1), CFrame.new(0, glassY, cabZ))
		glass("Windshield", Vector3.new(cabW * 0.96, glassH, wsLen), CFrame.new(0, glassY, cabFront - wsLen * 0.5), true)
		glass("RearWindow", Vector3.new(cabW * 0.94, glassH, rwLen), CFrame.new(0, glassY, cabRear + rwLen * 0.5) * CFrame.Angles(0, math.rad(180), 0), true)
		local roofColor = if isSports then trimColor else color
		local roofY = lowerTop + bandH + glassH
		body("RoofCap", Vector3.new(cabW - 0.22, 0.22, cabLen + 0.12), CFrame.new(0, roofY - 0.06, cabZ), roofColor)
		local wsPillar = math.sqrt(glassH * glassH + wsLen * wsLen)
		local rwPillar = math.sqrt(glassH * glassH + rwLen * rwLen)
		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			-- Contoured cylindrical roof-edge fillets + inward-tapered door beltline shoulder wedges (zero 90-degree flat box look!)
			addWeldedCarPart(
				m,
				chassis,
				"Part",
				"RoofFillet" .. tag,
				Vector3.new(cabLen + 0.10, 0.30, 0.30),
				CFrame.new(sx * (cabW * 0.5 - 0.14), roofY - 0.12, cabZ) * CFrame.Angles(0, math.rad(90), 0),
				roofColor,
				Enum.Material.Metal,
				0,
				Enum.PartType.Cylinder
			)
			bodyWedge(
				"ShoulderChamfer" .. tag,
				Vector3.new(chassisLen * 0.86, bandH * 0.72, 0.30),
				CFrame.new(sx * (w * 0.455), bandY + bandH * 0.16, 0)
					* CFrame.Angles(0, if sx < 0 then math.rad(90) else math.rad(-90), 0)
			)
			-- Inward-canted side window glass & C-pillar
			glass(
				"SideGlassTaper" .. tag,
				Vector3.new(0.10, glassH * 0.96, cabLen - 0.22),
				CFrame.new(sx * (cabW * 0.485), glassY, cabZ) * CFrame.Angles(0, 0, math.rad(-sx * 9))
			)
			dark("APillar" .. tag, Vector3.new(0.13, wsPillar, 0.16), CFrame.new(sx * (cabW * 0.48 - 0.04), glassY, cabFront - wsLen * 0.5) * CFrame.Angles(math.atan2(wsLen, glassH), 0, math.rad(-sx * 7)), Enum.Material.Metal)
			dark("BPillar" .. tag, Vector3.new(0.11, glassH, 0.14), CFrame.new(sx * (cabW * 0.485), glassY, cabZ + 0.2) * CFrame.Angles(0, 0, math.rad(-sx * 8)), Enum.Material.Metal)
			dark("CPillar" .. tag, Vector3.new(0.14, rwPillar, 0.16), CFrame.new(sx * (cabW * 0.47 - 0.04), glassY, cabRear + rwLen * 0.5) * CFrame.Angles(-math.atan2(rwLen, glassH), 0, math.rad(-sx * 7)), Enum.Material.Metal)
			body("SideMirror" .. tag, Vector3.new(0.28, 0.24, 0.40), CFrame.new(sx * (w * 0.47 + 0.32), lowerTop + bandH + 0.24, cabFront - 0.15))
			dark("DoorSeam" .. tag, Vector3.new(0.06, 1.10, 0.06), CFrame.new(sx * (w * 0.49), 0.48, cabFront - 0.1), Enum.Material.Plastic)
			chrome("DoorHandle" .. tag, Vector3.new(0.08, 0.1, 0.48), CFrame.new(sx * (w * 0.49), lowerTop + bandH * 0.36, cabZ + 0.9))
			neon("Headlight" .. tag, Vector3.new(w * 0.2, 0.24, 0.14), CFrame.new(sx * (w * 0.33), 0.28, bodyFront - 0.08), headlightColor)
			neon("Taillight" .. tag, Vector3.new(w * 0.22, 0.22, 0.14), CFrame.new(sx * (w * 0.33), 0.30, bodyRear + 0.08), taillightColor)
			for _, wz in ipairs({ -(halfZ - 2.45), halfZ - 2.45 }) do
				body("FenderFlare" .. tag, Vector3.new(0.22, 0.22, 2.72), CFrame.new(sx * (halfW - 0.01), 0.54, wz), nil, 0.12)
			end
		end
		dark("Grille", Vector3.new(w * 0.4, 0.34, 0.14), CFrame.new(0, 0.28, bodyFront - 0.08), Enum.Material.DiamondPlate)
		chrome("GrilleTrim", Vector3.new(w * 0.44, 0.06, 0.12), CFrame.new(0, 0.48, bodyFront - 0.08))
		local plate = addWeldedCarPart(m, chassis, "Part", "LicensePlate", Vector3.new(1.4, 0.65, 0.1), CFrame.new(0, -0.1, bodyRear + 0.1), Color3.fromRGB(224, 194, 82), Enum.Material.SmoothPlastic)
		addSurfaceLabel(plate, string.format("IHV-%03d", (idx * 37) % 1000), Color3.fromRGB(22, 26, 34), Enum.NormalId.Back, {
			maxTextSize = 18,
			minTextSize = 8,
			padX = 0.08,
			padY = 0.14,
			strokeTransparency = 0.90,
		})
		chrome("Exhaust", Vector3.new(0.45, 0.3, 0.3), CFrame.new(w * 0.3, -0.5, bodyRear + 0.3) * CFrame.Angles(0, math.rad(90), 0), Enum.PartType.Cylinder)

		if vehicleType == "YellowTaxi" then
			neon("TaxiSign", Vector3.new(1.45, 0.34, 0.62), CFrame.new(0, lowerTop + bandH + glassH + 0.17, cabZ - 0.1), Color3.fromRGB(238, 194, 64))
			body("TaxiCheckerStripeL", Vector3.new(0.06, 0.22, chassisLen * 0.56), CFrame.new(-w * 0.49 - 0.01, 0.58, 0.0), Color3.fromRGB(30, 33, 39), 0.04)
			body("TaxiCheckerStripeR", Vector3.new(0.06, 0.22, chassisLen * 0.56), CFrame.new(w * 0.49 + 0.01, 0.58, 0.0), Color3.fromRGB(30, 33, 39), 0.04)
			local door = m:FindFirstChild("BodyLower") :: BasePart?
			if door then
				-- Strictly centered on the door panel between wheel arches (Z -2.2..2.2) and well below checker stripe / above rocker
				addSurfaceLabel(door, "METRO CAB", Color3.fromRGB(24, 26, 30), Enum.NormalId.Left, {
					pos = UDim2.fromScale(0.32, 0.26),
					size = UDim2.fromScale(0.36, 0.48),
					maxTextSize = 18,
					minTextSize = 8,
					padX = 0.06,
					padY = 0.08,
					strokeTransparency = 0.92,
				})
				addSurfaceLabel(door, "METRO CAB", Color3.fromRGB(24, 26, 30), Enum.NormalId.Right, {
					pos = UDim2.fromScale(0.32, 0.26),
					size = UDim2.fromScale(0.36, 0.48),
					maxTextSize = 18,
					minTextSize = 8,
					padX = 0.06,
					padY = 0.08,
					strokeTransparency = 0.92,
				})
			end
		elseif isSports then
			dark("RearSpoilerWing", Vector3.new(w * 0.9, 0.14, 0.92), CFrame.new(0, lowerTop + bandH + 0.72, bodyRear - 0.5) * CFrame.Angles(math.rad(-8), 0, 0), Enum.Material.Metal)
			dark("SpoilerStrutL", Vector3.new(0.14, 0.58, 0.36), CFrame.new(-w * 0.3, lowerTop + bandH + 0.35, bodyRear - 0.5), Enum.Material.Metal)
			dark("SpoilerStrutR", Vector3.new(0.14, 0.58, 0.36), CFrame.new(w * 0.3, lowerTop + bandH + 0.35, bodyRear - 0.5), Enum.Material.Metal)
			body("RacingStripe", Vector3.new(0.76, 0.04, chassisLen * 0.94), CFrame.new(0, lowerTop + bandH + 0.02, 0), Color3.fromRGB(224, 228, 234), 0.14)
			dark("SideSkirtL", Vector3.new(0.18, 0.26, chassisLen * 0.5), CFrame.new(-w * 0.49 - 0.05, -0.5, 0), Enum.Material.Plastic)
			dark("SideSkirtR", Vector3.new(0.18, 0.26, chassisLen * 0.5), CFrame.new(w * 0.49 + 0.05, -0.5, 0), Enum.Material.Plastic)
		end
	end

	if isBus or isBoxVan then
		-- Big vehicles get dark wheel-arch lips and side mirrors sized for trucks
		for _, sx in ipairs({ -1, 1 }) do
			for _, wz in ipairs({ -(halfZ - 2.45), halfZ - 2.45 }) do
				dark("ArchLip", Vector3.new(0.3, 0.14, 2.8), CFrame.new(sx * (halfW + 0.05), 0.76, wz), Enum.Material.SmoothPlastic)
			end
		end
	end

	-- 4 Contoured 3D Wheels: lifted rubber tire wall + recessed rotor + sleek thin alloy spokes + compact hubcap
	local wheelZ = halfZ - 2.45
	local wheelX = halfW - 0.08
	local wheelSpecs = {
		{ Name = "WheelFL", X = -wheelX, Z = -wheelZ },
		{ Name = "WheelFR", X = wheelX, Z = -wheelZ },
		{ Name = "WheelRL", X = -wheelX, Z = wheelZ },
		{ Name = "WheelRR", X = wheelX, Z = wheelZ },
	}
	for _, ws in ipairs(wheelSpecs) do
		local sideSign = if ws.X < 0 then -1 else 1
		local wOffset = CFrame.new(ws.X, -0.52, ws.Z)
		local tire = addWeldedCarPart(m, chassis, "Part", ws.Name, Vector3.new(1.05, 2.45, 2.45), wOffset, rubberColor, tireMaterial, 0, Enum.PartType.Cylinder)
		tire.Reflectance = 0
		tire.CastShadow = false
		local rotor = addWeldedCarPart(m, chassis, "Part", ws.Name .. "_BrakeDisc", Vector3.new(1.08, 1.50, 1.50), wOffset, Color3.fromRGB(46, 50, 58), Enum.Material.Metal, 0, Enum.PartType.Cylinder)
		rotor.Reflectance = 0.14
		rotor.CastShadow = false
		local spokeA = addWeldedCarPart(m, chassis, "Part", ws.Name .. "_SpokeA", Vector3.new(0.08, 1.38, 0.11), CFrame.new(ws.X + sideSign * 0.51, -0.52, ws.Z) * CFrame.Angles(math.rad(45), 0, 0), Color3.fromRGB(134, 142, 154), Enum.Material.Metal)
		spokeA.Reflectance = 0.28
		spokeA.CastShadow = false
		local spokeB = addWeldedCarPart(m, chassis, "Part", ws.Name .. "_SpokeB", Vector3.new(0.08, 0.11, 1.38), CFrame.new(ws.X + sideSign * 0.51, -0.52, ws.Z) * CFrame.Angles(math.rad(45), 0, 0), Color3.fromRGB(134, 142, 154), Enum.Material.Metal)
		spokeB.Reflectance = 0.28
		spokeB.CastShadow = false
		local cap = addWeldedCarPart(m, chassis, "Part", ws.Name .. "_Hubcap", Vector3.new(1.16, 0.44, 0.44), wOffset, Color3.fromRGB(112, 118, 130), Enum.Material.Metal, 0, Enum.PartType.Cylinder)
		cap.Reflectance = 0.34
		cap.CastShadow = false
	end

	return finalizeTrafficVehicleModel(chassis)
end

local CURB_EXTRA = 7.4 -- extra lateral to the parking/curb lane (travel lane is LANE_OFFSET=8)
local TURN_DURATION = 1.5
local TAXI_DWELL = 8.0
local TURN_CLEARANCE = 12.0
local GATE_ZS = { 140.0, 320.0, 500.0 } -- TierGate2/3/4 on Grand Central Ave (NS, roadLine 0)

local function gatedAvenueZone(posAlong: number): boolean
	for _, gz in ipairs(GATE_ZS) do
		if posAlong > gz - 30 and posAlong < gz + 12 then
			return true
		end
	end
	return false
end

-- Downward Ground-Raycast Pose Sampler for Traffic Cars:
-- Tire centers sit at local Y = -0.52 with vertical diameter 2.45 (radius 1.225),
-- so exact tire-bottom clearance below Chassis center is |-0.52| + 1.225 = 1.745 studs!
local TRAFFIC_HALF_WHEELBASE = 3.85

local trafficGroundRayParams = RaycastParams.new()
trafficGroundRayParams.FilterType = Enum.RaycastFilterType.Exclude
trafficGroundRayParams.IgnoreWater = true
local lastTrafficGroundFilterAt = 0

local function refreshTrafficGroundRayFilter()
	local now = os.clock()
	if now - lastTrafficGroundFilterAt < 0.85 then
		return
	end
	lastTrafficGroundFilterAt = now

	local excludeList: { Instance } = { AIFolder }
	for _, folderName in ipairs({
		"Vehicles",
		"PlayerVehicles",
		"PoliceUnits",
		"PoliceVehicles",
		"TrafficVehicles",
		"ParkedVehicles",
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
	trafficGroundRayParams.FilterDescendantsInstances = excludeList
end

local function isTrafficThinRoadMarking(inst: BasePart): boolean
	if inst.Size.Y > 0.38 then
		return false
	end
	local lname = string.lower(inst.Name)
	local isMarking = string.find(lname, "stripe", 1, true) ~= nil
		or string.find(lname, "crosswalk", 1, true) ~= nil
		or string.find(lname, "line", 1, true) ~= nil
		or string.find(lname, "lane", 1, true) ~= nil
		or string.find(lname, "dash", 1, true) ~= nil
		or string.find(lname, "mark", 1, true) ~= nil
		or string.find(lname, "manhole", 1, true) ~= nil
		or string.find(lname, "grate", 1, true) ~= nil
		or string.find(lname, "puddle", 1, true) ~= nil
		or string.find(lname, "snow", 1, true) ~= nil
		or string.find(lname, "frost", 1, true) ~= nil
		or string.find(lname, "ice", 1, true) ~= nil
		or string.find(lname, "overlay", 1, true) ~= nil
	if not isMarking then
		return false
	end
	local isStructural = string.find(lname, "road", 1, true) ~= nil
		or string.find(lname, "asphalt", 1, true) ~= nil
		or string.find(lname, "ground", 1, true) ~= nil
		or string.find(lname, "sidewalk", 1, true) ~= nil
		or string.find(lname, "plazafloor", 1, true) ~= nil
		or string.find(lname, "baseplate", 1, true) ~= nil
	if isStructural and math.min(inst.Size.X, inst.Size.Z) >= 20 then
		return false
	end
	return true
end

local function sampleTrafficGroundY(x: number, z: number): number
	local startY = 60.0
	for _ = 1, 5 do
		local hit = Workspace:Raycast(Vector3.new(x, startY, z), Vector3.new(0, -(startY + 25.0), 0), trafficGroundRayParams)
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
		local isSmallNonRoad = not isTerrain
			and inst:IsA("BasePart")
			and (
				not inst.CanCollide
				or isTrafficThinRoadMarking(inst)
				or (inst.Size.X < 9.0 and inst.Size.Z < 9.0 and inst.Size.Y > 1.2)
			)
		if isDestructibleProp or isSmallNonRoad then
			startY = hit.Position.Y - 0.12
			if startY <= -15.0 then
				break
			end
		else
			return hit.Position.Y
		end
	end
	return 0.16
end

local function buildTrafficGroundPose(nx: number, nz: number, yaw: number, car: AICar?, dt: number?): CFrame
	refreshTrafficGroundRayFilter()
	local fwdX = -math.sin(yaw)
	local fwdZ = -math.cos(yaw)
	local frontY = sampleTrafficGroundY(nx + fwdX * TRAFFIC_HALF_WHEELBASE, nz + fwdZ * TRAFFIC_HALF_WHEELBASE)
	local rearY = sampleTrafficGroundY(nx - fwdX * TRAFFIC_HALF_WHEELBASE, nz - fwdZ * TRAFFIC_HALF_WHEELBASE)
	local rawGroundY = 0.5 * (frontY + rearY)
	local dy = frontY - rearY
	-- Ignore < 0.10-stud road-stripe / seam micro-steps so cruising AI cars never pitch-jitter
	local rawPitch = if math.abs(dy) < 0.10
		then 0.0
		else math.clamp(math.atan2(dy, TRAFFIC_HALF_WHEELBASE * 2.0), -math.rad(22), math.rad(22))

	local groundY = rawGroundY
	local pitch = rawPitch
	if car ~= nil then
		if car.smoothedY == nil or dt == nil then
			car.smoothedY = rawGroundY
			car.smoothedPitch = rawPitch
		else
			local prevY = car.smoothedY :: number
			local yDiff = rawGroundY - prevY
			if math.abs(yDiff) > 12.0 then
				car.smoothedY = rawGroundY
				car.smoothedPitch = rawPitch
			else
				if math.abs(yDiff) >= 0.10 then
					car.smoothedY = prevY + yDiff * math.min(1, dt * 10.0)
				else
					car.smoothedY = prevY + yDiff * math.min(1, dt * 2.5)
				end
				car.smoothedPitch += (rawPitch - car.smoothedPitch) * math.min(1, dt * 9.0)
				if math.abs(car.smoothedPitch) < 0.001 then
					car.smoothedPitch = 0.0
				end
			end
			groundY = car.smoothedY :: number
			pitch = car.smoothedPitch
		end
	end

	local chassisY = groundY + TRAFFIC_WHEEL_CLEARANCE
	return CFrame.new(nx, chassisY, nz) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)
end

local function computeCarCFrame(car: AICar, dt: number?, previewOnly: boolean?): CFrame
	local laneShift = car.dir * (LANE_OFFSET + car.curbPull * CURB_EXTRA)
	local poseOwner: AICar? = if previewOnly == true then nil else car
	if car.axis == "NS" then
		local x = car.roadLine - laneShift
		local z = car.posAlong
		local yaw = (if car.dir > 0 then math.pi else 0) + car.swerveAngle
		return buildTrafficGroundPose(x, z, yaw, poseOwner, dt)
	else
		local z = car.roadLine + laneShift
		local x = car.posAlong
		local yaw = (if car.dir > 0 then -math.pi * 0.5 else math.pi * 0.5) + car.swerveAngle
		return buildTrafficGroundPose(x, z, yaw, poseOwner, dt)
	end
end

local function skipTutorialCorridor(car: AICar)
	if car.axis == "NS" then
		if math.abs(car.roadLine) <= HQ_SAFE_X and car.posAlong >= HQ_SAFE_Z_LO and car.posAlong <= HQ_SAFE_Z_HI then
			car.posAlong = if car.dir > 0 then (HQ_SAFE_Z_HI + 16) else (HQ_SAFE_Z_LO - 16)
			car.curbPhase = "none"
			car.curbPull = 0
			car.turnT = 0
			car.pendingTurn = false
			car.lastInter = math.huge
		end
	else
		if math.abs(car.posAlong) <= HQ_SAFE_X and car.roadLine >= HQ_SAFE_Z_LO and car.roadLine <= HQ_SAFE_Z_HI then
			car.posAlong = if car.dir > 0 then (HQ_SAFE_X + 16) else -(HQ_SAFE_X + 16)
			car.curbPhase = "none"
			car.curbPull = 0
			car.turnT = 0
			car.pendingTurn = false
			car.lastInter = math.huge
		end
	end
end

local function spawnTrafficCars(count: number)
	for i = 1, count do
		local vType = VEHICLE_TYPES[((i - 1) % #VEHICLE_TYPES) + 1]
		local axis = if i % 2 == 0 then "NS" else "EW"
		local dir = if (i % 4 < 2) then 1 else -1
		local lines = roadCoordsForAxis(axis)
		local roadLine = lines[((i - 1) % #lines) + 1]
		local posAlong = -CITY_LIMIT + ((i * 89) % (CITY_LIMIT * 2))

		local speedByRole = if vType == "SportsCar"
			then 44
			elseif vType == "CityTransitBus" or vType == "FuelTanker" then 28
			else 34

		local dummyCar: AICar = {
			model = nil :: any,
			primary = nil :: any,
			surfaceAppearances = {},
			doorParts = {},
			vehicleRole = vType,
			axis = axis,
			dir = dir,
			roadLine = roadLine,
			posAlong = posAlong,
			baseSpeed = speedByRole + (i % 4) * 2,
			currentSpeed = speedByRole,
			panicTimer = 0,
			swerveAngle = 0,
			lastDamageStage = 0,
			smoothedY = nil,
			smoothedPitch = 0,
			smashed = false,
			turnSeed = i,
			turnT = 0,
			turnFrom = CFrame.new(),
			turnTo = CFrame.new(),
			lastInter = math.huge,
			pendingTurn = false,
			pendingAxis = axis,
			pendingDir = dir,
			pendingRoadLine = roadLine,
			pendingPosAlong = posAlong,
			curbPull = 0,
			curbWait = 0,
			curbPhase = "none",
			nextCurb = posAlong + dir * BLOCK_SIZE * (2 + (i % 2)),
			isRouteBus = false,
		}
		skipTutorialCorridor(dummyCar)
		dummyCar.nextCurb = dummyCar.posAlong + dummyCar.dir * BLOCK_SIZE * (2 + (i % 2))
		local initialCF = computeCarCFrame(dummyCar)
		local model, primary, cachedSAs, cachedDoors = buildTrafficVehicleByType(vType, i, initialCF)
		dummyCar.model = model
		dummyCar.primary = primary
		dummyCar.surfaceAppearances = cachedSAs
		dummyCar.doorParts = cachedDoors

		primary.Touched:Connect(function(hit: BasePart)
			if not hit.Anchored and hit.AssemblyLinearVelocity.Magnitude > 18 and not hit:IsDescendantOf(model) then
				dummyCar.panicTimer = 4.5
				dummyCar.swerveAngle = 0
			end
		end)

		table.insert(aiCars, dummyCar)
		if i % 16 == 0 then
			task.wait()
		end
	end
end

local trafficRayParams = RaycastParams.new()
trafficRayParams.FilterType = Enum.RaycastFilterType.Exclude
trafficRayParams.IgnoreWater = true
trafficRayParams.RespectCanCollide = true

local FORWARD_CHECK_DIST = 32.0 -- cruising follow distance (~2 car lengths bumper to bumper)
local MIN_STOP_GAP = 8.0 -- bumper gap kept behind a *moving* lead car
local QUEUE_STOP_GAP = 3.0 -- R2-W3: bumper gap behind a *stopped* lead car so queues bunch at a red
local CAR_HALF_LENGTH = 8.0 -- centre-to-bumper for the gap maths (bodies are 14-19 studs)

-- Cars grouped by lane (axis/roadLine/dir) each frame so spacing checks are O(lane) instead of O(all cars).
local laneBuckets: { [string]: { AICar } } = {}
local function laneKey(car: AICar): string
	return car.axis .. ":" .. tostring(car.roadLine) .. ":" .. tostring(car.dir)
end
local function rebuildLaneBuckets()
	table.clear(laneBuckets)
	for _, car in ipairs(aiCars) do
		-- Dwelling taxis/buses sit in the curb lane so they must not read as a lead car in the travel lane.
		-- Closed tier-gate barriers are never in these buckets (spacing is AI-car only; no raycasts).
		if not car.smashed and car.curbPhase ~= "wait" then
			local key = laneKey(car)
			local bucket = laneBuckets[key]
			if not bucket then
				bucket = {}
				laneBuckets[key] = bucket
			end
			table.insert(bucket, car)
		end
	end
end

local function computeForwardSpacingFactor(car: AICar, playerRoots: { BasePart }): number
	local cf = car.primary.CFrame
	local forwardVec = cf.LookVector
	local rightVec = cf.RightVector
	local frontBumperPos = cf.Position + forwardVec * 6.5 + Vector3.new(0, 0.35, 0)

	local minGap = FORWARD_CHECK_DIST
	local leadStopped = false
	for _, other in ipairs(laneBuckets[laneKey(car)] or {}) do
		if other ~= car then
			local centerGap = (other.posAlong - car.posAlong) * car.dir
			if centerGap > 0 then
				local bumperGap = math.max(0, centerGap - CAR_HALF_LENGTH * 2)
				if bumperGap < minGap then
					minGap = bumperGap
					leadStopped = other.currentSpeed < 2.0
				end
			end
		end
	end
	-- R2-W3: behind a stopped car (red light / jam) close up to a tight queue gap instead of the cruising gap.
	local stopGap = if leadStopped then QUEUE_STOP_GAP else MIN_STOP_GAP

	for _, root in ipairs(playerRoots) do
		local rel = root.Position - frontBumperPos
		local flatRel = Vector3.new(rel.X, 0, rel.Z)
		local forwardDist = flatRel:Dot(forwardVec)
		local lateralDist = math.abs(flatRel:Dot(rightVec))
		if forwardDist > -3.0 and forwardDist < FORWARD_CHECK_DIST and lateralDist < 5.8 then
			local effGap = math.max(0, forwardDist - 4.5)
			if effGap < minGap then
				minGap = effGap
			end
		end
	end

	if minGap <= stopGap then
		return 0
	elseif minGap < FORWARD_CHECK_DIST then
		return math.clamp((minGap - stopGap) / (FORWARD_CHECK_DIST - stopGap), 0, 1)
	end
	return 1.0
end

-- R2-W3: speed cap imposed by the next signal on this car's axis. Cars brake on a smooth curve to a stop
-- line just before the crosswalk (STOP_LINE studs from the intersection centre) instead of freezing anywhere
-- inside a 18..40 window, so the first car sits at the line and the rest queue up behind it.
local STOP_LINE = 26.0 -- half road 19 + crosswalk bars at 21.2 (+/-0.8) + a car nose
local RED_BRAKE_DECEL = 16.0 -- studs/s^2 used for the braking curve
local function redLightSpeedCap(car: AICar): number
	if car.panicTimer > 0 then
		return math.huge
	end
	local phase = if car.axis == "NS" then nsPhase else ewPhase
	if phase == "Green" then
		return math.huge
	end
	for _, interCoord in ipairs(crossingCoordsForAxis(car.axis)) do
		local distToLine = (interCoord - car.posAlong) * car.dir - STOP_LINE
		if distToLine > -2.0 and distToLine < 60 then
			if phase == "Yellow" and distToLine < 14 then
				return math.huge -- too close to stop on yellow: clear the box
			end
			if distToLine <= 1.0 then
				return 0
			end
			return math.sqrt(2 * RED_BRAKE_DECEL * distToLine)
		end
	end
	return math.huge
end

--------------------------------------------------------------------------------
-- R4-A1: intersection turns (25% of cars, 1.5 s yaw lerp, >=12 studs free) + taxi curb stops
--------------------------------------------------------------------------------
local function laneClearAt(axis: string, roadLine: number, dir: number, posAlong: number, need: number): boolean
	local key = axis .. ":" .. tostring(roadLine) .. ":" .. tostring(dir)
	for _, other in ipairs(laneBuckets[key] or {}) do
		if math.abs(other.posAlong - posAlong) < need then
			return false
		end
	end
	return true
end

local function nextIntersectionAhead(car: AICar): (number?, number)
	local best: number? = nil
	local bestDist = math.huge
	for _, interCoord in ipairs(crossingCoordsForAxis(car.axis)) do
		local dist = (interCoord - car.posAlong) * car.dir
		if dist > -2 and dist < 22 and dist < bestDist then
			bestDist = dist
			best = interCoord
		end
	end
	return best, bestDist
end

-- Turning onto Grand Central Ave (NS, x=0) just south of a closed arch would put the car on the gate
-- stop line. Traffic group passes the barrier, but we never queue there.
local function turnWouldHitGate(newAxis: string, newRoadLine: number, newDir: number, newPosAlong: number): boolean
	if newAxis ~= "NS" or newRoadLine ~= 0 then
		return false
	end
	local lookAhead = newPosAlong + newDir * 50
	local lo = math.min(newPosAlong, lookAhead)
	local hi = math.max(newPosAlong, lookAhead)
	for _, gz in ipairs(GATE_ZS) do
		if gz >= lo and gz <= hi then
			return true
		end
	end
	return false
end

local function turnWouldEnterHQCorridor(newAxis: string, newRoadLine: number, newDir: number, newPosAlong: number): boolean
	local nextAlong = newPosAlong + newDir * 24
	local lo = math.min(newPosAlong, nextAlong)
	local hi = math.max(newPosAlong, nextAlong)
	if newAxis == "NS" then
		return math.abs(newRoadLine) <= HQ_SAFE_X and hi >= HQ_SAFE_Z_LO and lo <= HQ_SAFE_Z_HI
	else
		return newRoadLine >= HQ_SAFE_Z_LO and newRoadLine <= HQ_SAFE_Z_HI and hi >= -HQ_SAFE_X and lo <= HQ_SAFE_X
	end
end

local function straightWouldEnterHQCorridor(car: AICar, interCoord: number): boolean
	local nextAlong = interCoord + car.dir * 24
	local lo = math.min(interCoord, nextAlong)
	local hi = math.max(interCoord, nextAlong)
	if car.axis == "NS" then
		return math.abs(car.roadLine) <= HQ_SAFE_X and hi >= HQ_SAFE_Z_LO and lo <= HQ_SAFE_Z_HI
	else
		return car.roadLine >= HQ_SAFE_Z_LO and car.roadLine <= HQ_SAFE_Z_HI and hi >= -HQ_SAFE_X and lo <= HQ_SAFE_X
	end
end

local function tryPlanTurn(car: AICar, interCoord: number): boolean
	if car.isRouteBus or car.smashed or car.curbPhase ~= "none" or car.panicTimer > 0 then
		return false
	end
	local mustDivertFromHQ = straightWouldEnterHQCorridor(car, interCoord)
	if not mustDivertFromHQ and car.turnSeed % 4 ~= 0 then
		return false -- 25% of AI cars (100% divert attempt at HQ boundary intersections!)
	end
	local leftDir = if car.axis == "NS" then -car.dir else car.dir
	local candidates = { leftDir, -leftDir }
	for _, newDir in ipairs(candidates) do
		local newAxis = if car.axis == "NS" then "EW" else "NS"
		local newRoadLine = interCoord
		local newPosAlong = car.roadLine
		if not turnWouldHitGate(newAxis, newRoadLine, newDir, newPosAlong)
			and not turnWouldEnterHQCorridor(newAxis, newRoadLine, newDir, newPosAlong)
		then
			if laneClearAt(newAxis, newRoadLine, newDir, newPosAlong, TURN_CLEARANCE) then
				car.pendingTurn = true
				car.pendingAxis = newAxis
				car.pendingDir = newDir
				car.pendingRoadLine = newRoadLine
				car.pendingPosAlong = newPosAlong
				return true
			end
		end
	end
	return false
end

local function beginTurn(car: AICar)
	car.turnFrom = car.primary.CFrame
	car.axis = car.pendingAxis
	car.dir = car.pendingDir
	car.roadLine = car.pendingRoadLine
	car.posAlong = car.pendingPosAlong
	car.currentSpeed = math.min(car.currentSpeed, 12)
	car.turnTo = computeCarCFrame(car, nil, true)
	car.turnT = 0.001
	car.pendingTurn = false
end

local function updateTurn(car: AICar, dt: number): boolean
	if car.turnT <= 0 then
		return false
	end
	car.turnT = math.min(TURN_DURATION, car.turnT + dt)
	local alpha = math.clamp(car.turnT / TURN_DURATION, 0, 1)
	local smooth = alpha * alpha * (3 - 2 * alpha)
	local lerped = car.turnFrom:Lerp(car.turnTo, smooth)
	local look = lerped.LookVector
	local yaw = math.atan2(-look.X, -look.Z)
	car.primary.CFrame = buildTrafficGroundPose(lerped.Position.X, lerped.Position.Z, yaw, car, dt)
	if car.turnT >= TURN_DURATION then
		car.turnT = 0
		car.primary.CFrame = computeCarCFrame(car, dt)
	end
	return true
end

local function updateTaxiCurb(car: AICar, dt: number)
	if car.vehicleRole ~= "YellowTaxi" or car.isRouteBus or car.smashed then
		return
	end
	if car.axis == "NS" and car.roadLine == 0 and gatedAvenueZone(car.posAlong) then
		return -- never dwell against a closed arch
	end
	if car.curbPhase == "none" then
		local dist = (car.nextCurb - car.posAlong) * car.dir
		if dist > -4 and dist < 8 then
			car.curbPhase = "pull"
			car.curbWait = 1.2
		end
	elseif car.curbPhase == "pull" then
		car.curbPull = math.min(1, car.curbPull + dt / 1.2)
		car.currentSpeed = math.max(4, car.currentSpeed * (1 - dt * 3))
		if car.curbPull >= 1 then
			car.curbPhase = "wait"
			car.curbWait = TAXI_DWELL
			car.currentSpeed = 0
		end
	elseif car.curbPhase == "wait" then
		car.currentSpeed = 0
		car.curbWait -= dt
		if car.curbWait <= 0 then
			car.curbPhase = "rejoin"
		end
	elseif car.curbPhase == "rejoin" then
		car.curbPull = math.max(0, car.curbPull - dt / 1.2)
		if car.curbPull <= 0 then
			car.curbPhase = "none"
			car.nextCurb = car.posAlong + car.dir * BLOCK_SIZE * (2 + (car.turnSeed % 2))
		end
	end
end

--------------------------------------------------------------------------------
-- R4-A2: one CityBus looping Grand Central Ave, 6 tagged CityBusStop shelters, 8 s dwell
--------------------------------------------------------------------------------
type CityBusRoute = {
	car: AICar,
	stopAlong: { number },
	stopPos: { Vector3 },
	stopIndex: number,
	dwellLeft: number,
	doorParts: { BasePart },
	boarded: { any },
}

local cityBusRoute: CityBusRoute? = nil
local BUS_DWELL = 8.0
-- Forward decls: boarding + pathfinding run after pedestrians exist; these are assigned below.
local aiPeds: { any }
local pedCross: { [any]: any }
local pickNextCrossing: (any, any) -> ()

local function setBusDoors(route: CityBusRoute, open: boolean)
	for _, p in ipairs(route.doorParts) do
		if p:GetAttribute("MeshDoor") == true then
			p.Material = if open then Enum.Material.Neon else Enum.Material.Glass
			p.Color = if open then Color3.fromRGB(80, 255, 180) else Color3.fromRGB(28, 34, 46)
			p.Transparency = if open then 0.25 else 1
		else
			p.Material = Enum.Material.Neon
			p.Color = if open then Color3.fromRGB(80, 255, 180) else Color3.fromRGB(28, 34, 46)
			p.Transparency = if open then 0.15 else 0.35
		end
	end
end

local function hidePedOnBus(ped: any)
	ped.model:SetAttribute("OnCityBus", true)
	ped.root.CFrame = CFrame.new(0, -250, 0)
end

local function dropPedAtStop(ped: any, along: number)
	ped.axis = "NS"
	ped.dir = if math.random() < 0.5 then 1 else -1
	ped.roadLine = 0
	ped.side = -1
	local rawPos = Vector3.new(ped.roadLine + ped.side * (SIDEWALK_OFFSET + ped.lateral), ped.baseGroundY, along)
	local safePos, safeAlong = clampPedOutsideBuildings(rawPos, ped.axis, ped.roadLine, ped.side)
	ped.posAlong = safeAlong
	ped.leapOffset = Vector3.zero
	ped.invasionMood = "Calm"
	ped.invasionTimer = 0
	ped.fleeElapsed = 0
	ped.root.CFrame = CFrame.new(safePos)
	ped.model:SetAttribute("InvasionMood", "Calm")
	ped.model:SetAttribute("OnCityBus", nil)
	local cs = pedCross[ped]
	if cs then
		pickNextCrossing(ped, cs)
	end
end

local function gatherBusStops(): ({ number }, { Vector3 })
	local alongs: { number } = {}
	local positions: { Vector3 } = {}
	local tagged = CollectionService:GetTagged("CityBusStop")
	for _, inst in ipairs(tagged) do
		local pos: Vector3? = nil
		if inst:IsA("Model") then
			local pp = (inst :: Model).PrimaryPart
			pos = if pp then pp.Position else inst:GetPivot().Position
		elseif inst:IsA("BasePart") then
			pos = (inst :: BasePart).Position
		end
		if pos and math.abs(pos.X) < 55 and (pos.Z < (HQ_SAFE_Z_LO - 14) or pos.Z > (HQ_SAFE_Z_HI + 14)) then
			table.insert(alongs, pos.Z)
			table.insert(positions, pos)
		end
	end
	-- Pair-sort by Z
	local order: { number } = {}
	for i = 1, #alongs do
		table.insert(order, i)
	end
	table.sort(order, function(a, b)
		return alongs[a] < alongs[b]
	end)
	local sAlong: { number } = {}
	local sPos: { Vector3 } = {}
	for _, i in ipairs(order) do
		table.insert(sAlong, alongs[i])
		table.insert(sPos, positions[i])
		if #sAlong >= 6 then
			break
		end
	end
	-- Fallback: 6 even stops along Grand Central if tags haven't streamed in
	if #sAlong < 6 then
		sAlong = { -598, -238, 122, 302, 482, 662 }
		sPos = {}
		for _, z in ipairs(sAlong) do
			table.insert(sPos, Vector3.new(-30, 0.4, z))
		end
	end
	return sAlong, sPos
end

local function boardPedsAtStop(route: CityBusRoute, stopPos: Vector3, along: number)
	route.boarded = {}
	local nearby: { any } = {}
	for _, ped in ipairs(aiPeds) do
		if ped.model:GetAttribute("OnCityBus") ~= true and ped.invasionMood == "Calm" then
			local d = (Vector3.new(ped.root.Position.X, 0, ped.root.Position.Z) - Vector3.new(stopPos.X, 0, stopPos.Z)).Magnitude
			if d < 28 then
				table.insert(nearby, ped)
			end
		end
	end
	if #nearby < 2 then
		for _, ped in ipairs(aiPeds) do
			if #nearby >= 3 then
				break
			end
			if ped.model:GetAttribute("OnCityBus") ~= true and ped.invasionMood == "Calm" then
				local already = false
				for _, n in ipairs(nearby) do
					if n == ped then
						already = true
						break
					end
				end
				if not already then
					ped.posAlong = along
					ped.axis = "NS"
					ped.roadLine = 0
					ped.side = -1
					table.insert(nearby, ped)
				end
			end
		end
	end
	local take = math.min(3, #nearby)
	for i = 1, take do
		hidePedOnBus(nearby[i])
		table.insert(route.boarded, nearby[i])
	end
end

local function alightPedsAtStop(route: CityBusRoute, along: number)
	for _, ped in ipairs(route.boarded) do
		dropPedAtStop(ped, along + (math.random() - 0.5) * 6)
	end
	route.boarded = {}
end

local function spawnGrandCentralBus()
	local stopAlong, stopPos = gatherBusStops()
	if #stopAlong == 0 then
		return
	end
	local dummy: AICar = {
		model = nil :: any,
		primary = nil :: any,
		surfaceAppearances = {},
		doorParts = {},
		vehicleRole = "CityTransitBus",
		axis = "NS",
		dir = 1,
		roadLine = 0,
		posAlong = stopAlong[1] - 40,
		baseSpeed = 26,
		currentSpeed = 18,
		panicTimer = 0,
		swerveAngle = 0,
		lastDamageStage = 0,
		smoothedY = nil,
		smoothedPitch = 0,
		smashed = false,
		turnSeed = 999,
		turnT = 0,
		turnFrom = CFrame.new(),
		turnTo = CFrame.new(),
		lastInter = math.huge,
		pendingTurn = false,
		pendingAxis = "NS",
		pendingDir = 1,
		pendingRoadLine = 0,
		pendingPosAlong = stopAlong[1],
		curbPull = 0,
		curbWait = 0,
		curbPhase = "none",
		nextCurb = math.huge,
		isRouteBus = true,
	}
	skipTutorialCorridor(dummy)
	local initialCF = computeCarCFrame(dummy)
	local model, primary, cachedSAs, doors = buildTrafficVehicleByType("CityTransitBus", 9001, initialCF)
	model.Name = "AI_CityBus"
	model:SetAttribute("PropType", "TrafficCar")
	model:SetAttribute("DestructibleType", "TrafficCar")
	model:SetAttribute("RequiredTier", 1)
	dummy.model = model
	dummy.primary = primary
	dummy.surfaceAppearances = cachedSAs
	dummy.doorParts = doors
	table.insert(aiCars, dummy)
	cityBusRoute = {
		car = dummy,
		stopAlong = stopAlong,
		stopPos = stopPos,
		stopIndex = 1,
		dwellLeft = 0,
		doorParts = doors,
		boarded = {},
	}
	setBusDoors(cityBusRoute, false)
end

local function updateCityBus(dt: number)
	local route = cityBusRoute
	if not route or route.car.smashed then
		return
	end
	local car = route.car
	local target = route.stopAlong[route.stopIndex]
	if route.dwellLeft > 0 then
		car.currentSpeed = 0
		car.curbPhase = "wait"
		car.curbPull = 1
		route.dwellLeft -= dt
		if route.dwellLeft <= 0 then
			setBusDoors(route, false)
			car.curbPhase = "rejoin"
			-- Reverse at the ends so the bus loops the avenue.
			if route.stopIndex == #route.stopAlong then
				car.dir = -1
				route.stopIndex = #route.stopAlong - 1
			elseif route.stopIndex == 1 and car.dir < 0 then
				car.dir = 1
				route.stopIndex = 2
			else
				route.stopIndex += car.dir
			end
			route.stopIndex = math.clamp(route.stopIndex, 1, #route.stopAlong)
		end
		return
	end
	if car.curbPhase == "rejoin" then
		car.curbPull = math.max(0, car.curbPull - dt / 1.1)
		if car.curbPull <= 0 then
			car.curbPhase = "none"
		end
	end
	local dist = (target - car.posAlong) * car.dir
	if dist < 40 and dist > 2 then
		car.currentSpeed = math.min(car.currentSpeed, math.max(6, dist * 0.55))
	end
	if dist <= 2 and dist > -6 then
		car.posAlong = target
		skipTutorialCorridor(car)
		car.currentSpeed = 0
		car.curbPull = 1
		car.curbPhase = "wait"
		route.dwellLeft = BUS_DWELL
		setBusDoors(route, true)
		alightPedsAtStop(route, car.posAlong)
		local pos = route.stopPos[route.stopIndex]
		boardPedsAtStop(route, pos, car.posAlong)
		if car.primary then
			car.primary.CFrame = computeCarCFrame(car, dt)
		end
	end
end

--------------------------------------------------------------------------------
-- R4-A3: throttled PathfindingService for peds within 300 studs of a player
--------------------------------------------------------------------------------
type PedPath = {
	waypoints: { Vector3 },
	index: number,
	lastCompute: number,
	destId: string,
	linger: number,
	queued: boolean,
}

local pedPath: { [any]: PedPath } = {}
local PATH_NEAR = 300
local PATH_MIN_INTERVAL = 6.0
local PATH_CELL = 40
local PATH_MAX_PER_SEC = 4
local pathCache: { [string]: { Vector3 } } = {}
local pathQueue: { { ped: any, start: Vector3, dest: Vector3, destId: string, key: string } } = {}
local pathStats = {
	computes = 0,
	cached = 0,
	fallbacks = 0,
}
local pedDests: { { id: string, pos: Vector3, kind: string } } = {}
local destsReady = false

local function destPosOf(inst: Instance): Vector3?
	if inst:IsA("BasePart") then
		return (inst :: BasePart).Position
	elseif inst:IsA("Model") then
		local m = inst :: Model
		if m.PrimaryPart then
			return m.PrimaryPart.Position
		end
		return m:GetPivot().Position
	end
	return nil
end

local function refreshPedDests()
	pedDests = {}
	local function addTagged(tag: string, kind: string)
		for _, inst in ipairs(CollectionService:GetTagged(tag)) do
			local pos = destPosOf(inst)
			if pos then
				table.insert(pedDests, { id = tag .. ":" .. inst.Name .. string.format(":%.0f:%.0f", pos.X, pos.Z), pos = pos, kind = kind })
			end
		end
	end
	addTagged("PedShopDoor", "Shop")
	addTagged("CityBusStop", "BusStop")
	addTagged("PedSubway", "Subway")
	addTagged("PedDest", "Dest")
	destsReady = #pedDests > 0
end

local function pickPedDest(ped: any): (string?, Vector3?)
	if not destsReady then
		return nil
	end
	local origin = ped.root.Position
	local bestId: string? = nil
	local bestPos: Vector3? = nil
	local bestD = math.huge
	-- Prefer a dest 18..90 studs away so they actually walk somewhere visible
	for _, d in ipairs(pedDests) do
		local dist = (d.pos - origin).Magnitude
		if dist > 18 and dist < 90 and dist < bestD then
			bestD = dist
			bestId = d.id
			bestPos = d.pos
		end
	end
	if bestId and bestPos then
		return bestId, bestPos
	end
	return nil
end

local function cellKey(pos: Vector3): string
	return string.format("%d:%d", math.floor(pos.X / PATH_CELL), math.floor(pos.Z / PATH_CELL))
end

local function enqueuePath(ped: any, destId: string, dest: Vector3)
	local st = pedPath[ped]
	if st and st.queued then
		return
	end
	local start = ped.root.Position
	local key = cellKey(start) .. ">" .. destId
	if not st then
		st = { waypoints = {}, index = 1, lastCompute = 0, destId = destId, linger = 0, queued = false }
		pedPath[ped] = st
	end
	local cached = pathCache[key]
	if cached and #cached > 0 then
		st.waypoints = cached
		st.index = 1
		st.destId = destId
		st.lastCompute = os.clock()
		pathStats.cached += 1
		return
	end
	st.queued = true
	st.destId = destId
	table.insert(pathQueue, { ped = ped, start = start, dest = dest, destId = destId, key = key })
end

local function computeOnePath(job: { ped: any, start: Vector3, dest: Vector3, destId: string, key: string })
	local st = pedPath[job.ped]
	if st then
		st.queued = false
		st.lastCompute = os.clock()
	end
	local waypoints: { Vector3 } = {}
	local ok = pcall(function()
		local path = PathfindingService:CreatePath({
			AgentRadius = 1.6,
			AgentHeight = 5,
			AgentCanJump = false,
		})
		path:ComputeAsync(job.start, job.dest)
		for _, wp in ipairs(path:GetWaypoints()) do
			table.insert(waypoints, wp.Position)
		end
	end)
	pathStats.computes += 1
	if ok and #waypoints >= 2 then
		pathCache[job.key] = waypoints
		if st then
			st.waypoints = waypoints
			st.index = 1
		end
	else
		pathStats.fallbacks += 1
		if st then
			st.waypoints = {}
		end
	end
end

task.spawn(function()
	while true do
		local n = 0
		while n < PATH_MAX_PER_SEC do
			local job = table.remove(pathQueue, 1)
			if not job then
				break
			end
			computeOnePath(job)
			n += 1
		end
		-- Drop extras this second so we never burst above 4/s
		while #pathQueue > 12 do
			local drop = table.remove(pathQueue)
			if drop then
				local st = pedPath[drop.ped]
				if st then
					st.queued = false
				end
				pathStats.fallbacks += 1
			end
		end
		task.wait(1)
	end
end)

task.spawn(function()
	while true do
		task.wait(30)
		print(string.format(
			"[TrafficAndNPCAIService] pathfinding: computes/s=%.2f (<= 4), cached=%d, fallbacks=%d",
			pathStats.computes / 30,
			pathStats.cached,
			pathStats.fallbacks
		))
		pathStats.computes = 0
		pathStats.cached = 0
		pathStats.fallbacks = 0
	end
end)

local function followPedPath(ped: any, dt: number, speedMult: number): boolean
	local st = pedPath[ped]
	if not st or #st.waypoints == 0 then
		return false
	end
	if st.linger > 0 then
		st.linger -= dt
		if st.linger <= 0 then
			st.waypoints = {}
		end
		return true -- stand at the door / shelter
	end
	local wp = st.waypoints[st.index]
	if not wp then
		st.waypoints = {}
		return false
	end
	local pos = ped.root.Position
	local delta = Vector3.new(wp.X - pos.X, 0, wp.Z - pos.Z)
	local dist = delta.Magnitude
	local stopThreshold = if st.index >= #st.waypoints then 3.5 else 2.4
	if dist < stopThreshold then
		st.index += 1
		if st.index > #st.waypoints then
			st.linger = 2.2
			st.waypoints = { wp }
			st.index = 1
		end
		return true
	end
	local step = ped.walkSpeed * speedMult * dt
	local move = delta.Unit * math.min(step, dist)
	local newPos = pos + move
	if cachedLeoCityBuildingsFolder and cachedLeoCityBuildingsFolder.Parent then
		if #Workspace:GetPartBoundsInBox(CFrame.new(newPos.X, 2.4, newPos.Z), Vector3.new(2.4, 3.6, 2.4), pedBuildingOverlapParams) > 0 then
			st.linger = 2.2
			st.waypoints = {}
			return false
		end
	end
	if ped.axis == "NS" then
		ped.posAlong = newPos.Z
	else
		ped.posAlong = newPos.X
	end
	local yaw = math.atan2(-move.X, -move.Z)
	local bob = math.abs(math.sin(ped.phase)) * 0.25 * ped.scale
	ped.root.CFrame = CFrame.new(newPos.X, ped.baseGroundY + bob, newPos.Z) * CFrame.Angles(0, yaw, 0)
	return true
end

local function tryEnqueuePedPath(ped: any, playerRoots: { BasePart })
	if ped.model:GetAttribute("OnCityBus") == true then
		return
	end
	local cs = pedCross[ped]
	if cs and cs.state ~= "walk" then
		return
	end
	local nearest = math.huge
	for _, r in ipairs(playerRoots) do
		local d = (r.Position - ped.root.Position).Magnitude
		if d < nearest then
			nearest = d
		end
	end
	if nearest > PATH_NEAR then
		return
	end
	local st = pedPath[ped]
	local now = os.clock()
	if st and (now - st.lastCompute) < PATH_MIN_INTERVAL then
		return
	end
	if st and (#st.waypoints > 0 or st.queued) then
		return
	end
	local destId, destPos = pickPedDest(ped)
	if destId and destPos then
		enqueuePath(ped, destId, destPos)
	end
end

--------------------------------------------------------------------------------
-- 2B. 8 MOVING HARBOR BOATS ON THE EAST & WEST RIVERS
--------------------------------------------------------------------------------
type AIHarborBoat = {
	model: Model,
	primary: BasePart,
	riverX: number,
	dir: number,
	posZ: number,
	speed: number,
	phase: number,
}

local aiHarborBoats: { AIHarborBoat } = {}

local function buildHarborBoat(idx: number, riverX: number, posZ: number, dir: number): AIHarborBoat
	local m = Instance.new("Model")
	m.Name = "AIHarborBoat_" .. tostring(idx)

	local isFerry = (idx % 2 == 0)
	local hullColor = if isFerry then Color3.fromRGB(235, 115, 28) else Color3.fromRGB(240, 245, 252)
	local hullLen = if isFerry then 42.0 else 36.0
	local hullWidth = if isFerry then 13.0 else 11.0
	local yaw = if dir > 0 then math.pi else 0

	local hull = Instance.new("Part")
	hull.Name = "BoatHull"
	hull.Size = Vector3.new(hullWidth, 3.6, hullLen)
	hull.CFrame = CFrame.new(riverX, -0.15, posZ) * CFrame.Angles(0, yaw, 0)
	hull.Color = hullColor
	hull.Material = Enum.Material.Metal
	hull.Anchored = true
	hull.CanCollide = true
	hull.TopSurface = Enum.SurfaceType.Smooth
	hull.BottomSurface = Enum.SurfaceType.Smooth
	hull.Parent = m
	m.PrimaryPart = hull

	addWeldedCarPart(m, hull, "WedgePart", "BowProWedge", Vector3.new(hullWidth, 3.6, 8.5), CFrame.new(0, 0, -hullLen * 0.5 - 4.25), hullColor, Enum.Material.Metal)
	local cabin = addWeldedCarPart(m, hull, "Part", "MainDeckCabin", Vector3.new(hullWidth - 2.0, 4.8, hullLen * 0.62), CFrame.new(0, 4.2, 1.5), Color3.fromRGB(244, 248, 255), Enum.Material.SmoothPlastic)
	addWeldedCarPart(m, hull, "Part", "BridgeWindows", Vector3.new(hullWidth - 1.6, 1.8, hullLen * 0.56), CFrame.new(0, 4.6, 1.5), Color3.fromRGB(95, 215, 255), Enum.Material.Neon, 0.15)
	addWeldedCarPart(m, hull, "Part", "Smokestack", Vector3.new(2.8, 5.2, 2.8), CFrame.new(0, 8.4, 4.0), Color3.fromRGB(215, 48, 38), Enum.Material.Metal)
	addWeldedCarPart(m, hull, "Part", "FestiveDeckLights", Vector3.new(hullWidth - 1.4, 0.4, hullLen * 0.65), CFrame.new(0, 6.7, 1.5), Color3.fromRGB(255, 215, 65), Enum.Material.Neon)

	local labelText = if isFerry then "IRONCLAD HARBOR FERRY" else "STARLIGHT CRUISER"
	addSurfaceLabel(cabin, labelText, Color3.fromRGB(24, 38, 68), Enum.NormalId.Left, {
		pos = UDim2.fromScale(0.10, 0.68),
		size = UDim2.fromScale(0.80, 0.24),
		maxTextSize = 36,
		minTextSize = 10,
		padX = 0.05,
		padY = 0.08,
		strokeTransparency = 0.88,
	})
	addSurfaceLabel(cabin, labelText, Color3.fromRGB(24, 38, 68), Enum.NormalId.Right, {
		pos = UDim2.fromScale(0.10, 0.68),
		size = UDim2.fromScale(0.80, 0.24),
		maxTextSize = 36,
		minTextSize = 10,
		padX = 0.05,
		padY = 0.08,
		strokeTransparency = 0.88,
	})

	m.Parent = HarborBoatsFolder
	return {
		model = m,
		primary = hull,
		riverX = riverX,
		dir = dir,
		posZ = posZ,
		speed = 22.0 + (idx % 3) * 4.0,
		phase = idx * 0.85,
	}
end

local function spawnHarborBoats(count: number)
	-- Cruise in open coastal water OUTSIDE the asphalt Ring Highway (|X|=1620..1656) and seawall cliff (|X|=1704)
	local riverOffset = 1742.0
	for i = 1, count do
		local isEast = (i % 2 == 1)
		local laneShift = if i <= 4 then -14.0 else 14.0
		local riverX = (if isEast then riverOffset else -riverOffset) + laneShift
		local dir = if (i % 4 < 2) then 1 else -1
		local posZ = -CITY_LIMIT + ((i * 195) % (CITY_LIMIT * 2))
		table.insert(aiHarborBoats, buildHarborBoat(i, riverX, posZ, dir))
	end
end

--------------------------------------------------------------------------------
-- 3. 90 MULTI-GENERATIONAL IRONHAVEN PEDESTRIANS (ZERO OVERHEAD BUBBLES)
--------------------------------------------------------------------------------
type NPCRoleSpec = {
	role: string,
	scale: number,
	torsoColor: Color3,
	legsColor: Color3,
	hatColor: Color3?,
	walkSpeed: number,
}

local SKIN_TONES = {
	Color3.fromRGB(240, 198, 160),
	Color3.fromRGB(217, 160, 115),
	Color3.fromRGB(198, 134, 66),
	Color3.fromRGB(141, 85, 36),
	Color3.fromRGB(245, 205, 174),
}

local NPC_ROLES: { NPCRoleSpec } = {
	{
		role = "SchoolKid",
		scale = 0.68,
		torsoColor = Color3.fromRGB(58, 86, 118),
		legsColor = Color3.fromRGB(38, 46, 62),
		hatColor = Color3.fromRGB(162, 62, 56),
		walkSpeed = 10.5,
	},
	{
		role = "ElderlyCitizen",
		scale = 0.92,
		torsoColor = Color3.fromRGB(112, 96, 82),
		legsColor = Color3.fromRGB(58, 52, 48),
		hatColor = Color3.fromRGB(178, 174, 166),
		walkSpeed = 4.8,
	},
	{
		role = "UniversityStudent",
		scale = 1.0,
		torsoColor = Color3.fromRGB(118, 42, 48),
		legsColor = Color3.fromRGB(36, 44, 60),
		hatColor = Color3.fromRGB(184, 142, 54),
		walkSpeed = 9.0,
	},
	{
		role = "HospitalDoctor",
		scale = 1.0,
		torsoColor = Color3.fromRGB(218, 224, 232),
		legsColor = Color3.fromRGB(52, 92, 118),
		hatColor = nil,
		walkSpeed = 8.8,
	},
	{
		role = "HolidayShopper",
		scale = 1.0,
		torsoColor = Color3.fromRGB(52, 84, 64),
		legsColor = Color3.fromRGB(40, 44, 52),
		hatColor = Color3.fromRGB(132, 44, 52),
		walkSpeed = 7.8,
	},
	{
		role = "BusinessExecutive",
		scale = 1.0,
		torsoColor = Color3.fromRGB(36, 46, 66),
		legsColor = Color3.fromRGB(28, 34, 46),
		hatColor = Color3.fromRGB(46, 52, 62),
		walkSpeed = 8.5,
	},
	{
		role = "HotdogChef",
		scale = 1.0,
		torsoColor = Color3.fromRGB(224, 226, 230),
		legsColor = Color3.fromRGB(46, 50, 58),
		hatColor = Color3.fromRGB(232, 232, 236),
		walkSpeed = 7.5,
	},
}

type AIPed = {
	model: Model,
	root: BasePart, -- persistent invisible anchor the AI moves; the visual rig (near or far LOD) is welded to it
	scale: number,
	baseGroundY: number,
	leftArmWeld: Weld,
	rightArmWeld: Weld,
	leftLegWeld: Weld,
	rightLegWeld: Weld,
	leftArmRestC0: CFrame,
	rightArmRestC0: CFrame,
	leftLegRestC0: CFrame,
	rightLegRestC0: CFrame,
	hasStroller: boolean,
	lod: string,
	lodTimer: number,
	seed: number,
	factoryRole: string,
	nearRig: Model?,
	farRig: Model,
	roleSpec: NPCRoleSpec,
	axis: string,
	dir: number,
	roadLine: number,
	side: number,
	posAlong: number,
	lateral: number,
	walkSpeed: number,
	dodgeCooldown: number,
	leapOffset: Vector3,
	phase: number,
	invasionMood: string,
	invasionTimer: number,
	fleeElapsed: number,
	fleeDirFlipCooldown: number,
	postCheerCooldown: number,
	shelterRestTimer: number,
	threatPos: Vector3,
}

aiPeds = {}

local function makeWeldedPedLimb(
	parent: Instance,
	primary: BasePart,
	name: string,
	size: Vector3,
	offsetCF: CFrame,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?
): (Part, Weld)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = false
	if shape then
		p.Shape = shape
	end
	p.Parent = parent
	local w = weldToPrimary(primary, p, offsetCF)
	return p, w
end

--------------------------------------------------------------------------------
-- PEDESTRIAN RIGS (Engineer B): shared NPCAppearanceFactory look + distance LOD
--   near  (<= PED_NEAR_LOD_DIST studs from a player): full dressed rig, 31-48 parts, faces/hats/coats/strollers
--   far   (otherwise):                               12-part silhouette with the same height & colours family
-- Both rigs are welded (classic Weld, C0 offset) to one persistent anchored root the AI moves, so the lane /
-- crosswalk code never sees the swap. Rigs are cached once built; swapping only re-parents.
--------------------------------------------------------------------------------
local NPCAppearanceFactory = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("NPCAppearanceFactory"))

local PED_NEAR_LOD_DIST = 250 -- promote to the full rig inside this radius of any player
local PED_FAR_LOD_DIST = 290 -- demote beyond this (hysteresis so boundary walkers don't flicker)
local PED_NEAR_RIG_CAP = 70 -- hard cap on simultaneous full rigs: 70 x ~45 + 110 x 12 parts ~= 4,500 < 5,000 budget
local PED_LOD_CHECK_INTERVAL = 0.8
local PED_SIDEWALK_TOP_Y = 0.35 -- sidewalk surface the feet stand on
local nearRigCount = 0

-- Traffic role -> shared factory role (walk speeds / chatter stay in NPC_ROLES)
local FACTORY_ROLE_BY_NPC_ROLE: { [string]: string } = {
	SchoolKid = "Kid",
	ElderlyCitizen = "Elderly",
	UniversityStudent = "Student",
	HospitalDoctor = "Nurse",
	HolidayShopper = "Shopper",
	BusinessExecutive = "Businessman",
	HotdogChef = "Chef",
}

local FAR_COAT_COLORS = {
	Color3.fromRGB(38, 50, 72), -- Navy
	Color3.fromRGB(108, 38, 48), -- Burgundy
	Color3.fromRGB(66, 80, 58), -- Olive
	Color3.fromRGB(52, 56, 64), -- Charcoal
	Color3.fromRGB(154, 124, 88), -- Camel
	Color3.fromRGB(62, 82, 108), -- Slate blue
	Color3.fromRGB(76, 58, 48), -- Espresso
	Color3.fromRGB(42, 70, 58), -- Pine
}
local FAR_HAT_COLORS = {
	Color3.fromRGB(128, 44, 52), -- Burgundy knit
	Color3.fromRGB(182, 138, 52), -- Mustard
	Color3.fromRGB(196, 188, 174), -- Oatmeal cream
	Color3.fromRGB(44, 52, 64), -- Charcoal navy
	Color3.fromRGB(78, 94, 72), -- Sage olive
	Color3.fromRGB(152, 122, 86), -- Camel
}

-- 12-part far silhouette. Same root/limb names & rest C0s as the factory rig so one walk cycle drives both.
-- Feet bottom sits exactly GroundOffset (3.57 * s) below the root, matching NPCAppearanceFactory.
local function buildFarPedRig(anchorRoot: BasePart, roleSpec: NPCRoleSpec, s: number, seed: number): (Model, Weld, Weld, Weld, Weld)
	local rng = Random.new(seed)
	local coat = FAR_COAT_COLORS[rng:NextInteger(1, #FAR_COAT_COLORS)]
	local hat = FAR_HAT_COLORS[rng:NextInteger(1, #FAR_HAT_COLORS)]
	local skin = SKIN_TONES[rng:NextInteger(1, #SKIN_TONES)]
	local trousers = roleSpec.legsColor

	local rig = Instance.new("Model")
	rig.Name = "FarRig"

	local torso = Instance.new("Part")
	torso.Name = "Torso"
	torso.Size = Vector3.new(1.7 * s, 1.35 * s, 0.95 * s)
	torso.Color = coat
	torso.Material = Enum.Material.Fabric
	torso.TopSurface = Enum.SurfaceType.Smooth
	torso.BottomSurface = Enum.SurfaceType.Smooth
	torso.CanCollide = false
	torso.Massless = true
	torso.Anchored = false
	torso.CFrame = anchorRoot.CFrame
	torso.Parent = rig
	rig.PrimaryPart = torso
	weldToPrimary(anchorRoot, torso, CFrame.identity)

	local function limb(name: string, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?): (Part, Weld)
		local p, w = makeWeldedPedLimb(rig, torso, name, size, offset, color, material, shape)
		p.Massless = true
		return p, w
	end

	limb("LowerTorso", Vector3.new(1.55 * s, 0.75 * s, 0.9 * s), CFrame.new(0, -1.05 * s, 0), coat, Enum.Material.Fabric)
	limb("Head", Vector3.new(1.2 * s, 1.2 * s, 1.2 * s), CFrame.new(0, 1.3 * s, 0), skin, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	limb("WinterScarf", Vector3.new(1.5 * s, 0.3 * s, 1.2 * s), CFrame.new(0, 0.66 * s, 0), hat, Enum.Material.Fabric)
	limb("HatDome", Vector3.new(1.22 * s, 0.6 * s, 1.22 * s), CFrame.new(0, 1.78 * s, 0), hat, Enum.Material.Fabric)

	local armSize = Vector3.new(0.62 * s, 1.9 * s, 0.62 * s)
	local _, leftArmWeld = limb("LeftUpperArm", armSize, CFrame.new(-1.18 * s, -0.2 * s, 0), coat, Enum.Material.Fabric)
	local _, rightArmWeld = limb("RightUpperArm", armSize, CFrame.new(1.18 * s, -0.2 * s, 0), coat, Enum.Material.Fabric)

	-- Legs run from the leg weld (-2.35 s) down to the sole at -3.57 s (same as the factory rig's GroundOffset)
	local legSize = Vector3.new(0.72 * s, 2.44 * s, 0.72 * s)
	local leftLeg, leftLegWeld = limb("LeftLowerLeg", legSize, CFrame.new(-0.42 * s, -2.35 * s, 0), trousers, Enum.Material.Fabric)
	local rightLeg, rightLegWeld = limb("RightLowerLeg", legSize, CFrame.new(0.42 * s, -2.35 * s, 0), trousers, Enum.Material.Fabric)
	-- Boots ride on the legs so they swing with them (the leg already reaches the sole; boots are a dark cap)
	for _, legPart in ipairs({ leftLeg, rightLeg }) do
		local boot = makeWeldedPedLimb(rig, legPart, "WinterBoot", Vector3.new(0.8 * s, 0.6 * s, 1.0 * s), CFrame.new(0, -0.92 * s, -0.1 * s), Color3.fromRGB(46, 38, 34), Enum.Material.SmoothPlastic)
		boot.Massless = true
	end

	return rig, leftArmWeld, rightArmWeld, leftLegWeld, rightLegWeld
end

-- Points the ped's animation at whichever rig is currently shown
local function limbWeld(rig: Model, partName: string): Weld
	local part = rig:FindFirstChild(partName)
	local weld = part and part:FindFirstChild(partName .. "_Weld")
	assert(weld and weld:IsA("Weld"), "pedestrian rig missing " .. partName .. "_Weld")
	return weld :: Weld
end

local function bindPedRigWelds(ped: AIPed, la: Weld, ra: Weld, ll: Weld, rl: Weld, laRest: CFrame, raRest: CFrame, llRest: CFrame, rlRest: CFrame, hasStroller: boolean)
	ped.leftArmWeld = la
	ped.rightArmWeld = ra
	ped.leftLegWeld = ll
	ped.rightLegWeld = rl
	ped.leftArmRestC0 = laRest
	ped.rightArmRestC0 = raRest
	ped.leftLegRestC0 = llRest
	ped.rightLegRestC0 = rlRest
	ped.hasStroller = hasStroller
end

local function setPedLOD(ped: AIPed, wantNear: boolean)
	if wantNear and ped.lod ~= "near" then
		if nearRigCount >= PED_NEAR_RIG_CAP then
			return
		end
		local near = ped.nearRig
		if not near then
			local s = ped.scale
			local rig = NPCAppearanceFactory.Build({
				Role = ped.factoryRole,
				Seed = ped.seed,
				Scale = s,
				CFrame = ped.root.CFrame,
				Anchored = false,
				Name = "NearRig",
				WithStroller = if ped.factoryRole == "Shopper" then nil else false,
			})
			weldToPrimary(ped.root, rig.Root, CFrame.identity)
			near = rig.Model
			ped.nearRig = near
			near:SetAttribute("LeftArmRestC0", rig.LeftArmRestC0)
			near:SetAttribute("RightArmRestC0", rig.RightArmRestC0)
			near:SetAttribute("LeftLegRestC0", rig.LeftLegRestC0)
			near:SetAttribute("RightLegRestC0", rig.RightLegRestC0)
			near:SetAttribute("HasStroller", rig.HasStroller)
		end
		local nearModel = near :: Model
		ped.farRig.Parent = WODTrafficPool
		if nearModel.PrimaryPart then
			nearModel.PrimaryPart.CFrame = ped.root.CFrame
		end
		nearModel.Parent = ped.model
		bindPedRigWelds(
			ped,
			limbWeld(nearModel, "LeftUpperArm"),
			limbWeld(nearModel, "RightUpperArm"),
			limbWeld(nearModel, "LeftLowerLeg"),
			limbWeld(nearModel, "RightLowerLeg"),
			(nearModel:GetAttribute("LeftArmRestC0") :: any) :: CFrame,
			(nearModel:GetAttribute("RightArmRestC0") :: any) :: CFrame,
			(nearModel:GetAttribute("LeftLegRestC0") :: any) :: CFrame,
			(nearModel:GetAttribute("RightLegRestC0") :: any) :: CFrame,
			nearModel:GetAttribute("HasStroller") == true
		)
		ped.lod = "near"
		nearRigCount += 1
		local activeExpr = ped.model:GetAttribute("EmotionalExpression")
		if type(activeExpr) == "string" and activeExpr ~= "Calm" then
			NPCAppearanceFactory.ApplyEmotionalExpression(ped.model, activeExpr)
		end
	elseif not wantNear and ped.lod == "near" then
		if ped.nearRig then
			ped.nearRig.Parent = WODTrafficPool
		end
		if ped.farRig.PrimaryPart then
			ped.farRig.PrimaryPart.CFrame = ped.root.CFrame
		end
		ped.farRig.Parent = ped.model
		local far = ped.farRig
		local s = ped.scale
		bindPedRigWelds(
			ped,
			limbWeld(far, "LeftUpperArm"),
			limbWeld(far, "RightUpperArm"),
			limbWeld(far, "LeftLowerLeg"),
			limbWeld(far, "RightLowerLeg"),
			CFrame.new(-1.18 * s, -0.2 * s, 0),
			CFrame.new(1.18 * s, -0.2 * s, 0),
			CFrame.new(-0.42 * s, -2.35 * s, 0),
			CFrame.new(0.42 * s, -2.35 * s, 0),
			false
		)
		ped.lod = "far"
		nearRigCount = math.max(0, nearRigCount - 1)
	end
end

-- Called every frame per ped; does the distance test only every PED_LOD_CHECK_INTERVAL (staggered)
local function updatePedLOD(ped: AIPed, playerRoots: { BasePart }, dt: number)
	ped.lodTimer -= dt
	if ped.lodTimer > 0 then
		return
	end
	ped.lodTimer = PED_LOD_CHECK_INTERVAL + math.random() * 0.4
	local nearest = math.huge
	for _, hrp in ipairs(playerRoots) do
		local d = (hrp.Position - ped.root.Position).Magnitude
		if d < nearest then
			nearest = d
		end
	end
	if ped.lod == "near" then
		if nearest > PED_FAR_LOD_DIST then
			setPedLOD(ped, false)
		end
	elseif nearest <= PED_NEAR_LOD_DIST then
		setPedLOD(ped, true)
	end
end

-- Round 3 B2: the walk cycle (limb-swing C0 writes) and the head turn run on the CLIENT
-- (StarterPlayerScripts/PedestrianAnimClient, keyed on the NPCPedestrian tag). The server only moves `root`;
-- the limb welds above are bound so the harness can verify which rig is live, but their C0 is never written here.

local function countPedestrianParts(): (number, number)
	local parts = 0
	for _, d in ipairs(PedestriansFolder:GetDescendants()) do
		if d:IsA("BasePart") then
			parts += 1
		end
	end
	return parts, nearRigCount
end

local function buildPedestrian(idx: number, roleIdx: number, axis: string, dir: number, roadLine: number, side: number, posAlong: number, lateral: number, groupSpeed: number?): AIPed
	local roleSpec = NPC_ROLES[((roleIdx - 1) % #NPC_ROLES) + 1]
	local s = roleSpec.scale
	local seed = idx * 7919 + roleIdx
	-- Root centre = sidewalk top + factory GroundOffset (3.57 * s) so the soles touch the pavement
	local baseGroundY = PED_SIDEWALK_TOP_Y + 3.57 * s
	local clampedLateral = math.clamp(lateral, -1.0, 1.0)

	local rawInitPos = if axis == "NS"
		then Vector3.new(roadLine + side * (SIDEWALK_OFFSET + clampedLateral), baseGroundY, posAlong)
		else Vector3.new(posAlong, baseGroundY, roadLine + side * (SIDEWALK_OFFSET + clampedLateral))
	local initPos, safeAlong = clampPedOutsideBuildings(rawInitPos, axis, roadLine, side)
	posAlong = safeAlong
	lateral = clampedLateral

	local m = Instance.new("Model")
	m.Name = "Citizen_" .. roleSpec.role
	m:SetAttribute("NPCRole", roleSpec.role)
	m:SetAttribute("NPCSeed", seed)
	m:SetAttribute("InvasionMood", "Calm")
	m:SetAttribute("EmotionalExpression", "Calm")
	m:SetAttribute("EvacGestureAnimId", "")
	m:SetAttribute("ParentUrgentEvac", false)
	m:SetAttribute("ProtectingNearbyChild", false)
	m:SetAttribute("ShelterCalmRest", false)

	-- Persistent invisible anchor: the AI moves this; both LOD rigs weld to it
	local root = Instance.new("Part")
	root.Name = "Torso"
	root.Size = Vector3.new(1.0 * s, 1.0 * s, 0.6 * s)
	root.CFrame = CFrame.new(initPos)
	root.Transparency = 1
	root.CastShadow = false
	root.Anchored = true
	root.CanCollide = false
	root.Parent = m
	m.PrimaryPart = root

	local farRig, la, ra, ll, rl = buildFarPedRig(root, roleSpec, s, seed)
	farRig.Parent = m

	CollectionService:AddTag(m, "NPCPedestrian")
	m.Parent = PedestriansFolder

	local ped: AIPed = {
		model = m,
		root = root,
		scale = s,
		baseGroundY = baseGroundY,
		leftArmWeld = la,
		rightArmWeld = ra,
		leftLegWeld = ll,
		rightLegWeld = rl,
		leftArmRestC0 = CFrame.new(-1.18 * s, -0.2 * s, 0),
		rightArmRestC0 = CFrame.new(1.18 * s, -0.2 * s, 0),
		leftLegRestC0 = CFrame.new(-0.42 * s, -2.35 * s, 0),
		rightLegRestC0 = CFrame.new(0.42 * s, -2.35 * s, 0),
		hasStroller = false,
		lod = "far",
		lodTimer = (idx % 10) * 0.08,
		seed = seed,
		factoryRole = FACTORY_ROLE_BY_NPC_ROLE[roleSpec.role] or "Adult",
		nearRig = nil,
		farRig = farRig,
		roleSpec = roleSpec,
		axis = axis,
		dir = dir,
		roadLine = roadLine,
		side = side,
		posAlong = posAlong,
		lateral = lateral,
		walkSpeed = groupSpeed or roleSpec.walkSpeed,
		dodgeCooldown = 0,
		leapOffset = Vector3.zero,
		phase = idx * 1.1,
		invasionMood = "Calm",
		invasionTimer = 0,
		fleeElapsed = 0,
		fleeDirFlipCooldown = 0,
		postCheerCooldown = 0,
		shelterRestTimer = 0,
		threatPos = Vector3.zero,
	}
	return ped
end

-- Part budget report (after the first LOD passes have promoted the peds near the spawn)
task.delay(6, function()
	local parts, near = countPedestrianParts()
	print(string.format("[TrafficAndNPCAIService] pedestrian parts=%d (near rigs=%d/%d, far rigs=%d, budget 5000)", parts, near, PED_NEAR_RIG_CAP, #aiPeds - near))
end)

-- Pedestrians dodge cleanly along the sidewalk without leaping into brick building walls or showing BillboardGui bubbles
local function triggerPedestrianDodge(ped: AIPed, threatPos: Vector3)
	if ped.dodgeCooldown > 0 then
		return
	end
	ped.dodgeCooldown = 3.2

	local away = (ped.root.Position - threatPos)
	local flatAway = Vector3.new(away.X, 0, away.Z)
	local dodgeDir = if flatAway.Magnitude > 0.1 then flatAway.Unit else Vector3.new(1, 0, 0)
	local rawLeap = dodgeDir * 5.2
	local maxSafeOutward = math.max(0, SIDEWALK_WALL_MAX_OFFSET - (SIDEWALK_OFFSET + ped.lateral))
	local minSafeInward = math.min(0, SIDEWALK_CURB_MIN_OFFSET - (SIDEWALK_OFFSET + ped.lateral))
	local signSide = if ped.side >= 0 then 1 else -1
	if ped.axis == "NS" then
		local latLeap = math.clamp(rawLeap.X * signSide, minSafeInward, maxSafeOutward) * signSide
		rawLeap = Vector3.new(latLeap, 0, math.clamp(rawLeap.Z, -5.2, 5.2))
	else
		local latLeap = math.clamp(rawLeap.Z * signSide, minSafeInward, maxSafeOutward) * signSide
		rawLeap = Vector3.new(math.clamp(rawLeap.X, -5.2, 5.2), 0, latLeap)
	end
	ped.leapOffset = rawLeap + Vector3.new(0, 2.8, 0)
end

-- Role mixes that read as real groups: a family (parent + kids), elderly couple, student gang, tourists, office commuters.
local GROUP_ROLE_MIXES: { { number } } = {
	{ 5, 1, 1 }, -- shopper parent + two kids
	{ 2, 2 }, -- elderly couple with canes
	{ 3, 3, 3, 3 }, -- students
	{ 6, 6 }, -- two executives
	{ 5, 5, 1 }, -- shoppers + kid
	{ 4, 4 }, -- doctors on break
	{ 7 }, -- lone hot-dog chef
	{ 6 }, -- lone commuter
	{ 1, 1, 1, 2 }, -- kids with a grandparent
}

--------------------------------------------------------------------------------
-- R2-W3 CROSSWALK BEHAVIOUR. ~30% of groups are "crossers": at the next intersection ahead they stop on the
-- corner, wait for the signal on their own road to turn Red (so the cars beside them are stopped), cross the
-- avenue on the zebra to the opposite sidewalk and carry on. State lives in a side table so the ped record /
-- rig builder (Engineer B) stays untouched.
--------------------------------------------------------------------------------
type CrossState = {
	state: string, -- "walk" | "wait" | "cross"
	targetCoord: number, -- intersection centre (along the walking axis) where the group will cross
	t: number, -- 0..1 progress across the road
	waitOffset: number, -- along-offset so group members do not stand on one spot
	skip: number, -- how many intersections to pass before the next crossing
}
pedCross = {}
local CROSS_CORNER = 21.2 -- stand on the corner level with the zebra bars
local CROSS_WIDTH = 2 * SIDEWALK_OFFSET -- sidewalk line to sidewalk line (50 studs)
local CROSS_MAX_START_AGE = 3.0 -- only step off during the first seconds of a red (9 s red, ~6 s crossing)

local function pedCrossingPhase(ped: AIPed): string
	return if ped.axis == "NS" then nsPhase else ewPhase
end

pickNextCrossing = function(ped: AIPed, cs: CrossState)
	local best: number? = nil
	local passed = 0
	-- crossings along the walking axis are the roads of the *other* axis
	local coords = crossingCoordsForAxis(ped.axis)
	local candidates: { number } = {}
	for _, c in ipairs(coords) do
		local distAhead = (c - ped.posAlong) * ped.dir
		if distAhead > CROSS_CORNER + 6 then
			table.insert(candidates, c)
		end
	end
	table.sort(candidates, function(a, b)
		return (a - ped.posAlong) * ped.dir < (b - ped.posAlong) * ped.dir
	end)
	for _, c in ipairs(candidates) do
		if passed >= cs.skip then
			best = c
			break
		end
		passed += 1
	end
	cs.targetCoord = best or (ped.posAlong + ped.dir * 1e6)
	cs.state = "walk"
	cs.t = 0
end

local function registerCrosser(ped: AIPed, memberIdx: number, groupSeed: number)
	local cs: CrossState = { state = "walk", targetCoord = 0, t = 0, waitOffset = (memberIdx - 1) * 1.5, skip = groupSeed % 2 }
	pedCross[ped] = cs
	pickNextCrossing(ped, cs)
end

local function spawnPedestrians(count: number)
	local idx = 0
	local groupIdx = 0
	while idx < count do
		groupIdx += 1
		local mix = GROUP_ROLE_MIXES[((groupIdx - 1) % #GROUP_ROLE_MIXES) + 1]
		local groupSize = math.min(#mix, count - idx)
		local axis = if groupIdx % 2 == 0 then "NS" else "EW"
		local dir = if groupIdx % 3 == 0 then 1 else -1
		local lines = roadCoordsForAxis(axis)
		local roadLine = lines[((groupIdx * 5) % #lines) + 1]
		local side = if groupIdx % 4 < 2 then 1 else -1
		local posAlong = -CITY_LIMIT + ((groupIdx * 131) % (CITY_LIMIT * 2))
		-- Keep HQ Safe Shelter & 4-Player Lobby Booths (|X| <= 60, Z in [-95, 70]) free of wandering AI crowds!
		if axis == "NS" and math.abs(roadLine) <= HQ_SAFE_X and posAlong >= HQ_SAFE_Z_LO and posAlong <= HQ_SAFE_Z_HI then
			posAlong = if dir > 0 then (HQ_SAFE_Z_HI + 24) else (HQ_SAFE_Z_LO - 24)
		end
		-- The whole group walks at the slowest member's pace so families and elderly couples stay together.
		local groupSpeed = math.huge
		for k = 1, groupSize do
			groupSpeed = math.min(groupSpeed, NPC_ROLES[((mix[k] - 1) % #NPC_ROLES) + 1].walkSpeed)
		end
		local crosserGroup = (groupIdx % 10) < 3 -- 30% of groups use the crosswalks
		for k = 1, groupSize do
			idx += 1
			local along = posAlong + (k - 1) * 3.2 - (groupSize - 1) * 1.6
			local lateral = ((k % 2 == 0) and 0.9 or -0.9) * (if groupSize == 1 then 0 else 1)
			local ped = buildPedestrian(idx, mix[k], axis, dir, roadLine, side, along, lateral, groupSpeed)
			table.insert(aiPeds, ped)
			if crosserGroup then
				registerCrosser(ped, k, groupIdx)
			end
		end
		if groupIdx % 8 == 0 then
			task.wait()
		end
	end
end

--------------------------------------------------------------------------------
-- 4. EVENT PARTY CROWDS (RETIRED: Neon-glowstick ChristmasPartygoer clutter removed
--    from Leo Plaza (-46, 0, 18) and Grand Central Ave so streets stay cohesive!)
--------------------------------------------------------------------------------
type AIPartyDancer = {
	root: BasePart,
	leftArmWeld: Weld,
	rightArmWeld: Weld,
	basePos: Vector3,
	lookAtPos: Vector3,
	phase: number,
}

local aiPartyDancers: { AIPartyDancer } = {}

--------------------------------------------------------------------------------
-- WAVE 15: REAL-TIME EMOTIONAL ALIEN INVASION REACTIONS & SAFE SHELTER EVACUATION
--   * 4 Hz (0.30s) cached active AlienMonster world positions + SafeShelter centers
--   * "Calm" -> 0.80s "Cower" shock (facing alien/UFO) -> "FleeSprint" (1.82x walkSpeed,
--     clamped 17.5..21.5 studs/s, strictly clamped to safe sidewalk outside buildings)
--   * SafeShelter arrival (<= 42 studs) or clearance (> 115 studs after >= 3.5s) -> 2.4s
--     "ShelterCheer" relief + nearby defending player (<= 160 studs) CitizensProtected +1
--     and +$65 cash bonus (throttled 4.5s per player). Zero overhead BillboardGuis!
--------------------------------------------------------------------------------
local SharedModules = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(SharedModules:WaitForChild("Remotes"))
local WalletUpdatedRemote = Remotes:GetEvent("WalletUpdated")
local FirePlayerWeaponRemote = Remotes:GetEvent("FirePlayerWeapon")

local INVASION_CACHE_INTERVAL = 0.30
local INVASION_THREAT_RADIUS = 92.0
local INVASION_PULSE_RADIUS = 82.0
local INVASION_COWER_DURATION = 0.80
local INVASION_FLEE_SPEED_MULT = 1.82
local INVASION_FLEE_SPEED_MIN = 17.5
local INVASION_FLEE_SPEED_MAX = 21.5
local INVASION_SHELTER_ARRIVE_RADIUS = 44.0
local INVASION_CLEAR_DIST = 115.0
local INVASION_CLEAR_MIN_TIME = 3.5
local INVASION_CHEER_DURATION = 2.75
local SHELTER_CALM_REST_DURATION = 2.40
local PARENT_CHILD_PROTECT_RADIUS = 28.0
local ANIM_PARENT_URGENT_EVAC_GESTURE = "rbxassetid://101663433594902"
local ANIM_CITIZEN_SHELTER_RELIEF_CHEER = "rbxassetid://98280234086655"
local CITIZEN_PROTECTED_REWARD_RADIUS = 95.0
local CITIZEN_PROTECTED_CASH_BONUS = 65
local CITIZEN_PROTECTED_THROTTLE_SEC = 10.5
local CITIZEN_COMBAT_ENGAGE_WINDOW = 24.0

type ThreatPulse = {
	pos: Vector3,
	expiresAt: number,
}

type ActiveDefenderInfo = {
	player: Player,
	pos: Vector3,
}

local cachedAlienPositions: { Vector3 } = {}
local cachedSafeShelterCenters: { Vector3 } = {}
local cachedChildPedPositions: { Vector3 } = {}
local fallbackShelterCenters: { Vector3 } = {}
local recentThreatPulses: { ThreatPulse } = {}
local lastInvasionCacheAt = -999.0
local lastProtectedRewardAt: { [Player]: number } = {}
local lastPlayerCombatAt: { [Player]: number } = {}
local r15CitizenTrackCache: { [Model]: { [string]: AnimationTrack } } = setmetatable({}, { __mode = "k" }) :: any

local function isAdultOrParentCitizen(ped: AIPed): boolean
	return ped.factoryRole ~= "Kid" and ped.factoryRole ~= "Elf"
end

local function isNearChildCitizen(pedPos: Vector3): boolean
	local radSq = PARENT_CHILD_PROTECT_RADIUS * PARENT_CHILD_PROTECT_RADIUS
	for _, kPos in ipairs(cachedChildPedPositions) do
		local dx = kPos.X - pedPos.X
		local dz = kPos.Z - pedPos.Z
		if (dx * dx + dz * dz) <= radSq then
			return true
		end
	end
	return false
end

local function setCitizenEvacGesture(ped: AIPed, animId: string, urgentParent: boolean, nearChild: boolean, calmRest: boolean)
	if ped.model:GetAttribute("EvacGestureAnimId") ~= animId then
		ped.model:SetAttribute("EvacGestureAnimId", animId)
	end
	if ped.model:GetAttribute("ParentUrgentEvac") ~= urgentParent then
		ped.model:SetAttribute("ParentUrgentEvac", urgentParent)
	end
	if ped.model:GetAttribute("ProtectingNearbyChild") ~= nearChild then
		ped.model:SetAttribute("ProtectingNearbyChild", nearChild)
	end
	if ped.model:GetAttribute("ShelterCalmRest") ~= calmRest then
		ped.model:SetAttribute("ShelterCalmRest", calmRest)
	end

	-- Drive R15 Animator directly if this citizen model carries a Humanoid/Animator
	local hum = ped.model:FindFirstChildOfClass("Humanoid")
	if hum then
		local animator = hum:FindFirstChildOfClass("Animator")
		if not animator then
			local created = Instance.new("Animator")
			created.Parent = hum
			animator = created
		end
		if animator then
			local map = r15CitizenTrackCache[ped.model]
			if not map then
				map = {}
				r15CitizenTrackCache[ped.model] = map
			end
			for idKey, tr in pairs(map) do
				if idKey ~= animId and tr.IsPlaying then
					pcall(function()
						tr:Stop(0.18)
					end)
				end
			end
			if animId ~= "" then
				local tr = map[animId]
				if not tr then
					local okLoad, loaded = pcall(function()
						local a = Instance.new("Animation")
						a.AnimationId = animId
						local t = animator:LoadAnimation(a)
						a:Destroy()
						return t
					end)
					if okLoad and loaded then
						loaded.Priority = Enum.AnimationPriority.Action2
						loaded.Looped = true
						map[animId] = loaded
						tr = loaded
					end
				end
				if tr and not tr.IsPlaying then
					pcall(function()
						tr:Play(0.18, 0.88, 0.94)
					end)
				end
			end
		end
	end
end

do
	local okCfg, cfgMod = pcall(function()
		local gc = SharedModules:FindFirstChild("GameConfig")
		return if gc then require(gc) else nil
	end)
	if okCfg and type(cfgMod) == "table" and type(cfgMod.SafeShelters) == "table" then
		for _, sh in ipairs(cfgMod.SafeShelters) do
			if type(sh) == "table" and typeof(sh.Center) == "Vector3" then
				table.insert(fallbackShelterCenters, sh.Center)
			end
		end
	end
end

Players.PlayerRemoving:Connect(function(plr: Player)
	lastProtectedRewardAt[plr] = nil
	lastPlayerCombatAt[plr] = nil
end)

local function recordThreatPulse(pos: Vector3, ttlSeconds: number)
	local now = os.clock()
	local exp = now + ttlSeconds
	for _, existing in ipairs(recentThreatPulses) do
		local d = existing.pos - pos
		if (d.X * d.X + d.Y * d.Y + d.Z * d.Z) < 196.0 then
			existing.pos = pos
			existing.expiresAt = math.max(existing.expiresAt, exp)
			return
		end
	end
	if #recentThreatPulses >= 18 then
		table.remove(recentThreatPulses, 1)
	end
	table.insert(recentThreatPulses, {
		pos = pos,
		expiresAt = exp,
	})
end

local function appendUniqueShelterCenter(pos: Vector3)
	for _, existing in ipairs(cachedSafeShelterCenters) do
		local dx = existing.X - pos.X
		local dz = existing.Z - pos.Z
		if (dx * dx + dz * dz) < 144.0 then
			return
		end
	end
	table.insert(cachedSafeShelterCenters, pos)
end

local function refreshInvasionWorldCache(now: number)
	if (now - lastInvasionCacheAt) < INVASION_CACHE_INTERVAL then
		return
	end
	lastInvasionCacheAt = now

	table.clear(cachedAlienPositions)
	for _, inst in ipairs(CollectionService:GetTagged("AlienMonster")) do
		if not inst:IsDescendantOf(Workspace) then
			continue
		end
		if inst:GetAttribute("Destroyed") == true or inst.Name == "GoldenLandingChest" then
			continue
		end
		local hpAttr = tonumber(inst:GetAttribute("AlienHP")) or tonumber(inst:GetAttribute("BossHP"))
		if hpAttr ~= nil and hpAttr <= 0 then
			continue
		end
		local worldPos: Vector3? = nil
		if inst:IsA("Model") then
			local hum = inst:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health <= 0 then
				continue
			end
			local pp = inst.PrimaryPart
			worldPos = if pp then pp.Position else inst:GetPivot().Position
		elseif inst:IsA("BasePart") then
			worldPos = inst.Position
		end
		if worldPos and worldPos.Y > -40.0 and worldPos.Y < 165.0 then
			table.insert(cachedAlienPositions, worldPos)
		end
	end

	table.clear(cachedSafeShelterCenters)
	for _, inst in ipairs(CollectionService:GetTagged("SafeShelter")) do
		if inst:IsDescendantOf(Workspace) then
			local sPos: Vector3? = nil
			if inst:IsA("BasePart") then
				sPos = inst.Position
			elseif inst:IsA("Model") then
				local pp = inst.PrimaryPart
				sPos = if pp then pp.Position else inst:GetPivot().Position
			end
			if sPos then
				appendUniqueShelterCenter(sPos)
			end
		end
	end
	for _, fbPos in ipairs(fallbackShelterCenters) do
		appendUniqueShelterCenter(fbPos)
	end

	for i = #recentThreatPulses, 1, -1 do
		if now >= recentThreatPulses[i].expiresAt then
			table.remove(recentThreatPulses, i)
		end
	end

	table.clear(cachedChildPedPositions)
	for _, ped in ipairs(aiPeds) do
		if ped.factoryRole == "Kid" and ped.model:GetAttribute("OnCityBus") ~= true and ped.root.Parent then
			table.insert(cachedChildPedPositions, ped.root.Position)
		end
	end
end

local function findNearestInvasionThreat(pedPos: Vector3): (Vector3?, number, boolean)
	local bestPos: Vector3? = nil
	local bestDistSq = math.huge
	local bestIsAlien = false

	for _, aPos in ipairs(cachedAlienPositions) do
		local dx = aPos.X - pedPos.X
		local dy = aPos.Y - pedPos.Y
		local dz = aPos.Z - pedPos.Z
		local dSq = dx * dx + dy * dy + dz * dz
		if dSq < bestDistSq then
			bestDistSq = dSq
			bestPos = aPos
			bestIsAlien = true
		end
	end

	local pulseMaxSq = INVASION_PULSE_RADIUS * INVASION_PULSE_RADIUS
	for _, pulse in ipairs(recentThreatPulses) do
		local dx = pulse.pos.X - pedPos.X
		local dy = pulse.pos.Y - pedPos.Y
		local dz = pulse.pos.Z - pedPos.Z
		local dSq = dx * dx + dy * dy + dz * dz
		if dSq <= pulseMaxSq and dSq < bestDistSq then
			bestDistSq = dSq
			bestPos = pulse.pos
			bestIsAlien = false
		end
	end

	if not bestPos then
		return nil, math.huge, false
	end
	return bestPos, math.sqrt(bestDistSq), bestIsAlien
end

local function findNearestSafeShelter(pedPos: Vector3): (Vector3?, number)
	local bestPos: Vector3? = nil
	local bestFlatSq = math.huge
	for _, sPos in ipairs(cachedSafeShelterCenters) do
		local dx = sPos.X - pedPos.X
		local dz = sPos.Z - pedPos.Z
		local flatSq = dx * dx + dz * dz
		if flatSq < bestFlatSq then
			bestFlatSq = flatSq
			bestPos = sPos
		end
	end
	if not bestPos then
		return nil, math.huge
	end
	return bestPos, math.sqrt(bestFlatSq)
end

local function chooseSafeFleeDirection(ped: AIPed, threatPos: Vector3?): number
	local pedPos = ped.root.Position
	local axisVec = if ped.axis == "NS" then Vector3.new(0, 0, 1) else Vector3.new(1, 0, 0)

	local awayScore = 0.0
	if threatPos then
		local awayFlat = Vector3.new(pedPos.X - threatPos.X, 0, pedPos.Z - threatPos.Z)
		if awayFlat.Magnitude > 0.05 then
			awayScore = awayFlat.Unit:Dot(axisVec)
		end
	end

	local shelterScore = 0.0
	local nearestShelterPos, _ = findNearestSafeShelter(pedPos)
	if nearestShelterPos then
		local toShelterFlat = Vector3.new(nearestShelterPos.X - pedPos.X, 0, nearestShelterPos.Z - pedPos.Z)
		if toShelterFlat.Magnitude > 0.05 then
			shelterScore = toShelterFlat.Unit:Dot(axisVec)
		end
	end

	local combined = awayScore * 1.65 + shelterScore * 0.65
	if math.abs(combined) < 0.02 then
		return ped.dir
	end
	return if combined >= 0 then 1 else -1
end

local function awardCitizenProtectedNear(pedPos: Vector3, defenders: { ActiveDefenderInfo }, now: number)
	local maxDistSq = CITIZEN_PROTECTED_REWARD_RADIUS * CITIZEN_PROTECTED_REWARD_RADIUS
	for _, entry in ipairs(defenders) do
		local plr = entry.player
		if not plr.Parent then
			continue
		end
		if plr:GetAttribute("HomeMenuActive") == true or plr:GetAttribute("StoryCutscenePlaying") == true then
			continue
		end
		local lastCombat = lastPlayerCombatAt[plr] or -999.0
		local activeDriving = (plr:GetAttribute("IsDriving") == true) and ((tonumber(plr:GetAttribute("VehicleSpeedMPH")) or 0) >= 10)
		if not activeDriving and (now - lastCombat) > CITIZEN_COMBAT_ENGAGE_WINDOW then
			continue
		end
		local d = entry.pos - pedPos
		if (d.X * d.X + d.Y * d.Y + d.Z * d.Z) <= maxDistSq then
			local lastAt = lastProtectedRewardAt[plr] or -999.0
			if (now - lastAt) >= CITIZEN_PROTECTED_THROTTLE_SEC then
				lastProtectedRewardAt[plr] = now
				local prevProtected = math.max(0, math.floor(tonumber(plr:GetAttribute("CitizensProtected")) or 0))
				plr:SetAttribute("CitizensProtected", prevProtected + 1)

				local ls = plr:FindFirstChild("leaderstats")
				local cashVal = if ls then ls:FindFirstChild("Cash") else nil
				local attrCash = tonumber(plr:GetAttribute("Cash"))
				local lsCash = if cashVal and (cashVal:IsA("IntValue") or cashVal:IsA("NumberValue"))
					then (cashVal :: any).Value
					else nil
				local curCash = math.max(0, math.floor(tonumber(attrCash or lsCash) or 0))
				local newCash = curCash + CITIZEN_PROTECTED_CASH_BONUS
				plr:SetAttribute("Cash", newCash)
				if cashVal and (cashVal:IsA("IntValue") or cashVal:IsA("NumberValue")) then
					(cashVal :: any).Value = newCash
				end
				pcall(function()
					WalletUpdatedRemote:FireClient(plr, newCash, CITIZEN_PROTECTED_CASH_BONUS, "CitizenProtected")
				end)
			end
		end
	end
end

local function resetPedInvasionCalm(ped: AIPed)
	if ped.invasionMood ~= "Calm" or ped.shelterRestTimer > 0 then
		ped.invasionMood = "Calm"
		ped.invasionTimer = 0
		ped.fleeElapsed = 0
		ped.fleeDirFlipCooldown = 0
		ped.postCheerCooldown = 0
		ped.shelterRestTimer = 0
		ped.model:SetAttribute("InvasionMood", "Calm")
		setCitizenEvacGesture(ped, "", false, false, false)
		NPCAppearanceFactory.ApplyEmotionalExpression(ped.model, "Calm")
	end
end

--------------------------------------------------------------------------------
-- CHAOS / DESTRUCTION & GUNFIRE PANIC HOOKS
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
if DestructionBindable then
	DestructionBindable.Event:Connect(function(arg1: any, arg2: any, arg3: any)
		local pos: Vector3? = nil
		if type(arg1) == "table" then
			local cand = arg1.position or arg1.Position
			if typeof(cand) == "Vector3" then
				pos = cand
			end
		elseif typeof(arg3) == "Vector3" then
			pos = arg3
		elseif typeof(arg2) == "Vector3" then
			pos = arg2
		elseif typeof(arg1) == "Vector3" then
			pos = arg1
		end
		if not pos then
			return
		end
		recordThreatPulse(pos, 2.8)
		for _, car in ipairs(aiCars) do
			if not car.smashed and (car.primary.Position - pos).Magnitude < 95 then
				car.panicTimer = 4.5
				car.swerveAngle = 0
			end
		end
		for _, ped in ipairs(aiPeds) do
			if (ped.root.Position - pos).Magnitude < 75 then
				triggerPedestrianDodge(ped, pos)
			end
		end
	end)
end

FirePlayerWeaponRemote.OnServerEvent:Connect(function(plr: Player, _weaponId: any, _clientOrigin: any, clientAimPoint: any)
	if typeof(plr) ~= "Instance" or not plr:IsA("Player") then
		return
	end
	lastPlayerCombatAt[plr] = os.clock()
	local char = plr.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if hrp and hrp:IsA("BasePart") then
		recordThreatPulse(hrp.Position, 2.2)
		if typeof(clientAimPoint) == "Vector3" and (clientAimPoint - hrp.Position).Magnitude <= 165.0 then
			recordThreatPulse(clientAimPoint, 2.2)
		end
	end
end)

--------------------------------------------------------------------------------
-- MAIN HEARTBEAT AI UPDATE LOOP (Staggered Boot after LeoCityReady so Frame 0 stays 60 FPS!)
--------------------------------------------------------------------------------
task.spawn(function()
	local hasWorldBuilder = Workspace:FindFirstChild("LeoCity") ~= nil
		or game:GetService("ServerScriptService"):FindFirstChild("WorldBuilderService") ~= nil
	local deadline = os.clock() + (if hasWorldBuilder then 15.0 else 1.5)
	while Workspace:GetAttribute("LeoCityReady") ~= true and os.clock() < deadline do
		task.wait(0.1)
	end
	spawnTrafficCars(TRAFFIC_CAR_COUNT)
	task.wait()
	spawnHarborBoats(8)
	spawnPedestrians(PEDESTRIAN_COUNT)
	spawnGrandCentralBus()
	for _, car in ipairs(aiCars) do
		skipTutorialCorridor(car)
		if car.primary then
			car.primary.CFrame = computeCarCFrame(car)
		end
	end
	refreshPedDests()
	print(string.format("[TrafficAndNPCAIService] %d AI vehicles, 8 harbor boats, %d citizens in walking groups active (staggered boot + near-player recycling on).", #aiCars, #aiPeds))
end)

--------------------------------------------------------------------------------
-- NEAR-PLAYER RECYCLING: anything far from every player is quietly moved onto a
-- road/sidewalk 180..460 studs from a random player, so streets in view are never empty.
--------------------------------------------------------------------------------
local function nearestRoadCoord(v: number, axis: string): number
	local list = roadCoordsForAxis(axis)
	local best = list[1]
	local bestD = math.huge
	for _, c in ipairs(list) do
		local d = math.abs(c - v)
		if d < bestD then
			bestD = d
			best = c
		end
	end
	return best
end

local function pickRoadNear(pos: Vector3, axis: string): (number, number)
	-- Returns (roadLine, posAlong) on the requested axis near pos, offset so the arrival is off-screen.
	local lineBase = if axis == "NS" then pos.X else pos.Z
	local alongBase = if axis == "NS" then pos.Z else pos.X
	local lineShift = (math.random(-1, 1)) * BLOCK_SIZE
	local roadLine = nearestRoadCoord(lineBase + lineShift, axis)
	local sign = if math.random() < 0.5 then -1 else 1
	local along = alongBase + sign * (180 + math.random() * 280)
	along = math.clamp(along, -CITY_LIMIT + 10, CITY_LIMIT - 10)
	return roadLine, along
end

local function farFromAllPlayers(p: Vector3, roots: { BasePart }, dist: number): boolean
	for _, r in ipairs(roots) do
		if (r.Position - p).Magnitude < dist then
			return false
		end
	end
	return true
end

task.spawn(function()
	while true do
		task.wait(RECYCLE_INTERVAL)
		local roots: { BasePart } = {}
		for _, plr in ipairs(Players:GetPlayers()) do
			local char = plr.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				table.insert(roots, hrp)
			end
		end
		if #roots == 0 then
			continue
		end
		local movedCars = 0
		for _, car in ipairs(aiCars) do
			if movedCars >= 12 then
				break
			end
			if not car.smashed and not car.isRouteBus and farFromAllPlayers(car.primary.Position, roots, CAR_RECYCLE_DIST) then
				local anchor = roots[math.random(1, #roots)].Position
				local roadLine, along = pickRoadNear(anchor, car.axis)
				car.roadLine = roadLine
				car.posAlong = along
				car.panicTimer = 0
				car.swerveAngle = 0
				car.lastDamageStage = tonumber(car.model:GetAttribute("DamageStage")) or 0
				car.smoothedY = nil
				car.smoothedPitch = 0
				car.turnT = 0
				car.pendingTurn = false
				car.curbPhase = "none"
				car.curbPull = 0
				car.lastInter = math.huge
				skipTutorialCorridor(car)
				car.nextCurb = car.posAlong + car.dir * BLOCK_SIZE * (2 + (car.turnSeed % 2))
				car.primary.CFrame = computeCarCFrame(car)
				movedCars += 1
			end
		end
		local movedPeds = 0
		for i, ped in ipairs(aiPeds) do
			if movedPeds >= 16 then
				break
			end
			if ped.model:GetAttribute("OnCityBus") ~= true and farFromAllPlayers(ped.root.Position, roots, PED_RECYCLE_DIST) then
				local anchor = roots[math.random(1, #roots)].Position
				local roadLine, along = pickRoadNear(anchor, ped.axis)
				-- Keep group members together: members share the previous ped's road when they were adjacent.
				local prev = aiPeds[i - 1]
				if prev and prev.axis == ped.axis and prev.dir == ped.dir and prev.side == ped.side and math.abs(prev.posAlong - ped.posAlong) < 20 then
					roadLine = prev.roadLine
					along = prev.posAlong + 3.2
				end
				ped.roadLine = roadLine
				if ped.axis == "NS" and math.abs(roadLine) <= HQ_SAFE_X and along >= HQ_SAFE_Z_LO and along <= HQ_SAFE_Z_HI then
					along = if ped.dir > 0 then (HQ_SAFE_Z_HI + 24) else (HQ_SAFE_Z_LO - 24)
				end
				local rawRecyclePos = if ped.axis == "NS"
					then Vector3.new(roadLine + ped.side * (SIDEWALK_OFFSET + ped.lateral), ped.baseGroundY, along)
					else Vector3.new(along, ped.baseGroundY, roadLine + ped.side * (SIDEWALK_OFFSET + ped.lateral))
				local safeRecyclePos, safeAlong = clampPedOutsideBuildings(rawRecyclePos, ped.axis, roadLine, ped.side)
				ped.posAlong = safeAlong
				ped.leapOffset = Vector3.zero
				resetPedInvasionCalm(ped)
				ped.root.CFrame = CFrame.new(safeRecyclePos)
				local cs = pedCross[ped]
				if cs then
					pickNextCrossing(ped, cs) -- never teleport a ped mid-crosswalk
				end
				movedPeds += 1
			end
		end
	end
end)

RunService.Heartbeat:Connect(function(dt: number)
	local clampedDt = math.min(dt, 0.1)
	local now = os.clock()
	rebuildLaneBuckets()
	refreshInvasionWorldCache(now)

	local playerRoots: { BasePart } = {}
	local activeDefenders: { ActiveDefenderInfo } = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		if char then
			local hum = char:FindFirstChildOfClass("Humanoid")
			if hum and hum.SeatPart then
				table.insert(playerRoots, hum.SeatPart)
				table.insert(activeDefenders, { player = plr, pos = hum.SeatPart.Position })
			else
				local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
				if hrp then
					table.insert(playerRoots, hrp)
					table.insert(activeDefenders, { player = plr, pos = hrp.Position })
				end
			end
		end
	end

	-- Update AI Traffic Vehicles (with cached body parts & clean fresh rebuild after multi-stage wrecking!)
	for _, car in ipairs(aiCars) do
		if car.model:GetAttribute("Destroyed") == true then
			if not car.smashed then
				car.smashed = true
				local wreckedModel = car.model
				for _, sa in ipairs(car.surfaceAppearances) do
					if sa.Parent then
						sa.Color = sa.Color:Lerp(Color3.fromRGB(34, 36, 40), 0.82)
					end
				end
				table.clear(car.surfaceAppearances)
				table.clear(car.doorParts)
				task.delay(8.0, function()
					if wreckedModel then
						pcall(function()
							wreckedModel:Destroy()
						end)
					end
					car.posAlong = -CITY_LIMIT
					car.panicTimer = 0
					car.swerveAngle = 0
					car.lastDamageStage = 0
					car.smoothedY = nil
					car.smoothedPitch = 0
					car.turnT = 0
					car.pendingTurn = false
					car.curbPhase = "none"
					car.curbPull = 0
					skipTutorialCorridor(car)
					local freshCF = computeCarCFrame(car)
					local freshModel, freshPrimary, freshSAs, freshDoors = buildTrafficVehicleByType(car.vehicleRole, car.turnSeed, freshCF)
					car.surfaceAppearances = freshSAs
					car.doorParts = freshDoors
					if car.isRouteBus then
						freshModel.Name = "AI_CityBus"
						if cityBusRoute and cityBusRoute.car == car then
							cityBusRoute.doorParts = freshDoors
							setBusDoors(cityBusRoute, false)
						end
					end
					freshPrimary.Touched:Connect(function(hit: BasePart)
						if not hit.Anchored and hit.AssemblyLinearVelocity.Magnitude > 18 and not hit:IsDescendantOf(freshModel) then
							car.panicTimer = 4.5
							car.swerveAngle = 0
						end
					end)
					car.model = freshModel
					car.primary = freshPrimary
					car.smashed = false
				end)
			end
			continue
		end

		local dmgStage = tonumber(car.model:GetAttribute("DamageStage")) or 0
		if dmgStage > car.lastDamageStage then
			car.lastDamageStage = dmgStage
			car.panicTimer = 4.5
		elseif dmgStage < car.lastDamageStage then
			car.lastDamageStage = dmgStage
		end

		-- Ensure primary stays anchored & non-blocking while cruising so C0/C1 Welds carry all body parts in lockstep
		if not car.primary.Anchored then
			car.primary.Anchored = true
		end
		if car.primary.CanCollide then
			car.primary.CanCollide = false
		end

		if car.panicTimer > 0 then
			car.panicTimer = math.max(0, car.panicTimer - clampedDt)
		end
		if math.abs(car.swerveAngle) > 0.0005 then
			car.swerveAngle *= math.exp(-clampedDt * 8.0)
		else
			car.swerveAngle = 0
		end

		if updateTurn(car, clampedDt) then
			continue
		end

		updateTaxiCurb(car, clampedDt)

		local inter, interDist = nextIntersectionAhead(car)
		if inter and car.lastInter ~= inter and car.turnT <= 0 and car.curbPhase == "none" then
			car.lastInter = inter
			tryPlanTurn(car, inter)
		end
		if car.pendingTurn and ((inter and interDist <= 2.5) or not inter) then
			beginTurn(car)
			if updateTurn(car, 0) then
				continue
			end
		end

		local signalCap = redLightSpeedCap(car)
		local spacingFactor = computeForwardSpacingFactor(car, playerRoots)
		local desiredCruise = if car.panicTimer > 0 then car.baseSpeed * 1.65 else car.baseSpeed
		local targetSpeed = math.min(desiredCruise, signalCap) * spacingFactor
		if car.curbPhase == "wait" then
			targetSpeed = 0
		end
		local accelRate = if targetSpeed < car.currentSpeed then 14.0 else 6.0
		car.currentSpeed += (targetSpeed - car.currentSpeed) * math.min(1, clampedDt * accelRate)

		if car.curbPhase ~= "wait" then
			car.posAlong += car.dir * car.currentSpeed * clampedDt
		end
		skipTutorialCorridor(car)
		if not car.isRouteBus then
			if car.posAlong > CITY_LIMIT then
				car.posAlong = -CITY_LIMIT
				car.lastInter = math.huge
				car.nextCurb = car.posAlong + car.dir * BLOCK_SIZE * 2
			elseif car.posAlong < -CITY_LIMIT then
				car.posAlong = CITY_LIMIT
				car.lastInter = math.huge
				car.nextCurb = car.posAlong + car.dir * BLOCK_SIZE * 2
			end
			skipTutorialCorridor(car)
		end

		car.primary.CFrame = computeCarCFrame(car, clampedDt)
	end
	updateCityBus(clampedDt)

	-- Update 8 Moving Harbor Boats on the East & West Rivers
	for _, boat in ipairs(aiHarborBoats) do
		boat.phase += clampedDt * 2.2
		boat.posZ += boat.dir * boat.speed * clampedDt
		if boat.posZ > CITY_LIMIT then
			boat.posZ = -CITY_LIMIT
		elseif boat.posZ < -CITY_LIMIT then
			boat.posZ = CITY_LIMIT
		end
		local bobY = 0.25 + math.sin(boat.phase) * 0.20
		local roll = math.sin(boat.phase * 0.8) * math.rad(2.2)
		local yaw = if boat.dir > 0 then math.pi else 0
		boat.primary.CFrame = CFrame.new(boat.riverX, bobY, boat.posZ) * CFrame.Angles(0, yaw, roll)
	end

	-- Update Sidewalk Pedestrians (Emotional Alien Invasion Reactions, Safe Shelter Evacuation & Calm Walking)
	if not destsReady then
		refreshPedDests()
	end
	for _, ped in ipairs(aiPeds) do
		if ped.model:GetAttribute("OnCityBus") == true then
			continue
		end
		if ped.dodgeCooldown > 0 then
			ped.dodgeCooldown = math.max(0, ped.dodgeCooldown - clampedDt)
		end
		if ped.fleeDirFlipCooldown > 0 then
			ped.fleeDirFlipCooldown = math.max(0, ped.fleeDirFlipCooldown - clampedDt)
		end
		if ped.postCheerCooldown > 0 then
			ped.postCheerCooldown = math.max(0, ped.postCheerCooldown - clampedDt)
		end
		if ped.shelterRestTimer > 0 then
			ped.shelterRestTimer = math.max(0, ped.shelterRestTimer - clampedDt)
			if ped.shelterRestTimer <= 0 and ped.invasionMood == "Calm" then
				setCitizenEvacGesture(ped, "", false, false, false)
			end
		end
		ped.leapOffset = ped.leapOffset:Lerp(Vector3.zero, math.min(1, clampedDt * 6))

		for _, hrp in ipairs(playerRoots) do
			local d = (hrp.Position - ped.root.Position).Magnitude
			if d < 32 and hrp.AssemblyLinearVelocity.Magnitude > 18 then
				triggerPedestrianDodge(ped, hrp.Position)
			end
		end

		local s = ped.scale
		local pedWorldPos = ped.root.Position
		local isParentOrAdult = isAdultOrParentCitizen(ped)
		local nearChildNow = if isParentOrAdult then isNearChildCitizen(pedWorldPos) else false
		local threatPos, threatDist, isAlienThreat = findNearestInvasionThreat(pedWorldPos)
		local hasActiveThreat = (threatPos ~= nil)
			and (if isAlienThreat then (threatDist <= INVASION_THREAT_RADIUS) else (threatDist <= INVASION_PULSE_RADIUS))

		-- Emotional Invasion State Machine: "Calm" -> "Cower" (0.80s) -> "FleeSprint" -> "ShelterCheer" (2.75s) -> Calm Shelter Rest
		if ped.invasionMood == "Calm" and hasActiveThreat and threatPos ~= nil then
			if ped.postCheerCooldown <= 0 or threatDist <= 38.0 then
				local st = pedPath[ped]
				if st then
					st.waypoints = {}
					st.linger = 0
				end
				local csSnap = pedCross[ped]
				if csSnap then
					if csSnap.state == "cross" and csSnap.t >= 0.5 then
						ped.side = -ped.side
					end
					pickNextCrossing(ped, csSnap)
				end
				ped.shelterRestTimer = 0
				ped.invasionMood = "Cower"
				ped.invasionTimer = INVASION_COWER_DURATION
				ped.fleeElapsed = 0
				ped.threatPos = threatPos
				ped.model:SetAttribute("InvasionMood", "Cower")
				if isParentOrAdult then
					setCitizenEvacGesture(ped, ANIM_PARENT_URGENT_EVAC_GESTURE, true, nearChildNow, false)
				else
					setCitizenEvacGesture(ped, "", false, false, false)
				end
				NPCAppearanceFactory.ApplyEmotionalExpression(ped.model, "Panic")
			end
		end

		if ped.invasionMood == "Cower" then
			if threatPos ~= nil and threatDist <= (INVASION_THREAT_RADIUS * 1.15) then
				ped.threatPos = threatPos
			end
			if isParentOrAdult then
				setCitizenEvacGesture(ped, ANIM_PARENT_URGENT_EVAC_GESTURE, true, nearChildNow, false)
			end
			ped.invasionTimer -= clampedDt
			if ped.invasionTimer <= 0 then
				local refThreat = if threatPos ~= nil and threatDist <= 135.0 then threatPos else ped.threatPos
				ped.invasionMood = "FleeSprint"
				ped.fleeElapsed = 0
				ped.dir = chooseSafeFleeDirection(ped, refThreat)
				ped.fleeDirFlipCooldown = 0.75
				ped.model:SetAttribute("InvasionMood", "FleeSprint")
				if isParentOrAdult then
					setCitizenEvacGesture(ped, ANIM_PARENT_URGENT_EVAC_GESTURE, true, nearChildNow, false)
				end
				NPCAppearanceFactory.ApplyEmotionalExpression(ped.model, "Panic")
				local csReset = pedCross[ped]
				if csReset then
					pickNextCrossing(ped, csReset)
				end
			else
				-- Stop in tracks, face the alien/UFO threat (or gesture toward shelter when protecting children)
				updatePedLOD(ped, playerRoots, clampedDt)
				local acrossOffset = ped.side * (SIDEWALK_OFFSET + ped.lateral)
				local rawCowerPos = if ped.axis == "NS"
					then Vector3.new(ped.roadLine + acrossOffset + ped.leapOffset.X, ped.baseGroundY - 0.14 * s, ped.posAlong + ped.leapOffset.Z)
					else Vector3.new(ped.posAlong + ped.leapOffset.X, ped.baseGroundY - 0.14 * s, ped.roadLine + acrossOffset + ped.leapOffset.Z)
				local safeCowerPos, safeAlong = clampPedOutsideBuildings(rawCowerPos, ped.axis, ped.roadLine, ped.side)
				ped.posAlong = safeAlong
				local toThreat = ped.threatPos - safeCowerPos
				local cowerYaw = if (toThreat.X * toThreat.X + toThreat.Z * toThreat.Z) > 0.01
					then math.atan2(-toThreat.X, -toThreat.Z)
					else (if ped.axis == "NS"
						then (if ped.dir > 0 then math.pi else 0)
						else (if ped.dir > 0 then -math.pi * 0.5 else math.pi * 0.5))
				ped.root.CFrame = CFrame.new(safeCowerPos.X, safeCowerPos.Y + ped.leapOffset.Y, safeCowerPos.Z) * CFrame.Angles(0, cowerYaw, 0)
				continue
			end
		end

		if ped.invasionMood == "FleeSprint" then
			ped.fleeElapsed += clampedDt
			if isParentOrAdult then
				setCitizenEvacGesture(ped, ANIM_PARENT_URGENT_EVAC_GESTURE, true, nearChildNow, false)
			end
			if hasActiveThreat and threatPos ~= nil then
				ped.threatPos = threatPos
				if ped.fleeDirFlipCooldown <= 0 then
					local desiredDir = chooseSafeFleeDirection(ped, threatPos)
					if desiredDir ~= ped.dir then
						ped.dir = desiredDir
						ped.fleeDirFlipCooldown = 0.85
					end
				end
			end

			local _, nearestShelterDist = findNearestSafeShelter(ped.root.Position)
			local reachedSafeShelter = (ped.fleeElapsed >= 0.20) and (nearestShelterDist <= INVASION_SHELTER_ARRIVE_RADIUS)
			local clearedThreatZone = (ped.fleeElapsed >= INVASION_CLEAR_MIN_TIME) and (threatDist > INVASION_CLEAR_DIST)

			if reachedSafeShelter or clearedThreatZone then
				ped.invasionMood = "ShelterCheer"
				ped.invasionTimer = INVASION_CHEER_DURATION
				ped.model:SetAttribute("InvasionMood", "ShelterCheer")
				setCitizenEvacGesture(ped, ANIM_CITIZEN_SHELTER_RELIEF_CHEER, false, false, false)
				NPCAppearanceFactory.ApplyEmotionalExpression(ped.model, "Relief")
				awardCitizenProtectedNear(ped.root.Position, activeDefenders, now)
			else
				-- Parents escorting nearby children match a protective shepherding sprint pace so kids stay escorted
				local maxSprint = if nearChildNow then 18.6 else INVASION_FLEE_SPEED_MAX
				local minSprint = if nearChildNow then 15.8 else INVASION_FLEE_SPEED_MIN
				local fleeSpeed = math.clamp(
					ped.walkSpeed * INVASION_FLEE_SPEED_MULT,
					minSprint,
					maxSprint
				)
				ped.phase += clampedDt * 14.5
				ped.posAlong += ped.dir * fleeSpeed * clampedDt
				if ped.posAlong > (CITY_LIMIT - 12) then
					ped.posAlong = CITY_LIMIT - 12
					ped.dir = -1
				elseif ped.posAlong < (-CITY_LIMIT + 12) then
					ped.posAlong = -CITY_LIMIT + 12
					ped.dir = 1
				end

				updatePedLOD(ped, playerRoots, clampedDt)
				local fleeBob = math.abs(math.sin(ped.phase)) * 0.30 * s
				local acrossOffset = ped.side * (SIDEWALK_OFFSET + ped.lateral)
				local rawFleePos = if ped.axis == "NS"
					then Vector3.new(ped.roadLine + acrossOffset + ped.leapOffset.X, ped.baseGroundY + fleeBob, ped.posAlong + ped.leapOffset.Z)
					else Vector3.new(ped.posAlong + ped.leapOffset.X, ped.baseGroundY + fleeBob, ped.roadLine + acrossOffset + ped.leapOffset.Z)
				local safeFleePos, safeAlong = clampPedOutsideBuildings(rawFleePos, ped.axis, ped.roadLine, ped.side)
				ped.posAlong = safeAlong
				local fleeYaw = if ped.axis == "NS"
					then (if ped.dir > 0 then math.pi else 0)
					else (if ped.dir > 0 then -math.pi * 0.5 else math.pi * 0.5)
				ped.root.CFrame = CFrame.new(safeFleePos.X, safeFleePos.Y + ped.leapOffset.Y, safeFleePos.Z) * CFrame.Angles(0, fleeYaw, 0)
				continue
			end
		end

		if ped.invasionMood == "ShelterCheer" then
			if isAlienThreat and threatPos ~= nil and threatDist <= 34.0 then
				ped.invasionMood = "FleeSprint"
				ped.fleeElapsed = 0
				ped.threatPos = threatPos
				ped.dir = chooseSafeFleeDirection(ped, threatPos)
				ped.fleeDirFlipCooldown = 0.75
				ped.model:SetAttribute("InvasionMood", "FleeSprint")
				if isParentOrAdult then
					setCitizenEvacGesture(ped, ANIM_PARENT_URGENT_EVAC_GESTURE, true, nearChildNow, false)
				else
					setCitizenEvacGesture(ped, "", false, false, false)
				end
				NPCAppearanceFactory.ApplyEmotionalExpression(ped.model, "Panic")
				continue
			end

			ped.invasionTimer -= clampedDt
			if ped.invasionTimer <= 0 then
				ped.invasionMood = "Calm"
				ped.invasionTimer = 0
				ped.fleeElapsed = 0
				ped.postCheerCooldown = 4.5
				ped.shelterRestTimer = SHELTER_CALM_REST_DURATION
				ped.model:SetAttribute("InvasionMood", "Calm")
				setCitizenEvacGesture(ped, "", false, false, true)
				NPCAppearanceFactory.ApplyEmotionalExpression(ped.model, "Calm")
				local csCalm = pedCross[ped]
				if csCalm then
					pickNextCrossing(ped, csCalm)
				end
			else
				ped.phase += clampedDt * 9.5
				updatePedLOD(ped, playerRoots, clampedDt)
				local cheerHop = math.abs(math.sin(ped.phase)) * 0.20 * s
				local acrossOffset = ped.side * (SIDEWALK_OFFSET + ped.lateral)
				local rawCheerPos = if ped.axis == "NS"
					then Vector3.new(ped.roadLine + acrossOffset + ped.leapOffset.X, ped.baseGroundY + cheerHop, ped.posAlong + ped.leapOffset.Z)
					else Vector3.new(ped.posAlong + ped.leapOffset.X, ped.baseGroundY + cheerHop, ped.roadLine + acrossOffset + ped.leapOffset.Z)
				local safeCheerPos, safeAlong = clampPedOutsideBuildings(rawCheerPos, ped.axis, ped.roadLine, ped.side)
				ped.posAlong = safeAlong

				local heroPos: Vector3? = nil
				local bestHeroDist = 135.0
				for _, def in ipairs(activeDefenders) do
					local d = (def.pos - safeCheerPos).Magnitude
					if d < bestHeroDist then
						bestHeroDist = d
						heroPos = def.pos
					end
				end

				local cheerYaw: number
				if heroPos then
					local toHero = heroPos - safeCheerPos
					cheerYaw = if (toHero.X * toHero.X + toHero.Z * toHero.Z) > 0.01
						then math.atan2(-toHero.X, -toHero.Z)
						else 0
				else
					cheerYaw = if ped.axis == "NS"
						then (if ped.dir > 0 then math.pi else 0)
						else (if ped.dir > 0 then -math.pi * 0.5 else math.pi * 0.5)
				end
				ped.root.CFrame = CFrame.new(safeCheerPos.X, safeCheerPos.Y + ped.leapOffset.Y, safeCheerPos.Z) * CFrame.Angles(0, cheerYaw, 0)
				continue
			end
		end

		-- Calm shelter rest pause after CitizenShelterReliefCheer before resuming sidewalk stroll
		if ped.shelterRestTimer > 0 then
			ped.phase += clampedDt * 2.4
			updatePedLOD(ped, playerRoots, clampedDt)
			local restBreathY = math.sin(ped.phase) * 0.03 * s
			local acrossOffset = ped.side * (SIDEWALK_OFFSET + ped.lateral)
			local rawRestPos = if ped.axis == "NS"
				then Vector3.new(ped.roadLine + acrossOffset + ped.leapOffset.X, ped.baseGroundY + restBreathY, ped.posAlong + ped.leapOffset.Z)
				else Vector3.new(ped.posAlong + ped.leapOffset.X, ped.baseGroundY + restBreathY, ped.roadLine + acrossOffset + ped.leapOffset.Z)
			local safeRestPos, safeAlong = clampPedOutsideBuildings(rawRestPos, ped.axis, ped.roadLine, ped.side)
			ped.posAlong = safeAlong

			local heroPos: Vector3? = nil
			local bestHeroDist = 115.0
			for _, def in ipairs(activeDefenders) do
				local d = (def.pos - safeRestPos).Magnitude
				if d < bestHeroDist then
					bestHeroDist = d
					heroPos = def.pos
				end
			end
			local restYaw = if heroPos and ((heroPos.X - safeRestPos.X) ^ 2 + (heroPos.Z - safeRestPos.Z) ^ 2) > 0.01
				then math.atan2(-(heroPos.X - safeRestPos.X), -(heroPos.Z - safeRestPos.Z))
				else (if ped.axis == "NS"
					then (if ped.dir > 0 then math.pi else 0)
					else (if ped.dir > 0 then -math.pi * 0.5 else math.pi * 0.5))
			ped.root.CFrame = CFrame.new(safeRestPos.X, safeRestPos.Y + ped.leapOffset.Y, safeRestPos.Z) * CFrame.Angles(0, restYaw, 0)
			continue
		end

		ped.phase += clampedDt * 8.5
		local speedMult = if ped.dodgeCooldown > 1.5 then 2.2 else 1.0
		tryEnqueuePedPath(ped, playerRoots)
		if followPedPath(ped, clampedDt, speedMult) then
			updatePedLOD(ped, playerRoots, clampedDt)
			continue
		end
		-- R2-W3 crosswalk state machine (only for registered crosser groups)
		local cs = pedCross[ped]
		local moving = true
		local acrossT = 0 -- 0 = own sidewalk, 1 = opposite sidewalk
		local crossYawSign = 0
		if cs then
			if cs.state == "walk" then
				local distAhead = (cs.targetCoord - ped.posAlong) * ped.dir
				if distAhead < -8 or distAhead > 4000 then
					pickNextCrossing(ped, cs) -- wrapped around the city limit or recycled past the target
				elseif distAhead <= CROSS_CORNER + cs.waitOffset then
					ped.posAlong = cs.targetCoord - ped.dir * (CROSS_CORNER + cs.waitOffset)
					cs.state = "wait"
					moving = false
				end
			elseif cs.state == "wait" then
				moving = false
				if pedCrossingPhase(ped) == "Red" and (os.clock() - phaseChangedAt) < CROSS_MAX_START_AGE then
					cs.state = "cross"
					cs.t = 0
				end
			elseif cs.state == "cross" then
				moving = false
				cs.t = math.min(1, cs.t + (ped.walkSpeed * speedMult * clampedDt) / CROSS_WIDTH)
				acrossT = cs.t
				crossYawSign = -ped.side
				if cs.t >= 1 then
					ped.side = -ped.side
					cs.skip = math.abs(math.floor(ped.posAlong)) % 2 -- cross again after 1-2 blocks
					pickNextCrossing(ped, cs)
				end
			end
		end
		if moving then
			ped.posAlong += ped.dir * ped.walkSpeed * speedMult * clampedDt
		end
		if ped.posAlong > CITY_LIMIT then
			ped.posAlong = -CITY_LIMIT
		elseif ped.posAlong < -CITY_LIMIT then
			ped.posAlong = CITY_LIMIT
		end

		-- LOD swap (near full rig / far silhouette) + walk cycle on whichever rig is bound
		updatePedLOD(ped, playerRoots, clampedDt)
		local idle = cs ~= nil and cs.state == "wait" and ped.dodgeCooldown <= 0
		-- Limb swing is client-side (PedestrianAnimClient reads the root's displacement); the server only bobs the root

		local bob = if idle then 0 else math.abs(math.sin(ped.phase)) * 0.25 * s
		-- across-road offset: own sidewalk line -> opposite sidewalk line while crossing
		local acrossOffset = ped.side * (SIDEWALK_OFFSET + ped.lateral) * (1 - 2 * acrossT)
		local basePos: Vector3
		local yaw: number
		if ped.axis == "NS" then
			basePos = Vector3.new(ped.roadLine + acrossOffset, ped.baseGroundY + bob, ped.posAlong)
			yaw = if crossYawSign ~= 0 then (if crossYawSign > 0 then -math.pi * 0.5 else math.pi * 0.5) elseif ped.dir > 0 then math.pi else 0
		else
			basePos = Vector3.new(ped.posAlong, ped.baseGroundY + bob, ped.roadLine + acrossOffset)
			yaw = if crossYawSign ~= 0 then (if crossYawSign > 0 then math.pi else 0) elseif ped.dir > 0 then -math.pi * 0.5 else math.pi * 0.5
		end

		ped.root.CFrame = CFrame.new(basePos + ped.leapOffset) * CFrame.Angles(0, yaw, 0)
	end

	-- Update 24 Concert Dancers & Christmas Partygoers waving glowing neon sticks
	for _, dancer in ipairs(aiPartyDancers) do
		dancer.phase += clampedDt * 6.5
		local bounce = math.abs(math.sin(dancer.phase)) * 0.55
		local wave = math.sin(dancer.phase * 1.4) * math.rad(38)
		dancer.leftArmWeld.C0 = CFrame.new(-1.12, 0.55, 0) * CFrame.Angles(math.rad(145) + wave, 0, math.rad(-18))
		dancer.rightArmWeld.C0 = CFrame.new(1.12, 0.55, 0) * CFrame.Angles(math.rad(145) - wave, 0, math.rad(18))
		dancer.root.CFrame = CFrame.lookAt(
			dancer.basePos + Vector3.new(0, bounce, 0),
			Vector3.new(dancer.lookAtPos.X, dancer.basePos.Y + bounce, dancer.lookAtPos.Z)
		)
	end
end)

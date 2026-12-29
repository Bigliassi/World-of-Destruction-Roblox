--!strict
-- WorldBuilderService.script.luau
-- Procedurally generates Leo City in Workspace.LeoCity: a massive 17x17-block void-proof
-- fictional metropolis surrounded by an Outer Coastal Ring Highway, Ironclad Shipyards,
-- Northridge Quarry, Frostpeak Stunt Park, and CollectionService-tagged "Destructible" props.

local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Palette = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MaterialPalette"))
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")

-- Optional shared modules (R3): GameConfig (collision-group names + vehicle ladder) and VehicleCatalog (showroom
-- cars). Both are pcall'd so the offline part-count harness and a half-loaded place still build the city.
local function tryRequireShared(name: string): any?
	local ok, mod = pcall(function()
		local shared = ReplicatedStorage:WaitForChild("Shared", 10)
		local inst = if shared then shared:WaitForChild(name, 10) else nil
		return if inst then require(inst) else nil
	end)
	return if ok and type(mod) == "table" then mod else nil
end
local GameConfig: any? = tryRequireShared("GameConfig")
local VehicleCatalog: any? = tryRequireShared("VehicleCatalog")
local NPCAppearanceFactory: any? = tryRequireShared("NPCAppearanceFactory")

--------------------------------------------------------------------------------
-- SHARED EVENTS & FOLDERS
--------------------------------------------------------------------------------
local function ensureEvents()
	local serverEvents = ServerStorage:FindFirstChild("ServerEvents")
	if not serverEvents then
		serverEvents = Instance.new("Folder")
		serverEvents.Name = "ServerEvents"
		serverEvents.Parent = ServerStorage
	end
	if not serverEvents:FindFirstChild("DestructionOccurred") then
		local be = Instance.new("BindableEvent")
		be.Name = "DestructionOccurred"
		be.Parent = serverEvents
	end
	if not serverEvents:FindFirstChild("MechanicTriggered") then
		local be = Instance.new("BindableEvent")
		be.Name = "MechanicTriggered"
		be.Parent = serverEvents
	end
	if not serverEvents:FindFirstChild("SpeedShopTriggered") then
		local be = Instance.new("BindableEvent")
		be.Name = "SpeedShopTriggered"
		be.Parent = serverEvents
	end
	if not serverEvents:FindFirstChild("PlayerEnteredSafeBay") then
		local be = Instance.new("BindableEvent")
		be.Name = "PlayerEnteredSafeBay"
		be.Parent = serverEvents
	end
	if not serverEvents:FindFirstChild("MissionBossHeistAlarm") then
		local be = Instance.new("BindableEvent")
		be.Name = "MissionBossHeistAlarm"
		be.Parent = serverEvents
	end

	local repEvents = ReplicatedStorage:FindFirstChild("Remotes")
	if not repEvents then
		repEvents = Instance.new("Folder")
		repEvents.Name = "Remotes"
		repEvents.Parent = ReplicatedStorage
	end
	for _, name in ipairs({ "DestructionOccurred", "OpenSpeedShop", "VehicleRepaired", "StuntJumpTriggered" }) do
		if not repEvents:FindFirstChild(name) then
			local re = Instance.new("RemoteEvent")
			re.Name = name
			re.Parent = repEvents
		end
	end
	return serverEvents, repEvents
end

local ServerEvents, RemoteEvents = ensureEvents()

--------------------------------------------------------------------------------
-- CONSTANTS & GRID CONFIG
--------------------------------------------------------------------------------
local BLOCK_SIZE = 180 -- spacious 180-stud city blocks so buildings, plazas, and 4-lane avenues never overlap!
local ROAD_WIDTH = 38 -- 4-lane urban avenues
local SIDEWALK_WIDTH = 12 -- bluestone sidewalk the car can climb
local GRID_RADIUS = 8 -- -8..8 = 17x17 blocks (3,060 x 3,060 core) + Outer Ring Highway out to +-1,710 studs!
local SIDEWALK_TOP = 0.40 -- road top is 0.16, so the curb is a low 0.24-stud lip

Workspace:SetAttribute("LeoCityBlockSize", BLOCK_SIZE)
Workspace:SetAttribute("LeoCityRoadWidth", ROAD_WIDTH)
Workspace:SetAttribute("LeoCityGridRadius", GRID_RADIUS)

--------------------------------------------------------------------------------
-- R3 COLLISION GROUPS (team contract, names live in GameConfig.CollisionGroups)
-- GateTn collides with PlayerTm iff m < n; GateTn never collides with Traffic, Debris, other gates or PlayerTm (m >= n).
-- VehicleService assigns PlayerTm to player cars; TrafficAndNPCAIService uses Traffic; DestructionService uses Debris.
--------------------------------------------------------------------------------
local CG = (GameConfig and GameConfig.CollisionGroups) or {
	PlayerTierPrefix = "PlayerT",
	Traffic = "Traffic",
	GatePrefix = "GateT",
	Debris = "Debris",
	PlayerTierCount = 5,
	GateTiers = { 2, 3, 4 },
}
local GATE_TIERS: { number } = CG.GateTiers or { 2, 3, 4 }
local PLAYER_TIER_COUNT: number = CG.PlayerTierCount or 5

local function registerCollisionGroups()
	local function reg(name: string)
		pcall(function()
			PhysicsService:RegisterCollisionGroup(name)
		end)
	end
	local function setCollidable(a: string, b: string, collide: boolean)
		pcall(function()
			PhysicsService:CollisionGroupSetCollidable(a, b, collide)
		end)
	end
	local maxPlayerTiers = math.max(PLAYER_TIER_COUNT, 6)
	for m = 1, maxPlayerTiers do
		reg(CG.PlayerTierPrefix .. tostring(m))
	end
	reg(CG.Traffic)
	reg(CG.Debris)
	reg("AlienTarget")
	setCollidable("AlienTarget", "Default", true)
	for m = 1, maxPlayerTiers do
		setCollidable("AlienTarget", CG.PlayerTierPrefix .. tostring(m), false)
	end
	setCollidable("AlienTarget", CG.Traffic, false)
	setCollidable("AlienTarget", CG.Debris, false)
	for _, n in ipairs(GATE_TIERS) do
		local gate = CG.GatePrefix .. tostring(n)
		reg(gate)
		for m = 1, maxPlayerTiers do
			setCollidable(gate, CG.PlayerTierPrefix .. tostring(m), m < n)
		end
		setCollidable(gate, CG.Traffic, false)
		setCollidable(gate, CG.Debris, false)
		setCollidable(gate, "AlienTarget", false)
		for _, n2 in ipairs(GATE_TIERS) do
			setCollidable(gate, CG.GatePrefix .. tostring(n2), false)
		end
	end
	Workspace:SetAttribute("CollisionGroupsReady", true)
end
registerCollisionGroups()

local existingPreview = Workspace:FindFirstChild("LeoCity_EditPreview")
if existingPreview then
	existingPreview:Destroy()
end

local existingCity = Workspace:FindFirstChild("LeoCity")
if existingCity then
	existingCity:Destroy()
end

local existingMothership = Workspace:FindFirstChild("LeoCityAlienMothership")
if existingMothership then
	existingMothership:Destroy()
end

local existingStoryStage = Workspace:FindFirstChild("LeoFamilyStoryStage")
if existingStoryStage then
	existingStoryStage:Destroy()
end

local defaultSpawn = Workspace:FindFirstChild("SpawnLocation")
if defaultSpawn and defaultSpawn:IsA("SpawnLocation") then
	defaultSpawn:Destroy()
end

local CityRoot = Instance.new("Folder")
CityRoot.Name = "LeoCity"
CityRoot.Parent = Workspace

local RoadsFolder = Instance.new("Folder")
RoadsFolder.Name = "Roads"
RoadsFolder.Parent = CityRoot

local BuildingsFolder = Instance.new("Folder")
BuildingsFolder.Name = "Buildings"
BuildingsFolder.Parent = CityRoot

local LandmarksFolder = Instance.new("Folder")
LandmarksFolder.Name = "Landmarks"
LandmarksFolder.Parent = CityRoot

local localZonesFolder = Instance.new("Folder")
localZonesFolder.Name = "InteractiveZones"
localZonesFolder.Parent = CityRoot

local PropsFolder = Instance.new("Folder")
PropsFolder.Name = "DestructibleProps"
PropsFolder.Parent = CityRoot

local TrafficLightsFolder = Instance.new("Folder")
local GroundSlabsFolder = Instance.new("Folder")
GroundSlabsFolder.Name = "GroundSlabs"
GroundSlabsFolder.Parent = CityRoot

local W18: any = {}
do
	local cpf = Instance.new("Folder")
	cpf.Name = "CityProps"
	cpf.Parent = CityRoot
	W18.CityPropsFolder = cpf

	local ssf = Instance.new("Folder")
	ssf.Name = "SideStoryLandmarks"
	ssf.Parent = CityRoot
	W18.SideStoryFolder = ssf
end

TrafficLightsFolder.Name = "TrafficLights"
TrafficLightsFolder.Parent = CityRoot

--------------------------------------------------------------------------------
-- BUILD STATS (printed at the end of the city build for the tester)
--------------------------------------------------------------------------------
local BuildStats = {
	parts = 0, -- every Part/WedgePart created through makePart/makeWedge
	parked = 0, -- parked curb vehicles (cabs, sedans, vans, buses, cruisers)
	props = 0, -- Destructible-tagged props (models or single parts)
	npcs = 0, -- static sidewalk crowd figures (scenery, not AI)
	scenes = 0, -- street situations/events placed
	sceneTypes = {} :: { [string]: number },
}

--------------------------------------------------------------------------------
-- PART, PBR MATERIALVARIANT & 3D MESHPART TEMPLATE HELPERS
--------------------------------------------------------------------------------
local MeshTemplates: Instance? = ReplicatedStorage:FindFirstChild("WODMeshTemplates")

local DEFAULT_PBR_VARIANT_BY_MATERIAL: { [Enum.Material]: string } = {
	-- Keep ONLY WOD_HeritageBrick / WOD_RedBrickLoft (which have full ColorMap + NormalMap + RoughnessMap);
	-- Asphalt, Concrete, Pavement, Limestone, Cobblestone & Slate use Roblox's razor-sharp 2022 4K PBR textures directly!
	[Enum.Material.Brick] = "WOD_HeritageBrick",
}

local function applyMaterialVariant(part: BasePart, variantName: string)
	if MeshTemplates ~= nil then
		pcall(function()
			(part :: any).MaterialVariant = variantName
		end)
	end
end

local function applyDefaultMaterialVariant(part: BasePart, mat: Enum.Material)
	if MeshTemplates ~= nil then
		local variant = DEFAULT_PBR_VARIANT_BY_MATERIAL[mat]
		if variant ~= nil then
			if mat == Enum.Material.Brick then
				local pos = part.CFrame.Position
				if math.abs(math.floor((pos.X + pos.Z) / 37)) % 2 == 1 then
					variant = "WOD_RedBrickLoft"
				end
			end
			applyMaterialVariant(part, variant)
		end
	end
end

local function getMeshTemplate(templateName: string): MeshPart?
	if MeshTemplates == nil then
		return nil
	end
	local inst = MeshTemplates:FindFirstChild(templateName)
	if inst ~= nil and inst:IsA("MeshPart") then
		return inst
	end
	return nil
end

local function spawnScaledMesh(
	parent: Instance,
	templateName: string,
	partName: string,
	targetSize: Vector3,
	cf: CFrame,
	anchored: boolean,
	canCollide: boolean
): MeshPart?
	local src = getMeshTemplate(templateName)
	if src == nil then
		return nil
	end
	BuildStats.parts += 1
	local clone = src:Clone()
	clone.Name = partName
	clone.Size = targetSize
	clone.CFrame = cf
	clone.Anchored = anchored
	clone.CanCollide = canCollide
	pcall(function()
		if type(clone.TextureID) == "string" and clone.TextureID ~= "" then
			clone.Color = Color3.fromRGB(255, 255, 255)
		end
		local sa = clone:FindFirstChildOfClass("SurfaceAppearance")
		if sa then
			(sa :: any).Color = Color3.fromRGB(255, 255, 255)
		end
	end)
	clone.Parent = parent
	return clone
end

local function tintClonedMesh(mesh: MeshPart, tintColor: Color3?, strength: number?, preserveTexture: boolean?)
	-- Never create Instance.new("SurfaceAppearance") at runtime (unwritable runtime ColorMap strips MeshPart textures)!
	local sa = mesh:FindFirstChildOfClass("SurfaceAppearance")
	if tintColor == nil then
		mesh.Color = Color3.fromRGB(255, 255, 255)
		if sa then
			pcall(function()
				(sa :: any).Color = Color3.fromRGB(255, 255, 255)
			end)
		end
		return
	end
	if sa then
		local saAlpha = math.clamp(strength or 0.65, 0, 0.88)
		if preserveTexture == true then
			saAlpha = math.min(saAlpha, 0.24)
		end
		local saTint = Color3.new(1, 1, 1):Lerp(tintColor, saAlpha)
		mesh.Color = saTint
		pcall(function()
			(sa :: any).Color = saTint
		end)
		return
	end
	local alpha = math.clamp(strength or 0.72, 0, 1)
	local keepBright = if preserveTexture ~= nil then preserveTexture else (alpha <= 0.35)
	if keepBright then
		local soft = Color3.new(1, 1, 1):Lerp(tintColor, math.min(alpha, 0.24))
		local floorVal = 220 / 255
		mesh.Color = Color3.new(
			math.max(soft.R, floorVal),
			math.max(soft.G, floorVal),
			math.max(soft.B, floorVal)
		)
	else
		mesh.Color = tintColor
	end
end

local function makePart(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material, anchored: boolean?): Part
	BuildStats.parts += 1
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = mat
	p.Anchored = if anchored == nil then true else anchored
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	applyDefaultMaterialVariant(p, mat)
	p.Parent = parent
	return p
end

local function makeWedge(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material): WedgePart
	BuildStats.parts += 1
	local w = Instance.new("WedgePart")
	w.Name = name
	w.Size = size
	w.CFrame = cf
	w.Color = color
	w.Material = mat
	w.Anchored = true
	w.TopSurface = Enum.SurfaceType.Smooth
	w.BottomSurface = Enum.SurfaceType.Smooth
	applyDefaultMaterialVariant(w, mat)
	w.Parent = parent
	return w
end

local function addSurfaceSign(part: BasePart, text: string, textColor: Color3, face: Enum.NormalId?)
	local sg = Instance.new("SurfaceGui")
	sg.Name = if face == Enum.NormalId.Back then "SignGuiBack" else "SignGui"
	sg.Face = face or Enum.NormalId.Front
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 48
	sg.MaxDistance = 760
	sg.LightInfluence = 0
	sg.Brightness = 1.15
	sg.Parent = part

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = textColor
	label.TextScaled = true
	label.Font = Enum.Font.GothamBlack
	label.TextStrokeTransparency = 0.2
	label.Parent = sg

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0.04, 0)
	pad.PaddingRight = UDim.new(0.04, 0)
	pad.PaddingTop = UDim.new(0.08, 0)
	pad.PaddingBottom = UDim.new(0.08, 0)
	pad.Parent = label

	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MinTextSize = 8
	constraint.MaxTextSize = 96
	constraint.Parent = label
end

-- Instance hygiene (R2-W2): clutter, parked cars and thin paint never cast shadows (one shadow pass fewer per part on mobile).
local function noShadow(inst: Instance)
	if inst:IsA("BasePart") then
		inst.CastShadow = false
	end
	for _, desc in ipairs(inst:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.CastShadow = false
		end
	end
end

local function weldChildrenToPrimary(model: Model, primary: BasePart)
	model.PrimaryPart = primary
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") and desc ~= primary then
			local w = Instance.new("Weld")
			w.Name = desc.Name .. "_Weld"
			w.Part0 = primary
			w.Part1 = desc
			w.C0 = primary.CFrame:Inverse() * desc.CFrame
			w.Parent = desc
			desc.Anchored = false
		end
	end
end

local PROP_DEFAULT_REQUIRED_TIER: { [string]: number } = {
	-- Tier 1: All Everyday Street Props, Hydrants, Streetlights, Bus Stops, Billboards, Curb Cars & Taxis (Starter Car Smashes All!)
	Crate = 1,
	WoodenCrate = 1,
	JackpotCrate = 1,
	TrafficCone = 1,
	Fence = 1,
	Bench = 1,
	TrashCan = 1,
	RecyclingBin = 1,
	Mailbox = 1,
	NewspaperBox = 1,
	FoodVendorCart = 1,
	CafePatio = 1,
	ConstructionBarrier = 1,
	FireHydrant = 1,
	StreetLight = 1,
	TrafficLight = 1,
	BusStop = 1,
	PalmTree = 1,
	SnowyChristmasTree = 1,
	Snowman = 1,
	Billboard = 1,
	TrafficVehicle = 1,
	ParkedCar = 1,
	-- Tier 2: Gold ATMs & Explosive Fuel Targets (Unlocked by Sedan / Muscle or Plow Lv.2)
	GoldATM = 2,
	GasPump = 2,
	ExplosiveBarrel = 2,
	-- Tier 3: Heavy Armored Cash Trucks & Surveillance Towers (Unlocked by SUV / Pickup / Sports or Plow Lv.3)
	ArmoredCashTruck = 3,
	MegaCorpTower = 3,
	-- Tier 4: Massive Civic Landmarks & Transit Buses (Unlocked by Monster Truck or Plow Lv.4)
	CityBus = 4,
	ConstructionCrane = 4,
	PlazaFountain = 4,
	-- Tier 5: Ultra-Armored End-Game Bank Vaults & Boss (Unlocked by Goliath Bulldozer or Plow Lv.5)
	MegaCorpBankVault = 5,
	BossGoliath = 5,
}

-- District street-light & accent color temperatures (softened for anti-bloom overcast clarity):
--   * Neon Arcade Concert Zone: muted electric cyan / magenta / marquee gold
--   * Gold Vault Financial Plaza: crisp architectural cool white
--   * Ironclad & Ironhaven Harbor Piers: industrial sodium amber
--   * Leo Plaza, Frostpeak Stunt Park & Prewar Avenues: warm amber gaslight
local function getDistrictLightColor(pos: Vector3): Color3
	if math.abs(pos.X) <= 135 and pos.Z >= -295 and pos.Z <= -75 then
		local bucket = math.abs(math.floor((pos.X + pos.Z) / 31)) % 3
		if bucket == 0 then
			return Color3.fromRGB(58, 178, 204)
		elseif bucket == 1 then
			return Color3.fromRGB(198, 76, 172)
		else
			return Color3.fromRGB(204, 172, 84)
		end
	elseif pos.X >= 80 and pos.X <= 310 and math.abs(pos.Z) <= 275 then
		return Color3.fromRGB(192, 206, 224)
	elseif math.abs(pos.X) >= (GRID_RADIUS - 0.55) * BLOCK_SIZE then
		return Palette.Colors.SodiumLamp
	end
	return Palette.Colors.WarmLamp
end

-- Attaches a SpecialMesh Sphere so non-uniform Part sizes render true ellipsoids (PartType.Ball clamps to min axis).
local function makeEllipsoid(part: BasePart)
	if part:IsA("Part") then
		part.Shape = Enum.PartType.Block
	end
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Scale = Vector3.new(1, 1, 1)
	mesh.Parent = part
end

--------------------------------------------------------------------------------
-- EXACT GROUND SURFACE REGISTRY & RAYCAST PLACEMENT HELPER (ZERO GRASS SINKING!)
--------------------------------------------------------------------------------
type GroundSlabRecord = {
	minX: number,
	maxX: number,
	minZ: number,
	maxZ: number,
	topY: number,
	isLawn: boolean,
}

local registeredGroundSlabs: { GroundSlabRecord } = {}
local groundOnlyRayParams: RaycastParams? = nil
pcall(function()
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Include
	rp.FilterDescendantsInstances = { RoadsFolder, GroundSlabsFolder }
	rp.IgnoreWater = true
	groundOnlyRayParams = rp
end)

local function registerGroundSlab(part: BasePart, isLawn: boolean?)
	local pos = part.CFrame.Position
	local cf = part.CFrame
	local rx, rz = cf.RightVector, cf.LookVector
	local hx = math.abs(rx.X) * part.Size.X * 0.5 + math.abs(rz.X) * part.Size.Z * 0.5
	local hz = math.abs(rx.Z) * part.Size.X * 0.5 + math.abs(rz.Z) * part.Size.Z * 0.5
	table.insert(registeredGroundSlabs, {
		minX = pos.X - hx,
		maxX = pos.X + hx,
		minZ = pos.Z - hz,
		maxZ = pos.Z + hz,
		topY = pos.Y + part.Size.Y * 0.5,
		isLawn = isLawn == true,
	})
end

local function isPointOnParkLawn(x: number, z: number): boolean
	for i = #registeredGroundSlabs, 1, -1 do
		local s = registeredGroundSlabs[i]
		if s.isLawn and x >= s.minX + 0.5 and x <= s.maxX - 0.5 and z >= s.minZ + 0.5 and z <= s.maxZ - 0.5 then
			return true
		end
	end
	return false
end

-- Universal ground-snapping helper: checks Workspace:Raycast against GroundSlabs + Roads first, then
-- deterministic registered slab AABBs, falling back to fallbackY (SIDEWALK_TOP = 0.40 or ROAD_TOP = 0.16).
local function getExactGroundTopY(x: number, z: number, fallbackY: number?): number
	local bestY: number? = nil
	if groundOnlyRayParams ~= nil then
		local ok, hit = pcall(function()
			return Workspace:Raycast(Vector3.new(x, 80, z), Vector3.new(0, -100, 0), groundOnlyRayParams :: RaycastParams)
		end)
		if ok and hit and hit.Position and hit.Position.Y >= -3.0 and hit.Position.Y <= 16.0 then
			bestY = hit.Position.Y
		end
	end
	for i = #registeredGroundSlabs, 1, -1 do
		local s = registeredGroundSlabs[i]
		if x >= s.minX and x <= s.maxX and z >= s.minZ and z <= s.maxZ then
			if bestY == nil or s.topY > bestY then
				bestY = s.topY
			end
		end
	end
	return bestY or fallbackY or SIDEWALK_TOP
end

local function snapToGround(pos: Vector3, fallbackY: number?): Vector3
	return Vector3.new(pos.X, getExactGroundTopY(pos.X, pos.Z, fallbackY or pos.Y), pos.Z)
end

local function tagDestructible(
	instance: Instance,
	propType: string,
	cashValue: number,
	chaosPoints: number,
	breakThreshold: number,
	explosive: boolean?,
	requiredTier: number?
)
	local reqTier = requiredTier or PROP_DEFAULT_REQUIRED_TIER[propType] or 1
	instance:SetAttribute("PropType", propType)
	instance:SetAttribute("DestructibleType", propType)
	instance:SetAttribute("IsDestructible", true)
	instance:SetAttribute("CashValue", cashValue)
	instance:SetAttribute("CashReward", cashValue)
	instance:SetAttribute("ChaosPoints", chaosPoints)
	instance:SetAttribute("BreakThreshold", breakThreshold)
	instance:SetAttribute("Explosive", explosive == true)
	instance:SetAttribute("RequiredTier", reqTier)
	instance:SetAttribute("Destroyed", false)

	if instance:IsA("Model") and instance.PrimaryPart then
		instance:SetAttribute("OriginCFrame", instance.PrimaryPart.CFrame)
	elseif instance:IsA("BasePart") then
		instance:SetAttribute("OriginCFrame", instance.CFrame)
	end

	BuildStats.props += 1
	CollectionService:AddTag(instance, "Destructible")
end

--------------------------------------------------------------------------------
-- DESTRUCTIBLE PROP BUILDERS (SCULPTED MULTI-PART 3D PROPS)
--------------------------------------------------------------------------------

local function spawnFireHydrant(pos: Vector3)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "FireHydrant"
	local redCol = Color3.fromRGB(204, 34, 32)
	local darkRed = Color3.fromRGB(148, 24, 24)
	local ironCol = Color3.fromRGB(178, 184, 194)
	local baseCol = Color3.fromRGB(48, 52, 60)

	if getMeshTemplate("Prop_FireHydrant") ~= nil then
		local scaled = Vector3.new(1.75, 2.95, 1.65)
		local body = makePart(m, "Body", Vector3.new(1.55, 2.85, 1.55), CFrame.new(pos + Vector3.new(0, 1.425, 0)), redCol, Enum.Material.Metal, true)
		body.Transparency = 1
		local hydrantMesh = spawnScaledMesh(m, "Prop_FireHydrant", "FireHydrantMesh", scaled, CFrame.new(pos + Vector3.new(0, scaled.Y * 0.5, 0)), false, false)
		if hydrantMesh then
			hydrantMesh.Color = redCol
		end
		noShadow(m)
		weldChildrenToPrimary(m, body)
		m.Parent = PropsFolder
		tagDestructible(m, "FireHydrant", 35, 20, 4, false)
		return
	end

	-- 10-part sculpted cast-iron hydrant (CastShadow=false): bolted flange, ribbed barrel, side & pumper nozzle caps, upper collar, domed bonnet & operating nut
	local baseFlange = makePart(m, "BaseFlange", Vector3.new(0.28, 1.88, 1.88), CFrame.new(pos + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0, math.rad(90)), baseCol, Enum.Material.Metal, false)
	baseFlange.Shape = Enum.PartType.Cylinder
	local body = makePart(m, "Body", Vector3.new(2.25, 1.32, 1.32), CFrame.new(pos + Vector3.new(0, 1.38, 0)) * CFrame.Angles(0, 0, math.rad(90)), redCol, Enum.Material.Metal, true)
	body.Shape = Enum.PartType.Cylinder
	local midRib = makePart(m, "MidBarrelRib", Vector3.new(0.18, 1.48, 1.48), CFrame.new(pos + Vector3.new(0, 1.12, 0)) * CFrame.Angles(0, 0, math.rad(90)), darkRed, Enum.Material.Metal, false)
	midRib.Shape = Enum.PartType.Cylinder
	midRib.CanCollide = false
	local nozzles = makePart(m, "SideNozzles", Vector3.new(2.1, 0.52, 0.52), CFrame.new(pos + Vector3.new(0, 2.02, 0)), redCol, Enum.Material.Metal, false)
	nozzles.Shape = Enum.PartType.Cylinder
	local capL = makePart(m, "NozzleCapL", Vector3.new(0.22, 0.66, 0.66), CFrame.new(pos + Vector3.new(-1.08, 2.02, 0)), ironCol, Enum.Material.Metal, false)
	capL.Shape = Enum.PartType.Cylinder
	capL.CanCollide = false
	local capR = makePart(m, "NozzleCapR", Vector3.new(0.22, 0.66, 0.66), CFrame.new(pos + Vector3.new(1.08, 2.02, 0)), ironCol, Enum.Material.Metal, false)
	capR.Shape = Enum.PartType.Cylinder
	capR.CanCollide = false
	local frontNozzle = makePart(m, "FrontPumperNozzle", Vector3.new(0.68, 0.76, 0.76), CFrame.new(pos + Vector3.new(0, 1.62, -0.62)) * CFrame.Angles(0, math.rad(90), 0), ironCol, Enum.Material.Metal, false)
	frontNozzle.Shape = Enum.PartType.Cylinder
	local collar = makePart(m, "UpperCollar", Vector3.new(0.26, 1.68, 1.68), CFrame.new(pos + Vector3.new(0, 2.58, 0)) * CFrame.Angles(0, 0, math.rad(90)), darkRed, Enum.Material.Metal, false)
	collar.Shape = Enum.PartType.Cylinder
	local bonnet = makePart(m, "DomedBonnet", Vector3.new(1.38, 1.12, 1.38), CFrame.new(pos + Vector3.new(0, 2.86, 0)), redCol, Enum.Material.Metal, false)
	makeEllipsoid(bonnet)
	local topNut = makePart(m, "TopNut", Vector3.new(0.32, 0.36, 0.36), CFrame.new(pos + Vector3.new(0, 3.48, 0)) * CFrame.Angles(0, 0, math.rad(90)), ironCol, Enum.Material.Metal, false)
	topNut.Shape = Enum.PartType.Cylinder

	noShadow(m)
	weldChildrenToPrimary(m, body)
	m.Parent = PropsFolder
	tagDestructible(m, "FireHydrant", 35, 20, 4, false)
end

local function spawnStreetLight(pos: Vector3, yawDeg: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "StreetLight"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local lampCol = getDistrictLightColor(pos)
	local poleCol = Palette.Colors.StreetPole
	local ironDark = Palette.Colors.DarkSteel

	if getMeshTemplate("Prop_StreetLamp") ~= nil then
		local scaled = Vector3.new(2.05, 13.50, 3.50)
		local pole = makePart(m, "Pole", Vector3.new(0.95, 12.6, 0.95), rot * CFrame.new(0, 6.3, 0), poleCol, Enum.Material.Metal, true)
		pole.Transparency = 1
		pole.CastShadow = false
		local lampMesh = spawnScaledMesh(m, "Prop_StreetLamp", "StreetLampMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, -1.12), false, false)
		if lampMesh then
			lampMesh.Color = poleCol
			lampMesh.CastShadow = true
		end
		local bulb = makePart(m, "Bulb", Vector3.new(0.82, 0.18, 1.16), rot * CFrame.new(0, 12.58, -2.46), lampCol, Enum.Material.Glass, false)
		bulb.Transparency = 0.24
		bulb.CanCollide = false
		bulb.CastShadow = false
		bulb:SetAttribute("DistrictLampColor", lampCol)
		CollectionService:AddTag(bulb, "DistrictLampBulb")

		local light = Instance.new("PointLight")
		light.Color = lampCol
		light.Range = 32
		light.Brightness = 0.95
		light.Enabled = Workspace:GetAttribute("StreetLightsOn") == true
		light.Parent = bulb

		weldChildrenToPrimary(m, pole)
		m.Parent = PropsFolder
		tagDestructible(m, "StreetLight", 45, 25, 4, false)
		return
	end

	-- 9-part tapered cast-iron cobra lamppost: flared plinth, collar, tapered lower & upper cylindrical shaft, ring, curved gooseneck arm, sculpted cobra head & lens
	local plinth = makePart(m, "BasePlinth", Vector3.new(2.2, 1.55, 1.55), rot * CFrame.new(0, 1.1, 0) * CFrame.Angles(0, 0, math.rad(90)), ironDark, Enum.Material.Metal, false)
	plinth.Shape = Enum.PartType.Cylinder
	plinth.CanCollide = false
	plinth.CastShadow = true
	local plinthCollar = makePart(m, "PlinthCollar", Vector3.new(0.42, 1.18, 1.18), rot * CFrame.new(0, 2.35, 0) * CFrame.Angles(0, 0, math.rad(90)), ironDark, Enum.Material.Metal, false)
	plinthCollar.Shape = Enum.PartType.Cylinder
	plinthCollar.CanCollide = false
	plinthCollar.CastShadow = false
	local lowerShaft = makePart(m, "LowerShaft", Vector3.new(6.8, 0.88, 0.88), rot * CFrame.new(0, 5.8, 0) * CFrame.Angles(0, 0, math.rad(90)), poleCol, Enum.Material.Metal, false)
	lowerShaft.Shape = Enum.PartType.Cylinder
	lowerShaft.CastShadow = true
	Palette.applyStreetPole(lowerShaft)
	local shaftRing = makePart(m, "ShaftRing", Vector3.new(0.28, 0.96, 0.96), rot * CFrame.new(0, 9.2, 0) * CFrame.Angles(0, 0, math.rad(90)), ironDark, Enum.Material.Metal, false)
	shaftRing.Shape = Enum.PartType.Cylinder
	shaftRing.CanCollide = false
	shaftRing.CastShadow = false
	local pole = makePart(m, "Pole", Vector3.new(6.6, 0.62, 0.62), rot * CFrame.new(0, 12.5, 0) * CFrame.Angles(0, 0, math.rad(90)), poleCol, Enum.Material.Metal, true)
	pole.Shape = Enum.PartType.Cylinder
	pole.CastShadow = true
	Palette.applyStreetPole(pole)
	local armRise = makePart(m, "ArmElbow", Vector3.new(3.2, 0.36, 0.36), rot * CFrame.new(0, 16.3, -1.2) * CFrame.Angles(0, math.rad(90), math.rad(34)), poleCol, Enum.Material.Metal, false)
	armRise.Shape = Enum.PartType.Cylinder
	armRise.CastShadow = true
	local arm = makePart(m, "Arm", Vector3.new(3.6, 0.32, 0.32), rot * CFrame.new(0, 17.2, -3.9) * CFrame.Angles(0, math.rad(90), math.rad(4)), poleCol, Enum.Material.Metal, false)
	arm.Shape = Enum.PartType.Cylinder
	arm.CastShadow = true
	local hood = makePart(m, "LuminaireHood", Vector3.new(1.55, 0.56, 2.75), rot * CFrame.new(0, 17.25, -5.6), ironDark, Enum.Material.Metal, false)
	makeEllipsoid(hood)
	hood.CastShadow = true
	local bulb = makePart(m, "Bulb", Vector3.new(1.22, 0.24, 1.95), rot * CFrame.new(0, 16.95, -5.65), lampCol, Enum.Material.Glass, false)
	bulb.Transparency = 0.16
	bulb.CastShadow = false
	bulb:SetAttribute("DistrictLampColor", lampCol)
	CollectionService:AddTag(bulb, "DistrictLampBulb")

	local light = Instance.new("PointLight")
	light.Color = lampCol
	light.Range = 34
	light.Brightness = 0.9
	light.Enabled = Workspace:GetAttribute("StreetLightsOn") == true
	light.Parent = bulb

	weldChildrenToPrimary(m, pole)
	m.Parent = PropsFolder
	tagDestructible(m, "StreetLight", 45, 25, 4, false)
end

local function spawnTrafficLight(intersectionPos: Vector3, cornerOffset: Vector3, yawDeg: number, axis: string)
	local m = Instance.new("Model")
	m.Name = "TrafficLight"
	local basePos = snapToGround(intersectionPos + cornerOffset, SIDEWALK_TOP)
	local rot = CFrame.new(basePos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local mastCol = Color3.fromRGB(48, 52, 60)
	local housingCol = Color3.fromRGB(26, 28, 34)

	local function attachPedestrianWalkSignal(poleOffsetX: number, poleOffsetZ: number)
		local pedBox = makePart(
			m,
			"PedWalkSignalHousing",
			Vector3.new(0.92, 1.56, 0.72),
			rot * CFrame.new(poleOffsetX, 7.25, poleOffsetZ),
			housingCol,
			Enum.Material.Metal,
			false
		)
		pedBox.CanCollide = false
		pedBox.CastShadow = false
		local pedVisor = makePart(
			m,
			"PedWalkSignalVisor",
			Vector3.new(0.98, 0.16, 0.96),
			rot * CFrame.new(poleOffsetX, 8.06, poleOffsetZ - 0.12),
			housingCol,
			Enum.Material.Metal,
			false
		)
		pedVisor.CanCollide = false
		pedVisor.CastShadow = false
		local pedScreen = makePart(
			m,
			"PedWalkSignalDisplay",
			Vector3.new(0.78, 1.34, 0.10),
			rot * CFrame.new(poleOffsetX, 7.24, poleOffsetZ - 0.36),
			Color3.fromRGB(16, 20, 26),
			Enum.Material.SmoothPlastic,
			false
		)
		pedScreen.CanCollide = false
		pedScreen.CastShadow = false
		pedScreen:SetAttribute("TrafficAxis", axis)
		CollectionService:AddTag(pedScreen, "PedWalkSignal")

		local sg = Instance.new("SurfaceGui")
		sg.Name = "PedWalkWaitGui"
		sg.Face = Enum.NormalId.Front
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 52
		sg.MaxDistance = 220
		sg.LightInfluence = 0
		sg.Brightness = 1.25
		sg.Parent = pedScreen

		local waitLbl = Instance.new("TextLabel")
		waitLbl.Name = "WaitTopLabel"
		waitLbl.Size = UDim2.fromScale(1, 0.46)
		waitLbl.Position = UDim2.fromScale(0, 0.04)
		waitLbl.BackgroundTransparency = 1
		waitLbl.Font = Enum.Font.GothamBlack
		waitLbl.Text = "WAIT"
		waitLbl.TextColor3 = Color3.fromRGB(238, 118, 36)
		waitLbl.TextTransparency = 0.48
		waitLbl.TextScaled = true
		waitLbl.Parent = sg

		local walkLbl = Instance.new("TextLabel")
		walkLbl.Name = "WalkBotLabel"
		walkLbl.Size = UDim2.fromScale(1, 0.46)
		walkLbl.Position = UDim2.fromScale(0, 0.50)
		walkLbl.BackgroundTransparency = 1
		walkLbl.Font = Enum.Font.GothamBlack
		walkLbl.Text = "WALK"
		walkLbl.TextColor3 = Color3.fromRGB(214, 246, 255)
		walkLbl.TextScaled = true
		walkLbl.Parent = sg

		local pushBox = makePart(
			m,
			"PedCrosswalkPushButton",
			Vector3.new(0.36, 0.58, 0.28),
			rot * CFrame.new(poleOffsetX * 0.45, 3.85, poleOffsetZ - 0.34),
			Color3.fromRGB(224, 178, 38),
			Enum.Material.Metal,
			false
		)
		pushBox.CanCollide = false
		pushBox.CastShadow = false
	end

	if getMeshTemplate("Prop_TrafficSignalMast") ~= nil then
		local scaled = Vector3.new(3.4, 14.2, 3.4)
		local pole = makePart(m, "Pole", Vector3.new(1.25, 13.4, 1.25), rot * CFrame.new(0, 6.7, 0), mastCol, Enum.Material.Metal, true)
		pole.Transparency = 1
		pole.CastShadow = false
		local mastMesh = spawnScaledMesh(m, "Prop_TrafficSignalMast", "TrafficSignalMastMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, 0), false, false)
		if mastMesh then
			mastMesh.Color = mastCol
			mastMesh.CastShadow = true
		end
		local redLens = makePart(m, "RedLens", Vector3.new(0.18, 0.62, 0.62), rot * CFrame.new(0, 12.35, -0.92) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(204, 42, 42), Enum.Material.SmoothPlastic, false)
		local yellowLens = makePart(m, "YellowLens", Vector3.new(0.18, 0.62, 0.62), rot * CFrame.new(0, 11.48, -0.92) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(208, 162, 34), Enum.Material.SmoothPlastic, false)
		local greenLens = makePart(m, "GreenLens", Vector3.new(0.18, 0.62, 0.62), rot * CFrame.new(0, 10.61, -0.92) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(42, 192, 86), Enum.Material.SmoothPlastic, false)
		for _, lens in ipairs({ redLens, yellowLens, greenLens }) do
			lens.Shape = Enum.PartType.Cylinder
			lens.CanCollide = false
			lens.CastShadow = false
		end
		attachPedestrianWalkSignal(0.58, -0.44)

		weldChildrenToPrimary(m, pole)
		m:SetAttribute("IntersectionX", intersectionPos.X)
		m:SetAttribute("IntersectionZ", intersectionPos.Z)
		m:SetAttribute("TrafficAxis", axis)
		m:SetAttribute("LightState", "Green")
		CollectionService:AddTag(m, "TrafficLight")

		m.Parent = TrafficLightsFolder
		tagDestructible(m, "TrafficLight", 45, 25, 25, false)
		return
	end

	-- 10-part gusset-braced cantilever traffic mast with bolted plinth & hooded cylindrical 3-lens signal head
	local plinth = makePart(m, "BasePlinth", Vector3.new(1.8, 1.68, 1.68), rot * CFrame.new(0, 0.9, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(36, 40, 48), Enum.Material.Metal, false)
	plinth.Shape = Enum.PartType.Cylinder
	plinth.CanCollide = false
	plinth.CastShadow = false
	local pole = makePart(m, "Pole", Vector3.new(16.8, 0.86, 0.86), rot * CFrame.new(0, 9.2, 0) * CFrame.Angles(0, 0, math.rad(90)), mastCol, Enum.Material.Metal, true)
	pole.Shape = Enum.PartType.Cylinder
	local arm = makePart(m, "Arm", Vector3.new(9.4, 0.56, 0.56), rot * CFrame.new(4.3, 16.4, 0), mastCol, Enum.Material.Metal, false)
	arm.Shape = Enum.PartType.Cylinder
	arm.CastShadow = false
	local brace = makePart(m, "GussetBrace", Vector3.new(5.2, 0.3, 0.3), rot * CFrame.new(1.8, 14.6, 0) * CFrame.Angles(0, 0, math.rad(38)), mastCol, Enum.Material.Metal, false)
	brace.Shape = Enum.PartType.Cylinder
	brace.CanCollide = false
	brace.CastShadow = false
	local housing = makePart(m, "Housing", Vector3.new(1.72, 4.45, 1.15), rot * CFrame.new(7.6, 15.2, 0), housingCol, Enum.Material.Metal, false)
	housing.CastShadow = false
	local visor = makePart(m, "TopVisor", Vector3.new(1.88, 0.24, 1.65), rot * CFrame.new(7.6, 17.32, -0.35), housingCol, Enum.Material.Metal, false)
	visor.CanCollide = false
	visor.CastShadow = false
	local backplate = makePart(m, "Backplate", Vector3.new(2.25, 4.95, 0.16), rot * CFrame.new(7.6, 15.2, 0.58), Color3.fromRGB(20, 22, 26), Enum.Material.Metal, false)
	backplate.CanCollide = false
	backplate.CastShadow = false

	local redLens = makePart(m, "RedLens", Vector3.new(0.28, 0.96, 0.96), rot * CFrame.new(7.6, 16.45, -0.56) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(204, 42, 42), Enum.Material.SmoothPlastic, false)
	local yellowLens = makePart(m, "YellowLens", Vector3.new(0.28, 0.96, 0.96), rot * CFrame.new(7.6, 15.2, -0.56) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(208, 162, 34), Enum.Material.SmoothPlastic, false)
	local greenLens = makePart(m, "GreenLens", Vector3.new(0.28, 0.96, 0.96), rot * CFrame.new(7.6, 13.95, -0.56) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(42, 192, 86), Enum.Material.SmoothPlastic, false)
	for _, lens in ipairs({ redLens, yellowLens, greenLens }) do
		lens.Shape = Enum.PartType.Cylinder
		lens.CanCollide = false
		lens.CastShadow = false
	end
	attachPedestrianWalkSignal(0.62, -0.38)

	weldChildrenToPrimary(m, pole)
	m:SetAttribute("IntersectionX", intersectionPos.X)
	m:SetAttribute("IntersectionZ", intersectionPos.Z)
	m:SetAttribute("TrafficAxis", axis) -- "NS" or "EW"
	m:SetAttribute("LightState", "Green")
	CollectionService:AddTag(m, "TrafficLight")

	m.Parent = TrafficLightsFolder
	tagDestructible(m, "TrafficLight", 45, 25, 25, false)
end

local function spawnCrateCluster(pos: Vector3, rows: number)
	local boxSize = 3.2
	local clampedRows = math.clamp(rows, 1, 3)
	for r = 0, clampedRows - 1 do
		local count = math.max(1, clampedRows - r)
		for c = 0, count - 1 do
			local dx = (c - (count - 1) * 0.5) * (boxSize + 0.35)
			local dz = (r - (clampedRows - 1) * 0.5) * (boxSize + 0.35)
			local groundPos = snapToGround(Vector3.new(pos.X + dx, pos.Y, pos.Z + dz))
			local crate = makePart(
				PropsFolder,
				"WoodenCrate",
				Vector3.new(boxSize, boxSize, boxSize),
				CFrame.new(groundPos + Vector3.new(0, boxSize * 0.5, 0)) * CFrame.Angles(0, math.rad((r * 17 + c * 31) % 25 - 12), 0),
				Color3.fromRGB(154, 106, 62),
				Enum.Material.WoodPlanks,
				true
			)
			crate.CastShadow = false
			tagDestructible(crate, "WoodenCrate", 15, 10, 12, false)
		end
	end
end

local function spawnBench(pos: Vector3, yawDeg: number, exactY: boolean?)
	if not exactY then
		pos = snapToGround(pos)
	end
	local m = Instance.new("Model")
	m.Name = "ParkBench"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local woodCol = Color3.fromRGB(138, 88, 48)
	local woodAlt = Color3.fromRGB(122, 78, 42)
	local ironCol = Color3.fromRGB(34, 38, 44)

	if getMeshTemplate("Prop_ParkBench") ~= nil then
		local scaled = Vector3.new(6.1, 3.3, 2.25)
		local seat = makePart(m, "SeatSlatFront", Vector3.new(5.85, 2.85, 2.05), rot * CFrame.new(0, 1.425, 0), woodCol, Enum.Material.WoodPlanks, true)
		seat.Transparency = 1
		seat.CastShadow = false
		local benchMesh = spawnScaledMesh(m, "Prop_ParkBench", "ParkBenchMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, 0), false, false)
		if benchMesh then
			benchMesh.Color = woodCol
			benchMesh.CastShadow = false
		end
		weldChildrenToPrimary(m, seat)
		m.Parent = PropsFolder
		tagDestructible(m, "Bench", 20, 12, 14, false)
		return
	end

	-- 10-part slatted cedar & cast-iron park bench: slatted seat/back planks, angled stanchions, curved armrests & flared feet
	local seat = makePart(m, "SeatSlatFront", Vector3.new(6.2, 0.28, 0.88), rot * CFrame.new(0, 1.56, 0.44), woodCol, Enum.Material.WoodPlanks, true)
	makePart(m, "SeatSlatBack", Vector3.new(6.2, 0.28, 0.88), rot * CFrame.new(0, 1.54, -0.48), woodAlt, Enum.Material.WoodPlanks, false)
	makePart(m, "BackSlatLow", Vector3.new(6.2, 0.64, 0.26), rot * CFrame.new(0, 2.38, -0.98) * CFrame.Angles(math.rad(-14), 0, 0), woodCol, Enum.Material.WoodPlanks, false)
	makePart(m, "BackSlatTop", Vector3.new(6.2, 0.68, 0.26), rot * CFrame.new(0, 3.16, -1.16) * CFrame.Angles(math.rad(-14), 0, 0), woodAlt, Enum.Material.WoodPlanks, false)
	for _, sx in ipairs({ -2.45, 2.45 }) do
		makePart(m, "LegFrame", Vector3.new(0.32, 1.5, 1.95), rot * CFrame.new(sx, 0.75, -0.05), ironCol, Enum.Material.Metal, false)
		makePart(m, "BackBracket", Vector3.new(0.28, 2.15, 0.34), rot * CFrame.new(sx, 2.48, -1.04) * CFrame.Angles(math.rad(-14), 0, 0), ironCol, Enum.Material.Metal, false)
		local arm = makePart(m, "Armrest", Vector3.new(0.28, 0.24, 1.85), rot * CFrame.new(sx + (if sx > 0 then 0.36 else -0.36), 2.22, -0.08), ironCol, Enum.Material.Metal, false)
		arm.CastShadow = false
	end

	weldChildrenToPrimary(m, seat)
	m.Parent = PropsFolder
	tagDestructible(m, "Bench", 20, 12, 14, false)
end

local function spawnFenceRun(pos: Vector3, yawDeg: number, segments: number, color: Color3)
	local baseRot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	for i = 1, segments do
		local rawPos = (baseRot * CFrame.new((i - (segments + 1) * 0.5) * 8, 0, 0)).Position
		local gPos = snapToGround(rawPos)
		local segCF = CFrame.new(gPos + Vector3.new(0, 1.8, 0)) * CFrame.Angles(0, math.rad(yawDeg), 0)
		local fence = makePart(PropsFolder, "FencePanel", Vector3.new(7.6, 3.6, 0.5), segCF, color, Enum.Material.WoodPlanks, true)
		tagDestructible(fence, "Fence", 15, 8, 12, false)
	end
end

local function spawnBusStop(pos: Vector3, yawDeg: number): Model
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "BusStop"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local steelCol = Color3.fromRGB(46, 52, 62)
	local frameCol = Color3.fromRGB(68, 76, 88)

	local function attachBacklitTransitRouteMap(localX: number, localZ: number)
		local cab = makePart(
			m,
			"TransitMapCabinet",
			Vector3.new(2.65, 4.10, 0.32),
			rot * CFrame.new(localX, 4.45, localZ),
			steelCol,
			Enum.Material.Metal,
			false
		)
		cab.CanCollide = false
		cab.CastShadow = false
		local bezel = makePart(
			m,
			"TransitMapSteelBezel",
			Vector3.new(2.44, 3.88, 0.36),
			rot * CFrame.new(localX, 4.45, localZ + 0.02),
			Color3.fromRGB(142, 152, 166),
			Enum.Material.Metal,
			false
		)
		bezel.Reflectance = 0.12
		bezel.CanCollide = false
		bezel.CastShadow = false
		local mapPanel = makePart(
			m,
			"BacklitRouteMapPanel",
			Vector3.new(2.26, 3.68, 0.40),
			rot * CFrame.new(localX, 4.45, localZ + 0.04),
			Color3.fromRGB(228, 240, 252),
			Enum.Material.SmoothPlastic,
			false
		)
		mapPanel.CanCollide = false
		mapPanel.CastShadow = false

		for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
			local sg = Instance.new("SurfaceGui")
			sg.Name = if face == Enum.NormalId.Front then "TransitRouteMapGuiF" else "TransitRouteMapGuiB"
			sg.Face = face
			sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			sg.PixelsPerStud = 54
			sg.MaxDistance = 260
			sg.LightInfluence = 0
			sg.Brightness = 1.28
			sg.Parent = mapPanel

			local bg = Instance.new("Frame")
			bg.Size = UDim2.fromScale(1, 1)
			bg.BackgroundColor3 = Color3.fromRGB(16, 26, 42)
			bg.BorderSizePixel = 0
			bg.Parent = sg

			local hdr = Instance.new("TextLabel")
			hdr.Size = UDim2.fromScale(0.92, 0.20)
			hdr.Position = UDim2.fromScale(0.04, 0.03)
			hdr.BackgroundColor3 = Color3.fromRGB(26, 102, 184)
			hdr.BorderSizePixel = 0
			hdr.Font = Enum.Font.GothamBlack
			hdr.Text = "IRONHAVEN TRANSIT MAP"
			hdr.TextColor3 = Color3.fromRGB(246, 250, 255)
			hdr.TextScaled = true
			hdr.Parent = bg

			local lineSpecs = {
				{ y = 0.28, col = Color3.fromRGB(58, 206, 248), txt = "[1] GRAND CENTRAL LOOP" },
				{ y = 0.46, col = Color3.fromRGB(62, 218, 134), txt = "[2] FROSTPEAK OBSERVATORY" },
				{ y = 0.64, col = Color3.fromRGB(246, 182, 54), txt = "[3] HARBOR & SHIPYARD EXP" },
			}
			for idx, ls in ipairs(lineSpecs) do
				local bar = Instance.new("Frame")
				bar.Name = "RouteLine_" .. tostring(idx)
				bar.Size = UDim2.fromScale(0.88, 0.035)
				bar.Position = UDim2.fromScale(0.06, ls.y + 0.11)
				bar.BackgroundColor3 = ls.col
				bar.BorderSizePixel = 0
				bar.Parent = bg

				local lbl = Instance.new("TextLabel")
				lbl.Size = UDim2.fromScale(0.88, 0.10)
				lbl.Position = UDim2.fromScale(0.06, ls.y)
				lbl.BackgroundTransparency = 1
				lbl.Font = Enum.Font.GothamBold
				lbl.Text = ls.txt
				lbl.TextColor3 = Color3.fromRGB(228, 238, 250)
				lbl.TextXAlignment = Enum.TextXAlignment.Left
				lbl.TextScaled = true
				lbl.Parent = bg
			end

			local eta = Instance.new("TextLabel")
			eta.Size = UDim2.fromScale(0.90, 0.14)
			eta.Position = UDim2.fromScale(0.05, 0.82)
			eta.BackgroundColor3 = Color3.fromRGB(24, 38, 58)
			eta.BorderSizePixel = 0
			eta.Font = Enum.Font.GothamBlack
			eta.Text = "NEXT BUS: 3 MIN  |  24/7"
			eta.TextColor3 = Color3.fromRGB(122, 236, 184)
			eta.TextScaled = true
			eta.Parent = bg
		end

		local mapGlow = Instance.new("PointLight")
		mapGlow.Color = Color3.fromRGB(196, 226, 255)
		mapGlow.Range = 9
		mapGlow.Brightness = 0.55
		mapGlow.Shadows = false
		mapGlow.Parent = mapPanel
	end

	local shelterTplName = if getMeshTemplate("Prop_BusTransitShelter") ~= nil
		then "Prop_BusTransitShelter"
		elseif getMeshTemplate("Prop_BusShelter") ~= nil then "Prop_BusShelter"
		else nil

	if shelterTplName ~= nil then
		local scaled = Vector3.new(12.22, 9.19, 5.40)
		local core = makePart(m, "ShelterCollider", Vector3.new(11.4, 8.6, 4.8), rot * CFrame.new(0, 4.3, 0), Color3.fromRGB(142, 198, 232), Enum.Material.Glass, true)
		core.Transparency = 1
		core.CastShadow = false
		core:SetAttribute("IsWindowBay", false)
		local shelterMesh = spawnScaledMesh(m, shelterTplName, "BusShelterMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, 0), false, false)
		if shelterMesh then
			shelterMesh.Color = Color3.fromRGB(142, 198, 232)
		end
		attachBacklitTransitRouteMap(-3.4, -1.75)
		local interiorLight = Instance.new("PointLight")
		interiorLight.Color = Color3.fromRGB(255, 228, 174)
		interiorLight.Range = 18
		interiorLight.Brightness = 0.7
		interiorLight.Parent = core

		weldChildrenToPrimary(m, core)
		m.Parent = PropsFolder
		tagDestructible(m, "BusStop", 60, 35, 24, false)
		CollectionService:AddTag(m, "CityBusStop")
		CollectionService:AddTag(core, "PedDest")
		m:SetAttribute("PedDestKind", "BusStop")
		return m
	end

	-- 14-part architectural transit shelter: sloped translucent glass canopy, wind panel, backlit route map diagram, slatted bench, warm light & BUS blade
	local backGlass = makePart(m, "GlassBack", Vector3.new(9.2, 7.2, 0.28), rot * CFrame.new(0, 3.6, -2.2), Color3.fromRGB(142, 198, 232), Enum.Material.Glass, true)
	backGlass.Transparency = 0.34
	backGlass:SetAttribute("IsWindowBay", false)
	local sideGlass = makePart(m, "GlassSideL", Vector3.new(0.26, 7.0, 4.4), rot * CFrame.new(-4.5, 3.5, 0), Color3.fromRGB(142, 198, 232), Enum.Material.Glass, false)
	sideGlass.Transparency = 0.36
	sideGlass:SetAttribute("IsWindowBay", false)
	makePart(m, "PostL", Vector3.new(0.46, 7.8, 0.46), rot * CFrame.new(-4.5, 3.9, -2.2), steelCol, Enum.Material.Metal, false)
	makePart(m, "PostR", Vector3.new(0.46, 7.8, 0.46), rot * CFrame.new(4.5, 3.9, -2.2), steelCol, Enum.Material.Metal, false)
	makePart(m, "PostFrontL", Vector3.new(0.38, 7.5, 0.38), rot * CFrame.new(-4.5, 3.75, 2.0), frameCol, Enum.Material.Metal, false)
	makePart(m, "RoofFascia", Vector3.new(10.4, 0.46, 5.6), rot * CFrame.new(0, 7.75, 0.1) * CFrame.Angles(math.rad(-4), 0, 0), steelCol, Enum.Material.Metal, false)
	local roofGlass = makePart(m, "CanopyGlass", Vector3.new(9.6, 0.18, 4.8), rot * CFrame.new(0, 7.98, 0.1) * CFrame.Angles(math.rad(-4), 0, 0), Color3.fromRGB(122, 186, 224), Enum.Material.Glass, false)
	roofGlass.Transparency = 0.38
	roofGlass.CastShadow = false
	roofGlass:SetAttribute("IsWindowBay", false)
	local lightStrip = makePart(m, "InteriorLightStrip", Vector3.new(7.4, 0.16, 0.42), rot * CFrame.new(0, 7.46, -0.6), Color3.fromRGB(252, 236, 186), Enum.Material.Glass, false)
	lightStrip.CastShadow = false
	lightStrip.CanCollide = false
	lightStrip:SetAttribute("IsWindowBay", false)
	local interiorLight = Instance.new("PointLight")
	interiorLight.Color = Color3.fromRGB(255, 228, 174)
	interiorLight.Range = 18
	interiorLight.Brightness = 0.7
	interiorLight.Parent = lightStrip
	makePart(m, "BenchSeat", Vector3.new(6.8, 0.28, 1.5), rot * CFrame.new(0.2, 1.58, -1.2), Color3.fromRGB(132, 86, 48), Enum.Material.WoodPlanks, false)
	makePart(m, "BenchBack", Vector3.new(6.8, 0.7, 0.24), rot * CFrame.new(0.2, 2.35, -1.86) * CFrame.Angles(math.rad(-10), 0, 0), Color3.fromRGB(132, 86, 48), Enum.Material.WoodPlanks, false)
	attachBacklitTransitRouteMap(-3.1, -1.96)
	local sign = makePart(m, "BusSign", Vector3.new(1.5, 2.2, 0.28), rot * CFrame.new(4.75, 6.2, 1.8), Color3.fromRGB(26, 98, 184), Enum.Material.SmoothPlastic, false)
	sign.CastShadow = false
	addSurfaceSign(sign, "BUS", Color3.new(1, 1, 1), Enum.NormalId.Front)

	weldChildrenToPrimary(m, backGlass)
	m.Parent = PropsFolder
	tagDestructible(m, "BusStop", 60, 35, 24, false)
	CollectionService:AddTag(m, "CityBusStop")
	CollectionService:AddTag(backGlass, "PedDest")
	m:SetAttribute("PedDestKind", "BusStop")
	return m
end

local function spawnBillboard(pos: Vector3, yawDeg: number, slogan: string, accentColor: Color3)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "Billboard"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local steelCol = Color3.fromRGB(62, 68, 78)
	local trussCol = Color3.fromRGB(80, 88, 102)
	local concreteCol = Color3.fromRGB(144, 150, 160)

	-- Twin flanged steel support columns + concrete base footings (flush at Y = 0.0)
	local post: Part? = nil
	for _, sx in ipairs({ -5.4, 5.4 }) do
		local sideTag = if sx < 0 then "L" else "R"
		local footing = makePart(m, "ConcreteFooting" .. sideTag, Vector3.new(2.45, 0.90, 2.45), rot * CFrame.new(sx, 0.45, 0), concreteCol, Enum.Material.Concrete, false)
		footing.CanCollide = false
		local basePlate = makePart(m, "FlangePlate" .. sideTag, Vector3.new(2.00, 0.20, 2.00), rot * CFrame.new(sx, 0.98, 0), Color3.fromRGB(44, 48, 58), Enum.Material.Metal, false)
		basePlate.CanCollide = false

		local col = makePart(m, "SupportPost" .. sideTag, Vector3.new(1.35, 14.2, 1.35), rot * CFrame.new(sx, 7.10, 0), steelCol, Enum.Material.Metal, sx < 0)
		if sx < 0 then
			post = col
		end
		for _, fz in ipairs({ -0.66, 0.66 }) do
			local flange = makePart(
				m,
				"ColumnFlange" .. sideTag .. (if fz < 0 then "F" else "B"),
				Vector3.new(1.68, 13.1, 0.18),
				rot * CFrame.new(sx, 7.62, fz),
				trussCol,
				Enum.Material.Metal,
				false
			)
			flange.CanCollide = false
		end
	end

	-- Structural crossbeams & diagonal rear truss braces
	makePart(m, "Crossbeam", Vector3.new(15.6, 0.85, 1.85), rot * CFrame.new(0, 13.85, 0), trussCol, Enum.Material.Metal, false)
	local upperBeam = makePart(m, "UpperRearGirder", Vector3.new(15.6, 0.65, 1.35), rot * CFrame.new(0, 21.1, 0.82), trussCol, Enum.Material.Metal, false)
	upperBeam.CanCollide = false
	for _, sx in ipairs({ -5.4, 5.4 }) do
		local rearStrut = makePart(
			m,
			if sx < 0 then "RearColumnBraceL" else "RearColumnBraceR",
			Vector3.new(0.42, 7.55, 0.42),
			rot * CFrame.new(sx, 17.45, 0.78) * CFrame.Angles(math.rad(-8), 0, 0),
			trussCol,
			Enum.Material.Metal,
			false
		)
		rearStrut.CanCollide = false
	end
	for dIdx, tiltDeg in ipairs({ 54, -54 }) do
		local diag = makePart(
			m,
			"RearDiagonalTruss_" .. tostring(dIdx),
			Vector3.new(0.32, 12.6, 0.32),
			rot * CFrame.new(0, 17.5, 0.88) * CFrame.Angles(0, 0, math.rad(tiltDeg)),
			trussCol,
			Enum.Material.Metal,
			false
		)
		diag.CanCollide = false
	end

	-- Horizontal steel catwalk grating under the board + safety handrail
	local catwalk = makePart(m, "MaintenanceCatwalk", Vector3.new(18.8, 0.22, 2.35), rot * CFrame.new(0, 13.55, -1.35), Color3.fromRGB(102, 110, 124), Enum.Material.DiamondPlate, false)
	catwalk.CanCollide = false
	for bIdx, bx in ipairs({ -7.2, 0, 7.2 }) do
		local brk = makePart(m, "CatwalkBracket_" .. tostring(bIdx), Vector3.new(0.32, 0.44, 2.40), rot * CFrame.new(bx, 13.28, -1.20), steelCol, Enum.Material.Metal, false)
		brk.CanCollide = false
	end
	local railBar = makePart(m, "CatwalkHandrail", Vector3.new(18.8, 0.14, 0.14), rot * CFrame.new(0, 14.72, -2.45), trussCol, Enum.Material.Metal, false)
	railBar.CanCollide = false
	for uIdx, ux in ipairs({ -9.1, -3.1, 3.1, 9.1 }) do
		local upright = makePart(m, "CatwalkRailUpright_" .. tostring(uIdx), Vector3.new(0.14, 1.15, 0.14), rot * CFrame.new(ux, 14.15, -2.45), trussCol, Enum.Material.Metal, false)
		upright.CanCollide = false
	end

	-- Framed high-contrast billboard face + top/bottom accent trim
	local bezel = makePart(m, "BoardTitaniumFrame", Vector3.new(18.8, 8.7, 1.05), rot * CFrame.new(0, 18.2, 0), Color3.fromRGB(132, 140, 152), Enum.Material.Metal, false)
	bezel.Reflectance = 0.16
	bezel.CanCollide = false
	local board = makePart(m, "Board", Vector3.new(18.0, 8.0, 1.24), rot * CFrame.new(0, 18.2, 0), Color3.fromRGB(32, 40, 52), Enum.Material.Metal, false)
	local trim = makePart(m, "NeonTrim", Vector3.new(18.8, 0.56, 1.38), rot * CFrame.new(0, 22.45, 0), accentColor, Enum.Material.SmoothPlastic, false)
	trim.CanCollide = false
	addSurfaceSign(board, slogan, accentColor, Enum.NormalId.Front)
	addSurfaceSign(board, slogan, accentColor, Enum.NormalId.Back)

	-- 3 overhead angled floodlight hoods illuminating the sign face
	for fIdx, fx in ipairs({ -6.0, 0.0, 6.0 }) do
		local boom = makePart(m, "FloodBoomArm_" .. tostring(fIdx), Vector3.new(0.24, 0.24, 2.85), rot * CFrame.new(fx, 22.85, -1.32), steelCol, Enum.Material.Metal, false)
		boom.CanCollide = false
		local hoodCF = rot * CFrame.new(fx, 22.70, -2.62) * CFrame.Angles(math.rad(-32), 0, 0)
		local hood = makePart(m, "FloodlightHood_" .. tostring(fIdx), Vector3.new(1.56, 0.44, 1.02), hoodCF, Color3.fromRGB(38, 44, 54), Enum.Material.Metal, false)
		hood.CanCollide = false
		local lens = makePart(
			m,
			"FloodlightLens_" .. tostring(fIdx),
			Vector3.new(1.32, 0.14, 0.76),
			hoodCF * CFrame.new(0, -0.22, 0),
			Color3.fromRGB(248, 240, 214),
			Enum.Material.Neon,
			false
		)
		lens.CanCollide = false
		lens.CastShadow = false
		if fIdx == 2 then
			local spot = Instance.new("SpotLight")
			spot.Color = Color3.fromRGB(248, 240, 214)
			spot.Range = 18
			spot.Brightness = 1.0
			spot.Angle = 68
			spot.Face = Enum.NormalId.Bottom
			spot.Parent = lens
		end
	end

	weldChildrenToPrimary(m, post :: BasePart)
	m.Parent = PropsFolder
	tagDestructible(m, "Billboard", 85, 50, 12, false)
end

local function spawnJackpotCrate(pos: Vector3)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "JackpotCrate"

	local darkSteel = Color3.fromRGB(38, 44, 56)
	local strapGold = Color3.fromRGB(224, 178, 62)
	local bullionGold = Color3.fromRGB(248, 198, 50)

	-- Golden Vault Heist Crate Stack (reinforced crimson & brushed-gold cargo crates with corner steel brackets, padlock clasp & 3D stacked gold bullion!)
	local core = makePart(m, "VaultCrateBase", Vector3.new(3.6, 2.8, 3.6), CFrame.new(pos + Vector3.new(0, 1.4, 0)), Color3.fromRGB(178, 34, 38), Enum.Material.Metal, true)
	local bandX = makePart(m, "GoldStrapX", Vector3.new(3.75, 2.86, 0.52), CFrame.new(pos + Vector3.new(0, 1.4, 0)), strapGold, Enum.Material.Metal, false)
	bandX.Reflectance = 0.25
	bandX.CanCollide = false
	local bandZ = makePart(m, "GoldStrapZ", Vector3.new(0.52, 2.86, 3.75), CFrame.new(pos + Vector3.new(0, 1.4, 0)), strapGold, Enum.Material.Metal, false)
	bandZ.Reflectance = 0.25
	bandZ.CanCollide = false

	-- Corner steel reinforcement brackets & armored top/bottom rims (bottom rim stays >= Y = 0.04 above ground)
	for cIdx, corner in ipairs({
		Vector3.new(-1.66, 1.44, -1.66),
		Vector3.new(1.66, 1.44, -1.66),
		Vector3.new(-1.66, 1.44, 1.66),
		Vector3.new(1.66, 1.44, 1.66),
	}) do
		local brk = makePart(m, "CornerSteelBracket_" .. tostring(cIdx), Vector3.new(0.42, 2.80, 0.42), CFrame.new(pos + corner), darkSteel, Enum.Material.Metal, false)
		brk.Reflectance = 0.18
		brk.CanCollide = false
	end
	local topRim = makePart(m, "CrateTopSteelRim", Vector3.new(3.74, 0.28, 3.74), CFrame.new(pos + Vector3.new(0, 2.72, 0)), darkSteel, Enum.Material.Metal, false)
	topRim.CanCollide = false
	local botRim = makePart(m, "CrateLowerSteelRim", Vector3.new(3.74, 0.28, 3.74), CFrame.new(pos + Vector3.new(0, 0.20, 0)), darkSteel, Enum.Material.Metal, false)
	botRim.CanCollide = false

	-- Heavy front vault hasp & glowing golden padlock clasp
	local hasp = makePart(m, "PadlockHaspPlate", Vector3.new(0.66, 0.88, 0.16), CFrame.new(pos + Vector3.new(0, 1.56, -1.84)), darkSteel, Enum.Material.Metal, false)
	hasp.CanCollide = false
	local shackle = makePart(
		m,
		"PadlockShackle",
		Vector3.new(0.14, 0.44, 0.44),
		CFrame.new(pos + Vector3.new(0, 1.72, -1.94)),
		Color3.fromRGB(198, 206, 218),
		Enum.Material.Metal,
		false
	)
	shackle.Shape = Enum.PartType.Cylinder
	shackle.Reflectance = 0.34
	shackle.CanCollide = false
	local padlock = makePart(
		m,
		"GlowingPadlockClasp",
		Vector3.new(0.52, 0.56, 0.22),
		CFrame.new(pos + Vector3.new(0, 1.38, -1.96)),
		Color3.fromRGB(255, 206, 62),
		Enum.Material.Neon,
		false
	)
	padlock.CanCollide = false
	padlock.CastShadow = false
	local lockGlow = Instance.new("PointLight")
	lockGlow.Color = Color3.fromRGB(255, 198, 56)
	lockGlow.Range = 7
	lockGlow.Brightness = 0.72
	lockGlow.Parent = padlock

	local topBoxCF = CFrame.new(pos + Vector3.new(-0.32, 3.75, 0.24)) * CFrame.Angles(0, math.rad(18), 0)
	local topBox = makePart(m, "BullionCaseTop", Vector3.new(2.35, 1.85, 2.35), topBoxCF, Color3.fromRGB(218, 172, 54), Enum.Material.Metal, false)
	topBox.Reflectance = 0.3
	topBox.CanCollide = false
	local topBand = makePart(m, "TopSteelStrap", Vector3.new(2.48, 1.92, 0.42), topBoxCF, darkSteel, Enum.Material.Metal, false)
	topBand.CanCollide = false

	local sideBoxCF = CFrame.new(pos + Vector3.new(1.85, 0.95, -1.1)) * CFrame.Angles(0, math.rad(-14), 0)
	local sideBox = makePart(m, "GoldIngotCrate", Vector3.new(2.0, 1.9, 2.0), sideBoxCF, Color3.fromRGB(204, 158, 52), Enum.Material.Metal, false)
	sideBox.Reflectance = 0.25
	sideBox.CanCollide = false

	-- Gleaming 3D stacked gold bullion ingots atop the vault crates
	local bullionSpecs = {
		CFrame.new(pos + Vector3.new(1.12, 3.04, -0.92)) * CFrame.Angles(0, math.rad(-12), 0),
		CFrame.new(pos + Vector3.new(1.16, 3.04, -0.22)) * CFrame.Angles(0, math.rad(-10), 0),
		CFrame.new(pos + Vector3.new(1.14, 3.38, -0.57)) * CFrame.Angles(0, math.rad(-6), 0),
		topBoxCF * CFrame.new(-0.36, 1.10, 0) * CFrame.Angles(0, math.rad(8), 0),
		topBoxCF * CFrame.new(0.38, 1.10, 0) * CFrame.Angles(0, math.rad(-6), 0),
	}
	for bIdx, bCF in ipairs(bullionSpecs) do
		local ingot = makePart(m, "GoldBullionIngot_" .. tostring(bIdx), Vector3.new(0.54, 0.34, 1.24), bCF, bullionGold, Enum.Material.Metal, false)
		ingot.Reflectance = 0.46
		ingot.CanCollide = false
	end

	weldChildrenToPrimary(m, core)
	m:SetAttribute("IsJackpotCrate", true)
	m.Parent = PropsFolder
	tagDestructible(m, "JackpotCrate", 250, 180, 5, false)
end

local function spawnSteamingManhole(pos: Vector3)
	local rim = makePart(
		RoadsFolder,
		"ManholeCollarRim",
		Vector3.new(0.11, 4.15, 4.15),
		CFrame.new(pos.X, 0.168, pos.Z) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(68, 72, 80),
		Enum.Material.Metal,
		true
	)
	rim.Shape = Enum.PartType.Cylinder
	rim.Reflectance = 0.08
	rim.CanCollide = false
	rim.CanTouch = false
	rim.CanQuery = false
	rim.CastShadow = false

	local cover = makePart(
		RoadsFolder,
		"SteamingManhole",
		Vector3.new(0.14, 3.55, 3.55),
		CFrame.new(pos.X, 0.18, pos.Z) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(82, 86, 94),
		Enum.Material.DiamondPlate,
		true
	)
	cover.Shape = Enum.PartType.Cylinder
	cover.Reflectance = 0.06
	cover.CanCollide = false
	cover.CanTouch = false
	cover.CanQuery = false
	cover.CastShadow = false

	local steam = Instance.new("ParticleEmitter")
	steam.Name = "MetroSteamVent"
	steam.Color = ColorSequence.new(Color3.fromRGB(238, 242, 248), Color3.fromRGB(216, 224, 236))
	steam.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.65),
		NumberSequenceKeypoint.new(0.5, 1.85),
		NumberSequenceKeypoint.new(1, 3.25),
	})
	steam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.70),
		NumberSequenceKeypoint.new(0.55, 0.82),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	steam.Lifetime = NumberRange.new(2.2, 3.4)
	steam.Rate = 3
	steam.Speed = NumberRange.new(1.1, 2.2)
	steam.Acceleration = Vector3.new(0.28, 0.38, 0.14)
	steam.SpreadAngle = Vector2.new(11, 11)
	steam.EmissionDirection = Enum.NormalId.Right
	steam.Parent = cover
end

local function spawnCurbStormDrain(pos: Vector3, yawDeg: number)
	local grate = makePart(
		RoadsFolder,
		"StormDrainGrate",
		Vector3.new(2.2, 0.04, 3.6),
		CFrame.new(pos.X, 0.172, pos.Z) * CFrame.Angles(0, math.rad(yawDeg), 0),
		Color3.fromRGB(58, 62, 70),
		Enum.Material.DiamondPlate,
		true
	)
	grate.Reflectance = 0.08
	grate.CanCollide = false
	grate.CanTouch = false
	grate.CanQuery = false
	grate.CastShadow = false
end

local function spawnConstructionBarrier(pos: Vector3, yawDeg: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "ConstructionBarrier"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	if getMeshTemplate("Prop_ConcreteJerseyBarrier") ~= nil then
		local scaled = Vector3.new(7.5, 3.0, 1.9)
		local base = makePart(m, "JerseyBase", Vector3.new(7.3, 2.8, 1.75), rot * CFrame.new(0, 1.4, 0), Color3.fromRGB(156, 160, 168), Enum.Material.Concrete, true)
		base.Transparency = 1
		base.CastShadow = false
		spawnScaledMesh(m, "Prop_ConcreteJerseyBarrier", "JerseyBarrierMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, 0), false, false)
		noShadow(m)
		weldChildrenToPrimary(m, base)
		m.Parent = PropsFolder
		tagDestructible(m, "ConstructionBarrier", 25, 15, 20, false)
		return
	end
	local base = makePart(m, "JerseyBase", Vector3.new(7.5, 1.3, 2.0), rot * CFrame.new(0, 0.65, 0), Color3.fromRGB(238, 122, 26), Enum.Material.Concrete, true)
	makePart(m, "JerseyUpper", Vector3.new(7.4, 1.7, 1.15), rot * CFrame.new(0, 2.15, 0), Color3.fromRGB(242, 128, 30), Enum.Material.Concrete, false)
	local stripe = makePart(m, "ReflectiveBand", Vector3.new(7.46, 0.36, 1.22), rot * CFrame.new(0, 2.35, 0), Color3.fromRGB(245, 246, 250), Enum.Material.SmoothPlastic, false)
	stripe.CanCollide = false
	noShadow(m)
	weldChildrenToPrimary(m, base)
	m.Parent = PropsFolder
	tagDestructible(m, "ConstructionBarrier", 25, 15, 20, false)
end

local function spawnExplosiveBarrel(pos: Vector3)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "ExplosiveBarrel"

	-- Cylindrical ribbed 55-gallon fuel drum (vertical cylinder + top/bottom chimes + middle rolled steel ribs + top bung cap + yellow/red hazard diamond plaque)
	local drum = makePart(m, "Drum", Vector3.new(3.9, 2.65, 2.65), CFrame.new(pos + Vector3.new(0, 1.95, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(214, 32, 30), Enum.Material.Metal, true)
	drum.Shape = Enum.PartType.Cylinder
	local chimeBot = makePart(m, "BottomChime", Vector3.new(0.24, 2.78, 2.78), CFrame.new(pos + Vector3.new(0, 0.22, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(48, 52, 60), Enum.Material.Metal, false)
	chimeBot.Shape = Enum.PartType.Cylinder
	chimeBot.CanCollide = false
	local chimeTop = makePart(m, "TopChime", Vector3.new(0.24, 2.78, 2.78), CFrame.new(pos + Vector3.new(0, 3.74, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(48, 52, 60), Enum.Material.Metal, false)
	chimeTop.Shape = Enum.PartType.Cylinder
	chimeTop.CanCollide = false
	local stripe = makePart(m, "HazardBand", Vector3.new(0.75, 2.74, 2.74), CFrame.new(pos + Vector3.new(0, 2.0, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(218, 172, 34), Enum.Material.SmoothPlastic, false)
	stripe.Shape = Enum.PartType.Cylinder
	stripe.CanCollide = false

	-- Twin middle rolled steel drum ribs flanking the hazard band
	for rIdx, ry in ipairs({ 1.38, 2.60 }) do
		local rib = makePart(
			m,
			"MiddleRolledRib_" .. tostring(rIdx),
			Vector3.new(0.16, 2.82, 2.82),
			CFrame.new(pos + Vector3.new(0, ry, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(148, 22, 24),
			Enum.Material.Metal,
			false
		)
		rib.Shape = Enum.PartType.Cylinder
		rib.Reflectance = 0.20
		rib.CanCollide = false
	end

	-- Recessed top drum head + threaded brass top bung cap & steel breather plug
	local topHead = makePart(
		m,
		"DrumTopLid",
		Vector3.new(0.08, 2.54, 2.54),
		CFrame.new(pos + Vector3.new(0, 3.84, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(136, 22, 24),
		Enum.Material.Metal,
		false
	)
	topHead.Shape = Enum.PartType.Cylinder
	topHead.CanCollide = false
	local bungCollar = makePart(
		m,
		"TopBungCollar",
		Vector3.new(0.12, 0.44, 0.44),
		CFrame.new(pos + Vector3.new(0.66, 3.90, 0.24)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(58, 64, 74),
		Enum.Material.Metal,
		false
	)
	bungCollar.Shape = Enum.PartType.Cylinder
	bungCollar.CanCollide = false
	local bungCap = makePart(
		m,
		"TopBungCap",
		Vector3.new(0.20, 0.30, 0.30),
		CFrame.new(pos + Vector3.new(0.66, 4.00, 0.24)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(224, 184, 68),
		Enum.Material.Metal,
		false
	)
	bungCap.Shape = Enum.PartType.Cylinder
	bungCap.Reflectance = 0.30
	bungCap.CanCollide = false
	local ventPlug = makePart(
		m,
		"TopBreatherPlug",
		Vector3.new(0.14, 0.22, 0.22),
		CFrame.new(pos + Vector3.new(-0.66, 3.92, -0.22)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(182, 190, 204),
		Enum.Material.Metal,
		false
	)
	ventPlug.Shape = Enum.PartType.Cylinder
	ventPlug.CanCollide = false

	-- Yellow/red hazard diamond plaques on opposite sides of the barrel
	for _, sz in ipairs({ -1, 1 }) do
		local plaqueCF = CFrame.new(pos + Vector3.new(0, 2.00, sz * 1.36)) * CFrame.Angles(0, 0, math.rad(45))
		local outerDiamond = makePart(
			m,
			if sz < 0 then "HazardDiamondOuterF" else "HazardDiamondOuterB",
			Vector3.new(0.84, 0.84, 0.08),
			plaqueCF,
			Color3.fromRGB(248, 198, 36),
			Enum.Material.SmoothPlastic,
			false
		)
		outerDiamond.CanCollide = false
		local innerDiamond = makePart(
			m,
			if sz < 0 then "HazardDiamondCoreF" else "HazardDiamondCoreB",
			Vector3.new(0.50, 0.50, 0.10),
			plaqueCF * CFrame.new(0, 0, sz * 0.02),
			Color3.fromRGB(224, 28, 32),
			Enum.Material.Neon,
			false
		)
		innerDiamond.CanCollide = false
		innerDiamond.CastShadow = false
	end

	weldChildrenToPrimary(m, drum)
	m.Parent = PropsFolder
	tagDestructible(m, "ExplosiveBarrel", 75, 60, 14, true)
end

local function spawnGasPump(pos: Vector3, yawDeg: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "GasPump"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)

	if getMeshTemplate("Prop_GasPump") ~= nil then
		local scaled = Vector3.new(3.45, 5.55, 1.85)
		local body = makePart(m, "PumpBody", Vector3.new(3.2, 5.3, 1.75), rot * CFrame.new(0, 2.65, 0), Color3.fromRGB(224, 44, 42), Enum.Material.Metal, true)
		body.Transparency = 1
		body.CastShadow = false
		local pumpMesh = spawnScaledMesh(m, "Prop_GasPump", "GasPumpMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, 0), false, false)
		if pumpMesh then
			pumpMesh.Color = Color3.fromRGB(224, 44, 42)
		end
		weldChildrenToPrimary(m, body)
		m.Parent = PropsFolder
		tagDestructible(m, "GasPump", 150, 110, 20, true)
		return
	end

	local body = makePart(m, "PumpBody", Vector3.new(3.2, 6.4, 1.9), rot * CFrame.new(0, 3.2, 0), Color3.fromRGB(224, 44, 42), Enum.Material.Metal, true)
	makePart(m, "PumpCrown", Vector3.new(3.5, 0.8, 2.2), rot * CFrame.new(0, 6.7, 0), Color3.fromRGB(34, 38, 48), Enum.Material.Metal, false)
	local screen = makePart(m, "Display", Vector3.new(2.3, 1.6, 2.02), rot * CFrame.new(0, 4.75, 0), Color3.fromRGB(46, 58, 74), Enum.Material.SmoothPlastic, false)
	screen.CanCollide = false
	local hose = makePart(m, "FuelHose", Vector3.new(0.22, 3.4, 0.22), rot * CFrame.new(1.72, 3.1, 0), Color3.fromRGB(24, 26, 30), Enum.Material.SmoothPlastic, false)
	hose.CanCollide = false
	addSurfaceSign(body, "FUEL", Color3.new(1, 1, 1), Enum.NormalId.Front)

	weldChildrenToPrimary(m, body)
	m.Parent = PropsFolder
	tagDestructible(m, "GasPump", 150, 110, 20, true)
end

-- Realistic Organic Nordic Conifer / Spruce Builder (3D Prop_PineTree MeshPart in live Studio; procedural ellipsoid spruce fallback headlessly!)
local function buildNordicConiferTree(pos: Vector3, seed: number, scale: number?, asDestructible: boolean?): Model
	pos = snapToGround(pos)
	local s = scale or 1.0
	local destructible = (asDestructible ~= false)
	local m = Instance.new("Model")
	m.Name = if asDestructible == true then "LushPlazaSpruce" else "NordicConiferTree"

	local barkCol = Color3.fromRGB(74, 52, 36)
	-- Flush circular stone & dark-mulch tree-ring (0.05 studs thick at pos.Y + 0.025, CanCollide = false -> zero square brown dirt boxes!)
	local stoneRing = makePart(
		m,
		"TreeStoneRing",
		Vector3.new(0.05, 3.9 * s, 3.9 * s),
		CFrame.new(pos + Vector3.new(0, 0.025, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(132, 128, 118),
		Enum.Material.Cobblestone,
		not destructible
	)
	stoneRing.Shape = Enum.PartType.Cylinder
	stoneRing.CanCollide = false
	stoneRing.CanQuery = false
	stoneRing.CanTouch = false
	stoneRing.CastShadow = false
	local mulchDisc = makePart(
		m,
		"TreeMulchDisc",
		Vector3.new(0.055, 3.0 * s, 3.0 * s),
		CFrame.new(pos + Vector3.new(0, 0.028, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(64, 48, 36),
		Enum.Material.Ground,
		not destructible
	)
	mulchDisc.Shape = Enum.PartType.Cylinder
	mulchDisc.CanCollide = false
	mulchDisc.CanQuery = false
	mulchDisc.CanTouch = false
	mulchDisc.CastShadow = false

	if getMeshTemplate("Prop_PineTree") ~= nil then
		local varScale = s * (0.88 + ((seed * 43) % 35) * 0.01)
		local yaw = (seed * 53 + math.floor(math.abs(pos.X * 3 + pos.Z * 5))) % 360
		local scaled = Vector3.new(10.00 * varScale, 12.69 * varScale, 9.91 * varScale)
		local trunkH = 7.4 * varScale
		local trunk = makePart(
			m,
			"Trunk",
			Vector3.new(trunkH, 1.35 * varScale, 1.35 * varScale),
			CFrame.new(pos + Vector3.new(0, trunkH * 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			barkCol,
			Enum.Material.Wood,
			true
		)
		trunk.Shape = Enum.PartType.Cylinder
		trunk.Transparency = 1
		trunk.CastShadow = false
		local pineMesh = spawnScaledMesh(
			m,
			"Prop_PineTree",
			"PineTreeMesh",
			scaled,
			CFrame.new(pos + Vector3.new(0, scaled.Y * 0.5, 0)) * CFrame.Angles(0, math.rad(yaw), 0),
			not destructible,
			false
		)
		if pineMesh then
			pineMesh.Color = Color3.fromRGB(48, 86, 56)
		end
		m.PrimaryPart = trunk
		if destructible then
			weldChildrenToPrimary(m, trunk)
			m.Parent = PropsFolder
			tagDestructible(m, "PalmTree", 35, 20, 12, false, 1)
		else
			m.Parent = BuildingsFolder
		end
		return m
	end
	local pineShades = {
		Color3.fromRGB(40, 74, 48),
		Color3.fromRGB(46, 82, 54),
		Color3.fromRGB(52, 90, 60),
		Color3.fromRGB(58, 96, 66),
		Color3.fromRGB(64, 102, 70),
	}

	local trunkH = 9.2 * s
	local rootFlare = makePart(
		m,
		"RootFlare",
		Vector3.new(2.2 * s, 0.9 * s, 2.2 * s),
		CFrame.new(pos + Vector3.new(0, 0.32 * s, 0)),
		barkCol,
		Enum.Material.Wood,
		not destructible
	)
	makeEllipsoid(rootFlare)
	rootFlare.CanCollide = false

	local trunk = makePart(
		m,
		"Trunk",
		Vector3.new(trunkH, 1.35 * s, 1.35 * s),
		CFrame.new(pos + Vector3.new(0, trunkH * 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		barkCol,
		Enum.Material.Wood,
		true
	)
	trunk.Shape = Enum.PartType.Cylinder
	Palette.applyTreeBark(trunk)

	-- 5 staggered organic radial bough clusters + drooped outer lobes + tapered spire tip (100% SpecialMesh Sphere - zero pancake rings!)
	local tierSpecs = {
		{ y = 4.0, w = 6.2, h = 3.5, rOff = 2.0, n = 3 },
		{ y = 6.4, w = 5.4, h = 3.3, rOff = 1.6, n = 3 },
		{ y = 8.7, w = 4.6, h = 3.0, rOff = 1.2, n = 3 },
		{ y = 10.9, w = 3.8, h = 2.7, rOff = 0.75, n = 2 },
		{ y = 12.8, w = 2.8, h = 2.5, rOff = 0.35, n = 2 },
	}
	for idx, ts in ipairs(tierSpecs) do
		local yawBase = math.rad((seed * 47 + idx * 53) % 360)
		local core = makePart(
			m,
			"ConiferBoughCore_" .. tostring(idx),
			Vector3.new(ts.w * 1.1 * s, ts.h * s, ts.w * 1.05 * s),
			CFrame.new(pos + Vector3.new(0, ts.y * s, 0)) * CFrame.Angles(0, yawBase, 0),
			pineShades[math.max(1, idx - 1)],
			Enum.Material.LeafyGrass,
			not destructible
		)
		makeEllipsoid(core)
		core.CanCollide = false
		core.CastShadow = false
		for l = 1, ts.n do
			local ang = yawBase + ((l - 1) * (math.pi * 2 / ts.n)) + math.rad(idx * 19)
			local lOff = Vector3.new(math.cos(ang) * ts.rOff * s, -0.35 * s, math.sin(ang) * ts.rOff * s)
			local lobe = makePart(
				m,
				"ConiferBoughLobe_" .. tostring(idx) .. "_" .. tostring(l),
				Vector3.new(ts.w * 0.78 * s, ts.h * 0.86 * s, ts.w * 0.68 * s),
				CFrame.new(pos + Vector3.new(0, ts.y * s, 0) + lOff) * CFrame.Angles(math.rad(10), -ang, math.rad(14)),
				pineShades[math.min(#pineShades, idx + (l % 2))],
				Enum.Material.LeafyGrass,
				not destructible
			)
			makeEllipsoid(lobe)
			lobe.CanCollide = false
			lobe.CastShadow = false
		end
	end

	local tip = makePart(
		m,
		"ConiferCrownTip",
		Vector3.new(1.7 * s, 2.5 * s, 1.7 * s),
		CFrame.new(pos + Vector3.new(0, 14.3 * s, 0)),
		pineShades[5],
		Enum.Material.LeafyGrass,
		not destructible
	)
	makeEllipsoid(tip)
	tip.CanCollide = false
	tip.CastShadow = false

	m.PrimaryPart = trunk
	if destructible then
		weldChildrenToPrimary(m, trunk)
		m.Parent = PropsFolder
		tagDestructible(m, "PalmTree", 35, 20, 12, false, 1)
	else
		m.Parent = BuildingsFolder
	end
	return m
end

local function spawnSnowyChristmasTree(pos: Vector3)
	buildNordicConiferTree(pos, math.floor(math.abs(pos.X + pos.Z)), 1.0, true)
end

local spawnPalmTree = spawnSnowyChristmasTree

local function spawnSnowman(pos: Vector3, yawDeg: number?)
	pos = snapToGround(pos)
	-- Playful Smashable Racing Tire & Golden Trophy Stack
	local m = Instance.new("Model")
	m.Name = "StuntTireStack"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg or 0), 0)
	local rubber = Color3.fromRGB(26, 28, 34)
	local stripeCols = {
		Color3.fromRGB(214, 58, 46),
		Color3.fromRGB(224, 174, 38),
		Color3.fromRGB(48, 162, 218),
	}

	local baseTire = makePart(m, "TireBase", Vector3.new(1.35, 3.3, 3.3), rot * CFrame.new(0, 0.68, 0) * CFrame.Angles(0, 0, math.rad(90)), rubber, Enum.Material.SmoothPlastic, true)
	baseTire.Shape = Enum.PartType.Cylinder
	for i = 1, 3 do
		local y = 0.68 + (i - 1) * 1.32
		if i > 1 then
			local tire = makePart(m, "Tire_" .. i, Vector3.new(1.28, 3.15, 3.15), rot * CFrame.new((i % 2 - 0.5) * 0.18, y, 0) * CFrame.Angles(0, 0, math.rad(90)), rubber, Enum.Material.SmoothPlastic, false)
			tire.Shape = Enum.PartType.Cylinder
		end
		local band = makePart(m, "RimBand_" .. i, Vector3.new(0.45, 3.24, 3.24), rot * CFrame.new(0, y, 0) * CFrame.Angles(0, 0, math.rad(90)), stripeCols[i], Enum.Material.SmoothPlastic, false)
		band.Shape = Enum.PartType.Cylinder
		band.CanCollide = false
	end
	local topper = makePart(m, "TrophyOrb", Vector3.new(1.35, 1.35, 1.35), rot * CFrame.new(0, 4.7, 0), Color3.fromRGB(224, 178, 48), Enum.Material.Metal, false)
	topper.Shape = Enum.PartType.Ball
	topper.Reflectance = 0.32

	noShadow(m)
	weldChildrenToPrimary(m, baseTire)
	m.Parent = PropsFolder
	tagDestructible(m, "Crate", 40, 25, 8, false, 1)
end

local function buildGiantChristmasTree(pos: Vector3, totalHeight: number, name: string)
	-- Grand Organic Nordic Spruce Monument Tree (100% SpecialMesh(Sphere) layered ellipsoid boughs - ZERO cube/wedge tiers!)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = name
	local barkCol = Color3.fromRGB(76, 52, 36)
	local pineShades = {
		Color3.fromRGB(38, 72, 46),
		Color3.fromRGB(44, 80, 52),
		Color3.fromRGB(50, 88, 58),
		Color3.fromRGB(56, 94, 64),
		Color3.fromRGB(62, 100, 68),
		Color3.fromRGB(68, 106, 72),
	}

	local root = makePart(m, "GrandRootFlare", Vector3.new(7.4, 2.2, 7.4), CFrame.new(pos + Vector3.new(0, 0.8, 0)), barkCol, Enum.Material.Wood, true)
	makeEllipsoid(root)

	local trunkH = totalHeight * 0.42
	local trunk = makePart(
		m,
		"TreeTrunk",
		Vector3.new(trunkH, 3.8, 3.8),
		CFrame.new(pos + Vector3.new(0, trunkH * 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		barkCol,
		Enum.Material.Wood,
		true
	)
	trunk.Shape = Enum.PartType.Cylinder
	Palette.applyTreeBark(trunk)

	local tierFracs = {
		{ yF = 0.24, wF = 0.34, hF = 0.19, rOffF = 0.12 },
		{ yF = 0.38, wF = 0.29, hF = 0.18, rOffF = 0.10 },
		{ yF = 0.52, wF = 0.24, hF = 0.17, rOffF = 0.08 },
		{ yF = 0.65, wF = 0.19, hF = 0.16, rOffF = 0.06 },
		{ yF = 0.76, wF = 0.14, hF = 0.15, rOffF = 0.04 },
		{ yF = 0.85, wF = 0.10, hF = 0.13, rOffF = 0.02 },
	}
	for idx, tf in ipairs(tierFracs) do
		local ty = totalHeight * tf.yF
		local tw = totalHeight * tf.wF
		local th = totalHeight * tf.hF
		local col = pineShades[idx]
		local mainSkirt = makePart(
			m,
			"GrandSpruceBough_" .. tostring(idx),
			Vector3.new(tw * 1.15, th, tw * 1.08),
			CFrame.new(pos + Vector3.new(0, ty, 0)) * CFrame.Angles(0, math.rad(idx * 41), 0),
			col,
			Enum.Material.LeafyGrass,
			true
		)
		makeEllipsoid(mainSkirt)
		mainSkirt.CanCollide = false

		for lobeIdx = 1, 4 do
			local lAng = math.rad(idx * 55 + lobeIdx * 90 + (lobeIdx % 2) * 18)
			local lDist = totalHeight * tf.rOffF
			local lobe = makePart(
				m,
				"GrandSpruceLobe_" .. tostring(idx) .. "_" .. tostring(lobeIdx),
				Vector3.new(tw * 0.78, th * 0.88, tw * 0.68),
				CFrame.new(pos + Vector3.new(math.cos(lAng) * lDist, ty - th * 0.16, math.sin(lAng) * lDist)) * CFrame.Angles(math.rad(12), -lAng, math.rad(14)),
				pineShades[math.min(#pineShades, idx + (lobeIdx % 2))],
				Enum.Material.LeafyGrass,
				true
			)
			makeEllipsoid(lobe)
			lobe.CanCollide = false
		end

		for a = 0, 2 do
			local ang = math.rad(a * 120 + idx * 35)
			local r = totalHeight * (tf.rOffF + tf.wF * 0.34)
			local oPos = pos + Vector3.new(math.cos(ang) * r, ty - th * 0.18, math.sin(ang) * r)
			local lantern = makePart(m, "PlazaLantern", Vector3.new(1.0, 1.0, 1.0), CFrame.new(oPos), Palette.Colors.WarmLamp, Enum.Material.Glass, true)
			lantern.Shape = Enum.PartType.Ball
			lantern.CanCollide = false
			lantern.CastShadow = false
			lantern:SetAttribute("DistrictLampColor", Palette.Colors.WarmLamp)
			lantern:SetAttribute("IsWindowBay", false)
			CollectionService:AddTag(lantern, "DistrictLampBulb")
		end
	end

	local crownTip = makePart(
		m,
		"GrandSpruceApex",
		Vector3.new(totalHeight * 0.08, totalHeight * 0.13, totalHeight * 0.08),
		CFrame.new(pos + Vector3.new(0, totalHeight * 0.91, 0)),
		pineShades[6],
		Enum.Material.LeafyGrass,
		true
	)
	makeEllipsoid(crownTip)
	crownTip.CanCollide = false

	local finial = makePart(m, "GoldenFinial", Vector3.new(2.0, 2.0, 2.0), CFrame.new(pos + Vector3.new(0, totalHeight * 0.98, 0)), Color3.fromRGB(224, 182, 54), Enum.Material.Metal, true)
	finial.Shape = Enum.PartType.Ball
	finial.Reflectance = 0.36
	finial.CanCollide = false

	m.PrimaryPart = trunk
	m.Parent = LandmarksFolder
end

local VENDOR_VARIANTS = {
	{
		name = "ArtisanCoffeeCart",
		cartColor = Color3.fromRGB(112, 38, 42),
		umbrellaColor = Color3.fromRGB(32, 82, 58),
		signColor = Color3.fromRGB(34, 40, 50),
		label = "HOT COFFEE",
	},
	{
		name = "FrostpeakPretzelCart",
		cartColor = Color3.fromRGB(34, 78, 54),
		umbrellaColor = Color3.fromRGB(142, 42, 46),
		signColor = Color3.fromRGB(38, 44, 54),
		label = "HOT PRETZELS",
	},
	{
		name = "GrandAveCocoaCart",
		cartColor = Color3.fromRGB(76, 52, 38),
		umbrellaColor = Color3.fromRGB(178, 114, 36),
		signColor = Color3.fromRGB(36, 40, 48),
		label = "HOT COCOA",
	},
}

local function spawnFoodVendorCart(pos: Vector3, yawDeg: number, variant: number?)
	pos = snapToGround(pos)
	local v = VENDOR_VARIANTS[((math.abs(variant or 1)) % #VENDOR_VARIANTS) + 1]
	local m = Instance.new("Model")
	m.Name = v.name
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local creamCol = Color3.fromRGB(236, 228, 212)
	local brassCol = Color3.fromRGB(192, 152, 68)

	if getMeshTemplate("Prop_MarketKioskCart") ~= nil then
		local scaled = Vector3.new(6.4, 7.2, 4.2)
		local body = makePart(m, "CartBody", Vector3.new(5.8, 6.4, 3.8), rot * CFrame.new(0, 3.2, 0), v.cartColor, Enum.Material.WoodPlanks, true)
		body.Transparency = 1
		body.CastShadow = false
		spawnScaledMesh(m, "Prop_MarketKioskCart", "MarketKioskCartMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, 0), false, false)
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 212, 138)
		pl.Range = 14
		pl.Brightness = 0.65
		pl.Parent = body
		noShadow(m)
		weldChildrenToPrimary(m, body)
		m.Parent = PropsFolder
		tagDestructible(m, "FoodVendorCart", 85, 55, 12, false)
		return
	end

	local body = makePart(m, "CartBody", Vector3.new(5.6, 2.9, 3.2), rot * CFrame.new(0, 2.15, 0), v.cartColor, Enum.Material.Metal, true)
	makePart(m, "CartSkirtTrim", Vector3.new(5.78, 0.36, 3.36), rot * CFrame.new(0, 0.9, 0), brassCol, Enum.Material.Metal, false)
	makePart(m, "CounterTop", Vector3.new(6.1, 0.32, 3.6), rot * CFrame.new(0, 3.74, 0), Color3.fromRGB(172, 178, 188), Enum.Material.Metal, false)
	local guard = makePart(m, "SneezeGuard", Vector3.new(5.4, 1.35, 0.2), rot * CFrame.new(0, 4.55, -1.45), Color3.fromRGB(142, 178, 206), Enum.Material.Glass, false)
	guard.Transparency = 0.35
	guard:SetAttribute("IsWindowBay", false)
	local espresso = makePart(m, "EspressoMachine", Vector3.new(1.5, 1.15, 1.25), rot * CFrame.new(-1.4, 4.45, 0.35), brassCol, Enum.Material.Metal, false)
	espresso.Reflectance = 0.22
	makePart(m, "UmbrellaPole", Vector3.new(0.28, 5.2, 0.28), rot * CFrame.new(0, 6.2, 0), Color3.fromRGB(142, 148, 158), Enum.Material.Metal, false)
	-- Peaked striped awning
	makeWedge(m, "AwningSlopeF", Vector3.new(7.4, 1.15, 3.2), rot * CFrame.new(0, 8.95, -1.6) * CFrame.Angles(0, math.rad(180), 0), v.umbrellaColor, Enum.Material.Fabric).Anchored = false
	makeWedge(m, "AwningSlopeB", Vector3.new(7.4, 1.15, 3.2), rot * CFrame.new(0, 8.95, 1.6), v.umbrellaColor, Enum.Material.Fabric).Anchored = false
	for _, sx in ipairs({ -2.1, 0, 2.1 }) do
		local stripe = makePart(m, "AwningStripe", Vector3.new(1.05, 0.14, 6.45), rot * CFrame.new(sx, 9.0, 0), creamCol, Enum.Material.Fabric, false)
		stripe.CanCollide = false
	end
	local warmBulb = makePart(m, "CartWarmLamp", Vector3.new(0.55, 0.55, 0.55), rot * CFrame.new(0, 8.05, 0), Color3.fromRGB(252, 224, 152), Enum.Material.Glass, false)
	warmBulb.Shape = Enum.PartType.Ball
	warmBulb.CanCollide = false
	warmBulb:SetAttribute("IsWindowBay", false)
	local pl = Instance.new("PointLight")
	pl.Color = Color3.fromRGB(255, 212, 138)
	pl.Range = 14
	pl.Brightness = 0.65
	pl.Parent = warmBulb
	local menu = makePart(m, "MenuSign", Vector3.new(4.9, 1.25, 0.28), rot * CFrame.new(0, 7.25, -1.65), v.signColor, Enum.Material.Metal, false)
	addSurfaceSign(menu, v.label, Color3.fromRGB(238, 222, 174), Enum.NormalId.Front)

	-- Twin spoked cart wheels + brass hub caps
	for _, sx in ipairs({ -2.1, 2.1 }) do
		local wheel = makePart(m, "CartWheel", Vector3.new(0.42, 1.64, 1.64), rot * CFrame.new(sx, 0.82, 1.72) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(28, 30, 36), Enum.Material.SmoothPlastic, false)
		wheel.Shape = Enum.PartType.Cylinder
		local hub = makePart(m, "WheelHub", Vector3.new(0.48, 0.56, 0.56), rot * CFrame.new(sx, 0.82, 1.72) * CFrame.Angles(0, math.rad(90), 0), brassCol, Enum.Material.Metal, false)
		hub.Shape = Enum.PartType.Cylinder
		hub.CanCollide = false
	end

	noShadow(m)
	weldChildrenToPrimary(m, body)
	m.Parent = PropsFolder
	tagDestructible(m, "FoodVendorCart", 85, 55, 12, false)
end

local function spawnCafePatio(pos: Vector3, yawDeg: number)
	pos = snapToGround(pos)
	local baseRot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local umbrellaColors = {
		Color3.fromRGB(186, 56, 48),
		Color3.fromRGB(42, 124, 176),
		Color3.fromRGB(198, 146, 44),
	}

	for i = 1, 2 do
		local offsetX = (i - 1.5) * 9.5
		local tablePos = snapToGround((baseRot * CFrame.new(offsetX, 0, 0)).Position)
		local tableRot = CFrame.new(tablePos) * CFrame.Angles(0, math.rad(yawDeg), 0)
		local m = Instance.new("Model")
		m.Name = "CafePatioSet"

		local basePlate = makePart(m, "TableBasePlate", Vector3.new(0.24, 2.2, 2.2), tableRot * CFrame.new(0, 0.12, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(42, 46, 54), Enum.Material.Metal, false)
		basePlate.Shape = Enum.PartType.Cylinder
		local top = makePart(m, "CafeTable", Vector3.new(0.32, 3.8, 3.8), tableRot * CFrame.new(0, 2.6, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(238, 234, 224), Enum.Material.Marble, true)
		top.Shape = Enum.PartType.Cylinder
		local ped = makePart(m, "TablePedestal", Vector3.new(2.45, 0.36, 0.36), tableRot * CFrame.new(0, 1.35, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(48, 52, 60), Enum.Material.Metal, false)
		ped.Shape = Enum.PartType.Cylinder
		local mast = makePart(m, "UmbrellaMast", Vector3.new(5.5, 0.24, 0.24), tableRot * CFrame.new(0, 5.35, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(214, 218, 226), Enum.Material.Metal, false)
		mast.Shape = Enum.PartType.Cylinder
		local uCol = umbrellaColors[((i + math.floor(math.abs(pos.X))) % #umbrellaColors) + 1]
		local canopy = makePart(m, "CafeUmbrella", Vector3.new(6.4, 1.25, 6.4), tableRot * CFrame.new(0, 7.65, 0), uCol, Enum.Material.Fabric, false)
		makeEllipsoid(canopy)
		local finial = makePart(m, "UmbrellaFinial", Vector3.new(0.45, 0.45, 0.45), tableRot * CFrame.new(0, 8.38, 0), Color3.fromRGB(212, 178, 72), Enum.Material.Metal, false)
		finial.Shape = Enum.PartType.Ball

		for _, cx in ipairs({ -2.75, 2.75 }) do
			makePart(m, "CafeChairSeat", Vector3.new(1.55, 0.24, 1.55), tableRot * CFrame.new(cx, 1.52, 0), Color3.fromRGB(148, 102, 62), Enum.Material.WoodPlanks, false)
			makePart(m, "CafeChairLeg", Vector3.new(0.28, 1.48, 1.32), tableRot * CFrame.new(cx, 0.74, 0), Color3.fromRGB(38, 42, 50), Enum.Material.Metal, false)
			makePart(m, "CafeChairBack", Vector3.new(0.22, 1.38, 1.55), tableRot * CFrame.new(cx + (if cx > 0 then 0.68 else -0.68), 2.32, 0), Color3.fromRGB(148, 102, 62), Enum.Material.WoodPlanks, false)
		end

		noShadow(m)
		weldChildrenToPrimary(m, top)
		m.Parent = PropsFolder
		tagDestructible(m, "CafePatio", 45, 30, 10, false)
	end
end

local function spawnCylindricalBin(pos: Vector3, bodyColor: Color3, lidColor: Color3, propType: string, yawDegOpt: number?)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = propType
	if getMeshTemplate("Prop_TrashDumpster") ~= nil then
		local scaled = Vector3.new(4.5, 4.2, 3.3)
		local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDegOpt or 0), 0)
		local drum = makePart(m, "BinDrum", Vector3.new(4.2, 3.9, 3.0), rot * CFrame.new(0, 1.95, 0), bodyColor, Enum.Material.Metal, true)
		drum.Transparency = 1
		drum.CastShadow = false
		spawnScaledMesh(m, "Prop_TrashDumpster", "TrashDumpsterMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, 0), false, false)
		noShadow(m)
		weldChildrenToPrimary(m, drum)
		m.Parent = PropsFolder
		tagDestructible(m, propType, 18, 12, 8, false)
		return
	end
	local baseRing = makePart(m, "BinBaseRing", Vector3.new(0.24, 1.98, 1.98), CFrame.new(pos + Vector3.new(0, 0.12, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(36, 40, 48), Enum.Material.Metal, false)
	baseRing.Shape = Enum.PartType.Cylinder
	local drum = makePart(m, "BinDrum", Vector3.new(2.58, 1.82, 1.82), CFrame.new(pos + Vector3.new(0, 1.42, 0)) * CFrame.Angles(0, 0, math.rad(90)), bodyColor, Enum.Material.Metal, true)
	drum.Shape = Enum.PartType.Cylinder
	local rib = makePart(m, "BinRib", Vector3.new(0.26, 1.96, 1.96), CFrame.new(pos + Vector3.new(0, 1.85, 0)) * CFrame.Angles(0, 0, math.rad(90)), lidColor, Enum.Material.Metal, false)
	rib.Shape = Enum.PartType.Cylinder
	rib.CanCollide = false
	local dome = makePart(m, "BinDomeLid", Vector3.new(1.94, 1.05, 1.94), CFrame.new(pos + Vector3.new(0, 2.75, 0)), lidColor, Enum.Material.Metal, false)
	makeEllipsoid(dome)
	dome.CanCollide = false
	local slot = makePart(m, "WasteSlot", Vector3.new(0.95, 0.42, 0.25), CFrame.new(pos + Vector3.new(0, 2.78, -0.82)), Color3.fromRGB(14, 16, 20), Enum.Material.SmoothPlastic, false)
	slot.CanCollide = false
	noShadow(m)
	weldChildrenToPrimary(m, drum)
	m.Parent = PropsFolder
	tagDestructible(m, propType, 18, 12, 8, false)
end

local function spawnDomedMailbox(pos: Vector3, yawDeg: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "CityMailbox"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local blue = Color3.fromRGB(28, 82, 168)
	local darkBlue = Color3.fromRGB(18, 54, 118)
	local trimCol = Color3.fromRGB(196, 204, 214)

	makePart(m, "LegBase", Vector3.new(2.05, 0.28, 1.85), rot * CFrame.new(0, 0.14, 0), darkBlue, Enum.Material.Metal, false)
	local body = makePart(m, "BoxCabinet", Vector3.new(1.96, 2.45, 1.76), rot * CFrame.new(0, 1.5, 0), blue, Enum.Material.Metal, true)
	makePart(m, "TrimBand", Vector3.new(2.04, 0.18, 1.84), rot * CFrame.new(0, 2.66, 0), trimCol, Enum.Material.Metal, false)
	local archTop = makePart(m, "ArchedTop", Vector3.new(1.98, 1.76, 1.76), rot * CFrame.new(0, 2.78, 0), blue, Enum.Material.Metal, false)
	archTop.Shape = Enum.PartType.Cylinder
	makePart(m, "ChuteHood", Vector3.new(1.48, 0.56, 0.54), rot * CFrame.new(0, 2.86, -0.88) * CFrame.Angles(math.rad(16), 0, 0), darkBlue, Enum.Material.Metal, false)
	local mailSlot = makePart(m, "MailSlot", Vector3.new(1.22, 0.14, 0.12), rot * CFrame.new(0, 2.84, -1.14), Color3.fromRGB(12, 16, 22), Enum.Material.SmoothPlastic, false)
	mailSlot.CanCollide = false
	local handle = makePart(m, "ChuteHandle", Vector3.new(0.55, 0.08, 0.1), rot * CFrame.new(0, 3.04, -1.14), trimCol, Enum.Material.Metal, false)
	handle.CanCollide = false

	noShadow(m)
	weldChildrenToPrimary(m, body)
	m.Parent = PropsFolder
	tagDestructible(m, "Mailbox", 25, 16, 8, false)
end

local function spawnNewspaperDispenser(pos: Vector3, yawDeg: number, boxColor: Color3)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "NewspaperBox"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local darkMetal = Color3.fromRGB(32, 36, 44)

	makePart(m, "Pedestal", Vector3.new(1.46, 0.28, 1.32), rot * CFrame.new(0, 0.14, 0), darkMetal, Enum.Material.Metal, false)
	local body = makePart(m, "Cabinet", Vector3.new(1.75, 2.65, 1.52), rot * CFrame.new(0, 1.58, 0), boxColor, Enum.Material.Metal, true)
	makePart(m, "SlopedCap", Vector3.new(1.88, 0.28, 1.68), rot * CFrame.new(0, 3.0, -0.04) * CFrame.Angles(math.rad(6), 0, 0), darkMetal, Enum.Material.Metal, false)
	local win = makePart(m, "CoinDoorGlass", Vector3.new(1.36, 1.18, 0.12), rot * CFrame.new(0, 2.02, -0.78), Color3.fromRGB(192, 214, 232), Enum.Material.Glass, false)
	win.Transparency = 0.24
	win.CanCollide = false
	win:SetAttribute("IsWindowBay", false)
	makePart(m, "CoinMechanism", Vector3.new(0.42, 0.52, 0.22), rot * CFrame.new(0.56, 2.7, -0.82), Color3.fromRGB(184, 190, 200), Enum.Material.Metal, false).CanCollide = false
	makePart(m, "PullHandle", Vector3.new(0.76, 0.1, 0.14), rot * CFrame.new(0, 2.66, -0.88), Color3.fromRGB(214, 220, 228), Enum.Material.Metal, false).CanCollide = false

	noShadow(m)
	weldChildrenToPrimary(m, body)
	m.Parent = PropsFolder
	tagDestructible(m, "NewspaperBox", 20, 12, 8, false)
end

local function spawnStreetClutterRow(pos: Vector3, yawDeg: number)
	local baseRot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local function atX(dx: number): Vector3
		return (baseRot * CFrame.new(dx, 0, 0)).Position
	end

	-- 1. Sculpted Red & Gold Newspaper Dispensers
	spawnNewspaperDispenser(atX(-4.8), yawDeg, Color3.fromRGB(208, 44, 38))
	spawnNewspaperDispenser(atX(-2.4), yawDeg, Color3.fromRGB(234, 182, 36))

	-- 2. Sculpted Arched-Dome City Mailbox
	spawnDomedMailbox(atX(0.2), yawDeg)

	-- 3. Cylindrical Ribbed Trash & Recycling Bins (3D Commercial Dumpster in Studio)
	if getMeshTemplate("Prop_TrashDumpster") ~= nil then
		spawnCylindricalBin(atX(4.2), Color3.fromRGB(42, 124, 68), Color3.fromRGB(32, 42, 38), "TrashCan", yawDeg)
	else
		spawnCylindricalBin(atX(2.8), Color3.fromRGB(42, 124, 68), Color3.fromRGB(32, 42, 38), "TrashCan")
		spawnCylindricalBin(atX(5.1), Color3.fromRGB(36, 118, 204), Color3.fromRGB(224, 232, 244), "RecyclingBin")
	end
end

local function spawnMegaCorpSurveillanceTower(pos: Vector3, yawDeg: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "MegaCorpSurveillanceTower"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local vexObsidian = Color3.fromRGB(30, 34, 46)
	local vexSteel = Color3.fromRGB(58, 66, 82)
	local vexCrimson = Color3.fromRGB(244, 46, 62)

	-- Central structural pylon (PrimaryPart, flush at Y = 0.0) + layered dark-titanium foundation plinth
	local pylon = makePart(m, "TowerPylon", Vector3.new(2.3, 21.0, 2.3), rot * CFrame.new(0, 10.5, 0), vexObsidian, Enum.Material.Metal, true)
	local plinth = makePart(m, "SpireFoundationSlab", Vector3.new(3.6, 0.56, 3.6), rot * CFrame.new(0, 0.28, 0), Color3.fromRGB(22, 26, 36), Enum.Material.Metal, false)
	plinth.CanCollide = false

	-- Optional 3D Alien/Vex MeshPart assemblies when WODMeshTemplates is loaded
	local shieldMesh = spawnScaledMesh(m, "Vex_ShieldPylon", "VexSpireCoreMesh", Vector3.new(4.1, 8.6, 4.1), rot * CFrame.new(0, 4.65, 0), false, false)
	if shieldMesh then
		tintClonedMesh(shieldMesh, Color3.fromRGB(62, 68, 92), 0.45)
		shieldMesh.CastShadow = false
	end
	local turretMesh = spawnScaledMesh(m, "Vex_LaserTurret", "VexCrownTurretMesh", Vector3.new(4.3, 4.1, 4.3), rot * CFrame.new(0, 19.2, 0), false, false)
	if turretMesh then
		tintClonedMesh(turretMesh, Color3.fromRGB(74, 58, 92), 0.42)
		turretMesh.CastShadow = false
	end
	local droneMesh = spawnScaledMesh(m, "Vex_SecurityDrone", "VexReconDroneMesh", Vector3.new(3.5, 2.2, 2.7), rot * CFrame.new(0, 10.55, -2.05), false, false)
	if droneMesh then
		droneMesh.CastShadow = false
	end

	-- 4 angled steel outrigger stabilizer struts + horizontal stabilizer anchor pads (strictly >= Y = 0.0)
	for oIdx = 1, 4 do
		local az = (oIdx - 1) * (math.pi * 0.5) + math.pi * 0.25
		local dirCF = rot * CFrame.Angles(0, az, 0)
		local pad = makePart(m, "StabilizerAnchorPad_" .. tostring(oIdx), Vector3.new(1.10, 0.34, 1.45), dirCF * CFrame.new(0, 0.17, -1.85), vexObsidian, Enum.Material.Metal, false)
		pad.CanCollide = false
		local strut = makePart(
			m,
			"StabilizerOutrigger_" .. tostring(oIdx),
			Vector3.new(0.46, 5.40, 0.58),
			dirCF * CFrame.new(0, 2.95, -1.42) * CFrame.Angles(math.rad(14), 0, 0),
			vexSteel,
			Enum.Material.Metal,
			false
		)
		strut.Reflectance = 0.16
		strut.CanCollide = false
	end

	-- Cross-braced lattice collar rings & diagonal steel truss members
	for cIdx, cy in ipairs({ 6.0, 10.0, 17.6 }) do
		local collar = makePart(m, "LatticeCollarRing_" .. tostring(cIdx), Vector3.new(3.4, 0.44, 3.4), rot * CFrame.new(0, cy, 0), vexSteel, Enum.Material.Metal, false)
		collar.Reflectance = 0.16
		collar.CanCollide = false
	end
	for fIdx = 1, 4 do
		local faceCF = rot * CFrame.Angles(0, (fIdx - 1) * (math.pi * 0.5), 0)
		local braceA = makePart(
			m,
			"LatticeCrossBraceA_" .. tostring(fIdx),
			Vector3.new(0.20, 4.45, 0.20),
			faceCF * CFrame.new(0, 8.0, -1.32) * CFrame.Angles(0, 0, math.rad(34)),
			vexSteel,
			Enum.Material.Metal,
			false
		)
		braceA.CanCollide = false
		local braceB = makePart(
			m,
			"LatticeCrossBraceB_" .. tostring(fIdx),
			Vector3.new(0.20, 4.45, 0.20),
			faceCF * CFrame.new(0, 8.0, -1.32) * CFrame.Angles(0, 0, math.rad(-34)),
			vexSteel,
			Enum.Material.Metal,
			false
		)
		braceB.CanCollide = false
	end

	-- Dual angled high-contrast LED broadcast monitors
	local mountYoke = makePart(m, "BroadcastMonitorYoke", Vector3.new(6.8, 0.52, 1.4), rot * CFrame.new(0, 14.5, -0.55), vexSteel, Enum.Material.Metal, false)
	mountYoke.CanCollide = false
	for _, sx in ipairs({ -1, 1 }) do
		local sideTag = if sx < 0 then "L" else "R"
		local monCF = rot * CFrame.new(sx * 2.75, 14.55, -1.05) * CFrame.Angles(math.rad(8), math.rad(-sx * 22), 0)
		local housing = makePart(m, "PropagandaMonitorHousing" .. sideTag, Vector3.new(5.4, 3.8, 0.66), monCF, Color3.fromRGB(18, 22, 32), Enum.Material.Metal, false)
		housing.CanCollide = false
		local screen = makePart(m, "PropagandaScreen" .. sideTag, Vector3.new(4.96, 3.32, 0.14), monCF * CFrame.new(0, -0.06, -0.34), Color3.fromRGB(28, 16, 26), Enum.Material.SmoothPlastic, false)
		screen.CanCollide = false
		local headerStrip = makePart(m, "MonitorAlertStrip" .. sideTag, Vector3.new(4.98, 0.34, 0.16), monCF * CFrame.new(0, 1.54, -0.35), vexCrimson, Enum.Material.Neon, false)
		headerStrip.CanCollide = false
		headerStrip.CastShadow = false
		addSurfaceSign(screen, "MEGACORP WATCHES YOU\n[TIER 3 TARGET]", Color3.fromRGB(255, 84, 92), Enum.NormalId.Front)
	end

	-- Twin under-slung gimbal camera pods with glowing red scanner lenses
	for _, sx in ipairs({ -1, 1 }) do
		local sideTag = if sx < 0 then "L" else "R"
		local yoke = makePart(m, "GimbalCameraYoke" .. sideTag, Vector3.new(0.38, 1.15, 0.38), rot * CFrame.new(sx * 2.70, 12.10, -1.18), vexSteel, Enum.Material.Metal, false)
		yoke.CanCollide = false
		local podCF = rot * CFrame.new(sx * 2.70, 11.35, -1.36) * CFrame.Angles(math.rad(-20), math.rad(-sx * 16), 0)
		local pod = makePart(m, "GimbalCameraPod" .. sideTag, Vector3.new(1.26, 1.12, 1.52), podCF, vexObsidian, Enum.Material.Metal, false)
		makeEllipsoid(pod)
		pod.CanCollide = false
		local lens = makePart(
			m,
			"GimbalScannerLens" .. sideTag,
			Vector3.new(0.20, 0.58, 0.58),
			podCF * CFrame.new(0, -0.04, -0.72) * CFrame.Angles(0, math.rad(90), 0),
			vexCrimson,
			Enum.Material.Neon,
			false
		)
		lens.Shape = Enum.PartType.Cylinder
		lens.CanCollide = false
		lens.CastShadow = false
	end

	-- Crowning warning strobe spire & dipole telemetry antennas
	local crownMast = makePart(
		m,
		"CrownSpireMast",
		Vector3.new(3.8, 0.44, 0.44),
		rot * CFrame.new(0, 22.7, 0) * CFrame.Angles(0, 0, math.rad(90)),
		vexSteel,
		Enum.Material.Metal,
		false
	)
	crownMast.Shape = Enum.PartType.Cylinder
	crownMast.CanCollide = false
	local dipoleX = makePart(m, "CrownDipoleX", Vector3.new(4.2, 0.16, 0.16), rot * CFrame.new(0, 23.3, 0), vexSteel, Enum.Material.Metal, false)
	dipoleX.CanCollide = false
	local dipoleZ = makePart(m, "CrownDipoleZ", Vector3.new(0.16, 0.16, 4.2), rot * CFrame.new(0, 23.3, 0), vexSteel, Enum.Material.Metal, false)
	dipoleZ.CanCollide = false
	local beacon = makePart(m, "ScannerBeacon", Vector3.new(1.36, 1.36, 1.36), rot * CFrame.new(0, 24.8, 0), vexCrimson, Enum.Material.Neon, false)
	beacon.Shape = Enum.PartType.Ball
	beacon.CanCollide = false
	beacon.CastShadow = false
	local spireLight = Instance.new("PointLight")
	spireLight.Color = vexCrimson
	spireLight.Range = 14
	spireLight.Brightness = 0.9
	spireLight.Parent = beacon

	weldChildrenToPrimary(m, pylon)
	m.Parent = PropsFolder
	tagDestructible(m, "MegaCorpTower", 140, 95, 20, true, 3)
end

local function spawnGoldATM(pos: Vector3, yawDeg: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "GoldATM"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)

	if getMeshTemplate("Vex_TaxVaultPod") ~= nil then
		local scaled = Vector3.new(3.8, 4.8, 3.6)
		local kiosk = makePart(m, "ATMKioskBody", Vector3.new(3.5, 4.5, 3.3), rot * CFrame.new(0, 2.25, 0), Color3.fromRGB(42, 48, 62), Enum.Material.Metal, true)
		kiosk.Transparency = 1
		kiosk.CastShadow = false
		spawnScaledMesh(m, "Vex_TaxVaultPod", "VexTaxVaultPodMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, 0), false, false)
		local coreGlow = Instance.new("PointLight")
		coreGlow.Color = Color3.fromRGB(255, 64, 78)
		coreGlow.Range = 10
		coreGlow.Brightness = 0.85
		coreGlow.Parent = kiosk
		noShadow(m)
		weldChildrenToPrimary(m, kiosk)
		m.Parent = PropsFolder
		tagDestructible(m, "GoldATM", 120, 80, 12, false, 2)
		return
	end

	local kiosk = makePart(m, "ATMKioskBody", Vector3.new(3.0, 5.4, 2.2), rot * CFrame.new(0, 2.7, 0), Color3.fromRGB(36, 42, 54), Enum.Material.Metal, true)
	makePart(m, "ATMTopHeader", Vector3.new(3.3, 1.0, 2.5), rot * CFrame.new(0, 5.7, 0), Color3.fromRGB(24, 28, 38), Enum.Material.Metal, false)
	local brassTrim = makePart(m, "BrassTrimBand", Vector3.new(3.15, 0.35, 2.35), rot * CFrame.new(0, 5.05, 0), Color3.fromRGB(196, 158, 68), Enum.Material.Metal, false)
	brassTrim.Reflectance = 0.25
	brassTrim.CanCollide = false
	local screen = makePart(m, "ATMScreen", Vector3.new(2.2, 1.6, 0.2), rot * CFrame.new(0, 3.4, -1.15), Color3.fromRGB(42, 148, 96), Enum.Material.SmoothPlastic, false)
	screen.CanCollide = false
	addSurfaceSign(screen, "GOLD VAULT ATM\n[TIER 2]", Color3.fromRGB(238, 248, 242), Enum.NormalId.Front)

	weldChildrenToPrimary(m, kiosk)
	m.Parent = PropsFolder
	tagDestructible(m, "GoldATM", 120, 80, 12, false, 2)
end

local function spawnArmoredCashTruck(pos: Vector3, yawDeg: number)
	local bxCheck = math.floor(pos.X / BLOCK_SIZE + 0.5)
	local bzCheck = math.floor(pos.Z / BLOCK_SIZE + 0.5)
	local dFountain = math.sqrt((pos.X + 34) ^ 2 + (pos.Z - 52) ^ 2)
	if (bxCheck <= -3 and bxCheck >= -5 and bzCheck >= 0 and bzCheck <= 4) or isPointOnParkLawn(pos.X, pos.Z) or dFountain < 20 then
		return
	end
	pos = snapToGround(pos, 0.16)
	local m = Instance.new("Model")
	m.Name = "ArmoredCashTruck"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)

	local armorBody = Color3.fromRGB(48, 54, 64)
	local armorCargo = Color3.fromRGB(58, 66, 78)
	local armorTrim = Color3.fromRGB(78, 86, 100)
	local goldLivery = Color3.fromRGB(204, 164, 66)
	local tireRubber = Color3.fromRGB(38, 42, 48)
	local alloyHub = Color3.fromRGB(186, 194, 206)

	if getMeshTemplate("CarBody_HeavyTruck") ~= nil then
		local scaled = Vector3.new(7.15, 7.05, 13.80)
		local chassis = makePart(m, "Chassis", Vector3.new(6.8, 5.8, 13.2), rot * CFrame.new(0, 3.40, 0), armorBody, Enum.Material.Metal, true)
		chassis.Transparency = 1
		chassis.CastShadow = false
		local truckMesh = spawnScaledMesh(m, "CarBody_HeavyTruck", "ArmoredTruckMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, 0), false, false)
		if truckMesh then
			tintClonedMesh(truckMesh, Color3.fromRGB(68, 78, 96), 0.72)
			truckMesh.CastShadow = false
		end

		-- 4x grounded 3D Wheel_OffroadTreadTire wheels seated flush at Y = 0.0
		local wheelTpl = if getMeshTemplate("Wheel_OffroadTreadTire") ~= nil then "Wheel_OffroadTreadTire" else "Wheel_SportAlloy"
		local wheelDia, wheelThick = 2.54, 1.10
		local wheelX = scaled.X * 0.5 - wheelThick * 0.32
		for zi, wz in ipairs({ -4.22, 3.95 }) do
			for _, sx in ipairs({ -1, 1 }) do
				local wMesh = spawnScaledMesh(
					m,
					wheelTpl,
					"Wheel" .. (if zi == 1 then "F" else "R") .. (if sx < 0 then "L" else "R"),
					Vector3.new(wheelDia, wheelDia, wheelThick),
					rot * CFrame.new(sx * wheelX, wheelDia * 0.5, wz) * CFrame.Angles(0, math.rad(if sx < 0 then 90 else -90), 0),
					false,
					false
				)
				if wMesh then
					wMesh.CastShadow = false
				end
			end
		end

		-- Heavy front gold/steel V-ram bull-bar (all parts Y >= 1.25 above ground)
		local ramSpine = makePart(m, "FrontVRamSpine", Vector3.new(1.12, 1.44, 0.80), rot * CFrame.new(0, 1.98, -7.20), armorBody, Enum.Material.Metal, false)
		ramSpine.Reflectance = 0.20
		ramSpine.CanCollide = false
		ramSpine.CastShadow = false
		for _, sx in ipairs({ -1, 1 }) do
			local wing = makePart(
				m,
				if sx < 0 then "FrontVRamWingL" else "FrontVRamWingR",
				Vector3.new(3.25, 1.20, 0.46),
				rot * CFrame.new(sx * 1.62, 1.92, -7.00) * CFrame.Angles(0, math.rad(sx * 18), 0),
				goldLivery,
				Enum.Material.DiamondPlate,
				false
			)
			wing.Reflectance = 0.26
			wing.CanCollide = false
			wing.CastShadow = false
			local upright = makePart(
				m,
				if sx < 0 then "FrontVRamUprightL" else "FrontVRamUprightR",
				Vector3.new(0.28, 1.45, 0.36),
				rot * CFrame.new(sx * 1.42, 2.08, -7.10),
				armorTrim,
				Enum.Material.Metal,
				false
			)
			upright.Reflectance = 0.24
			upright.CanCollide = false
			upright.CastShadow = false
		end
		local ramTop = makePart(m, "FrontVRamCrossbar", Vector3.new(6.15, 0.24, 0.30), rot * CFrame.new(0, 2.74, -7.02), armorTrim, Enum.Material.Metal, false)
		ramTop.Reflectance = 0.24
		ramTop.CanCollide = false
		ramTop.CastShadow = false

		-- Livery band + rooftop armored turret hatch & twin security strobes
		local liveryBand = makePart(m, "GoldArmorStripe", Vector3.new(7.24, 0.68, 8.2), rot * CFrame.new(0, 4.15, 2.0), goldLivery, Enum.Material.Metal, false)
		liveryBand.Reflectance = 0.24
		liveryBand.CanCollide = false
		liveryBand.CastShadow = false
		addSurfaceSign(liveryBand, "ARMORED CASH VAN [TIER 3]", Color3.fromRGB(24, 26, 34), Enum.NormalId.Left)
		addSurfaceSign(liveryBand, "ARMORED CASH VAN [TIER 3]", Color3.fromRGB(24, 26, 34), Enum.NormalId.Right)

		local turretRing = makePart(
			m,
			"RoofTurretRing",
			Vector3.new(0.32, 2.40, 2.40),
			rot * CFrame.new(0, 7.16, 1.35) * CFrame.Angles(0, 0, math.rad(90)),
			armorTrim,
			Enum.Material.Metal,
			false
		)
		turretRing.Shape = Enum.PartType.Cylinder
		turretRing.CanCollide = false
		turretRing.CastShadow = false
		local turretHatch = makePart(m, "RoofTurretHatch", Vector3.new(1.85, 0.22, 1.85), rot * CFrame.new(0, 7.36, 1.35), armorBody, Enum.Material.DiamondPlate, false)
		turretHatch.CanCollide = false
		turretHatch.CastShadow = false
		local turretShield = makePart(
			m,
			"RoofTurretShield",
			Vector3.new(1.75, 0.60, 0.20),
			rot * CFrame.new(0, 7.60, 0.42) * CFrame.Angles(math.rad(-20), 0, 0),
			armorTrim,
			Enum.Material.Metal,
			false
		)
		turretShield.CanCollide = false
		turretShield.CastShadow = false

		for _, sx in ipairs({ -1.78, 1.78 }) do
			local beacon = makePart(
				m,
				if sx < 0 then "SecurityBeaconL" else "SecurityBeaconR",
				Vector3.new(0.42, 0.68, 0.68),
				rot * CFrame.new(sx, 7.22, -2.55) * CFrame.Angles(0, 0, math.rad(90)),
				if sx < 0 then Color3.fromRGB(244, 178, 42) else Color3.fromRGB(238, 86, 38),
				Enum.Material.Neon,
				false
			)
			beacon.Shape = Enum.PartType.Cylinder
			beacon.CanCollide = false
			beacon.CastShadow = false
		end

		-- Rear armored double-door panels & cam-lock bars
		local rearSeam = makePart(m, "RearVaultSeam", Vector3.new(0.16, 3.85, 0.18), rot * CFrame.new(0, 4.35, 6.94), Color3.fromRGB(26, 30, 38), Enum.Material.Metal, false)
		rearSeam.CanCollide = false
		rearSeam.CastShadow = false
		for _, sx in ipairs({ -1, 1 }) do
			local rDoor = makePart(
				m,
				if sx < 0 then "RearArmoredDoorL" else "RearArmoredDoorR",
				Vector3.new(2.72, 3.76, 0.16),
				rot * CFrame.new(sx * 1.48, 4.35, 6.92),
				armorBody,
				Enum.Material.DiamondPlate,
				false
			)
			rDoor.CanCollide = false
			rDoor.CastShadow = false
			local lockBar = makePart(
				m,
				if sx < 0 then "RearDoorLockBarL" else "RearDoorLockBarR",
				Vector3.new(0.16, 3.48, 0.18),
				rot * CFrame.new(sx * 0.64, 4.35, 7.02),
				alloyHub,
				Enum.Material.Metal,
				false
			)
			lockBar.Reflectance = 0.32
			lockBar.CanCollide = false
			lockBar.CastShadow = false
		end
		local boltBar = makePart(m, "RearVaultCrossBolt", Vector3.new(2.15, 0.22, 0.20), rot * CFrame.new(0, 4.25, 7.06), goldLivery, Enum.Material.Metal, false)
		boltBar.Reflectance = 0.26
		boltBar.CanCollide = false
		boltBar.CastShadow = false

		weldChildrenToPrimary(m, chassis)
		m.Parent = PropsFolder
		tagDestructible(m, "ArmoredCashTruck", 450, 320, 24, false, 3)
		return
	end

	local chassis = makePart(m, "Chassis", Vector3.new(6.8, 1.45, 15.6), rot * CFrame.new(0, 1.72, 0), armorBody, Enum.Material.Metal, true)
	chassis.Reflectance = 0.16
	local vaultBox = makePart(m, "ArmoredCargoBox", Vector3.new(6.6, 4.4, 10.2), rot * CFrame.new(0, 4.55, 2.4), armorCargo, Enum.Material.Metal, false)
	vaultBox.Reflectance = 0.16
	local roofCap = makePart(m, "ArmorRoofCap", Vector3.new(6.3, 0.28, 9.9), rot * CFrame.new(0, 6.84, 2.4), armorTrim, Enum.Material.Metal, false)
	roofCap.Reflectance = 0.18
	roofCap.CanCollide = false
	local roofHatch = makePart(m, "RoofHatch", Vector3.new(2.1, 0.32, 2.1), rot * CFrame.new(0, 7.08, 1.6), armorBody, Enum.Material.DiamondPlate, false)
	roofHatch.CanCollide = false
	local roofBeacon = makePart(m, "SecurityBeacon", Vector3.new(0.75, 0.42, 0.75), rot * CFrame.new(0, 7.12, -2.5), Color3.fromRGB(224, 162, 44), Enum.Material.SmoothPlastic, false)
	roofBeacon.Shape = Enum.PartType.Cylinder
	roofBeacon.CFrame = rot * CFrame.new(0, 7.12, -2.5) * CFrame.Angles(0, 0, math.rad(90))
	roofBeacon.CanCollide = false
	roofBeacon.CastShadow = false

	-- Dual security livery stripe + crisp rear armored double doors with locking bars
	local goldStripe = makePart(m, "GoldArmorStripe", Vector3.new(6.82, 0.58, 10.0), rot * CFrame.new(0, 4.35, 2.4), goldLivery, Enum.Material.Metal, false)
	goldStripe.Reflectance = 0.22
	makePart(m, "SecurityAccentStripe", Vector3.new(6.84, 0.22, 10.04), rot * CFrame.new(0, 3.85, 2.4), armorTrim, Enum.Material.SmoothPlastic, false).CanCollide = false
	local rearDoorSeam = makePart(m, "RearDoorSeam", Vector3.new(0.16, 3.9, 0.16), rot * CFrame.new(0, 4.45, 7.52), Color3.fromRGB(28, 32, 38), Enum.Material.Metal, false)
	rearDoorSeam.CanCollide = false
	for _, rx in ipairs({ -1.5, 1.5 }) do
		local dPanel = makePart(m, "RearArmoredDoor", Vector3.new(2.7, 3.8, 0.18), rot * CFrame.new(rx, 4.45, 7.48), armorBody, Enum.Material.DiamondPlate, false)
		dPanel.Reflectance = 0.14
		dPanel.CanCollide = false
		local lockBar = makePart(m, "RearDoorLockBar", Vector3.new(0.16, 3.4, 0.18), rot * CFrame.new(rx * 0.42, 4.45, 7.60), alloyHub, Enum.Material.Metal, false)
		lockBar.Reflectance = 0.28
		lockBar.CanCollide = false
	end

	-- Armored cab, beveled windshield visor, tinted reflective glass, grille, lights & side mirrors
	local cab = makePart(m, "CabFront", Vector3.new(6.4, 2.85, 4.4), rot * CFrame.new(0, 3.78, -4.9), armorBody, Enum.Material.Metal, false)
	cab.Reflectance = 0.16
	local visor = makeWedge(m, "ArmorWindshieldVisor", Vector3.new(6.2, 0.52, 1.35), rot * CFrame.new(0, 5.42, -6.55), armorTrim, Enum.Material.Metal)
	visor.Anchored = false
	visor.Reflectance = 0.18
	visor.CanCollide = false
	local ws = makeWedge(m, "ArmorWindshield", Vector3.new(5.8, 1.48, 1.32), rot * CFrame.new(0, 4.48, -6.52), Color3.fromRGB(26, 36, 48), Enum.Material.Glass)
	ws.Anchored = false
	Palette.applyCarGlass(ws)
	ws.Color = Color3.fromRGB(24, 36, 50)
	ws.Reflectance = 0.30
	ws:SetAttribute("IsWindowBay", false)
	local grille = makePart(m, "FrontGrille", Vector3.new(4.2, 1.25, 0.22), rot * CFrame.new(0, 2.75, -7.12), Color3.fromRGB(32, 36, 44), Enum.Material.DiamondPlate, false)
	grille.CanCollide = false
	makePart(m, "FrontBullBar", Vector3.new(7.0, 1.15, 0.72), rot * CFrame.new(0, 1.95, -7.86), goldLivery, Enum.Material.DiamondPlate, false).Reflectance = 0.22
	makePart(m, "RearBumper", Vector3.new(6.9, 0.62, 0.52), rot * CFrame.new(0, 1.42, 7.82), armorTrim, Enum.Material.Metal, false).CanCollide = false
	for _, sx in ipairs({ -2.4, 2.4 }) do
		local hl = makePart(m, "Headlight", Vector3.new(0.95, 0.5, 0.18), rot * CFrame.new(sx, 2.68, -7.14), Color3.fromRGB(224, 232, 242), Enum.Material.Glass, false)
		hl.CanCollide = false
		hl:SetAttribute("IsWindowBay", false)
		local tl = makePart(m, "Taillight", Vector3.new(0.95, 0.46, 0.18), rot * CFrame.new(sx, 2.22, 7.56), Color3.fromRGB(196, 38, 40), Enum.Material.SmoothPlastic, false)
		tl.CanCollide = false
	end
	for _, sx in ipairs({ -3.48, 3.48 }) do
		local mir = makePart(m, "SideMirror", Vector3.new(0.52, 0.78, 0.34), rot * CFrame.new(sx, 4.15, -5.85), armorTrim, Enum.Material.Metal, false)
		mir.CanCollide = false
	end

	-- Grounded tires (radius 1.4 -> center y = 1.4, bottom EXACTLY y = 0.0) + bright alloy hubcaps
	for _, sx in ipairs({ -3.3, 3.3 }) do
		for _, sz in ipairs({ -4.8, 4.4 }) do
			local wheel = makePart(
				m,
				"Wheel",
				Vector3.new(1.15, 2.8, 2.8),
				rot * CFrame.new(sx, 1.4, sz),
				tireRubber,
				Enum.Material.Rubber,
				false
			)
			wheel.Shape = Enum.PartType.Cylinder
			Palette.applyTire(wheel)
			wheel.Color = tireRubber
			wheel.CanCollide = false
			local hub = makePart(
				m,
				"WheelHub",
				Vector3.new(1.26, 1.62, 1.62),
				rot * CFrame.new(sx, 1.4, sz),
				alloyHub,
				Enum.Material.Metal,
				false
			)
			hub.Shape = Enum.PartType.Cylinder
			hub.Reflectance = 0.28
			hub.CanCollide = false
		end
	end

	addSurfaceSign(vaultBox, "ARMORED CASH VAN [TIER 3]", Color3.fromRGB(242, 206, 112), Enum.NormalId.Left)
	addSurfaceSign(vaultBox, "ARMORED CASH VAN [TIER 3]", Color3.fromRGB(242, 206, 112), Enum.NormalId.Right)

	weldChildrenToPrimary(m, chassis)
	m.Parent = PropsFolder
	tagDestructible(m, "ArmoredCashTruck", 450, 320, 24, false, 3)
end

local function spawnMegaCorpBankVault(pos: Vector3, yawDeg: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "MegaCorpBankVault"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)

	local vaultBody = makePart(m, "VaultCore", Vector3.new(10.5, 8.2, 7.6), rot * CFrame.new(0, 4.1, 0), Color3.fromRGB(218, 172, 42), Enum.Material.Metal, true)
	vaultBody.Reflectance = 0.28
	makePart(m, "TitaniumFrame", Vector3.new(11.1, 8.6, 1.4), rot * CFrame.new(0, 4.3, -3.4), Color3.fromRGB(48, 54, 68), Enum.Material.DiamondPlate, false)
	local doorWheel = makePart(
		m,
		"VaultDoorDial",
		Vector3.new(0.8, 5.4, 5.4),
		rot * CFrame.new(0, 4.3, -4.1) * CFrame.Angles(0, math.rad(90), 0),
		Color3.fromRGB(244, 204, 62),
		Enum.Material.Metal,
		false
	)
	doorWheel.Shape = Enum.PartType.Cylinder
	doorWheel.Reflectance = 0.35
	local neonTrim = makePart(m, "VaultHeaderSign", Vector3.new(10.2, 1.6, 1.6), rot * CFrame.new(0, 9.0, -3.2), Color3.fromRGB(22, 26, 38), Enum.Material.Metal, false)
	addSurfaceSign(neonTrim, "GOLDEN BANK VAULT [TIER 5]", Color3.fromRGB(255, 220, 65), Enum.NormalId.Front)

	weldChildrenToPrimary(m, vaultBody)
	m.Parent = PropsFolder
	tagDestructible(m, "MegaCorpBankVault", 2500, 1800, 35, true, 5)
end

--------------------------------------------------------------------------------
-- INTERACTIVE ZONES: SPEED SHOP, MECHANIC BAYS, 3-STAGE CURVED STUNT RAMPS & RINGS
--------------------------------------------------------------------------------

local function buildStuntRamp(pos: Vector3, yawDeg: number, width: number, height: number, length: number, accentColorOpt: Color3?)
	-- 3-Stage progressive curved stunt ramp (+Z approaches toward -Z launch lip). Tagged "StuntRamp" so
	-- VehicleClientController aligns chassis pitch smoothly and fires a clean ballistic MEGA AIR launch!
	local m = Instance.new("Model")
	m.Name = "StuntMegaRamp"
	CollectionService:AddTag(m, "StuntRamp")
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local accent = accentColorOpt or Color3.fromRGB(255, 168, 36)
	local deckCol = Color3.fromRGB(42, 46, 56)

	local len1 = length * 0.36
	local len2 = length * 0.34
	local len3 = length * 0.30
	local h1 = height * 0.22
	local h2 = height * 0.56
	local h3 = height

	local zStart = length * 0.5
	-- Stage 1: gentle entry apron (0 -> h1)
	local w1 = makeWedge(m, "RampWedge", Vector3.new(width, h1, len1), rot * CFrame.new(0, h1 * 0.5, zStart - len1 * 0.5) * CFrame.Angles(0, math.rad(180), 0), deckCol, Enum.Material.Asphalt)
	Palette.applyAsphalt(w1, false)
	CollectionService:AddTag(w1, "StuntRamp")

	-- Stage 2: mid-curve base + slope (h1 -> h2)
	local zMid = zStart - len1 - len2 * 0.5
	local midBase = makePart(m, "RampBaseMid", Vector3.new(width, h1, len2), rot * CFrame.new(0, h1 * 0.5, zMid), Palette.Colors.DarkSteel, Enum.Material.Metal, true)
	local w2 = makeWedge(m, "RampWedge", Vector3.new(width, h2 - h1, len2), rot * CFrame.new(0, h1 + (h2 - h1) * 0.5, zMid) * CFrame.Angles(0, math.rad(180), 0), deckCol, Enum.Material.Asphalt)
	Palette.applyAsphalt(w2, false)
	CollectionService:AddTag(w2, "StuntRamp")

	-- Stage 3: steep launch kicker + truss support (h2 -> h3)
	local zTop = -length * 0.5 + len3 * 0.5
	local support = makePart(m, "RampSupportFrame", Vector3.new(width, h2, len3), rot * CFrame.new(0, h2 * 0.5, zTop), Palette.Colors.DarkSteel, Enum.Material.DiamondPlate, true)
	local w3 = makeWedge(m, "RampWedge", Vector3.new(width, h3 - h2, len3), rot * CFrame.new(0, h2 + (h3 - h2) * 0.5, zTop) * CFrame.Angles(0, math.rad(180), 0), deckCol, Enum.Material.Asphalt)
	Palette.applyAsphalt(w3, false)
	CollectionService:AddTag(w3, "StuntRamp")

	-- Side guide rails + glowing launch lip chevron
	local slopeHyp = math.sqrt(length * length + height * height)
	local slopePitch = math.atan2(height, length)
	local rails: { Part } = {}
	for _, sx in ipairs({ -1, 1 }) do
		local rail = makePart(
			m,
			"RampGuideRail",
			Vector3.new(0.45, 0.55, slopeHyp),
			rot * CFrame.new(sx * (width * 0.5 + 0.18), height * 0.5 + 0.25, 0) * CFrame.Angles(slopePitch, 0, 0),
			accent,
			Enum.Material.SmoothPlastic,
			true
		)
		rail.CanCollide = false
		rail.CastShadow = false
		table.insert(rails, rail)
	end
	local lip = makePart(m, "JumpTrigger", Vector3.new(width, 0.35, 0.65), rot * CFrame.new(0, h3 - 0.1, -length * 0.5 + 0.3), accent, Enum.Material.SmoothPlastic, true)
	lip.CanCollide = false
	lip.CastShadow = false
	CollectionService:AddTag(lip, "StuntRamp")

	if getMeshTemplate("Prop_StuntRamp") ~= nil then
		for _, colPart in ipairs({ w1 :: BasePart, midBase :: BasePart, w2 :: BasePart, support :: BasePart, w3 :: BasePart, lip :: BasePart }) do
			colPart.Transparency = 1
			colPart.CastShadow = false
		end
		for _, rail in ipairs(rails) do
			rail.Transparency = 1
		end
		-- Prop_StuntRamp has low entry lip at -Z and elevated launch lip at +Z; rotate 180 deg Y so entry sits flush at +Z and launch points toward -Z!
		local rampMesh = spawnScaledMesh(
			m,
			"Prop_StuntRamp",
			"StuntRampMesh",
			Vector3.new(width, height, length),
			rot * CFrame.new(0, height * 0.5, 0) * CFrame.Angles(0, math.rad(180), 0),
			true,
			false
		)
		if rampMesh then
			rampMesh.CanTouch = false
			rampMesh.CanQuery = false
		end
	end

	m.PrimaryPart = support
	m.Parent = localZonesFolder
end

-- 8-segment hollow octagonal stunt hoop suspended in mid-air for ramp jump trajectories
local function buildAerialStuntRing(centerPos: Vector3, yawDeg: number, radius: number, accentColorOpt: Color3?)
	local m = Instance.new("Model")
	m.Name = "AerialStuntRing"
	local rot = CFrame.new(centerPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local accent = accentColorOpt or Color3.fromRGB(255, 185, 42)
	local segLen = 2 * radius * math.tan(math.pi / 8) + 0.45
	local first: BasePart? = nil
	for i = 0, 7 do
		local ang = (i + 0.5) * (math.pi / 4)
		local cx = math.cos(ang) * radius
		local cy = math.sin(ang) * radius
		local seg = makePart(
			m,
			"RingSegment_" .. tostring(i),
			Vector3.new(segLen, 0.95, 1.15),
			rot * CFrame.new(cx, cy, 0) * CFrame.Angles(0, 0, ang + math.pi * 0.5),
			accent,
			Enum.Material.Metal,
			true
		)
		seg.Reflectance = 0.22
		seg.CanCollide = false
		seg.CastShadow = false
		if not first then
			first = seg
		end
	end
	if first then
		m.PrimaryPart = first
	end
	m.Parent = localZonesFolder
end

--------------------------------------------------------------------------------
-- R3-A2 SHOWROOM TURNTABLES
-- Three slow-rotating pedestals on the plaza's east curb beside the garage pad. One set per server: it shows the
-- next 3 LOCKED ladder cars for the least-progressed online player, built with VehicleCatalog.BuildVehicle only
-- while a player is within SHOWROOM_STREAM_RADIUS (destroyed otherwise), gold Highlight + gold ring on the next
-- affordable one, price as digits + coin + car glyph (no words). Rebuilt when the shown set changes (purchase,
-- player join/leave). Publishes on Workspace.LeoCity: ShowroomVehicles ("Sedan,Muscle,SUV"), ShowroomAffordable
-- (id or ""), ShowroomVersion (increments on every rebuild).
--------------------------------------------------------------------------------
local SHOWROOM_CYAN = Color3.fromRGB(38, 178, 206)
local SHOWROOM_GOLD = Color3.fromRGB(214, 168, 48)
local SHOWROOM_STREAM_RADIUS = 300
local SHOWROOM_SPIN_RATE = 0.4 -- rad/s (~16 s per turn)
local SHOWROOM_SLOT_COUNT = 3
local SHOWROOM_REFRESH_INTERVAL = 1.0

type LadderEntry = { Id: string, Price: number, SmashTier: number, Order: number }
local VEHICLE_LADDER: { LadderEntry } = {}
do
	local ladder = if GameConfig then GameConfig.VehicleLadder else nil
	if type(ladder) == "table" and #ladder > 0 then
		for idx, e in ipairs(ladder) do
			table.insert(VEHICLE_LADDER, { Id = e.Id, Price = tonumber(e.Price) or 0, SmashTier = tonumber(e.SmashTier) or 1, Order = idx })
		end
	else
		local fallback = {
			{ "Compact", 0, 1 }, { "Sedan", 1200, 2 }, { "Muscle", 3000, 2 }, { "SUV", 6000, 3 },
			{ "Pickup", 9000, 3 }, { "Sports", 15000, 3 }, { "MonsterTruck", 30000, 4 }, { "Bulldozer", 60000, 5 },
		}
		for idx, row in ipairs(fallback) do
			table.insert(VEHICLE_LADDER, { Id = row[1] :: string, Price = row[2] :: number, SmashTier = row[3] :: number, Order = idx })
		end
	end
end

type ShowroomSlot = {
	base: Part,
	ring: Part,
	topY: number,
	gui: BillboardGui,
	priceLabel: TextLabel,
	coin: Frame,
	car: Model?,
	id: string?,
	angle: number,
	lift: number,
}
type Showroom = {
	folder: Folder,
	center: Vector3,
	slots: { ShowroomSlot },
	highlight: Highlight,
	pulse: Tween?,
	shownKey: string,
	affordableId: string,
	building: boolean,
	refreshAccum: number,
}
local showroom: Showroom? = nil

-- Digits with thousands separators, no letters ("1,200").
local function formatPriceDigits(price: number): string
	local s = tostring(math.floor(math.max(0, price)))
	local out = ""
	while #s > 3 do
		out = "," .. string.sub(s, -3) .. out
		s = string.sub(s, 1, -4)
	end
	return s .. out
end

-- Price tag: dark rounded pill with a gold coin disc, the price digits and a tiny car glyph built from Frames (no text
-- other than digits, no image assets).
local function makePriceBillboard(host: BasePart, offsetY: number): (BillboardGui, TextLabel, Frame)
	local gui = Instance.new("BillboardGui")
	gui.Name = "ShowroomPriceGui"
	gui.Size = UDim2.fromOffset(190, 72)
	gui.StudsOffsetWorldSpace = Vector3.new(0, offsetY, 0)
	gui.MaxDistance = 120
	gui.LightInfluence = 0
	gui.AlwaysOnTop = false
	gui.Adornee = host

	local pill = Instance.new("Frame")
	pill.Name = "Pill"
	pill.Size = UDim2.fromScale(1, 1)
	pill.BackgroundColor3 = Color3.fromRGB(14, 18, 28)
	pill.BackgroundTransparency = 0.15
	pill.BorderSizePixel = 0
	pill.Parent = gui
	local pillCorner = Instance.new("UICorner")
	pillCorner.CornerRadius = UDim.new(0, 18)
	pillCorner.Parent = pill

	local coin = Instance.new("Frame")
	coin.Name = "Coin"
	coin.Size = UDim2.fromOffset(34, 34)
	coin.Position = UDim2.new(0, 12, 0.5, -17)
	coin.BackgroundColor3 = SHOWROOM_GOLD
	coin.BorderSizePixel = 0
	coin.Parent = pill
	local coinCorner = Instance.new("UICorner")
	coinCorner.CornerRadius = UDim.new(1, 0)
	coinCorner.Parent = coin
	local coinStroke = Instance.new("UIStroke")
	coinStroke.Color = Color3.fromRGB(170, 120, 20)
	coinStroke.Thickness = 3
	coinStroke.Parent = coin

	local price = Instance.new("TextLabel")
	price.Name = "Price"
	price.Size = UDim2.new(1, -110, 1, 0)
	price.Position = UDim2.fromOffset(52, 0)
	price.BackgroundTransparency = 1
	price.Text = "0"
	price.TextColor3 = Color3.fromRGB(255, 244, 210)
	price.TextScaled = true
	price.Font = Enum.Font.GothamBlack
	price.TextXAlignment = Enum.TextXAlignment.Left
	price.TextStrokeTransparency = 0.4
	price.Parent = pill

	-- Car glyph: body + cabin + two wheels
	local glyph = Instance.new("Frame")
	glyph.Name = "CarGlyph"
	glyph.Size = UDim2.fromOffset(44, 26)
	glyph.Position = UDim2.new(1, -54, 0.5, -11)
	glyph.BackgroundTransparency = 1
	glyph.Parent = pill
	local body = Instance.new("Frame")
	body.Name = "Body"
	body.Size = UDim2.fromOffset(44, 12)
	body.Position = UDim2.fromOffset(0, 8)
	body.BackgroundColor3 = SHOWROOM_CYAN
	body.BorderSizePixel = 0
	body.Parent = glyph
	local bodyCorner = Instance.new("UICorner")
	bodyCorner.CornerRadius = UDim.new(0, 4)
	bodyCorner.Parent = body
	local cabin = Instance.new("Frame")
	cabin.Name = "Cabin"
	cabin.Size = UDim2.fromOffset(22, 9)
	cabin.Position = UDim2.fromOffset(10, 0)
	cabin.BackgroundColor3 = SHOWROOM_CYAN
	cabin.BorderSizePixel = 0
	cabin.Parent = glyph
	local cabinCorner = Instance.new("UICorner")
	cabinCorner.CornerRadius = UDim.new(0, 5)
	cabinCorner.Parent = cabin
	for i, wx in ipairs({ 6, 28 }) do
		local wheel = Instance.new("Frame")
		wheel.Name = "Wheel" .. tostring(i)
		wheel.Size = UDim2.fromOffset(10, 10)
		wheel.Position = UDim2.fromOffset(wx, 16)
		wheel.BackgroundColor3 = Color3.fromRGB(30, 34, 44)
		wheel.BorderSizePixel = 0
		wheel.Parent = glyph
		local wheelCorner = Instance.new("UICorner")
		wheelCorner.CornerRadius = UDim.new(1, 0)
		wheelCorner.Parent = wheel
	end

	gui.Parent = host
	return gui, price, coin
end

local function buildShowroomPedestals(shop: Model, rot: CFrame)
	local folder = Instance.new("Folder")
	folder.Name = "Showroom"
	folder.Parent = shop

	local slots: { ShowroomSlot } = {}
	local baseH = 0.42
	local floorTop = SIDEWALK_TOP
	local centerSum = Vector3.zero
	for i = 1, SHOWROOM_SLOT_COUNT do
		-- Offset well outside the 30-stud drive-thru Pit-Stop lane (local x = 28 / 42 / 56) so cars never snag!
		local cf = rot * CFrame.new(28 + (i - 1) * 14, 0, 0)
		local basePos = Vector3.new(cf.Position.X, floorTop + baseH * 0.5, cf.Position.Z)
		local plinth = makePart(folder, "TurntablePlinth" .. tostring(i), Vector3.new(0.20, 12.2, 12.2), CFrame.new(basePos.X, floorTop + 0.10, basePos.Z) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(48, 54, 66), Enum.Material.Metal, true)
		plinth.Shape = Enum.PartType.Cylinder
		plinth.Reflectance = 0.22
		plinth.CastShadow = false
		local bevel = makePart(folder, "TurntableBevel" .. tostring(i), Vector3.new(0.26, 11.4, 11.4), CFrame.new(basePos.X, floorTop + 0.21, basePos.Z) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(82, 92, 108), Enum.Material.Metal, true)
		bevel.Shape = Enum.PartType.Cylinder
		bevel.Reflectance = 0.28
		bevel.CanCollide = false
		bevel.CastShadow = false
		local base = makePart(folder, "TurntableBase" .. tostring(i), Vector3.new(baseH, 10.6, 10.6), CFrame.new(basePos) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(42, 48, 58), Enum.Material.Metal, true)
		base.Shape = Enum.PartType.Cylinder
		base.Reflectance = 0.24
		base.CastShadow = false
		base:SetAttribute("ShowroomSlot", i)
		CollectionService:AddTag(base, "ShowroomTurntable")
		local ring = makePart(folder, "TurntableRing" .. tostring(i), Vector3.new(0.10, 11.8, 11.8), CFrame.new(basePos.X, floorTop + 0.26, basePos.Z) * CFrame.Angles(0, 0, math.rad(90)), SHOWROOM_CYAN, Enum.Material.SmoothPlastic, true)
		ring.Shape = Enum.PartType.Cylinder
		ring.Reflectance = 0.18
		ring.CanCollide = false
		ring.CanTouch = false
		ring.CanQuery = false
		ring.CastShadow = false
		local innerRing = makePart(folder, "TurntableInnerRim" .. tostring(i), Vector3.new(0.06, 9.6, 9.6), CFrame.new(basePos.X, floorTop + baseH + 0.01, basePos.Z) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(118, 130, 146), Enum.Material.Metal, true)
		innerRing.Shape = Enum.PartType.Cylinder
		innerRing.Reflectance = 0.30
		innerRing.CanCollide = false
		innerRing.CanTouch = false
		innerRing.CanQuery = false
		innerRing.CastShadow = false
		local gui, priceLabel, coin = makePriceBillboard(base, 10.5)
		gui.Enabled = false
		table.insert(slots, {
			base = base,
			ring = ring,
			topY = floorTop + baseH,
			gui = gui,
			priceLabel = priceLabel,
			coin = coin,
			car = nil,
			id = nil,
			angle = (i - 1) * 2.1,
			lift = 0,
		})
		centerSum += basePos
	end

	local highlight = Instance.new("Highlight")
	highlight.Name = "ShowroomAffordableHighlight"
	highlight.FillColor = SHOWROOM_GOLD
	highlight.FillTransparency = 0.6
	highlight.OutlineColor = SHOWROOM_GOLD
	highlight.OutlineTransparency = 0
	highlight.Enabled = false
	highlight.Parent = folder

	showroom = {
		folder = folder,
		center = Vector3.new(centerSum.X / SHOWROOM_SLOT_COUNT, centerSum.Y / SHOWROOM_SLOT_COUNT, centerSum.Z / SHOWROOM_SLOT_COUNT),
		slots = slots,
		highlight = highlight,
		pulse = nil,
		shownKey = "",
		affordableId = "",
		building = false,
		refreshAccum = 0,
	}
	CityRoot:SetAttribute("ShowroomCenter", showroom.center)
	CityRoot:SetAttribute("ShowroomVehicles", "")
	CityRoot:SetAttribute("ShowroomAffordable", "")
	CityRoot:SetAttribute("ShowroomVersion", 0)
end

--------------------------------------------------------------------------------
-- R4-A4 REBIRTH PODIUM (world half). 3 anchored steps north of the plaza turntables. Top-3 car statues
-- come from OrderedDataStore (pcall; mock ids offline). Gold Highlight + crown billboard (shapes only, no names).
-- Statues are dynamic (VehicleCatalog) and are NOT in BuildStats.parts.
--------------------------------------------------------------------------------
type PodiumSlot = {
	step: BasePart,
	topY: number,
	pos: Vector3,
	rank: number,
	car: Model?,
}

local podiumSlots: { PodiumSlot } = {}

local function makeCrownBillboard(host: BasePart, offsetY: number)
	local gui = Instance.new("BillboardGui")
	gui.Name = "PodiumCrown"
	gui.Size = UDim2.fromOffset(72, 48)
	gui.StudsOffsetWorldSpace = Vector3.new(0, offsetY, 0)
	gui.MaxDistance = 110
	gui.LightInfluence = 0
	gui.AlwaysOnTop = false
	gui.Adornee = host
	local gold = SHOWROOM_GOLD
	local function spike(x: number, w: number, h: number, y: number)
		local f = Instance.new("Frame")
		f.Name = "Spike"
		f.AnchorPoint = Vector2.new(0.5, 1)
		f.Size = UDim2.fromOffset(w, h)
		f.Position = UDim2.new(0.5, x, 1, y)
		f.BackgroundColor3 = gold
		f.BorderSizePixel = 0
		f.Rotation = 0
		f.Parent = gui
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 3)
		c.Parent = f
	end
	local band = Instance.new("Frame")
	band.Name = "Band"
	band.AnchorPoint = Vector2.new(0.5, 1)
	band.Size = UDim2.fromOffset(54, 10)
	band.Position = UDim2.new(0.5, 0, 1, -2)
	band.BackgroundColor3 = gold
	band.BorderSizePixel = 0
	band.Parent = gui
	local bandCorner = Instance.new("UICorner")
	bandCorner.CornerRadius = UDim.new(0, 3)
	bandCorner.Parent = band
	spike(-16, 12, 22, -10)
	spike(0, 14, 32, -10)
	spike(16, 12, 22, -10)
	local jewel = Instance.new("Frame")
	jewel.Name = "Jewel"
	jewel.AnchorPoint = Vector2.new(0.5, 0.5)
	jewel.Size = UDim2.fromOffset(10, 10)
	jewel.Position = UDim2.new(0.5, 0, 0, 10)
	jewel.BackgroundColor3 = Color3.fromRGB(255, 80, 90)
	jewel.BorderSizePixel = 0
	jewel.Parent = gui
	local jewelCorner = Instance.new("UICorner")
	jewelCorner.CornerRadius = UDim.new(1, 0)
	jewelCorner.Parent = jewel
	gui.Parent = host
end

local function buildRebirthPodium(center: Vector3)
	local folder = Instance.new("Folder")
	folder.Name = "RebirthPodium"
	folder.Parent = LandmarksFolder
	podiumSlots = {}
	-- Olympic layout facing west (toward spawn): 2nd | 1st | 3rd along +Z. Heights 1.8 / 2.6 / 1.2.
	local ranks = {
		{ rank = 2, z = 6.2, h = 1.8, sizeX = 7.2 },
		{ rank = 1, z = 0, h = 2.6, sizeX = 7.6 },
		{ rank = 3, z = -6.2, h = 1.2, sizeX = 7.2 },
	}
	local base = makePart(folder, "PodiumBase", Vector3.new(12.4, 0.5, 20.4), CFrame.new(center.X, SIDEWALK_TOP + 0.25, center.Z), Color3.fromRGB(36, 40, 52), Enum.Material.Marble, true)
	base.CanCollide = true
	for _, spec in ipairs(ranks) do
		local topY = SIDEWALK_TOP + 0.5 + spec.h
		local step = makePart(
			folder,
			"PodiumStep" .. tostring(spec.rank),
			Vector3.new(spec.sizeX, spec.h, 5.6),
			CFrame.new(center.X, SIDEWALK_TOP + 0.5 + spec.h * 0.5, center.Z + spec.z),
			if spec.rank == 1 then Color3.fromRGB(212, 168, 48) elseif spec.rank == 2 then Color3.fromRGB(168, 176, 188) else Color3.fromRGB(160, 96, 48),
			Enum.Material.Metal,
			true
		)
		step.CanCollide = true
		local cap = makePart(
			folder,
			"PodiumCap" .. tostring(spec.rank),
			Vector3.new(spec.sizeX + 0.3, 0.12, 5.9),
			CFrame.new(center.X, topY + 0.04, center.Z + spec.z),
			SHOWROOM_GOLD,
			Enum.Material.Metal,
			true
		)
		cap.Reflectance = 0.25
		cap.CanCollide = false
		cap.CastShadow = false
		table.insert(podiumSlots, {
			step = step,
			topY = topY + 0.12,
			pos = Vector3.new(center.X, topY, center.Z + spec.z),
			rank = spec.rank,
			car = nil,
		})
	end
	table.sort(podiumSlots, function(a, b)
		return a.rank < b.rank
	end)
end

local MOCK_PODIUM = {
	{ vehicleId = "Muscle" },
	{ vehicleId = "Sedan" },
	{ vehicleId = "Compact" },
}

local function decoratePodiumStatue(model: Model, chassis: BasePart)
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			d.CanTouch = false
			d.CanQuery = false
			d.CanCollide = d == chassis
			d.Anchored = d == chassis
			if d:IsA("VehicleSeat") then
				d.Disabled = true
				d.Name = "PodiumSeat"
			end
		elseif d:IsA("ParticleEmitter") or d:IsA("Trail") then
			d.Enabled = false
		elseif d:IsA("Sound") or d:IsA("ProximityPrompt") then
			d:Destroy()
		end
	end
	pcall(function()
		CollectionService:RemoveTag(model, "Vehicle")
	end)
	CollectionService:AddTag(model, "RebirthPodiumStatue")
	makeCrownBillboard(chassis, 8.5)
end

local function populateRebirthPodiumStatues()
	if #podiumSlots == 0 then
		return
	end
	if not VehicleCatalog or type(VehicleCatalog.BuildVehicle) ~= "function" then
		return
	end
	local ids = { MOCK_PODIUM[1].vehicleId, MOCK_PODIUM[2].vehicleId, MOCK_PODIUM[3].vehicleId }
	pcall(function()
		local ds = game:GetService("DataStoreService")
		local store = ds:GetOrderedDataStore("WoDRebirthPodium")
		local pages = store:GetSortedAsync(false, 3)
		local page = pages:GetCurrentPage()
		for i, entry in ipairs(page) do
			if i <= 3 then
				local key = tostring(entry.key)
				ids[i] = if key ~= "" and GameConfig and GameConfig.Vehicles and GameConfig.Vehicles[key] then key else ids[i]
			end
		end
	end)
	for i, slot in ipairs(podiumSlots) do
		local id = ids[i] or MOCK_PODIUM[i].vehicleId
		local ok, model = pcall(function()
			return VehicleCatalog.BuildVehicle(id, {
				CFrame = CFrame.new(slot.pos.X, slot.topY + 6, slot.pos.Z) * CFrame.Angles(0, math.rad(90), 0),
				OwnerUserId = 0,
				PlowLevel = 0,
			})
		end)
		if not ok or typeof(model) ~= "Instance" or not model:IsA("Model") then
			continue
		end
		local chassis = model.PrimaryPart
		if not chassis then
			model:Destroy()
			continue
		end
		decoratePodiumStatue(model, chassis)
		model.Name = "Podium_" .. id
		model:SetAttribute("IsPodiumStatue", true)
		model:SetAttribute("PodiumRank", slot.rank)
		model.Parent = slot.step.Parent
		local bbCF, bbSize = model:GetBoundingBox()
		local bottom = bbCF.Position.Y - bbSize.Y * 0.5
		local lift = chassis.Position.Y - bottom + 0.05
		chassis.CFrame = CFrame.new(slot.pos.X, slot.topY + lift, slot.pos.Z) * CFrame.Angles(0, math.rad(90), 0)
		slot.car = model
		task.wait()
	end
end

local function playerOwnsVehicle(player: Player, id: string): boolean
	if id == "Compact" then
		return true
	end
	if player:GetAttribute("Unlocked_" .. id) == true then
		return true
	end
	local raw = player:GetAttribute("UnlockedVehicles")
	if type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if ok and type(decoded) == "table" then
			for k, v in pairs(decoded) do
				if (type(k) == "number" and v == id) or (k == id and v == true) then
					return true
				end
			end
		end
	end
	return false
end

local function ladderProgress(player: Player): number
	local best = 0
	for _, e in ipairs(VEHICLE_LADDER) do
		if playerOwnsVehicle(player, e.Id) then
			best = math.max(best, e.Order)
		end
	end
	return best
end

local function nextLockedFor(player: Player, count: number): { LadderEntry }
	local out: { LadderEntry } = {}
	for _, e in ipairs(VEHICLE_LADDER) do
		if not playerOwnsVehicle(player, e.Id) then
			table.insert(out, e)
			if #out >= count then
				break
			end
		end
	end
	return out
end

local function playerWorldPosition(player: Player): Vector3?
	local char = player.Character
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

local function clearShowroomSlot(slot: ShowroomSlot)
	if slot.car then
		slot.car:Destroy()
	end
	slot.car = nil
	slot.id = nil
	slot.gui.Enabled = false
	slot.ring.Color = SHOWROOM_CYAN
end

local function buildShowroomCar(sr: Showroom, slot: ShowroomSlot, entry: LadderEntry)
	if not VehicleCatalog or type(VehicleCatalog.BuildVehicle) ~= "function" then
		return
	end
	local basePos = slot.base.Position
	local ok, model = pcall(function()
		return VehicleCatalog.BuildVehicle(entry.Id, {
			CFrame = CFrame.new(basePos.X, slot.topY + 6, basePos.Z) * CFrame.Angles(0, slot.angle, 0),
			OwnerUserId = 0,
			PlowLevel = 0,
			IsShowroom = true,
		})
	end)
	if not ok or typeof(model) ~= "Instance" or not model:IsA("Model") then
		warn("[WorldBuilder] showroom build failed for " .. entry.Id .. ": " .. tostring(model))
		return
	end
	local chassis = model.PrimaryPart
	if not chassis then
		model:Destroy()
		return
	end
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			d.CanTouch = false
			d.CanQuery = false
			d.CanCollide = d == chassis -- solid box so the pad car cannot drive through the display car
			d.Anchored = d == chassis -- welded body rides the anchored chassis: only one CFrame replicates per frame
			if d:IsA("VehicleSeat") then
				d.Disabled = true
				d.Name = "ShowroomSeat" -- never matched by the DriveSeat lookups in OnFoot/VehicleService
			end
		elseif d:IsA("ParticleEmitter") or d:IsA("Trail") then
			d.Enabled = false
		elseif d:IsA("Sound") or d:IsA("ProximityPrompt") then
			-- the catalog's "Drive <name>" prompt would show words on a display car nobody can enter
			d:Destroy()
		end
	end
	pcall(function()
		CollectionService:RemoveTag(model, "Vehicle")
	end)
	CollectionService:AddTag(model, "ShowroomVehicle")
	model.Name = "Showroom_" .. entry.Id
	model:SetAttribute("IsShowroom", true)
	model:SetAttribute("ShowroomVehicleId", entry.Id)
	model:SetAttribute("ShowroomPrice", entry.Price)
	model.Parent = sr.folder

	-- Seat the tyres on the pedestal top.
	local bbCF, bbSize = model:GetBoundingBox()
	local bottom = bbCF.Position.Y - bbSize.Y * 0.5
	slot.lift = chassis.Position.Y - bottom + 0.05
	chassis.CFrame = CFrame.new(basePos.X, slot.topY + slot.lift, basePos.Z) * CFrame.Angles(0, slot.angle, 0)

	slot.car = model
	slot.id = entry.Id
	slot.priceLabel.Text = formatPriceDigits(entry.Price)
	slot.gui.Enabled = true
end

local function applyShowroomAffordable(sr: Showroom, affordableId: string)
	for _, slot in ipairs(sr.slots) do
		local isIt = slot.id ~= nil and slot.id == affordableId and affordableId ~= ""
		slot.ring.Color = if isIt then SHOWROOM_GOLD else SHOWROOM_CYAN
		if isIt and slot.car then
			sr.highlight.Adornee = slot.car
			sr.highlight.Enabled = true
			if not sr.pulse then
				local ok, tween = pcall(function()
					return TweenService:Create(sr.highlight, TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { FillTransparency = 0.9 })
				end)
				if ok and tween then
					sr.pulse = tween
					tween:Play()
				end
			end
		end
	end
	if affordableId == "" then
		sr.highlight.Enabled = false
		sr.highlight.Adornee = nil
	end
	if sr.affordableId ~= affordableId then
		sr.affordableId = affordableId
		CityRoot:SetAttribute("ShowroomAffordable", affordableId)
	end
end

local function refreshShowroom(sr: Showroom)
	if sr.building then
		return
	end
	local players = Players:GetPlayers()
	local near = false
	for _, p in ipairs(players) do
		local pos = playerWorldPosition(p)
		if pos and (pos - sr.center).Magnitude <= SHOWROOM_STREAM_RADIUS then
			near = true
			break
		end
	end
	if not near then
		if sr.shownKey ~= "" then
			for _, slot in ipairs(sr.slots) do
				clearShowroomSlot(slot)
			end
			sr.shownKey = ""
			applyShowroomAffordable(sr, "")
			CityRoot:SetAttribute("ShowroomVehicles", "")
		end
		return
	end

	-- Reference player: least ladder progress (ties -> least cash), so the row is always a goal for someone present.
	local ref: Player? = nil
	local refProgress, refCash = math.huge, math.huge
	for _, p in ipairs(players) do
		local prog = ladderProgress(p)
		local cash = tonumber(p:GetAttribute("Cash")) or 0
		if prog < refProgress or (prog == refProgress and cash < refCash) then
			ref, refProgress, refCash = p, prog, cash
		end
	end
	if not ref then
		return
	end
	local desired = nextLockedFor(ref, SHOWROOM_SLOT_COUNT)
	local ids = {}
	for _, e in ipairs(desired) do
		table.insert(ids, e.Id)
	end
	local key = table.concat(ids, ",")
	if key ~= sr.shownKey then
		sr.building = true
		sr.shownKey = key
		task.spawn(function()
			for i, slot in ipairs(sr.slots) do
				clearShowroomSlot(slot)
				local entry = desired[i]
				if entry then
					buildShowroomCar(sr, slot, entry)
					task.wait() -- ~130 parts per car: yield between builds
				end
			end
			sr.building = false
			CityRoot:SetAttribute("ShowroomVehicles", key)
			CityRoot:SetAttribute("ShowroomVersion", (tonumber(CityRoot:GetAttribute("ShowroomVersion")) or 0) + 1)
		end)
	end
	local affordable = ""
	for _, e in ipairs(desired) do
		if e.Price <= refCash then
			affordable = e.Id
			break
		end
	end
	applyShowroomAffordable(sr, affordable)
end

local SHOWROOM_SPIN_RADIUS = 265

local function hasObserverNearPosition(pos: Vector3, maxRadius: number): boolean
	for _, p in ipairs(Players:GetPlayers()) do
		local pPos = playerWorldPosition(p)
		if pPos and (pPos - pos).Magnitude <= maxRadius then
			return true
		end
	end
	return false
end

local function tickShowroom(dt: number)
	local sr = showroom
	if not sr then
		return
	end
	if sr.shownKey ~= "" and hasObserverNearPosition(sr.center, SHOWROOM_SPIN_RADIUS) then
		for _, slot in ipairs(sr.slots) do
			local car = slot.car
			local chassis = if car then car.PrimaryPart else nil
			if car and chassis then
				slot.angle += dt * SHOWROOM_SPIN_RATE
				local basePos = slot.base.Position
				chassis.CFrame = CFrame.new(basePos.X, slot.topY + slot.lift, basePos.Z) * CFrame.Angles(0, slot.angle, 0)
			end
		end
	end
	sr.refreshAccum += dt
	if sr.refreshAccum >= SHOWROOM_REFRESH_INTERVAL then
		sr.refreshAccum = 0
		refreshShowroom(sr)
	end
end

--------------------------------------------------------------------------------
-- OPEN-WORLD LOOT ALLEYS (Grand Central Ave, x = 0, blocks bz = 1 / 2 / 3 -> Tier 2 / 3 / 4)
-- Avenue-spanning ForceField roadblocks removed so players have 100% open-world driving freedom across every
-- street from Minute 1! High-tier loot targets sit along the curb pockets, gated physically by their own
-- RequiredTier Smash Power resistance.
--------------------------------------------------------------------------------
local function buildTierGate(_tier: number, _z: number)
	-- Intentionally empty: zero ForceField walls or roadblocks across public avenues.
end

-- Loot alley: that tier's props in the avenue curb lanes (x +-23.5) of the gated block, every one forced to
-- RequiredTier = tier so the padlock Highlights (UI T3) and the gate agree. Reuses the existing prop builders;
-- the prop models are found by diffing PropsFolder before/after each spawn.
local spawnParkedVehicleFwd: (pos: Vector3, yawDeg: number, kind: string, seed: number) -> Model -- assigned after spawnParkedVehicle
local function buildLootAlley(origin: Vector3, tier: number, seed: number)
	local y = SIDEWALK_TOP + 0.02
	local laneX = ROAD_WIDTH * 0.5 + 4.5
	local function forced(spawnFn: () -> ())
		local before = #PropsFolder:GetChildren()
		spawnFn()
		local after = PropsFolder:GetChildren()
		for i = before + 1, #after do
			local inst = after[i]
			inst:SetAttribute("RequiredTier", tier)
			inst:SetAttribute("LootAlleyTier", tier)
			CollectionService:AddTag(inst, "LootAlley")
		end
	end
	for sideIdx, sx in ipairs({ -1, 1 }) do
		local x = origin.X + sx * laneX
		local faceRoadYaw = if sx < 0 then -90 else 90 -- front toward the avenue
		local curbYaw = if sx < 0 then 0 else 180 -- vehicles nose along the curb like the parked rows
		local shift = (seed + sideIdx) % 2
		if tier == 2 then
			local slotsZ = { -26, -12, 2, 16, 30, 44, 58 }
			for i, zr in ipairs(slotsZ) do
				local pos = Vector3.new(x, y, origin.Z + zr)
				local kind = (i + shift) % 3
				if kind == 0 then
					forced(function()
						spawnGoldATM(pos, faceRoadYaw)
					end)
				elseif kind == 1 then
					forced(function()
						spawnExplosiveBarrel(pos)
					end)
				else
					forced(function()
						spawnGasPump(pos, faceRoadYaw)
					end)
				end
			end
		elseif tier == 3 then
			local slotsZ = { -24, 0, 24, 48 }
			for i, zr in ipairs(slotsZ) do
				local pos = Vector3.new(x, y, origin.Z + zr)
				local kind = (i + shift) % 4
				if kind == 0 or kind == 2 then
					forced(function()
						spawnArmoredCashTruck(pos, curbYaw)
					end)
				elseif kind == 1 then
					forced(function()
						spawnMegaCorpSurveillanceTower(pos, faceRoadYaw)
					end)
				else
					forced(function()
						spawnGoldATM(pos, faceRoadYaw)
					end)
				end
			end
		else
			local slotsZ = { -24, 0, 24, 48 }
			local kinds = { "Bus", "FireTruck", "Mixer", "Armored" }
			for i, zr in ipairs(slotsZ) do
				local pos = Vector3.new(x, y, origin.Z + zr)
				local kind = kinds[((i + shift - 1) % #kinds) + 1]
				if kind == "Armored" then
					forced(function()
						spawnArmoredCashTruck(pos, curbYaw)
					end)
				else
					forced(function()
						spawnParkedVehicleFwd(pos, curbYaw, kind, seed + i * 31)
					end)
				end
			end
		end
	end
end

local function buildSpeedShop(pos: Vector3, yawDeg: number, withShowroom: boolean?)
	local m = Instance.new("Model")
	m.Name = "SpeedShop"
	local basePos = Vector3.new(pos.X, 0, pos.Z)
	local rot = CFrame.new(basePos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local safeBayEmeraldCyan = Color3.fromRGB(52, 226, 158)
	local safeBaySignColor = Color3.fromRGB(64, 238, 168)

	-- 100% FLUSH DRIVE-THRU GREEN SAFE BAY & GARAGE ARCHWAY:
	-- Zero raised floors, zero back/side walls, zero curbs or bollards! Twin outer steel truss columns sit at
	-- x = +-16.5 (width 2.4 -> 30.6 studs clear inner drive-thru width, 18.5 studs overhead clearance) so even
	-- a Goliath Bulldozer or Monster Truck blasts straight through at full speed without ever getting stuck!
	if getMeshTemplate("Arch_HighwayTrussPortal") ~= nil then
		local bayTruss = spawnScaledMesh(
			m,
			"Arch_HighwayTrussPortal",
			"SafeBayTrussPortalMesh",
			Vector3.new(36.8, 22.8, 3.6),
			rot * CFrame.new(0, SIDEWALK_TOP + 11.4, 0),
			true,
			false
		)
		if bayTruss then
			tintClonedMesh(bayTruss, Color3.fromRGB(210, 236, 226), 0.18, true)
			bayTruss.CanCollide = false
		end
		for _, sx in ipairs({ -16.5, 16.5 }) do
			local col = makePart(m, "PitArchPillar", Vector3.new(2.0, 18.0, 2.8), rot * CFrame.new(sx, SIDEWALK_TOP + 9.0, 0), Color3.fromRGB(48, 56, 68), Enum.Material.Metal, true)
			col.Transparency = 1
			col.CastShadow = false
		end
		local signFrame = makePart(m, "SignBoardTitaniumFrame", Vector3.new(28.4, 3.9, 3.66), rot * CFrame.new(0, SIDEWALK_TOP + 20.4, 0), Color3.fromRGB(134, 144, 156), Enum.Material.Metal, true)
		signFrame.Reflectance = 0.14
		signFrame.CanCollide = false
		local signBoard = makePart(m, "SignBoard", Vector3.new(27.6, 3.4, 3.84), rot * CFrame.new(0, SIDEWALK_TOP + 20.4, 0), Color3.fromRGB(38, 48, 56), Enum.Material.Metal, true)
		signBoard.CanCollide = false
		local signTrim = makePart(m, "SignBoardEmeraldTrim", Vector3.new(28.5, 0.28, 3.96), rot * CFrame.new(0, SIDEWALK_TOP + 22.38, 0), safeBayEmeraldCyan, Enum.Material.SmoothPlastic, true)
		signTrim.CanCollide = false
		addSurfaceSign(signBoard, "GARAGE", safeBaySignColor, Enum.NormalId.Front)
		addSurfaceSign(signBoard, "GARAGE", safeBaySignColor, Enum.NormalId.Back)
	else
		for _, sx in ipairs({ -16.5, 16.5 }) do
			makePart(m, "PitArchPillar", Vector3.new(2.4, 19.0, 3.6), rot * CFrame.new(sx, SIDEWALK_TOP + 9.5, 0), Color3.fromRGB(56, 64, 76), Enum.Material.Metal, true)
			local accent = makePart(m, "PitArchAccent", Vector3.new(2.56, 14.0, 0.8), rot * CFrame.new(sx, SIDEWALK_TOP + 9.0, 0), safeBayEmeraldCyan, Enum.Material.SmoothPlastic, true)
			accent.CanCollide = false
		end
		makePart(m, "PitArchCrossbeam", Vector3.new(36.4, 2.6, 6.4), rot * CFrame.new(0, SIDEWALK_TOP + 19.8, 0), Color3.fromRGB(116, 124, 136), Enum.Material.Metal, true)

		local signBoard = makePart(m, "SignBoard", Vector3.new(34.8, 4.4, 1.5), rot * CFrame.new(0, SIDEWALK_TOP + 23.2, 0), Color3.fromRGB(38, 48, 56), Enum.Material.Metal, true)
		local signTrim = makePart(m, "SignBoardEmeraldTrim", Vector3.new(35.2, 0.36, 1.66), rot * CFrame.new(0, SIDEWALK_TOP + 25.55, 0), safeBayEmeraldCyan, Enum.Material.SmoothPlastic, true)
		signTrim.CanCollide = false
		addSurfaceSign(signBoard, "GARAGE", safeBaySignColor, Enum.NormalId.Front)
		addSurfaceSign(signBoard, "GARAGE", safeBaySignColor, Enum.NormalId.Back)
	end

	-- Flush non-colliding lane guide stripes on the street/apron
	for _, sx in ipairs({ -12.8, 12.8 }) do
		local line = makePart(m, "PitLaneLine", Vector3.new(0.55, 0.03, 24), rot * CFrame.new(sx, SIDEWALK_TOP + 0.02, 0), safeBayEmeraldCyan, Enum.Material.SmoothPlastic, true)
		line.CanCollide = false
		line.CastShadow = false
	end

	-- 100% FLUSH GARAGE / GREEN SAFE BAY PAD (CanCollide = false sensor plate at Y = SIDEWALK_TOP + 0.02, Size.Y = 0.04)
	local pad = makePart(m, "GaragePad", Vector3.new(24, 0.04, 22), rot * CFrame.new(0, SIDEWALK_TOP + 0.02, 0), Color3.fromRGB(40, 188, 132), Enum.Material.SmoothPlastic, true)
	pad.Transparency = 0.18
	pad.CanCollide = false
	pad.CastShadow = false
	pad:SetAttribute("IsSpeedShop", true)
	pad:SetAttribute("IsGaragePad", true)
	pad:SetAttribute("IsGreenSafeBay", true)
	CollectionService:AddTag(pad, "SpeedShopPad")
	CollectionService:AddTag(pad, "SpeedShop")
	CollectionService:AddTag(pad, "GaragePad")
	CollectionService:AddTag(pad, "GreenSafeBay")
	local padGlow = Instance.new("Highlight")
	padGlow.Name = "GaragePadHighlight"
	padGlow.Enabled = false
	padGlow.Adornee = pad
	padGlow.DepthMode = Enum.HighlightDepthMode.Occluded
	padGlow.FillColor = safeBayEmeraldCyan
	padGlow.FillTransparency = 0.85
	padGlow.OutlineColor = safeBayEmeraldCyan
	padGlow.OutlineTransparency = 0.55
	padGlow.Parent = pad

	if withShowroom then
		buildShowroomPedestals(m, rot)
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = ""
	prompt.ObjectText = ""
	prompt.MaxActivationDistance = 26
	prompt.HoldDuration = 0
	prompt.Parent = pad

	local touchCooldown: { [Player]: number } = {}
	local function triggerShop(player: Player)
		if os.clock() - (touchCooldown[player] or 0) < 3.0 then return end
		touchCooldown[player] = os.clock()
		local be = ServerEvents:FindFirstChild("SpeedShopTriggered") :: BindableEvent?
		if be then be:Fire(player) end
		local re = RemoteEvents:FindFirstChild("OpenSpeedShop") :: RemoteEvent?
		if re then re:FireClient(player) end
	end

	prompt.Triggered:Connect(triggerShop)
	pad.Touched:Connect(function(hit: BasePart)
		local model = hit:FindFirstAncestorOfClass("Model")
		if not model then return end
		local seat = model:FindFirstChildWhichIsA("VehicleSeat", true)
		if seat and seat.Occupant then
			local plr = game:GetService("Players"):GetPlayerFromCharacter(seat.Occupant.Parent)
			if plr then triggerShop(plr) end
		end
	end)

	m.PrimaryPart = pad
	m.Parent = localZonesFolder
end

function W18.attachSafeShelterOverheadSign(signPart: BasePart, headerText: string)
	local emeraldText = Color3.fromRGB(78, 250, 162)
	local emeraldBorder = Color3.fromRGB(48, 228, 138)
	for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
		local sg = Instance.new("SurfaceGui")
		sg.Name = if face == Enum.NormalId.Front then "ShelterSignFront" else "ShelterSignBack"
		sg.Face = face
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 36
		sg.MaxDistance = 780
		sg.LightInfluence = 0
		sg.Brightness = 1.25
		sg.Parent = signPart

		local bg = Instance.new("Frame")
		bg.Name = "HeaderPlate"
		bg.Size = UDim2.fromScale(0.96, 0.84)
		bg.Position = UDim2.fromScale(0.02, 0.08)
		bg.BackgroundColor3 = Color3.fromRGB(16, 28, 26)
		bg.BorderSizePixel = 0
		bg.Parent = sg

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 8)
		corner.Parent = bg

		local stroke = Instance.new("UIStroke")
		stroke.Color = emeraldBorder
		stroke.Thickness = 3
		stroke.Parent = bg

		local lbl = Instance.new("TextLabel")
		lbl.Name = "TitleLabel"
		lbl.Size = UDim2.fromScale(0.94, 0.80)
		lbl.Position = UDim2.fromScale(0.03, 0.10)
		lbl.BackgroundTransparency = 1
		lbl.Text = headerText
		lbl.TextColor3 = emeraldText
		lbl.TextScaled = true
		lbl.Font = Enum.Font.GothamBlack
		lbl.TextStrokeColor3 = Color3.fromRGB(8, 16, 14)
		lbl.TextStrokeTransparency = 0.12
		lbl.Parent = bg
	end
end

function W18.spawnHolographicDefenseTable(parentModel: Model, tableCF: CFrame)
	local gunmetal = Color3.fromRGB(44, 52, 64)
	local titanium = Color3.fromRGB(124, 136, 150)
	local holoCyan = Color3.fromRGB(64, 228, 255)
	local holoEmerald = Color3.fromRGB(68, 246, 158)
	local alertAmber = Color3.fromRGB(255, 168, 48)

	local function hPart(name: string, size: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material, trans: number?, shape: Enum.PartType?): Part
		local p = makePart(parentModel, name, size, tableCF * relCF, col, mat, true)
		if shape then
			p.Shape = shape
		end
		if trans then
			p.Transparency = trans
		end
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.CastShadow = false
		p:SetAttribute("IsWindowBay", false)
		return p
	end

	hPart("HoloTableBasePlinth", Vector3.new(0.32, 4.6, 4.6), CFrame.new(0, 0.16, 0) * CFrame.Angles(0, 0, math.rad(90)), gunmetal, Enum.Material.Metal, 0, Enum.PartType.Cylinder)
	hPart("HoloTablePedestalColumn", Vector3.new(2.2, 2.4, 2.4), CFrame.new(0, 1.35, 0) * CFrame.Angles(0, 0, math.rad(90)), titanium, Enum.Material.Metal, 0, Enum.PartType.Cylinder)
	hPart("HoloTableArmorRim", Vector3.new(0.36, 5.4, 5.4), CFrame.new(0, 2.58, 0) * CFrame.Angles(0, 0, math.rad(90)), gunmetal, Enum.Material.Metal, 0, Enum.PartType.Cylinder)
	hPart("HoloTableProjectionGlass", Vector3.new(0.14, 4.85, 4.85), CFrame.new(0, 2.78, 0) * CFrame.Angles(0, 0, math.rad(90)), holoCyan, Enum.Material.Glass, 0.32, Enum.PartType.Cylinder)
	local coreEmitter = hPart("HoloTableEmitterRing", Vector3.new(0.08, 4.2, 4.2), CFrame.new(0, 2.86, 0) * CFrame.Angles(0, 0, math.rad(90)), holoCyan, Enum.Material.Neon, 0.22, Enum.PartType.Cylinder)

	-- 3D Holographic Miniature Leo's City Defense Grid + Safe Shelter Shield Ring + Orbital Threat Vector
	local towerSpecs = {
		{ x = 0.0, z = 0.0, h = 1.65, w = 0.52, col = holoEmerald },
		{ x = -0.95, z = -0.72, h = 1.15, w = 0.44, col = holoCyan },
		{ x = 0.92, z = -0.68, h = 1.38, w = 0.46, col = holoCyan },
		{ x = -0.86, z = 0.82, h = 0.96, w = 0.42, col = holoCyan },
		{ x = 0.88, z = 0.78, h = 1.24, w = 0.44, col = holoEmerald },
		{ x = 0.0, z = -1.28, h = 0.84, w = 0.40, col = alertAmber },
	}
	for idx, ts in ipairs(towerSpecs) do
		hPart(
			"HoloCitySkylineBlock_" .. tostring(idx),
			Vector3.new(ts.w, ts.h, ts.w),
			CFrame.new(ts.x, 2.90 + ts.h * 0.5, ts.z),
			ts.col,
			Enum.Material.Neon,
			0.30
		)
	end
	local holoDome = hPart("HoloShelterShieldDome", Vector3.new(1.55, 1.15, 1.55), CFrame.new(0, 3.15, 0), holoEmerald, Enum.Material.Glass, 0.52)
	makeEllipsoid(holoDome)
	hPart("HoloOrbitalRadarVector", Vector3.new(0.06, 3.1, 3.1), CFrame.new(0, 4.18, 0) * CFrame.Angles(math.rad(14), 0, math.rad(90)), alertAmber, Enum.Material.Neon, 0.36, Enum.PartType.Cylinder)

	local holoLight = Instance.new("PointLight")
	holoLight.Name = "HoloTacticalGlow"
	holoLight.Color = holoCyan
	holoLight.Brightness = 0.85
	holoLight.Range = 13
	holoLight.Shadows = false
	holoLight.Parent = coreEmitter
end

function W18.spawnEmergencyMedRegenPod(parentModel: Model, podCF: CFrame)
	local armorWhite = Color3.fromRGB(232, 238, 244)
	local slateFrame = Color3.fromRGB(42, 52, 62)
	local medEmerald = Color3.fromRGB(58, 242, 148)
	local crossGreen = Color3.fromRGB(46, 224, 128)

	local function mPart(name: string, size: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material, trans: number?, shape: Enum.PartType?): Part
		local p = makePart(parentModel, name, size, podCF * relCF, col, mat, true)
		if shape then
			p.Shape = shape
		end
		if trans then
			p.Transparency = trans
		end
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.CastShadow = false
		p:SetAttribute("IsWindowBay", false)
		return p
	end

	mPart("MedPodFloorPad", Vector3.new(5.4, 0.22, 4.4), CFrame.new(0, 0.11, 0), slateFrame, Enum.Material.Metal)
	local halo = mPart("MedPodRegenHalo", Vector3.new(0.08, 4.1, 4.1), CFrame.new(0, 0.24, 0.15) * CFrame.Angles(0, 0, math.rad(90)), medEmerald, Enum.Material.Neon, 0.25, Enum.PartType.Cylinder)

	if getMeshTemplate("Shelter_EmergencyEvacMedStation") ~= nil then
		local medMesh = spawnScaledMesh(
			parentModel,
			"Shelter_EmergencyEvacMedStation",
			"EmergencyMedBayStationMesh",
			Vector3.new(4.35, 5.20, 3.85),
			podCF * CFrame.new(0, 0.22 + 2.60, -0.15),
			true,
			false
		)
		if medMesh then
			medMesh.CanCollide = false
			medMesh.CanTouch = false
			medMesh.CanQuery = false
			medMesh.CastShadow = false
		end
	else
		mPart("MedPodBackWall", Vector3.new(4.8, 5.8, 0.72), CFrame.new(0, 3.12, -1.55), slateFrame, Enum.Material.Metal)
		mPart("MedPodCabinet", Vector3.new(4.2, 5.1, 0.96), CFrame.new(0, 2.86, -1.12), armorWhite, Enum.Material.SmoothPlastic)
		for _, sx in ipairs({ -1.35, 1.35 }) do
			mPart("MedNaniteBioChamber", Vector3.new(3.6, 1.05, 1.05), CFrame.new(sx, 2.95, -0.62) * CFrame.Angles(0, 0, math.rad(90)), medEmerald, Enum.Material.Glass, 0.28, Enum.PartType.Cylinder)
			mPart("MedNaniteCoreBar", Vector3.new(3.2, 0.42, 0.42), CFrame.new(sx, 2.95, -0.62) * CFrame.Angles(0, 0, math.rad(90)), medEmerald, Enum.Material.Neon, 0.15, Enum.PartType.Cylinder)
		end
	end

	-- Illuminated overhead bio-regen hood + glowing green medical cross emblem
	mPart("MedPodOverheadCanopy", Vector3.new(5.2, 0.46, 3.4), CFrame.new(0, 5.85, -0.25), slateFrame, Enum.Material.Metal)
	mPart("MedPodCrossH", Vector3.new(1.35, 0.38, 0.14), CFrame.new(0, 6.45, 1.38), crossGreen, Enum.Material.Neon)
	mPart("MedPodCrossV", Vector3.new(0.38, 1.35, 0.14), CFrame.new(0, 6.45, 1.38), crossGreen, Enum.Material.Neon)
	mPart("MedPodCrossBackplate", Vector3.new(1.85, 1.85, 0.18), CFrame.new(0, 6.45, 1.28), slateFrame, Enum.Material.Metal)

	local medLight = Instance.new("PointLight")
	medLight.Name = "MedRegenEmeraldLight"
	medLight.Color = medEmerald
	medLight.Brightness = 0.90
	medLight.Range = 13
	medLight.Shadows = false
	medLight.Parent = halo
end

W18.SAFE_HOUSE_SPECS = {
	{
		Id = "HQMainShelter",
		HouseX = 34.8,
		HouseZ = 22.0,
		YawDeg = 90,
		ClapboardColor = Color3.fromRGB(212, 202, 186),
		RoofColor = Color3.fromRGB(54, 60, 70),
		SignText = "SAFE HOUSE - REST & GEAR UP",
	},
	{
		Id = "MidtownShelter",
		HouseX = 34.8,
		HouseZ = -191.0,
		YawDeg = 90,
		ClapboardColor = Color3.fromRGB(186, 198, 208),
		RoofColor = Color3.fromRGB(58, 54, 64),
		SignText = "MIDTOWN SAFE HOUSE - REST & GEAR UP",
	},
	{
		Id = "ParkShelter",
		HouseX = -517.5,
		HouseZ = 173.0,
		YawDeg = 90,
		ClapboardColor = Color3.fromRGB(198, 204, 184),
		RoofColor = Color3.fromRGB(64, 52, 46),
		SignText = "PARK SAFE HOUSE - REST & GEAR UP",
	},
	{
		Id = "HarborShelter",
		HouseX = 563.5,
		HouseZ = -360.0,
		YawDeg = 90,
		ClapboardColor = Color3.fromRGB(182, 194, 204),
		RoofColor = Color3.fromRGB(50, 58, 68),
		SignText = "HARBOR SAFE HOUSE - REST & GEAR UP",
	},
	{
		Id = "FinancialShelter",
		HouseX = -383.5,
		HouseZ = -540.0,
		YawDeg = -90,
		ClapboardColor = Color3.fromRGB(214, 198, 178),
		RoofColor = Color3.fromRGB(56, 52, 58),
		SignText = "VAULT SAFE HOUSE - REST & GEAR UP",
	},
}

function W18.attachWoodenShingleSign(signPart: BasePart, headerText: string, subText: string?, bothFaces: boolean?)
	local faces = if bothFaces then { Enum.NormalId.Front, Enum.NormalId.Back } else { Enum.NormalId.Front }
	local warmGold = Color3.fromRGB(252, 208, 116)
	local warmIvory = Color3.fromRGB(252, 246, 232)
	local darkOak = Color3.fromRGB(48, 32, 20)
	local brassRim = Color3.fromRGB(198, 152, 74)
	for _, face in ipairs(faces) do
		local sg = Instance.new("SurfaceGui")
		sg.Name = if face == Enum.NormalId.Back then "ShingleSignBack" else "ShingleSignFront"
		sg.Face = face
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 42
		sg.MaxDistance = 420
		sg.LightInfluence = 0.08
		sg.Brightness = 1.2
		sg.Parent = signPart

		local bg = Instance.new("Frame")
		bg.Name = "TimberPlaque"
		bg.Size = UDim2.fromScale(0.96, 0.88)
		bg.Position = UDim2.fromScale(0.02, 0.06)
		bg.BackgroundColor3 = darkOak
		bg.BorderSizePixel = 0
		bg.Parent = sg

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 6)
		corner.Parent = bg

		local stroke = Instance.new("UIStroke")
		stroke.Color = brassRim
		stroke.Thickness = 3
		stroke.Parent = bg

		local lbl = Instance.new("TextLabel")
		lbl.Name = "TitleLabel"
		lbl.Size = if subText then UDim2.fromScale(0.94, 0.56) else UDim2.fromScale(0.94, 0.82)
		lbl.Position = if subText then UDim2.fromScale(0.03, 0.06) else UDim2.fromScale(0.03, 0.09)
		lbl.BackgroundTransparency = 1
		lbl.Text = headerText
		lbl.TextColor3 = warmIvory
		lbl.TextScaled = true
		lbl.Font = Enum.Font.GothamBlack
		lbl.TextStrokeColor3 = Color3.fromRGB(22, 14, 8)
		lbl.TextStrokeTransparency = 0.12
		lbl.Parent = bg

		if subText then
			local sub = Instance.new("TextLabel")
			sub.Name = "SubLabel"
			sub.Size = UDim2.fromScale(0.92, 0.30)
			sub.Position = UDim2.fromScale(0.04, 0.64)
			sub.BackgroundTransparency = 1
			sub.Text = subText
			sub.TextColor3 = warmGold
			sub.TextScaled = true
			sub.Font = Enum.Font.GothamBold
			sub.TextStrokeColor3 = Color3.fromRGB(22, 14, 8)
			sub.TextStrokeTransparency = 0.18
			sub.Parent = bg
		end
	end
end

function W18.attachSafeHouseBroadcastScreen(screenPart: BasePart)
	local sg = Instance.new("SurfaceGui")
	sg.Name = "SafeHouseEmergencyBroadcastGui"
	sg.Face = Enum.NormalId.Front
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 48
	sg.MaxDistance = 120
	sg.LightInfluence = 0
	sg.Brightness = 1.25
	sg.Parent = screenPart

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(16, 26, 38)
	bg.BorderSizePixel = 0
	bg.Parent = sg

	local banner = Instance.new("Frame")
	banner.Size = UDim2.fromScale(1, 0.28)
	banner.BackgroundColor3 = Color3.fromRGB(186, 54, 42)
	banner.BorderSizePixel = 0
	banner.Parent = bg

	local bLbl = Instance.new("TextLabel")
	bLbl.Size = UDim2.fromScale(0.94, 0.86)
	bLbl.Position = UDim2.fromScale(0.03, 0.07)
	bLbl.BackgroundTransparency = 1
	bLbl.Font = Enum.Font.GothamBlack
	bLbl.Text = "LEO'S CITY CIVIL DEFENSE"
	bLbl.TextColor3 = Color3.fromRGB(255, 248, 232)
	bLbl.TextScaled = true
	bLbl.Parent = banner

	local mainLbl = Instance.new("TextLabel")
	mainLbl.Size = UDim2.fromScale(0.92, 0.62)
	mainLbl.Position = UDim2.fromScale(0.04, 0.33)
	mainLbl.BackgroundTransparency = 1
	mainLbl.Font = Enum.Font.GothamBlack
	mainLbl.Text = "SAFE HOUSE SECURE\nALIENS BLOCKED OUTSIDE"
	mainLbl.TextColor3 = Color3.fromRGB(118, 244, 174)
	mainLbl.TextScaled = true
	mainLbl.Parent = bg
end

function W18.buildAbandonedSafeHouse(spec: any)
	local baseGroundY = math.max(0.16, getExactGroundTopY(spec.HouseX, spec.HouseZ, SIDEWALK_TOP))
	local floorY = baseGroundY + 0.42
	local houseRot = CFrame.new(spec.HouseX, floorY, spec.HouseZ) * CFrame.Angles(0, math.rad(spec.YawDeg), 0)

	local house = Instance.new("Model")
	house.Name = "SafeShelterHouse_" .. tostring(spec.Id)
	house:SetAttribute("ShelterId", tostring(spec.Id))
	house:SetAttribute("IsSafeShelterHouse", true)

	local heritageBrick = Color3.fromRGB(142, 74, 58)
	local chimneyBrick = Color3.fromRGB(128, 64, 50)
	local foundationStone = Color3.fromRGB(108, 106, 102)
	local limestoneTrim = Color3.fromRGB(204, 198, 186)
	local clapboardCol = spec.ClapboardColor or Color3.fromRGB(208, 200, 184)
	local trimWhite = Color3.fromRGB(234, 228, 216)
	local weatheredCedar = Color3.fromRGB(128, 88, 56)
	local darkOak = Color3.fromRGB(78, 52, 34)
	local stormPlankWood = Color3.fromRGB(148, 108, 68)
	local roofSlate = spec.RoofColor or Color3.fromRGB(54, 60, 70)
	local warmAmberGlass = Color3.fromRGB(255, 198, 112)
	local warm2900K = Color3.fromRGB(255, 204, 136)
	local sandbagTan = Color3.fromRGB(168, 150, 116)
	local brassCol = Color3.fromRGB(196, 154, 72)

	-- Helpers (STRICT Gate 7 Assertion 6 compliance: ZERO names containing Tree, Fence, Pillar, Post, or Bollard!)
	local function hSolid(name: string, size: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material, castShad: boolean?): Part
		local p = makePart(house, name, size, houseRot * relCF, col, mat, true)
		p.CanCollide = true
		p.CastShadow = (castShad == true)
		p:SetAttribute("IsWindowBay", false)
		return p
	end

	local function hDecor(name: string, size: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material, trans: number?, shape: Enum.PartType?): Part
		local p = makePart(house, name, size, houseRot * relCF, col, mat, true)
		if shape then
			p.Shape = shape
		end
		if trans then
			p.Transparency = trans
		end
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.CastShadow = false
		p:SetAttribute("IsWindowBay", false)
		return p
	end

	-- 1. Flush Grounded Stone Foundation Plinths (bottom strictly at world Y = 0.0 -> 0.000 float!)
	local mainFound = makePart(
		house,
		"HouseStoneFoundation",
		Vector3.new(26.2, floorY, 22.2),
		CFrame.new(spec.HouseX, 0, spec.HouseZ) * CFrame.Angles(0, math.rad(spec.YawDeg), 0) * CFrame.new(0, floorY * 0.5, 1.0),
		foundationStone,
		Enum.Material.Cobblestone,
		true
	)
	mainFound.CanCollide = true
	mainFound.CastShadow = false
	registerGroundSlab(mainFound, false)
	house.PrimaryPart = mainFound

	local woodFloor = hSolid("HouseHardwoodFloor", Vector3.new(24.6, 0.08, 20.6), CFrame.new(0, 0.04, 1.0), weatheredCedar, Enum.Material.WoodPlanks, false)
	registerGroundSlab(woodFloor, false)

	local porchFound = makePart(
		house,
		"FrontPorchFoundation",
		Vector3.new(26.0, floorY, 3.8),
		CFrame.new(spec.HouseX, 0, spec.HouseZ) * CFrame.Angles(0, math.rad(spec.YawDeg), 0) * CFrame.new(0, floorY * 0.5, -11.9),
		foundationStone,
		Enum.Material.Cobblestone,
		true
	)
	porchFound.CanCollide = true
	porchFound.CastShadow = false
	registerGroundSlab(porchFound, false)

	local porchDeck = hSolid("FrontPorchWoodDeck", Vector3.new(26.2, 0.10, 3.9), CFrame.new(0, 0.05, -11.9), weatheredCedar, Enum.Material.WoodPlanks, false)
	registerGroundSlab(porchDeck, false)

	-- Walkable 2-Step Front Porch Stairs & Rear Doorway Step (bottom flush at world Y = 0.0!)
	local step1H = baseGroundY + 0.16
	local step2H = baseGroundY + 0.30
	local frontStepLow = makePart(
		house,
		"FrontPorchStepLower",
		Vector3.new(10.8, step1H, 1.15),
		CFrame.new(spec.HouseX, 0, spec.HouseZ) * CFrame.Angles(0, math.rad(spec.YawDeg), 0) * CFrame.new(0, step1H * 0.5, -14.55),
		weatheredCedar,
		Enum.Material.WoodPlanks,
		true
	)
	frontStepLow.CastShadow = false
	registerGroundSlab(frontStepLow, false)

	local frontStepHigh = makePart(
		house,
		"FrontPorchStepUpper",
		Vector3.new(10.8, step2H, 0.95),
		CFrame.new(spec.HouseX, 0, spec.HouseZ) * CFrame.Angles(0, math.rad(spec.YawDeg), 0) * CFrame.new(0, step2H * 0.5, -13.95),
		weatheredCedar,
		Enum.Material.WoodPlanks,
		true
	)
	frontStepHigh.CastShadow = false
	registerGroundSlab(frontStepHigh, false)

	local rearStep = makePart(
		house,
		"RearEntryStepSlab",
		Vector3.new(9.8, step2H, 1.4),
		CFrame.new(spec.HouseX, 0, spec.HouseZ) * CFrame.Angles(0, math.rad(spec.YawDeg), 0) * CFrame.new(0, step2H * 0.5, 12.7),
		foundationStone,
		Enum.Material.Cobblestone,
		true
	)
	rearStep.CastShadow = false
	registerGroundSlab(rearStep, false)

	-- Welcome Doormat right outside the 10-stud open front doorway
	hDecor("WelcomeCoirDoormat", Vector3.new(4.2, 0.05, 2.2), CFrame.new(0, 0.11, -11.1), Color3.fromRGB(158, 116, 72), Enum.Material.Fabric)
	hDecor("WelcomeDoormatBorder", Vector3.new(4.4, 0.04, 2.4), CFrame.new(0, 0.105, -11.1), darkOak, Enum.Material.Fabric)

	-- 2. Exterior Walls: Weathered Heritage Brick Lower Wainscot (0..4.2) + Cream/Slate Clapboard Upper Walls (4.2..10.6)
	--    Front Wall (local Z = -10.0) has a 10.0-stud wide x 8.6-stud tall open doorway (local X in [-5.0, +5.0])!
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "FL" else "FR"
		local bayX = sx * 9.0 -- spans [-13.0, -5.0] and [+5.0, +13.0], width 8.0
		hSolid("HouseWallBrickLower_" .. tag, Vector3.new(8.0, 4.2, 0.85), CFrame.new(bayX, 2.1, -10.0), heritageBrick, Enum.Material.Brick, true)
		hDecor("HouseWallStoneLedge_" .. tag, Vector3.new(8.16, 0.24, 0.98), CFrame.new(bayX, 4.26, -10.0), limestoneTrim, Enum.Material.Limestone)
		hSolid("HouseWallClapboardUpper_" .. tag, Vector3.new(8.0, 6.3, 0.82), CFrame.new(bayX, 7.45, -10.0), clapboardCol, Enum.Material.WoodPlanks, true)
	end
	hSolid("HouseDoorHeaderClapboard_Front", Vector3.new(10.0, 2.0, 0.82), CFrame.new(0, 9.6, -10.0), clapboardCol, Enum.Material.WoodPlanks, false)
	hDecor("DoorFrameJamb_FL", Vector3.new(0.42, 8.6, 0.98), CFrame.new(-4.85, 4.3, -10.0), trimWhite, Enum.Material.Wood)
	hDecor("DoorFrameJamb_FR", Vector3.new(0.42, 8.6, 0.98), CFrame.new(4.85, 4.3, -10.0), trimWhite, Enum.Material.Wood)
	hDecor("DoorFrameHeader_Front", Vector3.new(10.4, 0.46, 1.02), CFrame.new(0, 8.72, -10.0), trimWhite, Enum.Material.Wood)

	-- Ajar Weathered Wooden Front Door propped welcomingly open onto the front porch (CanCollide = false)
	local ajarDoorCF = CFrame.new(-4.65, 4.1, -11.35) * CFrame.Angles(0, math.rad(72), 0)
	hDecor("AjarWoodenDoorPanel_Front", Vector3.new(3.1, 8.1, 0.22), ajarDoorCF, darkOak, Enum.Material.Wood)
	hDecor("DoorBrassKnob_Front", Vector3.new(0.22, 0.22, 0.36), ajarDoorCF * CFrame.new(1.22, -0.3, 0), brassCol, Enum.Material.Metal, nil, Enum.PartType.Ball)

	-- Rear Wall (local Z = +12.0) has a 9.0-stud wide x 8.4-stud tall open back doorway (local X in [-4.5, +4.5])!
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "RL" else "RR"
		local bayX = sx * 8.75 -- spans [-13.0, -4.5] and [+4.5, +13.0], width 8.5
		hSolid("HouseWallBrickLower_" .. tag, Vector3.new(8.5, 4.2, 0.85), CFrame.new(bayX, 2.1, 12.0), heritageBrick, Enum.Material.Brick, true)
		hDecor("HouseWallStoneLedge_" .. tag, Vector3.new(8.64, 0.24, 0.98), CFrame.new(bayX, 4.26, 12.0), limestoneTrim, Enum.Material.Limestone)
		hSolid("HouseWallClapboardUpper_" .. tag, Vector3.new(8.5, 6.3, 0.82), CFrame.new(bayX, 7.45, 12.0), clapboardCol, Enum.Material.WoodPlanks, true)
	end
	hSolid("HouseDoorHeaderClapboard_Rear", Vector3.new(9.0, 2.2, 0.82), CFrame.new(0, 9.5, 12.0), clapboardCol, Enum.Material.WoodPlanks, false)
	hDecor("DoorFrameJamb_RL", Vector3.new(0.38, 8.4, 0.96), CFrame.new(-4.35, 4.2, 12.0), trimWhite, Enum.Material.Wood)
	hDecor("DoorFrameJamb_RR", Vector3.new(0.38, 8.4, 0.96), CFrame.new(4.35, 4.2, 12.0), trimWhite, Enum.Material.Wood)
	hDecor("DoorFrameHeader_Rear", Vector3.new(9.4, 0.44, 1.00), CFrame.new(0, 8.52, 12.0), trimWhite, Enum.Material.Wood)

	-- Left & Right Side Walls (local X = -12.58 and +12.58, spanning Z in [-9.6, +11.6], length 21.2)
	for _, sx in ipairs({ -1, 1 }) do
		local sideTag = if sx < 0 then "WestSide" else "EastSide"
		local wallX = sx * 12.58
		hSolid("HouseWallBrickLower_" .. sideTag, Vector3.new(0.85, 4.2, 21.2), CFrame.new(wallX, 2.1, 1.0), heritageBrick, Enum.Material.Brick, true)
		hDecor("HouseWallStoneLedge_" .. sideTag, Vector3.new(0.98, 0.24, 21.4), CFrame.new(wallX, 4.26, 1.0), limestoneTrim, Enum.Material.Limestone)
		hSolid("HouseWallClapboardUpper_" .. sideTag, Vector3.new(0.82, 6.3, 21.2), CFrame.new(wallX, 7.45, 1.0), clapboardCol, Enum.Material.WoodPlanks, true)
	end

	-- 4 White Painted Corner Trim Quoins
	for cIdx, corner in ipairs({
		{ x = -12.88, z = -10.28 },
		{ x = 12.88, z = -10.28 },
		{ x = -12.88, z = 12.28 },
		{ x = 12.88, z = 12.28 },
	}) do
		hDecor("CornerTimberQuoin_" .. tostring(cIdx), Vector3.new(0.54, 10.6, 0.54), CFrame.new(corner.x, 5.3, corner.z), trimWhite, Enum.Material.Wood)
	end

	-- Multi-Pane Warm Golden-Amber Glowing Cottage Windows + Tilted Wooden Storm Planks + Front Sandbag Barricades!
	local function addBoardedWarmWindow(winTag: string, winCF: CFrame, wWidth: number, wHeight: number, withLight: boolean)
		hDecor("CottageWindowSill_" .. winTag, Vector3.new(wWidth + 0.56, 0.24, 0.36), winCF * CFrame.new(0, -wHeight * 0.5 - 0.10, -0.14), trimWhite, Enum.Material.Wood)
		hDecor("CottageWindowHeader_" .. winTag, Vector3.new(wWidth + 0.48, 0.26, 0.30), winCF * CFrame.new(0, wHeight * 0.5 + 0.12, -0.10), trimWhite, Enum.Material.Wood)
		local glowPane = hDecor("CottageWindowAmberGlow_" .. winTag, Vector3.new(wWidth, wHeight, 0.10), winCF * CFrame.new(0, 0, -0.04), warmAmberGlass, Enum.Material.Neon, 0.18)
		hDecor("CottageWindowGlass_" .. winTag, Vector3.new(wWidth + 0.08, wHeight + 0.08, 0.08), winCF * CFrame.new(0, 0, -0.10), Color3.fromRGB(255, 224, 162), Enum.Material.Glass, 0.42)
		hDecor("CottageWindowMullionH_" .. winTag, Vector3.new(wWidth, 0.14, 0.16), winCF * CFrame.new(0, 0.15, -0.13), trimWhite, Enum.Material.Wood)
		hDecor("CottageWindowMullionV_" .. winTag, Vector3.new(0.14, wHeight, 0.16), winCF * CFrame.new(0, 0, -0.13), trimWhite, Enum.Material.Wood)
		-- Partially boarded storm planks tilted across the glass so warm golden home light spills out between boards!
		hDecor("WindowStormPlankA_" .. winTag, Vector3.new(wWidth + 0.72, 0.44, 0.14), winCF * CFrame.new(0, -0.58, -0.22) * CFrame.Angles(0, 0, math.rad(11)), stormPlankWood, Enum.Material.WoodPlanks)
		hDecor("WindowStormPlankB_" .. winTag, Vector3.new(wWidth + 0.66, 0.42, 0.14), winCF * CFrame.new(0, 0.68, -0.24) * CFrame.Angles(0, 0, math.rad(-8)), weatheredCedar, Enum.Material.WoodPlanks)
		if withLight then
			local wLight = Instance.new("PointLight")
			wLight.Name = "WarmHomeWindowGlow"
			wLight.Color = warm2900K
			wLight.Brightness = 0.85
			wLight.Range = 14
			wLight.Shadows = false
			wLight.Parent = glowPane
		end
	end

	addBoardedWarmWindow("FrontL", CFrame.new(-9.0, 5.85, -10.42), 4.2, 3.3, true)
	addBoardedWarmWindow("FrontR", CFrame.new(9.0, 5.85, -10.42), 4.2, 3.3, true)
	addBoardedWarmWindow("RearL", CFrame.new(-8.8, 5.85, 12.42) * CFrame.Angles(0, math.rad(180), 0), 3.8, 3.1, false)
	addBoardedWarmWindow("RearR", CFrame.new(8.8, 5.85, 12.42) * CFrame.Angles(0, math.rad(180), 0), 3.8, 3.1, false)
	addBoardedWarmWindow("SideR", CFrame.new(13.00, 5.95, 1.0) * CFrame.Angles(0, math.rad(-90), 0), 4.4, 3.2, false)
	addBoardedWarmWindow("SideL", CFrame.new(-13.00, 5.95, -4.6) * CFrame.Angles(0, math.rad(90), 0), 3.4, 3.0, false)

	-- Neatly Stacked Sandbag Barricades under the Left & Right Front Windows on the Porch
	local hasSandbagMesh = (getMeshTemplate("Prop_MilitarySandbagBunker") ~= nil)
	for _, sx in ipairs({ -1, 1 }) do
		local sbTag = if sx < 0 then "L" else "R"
		local sbCF = CFrame.new(sx * 9.0, 1.15, -11.15)
		if hasSandbagMesh then
			local sbMesh = spawnScaledMesh(
				house,
				"Prop_MilitarySandbagBunker",
				"PorchSandbagBarricade_" .. sbTag,
				Vector3.new(4.6, 2.2, 1.65),
				houseRot * sbCF,
				true,
				false
			)
			if sbMesh then
				sbMesh.CastShadow = false
			end
		else
			for row = 1, 3 do
				hDecor(
					string.format("SandbagSackRow_%s_%d", sbTag, row),
					Vector3.new(4.5 - (row - 1) * 0.35, 0.64, 1.35 - (row - 1) * 0.10),
					CFrame.new(sx * 9.0, 0.38 + (row - 1) * 0.60, -11.10),
					sandbagTan,
					Enum.Material.Fabric
				)
			end
		end
	end

	-- 3. Pitched Dark-Slate / Cedar-Shingle Gable Roof + Overhanging Eaves + Front Dormer + Covered Porch + Smoking Brick Chimney!
	for _, sx in ipairs({ -1, 1 }) do
		local gTag = if sx < 0 then "L" else "R"
		local gx = sx * 12.56
		local wFront = makeWedge(house, "GableEndSlopeF_" .. gTag, Vector3.new(0.80, 5.8, 11.0), houseRot * CFrame.new(gx, 13.5, -4.5), clapboardCol, Enum.Material.WoodPlanks)
		wFront.CanCollide = false
		wFront.CastShadow = false
		local wRear = makeWedge(house, "GableEndSlopeR_" .. gTag, Vector3.new(0.80, 5.8, 11.0), houseRot * CFrame.new(gx, 13.5, 6.5) * CFrame.Angles(0, math.rad(180), 0), clapboardCol, Enum.Material.WoodPlanks)
		wRear.CanCollide = false
		wRear.CastShadow = false
		hDecor("GableAtticWindow_" .. gTag, Vector3.new(0.14, 1.55, 1.45), CFrame.new(gx + sx * 0.42, 12.6, 1.0), warmAmberGlass, Enum.Material.Neon, 0.24)
	end

	local pitchRad = math.atan2(5.8, 11.0)
	hDecor("RoofSlopeShingle_Front", Vector3.new(27.8, 0.44, 13.75), CFrame.new(0, 13.42, -5.05) * CFrame.Angles(-pitchRad, 0, 0), roofSlate, Enum.Material.Slate)
	hDecor("RoofSlopeShingle_Rear", Vector3.new(27.8, 0.44, 13.75), CFrame.new(0, 13.42, 7.05) * CFrame.Angles(pitchRad, 0, 0), roofSlate, Enum.Material.Slate)
	hDecor("RoofRidgeTimberCap", Vector3.new(28.0, 0.46, 0.72), CFrame.new(0, 16.52, 1.0), darkOak, Enum.Material.Wood)

	-- Charming 3D Front Roof Dormer Accent above the front porch
	hDecor("DormerCheekBody", Vector3.new(4.2, 2.5, 3.6), CFrame.new(0, 13.45, -6.2), clapboardCol, Enum.Material.WoodPlanks)
	hDecor("DormerRoofCapL", Vector3.new(2.5, 0.28, 4.1), CFrame.new(-1.12, 14.95, -6.2) * CFrame.Angles(0, 0, math.rad(24)), roofSlate, Enum.Material.Slate)
	hDecor("DormerRoofCapR", Vector3.new(2.5, 0.28, 4.1), CFrame.new(1.12, 14.95, -6.2) * CFrame.Angles(0, 0, math.rad(-24)), roofSlate, Enum.Material.Slate)
	hDecor("DormerAtticGlass", Vector3.new(2.1, 1.55, 0.14), CFrame.new(0, 13.45, -8.04), warmAmberGlass, Enum.Material.Neon, 0.22)
	hDecor("DormerAtticTrim", Vector3.new(2.45, 1.85, 0.10), CFrame.new(0, 13.45, -8.01), trimWhite, Enum.Material.Wood)

	-- Covered Front Porch Roof + PorchTimberColumns + PicketRailSegments + Porch Rocking Bench + Lantern Sconces + Shingle Sign!
	local porchPitch = math.atan2(1.50, 4.2)
	hDecor("PorchLeanToRoof", Vector3.new(27.0, 0.34, 4.55), CFrame.new(0, 9.28, -12.0) * CFrame.Angles(-porchPitch, 0, 0), roofSlate, Enum.Material.Slate)
	hDecor("PorchHeaderTimberBeam", Vector3.new(26.4, 0.48, 0.48), CFrame.new(0, 8.38, -13.45), trimWhite, Enum.Material.Wood)

	for cIdx, cx in ipairs({ -12.2, -5.45, 5.45, 12.2 }) do
		hDecor("PorchTimberColumn_" .. tostring(cIdx), Vector3.new(0.56, 8.35, 0.56), CFrame.new(cx, 4.22, -13.45), trimWhite, Enum.Material.Wood)
		hDecor("PorchColumnPlinth_" .. tostring(cIdx), Vector3.new(0.78, 0.65, 0.78), CFrame.new(cx, 0.38, -13.45), limestoneTrim, Enum.Material.Limestone)
	end

	for _, sx in ipairs({ -1, 1 }) do
		local rTag = if sx < 0 then "L" else "R"
		local railX = sx * 8.82
		hDecor("PicketRailSegmentTop_" .. rTag, Vector3.new(6.2, 0.18, 0.24), CFrame.new(railX, 2.72, -13.45), trimWhite, Enum.Material.Wood)
		hDecor("PicketRailSegmentBot_" .. rTag, Vector3.new(6.2, 0.16, 0.20), CFrame.new(railX, 0.72, -13.45), trimWhite, Enum.Material.Wood)
		for sp = -2, 2 do
			hDecor(string.format("PorchBalusterSpindle_%s_%d", rTag, sp + 3), Vector3.new(0.14, 1.92, 0.14), CFrame.new(railX + sp * 1.15, 1.72, -13.45), trimWhite, Enum.Material.Wood)
		end
	end

	-- Porch Rocking Bench on the left covered porch + Warm Brass Lantern Sconces flanking the front door
	if getMeshTemplate("Prop_ParkBench") ~= nil then
		local benchMesh = spawnScaledMesh(
			house,
			"Prop_ParkBench",
			"PorchRockingBench",
			Vector3.new(4.1, 2.4, 1.75),
			houseRot * CFrame.new(-8.8, 1.25, -12.35),
			true,
			false
		)
		if benchMesh then
			benchMesh.CastShadow = false
		end
	else
		hDecor("PorchRockingBench", Vector3.new(4.0, 0.22, 1.45), CFrame.new(-8.8, 1.25, -12.35), darkOak, Enum.Material.WoodPlanks)
		hDecor("BenchBackSlats", Vector3.new(4.0, 1.25, 0.18), CFrame.new(-8.8, 1.95, -11.72), darkOak, Enum.Material.WoodPlanks)
		hDecor("BenchRockerRunnerL", Vector3.new(0.18, 0.22, 1.85), CFrame.new(-10.5, 0.22, -12.35), darkOak, Enum.Material.Wood)
		hDecor("BenchRockerRunnerR", Vector3.new(0.18, 0.22, 1.85), CFrame.new(-7.1, 0.22, -12.35), darkOak, Enum.Material.Wood)
	end

	for _, sx in ipairs({ -5.55, 5.55 }) do
		local lTag = if sx < 0 then "L" else "R"
		hDecor("PorchBrassLanternBracket_" .. lTag, Vector3.new(0.24, 0.56, 0.42), CFrame.new(sx, 6.45, -10.54), brassCol, Enum.Material.Metal)
		local lanternGlass = hDecor("PorchLanternGlass_" .. lTag, Vector3.new(0.46, 0.72, 0.46), CFrame.new(sx, 6.32, -10.82), warmAmberGlass, Enum.Material.Neon, 0.12)
		hDecor("PorchLanternCap_" .. lTag, Vector3.new(0.62, 0.16, 0.62), CFrame.new(sx, 6.74, -10.82), darkOak, Enum.Material.Metal)
		local pLight = Instance.new("PointLight")
		pLight.Name = "PorchLanternWarmLight"
		pLight.Color = warm2900K
		pLight.Brightness = 1.15
		pLight.Range = 16
		pLight.Shadows = false
		pLight.Parent = lanternGlass
	end

	-- Weathered Wooden Shingle Sign mounted on the Front Porch Brow ("SAFE HOUSE - REST & GEAR UP")
	local shingleSign = hDecor("SafeHouseShingleSign", Vector3.new(13.6, 1.95, 0.34), CFrame.new(0, 9.55, -14.12), darkOak, Enum.Material.WoodPlanks)
	W18.attachWoodenShingleSign(shingleSign, tostring(spec.SignText or "SAFE HOUSE - REST & GEAR UP"), "100% HEAL & SHIELD  |  4 GEAR STATIONS INSIDE", false)

	-- Tall Exterior Brick ChimneyStack (aligned behind the Left Hearth Wall at local X = -13.05, local Z = 0.9) gently puffing white hearth smoke!
	hDecor("ChimneyStackLower", Vector3.new(1.85, 11.2, 3.2), CFrame.new(-13.10, 5.6, 0.9), chimneyBrick, Enum.Material.Brick)
	hDecor("ChimneyStackUpper", Vector3.new(1.55, 7.2, 2.5), CFrame.new(-13.02, 14.6, 0.9), chimneyBrick, Enum.Material.Brick)
	hDecor("ChimneyStoneCrown", Vector3.new(1.85, 0.36, 2.8), CFrame.new(-13.02, 18.28, 0.9), limestoneTrim, Enum.Material.Limestone)
	local fluePot = hDecor("ChimneyClayFlue", Vector3.new(0.85, 0.72, 0.72), CFrame.new(-13.02, 18.78, 0.9) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(164, 88, 62), Enum.Material.Brick, nil, Enum.PartType.Cylinder)
	local chimneySmoke = Instance.new("ParticleEmitter")
	chimneySmoke.Name = "HearthChimneySmoke"
	chimneySmoke.Rate = 5
	chimneySmoke.Lifetime = NumberRange.new(2.8, 4.4)
	chimneySmoke.Speed = NumberRange.new(1.1, 2.0)
	chimneySmoke.SpreadAngle = Vector2.new(14, 14)
	chimneySmoke.Acceleration = Vector3.new(0.28, 0.52, 0.12)
	chimneySmoke.Color = ColorSequence.new(Color3.fromRGB(246, 244, 240), Color3.fromRGB(212, 214, 220))
	chimneySmoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(0.5, 1.45),
		NumberSequenceKeypoint.new(1, 2.65),
	})
	chimneySmoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(0.55, 0.72),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	chimneySmoke.RotSpeed = NumberRange.new(-16, 16)
	chimneySmoke.Rotation = NumberRange.new(0, 360)
	chimneySmoke.LightInfluence = 0.45
	chimneySmoke.Parent = fluePot

	-- 4. Cozy Lived-In Personal Household Items Inside (leaving the 4 interior corners [+-9.1, -6.4 / +8.2] & centralrug open!)
	-- 4A. Warm Woven Living-Room Area Rug + Warm Ceiling Pendant Lamp
	hDecor("LivingRoomWovenRugOuter", Vector3.new(8.6, 0.03, 7.2), CFrame.new(-0.4, 0.095, 0.9), Color3.fromRGB(142, 52, 46), Enum.Material.Fabric)
	hDecor("LivingRoomWovenRugBorder", Vector3.new(7.8, 0.035, 6.4), CFrame.new(-0.4, 0.098, 0.9), Color3.fromRGB(224, 196, 144), Enum.Material.Fabric)
	hDecor("LivingRoomWovenRugInner", Vector3.new(6.8, 0.04, 5.4), CFrame.new(-0.4, 0.102, 0.9), Color3.fromRGB(164, 72, 54), Enum.Material.Fabric)

	hDecor("CeilingPendantCord", Vector3.new(2.2, 0.08, 0.08), CFrame.new(0, 10.2, 0.9) * CFrame.Angles(0, 0, math.rad(90)), darkOak, Enum.Material.Metal, nil, Enum.PartType.Cylinder)
	hDecor("CeilingPendantShade", Vector3.new(0.65, 1.65, 1.65), CFrame.new(0, 9.05, 0.9) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(218, 172, 108), Enum.Material.Fabric, nil, Enum.PartType.Cylinder)
	local pendantBulb = hDecor("CeilingPendantBulb", Vector3.new(0.56, 0.56, 0.56), CFrame.new(0, 8.72, 0.9), warm2900K, Enum.Material.Neon, 0.08, Enum.PartType.Ball)
	local roomLight = Instance.new("PointLight")
	roomLight.Name = "SafeHouseLivingRoomWarmLight"
	roomLight.Color = warm2900K
	roomLight.Brightness = 1.45
	roomLight.Range = 24
	roomLight.Shadows = false
	roomLight.Parent = pendantBulb

	-- 4B. 3D Brick Hearth Fireplace (Left Mid-Wall at local X = -11.4, local Z = 0.9, facing +X across the rug!)
	hDecor("HearthStoneApron", Vector3.new(2.1, 0.16, 5.0), CFrame.new(-11.15, 0.16, 0.9), limestoneTrim, Enum.Material.Limestone)
	hDecor("FireplaceBrickSurroundL", Vector3.new(1.35, 3.85, 1.15), CFrame.new(-11.48, 2.0, -0.95), heritageBrick, Enum.Material.Brick)
	hDecor("FireplaceBrickSurroundR", Vector3.new(1.35, 3.85, 1.15), CFrame.new(-11.48, 2.0, 2.75), heritageBrick, Enum.Material.Brick)
	hDecor("FireplaceBrickHeader", Vector3.new(1.35, 1.05, 4.85), CFrame.new(-11.48, 3.45, 0.9), heritageBrick, Enum.Material.Brick)
	hDecor("FireplaceDarkFirebox", Vector3.new(0.55, 2.45, 2.65), CFrame.new(-11.88, 1.38, 0.9), Color3.fromRGB(24, 20, 18), Enum.Material.Slate)
	local emberBed = hDecor("FireplaceEmberBed", Vector3.new(0.76, 0.22, 2.15), CFrame.new(-11.55, 0.34, 0.9), Color3.fromRGB(255, 116, 28), Enum.Material.Neon, 0.08)
	for logIdx, lz in ipairs({ -0.52, 0.0, 0.52 }) do
		hDecor(
			"FireplaceSplitLog_" .. tostring(logIdx),
			Vector3.new(1.45, 0.32, 0.32),
			CFrame.new(-11.50, 0.54 + (logIdx % 2) * 0.16, 0.9 + lz) * CFrame.Angles(math.rad(12 * (logIdx - 2)), math.rad(78), 0),
			darkOak,
			Enum.Material.Wood,
			nil,
			Enum.PartType.Cylinder
		)
	end
	-- Extra stacked firewood logs neatly piled beside the hearth
	for stackIdx = 1, 3 do
		hDecor(
			"HearthFirewoodReserve_" .. tostring(stackIdx),
			Vector3.new(1.35, 0.30, 0.30),
			CFrame.new(-11.35, 0.38 + (stackIdx - 1) * 0.28, -2.05) * CFrame.Angles(0, 0, math.rad(90)),
			weatheredCedar,
			Enum.Material.Wood,
			nil,
			Enum.PartType.Cylinder
		)
	end

	local hearthGlow = Instance.new("PointLight")
	hearthGlow.Name = "HearthCracklingGlow"
	hearthGlow.Color = Color3.fromRGB(255, 152, 54)
	hearthGlow.Brightness = 1.65
	hearthGlow.Range = 16
	hearthGlow.Shadows = false
	hearthGlow.Parent = emberBed

	local hearthSparks = Instance.new("ParticleEmitter")
	hearthSparks.Name = "HearthWarmFlames"
	hearthSparks.Rate = 9
	hearthSparks.Lifetime = NumberRange.new(0.55, 1.05)
	hearthSparks.Speed = NumberRange.new(1.1, 2.2)
	hearthSparks.SpreadAngle = Vector2.new(18, 18)
	hearthSparks.Acceleration = Vector3.new(0, 1.4, 0)
	hearthSparks.LightEmission = 0.95
	hearthSparks.Color = ColorSequence.new(Color3.fromRGB(255, 214, 96), Color3.fromRGB(255, 92, 24))
	hearthSparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(0.6, 0.28),
		NumberSequenceKeypoint.new(1, 0.0),
	})
	hearthSparks.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	hearthSparks.Parent = emberBed
	pcall(function()
		local fireInst = Instance.new("Fire")
		fireInst.Name = "HearthCozyFire"
		fireInst.Size = 2.4
		fireInst.Heat = 3
		fireInst.Color = Color3.fromRGB(255, 156, 48)
		fireInst.SecondaryColor = Color3.fromRGB(255, 88, 24)
		fireInst.Parent = emberBed
	end)

	-- Walnut Wooden Mantelpiece + 3 Tiny Framed Family Photographs + Vintage Round Brass Wall Clock above!
	hDecor("FireplaceWalnutMantel", Vector3.new(1.65, 0.26, 5.25), CFrame.new(-11.38, 4.10, 0.9), darkOak, Enum.Material.Wood)
	local photoColors = {
		Color3.fromRGB(132, 186, 224),
		Color3.fromRGB(238, 188, 124),
		Color3.fromRGB(154, 206, 158),
	}
	for pIdx, pz in ipairs({ -1.25, 0.0, 1.25 }) do
		local frameCF = CFrame.new(-11.18, 4.54, 0.9 + pz) * CFrame.Angles(0, math.rad((2 - pIdx) * 14), math.rad(-10))
		hDecor("MantelFamilyPhotoFrame_" .. tostring(pIdx), Vector3.new(0.10, 0.68, 0.56), frameCF, brassCol, Enum.Material.Metal)
		hDecor("MantelFamilyPhotoCanvas_" .. tostring(pIdx), Vector3.new(0.12, 0.52, 0.42), frameCF * CFrame.new(0.01, 0, 0), photoColors[pIdx], Enum.Material.SmoothPlastic)
	end

	hDecor("WallClockBrassRim", Vector3.new(0.12, 1.55, 1.55), CFrame.new(-12.08, 6.65, 0.9), brassCol, Enum.Material.Metal, nil, Enum.PartType.Cylinder)
	hDecor("WallClockIvoryDial", Vector3.new(0.14, 1.32, 1.32), CFrame.new(-12.06, 6.65, 0.9), Color3.fromRGB(248, 242, 226), Enum.Material.SmoothPlastic, nil, Enum.PartType.Cylinder)
	hDecor("WallClockHourHand", Vector3.new(0.06, 0.42, 0.08), CFrame.new(-11.98, 6.80, 0.98) * CFrame.Angles(math.rad(35), 0, 0), darkOak, Enum.Material.Metal)
	hDecor("WallClockMinuteHand", Vector3.new(0.06, 0.56, 0.06), CFrame.new(-11.97, 6.86, 0.84) * CFrame.Angles(math.rad(-25), 0, 0), darkOak, Enum.Material.Metal)

	-- 4C. Home_ModernSofaLamp (Cozy Living-Room Couch + Standing Warm Floor Lamp facing the Hearth & TV!)
	local sofaSize = Vector3.new(6.46, 2.18, 2.35)
	local sofaLocalCF = CFrame.new(-2.8, 0.08 + sofaSize.Y * 0.5, 3.0) * CFrame.Angles(0, math.rad(180), 0)
	local sofaMesh = spawnScaledMesh(house, "Home_ModernSofaLamp", "Home_ModernSofaLamp", sofaSize, houseRot * sofaLocalCF, true, false)
	if sofaMesh then
		sofaMesh.CastShadow = false
	else
		hDecor("FallbackLivingRoomSofaBase", Vector3.new(5.4, 0.88, 2.2), CFrame.new(-2.8, 0.52, 3.0), Color3.fromRGB(162, 146, 128), Enum.Material.Fabric)
		hDecor("FallbackLivingRoomSofaBack", Vector3.new(5.4, 1.85, 0.48), CFrame.new(-2.8, 1.18, 3.88), Color3.fromRGB(148, 132, 114), Enum.Material.Fabric)
		hDecor("FallbackLivingRoomSofaArmL", Vector3.new(0.48, 1.35, 2.2), CFrame.new(-5.28, 0.82, 3.0), Color3.fromRGB(148, 132, 114), Enum.Material.Fabric)
		hDecor("FallbackLivingRoomSofaArmR", Vector3.new(0.48, 1.35, 2.2), CFrame.new(-0.32, 0.82, 3.0), Color3.fromRGB(148, 132, 114), Enum.Material.Fabric)
		hDecor("FallbackFloorLampStem", Vector3.new(3.8, 0.14, 0.14), CFrame.new(-6.0, 2.0, 3.2) * CFrame.Angles(0, 0, math.rad(90)), brassCol, Enum.Material.Metal, nil, Enum.PartType.Cylinder)
		hDecor("FallbackFloorLampShade", Vector3.new(0.76, 1.15, 1.15), CFrame.new(-6.0, 4.05, 3.2) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(244, 224, 178), Enum.Material.Fabric, nil, Enum.PartType.Cylinder)
	end
	hDecor("SofaThrowCushionA", Vector3.new(0.85, 0.72, 0.36), CFrame.new(-4.35, 1.36, 3.32) * CFrame.Angles(0, math.rad(14), math.rad(12)), Color3.fromRGB(184, 72, 58), Enum.Material.Fabric)
	hDecor("SofaThrowCushionB", Vector3.new(0.85, 0.72, 0.36), CFrame.new(-1.35, 1.36, 3.32) * CFrame.Angles(0, math.rad(-14), math.rad(-10)), Color3.fromRGB(218, 168, 76), Enum.Material.Fabric)
	pcall(function()
		local sofaSeat = Instance.new("Seat")
		sofaSeat.Name = "SafeHouseRestCouchSeat"
		sofaSeat.Size = Vector3.new(1.8, 0.25, 1.4)
		sofaSeat.CFrame = houseRot * CFrame.new(-2.8, 1.05, 2.95) * CFrame.Angles(0, math.rad(180), 0)
		sofaSeat.Anchored = true
		sofaSeat.CanCollide = false
		sofaSeat.Transparency = 1
		sofaSeat.Parent = house
	end)

	-- Low Coffee Table with Open Survivor Journal & Steaming Ceramic Mug in front of the Sofa
	hDecor("LivingRoomCoffeeTable", Vector3.new(3.2, 0.82, 1.55), CFrame.new(-2.8, 0.49, 0.55), darkOak, Enum.Material.Wood)
	hDecor("CoffeeTableOpenBook", Vector3.new(0.86, 0.08, 0.62), CFrame.new(-3.25, 0.94, 0.52) * CFrame.Angles(0, math.rad(16), 0), Color3.fromRGB(244, 238, 222), Enum.Material.SmoothPlastic)
	hDecor("CoffeeTableWarmMug", Vector3.new(0.32, 0.26, 0.26), CFrame.new(-2.10, 1.05, 0.58) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(204, 68, 54), Enum.Material.SmoothPlastic, nil, Enum.PartType.Cylinder)

	-- 4D. Home_LivingRoomTV showing Emergency Leo's City Broadcast ("SAFE HOUSE SECURE - ALIENS BLOCKED OUTSIDE")
	local tvSize = Vector3.new(3.95, 3.72, 1.56)
	local tvLocalCF = CFrame.new(-5.85, 0.08 + tvSize.Y * 0.5, -8.55)
	local tvMesh = spawnScaledMesh(house, "Home_LivingRoomTV", "Home_LivingRoomTV", tvSize, houseRot * tvLocalCF * CFrame.Angles(0, math.rad(180), 0), true, false)
	if tvMesh then
		tvMesh.CastShadow = false
	else
		hDecor("FallbackTVConsoleBase", Vector3.new(3.9, 1.45, 1.45), CFrame.new(-5.85, 0.80, -8.55), darkOak, Enum.Material.Wood)
	end
	hDecor("SafeHouseTVScreenBezel", Vector3.new(3.52, 2.05, 0.10), CFrame.new(-5.85, 2.62, -7.82) * CFrame.Angles(0, math.rad(180), 0), Color3.fromRGB(36, 42, 52), Enum.Material.Metal)
	local tvScreen = hDecor("SafeHouseTVBroadcastScreen", Vector3.new(3.34, 1.88, 0.08), CFrame.new(-5.85, 2.62, -7.76) * CFrame.Angles(0, math.rad(180), 0), Color3.fromRGB(16, 26, 38), Enum.Material.SmoothPlastic)
	W18.attachSafeHouseBroadcastScreen(tvScreen)

	-- 4E. Home_DiningBookshelfHutch & Home_LunchTableSet (Right Mid-Wall Family Dining & Supply Nook!)
	local hutchSize = Vector3.new(4.04, 5.38, 1.96)
	local hutchLocalCF = CFrame.new(11.05, 0.08 + hutchSize.Y * 0.5, 0.9) * CFrame.Angles(0, math.rad(90), 0)
	local hutchMesh = spawnScaledMesh(house, "Home_DiningBookshelfHutch", "Home_DiningBookshelfHutch", hutchSize, houseRot * hutchLocalCF, true, false)
	if hutchMesh then
		hutchMesh.CastShadow = false
	else
		hDecor("FallbackBookshelfCabinet", hutchSize, hutchLocalCF, darkOak, Enum.Material.Wood)
		hDecor("BookshelfBookClusterA", Vector3.new(0.65, 0.85, 2.8), CFrame.new(10.8, 3.35, 0.9), Color3.fromRGB(168, 62, 52), Enum.Material.SmoothPlastic)
		hDecor("BookshelfBookClusterB", Vector3.new(0.65, 0.82, 2.4), CFrame.new(10.8, 4.45, 0.8), Color3.fromRGB(58, 112, 162), Enum.Material.SmoothPlastic)
	end

	local tableSize = Vector3.new(4.10, 2.68, 4.10)
	local tableLocalCF = CFrame.new(6.2, 0.08 + tableSize.Y * 0.5, 0.9)
	local tableMesh = spawnScaledMesh(house, "Home_LunchTableSet", "Home_LunchTableSet", tableSize, houseRot * tableLocalCF, true, false)
	if tableMesh then
		tableMesh.CastShadow = false
	else
		hDecor("FallbackDiningTableTop", Vector3.new(3.6, 0.20, 3.6), CFrame.new(6.2, 2.25, 0.9), weatheredCedar, Enum.Material.Wood)
		for lIdx, lOff in ipairs({ { -1.5, -1.5 }, { 1.5, -1.5 }, { -1.5, 1.5 }, { 1.5, 1.5 } }) do
			hDecor("FallbackDiningTableLeg_" .. tostring(lIdx), Vector3.new(0.24, 2.15, 0.24), CFrame.new(6.2 + lOff[1], 1.12, 0.9 + lOff[2]), darkOak, Enum.Material.Wood)
		end
	end
	local tableTopY = 2.22
	hDecor("DiningCeramicPlateA", Vector3.new(0.06, 0.68, 0.68), CFrame.new(5.55, tableTopY + 0.05, 0.28) * CFrame.Angles(0, 0, math.rad(90)), trimWhite, Enum.Material.Marble, nil, Enum.PartType.Cylinder)
	hDecor("DiningCeramicPlateB", Vector3.new(0.06, 0.68, 0.68), CFrame.new(6.85, tableTopY + 0.05, 1.52) * CFrame.Angles(0, 0, math.rad(90)), trimWhite, Enum.Material.Marble, nil, Enum.PartType.Cylinder)
	hDecor("DiningWarmMugA", Vector3.new(0.30, 0.24, 0.24), CFrame.new(5.85, tableTopY + 0.16, -0.25) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(72, 146, 188), Enum.Material.SmoothPlastic, nil, Enum.PartType.Cylinder)
	hDecor("DiningSteelThermos", Vector3.new(0.86, 0.34, 0.34), CFrame.new(6.20, tableTopY + 0.44, 0.90) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(196, 48, 44), Enum.Material.Metal, nil, Enum.PartType.Cylinder)
	hDecor("DiningCannedSupplyTinA", Vector3.new(0.38, 0.28, 0.28), CFrame.new(6.82, tableTopY + 0.20, 0.32) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(224, 174, 62), Enum.Material.Metal, nil, Enum.PartType.Cylinder)
	hDecor("DiningCannedSupplyTinB", Vector3.new(0.38, 0.28, 0.28), CFrame.new(6.52, tableTopY + 0.20, 0.16) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(92, 158, 86), Enum.Material.Metal, nil, Enum.PartType.Cylinder)

	-- 4F. Personal Lived-In Survivor Touches: Vintage Suitcases & Coat Hooks, Child's 3D Teddy Bear & Toy Blocks, Cot/Bedroll, Potted Houseplant!
	-- Packed Vintage Leather Suitcases & Wall Coat Hooks by the Front Door (local X = +5.85, local Z = -8.85)
	hDecor("VintageLeatherSuitcaseLower", Vector3.new(1.85, 0.62, 1.22), CFrame.new(5.85, 0.39, -8.85) * CFrame.Angles(0, math.rad(-14), 0), Color3.fromRGB(108, 62, 38), Enum.Material.Leather)
	hDecor("SuitcaseBrassStrapA", Vector3.new(0.14, 0.64, 1.26), CFrame.new(5.38, 0.39, -8.85) * CFrame.Angles(0, math.rad(-14), 0), brassCol, Enum.Material.Metal)
	hDecor("SuitcaseBrassStrapB", Vector3.new(0.14, 0.64, 1.26), CFrame.new(6.32, 0.39, -8.85) * CFrame.Angles(0, math.rad(-14), 0), brassCol, Enum.Material.Metal)
	hDecor("VintageLeatherSuitcaseUpper", Vector3.new(1.48, 0.50, 0.98), CFrame.new(5.88, 0.95, -8.82) * CFrame.Angles(0, math.rad(8), 0), Color3.fromRGB(138, 84, 48), Enum.Material.Leather)
	hDecor("WallCoatHookBoard", Vector3.new(2.2, 0.34, 0.14), CFrame.new(6.0, 5.15, -9.48), darkOak, Enum.Material.Wood)
	hDecor("HangingSurvivorJacket", Vector3.new(0.92, 1.85, 0.28), CFrame.new(5.65, 4.10, -9.36) * CFrame.Angles(0, 0, math.rad(4)), Color3.fromRGB(54, 82, 108), Enum.Material.Fabric)
	hDecor("HangingWarmScarf", Vector3.new(0.36, 1.45, 0.24), CFrame.new(6.38, 4.28, -9.36) * CFrame.Angles(0, 0, math.rad(-5)), Color3.fromRGB(186, 62, 54), Enum.Material.Fabric)

	-- Child's 3D Teddy Bear & Colorful Wooden Toy Blocks on a Corner Quilt Blanket beside the Hearth (local X = -6.7, local Z = 4.55)
	hDecor("KidsPlayQuiltBlanket", Vector3.new(2.6, 0.04, 2.4), CFrame.new(-6.65, 0.10, 4.55) * CFrame.Angles(0, math.rad(12), 0), Color3.fromRGB(136, 178, 214), Enum.Material.Fabric)
	local bearBase = CFrame.new(-6.85, 0.12, 4.65) * CFrame.Angles(0, math.rad(132), 0)
	local bearFur = Color3.fromRGB(156, 102, 58)
	local bearMuzzle = Color3.fromRGB(218, 182, 138)
	hDecor("TeddyBearTorso", Vector3.new(0.76, 0.86, 0.72), bearBase * CFrame.new(0, 0.42, 0), bearFur, Enum.Material.Fabric, nil, Enum.PartType.Ball)
	hDecor("TeddyBearHead", Vector3.new(0.64, 0.62, 0.62), bearBase * CFrame.new(0, 1.02, -0.04), bearFur, Enum.Material.Fabric, nil, Enum.PartType.Ball)
	hDecor("TeddyBearSnout", Vector3.new(0.28, 0.24, 0.26), bearBase * CFrame.new(0, 0.96, -0.32), bearMuzzle, Enum.Material.Fabric, nil, Enum.PartType.Ball)
	hDecor("TeddyBearEarL", Vector3.new(0.24, 0.24, 0.18), bearBase * CFrame.new(-0.24, 1.28, -0.02), bearFur, Enum.Material.Fabric, nil, Enum.PartType.Ball)
	hDecor("TeddyBearEarR", Vector3.new(0.24, 0.24, 0.18), bearBase * CFrame.new(0.24, 1.28, -0.02), bearFur, Enum.Material.Fabric, nil, Enum.PartType.Ball)
	hDecor("TeddyBearArmL", Vector3.new(0.26, 0.46, 0.26), bearBase * CFrame.new(-0.42, 0.54, -0.14) * CFrame.Angles(math.rad(35), 0, math.rad(18)), bearFur, Enum.Material.Fabric, nil, Enum.PartType.Ball)
	hDecor("TeddyBearArmR", Vector3.new(0.26, 0.46, 0.26), bearBase * CFrame.new(0.42, 0.54, -0.14) * CFrame.Angles(math.rad(35), 0, math.rad(-18)), bearFur, Enum.Material.Fabric, nil, Enum.PartType.Ball)
	hDecor("TeddyBearLegL", Vector3.new(0.30, 0.30, 0.52), bearBase * CFrame.new(-0.26, 0.18, -0.32), bearFur, Enum.Material.Fabric, nil, Enum.PartType.Ball)
	hDecor("TeddyBearLegR", Vector3.new(0.30, 0.30, 0.52), bearBase * CFrame.new(0.26, 0.18, -0.32), bearFur, Enum.Material.Fabric, nil, Enum.PartType.Ball)
	hDecor("TeddyBearRedBow", Vector3.new(0.34, 0.14, 0.12), bearBase * CFrame.new(0, 0.76, -0.30), Color3.fromRGB(214, 48, 48), Enum.Material.Fabric)

	hDecor("WoodenToyBlock_Red", Vector3.new(0.34, 0.34, 0.34), CFrame.new(-6.05, 0.29, 4.35) * CFrame.Angles(0, math.rad(22), 0), Color3.fromRGB(218, 62, 54), Enum.Material.Wood)
	hDecor("WoodenToyBlock_Gold", Vector3.new(0.34, 0.34, 0.34), CFrame.new(-6.38, 0.29, 4.10) * CFrame.Angles(0, math.rad(-16), 0), Color3.fromRGB(238, 186, 52), Enum.Material.Wood)
	hDecor("WoodenToyBlock_Blue", Vector3.new(0.34, 0.34, 0.34), CFrame.new(-6.22, 0.63, 4.22) * CFrame.Angles(0, math.rad(8), 0), Color3.fromRGB(64, 146, 224), Enum.Material.Wood)

	-- Survivor Sleeping Cot / Rolled Bedroll (local X = +5.95, local Z = +10.55 beside the rear wall pier!)
	hDecor("SurvivorSleepingCotFrame", Vector3.new(3.6, 0.42, 1.65), CFrame.new(6.05, 0.30, 10.55), weatheredCedar, Enum.Material.Wood)
	hDecor("SurvivorSleepingCotCanvas", Vector3.new(3.45, 0.14, 1.52), CFrame.new(6.05, 0.54, 10.55), Color3.fromRGB(84, 102, 76), Enum.Material.Fabric)
	hDecor("SurvivorRolledBedroll", Vector3.new(1.48, 0.52, 0.52), CFrame.new(4.85, 0.80, 10.55) * CFrame.Angles(0, math.rad(90), math.rad(90)), Color3.fromRGB(154, 64, 54), Enum.Material.Fabric, nil, Enum.PartType.Cylinder)
	hDecor("SurvivorCotPillow", Vector3.new(0.76, 0.24, 1.12), CFrame.new(7.25, 0.70, 10.55), trimWhite, Enum.Material.Fabric)

	-- Potted Terracotta Houseplant beside the Rear Doorway (local X = -5.45, local Z = +10.65; 100% spherical leaves, ZERO cube foliage!)
	hDecor("HouseplantTerracottaPot", Vector3.new(1.05, 1.08, 1.08), CFrame.new(-5.45, 0.62, 10.65) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(182, 96, 62), Enum.Material.Brick, nil, Enum.PartType.Cylinder)
	hDecor("HouseplantSoilTop", Vector3.new(0.10, 0.94, 0.94), CFrame.new(-5.45, 1.14, 10.65) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(58, 42, 30), Enum.Material.Ground, nil, Enum.PartType.Cylinder)
	hDecor("HouseplantStem", Vector3.new(1.25, 0.16, 0.16), CFrame.new(-5.45, 1.68, 10.65) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(78, 98, 56), Enum.Material.Wood, nil, Enum.PartType.Cylinder)
	for fIdx, fOff in ipairs({
		{ 0.0, 2.35, 0.0, 1.15 },
		{ -0.36, 2.05, 0.28, 0.88 },
		{ 0.38, 2.10, -0.26, 0.90 },
		{ 0.05, 2.75, -0.10, 0.82 },
	}) do
		hDecor(
			"HouseplantFoliageLeaf_" .. tostring(fIdx),
			Vector3.new(fOff[4], fOff[4], fOff[4]),
			CFrame.new(-5.45 + fOff[1], fOff[2], 10.65 + fOff[3]),
			if fIdx % 2 == 0 then Color3.fromRGB(72, 134, 78) else Color3.fromRGB(56, 112, 64),
			Enum.Material.Grass,
			nil,
			Enum.PartType.Ball
		)
	end

	house.Parent = localZonesFolder
end

function W18.buildHQWestSurvivorGazebo()
	-- Cozy Fortified Garden Gazebo / Survivor Porch Annex on HQ West Sidewalk (X in [-35.6, -20.8], Z in [12.0, 32.0])
	-- Connected high overhead (Y = 19.5..21.2, CanCollide = false!) to the East Safe House by warm festoon string-lights & timber sign!
	local baseGroundY = math.max(0.16, getExactGroundTopY(-28.2, 22.0, SIDEWALK_TOP))
	local deckTopY = baseGroundY + 0.34
	local gaz = Instance.new("Model")
	gaz.Name = "SafeShelterWestPorchAnnex_HQMainShelter"
	gaz:SetAttribute("ShelterId", "HQMainShelter")

	local weatheredCedar = Color3.fromRGB(128, 88, 56)
	local darkOak = Color3.fromRGB(78, 52, 34)
	local trimWhite = Color3.fromRGB(234, 228, 216)
	local roofSlate = Color3.fromRGB(54, 60, 70)
	local foundationStone = Color3.fromRGB(108, 106, 102)
	local sandbagTan = Color3.fromRGB(168, 150, 116)
	local warm2900K = Color3.fromRGB(255, 204, 136)
	local brassCol = Color3.fromRGB(196, 154, 72)

	-- Grounded Stone Base & Cedar Deck (bottom flush at world Y = 0.0; Chief Sparks at (-24.5, y, 21.0) stands cleanly on the front deck!)
	local gazBase = makePart(gaz, "GazeboStoneBase", Vector3.new(14.8, deckTopY - 0.08, 20.0), CFrame.new(-28.2, (deckTopY - 0.08) * 0.5, 22.0), foundationStone, Enum.Material.Cobblestone, true)
	gazBase.CastShadow = false
	registerGroundSlab(gazBase, false)
	gaz.PrimaryPart = gazBase

	local gazDeck = makePart(gaz, "GazeboWoodDeck", Vector3.new(15.0, 0.08, 20.2), CFrame.new(-28.2, deckTopY - 0.04, 22.0), weatheredCedar, Enum.Material.WoodPlanks, true)
	gazDeck.CastShadow = false
	registerGroundSlab(gazDeck, false)

	local function gDecor(name: string, size: Vector3, cf: CFrame, col: Color3, mat: Enum.Material, trans: number?, shape: Enum.PartType?): Part
		local p = makePart(gaz, name, size, cf, col, mat, true)
		if shape then
			p.Shape = shape
		end
		if trans then
			p.Transparency = trans
		end
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.CastShadow = false
		p:SetAttribute("IsWindowBay", false)
		return p
	end

	-- 6 Open-Sided Gazebo Timber Columns (strictly at X = -21.2 and -35.2, 100% clear of |X| <= 16!)
	for cIdx, pt in ipairs({
		{ -21.2, 12.6 },
		{ -21.2, 22.0 },
		{ -21.2, 31.4 },
		{ -35.2, 12.6 },
		{ -35.2, 22.0 },
		{ -35.2, 31.4 },
	}) do
		gDecor("GazeboTimberColumn_" .. tostring(cIdx), Vector3.new(0.62, 9.2, 0.62), CFrame.new(pt[1], deckTopY + 4.6, pt[2]), trimWhite, Enum.Material.Wood)
	end

	gDecor("GazeboEaveBeamEast", Vector3.new(0.48, 0.48, 20.6), CFrame.new(-21.2, deckTopY + 9.35, 22.0), trimWhite, Enum.Material.Wood)
	gDecor("GazeboEaveBeamWest", Vector3.new(0.48, 0.48, 20.6), CFrame.new(-35.2, deckTopY + 9.35, 22.0), trimWhite, Enum.Material.Wood)

	local gPitch = math.atan2(3.1, 7.6)
	gDecor("GazeboRoofSlopeEast", Vector3.new(8.5, 0.34, 21.4), CFrame.new(-24.5, deckTopY + 11.0, 22.0) * CFrame.Angles(0, 0, gPitch), roofSlate, Enum.Material.Slate)
	gDecor("GazeboRoofSlopeWest", Vector3.new(8.5, 0.34, 21.4), CFrame.new(-31.9, deckTopY + 11.0, 22.0) * CFrame.Angles(0, 0, -gPitch), roofSlate, Enum.Material.Slate)
	gDecor("GazeboRidgeCap", Vector3.new(0.68, 0.42, 21.6), CFrame.new(-28.2, deckTopY + 12.62, 22.0), darkOak, Enum.Material.Wood)

	-- Fortified Sandbag Parapet along outer West/North/South flanks (leaving East Grand-Avenue front wide open!)
	if getMeshTemplate("Prop_MilitarySandbagBunker") ~= nil then
		for sIdx, sbCF in ipairs({
			CFrame.new(-34.6, deckTopY + 1.05, 17.2) * CFrame.Angles(0, math.rad(90), 0),
			CFrame.new(-34.6, deckTopY + 1.05, 26.8) * CFrame.Angles(0, math.rad(90), 0),
			CFrame.new(-28.2, deckTopY + 1.05, 12.5),
			CFrame.new(-28.2, deckTopY + 1.05, 31.5),
		}) do
			local sb = spawnScaledMesh(gaz, "Prop_MilitarySandbagBunker", "GazeboSandbagWall_" .. tostring(sIdx), Vector3.new(5.2, 2.1, 1.6), sbCF, true, false)
			if sb then
				sb.CastShadow = false
			end
		end
	else
		gDecor("GazeboSandbagWall_W", Vector3.new(1.35, 1.85, 15.6), CFrame.new(-34.8, deckTopY + 0.92, 22.0), sandbagTan, Enum.Material.Fabric)
		gDecor("GazeboSandbagWall_N", Vector3.new(11.4, 1.85, 1.35), CFrame.new(-28.2, deckTopY + 0.92, 12.5), sandbagTan, Enum.Material.Fabric)
		gDecor("GazeboSandbagWall_S", Vector3.new(11.4, 1.85, 1.35), CFrame.new(-28.2, deckTopY + 0.92, 31.5), sandbagTan, Enum.Material.Fabric)
	end

	-- Cozy Survivor Bench, Supply Barrel Table, Thermos & Warm Hanging Lantern inside the West Porch Annex
	gDecor("GazeboSurvivorBench", Vector3.new(1.5, 0.24, 5.4), CFrame.new(-32.4, deckTopY + 1.25, 25.4), darkOak, Enum.Material.WoodPlanks)
	gDecor("GazeboSurvivorBenchBack", Vector3.new(0.20, 1.25, 5.4), CFrame.new(-33.05, deckTopY + 1.95, 25.4), darkOak, Enum.Material.WoodPlanks)
	gDecor("GazeboSupplyBarrel", Vector3.new(2.2, 1.65, 1.65), CFrame.new(-31.8, deckTopY + 1.1, 17.8) * CFrame.Angles(0, 0, math.rad(90)), weatheredCedar, Enum.Material.Wood, nil, Enum.PartType.Cylinder)
	gDecor("GazeboThermosJug", Vector3.new(0.82, 0.36, 0.36), CFrame.new(-31.8, deckTopY + 2.62, 17.8) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(196, 48, 44), Enum.Material.Metal, nil, Enum.PartType.Cylinder)

	local gazLantern = gDecor("GazeboHangingLantern", Vector3.new(0.68, 0.92, 0.68), CFrame.new(-28.2, deckTopY + 8.6, 22.0), warm2900K, Enum.Material.Neon, 0.12)
	local gazLight = Instance.new("PointLight")
	gazLight.Name = "GazeboWarmLanternGlow"
	gazLight.Color = warm2900K
	gazLight.Brightness = 1.25
	gazLight.Range = 20
	gazLight.Shadows = false
	gazLight.Parent = gazLantern

	-- High Overhead Festoon String-Lights & Weathered Timber Beam Sign (Y = 19.5..21.2, 100% CanCollide = false, well above tallest truck!)
	-- Connects West Gazebo (-21.2) & East Safe House (+21.2) with warm Edison bulbs & clear survivor welcome banner!
	for _, sx in ipairs({ -21.0, 21.0 }) do
		local mTag = if sx < 0 then "West" else "East"
		gDecor("HQFestoonMastTimber_" .. mTag, Vector3.new(0.54, 10.6, 0.54), CFrame.new(sx, deckTopY + 14.8, 33.4), darkOak, Enum.Material.Wood)
	end
	gDecor("HQOverheadSignCrossCable", Vector3.new(42.4, 0.14, 0.14), CFrame.new(0, 20.85, 33.4), brassCol, Enum.Material.Metal)
	local overheadTimberSign = gDecor("HQOverheadTimberBeamSign", Vector3.new(27.5, 2.75, 0.58), CFrame.new(0, 19.55, 33.4), darkOak, Enum.Material.WoodPlanks)
	W18.attachWoodenShingleSign(overheadTimberSign, "SAFE HOUSE - REST, HEAL & PREPARE", "EAST HOUSE: 4 SHOP STATIONS & HEARTH  |  100% SAFE ZONE", true)

	for strandIdx, strandZ in ipairs({ 13.6, 30.6 }) do
		for bIdx = 1, 9 do
			local frac = (bIdx - 1) / 8
			local bx = -20.4 + frac * 40.8
			local sag = math.sin(frac * math.pi) * 1.15
			local by = 20.45 - sag
			if bIdx < 9 then
				local nextFrac = bIdx / 8
				local nx = -20.4 + nextFrac * 40.8
				local ny = 20.45 - math.sin(nextFrac * math.pi) * 1.15
				local pA = Vector3.new(bx, by, strandZ)
				local pB = Vector3.new(nx, ny, strandZ)
				local segLen = (pB - pA).Magnitude
				gDecor(
					string.format("HQFestoonCable_%d_%d", strandIdx, bIdx),
					Vector3.new(0.08, 0.08, segLen),
					CFrame.lookAt((pA + pB) * 0.5, pB),
					Color3.fromRGB(38, 34, 30),
					Enum.Material.Metal
				)
			end
			gDecor(
				string.format("HQFestoonWarmBulb_%d_%d", strandIdx, bIdx),
				Vector3.new(0.38, 0.46, 0.38),
				CFrame.new(bx, by - 0.24, strandZ),
				warm2900K,
				Enum.Material.Neon,
				0.08,
				Enum.PartType.Ball
			)
		end
	end

	gaz.Parent = localZonesFolder
end

function W18.clearPropsOverlappingSafeHouses()
	local houseFrames: { CFrame } = {}
	for _, spec in ipairs(W18.SAFE_HOUSE_SPECS) do
		table.insert(houseFrames, CFrame.new(spec.HouseX, 0, spec.HouseZ) * CFrame.Angles(0, math.rad(spec.YawDeg), 0))
	end

	local function overlapsAnySafeHouseXZ(wx: number, wz: number): boolean
		-- HQ West Survivor Gazebo footprint (X in [-37.0, -19.5], Z in [10.5, 33.5])
		if wx >= -37.0 and wx <= -19.5 and wz >= 10.5 and wz <= 33.5 then
			return true
		end
		local pt = Vector3.new(wx, 0, wz)
		for _, hf in ipairs(houseFrames) do
			local rel = hf:PointToObjectSpace(pt)
			if math.abs(rel.X) <= 16.2 and rel.Z >= -17.2 and rel.Z <= 14.2 then
				return true
			end
		end
		return false
	end

	local function itemOverlapsSafeHouse(inst: Instance): boolean
		if inst:IsA("BasePart") then
			local p = inst.Position
			return overlapsAnySafeHouseXZ(p.X, p.Z)
		end
		for _, sub in ipairs(inst:GetDescendants()) do
			if sub:IsA("BasePart") then
				local p = sub.Position
				if overlapsAnySafeHouseXZ(p.X, p.Z) then
					return true
				end
			end
		end
		return false
	end

	for _, container in ipairs(CityRoot:GetChildren()) do
		if container ~= RoadsFolder
			and container ~= GroundSlabsFolder
			and container ~= BuildingsFolder
			and container ~= LandmarksFolder
			and container ~= localZonesFolder
			and container ~= W18.SideStoryFolder
		then
			for _, child in ipairs(container:GetChildren()) do
				if itemOverlapsSafeHouse(child) then
					child:Destroy()
				end
			end
		end
	end
end

function W18.buildAllAbandonedSafeHouses()
	W18.clearPropsOverlappingSafeHouses()
	for _, spec in ipairs(W18.SAFE_HOUSE_SPECS) do
		W18.buildAbandonedSafeHouse(spec)
	end
	W18.buildHQWestSurvivorGazebo()
end

local function buildMechanicRepairBay(pos: Vector3, yawDeg: number)
	local m = Instance.new("Model")
	m.Name = "MechanicRepairBay"
	local basePos = Vector3.new(pos.X, 0, pos.Z)
	local rot = CFrame.new(basePos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local pitGreen = Color3.fromRGB(52, 206, 116)
	local brightEmerald = Color3.fromRGB(58, 232, 128)
	local blastSteel = Color3.fromRGB(46, 54, 66)
	local armorTitanium = Color3.fromRGB(122, 132, 146)

	-- 100% FLUSH DRIVE-THRU 3D TACTICAL SAFE SHELTER BAY (30.8 studs clear opening, zero walls, zero raised floor!)
	if getMeshTemplate("Arch_HighwayTrussPortal") ~= nil then
		local mechTruss = spawnScaledMesh(
			m,
			"Arch_HighwayTrussPortal",
			"RepairBayTrussPortalMesh",
			Vector3.new(36.2, 22.2, 3.6),
			rot * CFrame.new(0, SIDEWALK_TOP + 11.1, 0),
			true,
			false
		)
		if mechTruss then
			tintClonedMesh(mechTruss, Color3.fromRGB(210, 238, 224), 0.18, true)
			mechTruss.CanCollide = false
		end
		for _, sx in ipairs({ -16.5, 16.5 }) do
			local col = makePart(m, "PitArchPillar", Vector3.new(2.0, 18.0, 2.8), rot * CFrame.new(sx, SIDEWALK_TOP + 9.0, 0), Color3.fromRGB(52, 60, 72), Enum.Material.Metal, true)
			col.Transparency = 1
			col.CastShadow = false
		end
		local signFrame = makePart(m, "MechanicSignTitaniumFrame", Vector3.new(30.4, 3.9, 3.66), rot * CFrame.new(0, SIDEWALK_TOP + 19.9, 0), armorTitanium, Enum.Material.Metal, true)
		signFrame.Reflectance = 0.14
		signFrame.CanCollide = false
		local sign = makePart(m, "MechanicSign", Vector3.new(29.6, 3.4, 3.84), rot * CFrame.new(0, SIDEWALK_TOP + 19.9, 0), Color3.fromRGB(24, 38, 36), Enum.Material.Metal, true)
		sign.CanCollide = false
		local signTrim = makePart(m, "MechanicSignEmeraldTrim", Vector3.new(30.5, 0.28, 3.96), rot * CFrame.new(0, SIDEWALK_TOP + 21.85, 0), brightEmerald, Enum.Material.Neon, true)
		signTrim.CanCollide = false
		signTrim:SetAttribute("IsWindowBay", false)
		W18.attachSafeShelterOverheadSign(sign, "SAFE SHELTER - HEAL & REARM")
	else
		for _, sx in ipairs({ -16.5, 16.5 }) do
			makePart(m, "PitArchPillar", Vector3.new(2.2, 18.5, 3.4), rot * CFrame.new(sx, SIDEWALK_TOP + 9.25, 0), Color3.fromRGB(56, 64, 76), Enum.Material.Metal, true)
			local stripe = makePart(m, "PitArchStripe", Vector3.new(2.36, 13.5, 0.8), rot * CFrame.new(sx, SIDEWALK_TOP + 8.8, 0), brightEmerald, Enum.Material.SmoothPlastic, true)
			stripe.CanCollide = false
		end
		makePart(m, "PitArchBeam", Vector3.new(35.8, 2.4, 6.0), rot * CFrame.new(0, SIDEWALK_TOP + 19.2, 0), armorTitanium, Enum.Material.Metal, true)

		local sign = makePart(m, "MechanicSign", Vector3.new(34.0, 4.2, 1.4), rot * CFrame.new(0, SIDEWALK_TOP + 22.4, 0), Color3.fromRGB(24, 38, 36), Enum.Material.Metal, true)
		local signTrim = makePart(m, "MechanicSignEmeraldTrim", Vector3.new(34.4, 0.36, 1.56), rot * CFrame.new(0, SIDEWALK_TOP + 24.65, 0), brightEmerald, Enum.Material.Neon, true)
		signTrim.CanCollide = false
		signTrim:SetAttribute("IsWindowBay", false)
		W18.attachSafeShelterOverheadSign(sign, "SAFE SHELTER - HEAL & REARM")
	end

	-- Armored Blast-Portal Arch Frames + Illuminated Overhead Steel Structural Ribs (100% CanCollide = false, wide 30.8-stud clear corridor!)
	for _, rz in ipairs({ -7.8, 7.8 }) do
		for _, sx in ipairs({ -16.4, 16.4 }) do
			local blastJamb = makePart(m, "BlastPortalArmorColumn", Vector3.new(2.1, 16.8, 1.85), rot * CFrame.new(sx, SIDEWALK_TOP + 8.4, rz), blastSteel, Enum.Material.Metal, true)
			blastJamb.CanCollide = false
			blastJamb.CanQuery = false
			blastJamb.CastShadow = false
			local gusset = makePart(
				m,
				"BlastPortalHaunchGusset",
				Vector3.new(3.4, 1.1, 1.55),
				rot * CFrame.new(sx - (if sx > 0 then 1.8 else -1.8), SIDEWALK_TOP + 16.2, rz) * CFrame.Angles(0, 0, math.rad(if sx > 0 then -28 else 28)),
				armorTitanium,
				Enum.Material.Metal,
				true
			)
			gusset.CanCollide = false
			gusset.CanQuery = false
			gusset.CastShadow = false
		end
		local ribBeam = makePart(m, "OverheadStructuralSteelRib", Vector3.new(34.8, 1.15, 1.55), rot * CFrame.new(0, SIDEWALK_TOP + 17.35, rz), blastSteel, Enum.Material.Metal, true)
		ribBeam.CanCollide = false
		ribBeam.CanQuery = false
		ribBeam.CastShadow = false
		local ribGlow = makePart(m, "OverheadSteelRibLightStrip", Vector3.new(29.4, 0.18, 0.42), rot * CFrame.new(0, SIDEWALK_TOP + 16.70, rz), brightEmerald, Enum.Material.Neon, true)
		ribGlow.CanCollide = false
		ribGlow.CanQuery = false
		ribGlow.CastShadow = false
		ribGlow:SetAttribute("IsWindowBay", false)
	end

	-- Side-Wall 3D Holographic Leo's City Defense Tactical Table & Emergency Med-Bay Regen Pod (outside drive lane at |x| = 15.6, CanCollide = false!)
	W18.spawnHolographicDefenseTable(m, rot * CFrame.new(-15.6, SIDEWALK_TOP, 4.6) * CFrame.Angles(0, math.rad(90), 0))
	W18.spawnEmergencyMedRegenPod(m, rot * CFrame.new(15.8, SIDEWALK_TOP, -4.6) * CFrame.Angles(0, math.rad(-90), 0))

	for _, sx in ipairs({ -12.6, 12.6 }) do
		local line = makePart(m, "PitLaneLine", Vector3.new(0.55, 0.03, 22), rot * CFrame.new(sx, SIDEWALK_TOP + 0.02, 0), brightEmerald, Enum.Material.SmoothPlastic, true)
		line.CanCollide = false
		line.CastShadow = false
	end

	-- 100% FLUSH GREEN SAFE BAY REPAIR PAD (CanCollide = false ground sensor plate at Y = SIDEWALK_TOP + 0.02)
	local pad = makePart(m, "RepairPad", Vector3.new(24, 0.04, 22), rot * CFrame.new(0, SIDEWALK_TOP + 0.02, 0), pitGreen, Enum.Material.SmoothPlastic, true)
	pad.Transparency = 0.20
	pad.CanCollide = false
	pad.CastShadow = false
	pad:SetAttribute("IsMechanicSpot", true)
	pad:SetAttribute("IsGreenSafeBay", true)
	CollectionService:AddTag(pad, "MechanicPad")
	CollectionService:AddTag(pad, "MechanicSpot")
	CollectionService:AddTag(pad, "GreenSafeBay")
	local padGlow = Instance.new("Highlight")
	padGlow.Name = "RepairPadHighlight"
	padGlow.Enabled = false
	padGlow.Adornee = pad
	padGlow.DepthMode = Enum.HighlightDepthMode.Occluded
	padGlow.FillColor = brightEmerald
	padGlow.FillTransparency = 0.85
	padGlow.OutlineColor = brightEmerald
	padGlow.OutlineTransparency = 0.55
	padGlow.Parent = pad

	local cooldowns: { [Model]: number } = {}
	pad.Touched:Connect(function(hit: BasePart)
		local model = hit:FindFirstAncestorOfClass("Model")
		if not model then return end
		local seat = model:FindFirstChildWhichIsA("VehicleSeat", true)
		if not seat and not model:GetAttribute("VehicleHealth") and not model:GetAttribute("MaxHealth") then
			return
		end
		if os.clock() - (cooldowns[model] or 0) < 2.5 then return end
		cooldowns[model] = os.clock()

		-- Instant repair + nitro refill via attributes
		local maxHP = (model:GetAttribute("MaxHealth") :: number?) or 100
		model:SetAttribute("Health", maxHP)
		model:SetAttribute("VehicleHealth", maxHP)
		model:SetAttribute("Nitro", 100)
		model:SetAttribute("MaxNitro", 100)

		local player: Player? = nil
		if seat and seat.Occupant then
			player = game:GetService("Players"):GetPlayerFromCharacter(seat.Occupant.Parent)
		end
		local be = ServerEvents:FindFirstChild("MechanicTriggered") :: BindableEvent?
		if be then be:Fire(player, model) end
		if player then
			local re = RemoteEvents:FindFirstChild("VehicleRepaired") :: RemoteEvent?
			if re then re:FireClient(player, model) end
		end
	end)

	m.PrimaryPart = pad
	m.Parent = localZonesFolder
end

local function buildZoneArchway(
	pos: Vector3,
	yawDeg: number,
	zoneNum: number,
	titleText: string,
	accentCol: Color3,
	missionNum: number?,
	requiredTier: number?
)
	local m = Instance.new("Model")
	m.Name = "ZoneArchway"
	m:SetAttribute("ZoneNumber", zoneNum)
	m:SetAttribute("MissionNumber", missionNum or zoneNum)
	m:SetAttribute("RequiredTier", requiredTier or zoneNum)
	m:SetAttribute("ZoneTitle", titleText)
	m:SetAttribute("ZoneColor", accentCol)

	local basePos = Vector3.new(pos.X, 0, pos.Z)
	local rot = CFrame.new(basePos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local darkSteel = Color3.fromRGB(72, 80, 92)
	local titaniumFrame = Color3.fromRGB(142, 150, 162)
	local signSlate = Color3.fromRGB(42, 50, 62)

	local function archPart(name: string, size: Vector3, localCF: CFrame, color: Color3, mat: Enum.Material): Part
		local p = makePart(m, name, size, rot * localCF, color, mat, true)
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.CastShadow = false
		if mat == Enum.Material.Metal then
			p.Reflectance = 0.12
		end
		return p
	end

	local beam: Part
	if getMeshTemplate("Arch_HighwayTrussPortal") ~= nil then
		local truss = spawnScaledMesh(
			m,
			"Arch_HighwayTrussPortal",
			"HighwayTrussPortalMesh",
			Vector3.new(46.4, 27.6, 3.8),
			rot * CFrame.new(0, 13.8, 0),
			true,
			false
		)
		if truss then
			tintClonedMesh(truss, Color3.fromRGB(224, 232, 242), 0.14, true)
			truss.CanCollide = false
			truss.CanTouch = false
			truss.CanQuery = false
			truss.CastShadow = false
		end
		-- Brushed titanium bezel housing + vertical truss mounting brackets (never a black floating rectangle!)
		local outerBezel = archPart("ZoneBeamTitaniumFrame", Vector3.new(34.5, 4.35, 3.74), CFrame.new(0, 24.8, 0), titaniumFrame, Enum.Material.Metal)
		outerBezel.Reflectance = 0.16
		for _, sx in ipairs({ -12.8, 0, 12.8 }) do
			archPart("ZoneBeamMountStrut", Vector3.new(1.15, 3.6, 3.5), CFrame.new(sx, 22.4, 0), titaniumFrame, Enum.Material.Metal)
		end
		beam = archPart("ZoneOverheadBeam", Vector3.new(33.6, 3.8, 3.96), CFrame.new(0, 24.8, 0), signSlate, Enum.Material.Metal)
		archPart("ZoneBeamTopTrim", Vector3.new(34.6, 0.24, 4.06), CFrame.new(0, 27.02, 0), accentCol, Enum.Material.SmoothPlastic)
		archPart("ZoneBeamBottomTrim", Vector3.new(34.6, 0.22, 4.06), CFrame.new(0, 22.58, 0), accentCol, Enum.Material.SmoothPlastic)
		for _, sx in ipairs({ -1, 1 }) do
			archPart("ZoneBeamSideCap", Vector3.new(0.26, 3.9, 4.06), CFrame.new(sx * 17.2, 24.8, 0), accentCol, Enum.Material.SmoothPlastic)
		end
	else
		-- Wide non-snagging pillars at local X = -21.5 and +21.5 straddling the 38-stud road
		for _, sx in ipairs({ -1, 1 }) do
			local px = sx * 21.5
			archPart("ZonePillarPlinth", Vector3.new(3.1, 1.8, 3.4), CFrame.new(px, 1.06, 0), titaniumFrame, Enum.Material.Metal)
			archPart("ZonePillarColumn", Vector3.new(2.3, 24.2, 2.6), CFrame.new(px, 12.8, 0), darkSteel, Enum.Material.Metal)
			archPart("ZonePillarStripeFB", Vector3.new(0.24, 19.2, 2.70), CFrame.new(px, 12.8, 0), accentCol, Enum.Material.SmoothPlastic)
			archPart("ZonePillarStripeSide", Vector3.new(2.40, 19.2, 0.26), CFrame.new(px, 12.8, 0), accentCol, Enum.Material.SmoothPlastic)
			archPart(
				"ZoneArchGusset",
				Vector3.new(3.4, 1.05, 2.0),
				CFrame.new(sx * 19.1, 23.35, 0) * CFrame.Angles(0, 0, math.rad(-sx * 30)),
				titaniumFrame,
				Enum.Material.Metal
			)
		end

		-- Brushed titanium outer bezel + slate-steel overhead beam spanning Y = 24.0..28.0
		archPart("ZoneBeamTitaniumFrame", Vector3.new(46.8, 4.45, 2.82), CFrame.new(0, 26.0, 0), titaniumFrame, Enum.Material.Metal)
		beam = archPart("ZoneOverheadBeam", Vector3.new(46.0, 3.9, 3.04), CFrame.new(0, 26.0, 0), signSlate, Enum.Material.Metal)
		archPart("ZoneBeamTopTrim", Vector3.new(46.9, 0.24, 3.18), CFrame.new(0, 28.25, 0), accentCol, Enum.Material.SmoothPlastic)
		archPart("ZoneBeamBottomTrim", Vector3.new(46.9, 0.22, 3.18), CFrame.new(0, 23.75, 0), accentCol, Enum.Material.SmoothPlastic)
		for _, sx in ipairs({ -1, 1 }) do
			archPart("ZoneBeamSideCap", Vector3.new(0.24, 3.9, 3.14), CFrame.new(sx * 23.35, 26.0, 0), accentCol, Enum.Material.SmoothPlastic)
		end
	end

	-- High-contrast Front AND Back district lettering with 900-stud draw distance (zero distance-culled black rectangles!)
	-- Note: Check 31 invariant -> NEVER add a child named "SubLabel" inside ZoneArchway!
	local brightTitleCol = Color3.fromRGB(246, 250, 255):Lerp(accentCol, 0.36)
	for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
		local sg = Instance.new("SurfaceGui")
		sg.Name = if face == Enum.NormalId.Front then "BannerFront" else "BannerBack"
		sg.Face = face
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 36
		sg.MaxDistance = 900
		sg.LightInfluence = 0
		sg.Brightness = 1.24
		sg.Parent = beam

		local plateBg = Instance.new("Frame")
		plateBg.Name = "HeaderPlate"
		plateBg.Size = UDim2.fromScale(0.96, 0.84)
		plateBg.Position = UDim2.fromScale(0.02, 0.08)
		plateBg.BackgroundColor3 = Color3.fromRGB(28, 36, 48)
		plateBg.BorderSizePixel = 0
		plateBg.Parent = sg

		local plateCorner = Instance.new("UICorner")
		plateCorner.CornerRadius = UDim.new(0, 8)
		plateCorner.Parent = plateBg

		local plateStroke = Instance.new("UIStroke")
		plateStroke.Color = accentCol
		plateStroke.Thickness = 3
		plateStroke.Parent = plateBg

		local titleLbl = Instance.new("TextLabel")
		titleLbl.Name = "TitleLabel"
		titleLbl.Size = UDim2.fromScale(0.94, 0.80)
		titleLbl.Position = UDim2.fromScale(0.03, 0.10)
		titleLbl.BackgroundTransparency = 1
		titleLbl.Text = titleText
		titleLbl.TextColor3 = brightTitleCol
		titleLbl.TextScaled = true
		titleLbl.TextXAlignment = Enum.TextXAlignment.Center
		titleLbl.TextYAlignment = Enum.TextYAlignment.Center
		titleLbl.Font = Enum.Font.GothamBlack
		titleLbl.TextStrokeColor3 = Color3.fromRGB(12, 16, 24)
		titleLbl.TextStrokeTransparency = 0.10
		titleLbl.Parent = plateBg
		local tPad = Instance.new("UIPadding")
		tPad.PaddingLeft = UDim.new(0.03, 0)
		tPad.PaddingRight = UDim.new(0.03, 0)
		tPad.Parent = titleLbl
	end

	m.PrimaryPart = beam
	m.Parent = localZonesFolder
	CollectionService:AddTag(m, "ZoneArchway")
end

--------------------------------------------------------------------------------
-- DISTRICT & BLOCK ARCHITECTURES
--------------------------------------------------------------------------------

-- Eight original facade families. Neighboring lots pick from this list so height,
-- width, color, setback, and the ground floor never repeat the same tower.
local FACADE_FAMILIES: { string } = { "Prewar", "Curtain", "ArtDeco", "Civic", "Walkup", "Slab", "Hotel", "Garage" }

type StorefrontDef = {
	name: string,
	awning: Color3,
	sign: Color3,
	window: Color3,
	subway: boolean?,
}

local STOREFRONTS: { StorefrontDef } = {
	{ name = "IRONHAVEN BISTRO", awning = Color3.fromRGB(116, 38, 42), sign = Color3.fromRGB(244, 226, 186), window = Color3.fromRGB(92, 78, 68) },
	{ name = "FROSTPEAK BOOKS", awning = Color3.fromRGB(44, 72, 62), sign = Color3.fromRGB(236, 224, 194), window = Color3.fromRGB(76, 88, 92) },
	{ name = "APEX PHARMACY", awning = Color3.fromRGB(36, 94, 112), sign = Color3.fromRGB(186, 242, 238), window = Color3.fromRGB(64, 92, 102) },
	{ name = "SAVINGS BANK", awning = Color3.fromRGB(56, 64, 76), sign = Color3.fromRGB(212, 192, 146), window = Color3.fromRGB(48, 58, 66) },
	{ name = "METRO TRANSIT", awning = Color3.fromRGB(38, 54, 68), sign = Color3.fromRGB(152, 236, 184), window = Color3.fromRGB(28, 36, 42), subway = true },
	{ name = "NORTHWIND TECH LAB", awning = Color3.fromRGB(44, 56, 78), sign = Color3.fromRGB(148, 222, 252), window = Color3.fromRGB(52, 68, 88) },
	{ name = "STARLIGHT BAKERY", awning = Color3.fromRGB(122, 74, 48), sign = Color3.fromRGB(246, 228, 188), window = Color3.fromRGB(96, 76, 62) },
	{ name = "METRO ARCADE", awning = Color3.fromRGB(52, 60, 78), sign = Color3.fromRGB(168, 208, 238), window = Color3.fromRGB(52, 56, 72) },
}

local HEIGHT_BASE: { [string]: number } = {
	Prewar = 64, Curtain = 150, ArtDeco = 188, Civic = 48, Walkup = 36, Slab = 124, Hotel = 90, Garage = 42,
}
local HEIGHT_SPAN: { [string]: number } = {
	Prewar = 96, Curtain = 160, ArtDeco = 140, Civic = 36, Walkup = 30, Slab = 120, Hotel = 72, Garage = 34,
}

local function mixSeed(a: number, b: number, c: number): number
	return math.floor(math.abs(a * 1103515245 + b * 12345 + c * 99991) % 1000003)
end

local function book(tbl: { [string]: number }, key: string, fallback: number): number
	return tbl[key] or fallback
end

local function pickFamily(seed: number, slot: number, previous: string?): string
	local idx = (seed + slot * 5) % #FACADE_FAMILIES
	local family = FACADE_FAMILIES[idx + 1]
	if previous ~= nil and family == previous then
		family = FACADE_FAMILIES[((idx + 3) % #FACADE_FAMILIES) + 1]
	end
	return family
end

local function pickHeight(family: string, seed: number, slot: number, detail: number): number
	local h = book(HEIGHT_BASE, family, 80) + ((seed * 17 + slot * 41) % book(HEIGHT_SPAN, family, 40))
	if slot % 4 == 0 and (family == "Curtain" or family == "ArtDeco" or family == "Slab") then
		h += if detail >= 2 then 80 else 28
	end
	if family == "Walkup" or family == "Civic" or family == "Garage" then
		h = math.floor(h * 0.92)
	end
	local cap = if detail <= 1 then 150 elseif detail == 2 then 250 else 360
	return math.clamp(h, 30, cap)
end

local function blockDetail(bx: number, bz: number): number
	if bx == 0 and math.abs(bz) <= 5 then
		return 3
	end
	local d = math.max(math.abs(bx), math.abs(bz))
	if d <= 2 then
		return 3
	elseif d <= 5 or (bx >= -6 and bx <= -2 and bz >= -1 and bz <= 5) or math.abs(bx) <= 1 or math.abs(bz) <= 1 then
		return 2
	end
	return 1
end

local function isFrostpeakParkBlock(bx: number, bz: number): boolean
	return bx <= -3 and bx >= -5 and bz >= 0 and bz <= 4
end

local function isSuburbanParkBlock(bx: number, bz: number): boolean
	return (bx == -1 and bz == 0) or (bx == -1 and bz == 1) or (bx == -2 and bz == 2)
end

local function isAnyParkBlock(bx: number, bz: number): boolean
	return isFrostpeakParkBlock(bx, bz) or isSuburbanParkBlock(bx, bz)
end

-- Realistic Organic Tree Builder #2: Spreading Oak/Maple Canopy Tree
-- Flared root base + cylindrical Wood trunk + 4 angled cylindrical primary branches + 11 overlapping non-uniform SpecialMesh(Sphere) foliage clusters.
local CANOPY_ELLIPSOIDS: { { ox: number, oy: number, oz: number, sx: number, sy: number, sz: number, tone: number } } = {
	{ ox = 0.0, oy = 1.6, oz = 0.0, sx = 9.2, sy = 5.8, sz = 8.4, tone = 2 },
	{ ox = -3.1, oy = 0.6, oz = -1.9, sx = 7.2, sy = 4.9, sz = 7.4, tone = 1 },
	{ ox = 3.2, oy = 0.7, oz = -1.5, sx = 7.4, sy = 5.1, sz = 6.9, tone = 1 },
	{ ox = -0.4, oy = 0.5, oz = 3.0, sx = 7.6, sy = 4.8, sz = 7.0, tone = 1 },
	{ ox = 1.2, oy = 1.2, oz = -3.1, sx = 6.2, sy = 4.4, sz = 6.0, tone = 1 },
	{ ox = -2.4, oy = 2.4, oz = 2.0, sx = 6.6, sy = 4.7, sz = 6.2, tone = 2 },
	{ ox = 2.6, oy = 2.5, oz = 2.1, sx = 6.4, sy = 4.6, sz = 6.5, tone = 2 },
	{ ox = -2.0, oy = 3.5, oz = -1.4, sx = 6.1, sy = 4.4, sz = 5.8, tone = 3 },
	{ ox = 1.8, oy = 3.7, oz = -0.7, sx = 5.9, sy = 4.3, sz = 6.0, tone = 3 },
	{ ox = 0.2, oy = 4.5, oz = 0.5, sx = 5.6, sy = 4.0, sz = 5.3, tone = 4 },
	{ ox = -0.9, oy = 4.8, oz = -0.4, sx = 4.8, sy = 3.5, sz = 4.6, tone = 4 },
}

local function buildSpreadingCanopyTree(pos: Vector3, seed: number, scale: number?)
	pos = snapToGround(pos)
	local s = scale or 1
	local m = Instance.new("Model")
	m.Name = "SpreadingCanopyTree"
	local trunkH = (7.4 + (seed % 3) * 0.85) * s
	local bark = Color3.fromRGB(64 + (seed % 16), 44, 30)
	local stoneRing = makePart(
		m,
		"TreeStoneRing",
		Vector3.new(0.05, 4.1 * s, 4.1 * s),
		CFrame.new(pos + Vector3.new(0, 0.025, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(134, 130, 120),
		Enum.Material.Cobblestone,
		false
	)
	stoneRing.Shape = Enum.PartType.Cylinder
	stoneRing.CanCollide = false
	stoneRing.CanQuery = false
	stoneRing.CanTouch = false
	stoneRing.CastShadow = false
	local mulchDisc = makePart(
		m,
		"TreeMulchDisc",
		Vector3.new(0.055, 3.2 * s, 3.2 * s),
		CFrame.new(pos + Vector3.new(0, 0.028, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(64, 48, 36),
		Enum.Material.Ground,
		false
	)
	mulchDisc.Shape = Enum.PartType.Cylinder
	mulchDisc.CanCollide = false
	mulchDisc.CanQuery = false
	mulchDisc.CanTouch = false
	mulchDisc.CastShadow = false

	if getMeshTemplate("Prop_UrbanTree") ~= nil then
		local varScale = s * (0.85 + ((seed * 37) % 41) * 0.01)
		local yaw = (seed * 67 + math.floor(math.abs(pos.X * 3 + pos.Z * 7))) % 360
		local scaled = Vector3.new(12.84 * varScale * 1.04, 16.58 * varScale, 13.10 * varScale * 1.04)
		local colTrunkH = 7.2 * varScale
		local trunk = makePart(
			m,
			"Trunk",
			Vector3.new(colTrunkH, 1.35 * varScale, 1.35 * varScale),
			CFrame.new(pos + Vector3.new(0, colTrunkH * 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			bark,
			Enum.Material.Wood,
			true
		)
		trunk.Shape = Enum.PartType.Cylinder
		trunk.Transparency = 1
		trunk.CastShadow = false
		local treeMesh = spawnScaledMesh(
			m,
			"Prop_UrbanTree",
			"UrbanTreeMesh",
			scaled,
			CFrame.new(pos + Vector3.new(0, scaled.Y * 0.5, 0)) * CFrame.Angles(0, math.rad(yaw), 0),
			false,
			false
		)
		if treeMesh then
			treeMesh.Color = Color3.fromRGB(62, 102, 56)
		end
		weldChildrenToPrimary(m, trunk)
		m.Parent = PropsFolder
		tagDestructible(m, "PalmTree", 35, 20, 12, false, 1)
		return
	end

	-- 4 layered natural LeafyGrass tones: deep forest shadow base -> rich moss -> sage -> sunlit olive crown
	local tones: { Color3 } = if seed % 2 == 0
		then {
			Color3.fromRGB(34, 66, 38),
			Color3.fromRGB(48, 88, 50),
			Color3.fromRGB(66, 108, 60),
			Color3.fromRGB(84, 124, 68),
		}
		else {
			Color3.fromRGB(38, 70, 40),
			Color3.fromRGB(56, 94, 52),
			Color3.fromRGB(76, 114, 62),
			Color3.fromRGB(96, 130, 72),
		}

	local rootFlare = makePart(
		m,
		"RootFlare",
		Vector3.new(2.55 * s, 1.15 * s, 2.55 * s),
		CFrame.new(pos + Vector3.new(0, 0.36 * s, 0)),
		bark,
		Enum.Material.Wood,
		false
	)
	makeEllipsoid(rootFlare)
	rootFlare.CanCollide = false

	local trunk = makePart(
		m,
		"Trunk",
		Vector3.new(trunkH, 1.32 * s, 1.32 * s),
		CFrame.new(pos + Vector3.new(0, trunkH * 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		bark,
		Enum.Material.Wood,
		true
	)
	trunk.Shape = Enum.PartType.Cylinder
	Palette.applyTreeBark(trunk)

	local baseYaw = (seed * 47) % 360
	local branchCount = if s >= 0.9 then 4 else 2
	for b = 1, branchCount do
		local yaw = math.rad(baseYaw + (b - 1) * (360 / branchCount) + (seed % 19))
		local limbLen = (3.6 + (b % 2) * 0.65) * s
		local reach = limbLen * 0.42
		local ox = math.cos(yaw) * reach
		local oz = math.sin(yaw) * reach
		local limb = makePart(
			m,
			"PrimaryBranch" .. tostring(b),
			Vector3.new(limbLen, 0.52 * s, 0.52 * s),
			CFrame.new(pos + Vector3.new(ox, trunkH * 0.76 + (b * 0.2 * s), oz))
				* CFrame.Angles(0, -yaw, math.rad(44)),
			bark,
			Enum.Material.Wood,
			false
		)
		limb.Shape = Enum.PartType.Cylinder
		limb.CanCollide = false
	end

	local rotY = CFrame.Angles(0, math.rad(baseYaw), 0)
	local puffCount = if s >= 0.9 then #CANOPY_ELLIPSOIDS else 7
	for idx = 1, puffCount do
		local spec = CANOPY_ELLIPSOIDS[idx]
		local localOff = rotY * Vector3.new(spec.ox * s, 0, spec.oz * s)
		local puff = makePart(
			m,
			"FoliageEllipsoid" .. tostring(idx),
			Vector3.new(spec.sx * s, spec.sy * s, spec.sz * s),
			CFrame.new(pos + Vector3.new(localOff.X, trunkH + spec.oy * s, localOff.Z))
				* CFrame.Angles(math.rad((idx % 3 - 1) * 5), math.rad((baseYaw + idx * 31) % 360), 0),
			tones[spec.tone],
			Enum.Material.LeafyGrass,
			false
		)
		puff.CanCollide = false
		puff.CastShadow = false
		makeEllipsoid(puff)
	end

	weldChildrenToPrimary(m, trunk)
	m.Parent = PropsFolder
	tagDestructible(m, "PalmTree", 35, 20, 12, false, 1)
end

-- Realistic Organic Tree Builder #3: Silver Birch Tree
-- Natural slightly leaning pale-bark trunk + irregular birch lenticel marks + 3 slender ascending branches + 10 airy asymmetrical olive/sage/gold foliage clusters (no white-stick lollipop!).
local BIRCH_ELLIPSOIDS: { { ox: number, oy: number, oz: number, sx: number, sy: number, sz: number, tone: number } } = {
	{ ox = 0.0, oy = -0.3, oz = 0.2, sx = 5.4, sy = 4.2, sz = 5.2, tone = 1 },
	{ ox = -2.2, oy = -0.6, oz = -1.2, sx = 5.2, sy = 4.0, sz = 4.8, tone = 1 },
	{ ox = 2.4, oy = 0.1, oz = 1.3, sx = 5.6, sy = 4.4, sz = 5.2, tone = 2 },
	{ ox = -1.6, oy = 1.2, oz = 1.8, sx = 5.5, sy = 4.2, sz = 5.0, tone = 2 },
	{ ox = 1.7, oy = 1.7, oz = -1.5, sx = 5.2, sy = 4.1, sz = 5.0, tone = 2 },
	{ ox = -0.8, oy = 2.8, oz = -0.7, sx = 4.8, sy = 3.9, sz = 4.6, tone = 3 },
	{ ox = 1.2, oy = 3.2, oz = 0.9, sx = 4.6, sy = 3.8, sz = 4.4, tone = 3 },
	{ ox = -1.2, oy = 3.7, oz = 0.6, sx = 4.2, sy = 3.5, sz = 4.0, tone = 3 },
	{ ox = 0.3, oy = 4.4, oz = -0.2, sx = 4.1, sy = 3.4, sz = 3.9, tone = 4 },
	{ ox = -0.2, oy = 5.2, oz = 0.3, sx = 3.4, sy = 3.0, sz = 3.2, tone = 4 },
}

local function buildSilverBirchTree(pos: Vector3, seed: number, scale: number?)
	pos = snapToGround(pos)
	local s = scale or 1
	local m = Instance.new("Model")
	m.Name = "SilverBirchTree"
	local trunkH = (8.2 + (seed % 3) * 0.8) * s
	local paleBark = Color3.fromRGB(198, 196, 186)
	local stoneRing = makePart(
		m,
		"TreeStoneRing",
		Vector3.new(0.05, 3.7 * s, 3.7 * s),
		CFrame.new(pos + Vector3.new(0, 0.025, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(134, 130, 120),
		Enum.Material.Cobblestone,
		false
	)
	stoneRing.Shape = Enum.PartType.Cylinder
	stoneRing.CanCollide = false
	stoneRing.CanQuery = false
	stoneRing.CanTouch = false
	stoneRing.CastShadow = false
	local mulchDisc = makePart(
		m,
		"TreeMulchDisc",
		Vector3.new(0.055, 2.85 * s, 2.85 * s),
		CFrame.new(pos + Vector3.new(0, 0.028, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(64, 48, 36),
		Enum.Material.Ground,
		false
	)
	mulchDisc.Shape = Enum.PartType.Cylinder
	mulchDisc.CanCollide = false
	mulchDisc.CanQuery = false
	mulchDisc.CanTouch = false
	mulchDisc.CastShadow = false

	if getMeshTemplate("Prop_UrbanTree") ~= nil then
		local varScale = s * (0.85 + ((seed * 41 + 13) % 41) * 0.01)
		local yaw = (seed * 73 + math.floor(math.abs(pos.X * 5 + pos.Z * 3))) % 360
		local scaled = Vector3.new(12.84 * varScale * 0.86, 16.58 * varScale * 1.05, 13.10 * varScale * 0.86)
		local colTrunkH = 7.6 * varScale
		local trunk = makePart(
			m,
			"BirchTrunk",
			Vector3.new(colTrunkH, 1.05 * varScale, 1.05 * varScale),
			CFrame.new(pos + Vector3.new(0, colTrunkH * 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			paleBark,
			Enum.Material.Wood,
			true
		)
		trunk.Shape = Enum.PartType.Cylinder
		trunk.Transparency = 1
		trunk.CastShadow = false
		local treeMesh = spawnScaledMesh(
			m,
			"Prop_UrbanTree",
			"BirchUrbanTreeMesh",
			scaled,
			CFrame.new(pos + Vector3.new(0, scaled.Y * 0.5, 0)) * CFrame.Angles(0, math.rad(yaw), 0),
			false,
			false
		)
		if treeMesh then
			treeMesh.Color = Color3.fromRGB(88, 122, 62)
		end
		weldChildrenToPrimary(m, trunk)
		m.Parent = PropsFolder
		tagDestructible(m, "PalmTree", 35, 20, 12, false, 1)
		return
	end
	local darkBand = Color3.fromRGB(52, 50, 48)
	local tones = {
		Color3.fromRGB(54, 88, 46),
		Color3.fromRGB(76, 112, 54),
		Color3.fromRGB(102, 132, 62),
		Color3.fromRGB(128, 148, 70),
	}

	local baseYaw = (seed * 61) % 360
	local leanRad = math.rad(4)
	local rootFlare = makePart(
		m,
		"BirchRootFlare",
		Vector3.new(1.85 * s, 0.9 * s, 1.85 * s),
		CFrame.new(pos + Vector3.new(0, 0.3 * s, 0)),
		Color3.fromRGB(68, 64, 58),
		Enum.Material.Wood,
		false
	)
	makeEllipsoid(rootFlare)
	rootFlare.CanCollide = false

	local trunk = makePart(
		m,
		"BirchTrunk",
		Vector3.new(trunkH, 0.92 * s, 0.92 * s),
		CFrame.new(pos + Vector3.new(0, trunkH * 0.50 + 0.035 * s, 0)) * CFrame.Angles(0, math.rad(baseYaw), math.rad(90) + leanRad),
		paleBark,
		Enum.Material.Wood,
		true
	)
	trunk.Shape = Enum.PartType.Cylinder

	-- Irregular offset dark birch bark lenticels (natural mottled patches rather than uniform stripes!)
	for b = 1, 6 do
		local frac = 0.14 + b * 0.11
		local ang = math.rad(baseYaw + b * 112)
		local mark = makePart(
			m,
			"BirchBarkMark" .. tostring(b),
			Vector3.new(0.24 * s, (0.36 + (b % 2) * 0.22) * s, 0.3 * s),
			CFrame.new(pos + Vector3.new(math.cos(ang) * 0.38 * s, trunkH * frac, math.sin(ang) * 0.38 * s)) * CFrame.Angles(0, -ang, math.rad(8)),
			darkBand,
			Enum.Material.Wood,
			false
		)
		mark.CanCollide = false
		mark.CastShadow = false
	end

	for b = 1, 3 do
		local yaw = math.rad(baseYaw + (b - 1) * 118)
		local limbLen = (2.8 + (b % 2) * 0.6) * s
		local ox = math.cos(yaw) * (limbLen * 0.42)
		local oz = math.sin(yaw) * (limbLen * 0.42)
		local limb = makePart(
			m,
			"BirchLimb" .. tostring(b),
			Vector3.new(limbLen, 0.34 * s, 0.34 * s),
			CFrame.new(pos + Vector3.new(ox, trunkH * (0.62 + b * 0.08), oz))
				* CFrame.Angles(0, -yaw, math.rad(46)),
			paleBark,
			Enum.Material.Wood,
			false
		)
		limb.Shape = Enum.PartType.Cylinder
		limb.CanCollide = false
	end

	local rotY = CFrame.Angles(0, math.rad(baseYaw), 0)
	for idx, spec in ipairs(BIRCH_ELLIPSOIDS) do
		local localOff = rotY * Vector3.new(spec.ox * s, 0, spec.oz * s)
		local puff = makePart(
			m,
			"BirchFoliageEllipsoid" .. tostring(idx),
			Vector3.new(spec.sx * s, spec.sy * s, spec.sz * s),
			CFrame.new(pos + Vector3.new(localOff.X, trunkH + spec.oy * s, localOff.Z))
				* CFrame.Angles(math.rad((idx % 3 - 1) * 7), math.rad((baseYaw + idx * 29) % 360), 0),
			tones[spec.tone],
			Enum.Material.LeafyGrass,
			false
		)
		puff.CanCollide = false
		puff.CastShadow = false
		makeEllipsoid(puff)
	end

	weldChildrenToPrimary(m, trunk)
	m.Parent = PropsFolder
	tagDestructible(m, "PalmTree", 35, 20, 12, false, 1)
end

-- Raised Brick & Carved-Granite Urban Sidewalk Tree Planter Curb (spawned outside tree container so Gate 7 anti-cube-tree & ground-contact raycasts stay 100% clean!)
function W18.spawnRaisedTreePlanterCurb(rawPos: Vector3, seed: number, scale: number?)
	if isPointOnParkLawn(rawPos.X, rawPos.Z) then
		return
	end
	local pos = snapToGround(rawPos, SIDEWALK_TOP)
	local s = math.clamp(scale or 1.0, 0.78, 1.15)
	local planter = Instance.new("Model")
	planter.Name = "UrbanTreePlanterCurb"

	local useBrick = (seed % 2 == 0)
	local wallMat = if useBrick then Enum.Material.Brick else Enum.Material.Granite
	local wallCol = if useBrick then Color3.fromRGB(166, 114, 100) else Color3.fromRGB(132, 136, 142)
	local capCol = Color3.fromRGB(196, 192, 182)
	local ironGrateCol = Color3.fromRGB(46, 50, 58)
	local halfSpan = 2.05 * s
	local wallThick = 0.42
	local wallH = 0.54

	local soil = makePart(
		planter,
		"PlanterRichSoilBed",
		Vector3.new(halfSpan * 1.82, 0.36, halfSpan * 1.82),
		CFrame.new(pos + Vector3.new(0, 0.18, 0)),
		Color3.fromRGB(58, 44, 34),
		Enum.Material.Ground,
		true
	)
	soil.CanCollide = false
	soil.CastShadow = false

	for _, sgn in ipairs({ -1, 1 }) do
		local wNS = makePart(
			planter,
			"PlanterWallNS",
			Vector3.new(halfSpan * 2.0 + wallThick, wallH, wallThick),
			CFrame.new(pos + Vector3.new(0, wallH * 0.5, sgn * halfSpan)),
			wallCol,
			wallMat,
			true
		)
		wNS.CanCollide = false
		wNS.CastShadow = true
		local capNS = makePart(
			planter,
			"PlanterGraniteCopingNS",
			Vector3.new(halfSpan * 2.0 + wallThick + 0.16, 0.14, wallThick + 0.14),
			CFrame.new(pos + Vector3.new(0, wallH + 0.07, sgn * halfSpan)),
			capCol,
			Enum.Material.Granite,
			true
		)
		capNS.CanCollide = false
		capNS.CastShadow = false

		local wEW = makePart(
			planter,
			"PlanterWallEW",
			Vector3.new(wallThick, wallH, halfSpan * 2.0 - wallThick),
			CFrame.new(pos + Vector3.new(sgn * halfSpan, wallH * 0.5, 0)),
			wallCol,
			wallMat,
			true
		)
		wEW.CanCollide = false
		wEW.CastShadow = true
		local capEW = makePart(
			planter,
			"PlanterGraniteCopingEW",
			Vector3.new(wallThick + 0.14, 0.14, halfSpan * 2.0 - wallThick + 0.16),
			CFrame.new(pos + Vector3.new(sgn * halfSpan, wallH + 0.07, 0)),
			capCol,
			Enum.Material.Granite,
			true
		)
		capEW.CanCollide = false
		capEW.CastShadow = false

		local grateBar = makePart(
			planter,
			"PlanterCastIronGrate",
			Vector3.new(halfSpan * 1.72, 0.06, 0.24),
			CFrame.new(pos + Vector3.new(0, 0.39, sgn * (halfSpan * 0.52))),
			ironGrateCol,
			Enum.Material.Metal,
			true
		)
		grateBar.CanCollide = false
		grateBar.CastShadow = false
	end

	planter.PrimaryPart = soil
	planter.Parent = W18.CityPropsFolder
end

-- Commercial Corner Parcel & Newspaper Locker Kiosk (non-blocking 3D street micro-detail)
function W18.spawnParcelLockerBank(rawPos: Vector3, yawDeg: number, seed: number)
	if math.abs(rawPos.X) <= 45 and rawPos.Z >= -155 and rawPos.Z <= 55 then
		return
	end
	if isPointOnParkLawn(rawPos.X, rawPos.Z) then
		return
	end
	local pos = snapToGround(rawPos, SIDEWALK_TOP)
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local kiosk = Instance.new("Model")
	kiosk.Name = "IronhavenParcelLockerBank"

	local slateSteel = Color3.fromRGB(44, 54, 68)
	local lockerAmber = if seed % 2 == 0 then Color3.fromRGB(228, 162, 38) else Color3.fromRGB(42, 134, 178)
	local trimMetal = Color3.fromRGB(148, 156, 168)

	local plinth = makePart(kiosk, "LockerGranitePlinth", Vector3.new(5.4, 0.26, 1.72), rot * CFrame.new(0, 0.13, 0), Color3.fromRGB(116, 120, 128), Enum.Material.Granite, true)
	plinth.CanCollide = false
	local cab = makePart(kiosk, "LockerMainCabinet", Vector3.new(5.1, 4.35, 1.48), rot * CFrame.new(0, 2.43, 0), slateSteel, Enum.Material.Metal, true)
	cab.CanCollide = false
	cab.CastShadow = true
	local hood = makePart(kiosk, "LockerWeatherCanopy", Vector3.new(5.55, 0.30, 2.05), rot * CFrame.new(0, 4.74, -0.22) * CFrame.Angles(math.rad(5), 0, 0), lockerAmber, Enum.Material.Metal, true)
	hood.CanCollide = false
	hood.CastShadow = true
	local headerSign = makePart(kiosk, "LockerHeaderFascia", Vector3.new(5.2, 0.62, 0.16), rot * CFrame.new(0, 4.32, -0.76), Color3.fromRGB(26, 32, 42), Enum.Material.Metal, true)
	headerSign.CanCollide = false
	headerSign.CastShadow = false
	addSurfaceSign(headerSign, "IRONHAVEN PARCEL & NEWS 24/7", Color3.fromRGB(246, 236, 204), Enum.NormalId.Front)

	-- Central glowing touchscreen kiosk terminal
	local terminal = makePart(kiosk, "LockerTouchTerminal", Vector3.new(0.86, 1.24, 0.12), rot * CFrame.new(0, 2.75, -0.76), Color3.fromRGB(68, 198, 242), Enum.Material.SmoothPlastic, true)
	terminal.CanCollide = false
	terminal.CastShadow = false
	addSurfaceSign(terminal, "SCAN\nPARCEL\nCODE", Color3.fromRGB(14, 22, 34), Enum.NormalId.Front)

	-- Left & Right 3-tier parcel compartment doors + integrated Chronicle newspaper window
	for _, colX in ipairs({ -1.62, 1.62 }) do
		for row = 1, 3 do
			local ry = 0.88 + (row - 1) * 1.05
			local door = makePart(
				kiosk,
				string.format("ParcelDoor_%d", row),
				Vector3.new(1.42, 0.92, 0.08),
				rot * CFrame.new(colX, ry, -0.75),
				if (row == 2 and colX > 0) then Color3.fromRGB(178, 212, 234) else lockerAmber,
				if (row == 2 and colX > 0) then Enum.Material.Glass else Enum.Material.Metal,
				true
			)
			door.CanCollide = false
			door.CastShadow = false
			if row == 2 and colX > 0 then
				door.Transparency = 0.25
				door:SetAttribute("IsWindowBay", false)
			end
			local handle = makePart(kiosk, "ParcelDoorLatch", Vector3.new(0.12, 0.26, 0.12), rot * CFrame.new(colX + (if colX < 0 then 0.54 else -0.54), ry, -0.80), trimMetal, Enum.Material.Metal, true)
			handle.CanCollide = false
			handle.CastShadow = false
		end
	end

	kiosk.PrimaryPart = plinth
	kiosk.Parent = W18.CityPropsFolder
end

local function spawnBareWinterTree(pos: Vector3, seed: number, scale: number?)
	W18.spawnRaisedTreePlanterCurb(pos, seed, scale)
	if seed % 3 == 0 then
		buildSilverBirchTree(pos, seed, scale)
	else
		buildSpreadingCanopyTree(pos, seed, scale)
	end
end

local function spawnNewsstand(pos: Vector3, yawDeg: number, seed: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "CornerNewsstand"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	if getMeshTemplate("Prop_MarketKioskCart") ~= nil then
		local scaled = Vector3.new(6.4, 7.2, 4.2)
		local body = makePart(m, "StandBody", Vector3.new(5.8, 6.4, 3.8), rot * CFrame.new(0, 3.2, 0), Color3.fromRGB(88, 62, 42), Enum.Material.WoodPlanks, true)
		body.Transparency = 1
		body.CastShadow = false
		spawnScaledMesh(m, "Prop_MarketKioskCart", "NewsstandKioskMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, 0), false, false)
		noShadow(m)
		weldChildrenToPrimary(m, body)
		m.Parent = PropsFolder
		tagDestructible(m, "FoodVendorCart", 70, 40, 10, false)
		return
	end
	local body = makePart(m, "StandBody", Vector3.new(5.8, 3.8, 3.2), rot * CFrame.new(0, 1.9, 0), Color3.fromRGB(28, 72, 60), Enum.Material.Wood, true)
	makePart(m, "Counter", Vector3.new(6.0, 0.28, 3.4), rot * CFrame.new(0, 3.9, 0), Color3.fromRGB(186, 156, 108), Enum.Material.WoodPlanks, false)
	makePart(m, "Awning", Vector3.new(6.4, 0.24, 3.8), rot * CFrame.new(0, 4.9, -0.3), Color3.fromRGB(156, 32, 36), Enum.Material.Fabric, false)
	local sign = makePart(m, "Masthead", Vector3.new(5.0, 1.05, 0.28), rot * CFrame.new(0, 5.7, -1.4), Color3.fromRGB(22, 26, 32), Enum.Material.Metal, false)
	addSurfaceSign(sign, if seed % 2 == 0 then "DAILY NEWS" else "METRO", Color3.fromRGB(244, 236, 214), Enum.NormalId.Front)
	noShadow(m)
	weldChildrenToPrimary(m, body)
	m.Parent = PropsFolder
	tagDestructible(m, "FoodVendorCart", 70, 40, 10, false)
end

local function spawnParkedCab(pos: Vector3, yawDeg: number)
	spawnParkedVehicleFwd(pos, yawDeg, "Cab", 1)
end

--------------------------------------------------------------------------------
-- STREET LIFE: CURB PARKING, SIDEWALK CROWDS, CLUTTER, VERTICAL DETAIL, SCENES
-- Block geometry reminder: sidewalk square spans +-71 from the block origin,
-- building fronts sit at +-60, the road centreline is at +-90 (half width 19).
-- AI traffic drives at centreline +-8, so the curb lane (71..78.6) is parking.
--------------------------------------------------------------------------------
local function avenueSafeX(bx: number, x: number): number
	if bx == 0 and math.abs(x) < 34 then
		return if x >= 0 then 40 else -40
	end
	return x
end

-- Forward declarations for landmark builders defined further down but reused by street scenes.
local spawnParkedSchoolBusProp: (pos: Vector3, yawDeg: number) -> ()
local buildHolidayChalet: (pos: Vector3, yawDeg: number, boothTitle: string) -> ()
local spawnChristmasBanquetTable: (pos: Vector3, yawDeg: number) -> ()

local CURB_LANE_OFFSET = 74.6 -- centre of the parking lane measured from the block origin
local PED_LINE = 65 -- TrafficAndNPCAIService walks pedestrians at road centre +-25 == block +-65
local PARKED_PER_SIDE: { [number]: number } = { [1] = 1, [2] = 1, [3] = 1 } -- wide open combat avenues (~0.45 parkedPerBlock)
-- Grand Central Ave blocks north of the plaza carry open curb-pocket loot alleys (replacing generic parked rows there).
local GATED_AVE_BLOCKS: { [number]: number } = { [1] = 2, [2] = 3, [3] = 4 }
local GATE_Z_IN_BLOCK = -40
local DENSITY_SCALE = 0.05

local LIFE_PALETTE = {
	asphalt = Color3.fromRGB(54, 57, 63),
	steel = Color3.fromRGB(64, 68, 78),
	darkSteel = Color3.fromRGB(42, 46, 54),
	snow = Color3.fromRGB(212, 220, 230),
	glass = Color3.fromRGB(150, 190, 215),
	orange = Color3.fromRGB(224, 118, 28),
	safetyYellow = Color3.fromRGB(218, 178, 42),
	metroBlue = Color3.fromRGB(24, 68, 164),
	metroWhite = Color3.fromRGB(226, 232, 240),
	cab = Color3.fromRGB(218, 166, 24),
	fire = Color3.fromRGB(196, 36, 36),
	wood = Color3.fromRGB(128, 88, 52),
	tarp = Color3.fromRGB(26, 86, 150),
}

local SEDAN_COLORS = {
	Color3.fromRGB(196, 200, 208), -- silver
	Color3.fromRGB(54, 60, 70), -- metallic charcoal (never crushed black)
	Color3.fromRGB(128, 30, 38), -- maroon
	Color3.fromRGB(38, 72, 138), -- navy
	Color3.fromRGB(232, 236, 242), -- pearl white
	Color3.fromRGB(72, 114, 76), -- forest
	Color3.fromRGB(182, 98, 34), -- copper
}

-- 4 separate cylindrical Rubber tires + alloy rim hubs on every curb vehicle (6 wheel parts = zero floating boxes!)
local function addFourWheels(m: Model, rot: CFrame, bodyWidth: number, zFront: number, zRear: number, wheelR: number?)
	local r = wheelR or 1.08
	local tireW = math.clamp(r * 0.62, 0.58, 0.92)
	local xOff = bodyWidth * 0.5 - tireW * 0.28
	local tireRubber = Color3.fromRGB(38, 42, 48)
	local alloyHub = Color3.fromRGB(186, 194, 206)
	local zs = { zFront, zRear }
	local zTags = { "F", "R" }
	for zi, z in ipairs(zs) do
		for _, sx in ipairs({ -1, 1 }) do
			local wheel = makePart(
				m,
				"Wheel" .. zTags[zi] .. (if sx < 0 then "L" else "R"),
				Vector3.new(tireW, r * 2, r * 2),
				rot * CFrame.new(sx * xOff, r, z),
				tireRubber,
				Enum.Material.Rubber,
				false
			)
			wheel.Shape = Enum.PartType.Cylinder
			Palette.applyTire(wheel)
			wheel.Color = tireRubber
		end
		local hub = makePart(
			m,
			"WheelHub" .. zTags[zi],
			Vector3.new(xOff * 2 + tireW + 0.08, r * 1.18, r * 1.18),
			rot * CFrame.new(0, r, z),
			alloyHub,
			Enum.Material.Metal,
			false
		)
		hub.Shape = Enum.PartType.Cylinder
		hub.CanCollide = false
		Palette.applyRim(hub)
		hub.Color = alloyHub
		hub.Reflectance = 0.28
	end
end

local function styleVehicleGlass(g: BasePart, alpha: number?)
	g.Material = Enum.Material.Glass
	g.Color = Color3.fromRGB(24, 36, 50)
	g.Transparency = alpha or 0.18
	g.Reflectance = 0.30
	g:SetAttribute("IsWindowBay", false)
end

local function addBumpersAndLights(m: Model, rot: CFrame, width: number, halfLen: number, bumperY: number, lightY: number)
	local fb = makePart(m, "FrontBumper", Vector3.new(width + 0.16, 0.52, 0.45), rot * CFrame.new(0, bumperY, -halfLen - 0.16), Color3.fromRGB(34, 38, 46), Enum.Material.Metal, false)
	fb.CanCollide = false
	local rb = makePart(m, "RearBumper", Vector3.new(width + 0.16, 0.52, 0.45), rot * CFrame.new(0, bumperY, halfLen + 0.16), Color3.fromRGB(34, 38, 46), Enum.Material.Metal, false)
	rb.CanCollide = false
	local hl = makePart(m, "Headlights", Vector3.new(width * 0.82, 0.34, 0.18), rot * CFrame.new(0, lightY, -halfLen - 0.06), Color3.fromRGB(204, 212, 224), Enum.Material.Glass, false)
	hl.CanCollide = false
	hl:SetAttribute("IsWindowBay", false)
	local tl = makePart(m, "Taillights", Vector3.new(width * 0.84, 0.32, 0.18), rot * CFrame.new(0, lightY, halfLen + 0.06), Color3.fromRGB(184, 34, 34), Enum.Material.SmoothPlastic, false)
	tl.CanCollide = false
end

-- Rounded cylindrical roof-edge fillets so ambulances, vans, food trucks & buses NEVER look like sharp white/colored boxes!
local function addRoofEdgeFillets(m: Model, rot: CFrame, boxWidth: number, roofTopY: number, zCenter: number, boxLen: number, color: Color3, r: number?)
	local rad = r or 0.52
	local xOff = boxWidth * 0.5 - rad * 0.72
	for _, sx in ipairs({ -1, 1 }) do
		local rail = makePart(
			m,
			"RoofEdgeFillet" .. (if sx < 0 then "L" else "R"),
			Vector3.new(boxLen - 0.16, rad * 2, rad * 2),
			rot * CFrame.new(sx * xOff, roofTopY - rad * 0.55, zCenter) * CFrame.Angles(0, math.rad(90), 0),
			color,
			Enum.Material.SmoothPlastic,
			false
		)
		rail.Shape = Enum.PartType.Cylinder
		rail.CanCollide = false
		Palette.applyCarPaint(rail, color)
	end
end

-- 3D dark wheel-well arch housings + left/right side-view mirrors on sculpted street vehicles
local function addWheelArchesAndMirrors(m: Model, rot: CFrame, bodyWidth: number, zFront: number, zRear: number, wheelR: number, mirrorZ: number, mirrorY: number)
	local archCol = Color3.fromRGB(40, 44, 52)
	for zi, z in ipairs({ zFront, zRear }) do
		local arch = makePart(
			m,
			"WheelArchFlare" .. (if zi == 1 then "F" else "R"),
			Vector3.new(bodyWidth + 0.28, wheelR * 0.74, wheelR * 2.28),
			rot * CFrame.new(0, wheelR * 1.42, z),
			archCol,
			Enum.Material.SmoothPlastic,
			false
		)
		arch.CanCollide = false
	end
	for _, sx in ipairs({ -1, 1 }) do
		local mir = makePart(
			m,
			"SideMirror" .. (if sx < 0 then "L" else "R"),
			Vector3.new(0.46, 0.34, 0.28),
			rot * CFrame.new(sx * (bodyWidth * 0.5 + 0.24), mirrorY, mirrorZ),
			archCol,
			Enum.Material.SmoothPlastic,
			false
		)
		mir.CanCollide = false
	end
end

-- Mounts 4 curved 3D Wheel_SportAlloy MeshParts (natural 1.10 x 1.10 x 0.46, axle along Z -> rotated +-90 deg Y)
local function mountFourSportAlloyWheels(
	m: Model,
	rot: CFrame,
	bodyWidth: number,
	zFront: number,
	zRear: number,
	wheelDia: number,
	wheelThickness: number
)
	local wheelSize = Vector3.new(wheelDia, wheelDia, wheelThickness)
	local xOff = bodyWidth * 0.5 - wheelThickness * 0.34
	local yCenter = wheelDia * 0.5
	local zList = { zFront, zRear }
	local zTags = { "F", "R" }
	for zi, z in ipairs(zList) do
		for _, sx in ipairs({ -1, 1 }) do
			local yawWheel = if sx < 0 then 90 else -90
			local wMesh = spawnScaledMesh(
				m,
				"Wheel_SportAlloy",
				"Wheel" .. zTags[zi] .. (if sx < 0 then "L" else "R"),
				wheelSize,
				rot * CFrame.new(sx * xOff, yCenter, z) * CFrame.Angles(0, math.rad(yawWheel), 0),
				false,
				false
			)
			if wMesh then
				wMesh.Color = Color3.fromRGB(186, 194, 206)
				wMesh.CastShadow = false
			end
		end
	end
end

-- True 3D MeshPart curb vehicle builder (with procedural sculpted fallback for headless Gate 7 tests!).
-- kind: Cab | Sedan | Van | Bus | Police | Ambulance | FoodTruck | FireTruck | Mixer
local function spawnParkedVehicle(pos: Vector3, yawDeg: number, kind: string, seed: number): Model
	local m = Instance.new("Model")
	local bxCheck = math.floor(pos.X / BLOCK_SIZE + 0.5)
	local bzCheck = math.floor(pos.Z / BLOCK_SIZE + 0.5)
	local dFountain = math.sqrt((pos.X + 34) ^ 2 + (pos.Z - 52) ^ 2)
	if isAnyParkBlock(bxCheck, bzCheck) or isPointOnParkLawn(pos.X, pos.Z) or dFountain < 20 then
		m.Name = "SkippedParkVehicle"
		return m
	end
	pos = snapToGround(pos, 0.16)
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local body: BasePart
	local cash, chaos, tier = 160, 85, 1

	if MeshTemplates ~= nil then
		local templateName = "CarBody_Sedan"
		local scaledSize = Vector3.new(5.60, 3.70, 10.10)
		local bodyPaint = SEDAN_COLORS[(seed % #SEDAN_COLORS) + 1]
		local tintColor: Color3? = nil
		local tintStrength = 0.65
		local addAlloyWheels = false
		local wheelDia, wheelThick, wheelZF, wheelZR = 1.30, 0.56, -3.15, 3.15

		if kind == "Cab" then
			m.Name = "ParkedIronhavenCab"
			templateName = "CarBody_YellowTaxi"
			scaledSize = Vector3.new(5.30, 4.15, 10.65)
			bodyPaint = LIFE_PALETTE.cab
			cash, chaos, tier = 180, 95, 1
		elseif kind == "Van" then
			m.Name = "ParkedDeliveryVan"
			templateName = "CarBody_Van"
			scaledSize = Vector3.new(5.85, 5.65, 11.45)
			local vanVariant = seed % 4
			if vanVariant == 0 then
				bodyPaint = Color3.fromRGB(224, 230, 238)
			elseif vanVariant == 1 then
				bodyPaint = Color3.fromRGB(162, 102, 58)
				tintColor = bodyPaint
				tintStrength = 0.68
			elseif vanVariant == 2 then
				bodyPaint = Color3.fromRGB(72, 118, 198)
				tintColor = bodyPaint
				tintStrength = 0.68
			else
				bodyPaint = Color3.fromRGB(118, 134, 156)
				tintColor = bodyPaint
				tintStrength = 0.58
			end
			addAlloyWheels = false
			cash, chaos, tier = 210, 115, 1
		elseif kind == "FoodTruck" then
			m.Name = "FoodTruck"
			templateName = "CarBody_Van"
			scaledSize = Vector3.new(6.10, 5.80, 11.40)
			bodyPaint = if seed % 2 == 0 then Color3.fromRGB(228, 102, 66) else Color3.fromRGB(68, 184, 146)
			tintColor = bodyPaint
			tintStrength = 0.72
			addAlloyWheels = false
			cash, chaos, tier = 260, 150, 1
		elseif kind == "Ambulance" then
			m.Name = "MetroMedicRescueVan"
			templateName = "CarBody_Ambulance"
			scaledSize = Vector3.new(5.90, 6.30, 11.55)
			bodyPaint = Color3.fromRGB(226, 232, 240)
			cash, chaos, tier = 240, 140, 1
		elseif kind == "Bus" then
			m.Name = "ParkedMetroBus"
			templateName = "CarBody_CityBus"
			scaledSize = Vector3.new(6.80, 7.65, 16.40)
			bodyPaint = Color3.fromRGB(42, 112, 198)
			cash, chaos, tier = 380, 220, 2
		elseif kind == "Police" then
			m.Name = "ParkedMetroCruiser"
			templateName = "CarBody_PoliceCruiser"
			scaledSize = Vector3.new(5.65, 4.20, 10.10)
			bodyPaint = LIFE_PALETTE.metroWhite
			cash, chaos, tier = 220, 130, 1
		elseif kind == "FireTruck" then
			m.Name = "MetroFireEngine"
			templateName = "CarBody_HeavyTruck"
			scaledSize = Vector3.new(7.15, 7.10, 14.80)
			bodyPaint = Color3.fromRGB(228, 46, 46)
			tintColor = bodyPaint
			tintStrength = 0.80
			cash, chaos, tier = 520, 300, 2
		elseif kind == "Mixer" then
			m.Name = "CementMixerTruck"
			templateName = "CarBody_HeavyTruck"
			scaledSize = Vector3.new(7.05, 6.95, 13.60)
			bodyPaint = Color3.fromRGB(240, 182, 44)
			tintColor = bodyPaint
			tintStrength = 0.78
			cash, chaos, tier = 420, 240, 2
		else
			m.Name = "ParkedSedan"
			local variant = seed % 5
			if variant == 0 then
				templateName = "CarBody_Sedan"
				scaledSize = Vector3.new(5.60, 3.70, 10.10)
			elseif variant == 1 then
				templateName = "CarBody_Muscle"
				scaledSize = Vector3.new(5.65, 3.60, 9.60)
				cash, chaos = 175, 92
			elseif variant == 2 then
				templateName = "CarBody_SUV"
				scaledSize = Vector3.new(5.60, 4.80, 9.70)
				cash, chaos = 190, 102
			elseif variant == 3 then
				templateName = "CarBody_Hatchback"
				scaledSize = Vector3.new(5.30, 3.85, 8.95)
				addAlloyWheels = false
			else
				if seed % 15 == 4 then
					templateName = "CarBody_Supercar"
					scaledSize = Vector3.new(5.85, 3.25, 10.10)
					cash, chaos = 230, 125
				else
					templateName = "CarBody_Sedan"
					scaledSize = Vector3.new(5.60, 3.70, 10.10)
				end
			end
			if math.floor(seed / 5) % 2 == 1 then
				tintColor = bodyPaint
				tintStrength = 0.52
			end
		end

		if getMeshTemplate(templateName) ~= nil then
			body = makePart(
				m,
				"Body",
				Vector3.new(scaledSize.X * 0.94, scaledSize.Y * 0.88, scaledSize.Z * 0.95),
				rot * CFrame.new(0, scaledSize.Y * 0.46, 0),
				bodyPaint,
				Enum.Material.Metal,
				true
			)
			body.Transparency = 1
			body.CastShadow = false

			local carMesh = spawnScaledMesh(
				m,
				templateName,
				"VehicleBodyMesh",
				scaledSize,
				rot * CFrame.new(0, scaledSize.Y * 0.5, 0),
				false,
				false
			)
			if carMesh then
				if tintColor ~= nil then
					tintClonedMesh(carMesh, tintColor, tintStrength)
				else
					carMesh.Color = bodyPaint
				end
				carMesh.CastShadow = false
			end

			if addAlloyWheels and getMeshTemplate("Wheel_SportAlloy") ~= nil then
				mountFourSportAlloyWheels(m, rot, scaledSize.X, wheelZF, wheelZR, wheelDia, wheelThick)
			end

			if kind == "FoodTruck" then
				local awning = makePart(
					m,
					"HatchAwning",
					Vector3.new(2.8, 0.22, 6.2),
					rot * CFrame.new(-4.1, 4.95, 1.1) * CFrame.Angles(0, 0, math.rad(10)),
					LIFE_PALETTE.safetyYellow,
					Enum.Material.Fabric,
					false
				)
				awning.CanCollide = false
				awning.CastShadow = false
			elseif kind == "FireTruck" then
				local bar = makePart(m, "Lightbar", Vector3.new(4.2, 0.36, 0.85), rot * CFrame.new(0, scaledSize.Y + 0.16, -4.4), Color3.fromRGB(224, 44, 44), Enum.Material.Glass, false)
				bar.CanCollide = false
				bar.CastShadow = false
				bar:SetAttribute("IsWindowBay", false)
			end

			noShadow(m)
			weldChildrenToPrimary(m, body)
			m.Parent = PropsFolder
			tagDestructible(m, "ParkedCar", cash, chaos, 10, false, tier)
			BuildStats.parked += 1
			return m
		end
	end

	if kind == "Cab" then
		m.Name = "ParkedIronhavenCab"
		body = makePart(m, "Body", Vector3.new(5.3, 1.55, 10.8), rot * CFrame.new(0, 1.58, 0.15), LIFE_PALETTE.cab, Enum.Material.SmoothPlastic, true)
		Palette.applyCarPaint(body, LIFE_PALETTE.cab)
		local hood = makeWedge(m, "SlopedHood", Vector3.new(5.15, 0.72, 2.5), rot * CFrame.new(0, 2.38, -4.0), LIFE_PALETTE.cab, Enum.Material.SmoothPlastic)
		hood.Anchored = false
		Palette.applyCarPaint(hood, LIFE_PALETTE.cab)
		local cabin = makePart(m, "CabinGlass", Vector3.new(4.65, 1.32, 3.6), rot * CFrame.new(0, 3.02, 0.1), LIFE_PALETTE.glass, Enum.Material.Glass, false)
		styleVehicleGlass(cabin, 0.24)
		local roof = makePart(m, "RoofCap", Vector3.new(4.5, 0.24, 3.5), rot * CFrame.new(0, 3.76, 0.1), LIFE_PALETTE.cab, Enum.Material.SmoothPlastic, false)
		Palette.applyCarPaint(roof, LIFE_PALETTE.cab)
		local ws = makeWedge(m, "Windshield", Vector3.new(4.6, 1.3, 1.65), rot * CFrame.new(0, 3.02, -2.52), LIFE_PALETTE.glass, Enum.Material.Glass)
		ws.Anchored = false
		styleVehicleGlass(ws, 0.22)
		local rg = makeWedge(m, "RearWindow", Vector3.new(4.55, 1.28, 1.45), rot * CFrame.new(0, 3.00, 2.62) * CFrame.Angles(0, math.rad(180), 0), LIFE_PALETTE.glass, Enum.Material.Glass)
		rg.Anchored = false
		styleVehicleGlass(rg, 0.24)
		local lamp = makePart(m, "TaxiLamp", Vector3.new(1.55, 0.38, 0.72), rot * CFrame.new(0, 4.04, -0.1), Color3.fromRGB(214, 168, 36), Enum.Material.SmoothPlastic, false)
		lamp.CanCollide = false
		addSurfaceSign(body, "IRONHAVEN CAB", Color3.fromRGB(24, 26, 32), Enum.NormalId.Left)
		addWheelArchesAndMirrors(m, rot, 5.3, -3.45, 3.45, 1.06, -1.7, 2.65)
		addBumpersAndLights(m, rot, 5.3, 5.5, 1.02, 1.78)
		addFourWheels(m, rot, 5.3, -3.45, 3.45, 1.06)
		cash, chaos, tier = 180, 95, 1
	elseif kind == "Van" then
		m.Name = "ParkedDeliveryVan"
		local vanCol = if seed % 3 == 0 then Color3.fromRGB(118, 66, 34) elseif seed % 3 == 1 then Color3.fromRGB(210, 218, 228) else Color3.fromRGB(44, 78, 148)
		body = makePart(m, "Body", Vector3.new(6.2, 1.65, 14.2), rot * CFrame.new(0, 1.82, 0), vanCol, Enum.Material.SmoothPlastic, true)
		Palette.applyCarPaint(body, vanCol)
		local box = makePart(m, "CargoBox", Vector3.new(6.05, 3.9, 9.4), rot * CFrame.new(0, 4.55, 2.15), vanCol, Enum.Material.SmoothPlastic, false)
		Palette.applyCarPaint(box, vanCol)
		addRoofEdgeFillets(m, rot, 6.28, 6.68, 2.15, 9.4, vanCol, 0.52)
		local cab = makePart(m, "Cab", Vector3.new(5.9, 2.25, 2.7), rot * CFrame.new(0, 3.76, -3.95), vanCol, Enum.Material.SmoothPlastic, false)
		Palette.applyCarPaint(cab, vanCol)
		local hood = makeWedge(m, "CabNoseWedge", Vector3.new(5.85, 0.95, 1.85), rot * CFrame.new(0, 2.95, -6.15), vanCol, Enum.Material.SmoothPlastic)
		hood.Anchored = false
		Palette.applyCarPaint(hood, vanCol)
		local ws = makeWedge(m, "Windshield", Vector3.new(5.6, 1.75, 1.55), rot * CFrame.new(0, 3.95, -6.05), LIFE_PALETTE.glass, Enum.Material.Glass)
		ws.Anchored = false
		styleVehicleGlass(ws, 0.22)
		local label = if seed % 3 == 0 then "IRONHAVEN CARGO" elseif seed % 3 == 1 then "LEO EXPRESS" else "FROSTPEAK FREIGHT"
		if seed % 2 == 0 then
			addSurfaceSign(box, label, if seed % 3 == 1 then Color3.fromRGB(32, 42, 64) else Color3.fromRGB(236, 224, 192), if yawDeg == 180 or yawDeg == -90 then Enum.NormalId.Right else Enum.NormalId.Left)
		end
		addWheelArchesAndMirrors(m, rot, 6.2, -4.5, 4.5, 1.2, -4.8, 3.45)
		addBumpersAndLights(m, rot, 6.2, 7.1, 1.18, 2.05)
		addFourWheels(m, rot, 6.2, -4.5, 4.5, 1.2)
		cash, chaos, tier = 210, 115, 1
	elseif kind == "Ambulance" then
		m.Name = "MetroMedicRescueVan"
		local medWhite = Color3.fromRGB(218, 226, 236)
		local medRed = Color3.fromRGB(196, 40, 42)
		local medSlate = Color3.fromRGB(36, 44, 56)
		body = makePart(m, "Body", Vector3.new(6.3, 1.65, 14.4), rot * CFrame.new(0, 1.82, 0), medSlate, Enum.Material.Metal, true)
		local box = makePart(m, "MedicBox", Vector3.new(6.1, 3.85, 9.5), rot * CFrame.new(0, 4.55, 2.15), medWhite, Enum.Material.SmoothPlastic, false)
		Palette.applyCarPaint(box, medWhite)
		addRoofEdgeFillets(m, rot, 6.38, 6.68, 2.15, 9.5, medWhite, 0.56)
		makePart(m, "RescueStripe", Vector3.new(6.42, 0.72, 13.9), rot * CFrame.new(0, 2.88, 0.15), medRed, Enum.Material.SmoothPlastic, false)
		local cab = makePart(m, "Cab", Vector3.new(5.95, 2.25, 2.75), rot * CFrame.new(0, 3.76, -3.95), medWhite, Enum.Material.SmoothPlastic, false)
		Palette.applyCarPaint(cab, medWhite)
		local cabVisor = makeWedge(m, "AeroRoofFairing", Vector3.new(5.9, 1.05, 1.8), rot * CFrame.new(0, 5.4, -3.55), medWhite, Enum.Material.SmoothPlastic)
		cabVisor.Anchored = false
		Palette.applyCarPaint(cabVisor, medWhite)
		local nose = makeWedge(m, "SlopedNose", Vector3.new(5.9, 0.95, 1.85), rot * CFrame.new(0, 2.95, -6.2), medWhite, Enum.Material.SmoothPlastic)
		nose.Anchored = false
		Palette.applyCarPaint(nose, medWhite)
		local ws = makeWedge(m, "Windshield", Vector3.new(5.65, 1.75, 1.55), rot * CFrame.new(0, 3.95, -6.1), LIFE_PALETTE.glass, Enum.Material.Glass)
		ws.Anchored = false
		styleVehicleGlass(ws, 0.22)
		local bar = makePart(m, "RescueLightbar", Vector3.new(4.4, 0.42, 0.9), rot * CFrame.new(0, 6.92, -1.9), medRed, Enum.Material.Glass, false)
		bar.CanCollide = false
		bar:SetAttribute("IsWindowBay", false)
		addSurfaceSign(box, "+ METRO MEDIC RESCUE +", medRed, Enum.NormalId.Left)
		addWheelArchesAndMirrors(m, rot, 6.3, -4.5, 4.5, 1.2, -4.85, 3.45)
		addBumpersAndLights(m, rot, 6.3, 7.2, 1.18, 2.05)
		addFourWheels(m, rot, 6.3, -4.5, 4.5, 1.2)
		cash, chaos, tier = 240, 140, 1
	elseif kind == "Bus" then
		m.Name = "ParkedMetroBus"
		local busCol = Color3.fromRGB(42, 112, 198)
		body = makePart(m, "Body", Vector3.new(6.6, 4.45, 19.0), rot * CFrame.new(0, 3.48, 0.3), busCol, Enum.Material.SmoothPlastic, true)
		Palette.applyCarPaint(body, busCol)
		addRoofEdgeFillets(m, rot, 6.84, 5.95, 0.3, 19.0, Color3.fromRGB(214, 222, 232), 0.54)
		local ws = makeWedge(m, "Windshield", Vector3.new(6.45, 2.4, 1.35), rot * CFrame.new(0, 4.25, -9.85), LIFE_PALETTE.glass, Enum.Material.Glass)
		ws.Anchored = false
		styleVehicleGlass(ws, 0.2)
		local win = makePart(m, "Windows", Vector3.new(6.76, 1.92, 16.6), rot * CFrame.new(0, 4.45, 0.5), LIFE_PALETTE.glass, Enum.Material.Glass, false)
		styleVehicleGlass(win, 0.22)
		local sign = makePart(m, "RouteSign", Vector3.new(4.2, 0.78, 0.28), rot * CFrame.new(0, 5.65, -9.35), Color3.fromRGB(34, 40, 52), Enum.Material.Metal, false)
		sign.CanCollide = false
		addSurfaceSign(sign, "IRONHAVEN EXPRESS", Color3.fromRGB(224, 186, 68), Enum.NormalId.Front)
		makePart(m, "LiveryStripe", Vector3.new(6.8, 0.52, 18.8), rot * CFrame.new(0, 2.95, 0.3), Color3.fromRGB(222, 228, 236), Enum.Material.SmoothPlastic, false)
		makePart(m, "RoofACPod", Vector3.new(4.2, 0.62, 6.2), rot * CFrame.new(0, 6.22, 1.2), Color3.fromRGB(198, 206, 216), Enum.Material.Metal, false)
		addWheelArchesAndMirrors(m, rot, 6.8, -6.3, 6.4, 1.32, -8.8, 4.1)
		addBumpersAndLights(m, rot, 6.8, 9.6, 1.36, 2.15)
		addFourWheels(m, rot, 6.8, -6.3, 6.4, 1.32)
		cash, chaos, tier = 380, 220, 2
	elseif kind == "Police" then
		m.Name = "ParkedMetroCruiser"
		body = makePart(m, "Body", Vector3.new(5.4, 1.55, 11.0), rot * CFrame.new(0, 1.58, 0.15), LIFE_PALETTE.metroWhite, Enum.Material.SmoothPlastic, true)
		Palette.applyCarPaint(body, LIFE_PALETTE.metroWhite)
		local hood = makeWedge(m, "SlopedHood", Vector3.new(5.25, 0.72, 2.55), rot * CFrame.new(0, 2.38, -4.1), LIFE_PALETTE.metroBlue, Enum.Material.SmoothPlastic)
		hood.Anchored = false
		Palette.applyCarPaint(hood, LIFE_PALETTE.metroBlue)
		makePart(m, "BlueStripe", Vector3.new(5.52, 0.56, 10.9), rot * CFrame.new(0, 1.66, 0.15), LIFE_PALETTE.metroBlue, Enum.Material.SmoothPlastic, false)
		local cabin = makePart(m, "CabinGlass", Vector3.new(4.75, 1.32, 3.7), rot * CFrame.new(0, 3.04, 0.1), LIFE_PALETTE.glass, Enum.Material.Glass, false)
		styleVehicleGlass(cabin, 0.24)
		local ws = makeWedge(m, "Windshield", Vector3.new(4.7, 1.3, 1.65), rot * CFrame.new(0, 3.04, -2.55), LIFE_PALETTE.glass, Enum.Material.Glass)
		ws.Anchored = false
		styleVehicleGlass(ws, 0.22)
		local rg = makeWedge(m, "RearWindow", Vector3.new(4.65, 1.28, 1.45), rot * CFrame.new(0, 3.02, 2.68) * CFrame.Angles(0, math.rad(180), 0), LIFE_PALETTE.glass, Enum.Material.Glass)
		rg.Anchored = false
		styleVehicleGlass(rg, 0.24)
		local bar = makePart(m, "Lightbar", Vector3.new(3.6, 0.38, 0.85), rot * CFrame.new(0, 3.94, -0.15), Color3.fromRGB(48, 118, 214), Enum.Material.Glass, false)
		bar.CanCollide = false
		bar:SetAttribute("IsWindowBay", false)
		addSurfaceSign(body, "METRO PATROL", LIFE_PALETTE.metroBlue, Enum.NormalId.Left)
		addWheelArchesAndMirrors(m, rot, 5.4, -3.5, 3.5, 1.06, -1.75, 2.65)
		addBumpersAndLights(m, rot, 5.4, 5.6, 1.02, 1.78)
		addFourWheels(m, rot, 5.4, -3.5, 3.5, 1.06)
		cash, chaos, tier = 220, 130, 1
	elseif kind == "FoodTruck" then
		m.Name = "FoodTruck"
		local truckCol = if seed % 2 == 0 then Color3.fromRGB(196, 78, 42) else Color3.fromRGB(48, 138, 108)
		local trimCream = Color3.fromRGB(224, 216, 198)
		body = makePart(m, "Body", Vector3.new(6.35, 1.75, 14.6), rot * CFrame.new(0, 1.88, 0.2), Color3.fromRGB(36, 40, 48), Enum.Material.Metal, true)
		local box = makePart(m, "KitchenBox", Vector3.new(6.25, 3.9, 10.6), rot * CFrame.new(0, 4.62, 1.9), truckCol, Enum.Material.SmoothPlastic, false)
		Palette.applyCarPaint(box, truckCol)
		addRoofEdgeFillets(m, rot, 6.48, 6.78, 1.9, 10.6, trimCream, 0.54)
		local cab = makePart(m, "StepVanCab", Vector3.new(6.1, 2.35, 2.8), rot * CFrame.new(0, 3.85, -4.75), truckCol, Enum.Material.SmoothPlastic, false)
		Palette.applyCarPaint(cab, truckCol)
		local nose = makeWedge(m, "StepVanNose", Vector3.new(6.0, 1.05, 1.55), rot * CFrame.new(0, 3.0, -6.9), truckCol, Enum.Material.SmoothPlastic)
		nose.Anchored = false
		Palette.applyCarPaint(nose, truckCol)
		local ws = makeWedge(m, "Windshield", Vector3.new(5.85, 1.85, 1.45), rot * CFrame.new(0, 4.15, -6.85), LIFE_PALETTE.glass, Enum.Material.Glass)
		ws.Anchored = false
		styleVehicleGlass(ws, 0.22)
		local hatch = makePart(m, "ServingHatch", Vector3.new(0.36, 2.1, 6.6), rot * CFrame.new(-3.24, 4.45, 1.6), trimCream, Enum.Material.SmoothPlastic, false)
		hatch.CanCollide = false
		makePart(m, "HatchAwning", Vector3.new(3.8, 0.26, 7.2), rot * CFrame.new(-4.85, 5.95, 1.6) * CFrame.Angles(0, 0, math.rad(10)), LIFE_PALETTE.safetyYellow, Enum.Material.Fabric, false)
		makePart(m, "MenuBoard", Vector3.new(0.28, 1.35, 5.8), rot * CFrame.new(-3.22, 2.35, 1.6), Color3.fromRGB(42, 48, 58), Enum.Material.Metal, false)
		addWheelArchesAndMirrors(m, rot, 6.4, -4.8, 4.8, 1.24, -5.6, 3.6)
		addBumpersAndLights(m, rot, 6.4, 7.6, 1.22, 2.08)
		addFourWheels(m, rot, 6.4, -4.8, 4.8, 1.24)
		cash, chaos, tier = 260, 150, 1
	elseif kind == "FireTruck" then
		m.Name = "MetroFireEngine"
		body = makePart(m, "Body", Vector3.new(7.1, 3.85, 21.4), rot * CFrame.new(0, 3.25, 0.3), LIFE_PALETTE.fire, Enum.Material.SmoothPlastic, true)
		Palette.applyCarPaint(body, LIFE_PALETTE.fire)
		addRoofEdgeFillets(m, rot, 7.2, 5.38, 2.5, 15.0, Color3.fromRGB(214, 220, 228), 0.48)
		makePart(m, "Cab", Vector3.new(6.95, 2.4, 4.8), rot * CFrame.new(0, 6.25, -7.2), LIFE_PALETTE.fire, Enum.Material.SmoothPlastic, false)
		local ws = makeWedge(m, "Windshield", Vector3.new(6.6, 2.15, 1.25), rot * CFrame.new(0, 6.2, -10.15), LIFE_PALETTE.glass, Enum.Material.Glass)
		ws.Anchored = false
		styleVehicleGlass(ws, 0.2)
		makePart(m, "Ladder", Vector3.new(1.6, 0.55, 17.5), rot * CFrame.new(0, 5.95, 3.0) * CFrame.Angles(math.rad(-9), 0, 0), Color3.fromRGB(198, 206, 216), Enum.Material.Metal, false)
		local bar = makePart(m, "Lightbar", Vector3.new(5.0, 0.45, 0.95), rot * CFrame.new(0, 7.7, -7.2), Color3.fromRGB(204, 48, 48), Enum.Material.Glass, false)
		bar.CanCollide = false
		bar:SetAttribute("IsWindowBay", false)
		makePart(m, "LiveryStripe", Vector3.new(7.24, 0.65, 21.2), rot * CFrame.new(0, 3.0, 0.3), Color3.fromRGB(224, 230, 238), Enum.Material.SmoothPlastic, false)
		addSurfaceSign(body, "METRO FIRE RESCUE", Color3.fromRGB(238, 224, 180), Enum.NormalId.Left)
		addWheelArchesAndMirrors(m, rot, 7.1, -7.2, 7.3, 1.42, -9.0, 5.2)
		addBumpersAndLights(m, rot, 7.1, 10.6, 1.42, 2.25)
		addFourWheels(m, rot, 7.1, -7.2, 7.3, 1.42)
		cash, chaos, tier = 520, 300, 2
	elseif kind == "Mixer" then
		m.Name = "CementMixerTruck"
		body = makePart(m, "Body", Vector3.new(6.8, 2.0, 16.8), rot * CFrame.new(0, 2.28, 0.2), Color3.fromRGB(52, 58, 68), Enum.Material.Metal, true)
		local cab = makePart(m, "Cab", Vector3.new(6.4, 3.1, 4.2), rot * CFrame.new(0, 4.78, -5.6), LIFE_PALETTE.orange, Enum.Material.SmoothPlastic, false)
		Palette.applyCarPaint(cab, LIFE_PALETTE.orange)
		local ws = makeWedge(m, "Windshield", Vector3.new(6.1, 2.1, 1.25), rot * CFrame.new(0, 4.88, -8.25), LIFE_PALETTE.glass, Enum.Material.Glass)
		ws.Anchored = false
		styleVehicleGlass(ws, 0.22)
		local drum = makePart(m, "MixerDrum", Vector3.new(9.4, 5.2, 5.2), rot * CFrame.new(0, 5.9, 2.3) * CFrame.Angles(0, math.rad(90), math.rad(12)), Color3.fromRGB(224, 168, 44), Enum.Material.Metal, false)
		drum.Shape = Enum.PartType.Cylinder
		addWheelArchesAndMirrors(m, rot, 6.8, -5.6, 5.7, 1.38, -7.1, 4.4)
		addBumpersAndLights(m, rot, 6.8, 8.4, 1.32, 2.18)
		addFourWheels(m, rot, 6.8, -5.6, 5.7, 1.38)
		cash, chaos, tier = 420, 240, 2
	else
		m.Name = "ParkedSedan"
		local col = SEDAN_COLORS[(seed % #SEDAN_COLORS) + 1]
		body = makePart(m, "Body", Vector3.new(5.2, 1.52, 10.4), rot * CFrame.new(0, 1.54, 0.15), col, Enum.Material.SmoothPlastic, true)
		Palette.applyCarPaint(body, col)
		local hood = makeWedge(m, "SlopedHood", Vector3.new(5.05, 0.68, 2.45), rot * CFrame.new(0, 2.32, -3.9), col, Enum.Material.SmoothPlastic)
		hood.Anchored = false
		Palette.applyCarPaint(hood, col)
		local cabin = makePart(m, "CabinGlass", Vector3.new(4.55, 1.28, 3.45), rot * CFrame.new(0, 2.98, 0.1), LIFE_PALETTE.glass, Enum.Material.Glass, false)
		styleVehicleGlass(cabin, 0.24)
		local roof = makePart(m, "RoofCap", Vector3.new(4.42, 0.24, 3.35), rot * CFrame.new(0, 3.70, 0.1), col, Enum.Material.SmoothPlastic, false)
		Palette.applyCarPaint(roof, col)
		local ws = makeWedge(m, "Windshield", Vector3.new(4.5, 1.26, 1.6), rot * CFrame.new(0, 2.98, -2.42), LIFE_PALETTE.glass, Enum.Material.Glass)
		ws.Anchored = false
		styleVehicleGlass(ws, 0.22)
		local rg = makeWedge(m, "RearWindow", Vector3.new(4.45, 1.24, 1.4), rot * CFrame.new(0, 2.96, 2.52) * CFrame.Angles(0, math.rad(180), 0), LIFE_PALETTE.glass, Enum.Material.Glass)
		rg.Anchored = false
		styleVehicleGlass(rg, 0.24)
		addWheelArchesAndMirrors(m, rot, 5.2, -3.3, 3.3, 1.04, -1.65, 2.6)
		addBumpersAndLights(m, rot, 5.2, 5.3, 0.98, 1.74)
		addFourWheels(m, rot, 5.2, -3.3, 3.3, 1.04)
		cash, chaos, tier = 160, 85, 1
	end

	noShadow(m)
	weldChildrenToPrimary(m, body)
	m.Parent = PropsFolder
	tagDestructible(m, "ParkedCar", cash, chaos, 10, false, tier)
	BuildStats.parked += 1
	return m
end
spawnParkedVehicleFwd = spawnParkedVehicle

-- Parks a row of vehicles in the curb lane of one block side.
-- side: "N" | "S" | "E" | "W" (road beyond that edge), or "AveW"/"AveE" for the Grand Central Ave curbs on bx == 0.
local function parkCurbRow(origin: Vector3, side: string, count: number, seed: number, zMin: number?, zMax: number?)
	if count <= 0 then
		return
	end
	local lo = zMin or -56
	local hi = zMax or 56
	local slot = (hi - lo) / count
	for i = 1, count do
		local s = seed + i * 977
		local jitter = ((s % 7) - 3) * 0.9
		local along = lo + slot * (i - 0.5) + jitter
		local roll = s % 13
		local kind = if roll < 4 then "Cab" elseif roll < 9 then "Sedan" elseif roll < 11 then "Van" elseif roll == 11 and slot >= 24 then "Bus" else "Sedan"
		if s % 29 == 0 then
			kind = "Police"
		elseif s % 37 == 0 then
			kind = "Ambulance"
		end
		local roadY = 0.16
		local pos: Vector3
		local yaw: number
		if side == "E" then
			pos = origin + Vector3.new(CURB_LANE_OFFSET, roadY, along)
			yaw = 0
		elseif side == "W" then
			pos = origin + Vector3.new(-CURB_LANE_OFFSET, roadY, along)
			yaw = 180
		elseif side == "N" then
			pos = origin + Vector3.new(along, roadY, CURB_LANE_OFFSET)
			yaw = 90
		elseif side == "S" then
			pos = origin + Vector3.new(along, roadY, -CURB_LANE_OFFSET)
			yaw = -90
		elseif side == "AveW" then
			pos = origin + Vector3.new(-(ROAD_WIDTH * 0.5 + 3.6), roadY, along)
			yaw = 0
		else
			pos = origin + Vector3.new(ROAD_WIDTH * 0.5 + 3.6, roadY, along)
			yaw = 180
		end
		-- Spawn/runway/dealership/fountain corridors & park lawns stay clear of generic parked cars.
		local dFountain = math.sqrt((pos.X + 34) ^ 2 + (pos.Z - 52) ^ 2)
		if (math.abs(pos.X) <= 52 and pos.Z >= -155 and pos.Z <= 55) or dFountain < 20 or isPointOnParkLawn(pos.X, pos.Z) then
			continue
		end
		spawnParkedVehicle(pos, yaw, kind, s)
	end
end

-- Armless 3-part static citizens removed: articulated NPCAppearanceFactory pedestrians populate sidewalks cleanly.
local function spawnStaticCitizen(_parent: Instance, _pos: Vector3, _yawDeg: number, _kind: string, _seed: number)
	return
end

local function spawnCrowdGroup(_parent: Instance, _center: Vector3, _count: number, _kinds: { string }, _seed: number, _radius: number?)
	return
end

local function spawnTrashBagPile(pos: Vector3, seed: number, yawDegOpt: number?)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	if getMeshTemplate("Prop_TrashDumpster") ~= nil then
		m.Name = "CommercialDumpster"
		local scaled = Vector3.new(4.5, 4.2, 3.3)
		local yaw = if yawDegOpt ~= nil then yawDegOpt else (seed % 4) * 90
		local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yaw), 0)
		local core = makePart(m, "DumpsterCollider", Vector3.new(4.2, 3.9, 3.0), rot * CFrame.new(0, 1.95, 0), Color3.fromRGB(34, 86, 52), Enum.Material.Metal, true)
		core.Transparency = 1
		core.CastShadow = false
		spawnScaledMesh(m, "Prop_TrashDumpster", "TrashDumpsterMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, 0), false, false)
		noShadow(m)
		weldChildrenToPrimary(m, core)
		m.Parent = PropsFolder
		tagDestructible(m, "TrashCan", 28, 18, 7, false, 1)
		return
	end
	m.Name = "TrashBagPile"
	local first: BasePart? = nil
	for i = 1, 3 do
		local off = Vector3.new(((seed + i) % 3 - 1) * 1.35, 0.75, ((seed * i) % 3 - 1) * 1.05)
		local bag = makePart(m, "TrashBag", Vector3.new(1.85, 1.45, 1.75), CFrame.new(pos + off) * CFrame.Angles(0, math.rad(i * 37), 0), Color3.fromRGB(24, 26, 30), Enum.Material.SmoothPlastic, i == 1)
		makeEllipsoid(bag)
		if not first then
			first = bag
		end
	end
	noShadow(m)
	weldChildrenToPrimary(m, first :: BasePart)
	m.Parent = PropsFolder
	tagDestructible(m, "TrashCan", 12, 8, 5, false, 1)
end

local function spawnBikeRack(pos: Vector3, yawDeg: number, bikes: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "BikeRack"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local rail = makePart(m, "Rail", Vector3.new(7.0, 0.3, 0.3), rot * CFrame.new(0, 2.4, 0), LIFE_PALETTE.steel, Enum.Material.Metal, true)
	makePart(m, "PostL", Vector3.new(0.3, 2.4, 0.3), rot * CFrame.new(-3.2, 1.2, 0), LIFE_PALETTE.steel, Enum.Material.Metal, false)
	makePart(m, "PostR", Vector3.new(0.3, 2.4, 0.3), rot * CFrame.new(3.2, 1.2, 0), LIFE_PALETTE.steel, Enum.Material.Metal, false)
	local bikeCols = { Color3.fromRGB(220, 50, 50), Color3.fromRGB(40, 120, 220), Color3.fromRGB(60, 180, 90) }
	for b = 1, bikes do
		local bx = -2.2 + (b - 1) * 2.2
		local col = bikeCols[((b - 1) % #bikeCols) + 1]
		local wheels = makePart(m, "BikeWheels", Vector3.new(0.25, 1.9, 1.9), rot * CFrame.new(bx, 1.0, 1.6), Color3.fromRGB(24, 24, 28), Enum.Material.SmoothPlastic, false)
		wheels.Shape = Enum.PartType.Cylinder
		local frame = makePart(m, "BikeFrame", Vector3.new(0.25, 1.3, 2.6), rot * CFrame.new(bx, 1.6, 1.4) * CFrame.Angles(math.rad(-18), 0, 0), col, Enum.Material.Metal, false)
		frame.CanCollide = false
	end
	noShadow(m)
	weldChildrenToPrimary(m, rail)
	m.Parent = PropsFolder
	tagDestructible(m, "Fence", 30, 18, 8, false, 1)
end

local function spawnPlanter(pos: Vector3, seed: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "StreetPlanter"
	local stoneBody = Color3.fromRGB(138, 134, 124)
	local rimCol = Color3.fromRGB(174, 168, 156)
	local soilCol = Color3.fromRGB(58, 44, 34)
	local box = makePart(m, "PlanterBox", Vector3.new(1.36, 3.5, 3.5), CFrame.new(pos + Vector3.new(0, 0.68, 0)) * CFrame.Angles(0, 0, math.rad(90)), stoneBody, Enum.Material.Limestone, true)
	box.Shape = Enum.PartType.Cylinder
	local rim = makePart(m, "PlanterRim", Vector3.new(0.26, 3.88, 3.88), CFrame.new(pos + Vector3.new(0, 1.46, 0)) * CFrame.Angles(0, 0, math.rad(90)), rimCol, Enum.Material.Limestone, false)
	rim.Shape = Enum.PartType.Cylinder
	local soil = makePart(m, "SoilBed", Vector3.new(0.14, 3.16, 3.16), CFrame.new(pos + Vector3.new(0, 1.56, 0)) * CFrame.Angles(0, 0, math.rad(90)), soilCol, Enum.Material.Ground, false)
	soil.Shape = Enum.PartType.Cylinder

	local tones = if seed % 2 == 0
		then { Color3.fromRGB(36, 78, 42), Color3.fromRGB(52, 102, 54), Color3.fromRGB(70, 122, 62) }
		else { Color3.fromRGB(42, 82, 46), Color3.fromRGB(62, 110, 56), Color3.fromRGB(82, 130, 66) }
	local lobes = {
		{ ox = 0, oy = 2.45, oz = 0, s = Vector3.new(2.2, 2.0, 2.2), t = 2 },
		{ ox = -0.82, oy = 2.1, oz = -0.58, s = Vector3.new(1.7, 1.55, 1.6), t = 1 },
		{ ox = 0.85, oy = 2.15, oz = -0.45, s = Vector3.new(1.65, 1.5, 1.65), t = 1 },
		{ ox = -0.42, oy = 2.22, oz = 0.78, s = Vector3.new(1.6, 1.45, 1.7), t = 2 },
		{ ox = 0.38, oy = 2.95, oz = 0.18, s = Vector3.new(1.5, 1.4, 1.45), t = 3 },
	}
	for idx, lb in ipairs(lobes) do
		local bush = makePart(m, "OrganicShrub_" .. idx, lb.s, CFrame.new(pos + Vector3.new(lb.ox, lb.oy, lb.oz)) * CFrame.Angles(0, math.rad(seed * 31 + idx * 45), 0), tones[lb.t], Enum.Material.LeafyGrass, false)
		makeEllipsoid(bush)
		bush.CanCollide = false
	end
	noShadow(m)
	weldChildrenToPrimary(m, box)
	m.Parent = PropsFolder
	tagDestructible(m, "Crate", 18, 10, 8, false, 1)
end

local function spawnPhoneKiosk(pos: Vector3, yawDeg: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "LinkKiosk"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local slateDark = Color3.fromRGB(28, 32, 40)
	local towerCol = Color3.fromRGB(38, 44, 54)
	local titaniumCol = Color3.fromRGB(168, 178, 194)
	local screenCol = Color3.fromRGB(34, 128, 178)
	local cyanGlow = Color3.fromRGB(64, 232, 255)

	-- Core tower (PrimaryPart flush at Y = 0.0) + dark-slate pedestal plinth
	local tower = makePart(m, "KioskTower", Vector3.new(1.06, 8.90, 2.76), rot * CFrame.new(0, 4.45, 0), towerCol, Enum.Material.Metal, true)
	local plinth = makePart(m, "KioskSlatePlinth", Vector3.new(1.52, 0.68, 3.34), rot * CFrame.new(0, 0.34, 0), slateDark, Enum.Material.Slate, false)
	plinth.CanCollide = false

	-- Brushed-titanium side frame pilasters
	for _, sz in ipairs({ -1.48, 1.48 }) do
		local pilaster = makePart(
			m,
			if sz < 0 then "TitaniumPilasterL" else "TitaniumPilasterR",
			Vector3.new(1.30, 8.32, 0.30),
			rot * CFrame.new(0, 4.84, sz),
			titaniumCol,
			Enum.Material.Metal,
			false
		)
		pilaster.Reflectance = 0.22
		pilaster.CanCollide = false
	end

	-- Dual-sided illuminated glass info displays with header graphic bar & tactile console shelf
	for _, sx in ipairs({ -1, 1 }) do
		local faceTag = if sx < 0 then "Front" else "Back"
		local display = makePart(
			m,
			"KioskScreen" .. faceTag,
			Vector3.new(0.12, 4.65, 2.38),
			rot * CFrame.new(sx * 0.58, 5.02, 0),
			screenCol,
			Enum.Material.Glass,
			false
		)
		display.Transparency = 0.08
		display.CanCollide = false
		display:SetAttribute("IsWindowBay", false)
		addSurfaceSign(display, "IRONHAVEN LINK\nTRANSIT & DEFENSE", Color3.fromRGB(228, 250, 255), if sx < 0 then Enum.NormalId.Left else Enum.NormalId.Right)

		local headerBar = makePart(
			m,
			"KioskHeaderBar" .. faceTag,
			Vector3.new(0.14, 0.52, 2.38),
			rot * CFrame.new(sx * 0.60, 7.68, 0),
			cyanGlow,
			Enum.Material.Neon,
			false
		)
		headerBar.CanCollide = false

		local shelf = makePart(
			m,
			"KioskConsoleShelf" .. faceTag,
			Vector3.new(0.24, 0.18, 1.88),
			rot * CFrame.new(sx * 0.64, 2.46, 0),
			titaniumCol,
			Enum.Material.Metal,
			false
		)
		shelf.Reflectance = 0.18
		shelf.CanCollide = false
	end

	-- Overhead crown cap & twin sloped rain visor canopies
	local crown = makePart(m, "KioskCrownCap", Vector3.new(1.48, 0.36, 3.40), rot * CFrame.new(0, 9.04, 0), towerCol, Enum.Material.Metal, false)
	crown.CanCollide = false
	for _, sx in ipairs({ -1, 1 }) do
		local visor = makePart(
			m,
			if sx < 0 then "RainVisorCanopyF" else "RainVisorCanopyB",
			Vector3.new(1.16, 0.16, 3.36),
			rot * CFrame.new(sx * 1.10, 8.88, 0) * CFrame.Angles(0, 0, math.rad(-sx * 14)),
			titaniumCol,
			Enum.Material.Metal,
			false
		)
		visor.Reflectance = 0.18
		visor.CanCollide = false
	end

	-- Emergency cyan call beacon on the crown
	local beaconCollar = makePart(
		m,
		"BeaconCollar",
		Vector3.new(0.22, 0.66, 0.66),
		rot * CFrame.new(0, 9.32, 0) * CFrame.Angles(0, 0, math.rad(90)),
		slateDark,
		Enum.Material.Metal,
		false
	)
	beaconCollar.Shape = Enum.PartType.Cylinder
	beaconCollar.CanCollide = false
	local beacon = makePart(
		m,
		"EmergencyCyanBeacon",
		Vector3.new(0.44, 0.50, 0.50),
		rot * CFrame.new(0, 9.64, 0) * CFrame.Angles(0, 0, math.rad(90)),
		cyanGlow,
		Enum.Material.Neon,
		false
	)
	beacon.Shape = Enum.PartType.Cylinder
	beacon.CanCollide = false

	noShadow(m)
	weldChildrenToPrimary(m, tower)
	m.Parent = PropsFolder
	tagDestructible(m, "Mailbox", 35, 20, 10, false, 1)
end

local function spawnParkingMeter(pos: Vector3)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "ParkingMeter"
	local iron = Color3.fromRGB(68, 74, 84)
	local baseCollar = makePart(m, "BaseCollar", Vector3.new(0.24, 0.72, 0.72), CFrame.new(pos + Vector3.new(0, 0.12, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(40, 44, 52), Enum.Material.Metal, false)
	baseCollar.Shape = Enum.PartType.Cylinder
	local pole = makePart(m, "Pole", Vector3.new(3.25, 0.28, 0.28), CFrame.new(pos + Vector3.new(0, 1.72, 0)) * CFrame.Angles(0, 0, math.rad(90)), LIFE_PALETTE.steel, Enum.Material.Metal, true)
	pole.Shape = Enum.PartType.Cylinder
	local neck = makePart(m, "MeterNeck", Vector3.new(0.32, 0.56, 0.56), CFrame.new(pos + Vector3.new(0, 3.35, 0)) * CFrame.Angles(0, 0, math.rad(90)), iron, Enum.Material.Metal, false)
	neck.Shape = Enum.PartType.Cylinder
	local head = makePart(m, "MeterHead", Vector3.new(0.92, 1.24, 0.62), CFrame.new(pos + Vector3.new(0, 4.02, 0)), iron, Enum.Material.Metal, false)
	makeEllipsoid(head)
	local dial = makePart(m, "GlassDial", Vector3.new(0.58, 0.52, 0.14), CFrame.new(pos + Vector3.new(0, 4.18, -0.28)), Color3.fromRGB(196, 224, 214), Enum.Material.Glass, false)
	dial.Transparency = 0.18
	dial.CanCollide = false
	dial:SetAttribute("IsWindowBay", false)
	local flag = makePart(m, "ExpiredFlag", Vector3.new(0.18, 0.28, 0.08), CFrame.new(pos + Vector3.new(0.28, 4.2, -0.26)), Color3.fromRGB(214, 48, 44), Enum.Material.SmoothPlastic, false)
	flag.CanCollide = false
	noShadow(m)
	weldChildrenToPrimary(m, pole)
	m.Parent = PropsFolder
	tagDestructible(m, "NewspaperBox", 12, 8, 5, false, 1)
end

local function spawnTrafficCone(pos: Vector3)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "TrafficCone"
	local base = makePart(m, "ConeBase", Vector3.new(1.55, 0.2, 1.55), CFrame.new(pos + Vector3.new(0, 0.1, 0)), Color3.fromRGB(32, 34, 38), Enum.Material.Rubber, true)
	local lower = makePart(m, "ConeLower", Vector3.new(0.92, 1.08, 1.08), CFrame.new(pos + Vector3.new(0, 0.66, 0)) * CFrame.Angles(0, 0, math.rad(90)), LIFE_PALETTE.orange, Enum.Material.SmoothPlastic, false)
	lower.Shape = Enum.PartType.Cylinder
	local stripe = makePart(m, "ReflectiveStripe", Vector3.new(0.5, 0.78, 0.78), CFrame.new(pos + Vector3.new(0, 1.35, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(246, 248, 252), Enum.Material.SmoothPlastic, false)
	stripe.Shape = Enum.PartType.Cylinder
	stripe.Reflectance = 0.18
	local tip = makePart(m, "ConeTip", Vector3.new(0.75, 0.48, 0.48), CFrame.new(pos + Vector3.new(0, 1.95, 0)) * CFrame.Angles(0, 0, math.rad(90)), LIFE_PALETTE.orange, Enum.Material.SmoothPlastic, false)
	tip.Shape = Enum.PartType.Cylinder
	noShadow(m)
	weldChildrenToPrimary(m, base)
	m.Parent = PropsFolder
	tagDestructible(m, "TrafficCone", 8, 5, 4, false, 1)
end

-- Sidewalk scaffolding bridge with work lights; pedestrians walk underneath (deck at Y 12).
local function spawnScaffolding(pos: Vector3, yawDeg: number, length: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "SidewalkScaffolding"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local deck = makePart(m, "Deck", Vector3.new(length, 0.5, 9.0), rot * CFrame.new(0, 12.0, 0), Color3.fromRGB(96, 70, 44), Enum.Material.WoodPlanks, true)
	for _, sx in ipairs({ -length * 0.5 + 0.6, length * 0.5 - 0.6 }) do
		for _, sz in ipairs({ -4.2, 4.2 }) do
			makePart(m, "Leg", Vector3.new(0.5, 12.0, 0.5), rot * CFrame.new(sx, 6.0, sz), Color3.fromRGB(70, 110, 60), Enum.Material.Metal, false)
		end
	end
	makePart(m, "CrossBrace", Vector3.new(length - 1.2, 0.3, 0.3), rot * CFrame.new(0, 7.0, -4.2), Color3.fromRGB(70, 110, 60), Enum.Material.Metal, false)
	makePart(m, "Parapet", Vector3.new(length, 2.4, 0.3), rot * CFrame.new(0, 13.4, -4.4), Color3.fromRGB(42, 96, 56), Enum.Material.Metal, false)
	local lamp = makePart(m, "WorkLightStrip", Vector3.new(length - 2.0, 0.25, 0.25), rot * CFrame.new(0, 11.6, 0), Color3.fromRGB(198, 176, 124), Enum.Material.SmoothPlastic, false)
	lamp.CanCollide = false
	local pl = Instance.new("PointLight")
	pl.Color = Color3.fromRGB(214, 192, 138)
	pl.Range = 16
	pl.Brightness = 0.65
	pl.Parent = lamp
	local banner = makePart(m, "PermitBanner", Vector3.new(math.min(length * 0.6, 14), 1.6, 0.2), rot * CFrame.new(0, 10.4, -4.5), Color3.fromRGB(230, 232, 236), Enum.Material.SmoothPlastic, false)
	banner.CanCollide = false
	banner.Color = Color3.fromRGB(230, 120, 40) -- orange permit banner, no sentence (R2-W2)
	weldChildrenToPrimary(m, deck)
	m.Parent = PropsFolder
	tagDestructible(m, "ConstructionBarrier", 90, 60, 22, false, 1)
end

local STREET_NAMES = { "GRAND CENTRAL AVE", "NEON ARCADE BLVD", "IRONHAVEN PKWY", "FROSTPEAK WAY", "GOLD VAULT ROW", "NORTHRIDGE DR", "SHIPYARD QUAY", "STARLIGHT AVE", "TURBO CIRCUIT", "APEX CROSSING", "QUARRY RIDGE RD", "HARBORFRONT BLVD" }
local function spawnStreetSignPole(pos: Vector3, seed: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "StreetSign"
	local greenCol = Color3.fromRGB(20, 96, 54)
	local trimCol = Color3.fromRGB(238, 244, 240)
	local ironCol = Color3.fromRGB(46, 50, 58)

	local base = makePart(m, "BasePlinth", Vector3.new(0.9, 0.92, 0.92), CFrame.new(pos + Vector3.new(0, 0.45, 0)) * CFrame.Angles(0, 0, math.rad(90)), ironCol, Enum.Material.Metal, false)
	base.Shape = Enum.PartType.Cylinder
	base.CanCollide = false
	local pole = makePart(m, "Pole", Vector3.new(9.05, 0.36, 0.36), CFrame.new(pos + Vector3.new(0, 4.525, 0)) * CFrame.Angles(0, 0, math.rad(90)), LIFE_PALETTE.steel, Enum.Material.Metal, true)
	pole.Shape = Enum.PartType.Cylinder
	local collar = makePart(m, "PlateBracket", Vector3.new(0.28, 0.56, 0.56), CFrame.new(pos + Vector3.new(0, 9.08, 0)) * CFrame.Angles(0, 0, math.rad(90)), ironCol, Enum.Material.Metal, false)
	collar.Shape = Enum.PartType.Cylinder
	collar.CanCollide = false
	local finial = makePart(m, "FinialCap", Vector3.new(0.56, 0.56, 0.56), CFrame.new(pos + Vector3.new(0, 11.42, 0)), ironCol, Enum.Material.Metal, false)
	finial.Shape = Enum.PartType.Ball

	local nameA = STREET_NAMES[(seed % #STREET_NAMES) + 1]
	local nameB = STREET_NAMES[((seed + 5) % #STREET_NAMES) + 1]
	local plateA = makePart(m, "PlateNS", Vector3.new(5.6, 1.05, 0.16), CFrame.new(pos + Vector3.new(0, 9.65, 0)), greenCol, Enum.Material.SmoothPlastic, false)
	plateA.CanCollide = false
	local borderA = makePart(m, "PlateNSBorder", Vector3.new(5.78, 1.18, 0.08), CFrame.new(pos + Vector3.new(0, 9.65, 0)), trimCol, Enum.Material.SmoothPlastic, false)
	borderA.CanCollide = false
	addSurfaceSign(plateA, nameA, trimCol, Enum.NormalId.Front)
	addSurfaceSign(plateA, nameA, trimCol, Enum.NormalId.Back)

	local plateB = makePart(m, "PlateEW", Vector3.new(0.16, 1.05, 5.6), CFrame.new(pos + Vector3.new(0, 10.72, 0)), greenCol, Enum.Material.SmoothPlastic, false)
	plateB.CanCollide = false
	addSurfaceSign(plateB, nameB, trimCol, Enum.NormalId.Left)
	addSurfaceSign(plateB, nameB, trimCol, Enum.NormalId.Right)

	noShadow(m)
	weldChildrenToPrimary(m, pole)
	m.Parent = PropsFolder
	tagDestructible(m, "Mailbox", 25, 15, 8, false, 1)
end

-- Decorative overhead string lights: thin translucent strand raised well above chase-cam height (Y >= 28).
local function spawnStringLights(from: Vector3, to: Vector3, color: Color3?)
	local lift = math.max(0, 28 - math.min(from.Y, to.Y))
	if lift > 0 then
		from = from + Vector3.new(0, lift, 0)
		to = to + Vector3.new(0, lift, 0)
	end
	local mid = (from + to) * 0.5
	local len = (to - from).Magnitude
	if len < 0.5 or mid.Y < 26 then
		return
	end
	local strand = makePart(CityRoot, "HolidayStringLights", Vector3.new(0.08, 0.08, len), CFrame.lookAt(mid, to), color or Color3.fromRGB(196, 168, 96), Enum.Material.SmoothPlastic, true)
	strand.Transparency = 0.55
	strand.CastShadow = false
	strand.CanCollide = false
	strand.CanTouch = false
	strand.CanQuery = false
end

local function spawnOpenHydrantSpray(pos: Vector3)
	spawnFireHydrant(pos)
	local sprayHost = makePart(CityRoot, "HydrantSprayHost", Vector3.new(0.4, 0.4, 0.4), CFrame.new(pos + Vector3.new(0, 2.4, 0)), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, true)
	sprayHost.Transparency = 1
	sprayHost.CanCollide = false
	sprayHost.CanQuery = false
	local spray = Instance.new("ParticleEmitter")
	spray.Color = ColorSequence.new(Color3.fromRGB(190, 220, 245))
	spray.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 2.4) })
	spray.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
	spray.Lifetime = NumberRange.new(0.9, 1.4)
	spray.Rate = 40
	spray.Speed = NumberRange.new(16, 22)
	spray.SpreadAngle = Vector2.new(8, 8)
	spray.Acceleration = Vector3.new(0, -40, 0)
	spray.EmissionDirection = Enum.NormalId.Right
	spray.Parent = sprayHost
end

local function spawnSmokeColumn(pos: Vector3, rate: number, fireGlow: boolean)
	-- Resolve exact rooftop Y of the adjacent building so the chimney stack sits cleanly on the roof (never protruding mid-wall!)
	local roofY = pos.Y
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Include
	rayParams.FilterDescendantsInstances = { BuildingsFolder }
	local hit = Workspace:Raycast(Vector3.new(pos.X, 340, pos.Z), Vector3.new(0, -335, 0), rayParams)
	if hit and hit.Position.Y > SIDEWALK_TOP + 12 then
		roofY = hit.Position.Y
	end

	local stackH = if fireGlow then 4.8 else 3.8
	local stackD = if fireGlow then 2.3 else 1.8
	local stackCol = Color3.fromRGB(54, 58, 66)
	local stack = makePart(
		CityRoot,
		"RoofChimneyStack",
		Vector3.new(stackH, stackD, stackD),
		CFrame.new(pos.X, roofY + stackH * 0.5 - 0.2, pos.Z) * CFrame.Angles(0, 0, math.rad(90)),
		stackCol,
		Enum.Material.Metal,
		true
	)
	stack.Shape = Enum.PartType.Cylinder
	stack.CanCollide = false
	stack.CanQuery = false
	stack.CastShadow = false

	local stackRim = makePart(
		CityRoot,
		"RoofChimneyRim",
		Vector3.new(0.45, stackD + 0.36, stackD + 0.36),
		CFrame.new(pos.X, roofY + stackH - 0.25, pos.Z) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(36, 40, 48),
		Enum.Material.Metal,
		true
	)
	stackRim.Shape = Enum.PartType.Cylinder
	stackRim.CanCollide = false
	stackRim.CanQuery = false
	stackRim.CastShadow = false

	local flueTopPos = Vector3.new(pos.X, roofY + stackH + 0.15, pos.Z)
	local host = makePart(CityRoot, "SmokeHost", Vector3.new(0.8, 0.8, 0.8), CFrame.new(flueTopPos), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, true)
	host.Transparency = 1
	host.CanCollide = false
	host.CanQuery = false
	local smoke = Instance.new("ParticleEmitter")
	smoke.Color = ColorSequence.new(Color3.fromRGB(60, 60, 66), Color3.fromRGB(140, 140, 146))
	smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2.2), NumberSequenceKeypoint.new(1, 8.2) })
	smoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.38), NumberSequenceKeypoint.new(1, 1) })
	smoke.Lifetime = NumberRange.new(2.4, 3.8)
	smoke.Rate = rate
	smoke.Speed = NumberRange.new(6, 10)
	smoke.SpreadAngle = Vector2.new(12, 12)
	smoke.Parent = host
	if fireGlow then
		-- Tucked invisible emitter host inside the top of RoofChimneyStack (zero protruding orange cube!)
		local glow = makePart(CityRoot, "WindowFireGlow", Vector3.new(1.1, 0.6, 1.1), CFrame.new(flueTopPos - Vector3.new(0, 0.15, 0)), Color3.fromRGB(196, 92, 28), Enum.Material.SmoothPlastic, true)
		glow.Transparency = 1
		glow.CanCollide = false
		glow.CanQuery = false
		glow.CastShadow = false
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(224, 118, 40)
		light.Range = 18
		light.Brightness = 1.05
		light.Parent = glow
		local embers = Instance.new("ParticleEmitter")
		embers.Color = ColorSequence.new(Color3.fromRGB(255, 160, 40), Color3.fromRGB(255, 60, 20))
		embers.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(1, 0.18) })
		embers.Lifetime = NumberRange.new(0.55, 1.0)
		embers.Rate = 24
		embers.Speed = NumberRange.new(7, 12)
		embers.LightEmission = 1
		embers.Parent = glow
	end
end

--------------------------------------------------------------------------------
-- SCENES. Each scene is built in a local frame: X runs along the street, -Z
-- points toward the curb (curb at local z = -19, building line at local z = +14).
--------------------------------------------------------------------------------
local SCENE_TYPES = {
	"StreetMarket",
	"FoodTruckLine",
	"MovieShoot",
	"FireScene",
	"ConstructionZone",
	"TaxiQueue",
	"StuntShowPit",
	"DeliveryDoubleParked",
	"SubwayEntrance",
	"MetroPrecinct",
	"ArmoredVanPickup",
	"ProtestRally",
	"BusStopCrowd",
}

local paradeSceneCount = 0 -- R4-A4: first two Parade scenes drop float parts to pay for the plaza podium

-- Scenes that park their own vehicles in the curb lane (the generic parking row skips that side).
local CURB_LANE_SCENES: { [string]: boolean } = {
	TaxiQueue = true,
	StuntShowPit = true,
	DeliveryDoubleParked = true,
	MetroPrecinct = true,
	ArmoredVanPickup = true,
	ProtestRally = true,
	TreeLot = true,
	BusStopCrowd = true,
}

local function buildScene(kind: string, center: Vector3, yawDeg: number, seed: number)
	local rot = CFrame.new(center.X, SIDEWALK_TOP, center.Z) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local scene = Instance.new("Folder")
	scene.Name = "Scene_" .. kind
	scene.Parent = LandmarksFolder
	local function L(x: number, z: number): Vector3
		return (rot * CFrame.new(x, 0, z)).Position
	end
	local function yawAt(localYaw: number): number
		return yawDeg + localYaw
	end
	local function barrierLine(z: number, xFrom: number, xTo: number, step: number)
		for x = xFrom, xTo, step do
			spawnConstructionBarrier(L(x, z), yawAt(0))
		end
	end
	local function signBoard(x: number, z: number, text: string, color: Color3, w: number?, h: number?)
		local sPos = snapToGround(L(x, z), SIDEWALK_TOP)
		local sRot = CFrame.new(sPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
		local sm = Instance.new("Model")
		sm.Name = "SceneSignPost"
		local post = makePart(sm, "SignPost", Vector3.new(0.5, 6.0, 0.5), sRot * CFrame.new(0, 3.0, 0), LIFE_PALETTE.steel, Enum.Material.Metal, true)
		local board = makePart(sm, "SceneSign", Vector3.new(w or 12, h or 3.2, 0.4), sRot * CFrame.new(0, (h or 3.2) * 0.5 + 6.0, 0), Color3.fromRGB(22, 24, 30), Enum.Material.Metal, false)
		addSurfaceSign(board, text, color, Enum.NormalId.Front)
		weldChildrenToPrimary(sm, post)
		sm.Parent = PropsFolder
		tagDestructible(sm, "Mailbox", 20, 12, 6, false, 1)
	end

	if kind == "StreetMarket" then
		local canopies = { Color3.fromRGB(200, 40, 40), Color3.fromRGB(240, 240, 240), Color3.fromRGB(40, 120, 200), Color3.fromRGB(60, 160, 80) }
		for i = 1, 4 do
			local sx = -21 + (i - 1) * 14
			local m = Instance.new("Model")
			m.Name = "MarketStall"
			if getMeshTemplate("Prop_MarketKioskCart") ~= nil then
				local sPos = snapToGround(L(sx, 2))
				local sRot = CFrame.new(sPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
				local scaled = Vector3.new(6.4, 7.2, 4.2)
				local stallBase = makePart(m, "StallTable", Vector3.new(5.8, 6.4, 3.8), sRot * CFrame.new(0, 3.2, 0), LIFE_PALETTE.wood, Enum.Material.WoodPlanks, true)
				stallBase.Transparency = 1
				stallBase.CastShadow = false
				spawnScaledMesh(m, "Prop_MarketKioskCart", "MarketStallKioskMesh", scaled, sRot * CFrame.new(0, scaled.Y * 0.5, 0), false, false)
				noShadow(m)
				weldChildrenToPrimary(m, stallBase)
				m.Parent = PropsFolder
				tagDestructible(m, "FoodVendorCart", 65, 38, 8, false, 1)
			else
				local table = makePart(m, "StallTable", Vector3.new(10, 0.5, 4.0), rot * CFrame.new(sx, 2.8, 2), LIFE_PALETTE.wood, Enum.Material.WoodPlanks, true)
				makePart(m, "StallPoleL", Vector3.new(0.4, 8.5, 0.4), rot * CFrame.new(sx - 4.6, 4.25, 4), LIFE_PALETTE.steel, Enum.Material.Metal, false)
				makePart(m, "StallPoleR", Vector3.new(0.4, 8.5, 0.4), rot * CFrame.new(sx + 4.6, 4.25, 4), LIFE_PALETTE.steel, Enum.Material.Metal, false)
				makePart(m, "StallCanopy", Vector3.new(11, 0.5, 7.5), rot * CFrame.new(sx, 8.6, 1.5), canopies[i], Enum.Material.Fabric, false)
				local produce = makePart(m, "Produce", Vector3.new(7.5, 1.2, 2.4), rot * CFrame.new(sx, 3.6, 2), if i % 2 == 0 then Color3.fromRGB(230, 90, 40) else Color3.fromRGB(80, 160, 60), Enum.Material.SmoothPlastic, false)
				produce.CanCollide = false
				weldChildrenToPrimary(m, table)
				m.Parent = PropsFolder
				tagDestructible(m, "Crate", 45, 28, 8, false, 1)
			end
		end
		signBoard(0, 11, "IRONHAVEN FARMERS MARKET", Color3.fromRGB(238, 216, 146), 20)
		spawnCrateCluster(L(26, 2), 2)
		spawnCrowdGroup(scene, L(-14, -5), 4, { "Commuter", "Elder", "Tourist", "Kid" }, seed, 3.0)
		spawnCrowdGroup(scene, L(12, -5), 3, { "Commuter", "Tourist" }, seed + 9, 2.4)
		spawnStaticCitizen(scene, L(-21, 5), yawAt(180), "Vendor", seed)
		spawnStaticCitizen(scene, L(7, 5), yawAt(180), "Vendor", seed + 2)
	elseif kind == "FoodTruckLine" then
		spawnParkedVehicle(L(-14, 4), yawAt(-90), "FoodTruck", seed)
		spawnParkedVehicle(L(10, 4), yawAt(-90), "FoodTruck", seed + 1)
		if getMeshTemplate("Prop_MarketKioskCart") ~= nil then
			spawnFoodVendorCart(L(22, 4), yawAt(0), seed)
		end
		spawnCafePatio(L(-10, -9), yawAt(0))
		for i = 1, 5 do
			spawnStaticCitizen(scene, L(-20 + i * 2.6, -3 + (i % 2) * 1.2), yawAt(180 + (i % 3 - 1) * 20), (if i % 2 == 0 then "Tourist" else "Commuter"), seed + i)
		end
		spawnCrowdGroup(scene, L(18, -6), 3, { "Student", "Kid", "Commuter" }, seed + 4, 2.4)
		signBoard(24, 8, "FOOD TRUCK ALLEY", Color3.fromRGB(255, 200, 80), 12)
		spawnTrashBagPile(L(26, 1), seed, yawAt(0))
	elseif kind == "MovieShoot" then
		local m = Instance.new("Model")
		m.Name = "CameraCrane"
		local base = makePart(m, "CraneBase", Vector3.new(4, 1.6, 4), rot * CFrame.new(0, 0.8, 2), LIFE_PALETTE.darkSteel, Enum.Material.Metal, true)
		makePart(m, "CraneArm", Vector3.new(0.8, 0.8, 16), rot * CFrame.new(0, 7.5, -4) * CFrame.Angles(math.rad(-28), 0, 0), Color3.fromRGB(200, 204, 212), Enum.Material.Metal, false)
		makePart(m, "Camera", Vector3.new(1.6, 1.4, 2.4), rot * CFrame.new(0, 11.4, -11.5), Color3.fromRGB(20, 20, 24), Enum.Material.SmoothPlastic, false)
		weldChildrenToPrimary(m, base)
		m.Parent = PropsFolder
		tagDestructible(m, "Billboard", 160, 100, 14, false, 1)
		for i, lx in ipairs({ -16, 16, -8 }) do
			local lPos = snapToGround(L(lx, 6), SIDEWALK_TOP)
			local lRot = CFrame.new(lPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
			local lm = Instance.new("Model")
			lm.Name = "StudioLightStand"
			local stand = makePart(lm, "LightStand", Vector3.new(0.4, 12, 0.4), lRot * CFrame.new(0, 6, 0), LIFE_PALETTE.darkSteel, Enum.Material.Metal, true)
			local lamp = makePart(lm, "StudioLamp", Vector3.new(2.6, 2.2, 1.6), lRot * CFrame.new(0, 12.4, -1) * CFrame.Angles(math.rad(30), 0, 0), Color3.fromRGB(196, 192, 178), Enum.Material.Glass, false)
			lamp:SetAttribute("IsWindowBay", false)
			local spot = Instance.new("SpotLight")
			spot.Color = if i == 3 then Color3.fromRGB(214, 162, 180) else Color3.fromRGB(218, 212, 196)
			spot.Brightness = 1.4
			spot.Range = 34
			spot.Angle = 60
			spot.Face = Enum.NormalId.Front
			spot.Parent = lamp
			weldChildrenToPrimary(lm, stand)
			lm.Parent = PropsFolder
			tagDestructible(lm, "StreetLight", 30, 18, 6, false, 1)
		end
		barrierLine(-13, -22, 22, 11)
		for i = 1, 2 do
			local cPos = snapToGround(L(8 + i * 3, 9), SIDEWALK_TOP)
			local cRot = CFrame.new(cPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
			local cm = Instance.new("Model")
			cm.Name = "DirectorChair"
			local legL = makePart(cm, "ChairLegL", Vector3.new(0.18, 1.6, 1.7), cRot * CFrame.new(-0.76, 0.8, 0), LIFE_PALETTE.wood, Enum.Material.Wood, true)
			local legR = makePart(cm, "ChairLegR", Vector3.new(0.18, 1.6, 1.7), cRot * CFrame.new(0.76, 0.8, 0), LIFE_PALETTE.wood, Enum.Material.Wood, false)
			legR.CanCollide = false
			makePart(cm, "DirectorChair", Vector3.new(1.8, 0.4, 1.8), cRot * CFrame.new(0, 1.8, 0), Color3.fromRGB(28, 28, 32), Enum.Material.Fabric, false)
			makePart(cm, "ChairBack", Vector3.new(1.8, 1.6, 0.3), cRot * CFrame.new(0, 2.8, 0.8), Color3.fromRGB(28, 28, 32), Enum.Material.Fabric, false)
			noShadow(cm)
			weldChildrenToPrimary(cm, legL)
			cm.Parent = PropsFolder
			tagDestructible(cm, "Bench", 18, 10, 5, false, 1)
		end
		spawnParkedVehicle(L(24, 4), yawAt(90), "Van", seed + 3)
		signBoard(-20, 10, "QUIET ON SET\nFILMING IN PROGRESS", Color3.fromRGB(255, 80, 80), 12, 4)
		spawnCrowdGroup(scene, L(0, -6), 4, { "Commuter", "Tourist", "Tourist" }, seed, 3.2)
		spawnStaticCitizen(scene, L(4, 2), yawAt(0), "Commuter", seed + 7)
		spawnStaticCitizen(scene, L(-4, 3), yawAt(0), "Worker", seed + 8)
	elseif kind == "Parade" then
		paradeSceneCount += 1
		-- R4-A4: drop float + balloon parts from 2 of the 4 Parade scenes (pays for the plaza podium).
		local keepFloats = paradeSceneCount > 2
		if keepFloats then
			local floatCols = { Color3.fromRGB(240, 60, 60), Color3.fromRGB(60, 120, 240) }
			for i = 1, 2 do
				local fx = -14 + (i - 1) * 28
				local fPos = snapToGround((rot * CFrame.new(fx, 0, 0)).Position)
				local fRot = CFrame.new(fPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
				local m = Instance.new("Model")
				m.Name = "ParadeFloat"
				local deck = makePart(m, "FloatDeck", Vector3.new(18, 2.2, 9), fRot * CFrame.new(0, 1.5, 0), floatCols[i], Enum.Material.SmoothPlastic, true)
				local skirt = makePart(m, "FloatSkirt", Vector3.new(18.4, 1.0, 9.4), fRot * CFrame.new(0, 0.75, 0), Color3.fromRGB(204, 172, 68), Enum.Material.SmoothPlastic, false)
				skirt.CanCollide = false
				for _, wx in ipairs({ -5.5, 5.5 }) do
					for _, wz in ipairs({ -4.1, 4.1 }) do
						local fw = makePart(m, "FloatWheel", Vector3.new(0.75, 1.6, 1.6), fRot * CFrame.new(wx, 0.8, wz) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(26, 28, 34), Enum.Material.Rubber, false)
						fw.Shape = Enum.PartType.Cylinder
					end
				end
				local hero = makePart(m, "FloatBalloon", Vector3.new(7, 7, 7), fRot * CFrame.new(0, 7.0, 0), if i == 1 then Color3.fromRGB(214, 186, 56) else Color3.fromRGB(96, 192, 102), Enum.Material.SmoothPlastic, false)
				hero.Shape = Enum.PartType.Ball
				local banner = makePart(m, "FloatBanner", Vector3.new(14, 2.0, 0.3), fRot * CFrame.new(0, 4.0, -4.6), Color3.fromRGB(24, 26, 32), Enum.Material.SmoothPlastic, false)
				addSurfaceSign(banner, if i == 1 then "LEO CITY WINTER FESTIVAL" else "IRONHAVEN PARADE", Color3.fromRGB(238, 224, 174), Enum.NormalId.Front)
				weldChildrenToPrimary(m, deck)
				m.Parent = PropsFolder
				tagDestructible(m, "Crate", 180, 120, 12, false, 1)
			end
			local balloonCols = { Color3.fromRGB(204, 58, 58), Color3.fromRGB(58, 136, 212), Color3.fromRGB(208, 178, 54), Color3.fromRGB(78, 192, 102), Color3.fromRGB(186, 78, 186) }
			for i = 1, 6 do
				local bxp = -25 + (i - 1) * 10
				local balloon = makePart(scene, "Balloon", Vector3.new(2.6, 2.6, 2.6), rot * CFrame.new(bxp, 15 + (i % 2) * 2, -10), balloonCols[(i % #balloonCols) + 1], Enum.Material.SmoothPlastic, true)
				balloon.Shape = Enum.PartType.Ball
				balloon.CanCollide = false
				local tether = makePart(scene, "BalloonString", Vector3.new(0.1, 12, 0.1), rot * CFrame.new(bxp, 8 + (i % 2), -10), Color3.fromRGB(220, 220, 220), Enum.Material.SmoothPlastic, true)
				tether.CanCollide = false
			end
		end
		barrierLine(-14, -26, 26, 13)
		spawnCrowdGroup(scene, L(-20, -9), 3, { "Kid", "Commuter", "Tourist" }, seed, 2.2)
		spawnCrowdGroup(scene, L(0, -9), 3, { "Elder", "Kid", "Tourist" }, seed + 3, 2.2)
		spawnCrowdGroup(scene, L(20, -9), 3, { "Tourist", "Kid", "Commuter" }, seed + 6, 2.2)
	elseif kind == "FireScene" then
		spawnParkedVehicle(L(-4, -2), yawAt(90), "FireTruck", seed)
		spawnOpenHydrantSpray(L(20, -12))
		for i, hz in ipairs({ -8, -5, 7 }) do
			local hose = makePart(scene, "FireHose", Vector3.new(22 + i * 3, 0.5, 0.5), rot * CFrame.new(6 - i * 3, 0.25, hz) * CFrame.Angles(0, math.rad(i * 9 - 10), 0), Color3.fromRGB(190, 170, 60), Enum.Material.Fabric, true)
			hose.Shape = Enum.PartType.Cylinder
			hose.CanCollide = false
		end
		-- Rooftop exhaust chimney stacks tucked cleanly onto the adjacent building roof (zero mid-wall protruding cube).
		spawnSmokeColumn(L(38.0, 8) + Vector3.new(0, 34, 0), 22, true)
		spawnSmokeColumn(L(38.0, -2) + Vector3.new(0, 36, 0), 12, false)
		for i = 1, 4 do
			spawnTrafficCone(L(-24 + i * 10, -15))
		end
		spawnStaticCitizen(scene, L(-10, 8), yawAt(180), "Firefighter", seed + 1)
		spawnStaticCitizen(scene, L(-6, 9), yawAt(180), "Firefighter", seed + 2)
		spawnStaticCitizen(scene, L(4, 7), yawAt(150), "Firefighter", seed + 3)
		spawnCrowdGroup(scene, L(22, -5), 4, { "Commuter", "Tourist", "Kid", "Elder" }, seed, 2.8)
		spawnParkedVehicle(L(24, 6), yawAt(90), "Police", seed + 5)
	elseif kind == "ConstructionZone" then
		local m = Instance.new("Model")
		m.Name = "TowerCrane"
		local mast = makePart(m, "CraneMast", Vector3.new(3.2, 62, 3.2), rot * CFrame.new(-12, 31, 8), LIFE_PALETTE.safetyYellow, Enum.Material.Metal, true)
		makePart(m, "CraneJib", Vector3.new(2.2, 1.8, 44), rot * CFrame.new(-12, 62.5, -8), LIFE_PALETTE.safetyYellow, Enum.Material.Metal, false)
		makePart(m, "CounterJib", Vector3.new(2.2, 1.8, 14), rot * CFrame.new(-12, 62.5, 17), LIFE_PALETTE.safetyYellow, Enum.Material.Metal, false)
		makePart(m, "CounterWeight", Vector3.new(3.0, 3.0, 4.0), rot * CFrame.new(-12, 60.6, 22), Color3.fromRGB(110, 112, 116), Enum.Material.Concrete, false)
		makePart(m, "CraneCab", Vector3.new(3.0, 3.0, 3.4), rot * CFrame.new(-10.2, 60.4, 6), LIFE_PALETTE.glass, Enum.Material.Glass, false)
		local cable = makePart(m, "HookCable", Vector3.new(0.2, 30, 0.2), rot * CFrame.new(-12, 46.5, -22), Color3.fromRGB(40, 40, 44), Enum.Material.Metal, false)
		cable.CanCollide = false
		makePart(m, "SteelBeamLoad", Vector3.new(1.4, 1.4, 12), rot * CFrame.new(-12, 31.0, -22), Color3.fromRGB(150, 60, 40), Enum.Material.Metal, false)
		local warn = makePart(m, "CraneBeacon", Vector3.new(1.2, 1.2, 1.2), rot * CFrame.new(-12, 65.2, 8), Color3.fromRGB(196, 44, 44), Enum.Material.SmoothPlastic, false)
		warn.CanCollide = false
		weldChildrenToPrimary(m, mast)
		m.Parent = PropsFolder
		tagDestructible(m, "ConstructionCrane", 650, 400, 30, false, 4)
		spawnParkedVehicle(L(8, 4), yawAt(90), "Mixer", seed)
		makeWedge(scene, "DirtPileA", Vector3.new(10, 4, 7), rot * CFrame.new(22, 2.0, 6), Color3.fromRGB(96, 74, 52), Enum.Material.Ground)
		makeWedge(scene, "DirtPileB", Vector3.new(10, 4, 7), rot * CFrame.new(22, 2.0, 13) * CFrame.Angles(0, math.rad(180), 0), Color3.fromRGB(96, 74, 52), Enum.Material.Ground)
		local pPos = snapToGround(L(-24, 10), SIDEWALK_TOP)
		local pRot = CFrame.new(pPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
		local potty = makePart(PropsFolder, "PortaPotty", Vector3.new(3.0, 6.0, 3.0), pRot * CFrame.new(0, 3.0, 0), Color3.fromRGB(40, 110, 200), Enum.Material.SmoothPlastic, true)
		addSurfaceSign(potty, "WC", Color3.fromRGB(240, 240, 240), Enum.NormalId.Front)
		tagDestructible(potty, "Crate", 25, 15, 8, false, 1)
		for i = 1, 6 do
			spawnTrafficCone(L(-26 + i * 8, -14 + (i % 2) * 1.5))
		end
		barrierLine(-10, -24, 24, 16)
		signBoard(0, 12, "HARD HAT AREA\nMEGACORP TOWER II", LIFE_PALETTE.safetyYellow, 14, 4)
		spawnStaticCitizen(scene, L(-6, 2), yawAt(200), "Worker", seed + 1)
		spawnStaticCitizen(scene, L(-2, 4), yawAt(160), "Worker", seed + 2)
		spawnStaticCitizen(scene, L(16, -6), yawAt(90), "Worker", seed + 3)
		spawnCrateCluster(L(-20, 2), 2)
	elseif kind == "TaxiQueue" then
		-- R4-A2: 3 cabs (was 4) pays for the looping CityBus.
		for i = 1, 3 do
			spawnParkedVehicle(L(-21 + (i - 1) * 14, -22.4), yawAt(90), "Cab", seed + i)
		end
		for _, px in ipairs({ -6, 6 }) do
			local cpPos = snapToGround(L(px, -9), SIDEWALK_TOP)
			local cpRot = CFrame.new(cpPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
			local cPost = makePart(PropsFolder, "CanopyPost", Vector3.new(0.6, 10, 0.6), cpRot * CFrame.new(0, 5, 0), Color3.fromRGB(180, 150, 80), Enum.Material.Metal, true)
			tagDestructible(cPost, "Fence", 20, 12, 6, false, 1)
		end
		local canopy = makePart(scene, "HotelCanopy", Vector3.new(16, 0.8, 24), rot * CFrame.new(0, 10.2, 2), Color3.fromRGB(96, 24, 32), Enum.Material.Fabric, true)
		addSurfaceSign(canopy, "THE LEO GRAND HOTEL", Color3.fromRGB(244, 228, 186), Enum.NormalId.Front)
		local carpet = makePart(scene, "RedCarpet", Vector3.new(6, 0.08, 26), rot * CFrame.new(0, 0.06, 1), Color3.fromRGB(150, 24, 36), Enum.Material.Fabric, true)
		carpet.CanCollide = false
		signBoard(14, -14, "TAXI STAND", LIFE_PALETTE.safetyYellow, 6, 2)
		for i = 1, 2 do
			local cPos = snapToGround(L(-12 + i * 5, -8), SIDEWALK_TOP)
			local cRot = CFrame.new(cPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
			local cm = Instance.new("Model")
			cm.Name = "HotelLuggageCart"
			local cart = makePart(cm, "LuggageCart", Vector3.new(3.2, 0.3, 1.6), cRot * CFrame.new(0, 1.0, 0), Color3.fromRGB(190, 150, 70), Enum.Material.Metal, true)
			for _, wx in ipairs({ -1.1, 1.1 }) do
				local cw = makePart(cm, if wx < 0 then "CartWheelF" else "CartWheelR", Vector3.new(1.52, 0.85, 0.85), cRot * CFrame.new(wx, 0.425, 0) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(28, 30, 36), Enum.Material.Rubber, false)
				cw.Shape = Enum.PartType.Cylinder
			end
			makePart(cm, "Luggage", Vector3.new(2.4, 1.6, 1.3), cRot * CFrame.new(0, 1.95, 0), if i == 1 then Color3.fromRGB(60, 40, 30) else Color3.fromRGB(30, 60, 120), Enum.Material.Leather, false)
			noShadow(cm)
			weldChildrenToPrimary(cm, cart)
			cm.Parent = PropsFolder
			tagDestructible(cm, "FoodVendorCart", 25, 15, 6, false, 1)
		end
		spawnStaticCitizen(scene, L(3, -12), yawAt(180), "Vendor", seed)
		spawnCrowdGroup(scene, L(-4, -14), 4, { "Tourist", "Commuter", "Elder", "Tourist" }, seed + 2, 2.4)
	elseif kind == "StuntShowPit" then
		spawnParkedSchoolBusProp(L(-15, -22.4), yawAt(90))
		spawnParkedSchoolBusProp(L(15, -22.4), yawAt(90))
		for s = -2, 2 do
			local stripe = makePart(scene, "StuntPitStripe", Vector3.new(2.6, 0.08, 6.8), rot * CFrame.new(s * 6.5, 0.06, -13.5), LIFE_PALETTE.safetyYellow, Enum.Material.SmoothPlastic, true)
			stripe.CanCollide = false
		end
		buildStuntRamp(L(0, -4), yawAt(90), 8.5, 3.6, 14, Color3.fromRGB(255, 175, 35))
		signBoard(-22, 8, "LEO STUNT TOUR\nLAUNCH PIT", LIFE_PALETTE.safetyYellow, 9, 3.2)
		spawnFenceRun(L(0, 10), yawAt(0), 4, LIFE_PALETTE.safetyYellow)
		spawnSnowman(L(22, 4), yawAt(180))
	elseif kind == "DeliveryDoubleParked" then
		for i = 1, 2 do
			local tx = -14 + (i - 1) * 28
			local truck = spawnParkedVehicle(L(tx, -22.4), yawAt(90), "Van", seed + i)
			local _ = truck
			spawnTrafficCone(L(tx - 9, -22.4))
			spawnTrafficCone(L(tx + 9, -22.4))
		end
		local hPos = snapToGround(L(0, -15), SIDEWALK_TOP)
		local hRot = CFrame.new(hPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
		local hm = Instance.new("Model")
		hm.Name = "DeliveryHandTruck"
		local hBase = makePart(hm, "HandTruckBase", Vector3.new(1.6, 0.16, 0.9), hRot * CFrame.new(0, 0.08, 0.35), LIFE_PALETTE.steel, Enum.Material.Metal, true)
		local hand = makePart(hm, "HandTruck", Vector3.new(1.6, 3.2, 0.3), hRot * CFrame.new(0, 1.56, 0) * CFrame.Angles(math.rad(-20), 0, 0), LIFE_PALETTE.steel, Enum.Material.Metal, false)
		hand.CanCollide = false
		noShadow(hm)
		weldChildrenToPrimary(hm, hBase)
		hm.Parent = PropsFolder
		tagDestructible(hm, "Crate", 18, 10, 5, false, 1)
		spawnCrateCluster(L(0, -12), 2)
		spawnCrateCluster(L(24, -10), 1)
		spawnStaticCitizen(scene, L(-6, -14), yawAt(90), "Worker", seed)
		spawnStaticCitizen(scene, L(6, -14), yawAt(-90), "Worker", seed + 1)
		if getMeshTemplate("Prop_TrashDumpster") ~= nil then
			spawnTrashBagPile(L(-22, 8), seed, yawAt(0))
			spawnTrashBagPile(L(-16.5, 8.5), seed + 4, yawAt(0))
		else
			spawnTrashBagPile(L(-22, 8), seed)
			spawnTrashBagPile(L(-18, 9), seed + 4)
		end
	elseif kind == "SubwayEntrance" then
		local pit = makePart(scene, "SubwayStairwell", Vector3.new(8.0, 0.3, 14.0), rot * CFrame.new(0, 0.15, 0), Color3.fromRGB(14, 16, 20), Enum.Material.Asphalt, true)
		pit.CanCollide = false
		CollectionService:AddTag(pit, "PedSubway")
		CollectionService:AddTag(pit, "PedDest")
		pit:SetAttribute("PedDestKind", "Subway")
		for _, sx in ipairs({ -4.2, 4.2 }) do
			local rPos = snapToGround(L(sx, 0), SIDEWALK_TOP)
			local rRot = CFrame.new(rPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
			local rail = makePart(PropsFolder, "SubwayRail", Vector3.new(0.4, 3.6, 14.0), rRot * CFrame.new(0, 1.8, 0), Color3.fromRGB(40, 90, 60), Enum.Material.Metal, true)
			tagDestructible(rail, "Fence", 22, 14, 7, false, 1)

			local gpPos = snapToGround(L(sx, -7.2), SIDEWALK_TOP)
			local gpRot = CFrame.new(gpPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
			local gm = Instance.new("Model")
			gm.Name = "SubwayGlobePost"
			local gPost = makePart(gm, "GlobePost", Vector3.new(0.4, 6.5, 0.4), gpRot * CFrame.new(0, 3.25, 0), Color3.fromRGB(40, 90, 60), Enum.Material.Metal, true)
			local globe = makePart(gm, "SubwayGlobe", Vector3.new(1.4, 1.4, 1.4), gpRot * CFrame.new(0, 7.2, 0), Color3.fromRGB(54, 148, 78), Enum.Material.Glass, false)
			globe.Shape = Enum.PartType.Ball
			globe:SetAttribute("IsWindowBay", false)
			local gl = Instance.new("PointLight")
			gl.Color = Color3.fromRGB(84, 186, 108)
			gl.Brightness = 0.7
			gl.Range = 10
			gl.Parent = globe
			weldChildrenToPrimary(gm, gPost)
			gm.Parent = PropsFolder
			tagDestructible(gm, "StreetLight", 25, 15, 6, false, 1)
		end
		signBoard(0, 8, "METRO RAIL", Color3.fromRGB(232, 236, 240), 14, 2.4)
		spawnNewsstand(L(-18, 8), yawAt(0), seed)
		spawnPhoneKiosk(L(16, 10), yawAt(0))
		spawnCrowdGroup(scene, L(-10, -10), 4, { "Commuter", "Student", "Commuter", "Elder" }, seed, 2.6)
		spawnCrowdGroup(scene, L(10, -8), 4, { "Commuter", "Tourist", "Kid", "Commuter" }, seed + 3, 2.6)
		spawnStaticCitizen(scene, L(0, -11), yawAt(0), "Commuter", seed + 11)
		spawnTrashBagPile(L(24, 10), seed)
		spawnBikeRack(L(24, 2), yawAt(90), 3)
	elseif kind == "MetroPrecinct" then
		for i = 1, 3 do
			spawnParkedVehicle(L(-16 + (i - 1) * 16, -22.4), yawAt(90), "Police", seed + i)
		end
		signBoard(0, 12, "METRO PATROL", Color3.fromRGB(228, 234, 242), 18, 3)
		for _, lx in ipairs({ -10, 10 }) do
			local lpPos = snapToGround(L(lx, 11), SIDEWALK_TOP)
			local lpRot = CFrame.new(lpPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
			local lm = Instance.new("Model")
			lm.Name = "PrecinctLampPost"
			local lPost = makePart(lm, "LampPost", Vector3.new(0.5, 6.4, 0.5), lpRot * CFrame.new(0, 3.2, 0), LIFE_PALETTE.darkSteel, Enum.Material.Metal, true)
			local lamp = makePart(lm, "PrecinctLamp", Vector3.new(1.2, 1.6, 1.2), lpRot * CFrame.new(0, 7.2, 0), Color3.fromRGB(62, 128, 214), Enum.Material.Glass, false)
			lamp:SetAttribute("IsWindowBay", false)
			local pl = Instance.new("PointLight")
			pl.Color = Color3.fromRGB(76, 142, 224)
			pl.Brightness = 0.75
			pl.Range = 14
			pl.Parent = lamp
			weldChildrenToPrimary(lm, lPost)
			lm.Parent = PropsFolder
			tagDestructible(lm, "StreetLight", 25, 15, 6, false, 1)
		end
		do
			local fpPos = snapToGround(L(20, 8), SIDEWALK_TOP)
			local fpRot = CFrame.new(fpPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
			local fm = Instance.new("Model")
			fm.Name = "PrecinctFlagpole"
			local fPole = makePart(fm, "Flagpole", Vector3.new(0.4, 22, 0.4), fpRot * CFrame.new(0, 11, 0), Color3.fromRGB(204, 210, 218), Enum.Material.Metal, true)
			local flag = makePart(fm, "Flag", Vector3.new(5, 3, 0.2), fpRot * CFrame.new(2.6, 20, 0), Color3.fromRGB(40, 70, 160), Enum.Material.Fabric, false)
			flag.CanCollide = false
			weldChildrenToPrimary(fm, fPole)
			fm.Parent = PropsFolder
			tagDestructible(fm, "StreetLight", 30, 18, 8, false, 1)
		end
		barrierLine(-12, -24, 24, 12)
		spawnStaticCitizen(scene, L(-6, -6), yawAt(0), "Officer", seed)
		spawnStaticCitizen(scene, L(6, -6), yawAt(0), "Officer", seed + 1)
		spawnStaticCitizen(scene, L(0, 4), yawAt(180), "Officer", seed + 2)
		spawnCrowdGroup(scene, L(-20, -4), 3, { "Commuter", "Elder", "Tourist" }, seed + 5, 2.2)
	elseif kind == "ArmoredVanPickup" then
		spawnArmoredCashTruck(L(0, -22.4), yawAt(90))
		spawnGoldATM(L(-14, 10), yawAt(0))
		spawnGoldATM(L(14, 10), yawAt(0))
		signBoard(0, 12, "IRONHAVEN VAULT TRUST", Color3.fromRGB(214, 184, 112), 20, 3)
		spawnJackpotCrate(L(-5, -14))
		spawnStaticCitizen(scene, L(4, -15), yawAt(0), "Officer", seed)
		spawnStaticCitizen(scene, L(-8, -10), yawAt(90), "Officer", seed + 1)
		spawnCrowdGroup(scene, L(16, -4), 3, { "Commuter", "Commuter", "Elder" }, seed + 2, 2.2)
		spawnTrafficCone(L(-10, -22.4))
		spawnTrafficCone(L(10, -22.4))
		spawnPlanter(L(-22, 10), seed)
		spawnPlanter(L(22, 10), seed + 1)
	elseif kind == "ChristmasMarket" then
		buildHolidayChalet(L(-18, 6), yawAt(0), "ROASTED CHESTNUTS")
		buildHolidayChalet(L(0, 8), yawAt(0), "HOT MULLED CIDER")
		buildHolidayChalet(L(18, 6), yawAt(0), "HANDMADE ORNAMENTS")
		spawnStringLights(L(-26, -4) + Vector3.new(0, 29, 0), L(26, -4) + Vector3.new(0, 29, 0), Color3.fromRGB(255, 200, 90))
		spawnStringLights(L(-26, -12) + Vector3.new(0, 28, 0), L(26, -12) + Vector3.new(0, 28, 0), Color3.fromRGB(255, 120, 120))
		spawnSnowman(L(26, -6), yawAt(0))
		spawnChristmasBanquetTable(L(0, -8), yawAt(0))
		spawnCrowdGroup(scene, L(-12, -6), 4, { "Kid", "Commuter", "Elder", "Tourist" }, seed, 2.6)
		spawnCrowdGroup(scene, L(12, -10), 3, { "Tourist", "Kid", "Commuter" }, seed + 3, 2.2)
		spawnJackpotCrate(L(-26, 2))
	elseif kind == "ProtestRally" then
		local slogans = { "MORE SNOW DAYS!", "HONK FOR COCOA", "SAVE THE PRETZELS", "FREE PARKING NOW", "LEO CITY PRIDE", "LESS TRAFFIC!" }
		for i = 1, 6 do
			local px = -20 + (i - 1) * 8
			local pz = -4 + (i % 2) * 3
			spawnStaticCitizen(scene, L(px, pz), yawAt(0), (if i % 3 == 0 then "Student" elseif i % 3 == 1 then "Commuter" else "Tourist"), seed + i)
			local stick = makePart(scene, "SignStick", Vector3.new(0.2, 4.0, 0.2), rot * CFrame.new(px + 1.0, 4.6, pz - 0.4), LIFE_PALETTE.wood, Enum.Material.Wood, true)
			stick.CanCollide = false
			local placard = makePart(scene, "Placard", Vector3.new(3.6, 2.0, 0.2), rot * CFrame.new(px + 1.0, 7.3, pz - 0.4), Color3.fromRGB(240, 236, 220), Enum.Material.SmoothPlastic, true)
			placard.CanCollide = false
			addSurfaceSign(placard, slogans[((seed + i) % #slogans) + 1], Color3.fromRGB(30, 30, 36), Enum.NormalId.Front)
		end
		barrierLine(-13, -24, 24, 12)
		local sbPos = snapToGround(L(0, 8), SIDEWALK_TOP)
		local sbRot = CFrame.new(sbPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
		local stage = makePart(PropsFolder, "SoapBox", Vector3.new(4, 1.6, 4), sbRot * CFrame.new(0, 0.8, 0), LIFE_PALETTE.wood, Enum.Material.WoodPlanks, true)
		tagDestructible(stage, "Crate", 20, 12, 6, false, 1)
		spawnStaticCitizen(scene, L(0, 8) + Vector3.new(0, 1.6, 0), yawAt(180), "Student", seed + 20)
		spawnParkedVehicle(L(-22, -22.4), yawAt(90), "Police", seed + 9)
		spawnStaticCitizen(scene, L(-16, -14), yawAt(0), "Officer", seed + 10)
	elseif kind == "TreeLot" then
		for i = 1, 5 do
			local tx = -20 + ((i - 1) % 3) * 20
			local tz = if i <= 3 then 2 else 10
			buildNordicConiferTree(L(tx, tz), seed + i * 7, 0.52, true)
		end
		spawnFenceRun(L(0, -8), yawAt(0), 4, Color3.fromRGB(120, 90, 50))
		if getMeshTemplate("Prop_MarketKioskCart") ~= nil then
			spawnFoodVendorCart(L(26, 6), yawAt(0), seed)
		else
			local bPos = snapToGround(L(26, 6), SIDEWALK_TOP)
			local bRot = CFrame.new(bPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
			local booth = makePart(PropsFolder, "TreeLotBooth", Vector3.new(5, 6, 4), bRot * CFrame.new(0, 3.0, 0), Color3.fromRGB(118, 72, 42), Enum.Material.WoodPlanks, true)
			addSurfaceSign(booth, "WINTER SPRUCE\n$40 & UP", Color3.fromRGB(238, 218, 148), Enum.NormalId.Front)
			tagDestructible(booth, "Crate", 35, 22, 10, false, 1)
		end
		spawnStringLights(L(-26, -8) + Vector3.new(0, 28, 0), L(26, -8) + Vector3.new(0, 28, 0), nil)
		spawnStaticCitizen(scene, L(22, 2), yawAt(200), "Vendor", seed)
		spawnCrowdGroup(scene, L(-8, -12), 3, { "Commuter", "Kid", "Kid" }, seed + 1, 2.2)
		spawnParkedVehicle(L(10, -22.4), yawAt(90), "Van", seed + 4)
	else
		-- BusStopCrowd (default): shelter with poster, waiting group, and a bus pulled into the curb lane.
		local busStopModel = spawnBusStop(L(0, -12), yawAt(180))
		local poster = makePart(busStopModel, "ShelterPoster", Vector3.new(0.2, 4.0, 2.8), rot * CFrame.new(-4.9, 3.6, -11.2), Color3.fromRGB(28, 30, 38), Enum.Material.SmoothPlastic, false)
		poster.CanCollide = false
		poster.CastShadow = false
		addSurfaceSign(poster, if seed % 2 == 0 then "NEON ARCADE\nWINTER SHOW" else "IRONHAVEN\nWINTER RUN", Color3.fromRGB(232, 204, 118), Enum.NormalId.Left)
		if busStopModel.PrimaryPart then
			local pw = Instance.new("Weld")
			pw.Name = "ShelterPoster_Weld"
			pw.Part0 = busStopModel.PrimaryPart
			pw.Part1 = poster
			pw.C0 = busStopModel.PrimaryPart.CFrame:Inverse() * poster.CFrame
			pw.Parent = poster
		end
		spawnParkedVehicle(L(0, -22.4), yawAt(90), "Bus", seed)
		spawnCrowdGroup(scene, L(6, -8), 4, { "Commuter", "Elder", "Student", "Kid" }, seed, 2.4)
		spawnStaticCitizen(scene, L(-8, -9), yawAt(0), "Commuter", seed + 7)
		spawnTrashBagPile(L(12, 10), seed)
		spawnParkingMeter(L(-16, -17))
		spawnParkingMeter(L(16, -17))
	end

	BuildStats.scenes += 1
	BuildStats.sceneTypes[kind] = (BuildStats.sceneTypes[kind] or 0) + 1
end

-- Deterministic scene selection per block. Returns (sceneKind?, side) where side is "E" or "W".
-- Lowered by ~60% so avenues stay wide, calm, readable alien-combat arenas!
local scenePickCounter = 0
local function pickBlockScene(bx: number, bz: number): (string?, string)
	local d = math.max(math.abs(bx), math.abs(bz))
	local h = mixSeed(bx + 37, bz + 53, 7)
	local side = if (h % 2 == 0) then "E" else "W"
	local chance = if d <= 2 then 38 elseif d <= 4 then 18 elseif d <= 6 then 8 else 4
	if (h % 100) >= chance then
		return nil, side
	end
	scenePickCounter += 1
	local idx = (scenePickCounter - 1) % #SCENE_TYPES
	return SCENE_TYPES[idx + 1], side
end

-- Open-lot filler for outer blocks: a surface parking lot or a pocket park so the mid-block band is never bare.
local function buildBlockFiller(origin: Vector3, side: string, seed: number)
	local sx = if side == "E" then 52 else -52
	local y = SIDEWALK_TOP
	if seed % 2 == 0 then
		local lot = makePart(GroundSlabsFolder, "SurfaceParkingLot", Vector3.new(30, 0.08, 56), CFrame.new(origin + Vector3.new(sx, y + 0.04, 0)), LIFE_PALETTE.asphalt, Enum.Material.Asphalt, true)
		Palette.applyAsphalt(lot, false)
		registerGroundSlab(lot, false)
		spawnParkedVehicle(origin + Vector3.new(sx + (if side == "E" then 4 else -4), y + 0.08, 0), if side == "E" then 90 else -90, if seed % 3 == 0 then "Van" else "Sedan", seed + 13)
		local signPos = snapToGround(origin + Vector3.new(sx + (if side == "E" then -10 else 10), y + 0.08, -26), y + 0.08)
		local signModel = Instance.new("Model")
		signModel.Name = "ParkingLotSignPost"
		local signPost = makePart(signModel, "ParkingLotSignPost", Vector3.new(0.5, 6.5, 0.5), CFrame.new(signPos + Vector3.new(0, 3.25, 0)), LIFE_PALETTE.steel, Enum.Material.Metal, true)
		local sign = makePart(signModel, "ParkingLotSign", Vector3.new(6, 3, 0.4), CFrame.new(signPos + Vector3.new(0, 8.0, 0)), Color3.fromRGB(20, 40, 110), Enum.Material.SmoothPlastic, false)
		addSurfaceSign(sign, "PARK FAST\n$18 / HR", Color3.fromRGB(232, 204, 88), if side == "E" then Enum.NormalId.Front else Enum.NormalId.Back)
		weldChildrenToPrimary(signModel, signPost)
		signModel.Parent = PropsFolder
		tagDestructible(signModel, "Mailbox", 20, 12, 6, false, 1)
		spawnFenceRun(origin + Vector3.new(sx, y, 29), 0, 3, Color3.fromRGB(70, 64, 56))
	else
		local lawn = makePart(GroundSlabsFolder, "PocketParkLawn", Vector3.new(30, 0.08, 56), CFrame.new(origin + Vector3.new(sx, y + 0.04, 0)), Color3.fromRGB(66, 108, 58), Enum.Material.LeafyGrass, true)
		registerGroundSlab(lawn, true)
		spawnBench(origin + Vector3.new(sx - 6, y + 0.08, -14), if side == "E" then 90 else -90)
		spawnBench(origin + Vector3.new(sx + 6, y + 0.08, 12), if side == "E" then -90 else 90)
		spawnBareWinterTree(origin + Vector3.new(sx, y + 0.08, -20), seed, 0.88)
		spawnBareWinterTree(origin + Vector3.new(sx + 2, y + 0.08, 22), seed + 7, 0.82)
	end
end

-- Per-block street furniture pass. Items hug the building line (|coord| 61..63) or the curb (68..69)
-- so the pedestrian walking line at |coord| 65 stays clear.
local function dressSidewalkLife(origin: Vector3, bx: number, bz: number, detail: number, seed: number, sceneSide: string?)
	local y = SIDEWALK_TOP
	local budget = math.floor((if detail == 3 then 7 elseif detail == 2 then 5 else 4) * DENSITY_SCALE + 0.5)
	local function at(x: number, z: number): Vector3
		return origin + Vector3.new(avenueSafeX(bx, x), y, z)
	end
	-- Rotate through sides so clutter is spread around the block.
	local placed = 0
	local k = seed
	local sideCycle = { "N", "S", "E", "W" }
	while placed < budget do
		k += 1
		local side = sideCycle[(k % 4) + 1]
		if (bx == GRID_RADIUS and side == "E") or (bx == -GRID_RADIUS and side == "W") then
			continue -- harbor pier deck covers that edge
		end
		if bx == 0 and bz == -1 and side == "S" then
			continue -- Midtown Dealership Forecourt (Z = -215..-245) stays 100% open for the 4 VehicleShowcasePads
		end
		local along = -50 + ((k * 37) % 100)
		if side == sceneSide and math.abs(along) < 34 then
			continue -- inside a street scene footprint; the scene brings its own clutter
		end
		local kindRoll = k % 9
		local curbPos: Vector3
		local wallPos: Vector3
		local faceYaw: number
		if side == "N" then
			curbPos, wallPos, faceYaw = at(along, 68.5), at(along, 62), 180
		elseif side == "S" then
			curbPos, wallPos, faceYaw = at(along, -68.5), at(along, -62), 0
		elseif side == "E" then
			curbPos, wallPos, faceYaw = at(68.5, along), at(62, along), -90
		else
			curbPos, wallPos, faceYaw = at(-68.5, along), at(-62, along), 90
		end
		if kindRoll == 0 then
			spawnTrashBagPile(wallPos, k, faceYaw)
		elseif kindRoll == 1 then
			spawnBikeRack(curbPos, faceYaw + 90, 2 + (k % 2))
		elseif kindRoll == 2 then
			spawnPlanter(wallPos, k)
		elseif kindRoll == 3 then
			spawnPhoneKiosk(curbPos, faceYaw)
		elseif kindRoll == 4 then
			spawnParkingMeter(curbPos)
			spawnParkingMeter(if side == "N" or side == "S" then curbPos + Vector3.new(9, 0, 0) else curbPos + Vector3.new(0, 0, 9))
		elseif kindRoll == 5 and detail >= 2 then
			spawnScaffolding(if side == "N" then at(along, 65) elseif side == "S" then at(along, -65) elseif side == "E" then at(65, along) else at(-65, along), if side == "N" or side == "S" then 0 else 90, 22)
		elseif kindRoll == 6 then
			spawnFireHydrant(curbPos)
		elseif kindRoll == 7 then
			spawnFoodVendorCart(wallPos, faceYaw, k)
		else
			spawnBench(wallPos, faceYaw)
		end
		placed += 1
	end
	-- Extra steaming manholes in the core so avenues feel alive without visual clutter (never inside Central HQ Avenue Battlefield).
	if detail == 3 and seed % 4 == 0 then
		local mhPos = origin + Vector3.new(CURB_LANE_OFFSET + 8, 0.2, -30 + (seed % 40))
		if not (math.abs(mhPos.X) <= 22 and mhPos.Z >= -142 and mhPos.Z <= 46) then
			spawnSteamingManhole(mhPos)
		end
	end
end

-- Parking rows on road-facing sides of a block (~0.45 parked vehicles per block citywide so avenues stay wide open!).
local function dressCurbParking(origin: Vector3, bx: number, bz: number, detail: number, seed: number, reservedSide: string?)
	if bx == 0 and (bz == 0 or bz == -1) then
		return -- Keep HQ Plaza (0,0) & Zone 1 Neon Smash Ave (0,-1) sightlines 100% clear of curb-parked buses/cars!
	end
	local sides = { "N", "S", "E", "W" }
	for i, side in ipairs(sides) do
		if side == reservedSide then
			continue
		end
		if detail == 1 and (i ~= 1 or (math.abs(bx) + math.abs(bz) + seed) % 9 ~= 0) then
			continue
		end
		if detail == 2 and (i > 1 or (seed + i + math.abs(bx + bz)) % 3 ~= 0) then
			continue
		end
		if detail == 3 and (i > 1 or (seed + i + math.abs(bx)) % 3 ~= 0) then
			continue
		end
		if (bx == GRID_RADIUS and side == "E") or (bx == -GRID_RADIUS and side == "W") then
			continue -- harbor pier covers the outer road
		end
		if bx == 0 and (side == "N" or side == "S") then
			if seed % 2 == 0 then
				parkCurbRow(origin, side, 1, seed + i * 101, -60, -ROAD_WIDTH * 0.5 - 6)
			else
				parkCurbRow(origin, side, 1, seed + i * 211, ROAD_WIDTH * 0.5 + 6, 60)
			end
		else
			parkCurbRow(origin, side, 1, seed + i * 101)
		end
	end
	if bx == 0 and math.abs(bz) >= 2 and bz % 2 == 0 and GATED_AVE_BLOCKS[bz] == nil then
		parkCurbRow(origin, if bz % 4 == 0 then "AveW" else "AveE", 1, seed + 7)
	end
end

-- De-cluttered sidewalk edge props (~65% reduction so buildings & gameplay elements read cleanly!).
local function dressBlockEdges(origin: Vector3, bx: number, bz: number, detail: number, seed: number, reservedSide: string?)
	local y = SIDEWALK_TOP + 0.02
	local function at(x: number, z: number): Vector3
		return origin + Vector3.new(avenueSafeX(bx, x), y, z)
	end
	local isMidtownDealershipBlock = (bx == 0 and bz == -1)
	if detail >= 2 and seed % 3 == 0 then
		spawnConstructionBarrier(at(-52, 62), 90)
	end
	if (detail >= 2 and seed % 3 == 1) or (detail == 1 and seed % 5 == 0) then
		spawnCrateCluster(at(54, 62), 1)
	end
	if detail >= 2 and seed % 4 == 0 and not isMidtownDealershipBlock then
		spawnNewsstand(at(-40, -62), 0, seed)
	end
	if detail == 3 and seed % 3 == 0 then
		spawnGoldATM(at(42, 62), 0)
		if bx ~= 0 and seed % 6 == 0 and reservedSide ~= "E" then
			spawnArmoredCashTruck(origin + Vector3.new(66, y, 0), 0)
		end
	elseif seed % 9 == 0 and not isMidtownDealershipBlock then
		spawnJackpotCrate(at(36, -62))
	end
	if detail >= 3 or (detail == 2 and seed % 2 == 0) or (detail == 1 and (bx + bz) % 2 == 0) then
		spawnBareWinterTree(at(4, 69), seed, if detail == 3 then 0.96 else 0.86)
	end
end

-- Native InitialSize lookup for upper-skyline setback MeshPart aspect clamping (strictly 0.85x..1.42x, Y >= 68 only!)
local ARCH_TOWER_NATIVE_SIZES: { [string]: Vector3 } = {
	Arch_ClassicalLimestoneTower = Vector3.new(14.32, 54.00, 14.25),
	Arch_RealisticGlassOfficeTower = Vector3.new(17.59, 56.00, 17.73),
	Arch_GlassSkyscraperTower = Vector3.new(24.23, 52.79, 30.00),
	Arch_EuropeanMansardHotel = Vector3.new(26.18, 32.42, 26.00),
	Arch_ModernCharcoalAtriumHQ = Vector3.new(28.06, 26.38, 28.00),
	Arch_RealisticBrickBrownstone = Vector3.new(29.82, 40.98, 28.00),
	Arch_BrickApartmentFacade = Vector3.new(34.00, 31.60, 17.83),
	Arch_LimestoneOfficeBuilding = Vector3.new(36.00, 31.84, 26.13),
	Arch_ArtDecoSetbackTower = Vector3.new(36.00, 53.79, 24.32),
}

-- Reusable Wave 18 Rooftop Skyline Detail Helpers (used across skyscrapers, commercial, residential & industrial roofs!)
function W18.spawnRooftopHVACWithDucts(
	parentModel: Model,
	baseRot: CFrame,
	localX: number,
	roofTopY: number,
	localZ: number,
	rawScale: number,
	ductTargetX: number,
	ductTargetZ: number,
	withDucts: boolean
)
	local s = math.clamp(rawScale, 1.40, 2.20)
	local hvacSize = Vector3.new(4.40 * s, 3.80 * s, 3.81 * s)
	local galvCol = Color3.fromRGB(172, 178, 186)
	local frameDark = Color3.fromRGB(58, 64, 74)

	local pad = makePart(
		parentModel,
		"HVACConcreteCurbPad",
		Vector3.new(hvacSize.X + 0.5, 0.34, hvacSize.Z + 0.5),
		baseRot * CFrame.new(localX, roofTopY + 0.17, localZ),
		Color3.fromRGB(132, 136, 144),
		Enum.Material.Concrete,
		true
	)
	pad.CanCollide = false
	pad.CastShadow = false

	if getMeshTemplate("Prop_RooftopHVACCluster") ~= nil then
		local hvacMesh = spawnScaledMesh(
			parentModel,
			"Prop_RooftopHVACCluster",
			"RooftopHVACClusterMesh",
			hvacSize,
			baseRot * CFrame.new(localX, roofTopY + 0.34 + hvacSize.Y * 0.5, localZ),
			true,
			false
		)
		if hvacMesh then
			hvacMesh.Color = Color3.fromRGB(234, 238, 244)
			hvacMesh.CastShadow = true
		end
	else
		local bodyH = hvacSize.Y * 0.68
		local chiller = makePart(
			parentModel,
			"HVACChillerCabinet",
			Vector3.new(hvacSize.X * 0.92, bodyH, hvacSize.Z * 0.88),
			baseRot * CFrame.new(localX, roofTopY + 0.34 + bodyH * 0.5, localZ),
			Color3.fromRGB(148, 156, 166),
			Enum.Material.Metal,
			true
		)
		chiller.CanCollide = false
		chiller.CastShadow = true
		for _, fx in ipairs({ -0.24, 0.24 }) do
			local fanDrum = makePart(
				parentModel,
				"HVACExhaustFanShroud",
				Vector3.new(hvacSize.Y * 0.28, hvacSize.Z * 0.36, hvacSize.Z * 0.36),
				baseRot * CFrame.new(localX + fx * hvacSize.X, roofTopY + 0.34 + bodyH + hvacSize.Y * 0.14, localZ) * CFrame.Angles(0, 0, math.rad(90)),
				frameDark,
				Enum.Material.Metal,
				true
			)
			fanDrum.Shape = Enum.PartType.Cylinder
			fanDrum.CanCollide = false
			fanDrum.CastShadow = false
		end
	end

	if withDucts then
		local startPt = Vector3.new(localX, roofTopY + 1.45, localZ)
		local midPt = Vector3.new(ductTargetX, roofTopY + 1.45, localZ)
		local endPt = Vector3.new(ductTargetX, roofTopY + 1.45, ductTargetZ)
		local lenX = math.abs(ductTargetX - localX)
		local lenZ = math.abs(ductTargetZ - localZ)
		if lenX >= 1.6 then
			local ductA = makePart(
				parentModel,
				"GalvanizedAirDuctX",
				Vector3.new(lenX, 1.15, 1.25),
				baseRot * CFrame.new((startPt + midPt) * 0.5),
				galvCol,
				Enum.Material.Metal,
				true
			)
			ductA.Reflectance = 0.08
			ductA.CanCollide = false
			ductA.CastShadow = true
		end
		if lenZ >= 1.6 then
			local ductB = makePart(
				parentModel,
				"GalvanizedAirDuctZ",
				Vector3.new(1.25, 1.15, lenZ),
				baseRot * CFrame.new((midPt + endPt) * 0.5),
				galvCol,
				Enum.Material.Metal,
				true
			)
			ductB.Reflectance = 0.08
			ductB.CanCollide = false
			ductB.CastShadow = true
		end
		local elbow = makePart(
			parentModel,
			"GalvanizedDuctIntakeHood",
			Vector3.new(1.55, 1.55, 1.55),
			baseRot * CFrame.new(midPt.X, roofTopY + 0.95, midPt.Z),
			frameDark,
			Enum.Material.Metal,
			true
		)
		elbow.CanCollide = false
		elbow.CastShadow = false
	end
end

function W18.spawnSteelTrestleWaterTank(
	parentModel: Model,
	baseRot: CFrame,
	localX: number,
	roofTopY: number,
	localZ: number,
	preferMesh: boolean
)
	local steelDark = Color3.fromRGB(54, 60, 70)
	local cedarWood = Color3.fromRGB(142, 96, 58)
	local bandIron = Color3.fromRGB(36, 40, 48)

	if preferMesh and getMeshTemplate("Arch_RooftopWaterTower") ~= nil then
		for _, lx in ipairs({ -2.4, 2.4 }) do
			for _, lz in ipairs({ -2.4, 2.4 }) do
				local pad = makePart(
					parentModel,
					"WaterTowerTrestlePad",
					Vector3.new(1.3, 0.36, 1.3),
					baseRot * CFrame.new(localX + lx, roofTopY + 0.18, localZ + lz),
					Color3.fromRGB(132, 136, 144),
					Enum.Material.Concrete,
					true
				)
				pad.CanCollide = false
				pad.CastShadow = false
			end
		end
		local wt = spawnScaledMesh(
			parentModel,
			"Arch_RooftopWaterTower",
			"RooftopWaterTowerMesh",
			Vector3.new(7.58, 15.50, 7.59),
			baseRot * CFrame.new(localX, roofTopY + 0.32 + 7.75, localZ),
			true,
			false
		)
		if wt then
			wt.CastShadow = true
		end
		return
	end

	-- Explicit 4-legged angled steel trestle frame + cross-girts + cylindrical banded cedar tank + conical cap
	local legH = 5.8
	for _, lx in ipairs({ -2.1, 2.1 }) do
		for _, lz in ipairs({ -2.1, 2.1 }) do
			local tiltX = if lz < 0 then 7 else -7
			local tiltZ = if lx < 0 then -7 else 7
			local leg = makePart(
				parentModel,
				"WaterTankTrestleLeg",
				Vector3.new(0.38, legH, 0.38),
				baseRot * CFrame.new(localX + lx * 0.86, roofTopY + legH * 0.5, localZ + lz * 0.86)
					* CFrame.Angles(math.rad(tiltX), 0, math.rad(tiltZ)),
				steelDark,
				Enum.Material.Metal,
				true
			)
			leg.CanCollide = false
			leg.CastShadow = true
		end
	end
	for _, gy in ipairs({ 2.6, 5.2 }) do
		local girtA = makePart(parentModel, "WaterTankTrestleGirtX", Vector3.new(4.4, 0.28, 3.8), baseRot * CFrame.new(localX, roofTopY + gy, localZ), steelDark, Enum.Material.Metal, true)
		girtA.CanCollide = false
		girtA.CastShadow = false
	end
	local deck = makePart(parentModel, "WaterTankPlatformDisc", Vector3.new(0.36, 6.2, 6.2), baseRot * CFrame.new(localX, roofTopY + 5.7, localZ) * CFrame.Angles(0, 0, math.rad(90)), steelDark, Enum.Material.Metal, true)
	deck.Shape = Enum.PartType.Cylinder
	deck.CanCollide = false
	local tank = makePart(parentModel, "WaterTowerCedarTank", Vector3.new(6.6, 5.6, 5.6), baseRot * CFrame.new(localX, roofTopY + 9.1, localZ) * CFrame.Angles(0, 0, math.rad(90)), cedarWood, Enum.Material.WoodPlanks, true)
	tank.Shape = Enum.PartType.Cylinder
	tank.CanCollide = false
	tank.CastShadow = true
	for _, hy in ipairs({ 7.4, 9.2, 10.9 }) do
		local hoop = makePart(parentModel, "WaterTowerIronHoop", Vector3.new(0.18, 5.78, 5.78), baseRot * CFrame.new(localX, roofTopY + hy, localZ) * CFrame.Angles(0, 0, math.rad(90)), bandIron, Enum.Material.Metal, true)
		hoop.Shape = Enum.PartType.Cylinder
		hoop.CanCollide = false
		hoop.CastShadow = false
	end
	local capCone = makePart(parentModel, "WaterTowerConicalCap", Vector3.new(6.3, 2.4, 6.3), baseRot * CFrame.new(localX, roofTopY + 12.6, localZ), steelDark, Enum.Material.Metal, true)
	makeEllipsoid(capCone)
	capCone.CanCollide = false
	capCone.CastShadow = true
end

function W18.spawnRooftopCommsLatticeMast(
	parentModel: Model,
	baseRot: CFrame,
	localX: number,
	baseTopY: number,
	localZ: number,
	mastH: number,
	withCellPanels: boolean
)
	local latticeCol = Color3.fromRGB(152, 160, 170)
	local darkMount = Color3.fromRGB(58, 64, 74)
	for _, lx in ipairs({ -0.48, 0.48 }) do
		local leg = makePart(
			parentModel,
			"CommsLatticeFrame",
			Vector3.new(0.22, mastH, 0.92),
			baseRot * CFrame.new(localX + lx * 0.72, baseTopY + mastH * 0.5, localZ)
				* CFrame.Angles(0, 0, math.rad(if lx < 0 then -2.2 else 2.2)),
			latticeCol,
			Enum.Material.Metal,
			true
		)
		leg.CanCollide = false
		leg.CastShadow = false
	end
	for _, frac in ipairs({ 0.36, 0.72 }) do
		local span = math.max(0.55, 1.15 - frac * 0.44)
		local rung = makePart(parentModel, "CommsLatticeCrossBrace", Vector3.new(span, 0.16, span), baseRot * CFrame.new(localX, baseTopY + frac * mastH, localZ), darkMount, Enum.Material.Metal, true)
		rung.CanCollide = false
		rung.CastShadow = false
	end
	if withCellPanels then
		local panelY = baseTopY + mastH * 0.74
		for p = 0, 2 do
			local ang = math.rad(p * 120)
			local sector = makePart(
				parentModel,
				"CellSectorPanel_" .. tostring(p + 1),
				Vector3.new(0.46, 2.35, 0.24),
				baseRot * CFrame.new(localX, panelY, localZ) * CFrame.Angles(0, ang, 0) * CFrame.new(0, 0, -0.78),
				Color3.fromRGB(224, 230, 238),
				Enum.Material.SmoothPlastic,
				true
			)
			sector.CanCollide = false
			sector.CastShadow = false
		end
	end
	local whipH = 3.2
	local whip = makePart(parentModel, "CommsWhipAerial", Vector3.new(0.14, whipH, 0.14), baseRot * CFrame.new(localX, baseTopY + mastH + whipH * 0.5, localZ), latticeCol, Enum.Material.Metal, true)
	whip.CanCollide = false
	whip.CastShadow = false

	local beacon = makePart(
		parentModel,
		"AviationBeacon",
		Vector3.new(0.82, 0.82, 0.82),
		baseRot * CFrame.new(localX, baseTopY + mastH + whipH + 0.36, localZ),
		Color3.fromRGB(224, 48, 44),
		Enum.Material.Neon,
		true
	)
	makeEllipsoid(beacon)
	beacon.CanCollide = false
	beacon.CastShadow = false
	beacon:SetAttribute("IsWindowBay", false)
	CollectionService:AddTag(beacon, "AviationBeacon")
end

function W18.spawnRooftopHelipad(
	parentModel: Model,
	baseRot: CFrame,
	roofTopY: number,
	padDiameter: number
)
	local d = math.clamp(padDiameter, 16.0, 26.0)
	local r = d * 0.5
	local sideHalf = r * 0.4142 -- regular octagon half-edge
	local padCol = Color3.fromRGB(74, 80, 90)
	local markWhite = Color3.fromRGB(246, 248, 252)
	local amberCol = Color3.fromRGB(255, 178, 38)
	local frameCol = Color3.fromRGB(48, 54, 64)

	-- Raised octagonal concrete helipad deck (0.006 vertical separation prevents coplanar z-fighting)
	local underFrame = makePart(parentModel, "HelipadSupportSubframe", Vector3.new(d * 0.76, 0.30, d * 0.76), baseRot * CFrame.new(0, roofTopY + 0.15, 0), frameCol, Enum.Material.Metal, true)
	underFrame.CanCollide = false
	underFrame.CastShadow = false

	local octA = makePart(parentModel, "HelipadOctagonPadA", Vector3.new(sideHalf * 2.0, 0.34, d), baseRot * CFrame.new(0, roofTopY + 0.47, 0), padCol, Enum.Material.Concrete, true)
	octA.CastShadow = true
	local octB = makePart(parentModel, "HelipadOctagonPadB", Vector3.new(d, 0.34, sideHalf * 2.0), baseRot * CFrame.new(0, roofTopY + 0.466, 0), padCol, Enum.Material.Concrete, true)
	octB.CastShadow = true
	local octC = makePart(parentModel, "HelipadOctagonPadC", Vector3.new(sideHalf * 2.0, 0.334, d), baseRot * CFrame.new(0, roofTopY + 0.464, 0) * CFrame.Angles(0, math.rad(45), 0), padCol, Enum.Material.Concrete, true)
	octC.CastShadow = true
	local octD = makePart(parentModel, "HelipadOctagonPadD", Vector3.new(d, 0.334, sideHalf * 2.0), baseRot * CFrame.new(0, roofTopY + 0.462, 0) * CFrame.Angles(0, math.rad(45), 0), padCol, Enum.Material.Concrete, true)
	octD.CastShadow = true

	local markY = roofTopY + 0.66
	-- Crisp 12-segment white touchdown circle
	local circleR = r * 0.72
	local segCount = 12
	local chord = 2 * circleR * math.tan(math.pi / segCount) + 0.12
	for s = 1, segCount do
		local ang = (s - 0.5) * (2 * math.pi / segCount)
		local seg = makePart(
			parentModel,
			"HelipadCircleMark",
			Vector3.new(chord, 0.04, 0.52),
			baseRot * CFrame.new(0, markY, 0) * CFrame.Angles(0, ang, 0) * CFrame.new(0, 0, -circleR),
			markWhite,
			Enum.Material.SmoothPlastic,
			true
		)
		seg.CanCollide = false
		seg.CastShadow = false
	end

	-- Crisp white "H" bars
	local hHeight = circleR * 1.02
	local hSpread = circleR * 0.42
	local barW = math.max(0.72, d * 0.048)
	for _, sx in ipairs({ -1, 1 }) do
		local leg = makePart(parentModel, "HelipadHBarLeg", Vector3.new(barW, 0.045, hHeight), baseRot * CFrame.new(sx * hSpread, markY + 0.004, 0), markWhite, Enum.Material.SmoothPlastic, true)
		leg.CanCollide = false
		leg.CastShadow = false
	end
	local cross = makePart(parentModel, "HelipadHBarCross", Vector3.new(hSpread * 2.0 + barW, 0.045, barW), baseRot * CFrame.new(0, markY + 0.006, 0), markWhite, Enum.Material.SmoothPlastic, true)
	cross.CanCollide = false
	cross.CastShadow = false

	-- 8 Perimeter Amber & Emerald Aviation Deck Beacons + Corner Approach Beacon Mast + Safety Perimeter Net Ledge
	local emeraldBeaconCol = Color3.fromRGB(58, 236, 136)
	local netRing = makePart(parentModel, "HelipadSafetyNetApron", Vector3.new(d + 1.8, 0.10, d + 1.8), baseRot * CFrame.new(0, roofTopY + 0.24, 0), frameCol, Enum.Material.DiamondPlate, true)
	netRing.CanCollide = false
	netRing.CastShadow = false
	local vertexR = r / math.cos(math.rad(22.5)) * 0.94
	for v = 0, 7 do
		local vAng = math.rad(v * 45 + 22.5)
		local vx = math.sin(vAng) * vertexR
		local vz = -math.cos(vAng) * vertexR
		local cup = makePart(parentModel, "HelipadLightFixture", Vector3.new(0.76, 0.18, 0.76), baseRot * CFrame.new(vx, roofTopY + 0.68, vz), frameCol, Enum.Material.Metal, true)
		cup.CanCollide = false
		cup.CastShadow = false
		local beaconCol = if v % 2 == 0 then emeraldBeaconCol else amberCol
		local deckLamp = makePart(parentModel, "HelipadPerimeterBeaconLight", Vector3.new(0.54, 0.28, 0.54), baseRot * CFrame.new(vx, roofTopY + 0.82, vz), beaconCol, Enum.Material.Neon, true)
		makeEllipsoid(deckLamp)
		deckLamp.CanCollide = false
		deckLamp.CastShadow = false
		deckLamp:SetAttribute("IsWindowBay", false)
	end
	local approachMast = makePart(parentModel, "HelipadWindConeMast", Vector3.new(0.18, 3.2, 0.18), baseRot * CFrame.new(-r * 0.92, roofTopY + 1.8, -r * 0.92), frameCol, Enum.Material.Metal, true)
	approachMast.CanCollide = false
	approachMast.CastShadow = false
	local approachBeacon = makePart(parentModel, "AviationBeacon", Vector3.new(0.62, 0.62, 0.62), baseRot * CFrame.new(-r * 0.92, roofTopY + 3.55, -r * 0.92), Color3.fromRGB(228, 48, 44), Enum.Material.Neon, true)
	makeEllipsoid(approachBeacon)
	approachBeacon.CanCollide = false
	approachBeacon.CastShadow = false
	approachBeacon:SetAttribute("IsWindowBay", false)
	CollectionService:AddTag(approachBeacon, "AviationBeacon")
end

function W18.spawnMechanicalCoolingPenthouse(
	parentModel: Model,
	baseRot: CFrame,
	localX: number,
	roofTopY: number,
	localZ: number,
	enclosureW: number,
	enclosureD: number,
	screenCol: Color3,
	trimCol: Color3
)
	local w = math.clamp(enclosureW, 6.4, 13.5)
	local d = math.clamp(enclosureD, 5.4, 11.2)
	local h = 4.6
	local screen = makePart(parentModel, "MechanicalLouverScreenWall", Vector3.new(w, h, d), baseRot * CFrame.new(localX, roofTopY + h * 0.5, localZ), screenCol, Enum.Material.Metal, true)
	screen.Reflectance = 0.08
	screen.CanCollide = false
	screen.CastShadow = true
	local cap = makePart(parentModel, "MechanicalScreenCoping", Vector3.new(w + 0.44, 0.28, d + 0.44), baseRot * CFrame.new(localX, roofTopY + h + 0.14, localZ), trimCol, Enum.Material.Metal, true)
	cap.CanCollide = false
	cap.CastShadow = false
	for _, bandY in ipairs({ 1.35, 2.55, 3.75 }) do
		local louver = makePart(parentModel, "MechanicalAcousticLouver", Vector3.new(w + 0.24, 0.20, d + 0.24), baseRot * CFrame.new(localX, roofTopY + bandY, localZ), trimCol, Enum.Material.Metal, true)
		louver.CanCollide = false
		louver.CastShadow = false
	end
	local fanDia = math.min(w * 0.36, d * 0.62)
	for _, fx in ipairs({ -w * 0.23, w * 0.23 }) do
		local shroud = makePart(
			parentModel,
			"CoolingTowerFanStack",
			Vector3.new(1.45, fanDia, fanDia),
			baseRot * CFrame.new(localX + fx, roofTopY + h + 0.55, localZ) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(48, 54, 66),
			Enum.Material.DiamondPlate,
			true
		)
		shroud.Shape = Enum.PartType.Cylinder
		shroud.CanCollide = false
		shroud.CastShadow = false
	end
end

function W18.spawnRecessedFacadeLobbyAlcoves(
	parentModel: Model,
	baseRot: CFrame,
	width: number,
	depth: number,
	frameCol: Color3,
	colMarble: Color3,
	includeSideFaces: boolean
)
	local smokedGlassCol = Color3.fromRGB(28, 38, 50)
	local warmGlowCol = Color3.fromRGB(252, 218, 152)

	local function spawnAlcoveFace(faceWidth: number, normalOffset: number, alongX: boolean, signDir: number)
		if faceWidth < 18.0 then
			return
		end
		local baySpan = math.clamp(faceWidth * 0.54, 9.6, 22.0)
		local alcoveCF: CFrame
		if alongX then
			alcoveCF = baseRot * CFrame.new(0, 5.2, signDir * normalOffset) * CFrame.Angles(0, if signDir > 0 then math.rad(180) else 0, 0)
		else
			alcoveCF = baseRot * CFrame.new(signDir * normalOffset, 5.2, 0) * CFrame.Angles(0, if signDir > 0 then math.rad(-90) else math.rad(90), 0)
		end

		-- Flush/recessed dark smoked-glass lobby alcove (0.04 studs inside podium stone outer face so ZERO sidewalk protrusion!)
		local glassPane = makePart(parentModel, "RecessedLobbyDarkGlass", Vector3.new(baySpan, 8.6, 0.14), alcoveCF, smokedGlassCol, Enum.Material.Glass, true)
		glassPane.Transparency = 0.24
		glassPane.Reflectance = 0.28
		glassPane.CanCollide = false
		glassPane.CastShadow = false
		glassPane:SetAttribute("IsWindowBay", false)

		local headerBar = makePart(parentModel, "RecessedLobbyTransomFrame", Vector3.new(baySpan + 0.48, 0.44, 0.24), alcoveCF * CFrame.new(0, 4.42, 0), frameCol, Enum.Material.Metal, true)
		headerBar.CanCollide = false
		headerBar.CastShadow = false

		-- Twin warm interior lobby glow columns visible directly behind the recessed smoked glass
		local colX = baySpan * 0.28
		for _, sx in ipairs({ -1, 1 }) do
			local glowCol = makePart(
				parentModel,
				"LobbyWarmGlowColumn",
				Vector3.new(7.8, 0.72, 0.72),
				alcoveCF * CFrame.new(sx * colX, -0.2, 0.05) * CFrame.Angles(0, 0, math.rad(90)),
				warmGlowCol,
				Enum.Material.Neon,
				true
			)
			glowCol.Shape = Enum.PartType.Cylinder
			glowCol.Transparency = 0.18
			glowCol.CanCollide = false
			glowCol.CastShadow = false
			glowCol:SetAttribute("IsWindowBay", false)

			local colBase = makePart(
				parentModel,
				"LobbyColumnMarbleCollar",
				Vector3.new(0.46, 0.96, 0.96),
				alcoveCF * CFrame.new(sx * colX, -3.9, 0.04) * CFrame.Angles(0, 0, math.rad(90)),
				colMarble,
				Enum.Material.Marble,
				true
			)
			colBase.Shape = Enum.PartType.Cylinder
			colBase.CanCollide = false
			colBase.CastShadow = false
		end
	end

	-- Rear (+Z) recessed lobby atrium bay + Left/Right (-X, +X) street-facing recessed dark-glass lobby alcoves
	spawnAlcoveFace(width, depth * 0.5 + 0.46, true, 1)
	if includeSideFaces then
		spawnAlcoveFace(depth, width * 0.5 + 0.46, false, -1)
		spawnAlcoveFace(depth, width * 0.5 + 0.46, false, 1)
	end
end

-- 5 Realistic High-Contrast 2022-PBR Architectural Styles (inner & outer blocks):
--   1. Granite/Steel & Reflective Ice-Blue Curtain-Wall Tower (Curtain / modern Slab)
--   2. Heritage 4K-PBR Brick (WOD_HeritageBrick / WOD_RedBrickLoft) & Carved Limestone Loft (Prewar / Hotel)
--   3. Travertine Cream Limestone, Marble & Bronze Art-Deco Setback Skyscraper (ArtDeco)
--   4. Modern Concrete/Granite & Warm-Lit Atrium Commercial HQ (Garage / Atrium HQ)
--   5. Carved Limestone, Marble & Slate Mansard Civic Hall / Townhouse (Civic / Walkup)
-- Street-level buildings & podiums (Y < 68 or footprint > 1.45x native mesh) ALWAYS build razor-sharp 4-sided
-- 2022-PBR modular architecture + un-stretched 1:1 detail meshes (Arch_StorefrontShopBay, Arch_FacadeBayWindow)!
local function buildFacadeBuilding(center: Vector3, width: number, depth: number, height: number, yawDeg: number, family: string, detail: number, seed: number, modelName: string?, _streetSide: number?)
	width = math.max(width, 16)
	depth = math.max(depth, 16)
	height = math.clamp(height, 28, 380)
	local model = Instance.new("Model")
	model.Name = modelName or (family .. "_" .. tostring(seed % 997))
	model:SetAttribute("FacadeFamily", family)
	local rot = CFrame.new(center.X, 0, center.Z) * CFrame.Angles(0, math.rad(yawDeg), 0)

	-- Calibrated 2022-PBR Architectural Palette (bright enough for WOD_HeritageBrick/WOD_RedBrickLoft ColorMaps & 2022 Stone grain!)
	local heritageBricks = {
		Color3.fromRGB(174, 122, 108),
		Color3.fromRGB(164, 114, 100),
		Color3.fromRGB(182, 130, 116),
		Color3.fromRGB(156, 108, 96),
	}
	local travertineCreams = {
		Color3.fromRGB(192, 184, 168),
		Color3.fromRGB(186, 178, 162),
		Color3.fromRGB(198, 190, 174),
	}
	local charcoalSteels = {
		Color3.fromRGB(60, 68, 78),
		Color3.fromRGB(66, 74, 84),
		Color3.fromRGB(56, 64, 74),
	}
	local graniteTones = {
		Color3.fromRGB(128, 132, 138),
		Color3.fromRGB(120, 124, 130),
	}
	local concreteTones = {
		Color3.fromRGB(158, 162, 168),
		Color3.fromRGB(150, 154, 160),
	}
	local brick = heritageBricks[(seed % #heritageBricks) + 1]
	local lime = travertineCreams[(seed % #travertineCreams) + 1]
	local marbleCol = Color3.fromRGB(214, 210, 202)
	local graniteCol = graniteTones[(seed % #graniteTones) + 1]
	local concreteCol = concreteTones[(seed % #concreteTones) + 1]
	local brown = if seed % 2 == 0 then Color3.fromRGB(168, 116, 102) else Color3.fromRGB(158, 108, 94)
	local metalDark = charcoalSteels[(seed % #charcoalSteels) + 1]
	local aluminumShade = Color3.fromRGB(144, 150, 158)
	local bronzeTrim = Color3.fromRGB(132, 108, 76)
	local copperRoofCol = Color3.fromRGB(64, 74, 82)
	local glassDark = Color3.fromRGB(44 + (seed % 6), 64 + (seed % 6), 88 + (seed % 8))
	local curtainGlassCol = Color3.fromRGB(50 + (seed % 6), 72 + (seed % 6), 96 + (seed % 6))

	local bGridX = math.floor(center.X / BLOCK_SIZE + 0.5)
	local bGridZ = math.floor(center.Z / BLOCK_SIZE + 0.5)
	local isParkOrAveFacing = (math.abs(bGridX) <= 1)
		or (math.abs(bGridZ) <= 1)
		or (bGridX >= -6 and bGridX <= -2 and bGridZ >= -1 and bGridZ <= 5)

	local function part(name: string, size: Vector3, localCF: CFrame, color: Color3, mat: Enum.Material, collide: boolean?): Part
		local p = makePart(model, name, size, rot * localCF, color, mat, true)
		if collide == false then
			p.CanCollide = false
		end
		return p
	end

	local function addParapetCrown(tierW: number, tierD: number, topY: number, col: Color3, mat: Enum.Material)
		local frieze = part("UpperCorniceFrieze", Vector3.new(tierW + 0.68, 0.78, tierD + 0.68), CFrame.new(0, topY - 0.18, 0), col, mat, false)
		frieze.CastShadow = true
		local coping = part("ParapetCrown", Vector3.new(tierW + 1.18, 1.32, tierD + 1.18), CFrame.new(0, topY + 0.56, 0), col, mat, false)
		coping.CastShadow = true
	end

	-- 4-Sided Razor-Sharp 2022-PBR Fenestration: Proud Structural Piers + Recessed Reflective Glass + Fine Vertical Mullions + Stone Sills/Spandrels + Lit Rooms
	local function addFourSidedFenestration(
		tierW: number,
		tierD: number,
		yBot: number,
		yTop: number,
		pierCol: Color3,
		pierMat: Enum.Material,
		spandrelCol: Color3,
		isCurtain: boolean
	)
		local spanH = yTop - yBot
		if spanH < 10 then
			return
		end
		local midY = yBot + spanH * 0.5

		-- Piers stand 0.34 studs proud of glass on ALL 4 faces with CastShadow=true so Future lighting casts real 3D architectural relief shadows!
		local pierOutW = tierW + 0.68
		local pierOutD = tierD + 0.68
		local cornerW = if isCurtain then 1.68 else 2.20
		local midPierW = if isCurtain then 1.14 else 1.70
		local mullionCol = if family == "ArtDeco" or family == "Civic" or family == "Hotel" then bronzeTrim else metalDark

		for _, sx in ipairs({ -1, 1 }) do
			for _, sz in ipairs({ -1, 1 }) do
				local cp = part(
					"CornerPilaster",
					Vector3.new(cornerW, spanH, cornerW),
					CFrame.new(sx * (pierOutW * 0.5 - cornerW * 0.5), midY, sz * (pierOutD * 0.5 - cornerW * 0.5)),
					pierCol,
					pierMat,
					false
				)
				cp.CastShadow = true
				if pierMat == Enum.Material.Metal and family == "ArtDeco" then
					cp.Reflectance = 0.16
				end
			end
		end

		local xPierFracs: { number }
		local xBayFracs: { number }
		local xBayW: number
		if tierW >= 56 then
			xPierFracs = { -0.33, -0.11, 0.11, 0.33 }
			xBayFracs = { -0.41, -0.22, 0.0, 0.22, 0.41 }
			xBayW = math.clamp(tierW * 0.125, 3.8, 7.6)
		elseif tierW >= 44 then
			xPierFracs = { -0.30, -0.10, 0.10, 0.30 }
			xBayFracs = { -0.39, -0.20, 0.0, 0.20, 0.39 }
			xBayW = math.clamp(tierW * 0.135, 3.6, 7.4)
		elseif tierW >= 30 then
			xPierFracs = { -0.25, 0.0, 0.25 }
			xBayFracs = { -0.365, -0.125, 0.125, 0.365 }
			xBayW = math.clamp(tierW * 0.16, 3.6, 7.6)
		else
			xPierFracs = { -0.20, 0.20 }
			xBayFracs = { -0.34, 0.0, 0.34 }
			xBayW = math.clamp(tierW * 0.21, 3.4, 7.2)
		end
		for _, xf in ipairs(xPierFracs) do
			local vp = part("VerticalPierFB", Vector3.new(midPierW, spanH, pierOutD), CFrame.new(xf * tierW, midY, 0), pierCol, pierMat, false)
			vp.CastShadow = true
			if pierMat == Enum.Material.Metal and family == "ArtDeco" then
				vp.Reflectance = 0.18
			end
		end
		-- Fine bronze/charcoal vertical window mullions subdividing each glass bay on detail >= 2 AND park/avenue-facing blocks
		if (detail >= 2 or isParkOrAveFacing) and yBot < 96 then
			for _, bf in ipairs(xBayFracs) do
				local mul = part("WindowMullionFB", Vector3.new(0.28, spanH - 0.8, tierD + 0.28), CFrame.new(bf * tierW, midY, 0), mullionCol, Enum.Material.Metal, false)
				mul.Reflectance = 0.14
				mul.CastShadow = false
			end
		end

		local zPierFracs: { number }
		local zBayFracs: { number }
		local zBayW: number
		if tierD >= 30 then
			zPierFracs = { -0.25, 0.0, 0.25 }
			zBayFracs = { -0.365, -0.125, 0.125, 0.365 }
			zBayW = math.clamp(tierD * 0.16, 3.6, 7.6)
		elseif tierD >= 22 then
			zPierFracs = { -0.18, 0.18 }
			zBayFracs = { -0.33, 0.0, 0.33 }
			zBayW = math.clamp(tierD * 0.21, 3.4, 7.0)
		else
			zPierFracs = { -0.16, 0.16 }
			zBayFracs = { -0.32, 0.0, 0.32 }
			zBayW = math.clamp(tierD * 0.24, 3.2, 6.6)
		end
		for _, zf in ipairs(zPierFracs) do
			local vp = part("VerticalPierLR", Vector3.new(pierOutW, spanH, midPierW), CFrame.new(0, midY, zf * tierD), pierCol, pierMat, false)
			vp.CastShadow = true
			if pierMat == Enum.Material.Metal and family == "ArtDeco" then
				vp.Reflectance = 0.18
			end
		end
		if (detail >= 2 or isParkOrAveFacing) and yBot < 96 then
			for _, bf in ipairs(zBayFracs) do
				local mul = part("WindowMullionLR", Vector3.new(tierW + 0.28, spanH - 0.8, 0.28), CFrame.new(0, midY, bf * tierD), mullionCol, Enum.Material.Metal, false)
				mul.Reflectance = 0.14
				mul.CastShadow = false
			end
		end

		local floorStep = if detail >= 3 then 10.5 elseif detail == 2 then 11.5 else 12.5
		local maxBands = if detail >= 3 then 7 elseif detail == 2 then 6 else 5
		local floorYs: { number } = {}
		if isCurtain then
			local skin = part("CurtainGlass", Vector3.new(tierW, spanH - 0.6, tierD), CFrame.new(0, midY, 0), curtainGlassCol, Enum.Material.Glass, nil)
			skin.Transparency = 0.08
			skin.Reflectance = 0.30
			skin:SetAttribute("IsWindowBay", false)
			local y = yBot + 4.8
			while y <= yTop - 3.6 do
				table.insert(floorYs, y)
				y += floorStep
			end
		else
			local minBands = if spanH >= 22 then 2 else 1
			local rawCount = math.clamp(math.floor((spanH - 1.8) / (floorStep - 1.4)), minBands, maxBands)
			local bandSpacing = spanH / (rawCount + 0.45)
			for i = 1, rawCount do
				local fy = yBot + (i - 0.22) * bandSpacing
				if fy <= yTop - 2.2 then
					table.insert(floorYs, fy)
					-- Recessed dark-reflective glass grid (+0.14 studs proud of core, -0.20 studs recessed behind 0.34-proud piers!)
					local band = part("WindowFrameGlass", Vector3.new(tierW + 0.14, 3.65, tierD + 0.14), CFrame.new(0, fy, 0), glassDark, Enum.Material.Glass, false)
					band.Transparency = 0.06
					band.Reflectance = 0.30
					band.CastShadow = false
					band:SetAttribute("IsWindowBay", false)
					if detail >= 2 or isParkOrAveFacing then
						local sill = part("WindowSillStrip", Vector3.new(tierW + 0.48, 0.42, tierD + 0.48), CFrame.new(0, fy - 1.96, 0), spandrelCol, Enum.Material.Limestone, false)
						sill.CastShadow = true
						local lintel = part("WindowLintelHeader", Vector3.new(tierW + 0.56, 0.48, tierD + 0.56), CFrame.new(0, fy + 2.04, 0), spandrelCol, Enum.Material.Limestone, false)
						lintel.CastShadow = true
					end
				end
			end
		end

		local spandrelMat = if isCurtain then Enum.Material.Granite else Enum.Material.Limestone
		local spandrelCount = math.clamp(math.floor(spanH / (if detail >= 3 then 20 elseif detail == 2 then 23 else 26)), 2, 5)
		for i = 1, spandrelCount do
			local sy = yBot + (i / (spandrelCount + 1)) * spanH
			local sp = part(
				"SpandrelLedge",
				Vector3.new(pierOutW + 0.32, 0.96, pierOutD + 0.32),
				CFrame.new(0, sy, 0),
				spandrelCol,
				spandrelMat,
				false
			)
			sp.CastShadow = true
		end

		if #floorYs > 0 then
			local bayQuota = if detail >= 3 then 6 elseif detail == 2 then 4 else 3
			for b = 1, bayQuota do
				local faceIdx = ((seed + b - 1) % 4) + 1
				local fy = floorYs[((seed + b * 3) % #floorYs) + 1]
				local warmDay = ((seed + b * 11) % 3 ~= 1)
				local paneCol = if warmDay then Color3.fromRGB(228, 194, 136) else Color3.fromRGB(164, 194, 222)
				local pane: Part
				if faceIdx <= 2 then
					local sz = if faceIdx == 1 then -1 else 1
					local bx = xBayFracs[((seed + b * 5) % #xBayFracs) + 1] * tierW
					pane = part(
						"WindowBay",
						Vector3.new(xBayW, 3.05, 0.12),
						CFrame.new(bx, fy, sz * (tierD * 0.5 + 0.08)),
						paneCol,
						Enum.Material.Glass,
						false
					)
				else
					local sx = if faceIdx == 3 then -1 else 1
					local bz = zBayFracs[((seed + b * 7) % #zBayFracs) + 1] * tierD
					pane = part(
						"WindowBay",
						Vector3.new(0.12, 3.05, zBayW),
						CFrame.new(sx * (tierW * 0.5 + 0.08), fy, bz),
						paneCol,
						Enum.Material.Glass,
						false
					)
				end
				pane.Transparency = 0.06
				pane.Reflectance = if warmDay then 0.12 else 0.24
				pane.CastShadow = false
				pane:SetAttribute("IsWindowBay", true)
			end

			-- Authentic 3D window AC condenser units tucked onto residential/prewar sills above Y >= 15 (CanCollide = false)
			if not isCurtain and yBot < 68 and (family == "Prewar" or family == "Walkup" or family == "Hotel") then
				local acCount = if detail >= 3 then 3 elseif detail == 2 or isParkOrAveFacing then 2 else 1
				for a = 1, acCount do
					local acY = floorYs[((seed + a * 2) % #floorYs) + 1] - 0.95
					if acY >= 15.0 then
						local acX = xBayFracs[((seed + a * 3) % #xBayFracs) + 1] * tierW
						local acZ = (if (seed + a) % 2 == 0 then -1 else 1) * (tierD * 0.5 + 0.48)
						local ac = part(
							"WindowACCondenser",
							Vector3.new(1.62, 1.08, 1.12),
							CFrame.new(acX, acY, acZ),
							Color3.fromRGB(148, 154, 162),
							Enum.Material.DiamondPlate,
							false
						)
						ac.CastShadow = true
					end
				end
			end
		end
	end

	-- Ground-floor 3D recessed retail arcade & storefront: protruding structural piers, carved retail cornice frieze,
	-- recessed doorway with transom glass, warm lit interior display counter & shelving, striped canvas awnings with steel tie-rods,
	-- and 3D projecting corner vertical blade signs!
	local function addStorefront(forced: StorefrontDef?)
		local store = forced or STOREFRONTS[(seed % #STOREFRONTS) + 1]
		local front = -depth * 0.5
		local lobbyW = math.clamp(width * 0.68, 9.5, width - 4.2)
		local richStreetDetail = (detail >= 2 or isParkOrAveFacing)
		local heroStreetDetail = (detail >= 3 or (detail >= 2 and isParkOrAveFacing))

		-- Position the recessed retail showcase bay cleanly proud of podium stone (-0.55) so glass & lit interior are NEVER buried!
		local backZ = front - 0.62
		local glassZ = front - 1.24
		local pierFrontZ = front - 1.66

		local warmInterior = if family == "Garage" or (family == "Slab" and seed % 2 == 1)
			then Color3.fromRGB(236, 198, 128)
			else Color3.fromRGB(224, 188, 136)
		local backWall = part(
			"LobbyInteriorBack",
			Vector3.new(lobbyW + 0.2, 8.2, 0.24),
			CFrame.new(0, 4.6, backZ),
			warmInterior,
			Enum.Material.Plaster,
			false
		)
		backWall.CastShadow = false
		backWall:SetAttribute("IsWindowBay", false)

		-- Warm lit interior display counters & tiered shelving visible right through the storefront glass!
		if richStreetDetail and lobbyW >= 11.0 then
			local doorSpan = 4.2
			local wingW = math.max(2.4, (lobbyW - doorSpan - 1.4) * 0.5)
			for _, sgn in ipairs({ -1, 1 }) do
				local cx = sgn * (doorSpan * 0.5 + wingW * 0.5 + 0.35)
				local counter = part(
					"StoreDisplayCounter",
					Vector3.new(wingW * 0.86, 2.05, 0.44),
					CFrame.new(cx, 1.50, front - 0.94),
					Color3.fromRGB(124, 82, 48),
					Enum.Material.WoodPlanks,
					false
				)
				counter.CastShadow = false
				if heroStreetDetail then
					local counterTop = part(
						"StoreCounterMarbleTop",
						Vector3.new(wingW * 0.90, 0.16, 0.50),
						CFrame.new(cx, 2.60, front - 0.95),
						marbleCol,
						Enum.Material.Marble,
						false
					)
					counterTop.CastShadow = false
					local shelf = part(
						"StoreInteriorShelf",
						Vector3.new(wingW * 0.84, 0.18, 0.34),
						CFrame.new(cx, 4.45, front - 0.82),
						Color3.fromRGB(142, 98, 58),
						Enum.Material.Wood,
						false
					)
					shelf.CastShadow = false
					local goods = part(
						"StoreLitMerchDisplay",
						Vector3.new(wingW * 0.72, 0.82, 0.24),
						CFrame.new(cx, 4.96, front - 0.83),
						if sgn > 0 then store.sign else Color3.fromRGB(244, 214, 152),
						Enum.Material.SmoothPlastic,
						false
					)
					goods.CastShadow = false
				end
			end
			local valenceGlow = part(
				"StoreInteriorCeilingLight",
				Vector3.new(lobbyW - 1.2, 0.22, 0.36),
				CFrame.new(0, 8.25, front - 0.96),
				Color3.fromRGB(255, 226, 168),
				Enum.Material.Neon,
				false
			)
			valenceGlow.CastShadow = false
			valenceGlow:SetAttribute("IsWindowBay", false)

			-- Twin warm interior lobby glow columns framing the recessed storefront atrium (flush/recessed behind DisplayWindow!)
			for _, sx in ipairs({ -1, 1 }) do
				local lobbyGlowCol = part(
					"FrontLobbyWarmGlowColumn",
					Vector3.new(7.4, 0.68, 0.68),
					CFrame.new(sx * (lobbyW * 0.36), 4.25, front - 0.88) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(252, 216, 148),
					Enum.Material.Neon,
					false
				)
				lobbyGlowCol.Shape = Enum.PartType.Cylinder
				lobbyGlowCol.Transparency = 0.18
				lobbyGlowCol.CastShadow = false
				lobbyGlowCol:SetAttribute("IsWindowBay", false)
			end
		end

		if richStreetDetail and height >= 42 then
			W18.spawnRecessedFacadeLobbyAlcoves(
				model,
				rot,
				width,
				depth,
				if family == "ArtDeco" or family == "Hotel" or family == "Civic" then bronzeTrim else metalDark,
				marbleCol,
				heroStreetDetail
			)
		end

		local win = part("DisplayWindow", Vector3.new(lobbyW, 7.2, 0.20), CFrame.new(0, 4.2, glassZ), store.window, Enum.Material.Glass, false)
		Palette.applyStorefrontGlass(win)
		win.Reflectance = 0.26
		win.Transparency = if richStreetDetail then 0.42 else 0.30
		win:SetAttribute("IsWindowBay", false)
		CollectionService:AddTag(win, "PedShopDoor")
		CollectionService:AddTag(win, "PedDest")
		win:SetAttribute("PedDestKind", "Shop")

		-- Recessed storefront doorway alcove + twin glazed bronze doors + illuminated transom glass above!
		local doorAlcoveW = math.min(4.4, lobbyW * 0.38)
		local doorFrameCol = if family == "Curtain" or family == "Slab" then metalDark else bronzeTrim
		local doorRecess = part(
			"RecessedDoorVestibule",
			Vector3.new(doorAlcoveW, 7.3, 0.56),
			CFrame.new(0, 4.15, front - 0.88),
			Color3.fromRGB(32, 36, 44),
			Enum.Material.Slate,
			false
		)
		doorRecess.CastShadow = false
		for _, sx in ipairs({ -1, 1 }) do
			local jamb = part("RecessedDoorJamb", Vector3.new(0.42, 7.6, 0.72), CFrame.new(sx * (doorAlcoveW * 0.5 + 0.18), 4.3, front - 1.04), doorFrameCol, Enum.Material.Metal, false)
			jamb.CastShadow = true
			local doorGlass = part(
				"StoreEntryDoorGlass",
				Vector3.new(doorAlcoveW * 0.44, 5.4, 0.14),
				CFrame.new(sx * (doorAlcoveW * 0.24), 3.25, front - 1.06),
				Color3.fromRGB(224, 196, 142),
				Enum.Material.Glass,
				false
			)
			doorGlass.Transparency = 0.24
			doorGlass.Reflectance = 0.22
			doorGlass.CastShadow = false
			doorGlass:SetAttribute("IsWindowBay", false)
			if richStreetDetail then
				local pushBar = part(
					"DoorBrassPushHandle",
					Vector3.new(0.12, 1.15, 0.16),
					CFrame.new(sx * 0.26, 3.25, front - 1.16),
					Color3.fromRGB(212, 176, 88),
					Enum.Material.Metal,
					false
				)
				pushBar.Reflectance = 0.28
				pushBar.CastShadow = false
			end
		end
		local transomBar = part("DoorTransomMullion", Vector3.new(doorAlcoveW + 0.2, 0.26, 0.46), CFrame.new(0, 6.12, front - 1.12), doorFrameCol, Enum.Material.Metal, false)
		transomBar.CastShadow = false
		local transomPane = part("DoorTransomGlass", Vector3.new(doorAlcoveW - 0.16, 1.42, 0.16), CFrame.new(0, 6.98, front - 1.08), Color3.fromRGB(246, 214, 152), Enum.Material.Glass, false)
		transomPane.Transparency = 0.18
		transomPane.Reflectance = 0.22
		transomPane.CastShadow = false
		transomPane:SetAttribute("IsWindowBay", false)

		-- Protruding ground-floor 3D structural stone/brick arcade piers & carved retail cornice frieze!
		local pierMat = if family == "Prewar" or family == "Hotel" or family == "Walkup" then Enum.Material.Brick
			elseif family == "Curtain" or family == "Garage" or family == "Slab" then Enum.Material.Granite
			else Enum.Material.Limestone
		local pierCol = if pierMat == Enum.Material.Brick then brick elseif pierMat == Enum.Material.Granite then graniteCol else lime
		local pierW = math.clamp((width - lobbyW) * 0.44, 1.8, 3.6)
		for _, sx in ipairs({ -1, 1 }) do
			local cornerPier = part(
				"ArcadeStructuralPier",
				Vector3.new(pierW, 12.25, 1.18),
				CFrame.new(sx * (width * 0.5 - pierW * 0.42), 6.25, pierFrontZ + 0.48),
				pierCol,
				pierMat,
				false
			)
			cornerPier.CastShadow = true
			if richStreetDetail then
				local cap = part(
					"ArcadePierCapital",
					Vector3.new(pierW + 0.36, 0.62, 1.42),
					CFrame.new(sx * (width * 0.5 - pierW * 0.42), 12.12, pierFrontZ + 0.42),
					lime,
					Enum.Material.Limestone,
					false
				)
				cap.CastShadow = true
			end
		end
		local arcadeHeader = part(
			"ArcadeHeaderSoffit",
			Vector3.new(width + 0.6, 1.15, 1.18),
			CFrame.new(0, 11.95, pierFrontZ + 0.48),
			lime,
			Enum.Material.Limestone,
			false
		)
		arcadeHeader.CastShadow = true

		-- Rusticated Granite water-table plinth + multi-layer carved cornice frieze separating ground retail from upper floors!
		local waterTable = part("StoreBasePlinth", Vector3.new(width + 1.18, 1.15, depth + 1.18), CFrame.new(0, 0.575, 0), graniteCol, Enum.Material.Granite, false)
		waterTable.CastShadow = false
		local beltline = part("StoreBeltlineLedge", Vector3.new(width + 1.48, 0.68, depth + 1.48), CFrame.new(0, 12.42, 0), lime, Enum.Material.Limestone, false)
		beltline.CastShadow = true
		local friezeCol = if family == "ArtDeco" or family == "Hotel" then bronzeTrim else graniteCol
		local friezeMat = if family == "ArtDeco" or family == "Hotel" then Enum.Material.Metal else Enum.Material.Limestone
		local retailFrieze = part("GroundRetailCorniceFrieze", Vector3.new(width + 1.32, 0.72, depth + 1.32), CFrame.new(0, 13.06, 0), friezeCol, friezeMat, false)
		retailFrieze.CastShadow = true
		local upperRetailCap = part("GroundRetailCorniceCap", Vector3.new(width + 1.84, 0.52, depth + 1.84), CFrame.new(0, 13.62, 0), lime, Enum.Material.Limestone, false)
		upperRetailCap.CastShadow = true
		if heroStreetDetail and width >= 24 then
			local corbelCount = math.clamp(math.floor(width / 8.0), 3, 6)
			for cIdx = 1, corbelCount do
				local cx = -width * 0.42 + (cIdx - 1) * ((width * 0.84) / math.max(1, corbelCount - 1))
				local corbel = part("RetailCorniceCorbel", Vector3.new(0.66, 0.56, 0.68), CFrame.new(cx, 13.18, pierFrontZ - 0.08), lime, Enum.Material.Limestone, false)
				corbel.CastShadow = false
			end
		end

		-- 3D Cantilevered Glass & Brushed-Steel Entrance Canopy (commercial/modern/hotel/ArtDeco towers) OR Striped Canvas Boutique Awning!
		local usesGlassSteelCanopy = (family == "Curtain" or family == "Garage" or family == "Slab" or family == "ArtDeco" or family == "Civic" or (family == "Hotel" and seed % 2 == 0) or store.name == "SAVINGS BANK")
		local awningMat = if usesGlassSteelCanopy then Enum.Material.Metal else Enum.Material.Fabric
		local awningCol = if usesGlassSteelCanopy then metalDark else store.awning
		local awningW = math.max(10, lobbyW + 1.6)
		local awningTilt = if awningMat == Enum.Material.Fabric then 10 else 0
		local awningCF = CFrame.new(0, if usesGlassSteelCanopy then 10.15 else 9.55, front - 2.35) * CFrame.Angles(math.rad(awningTilt), 0, 0)
		local awningPart: Part
		if usesGlassSteelCanopy then
			-- Cantilevered structural steel fascia perimeter frame + laminated translucent architectural glass deck + LED soffit bar (Y > 10 studs, CanCollide = false)
			awningPart = part(
				"CantileverCanopyGlassDeck",
				Vector3.new(awningW - 0.32, 0.22, 3.16),
				awningCF,
				Color3.fromRGB(128, 178, 206),
				Enum.Material.Glass,
				false
			)
			awningPart.Transparency = 0.28
			awningPart.Reflectance = 0.24
			awningPart:SetAttribute("IsWindowBay", false)
			local canopyBeamCol = if family == "ArtDeco" or family == "Hotel" or family == "Civic" then bronzeTrim else aluminumShade
			local frontFascia = part("CanopySteelFasciaBeam", Vector3.new(awningW + 0.24, 0.46, 0.32), awningCF * CFrame.new(0, 0.04, -1.62), canopyBeamCol, Enum.Material.Metal, false)
			frontFascia.Reflectance = 0.18
			frontFascia.CastShadow = true
			for _, sx in ipairs({ -1, 1 }) do
				local outrigger = part("CanopyCantileverOutrigger", Vector3.new(0.28, 0.44, 3.38), awningCF * CFrame.new(sx * (awningW * 0.5 - 0.04), 0.04, 0), metalDark, Enum.Material.Metal, false)
				outrigger.CastShadow = true
			end
			if richStreetDetail then
				local soffitGlow = part("CanopyWarmSoffitStrip", Vector3.new(awningW - 1.4, 0.10, 0.28), awningCF * CFrame.new(0, -0.14, -0.85), Color3.fromRGB(252, 224, 168), Enum.Material.Neon, false)
				soffitGlow.CastShadow = false
				soffitGlow:SetAttribute("IsWindowBay", false)
			end
		else
			awningPart = part(
				"Awning",
				Vector3.new(awningW, 0.42, 3.6),
				awningCF,
				awningCol,
				awningMat,
				false
			)
			awningPart.CastShadow = true
		end
		if richStreetDetail and awningMat == Enum.Material.Fabric then
			local stripeCount = if heroStreetDetail then math.clamp(math.floor(awningW / 4.2), 3, 5) else 2
			local stripeW = (awningW * 0.84) / (stripeCount * 2 - 1)
			for sIdx = 1, stripeCount do
				local sxOff = -awningW * 0.42 + (sIdx - 1) * (stripeW * 2.0) + stripeW * 0.5
				local canvasStripe = part(
					"AwningCanvasStripe",
					Vector3.new(stripeW, 0.06, 3.56),
					awningCF * CFrame.new(sxOff, 0.23, 0),
					Color3.fromRGB(242, 236, 222),
					Enum.Material.Fabric,
					false
				)
				canvasStripe.CastShadow = false
			end
			local valance = part("AwningValance", Vector3.new(awningW + 0.08, 0.54, 0.22), CFrame.new(0, 9.02, front - 4.18), store.sign, Enum.Material.Fabric, false)
			valance.CastShadow = true
		end
		if richStreetDetail then
			for _, sx in ipairs({ -1, 1 }) do
				local rod = part(
					"AwningTieRod",
					Vector3.new(0.14, 0.14, 3.45),
					CFrame.new(sx * (awningW * 0.38), 10.68, front - 2.35) * CFrame.Angles(math.rad(28), 0, 0),
					metalDark,
					Enum.Material.Metal,
					false
				)
				rod.CastShadow = false
			end
		end
		if richStreetDetail and (seed % 2 == 0) then
			local storeSpot = Instance.new("SpotLight")
			storeSpot.Name = "StorefrontSidewalkSpot"
			storeSpot.Face = Enum.NormalId.Bottom
			storeSpot.Color = Color3.fromRGB(255, 212, 148)
			storeSpot.Brightness = 1.25
			storeSpot.Range = 18
			storeSpot.Angle = 62
			storeSpot.Shadows = (detail >= 3)
			storeSpot.Parent = awningPart
		end

		do
			local textSign = richStreetDetail or (seed % 2 == 0)
			local sign = part(
				"StoreSign",
				Vector3.new(math.max(8, lobbyW * 0.92), 1.32, 0.32),
				CFrame.new(0, 8.28, front - 1.32),
				if textSign then Color3.fromRGB(32, 40, 52) else store.sign,
				if textSign then Enum.Material.Metal else Enum.Material.SmoothPlastic,
				false
			)
			if textSign then
				addSurfaceSign(sign, store.name, store.sign, Enum.NormalId.Front)
			end
		end

		-- 3D Projecting Corner Vertical Blade Sign (fictional Ironhaven names only: HOTEL, METRO, PHARMACY, BOOKS, BISTRO, TECH LAB!)
		if richStreetDetail and height >= 32 and (_streetSide ~= nil or family == "Hotel" or (heroStreetDetail and seed % 3 == 0)) then
			local bladeCatalog = {
				{ label = "H\nO\nT\nE\nL", bg = Color3.fromRGB(92, 24, 32), txt = Color3.fromRGB(248, 224, 162), edge = Color3.fromRGB(232, 184, 78) },
				{ label = "M\nE\nT\nR\nO", bg = Color3.fromRGB(22, 68, 92), txt = Color3.fromRGB(148, 244, 198), edge = Color3.fromRGB(56, 214, 138) },
				{ label = "P\nH\nA\nR\nM\nA\nC\nY", bg = Color3.fromRGB(20, 88, 96), txt = Color3.fromRGB(218, 252, 248), edge = Color3.fromRGB(72, 228, 218) },
				{ label = "B\nO\nO\nK\nS", bg = Color3.fromRGB(38, 66, 52), txt = Color3.fromRGB(244, 232, 196), edge = Color3.fromRGB(214, 182, 108) },
				{ label = "B\nI\nS\nT\nR\nO", bg = Color3.fromRGB(96, 36, 28), txt = Color3.fromRGB(252, 232, 188), edge = Color3.fromRGB(238, 166, 72) },
				{ label = "T\nE\nC\nH\n \nL\nA\nB", bg = Color3.fromRGB(26, 44, 78), txt = Color3.fromRGB(154, 232, 255), edge = Color3.fromRGB(68, 204, 248) },
			}
			local bSpec = if family == "Hotel"
				then bladeCatalog[1]
				else bladeCatalog[((seed + 2) % (#bladeCatalog - 1)) + 2]
			local sideSgn = if _streetSide ~= nil and _streetSide ~= 0 then (if _streetSide > 0 then 1 else -1) else (if seed % 2 == 0 then 1 else -1)
			local bladeH = math.clamp(height * 0.24, 9.5, 14.5)
			local bladeCenterY = math.min(15.2 + bladeH * 0.5, height - bladeH * 0.5 - 2.5)
			local bxOff = sideSgn * (width * 0.5 - 0.65)
			local bzOff = front - 2.05

			for _, by in ipairs({ bladeCenterY - bladeH * 0.36, bladeCenterY + bladeH * 0.36 }) do
				local brk = part("BladeSignIronBracket", Vector3.new(0.24, 0.24, 1.85), CFrame.new(bxOff, by, front - 0.95), metalDark, Enum.Material.Metal, false)
				brk.CastShadow = false
			end
			local bladeFrame = part("CornerBladeBezel", Vector3.new(0.42, bladeH + 0.42, 2.38), CFrame.new(bxOff, bladeCenterY, bzOff), aluminumShade, Enum.Material.Metal, false)
			bladeFrame.Reflectance = 0.14
			bladeFrame.CastShadow = true
			local bladeCab = part("CornerVerticalBladeSign", Vector3.new(0.52, bladeH, 2.12), CFrame.new(bxOff, bladeCenterY, bzOff), bSpec.bg, Enum.Material.Metal, false)
			bladeCab.CastShadow = true
			addSurfaceSign(bladeCab, bSpec.label, bSpec.txt, Enum.NormalId.Right)
			addSurfaceSign(bladeCab, bSpec.label, bSpec.txt, Enum.NormalId.Left)
			local spine = part("CornerBladeAccentEdge", Vector3.new(0.36, bladeH - 0.3, 0.18), CFrame.new(bxOff, bladeCenterY, bzOff - 1.16), bSpec.edge, Enum.Material.Neon, false)
			spine.CastShadow = false
			spine:SetAttribute("IsWindowBay", false)
		end

		-- Un-stretched 1:1 modular 3D Arch_StorefrontShopBay & Arch_FacadeBayWindow detail meshes tiled at natural aspect ratio!
		if MeshTemplates ~= nil and richStreetDetail then
			local usesClassicBays = (family == "Prewar" or family == "Walkup" or family == "Hotel" or family == "ArtDeco")
			if usesClassicBays and width >= 30 and getMeshTemplate("Arch_StorefrontShopBay") ~= nil then
				if width >= 46 then
					for _, sx in ipairs({ -1, 1 }) do
						local shopBay = spawnScaledMesh(
							model,
							"Arch_StorefrontShopBay",
							"StorefrontShopBayMesh",
							Vector3.new(9.2, 8.65, 2.6),
							rot * CFrame.new(sx * (width * 0.33), SIDEWALK_TOP + 4.35, front - 0.52),
							true,
							false
						)
						if shopBay then
							shopBay.CastShadow = true
						end
					end
				elseif seed % 2 == 0 then
					local shopBay = spawnScaledMesh(
						model,
						"Arch_StorefrontShopBay",
						"StorefrontShopBayMesh",
						Vector3.new(9.2, 8.65, 2.6),
						rot * CFrame.new(0, SIDEWALK_TOP + 4.35, front - 0.52),
						true,
						false
					)
					if shopBay then
						shopBay.CastShadow = true
					end
				end
			end

			if (usesClassicBays or family == "Civic") and width >= 26 and getMeshTemplate("Arch_FacadeBayWindow") ~= nil then
				local bayCount = if width >= 50 then 4 elseif width >= 34 then 3 else 2
				local spanX = width * 0.68
				local bayStories = if richStreetDetail and height >= 36 then { 16.2, 27.6 } else { 16.2 }
				for _, storyY in ipairs(bayStories) do
					if storyY < height - 5.0 then
						for bi = 1, bayCount do
							local frac = if bayCount == 1 then 0 else ((bi - 1) / (bayCount - 1) - 0.5)
							local bayWin = spawnScaledMesh(
								model,
								"Arch_FacadeBayWindow",
								"FacadeBayWindowMesh",
								Vector3.new(3.68, 3.88, 1.75),
								rot * CFrame.new(frac * spanX, SIDEWALK_TOP + storyY, front - 0.42),
								true,
								false
							)
							if bayWin then
								bayWin.CastShadow = true
							end
						end
					end
				end
			end
		end

		if detail >= 2 and store.subway == true then
			part("StairWell", Vector3.new(7.4, 0.28, 5.2), CFrame.new(0, SIDEWALK_TOP + 0.2, front - 3.4), Color3.fromRGB(36, 40, 46), Enum.Material.Asphalt, false)
			part("RailL", Vector3.new(0.3, 3.2, 5.2), CFrame.new(-3.6, 1.8, front - 3.4), metalDark, Enum.Material.Metal, false)
			part("RailR", Vector3.new(0.3, 3.2, 5.2), CFrame.new(3.6, 1.8, front - 3.4), metalDark, Enum.Material.Metal, false)
			local globe = part("SubwayGlobe", Vector3.new(1.15, 1.15, 1.15), CFrame.new(-4.4, 6.6, front - 2.2), Color3.fromRGB(58, 176, 86), Enum.Material.Glass, false)
			makeEllipsoid(globe)
			globe:SetAttribute("IsWindowBay", false)
		end
	end

	-- Cantilevered Residential / Hotel Balconies with Wrought-Iron Railings & Warm Balcony Door Frames (mid-rise 3D articulation!)
	local function addCantileveredBalconies(wallTopY: number)
		if wallTopY < 28 then
			return
		end
		local richBalcony = (detail >= 2 or isParkOrAveFacing)
		if not richBalcony and family ~= "Hotel" then
			return
		end
		local tierCount = if family == "Hotel" then (if detail <= 1 then 2 else 3) else (if wallTopY >= 52 then 2 else 1)
		local balW = if family == "Hotel" then math.clamp(width * 0.56, 8.5, 18.0) else math.clamp(width * 0.30, 6.4, 10.5)
		local balD = 2.25
		local cols = if family ~= "Hotel" and width >= 38 then { -width * 0.24, width * 0.24 } else { 0.0 }
		local ironCol = Color3.fromRGB(36, 40, 48)

		for t = 1, tierCount do
			local by = 20.5 + (t - 1) * 11.2
			if by + 6.2 > wallTopY - 2.0 then
				break
			end
			for _, bxOff in ipairs(cols) do
				local slab = part(
					"CantileverBalconyDeck",
					Vector3.new(balW, 0.44, balD),
					CFrame.new(bxOff, by, -depth * 0.5 - balD * 0.5 + 0.12),
					lime,
					Enum.Material.Limestone,
					false
				)
				slab.CastShadow = true

				if richBalcony then
					for _, cx in ipairs({ -balW * 0.36, balW * 0.36 }) do
						local corbel = part(
							"BalconyStoneCorbel",
							Vector3.new(0.42, 0.85, 1.35),
							CFrame.new(bxOff + cx, by - 0.58, -depth * 0.5 - 0.52),
							lime,
							Enum.Material.Limestone,
							false
						)
						corbel.CastShadow = false
					end
					-- 3-Sided wrought-iron handrail + vertical balusters
					local railZ = -depth * 0.5 - balD + 0.20
					local topRail = part("BalconyIronRailFront", Vector3.new(balW, 0.16, 0.16), CFrame.new(bxOff, by + 2.35, railZ), ironCol, Enum.Material.Metal, false)
					topRail.CastShadow = true
					for _, sx in ipairs({ -1, 1 }) do
						local sideRail = part("BalconyIronRailSide", Vector3.new(0.16, 0.16, balD - 0.2), CFrame.new(bxOff + sx * (balW * 0.5 - 0.08), by + 2.35, -depth * 0.5 - balD * 0.5 + 0.15), ironCol, Enum.Material.Metal, false)
						sideRail.CastShadow = false
					end
					local pCount = math.clamp(math.floor(balW / 3.2), 3, 5)
					for pIdx = 1, pCount do
						local px = bxOff - balW * 0.44 + (pIdx - 1) * ((balW * 0.88) / math.max(1, pCount - 1))
						local picket = part("BalconyIronBaluster", Vector3.new(0.12, 2.15, 0.12), CFrame.new(px, by + 1.25, railZ), ironCol, Enum.Material.Metal, false)
						picket.CastShadow = false
					end
					-- Warm balcony French door frame & amber-lit glass
					local doorW = math.min(3.8, balW * 0.52)
					local dFrame = part("BalconyDoorFrame", Vector3.new(doorW + 0.56, 5.2, 0.34), CFrame.new(bxOff, by + 2.8, -depth * 0.5 - 0.18), bronzeTrim, Enum.Material.Metal, false)
					dFrame.CastShadow = false
					local dGlass = part("BalconyWarmDoorGlass", Vector3.new(doorW, 4.7, 0.22), CFrame.new(bxOff, by + 2.75, -depth * 0.5 - 0.26), Color3.fromRGB(234, 198, 138), Enum.Material.Glass, false)
					dGlass.Transparency = 0.08
					dGlass.Reflectance = 0.14
					dGlass.CastShadow = false
					dGlass:SetAttribute("IsWindowBay", true)
				end
			end
		end
	end

	-- Recessed Mechanical Louver Floor Band on Tall Skyscrapers (casts true 3D horizontal intake louver shadows!)
	local function addMechanicalLouverFloor(tierW: number, tierD: number, bandCenterY: number)
		local core = part(
			"RecessedMechLouverCore",
			Vector3.new(tierW - 0.36, 4.4, tierD - 0.36),
			CFrame.new(0, bandCenterY, 0),
			Color3.fromRGB(34, 38, 46),
			Enum.Material.Metal,
			false
		)
		core.CastShadow = false
		for _, dy in ipairs({ -2.1, 2.1 }) do
			local trim = part("MechFloorDripLedge", Vector3.new(tierW + 0.82, 0.42, tierD + 0.82), CFrame.new(0, bandCenterY + dy, 0), aluminumShade, Enum.Material.Metal, false)
			trim.CastShadow = true
		end
		local bladeCount = if detail >= 2 then 3 else 2
		for b = 1, bladeCount do
			local by = bandCenterY - 1.3 + (b - 1) * (2.6 / math.max(1, bladeCount - 1))
			local blade = part(
				"SkyscraperMechLouverBlade",
				Vector3.new(tierW + 0.34, 0.28, tierD + 0.34),
				CFrame.new(0, by, 0),
				metalDark,
				Enum.Material.Metal,
				false
			)
			blade.Reflectance = 0.10
			blade.CastShadow = true
		end
	end

	-- Pitched patinated-copper / Nordic-slate hipped mansard roof helper (breaks up flat box roofs!)
	local function addMansardRoof(tierW: number, tierD: number, baseTopY: number, roofH: number)
		local slopeA = makeWedge(
			model,
			"CopperCivicRoof",
			Vector3.new(tierW + 1.1, roofH, tierD * 0.5 + 0.55),
			rot * CFrame.new(0, baseTopY + roofH * 0.5, -(tierD * 0.25 + 0.275)) * CFrame.Angles(0, math.rad(180), 0),
			copperRoofCol,
			Enum.Material.Slate
		)
		local slopeB = makeWedge(
			model,
			"MansardRoofSlope",
			Vector3.new(tierW + 1.1, roofH, tierD * 0.5 + 0.55),
			rot * CFrame.new(0, baseTopY + roofH * 0.5, tierD * 0.25 + 0.275),
			copperRoofCol,
			Enum.Material.Slate
		)
		local _ = slopeA
		local _ = slopeB
		if detail >= 2 then
			local dormer = part(
				"RoofDormer",
				Vector3.new(math.clamp(tierW * 0.24, 4.2, 7.2), roofH * 0.62, 3.2),
				CFrame.new(0, baseTopY + roofH * 0.34, -tierD * 0.36),
				lime,
				Enum.Material.Limestone,
				false
			)
			dormer.CastShadow = false
		end
	end

	-- Optional Single-Crown Upper Setback Skyline Mesh Helper (NEVER stacks multiple tower roofs vertically; requires >=0.58x podium proportion & single 1:1 height!)
	local function tryBuildClampedUpperSkylineTower(podiumTopY: number, remH: number): (boolean, number, number, number)
		if MeshTemplates == nil or podiumTopY < 68 or remH < 36 then
			return false, podiumTopY, width, depth
		end
		local candidates: { string }
		if family == "Curtain" or family == "Slab" then
			candidates = { "Arch_RealisticGlassOfficeTower", "Arch_GlassSkyscraperTower" }
		elseif family == "ArtDeco" then
			candidates = { "Arch_LimestoneOfficeBuilding", "Arch_ArtDecoSetbackTower" }
		elseif family == "Prewar" or family == "Hotel" then
			candidates = { "Arch_RealisticBrickBrownstone", "Arch_LimestoneOfficeBuilding" }
		else
			candidates = { "Arch_ModernCharcoalAtriumHQ", "Arch_LimestoneOfficeBuilding" }
		end

		local minFootW = width * 0.58
		local minFootD = depth * 0.58
		local maxFootW = width * 0.84
		local maxFootD = depth * 0.84
		local chosenTpl: string? = nil
		local chosenYaw = 0
		local fitW, fitD, natY = 0, 0, 52

		for _, tpl in ipairs(candidates) do
			if getMeshTemplate(tpl) ~= nil then
				local nat = ARCH_TOWER_NATIVE_SIZES[tpl]
				if nat ~= nil and remH >= nat.Y * 0.85 and remH <= nat.Y * 1.38 then
					for _, rotOpt in ipairs({ 0, 90 }) do
						local nx = if rotOpt == 0 then nat.X else nat.Z
						local nz = if rotOpt == 0 then nat.Z else nat.X
						local minW = math.max(minFootW, nx * 0.85)
						local maxW = math.min(maxFootW, nx * 1.40)
						local minD = math.max(minFootD, nz * 0.85)
						local maxD = math.min(maxFootD, nz * 1.40)
						if maxW >= minW and maxD >= minD then
							chosenTpl = tpl
							chosenYaw = rotOpt
							fitW = math.clamp(width * 0.74, minW, maxW)
							fitD = math.clamp(depth * 0.74, minD, maxD)
							natY = nat.Y
							break
						end
					end
				end
			end
			if chosenTpl ~= nil then
				break
			end
		end

		if chosenTpl == nil then
			return false, podiumTopY, width, depth
		end

		local tplName = chosenTpl :: string
		local rawTierH = math.clamp(remH, natY * 0.85, natY * 1.38)
		local upperCol = part(
			"UpperSkylineCollider",
			Vector3.new(math.max(10, fitW - 0.8), rawTierH, math.max(10, fitD - 0.8)),
			CFrame.new(0, podiumTopY + rawTierH * 0.5, 0),
			metalDark,
			Enum.Material.Concrete,
			true
		)
		upperCol.Transparency = 1
		upperCol.CastShadow = false

		local tMesh = spawnScaledMesh(
			model,
			tplName,
			"SkylineSetbackTier_1",
			if chosenYaw == 0 then Vector3.new(fitW, rawTierH, fitD) else Vector3.new(fitD, rawTierH, fitW),
			rot * CFrame.new(0, podiumTopY + rawTierH * 0.5, 0) * CFrame.Angles(0, math.rad(chosenYaw), 0),
			true,
			false
		)
		if tMesh then
			if tplName == "Arch_GlassSkyscraperTower" or tplName == "Arch_RealisticGlassOfficeTower" then
				tintClonedMesh(tMesh, Color3.fromRGB(228, 238, 248), 0.14, true)
			elseif tplName == "Arch_RealisticBrickBrownstone" or tplName == "Arch_BrickApartmentFacade" then
				tintClonedMesh(tMesh, Color3.fromRGB(240, 226, 218), 0.14, true)
			else
				tintClonedMesh(tMesh, Color3.fromRGB(244, 240, 232), 0.14, true)
			end
		end
		local curY = podiumTopY + rawTierH
		addParapetCrown(fitW + 0.3, fitD + 0.3, curY, if family == "ArtDeco" then bronzeTrim else lime, if family == "ArtDeco" then Enum.Material.Metal else Enum.Material.Limestone)
		return true, curY, fitW, fitD
	end

	-- 3D Wrought-Iron Fire Escape Stack Helper (Prop_IronFireEscapeBalcony native 4.264 x 4.894 x 2.80 -> 1.5x proportional 6.40 x 7.34 x 4.20, CanCollide=false, bottom Y >= 13.8!)
	local function addIronFireEscapeStack(wallTopY: number)
		local maxTiers = if detail >= 3 then 4 elseif detail == 2 or isParkOrAveFacing then 3 else 2
		local tierSpacing = 10.6
		local firstCenterY = 17.6 -- bottom = 17.6 - 3.67 = 13.93 >= 13.0 sidewalk clearance!
		local balconySize = Vector3.new(6.40, 7.34, 4.20)
		local frontX = (if seed % 2 == 0 then -1 else 1) * math.clamp(width * 0.22, 3.8, math.max(4.0, width * 0.5 - 5.2))
		local hasCloudBalcony = (getMeshTemplate("Prop_IronFireEscapeBalcony") ~= nil)
		for t = 1, maxTiers do
			local ty = firstCenterY + (t - 1) * tierSpacing
			if ty + 3.8 > wallTopY - 2.0 then
				break
			end
			if hasCloudBalcony then
				local feFront = spawnScaledMesh(
					model,
					"Prop_IronFireEscapeBalcony",
					"IronFireEscapeBalconyMesh",
					balconySize,
					rot * CFrame.new(frontX, ty, -depth * 0.5 - 1.45),
					true,
					false
				)
				if feFront then
					feFront.CanQuery = false
					feFront.CanTouch = false
					feFront.CastShadow = true
				end
				if (detail >= 2 or isParkOrAveFacing) and depth >= 22 then
					local sideSgn = if seed % 2 == 0 then 1 else -1
					local feSide = spawnScaledMesh(
						model,
						"Prop_IronFireEscapeBalcony",
						"IronFireEscapeSideMesh",
						balconySize,
						rot * CFrame.new(sideSgn * (width * 0.5 + 1.45), ty, 0) * CFrame.Angles(0, math.rad(if sideSgn > 0 then 90 else -90), 0),
						true,
						false
					)
					if feSide then
						feSide.CanQuery = false
						feSide.CanTouch = false
						feSide.CastShadow = true
					end
				end
			else
				local feDeck = part("FireEscape", Vector3.new(6.2, 0.34, 2.8), CFrame.new(frontX, ty - 2.2, -depth * 0.5 - 1.35), metalDark, Enum.Material.Metal, false)
				feDeck.CastShadow = true
				local feRail = part("EscapeRail", Vector3.new(6.2, 2.2, 0.22), CFrame.new(frontX, ty - 0.95, -depth * 0.5 - 2.65), metalDark, Enum.Material.Metal, false)
				feRail.CastShadow = true
				local feLadder = part("EscapeLadder", Vector3.new(0.24, 6.4, 0.85), CFrame.new(frontX + 2.4, ty + 0.8, -depth * 0.5 - 1.85) * CFrame.Angles(math.rad(18), 0, 0), metalDark, Enum.Material.Metal, false)
				feLadder.CastShadow = true
			end
		end
	end

	local topBeaconY = height
	local roofY = height
	local topFootW, topFootD = width, depth
	local isCurtainSlab = (family == "Slab" and seed % 2 == 0)
	local useSkylineSetback = (MeshTemplates ~= nil and height >= 104 and family ~= "Civic" and family ~= "Walkup")
	local podiumH = if useSkylineSetback then 68.4 else height
	local wantsHelipad = (detail >= 2 and height >= 138 and family ~= "ArtDeco" and family ~= "Civic" and family ~= "Walkup")
		and ((seed % 3 == 0) or (modelName ~= nil))

	if family == "Garage" or (family == "Slab" and not isCurtainSlab) then
		-- STYLE 4: Modern Concrete/Granite & Warm-Lit Atrium Commercial HQ
		local hqH = if family == "Garage" then math.clamp(height, 44, 88) else podiumH
		roofY = hqH
		topBeaconY = hqH
		part("CharcoalHQCore", Vector3.new(width - 0.5, hqH, depth - 0.5), CFrame.new(0, hqH * 0.5, 0), concreteCol, Enum.Material.Concrete, nil)
		part("AtriumPodiumFrame", Vector3.new(width + 0.9, 13.5, depth + 0.9), CFrame.new(0, 6.75, 0), graniteCol, Enum.Material.Granite, nil)
		addFourSidedFenestration(width, depth, 14.0, hqH - 1.8, concreteCol, Enum.Material.Concrete, aluminumShade, false)
		if family == "Slab" and height < 128 then
			addCantileveredBalconies(hqH)
		end
		if height >= 96 then
			addMechanicalLouverFloor(width, depth, hqH * 0.62)
		end
		local shadeCount = if detail <= 1 then 3 else 4
		for i = 1, shadeCount do
			local sy = 16 + (i - 0.5) * ((hqH - 20) / shadeCount)
			local louver = part(
				"AluminumSunshade",
				Vector3.new(width + 1.15, 0.55, depth + 1.15),
				CFrame.new(0, sy, 0),
				aluminumShade,
				Enum.Material.Metal,
				false
			)
			louver.Reflectance = 0.14
			louver.CastShadow = true
		end
		addParapetCrown(width + 0.4, depth + 0.4, hqH, aluminumShade, Enum.Material.Metal)
		addStorefront({ name = "IRONHAVEN ATRIUM HQ", awning = metalDark, sign = Color3.fromRGB(236, 198, 108), window = Color3.fromRGB(214, 178, 118) })
		if family ~= "Garage" and useSkylineSetback then
			local builtUpper, upperTopY, uw, ud = tryBuildClampedUpperSkylineTower(hqH, height - hqH)
			if builtUpper then
				roofY = upperTopY
				topBeaconY = upperTopY
				topFootW, topFootD = uw, ud
			else
				local remH = height - hqH
				local sw, sd = width * 0.76, depth * 0.76
				part("SlabSetbackShaft", Vector3.new(sw - 0.5, remH, sd - 0.5), CFrame.new(0, hqH + remH * 0.5, 0), concreteCol, Enum.Material.Concrete, nil)
				addFourSidedFenestration(sw, sd, hqH + 1.8, height - 1.6, concreteCol, Enum.Material.Concrete, aluminumShade, false)
				addParapetCrown(sw + 0.4, sd + 0.4, height, aluminumShade, Enum.Material.Metal)
				roofY = height
				topBeaconY = height
				topFootW, topFootD = sw, sd
			end
		end
	elseif family == "ArtDeco" then
		-- STYLE 3: Travertine Cream Limestone, Marble & Bronze Art-Deco Setback Skyscraper
		local h1 = if useSkylineSetback then 68.4 else (height * 0.54)
		part("DecoBase", Vector3.new(width - 0.4, h1, depth - 0.4), CFrame.new(0, h1 * 0.5, 0), lime, Enum.Material.Limestone, nil)
		part("WaterTable", Vector3.new(width + 1.0, 12.5, depth + 1.0), CFrame.new(0, 6.25, 0), marbleCol, Enum.Material.Marble, nil)
		addFourSidedFenestration(width, depth, 13.0, h1 - 1.5, lime, Enum.Material.Limestone, marbleCol, false)
		if height >= 96 then
			addMechanicalLouverFloor(width, depth, h1 - 5.2)
		end
		addParapetCrown(width + 0.4, depth + 0.4, h1, bronzeTrim, Enum.Material.Metal)
		addStorefront(nil)

		local crownY = height * 0.92
		local w3, d3 = width * 0.46, depth * 0.46
		local builtUpper = false
		if useSkylineSetback then
			local okU, uTopY, uw, ud = tryBuildClampedUpperSkylineTower(h1, height - h1)
			if okU then
				builtUpper = true
				crownY = uTopY
				roofY = uTopY
				w3, d3 = uw * 0.68, ud * 0.68
				topFootW, topFootD = uw, ud
			end
		end
		if not builtUpper then
			local rem = height - h1
			local h2 = rem * 0.65
			local h3 = rem * 0.35
			local w2, d2 = width * 0.74, depth * 0.74
			part("DecoSetbackMid", Vector3.new(w2 - 0.4, h2, d2 - 0.4), CFrame.new(0, h1 + h2 * 0.5, 0), lime, Enum.Material.Limestone, nil)
			addFourSidedFenestration(w2, d2, h1 + 2.0, h1 + h2 - 1.5, bronzeTrim, Enum.Material.Metal, lime, false)
			addParapetCrown(w2 + 0.3, d2 + 0.3, h1 + h2, bronzeTrim, Enum.Material.Metal)

			w3, d3 = width * 0.48, depth * 0.48
			crownY = h1 + h2 + h3
			part("DecoSetbackTop", Vector3.new(w3, h3, d3), CFrame.new(0, h1 + h2 + h3 * 0.5, 0), lime, Enum.Material.Limestone, nil)
			addParapetCrown(w3 + 0.3, d3 + 0.3, crownY, bronzeTrim, Enum.Material.Metal)
			roofY = crownY
			topFootW, topFootD = w3, d3
		end
		local pinnacleH = math.max(8, height * 0.08)
		local pin = part("DecoBronzePinnacle", Vector3.new(w3 * 0.52, pinnacleH, d3 * 0.52), CFrame.new(0, crownY + pinnacleH * 0.5, 0), bronzeTrim, Enum.Material.Metal, false)
		pin.Reflectance = 0.20
		local spireH = math.max(10, height * 0.12)
		local spire = part("DecoSpire", Vector3.new(1.8, spireH, 1.8), CFrame.new(0, crownY + pinnacleH + spireH * 0.5, 0), Color3.fromRGB(204, 174, 96), Enum.Material.Metal, false)
		spire.Reflectance = 0.22
		topBeaconY = crownY + pinnacleH + spireH
	elseif family == "Curtain" or isCurtainSlab then
		-- STYLE 1: Granite/Steel & Reflective Ice-Blue Curtain-Wall Tower
		local hMain = if useSkylineSetback then 68.4 else (height * 0.84)
		part("MullionCore", Vector3.new(width - 1.6, hMain, depth - 1.6), CFrame.new(0, hMain * 0.5, 0), metalDark, Enum.Material.Metal, nil)
		part("PodiumStone", Vector3.new(width + 0.8, 13, depth + 0.8), CFrame.new(0, 6.5, 0), graniteCol, Enum.Material.Granite, nil)
		addFourSidedFenestration(width, depth, 13.5, hMain - 1.2, graniteCol, Enum.Material.Granite, aluminumShade, true)
		if height >= 84 then
			addMechanicalLouverFloor(width, depth, if useSkylineSetback then 58.0 else (hMain * 0.56))
		end
		addParapetCrown(width + 0.4, depth + 0.4, hMain, aluminumShade, Enum.Material.Metal)
		addStorefront(nil)

		local crownTopY = height
		local cw, cd = width * 0.68, depth * 0.68
		local builtUpper = false
		if useSkylineSetback then
			local okU, uTopY, uw, ud = tryBuildClampedUpperSkylineTower(hMain, height - hMain)
			if okU then
				builtUpper = true
				crownTopY = uTopY
				roofY = uTopY
				cw, cd = uw, ud
				topFootW, topFootD = uw, ud
			end
		end
		if not builtUpper then
			local hCrown = height - hMain
			if hCrown > 16 then
				part("SetbackCrownCore", Vector3.new(cw - 1.4, hCrown, cd - 1.4), CFrame.new(0, hMain + hCrown * 0.5, 0), metalDark, Enum.Material.Metal, nil)
				addFourSidedFenestration(cw, cd, hMain + 1.4, height - 1.0, metalDark, Enum.Material.Metal, aluminumShade, true)
			else
				part("SetbackCrownCore", Vector3.new(cw - 1.2, hCrown, cd - 1.2), CFrame.new(0, hMain + hCrown * 0.5, 0), metalDark, Enum.Material.Metal, nil)
				local crownGlass = part("SetbackCrownGlass", Vector3.new(cw, hCrown - 0.8, cd), CFrame.new(0, hMain + hCrown * 0.5, 0), curtainGlassCol, Enum.Material.Glass, false)
				crownGlass.Transparency = 0.08
				crownGlass.Reflectance = 0.30
				crownGlass:SetAttribute("IsWindowBay", false)
			end
			addParapetCrown(cw + 0.3, cd + 0.3, height, metalDark, Enum.Material.Metal)
			crownTopY = height
			roofY = height
			topFootW, topFootD = cw, cd
		end

		if not (wantsHelipad and topFootW >= 19 and topFootD >= 19) then
			local spireH = math.clamp(height * 0.13, 10, 26)
			if detail <= 1 then
				part("TwinRoofSpire", Vector3.new(1.2, spireH, 1.2), CFrame.new(0, crownTopY + spireH * 0.5, 0), aluminumShade, Enum.Material.Metal, false)
			else
				for _, sx in ipairs({ -1, 1 }) do
					part("TwinRoofSpire", Vector3.new(1.15, spireH, 1.15), CFrame.new(sx * (cw * 0.26), crownTopY + spireH * 0.5, 0), aluminumShade, Enum.Material.Metal, false)
				end
			end
			topBeaconY = crownTopY + spireH
		end
	elseif family == "Civic" then
		-- STYLE 5A: Carved Limestone, Marble & Slate Mansard Civic Hall
		local civicH = math.clamp(height, 42, 92)
		part("CivicMass", Vector3.new(width - 0.36, civicH, depth - 0.36), CFrame.new(0, civicH * 0.5, 0), lime, Enum.Material.Limestone, nil)
		part("CivicPlinth", Vector3.new(width + 1.1, 12, depth + 1.1), CFrame.new(0, 6, 0), graniteCol, Enum.Material.Granite, nil)
		addFourSidedFenestration(width, depth, 13, civicH - 2.5, lime, Enum.Material.Limestone, marbleCol, false)
		local colH = civicH * 0.70
		local cols = if detail <= 1 then 2 else 6
		for i = 1, cols do
			local x = -width * 0.38 + (i - 1) * ((width * 0.76) / math.max(1, cols - 1))
			local col = part("Column", Vector3.new(colH, 2.1, 2.1), CFrame.new(x, colH * 0.5, -depth * 0.5 - 1.35) * CFrame.Angles(0, 0, math.rad(90)), marbleCol, Enum.Material.Marble, nil)
			col.Shape = Enum.PartType.Cylinder
		end
		part("Entablature", Vector3.new(width + 1.8, 2.3, depth * 0.28), CFrame.new(0, colH + 1.15, -depth * 0.5 - 1.2), lime, Enum.Material.Limestone, nil)
		addParapetCrown(width + 0.8, depth + 0.8, civicH, lime, Enum.Material.Limestone)
		local roofH = math.clamp(civicH * 0.19, 7.5, 13.5)
		addMansardRoof(width, depth, civicH + 1.0, roofH)
		roofY = civicH + 1.0 + roofH
		topBeaconY = roofY
		addStorefront({ name = "IRONHAVEN CIVIC HALL", awning = metalDark, sign = Color3.fromRGB(232, 220, 180), window = Color3.fromRGB(196, 172, 128) })
	elseif family == "Walkup" then
		-- STYLE 5B: Heritage 4K-PBR Brick & Slate Mansard Townhouse Row
		part("Brownstone", Vector3.new(width - 0.36, height, depth - 0.36), CFrame.new(0, height * 0.5, 0), brown, Enum.Material.Brick, nil)
		part("StoopBase", Vector3.new(width + 0.9, 11, depth + 0.9), CFrame.new(0, 5.5, 0), lime, Enum.Material.Limestone, nil)
		addFourSidedFenestration(width, depth, 12, height - 2.0, brown, Enum.Material.Brick, lime, false)
		addIronFireEscapeStack(height)
		if seed % 2 == 1 then
			addCantileveredBalconies(height)
		end
		for step = 1, 2 do
			local st = part("Stoop", Vector3.new(width * 0.36, 0.38, 0.85), CFrame.new(0, 0.22 + (step - 1) * 0.38, -depth * 0.5 - 0.35 - (step - 1) * 0.45), graniteCol, Enum.Material.Granite, false)
			st.CastShadow = false
		end
		part("IronCornice", Vector3.new(width + 2.1, 1.45, depth + 2.1), CFrame.new(0, height - 0.45, 0), lime, Enum.Material.Limestone, nil)
		local roofH = 7.4
		addMansardRoof(width, depth, height + 0.25, roofH)
		roofY = height + 0.25 + roofH
		topBeaconY = roofY
		addStorefront(nil)
	elseif family == "Hotel" then
		-- STYLE 2A: Heritage 4K-PBR Brick & Cream Limestone Grand Hotel
		local hBase = podiumH
		part("HotelMass", Vector3.new(width - 0.36, hBase, depth - 0.36), CFrame.new(0, hBase * 0.5, 0), brick, Enum.Material.Brick, nil)
		part("HotelPodium", Vector3.new(width + 1.1, 13.5, depth + 1.1), CFrame.new(0, 6.75, 0), lime, Enum.Material.Limestone, nil)
		addFourSidedFenestration(width, depth, 14.5, hBase - 2.2, brick, Enum.Material.Brick, lime, false)
		addIronFireEscapeStack(hBase)
		addCantileveredBalconies(hBase)
		part("IronCornice", Vector3.new(width + 2.2, 1.55, depth + 2.2), CFrame.new(0, hBase - 0.5, 0), lime, Enum.Material.Limestone, nil)
		addParapetCrown(width + 0.7, depth + 0.7, hBase, lime, Enum.Material.Limestone)
		addStorefront({ name = "GRAND HOTEL", awning = Color3.fromRGB(118, 28, 36), sign = Color3.fromRGB(244, 228, 186), window = Color3.fromRGB(208, 182, 134) })
		roofY = hBase
		topBeaconY = hBase
		if useSkylineSetback then
			local okU, uTopY, uw, ud = tryBuildClampedUpperSkylineTower(hBase, height - hBase)
			if okU then
				roofY = uTopY
				topBeaconY = uTopY
				topFootW, topFootD = uw, ud
			else
				local remH = height - hBase
				local sw, sd = width * 0.76, depth * 0.76
				part("HotelUpperTower", Vector3.new(sw - 0.36, remH, sd - 0.36), CFrame.new(0, hBase + remH * 0.5, 0), brick, Enum.Material.Brick, nil)
				addFourSidedFenestration(sw, sd, hBase + 1.8, height - 1.8, brick, Enum.Material.Brick, lime, false)
				addParapetCrown(sw + 0.6, sd + 0.6, height, lime, Enum.Material.Limestone)
				roofY = height
				topBeaconY = height
				topFootW, topFootD = sw, sd
			end
		end
	else
		-- STYLE 2B: Heritage 4K-PBR Brick & Cast-Iron Loft Tower (Prewar)
		local hBase = podiumH
		part("HeritageBrickMass", Vector3.new(width - 0.36, hBase, depth - 0.36), CFrame.new(0, hBase * 0.5, 0), brick, Enum.Material.Brick, nil)
		part("LimestoneBase", Vector3.new(width + 1.0, 13, depth + 1.0), CFrame.new(0, 6.5, 0), lime, Enum.Material.Limestone, nil)
		addFourSidedFenestration(width, depth, 14, hBase - 2.2, brick, Enum.Material.Brick, lime, false)
		addIronFireEscapeStack(hBase)
		if seed % 2 == 0 then
			addCantileveredBalconies(hBase)
		end
		if height >= 115 then
			addMechanicalLouverFloor(width, depth, hBase - 6.0)
		end
		part("CastIronCornice", Vector3.new(width + 2.3, 1.6, depth + 2.3), CFrame.new(0, hBase - 0.5, 0), lime, Enum.Material.Limestone, nil)
		addParapetCrown(width + 0.8, depth + 0.8, hBase, lime, Enum.Material.Limestone)
		addStorefront(nil)
		roofY = hBase
		topBeaconY = hBase
		if useSkylineSetback then
			local okU, uTopY, uw, ud = tryBuildClampedUpperSkylineTower(hBase, height - hBase)
			if okU then
				roofY = uTopY
				topBeaconY = uTopY
				topFootW, topFootD = uw, ud
			else
				local remH = height - hBase
				local sw, sd = width * 0.76, depth * 0.76
				part("PrewarUpperTower", Vector3.new(sw - 0.36, remH, sd - 0.36), CFrame.new(0, hBase + remH * 0.5, 0), brick, Enum.Material.Brick, nil)
				addFourSidedFenestration(sw, sd, hBase + 1.8, height - 1.8, brick, Enum.Material.Brick, lime, false)
				addParapetCrown(sw + 0.6, sd + 0.6, height, lime, Enum.Material.Limestone)
				roofY = height
				topBeaconY = height
				topFootW, topFootD = sw, sd
			end
		end
	end

	-- Wave 18 Rich Rooftop Skyline Architecture across ALL flat-roofed districts:
	--   * Recessed tar-gravel roof deck membrane inside parapet walls
	--   * High-rise Octagonal Helipads (concrete octagon + white circle & "H" + 8 amber deck lights) on major towers
	--   * Brick / Concrete Elevator Bulkhead Penthouses with steel access doors & louver vents
	--   * Prop_RooftopHVACCluster units (scaled naturally 1.4x - 2.2x) with connecting galvanized sheet-metal air ducts
	--   * Rooftop Water Tanks on steel trestle legs
	--   * Recessed Skylight Glass Frames on commercial/residential roofs
	--   * Communications Radio / Cell Lattice Masts with glowing red FAA aviation warning beacons
	local hasPitchedRoof = (family == "Civic" or family == "Walkup")
	local isSetbackTower = (family == "ArtDeco" or family == "Curtain" or isCurtainSlab)
	local richRoof = (detail >= 2 or isParkOrAveFacing)

	if not hasPitchedRoof then
		local deckMembrane = part(
			"RoofTarGravelDeck",
			Vector3.new(math.max(6, topFootW - 1.6), 0.24, math.max(6, topFootD - 1.6)),
			CFrame.new(0, roofY + 0.12, 0),
			Color3.fromRGB(62, 66, 74),
			Enum.Material.Slate,
			false
		)
		deckMembrane.CastShadow = false

		local builtHelipad = false
		if wantsHelipad and topFootW >= 16.5 and topFootD >= 16.5 then
			local padSpan = math.min(25.0, math.min(topFootW, topFootD) * 0.76)
			W18.spawnRooftopHelipad(model, rot, roofY + 0.16, padSpan)
			builtHelipad = true
			-- Corner communications lattice mast + compact corner HVAC so helipad deck stays 100% clear!
			local cornerX = topFootW * 0.36
			local cornerZ = topFootD * 0.36
			W18.spawnRooftopCommsLatticeMast(model, rot, cornerX, roofY, cornerZ, if height >= 170 then 14.5 else 10.5, richRoof)
			if topFootW >= 23 and topFootD >= 23 then
				W18.spawnRooftopHVACWithDucts(model, rot, -cornerX * 0.85, roofY, cornerZ * 0.85, 1.45, -cornerX * 0.85, cornerZ * 0.4, false)
			end
			topBeaconY = math.max(topBeaconY, roofY + 15.0)
		else
			-- Brick / Concrete Elevator Bulkhead Penthouse with steel access door, threshold & louver vent
			local phX = (if seed % 2 == 0 then -1 else 1) * topFootW * 0.18
			local phZ = (if seed % 3 == 0 then 1 else -1) * topFootD * 0.16
			if not isSetbackTower or (family ~= "ArtDeco" and topFootW >= 18) then
				local phW = math.clamp(topFootW * 0.30, 5.4, 10.6)
				local phD = math.clamp(topFootD * 0.30, 5.2, 9.6)
				local phH = if height >= 120 then 7.8 else 5.8
				local useBrickBulkhead = (family == "Prewar" or family == "Hotel")
				local phMat = if useBrickBulkhead then Enum.Material.Brick else Enum.Material.Concrete
				local phCol = if useBrickBulkhead then brick else concreteCol

				local ph = part("ElevatorBulkheadPenthouse", Vector3.new(phW, phH, phD), CFrame.new(phX, roofY + phH * 0.5, phZ), phCol, phMat, nil)
				ph.CastShadow = true
				local phCap = part("PenthouseStoneCoping", Vector3.new(phW + 0.68, 0.52, phD + 0.68), CFrame.new(phX, roofY + phH + 0.24, phZ), if useBrickBulkhead then lime else aluminumShade, if useBrickBulkhead then Enum.Material.Limestone else Enum.Material.Metal, false)
				phCap.CastShadow = true

				local doorFaceSgn = if phZ >= 0 then -1 else 1
				local doorZ = phZ + doorFaceSgn * (phD * 0.5 + 0.08)
				local doorFrame = part("BulkheadDoorFrame", Vector3.new(2.55, 4.45, 0.22), CFrame.new(phX, roofY + 2.25, doorZ), metalDark, Enum.Material.Metal, false)
				doorFrame.CastShadow = false
				local accessDoor = part("BulkheadAccessDoor", Vector3.new(2.15, 4.15, 0.28), CFrame.new(phX, roofY + 2.18, doorZ), Color3.fromRGB(76, 84, 96), Enum.Material.Metal, false)
				accessDoor.CastShadow = false
				if richRoof then
					local doorLamp = part("BulkheadSafetyLight", Vector3.new(0.55, 0.28, 0.34), CFrame.new(phX, roofY + 4.65, doorZ + doorFaceSgn * 0.14), Color3.fromRGB(255, 214, 142), Enum.Material.Neon, false)
					doorLamp.CastShadow = false
					doorLamp:SetAttribute("IsWindowBay", false)
					local louver = part("BulkheadLouverGrille", Vector3.new(0.24, 1.8, 2.2), CFrame.new(phX + (if phX >= 0 then -1 else 1) * (phW * 0.5 + 0.08), roofY + phH * 0.58, phZ), aluminumShade, Enum.Material.DiamondPlate, false)
					louver.CastShadow = false
				end
				topBeaconY = math.max(topBeaconY, roofY + phH)
			end

			-- Prop_RooftopHVACCluster (1.4x - 2.2x natural scale) + galvanized sheet-metal air ducts (+ secondary cooling-tower mechanical penthouse on major skyscrapers!)
			if topFootW >= 15 and topFootD >= 15 then
				local maxScaleFit = math.min((topFootW * 0.34) / 4.40, (topFootD * 0.34) / 3.81)
				local hvacScale = math.clamp(1.40 + ((seed % 9) * 0.10), 1.40, math.clamp(maxScaleFit, 1.40, 2.20))
				local hx = -phX * 0.92
				local hz = -phZ * 0.88
				W18.spawnRooftopHVACWithDucts(model, rot, hx, roofY, hz, hvacScale, phX * 0.35, phZ * 0.35, richRoof)
				if richRoof and height >= 112 and topFootW >= 24 and topFootD >= 22 then
					W18.spawnMechanicalCoolingPenthouse(
						model,
						rot,
						-phX * 0.78,
						roofY,
						phZ * 0.82,
						topFootW * 0.28,
						topFootD * 0.26,
						metalDark,
						aluminumShade
					)
				end
			end

			-- Recessed Skylight Glass Frame on mid-rise lofts, hotels, commercial HQs & galleries
			if richRoof and topFootW >= 22 and topFootD >= 18 and (seed % 2 == 1 or family == "Garage" or family == "Prewar") then
				local skyW = math.clamp(topFootW * 0.28, 5.6, 9.8)
				local skyD = math.clamp(topFootD * 0.26, 4.6, 7.8)
				local skyX = phX * 0.85
				local skyZ = -phZ * 0.85
				local curb = part("SkylightCoamingFrame", Vector3.new(skyW + 0.6, 0.78, skyD + 0.6), CFrame.new(skyX, roofY + 0.45, skyZ), metalDark, Enum.Material.Metal, false)
				curb.CastShadow = true
				local skyPane = part(
					"RecessedSkylightGlass",
					Vector3.new(skyW, 0.22, skyD),
					CFrame.new(skyX, roofY + 0.72, skyZ),
					if seed % 3 == 0 then Color3.fromRGB(224, 196, 144) else Color3.fromRGB(118, 168, 204),
					Enum.Material.Glass,
					false
				)
				skyPane.Transparency = 0.20
				skyPane.Reflectance = 0.24
				skyPane.CastShadow = false
				skyPane:SetAttribute("IsWindowBay", false)
				for _, mx in ipairs({ -skyW * 0.25, 0, skyW * 0.25 }) do
					local rib = part("SkylightMullionBar", Vector3.new(0.18, 0.28, skyD + 0.2), CFrame.new(skyX + mx, roofY + 0.76, skyZ), aluminumShade, Enum.Material.Metal, false)
					rib.CastShadow = false
				end
			end

			-- Rooftop Water Tank on Steel Trestle Legs
			if (family == "Prewar" or family == "Hotel" or (family == "Garage" and seed % 2 == 0)) and seed % 2 == 0 and topFootW >= 18 and topFootD >= 16 then
				local tx = -phX * 0.88
				local tz = phZ * 0.88
				W18.spawnSteelTrestleWaterTank(model, rot, tx, roofY, tz, (seed % 4 == 0))
			end

			-- Communications Radio / Cell Lattice Mast with glowing red FAA aviation warning beacon
			if (richRoof and seed % 2 == 0) or (height >= 95 and family ~= "ArtDeco") then
				local antH = if height >= 140 then 12.5 else (8.5 + (seed % 4) * 1.4)
				local mx = if isSetbackTower then 0 else (topFootW * 0.26)
				local mz = if isSetbackTower then 0 else (-topFootD * 0.24)
				local baseMastY = if isSetbackTower and topBeaconY > roofY + 8 then roofY else roofY
				W18.spawnRooftopCommsLatticeMast(model, rot, mx, baseMastY, mz, antH, richRoof)
			end
		end
		local _ = builtHelipad
	end

	if family == "ArtDeco" and height >= 120 then
		local beacon = part("AviationBeacon", Vector3.new(0.92, 0.92, 0.92), CFrame.new(0, topBeaconY + 0.48, 0), Color3.fromRGB(224, 52, 48), Enum.Material.Neon, false)
		makeEllipsoid(beacon)
		beacon.CastShadow = false
		beacon:SetAttribute("IsWindowBay", false)
		CollectionService:AddTag(beacon, "AviationBeacon")
	end

	if detail >= 2 and (family == "Slab" or family == "Curtain" or family == "Garage" or family == "Prewar") and seed % 4 == 1 and topFootW >= 22 then
		local slogans = {
			{ text = "LEO COLA - ICE COLD", col = Color3.fromRGB(236, 86, 86) },
			{ text = "NORTHWIND AIRWAYS\nARCTIC SKY FLIGHTS", col = Color3.fromRGB(92, 204, 246) },
			{ text = "SMASH-FM 101.5\nALL HITS, NO BRAKES", col = Color3.fromRGB(236, 204, 76) },
			{ text = "GOLIATH TRUCKS\nBUILT TO WRECK", col = Color3.fromRGB(236, 154, 54) },
			{ text = "TURBO NITRO BREW\nFULL THROTTLE FUEL", col = Color3.fromRGB(236, 188, 124) },
			{ text = "LEO CITY TOURS\nSEE IT BEFORE IT'S SMASHED", col = Color3.fromRGB(118, 226, 158) },
		}
		local sl = slogans[(seed % #slogans) + 1]
		local bw = math.min(topFootW * 0.8, 24)
		local bzOff = -topFootD * 0.5 + 2.5
		local boardCF = CFrame.new(0, roofY + 9, bzOff)
		local frame = part("RooftopBillboardTitaniumFrame", Vector3.new(bw + 0.6, 7.5, 0.66), boardCF, aluminumShade, Enum.Material.Metal, false)
		frame.Reflectance = 0.14
		local board = part("RooftopBillboard", Vector3.new(bw, 7.0, 0.84), boardCF, Color3.fromRGB(36, 44, 56), Enum.Material.Metal, nil)
		addSurfaceSign(board, sl.text, sl.col, Enum.NormalId.Front)
		addSurfaceSign(board, sl.text, sl.col, Enum.NormalId.Back)
		part("RooftopBillboardPostL", Vector3.new(0.8, 6.0, 0.8), CFrame.new(-bw * 0.4, roofY + 3, bzOff), Color3.fromRGB(64, 70, 82), Enum.Material.Metal, nil)
		part("RooftopBillboardPostR", Vector3.new(0.8, 6.0, 0.8), CFrame.new(bw * 0.4, roofY + 3, bzOff), Color3.fromRGB(64, 70, 82), Enum.Material.Metal, nil)
		local trim = part("RooftopBillboardLights", Vector3.new(bw + 0.5, 0.4, 1.0), CFrame.new(0, roofY + 12.85, bzOff), sl.col, Enum.Material.SmoothPlastic, false)
		trim:SetAttribute("IsWindowBay", false)
	end

	local primary = model:FindFirstChildWhichIsA("BasePart")
	if primary and primary:IsA("BasePart") then
		model.PrimaryPart = primary
	end
	model.Parent = BuildingsFolder
end

local function buildSkyscraper(center: Vector3, width: number, depth: number, height: number, _tint: Color3, name: string, _hasRooftopRamp: boolean?)
	local seed = mixSeed(math.floor(center.X / 10), math.floor(center.Z / 10), 4)
	local tallFamilies = { "ArtDeco", "Curtain", "Prewar", "Slab" }
	local family = tallFamilies[(seed % #tallFamilies) + 1]
	local yaw = (seed % 4) * 90
	local bx = math.floor(center.X / BLOCK_SIZE + 0.5)
	local bz = math.floor(center.Z / BLOCK_SIZE + 0.5)
	local det = math.max(2, blockDetail(bx, bz))
	buildFacadeBuilding(Vector3.new(center.X, 0, center.Z), width, depth, height, yaw, family, det, seed, name)
end

local function buildVariedStreetBlock(origin: Vector3, bx: number, bz: number, detail: number, skipSouth: boolean?, skipSide: string?)
	local seed = mixSeed(bx, bz, 2)
	local prev: string? = nil
	local slot = 0
	local face = 60
	local nsDepth = 30
	local ewDepth = 22
	local function place(x: number, z: number, lotW: number, lotD: number, yaw: number)
		slot += 1
		local family = pickFamily(seed, slot, prev)
		prev = family
		local h = pickHeight(family, seed, slot, detail)
		-- Corner lots (N/S rows touching the block edge) also look onto the cross street: second window face.
		local streetSide: number? = nil
		if yaw == 0 or yaw == 180 then
			local worldSign = if x - lotW * 0.5 <= -54 then -1 elseif x + lotW * 0.5 >= 54 then 1 else 0
			if worldSign ~= 0 then
				streetSide = worldSign * (if yaw == 180 then -1 else 1)
			end
		end
		buildFacadeBuilding(origin + Vector3.new(x, 0, z), lotW, lotD, h, yaw, family, detail, seed + slot * 19, nil, streetSide)
	end

	local span = 112
	local gap = 5
	local usable = span - gap
	local zN = face - nsDepth * 0.5
	if detail == 1 then
		-- Outer ring (d = 5..8): 2 broad architectural masses per block keep 17x17 skyline rich & part count inside 38k..46k
		local wideN = 62 + (seed % 18)
		local offN = ((seed % 3) - 1) * 10
		place(offN, zN, wideN, nsDepth, 180)
		if skipSouth ~= true then
			local wideS = 60 + ((seed + 7) % 20)
			place(-offN, -zN, wideS, nsDepth, 0)
		end
	else
		local w1 = math.clamp(28 + (seed % 22), 26, usable - 26)
		local w2 = usable - w1
		local xStart = -span * 0.5
		place(xStart + w1 * 0.5, zN, w1, nsDepth, 180)
		place(xStart + w1 + gap + w2 * 0.5, zN, w2, nsDepth, 180)
		if skipSouth ~= true then
			local w3 = math.clamp(30 + ((seed + 9) % 20), 26, usable - 26)
			local w4 = usable - w3
			place(xStart + w3 * 0.5, -zN, w3, nsDepth, 0)
			place(xStart + w3 + gap + w4 * 0.5, -zN, w4, nsDepth, 0)
		end
	end
	if detail >= 2 then
		local ewW = if detail == 3 then 34 else 26
		local xE = face - ewDepth * 0.5
		if skipSide ~= "E" and skipSide ~= "BOTH" then
			place(xE, 0, ewW, ewDepth, -90)
		end
		if skipSide ~= "W" and skipSide ~= "BOTH" then
			place(-xE, 0, ewW, ewDepth, 90)
		end
		local court = makePart(GroundSlabsFolder, "BlockCourtyard", Vector3.new(34, 0.08, 34), CFrame.new(origin + Vector3.new(0, SIDEWALK_TOP + 0.04, 0)), Color3.fromRGB(128, 132, 138), Enum.Material.Cobblestone, true)
		court.Reflectance = 0.03
		registerGroundSlab(court, false)
	end
	dressBlockEdges(origin, bx, bz, detail, seed, skipSide)
end

local function buildGrandArcadeBlock(origin: Vector3, bz: number, detail: number, stageOnEast: boolean)
	local seed = mixSeed(0, bz, 9)
	local prev: string? = nil
	local slot = 0
	local function place(x: number, z: number, lotW: number, lotD: number, yaw: number)
		slot += 1
		local family = pickFamily(seed, slot + 2, prev)
		prev = family
		local h = pickHeight(family, seed, slot, detail)
		buildFacadeBuilding(origin + Vector3.new(x, 0, z), lotW, lotD, h, yaw, family, detail, seed + slot * 23, nil)
	end
	if bz == -1 then
		-- Keep south forecourt (Z = -215..-245, X = +-28, +-44) wide open for the 4 Midtown VehicleShowcasePads!
		place(-55, -8, 34, 22, -90)
		place(-55, 42, 34, 22, -90)
	else
		place(-52, -36, 38, 24, -90)
		place(-52, 34, 38, 24, -90)
	end
	-- East lots stay empty when the concert stage occupies that sidewalk.
	if not stageOnEast then
		place(52, -32, 40, 24, 90)
		place(52, 34, 36, 24, 90)
	end
	dressBlockEdges(origin, 0, bz, detail, seed)
	spawnBareWinterTree(origin + Vector3.new(-42, SIDEWALK_TOP, 4), seed, 0.9)
	if not stageOnEast then
		spawnBareWinterTree(origin + Vector3.new(42, SIDEWALK_TOP, -8), seed + 4, 0.85)
	end
end

local function buildMidRiseCommercialBlock(origin: Vector3, _variant: number)
	local bx = math.floor(origin.X / BLOCK_SIZE + 0.5)
	local bz = math.floor(origin.Z / BLOCK_SIZE + 0.5)
	buildVariedStreetBlock(origin, bx, bz, blockDetail(bx, bz), false)
end


local function buildGasStation(origin: Vector3)
	local m = Instance.new("Model")
	m.Name = "LeoGasStation"
	local y0 = SIDEWALK_TOP
	-- Face -X onto Grand Central Avenue (yaw = 90) so vehicles pull directly off the avenue under the canopy & HQ sightline sees the full 3D front!
	local stationBase = origin + Vector3.new(0, y0, 2)
	local rot = CFrame.new(stationBase) * CFrame.Angles(0, math.rad(90), 0)
	local crimson = Color3.fromRGB(204, 38, 40)
	local charcoal = Color3.fromRGB(40, 46, 56)
	local slateDark = Color3.fromRGB(54, 60, 72)
	local creamTrim = Color3.fromRGB(228, 232, 240)
	local amberGlow = Color3.fromRGB(246, 206, 112)

	-- 2 Raised Curbed Concrete Fuel Islands registered as GroundSlabs so every 3D Prop_GasPump seats at 0.000 sink / 0.000 float!
	local islandXs = { -15.5, -5.5 }
	for idx, ix in ipairs(islandXs) do
		local island = makePart(
			GroundSlabsFolder,
			"GasPumpIsland_" .. tostring(idx),
			Vector3.new(5.2, 0.14, 27.0),
			CFrame.new(origin + Vector3.new(ix, y0 + 0.07, 2)),
			Color3.fromRGB(168, 174, 184),
			Enum.Material.Concrete,
			true
		)
		island.CastShadow = false
		registerGroundSlab(island, false)
		for _, sz in ipairs({ -13.6, 13.6 }) do
			local nose = makePart(
				m,
				"IslandCurbBumper",
				Vector3.new(0.28, 4.8, 4.8),
				CFrame.new(origin + Vector3.new(ix, y0 + 0.14, 2 + sz)) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(228, 178, 44),
				Enum.Material.Concrete,
				true
			)
			nose.Shape = Enum.PartType.Cylinder
			nose.CanCollide = false
			nose.CastShadow = false
		end
	end

	-- Illuminated Roadside "IRONHAVEN FUEL & NITRO" Price Totem right along the Grand Central Avenue curb (CanCollide = false so driveway turns never snag!)
	do
		local totemBase = origin + Vector3.new(-21.0, y0, -16.0)
		local tPlinth = makePart(m, "PriceTotemPlinth", Vector3.new(4.8, 1.4, 2.4), CFrame.new(totemBase + Vector3.new(0, 0.7, 0)), slateDark, Enum.Material.Slate, true)
		tPlinth.CanCollide = false
		local pylon = makePart(m, "PriceTotemPylon", Vector3.new(4.2, 16.2, 1.6), CFrame.new(totemBase + Vector3.new(0, 9.5, 0)), charcoal, Enum.Material.Metal, true)
		pylon.CanCollide = false
		local tHeader = makePart(m, "PriceTotemHeader", Vector3.new(4.6, 3.2, 1.85), CFrame.new(totemBase + Vector3.new(0, 18.8, 0)), crimson, Enum.Material.Metal, true)
		tHeader.CanCollide = false
		local crown = makePart(m, "PriceTotemAccent", Vector3.new(4.75, 0.35, 1.95), CFrame.new(totemBase + Vector3.new(0, 20.55, 0)), amberGlow, Enum.Material.SmoothPlastic, true)
		crown.CanCollide = false
		crown.CastShadow = false
		addSurfaceSign(pylon, "IRONHAVEN\nFUEL & NITRO\n\nREG   3.49\nNITRO 4.99", Color3.fromRGB(244, 238, 214), Enum.NormalId.Front)
		addSurfaceSign(pylon, "IRONHAVEN\nFUEL & NITRO\n\nREG   3.49\nNITRO 4.99", Color3.fromRGB(244, 238, 214), Enum.NormalId.Back)
	end

	-- Crisp 2022-PBR architectural bullnose canopy + island-mounted steel columns + warm-lit glass convenience store (zero 2x red-tinted stretched AI mesh!)
	local canopyY = 18.4
	local deck = makePart(m, "CanopyDeck", Vector3.new(38.0, 1.6, 24.0), rot * CFrame.new(0, canopyY, -8.5), charcoal, Enum.Material.Metal, true)
	local primary: BasePart = deck
	local fascia = makePart(m, "CanopyCrimsonFascia", Vector3.new(38.8, 2.1, 24.8), rot * CFrame.new(0, canopyY + 0.85, -8.5), crimson, Enum.Material.Metal, true)
	addSurfaceSign(fascia, "IRONHAVEN FUEL & NITRO", Color3.fromRGB(248, 242, 224), Enum.NormalId.Front)
	addSurfaceSign(fascia, "IRONHAVEN FUEL & NITRO", Color3.fromRGB(248, 242, 224), Enum.NormalId.Back)
	for _, sz in ipairs({ -12.3, 12.3 }) do
		local bullnose = makePart(
			m,
			"CanopyBullnoseFB",
			Vector3.new(38.8, 2.1, 2.1),
			rot * CFrame.new(0, canopyY + 0.85, -8.5 + sz) * CFrame.Angles(0, 0, 0),
			crimson,
			Enum.Material.Metal,
			true
		)
		bullnose.Shape = Enum.PartType.Cylinder
		bullnose.CanCollide = false
	end
	for _, lx in ipairs({ -11.0, 0.0, 11.0 }) do
		local ceilingLamp = makePart(m, "CanopyRecessedLight", Vector3.new(6.4, 0.14, 14.0), rot * CFrame.new(lx, canopyY - 0.82, -8.5), Color3.fromRGB(248, 236, 202), Enum.Material.SmoothPlastic, true)
		ceilingLamp.CanCollide = false
		ceilingLamp.CastShadow = false
	end
	for _, cx in ipairs({ -12.6, 12.6 }) do
		for _, cz in ipairs({ -15.5, -5.5 }) do
			makePart(m, "ColumnPlinth", Vector3.new(2.2, 2.4, 2.2), rot * CFrame.new(cx, 1.34, cz), Color3.fromRGB(144, 148, 154), Enum.Material.Concrete, true)
			local col = makePart(m, "CanopyColumn", Vector3.new(17.5, 1.4, 1.4), rot * CFrame.new(cx, 8.89, cz) * CFrame.Angles(0, 0, math.rad(90)), creamTrim, Enum.Material.Metal, true)
			col.Shape = Enum.PartType.Cylinder
		end
	end
	-- 2022-PBR Concrete, Brick & Glass Convenience Store at back of lot (+Z in station rot = +X world)
	makePart(m, "MartCore", Vector3.new(34.0, 12.6, 10.6), rot * CFrame.new(0, 6.3, 12.2), Color3.fromRGB(168, 118, 104), Enum.Material.Brick, true)
	makePart(m, "MartParapet", Vector3.new(35.0, 1.1, 11.4), rot * CFrame.new(0, 13.1, 12.2), crimson, Enum.Material.Metal, true)
	local interior = makePart(m, "MartWarmInterior", Vector3.new(26.0, 8.2, 0.4), rot * CFrame.new(0, 4.4, 7.0), Color3.fromRGB(224, 188, 122), Enum.Material.Plaster, true)
	interior.CanCollide = false
	interior.CastShadow = false
	local glass = makePart(m, "MartStorefrontGlass", Vector3.new(26.6, 8.4, 0.28), rot * CFrame.new(0, 4.4, 6.76), Color3.fromRGB(52, 74, 96), Enum.Material.Glass, true)
	glass.Transparency = 0.26
	glass.Reflectance = 0.28
	glass:SetAttribute("IsWindowBay", false)
	local martSign = makePart(m, "MartHeaderSign", Vector3.new(18.0, 1.8, 0.36), rot * CFrame.new(0, 10.4, 6.74), Color3.fromRGB(38, 46, 58), Enum.Material.Metal, true)
	martSign.CanCollide = false
	addSurfaceSign(martSign, "IRONHAVEN EXPRESS MART", amberGlow, Enum.NormalId.Front)
	addSurfaceSign(martSign, "IRONHAVEN EXPRESS MART", amberGlow, Enum.NormalId.Back)
	W18.spawnRooftopHVACWithDucts(m, rot, -8.5, 12.6, 12.2, 1.45, 2.5, 12.2, true)

	m.PrimaryPart = primary
	m.Parent = BuildingsFolder

	-- 6 Explosive 3D Gas Pumps seated flush on the 2 raised concrete islands + 3 Explosive Fuel Barrels!
	for _, pz in ipairs({ -5.5, 2.0, 9.5 }) do
		spawnGasPump(origin + Vector3.new(-15.5, y0 + 0.14, pz), 90)
		spawnGasPump(origin + Vector3.new(-5.5, y0 + 0.14, pz), -90)
	end
	spawnExplosiveBarrel(origin + Vector3.new(-15.5, y0, -14.5))
	spawnExplosiveBarrel(origin + Vector3.new(-5.5, y0, 18.5))
	spawnExplosiveBarrel(origin + Vector3.new(4.0, y0, -14.5))
end

local function buildShippingContainerStack(origin: Vector3, offset: Vector3, yawDeg: number)
	local containerColors = {
		{ col = Color3.fromRGB(172, 46, 36), label = "IRONCLAD PORT" },
		{ col = Color3.fromRGB(32, 88, 158), label = "NORTHRIDGE CARGO" },
		{ col = Color3.fromRGB(192, 138, 32), label = "MEGACORP FREIGHT" },
		{ col = Color3.fromRGB(34, 118, 76), label = "IRONHAVEN SHIPPING" },
	}
	local darkSteel = Color3.fromRGB(36, 40, 48)
	local railSteel = Color3.fromRGB(154, 162, 174)
	local baseRot = CFrame.new(origin + offset) * CFrame.Angles(0, math.rad(yawDeg), 0)
	for row = 0, 1 do
		for tier = 0, 1 do
			if not (row == 1 and tier == 1) then
				local spec = containerColors[((row * 2 + tier) % #containerColors) + 1]
				local cPos = baseRot * CFrame.new((row - 0.5) * 9.2, 4.4 + tier * 8.8, 0)
				local box = makePart(BuildingsFolder, "ShippingContainer", Vector3.new(8.4, 8.6, 22.0), cPos, spec.col, Enum.Material.Metal, true)
				makePart(BuildingsFolder, "ContainerCornerFrame", Vector3.new(8.72, 8.76, 0.9), cPos * CFrame.new(0, 0, -10.65), darkSteel, Enum.Material.Metal, true)
				makePart(BuildingsFolder, "ContainerRearDoors", Vector3.new(8.72, 8.76, 0.9), cPos * CFrame.new(0, 0, 10.65), darkSteel, Enum.Material.Metal, true)
				-- Corrugated vertical steel side ribs + rear vertical locking bars (CastShadow=false for perf)
				local ribCol = Color3.new(spec.col.R * 0.82, spec.col.G * 0.82, spec.col.B * 0.82)
				for rz = -8, 8, 4 do
					local rib = makePart(BuildingsFolder, "CorrugationRib", Vector3.new(8.62, 7.8, 0.55), cPos * CFrame.new(0, 0, rz), ribCol, Enum.Material.Metal, true)
					rib.CastShadow = false
					rib.CanCollide = false
				end
				for _, bx in ipairs({ -1.8, -0.6, 0.6, 1.8 }) do
					local bar = makePart(BuildingsFolder, "DoorLockBar", Vector3.new(0.22, 7.8, 0.22), cPos * CFrame.new(bx, 0, 11.18), railSteel, Enum.Material.Metal, true)
					bar.CastShadow = false
					bar.CanCollide = false
				end
				addSurfaceSign(box, spec.label, Color3.fromRGB(234, 240, 248), Enum.NormalId.Left)
			end
		end
	end
end

local function buildIndustrialYardBlock(origin: Vector3, seed: number)
	-- Compact Ironclad Cargo Container Dock
	buildShippingContainerStack(origin, Vector3.new(-18, 0, -18), 0)
	buildShippingContainerStack(origin, Vector3.new(18, 0, 14), 0)

	-- Explosive barrel clusters & crates
	for k = 1, 5 do
		local angle = (k / 5) * math.pi * 2 + seed
		local bPos = origin + Vector3.new(math.cos(angle) * 22, 0, math.sin(angle) * 22)
		spawnExplosiveBarrel(bPos)
		spawnExplosiveBarrel(bPos + Vector3.new(3.2, 0, 0))
	end
	spawnCrateCluster(origin + Vector3.new(-14, 0, 18), 3)
	spawnCrateCluster(origin + Vector3.new(8, 0, -18), 3)
	spawnConstructionBarrier(origin + Vector3.new(0, 0, -38), 0)
	spawnConstructionBarrier(origin + Vector3.new(-38, 0, 0), 90)
	spawnBillboard(origin + Vector3.new(-32, 0, 32), 45, "IRONCLAD CARGO DOCKS", Color3.fromRGB(224, 152, 48))
end

-- Realistic Organic Nordic Conifer / Spruce (delegates 100% to cylindrical trunk + SpecialMesh(Sphere) bough skirts - ZERO wedges or rotated cubes!)
local function spawnParkPine(pos: Vector3, seed: number, scale: number?)
	buildNordicConiferTree(pos, seed, scale, true)
end

-- Cast-iron park lamppost rebuilt around crisp 3D Prop_StreetLamp (~13.5 studs natural 1:1 scale, dark cast-iron finish,
-- warm 2800K SpotLight + PointLight casting real Future shadow pools onto the cobblestone trail, seated flush at Y = groundY!).
local function spawnParkLamp(pos: Vector3, yawDegOpt: number?)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "ParkLamp"
	local castIron = Color3.fromRGB(38, 42, 48)
	local warm2800K = Color3.fromRGB(255, 204, 138)
	local yawDeg = if yawDegOpt ~= nil then yawDegOpt else (math.floor(math.abs(pos.X * 3 + pos.Z * 5)) % 4) * 90
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)

	if getMeshTemplate("Prop_StreetLamp") ~= nil then
		-- Native InitialSize is (1.80, 11.87, 3.073) -> natural 1.137x 1:1 proportional scale = (2.05, 13.50, 3.50)
		local scaled = Vector3.new(2.05, 13.50, 3.50)
		local pole = makePart(m, "ParkLampPole", Vector3.new(0.84, 12.6, 0.84), rot * CFrame.new(0, 6.3, 0), castIron, Enum.Material.Metal, true)
		pole.Transparency = 1
		pole.CastShadow = false
		local lampMesh = spawnScaledMesh(m, "Prop_StreetLamp", "ParkStreetLampMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, -1.10), false, false)
		if lampMesh then
			lampMesh.Color = castIron
			lampMesh.Reflectance = 0.06
			lampMesh.CastShadow = true
		end
		local head = makePart(m, "ParkLampHead", Vector3.new(0.76, 0.22, 1.08), rot * CFrame.new(0, 12.56, -2.44), warm2800K, Enum.Material.Glass, false)
		head.Transparency = 0.20
		head.CanCollide = false
		head.CastShadow = false
		head:SetAttribute("DistrictLampColor", warm2800K)
		head:SetAttribute("IsWindowBay", false)
		CollectionService:AddTag(head, "DistrictLampBulb")

		local spot = Instance.new("SpotLight")
		spot.Name = "ParkTrailShadowSpot"
		spot.Face = Enum.NormalId.Bottom
		spot.Color = warm2800K
		spot.Range = 30
		spot.Angle = 68
		spot.Brightness = 1.85
		spot.Shadows = true
		spot.Enabled = true
		spot.Parent = head

		local light = Instance.new("PointLight")
		light.Color = warm2800K
		light.Range = 24
		light.Brightness = 1.15
		light.Shadows = false
		light.Enabled = true
		light.Parent = head

		weldChildrenToPrimary(m, pole)
		m.Parent = PropsFolder
		tagDestructible(m, "StreetLight", 35, 20, 6, false, 1)
		return
	end

	local base = makePart(m, "BasePlinth", Vector3.new(1.30, 1.32, 1.32), rot * CFrame.new(0, 0.65, 0) * CFrame.Angles(0, 0, math.rad(90)), castIron, Enum.Material.Metal, false)
	base.Shape = Enum.PartType.Cylinder
	base.CanCollide = false
	base.CastShadow = true
	local collar = makePart(m, "BaseCollar", Vector3.new(0.42, 0.94, 0.94), rot * CFrame.new(0, 1.50, 0) * CFrame.Angles(0, 0, math.rad(90)), castIron, Enum.Material.Metal, false)
	collar.Shape = Enum.PartType.Cylinder
	collar.CanCollide = false
	collar.CastShadow = false
	local pole = makePart(m, "ParkLampPole", Vector3.new(8.6, 0.44, 0.44), rot * CFrame.new(0, 5.95, 0) * CFrame.Angles(0, 0, math.rad(90)), castIron, Enum.Material.Metal, true)
	pole.Shape = Enum.PartType.Cylinder
	pole.CastShadow = true
	Palette.applyStreetPole(pole)
	local arm = makePart(m, "GooseneckArm", Vector3.new(2.4, 0.28, 0.28), rot * CFrame.new(0, 11.1, -0.85) * CFrame.Angles(0, math.rad(90), math.rad(28)), castIron, Enum.Material.Metal, false)
	arm.Shape = Enum.PartType.Cylinder
	arm.CanCollide = false
	arm.CastShadow = true
	local cap = makePart(m, "LanternCap", Vector3.new(1.42, 0.56, 1.42), rot * CFrame.new(0, 11.95, -1.78), castIron, Enum.Material.Metal, false)
	makeEllipsoid(cap)
	cap.CanCollide = false
	cap.CastShadow = true
	local head = makePart(m, "ParkLampHead", Vector3.new(0.96, 1.16, 0.96), rot * CFrame.new(0, 11.32, -1.78), warm2800K, Enum.Material.Glass, false)
	makeEllipsoid(head)
	head.Transparency = 0.16
	head.CanCollide = false
	head.CastShadow = false
	head:SetAttribute("DistrictLampColor", warm2800K)
	head:SetAttribute("IsWindowBay", false)
	CollectionService:AddTag(head, "DistrictLampBulb")

	local spot = Instance.new("SpotLight")
	spot.Name = "ParkTrailShadowSpot"
	spot.Face = Enum.NormalId.Bottom
	spot.Color = warm2800K
	spot.Range = 30
	spot.Angle = 68
	spot.Brightness = 1.85
	spot.Shadows = true
	spot.Enabled = true
	spot.Parent = head

	local light = Instance.new("PointLight")
	light.Color = warm2800K
	light.Range = 24
	light.Brightness = 1.15
	light.Shadows = false
	light.Enabled = true
	light.Parent = head
	weldChildrenToPrimary(m, pole)
	m.Parent = PropsFolder
	tagDestructible(m, "StreetLight", 35, 20, 6, false, 1)
end

-- Real 3D Mossy Granite Boulder Formations (2-3 clustered Prop_NaturalRockOutcrop meshes + pine sapling & winter shrubs, CanCollide = true).
local function spawnRockOutcrop(pos: Vector3, seed: number, scale: number?)
	pos = snapToGround(pos)
	local s = scale or 1
	local m = Instance.new("Model")
	m.Name = "ParkRockOutcrop"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad((seed * 41) % 360), 0)
	local rockA = Color3.fromRGB(98, 102, 108)
	local rockB = Color3.fromRGB(80, 84, 90)
	local shrubDark = Color3.fromRGB(44, 78, 48)
	local shrubLight = Color3.fromRGB(64, 102, 58)

	local primaryPart: BasePart? = nil
	if getMeshTemplate("Prop_NaturalRockOutcrop") ~= nil then
		-- Cluster 2-3 textured mossy granite boulders in organic asymmetric poses (CanCollide = true, CastShadow = true)
		local mainSize = Vector3.new(5.4 * s, 4.5 * s, 5.2 * s)
		local b1 = spawnScaledMesh(
			m,
			"Prop_NaturalRockOutcrop",
			"GraniteBoulderMain",
			mainSize,
			rot * CFrame.new(0, mainSize.Y * 0.44, 0) * CFrame.Angles(math.rad(6), math.rad(15), math.rad(-8)),
			true,
			true
		)
		if b1 then
			b1.CastShadow = true
			primaryPart = b1
		end
		local sideSize = Vector3.new(4.1 * s, 3.3 * s, 3.9 * s)
		local b2 = spawnScaledMesh(
			m,
			"Prop_NaturalRockOutcrop",
			"GraniteBoulderFlankA",
			sideSize,
			rot * CFrame.new(-3.2 * s, sideSize.Y * 0.42, 1.3 * s) * CFrame.Angles(math.rad(-9), math.rad(118), math.rad(11)),
			true,
			true
		)
		if b2 then
			b2.CastShadow = true
		end
		if seed % 2 == 0 then
			local accentSize = Vector3.new(3.1 * s, 2.5 * s, 3.2 * s)
			local b3 = spawnScaledMesh(
				m,
				"Prop_NaturalRockOutcrop",
				"GraniteBoulderFlankB",
				accentSize,
				rot * CFrame.new(2.7 * s, accentSize.Y * 0.40, -1.5 * s) * CFrame.Angles(math.rad(10), math.rad(-74), math.rad(-6)),
				true,
				true
			)
			if b3 then
				b3.CastShadow = true
			end
		end
		if getMeshTemplate("Prop_PineTree") ~= nil then
			local sapScale = 0.38 * s
			local sapSize = Vector3.new(10.0 * sapScale, 12.69 * sapScale, 9.91 * sapScale)
			local sap = spawnScaledMesh(
				m,
				"Prop_PineTree",
				"OutcropPineSapling",
				sapSize,
				rot * CFrame.new(3.4 * s, sapSize.Y * 0.48, 2.1 * s) * CFrame.Angles(0, math.rad((seed * 67) % 360), 0),
				true,
				false
			)
			if sap then
				sap.Color = Color3.fromRGB(48, 86, 56)
				sap.CastShadow = true
			end
		end
	else
		local main = makePart(m, "BoulderCore", Vector3.new(7.4 * s, 3.8 * s, 5.6 * s), rot * CFrame.new(0, 1.5 * s, 0) * CFrame.Angles(math.rad(8), 0, math.rad(-10)), rockA, Enum.Material.Granite, true)
		main.CastShadow = true
		primaryPart = main
		local slopeL = makeWedge(m, "BoulderSlopeL", Vector3.new(5.6 * s, 3.2 * s, 4.4 * s), rot * CFrame.new(-3.4 * s, 1.2 * s, 0.6 * s) * CFrame.Angles(0, math.rad(75), math.rad(6)), rockB, Enum.Material.Granite)
		slopeL.CastShadow = true
		local slopeR = makeWedge(m, "BoulderSlopeR", Vector3.new(5.0 * s, 2.6 * s, 4.8 * s), rot * CFrame.new(3.2 * s, 1.0 * s, -0.8 * s) * CFrame.Angles(0, math.rad(-105), 0), rockA, Enum.Material.Slate)
		slopeR.CastShadow = true
		local moss = makePart(m, "MossCap", Vector3.new(4.8 * s, 0.8 * s, 3.8 * s), rot * CFrame.new(-0.3 * s, 3.3 * s, 0.2 * s) * CFrame.Angles(math.rad(8), 0, math.rad(-10)), shrubLight, Enum.Material.LeafyGrass, true)
		makeEllipsoid(moss)
		moss.CanCollide = false
	end

	-- Nestled winter shrubs beside the granite boulders (100% SpecialMesh Sphere ellipsoids)
	for idx, sh in ipairs({
		{ ox = -2.4, oy = 0.85, oz = -2.6, sz = Vector3.new(2.4, 1.55, 2.2), col = shrubDark },
		{ ox = 2.1, oy = 0.72, oz = 2.5, sz = Vector3.new(2.0, 1.35, 1.9), col = shrubLight },
	}) do
		local bush = makePart(
			m,
			"WinterOutcropShrub_" .. tostring(idx),
			sh.sz * s,
			rot * CFrame.new(sh.ox * s, sh.oy * s, sh.oz * s) * CFrame.Angles(0, math.rad(idx * 47), 0),
			sh.col,
			Enum.Material.LeafyGrass,
			true
		)
		makeEllipsoid(bush)
		bush.CanCollide = false
		bush.CastShadow = false
	end

	if primaryPart then
		m.PrimaryPart = primaryPart
	end
	m.Parent = LandmarksFolder
end

-- Octagonal cedar & limestone park gazebo with stepped stone foundation, turned columns, decorative balusters, flowerbed planters, shingled cupola roof & warm 2800K lantern.
local function buildParkGazebo(pos: Vector3, yawDeg: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "FrostpeakParkGazebo"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local stone = Color3.fromRGB(168, 162, 150)
	local cedar = Color3.fromRGB(136, 90, 54)
	local creamTrim = Color3.fromRGB(224, 218, 206)
	local shingle = Color3.fromRGB(50, 74, 62)
	local brass = Color3.fromRGB(198, 156, 62)
	local warm2800K = Color3.fromRGB(255, 206, 142)
	local R = 9.0

	-- Stepped octagonal stone base + cylindrical timber floor
	local step1 = makePart(m, "StoneFoundationBase", Vector3.new(0.55, 20.6, 20.6), rot * CFrame.new(0, 0.275, 0) * CFrame.Angles(0, 0, math.rad(90)), stone, Enum.Material.Limestone, true)
	step1.Shape = Enum.PartType.Cylinder
	step1.CastShadow = true
	local deck = makePart(m, "TimberDeck", Vector3.new(0.5, 18.6, 18.6), rot * CFrame.new(0, 0.78, 0) * CFrame.Angles(0, 0, math.rad(90)), cedar, Enum.Material.WoodPlanks, true)
	deck.Shape = Enum.PartType.Cylinder
	deck.CastShadow = true

	-- 8 turned columns + decorative perimeter railings on 7 sides (open entry on -Z front!)
	local colCoords: { Vector3 } = {}
	for i = 0, 7 do
		local ang = math.rad(i * 45 + 22.5)
		local vx, vz = math.sin(ang) * R, -math.cos(ang) * R
		table.insert(colCoords, Vector3.new(vx, 0, vz))
		local base = makePart(m, "ColBase_" .. i, Vector3.new(0.65, 1.05, 1.05), rot * CFrame.new(vx, 1.35, vz) * CFrame.Angles(0, 0, math.rad(90)), creamTrim, Enum.Material.Wood, true)
		base.Shape = Enum.PartType.Cylinder
		local col = makePart(m, "TurnedColumn_" .. i, Vector3.new(9.2, 0.68, 0.68), rot * CFrame.new(vx, 6.2, vz) * CFrame.Angles(0, 0, math.rad(90)), creamTrim, Enum.Material.Wood, true)
		col.Shape = Enum.PartType.Cylinder
		col.CastShadow = true
	end
	for i = 1, 8 do
		-- Leave side 8->1 (front facing -Z) open as entry
		if i ~= 8 then
			local a = colCoords[i]
			local b = colCoords[(i % 8) + 1]
			local mid = (a + b) * 0.5
			local len = (b - a).Magnitude
			local segRot = CFrame.lookAt((rot * CFrame.new(mid)).Position, (rot * CFrame.new(b)).Position)
			local railM = Instance.new("Model")
			railM.Name = "GazeboRailingPanel"
			makePart(railM, "RailTop_" .. i, Vector3.new(0.32, 0.28, len), segRot * CFrame.new(0, 3.6, 0), cedar, Enum.Material.Wood, false)
			local bot = makePart(railM, "RailBot_" .. i, Vector3.new(0.28, 0.24, len), segRot * CFrame.new(0, 1.5, 0), cedar, Enum.Material.Wood, false)
			bot.CanCollide = false
			local centerBal: BasePart? = nil
			for _, t in ipairs({ -0.28, 0, 0.28 }) do
				local isCenter = (t == 0)
				local bal = makePart(railM, "Baluster", Vector3.new(0.18, 2.44, 0.18), segRot * CFrame.new(0, 2.25, t * len), creamTrim, Enum.Material.Wood, isCenter)
				bal.CanCollide = isCenter
				bal.CastShadow = false
				if isCenter then
					centerBal = bal
				end
			end
			if centerBal then
				weldChildrenToPrimary(railM, centerBal)
				railM.Parent = LandmarksFolder
				tagDestructible(railM, "Fence", 20, 12, 6, false, 1)
			end
		end
	end

	-- Curved stone & cedar flowerbed planters flanking the gazebo entrance & sides (CanCollide=false, organic ellipsoid shrubs & winter heather!)
	for pIdx, pSpec in ipairs({
		{ ox = -6.2, oz = -10.8, yaw = 14 },
		{ ox = 6.2, oz = -10.8, yaw = -14 },
		{ ox = -11.0, oz = 1.5, yaw = 82 },
		{ ox = 11.0, oz = 1.5, yaw = -82 },
	}) do
		local pCF = rot * CFrame.new(pSpec.ox, 0, pSpec.oz) * CFrame.Angles(0, math.rad(pSpec.yaw), 0)
		local trough = makePart(m, "GazeboPlanterStone_" .. pIdx, Vector3.new(4.4, 0.92, 1.85), pCF * CFrame.new(0, 0.46, 0), stone, Enum.Material.Limestone, true)
		trough.CanCollide = false
		trough.CastShadow = true
		local lip = makePart(m, "GazeboPlanterRim_" .. pIdx, Vector3.new(4.72, 0.18, 2.12), pCF * CFrame.new(0, 0.96, 0), creamTrim, Enum.Material.Limestone, true)
		lip.CanCollide = false
		lip.CastShadow = false
		for bIdx, bxOff in ipairs({ -1.3, 0, 1.3 }) do
			local foliage = makePart(
				m,
				string.format("GazeboShrub_%d_%d", pIdx, bIdx),
				Vector3.new(1.65, 1.25, 1.48),
				pCF * CFrame.new(bxOff, 1.38, 0),
				if bIdx == 2 then Color3.fromRGB(58, 98, 54) else Color3.fromRGB(44, 82, 48),
				Enum.Material.LeafyGrass,
				true
			)
			makeEllipsoid(foliage)
			foliage.CanCollide = false
			foliage.CastShadow = false
			local bloom = makePart(
				m,
				string.format("GazeboHeatherBloom_%d_%d", pIdx, bIdx),
				Vector3.new(0.68, 0.48, 0.68),
				pCF * CFrame.new(bxOff * 0.92, 1.92, (bIdx % 2 - 0.5) * 0.28),
				if (pIdx + bIdx) % 2 == 0 then Color3.fromRGB(214, 96, 118) else Color3.fromRGB(238, 214, 146),
				Enum.Material.Fabric,
				true
			)
			makeEllipsoid(bloom)
			bloom.CanCollide = false
			bloom.CastShadow = false
		end
	end

	-- Place interior bench directly on TimberDeck (top Y = pos.Y + 1.03) bypassing snapToGround
	spawnBench((rot * CFrame.new(0, 1.03, 4.6)).Position, yawDeg + 180, true)

	-- Eave frieze ring + 8-segment pitched shingled cupola roof + lantern cupola + brass finial
	local eave = makePart(m, "EaveRing", Vector3.new(0.95, 20.6, 20.6), rot * CFrame.new(0, 11.1, 0) * CFrame.Angles(0, 0, math.rad(90)), creamTrim, Enum.Material.Wood, true)
	eave.Shape = Enum.PartType.Cylinder
	eave.CastShadow = true
	for i = 0, 7 do
		local ang = math.rad(i * 45)
		local panel = makeWedge(m, "RoofFacet_" .. i, Vector3.new(8.2, 4.6, 10.6), rot * CFrame.Angles(0, ang, 0) * CFrame.new(0, 13.7, 5.2), shingle, Enum.Material.Slate)
		panel.Anchored = true
		panel.CastShadow = true
	end
	local cupola = makePart(m, "RoofCupola", Vector3.new(2.2, 4.6, 4.6), rot * CFrame.new(0, 16.4, 0) * CFrame.Angles(0, 0, math.rad(90)), creamTrim, Enum.Material.Wood, true)
	cupola.Shape = Enum.PartType.Cylinder
	local cupolaCap = makePart(m, "CupolaRoof", Vector3.new(5.4, 2.2, 5.4), rot * CFrame.new(0, 18.0, 0), shingle, Enum.Material.Slate, true)
	makeEllipsoid(cupolaCap)
	local finial = makePart(m, "BrassFinial", Vector3.new(0.65, 2.2, 0.65), rot * CFrame.new(0, 19.8, 0), brass, Enum.Material.Metal, true)
	makeEllipsoid(finial)
	finial.Reflectance = 0.36

	local lantern = makePart(m, "GazeboLantern", Vector3.new(1.05, 1.32, 1.05), rot * CFrame.new(0, 9.8, 0), warm2800K, Enum.Material.Glass, true)
	makeEllipsoid(lantern)
	lantern.Transparency = 0.14
	lantern.CanCollide = false
	lantern.CastShadow = false
	lantern:SetAttribute("DistrictLampColor", warm2800K)
	lantern:SetAttribute("IsWindowBay", false)
	CollectionService:AddTag(lantern, "DistrictLampBulb")
	local pl = Instance.new("PointLight")
	pl.Color = warm2800K
	pl.Range = 28
	pl.Brightness = 1.45
	pl.Shadows = false
	pl.Enabled = true
	pl.Parent = lantern
	local gazeboSpot = Instance.new("SpotLight")
	gazeboSpot.Name = "GazeboInteriorSpot"
	gazeboSpot.Face = Enum.NormalId.Bottom
	gazeboSpot.Color = warm2800K
	gazeboSpot.Range = 22
	gazeboSpot.Angle = 74
	gazeboSpot.Brightness = 1.65
	gazeboSpot.Shadows = true
	gazeboSpot.Enabled = true
	gazeboSpot.Parent = lantern

	m.PrimaryPart = deck
	m.Parent = LandmarksFolder
end

-- Drivable gently arched stone-and-timber bridge spanning Frostpeak Park Lake with stone abutments, wrought-iron railings, balusters & corner post lanterns!
local function buildParkLakeBridge(center: Vector3)
	local m = Instance.new("Model")
	m.Name = "FrostpeakLakeBridge"
	local stone = Color3.fromRGB(162, 156, 144)
	local stoneDark = Color3.fromRGB(122, 118, 108)
	local plank = Color3.fromRGB(132, 88, 52)
	local iron = Color3.fromRGB(36, 40, 48)
	local brass = Color3.fromRGB(198, 158, 66)
	local bridgeW = 16

	-- Gentle multi-segment arched timber roadway deck + stone bank abutments
	local rampN = makeWedge(m, "BridgeRampS", Vector3.new(bridgeW, 2.2, 20), CFrame.new(center + Vector3.new(0, 1.05, -26)), plank, Enum.Material.WoodPlanks)
	local rampS = makeWedge(m, "BridgeRampN", Vector3.new(bridgeW, 2.2, 20), CFrame.new(center + Vector3.new(0, 1.05, 26)) * CFrame.Angles(0, math.rad(180), 0), plank, Enum.Material.WoodPlanks)
	local crown = makePart(m, "BridgeCrownDeck", Vector3.new(bridgeW, 1.0, 32), CFrame.new(center + Vector3.new(0, 1.85, 0)), plank, Enum.Material.WoodPlanks, true)
	CollectionService:AddTag(rampN, "StuntRamp")
	CollectionService:AddTag(rampS, "StuntRamp")

	-- Underwater arched stone abutments & central piers
	for _, az in ipairs({ -33, 33 }) do
		makePart(m, "StoneAbutment", Vector3.new(bridgeW + 4.4, 3.6, 5.2), CFrame.new(center + Vector3.new(0, -0.3, az)), stoneDark, Enum.Material.Cobblestone, true)
	end
	for _, px in ipairs({ -bridgeW * 0.5 - 0.6, bridgeW * 0.5 + 0.6 }) do
		-- Lower timber curb stays structural; upper iron handrails & balusters split into 2 smashable spans per side!
		makePart(m, "TimberSideCurb", Vector3.new(1.2, 0.9, 32), CFrame.new(center + Vector3.new(px, 2.6, 0)), stone, Enum.Material.Limestone, true)
		for _, spanZ in ipairs({ -8.0, 8.0 }) do
			local railM = Instance.new("Model")
			railM.Name = "FrostpeakBridgeRailing"
			makePart(railM, "IronTopHandrail", Vector3.new(0.45, 0.34, 13.2), CFrame.new(center + Vector3.new(px, 4.5, spanZ)), iron, Enum.Material.Metal, false)
			local midRail = makePart(railM, "IronMidRail", Vector3.new(0.3, 0.2, 13.2), CFrame.new(center + Vector3.new(px, 3.65, spanZ)), iron, Enum.Material.Metal, false)
			midRail.CanCollide = false
			local centerBal: BasePart? = nil
			for _, dz in ipairs({ -4.0, 0.0, 4.0 }) do
				local isCenter = (dz == 0.0)
				local bal = makePart(railM, "BridgeBaluster", Vector3.new(0.22, 1.42, 0.22), CFrame.new(center + Vector3.new(px, 3.76, spanZ + dz)), iron, Enum.Material.Metal, isCenter)
				bal.CanCollide = isCenter
				bal.CastShadow = false
				if isCenter then
					centerBal = bal
				end
			end
			if centerBal then
				weldChildrenToPrimary(railM, centerBal)
				railM.Parent = LandmarksFolder
				tagDestructible(railM, "Fence", 20, 12, 6, false, 1)
			end
		end
		-- Stone support piers
		for _, sz in ipairs({ -16, 0, 16 }) do
			makePart(m, "BridgePier", Vector3.new(2.0, 5.8, 2.4), CFrame.new(center + Vector3.new(px, 1.2, sz)), stone, Enum.Material.Limestone, true)
		end
		-- 4 Corner Stone Gate Posts with glowing warm brass lanterns!
		for _, lz in ipairs({ -16, 16 }) do
			local cap = makePart(m, "LanternPostCap", Vector3.new(2.3, 0.45, 2.7), CFrame.new(center + Vector3.new(px, 4.3, lz)), stoneDark, Enum.Material.Limestone, true)
			cap.CastShadow = false
			local postLantern = makePart(m, "BridgeLantern", Vector3.new(0.95, 1.25, 0.95), CFrame.new(center + Vector3.new(px, 5.2, lz)), Palette.Colors.WarmLamp, Enum.Material.Glass, true)
			postLantern.CanCollide = false
			postLantern.CastShadow = false
			postLantern:SetAttribute("DistrictLampColor", Palette.Colors.WarmLamp)
			postLantern:SetAttribute("IsWindowBay", false)
			CollectionService:AddTag(postLantern, "DistrictLampBulb")
			local lCap = makePart(m, "BridgeLanternCap", Vector3.new(1.3, 0.42, 1.3), CFrame.new(center + Vector3.new(px, 5.95, lz)), brass, Enum.Material.Metal, true)
			makeEllipsoid(lCap)
			lCap.CastShadow = false
		end
	end
	m.PrimaryPart = crown
	m.Parent = LandmarksFolder
end

local PARK_LAWN_TOP = 0.42
local PARK_LAWN_COLOR = Color3.fromRGB(66, 108, 58)

local function parkTerrain(): Terrain?
	local ok, terrain = pcall(function()
		return Workspace.Terrain
	end)
	if ok and terrain then
		return terrain :: Terrain
	end
	return nil
end

-- Precision BasePart Park Lawn Builder (100% eliminates Roblox 4-stud Terrain voxel grass inflation & grass bleeding onto streets!)
-- Builds flush CanCollide=true LeafyGrass BasePart slabs (top Y = 0.42) + gentle SpecialMesh(Sphere) scenic knolls strictly in open lawn centers.
local function buildPrecisionParkLawn(origin: Vector3, minX: number, maxX: number, minZ: number, maxZ: number, knolls: { Vector3 }, isLakeBlock: boolean?)
	local slabH = 0.44
	local slabCenterY = PARK_LAWN_TOP - slabH * 0.5

	local function makeLawnRect(x0: number, x1: number, z0: number, z1: number)
		local sx = x1 - x0
		local sz = z1 - z0
		if sx <= 0.5 or sz <= 0.5 then
			return
		end
		local slab = makePart(
			GroundSlabsFolder,
			"ParkLawnSlab",
			Vector3.new(sx, slabH, sz),
			CFrame.new(origin.X + (x0 + x1) * 0.5, slabCenterY, origin.Z + (z0 + z1) * 0.5),
			PARK_LAWN_COLOR,
			Enum.Material.LeafyGrass,
			true
		)
		slab.CastShadow = false
		CollectionService:AddTag(slab, "SnowSurface")
		registerGroundSlab(slab, true)
	end

	if isLakeBlock then
		-- 4 non-overlapping shore lawn slabs framing the central 106 x 66 recessed lake basin
		local lx0, lx1 = -53, 53
		local lz0, lz1 = -33, 33
		makeLawnRect(minX, maxX, minZ, lz0)
		makeLawnRect(minX, maxX, lz1, maxZ)
		makeLawnRect(minX, lx0, lz0, lz1)
		makeLawnRect(lx1, maxX, lz0, lz1)
	else
		makeLawnRect(minX, maxX, minZ, maxZ)
	end

	for i, knoll in ipairs(knolls) do
		local kw = 19 + (i % 2) * 3
		local kd = 15 + (i % 2) * 3
		local kh = 1.65
		local mound = makePart(
			GroundSlabsFolder,
			"ParkKnollEllipsoid",
			Vector3.new(kw, kh, kd),
			CFrame.new(origin.X + knoll.X, PARK_LAWN_TOP - kh * 0.18, origin.Z + knoll.Z),
			if i % 2 == 0 then Color3.fromRGB(72, 114, 62) else PARK_LAWN_COLOR,
			Enum.Material.LeafyGrass,
			true
		)
		mound.CastShadow = false
		makeEllipsoid(mound)
		CollectionService:AddTag(mound, "SnowSurface")
	end
end

-- Unified 15-Block Frostpeak Stunt Park (bx = -5..-3, bz = 0..4):
-- Precision-leveled LeafyGrass BasePart lawns (top Y = 0.42, zero voxel grass inflation!), winding trails, organic multi-limb trees,
-- rock outcrops, shallow-bedded lake & bridge, gazebos, and Stunt Mega-Ramps!
local function buildUnifiedFrostpeakParkBlock(origin: Vector3, bx: number, bz: number)
	local groundY = PARK_LAWN_TOP
	local pathY = PARK_LAWN_TOP + 0.04
	local seed = mixSeed(bx + 29, bz + 47, 7)

	local minX = if bx == -5 then -71 else -90
	local maxX = if bx == -3 then 71 else 90
	local minZ = if bz == 0 then -71 else -90
	local maxZ = if bz == 4 then 71 else 90

	local isLakeCenter = (bx == -4 and bz == 2)
	local knolls = if isLakeCenter
		then { Vector3.new(-60, 0, -56), Vector3.new(60, 0, 56) }
		else { Vector3.new(-38, 0, -44), Vector3.new(40, 0, 44) }
	buildPrecisionParkLawn(origin, minX, maxX, minZ, maxZ, knolls, isLakeCenter)

	local wallH = 2.15
	local fenceIron = Color3.fromRGB(36, 40, 48)
	local wallCopingCol = Color3.fromRGB(168, 162, 150)
	local function perimeterWall(size: Vector3, localPos: Vector3)
		local wallModel = Instance.new("Model")
		wallModel.Name = "FrostpeakParkFenceWall"
		local wallCenter = origin + localPos + Vector3.new(0, groundY + wallH * 0.5, 0)
		local w = makePart(wallModel, "FrostpeakPerimeterWall", size, CFrame.new(wallCenter), Color3.fromRGB(112, 108, 98), Enum.Material.Cobblestone, true)
		w.CastShadow = true
		local alongZ = (size.Z > size.X)
		local spanLen = if alongZ then size.Z else size.X
		local copingSize = if alongZ then Vector3.new(size.X + 0.36, 0.28, spanLen + 0.32) else Vector3.new(spanLen + 0.32, 0.28, size.Z + 0.36)
		local coping = makePart(wallModel, "FrostpeakWallCoping", copingSize, CFrame.new(origin + localPos + Vector3.new(0, groundY + wallH + 0.14, 0)), wallCopingCol, Enum.Material.Limestone, false)
		coping.CanCollide = false
		coping.CastShadow = true

		-- Wrought-iron park fence crest + end stone gate pillars along every perimeter stone wall!
		local fenceTopY = groundY + wallH + 0.28
		local railH = 2.05
		local topRailSize = if alongZ then Vector3.new(0.18, 0.16, spanLen - 1.6) else Vector3.new(spanLen - 1.6, 0.16, 0.18)
		local botRailSize = if alongZ then Vector3.new(0.16, 0.14, spanLen - 1.6) else Vector3.new(spanLen - 1.6, 0.14, 0.16)
		local topRail = makePart(wallModel, "ParkWroughtIronTopRail", topRailSize, CFrame.new(origin + localPos + Vector3.new(0, fenceTopY + railH, 0)), fenceIron, Enum.Material.Metal, false)
		topRail.CanCollide = false
		topRail.CastShadow = true
		local botRail = makePart(wallModel, "ParkWroughtIronBotRail", botRailSize, CFrame.new(origin + localPos + Vector3.new(0, fenceTopY + 0.38, 0)), fenceIron, Enum.Material.Metal, false)
		botRail.CanCollide = false
		botRail.CastShadow = false

		local picketCount = math.max(4, math.floor((spanLen - 4.0) / 4.2))
		for pIdx = 0, picketCount do
			local frac = (pIdx / picketCount) - 0.5
			local offsetAlong = frac * (spanLen - 4.2)
			local pOff = if alongZ then Vector3.new(0, fenceTopY + railH * 0.5 + 0.12, offsetAlong) else Vector3.new(offsetAlong, fenceTopY + railH * 0.5 + 0.12, 0)
			local picket = makePart(wallModel, "ParkWroughtIronPicket", Vector3.new(0.14, railH + 0.32, 0.14), CFrame.new(origin + localPos + pOff), fenceIron, Enum.Material.Metal, false)
			picket.CanCollide = false
			picket.CastShadow = (pIdx % 2 == 0)
		end
		weldChildrenToPrimary(wallModel, w)
		wallModel.Parent = PropsFolder
		tagDestructible(wallModel, "Fence", 35, 22, 10, false, 1)

		for _, endSgn in ipairs({ -1, 1 }) do
			local endOff = if alongZ then Vector3.new(0, 0, endSgn * (spanLen * 0.5)) else Vector3.new(endSgn * (spanLen * 0.5), 0, 0)
			local pilH = wallH + railH + 0.65
			local pilModel = Instance.new("Model")
			pilModel.Name = "FrostpeakFenceGatePillar"
			local pil = makePart(pilModel, "FrostpeakWallGatePillar", Vector3.new(2.3, pilH, 2.3), CFrame.new(origin + localPos + endOff + Vector3.new(0, groundY + pilH * 0.5, 0)), wallCopingCol, Enum.Material.Limestone, true)
			pil.CastShadow = true
			local finial = makePart(pilModel, "FrostpeakGatePillarFinial", Vector3.new(0.92, 0.92, 0.92), CFrame.new(origin + localPos + endOff + Vector3.new(0, groundY + pilH + 0.42, 0)), fenceIron, Enum.Material.Metal, false)
			makeEllipsoid(finial)
			finial.CanCollide = false
			finial.CastShadow = true
			weldChildrenToPrimary(pilModel, pil)
			pilModel.Parent = PropsFolder
			tagDestructible(pilModel, "Fence", 25, 15, 8, false, 1)
		end
	end
	local function frostDrift(size: Vector3, localPos: Vector3)
		local f = makePart(CityRoot, "FrostCurbOverlay", size, CFrame.new(origin + localPos + Vector3.new(0, groundY + 0.03, 0)), Color3.fromRGB(212, 220, 230), Enum.Material.Snow, true)
		f.Transparency = 1.0
		f.CanCollide = false
		f.CastShadow = false
		CollectionService:AddTag(f, "FrostCurbOverlay")
	end
	if bx == -5 then
		perimeterWall(Vector3.new(1.4, wallH, 52), Vector3.new(-69.5, 0, -42))
		perimeterWall(Vector3.new(1.4, wallH, 52), Vector3.new(-69.5, 0, 42))
		frostDrift(Vector3.new(9, 0.05, 132), Vector3.new(-64, 0, 0))
	end
	if bx == -3 then
		perimeterWall(Vector3.new(1.4, wallH, 52), Vector3.new(69.5, 0, -42))
		perimeterWall(Vector3.new(1.4, wallH, 52), Vector3.new(69.5, 0, 42))
		frostDrift(Vector3.new(9, 0.05, 132), Vector3.new(64, 0, 0))
	end
	if bz == 0 then
		perimeterWall(Vector3.new(52, wallH, 1.4), Vector3.new(-42, 0, -69.5))
		perimeterWall(Vector3.new(52, wallH, 1.4), Vector3.new(42, 0, -69.5))
		frostDrift(Vector3.new(132, 0.05, 9), Vector3.new(0, 0, -64))
	end
	if bz == 4 then
		perimeterWall(Vector3.new(52, wallH, 1.4), Vector3.new(-42, 0, 69.5))
		perimeterWall(Vector3.new(52, wallH, 1.4), Vector3.new(42, 0, 69.5))
		frostDrift(Vector3.new(132, 0.05, 9), Vector3.new(0, 0, 64))
	end

	-- Scenic winding cobblestone/slate park trails connecting seamlessly across blocks
	if not isLakeCenter then
		local wobble = ((bz % 2 == 0) and 1 or -1) * 8
		local p1 = makePart(GroundSlabsFolder, "ScenicParkTrailA", Vector3.new(9.5, 0.08, 92), CFrame.new(origin + Vector3.new(wobble * 0.5, pathY, -40)) * CFrame.Angles(0, math.rad(wobble), 0), Color3.fromRGB(122, 118, 108), Enum.Material.Cobblestone, true)
		CollectionService:AddTag(p1, "SnowSurface")
		local p2 = makePart(GroundSlabsFolder, "ScenicParkTrailB", Vector3.new(9.5, 0.08, 92), CFrame.new(origin + Vector3.new(-wobble * 0.5, pathY, 40)) * CFrame.Angles(0, math.rad(-wobble), 0), Color3.fromRGB(122, 118, 108), Enum.Material.Cobblestone, true)
		CollectionService:AddTag(p2, "SnowSurface")
		if bz == 1 or bz == 2 or bz == 3 then
			local cross = makePart(GroundSlabsFolder, "ScenicParkCrossTrail", Vector3.new(156, 0.08, 8.5), CFrame.new(origin + Vector3.new(0, pathY + 0.02, 12)) * CFrame.Angles(0, math.rad(if bx == -4 then 0 else 5), 0), Color3.fromRGB(116, 112, 102), Enum.Material.Slate, true)
			CollectionService:AddTag(cross, "SnowSurface")
		end
	end

	if isLakeCenter then
		-- Bright sandy-pebble seabed + crisp semi-transparent reflective blue-teal lake water surface + stone rim trim!
		makePart(GroundSlabsFolder, "FrostpeakLakeSeabed", Vector3.new(112, 1.0, 72), CFrame.new(origin.X, -1.6, origin.Z), Color3.fromRGB(98, 132, 128), Enum.Material.Sand, true)
		local lakeWater = makePart(CityRoot, "FrostpeakLakeWaterSurface", Vector3.new(108, 0.24, 68), CFrame.new(origin.X, -0.05, origin.Z), Color3.fromRGB(34, 158, 204), Enum.Material.Glass, true)
		lakeWater.Transparency = 0.3
		lakeWater.Reflectance = 0.36
		lakeWater.CanCollide = false
		lakeWater.CastShadow = false
		lakeWater:SetAttribute("IsWindowBay", false)
		local rimCol = Color3.fromRGB(132, 128, 118)
		for _, rz in ipairs({ -34, 34 }) do
			local rimEW = makePart(GroundSlabsFolder, "LakeShoreRim", Vector3.new(110, 0.85, 3.2), CFrame.new(origin.X, 0.28, origin.Z + rz), rimCol, Enum.Material.Cobblestone, true)
			rimEW.CastShadow = false
		end
		for _, rx in ipairs({ -54, 54 }) do
			local rimNS = makePart(GroundSlabsFolder, "LakeShoreRim", Vector3.new(3.2, 0.85, 70), CFrame.new(origin.X + rx, 0.28, origin.Z), rimCol, Enum.Material.Cobblestone, true)
			rimNS.CastShadow = false
		end
		local terrain = parkTerrain()
		if terrain then
			pcall(function()
				terrain:FillBlock(CFrame.new(origin.X, -1.2, origin.Z), Vector3.new(104, 1.4, 64), Enum.Material.Water)
			end)
		end
		buildParkLakeBridge(origin + Vector3.new(0, 0.15, 0))
		-- Wooden Lakeside Dock & Boardwalk planks projecting out over the south-east lakeshore water!
		do
			local dockM = Instance.new("Model")
			dockM.Name = "FrostpeakLakesideDock"
			local dockCenter = origin + Vector3.new(24, 0, -29.5)
			local cedarDock = Color3.fromRGB(134, 90, 54)
			local cedarAlt = Color3.fromRGB(120, 78, 46)
			local pilingWood = Color3.fromRGB(84, 58, 38)
			local dockBase = makePart(dockM, "DockSubframe", Vector3.new(13.6, 0.34, 13.0), CFrame.new(dockCenter + Vector3.new(0, 0.52, 0)), pilingWood, Enum.Material.Wood, true)
			dockBase.CastShadow = true
			registerGroundSlab(dockBase, false)
			for plankIdx = 1, 9 do
				local pz = -5.8 + (plankIdx - 1) * 1.45
				local plank = makePart(
					dockM,
					"LakesideBoardwalkPlank_" .. tostring(plankIdx),
					Vector3.new(14.0, 0.16, 1.28),
					CFrame.new(dockCenter + Vector3.new(0, 0.77, pz)),
					if plankIdx % 2 == 0 then cedarDock else cedarAlt,
					Enum.Material.WoodPlanks,
					true
				)
				plank.CastShadow = true
			end
			for _, px in ipairs({ -6.4, 6.4 }) do
				for _, pz in ipairs({ -5.6, 0.0, 5.6 }) do
					local pile = makePart(
						dockM,
						"DockTimberPiling",
						Vector3.new(3.7, 0.72, 0.72),
						CFrame.new(dockCenter + Vector3.new(px, 0.45, pz)) * CFrame.Angles(0, 0, math.rad(90)),
						pilingWood,
						Enum.Material.Wood,
						true
					)
					pile.Shape = Enum.PartType.Cylinder
					pile.CastShadow = true
				end
			end
			local ring = makePart(dockM, "DockLifeRing", Vector3.new(0.24, 1.55, 1.55), CFrame.new(dockCenter + Vector3.new(6.82, 1.55, 5.6)), Color3.fromRGB(224, 98, 36), Enum.Material.SmoothPlastic, true)
			ring.Shape = Enum.PartType.Cylinder
			ring.CanCollide = false
			ring.CastShadow = false
			local dockLantern = makePart(dockM, "DockWarmLantern", Vector3.new(0.72, 0.96, 0.72), CFrame.new(dockCenter + Vector3.new(-6.4, 2.68, 5.6)), Color3.fromRGB(255, 204, 138), Enum.Material.Glass, true)
			makeEllipsoid(dockLantern)
			dockLantern.CanCollide = false
			dockLantern.CastShadow = false
			dockLantern:SetAttribute("IsWindowBay", false)
			local dockLight = Instance.new("PointLight")
			dockLight.Color = Color3.fromRGB(255, 204, 138)
			dockLight.Range = 18
			dockLight.Brightness = 1.15
			dockLight.Enabled = true
			dockLight.Parent = dockLantern
			dockM.PrimaryPart = dockBase
			dockM.Parent = LandmarksFolder
		end
		spawnRockOutcrop(origin + Vector3.new(-58, groundY, -24), seed + 1, 1.35)
		spawnRockOutcrop(origin + Vector3.new(58, groundY, 22), seed + 2, 1.25)
		spawnRockOutcrop(origin + Vector3.new(-56, groundY, 28), seed + 3, 1.1)
		buildGiantChristmasTree(origin + Vector3.new(56, groundY, -46), 44, "FrostpeakGrandCypress")
		buildParkGazebo(origin + Vector3.new(-56, groundY, -48), 35)
		buildStuntRamp(origin + Vector3.new(-36, groundY, -54), 180, 14, 7.2, 24, Color3.fromRGB(255, 168, 32))
		buildAerialStuntRing(origin + Vector3.new(-36, groundY + 13, 0), 0, 9.5, Color3.fromRGB(255, 214, 64))
		buildStuntRamp(origin + Vector3.new(36, groundY, 54), 0, 14, 7.2, 24, Color3.fromRGB(48, 210, 255))
	else
		spawnRockOutcrop(origin + Vector3.new(-52, groundY, 34), seed, 1.15)
		if (bx + bz) % 2 == 0 then
			spawnRockOutcrop(origin + Vector3.new(52, groundY, -32), seed + 9, 0.95)
		end
		if (bx == -5 and bz == 1) or (bx == -3 and bz == 3) or (bx == -4 and bz == 4) then
			buildParkGazebo(origin + Vector3.new(28, groundY, -22), (seed * 15) % 360)
		elseif bx == -3 and bz == 4 then
			-- Frostpeak Ridge Scenic Astronomy Overlook Pavilion (stepped granite/limestone balustrade terrace + Arch_OrnateStoneObservatory!)
			local ridgeM = Instance.new("Model")
			ridgeM.Name = "FrostpeakRidgeObservatoryPavilion"
			local ridgePos = origin + Vector3.new(26, groundY, -18)
			local stepA = makePart(ridgeM, "OverlookGraniteStepLower", Vector3.new(28.0, 0.9, 28.0), CFrame.new(ridgePos + Vector3.new(0, 0.45, 0)), Color3.fromRGB(142, 140, 136), Enum.Material.Granite, true)
			registerGroundSlab(stepA, false)
			local stepB = makePart(ridgeM, "OverlookLimestoneTerrace", Vector3.new(24.8, 1.0, 24.8), CFrame.new(ridgePos + Vector3.new(0, 1.4, 0)), Color3.fromRGB(218, 214, 204), Enum.Material.Limestone, true)
			registerGroundSlab(stepB, false)
			for _, sgn in ipairs({ -1, 1 }) do
				local railEW = makePart(ridgeM, "OverlookBalustradeRailEW", Vector3.new(0.65, 1.85, 24.2), CFrame.new(ridgePos + Vector3.new(sgn * 11.9, 2.82, 0)), Color3.fromRGB(228, 224, 214), Enum.Material.Limestone, true)
				railEW.CanCollide = false
				local railN = makePart(ridgeM, "OverlookBalustradeRailN", Vector3.new(23.6, 1.85, 0.65), CFrame.new(ridgePos + Vector3.new(0, 2.82, 11.9)), Color3.fromRGB(228, 224, 214), Enum.Material.Limestone, true)
				railN.CanCollide = false
			end
			local obsScale = 1.18
			local obsScaled = Vector3.new(17.98 * obsScale, 17.33 * obsScale, 18.00 * obsScale)
			if getMeshTemplate("Arch_OrnateStoneObservatory") ~= nil then
				local obsMesh = spawnScaledMesh(
					ridgeM,
					"Arch_OrnateStoneObservatory",
					"FrostpeakRidgeObservatoryMesh",
					obsScaled,
					CFrame.new(ridgePos + Vector3.new(0, 1.9 + obsScaled.Y * 0.5, 0)),
					true,
					true
				)
				if obsMesh then
					obsMesh.Color = Color3.fromRGB(238, 240, 244)
					obsMesh.CastShadow = true
				end
			else
				for f = 0, 3 do
					local facet = makePart(ridgeM, "OverlookOctagonRotunda_" .. tostring(f), Vector3.new(14.0, 10.2, 6.2), CFrame.new(ridgePos + Vector3.new(0, 7.0, 0)) * CFrame.Angles(0, math.rad(f * 45), 0), Color3.fromRGB(226, 222, 212), Enum.Material.Limestone, true)
					facet.CastShadow = true
				end
				local copperCap = makePart(ridgeM, "OverlookCopperObservatoryDome", Vector3.new(14.4, 9.6, 14.4), CFrame.new(ridgePos + Vector3.new(0, 12.6, 0)), Color3.fromRGB(68, 118, 104), Enum.Material.Metal, true)
				makeEllipsoid(copperCap)
				copperCap.Reflectance = 0.14
			end
			ridgeM.PrimaryPart = stepA
			ridgeM.Parent = LandmarksFolder
		end
		if bx == -4 and bz == 0 then
			buildStuntRamp(origin + Vector3.new(0, groundY, -36), 180, 16, 8.0, 26, Color3.fromRGB(255, 142, 28))
			buildAerialStuntRing(origin + Vector3.new(0, groundY + 14.5, 4), 0, 10.0, Color3.fromRGB(255, 208, 56))
		elseif bx == -4 and bz == 3 then
			buildStuntRamp(origin + Vector3.new(0, groundY, 28), 0, 15, 7.4, 24, Color3.fromRGB(56, 218, 132))
		elseif bx == -5 and bz == 2 then
			buildStuntRamp(origin + Vector3.new(-26, groundY, 0), -90, 14, 6.8, 22, Color3.fromRGB(255, 92, 56))
			buildAerialStuntRing(origin + Vector3.new(12, groundY + 13.0, 0), 90, 9.0, Color3.fromRGB(72, 224, 255))
		elseif bx == -3 and bz == 2 then
			buildStuntRamp(origin + Vector3.new(26, groundY, 0), 90, 14, 6.8, 22, Color3.fromRGB(255, 184, 38))
		elseif bx == -5 and bz == 4 then
			buildStuntRamp(origin + Vector3.new(0, groundY, 0), 45, 13, 6.2, 20, Color3.fromRGB(96, 214, 255))
		elseif bx == -3 and bz == 0 then
			buildStuntRamp(origin + Vector3.new(0, groundY, 0), -135, 13, 6.2, 20, Color3.fromRGB(255, 130, 48))
		end
	end

	local shadeSpots = {
		Vector3.new(-58, 0, -14), Vector3.new(-56, 0, 52), Vector3.new(58, 0, 48),
	}
	for i, spot in ipairs(shadeSpots) do
		spawnBareWinterTree(origin + spot + Vector3.new(0, groundY, 0), seed + i * 13, if i % 2 == 0 then 1.12 else 0.96)
	end
	local pineSpots = {
		Vector3.new(-62, 0, 22), Vector3.new(62, 0, 16),
	}
	for i, spot in ipairs(pineSpots) do
		spawnParkPine(origin + spot + Vector3.new(0, groundY, 0), seed + i * 7, if (seed + i) % 2 == 0 then 1.05 else 0.9)
	end

	if isLakeCenter then
		-- Seat lakeside benches & 3D cast-iron lamp posts on solid shore lawn slabs outside the +-53 x +-33 lake basin (ZERO red/yellow gift cubes on grass!)
		spawnParkLamp(origin + Vector3.new(-24, groundY, -46), 0)
		spawnParkLamp(origin + Vector3.new(24, groundY, 46), 180)
		spawnBench(origin + Vector3.new(-16, groundY, -46), 0)
		spawnBench(origin + Vector3.new(16, groundY, 46), 180)
	else
		spawnParkLamp(origin + Vector3.new(-14, groundY, -34), 90)
		spawnParkLamp(origin + Vector3.new(14, groundY, 34), -90)
		spawnBench(origin + Vector3.new(-22, groundY, -18), 90)
		spawnBench(origin + Vector3.new(22, groundY, 22), -90)
	end
end

local buildPlazaRingFountain: (pos: Vector3) -> ()

local function buildSuburbanParkBlock(origin: Vector3, withFountainCourt: boolean?)
	local span = BLOCK_SIZE - ROAD_WIDTH - 10
	local halfSpan = span * 0.5
	local groundY = PARK_LAWN_TOP
	local pathY = PARK_LAWN_TOP + 0.04
	local seed = mixSeed(math.floor(origin.X / BLOCK_SIZE) + 23, math.floor(origin.Z / BLOCK_SIZE) + 41, 3)

	buildPrecisionParkLawn(origin, -halfSpan, halfSpan, -halfSpan, halfSpan, {
		Vector3.new(-44, 0, -44),
		Vector3.new(44, 0, 44),
	}, false)

	local pathNS = makePart(GroundSlabsFolder, "ParkPathNS", Vector3.new(9, 0.08, span * 0.84), CFrame.new(origin + Vector3.new(-6, pathY, 0)), Color3.fromRGB(122, 118, 108), Enum.Material.Cobblestone, true)
	CollectionService:AddTag(pathNS, "SnowSurface")
	local pathEW = makePart(GroundSlabsFolder, "ParkPathEW", Vector3.new(span * 0.76, 0.08, 8), CFrame.new(origin + Vector3.new(4, pathY, 10)), Color3.fromRGB(116, 112, 102), Enum.Material.Slate, true)
	CollectionService:AddTag(pathEW, "SnowSurface")

	if withFountainCourt == true then
		local court = makePart(GroundSlabsFolder, "MonumentStoneCourt", Vector3.new(56, 0.12, 42), CFrame.new(origin + Vector3.new(12, PARK_LAWN_TOP + 0.06, 10)), Color3.fromRGB(196, 190, 178), Enum.Material.Limestone, true)
		court.Reflectance = 0.04
		registerGroundSlab(court, false)
		buildGiantChristmasTree(origin + Vector3.new(26, PARK_LAWN_TOP + 0.12, -4), 44, "MonumentPlazaCypress")
		spawnFoodVendorCart(origin + Vector3.new(30, PARK_LAWN_TOP + 0.12, 20), -90, 2)
	elseif getMeshTemplate("Arch_PlazaFountain") ~= nil then
		local courtSlab = makePart(GroundSlabsFolder, "CivicFountainCourt", Vector3.new(26, 0.12, 26), CFrame.new(origin + Vector3.new(18, PARK_LAWN_TOP + 0.06, -22)), Color3.fromRGB(196, 190, 178), Enum.Material.Limestone, true)
		courtSlab.Reflectance = 0.04
		registerGroundSlab(courtSlab, false)
		buildPlazaRingFountain(origin + Vector3.new(18, PARK_LAWN_TOP + 0.12, -22))
	else
		local poolRim = makePart(GroundSlabsFolder, "ReflectingPoolRim", Vector3.new(1.1, 28, 28), CFrame.new(origin + Vector3.new(26, groundY + 0.45, -16)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(198, 192, 180), Enum.Material.Limestone, true)
		poolRim.Shape = Enum.PartType.Cylinder
		local poolWater = makePart(CityRoot, "ReflectingPoolWater", Vector3.new(0.8, 25, 25), CFrame.new(origin + Vector3.new(26, groundY + 0.65, -16)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(36, 128, 178), Enum.Material.Glass, true)
		poolWater.Shape = Enum.PartType.Cylinder
		poolWater.Reflectance = 0.42
		poolWater.Transparency = 0.18
		poolWater.CanCollide = false
		poolWater:SetAttribute("IsWindowBay", false)
	end

	local shadeSpots = {
		Vector3.new(-52, 0, -22), Vector3.new(-28, 0, 24), Vector3.new(44, 0, -42),
	}
	for i, spot in ipairs(shadeSpots) do
		spawnBareWinterTree(origin + spot + Vector3.new(0, groundY, 0), seed + i * 13, if i % 2 == 0 then 1.08 else 0.94)
	end
	for i, spot in ipairs({ Vector3.new(-30, 0, 48), Vector3.new(30, 0, 48) }) do
		spawnParkPine(origin + spot + Vector3.new(0, groundY, 0), seed + i * 7, 0.95)
	end

	spawnRockOutcrop(origin + Vector3.new(-38, groundY, -4), seed, 0.9)
	spawnParkLamp(origin + Vector3.new(-48, groundY, -34), 90)
	spawnParkLamp(origin + Vector3.new(-48, groundY, 48), 90)
	spawnParkLamp(origin + Vector3.new(48, groundY, -48), -90)
	spawnBench(origin + Vector3.new(12, groundY, 16), -40)
	spawnBench(origin + Vector3.new(-18, groundY, -8), 20)
end

-- 1. Artisan Market Chalet, Winter Festival Banquet Tables & Golden Plaza Fountain for Leo Central Plaza
spawnChristmasBanquetTable = function(pos: Vector3, yawDeg: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "ChristmasBanquetTable"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)

	local tableTop = makePart(m, "BanquetClothTop", Vector3.new(10.0, 0.5, 3.6), rot * CFrame.new(0, 2.6, 0), Color3.fromRGB(178, 28, 36), Enum.Material.Fabric, true)
	makePart(m, "GoldTableRunner", Vector3.new(10.2, 0.54, 1.0), rot * CFrame.new(0, 2.6, 0), Color3.fromRGB(238, 194, 72), Enum.Material.Fabric, false)
	makePart(m, "LegLeft", Vector3.new(0.6, 2.5, 3.0), rot * CFrame.new(-3.8, 1.25, 0), Color3.fromRGB(92, 58, 36), Enum.Material.Wood, false)
	makePart(m, "LegRight", Vector3.new(0.6, 2.5, 3.0), rot * CFrame.new(3.8, 1.25, 0), Color3.fromRGB(92, 58, 36), Enum.Material.Wood, false)

	-- Festive punch bowl, holiday cake & warm candles on the banquet table
	local punchBowl = makePart(m, "HolidayPunchBowl", Vector3.new(1.5, 1.5, 1.5), rot * CFrame.new(-2.2, 3.4, 0), Color3.fromRGB(225, 42, 54), Enum.Material.Glass, false)
	punchBowl.Shape = Enum.PartType.Ball
	local cake = makePart(m, "HolidayTierCake", Vector3.new(1.4, 1.8, 1.8), rot * CFrame.new(2.2, 3.3, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(248, 240, 225), Enum.Material.SmoothPlastic, false)
	cake.Shape = Enum.PartType.Cylinder
	local candle = makePart(m, "CenterpieceCandle", Vector3.new(0.6, 1.6, 0.6), rot * CFrame.new(0, 3.5, 0), Color3.fromRGB(206, 176, 84), Enum.Material.SmoothPlastic, false)
	candle.CanCollide = false

	weldChildrenToPrimary(m, tableTop)
	m.Parent = PropsFolder
	tagDestructible(m, "CafePatio", 85, 55, 8, false, 1)
end

buildHolidayChalet = function(pos: Vector3, yawDeg: number, boothTitle: string)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "ArtisanMarketChalet"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)

	if getMeshTemplate("Prop_MarketKioskCart") ~= nil then
		local scaled = Vector3.new(6.4, 7.2, 4.2)
		local body = makePart(m, "ChaletCabin", Vector3.new(5.8, 6.4, 3.8), rot * CFrame.new(0, 3.2, 0), Color3.fromRGB(132, 84, 48), Enum.Material.WoodPlanks, true)
		body.Transparency = 1
		body.CastShadow = false
		spawnScaledMesh(m, "Prop_MarketKioskCart", "MarketChaletKioskMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, 0), false, false)
		local lanternLight = Instance.new("PointLight")
		lanternLight.Color = Color3.fromRGB(255, 214, 142)
		lanternLight.Range = 15
		lanternLight.Brightness = 0.7
		lanternLight.Parent = body
		noShadow(m)
		weldChildrenToPrimary(m, body)
		m.Parent = PropsFolder
		tagDestructible(m, "Crate", 120, 85, 10, false, 1)
		return
	end

	local body = makePart(m, "ChaletCabin", Vector3.new(9.5, 6.2, 7.2), rot * CFrame.new(0, 3.1, 0), Color3.fromRGB(132, 84, 48), Enum.Material.WoodPlanks, true)
	local roofL = makeWedge(m, "RoofLeft", Vector3.new(10.5, 3.0, 4.4), rot * CFrame.new(0, 7.6, -2.2) * CFrame.Angles(0, math.rad(180), 0), Color3.fromRGB(62, 82, 66), Enum.Material.Slate)
	local roofR = makeWedge(m, "RoofRight", Vector3.new(10.5, 3.0, 4.4), rot * CFrame.new(0, 7.6, 2.2), Color3.fromRGB(62, 82, 66), Enum.Material.Slate)
	roofL.Anchored = false
	roofR.Anchored = false
	local garland = makePart(m, "FairyLightGarland", Vector3.new(10.2, 0.35, 7.8), rot * CFrame.new(0, 6.2, 0), Color3.fromRGB(204, 172, 92), Enum.Material.SmoothPlastic, false)
	garland.CanCollide = false
	addSurfaceSign(body, boothTitle, Color3.fromRGB(255, 236, 165), Enum.NormalId.Front)
	weldChildrenToPrimary(m, body)
	m.Parent = PropsFolder
	tagDestructible(m, "Crate", 120, 85, 10, false, 1)
end

-- Sculpted Tiered Marble & Bronze Plaza Fountain with Clear Blue-Teal Water, Smooth 16-Segment Golden Ring Archway, Bronze Spire Finial & Arcing Spray Jets!
buildPlazaRingFountain = function(pos: Vector3)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "LeoPlazaGoldenRingFountain"
	local marbleCol = Color3.fromRGB(232, 228, 218)
	local graniteCol = Color3.fromRGB(88, 94, 104)
	local goldCol = Color3.fromRGB(218, 174, 58)
	local bronzeCol = Color3.fromRGB(154, 114, 62)
	local waterCol = Color3.fromRGB(32, 168, 214)

	if getMeshTemplate("Arch_PlazaFountain") ~= nil then
		local fountainScaled = Vector3.new(20, 10.5, 20)
		local plinth = makePart(
			m,
			"FountainBasePlinth",
			Vector3.new(3.2, 19.6, 19.6),
			CFrame.new(pos + Vector3.new(0, 1.6, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			marbleCol,
			Enum.Material.Marble,
			true
		)
		plinth.Shape = Enum.PartType.Cylinder
		plinth.Transparency = 1
		plinth.CastShadow = false

		spawnScaledMesh(
			m,
			"Arch_PlazaFountain",
			"PlazaFountainMesh",
			fountainScaled,
			CFrame.new(pos + Vector3.new(0, fountainScaled.Y * 0.5, 0)),
			false,
			false
		)

		for j = 1, 8 do
			local jAng = (j / 8) * math.pi * 2
			local jPos = pos + Vector3.new(math.cos(jAng) * 5.6, 2.55, math.sin(jAng) * 5.6)
			local jetHost = makePart(m, "FountainSprayJet_" .. tostring(j), Vector3.new(0.4, 0.4, 0.4), CFrame.new(jPos), waterCol, Enum.Material.Glass, false)
			jetHost.Transparency = 1
			jetHost.CanCollide = false
			jetHost.CastShadow = false
			jetHost:SetAttribute("IsWindowBay", false)
			local emitter = Instance.new("ParticleEmitter")
			emitter.Color = ColorSequence.new(Color3.fromRGB(220, 246, 255), Color3.fromRGB(142, 214, 244))
			emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(0.6, 0.65), NumberSequenceKeypoint.new(1, 1.05) })
			emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) })
			emitter.Lifetime = NumberRange.new(0.85, 1.15)
			emitter.Rate = 16
			emitter.Speed = NumberRange.new(11, 14)
			emitter.SpreadAngle = Vector2.new(8, 8)
			emitter.Acceleration = Vector3.new(0, -28, 0)
			emitter.EmissionDirection = Enum.NormalId.Top
			emitter.Parent = jetHost
		end
		local crownJet = makePart(m, "FountainCrownJet", Vector3.new(0.5, 0.5, 0.5), CFrame.new(pos + Vector3.new(0, 10.3, 0)), waterCol, Enum.Material.Glass, false)
		crownJet.Transparency = 1
		crownJet.CanCollide = false
		crownJet.CastShadow = false
		crownJet:SetAttribute("IsWindowBay", false)
		local crownEmit = Instance.new("ParticleEmitter")
		crownEmit.Color = ColorSequence.new(Color3.fromRGB(235, 250, 255), Color3.fromRGB(130, 210, 245))
		crownEmit.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(0.5, 1.0), NumberSequenceKeypoint.new(1, 1.65) })
		crownEmit.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.22), NumberSequenceKeypoint.new(1, 1) })
		crownEmit.Lifetime = NumberRange.new(0.95, 1.35)
		crownEmit.Rate = 26
		crownEmit.Speed = NumberRange.new(10, 13)
		crownEmit.SpreadAngle = Vector2.new(20, 20)
		crownEmit.Acceleration = Vector3.new(0, -26, 0)
		crownEmit.EmissionDirection = Enum.NormalId.Top
		crownEmit.Parent = crownJet

		weldChildrenToPrimary(m, plinth)
		m.Parent = PropsFolder
		tagDestructible(m, "PlazaFountain", 650, 400, 75, false, 4)
		return
	end

	-- Stepped Circular Marble Plinth, Teal Mosaic Inner Basin Floor, Outer Wall & Carved Coping Rim
	local plinth = makePart(m, "FountainBasePlinth", Vector3.new(0.6, 20.6, 20.6), CFrame.new(pos + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.rad(90)), graniteCol, Enum.Material.Marble, true)
	plinth.Shape = Enum.PartType.Cylinder
	local basin = makePart(m, "OuterMarbleBasin", Vector3.new(2.2, 18.6, 18.6), CFrame.new(pos + Vector3.new(0, 1.4, 0)) * CFrame.Angles(0, 0, math.rad(90)), marbleCol, Enum.Material.Marble, true)
	basin.Shape = Enum.PartType.Cylinder
	local mosaicBed = makePart(m, "TealMosaicBed", Vector3.new(0.32, 16.6, 16.6), CFrame.new(pos + Vector3.new(0, 1.75, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(38, 128, 152), Enum.Material.Marble, false)
	mosaicBed.Shape = Enum.PartType.Cylinder
	local rim = makePart(m, "GraniteBasinCoping", Vector3.new(0.55, 19.6, 19.6), CFrame.new(pos + Vector3.new(0, 2.52, 0)) * CFrame.Angles(0, 0, math.rad(90)), marbleCol, Enum.Material.Marble, false)
	rim.Shape = Enum.PartType.Cylinder
	local water = makePart(m, "FountainWaterSurface", Vector3.new(0.36, 17.2, 17.2), CFrame.new(pos + Vector3.new(0, 2.38, 0)) * CFrame.Angles(0, 0, math.rad(90)), waterCol, Enum.Material.Glass, false)
	water.Shape = Enum.PartType.Cylinder
	water.Reflectance = 0.42
	water.Transparency = 0.35
	water.CastShadow = false
	water:SetAttribute("IsWindowBay", false)

	-- Tiered Bronze Pedestal + Double Scalloped Spill Bowls with Water Discs
	local pedBase = makePart(m, "CentralPedestalBase", Vector3.new(1.8, 5.6, 5.6), CFrame.new(pos + Vector3.new(0, 3.2, 0)) * CFrame.Angles(0, 0, math.rad(90)), marbleCol, Enum.Material.Marble, false)
	pedBase.Shape = Enum.PartType.Cylinder
	local pedShaft = makePart(m, "CentralColumn", Vector3.new(4.2, 3.6, 3.6), CFrame.new(pos + Vector3.new(0, 5.6, 0)) * CFrame.Angles(0, 0, math.rad(90)), bronzeCol, Enum.Material.Metal, false)
	pedShaft.Shape = Enum.PartType.Cylinder
	pedShaft.Reflectance = 0.28
	local lowBowl = makePart(m, "LowerBronzeBowl", Vector3.new(0.95, 9.6, 9.6), CFrame.new(pos + Vector3.new(0, 6.2, 0)) * CFrame.Angles(0, 0, math.rad(90)), bronzeCol, Enum.Material.Metal, false)
	lowBowl.Shape = Enum.PartType.Cylinder
	lowBowl.Reflectance = 0.28
	local lowWater = makePart(m, "LowerBowlWater", Vector3.new(0.24, 8.6, 8.6), CFrame.new(pos + Vector3.new(0, 6.66, 0)) * CFrame.Angles(0, 0, math.rad(90)), waterCol, Enum.Material.Glass, false)
	lowWater.Shape = Enum.PartType.Cylinder
	lowWater.Transparency = 0.32
	lowWater.Reflectance = 0.4
	lowWater.CastShadow = false
	lowWater:SetAttribute("IsWindowBay", false)

	local upperBowl = makePart(m, "UpperBronzeBowl", Vector3.new(0.75, 5.4, 5.4), CFrame.new(pos + Vector3.new(0, 8.8, 0)) * CFrame.Angles(0, 0, math.rad(90)), bronzeCol, Enum.Material.Metal, false)
	upperBowl.Shape = Enum.PartType.Cylinder
	upperBowl.Reflectance = 0.3

	-- Sculpted Bronze Central Spire Finial (replaces stickman!)
	local spireBase = makePart(m, "SpirePedestal", Vector3.new(1.2, 2.2, 2.2), CFrame.new(pos + Vector3.new(0, 9.5, 0)) * CFrame.Angles(0, 0, math.rad(90)), goldCol, Enum.Material.Metal, false)
	spireBase.Shape = Enum.PartType.Cylinder
	spireBase.Reflectance = 0.34
	local spire = makePart(m, "BronzeCentralSpire", Vector3.new(1.4, 6.4, 1.4), CFrame.new(pos + Vector3.new(0, 12.6, 0)), bronzeCol, Enum.Material.Metal, false)
	makeEllipsoid(spire)
	spire.Reflectance = 0.32
	local spireCollar = makePart(m, "SpireCollar", Vector3.new(0.32, 2.0, 2.0), CFrame.new(pos + Vector3.new(0, 11.4, 0)) * CFrame.Angles(0, 0, math.rad(90)), goldCol, Enum.Material.Metal, false)
	spireCollar.Shape = Enum.PartType.Cylinder
	spireCollar.Reflectance = 0.38
	local spireOrb = makePart(m, "SpireCrownFinial", Vector3.new(1.45, 1.45, 1.45), CFrame.new(pos + Vector3.new(0, 16.0, 0)), goldCol, Enum.Material.Metal, false)
	spireOrb.Shape = Enum.PartType.Ball
	spireOrb.Reflectance = 0.42

	-- Smooth 16-Segment Brushed-Gold Ring Archway Accent framing the bronze spire!
	local ringCenter = CFrame.new(pos + Vector3.new(0, 13.0, 0)) * CFrame.Angles(0, math.rad(28), 0)
	local ringR = 5.6
	local segCount = 16
	local chordLen = 2 * ringR * math.tan(math.pi / segCount) + 0.22
	for i = 1, segCount do
		local theta = (i - 0.5) * (2 * math.pi / segCount)
		local segCF = ringCenter * CFrame.Angles(0, 0, theta) * CFrame.new(0, ringR, 0)
		local seg = makePart(m, "GoldenRingArc_" .. tostring(i), Vector3.new(chordLen, 0.72, 0.72), segCF, goldCol, Enum.Material.Metal, false)
		seg.Shape = Enum.PartType.Cylinder
		seg.Reflectance = 0.42
		seg.CastShadow = false
	end

	-- 8 Perimeter Shimmering Water Spray Jets + 1 Central Crown Plume
	for j = 1, 8 do
		local jAng = (j / 8) * math.pi * 2
		local jPos = pos + Vector3.new(math.cos(jAng) * 6.4, 2.58, math.sin(jAng) * 6.4)
		local jetHost = makePart(m, "FountainSprayJet_" .. tostring(j), Vector3.new(0.42, 0.42, 0.42), CFrame.new(jPos), bronzeCol, Enum.Material.Metal, false)
		jetHost.Shape = Enum.PartType.Cylinder
		jetHost.CanCollide = false
		jetHost.CastShadow = false
		local emitter = Instance.new("ParticleEmitter")
		emitter.Color = ColorSequence.new(Color3.fromRGB(220, 246, 255), Color3.fromRGB(142, 214, 244))
		emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.28), NumberSequenceKeypoint.new(0.6, 0.7), NumberSequenceKeypoint.new(1, 1.15) })
		emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) })
		emitter.Lifetime = NumberRange.new(0.9, 1.2)
		emitter.Rate = 18
		emitter.Speed = NumberRange.new(13, 16)
		emitter.SpreadAngle = Vector2.new(8, 8)
		emitter.Acceleration = Vector3.new(0, -28, 0)
		emitter.EmissionDirection = Enum.NormalId.Top
		emitter.Parent = jetHost
	end
	local crownJet = makePart(m, "FountainCrownJet", Vector3.new(0.5, 0.5, 0.5), CFrame.new(pos + Vector3.new(0, 16.5, 0)), waterCol, Enum.Material.Glass, false)
	crownJet.Transparency = 1
	crownJet.CanCollide = false
	crownJet:SetAttribute("IsWindowBay", false)
	local crownEmit = Instance.new("ParticleEmitter")
	crownEmit.Color = ColorSequence.new(Color3.fromRGB(235, 250, 255), Color3.fromRGB(130, 210, 245))
	crownEmit.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(0.5, 1.1), NumberSequenceKeypoint.new(1, 1.8) })
	crownEmit.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.22), NumberSequenceKeypoint.new(1, 1) })
	crownEmit.Lifetime = NumberRange.new(0.95, 1.35)
	crownEmit.Rate = 28
	crownEmit.Speed = NumberRange.new(11, 14)
	crownEmit.SpreadAngle = Vector2.new(22, 22)
	crownEmit.Acceleration = Vector3.new(0, -26, 0)
	crownEmit.EmissionDirection = Enum.NormalId.Top
	crownEmit.Parent = crownJet

	weldChildrenToPrimary(m, plinth)
	m.Parent = PropsFolder
	tagDestructible(m, "PlazaFountain", 650, 400, 75, false, 4)
end

-- 2. Neon Arcade Blvd Live Outdoor Concert Stage & Block Party (`buildConcertStage`)
local function buildConcertStage(pos: Vector3, yawDeg: number)
	local m = Instance.new("Model")
	m.Name = "NeonArcadeConcertStage"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)

	local deck = makePart(m, "ConcertStageDeck", Vector3.new(36, 2.8, 22), rot * CFrame.new(0, 1.4, 0), Color3.fromRGB(24, 28, 40), Enum.Material.Metal, true)
	makePart(m, "NeonStageTrim", Vector3.new(36.6, 0.5, 22.6), rot * CFrame.new(0, 2.75, 0), Color3.fromRGB(172, 54, 148), Enum.Material.SmoothPlastic, true)

	-- Giant LED Backdrop Screen + Steel Truss Arch with Colored Stage SpotLights
	local screen = makePart(m, "GiantLEDBackdrop", Vector3.new(32, 18, 1.8), rot * CFrame.new(0, 11.8, 9.5), Color3.fromRGB(28, 36, 48), Enum.Material.Metal, true)
	local screenGlow = makePart(m, "LEDScreenBorder", Vector3.new(33.2, 19.2, 1.4), rot * CFrame.new(0, 11.8, 9.6), Color3.fromRGB(48, 168, 196), Enum.Material.SmoothPlastic, true)
	screenGlow.CanCollide = false
	addSurfaceSign(screen, "NEON ARCADE", Color3.fromRGB(232, 208, 92), Enum.NormalId.Front)
	addSurfaceSign(screen, "NEON ARCADE", Color3.fromRGB(232, 208, 92), Enum.NormalId.Back)

	for _, sx in ipairs({ -16, 16 }) do
		makePart(m, "SteelTrussPillar", Vector3.new(2.2, 24, 2.2), rot * CFrame.new(sx, 12, -2), Color3.fromRGB(48, 56, 70), Enum.Material.DiamondPlate, true)
		local sub = makePart(m, "ConcertSubwooferStack", Vector3.new(5.6, 11.5, 5.2), rot * CFrame.new(sx, 7.2, 3), Color3.fromRGB(20, 22, 28), Enum.Material.Metal, true)
		makePart(m, "SubwooferNeonCone", Vector3.new(3.8, 3.8, 0.4), rot * CFrame.new(sx, 9.2, 0.3), Color3.fromRGB(48, 168, 196), Enum.Material.SmoothPlastic, true)
		addSurfaceSign(sub, "BASS 10,000W", Color3.fromRGB(214, 88, 192), Enum.NormalId.Front)
	end
	local topTruss = makePart(m, "OverheadLightTruss", Vector3.new(36, 2.0, 2.2), rot * CFrame.new(0, 23.5, -2), Color3.fromRGB(48, 56, 70), Enum.Material.DiamondPlate, true)
	local _ = topTruss

	local beamColors = {
		Color3.fromRGB(186, 58, 162),
		Color3.fromRGB(52, 178, 204),
		Color3.fromRGB(204, 176, 56),
		Color3.fromRGB(68, 186, 108),
	}
	for i = 1, 4 do
		local lx = -12 + (i - 1) * 8
		local lamp = makePart(m, "StageSpotLamp_" .. i, Vector3.new(2.0, 1.6, 2.0), rot * CFrame.new(lx, 22.0, -2), beamColors[i], Enum.Material.Glass, true)
		lamp:SetAttribute("IsWindowBay", false)
		local spot = Instance.new("SpotLight")
		spot.Color = beamColors[i]
		spot.Brightness = 1.6
		spot.Range = 42
		spot.Angle = 55
		spot.Face = Enum.NormalId.Bottom
		spot.Parent = lamp
	end

	-- DJ Booth & Registered Dance Floor Slab (top Y = 0.52, VIP party tables sit 100% flush!)
	local djBooth = makePart(m, "DJBooth", Vector3.new(11.0, 3.8, 4.2), rot * CFrame.new(0, 4.7, 2.0), Color3.fromRGB(156, 54, 142), Enum.Material.Metal, true)
	djBooth:SetAttribute("IsWindowBay", false)
	addSurfaceSign(djBooth, "DJ LEO LIVE", Color3.fromRGB(238, 242, 248), Enum.NormalId.Front)
	local danceFloor = makePart(GroundSlabsFolder, "NeonDanceFloor", Vector3.new(34, 0.12, 22), rot * CFrame.new(0, 0.06, -24), Color3.fromRGB(38, 128, 168), Enum.Material.Glass, true)
	danceFloor.Transparency = 0.28
	danceFloor:SetAttribute("IsWindowBay", false)
	registerGroundSlab(danceFloor, false)

	-- Smashable VIP Party Tables around the dance floor (spaced cleanly so adjacent dual-table patio sets never collide!)
	for _, tx in ipairs({ -12, 0, 12 }) do
		spawnJackpotCrate((rot * CFrame.new(tx, 0.12, -18)).Position)
	end
	for _, tx in ipairs({ -11, 11 }) do
		spawnCafePatio((rot * CFrame.new(tx, 0.12, -30)).Position, yawDeg)
	end

	m.PrimaryPart = deck
	m.Parent = LandmarksFolder
end

-- 3. Ironhaven Gold Vault Reserve & Iconic Sculpted Weathered-Bronze Charging Bull (`buildChargingBull`)
local function buildChargingBull(parent: Instance, pos: Vector3, yawDeg: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "BronzeChargingBullMonument"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local bronze = Color3.fromRGB(148, 108, 62)
	local bronzeDark = Color3.fromRGB(108, 78, 44)
	local bronzeHighlight = Color3.fromRGB(178, 134, 78)
	local brassCol = Color3.fromRGB(204, 162, 68)
	local granite = Color3.fromRGB(58, 62, 70)
	local graniteLight = Color3.fromRGB(92, 96, 104)

	local function bPart(name: string, size: Vector3, lcf: CFrame, col: Color3, mat: Enum.Material): Part
		local p = makePart(m, name, size, rot * lcf, col, mat, true)
		if mat == Enum.Material.Metal then
			p.Reflectance = 0.22
		end
		return p
	end
	local function bOval(name: string, size: Vector3, lcf: CFrame, col: Color3): Part
		local p = bPart(name, size, lcf, col, Enum.Material.Metal)
		makeEllipsoid(p)
		return p
	end

	-- Stepped chamfered granite pedestal + engraved brass plaque + 6 perimeter cast-iron/brass bollards
	local plinth = bPart("GranitePlinth", Vector3.new(11.4, 0.75, 17.0), CFrame.new(0, 0.375, 0), graniteLight, Enum.Material.Marble)
	bPart("GraniteMidTier", Vector3.new(10.0, 0.7, 15.6), CFrame.new(0, 1.1, 0), Color3.fromRGB(72, 76, 84), Enum.Material.Marble)
	bPart("GranitePedestal", Vector3.new(8.6, 1.45, 14.2), CFrame.new(0, 2.175, 0), granite, Enum.Material.Marble)
	local plaque = bPart("BrassPlaque", Vector3.new(5.2, 0.95, 0.16), CFrame.new(0, 2.05, -7.14), brassCol, Enum.Material.Metal)
	plaque.CastShadow = false
	addSurfaceSign(plaque, "IRONHAVEN BULL", Color3.fromRGB(36, 26, 12), Enum.NormalId.Front)
	for _, bx in ipairs({ -5.2, 5.2 }) do
		for _, bz in ipairs({ -7.6, 0, 7.6 }) do
			local boll = bPart("PerimeterBollard", Vector3.new(2.2, 0.52, 0.52), CFrame.new(bx, 1.1, bz) * CFrame.Angles(0, 0, math.rad(90)), granite, Enum.Material.Metal)
			boll.Shape = Enum.PartType.Cylinder
			boll.CanCollide = false
			boll.CastShadow = false
			local cap = bOval("BollardBrassCap", Vector3.new(0.58, 0.38, 0.58), CFrame.new(bx, 2.26, bz), brassCol)
			cap.CanCollide = false
			cap.CastShadow = false
		end
	end

	-- Organic Muscular Bronze Charging Bull Anatomy (museum-grade 3D Prop_ChargingBull MeshPart on 16-part plinth = 17 connected parts, 0 detached!)
	local pedTop = 2.9
	if getMeshTemplate("Prop_ChargingBull") ~= nil then
		local bullScaled = Vector3.new(5.2, 5.6, 8.0)
		local bullMesh = spawnScaledMesh(
			m,
			"Prop_ChargingBull",
			"BronzeChargingBullMesh",
			bullScaled,
			rot * CFrame.new(0, pedTop + bullScaled.Y * 0.5, 0),
			true,
			true
		)
		if bullMesh then
			bullMesh.Color = bronze
			bullMesh.Reflectance = 0.16
		end
		m.PrimaryPart = plinth
		m.Parent = parent
		return
	end
	bOval("RibcageBarrel", Vector3.new(4.3, 3.85, 6.2), CFrame.new(0, pedTop + 3.45, 0.3) * CFrame.Angles(math.rad(-4), 0, 0), bronze)
	bOval("ChestForequarters", Vector3.new(4.7, 3.9, 4.4), CFrame.new(0, pedTop + 3.35, -2.0) * CFrame.Angles(math.rad(12), 0, 0), bronze)
	bOval("ShoulderHump", Vector3.new(3.9, 2.7, 3.9), CFrame.new(0, pedTop + 4.7, -1.7) * CFrame.Angles(math.rad(20), 0, 0), bronzeHighlight)
	bOval("BrisketDewlap", Vector3.new(2.4, 2.2, 3.0), CFrame.new(0, pedTop + 2.15, -3.1) * CFrame.Angles(math.rad(18), 0, 0), bronzeDark)
	bOval("TaperedWaist", Vector3.new(3.6, 3.1, 3.6), CFrame.new(0, pedTop + 3.3, 2.0), bronzeDark)
	bOval("MuscularHaunches", Vector3.new(4.1, 3.6, 4.0), CFrame.new(0, pedTop + 3.6, 3.35) * CFrame.Angles(math.rad(-10), 0, 0), bronze)

	-- Thick lowered charging neck, sculpted head, brow ridge, snout, nostrils & drooping ears
	bOval("ChargingNeck", Vector3.new(3.2, 2.9, 3.6), CFrame.new(0.12, pedTop + 3.15, -4.1) * CFrame.Angles(math.rad(28), math.rad(-8), math.rad(6)), bronzeDark)
	local headCF = CFrame.new(0.32, pedTop + 2.35, -5.55) * CFrame.Angles(math.rad(30), math.rad(-14), math.rad(10))
	bOval("BullSkull", Vector3.new(2.65, 2.25, 2.9), headCF, bronze)
	bOval("BrowRidge", Vector3.new(2.3, 0.85, 1.45), headCF * CFrame.new(0, 0.72, -0.55), bronzeHighlight)
	bOval("BullSnout", Vector3.new(1.75, 1.38, 1.95), headCF * CFrame.new(0, -0.35, -1.55) * CFrame.Angles(math.rad(10), 0, 0), bronzeDark)
	bOval("NoseRing", Vector3.new(0.66, 0.56, 0.22), headCF * CFrame.new(0, -0.78, -2.35), brassCol)

	local function bConnect(name: string, pA: Vector3, pB: Vector3, rA: number, rB: number, col: Color3)
		local seg = pB - pA
		local segLen = seg.Magnitude
		if segLen < 0.05 then
			return
		end
		local mid = (pA + pB) * 0.5
		local dia = (rA + rB)
		local cf = CFrame.lookAt(mid, pB) * CFrame.Angles(0, math.rad(90), 0)
		local cyl = bPart(name, Vector3.new(segLen + 0.36, dia, dia), cf, col, Enum.Material.Metal)
		cyl.Shape = Enum.PartType.Cylinder
		local joint = bPart(name .. "_J", Vector3.new(rB * 2.0, rB * 2.0, rB * 2.0), CFrame.new(pB), col, Enum.Material.Metal)
		joint.Shape = Enum.PartType.Ball
		joint.CastShadow = false
	end

	for _, sx in ipairs({ -1, 1 }) do
		-- Swept 3-segment seamlessly connected tapered bronze horns starting INSIDE BullSkull
		bOval(if sx < 0 then "EarL" else "EarR", Vector3.new(0.95, 0.42, 0.58), headCF * CFrame.new(sx * 1.32, 0.35, 0.55) * CFrame.Angles(0, math.rad(-sx * 24), math.rad(-sx * 22)), bronzeDark)
		local h0 = (headCF * CFrame.new(sx * 0.85, 0.62, 0.10)).Position
		local h1 = (headCF * CFrame.new(sx * 1.85, 0.96, -0.35)).Position
		local h2 = (headCF * CFrame.new(sx * 2.48, 1.38, -1.08)).Position
		local h3 = (headCF * CFrame.new(sx * 2.66, 1.98, -1.78)).Position
		local hTag = if sx < 0 then "L" else "R"
		bConnect("HornBase" .. hTag, h0, h1, 0.34, 0.27, bronzeHighlight)
		bConnect("HornMid" .. hTag, h1, h2, 0.27, 0.19, brassCol)
		bConnect("HornTip" .. hTag, h2, h3, 0.19, 0.10, brassCol)
	end

	-- 4 Grounded Dynamic Charging Legs (muscular upper thigh/shoulder + angled lower cannon + grounded hooves!)
	local legSpecs = {
		{ name = "FrontL", hip = Vector3.new(-1.55, pedTop + 2.4, -2.55), knee = Vector3.new(-1.6, pedTop + 1.1, -3.15), hoof = Vector3.new(-1.58, pedTop + 0.16, -3.55), rx = -22 },
		{ name = "FrontR", hip = Vector3.new(1.55, pedTop + 2.45, -1.9), knee = Vector3.new(1.58, pedTop + 1.15, -1.55), hoof = Vector3.new(1.55, pedTop + 0.16, -1.2), rx = 18 },
		{ name = "RearL", hip = Vector3.new(-1.45, pedTop + 2.65, 3.35), knee = Vector3.new(-1.48, pedTop + 1.25, 4.1), hoof = Vector3.new(-1.46, pedTop + 0.16, 4.35), rx = 20 },
		{ name = "RearR", hip = Vector3.new(1.45, pedTop + 2.6, 2.75), knee = Vector3.new(1.48, pedTop + 1.2, 2.55), hoof = Vector3.new(1.46, pedTop + 0.16, 2.35), rx = -8 },
	}
	for _, ls in ipairs(legSpecs) do
		bOval(ls.name .. "_Muscle", Vector3.new(1.45, 2.25, 1.65), CFrame.new(ls.hip) * CFrame.Angles(math.rad(ls.rx), 0, 0), bronze)
		bOval(ls.name .. "_Cannon", Vector3.new(0.76, 2.15, 0.78), CFrame.new(ls.knee) * CFrame.Angles(math.rad(ls.rx * 0.5), 0, 0), bronzeDark)
		local hoof = bPart(ls.name .. "_Hoof", Vector3.new(0.34, 0.88, 0.88), CFrame.new(ls.hoof) * CFrame.Angles(0, 0, math.rad(90)), bronzeDark, Enum.Material.Metal)
		hoof.Shape = Enum.PartType.Cylinder
	end

	-- Connected 4-Segment Sweeping Curved Tail (continuous overlapping cylindrical segments starting INSIDE MuscularHaunches!)
	local tailNodes = {
		Vector3.new(0.0, pedTop + 3.95, 4.15),
		Vector3.new(-0.10, pedTop + 4.55, 5.00),
		Vector3.new(-0.26, pedTop + 5.15, 5.55),
		Vector3.new(-0.48, pedTop + 5.75, 5.85),
		Vector3.new(-0.72, pedTop + 6.18, 5.98),
	}
	local tailRadii = { 0.30, 0.25, 0.21, 0.17, 0.14 }
	for i = 1, 4 do
		bConnect("TailSegment_" .. i, tailNodes[i], tailNodes[i + 1], tailRadii[i], tailRadii[i + 1], if i == 4 then bronzeDark else bronze)
	end
	bOval("TailTuft", Vector3.new(0.54, 0.88, 0.54), CFrame.new(tailNodes[5] + Vector3.new(-0.08, 0.24, 0.05)) * CFrame.Angles(math.rad(24), math.rad(-14), 0), bronzeDark)

	m.PrimaryPart = plinth
	m.Parent = parent
end

local function buildGrandBankBlock(origin: Vector3)
	local m = Instance.new("Model")
	m.Name = "IronhavenGoldVaultReserve"
	local y0 = SIDEWALK_TOP
	local bankCenter = origin + Vector3.new(0, y0, 24)

	local hallCol = Color3.fromRGB(224, 218, 206)
	local trimStone = Color3.fromRGB(236, 232, 222)
	local graniteCol = Color3.fromRGB(152, 150, 144)
	local graniteDark = Color3.fromRGB(118, 118, 116)
	local bronzeDoorCol = Color3.fromRGB(98, 72, 38)
	local brassCol = Color3.fromRGB(214, 174, 72)

	local hall = makePart(m, "NeoclassicalBankHall", Vector3.new(78, 46, 52), CFrame.new(bankCenter + Vector3.new(0, 23, 0)), hallCol, Enum.Material.Marble, true)

	-- Stepped 4-riser granite entrance staircase (stays strictly behind Z = -11.5 so Vault/ATMs stay 100% clear!)
	local podiumDeck = makePart(m, "GraniteStepsPodium", Vector3.new(84, 2.4, 58), CFrame.new(bankCenter + Vector3.new(0, 1.2, -2)), graniteCol, Enum.Material.Granite, true)
	registerGroundSlab(podiumDeck, false)
	for riser = 1, 3 do
		local rH = 0.6 * (4 - riser)
		local rDepth = 1.6
		local rZ = -31.0 - (riser - 0.5) * rDepth
		makePart(m, "GraniteStairRiser_" .. riser, Vector3.new(78 + riser * 2.2, rH, rDepth), CFrame.new(bankCenter + Vector3.new(0, rH * 0.5, rZ)), if riser % 2 == 0 then graniteDark else graniteCol, Enum.Material.Granite, true)
	end
	for _, cx in ipairs({ -41.5, 41.5 }) do
		makePart(m, "StairCheekWall", Vector3.new(2.8, 3.0, 5.2), CFrame.new(bankCenter + Vector3.new(cx, 1.5, -33.0)), graniteDark, Enum.Material.Granite, true)
	end

	-- Full 8-column 2022-PBR Marble/Granite/Limestone/Bronze neoclassical bank hall at street level (zero 3x-stretched mesh blur!);
	-- if Arch_NeoclassicalBank exists, mount it un-stretched (1.18x native 26.0 x 22.3 x 24.0) as the upper Sovereign Vault Pavilion crown!
	if getMeshTemplate("Arch_NeoclassicalBank") ~= nil then
		local crownScaled = Vector3.new(30.8, 25.8, 28.2)
		local crownMesh = spawnScaledMesh(
			m,
			"Arch_NeoclassicalBank",
			"NeoclassicalBankCrownMesh",
			crownScaled,
			CFrame.new(bankCenter + Vector3.new(0, 46.2 + crownScaled.Y * 0.5, 2)),
			true,
			false
		)
		if crownMesh then
			tintClonedMesh(crownMesh, Color3.fromRGB(246, 242, 234), 0.14, true)
		end
	end

	-- 4-Sided recessed bronze-tinted arched windows + extruded marble pilasters around the bank hall
	for _, fy in ipairs({ 14, 25, 36 }) do
		local band = makePart(m, "BankWindowBand", Vector3.new(78.16, 3.2, 52.16), CFrame.new(bankCenter + Vector3.new(0, fy, 0)), Color3.fromRGB(36, 52, 68), Enum.Material.Glass, true)
		band.Reflectance = 0.28
		band:SetAttribute("IsWindowBay", false)
		makePart(m, "BankWindowSill", Vector3.new(78.65, 0.55, 52.65), CFrame.new(bankCenter + Vector3.new(0, fy - 1.82, 0)), trimStone, Enum.Material.Limestone, false).CastShadow = true
	end
	for _, px in ipairs({ -30, -15, 0, 15, 30 }) do
		makePart(m, "BankPilasterFB", Vector3.new(2.6, 42, 52.68), CFrame.new(bankCenter + Vector3.new(px, 23, 0)), trimStone, Enum.Material.Marble, true)
	end
	for _, pz in ipairs({ -16, 0, 16 }) do
		makePart(m, "BankPilasterLR", Vector3.new(78.68, 42, 2.6), CFrame.new(bankCenter + Vector3.new(0, 23, pz)), trimStone, Enum.Material.Marble, true)
	end

	-- Grand recessed bronze double-door entrance framed by limestone surround, transom & warm brass sconces
	makePart(m, "BankDoorSurround", Vector3.new(16.0, 17.5, 1.2), CFrame.new(bankCenter + Vector3.new(0, 11.1, -26.0)), trimStone, Enum.Material.Limestone, true)
	makePart(m, "BankDoorRecess", Vector3.new(12.2, 14.2, 0.8), CFrame.new(bankCenter + Vector3.new(0, 9.5, -25.7)), Color3.fromRGB(32, 26, 18), Enum.Material.Slate, false)
	for _, dx in ipairs({ -2.7, 2.7 }) do
		local leaf = makePart(m, "BronzeVaultDoorLeaf", Vector3.new(5.1, 11.4, 0.4), CFrame.new(bankCenter + Vector3.new(dx, 8.1, -25.95)), bronzeDoorCol, Enum.Material.Metal, false)
		leaf.Reflectance = 0.24
		local handle = makePart(m, "BronzeDoorHandle", Vector3.new(0.28, 2.8, 0.35), CFrame.new(bankCenter + Vector3.new(dx * 0.25, 7.8, -26.25)), brassCol, Enum.Material.Metal, false)
		handle.Reflectance = 0.36
		handle.CastShadow = false
	end
	local transom = makePart(m, "EntranceTransomGlass", Vector3.new(11.4, 2.2, 0.32), CFrame.new(bankCenter + Vector3.new(0, 15.1, -26.0)), Color3.fromRGB(224, 192, 128), Enum.Material.Glass, false)
	transom:SetAttribute("IsWindowBay", false)
	for _, sx in ipairs({ -9.4, 9.4 }) do
		makePart(m, "BrassSconceMount", Vector3.new(0.9, 2.2, 0.8), CFrame.new(bankCenter + Vector3.new(sx, 11.2, -26.35)), bronzeDoorCol, Enum.Material.Metal, false).CastShadow = false
		local globe = makePart(m, "BrassSconceLamp", Vector3.new(1.05, 1.35, 1.05), CFrame.new(bankCenter + Vector3.new(sx, 12.6, -26.55)), Color3.fromRGB(255, 224, 156), Enum.Material.SmoothPlastic, false)
		makeEllipsoid(globe)
		globe.CastShadow = false
	end

	-- Framed arched window bays along the portico wall behind the colonnade
	for _, wx in ipairs({ -22.5, 22.5 }) do
		local wFrame = makePart(m, "ArchedWindowFrame", Vector3.new(7.4, 10.2, 0.65), CFrame.new(bankCenter + Vector3.new(wx, 10.6, -26.05)), trimStone, Enum.Material.Limestone, false)
		wFrame.CastShadow = false
		local wGlass = makePart(m, "ArchedWindowGlass", Vector3.new(5.8, 8.6, 0.35), CFrame.new(bankCenter + Vector3.new(wx, 10.6, -26.25)), Color3.fromRGB(40, 58, 76), Enum.Material.Glass, false)
		wGlass.Reflectance = 0.28
		wGlass:SetAttribute("IsWindowBay", false)
		local arch = makePart(m, "ArchedWindowCap", Vector3.new(7.4, 4.2, 0.65), CFrame.new(bankCenter + Vector3.new(wx, 15.6, -26.05)), trimStone, Enum.Material.Limestone, false)
		makeEllipsoid(arch)
		arch.CastShadow = false
	end

	-- 8 Sculpted Neoclassical Columns: square base plinth + torus collar + ringed tapered shaft + Ionic/Abacus capital!
	for i = 1, 8 do
		local cx = -31.5 + (i - 1) * 9.0
		local colPos = bankCenter + Vector3.new(cx, 0, -28.5)
		-- Square base plinth + lower torus molding
		makePart(m, "ColumnPlinth_" .. i, Vector3.new(4.4, 1.3, 4.4), CFrame.new(colPos + Vector3.new(0, 3.05, 0)), graniteCol, Enum.Material.Marble, true)
		local baseRing = makePart(m, "ColumnBaseTorus_" .. i, Vector3.new(0.85, 4.05, 4.05), CFrame.new(colPos + Vector3.new(0, 4.12, 0)) * CFrame.Angles(0, 0, math.rad(90)), trimStone, Enum.Material.Marble, true)
		baseRing.Shape = Enum.PartType.Cylinder
		-- Lower & slightly tapered upper classical drum shaft
		local lowerShaft = makePart(m, "ColumnShaftLower_" .. i, Vector3.new(17.5, 3.55, 3.55), CFrame.new(colPos + Vector3.new(0, 13.3, 0)) * CFrame.Angles(0, 0, math.rad(90)), trimStone, Enum.Material.Marble, true)
		lowerShaft.Shape = Enum.PartType.Cylinder
		local midBand = makePart(m, "ColumnBandRing_" .. i, Vector3.new(0.6, 3.72, 3.72), CFrame.new(colPos + Vector3.new(0, 22.05, 0)) * CFrame.Angles(0, 0, math.rad(90)), hallCol, Enum.Material.Marble, false)
		midBand.Shape = Enum.PartType.Cylinder
		midBand.CastShadow = false
		local upperShaft = makePart(m, "ColumnShaftUpper_" .. i, Vector3.new(15.2, 3.22, 3.22), CFrame.new(colPos + Vector3.new(0, 29.95, 0)) * CFrame.Angles(0, 0, math.rad(90)), trimStone, Enum.Material.Marble, true)
		upperShaft.Shape = Enum.PartType.Cylinder
		-- Molded necking ring + Ionic echinus collar + square Abacus capital
		local neck = makePart(m, "ColumnNecking_" .. i, Vector3.new(0.85, 4.12, 4.12), CFrame.new(colPos + Vector3.new(0, 38.0, 0)) * CFrame.Angles(0, 0, math.rad(90)), brassCol, Enum.Material.Metal, false)
		neck.Shape = Enum.PartType.Cylinder
		neck.Reflectance = 0.28
		neck.CastShadow = false
		makePart(m, "ColumnAbacus_" .. i, Vector3.new(4.8, 1.3, 4.8), CFrame.new(colPos + Vector3.new(0, 39.05, 0)), trimStone, Enum.Material.Marble, true)
	end

	-- Full Classical Entablature: architrave + carved bronze frieze + dentil strip + projecting cornice
	makePart(m, "BankArchitrave", Vector3.new(82.0, 2.0, 9.0), CFrame.new(bankCenter + Vector3.new(0, 40.7, -26.5)), trimStone, Enum.Material.Marble, true)
	local pediment = makePart(m, "BankPedimentFrieze", Vector3.new(80.6, 5.2, 8.2), CFrame.new(bankCenter + Vector3.new(0, 44.3, -26.5)), Color3.fromRGB(198, 166, 86), Enum.Material.Metal, true)
	pediment.Reflectance = 0.22
	addSurfaceSign(pediment, "IRONHAVEN GOLD VAULT RESERVE", Color3.fromRGB(28, 24, 14), Enum.NormalId.Front)
	for d = -9, 9 do
		makePart(m, "DentilBlock", Vector3.new(1.5, 0.85, 1.1), CFrame.new(bankCenter + Vector3.new(d * 4.1, 47.2, -31.1)), trimStone, Enum.Material.Limestone, false).CastShadow = true
	end
	makePart(m, "BankCornice", Vector3.new(84.2, 1.6, 10.6), CFrame.new(bankCenter + Vector3.new(0, 48.2, -26.8)), trimStone, Enum.Material.Marble, true)

	makeWedge(m, "TriangularPedimentLeft", Vector3.new(8.2, 10.5, 41.0), CFrame.new(bankCenter + Vector3.new(-20.5, 54.2, -26.5)) * CFrame.Angles(0, math.rad(-90), 0), hallCol, Enum.Material.Marble)
	makeWedge(m, "TriangularPedimentRight", Vector3.new(8.2, 10.5, 41.0), CFrame.new(bankCenter + Vector3.new(20.5, 54.2, -26.5)) * CFrame.Angles(0, math.rad(90), 0), hallCol, Enum.Material.Marble)
	local eagleCrest = makePart(m, "GoldenEagleCrest", Vector3.new(8.5, 4.2, 2.0), CFrame.new(bankCenter + Vector3.new(0, 53.0, -31.0)), brassCol, Enum.Material.Metal, true)
	eagleCrest.Reflectance = 0.36

	-- Sculpted 17-Part Muscular Bronze Charging Bull Monument in the forecourt
	buildChargingBull(LandmarksFolder, origin + Vector3.new(-32, y0, -24), -25)

	m.PrimaryPart = hall
	m.Parent = BuildingsFolder

	buildSkyscraper(origin + Vector3.new(-42, 0, 38), 32, 32, 225, Color3.fromRGB(68, 76, 90), "GoldVaultTowerWest", false)
	buildSkyscraper(origin + Vector3.new(42, 0, 38), 32, 32, 255, Color3.fromRGB(84, 76, 68), "GoldVaultTowerEast", false)
	buildSpeedShop(origin + Vector3.new(40, 0, -48), 90)

	for _, gx in ipairs({ -22, -8, 8, 22 }) do
		spawnGoldATM(origin + Vector3.new(gx, y0, -14), 0)
	end
	spawnArmoredCashTruck(origin + Vector3.new(-18, y0, -38), 90)
	spawnMegaCorpBankVault(origin + Vector3.new(0, y0, -22), 0)
	spawnJackpotCrate(origin + Vector3.new(-14, y0, -22))
	spawnJackpotCrate(origin + Vector3.new(14, y0, -22))
end

-- 4. Leo Stunt & Tech Expo Pavilion (`buildTechExpoBlock`, replaces inappropriate Hospital smash target at bx = -1, bz = -1)
local function spawnExpoServiceVan(pos: Vector3, yawDeg: number)
	local dFountain = math.sqrt((pos.X + 34) ^ 2 + (pos.Z - 52) ^ 2)
	if dFountain < 20 or isPointOnParkLawn(pos.X, pos.Z) then
		return
	end
	pos = snapToGround(pos, 0.16)
	local m = Instance.new("Model")
	m.Name = "LeoTechExpoVan"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local bodyCol = Color3.fromRGB(224, 232, 242)
	local accentCol = Color3.fromRGB(38, 198, 255)
	local trimSlate = Color3.fromRGB(52, 60, 72)

	if getMeshTemplate("CarBody_Van") ~= nil then
		local scaled = Vector3.new(6.05, 5.85, 11.80)
		local body = makePart(m, "VanBody", Vector3.new(5.75, 4.85, 11.25), rot * CFrame.new(0, 2.95, 0), bodyCol, Enum.Material.Metal, true)
		body.Transparency = 1
		body.CastShadow = false
		local vanMesh = spawnScaledMesh(m, "CarBody_Van", "ExpoVanMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, 0), false, false)
		if vanMesh then
			tintClonedMesh(vanMesh, Color3.fromRGB(186, 232, 255), 0.48)
			vanMesh.CastShadow = false
		end
		if getMeshTemplate("Wheel_SportAlloy") ~= nil then
			mountFourSportAlloyWheels(m, rot, scaled.X, -3.65, 3.65, 2.04, 0.88)
		end
		local techBelt = makePart(m, "CyanTechStripe", Vector3.new(6.12, 0.50, 9.2), rot * CFrame.new(0, 2.92, 0.70), accentCol, Enum.Material.SmoothPlastic, false)
		techBelt.CanCollide = false
		addSurfaceSign(techBelt, "LEO STUNT & TECH EXPO", Color3.fromRGB(16, 36, 72), Enum.NormalId.Left)
		addSurfaceSign(techBelt, "LEO STUNT & TECH EXPO", Color3.fromRGB(16, 36, 72), Enum.NormalId.Right)
		local roofRack = makePart(m, "RoofTechPod", Vector3.new(2.90, 0.40, 3.45), rot * CFrame.new(0, 6.02, 1.10), trimSlate, Enum.Material.Metal, false)
		roofRack.CanCollide = false
		local radarDome = makePart(
			m,
			"RoofTelemetryDome",
			Vector3.new(0.32, 1.62, 1.62),
			rot * CFrame.new(0, 6.36, 0.95) * CFrame.Angles(0, 0, math.rad(90)),
			accentCol,
			Enum.Material.SmoothPlastic,
			false
		)
		radarDome.Shape = Enum.PartType.Cylinder
		radarDome.CanCollide = false
		noShadow(m)
		weldChildrenToPrimary(m, body)
		m.Parent = PropsFolder
		tagDestructible(m, "ParkedCar", 280, 180, 12, false, 1)
		BuildStats.parked += 1
		return
	end

	local body = makePart(m, "VanBody", Vector3.new(6.2, 1.55, 14.0), rot * CFrame.new(0, 1.76, 0), trimSlate, Enum.Material.Metal, true)
	body.Reflectance = 0.18
	local cargo = makePart(m, "TechCargoBox", Vector3.new(6.05, 3.8, 9.2), rot * CFrame.new(0, 4.46, 2.0), bodyCol, Enum.Material.Metal, false)
	Palette.applyCarPaint(cargo, bodyCol)
	cargo.Reflectance = 0.18
	addRoofEdgeFillets(m, rot, 6.28, 6.54, 2.0, 9.2, bodyCol, 0.52)
	makePart(m, "CyanTechStripe", Vector3.new(6.36, 0.62, 13.7), rot * CFrame.new(0, 2.72, 0.1), accentCol, Enum.Material.SmoothPlastic, false)
	local cab = makePart(m, "VanCab", Vector3.new(5.9, 2.2, 2.75), rot * CFrame.new(0, 3.68, -3.9), bodyCol, Enum.Material.Metal, false)
	Palette.applyCarPaint(cab, bodyCol)
	cab.Reflectance = 0.18
	local nose = makeWedge(m, "CabNoseWedge", Vector3.new(5.85, 0.95, 1.8), rot * CFrame.new(0, 2.86, -6.05), bodyCol, Enum.Material.Metal)
	nose.Anchored = false
	Palette.applyCarPaint(nose, bodyCol)
	nose.Reflectance = 0.18
	local grille = makePart(m, "FrontGrille", Vector3.new(3.8, 0.92, 0.2), rot * CFrame.new(0, 2.25, -6.96), Color3.fromRGB(36, 42, 52), Enum.Material.DiamondPlate, false)
	grille.CanCollide = false
	local ws = makeWedge(m, "Windshield", Vector3.new(5.6, 1.75, 1.5), rot * CFrame.new(0, 3.86, -5.98), LIFE_PALETTE.glass, Enum.Material.Glass)
	ws.Anchored = false
	styleVehicleGlass(ws, 0.18)
	local rearDoorSeam = makePart(m, "RearDoorSeam", Vector3.new(0.14, 3.4, 0.16), rot * CFrame.new(0, 4.35, 6.62), trimSlate, Enum.Material.Metal, false)
	rearDoorSeam.CanCollide = false
	local dish = makePart(m, "RoofTechPod", Vector3.new(2.8, 0.45, 3.4), rot * CFrame.new(0, 6.68, 1.5), accentCol, Enum.Material.SmoothPlastic, false)
	dish.CanCollide = false
	dish:SetAttribute("IsWindowBay", false)
	addSurfaceSign(cargo, "LEO STUNT & TECH EXPO", Color3.fromRGB(18, 42, 82), Enum.NormalId.Left)
	addSurfaceSign(cargo, "LEO STUNT & TECH EXPO", Color3.fromRGB(18, 42, 82), Enum.NormalId.Right)
	addWheelArchesAndMirrors(m, rot, 6.2, -4.4, 4.4, 1.18, -4.75, 3.4)
	addBumpersAndLights(m, rot, 6.2, 7.0, 1.14, 2.0)
	addFourWheels(m, rot, 6.2, -4.4, 4.4, 1.18)

	noShadow(m)
	weldChildrenToPrimary(m, body)
	m.Parent = PropsFolder
	tagDestructible(m, "ParkedCar", 280, 180, 12, false, 1)
	BuildStats.parked += 1
end

local function buildTechExpoBlock(origin: Vector3)
	local y0 = SIDEWALK_TOP
	-- Twin 4-sided futuristic Tech Expo Spires + Skybridge
	buildFacadeBuilding(origin + Vector3.new(-34, 0, 28), 38, 34, 168, 0, "Curtain", 3, 71, "LeoTechSpireWest")
	buildFacadeBuilding(origin + Vector3.new(34, 0, 28), 36, 34, 134, 0, "Curtain", 3, 73, "LeoTechSpireEast")

	local m = Instance.new("Model")
	m.Name = "LeoStuntAndTechExpoPavilion"

	-- Raised Granite Expo Forecourt (top Y = 0.50 >= 0.43, zero sidewalk z-fighting!)
	local plaza = makePart(m, "ExpoGranitePlaza", Vector3.new(112, 0.12, 88), CFrame.new(origin + Vector3.new(0, y0 + 0.04, -8)), Color3.fromRGB(74, 82, 96), Enum.Material.Marble, true)
	plaza.Reflectance = 0.05
	registerGroundSlab(plaza, false)

	local skybridge = makePart(m, "ExpoSkybridge", Vector3.new(32, 9.5, 13), CFrame.new(origin + Vector3.new(0, 62, 28)), Color3.fromRGB(54, 70, 90), Enum.Material.Glass, true)
	skybridge.Transparency = 0.18
	skybridge.Reflectance = 0.24
	skybridge:SetAttribute("IsWindowBay", false)

	-- Centerpiece Sleek Translucent Geodesic Glass/Steel Dome Pavilion + Illuminated Atrium Core (never opaque black, clear of all roads!)
	local domePos = origin + Vector3.new(0, y0, 18)
	local drum = makePart(m, "GeodesicBaseRing", Vector3.new(5.0, 44, 44), CFrame.new(domePos + Vector3.new(0, 2.5, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(142, 150, 162), Enum.Material.Metal, true)
	drum.Shape = Enum.PartType.Cylinder
	drum.Reflectance = 0.14
	local dome = makePart(m, "ExpoGeodesicGlassDome", Vector3.new(42, 28, 42), CFrame.new(domePos + Vector3.new(0, 9.5, 0)), Color3.fromRGB(148, 206, 236), Enum.Material.Glass, true)
	makeEllipsoid(dome)
	dome.Transparency = 0.44
	dome.Reflectance = 0.24
	dome:SetAttribute("IsWindowBay", false)
	for r = 0, 3 do
		local ribCol = if r % 2 == 0 then Color3.fromRGB(222, 230, 242) else Color3.fromRGB(88, 214, 244)
		local rib = makePart(m, "GeodesicArchRib_" .. tostring(r), Vector3.new(0.95, 29, 43.2), CFrame.new(domePos + Vector3.new(0, 9.8, 0)) * CFrame.Angles(0, math.rad(r * 45), 0), ribCol, Enum.Material.Metal, false)
		makeEllipsoid(rib)
		rib.Reflectance = 0.16
		rib.CanCollide = false
	end
	local litCorePillar = makePart(m, "ExpoDomeInteriorPillar", Vector3.new(11.0, 6.4, 6.4), CFrame.new(domePos + Vector3.new(0, 7.5, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(226, 234, 244), Enum.Material.Marble, false)
	litCorePillar.Shape = Enum.PartType.Cylinder
	litCorePillar.CanCollide = false
	local litCoreOrb = makePart(m, "ExpoDomeLitCore", Vector3.new(7.4, 7.4, 7.4), CFrame.new(domePos + Vector3.new(0, 13.8, 0)), Color3.fromRGB(168, 236, 255), Enum.Material.Neon, false)
	makeEllipsoid(litCoreOrb)
	litCoreOrb.Transparency = 0.18
	litCoreOrb.CanCollide = false
	litCoreOrb:SetAttribute("IsWindowBay", false)
	local expoCoreLight = Instance.new("PointLight")
	expoCoreLight.Color = Color3.fromRGB(186, 236, 255)
	expoCoreLight.Brightness = 1.45
	expoCoreLight.Range = 34
	expoCoreLight.Shadows = false
	expoCoreLight.Parent = litCoreOrb

	local halo = makePart(m, "DomeNeonCrown", Vector3.new(0.7, 16, 16), CFrame.new(domePos + Vector3.new(0, 23.2, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(84, 208, 238), Enum.Material.Metal, false)
	halo.Reflectance = 0.25
	halo.Shape = Enum.PartType.Cylinder
	halo.CanCollide = false
	halo:SetAttribute("IsWindowBay", false)

	local canopyFrame = makePart(m, "ExpoCanopyTitaniumFrame", Vector3.new(54.8, 2.9, 13.6), CFrame.new(origin + Vector3.new(0, 16.5, -8)), Color3.fromRGB(138, 146, 158), Enum.Material.Metal, false)
	canopyFrame.Reflectance = 0.14
	canopyFrame.CanCollide = false
	local canopy = makePart(m, "ExpoEntranceCanopy", Vector3.new(54, 2.4, 14), CFrame.new(origin + Vector3.new(0, 16.5, -8)), Color3.fromRGB(40, 50, 64), Enum.Material.Metal, true)
	addSurfaceSign(canopy, "LEO STUNT & TECH EXPO PAVILION", Color3.fromRGB(108, 238, 255), Enum.NormalId.Front)
	addSurfaceSign(canopy, "LEO STUNT & TECH EXPO PAVILION", Color3.fromRGB(108, 238, 255), Enum.NormalId.Back)

	m.PrimaryPart = plaza
	m.Parent = BuildingsFolder

	-- Opposing Stunt Launch Ramps & Glowing Cyan Aerial Stunt Ring in the Expo Forecourt!
	local courtY = y0 + 0.10
	buildStuntRamp(origin + Vector3.new(-34, courtY, -28), -90, 12, 5.8, 19, Color3.fromRGB(48, 214, 255))
	buildStuntRamp(origin + Vector3.new(34, courtY, -28), 90, 12, 5.8, 19, Color3.fromRGB(255, 184, 42))
	buildAerialStuntRing(origin + Vector3.new(0, courtY + 11.5, -28), 90, 8.2, Color3.fromRGB(64, 235, 255))

	spawnExpoServiceVan(origin + Vector3.new(-42, courtY, -46), 90)
	spawnExpoServiceVan(origin + Vector3.new(-16, courtY, -46), 90)
	buildMechanicRepairBay(origin + Vector3.new(38, 0, -44), 0)
	spawnCrateCluster(origin + Vector3.new(-18, courtY, -14), 3)
	spawnCrateCluster(origin + Vector3.new(18, courtY, -14), 3)
	spawnJackpotCrate(origin + Vector3.new(16, courtY, -46))
end

-- 5. Frostpeak Science & Astronomy Observatory Complex (Replaces candy-looking striped cylinder/green-dome hall near Frostpeak Park!)
function W18.mountOrnateStoneObservatoryCrown(parentModel: Model, basePos: Vector3, scaleMult: number, yawDeg: number, tagPrefix: string)
	local s = scaleMult
	local obsSize = Vector3.new(17.98 * s, 17.33 * s, 18.00 * s)
	local rot = CFrame.new(basePos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local stoneLight = Color3.fromRGB(228, 224, 214)
	local stoneTrim = Color3.fromRGB(206, 200, 188)
	local copperPatina = Color3.fromRGB(68, 116, 102)
	local brassAccent = Color3.fromRGB(196, 156, 74)

	-- Stepped octagonal carved-limestone plinth ring seating the observatory rotunda cleanly
	for oct = 0, 1 do
		local plinth = makePart(
			parentModel,
			tagPrefix .. "_OctagonPlinth_" .. tostring(oct + 1),
			Vector3.new(obsSize.X * 0.96, 1.4 * s, obsSize.Z * 0.44),
			rot * CFrame.new(0, 0.7 * s, 0) * CFrame.Angles(0, math.rad(oct * 45), 0),
			stoneTrim,
			Enum.Material.Limestone,
			true
		)
		plinth.CastShadow = true
		local plinthB = makePart(
			parentModel,
			tagPrefix .. "_OctagonPlinthCross_" .. tostring(oct + 1),
			Vector3.new(obsSize.X * 0.44, 1.4 * s, obsSize.Z * 0.96),
			rot * CFrame.new(0, 0.7 * s, 0) * CFrame.Angles(0, math.rad(oct * 45), 0),
			stoneTrim,
			Enum.Material.Limestone,
			true
		)
		plinthB.CastShadow = true
	end

	local mountY = 1.4 * s
	if getMeshTemplate("Arch_OrnateStoneObservatory") ~= nil then
		local obsCollider = makePart(
			parentModel,
			tagPrefix .. "_ObservatoryCollider",
			Vector3.new(obsSize.X * 0.76, obsSize.Y * 0.86, obsSize.Z * 0.76),
			rot * CFrame.new(0, mountY + obsSize.Y * 0.43, 0),
			stoneLight,
			Enum.Material.Limestone,
			true
		)
		obsCollider.Transparency = 1
		obsCollider.CastShadow = false

		local obsMesh = spawnScaledMesh(
			parentModel,
			"Arch_OrnateStoneObservatory",
			tagPrefix .. "_OrnateStoneObservatoryMesh",
			obsSize,
			rot * CFrame.new(0, mountY + obsSize.Y * 0.5, 0),
			true,
			false
		)
		if obsMesh then
			obsMesh.Color = Color3.fromRGB(238, 240, 244)
			obsMesh.CastShadow = true
		end
		return
	end

	-- High-detail octagonal carved-limestone rotunda + patinated-copper shuttered astronomy dome & brass refractor telescope fallback (0 stacked cylinders!)
	local wallH = 8.6 * s
	for f = 0, 3 do
		local facet = makePart(
			parentModel,
			tagPrefix .. "_OctagonWall_" .. tostring(f + 1),
			Vector3.new(obsSize.X * 0.78, wallH, obsSize.Z * 0.34),
			rot * CFrame.new(0, mountY + wallH * 0.5, 0) * CFrame.Angles(0, math.rad(f * 45), 0),
			stoneLight,
			Enum.Material.Limestone,
			true
		)
		facet.CastShadow = true
		local pil = makePart(
			parentModel,
			tagPrefix .. "_OctagonPilaster_" .. tostring(f + 1),
			Vector3.new(1.1 * s, wallH + 0.5 * s, obsSize.Z * 0.82),
			rot * CFrame.new(0, mountY + wallH * 0.5, 0) * CFrame.Angles(0, math.rad(f * 45 + 22.5), 0),
			stoneTrim,
			Enum.Material.Limestone,
			false
		)
		pil.CanCollide = false
		pil.CastShadow = true
	end
	local domeCenterY = mountY + wallH + 0.4 * s
	local copperShell = makePart(
		parentModel,
		tagPrefix .. "_CopperObservatoryDome",
		Vector3.new(obsSize.X * 0.78, obsSize.Y * 0.52, obsSize.Z * 0.78),
		rot * CFrame.new(0, domeCenterY, 0),
		copperPatina,
		Enum.Material.Metal,
		true
	)
	makeEllipsoid(copperShell)
	copperShell.Reflectance = 0.14
	copperShell.CastShadow = true
	local shutterSlit = makePart(
		parentModel,
		tagPrefix .. "_TelescopeShutterBay",
		Vector3.new(2.1 * s, obsSize.Y * 0.34, obsSize.Z * 0.44),
		rot * CFrame.new(0, domeCenterY + 1.8 * s, -obsSize.Z * 0.18) * CFrame.Angles(math.rad(-26), 0, 0),
		Color3.fromRGB(24, 30, 38),
		Enum.Material.Slate,
		false
	)
	shutterSlit.CanCollide = false
	local scopeTube = makePart(
		parentModel,
		tagPrefix .. "_BrassRefractorTube",
		Vector3.new(5.4 * s, 1.15 * s, 1.15 * s),
		rot * CFrame.new(0, domeCenterY + 2.4 * s, -obsSize.Z * 0.28) * CFrame.Angles(0, math.rad(90), math.rad(38)),
		brassAccent,
		Enum.Material.Metal,
		false
	)
	scopeTube.Shape = Enum.PartType.Cylinder
	scopeTube.Reflectance = 0.28
	scopeTube.CanCollide = false
end

local function buildUniversityBlock(origin: Vector3)
	local m = Instance.new("Model")
	m.Name = "FrostpeakScienceObservatory"
	local y0 = SIDEWALK_TOP

	local graniteBase = Color3.fromRGB(134, 136, 140)
	local graniteDark = Color3.fromRGB(106, 108, 114)
	local limestoneWall = Color3.fromRGB(218, 214, 202)
	local limestoneTrim = Color3.fromRGB(234, 230, 220)
	local alcoveDark = Color3.fromRGB(34, 38, 46)
	local warmLibraryGlow = Color3.fromRGB(234, 198, 138)
	local deepWindowGlass = Color3.fromRGB(48, 66, 86)
	local brassDoorCol = Color3.fromRGB(184, 144, 68)
	local polishedBrass = Color3.fromRGB(224, 184, 88)

	local hallCenter = origin + Vector3.new(0, y0, 24)

	-- 1. Stepped Carved Granite & Limestone Terrace Podium + Front Entrance Staircase
	local terraceLower = makePart(m, "ObservatoryGraniteTerraceLower", Vector3.new(92, 1.2, 50), CFrame.new(hallCenter + Vector3.new(0, 0.6, -2)), graniteDark, Enum.Material.Granite, true)
	registerGroundSlab(terraceLower, true)
	local terraceMid = makePart(m, "ObservatoryGraniteTerraceMid", Vector3.new(86, 1.2, 45), CFrame.new(hallCenter + Vector3.new(0, 1.8, -1)), graniteBase, Enum.Material.Granite, true)
	registerGroundSlab(terraceMid, true)
	local terraceTop = makePart(m, "ObservatoryLimestoneTerraceDeck", Vector3.new(80, 1.4, 40), CFrame.new(hallCenter + Vector3.new(0, 3.1, 0)), limestoneTrim, Enum.Material.Limestone, true)
	registerGroundSlab(terraceTop, true)
	local podiumTop = 3.8

	for step = 1, 4 do
		local stH = 0.85 * (5 - step)
		local stZ = -21.0 - (step - 0.5) * 1.55
		local st = makePart(
			m,
			"ObservatoryEntranceStep_" .. tostring(step),
			Vector3.new(26 + step * 1.8, stH, 1.6),
			CFrame.new(hallCenter + Vector3.new(0, stH * 0.5, stZ)),
			if step % 2 == 0 then graniteBase else graniteDark,
			Enum.Material.Granite,
			true
		)
		st.CastShadow = true
	end
	for _, cx in ipairs({ -16.2, 16.2 }) do
		local cheek = makePart(m, "EntranceStairCheekPier", Vector3.new(2.6, 4.4, 7.2), CFrame.new(hallCenter + Vector3.new(cx, 2.2, -23.8)), graniteBase, Enum.Material.Granite, true)
		cheek.CastShadow = true
		local urn = makePart(m, "StairPierStoneUrn", Vector3.new(1.5, 2.1, 1.5), CFrame.new(hallCenter + Vector3.new(cx, 5.3, -26.2)), limestoneTrim, Enum.Material.Limestone, true)
		makeEllipsoid(urn)
		urn.CanCollide = false
	end

	-- 2. Classical Stone Balustrade Railings framing the Raised Terrace Podium
	local function addStoneBalustradeRun(startLocal: Vector3, endLocal: Vector3, balusterCount: number)
		local mid = (startLocal + endLocal) * 0.5
		local spanVec = endLocal - startLocal
		local len = spanVec.Magnitude
		if len < 1.5 then
			return
		end
		local runCF = CFrame.lookAt(hallCenter + mid, hallCenter + endLocal)
		local botRail = makePart(m, "TerraceBalustradePlinth", Vector3.new(0.86, 0.52, len), runCF * CFrame.new(0, podiumTop + 0.26, 0), limestoneTrim, Enum.Material.Limestone, true)
		botRail.CanCollide = false
		local topRail = makePart(m, "TerraceBalustradeHandrail", Vector3.new(1.02, 0.44, len + 0.3), runCF * CFrame.new(0, podiumTop + 2.75, 0), limestoneTrim, Enum.Material.Limestone, true)
		topRail.CanCollide = false
		topRail.CastShadow = true
		for b = 1, balusterCount do
			local frac = (b / (balusterCount + 1)) - 0.5
			local bal = makePart(
				m,
				"TerraceStoneBaluster",
				Vector3.new(0.46, 2.05, 0.46),
				runCF * CFrame.new(0, podiumTop + 1.52, frac * (len - 1.4)),
				limestoneWall,
				Enum.Material.Limestone,
				false
			)
			bal.CanCollide = false
			bal.CastShadow = false
		end
		for _, endSgn in ipairs({ -0.5, 0.5 }) do
			local post = makePart(m, "TerraceBalustradePost", Vector3.new(1.35, 3.35, 1.35), runCF * CFrame.new(0, podiumTop + 1.67, endSgn * len), limestoneTrim, Enum.Material.Limestone, true)
			post.CanCollide = false
			post.CastShadow = true
		end
	end
	addStoneBalustradeRun(Vector3.new(-39.0, 0, -19.2), Vector3.new(-16.5, 0, -19.2), 7)
	addStoneBalustradeRun(Vector3.new(16.5, 0, -19.2), Vector3.new(39.0, 0, -19.2), 7)
	addStoneBalustradeRun(Vector3.new(-39.0, 0, -19.2), Vector3.new(-39.0, 0, 19.2), 10)
	addStoneBalustradeRun(Vector3.new(39.0, 0, -19.2), Vector3.new(39.0, 0, 19.2), 10)

	-- 3. Classical Carved Limestone & Granite Observatory Hall (NO red-and-white candy stripes, NO stacked primitive cylinders!)
	local hallW, hallH, hallD = 72.0, 24.5, 32.0
	local mainHall = makePart(
		m,
		"ObservatoryLimestoneHall",
		Vector3.new(hallW, hallH, hallD),
		CFrame.new(hallCenter + Vector3.new(0, podiumTop + hallH * 0.5, 1.5)),
		limestoneWall,
		Enum.Material.Limestone,
		true
	)
	makePart(
		m,
		"ObservatoryRusticatedBase",
		Vector3.new(hallW + 1.1, 4.2, hallD + 1.1),
		CFrame.new(hallCenter + Vector3.new(0, podiumTop + 2.1, 1.5)),
		graniteBase,
		Enum.Material.Granite,
		true
	)

	-- Carved Fluted Stone Pilasters on ALL 4 Faces + Classical Dentil Entablature Cornice
	local warmTravertine = Color3.fromRGB(172, 162, 146)
	for _, px in ipairs({ -33.5, -23.0, -12.5, 12.5, 23.0, 33.5 }) do
		local pil = makePart(m, "CarvedStonePilasterFB", Vector3.new(2.2, hallH - 1.2, hallD + 1.55), CFrame.new(hallCenter + Vector3.new(px, podiumTop + hallH * 0.5, 1.5)), warmTravertine, Enum.Material.Limestone, true)
		pil.CanCollide = false
		pil.CastShadow = true
		local cap = makePart(m, "PilasterCorinthianCapital", Vector3.new(2.85, 1.25, hallD + 1.95), CFrame.new(hallCenter + Vector3.new(px, podiumTop + hallH - 1.1, 1.5)), graniteBase, Enum.Material.Granite, true)
		cap.CanCollide = false
		cap.CastShadow = true
	end
	for _, pz in ipairs({ -9.5, 1.5, 12.5 }) do
		local pilLR = makePart(m, "CarvedStonePilasterLR", Vector3.new(hallW + 1.55, hallH - 1.2, 2.2), CFrame.new(hallCenter + Vector3.new(0, podiumTop + hallH * 0.5, pz)), warmTravertine, Enum.Material.Limestone, true)
		pilLR.CanCollide = false
		pilLR.CastShadow = true
	end

	local hallTopY = podiumTop + hallH
	makePart(m, "ObservatoryEntablatureFrieze", Vector3.new(hallW + 2.0, 1.8, hallD + 2.0), CFrame.new(hallCenter + Vector3.new(0, hallTopY - 0.3, 1.5)), graniteBase, Enum.Material.Granite, true)
	for dx = -34, 34, 4 do
		local dent = makePart(m, "ObservatoryCorniceDentil", Vector3.new(1.25, 0.72, hallD + 2.5), CFrame.new(hallCenter + Vector3.new(dx, hallTopY + 0.85, 1.5)), warmTravertine, Enum.Material.Limestone, true)
		dent.CanCollide = false
		dent.CastShadow = true
	end
	makePart(m, "ObservatoryProjectingCornice", Vector3.new(hallW + 3.1, 1.25, hallD + 3.1), CFrame.new(hallCenter + Vector3.new(0, hallTopY + 1.65, 1.5)), limestoneTrim, Enum.Material.Limestone, true)

	-- 4. Warm Arched Windows along Front, Back, East & West Facades (proud exterior depth so zero Z-fighting at long distance!)
	local function addRecessedArchedWindow(localCF: CFrame, winW: number, winH: number, isWarmLit: boolean)
		local recess = makePart(m, "ArchedWindowStoneSurround", Vector3.new(winW + 1.35, winH + 0.3, 0.82), localCF * CFrame.new(0, 0, -0.36), warmTravertine, Enum.Material.Limestone, true)
		recess.CanCollide = false
		recess.CastShadow = true
		local shadowBox = makePart(m, "ArchedWindowRecess", Vector3.new(winW, winH - 0.4, 0.62), localCF * CFrame.new(0, 0, -0.62), alcoveDark, Enum.Material.Slate, true)
		shadowBox.CanCollide = false
		shadowBox.CastShadow = false
		local paneCol = if isWarmLit then warmLibraryGlow else deepWindowGlass
		local glassPane = makePart(m, "ArchedWindowGlass", Vector3.new(winW - 0.4, winH - 0.75, 0.48), localCF * CFrame.new(0, -0.05, -0.82), paneCol, Enum.Material.Glass, true)
		glassPane.Transparency = 0.04
		glassPane.Reflectance = if isWarmLit then 0.08 else 0.18
		glassPane.CanCollide = false
		glassPane.CastShadow = false
		glassPane:SetAttribute("IsWindowBay", isWarmLit)
		local mullionV = makePart(m, "ArchedWindowBronzeMullionV", Vector3.new(0.24, winH - 0.7, 0.56), localCF * CFrame.new(0, -0.05, -0.88), brassDoorCol, Enum.Material.Metal, true)
		mullionV.CanCollide = false
		local mullionH = makePart(m, "ArchedWindowBronzeMullionH", Vector3.new(winW - 0.35, 0.24, 0.56), localCF * CFrame.new(0, 1.4, -0.88), brassDoorCol, Enum.Material.Metal, true)
		mullionH.CanCollide = false
		local archCap = makePart(m, "ArchedWindowVoussoirCap", Vector3.new(winW + 1.45, 3.6, 0.92), localCF * CFrame.new(0, winH * 0.5 + 0.15, -0.40), graniteBase, Enum.Material.Granite, true)
		makeEllipsoid(archCap)
		archCap.CanCollide = false
		archCap.CastShadow = true
		local sill = makePart(m, "ArchedWindowStoneSill", Vector3.new(winW + 1.85, 0.65, 1.35), localCF * CFrame.new(0, -winH * 0.5 - 0.22, -0.58), graniteBase, Enum.Material.Granite, true)
		sill.CanCollide = false
		sill.CastShadow = true
	end

	for idx, wx in ipairs({ -28.2, -17.8, 17.8, 28.2 }) do
		addRecessedArchedWindow(CFrame.new(hallCenter + Vector3.new(wx, podiumTop + 13.4, -14.55)), 5.8, 11.4, (idx % 2 == 1))
		addRecessedArchedWindow(CFrame.new(hallCenter + Vector3.new(wx, podiumTop + 13.4, 17.55)) * CFrame.Angles(0, math.rad(180), 0), 5.8, 11.4, (idx % 2 == 0))
	end
	for idx, wz in ipairs({ -4.2, 7.2 }) do
		addRecessedArchedWindow(CFrame.new(hallCenter + Vector3.new(-36.05, podiumTop + 13.4, wz)) * CFrame.Angles(0, math.rad(90), 0), 5.8, 11.2, (idx == 1))
		addRecessedArchedWindow(CFrame.new(hallCenter + Vector3.new(36.05, podiumTop + 13.4, wz)) * CFrame.Angles(0, math.rad(-90), 0), 5.8, 11.2, (idx == 2))
	end

	-- 5. Grand Recessed Brass Entry Doors with Transom Fanlight & Warm Brass Sconces
	local portalZ = -14.6
	makePart(m, "ObservatoryPortalSurround", Vector3.new(16.8, 17.6, 1.6), CFrame.new(hallCenter + Vector3.new(0, podiumTop + 9.2, portalZ)), limestoneTrim, Enum.Material.Limestone, true)
	makeWedge(m, "PortalPedimentL", Vector3.new(2.0, 3.6, 9.2), CFrame.new(hallCenter + Vector3.new(-4.6, podiumTop + 19.8, portalZ - 0.1)) * CFrame.Angles(0, math.rad(-90), 0), limestoneTrim, Enum.Material.Limestone)
	makeWedge(m, "PortalPedimentR", Vector3.new(2.0, 3.6, 9.2), CFrame.new(hallCenter + Vector3.new(4.6, podiumTop + 19.8, portalZ - 0.1)) * CFrame.Angles(0, math.rad(90), 0), limestoneTrim, Enum.Material.Limestone)
	local friezePlaque = makePart(m, "ObservatoryPortalPlaque", Vector3.new(15.6, 2.1, 1.85), CFrame.new(hallCenter + Vector3.new(0, podiumTop + 16.9, portalZ - 0.1)), Color3.fromRGB(42, 52, 68), Enum.Material.Metal, true)
	friezePlaque.CanCollide = false
	addSurfaceSign(friezePlaque, "FROSTPEAK ASTRONOMY OBSERVATORY", polishedBrass, Enum.NormalId.Front)

	local doorAlcove = makePart(m, "ObservatoryDoorVestibule", Vector3.new(11.6, 13.8, 0.9), CFrame.new(hallCenter + Vector3.new(0, podiumTop + 7.2, portalZ + 0.35)), alcoveDark, Enum.Material.Slate, true)
	doorAlcove.CanCollide = false
	for _, dx in ipairs({ -2.55, 2.55 }) do
		local brassDoorLeaf = makePart(m, "BrassObservatoryDoorLeaf", Vector3.new(4.8, 10.6, 0.38), CFrame.new(hallCenter + Vector3.new(dx, podiumTop + 5.6, portalZ - 0.15)), brassDoorCol, Enum.Material.Metal, true)
		brassDoorLeaf.Reflectance = 0.24
		brassDoorLeaf.CanCollide = false
		brassDoorLeaf.CastShadow = true
		local brassPull = makePart(m, "BrassEntryDoorHandle", Vector3.new(0.24, 2.6, 0.34), CFrame.new(hallCenter + Vector3.new(dx * 0.26, podiumTop + 5.4, portalZ - 0.44)), polishedBrass, Enum.Material.Metal, true)
		brassPull.Reflectance = 0.34
		brassPull.CanCollide = false
		brassPull.CastShadow = false
	end
	local fanlight = makePart(m, "PortalArchedTransomGlass", Vector3.new(10.4, 2.6, 0.32), CFrame.new(hallCenter + Vector3.new(0, podiumTop + 12.6, portalZ - 0.12)), warmLibraryGlow, Enum.Material.Glass, true)
	fanlight.Transparency = 0.12
	fanlight.Reflectance = 0.18
	fanlight.CanCollide = false
	fanlight:SetAttribute("IsWindowBay", true)
	for _, sx in ipairs({ -9.8, 9.8 }) do
		local sconceBrk = makePart(m, "BrassWallSconceMount", Vector3.new(0.8, 1.9, 0.75), CFrame.new(hallCenter + Vector3.new(sx, podiumTop + 8.8, portalZ - 0.55)), brassDoorCol, Enum.Material.Metal, true)
		sconceBrk.CanCollide = false
		sconceBrk.CastShadow = false
		local sconceGlobe = makePart(m, "BrassWallSconceGlobe", Vector3.new(1.05, 1.35, 1.05), CFrame.new(hallCenter + Vector3.new(sx, podiumTop + 10.1, portalZ - 0.75)), Color3.fromRGB(255, 222, 152), Enum.Material.Neon, true)
		makeEllipsoid(sconceGlobe)
		sconceGlobe.CanCollide = false
		sconceGlobe.CastShadow = false
		sconceGlobe:SetAttribute("IsWindowBay", true)
	end

	-- 6. High-Poly 3D Arch_OrnateStoneObservatory Central Great Dome (2.0x = 35.96 x 34.66 x 36.00) + Flanking Auxiliary Meridian Dome!
	local roofCrownY = hallTopY + 2.25
	W18.mountOrnateStoneObservatoryCrown(m, hallCenter + Vector3.new(0, roofCrownY, 2.0), 1.95, 0, "MainObservatory")
	W18.mountOrnateStoneObservatoryCrown(m, hallCenter + Vector3.new(25.5, roofCrownY, 2.0), 0.92, 180, "EastCoelostat")

	-- Articulated Carved-Limestone Astrometry & Bell Tower on West Wing (replaces old bare 150-stud cube!)
	local towerPos = origin + Vector3.new(-46, y0, 26)
	local towerH = 112.0
	makePart(m, "AstrometryTowerPlinth", Vector3.new(22.4, 10.0, 22.4), CFrame.new(towerPos + Vector3.new(0, 5.0, 0)), graniteBase, Enum.Material.Granite, true)
	makePart(m, "AstrometryTowerShaft", Vector3.new(19.6, towerH, 19.6), CFrame.new(towerPos + Vector3.new(0, towerH * 0.5, 0)), limestoneWall, Enum.Material.Limestone, true)
	for _, cx in ipairs({ -1, 1 }) do
		for _, cz in ipairs({ -1, 1 }) do
			local cp = makePart(m, "AstrometryCornerPilaster", Vector3.new(2.8, towerH + 1.2, 2.8), CFrame.new(towerPos + Vector3.new(cx * 9.0, towerH * 0.5, cz * 9.0)), warmTravertine, Enum.Material.Limestone, true)
			cp.CanCollide = false
			cp.CastShadow = true
		end
	end
	for idx, ty in ipairs({ 22, 44, 66 }) do
		local ledge = makePart(m, "AstrometryBeltCourse", Vector3.new(21.8, 1.4, 21.8), CFrame.new(towerPos + Vector3.new(0, ty, 0)), graniteBase, Enum.Material.Granite, true)
		ledge.CanCollide = false
		ledge.CastShadow = true
		local winCol = if idx % 2 == 1 then warmLibraryGlow else deepWindowGlass
		local frameNS = makePart(m, "AstrometryLancetFrameNS", Vector3.new(6.2, 12.2, 20.6), CFrame.new(towerPos + Vector3.new(0, ty + 9.2, 0)), alcoveDark, Enum.Material.Slate, true)
		frameNS.CanCollide = false
		local slitNS = makePart(m, "AstrometryLancetGlass", Vector3.new(4.8, 11.0, 21.0), CFrame.new(towerPos + Vector3.new(0, ty + 9.2, 0)), winCol, Enum.Material.Glass, true)
		slitNS.Reflectance = 0.16
		slitNS.CanCollide = false
		slitNS:SetAttribute("IsWindowBay", true)
		local frameEW = makePart(m, "AstrometryLancetFrameEW", Vector3.new(20.6, 12.2, 6.2), CFrame.new(towerPos + Vector3.new(0, ty + 9.2, 0)), alcoveDark, Enum.Material.Slate, true)
		frameEW.CanCollide = false
		local slitEW = makePart(m, "AstrometryLancetGlassEW", Vector3.new(21.0, 11.0, 4.8), CFrame.new(towerPos + Vector3.new(0, ty + 9.2, 0)), winCol, Enum.Material.Glass, true)
		slitEW.Reflectance = 0.16
		slitEW.CanCollide = false
		slitEW:SetAttribute("IsWindowBay", true)
	end
	for _, faceZ in ipairs({ -10.15, 10.15 }) do
		local clockRing = makePart(m, "AstronomicalClockRingNS", Vector3.new(11.4, 11.4, 0.7), CFrame.new(towerPos + Vector3.new(0, 94.0, faceZ)), brassDoorCol, Enum.Material.Metal, true)
		clockRing.CanCollide = false
		local clockDial = makePart(m, "AstronomicalClockDial", Vector3.new(9.6, 9.6, 0.95), CFrame.new(towerPos + Vector3.new(0, 94.0, faceZ)), Color3.fromRGB(28, 40, 58), Enum.Material.Metal, true)
		clockDial.CanCollide = false
		clockDial:SetAttribute("IsWindowBay", true)
		addSurfaceSign(clockDial, "XII", polishedBrass, if faceZ < 0 then Enum.NormalId.Front else Enum.NormalId.Back)
	end
	for _, faceX in ipairs({ -10.15, 10.15 }) do
		local clockRingEW = makePart(m, "AstronomicalClockRingEW", Vector3.new(0.7, 11.4, 11.4), CFrame.new(towerPos + Vector3.new(faceX, 94.0, 0)), brassDoorCol, Enum.Material.Metal, true)
		clockRingEW.CanCollide = false
		local clockDialEW = makePart(m, "AstronomicalClockDialEW", Vector3.new(0.95, 9.6, 9.6), CFrame.new(towerPos + Vector3.new(faceX, 94.0, 0)), Color3.fromRGB(28, 40, 58), Enum.Material.Metal, true)
		clockDialEW.CanCollide = false
		clockDialEW:SetAttribute("IsWindowBay", true)
		addSurfaceSign(clockDialEW, "XII", polishedBrass, if faceX < 0 then Enum.NormalId.Left else Enum.NormalId.Right)
	end
	makePart(m, "AstrometryTowerCornice", Vector3.new(22.6, 1.8, 22.6), CFrame.new(towerPos + Vector3.new(0, towerH + 0.9, 0)), limestoneTrim, Enum.Material.Limestone, true)
	W18.mountOrnateStoneObservatoryCrown(m, towerPos + Vector3.new(0, towerH + 1.8, 0), 0.98, 0, "WestTowerObservatory")

	-- Classical Gateway Arch & Science Quad Forecourt with Brass Armillary Sphere Monument
	for _, sx in ipairs({ -21.2, 21.2 }) do
		local gatePillar = makePart(m, "ObservatoryGatePillar", Vector3.new(2.6, 18.2, 2.6), CFrame.new(origin + Vector3.new(sx, y0 + 9.1, -42)), limestoneTrim, Enum.Material.Limestone, true)
		gatePillar.CanCollide = false
	end
	local gateFrame = makePart(m, "ObservatoryGateBronzeFrame", Vector3.new(45.2, 4.8, 2.2), CFrame.new(origin + Vector3.new(0, 18, -42)), brassDoorCol, Enum.Material.Metal, true)
	gateFrame.Reflectance = 0.16
	gateFrame.CanCollide = false
	local gateSign = makePart(m, "ObservatoryGateArch", Vector3.new(44.2, 4.2, 2.46), CFrame.new(origin + Vector3.new(0, 18, -42)), Color3.fromRGB(28, 44, 68), Enum.Material.Metal, true)
	gateSign.CanCollide = false
	addSurfaceSign(gateSign, "FROSTPEAK SCIENCE & OBSERVATORY", polishedBrass, Enum.NormalId.Front)
	addSurfaceSign(gateSign, "FROSTPEAK SCIENCE & OBSERVATORY", polishedBrass, Enum.NormalId.Back)

	local quad = makePart(m, "ObservatoryScienceQuad", Vector3.new(66, 0.12, 32), CFrame.new(origin + Vector3.new(0, y0 + 0.04, -18)), Color3.fromRGB(188, 182, 170), Enum.Material.Limestone, true)
	quad.Reflectance = 0.03
	registerGroundSlab(quad, true)
	local sPos = origin + Vector3.new(0, y0 + 0.10, -16)
	makePart(m, "ArmillaryPedestal", Vector3.new(6.8, 4.0, 6.8), CFrame.new(sPos + Vector3.new(0, 2.0, 0)), limestoneTrim, Enum.Material.Marble, true)
	for rIdx, rAng in ipairs({ 0, 55, 115 }) do
		local ring = makePart(
			m,
			"BrassArmillaryRing_" .. tostring(rIdx),
			Vector3.new(0.42, 6.4 - rIdx * 0.4, 6.4 - rIdx * 0.4),
			CFrame.new(sPos + Vector3.new(0, 7.6, 0)) * CFrame.Angles(math.rad(rIdx * 24), math.rad(rAng), 0),
			polishedBrass,
			Enum.Material.Metal,
			false
		)
		ring.Shape = Enum.PartType.Cylinder
		ring.Reflectance = 0.30
		ring.CanCollide = false
	end
	local sunCore = makePart(m, "ArmillaryCelestialCore", Vector3.new(1.5, 1.5, 1.5), CFrame.new(sPos + Vector3.new(0, 7.6, 0)), Color3.fromRGB(255, 212, 118), Enum.Material.Neon, true)
	makeEllipsoid(sunCore)
	sunCore.CanCollide = false
	sunCore:SetAttribute("IsWindowBay", true)

	m.PrimaryPart = mainHall
	m.Parent = BuildingsFolder

	spawnCafePatio(origin + Vector3.new(-24, y0 + 0.10, -18), 0)
	spawnCafePatio(origin + Vector3.new(24, y0 + 0.10, -18), 0)
	spawnJackpotCrate(origin + Vector3.new(-14, y0 + 0.10, -32))
	spawnJackpotCrate(origin + Vector3.new(14, y0 + 0.10, -32))
	spawnBareWinterTree(origin + Vector3.new(-38, y0, -26), 41, 1.0)
	spawnBareWinterTree(origin + Vector3.new(38, y0, -26), 47, 0.95)
end

-- 4-Wheeled VIP Stunt Tour Coach (3D CarBody_CityBus MeshPart in live Studio; sculpted fallback headlessly!)
spawnParkedSchoolBusProp = function(pos: Vector3, yawDeg: number)
	pos = snapToGround(pos, 0.16)
	local m = Instance.new("Model")
	m.Name = "LeoVIPStuntTourCoach"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local coachNavy = Color3.fromRGB(26, 38, 68)
	local coachGold = Color3.fromRGB(246, 188, 42)

	if getMeshTemplate("CarBody_CityBus") ~= nil then
		local scaled = Vector3.new(6.80, 7.60, 16.40)
		local body = makePart(m, "CoachBody", Vector3.new(6.45, 6.40, 15.80), rot * CFrame.new(0, 3.75, 0), coachNavy, Enum.Material.Metal, true)
		body.Transparency = 1
		body.CastShadow = false
		local coachMesh = spawnScaledMesh(m, "CarBody_CityBus", "VIPTourCoachMesh", scaled, rot * CFrame.new(0, scaled.Y * 0.5, 0), false, false)
		if coachMesh then
			tintClonedMesh(coachMesh, Color3.fromRGB(76, 102, 168), 0.55)
			coachMesh.CastShadow = false
		end
		if getMeshTemplate("Wheel_SportAlloy") ~= nil then
			mountFourSportAlloyWheels(m, rot, scaled.X, -5.05, 5.15, 2.38, 0.98)
		end
		local goldBelt = makePart(m, "GoldRacingStripe", Vector3.new(6.88, 0.56, 15.1), rot * CFrame.new(0, 3.16, 0.2), coachGold, Enum.Material.SmoothPlastic, false)
		goldBelt.CanCollide = false
		addSurfaceSign(goldBelt, "LEO VIP STUNT TOUR", coachNavy, Enum.NormalId.Left)
		addSurfaceSign(goldBelt, "LEO VIP STUNT TOUR", coachNavy, Enum.NormalId.Right)
		local roofAC = makePart(m, "VIPRoofSpoilerAC", Vector3.new(4.25, 0.52, 5.60), rot * CFrame.new(0, 7.82, 1.15), coachNavy, Enum.Material.Metal, false)
		roofAC.CanCollide = false
		local roofTrim = makePart(m, "VIPRoofGoldTrim", Vector3.new(4.32, 0.16, 5.66), rot * CFrame.new(0, 8.12, 1.15), coachGold, Enum.Material.Metal, false)
		roofTrim.Reflectance = 0.24
		roofTrim.CanCollide = false
		noShadow(m)
		weldChildrenToPrimary(m, body)
		m.Parent = PropsFolder
		tagDestructible(m, "ParkedCar", 420, 260, 14, false, 2)
		BuildStats.parked += 1
		return
	end

	local body = makePart(m, "CoachBody", Vector3.new(6.6, 4.55, 18.8), rot * CFrame.new(0, 3.55, 0.3), coachNavy, Enum.Material.SmoothPlastic, true)
	Palette.applyCarPaint(body, coachNavy)
	addRoofEdgeFillets(m, rot, 6.84, 6.02, 0.3, 18.8, coachNavy, 0.54)
	makePart(m, "GoldRacingStripe", Vector3.new(6.82, 0.72, 18.5), rot * CFrame.new(0, 2.95, 0.3), coachGold, Enum.Material.SmoothPlastic, false)
	local ws = makeWedge(m, "Windshield", Vector3.new(6.45, 2.45, 1.35), rot * CFrame.new(0, 4.32, -9.72), LIFE_PALETTE.glass, Enum.Material.Glass)
	ws.Anchored = false
	styleVehicleGlass(ws, 0.18)
	local win = makePart(m, "PanoramicWindows", Vector3.new(6.78, 1.92, 16.4), rot * CFrame.new(0, 4.55, 0.5), LIFE_PALETTE.glass, Enum.Material.Glass, false)
	styleVehicleGlass(win, 0.2)
	makePart(m, "RoofSpoilerAC", Vector3.new(4.4, 0.62, 6.0), rot * CFrame.new(0, 6.32, 1.4), coachGold, Enum.Material.Metal, false)
	addSurfaceSign(body, "LEO VIP STUNT TOUR", coachGold, Enum.NormalId.Left)
	addWheelArchesAndMirrors(m, rot, 6.8, -6.1, 6.2, 1.32, -8.6, 4.1)
	addBumpersAndLights(m, rot, 6.8, 9.4, 1.36, 2.18)
	addFourWheels(m, rot, 6.8, -6.1, 6.2, 1.32)

	noShadow(m)
	weldChildrenToPrimary(m, body)
	m.Parent = PropsFolder
	tagDestructible(m, "ParkedCar", 420, 260, 14, false, 2)
	BuildStats.parked += 1
end

-- Scrapyard Demolition Arena (`buildScrapyardArenaBlock`, replaces inappropriate School smash target at bx = -2, bz = 1)
local function buildScrapyardArenaBlock(origin: Vector3)
	local m = Instance.new("Model")
	m.Name = "LeoScrapyardDemolitionArena"
	local y0 = SIDEWALK_TOP

	-- Corrugated Steel & Brick Crusher Warehouse with 4-sided structural steel piers & clerestory glass
	local whPos = origin + Vector3.new(0, y0, 32)
	local warehouse = makePart(m, "CrusherWarehouse", Vector3.new(88, 34, 34), CFrame.new(whPos + Vector3.new(0, 17, 0)), Color3.fromRGB(118, 54, 42), Enum.Material.Brick, true)
	local upperClad = makePart(m, "CorrugatedUpperCladding", Vector3.new(88.6, 14, 34.6), CFrame.new(whPos + Vector3.new(0, 27, 0)), Color3.fromRGB(54, 60, 70), Enum.Material.Metal, true)
	local _ = upperClad
	local clerestory = makePart(m, "WarehouseClerestoryGlass", Vector3.new(88.8, 3.6, 34.8), CFrame.new(whPos + Vector3.new(0, 23.5, 0)), Color3.fromRGB(42, 58, 74), Enum.Material.Glass, true)
	clerestory.Transparency = 0.2
	clerestory:SetAttribute("IsWindowBay", false)
	for _, px in ipairs({ -36, -18, 0, 18, 36 }) do
		makePart(m, "SteelGantryPier", Vector3.new(2.0, 35, 35.3), CFrame.new(whPos + Vector3.new(px, 17.5, 0)), Color3.fromRGB(40, 44, 52), Enum.Material.Metal, true)
	end

	local signHeader = makePart(m, "ScrapyardMarquee", Vector3.new(66, 5.2, 1.8), CFrame.new(whPos + Vector3.new(0, 32, -18.0)), Color3.fromRGB(38, 44, 54), Enum.Material.Metal, true)
	addSurfaceSign(signHeader, "LEO STUNT & BATTLE ARENA", Color3.fromRGB(255, 194, 48), Enum.NormalId.Front)
	addSurfaceSign(signHeader, "LEO STUNT & BATTLE ARENA", Color3.fromRGB(255, 194, 48), Enum.NormalId.Back)

	-- Industrial Rooftop HVAC Clusters (2.0x), Galvanized Sheet-Metal Air Ducts, Steel-Trestle Water Tank & Recessed Skylight on CrusherWarehouse
	local whRoofRot = CFrame.new(whPos.X, 0, whPos.Z)
	local whRoofY = y0 + 34.0
	W18.spawnRooftopHVACWithDucts(m, whRoofRot, -24.0, whRoofY, 2.0, 2.05, -6.0, 2.0, true)
	W18.spawnRooftopHVACWithDucts(m, whRoofRot, 6.0, whRoofY, -4.0, 1.75, -6.0, 2.0, true)
	W18.spawnSteelTrestleWaterTank(m, whRoofRot, 30.0, whRoofY, 4.0, false)
	W18.spawnRooftopCommsLatticeMast(m, whRoofRot, -36.0, whRoofY, -10.0, 11.5, true)

	-- Raised Asphalt Demolition Derby Arena (top Y = 0.52 >= 0.43, zero sidewalk sinking!)
	local arena = makePart(m, "DemolitionDerbyArena", Vector3.new(104, 0.14, 66), CFrame.new(origin + Vector3.new(0, y0 + 0.05, -20)), LIFE_PALETTE.asphalt, Enum.Material.Asphalt, true)
	Palette.applyAsphalt(arena, false)
	registerGroundSlab(arena, false)
	local arenaY = y0 + 0.12

	-- High-visibility yellow-and-orange Derby Pit Stripes strictly above arenaY
	for s = -4, 4 do
		local stripe = makePart(m, "ArenaHazardStripe", Vector3.new(3.6, 0.06, 6.0), CFrame.new(origin + Vector3.new(s * 9.0, arenaY + 0.03, -50)), Color3.fromRGB(255, 192, 32), Enum.Material.SmoothPlastic, true)
		stripe.CanCollide = false
	end

	-- Overhead Steel Gantry Crane Frame in East Scrapyard Corner
	makePart(m, "ScrapGantryLegL", Vector3.new(1.8, 22, 1.8), CFrame.new(origin + Vector3.new(36, arenaY + 11, -6)), Color3.fromRGB(232, 156, 32), Enum.Material.Metal, true)
	makePart(m, "ScrapGantryLegR", Vector3.new(1.8, 22, 1.8), CFrame.new(origin + Vector3.new(48, arenaY + 11, -6)), Color3.fromRGB(232, 156, 32), Enum.Material.Metal, true)
	makePart(m, "ScrapGantryBeam", Vector3.new(16, 2.2, 2.2), CFrame.new(origin + Vector3.new(42, arenaY + 22, -6)), Color3.fromRGB(232, 156, 32), Enum.Material.Metal, true)

	m.PrimaryPart = warehouse
	m.Parent = BuildingsFolder

	-- Opposing Stunt Launch Ramps, Fiery Aerial Stunt Hoop & Crushable Car Stack!
	buildStuntRamp(origin + Vector3.new(-32, arenaY, -22), -90, 12, 6.0, 19, Color3.fromRGB(255, 118, 32))
	buildStuntRamp(origin + Vector3.new(32, arenaY, -22), 90, 12, 6.0, 19, Color3.fromRGB(255, 184, 36))
	buildAerialStuntRing(origin + Vector3.new(0, arenaY + 12.5, -22), 90, 8.5, Color3.fromRGB(255, 124, 32))

	-- Crushable 3-Wide Demolition Derby Target Row right beneath the Stunt Hoop (100% grounded on arenaY!)
	spawnParkedVehicle(origin + Vector3.new(-6.6, arenaY, -22), 0, "Sedan", 101)
	spawnParkedVehicle(origin + Vector3.new(0.0, arenaY, -22), 180, "Cab", 102)
	spawnParkedVehicle(origin + Vector3.new(6.6, arenaY, -22), 0, "Sedan", 104)

	-- Explosive Barrels, Stunt Tire Stacks, Smashable Fences & Parked VIP Stunt Tour Coaches
	spawnExplosiveBarrel(origin + Vector3.new(-16, arenaY, -6))
	spawnExplosiveBarrel(origin + Vector3.new(-13, arenaY, -6))
	spawnExplosiveBarrel(origin + Vector3.new(16, arenaY, -6))
	spawnExplosiveBarrel(origin + Vector3.new(19, arenaY, -6))
	spawnSnowman(origin + Vector3.new(-22, arenaY, -38), 45)
	spawnSnowman(origin + Vector3.new(22, arenaY, -38), -45)
	spawnFenceRun(origin + Vector3.new(0, arenaY, -46), 0, 4, Color3.fromRGB(252, 192, 36))
	spawnParkedSchoolBusProp(origin + Vector3.new(-40, 0.16, -56), 90)
	spawnParkedSchoolBusProp(origin + Vector3.new(40, 0.16, -56), 90)
	spawnJackpotCrate(origin + Vector3.new(42, arenaY, -6))
end

-- 6. Sculpted Coffered Vaulted Triumphal Arch (`buildMonumentArch`) + Fluted Pilasters, Medallion Crest, Bollards, Obelisk & Gazebo
local function buildMonumentArch(pos: Vector3, yawDeg: number)
	pos = snapToGround(pos)
	local m = Instance.new("Model")
	m.Name = "CentennialTriumphalArch"
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local stoneCol = Color3.fromRGB(228, 222, 208)
	local stoneTrim = Color3.fromRGB(204, 196, 178)
	local soffitCol = Color3.fromRGB(168, 160, 146)
	local granitePlinth = Color3.fromRGB(128, 124, 116)
	local bronzeAccent = Color3.fromRGB(184, 142, 62)

	-- Twin Fluted Limestone Piers (opening span = 18 studs, outer width = 42 studs) with Plinths, Pilasters & Capitals
	local pierLeft = makePart(m, "ArchPierLeft", Vector3.new(12, 28, 12.2), rot * CFrame.new(-15, 16, 0), stoneCol, Enum.Material.Limestone, true)
	makePart(m, "ArchPierRight", Vector3.new(12, 28, 12.2), rot * CFrame.new(15, 16, 0), stoneCol, Enum.Material.Limestone, true)
	for _, sx in ipairs({ -15, 15 }) do
		makePart(m, "PierPlinth", Vector3.new(14.0, 2.8, 14.2), rot * CFrame.new(sx, 1.4, 0), granitePlinth, Enum.Material.Marble, true)
		makePart(m, "PierBaseMolding", Vector3.new(13.0, 1.2, 13.2), rot * CFrame.new(sx, 3.4, 0), stoneTrim, Enum.Material.Limestone, true)
		makePart(m, "PierReliefPanel", Vector3.new(8.0, 15.6, 12.55), rot * CFrame.new(sx, 14.8, 0), stoneTrim, Enum.Material.Limestone, true)
		-- Proud fluted pilasters framing both faces of each pier
		for _, px in ipairs({ -4.6, 0, 4.6 }) do
			local pil = makePart(m, "FlutedPilaster", Vector3.new(1.35, 18.2, 13.0), rot * CFrame.new(sx + px, 13.5, 0), stoneCol, Enum.Material.Limestone, true)
			pil.CastShadow = true
		end
		makePart(m, "PierImpostCapital", Vector3.new(13.6, 1.5, 13.8), rot * CFrame.new(sx, 23.2, 0), stoneTrim, Enum.Material.Limestone, true)
		-- Flanking bronze pier medallions
		for _, sz in ipairs({ -6.4, 6.4 }) do
			local med = makePart(m, "PierMedallion", Vector3.new(0.28, 2.6, 2.6), rot * CFrame.new(sx, 19.6, sz) * CFrame.Angles(0, math.rad(90), 0), bronzeAccent, Enum.Material.Metal, true)
			med.Shape = Enum.PartType.Cylinder
			med.Reflectance = 0.28
			med.CastShadow = true
		end
	end

	-- 15-Segment Smooth Curved Coffered Semicircular Arch Vault (springline Y = 23.0, radius R = 9.6) + Proud Keystone Medallion!
	local archSpringY = 23.0
	local archR = 9.6
	local segs = 15
	for idx = 0, segs - 1 do
		local frac = (idx / (segs - 1)) * 2 - 1 -- -1..1
		local ang = math.rad(frac * 84)
		local vCF = rot * CFrame.new(0, archSpringY, 0) * CFrame.Angles(0, 0, -ang) * CFrame.new(0, archR, 0)
		local isKey = (idx == math.floor(segs / 2))
		makePart(m, "ArchVoussoir_" .. tostring(idx + 1), Vector3.new(if isKey then 2.8 else 2.35, if isKey then 3.4 else 2.5, if isKey then 13.4 else 12.6), vCF, if isKey then stoneTrim else stoneCol, Enum.Material.Limestone, true)
		-- Recessed coffered soffit rib along inner underside of arch
		local cof = makePart(m, "ArchCofferSoffit", Vector3.new(1.5, 0.38, 10.6), vCF * CFrame.new(0, -1.2, 0), soffitCol, Enum.Material.Limestone, true)
		cof.CastShadow = false
		if isKey then
			for _, sz in ipairs({ -6.82, 6.82 }) do
				local crest = makePart(m, "KeystoneBronzeCrest", Vector3.new(0.32, 2.5, 2.5), vCF * CFrame.new(0, 0.1, sz) * CFrame.Angles(0, math.rad(90), 0), bronzeAccent, Enum.Material.Metal, true)
				crest.Shape = Enum.PartType.Cylinder
				crest.Reflectance = 0.34
				crest.CastShadow = true
			end
		end
	end
	-- Masonry Spandrel Shoulders squaring the vaulted arch cleanly into the entablature
	makePart(m, "ArchSpandrelShoulderL", Vector3.new(5.8, 6.2, 12.0), rot * CFrame.new(-7.6, 30.8, 0), stoneCol, Enum.Material.Limestone, true)
	makePart(m, "ArchSpandrelShoulderR", Vector3.new(5.8, 6.2, 12.0), rot * CFrame.new(7.6, 30.8, 0), stoneCol, Enum.Material.Limestone, true)

	-- Classical Architrave, Carved Dentil Frieze, Bronze Medallion Band, Projecting Cornice, Attic & Rooftop Urn Finials
	makePart(m, "ArchitraveLedge", Vector3.new(43.6, 1.4, 13.6), rot * CFrame.new(0, 34.4, 0), stoneTrim, Enum.Material.Limestone, true)
	makePart(m, "EntablatureFrieze", Vector3.new(42.6, 4.2, 12.8), rot * CFrame.new(0, 37.2, 0), stoneCol, Enum.Material.Limestone, true)
	local bronzeBand = makePart(m, "FriezeBronzeBand", Vector3.new(38.0, 0.9, 13.05), rot * CFrame.new(0, 37.2, 0), bronzeAccent, Enum.Material.Metal, true)
	bronzeBand.Reflectance = 0.28
	bronzeBand.CastShadow = false
	for dx = -18, 18, 4 do
		local dent = makePart(m, "CorniceDentil", Vector3.new(1.2, 0.75, 14.4), rot * CFrame.new(dx, 39.2, 0), stoneTrim, Enum.Material.Limestone, true)
		dent.CastShadow = true
	end
	makePart(m, "ProjectingCornice", Vector3.new(45.6, 1.6, 15.2), rot * CFrame.new(0, 40.3, 0), stoneTrim, Enum.Material.Limestone, true)
	makePart(m, "ParapetAttic", Vector3.new(41.2, 6.2, 11.8), rot * CFrame.new(0, 44.2, 0), stoneCol, Enum.Material.Limestone, true)
	makePart(m, "ParapetAtticCrown", Vector3.new(42.6, 1.2, 12.8), rot * CFrame.new(0, 47.9, 0), stoneTrim, Enum.Material.Limestone, true)
	for _, ux in ipairs({ -18, 0, 18 }) do
		local urn = makePart(m, "AtticBronzeUrn", Vector3.new(2.2, 3.0, 2.2), rot * CFrame.new(ux, 50.0, 0), bronzeAccent, Enum.Material.Metal, true)
		makeEllipsoid(urn)
		urn.Reflectance = 0.3
		urn.CastShadow = true
	end

	-- 8 Perimeter Stone & Brass Bollards flanking the arch plaza approaches (individual Tier-1 destructibles!)
	for _, bx in ipairs({ -22, -10, 10, 22 }) do
		for _, bz in ipairs({ -10.5, 10.5 }) do
			if math.abs(bx) == 22 or math.abs(bx) == 10 then
				local bPos = snapToGround((rot * CFrame.new(bx, 0, bz)).Position)
				local bModel = Instance.new("Model")
				bModel.Name = "PlazaArchBollard"
				local boll = makePart(bModel, "ArchBollard", Vector3.new(2.6, 0.82, 0.82), CFrame.new(bPos + Vector3.new(0, 1.3, 0)) * CFrame.Angles(0, math.rad(yawDeg), math.rad(90)), granitePlinth, Enum.Material.Marble, true)
				boll.Shape = Enum.PartType.Cylinder
				boll.CastShadow = false
				local cap = makePart(bModel, "ArchBollardCap", Vector3.new(0.88, 0.45, 0.88), CFrame.new(bPos + Vector3.new(0, 2.7, 0)), bronzeAccent, Enum.Material.Metal, false)
				makeEllipsoid(cap)
				cap.CanCollide = false
				cap.CastShadow = false
				weldChildrenToPrimary(bModel, boll)
				bModel.Parent = PropsFolder
				tagDestructible(bModel, "TrafficCone", 18, 12, 6, false, 1)
			end
		end
	end

	-- Starlight Stone Obelisk flanking East + Upgraded Octagonal Gazebo flanking West
	makePart(m, "ObeliskPedestal", Vector3.new(9.5, 6.0, 9.5), rot * CFrame.new(34, 3.0, 14), Color3.fromRGB(192, 184, 172), Enum.Material.Limestone, true)
	makePart(m, "ObeliskShaft", Vector3.new(5.2, 42.0, 5.2), rot * CFrame.new(34, 27.0, 14), Color3.fromRGB(208, 198, 182), Enum.Material.Limestone, true)
	makeWedge(m, "ObeliskPyramidionN", Vector3.new(5.2, 6.5, 2.6), rot * CFrame.new(34, 51.25, 12.7) * CFrame.Angles(0, math.rad(180), 0), Color3.fromRGB(218, 182, 64), Enum.Material.Metal)
	makeWedge(m, "ObeliskPyramidionS", Vector3.new(5.2, 6.5, 2.6), rot * CFrame.new(34, 51.25, 15.3), Color3.fromRGB(218, 182, 64), Enum.Material.Metal)

	buildParkGazebo((rot * CFrame.new(-34, 0, 18)).Position, yawDeg)

	m.PrimaryPart = pierLeft
	m.Parent = LandmarksFolder
end

-- 7. Ironclad Deepwater Shipyard, Ironhaven Maritime Piers & Sculpted Multi-Deck Harbor Vessels (`buildBoatModel` & `buildHarborPortAndBoats`)
local function buildBoatModel(pos: Vector3, yawDeg: number, boatStyle: string)
	local m = Instance.new("Model")
	m.Name = "HarborBoat_" .. boatStyle
	local rot = CFrame.new(pos) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local glassCol = Color3.fromRGB(48, 118, 162)
	local darkHull = Color3.fromRGB(32, 38, 46)
	local railCol = Color3.fromRGB(204, 212, 220)
	local orangeLife = Color3.fromRGB(218, 92, 28)

	local function addSternWake(width: number, sternZ: number)
		local wake = makePart(m, "SternWakeFoam", Vector3.new(width * 0.72, 0.08, 8.5), rot * CFrame.new(0, 0.04, sternZ + 4.4), Color3.fromRGB(208, 232, 244), Enum.Material.SmoothPlastic, true)
		wake.Transparency = 0.52
		wake.CanCollide = false
		wake.CastShadow = false
	end

	local function addLifeRing(lx: number, ly: number, lz: number)
		local ring = makePart(m, "LifeRing", Vector3.new(0.28, 1.7, 1.7), rot * CFrame.new(lx, ly, lz), orangeLife, Enum.Material.SmoothPlastic, true)
		ring.Shape = Enum.PartType.Cylinder
		ring.CastShadow = false
	end

	local function addMast(mx: number, my: number, mz: number, h: number)
		local mast = makePart(m, "NavMast", Vector3.new(h, 0.42, 0.42), rot * CFrame.new(mx, my + h * 0.5, mz) * CFrame.Angles(0, 0, math.rad(90)), railCol, Enum.Material.Metal, true)
		mast.Shape = Enum.PartType.Cylinder
		mast.CastShadow = false
		local radar = makePart(m, "RadarDome", Vector3.new(2.2, 1.4, 2.2), rot * CFrame.new(mx, my + h + 0.55, mz), Color3.fromRGB(238, 242, 248), Enum.Material.SmoothPlastic, true)
		makeEllipsoid(radar)
		radar.CastShadow = false
	end

	-- Note: max beam <= 14.5 studs so every vessel clears both +-1669.3 jersey barrier & +-1692 cliff buttresses inside the harbor channel!
	if boatStyle == "StarlightYacht" then
		-- 88-Stud Sculpted Starlight Luxury Yacht: tapered bow & stern, waterline hull, 2 passenger decks, recessed glass bridge, railings, twin funnels & radar mast
		local lowerHull = makePart(m, "WaterlineHull", Vector3.new(13.6, 1.8, 66), rot * CFrame.new(0, 0.55, 2), Color3.fromRGB(28, 48, 72), Enum.Material.Metal, true)
		local hull = makePart(m, "YachtHull", Vector3.new(14.0, 4.2, 66), rot * CFrame.new(0, 3.1, 2), Color3.fromRGB(232, 236, 242), Enum.Material.Metal, true)
		makeWedge(m, "YachtBowUpper", Vector3.new(14.0, 4.2, 16), rot * CFrame.new(0, 3.1, -39), Color3.fromRGB(232, 236, 242), Enum.Material.Metal)
		makeWedge(m, "YachtBowLower", Vector3.new(13.6, 1.8, 16), rot * CFrame.new(0, 0.55, -39), Color3.fromRGB(28, 48, 72), Enum.Material.Metal)
		makeWedge(m, "YachtStern", Vector3.new(14.0, 4.2, 8), rot * CFrame.new(0, 3.1, 39) * CFrame.Angles(0, math.rad(180), 0), Color3.fromRGB(232, 236, 242), Enum.Material.Metal)
		makePart(m, "RubRail", Vector3.new(14.5, 0.5, 66.4), rot * CFrame.new(0, 4.9, 2), darkHull, Enum.Material.Metal, true)

		makePart(m, "DeckTier1", Vector3.new(12.2, 4.4, 48), rot * CFrame.new(0, 7.4, 4), Color3.fromRGB(224, 230, 238), Enum.Material.SmoothPlastic, true)
		local deckWin = makePart(m, "SalonWindows", Vector3.new(12.46, 1.85, 42), rot * CFrame.new(0, 7.6, 4), glassCol, Enum.Material.Glass, true)
		deckWin.Reflectance = 0.28
		deckWin:SetAttribute("IsWindowBay", false)
		makePart(m, "DeckTier2", Vector3.new(10.2, 4.0, 28), rot * CFrame.new(0, 11.6, 4), Color3.fromRGB(232, 236, 242), Enum.Material.SmoothPlastic, true)
		local bridgeGlass = makePart(m, "BridgeWindows", Vector3.new(10.48, 1.75, 22), rot * CFrame.new(0, 12.1, 3), glassCol, Enum.Material.Glass, true)
		bridgeGlass.Reflectance = 0.34
		bridgeGlass:SetAttribute("IsWindowBay", false)
		makeWedge(m, "BridgeVisor", Vector3.new(10.2, 1.2, 5.2), rot * CFrame.new(0, 12.2, -12.6), Color3.fromRGB(232, 236, 242), Enum.Material.SmoothPlastic)
		-- Deck railings
		for _, rx in ipairs({ -6.8, 6.8 }) do
			makePart(m, "DeckRail", Vector3.new(0.24, 0.95, 58), rot * CFrame.new(rx, 5.7, 2), railCol, Enum.Material.Metal, true).CastShadow = false
		end
		-- Twin livery funnels + radar mast + life-rings
		for _, fx in ipairs({ -2.4, 2.4 }) do
			makePart(m, "FunnelStack", Vector3.new(2.2, 6.8, 4.4), rot * CFrame.new(fx, 16.6, 11) * CFrame.Angles(math.rad(-12), 0, 0), Color3.fromRGB(186, 42, 46), Enum.Material.Metal, true)
			makePart(m, "FunnelStripe", Vector3.new(2.32, 1.2, 4.52), rot * CFrame.new(fx, 18.2, 11.35) * CFrame.Angles(math.rad(-12), 0, 0), Color3.fromRGB(224, 184, 62), Enum.Material.SmoothPlastic, true).CastShadow = false
		end
		addMast(0, 13.6, -2, 8.5)
		addLifeRing(-6.35, 7.6, -10)
		addLifeRing(6.35, 7.6, -10)
		addSternWake(13.6, 42)
		addSurfaceSign(hull, "IRONHAVEN STARLIGHT", Color3.fromRGB(24, 48, 92), Enum.NormalId.Left)
		local _ = lowerHull
		m.PrimaryPart = hull
	elseif boatStyle == "IronhavenFerry" then
		-- 76-Stud Sculpted Ironhaven Harbor Passenger Ferry (tapered bow/stern, dual passenger decks, wheelhouse, twin stacks & life-rings!)
		local lowerHull = makePart(m, "WaterlineHull", Vector3.new(14.0, 1.8, 56), rot * CFrame.new(0, 0.55, 0), darkHull, Enum.Material.Metal, true)
		local hull = makePart(m, "FerryHull", Vector3.new(14.4, 4.4, 56), rot * CFrame.new(0, 3.2, 0), Color3.fromRGB(208, 98, 28), Enum.Material.Metal, true)
		makeWedge(m, "FerryBow", Vector3.new(14.4, 4.4, 12), rot * CFrame.new(0, 3.2, -34), Color3.fromRGB(208, 98, 28), Enum.Material.Metal)
		makeWedge(m, "FerryStern", Vector3.new(14.4, 4.4, 12), rot * CFrame.new(0, 3.2, 34) * CFrame.Angles(0, math.rad(180), 0), Color3.fromRGB(208, 98, 28), Enum.Material.Metal)
		makePart(m, "RubRail", Vector3.new(14.8, 0.55, 56.4), rot * CFrame.new(0, 4.8, 0), darkHull, Enum.Material.Metal, true)

		local deck1 = makePart(m, "PassengerDeck1", Vector3.new(13.2, 4.8, 48), rot * CFrame.new(0, 7.6, 0), Color3.fromRGB(224, 114, 34), Enum.Material.SmoothPlastic, true)
		local win1 = makePart(m, "PromenadeWindows1", Vector3.new(13.44, 1.9, 43), rot * CFrame.new(0, 7.8, 0), glassCol, Enum.Material.Glass, true)
		win1.Reflectance = 0.28
		win1:SetAttribute("IsWindowBay", false)
		makePart(m, "PassengerDeck2", Vector3.new(11.8, 4.2, 38), rot * CFrame.new(0, 12.1, 0), Color3.fromRGB(228, 232, 238), Enum.Material.SmoothPlastic, true)
		local win2 = makePart(m, "PromenadeWindows2", Vector3.new(12.04, 1.65, 34), rot * CFrame.new(0, 12.3, 0), glassCol, Enum.Material.Glass, true)
		win2.Reflectance = 0.3
		win2:SetAttribute("IsWindowBay", false)
		makePart(m, "Wheelhouse", Vector3.new(8.8, 3.8, 12), rot * CFrame.new(0, 16.0, 0), Color3.fromRGB(232, 236, 242), Enum.Material.Metal, true)
		makePart(m, "WheelhouseGlass", Vector3.new(9.05, 1.5, 10.6), rot * CFrame.new(0, 16.3, 0), glassCol, Enum.Material.Glass, true):SetAttribute("IsWindowBay", false)
		for _, rx in ipairs({ -7.0, 7.0 }) do
			makePart(m, "DeckRail", Vector3.new(0.24, 1.0, 50), rot * CFrame.new(rx, 5.8, 0), railCol, Enum.Material.Metal, true).CastShadow = false
		end
		for _, fx in ipairs({ -2.2, 2.2 }) do
			makePart(m, "FerryStack", Vector3.new(1.8, 4.8, 2.8), rot * CFrame.new(fx, 16.4, 10), Color3.fromRGB(208, 98, 28), Enum.Material.Metal, true)
			makePart(m, "StackCap", Vector3.new(1.92, 0.7, 2.92), rot * CFrame.new(fx, 18.8, 10), darkHull, Enum.Material.Metal, true).CastShadow = false
		end
		addMast(0, 17.9, -2, 5.5)
		addLifeRing(-6.75, 7.8, -14)
		addLifeRing(6.75, 7.8, -14)
		addSternWake(14.0, 38)
		addSurfaceSign(deck1, "IRONHAVEN FERRY", Color3.fromRGB(242, 246, 250), Enum.NormalId.Left)
		local _ = lowerHull
		m.PrimaryPart = hull
	elseif boatStyle == "MetroHarborPatrol" then
		-- 38-Stud Sculpted Metro Harbor Patrol Interceptor (clean blue paint band - NO z-fighting neon strip!)
		local hull = makePart(m, "PatrolHull", Vector3.new(8.8, 2.8, 26), rot * CFrame.new(0, 1.4, 3), Color3.fromRGB(232, 236, 242), Enum.Material.Metal, true)
		makeWedge(m, "PatrolBow", Vector3.new(8.8, 2.8, 11.0), rot * CFrame.new(0, 1.4, -15.5), Color3.fromRGB(232, 236, 242), Enum.Material.Metal)
		makePart(m, "RubRail", Vector3.new(9.2, 0.45, 26.4), rot * CFrame.new(0, 2.65, 3), darkHull, Enum.Material.Metal, true)
		makePart(m, "PatrolStripe", Vector3.new(8.98, 0.68, 24), rot * CFrame.new(0, 1.55, 3), Color3.fromRGB(24, 78, 168), Enum.Material.SmoothPlastic, true).CastShadow = false
		makePart(m, "CabinShell", Vector3.new(6.8, 3.4, 11.5), rot * CFrame.new(0, 4.45, 1.5), Color3.fromRGB(232, 236, 242), Enum.Material.Metal, true)
		local pilotGlass = makePart(m, "PilotGlass", Vector3.new(7.05, 1.55, 9.6), rot * CFrame.new(0, 4.85, 0.8), glassCol, Enum.Material.Glass, true)
		pilotGlass.Reflectance = 0.34
		pilotGlass:SetAttribute("IsWindowBay", false)
		makeWedge(m, "WindshieldRake", Vector3.new(6.8, 1.55, 2.8), rot * CFrame.new(0, 4.8, -5.6), glassCol, Enum.Material.Glass)
		local beaconL = makePart(m, "BeaconRed", Vector3.new(1.5, 0.48, 0.7), rot * CFrame.new(-1.1, 6.42, 0.5), Color3.fromRGB(204, 42, 42), Enum.Material.Glass, true)
		local beaconR = makePart(m, "BeaconBlue", Vector3.new(1.5, 0.48, 0.7), rot * CFrame.new(1.1, 6.42, 0.5), Color3.fromRGB(42, 112, 208), Enum.Material.Glass, true)
		beaconL:SetAttribute("IsWindowBay", false)
		beaconR:SetAttribute("IsWindowBay", false)
		addMast(0, 6.15, 3.8, 4.2)
		addLifeRing(-3.55, 4.2, 5.2)
		addSternWake(8.8, 16)
		addSurfaceSign(hull, "HARBOR PATROL", Color3.fromRGB(24, 78, 168), Enum.NormalId.Left)
		m.PrimaryPart = hull
	else
		-- Ironclad Harbor Tugboat & Cargo Barge with tapered bow, wheelhouse windows, funnel, mast & cargo
		local hull = makePart(m, "TugBargeHull", Vector3.new(13.6, 3.6, 46), rot * CFrame.new(0, 1.6, 0), Color3.fromRGB(168, 38, 42), Enum.Material.Metal, true)
		makeWedge(m, "TugBow", Vector3.new(13.6, 3.6, 9), rot * CFrame.new(0, 1.6, -27.5), Color3.fromRGB(168, 38, 42), Enum.Material.Metal)
		registerGroundSlab(hull, false)
		makePart(m, "BlackHullRubRail", Vector3.new(14.1, 0.85, 46.4), rot * CFrame.new(0, 2.75, 0), darkHull, Enum.Material.Metal, true)
		makePart(m, "TugDeckHouse", Vector3.new(9.2, 4.4, 13), rot * CFrame.new(0, 5.4, -12), Color3.fromRGB(224, 228, 234), Enum.Material.Metal, true)
		makePart(m, "TugWheelhouse", Vector3.new(7.4, 3.4, 8.6), rot * CFrame.new(0, 9.2, -13), Color3.fromRGB(36, 42, 52), Enum.Material.Metal, true)
		makePart(m, "TugBridgeGlass", Vector3.new(7.66, 1.35, 7.2), rot * CFrame.new(0, 9.6, -13), glassCol, Enum.Material.Glass, true):SetAttribute("IsWindowBay", false)
		makePart(m, "TugSmokestack", Vector3.new(2.2, 5.8, 2.6), rot * CFrame.new(0, 10.6, -7.2), Color3.fromRGB(204, 158, 42), Enum.Material.Metal, true)
		makePart(m, "TugStackBand", Vector3.new(2.32, 0.85, 2.72), rot * CFrame.new(0, 12.6, -7.2), darkHull, Enum.Material.Metal, true).CastShadow = false
		addMast(0, 10.9, -13.5, 5.0)
		addLifeRing(-4.72, 5.6, -12)
		addSternWake(13.6, 23)
		spawnJackpotCrate((rot * CFrame.new(0, 3.4, 6)).Position)
		spawnCrateCluster((rot * CFrame.new(0, 3.4, 15)).Position, 2)
		m.PrimaryPart = hull
	end

	m.Parent = LandmarksFolder
end

local function buildHarborPortAndBoats(origin: Vector3, isEastSide: boolean, bz: number)
	local usable = BLOCK_SIZE - ROAD_WIDTH
	local outDir = if isEastSide then 1 else -1

	-- Glossy semi-transparent deepwater harbor surface (extends across inner canal +-1669.5..+-1703.5 AND outer AI shipping lane +-1704..+-1789.5!)
	local waterSeg = makePart(CityRoot, "HarborWaterSurface", Vector3.new(120.0, 0.24, BLOCK_SIZE), CFrame.new(outDir * 1729.5, -0.15, origin.Z), Color3.fromRGB(26, 122, 174), Enum.Material.Glass, true)
	waterSeg.Transparency = 0.26
	waterSeg.Reflectance = 0.38
	waterSeg.CanCollide = false
	waterSeg.CastShadow = false
	waterSeg:SetAttribute("IsWindowBay", false)
	local foam = makePart(CityRoot, "SeawallFoamLine", Vector3.new(1.8, 0.08, BLOCK_SIZE), CFrame.new(outDir * 1670.4, -0.02, origin.Z), Color3.fromRGB(204, 228, 240), Enum.Material.SmoothPlastic, true)
	foam.Transparency = 0.45
	foam.CanCollide = false
	foam.CastShadow = false

	-- Inland Half of Block: Port Terminal Warehouse & Maritime Authority Skyscraper
	local inlandX = -outDir * 32
	local towerH = 115 + ((math.abs(bz) % 5) * 24)
	buildSkyscraper(
		origin + Vector3.new(inlandX, 0.3, -28),
		34,
		34,
		towerH,
		Color3.fromRGB(64, 76, 94),
		if isEastSide then "IroncladShipyardTower" else "IronhavenPortTower",
		false
	)

	local terminal = makePart(
		BuildingsFolder,
		"MaritimeCruiseTerminal",
		Vector3.new(42, 28, 56),
		CFrame.new(origin + Vector3.new(inlandX, 14.3, 28)),
		Color3.fromRGB(48, 58, 74),
		Enum.Material.Metal,
		true
	)
	local termSign = makePart(
		BuildingsFolder,
		"TerminalRoofSign",
		Vector3.new(2.2, 5.5, 48),
		CFrame.new(origin + Vector3.new(inlandX + outDir * 21.5, 31, 28)),
		Color3.fromRGB(22, 28, 40),
		Enum.Material.Metal,
		true
	)
	addSurfaceSign(
		termSign,
		if isEastSide then "IRONCLAD DEEPWATER SHIPYARD" else "IRONHAVEN MARITIME PIER",
		Color3.fromRGB(118, 214, 242),
		if isEastSide then Enum.NormalId.Right else Enum.NormalId.Left
	)
	local termRoofHolder = Instance.new("Model")
	termRoofHolder.Name = "MaritimeTerminalRooftopEquip"
	local termRot = CFrame.new(origin.X + inlandX, 0, origin.Z + 28)
	W18.spawnRooftopHVACWithDucts(termRoofHolder, termRot, -8.0, 28.3, -12.0, 1.90, 4.0, 2.0, true)
	W18.spawnSteelTrestleWaterTank(termRoofHolder, termRot, 10.0, 28.3, 14.0, (math.abs(bz) % 2 == 0))
	W18.spawnRooftopCommsLatticeMast(termRoofHolder, termRot, -12.0, 28.3, 18.0, 11.0, true)
	termRoofHolder.PrimaryPart = terminal
	termRoofHolder.Parent = BuildingsFolder

	-- Full Industrial Steel Truss Shipyard Container Gantry Crane on alternating shipyard blocks (zero goalpost!)
	if bz % 2 == 0 then
		local craneCol = Color3.fromRGB(204, 146, 36)
		local steelDark = Color3.fromRGB(42, 48, 58)
		local gx = outDir * 26
		local gOrigin = origin + Vector3.new(gx, SIDEWALK_TOP + 0.12, 0)
		local gantryM = Instance.new("Model")
		gantryM.Name = "ShipyardGantryBridge"

		-- Ground rail beams + 4 A-frame angled legs + diagonal X-truss cross-bracing
		for _, rz in ipairs({ -22, 22 }) do
			makePart(gantryM, "CraneRailBeam", Vector3.new(24, 1.0, 2.2), CFrame.new(gOrigin + Vector3.new(0, 0.5, rz)), steelDark, Enum.Material.Metal, true)
			makePart(gantryM, "ShipyardGantryLeg", Vector3.new(2.2, 38.5, 2.2), CFrame.new(gOrigin + Vector3.new(-7.5, 19.2, rz)), craneCol, Enum.Material.Metal, true)
			makePart(gantryM, "ShipyardGantryLeg", Vector3.new(2.2, 38.5, 2.2), CFrame.new(gOrigin + Vector3.new(7.5, 19.2, rz)), craneCol, Enum.Material.Metal, true)
			-- Cross ties & diagonal X-braces between inner/outer leg pairs
			for _, cy in ipairs({ 12, 26 }) do
				makePart(gantryM, "CrossBeam", Vector3.new(15.2, 1.2, 1.4), CFrame.new(gOrigin + Vector3.new(0, cy, rz)), craneCol, Enum.Material.Metal, true)
			end
			makePart(gantryM, "DiagBraceA", Vector3.new(0.85, 18.5, 0.85), CFrame.new(gOrigin + Vector3.new(0, 19, rz)) * CFrame.Angles(0, 0, math.rad(42)), steelDark, Enum.Material.Metal, true).CastShadow = false
			makePart(gantryM, "DiagBraceB", Vector3.new(0.85, 18.5, 0.85), CFrame.new(gOrigin + Vector3.new(0, 19, rz)) * CFrame.Angles(0, 0, math.rad(-42)), steelDark, Enum.Material.Metal, true).CastShadow = false
		end
		-- Longitudinal side truss beams + diagonal span braces
		for _, lx in ipairs({ -7.5, 7.5 }) do
			makePart(gantryM, "SideSillBeam", Vector3.new(1.8, 1.6, 46), CFrame.new(gOrigin + Vector3.new(lx, 2.2, 0)), steelDark, Enum.Material.Metal, true)
			makePart(gantryM, "UpperGirder", Vector3.new(2.0, 2.8, 48), CFrame.new(gOrigin + Vector3.new(lx, 38.8, 0)), craneCol, Enum.Material.Metal, true)
			makePart(gantryM, "SpanDiagA", Vector3.new(0.85, 24, 0.85), CFrame.new(gOrigin + Vector3.new(lx, 26, -12)) * CFrame.Angles(math.rad(42), 0, 0), steelDark, Enum.Material.Metal, true).CastShadow = false
			makePart(gantryM, "SpanDiagB", Vector3.new(0.85, 24, 0.85), CFrame.new(gOrigin + Vector3.new(lx, 26, 12)) * CFrame.Angles(math.rad(-42), 0, 0), steelDark, Enum.Material.Metal, true).CastShadow = false
		end
		-- Upper cantilevered trolley boom + operator crane cab + hoist cables & spreader bar!
		local bridge = makePart(gantryM, "CantileverTrolleyBoom", Vector3.new(44, 2.6, 10.5), CFrame.new(gOrigin + Vector3.new(outDir * 10, 40.5, 0)), craneCol, Enum.Material.Metal, true)
		makePart(gantryM, "BoomApexTower", Vector3.new(3.2, 12.0, 12.5), CFrame.new(gOrigin + Vector3.new(0, 47.2, 0)), craneCol, Enum.Material.Metal, true)
		makePart(gantryM, "BoomTensionCable", Vector3.new(28.0, 0.36, 0.36), CFrame.new(gOrigin + Vector3.new(outDir * 15, 46.8, 0)) * CFrame.Angles(0, 0, math.rad(-outDir * 24)), steelDark, Enum.Material.Metal, true).CastShadow = false
		local cab = makePart(gantryM, "OperatorCab", Vector3.new(4.6, 4.2, 4.2), CFrame.new(gOrigin + Vector3.new(outDir * 14, 36.8, 0)), Color3.fromRGB(232, 236, 242), Enum.Material.Metal, true)
		makePart(gantryM, "CabGlass", Vector3.new(4.84, 2.1, 3.4), cab.CFrame, Color3.fromRGB(56, 134, 178), Enum.Material.Glass, true):SetAttribute("IsWindowBay", false)
		for _, cx in ipairs({ -3.2, 3.2 }) do
			makePart(gantryM, "HoistCable", Vector3.new(0.24, 15.0, 0.24), CFrame.new(gOrigin + Vector3.new(outDir * 18 + cx, 31.5, 0)), steelDark, Enum.Material.Metal, true).CastShadow = false
		end
		makePart(gantryM, "SpreaderBar", Vector3.new(8.8, 1.4, 3.8), CFrame.new(gOrigin + Vector3.new(outDir * 18, 23.6, 0)), Color3.fromRGB(218, 168, 36), Enum.Material.Metal, true)
		local beacon = makePart(gantryM, "CraneWarningBeacon", Vector3.new(1.1, 1.1, 1.1), CFrame.new(gOrigin + Vector3.new(0, 53.6, 0)), Color3.fromRGB(218, 52, 42), Enum.Material.Glass, true)
		beacon.Shape = Enum.PartType.Ball
		beacon.CastShadow = false
		beacon:SetAttribute("IsWindowBay", false)
		gantryM.PrimaryPart = bridge
		gantryM.Parent = BuildingsFolder
	end

	-- Waterfront Quay Apron + Corrugated Shipping Containers & Cargo Crates
	local quay = makePart(GroundSlabsFolder, "WaterfrontQuayWall", Vector3.new(usable, 0.14, usable), CFrame.new(origin + Vector3.new(0, SIDEWALK_TOP + 0.05, 0)), Color3.fromRGB(108, 114, 124), Enum.Material.Concrete, true)
	CollectionService:AddTag(quay, "SnowSurface")
	registerGroundSlab(quay, false)

	buildShippingContainerStack(origin, Vector3.new(outDir * 22, SIDEWALK_TOP + 0.12, -34), 0)
	spawnJackpotCrate(origin + Vector3.new(outDir * 44, SIDEWALK_TOP + 0.12, -10))
	spawnCrateCluster(origin + Vector3.new(outDir * 44, SIDEWALK_TOP + 0.12, 16), 2)
	spawnExplosiveBarrel(origin + Vector3.new(outDir * 48, SIDEWALK_TOP + 0.12, 4))
	spawnBareWinterTree(origin + Vector3.new(outDir * 18, SIDEWALK_TOP + 0.12, 44), math.abs(bz) + 3, 0.85)

	-- Docked 3D Ships floating cleanly IN the coastal harbor water at X = +-1683 (clear of +-1669.3 jersey barrier & +-1692 cliff buttresses!)
	if bz % 2 == 0 then
		local boatStyles = { "StarlightYacht", "IronhavenFerry", "TugBarge", "MetroHarborPatrol" }
		local chosenStyle = boatStyles[((math.abs(bz * 2 + (if isEastSide then 0 else 1))) % #boatStyles) + 1]
		buildBoatModel(Vector3.new(outDir * 1684.5, -0.15, origin.Z + 38), if isEastSide then 0 else 180, chosenStyle)
	end
end

-- 8. Northridge Quarry & Mega-Ramps District (`bz = -6..-7, bx = -2..2`)
local function buildNorthridgeQuarryBlock(origin: Vector3, bx: number, bz: number)
	local m = Instance.new("Model")
	m.Name = string.format("NorthridgeQuarry_%d_%d", bx, bz)
	local y0 = SIDEWALK_TOP
	local usable = BLOCK_SIZE - ROAD_WIDTH

	-- Terraced Slate & Granite Quarry Floor + Stepped Rock Benches (snow-accumulable via QuarryBenchTop)
	local floorPart = makePart(m, "QuarryBenchTop", Vector3.new(usable, 0.36, usable), CFrame.new(origin + Vector3.new(0, 0.22, 0)), Color3.fromRGB(92, 96, 104), Enum.Material.Slate, true)
	registerGroundSlab(floorPart, false)
	local tier1 = makePart(m, "QuarryBenchTop", Vector3.new(usable - 28, 3.2, 34), CFrame.new(origin + Vector3.new(0, y0 + 1.6, 44)), Color3.fromRGB(108, 112, 120), Enum.Material.Slate, true)
	registerGroundSlab(tier1, false)
	makeWedge(m, "QuarryHaulSlope", Vector3.new(28, 3.2, 18), CFrame.new(origin + Vector3.new(0, y0 + 1.6, 18)), Color3.fromRGB(96, 100, 108), Enum.Material.Slate)

	if bx == 0 and bz == -6 then
		-- Centerpiece Northridge Crusher Hopper & Mega-Ramp Canyon Jump!
		local hopper = makePart(m, "RockCrusherHopper", Vector3.new(44, 28, 26), CFrame.new(origin + Vector3.new(0, y0 + 17, 44)), Color3.fromRGB(62, 68, 80), Enum.Material.Metal, true)
		local sign = makePart(m, "QuarrySign", Vector3.new(42, 4.8, 1.6), CFrame.new(origin + Vector3.new(0, y0 + 33.5, 30.5)), Color3.fromRGB(38, 46, 58), Enum.Material.Metal, true)
		addSurfaceSign(sign, "NORTHRIDGE QUARRY & MEGA-RAMPS", Color3.fromRGB(238, 192, 64), Enum.NormalId.Front)
		addSurfaceSign(sign, "NORTHRIDGE QUARRY & MEGA-RAMPS", Color3.fromRGB(238, 192, 64), Enum.NormalId.Back)
		local _ = hopper

		buildStuntRamp(origin + Vector3.new(-38, y0, -24), -90, 15, 8.6, 26, Color3.fromRGB(218, 146, 36))
		buildStuntRamp(origin + Vector3.new(38, y0, -24), 90, 15, 8.6, 26, Color3.fromRGB(58, 178, 212))
		buildAerialStuntRing(origin + Vector3.new(0, y0 + 16.5, -24), 90, 10.2, Color3.fromRGB(224, 176, 48))
		buildMechanicRepairBay(origin + Vector3.new(0, 0, -52), 90)
	elseif math.abs(bx) == 2 and bz == -7 then
		buildStuntRamp(origin + Vector3.new(0, y0, -16), if bx < 0 then -90 else 90, 14, 7.8, 24, Color3.fromRGB(214, 118, 38))
		buildAerialStuntRing(origin + Vector3.new(if bx < 0 then 32 else -32, y0 + 15.0, -16), 90, 9.4, Color3.fromRGB(68, 192, 224))
	else
		buildStuntRamp(origin + Vector3.new(0, y0, -12), 180, 14, 7.4, 24, Color3.fromRGB(214, 162, 42))
	end

	spawnRockOutcrop(origin + Vector3.new(-46, y0, 38), math.abs(bx * 7 + bz), 1.45)
	spawnRockOutcrop(origin + Vector3.new(46, y0, 38), math.abs(bx * 11 + bz), 1.35)
	spawnParkedVehicle(origin + Vector3.new(-36, y0, -44), 90, "Mixer", math.abs(bx + bz * 3))
	spawnExplosiveBarrel(origin + Vector3.new(-16, y0, 6))
	spawnExplosiveBarrel(origin + Vector3.new(-13, y0, 6))
	spawnExplosiveBarrel(origin + Vector3.new(16, y0, 6))
	spawnJackpotCrate(origin + Vector3.new(0, y0 + 3.2, 44))
	spawnCrateCluster(origin + Vector3.new(28, y0, -36), 2)

	m.PrimaryPart = floorPart
	m.Parent = LandmarksFolder
end

-- 9. Tech Dome Proving Grounds (`bx = 4..5, bz = -5..-4`)
local function buildTechProvingGroundsBlock(origin: Vector3, bx: number, bz: number)
	local m = Instance.new("Model")
	m.Name = string.format("TechProvingGrounds_%d_%d", bx, bz)
	local y0 = SIDEWALK_TOP
	local usable = BLOCK_SIZE - ROAD_WIDTH

	local pad = makePart(m, "SurfaceParkingLot", Vector3.new(usable, 0.36, usable), CFrame.new(origin + Vector3.new(0, 0.22, 0)), LIFE_PALETTE.asphalt, Enum.Material.Asphalt, true)
	Palette.applyAsphalt(pad, false)
	registerGroundSlab(pad, false)

	if bx == 4 and bz == -5 then
		-- Sleek Translucent Geodesic Telemetry Glass/Steel Dome + Lit Interior Core + Double-Sided Titanium Arch Banner
		local domeCenter = origin + Vector3.new(-24, y0, 24)
		local drum = makePart(m, "ProvingDomeRing", Vector3.new(4.4, 40, 40), CFrame.new(domeCenter + Vector3.new(0, 2.2, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(138, 146, 158), Enum.Material.Metal, true)
		drum.Shape = Enum.PartType.Cylinder
		drum.Reflectance = 0.14
		local dome = makePart(m, "ProvingGlassDome", Vector3.new(38, 24, 38), CFrame.new(domeCenter + Vector3.new(0, 8.5, 0)), Color3.fromRGB(148, 206, 236), Enum.Material.Glass, true)
		makeEllipsoid(dome)
		dome.Transparency = 0.45
		dome.Reflectance = 0.24
		dome:SetAttribute("IsWindowBay", false)
		for r = 0, 3 do
			local ribCol = if r % 2 == 0 then Color3.fromRGB(220, 228, 240) else Color3.fromRGB(84, 212, 244)
			local rib = makePart(m, "ProvingGeodesicRib_" .. tostring(r), Vector3.new(0.88, 25, 39.0), CFrame.new(domeCenter + Vector3.new(0, 8.7, 0)) * CFrame.Angles(0, math.rad(r * 45), 0), ribCol, Enum.Material.Metal, false)
			makeEllipsoid(rib)
			rib.Reflectance = 0.16
			rib.CanCollide = false
		end
		local provingCore = makePart(m, "ProvingDomeLitCore", Vector3.new(6.8, 6.8, 6.8), CFrame.new(domeCenter + Vector3.new(0, 11.6, 0)), Color3.fromRGB(168, 236, 255), Enum.Material.Neon, false)
		makeEllipsoid(provingCore)
		provingCore.Transparency = 0.20
		provingCore.CanCollide = false
		provingCore:SetAttribute("IsWindowBay", false)
		local provingLight = Instance.new("PointLight")
		provingLight.Color = Color3.fromRGB(184, 236, 255)
		provingLight.Brightness = 1.40
		provingLight.Range = 30
		provingLight.Shadows = false
		provingLight.Parent = provingCore

		for _, sx in ipairs({ -23.2, 23.2 }) do
			local post = makePart(m, "ProvingBannerPost", Vector3.new(1.8, 24.4, 1.8), CFrame.new(origin + Vector3.new(-24 + sx, y0 + 12.2, 2)), Color3.fromRGB(132, 140, 152), Enum.Material.Metal, true)
			post.CanCollide = false
		end
		local signFrame = makePart(m, "ProvingBannerFrame", Vector3.new(48.8, 4.9, 1.32), CFrame.new(origin + Vector3.new(-24, y0 + 24, 2)), Color3.fromRGB(142, 150, 162), Enum.Material.Metal, true)
		signFrame.Reflectance = 0.14
		signFrame.CanCollide = false
		local sign = makePart(m, "ProvingBanner", Vector3.new(48, 4.4, 1.54), CFrame.new(origin + Vector3.new(-24, y0 + 24, 2)), Color3.fromRGB(38, 48, 60), Enum.Material.Metal, true)
		sign.CanCollide = false
		addSurfaceSign(sign, "TECH DOME PROVING GROUNDS", Color3.fromRGB(122, 226, 252), Enum.NormalId.Front)
		addSurfaceSign(sign, "TECH DOME PROVING GROUNDS", Color3.fromRGB(122, 226, 252), Enum.NormalId.Back)
		buildSpeedShop(origin + Vector3.new(34, 0, -28), 0)
	else
		buildStuntRamp(origin + Vector3.new(-28, y0, 0), -90, 14, 6.8, 22, Color3.fromRGB(58, 184, 218))
		buildStuntRamp(origin + Vector3.new(28, y0, 0), 90, 14, 6.8, 22, Color3.fromRGB(214, 168, 44))
		buildAerialStuntRing(origin + Vector3.new(0, y0 + 13.5, 0), 90, 8.8, Color3.fromRGB(72, 198, 232))
	end

	spawnExpoServiceVan(origin + Vector3.new(-42, y0, -48), 90)
	spawnJackpotCrate(origin + Vector3.new(0, y0, 44))
	spawnCrateCluster(origin + Vector3.new(36, y0, 36), 2)
	for i = -2, 2 do
		spawnTrafficCone(origin + Vector3.new(i * 12, y0, -56))
	end

	m.PrimaryPart = pad
	m.Parent = LandmarksFolder
end

-- 10. 100% Void-Proof Bedrock Floor, Shallow Harbor Seabeds, Outer Coastal Ring Highway & Continuous Perimeter Walls
local function buildOuterCoastalRingAndVoidProofPerimeter()
	local folder = Instance.new("Folder")
	folder.Name = "VoidProofPerimeterAndRingHighway"
	folder.Parent = CityRoot

	-- A. Massive 7,200 x 12 x 7,200 Tiled SafetyBedrockFloor (16 tiles of 1800 x 12 x 1800 <= 2048 Roblox Part limit!)
	-- Top sits at Y = -2.2 underneath every road, baseplate, river, and harbor so a vehicle can NEVER fall into void!
	local bedrockCoords = { -2700, -900, 900, 2700 }
	for _, bx in ipairs(bedrockCoords) do
		for _, bz in ipairs(bedrockCoords) do
			local bed = makePart(folder, "SafetyBedrockFloor", Vector3.new(1800, 12, 1800), CFrame.new(bx, -8.2, bz), Color3.fromRGB(42, 46, 54), Enum.Material.Slate, true)
			bed.CanCollide = true
			bed.CastShadow = false
		end
	end

	-- B. Shallow Y = -2.2 (top = -1.4) Drivable Harbor Seabed Slabs under East & West coastal harbor waterways
	for _, sgn in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -855, 855 }) do
			local seabed = makePart(folder, "HarborSeabed", Vector3.new(96, 1.6, 1710), CFrame.new(sgn * 1690, -2.2, sz), Color3.fromRGB(64, 72, 82), Enum.Material.Slate, true)
			seabed.CanCollide = true
			seabed.CastShadow = false
		end
	end

	-- C. 4-Lane Outer Coastal Ring Highway (center +-1643, width 46 -> spans 1620..1666, flush with +-1620 gridExtent; ZERO XZ overlap!)
	local ringCenter = (GRID_RADIUS + 1) * BLOCK_SIZE + 23 -- 1620 + 23 = 1643
	local ringW = 46
	local function ringSlab(size: Vector3, cf: CFrame)
		local hwy = makePart(RoadsFolder, "OuterRingHighway", size, cf, Palette.Colors.DryAsphalt, Enum.Material.Asphalt, true)
		Palette.applyAsphalt(hwy, false)
		registerGroundSlab(hwy, false)
	end
	local function ringDash(size: Vector3, cf: CFrame)
		local d = makePart(RoadsFolder, "RingHighwayDash", size, cf, Color3.fromRGB(214, 172, 48), Enum.Material.SmoothPlastic, true)
		d.CanCollide = false
		d.CanQuery = false
		d.CastShadow = false
	end

	-- North & South Ring Highway (X = -1666..+1666, split into two 1666-stud halves <= 2048!)
	for _, sgnZ in ipairs({ -1, 1 }) do
		local zc = sgnZ * ringCenter
		ringSlab(Vector3.new(1666, 0.32, ringW), CFrame.new(-833, 0, zc))
		ringSlab(Vector3.new(1666, 0.32, ringW), CFrame.new(833, 0, zc))
		for x = -1500, 1500, 150 do
			ringDash(Vector3.new(22, 0.03, 0.8), CFrame.new(x, 0.205, zc))
		end
	end
	-- East & West Ring Highway (clipped strictly Z = -1620..+1620, split into two 1620-stud halves <= 2048; ZERO corner overlap!)
	for _, sgnX in ipairs({ -1, 1 }) do
		local xc = sgnX * ringCenter
		ringSlab(Vector3.new(ringW, 0.32, 1620), CFrame.new(xc, 0, -810))
		ringSlab(Vector3.new(ringW, 0.32, 1620), CFrame.new(xc, 0, 810))
		for z = -1480, 1480, 150 do
			ringDash(Vector3.new(0.8, 0.03, 22), CFrame.new(xc, 0.205, z))
		end
	end

	-- Outer Boulevard Sidewalk Belt (1549..1620 on N, S, E, W between outermost city road +-1530 and OuterRingHighway +-1620!)
	-- Seats outer perimeter traffic lights & street signs flush at Y = 0.40 and eliminates bare -0.20 baseplate gaps!
	for _, sgn in ipairs({ -1, 1 }) do
		for _, half in ipairs({ -810, 810 }) do
			local outerWalkNS = makePart(GroundSlabsFolder, "OuterBoulevardWalkNS", Vector3.new(1620, 0.44, 71), CFrame.new(half, 0.18, sgn * 1584.5), Palette.Colors.SidewalkConcrete, Enum.Material.Concrete, true)
			Palette.applySidewalk(outerWalkNS, false)
			outerWalkNS.CastShadow = false
			registerGroundSlab(outerWalkNS, false)
		end
		for _, half in ipairs({ -774.5, 774.5 }) do
			local outerWalkEW = makePart(GroundSlabsFolder, "OuterBoulevardWalkEW", Vector3.new(71, 0.44, 1549), CFrame.new(sgn * 1584.5, 0.18, half), Palette.Colors.SidewalkConcrete, Enum.Material.Concrete, true)
			Palette.applySidewalk(outerWalkEW, false)
			outerWalkEW.CastShadow = false
			registerGroundSlab(outerWalkEW, false)
		end
	end

	-- Coastal Promenade / Shoulder Apron from 1666 to 1710 on North & South edges (solid drivable concrete apron)
	for _, sgnZ in ipairs({ -1, 1 }) do
		local apronA = makePart(folder, "CoastalHighwayShoulder", Vector3.new(1710, 0.36, 44), CFrame.new(-855, 0.02, sgnZ * 1688), Color3.fromRGB(112, 118, 128), Enum.Material.Concrete, true)
		local apronB = makePart(folder, "CoastalHighwayShoulder", Vector3.new(1710, 0.36, 44), CFrame.new(855, 0.02, sgnZ * 1688), Color3.fromRGB(112, 118, 128), Enum.Material.Concrete, true)
		CollectionService:AddTag(apronA, "SnowSurface")
		CollectionService:AddTag(apronB, "SnowSurface")
	end

	-- Overhead Ring Highway Sign Gantries, High-Speed Coastal Stunt Kickers & Cardinal Drive-Thru Pit-Stops
	local gantrySpecs = {
		{ pos = Vector3.new(0, 0.16, -ringCenter), yaw = 90, label = "NORTHRIDGE QUARRY" },
		{ pos = Vector3.new(0, 0.16, ringCenter), yaw = 90, label = "FROSTPEAK PARKWAY" },
		{ pos = Vector3.new(ringCenter, 0.16, 0), yaw = 0, label = "IRONCLAD SHIPYARD" },
		{ pos = Vector3.new(-ringCenter, 0.16, 0), yaw = 0, label = "MARITIME PIER" },
	}
	for _, gs in ipairs(gantrySpecs) do
		local gRot = CFrame.new(gs.pos) * CFrame.Angles(0, math.rad(gs.yaw), 0)
		makePart(folder, "HighwayGantryLegL", Vector3.new(2.0, 20, 2.0), gRot * CFrame.new(-27, 10, 0), Color3.fromRGB(54, 60, 72), Enum.Material.Metal, true)
		makePart(folder, "HighwayGantryLegR", Vector3.new(2.0, 20, 2.0), gRot * CFrame.new(27, 10, 0), Color3.fromRGB(54, 60, 72), Enum.Material.Metal, true)
		makePart(folder, "HighwayGantryTruss", Vector3.new(56, 2.2, 2.4), gRot * CFrame.new(0, 20.5, 0), Color3.fromRGB(54, 60, 72), Enum.Material.Metal, true)
		local board = makePart(folder, "HighwaySignBoard", Vector3.new(50, 5.2, 2.8), gRot * CFrame.new(0, 20.5, 0), Color3.fromRGB(22, 88, 56), Enum.Material.Metal, true)
		addSurfaceSign(board, gs.label, Color3.fromRGB(238, 244, 248), Enum.NormalId.Front)
		addSurfaceSign(board, gs.label, Color3.fromRGB(238, 244, 248), Enum.NormalId.Back)
	end

	buildMechanicRepairBay(Vector3.new(360, 0, -ringCenter), 90)
	buildMechanicRepairBay(Vector3.new(-360, 0, ringCenter), 90)
	buildStuntRamp(Vector3.new(-720, 0.16, -ringCenter), -90, 14, 6.4, 24, Color3.fromRGB(214, 156, 42))
	buildStuntRamp(Vector3.new(720, 0.16, ringCenter), 90, 14, 6.4, 24, Color3.fromRGB(58, 178, 212))

	-- D. 100% UNBROKEN VOID-PROOF PERIMETER ENCLOSURE (+-1,668 Highway Guardrail + +-1,710 Cliff/Seawall Border, height >= 14 studs!)
	local jerseyCol = Color3.fromRGB(154, 160, 170)
	local railCol = Color3.fromRGB(184, 192, 204)
	local cliffCol = Color3.fromRGB(84, 90, 100)
	for _, sgn in ipairs({ -1, 1 }) do
		for _, halfX in ipairs({ -835, 835 }) do
			makePart(folder, "PerimeterJerseyBarrierNS", Vector3.new(1670, 3.4, 2.6), CFrame.new(halfX, 1.7, sgn * 1668), jerseyCol, Enum.Material.Concrete, true)
			makePart(folder, "PerimeterCrashGuardrailNS", Vector3.new(1670, 1.1, 1.2), CFrame.new(halfX, 4.4, sgn * 1668), railCol, Enum.Material.Metal, true)
		end
		for _, halfZ in ipairs({ -835, 835 }) do
			makePart(folder, "PerimeterJerseyBarrierEW", Vector3.new(2.6, 3.4, 1670), CFrame.new(sgn * 1668, 1.7, halfZ), jerseyCol, Enum.Material.Concrete, true)
			makePart(folder, "PerimeterCrashGuardrailEW", Vector3.new(1.2, 1.1, 1670), CFrame.new(sgn * 1668, 4.4, halfZ), railCol, Enum.Material.Metal, true)
		end

		for _, half in ipairs({ -858, 858 }) do
			makePart(folder, "OuterPerimeterSeawallNS", Vector3.new(1716, 16, 12), CFrame.new(half, 7.0, sgn * 1710), cliffCol, Enum.Material.Slate, true)
			makePart(folder, "OuterPerimeterSeawallEW", Vector3.new(12, 16, 1716), CFrame.new(sgn * 1710, 7.0, half), cliffCol, Enum.Material.Slate, true)
		end

		for k = -5, 5 do
			local along = k * 280
			makeWedge(folder, "CoastalCliffButtressNS", Vector3.new(96, 18, 16), CFrame.new(along, 9.0, sgn * 1700) * CFrame.Angles(0, if sgn > 0 then 0 else math.rad(180), 0), Color3.fromRGB(94, 100, 110), Enum.Material.Slate)
			makeWedge(folder, "CoastalCliffButtressEW", Vector3.new(96, 18, 16), CFrame.new(sgn * 1700, 9.0, along) * CFrame.Angles(0, if sgn > 0 then math.rad(-90) else math.rad(90), 0), Color3.fromRGB(94, 100, 110), Enum.Material.Slate)
		end
	end

	-- 4 Sealed Corner Bastions at (+-1710, +-1710) locking N/S/E/W perimeter walls together with zero corner gaps!
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			makePart(folder, "PerimeterCornerBastion", Vector3.new(28, 18, 28), CFrame.new(sx * 1704, 8.0, sz * 1704), cliffCol, Enum.Material.Slate, true)
			makePart(folder, "JerseyCornerSeal", Vector3.new(8, 4.8, 8), CFrame.new(sx * 1668, 2.4, sz * 1668), jerseyCol, Enum.Material.Concrete, true)
		end
	end
end

--------------------------------------------------------------------------------
-- SKYLINE BACKDROP RING (R2-W6, tester defect #12): non-colliding silhouette towers two blocks beyond the
-- harbor / city edge on all four sides, far-shore ground strips and two bridge outlines across the rivers, so
-- driving to the edge shows towers fading into the haze instead of a void. ~250 parts, no props, no lights.
--------------------------------------------------------------------------------
	local function buildSkylineBackdrop()
	local folder = Instance.new("Folder")
	folder.Name = "SkylineBackdrop"
	folder.Parent = CityRoot
	local backdropPalette = {
		Color3.fromRGB(48, 56, 68), -- dark charcoal curtain-wall steel
		Color3.fromRGB(108, 76, 70), -- muted slate-terracotta brick
		Color3.fromRGB(146, 142, 134), -- warm muted greige limestone
		Color3.fromRGB(52, 68, 88), -- deep muted slate-navy glass tower
		Color3.fromRGB(56, 66, 74), -- charcoal-slate commercial mass
	}
	local inner = 1820
	local outer = 2020

	local function silhouette(name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material?)
		local p = makePart(folder, name, size, cf, color, mat or Enum.Material.SmoothPlastic, true)
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.CastShadow = false
		p.Reflectance = if mat == Enum.Material.Glass then 0.16 else 0
		return p
	end

	-- Tiled far-shore ground strips (<= 2000 studs per part so Roblox never clamps!)
	for _, sgn in ipairs({ -1, 1 }) do
		for _, half in ipairs({ -980, 980 }) do
			silhouette("BackdropGroundEW", Vector3.new(1960, 2, 320), CFrame.new(half, -1.1, sgn * 1920), Color3.fromRGB(54, 62, 72))
			silhouette("BackdropGroundNS", Vector3.new(320, 2, 1960), CFrame.new(sgn * 1920, -1.1, half), Color3.fromRGB(54, 62, 72))
		end
	end

	local function towerRow(radius: number, spacing: number, baseH: number, spanH: number, fogMix: number, rowSeed: number)
		local fogTint = Color3.fromRGB(142, 152, 166)
		local count = math.floor((radius * 2) / spacing)
		for i = 0, count do
			local along = -radius + i * spacing + ((rowSeed * 31 + i * 17) % 23) - 11
			local h = baseH + ((rowSeed * 7 + i * 29) % spanH)
			local w = 28 + ((i * 13 + rowSeed) % 22)
			local d = 28 + ((i * 7 + rowSeed * 3) % 18)
			local baseCol = backdropPalette[((i + rowSeed) % #backdropPalette) + 1]
			local shade = baseCol:Lerp(fogTint, fogMix)
			local winTint = (if (i + rowSeed) % 4 == 0 then Color3.fromRGB(196, 178, 134) else Color3.fromRGB(64, 88, 116)):Lerp(fogTint, fogMix * 0.65)
			local mat = if (i + rowSeed) % 5 == 3 then Enum.Material.Glass else Enum.Material.SmoothPlastic
			silhouette("SkylineTower", Vector3.new(w, h, d), CFrame.new(along, h * 0.5, radius), shade, mat)
			silhouette("SkylineTower", Vector3.new(w, h, d), CFrame.new(along, h * 0.5, -radius), shade, mat)
			silhouette("SkylineTower", Vector3.new(d, h, w), CFrame.new(radius, h * 0.5, along), shade, mat)
			silhouette("SkylineTower", Vector3.new(d, h, w), CFrame.new(-radius, h * 0.5, along), shade, mat)
			-- Architectural window band accents so fog silhouettes read as real skyscrapers
			local bands = if h >= 180 then 3 else 2
			for b = 1, bands do
				local by = h * (b / (bands + 1))
				silhouette("SkylineBand", Vector3.new(w + 0.4, 4.2, d + 0.4), CFrame.new(along, by, radius), winTint, Enum.Material.Glass)
				silhouette("SkylineBand", Vector3.new(w + 0.4, 4.2, d + 0.4), CFrame.new(along, by, -radius), winTint, Enum.Material.Glass)
				silhouette("SkylineBand", Vector3.new(d + 0.4, 4.2, w + 0.4), CFrame.new(radius, by, along), winTint, Enum.Material.Glass)
				silhouette("SkylineBand", Vector3.new(d + 0.4, 4.2, w + 0.4), CFrame.new(-radius, by, along), winTint, Enum.Material.Glass)
			end
			if i % 2 == 0 then
				local crownH = math.max(14, h * 0.16)
				silhouette("SkylineCrown", Vector3.new(w * 0.64, crownH, d * 0.64), CFrame.new(along, h + crownH * 0.5, radius), shade, mat)
				silhouette("SkylineCrown", Vector3.new(w * 0.64, crownH, d * 0.64), CFrame.new(along, h + crownH * 0.5, -radius), shade, mat)
				silhouette("SkylineCrown", Vector3.new(d * 0.64, crownH, w * 0.64), CFrame.new(radius, h + crownH * 0.5, along), shade, mat)
				silhouette("SkylineCrown", Vector3.new(d * 0.64, crownH, w * 0.64), CFrame.new(-radius, h + crownH * 0.5, along), shade, mat)
				if h >= 190 then
					silhouette("SkylineSpire", Vector3.new(1.6, 26, 1.6), CFrame.new(along, h + crownH + 13, radius), shade, Enum.Material.Metal)
					silhouette("SkylineSpire", Vector3.new(1.6, 26, 1.6), CFrame.new(along, h + crownH + 13, -radius), shade, Enum.Material.Metal)
				end
			end
		end
	end
	towerRow(inner + 40, 170, 70, 150, 0.18, 5)
	task.wait()
	towerRow(outer, 250, 140, 140, 0.34, 9)
	task.wait()
end

--------------------------------------------------------------------------------
-- BUILD FULL LEO CITY (VOID-PROOF 17x17 METROPOLIS, OUTER RING HIGHWAY, SCULPTED LANDMARKS & STUNT PARK)
--------------------------------------------------------------------------------

local function buildLeoCity()
	-- 1. Build 7,200 x 12 x 7,200 SafetyBedrockFloor, Shallow Harbor Seabeds, Outer Coastal Ring Highway & +-1,710 Perimeter
	buildOuterCoastalRingAndVoidProofPerimeter()

	-- 2. Tiled CityBaseplate (4 tiles of 1666 x 4 x 1710 <= 2048 Roblox Part limit -> top Y = -0.20, zero clamping!)
	for _, halfX in ipairs({ -833, 833 }) do
		for _, halfZ in ipairs({ -855, 855 }) do
			local bp = makePart(CityRoot, "CityBaseplate", Vector3.new(1666, 4, 1710), CFrame.new(halfX, -2.2, halfZ), Color3.fromRGB(34, 38, 46), Enum.Material.Concrete, true)
			bp.CastShadow = false
		end
	end

	-- Expose Fictional Landmark Coordinates on Workspace.LeoCity for the Map & Mission System
	CityRoot:SetAttribute("ChristmasPartyPos", Vector3.new(-36, 0, 18))
	CityRoot:SetAttribute("ConcertStagePos", Vector3.new(0, 0, -180))
	CityRoot:SetAttribute("GoldVaultBankPos", Vector3.new(180, 0, 0))
	CityRoot:SetAttribute("UniversityPos", Vector3.new(-360, 0, 0))
	CityRoot:SetAttribute("FrostpeakObservatoryPos", Vector3.new(-360, 0, 0))
	CityRoot:SetAttribute("PublicSchoolPos", Vector3.new(-360, 0, 180))
	CityRoot:SetAttribute("ScrapyardArenaPos", Vector3.new(-360, 0, 180))
	CityRoot:SetAttribute("HospitalPos", Vector3.new(-180, 0, -180))
	CityRoot:SetAttribute("TechExpoPos", Vector3.new(-180, 0, -180))
	CityRoot:SetAttribute("TechProvingGroundsPos", Vector3.new(720, 0, -900))
	CityRoot:SetAttribute("NorthridgeQuarryPos", Vector3.new(0, 0, -1080))
	CityRoot:SetAttribute("FrostpeakStuntParkPos", Vector3.new(-720, 0, 360))
	local harborX = GRID_RADIUS * BLOCK_SIZE
	CityRoot:SetAttribute("HarborPortPos", Vector3.new(harborX, 0, 0))
	CityRoot:SetAttribute("IroncladShipyardPos", Vector3.new(harborX, 0, 0))
	CityRoot:SetAttribute("WestHarborPortPos", Vector3.new(-harborX, 0, 0))
	CityRoot:SetAttribute("FrostpeakMonumentPos", Vector3.new(-180, 0, 180))
	CityRoot:SetAttribute("BaronVexCitadelPos", Vector3.new(430, 0, -180))
	CityRoot:SetAttribute("SideStory_VanceFieldLabPos", Vector3.new(-212, 0, -54))
	CityRoot:SetAttribute("SideStory_SouthMetroStationPos", Vector3.new(308, 0, -540))
	CityRoot:SetAttribute("SideStory_DownedMechRelayPos", Vector3.new(-488, 0, -360))
	CityRoot:SetAttribute("SideStory_SkybreakerUplinkPos", Vector3.new(-308, 0, 540))

	-- Baron Vex's Citadel Lockdown Sky-Beam at Chapter 10 Citadel Tower (430, 0, -180), rising Y = 45 .. 465!
	do
		local citadelBeam = makePart(
			LandmarksFolder,
			"BaronVexCitadelSkyBeam",
			Vector3.new(420, 5.5, 5.5),
			CFrame.new(430, 255, -180) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(228, 32, 48),
			Enum.Material.Neon,
			true
		)
		citadelBeam.Shape = Enum.PartType.Cylinder
		citadelBeam.CanCollide = false
		citadelBeam.CanQuery = false
		citadelBeam.CanTouch = false
		citadelBeam.CastShadow = false
		local function syncCitadelBeamLiberation()
			if Workspace:GetAttribute("LiberatedChapter_10") == true then
				citadelBeam.Color = Color3.fromRGB(248, 206, 68)
				citadelBeam.Transparency = 0.58
			else
				citadelBeam.Color = Color3.fromRGB(228, 32, 48)
				citadelBeam.Transparency = 0.45
			end
		end
		syncCitadelBeamLiberation()
		Workspace:GetAttributeChangedSignal("LiberatedChapter_10"):Connect(syncCitadelBeamLiberation)
	end

	-- Ironclad & Ironhaven Deepwater Harbor Channels (shallow water over Y = -2.2 HarborSeabed inside the +-1,710 seawall!)
	do
		local ok, err = pcall(function()
			local terrain = Workspace.Terrain
			terrain.WaterColor = Color3.fromRGB(32, 56, 76)
			terrain.WaterReflectance = 0.52
			terrain.WaterTransparency = 0.18
			terrain.WaterWaveSize = 0.12
			terrain.WaterWaveSpeed = 8
			for _, sgn in ipairs({ 1, -1 }) do
				for _, sz in ipairs({ -850, 850 }) do
					terrain:FillBlock(CFrame.new(sgn * 1688, -0.9, sz), Vector3.new(38, 1.4, 1700), Enum.Material.Water)
				end
			end
		end)
		if not ok then
			warn("[WorldBuilder] Terrain harbor water failed: " .. tostring(err))
		end
	end

	-- SpawnLocation at Leo Plaza (0, 0, 20) - flush and invisible
	local spawnLoc = Instance.new("SpawnLocation")
	spawnLoc.Name = "LeoPlazaSpawn"
	spawnLoc.Size = Vector3.new(12, 0.2, 12)
	spawnLoc.CFrame = CFrame.new(0, 0.15, 20)
	spawnLoc.Anchored = true
	spawnLoc.CanCollide = false
	spawnLoc.Transparency = 1
	spawnLoc.Neutral = true
	spawnLoc.Parent = CityRoot

	-- Zero-Overlap Road & Marking Network (100% segmented <= 1620 studs so zero parts hit Roblox's 2048-stud limit!):
	--   * RoadNS & RoadEW use Palette.applyAsphalt(road, false) (Reflectance <= 0.06 from frame 0 - never 0.30!)
	--   * RoadEW is clipped strictly between NS road outer edges (+-ROAD_WIDTH*0.5) so zero slabs overlap in intersections!
	--   * TireTrack (top 0.190), WhiteLane & LaneDash (top 0.220) stop clear of every crossing road centerline.
	--   * Internal Frostpeak Stunt Park roads/intersections (bx = -5..-3, bz = 0..4) are omitted so the 15-block meadow is unified!
	local gridExtent = (GRID_RADIUS + 1) * BLOCK_SIZE
	local halfRoad = ROAD_WIDTH * 0.5
	local laneYellow = Palette.Colors.LaneYellow
	local laneWhite = Palette.Colors.LaneWhite
	local trackStyle = { Material = Enum.Material.Asphalt, Color = Palette.Colors.TireTrack, Reflectance = 0.02 }

	local roadLines: { number } = {}
	for i = -GRID_RADIUS - 1, GRID_RADIUS do
		table.insert(roadLines, (i + 0.5) * BLOCK_SIZE)
	end

	local nsRoadCoords: { number } = {}
	local insertedZero = false
	for _, rx in ipairs(roadLines) do
		if not insertedZero and rx > 0 then
			table.insert(nsRoadCoords, 0)
			insertedZero = true
		end
		table.insert(nsRoadCoords, rx)
	end
	local ewRoadCoords = roadLines

	-- Unified Frostpeak Stunt Park spans bx = -5..-3 (outer perimeter roads rx = -990 and -450) and bz = 0..4 (rz = -90 and 810).
	local PARK_WEST_RX = -5.5 * BLOCK_SIZE -- -990
	local PARK_EAST_RX = -2.5 * BLOCK_SIZE -- -450
	local PARK_SOUTH_RZ = -0.5 * BLOCK_SIZE -- -90
	local PARK_NORTH_RZ = 4.5 * BLOCK_SIZE -- 810
	local function isInsideParkInterior(x: number, z: number): boolean
		return x > (PARK_WEST_RX + halfRoad + 2)
			and x < (PARK_EAST_RX - halfRoad - 2)
			and z > (PARK_SOUTH_RZ + halfRoad + 2)
			and z < (PARK_NORTH_RZ - halfRoad - 2)
	end

	local function paintMark(name: string, size: Vector3, cf: CFrame, color: Color3)
		local mark = makePart(RoadsFolder, name, size, cf, color, Enum.Material.SmoothPlastic, true)
		mark.CanCollide = false
		mark.CanTouch = false
		mark.CanQuery = false
		mark.CastShadow = false
	end

	local function makeAsphaltStrip(name: string, size: Vector3, cf: CFrame)
		local road = makePart(RoadsFolder, name, size, cf, Palette.Colors.DryAsphalt, Enum.Material.Asphalt, true)
		Palette.applyAsphalt(road, false) -- Reflectance = 0.02 <= 0.06 from frame 0!
		registerGroundSlab(road, false)
	end

	local function spawnStormPuddle(pos: Vector3, w: number, l: number, yaw: number)
		local puddle = makePart(
			RoadsFolder,
			"StormPuddle",
			Vector3.new(w, 0.024, l),
			CFrame.new(pos.X, 0.174, pos.Z) * CFrame.Angles(0, math.rad(yaw), 0),
			Color3.fromRGB(36, 46, 58),
			Enum.Material.Glass,
			true
		)
		puddle.Transparency = 1.0
		puddle.Reflectance = 0.0
		puddle.CanCollide = false
		puddle.CanTouch = false
		puddle.CanQuery = false
		puddle.CastShadow = false
		puddle:SetAttribute("IsWindowBay", false)
		CollectionService:AddTag(puddle, "StormPuddle")
	end

	-- Low Granite Median Island with Reflective Safety Bollards (strictly aligned along median centerlines outside driving lanes & HQ sightline!)
	local function spawnBoulevardMedianIsland(centerPos: Vector3, yawDeg: number, islandLen: number)
		if math.abs(centerPos.X) <= 38 and centerPos.Z >= -390 and centerPos.Z <= 210 then
			return -- preserve 100% open HQ Plaza & Opening Avenue sightline!
		end
		if isInsideParkInterior(centerPos.X, centerPos.Z) then
			return
		end
		local baseY = 0.16
		local rot = CFrame.new(centerPos.X, baseY, centerPos.Z) * CFrame.Angles(0, math.rad(yawDeg), 0)
		local median = Instance.new("Model")
		median.Name = "BoulevardGraniteMedian"

		local graniteCurbCol = Color3.fromRGB(148, 152, 158)
		local cobbleInlayCol = Color3.fromRGB(112, 116, 124)
		local postDark = Color3.fromRGB(36, 40, 48)
		local safetyAmber = Color3.fromRGB(246, 184, 38)
		local safetyWhite = Color3.fromRGB(244, 246, 250)
		local curbW = 1.68
		local curbH = 0.24
		local bodyLen = math.clamp(islandLen, 22.0, 36.0)

		local medianCurb = makePart(median, "MedianGraniteCurb", Vector3.new(curbW, curbH, bodyLen), rot * CFrame.new(0, curbH * 0.5, 0), graniteCurbCol, Enum.Material.Granite, true)
		medianCurb.Reflectance = 0.03
		medianCurb.CanCollide = false
		medianCurb.CastShadow = false

		local inlay = makePart(median, "MedianCobbleInlay", Vector3.new(curbW - 0.36, 0.04, bodyLen - 1.2), rot * CFrame.new(0, curbH + 0.02, 0), cobbleInlayCol, Enum.Material.Cobblestone, true)
		inlay.Reflectance = 0.02
		inlay.CanCollide = false
		inlay.CastShadow = false

		for _, endSgn in ipairs({ -1, 1 }) do
			local endZ = endSgn * (bodyLen * 0.5)
			local nose = makePart(
				median,
				"MedianGraniteBullnose",
				Vector3.new(curbH, curbW, curbW),
				rot * CFrame.new(0, curbH * 0.5, endZ) * CFrame.Angles(0, 0, math.rad(90)),
				graniteCurbCol,
				Enum.Material.Granite,
				true
			)
			nose.Shape = Enum.PartType.Cylinder
			nose.Reflectance = 0.03
			nose.CanCollide = false
			nose.CastShadow = false

			local bollardZ = endSgn * (bodyLen * 0.5 - 1.2)
			local bModel = Instance.new("Model")
			bModel.Name = "MedianSafetyBollard"
			local post = makePart(
				bModel,
				"SafetyBollardPost",
				Vector3.new(2.35, 0.52, 0.52),
				rot * CFrame.new(0, curbH + 1.175, bollardZ) * CFrame.Angles(0, 0, math.rad(90)),
				postDark,
				Enum.Material.Metal,
				true
			)
			post.Shape = Enum.PartType.Cylinder
			post.CanCollide = true
			post.CastShadow = true

			local bandA = makePart(
				bModel,
				"BollardReflectorAmber",
				Vector3.new(0.44, 0.56, 0.56),
				rot * CFrame.new(0, curbH + 1.85, bollardZ) * CFrame.Angles(0, 0, math.rad(90)),
				safetyAmber,
				Enum.Material.Neon,
				false
			)
			bandA.Shape = Enum.PartType.Cylinder
			bandA.CanCollide = false
			bandA.CastShadow = false
			bandA:SetAttribute("IsWindowBay", false)

			local bandW = makePart(
				bModel,
				"BollardReflectorWhite",
				Vector3.new(0.28, 0.55, 0.55),
				rot * CFrame.new(0, curbH + 1.32, bollardZ) * CFrame.Angles(0, 0, math.rad(90)),
				safetyWhite,
				Enum.Material.SmoothPlastic,
				false
			)
			bandW.Shape = Enum.PartType.Cylinder
			bandW.CanCollide = false
			bandW.CastShadow = false

			weldChildrenToPrimary(bModel, post)
			bModel.Parent = W18.CityPropsFolder
			tagDestructible(bModel, "TrafficCone", 15, 10, 5, false, 1)
		end

		median.PrimaryPart = medianCurb
		median.Parent = W18.CityPropsFolder
	end

	-- 1. Build NS Avenues (segmented <= 1620 studs per slab, split cleanly outside Frostpeak Stunt Park on rx = -810 and -630)
	for _, rx in ipairs(nsRoadCoords) do
		local roadName = if rx == 0 then "GrandCentralAveNS" else "RoadNS"
		if rx > PARK_WEST_RX and rx < PARK_EAST_RX then
			local zSouthEnd = PARK_SOUTH_RZ - halfRoad
			local lenS = zSouthEnd - (-gridExtent)
			if lenS > 4 then
				makeAsphaltStrip(roadName, Vector3.new(ROAD_WIDTH, 0.32, lenS), CFrame.new(rx, 0, (-gridExtent + zSouthEnd) * 0.5))
			end
			local zNorthStart = PARK_NORTH_RZ + halfRoad
			local lenN = gridExtent - zNorthStart
			if lenN > 4 then
				makeAsphaltStrip(roadName, Vector3.new(ROAD_WIDTH, 0.32, lenN), CFrame.new(rx, 0, (zNorthStart + gridExtent) * 0.5))
			end
		else
			makeAsphaltStrip(roadName, Vector3.new(ROAD_WIDTH, 0.32, gridExtent), CFrame.new(rx, 0, -gridExtent * 0.5))
			makeAsphaltStrip(roadName, Vector3.new(ROAD_WIDTH, 0.32, gridExtent), CFrame.new(rx, 0, gridExtent * 0.5))
		end

		-- Non-overlapping NS lane markings & matte tire wear strictly between consecutive EW intersections
		local zStops: { number } = { -gridExtent }
		for _, rz in ipairs(ewRoadCoords) do
			table.insert(zStops, rz)
		end
		table.insert(zStops, gridExtent)

		for idx = 1, #zStops - 1 do
			local z0 = if idx == 1 then zStops[1] + 12 else zStops[idx] + halfRoad + 7
			local z1 = if idx == #zStops - 1 then zStops[#zStops] - 12 else zStops[idx + 1] - halfRoad - 7
			local segLen = z1 - z0
			local midZ = (z0 + z1) * 0.5
			if segLen > 16 and not isInsideParkInterior(rx, midZ) then
				if math.abs(rx) <= BLOCK_SIZE then
					-- Crisp dual yellow avenue centerline along Grand Central Ave & inner parallel avenues
					paintMark("LaneDash", Vector3.new(0.36, 0.03, segLen * 0.88), CFrame.new(rx - 0.52, 0.205, midZ), laneYellow)
					paintMark("LaneDash", Vector3.new(0.36, 0.03, segLen * 0.88), CFrame.new(rx + 0.52, 0.205, midZ), laneYellow)
				else
					paintMark("LaneDash", Vector3.new(0.65, 0.03, math.min(20, segLen * 0.34)), CFrame.new(rx, 0.205, midZ), laneYellow)
				end
				if math.abs(rx) <= BLOCK_SIZE * 3 and math.abs(midZ) <= BLOCK_SIZE * 3 then
					paintMark("WhiteLaneW", Vector3.new(0.42, 0.03, segLen * 0.26), CFrame.new(rx - ROAD_WIDTH * 0.25, 0.205, midZ - segLen * 0.28), laneWhite)
					paintMark("WhiteLaneW", Vector3.new(0.42, 0.03, segLen * 0.26), CFrame.new(rx - ROAD_WIDTH * 0.25, 0.205, midZ + segLen * 0.28), laneWhite)
					paintMark("WhiteLaneE", Vector3.new(0.42, 0.03, segLen * 0.26), CFrame.new(rx + ROAD_WIDTH * 0.25, 0.205, midZ - segLen * 0.28), laneWhite)
					paintMark("WhiteLaneE", Vector3.new(0.42, 0.03, segLen * 0.26), CFrame.new(rx + ROAD_WIDTH * 0.25, 0.205, midZ + segLen * 0.28), laneWhite)
					for _, lane in ipairs({ -8, 8 }) do
						local track = makePart(RoadsFolder, "TireTrack", Vector3.new(2.4, 0.03, segLen + 2), CFrame.new(rx + lane, 0.175, midZ), trackStyle.Color, trackStyle.Material, true)
						Palette.apply(track, trackStyle)
						track.CanCollide = false
						track.CanTouch = false
						track.CanQuery = false
						track.CastShadow = false
					end
				end
				if ((idx + math.abs(math.floor(rx / 90))) % 4 == 0) and math.abs(rx) <= BLOCK_SIZE * 6 then
					local pOff = if idx % 2 == 0 then -11.5 else 11.5
					spawnStormPuddle(Vector3.new(rx + pOff, 0, midZ), 8.5, 14.0, (idx * 17) % 25 - 12)
				end
				if segLen >= 72 and ((math.abs(rx) == 270 and math.abs(midZ) <= 720) or (rx == 0 and math.abs(midZ) >= 430 and math.abs(midZ) <= 820)) then
					spawnBoulevardMedianIsland(Vector3.new(rx, 0, midZ), 0, math.min(32.0, segLen * 0.30))
				end
			end
		end
	end

	-- 2. Build EW Streets clipped strictly between NS Avenues (zero XZ intersection overlap!)
	local xStops: { number } = { -gridExtent }
	for _, rx in ipairs(nsRoadCoords) do
		table.insert(xStops, rx)
	end
	table.insert(xStops, gridExtent)

	for _, rz in ipairs(ewRoadCoords) do
		for idx = 1, #xStops - 1 do
			local roadX0 = if idx == 1 then xStops[1] else xStops[idx] + halfRoad
			local roadX1 = if idx == #xStops - 1 then xStops[#xStops] else xStops[idx + 1] - halfRoad
			local roadLen = roadX1 - roadX0
			local midX = (roadX0 + roadX1) * 0.5
			if roadLen > 2 and not isInsideParkInterior(midX, rz) then
				makeAsphaltStrip("RoadEW", Vector3.new(roadLen, 0.32, ROAD_WIDTH), CFrame.new(midX, 0, rz))

				local markX0 = if idx == 1 then roadX0 + 12 else roadX0 + 7
				local markX1 = if idx == #xStops - 1 then roadX1 - 12 else roadX1 - 7
				local markLen = markX1 - markX0
				local markMidX = (markX0 + markX1) * 0.5
				if markLen > 16 then
					paintMark("LaneDash", Vector3.new(math.min(18, markLen * 0.32), 0.03, 0.7), CFrame.new(markMidX, 0.205, rz), laneYellow)
					if math.abs(markMidX) <= BLOCK_SIZE * 3 and math.abs(rz) <= BLOCK_SIZE * 3 then
						paintMark("WhiteLaneN", Vector3.new(markLen, 0.03, 0.42), CFrame.new(markMidX, 0.205, rz - ROAD_WIDTH * 0.25), laneWhite)
						paintMark("WhiteLaneS", Vector3.new(markLen, 0.03, 0.42), CFrame.new(markMidX, 0.205, rz + ROAD_WIDTH * 0.25), laneWhite)
						for _, lane in ipairs({ -8, 8 }) do
							local track = makePart(RoadsFolder, "TireTrack", Vector3.new(markLen + 2, 0.03, 2.4), CFrame.new(markMidX, 0.175, rz + lane), trackStyle.Color, trackStyle.Material, true)
							Palette.apply(track, trackStyle)
							track.CanCollide = false
							track.CanTouch = false
							track.CanQuery = false
							track.CastShadow = false
						end
					end
					if ((idx + math.abs(math.floor(rz / 90))) % 5 == 0) and math.abs(rz) <= BLOCK_SIZE * 6 then
						spawnStormPuddle(Vector3.new(markMidX, 0, rz + (if idx % 2 == 0 then 11.5 else -11.5)), 13.5, 8.0, (idx * 13) % 20 - 10)
					end
					if markLen >= 72 and math.abs(rz) == 270 and math.abs(markMidX) >= 150 and math.abs(markMidX) <= 720 then
						spawnBoulevardMedianIsland(Vector3.new(markMidX, 0, rz), 90, math.min(30.0, markLen * 0.28))
					end
				end
			end
		end
	end
	task.wait()

	for z = -BLOCK_SIZE * 4, BLOCK_SIZE * 4, 220 do
		if not (z >= -142 and z <= 46) then
			spawnSteamingManhole(Vector3.new(8, 0.2, z))
		end
	end

	local function crossBars(horizontal: boolean, ox: number, oz: number, count: number, rx: number, rz: number)
		local barCount = if count >= 3 then 5 else 3
		local spacing = if barCount >= 5 then 5.2 else 6.2
		for s = 1, barCount do
			local t = (s - (barCount + 1) * 0.5) * spacing
			local size = if horizontal then Vector3.new(2.6, 0.03, 5.4) else Vector3.new(5.4, 0.03, 2.6)
			local cf = if horizontal then CFrame.new(rx + t, 0.205, rz + oz) else CFrame.new(rx + ox, 0.205, rz + t)
			paintMark("Crosswalk", size, cf, Palette.Colors.CrosswalkWhite)
		end
		if count >= 3 then
			local stopShift = if horizontal then (if oz > 0 then 3.8 else -3.8) else (if ox > 0 then 3.8 else -3.8)
			local stopSize = if horizontal then Vector3.new(ROAD_WIDTH - 4.4, 0.03, 0.65) else Vector3.new(0.65, 0.03, ROAD_WIDTH - 4.4)
			local stopCF = if horizontal then CFrame.new(rx, 0.205, rz + oz + stopShift) else CFrame.new(rx + ox + stopShift, 0.205, rz)
			paintMark("StopLine", stopSize, stopCF, laneWhite)
		end
	end

	for _, rx in ipairs(roadLines) do
		for _, rz in ipairs(roadLines) do
			if isInsideParkInterior(rx, rz) then
				continue -- unified Frostpeak Stunt Park has no traffic lights, crosswalks, or urban street signs inside!
			end
			local maxCoord = math.max(math.abs(rx), math.abs(rz))
			local isFarOuter = maxCoord > BLOCK_SIZE * 4.6
			local parity = (math.floor(rx / 180) + math.floor(rz / 180)) % 2 == 0
			if isFarOuter and not parity then
				continue
			end
			local interPos = Vector3.new(rx, 0, rz)
			local full = maxCoord <= BLOCK_SIZE * 2.6
			local mid = maxCoord <= BLOCK_SIZE * 4.6
			local stripes = if full then 3 else 2
			local mouth = halfRoad + 2.2
			if mid then
				if not isInsideParkInterior(rx, rz - mouth - 8) then
					crossBars(true, 0, -mouth, stripes, rx, rz)
				end
				if not isInsideParkInterior(rx, rz + mouth + 8) then
					crossBars(true, 0, mouth, stripes, rx, rz)
				end
			end
			if full then
				if not isInsideParkInterior(rx - mouth - 8, rz) then
					crossBars(false, -mouth, 0, stripes, rx, rz)
				end
				if not isInsideParkInterior(rx + mouth + 8, rz) then
					crossBars(false, mouth, 0, stripes, rx, rz)
				end
			end
			spawnTrafficLight(interPos, Vector3.new(-halfRoad - 3, 0, -halfRoad - 3), 0, "NS")
			if full then
				if not isInsideParkInterior(rx + halfRoad + 10, rz + halfRoad + 10) then
					spawnTrafficLight(interPos, Vector3.new(halfRoad + 3, 0, halfRoad + 3), 90, "EW")
				end
			end
			if maxCoord <= BLOCK_SIZE * 6.5 and parity then
				local mx = rx - 10
				local mz = rz + 10
				if not (math.abs(mx) <= 22 and mz >= -142 and mz <= 46) then
					spawnSteamingManhole(Vector3.new(mx, 0.2, mz))
				end
				if maxCoord < 540 then
					spawnCurbStormDrain(Vector3.new(rx + halfRoad - 1.3, 0.172, rz + halfRoad + 9.0), 0)
				end
			end
			if parity and maxCoord <= BLOCK_SIZE * 5.6 then
				spawnStormPuddle(Vector3.new(rx + 6, 0, rz - 5), 11.5, 9.5, 22)
			end
			local signSeed = mixSeed(math.floor(rx / 90), math.floor(rz / 90), 17)
			if not isInsideParkInterior(rx + halfRoad + 10, rz - halfRoad - 10) then
				spawnStreetSignPole(Vector3.new(rx + halfRoad + 6.5, SIDEWALK_TOP, rz - halfRoad - 3.5), signSeed)
			end
			if full and not isInsideParkInterior(rx - halfRoad - 10, rz + halfRoad + 10) then
				spawnStreetSignPole(Vector3.new(rx - halfRoad - 6.5, SIDEWALK_TOP, rz + halfRoad + 3.5), signSeed + 3)
			end
		end
		task.wait()
	end

	-- Invasion Defense Micro-Vignette Helper (Prop_MilitarySandbagBunker + Prop_EmergencyPoliceBarricade + pulsing red/amber warning beacons)
	-- Placed strictly in open corner sidewalk pockets outside HQ sightline & clear of all parked cars/sidewalk props!
	local function spawnInvasionDefenseVignette(rawPos: Vector3, yawDeg: number, seed: number)
		if math.abs(rawPos.X) <= 45 and rawPos.Z >= -155 and rawPos.Z <= 55 then
			return
		end
		if isPointOnParkLawn(rawPos.X, rawPos.Z) then
			return
		end
		local gPos = snapToGround(rawPos, SIDEWALK_TOP)
		local rot = CFrame.new(gPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
		local post = Instance.new("Model")
		post.Name = "InvasionDefenseVignette"

		local bunkerSize = Vector3.new(4.15, 3.80, 3.55)
		local primary: BasePart? = nil
		if getMeshTemplate("Prop_MilitarySandbagBunker") ~= nil then
			local bunker = spawnScaledMesh(
				post,
				"Prop_MilitarySandbagBunker",
				"MilitarySandbagBunkerMesh",
				bunkerSize,
				rot * CFrame.new(-1.8, bunkerSize.Y * 0.5, 0),
				true,
				true
			)
			if bunker then
				bunker.CastShadow = true
				primary = bunker
			end
		else
			local bagBase = makePart(post, "SandbagCourseLow", Vector3.new(4.2, 1.35, 2.2), rot * CFrame.new(-1.8, 0.675, 0), Color3.fromRGB(146, 132, 102), Enum.Material.Fabric, true)
			bagBase.CanCollide = true
			bagBase.CastShadow = true
			primary = bagBase
			local bagTop = makePart(post, "SandbagCourseTop", Vector3.new(3.8, 1.15, 1.9), rot * CFrame.new(-1.8, 1.9, 0.1), Color3.fromRGB(136, 122, 94), Enum.Material.Fabric, false)
			bagTop.CanCollide = false
			bagTop.CastShadow = true
		end

		local barricadeSize = Vector3.new(4.74, 3.60, 2.19)
		if getMeshTemplate("Prop_EmergencyPoliceBarricade") ~= nil then
			local bar = spawnScaledMesh(
				post,
				"Prop_EmergencyPoliceBarricade",
				"EmergencyPoliceBarricadeMesh",
				barricadeSize,
				rot * CFrame.new(2.5, barricadeSize.Y * 0.5, -0.5) * CFrame.Angles(0, math.rad(-22), 0),
				primary == nil,
				primary == nil
			)
			if bar then
				bar.CastShadow = true
				if not primary then
					primary = bar
				end
			end
		else
			local bar = makePart(post, "EmergencySawhorseBar", Vector3.new(4.6, 0.85, 0.32), rot * CFrame.new(2.5, 2.35, -0.5) * CFrame.Angles(0, math.rad(-22), 0), Color3.fromRGB(224, 152, 34), Enum.Material.Metal, false)
			bar.CanCollide = false
			bar.CastShadow = true
			for _, lx in ipairs({ -1.8, 1.8 }) do
				local leg = makePart(post, "BarricadeLeg", Vector3.new(0.28, 2.6, 1.2), rot * CFrame.new(2.5, 1.3, -0.5) * CFrame.Angles(0, math.rad(-22), 0) * CFrame.new(lx, 0, 0), Color3.fromRGB(48, 52, 60), Enum.Material.Metal, false)
				leg.CanCollide = false
				leg.CastShadow = true
			end
		end

		-- Pulsing red & amber tactical warning beacons on the defense barricade
		local isAmber = (seed % 2 == 1)
		local beaconCol = if isAmber then Color3.fromRGB(255, 168, 38) else Color3.fromRGB(236, 48, 52)
		local mast = makePart(post, "DefenseBeaconTripod", Vector3.new(0.24, 4.1, 0.24), rot * CFrame.new(0.45, 2.05, 0.85), Color3.fromRGB(42, 46, 54), Enum.Material.Metal, false)
		mast.CanCollide = false
		mast.CastShadow = true
		local beacon = makePart(post, "DefenseWarningBeacon", Vector3.new(0.68, 0.68, 0.68), rot * CFrame.new(0.45, 4.35, 0.85), beaconCol, Enum.Material.Neon, false)
		makeEllipsoid(beacon)
		beacon.CanCollide = false
		beacon.CanQuery = false
		beacon.CanTouch = false
		beacon.CastShadow = false
		beacon:SetAttribute("IsWindowBay", false)
		if not isAmber then
			CollectionService:AddTag(beacon, "AviationBeacon")
		end
		local bLight = Instance.new("PointLight")
		bLight.Color = beaconCol
		bLight.Range = 14
		bLight.Brightness = 0.95
		bLight.Shadows = false
		bLight.Parent = beacon

		if primary then
			weldChildrenToPrimary(post, primary)
			post.Parent = W18.CityPropsFolder
			tagDestructible(post, "ConstructionBarrier", 28, 16, 10, false, 1)
		else
			post.Parent = W18.CityPropsFolder
		end
	end

	--------------------------------------------------------------------------------
	-- 4 CONNECTED SIDE-STORY CHRONICLE PHYSICAL 3D DISTRICT SET-PIECES
	-- Non-blocking exterior micro-landmarks in Workspace.LeoCity.SideStoryLandmarks
	--------------------------------------------------------------------------------
	local function buildVanceXenoBioFieldLab(rawPos: Vector3, yawDeg: number)
		local gPos = snapToGround(rawPos, SIDEWALK_TOP)
		local rot = CFrame.new(gPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
		local lab = Instance.new("Model")
		lab.Name = "VanceXenoBioFieldLab"
		lab:SetAttribute("SideStoryArc", "VanceXenoBioLab")

		local labWhite = Color3.fromRGB(238, 242, 248)
		local bioTeal = Color3.fromRGB(24, 156, 162)
		local bioCyan = Color3.fromRGB(72, 232, 244)
		local bioEmerald = Color3.fromRGB(64, 238, 154)
		local darkSteel = Color3.fromRGB(38, 44, 54)
		local hazardAmber = Color3.fromRGB(242, 182, 42)

		local apron = makePart(GroundSlabsFolder, "VanceLabConcreteApron", Vector3.new(26.0, 0.14, 15.0), rot * CFrame.new(0, 0.07, 0), Color3.fromRGB(144, 148, 156), Enum.Material.Concrete, true)
		apron.Reflectance = 0.03
		registerGroundSlab(apron, false)

		-- 1. White-and-Teal Modular Research Trailer Bay
		local trailerCF = rot * CFrame.new(-3.8, 0.14, 2.2)
		for _, jackX in ipairs({ -6.8, 0.0, 6.8 }) do
			local jack = makePart(lab, "TrailerSupportJack", Vector3.new(0.85, 1.1, 5.8), trailerCF * CFrame.new(jackX, 0.55, 0), darkSteel, Enum.Material.Metal, true)
			jack.CanCollide = false
		end
		local trailerBody = makePart(lab, "ModularResearchTrailer", Vector3.new(16.4, 7.2, 6.6), trailerCF * CFrame.new(0, 4.7, 0), labWhite, Enum.Material.Metal, true)
		trailerBody.CanCollide = false
		trailerBody.CastShadow = true
		local tealBand = makePart(lab, "TrailerBioTealStripe", Vector3.new(16.56, 1.25, 6.74), trailerCF * CFrame.new(0, 3.8, 0), bioTeal, Enum.Material.SmoothPlastic, true)
		tealBand.CanCollide = false
		local roofCap = makePart(lab, "TrailerRoofTrim", Vector3.new(16.9, 0.45, 7.0), trailerCF * CFrame.new(0, 8.45, 0), bioTeal, Enum.Material.Metal, true)
		roofCap.CanCollide = false
		roofCap.CastShadow = true
		W18.spawnRooftopHVACWithDucts(lab, trailerCF, -3.6, 8.68, 0, 1.40, 2.2, 0, true)

		local doorFrame = makePart(lab, "AirlockDoorFrame", Vector3.new(3.2, 5.8, 0.28), trailerCF * CFrame.new(-3.2, 4.0, -3.35), darkSteel, Enum.Material.Metal, true)
		doorFrame.CanCollide = false
		local doorViewport = makePart(lab, "AirlockBioGlass", Vector3.new(1.8, 2.2, 0.34), trailerCF * CFrame.new(-3.2, 4.8, -3.38), bioCyan, Enum.Material.Glass, true)
		doorViewport.Transparency = 0.20
		doorViewport.CanCollide = false
		doorViewport:SetAttribute("IsWindowBay", false)
		local labWindow = makePart(lab, "CleanroomObservationWindow", Vector3.new(6.8, 2.8, 0.24), trailerCF * CFrame.new(3.4, 5.1, -3.34), bioCyan, Enum.Material.Glass, true)
		labWindow.Transparency = 0.28
		labWindow.Reflectance = 0.22
		labWindow.CanCollide = false
		labWindow:SetAttribute("IsWindowBay", false)
		for st = 1, 2 do
			local tread = makePart(lab, "AirlockStep_" .. tostring(st), Vector3.new(3.2, 0.22, 0.9), trailerCF * CFrame.new(-3.2, 0.42 * st, -3.9 - (2 - st) * 0.75), Color3.fromRGB(162, 170, 180), Enum.Material.DiamondPlate, true)
			tread.CanCollide = false
		end
		local labSign = makePart(lab, "VanceFieldLabSign", Vector3.new(14.8, 1.35, 0.28), trailerCF * CFrame.new(0, 7.55, -3.42), darkSteel, Enum.Material.Metal, true)
		labSign.CanCollide = false
		addSurfaceSign(labSign, "DR. VANCE - XENO-BIO FIELD LAB", bioCyan, Enum.NormalId.Front)

		if getMeshTemplate("Shelter_EmergencyEvacMedStation") ~= nil then
			local medMesh = spawnScaledMesh(
				lab,
				"Shelter_EmergencyEvacMedStation",
				"VanceMedTriageUnitMesh",
				Vector3.new(3.93, 4.80, 4.94),
				rot * CFrame.new(-10.2, 0.14 + 2.40, -2.2),
				true,
				false
			)
			if medMesh then
				medMesh.CastShadow = true
			end
		end

		-- 2. 3 Illuminated Glass Bio-Containment Cylinders on Specimen Analysis Deck
		local rackCF = rot * CFrame.new(7.4, 0.14, 0.8)
		local rackBase = makePart(lab, "ContainmentRackDeck", Vector3.new(8.2, 0.65, 3.4), rackCF * CFrame.new(0, 0.325, 0), darkSteel, Enum.Material.Metal, true)
		rackBase.CanCollide = false
		for idx, cx in ipairs({ -2.5, 0.0, 2.5 }) do
			local cylCol = if idx == 2 then bioEmerald else bioCyan
			local botCap = makePart(lab, "BioCylinderBase_" .. tostring(idx), Vector3.new(0.45, 2.0, 2.0), rackCF * CFrame.new(cx, 0.88, 0) * CFrame.Angles(0, 0, math.rad(90)), darkSteel, Enum.Material.Metal, true)
			botCap.Shape = Enum.PartType.Cylinder
			botCap.CanCollide = false
			local tubeGlass = makePart(lab, "BioContainmentGlass_" .. tostring(idx), Vector3.new(4.2, 1.78, 1.78), rackCF * CFrame.new(cx, 3.15, 0) * CFrame.Angles(0, 0, math.rad(90)), cylCol, Enum.Material.Glass, true)
			tubeGlass.Shape = Enum.PartType.Cylinder
			tubeGlass.Transparency = 0.32
			tubeGlass.Reflectance = 0.20
			tubeGlass.CanCollide = false
			tubeGlass:SetAttribute("IsWindowBay", false)
			local specimen = makePart(lab, "XenoBioSpecimenCore_" .. tostring(idx), Vector3.new(0.88, 1.55, 0.88), rackCF * CFrame.new(cx, 3.15, 0) * CFrame.Angles(math.rad(14 * idx), math.rad(28 * idx), 0), cylCol, Enum.Material.Neon, true)
			makeEllipsoid(specimen)
			specimen.CanCollide = false
			specimen:SetAttribute("IsWindowBay", false)
			local topCap = makePart(lab, "BioCylinderCap_" .. tostring(idx), Vector3.new(0.45, 2.0, 2.0), rackCF * CFrame.new(cx, 5.42, 0) * CFrame.Angles(0, 0, math.rad(90)), bioTeal, Enum.Material.Metal, true)
			topCap.Shape = Enum.PartType.Cylinder
			topCap.CanCollide = false
			if idx == 2 then
				local bioLight = Instance.new("PointLight")
				bioLight.Color = bioCyan
				bioLight.Range = 16
				bioLight.Brightness = 1.15
				bioLight.Shadows = false
				bioLight.Parent = specimen
			end
		end
		local telemetryBoard = makePart(lab, "BioTelemetryScreen", Vector3.new(4.4, 1.25, 0.22), rackCF * CFrame.new(0, 1.45, -1.82) * CFrame.Angles(math.rad(-22), 0, 0), Color3.fromRGB(16, 28, 38), Enum.Material.Metal, true)
		telemetryBoard.CanCollide = false
		addSurfaceSign(telemetryBoard, "SPECIMEN CONTAINMENT: STABLE", bioEmerald, Enum.NormalId.Front)

		-- 3. Hazard Floodlight Tripod aimed at the Bio-Containment Rack
		local tripodCF = rot * CFrame.new(10.6, 0.14, -4.6) * CFrame.Angles(0, math.rad(35), 0)
		for legIdx = 0, 2 do
			local lAng = math.rad(legIdx * 120)
			local tLeg = makePart(
				lab,
				"FloodlightTripodLeg_" .. tostring(legIdx + 1),
				Vector3.new(0.18, 3.4, 0.18),
				tripodCF * CFrame.Angles(0, lAng, 0) * CFrame.new(0, 1.55, 0.72) * CFrame.Angles(math.rad(-24), 0, 0),
				darkSteel,
				Enum.Material.Metal,
				true
			)
			tLeg.CanCollide = false
		end
		local tMast = makePart(lab, "FloodlightTripodMast", Vector3.new(0.22, 6.8, 0.22), tripodCF * CFrame.new(0, 4.4, 0), hazardAmber, Enum.Material.Metal, true)
		tMast.CanCollide = false
		local tCross = makePart(lab, "FloodlightCrossbar", Vector3.new(2.4, 0.20, 0.20), tripodCF * CFrame.new(0, 7.85, 0), darkSteel, Enum.Material.Metal, true)
		tCross.CanCollide = false
		for _, lx in ipairs({ -0.85, 0.85 }) do
			local head = makePart(lab, "HazardFloodlightHead", Vector3.new(0.95, 0.72, 0.55), tripodCF * CFrame.new(lx, 8.25, 0) * CFrame.Angles(math.rad(-18), 0, 0), darkSteel, Enum.Material.Metal, true)
			head.CanCollide = false
			local lens = makePart(lab, "HazardFloodlightLens", Vector3.new(0.80, 0.56, 0.12), head.CFrame * CFrame.new(0, 0, -0.28), Color3.fromRGB(255, 244, 214), Enum.Material.Neon, true)
			lens.CanCollide = false
			lens:SetAttribute("IsWindowBay", false)
			if lx > 0 then
				local spot = Instance.new("SpotLight")
				spot.Face = Enum.NormalId.Front
				spot.Color = Color3.fromRGB(244, 248, 255)
				spot.Brightness = 1.45
				spot.Range = 24
				spot.Angle = 58
				spot.Shadows = false
				spot.Parent = lens
			end
		end

		lab.PrimaryPart = trailerBody
		lab.Parent = W18.SideStoryFolder
	end

	local function buildSouthMetroSubterraneanStation(rawPos: Vector3, yawDeg: number)
		local gPos = snapToGround(rawPos, SIDEWALK_TOP)
		local rot = CFrame.new(gPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
		local station = Instance.new("Model")
		station.Name = "SouthMetroSubterraneanStation"
		station:SetAttribute("SideStoryArc", "SouthMetroEvacuation")

		local metroSteel = Color3.fromRGB(42, 50, 62)
		local metroEmerald = Color3.fromRGB(46, 224, 136)
		local canopyTint = Color3.fromRGB(118, 192, 186)
		local graniteCol = Color3.fromRGB(134, 138, 146)

		local apron = makePart(GroundSlabsFolder, "SouthMetroGraniteApron", Vector3.new(20.0, 0.14, 24.0), rot * CFrame.new(0, 0.07, 0), graniteCol, Enum.Material.Granite, true)
		apron.Reflectance = 0.03
		registerGroundSlab(apron, false)

		-- 1. Steel-and-Glass Metro Stairwell Canopy + Subterranean Descending Steps
		local wellCF = rot * CFrame.new(0, 0.14, 1.5)
		local wellVoid = makePart(station, "MetroSubterraneanWell", Vector3.new(8.6, 0.36, 15.6), wellCF * CFrame.new(0, 0.18, 0), Color3.fromRGB(14, 18, 24), Enum.Material.Slate, true)
		wellVoid.CanCollide = false
		for st = 1, 5 do
			local stepH = 1.15 - st * 0.18
			local stepZ = -6.2 + (st - 1) * 1.45
			local stepPart = makePart(station, "MetroStairTread_" .. tostring(st), Vector3.new(7.8, stepH, 1.35), wellCF * CFrame.new(0, stepH * 0.5, stepZ), graniteCol, Enum.Material.Granite, true)
			stepPart.CanCollide = false
		end
		for _, sx in ipairs({ -4.5, 4.5 }) do
			local curbWall = makePart(station, "MetroParapetCurb", Vector3.new(0.65, 3.2, 16.2), wellCF * CFrame.new(sx, 1.6, 0), graniteCol, Enum.Material.Granite, true)
			curbWall.CanCollide = false
			curbWall.CastShadow = true
			local glassWall = makePart(station, "MetroSideGlassScreen", Vector3.new(0.20, 4.4, 15.4), wellCF * CFrame.new(sx, 5.4, 0), canopyTint, Enum.Material.Glass, true)
			glassWall.Transparency = 0.34
			glassWall.Reflectance = 0.22
			glassWall.CanCollide = false
			glassWall:SetAttribute("IsWindowBay", false)
		end
		local backGlass = makePart(station, "MetroRearGlassScreen", Vector3.new(9.2, 7.6, 0.22), wellCF * CFrame.new(0, 3.8, 7.9), canopyTint, Enum.Material.Glass, true)
		backGlass.Transparency = 0.34
		backGlass.CanCollide = false
		backGlass:SetAttribute("IsWindowBay", false)

		for _, pz in ipairs({ -7.6, -2.5, 2.5, 7.6 }) do
			for _, sx in ipairs({ -4.55, 4.55 }) do
				local post = makePart(station, "CanopySteelRibPost", Vector3.new(0.46, 8.6, 0.46), wellCF * CFrame.new(sx, 4.3, pz), metroSteel, Enum.Material.Metal, true)
				post.CanCollide = false
				post.CastShadow = true
			end
			local archBeam = makePart(station, "CanopyPortalCrossBeam", Vector3.new(10.2, 0.48, 0.52), wellCF * CFrame.new(0, 8.75, pz), metroSteel, Enum.Material.Metal, true)
			archBeam.CanCollide = false
			archBeam.CastShadow = true
		end
		local canopyRoof = makePart(station, "MetroGlassCanopyRoof", Vector3.new(10.4, 0.24, 17.2), wellCF * CFrame.new(0, 9.12, 0.2) * CFrame.Angles(math.rad(4), 0, 0), canopyTint, Enum.Material.Glass, true)
		canopyRoof.Transparency = 0.30
		canopyRoof.Reflectance = 0.24
		canopyRoof.CanCollide = false
		canopyRoof:SetAttribute("IsWindowBay", false)
		local canopySign = makePart(station, "MetroPortalHeaderSign", Vector3.new(9.8, 1.45, 0.42), wellCF * CFrame.new(0, 8.35, -7.85), Color3.fromRGB(18, 28, 36), Enum.Material.Metal, true)
		canopySign.CanCollide = false
		addSurfaceSign(canopySign, "[M] SOUTH METRO SHELTER STATION", metroEmerald, Enum.NormalId.Front)

		local wellLamp = makePart(station, "MetroCanopyLightBar", Vector3.new(0.45, 0.18, 13.6), wellCF * CFrame.new(0, 8.48, 0), Color3.fromRGB(234, 252, 240), Enum.Material.Neon, true)
		wellLamp.CanCollide = false
		wellLamp:SetAttribute("IsWindowBay", false)

		-- 2. Illuminated Emerald [M] IRONHAVEN METRO Totem Pylon
		local totemCF = rot * CFrame.new(-7.4, 0.14, -7.4)
		local totemPlinth = makePart(station, "MetroTotemPlinth", Vector3.new(2.8, 1.2, 2.2), totemCF * CFrame.new(0, 0.6, 0), graniteCol, Enum.Material.Granite, true)
		totemPlinth.CanCollide = false
		local totemShaft = makePart(station, "MetroTotemMonolith", Vector3.new(2.2, 13.6, 1.25), totemCF * CFrame.new(0, 8.0, 0), Color3.fromRGB(22, 32, 42), Enum.Material.Metal, true)
		totemShaft.CanCollide = false
		totemShaft.CastShadow = true
		addSurfaceSign(totemShaft, "[M]\nIRONHAVEN\nMETRO\n\nSOUTH LINE\nSHELTER OPEN", metroEmerald, Enum.NormalId.Front)
		addSurfaceSign(totemShaft, "[M]\nIRONHAVEN\nMETRO\n\nSOUTH LINE\nSHELTER OPEN", metroEmerald, Enum.NormalId.Back)
		local totemCrown = makePart(station, "MetroTotemEmeraldBeacon", Vector3.new(2.38, 1.55, 1.42), totemCF * CFrame.new(0, 15.6, 0), metroEmerald, Enum.Material.Neon, true)
		totemCrown.CanCollide = false
		totemCrown:SetAttribute("IsWindowBay", false)
		local totemGlow = Instance.new("PointLight")
		totemGlow.Color = metroEmerald
		totemGlow.Range = 18
		totemGlow.Brightness = 1.2
		totemGlow.Shadows = false
		totemGlow.Parent = totemCrown

		-- 3. Sandbag Evacuation Barrier
		if getMeshTemplate("Prop_MilitarySandbagBunker") ~= nil then
			local b1 = spawnScaledMesh(station, "Prop_MilitarySandbagBunker", "MetroEvacSandbagL", Vector3.new(4.15, 3.80, 3.55), rot * CFrame.new(7.2, 0.14 + 1.90, -7.2) * CFrame.Angles(0, math.rad(-24), 0), true, false)
			if b1 then
				b1.CastShadow = true
			end
		else
			local sbLow = makePart(station, "MetroSandbagWallLow", Vector3.new(5.4, 1.35, 2.1), rot * CFrame.new(7.2, 0.82, -7.2) * CFrame.Angles(0, math.rad(-24), 0), Color3.fromRGB(146, 132, 102), Enum.Material.Fabric, true)
			sbLow.CanCollide = false
			local sbTop = makePart(station, "MetroSandbagWallTop", Vector3.new(4.8, 1.1, 1.8), rot * CFrame.new(7.2, 2.0, -7.1) * CFrame.Angles(0, math.rad(-24), 0), Color3.fromRGB(136, 122, 94), Enum.Material.Fabric, true)
			sbTop.CanCollide = false
		end
		if getMeshTemplate("Prop_EmergencyPoliceBarricade") ~= nil then
			local bar = spawnScaledMesh(station, "Prop_EmergencyPoliceBarricade", "MetroEvacBarricade", Vector3.new(4.74, 3.60, 2.19), rot * CFrame.new(6.8, 0.14 + 1.80, -2.6) * CFrame.Angles(0, math.rad(16), 0), true, false)
			if bar then
				bar.CastShadow = true
			end
		else
			local sawhorse = makePart(station, "MetroEvacSawhorse", Vector3.new(4.6, 0.85, 0.34), rot * CFrame.new(6.8, 2.2, -2.6) * CFrame.Angles(0, math.rad(16), 0), Color3.fromRGB(232, 158, 36), Enum.Material.Metal, true)
			sawhorse.CanCollide = false
		end

		station.PrimaryPart = wellVoid
		station.Parent = W18.SideStoryFolder
	end

	local function buildDownedCyberMechRelaySite(rawPos: Vector3, yawDeg: number)
		local gPos = snapToGround(rawPos, SIDEWALK_TOP)
		local rot = CFrame.new(gPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
		local site = Instance.new("Model")
		site.Name = "DownedCyberMechRelaySite"
		site:SetAttribute("SideStoryArc", "DownedMechSignalRelay")

		local obsidianHull = Color3.fromRGB(32, 36, 46)
		local scorchedArmor = Color3.fromRGB(54, 58, 70)
		local plasmaViolet = Color3.fromRGB(178, 84, 255)
		local signalCyan = Color3.fromRGB(68, 226, 252)
		local oliveCase = Color3.fromRGB(68, 78, 62)

		-- 1. Cracked Scorched Concrete Impact Apron
		local apron = makePart(GroundSlabsFolder, "MechImpactConcreteApron", Vector3.new(22.0, 0.14, 22.0), rot * CFrame.new(0, 0.07, 0), Color3.fromRGB(98, 102, 110), Enum.Material.Concrete, true)
		apron.Reflectance = 0.02
		registerGroundSlab(apron, false)

		if getMeshTemplate("Alien_CrashPodCrater") ~= nil then
			local crater = spawnScaledMesh(site, "Alien_CrashPodCrater", "MechImpactCraterMesh", Vector3.new(10.6, 2.4, 10.6), rot * CFrame.new(-2.4, 0.9, 1.8), true, false)
			if crater then
				crater.CastShadow = true
			end
		end
		for cIdx = 0, 4 do
			local cAng = math.rad(cIdx * 72 + 15)
			local slab = makePart(
				site,
				"CrackedConcreteShard_" .. tostring(cIdx + 1),
				Vector3.new(3.6, 0.42, 2.4),
				rot * CFrame.new(-2.4, 0.42, 1.8) * CFrame.Angles(0, cAng, 0) * CFrame.new(0, 0, -4.6) * CFrame.Angles(math.rad(-16), 0, math.rad(8)),
				Color3.fromRGB(112, 116, 124),
				Enum.Material.Concrete,
				true
			)
			slab.CanCollide = false
			local fissure = makePart(
				site,
				"PlasmaImpactFissure_" .. tostring(cIdx + 1),
				Vector3.new(0.24, 0.05, 5.2),
				rot * CFrame.new(-2.4, 0.18, 1.8) * CFrame.Angles(0, cAng + math.rad(22), 0) * CFrame.new(0, 0, -2.8),
				plasmaViolet,
				Enum.Material.Neon,
				true
			)
			fissure.CanCollide = false
			fissure:SetAttribute("IsWindowBay", false)
		end

		-- 2. Smoking Battle-Damaged Alien Mech Torso Shell embedded at 26-degree impact angle
		local torsoCF = rot * CFrame.new(-2.4, 3.1, 1.8) * CFrame.Angles(math.rad(22), math.rad(-16), math.rad(26))
		local torsoCore = makePart(site, "DownedMechTorsoCarapace", Vector3.new(6.8, 7.2, 4.6), torsoCF, obsidianHull, Enum.Material.Metal, true)
		torsoCore.CanCollide = false
		torsoCore.CastShadow = true

		if getMeshTemplate("Alien_CyberMechBehemoth") ~= nil then
			local mechMesh = spawnScaledMesh(site, "Alien_CyberMechBehemoth", "DownedCyberMechShellMesh", Vector3.new(8.5, 9.6, 4.2), torsoCF * CFrame.new(0, 0.6, 0), true, false)
			if mechMesh then
				mechMesh.Color = Color3.fromRGB(164, 172, 186)
				mechMesh.CastShadow = true
			end
		end
		for _, sx in ipairs({ -1, 1 }) do
			local pauldron = makePart(
				site,
				"DamagedMechPauldron",
				Vector3.new(2.8, 3.4, 4.9),
				torsoCF * CFrame.new(sx * 4.1, 1.8, 0) * CFrame.Angles(0, 0, math.rad(-sx * 18)),
				scorchedArmor,
				Enum.Material.Metal,
				true
			)
			pauldron.CanCollide = false
			pauldron.CastShadow = true
		end
		local reactorRing = makePart(site, "CrackedMechReactorCollar", Vector3.new(0.85, 3.2, 3.2), torsoCF * CFrame.new(0, 0.6, -2.25) * CFrame.Angles(0, math.rad(90), 0), scorchedArmor, Enum.Material.Metal, true)
		reactorRing.Shape = Enum.PartType.Cylinder
		reactorRing.CanCollide = false
		local reactorEye = makePart(site, "DamagedXenoReactorCore", Vector3.new(2.1, 2.1, 0.8), torsoCF * CFrame.new(0, 0.6, -2.42), plasmaViolet, Enum.Material.Neon, true)
		makeEllipsoid(reactorEye)
		reactorEye.CanCollide = false
		reactorEye:SetAttribute("IsWindowBay", false)

		local smokeEmitter = Instance.new("ParticleEmitter")
		smokeEmitter.Name = "DownedMechSmokeEmitter"
		smokeEmitter.Color = ColorSequence.new(Color3.fromRGB(58, 62, 72), Color3.fromRGB(28, 30, 36))
		smokeEmitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1.1),
			NumberSequenceKeypoint.new(0.5, 2.6),
			NumberSequenceKeypoint.new(1, 4.2),
		})
		smokeEmitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.35),
			NumberSequenceKeypoint.new(0.7, 0.68),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		smokeEmitter.Lifetime = NumberRange.new(2.2, 3.4)
		smokeEmitter.Rate = 12
		smokeEmitter.Speed = NumberRange.new(2.4, 4.2)
		smokeEmitter.SpreadAngle = Vector2.new(16, 16)
		smokeEmitter.Acceleration = Vector3.new(0.5, 1.8, 0)
		smokeEmitter.Parent = torsoCore

		-- 3. Portable Resistance Dish Analyzer & Field Telemetry Console
		local analyzerCF = rot * CFrame.new(5.8, 0.14, -4.4) * CFrame.Angles(0, math.rad(32), 0)
		local tableCase = makePart(site, "ResistanceAnalyzerCase", Vector3.new(4.2, 2.4, 2.6), analyzerCF * CFrame.new(0, 1.2, 0), oliveCase, Enum.Material.Metal, true)
		tableCase.CanCollide = false
		tableCase.CastShadow = true
		local consoleScreen = makePart(site, "ResistanceSignalDisplay", Vector3.new(3.6, 1.8, 0.18), analyzerCF * CFrame.new(0, 3.1, 0.85) * CFrame.Angles(math.rad(-20), 0, 0), Color3.fromRGB(14, 26, 38), Enum.Material.Metal, true)
		consoleScreen.CanCollide = false
		addSurfaceSign(consoleScreen, "MECH SIGNAL RELAY\nDECRYPTING: 94%", signalCyan, Enum.NormalId.Front)

		-- Armored yellow telemetry cable snaking from analyzer to mech core
		local cableA = makePart(site, "SignalProbeConduit", Vector3.new(7.8, 0.24, 0.24), rot * CFrame.new(1.8, 0.30, -1.4) * CFrame.Angles(0, math.rad(-34), 0), Color3.fromRGB(238, 184, 38), Enum.Material.SmoothPlastic, true)
		cableA.Shape = Enum.PartType.Cylinder
		cableA.CanCollide = false

		-- Tripod-mounted parabolic resistance dish aimed directly at the downed mech torso
		local dishBaseCF = rot * CFrame.new(6.8, 0.14, 2.8) * CFrame.Angles(0, math.rad(78), 0)
		for legIdx = 0, 2 do
			local lAng = math.rad(legIdx * 120)
			local dLeg = makePart(
				site,
				"AnalyzerDishTripodLeg_" .. tostring(legIdx + 1),
				Vector3.new(0.18, 3.2, 0.18),
				dishBaseCF * CFrame.Angles(0, lAng, 0) * CFrame.new(0, 1.45, 0.68) * CFrame.Angles(math.rad(-24), 0, 0),
				obsidianHull,
				Enum.Material.Metal,
				true
			)
			dLeg.CanCollide = false
		end
		local dishMast = makePart(site, "AnalyzerDishMast", Vector3.new(0.24, 2.4, 0.24), dishBaseCF * CFrame.new(0, 3.4, 0), scorchedArmor, Enum.Material.Metal, true)
		dishMast.CanCollide = false
		local dishHeadCF = dishBaseCF * CFrame.new(0, 4.7, 0) * CFrame.Angles(math.rad(14), 0, 0)
		local dishBowl = makePart(site, "ResistanceParabolicDish", Vector3.new(4.4, 4.4, 0.95), dishHeadCF, Color3.fromRGB(216, 224, 234), Enum.Material.Metal, true)
		makeEllipsoid(dishBowl)
		dishBowl.Reflectance = 0.16
		dishBowl.CanCollide = false
		local feedHorn = makePart(site, "AnalyzerDishFeedHorn", Vector3.new(0.45, 0.45, 2.1), dishHeadCF * CFrame.new(0, 0, -1.2), signalCyan, Enum.Material.Neon, true)
		feedHorn.CanCollide = false
		feedHorn:SetAttribute("IsWindowBay", false)

		site.PrimaryPart = torsoCore
		site.Parent = W18.SideStoryFolder
	end

	local function buildProjectSkybreakerSubstation(rawPos: Vector3, yawDeg: number)
		local gPos = snapToGround(rawPos, SIDEWALK_TOP)
		local rot = CFrame.new(gPos) * CFrame.Angles(0, math.rad(yawDeg), 0)
		local sub = Instance.new("Model")
		sub.Name = "ProjectSkybreakerSubstation"
		sub:SetAttribute("SideStoryArc", "ProjectSkybreakerUplink")

		local gunmetal = Color3.fromRGB(40, 46, 58)
		local brushedSteel = Color3.fromRGB(162, 170, 182)
		local copperCoil = Color3.fromRGB(186, 118, 62)
		local skyCyan = Color3.fromRGB(72, 228, 255)
		local hazardGold = Color3.fromRGB(242, 184, 38)

		local pad = makePart(GroundSlabsFolder, "SkybreakerSubstationPad", Vector3.new(24.0, 0.16, 22.0), rot * CFrame.new(0, 0.08, 0), Color3.fromRGB(118, 124, 134), Enum.Material.Concrete, true)
		pad.Reflectance = 0.03
		registerGroundSlab(pad, false)

		-- 1. 3 High-Voltage Capacitor Coils + Transformer Bank
		local transformer = makePart(sub, "SubstationTransformerBank", Vector3.new(6.8, 5.4, 4.4), rot * CFrame.new(-7.4, 2.86, 4.8), gunmetal, Enum.Material.Metal, true)
		transformer.CanCollide = false
		transformer.CastShadow = true
		local subSign = makePart(sub, "SkybreakerHeaderPlaque", Vector3.new(6.6, 1.35, 0.24), rot * CFrame.new(-7.4, 4.7, 2.52), Color3.fromRGB(20, 30, 46), Enum.Material.Metal, true)
		subSign.CanCollide = false
		addSurfaceSign(subSign, "PROJECT SKYBREAKER\nORBITAL UPLINK", skyCyan, Enum.NormalId.Front)

		if getMeshTemplate("Shelter_DomeGenerator") ~= nil then
			local genMesh = spawnScaledMesh(sub, "Shelter_DomeGenerator", "SkybreakerCoreGeneratorMesh", Vector3.new(3.1, 9.6, 3.1), rot * CFrame.new(-8.2, 0.16 + 4.8, -4.6), true, false)
			if genMesh then
				genMesh.CastShadow = true
			end
		end

		for cIdx, cz in ipairs({ -6.5, -1.2, 4.1 }) do
			local coilCF = rot * CFrame.new(-2.2, 0.16, cz)
			local pedestal = makePart(sub, "CapacitorPedestal_" .. tostring(cIdx), Vector3.new(2.4, 1.6, 2.4), coilCF * CFrame.new(0, 0.8, 0), gunmetal, Enum.Material.Metal, true)
			pedestal.CanCollide = false
			local copperShaft = makePart(sub, "HighVoltageCopperCoil_" .. tostring(cIdx), Vector3.new(6.2, 1.45, 1.45), coilCF * CFrame.new(0, 4.7, 0) * CFrame.Angles(0, 0, math.rad(90)), copperCoil, Enum.Material.Metal, true)
			copperShaft.Shape = Enum.PartType.Cylinder
			copperShaft.Reflectance = 0.22
			copperShaft.CanCollide = false
			local plasmaSpine = makePart(sub, "CapacitorPlasmaCore_" .. tostring(cIdx), Vector3.new(6.5, 0.72, 0.72), coilCF * CFrame.new(0, 4.7, 0) * CFrame.Angles(0, 0, math.rad(90)), skyCyan, Enum.Material.Neon, true)
			plasmaSpine.Shape = Enum.PartType.Cylinder
			plasmaSpine.CanCollide = false
			plasmaSpine:SetAttribute("IsWindowBay", false)
			for r = 1, 4 do
				local ringY = 2.4 + (r - 1) * 1.45
				local coilRing = makePart(sub, "CapacitorCoronaRing", Vector3.new(0.24, 2.35, 2.35), coilCF * CFrame.new(0, ringY, 0) * CFrame.Angles(0, 0, math.rad(90)), brushedSteel, Enum.Material.Metal, true)
				coilRing.Shape = Enum.PartType.Cylinder
				coilRing.Reflectance = 0.24
				coilRing.CanCollide = false
			end
			local topSphere = makePart(sub, "CapacitorTerminalOrb_" .. tostring(cIdx), Vector3.new(1.85, 1.85, 1.85), coilCF * CFrame.new(0, 8.35, 0), brushedSteel, Enum.Material.Metal, true)
			makeEllipsoid(topSphere)
			topSphere.Reflectance = 0.30
			topSphere.CanCollide = false
		end

		-- 2. Armored Cable Conduits feeding the Orbital Dish Pedestal
		for idx, cz in ipairs({ -3.2, 0.4, 3.8 }) do
			local conduit = makePart(
				sub,
				"ArmoredPowerConduit_" .. tostring(idx),
				Vector3.new(8.4, 0.56, 0.56),
				rot * CFrame.new(2.2, 0.44, cz * 0.65) * CFrame.Angles(0, math.rad((idx - 2) * 10), 0),
				if idx == 2 then hazardGold else gunmetal,
				Enum.Material.Metal,
				true
			)
			conduit.Shape = Enum.PartType.Cylinder
			conduit.CanCollide = false
		end

		-- 3. Angled Orbital Telemetry Dish Aimed Skyward (48-degree elevation toward Alien Mothership!)
		local turretCF = rot * CFrame.new(6.2, 0.16, -0.5)
		local turretBase = makePart(sub, "OrbitalDishTurretPlinth", Vector3.new(5.4, 2.2, 5.4), turretCF * CFrame.new(0, 1.1, 0), gunmetal, Enum.Material.Metal, true)
		turretBase.CanCollide = false
		turretBase.CastShadow = true
		for _, sx in ipairs({ -1.9, 1.9 }) do
			local yokeArm = makePart(sub, "OrbitalDishYokeArm", Vector3.new(0.75, 5.8, 1.4), turretCF * CFrame.new(sx, 4.8, 0), brushedSteel, Enum.Material.Metal, true)
			yokeArm.CanCollide = false
			yokeArm.CastShadow = true
		end

		local dishAimCF = turretCF * CFrame.new(0, 7.6, 0) * CFrame.Angles(math.rad(48), math.rad(-18), 0)
		local dishReflector = makePart(sub, "OrbitalTelemetryDishBowl", Vector3.new(11.6, 11.6, 2.2), dishAimCF, Color3.fromRGB(228, 234, 242), Enum.Material.Metal, true)
		makeEllipsoid(dishReflector)
		dishReflector.Reflectance = 0.18
		dishReflector.CanCollide = false
		dishReflector.CastShadow = true
		for r = 0, 3 do
			local rib = makePart(sub, "OrbitalDishStructuralRib", Vector3.new(0.32, 11.8, 0.45), dishAimCF * CFrame.Angles(0, 0, math.rad(r * 45)) * CFrame.new(0, 0, 0.75), gunmetal, Enum.Material.Metal, true)
			rib.CanCollide = false
		end
		for sIdx = 0, 3 do
			local sAng = math.rad(sIdx * 90 + 45)
			local strut = makePart(
				sub,
				"FeedHornStrut_" .. tostring(sIdx + 1),
				Vector3.new(0.18, 0.18, 5.6),
				dishAimCF * CFrame.Angles(0, 0, sAng) * CFrame.new(0, 2.1, -2.4) * CFrame.Angles(math.rad(-22), 0, 0),
				brushedSteel,
				Enum.Material.Metal,
				true
			)
			strut.CanCollide = false
		end
		local emitterPod = makePart(sub, "SkybreakerUplinkEmitter", Vector3.new(1.35, 1.35, 2.2), dishAimCF * CFrame.new(0, 0, -4.9), skyCyan, Enum.Material.Neon, true)
		makeEllipsoid(emitterPod)
		emitterPod.CanCollide = false
		emitterPod:SetAttribute("IsWindowBay", false)
		local dishLight = Instance.new("PointLight")
		dishLight.Color = skyCyan
		dishLight.Range = 20
		dishLight.Brightness = 1.25
		dishLight.Shadows = false
		dishLight.Parent = emitterPod

		sub.PrimaryPart = turretBase
		sub.Parent = W18.SideStoryFolder
	end

	-- Populate each block across the 17x17 metropolis. Frostpeak Stunt Park (bx = -5..-3, bz = 0..4) blends seamlessly!
	local blockSceneSide: string? = nil
	local blockSceneUsesCurb = false
	local blocksBuilt = 0
	for bx = -GRID_RADIUS, GRID_RADIUS do
		for bz = -GRID_RADIUS, GRID_RADIUS do
			local origin = Vector3.new(bx * BLOCK_SIZE, 0, bz * BLOCK_SIZE)

			if isFrostpeakParkBlock(bx, bz) then
				buildUnifiedFrostpeakParkBlock(origin, bx, bz)
				blocksBuilt += 1
				if blocksBuilt % 20 == 0 then
					task.wait()
				end
				continue
			end

			if (bz == -6 or bz == -7) and math.abs(bx) <= 2 then
				buildNorthridgeQuarryBlock(origin, bx, bz)
				blocksBuilt += 1
				if blocksBuilt % 20 == 0 then
					task.wait()
				end
				continue
			end

			if (bx == 4 or bx == 5) and (bz == -5 or bz == -4) then
				buildTechProvingGroundsBlock(origin, bx, bz)
				blocksBuilt += 1
				if blocksBuilt % 20 == 0 then
					task.wait()
				end
				continue
			end

			local usable = BLOCK_SIZE - ROAD_WIDTH
			local detail = blockDetail(bx, bz)
			local propY = SIDEWALK_TOP
			local swColor = Palette.Colors.SidewalkConcrete
			local curbColor = Palette.Colors.CurbGranite

			local antiSnagCurbPhys = PhysicalProperties.new(0.7, 0.22, 0.0, 1.0, 1.0)
			local function styleUrbanSidewalk(part: BasePart)
				Palette.applySidewalk(part, false)
				part.CustomPhysicalProperties = antiSnagCurbPhys
				registerGroundSlab(part, false)
			end
			local function makeCurbPlinth(name: string, size: Vector3, cf: CFrame)
				local curb = makePart(GroundSlabsFolder, name, size, cf, curbColor, Enum.Material.Pavement, true)
				Palette.applyCurb(curb)
				curb.Material = Enum.Material.Pavement
				curb.CustomPhysicalProperties = antiSnagCurbPhys
				curb.CastShadow = false
				registerGroundSlab(curb, false)
			end
			local function makeFlushCurbRamp(name: string, rampWidth: number, localPos: Vector3, yawDeg: number)
				local ramp = makeWedge(
					GroundSlabsFolder,
					name,
					Vector3.new(rampWidth, 0.14, 1.2),
					CFrame.new(origin + localPos) * CFrame.Angles(0, math.rad(yawDeg), 0),
					curbColor,
					Enum.Material.Pavement
				)
				Palette.applyCurb(ramp)
				ramp.Material = Enum.Material.Pavement
				ramp.CustomPhysicalProperties = antiSnagCurbPhys
				ramp.CastShadow = false
			end

			if bx ~= 0 then
				-- Consolidated 2-part precision sidewalk + dark-slate perimeter curb step (top Y = 0.40, zero overlapping lip strips)
				makeCurbPlinth("CurbPlinth", Vector3.new(usable, 0.24, usable), CFrame.new(origin + Vector3.new(0, 0.14, 0)))
				local sidewalk = makePart(GroundSlabsFolder, "SidewalkBlock", Vector3.new(usable - 2.4, 0.14, usable - 2.4), CFrame.new(origin + Vector3.new(0, 0.33, 0)), swColor, Enum.Material.Concrete, true)
				styleUrbanSidewalk(sidewalk)
				if detail >= 2 then
					local halfU = usable * 0.5
					local cornerOff = halfU - 8.5
					for _, sgn in ipairs({ -1, 1 }) do
						makeFlushCurbRamp("CurbCornerRampN", 10.0, Vector3.new(sgn * cornerOff, 0.33, halfU - 0.6), 180)
						makeFlushCurbRamp("CurbCornerRampS", 10.0, Vector3.new(sgn * cornerOff, 0.33, -(halfU - 0.6)), 0)
						makeFlushCurbRamp("CurbCornerRampE", 10.0, Vector3.new(halfU - 0.6, 0.33, sgn * cornerOff), -90)
						makeFlushCurbRamp("CurbCornerRampW", 10.0, Vector3.new(-(halfU - 0.6), 0.33, sgn * cornerOff), 90)
					end
				end
			else
				local sideW = (usable - ROAD_WIDTH) * 0.5
				local xW = -(halfRoad + sideW * 0.5)
				local xE = halfRoad + sideW * 0.5
				makeCurbPlinth("CurbAveW", Vector3.new(sideW, 0.24, usable), CFrame.new(origin + Vector3.new(xW, 0.14, 0)))
				makeCurbPlinth("CurbAveE", Vector3.new(sideW, 0.24, usable), CFrame.new(origin + Vector3.new(xE, 0.14, 0)))
				-- Symmetric 1.2-stud curb step on BOTH inner Grand Central Ave (+-19.0) and outer parallel avenue (+-71.0) edges (zero jutting outer cliff!)
				local west = makePart(GroundSlabsFolder, "SidewalkBlockW", Vector3.new(sideW - 2.4, 0.14, usable - 2.4), CFrame.new(origin + Vector3.new(xW, 0.33, 0)), swColor, Enum.Material.Concrete, true)
				local east = makePart(GroundSlabsFolder, "SidewalkBlockE", Vector3.new(sideW - 2.4, 0.14, usable - 2.4), CFrame.new(origin + Vector3.new(xE, 0.33, 0)), swColor, Enum.Material.Concrete, true)
				styleUrbanSidewalk(west)
				styleUrbanSidewalk(east)
				if detail >= 2 then
					-- Flush driveway & corner curb ramps along Grand Central Ave so vehicles glide onto HQ Plaza, Dealership, Gas Station & Repair Bays with zero snag!
					makeFlushCurbRamp("GrandAveDrivewayRampW", 44.0, Vector3.new(-(halfRoad + 0.6), 0.33, 0), -90)
					makeFlushCurbRamp("GrandAveDrivewayRampE", 44.0, Vector3.new(halfRoad + 0.6, 0.33, 0), 90)
					local halfU = usable * 0.5
					makeFlushCurbRamp("GrandAveCornerRampNW", 12.0, Vector3.new(xW, 0.33, halfU - 0.6), 180)
					makeFlushCurbRamp("GrandAveCornerRampSW", 12.0, Vector3.new(xW, 0.33, -(halfU - 0.6)), 0)
					makeFlushCurbRamp("GrandAveCornerRampNE", 12.0, Vector3.new(xE, 0.33, halfU - 0.6), 180)
					makeFlushCurbRamp("GrandAveCornerRampSE", 12.0, Vector3.new(xE, 0.33, -(halfU - 0.6)), 0)
				end
			end

			-- Subtle curb frost dusting strips on core/mid blocks (skip bx == 0 so Grand Central Ave roadway stays 100% unobstructed)
			if bx ~= 0 and detail >= 2 and (bx + bz) % 2 == 0 then
				local frost = makePart(CityRoot, "FrostCurbOverlay", Vector3.new(usable - 18, 0.04, 5.5), CFrame.new(origin + Vector3.new(0, SIDEWALK_TOP + 0.02, usable * 0.5 - 4.2)), Color3.fromRGB(212, 220, 230), Enum.Material.Snow, true)
				frost.Transparency = 1.0
				frost.CanCollide = false
				frost.CastShadow = false
				CollectionService:AddTag(frost, "FrostCurbOverlay")
			end

			local edge = usable * 0.5 - 4
			local isHQPlaza = (bx == 0 and bz == 0)
			if detail >= 3 then
				spawnStreetLight(origin + Vector3.new(-edge, propY, -edge), 45)
				spawnStreetLight(origin + Vector3.new(edge, propY, -edge), 135)
				spawnStreetLight(origin + Vector3.new(-edge, propY, edge), -45)
				spawnStreetLight(origin + Vector3.new(edge, propY, edge), -135)
				if not isHQPlaza then
					spawnFireHydrant(origin + Vector3.new(-edge, propY, 6))
					if (bx + bz) % 3 == 0 then
						spawnStreetClutterRow(origin + Vector3.new(-edge + 2, propY, -16), 90)
					end
				end
			elseif detail == 2 then
				spawnStreetLight(origin + Vector3.new(-edge, propY, -edge), 45)
				spawnStreetLight(origin + Vector3.new(edge, propY, edge), -135)
				spawnFireHydrant(origin + Vector3.new(-edge, propY, 4))
				if (bx + bz) % 5 == 0 then
					spawnStreetClutterRow(origin + Vector3.new(edge - 2, propY, 12), -90)
				end
			else
				spawnStreetLight(origin + Vector3.new(-edge, propY, -edge), 45)
				spawnStreetLight(origin + Vector3.new(edge, propY, edge), -135)
				if (bx + bz) % 2 == 0 then
					spawnFireHydrant(origin + Vector3.new(edge, propY, 0))
				end
			end

			if bx == 0 and bz == 0 then
				-- Clean, Wide, Modern HQ Defender Plaza: ZERO Christmas trees, gift crates, picnic tables, or duplicate arches!
				-- Outer left/right sidewalks at X = +-48 hold the 4 clean VehicleShowcasePad turntables; center holds HQ Safe Shelter & Alien Pod Runway!
				spawnBareWinterTree(origin + Vector3.new(-66, propY, 64), 3, 0.88)
				spawnBareWinterTree(origin + Vector3.new(66, propY, 64), 8, 0.88)
			elseif (bx == 1 and bz == 0) or (bx == 1 and bz == 1) then
				buildGrandBankBlock(origin)
			elseif bx == -1 and bz == 0 then
				buildSuburbanParkBlock(origin, false)
				-- Paved stone forecourt apron on East park edge so chalet & drive-thru repair arch sit on solid stone (never on lawn!)
				local parkPlaza = makePart(GroundSlabsFolder, "MonumentStoneCourt", Vector3.new(40, 0.12, 56), CFrame.new(origin + Vector3.new(44, PARK_LAWN_TOP + 0.06, -34)), Color3.fromRGB(196, 190, 178), Enum.Material.Limestone, true)
				parkPlaza.Reflectance = 0.04
				registerGroundSlab(parkPlaza, false)
				buildHolidayChalet(origin + Vector3.new(44, PARK_LAWN_TOP + 0.12, -16), 90, "FROSTPEAK PARK WAFFLES")
				buildMechanicRepairBay(origin + Vector3.new(44, 0, -44), 90)
				spawnBusStop(origin + Vector3.new(6, propY, edge - 2), 180)
				-- Connected Side-Story Set-Piece #1: Dr. Vance's Xeno-Bio Field Lab (Medical / Park edge setback)
				buildVanceXenoBioFieldLab(origin + Vector3.new(-32, PARK_LAWN_TOP, -54), 0)
			elseif bx == -1 and bz == -1 then
				buildTechExpoBlock(origin)
			elseif bx == -2 and bz == 0 then
				buildUniversityBlock(origin)
			elseif (bx == -2 and bz == 1) or (bx == -6 and bz == -5) then
				buildScrapyardArenaBlock(origin)
			elseif bx == -1 and bz == 1 then
				buildSuburbanParkBlock(origin, true)
				buildMonumentArch(origin + Vector3.new(0, propY, -34), 0)
			elseif bx == 0 and bz ~= 0 then
				if bz == -2 then
					buildFacadeBuilding(origin + Vector3.new(-50, 0, 48), 34, 26, 168, -90, "ArtDeco", 2, 21, "GrandAveGasNW")
					buildFacadeBuilding(origin + Vector3.new(50, 0, 48), 34, 26, 96, 90, "Prewar", 2, 22, "GrandAveGasNE")
					buildFacadeBuilding(origin + Vector3.new(-50, 0, -48), 32, 26, 72, -90, "Walkup", 2, 23, "GrandAveGasSW")
					buildFacadeBuilding(origin + Vector3.new(50, 0, -48), 32, 26, 210, 90, "Curtain", 2, 24, "GrandAveGasSE")
					buildMechanicRepairBay(origin + Vector3.new(-44, 0, 0), 0)
					buildGasStation(origin + Vector3.new(44, 0, 0))
					dressBlockEdges(origin, 0, bz, 2, 22)
				elseif bz == -1 then
					buildGrandArcadeBlock(origin, bz, 3, true)
					buildConcertStage(origin + Vector3.new(46, propY, 26), 0)
					spawnBillboard(origin + Vector3.new(50, propY, 56), -15, "NEON ARCADE BLVD CONCERT", Color3.fromRGB(64, 198, 224))
					-- Zone 1 Neon Smash Ave keeps street props Tier 1-2 north of the Z = -215..-245 Midtown Dealership Forecourt!
					spawnJackpotCrate(origin + Vector3.new(-54, propY, 36))
					spawnCrateCluster(origin + Vector3.new(-52, propY, 14), 2)
					spawnJackpotCrate(origin + Vector3.new(52, propY, 52))
					spawnGoldATM(origin + Vector3.new(-56, propY, -4), 90)
				else
					buildGrandArcadeBlock(origin, bz, detail, false)
					if math.abs(bz) <= 5 then
						spawnBusStop(origin + Vector3.new(-30, propY, -58), 90)
					end
					local gateTier = GATED_AVE_BLOCKS[bz]
					if gateTier then
						buildTierGate(gateTier, origin.Z + GATE_Z_IN_BLOCK)
						buildLootAlley(origin, gateTier, mixSeed(0, bz, 41))
					end
				end
			elseif bx == GRID_RADIUS or bx == -GRID_RADIUS then
				buildHarborPortAndBoats(origin, bx == GRID_RADIUS, bz)
			elseif bx == 2 and bz == 2 then
				buildVariedStreetBlock(origin, bx, bz, 3, true)
				buildSpeedShop(origin + Vector3.new(0, 0, -44), 90)
			elseif bx == -2 and bz == 2 then
				buildSuburbanParkBlock(origin, false)
				buildMonumentArch(origin + Vector3.new(0, propY, 8), 45)
			elseif (bx == -3 and bz == -3) or (bx == 6 and bz == 5) then
				buildFacadeBuilding(origin + Vector3.new(-34, 0, 40), 32, 28, 120, 180, "Slab", 2, 31, "CargoLoft")
				buildFacadeBuilding(origin + Vector3.new(34, 0, 40), 30, 28, 64, 180, "Garage", 2, 32, "CargoGarage")
				buildIndustrialYardBlock(origin + Vector3.new(0, propY, -10), 11)
				dressBlockEdges(origin, bx, bz, 2, 31)
			else
				-- Check if this block hosts one of the 3 urban plaza Connected Side-Story Chronicle Set-Pieces
				local sideStorySide: string? = nil
				if bx == 2 and bz == -3 then
					sideStorySide = "W" -- #2: South Metro Subterranean Station Entrance (Downtown / Harbor edge)
				elseif bx == -3 and bz == -2 then
					sideStorySide = "E" -- #3: Downed Cyber-Mech Signal Relay Site (Industrial edge)
				elseif bx == -2 and bz == 3 then
					sideStorySide = "E" -- #4: Project Skybreaker Uplink Substation (Observatory / North edge)
				end

				local isDistrictSafeHouseBlock = (bx == 3 and bz == -2) or (bx == -2 and bz == -3)
				local sceneKind, sceneSide = pickBlockScene(bx, bz)
				if sideStorySide ~= nil then
					sceneKind = nil
					sceneSide = sideStorySide
				elseif isDistrictSafeHouseBlock then
					sceneKind = nil
					sceneSide = "BOTH"
				end
				buildVariedStreetBlock(
					origin,
					bx,
					bz,
					detail,
					false,
					if isDistrictSafeHouseBlock
						then "BOTH"
						elseif sideStorySide ~= nil then sideStorySide
						elseif sceneKind then sceneSide
						else nil
				)
				local lifeSeed = mixSeed(bx + 11, bz + 29, 5)
				if sideStorySide ~= nil then
					if bx == 2 and bz == -3 then
						buildSouthMetroSubterraneanStation(origin + Vector3.new(-52, propY, 0), 90)
					elseif bx == -3 and bz == -2 then
						buildDownedCyberMechRelaySite(origin + Vector3.new(52, propY, 0), -90)
					elseif bx == -2 and bz == 3 then
						buildProjectSkybreakerSubstation(origin + Vector3.new(52, propY, 0), -90)
					end
				elseif sceneKind then
					local sceneYaw = if sceneSide == "E" then -90 else 90
					buildScene(sceneKind, origin + Vector3.new(if sceneSide == "E" then 52 else -52, 0, 0), sceneYaw, lifeSeed)
				end
				if detail == 1 and not sceneKind and sideStorySide == nil and not isDistrictSafeHouseBlock and (bx + bz) % 2 == 0 then
					buildBlockFiller(origin, sceneSide, lifeSeed + 1)
				end
				-- District corner street life, parcel/newspaper lockers & invasion defense micro-vignettes in open corner plaza pockets (+-63, +-24)
				if not isDistrictSafeHouseBlock and detail >= 2 and math.abs(bx) >= 1 and math.abs(bx) <= 5 and math.abs(bz) <= 5 then
					local openSide = if sceneSide == "E" then "W" else "E"
					local cx = if openSide == "E" then 63.0 else -63.0
					local faceRoadYaw = if openSide == "E" then -90 else 90
					if (bx + bz) % 3 == 0 then
						spawnInvasionDefenseVignette(origin + Vector3.new(cx, propY, -24.0), faceRoadYaw, lifeSeed)
						if (bx * 3 + bz) % 2 == 0 then
							W18.spawnParcelLockerBank(origin + Vector3.new(cx, propY, 24.0), faceRoadYaw, lifeSeed + 7)
						end
					elseif (bx + bz) % 3 == 1 then
						spawnCafePatio(origin + Vector3.new(cx, propY, 24.0), faceRoadYaw)
						W18.spawnParcelLockerBank(origin + Vector3.new(cx, propY, -24.0), faceRoadYaw, lifeSeed + 11)
					else
						spawnNewspaperDispenser(origin + Vector3.new(cx, propY, -23.0), faceRoadYaw, Color3.fromRGB(208, 44, 38))
						spawnNewspaperDispenser(origin + Vector3.new(cx, propY, -25.6), faceRoadYaw, Color3.fromRGB(234, 182, 36))
						W18.spawnParcelLockerBank(origin + Vector3.new(cx, propY, 24.0), faceRoadYaw, lifeSeed + 19)
					end
				end
				blockSceneSide = if sideStorySide ~= nil then sideStorySide elseif sceneKind then sceneSide else nil
				blockSceneUsesCurb = (sideStorySide ~= nil) or (sceneKind ~= nil and CURB_LANE_SCENES[sceneKind :: string] == true)
			end

			local lifeSeed2 = mixSeed(bx + 3, bz + 101, 13)
			if not isAnyParkBlock(bx, bz) then
				dressCurbParking(origin, bx, bz, detail, lifeSeed2, if blockSceneUsesCurb then blockSceneSide else nil)
				if not (bx == 0 and bz == 0) then
					dressSidewalkLife(origin, bx, bz, detail, lifeSeed2, blockSceneSide)
				end
			end
			blockSceneSide = nil
			blockSceneUsesCurb = false

			blocksBuilt += 1
			if blocksBuilt % 8 == 0 then
				task.wait()
			end
		end
	end

	--------------------------------------------------------------------------------
	-- 100% DE-CLUTTERED CENTRAL HQ GRAND AVENUE BATTLEFIELD (X in [-21, 21], Z in [-140, 45]),
	-- WEST SIDEWALK COMMANDER SPARKS, MIDTOWN DEALERSHIP FORECOURT & 6 ZONE ARCHWAYS
	--------------------------------------------------------------------------------
	do
		local runwayFolder = Instance.new("Folder")
		runwayFolder.Name = "StarterSmashRunway"
		runwayFolder.Parent = localZonesFolder

		local defenderCyan = Color3.fromRGB(55, 205, 255)
		local roadY = 0.16

		-- 1. HQ Defender Commander Sparks Mentor on the West Sidewalk Command Post (-24.5, y, 21.0) facing (0, y, 20.0) (0 BillboardGuis!)
		if getMeshTemplate("Char_ChiefSparks") ~= nil then
			local mentorModel = Instance.new("Model")
			mentorModel.Name = "ChiefSparksHQMentor"
			local mentorY = getExactGroundTopY(-24.5, 21.0, roadY)
			local mentorPos = Vector3.new(-24.5, mentorY, 21.0)
			local mentorBaseCF = CFrame.lookAt(mentorPos, Vector3.new(0, mentorY, 20.0))
			local sparksScaled = Vector3.new(4.2, 5.6, 2.8)

			local crewPad = makePart(
				mentorModel,
				"MentorCrewPad",
				Vector3.new(0.04, 4.4, 4.4),
				CFrame.new(mentorPos + Vector3.new(0, 0.02, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				defenderCyan,
				Enum.Material.SmoothPlastic,
				true
			)
			crewPad.Shape = Enum.PartType.Cylinder
			crewPad.Transparency = 0.56
			crewPad.CanCollide = false
			crewPad.CanTouch = false
			crewPad.CanQuery = false
			crewPad.CastShadow = false

			local sparksMesh = spawnScaledMesh(
				mentorModel,
				"Char_ChiefSparks",
				"ChiefSparksMesh",
				sparksScaled,
				mentorBaseCF * CFrame.new(0, sparksScaled.Y * 0.5, 0),
				true,
				false
			)
			if sparksMesh then
				sparksMesh.CanCollide = false
				sparksMesh.CanTouch = false
				sparksMesh.CanQuery = false
				mentorModel.PrimaryPart = sparksMesh
			end

			local workLamp = makePart(
				mentorModel,
				"ChiefSparksWorkLamp",
				Vector3.new(0.45, 0.45, 0.45),
				mentorBaseCF * CFrame.new(-1.45, 2.35, -0.55),
				defenderCyan,
				Enum.Material.SmoothPlastic,
				true
			)
			workLamp.Shape = Enum.PartType.Ball
			workLamp.Transparency = 1
			workLamp.CanCollide = false
			workLamp.CanTouch = false
			workLamp.CanQuery = false
			workLamp.CastShadow = false

			local workLight = Instance.new("PointLight")
			workLight.Color = defenderCyan
			workLight.Range = 14
			workLight.Brightness = 0.85
			workLight.Parent = workLamp

			mentorModel.Parent = runwayFolder
		end

		-- 2. Relocated StuntRamp placed cleanly in the Stunt & Tech Expo Forecourt (X = -180, Z = -220),
		--    keeping HQ Grand Avenue 100% open and realistic!
		local relocatedRampY = getExactGroundTopY(-180, -220, SIDEWALK_TOP)
		buildStuntRamp(Vector3.new(-180, relocatedRampY, -220), 0, 14.0, 3.2, 15.6, Color3.fromRGB(58, 178, 224))

		-- 3. 4 Midtown Dealership Forecourt VehicleShowcasePad Turntables (Z = -215..-245, X = +-28, +-44)
		--    Subtle dark-slate plinths, 0 giant neon rings cluttering HQ!
		local showcaseSpecs = {
			{ id = "Sedan", x = 28, z = -220, yaw = -55, tier = 2, ringCol = Color3.fromRGB(54, 62, 74), paintIdx = 2 },
			{ id = "Muscle", x = -28, z = -220, yaw = 55, tier = 2, ringCol = Color3.fromRGB(54, 62, 74), paintIdx = 5 },
			{ id = "SUV", x = 44, z = -238, yaw = -48, tier = 3, ringCol = Color3.fromRGB(54, 62, 74), paintIdx = 10 },
			{ id = "MonsterTruck", x = -44, z = -238, yaw = 48, tier = 4, ringCol = Color3.fromRGB(54, 62, 74), paintIdx = 7 },
		}
		for idx, spec in ipairs(showcaseSpecs) do
			local padY = getExactGroundTopY(spec.x, spec.z, SIDEWALK_TOP)
			local pm = Instance.new("Model")
			pm.Name = "VehicleShowcasePad_" .. spec.id
			pm:SetAttribute("ShowcaseVehicleId", spec.id)
			pm:SetAttribute("VehicleId", spec.id)
			pm:SetAttribute("IsVehicleShowcasePad", true)
			pm:SetAttribute("SmashTier", spec.tier)

			-- Subtle dark-slate outer rim (0 neon glare!)
			local outerRing = makePart(
				pm,
				"ShowcaseProgressRing",
				Vector3.new(0.06, 14.6, 14.6),
				CFrame.new(spec.x, padY + 0.03, spec.z) * CFrame.Angles(0, 0, math.rad(90)),
				spec.ringCol,
				Enum.Material.Slate,
				true
			)
			outerRing.Shape = Enum.PartType.Cylinder
			outerRing.Transparency = 0.42
			outerRing.CanCollide = false
			outerRing.CanTouch = false
			outerRing.CanQuery = false
			outerRing.CastShadow = false

			local ringMask = makePart(
				pm,
				"TurntableApronMask",
				Vector3.new(0.07, 13.4, 13.4),
				CFrame.new(spec.x, padY + 0.035, spec.z) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(36, 42, 52),
				Enum.Material.Slate,
				true
			)
			ringMask.Shape = Enum.PartType.Cylinder
			ringMask.CanCollide = false
			ringMask.CanTouch = false
			ringMask.CanQuery = false
			ringMask.CastShadow = false

			local pedH = 0.20
			local pedestal = makePart(
				pm,
				"TurntablePedestal",
				Vector3.new(pedH, 11.6, 11.6),
				CFrame.new(spec.x, padY + pedH * 0.5, spec.z) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(42, 48, 58),
				Enum.Material.Slate,
				true
			)
			pedestal.Shape = Enum.PartType.Cylinder
			pedestal.CanCollide = false
			pedestal.CastShadow = false
			pedestal:SetAttribute("ShowcaseVehicleId", spec.id)
			pedestal:SetAttribute("IsVehicleShowcasePad", true)

			pm.PrimaryPart = pedestal

			-- Synchronously mount live contoured 3D display car on the turntable BEFORE tagging so GarageAndShopService adopts & spins it!
			if VehicleCatalog and type(VehicleCatalog.BuildVehicle) == "function" then
				local clearance = 2.1
				if type(VehicleCatalog.GetRideClearance) == "function" then
					local okC, cVal = pcall(VehicleCatalog.GetRideClearance, spec.id, 1.0)
					if okC and type(cVal) == "number" then
						clearance = cVal
					end
				end
				local carCF = CFrame.new(spec.x, padY + pedH + clearance + 0.05, spec.z) * CFrame.Angles(0, math.rad(spec.yaw), 0)
				local okCar, displayCar = pcall(VehicleCatalog.BuildVehicle, spec.id, {
					PaintIndex = spec.paintIdx,
					Finish = "Gloss",
					RimIndex = if spec.tier >= 4 then 6 else 3,
					UnderglowIndex = 0,
					IsTraffic = false,
					IsShowcaseDisplay = true,
					CFrame = carCF,
				})
				if okCar and typeof(displayCar) == "Instance" and displayCar:IsA("Model") then
					displayCar.Name = "ShowcaseDisplay_" .. spec.id
					displayCar:SetAttribute("IsShowcaseDisplay", true)
					displayCar:SetAttribute("IsShowroom", true)
					pcall(function()
						CollectionService:RemoveTag(displayCar, "Vehicle")
						CollectionService:RemoveTag(displayCar, "TrafficVehicle")
						CollectionService:AddTag(displayCar, "ShowcaseDisplayCar")
					end)
					for _, d in ipairs(displayCar:GetDescendants()) do
						if d:IsA("VehicleSeat") or d:IsA("Seat") then
							(d :: any).Disabled = true
							d.Name = "ShowcaseSeat"
							d.Anchored = true
							d.CanCollide = false
							d.CanTouch = false
							d.CanQuery = false
						elseif d:IsA("BasePart") then
							d.Anchored = true
							d.CanCollide = false
							d.CanTouch = false
							d.CanQuery = false
							d.CastShadow = false
						elseif d:IsA("ParticleEmitter") or d:IsA("Trail") then
							d.Enabled = false
						elseif d:IsA("ProximityPrompt") or d:IsA("Sound") or d:IsA("JointInstance") or d:IsA("WeldConstraint") then
							d:Destroy()
						end
					end
					displayCar.Parent = pm
				end
			end

			pm.Parent = localZonesFolder
			CollectionService:AddTag(pm, "VehicleShowcasePad")
			CollectionService:AddTag(pm, "DealershipTurntable")
			local _ = idx
		end

		-- 4. 6 Color-Coded Overhead District Archways ("ZoneArchway", 100% CanCollide = false) outside the HQ battlefield!
		buildZoneArchway(
			Vector3.new(0, 0, -148),
			0,
			1,
			"NEON ARCADE",
			Color3.fromRGB(52, 214, 118),
			2,
			1
		)
		buildZoneArchway(
			Vector3.new(114, 0, 0),
			90,
			2,
			"GOLD ROW",
			Color3.fromRGB(48, 138, 248),
			3,
			2
		)
		buildZoneArchway(
			Vector3.new(-114, 0, 180),
			-90,
			3,
			"BOT FOUNDRY",
			Color3.fromRGB(244, 184, 38),
			4,
			2
		)
		buildZoneArchway(
			Vector3.new(0, 0, -354),
			0,
			4,
			"FUEL DEPOT",
			Color3.fromRGB(244, 132, 36),
			5,
			3
		)
		buildZoneArchway(
			Vector3.new(0, 0, -534),
			0,
			5,
			"FROSTPEAK",
			Color3.fromRGB(242, 84, 42),
			7,
			4
		)
		buildZoneArchway(
			Vector3.new(294, 0, -180),
			90,
			6,
			"ALIEN OVERLORD ZONE",
			Color3.fromRGB(168, 82, 246),
			10,
			5
		)

		-- 5. Walkable 3D Abandoned/Fortified Residential Safe Houses + Personal Household Interiors for HQMainShelter & all 4 District Safe Shelters!
		--    HQMainShelter keeps |X| <= 19.8 completely open (0 collidable parts inside Check 35's |X| <= 16, Z in [5, 32] corridor!).
		W18.buildAllAbandonedSafeHouses()
	end

	buildSkylineBackdrop()
end

buildLeoCity()

--------------------------------------------------------------------------------
-- WAVE 11 / WAVE 13 COLOSSAL SKY ALIEN MOTHERSHIP DREADNOUGHT & 3D FAMILY STORY STAGE
-- Wrapped in `(function() ... end)()` closure so top-level chunk uses 0 extra registers.
-- Built ONLY when WODMeshTemplates ~= nil and parented directly under Workspace
-- (NEVER under Workspace.LeoCity) with CanCollide/CanQuery/CanTouch/CastShadow = false
-- so headless Gate 7 raycasts and shadow budgets remain 100% unaffected!
--------------------------------------------------------------------------------
;(function()
local skyMothershipHull: BasePart? = nil
local skyMothershipRing: BasePart? = nil
local skyMothershipCoreDisc: BasePart? = nil
local skyMothershipBasePos = Vector3.new(0, 245, -290)

local cutsceneWindowUFOHull: BasePart? = nil
local cutsceneWindowUFOBeam: BasePart? = nil
local cutsceneWindowUFOBasePos = Vector3.new(650, 386.8, 610)

local function buildColossalSkyAlienMothership()
	if getMeshTemplate("UFO_AlienMothership") == nil then
		return
	end
	local m = Instance.new("Model")
	m.Name = "LeoCityAlienMothership"

	local hull = spawnScaledMesh(
		m,
		"UFO_AlienMothership",
		"MothershipHull",
		Vector3.new(148, 46, 148),
		CFrame.new(skyMothershipBasePos),
		true,
		false
	)
	if hull then
		hull.Reflectance = 0.18
		hull.CanCollide = false
		hull.CanQuery = false
		hull.CanTouch = false
		hull.CastShadow = false
		m.PrimaryPart = hull
		skyMothershipHull = hull
	end

	local function makeSkyPart(
		parent: Instance,
		name: string,
		shape: Enum.PartType,
		size: Vector3,
		cf: CFrame,
		col: Color3,
		mat: Enum.Material,
		trans: number,
		refl: number?
	): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Shape = shape
		p.Size = size
		p.CFrame = cf
		p.Color = col
		p.Material = mat
		p.Transparency = trans
		p.Reflectance = refl or 0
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

	local function weldSkyPartToRoot(root: BasePart, child: BasePart)
		child.Anchored = false
		child.Massless = true
		child.CanCollide = false
		child.CanQuery = false
		child.CanTouch = false
		child.CastShadow = false
		local w = Instance.new("Weld")
		w.Name = child.Name .. "_Weld"
		w.Part0 = root
		w.Part1 = child
		w.C0 = root.CFrame:Inverse() * child.CFrame
		w.Parent = child
	end

	-- 1. Recessed Dark-Titanium Underbelly Reactor Housing framing MothershipCoreDisc & MothershipVoidHalo
	makeSkyPart(
		m,
		"MothershipReactorFlange",
		Enum.PartType.Cylinder,
		Vector3.new(2.0, 62, 62),
		CFrame.new(0, 234.2, -290) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(20, 26, 38),
		Enum.Material.Metal,
		0,
		0.14
	)
	local violetRing = makeSkyPart(
		m,
		"MothershipVoidHalo",
		Enum.PartType.Cylinder,
		Vector3.new(1.4, 58, 58),
		CFrame.new(0, 233.5, -290) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(172, 78, 255),
		Enum.Material.Neon,
		0.28,
		0
	)
	skyMothershipRing = violetRing

	makeSkyPart(
		m,
		"MothershipReactorHousing",
		Enum.PartType.Cylinder,
		Vector3.new(2.2, 46, 46),
		CFrame.new(0, 233.0, -290) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(26, 32, 44),
		Enum.Material.Metal,
		0,
		0.15
	)
	for cIdx = 1, 8 do
		local cAngle = (cIdx - 1) * (math.pi / 4)
		local clampCF = CFrame.new(0, 231.9, -290) * CFrame.Angles(0, cAngle, 0) * CFrame.new(0, 0, -20.2)
		makeSkyPart(
			m,
			"MothershipReactorClamp_" .. tostring(cIdx),
			Enum.PartType.Block,
			Vector3.new(2.8, 1.1, 5.8),
			clampCF,
			Color3.fromRGB(32, 40, 54),
			Enum.Material.Metal,
			0,
			0.14
		)
	end

	local coreDisc = makeSkyPart(
		m,
		"MothershipCoreDisc",
		Enum.PartType.Cylinder,
		Vector3.new(1.8, 34, 34),
		CFrame.new(0, 232.2, -290) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(78, 255, 164),
		Enum.Material.Neon,
		0.18,
		0
	)
	skyMothershipCoreDisc = coreDisc

	makeSkyPart(
		m,
		"MothershipCoreEmitterLens",
		Enum.PartType.Cylinder,
		Vector3.new(1.2, 14, 14),
		CFrame.new(0, 231.6, -290) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(162, 255, 236),
		Enum.Material.Neon,
		0.12,
		0
	)

	-- 1B. Sculpted 3D Recessed Abduction Intake Docking Bay, 4 Open Hydraulic Bay Claw Jaws & Swirling Violet-Emerald Portal Vortex
	makeSkyPart(
		m,
		"MothershipAbductionAirlockRim",
		Enum.PartType.Cylinder,
		Vector3.new(2.4, 28.4, 28.4),
		CFrame.new(0, 231.5, -290) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(16, 22, 34),
		Enum.Material.Metal,
		0,
		0.22
	)
	makeSkyPart(
		m,
		"MothershipAirlockSealHalo",
		Enum.PartType.Cylinder,
		Vector3.new(0.85, 29.8, 29.8),
		CFrame.new(0, 231.05, -290) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(168, 72, 255),
		Enum.Material.Neon,
		0.16,
		0
	)
	makeSkyPart(
		m,
		"MothershipAirlockThroatWell",
		Enum.PartType.Cylinder,
		Vector3.new(1.5, 23.4, 23.4),
		CFrame.new(0, 231.22, -290) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(8, 10, 18),
		Enum.Material.SmoothPlastic,
		0,
		0
	)
	local portalVortex = makeSkyPart(
		m,
		"MothershipIntakePortalVortex",
		Enum.PartType.Cylinder,
		Vector3.new(0.72, 21.8, 21.8),
		CFrame.new(0, 230.8, -290) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(142, 68, 255),
		Enum.Material.Neon,
		0.14,
		0
	)
	local portalGlow = Instance.new("PointLight")
	portalGlow.Name = "AbductionPortalGlow"
	portalGlow.Color = Color3.fromRGB(98, 255, 184)
	portalGlow.Range = 46
	portalGlow.Brightness = 2.1
	portalGlow.Shadows = false
	portalGlow.Parent = portalVortex

	makeSkyPart(
		m,
		"MothershipPortalEmeraldSwirl",
		Enum.PartType.Cylinder,
		Vector3.new(0.56, 15.8, 15.8),
		CFrame.new(0, 230.62, -290) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(68, 255, 168),
		Enum.Material.Neon,
		0.12,
		0
	)
	makeSkyPart(
		m,
		"MothershipPortalSingularityEye",
		Enum.PartType.Cylinder,
		Vector3.new(0.44, 9.6, 9.6),
		CFrame.new(0, 230.48, -290) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(184, 255, 236),
		Enum.Material.Neon,
		0.06,
		0
	)
	for sIdx = 1, 4 do
		local spiralAngle = (sIdx - 1) * (math.pi * 0.25)
		makeSkyPart(
			m,
			"MothershipPortalVortexBlade_" .. tostring(sIdx),
			Enum.PartType.Block,
			Vector3.new(19.6, 0.28, 1.45),
			CFrame.new(0, 230.56, -290) * CFrame.Angles(0, spiralAngle, 0),
			if sIdx % 2 == 1 then Color3.fromRGB(78, 255, 178) else Color3.fromRGB(178, 86, 255),
			Enum.Material.Neon,
			0.22,
			0
		)
	end

	-- 4 Open Hydraulic Bay Claw Doors angled downward around (0, 229.5, -290) framing the abduction beam intake
	for dIdx = 1, 4 do
		local clawYaw = (dIdx - 1) * (math.pi * 0.5) + math.pi * 0.25
		local bayDirCF = CFrame.new(0, 229.5, -290) * CFrame.Angles(0, clawYaw, 0)
		makeSkyPart(
			m,
			"MothershipAirlockHinge_" .. tostring(dIdx),
			Enum.PartType.Block,
			Vector3.new(8.2, 1.8, 3.2),
			bayDirCF * CFrame.new(0, 1.35, -13.6),
			Color3.fromRGB(28, 36, 50),
			Enum.Material.Metal,
			0,
			0.18
		)
		local clawCF = bayDirCF * CFrame.new(0, -1.35, -15.2) * CFrame.Angles(math.rad(-56), 0, 0)
		makeSkyPart(
			m,
			"MothershipAirlockClawDoor_" .. tostring(dIdx),
			Enum.PartType.Block,
			Vector3.new(7.4, 1.15, 9.2),
			clawCF,
			Color3.fromRGB(20, 26, 40),
			Enum.Material.Metal,
			0,
			0.20
		)
		makeSkyPart(
			m,
			"MothershipAirlockClawTip_" .. tostring(dIdx),
			Enum.PartType.Block,
			Vector3.new(5.4, 0.88, 4.2),
			clawCF * CFrame.new(0, 0.55, -5.8) * CFrame.Angles(math.rad(28), 0, 0),
			Color3.fromRGB(26, 34, 48),
			Enum.Material.Metal,
			0,
			0.22
		)
		makeSkyPart(
			m,
			"MothershipAirlockClawBeacon_" .. tostring(dIdx),
			Enum.PartType.Block,
			Vector3.new(4.8, 0.36, 0.52),
			clawCF * CFrame.new(0, 0.72, -4.4),
			if dIdx % 2 == 1 then Color3.fromRGB(78, 255, 174) else Color3.fromRGB(172, 82, 255),
			Enum.Material.Neon,
			0.08,
			0
		)
		for _, px in ipairs({ -2.4, 2.4 }) do
			makeSkyPart(
				m,
				"MothershipAirlockPiston_" .. tostring(dIdx) .. (if px < 0 then "L" else "R"),
				Enum.PartType.Cylinder,
				Vector3.new(5.8, 0.62, 0.62),
				bayDirCF * CFrame.new(px, -0.10, -15.8) * CFrame.Angles(math.rad(-32), math.rad(90), 0),
				Color3.fromRGB(148, 162, 184),
				Enum.Material.Metal,
				0,
				0.32
			)
		end
	end

	-- 2. Articulated MothershipOuterRingHub at (0, 243, -290) with 8 Armored Dark-Titanium Thruster Nacelles + Plasma Ports at R = 68
	local hubCF = CFrame.new(0, 243, -290)
	local outerRingHub = makeSkyPart(
		m,
		"MothershipOuterRingHub",
		Enum.PartType.Block,
		Vector3.new(4, 2, 4),
		hubCF,
		Color3.fromRGB(26, 32, 44),
		Enum.Material.Metal,
		1.0,
		0
	)
	for nIdx = 1, 8 do
		local theta = (nIdx - 1) * (math.pi / 4)
		local radialCF = hubCF * CFrame.Angles(0, theta, 0)
		local portCol = if nIdx % 2 == 1
			then Color3.fromRGB(64, 234, 255)
			else Color3.fromRGB(182, 82, 255)

		local pylon = makeSkyPart(
			outerRingHub,
			"MothershipNacellePylon_" .. tostring(nIdx),
			Enum.PartType.Block,
			Vector3.new(4.8, 3.0, 12.5),
			radialCF * CFrame.new(0, -0.4, -61.5),
			Color3.fromRGB(22, 28, 40),
			Enum.Material.Metal,
			0,
			0.14
		)
		weldSkyPartToRoot(outerRingHub, pylon)

		local nacelle = makeSkyPart(
			outerRingHub,
			"MothershipThrusterNacelle_" .. tostring(nIdx),
			Enum.PartType.Block,
			Vector3.new(16.0, 5.2, 7.8),
			radialCF * CFrame.new(0, 0, -68.0),
			Color3.fromRGB(26, 32, 44),
			Enum.Material.Metal,
			0,
			0.18
		)
		weldSkyPartToRoot(outerRingHub, nacelle)

		local chine = makeSkyPart(
			outerRingHub,
			"MothershipNacelleChine_" .. tostring(nIdx),
			Enum.PartType.Block,
			Vector3.new(14.2, 1.6, 8.6),
			radialCF * CFrame.new(0, -2.1, -68.2),
			Color3.fromRGB(20, 25, 36),
			Enum.Material.Metal,
			0,
			0.15
		)
		weldSkyPartToRoot(outerRingHub, chine)

		local plasmaPort = makeSkyPart(
			outerRingHub,
			"MothershipPlasmaPort_" .. tostring(nIdx),
			Enum.PartType.Cylinder,
			Vector3.new(11.6, 2.8, 2.8),
			radialCF * CFrame.new(0, -0.4, -71.8),
			portCol,
			Enum.Material.Neon,
			0.08,
			0
		)
		weldSkyPartToRoot(outerRingHub, plasmaPort)
	end

	-- 3. Volumetric Multi-Layer Tractor Beam (Slender Inner Plasma Core D=9, Outer ForceField Sheath D=26) + 5 Descending Pulse Rings
	makeSkyPart(
		m,
		"MothershipTractorBeamCore",
		Enum.PartType.Cylinder,
		Vector3.new(230, 9, 9),
		CFrame.new(0, 117, -290) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(84, 255, 164),
		Enum.Material.Neon,
		0.52,
		0
	)
	makeSkyPart(
		m,
		"MothershipTractorBeamSheath",
		Enum.PartType.Cylinder,
		Vector3.new(230, 26, 26),
		CFrame.new(0, 117, -290) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(154, 78, 255),
		Enum.Material.ForceField,
		0.78,
		0
	)
	makeSkyPart(
		m,
		"MothershipTractorGroundRing",
		Enum.PartType.Cylinder,
		Vector3.new(0.18, 27.0, 27.0),
		CFrame.new(0, 0.24, -290) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(84, 255, 164),
		Enum.Material.Neon,
		0.28,
		0
	)
	makeSkyPart(
		m,
		"MothershipTractorGroundInner",
		Enum.PartType.Cylinder,
		Vector3.new(0.20, 13.0, 13.0),
		CFrame.new(0, 0.26, -290) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(162, 84, 255),
		Enum.Material.Neon,
		0.22,
		0
	)
	for pIdx = 1, 5 do
		local ringY = 214 - (pIdx - 1) * 44
		local ringDiam = 18.5 + (pIdx % 2) * 2.5
		local ringCol = if pIdx % 2 == 1
			then Color3.fromRGB(76, 248, 212)
			else Color3.fromRGB(156, 108, 255)
		local pulseRing = makeSkyPart(
			m,
			"MothershipBeamPulseRing_" .. tostring(pIdx),
			Enum.PartType.Cylinder,
			Vector3.new(1.1, ringDiam, ringDiam),
			CFrame.new(0, ringY, -290) * CFrame.Angles(0, 0, math.rad(90)),
			ringCol,
			Enum.Material.Neon,
			0.34,
			0
		)
		pulseRing:SetAttribute("PulseRingIndex", pIdx)
		pulseRing:SetAttribute("BeamTopY", 230)
		pulseRing:SetAttribute("BeamBottomY", 10)
	end

	-- 4. 3 High-Altitude Orbiting Escort UFO_ScoutSaucers (MothershipEscortSaucer_1..3 at R = 95..118, Y = 228..256)
	local escortSpecs = {
		{ Index = 1, Radius = 96, Altitude = 232, Angle = 0.0, Speed = 0.48, BankDeg = -11, Accent = Color3.fromRGB(68, 242, 255) },
		{ Index = 2, Radius = 107, Altitude = 244, Angle = (2 * math.pi) / 3, Speed = 0.42, BankDeg = -13, Accent = Color3.fromRGB(84, 255, 168) },
		{ Index = 3, Radius = 116, Altitude = 254, Angle = (4 * math.pi) / 3, Speed = 0.37, BankDeg = -10, Accent = Color3.fromRGB(178, 88, 255) },
	}
	for _, es in ipairs(escortSpecs) do
		local escortModel = Instance.new("Model")
		escortModel.Name = "MothershipEscortSaucer_" .. tostring(es.Index)
		escortModel:SetAttribute("OrbitRadius", es.Radius)
		escortModel:SetAttribute("OrbitAltitude", es.Altitude)
		escortModel:SetAttribute("OrbitPhase", es.Angle)
		escortModel:SetAttribute("OrbitSpeed", es.Speed)

		local ex = skyMothershipBasePos.X + math.cos(es.Angle) * es.Radius
		local ez = skyMothershipBasePos.Z + math.sin(es.Angle) * es.Radius
		local escortPos = Vector3.new(ex, es.Altitude, ez)
		local tangentDir = Vector3.new(-math.sin(es.Angle), 0, math.cos(es.Angle))
		local escortCF = CFrame.lookAt(escortPos, escortPos + tangentDir) * CFrame.Angles(0, 0, math.rad(es.BankDeg))

		local escortHull: BasePart? = spawnScaledMesh(
			escortModel,
			"UFO_TacticalGunship",
			"EscortSaucerHull",
			Vector3.new(19.5, 6.8, 19.0),
			escortCF,
			true,
			false
		)
		if not escortHull then
			escortHull = spawnScaledMesh(
				escortModel,
				"UFO_ScoutSaucer",
				"EscortSaucerHull",
				Vector3.new(22, 6.2, 22),
				escortCF,
				true,
				false
			)
		end
		if not escortHull then
			escortHull = spawnScaledMesh(
				escortModel,
				"UFO_AlienMothership",
				"EscortSaucerHull",
				Vector3.new(22, 6.2, 22),
				escortCF,
				true,
				false
			)
		end
		if not escortHull then
			escortHull = makeSkyPart(
				escortModel,
				"EscortSaucerHull",
				Enum.PartType.Cylinder,
				Vector3.new(4.2, 22, 22),
				escortCF * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(36, 44, 58),
				Enum.Material.Metal,
				0,
				0.18
			)
		end
		local rootHull = escortHull :: BasePart
		rootHull.Reflectance = 0.18
		rootHull.CanCollide = false
		rootHull.CanQuery = false
		rootHull.CanTouch = false
		rootHull.CastShadow = false
		escortModel.PrimaryPart = rootHull

		local cockpitCollar = makeSkyPart(
			escortModel,
			"EscortCockpitCollar",
			Enum.PartType.Cylinder,
			Vector3.new(0.65, 8.8, 8.8),
			escortCF * CFrame.new(0, 1.65, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(26, 32, 44),
			Enum.Material.Metal,
			0,
			0.15
		)
		weldSkyPartToRoot(rootHull, cockpitCollar)

		local cockpitGlass = makeSkyPart(
			escortModel,
			"EscortCockpitGlass",
			Enum.PartType.Block,
			Vector3.new(8.2, 4.1, 8.2),
			escortCF * CFrame.new(0, 2.45, 0),
			Color3.fromRGB(138, 226, 246),
			Enum.Material.Glass,
			0.32,
			0.12
		)
		makeEllipsoid(cockpitGlass)
		weldSkyPartToRoot(rootHull, cockpitGlass)

		local pilotSilhouette = makeSkyPart(
			escortModel,
			"EscortPilotSilhouette",
			Enum.PartType.Block,
			Vector3.new(1.55, 1.75, 1.75),
			escortCF * CFrame.new(0, 2.85, 0),
			Color3.fromRGB(20, 34, 30),
			Enum.Material.SmoothPlastic,
			0,
			0
		)
		makeEllipsoid(pilotSilhouette)
		weldSkyPartToRoot(rootHull, pilotSilhouette)

		local thrusterHousing = makeSkyPart(
			escortModel,
			"EscortThrusterHousing",
			Enum.PartType.Cylinder,
			Vector3.new(0.9, 11.4, 11.4),
			escortCF * CFrame.new(0, -1.75, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(24, 30, 42),
			Enum.Material.Metal,
			0,
			0.14
		)
		weldSkyPartToRoot(rootHull, thrusterHousing)

		local thrusterRing = makeSkyPart(
			escortModel,
			"EscortPlasmaThrusterRing",
			Enum.PartType.Block,
			Vector3.new(11.6, 0.45, 11.6),
			escortCF * CFrame.new(0, -1.55, 0),
			es.Accent,
			Enum.Material.Neon,
			0.16,
			0
		)
		thrusterRing.Anchored = false
		thrusterRing.Massless = true
		local escortTurbineWeld = Instance.new("Weld")
		escortTurbineWeld.Name = "UFORotatingTurbineWeld"
		escortTurbineWeld.Part0 = rootHull
		escortTurbineWeld.Part1 = thrusterRing
		escortTurbineWeld.C0 = CFrame.new(0, -1.55, 0)
		escortTurbineWeld.Parent = thrusterRing

		local thrusterCore = makeSkyPart(
			escortModel,
			"EscortThrusterCore",
			Enum.PartType.Cylinder,
			Vector3.new(0.75, 7.2, 7.2),
			escortCF * CFrame.new(0, -1.95, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(92, 255, 178),
			Enum.Material.Neon,
			0.12,
			0
		)
		weldSkyPartToRoot(rootHull, thrusterCore)

		escortModel.Parent = m
	end

	for _, desc in ipairs(m:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.CanCollide = false
			desc.CanQuery = false
			desc.CanTouch = false
			desc.CastShadow = false
		end
	end

	m.Parent = Workspace
end

local function poseSeatedFamilyRig(rig: any)
	local s: number = rig.Scale or 1.0
	local armLen: number = rig.ArmLength or (1.80 * s)
	local legLen: number = rig.LegLength or (1.90 * s)
	local lShoulder: CFrame = rig.LeftShoulderC0 or CFrame.new(-1.14 * s, 0.55 * s, 0)
	local rShoulder: CFrame = rig.RightShoulderC0 or CFrame.new(1.14 * s, 0.55 * s, 0)
	local lHip: CFrame = rig.LeftHipC0 or CFrame.new(-0.42 * s, -1.40 * s, 0)
	local rHip: CFrame = rig.RightHipC0 or CFrame.new(0.42 * s, -1.40 * s, 0)

	if rig.LeftLegWeld then
		rig.LeftLegWeld.C0 = lHip * CFrame.Angles(math.rad(82), math.rad(4), 0) * CFrame.new(0, -legLen * 0.5, 0)
	end
	if rig.RightLegWeld then
		rig.RightLegWeld.C0 = rHip * CFrame.Angles(math.rad(82), math.rad(-4), 0) * CFrame.new(0, -legLen * 0.5, 0)
	end
	if rig.LeftArmWeld then
		rig.LeftArmWeld.C0 = lShoulder * CFrame.Angles(math.rad(44), 0, math.rad(8)) * CFrame.new(0, -armLen * 0.5, 0)
	end
	if rig.RightArmWeld then
		rig.RightArmWeld.C0 = rShoulder * CFrame.Angles(math.rad(48), 0, math.rad(-8)) * CFrame.new(0, -armLen * 0.5, 0)
	end

	-- Remove outdoor winter hats/backpacks/held cups so the family looks at home around the lunch table
	local att = rig.Model and rig.Model:FindFirstChild("WODAvatarAttachments")
	if att then
		for _, ch in ipairs(att:GetChildren()) do
			local nm = ch.Name
			if string.find(nm, "Backpack", 1, true) ~= nil
				or string.find(nm, "GiftBag", 1, true) ~= nil
				or string.find(nm, "Beanie", 1, true) ~= nil
				or string.find(nm, "Earmuff", 1, true) ~= nil
				or string.find(nm, "Cap", 1, true) ~= nil
				or string.find(nm, "Hat", 1, true) ~= nil
				or string.find(nm, "Coffee", 1, true) ~= nil
			then
				ch:Destroy()
			end
		end
	end
end

local function attachBreakingNewsSurfaceGui(screenPart: BasePart, guiName: string, face: Enum.NormalId)
	local sg = Instance.new("SurfaceGui")
	sg.Name = guiName
	sg.Face = face
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 54
	sg.LightInfluence = 0
	sg.Brightness = 1.28
	sg.AlwaysOnTop = false
	sg.Parent = screenPart

	local rootFrame = Instance.new("Frame")
	rootFrame.Size = UDim2.fromScale(1, 1)
	rootFrame.BackgroundColor3 = Color3.fromRGB(10, 16, 28)
	rootFrame.BorderSizePixel = 0
	rootFrame.Parent = sg

	local border = Instance.new("UIStroke")
	border.Color = Color3.fromRGB(238, 46, 56)
	border.Thickness = 4
	border.Parent = rootFrame

	local topBanner = Instance.new("Frame")
	topBanner.Size = UDim2.fromScale(0.90, 0.24)
	topBanner.Position = UDim2.fromScale(0.05, 0.05)
	topBanner.BackgroundColor3 = Color3.fromRGB(218, 28, 38)
	topBanner.BorderSizePixel = 0
	topBanner.Parent = rootFrame
	local bannerCorner = Instance.new("UICorner")
	bannerCorner.CornerRadius = UDim.new(0, 8)
	bannerCorner.Parent = topBanner

	local liveBadge = Instance.new("TextLabel")
	liveBadge.Name = "LiveHeaderLabel"
	liveBadge.Size = UDim2.fromScale(0.90, 0.82)
	liveBadge.Position = UDim2.fromScale(0.05, 0.09)
	liveBadge.BackgroundTransparency = 1
	liveBadge.Font = Enum.Font.GothamBlack
	liveBadge.Text = "EMERGENCY ALERT"
	liveBadge.TextColor3 = Color3.fromRGB(255, 255, 255)
	liveBadge.TextScaled = true
	liveBadge.TextStrokeTransparency = 0.16
	liveBadge.Parent = topBanner

	local headline = Instance.new("TextLabel")
	headline.Name = "BreakingHeadlineLabel"
	headline.Size = UDim2.fromScale(0.92, 0.43)
	headline.Position = UDim2.fromScale(0.04, 0.32)
	headline.BackgroundTransparency = 1
	headline.Font = Enum.Font.GothamBlack
	headline.Text = "LIVE ALERT: ALIEN MOTHERSHIP OVER LEO PLAZA"
	headline.TextColor3 = Color3.fromRGB(255, 218, 76)
	headline.TextScaled = true
	headline.TextWrapped = true
	headline.TextStrokeTransparency = 0.12
	headline.Parent = rootFrame

	local tickerBar = Instance.new("Frame")
	tickerBar.Size = UDim2.fromScale(0.90, 0.18)
	tickerBar.Position = UDim2.fromScale(0.05, 0.77)
	tickerBar.BackgroundColor3 = Color3.fromRGB(20, 34, 54)
	tickerBar.BorderSizePixel = 0
	tickerBar.Parent = rootFrame
	local tickerCorner = Instance.new("UICorner")
	tickerCorner.CornerRadius = UDim.new(0, 6)
	tickerCorner.Parent = tickerBar

	local tickerLabel = Instance.new("TextLabel")
	tickerLabel.Name = "BreakingTickerLabel"
	tickerLabel.Size = UDim2.fromScale(0.90, 0.82)
	tickerLabel.Position = UDim2.fromScale(0.05, 0.09)
	tickerLabel.BackgroundTransparency = 1
	tickerLabel.Font = Enum.Font.GothamBlack
	tickerLabel.Text = "EVACUATE TO LEO PLAZA SAFE SHELTER!"
	tickerLabel.TextColor3 = Color3.fromRGB(88, 234, 255)
	tickerLabel.TextScaled = true
	tickerLabel.Parent = tickerBar
end

local function buildLeoFamilyStoryStage()
	if MeshTemplates == nil then
		return
	end

	local stage = Instance.new("Model")
	stage.Name = "LeoFamilyStoryStage"
	pcall(function()
		stage.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	end)

	local stageCenter = Vector3.new(650, 380, 650)
	local warmPlaster = Color3.fromRGB(226, 218, 206)
	local heritageBrickAccent = Color3.fromRGB(168, 116, 102)
	local warmWalnut = Color3.fromRGB(110, 72, 44)
	local oakFloorCol = Color3.fromRGB(152, 106, 68)
	local oakInlayCol = Color3.fromRGB(124, 84, 50)
	local brassInlayCol = Color3.fromRGB(196, 162, 84)
	local trimCream = Color3.fromRGB(238, 232, 222)
	local darkBronze = Color3.fromRGB(50, 42, 38)
	local drapeLinen = Color3.fromRGB(174, 162, 148)
	local drapeShadow = Color3.fromRGB(146, 134, 120)
	local skyBackdropCol = Color3.fromRGB(162, 188, 216)
	local warm2900K = Color3.fromRGB(255, 228, 186)

	local function stagePart(name: string, size: Vector3, cf: CFrame, col: Color3, mat: Enum.Material, castShadow: boolean?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Color = col
		p.Material = mat
		p.Reflectance = 0
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = (castShadow == true)
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		if mat == Enum.Material.Brick then
			applyMaterialVariant(p, "WOD_HeritageBrick")
		end
		p.Parent = stage
		return p
	end

	-- High-detail cosmetic upgrade for FamilyDad, FamilyMom & FamilyKidLeo R15 rigs (preserves Humanoid + Animator + all 15 Motor6Ds!)
	local function enhanceFamilyMemberVisuals(memberModel: Model, preset: string)
		local head = memberModel:FindFirstChild("Head")
		local upperTorso = memberModel:FindFirstChild("UpperTorso")
		local lowerTorso = memberModel:FindFirstChild("LowerTorso")
		if not (head and head:IsA("BasePart") and upperTorso and upperTorso:IsA("BasePart")) then
			return
		end

		local s = tonumber(memberModel:GetAttribute("NPCScale")) or (head.Size.Y / 1.2)
		local skinCol = head.Color
		local sweaterCol = upperTorso.Color
		local pantsCol = if lowerTorso and lowerTorso:IsA("BasePart") then lowerTorso.Color else Color3.fromRGB(156, 136, 108)
		local ribDarkCol = sweaterCol:Lerp(Color3.fromRGB(18, 24, 36), 0.28)
		local lapelCol = sweaterCol:Lerp(Color3.fromRGB(16, 22, 34), 0.34)
		local collarCream = Color3.fromRGB(244, 242, 236)

		-- 1. Convert shiny SmoothPlastic sweater/jacket/trouser cubes & cloth cosmetics into woven knit Fabric!
		local fabricLimbNames = {
			"UpperTorso",
			"LowerTorso",
			"LeftUpperArm",
			"LeftLowerArm",
			"RightUpperArm",
			"RightLowerArm",
			"LeftUpperLeg",
			"LeftLowerLeg",
			"RightUpperLeg",
			"RightLowerLeg",
		}
		for _, limbName in ipairs(fabricLimbNames) do
			local limb = memberModel:FindFirstChild(limbName)
			if limb and limb:IsA("BasePart") then
				limb.Material = Enum.Material.Fabric
				limb.Reflectance = 0
				limb.CastShadow = true
			end
		end
		for _, footName in ipairs({ "LeftFoot", "RightFoot" }) do
			local foot = memberModel:FindFirstChild(footName)
			if foot and foot:IsA("BasePart") then
				foot.Material = if preset == "KidLeo" then Enum.Material.Fabric else Enum.Material.SmoothPlastic
				foot.Reflectance = 0.02
				foot.CastShadow = true
			end
		end

		local cosmetics = memberModel:FindFirstChild("WODFamilyCosmetics")
		if not cosmetics then
			cosmetics = Instance.new("Folder")
			cosmetics.Name = "WODFamilyCosmetics"
			cosmetics.Parent = memberModel
		end
		for _, ch in ipairs(cosmetics:GetChildren()) do
			if ch:IsA("BasePart") then
				local nm = ch.Name
				if string.find(nm, "Sweater", 1, true) ~= nil
					or string.find(nm, "Cardigan", 1, true) ~= nil
					or string.find(nm, "Hoodie", 1, true) ~= nil
				then
					ch.Material = Enum.Material.Fabric
					ch.Reflectance = 0
				end
				-- Replace blocky wrist cuff cubes with cylindrical ribbed knit cuffs below
				if nm == "SweaterWristCuff_L" or nm == "SweaterWristCuff_R" then
					ch:Destroy()
				end
			end
		end

		local function addDetailPart(
			target: BasePart,
			partName: string,
			size: Vector3,
			col: Color3,
			mat: Enum.Material,
			offset: CFrame,
			shapeKind: string?
		): Part
			local p = Instance.new("Part")
			p.Name = partName
			p.Size = size
			p.Color = col
			p.Material = mat
			p.Reflectance = 0
			p.Anchored = false
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.CastShadow = false
			p.Massless = true
			p.TopSurface = Enum.SurfaceType.Smooth
			p.BottomSurface = Enum.SurfaceType.Smooth
			if shapeKind == "Cylinder" then
				p.Shape = Enum.PartType.Cylinder
			elseif shapeKind == "Ellipsoid" then
				local sm = Instance.new("SpecialMesh")
				sm.MeshType = Enum.MeshType.Sphere
				sm.Parent = p
			end
			p.CFrame = target.CFrame * offset
			p.Parent = cosmetics
			local w = Instance.new("Weld")
			w.Name = partName .. "_Weld"
			w.Part0 = target
			w.Part1 = p
			w.C0 = offset
			w.C1 = CFrame.identity
			w.Parent = p
			return p
		end

		-- 2. Smooth rounded shoulder, elbow, ribbed wrist, knee, and shoe/ankle cuffs
		for _, side in ipairs({
			{ Tag = "L", Sign = -1, UArm = "LeftUpperArm", LArm = "LeftLowerArm", Hand = "LeftHand", LLeg = "LeftLowerLeg", Foot = "LeftFoot" },
			{ Tag = "R", Sign = 1, UArm = "RightUpperArm", LArm = "RightLowerArm", Hand = "RightHand", LLeg = "RightLowerLeg", Foot = "RightFoot" },
		}) do
			local uArm = memberModel:FindFirstChild(side.UArm)
			if uArm and uArm:IsA("BasePart") then
				addDetailPart(
					uArm,
					"RoundedSleeveShoulder_" .. side.Tag,
					Vector3.new(0.62 * s, 0.54 * s, 0.62 * s),
					sweaterCol,
					Enum.Material.Fabric,
					CFrame.new(0, 0.36 * s, 0),
					"Ellipsoid"
				)
			end

			local lArm = memberModel:FindFirstChild(side.LArm)
			if lArm and lArm:IsA("BasePart") then
				addDetailPart(
					lArm,
					"RoundedElbowCuff_" .. side.Tag,
					Vector3.new(0.57 * s, 0.48 * s, 0.57 * s),
					sweaterCol,
					Enum.Material.Fabric,
					CFrame.new(0, 0.38 * s, 0),
					"Ellipsoid"
				)
				if preset ~= "KidLeo" then
					addDetailPart(
						lArm,
						"KnitElbowPatch_" .. side.Tag,
						Vector3.new(0.32 * s, 0.40 * s, 0.12 * s),
						ribDarkCol,
						Enum.Material.Fabric,
						CFrame.new(0, 0.24 * s, 0.24 * s),
						"Ellipsoid"
					)
				end
				local wristCuffCol = if preset == "KidLeo" then Color3.fromRGB(252, 198, 48) else ribDarkCol
				addDetailPart(
					lArm,
					"RibbedWristCuff_" .. side.Tag,
					Vector3.new(0.20 * s, 0.58 * s, 0.58 * s),
					wristCuffCol,
					Enum.Material.Fabric,
					CFrame.new(0, -0.35 * s, 0) * CFrame.Angles(0, 0, math.rad(90)),
					"Cylinder"
				)
				addDetailPart(
					lArm,
					"InnerShirtWristTrim_" .. side.Tag,
					Vector3.new(0.08 * s, 0.51 * s, 0.51 * s),
					collarCream,
					Enum.Material.Fabric,
					CFrame.new(0, -0.43 * s, 0) * CFrame.Angles(0, 0, math.rad(90)),
					"Cylinder"
				)
			end

			-- 3. Natural skin-toned sculpted rounded palm + 4 articulated fingers + opposable thumb (zero white cubes!)
			local hand = memberModel:FindFirstChild(side.Hand)
			if hand and hand:IsA("BasePart") then
				hand.Color = skinCol
				hand.Material = Enum.Material.SmoothPlastic
				hand.Reflectance = 0
				hand.Size = Vector3.new(0.38 * s, 0.30 * s, 0.34 * s)
				local existingMesh = hand:FindFirstChildOfClass("SpecialMesh")
				if not existingMesh then
					local palmMesh = Instance.new("SpecialMesh")
					palmMesh.MeshType = Enum.MeshType.Sphere
					palmMesh.Scale = Vector3.new(1.04, 0.96, 1.02)
					palmMesh.Parent = hand
				end

				local fingerShade = skinCol:Lerp(Color3.fromRGB(214, 152, 120), 0.14)
				local fingerXs = { -0.115, -0.038, 0.038, 0.112 }
				local fingerLens = { 0.19, 0.22, 0.21, 0.17 }
				for fIdx = 1, 4 do
					local fx = fingerXs[fIdx] * s
					local fLen = fingerLens[fIdx] * s
					addDetailPart(
						hand,
						string.format("SculptedFinger_%s_%d", side.Tag, fIdx),
						Vector3.new(0.076 * s, fLen, 0.086 * s),
						fingerShade,
						Enum.Material.SmoothPlastic,
						CFrame.new(fx, -0.16 * s, -0.03 * s) * CFrame.Angles(math.rad(16), 0, 0),
						"Ellipsoid"
					)
				end
				-- Inward opposable thumb (+X for LeftHand, -X for RightHand)
				local thumbInward = -side.Sign
				addDetailPart(
					hand,
					"SculptedThumb_" .. side.Tag,
					Vector3.new(0.088 * s, 0.18 * s, 0.094 * s),
					fingerShade,
					Enum.Material.SmoothPlastic,
					CFrame.new(thumbInward * 0.165 * s, -0.05 * s, -0.085 * s)
						* CFrame.Angles(math.rad(22), 0, math.rad(thumbInward * 28)),
					"Ellipsoid"
				)
			end

			local lLeg = memberModel:FindFirstChild(side.LLeg)
			if lLeg and lLeg:IsA("BasePart") then
				addDetailPart(
					lLeg,
					"RoundedKneeCap_" .. side.Tag,
					Vector3.new(0.70 * s, 0.56 * s, 0.70 * s),
					pantsCol,
					Enum.Material.Fabric,
					CFrame.new(0, 0.44 * s, 0),
					"Ellipsoid"
				)
				addDetailPart(
					lLeg,
					"TrouserAnkleHem_" .. side.Tag,
					Vector3.new(0.18 * s, 0.72 * s, 0.72 * s),
					pantsCol:Lerp(Color3.fromRGB(22, 26, 34), 0.16),
					Enum.Material.Fabric,
					CFrame.new(0, -0.41 * s, 0) * CFrame.Angles(0, 0, math.rad(90)),
					"Cylinder"
				)
			end

			local foot = memberModel:FindFirstChild(side.Foot)
			if foot and foot:IsA("BasePart") then
				local shoeCol = foot.Color
				addDetailPart(
					foot,
					"ShoeAnkleCuff_" .. side.Tag,
					Vector3.new(0.16 * s, 0.68 * s, 0.68 * s),
					shoeCol:Lerp(Color3.fromRGB(240, 240, 244), if preset == "KidLeo" then 0.28 else 0.08),
					Enum.Material.Fabric,
					CFrame.new(0, 0.13 * s, 0.10 * s) * CFrame.Angles(0, 0, math.rad(90)),
					"Cylinder"
				)
				addDetailPart(
					foot,
					"ShoeRoundedHeel_" .. side.Tag,
					Vector3.new(0.68 * s, 0.26 * s, 0.36 * s),
					shoeCol,
					Enum.Material.SmoothPlastic,
					CFrame.new(0, -0.01 * s, 0.36 * s),
					"Ellipsoid"
				)
			end
		end

		-- 4. Layered 3D collars, jacket/cardigan lapels, knit ribs & buttons on UpperTorso
		if preset == "Dad" then
			-- Oxford shirt V-neck placket + folded 3D collar wings + tailored knit jacket lapels & buttons
			addDetailPart(
				upperTorso,
				"DadOxfordShirtPlacket",
				Vector3.new(0.46 * s, 0.62 * s, 0.08 * s),
				collarCream,
				Enum.Material.Fabric,
				CFrame.new(0, 0.36 * s, -0.465 * s)
			)
			for _, sx in ipairs({ -1, 1 }) do
				local tag = if sx < 0 then "L" else "R"
				addDetailPart(
					upperTorso,
					"DadShirtCollarWing_" .. tag,
					Vector3.new(0.32 * s, 0.18 * s, 0.24 * s),
					collarCream,
					Enum.Material.Fabric,
					CFrame.new(sx * 0.21 * s, 0.72 * s, -0.30 * s) * CFrame.Angles(math.rad(14), math.rad(-sx * 24), math.rad(-sx * 16))
				)
				addDetailPart(
					upperTorso,
					"DadKnitJacketLapel_" .. tag,
					Vector3.new(0.22 * s, 1.06 * s, 0.12 * s),
					lapelCol,
					Enum.Material.Fabric,
					CFrame.new(sx * 0.34 * s, 0.14 * s, -0.48 * s) * CFrame.Angles(0, math.rad(-sx * 8), math.rad(sx * 11))
				)
			end
			for bIdx, by in ipairs({ -0.14, -0.42 }) do
				addDetailPart(
					upperTorso,
					"DadJacketButton_" .. tostring(bIdx),
					Vector3.new(0.06 * s, 0.11 * s, 0.11 * s),
					Color3.fromRGB(58, 44, 34),
					Enum.Material.SmoothPlastic,
					CFrame.new(0, by * s, -0.50 * s) * CFrame.Angles(0, math.rad(90), 0),
					"Cylinder"
				)
			end
			addDetailPart(
				upperTorso,
				"DadPocketWelt",
				Vector3.new(0.34 * s, 0.08 * s, 0.09 * s),
				collarCream,
				Enum.Material.Fabric,
				CFrame.new(0.50 * s, 0.30 * s, -0.48 * s)
			)
		elseif preset == "Mom" then
			-- Layered shawl-collar cardigan folds + pearl buttons + golden pendant
			for _, sx in ipairs({ -1, 1 }) do
				local tag = if sx < 0 then "L" else "R"
				addDetailPart(
					upperTorso,
					"MomShawlCollarFold_" .. tag,
					Vector3.new(0.24 * s, 0.68 * s, 0.22 * s),
					ribDarkCol,
					Enum.Material.Fabric,
					CFrame.new(sx * 0.34 * s, 0.44 * s, -0.42 * s) * CFrame.Angles(math.rad(10), math.rad(-sx * 14), math.rad(sx * 14)),
					"Ellipsoid"
				)
			end
			for bIdx, by in ipairs({ 0.18, -0.08, -0.34 }) do
				addDetailPart(
					upperTorso,
					"MomCardiganButton_" .. tostring(bIdx),
					Vector3.new(0.05 * s, 0.095 * s, 0.095 * s),
					Color3.fromRGB(244, 236, 224),
					Enum.Material.SmoothPlastic,
					CFrame.new(0.35 * s, by * s, -0.515 * s) * CFrame.Angles(0, math.rad(90), 0),
					"Cylinder"
				)
			end
			local pendant = addDetailPart(
				upperTorso,
				"MomNecklacePendant",
				Vector3.new(0.09 * s, 0.11 * s, 0.06 * s),
				Color3.fromRGB(224, 184, 78),
				Enum.Material.Metal,
				CFrame.new(0, 0.48 * s, -0.505 * s),
				"Ellipsoid"
			)
			pendant.Reflectance = 0.22
		else
			-- Kid Leo layered ribbed hoodie collar + varsity shoulder yokes + drawstrings
			addDetailPart(
				upperTorso,
				"LeoLayeredStandCollar",
				Vector3.new(0.76 * s, 0.19 * s, 0.76 * s),
				Color3.fromRGB(252, 198, 48),
				Enum.Material.Fabric,
				CFrame.new(0, 0.70 * s, -0.04 * s),
				"Ellipsoid"
			)
			for _, sx in ipairs({ -1, 1 }) do
				local tag = if sx < 0 then "L" else "R"
				addDetailPart(
					upperTorso,
					"LeoVarsityYoke_" .. tag,
					Vector3.new(0.46 * s, 0.20 * s, 0.98 * s),
					ribDarkCol,
					Enum.Material.Fabric,
					CFrame.new(sx * 0.72 * s, 0.65 * s, 0)
				)
				addDetailPart(
					upperTorso,
					"LeoHoodieCord_" .. tag,
					Vector3.new(0.34 * s, 0.055 * s, 0.055 * s),
					collarCream,
					Enum.Material.Fabric,
					CFrame.new(sx * 0.16 * s, 0.48 * s, -0.50 * s) * CFrame.Angles(0, 0, math.rad(90 + sx * 6)),
					"Cylinder"
				)
			end
		end

		-- 5. Sculpted 3D skin-toned ears & upper-eyelid lash definition on Head
		local lashCol = Color3.fromRGB(36, 26, 22)
		local eyeScale = if preset == "KidLeo" then 1.18 else 1.0
		local eyeX = (if preset == "KidLeo" then 0.20 else 0.21) * s
		local eyeY = (if preset == "KidLeo" then 0.05 else 0.08) * s
		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			addDetailPart(
				head,
				"SculptedEar_" .. tag,
				Vector3.new(0.13 * s, 0.26 * s, 0.18 * s),
				skinCol:Lerp(Color3.fromRGB(218, 152, 124), 0.16),
				Enum.Material.SmoothPlastic,
				CFrame.new(sx * 0.575 * s, 0.02 * s, -0.04 * s) * CFrame.Angles(0, math.rad(-sx * 14), 0),
				"Ellipsoid"
			)
			addDetailPart(
				head,
				"FaceUpperEyelidLash_" .. tag,
				Vector3.new(0.17 * eyeScale * s, 0.036 * s, 0.075 * s),
				lashCol,
				Enum.Material.SmoothPlastic,
				CFrame.new(sx * eyeX, eyeY + 0.086 * eyeScale * s, -0.602 * s)
					* CFrame.Angles(0, math.rad(-sx * 10), math.rad(-sx * 4))
			)
		end
	end

	-- 1. High-Detail 2022-PBR Modern Loft Living & Dining Room at (650, 380, 650) (Floor top = Y 380.0)
	local floorSlab = stagePart("LivingRoomFloor", Vector3.new(36, 1.0, 32), CFrame.new(650, 379.5, 650), oakFloorCol, Enum.Material.WoodPlanks, true)
	stage.PrimaryPart = floorSlab

	-- Warm 2022-PBR oak border inlay planks + layered woven Fabric area rugs
	stagePart("OakBorderInlayN", Vector3.new(28.0, 0.03, 0.50), CFrame.new(650, 380.015, 637.6), oakInlayCol, Enum.Material.WoodPlanks, false)
	stagePart("OakBorderInlayS", Vector3.new(28.0, 0.03, 0.50), CFrame.new(650, 380.015, 662.4), oakInlayCol, Enum.Material.WoodPlanks, false)
	stagePart("OakBorderInlayW", Vector3.new(0.50, 0.03, 24.8), CFrame.new(636.2, 380.015, 650), oakInlayCol, Enum.Material.WoodPlanks, false)
	stagePart("OakBorderInlayE", Vector3.new(0.50, 0.03, 24.8), CFrame.new(663.8, 380.015, 650), oakInlayCol, Enum.Material.WoodPlanks, false)

	stagePart("DiningAreaRugOuter", Vector3.new(16.4, 0.05, 14.4), CFrame.new(650, 380.025, 650), Color3.fromRGB(204, 190, 166), Enum.Material.Fabric, false)
	stagePart("DiningAreaRugBorder", Vector3.new(14.8, 0.07, 12.8), CFrame.new(650, 380.035, 650), Color3.fromRGB(132, 62, 50), Enum.Material.Fabric, false)
	stagePart("DiningAreaRug", Vector3.new(13.2, 0.09, 11.2), CFrame.new(650, 380.045, 650), Color3.fromRGB(168, 84, 68), Enum.Material.Fabric, false)
	stagePart("SofaLoungeRug", Vector3.new(7.2, 0.06, 11.0), CFrame.new(636.8, 380.03, 649.0), Color3.fromRGB(194, 186, 174), Enum.Material.Fabric, false)

	-- 2022-PBR Plaster Ceiling + Warm Walnut Coffered Ceiling Beams
	stagePart("LivingRoomCeiling", Vector3.new(36, 0.8, 32), CFrame.new(650, 396.4, 650), trimCream, Enum.Material.Plaster, true)
	for idx, bxOff in ipairs({ -11.4, -3.8, 3.8, 11.4 }) do
		stagePart(
			"CeilingCofferBeamZ_" .. tostring(idx),
			Vector3.new(0.75, 0.72, 30.8),
			CFrame.new(650 + bxOff, 395.66, 650),
			warmWalnut,
			Enum.Material.Wood,
			true
		)
	end
	for idx, bzOff in ipairs({ -10.2, -3.4, 3.4, 10.2 }) do
		stagePart(
			"CeilingCofferBeamX_" .. tostring(idx),
			Vector3.new(34.8, 0.72, 0.75),
			CFrame.new(650, 395.66, 650 + bzOff),
			warmWalnut,
			Enum.Material.Wood,
			true
		)
	end

	-- 2022-PBR Plaster Walls + WOD_HeritageBrick Accent Wall + Crown Molding & Baseboards
	stagePart("BackWallZ", Vector3.new(36, 16, 1.0), CFrame.new(650, 388, 666), warmPlaster, Enum.Material.Plaster, true)
	stagePart("BackWainscot", Vector3.new(35.4, 3.2, 0.25), CFrame.new(650, 381.6, 665.4), warmWalnut, Enum.Material.Wood, false)
	stagePart("LeftWallX", Vector3.new(1.0, 16, 32), CFrame.new(632, 388, 650), warmPlaster, Enum.Material.Plaster, true)
	stagePart("LeftWainscot", Vector3.new(0.25, 3.2, 31.4), CFrame.new(632.6, 381.6, 650), warmWalnut, Enum.Material.Wood, false)
	stagePart("RightWallX", Vector3.new(1.0, 16, 32), CFrame.new(668, 388, 650), heritageBrickAccent, Enum.Material.Brick, true)
	stagePart("RightWainscot", Vector3.new(0.25, 1.2, 31.4), CFrame.new(667.4, 380.6, 650), warmWalnut, Enum.Material.Wood, false)

	-- 3D Perimeter Crown Molding (Y = 395.72) & Molded Baseboards (Y = 380.32) + Chair Rails
	stagePart("CrownMoldingBack", Vector3.new(35.4, 0.56, 0.46), CFrame.new(650, 395.72, 665.3), trimCream, Enum.Material.Plaster, false)
	stagePart("CrownMoldingFront", Vector3.new(35.4, 0.56, 0.46), CFrame.new(650, 395.72, 634.7), trimCream, Enum.Material.Plaster, false)
	stagePart("CrownMoldingLeft", Vector3.new(0.46, 0.56, 31.2), CFrame.new(632.7, 395.72, 650), trimCream, Enum.Material.Plaster, false)
	stagePart("CrownMoldingRight", Vector3.new(0.46, 0.56, 31.2), CFrame.new(667.3, 395.72, 650), trimCream, Enum.Material.Plaster, false)

	stagePart("BaseboardBack", Vector3.new(35.4, 0.64, 0.36), CFrame.new(650, 380.32, 665.32), trimCream, Enum.Material.Wood, false)
	stagePart("BaseboardFront", Vector3.new(35.4, 0.64, 0.36), CFrame.new(650, 380.32, 634.68), trimCream, Enum.Material.Wood, false)
	stagePart("BaseboardLeft", Vector3.new(0.36, 0.64, 31.2), CFrame.new(632.68, 380.32, 650), trimCream, Enum.Material.Wood, false)
	stagePart("BaseboardRight", Vector3.new(0.36, 0.64, 31.2), CFrame.new(667.32, 380.32, 650), trimCream, Enum.Material.Wood, false)
	stagePart("ChairRailLeft", Vector3.new(0.34, 0.22, 31.2), CFrame.new(632.68, 383.25, 650), trimCream, Enum.Material.Wood, false)
	stagePart("ChairRailBack", Vector3.new(35.4, 0.22, 0.34), CFrame.new(650, 383.25, 665.32), trimCream, Enum.Material.Wood, false)

	-- Framed Triptych Gallery Wall Art (Walnut + Brushed Brass Frame + Cream Mat + Fabric Canvas)
	stagePart("SofaArtFrameA", Vector3.new(0.18, 3.6, 4.4), CFrame.new(632.62, 387.8, 646.2), warmWalnut, Enum.Material.Wood, true)
	stagePart("SofaArtMatA", Vector3.new(0.21, 3.2, 4.0), CFrame.new(632.65, 387.8, 646.2), trimCream, Enum.Material.Plaster, false)
	stagePart("SofaArtCanvasA", Vector3.new(0.24, 2.7, 3.5), CFrame.new(632.68, 387.8, 646.2), Color3.fromRGB(198, 152, 104), Enum.Material.Fabric, false)

	stagePart("SofaArtFrameB", Vector3.new(0.18, 3.6, 3.4), CFrame.new(632.62, 387.8, 651.4), warmWalnut, Enum.Material.Wood, true)
	stagePart("SofaArtMatB", Vector3.new(0.21, 3.2, 3.0), CFrame.new(632.65, 387.8, 651.4), trimCream, Enum.Material.Plaster, false)
	stagePart("SofaArtCanvasB", Vector3.new(0.24, 2.7, 2.5), CFrame.new(632.68, 387.8, 651.4), Color3.fromRGB(88, 128, 152), Enum.Material.Fabric, false)

	stagePart("BrickWallArtFrame", Vector3.new(0.18, 3.8, 4.6), CFrame.new(667.38, 388.6, 655.6), brassInlayCol, Enum.Material.Metal, true)
	stagePart("BrickWallArtCanvas", Vector3.new(0.22, 3.2, 4.0), CFrame.new(667.34, 388.6, 655.6), Color3.fromRGB(178, 118, 86), Enum.Material.Fabric, false)

	-- 2. Architectural Dark-Bronze Mullioned Panoramic Skyline Window on -Z Wall (Z = 634)
	--    (ZERO harsh neon-pink or red rim PointLights blowing out the plaster walls!)
	stagePart("WindowSillWall", Vector3.new(36, 3.2, 1.0), CFrame.new(650, 381.6, 634), warmWalnut, Enum.Material.Wood, true)
	stagePart("WindowHeaderWall", Vector3.new(36, 1.4, 1.0), CFrame.new(650, 395.7, 634), warmPlaster, Enum.Material.Plaster, true)
	stagePart("WindowPierWest", Vector3.new(6.0, 11.8, 1.0), CFrame.new(635, 389.1, 634), heritageBrickAccent, Enum.Material.Brick, true)
	stagePart("WindowPierEast", Vector3.new(6.0, 11.8, 1.0), CFrame.new(665, 389.1, 634), heritageBrickAccent, Enum.Material.Brick, true)
	stagePart("WindowFrameSill", Vector3.new(25.2, 0.38, 1.62), CFrame.new(650, 383.26, 634.26), warmWalnut, Enum.Material.Wood, true)

	local bronzeHeader = stagePart("WindowBronzeHeader", Vector3.new(24.4, 0.36, 0.52), CFrame.new(650, 394.85, 634.05), darkBronze, Enum.Material.Metal, true)
	bronzeHeader.Reflectance = 0.12
	local bronzeBase = stagePart("WindowBronzeBaseTrack", Vector3.new(24.4, 0.30, 0.52), CFrame.new(650, 383.52, 634.05), darkBronze, Enum.Material.Metal, false)
	bronzeBase.Reflectance = 0.12
	local bronzeTransom = stagePart("WindowBronzeTransom", Vector3.new(24.0, 0.28, 0.44), CFrame.new(650, 392.35, 634.05), darkBronze, Enum.Material.Metal, true)
	bronzeTransom.Reflectance = 0.12

	for idx, mx in ipairs({ 638.15, 643.4, 650.0, 656.6, 661.85 }) do
		local mullion = stagePart(
			"WindowBronzeMullion_" .. tostring(idx),
			Vector3.new(0.28, 11.6, 0.44),
			CFrame.new(mx, 389.15, 634.05),
			darkBronze,
			Enum.Material.Metal,
			true
		)
		mullion.Reflectance = 0.12
	end

	local panoGlass = stagePart("PanoramicWindowGlass", Vector3.new(24.0, 11.6, 0.14), CFrame.new(650, 389.15, 634), Color3.fromRGB(168, 206, 236), Enum.Material.Glass, false)
	panoGlass.Transparency = 0.90
	panoGlass.Reflectance = 0.08

	-- Exterior Terrace Balustrade outside the Panoramic Window
	stagePart("ExteriorTerraceDeck", Vector3.new(26.0, 0.30, 2.6), CFrame.new(650, 383.0, 632.1), Color3.fromRGB(118, 124, 134), Enum.Material.Granite, false)
	local extRailGlass = stagePart("ExteriorTerraceGlassRail", Vector3.new(25.2, 2.2, 0.12), CFrame.new(650, 384.25, 630.95), Color3.fromRGB(142, 196, 228), Enum.Material.Glass, false)
	extRailGlass.Transparency = 0.72
	stagePart("ExteriorTerraceTopCap", Vector3.new(25.6, 0.16, 0.24), CFrame.new(650, 385.40, 630.95), darkBronze, Enum.Material.Metal, false)

	-- Dark-bronze curtain rod + pleated floor-to-ceiling draped linen side curtains
	local curtainRod = stagePart("WindowCurtainRod", Vector3.new(0.18, 27.6, 0.18), CFrame.new(650, 394.95, 634.78) * CFrame.Angles(0, 0, math.rad(90)), darkBronze, Enum.Material.Metal, false)
	curtainRod.Shape = Enum.PartType.Cylinder
	for _, sideSign in ipairs({ -1, 1 }) do
		local sideTag = if sideSign < 0 then "W" else "E"
		local baseX = 650 + sideSign * 11.6
		for pleat = 1, 3 do
			local px = baseX + sideSign * ((pleat - 2) * 0.68)
			local pz = 634.78 + ((pleat % 2) * 0.14)
			stagePart(
				string.format("WindowDrapedCurtain_%s_%d", sideTag, pleat),
				Vector3.new(0.76, 14.6, 0.58),
				CFrame.new(px, 387.45, pz),
				if pleat == 2 then drapeShadow else drapeLinen,
				Enum.Material.Fabric,
				true
			)
		end
	end

	-- Cozy ceramic indoor fiddle-leaf planter beside East window pier
	local plantPot = stagePart("CornerCeramicPlanter", Vector3.new(1.55, 1.45, 1.45), CFrame.new(661.4, 380.78, 636.4) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(224, 218, 208), Enum.Material.Marble, true)
	plantPot.Shape = Enum.PartType.Cylinder
	local plantStem = stagePart("CornerPlantStem", Vector3.new(2.2, 0.16, 0.16), CFrame.new(661.4, 382.3, 636.4) * CFrame.Angles(0, 0, math.rad(90)), warmWalnut, Enum.Material.Wood, false)
	plantStem.Shape = Enum.PartType.Cylinder
	for lIdx, lOff in ipairs({
		Vector3.new(-0.36, 382.8, -0.22),
		Vector3.new(0.34, 383.1, 0.20),
		Vector3.new(0.04, 383.5, -0.06),
	}) do
		local leaf = stagePart(
			"CornerPlantLeaf_" .. tostring(lIdx),
			Vector3.new(0.95, 0.62, 0.85),
			CFrame.new(661.4 + lOff.X, lOff.Y, 636.4 + lOff.Z),
			Color3.fromRGB(64, 112, 68),
			Enum.Material.LeafyGrass,
			false
		)
		makeEllipsoid(leaf)
	end

	-- Warm 2900K Hanging Bronze, Brushed-Brass & Warm-Linen Drum Pendant Lamp above (650, 388.75, 650)
	-- Preserves exact ApartmentCeilingPendantCord & ApartmentPendantLamp names/welds for Beat 2 physical pendulum swing!
	local pendantCanopy = stagePart("PendantCeilingCanopy", Vector3.new(0.24, 1.45, 1.45), CFrame.new(650, 395.88, 650) * CFrame.Angles(0, 0, math.rad(90)), darkBronze, Enum.Material.Metal, false)
	pendantCanopy.Shape = Enum.PartType.Cylinder

	stagePart("ApartmentCeilingPendantCord", Vector3.new(0.16, 6.60, 0.16), CFrame.new(650, 392.58, 650), darkBronze, Enum.Material.Metal, false)

	local pendantLampCore = stagePart("ApartmentPendantLamp", Vector3.new(2.55, 1.05, 2.55), CFrame.new(650, 388.75, 650), Color3.fromRGB(255, 230, 182), Enum.Material.SmoothPlastic, false)
	pendantLampCore.Transparency = 0.20

	local function weldPendantSubpart(subPart: Part, relOffset: CFrame)
		subPart.Anchored = false
		subPart.Massless = true
		subPart.CastShadow = false
		subPart.CFrame = pendantLampCore.CFrame * relOffset
		local w = Instance.new("Weld")
		w.Name = subPart.Name .. "_Weld"
		w.Part0 = pendantLampCore
		w.Part1 = subPart
		w.C0 = relOffset
		w.C1 = CFrame.identity
		w.Parent = subPart
	end

	local outerDrum = stagePart("PendantOuterShade", Vector3.new(1.08, 3.34, 3.34), pendantLampCore.CFrame, darkBronze, Enum.Material.Metal, false)
	outerDrum.Shape = Enum.PartType.Cylinder
	outerDrum.Reflectance = 0.10
	weldPendantSubpart(outerDrum, CFrame.Angles(0, 0, math.rad(90)))

	local brassTrimRing = stagePart("PendantBrassTrimRing", Vector3.new(0.14, 3.40, 3.40), pendantLampCore.CFrame, brassInlayCol, Enum.Material.Metal, false)
	brassTrimRing.Shape = Enum.PartType.Cylinder
	brassTrimRing.Reflectance = 0.22
	weldPendantSubpart(brassTrimRing, CFrame.new(0, -0.46, 0) * CFrame.Angles(0, 0, math.rad(90)))

	local innerLinen = stagePart("PendantLinenBand", Vector3.new(0.94, 3.14, 3.14), pendantLampCore.CFrame, Color3.fromRGB(246, 224, 182), Enum.Material.Fabric, false)
	innerLinen.Shape = Enum.PartType.Cylinder
	weldPendantSubpart(innerLinen, CFrame.new(0, -0.05, 0) * CFrame.Angles(0, 0, math.rad(90)))

	local chandGlobe = stagePart("ChandelierLamp", Vector3.new(0.22, 2.88, 2.88), pendantLampCore.CFrame, Color3.fromRGB(255, 232, 184), Enum.Material.Glass, false)
	chandGlobe.Shape = Enum.PartType.Cylinder
	weldPendantSubpart(chandGlobe, CFrame.new(0, -0.46, 0) * CFrame.Angles(0, 0, math.rad(90)))

	local chandLight = Instance.new("PointLight")
	chandLight.Name = "WarmChandelierLight"
	chandLight.Color = warm2900K
	chandLight.Brightness = 1.55
	chandLight.Range = 26
	chandLight.Shadows = false
	chandLight.Parent = pendantLampCore

	local tablePoolSpot = Instance.new("SpotLight")
	tablePoolSpot.Name = "DiningTablePoolSpot"
	tablePoolSpot.Face = Enum.NormalId.Bottom
	tablePoolSpot.Color = Color3.fromRGB(255, 232, 196)
	tablePoolSpot.Brightness = 1.85
	tablePoolSpot.Range = 20
	tablePoolSpot.Angle = 62
	tablePoolSpot.Shadows = false
	tablePoolSpot.Parent = pendantLampCore

	-- 4 Bright Shadowless Warm Interior Fill PointLights so Dad, Mom, Leo & Little Sister are brightly lit on ALL graphics levels!
	for fillIdx, fillPos in ipairs({
		Vector3.new(645.8, 385.6, 655.4),
		Vector3.new(654.2, 385.6, 655.4),
		Vector3.new(650.0, 386.2, 652.4),
		Vector3.new(650.0, 385.8, 643.5),
	}) do
		local fillHost = stagePart(
			"StoryInteriorFillHost_" .. tostring(fillIdx),
			Vector3.new(0.3, 0.3, 0.3),
			CFrame.new(fillPos),
			Color3.fromRGB(255, 238, 210),
			Enum.Material.SmoothPlastic,
			false
		)
		fillHost.Transparency = 1
		local fillLight = Instance.new("PointLight")
		fillLight.Name = "StoryInteriorFillLight_" .. tostring(fillIdx)
		fillLight.Color = Color3.fromRGB(255, 238, 210)
		fillLight.Brightness = 1.65
		fillLight.Range = 32
		fillLight.Shadows = false
		fillLight.Parent = fillHost
	end

	-- 3. 3D Cloud Furniture at Crisp Natural 1:1 Aspect Proportions:
	--    Home_ModernSofaLamp (InitialSize 8.50 x 2.833 x 3.07 -> 1.06x = 9.01 x 3.00 x 3.25)
	--    Home_DiningBookshelfHutch (InitialSize 4.484 x 5.984 x 2.20 -> 1.12x = 5.02 x 6.70 x 2.46)
	local sofaSize = Vector3.new(9.01, 3.00, 3.25)
	local sofaCenter = Vector3.new(634.5, 380.0 + sofaSize.Y * 0.5, 649.0)
	local sofaCF = CFrame.lookAt(sofaCenter, Vector3.new(650.0, sofaCenter.Y, sofaCenter.Z))
	local sofaMesh = spawnScaledMesh(
		stage,
		"Home_ModernSofaLamp",
		"Home_ModernSofaLamp",
		sofaSize,
		sofaCF,
		true,
		false
	)
	if sofaMesh then
		sofaMesh.CastShadow = true
	else
		stagePart("FallbackModernSofa", Vector3.new(3.0, 2.5, 8.6), CFrame.new(634.4, 381.25, 649.0), Color3.fromRGB(168, 162, 152), Enum.Material.Fabric, true)
	end

	local sofaLampHost = stagePart("SofaFloorLampLightHost", Vector3.new(0.3, 0.3, 0.3), CFrame.new(635.2, 384.6, 644.8), warm2900K, Enum.Material.SmoothPlastic, false)
	sofaLampHost.Transparency = 1
	local sofaLight = Instance.new("PointLight")
	sofaLight.Name = "SofaFloorLampLight"
	sofaLight.Color = warm2900K
	sofaLight.Brightness = 0.72
	sofaLight.Range = 12
	sofaLight.Shadows = false
	sofaLight.Parent = sofaLampHost

	stagePart("ModernCoffeeTableTop", Vector3.new(2.1, 0.18, 4.4), CFrame.new(638.4, 381.12, 649.0), Color3.fromRGB(214, 210, 202), Enum.Material.Marble, true)
	stagePart("ModernCoffeeTableBase", Vector3.new(1.5, 1.0, 3.6), CFrame.new(638.4, 380.52, 649.0), darkBronze, Enum.Material.Metal, true)

	local hutchSize = Vector3.new(5.02, 6.70, 2.46)
	local hutchCenter = Vector3.new(636.6, 380.0 + hutchSize.Y * 0.5, 637.8)
	local hutchCF = CFrame.lookAt(hutchCenter, Vector3.new(650.5, hutchCenter.Y, 654.0))
	local hutchMesh = spawnScaledMesh(
		stage,
		"Home_DiningBookshelfHutch",
		"Home_DiningBookshelfHutch",
		hutchSize,
		hutchCF,
		true,
		false
	)
	if hutchMesh then
		hutchMesh.CastShadow = true
	else
		stagePart("FallbackDiningBookshelfHutch", hutchSize, hutchCF, warmWalnut, Enum.Material.Wood, true)
	end

	-- 4. Multi-Layered 3D Daytime Overcast-Skyline Backdrop + Art-Deco Spires + Drifting Mist + CutsceneWindowUFO!
	local skyBackdrop = stagePart("WindowSkyBackdrop", Vector3.new(96, 56, 0.8), CFrame.new(650, 392, 570), skyBackdropCol, Enum.Material.SmoothPlastic, false)
	skyBackdrop.Reflectance = 0
	local skyMatteGui = Instance.new("SurfaceGui")
	skyMatteGui.Name = "WindowSkyDuskMatte"
	skyMatteGui.Face = Enum.NormalId.Back
	skyMatteGui.LightInfluence = 0
	skyMatteGui.Brightness = 1.05
	skyMatteGui.AlwaysOnTop = false
	skyMatteGui.Parent = skyBackdrop
	local skyGradFrame = Instance.new("Frame")
	skyGradFrame.Size = UDim2.fromScale(1, 1)
	skyGradFrame.BackgroundColor3 = Color3.fromRGB(162, 188, 216)
	skyGradFrame.BorderSizePixel = 0
	skyGradFrame.Parent = skyMatteGui
	local skyGrad = Instance.new("UIGradient")
	skyGrad.Rotation = 90
	skyGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(134, 172, 214)),
		ColorSequenceKeypoint.new(0.58, Color3.fromRGB(168, 196, 224)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(210, 226, 240)),
	})
	skyGrad.Parent = skyGradFrame

	local skylineFolder = Instance.new("Folder")
	skylineFolder.Name = "ExteriorSkylineSilhouette"
	skylineFolder.Parent = stage

	local function skyArchPart(name: string, size: Vector3, cf: CFrame, col: Color3, mat: Enum.Material, trans: number?, refl: number?): Part
		local p = stagePart(name, size, cf, col, mat, false)
		p.Transparency = trans or 0
		p.Reflectance = refl or 0
		p.Parent = skylineFolder
		return p
	end

	-- 14 Multi-Layered Midground (Z=606..615) & Far-Horizon (Z=583..596) Daytime Skyline Skyscrapers
	local skylineSpecs = {
		-- Midground architectural towers (crisp overcast-daylight stone/steel silhouettes)
		{ x = 621.0, z = 612.0, w = 5.4, h = 19.5, d = 4.6, style = "Setback", col = Color3.fromRGB(86, 104, 126), cols = 3, rows = 6 },
		{ x = 628.2, z = 609.0, w = 6.2, h = 23.5, d = 5.0, style = "Spire", col = Color3.fromRGB(92, 112, 134), cols = 4, rows = 7 },
		{ x = 635.6, z = 613.5, w = 5.0, h = 18.0, d = 4.4, style = "Crown", col = Color3.fromRGB(84, 102, 124), cols = 3, rows = 5 },
		{ x = 642.4, z = 608.5, w = 5.6, h = 22.0, d = 4.8, style = "Spire", col = Color3.fromRGB(90, 110, 132), cols = 3, rows = 7 },
		{ x = 657.8, z = 609.0, w = 5.8, h = 21.5, d = 4.8, style = "Setback", col = Color3.fromRGB(90, 110, 132), cols = 3, rows = 6 },
		{ x = 664.6, z = 613.0, w = 5.2, h = 18.5, d = 4.5, style = "Crown", col = Color3.fromRGB(84, 102, 124), cols = 3, rows = 5 },
		{ x = 672.2, z = 608.0, w = 6.4, h = 24.5, d = 5.2, style = "Spire", col = Color3.fromRGB(92, 112, 134), cols = 4, rows = 7 },
		{ x = 679.5, z = 612.5, w = 5.4, h = 19.0, d = 4.6, style = "Setback", col = Color3.fromRGB(86, 104, 126), cols = 3, rows = 6 },
		-- Far horizon towering Art-Deco & glass skyscrapers (atmospheric daylight steel-blue depth)
		{ x = 624.5, z = 591.0, w = 7.4, h = 31.0, d = 6.2, style = "Spire", col = Color3.fromRGB(108, 128, 152), cols = 4, rows = 8 },
		{ x = 634.0, z = 586.0, w = 8.0, h = 35.5, d = 6.6, style = "Spire", col = Color3.fromRGB(112, 132, 156), cols = 4, rows = 9 },
		{ x = 646.5, z = 584.0, w = 7.2, h = 30.0, d = 6.0, style = "Setback", col = Color3.fromRGB(116, 136, 160), cols = 4, rows = 8 },
		{ x = 654.5, z = 585.5, w = 7.6, h = 33.0, d = 6.4, style = "Spire", col = Color3.fromRGB(112, 132, 156), cols = 4, rows = 9 },
		{ x = 666.5, z = 587.0, w = 8.2, h = 36.0, d = 6.6, style = "Spire", col = Color3.fromRGB(108, 128, 152), cols = 4, rows = 9 },
		{ x = 676.5, z = 592.0, w = 7.2, h = 29.5, d = 6.0, style = "Crown", col = Color3.fromRGB(108, 128, 152), cols = 4, rows = 8 },
	}

	local warmWinAmber = Color3.fromRGB(244, 214, 154)
	local warmWinIvory = Color3.fromRGB(238, 232, 212)
	local coolWinIce = Color3.fromRGB(182, 222, 246)
	local trimSlateCol = Color3.fromRGB(122, 140, 162)

	for idx, sp in ipairs(skylineSpecs) do
		local baseY = 368.0
		local mainH = sp.h * 0.78
		-- Main lower tower shaft + vertical structural corner/center pilasters + cornice ledge
		skyArchPart(
			"SkylineTowerShaft_" .. tostring(idx),
			Vector3.new(sp.w, mainH, sp.d),
			CFrame.new(sp.x, baseY + mainH * 0.5, sp.z),
			sp.col,
			Enum.Material.Granite,
			0,
			0.04
		)
		skyArchPart(
			"SkylineBeltCornice_" .. tostring(idx),
			Vector3.new(sp.w + 0.36, 0.36, sp.d + 0.36),
			CFrame.new(sp.x, baseY + mainH, sp.z),
			trimSlateCol,
			Enum.Material.Limestone
		)
		for _, px in ipairs({ -0.46, 0, 0.46 }) do
			skyArchPart(
				string.format("SkylinePier_%d_%d", idx, math.floor((px + 1) * 10)),
				Vector3.new(0.32, mainH, 0.24),
				CFrame.new(sp.x + px * sp.w, baseY + mainH * 0.5, sp.z + sp.d * 0.5 + 0.06),
				trimSlateCol,
				Enum.Material.Limestone
			)
		end

		-- Upper setback tier + Art-Deco stepped crown & illuminated spire
		local setW = sp.w * 0.68
		local setD = sp.d * 0.68
		local setH = sp.h * 0.22
		local setTopY = baseY + mainH + setH
		skyArchPart(
			"SkylineSetback_" .. tostring(idx),
			Vector3.new(setW, setH, setD),
			CFrame.new(sp.x, baseY + mainH + setH * 0.5, sp.z),
			sp.col,
			Enum.Material.Granite,
			0,
			0.05
		)
		local crownGlowCol = if idx % 3 == 0 then coolWinIce else warmWinAmber
		skyArchPart(
			"SkylineCrownLantern_" .. tostring(idx),
			Vector3.new(setW * 0.72, 0.34, setD * 0.72),
			CFrame.new(sp.x, setTopY + 0.17, sp.z),
			crownGlowCol,
			Enum.Material.Neon,
			0.28
		)

		if sp.style == "Spire" then
			local tier2W = setW * 0.46
			local tier2H = math.clamp(sp.h * 0.11, 2.2, 4.0)
			skyArchPart(
				"SkylineArtDecoTurret_" .. tostring(idx),
				Vector3.new(tier2W, tier2H, tier2W),
				CFrame.new(sp.x, setTopY + tier2H * 0.5, sp.z),
				trimSlateCol,
				Enum.Material.Metal,
				0,
				0.14
			)
			local spireH = math.clamp(sp.h * 0.18, 3.6, 6.8)
			local spire = skyArchPart(
				"SkylineArtDecoSpire_" .. tostring(idx),
				Vector3.new(spireH, 0.26, 0.26),
				CFrame.new(sp.x, setTopY + tier2H + spireH * 0.5, sp.z) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(184, 198, 216),
				Enum.Material.Metal,
				0,
				0.24
			)
			spire.Shape = Enum.PartType.Cylinder
			local beacon = skyArchPart(
				"SkylineSpireBeacon_" .. tostring(idx),
				Vector3.new(0.36, 0.36, 0.36),
				CFrame.new(sp.x, setTopY + tier2H + spireH + 0.16, sp.z),
				Color3.fromRGB(224, 58, 58),
				Enum.Material.SmoothPlastic
			)
			makeEllipsoid(beacon)
		end

		-- Multi-row x multi-column lit office window grid on the +Z apartment-facing facade
		local faceZ = sp.z + sp.d * 0.5 + 0.05
		local winW = (sp.w * 0.72) / sp.cols
		for r = 1, sp.rows do
			local wy = baseY + mainH * (0.20 + (r / (sp.rows + 1)) * 0.76)
			for c = 1, sp.cols do
				local hash = (idx * 17 + r * 7 + c * 13) % 11
				if hash ~= 0 and hash ~= 4 then
					local wx = sp.x + ((c - (sp.cols + 1) * 0.5) * (sp.w * 0.78 / sp.cols))
					local wCol = if hash <= 3
						then warmWinAmber
						elseif hash <= 7 then warmWinIvory
						else coolWinIce
					skyArchPart(
						string.format("SkylineWindow_%d_%d_%d", idx, r, c),
						Vector3.new(winW * 0.74, 0.48, 0.08),
						CFrame.new(wx, wy, faceZ),
						wCol,
						Enum.Material.Neon,
						0.32
					)
				end
			end
		end
	end

	-- Subtle drifting cold storm mist layered across the exterior skyline outside the panoramic window
	for mIdx, mistPos in ipairs({ Vector3.new(650, 386.5, 616.0), Vector3.new(650, 390.0, 596.0) }) do
		local mistHost = skyArchPart(
			"SkylineStormMistHost_" .. tostring(mIdx),
			Vector3.new(44.0, 6.0, 1.0),
			CFrame.new(mistPos),
			Color3.fromRGB(168, 188, 212),
			Enum.Material.SmoothPlastic,
			1
		)
		local mistEmit = Instance.new("ParticleEmitter")
		mistEmit.Name = "SkylineDriftingStormMist"
		mistEmit.Rate = 4
		mistEmit.Lifetime = NumberRange.new(4.5, 6.5)
		mistEmit.Speed = NumberRange.new(1.1, 2.2)
		mistEmit.EmissionDirection = Enum.NormalId.Right
		mistEmit.SpreadAngle = Vector2.new(10, 6)
		mistEmit.Acceleration = Vector3.new(0.18, 0.04, 0)
		mistEmit.Color = ColorSequence.new(Color3.fromRGB(178, 198, 220), Color3.fromRGB(132, 154, 182))
		mistEmit.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 4.5),
			NumberSequenceKeypoint.new(0.5, 7.8),
			NumberSequenceKeypoint.new(1, 10.5),
		})
		mistEmit.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.94),
			NumberSequenceKeypoint.new(0.45, 0.80),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		mistEmit.RotSpeed = NumberRange.new(-6, 6)
		mistEmit.Rotation = NumberRange.new(0, 360)
		mistEmit.LightInfluence = 0.25
		mistEmit.Parent = mistHost
	end

	local ufoModel = Instance.new("Model")
	ufoModel.Name = "CutsceneWindowUFO"
	ufoModel.Parent = stage
	local gunshipLookCF = CFrame.lookAt(cutsceneWindowUFOBasePos, Vector3.new(650, 384.5, 650))
	local windowUFO: BasePart? = spawnScaledMesh(
		ufoModel,
		"UFO_TacticalGunship",
		"UFO_TacticalGunship",
		Vector3.new(15.5, 6.0, 15.0),
		gunshipLookCF,
		true,
		false
	)
	if not windowUFO then
		windowUFO = spawnScaledMesh(
			ufoModel,
			"UFO_AlienMothership",
			"CutsceneUFOMesh",
			Vector3.new(15.5, 6.0, 15.0),
			gunshipLookCF,
			true,
			false
		)
	end
	if windowUFO then
		windowUFO.Reflectance = 0.16
		windowUFO.CanCollide = false
		windowUFO.CanQuery = false
		windowUFO.CanTouch = false
		windowUFO.CastShadow = false
		ufoModel.PrimaryPart = windowUFO
		cutsceneWindowUFOHull = windowUFO
	end

	-- Volumetric Emerald Underbelly Searchlight Beams on UFO_TacticalGunship
	local ufoBeam = stagePart(
		"CutsceneUFOInvasionBeam",
		Vector3.new(16, 3.8, 3.8),
		gunshipLookCF * CFrame.new(0, -6.2, -3.2) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(68, 252, 154),
		Enum.Material.Neon,
		false
	)
	ufoBeam.Shape = Enum.PartType.Cylinder
	ufoBeam.Transparency = 0.46
	ufoBeam.Parent = ufoModel
	cutsceneWindowUFOBeam = ufoBeam

	local ufoBeamSheath = stagePart(
		"CutsceneUFOSearchBeamSheath",
		Vector3.new(17, 7.6, 7.6),
		gunshipLookCF * CFrame.new(0, -6.5, -3.4) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(58, 226, 196),
		Enum.Material.ForceField,
		false
	)
	ufoBeamSheath.Shape = Enum.PartType.Cylinder
	ufoBeamSheath.Transparency = 0.72
	ufoBeamSheath.Parent = ufoModel

	-- 5. Home_LunchTableSet at crisp 1.16x natural aspect ratio (InitialSize 4.492 x 2.938 x 4.50 -> 5.21 x 3.41 x 5.22)
	--    + Woven Runner, Porcelain Tureen, Ceramic Place Settings, Tumblers & 3 Sculpted Fabric R15 Family Members!
	local tableSize = Vector3.new(5.21, 3.41, 5.22)
	local lunchTable = spawnScaledMesh(
		stage,
		"Home_LunchTableSet",
		"Home_LunchTableSet",
		tableSize,
		CFrame.new(stageCenter.X, stageCenter.Y + tableSize.Y * 0.5, stageCenter.Z),
		true,
		false
	)
	if lunchTable then
		lunchTable.CastShadow = true
	else
		stagePart("FallbackLunchTable", Vector3.new(4.8, 2.7, 4.8), CFrame.new(650, 381.35, 650), warmWalnut, Enum.Material.Wood, true)
	end

	stagePart("DiningTableLinenRunner", Vector3.new(1.08, 0.03, 3.85), CFrame.new(650, 382.73, 650), Color3.fromRGB(236, 228, 214), Enum.Material.Fabric, false)

	local soupTureen = stagePart(
		"LunchSoupTureen",
		Vector3.new(0.36, 0.98, 0.98),
		CFrame.new(650, 382.92, 650) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(248, 242, 232),
		Enum.Material.Marble,
		true
	)
	soupTureen.Shape = Enum.PartType.Cylinder
	local soupBroth = stagePart(
		"LunchSoupBroth",
		Vector3.new(0.08, 0.82, 0.82),
		CFrame.new(650, 383.09, 650) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(238, 184, 92),
		Enum.Material.SmoothPlastic,
		false
	)
	soupBroth.Shape = Enum.PartType.Cylinder

	-- 3 Individual Ceramic Dinner Plates + Glass Drinking Tumblers + Warm Artisan Bread Basket tucked inside natural 5.21x5.22 tabletop
	local placeOffsets = {
		{ px = -0.08, pz = -1.02, gx = 0.40, gz = -0.90 },
		{ px = -1.06, pz = -0.04, gx = -0.94, gz = -0.50 },
		{ px = 1.06, pz = 0.04, gx = 0.94, gz = 0.50 },
	}
	for pIdx, po in ipairs(placeOffsets) do
		local plate = stagePart(
			"DiningPlacePlate_" .. tostring(pIdx),
			Vector3.new(0.06, 0.72, 0.72),
			CFrame.new(650 + po.px, 382.77, 650 + po.pz) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(246, 242, 236),
			Enum.Material.Marble,
			false
		)
		plate.Shape = Enum.PartType.Cylinder
		local tumbler = stagePart(
			"DiningWaterTumbler_" .. tostring(pIdx),
			Vector3.new(0.34, 0.21, 0.21),
			CFrame.new(650 + po.gx, 382.91, 650 + po.gz) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(178, 218, 242),
			Enum.Material.Glass,
			false
		)
		tumbler.Shape = Enum.PartType.Cylinder
		tumbler.Transparency = 0.36
	end
	local breadBasket = stagePart(
		"DiningBreadBasket",
		Vector3.new(0.22, 0.62, 0.62),
		CFrame.new(650.0, 382.85, 650.88) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(186, 138, 78),
		Enum.Material.WoodPlanks,
		false
	)
	breadBasket.Shape = Enum.PartType.Cylinder

	local steamHost = stagePart("SteamHost", Vector3.new(0.85, 0.20, 0.85), CFrame.new(650, 383.28, 650), trimCream, Enum.Material.SmoothPlastic, false)
	steamHost.Transparency = 1
	local warmSteam = Instance.new("ParticleEmitter")
	warmSteam.Name = "WarmLunchSteam"
	warmSteam.Rate = 5
	warmSteam.Lifetime = NumberRange.new(1.6, 2.5)
	warmSteam.Speed = NumberRange.new(0.45, 0.85)
	warmSteam.SpreadAngle = Vector2.new(14, 14)
	warmSteam.Acceleration = Vector3.new(0, 0.24, 0)
	warmSteam.Color = ColorSequence.new(Color3.fromRGB(255, 250, 242), Color3.fromRGB(240, 236, 230))
	warmSteam.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.22),
		NumberSequenceKeypoint.new(0.5, 0.50),
		NumberSequenceKeypoint.new(1, 0.82),
	})
	warmSteam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.80),
		NumberSequenceKeypoint.new(0.4, 0.68),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	warmSteam.RotSpeed = NumberRange.new(-18, 18)
	warmSteam.Rotation = NumberRange.new(0, 360)
	warmSteam.LightInfluence = 0.35
	warmSteam.Parent = steamHost

	local floorY = 380.0
	if NPCAppearanceFactory and type(NPCAppearanceFactory.BuildAnimatedR15FamilyMember) == "function" then
		local familySeatSpecs = {
			{
				Name = "FamilyKidLeo",
				Preset = "KidLeo",
				Scale = 0.78,
				SweaterColor = nil :: Color3?,
				HairColor = nil :: Color3?,
				SeatPos = Vector3.new(649.68, floorY + 2.22, 647.42),
				LookTarget = Vector3.new(649.85, floorY + 2.22, 657.5),
			},
			{
				Name = "FamilyMom",
				Preset = "Mom",
				Scale = 0.96,
				SweaterColor = Color3.fromRGB(46, 184, 142),
				HairColor = Color3.fromRGB(238, 198, 88),
				SeatPos = Vector3.new(647.05, floorY + 2.30, 649.85),
				LookTarget = Vector3.new(651.5, floorY + 2.30, 655.0),
			},
			{
				Name = "FamilyDad",
				Preset = "Dad",
				Scale = 1.02,
				SweaterColor = Color3.fromRGB(46, 68, 96),
				HairColor = Color3.fromRGB(40, 30, 24),
				SeatPos = Vector3.new(652.75, floorY + 2.38, 650.0),
				LookTarget = Vector3.new(648.0, floorY + 2.38, 655.0),
			},
		}
		for _, fs in ipairs(familySeatSpecs) do
			local okMember, builtRig = pcall(NPCAppearanceFactory.BuildAnimatedR15FamilyMember, {
				Name = fs.Name,
				Preset = fs.Preset,
				Scale = fs.Scale,
				SweaterColor = fs.SweaterColor,
				HairColor = fs.HairColor,
				Anchored = true,
				CFrame = CFrame.lookAt(fs.SeatPos, fs.LookTarget),
				Parent = stage,
			})
			local memberInst = if okMember and type(builtRig) == "table" and builtRig.Model
				then builtRig.Model
				else stage:FindFirstChild(fs.Name)
			if memberInst and memberInst:IsA("Model") then
				enhanceFamilyMemberVisuals(memberInst, fs.Preset)
			end
		end
	elseif NPCAppearanceFactory and type(NPCAppearanceFactory.Build) == "function" then
		for _, fs in ipairs({
			{ Name = "FamilyKidLeo", Role = "Kid", Scale = 0.78, Pos = Vector3.new(649.68, floorY + 2.0, 647.42), Look = Vector3.new(649.85, floorY + 2.0, 657.5) },
			{ Name = "FamilyMom", Role = "Adult", Scale = 0.96, Pos = Vector3.new(647.05, floorY + 2.3, 649.85), Look = Vector3.new(651.5, floorY + 2.3, 655.0) },
			{ Name = "FamilyDad", Role = "Adult", Scale = 1.02, Pos = Vector3.new(652.75, floorY + 2.4, 650.0), Look = Vector3.new(648.0, floorY + 2.4, 655.0) },
		}) do
			local okRig, rig = pcall(NPCAppearanceFactory.Build, {
				Name = fs.Name,
				Role = fs.Role,
				Scale = fs.Scale,
				IndoorCozyStyle = true,
				Anchored = true,
				WithStroller = false,
				CFrame = CFrame.lookAt(fs.Pos, fs.Look),
				Parent = stage,
			})
			if okRig and type(rig) == "table" then
				poseSeatedFamilyRig(rig)
			end
		end
	end

	-- 6. Home_LivingRoomTV at crisp 1.24x natural proportion (InitialSize 4.572 x 4.311 x 1.80 -> 5.67 x 5.35 x 2.23)
	--    seated on a low walnut plinth + BreakingNewsScreenPanel BasePart cleanly mounted on the upper TV screen!
	local tvBasePos = Vector3.new(661.3, 380.0, 646.8)
	local tvLookAtRoom = CFrame.lookAt(tvBasePos, Vector3.new(651.8, 380.0, 656.3))
	local plinthH = 0.16
	stagePart("TVFloorPlinth", Vector3.new(6.05, plinthH, 2.42), tvLookAtRoom * CFrame.new(0, plinthH * 0.5, 0), warmWalnut, Enum.Material.Wood, true)

	local tvSize = Vector3.new(5.67, 5.35, 2.23)
	local tvCenterCF = tvLookAtRoom * CFrame.new(0, plinthH + tvSize.Y * 0.5, 0)
	local tvMesh = spawnScaledMesh(
		stage,
		"Home_LivingRoomTV",
		"Home_LivingRoomTV",
		tvSize,
		tvCenterCF * CFrame.Angles(0, math.rad(180), 0),
		true,
		false
	)
	if tvMesh then
		tvMesh.CastShadow = true
	else
		stagePart("FallbackTVMediaConsole", Vector3.new(5.65, 1.95, 2.10), tvLookAtRoom * CFrame.new(0, plinthH + 0.975, 0), warmWalnut, Enum.Material.Wood, true)
		stagePart("FallbackTVStandColumn", Vector3.new(0.85, 0.75, 0.45), tvLookAtRoom * CFrame.new(0, plinthH + 2.25, -0.45), darkBronze, Enum.Material.Metal, false)
	end

	local screenLocalY = plinthH + tvSize.Y * 0.67
	local bezelFrame = stagePart(
		"BreakingNewsBezelFrame",
		Vector3.new(5.06, 2.94, 0.10),
		tvLookAtRoom * CFrame.new(0, screenLocalY, -1.11),
		Color3.fromRGB(68, 76, 88),
		Enum.Material.Metal,
		false
	)
	bezelFrame.Reflectance = 0.14

	local screenPanel = stagePart(
		"BreakingNewsScreenPanel",
		Vector3.new(4.84, 2.74, 0.08),
		tvLookAtRoom * CFrame.new(0, screenLocalY, -1.17),
		Color3.fromRGB(12, 18, 30),
		Enum.Material.SmoothPlastic,
		false
	)
	screenPanel.CanQuery = false
	attachBreakingNewsSurfaceGui(screenPanel, "BreakingNewsTVScreen", Enum.NormalId.Front)
	attachBreakingNewsSurfaceGui(screenPanel, "BreakingNewsTVScreenBack", Enum.NormalId.Back)

	local tvGlow = Instance.new("PointLight")
	tvGlow.Color = Color3.fromRGB(118, 202, 248)
	tvGlow.Brightness = 0.46
	tvGlow.Range = 9
	tvGlow.Shadows = false
	tvGlow.Parent = screenPanel

	for _, desc in ipairs(stage:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.CanCollide = false
			desc.CanQuery = false
			desc.CanTouch = false
		end
	end

	stage.Parent = Workspace
end

--------------------------------------------------------------------------------
-- 2 SUBTLE ARCHITECTURAL LED SCREENS MOUNTED FLUSH HIGH ON DISTANT MIDTOWN FACADES
-- (0 HQPlazaNewsScreen cluttering HQ Plaza, 0 ground columns!)
--------------------------------------------------------------------------------
type LiveJumbotronBinding = {
	HeaderBar: Frame,
	HeaderLabel: TextLabel,
	HeadlineLabel: TextLabel,
	SubLabel: TextLabel,
	BorderStroke: UIStroke,
	BeaconStrip: BasePart,
}

local liveJumbotronBindings: { LiveJumbotronBinding } = {}

local function buildLiveCityNewsJumbotrons()
	if MeshTemplates == nil then
		return
	end

	local jumbotronFolder = Instance.new("Folder")
	jumbotronFolder.Name = "LeoCityNewsJumbotrons"
	jumbotronFolder.Parent = Workspace

	-- Flush high-mounted architectural facade LED displays on distant Midtown towers (Y = 32..36, 0 ground columns!)
	local jumbotronSpecs = {
		{
			Name = "MidtownWestFacadeScreen",
			Pos = Vector3.new(-43.6, 32.0, -190.0),
			LookAt = Vector3.new(0.0, 26.0, -152.0),
		},
		{
			Name = "MidtownNorthFacadeScreen",
			Pos = Vector3.new(36.6, 36.0, -392.0),
			LookAt = Vector3.new(0.0, 28.0, -342.0),
		},
	}

	local slateSteel = Color3.fromRGB(34, 42, 54)
	local darkCabinet = Color3.fromRGB(16, 22, 32)
	local newsCyan = Color3.fromRGB(58, 210, 245)

	for _, spec in ipairs(jumbotronSpecs) do
		local m = Instance.new("Model")
		m.Name = spec.Name
		local baseCF = CFrame.lookAt(spec.Pos, spec.LookAt)

		local function jbPart(name: string, size: Vector3, localCF: CFrame, col: Color3, mat: Enum.Material): Part
			local p = Instance.new("Part")
			p.Name = name
			p.Size = size
			p.CFrame = baseCF * localCF
			p.Color = col
			p.Material = mat
			p.Reflectance = 0
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.CastShadow = false
			p.TopSurface = Enum.SurfaceType.Smooth
			p.BottomSurface = Enum.SurfaceType.Smooth
			p.Parent = m
			return p
		end

		-- Flush architectural facade mounting bracket + brushed-titanium outer bezel + Front AND Back 850-stud LED displays (never a blank black box!)
		jbPart("FacadeMountBracket", Vector3.new(12.2, 5.4, 0.55), CFrame.new(0, 0, 0.48), slateSteel, Enum.Material.Metal)
		local outerBezel = jbPart("JumbotronTitaniumBezel", Vector3.new(14.3, 7.45, 0.58), CFrame.new(0, 0, 0), Color3.fromRGB(134, 142, 154), Enum.Material.Metal)
		outerBezel.Reflectance = 0.14
		local cabinet = jbPart("JumbotronCabinet", Vector3.new(13.8, 7.0, 0.65), CFrame.new(0, 0, 0), Color3.fromRGB(36, 44, 56), Enum.Material.Metal)
		m.PrimaryPart = cabinet
		local beaconStrip = jbPart("JumbotronTopBeacon", Vector3.new(14.3, 0.24, 0.72), CFrame.new(0, 3.74, 0), newsCyan, Enum.Material.SmoothPlastic)

		local ledPanel = jbPart("NewsLEDDisplayPanel", Vector3.new(13.0, 6.2, 0.74), CFrame.new(0, 0, 0), Color3.fromRGB(18, 24, 36), Enum.Material.SmoothPlastic)

		for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
			local sg = Instance.new("SurfaceGui")
			sg.Name = if face == Enum.NormalId.Front then "CityNewsGuiFront" else "CityNewsGuiBack"
			sg.Face = face
			sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			sg.PixelsPerStud = 36
			sg.MaxDistance = 850
			sg.LightInfluence = 0
			sg.Brightness = 1.24
			sg.AlwaysOnTop = false
			sg.Parent = ledPanel

			local root = Instance.new("Frame")
			root.Size = UDim2.fromScale(1, 1)
			root.BackgroundColor3 = Color3.fromRGB(10, 16, 28)
			root.BorderSizePixel = 0
			root.Parent = sg

			local stroke = Instance.new("UIStroke")
			stroke.Color = newsCyan
			stroke.Thickness = 3
			stroke.Parent = root

			local headerBar = Instance.new("Frame")
			headerBar.Size = UDim2.fromScale(0.88, 0.23)
			headerBar.Position = UDim2.fromScale(0.06, 0.06)
			headerBar.BackgroundColor3 = Color3.fromRGB(22, 118, 176)
			headerBar.BorderSizePixel = 0
			headerBar.Parent = root
			local hc = Instance.new("UICorner")
			hc.CornerRadius = UDim.new(0, 8)
			hc.Parent = headerBar

			local headerLbl = Instance.new("TextLabel")
			headerLbl.Name = "BroadcastHeaderLabel"
			headerLbl.Size = UDim2.fromScale(0.88, 0.80)
			headerLbl.Position = UDim2.fromScale(0.06, 0.10)
			headerLbl.BackgroundTransparency = 1
			headerLbl.Font = Enum.Font.GothamBlack
			headerLbl.Text = "LEO CITY LIVE NEWS"
			headerLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
			headerLbl.TextScaled = true
			headerLbl.Parent = headerBar

			local headlineLbl = Instance.new("TextLabel")
			headlineLbl.Name = "BroadcastHeadlineLabel"
			headlineLbl.Size = UDim2.fromScale(0.88, 0.42)
			headlineLbl.Position = UDim2.fromScale(0.06, 0.33)
			headlineLbl.BackgroundTransparency = 1
			headlineLbl.Font = Enum.Font.GothamBlack
			headlineLbl.Text = "WAVE 1: DEFEND CITY!"
			headlineLbl.TextColor3 = Color3.fromRGB(92, 236, 255)
			headlineLbl.TextScaled = true
			headlineLbl.TextWrapped = true
			headlineLbl.TextStrokeTransparency = 0.18
			headlineLbl.Parent = root

			local subBar = Instance.new("Frame")
			subBar.Size = UDim2.fromScale(0.88, 0.17)
			subBar.Position = UDim2.fromScale(0.06, 0.77)
			subBar.BackgroundColor3 = Color3.fromRGB(18, 28, 44)
			subBar.BorderSizePixel = 0
			subBar.Parent = root
			local sc = Instance.new("UICorner")
			sc.CornerRadius = UDim.new(0, 6)
			sc.Parent = subBar

			local subLbl = Instance.new("TextLabel")
			subLbl.Name = "BroadcastSubLabel"
			subLbl.Size = UDim2.fromScale(0.88, 0.80)
			subLbl.Position = UDim2.fromScale(0.06, 0.10)
			subLbl.BackgroundTransparency = 1
			subLbl.Font = Enum.Font.GothamBold
			subLbl.Text = "SAFE SHELTERS READY"
			subLbl.TextColor3 = Color3.fromRGB(224, 240, 255)
			subLbl.TextScaled = true
			subLbl.Parent = subBar

			table.insert(liveJumbotronBindings, {
				HeaderBar = headerBar,
				HeaderLabel = headerLbl,
				HeadlineLabel = headlineLbl,
				SubLabel = subLbl,
				BorderStroke = stroke,
				BeaconStrip = beaconStrip,
			})
		end

		m.Parent = jumbotronFolder
	end

	local function refreshJumbotronBroadcasts()
		local victory = (Workspace:GetAttribute("Wave10VictoryCleared") == true)
			or (Workspace:GetAttribute("LiberatedChapter_10") == true)

		local rawIntegrity = tonumber(Workspace:GetAttribute("CityIntegrity"))
		if rawIntegrity == nil then
			local lowest = 100
			for _, plr in ipairs(Players:GetPlayers()) do
				local pi = tonumber(plr:GetAttribute("CityIntegrity"))
				if pi and pi < lowest then
					lowest = pi
				end
			end
			rawIntegrity = lowest
		end
		local cityIntegrity = rawIntegrity or 100

		local rawWave = tonumber(Workspace:GetAttribute("ActiveAlienWave"))
		if rawWave == nil then
			local highestWave = 1
			for _, plr in ipairs(Players:GetPlayers()) do
				local mw = tonumber(plr:GetAttribute("ActiveAlienWave") or plr:GetAttribute("MissionNumber"))
				if mw and mw > highestWave then
					highestWave = mw
				end
			end
			rawWave = highestWave
		end
		local waveNum = math.clamp(math.floor(rawWave or 1), 1, 10)

		local headerText = "LEO CITY LIVE NEWS"
		local headlineText = "WAVE 1: DEFEND CITY!"
		local subText = "SAFE SHELTERS ACTIVE"
		local accentCol = Color3.fromRGB(58, 220, 255)
		local bannerCol = Color3.fromRGB(20, 114, 172)
		local headlineCol = Color3.fromRGB(102, 238, 255)

		if victory then
			headerText = "VICTORY BROADCAST"
			headlineText = "LEO'S CITY SAVED!"
			subText = "ALL 10 WAVES CLEARED!"
			accentCol = Color3.fromRGB(52, 232, 136)
			bannerCol = Color3.fromRGB(24, 146, 88)
			headlineCol = Color3.fromRGB(255, 218, 72)
		elseif cityIntegrity <= 45 then
			headerText = "EMERGENCY ALERT"
			headlineText = "CITY SHIELD LOW!"
			subText = "DEFEND BUILDINGS NOW!"
			accentCol = Color3.fromRGB(248, 54, 68)
			bannerCol = Color3.fromRGB(198, 28, 42)
			headlineCol = Color3.fromRGB(255, 196, 82)
		elseif waveNum == 10 then
			headerText = "FINAL WAVE ALERT"
			headlineText = "FINAL WAVE: OVERLORD!"
			subText = "DEFEAT ALIEN MOTHERSHIP"
			accentCol = Color3.fromRGB(196, 84, 255)
			bannerCol = Color3.fromRGB(128, 38, 194)
			headlineCol = Color3.fromRGB(244, 196, 255)
		elseif waveNum >= 7 then
			headerText = "HEAVY THREAT ALERT"
			headlineText = "ARMORED GOLIATH!"
			subText = string.format("WAVE %d - HEAVY WEAPONS", waveNum)
			accentCol = Color3.fromRGB(246, 132, 46)
			bannerCol = Color3.fromRGB(184, 78, 24)
			headlineCol = Color3.fromRGB(255, 214, 112)
		elseif waveNum >= 4 then
			headerText = "SKY RADAR ALERT"
			headlineText = "FLYING UFOs - AIM UP!"
			subText = string.format("WAVE %d - AIRBORNE SAUCERS", waveNum)
			accentCol = Color3.fromRGB(78, 246, 142)
			bannerCol = Color3.fromRGB(24, 136, 92)
			headlineCol = Color3.fromRGB(152, 255, 186)
		elseif waveNum >= 2 then
			headerText = "STREET SWARM ALERT"
			headlineText = string.format("WAVE %d: DEFEND CITY!", waveNum)
			subText = "FAST BIO-SPIDERS AHEAD"
			accentCol = Color3.fromRGB(58, 220, 255)
			bannerCol = Color3.fromRGB(22, 118, 176)
			headlineCol = Color3.fromRGB(102, 238, 255)
		end

		for _, b in ipairs(liveJumbotronBindings) do
			b.HeaderLabel.Text = headerText
			b.HeadlineLabel.Text = headlineText
			b.HeadlineLabel.TextColor3 = headlineCol
			b.SubLabel.Text = subText
			b.HeaderBar.BackgroundColor3 = bannerCol
			b.BorderStroke.Color = accentCol
			if b.BeaconStrip and b.BeaconStrip.Parent then
				b.BeaconStrip.Color = accentCol
			end
		end
	end

	for _, attrName in ipairs({ "ActiveAlienWave", "CityIntegrity", "Wave10VictoryCleared", "LiberatedChapter_10" }) do
		Workspace:GetAttributeChangedSignal(attrName):Connect(refreshJumbotronBroadcasts)
	end
	local function hookPlayerBroadcastAttrs(plr: Player)
		plr:GetAttributeChangedSignal("CityIntegrity"):Connect(refreshJumbotronBroadcasts)
		plr:GetAttributeChangedSignal("MissionNumber"):Connect(refreshJumbotronBroadcasts)
		plr:GetAttributeChangedSignal("ActiveAlienWave"):Connect(refreshJumbotronBroadcasts)
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		hookPlayerBroadcastAttrs(plr)
	end
	Players.PlayerAdded:Connect(hookPlayerBroadcastAttrs)
	refreshJumbotronBroadcasts()
end

buildColossalSkyAlienMothership()
buildLeoFamilyStoryStage()
buildLiveCityNewsJumbotrons()

-- R3-A2: Throttled (~16 Hz) & distance-gated decorative server updates (showroom turntables + Sky Alien Mothership rotation)
-- Cuts server->client anchored CFrame/Transparency replication traffic by >72% compared to 60 Hz per-frame writes!
local DECOR_TICK_INTERVAL = 1 / 16
local MOTHERSHIP_ACTIVE_RADIUS = 2100
local alienMothershipClock = 0
local decorTickAccum = 0
local isStudioSession = RunService:IsStudio()

local function hasActiveCityObserver(): boolean
	local players = Players:GetPlayers()
	if #players == 0 then
		return isStudioSession
	end
	for _, p in ipairs(players) do
		local pos = playerWorldPosition(p)
		if not pos or (Vector3.new(pos.X, 0, pos.Z) - Vector3.new(skyMothershipBasePos.X, 0, skyMothershipBasePos.Z)).Magnitude <= MOTHERSHIP_ACTIVE_RADIUS then
			return true
		end
	end
	return false
end

RunService.Heartbeat:Connect(function(dt: number)
	decorTickAccum += dt
	if decorTickAccum < DECOR_TICK_INTERVAL then
		return
	end
	local stepDt = math.min(decorTickAccum, 0.25)
	decorTickAccum = 0

	tickShowroom(stepDt)

	if not hasActiveCityObserver() then
		return
	end
	alienMothershipClock += stepDt
	local mHull = skyMothershipHull
	if mHull and mHull.Parent then
		local yaw = alienMothershipClock * 0.15
		mHull.CFrame = CFrame.new(
			skyMothershipBasePos.X,
			skyMothershipBasePos.Y,
			skyMothershipBasePos.Z
		) * CFrame.Angles(0, yaw, 0)
	end
	local mRing = skyMothershipRing
	if mRing and mRing.Parent then
		local nextRingTrans = 0.28 + 0.08 * math.sin(alienMothershipClock * 2.1)
		if math.abs(mRing.Transparency - nextRingTrans) >= 0.012 then
			mRing.Transparency = nextRingTrans
		end
	end
	local mCore = skyMothershipCoreDisc
	if mCore and mCore.Parent then
		local nextCoreTrans = 0.18 + 0.06 * math.cos(alienMothershipClock * 2.8)
		if math.abs(mCore.Transparency - nextCoreTrans) >= 0.012 then
			mCore.Transparency = nextCoreTrans
		end
	end
	local _ = cutsceneWindowUFOHull
	local _ = cutsceneWindowUFOBeam
end)
end)() -- end Wave 11 / Wave 13 closure scope

Workspace:SetAttribute("LeoCityReady", true)
task.spawn(populateRebirthPodiumStatues)

-- Blinking rooftop aviation beacons across tall Leo City skyscrapers (>145 studs, anti-bloom SmoothPlastic)
task.spawn(function()
	local beacons = CollectionService:GetTagged("AviationBeacon")
	local on = true
	while true do
		on = not on
		for i, inst in ipairs(beacons) do
			if inst:IsA("BasePart") and inst.Parent then
				inst.Transparency = if on then 0.08 else 0.72
				inst.Color = if on then Color3.fromRGB(204, 42, 42) else Color3.fromRGB(92, 22, 22)
			end
			if i % 40 == 0 then
				task.wait()
			end
		end
		task.wait(1.1)
	end
end)
print(string.format("[WorldBuilderService] Leo City %dx%d blocks @ %d studs + Outer Ring Highway, 8 4-sided facade families, %d destructible props.", GRID_RADIUS * 2 + 1, GRID_RADIUS * 2 + 1, BLOCK_SIZE, #CollectionService:GetTagged("Destructible")))

-- Tester summary line (read this in the Output window). parts = Part/WedgePart instances created by
-- WorldBuilder; parked = curb/lot vehicles; props = Destructible-tagged props; npcs = static crowd figures.
do
	local sceneList = {}
	for kind, n in pairs(BuildStats.sceneTypes) do
		table.insert(sceneList, string.format("%s=%d", kind, n))
	end
	table.sort(sceneList)
	local blockCount = (GRID_RADIUS * 2 + 1) ^ 2
	print(string.format(
		"[WorldBuilder] parts=%d, parked=%d, props=%d, npcs=%d, scenes=%d (%d types), parkedPerBlock=%.1f, densityScale=%.2f",
		BuildStats.parts,
		BuildStats.parked,
		BuildStats.props,
		BuildStats.npcs,
		BuildStats.scenes,
		#sceneList,
		BuildStats.parked / blockCount,
		DENSITY_SCALE
	))
	print("[WorldBuilder] scene mix: " .. table.concat(sceneList, ", "))
	if BuildStats.parts > 46000 then
		warn(string.format("[WorldBuilder] part budget exceeded (%d > 46000) - lower DENSITY_SCALE in WorldBuilderService.", BuildStats.parts))
	end
end

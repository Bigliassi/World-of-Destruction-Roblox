--!strict
--[[
	ViralRetentionAndZonesService.script.luau
	World of Destruction (Roblox)

	Physical 3D Interactive Toy & Tier-Progression Courtyard Zones:
	1. HARD CUTS (Retired Clutter & Exploits):
	   - Deleted the $44,200 auto-claiming AFK gift chests (`PLAYTIME_GIFTS`).
	   - Deleted the unsaved/cash-wiping `Rebirth` multiplier loop.
	   - Deleted the floating neon Mario-Kart `DriveCoin` cylinders spawning ahead of the bumper.
	   (RemoteFunctions `ClaimPlaytimeGift` and `RequestRebirth` remain registered as safe no-op
	   stubs so legacy callers never error or hang.)

	2. PHYSICAL 3D TOY & TIERED COURTYARD ZONES (`Workspace.LeoCityViralZones`):
	   - **Mega Shredder Toy Pit**: Drive your vehicle up the industrial DiamondPlate ramp into
	     counter-rotating steel crusher jaws -> metallic crunch sparks & flying car-colored scrap ->
	     awards `+$450` Cash + auto-respawns a fresh vehicle at the exit apron (`30s` per-player
	     cooldown so it is a fun physical toy, never an infinite-cash exploit).
	   - **Off-Avenue Gold Bank Courtyard (Tier 2 Breakable Gate)**: Tucked off the main roadway in
	     Gold Bullion Vault Row; sealed by a physical destructible `GoldBankGate` (`RequiredTier = 2`)
	     guarding 6 high-value Gold Bullion / ATM smash targets (`RequiredTier = 2`).
	   - **Off-Avenue Diamond Vault Courtyard (Tier 4 Breakable Gate)**: Tucked off the main roadway
	     in the outer Gold Vault / Ironclad Harbor Heavy Zone; sealed by a heavy destructible
	     `DiamondVaultGate` (`RequiredTier = 4`) guarding 6 `ReinforcedVaultSafe` diamond targets
	     (`RequiredTier = 4`).
]]

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(SharedFolder:WaitForChild("GameConfig"))
local NPCAppearanceFactory = require(SharedFolder:WaitForChild("NPCAppearanceFactory"))
local Remotes = require(SharedFolder:WaitForChild("Remotes"))
local VehicleCatalog = require(SharedFolder:WaitForChild("VehicleCatalog"))

--------------------------------------------------------------------------------
-- Cleanup legacy folders (DriveCoins, old ViralZones & old SafeShelters)
--------------------------------------------------------------------------------
local legacyCoins = Workspace:FindFirstChild("WoDDriveCoins")
if legacyCoins then
	legacyCoins:Destroy()
end

local existingZones = Workspace:FindFirstChild("LeoCityViralZones")
if existingZones then
	existingZones:Destroy()
end

local existingShelters = Workspace:FindFirstChild("LeoCitySafeShelters")
if existingShelters then
	existingShelters:Destroy()
end

local existingCommandLobby = Workspace:FindFirstChild("CommandLobbyBase")
if existingCommandLobby then
	existingCommandLobby:Destroy()
end

--------------------------------------------------------------------------------
-- Remotes (Safe stubs for retired AFK gifts/rebirth + active feedback remotes)
--------------------------------------------------------------------------------
local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
if not (remotesFolder and remotesFolder:IsA("Folder")) then
	local f = Instance.new("Folder")
	f.Name = "Remotes"
	f.Parent = ReplicatedStorage
	remotesFolder = f
end

local function ensureRemoteFunction(name: string): RemoteFunction
	local existing = (remotesFolder :: Folder):FindFirstChild(name)
	if existing and existing:IsA("RemoteFunction") then
		return existing
	end
	local rf = Instance.new("RemoteFunction")
	rf.Name = name
	rf.Parent = remotesFolder
	return rf
end

local function ensureRemoteEvent(name: string): RemoteEvent
	local existing = (remotesFolder :: Folder):FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	local re = Instance.new("RemoteEvent")
	re.Name = name
	re.Parent = remotesFolder
	return re
end

local claimPlaytimeGiftRF = ensureRemoteFunction("ClaimPlaytimeGift")
local requestRebirthRF = ensureRemoteFunction("RequestRebirth")
local NotificationRemote = ensureRemoteEvent("Notification")
local StyleCalloutRemote = ensureRemoteEvent("StyleCallout")
local WalletUpdatedRemote = ensureRemoteEvent("WalletUpdated")
local SpawnCoinBurstFXRemote = ensureRemoteEvent("SpawnCoinBurstFX")
local SquadDeployNowRemote = ensureRemoteEvent("SquadDeployNow")
local ReturnToCommandLobbyRemote = ensureRemoteEvent("ReturnToCommandLobby")

claimPlaytimeGiftRF.OnServerInvoke = function(_player: Player, _giftIndex: any)
	return {
		Success = false,
		Disabled = true,
		Message = "AFK gifts retired -- smash props, cars, and district targets to earn cash!",
	}
end

requestRebirthRF.OnServerInvoke = function(_player: Player)
	return {
		Success = false,
		Disabled = true,
		Message = "Rebirth retired -- progress through the 8-District Ironhaven Demolition Championship!",
	}
end

--------------------------------------------------------------------------------
-- Economy & Vehicle Helpers
--------------------------------------------------------------------------------
local SHREDDER_REWARD_CASH = 450
local SHREDDER_COOLDOWN_SEC = 30.0

local shredderCooldownUntil: { [number]: number } = {}
local shredderNotifyUntil: { [number]: number } = {}
local shreddingLock: { [number]: boolean } = {}

local function getPlayerCash(player: Player): number
	local attrCash = tonumber(player:GetAttribute("Cash"))
	if attrCash ~= nil then
		return attrCash
	end
	local ls = player:FindFirstChild("leaderstats")
	local cashVal = ls and ls:FindFirstChild("Cash")
	if cashVal and cashVal:IsA("IntValue") then
		return cashVal.Value
	end
	return 0
end

local function awardZoneCash(player: Player, amount: number, reason: string)
	local addCashBindable = ServerStorage:FindFirstChild("AddCashEvent")
	if addCashBindable and addCashBindable:IsA("BindableEvent") then
		addCashBindable:Fire(player, amount, reason)
	else
		local newCash = math.max(0, getPlayerCash(player) + amount)
		player:SetAttribute("Cash", newCash)
		local ls = player:FindFirstChild("leaderstats")
		local cashVal = ls and ls:FindFirstChild("Cash")
		if cashVal and cashVal:IsA("IntValue") then
			cashVal.Value = newCash
		end
		WalletUpdatedRemote:FireClient(player, newCash, amount, reason)
	end
end

local function findVehicleAndDriver(hit: BasePart): (Model?, Player?)
	if hit.Anchored or hit:GetAttribute("WoDDebris") == true then
		return nil, nil
	end
	local current: Instance? = hit
	local vehModel: Model? = nil
	while current and current ~= Workspace do
		if current:IsA("Model") then
			if current:FindFirstChildOfClass("Humanoid") then
				return nil, nil
			end
			if current:GetAttribute("OwnerUserId") ~= nil or current:FindFirstChildWhichIsA("VehicleSeat", true) then
				vehModel = current
				break
			end
		end
		current = current.Parent
	end
	if not vehModel then
		return nil, nil
	end

	-- 1) Check seated occupant first
	local seat = vehModel:FindFirstChildWhichIsA("VehicleSeat", true)
	if seat and seat.Occupant and seat.Occupant.Parent then
		local p = Players:GetPlayerFromCharacter(seat.Occupant.Parent)
		if p then
			return vehModel, p
		end
	end

	-- 2) Fallback to OwnerUserId / name prefix
	local ownerId = tonumber(vehModel:GetAttribute("OwnerUserId"))
	if ownerId then
		local p = Players:GetPlayerByUserId(ownerId)
		if p then
			return vehModel, p
		end
	end
	for _, p in ipairs(Players:GetPlayers()) do
		local prefix = p.Name .. "_"
		if string.sub(vehModel.Name, 1, #prefix) == prefix then
			return vehModel, p
		end
	end
	return nil, nil
end

local function sampleVehicleColor(veh: Model): Color3
	for _, desc in ipairs(veh:GetDescendants()) do
		if desc:IsA("BasePart") and desc.Transparency < 0.5 then
			local n = string.lower(desc.Name)
			if string.find(n, "body") or string.find(n, "hood") or string.find(n, "chassis") then
				return desc.Color
			end
		end
	end
	if veh.PrimaryPart then
		return veh.PrimaryPart.Color
	end
	return Color3.fromRGB(220, 75, 55)
end

--------------------------------------------------------------------------------
-- Geometry & Off-Avenue Placement Helpers
--------------------------------------------------------------------------------
local NS_ROAD_LINES = { -630, -450, -270, -90, 0, 90, 270, 450, 630 }
local EW_ROAD_LINES = { -630, -450, -270, -90, 90, 270, 450, 630 }
local ROAD_CLEARANCE_HALF = 23.0 -- Road half-width is 19; 23 keeps structures strictly off asphalt & curbs!

type PlacementCandidate = {
	Pos: Vector3,
	YawDeg: number,
}

local placedCenters: { Vector3 } = {}

local function isClearOfAllRoadways(pos: Vector3, halfSpan: number): boolean
	for _, rx in ipairs(NS_ROAD_LINES) do
		if math.abs(pos.X - rx) < (ROAD_CLEARANCE_HALF + halfSpan) then
			return false
		end
	end
	for _, rz in ipairs(EW_ROAD_LINES) do
		if math.abs(pos.Z - rz) < (ROAD_CLEARANCE_HALF + halfSpan) then
			return false
		end
	end
	return true
end

local function isBoxFreeOfBuildings(cf: CFrame, boxSize: Vector3, zonesFolder: Folder): boolean
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { zonesFolder }
	local vehiclesFolder = Workspace:FindFirstChild("Vehicles")
	if vehiclesFolder then
		table.insert(exclude, vehiclesFolder)
	end
	local trafficFolder = Workspace:FindFirstChild("TrafficVehicles")
	if trafficFolder then
		table.insert(exclude, trafficFolder)
	end
	params.FilterDescendantsInstances = exclude

	-- Query above Y = 1.6 so sidewalks, curbs, snowbanks, and baseplates are ignored
	local checkCF = cf * CFrame.new(0, boxSize.Y * 0.5 + 1.6, 0)
	local parts = Workspace:GetPartBoundsInBox(checkCF, boxSize, params)
	for _, p in ipairs(parts) do
		if p.CanCollide and p.Transparency < 0.95 then
			-- Ignore small street-clutter destructibles; reject solid buildings, shops, landmarks, or towers
			local isSmallProp = CollectionService:HasTag(p, "Destructible")
				and p.Size.Magnitude < 22
				and p:GetAttribute("PropType") ~= "DistrictMegaTower"
			if not isSmallProp then
				return false
			end
		end
	end
	return true
end

local function clearOverlappingSmallClutter(cf: CFrame, boxSize: Vector3, zonesFolder: Folder)
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { zonesFolder }
	local checkCF = cf * CFrame.new(0, boxSize.Y * 0.5 + 1.0, 0)
	local parts = Workspace:GetPartBoundsInBox(checkCF, boxSize, params)
	for _, p in ipairs(parts) do
		if CollectionService:HasTag(p, "Destructible")
			and p.Size.Magnitude < 22
			and p:GetAttribute("PropType") ~= "DistrictMegaTower"
		then
			local model = p:FindFirstAncestorOfClass("Model")
			if model and model.Parent and model.Name ~= "LeoCity" and CollectionService:HasTag(model, "Destructible") then
				model:Destroy()
			elseif p.Parent then
				p:Destroy()
			end
		end
	end
end

local function pickOffAvenuePlacement(
	candidates: { PlacementCandidate },
	footprintSize: Vector3,
	zonesFolder: Folder
): CFrame
	local halfSpan = math.max(footprintSize.X, footprintSize.Z) * 0.5
	for _, cand in ipairs(candidates) do
		local tooClose = false
		for _, prev in ipairs(placedCenters) do
			if (Vector3.new(cand.Pos.X, 0, cand.Pos.Z) - Vector3.new(prev.X, 0, prev.Z)).Magnitude < 72 then
				tooClose = true
				break
			end
		end
		local towersFolder = Workspace:FindFirstChild("LeoCityDistrictTowers")
		if not tooClose and towersFolder then
			for _, t in ipairs(towersFolder:GetChildren()) do
				if t:IsA("Model") then
					local tp = t:GetPivot().Position
					if (Vector3.new(cand.Pos.X, 0, cand.Pos.Z) - Vector3.new(tp.X, 0, tp.Z)).Magnitude < 36 then
						tooClose = true
						break
					end
				end
			end
		end

		if not tooClose and isClearOfAllRoadways(cand.Pos, halfSpan) then
			local cf = CFrame.new(cand.Pos) * CFrame.Angles(0, math.rad(cand.YawDeg), 0)
			if isBoxFreeOfBuildings(cf, footprintSize, zonesFolder) then
				clearOverlappingSmallClutter(cf, footprintSize, zonesFolder)
				table.insert(placedCenters, cand.Pos)
				return cf
			end
		end
	end

	-- Guaranteed off-road fallback if all candidates had dense props
	for _, cand in ipairs(candidates) do
		if isClearOfAllRoadways(cand.Pos, halfSpan) then
			local cf = CFrame.new(cand.Pos) * CFrame.Angles(0, math.rad(cand.YawDeg), 0)
			table.insert(placedCenters, cand.Pos)
			return cf
		end
	end
	local fallback = candidates[1]
	table.insert(placedCenters, fallback.Pos)
	return CFrame.new(fallback.Pos) * CFrame.Angles(0, math.rad(fallback.YawDeg), 0)
end

local function makeAnchoredPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = true
	p.CastShadow = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function makeInvisibleCollider(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Transparency = 1
	p.Anchored = true
	p.CanCollide = true
	p.CanQuery = true
	p.CanTouch = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function findWODMeshTemplate(meshTemplates: Instance?, templateName: string): BasePart?
	if not meshTemplates then
		return nil
	end
	local inst = meshTemplates:FindFirstChild(templateName)
	if inst and inst:IsA("BasePart") then
		return inst
	end
	return nil
end

local function spawnStaticMeshShell(
	template: BasePart,
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame
): BasePart
	local clone = template:Clone()
	clone.Name = name
	clone.Size = size
	clone.CFrame = cf
	clone.Anchored = true
	clone.CanCollide = false
	clone.CanTouch = false
	clone.CanQuery = false
	clone.CastShadow = true
	clone.Parent = parent
	return clone
end

local function attachHeaderSign(
	signBoard: BasePart,
	titleText: string,
	subText: string,
	accentColor: Color3
)
	for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
		local sg = Instance.new("SurfaceGui")
		sg.Name = "ZoneHeaderGui_" .. face.Name
		sg.Face = face
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 36
		sg.LightInfluence = 0.2
		sg.AlwaysOnTop = false
		sg.Parent = signBoard

		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = Color3.fromRGB(18, 22, 30)
		bg.BorderSizePixel = 0
		bg.Parent = sg

		local stroke = Instance.new("UIStroke")
		stroke.Color = accentColor
		stroke.Thickness = 4
		stroke.Parent = bg

		local title = Instance.new("TextLabel")
		title.Size = UDim2.new(0.96, 0, 0.56, 0)
		title.Position = UDim2.new(0.02, 0, 0.06, 0)
		title.BackgroundTransparency = 1
		title.Font = Enum.Font.GothamBlack
		title.Text = titleText
		title.TextColor3 = accentColor
		title.TextScaled = true
		title.Parent = bg

		local sub = Instance.new("TextLabel")
		sub.Size = UDim2.new(0.94, 0, 0.32, 0)
		sub.Position = UDim2.new(0.03, 0, 0.62, 0)
		sub.BackgroundTransparency = 1
		sub.Font = Enum.Font.GothamBold
		sub.Text = subText
		sub.TextColor3 = Color3.fromRGB(238, 242, 248)
		sub.TextScaled = true
		sub.Parent = bg
	end
end

--------------------------------------------------------------------------------
-- 1. PHYSICAL 3D MEGA SHREDDER TOY PIT (+$750 + Fresh Car Respawn, 25s Cooldown)
--------------------------------------------------------------------------------
local rollerLeftPart: BasePart? = nil
local rollerRightPart: BasePart? = nil
local rollerLeftBaseCF: CFrame = CFrame.identity
local rollerRightBaseCF: CFrame = CFrame.identity

local function spawnShredderScrapBurst(originCF: CFrame, carColor: Color3)
	for i = 1, 14 do
		local chunk = Instance.new("Part")
		chunk.Name = "ShredderScrapChunk"
		chunk.Size = Vector3.new(
			1.1 + (i % 3) * 0.45,
			0.55 + (i % 2) * 0.35,
			1.2 + ((i + 1) % 3) * 0.45
		)
		local spreadX = ((i * 37) % 10 - 5) * 0.85
		local spreadZ = ((i * 53) % 8 - 4) * 0.75
		chunk.CFrame = originCF * CFrame.new(spreadX, 2.2 + (i % 3) * 0.6, spreadZ)
		chunk.Color = if i % 3 == 0 then Color3.fromRGB(58, 62, 70) else carColor
		chunk.Material = if i % 3 == 0 then Enum.Material.DiamondPlate else Enum.Material.Metal
		chunk.Anchored = false
		chunk.CanCollide = true
		chunk.CanTouch = false
		chunk.TopSurface = Enum.SurfaceType.Smooth
		chunk.BottomSurface = Enum.SurfaceType.Smooth
		chunk:SetAttribute("WoDDebris", true)
		pcall(function()
			chunk.CollisionGroup = "Debris"
		end)
		chunk.Parent = Workspace

		local vx = ((i * 71) % 24) - 12
		local vy = 24 + (i % 5) * 5
		local vz = 14 + (i % 4) * 4 -- eject forward out toward the ramp apron for visual drama
		chunk.AssemblyLinearVelocity = originCF:VectorToWorldSpace(Vector3.new(vx, vy, vz))
		chunk.AssemblyAngularVelocity = Vector3.new((i % 7) * 4 - 12, (i % 5) * 5 - 10, (i % 6) * 4 - 10)
		Debris:AddItem(chunk, 3.0)
	end
end

local function buildMegaShredderPit(zonesFolder: Folder)
	-- Local coordinates: Front entrance ramp is on +Z (`Z = +12`), facing outward along -LookVector (`+Z`)
	-- Wait: in Roblox CFrame, `CFrame.new(0, 0, +12)` is behind `-LookVector`, so let's place the entry ramp
	-- on `-Z` (`CFrame.new(0, 0, -11)`, which is `+LookVector`!) so `YawDeg = 0` opens North (`-Z`),
	-- `YawDeg = 180` opens South (`+Z`), `YawDeg = -90` opens East (`+X`), `YawDeg = 90` opens West (`-X`)!
	-- Keep HQ Plaza (|X| <= 95, |Z| <= 95) 100% open & uncluttered for the 4 VehicleShowcasePads and HQ Safe Shelter!
	local candidates: { PlacementCandidate } = {
		{ Pos = Vector3.new(-140, 0.38, -52), YawDeg = 0 },   -- Park south corner facing Z=-90 avenue (-Z)
		{ Pos = Vector3.new(140, 0.38, -52), YawDeg = 0 },    -- Bank west-south pocket facing Z=-90 avenue (-Z)
		{ Pos = Vector3.new(-48, 0.38, -138), YawDeg = -90 }, -- Midtown west sidewalk pocket facing Grand Central Ave (+X)
		{ Pos = Vector3.new(48, 0.38, 138), YawDeg = 90 },    -- South avenue off-road pocket facing Grand Central Ave (-X)
	}

	local baseCF = pickOffAvenuePlacement(candidates, Vector3.new(24, 14, 26), zonesFolder)
	Workspace:SetAttribute("MegaShredderPitPos", baseCF.Position)

	local pitModel = Instance.new("Model")
	pitModel.Name = "MegaShredderToyPit"
	pitModel.Parent = zonesFolder

	local darkSteel = Color3.fromRGB(36, 40, 48)
	local gunmetal = Color3.fromRGB(62, 68, 78)
	local hazardAmber = Color3.fromRGB(245, 182, 32)
	local crusherRed = Color3.fromRGB(195, 48, 42)

	-- Base industrial deck
	local deck = makeAnchoredPart(
		pitModel,
		"ShredderBaseDeck",
		Vector3.new(22, 0.8, 22),
		baseCF * CFrame.new(0, 0.4, 1.0),
		darkSteel,
		Enum.Material.Concrete
	)
	pitModel.PrimaryPart = deck

	-- Gentle drivable DiamondPlate entry ramp on the front (-Z) side rising from Y=0 to Y=2.8
	local ramp = Instance.new("WedgePart")
	ramp.Name = "ShredderEntryRamp"
	ramp.Size = Vector3.new(15.5, 2.8, 9.5)
	ramp.CFrame = baseCF * CFrame.new(0, 1.4, -8.5)
	ramp.Color = gunmetal
	ramp.Material = Enum.Material.DiamondPlate
	ramp.Anchored = true
	ramp.CanCollide = true
	ramp.TopSurface = Enum.SurfaceType.Smooth
	ramp.BottomSurface = Enum.SurfaceType.Smooth
	ramp.Parent = pitModel

	-- Flush crusher feed deck connecting ramp crest directly into the rollers so axles never snag
	makeAnchoredPart(
		pitModel,
		"ShredderFeedDeck",
		Vector3.new(15.5, 2.0, 6.2),
		baseCF * CFrame.new(0, 1.8, -0.65),
		gunmetal,
		Enum.Material.DiamondPlate
	)

	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local shredderTemplate = findWODMeshTemplate(meshTemplates, "Arch_IndustrialShredder")
	local jerseyTemplate = findWODMeshTemplate(meshTemplates, "Prop_ConcreteJerseyBarrier")

	if jerseyTemplate then
		-- Smooth invisible inner wheel-guide colliders + 3D tapered Concrete Jersey Barriers (rotated 90 deg Y)
		makeInvisibleCollider(pitModel, "RampGuideLeft", Vector3.new(1.3, 2.2, 9.4), baseCF * CFrame.new(-8.35, 1.8, -8.5))
		makeInvisibleCollider(pitModel, "RampGuideRight", Vector3.new(1.3, 2.2, 9.4), baseCF * CFrame.new(8.35, 1.8, -8.5))

		for segIdx, segOffset in ipairs({
			{ Z = -10.85, Y = 1.35 },
			{ Z = -6.15, Y = 2.05 },
		}) do
			spawnStaticMeshShell(
				jerseyTemplate,
				pitModel,
				"RampJerseyLeft_" .. tostring(segIdx),
				Vector3.new(4.7, 2.2, 1.45),
				baseCF * CFrame.new(-8.45, segOffset.Y, segOffset.Z) * CFrame.Angles(0, math.rad(90), 0)
			)
			spawnStaticMeshShell(
				jerseyTemplate,
				pitModel,
				"RampJerseyRight_" .. tostring(segIdx),
				Vector3.new(4.7, 2.2, 1.45),
				baseCF * CFrame.new(8.45, segOffset.Y, segOffset.Z) * CFrame.Angles(0, math.rad(-90), 0)
			)
		end
	else
		-- Fallback hazard guide rails along the ramp edges
		makeAnchoredPart(pitModel, "RampGuideLeft", Vector3.new(1.2, 1.4, 9.4), baseCF * CFrame.new(-8.3, 1.8, -8.5), hazardAmber, Enum.Material.Metal)
		makeAnchoredPart(pitModel, "RampGuideRight", Vector3.new(1.2, 1.4, 9.4), baseCF * CFrame.new(8.3, 1.8, -8.5), hazardAmber, Enum.Material.Metal)
	end

	local signY = 14.2
	local signZ = -2.8
	if shredderTemplate then
		-- Sculpted 3D Arch_IndustrialShredder (-Z loading mouth faces straight down the -Z entry ramp!)
		spawnStaticMeshShell(
			shredderTemplate,
			pitModel,
			"Arch_IndustrialShredder",
			Vector3.new(20.5, 14.2, 16.0),
			baseCF * CFrame.new(0, 0.8 + 7.1, 3.2)
		)

		-- Invisible side/back safety colliders funneling vehicles cleanly into ShredderTriggerZone
		makeInvisibleCollider(pitModel, "HopperWallLeft", Vector3.new(2.2, 8.6, 14.8), baseCF * CFrame.new(-9.2, 4.7, 3.5))
		makeInvisibleCollider(pitModel, "HopperWallRight", Vector3.new(2.2, 8.6, 14.8), baseCF * CFrame.new(9.2, 4.7, 3.5))
		makeInvisibleCollider(pitModel, "HopperWallBack", Vector3.new(20.6, 9.2, 2.4), baseCF * CFrame.new(0, 5.0, 10.4))

		rollerLeftPart = nil
		rollerRightPart = nil
		signY = 16.2
		signZ = -3.8
	else
		-- Fallback primitive hopper side & back walls
		makeAnchoredPart(pitModel, "HopperWallLeft", Vector3.new(2.2, 7.2, 14.5), baseCF * CFrame.new(-9.4, 4.0, 3.5), darkSteel, Enum.Material.Metal)
		makeAnchoredPart(pitModel, "HopperWallRight", Vector3.new(2.2, 7.2, 14.5), baseCF * CFrame.new(9.4, 4.0, 3.5), darkSteel, Enum.Material.Metal)
		makeAnchoredPart(pitModel, "HopperWallBack", Vector3.new(21.0, 8.2, 2.4), baseCF * CFrame.new(0, 4.5, 10.6), darkSteel, Enum.Material.Metal)

		makeAnchoredPart(pitModel, "HazardTrimLeft", Vector3.new(2.35, 0.9, 14.6), baseCF * CFrame.new(-9.4, 6.8, 3.5), hazardAmber, Enum.Material.Metal)
		makeAnchoredPart(pitModel, "HazardTrimRight", Vector3.new(2.35, 0.9, 14.6), baseCF * CFrame.new(9.4, 6.8, 3.5), hazardAmber, Enum.Material.Metal)

		makeAnchoredPart(pitModel, "GantryPillarL", Vector3.new(1.8, 13.5, 1.8), baseCF * CFrame.new(-9.4, 7.1, -2.8), gunmetal, Enum.Material.Metal)
		makeAnchoredPart(pitModel, "GantryPillarR", Vector3.new(1.8, 13.5, 1.8), baseCF * CFrame.new(9.4, 7.1, -2.8), gunmetal, Enum.Material.Metal)

		rollerLeftBaseCF = baseCF * CFrame.new(0, 2.9, 2.2)
		rollerRightBaseCF = baseCF * CFrame.new(0, 2.9, 6.4)

		local r1 = makeAnchoredPart(pitModel, "CrusherRollerFront", Vector3.new(16.2, 3.4, 3.4), rollerLeftBaseCF, crusherRed, Enum.Material.DiamondPlate)
		r1.Shape = Enum.PartType.Cylinder
		r1.CanCollide = false
		rollerLeftPart = r1

		local r2 = makeAnchoredPart(pitModel, "CrusherRollerRear", Vector3.new(16.2, 3.6, 3.6), rollerRightBaseCF, gunmetal, Enum.Material.DiamondPlate)
		r2.Shape = Enum.PartType.Cylinder
		r2.CanCollide = false
		rollerRightPart = r2
	end

	local signBoard = makeAnchoredPart(
		pitModel,
		"ShredderHeaderSign",
		Vector3.new(20.4, 3.4, 1.3),
		baseCF * CFrame.new(0, signY, signZ),
		darkSteel,
		Enum.Material.Metal
	)
	signBoard.CanCollide = false
	attachHeaderSign(
		signBoard,
		"ALIEN SCRAP CRUSHER",
		string.format("CRUSH CAR -> +$%d & FRESH RIDE!", SHREDDER_REWARD_CASH),
		hazardAmber
	)

	-- Warm industrial work light + spark emitter inside the crusher jaws
	local emitterHost = makeAnchoredPart(
		pitModel,
		"ShredderFXEmitter",
		Vector3.new(2, 1, 2),
		baseCF * CFrame.new(0, 3.6, 4.2),
		darkSteel,
		Enum.Material.Metal
	)
	emitterHost.Transparency = 1
	emitterHost.CanCollide = false

	local workLight = Instance.new("PointLight")
	workLight.Color = Color3.fromRGB(255, 175, 65)
	workLight.Brightness = 1.8
	workLight.Range = 22
	workLight.Shadows = false
	workLight.Parent = emitterHost

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "CrunchSparks"
	sparks.Enabled = false
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 225, 110), Color3.fromRGB(255, 115, 30))
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	sparks.Lifetime = NumberRange.new(0.35, 0.75)
	sparks.Speed = NumberRange.new(22, 46)
	sparks.SpreadAngle = Vector2.new(75, 75)
	sparks.Acceleration = Vector3.new(0, -45, 0)
	sparks.Parent = emitterHost

	-- Inner trigger volume inside the crusher hopper
	local trigger = makeAnchoredPart(
		pitModel,
		"ShredderTriggerZone",
		Vector3.new(15.2, 6.5, 9.5),
		baseCF * CFrame.new(0, 4.2, 4.0),
		hazardAmber,
		Enum.Material.SmoothPlastic
	)
	trigger.Transparency = 1
	trigger.CanCollide = false
	trigger.CanQuery = false
	trigger.CanTouch = true

	-- Safe exit CFrame out in front of the entry ramp facing clear space (`-Z` in baseCF)
	local safeExitPos = (baseCF * CFrame.new(0, 3.2, -18.5)).Position
	local safeExitLook = (baseCF * CFrame.new(0, 3.2, -28.5)).Position
	local safeExitCF = CFrame.lookAt(safeExitPos, safeExitLook)

	trigger.Touched:Connect(function(hit: BasePart)
		local veh, driver = findVehicleAndDriver(hit)
		if not veh or not driver then
			return
		end
		local uid = driver.UserId
		if shreddingLock[uid] then
			return
		end

		local now = os.clock()
		local readyAt = shredderCooldownUntil[uid] or 0
		if now < readyAt then
			shreddingLock[uid] = true
			-- Safely eject vehicle out onto the exit apron so it never gets wedged on cooldown
			for _, desc in ipairs(veh:GetDescendants()) do
				if desc:IsA("BasePart") then
					desc.AssemblyLinearVelocity = Vector3.zero
					desc.AssemblyAngularVelocity = Vector3.zero
				end
			end
			veh:PivotTo(safeExitCF)
			task.delay(0.6, function()
				shreddingLock[uid] = false
			end)

			local rem = math.max(1, math.ceil(readyAt - now))
			if now >= (shredderNotifyUntil[uid] or 0) then
				shredderNotifyUntil[uid] = now + 1.8
				NotificationRemote:FireClient(driver, {
					Title = "COOLDOWN " .. tostring(rem) .. "s",
					Message = "SHREDDER READY IN " .. tostring(rem) .. "s",
					Category = "Zone",
					Duration = 1.8,
				})
			end
			return
		end

		-- Activate shredder spectacle!
		shreddingLock[uid] = true
		shredderCooldownUntil[uid] = now + SHREDDER_COOLDOWN_SEC
		driver:SetAttribute("ShredderCooldownRemaining", SHREDDER_COOLDOWN_SEC)

		local carColor = sampleVehicleColor(veh)
		sparks:Emit(48)
		local shredOriginCF = baseCF * CFrame.new(0, 2.5, 3.0)
		spawnShredderScrapBurst(shredOriginCF, carColor)

		local crunchSound = Instance.new("Sound")
		crunchSound.Name = "ShredderCrunchSFX"
		crunchSound.SoundId = "rbxasset://sounds/metal.ogg"
		crunchSound.Volume = 0.9
		crunchSound.PlaybackSpeed = 0.76
		crunchSound.RollOffMaxDistance = 160
		crunchSound.Parent = emitterHost
		crunchSound:Play()
		Debris:AddItem(crunchSound, 2.5)

		-- Award +$450 shredder bonus + fountain of 11 physical flying 3D Gold Coins!
		awardZoneCash(driver, SHREDDER_REWARD_CASH, "MegaShredderPit")
		SpawnCoinBurstFXRemote:FireClient(driver, shredOriginCF.Position, 11, SHREDDER_REWARD_CASH, true)
		StyleCalloutRemote:FireClient(driver, {
			Callout = string.format("SHREDDED! +$%d!", SHREDDER_REWARD_CASH),
			Multiplier = 2,
			IsOverdrive = true,
			IsCritical = true,
			CashAwarded = SHREDDER_REWARD_CASH,
			Position = shredOriginCF.Position,
		})

		-- Unseat cleanly, destroy shredded hull, and hot-spawn a brand-new car at the exit apron
		local char = driver.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.Sit = false
		end

		local spawnVehEvent = ServerStorage:FindFirstChild("SpawnPlayerVehicleEvent")
		if spawnVehEvent and spawnVehEvent:IsA("BindableEvent") then
			if veh.Parent then
				veh:Destroy()
			end
			task.delay(0.18, function()
				if driver.Parent then
					spawnVehEvent:Fire(driver, nil, safeExitCF, true)
				end
				task.delay(0.9, function()
					shreddingLock[uid] = false
				end)
			end)
		else
			-- Fallback if VehicleService Bindable is absent: heal & move existing car to exit apron
			for _, desc in ipairs(veh:GetDescendants()) do
				if desc:IsA("BasePart") then
					desc.AssemblyLinearVelocity = Vector3.zero
					desc.AssemblyAngularVelocity = Vector3.zero
				end
			end
			local maxHp = tonumber(veh:GetAttribute("MaxHealth")) or 100
			veh:SetAttribute("Health", maxHp)
			veh:PivotTo(safeExitCF)
			task.delay(0.9, function()
				shreddingLock[uid] = false
			end)
		end
	end)
end

--------------------------------------------------------------------------------
-- 2. OFF-AVENUE BREAKABLE TIERED COURTYARDS (Tier 2 Gold Bank & Tier 4 Diamond Vault)
--------------------------------------------------------------------------------
type CourtyardSpec = {
	ModelName: string,
	WorkspaceAttr: string,
	HeaderTitle: string,
	HeaderSubtitle: string,
	GatePropType: string,
	LootPropType: string,
	RequiredTier: number,
	GateCash: number,
	GateChaos: number,
	LootCash: number,
	LootChaos: number,
	WallColor: Color3,
	WallMaterial: Enum.Material,
	TrimColor: Color3,
	BarColor: Color3,
	CoreColor: Color3,
	Candidates: { PlacementCandidate },
}

local function buildBreakableGateModel(parent: Instance, baseCF: CFrame, spec: CourtyardSpec): Model
	local gate = Instance.new("Model")
	gate.Name = spec.GatePropType

	local gateCenterCF = baseCF * CFrame.new(0, 0, -11.4)
	-- Solid collision frame bar across the entrance so vehicle bumpers reliably trigger .Touched
	local mainBeam = makeAnchoredPart(
		gate,
		"GateMainCrossBeam",
		Vector3.new(15.6, 2.4, 1.4),
		gateCenterCF * CFrame.new(0, 3.0, 0),
		spec.BarColor,
		Enum.Material.Metal
	)
	gate.PrimaryPart = mainBeam

	makeAnchoredPart(
		gate,
		"GateUpperCrossBeam",
		Vector3.new(15.6, 1.2, 1.1),
		gateCenterCF * CFrame.new(0, 6.4, 0),
		spec.TrimColor,
		Enum.Material.Metal
	)

	-- Vertical security vault bars
	for i = -3, 3 do
		makeAnchoredPart(
			gate,
			"GateSecurityBar_" .. tostring(i + 4),
			Vector3.new(0.85, 7.2, 0.85),
			gateCenterCF * CFrame.new(i * 2.1, 4.0, 0),
			if i % 2 == 0 then spec.TrimColor else spec.BarColor,
			Enum.Material.Metal
		)
	end

	-- Color-coded wordless Tier Lock Crest Badge matching GameConfig.SmashTierVisuals (Blue=T2, Orange=T4)!
	local tierBadgeColor = if spec.RequiredTier == 2
		then Color3.fromRGB(45, 135, 255)
		elseif spec.RequiredTier == 3 then Color3.fromRGB(255, 205, 40)
		elseif spec.RequiredTier == 4 then Color3.fromRGB(255, 125, 30)
		else Color3.fromRGB(170, 70, 255)

	local crest = makeAnchoredPart(
		gate,
		"GateLockCrest",
		Vector3.new(4.2, 3.2, 1.7),
		gateCenterCF * CFrame.new(0, 3.8, 0),
		Color3.fromRGB(18, 22, 30),
		Enum.Material.Metal
	)
	attachHeaderSign(
		crest,
		"LOCKED",
		string.format("T%d", spec.RequiredTier),
		tierBadgeColor
	)

	gate:SetAttribute("PropType", spec.GatePropType)
	gate:SetAttribute("DestructibleType", spec.GatePropType)
	gate:SetAttribute("IsDestructible", true)
	gate:SetAttribute("RequiredTier", spec.RequiredTier)
	gate:SetAttribute("ForceRequiredTier", true)
	gate:SetAttribute("BreakThreshold", if spec.RequiredTier >= 4 then 5 else 4)
	gate:SetAttribute("CashValue", spec.GateCash)
	gate:SetAttribute("CashReward", spec.GateCash)
	gate:SetAttribute("ChaosPoints", spec.GateChaos)
	gate.Parent = parent
	CollectionService:AddTag(gate, "Destructible")
	return gate
end

local function buildCourtyardLootTarget(
	parent: Instance,
	targetCF: CFrame,
	index: number,
	spec: CourtyardSpec
): Model
	local target = Instance.new("Model")
	target.Name = string.format("%s_%d", spec.LootPropType, index)

	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local safeTemplate = findWODMeshTemplate(meshTemplates, "Prop_BankVaultSafe")
	local podTemplate = findWODMeshTemplate(meshTemplates, "Vex_TaxVaultPod")
	local chosenTemplate: BasePart? = if index % 2 == 0
		then (safeTemplate or podTemplate)
		else (podTemplate or safeTemplate)

	local body = makeAnchoredPart(
		target,
		"VaultTargetCore",
		Vector3.new(4.4, 4.8, 4.4),
		targetCF * CFrame.new(0, 2.4, 0),
		spec.BarColor,
		Enum.Material.Metal
	)
	target.PrimaryPart = body

	if chosenTemplate then
		-- Invisible anchored collision PrimaryPart + welded sculpted 3D safe/pod shell!
		body.Transparency = 1
		body.CastShadow = false

		local useBankSafe = (chosenTemplate == safeTemplate)
		local meshSize = if useBankSafe then Vector3.new(4.8, 5.0, 4.8) else Vector3.new(4.6, 5.2, 4.6)
		local meshCenterY = meshSize.Y * 0.5

		local visualMesh = chosenTemplate:Clone()
		visualMesh.Name = if useBankSafe then "Prop_BankVaultSafe" else "Vex_TaxVaultPod"
		visualMesh.Size = meshSize
		visualMesh.CFrame = targetCF * CFrame.new(0, meshCenterY, 0)
		visualMesh.Anchored = false
		visualMesh.CanCollide = false
		visualMesh.CastShadow = true
		visualMesh.Parent = target

		local weld = Instance.new("WeldConstraint")
		weld.Name = "VaultMeshWeld"
		weld.Part0 = body
		weld.Part1 = visualMesh
		weld.Parent = visualMesh
	else
		-- Fallback bullion / diamond core trim bands
		makeAnchoredPart(
			target,
			"BullionFrontPlate",
			Vector3.new(3.4, 3.4, 0.45),
			targetCF * CFrame.new(0, 2.4, -1.85),
			spec.CoreColor,
			if spec.RequiredTier >= 4 then Enum.Material.Glass else Enum.Material.Metal
		)
		makeAnchoredPart(
			target,
			"VaultCapTrim",
			Vector3.new(4.5, 0.55, 4.1),
			targetCF * CFrame.new(0, 4.75, 0),
			spec.TrimColor,
			Enum.Material.Metal
		)
	end

	local glow = Instance.new("PointLight")
	glow.Color = spec.TrimColor
	glow.Brightness = 1.2
	glow.Range = 11
	glow.Shadows = false
	glow.Parent = body

	target:SetAttribute("PropType", spec.LootPropType)
	target:SetAttribute("DestructibleType", spec.LootPropType)
	target:SetAttribute("IsDestructible", true)
	target:SetAttribute("RequiredTier", spec.RequiredTier)
	target:SetAttribute("ForceRequiredTier", true)
	target:SetAttribute("BreakThreshold", if spec.RequiredTier >= 4 then 4 else 3)
	target:SetAttribute("CashValue", spec.LootCash)
	target:SetAttribute("CashReward", spec.LootCash)
	target:SetAttribute("ChaosPoints", spec.LootChaos)
	target.Parent = parent
	CollectionService:AddTag(target, "Destructible")
	return target
end

local function buildTieredCourtyard(zonesFolder: Folder, spec: CourtyardSpec)
	local baseCF = pickOffAvenuePlacement(spec.Candidates, Vector3.new(28, 15, 26), zonesFolder)
	Workspace:SetAttribute(spec.WorkspaceAttr, baseCF.Position)

	local courtyard = Instance.new("Model")
	courtyard.Name = spec.ModelName
	courtyard.Parent = zonesFolder

	-- Courtyard stone/steel floor pad
	local pad = makeAnchoredPart(
		courtyard,
		"CourtyardFloorPad",
		Vector3.new(26, 0.6, 24),
		baseCF * CFrame.new(0, 0.3, 0),
		spec.WallColor,
		spec.WallMaterial
	)
	courtyard.PrimaryPart = pad

	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local trussPortalTemplate = findWODMeshTemplate(meshTemplates, "Arch_HighwayTrussPortal")
	local jerseyTemplate = findWODMeshTemplate(meshTemplates, "Prop_ConcreteJerseyBarrier")

	if trussPortalTemplate and jerseyTemplate then
		-- Invisible smooth perimeter collision walls keeping loot protected behind the breakable entrance gate
		makeInvisibleCollider(courtyard, "WallLeft", Vector3.new(2.0, 5.2, 24.0), baseCF * CFrame.new(-12.0, 2.9, 0))
		makeInvisibleCollider(courtyard, "WallRight", Vector3.new(2.0, 5.2, 24.0), baseCF * CFrame.new(12.0, 2.9, 0))
		makeInvisibleCollider(courtyard, "WallBack", Vector3.new(26.0, 5.8, 2.0), baseCF * CFrame.new(0, 3.2, 11.0))
		makeInvisibleCollider(courtyard, "SideWingLeft", Vector3.new(4.4, 5.2, 2.0), baseCF * CFrame.new(-10.3, 2.9, -11.2))
		makeInvisibleCollider(courtyard, "SideWingRight", Vector3.new(4.4, 5.2, 2.0), baseCF * CFrame.new(10.3, 2.9, -11.2))

		-- Curved 3D Steel Truss Portal Archway over the courtyard entrance
		spawnStaticMeshShell(
			trussPortalTemplate,
			courtyard,
			"Arch_HighwayTrussPortal",
			Vector3.new(25.5, 15.8, 2.8),
			baseCF * CFrame.new(0, 0.6 + 7.9, -11.2)
		)

		-- 3D Concrete Jersey Barrier perimeter walls (Left, Right, Back, and Entrance Side Wings)
		for segIdx, spanOff in ipairs({ -8.25, -2.75, 2.75, 8.25 }) do
			spawnStaticMeshShell(
				jerseyTemplate,
				courtyard,
				"PerimeterBarrierLeft_" .. tostring(segIdx),
				Vector3.new(5.4, 3.1, 1.9),
				baseCF * CFrame.new(-12.0, 2.15, spanOff) * CFrame.Angles(0, math.rad(90), 0)
			)
			spawnStaticMeshShell(
				jerseyTemplate,
				courtyard,
				"PerimeterBarrierRight_" .. tostring(segIdx),
				Vector3.new(5.4, 3.1, 1.9),
				baseCF * CFrame.new(12.0, 2.15, spanOff) * CFrame.Angles(0, math.rad(-90), 0)
			)
			spawnStaticMeshShell(
				jerseyTemplate,
				courtyard,
				"PerimeterBarrierBack_" .. tostring(segIdx),
				Vector3.new(5.4, 3.1, 1.9),
				baseCF * CFrame.new(spanOff, 2.15, 11.0)
			)
		end

		spawnStaticMeshShell(
			jerseyTemplate,
			courtyard,
			"EntranceWingBarrierLeft",
			Vector3.new(4.6, 3.1, 1.9),
			baseCF * CFrame.new(-10.3, 2.15, -11.2)
		)
		spawnStaticMeshShell(
			jerseyTemplate,
			courtyard,
			"EntranceWingBarrierRight",
			Vector3.new(4.6, 3.1, 1.9),
			baseCF * CFrame.new(10.3, 2.15, -11.2)
		)
	else
		-- Fallback 3 Perimeter walls (Left, Right, Back) + front entrance pillars
		makeAnchoredPart(courtyard, "WallLeft", Vector3.new(2.0, 5.2, 24.0), baseCF * CFrame.new(-12.0, 2.9, 0), spec.WallColor, spec.WallMaterial)
		makeAnchoredPart(courtyard, "WallRight", Vector3.new(2.0, 5.2, 24.0), baseCF * CFrame.new(12.0, 2.9, 0), spec.WallColor, spec.WallMaterial)
		makeAnchoredPart(courtyard, "WallBack", Vector3.new(26.0, 5.8, 2.0), baseCF * CFrame.new(0, 3.2, 11.0), spec.WallColor, spec.WallMaterial)

		makeAnchoredPart(courtyard, "TrimLeft", Vector3.new(2.2, 0.55, 24.2), baseCF * CFrame.new(-12.0, 5.65, 0), spec.TrimColor, Enum.Material.Metal)
		makeAnchoredPart(courtyard, "TrimRight", Vector3.new(2.2, 0.55, 24.2), baseCF * CFrame.new(12.0, 5.65, 0), spec.TrimColor, Enum.Material.Metal)
		makeAnchoredPart(courtyard, "TrimBack", Vector3.new(26.2, 0.55, 2.2), baseCF * CFrame.new(0, 6.25, 11.0), spec.TrimColor, Enum.Material.Metal)

		makeAnchoredPart(courtyard, "ArchPillarLeft", Vector3.new(2.6, 13.6, 2.6), baseCF * CFrame.new(-9.5, 7.1, -11.2), spec.WallColor, spec.WallMaterial)
		makeAnchoredPart(courtyard, "ArchPillarRight", Vector3.new(2.6, 13.6, 2.6), baseCF * CFrame.new(9.5, 7.1, -11.2), spec.WallColor, spec.WallMaterial)
		makeAnchoredPart(courtyard, "SideWingLeft", Vector3.new(3.2, 5.2, 2.0), baseCF * CFrame.new(-10.8, 2.9, -11.2), spec.WallColor, spec.WallMaterial)
		makeAnchoredPart(courtyard, "SideWingRight", Vector3.new(3.2, 5.2, 2.0), baseCF * CFrame.new(10.8, 2.9, -11.2), spec.WallColor, spec.WallMaterial)
	end

	local signBoard = makeAnchoredPart(
		courtyard,
		"CourtyardHeaderArch",
		Vector3.new(20.6, 3.4, 3.05),
		baseCF * CFrame.new(0, 14.8, -11.2),
		Color3.fromRGB(20, 24, 32),
		Enum.Material.Metal
	)
	signBoard.CanCollide = false
	attachHeaderSign(signBoard, spec.HeaderTitle, spec.HeaderSubtitle, spec.TrimColor)

	-- Breakable Tiered Security Gate across the entrance
	buildBreakableGateModel(courtyard, baseCF, spec)

	-- 6 High-Value Destructible Vault Targets stocked neatly inside the courtyard (2 rows x 3 columns)
	local lootOffsets: { Vector3 } = {
		Vector3.new(-6.6, 0.5, -2.2),
		Vector3.new(0.0, 0.5, -2.2),
		Vector3.new(6.6, 0.5, -2.2),
		Vector3.new(-6.6, 0.5, 5.6),
		Vector3.new(0.0, 0.5, 5.6),
		Vector3.new(6.6, 0.5, 5.6),
	}
	for idx, rel in ipairs(lootOffsets) do
		buildCourtyardLootTarget(courtyard, baseCF * CFrame.new(rel), idx, spec)
	end
end

--------------------------------------------------------------------------------
-- 3. 5 BLUE SAFE SHELTER ENERGY DOMES & 4-PLAYER HQ DEFENDER LOBBY BOOTHS
--------------------------------------------------------------------------------
type ShelterRuntimeRecord = {
	Id: string,
	Name: string,
	Center: Vector3,
	GroundY: number,
	Radius: number,
	IsMainLobby: boolean,
}

type SpinningBoothPropPart = {
	Part: BasePart,
	RelOffset: CFrame,
}

type SpinningBoothWeapon = {
	Parts: { SpinningBoothPropPart },
	BaseCF: CFrame,
	PhaseOffset: number,
	TiltZRad: number,
}

type CheeringShelterCitizen = {
	Rig: any,
	PhaseOffset: number,
	BaseRootCF: CFrame,
	ActionMode: string,
}

type FlickeringCrashLight = {
	Light: PointLight,
	BaseBrightness: number,
	PhaseOffset: number,
}

local activeShelters: { ShelterRuntimeRecord } = {}
local spinningBoothWeapons: { SpinningBoothWeapon } = {}
local cheeringShelterCitizens: { CheeringShelterCitizen } = {}
local flickeringCrashLights: { FlickeringCrashLight } = {}
local shelterCheerBoostUntil = 0.0
local lastObservedAlienWave = tonumber(Workspace:GetAttribute("ActiveAlienWave")) or 1

type ShopBoothPadRecord = {
	Id: string,
	ModalTarget: string,
	Header: string,
	PadCenter: Vector3,
	GroundY: number,
	NeonRing: BasePart,
	AccentColor: Color3,
}

type SquadReadyCircleVisual = {
	Ring: BasePart,
	BadgeLabel: TextLabel,
}

type SquadSignVisualPair = {
	TitleLabel: TextLabel,
	StatusLabel: TextLabel,
	StatusBg: Frame,
	BorderStroke: UIStroke,
}

type SquadMatchmakingBoothRuntime = {
	BoothIndex: number,
	ModelName: string,
	SquadTitle: string,
	Center: Vector3,
	GroundY: number,
	BaseAccent: Color3,
	SignVisuals: { SquadSignVisualPair },
	ReadyCircles: { SquadReadyCircleVisual },
	PerimeterStrips: { BasePart },
	ApproachChevrons: { { BasePart } },
	PortalEnergyField: BasePart?,
	JoinRing: BasePart,
	DeployPrompt: ProximityPrompt,
	Occupants: { Player },
	State: string,
	HostUserId: number,
	MaxPlayers: number,
	ConfiguringElapsed: number,
	CountdownRemaining: number,
	LastCount: number,
	FullFlashUntil: number,
}

local activeShopBoothPads: { ShopBoothPadRecord } = {}
local skyShopBoothPads: { ShopBoothPadRecord } = {}
local skySpinningBoothItems: { SpinningBoothWeapon } = {}
local skyHoloThreatSpinParts: { SpinningBoothPropPart } = {}
local skyHoloThreatBaseCF: CFrame = CFrame.new(0, 325.85, 434.0)
local skyFloorGuidePulseParts: { BasePart } = {}
local activeSquadBooths: { SquadMatchmakingBoothRuntime } = {}
local playerActiveShopPad: { [number]: string } = {}
local fullBoothNotifyUntil: { [number]: number } = {}
local leaveBoothGraceUntil: { [number]: number } = {}
local clientEnteredBoothHoldUntil: { [number]: number } = {}
local returnLobbyCooldownUntil: { [number]: number } = {}
local nextSquadIdCounter = 0
local deploySquadBoothRef: ((boothIndex: number) -> ())? = nil
local removePlayerFromAllSquadBoothsRef: ((player: Player) -> ())? = nil
local triggerImmediateBoothEvalRef: (() -> ())? = nil

local SHELTER_CYAN = Color3.fromRGB(96, 138, 176)
local SHELTER_SLATE = Color3.fromRGB(34, 42, 54)
local SQUAD_EMERALD = Color3.fromRGB(16, 185, 129)
local SQUAD_GOLD = Color3.fromRGB(245, 158, 11)
local SQUAD_OPEN_SLATE = Color3.fromRGB(42, 52, 70)

local function sampleShelterGroundY(x: number, z: number, sheltersFolder: Folder, fallbackY: number): number
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	local excludes: { Instance } = { sheltersFolder }
	for _, folderName in ipairs({ "Vehicles", "PlayerVehicles", "LeoCityAI", "LeoCityMissions", "LeoCityEnemyPatrols" }) do
		local f = Workspace:FindFirstChild(folderName)
		if f then
			table.insert(excludes, f)
		end
	end
	local leoCity = Workspace:FindFirstChild("LeoCity")
	if leoCity then
		for _, subName in ipairs({ "DestructibleProps", "InteractiveZones", "TrafficLights" }) do
			local sub = leoCity:FindFirstChild(subName)
			if sub then
				table.insert(excludes, sub)
			end
		end
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			table.insert(excludes, plr.Character)
		end
	end
	rp.FilterDescendantsInstances = excludes
	rp.IgnoreWater = true

	local hit = Workspace:Raycast(Vector3.new(x, 45, z), Vector3.new(0, -65, 0), rp)
	if hit and hit.Position.Y >= -1.0 and hit.Position.Y <= 8.0 then
		return hit.Position.Y
	end
	return fallbackY
end

local function attachCrispShelterSign(signBoard: BasePart, headerText: string, accentColor: Color3)
	for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
		local sg = Instance.new("SurfaceGui")
		sg.Name = "ShelterHeaderGui_" .. face.Name
		sg.Face = face
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 36
		sg.MaxDistance = 165
		sg.LightInfluence = 0
		sg.AlwaysOnTop = false
		sg.Parent = signBoard

		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = Color3.fromRGB(14, 20, 30)
		bg.BackgroundTransparency = 0.08
		bg.BorderSizePixel = 0
		bg.Parent = sg

		local stroke = Instance.new("UIStroke")
		stroke.Color = accentColor
		stroke.Thickness = 3
		stroke.Parent = bg

		local lbl = Instance.new("TextLabel")
		lbl.Name = "TitleLabel"
		lbl.Size = UDim2.fromScale(0.92, 0.78)
		lbl.Position = UDim2.fromScale(0.04, 0.11)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.GothamBlack
		lbl.Text = headerText
		lbl.TextColor3 = accentColor
		lbl.TextScaled = true
		lbl.TextStrokeTransparency = 0.2
		lbl.Parent = bg
	end
end

local function attachMilitaryStencilPlaca(signBoard: BasePart, stencilHeader: string, subCode: string, accentColor: Color3)
	for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
		local sg = Instance.new("SurfaceGui")
		sg.Name = "FOBStencilPlacaGui_" .. face.Name
		sg.Face = face
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 44
		sg.MaxDistance = 175
		sg.LightInfluence = 0
		sg.AlwaysOnTop = false
		sg.Parent = signBoard

		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = Color3.fromRGB(10, 15, 24)
		bg.BackgroundTransparency = 0.02
		bg.BorderSizePixel = 0
		bg.Parent = sg

		local stroke = Instance.new("UIStroke")
		stroke.Color = accentColor
		stroke.Thickness = 4
		stroke.Parent = bg

		local topBar = Instance.new("Frame")
		topBar.Size = UDim2.fromScale(1, 0.10)
		topBar.Position = UDim2.fromScale(0, 0)
		topBar.BackgroundColor3 = accentColor
		topBar.BorderSizePixel = 0
		topBar.Parent = bg

		local titleLbl = Instance.new("TextLabel")
		titleLbl.Name = "TitleLabel"
		titleLbl.Size = UDim2.fromScale(0.94, 0.52)
		titleLbl.Position = UDim2.fromScale(0.03, 0.12)
		titleLbl.BackgroundTransparency = 1
		titleLbl.Font = Enum.Font.GothamBlack
		titleLbl.Text = stencilHeader
		titleLbl.TextColor3 = Color3.fromRGB(250, 252, 255)
		titleLbl.TextScaled = true
		titleLbl.TextStrokeColor3 = Color3.fromRGB(6, 10, 16)
		titleLbl.TextStrokeTransparency = 0.10
		titleLbl.Parent = bg

		local subPill = Instance.new("Frame")
		subPill.Name = "ActionHintPill"
		subPill.Size = UDim2.fromScale(0.92, 0.28)
		subPill.Position = UDim2.fromScale(0.04, 0.66)
		subPill.BackgroundColor3 = accentColor
		subPill.BorderSizePixel = 0
		subPill.Parent = bg
		local subCorner = Instance.new("UICorner")
		subCorner.CornerRadius = UDim.new(0.28, 0)
		subCorner.Parent = subPill

		local subLbl = Instance.new("TextLabel")
		subLbl.Name = "StencilSubLabel"
		subLbl.Size = UDim2.fromScale(0.94, 0.86)
		subLbl.Position = UDim2.fromScale(0.03, 0.07)
		subLbl.BackgroundTransparency = 1
		subLbl.Font = Enum.Font.GothamBlack
		subLbl.Text = subCode
		subLbl.TextColor3 = Color3.fromRGB(10, 14, 20)
		subLbl.TextScaled = true
		subLbl.Parent = subPill
	end
end

local function buildHQDefenderLobbyBooths(hqModel: Model, sheltersFolder: Folder, meshTemplates: Instance?)
	local rawBooths = if type(GameConfig) == "table" and type(GameConfig.LobbyBooths) == "table"
		then GameConfig.LobbyBooths
		else {}
	local fpsRifleTemplate = findWODMeshTemplate(meshTemplates, "Weapon_FPSAssaultRifle")
	local fpsShotgunTemplate = findWODMeshTemplate(meshTemplates, "Weapon_FPSPlasmaShotgun")
	local railgunTemplate = findWODMeshTemplate(meshTemplates, "Weapon_TeslaRailgun")
	local plasmaTemplate = findWODMeshTemplate(meshTemplates, "Weapon_HeavyPlasmaCannon")
	local pulseTemplate = findWODMeshTemplate(meshTemplates, "Weapon_PulseRifle")
	local blasterTemplate = findWODMeshTemplate(meshTemplates, "Weapon_StarterBlaster")
	local supercarTemplate = findWODMeshTemplate(meshTemplates, "CarBody_Supercar")
	local hoverExoticTemplate = findWODMeshTemplate(meshTemplates, "CarBody_CyberHoverInterceptor")
	local energyCoreTemplate = findWODMeshTemplate(meshTemplates, "Alien_EnergyCorePickup")
	local domeGenTemplate = findWODMeshTemplate(meshTemplates, "Shelter_DomeGenerator")
	local armoryBoothTemplate = findWODMeshTemplate(meshTemplates, "Shelter_ArmoryBooth")
	local sandbagBunkerTemplate = findWODMeshTemplate(meshTemplates, "Prop_MilitarySandbagBunker")

	-- Aligned strictly at |X| >= 21.5 on the wide West (X = -25.8) and East (X = +25.8) sidewalks facing X = 0,
	-- keeping Check 35's |X| <= 16, Z in [5, 32] central corridor (and entire |X| <= 19 roadway) 100% unobstructed!
	local CANONICAL_BOOTH_COORDS: { [string]: Vector3 } = {
		Weapons = Vector3.new(-25.8, 0, 12.8),
		Upgrades = Vector3.new(-25.8, 0, 24.6),
		Vehicles = Vector3.new(25.8, 0, 12.8),
		VIP = Vector3.new(25.8, 0, 24.6),
	}

	local SHOP_SIGN_SPECS: { [string]: { Header: string, Sub: string, PromptAction: string, Accent: Color3 } } = {
		Weapons = {
			Header = "WEAPONS",
			Sub = "STEP ON PAD TO OPEN",
			PromptAction = "OPEN WEAPONS",
			Accent = Color3.fromRGB(245, 158, 11),
		},
		Upgrades = {
			Header = "UPGRADES & ARMOR",
			Sub = "STEP ON PAD TO OPEN",
			PromptAction = "OPEN UPGRADES & ARMOR",
			Accent = Color3.fromRGB(245, 158, 11),
		},
		Vehicles = {
			Header = "VEHICLES",
			Sub = "STEP ON PAD TO OPEN",
			PromptAction = "OPEN VEHICLES",
			Accent = Color3.fromRGB(245, 158, 11),
		},
		VIP = {
			Header = "VIP STORE",
			Sub = "STEP ON PAD TO OPEN",
			PromptAction = "OPEN VIP STORE",
			Accent = Color3.fromRGB(245, 158, 11),
		},
	}

	local deckGunmetal = Color3.fromRGB(92, 100, 114)
	local trussTitanium = Color3.fromRGB(106, 116, 130)
	local slateOliveCanopy = Color3.fromRGB(76, 88, 72)
	local oliveArmorConsole = Color3.fromRGB(66, 78, 64)
	local oliveAmmoCase = Color3.fromRGB(84, 96, 70)
	local brushedCounterSteel = Color3.fromRGB(122, 132, 144)
	local hazardYellow = Color3.fromRGB(242, 186, 34)
	local hazardCharcoal = Color3.fromRGB(36, 40, 48)
	local sandbagTan = Color3.fromRGB(168, 150, 116)

	for idx, booth in ipairs(rawBooths) do
		local modalTarget = tostring(booth.ModalTarget or "Weapons")
		local rawOff: Vector3 = CANONICAL_BOOTH_COORDS[modalTarget] or Vector3.new(-25.8, 0, 12.8)
		local bx = rawOff.X
		local bz = rawOff.Z
		local groundY = sampleShelterGroundY(bx, bz, sheltersFolder, 0.40)
		-- Local +Z is the FOB command bay front; +90 deg faces +X (toward X = 0), -90 deg faces -X (toward X = 0)
		local yawDeg = if bx < 0 then 90 else -90
		local boothTitle = tostring(booth.Title or "ARMORY")
		local shopSpec = SHOP_SIGN_SPECS[modalTarget]
		local accent: Color3 = if shopSpec then shopSpec.Accent else (booth.AccentColor or SHELTER_CYAN)
		local stencilSpec = if shopSpec
			then { Header = shopSpec.Header, Sub = shopSpec.Sub, PromptAction = shopSpec.PromptAction }
			else {
				Header = string.upper(boothTitle) .. " SHOP",
				Sub = "STEP IN RING TO OPEN",
				PromptAction = "OPEN " .. string.upper(boothTitle),
			}

		local boothModel = Instance.new("Model")
		boothModel.Name = tostring(booth.Id or ("DefenderBooth_" .. tostring(idx)))
		boothModel:SetAttribute("BoothModalTarget", modalTarget)
		boothModel:SetAttribute("BoothTitle", boothTitle)
		boothModel.Parent = hqModel

		local baseRot = CFrame.new(bx, groundY, bz) * CFrame.Angles(0, math.rad(yawDeg), 0)

		-- 1) Brushed Gunmetal Steel DiamondPlate Deck Platform + Yellow-Black Hazard Chevron Border Strips
		local deck = makeAnchoredPart(
			boothModel,
			"FOBDiamondPlateDeck",
			Vector3.new(8.2, 0.34, 5.2),
			baseRot * CFrame.new(0, 0.17, 0),
			deckGunmetal,
			Enum.Material.DiamondPlate
		)
		deck.Reflectance = 0.14
		deck.CanCollide = false

		for chevronIdx = 1, 8 do
			local segW = 8.2 / 8
			local cx = -4.1 + (chevronIdx - 0.5) * segW
			local isYellow = (chevronIdx % 2 == 1)
			local frontStrip = makeAnchoredPart(
				boothModel,
				"DeckHazardChevronFront_" .. tostring(chevronIdx),
				Vector3.new(segW, 0.35, 0.20),
				baseRot * CFrame.new(cx, 0.175, 2.66),
				if isYellow then hazardYellow else hazardCharcoal,
				Enum.Material.Metal
			)
			frontStrip.Reflectance = 0.10
			frontStrip.CanCollide = false
			frontStrip.CanQuery = false
			frontStrip.CastShadow = false
		end

		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			for sideSeg = 1, 4 do
				local segL = 5.2 / 4
				local cz = -2.6 + (sideSeg - 0.5) * segL
				local sideStrip = makeAnchoredPart(
					boothModel,
					string.format("DeckHazardChevron%s_%d", sideTag, sideSeg),
					Vector3.new(0.18, 0.35, segL),
					baseRot * CFrame.new(sx * 4.16, 0.175, cz),
					if sideSeg % 2 == 1 then hazardYellow else hazardCharcoal,
					Enum.Material.Metal
				)
				sideStrip.CanCollide = false
				sideStrip.CanQuery = false
				sideStrip.CastShadow = false
			end
		end

		-- 2) Flanking 3D Prop_MilitarySandbagBunker Fortifications (at world |X| >= 24.2, CanCollide = false)
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local sbSize = Vector3.new(3.1, 2.65, 2.15)
			local sbCF = baseRot * CFrame.new(sx * 4.35, sbSize.Y * 0.5, 1.38) * CFrame.Angles(0, math.rad(-sx * 16), 0)
			if sandbagBunkerTemplate then
				local sbMesh = spawnStaticMeshShell(
					sandbagBunkerTemplate,
					boothModel,
					"Prop_MilitarySandbagBunker_" .. sideTag,
					sbSize,
					sbCF
				)
				sbMesh.CanCollide = false
				sbMesh.CanQuery = false
			else
				for row = 1, 3 do
					local bagRow = makeAnchoredPart(
						boothModel,
						string.format("FallbackSandbagRow_%s_%d", sideTag, row),
						Vector3.new(2.9 - (row - 1) * 0.22, 0.72, 1.65 - (row - 1) * 0.12),
						sbCF * CFrame.new(0, -0.88 + (row - 1) * 0.70, 0),
						sandbagTan,
						Enum.Material.Fabric
					)
					bagRow.CanCollide = false
					bagRow.CanQuery = false
				end
			end
		end

		-- 3) Rear 3D Shelter_ArmoryBooth Terminal Console + Forward Brushed-Titanium Showcase Workbench & Ammo Cases
		if armoryBoothTemplate then
			local consoleMesh = spawnStaticMeshShell(
				armoryBoothTemplate,
				boothModel,
				"Shelter_ArmoryBooth",
				Vector3.new(5.4, 5.4, 2.7),
				baseRot * CFrame.new(0, 0.34 + 2.70, -1.25)
			)
			consoleMesh.CanCollide = false
			consoleMesh.CanQuery = false
		else
			local rearConsole = makeAnchoredPart(
				boothModel,
				"FOBRearConsoleWall",
				Vector3.new(5.2, 5.0, 1.1),
				baseRot * CFrame.new(0, 2.84, -1.85),
				oliveArmorConsole,
				Enum.Material.Metal
			)
			rearConsole.Reflectance = 0.12
			rearConsole.CanCollide = false
		end

		local primaryPart = makeAnchoredPart(
			boothModel,
			"ArmoryBoothCabinet",
			Vector3.new(4.8, 3.15, 1.85),
			baseRot * CFrame.new(0, 1.92, 0.42),
			oliveArmorConsole,
			Enum.Material.Metal
		)
		primaryPart.Reflectance = 0.14
		boothModel.PrimaryPart = primaryPart

		local frontArmorRib = makeAnchoredPart(
			boothModel,
			"WorkbenchTitaniumFrontPlate",
			Vector3.new(4.5, 2.15, 0.14),
			baseRot * CFrame.new(0, 1.95, 1.38),
			deckGunmetal,
			Enum.Material.DiamondPlate
		)
		frontArmorRib.Reflectance = 0.16
		frontArmorRib.CanCollide = false
		frontArmorRib.CanQuery = false

		local counterTop = makeAnchoredPart(
			boothModel,
			"TerminalCounterTop",
			Vector3.new(5.1, 0.24, 2.15),
			baseRot * CFrame.new(0, 3.62, 0.44),
			brushedCounterSteel,
			Enum.Material.Metal
		)
		counterTop.Reflectance = 0.20

		local counterTrim = makeAnchoredPart(
			boothModel,
			"TerminalCounterCyanTrim",
			Vector3.new(5.12, 0.08, 0.10),
			baseRot * CFrame.new(0, 3.65, 1.54),
			accent,
			Enum.Material.Neon
		)
		counterTrim.CanCollide = false
		counterTrim.CanQuery = false
		counterTrim.CastShadow = false

		-- Tactical Olive Ammo & Field Supply Cases stacked beside the console
		for _, sx in ipairs({ -1, 1 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local lowerCase = makeAnchoredPart(
				boothModel,
				"FOBTacticalAmmoCase_" .. sideTag,
				Vector3.new(1.25, 0.86, 1.68),
				baseRot * CFrame.new(sx * 3.16, 0.77, 0.48) * CFrame.Angles(0, math.rad(sx * 8), 0),
				oliveAmmoCase,
				Enum.Material.Metal
			)
			lowerCase.Reflectance = 0.10
			lowerCase.CanCollide = false
			lowerCase.CanQuery = false

			local caseLid = makeAnchoredPart(
				boothModel,
				"FOBTacticalAmmoCaseLid_" .. sideTag,
				Vector3.new(1.31, 0.14, 1.74),
				lowerCase.CFrame * CFrame.new(0, 0.46, 0),
				trussTitanium,
				Enum.Material.Metal
			)
			caseLid.Reflectance = 0.18
			caseLid.CanCollide = false
			caseLid.CanQuery = false

			local latchStrip = makeAnchoredPart(
				boothModel,
				"FOBAmmoCaseHazardBand_" .. sideTag,
				Vector3.new(1.27, 0.12, 0.34),
				lowerCase.CFrame * CFrame.new(0, 0.06, 0.70),
				hazardYellow,
				Enum.Material.Metal
			)
			latchStrip.CanCollide = false
			latchStrip.CanQuery = false
			latchStrip.CastShadow = false
		end

		-- 4) 4 Structural Steel Truss Stanchions + Angled Military Slate-Olive Canopy Roof + Warm Under-Canopy SpotLight
		local stanchionOffsets = {
			{ Tag = "FL", X = -3.78, Z = 2.15, H = 7.45 },
			{ Tag = "FR", X = 3.78, Z = 2.15, H = 7.45 },
			{ Tag = "RL", X = -3.78, Z = -2.18, H = 6.75 },
			{ Tag = "RR", X = 3.78, Z = -2.18, H = 6.75 },
		}
		for _, st in ipairs(stanchionOffsets) do
			local post = makeAnchoredPart(
				boothModel,
				"FOBTrussStanchion_" .. st.Tag,
				Vector3.new(0.36, st.H, 0.36),
				baseRot * CFrame.new(st.X, 0.34 + st.H * 0.5, st.Z),
				trussTitanium,
				Enum.Material.Metal
			)
			post.Reflectance = 0.18
			post.CanCollide = false
			post.CanQuery = false

			local baseFoot = makeAnchoredPart(
				boothModel,
				"FOBStanchionFoot_" .. st.Tag,
				Vector3.new(0.66, 0.18, 0.66),
				baseRot * CFrame.new(st.X, 0.43, st.Z),
				hazardCharcoal,
				Enum.Material.Metal
			)
			baseFoot.CanCollide = false
			baseFoot.CanQuery = false
		end

		for _, sx in ipairs({ -3.78, 3.78 }) do
			local sideTag = if sx < 0 then "L" else "R"
			local sideTieBeam = makeAnchoredPart(
				boothModel,
				"FOBCanopySideTruss_" .. sideTag,
				Vector3.new(0.26, 0.28, 4.75),
				baseRot * CFrame.new(sx, 7.36, -0.02) * CFrame.Angles(math.rad(-8.5), 0, 0),
				trussTitanium,
				Enum.Material.Metal
			)
			sideTieBeam.Reflectance = 0.16
			sideTieBeam.CanCollide = false
			sideTieBeam.CanQuery = false

			local kneeBrace = makeAnchoredPart(
				boothModel,
				"FOBFrontKneeBrace_" .. sideTag,
				Vector3.new(0.18, 1.45, 0.18),
				baseRot * CFrame.new(sx * 0.88, 6.95, 2.15) * CFrame.Angles(0, 0, math.rad(if sx < 0 then -38 else 38)),
				trussTitanium,
				Enum.Material.Metal
			)
			kneeBrace.Reflectance = 0.16
			kneeBrace.CanCollide = false
			kneeBrace.CanQuery = false
		end

		local canopyCF = baseRot * CFrame.new(0, 7.62, 0.08) * CFrame.Angles(math.rad(-8.5), 0, 0)
		local canopyRoof = makeAnchoredPart(
			boothModel,
			"FOBSlateOliveCanopyRoof",
			Vector3.new(8.6, 0.28, 5.5),
			canopyCF,
			slateOliveCanopy,
			Enum.Material.Metal
		)
		canopyRoof.Reflectance = 0.14
		canopyRoof.CanCollide = false
		canopyRoof.CanQuery = false

		for ribIdx = -3, 3 do
			local roofRib = makeAnchoredPart(
				boothModel,
				"FOBCanopyCorrugation_" .. tostring(ribIdx + 4),
				Vector3.new(0.22, 0.10, 5.46),
				canopyCF * CFrame.new(ribIdx * 1.18, 0.18, 0),
				oliveArmorConsole,
				Enum.Material.Metal
			)
			roofRib.Reflectance = 0.16
			roofRib.CanCollide = false
			roofRib.CanQuery = false
			roofRib.CastShadow = false
		end

		-- Warm under-canopy SpotLight illuminating the spinning 3D showcase model & counter
		local lampFixture = makeAnchoredPart(
			boothModel,
			"FOBUnderCanopyLampBar",
			Vector3.new(3.2, 0.10, 0.32),
			baseRot * CFrame.new(0, 7.36, 0.48),
			Color3.fromRGB(255, 238, 206),
			Enum.Material.Neon
		)
		lampFixture.CanCollide = false
		lampFixture.CanQuery = false
		lampFixture.CastShadow = false

		local warmSpot = Instance.new("SpotLight")
		warmSpot.Name = "FOBUnderCanopySpotLight"
		warmSpot.Face = Enum.NormalId.Bottom
		warmSpot.Color = Color3.fromRGB(255, 232, 194)
		warmSpot.Brightness = 2.4
		warmSpot.Range = 16
		warmSpot.Angle = 78
		warmSpot.Shadows = false
		warmSpot.Parent = lampFixture

		-- 5) Huge, Kid-Friendly High-Contrast Header Sign + Overhead 3D Billboard mounted on the front canopy brow facing X = 0
		local fascia = makeAnchoredPart(
			boothModel,
			"BoothHeaderSign",
			Vector3.new(8.8, 2.16, 0.30),
			baseRot * CFrame.new(0, 8.48, 2.68),
			Color3.fromRGB(12, 18, 26),
			Enum.Material.Metal
		)
		fascia.Reflectance = 0.12
		fascia.CanCollide = false
		fascia.CanQuery = false
		fascia.CastShadow = false
		attachMilitaryStencilPlaca(fascia, stencilSpec.Header, stencilSpec.Sub, accent)

		-- Sleek counter showcase turntable plinth on the brushed titanium workbench
		local plinthBase = makeAnchoredPart(
			boothModel,
			"BoothCounterPlinth",
			Vector3.new(0.14, 2.55, 2.55),
			baseRot * CFrame.new(0, 3.80, 0.48) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(48, 56, 68),
			Enum.Material.Metal
		)
		plinthBase.Shape = Enum.PartType.Cylinder
		plinthBase.Reflectance = 0.18
		plinthBase.CanCollide = false
		plinthBase.CanQuery = false
		plinthBase.CanTouch = false
		plinthBase.CastShadow = false

		local plinthRing = makeAnchoredPart(
			boothModel,
			"BoothCounterPlinthRing",
			Vector3.new(0.06, 2.74, 2.74),
			baseRot * CFrame.new(0, 3.83, 0.48) * CFrame.Angles(0, 0, math.rad(90)),
			accent,
			Enum.Material.Neon
		)
		plinthRing.Shape = Enum.PartType.Cylinder
		plinthRing.Transparency = 0.22
		plinthRing.CanCollide = false
		plinthRing.CanQuery = false
		plinthRing.CanTouch = false
		plinthRing.CastShadow = false

		-- Populate 3D Counter Showcase Props across ALL 4 FOB tactical bays (WEAPONS, VIP, VEHICLES, UPGRADES)
		if modalTarget == "Weapons" or modalTarget == "VIP" then
			local chosenWeaponTpl = if modalTarget == "VIP"
				then (railgunTemplate or hoverExoticTemplate or fpsShotgunTemplate or plasmaTemplate)
				else (fpsRifleTemplate or plasmaTemplate or railgunTemplate)
			if chosenWeaponTpl then
				local wSize = if chosenWeaponTpl == hoverExoticTemplate
					then Vector3.new(1.85, 1.05, 3.30)
					elseif chosenWeaponTpl == railgunTemplate
					then Vector3.new(0.55, 1.55, 4.1)
					elseif chosenWeaponTpl == fpsRifleTemplate or chosenWeaponTpl == fpsShotgunTemplate
						then Vector3.new(0.48, 1.55, 3.2)
					else Vector3.new(1.25, 1.60, 3.2)
				local spinBaseCF = baseRot * CFrame.new(0, 4.66, 0.48)
				local weaponDisplay = spawnStaticMeshShell(
					chosenWeaponTpl,
					boothModel,
					"BoothShowcaseWeapon",
					wSize,
					spinBaseCF * CFrame.Angles(0, math.rad(90), math.rad(-10))
				)
				weaponDisplay.CastShadow = false
				table.insert(spinningBoothWeapons, {
					Parts = {
						{ Part = weaponDisplay, RelOffset = CFrame.identity },
					},
					BaseCF = spinBaseCF,
					PhaseOffset = idx * 1.4,
					TiltZRad = math.rad(-10),
				})
			end
		elseif modalTarget == "Vehicles" then
			-- Scaled mini 3D showcase Supercar + Roof Turret trophy model inside the VEHICLES terminal!
			local trophyModel = Instance.new("Model")
			trophyModel.Name = "BoothShowcaseVehicleTrophy"
			trophyModel:SetAttribute("IsShowcaseDisplay", true)
			trophyModel:SetAttribute("IsPodiumStatue", true)
			trophyModel.Parent = boothModel

			local spinBaseCF = baseRot * CFrame.new(0, 4.54, 0.48)
			local trophyParts: { SpinningBoothPropPart } = {}
			local function addTrophyPart(part: BasePart, relCF: CFrame)
				part.Anchored = true
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.CastShadow = false
				part.CFrame = spinBaseCF * relCF
				part.Parent = trophyModel
				table.insert(trophyParts, { Part = part, RelOffset = relCF })
			end

			if supercarTemplate then
				local miniCar = supercarTemplate:Clone()
				miniCar.Name = "MiniShowcaseSupercar"
				miniCar.Size = Vector3.new(1.92, 1.10, 3.45)
				miniCar.Material = Enum.Material.SmoothPlastic
				miniCar.Reflectance = 0.22
				addTrophyPart(miniCar, CFrame.identity)
				trophyModel.PrimaryPart = miniCar
			else
				local hull = Instance.new("Part")
				hull.Name = "MiniShowcaseSupercar"
				hull.Size = Vector3.new(1.86, 0.56, 3.36)
				hull.Color = Color3.fromRGB(48, 215, 160)
				hull.Material = Enum.Material.Metal
				hull.Reflectance = 0.26
				addTrophyPart(hull, CFrame.new(0, -0.14, 0))
				trophyModel.PrimaryPart = hull

				local canopy = Instance.new("Part")
				canopy.Name = "MiniSupercarCanopy"
				canopy.Size = Vector3.new(1.42, 0.42, 1.65)
				canopy.Color = Color3.fromRGB(24, 32, 44)
				canopy.Material = Enum.Material.Glass
				canopy.Transparency = 0.18
				addTrophyPart(canopy, CFrame.new(0, 0.26, -0.05))

				local wing = Instance.new("Part")
				wing.Name = "MiniSupercarWing"
				wing.Size = Vector3.new(1.82, 0.08, 0.42)
				wing.Color = Color3.fromRGB(28, 34, 46)
				wing.Material = Enum.Material.Metal
				addTrophyPart(wing, CFrame.new(0, 0.36, 1.48))
			end

			-- Mini 3D Defender Roof Turret mounted atop the mini Supercar roof
			local miniPedestal = Instance.new("Part")
			miniPedestal.Name = "MiniRoofTurretPedestal"
			miniPedestal.Shape = Enum.PartType.Cylinder
			miniPedestal.Size = Vector3.new(0.14, 0.68, 0.68)
			miniPedestal.Color = Color3.fromRGB(32, 38, 50)
			miniPedestal.Material = Enum.Material.Metal
			addTrophyPart(miniPedestal, CFrame.new(0, 0.60, 0.06) * CFrame.Angles(0, 0, math.rad(90)))

			local miniHalo = Instance.new("Part")
			miniHalo.Name = "MiniRoofTurretHalo"
			miniHalo.Shape = Enum.PartType.Cylinder
			miniHalo.Size = Vector3.new(0.07, 0.78, 0.78)
			miniHalo.Color = SHELTER_CYAN
			miniHalo.Material = Enum.Material.Neon
			addTrophyPart(miniHalo, CFrame.new(0, 0.64, 0.06) * CFrame.Angles(0, 0, math.rad(90)))

			local miniTurretTpl = pulseTemplate or blasterTemplate or plasmaTemplate
			if miniTurretTpl then
				local miniCannon = miniTurretTpl:Clone()
				miniCannon.Name = "MiniRoofTurretCannon"
				miniCannon.Size = Vector3.new(0.32, 0.44, 1.38)
				addTrophyPart(miniCannon, CFrame.new(0, 0.86, -0.10))
			else
				local miniCannon = Instance.new("Part")
				miniCannon.Name = "MiniRoofTurretCannon"
				miniCannon.Size = Vector3.new(0.28, 0.34, 1.32)
				miniCannon.Color = Color3.fromRGB(42, 50, 64)
				miniCannon.Material = Enum.Material.Metal
				addTrophyPart(miniCannon, CFrame.new(0, 0.84, -0.10))
			end

			local miniMuzzle = Instance.new("Part")
			miniMuzzle.Name = "MiniRoofTurretMuzzle"
			miniMuzzle.Size = Vector3.new(0.14, 0.14, 0.18)
			miniMuzzle.Color = SHELTER_CYAN
			miniMuzzle.Material = Enum.Material.Neon
			addTrophyPart(miniMuzzle, CFrame.new(0, 0.88, -0.84))

			table.insert(spinningBoothWeapons, {
				Parts = trophyParts,
				BaseCF = spinBaseCF,
				PhaseOffset = idx * 1.4,
				TiltZRad = 0,
			})
		elseif modalTarget == "Upgrades" then
			-- Glowing 3D Alien_EnergyCorePickup + twin flanking Shield Generator coils on the UPGRADES counter!
			local upgradeDisplayModel = Instance.new("Model")
			upgradeDisplayModel.Name = "BoothShowcaseUpgradeCore"
			upgradeDisplayModel.Parent = boothModel

			local spinBaseCF = baseRot * CFrame.new(0, 4.76, 0.48)
			local coreSpinParts: { SpinningBoothPropPart } = {}

			if energyCoreTemplate then
				local coreClone = energyCoreTemplate:Clone()
				coreClone.Name = "Alien_EnergyCorePickup"
				coreClone.Size = Vector3.new(1.68, 1.68, 0.88)
				coreClone.Anchored = true
				coreClone.CanCollide = false
				coreClone.CanQuery = false
				coreClone.CanTouch = false
				coreClone.CastShadow = false
				coreClone.CFrame = spinBaseCF
				coreClone.Parent = upgradeDisplayModel
				upgradeDisplayModel.PrimaryPart = coreClone
				table.insert(coreSpinParts, { Part = coreClone, RelOffset = CFrame.identity })
			else
				local fallbackCore = makeAnchoredPart(
					upgradeDisplayModel,
					"Alien_EnergyCorePickup",
					Vector3.new(1.15, 1.15, 1.15),
					spinBaseCF,
					Color3.fromRGB(85, 245, 255),
					Enum.Material.Neon
				)
				fallbackCore.CanCollide = false
				fallbackCore.CanQuery = false
				fallbackCore.CanTouch = false
				fallbackCore.CastShadow = false
				upgradeDisplayModel.PrimaryPart = fallbackCore
				table.insert(coreSpinParts, {
					Part = fallbackCore,
					RelOffset = CFrame.Angles(math.rad(35), 0, math.rad(45)),
				})
			end

			local orbitRing = makeAnchoredPart(
				upgradeDisplayModel,
				"EnergyCoreGyroRing",
				Vector3.new(0.08, 2.05, 2.05),
				spinBaseCF,
				accent,
				Enum.Material.Neon
			)
			orbitRing.Shape = Enum.PartType.Cylinder
			orbitRing.Transparency = 0.22
			orbitRing.CanCollide = false
			orbitRing.CanQuery = false
			orbitRing.CanTouch = false
			orbitRing.CastShadow = false
			table.insert(coreSpinParts, {
				Part = orbitRing,
				RelOffset = CFrame.Angles(math.rad(28), 0, math.rad(90)),
			})

			table.insert(spinningBoothWeapons, {
				Parts = coreSpinParts,
				BaseCF = spinBaseCF,
				PhaseOffset = idx * 1.4,
				TiltZRad = 0,
			})

			-- Twin flanking 3D Shield Generator Coils on the UPGRADES counter
			for _, sideX in ipairs({ -1.38, 1.38 }) do
				local tag = if sideX < 0 then "L" else "R"
				local coilBaseCF = baseRot * CFrame.new(sideX, 4.58, 0.48)
				if domeGenTemplate then
					local miniGen = spawnStaticMeshShell(
						domeGenTemplate,
						upgradeDisplayModel,
						"ShieldGeneratorCoilBody_" .. tag,
						Vector3.new(0.76, 1.48, 0.76),
						coilBaseCF
					)
					miniGen.CastShadow = false
				else
					local cyl = makeAnchoredPart(
						upgradeDisplayModel,
						"ShieldGeneratorCoilBody_" .. tag,
						Vector3.new(1.42, 0.56, 0.56),
						coilBaseCF * CFrame.Angles(0, 0, math.rad(90)),
						SHELTER_SLATE,
						Enum.Material.Metal
					)
					cyl.Shape = Enum.PartType.Cylinder
					cyl.CanCollide = false
					cyl.CanQuery = false
					cyl.CanTouch = false
					cyl.CastShadow = false
				end

				for ringIdx = 1, 3 do
					local ry = -0.42 + (ringIdx - 1) * 0.42
					local coilRing = makeAnchoredPart(
						upgradeDisplayModel,
						string.format("ShieldGeneratorCoilRing_%s_%d", tag, ringIdx),
						Vector3.new(0.08, 0.92, 0.92),
						coilBaseCF * CFrame.new(0, ry, 0) * CFrame.Angles(0, 0, math.rad(90)),
						SHELTER_CYAN,
						Enum.Material.Neon
					)
					coilRing.Shape = Enum.PartType.Cylinder
					coilRing.Transparency = 0.16
					coilRing.CanCollide = false
					coilRing.CanQuery = false
					coilRing.CanTouch = false
					coilRing.CastShadow = false
				end

				local coilOrb = makeAnchoredPart(
					upgradeDisplayModel,
					"ShieldGeneratorCoilOrb_" .. tag,
					Vector3.new(0.42, 0.42, 0.42),
					coilBaseCF * CFrame.new(0, 0.88, 0),
					SHELTER_CYAN,
					Enum.Material.Neon
				)
				coilOrb.Shape = Enum.PartType.Ball
				coilOrb.Transparency = 0.14
				coilOrb.CanCollide = false
				coilOrb.CanQuery = false
				coilOrb.CanTouch = false
				coilOrb.CastShadow = false
			end
		end

		-- Walk-in floor ring with subtle brushed-steel outer rim + soft warm-amber inner rim (Transparency = 0.28)
		local padPos = (baseRot * CFrame.new(0, 0.03, 4.15)).Position
		local steelOuter = makeAnchoredPart(
			boothModel,
			"BoothFloorSteelOuterRing",
			Vector3.new(0.06, 6.22, 6.22),
			CFrame.new(padPos) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(88, 98, 114),
			Enum.Material.Metal
		)
		steelOuter.Shape = Enum.PartType.Cylinder
		steelOuter.Reflectance = 0.16
		steelOuter.CanCollide = false
		steelOuter.CanQuery = false
		steelOuter.CanTouch = false
		steelOuter.CastShadow = false

		local neonOuterRing = makeAnchoredPart(
			boothModel,
			"BoothFloorNeonRing",
			Vector3.new(0.08, 5.76, 5.76),
			CFrame.new(padPos + Vector3.new(0, 0.005, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			accent,
			Enum.Material.Neon
		)
		neonOuterRing.Shape = Enum.PartType.Cylinder
		neonOuterRing.Transparency = 0.28
		neonOuterRing.CanCollide = false
		neonOuterRing.CanQuery = false
		neonOuterRing.CanTouch = false
		neonOuterRing.CastShadow = false

		local floorPad = makeAnchoredPart(
			boothModel,
			"BoothFloorPad",
			Vector3.new(0.07, 5.6, 5.6),
			CFrame.new(padPos + Vector3.new(0, 0.006, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			accent,
			Enum.Material.SmoothPlastic
		)
		floorPad.Shape = Enum.PartType.Cylinder
		floorPad.Transparency = 0.36
		floorPad.CanCollide = false
		floorPad.CanQuery = false
		floorPad.CanTouch = false
		floorPad.CastShadow = false

		local padInner = makeAnchoredPart(
			boothModel,
			"BoothFloorPadInner",
			Vector3.new(0.09, 4.66, 4.66),
			CFrame.new(padPos + Vector3.new(0, 0.014, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(16, 22, 32),
			Enum.Material.Slate
		)
		padInner.Shape = Enum.PartType.Cylinder
		padInner.CanCollide = false
		padInner.CanQuery = false
		padInner.CanTouch = false
		padInner.CastShadow = false

		local boothLight = Instance.new("PointLight")
		boothLight.Color = accent
		boothLight.Brightness = 1.05
		boothLight.Range = 14
		boothLight.Shadows = false
		boothLight.Parent = fascia

		-- Dedicated non-colliding prompt host positioned at chest height in front of the FOB workbench
		local promptHost = makeAnchoredPart(
			boothModel,
			"BoothPromptAnchor",
			Vector3.new(1.0, 1.0, 1.0),
			baseRot * CFrame.new(0, 3.8, 2.85),
			accent,
			Enum.Material.SmoothPlastic
		)
		promptHost.Transparency = 1
		promptHost.CanCollide = false
		promptHost.CanQuery = false
		promptHost.CanTouch = false
		promptHost.CastShadow = false

		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "DefenderBoothPrompt"
		prompt.Enabled = true
		prompt.ActionText = stencilSpec.PromptAction
		prompt.ObjectText = stencilSpec.Header
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
		prompt.MaxActivationDistance = 12
		prompt.RequiresLineOfSight = false
		prompt.HoldDuration = 0
		prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
		prompt.Parent = promptHost

		prompt.Triggered:Connect(function(player: Player)
			if removePlayerFromAllSquadBoothsRef then
				removePlayerFromAllSquadBoothsRef(player)
			end
			playerActiveShopPad[player.UserId] = modalTarget
			Remotes.OpenSpeedShop:FireClient(player, modalTarget)
		end)

		-- Guarantee 100% CanCollide = false across EVERY BasePart of all 4 Shop Booths
		for _, desc in ipairs(boothModel:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.CanCollide = false
			end
		end

		local groundShopSensor = makeAnchoredPart(
			boothModel,
			"ShopBoothSensorZone",
			Vector3.new(7.5, 10.6, 10.6),
			CFrame.new(padPos + Vector3.new(0, 3.8, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			accent,
			Enum.Material.SmoothPlastic
		)
		groundShopSensor.Shape = Enum.PartType.Cylinder
		groundShopSensor.Transparency = 1
		groundShopSensor.CanCollide = false
		groundShopSensor.CanQuery = false
		groundShopSensor.CanTouch = true
		groundShopSensor.CastShadow = false
		groundShopSensor.Touched:Connect(function(hit: BasePart)
			local hitModel = hit:FindFirstAncestorOfClass("Model")
			if hitModel and Players:GetPlayerFromCharacter(hitModel) then
				if triggerImmediateBoothEvalRef then
					triggerImmediateBoothEvalRef()
				end
			end
		end)

		table.insert(activeShopBoothPads, {
			Id = boothModel.Name,
			ModalTarget = modalTarget,
			Header = stencilSpec.Header,
			PadCenter = padPos,
			GroundY = groundY,
			NeonRing = neonOuterRing,
			AccentColor = accent,
		})
	end
end

local function refreshSquadBoothVisuals(booth: SquadMatchmakingBoothRuntime)
	local now = os.clock()
	local count = math.clamp(#booth.Occupants, 0, 4)
	local bState = booth.State
	local isOccupied = (count >= 1) and (bState ~= "Idle")
	local capSlots = if bState == "Countdown" and booth.MaxPlayers > 0
		then math.clamp(booth.MaxPlayers, 1, 4)
		else 4
	local isFull = isOccupied and (count >= capSlots)

	local topTitleText: string
	local bottomStatusText: string
	local activeAccent: Color3
	local pillTextCol = Color3.fromRGB(11, 14, 20)

	if not isOccupied then
		topTitleText = string.format("SQUAD POD #%d", booth.BoothIndex)
		bottomStatusText = "WALK IN TO CREATE SQUAD (1-4)"
		activeAccent = SQUAD_EMERALD
	elseif bState == "Configuring" then
		if now < booth.FullFlashUntil and count >= 4 then
			topTitleText = "POD FULL (4/4)"
		else
			topTitleText = string.format("SQUAD POD #%d", booth.BoothIndex)
		end
		bottomStatusText = "HOST SELECTING SQUAD SIZE..."
		activeAccent = SQUAD_GOLD
	else
		local remSec = math.max(1, math.ceil(math.max(0, booth.CountdownRemaining)))
		if isFull then
			if now < booth.FullFlashUntil then
				topTitleText = string.format("POD FULL (%d/%d)", count, capSlots)
			else
				topTitleText = string.format("SQUAD POD #%d  |  POD FULL (%d/%d)", booth.BoothIndex, count, capSlots)
			end
			bottomStatusText = string.format("%d / %d FULL  |  LAUNCHING IN %ds!", count, capSlots, remSec)
		else
			topTitleText = string.format("SQUAD POD #%d  [ %d / %d ]", booth.BoothIndex, count, capSlots)
			bottomStatusText = string.format("%d / %d PLAYERS  |  STARTING IN %ds", count, capSlots, remSec)
		end
		activeAccent = if remSec <= 3 then SQUAD_EMERALD else SQUAD_GOLD
	end

	for _, sv in ipairs(booth.SignVisuals) do
		sv.TitleLabel.Text = topTitleText
		sv.TitleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
		sv.StatusLabel.Text = bottomStatusText
		sv.StatusLabel.TextColor3 = pillTextCol
		sv.StatusBg.BackgroundColor3 = activeAccent
		sv.BorderStroke.Color = if isOccupied then activeAccent else Color3.fromRGB(42, 52, 70)
	end

	if booth.JoinRing and booth.JoinRing.Parent then
		booth.JoinRing.Material = Enum.Material.Neon
		booth.JoinRing.Color = if isOccupied then activeAccent else SQUAD_EMERALD
		booth.JoinRing.Transparency = if isOccupied then 0.06 else 0.24
	end

	if booth.PortalEnergyField and booth.PortalEnergyField.Parent then
		booth.PortalEnergyField.Color = if isOccupied then Color3.fromRGB(34, 218, 158) else SQUAD_EMERALD
		booth.PortalEnergyField.Transparency = if isOccupied then 0.68 else 0.84
	end

	for stepIdx, chevParts in ipairs(booth.ApproachChevrons) do
		local baseTrans = if isOccupied then 0.06 else (0.14 + (stepIdx - 1) * 0.07)
		local chevCol = if isOccupied then activeAccent else SQUAD_EMERALD
		for _, cp in ipairs(chevParts) do
			if cp and cp.Parent then
				cp.Color = chevCol
				cp.Transparency = baseTrans
			end
		end
	end

	for slotIdx, circle in ipairs(booth.ReadyCircles) do
		local lit = (slotIdx <= count) and isOccupied
		local allowed = (slotIdx <= capSlots)
		if circle.Ring and circle.Ring.Parent then
			circle.Ring.Color = if lit
				then (if isFull then SQUAD_GOLD else SQUAD_EMERALD)
				else SQUAD_OPEN_SLATE
			circle.Ring.Material = if lit then Enum.Material.Neon else Enum.Material.Metal
			circle.Ring.Transparency = if lit then 0.14 elseif allowed then 0.18 else 0.62
		end
		if circle.BadgeLabel and circle.BadgeLabel.Parent then
			circle.BadgeLabel.Text = if lit
				then (tostring(slotIdx) .. " READY")
				elseif allowed then tostring(slotIdx)
				else "LOCKED"
			circle.BadgeLabel.TextColor3 = if lit
				then (if isFull then SQUAD_GOLD else SQUAD_EMERALD)
				elseif allowed then Color3.fromRGB(203, 213, 225)
				else Color3.fromRGB(100, 116, 139)
		end
	end

	if booth.DeployPrompt and booth.DeployPrompt.Parent then
		booth.DeployPrompt.Enabled = false
		booth.DeployPrompt.ObjectText = string.format("SQUAD POD #%d (%d/%d)", booth.BoothIndex, count, capSlots)
		booth.DeployPrompt.ActionText = "START NOW"
	end

	local prefix = "SquadBooth" .. tostring(booth.BoothIndex)
	local wsCountAttr = prefix .. "Count"
	if Workspace:GetAttribute(wsCountAttr) ~= count then
		Workspace:SetAttribute(wsCountAttr, count)
	end
	local wsStateAttr = prefix .. "State"
	if Workspace:GetAttribute(wsStateAttr) ~= bState then
		Workspace:SetAttribute(wsStateAttr, bState)
	end
	local wsMaxAttr = prefix .. "Max"
	if Workspace:GetAttribute(wsMaxAttr) ~= capSlots then
		Workspace:SetAttribute(wsMaxAttr, capSlots)
	end
	local cdAttrVal = if bState == "Countdown"
		then math.max(1, math.ceil(math.max(0, booth.CountdownRemaining)))
		else -1
	local wsCdAttr = prefix .. "Countdown"
	if Workspace:GetAttribute(wsCdAttr) ~= cdAttrVal then
		Workspace:SetAttribute(wsCdAttr, cdAttrVal)
	end
end

local SKY_LOBBY_CENTER = Vector3.new(0.0, 320.4, 434.0)
local SKY_LOBBY_FLOOR_TOP_Y = 320.4
local SKY_LOBBY_CEILING_Y = 354.4
local SKY_LOBBY_SPAWN_STAND_Y = 323.55
local SKY_LOBBY_SPAWN_Z = 480.0
local SKY_LOBBY_SQUAD_Z = 380.5

local COL_FASCIA_OBSIDIAN = Color3.fromRGB(11, 14, 20) -- #0B0E14
local COL_FASCIA_BORDER = Color3.fromRGB(42, 52, 70) -- #2A3446
local COL_FASCIA_AMBER = Color3.fromRGB(245, 158, 11) -- #F59E0B
local COL_FASCIA_WHITE = Color3.fromRGB(255, 255, 255) -- #FFFFFF
local COL_FASCIA_SILVER = Color3.fromRGB(203, 213, 225) -- #CBD5E1
local COL_ARCH_BRASS = Color3.fromRGB(218, 158, 52)

local function attachSingleBuiltInShopSurfaceHeader(
	signBoard: BasePart,
	headerText: string,
	subText: string,
	_accentColor: Color3?
)
	local sg = Instance.new("SurfaceGui")
	sg.Name = "SkyShopSingleHeaderGui"
	sg.Face = Enum.NormalId.Front
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 48
	sg.MaxDistance = 210
	sg.LightInfluence = 0
	sg.AlwaysOnTop = false
	sg.Parent = signBoard

	local bg = Instance.new("Frame")
	bg.Name = "HeaderFrame"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = COL_FASCIA_OBSIDIAN
	bg.BackgroundTransparency = 0.02
	bg.BorderSizePixel = 0
	bg.Parent = sg

	local stroke = Instance.new("UIStroke")
	stroke.Color = COL_FASCIA_BORDER
	stroke.Thickness = 2
	stroke.Parent = bg

	local accentSpine = Instance.new("Frame")
	accentSpine.Name = "WarmGoldAccentSpine"
	accentSpine.Size = UDim2.new(1, 0, 0, 4)
	accentSpine.Position = UDim2.fromOffset(0, 0)
	accentSpine.BackgroundColor3 = COL_FASCIA_AMBER
	accentSpine.BorderSizePixel = 0
	accentSpine.Parent = bg

	local leftSpine = Instance.new("Frame")
	leftSpine.Name = "WarmGoldLeftSpine"
	leftSpine.Size = UDim2.new(0, 4, 1, -16)
	leftSpine.Position = UDim2.fromOffset(8, 10)
	leftSpine.BackgroundColor3 = COL_FASCIA_AMBER
	leftSpine.BorderSizePixel = 0
	leftSpine.Parent = bg

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Name = "TitleLabel"
	titleLbl.Size = UDim2.fromScale(0.90, 0.52)
	titleLbl.Position = UDim2.fromScale(0.05, 0.12)
	titleLbl.BackgroundTransparency = 1
	titleLbl.Font = Enum.Font.GothamBlack
	titleLbl.Text = headerText
	titleLbl.TextColor3 = COL_FASCIA_WHITE
	titleLbl.TextScaled = true
	titleLbl.Parent = bg

	local subLbl = Instance.new("TextLabel")
	subLbl.Name = "SubLabel"
	subLbl.Size = UDim2.fromScale(0.90, 0.24)
	subLbl.Position = UDim2.fromScale(0.05, 0.68)
	subLbl.BackgroundTransparency = 1
	subLbl.Font = Enum.Font.GothamBold
	subLbl.Text = subText
	subLbl.TextColor3 = COL_FASCIA_SILVER
	subLbl.TextScaled = true
	subLbl.Parent = bg
end

local function buildSkyCommandLobbyShopBooths(lobbyModel: Model, meshTemplates: Instance?)
	local existingShopFolder = lobbyModel:FindFirstChild("SkyShopBooths")
	if existingShopFolder then
		existingShopFolder:Destroy()
	end
	table.clear(skyShopBoothPads)
	table.clear(skySpinningBoothItems)

	local shopFolder = Instance.new("Folder")
	shopFolder.Name = "SkyShopBooths"
	shopFolder.Parent = lobbyModel

	local fpsRifleTemplate = findWODMeshTemplate(meshTemplates, "Weapon_FPSAssaultRifle")
	local fpsShotgunTemplate = findWODMeshTemplate(meshTemplates, "Weapon_FPSPlasmaShotgun")
	local railgunTemplate = findWODMeshTemplate(meshTemplates, "Weapon_TeslaRailgun")
	local plasmaTemplate = findWODMeshTemplate(meshTemplates, "Weapon_HeavyPlasmaCannon")
	local pulseTemplate = findWODMeshTemplate(meshTemplates, "Weapon_PulseRifle")
	local energyCoreTemplate = findWODMeshTemplate(meshTemplates, "Alien_EnergyCorePickup")

	local SKY_SHOP_SPECS = {
		{
			Id = "SkyShopBooth_Weapons",
			ModalTarget = "Weapons",
			Header = "WEAPONS",
			Sub = "STEP ON PAD TO OPEN",
			BoothX = -56.0,
			PadX = -47.5,
			Z = 412.0,
			PavWidth = 20.0,
			PavDepth = 12.0,
			PavHeight = 14.0,
			FaceDir = Vector3.new(1, 0, 0),
		},
		{
			Id = "SkyShopBooth_Upgrades",
			ModalTarget = "Upgrades",
			Header = "UPGRADES & ARMOR",
			Sub = "STEP ON PAD TO OPEN",
			BoothX = -56.0,
			PadX = -47.5,
			Z = 454.0,
			PavWidth = 20.0,
			PavDepth = 12.0,
			PavHeight = 14.0,
			FaceDir = Vector3.new(1, 0, 0),
		},
		{
			Id = "SkyShopBooth_Vehicles",
			ModalTarget = "Vehicles",
			Header = "VEHICLES",
			Sub = "STEP ON PAD TO OPEN",
			BoothX = 56.0,
			PadX = 47.5,
			Z = 412.0,
			PavWidth = 22.0,
			PavDepth = 14.0,
			PavHeight = 14.0,
			FaceDir = Vector3.new(-1, 0, 0),
		},
		{
			Id = "SkyShopBooth_VIP",
			ModalTarget = "VIP",
			Header = "VIP STORE",
			Sub = "STEP ON PAD TO OPEN",
			BoothX = 56.0,
			PadX = 47.5,
			Z = 454.0,
			PavWidth = 20.0,
			PavDepth = 12.0,
			PavHeight = 14.0,
			FaceDir = Vector3.new(-1, 0, 0),
		},
	}

	local darkSteel = Color3.fromRGB(26, 31, 40)
	local slateConcrete = Color3.fromRGB(46, 52, 62)
	local brushedSteel = Color3.fromRGB(88, 98, 114)
	local matteObsidian = Color3.fromRGB(14, 18, 26)
	local gold24K = Color3.fromRGB(218, 165, 55)

	local function makeSkyBoothPart(
		parent: Instance,
		name: string,
		size: Vector3,
		cf: CFrame,
		color: Color3,
		material: Enum.Material
	): Part
		local p = makeAnchoredPart(parent, name, size, cf, color, material)
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		return p
	end

	local function mountWallWeaponDisplay(
		parent: Instance,
		mountCF: CFrame,
		tag: string,
		tpl: BasePart?,
		fallbackKind: string
	)
		local bracketL = makeSkyBoothPart(parent, "WeaponRackHookL_" .. tag, Vector3.new(0.14, 0.22, 0.42), mountCF * CFrame.new(-0.95, -0.18, -0.18), brushedSteel, Enum.Material.Metal)
		bracketL.Reflectance = 0.18
		local bracketR = makeSkyBoothPart(parent, "WeaponRackHookR_" .. tag, Vector3.new(0.14, 0.22, 0.42), mountCF * CFrame.new(0.95, -0.18, -0.18), brushedSteel, Enum.Material.Metal)
		bracketR.Reflectance = 0.18
		if tpl then
			local wClone = tpl:Clone()
			wClone.Name = "ArmoryWallWeapon_" .. tag
			wClone.Size = Vector3.new(0.42, 1.32, 3.35)
			wClone.CFrame = mountCF * CFrame.new(0, 0.08, -0.32) * CFrame.Angles(0, math.rad(90), 0)
			wClone.Anchored = true
			wClone.CanCollide = false
			wClone.CanQuery = false
			wClone.CanTouch = false
			wClone.CastShadow = false
			wClone.Parent = parent
		else
			local bodyLen = if fallbackKind == "Railgun" then 3.5 elseif fallbackKind == "Shotgun" then 2.8 else 3.1
			local receiver = makeSkyBoothPart(
				parent,
				"ArmoryWallReceiver_" .. tag,
				Vector3.new(bodyLen * 0.62, 0.48, 0.28),
				mountCF * CFrame.new(-0.22, 0.10, -0.30),
				if fallbackKind == "Railgun" then darkSteel else brushedSteel,
				Enum.Material.Metal
			)
			receiver.Reflectance = 0.20
			makeSkyBoothPart(
				parent,
				"ArmoryWallBarrel_" .. tag,
				Vector3.new(bodyLen * 0.46, 0.18, 0.18),
				mountCF * CFrame.new(bodyLen * 0.42, 0.18, -0.30),
				darkSteel,
				Enum.Material.Metal
			)
			makeSkyBoothPart(
				parent,
				"ArmoryWallStock_" .. tag,
				Vector3.new(0.85, 0.36, 0.24),
				mountCF * CFrame.new(-bodyLen * 0.42, -0.02, -0.30),
				matteObsidian,
				Enum.Material.SmoothPlastic
			)
			makeSkyBoothPart(
				parent,
				"ArmoryWallTrim_" .. tag,
				Vector3.new(0.95, 0.07, 0.30),
				mountCF * CFrame.new(0.15, 0.22, -0.30),
				COL_ARCH_BRASS,
				Enum.Material.Metal
			)
		end
	end

	for idx, spec in ipairs(SKY_SHOP_SPECS) do
		local groundY = SKY_LOBBY_FLOOR_TOP_Y
		local originPos = Vector3.new(spec.BoothX, groundY, spec.Z)
		-- baseCF.LookVector (-Z in local space) points outward toward the central atrium promenade!
		local baseCF = CFrame.lookAt(originPos, originPos + spec.FaceDir)

		local boothModel = Instance.new("Model")
		boothModel.Name = spec.Id
		boothModel:SetAttribute("BoothModalTarget", spec.ModalTarget)
		boothModel:SetAttribute("BoothTitle", spec.Header)
		boothModel.Parent = shopFolder

		local isVIP = (spec.ModalTarget == "VIP")
		local pavW = spec.PavWidth
		local pavD = spec.PavDepth
		local pavH = spec.PavHeight
		local halfW = pavW * 0.5
		local halfD = pavD * 0.5
		local mainShellCol = if isVIP then matteObsidian else darkSteel
		local panelCol = if isVIP then Color3.fromRGB(20, 25, 34) else slateConcrete
		local trimMetalCol = if isVIP then gold24K else COL_ARCH_BRASS

		-- Architectural Pavilion Plinth Deck
		local deck = makeSkyBoothPart(
			boothModel,
			"SkyBoothDeck",
			Vector3.new(pavW, 0.24, pavD),
			baseCF * CFrame.new(0, 0.12, 0),
			mainShellCol,
			Enum.Material.Metal
		)
		deck.Reflectance = if isVIP then 0.14 else 0.08
		boothModel.PrimaryPart = deck

		local deckBrassTrim = makeSkyBoothPart(
			boothModel,
			"SkyBoothDeckBrassTrim",
			Vector3.new(pavW + 0.16, 0.10, 0.20),
			baseCF * CFrame.new(0, 0.20, -halfD - 0.04),
			trimMetalCol,
			Enum.Material.Metal
		)
		deckBrassTrim.Reflectance = 0.24

		-- Rear Architectural Feature Wall & Recessed Slate Cladding
		local rearWall = makeSkyBoothPart(
			boothModel,
			"SkyBoothRearWall",
			Vector3.new(pavW, pavH, 0.85),
			baseCF * CFrame.new(0, pavH * 0.5 + 0.24, halfD - 0.42),
			mainShellCol,
			Enum.Material.Metal
		)
		rearWall.Reflectance = 0.08

		makeSkyBoothPart(
			boothModel,
			"SkyBoothRearFeaturePanel",
			Vector3.new(pavW - 2.6, pavH - 2.4, 0.22),
			baseCF * CFrame.new(0, pavH * 0.5 + 0.10, halfD - 0.92),
			panelCol,
			Enum.Material.Slate
		)

		-- Flanking Wing Columns & Architectural Brass Reveals
		for _, sideSign in ipairs({ -1, 1 }) do
			local tag = if sideSign < 0 then "L" else "R"
			local colX = sideSign * (halfW - 0.65)
			local frontCol = makeSkyBoothPart(
				boothModel,
				"SkyBoothFrontColumn_" .. tag,
				Vector3.new(1.3, pavH, 1.3),
				baseCF * CFrame.new(colX, pavH * 0.5 + 0.24, -halfD + 0.75),
				mainShellCol,
				Enum.Material.Metal
			)
			frontCol.Reflectance = 0.12

			local colTrim = makeSkyBoothPart(
				boothModel,
				"SkyBoothColumnBrassBand_" .. tag,
				Vector3.new(1.38, 0.22, 1.38),
				baseCF * CFrame.new(colX, pavH - 1.2, -halfD + 0.75),
				trimMetalCol,
				Enum.Material.Metal
			)
			colTrim.Reflectance = 0.26

			local wingWall = makeSkyBoothPart(
				boothModel,
				"SkyBoothSideWingWall_" .. tag,
				Vector3.new(0.65, pavH - 0.4, pavD * 0.55),
				baseCF * CFrame.new(sideSign * (halfW - 0.34), pavH * 0.5, halfD * 0.38),
				panelCol,
				Enum.Material.Metal
			)
			wingWall.Reflectance = 0.08
		end

		-- Pavilion Cantilevered Canopy Roof + Warm-Neutral Recessed Architectural Downlights
		local canopy = makeSkyBoothPart(
			boothModel,
			"SkyBoothCanopyRoof",
			Vector3.new(pavW + 0.8, 0.85, pavD + 1.0),
			baseCF * CFrame.new(0, pavH + 0.55, -0.2),
			mainShellCol,
			Enum.Material.Metal
		)
		canopy.Reflectance = 0.10

		local canopyTrim = makeSkyBoothPart(
			boothModel,
			"SkyBoothCanopyBrassEdge",
			Vector3.new(pavW + 0.9, 0.16, 0.18),
			baseCF * CFrame.new(0, pavH + 0.18, -halfD - 0.68),
			trimMetalCol,
			Enum.Material.Metal
		)
		canopyTrim.Reflectance = 0.26

		for _, lampX in ipairs({ -pavW * 0.26, 0.0, pavW * 0.26 }) do
			local lampDiffuser = makeSkyBoothPart(
				boothModel,
				"SkyBoothDownlight_" .. tostring(math.round(lampX)),
				Vector3.new(3.2, 0.08, 1.1),
				baseCF * CFrame.new(lampX, pavH + 0.08, -0.5),
				Color3.fromRGB(232, 236, 242),
				Enum.Material.SmoothPlastic
			)
			local spot = Instance.new("SpotLight")
			spot.Face = Enum.NormalId.Bottom
			spot.Color = Color3.fromRGB(244, 242, 236)
			spot.Brightness = 1.45
			spot.Range = 22
			spot.Angle = 78
			spot.Shadows = false
			spot.Parent = lampDiffuser
		end

		-- ONE single crisp SurfaceGui fascia board (ZERO BillboardGui duplicates, ZERO rainbow neon!)
		local signPos = (baseCF * CFrame.new(0, pavH + 1.65, -halfD - 0.52)).Position
		local headerSign = makeSkyBoothPart(
			boothModel,
			"SkyBoothSingleHeaderBoard",
			Vector3.new(math.min(16.5, pavW - 1.6), 2.85, 0.36),
			CFrame.lookAt(signPos, signPos + spec.FaceDir),
			COL_FASCIA_OBSIDIAN,
			Enum.Material.Metal
		)
		attachSingleBuiltInShopSurfaceHeader(headerSign, spec.Header, spec.Sub, COL_FASCIA_AMBER)

		-- Rich Category-Specific 3D Architectural Pavilion Interiors
		local spinParts: { SpinningBoothPropPart } = {}
		local spinBaseCF = baseCF * CFrame.new(0, 4.55, -0.65)
		local tiltZ = 0.0

		local function addDisplayPart(part: BasePart, relCF: CFrame)
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.CFrame = spinBaseCF * relCF
			part.Parent = boothModel
			table.insert(spinParts, { Part = part, RelOffset = relCF })
		end

		if spec.ModalTarget == "Weapons" then
			-- Backlit slate weapon display wall mounting 3 distinct 3D gun models
			local rackBackboard = makeSkyBoothPart(
				boothModel,
				"ArmoryBacklitWeaponBoard",
				Vector3.new(15.2, 6.4, 0.32),
				baseCF * CFrame.new(0, 6.8, halfD - 1.18),
				Color3.fromRGB(22, 27, 36),
				Enum.Material.Slate
			)
			makeSkyBoothPart(
				boothModel,
				"ArmoryBoardBrassFrameTop",
				Vector3.new(15.4, 0.14, 0.38),
				 rackBackboard.CFrame * CFrame.new(0, 3.24, 0),
				COL_ARCH_BRASS,
				Enum.Material.Metal
			)
			makeSkyBoothPart(
				boothModel,
				"ArmoryBoardBrassFrameBot",
				Vector3.new(15.4, 0.14, 0.38),
				rackBackboard.CFrame * CFrame.new(0, -3.24, 0),
				COL_ARCH_BRASS,
				Enum.Material.Metal
			)
			mountWallWeaponDisplay(boothModel, baseCF * CFrame.new(-4.8, 6.8, halfD - 1.25), "LeftRifle", fpsRifleTemplate or pulseTemplate, "Rifle")
			mountWallWeaponDisplay(boothModel, baseCF * CFrame.new(0.0, 7.6, halfD - 1.25), "CenterRail", railgunTemplate or plasmaTemplate, "Railgun")
			mountWallWeaponDisplay(boothModel, baseCF * CFrame.new(4.8, 6.8, halfD - 1.25), "RightShotgun", fpsShotgunTemplate, "Shotgun")

			-- Architectural glass-and-steel display counter + ordnance crates
			makeSkyBoothPart(
				boothModel,
				"ArmoryCounterBase",
				Vector3.new(13.6, 2.2, 2.2),
				baseCF * CFrame.new(0, 1.34, 1.2),
				darkSteel,
				Enum.Material.Metal
			)
			local glassCase = makeSkyBoothPart(
				boothModel,
				"ArmoryGlassDisplayCounter",
				Vector3.new(13.6, 1.05, 2.2),
				baseCF * CFrame.new(0, 2.98, 1.2),
				Color3.fromRGB(185, 206, 224),
				Enum.Material.Glass
			)
			glassCase.Transparency = 0.58
			makeSkyBoothPart(
				boothModel,
				"ArmoryCounterBrassRail",
				Vector3.new(13.8, 0.12, 2.3),
				baseCF * CFrame.new(0, 3.55, 1.2),
				COL_ARCH_BRASS,
				Enum.Material.Metal
			)

			-- Central pedestal + spinning centerpiece rifle
			local ped = makeSkyBoothPart(
				boothModel,
				"ArmoryCenterPedestal",
				Vector3.new(2.8, 3.4, 3.4),
				baseCF * CFrame.new(0, 1.64, -2.2) * CFrame.Angles(0, 0, math.rad(90)),
				darkSteel,
				Enum.Material.Metal
			)
			ped.Shape = Enum.PartType.Cylinder
			local pedBrass = makeSkyBoothPart(
				boothModel,
				"ArmoryCenterPedestalBrass",
				Vector3.new(0.12, 3.56, 3.56),
				baseCF * CFrame.new(0, 3.06, -2.2) * CFrame.Angles(0, 0, math.rad(90)),
				COL_ARCH_BRASS,
				Enum.Material.Metal
			)
			pedBrass.Shape = Enum.PartType.Cylinder

			spinBaseCF = baseCF * CFrame.new(0, 4.35, -2.2)
			tiltZ = math.rad(-8)
			local centerTpl = fpsRifleTemplate or pulseTemplate or railgunTemplate
			if centerTpl then
				local clone = centerTpl:Clone()
				clone.Name = "SkyShowcaseWeapon"
				clone.Size = Vector3.new(0.54, 1.62, 3.75)
				addDisplayPart(clone, CFrame.identity)
			else
				local rec = Instance.new("Part")
				rec.Name = "SkyShowcaseRifleReceiver"
				rec.Size = Vector3.new(0.34, 0.62, 2.75)
				rec.Color = brushedSteel
				rec.Material = Enum.Material.Metal
				rec.Reflectance = 0.22
				addDisplayPart(rec, CFrame.identity)

				local brl = Instance.new("Part")
				brl.Name = "SkyShowcaseRifleBarrel"
				brl.Size = Vector3.new(0.18, 0.22, 1.45)
				brl.Color = darkSteel
				brl.Material = Enum.Material.Metal
				addDisplayPart(brl, CFrame.new(0, 0.10, -1.75))

				local sight = Instance.new("Part")
				sight.Name = "SkyShowcaseRifleOptic"
				sight.Size = Vector3.new(0.24, 0.26, 0.78)
				sight.Color = COL_ARCH_BRASS
				sight.Material = Enum.Material.Metal
				addDisplayPart(sight, CFrame.new(0, 0.42, -0.15))
			end
		elseif spec.ModalTarget == "Upgrades" then
			-- 3D Tactical Armor Vest Display Stand (Left) + Engineering Workbench Modules (Right) + Spinning Exo-Armor Centerpiece
			for _, standX in ipairs({ -5.2, 5.2 }) do
				if standX < 0 then
					-- Tactical Armor Vest Mannequin Stand
					makeSkyBoothPart(
						boothModel,
						"TechArmorStandBase",
						Vector3.new(3.2, 0.36, 2.6),
						baseCF * CFrame.new(standX, 0.42, 1.8),
						darkSteel,
						Enum.Material.Metal
					)
					makeSkyBoothPart(
						boothModel,
						"TechArmorStandPost",
						Vector3.new(0.36, 4.4, 0.36),
						baseCF * CFrame.new(standX, 2.7, 1.8),
						brushedSteel,
						Enum.Material.Metal
					)
					makeSkyBoothPart(
						boothModel,
						"TechVestTorsoRig",
						Vector3.new(2.35, 2.55, 1.18),
						baseCF * CFrame.new(standX, 4.85, 1.8),
						slateConcrete,
						Enum.Material.Metal
					)
					makeSkyBoothPart(
						boothModel,
						"TechVestChestPlate",
						Vector3.new(1.92, 1.65, 1.32),
						baseCF * CFrame.new(standX, 5.05, 1.76),
						darkSteel,
						Enum.Material.Metal
					)
					makeSkyBoothPart(
						boothModel,
						"TechVestBrassBuckle",
						Vector3.new(1.98, 0.22, 1.36),
						baseCF * CFrame.new(standX, 4.12, 1.76),
						COL_ARCH_BRASS,
						Enum.Material.Metal
					)
					for _, px in ipairs({ -1.32, 1.32 }) do
						makeSkyBoothPart(
							boothModel,
							"TechVestPauldron_" .. tostring(math.round(px * 10)),
							Vector3.new(0.72, 0.66, 1.34),
							baseCF * CFrame.new(standX + px, 5.88, 1.8),
							brushedSteel,
							Enum.Material.Metal
						)
					end
				else
					-- Engineering Workbench & Diagnostic Telemetry Console
					makeSkyBoothPart(
						boothModel,
						"TechEngineeringWorkbench",
						Vector3.new(6.2, 3.1, 2.6),
						baseCF * CFrame.new(standX, 1.79, 1.8),
						darkSteel,
						Enum.Material.Metal
					)
					makeSkyBoothPart(
						boothModel,
						"TechWorkbenchSteelTop",
						Vector3.new(6.4, 0.22, 2.8),
						baseCF * CFrame.new(standX, 3.45, 1.8),
						brushedSteel,
						Enum.Material.Metal
					)
					makeSkyBoothPart(
						boothModel,
						"TechDiagnosticMonitor",
						Vector3.new(3.4, 2.1, 0.22),
						baseCF * CFrame.new(standX, 5.1, 2.65),
						COL_FASCIA_OBSIDIAN,
						Enum.Material.Metal
					)
					for modIdx = -1, 1 do
						local cyl = makeSkyBoothPart(
							boothModel,
							"TechCalibrationCell_" .. tostring(modIdx + 2),
							Vector3.new(1.15, 0.72, 0.72),
							baseCF * CFrame.new(standX + modIdx * 1.65, 4.12, 1.65) * CFrame.Angles(0, 0, math.rad(90)),
							if modIdx == 0 then COL_ARCH_BRASS else slateConcrete,
							Enum.Material.Metal
						)
						cyl.Shape = Enum.PartType.Cylinder
					end
				end
			end

			local ped = makeSkyBoothPart(
				boothModel,
				"TechCenterPedestal",
				Vector3.new(2.8, 3.4, 3.4),
				baseCF * CFrame.new(0, 1.64, -1.8) * CFrame.Angles(0, 0, math.rad(90)),
				darkSteel,
				Enum.Material.Metal
			)
			ped.Shape = Enum.PartType.Cylinder
			local pedBrass = makeSkyBoothPart(
				boothModel,
				"TechCenterPedestalBrass",
				Vector3.new(0.12, 3.56, 3.56),
				baseCF * CFrame.new(0, 3.06, -1.8) * CFrame.Angles(0, 0, math.rad(90)),
				COL_ARCH_BRASS,
				Enum.Material.Metal
			)
			pedBrass.Shape = Enum.PartType.Cylinder

			spinBaseCF = baseCF * CFrame.new(0, 4.55, -1.8)
			local chestPlate = Instance.new("Part")
			chestPlate.Name = "SkyShowcaseArmorChest"
			chestPlate.Size = Vector3.new(1.90, 2.05, 0.96)
			chestPlate.Color = slateConcrete
			chestPlate.Material = Enum.Material.Metal
			chestPlate.Reflectance = 0.18
			addDisplayPart(chestPlate, CFrame.identity)

			for _, shoulderX in ipairs({ -1.04, 1.04 }) do
				local pauldron = Instance.new("Part")
				pauldron.Name = "SkyShowcasePauldron"
				pauldron.Size = Vector3.new(0.62, 0.52, 1.08)
				pauldron.Color = brushedSteel
				pauldron.Material = Enum.Material.Metal
				pauldron.Reflectance = 0.22
				addDisplayPart(pauldron, CFrame.new(shoulderX, 0.84, 0))
			end

			local corePart: BasePart
			if energyCoreTemplate then
				corePart = energyCoreTemplate:Clone()
				corePart.Size = Vector3.new(0.86, 0.86, 0.46)
			else
				local p = Instance.new("Part")
				p.Shape = Enum.PartType.Cylinder
				p.Size = Vector3.new(0.24, 0.82, 0.82)
				p.Color = COL_ARCH_BRASS
				p.Material = Enum.Material.Metal
				p.Reflectance = 0.28
				corePart = p
			end
			corePart.Name = "SkyShowcaseVestReactor"
			addDisplayPart(corePart, CFrame.new(0, 0.16, -0.48) * CFrame.Angles(0, math.rad(90), 0))
		elseif spec.ModalTarget == "Vehicles" then
			-- Circular Brushed-Steel Showroom Turntable + Actual 3D Contoured Sports/Rally Vehicle (Anchored, Tagged ShowroomDisplay!)
			local turntableCenterCF = baseCF * CFrame.new(0, 0.24, -0.45)
			local turntableBase = makeSkyBoothPart(
				boothModel,
				"GarageShowroomTurntableBase",
				Vector3.new(0.46, 13.6, 13.6),
				turntableCenterCF * CFrame.new(0, 0.23, 0) * CFrame.Angles(0, 0, math.rad(90)),
				darkSteel,
				Enum.Material.Metal
			)
			turntableBase.Shape = Enum.PartType.Cylinder
			turntableBase.Reflectance = 0.14
			CollectionService:AddTag(turntableBase, "ShowroomTurntable")

			local turntableTop = makeSkyBoothPart(
				boothModel,
				"GarageShowroomTurntableSurface",
				Vector3.new(0.10, 12.8, 12.8),
				turntableCenterCF * CFrame.new(0, 0.49, 0) * CFrame.Angles(0, 0, math.rad(90)),
				brushedSteel,
				Enum.Material.Metal
			)
			turntableTop.Shape = Enum.PartType.Cylinder
			turntableTop.Reflectance = 0.20

			local turntableBrassRim = makeSkyBoothPart(
				boothModel,
				"GarageShowroomTurntableBrassRim",
				Vector3.new(0.12, 13.82, 13.82),
				turntableCenterCF * CFrame.new(0, 0.24, 0) * CFrame.Angles(0, 0, math.rad(90)),
				COL_ARCH_BRASS,
				Enum.Material.Metal
			)
			turntableBrassRim.Shape = Enum.PartType.Cylinder
			turntableBrassRim.Reflectance = 0.26

			local showcaseArchetype = "Rally"
			local rideClearance = 1.65
			pcall(function()
				rideClearance = VehicleCatalog.GetRideClearance(showcaseArchetype, 1.0)
			end)
			local turntableTopWorldY = groundY + 0.24 + 0.54
			local carOriginCF = (baseCF * CFrame.new(0, 0, -0.45))
				* CFrame.new(0, (turntableTopWorldY - groundY) + rideClearance + 0.06, 0)
				* CFrame.Angles(0, math.rad(28), 0)

			local okCar, showroomCar = pcall(function()
				return VehicleCatalog.BuildVehicle(showcaseArchetype, {
					PaintIndex = 3,
					Finish = "Metallic",
					RimIndex = 3,
					UnderglowIndex = 0,
					IsShowcaseDisplay = true,
					CFrame = carOriginCF,
				})
			end)
			if okCar and showroomCar and showroomCar:IsA("Model") then
				showroomCar.Name = "GarageShowroomVehicle"
				showroomCar:SetAttribute("IsShowcaseDisplay", true)
				showroomCar:SetAttribute("IsShowroom", true)
				CollectionService:RemoveTag(showroomCar, "Vehicle")
				CollectionService:AddTag(showroomCar, "ShowroomDisplay")
				CollectionService:AddTag(showroomCar, "ShowcaseDisplayCar")
				for _, desc in ipairs(showroomCar:GetDescendants()) do
					if desc:IsA("BasePart") then
						desc.Anchored = true
						desc.CanCollide = false
						desc.CanQuery = false
						desc.CanTouch = false
						if desc:IsA("VehicleSeat") or desc:IsA("Seat") then
							desc.Disabled = true
						end
					elseif desc:IsA("ProximityPrompt") then
						desc:Destroy()
					end
				end
				showroomCar.Parent = boothModel
			end
		else
			-- VIP LOUNGE: Obsidian & Brushed-24K-Gold Pavilion with Golden Crest on Rear Feature Wall & Spinning Apex Weapon!
			local crestCenterCF = baseCF * CFrame.new(0, 8.2, halfD - 1.12)
			local crestShield = makeSkyBoothPart(
				boothModel,
				"VIPGoldenCrestMedallion",
				Vector3.new(0.24, 3.8, 3.8),
				crestCenterCF * CFrame.Angles(0, math.rad(90), 0),
				gold24K,
				Enum.Material.Metal
			)
			crestShield.Shape = Enum.PartType.Cylinder
			crestShield.Reflectance = 0.34

			local crestCore = makeSkyBoothPart(
				boothModel,
				"VIPGoldenCrestObsidianCore",
				Vector3.new(0.28, 2.9, 2.9),
				crestCenterCF * CFrame.Angles(0, math.rad(90), 0),
				matteObsidian,
				Enum.Material.Metal
			)
			crestCore.Shape = Enum.PartType.Cylinder

			makeSkyBoothPart(
				boothModel,
				"VIPGoldenCrestDiamond",
				Vector3.new(1.45, 1.45, 0.34),
				crestCenterCF * CFrame.Angles(0, 0, math.rad(45)),
				gold24K,
				Enum.Material.Metal
			).Reflectance = 0.36

			for _, wingSign in ipairs({ -1, 1 }) do
				for tier = 1, 3 do
					local wBar = makeSkyBoothPart(
						boothModel,
						string.format("VIPCrestWing_%d_%d", if wingSign < 0 then 1 else 2, tier),
						Vector3.new(2.8 - tier * 0.45, 0.24, 0.22),
						crestCenterCF * CFrame.new(wingSign * (3.1 + tier * 0.22), 0.65 - tier * 0.42, 0) * CFrame.Angles(0, 0, math.rad(wingSign * 10)),
						gold24K,
						Enum.Material.Metal
					)
					wBar.Reflectance = 0.32
				end
			end

			local vipPed = makeSkyBoothPart(
				boothModel,
				"VIPObsidianPedestal",
				Vector3.new(3.0, 3.8, 3.8),
				baseCF * CFrame.new(0, 1.74, -1.6) * CFrame.Angles(0, 0, math.rad(90)),
				matteObsidian,
				Enum.Material.Metal
			)
			vipPed.Shape = Enum.PartType.Cylinder
			vipPed.Reflectance = 0.16

			local vipGoldCrown = makeSkyBoothPart(
				boothModel,
				"VIPPedestal24KGoldCrown",
				Vector3.new(0.16, 4.02, 4.02),
				baseCF * CFrame.new(0, 3.28, -1.6) * CFrame.Angles(0, 0, math.rad(90)),
				gold24K,
				Enum.Material.Metal
			)
			vipGoldCrown.Shape = Enum.PartType.Cylinder
			vipGoldCrown.Reflectance = 0.34

			spinBaseCF = baseCF * CFrame.new(0, 4.75, -1.6)
			tiltZ = math.rad(-9)
			local apexOrb = Instance.new("Part")
			apexOrb.Name = "SkyShowcaseVIPGoldenCrestCore"
			apexOrb.Shape = Enum.PartType.Ball
			apexOrb.Size = Vector3.new(1.05, 1.05, 1.05)
			apexOrb.Color = gold24K
			apexOrb.Material = Enum.Material.Metal
			apexOrb.Reflectance = 0.38
			addDisplayPart(apexOrb, CFrame.new(0, -0.35, 0))

			local gyroGold = Instance.new("Part")
			gyroGold.Name = "SkyShowcaseVIPGoldGyro"
			gyroGold.Shape = Enum.PartType.Cylinder
			gyroGold.Size = Vector3.new(0.10, 2.55, 2.55)
			gyroGold.Color = gold24K
			gyroGold.Material = Enum.Material.Metal
			gyroGold.Reflectance = 0.34
			addDisplayPart(gyroGold, CFrame.new(0, -0.35, 0) * CFrame.Angles(math.rad(28), 0, math.rad(90)))

			local apexTpl = railgunTemplate or plasmaTemplate or fpsRifleTemplate
			if apexTpl then
				local rg = apexTpl:Clone()
				rg.Name = "SkyShowcaseVIPApexWeapon"
				rg.Size = Vector3.new(0.52, 1.48, 3.85)
				rg.Color = gold24K
				addDisplayPart(rg, CFrame.new(0, 0.55, 0))
			else
				local apexBarrel = Instance.new("Part")
				apexBarrel.Name = "SkyShowcaseVIPApexWeapon"
				apexBarrel.Size = Vector3.new(0.36, 0.58, 3.55)
				apexBarrel.Color = gold24K
				apexBarrel.Material = Enum.Material.Metal
				apexBarrel.Reflectance = 0.36
				addDisplayPart(apexBarrel, CFrame.new(0, 0.55, 0))
			end
		end

		if #spinParts > 0 then
			table.insert(skySpinningBoothItems, {
				Parts = spinParts,
				BaseCF = spinBaseCF,
				PhaseOffset = idx * 1.45,
				TiltZRad = tiltZ,
			})
		end

		-- Walk-in floor pad at X = -47.5 (Left) / X = +47.5 (Right): subtle brushed-steel outer ring + soft warm-amber inner rim (Transparency = 0.28)
		local padPos = Vector3.new(spec.PadX, groundY + 0.025, spec.Z)
		local steelOuterRing = makeSkyBoothPart(
			boothModel,
			"BoothFloorSteelOuterRing",
			Vector3.new(0.06, 6.90, 6.90),
			CFrame.new(padPos) * CFrame.Angles(0, 0, math.rad(90)),
			brushedSteel,
			Enum.Material.Metal
		)
		steelOuterRing.Shape = Enum.PartType.Cylinder
		steelOuterRing.Reflectance = 0.16

		local amberInnerRim = makeSkyBoothPart(
			boothModel,
			"BoothFloorNeonRing",
			Vector3.new(0.075, 6.18, 6.18),
			CFrame.new(padPos + Vector3.new(0, 0.006, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			COL_FASCIA_AMBER,
			Enum.Material.Neon
		)
		amberInnerRim.Shape = Enum.PartType.Cylinder
		amberInnerRim.Transparency = 0.28

		local padInner = makeSkyBoothPart(
			boothModel,
			"BoothFloorPadInner",
			Vector3.new(0.09, 5.64, 5.64),
			CFrame.new(padPos + Vector3.new(0, 0.014, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(22, 27, 36),
			Enum.Material.Slate
		)
		padInner.Shape = Enum.PartType.Cylinder

		local promptHost = makeSkyBoothPart(
			boothModel,
			"BoothPromptAnchor",
			Vector3.new(0.9, 0.9, 0.9),
			CFrame.new(spec.PadX + (if spec.BoothX < 0 then -1.6 else 1.6), groundY + 3.6, spec.Z),
			COL_FASCIA_AMBER,
			Enum.Material.SmoothPlastic
		)
		promptHost.Transparency = 1

		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "SkyDefenderBoothPrompt"
		prompt.Enabled = true
		prompt.ActionText = "OPEN " .. spec.Header
		prompt.ObjectText = spec.Header
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
		prompt.MaxActivationDistance = 10.5
		prompt.RequiresLineOfSight = false
		prompt.HoldDuration = 0
		prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
		prompt.Parent = promptHost

		local modalTarget = spec.ModalTarget
		prompt.Triggered:Connect(function(player: Player)
			if removePlayerFromAllSquadBoothsRef then
				removePlayerFromAllSquadBoothsRef(player)
			end
			playerActiveShopPad[player.UserId] = modalTarget
			Remotes.OpenSpeedShop:FireClient(player, modalTarget)
		end)

		local shopSensor = makeSkyBoothPart(
			boothModel,
			"ShopBoothSensorZone",
			Vector3.new(7.5, 10.6, 10.6),
			CFrame.new(padPos + Vector3.new(0, 3.8, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			COL_FASCIA_AMBER,
			Enum.Material.SmoothPlastic
		)
		shopSensor.Shape = Enum.PartType.Cylinder
		shopSensor.Transparency = 1
		shopSensor.CanCollide = false
		shopSensor.CanQuery = false
		shopSensor.CanTouch = true
		shopSensor.Touched:Connect(function(hit: BasePart)
			local hitModel = hit:FindFirstAncestorOfClass("Model")
			if hitModel and Players:GetPlayerFromCharacter(hitModel) then
				if triggerImmediateBoothEvalRef then
					triggerImmediateBoothEvalRef()
				end
			end
		end)

		local padRec: ShopBoothPadRecord = {
			Id = boothModel.Name,
			ModalTarget = modalTarget,
			Header = spec.Header,
			PadCenter = padPos,
			GroundY = groundY,
			NeonRing = amberInnerRim,
			AccentColor = COL_FASCIA_AMBER,
		}
		table.insert(skyShopBoothPads, padRec)
		table.insert(activeShopBoothPads, padRec)
	end
end

local function buildSkyCommandLobbySquadChambers(lobbyModel: Model)
	table.clear(activeSquadBooths)

	local SQUAD_BOOTH_SPECS = {
		{ Index = 1, Name = "SquadDeployBooth_1", Title = "SQUAD 1", X = -32.0, Z = SKY_LOBBY_SQUAD_Z, Accent = SQUAD_EMERALD },
		{ Index = 2, Name = "SquadDeployBooth_2", Title = "SQUAD 2", X = 0.0, Z = SKY_LOBBY_SQUAD_Z, Accent = SQUAD_EMERALD },
		{ Index = 3, Name = "SquadDeployBooth_3", Title = "SQUAD 3", X = 32.0, Z = SKY_LOBBY_SQUAD_Z, Accent = SQUAD_EMERALD },
	}

	local frameWidth = 13.5
	local frameDepth = 9.5
	local pillarHeight = 13.5
	local halfX = frameWidth * 0.5 - 0.35
	local halfZ = frameDepth * 0.5 - 0.35
	local brushedTitanium = Color3.fromRGB(98, 110, 126)
	local darkSteel = Color3.fromRGB(26, 31, 40)
	local darkObsidian = Color3.fromRGB(16, 20, 28)
	local groundY = SKY_LOBBY_FLOOR_TOP_Y

	local function makeSquadPart(
		parent: Instance,
		name: string,
		size: Vector3,
		cf: CFrame,
		color: Color3,
		material: Enum.Material
	): Part
		local p = makeAnchoredPart(parent, name, size, cf, color, material)
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		return p
	end

	for _, spec in ipairs(SQUAD_BOOTH_SPECS) do
		local baseCF = CFrame.new(spec.X, groundY, spec.Z)

		local boothModel = Instance.new("Model")
		boothModel.Name = spec.Name
		boothModel:SetAttribute("SquadBoothIndex", spec.Index)
		boothModel:SetAttribute("SquadTitle", spec.Title)
		boothModel:SetAttribute("BoothCenter", Vector3.new(spec.X, groundY, spec.Z))
		boothModel.Parent = lobbyModel

		local thresholdMat = makeSquadPart(
			boothModel,
			"SquadThresholdBase",
			Vector3.new(frameWidth - 0.1, 0.06, frameDepth - 0.1),
			baseCF * CFrame.new(0, 0.03, 0),
			darkObsidian,
			Enum.Material.Metal
		)
		thresholdMat.Reflectance = 0.08
		boothModel.PrimaryPart = thresholdMat

		local deckInlay = makeSquadPart(
			boothModel,
			"SquadSlateBoardingDeck",
			Vector3.new(frameWidth - 0.9, 0.07, frameDepth - 0.9),
			baseCF * CFrame.new(0, 0.04, 0),
			Color3.fromRGB(24, 30, 40),
			Enum.Material.Slate
		)
		local _ = deckInlay

		local perimeterStrips: { BasePart } = {}
		for _, zSide in ipairs({ -halfZ, halfZ }) do
			local strip = makeSquadPart(
				boothModel,
				if zSide < 0 then "BrassPerimeterNorth" else "BrassPerimeterSouth",
				Vector3.new(frameWidth - 0.4, 0.085, 0.18),
				baseCF * CFrame.new(0, 0.052, zSide),
				COL_ARCH_BRASS,
				Enum.Material.Metal
			)
			strip.Reflectance = 0.22
		end
		for _, xSide in ipairs({ -halfX, halfX }) do
			local strip = makeSquadPart(
				boothModel,
				if xSide < 0 then "BrassPerimeterWest" else "BrassPerimeterEast",
				Vector3.new(0.18, 0.085, frameDepth - 0.5),
				baseCF * CFrame.new(xSide, 0.052, 0),
				COL_ARCH_BRASS,
				Enum.Material.Metal
			)
			strip.Reflectance = 0.22
		end

		local joinRing = makeSquadPart(
			boothModel,
			"SquadGreenJoinRing",
			Vector3.new(0.08, 8.2, 8.2),
			baseCF * CFrame.new(0, 0.048, 0) * CFrame.Angles(0, 0, math.rad(90)),
			spec.Accent,
			Enum.Material.Neon
		)
		joinRing.Shape = Enum.PartType.Cylinder
		joinRing.Transparency = 0.24

		local joinRingInner = makeSquadPart(
			boothModel,
			"SquadGreenJoinRingInner",
			Vector3.new(0.086, 7.65, 7.65),
			baseCF * CFrame.new(0, 0.052, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(22, 28, 38),
			Enum.Material.Slate
		)
		joinRingInner.Shape = Enum.PartType.Cylinder

		-- 3 Glowing Animated/Stepped Approach Floor Chevrons on the +Z Concourse Floor (Z + 8.4 -> Z + 6.9 -> Z + 5.4)
		local approachChevrons: { { BasePart } } = {}
		for stepIdx, zOff in ipairs({ 8.4, 6.9, 5.4 }) do
			local stepParts: { BasePart } = {}
			for _, sideSign in ipairs({ -1, 1 }) do
				local wingTag = if sideSign < 0 then "L" else "R"
				local wingCF = baseCF
					* CFrame.new(sideSign * 1.36, 0.036, zOff)
					* CFrame.Angles(0, math.rad(-sideSign * 26), 0)
				local chevPlate = makeSquadPart(
					boothModel,
					string.format("SquadApproachChevronBase_%d_%s", stepIdx, wingTag),
					Vector3.new(3.16, 0.034, 0.46),
					wingCF,
					darkObsidian,
					Enum.Material.Metal
				)
				chevPlate.Reflectance = 0.08

				local chevGlow = makeSquadPart(
					boothModel,
					string.format("SquadApproachChevron_%d_%s", stepIdx, wingTag),
					Vector3.new(2.96, 0.048, 0.28),
					wingCF * CFrame.new(0, 0.012, 0),
					spec.Accent,
					Enum.Material.Neon
				)
				chevGlow.Transparency = 0.14 + (stepIdx - 1) * 0.07
				table.insert(stepParts, chevGlow)
			end
			table.insert(approachChevrons, stepParts)
		end

		-- 4 Recessed Circular Floor Pads (1..4) inside the spacious 13.5 x 9.5 Drop-Bay Gate
		local circleOffsets = {
			{ Slot = 1, X = -3.1, Z = 2.05 },
			{ Slot = 2, X = 3.1, Z = 2.05 },
			{ Slot = 3, X = -3.1, Z = -2.05 },
			{ Slot = 4, X = 3.1, Z = -2.05 },
		}
		local readyCircles: { SquadReadyCircleVisual } = {}
		for _, cSpec in ipairs(circleOffsets) do
			local ringPart = makeSquadPart(
				boothModel,
				"PlayerReadyCircle_" .. tostring(cSpec.Slot),
				Vector3.new(0.095, 2.74, 2.74),
				baseCF * CFrame.new(cSpec.X, 0.058, cSpec.Z) * CFrame.Angles(0, 0, math.rad(90)),
				SQUAD_OPEN_SLATE,
				Enum.Material.Metal
			)
			ringPart.Shape = Enum.PartType.Cylinder
			ringPart.Transparency = 0.18

			local innerDisc = makeSquadPart(
				boothModel,
				"PlayerReadyInner_" .. tostring(cSpec.Slot),
				Vector3.new(0.105, 2.22, 2.22),
				baseCF * CFrame.new(cSpec.X, 0.064, cSpec.Z) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(14, 18, 26),
				Enum.Material.Slate
			)
			innerDisc.Shape = Enum.PartType.Cylinder

			local labelTile = makeSquadPart(
				boothModel,
				"PlayerReadyLabelTile_" .. tostring(cSpec.Slot),
				Vector3.new(1.70, 0.02, 1.24),
				baseCF * CFrame.new(cSpec.X, 0.125, cSpec.Z),
				Color3.fromRGB(14, 18, 26),
				Enum.Material.SmoothPlastic
			)
			labelTile.Transparency = 1

			local tileGui = Instance.new("SurfaceGui")
			tileGui.Name = "ReadySlotFloorGui"
			tileGui.Face = Enum.NormalId.Top
			tileGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			tileGui.PixelsPerStud = 48
			tileGui.LightInfluence = 0
			tileGui.MaxDistance = 110
			tileGui.Parent = labelTile

			local badgeLbl = Instance.new("TextLabel")
			badgeLbl.Name = "SlotBadgeLabel"
			badgeLbl.Size = UDim2.fromScale(1, 1)
			badgeLbl.BackgroundTransparency = 1
			badgeLbl.Font = Enum.Font.GothamBlack
			badgeLbl.Text = tostring(cSpec.Slot)
			badgeLbl.TextColor3 = COL_FASCIA_SILVER
			badgeLbl.TextScaled = true
			badgeLbl.Rotation = 180
			badgeLbl.Parent = tileGui

			table.insert(readyCircles, {
				Ring = ringPart,
				BadgeLabel = badgeLbl,
			})
		end

		-- Sleek 13.5 x 9.5 x 13.5 Brushed-Titanium Drop-Bay Boarding Portal Frame
		local cornerCoords = {
			{ Tag = "FL", X = -halfX, Z = halfZ },
			{ Tag = "FR", X = halfX, Z = halfZ },
			{ Tag = "RL", X = -halfX, Z = -halfZ },
			{ Tag = "RR", X = halfX, Z = -halfZ },
		}
		for _, c in ipairs(cornerCoords) do
			local pillar = makeSquadPart(
				boothModel,
				"SquadPortalPillar_" .. c.Tag,
				Vector3.new(0.76, pillarHeight, 0.76),
				baseCF * CFrame.new(c.X, pillarHeight * 0.5 + 0.04, c.Z),
				brushedTitanium,
				Enum.Material.Metal
			)
			pillar.Reflectance = 0.18

			local pillarBase = makeSquadPart(
				boothModel,
				"SquadPortalPillarBase_" .. c.Tag,
				Vector3.new(1.08, 0.48, 1.08),
				baseCF * CFrame.new(c.X, 0.28, c.Z),
				darkSteel,
				Enum.Material.Metal
			)
			pillarBase.Reflectance = 0.12

			local statusRib = makeSquadPart(
				boothModel,
				"SquadPillarStatus_" .. c.Tag,
				Vector3.new(0.12, pillarHeight - 1.4, 0.12),
				baseCF * CFrame.new(c.X * 0.94, pillarHeight * 0.5 + 0.04, c.Z * 0.94),
				COL_FASCIA_AMBER,
				Enum.Material.Neon
			)
			statusRib.Transparency = 0.34
			table.insert(perimeterStrips, statusRib)
		end

		for _, zBeam in ipairs({ -halfZ, halfZ }) do
			local headerBeam = makeSquadPart(
				boothModel,
				if zBeam > 0 then "SquadHeaderBeamSouth" else "SquadHeaderBeamNorth",
				Vector3.new(frameWidth, 0.78, 0.78),
				baseCF * CFrame.new(0, pillarHeight + 0.04, zBeam),
				darkSteel,
				Enum.Material.Metal
			)
			headerBeam.Reflectance = 0.16
		end
		for _, xBeam in ipairs({ -halfX, halfX }) do
			local sideBeam = makeSquadPart(
				boothModel,
				if xBeam < 0 then "SquadTopTieWest" else "SquadTopTieEast",
				Vector3.new(0.68, 0.68, frameDepth),
				baseCF * CFrame.new(xBeam, pillarHeight + 0.04, 0),
				brushedTitanium,
				Enum.Material.Metal
			)
			sideBeam.Reflectance = 0.18
		end

		local holoRoof = makeSquadPart(
			boothModel,
			"SquadHoloPortalCanopy",
			Vector3.new(frameWidth - 1.4, 0.10, frameDepth - 1.4),
			baseCF * CFrame.new(0, pillarHeight - 0.10, 0),
			Color3.fromRGB(224, 232, 242),
			Enum.Material.Glass
		)
		holoRoof.Transparency = 0.80

		-- Sleek translucent vertical energy-field boarding curtain across the front +Z boarding portal arch
		local portalEnergyField = makeSquadPart(
			boothModel,
			"SquadPortalEnergyField",
			Vector3.new(frameWidth - 1.56, pillarHeight - 0.72, 0.07),
			baseCF * CFrame.new(0, (pillarHeight - 0.72) * 0.5 + 0.08, halfZ),
			spec.Accent,
			Enum.Material.Neon
		)
		portalEnergyField.Transparency = 0.84
		portalEnergyField.CanCollide = false

		-- Invisible hardware .Touched sensor zone covering the chamber + front step-in threshold
		local squadSensorZone = makeAnchoredPart(
			boothModel,
			"SquadBoothSensorZone",
			Vector3.new(14.4, 8.5, 11.6),
			baseCF * CFrame.new(0, 4.3, 0.62),
			spec.Accent,
			Enum.Material.SmoothPlastic
		)
		squadSensorZone.Transparency = 1
		squadSensorZone.CanCollide = false
		squadSensorZone.CanQuery = false
		squadSensorZone.CanTouch = true
		squadSensorZone.CastShadow = false
		squadSensorZone.Touched:Connect(function(hit: BasePart)
			local hitModel = hit:FindFirstAncestorOfClass("Model")
			if hitModel and Players:GetPlayerFromCharacter(hitModel) then
				if triggerImmediateBoothEvalRef then
					triggerImmediateBoothEvalRef()
				end
			end
		end)

		local portalLight = Instance.new("PointLight")
		portalLight.Name = "SquadPortalGlow"
		portalLight.Color = Color3.fromRGB(244, 242, 236)
		portalLight.Brightness = 0.95
		portalLight.Range = 20
		portalLight.Shadows = false
		portalLight.Parent = holoRoof

		-- ONE single crisp high-contrast overhead SurfaceGui LED board (#0B0E14 background, pure white title, amber/emerald status pill)
		local signWorldPos = (baseCF * CFrame.new(0, pillarHeight + 1.65, halfZ + 0.18)).Position
		local signBoard = makeSquadPart(
			boothModel,
			"SquadOverheadSignBoard",
			Vector3.new(13.0, 2.95, 0.36),
			CFrame.lookAt(signWorldPos, signWorldPos + Vector3.new(0, 0, 1)),
			COL_FASCIA_OBSIDIAN,
			Enum.Material.Metal
		)

		local sg = Instance.new("SurfaceGui")
		sg.Name = "SquadSignSurfaceGui_Front"
		sg.Face = Enum.NormalId.Front
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 48
		sg.MaxDistance = 215
		sg.LightInfluence = 0
		sg.AlwaysOnTop = false
		sg.Parent = signBoard

		local card = Instance.new("Frame")
		card.Name = "SquadSignCard"
		card.Size = UDim2.fromScale(1, 1)
		card.BackgroundColor3 = COL_FASCIA_OBSIDIAN
		card.BackgroundTransparency = 0.02
		card.BorderSizePixel = 0
		card.Parent = sg

		local cStroke = Instance.new("UIStroke")
		cStroke.Color = COL_FASCIA_BORDER
		cStroke.Thickness = 2
		cStroke.Parent = card

		local topSpine = Instance.new("Frame")
		topSpine.Name = "WarmGoldTopSpine"
		topSpine.Size = UDim2.new(1, 0, 0, 4)
		topSpine.BackgroundColor3 = COL_FASCIA_AMBER
		topSpine.BorderSizePixel = 0
		topSpine.Parent = card

		local topTitle = Instance.new("TextLabel")
		topTitle.Name = "SquadTopTitleLabel"
		topTitle.Size = UDim2.fromScale(0.92, 0.48)
		topTitle.Position = UDim2.fromScale(0.04, 0.08)
		topTitle.BackgroundTransparency = 1
		topTitle.Font = Enum.Font.GothamBlack
		topTitle.Text = string.format("SQUAD POD #%d", spec.Index)
		topTitle.TextColor3 = COL_FASCIA_WHITE
		topTitle.TextScaled = true
		topTitle.Parent = card

		local statusPill = Instance.new("Frame")
		statusPill.Name = "SquadStatusPill"
		statusPill.Size = UDim2.fromScale(0.88, 0.34)
		statusPill.Position = UDim2.fromScale(0.06, 0.58)
		statusPill.BackgroundColor3 = SQUAD_EMERALD
		statusPill.BorderSizePixel = 0
		statusPill.Parent = card
		local pCorner = Instance.new("UICorner")
		pCorner.CornerRadius = UDim.new(0.26, 0)
		pCorner.Parent = statusPill

		local statusLbl = Instance.new("TextLabel")
		statusLbl.Name = "StatusPillLabel"
		statusLbl.Size = UDim2.fromScale(0.94, 0.84)
		statusLbl.Position = UDim2.fromScale(0.03, 0.08)
		statusLbl.BackgroundTransparency = 1
		statusLbl.Font = Enum.Font.GothamBlack
		statusLbl.Text = "WALK IN TO CREATE SQUAD (1-4)"
		statusLbl.TextColor3 = COL_FASCIA_OBSIDIAN
		statusLbl.TextScaled = true
		statusLbl.Parent = statusPill

		local signVisuals: { SquadSignVisualPair } = {
			{
				TitleLabel = topTitle,
				StatusLabel = statusLbl,
				StatusBg = statusPill,
				BorderStroke = cStroke,
			},
		}

		local promptAnchor = makeSquadPart(
			boothModel,
			"SquadDeployPromptAnchor",
			Vector3.new(0.8, 0.8, 0.8),
			baseCF * CFrame.new(0, 3.3, -0.3),
			spec.Accent,
			Enum.Material.SmoothPlastic
		)
		promptAnchor.Transparency = 1

		local deployPrompt = Instance.new("ProximityPrompt")
		deployPrompt.Name = "SquadDeployBoothPrompt"
		deployPrompt.Enabled = false
		deployPrompt.ObjectText = string.format("SQUAD POD #%d (0/4)", spec.Index)
		deployPrompt.ActionText = "START NOW"
		deployPrompt.KeyboardKeyCode = Enum.KeyCode.E
		deployPrompt.GamepadKeyCode = Enum.KeyCode.ButtonX
		deployPrompt.MaxActivationDistance = 7.0
		deployPrompt.RequiresLineOfSight = false
		deployPrompt.HoldDuration = 0
		deployPrompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
		deployPrompt.Parent = promptAnchor

		local boothIdx = spec.Index
		deployPrompt.Triggered:Connect(function(player: Player)
			local targetBooth = activeSquadBooths[boothIdx]
			if targetBooth and targetBooth.State == "Countdown" and targetBooth.HostUserId == player.UserId then
				if deploySquadBoothRef then
					deploySquadBoothRef(boothIdx)
				end
			end
		end)

		local runtimeBooth: SquadMatchmakingBoothRuntime = {
			BoothIndex = spec.Index,
			ModelName = spec.Name,
			SquadTitle = spec.Title,
			Center = Vector3.new(spec.X, groundY, spec.Z),
			GroundY = groundY,
			BaseAccent = spec.Accent,
			SignVisuals = signVisuals,
			ReadyCircles = readyCircles,
			PerimeterStrips = perimeterStrips,
			ApproachChevrons = approachChevrons,
			PortalEnergyField = portalEnergyField,
			JoinRing = joinRing,
			DeployPrompt = deployPrompt,
			Occupants = {},
			State = "Idle",
			HostUserId = 0,
			MaxPlayers = 0,
			ConfiguringElapsed = 0,
			CountdownRemaining = -1,
			LastCount = 0,
			FullFlashUntil = 0,
		}
		refreshSquadBoothVisuals(runtimeBooth)
		table.insert(activeSquadBooths, runtimeBooth)
	end
end

local function buildCommandLobbyBase(): Model
	local existing = Workspace:FindFirstChild("CommandLobbyBase")
	if existing and existing:IsA("Model") then
		return existing
	end
	if existing then
		existing:Destroy()
	end

	local lobbyModel = Instance.new("Model")
	lobbyModel.Name = "CommandLobbyBase"
	lobbyModel:SetAttribute("LobbyCenter", SKY_LOBBY_CENTER)
	lobbyModel:SetAttribute("FloorTopY", SKY_LOBBY_FLOOR_TOP_Y)
	lobbyModel:SetAttribute("CeilingY", SKY_LOBBY_CEILING_Y)
	lobbyModel.Parent = Workspace

	table.clear(skyHoloThreatSpinParts)
	table.clear(skyFloorGuidePulseParts)

	-- Disciplined High-Contrast Architectural Palette (ZERO rainbow neon lines!)
	local slateFloorCol = Color3.fromRGB(46, 52, 62)
	local darkSteelInlayCol = Color3.fromRGB(30, 35, 44)
	local warmBrassCol = COL_ARCH_BRASS -- Color3.fromRGB(218, 158, 52), Material = Metal
	local roofGunmetalCol = Color3.fromRGB(26, 31, 40)
	local skylightDiffuserCol = Color3.fromRGB(224, 232, 242)
	local wallSlateCol = Color3.fromRGB(38, 44, 54)
	local columnSteelCol = Color3.fromRGB(28, 33, 42)
	local brushedRailCol = Color3.fromRGB(96, 108, 124)

	local function makeDecorPart(
		parent: Instance,
		name: string,
		size: Vector3,
		cf: CFrame,
		color: Color3,
		material: Enum.Material
	): Part
		local p = makeAnchoredPart(parent, name, size, cf, color, material)
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		return p
	end

	-- 1) Soaring 156 x 136 Orbital Concourse Floor (X in [-78, +78], Z in [366, 502], GroundY = 320.4)
	local hangarFloor = makeAnchoredPart(
		lobbyModel,
		"HangarDeckFloor",
		Vector3.new(156, 2.4, 136),
		CFrame.new(0, 319.2, 434.0),
		slateFloorCol,
		Enum.Material.Concrete
	)
	hangarFloor.CanCollide = true
	lobbyModel.PrimaryPart = hangarFloor

	-- Brushed dark-steel structural border inlays & warm architectural brass trim accents (ZERO rainbow neon!)
	for _, gx in ipairs({ -48.0, -24.0, 0.0, 24.0, 48.0 }) do
		local zSeam = makeDecorPart(
			lobbyModel,
			"FloorSteelInlayZ_" .. tostring(math.round(gx)),
			Vector3.new(0.45, 0.02, 128.0),
			CFrame.new(gx, SKY_LOBBY_FLOOR_TOP_Y + 0.006, 434.0),
			darkSteelInlayCol,
			Enum.Material.Metal
		)
		zSeam.Reflectance = 0.08
	end
	for _, gz in ipairs({ 384.0, 408.0, 434.0, 460.0, 484.0 }) do
		local xSeam = makeDecorPart(
			lobbyModel,
			"FloorSteelInlayX_" .. tostring(math.round(gz)),
			Vector3.new(146.0, 0.02, 0.45),
			CFrame.new(0.0, SKY_LOBBY_FLOOR_TOP_Y + 0.006, gz),
			darkSteelInlayCol,
			Enum.Material.Metal
		)
		xSeam.Reflectance = 0.08
	end

	-- Grand Promenade Brass Border Frame around the central concourse
	for _, sx in ipairs({ -36.0, 36.0 }) do
		local brassRun = makeDecorPart(
			lobbyModel,
			"PromenadeBrassTrimZ_" .. tostring(math.round(sx)),
			Vector3.new(0.20, 0.025, 104.0),
			CFrame.new(sx, SKY_LOBBY_FLOOR_TOP_Y + 0.009, 436.0),
			warmBrassCol,
			Enum.Material.Metal
		)
		brassRun.Reflectance = 0.22
	end
	for _, sz in ipairs({ 384.0, 488.0 }) do
		local brassCross = makeDecorPart(
			lobbyModel,
			"PromenadeBrassTrimX_" .. tostring(math.round(sz)),
			Vector3.new(72.2, 0.025, 0.20),
			CFrame.new(0.0, SKY_LOBBY_FLOOR_TOP_Y + 0.009, sz),
			warmBrassCol,
			Enum.Material.Metal
		)
		brassCross.Reflectance = 0.22
	end

	-- Spawn Arrival Medallion at (0, 320.4, 480.0) in dark steel & warm architectural brass
	local spawnOuterBrass = makeDecorPart(
		lobbyModel,
		"SpawnArrivalMedallionRing",
		Vector3.new(0.03, 14.4, 14.4),
		CFrame.new(0, SKY_LOBBY_FLOOR_TOP_Y + 0.010, SKY_LOBBY_SPAWN_Z) * CFrame.Angles(0, 0, math.rad(90)),
		warmBrassCol,
		Enum.Material.Metal
	)
	spawnOuterBrass.Shape = Enum.PartType.Cylinder
	spawnOuterBrass.Reflectance = 0.24

	local spawnInnerSteel = makeDecorPart(
		lobbyModel,
		"SpawnArrivalMedallionInner",
		Vector3.new(0.036, 13.5, 13.5),
		CFrame.new(0, SKY_LOBBY_FLOOR_TOP_Y + 0.013, SKY_LOBBY_SPAWN_Z) * CFrame.Angles(0, 0, math.rad(90)),
		darkSteelInlayCol,
		Enum.Material.Metal
	)
	spawnInnerSteel.Shape = Enum.PartType.Cylinder
	spawnInnerSteel.Reflectance = 0.10

	-- 1B) Color-Coded Concourse Floor Wayfinding Guide Strips (Flush CanCollide=false channels: Emerald -> Squad Pods, Amber -> Shop Booths)
	local floorGuidesFolder = Instance.new("Folder")
	floorGuidesFolder.Name = "ConcourseFloorWayfindingStrips"
	floorGuidesFolder.Parent = lobbyModel

	local function addFloorGuideRun(
		tag: string,
		centerX: number,
		centerZ: number,
		lenX: number,
		lenZ: number,
		glowColor: Color3
	)
		local tray = makeDecorPart(
			floorGuidesFolder,
			"FloorGuideSteelChannel_" .. tag,
			Vector3.new(lenX + 0.34, 0.024, lenZ + 0.34),
			CFrame.new(centerX, SKY_LOBBY_FLOOR_TOP_Y + 0.012, centerZ),
			darkSteelInlayCol,
			Enum.Material.Metal
		)
		tray.Reflectance = 0.10

		local strip = makeDecorPart(
			floorGuidesFolder,
			"FloorGuideGlowStrip_" .. tag,
			Vector3.new(lenX, 0.030, lenZ),
			CFrame.new(centerX, SKY_LOBBY_FLOOR_TOP_Y + 0.017, centerZ),
			glowColor,
			Enum.Material.Neon
		)
		strip.Transparency = 0.24
		table.insert(skyFloorGuidePulseParts, strip)
	end

	local function addFloorMicroChevron(tag: string, posX: number, posZ: number, yawDeg: number, glowColor: Color3)
		local baseCF = CFrame.new(posX, SKY_LOBBY_FLOOR_TOP_Y + 0.022, posZ) * CFrame.Angles(0, math.rad(yawDeg), 0)
		for _, sideSign in ipairs({ -1, 1 }) do
			local wing = makeDecorPart(
				floorGuidesFolder,
				string.format("FloorGuideChevron_%s_%s", tag, if sideSign < 0 then "L" else "R"),
				Vector3.new(0.86, 0.032, 0.18),
				baseCF * CFrame.new(sideSign * 0.38, 0, 0) * CFrame.Angles(0, math.rad(-sideSign * 28), 0),
				glowColor,
				Enum.Material.Neon
			)
			wing.Transparency = 0.18
			table.insert(skyFloorGuidePulseParts, wing)
		end
	end

	-- Emerald Squad Deploy Guide Lanes from Spawn Medallion (Z=472.5) around Central Table (|X|=14.0) straight to Squad Pods 1..3!
	addFloorGuideRun("SquadSpawnHeader", 0.0, 472.5, 28.4, 0.36, SQUAD_EMERALD)
	for _, sideSign in ipairs({ -1, 1 }) do
		local sTag = if sideSign < 0 then "W" else "E"
		local laneX = sideSign * 14.0
		addFloorGuideRun("SquadMainLane_" .. sTag, laneX, 434.0, 0.36, 77.0, SQUAD_EMERALD)
		for cIdx, cz in ipairs({ 463.0, 446.0, 422.0, 405.0 }) do
			addFloorMicroChevron(string.format("SquadLane_%s_%d", sTag, cIdx), laneX, cz, 0, SQUAD_EMERALD)
		end
	end
	addFloorGuideRun("SquadNorthCrossHeader", 0.0, 395.5, 64.4, 0.36, SQUAD_EMERALD)
	for podIdx, podX in ipairs({ -32.0, 0.0, 32.0 }) do
		addFloorGuideRun("SquadPodSpur_" .. tostring(podIdx), podX, 392.4, 0.42, 6.2, SQUAD_EMERALD)
		addFloorMicroChevron("SquadPodSpurChev_" .. tostring(podIdx), podX, 391.8, 0, SQUAD_EMERALD)
	end

	-- Warm-Amber Gear & Vehicle Shop Guide Lanes from Spawn Concourse (Z=470.5) out along |X|=35.5 to all 4 Shop Booth Rings!
	for _, sideSign in ipairs({ -1, 1 }) do
		local sTag = if sideSign < 0 then "West" else "East"
		local outerX = sideSign * 35.5
		addFloorGuideRun("ShopSpawnFeed_" .. sTag, sideSign * 24.75, 470.5, 21.5, 0.32, COL_FASCIA_AMBER)
		addFloorGuideRun("ShopWingSpine_" .. sTag, outerX, 441.25, 0.34, 58.5, COL_FASCIA_AMBER)
		for bIdx, shopZ in ipairs({ 454.0, 412.0 }) do
			addFloorGuideRun(
				string.format("ShopPadBranch_%s_%d", sTag, bIdx),
				sideSign * 39.4,
				shopZ,
				7.8,
				0.36,
				COL_FASCIA_AMBER
			)
			addFloorMicroChevron(
				string.format("ShopPadChev_%s_%d", sTag, bIdx),
				sideSign * 41.2,
				shopZ,
				if sideSign < 0 then 90 else -90,
				COL_FASCIA_AMBER
			)
		end
	end

	-- 2) Double-Height Ceiling (Y = 354.4, 34 studs overhead!) with Sculpted 3D Steel Roof Trusses & 4 Daylight Skylight Bays
	local ceiling = makeAnchoredPart(
		lobbyModel,
		"HangarCeiling",
		Vector3.new(156, 2.0, 136),
		CFrame.new(0, SKY_LOBBY_CEILING_Y + 1.0, 434.0),
		roofGunmetalCol,
		Enum.Material.Metal
	)
	ceiling.Reflectance = 0.06
	ceiling.CanCollide = true

	-- 5 Sculpted 3D Structural Steel Hangar Arch Ribs & Roof Trusses spanning X in [-76, +76]
	for tIdx, tz in ipairs({ 372.0, 403.0, 434.0, 465.0, 496.0 }) do
		local topChord = makeDecorPart(
			lobbyModel,
			"RoofTrussTopChord_" .. tostring(tIdx),
			Vector3.new(152.0, 0.75, 1.8),
			CFrame.new(0, SKY_LOBBY_CEILING_Y - 0.38, tz),
			roofGunmetalCol,
			Enum.Material.Metal
		)
		topChord.Reflectance = 0.10

		local botChord = makeDecorPart(
			lobbyModel,
			"RoofTrussBottomChord_" .. tostring(tIdx),
			Vector3.new(152.0, 0.65, 1.4),
			CFrame.new(0, SKY_LOBBY_CEILING_Y - 3.10, tz),
			roofGunmetalCol,
			Enum.Material.Metal
		)
		botChord.Reflectance = 0.12

		-- Sculpted 3D Hangar Portal Arch Rib Haunches, Knee Braces & Brass Crown Keystone (22+ studs overhead!)
		local crownKeystone = makeDecorPart(
			lobbyModel,
			"HangarArchCrownKeystone_" .. tostring(tIdx),
			Vector3.new(6.8, 1.35, 2.15),
			CFrame.new(0, SKY_LOBBY_CEILING_Y - 3.55, tz),
			darkSteelInlayCol,
			Enum.Material.Metal
		)
		crownKeystone.Reflectance = 0.16
		makeDecorPart(
			lobbyModel,
			"HangarArchCrownBrassPlate_" .. tostring(tIdx),
			Vector3.new(4.4, 0.22, 2.26),
			CFrame.new(0, SKY_LOBBY_CEILING_Y - 4.18, tz),
			warmBrassCol,
			Enum.Material.Metal
		).Reflectance = 0.26

		for _, archSign in ipairs({ -1, 1 }) do
			local aTag = if archSign < 0 then "L" else "R"
			local upperArchRib = makeDecorPart(
				lobbyModel,
				string.format("HangarArchUpperRib_%d_%s", tIdx, aTag),
				Vector3.new(20.5, 1.15, 1.75),
				CFrame.new(archSign * 54.5, SKY_LOBBY_CEILING_Y - 4.65, tz)
					* CFrame.Angles(0, 0, math.rad(-archSign * 11.5)),
				roofGunmetalCol,
				Enum.Material.Metal
			)
			upperArchRib.Reflectance = 0.12

			local lowerKneeHaunch = makeDecorPart(
				lobbyModel,
				string.format("HangarArchKneeHaunch_%d_%s", tIdx, aTag),
				Vector3.new(14.6, 1.35, 1.95),
				CFrame.new(archSign * 69.2, SKY_LOBBY_CEILING_Y - 8.75, tz)
					* CFrame.Angles(0, 0, math.rad(-archSign * 32.0)),
				darkSteelInlayCol,
				Enum.Material.Metal
			)
			lowerKneeHaunch.Reflectance = 0.14

			makeDecorPart(
				lobbyModel,
				string.format("HangarArchBrassGusset_%d_%s", tIdx, aTag),
				Vector3.new(2.4, 0.24, 2.05),
				CFrame.new(archSign * 63.8, SKY_LOBBY_CEILING_Y - 6.45, tz)
					* CFrame.Angles(0, 0, math.rad(-archSign * 21.0)),
				warmBrassCol,
				Enum.Material.Metal
			).Reflectance = 0.24
		end

		for wx = -66, 66, 22 do
			makeDecorPart(
				lobbyModel,
				string.format("RoofTrussPost_%d_%d", tIdx, wx + 80),
				Vector3.new(0.65, 2.2, 1.1),
				CFrame.new(wx, SKY_LOBBY_CEILING_Y - 1.75, tz),
				roofGunmetalCol,
				Enum.Material.Metal
			)
			if wx < 66 then
				local diag = makeDecorPart(
					lobbyModel,
					string.format("RoofTrussDiag_%d_%d", tIdx, wx + 80),
					Vector3.new(22.2, 0.38, 0.85),
					CFrame.new(wx + 11.0, SKY_LOBBY_CEILING_Y - 1.75, tz)
						* CFrame.Angles(0, 0, math.rad(if (wx / 22) % 2 == 0 then 6.2 else -6.2)),
					darkSteelInlayCol,
					Enum.Material.Metal
				)
				diag.Reflectance = 0.10
			end
		end
	end

	-- Longitudinal Roof Purlins dividing the skylight bays cleanly
	for pIdx, px in ipairs({ -52.0, -24.0, 0.0, 24.0, 52.0 }) do
		makeDecorPart(
			lobbyModel,
			"RoofLongitudinalPurlin_" .. tostring(pIdx),
			Vector3.new(1.25, 1.6, 132.0),
			CFrame.new(px, SKY_LOBBY_CEILING_Y - 0.82, 434.0),
			roofGunmetalCol,
			Enum.Material.Metal
		)
	end

	-- 4 Recessed Daylight Architectural Skylight Bays + Suspended 3D Ceiling Light Bays + Balanced Warm-Neutral PointLights
	for bayIdx, bayZ in ipairs({ 387.5, 418.5, 449.5, 480.5 }) do
		makeDecorPart(
			lobbyModel,
			"DaylightSkylightDiffuser_" .. tostring(bayIdx),
			Vector3.new(100.0, 0.16, 23.0),
			CFrame.new(0, SKY_LOBBY_CEILING_Y - 0.10, bayZ),
			skylightDiffuserCol,
			Enum.Material.SmoothPlastic
		)
		for louverIdx = -2, 2 do
			makeDecorPart(
				lobbyModel,
				string.format("SkylightBaffle_%d_%d", bayIdx, louverIdx + 3),
				Vector3.new(99.6, 0.55, 0.35),
				CFrame.new(0, SKY_LOBBY_CEILING_Y - 0.42, bayZ + louverIdx * 4.6),
				roofGunmetalCol,
				Enum.Material.Metal
			)
		end

		for lxIdx, lx in ipairs({ -30.0, 0.0, 30.0 }) do
			local fixtureHousing = makeDecorPart(
				lobbyModel,
				string.format("CeilingLightBayHousing_%d_%d", bayIdx, lxIdx),
				Vector3.new(14.5, 0.48, 2.2),
				CFrame.new(lx, SKY_LOBBY_CEILING_Y - 3.35, bayZ),
				darkSteelInlayCol,
				Enum.Material.Metal
			)
			fixtureHousing.Reflectance = 0.14

			local ledStrip = makeDecorPart(
				lobbyModel,
				string.format("CeilingLightBayEmitter_%d_%d", bayIdx, lxIdx),
				Vector3.new(13.6, 0.12, 1.35),
				CFrame.new(lx, SKY_LOBBY_CEILING_Y - 3.62, bayZ),
				Color3.fromRGB(238, 244, 252),
				Enum.Material.Neon
			)
			ledStrip.Transparency = 0.18

			if lx ~= 0.0 then
				local lightHost = makeDecorPart(
					lobbyModel,
					string.format("SkylightLightHost_%d_%d", bayIdx, lxIdx),
					Vector3.new(0.6, 0.2, 0.6),
					CFrame.new(lx, SKY_LOBBY_CEILING_Y - 2.2, bayZ),
					skylightDiffuserCol,
					Enum.Material.SmoothPlastic
				)
				lightHost.Transparency = 1

				local pl = Instance.new("PointLight")
				pl.Name = "AtriumSkylightLight"
				pl.Color = Color3.fromRGB(242, 245, 250)
				pl.Brightness = 1.15
				pl.Range = 54
				pl.Shadows = false
				pl.Parent = lightHost
			end
		end
	end

	-- 3) Perimeter Walls (Left X = -77.2, Right X = +77.2, South Z = 501.2) + Sculpted Structural Columns
	local wallCenterY = (SKY_LOBBY_FLOOR_TOP_Y + SKY_LOBBY_CEILING_Y) * 0.5 -- 337.4
	local wallHeight = SKY_LOBBY_CEILING_Y - SKY_LOBBY_FLOOR_TOP_Y -- 34.0

	for _, sideSign in ipairs({ -1, 1 }) do
		local sideTag = if sideSign < 0 then "Left" else "Right"
		local wallX = sideSign * 77.2
		local wall = makeAnchoredPart(
			lobbyModel,
			"HangarWall" .. sideTag,
			Vector3.new(1.6, wallHeight, 136.0),
			CFrame.new(wallX, wallCenterY, 434.0),
			wallSlateCol,
			Enum.Material.Slate
		)
		wall.CanCollide = true

		local colX = sideSign * 75.7
		for cIdx, cz in ipairs({ 372.0, 393.0, 434.0, 475.0, 496.0 }) do
			local col = makeDecorPart(
				lobbyModel,
				string.format("AtriumSideColumn%s_%d", sideTag, cIdx),
				Vector3.new(1.6, wallHeight, 2.2),
				CFrame.new(colX, wallCenterY, cz),
				columnSteelCol,
				Enum.Material.Metal
			)
			col.Reflectance = 0.10

			local cap = makeDecorPart(
				lobbyModel,
				string.format("AtriumSideColumnBrass%s_%d", sideTag, cIdx),
				Vector3.new(1.72, 0.28, 2.32),
				CFrame.new(colX, SKY_LOBBY_FLOOR_TOP_Y + 14.5, cz),
				warmBrassCol,
				Enum.Material.Metal
			)
			cap.Reflectance = 0.24
		end

		-- Recessed Armored Sky-Observation Perimeter Window Bays in the open North/South wing alcoves (Z = 382.5 & Z = 485.5, clear of Shop Booths!)
		for wBayIdx, wBayZ in ipairs({ 382.5, 485.5 }) do
			local bayX = sideSign * 76.15
			local skyGlass = makeDecorPart(
				lobbyModel,
				string.format("SideArmoredObservationGlass%s_%d", sideTag, wBayIdx),
				Vector3.new(0.32, 18.5, 16.4),
				CFrame.new(bayX, SKY_LOBBY_FLOOR_TOP_Y + 13.0, wBayZ),
				Color3.fromRGB(148, 184, 214),
				Enum.Material.Glass
			)
			skyGlass.Transparency = 0.42
			skyGlass.Reflectance = 0.14

			makeDecorPart(
				lobbyModel,
				string.format("SideObservationArmoredSill%s_%d", sideTag, wBayIdx),
				Vector3.new(1.15, 0.72, 17.6),
				CFrame.new(sideSign * 75.85, SKY_LOBBY_FLOOR_TOP_Y + 3.45, wBayZ),
				roofGunmetalCol,
				Enum.Material.Metal
			).Reflectance = 0.12

			makeDecorPart(
				lobbyModel,
				string.format("SideObservationArmoredHeader%s_%d", sideTag, wBayIdx),
				Vector3.new(1.15, 0.85, 17.6),
				CFrame.new(sideSign * 75.85, SKY_LOBBY_FLOOR_TOP_Y + 22.55, wBayZ),
				roofGunmetalCol,
				Enum.Material.Metal
			).Reflectance = 0.12

			for mSub = -1, 1 do
				makeDecorPart(
					lobbyModel,
					string.format("SideObservationMullion%s_%d_%d", sideTag, wBayIdx, mSub + 2),
					Vector3.new(0.88, 19.2, 0.52),
					CFrame.new(sideSign * 75.92, SKY_LOBBY_FLOOR_TOP_Y + 13.0, wBayZ + mSub * 5.4),
					darkSteelInlayCol,
					Enum.Material.Metal
				).Reflectance = 0.14
			end
		end
	end

	local southWall = makeAnchoredPart(
		lobbyModel,
		"HangarWallSouthBack",
		Vector3.new(156.0, wallHeight, 1.6),
		CFrame.new(0, wallCenterY, 501.2),
		wallSlateCol,
		Enum.Material.Slate
	)
	southWall.CanCollide = true

	for cIdx, cx in ipairs({ -66.0, -44.0, -22.0, 0.0, 22.0, 44.0, 66.0 }) do
		local sCol = makeDecorPart(
			lobbyModel,
			"AtriumSouthColumn_" .. tostring(cIdx),
			Vector3.new(2.2, wallHeight, 1.6),
			CFrame.new(cx, wallCenterY, 499.7),
			columnSteelCol,
			Enum.Material.Metal
		)
		sCol.Reflectance = 0.10
	end

	-- Raised Tactical Command Wall Screens along the South Wall (Matte #0B0E14, #2A3446 border, #F59E0B amber accent)
	local SOUTH_WALL_SCREENS = {
		{ X = -33.0, Title = "SECTOR TELEMETRY", Sub = "ORBITAL DEFENSE GRID: ONLINE  |  8 DISTRICTS MONITORED" },
		{ X = 0.0, Title = "ORBITAL DEFENSE CONCOURSE", Sub = "GEAR UP AT CONCOURSE PAVILIONS  |  BOARD SQUAD GATES NORTH" },
		{ X = 33.0, Title = "DROP-BAY STATUS", Sub = "GATES 1-3 READY  |  LEO CITY EVACUATION PERIMETERS ACTIVE" },
	}
	for sIdx, sSpec in ipairs(SOUTH_WALL_SCREENS) do
		local screenPos = Vector3.new(sSpec.X, SKY_LOBBY_FLOOR_TOP_Y + 18.5, 499.9)
		local screenPart = makeDecorPart(
			lobbyModel,
			"SouthTacticalWallScreen_" .. tostring(sIdx),
			Vector3.new(18.5, 6.2, 0.36),
			CFrame.lookAt(screenPos, screenPos + Vector3.new(0, 0, -1)),
			COL_FASCIA_OBSIDIAN,
			Enum.Material.Metal
		)
		attachSingleBuiltInShopSurfaceHeader(screenPart, sSpec.Title, sSpec.Sub, COL_FASCIA_AMBER)
	end

	-- 4) North Panoramic Observation Curtain Wall (Z = 366.8): 152 wide x 32 tall clear architectural glass (Transparency = 0.78)
	local northGlass = makeAnchoredPart(
		lobbyModel,
		"NorthPanoramicObservationGlass",
		Vector3.new(152.0, 32.0, 0.8),
		CFrame.new(0, SKY_LOBBY_FLOOR_TOP_Y + 16.8, 366.8),
		Color3.fromRGB(165, 195, 220),
		Enum.Material.Glass
	)
	northGlass.Transparency = 0.78
	northGlass.Reflectance = 0.06
	northGlass.CanCollide = true
	northGlass.CastShadow = false

	makeDecorPart(
		lobbyModel,
		"NorthWindowBottomSill",
		Vector3.new(154.0, 0.85, 1.8),
		CFrame.new(0, SKY_LOBBY_FLOOR_TOP_Y + 0.42, 366.8),
		roofGunmetalCol,
		Enum.Material.Metal
	)
	makeDecorPart(
		lobbyModel,
		"NorthWindowTopHeader",
		Vector3.new(154.0, 1.6, 1.8),
		CFrame.new(0, SKY_LOBBY_CEILING_Y - 0.8, 366.8),
		roofGunmetalCol,
		Enum.Material.Metal
	)
	makeDecorPart(
		lobbyModel,
		"NorthWindowUpperTransom",
		Vector3.new(152.0, 0.55, 1.3),
		CFrame.new(0, SKY_LOBBY_FLOOR_TOP_Y + 24.5, 366.8),
		roofGunmetalCol,
		Enum.Material.Metal
	)

	-- Dark steel structural I-beam mullions & chamfered armored blast-pillar buttresses every 22 studs framing the panoramic Leo City view
	for mIdx, mx in ipairs({ -76.0, -66.0, -44.0, -22.0, 0.0, 22.0, 44.0, 66.0, 76.0 }) do
		local web = makeDecorPart(
			lobbyModel,
			"NorthWindowIBeamWeb_" .. tostring(mIdx),
			Vector3.new(0.42, 33.2, 1.65),
			CFrame.new(mx, wallCenterY, 366.8),
			roofGunmetalCol,
			Enum.Material.Metal
		)
		web.Reflectance = 0.10
		for _, fz in ipairs({ -0.78, 0.78 }) do
			local flange = makeDecorPart(
				lobbyModel,
				string.format("NorthWindowIBeamFlange_%d_%s", mIdx, if fz < 0 then "N" else "S"),
				Vector3.new(1.05, 33.2, 0.22),
				CFrame.new(mx, wallCenterY, 366.8 + fz),
				darkSteelInlayCol,
				Enum.Material.Metal
			)
			flange.Reflectance = 0.14
		end

		-- Chamfered armored observation pillar base buttress & upper blast gusset + brass horizon collar
		makeDecorPart(
			lobbyModel,
			"NorthWindowArmoredButtress_" .. tostring(mIdx),
			Vector3.new(1.38, 5.4, 1.42),
			CFrame.new(mx, SKY_LOBBY_FLOOR_TOP_Y + 2.45, 367.55) * CFrame.Angles(math.rad(-12), 0, 0),
			columnSteelCol,
			Enum.Material.Metal
		).Reflectance = 0.14

		makeDecorPart(
			lobbyModel,
			"NorthWindowUpperGusset_" .. tostring(mIdx),
			Vector3.new(1.24, 4.2, 1.32),
			CFrame.new(mx, SKY_LOBBY_CEILING_Y - 2.65, 367.45) * CFrame.Angles(math.rad(14), 0, 0),
			columnSteelCol,
			Enum.Material.Metal
		).Reflectance = 0.14

		makeDecorPart(
			lobbyModel,
			"NorthWindowBrassTieCollar_" .. tostring(mIdx),
			Vector3.new(1.22, 0.22, 1.88),
			CFrame.new(mx, SKY_LOBBY_FLOOR_TOP_Y + 11.8, 366.92),
			warmBrassCol,
			Enum.Material.Metal
		).Reflectance = 0.24
	end

	-- Low Brushed-Steel Observation Guardrail along the North Curtain Wall
	makeDecorPart(
		lobbyModel,
		"NorthObservationGuardrailTop",
		Vector3.new(148.0, 0.22, 0.28),
		CFrame.new(0, SKY_LOBBY_FLOOR_TOP_Y + 3.25, 368.6),
		brushedRailCol,
		Enum.Material.Metal
	).Reflectance = 0.22
	makeDecorPart(
		lobbyModel,
		"NorthObservationGuardrailMid",
		Vector3.new(148.0, 0.12, 0.16),
		CFrame.new(0, SKY_LOBBY_FLOOR_TOP_Y + 1.85, 368.6),
		warmBrassCol,
		Enum.Material.Metal
	).Reflectance = 0.22
	for pIdx = -6, 6 do
		makeDecorPart(
			lobbyModel,
			"NorthGuardrailPost_" .. tostring(pIdx + 7),
			Vector3.new(0.22, 3.25, 0.22),
			CFrame.new(pIdx * 11.0, SKY_LOBBY_FLOOR_TOP_Y + 1.62, 368.6),
			darkSteelInlayCol,
			Enum.Material.Metal
		)
	end

	-- 5) Central Low-Profile 3D Holographic Leo's City Tactical Projection Table at (0, 320.4, 434.0)
	--    Low 2.45-stud waist-high table keeps spawn -> Squad Pod #2 sightline & 36-stud promenade 100% open!
	local rotundaModel = Instance.new("Model")
	rotundaModel.Name = "CentralTacticalRotunda"
	rotundaModel.Parent = lobbyModel

	local rotundaCenter = Vector3.new(0.0, SKY_LOBBY_FLOOR_TOP_Y, 434.0)

	local promenadeBrassRing = makeDecorPart(
		rotundaModel,
		"RotundaPromenadeBrassRing",
		Vector3.new(0.025, 36.0, 36.0),
		CFrame.new(rotundaCenter + Vector3.new(0, 0.008, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		warmBrassCol,
		Enum.Material.Metal
	)
	promenadeBrassRing.Shape = Enum.PartType.Cylinder
	promenadeBrassRing.Reflectance = 0.20

	local promenadeSlateDisc = makeDecorPart(
		rotundaModel,
		"RotundaPromenadeSlateDisc",
		Vector3.new(0.03, 35.4, 35.4),
		CFrame.new(rotundaCenter + Vector3.new(0, 0.010, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		slateFloorCol,
		Enum.Material.Concrete
	)
	promenadeSlateDisc.Shape = Enum.PartType.Cylinder

	local tableBaseStep = makeAnchoredPart(
		rotundaModel,
		"RotundaCommandTablePlinth",
		Vector3.new(0.45, 14.6, 14.6),
		CFrame.new(rotundaCenter + Vector3.new(0, 0.225, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		roofGunmetalCol,
		Enum.Material.Metal
	)
	tableBaseStep.Shape = Enum.PartType.Cylinder
	tableBaseStep.CanCollide = true

	local commandTable = makeAnchoredPart(
		rotundaModel,
		"RotundaCommandTable",
		Vector3.new(2.42, 13.4, 13.4),
		CFrame.new(rotundaCenter + Vector3.new(0, 1.21, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		darkSteelInlayCol,
		Enum.Material.Metal
	)
	commandTable.Shape = Enum.PartType.Cylinder
	commandTable.Reflectance = 0.14
	commandTable.CanCollide = true
	rotundaModel.PrimaryPart = commandTable

	local tableBrassBezel = makeDecorPart(
		rotundaModel,
		"RotundaTableBrassBezel",
		Vector3.new(0.22, 13.76, 13.76),
		CFrame.new(rotundaCenter + Vector3.new(0, 2.34, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		warmBrassCol,
		Enum.Material.Metal
	)
	tableBrassBezel.Shape = Enum.PartType.Cylinder
	tableBrassBezel.Reflectance = 0.26

	local tableMapPlate = makeDecorPart(
		rotundaModel,
		"RotundaTableMapSurface",
		Vector3.new(0.10, 12.4, 12.4),
		CFrame.new(rotundaCenter + Vector3.new(0, 2.45, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(12, 18, 28),
		Enum.Material.Slate
	)
	tableMapPlate.Shape = Enum.PartType.Cylinder

	-- 8 Angled Holographic Projector Emitter Pods around the Table Rim
	local holoCyan = Color3.fromRGB(78, 214, 255)
	local holoThreatAmber = Color3.fromRGB(255, 138, 42)
	local holoThreatCrimson = Color3.fromRGB(255, 72, 88)
	for emIdx = 1, 8 do
		local ang = (emIdx - 1) * (math.pi * 0.25)
		local ex = math.cos(ang) * 6.35
		local ez = 434.0 + math.sin(ang) * 6.35
		local emitterCF = CFrame.lookAt(
			Vector3.new(ex, SKY_LOBBY_FLOOR_TOP_Y + 2.50, ez),
			Vector3.new(0, SKY_LOBBY_FLOOR_TOP_Y + 3.15, 434.0)
		)
		makeDecorPart(
			rotundaModel,
			"HoloEmitterHousing_" .. tostring(emIdx),
			Vector3.new(0.68, 0.26, 0.86),
			emitterCF,
			roofGunmetalCol,
			Enum.Material.Metal
		).Reflectance = 0.18
		makeDecorPart(
			rotundaModel,
			"HoloEmitterLens_" .. tostring(emIdx),
			Vector3.new(0.38, 0.12, 0.18),
			emitterCF * CFrame.new(0, 0.08, -0.36),
			holoCyan,
			Enum.Material.Neon
		).Transparency = 0.16
	end

	-- Miniature Glowing 3D Holographic Skyline of Leo's City + 5 Safe Shelter Domes
	local mapTopY = SKY_LOBBY_FLOOR_TOP_Y + 2.50
	local iceWhiteGlass = Color3.fromRGB(162, 224, 255)
	local warmAmberGlass = Color3.fromRGB(245, 184, 72)

	local holoGridDisc = makeDecorPart(
		rotundaModel,
		"HoloCityBaseProjectionDisc",
		Vector3.new(0.04, 11.4, 11.4),
		CFrame.new(0, mapTopY + 0.02, 434.0) * CFrame.Angles(0, 0, math.rad(90)),
		holoCyan,
		Enum.Material.ForceField
	)
	holoGridDisc.Shape = Enum.PartType.Cylinder
	holoGridDisc.Transparency = 0.52

	makeDecorPart(rotundaModel, "MiniGrandAvenueNS", Vector3.new(0.55, 0.03, 10.8), CFrame.new(0, mapTopY + 0.025, 434.0), holoCyan, Enum.Material.Neon).Transparency = 0.45
	makeDecorPart(rotundaModel, "MiniGrandAvenueEW", Vector3.new(10.8, 0.03, 0.55), CFrame.new(0, mapTopY + 0.025, 434.0), holoCyan, Enum.Material.Neon).Transparency = 0.45
	for _, gridOff in ipairs({ -2.6, 2.6 }) do
		makeDecorPart(rotundaModel, "MiniSubAveNS_" .. tostring(math.round(gridOff * 10)), Vector3.new(0.18, 0.025, 9.8), CFrame.new(gridOff, mapTopY + 0.022, 434.0), holoCyan, Enum.Material.Neon).Transparency = 0.58
		makeDecorPart(rotundaModel, "MiniSubAveEW_" .. tostring(math.round(gridOff * 10)), Vector3.new(9.8, 0.025, 0.18), CFrame.new(0, mapTopY + 0.022, 434.0 + gridOff), holoCyan, Enum.Material.Neon).Transparency = 0.58
	end

	local miniShelterRing = makeDecorPart(
		rotundaModel,
		"MiniHQSafeShelterRing",
		Vector3.new(0.05, 2.1, 2.1),
		CFrame.new(0, mapTopY + 0.035, 434.5) * CFrame.Angles(0, 0, math.rad(90)),
		SQUAD_EMERALD,
		Enum.Material.Neon
	)
	miniShelterRing.Shape = Enum.PartType.Cylinder
	miniShelterRing.Transparency = 0.28

	for sIdx, sCoord in ipairs({
		Vector3.new(0.0, 0.0, 0.5),
		Vector3.new(-2.8, 0.0, 1.2),
		Vector3.new(2.8, 0.0, -1.5),
		Vector3.new(-1.9, 0.0, -2.7),
		Vector3.new(0.0, 0.0, -1.2),
	}) do
		local miniDome = makeDecorPart(
			rotundaModel,
			"MiniSafeShelterDome_" .. tostring(sIdx),
			Vector3.new(0.76, 0.56, 0.76),
			CFrame.new(sCoord.X, mapTopY + 0.18, 434.0 + sCoord.Z),
			SQUAD_EMERALD,
			Enum.Material.ForceField
		)
		miniDome.Shape = Enum.PartType.Ball
		miniDome.Transparency = 0.34
	end

	local MINI_SKYLINE_TOWERS = {
		{ X = -1.6, Z = -1.6, W = 0.84, D = 0.84, H = 2.55, Col = warmAmberGlass },
		{ X = 1.7, Z = -1.5, W = 0.92, D = 0.80, H = 2.25, Col = iceWhiteGlass },
		{ X = -2.0, Z = 1.5, W = 0.78, D = 0.92, H = 1.85, Col = iceWhiteGlass },
		{ X = 1.9, Z = 1.6, W = 0.96, D = 0.82, H = 2.05, Col = warmAmberGlass },
		{ X = 0.0, Z = -2.6, W = 0.98, D = 0.98, H = 2.95, Col = warmAmberGlass },
		{ X = -3.4, Z = -0.4, W = 0.74, D = 0.74, H = 1.55, Col = iceWhiteGlass },
		{ X = 3.4, Z = -0.4, W = 0.76, D = 0.76, H = 1.70, Col = iceWhiteGlass },
		{ X = -3.0, Z = -2.9, W = 0.70, D = 0.70, H = 1.35, Col = iceWhiteGlass },
		{ X = 2.9, Z = -3.0, W = 0.74, D = 0.70, H = 1.80, Col = iceWhiteGlass },
		{ X = -2.9, Z = 3.0, W = 0.76, D = 0.72, H = 1.30, Col = iceWhiteGlass },
		{ X = 2.8, Z = 3.1, W = 0.72, D = 0.74, H = 1.45, Col = iceWhiteGlass },
		{ X = 0.0, Z = 3.4, W = 1.10, D = 0.76, H = 1.20, Col = warmAmberGlass },
	}
	for tIdx, tw in ipairs(MINI_SKYLINE_TOWERS) do
		local tower = makeDecorPart(
			rotundaModel,
			"MiniSkylineTower_" .. tostring(tIdx),
			Vector3.new(tw.W, tw.H, tw.D),
			CFrame.new(tw.X, mapTopY + tw.H * 0.5, 434.0 + tw.Z),
			tw.Col,
			Enum.Material.ForceField
		)
		tower.Transparency = 0.28
	end

	-- Hovering Holographic Saucer Threat Ring above the Miniature Leo's City Skyline!
	skyHoloThreatBaseCF = CFrame.new(0, mapTopY + 3.05, 434.0)
	local function addHoloThreatSpinPart(
		name: string,
		size: Vector3,
		relCF: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?,
		transparency: number
	)
		local p = makeDecorPart(rotundaModel, name, size, skyHoloThreatBaseCF * relCF, color, material)
		if shape then
			p.Shape = shape
		end
		p.Transparency = transparency
		table.insert(skyHoloThreatSpinParts, {
			Part = p,
			RelOffset = relCF,
		})
	end

	addHoloThreatSpinPart(
		"HoloSaucerThreatOrbitRing",
		Vector3.new(0.08, 7.6, 7.6),
		CFrame.Angles(0, 0, math.rad(90)),
		holoThreatAmber,
		Enum.Material.Neon,
		Enum.PartType.Cylinder,
		0.32
	)
	addHoloThreatSpinPart(
		"HoloMothershipDisc",
		Vector3.new(0.32, 2.75, 2.75),
		CFrame.new(0, 0.25, -0.45) * CFrame.Angles(0, 0, math.rad(90)),
		holoThreatCrimson,
		Enum.Material.ForceField,
		Enum.PartType.Cylinder,
		0.22
	)
	addHoloThreatSpinPart(
		"HoloMothershipCommandDome",
		Vector3.new(1.25, 0.72, 1.25),
		CFrame.new(0, 0.52, -0.45),
		holoThreatAmber,
		Enum.Material.Neon,
		Enum.PartType.Ball,
		0.20
	)
	addHoloThreatSpinPart(
		"HoloMothershipTractorBeam",
		Vector3.new(2.25, 1.15, 1.15),
		CFrame.new(0, -0.95, -0.45) * CFrame.Angles(0, 0, math.rad(90)),
		holoThreatCrimson,
		Enum.Material.ForceField,
		Enum.PartType.Cylinder,
		0.62
	)
	for scoutIdx = 1, 3 do
		local sAng = (scoutIdx - 1) * ((math.pi * 2) / 3)
		local sx = math.cos(sAng) * 3.65
		local sz = math.sin(sAng) * 3.65
		addHoloThreatSpinPart(
			"HoloOrbitScoutSaucer_" .. tostring(scoutIdx),
			Vector3.new(0.16, 0.92, 0.92),
			CFrame.new(sx, 0.05, sz) * CFrame.Angles(0, 0, math.rad(90)),
			holoThreatAmber,
			Enum.Material.Neon,
			Enum.PartType.Cylinder,
			0.18
		)
	end

	local rotundaLight = Instance.new("PointLight")
	rotundaLight.Name = "RotundaHologramWarmLight"
	rotundaLight.Color = Color3.fromRGB(168, 224, 255)
	rotundaLight.Brightness = 0.95
	rotundaLight.Range = 18
	rotundaLight.Shadows = false
	rotundaLight.Parent = tableMapPlate

	-- 6) 4 Modern Stone-and-Wood Indoor Plaza Planter Benches (ONLY PartType.Ball/Cylinder foliage -- ZERO Block foliage!)
	local PLANTER_BENCH_COORDS = {
		{ X = -26.0, Z = 462.0 },
		{ X = 26.0, Z = 462.0 },
		{ X = -26.0, Z = 406.0 },
		{ X = 26.0, Z = 406.0 },
	}
	local planterStoneCol = Color3.fromRGB(58, 64, 74)
	local benchWoodCol = Color3.fromRGB(132, 92, 58)
	local soilCol = Color3.fromRGB(52, 40, 32)
	local leafDeepGreen = Color3.fromRGB(56, 106, 66)
	local leafFreshGreen = Color3.fromRGB(74, 128, 82)

	for pIdx, pCoord in ipairs(PLANTER_BENCH_COORDS) do
		local planterModel = Instance.new("Model")
		planterModel.Name = "AtriumPlanterBench_" .. tostring(pIdx)
		planterModel.Parent = lobbyModel

		local pBase = Vector3.new(pCoord.X, SKY_LOBBY_FLOOR_TOP_Y, pCoord.Z)
		local stoneBox = makeAnchoredPart(
			planterModel,
			"PlanterStoneCurb",
			Vector3.new(6.6, 2.0, 6.6),
			CFrame.new(pBase + Vector3.new(0, 1.0, 0)),
			planterStoneCol,
			Enum.Material.Slate
		)
		stoneBox.CanCollide = true
		planterModel.PrimaryPart = stoneBox

		makeDecorPart(
			planterModel,
			"PlanterBrassRim",
			Vector3.new(6.72, 0.12, 6.72),
			CFrame.new(pBase + Vector3.new(0, 2.02, 0)),
			warmBrassCol,
			Enum.Material.Metal
		)

		makeDecorPart(
			planterModel,
			"PlanterSoilBed",
			Vector3.new(5.8, 0.16, 5.8),
			CFrame.new(pBase + Vector3.new(0, 1.98, 0)),
			soilCol,
			Enum.Material.Ground
		)

		-- Wrap-around warm wood seating benches on North & South faces of the planter
		for _, bz in ipairs({ -3.95, 3.95 }) do
			local benchSeat = makeAnchoredPart(
				planterModel,
				if bz < 0 then "BenchWoodSeatNorth" else "BenchWoodSeatSouth",
				Vector3.new(6.6, 0.32, 1.35),
				CFrame.new(pBase + Vector3.new(0, 1.56, bz)),
				benchWoodCol,
				Enum.Material.WoodPlanks
			)
			benchSeat.CanCollide = true

			for _, lx in ipairs({ -2.4, 2.4 }) do
				makeDecorPart(
					planterModel,
					string.format("BenchSteelBracket_%s_%s", if bz < 0 then "N" else "S", if lx < 0 then "L" else "R"),
					Vector3.new(0.28, 1.40, 1.15),
					CFrame.new(pBase + Vector3.new(lx, 0.70, bz)),
					roofGunmetalCol,
					Enum.Material.Metal
				)
			end
		end

		-- Sculpted Indoor Tree: Cylinder trunk + 4 overlapping PartType.Ball foliage spheres (ZERO Block foliage!)
		local trunk = makeDecorPart(
			planterModel,
			"PlanterTreeTrunk",
			Vector3.new(4.8, 0.68, 0.68),
			CFrame.new(pBase + Vector3.new(0, 4.2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(98, 72, 48),
			Enum.Material.Wood
		)
		trunk.Shape = Enum.PartType.Cylinder

		local CANOPY_SPHERES = {
			{ Offset = Vector3.new(0.0, 7.1, 0.0), Diam = 4.6, Col = leafDeepGreen },
			{ Offset = Vector3.new(-1.2, 6.4, 0.9), Diam = 3.5, Col = leafFreshGreen },
			{ Offset = Vector3.new(1.3, 6.5, -0.8), Diam = 3.6, Col = leafFreshGreen },
			{ Offset = Vector3.new(0.2, 8.2, -0.3), Diam = 3.2, Col = leafDeepGreen },
		}
		for cIdx, cSpec in ipairs(CANOPY_SPHERES) do
			local foliageBall = makeDecorPart(
				planterModel,
				"PlanterFoliageCanopy_" .. tostring(cIdx),
				Vector3.new(cSpec.Diam, cSpec.Diam, cSpec.Diam),
				CFrame.new(pBase + cSpec.Offset),
				cSpec.Col,
				Enum.Material.Grass
			)
			foliageBall.Shape = Enum.PartType.Ball
		end
	end

	local initTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	lobbyModel:SetAttribute("BuiltWithMeshTemplates", initTemplates ~= nil)
	buildSkyCommandLobbyShopBooths(lobbyModel, initTemplates)
	buildSkyCommandLobbySquadChambers(lobbyModel)

	if not initTemplates then
		local conn: RBXScriptConnection? = nil
		conn = ReplicatedStorage.ChildAdded:Connect(function(ch: Instance)
			if ch.Name == "WODMeshTemplates" then
				if conn then
					conn:Disconnect()
					conn = nil
				end
				if lobbyModel.Parent and lobbyModel:GetAttribute("BuiltWithMeshTemplates") ~= true then
					lobbyModel:SetAttribute("BuiltWithMeshTemplates", true)
					-- Refresh Sky Shop pedestals with sculpted meshes while keeping ground shop pads too
					local groundPads: { ShopBoothPadRecord } = {}
					for _, p in ipairs(activeShopBoothPads) do
						if p.GroundY < 100 then
							table.insert(groundPads, p)
						end
					end
					table.clear(activeShopBoothPads)
					buildSkyCommandLobbyShopBooths(lobbyModel, ch)
					for _, gp in ipairs(groundPads) do
						table.insert(activeShopBoothPads, gp)
					end
				end
			end
		end)
	end

	return lobbyModel
end

local buildSkyCommandLobbyBase = buildCommandLobbyBase

type ShelterCitizenPlacement = {
	Name: string,
	Role: string,
	ActionMode: string,
	Offset: Vector3,
	LookOffset: Vector3,
}

local function buildShelterEmergencyVignetteProps(
	shelterModel: Model,
	sheltersFolder: Folder,
	center: Vector3,
	groundY: number,
	radius: number,
	isMainLobby: boolean,
	medStationTemplate: BasePart?,
	policeBarricadeTemplate: BasePart?
)
	-- Outer-sidewalk Emergency Evacuation Med Station (Size 7.4 x 4.6 x 5.2, CanCollide=false, CanQuery=false, CastShadow=false)
	-- For HQMainShelter, strictly placed at |X| >= 26.5, Z in [14, 34] so |X| <= 16, Z in [5, 32] HQ corridor stays 100% clear!
	local medSize = Vector3.new(7.4, 4.6, 5.2)
	local medX = if isMainLobby then 32.4 else (center.X - math.max(22.5, radius - 1.5))
	local medZ = if isMainLobby then 33.4 else (center.Z + 8.5)
	local medGroundY = sampleShelterGroundY(medX, medZ, sheltersFolder, groundY)
	local medCenter = Vector3.new(medX, medGroundY + medSize.Y * 0.5, medZ)
	local medLookAt = if isMainLobby
		then Vector3.new(0, medCenter.Y, 24.0)
		else Vector3.new(center.X, medCenter.Y, center.Z)
	local medCF = CFrame.lookAt(medCenter, medLookAt)

	local medStationPart: BasePart
	if medStationTemplate then
		medStationPart = spawnStaticMeshShell(
			medStationTemplate,
			shelterModel,
			"Shelter_EmergencyEvacMedStation",
			medSize,
			medCF
		)
	else
		local fallbackMed = makeAnchoredPart(
			shelterModel,
			"Shelter_EmergencyEvacMedStation",
			medSize,
			medCF,
			Color3.fromRGB(236, 240, 246),
			Enum.Material.SmoothPlastic
		)
		local crossBar = makeAnchoredPart(
			shelterModel,
			"EmergencyMedStationCross",
			Vector3.new(2.2, 0.55, 0.14),
			medCF * CFrame.new(0, 0.65, -medSize.Z * 0.5 - 0.04),
			Color3.fromRGB(218, 56, 52),
			Enum.Material.SmoothPlastic
		)
		crossBar.CanCollide = false
		crossBar.CanQuery = false
		crossBar.CanTouch = false
		crossBar.CastShadow = false
		medStationPart = fallbackMed
	end
	medStationPart.CanCollide = false
	medStationPart.CanQuery = false
	medStationPart.CanTouch = false
	medStationPart.CastShadow = false

	local triageLight = Instance.new("PointLight")
	triageLight.Name = "MedicalTriageWarmLight"
	triageLight.Color = Color3.fromRGB(255, 214, 158)
	triageLight.Brightness = 0.95
	triageLight.Range = 14
	triageLight.Shadows = false
	triageLight.Parent = medStationPart

	-- 2 Angled Prop_EmergencyPoliceBarricades (Size 6.6 x 3.4 x 2.4, CanCollide=false) guarding outer sidewalk approaches!
	local barSize = Vector3.new(6.6, 3.4, 2.4)
	local barricadeSpecs: { { X: number, Z: number, YawDeg: number, Suffix: string } }
	if isMainLobby then
		-- Both strictly at |X| >= 26.5, clear of FOB command bays
		barricadeSpecs = {
			{ X = -30.6, Z = 33.6, YawDeg = 28, Suffix = "W" },
			{ X = 32.4, Z = 6.6, YawDeg = -152, Suffix = "E" },
		}
	else
		local outerX = math.max(22.8, radius - 1.2)
		barricadeSpecs = {
			{ X = center.X - outerX, Z = center.Z - 9.2, YawDeg = 148, Suffix = "W" },
			{ X = center.X + outerX, Z = center.Z - 9.2, YawDeg = -148, Suffix = "E" },
		}
	end

	for _, bSpec in ipairs(barricadeSpecs) do
		local bGroundY = sampleShelterGroundY(bSpec.X, bSpec.Z, sheltersFolder, groundY)
		local bCF = CFrame.new(bSpec.X, bGroundY + barSize.Y * 0.5, bSpec.Z)
			* CFrame.Angles(0, math.rad(bSpec.YawDeg), 0)
		local barPart: BasePart
		if policeBarricadeTemplate then
			barPart = spawnStaticMeshShell(
				policeBarricadeTemplate,
				shelterModel,
				"Prop_EmergencyPoliceBarricade_" .. bSpec.Suffix,
				barSize,
				bCF
			)
		else
			barPart = makeAnchoredPart(
				shelterModel,
				"Prop_EmergencyPoliceBarricade_" .. bSpec.Suffix,
				barSize,
				bCF,
				Color3.fromRGB(38, 62, 108),
				Enum.Material.Metal
			)
		end
		barPart.CanCollide = false
		barPart.CanQuery = false
		barPart.CanTouch = false
		barPart.CastShadow = false
	end
end

local function populateRescuedShelterCitizens(
	shelterModel: Model,
	sheltersFolder: Folder,
	center: Vector3,
	groundY: number,
	isMainLobby: boolean,
	shelterSeedBase: number
)
	-- Expressive survivor triage vignette + outward-facing Civil-Defense Officer:
	--   1) Nurse/Medic tending rescued Parent + Child beside Shelter_EmergencyEvacMedStation
	--   2) Civil-Defense Cop/Officer facing outward behind Prop_EmergencyPoliceBarricade
	-- For HQMainShelter, all 4 stand strictly on the outer sidewalks at |X| >= 27.4, Z in [30.4, 32.8]!
	local placements: { ShelterCitizenPlacement }
	if isMainLobby then
		placements = {
			{
				Name = "RescuedShelterCitizen_1",
				Role = "Nurse",
				ActionMode = "MedicComfort",
				Offset = Vector3.new(28.4, 0, 10.8), -- World (28.4, y, 32.8)
				LookOffset = Vector3.new(27.4, 0, 8.8),
			},
			{
				Name = "RescuedShelterCitizen_2",
				Role = "Adult",
				ActionMode = "ParentComfort",
				Offset = Vector3.new(27.4, 0, 8.8), -- World (27.4, y, 30.8)
				LookOffset = Vector3.new(28.5, 0, 9.8),
			},
			{
				Name = "RescuedShelterCitizen_3",
				Role = "Kid",
				ActionMode = "KidWave",
				Offset = Vector3.new(28.8, 0, 8.4), -- World (28.8, y, 30.4)
				LookOffset = Vector3.new(27.9, 0, 9.9),
			},
			{
				Name = "RescuedShelterCitizen_4",
				Role = "Cop",
				ActionMode = "OfficerGuard",
				Offset = Vector3.new(-28.2, 0, 9.6), -- World (-28.2, y, 31.6)
				LookOffset = Vector3.new(-32.5, 0, 18.0), -- Facing outward guarding north-west approach
			},
		}
	else
		placements = {
			{
				Name = "RescuedShelterCitizen_1",
				Role = "Nurse",
				ActionMode = "MedicComfort",
				Offset = Vector3.new(-18.2, 0, 8.6),
				LookOffset = Vector3.new(-16.2, 0, 6.4),
			},
			{
				Name = "RescuedShelterCitizen_2",
				Role = "Adult",
				ActionMode = "ParentComfort",
				Offset = Vector3.new(-16.2, 0, 6.4),
				LookOffset = Vector3.new(-17.8, 0, 7.8),
			},
			{
				Name = "RescuedShelterCitizen_3",
				Role = "Kid",
				ActionMode = "KidWave",
				Offset = Vector3.new(-17.6, 0, 5.4),
				LookOffset = Vector3.new(-17.4, 0, 7.8),
			},
			{
				Name = "RescuedShelterCitizen_4",
				Role = "Cop",
				ActionMode = "OfficerGuard",
				Offset = Vector3.new(20.4, 0, -7.8),
				LookOffset = Vector3.new(27.5, 0, -16.5), -- Facing outward guarding shelter approach
			},
		}
	end

	for cIdx, spec in ipairs(placements) do
		local cx = center.X + spec.Offset.X
		local cz = center.Z + spec.Offset.Z
		local cGroundY = sampleShelterGroundY(cx, cz, sheltersFolder, groundY)
		local okBuild, rig = pcall(function()
			return NPCAppearanceFactory.Build({
				Role = spec.Role,
				Seed = shelterSeedBase * 97 + cIdx * 31,
				Anchored = true,
				WithStroller = false,
				Name = spec.Name,
			})
		end)
		if okBuild and type(rig) == "table" and rig.Model and rig.Root then
			local rootY = cGroundY + (tonumber(rig.GroundOffset) or 3.2)
			local lookTarget = Vector3.new(center.X + spec.LookOffset.X, rootY, center.Z + spec.LookOffset.Z)
			if (lookTarget - Vector3.new(cx, rootY, cz)).Magnitude < 0.35 then
				lookTarget = Vector3.new(cx, rootY, cz - 5.0)
			end
			local baseRootCF = CFrame.lookAt(Vector3.new(cx, rootY, cz), lookTarget)
			rig.Root.Anchored = true
			rig.Root.CFrame = baseRootCF

			for _, desc in ipairs(rig.Model:GetDescendants()) do
				if desc:IsA("BasePart") then
					desc.CanCollide = false
					desc.CanTouch = false
					desc.CanQuery = false
					desc.CastShadow = false
				elseif desc:IsA("Highlight") then
					desc:Destroy()
				end
			end

			rig.Model:SetAttribute("IsRescuedShelterCitizen", true)
			rig.Model:SetAttribute("ShelterSurvivorRole", spec.Role)
			rig.Model.Parent = shelterModel

			table.insert(cheeringShelterCitizens, {
				Rig = rig,
				PhaseOffset = shelterSeedBase * 1.15 + cIdx * 0.92,
				BaseRootCF = baseRootCF,
				ActionMode = spec.ActionMode,
			})
		end
	end
end

local function buildAllSafeSheltersAndLobbyBooths(): Folder
	local oldShelters = Workspace:FindFirstChild("LeoCitySafeShelters")
	if oldShelters then
		oldShelters:Destroy()
	end
	table.clear(activeShelters)
	table.clear(activeShopBoothPads)
	for _, skyPad in ipairs(skyShopBoothPads) do
		table.insert(activeShopBoothPads, skyPad)
	end
	table.clear(spinningBoothWeapons)
	table.clear(cheeringShelterCitizens)
	table.clear(flickeringCrashLights)

	local sheltersFolder = Instance.new("Folder")
	sheltersFolder.Name = "LeoCitySafeShelters"
	sheltersFolder.Parent = Workspace

	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local generatorTemplate = findWODMeshTemplate(meshTemplates, "Shelter_DomeGenerator")
	local medStationTemplate = findWODMeshTemplate(meshTemplates, "Shelter_EmergencyEvacMedStation")
	local policeBarricadeTemplate = findWODMeshTemplate(meshTemplates, "Prop_EmergencyPoliceBarricade")
	local shelterConfigs = if type(GameConfig) == "table" and type(GameConfig.SafeShelters) == "table"
		then GameConfig.SafeShelters
		else {}

	for _, cfg in ipairs(shelterConfigs) do
		local shelterId = tostring(cfg.Id or "SafeShelter")
		local shelterName = tostring(cfg.Name or "SAFE SHELTER")
		local center: Vector3 = cfg.Center or Vector3.new(0, 0, 22)
		local radius = math.max(16, tonumber(cfg.Radius) or 24)
		local isMainLobby = (cfg.IsMainLobby == true)
		local fallbackY = if math.abs(center.X) < 19 then 0.16 else 0.40
		local groundY = sampleShelterGroundY(center.X, center.Z, sheltersFolder, fallbackY)

		-- Remove small street-clutter destructibles inside non-HQ district shelter footprints so domes look crisp
		if not isMainLobby then
			clearOverlappingSmallClutter(
				CFrame.new(center.X, groundY, center.Z),
				Vector3.new(radius * 1.6, 10, radius * 1.6),
				sheltersFolder
			)
		end

		local shelterModel = Instance.new("Model")
		shelterModel.Name = shelterId
		shelterModel:SetAttribute("ShelterId", shelterId)
		shelterModel:SetAttribute("ShelterName", shelterName)
		shelterModel:SetAttribute("ShelterRadius", radius)
		shelterModel:SetAttribute("IsMainLobby", isMainLobby)
		shelterModel.Parent = sheltersFolder

		-- 1) Standalone Floor Zone tagged "SafeShelter" + "MechanicSpot" (repairs & banks bounty as a Safe Bay!)
		--    Kept invisible (Transparency = 0.98) so the central asphalt street stays 100% clean and untinted!
		local floorZone = makeAnchoredPart(
			shelterModel,
			"ShelterFloorZone",
			Vector3.new(radius * 1.4, 0.06, radius * 1.4),
			CFrame.new(center.X, groundY + 0.02, center.Z),
			SHELTER_CYAN,
			Enum.Material.SmoothPlastic
		)
		floorZone.Transparency = 0.98
		floorZone.CanCollide = false
		floorZone.CanQuery = false
		floorZone.CanTouch = true
		floorZone.CastShadow = false
		floorZone:SetAttribute("ShelterId", shelterId)
		floorZone:SetAttribute("ShelterName", shelterName)
		floorZone:SetAttribute("ShelterRadius", radius)
		floorZone:SetAttribute("IsMainLobby", isMainLobby)
		floorZone:SetAttribute("IsSafeShelter", true)
		floorZone:SetAttribute("IsMechanicSpot", true)
		shelterModel.PrimaryPart = floorZone
		CollectionService:AddTag(floorZone, "SafeShelter")
		CollectionService:AddTag(floorZone, "MechanicSpot")

		-- 2) Open-Sky Tactical Shield Perimeter (ZERO overhead ShelterEnergyDome Glass/ForceField sphere blocking the sky!):
		--    Crisp flush ground-perimeter cyan energy ring + 4 corner Shelter_DomeGenerator shield pylons (|X| > 18 on HQ)
		--    linked by low 2.6-stud translucent cyan energy barrier ribbons around the outer arc (CanCollide = false)!
		local boundarySegCount = 28
		local boundaryR = if isMainLobby then (radius - 1.5) else (radius - 0.5)
		local segLen = (2 * math.pi * boundaryR / boundarySegCount) * 0.88
		for segIdx = 1, boundarySegCount do
			local theta = ((segIdx - 0.5) / boundarySegCount) * math.pi * 2
			local sx = center.X + math.cos(theta) * boundaryR
			local sz = center.Z + math.sin(theta) * boundaryR
			local segGroundY = sampleShelterGroundY(sx, sz, sheltersFolder, groundY)
			local arcSeg = makeAnchoredPart(
				shelterModel,
				"ShelterPerimeterArc_" .. tostring(segIdx),
				Vector3.new(0.42, 0.05, segLen),
				CFrame.new(sx, segGroundY + 0.028, sz) * CFrame.Angles(0, -theta, 0),
				SHELTER_CYAN,
				Enum.Material.SmoothPlastic
			)
			arcSeg.Transparency = 0.62
			arcSeg.CanCollide = false
			arcSeg.CanQuery = false
			arcSeg.CanTouch = false
			arcSeg.CastShadow = false

			-- Low 2.6-stud translucent slate-blue barrier ribbon segments around the outer arc (leaving central drive lanes open!)
			local inDriveCorridor = if isMainLobby
				then (math.abs(sx - center.X) <= 19.6)
				else (math.abs(sx - center.X) <= 9.2)
			if not inDriveCorridor then
				local ribbonH = 2.6
				local ribbonSeg = makeAnchoredPart(
					shelterModel,
					"ShelterPerimeterRibbon_" .. tostring(segIdx),
					Vector3.new(0.10, ribbonH, segLen * 1.06),
					CFrame.new(sx, segGroundY + ribbonH * 0.5 + 0.04, sz) * CFrame.Angles(0, -theta, 0),
					Color3.fromRGB(82, 118, 152),
					Enum.Material.SmoothPlastic
				)
				ribbonSeg.Transparency = 0.78
				ribbonSeg.CanCollide = false
				ribbonSeg.CanQuery = false
				ribbonSeg.CanTouch = false
				ribbonSeg.CastShadow = false

				local topRail = makeAnchoredPart(
					shelterModel,
					"ShelterPerimeterTopRail_" .. tostring(segIdx),
					Vector3.new(0.14, 0.09, segLen * 1.06),
					CFrame.new(sx, segGroundY + ribbonH + 0.04, sz) * CFrame.Angles(0, -theta, 0),
					Color3.fromRGB(122, 160, 194),
					Enum.Material.SmoothPlastic
				)
				topRail.Transparency = 0.60
				topRail.CanCollide = false
				topRail.CanQuery = false
				topRail.CanTouch = false
				topRail.CastShadow = false
			end
		end

		-- 3) 4 Corner Perimeter Shield Pylons (Shelter_DomeGenerator meshes placed strictly outside drive corridor: |X| >= 21.8 > 18 on HQ!)
		local pylonCorners: { { Suffix: string, X: number, Z: number } }
		if isMainLobby then
			local hqCornerX = math.max(21.8, boundaryR * 0.72)
			local hqNorthZ = center.Z - 15.8
			local hqSouthZ = center.Z + 14.8
			pylonCorners = {
				{ Suffix = "NW", X = center.X - hqCornerX, Z = hqNorthZ },
				{ Suffix = "NE", X = center.X + hqCornerX, Z = hqNorthZ },
				{ Suffix = "SW", X = center.X - hqCornerX, Z = hqSouthZ },
				{ Suffix = "SE", X = center.X + hqCornerX, Z = hqSouthZ },
			}
		else
			local diag = boundaryR * 0.7071
			pylonCorners = {
				{ Suffix = "NW", X = center.X - diag, Z = center.Z - diag },
				{ Suffix = "NE", X = center.X + diag, Z = center.Z - diag },
				{ Suffix = "SW", X = center.X - diag, Z = center.Z + diag },
				{ Suffix = "SE", X = center.X + diag, Z = center.Z + diag },
			}
		end

		local pylonSize = if isMainLobby then Vector3.new(2.3, 6.6, 2.3) else Vector3.new(2.6, 7.6, 2.6)
		for _, pCorner in ipairs(pylonCorners) do
			local px = pCorner.X
			local pz = pCorner.Z
			local pGroundY = sampleShelterGroundY(px, pz, sheltersFolder, groundY)
			local pylonCF = CFrame.new(px, pGroundY + pylonSize.Y * 0.5, pz)
			if generatorTemplate then
				local genClone = spawnStaticMeshShell(
					generatorTemplate,
					shelterModel,
					"Shelter_DomeGenerator_" .. pCorner.Suffix,
					pylonSize,
					pylonCF
				)
				genClone.CanCollide = false
				genClone.CanQuery = false
				genClone.CastShadow = false
			else
				local fallbackPylon = makeAnchoredPart(
					shelterModel,
					"Shelter_DomeGenerator_" .. pCorner.Suffix,
					Vector3.new(pylonSize.Y, 1.9, 1.9),
					pylonCF * CFrame.Angles(0, 0, math.rad(90)),
					SHELTER_SLATE,
					Enum.Material.Metal
				)
				fallbackPylon.Shape = Enum.PartType.Cylinder
				fallbackPylon.CanCollide = false
				fallbackPylon.CanQuery = false
				fallbackPylon.CastShadow = false
			end

			local emitterOrb = makeAnchoredPart(
				shelterModel,
				"GeneratorEmitterOrb_" .. pCorner.Suffix,
				Vector3.new(0.88, 0.88, 0.88),
				CFrame.new(px, pGroundY + pylonSize.Y + 0.30, pz),
				SHELTER_CYAN,
				Enum.Material.Glass
			)
			emitterOrb.Shape = Enum.PartType.Ball
			emitterOrb.Transparency = 0.58
			emitterOrb.CanCollide = false
			emitterOrb.CanQuery = false
			emitterOrb.CanTouch = false
			emitterOrb.CastShadow = false

			local orbLight = Instance.new("PointLight")
			orbLight.Color = SHELTER_CYAN
			orbLight.Brightness = 0.36
			orbLight.Range = 11
			orbLight.Shadows = false
			orbLight.Parent = emitterOrb
		end

		-- 5) Distant field shelters keep a compact header sign; HQMainShelter has ZERO floating road banner blocking Grand Avenue!
		if not isMainLobby then
			local signY = groundY + 15.5
			local signZ = center.Z - radius * 0.72
			local headerBoard = makeAnchoredPart(
				shelterModel,
				"ShelterTopHeaderSign",
				Vector3.new(14.0, 2.4, 0.65),
				CFrame.new(center.X, signY, signZ),
				Color3.fromRGB(16, 22, 32),
				Enum.Material.Metal
			)
			headerBoard.CanCollide = false
			headerBoard.CanQuery = false
			headerBoard.CanTouch = false
			headerBoard.CastShadow = false
			attachCrispShelterSign(headerBoard, "SAFE SHELTER", SHELTER_CYAN)
		end

		if isMainLobby then
			buildHQDefenderLobbyBooths(shelterModel, sheltersFolder, meshTemplates)
		end

		buildShelterEmergencyVignetteProps(
			shelterModel,
			sheltersFolder,
			center,
			groundY,
			radius,
			isMainLobby,
			medStationTemplate,
			policeBarricadeTemplate
		)

		populateRescuedShelterCitizens(
			shelterModel,
			sheltersFolder,
			center,
			groundY,
			isMainLobby,
			#activeShelters + 1
		)

		table.insert(activeShelters, {
			Id = shelterId,
			Name = shelterName,
			Center = Vector3.new(center.X, groundY, center.Z),
			GroundY = groundY,
			Radius = radius,
			IsMainLobby = isMainLobby,
		})
		table.insert(placedCenters, Vector3.new(center.X, groundY, center.Z))
	end

	return sheltersFolder
end

local function buildAlienCrashPodCraters(zonesFolder: Folder)
	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local craterTemplate = findWODMeshTemplate(meshTemplates, "Alien_CrashPodCrater")
	local dropPodTemplate = findWODMeshTemplate(meshTemplates, "Alien_ArmoredDropPod")
	local policeBarricadeTemplate = findWODMeshTemplate(meshTemplates, "Prop_EmergencyPoliceBarricade")
	local craterSize = Vector3.new(10.8, 1.9, 10.8)
	local dropPodSize = Vector3.new(5.4, 5.2, 5.4)
	local cordonBarSize = Vector3.new(5.8, 3.0, 2.1)

	-- 4 safe off-lane corner plaza/intersection edges (|X| >= 65 >= 52 or Z <= -145 <= -135,
	-- 100% clear of HQ Opening Avenue |X| <= 45, Z in [-115, 45], Frostpeak Park, Suburban Parks, fountains & shelters!)
	local craterSiteCandidates: { { { Pos: Vector3, YawDeg: number } } } = {
		{
			{ Pos = Vector3.new(65.0, 0, -65.0), YawDeg = 34 },
			{ Pos = Vector3.new(115.0, 0, -115.0), YawDeg = 128 },
		},
		{
			{ Pos = Vector3.new(65.0, 0, -145.0), YawDeg = -52 },
			{ Pos = Vector3.new(-65.0, 0, -145.0), YawDeg = 64 },
		},
		{
			{ Pos = Vector3.new(115.0, 0, 115.0), YawDeg = 212 },
			{ Pos = Vector3.new(115.0, 0, 65.0), YawDeg = 144 },
		},
		{
			{ Pos = Vector3.new(-115.0, 0, -145.0), YawDeg = -118 },
			{ Pos = Vector3.new(-115.0, 0, -245.0), YawDeg = 42 },
		},
	}

	for siteIdx, candidateGroup in ipairs(craterSiteCandidates) do
		local chosen = candidateGroup[1]
		for _, cand in ipairs(candidateGroup) do
			local testCF = CFrame.new(cand.Pos.X, 0.4, cand.Pos.Z) * CFrame.Angles(0, math.rad(cand.YawDeg), 0)
			if isBoxFreeOfBuildings(testCF, Vector3.new(14.5, 6.0, 14.5), zonesFolder) then
				chosen = cand
				break
			end
		end

		local groundY = sampleShelterGroundY(chosen.Pos.X, chosen.Pos.Z, zonesFolder, 0.38)
		local siteRootCF = CFrame.new(chosen.Pos.X, groundY, chosen.Pos.Z) * CFrame.Angles(0, math.rad(chosen.YawDeg), 0)
		local craterCF = siteRootCF * CFrame.new(0, 0.68, 0)

		local siteModel = Instance.new("Model")
		siteModel.Name = "AlienDropPodCrashSite_" .. tostring(siteIdx)
		siteModel.Parent = zonesFolder

		-- 1) Scorched Radial Blast Marks & Glowing Molten Ember Cracks radiating from impact epicenter
		for rayIdx = 1, 6 do
			local rayAng = math.rad((rayIdx - 1) * 60 + siteIdx * 17)
			local rayDirCF = siteRootCF * CFrame.Angles(0, rayAng, 0)
			local scorchStreak = makeAnchoredPart(
				siteModel,
				"CrashScorchBlastStreak_" .. tostring(rayIdx),
				Vector3.new(1.25 + (rayIdx % 2) * 0.45, 0.04, 7.6 + (rayIdx % 3) * 1.1),
				rayDirCF * CFrame.new(0, 0.022, -3.6),
				Color3.fromRGB(22, 24, 28),
				Enum.Material.Slate
			)
			scorchStreak.Transparency = 0.14
			scorchStreak.CanCollide = false
			scorchStreak.CanQuery = false
			scorchStreak.CanTouch = false
			scorchStreak.CastShadow = false

			local emberCrack = makeAnchoredPart(
				siteModel,
				"CrashEmberCrack_" .. tostring(rayIdx),
				Vector3.new(0.14, 0.06, 4.4 + (rayIdx % 2) * 0.9),
				rayDirCF * CFrame.new(0.12, 0.045, -2.5) * CFrame.Angles(0, math.rad((rayIdx % 2 == 0) and 8 or -8), 0),
				if rayIdx % 2 == 0 then Color3.fromRGB(255, 118, 28) else Color3.fromRGB(255, 168, 48),
				Enum.Material.Neon
			)
			emberCrack.Transparency = 0.10
			emberCrack.CanCollide = false
			emberCrack.CanQuery = false
			emberCrack.CanTouch = false
			emberCrack.CastShadow = false
		end

		-- 2) 3D Alien_CrashPodCrater Rim
		local craterPart: BasePart
		if craterTemplate then
			craterPart = spawnStaticMeshShell(
				craterTemplate,
				siteModel,
				"Alien_CrashPodCrater_" .. tostring(siteIdx),
				craterSize,
				craterCF
			)
		else
			craterPart = makeAnchoredPart(
				siteModel,
				"Alien_CrashPodCrater_" .. tostring(siteIdx),
				Vector3.new(1.5, 10.6, 10.6),
				craterCF * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(36, 42, 46),
				Enum.Material.Slate
			)
			craterPart.Shape = Enum.PartType.Cylinder
		end
		craterPart.CanCollide = false
		craterPart.CanQuery = false
		craterPart.CanTouch = false
		craterPart.CastShadow = false
		siteModel.PrimaryPart = craterPart

		-- 3) Embedded, Tilted 3D Alien_ArmoredDropPod Capsule half-buried in the molten crater center
		local tiltSign = if siteIdx % 2 == 0 then 1 else -1
		local dropPodCF = siteRootCF
			* CFrame.new(0.25 * tiltSign, 2.08, -0.18)
			* CFrame.Angles(math.rad(23 * tiltSign), math.rad(siteIdx * 54), math.rad(-16 * tiltSign))
		local dropPodPart: BasePart
		if dropPodTemplate then
			dropPodPart = spawnStaticMeshShell(
				dropPodTemplate,
				siteModel,
				"Alien_ArmoredDropPod_" .. tostring(siteIdx),
				dropPodSize,
				dropPodCF
			)
		else
			dropPodPart = makeAnchoredPart(
				siteModel,
				"Alien_ArmoredDropPod_" .. tostring(siteIdx),
				Vector3.new(4.4, 5.2, 4.4),
				dropPodCF,
				Color3.fromRGB(44, 50, 62),
				Enum.Material.Metal
			)
			dropPodPart.Shape = Enum.PartType.Ball
		end
		dropPodPart.CanCollide = false
		dropPodPart.CanQuery = false
		dropPodPart.CanTouch = false
		dropPodPart.CastShadow = true

		-- 4) 3 Prop_EmergencyPoliceBarricade Cordons forming an emergency quarantine arc around the crash crater
		for cordonIdx, cordonAngDeg in ipairs({ -112, 8, 128 }) do
			local angRad = math.rad(cordonAngDeg)
			local cordonR = 7.45
			local bx = chosen.Pos.X + math.cos(angRad) * cordonR
			local bz = chosen.Pos.Z + math.sin(angRad) * cordonR
			local bGroundY = sampleShelterGroundY(bx, bz, zonesFolder, groundY)
			local cordonCenter = Vector3.new(bx, bGroundY + cordonBarSize.Y * 0.5, bz)
			local outwardTarget = Vector3.new(bx + math.cos(angRad) * 4.0, cordonCenter.Y, bz + math.sin(angRad) * 4.0)
			local cordonCF = CFrame.lookAt(cordonCenter, outwardTarget)
			local cordonPart: BasePart
			if policeBarricadeTemplate then
				cordonPart = spawnStaticMeshShell(
					policeBarricadeTemplate,
					siteModel,
					string.format("Prop_EmergencyPoliceBarricade_%d_%d", siteIdx, cordonIdx),
					cordonBarSize,
					cordonCF
				)
			else
				cordonPart = makeAnchoredPart(
					siteModel,
					string.format("Prop_EmergencyPoliceBarricade_%d_%d", siteIdx, cordonIdx),
					cordonBarSize,
					cordonCF,
					Color3.fromRGB(38, 62, 108),
					Enum.Material.Metal
				)
			end
			cordonPart.CanCollide = false
			cordonPart.CanQuery = false
			cordonPart.CanTouch = false
			cordonPart.CastShadow = false
		end

		-- 5) Flickering Molten Orange PointLight + Rising Dark Smoke & Glowing Ember Sparks
		local emberLight = Instance.new("PointLight")
		emberLight.Name = "AlienCraterEmberLight"
		emberLight.Color = Color3.fromRGB(255, 124, 34)
		emberLight.Brightness = 1.95
		emberLight.Range = 20
		emberLight.Shadows = false
		emberLight.Parent = dropPodPart
		table.insert(flickeringCrashLights, {
			Light = emberLight,
			BaseBrightness = 1.95,
			PhaseOffset = siteIdx * 1.73,
		})

		local smoke = Instance.new("ParticleEmitter")
		smoke.Name = "AlienCraterSmoke"
		smoke.Rate = 6
		smoke.Lifetime = NumberRange.new(2.5, 4.0)
		smoke.Speed = NumberRange.new(1.4, 2.8)
		smoke.SpreadAngle = Vector2.new(20, 20)
		smoke.Acceleration = Vector3.new(0, 0.65, 0)
		smoke.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(78, 52, 36)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(40, 42, 48)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(22, 24, 28)),
		})
		smoke.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1.2),
			NumberSequenceKeypoint.new(0.5, 2.6),
			NumberSequenceKeypoint.new(1, 4.1),
		})
		smoke.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.44),
			NumberSequenceKeypoint.new(0.55, 0.65),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		smoke.RotSpeed = NumberRange.new(-24, 24)
		smoke.Rotation = NumberRange.new(0, 360)
		smoke.LightInfluence = 0.55
		smoke.Parent = dropPodPart

		local embers = Instance.new("ParticleEmitter")
		embers.Name = "AlienDropPodEmbers"
		embers.Rate = 7
		embers.Lifetime = NumberRange.new(1.1, 2.1)
		embers.Speed = NumberRange.new(2.2, 4.6)
		embers.SpreadAngle = Vector2.new(34, 34)
		embers.Acceleration = Vector3.new(0, 1.2, 0)
		embers.LightEmission = 1.0
		embers.Color = ColorSequence.new(Color3.fromRGB(255, 210, 88), Color3.fromRGB(255, 92, 22))
		embers.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.22),
			NumberSequenceKeypoint.new(1, 0.0),
		})
		embers.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.05),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		embers.Parent = craterPart
	end
end

local function buildAllViralToyAndCourtyardZones()
	local deadline = os.clock() + 25.0
	while Workspace:GetAttribute("LeoCityReady") ~= true and os.clock() < deadline do
		task.wait(0.15)
	end

	local old = Workspace:FindFirstChild("LeoCityViralZones")
	if old then
		old:Destroy()
	end
	table.clear(placedCenters)

	-- Build the 5 Cyan Safe Shelter Energy Domes & 4 HQ Defender Lobby Booths immediately (also reserves placedCenters!)
	buildAllSafeSheltersAndLobbyBooths()

	-- Also reserve Midtown Dealership Forecourt showcase pad bays so toy pits / courtyards never crowd them
	for _, hqReserve in ipairs({
		Vector3.new(-28, 0, -220),
		Vector3.new(28, 0, -220),
		Vector3.new(-44, 0, -238),
		Vector3.new(44, 0, -238),
	}) do
		table.insert(placedCenters, hqReserve)
	end

	-- Brief settle so District Demolition Towers finish claiming their spots first
	task.wait(0.25)

	local zonesFolder = Instance.new("Folder")
	zonesFolder.Name = "LeoCityViralZones"
	zonesFolder.Parent = Workspace

	-- 1) Physical 3D Mega Shredder Toy Pit
	buildMegaShredderPit(zonesFolder)

	-- 2) Off-Avenue Defender Gold Cache Courtyard (Tier 2 Breakable Gate) in Gold Bullion Vault Row
	buildTieredCourtyard(zonesFolder, {
		ModelName = "GoldBankCourtyard_Tier2",
		WorkspaceAttr = "GoldBankCourtyardPos",
		HeaderTitle = "DEFENDER GOLD CACHE",
		HeaderSubtitle = "TIER 2 GATE",
		GatePropType = "GoldBankGate",
		LootPropType = "GoldATM",
		RequiredTier = 2,
		GateCash = 140,
		GateChaos = 220,
		LootCash = 110,
		LootChaos = 180,
		WallColor = Color3.fromRGB(208, 202, 188),
		WallMaterial = Enum.Material.Limestone,
		TrimColor = Color3.fromRGB(242, 196, 64),
		BarColor = Color3.fromRGB(52, 48, 40),
		CoreColor = Color3.fromRGB(232, 182, 48),
		Candidates = {
			{ Pos = Vector3.new(180, 0.38, -48), YawDeg = 0 },    -- Federal Gold Reserve front plaza facing Z=-90 ave (-Z)
			{ Pos = Vector3.new(222, 0.38, -138), YawDeg = 180 }, -- Financial Vault Plaza facing Z=-90 ave (+Z)
			{ Pos = Vector3.new(140, 0.38, -138), YawDeg = 90 },  -- Financial west pocket facing X=90 ave (-X)
			{ Pos = Vector3.new(222, 0.38, -222), YawDeg = 0 },   -- Financial south pocket facing Z=-270 ave (-Z)
			{ Pos = Vector3.new(180, 0.38, 134), YawDeg = 0 },    -- Second Bank Plaza facing Z=90 ave (-Z)
		},
	})

	-- 3) Off-Avenue Alien Cyber Vault Courtyard (Tier 4 Breakable Gate) in Heavy Vault / Ironclad Harbor Zone
	buildTieredCourtyard(zonesFolder, {
		ModelName = "DiamondVaultCourtyard_Tier4",
		WorkspaceAttr = "DiamondVaultCourtyardPos",
		HeaderTitle = "ALIEN CYBER VAULT",
		HeaderSubtitle = "TIER 4 GATE",
		GatePropType = "DiamondVaultGate",
		LootPropType = "ReinforcedVaultSafe",
		RequiredTier = 4,
		GateCash = 380,
		GateChaos = 600,
		LootCash = 280,
		LootChaos = 450,
		WallColor = Color3.fromRGB(38, 44, 56),
		WallMaterial = Enum.Material.Slate,
		TrimColor = Color3.fromRGB(85, 225, 255),
		BarColor = Color3.fromRGB(58, 68, 84),
		CoreColor = Color3.fromRGB(115, 235, 255),
		Candidates = {
			{ Pos = Vector3.new(396, 0.38, 138), YawDeg = 0 },    -- District 5 East Harbor pocket facing Z=90 ave (-Z)
			{ Pos = Vector3.new(324, 0.38, 138), YawDeg = 90 },   -- East Harbor approach facing X=270 ave (-X)
			{ Pos = Vector3.new(322, 0.38, -138), YawDeg = 180 }, -- East Financial heavy lot facing Z=-90 ave (+Z)
			{ Pos = Vector3.new(224, 0.38, -224), YawDeg = 0 },   -- Outer Gold Vault heavy pocket facing Z=-270 ave (-Z)
			{ Pos = Vector3.new(180, 0.38, 134), YawDeg = 0 },    -- South Reserve heavy pocket facing Z=90 ave (-Z)
		},
	})

	-- 4) 4 Atmospheric 3D Alien_CrashPodCrater Invasion Battle-Dressing Sites at off-lane plaza/intersection edges
	buildAlienCrashPodCraters(zonesFolder)

	print("[ViralRetentionAndZonesService] Built 5 Safe Shelter Energy Domes, Triage Vignettes, 4 HQ Defender Booths, Mega Shredder Pit, Tiered Courtyards & 4 Alien Crash Craters.")
end

buildSkyCommandLobbyBase()
task.spawn(buildAllViralToyAndCourtyardZones)

--------------------------------------------------------------------------------
-- Crusher Roller + Booth Weapon Spin + 0.4s Safe Shelter Loop + Telemetry
--------------------------------------------------------------------------------
local function triggerShelterVictoryCheer(durationSec: number?)
	shelterCheerBoostUntil = math.max(shelterCheerBoostUntil, os.clock() + (durationSec or 5.5))
end

Workspace.AttributeChanged:Connect(function(attrName: string)
	if attrName == "ActiveAlienWave" then
		local nextWave = tonumber(Workspace:GetAttribute("ActiveAlienWave")) or 1
		if nextWave ~= lastObservedAlienWave then
			lastObservedAlienWave = nextWave
			triggerShelterVictoryCheer(5.5)
		end
	elseif attrName == "Wave10VictoryCleared" then
		if Workspace:GetAttribute("Wave10VictoryCleared") == true then
			triggerShelterVictoryCheer(10.0)
		end
	elseif string.sub(attrName, 1, 17) == "LiberatedChapter_" then
		if Workspace:GetAttribute(attrName) == true then
			triggerShelterVictoryCheer(6.0)
		end
	end
end)

local function poseShelterSurvivorCitizen(cEntry: CheeringShelterCitizen, clockSec: number, isVictoryCheering: boolean)
	local rig = cEntry.Rig
	if not (rig and rig.Model and rig.Model.Parent and rig.Root) then
		return
	end

	if isVictoryCheering then
		local cheerPhase = clockSec * 3.6 + cEntry.PhaseOffset
		pcall(NPCAppearanceFactory.SetWavePose, rig, cheerPhase)
		local hop = math.abs(math.sin(clockSec * 5.0 + cEntry.PhaseOffset)) * 0.20
		rig.Root.CFrame = cEntry.BaseRootCF * CFrame.new(0, hop, 0)
		return
	end

	local s = tonumber(rig.Scale) or 1.0
	local armLen = tonumber(rig.ArmLength) or (1.80 * s)
	local legLen = tonumber(rig.LegLength) or (1.90 * s)
	local leftShoulder: CFrame = rig.LeftShoulderC0 or (rig.LeftArmRestC0 * CFrame.new(0, armLen * 0.5, 0))
	local rightShoulder: CFrame = rig.RightShoulderC0 or (rig.RightArmRestC0 * CFrame.new(0, armLen * 0.5, 0))
	local leftHip: CFrame = rig.LeftHipC0 or (rig.LeftLegRestC0 * CFrame.new(0, legLen * 0.5, 0))
	local rightHip: CFrame = rig.RightHipC0 or (rig.RightLegRestC0 * CFrame.new(0, legLen * 0.5, 0))
	local phase = clockSec * 2.2 + cEntry.PhaseOffset

	local function limbC0(jointCF: CFrame, len: number, pitchDeg: number, yawDeg: number, rollDeg: number): CFrame
		return jointCF
			* CFrame.Angles(math.rad(pitchDeg), math.rad(yawDeg), math.rad(rollDeg))
			* CFrame.new(0, -len * 0.5, 0)
	end

	if rig.LeftArmWeld and rig.RightArmWeld and rig.LeftLegWeld and rig.RightLegWeld then
		if cEntry.ActionMode == "MedicComfort" then
			local tend = math.sin(phase) * 14
			rig.RightArmWeld.C0 = limbC0(rightShoulder, armLen, 72 + tend, 0, 10)
			rig.LeftArmWeld.C0 = limbC0(leftShoulder, armLen, 26 - tend * 0.35, 0, -6)
			rig.Root.CFrame = cEntry.BaseRootCF * CFrame.Angles(0, math.sin(phase * 0.6) * 0.06, 0)
		elseif cEntry.ActionMode == "ParentComfort" then
			local sway = math.sin(phase * 1.1) * 16
			rig.LeftArmWeld.C0 = limbC0(leftShoulder, armLen, 128 + sway * 0.5, 0, -16 + sway * 0.6)
			rig.RightArmWeld.C0 = limbC0(rightShoulder, armLen, 58 + math.sin(phase) * 9, 0, 12)
			rig.Root.CFrame = cEntry.BaseRootCF * CFrame.Angles(0, math.sin(phase * 0.55) * 0.05, 0)
		elseif cEntry.ActionMode == "OfficerGuard" then
			local scan = math.sin(clockSec * 0.95 + cEntry.PhaseOffset)
			local signal = math.sin(phase * 0.9) * 12
			rig.RightArmWeld.C0 = limbC0(rightShoulder, armLen, 94 + signal, 0, 12)
			rig.LeftArmWeld.C0 = limbC0(leftShoulder, armLen, 18, 0, -8)
			rig.Root.CFrame = cEntry.BaseRootCF * CFrame.Angles(0, scan * 0.14, 0)
		else
			-- KidWave: upbeat friendly wave beside parent & medic
			local wave = math.sin(phase * 1.45) * 24
			rig.RightArmWeld.C0 = limbC0(rightShoulder, armLen, 146 - wave * 0.35, 0, 18 - wave * 0.65)
			rig.LeftArmWeld.C0 = limbC0(leftShoulder, armLen, 34 + wave * 0.25, 0, -10)
			rig.Root.CFrame = cEntry.BaseRootCF
		end
		rig.LeftLegWeld.C0 = limbC0(leftHip, legLen, 0, 0, 0)
		rig.RightLegWeld.C0 = limbC0(rightHip, legLen, 0, 0, 0)
	else
		pcall(NPCAppearanceFactory.SetWavePose, rig, phase)
	end
end

local rollerSpinAngle = 0
local boothWeaponClock = 0
local skyLobbyAnimClock = 0
local skyLobbyAnimAccum = 0
local cityDecorAnimAccum = 0
local citizenWaveAccum = 0
local DECOR_ANIM_INTERVAL = 0.05 -- Smooth ~20 Hz replication cap when occupied; 0 Hz sleep when unoccupied!

RunService.Heartbeat:Connect(function(dt: number)
	local anyInLobby = false
	local anyInCity = false
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr:GetAttribute("InCommandLobby") == true then
			anyInLobby = true
		else
			anyInCity = true
		end
		if anyInLobby and anyInCity then
			break
		end
	end

	-- A) Sky Command Lobby Decorative Props: Sleep completely (0 replication updates!) when 0 players are in lobby!
	if anyInLobby then
		skyLobbyAnimAccum += dt
		if skyLobbyAnimAccum >= DECOR_ANIM_INTERVAL then
			local stepDt = math.min(skyLobbyAnimAccum, 0.15)
			skyLobbyAnimAccum = 0
			skyLobbyAnimClock += stepDt

			for _, entry in ipairs(skySpinningBoothItems) do
				local bob = math.sin(skyLobbyAnimClock * 2.0 + entry.PhaseOffset) * 0.14
				local spin = skyLobbyAnimClock * 1.15 + entry.PhaseOffset
				local pivotCF = entry.BaseCF * CFrame.new(0, bob, 0) * CFrame.Angles(0, spin, entry.TiltZRad)
				for _, sub in ipairs(entry.Parts) do
					if sub.Part and sub.Part.Parent then
						sub.Part.CFrame = pivotCF * sub.RelOffset
					end
				end
			end

			if #skyHoloThreatSpinParts > 0 then
				local holoBob = math.sin(skyLobbyAnimClock * 1.8) * 0.08
				local holoYaw = skyLobbyAnimClock * 0.72
				local holoPivot = skyHoloThreatBaseCF * CFrame.new(0, holoBob, 0) * CFrame.Angles(0, holoYaw, 0)
				for _, sub in ipairs(skyHoloThreatSpinParts) do
					if sub.Part and sub.Part.Parent then
						sub.Part.CFrame = holoPivot * sub.RelOffset
					end
				end
			end

			local skyRingPulseAlpha = 0.24 + (math.sin(skyLobbyAnimClock * 2.6) * 0.5 + 0.5) * 0.12
			for _, shopPad in ipairs(skyShopBoothPads) do
				if shopPad.NeonRing and shopPad.NeonRing.Parent then
					shopPad.NeonRing.Transparency = skyRingPulseAlpha
				end
			end

			local guidePulseAlpha = 0.18 + (math.sin(skyLobbyAnimClock * 2.2) * 0.5 + 0.5) * 0.12
			for _, gPart in ipairs(skyFloorGuidePulseParts) do
				if gPart and gPart.Parent then
					gPart.Transparency = guidePulseAlpha
				end
			end

			for _, sqBooth in ipairs(activeSquadBooths) do
				local isOcc = (#sqBooth.Occupants > 0) and (sqBooth.State ~= "Idle")
				local sqAlpha = if isOcc
					then (0.12 + (math.sin(skyLobbyAnimClock * 5.0) * 0.5 + 0.5) * 0.14)
					else 0.34
				for _, strip in ipairs(sqBooth.PerimeterStrips) do
					if strip and strip.Parent then
						strip.Transparency = sqAlpha
					end
				end
				-- Stepped inward chase pulse across the 3 approach floor chevrons (8.4 -> 6.9 -> 5.4)
				local chasePhase = (skyLobbyAnimClock * (if isOcc then 4.8 else 2.8)) % 3.0
				for stepIdx, chevParts in ipairs(sqBooth.ApproachChevrons) do
					local dist = math.abs(chasePhase - (stepIdx - 0.5))
					if dist > 1.5 then
						dist = 3.0 - dist
					end
					local waveGlow = math.clamp(1.0 - dist, 0.0, 1.0)
					local chevTrans = if isOcc
						then (0.04 + (1.0 - waveGlow) * 0.14)
						else (0.10 + (1.0 - waveGlow) * 0.32)
					for _, cp in ipairs(chevParts) do
						if cp and cp.Parent then
							cp.Transparency = chevTrans
						end
					end
				end
			end
		end
	else
		skyLobbyAnimAccum = DECOR_ANIM_INTERVAL
	end

	-- B) Ground Leo's City Decorative Props (Shredder Rollers, Ground HQ Booths, Crater Lights & Shelter Citizens):
	--    Sleep when 0 players are deployed in the city; step at ~20 Hz when occupied!
	if anyInCity then
		cityDecorAnimAccum += dt
		citizenWaveAccum += dt
		if cityDecorAnimAccum >= DECOR_ANIM_INTERVAL then
			local cityStepDt = math.min(cityDecorAnimAccum, 0.15)
			cityDecorAnimAccum = 0
			boothWeaponClock += cityStepDt
			rollerSpinAngle = (rollerSpinAngle + cityStepDt * 3.4) % (math.pi * 2)

			local rL = rollerLeftPart
			local rR = rollerRightPart
			if rL and rL.Parent then
				rL.CFrame = rollerLeftBaseCF * CFrame.Angles(rollerSpinAngle, 0, 0)
			end
			if rR and rR.Parent then
				rR.CFrame = rollerRightBaseCF * CFrame.Angles(-rollerSpinAngle, 0, 0)
			end
			for _, entry in ipairs(spinningBoothWeapons) do
				local bob = math.sin(boothWeaponClock * 2.0 + entry.PhaseOffset) * 0.14
				local spin = boothWeaponClock * 1.15 + entry.PhaseOffset
				local pivotCF = entry.BaseCF * CFrame.new(0, bob, 0) * CFrame.Angles(0, spin, entry.TiltZRad)
				for _, sub in ipairs(entry.Parts) do
					if sub.Part and sub.Part.Parent then
						sub.Part.CFrame = pivotCF * sub.RelOffset
					end
				end
			end
			for _, fl in ipairs(flickeringCrashLights) do
				if fl.Light and fl.Light.Parent then
					local waveA = math.sin(boothWeaponClock * 7.4 + fl.PhaseOffset) * 0.42
					local waveB = math.sin(boothWeaponClock * 17.3 + fl.PhaseOffset * 2.1) * 0.24
					fl.Light.Brightness = math.max(0.75, fl.BaseBrightness + waveA + waveB)
				end
			end
			local ringPulseAlpha = 0.26 + (math.sin(boothWeaponClock * 2.6) * 0.5 + 0.5) * 0.12
			for _, shopPad in ipairs(activeShopBoothPads) do
				if shopPad.GroundY < 200.0 and shopPad.NeonRing and shopPad.NeonRing.Parent then
					shopPad.NeonRing.Transparency = ringPulseAlpha
				end
			end
		end
		if citizenWaveAccum >= 0.06 then
			citizenWaveAccum = 0
			local isCheering = (os.clock() < shelterCheerBoostUntil)
				or (Workspace:GetAttribute("Wave10VictoryCleared") == true)
			for _, cEntry in ipairs(cheeringShelterCitizens) do
				poseShelterSurvivorCitizen(cEntry, boothWeaponClock, isCheering)
			end
		end
	else
		cityDecorAnimAccum = DECOR_ANIM_INTERVAL
	end
end)

type PlayerShelterTrack = {
	Inside: boolean,
	ShelterName: string,
	SquadCount: number,
}

local playerShelterStates: { [number]: PlayerShelterTrack } = {}

local function findActivePlayerVehicle(player: Player): Model?
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if hum and hum.SeatPart then
		local seatedVeh = hum.SeatPart:FindFirstAncestorOfClass("Model")
		if seatedVeh and seatedVeh ~= char then
			return seatedVeh
		end
	end
	for _, folderName in ipairs({ "Vehicles", "PlayerVehicles" }) do
		local vf = Workspace:FindFirstChild(folderName)
		if vf then
			local prefix = player.Name .. "_"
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

local function getPlayerWorldPosition(player: Player, veh: Model?): Vector3?
	local char = player.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if hrp and hrp:IsA("BasePart") then
		return hrp.Position
	end
	if veh then
		if veh.PrimaryPart then
			return veh.PrimaryPart.Position
		end
		return veh:GetPivot().Position
	end
	return nil
end

local function unseatPlayerCleanly(player: Player)
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if hum and (hum.Sit or hum.SeatPart ~= nil) then
		local seatPart = hum.SeatPart
		if seatPart then
			for _, child in ipairs(seatPart:GetChildren()) do
				if child.Name == "SeatWeld" and (child:IsA("JointInstance") or child:IsA("WeldConstraint")) then
					child:Destroy()
				end
			end
		end
		if char then
			for _, desc in ipairs(char:GetDescendants()) do
				if desc.Name == "SeatWeld" and (desc:IsA("JointInstance") or desc:IsA("WeldConstraint")) then
					desc:Destroy()
				end
			end
		end
		hum.Sit = false
	end
	player:SetAttribute("InVehicle", false)
	player:SetAttribute("IsDriving", false)
end

local function parkPlayerVehicleAtCFrame(player: Player, carParkCF: CFrame)
	local evacHook = ServerScriptService:FindFirstChild("EvacuateVehicleToSafeShelter")
	if evacHook and evacHook:IsA("BindableEvent") then
		evacHook:Fire(player, carParkCF)
		return
	end
	local spawnVehEvent = ServerStorage:FindFirstChild("SpawnPlayerVehicleEvent")
	if spawnVehEvent and spawnVehEvent:IsA("BindableEvent") then
		spawnVehEvent:Fire(player, nil, carParkCF, false)
		return
	end
	local existingVeh = findActivePlayerVehicle(player)
	if existingVeh and existingVeh.Parent then
		for _, desc in ipairs(existingVeh:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.AssemblyLinearVelocity = Vector3.zero
				desc.AssemblyAngularVelocity = Vector3.zero
			end
		end
		local maxHp = math.max(1, tonumber(existingVeh:GetAttribute("MaxHealth")) or 100)
		existingVeh:SetAttribute("Health", maxHp)
		existingVeh:SetAttribute("VehicleHealth", maxHp)
		existingVeh:PivotTo(carParkCF)
	end
end

local function resolveLobbyOnFootSpawnCFrame(player: Player, character: Model?): CFrame
	local candidateXs = { 0.0, -5.0, 5.0, -10.0, 10.0 }
	local chosenX = candidateXs[1]
	local foundClear = false
	for _, cx in ipairs(candidateXs) do
		local crowded = false
		for _, other in ipairs(Players:GetPlayers()) do
			if other ~= player and other.Character and other.Character ~= character then
				local oHrp = other.Character:FindFirstChild("HumanoidRootPart")
				if oHrp and oHrp:IsA("BasePart") and oHrp.Position.Y > 240.0 then
					local dx = oHrp.Position.X - cx
					local dz = oHrp.Position.Z - SKY_LOBBY_SPAWN_Z
					if (dx * dx + dz * dz) < 5.5 then
						crowded = true
						break
					end
				end
			end
		end
		if not crowded then
			chosenX = cx
			foundClear = true
			break
		end
	end
	if not foundClear then
		chosenX = candidateXs[(math.abs(player.UserId) % #candidateXs) + 1]
	end
	return CFrame.lookAt(
		Vector3.new(chosenX, 323.55, 480.0),
		Vector3.new(chosenX, 323.55, 380.5)
	)
end

local function resolveLobbySideBayVehicleCFrame(player: Player): CFrame
	local slotIdx = (math.abs(player.UserId) % 3)
	local parkPos = Vector3.new(17.5, 2.6, 33.0 + slotIdx * 10.5)
	return CFrame.lookAt(parkPos, parkPos + Vector3.new(0, 0, -30.0))
end

local function resetPlayerSquadBoothAttributes(player: Player)
	if (tonumber(player:GetAttribute("InSquadBoothId")) or 0) ~= 0 then
		player:SetAttribute("InSquadBoothId", 0)
	end
	if tostring(player:GetAttribute("SquadBoothState") or "") ~= "" then
		player:SetAttribute("SquadBoothState", "")
	end
	if player:GetAttribute("SquadBoothIsLeader") == true then
		player:SetAttribute("SquadBoothIsLeader", false)
	end
	if (tonumber(player:GetAttribute("SquadBoothMaxPlayers")) or 0) ~= 0 then
		player:SetAttribute("SquadBoothMaxPlayers", 0)
	end
	if (tonumber(player:GetAttribute("SquadBoothCurrentPlayers")) or 0) ~= 0 then
		player:SetAttribute("SquadBoothCurrentPlayers", 0)
	end
	if (tonumber(player:GetAttribute("SquadBoothCountdown")) or -1) ~= -1 then
		player:SetAttribute("SquadBoothCountdown", -1)
	end
	if (tonumber(player:GetAttribute("SquadBoothCount")) or 0) ~= 0 then
		player:SetAttribute("SquadBoothCount", 0)
	end
	if (tonumber(player:GetAttribute("SquadBoothMax")) or 4) ~= 4 then
		player:SetAttribute("SquadBoothMax", 4)
	end
end

local function resetSquadBoothRuntimeToIdle(booth: SquadMatchmakingBoothRuntime)
	table.clear(booth.Occupants)
	booth.State = "Idle"
	booth.HostUserId = 0
	booth.MaxPlayers = 0
	booth.ConfiguringElapsed = 0
	booth.CountdownRemaining = -1
	booth.LastCount = 0
	booth.FullFlashUntil = 0
end

local function syncBoothOccupantAttributes(booth: SquadMatchmakingBoothRuntime)
	local count = #booth.Occupants
	if count == 0 then
		booth.State = "Idle"
		booth.HostUserId = 0
		booth.MaxPlayers = 0
		booth.ConfiguringElapsed = 0
		booth.CountdownRemaining = -1
		booth.LastCount = 0
		return
	end

	-- Ensure HostUserId points to an active occupant; promote next occupant if Host left!
	local hostFound = false
	for _, occ in ipairs(booth.Occupants) do
		if occ and occ.Parent == Players and occ.UserId == booth.HostUserId then
			hostFound = true
			break
		end
	end
	if not hostFound then
		local firstOcc = booth.Occupants[1]
		booth.HostUserId = if firstOcc then firstOcc.UserId else 0
	end

	if booth.State == "Idle" then
		booth.State = "Configuring"
		booth.MaxPlayers = 0
		booth.ConfiguringElapsed = 0
		booth.CountdownRemaining = -1
	end

	local bState = booth.State
	local maxP = if bState == "Countdown" then math.clamp(booth.MaxPlayers, 1, 4) else 0
	local legacyMax = if maxP > 0 then maxP else 4
	local cdVal = if bState == "Countdown"
		then math.max(1, math.ceil(math.max(0, booth.CountdownRemaining)))
		else -1

	for _, occ in ipairs(booth.Occupants) do
		if occ and occ.Parent == Players then
			local isLeader = (occ.UserId == booth.HostUserId)
			if occ:GetAttribute("InSquadBoothId") ~= booth.BoothIndex then
				occ:SetAttribute("InSquadBoothId", booth.BoothIndex)
			end
			if occ:GetAttribute("SquadBoothIsLeader") ~= isLeader then
				occ:SetAttribute("SquadBoothIsLeader", isLeader)
			end
			if occ:GetAttribute("SquadBoothState") ~= bState then
				occ:SetAttribute("SquadBoothState", bState)
			end
			if occ:GetAttribute("SquadBoothMaxPlayers") ~= maxP then
				occ:SetAttribute("SquadBoothMaxPlayers", maxP)
			end
			if occ:GetAttribute("SquadBoothCurrentPlayers") ~= count then
				occ:SetAttribute("SquadBoothCurrentPlayers", count)
			end
			if occ:GetAttribute("SquadBoothCountdown") ~= cdVal then
				occ:SetAttribute("SquadBoothCountdown", cdVal)
			end
			if occ:GetAttribute("SquadBoothCount") ~= count then
				occ:SetAttribute("SquadBoothCount", count)
			end
			if occ:GetAttribute("SquadBoothMax") ~= legacyMax then
				occ:SetAttribute("SquadBoothMax", legacyMax)
			end
		end
	end
end

local function teleportPlayerOutsideSquadBooth(
	player: Player,
	booth: SquadMatchmakingBoothRuntime,
	outDistance: number,
	keepCurrentFacing: boolean
)
	local char = player.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if not (char and hrp and hrp:IsA("BasePart")) then
		return
	end
	if hrp.Position.Y < 240.0 then
		return
	end

	unseatPlayerCleanly(player)

	local targetPos: Vector3
	if not keepCurrentFacing then
		local dist = math.max(8.4, outDistance)
		targetPos = Vector3.new(
			math.clamp(booth.Center.X, -72.0, 72.0),
			booth.GroundY + 3.15,
			math.clamp(booth.Center.Z + dist, 372.0, 496.0)
		)
		char:PivotTo(CFrame.lookAt(targetPos, targetPos + Vector3.new(0, 0, 24.0)))
	else
		local dx = hrp.Position.X - booth.Center.X
		local dz = hrp.Position.Z - booth.Center.Z
		if math.abs(dx) > math.abs(dz) * 1.35 then
			local outX = booth.Center.X + (if dx >= 0 then 8.6 else -8.6)
			targetPos = Vector3.new(
				math.clamp(outX, -72.0, 72.0),
				booth.GroundY + 3.15,
				math.clamp(hrp.Position.Z, 371.0, 496.0)
			)
		else
			targetPos = Vector3.new(
				math.clamp(hrp.Position.X, -72.0, 72.0),
				booth.GroundY + 3.15,
				math.clamp(booth.Center.Z + math.max(8.4, outDistance), 372.0, 496.0)
			)
		end
		local rotOnly = hrp.CFrame - hrp.CFrame.Position
		char:PivotTo(CFrame.new(targetPos) * rotOnly)
	end

	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.AssemblyAngularVelocity = Vector3.zero
end

local function configureSquadBoothParty(booth: SquadMatchmakingBoothRuntime, rawChosenMax: number)
	local occCount = math.max(1, #booth.Occupants)
	local chosenMax = math.clamp(math.max(occCount, math.floor(rawChosenMax)), 1, 4)
	booth.MaxPlayers = chosenMax
	booth.State = "Countdown"
	booth.ConfiguringElapsed = 0

	if chosenMax == 1 then
		booth.CountdownRemaining = 5.0
	else
		booth.CountdownRemaining = 15.0
		if #booth.Occupants >= chosenMax then
			booth.CountdownRemaining = math.min(booth.CountdownRemaining, 4.0)
		end
	end
	booth.LastCount = #booth.Occupants
	syncBoothOccupantAttributes(booth)
	refreshSquadBoothVisuals(booth)
end

local function removePlayerFromAllSquadBooths(player: Player)
	for _, booth in ipairs(activeSquadBooths) do
		local removedAny = false
		for idx = #booth.Occupants, 1, -1 do
			if booth.Occupants[idx] == player then
				table.remove(booth.Occupants, idx)
				removedAny = true
			end
		end
		if removedAny then
			if #booth.Occupants == 0 then
				resetSquadBoothRuntimeToIdle(booth)
			else
				syncBoothOccupantAttributes(booth)
			end
			refreshSquadBoothVisuals(booth)
		elseif #booth.Occupants == 0 and booth.State ~= "Idle" then
			resetSquadBoothRuntimeToIdle(booth)
			refreshSquadBoothVisuals(booth)
		end
	end
	if player and player.Parent == Players then
		resetPlayerSquadBoothAttributes(player)
	end
end
removePlayerFromAllSquadBoothsRef = removePlayerFromAllSquadBooths

local function buildCityDeployRaycastParams(sheltersFolder: Instance?): RaycastParams
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	local excludes: { Instance } = {}
	if sheltersFolder then
		table.insert(excludes, sheltersFolder)
	end
	local lobbyBase = Workspace:FindFirstChild("CommandLobbyBase")
	if lobbyBase then
		table.insert(excludes, lobbyBase)
	end
	for _, folderName in ipairs({
		"Vehicles",
		"PlayerVehicles",
		"TrafficVehicles",
		"LeoCityAI",
		"LeoCityMissions",
		"LeoCityEnemyPatrols",
		"AlienMonsters",
		"Aliens",
	}) do
		local f = Workspace:FindFirstChild(folderName)
		if f then
			table.insert(excludes, f)
		end
	end
	local leoCity = Workspace:FindFirstChild("LeoCity")
	if leoCity then
		for _, subName in ipairs({ "DestructibleProps", "InteractiveZones", "TrafficLights" }) do
			local sub = leoCity:FindFirstChild(subName)
			if sub then
				table.insert(excludes, sub)
			end
		end
	end
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then
			table.insert(excludes, p.Character)
		end
	end
	rp.FilterDescendantsInstances = excludes
	rp.IgnoreWater = true
	return rp
end

local function resolvePlayerDeployCFrames(
	plr: Player,
	memberIndex: number,
	sheltersFolder: Folder?,
	usedDeploySpots: { Vector3 }
): (CFrame, CFrame)
	local savedPos = plr:GetAttribute("SavedResumeWorldPos")
	if
		typeof(savedPos) == "Vector3"
		and savedPos.Y < 240.0
		and savedPos.Y > -5.0
		and math.abs(savedPos.X) <= 1680.0
		and math.abs(savedPos.Z) <= 1680.0
	then
		local rp = buildCityDeployRaycastParams(sheltersFolder)
		local resX = savedPos.X
		local resZ = savedPos.Z
		for _, prev in ipairs(usedDeploySpots) do
			local dx = resX - prev.X
			local dz = resZ - prev.Z
			if (dx * dx + dz * dz) < 4.0 then
				resX = math.clamp(resX + 2.8, -1680.0, 1680.0)
			end
		end

		local safeGroundY = 0.16
		local lowStartY = math.clamp(savedPos.Y + 4.5, 4.0, 22.0)
		local lowHit = Workspace:Raycast(
			Vector3.new(resX, lowStartY, resZ),
			Vector3.new(0, -(lowStartY + 6.0), 0),
			rp
		)
		if lowHit and lowHit.Position.Y >= -4.5 and lowHit.Position.Y <= (savedPos.Y + 3.5) then
			safeGroundY = lowHit.Position.Y
		else
			local hit = Workspace:Raycast(
				Vector3.new(resX, savedPos.Y + 35.0, resZ),
				Vector3.new(0, -90.0, 0),
				rp
			)
			if hit and hit.Position.Y >= -4.5 and hit.Position.Y <= math.max(10.0, savedPos.Y + 5.0) then
				safeGroundY = hit.Position.Y
			elseif sheltersFolder then
				safeGroundY = sampleShelterGroundY(resX, resZ, sheltersFolder, math.clamp(savedPos.Y - 3.0, 0.16, 24.0))
			else
				safeGroundY = math.clamp(savedPos.Y - 3.0, 0.16, 24.0)
			end
		end

		local standY = safeGroundY + 3.05
		local deployPos = Vector3.new(resX, standY, resZ)
		table.insert(usedDeploySpots, deployPos)

		local deployCF: CFrame
		local savedYaw = tonumber(plr:GetAttribute("SavedResumeYaw"))
		if savedYaw ~= nil then
			local yawRad = if math.abs(savedYaw) > (math.pi * 2 + 0.001) then math.rad(savedYaw) else savedYaw
			deployCF = CFrame.new(deployPos) * CFrame.Angles(0, yawRad, 0)
		else
			deployCF = CFrame.lookAt(deployPos, deployPos + Vector3.new(0, 0, -60.0))
		end

		local distFromHqSq = resX * resX + (resZ - 8.0) * (resZ - 8.0)
		if distFromHqSq > (38.0 * 38.0) then
			local candidateCarPos = (deployCF * CFrame.new(8.5, 0, -2.0)).Position
			local cx = math.clamp(candidateCarPos.X, -1675.0, 1675.0)
			local cz = math.clamp(candidateCarPos.Z, -1675.0, 1675.0)
			local carHit = Workspace:Raycast(Vector3.new(cx, safeGroundY + 25.0, cz), Vector3.new(0, -50.0, 0), rp)
			if carHit and math.abs(carHit.Position.Y - safeGroundY) <= 4.5 then
				local checkBoxCF = CFrame.new(cx, carHit.Position.Y + 3.0, cz)
				local boxParams = OverlapParams.new()
				boxParams.FilterType = Enum.RaycastFilterType.Exclude
				boxParams.FilterDescendantsInstances = rp.FilterDescendantsInstances
				local blockers = Workspace:GetPartBoundsInBox(checkBoxCF, Vector3.new(7.5, 4.5, 13.5), boxParams)
				local clearForCar = true
				for _, bp in ipairs(blockers) do
					if bp.CanCollide and bp.Transparency < 0.95 and not CollectionService:HasTag(bp, "Destructible") then
						clearForCar = false
						break
					end
				end
				if clearForCar then
					local carOrigin = Vector3.new(cx, carHit.Position.Y + 2.65, cz)
					local lookDir = Vector3.new(deployCF.LookVector.X, 0, deployCF.LookVector.Z)
					if lookDir.Magnitude < 0.05 then
						lookDir = Vector3.new(0, 0, -1)
					end
					return deployCF, CFrame.lookAt(carOrigin, carOrigin + lookDir.Unit * 30.0)
				end
			end
		end

		local hqCarPos = Vector3.new(13.5, 2.8, 4.0 - (memberIndex - 1) * 11.5)
		local hqCarCF = CFrame.lookAt(hqCarPos, hqCarPos + Vector3.new(0, 0, -30.0))
		return deployCF, hqCarCF
	end

	local deployX = -4.5 + (memberIndex - 1) * 3.0
	local deployZ = 8.0
	local groundY = if sheltersFolder
		then sampleShelterGroundY(deployX, deployZ, sheltersFolder, 0.16)
		else 0.16
	local standY = groundY + 3.05
	local deployPos = Vector3.new(deployX, standY, deployZ)
	table.insert(usedDeploySpots, deployPos)
	local deployCF = CFrame.lookAt(deployPos, Vector3.new(deployX, standY, -60.0))

	local carPos = Vector3.new(13.5, 2.8, 4.0 - (memberIndex - 1) * 11.5)
	local carParkCF = CFrame.lookAt(carPos, carPos + Vector3.new(0, 0, -30.0))
	return deployCF, carParkCF
end

local function deploySquadMembers(members: { Player }, boothIndex: number)
	if #members == 0 then
		return
	end
	nextSquadIdCounter += 1
	local squadId = string.format("Squad_%d_%d", math.max(1, boothIndex), nextSquadIdCounter)
	local rawShelters = Workspace:FindFirstChild("LeoCitySafeShelters")
	local sheltersFolder = if rawShelters and rawShelters:IsA("Folder") then rawShelters else nil
	local squadSize = #members
	local usedDeploySpots: { Vector3 } = {}

	for i, plr in ipairs(members) do
		if plr and plr.Parent == Players then
			playerActiveShopPad[plr.UserId] = nil
			leaveBoothGraceUntil[plr.UserId] = nil
			clientEnteredBoothHoldUntil[plr.UserId] = nil
			pcall(function()
				Remotes.OpenSpeedShop:FireClient(plr, false)
			end)

			if plr:GetAttribute("InsideAlienSpaceship") == true then
				plr:SetAttribute("InsideAlienSpaceship", false)
				plr:SetAttribute("SpaceshipEscapeStage", "")
			end
			plr:SetAttribute("InCommandLobby", false)
			resetPlayerSquadBoothAttributes(plr)
			plr:SetAttribute("ActiveSquadId", squadId)
			plr:SetAttribute("SquadSize", squadSize)
			plr:SetAttribute("HasDeployedOnce", true)

			unseatPlayerCleanly(plr)

			local deployCF, carParkCF = resolvePlayerDeployCFrames(plr, i, sheltersFolder, usedDeploySpots)

			local char = plr.Character
			local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if char and hrp and hrp:IsA("BasePart") then
				char:PivotTo(deployCF)
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
			end

			parkPlayerVehicleAtCFrame(plr, carParkCF)

			NotificationRemote:FireClient(plr, {
				Title = string.format("SQUAD DEPLOYED (%d/4)", squadSize),
				Message = "SHOOT OR RAM THE ALIENS AHEAD!",
				Category = "Squad",
				Duration = 3.5,
			})
		end
	end
end

local function deploySquadBooth(boothIndex: number)
	local booth = activeSquadBooths[boothIndex]
	if not booth then
		return
	end
	local members: { Player } = {}
	for _, occ in ipairs(booth.Occupants) do
		if occ and occ.Parent == Players then
			table.insert(members, occ)
		end
	end
	resetSquadBoothRuntimeToIdle(booth)
	refreshSquadBoothVisuals(booth)

	if #members > 0 then
		deploySquadMembers(members, boothIndex)
	end
end
deploySquadBoothRef = deploySquadBooth

local function isPositionInsideSquadBooth(pos: Vector3, booth: SquadMatchmakingBoothRuntime): boolean
	local dz = pos.Z - booth.Center.Z
	return math.abs(pos.X - booth.Center.X) <= 7.25
		and dz >= -5.25
		and dz <= 6.50
		and math.abs(pos.Y - booth.GroundY) <= 9.0
end

local function isPositionWithinSquadBoothClientTolerance(pos: Vector3, booth: SquadMatchmakingBoothRuntime): boolean
	local dz = pos.Z - booth.Center.Z
	return math.abs(pos.X - booth.Center.X) <= 10.5
		and dz >= -7.5
		and dz <= 9.8
		and math.abs(pos.Y - booth.GroundY) <= 12.0
end

local function tryEnrollPlayerInSquadBooth(
	player: Player,
	booth: SquadMatchmakingBoothRuntime,
	allowClientTolerance: boolean
): boolean
	if player:GetAttribute("InCommandLobby") ~= true then
		return false
	end
	local now = os.clock()
	if now < (leaveBoothGraceUntil[player.UserId] or 0) then
		return false
	end
	if playerActiveShopPad[player.UserId] ~= nil then
		return false
	end
	for _, existingBooth in ipairs(activeSquadBooths) do
		for _, occ in ipairs(existingBooth.Occupants) do
			if occ == player then
				return existingBooth == booth
			end
		end
	end

	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if not (hum and hum.Health > 0 and hrp and hrp:IsA("BasePart")) then
		return false
	end
	local inRange = isPositionInsideSquadBooth(hrp.Position, booth)
		or (allowClientTolerance and isPositionWithinSquadBoothClientTolerance(hrp.Position, booth))
	if not inRange then
		return false
	end

	local cap = if booth.State == "Countdown" and booth.MaxPlayers > 0
		then math.clamp(booth.MaxPlayers, 1, 4)
		elseif booth.State == "Configuring" and booth.MaxPlayers == 1 then 1
		else 4
	if #booth.Occupants < cap then
		local wasEmpty = (#booth.Occupants == 0) or (booth.State == "Idle")
		table.insert(booth.Occupants, player)
		if allowClientTolerance then
			clientEnteredBoothHoldUntil[player.UserId] = now + 0.65
		end
		if wasEmpty then
			booth.HostUserId = player.UserId
			booth.State = "Configuring"
			booth.MaxPlayers = 0
			booth.ConfiguringElapsed = 0
			booth.CountdownRemaining = -1
		elseif booth.State == "Countdown" and #booth.Occupants >= cap then
			booth.CountdownRemaining = math.min(booth.CountdownRemaining, 4.0)
		end
		syncBoothOccupantAttributes(booth)
		refreshSquadBoothVisuals(booth)
		return true
	else
		teleportPlayerOutsideSquadBooth(player, booth, 8.4, true)
		booth.FullFlashUntil = now + 2.4
		refreshSquadBoothVisuals(booth)
		if now >= (fullBoothNotifyUntil[player.UserId] or 0) then
			fullBoothNotifyUntil[player.UserId] = now + 2.2
			local fullCount = #booth.Occupants
			NotificationRemote:FireClient(player, {
				Title = string.format("POD FULL (%d/%d)", fullCount, cap),
				Message = string.format("POD FULL (%d/%d) - STEP INTO ANOTHER SQUAD POD!", fullCount, cap),
				Category = "Squad",
				Duration = 2.2,
			})
		end
		return false
	end
end

local function findPlayerActiveSquadBooth(player: Player): (number?, SquadMatchmakingBoothRuntime?)
	for bIdx, booth in ipairs(activeSquadBooths) do
		for _, occ in ipairs(booth.Occupants) do
			if occ == player then
				return bIdx, booth
			end
		end
	end
	local char = player.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if hrp and hrp:IsA("BasePart") and os.clock() >= (leaveBoothGraceUntil[player.UserId] or 0) then
		for bIdx, booth in ipairs(activeSquadBooths) do
			if isPositionInsideSquadBooth(hrp.Position, booth) then
				if tryEnrollPlayerInSquadBooth(player, booth, false) then
					return bIdx, booth
				end
			end
		end
	end
	return nil, nil
end

SquadDeployNowRemote.OnServerEvent:Connect(function(player: Player, actionOrBoothId: any, arg2: any, arg3: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or player.Parent ~= Players then
		return
	end

	-- A) Structured Squad Booth Party Actions ("EnterBooth", "TouchShopPad", "ConfigureBooth", "LeaveBooth", "StartNow", "DeployNow", "InstantSoloDeploy")
	if type(actionOrBoothId) == "string" then
		local action = actionOrBoothId

		if action == "EnterBooth" then
			if #activeSquadBooths == 0 then
				return
			end
			local boothIdx = math.clamp(math.floor(tonumber(arg2) or 1), 1, #activeSquadBooths)
			local targetBooth = activeSquadBooths[boothIdx]
			if targetBooth then
				tryEnrollPlayerInSquadBooth(player, targetBooth, true)
			end
			return
		elseif action == "TouchShopPad" then
			if #activeShopBoothPads == 0 then
				return
			end
			local char = player.Character
			local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
			local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if not (hum and hum.Health > 0 and not hum.Sit and hum.SeatPart == nil and hrp and hrp:IsA("BasePart")) then
				return
			end
			local pos = hrp.Position
			local inLobby = (player:GetAttribute("InCommandLobby") == true)
			local requestedTarget = if type(arg2) == "string" then arg2 else ""
			local alreadyOpenedLocally = (arg3 == true)

			for _, pad in ipairs(activeShopBoothPads) do
				if pad.GroundY > 200 and not inLobby then
					continue
				end
				if requestedTarget ~= "" and pad.ModalTarget ~= requestedTarget and pad.Id ~= requestedTarget then
					continue
				end
				local dx = pos.X - pad.PadCenter.X
				local dz = pos.Z - pad.PadCenter.Z
				local distXZ = math.sqrt(dx * dx + dz * dz)
				if distXZ <= 8.2 and math.abs(pos.Y - pad.GroundY) <= 11.0 then
					clientEnteredBoothHoldUntil[player.UserId] = nil
					removePlayerFromAllSquadBooths(player)
					playerActiveShopPad[player.UserId] = pad.ModalTarget
					if not alreadyOpenedLocally then
						Remotes.OpenSpeedShop:FireClient(player, pad.ModalTarget)
					end
					break
				end
			end
			return
		elseif action == "ConfigureBooth" then
			local bIdx, booth = findPlayerActiveSquadBooth(player)
			if not booth then
				local reqId = if arg3 ~= nil then math.floor(tonumber(arg2) or 0) else 0
				if reqId >= 1 and activeSquadBooths[reqId] then
					local targetBooth = activeSquadBooths[reqId]
					if tryEnrollPlayerInSquadBooth(player, targetBooth, true) then
						bIdx = reqId
						booth = targetBooth
					end
				else
					for candIdx, candBooth in ipairs(activeSquadBooths) do
						if tryEnrollPlayerInSquadBooth(player, candBooth, true) then
							bIdx = candIdx
							booth = candBooth
							break
						end
					end
				end
			end
			if booth and bIdx then
				if booth.HostUserId == 0 then
					booth.HostUserId = player.UserId
				end
				if booth.HostUserId == player.UserId then
					local rawChosen = if arg3 ~= nil then tonumber(arg3) else tonumber(arg2)
					configureSquadBoothParty(booth, rawChosen or 1)
				end
			end
			return
		elseif action == "LeaveBooth" then
			leaveBoothGraceUntil[player.UserId] = os.clock() + 1.05
			clientEnteredBoothHoldUntil[player.UserId] = nil
			local targetBooth: SquadMatchmakingBoothRuntime? = nil
			for _, booth in ipairs(activeSquadBooths) do
				for _, occ in ipairs(booth.Occupants) do
					if occ == player then
						targetBooth = booth
						break
					end
				end
				if targetBooth then
					break
				end
			end
			if not targetBooth then
				local reqId = math.floor(tonumber(arg2) or tonumber(player:GetAttribute("InSquadBoothId")) or 0)
				if reqId >= 1 and activeSquadBooths[reqId] then
					targetBooth = activeSquadBooths[reqId]
				end
			end
			removePlayerFromAllSquadBooths(player)
			if targetBooth then
				teleportPlayerOutsideSquadBooth(player, targetBooth, 8.4, false)
			end
			return
		elseif action == "InstantSoloDeploy" then
			removePlayerFromAllSquadBooths(player)
			local char = player.Character
			local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
			local inLobby = (player:GetAttribute("InCommandLobby") == true)
				or (hrp ~= nil and hrp:IsA("BasePart") and hrp.Position.Y >= 240.0)
			if inLobby then
				deploySquadMembers({ player }, 1)
			end
			return
		elseif action == "StartNow" or action == "DeployNow" then
			local bIdx, booth = findPlayerActiveSquadBooth(player)
			if booth and bIdx then
				if booth.HostUserId == player.UserId or #booth.Occupants <= 1 then
					deploySquadBooth(bIdx)
				end
				return
			end
			local reqId = math.floor(tonumber(arg2) or 1)
			local char = player.Character
			local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
			local inLobby = (player:GetAttribute("InCommandLobby") == true)
				or (hrp ~= nil and hrp:IsA("BasePart") and hrp.Position.Y >= 240.0)
			if inLobby then
				deploySquadMembers({ player }, math.max(1, reqId))
			end
			return
		end
	end

	-- B) Backwards Compatibility for Direct Numeric Booth Deploy Calls: SquadDeployNow:FireServer(1) / (boothId)
	if type(actionOrBoothId) == "number" then
		local reqIdx = math.clamp(math.floor(actionOrBoothId), 1, math.max(1, #activeSquadBooths))
		local curIdx, _ = findPlayerActiveSquadBooth(player)
		if curIdx then
			deploySquadBooth(curIdx)
			return
		end
		local reqBooth = activeSquadBooths[reqIdx]
		if reqBooth and #reqBooth.Occupants > 0 then
			local inList = false
			for _, occ in ipairs(reqBooth.Occupants) do
				if occ == player then
					inList = true
					break
				end
			end
			if not inList and #reqBooth.Occupants < 4 then
				table.insert(reqBooth.Occupants, player)
			end
			deploySquadBooth(reqIdx)
			return
		end
		deploySquadMembers({ player }, reqIdx)
		return
	end

	-- C) Legacy No-Arg Call: SquadDeployNow:FireServer()
	local bIdx, booth = findPlayerActiveSquadBooth(player)
	if booth and bIdx then
		-- While Host is actively selecting 1/2/3/4 players in "Configuring", do not prematurely skip selection on [E]/ButtonX!
		if booth.State == "Countdown" and (booth.HostUserId == player.UserId or #booth.Occupants <= 1) then
			deploySquadBooth(bIdx)
		end
		return
	end

	-- Quick Play from anywhere inside Sky Command Lobby (outside booths)
	local char = player.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	local inLobby = (player:GetAttribute("InCommandLobby") == true)
		or (hrp ~= nil and hrp:IsA("BasePart") and hrp.Position.Y >= 240.0)
	if inLobby then
		deploySquadMembers({ player }, 1)
	end
end)

ReturnToCommandLobbyRemote.OnServerEvent:Connect(function(player: Player)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or player.Parent ~= Players then
		return
	end
	local now = os.clock()
	if now < (returnLobbyCooldownUntil[player.UserId] or 0) then
		return
	end
	returnLobbyCooldownUntil[player.UserId] = now + 0.55

	local wasInsideSpaceship = (player:GetAttribute("InsideAlienSpaceship") == true)
	if wasInsideSpaceship then
		player:SetAttribute("InsideAlienSpaceship", false)
		player:SetAttribute("SpaceshipEscapeStage", "")
	end

	local preChar = player.Character
	local preHrp = if preChar then preChar:FindFirstChild("HumanoidRootPart") else nil
	if
		not wasInsideSpaceship
		and player:GetAttribute("InCommandLobby") ~= true
		and preHrp
		and preHrp:IsA("BasePart")
		and preHrp.Position.Y < 240.0
		and preHrp.Position.Y > -5.0
		and math.abs(preHrp.Position.X) <= 1680.0
		and math.abs(preHrp.Position.Z) <= 1680.0
	then
		player:SetAttribute("SavedResumeWorldPos", preHrp.Position)
		local _, yawRad, _ = preHrp.CFrame:ToEulerAnglesYXZ()
		player:SetAttribute("SavedResumeYaw", yawRad)
	end

	clientEnteredBoothHoldUntil[player.UserId] = nil
	removePlayerFromAllSquadBooths(player)
	playerActiveShopPad[player.UserId] = nil
	pcall(function()
		Remotes.OpenSpeedShop:FireClient(player, false)
	end)

	unseatPlayerCleanly(player)

	player:SetAttribute("InCommandLobby", true)
	resetPlayerSquadBoothAttributes(player)

	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if hum and hum.Health > 0 then
		hum.Health = hum.MaxHealth
	end
	local maxDefShield = tonumber(player:GetAttribute("PlayerMaxShield") or player:GetAttribute("DefenderMaxShield")) or 0
	if maxDefShield > 0 then
		player:SetAttribute("DefenderShield", maxDefShield)
		player:SetAttribute("PlayerShield", maxDefShield)
	end
	local maxShield = tonumber(player:GetAttribute("MaxArmorShield") or player:GetAttribute("MaxShield")) or 0
	if maxShield > 0 then
		player:SetAttribute("ArmorShield", maxShield)
		if player:GetAttribute("Shield") ~= nil then
			player:SetAttribute("Shield", maxShield)
		end
	end

	if char and hrp and hrp:IsA("BasePart") then
		local lobbyCF = resolveLobbyOnFootSpawnCFrame(player, char)
		char:PivotTo(lobbyCF)
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
	end

	parkPlayerVehicleAtCFrame(player, resolveLobbySideBayVehicleCFrame(player))

	NotificationRemote:FireClient(player, {
		Title = "COMMAND LOBBY",
		Message = "STEP IN A SQUAD POD (1-4P) OR VISIT SHOP BOOTHS!",
		Category = "Squad",
		Duration = 3.0,
	})
end)

local function setupPlayer(player: Player)
	player:SetAttribute("PlaytimeSeconds", tonumber(player:GetAttribute("PlaytimeSeconds")) or 0)
	player:SetAttribute("ReadyGiftCount", 0)
	player:SetAttribute("NextGiftSecondsLeft", 0)
	player:SetAttribute("RebirthCount", 0)
	player:SetAttribute("RebirthMultiplier", 1)
	player:SetAttribute("ShredderCooldownRemaining", 0)
	player:SetAttribute("InCommandLobby", true)
	player:SetAttribute("InSquadBoothId", 0)
	player:SetAttribute("SquadBoothState", "")
	player:SetAttribute("SquadBoothIsLeader", false)
	player:SetAttribute("SquadBoothMaxPlayers", 0)
	player:SetAttribute("SquadBoothCurrentPlayers", 0)
	player:SetAttribute("SquadBoothCountdown", -1)
	player:SetAttribute("SquadBoothCount", 0)
	player:SetAttribute("SquadBoothMax", 4)
	if player:GetAttribute("InsideSafeShelter") == nil then
		player:SetAttribute("InsideSafeShelter", false)
	end
	if player:GetAttribute("ActiveShelterName") == nil then
		player:SetAttribute("ActiveShelterName", "")
	end
	player:GetAttributeChangedSignal("ActiveAlienWave"):Connect(function()
		local pWave = tonumber(player:GetAttribute("ActiveAlienWave")) or 1
		if pWave > lastObservedAlienWave then
			lastObservedAlienWave = pWave
			triggerShelterVictoryCheer(5.5)
		end
	end)

	local function onLobbyCharacterSpawned(character: Model)
		local function ensureSkyLobbyPlacement(forcePivot: boolean)
			if player.Parent ~= Players or player.Character ~= character then
				return
			end
			local hum = character:FindFirstChildOfClass("Humanoid")
			local hrp = character:FindFirstChild("HumanoidRootPart")
			if not (hum and hum.Health > 0 and hrp and hrp:IsA("BasePart")) then
				return
			end
			local shouldBeInSkyLobby = (player:GetAttribute("HasDeployedOnce") ~= true)
				or (player:GetAttribute("InCommandLobby") == true)
			if shouldBeInSkyLobby then
				if player:GetAttribute("InCommandLobby") ~= true then
					player:SetAttribute("InCommandLobby", true)
				end
				unseatPlayerCleanly(player)
				local outsideSkyHangar = (hrp.Position.Y < 318.0)
					or (hrp.Position.Y > 353.5)
					or (math.abs(hrp.Position.X) > 76.2)
					or (hrp.Position.Z < 367.5)
					or (hrp.Position.Z > 500.5)
				if forcePivot or outsideSkyHangar then
					local lobbyCF = resolveLobbyOnFootSpawnCFrame(player, character)
					character:PivotTo(lobbyCF)
					hrp.AssemblyLinearVelocity = Vector3.zero
					hrp.AssemblyAngularVelocity = Vector3.zero
				end
			else
				-- Already-deployed player respawning on ground HQ Plaza (Y < 100): keep InCommandLobby = false!
				if hrp.Position.Y < 100.0 and player:GetAttribute("InCommandLobby") == true then
					player:SetAttribute("InCommandLobby", false)
				end
				resetPlayerSquadBoothAttributes(player)
			end
		end

		task.defer(ensureSkyLobbyPlacement, true)
		task.delay(0.36, function()
			ensureSkyLobbyPlacement(false)
		end)
	end

	player.CharacterAdded:Connect(onLobbyCharacterSpawned)
	if player.Character then
		task.spawn(onLobbyCharacterSpawned, player.Character)
	end
end

Players.PlayerAdded:Connect(setupPlayer)
for _, p in ipairs(Players:GetPlayers()) do
	setupPlayer(p)
end

Players.PlayerRemoving:Connect(function(player: Player)
	local uid = player.UserId
	shredderCooldownUntil[uid] = nil
	shredderNotifyUntil[uid] = nil
	shreddingLock[uid] = nil
	playerShelterStates[uid] = nil
	playerActiveShopPad[uid] = nil
	fullBoothNotifyUntil[uid] = nil
	leaveBoothGraceUntil[uid] = nil
	clientEnteredBoothHoldUntil[uid] = nil
	returnLobbyCooldownUntil[uid] = nil
	removePlayerFromAllSquadBooths(player)
end)

-- Fast ~33 Hz (0.03s) Heartbeat Accumulator + Hardware .Touched Instant Evaluation for Squad Pods & Shop Booths
do
	local SHOP_PAD_TRIGGER_RADIUS = 5.35
	local SHOP_PAD_RELEASE_HYSTERESIS = 6.60
	local BOOTH_STEP_INTERVAL = 0.03

	local lastBoothEvalClock = os.clock()
	local boothHeartbeatAccum = 0.0
	local boothStepRunning = false

	local function stepSquadAndShopBooths(now: number, stepDt: number)
		if boothStepRunning then
			return
		end
		boothStepRunning = true

		local onlinePlayers = Players:GetPlayers()
		local assignedBoothByPlayer: { [Player]: number } = {}

		-- A. Walk-Up Shop Booth Ring Auto-Open Check FIRST (so stepping on a shop ring cancels any Squad Booth countdown!)
		if #activeShopBoothPads > 0 then
			for _, plr in ipairs(onlinePlayers) do
				local uid = plr.UserId
				local char = plr.Character
				local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
				local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
				if not (hum and hum.Health > 0 and not hum.Sit and hum.SeatPart == nil and hrp and hrp:IsA("BasePart")) then
					if hum and (hum.Sit or hum.SeatPart ~= nil) then
						playerActiveShopPad[uid] = nil
					end
					continue
				end

				local pos = hrp.Position
				local plrInLobby = (plr:GetAttribute("InCommandLobby") == true)
				local curLatched = playerActiveShopPad[uid]
				local latchedDistXZ = math.huge

				if curLatched ~= nil then
					local stillNearLatched = false
					for _, pad in ipairs(activeShopBoothPads) do
						if pad.ModalTarget == curLatched and math.abs(pos.Y - pad.GroundY) <= 8.5 then
							local dx = pos.X - pad.PadCenter.X
							local dz = pos.Z - pad.PadCenter.Z
							local distXZ = math.sqrt(dx * dx + dz * dz)
							if distXZ <= SHOP_PAD_RELEASE_HYSTERESIS then
								stillNearLatched = true
								if distXZ < latchedDistXZ then
									latchedDistXZ = distXZ
								end
							end
						end
					end
					if not stillNearLatched then
						playerActiveShopPad[uid] = nil
						curLatched = nil
					else
						-- Allow instant switch if player walked directly onto a different closer shop pad
						for _, pad in ipairs(activeShopBoothPads) do
							if pad.GroundY > 200 and not plrInLobby then
								continue
							end
							if pad.ModalTarget ~= curLatched and math.abs(pos.Y - pad.GroundY) <= 8.0 then
								local dx = pos.X - pad.PadCenter.X
								local dz = pos.Z - pad.PadCenter.Z
								local distXZ = math.sqrt(dx * dx + dz * dz)
								if distXZ <= SHOP_PAD_TRIGGER_RADIUS and (distXZ + 0.25) < latchedDistXZ then
									curLatched = nil
									playerActiveShopPad[uid] = nil
									break
								end
							end
						end
					end
				end

				if curLatched == nil then
					for _, pad in ipairs(activeShopBoothPads) do
						if pad.GroundY > 200 and not plrInLobby then
							continue
						end
						local dx = pos.X - pad.PadCenter.X
						local dz = pos.Z - pad.PadCenter.Z
						local distXZ = math.sqrt(dx * dx + dz * dz)
						if distXZ <= SHOP_PAD_TRIGGER_RADIUS and math.abs(pos.Y - pad.GroundY) <= 8.0 then
							clientEnteredBoothHoldUntil[uid] = nil
							removePlayerFromAllSquadBooths(plr)
							playerActiveShopPad[uid] = pad.ModalTarget
							Remotes.OpenSpeedShop:FireClient(plr, pad.ModalTarget)
							break
						end
					end
				end
			end
		end

		-- B. 3 x 4-Player Squad Teleporter Pods inside Sky Command Lobby
		if #activeSquadBooths > 0 then
			-- 1) Keep existing occupants who are still alive, not browsing a shop pad, and inside their pod footprint
			for bIdx, booth in ipairs(activeSquadBooths) do
				local allowedCap = if booth.State == "Countdown" and booth.MaxPlayers > 0
					then math.clamp(booth.MaxPlayers, 1, 4)
					else 4
				local kept: { Player } = {}
				local removedSomeone = false
				for _, occ in ipairs(booth.Occupants) do
					local keepOcc = false
					if
						occ
						and occ.Parent == Players
						and not assignedBoothByPlayer[occ]
						and playerActiveShopPad[occ.UserId] == nil
						and now >= (leaveBoothGraceUntil[occ.UserId] or 0)
					then
						local char = occ.Character
						local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
						local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
						if hum and hum.Health > 0 and hrp and hrp:IsA("BasePart") then
							local insideNow = isPositionInsideSquadBooth(hrp.Position, booth)
								or (
									now < (clientEnteredBoothHoldUntil[occ.UserId] or 0)
									and isPositionWithinSquadBoothClientTolerance(hrp.Position, booth)
								)
							if insideNow and #kept < allowedCap then
								table.insert(kept, occ)
								assignedBoothByPlayer[occ] = bIdx
								keepOcc = true
							end
						end
					end
					if not keepOcc then
						removedSomeone = true
						if occ and occ.Parent == Players then
							clientEnteredBoothHoldUntil[occ.UserId] = nil
							resetPlayerSquadBoothAttributes(occ)
						end
					end
				end
				booth.Occupants = kept
				if #kept == 0 then
					if removedSomeone or booth.State ~= "Idle" or booth.LastCount > 0 then
						resetSquadBoothRuntimeToIdle(booth)
						refreshSquadBoothVisuals(booth)
					end
				elseif removedSomeone then
					syncBoothOccupantAttributes(booth)
					refreshSquadBoothVisuals(booth)
				end
			end

			-- 2) Check newly arriving players stepping into any Squad Teleporter Pod
			for _, plr in ipairs(onlinePlayers) do
				if
					not assignedBoothByPlayer[plr]
					and playerActiveShopPad[plr.UserId] == nil
					and now >= (leaveBoothGraceUntil[plr.UserId] or 0)
				then
					local char = plr.Character
					local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
					local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
					if hum and hum.Health > 0 and hrp and hrp:IsA("BasePart") then
						local pos = hrp.Position
						for bIdx, booth in ipairs(activeSquadBooths) do
							if isPositionInsideSquadBooth(pos, booth) then
								local cap = if booth.State == "Countdown" and booth.MaxPlayers > 0
									then math.clamp(booth.MaxPlayers, 1, 4)
									elseif booth.State == "Configuring" and booth.MaxPlayers == 1 then 1
									else 4
								if #booth.Occupants < cap then
									local wasEmpty = (#booth.Occupants == 0) or (booth.State == "Idle")
									table.insert(booth.Occupants, plr)
									assignedBoothByPlayer[plr] = bIdx
									if plr:GetAttribute("InCommandLobby") ~= true then
										plr:SetAttribute("InCommandLobby", true)
									end
									if wasEmpty then
										booth.HostUserId = plr.UserId
										booth.State = "Configuring"
										booth.MaxPlayers = 0
										booth.ConfiguringElapsed = 0
										booth.CountdownRemaining = -1
									elseif booth.State == "Countdown" and #booth.Occupants >= cap then
										booth.CountdownRemaining = math.min(booth.CountdownRemaining, 4.0)
									end
									syncBoothOccupantAttributes(booth)
									refreshSquadBoothVisuals(booth)
								else
									-- Pod is FULL: gently nudge walk-in outside the booth threshold (offsetZ = 8.4 > 6.50) and show POD FULL!
									teleportPlayerOutsideSquadBooth(plr, booth, 8.4, true)
									booth.FullFlashUntil = now + 2.4
									refreshSquadBoothVisuals(booth)
									if now >= (fullBoothNotifyUntil[plr.UserId] or 0) then
										fullBoothNotifyUntil[plr.UserId] = now + 2.2
										local fullCount = #booth.Occupants
										NotificationRemote:FireClient(plr, {
											Title = string.format("POD FULL (%d/%d)", fullCount, cap),
											Message = string.format("POD FULL (%d/%d) - STEP INTO ANOTHER SQUAD POD!", fullCount, cap),
											Category = "Squad",
											Duration = 2.2,
										})
									end
								end
								break
							end
						end
					end
				end
			end

			-- 3) Clear attributes on players who are not currently inside any Squad Pod
			for _, plr in ipairs(onlinePlayers) do
				if not assignedBoothByPlayer[plr] then
					resetPlayerSquadBoothAttributes(plr)
				end
			end

			-- 4) Advance booth state machine ("Idle" / "Configuring" / "Countdown"), sync visuals & attributes, and deploy!
			for bIdx, booth in ipairs(activeSquadBooths) do
				local curCount = #booth.Occupants
				if curCount == 0 then
					if booth.State ~= "Idle" or booth.LastCount > 0 then
						resetSquadBoothRuntimeToIdle(booth)
					end
					refreshSquadBoothVisuals(booth)
				elseif booth.State == "Configuring" then
					booth.ConfiguringElapsed += stepDt
					booth.LastCount = curCount
					if booth.ConfiguringElapsed >= 35.0 then
						-- Generous 35s AFK fallback to 1 (clamped to current occupants) if Host went AFK
						configureSquadBoothParty(booth, 1)
					else
						syncBoothOccupantAttributes(booth)
						refreshSquadBoothVisuals(booth)
					end
				else
					-- "Countdown" state
					local maxP = math.clamp(if booth.MaxPlayers > 0 then booth.MaxPlayers else 1, 1, 4)
					if booth.MaxPlayers ~= maxP then
						booth.MaxPlayers = maxP
					end
					booth.CountdownRemaining = math.max(0, booth.CountdownRemaining - stepDt)
					if curCount >= maxP then
						booth.CountdownRemaining = math.min(booth.CountdownRemaining, 4.0)
					end
					booth.LastCount = curCount

					if booth.CountdownRemaining <= 0.02 then
						deploySquadBooth(bIdx)
					else
						syncBoothOccupantAttributes(booth)
						refreshSquadBoothVisuals(booth)
					end
				end
			end
		end

		boothStepRunning = false
	end

	triggerImmediateBoothEvalRef = function()
		local now = os.clock()
		local stepDt = math.clamp(now - lastBoothEvalClock, 0.0, 0.25)
		lastBoothEvalClock = now
		boothHeartbeatAccum = 0.0
		stepSquadAndShopBooths(now, stepDt)
	end

	RunService.Heartbeat:Connect(function(dt: number)
		boothHeartbeatAccum += dt
		if boothHeartbeatAccum >= BOOTH_STEP_INTERVAL then
			boothHeartbeatAccum = 0.0
			local now = os.clock()
			local stepDt = math.clamp(now - lastBoothEvalClock, 0.0, 0.25)
			lastBoothEvalClock = now
			stepSquadAndShopBooths(now, stepDt)
		end
	end)
end

-- 0.4s Safe Shelter Protection, +25% Character/Vehicle Heal & ShelterStatusUpdated Sync Loop
task.spawn(function()
	local maxSquad = (type(GameConfig) == "table" and tonumber(GameConfig.MaxSquadPlayers)) or 4
	while true do
		task.wait(0.4)
		if #activeShelters == 0 then
			continue
		end
		local onlinePlayers = Players:GetPlayers()
		local squadCount = #onlinePlayers

		for _, player in ipairs(onlinePlayers) do
			local veh = findActivePlayerVehicle(player)
			local pos = getPlayerWorldPosition(player, veh)
			local isInside = false
			local shelterName = ""

			if pos then
				for _, sh in ipairs(activeShelters) do
					local dx = pos.X - sh.Center.X
					local dz = pos.Z - sh.Center.Z
					local dy = math.abs(pos.Y - sh.GroundY)
					if (dx * dx + dz * dz) <= (sh.Radius * sh.Radius) and dy <= (sh.Radius * 1.6) then
						isInside = true
						shelterName = sh.Name
						break
					end
				end
			end

			if player:GetAttribute("InsideSafeShelter") ~= isInside then
				player:SetAttribute("InsideSafeShelter", isInside)
			end
			if player:GetAttribute("ActiveShelterName") ~= shelterName then
				player:SetAttribute("ActiveShelterName", shelterName)
			end

			if isInside then
				local char = player.Character
				local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
				if hum and hum.Health > 0 and hum.Health < hum.MaxHealth then
					hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * 0.25)
				end
				if veh then
					local maxHP = math.max(1, tonumber(veh:GetAttribute("MaxHealth")) or 100)
					local curHP = tonumber(veh:GetAttribute("Health") or veh:GetAttribute("VehicleHealth")) or maxHP
					if curHP < maxHP then
						local nextHP = math.min(maxHP, curHP + maxHP * 0.25)
						veh:SetAttribute("Health", nextHP)
						veh:SetAttribute("VehicleHealth", nextHP)
						player:SetAttribute("VehicleHealth", nextHP)
					end
				end
			end

			local prev = playerShelterStates[player.UserId]
			local changed = (prev == nil)
				or (prev.Inside ~= isInside)
				or (prev.ShelterName ~= shelterName)
				or (isInside and prev.SquadCount ~= squadCount)
			if changed then
				playerShelterStates[player.UserId] = {
					Inside = isInside,
					ShelterName = shelterName,
					SquadCount = squadCount,
				}
				Remotes.ShelterStatusUpdated:FireClient(player, {
					InsideShelter = isInside,
					ShelterName = shelterName,
					SquadCount = squadCount,
					MaxSquad = maxSquad,
				})
			end
		end
	end
end)

task.spawn(function()
	while true do
		task.wait(1)
		local now = os.clock()
		for _, player in ipairs(Players:GetPlayers()) do
			local playSec = (tonumber(player:GetAttribute("PlaytimeSeconds")) or 0) + 1
			player:SetAttribute("PlaytimeSeconds", playSec)

			local readyAt = shredderCooldownUntil[player.UserId]
			if readyAt then
				local rem = math.max(0, math.ceil(readyAt - now))
				player:SetAttribute("ShredderCooldownRemaining", rem)
				if rem <= 0 then
					shredderCooldownUntil[player.UserId] = nil
				end
			end
		end
	end
end)

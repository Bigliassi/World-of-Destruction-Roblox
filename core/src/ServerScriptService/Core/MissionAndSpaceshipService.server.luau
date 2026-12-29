--!strict
-- Runs two connected world features:
--   1. Civic Rescue Side Missions along Grand Avenue (Firefighter Maya fires, 3D RescueCat escort to Safe House,
--      3D BabyStroller escort to Safe House, Officer Chen 3D PowerCells) with 100% matching HUD & 3D arrow targets.
--   2. Patrolling 3D AlienUFO with glowing cyan tractor-beam abduction (walking on foot lifts the player smoothly
--      all the way up into the UFO hatch and warps into the 3-chamber 3D Mothership Escape Raid with shootable
--      3D ReactorCores, guards, Warden, and TeleporterPad jackpot escape).
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Core.Config)
local Remotes = require(ReplicatedStorage.Core.Remotes)
local PlayerProfile = require(script.Parent.PlayerProfile)

local coreShared = ReplicatedStorage:WaitForChild("Core")
local coreWorld = Workspace:WaitForChild("Core")
local safeHouse = coreWorld:WaitForChild("SafeHouse")
local safeBounds = safeHouse:WaitForChild("SafeZoneBounds") :: BasePart
local mothership = coreWorld:WaitForChild("Mothership")
local arrivalPad = mothership:WaitForChild("ArrivalPad") :: BasePart
local gate1Field = mothership:WaitForChild("Gate1Field") :: BasePart
local gate2Field = mothership:WaitForChild("Gate2Field") :: BasePart
local escapePadZone = mothership:WaitForChild("EscapePadZone") :: BasePart
local markers = mothership:WaitForChild("Markers")

local generatedMeshes = ServerStorage:WaitForChild("GeneratedMeshes")
local characterTemplates = ServerStorage:WaitForChild("CharacterTemplates")

local civicFolder = Instance.new("Folder")
civicFolder.Name = "CivicMissions"
civicFolder.Parent = Workspace

local raidFolder = Instance.new("Folder")
raidFolder.Name = "MothershipActive"
raidFolder.Parent = Workspace

local function getSpawnGuardFn(): BindableFunction?
	return ServerStorage:FindFirstChild("SpawnSpaceshipGuard") :: BindableFunction?
end

--------------------------------------------------------------------------------
-- 1. Place Heroic 3D Responder NPCs (Firefighter Maya & Officer Chen)
--------------------------------------------------------------------------------

local MAYA_POS = Vector3.new(338, 1.05, 274)
local CHEN_POS = Vector3.new(371, 1.05, 274)

local function spawnResponderNpc(templateName: string, displayTitle: string, badgeColor: Color3, worldPos: Vector3, lookAtPos: Vector3)
	local template = characterTemplates:FindFirstChild(templateName)
	if not template or not template:IsA("Model") then
		return
	end
	local npc = template:Clone()
	npc.Name = templateName
	local hum = npc:FindFirstChildOfClass("Humanoid")
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or not root then
		npc:Destroy()
		return
	end

	for _, d in npc:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			CollectionService:AddTag(d, "RayExclude")
		end
	end
	root.Anchored = true
	local height = hum.HipHeight + root.Size.Y * 0.5
	npc:PivotTo(CFrame.lookAt(worldPos + Vector3.new(0, height, 0), Vector3.new(lookAtPos.X, worldPos.Y + height, lookAtPos.Z)))
	npc.Parent = civicFolder

	local animator = hum:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = hum
	local idleAnim = Instance.new("Animation")
	idleAnim.AnimationId = Config.Animations.HumanIdle
	pcall(function()
		local track = animator:LoadAnimation(idleAnim)
		track.Looped = true
		track:Play()
	end)

	local head = (npc:FindFirstChild("Head") or root) :: BasePart
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(150, 34)
	bb.StudsOffset = Vector3.new(0, 2.8, 0)
	bb.MaxDistance = 95
	bb.Adornee = head
	bb.Parent = npc

	local pill = Instance.new("Frame")
	pill.Size = UDim2.fromScale(1, 1)
	pill.BackgroundColor3 = Color3.fromRGB(16, 20, 28)
	pill.BackgroundTransparency = 0.18
	pill.Parent = bb
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = pill
	local st = Instance.new("UIStroke")
	st.Color = badgeColor
	st.Thickness = 1.5
	st.Parent = pill

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(1, 1)
	lbl.BackgroundTransparency = 1
	lbl.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
	lbl.TextSize = 13
	lbl.TextColor3 = Color3.fromRGB(244, 248, 255)
	lbl.Text = displayTitle
	lbl.Parent = pill
end

spawnResponderNpc("FirefighterMaya", "FIREFIGHTER MAYA", Color3.fromRGB(255, 136, 72), MAYA_POS, Vector3.new(352, 1, 290))
spawnResponderNpc("OfficerChen", "OFFICER CHEN", Color3.fromRGB(88, 184, 255), CHEN_POS, Vector3.new(352, 1, 290))

--------------------------------------------------------------------------------
-- 2. Connected Civic Rescue Side Missions (Zero Objective Mismatch!)
--------------------------------------------------------------------------------

local function isInsideSafeHouse(pos: Vector3): boolean
	local rel = safeBounds.CFrame:PointToObjectSpace(pos)
	local half = safeBounds.Size * 0.5 + Vector3.new(1.5, 2.0, 1.5)
	return math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z
end

local function setCivicObjective(title: string, targetPos: Vector3?)
	coreShared:SetAttribute("CivicTitle", title)
	if targetPos then
		coreShared:SetAttribute("CivicTargetPos", targetPos)
		coreShared:SetAttribute("CivicActive", true)
	else
		coreShared:SetAttribute("CivicActive", false)
	end
end

local function makeGroundRing(pos: Vector3, color: Color3, parent: Instance): BasePart
	local ring = Instance.new("Part")
	ring.Name = "MissionRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Material = Enum.Material.Neon
	ring.Color = color
	ring.Size = Vector3.new(0.2, 8.5, 8.5)
	ring.CFrame = CFrame.new(pos + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.Transparency = 0.28
	CollectionService:AddTag(ring, "RayExclude")
	ring.Parent = parent
	return ring
end

local function completeCivicMission(rewardCoins: number, rewardXp: number, banner: string)
	setCivicObjective("", nil)
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("Location") == "City" then
			local prof = PlayerProfile.get(p)
			if prof then
				prof.RescuesCompleted += 1
				PlayerProfile.markDirty(p)
			end
			PlayerProfile.awardRewards(p, rewardCoins, rewardXp, banner, nil)
		end
	end
end

local function runFireMission()
	local fireSpots = {
		Vector3.new(346, 1.05, 258),
		Vector3.new(358, 1.05, 238),
		Vector3.new(348, 1.05, 218),
	}
	local activeFires: { { Part: BasePart, Pos: Vector3 } } = {}
	local container = Instance.new("Folder")
	container.Name = "ActiveFireMission"
	container.Parent = civicFolder

	for i, pos in fireSpots do
		makeGroundRing(pos, Color3.fromRGB(255, 132, 56), container)
		local ember = Instance.new("Part")
		ember.Name = "StreetFire_" .. i
		ember.Size = Vector3.new(3.5, 1.2, 3.5)
		ember.Position = pos + Vector3.new(0, 0.6, 0)
		ember.Material = Enum.Material.Neon
		ember.Color = Color3.fromRGB(255, 110, 36)
		ember.Anchored = true
		ember.CanCollide = false
		ember.CanQuery = false
		CollectionService:AddTag(ember, "RayExclude")
		ember.Parent = container

		local fire = Instance.new("Fire")
		fire.Size = 9
		fire.Heat = 12
		fire.Parent = ember

		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Extinguish Fire"
		prompt.ObjectText = "Street Blaze"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 11
		prompt.RequiresLineOfSight = false
		prompt.Parent = ember

		local entry = { Part = ember, Pos = pos }
		table.insert(activeFires, entry)

		prompt.Triggered:Connect(function()
			local idx = table.find(activeFires, entry)
			if idx then
				table.remove(activeFires, idx)
				ember:Destroy()
			end
		end)
	end

	local total = #fireSpots
	while #activeFires > 0 and container.Parent do
		local nextFire = activeFires[1]
		local doneCount = total - #activeFires
		setCivicObjective(string.format("MAYA: PUT OUT FIRES (%d/%d)", doneCount, total), nextFire.Pos)

		-- Walk-up auto-foam extinguish so young tablet players don't get stuck hunting tiny buttons!
		for _, p in Players:GetPlayers() do
			if p:GetAttribute("Location") == "City" and p.Character then
				local root = p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if root then
					for idx = #activeFires, 1, -1 do
						local f = activeFires[idx]
						if (root.Position - f.Pos).Magnitude <= 6.2 then
							f.Part:Destroy()
							table.remove(activeFires, idx)
						end
					end
				end
			end
		end
		task.wait(0.2)
	end

	container:Destroy()
	completeCivicMission(165, 130, "FIRES EXTINGUISHED FOR MAYA!")
end

local function runEscortToSafeHouseMission(meshName: string, pickupLabel: string, carryLabel: string, doneLabel: string, spawnPos: Vector3, coins: number, xp: number)
	local template = generatedMeshes:FindFirstChild(meshName)
	if not template or not template:IsA("Model") then
		return
	end
	local container = Instance.new("Folder")
	container.Name = "ActiveEscort_" .. meshName
	container.Parent = civicFolder

	local ring = makeGroundRing(spawnPos, Color3.fromRGB(124, 242, 196), container)
	local prop = template:Clone()
	for _, d in prop:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			CollectionService:AddTag(d, "RayExclude")
		end
	end
	local _, bbox = prop:GetBoundingBox()
	prop:PivotTo(CFrame.new(spawnPos + Vector3.new(0, bbox.Y * 0.5, 0)))
	prop.Parent = container

	local carrier: Player? = nil
	setCivicObjective(pickupLabel, spawnPos)

	while container.Parent do
		if not carrier or not carrier.Parent or carrier:GetAttribute("Location") ~= "City" then
			carrier = nil
			setCivicObjective(pickupLabel, prop:GetPivot().Position)
			for _, p in Players:GetPlayers() do
				if p:GetAttribute("Location") == "City" and p.Character then
					local root = p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
					local hum = p.Character:FindFirstChildOfClass("Humanoid")
					if root and hum and hum.Health > 0 and (root.Position - prop:GetPivot().Position).Magnitude <= 6.8 then
						carrier = p
						ring.Transparency = 1
						Remotes.Toast:FireClient(p, carryLabel, "Mint")
						break
					end
				end
			end
		else
			local root = carrier.Character and carrier.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local hum = carrier.Character and carrier.Character:FindFirstChildOfClass("Humanoid")
			if not root or not hum or hum.Health <= 0 then
				carrier = nil
			else
				-- Follow smoothly beside/ahead of the rescuer while pointing straight into the Safe House!
				local offset = if meshName == "BabyStroller" then root.CFrame.LookVector * 3.4 else (root.CFrame.RightVector * 2.4 + Vector3.new(0, 1.2, 0))
				prop:PivotTo(CFrame.lookAt(root.Position + offset, root.Position + offset + root.CFrame.LookVector))
				setCivicObjective(carryLabel, Vector3.new(323, 2.5, 292))

				if isInsideSafeHouse(root.Position) then
					break
				end
			end
		end
		task.wait(0.08)
	end

	container:Destroy()
	completeCivicMission(coins, xp, doneLabel)
end

local function runOfficerChenPowerCellsMission()
	local cellTemplate = generatedMeshes:FindFirstChild("PowerCell")
	if not cellTemplate or not cellTemplate:IsA("Model") then
		return
	end
	local spots = {
		Vector3.new(358, 1.4, 254),
		Vector3.new(345, 1.4, 232),
		Vector3.new(356, 1.4, 210),
	}
	local container = Instance.new("Folder")
	container.Name = "ActivePowerCellMission"
	container.Parent = civicFolder

	local cells: { { Model: Model, Pos: Vector3 } } = {}
	for _, pos in spots do
		makeGroundRing(Vector3.new(pos.X, 1.05, pos.Z), Color3.fromRGB(88, 196, 255), container)
		local cell = cellTemplate:Clone()
		for _, d in cell:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
				d.CanCollide = false
				d.CanQuery = false
				CollectionService:AddTag(d, "RayExclude")
			end
		end
		cell:PivotTo(CFrame.new(pos))
		cell.Parent = container
		table.insert(cells, { Model = cell, Pos = pos })
	end

	local total = #spots
	while #cells > 0 and container.Parent do
		local collected = total - #cells
		setCivicObjective(string.format("CHEN: COLLECT POWER CELLS (%d/%d)", collected, total), cells[1].Pos)
		for _, c in cells do
			c.Model:PivotTo(c.Model:GetPivot() * CFrame.Angles(0, math.rad(8), 0))
		end
		for _, p in Players:GetPlayers() do
			if p:GetAttribute("Location") == "City" and p.Character then
				local root = p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if root then
					for idx = #cells, 1, -1 do
						if (root.Position - cells[idx].Pos).Magnitude <= 7.0 then
							cells[idx].Model:Destroy()
							table.remove(cells, idx)
						end
					end
				end
			end
		end
		task.wait(0.12)
	end

	-- Deliver collected cells back to Officer Chen!
	setCivicObjective("DELIVER POWER CELLS TO OFFICER CHEN", CHEN_POS)
	local delivered = false
	while not delivered and container.Parent do
		for _, p in Players:GetPlayers() do
			if p:GetAttribute("Location") == "City" and p.Character then
				local root = p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if root and (root.Position - CHEN_POS).Magnitude <= 8.5 then
					delivered = true
					break
				end
			end
		end
		task.wait(0.15)
	end

	container:Destroy()
	completeCivicMission(185, 145, "STREET SHIELD POWERED WITH OFFICER CHEN!")
end

-- Cycle Civic Rescue Missions after Wave 1 begins/clears so Wave 1 onboarding stays completely focused
task.spawn(function()
	setCivicObjective("", nil)
	while (tonumber(coreShared:GetAttribute("Wave")) or 0) < 2 and not (
		tonumber(coreShared:GetAttribute("Wave")) == 1 and coreShared:GetAttribute("Phase") == "Intermission"
	) do
		task.wait(1)
	end
	task.wait(2)

	local index = 1
	while true do
		-- Wait until at least one player is in Leo's City
		local hasCity = false
		for _, p in Players:GetPlayers() do
			if p:GetAttribute("Location") == "City" and p:GetAttribute("PlayingIntro") ~= true then
				hasCity = true
				break
			end
		end
		if not hasCity then
			setCivicObjective("", nil)
			task.wait(1)
			continue
		end

		if index == 1 then
			runFireMission()
		elseif index == 2 then
			runEscortToSafeHouseMission(
				"RescueCat",
				"RESCUE LOST CAT ON GRAND AVE",
				"CARRY CAT INTO SAFE HOUSE",
				"LOST CAT SAFE IN SHELTER!",
				Vector3.new(354, 1.05, 240),
				165,
				135
			)
		elseif index == 3 then
			runEscortToSafeHouseMission(
				"BabyStroller",
				"RESCUE BABY STROLLER ON AVENUE",
				"ESCORT BABY STROLLER INTO SAFE HOUSE",
				"BABY STROLLER RESCUED TO SAFE HOUSE!",
				Vector3.new(348, 1.05, 224),
				195,
				160
			)
		else
			runOfficerChenPowerCellsMission()
		end

		index = (index % 4) + 1
		task.wait(10)
	end
end)

--------------------------------------------------------------------------------
-- 3. Patrolling 3D AlienUFO Tractor Beam & 3-Chamber 3D Mothership Escape Raid
--------------------------------------------------------------------------------

local ufoTemplate = generatedMeshes:WaitForChild("AlienUFO") :: Model
local reactorCoreTemplate = generatedMeshes:WaitForChild("ReactorCore") :: Model

local patrolUfo = ufoTemplate:Clone()
patrolUfo.Name = "PatrolAlienUFO"
for _, d in patrolUfo:GetDescendants() do
	if d:IsA("BasePart") then
		d.Anchored = true
		d.CanCollide = false
		d.CanQuery = false
		CollectionService:AddTag(d, "RayExclude")
	end
end
patrolUfo:PivotTo(CFrame.new(352, 56, 228))
patrolUfo.Parent = Workspace

local tractorBeam = Instance.new("Part")
tractorBeam.Name = "UFOTractorBeam"
tractorBeam.Shape = Enum.PartType.Cylinder
tractorBeam.Material = Enum.Material.Neon
tractorBeam.Color = Color3.fromRGB(72, 238, 255)
tractorBeam.Transparency = 0.62
tractorBeam.Size = Vector3.new(54, 15.5, 15.5)
tractorBeam.Anchored = true
tractorBeam.CanCollide = false
tractorBeam.CanQuery = false
tractorBeam.CanTouch = false
CollectionService:AddTag(tractorBeam, "RayExclude")
tractorBeam.Parent = Workspace

local beamRing = makeGroundRing(Vector3.new(352, 1.05, 228), Color3.fromRGB(72, 238, 255), Workspace)
beamRing.Size = Vector3.new(0.22, 16, 16)

-- Shootable 3D ReactorCore builder (100% compatible with FPS System castRays + validateTag!)
local function spawnShootableReactorCore(markerName: string, labelText: string, maxHp: number): (Model, Humanoid)
	local marker = markers:WaitForChild(markerName) :: BasePart
	local coreModel = Instance.new("Model")
	coreModel.Name = "Mothership_" .. markerName

	local meshClone = reactorCoreTemplate:Clone()
	local meshPart = meshClone:FindFirstChildWhichIsA("BasePart", true)
	local coreHeight = 10.0

	local rootHitbox = Instance.new("Part")
	rootHitbox.Name = "HumanoidRootPart"
	rootHitbox.Size = Vector3.new(4.8, coreHeight, 4.8)
	rootHitbox.CFrame = CFrame.new(marker.Position + Vector3.new(0, coreHeight * 0.5, 0))
	rootHitbox.Transparency = 1
	rootHitbox.Anchored = true
	rootHitbox.CanCollide = true
	rootHitbox.CanQuery = true
	rootHitbox.CollisionGroup = "Aliens"
	rootHitbox.Parent = coreModel

	if meshPart then
		meshPart.Name = "CoreShell"
		meshPart.CFrame = rootHitbox.CFrame
		meshPart.Anchored = true
		meshPart.CanCollide = true
		meshPart.CanQuery = true
		meshPart.CollisionGroup = "Aliens"
		meshPart.Parent = coreModel
	end
	meshClone:Destroy()

	local glowCore = Instance.new("Part")
	glowCore.Name = "EnergyHeart"
	glowCore.Shape = Enum.PartType.Ball
	glowCore.Material = Enum.Material.Neon
	glowCore.Color = Color3.fromRGB(78, 240, 255)
	glowCore.Size = Vector3.new(3.2, 3.2, 3.2)
	glowCore.CFrame = rootHitbox.CFrame
	glowCore.Anchored = true
	glowCore.CanCollide = false
	glowCore.CanQuery = true
	glowCore.CollisionGroup = "Aliens"
	glowCore.Parent = coreModel

	local humanoid = Instance.new("Humanoid")
	humanoid.MaxHealth = maxHp
	humanoid.Health = maxHp
	humanoid.BreakJointsOnDeath = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.Parent = coreModel

	coreModel.PrimaryPart = rootHitbox
	CollectionService:AddTag(coreModel, "Target")
	CollectionService:AddTag(coreModel, "NonStatic")
	coreModel.Parent = raidFolder

	-- Crisp 3D Health Bar + Hit Flash
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(132, 32)
	bb.StudsOffset = Vector3.new(0, 6.2, 0)
	bb.MaxDistance = 140
	bb.AlwaysOnTop = true
	bb.Adornee = rootHitbox
	bb.Parent = coreModel

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Size = UDim2.fromScale(1, 0.5)
	titleLbl.BackgroundTransparency = 1
	titleLbl.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
	titleLbl.TextSize = 13
	titleLbl.TextColor3 = Color3.fromRGB(130, 245, 255)
	titleLbl.Text = labelText
	titleLbl.Parent = bb

	local barBg = Instance.new("Frame")
	barBg.Size = UDim2.fromScale(1, 0.36)
	barBg.Position = UDim2.fromScale(0, 0.56)
	barBg.BackgroundColor3 = Color3.fromRGB(16, 22, 32)
	barBg.Parent = bb
	local c1 = Instance.new("UICorner")
	c1.CornerRadius = UDim.new(1, 0)
	c1.Parent = barBg

	local barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(1, 1)
	barFill.BackgroundColor3 = Color3.fromRGB(78, 240, 255)
	barFill.Parent = barBg
	local c2 = Instance.new("UICorner")
	c2.CornerRadius = UDim.new(1, 0)
	c2.Parent = barFill

	local flash = Instance.new("Highlight")
	flash.FillColor = Color3.new(1, 1, 1)
	flash.FillTransparency = 0.35
	flash.OutlineTransparency = 1
	flash.Enabled = false
	flash.Parent = coreModel

	local prevHp = maxHp
	humanoid.HealthChanged:Connect(function(hp: number)
		barFill.Size = UDim2.fromScale(math.clamp(hp / maxHp, 0, 1), 1)
		if hp < prevHp and hp > 0 then
			flash.Enabled = true
			task.delay(0.07, function()
				if flash.Parent then
					flash.Enabled = false
				end
			end)
		end
		prevHp = hp
	end)

	humanoid.Died:Connect(function()
		CollectionService:RemoveTag(coreModel, "Target")
		bb:Destroy()
		local burst = Instance.new("Part")
		burst.Shape = Enum.PartType.Ball
		burst.Material = Enum.Material.Neon
		burst.Color = Color3.fromRGB(88, 245, 255)
		burst.Size = Vector3.new(2, 2, 2)
		burst.Position = rootHitbox.Position
		burst.Anchored = true
		burst.CanCollide = false
		burst.CanQuery = false
		CollectionService:AddTag(burst, "RayExclude")
		burst.Parent = Workspace
		TweenService:Create(burst, TweenInfo.new(0.42, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(13, 13, 13),
			Transparency = 1,
		}):Play()
		task.delay(0.5, function()
			burst:Destroy()
		end)
		coreModel:Destroy()
	end)

	return coreModel, humanoid
end

local raidRunning = false
local escapeReady = false

local function setGateClosed(gate: BasePart, closed: boolean)
	gate.CanCollide = closed
	gate.CanQuery = false
	CollectionService:AddTag(gate, "RayExclude")
	gate.Transparency = if closed then 0.38 else 1.0
end

setGateClosed(gate1Field, true)
setGateClosed(gate2Field, true)

local function anyRaiderInside(): boolean
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("Location") == "Spaceship" then
			return true
		end
	end
	return false
end

local function setRaidHud(stageText: string, targetPos: Vector3)
	coreShared:SetAttribute("SpaceshipStageText", stageText)
	coreShared:SetAttribute("SpaceshipTargetPos", targetPos)
end

local function startMothershipRaidIfNeeded(triggerPlayer: Player)
	if raidRunning then
		return
	end
	raidRunning = true
	escapeReady = false

	task.spawn(function()
		raidFolder:ClearAllChildren()
		setGateClosed(gate1Field, true)
		setGateClosed(gate2Field, true)

		local prof = PlayerProfile.get(triggerPlayer)
		local tier = math.clamp((if prof then prof.SpaceshipsCleared else 0) + 1, 1, 3)
		local hpMult = 1 + (tier - 1) * 0.45
		local spawnGuard = getSpawnGuardFn()

		-- CHAMBER 1: Holding Bay Core + Guard
		local _, core1Hum = spawnShootableReactorCore("Core1", string.format("TIER %d SHIELD CORE", tier), math.floor(130 * hpMult))
		local guard1Pos = (markers:WaitForChild("Guard1") :: BasePart).Position
		local guard1 = if spawnGuard then spawnGuard:Invoke(if tier >= 2 then "AlienStalker" else "AlienScout", guard1Pos, raidFolder, hpMult) else nil

		while anyRaiderInside() do
			local coreAlive = core1Hum.Parent ~= nil and core1Hum.Health > 0
			local g1Hum = guard1 and guard1:FindFirstChildOfClass("Humanoid")
			local guardAlive = g1Hum ~= nil and g1Hum.Health > 0
			if not coreAlive and not guardAlive then
				break
			end
			local targetPos = if coreAlive then (markers:WaitForChild("Core1") :: BasePart).Position + Vector3.new(0, 3, 0) else guard1:GetPivot().Position
			setRaidHud(string.format("CHAMBER 1/3 (TIER %d): DESTROY SHIELD CORE", tier), targetPos)
			task.wait(0.15)
		end

		if not anyRaiderInside() then
			raidFolder:ClearAllChildren()
			raidRunning = false
			return
		end

		setGateClosed(gate1Field, false)
		for _, p in Players:GetPlayers() do
			if p:GetAttribute("Location") == "Spaceship" then
				Remotes.Toast:FireClient(p, "Gate 1 Unlocked! Advance to Dual Reactor Hall!", "Mint")
			end
		end

		-- CHAMBER 2: Dual Reactor Cores + 2 Guards
		local _, core2aHum = spawnShootableReactorCore("Core2A", "WEST REACTOR CORE", math.floor(145 * hpMult))
		local _, core2bHum = spawnShootableReactorCore("Core2B", "EAST REACTOR CORE", math.floor(145 * hpMult))
		local g2Pos = (markers:WaitForChild("Guard2") :: BasePart).Position
		local g3Pos = (markers:WaitForChild("Guard3") :: BasePart).Position
		local guard2 = if spawnGuard then spawnGuard:Invoke("AlienStalker", g2Pos, raidFolder, hpMult) else nil
		local guard3 = if spawnGuard then spawnGuard:Invoke(if tier >= 2 then "AlienBrute" else "AlienScout", g3Pos, raidFolder, hpMult) else nil

		while anyRaiderInside() do
			local c2a = core2aHum.Parent ~= nil and core2aHum.Health > 0
			local c2b = core2bHum.Parent ~= nil and core2bHum.Health > 0
			local h2 = guard2 and guard2:FindFirstChildOfClass("Humanoid")
			local h3 = guard3 and guard3:FindFirstChildOfClass("Humanoid")
			local gAlive = (h2 ~= nil and h2.Health > 0) or (h3 ~= nil and h3.Health > 0)
			if not c2a and not c2b and not gAlive then
				break
			end
			local leftCores = (if c2a then 1 else 0) + (if c2b then 1 else 0)
			local tPos: Vector3
			if c2a then
				tPos = (markers:WaitForChild("Core2A") :: BasePart).Position + Vector3.new(0, 3, 0)
			elseif c2b then
				tPos = (markers:WaitForChild("Core2B") :: BasePart).Position + Vector3.new(0, 3, 0)
			elseif h2 and h2.Health > 0 then
				tPos = guard2:GetPivot().Position
			else
				tPos = guard3:GetPivot().Position
			end
			setRaidHud(string.format("CHAMBER 2/3: DESTROY REACTOR CORES (%d LEFT)", leftCores), tPos)
			task.wait(0.15)
		end

		if not anyRaiderInside() then
			raidFolder:ClearAllChildren()
			raidRunning = false
			return
		end

		setGateClosed(gate2Field, false)
		for _, p in Players:GetPlayers() do
			if p:GetAttribute("Location") == "Spaceship" then
				Remotes.Toast:FireClient(p, "Bridge Open! Defeat the Mothership Warden to Escape!", "Gold")
			end
		end

		-- CHAMBER 3: Bridge Warden + Escape Teleporter
		local wardenPos = (markers:WaitForChild("Warden") :: BasePart).Position
		local wardenType = if tier >= 3 then "AlienOverlord" else "AlienBrute"
		local wardenScale = if tier >= 3 then 0.65 else (1.15 * hpMult)
		local warden = if spawnGuard then spawnGuard:Invoke(wardenType, wardenPos, raidFolder, wardenScale) else nil

		while anyRaiderInside() do
			local wHum = warden and warden:FindFirstChildOfClass("Humanoid")
			if not wHum or wHum.Health <= 0 then
				break
			end
			setRaidHud("CHAMBER 3/3: DEFEAT MOTHERSHIP WARDEN", warden:GetPivot().Position)
			task.wait(0.15)
		end

		escapeReady = true
		setRaidHud("STEP ON TELEPORTER PAD TO ESCAPE!", escapePadZone.Position)

		-- Wait until all raiders step onto EscapePadZone (or leave)
		while anyRaiderInside() do
			for _, p in Players:GetPlayers() do
				if p:GetAttribute("Location") == "Spaceship" and p.Character then
					local root = p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
					local hum = p.Character:FindFirstChildOfClass("Humanoid")
					if root and hum and hum.Health > 0 then
						local d = root.Position - escapePadZone.Position
						if Vector3.new(d.X, 0, d.Z).Magnitude <= 6.2 and math.abs(d.Y) <= 7.0 then
							p:SetAttribute("Location", "City")
							local pData = PlayerProfile.get(p)
							if pData then
								pData.SpaceshipsCleared += 1
								PlayerProfile.markDirty(p)
							end
							local jackpotCoins = 320 + (tier - 1) * 200
							local jackpotXp = 240 + (tier - 1) * 140
							root.AssemblyLinearVelocity = Vector3.zero
							local returnCf = CFrame.lookAt(Vector3.new(344, 4.2, 292), Vector3.new(352, 4.2, 270))
							root.CFrame = returnCf
							p.Character:PivotTo(returnCf)
							PlayerProfile.applyCharacterLoadout(p)
							PlayerProfile.awardRewards(p, jackpotCoins, jackpotXp, string.format("MOTHERSHIP TIER %d ESCAPED!", tier), nil)
						end
					end
				end
			end
			task.wait(0.1)
		end

		raidFolder:ClearAllChildren()
		setGateClosed(gate1Field, true)
		setGateClosed(gate2Field, true)
		escapeReady = false
		raidRunning = false
	end)
end

-- UFO Patrol + Smooth Full-Height Abduction Loop
local abductingPlayers: { [Player]: boolean } = {}
local beamDwellTime: { [Player]: number } = {}
local lastRaidReturn: { [Player]: number } = {}

local function abductPlayerIntoMothership(player: Player, ufoPos: Vector3)
	if abductingPlayers[player] then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not humanoid or not root or humanoid.Health <= 0 or humanoid.Sit then
		return
	end

	abductingPlayers[player] = true
	beamDwellTime[player] = 0
	Remotes.Toast:FireClient(player, "UFO TRACTOR BEAM! Pulling into Alien Mothership...", "Gold")

	humanoid:UnequipTools()
	humanoid.PlatformStand = true
	root.Anchored = true

	-- Smoothly levitate ALL THE WAY UP from the street right into the UFO's underside hatch!
	local startPos = root.Position
	local hatchPos = Vector3.new(ufoPos.X, ufoPos.Y - 4.5, ufoPos.Z)
	local liftDuration = 1.85
	local t0 = os.clock()
	while os.clock() - t0 < liftDuration do
		if not character.Parent or humanoid.Health <= 0 then
			abductingPlayers[player] = nil
			return
		end
		local alpha = math.clamp((os.clock() - t0) / liftDuration, 0, 1)
		local smooth = alpha * alpha * (3 - 2 * alpha)
		local curUfo = patrolUfo:GetPivot().Position
		local targetTop = Vector3.new(curUfo.X, curUfo.Y - 4.5, curUfo.Z)
		local pos = startPos:Lerp(targetTop, smooth)
		root.CFrame = CFrame.new(pos) * CFrame.Angles(0, alpha * math.pi * 1.5, 0)
		RunService.Heartbeat:Wait()
	end
	local _ = hatchPos

	-- Warp inside Mothership Chamber 1 ArrivalPad!
	root.Anchored = false
	humanoid.PlatformStand = false
	root.AssemblyLinearVelocity = Vector3.zero
	player:SetAttribute("Location", "Spaceship")
	player:SetAttribute("InSafeHouse", false)

	local landPos = arrivalPad.Position + Vector3.new(0, 3.4, 0)
	local landCf = CFrame.lookAt(landPos, landPos + Vector3.new(0, 0, -1))
	root.CFrame = landCf
	character:PivotTo(landCf)
	PlayerProfile.applyCharacterLoadout(player)
	humanoid.Health = humanoid.MaxHealth
	startMothershipRaidIfNeeded(player)

	task.delay(2.0, function()
		lastRaidReturn[player] = os.clock()
		abductingPlayers[player] = nil
	end)
end

local ufoClock = 0
RunService.Heartbeat:Connect(function(dt: number)
	ufoClock += dt
	-- Smooth figure-8 patrol down Grand Avenue (Z = 196..256, safely north of deploy & Safe House)
	local ufoX = 352 + math.sin(ufoClock * 0.45) * 6.5
	local ufoZ = 226 + math.cos(ufoClock * 0.28) * 28.0
	local ufoY = 56 + math.sin(ufoClock * 1.3) * 1.2
	local ufoPos = Vector3.new(ufoX, ufoY, ufoZ)

	patrolUfo:PivotTo(CFrame.new(ufoPos) * CFrame.Angles(0, ufoClock * 0.6, 0))
	tractorBeam.CFrame = CFrame.new(ufoX, ufoY * 0.5, ufoZ) * CFrame.Angles(0, 0, math.rad(90))
	beamRing.CFrame = CFrame.new(ufoX, 1.18, ufoZ) * CFrame.Angles(0, 0, math.rad(90))

	-- Check on-foot players walking beneath the glowing cyan tractor beam
	for _, player in Players:GetPlayers() do
		if abductingPlayers[player] then
			continue
		end
		if player:GetAttribute("Location") ~= "City" or player:GetAttribute("PlayingIntro") == true or player:GetAttribute("InSafeHouse") == true then
			beamDwellTime[player] = 0
			continue
		end
		if os.clock() - (lastRaidReturn[player] or 0) < 6.0 then
			continue
		end
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		-- Only abduct players walking ON FOOT (not driving a vehicle!)
		if character and humanoid and root and humanoid.Health > 0 and not humanoid.Sit then
			local flatDist = Vector2.new(root.Position.X - ufoX, root.Position.Z - ufoZ).Magnitude
			if flatDist <= 8.2 and root.Position.Y < 25 then
				local dwell = (beamDwellTime[player] or 0) + dt
				beamDwellTime[player] = dwell
				if dwell >= 0.55 then
					task.spawn(abductPlayerIntoMothership, player, ufoPos)
				end
			else
				beamDwellTime[player] = math.max(0, (beamDwellTime[player] or 0) - dt * 2)
			end
		else
			beamDwellTime[player] = 0
		end
	end
end)

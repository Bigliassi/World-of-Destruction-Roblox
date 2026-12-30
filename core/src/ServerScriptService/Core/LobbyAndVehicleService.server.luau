--!strict
-- Manages Hangar <-> City deployment, smooth controllable vehicle summoning/exiting on Grand Avenue,
-- and 15 Hz non-snag front-bumper velocity ramming against aliens.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Core.Config)
local Remotes = require(ReplicatedStorage.Core.Remotes)
local PlayerProfile = require(script.Parent.PlayerProfile)

local coreWorld = Workspace:WaitForChild("Core")
local hangarStage = coreWorld:WaitForChild("HangarStage")
local hangarSpawn = hangarStage:WaitForChild("HangarSpawn") :: BasePart
local cityDeploySpawn = coreWorld:WaitForChild("CityDeploySpawn") :: BasePart
local vehicleTemplates = ServerStorage:WaitForChild("VehicleTemplates")

local vehiclesFolder = Workspace:FindFirstChild("PlayerVehicles") :: Folder?
if not vehiclesFolder then
	local f = Instance.new("Folder")
	f.Name = "PlayerVehicles"
	f.Parent = Workspace
	vehiclesFolder = f
end

local activeVehicles: { [Player]: Model } = {}
local ramCooldowns: { [Model]: number } = {}
local deployCooldown: { [Player]: number } = {}

local function destroyPlayerVehicle(player: Player)
	local existing = activeVehicles[player]
	activeVehicles[player] = nil
	player:SetAttribute("DrivingVehicle", false)
	if existing and existing.Parent then
		existing:Destroy()
	end
end

local function sendToHangar(player: Player)
	destroyPlayerVehicle(player)
	player:SetAttribute("Location", "Hangar")
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if character and humanoid and humanoid.Health > 0 then
		humanoid.Sit = false
		character:PivotTo(hangarSpawn.CFrame + Vector3.new(0, 3.2, 0))
	end
	PlayerProfile.applyCharacterLoadout(player)
end

local function deployToCity(player: Player, advanceNextStage: boolean)
	local now = os.clock()
	if deployCooldown[player] and now - deployCooldown[player] < 0.35 then
		return
	end
	deployCooldown[player] = now

	local data = PlayerProfile.get(player)
	if data then
		if advanceNextStage and data.HighestStage >= data.CurrentStage then
			data.CurrentStage += 1
		end
		if data.TutorialStep < 1 then
			data.TutorialStep = 1
		end
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
	end

	destroyPlayerVehicle(player)
	player:SetAttribute("Location", "City")

	pcall(function()
		player:RequestStreamAroundAsync(cityDeploySpawn.Position, 3)
	end)

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if character and humanoid and humanoid.Health > 0 then
		humanoid.Sit = false
		humanoid.Health = humanoid.MaxHealth
		local idx = (player.UserId % 4) - 1.5
		character:PivotTo(cityDeploySpawn.CFrame * CFrame.new(idx * 3.5, 0.5, 0))
	end
	PlayerProfile.applyCharacterLoadout(player)
end

local function togglePlayerVehicle(player: Player)
	if (player:GetAttribute("Location") or "Hangar") ~= "City" then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not humanoid or not root or humanoid.Health <= 0 then
		return
	end

	-- If currently seated, exit smoothly back to on-foot blaster combat!
	if humanoid.SeatPart ~= nil then
		destroyPlayerVehicle(player)
		humanoid.Sit = false
		task.defer(function()
			PlayerProfile.applyCharacterLoadout(player)
		end)
		return
	end

	destroyPlayerVehicle(player)

	local data = PlayerProfile.get(player)
	local vehicleId = if data then data.EquippedVehicle else "CivicSedan"
	local template = vehicleTemplates:FindFirstChild(vehicleId) or vehicleTemplates:FindFirstChild("CivicSedan")
	if not template then
		return
	end

	-- Unequip blaster before seating so arm welds don't fight the steering wheel
	humanoid:UnequipTools()

	local car = template:Clone()
	car.Name = player.Name .. "_" .. vehicleId
	car.ModelStreamingMode = Enum.ModelStreamingMode.Atomic

	-- Assign Vehicles collision group (collides with road/buildings, never snags on Defenders or Aliens!)
	for _, d in car:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = "Vehicles"
		end
	end

	-- Spawn aligned cleanly down Grand Avenue lane near player
	local laneX = math.clamp(root.Position.X, 341, 363)
	local laneZ = math.clamp(root.Position.Z - 4, 90, 326)
	local lookDir = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if lookDir.Magnitude < 0.1 then
		lookDir = Vector3.new(0, 0, -1)
	else
		lookDir = lookDir.Unit
	end
	local spawnPos = Vector3.new(laneX, 3.8, laneZ)
	car:PivotTo(CFrame.lookAt(spawnPos, spawnPos + lookDir))
	car.Parent = vehiclesFolder
	activeVehicles[player] = car
	player:SetAttribute("DrivingVehicle", true)

	local seat = car:FindFirstChildWhichIsA("VehicleSeat", true)
	if seat then
		task.delay(0.08, function()
			if seat.Parent and humanoid.Parent and humanoid.Health > 0 then
				seat:Sit(humanoid)
			end
		end)
		seat:GetPropertyChangedSignal("Occupant"):Connect(function()
			if seat.Occupant == nil and activeVehicles[player] == car then
				player:SetAttribute("DrivingVehicle", false)
				task.defer(function()
					PlayerProfile.applyCharacterLoadout(player)
				end)
			end
		end)
	end
end

Remotes.StageAction.OnServerEvent:Connect(function(player: Player, action: any, stageArg: any)
	if action == "Deploy" then
		if type(stageArg) == "number" then
			local data = PlayerProfile.get(player)
			if data then
				local maxAllowed = math.max(1, data.HighestStage + 1)
				data.CurrentStage = math.clamp(math.floor(stageArg), 1, maxAllowed)
				PlayerProfile.markDirty(player)
				PlayerProfile.syncAttributesAndClient(player)
			end
		end
		deployToCity(player, false)
	elseif action == "NextStage" then
		deployToCity(player, true)
	elseif action == "ReturnHangar" then
		sendToHangar(player)
	end
end)

Remotes.VehicleAction.OnServerEvent:Connect(function(player: Player, action: any)
	if action == "ToggleVehicle" then
		togglePlayerVehicle(player)
	end
end)

-- Respawn handling: if defeated during a City Stage, show Defeated result & return smoothly to Hangar!
local function hookPlayer(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 5) :: Humanoid?
		if not humanoid then
			return
		end
		task.defer(function()
			if (player:GetAttribute("Location") or "Hangar") == "Hangar" then
				character:PivotTo(hangarSpawn.CFrame + Vector3.new(0, 3.2, 0))
			else
				character:PivotTo(cityDeploySpawn.CFrame + Vector3.new(0, 0.8, 0))
			end
		end)
		humanoid.Died:Connect(function()
			if (player:GetAttribute("Location") or "Hangar") == "City" then
				destroyPlayerVehicle(player)
				player:SetAttribute("Location", "Hangar")
				Remotes.StageResult:FireClient(player, {
					Victory = false,
					Stage = player:GetAttribute("CurrentStage") or 1,
					BonusCash = 0,
					BonusXP = 0,
				})
			end
		end)
	end)
end

Players.PlayerAdded:Connect(hookPlayer)
for _, p in Players:GetPlayers() do
	hookPlayer(p)
end
Players.PlayerRemoving:Connect(destroyPlayerVehicle)

-- 15 Hz zero-snag front-bumper ramming sweep
local lastSweep = 0
RunService.Heartbeat:Connect(function()
	local now = os.clock()
	if now - lastSweep < 0.066 then
		return
	end
	lastSweep = now

	local aliensFolder = Workspace:FindFirstChild("Aliens")
	if not aliensFolder then
		return
	end

	for player, car in activeVehicles do
		if not car.Parent then
			continue
		end
		local seat = car:FindFirstChildWhichIsA("VehicleSeat", true)
		if not seat or not seat.Occupant then
			continue
		end
		local vel = seat.AssemblyLinearVelocity
		local speed = Vector3.new(vel.X, 0, vel.Z).Magnitude

		-- Keep aliens outside the car body perimeter even when parked, and ram them when moving!
		for _, alien in aliensFolder:GetChildren() do
			if not alien:IsA("Model") then
				continue
			end
			local aHum = alien:FindFirstChildOfClass("Humanoid")
			local aRoot = alien:FindFirstChild("HumanoidRootPart") :: BasePart?
			if not aHum or not aRoot or aHum.Health <= 0 then
				continue
			end
			local delta = Vector3.new(aRoot.Position.X - seat.Position.X, 0, aRoot.Position.Z - seat.Position.Z)
			local flatDist = delta.Magnitude
			if flatDist < 8.4 then
				local pushDir = if flatDist > 0.05 then delta.Unit else seat.CFrame.LookVector
				aRoot.CFrame = aRoot.CFrame + pushDir * (8.5 - flatDist)
			end
		end

		if speed < 8 then
			continue
		end

		local data = PlayerProfile.get(player)
		local vDef = Config.getVehicle(if data then data.EquippedVehicle else "CivicSedan")
		local baseRam = if vDef then vDef.RamDamage else 65
		local engineLv = if data then (data.Upgrades.TurboEngine or 0) else 0
		local damage = math.floor(baseRam * (1 + engineLv * 0.25) * math.clamp(speed / 22, 0.7, 1.5))

		local bumperCenter = seat.Position + seat.CFrame.LookVector * 7.2
		for _, alien in aliensFolder:GetChildren() do
			if not alien:IsA("Model") then
				continue
			end
			local lastHit = ramCooldowns[alien] or 0
			if now - lastHit < 0.5 then
				continue
			end
			local aHum = alien:FindFirstChildOfClass("Humanoid")
			local aRoot = alien:FindFirstChild("HumanoidRootPart") :: BasePart?
			if aHum and aRoot and aHum.Health > 0 then
				if (aRoot.Position - bumperCenter).Magnitude <= 8.8 then
					ramCooldowns[alien] = now
					alien:SetAttribute("LastDamagerUserId", player.UserId)
					aHum:TakeDamage(damage)
				end
			end
		end
	end
end)

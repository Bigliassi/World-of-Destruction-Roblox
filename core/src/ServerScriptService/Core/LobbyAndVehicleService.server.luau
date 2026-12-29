--!strict
-- Manages:
--   1. Lobby 4-Player Squad Deployment Pods (instant <0.1s 10 Hz spatial detection, 1P-4P selector, 5s countdown, Deploy Now)
--   2. First-deployment 3D Family Intro trigger + Replay Story + Return to Lobby
--   3. Safe House sanctuary detection (+22 HP/s regen + Safe House respawn when defeated in City or Spaceship)
--   4. Official-physics 3D Vehicle summoning + smooth zero-shake 15 Hz front-bumper alien ramming
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Core.Config)
local Remotes = require(ReplicatedStorage.Core.Remotes)
local PlayerProfile = require(script.Parent.PlayerProfile)

local coreWorld = Workspace:WaitForChild("Core")
local lobbyModel = coreWorld:WaitForChild("Lobby")
local lobbySpawn = lobbyModel:WaitForChild("LobbySpawn") :: SpawnLocation
local squadPodsFolder = lobbyModel:WaitForChild("SquadPods")
local cityDeploySpawn = coreWorld:WaitForChild("CityDeploySpawn") :: BasePart
local safeHouse = coreWorld:WaitForChild("SafeHouse")
local safeBounds = safeHouse:WaitForChild("SafeZoneBounds") :: BasePart
local safeRespawnPad = safeHouse:WaitForChild("SafeRespawnPad") :: BasePart
local vehicleSummonPad = safeHouse:WaitForChild("VehicleSummonPad") :: BasePart

local vehicleTemplates = ServerStorage:WaitForChild("VehicleTemplates")

local vehiclesFolder = Workspace:FindFirstChild("PlayerVehicles") :: Folder?
if not vehiclesFolder then
	local f = Instance.new("Folder")
	f.Name = "PlayerVehicles"
	f.Parent = Workspace
	vehiclesFolder = f
end

--------------------------------------------------------------------------------
-- Active Vehicles & Smooth Bumper Ramming
--------------------------------------------------------------------------------

local activeVehicles: { [Player]: Model } = {}
local lastSummonTime: { [Player]: number } = {}
local lastExitTime: { [Player]: number } = {}
local alienRamCooldowns: { [Model]: number } = {}

local function destroyPlayerVehicle(player: Player)
	local existing = activeVehicles[player]
	activeVehicles[player] = nil
	if existing and existing.Parent then
		existing:Destroy()
	end
end

local function spawnVehicleForPlayer(player: Player, autoSeat: boolean)
	local now = os.clock()
	if now - (lastSummonTime[player] or 0) < 1.2 then
		return
	end
	lastSummonTime[player] = now

	if player:GetAttribute("Location") ~= "City" or player:GetAttribute("PlayingIntro") == true then
		return
	end

	local data = PlayerProfile.get(player)
	local vehicleId = if data then data.EquippedVehicle else "CivicSedan"
	local template = vehicleTemplates:FindFirstChild(vehicleId) or vehicleTemplates:FindFirstChild("CivicSedan")
	if not template or not template:IsA("Model") then
		return
	end

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Sit then
		humanoid.Sit = false
		task.wait(0.08)
	end

	destroyPlayerVehicle(player)

	local car = template:Clone()
	car.Name = player.Name .. "_" .. vehicleId
	car:SetAttribute("OwnerUserId", player.UserId)
	car:SetAttribute("VehicleId", vehicleId)
	for _, part in car:GetDescendants() do
		if part:IsA("BasePart") then
			part.CollisionGroup = "Vehicles"
		end
	end

	-- Place cleanly on the right-hand lane outside the Safe House (or just ahead on Grand Avenue) facing North (-Z)
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local spawnZ = 304
	if root and not (math.abs(root.Position.X - 320) <= 15 and math.abs(root.Position.Z - 292) <= 14) then
		spawnZ = math.clamp(root.Position.Z - 6, 175, 318)
	end
	local spawnPos = Vector3.new(360, 3.0, spawnZ)
	local spawnCf = CFrame.lookAt(spawnPos, spawnPos + Vector3.new(0, 0, -1))
	car:PivotTo(spawnCf)
	car.Parent = vehiclesFolder
	activeVehicles[player] = car

	local driverSeat = car:FindFirstChildWhichIsA("VehicleSeat", true)
	if driverSeat then
		driverSeat:GetPropertyChangedSignal("Occupant"):Connect(function()
			if driverSeat.Occupant == nil then
				lastExitTime[player] = os.clock()
			end
		end)
		if autoSeat and character and humanoid and humanoid.Health > 0 then
			-- Pivot beside/onto the driver seat first so summoning from inside Safe House never pulls across a wall
			humanoid:UnequipTools()
			character:PivotTo(driverSeat.CFrame * CFrame.new(0, 2.2, 0))
			task.delay(0.08, function()
				if driverSeat.Parent and humanoid.Parent and humanoid.Health > 0 then
					driverSeat:Sit(humanoid)
				end
			end)
		end
	end

	local def = Config.getVehicle(vehicleId)
	if def then
		Remotes.Toast:FireClient(player, def.Name .. " Ready!", "Mint")
	end
end

Remotes.VehicleAction.OnServerEvent:Connect(function(player: Player, action: any)
	if action == "SpawnVehicle" then
		spawnVehicleForPlayer(player, true)
	elseif action == "DespawnVehicle" then
		destroyPlayerVehicle(player)
	end
end)

-- 15 Hz Front-Bumper Velocity Sweep against street aliens
local ramAccumulator = 0
RunService.Heartbeat:Connect(function(dt: number)
	ramAccumulator += dt
	if ramAccumulator < (1 / 15) then
		return
	end
	ramAccumulator = 0

	local aliensFolder = Workspace:FindFirstChild("Aliens")
	if not aliensFolder then
		return
	end
	local aliens = aliensFolder:GetChildren()
	if #aliens == 0 then
		return
	end

	local now = os.clock()
	for owner, car in activeVehicles do
		if not car.Parent then
			continue
		end
		local seat = car:FindFirstChildWhichIsA("VehicleSeat", true)
		if not seat or not seat.Occupant then
			continue
		end
		local driverChar = seat.Occupant.Parent
		local driverPlayer = (driverChar and Players:GetPlayerFromCharacter(driverChar)) or owner
		local vel = seat.AssemblyLinearVelocity
		local speed = vel.Magnitude
		if speed < 17 then
			continue
		end

		local vehicleId = tostring(car:GetAttribute("VehicleId") or "CivicSedan")
		local vDef = Config.getVehicle(vehicleId)
		local baseRam = if vDef then vDef.RamDamage else 55

		local forward = seat.CFrame.LookVector
		local moveDir = if speed > 1 then vel.Unit else forward
		local bumperPos = seat.Position + moveDir * 7.5

		for _, inst in aliens do
			if not inst:IsA("Model") then
				continue
			end
			if now - (alienRamCooldowns[inst] or 0) < 0.80 then
				continue
			end
			local hum = inst:FindFirstChildOfClass("Humanoid")
			local root = inst:FindFirstChild("HumanoidRootPart") :: BasePart?
			if not hum or not root or hum.Health <= 0 then
				continue
			end

			local delta = root.Position - bumperPos
			local flatDist = Vector3.new(delta.X, 0, delta.Z).Magnitude
			if flatDist <= 8.5 and math.abs(delta.Y) <= 7.5 then
				alienRamCooldowns[inst] = now
				local dmg = math.floor(baseRam * math.clamp(speed / 52, 0.7, 1.65) + 0.5)
				inst:SetAttribute("LastDamagerUserId", driverPlayer.UserId)
				hum:TakeDamage(dmg)

				-- Smooth outward knockback so ramming feels weighty without shaking the car
				if hum.Health > 0 and not root.Anchored then
					local pushDir = (Vector3.new(delta.X, 0, delta.Z) + moveDir * 2.5)
					local unitPush = if pushDir.Magnitude > 0.05 then pushDir.Unit else moveDir
					root.AssemblyLinearVelocity = unitPush * math.clamp(speed * 0.85, 24, 58) + Vector3.new(0, 16, 0)
				end
			end
		end
	end
end)

--------------------------------------------------------------------------------
-- Safe House Bounds, Respawn Routing, & Rapid HP Regen
--------------------------------------------------------------------------------

local function isInsideSafeHouse(pos: Vector3): boolean
	local rel = safeBounds.CFrame:PointToObjectSpace(pos)
	local half = safeBounds.Size * 0.5 + Vector3.new(1.0, 2.0, 1.0)
	return math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z
end

local function teleportCharacter(player: Player, targetCf: CFrame)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not humanoid or not root then
		return
	end
	if humanoid.Sit then
		humanoid.Sit = false
	end
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	root.CFrame = targetCf
	character:PivotTo(targetCf)
end

local function hookPlayerRespawn(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		local root = character:WaitForChild("HumanoidRootPart", 8) :: BasePart?
		local humanoid = character:WaitForChild("Humanoid", 8) :: Humanoid?
		if not root or not humanoid then
			return
		end
		task.wait(0.05)
		local loc = player:GetAttribute("Location") or "Lobby"
		if loc == "City" or loc == "Spaceship" then
			-- Defeated in combat -> wake up safely inside the cozy Safe House sanctuary!
			player:SetAttribute("Location", "City")
			player:SetAttribute("InSafeHouse", true)
			local targetPos = safeRespawnPad.Position + Vector3.new(0, 2.8, 0)
			character:PivotTo(CFrame.lookAt(targetPos, targetPos + Vector3.new(1, 0, 0)))
			PlayerProfile.applyCharacterLoadout(player)
			humanoid.Health = humanoid.MaxHealth
			Remotes.Toast:FireClient(player, "Recovered in Safe House Shelter — Aliens cannot enter!", "Mint")
		else
			player:SetAttribute("InSafeHouse", false)
			local spawnPos = lobbySpawn.Position + Vector3.new(0, 3.2, 0)
			character:PivotTo(CFrame.lookAt(spawnPos, Vector3.new(339, spawnPos.Y, 1200)))
			PlayerProfile.applyCharacterLoadout(player)
		end
	end)
end

Players.PlayerAdded:Connect(hookPlayerRespawn)
for _, p in Players:GetPlayers() do
	hookPlayerRespawn(p)
end

Players.PlayerRemoving:Connect(function(player: Player)
	destroyPlayerVehicle(player)
	lastSummonTime[player] = nil
	lastExitTime[player] = nil
end)

--------------------------------------------------------------------------------
-- 4-Player Squad Deployment Pods (10 Hz Instant Zone Recognition)
--------------------------------------------------------------------------------

type PodData = {
	Index: number,
	Model: Model,
	Pad: BasePart,
	HeaderLabel: TextLabel?,
	MaxPlayers: number,
	Occupants: { Player },
	Countdown: number,
	LastTickSecond: number,
}

local pods: { PodData } = {}
for idx, podName in { "Pod1", "Pod2" } do
	local podModel = squadPodsFolder:WaitForChild(podName) :: Model
	local pad = podModel:WaitForChild("Pad") :: BasePart
	local header = podModel:FindFirstChild("HeaderSign")
	local label: TextLabel? = nil
	if header then
		label = header:FindFirstChildWhichIsA("TextLabel", true)
	end
	table.insert(pods, {
		Index = idx,
		Model = podModel,
		Pad = pad,
		HeaderLabel = label,
		MaxPlayers = 4,
		Occupants = {},
		Countdown = 5,
		LastTickSecond = 0,
	})
end

local function deployPlayersToCity(playersToDeploy: { Player }, forceIntro: boolean?)
	for i, player in playersToDeploy do
		if not player.Parent then
			continue
		end
		destroyPlayerVehicle(player)
		player:SetAttribute("ActivePod", 0)
		player:SetAttribute("Location", "City")
		player:SetAttribute("InSafeHouse", false)

		local data = PlayerProfile.get(player)
		local shouldPlayIntro = if forceIntro then true else (data ~= nil and not data.SeenIntro)
		player:SetAttribute("PlayingIntro", shouldPlayIntro)

		local offsetAngle = (i - 1) * (math.pi * 0.5)
		local spread = if #playersToDeploy > 1 then Vector3.new(math.cos(offsetAngle) * 3.2, 0, math.sin(offsetAngle) * 3.2) else Vector3.zero
		local targetPos = cityDeploySpawn.Position + Vector3.new(0, 3.2, 0) + spread
		teleportCharacter(player, CFrame.lookAt(targetPos, targetPos + Vector3.new(0, 0, -1)))
		PlayerProfile.applyCharacterLoadout(player)
	end
end

local function broadcastPodState(pod: PodData)
	local names = {}
	for _, occ in pod.Occupants do
		table.insert(names, occ.DisplayName)
	end
	if pod.HeaderLabel then
		if #pod.Occupants > 0 then
			pod.HeaderLabel.Text = string.format("SQUAD POD %d  •  %d/%d  (%ds)", pod.Index, #pod.Occupants, pod.MaxPlayers, math.ceil(pod.Countdown))
		else
			pod.HeaderLabel.Text = string.format("SQUAD POD %d  •  1-%d PLAYERS", pod.Index, pod.MaxPlayers)
		end
	end
	local payload = {
		PodIndex = pod.Index,
		OccupantCount = #pod.Occupants,
		MaxPlayers = pod.MaxPlayers,
		Countdown = math.max(0, math.ceil(pod.Countdown)),
		OccupantNames = names,
	}
	for _, occ in pod.Occupants do
		Remotes.PodState:FireClient(occ, payload)
	end
end

Remotes.PodAction.OnServerEvent:Connect(function(player: Player, action: any, arg1: any)
	if action == "SetMaxPlayers" then
		local activePodIdx = tonumber(player:GetAttribute("ActivePod")) or 0
		local pod = pods[activePodIdx]
		local desired = tonumber(arg1)
		if pod and desired and table.find(pod.Occupants, player) then
			pod.MaxPlayers = math.clamp(math.floor(desired), math.max(1, #pod.Occupants), 4)
			broadcastPodState(pod)
		end
	elseif action == "DeployNow" then
		local activePodIdx = tonumber(player:GetAttribute("ActivePod")) or 0
		local pod = pods[activePodIdx]
		if pod and table.find(pod.Occupants, player) then
			local squad = table.clone(pod.Occupants)
			table.clear(pod.Occupants)
			pod.Countdown = 5
			broadcastPodState(pod)
			deployPlayersToCity(squad, false)
		elseif player:GetAttribute("Location") == "Lobby" then
			deployPlayersToCity({ player }, false)
		end
	elseif action == "ReturnToLobby" then
		destroyPlayerVehicle(player)
		player:SetAttribute("ActivePod", 0)
		player:SetAttribute("PlayingIntro", false)
		player:SetAttribute("InSafeHouse", false)
		player:SetAttribute("Location", "Lobby")
		local spawnPos = lobbySpawn.Position + Vector3.new(0, 3.2, 0)
		teleportCharacter(player, CFrame.lookAt(spawnPos, Vector3.new(339, spawnPos.Y, 1200)))
		PlayerProfile.applyCharacterLoadout(player)
	elseif action == "ReplayIntro" then
		if player:GetAttribute("Location") ~= "City" then
			deployPlayersToCity({ player }, true)
		else
			destroyPlayerVehicle(player)
			player:SetAttribute("PlayingIntro", true)
			PlayerProfile.applyCharacterLoadout(player)
		end
	end
end)

-- 10 Hz Spatial Loop for Lobby Pods, Safe House Sanctuary Regen, & Street Vehicle Summon Pad
task.spawn(function()
	local dt = 0.1
	while true do
		task.wait(dt)
		local now = os.clock()

		-- 1. Check Safe House & Vehicle Summon Pad for City players
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if not character or not humanoid or not root or humanoid.Health <= 0 then
				continue
			end

			local loc = player:GetAttribute("Location") or "Lobby"
			if loc == "City" and player:GetAttribute("PlayingIntro") ~= true then
				local insideSafe = isInsideSafeHouse(root.Position)
				if player:GetAttribute("InSafeHouse") ~= insideSafe then
					player:SetAttribute("InSafeHouse", insideSafe)
				end
				if insideSafe and humanoid.Health < humanoid.MaxHealth then
					humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + Config.Player.SafeHouseRegenPerSec * dt)
				end

				-- Street Vehicle Summon Pad check
				if not humanoid.Sit and now - (lastExitTime[player] or 0) > 3.5 then
					local padDelta = root.Position - vehicleSummonPad.Position
					if Vector3.new(padDelta.X, 0, padDelta.Z).Magnitude <= 5.8 and math.abs(padDelta.Y) <= 6.5 then
						spawnVehicleForPlayer(player, true)
					end
				end
			else
				if player:GetAttribute("InSafeHouse") == true then
					player:SetAttribute("InSafeHouse", false)
				end
			end
		end

		-- 2. Check Lobby Squad Pods (<0.1s recognition!)
		for _, pod in pods do
			local nextOccupants: { Player } = {}
			-- Keep existing occupants in order if still standing on pad
			for _, existing in pod.Occupants do
				if existing.Parent and existing:GetAttribute("Location") == "Lobby" then
					local root = existing.Character and existing.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
					local hum = existing.Character and existing.Character:FindFirstChildOfClass("Humanoid")
					if root and hum and hum.Health > 0 then
						local d = root.Position - pod.Pad.Position
						if Vector3.new(d.X, 0, d.Z).Magnitude <= 7.8 and math.abs(d.Y) <= 8.5 then
							table.insert(nextOccupants, existing)
						end
					end
				end
			end

			-- Add newly stepped-in players up to pod.MaxPlayers
			for _, player in Players:GetPlayers() do
				if #nextOccupants >= pod.MaxPlayers then
					break
				end
				if player:GetAttribute("Location") == "Lobby" and not table.find(nextOccupants, player) then
					local activeOther = tonumber(player:GetAttribute("ActivePod")) or 0
					if activeOther == 0 or activeOther == pod.Index then
						local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
						local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
						if root and hum and hum.Health > 0 then
							local d = root.Position - pod.Pad.Position
							if Vector3.new(d.X, 0, d.Z).Magnitude <= 7.5 and math.abs(d.Y) <= 8.5 then
								table.insert(nextOccupants, player)
							end
						end
					end
				end
			end

			-- Notify anyone who stepped out
			for _, oldOcc in pod.Occupants do
				if not table.find(nextOccupants, oldOcc) and oldOcc.Parent then
					if oldOcc:GetAttribute("ActivePod") == pod.Index then
						oldOcc:SetAttribute("ActivePod", 0)
					end
					Remotes.PodState:FireClient(oldOcc, { PodIndex = 0, OccupantCount = 0, MaxPlayers = pod.MaxPlayers, Countdown = 5, OccupantNames = {} })
				end
			end

			local changed = (#nextOccupants ~= #pod.Occupants)
			if not changed then
				for i = 1, #nextOccupants do
					if nextOccupants[i] ~= pod.Occupants[i] then
						changed = true
						break
					end
				end
			end

			pod.Occupants = nextOccupants
			for _, occ in pod.Occupants do
				if occ:GetAttribute("ActivePod") ~= pod.Index then
					occ:SetAttribute("ActivePod", pod.Index)
				end
			end

			if #pod.Occupants == 0 then
				pod.Countdown = 5.0
				pod.MaxPlayers = 4
				if changed then
					broadcastPodState(pod)
				end
			else
				pod.Countdown = math.max(0, pod.Countdown - dt)
				local ceilSec = math.ceil(pod.Countdown)
				if changed or ceilSec ~= pod.LastTickSecond then
					pod.LastTickSecond = ceilSec
					broadcastPodState(pod)
				end
				if pod.Countdown <= 0 then
					local squad = table.clone(pod.Occupants)
					table.clear(pod.Occupants)
					pod.Countdown = 5.0
					broadcastPodState(pod)
					deployPlayersToCity(squad, false)
				end
			end
		end
	end
end)

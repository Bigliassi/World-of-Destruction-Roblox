--!strict
-- Spawns aliens in waves and runs their behaviour: chase the nearest player, swipe when close,
-- flinch when shot, and fall down and fade out when killed.
local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Core.Config)

local ALIEN = Config.Alien
local WAVES = Config.Waves
local AIM_ASSIST_TAG = "Target" -- read by the FPS System aim assist

local coreShared = ReplicatedStorage:WaitForChild("Core")
local templates = ServerStorage:WaitForChild("AlienTemplates")
local spawnPoints = Workspace:WaitForChild("Core"):WaitForChild("AlienSpawns")

local aliveFolder = Instance.new("Folder")
aliveFolder.Name = "Aliens"
aliveFolder.Parent = Workspace

local aliveCount = 0
local remainingInWave = 0

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.FilterDescendantsInstances = { aliveFolder }

local sightParams = RaycastParams.new()
sightParams.FilterType = Enum.RaycastFilterType.Exclude

--------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------

local function setState(phase: string, wave: number, left: number, countdown: number?)
	coreShared:SetAttribute("Phase", phase)
	coreShared:SetAttribute("Wave", wave)
	coreShared:SetAttribute("AliensLeft", left)
	coreShared:SetAttribute("Countdown", countdown or 0)
end

local function loadTrack(animator: Animator, animationId: string, priority: Enum.AnimationPriority, looped: boolean): AnimationTrack?
	if animationId == "" then
		return nil
	end
	local animation = Instance.new("Animation")
	animation.AnimationId = animationId
	local ok, track = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	if not ok then
		warn("[AlienService] Could not load animation", animationId, track)
		return nil
	end
	track.Priority = priority
	track.Looped = looped
	return track
end

type Target = { character: Model, root: BasePart, humanoid: Humanoid }

local function findNearestPlayer(position: Vector3): Target?
	local best: Target? = nil
	local bestDistance = ALIEN.AggroRange
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if character and humanoid and root and humanoid.Health > 0 then
			local distance = (root.Position - position).Magnitude
			if distance < bestDistance then
				bestDistance = distance
				best = { character = character, root = root, humanoid = humanoid }
			end
		end
	end
	return best
end

local function hasLineOfSight(alien: Model, fromPart: BasePart, target: Target): boolean
	sightParams.FilterDescendantsInstances = { aliveFolder, target.character }
	local origin = fromPart.Position + Vector3.new(0, 1.5, 0)
	local result = Workspace:Raycast(origin, target.root.Position - origin, sightParams)
	return result == nil
end

local function findGroundPosition(position: Vector3): Vector3
	local result = Workspace:Raycast(position + Vector3.new(0, 8, 0), Vector3.new(0, -25, 0), groundParams)
	return if result then result.Position else position
end

--------------------------------------------------------------------------------
-- One alien
--------------------------------------------------------------------------------

local function runAlien(model: Model)
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid

	local anims = Config.Animations
	local idleTrack = loadTrack(animator, anims.Idle, Enum.AnimationPriority.Idle, true)
	local walkTrack = loadTrack(animator, anims.Walk, Enum.AnimationPriority.Movement, true)
	local attackTrack = loadTrack(animator, anims.Attack, Enum.AnimationPriority.Action, false)
	local hitTrack = loadTrack(animator, anims.Hit, Enum.AnimationPriority.Action2, false)
	local deathTrack = loadTrack(animator, anims.Death, Enum.AnimationPriority.Action4, false)

	if idleTrack then
		idleTrack:Play()
	end

	-- Walk animation follows actual movement speed, so feet never slide.
	humanoid.Running:Connect(function(speed: number)
		if not walkTrack or humanoid.Health <= 0 then
			return
		end
		if speed > 0.6 then
			if not walkTrack.IsPlaying then
				walkTrack:Play(0.2)
			end
			walkTrack:AdjustSpeed(math.clamp(speed / 12, 0.6, 1.6))
		elseif walkTrack.IsPlaying then
			walkTrack:Stop(0.25)
		end
	end)

	-- Hit reaction: a quick flinch and white flash so every hit is felt.
	local flash = Instance.new("Highlight")
	flash.FillColor = Color3.new(1, 1, 1)
	flash.FillTransparency = 0.45
	flash.OutlineTransparency = 1
	flash.DepthMode = Enum.HighlightDepthMode.Occluded
	flash.Enabled = false
	flash.Parent = model

	local lastHealth = humanoid.Health
	local lastHitReact = 0
	local attacking = false
	humanoid.HealthChanged:Connect(function(health: number)
		local tookDamage = health < lastHealth
		lastHealth = health
		if not tookDamage or health <= 0 then
			return
		end
		flash.Enabled = true
		task.delay(0.07, function()
			flash.Enabled = false
		end)
		local now = os.clock()
		if hitTrack and not attacking and now - lastHitReact > ALIEN.HitReactCooldown then
			lastHitReact = now
			hitTrack:Play(0.05, 1, 2.5)
			task.delay(0.45, function()
				if hitTrack.IsPlaying then
					hitTrack:Stop(0.15)
				end
			end)
		end
	end)

	-- Death: stop in place, play the fall, then fade away.
	humanoid.Died:Connect(function()
		CollectionService:RemoveTag(model, AIM_ASSIST_TAG)
		flash:Destroy()
		for _, track in animator:GetPlayingAnimationTracks() do
			track:Stop(0.1)
		end
		root.Anchored = true
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") then
				part.CanCollide = false
				part.CanQuery = false
			end
		end
		if deathTrack then
			deathTrack:Play(0.05, 1, 3.2)
			deathTrack.Stopped:Once(function()
				-- Hold the final pose on the ground instead of popping back up.
				deathTrack:Play(0, 1, 0)
				deathTrack.TimePosition = math.max(0, deathTrack.Length - 0.05)
			end)
		end

		aliveCount -= 1
		remainingInWave = math.max(0, remainingInWave - 1)
		coreShared:SetAttribute("AliensLeft", remainingInWave)

		task.delay(ALIEN.CorpseTime, function()
			local fade = TweenInfo.new(ALIEN.FadeTime, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			for _, part in model:GetDescendants() do
				if part:IsA("BasePart") and part.Transparency < 1 then
					TweenService:Create(part, fade, { Transparency = 1 }):Play()
				elseif part:IsA("Decal") then
					TweenService:Create(part, fade, { Transparency = 1 }):Play()
				end
			end
			task.wait(ALIEN.FadeTime + 0.1)
			model:Destroy()
		end)
	end)

	local function attack(target: Target)
		attacking = true
		if walkTrack and walkTrack.IsPlaying then
			walkTrack:Stop(0.1)
		end
		if attackTrack then
			attackTrack:Play(0.08, 1, 2.4)
		end
		task.wait(ALIEN.AttackWindup)
		if humanoid.Health > 0 and target.humanoid.Health > 0 then
			local distance = (target.root.Position - root.Position).Magnitude
			if distance <= ALIEN.AttackHitRange then
				target.humanoid:TakeDamage(ALIEN.AttackDamage)
			end
		end
		task.wait(0.35)
		if attackTrack and attackTrack.IsPlaying then
			attackTrack:Stop(0.2)
		end
		attacking = false
	end

	local function faceTowards(position: Vector3)
		local flat = Vector3.new(position.X, root.Position.Y, position.Z)
		if (flat - root.Position).Magnitude > 0.1 then
			root.CFrame = CFrame.lookAt(root.Position, flat)
		end
	end

	local path = PathfindingService:CreatePath({
		AgentRadius = 2,
		AgentHeight = 5.5,
		AgentCanJump = false,
		WaypointSpacing = 6,
	})

	local lastAttack = 0
	local lastPosition = root.Position
	local lastProgressCheck = os.clock()

	while model.Parent and humanoid.Health > 0 do
		local target = findNearestPlayer(root.Position)
		if not target then
			humanoid:MoveTo(root.Position)
			task.wait(0.5)
			continue
		end

		local distance = (target.root.Position - root.Position).Magnitude
		if distance <= ALIEN.AttackRange then
			humanoid:MoveTo(root.Position)
			faceTowards(target.root.Position)
			if os.clock() - lastAttack >= ALIEN.AttackCooldown then
				lastAttack = os.clock()
				attack(target)
			else
				task.wait(0.1)
			end
		elseif distance <= ALIEN.DirectChaseRange and hasLineOfSight(model, root, target) then
			humanoid:MoveTo(target.root.Position)
			task.wait(0.2)
		else
			local ok = pcall(function()
				path:ComputeAsync(root.Position, target.root.Position)
			end)
			if ok and path.Status == Enum.PathStatus.Success then
				local waypoints = path:GetWaypoints()
				local deadline = os.clock() + ALIEN.RepathInterval
				for index = 2, #waypoints do
					if humanoid.Health <= 0 or os.clock() > deadline then
						break
					end
					humanoid:MoveTo(waypoints[index].Position)
					local reached = humanoid.MoveToFinished:Wait()
					if not reached then
						break
					end
				end
			else
				humanoid:MoveTo(target.root.Position)
				task.wait(0.3)
			end
		end

		-- Unstick: if barely moved for 2 seconds while chasing, hop.
		if os.clock() - lastProgressCheck > 2 then
			if (root.Position - lastPosition).Magnitude < 1.5 and distance > ALIEN.AttackRange then
				humanoid.Jump = true
			end
			lastPosition = root.Position
			lastProgressCheck = os.clock()
		end
	end
end

local function spawnAlien()
	local templateList = templates:GetChildren()
	local points = spawnPoints:GetChildren()
	if #templateList == 0 or #points == 0 then
		warn("[AlienService] Missing alien templates or spawn points")
		return
	end
	local template = templateList[math.random(1, #templateList)] :: Model
	local point = points[math.random(1, #points)] :: BasePart

	local model = template:Clone()
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	humanoid.MaxHealth = ALIEN.MaxHealth
	humanoid.Health = ALIEN.MaxHealth
	humanoid.WalkSpeed = ALIEN.WalkSpeed
	humanoid.BreakJointsOnDeath = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff

	-- Spread spawns slightly so a group never overlaps, and stand on the real ground.
	local offset = Vector3.new(math.random(-4, 4), 0, math.random(-4, 4))
	local ground = findGroundPosition(point.Position + offset)
	local height = humanoid.HipHeight + root.Size.Y / 2
	model:PivotTo(CFrame.new(ground + Vector3.new(0, height + 0.1, 0)) * point.CFrame.Rotation)

	CollectionService:AddTag(model, AIM_ASSIST_TAG)
	model.Parent = aliveFolder
	root:SetNetworkOwner(nil)

	aliveCount += 1
	task.spawn(runAlien, model)
end

--------------------------------------------------------------------------------
-- Waves
--------------------------------------------------------------------------------

local function anyPlayerAlive(): boolean
	for _, player in Players:GetPlayers() do
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 then
			return true
		end
	end
	return false
end

local function countdown(phase: string, wave: number, seconds: number)
	for remaining = seconds, 1, -1 do
		setState(phase, wave, 0, remaining)
		task.wait(1)
	end
end

task.spawn(function()
	setState("Waiting", 0, 0)
	while not anyPlayerAlive() do
		task.wait(0.5)
	end
	countdown("Intermission", 1, WAVES.FirstWaveDelay)

	local wave = 0
	while true do
		wave += 1
		local total = WAVES.BaseCount + (wave - 1) * WAVES.ExtraPerWave
		remainingInWave = total
		setState("Wave", wave, total)

		local spawned = 0
		while spawned < total do
			if aliveCount < WAVES.MaxAlive then
				spawnAlien()
				spawned += 1
				task.wait(WAVES.SpawnInterval)
			else
				task.wait(0.5)
			end
		end
		while remainingInWave > 0 do
			task.wait(0.5)
		end

		countdown("Intermission", wave + 1, WAVES.BreakBetweenWaves)
	end
end)

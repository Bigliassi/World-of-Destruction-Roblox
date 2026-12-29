--!strict
-- Spawns and drives the 4 R15 3D alien archetypes (AlienScout, AlienStalker, AlienBrute, AlienOverlord Boss)
-- with strict Safe House sanctuary boundaries, first-alien onboarding pacing, death fall + plasma burst,
-- coin/XP awards, and reusable Mothership guard spawning.
local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Core.Config)
local Remotes = require(ReplicatedStorage.Core.Remotes)
local PlayerProfile = require(script.Parent.PlayerProfile)

local DEFAULTS = Config.AlienDefaults
local WAVES = Config.Waves
local AIM_ASSIST_TAG = "Target"
local NON_STATIC_TAG = "NonStatic"

local coreShared = ReplicatedStorage:WaitForChild("Core")
local templates = ServerStorage:WaitForChild("AlienTemplates")
local coreWorld = Workspace:WaitForChild("Core")
local spawnPoints = coreWorld:WaitForChild("AlienSpawns")
local safeBounds = coreWorld:WaitForChild("SafeHouse"):WaitForChild("SafeZoneBounds") :: BasePart

local aliveFolder = Workspace:FindFirstChild("Aliens") :: Folder?
if not aliveFolder then
	local f = Instance.new("Folder")
	f.Name = "Aliens"
	f.Parent = Workspace
	aliveFolder = f
end

local aliveCount = 0
local remainingInWave = 0

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.FilterDescendantsInstances = { aliveFolder :: Instance }

local sightParams = RaycastParams.new()
sightParams.FilterType = Enum.RaycastFilterType.Exclude

--------------------------------------------------------------------------------
-- Blaster Hit & Kill Attribution Hook
--------------------------------------------------------------------------------

local blasterEvents = ServerScriptService:WaitForChild("Blaster"):WaitForChild("Events")
local taggedEvent = blasterEvents:WaitForChild("Tagged") :: BindableEvent

taggedEvent.Event:Connect(function(shooter: Player, taggedHumanoid: Humanoid, _damage: number)
	local model = taggedHumanoid.Parent
	if model and model:IsA("Model") then
		model:SetAttribute("LastDamagerUserId", shooter.UserId)
	end
	local profile = PlayerProfile.get(shooter)
	if profile and not profile.TutorialShotDone then
		profile.TutorialShotDone = true
		PlayerProfile.markDirty(shooter)
		PlayerProfile.syncAttributesAndClient(shooter)
	end
end)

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
		return nil
	end
	track.Priority = priority
	track.Looped = looped
	return track
end

type Target = { player: Player, character: Model, root: BasePart, humanoid: Humanoid }

local function isNearSafeHouse(pos: Vector3): boolean
	local rel = safeBounds.CFrame:PointToObjectSpace(pos)
	local half = safeBounds.Size * 0.5 + Vector3.new(4.5, 4.0, 4.5)
	return math.abs(rel.X) <= half.X and math.abs(rel.Y) <= half.Y and math.abs(rel.Z) <= half.Z
end

local function findNearestPlayer(position: Vector3, requiredLocation: string): Target?
	local best: Target? = nil
	local bestDistance = DEFAULTS.AggroRange
	for _, player in Players:GetPlayers() do
		if (player:GetAttribute("Location") or "Lobby") ~= requiredLocation then
			continue
		end
		if player:GetAttribute("PlayingIntro") == true then
			continue
		end
		-- Sanctuary rule: City aliens NEVER target or follow players inside the Safe House!
		if requiredLocation == "City" and player:GetAttribute("InSafeHouse") == true then
			continue
		end
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if character and humanoid and root and humanoid.Health > 0 then
			if requiredLocation == "City" and isNearSafeHouse(root.Position) then
				continue
			end
			local distance = (root.Position - position).Magnitude
			if distance < bestDistance then
				bestDistance = distance
				best = { player = player, character = character, root = root, humanoid = humanoid }
			end
		end
	end
	return best
end

local function hasLineOfSight(fromPart: BasePart, target: Target): boolean
	sightParams.FilterDescendantsInstances = { aliveFolder :: Instance, target.character }
	local origin = fromPart.Position + Vector3.new(0, 1.5, 0)
	local result = Workspace:Raycast(origin, target.root.Position - origin, sightParams)
	return result == nil
end

local function findGroundPosition(position: Vector3): Vector3
	local result = Workspace:Raycast(position + Vector3.new(0, 10, 0), Vector3.new(0, -30, 0), groundParams)
	return if result then result.Position else position
end

local function playDeathPlasmaPop(position: Vector3, isBoss: boolean)
	local popPart = Instance.new("Part")
	popPart.Name = "AlienPlasmaPop"
	popPart.Shape = Enum.PartType.Ball
	popPart.Material = Enum.Material.Neon
	popPart.Color = if isBoss then Color3.fromRGB(190, 95, 255) else Color3.fromRGB(95, 245, 175)
	popPart.Size = Vector3.new(1.2, 1.2, 1.2)
	popPart.Position = position + Vector3.new(0, 1.2, 0)
	popPart.Anchored = true
	popPart.CanCollide = false
	popPart.CanQuery = false
	popPart.CanTouch = false
	popPart.Transparency = 0.15
	CollectionService:AddTag(popPart, "RayExclude")
	popPart.Parent = Workspace

	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(popPart.Color, Color3.fromRGB(220, 255, 245))
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, if isBoss then 0.9 else 0.5),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Lifetime = NumberRange.new(0.35, 0.65)
	sparks.Speed = NumberRange.new(12, if isBoss then 28 else 18)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Acceleration = Vector3.new(0, -24, 0)
	sparks.Rate = 0
	sparks.Parent = popPart
	sparks:Emit(if isBoss then 32 else 16)

	local targetRadius = if isBoss then 11 else 5.5
	TweenService:Create(
		popPart,
		TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.new(targetRadius, targetRadius, targetRadius), Transparency = 1 }
	):Play()

	task.delay(0.75, function()
		popPart:Destroy()
	end)
end

local function attachAlienHealthBar(model: Model, archetype: Config.AlienArchetype, humanoid: Humanoid)
	local head = (model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart")) :: BasePart?
	if not head then
		return
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "AlienHealthBar"
	bb.Adornee = head
	bb.Size = if archetype.IsBoss then UDim2.fromOffset(140, 28) else UDim2.fromOffset(82, 14)
	bb.StudsOffset = Vector3.new(0, if archetype.IsBoss then 3.6 else 2.2, 0)
	bb.MaxDistance = if archetype.IsBoss then 200 else 110
	bb.AlwaysOnTop = false
	bb.Parent = model

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 0.55)
	bg.Position = UDim2.fromScale(0, 0.45)
	bg.BackgroundColor3 = Color3.fromRGB(16, 20, 28)
	bg.BackgroundTransparency = 0.2
	bg.Parent = bb
	local bgCorner = Instance.new("UICorner")
	bgCorner.CornerRadius = UDim.new(1, 0)
	bgCorner.Parent = bg

	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = if archetype.IsBoss then Color3.fromRGB(214, 92, 255) else Color3.fromRGB(255, 92, 108)
	fill.Parent = bg
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = fill

	if archetype.IsBoss then
		local nameLbl = Instance.new("TextLabel")
		nameLbl.Size = UDim2.fromScale(1, 0.45)
		nameLbl.BackgroundTransparency = 1
		nameLbl.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
		nameLbl.TextScaled = true
		nameLbl.TextColor3 = Color3.fromRGB(245, 220, 255)
		nameLbl.Text = archetype.DisplayName
		nameLbl.Parent = bb
	end

	humanoid.HealthChanged:Connect(function(hp: number)
		local ratio = math.clamp(hp / math.max(1, humanoid.MaxHealth), 0, 1)
		fill.Size = UDim2.fromScale(ratio, 1)
		if archetype.IsBoss then
			coreShared:SetAttribute("BossHP", math.max(0, math.floor(hp + 0.5)))
		end
	end)
end

--------------------------------------------------------------------------------
-- Boss Telegraphed Shockwave Ring (AlienOverlord)
--------------------------------------------------------------------------------

local function performBossShockwave(root: BasePart, humanoid: Humanoid)
	local ring = Instance.new("Part")
	ring.Name = "OverlordShockwave"
	ring.Shape = Enum.PartType.Cylinder
	ring.Material = Enum.Material.Neon
	ring.Color = Color3.fromRGB(196, 88, 255)
	ring.Size = Vector3.new(0.35, 3, 3)
	ring.CFrame = CFrame.new(root.Position - Vector3.new(0, 2.4, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.Transparency = 0.25
	CollectionService:AddTag(ring, "RayExclude")
	ring.Parent = Workspace

	local radius = 20
	TweenService:Create(
		ring,
		TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.new(0.35, radius * 2, radius * 2), Transparency = 0.75 }
	):Play()

	task.wait(0.72)
	if humanoid.Health > 0 then
		for _, player in Players:GetPlayers() do
			if player:GetAttribute("Location") == "City" and player:GetAttribute("InSafeHouse") ~= true then
				local pChar = player.Character
				local pHum = pChar and pChar:FindFirstChildOfClass("Humanoid")
				local pRoot = pChar and pChar:FindFirstChild("HumanoidRootPart") :: BasePart?
				if pHum and pRoot and pHum.Health > 0 then
					local delta = pRoot.Position - root.Position
					local flat = Vector3.new(delta.X, 0, delta.Z).Magnitude
					-- Jumping over the low ring dodges the shockwave!
					if flat <= radius and math.abs(delta.Y) <= 3.8 then
						pHum:TakeDamage(18)
					end
				end
			end
		end
	end
	task.delay(0.15, function()
		ring:Destroy()
	end)
end

--------------------------------------------------------------------------------
-- Single Alien AI Loop (works for both City Wave Aliens & Mothership Guards)
--------------------------------------------------------------------------------

local function runAlien(model: Model, archetype: Config.AlienArchetype, requiredLocation: string, isWaveAlien: boolean)
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid

	attachAlienHealthBar(model, archetype, humanoid)

	local anims = Config.Animations
	local idleTrack = loadTrack(animator, anims.Idle, Enum.AnimationPriority.Idle, true)
	local walkTrack = loadTrack(animator, anims.Walk, Enum.AnimationPriority.Movement, true)
	local attackTrack = loadTrack(animator, anims.Attack, Enum.AnimationPriority.Action, false)
	local hitTrack = loadTrack(animator, anims.Hit, Enum.AnimationPriority.Action2, false)
	local deathTrack = loadTrack(animator, anims.Death, Enum.AnimationPriority.Action4, false)

	if idleTrack then
		idleTrack:Play()
	end

	humanoid.Running:Connect(function(speed: number)
		if not walkTrack or humanoid.Health <= 0 then
			return
		end
		if speed > 0.6 then
			if not walkTrack.IsPlaying then
				walkTrack:Play(0.2)
			end
			walkTrack:AdjustSpeed(math.clamp(speed / 12, 0.55, 1.65))
		elseif walkTrack.IsPlaying then
			walkTrack:Stop(0.25)
		end
	end)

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
			if flash.Parent then
				flash.Enabled = false
			end
		end)
		local now = os.clock()
		if hitTrack and not attacking and now - lastHitReact > DEFAULTS.HitReactCooldown then
			lastHitReact = now
			hitTrack:Play(0.05, 1, 2.5)
			task.delay(0.45, function()
				if hitTrack.IsPlaying then
					hitTrack:Stop(0.15)
				end
			end)
		end
	end)

	humanoid.Died:Connect(function()
		CollectionService:RemoveTag(model, AIM_ASSIST_TAG)
		if model:GetAttribute("TutorialTarget") == true then
			model:SetAttribute("TutorialTarget", false)
		end
		if archetype.IsBoss then
			coreShared:SetAttribute("BossActive", false)
		end
		local hb = model:FindFirstChild("AlienHealthBar")
		if hb then
			hb:Destroy()
		end
		flash:Destroy()
		for _, track in animator:GetPlayingAnimationTracks() do
			track:Stop(0.1)
		end

		local deathPos = root.Position
		root.Anchored = true
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") then
				part.CanCollide = false
				part.CanQuery = false
			end
		end

		-- Award Coins & XP to the killer (or nearby active defenders in co-op!)
		local killerId = tonumber(model:GetAttribute("LastDamagerUserId"))
		local killer = if killerId then Players:GetPlayerByUserId(killerId) else nil
		if killer and killer.Parent then
			PlayerProfile.awardRewards(killer, archetype.Coins, archetype.XP, nil, deathPos)
		else
			for _, p in Players:GetPlayers() do
				if p:GetAttribute("Location") == requiredLocation then
					PlayerProfile.awardRewards(p, archetype.Coins, archetype.XP, nil, deathPos)
				end
			end
		end

		if deathTrack then
			deathTrack:Play(0.05, 1, 3.2)
			deathTrack.Stopped:Once(function()
				deathTrack:Play(0, 1, 0)
				deathTrack.TimePosition = math.max(0, deathTrack.Length - 0.05)
			end)
		end

		-- Fall on ground, then pop/explode with alien plasma sparks!
		task.delay(0.75, function()
			playDeathPlasmaPop(deathPos, archetype.IsBoss)
		end)

		if isWaveAlien then
			aliveCount = math.max(0, aliveCount - 1)
			remainingInWave = math.max(0, remainingInWave - 1)
			coreShared:SetAttribute("AliensLeft", remainingInWave)
		end

		task.delay(DEFAULTS.CorpseTime, function()
			local fade = TweenInfo.new(DEFAULTS.FadeTime, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			for _, part in model:GetDescendants() do
				if part:IsA("BasePart") and part.Transparency < 1 then
					TweenService:Create(part, fade, { Transparency = 1 }):Play()
				elseif part:IsA("Decal") then
					TweenService:Create(part, fade, { Transparency = 1 }):Play()
				end
			end
			task.wait(DEFAULTS.FadeTime + 0.1)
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
		task.wait(archetype.AttackWindup)
		if humanoid.Health > 0 and target.humanoid.Health > 0 then
			if requiredLocation ~= "City" or target.player:GetAttribute("InSafeHouse") ~= true then
				local distance = (target.root.Position - root.Position).Magnitude
				if distance <= archetype.AttackHitRange then
					local dmg = if target.humanoid.Sit then math.max(2, math.floor(archetype.AttackDamage * 0.35)) else archetype.AttackDamage
					target.humanoid:TakeDamage(dmg)
				end
			end
		end
		task.wait(0.32)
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
	local lastShockwave = os.clock()
	local lastPosition = root.Position
	local lastProgressCheck = os.clock()

	if requiredLocation == "Spaceship" then
		-- Brief wakeup pause so newly abducted players have 1.4s to orient before chamber guards engage
		task.wait(1.4)
	end

	while model.Parent and humanoid.Health > 0 do
		local target = findNearestPlayer(root.Position, requiredLocation)
		if not target then
			-- Hold street position cleanly when players are inside Safe House or Lobby
			humanoid:MoveTo(root.Position)
			task.wait(0.45)
			continue
		end

		-- Bullet-time onboarding: Wave 1's first TutorialTarget moves slowly until the player fires their first shot!
		if model:GetAttribute("TutorialTarget") == true and target.player:GetAttribute("TutorialShotDone") ~= true then
			humanoid.WalkSpeed = 3.2
		else
			humanoid.WalkSpeed = archetype.WalkSpeed
		end

		local distance = (target.root.Position - root.Position).Magnitude

		-- Never let street aliens walk into the Safe House threshold
		if requiredLocation == "City" and isNearSafeHouse(root.Position) then
			local retreatPos = Vector3.new(350, root.Position.Y, root.Position.Z)
			humanoid:MoveTo(retreatPos)
			task.wait(0.35)
			continue
		end

		if archetype.IsBoss and distance <= 22 and os.clock() - lastShockwave >= 7.0 then
			lastShockwave = os.clock()
			humanoid:MoveTo(root.Position)
			faceTowards(target.root.Position)
			performBossShockwave(root, humanoid)
			continue
		end

		if distance <= archetype.AttackRange then
			humanoid:MoveTo(root.Position)
			faceTowards(target.root.Position)
			if model:GetAttribute("TutorialTarget") == true and target.player:GetAttribute("TutorialShotDone") ~= true then
				task.wait(0.2)
			elseif os.clock() - lastAttack >= archetype.AttackCooldown then
				lastAttack = os.clock()
				attack(target)
			else
				task.wait(0.1)
			end
		elseif requiredLocation == "Spaceship" or (distance <= DEFAULTS.DirectChaseRange and hasLineOfSight(root, target)) then
			humanoid:MoveTo(target.root.Position)
			task.wait(0.2)
		else
			local ok = pcall(function()
				path:ComputeAsync(root.Position, target.root.Position)
			end)
			if ok and path.Status == Enum.PathStatus.Success then
				local waypoints = path:GetWaypoints()
				local deadline = os.clock() + DEFAULTS.RepathInterval
				for index = 2, #waypoints do
					if humanoid.Health <= 0 or os.clock() > deadline then
						break
					end
					if isNearSafeHouse(waypoints[index].Position) then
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

		if os.clock() - lastProgressCheck > 2 then
			if (root.Position - lastPosition).Magnitude < 1.5 and distance > archetype.AttackRange then
				humanoid.Jump = true
			end
			lastPosition = root.Position
			lastProgressCheck = os.clock()
		end
	end
end

--------------------------------------------------------------------------------
-- Spawning Helpers (Street Wave Aliens + Reusable Mothership Guards)
--------------------------------------------------------------------------------

local function createAlienInstance(
	archetypeId: string,
	spawnCf: CFrame,
	parentFolder: Instance,
	requiredLocation: string,
	isWaveAlien: boolean,
	healthScale: number?
): Model?
	local archetype = Config.Aliens[archetypeId] or Config.Aliens.AlienScout
	local template = (templates:FindFirstChild(archetype.Id) or templates:FindFirstChild("AlienScout")) :: Model?
	if not template then
		warn("[AlienService] Missing alien template:", archetypeId)
		return nil
	end

	local model = template:Clone()
	model.Name = archetype.Id
	model:SetAttribute("ArchetypeId", archetype.Id)
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart

	local scaledHp = math.floor(archetype.MaxHealth * (healthScale or 1) + 0.5)
	humanoid.MaxHealth = scaledHp
	humanoid.Health = scaledHp
	humanoid.WalkSpeed = archetype.WalkSpeed
	humanoid.BreakJointsOnDeath = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff

	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = "Aliens"
			d.CanQuery = true
		end
	end

	local height = humanoid.HipHeight + root.Size.Y / 2
	model:PivotTo(CFrame.new(spawnCf.Position + Vector3.new(0, height + 0.1, 0)) * spawnCf.Rotation)

	CollectionService:AddTag(model, AIM_ASSIST_TAG)
	CollectionService:AddTag(model, NON_STATIC_TAG)
	model.Parent = parentFolder
	pcall(function()
		root:SetNetworkOwner(nil)
	end)

	if archetype.IsBoss and isWaveAlien then
		coreShared:SetAttribute("BossActive", true)
		coreShared:SetAttribute("BossName", archetype.DisplayName)
		coreShared:SetAttribute("BossHP", scaledHp)
		coreShared:SetAttribute("BossMaxHP", scaledHp)
	end

	if isWaveAlien then
		aliveCount += 1
	end
	task.spawn(runAlien, model, archetype, requiredLocation, isWaveAlien)
	return model
end

-- Expose BindableFunction so MissionAndSpaceshipService can spawn real animated guards in the Mothership
local spawnGuardFn = ServerStorage:FindFirstChild("SpawnSpaceshipGuard") :: BindableFunction?
if not spawnGuardFn then
	local bf = Instance.new("BindableFunction")
	bf.Name = "SpawnSpaceshipGuard"
	bf.Parent = ServerStorage
	spawnGuardFn = bf
end
(spawnGuardFn :: BindableFunction).OnInvoke = function(archetypeId: string, pos: Vector3, parentFolder: Instance, hpScale: number?): Model?
	local cf = CFrame.lookAt(pos, pos + Vector3.new(0, 0, 1))
	return createAlienInstance(archetypeId, cf, parentFolder, "Spaceship", false, hpScale)
end

local function pickArchetypeForWave(wave: number, indexInWave: number, totalInWave: number): string
	if wave % 4 == 0 and indexInWave == totalInWave then
		return "AlienOverlord"
	end
	if wave == 1 then
		return "AlienScout"
	elseif wave == 2 then
		return if indexInWave % 2 == 0 then "AlienStalker" else "AlienScout"
	else
		local roll = indexInWave % 5
		if roll == 0 then
			return "AlienBrute"
		elseif roll == 2 or roll == 4 then
			return "AlienStalker"
		end
		return "AlienScout"
	end
end

local function spawnWaveAlien(wave: number, indexInWave: number, totalInWave: number)
	local archetypeId = pickArchetypeForWave(wave, indexInWave, totalInWave)
	local points = spawnPoints:GetChildren()
	if #points == 0 then
		return
	end

	local spawnCf: CFrame
	if wave == 1 and indexInWave == 1 then
		-- Spawn Wave 1's very first AlienScout directly ahead on Grand Avenue in clear view of CityDeploySpawn!
		local ground = findGroundPosition(Vector3.new(352, 2, 276))
		spawnCf = CFrame.lookAt(ground, Vector3.new(352, ground.Y, 322))
	else
		local point = points[math.random(1, #points)] :: BasePart
		local offset = Vector3.new(math.random(-4, 4), 0, math.random(-4, 4))
		local ground = findGroundPosition(point.Position + offset)
		spawnCf = CFrame.new(ground) * point.CFrame.Rotation
	end

	local hpScale = 1 + math.max(0, wave - 1) * 0.12
	local model = createAlienInstance(archetypeId, spawnCf, aliveFolder :: Folder, "City", true, hpScale)
	if model and wave == 1 and indexInWave == 1 then
		model:SetAttribute("TutorialTarget", true)
	end
end

--------------------------------------------------------------------------------
-- Wave Loop (Runs Only When Defenders Are Deployed in Leo's City)
--------------------------------------------------------------------------------

local function anyCityDefenderReady(): boolean
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Location") == "City" and player:GetAttribute("PlayingIntro") ~= true then
			local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if humanoid and humanoid.Health > 0 then
				return true
			end
		end
	end
	return false
end

local function countdown(phase: string, wave: number, seconds: number)
	for remaining = seconds, 1, -1 do
		while not anyCityDefenderReady() do
			setState("Waiting", wave - 1, 0, 0)
			task.wait(0.5)
		end
		setState(phase, wave, 0, remaining)
		task.wait(1)
	end
end

task.spawn(function()
	setState("Waiting", 0, 0, 0)
	coreShared:SetAttribute("BossActive", false)

	while not anyCityDefenderReady() do
		task.wait(0.4)
	end
	countdown("Intermission", 1, WAVES.FirstWaveDelay)

	local wave = 0
	while true do
		while not anyCityDefenderReady() do
			setState("Waiting", wave, 0, 0)
			task.wait(0.5)
		end

		wave += 1
		local total = WAVES.BaseCount + (wave - 1) * WAVES.ExtraPerWave
		remainingInWave = total
		setState("Wave", wave, total, 0)

		local spawned = 0
		while spawned < total do
			if not anyCityDefenderReady() then
				task.wait(0.5)
				continue
			end
			if aliveCount < WAVES.MaxAlive then
				spawned += 1
				spawnWaveAlien(wave, spawned, total)
				task.wait(WAVES.SpawnInterval)
			else
				task.wait(0.4)
			end
		end

		while remainingInWave > 0 do
			task.wait(0.4)
		end

		coreShared:SetAttribute("BossActive", false)

		-- Reward every active City Defender for clearing the wave!
		local waveCoins = 65 + wave * 25
		local waveXp = 55 + wave * 20
		for _, player in Players:GetPlayers() do
			if player:GetAttribute("Location") == "City" then
				local profile = PlayerProfile.get(player)
				if profile and wave > profile.HighestWave then
					profile.HighestWave = wave
					PlayerProfile.markDirty(player)
				end
				PlayerProfile.awardRewards(player, waveCoins, waveXp, string.format("WAVE %d CLEARED!", wave), nil)
			end
		end

		countdown("Intermission", wave + 1, WAVES.BreakBetweenWaves)
	end
end)

--!strict
-- Focused, tactical Zombie Shelter Defense loop on Grand Avenue.
-- Spawns 5 distinct 3D R15 Zombie types (WalkerZombie, RunnerZombie, ArmoredZombie, ToxicZombie, MutantBoss)
-- with ZERO overhead text labels (only a clean unnamed HP pill once damaged),
-- sieges the upgradable 3D Shelter Barricade across Grand Avenue, and awards Stage Clear jackpots.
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
local ShelterState = require(script.Parent.ShelterState)

local DEFAULTS = Config.AlienDefaults
local AIM_ASSIST_TAG = "Target"
local NON_STATIC_TAG = "NonStatic"

local coreShared = ReplicatedStorage:WaitForChild("Core")
local templates = ServerStorage:WaitForChild("ZombieTemplates")
local coreWorld = Workspace:WaitForChild("Core")
local spawnPoints = coreWorld:WaitForChild("AlienSpawns")

local aliveFolder = Workspace:FindFirstChild("Aliens") :: Folder?
if not aliveFolder then
	local f = Instance.new("Folder")
	f.Name = "Aliens"
	f.Parent = Workspace
	aliveFolder = f
end

local aliveCount = 0

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.FilterDescendantsInstances = { aliveFolder :: Instance }

local sightParams = RaycastParams.new()
sightParams.FilterType = Enum.RaycastFilterType.Exclude

-- Blaster hit attribution + first-shot tutorial completion
local blasterEvents = ServerScriptService:WaitForChild("Blaster"):WaitForChild("Events")
local taggedEvent = blasterEvents:WaitForChild("Tagged") :: BindableEvent

taggedEvent.Event:Connect(function(shooter: Player, taggedHumanoid: Humanoid, _damage: number)
	local model = taggedHumanoid.Parent
	if model and model:IsA("Model") then
		model:SetAttribute("LastDamagerUserId", shooter.UserId)
	end
	local profile = PlayerProfile.get(shooter)
	if profile and profile.TutorialStep < 2 then
		profile.TutorialStep = 2
		PlayerProfile.markDirty(shooter)
		PlayerProfile.syncAttributesAndClient(shooter)
	end
end)

local function setStageAttributes(phase: string, stage: number, left: number, total: number)
	coreShared:SetAttribute("Phase", phase)
	coreShared:SetAttribute("Stage", stage)
	coreShared:SetAttribute("AliensLeft", left)
	coreShared:SetAttribute("AliensTotal", total)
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

local function getActiveCityPlayers(): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		if (p:GetAttribute("Location") or "Hangar") == "City" then
			local c = p.Character
			local h = c and c:FindFirstChildOfClass("Humanoid")
			if h and h.Health > 0 then
				table.insert(list, p)
			end
		end
	end
	return list
end

local function findNearestPlayer(position: Vector3): Target?
	local best: Target? = nil
	local bestDistance = DEFAULTS.AggroRange
	for _, player in Players:GetPlayers() do
		if (player:GetAttribute("Location") or "Hangar") ~= "City" then
			continue
		end
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if character and humanoid and root and humanoid.Health > 0 then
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
	sightParams.FilterDescendantsInstances = { aliveFolder :: Instance, target.character, coreWorld }
	local origin = fromPart.Position + Vector3.new(0, 1.5, 0)
	local result = Workspace:Raycast(origin, target.root.Position - origin, sightParams)
	return result == nil
end

local function findGroundPosition(position: Vector3): Vector3
	local result = Workspace:Raycast(position + Vector3.new(0, 12, 0), Vector3.new(0, -30, 0), groundParams)
	return if result then result.Position else position
end

local function playZombieDeathBurst(position: Vector3, archetype: Config.ZombieArchetype)
	local burstColor = if archetype.IsBoss
		then Color3.fromRGB(255, 118, 68)
		elseif archetype.AcidSplash then Color3.fromRGB(108, 255, 84)
		else Color3.fromRGB(168, 232, 96)

	local popPart = Instance.new("Part")
	popPart.Name = "ZombieDeathPop"
	popPart.Shape = Enum.PartType.Ball
	popPart.Material = Enum.Material.Neon
	popPart.Color = burstColor
	popPart.Size = Vector3.new(1.2, 1.2, 1.2)
	popPart.Position = position + Vector3.new(0, 1.2, 0)
	popPart.Anchored = true
	popPart.CanCollide = false
	popPart.CanQuery = false
	popPart.CanTouch = false
	popPart.Transparency = 0.18
	CollectionService:AddTag(popPart, "RayExclude")
	popPart.Parent = Workspace

	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(burstColor, Color3.fromRGB(255, 255, 255))
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, if archetype.IsBoss then 0.95 else 0.5),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Lifetime = NumberRange.new(0.35, 0.65)
	sparks.Speed = NumberRange.new(12, if archetype.IsBoss then 28 else 18)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Acceleration = Vector3.new(0, -24, 0)
	sparks.Rate = 0
	sparks.Parent = popPart
	sparks:Emit(if archetype.IsBoss then 32 else 16)

	local targetRadius = if archetype.IsBoss then 11 else 5.5
	TweenService:Create(
		popPart,
		TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.new(targetRadius, targetRadius, targetRadius), Transparency = 1 }
	):Play()

	task.delay(0.75, function()
		popPart:Destroy()
	end)

	-- Toxic Hazmat Zombie leaves a brief glowing green acid puddle on the asphalt!
	if archetype.AcidSplash then
		local ground = findGroundPosition(position)
		local puddle = Instance.new("Part")
		puddle.Name = "ToxicAcidPuddle"
		puddle.Shape = Enum.PartType.Cylinder
		puddle.Material = Enum.Material.Neon
		puddle.Color = Color3.fromRGB(96, 250, 78)
		puddle.Transparency = 0.35
		puddle.Size = Vector3.new(0.16, 8.0, 8.0)
		puddle.CFrame = CFrame.new(ground + Vector3.new(0, 0.08, 0)) * CFrame.Angles(0, 0, math.rad(90))
		puddle.Anchored = true
		puddle.CanCollide = false
		puddle.CanQuery = false
		puddle.CanTouch = false
		CollectionService:AddTag(puddle, "RayExclude")
		puddle.Parent = Workspace

		task.spawn(function()
			for _ = 1, 5 do
				task.wait(0.55)
				if not puddle.Parent then
					break
				end
				for _, p in getActiveCityPlayers() do
					local c = p.Character
					local h = c and c:FindFirstChildOfClass("Humanoid")
					local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
					if h and r and h.Health > 0 then
						local flat = Vector3.new(r.Position.X - ground.X, 0, r.Position.Z - ground.Z).Magnitude
						if flat <= 4.2 then
							h:TakeDamage(6)
						end
					end
				end
			end
			if puddle.Parent then
				TweenService:Create(puddle, TweenInfo.new(0.35), { Transparency = 1 }):Play()
				task.delay(0.4, function()
					puddle:Destroy()
				end)
			end
		end)
	end
end

-- Clean, ZERO-TEXT health bar pill (hidden until damaged — never shows "Alien Scout" or any floating name text!)
local function attachZombieHealthBar(model: Model, archetype: Config.ZombieArchetype, humanoid: Humanoid)
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff

	local head = (model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart")) :: BasePart?
	if not head then
		return
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "ZombieHealthBar"
	bb.Adornee = head
	bb.Size = if archetype.IsBoss then UDim2.fromOffset(108, 12) else UDim2.fromOffset(64, 9)
	bb.StudsOffset = Vector3.new(0, if archetype.IsBoss then 3.4 else 2.1, 0)
	bb.MaxDistance = if archetype.IsBoss then 200 else 120
	bb.AlwaysOnTop = false
	bb.Enabled = archetype.IsBoss
	bb.Parent = model

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(20, 26, 36)
	bg.Parent = bb
	local bgCorner = Instance.new("UICorner")
	bgCorner.CornerRadius = UDim.new(1, 0)
	bgCorner.Parent = bg
	local bgStroke = Instance.new("UIStroke")
	bgStroke.Color = Color3.fromRGB(10, 14, 20)
	bgStroke.Thickness = 1.5
	bgStroke.Parent = bg

	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = if archetype.IsBoss then Color3.fromRGB(255, 196, 58) else Color3.fromRGB(244, 88, 88)
	fill.Parent = bg
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = fill

	humanoid.HealthChanged:Connect(function(hp: number)
		local ratio = math.clamp(hp / math.max(1, humanoid.MaxHealth), 0, 1)
		if ratio < 0.999 and hp > 0 then
			bb.Enabled = true
		end
		fill.Size = UDim2.fromScale(ratio, 1)
		if archetype.IsBoss then
			coreShared:SetAttribute("BossHP", math.max(0, math.floor(hp + 0.5)))
		end
	end)
end

local function performBossShockwave(root: BasePart, humanoid: Humanoid)
	local ring = Instance.new("Part")
	ring.Name = "MutantShockwave"
	ring.Shape = Enum.PartType.Cylinder
	ring.Material = Enum.Material.Neon
	ring.Color = Color3.fromRGB(255, 106, 68)
	ring.Size = Vector3.new(0.35, 3, 3)
	ring.CFrame = CFrame.new(root.Position - Vector3.new(0, 2.4, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.Transparency = 0.25
	CollectionService:AddTag(ring, "RayExclude")
	ring.Parent = Workspace

	local radius = 18
	TweenService:Create(
		ring,
		TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.new(0.35, radius * 2, radius * 2), Transparency = 0.78 }
	):Play()

	task.wait(0.72)
	if humanoid.Health > 0 then
		for _, player in getActiveCityPlayers() do
			local pChar = player.Character
			local pHum = pChar and pChar:FindFirstChildOfClass("Humanoid")
			local pRoot = pChar and pChar:FindFirstChild("HumanoidRootPart") :: BasePart?
			if pHum and pRoot and pHum.Health > 0 then
				local delta = pRoot.Position - root.Position
				local flat = Vector3.new(delta.X, 0, delta.Z).Magnitude
				if flat <= radius and math.abs(delta.Y) <= 3.6 then
					pHum:TakeDamage(16)
				end
			end
		end
	end
	task.delay(0.15, function()
		ring:Destroy()
	end)
end

local function spawnWaveZombie(archetypeId: string, stageNum: number, spawnIndex: number, spawnPoint: BasePart, isTutorialSlow: boolean, onKilled: () -> ())
	local archetype = Config.Zombies[archetypeId] or Config.Zombies.WalkerZombie
	local template = templates:FindFirstChild(archetype.Id) or templates:FindFirstChild("WalkerZombie")
	if not template then
		onKilled()
		return
	end

	local model = template:Clone()
	model.Name = archetype.Id
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart

	local hpScale = 1 + math.max(0, stageNum - 1) * 0.14
	local maxHp = math.floor(archetype.MaxHealth * hpScale + 0.5)
	humanoid.MaxHealth = maxHp
	humanoid.Health = maxHp
	local baseSpd = if stageNum == 1 then math.min(archetype.WalkSpeed, 7.4) else archetype.WalkSpeed
	humanoid.WalkSpeed = if isTutorialSlow then 4.2 else baseSpd

	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CollisionGroup = "Aliens"
		end
	end

	CollectionService:AddTag(model, AIM_ASSIST_TAG)
	CollectionService:AddTag(model, NON_STATIC_TAG)
	if isTutorialSlow then
		model:SetAttribute("TutorialTarget", true)
	end

	local groundPos = findGroundPosition(spawnPoint.Position)
	model:PivotTo(CFrame.lookAt(groundPos + Vector3.new(0, 3.0, 0), Vector3.new(352, groundPos.Y + 3.0, 312)))
	model.Parent = aliveFolder
	aliveCount += 1

	if archetype.IsBoss then
		coreShared:SetAttribute("BossActive", true)
		coreShared:SetAttribute("BossName", archetype.DisplayName)
		coreShared:SetAttribute("BossMaxHP", maxHp)
		coreShared:SetAttribute("BossHP", maxHp)
	end

	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	attachZombieHealthBar(model, archetype, humanoid)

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
		if speed > 0.5 then
			if not walkTrack.IsPlaying then
				walkTrack:Play(0.2)
			end
			walkTrack:AdjustSpeed(math.clamp(speed / 10.5, 0.5, 1.65))
		elseif walkTrack.IsPlaying then
			walkTrack:Stop(0.2)
		end
	end)

	local flash = Instance.new("Highlight")
	flash.FillColor = Color3.new(1, 1, 1)
	flash.FillTransparency = 0.42
	flash.OutlineColor = Color3.fromRGB(255, 120, 100)
	flash.OutlineTransparency = 0.35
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
		if model:GetAttribute("TutorialTarget") == true then
			model:SetAttribute("TutorialTarget", false)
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
			task.delay(0.42, function()
				if hitTrack.IsPlaying then
					hitTrack:Stop(0.15)
				end
			end)
		end
	end)

	local handledDeath = false
	local function finalizeDeath(awardLoot: boolean)
		if handledDeath then
			return
		end
		handledDeath = true
		aliveCount = math.max(0, aliveCount - 1)
		CollectionService:RemoveTag(model, AIM_ASSIST_TAG)
		if archetype.IsBoss then
			coreShared:SetAttribute("BossActive", false)
		end
		local hb = model:FindFirstChild("ZombieHealthBar")
		if hb then
			hb:Destroy()
		end
		if flash.Parent then
			flash:Destroy()
		end

		if awardLoot and root.Parent then
			local deathPos = root.Position
			root.Anchored = true
			for _, part in model:GetDescendants() do
				if part:IsA("BasePart") then
					part.CanCollide = false
					part.CanQuery = false
				end
			end
			local killerId = tonumber(model:GetAttribute("LastDamagerUserId"))
			local killer = if killerId then Players:GetPlayerByUserId(killerId) else nil
			if killer and killer.Parent then
				PlayerProfile.awardRewards(killer, archetype.Coins, archetype.XP, true)
			else
				for _, p in getActiveCityPlayers() do
					PlayerProfile.awardRewards(p, archetype.Coins, archetype.XP, true)
				end
			end

			if deathTrack then
				deathTrack:Play(0.08)
			end
			task.delay(0.38, function()
				playZombieDeathBurst(deathPos, archetype)
			end)
			task.delay(1.5, function()
				if model.Parent then
					model:Destroy()
				end
			end)
		else
			if model.Parent then
				model:Destroy()
			end
		end

		onKilled()
	end

	humanoid.Died:Connect(function()
		finalizeDeath(true)
	end)
	model.AncestryChanged:Connect(function()
		if not model:IsDescendantOf(Workspace) then
			finalizeDeath(false)
		end
	end)

	-- Spread slot along the 30-stud Shelter Barricade so zombies form an awesome siege front instead of stacking at one point!
	local siegeSlotX = 340 + ((spawnIndex * 7) % 25)

	-- AI chase, barricade siege, & attack thread
	task.spawn(function()
		local lastAttack = 0
		local lastShockwave = os.clock()
		local path = PathfindingService:CreatePath({
			AgentRadius = 2,
			AgentHeight = 5,
			AgentCanJump = true,
		})

		while humanoid.Health > 0 and model.Parent do
			local now = os.clock()

			-- Apply Cryo Grenade / Shock Grid slow smoothly
			local slowUntil = tonumber(model:GetAttribute("SlowUntil")) or 0
			local slowMult = if now < slowUntil then (tonumber(model:GetAttribute("SlowMult")) or 0.5) else 1.0
			local desiredSpd = (if model:GetAttribute("TutorialTarget") == true then 4.2 else baseSpd) * slowMult
			if math.abs(humanoid.WalkSpeed - desiredSpd) > 0.1 then
				humanoid.WalkSpeed = desiredSpd
			end

			local target = findNearestPlayer(root.Position)
			if not target then
				humanoid:MoveTo(root.Position)
				task.wait(0.35)
				continue
			end

			local distToPlayer = (target.root.Position - root.Position).Magnitude

			-- Stage 1 Interactive Onboarding Pause: hold first Walker Zombie safely 22 studs north of the barricade until first shot!
			if model:GetAttribute("TutorialTarget") == true and (root.Position.Z >= 277 or distToPlayer <= 34) then
				humanoid:MoveTo(root.Position)
				local flatTarget = Vector3.new(target.root.Position.X, root.Position.Y, target.root.Position.Z)
				if (flatTarget - root.Position).Magnitude > 0.1 then
					root.CFrame = CFrame.lookAt(root.Position, flatTarget)
				end
				task.wait(0.2)
				continue
			end

			-- If Shelter Barricade is standing (HP > 0) AND the target defender is behind the barricade (Z >= 298.5),
			-- zombies march to the Barricade Line and bash the wall until it breaches!
			local defenderInsideShelter = (target.root.Position.Z >= 298.5)
			local wallIntact = not ShelterState.isBreached()

			if wallIntact and defenderInsideShelter and root.Position.Z < ShelterState.BARRICADE_Z + 0.5 then
				local wallSpot = Vector3.new(siegeSlotX, root.Position.Y, ShelterState.ATTACK_STOP_Z)
				local distToWall = Vector3.new(wallSpot.X - root.Position.X, 0, wallSpot.Z - root.Position.Z).Magnitude

				if root.Position.Z >= ShelterState.ATTACK_STOP_Z - 1.6 and distToWall <= 4.5 then
					humanoid:MoveTo(root.Position)
					local lookSouth = Vector3.new(root.Position.X, root.Position.Y, ShelterState.BARRICADE_Z + 4)
					root.CFrame = CFrame.lookAt(root.Position, lookSouth)
					if now - lastAttack >= archetype.AttackCooldown then
						lastAttack = now
						attacking = true
						if attackTrack then
							attackTrack:Play(0.08)
						end
						task.wait(archetype.AttackWindup)
						if humanoid.Health > 0 and not ShelterState.isBreached() then
							ShelterState.damageWall(
								archetype.WallDamage,
								Vector3.new(root.Position.X, 2.3, ShelterState.BARRICADE_Z - 0.6)
							)
						end
						attacking = false
					end
					task.wait(0.15)
				else
					humanoid:MoveTo(wallSpot)
					task.wait(0.25)
				end
				continue
			end

			if archetype.IsBoss and distToPlayer <= 20 and now - lastShockwave >= 7.5 then
				lastShockwave = now
				humanoid:MoveTo(root.Position)
				performBossShockwave(root, humanoid)
				continue
			end

			if distToPlayer <= archetype.AttackRange then
				humanoid:MoveTo(root.Position)
				local flatTarget = Vector3.new(target.root.Position.X, root.Position.Y, target.root.Position.Z)
				if (flatTarget - root.Position).Magnitude > 0.1 then
					root.CFrame = CFrame.lookAt(root.Position, flatTarget)
				end
				if now - lastAttack >= archetype.AttackCooldown then
					lastAttack = now
					attacking = true
					if attackTrack then
						attackTrack:Play(0.08)
					end
					task.wait(archetype.AttackWindup)
					if humanoid.Health > 0 and target.humanoid.Health > 0 then
						if (target.root.Position - root.Position).Magnitude <= archetype.AttackHitRange then
							target.humanoid:TakeDamage(archetype.AttackDamage)
						end
					end
					attacking = false
				end
				task.wait(0.15)
			elseif distToPlayer <= DEFAULTS.DirectChaseRange or hasLineOfSight(root, target) then
				humanoid:MoveTo(target.root.Position)
				task.wait(0.25)
			else
				local ok = pcall(function()
					path:ComputeAsync(root.Position, target.root.Position)
				end)
				if ok and path.Status == Enum.PathStatus.Success then
					local waypoints = path:GetWaypoints()
					local nextWp = waypoints[2] or waypoints[1]
					if nextWp then
						if nextWp.Action == Enum.PathWaypointAction.Jump then
							humanoid.Jump = true
						end
						humanoid:MoveTo(nextWp.Position)
					end
				else
					humanoid:MoveTo(target.root.Position)
				end
				task.wait(DEFAULTS.RepathInterval)
			end
		end
	end)
end

-- Escalating Zombie Archetype Mix across Stages 1..10+
local function chooseZombieArchetype(stage: number, index: number, total: number, hasBoss: boolean): string
	if hasBoss and index == total then
		return "MutantBoss"
	end
	if stage == 1 then
		return "WalkerZombie"
	elseif stage == 2 then
		return if index % 2 == 0 then "RunnerZombie" else "WalkerZombie"
	elseif stage == 3 then
		if index % 4 == 0 then
			return "ArmoredZombie"
		elseif index % 2 == 0 then
			return "RunnerZombie"
		end
		return "WalkerZombie"
	else
		if index % 5 == 0 then
			return "ArmoredZombie"
		elseif index % 3 == 0 then
			return "ToxicZombie"
		elseif index % 2 == 0 then
			return "RunnerZombie"
		end
		return "WalkerZombie"
	end
end

-- Main Stage Loop
task.spawn(function()
	local spawns = {}
	for _, child in spawnPoints:GetChildren() do
		if child:IsA("BasePart") then
			table.insert(spawns, child)
		end
	end

	setStageAttributes("WaitingInHangar", 1, 0, 0)

	while true do
		local cityPlayers = getActiveCityPlayers()
		if #cityPlayers == 0 then
			for _, child in (aliveFolder :: Folder):GetChildren() do
				child:Destroy()
			end
			aliveCount = 0
			coreShared:SetAttribute("BossActive", false)
			setStageAttributes("WaitingInHangar", 1, 0, 0)
			task.wait(0.25)
			continue
		end

		local activeStage = 1
		local needsTutorialSlow = false
		for _, p in cityPlayers do
			local prof = PlayerProfile.get(p)
			if prof then
				if prof.CurrentStage > activeStage then
					activeStage = prof.CurrentStage
				end
				if prof.TutorialStep < 2 then
					needsTutorialSlow = true
				end
			end
		end

		local stageDef = Config.getStageDefinition(activeStage)
		local remaining = stageDef.TotalZombies
		local spawned = 0
		setStageAttributes("Fighting", activeStage, remaining, stageDef.TotalZombies)

		task.wait(0.9)

		while remaining > 0 do
			if #getActiveCityPlayers() == 0 then
				break
			end
			if spawned < stageDef.TotalZombies and aliveCount < stageDef.MaxAlive then
				if needsTutorialSlow and activeStage == 1 and spawned >= 1 then
					local stillTutorial = false
					for _, p in getActiveCityPlayers() do
						local prof = PlayerProfile.get(p)
						if prof and prof.TutorialStep < 2 then
							stillTutorial = true
							break
						end
					end
					if stillTutorial then
						task.wait(0.25)
						continue
					else
						needsTutorialSlow = false
					end
				end
				spawned += 1
				local sp = spawns[((spawned - 1) % math.max(1, #spawns)) + 1]
				local archId = chooseZombieArchetype(activeStage, spawned, stageDef.TotalZombies, stageDef.HasBoss)
				local slowFirst = (needsTutorialSlow and activeStage == 1 and spawned == 1)
				spawnWaveZombie(archId, activeStage, spawned, sp, slowFirst, function()
					remaining = math.max(0, remaining - 1)
					setStageAttributes("Fighting", activeStage, remaining, stageDef.TotalZombies)
				end)
				task.wait(if activeStage == 1 then 1.3 else 0.95)
			else
				task.wait(0.2)
			end
		end

		local survivors = getActiveCityPlayers()
		if remaining == 0 and #survivors > 0 then
			setStageAttributes("StageCleared", activeStage, 0, stageDef.TotalZombies)
			ShelterState.restoreBetweenStages()

			for _, p in survivors do
				local prof = PlayerProfile.get(p)
				if prof then
					if activeStage > prof.HighestStage then
						prof.HighestStage = activeStage
					end
					local earnedCash, earnedXP = PlayerProfile.awardRewards(p, stageDef.ClearBonusCash, stageDef.ClearBonusXP, true)
					Remotes.StageResult:FireClient(p, {
						Victory = true,
						Stage = activeStage,
						BonusCash = earnedCash,
						BonusXP = earnedXP,
					})
				end
			end

			local waitStart = os.clock()
			while os.clock() - waitStart < 7.0 do
				local curPlayers = getActiveCityPlayers()
				if #curPlayers == 0 then
					break
				end
				local someoneAdvanced = false
				for _, p in curPlayers do
					local prof = PlayerProfile.get(p)
					if prof and prof.CurrentStage > activeStage then
						someoneAdvanced = true
						break
					end
				end
				if someoneAdvanced then
					break
				end
				task.wait(0.2)
			end

			for _, p in getActiveCityPlayers() do
				local prof = PlayerProfile.get(p)
				if prof and prof.CurrentStage <= activeStage then
					prof.CurrentStage = activeStage + 1
					PlayerProfile.markDirty(p)
					PlayerProfile.syncAttributesAndClient(p)
				end
			end
		end
	end
end)

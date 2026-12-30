--!strict
-- 360° Alien Crystal Defense Wave & AI Engine in Leo's Leo's Plaza Plaza (284, 1.76, 198):
--   - Escalates attack directions by Stage: North (Stages 1-2) -> North/West/East (Stages 3-4) -> All 4 Sides 360° (Stages 5+)
--   - Crystal-Stealing AI: Aliens attack their side's Perimeter Wall -> breach -> enter the Ground-Floor Crystal Reactor Vault ->
--     physically grab a glowing 3D Power Crystal (+ tall crimson warning beam) -> sprint back outward to escape (66 studs)!
--   - Killing a fleeing Alien Thief recovers the Power Crystal straight back to the Vault ("CRYSTAL SAVED! +$40")!
--   - Server-validated 2.0x / 2.2x Headshot HitFeedback events + 6-second 49 R$ Second Chance -> 5-Stage Boss Checkpoints!
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Core.Config)
local Remotes = require(ReplicatedStorage.Core.Remotes)
local PlayerProfile = require(script.Parent.PlayerProfile)
local ShelterState = require(script.Parent.ShelterState)

local DEFAULTS = Config.AlienDefaults
local BASE_X = Config.Fortress.CenterX
local BASE_Z = Config.Fortress.CenterZ
local GROUND_Y = Config.Fortress.GroundY
local VAULT_POS = Vector3.new(BASE_X, GROUND_Y, BASE_Z)

local AIM_ASSIST_TAG = "Target"
local NON_STATIC_TAG = "NonStatic"

local coreShared = ReplicatedStorage:WaitForChild("Core")
local templates = ServerStorage:WaitForChild("ZombieTemplates")
local coreWorld = Workspace:WaitForChild("Core")
local spawnFoldersRoot = coreWorld:WaitForChild("AlienSpawns")
local hangarSpawn = coreWorld:WaitForChild("HangarStage"):WaitForChild("HangarSpawn") :: BasePart

local aliveFolder = Workspace:FindFirstChild("Aliens") :: Folder?
if not aliveFolder then
	local f = Instance.new("Folder")
	f.Name = "Aliens"
	f.Parent = Workspace
	aliveFolder = f
end

local aliveCount = 0
local wipePending = false
local wipeSecondChanceBought = false
local wipeForceSkip = false

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.FilterDescendantsInstances = { aliveFolder :: Instance }

-- Blaster hit attribution + Headshot feedback + First-shot tutorial completion
local blasterEvents = ServerScriptService:WaitForChild("Blaster"):WaitForChild("Events")
local taggedEvent = blasterEvents:WaitForChild("Tagged") :: BindableEvent

local lastFeedbackAt: { [Player]: number } = {}
local pendingShotDmg: { [Player]: number } = {}
local pendingShotHS: { [Player]: boolean } = {}

taggedEvent.Event:Connect(function(shooter: Player, taggedHumanoid: Humanoid, dealtDamage: any, isHeadshot: any, hitPos: any)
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

	local dmgNum = tonumber(dealtDamage) or 22
	local hsBool = (isHeadshot == true)
	local killed = (taggedHumanoid.Health <= 0)
	local worldPos = if typeof(hitPos) == "Vector3" then hitPos else Vector3.new(BASE_X, GROUND_Y + 3, BASE_Z)

	-- Coalesce multi-pellet shotgun hits within the same frame so UI stays crisp
	pendingShotDmg[shooter] = (pendingShotDmg[shooter] or 0) + dmgNum
	if hsBool then
		pendingShotHS[shooter] = true
	end

	local now = os.clock()
	if (now - (lastFeedbackAt[shooter] or 0)) >= 0.04 or killed then
		lastFeedbackAt[shooter] = now
		local sendDmg = pendingShotDmg[shooter] or dmgNum
		local sendHS = pendingShotHS[shooter] == true
		pendingShotDmg[shooter] = 0
		pendingShotHS[shooter] = false
		Remotes.HitFeedback:FireClient(shooter, sendDmg, sendHS, killed, worldPos)
	end
end)

Players.PlayerRemoving:Connect(function(p: Player)
	lastFeedbackAt[p] = nil
	pendingShotDmg[p] = nil
	pendingShotHS[p] = nil
end)

local function getCityPlayers(includeDowned: boolean): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		if (p:GetAttribute("Location") or "Hangar") == "City" then
			local c = p.Character
			local h = c and c:FindFirstChildOfClass("Humanoid")
			if h and h.Health > 0 then
				if includeDowned or p:GetAttribute("IsDowned") ~= true then
					table.insert(list, p)
				end
			end
		end
	end
	return list
end

-- Register 49 R$ Second Chance redemption callback with PlayerProfile
PlayerProfile.setSecondChanceHandler(function(buyer: Player): boolean
	if not wipePending then
		return false
	end
	wipeSecondChanceBought = true
	ShelterState.secondChanceRestore()

	-- Heal & revive all defenders in City and push nearby aliens back!
	for _, p in Players:GetPlayers() do
		if (p:GetAttribute("Location") or "Hangar") == "City" then
			p:SetAttribute("IsDowned", false)
			local c = p.Character
			local h = c and c:FindFirstChildOfClass("Humanoid")
			if c and h and h.Health > 0 then
				local prompt = c:FindFirstChild("TeammateRevivePrompt", true)
				if prompt then
					prompt:Destroy()
				end
				local ring = c:FindFirstChild("DownedReviveRing")
				if ring then
					ring:Destroy()
				end
				h.Health = h.MaxHealth
				PlayerProfile.applyCharacterLoadout(p)
			end
			Remotes.WipePrompt:FireClient(p, { Closed = true })
			Remotes.Toast:FireClient(p, buyer.DisplayName .. " ACTIVATED SECOND CHANCE! CRYSTALS & WALLS RESTORED!", "Gold")
		end
	end

	-- Knock back all nearby aliens from the Crystal Vault!
	for _, al in (aliveFolder :: Folder):GetChildren() do
		if al:IsA("Model") then
			local r = al:FindFirstChild("HumanoidRootPart") :: BasePart?
			if r then
				local sock = tonumber(al:GetAttribute("CarriedCrystalSocket"))
				if sock and sock > 0 then
					al:SetAttribute("CarriedCrystalSocket", nil)
					local stolen = al:FindFirstChild("StolenPowerCrystal")
					if stolen then
						stolen:Destroy()
					end
					ShelterState.returnCrystal(sock)
				end
				local delta = Vector3.new(r.Position.X - BASE_X, 0, r.Position.Z - BASE_Z)
				local outUnit = if delta.Magnitude > 0.5 then delta.Unit else Vector3.new(0, 0, -1)
				if delta.Magnitude < 38 then
					al:PivotTo(CFrame.lookAt(VAULT_POS + outUnit * 40 + Vector3.new(0, 3, 0), VAULT_POS + Vector3.new(0, 3, 0)))
				end
			end
		end
	end

	return true
end)

Remotes.StageAction.OnServerEvent:Connect(function(_player: Player, action: any)
	if action == "GiveUpSecondChance" and wipePending then
		wipeForceSkip = true
	end
end)

local function setStageAttributes(phase: string, stage: number, left: number, total: number, dirTag: string?)
	coreShared:SetAttribute("Phase", phase)
	coreShared:SetAttribute("Stage", stage)
	coreShared:SetAttribute("AliensLeft", left)
	coreShared:SetAttribute("AliensTotal", total)
	if dirTag then
		coreShared:SetAttribute("DirectionTag", dirTag)
	end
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

local function findNearestStandingPlayer(position: Vector3, maxRange: number): Target?
	local best: Target? = nil
	local bestDistance = maxRange
	for _, player in getCityPlayers(false) do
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

local function findGroundPosition(position: Vector3): Vector3
	local result = Workspace:Raycast(position + Vector3.new(0, 14, 0), Vector3.new(0, -34, 0), groundParams)
	return if result then result.Position else position
end

-- Telegraphed, dodgeable Alien Plasma Bolt fired by Venom Spitters / Overlord Boss toward rooftop defenders!
local function fireAlienPlasmaBolt(fromPos: Vector3, targetRoot: BasePart, damage: number, boltColor: Color3)
	local startPos = fromPos + Vector3.new(0, 2.2, 0)
	local aimPos = targetRoot.Position + Vector3.new(0, 0.5, 0)
	local delta = aimPos - startPos
	if delta.Magnitude < 4 or delta.Magnitude > 95 then
		return
	end
	local dir = delta.Unit

	local orb = Instance.new("Part")
	orb.Name = "AlienPlasmaOrb"
	orb.Shape = Enum.PartType.Ball
	orb.Material = Enum.Material.Neon
	orb.Color = boltColor
	orb.Size = Vector3.new(1.15, 1.15, 1.15)
	orb.Position = startPos
	orb.Anchored = true
	orb.CanCollide = false
	orb.CanQuery = false
	orb.CanTouch = false
	CollectionService:AddTag(orb, "RayExclude")
	orb.Parent = Workspace

	task.spawn(function()
		local speed = 38 -- intentionally readable so kids on the rooftop can strafe & dodge!
		local traveled = 0
		local pos = startPos
		while traveled < 98 and orb.Parent do
			local dt = RunService.Heartbeat:Wait()
			local step = speed * dt
			pos += dir * step
			traveled += step
			orb.Position = pos

			for _, p in getCityPlayers(false) do
				local c = p.Character
				local h = c and c:FindFirstChildOfClass("Humanoid")
				local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
				if h and r and h.Health > 0 and (r.Position - pos).Magnitude <= 3.0 then
					h:TakeDamage(damage)
					orb:Destroy()
					return
				end
			end
			if pos.Y <= GROUND_Y then
				break
			end
		end
		if orb.Parent then
			orb:Destroy()
		end
	end)
end

local function playAlienDeathBurst(position: Vector3, archetype: Config.ZombieArchetype)
	local burstColor = if archetype.IsBoss
		then Color3.fromRGB(255, 96, 128)
		elseif archetype.AcidSplash then Color3.fromRGB(126, 255, 84)
		else Color3.fromRGB(84, 226, 255)

	local popPart = Instance.new("Part")
	popPart.Name = "AlienDeathPop"
	popPart.Shape = Enum.PartType.Ball
	popPart.Material = Enum.Material.Neon
	popPart.Color = burstColor
	popPart.Size = Vector3.new(1.3, 1.3, 1.3)
	popPart.Position = position + Vector3.new(0, 1.3, 0)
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
		NumberSequenceKeypoint.new(0, if archetype.IsBoss then 1.0 else 0.52),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Lifetime = NumberRange.new(0.35, 0.65)
	sparks.Speed = NumberRange.new(12, if archetype.IsBoss then 28 else 18)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Acceleration = Vector3.new(0, -24, 0)
	sparks.Rate = 0
	sparks.Parent = popPart
	sparks:Emit(if archetype.IsBoss then 34 else 18)

	local targetRadius = if archetype.IsBoss then 11.5 else 5.8
	TweenService:Create(
		popPart,
		TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.new(targetRadius, targetRadius, targetRadius), Transparency = 1 }
	):Play()
	task.delay(0.75, function()
		popPart:Destroy()
	end)

	if archetype.AcidSplash then
		local ground = findGroundPosition(position)
		local puddle = Instance.new("Part")
		puddle.Name = "VenomAcidPuddle"
		puddle.Shape = Enum.PartType.Cylinder
		puddle.Material = Enum.Material.Neon
		puddle.Color = Color3.fromRGB(118, 255, 78)
		puddle.Transparency = 0.38
		puddle.Size = Vector3.new(0.16, 7.8, 7.8)
		puddle.CFrame = CFrame.new(ground + Vector3.new(0, 0.08, 0)) * CFrame.Angles(0, 0, math.rad(90))
		puddle.Anchored = true
		puddle.CanCollide = false
		puddle.CanQuery = false
		puddle.CanTouch = false
		CollectionService:AddTag(puddle, "RayExclude")
		puddle.Parent = Workspace

		task.spawn(function()
			for _ = 1, 4 do
				task.wait(0.55)
				if not puddle.Parent then
					break
				end
				for _, p in getCityPlayers(false) do
					local c = p.Character
					local h = c and c:FindFirstChildOfClass("Humanoid")
					local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
					if h and r and h.Health > 0 and math.abs(r.Position.Y - ground.Y) <= 3.5 then
						local flat = Vector3.new(r.Position.X - ground.X, 0, r.Position.Z - ground.Z).Magnitude
						if flat <= 4.0 then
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

-- Clean ZERO-TEXT health bar pill (hidden until damaged or carrying a stolen crystal)
local function attachAlienHealthBar(model: Model, archetype: Config.ZombieArchetype, humanoid: Humanoid)
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff

	local head = (model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart")) :: BasePart?
	if not head then
		return
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "ZombieHealthBar"
	bb.Adornee = head
	bb.Size = if archetype.IsBoss then UDim2.fromOffset(112, 12) else UDim2.fromOffset(66, 9)
	bb.StudsOffset = Vector3.new(0, if archetype.IsBoss then 3.8 else 2.3, 0)
	bb.MaxDistance = if archetype.IsBoss then 210 else 135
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
	fill.Name = "Fill"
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

local function spawnWaveAlien(
	archetypeId: string,
	stageNum: number,
	spawnIndex: number,
	spawnPoint: BasePart,
	attackDir: Config.AttackDirection,
	isTutorialSlow: boolean,
	onRemoved: () -> ()
)
	local archetype = Config.Zombies[archetypeId] or Config.Zombies.WalkerZombie
	local template = templates:FindFirstChild(archetype.Id) or templates:FindFirstChild("WalkerZombie")
	if not template then
		onRemoved()
		return
	end

	local model = template:Clone()
	model.Name = archetype.Id
	model:SetAttribute("AttackDirection", attackDir)
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart

	local hpScale = 1 + math.max(0, stageNum - 1) * 0.14
	local maxHp = math.floor(archetype.MaxHealth * hpScale + 0.5)
	humanoid.MaxHealth = maxHp
	humanoid.Health = maxHp
	local baseSpd = if stageNum == 1 then math.min(archetype.WalkSpeed, 7.6) else archetype.WalkSpeed
	humanoid.WalkSpeed = if isTutorialSlow then 4.4 else baseSpd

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
	local escapeOrigin = Vector3.new(groundPos.X, GROUND_Y, groundPos.Z)
	model:PivotTo(CFrame.lookAt(groundPos + Vector3.new(0, 3.1, 0), Vector3.new(BASE_X, groundPos.Y + 3.1, BASE_Z)))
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
	flash.OutlineColor = Color3.fromRGB(118, 236, 255)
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

	local handledRemoval = false
	local function finalizeRemoval(awardLoot: boolean, crystalEscaped: boolean)
		if handledRemoval then
			return
		end
		handledRemoval = true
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

		-- Handle carried Power Crystal on death vs escape!
		local carriedSock = tonumber(model:GetAttribute("CarriedCrystalSocket"))
		if carriedSock and carriedSock > 0 then
			model:SetAttribute("CarriedCrystalSocket", nil)
			if crystalEscaped then
				local left = ShelterState.loseCrystalEscaped(carriedSock)
				for _, p in getCityPlayers(true) do
					Remotes.Toast:FireClient(p, string.format("CRYSTAL STOLEN! %d CRYSTALS LEFT!", left), "Red")
				end
			else
				ShelterState.returnCrystal(carriedSock)
				for _, p in getCityPlayers(true) do
					Remotes.Toast:FireClient(p, "POWER CRYSTAL SAVED! +$40 BONUS!", "Green")
					PlayerProfile.awardRewards(p, 40, 20, true)
				end
			end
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
				for _, p in getCityPlayers(true) do
					PlayerProfile.awardRewards(p, archetype.Coins, archetype.XP, true)
				end
			end

			if deathTrack then
				deathTrack:Play(0.08)
			end
			task.delay(0.36, function()
				playAlienDeathBurst(deathPos, archetype)
			end)
			task.delay(1.4, function()
				if model.Parent then
					model:Destroy()
				end
			end)
		else
			if model.Parent then
				model:Destroy()
			end
		end

		onRemoved()
	end

	humanoid.Died:Connect(function()
		finalizeRemoval(true, false)
	end)
	model.AncestryChanged:Connect(function()
		if not model:IsDescendantOf(Workspace) then
			finalizeRemoval(false, false)
		end
	end)

	-- Crystal-Stealing & Perimeter Wall Siege AI Thread
	task.spawn(function()
		local lastAttack = 0
		local lastRanged = os.clock() - math.random() * 2.0

		while humanoid.Health > 0 and model.Parent do
			if wipePending then
				humanoid:MoveTo(root.Position)
				task.wait(0.25)
				continue
			end

			local now = os.clock()
			local carriedSocket = tonumber(model:GetAttribute("CarriedCrystalSocket"))
			local isCarrying = (carriedSocket ~= nil and carriedSocket > 0)

			local _, _, thiefTetherMult = Config.getCoreBonuses(ShelterState.getLevels().CoreLevel)
			local slowUntil = tonumber(model:GetAttribute("SlowUntil")) or 0
			local slowMult = if now < slowUntil then (tonumber(model:GetAttribute("SlowMult")) or 0.5) else 1.0
			local rawSpd = if isCarrying
				then (archetype.ThiefCarrySpeed * thiefTetherMult)
				elseif model:GetAttribute("TutorialTarget") == true then 4.4
				else baseSpd
			local desiredSpd = rawSpd * slowMult
			if math.abs(humanoid.WalkSpeed - desiredSpd) > 0.1 then
				humanoid.WalkSpeed = desiredSpd
			end

			local flatFromVault = Vector3.new(root.Position.X - BASE_X, 0, root.Position.Z - BASE_Z)
			local distFromVault = flatFromVault.Magnitude

			-- Stage 1 Interactive Onboarding Pause: hold first Alien Drone cleanly north of the North Wall until first shot!
			if model:GetAttribute("TutorialTarget") == true and distFromVault <= 44 then
				humanoid:MoveTo(root.Position)
				root.CFrame = CFrame.lookAt(root.Position, Vector3.new(BASE_X, root.Position.Y, BASE_Z))
				task.wait(0.2)
				continue
			end

			-- STATE 1: ESCAPING WITH A STOLEN 3D POWER CRYSTAL!
			if isCarrying then
				if distFromVault >= Config.Fortress.CrystalEscapeRadius then
					finalizeRemoval(false, true)
					return
				end
				local escapeDir = if flatFromVault.Magnitude > 1.0 then flatFromVault.Unit else (escapeOrigin - VAULT_POS).Unit
				local escapeGoal = VAULT_POS + escapeDir * (Config.Fortress.CrystalEscapeRadius + 10)
				humanoid:MoveTo(escapeGoal)
				task.wait(0.22)
				continue
			end

			-- Optional telegraphed ranged plasma shot from Spitters / Overlord Boss toward rooftop defenders
			if archetype.RangedDamage > 0 and (now - lastRanged) >= archetype.RangedCooldown and distFromVault <= 58 then
				local roofTarget = findNearestStandingPlayer(root.Position, 68)
				if roofTarget then
					lastRanged = now
					local boltCol = if archetype.IsBoss then Color3.fromRGB(255, 78, 128) else Color3.fromRGB(132, 255, 74)
					fireAlienPlasmaBolt(root.Position, roofTarget.root, archetype.RangedDamage, boltCol)
				end
			end

			-- Quick melee check ONLY if a defender came down to ground level right next to this alien
			local groundDefender = findNearestStandingPlayer(root.Position, 9.5)
			if groundDefender and math.abs(groundDefender.root.Position.Y - root.Position.Y) <= 3.8 then
				local dPlayer = (groundDefender.root.Position - root.Position).Magnitude
				if dPlayer <= archetype.AttackRange then
					humanoid:MoveTo(root.Position)
					local lookP = Vector3.new(groundDefender.root.Position.X, root.Position.Y, groundDefender.root.Position.Z)
					if (lookP - root.Position).Magnitude > 0.1 then
						root.CFrame = CFrame.lookAt(root.Position, lookP)
					end
					if now - lastAttack >= archetype.AttackCooldown then
						lastAttack = now
						attacking = true
						if attackTrack then
							attackTrack:Play(0.08)
						end
						task.wait(archetype.AttackWindup)
						if humanoid.Health > 0 and groundDefender.humanoid.Health > 0 then
							if (groundDefender.root.Position - root.Position).Magnitude <= archetype.AttackHitRange then
								groundDefender.humanoid:TakeDamage(archetype.AttackDamage)
							end
						end
						attacking = false
					end
					task.wait(0.15)
					continue
				end
			end

			-- STATE 2: SIEGE OUR DIRECTION'S PERIMETER WALL WHILE INTACT!
			if not ShelterState.isSideBreached(attackDir) and distFromVault >= (Config.Fortress.WallHalfSpan - 1.5) then
				local wallStandPos, wallHitPos = ShelterState.getWallAttackSpot(attackDir, spawnIndex)
				local distToSlot = Vector3.new(wallStandPos.X - root.Position.X, 0, wallStandPos.Z - root.Position.Z).Magnitude

				if distToSlot <= 4.2 then
					humanoid:MoveTo(root.Position)
					root.CFrame = CFrame.lookAt(root.Position, Vector3.new(BASE_X, root.Position.Y, BASE_Z))
					if now - lastAttack >= archetype.AttackCooldown then
						lastAttack = now
						attacking = true
						if attackTrack then
							attackTrack:Play(0.08)
						end
						task.wait(archetype.AttackWindup)
						if humanoid.Health > 0 and not ShelterState.isSideBreached(attackDir) then
							ShelterState.damageSideWall(attackDir, archetype.WallDamage, wallHitPos)
						end
						attacking = false
					end
					task.wait(0.15)
				else
					humanoid:MoveTo(wallStandPos)
					task.wait(0.24)
				end
				continue
			end

			-- STATE 3: WALL BREACHED — STORM THE CENTRAL CRYSTAL REACTOR VAULT & STEAL A POWER CRYSTAL!
			local availCrystal = ShelterState.getAvailableVaultCrystal()
			if availCrystal ~= nil and archetype.CanStealCrystal then
				if distFromVault <= Config.Fortress.VaultGrabRadius then
					if ShelterState.stealCrystal(availCrystal, model) then
						model:SetAttribute("CarriedCrystalSocket", availCrystal)
						local hb = model:FindFirstChild("ZombieHealthBar") :: BillboardGui?
						if hb then
							hb.Enabled = true
						end
						for _, p in getCityPlayers(true) do
							Remotes.Toast:FireClient(p, string.format("%s GRABBED A POWER CRYSTAL! SHOOT IT!", string.upper(archetype.DisplayName)), "Red")
						end
					end
					task.wait(0.1)
				else
					humanoid:MoveTo(VAULT_POS)
					task.wait(0.22)
				end
			else
				-- All remaining crystals are already being carried by other thieves: escort or attack nearest defender!
				local nearTarget = findNearestStandingPlayer(root.Position, DEFAULTS.AggroRange)
				if nearTarget then
					humanoid:MoveTo(Vector3.new(nearTarget.root.Position.X, GROUND_Y, nearTarget.root.Position.Z))
				else
					humanoid:MoveTo(VAULT_POS)
				end
				task.wait(0.3)
			end
		end
	end)
end

local function chooseAlienArchetype(stage: number, index: number, total: number, hasBoss: boolean): string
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
		elseif index % 4 == 0 then
			return "ToxicZombie"
		elseif index % 2 == 0 then
			return "RunnerZombie"
		end
		return "WalkerZombie"
	end
end

local function clearAllAliens()
	for _, child in (aliveFolder :: Folder):GetChildren() do
		child:Destroy()
	end
	aliveCount = 0
	coreShared:SetAttribute("BossActive", false)
end

local function runWipeSecondChanceSequence(activeStage: number, reasonText: string): boolean
	wipePending = true
	wipeSecondChanceBought = false
	wipeForceSkip = false

	local cityAll = getCityPlayers(true)
	local topHighest = 0
	for _, p in cityAll do
		local prof = PlayerProfile.get(p)
		if prof and prof.HighestStage > topHighest then
			topHighest = prof.HighestStage
		end
	end
	local checkpoint = Config.getCheckpointForHighestStage(topHighest)

	for sec = 6, 1, -1 do
		if wipeSecondChanceBought or wipeForceSkip or #getCityPlayers(true) == 0 then
			break
		end
		for _, p in getCityPlayers(true) do
			Remotes.WipePrompt:FireClient(p, {
				Closed = false,
				Stage = activeStage,
				Checkpoint = checkpoint,
				Seconds = sec,
				Reason = reasonText,
			})
		end
		local tStart = os.clock()
		while os.clock() - tStart < 1.0 do
			if wipeSecondChanceBought or wipeForceSkip then
				break
			end
			task.wait(0.1)
		end
	end

	local saved = wipeSecondChanceBought
	wipePending = false
	wipeSecondChanceBought = false
	wipeForceSkip = false

	if saved then
		return true
	end

	-- Return squad cleanly to 3D Squad Command Lobby at their unlocked 5-Stage Boss Checkpoint (keeping 100% Cash & Gear!)
	clearAllAliens()
	for _, p in getCityPlayers(true) do
		Remotes.WipePrompt:FireClient(p, { Closed = true })
		p:SetAttribute("IsDowned", false)
		p:SetAttribute("Location", "Hangar")
		local cp = PlayerProfile.resetRunToCheckpoint(p)
		local c = p.Character
		local h = c and c:FindFirstChildOfClass("Humanoid")
		if c and h and h.Health > 0 then
			local pr = c:FindFirstChild("TeammateRevivePrompt", true)
			if pr then
				pr:Destroy()
			end
			local rg = c:FindFirstChild("DownedReviveRing")
			if rg then
				rg:Destroy()
			end
			h.Health = h.MaxHealth
			c:PivotTo(hangarSpawn.CFrame + Vector3.new((p.UserId % 4 - 1.5) * 3.0, 3.2, 0))
		end
		PlayerProfile.applyCharacterLoadout(p)
		Remotes.Toast:FireClient(p, string.format("CHECKPOINT STAGE %d READY - ALL CASH & GEAR KEPT!", cp), "Gold")
	end
	ShelterState.resetForNewRun()
	return false
end

-- Main Stage & 360° Wave Loop
task.spawn(function()
	local spawnsByDir: { [string]: { BasePart } } = {
		North = {},
		South = {},
		West = {},
		East = {},
	}
	for dirName in spawnsByDir do
		local sub = spawnFoldersRoot:FindFirstChild(dirName)
		if sub then
			for _, ch in sub:GetChildren() do
				if ch:IsA("BasePart") then
					table.insert(spawnsByDir[dirName], ch)
				end
			end
		end
	end

	setStageAttributes("WaitingInHangar", 1, 0, 0, "NORTH APPROACH")

	while true do
		local cityAll = getCityPlayers(true)
		if #cityAll == 0 then
			clearAllAliens()
			setStageAttributes("WaitingInHangar", 1, 0, 0, "NORTH APPROACH")
			task.wait(0.25)
			continue
		end

		local activeStage = 1
		local needsTutorialSlow = false
		for _, p in cityAll do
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
		local activeDirs = Config.getStageDirections(activeStage)
		local remaining = stageDef.TotalZombies
		local spawned = 0
		setStageAttributes("Fighting", activeStage, remaining, stageDef.TotalZombies, stageDef.DirectionTag)

		if #activeDirs == 3 then
			for _, p in cityAll do
				Remotes.Toast:FireClient(p, string.format("STAGE %d: NORTH, EAST & WEST FLANKS!", activeStage), "Gold")
			end
		elseif #activeDirs == 4 then
			for _, p in cityAll do
				local msg = if stageDef.HasBoss
					then string.format("STAGE %d: 360 SIEGE + ALIEN OVERLORD BOSS!", activeStage)
					else string.format("STAGE %d: 360 SIEGE FROM ALL 4 SIDES!", activeStage)
				Remotes.Toast:FireClient(p, msg, "Red")
			end
		end

		task.wait(0.85)
		local abortedByWipe = false

		while remaining > 0 do
			local present = getCityPlayers(true)
			if #present == 0 then
				abortedByWipe = true
				break
			end

			-- Check Core Wipe: 0 Power Crystals left OR every City player is Downed!
			local standing = getCityPlayers(false)
			local crystalsLeft = ShelterState.getTotalRemainingCrystals()
			if crystalsLeft <= 0 or #standing == 0 then
				local reason = if crystalsLeft <= 0 then "ALL POWER CRYSTALS STOLEN!" else "ALL DEFENDERS DOWN!"
				local rescued = runWipeSecondChanceSequence(activeStage, reason)
				if not rescued then
					abortedByWipe = true
					break
				end
			end

			if spawned < stageDef.TotalZombies and aliveCount < stageDef.MaxAlive then
				if needsTutorialSlow and activeStage == 1 and spawned >= 1 then
					local stillTutorial = false
					for _, p in getCityPlayers(true) do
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
				local chosenDir = activeDirs[((spawned - 1) % #activeDirs) + 1]
				local dirList = spawnsByDir[chosenDir]
				local sp = dirList[((spawned - 1) % math.max(1, #dirList)) + 1]
				local archId = chooseAlienArchetype(activeStage, spawned, stageDef.TotalZombies, stageDef.HasBoss)
				local slowFirst = (needsTutorialSlow and activeStage == 1 and spawned == 1)

				if sp then
					spawnWaveAlien(archId, activeStage, spawned, sp, chosenDir, slowFirst, function()
						remaining = math.max(0, remaining - 1)
						setStageAttributes("Fighting", activeStage, remaining, stageDef.TotalZombies, stageDef.DirectionTag)
					end)
				else
					remaining = math.max(0, remaining - 1)
				end
				task.wait(if activeStage == 1 then 1.25 else 0.9)
			else
				task.wait(0.2)
			end
		end

		if abortedByWipe then
			task.wait(0.3)
			continue
		end

		local survivors = getCityPlayers(true)
		if remaining == 0 and #survivors > 0 then
			setStageAttributes("StageCleared", activeStage, 0, stageDef.TotalZombies, stageDef.DirectionTag)
			ShelterState.restoreBetweenStages()

			for _, p in survivors do
				-- Auto-revive any downed teammate on Stage Clear!
				if p:GetAttribute("IsDowned") == true then
					p:SetAttribute("IsDowned", false)
					local c = p.Character
					local h = c and c:FindFirstChildOfClass("Humanoid")
					if c and h and h.Health > 0 then
						local pr = c:FindFirstChild("TeammateRevivePrompt", true)
						if pr then
							pr:Destroy()
						end
						local rg = c:FindFirstChild("DownedReviveRing")
						if rg then
							rg:Destroy()
						end
						h.Health = math.max(h.Health, h.MaxHealth * 0.65)
						PlayerProfile.applyCharacterLoadout(p)
					end
				end

				local prof = PlayerProfile.get(p)
				if prof then
					local prevCP = Config.getCheckpointForHighestStage(prof.HighestStage)
					if activeStage > prof.HighestStage then
						prof.HighestStage = activeStage
					end
					local newCP = Config.getCheckpointForHighestStage(prof.HighestStage)
					local unlockedNewCP = (newCP > prevCP)
					local earnedCash, earnedXP = PlayerProfile.awardRewards(p, stageDef.ClearBonusCash, stageDef.ClearBonusXP, true)
					if unlockedNewCP then
						Remotes.Toast:FireClient(p, string.format("BOSS DEFEATED! CHECKPOINT STAGE %d UNLOCKED!", newCP), "Gold")
					end
					Remotes.StageResult:FireClient(p, {
						Victory = true,
						Stage = activeStage,
						BonusCash = earnedCash,
						BonusXP = earnedXP,
						NewCheckpoint = if unlockedNewCP then newCP else nil,
					})
				end
			end

			local waitStart = os.clock()
			while os.clock() - waitStart < 6.5 do
				local curPlayers = getCityPlayers(true)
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

			for _, p in getCityPlayers(true) do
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

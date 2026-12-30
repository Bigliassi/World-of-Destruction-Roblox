--!strict
-- 360° Alien Crystal Defense Horde & AI Engine in Leo's Plaza (284, 1.76, 198) — Core v5:
--   - 8 / 8 Physical Glowing Power Crystals in the Reactor Vault from Wave 1
--   - PAUSED INTERMISSION BETWEEN WAVES: Clearing a wave NEVER auto-starts the next wave! Players get unlimited
--     calm time to build their 106-Level Stronghold, buy Blasters/Shields/Grenades, and repair walls until they
--     explicitly press "START WAVE X >>" or activate the 3D Rooftop Wave Command Beacon!
--   - Escalating Horde Waves (8 -> 14 -> 21 -> 28 -> 36 -> 78+ Aliens) with compound HP & Wall-Damage scaling
--   - 3D Dimensional Warp Portal & Sky Drop-Beam Arrival VFX + 3D Spatial Arrival Sound (AudioPlayer -> Wire -> AudioEmitter)
--   - 5 Species Signature Attack Choreographies + Aegis Dome Ranged Damage Shielding
--   - Physical Ragdoll Knockback Collapse + 3D Alien Death Screech + Ground Core Overload Explosion VFX & 3D Boom Audio!
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Core.Config)
local Remotes = require(ReplicatedStorage.Core.Remotes)
local PlayerProfile = require(script.Parent.PlayerProfile)
local ShelterState = require(script.Parent.ShelterState)

pcall(function()
	SoundService.DefaultListenerLocation = Enum.ListenerLocation.Camera
end)

local DEFAULTS = Config.AlienDefaults
local BASE_X = Config.Fortress.CenterX
local BASE_Z = Config.Fortress.CenterZ
local GROUND_Y = Config.Fortress.GroundY
local DECK_Y = Config.Fortress.DeckY
local VAULT_POS = Vector3.new(BASE_X, GROUND_Y, BASE_Z)

local AIM_ASSIST_TAG = "Target"
local NON_STATIC_TAG = "NonStatic"

local R15_COLLIDE_LIMBS: { [string]: boolean } = {
	Head = true,
	UpperTorso = true,
	LowerTorso = true,
	LeftUpperArm = true,
	RightUpperArm = true,
	LeftLowerArm = true,
	RightLowerArm = true,
	LeftUpperLeg = true,
	RightUpperLeg = true,
	LeftLowerLeg = true,
	RightLowerLeg = true,
}

local coreShared = ReplicatedStorage:WaitForChild("Core")
local templates = ServerStorage:WaitForChild("ZombieTemplates")
local coreWorld = Workspace:WaitForChild("Core")
local spawnFoldersRoot = coreWorld:WaitForChild("AlienSpawns")
local shelterBase = coreWorld:WaitForChild("ShelterBase")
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
local manualNextWaveRequested = false
local manualNextWaveStarterName = ""

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.FilterDescendantsInstances = { aliveFolder :: Instance }

-- ============================================================================
-- 3D SPATIAL AUDIO HELPER (Modern AudioPlayer -> Wire -> AudioEmitter)
-- ============================================================================
local lastSpawnAudioAt = 0
local lastDeathAudioAt = 0

local function emit3DSpatialAudio(
	worldPos: Vector3,
	assetId: string,
	volume: number,
	playbackSpeed: number,
	maxDistance: number,
	cleanupAfter: number
)
	if assetId == "" then
		return
	end
	local host = Instance.new("Part")
	host.Name = "SpatialAudioNode"
	host.Size = Vector3.new(0.4, 0.4, 0.4)
	host.Position = worldPos
	host.Anchored = true
	host.CanCollide = false
	host.CanQuery = false
	host.CanTouch = false
	host.Transparency = 1
	CollectionService:AddTag(host, "RayExclude")
	host.Parent = Workspace

	local ap = Instance.new("AudioPlayer")
	ap.Asset = assetId
	ap.Volume = volume
	ap.PlaybackSpeed = playbackSpeed
	ap.Parent = host

	local ae = Instance.new("AudioEmitter")
	ae:SetDistanceAttenuation({
		[12] = 1.0,
		[math.max(25, math.floor(maxDistance * 0.42))] = 0.48,
		[maxDistance] = 0.0,
	})
	ae.Parent = host

	local wire = Instance.new("Wire")
	wire.SourceInstance = ap
	wire.TargetInstance = ae
	wire.Parent = host

	ap:Play()
	task.delay(cleanupAfter, function()
		if host.Parent then
			host:Destroy()
		end
	end)
end

-- Blaster hit attribution + Headshot feedback + Knockback origin tracking
local blasterEvents = ServerScriptService:WaitForChild("Blaster"):WaitForChild("Events")
local taggedEvent = blasterEvents:WaitForChild("Tagged") :: BindableEvent

local lastFeedbackAt: { [Player]: number } = {}
local pendingShotDmg: { [Player]: number } = {}
local pendingShotHS: { [Player]: boolean } = {}

taggedEvent.Event:Connect(function(shooter: Player, taggedHumanoid: Humanoid, dealtDamage: any, isHeadshot: any, hitPos: any)
	local model = taggedHumanoid.Parent
	local hsBool = (isHeadshot == true)
	if model and model:IsA("Model") then
		model:SetAttribute("LastDamagerUserId", shooter.UserId)
		model:SetAttribute("LastDamageHeadshot", hsBool)
		model:SetAttribute("LastBlastKill", false)
		local sChar = shooter.Character
		local sRoot = sChar and sChar:FindFirstChild("HumanoidRootPart") :: BasePart?
		if sRoot then
			model:SetAttribute("LastDamageOrigin", sRoot.Position)
		elseif typeof(hitPos) == "Vector3" then
			model:SetAttribute("LastDamageOrigin", hitPos)
		end
	end

	local profile = PlayerProfile.get(shooter)
	if profile and profile.TutorialStep < 2 then
		profile.TutorialStep = 2
		PlayerProfile.markDirty(shooter)
		PlayerProfile.syncAttributesAndClient(shooter)
	end

	local dmgNum = tonumber(dealtDamage) or 19
	local killed = (taggedHumanoid.Health <= 0)
	local worldPos = if typeof(hitPos) == "Vector3" then hitPos else Vector3.new(BASE_X, GROUND_Y + 3, BASE_Z)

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

local function damagePlayerWithFeedback(targetPlayer: Player, targetHum: Humanoid, damage: number, attackerPos: Vector3, kind: string)
	if targetHum.Health <= 0 then
		return
	end
	local finalDmg = damage
	if kind == "AcidGlob" or kind == "VoidBolt" or kind == "AcidSplash" then
		local lvls = ShelterState.getLevels()
		local rangedMult, _, _ = Config.getShieldBonuses(lvls.ShieldLevel, lvls.TechLevel)
		finalDmg = math.max(2, math.floor(damage * rangedMult + 0.5))
	end
	targetHum:TakeDamage(finalDmg)
	if targetPlayer.Parent then
		Remotes.PlayerDamaged:FireClient(targetPlayer, finalDmg, attackerPos, kind)
	end
end

-- Register 49 R$ Second Chance redemption callback with PlayerProfile
PlayerProfile.setSecondChanceHandler(function(buyer: Player): boolean
	if not wipePending then
		return false
	end
	wipeSecondChanceBought = true
	ShelterState.secondChanceRestore()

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

local function requestManualNextWave(starter: Player)
	if (starter:GetAttribute("Location") or "Hangar") ~= "City" then
		return
	end
	if tostring(coreShared:GetAttribute("Phase") or "") == "StageCleared" then
		manualNextWaveStarterName = starter.DisplayName
		manualNextWaveRequested = true
	end
end

Remotes.StageAction.OnServerEvent:Connect(function(player: Player, action: any)
	if action == "GiveUpSecondChance" and wipePending then
		wipeForceSkip = true
	elseif action == "StartNextWave" or action == "NextStage" then
		requestManualNextWave(player)
	end
end)

-- Hook physical 3D Rooftop Wave Command Beacon ProximityPrompt!
local function findWaveBeaconPrompt(): ProximityPrompt?
	local beacon = shelterBase:FindFirstChild("RooftopWaveBeacon")
	local pr = beacon and beacon:FindFirstChild("StartNextWavePrompt", true)
	if pr and pr:IsA("ProximityPrompt") then
		return pr
	end
	return nil
end

do
	local pr = findWaveBeaconPrompt()
	if pr then
		pr.Triggered:Connect(function(triggerPlayer: Player)
			requestManualNextWave(triggerPlayer)
		end)
	end
end

local function setWaveBeaconReady(ready: boolean, nextWaveNum: number)
	local pr = findWaveBeaconPrompt()
	if pr then
		pr.ActionText = string.format("Start Wave %d", nextWaveNum)
		pr.Enabled = ready
	end
	local beacon = shelterBase:FindFirstChild("RooftopWaveBeacon")
	local orb = beacon and beacon:FindFirstChild("BeaconCoreOrb") :: BasePart?
	if orb then
		orb.Color = if ready then Color3.fromRGB(112, 252, 96) else Color3.fromRGB(92, 118, 148)
		orb.Transparency = if ready then 0.04 else 0.45
	end
end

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

local function getSpeciesColor(archetype: Config.ZombieArchetype): Color3
	if archetype.IsBoss then
		return Color3.fromRGB(255, 76, 122)
	elseif archetype.AcidSplash then
		return Color3.fromRGB(118, 255, 78)
	elseif archetype.Id == "RunnerZombie" then
		return Color3.fromRGB(255, 134, 62)
	elseif archetype.Id == "ArmoredZombie" then
		return Color3.fromRGB(255, 192, 64)
	end
	return Color3.fromRGB(76, 228, 255)
end

-- ============================================================================
-- 3D ALIEN ARRIVAL WARP PORTAL + UFO SKY DROP-BEAM VFX & 3D SPATIAL AUDIO!
-- ============================================================================
local function playAlienSpawnPortalVFX(groundPos: Vector3, archetype: Config.ZombieArchetype, model: Model, spawnIdx: number)
	local accent = getSpeciesColor(archetype)
	local ringEndDiam = if archetype.IsBoss then 15.5 else 7.8
	local beamHeight = if archetype.IsBoss then 38.0 else 24.0
	local beamRadius = if archetype.IsBoss then 4.6 else 2.2

	-- 1. Ground Dimensional Rift Ring
	local riftRing = Instance.new("Part")
	riftRing.Name = "AlienWarpPortalRing"
	riftRing.Shape = Enum.PartType.Cylinder
	riftRing.Material = Enum.Material.Neon
	riftRing.Color = accent
	riftRing.Size = Vector3.new(0.24, 1.4, 1.4)
	riftRing.CFrame = CFrame.new(groundPos + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0, math.rad(90))
	riftRing.Anchored = true
	riftRing.CanCollide = false
	riftRing.CanQuery = false
	riftRing.CanTouch = false
	riftRing.Transparency = 0.08
	CollectionService:AddTag(riftRing, "RayExclude")
	riftRing.Parent = Workspace

	local portalSparks = Instance.new("ParticleEmitter")
	portalSparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	portalSparks.Color = ColorSequence.new(accent, Color3.new(1, 1, 1))
	portalSparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, if archetype.IsBoss then 1.0 else 0.52),
		NumberSequenceKeypoint.new(1, 0),
	})
	portalSparks.Lifetime = NumberRange.new(0.35, 0.68)
	portalSparks.Speed = NumberRange.new(12, if archetype.IsBoss then 28 else 18)
	portalSparks.SpreadAngle = Vector2.new(38, 38)
	portalSparks.EmissionDirection = Enum.NormalId.Right
	portalSparks.Rate = 0
	portalSparks.Parent = riftRing
	portalSparks:Emit(if archetype.IsBoss then 36 else 18)

	TweenService:Create(riftRing, TweenInfo.new(0.68, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.14, ringEndDiam, ringEndDiam),
		Transparency = 1,
	}):Play()

	-- 2. Vertical Orbital UFO Teleport Drop-Beam
	local dropBeam = Instance.new("Part")
	dropBeam.Name = "AlienOrbitalDropBeam"
	dropBeam.Shape = Enum.PartType.Cylinder
	dropBeam.Material = Enum.Material.Neon
	dropBeam.Color = accent
	dropBeam.Size = Vector3.new(beamHeight, beamRadius, beamRadius)
	dropBeam.CFrame = CFrame.new(groundPos + Vector3.new(0, beamHeight * 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90))
	dropBeam.Anchored = true
	dropBeam.CanCollide = false
	dropBeam.CanQuery = false
	dropBeam.CanTouch = false
	dropBeam.Transparency = 0.30
	CollectionService:AddTag(dropBeam, "RayExclude")
	dropBeam.Parent = Workspace

	TweenService:Create(dropBeam, TweenInfo.new(0.58, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(beamHeight, 0.25, 0.25),
		Transparency = 1,
	}):Play()

	-- 3. Materialization Hologram Shimmer on the Alien Rig
	local spawnHl = Instance.new("Highlight")
	spawnHl.Name = "SpawnWarpShimmer"
	spawnHl.FillColor = accent
	spawnHl.FillTransparency = 0.18
	spawnHl.OutlineColor = Color3.new(1, 1, 1)
	spawnHl.OutlineTransparency = 0.05
	spawnHl.DepthMode = Enum.HighlightDepthMode.Occluded
	spawnHl.Parent = model
	TweenService:Create(spawnHl, TweenInfo.new(0.52, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		FillTransparency = 1,
		OutlineTransparency = 1,
	}):Play()

	task.delay(0.72, function()
		if riftRing.Parent then
			riftRing:Destroy()
		end
		if dropBeam.Parent then
			dropBeam:Destroy()
		end
		if spawnHl.Parent then
			spawnHl:Destroy()
		end
	end)

	-- 4. Verified 3D Spatial Warp Arrival Sound!
	local now = os.clock()
	if archetype.IsBoss then
		emit3DSpatialAudio(groundPos + Vector3.new(0, 3, 0), Config.Audio.BossSpawnRoar, 2.5, 1.0, 260, 6.5)
	elseif now - lastSpawnAudioAt >= 0.22 then
		lastSpawnAudioAt = now
		local soundId = if spawnIdx % 2 == 0 then Config.Audio.AlienSpawnAlt else Config.Audio.AlienSpawnPortal
		local pitch = 0.94 + ((spawnIdx % 5) * 0.05)
		emit3DSpatialAudio(groundPos + Vector3.new(0, 2.2, 0), soundId, 1.35, pitch, 195, 2.4)
	end
end

-- ============================================================================
-- 3D ALIEN SIGNATURE ATTACK VFX & CHOREOGRAPHY
-- ============================================================================
local function spawnClawSlashArc(slashCF: CFrame, rollDeg: number, arcColor: Color3, span: number)
	local slash = Instance.new("Part")
	slash.Name = "AlienClawSlashArc"
	slash.Size = Vector3.new(span * 0.45, 0.22, 0.65)
	slash.Material = Enum.Material.Neon
	slash.Color = arcColor
	slash.Transparency = 0.08
	slash.Anchored = true
	slash.CanCollide = false
	slash.CanQuery = false
	slash.CanTouch = false
	slash.CFrame = slashCF * CFrame.Angles(0, 0, math.rad(rollDeg))
	CollectionService:AddTag(slash, "RayExclude")
	slash.Parent = Workspace

	TweenService:Create(slash, TweenInfo.new(0.20, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(span, 0.08, 1.35),
		CFrame = slash.CFrame * CFrame.new(0, 0, -0.85),
		Transparency = 1,
	}):Play()
	task.delay(0.23, function()
		slash:Destroy()
	end)
end

local function spawnGroundShockRing(centerPos: Vector3, startDiam: number, endDiam: number, ringColor: Color3, duration: number)
	local gPos = findGroundPosition(centerPos)
	local ring = Instance.new("Part")
	ring.Name = "AlienSeismicRing"
	ring.Shape = Enum.PartType.Cylinder
	ring.Material = Enum.Material.Neon
	ring.Color = ringColor
	ring.Size = Vector3.new(0.22, startDiam, startDiam)
	ring.CFrame = CFrame.new(gPos + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.Transparency = 0.18
	CollectionService:AddTag(ring, "RayExclude")
	ring.Parent = Workspace

	TweenService:Create(ring, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.10, endDiam, endDiam),
		Transparency = 1,
	}):Play()
	task.delay(duration + 0.05, function()
		ring:Destroy()
	end)
end

local function pulseAlienAttackGlow(model: Model, glowColor: Color3, duration: number)
	local hl = Instance.new("Highlight")
	hl.Name = "AttackTelegraphGlow"
	hl.FillColor = glowColor
	hl.FillTransparency = 0.48
	hl.OutlineColor = Color3.new(1, 1, 1)
	hl.OutlineTransparency = 0.15
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.Parent = model
	TweenService:Create(hl, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		FillTransparency = 1,
		OutlineTransparency = 1,
	}):Play()
	task.delay(duration + 0.04, function()
		if hl.Parent then
			hl:Destroy()
		end
	end)
end

local function fireVenomAcidGlob(
	spitterModel: Model,
	spitterHum: Humanoid,
	fromRoot: BasePart,
	targetPos: Vector3,
	damage: number,
	wallDirToHit: Config.AttackDirection?
)
	local boltColor = Color3.fromRGB(124, 255, 72)
	local jawAnchor = (spitterModel:FindFirstChild("AlienSculptedHead", true) or spitterModel:FindFirstChild("Head") or fromRoot) :: BasePart

	pulseAlienAttackGlow(spitterModel, boltColor, 0.42)
	local chargeOrb = Instance.new("Part")
	chargeOrb.Name = "VenomChargeOrb"
	chargeOrb.Shape = Enum.PartType.Ball
	chargeOrb.Material = Enum.Material.Neon
	chargeOrb.Color = boltColor
	chargeOrb.Size = Vector3.new(0.45, 0.45, 0.45)
	chargeOrb.Anchored = true
	chargeOrb.CanCollide = false
	chargeOrb.CanQuery = false
	chargeOrb.CanTouch = false
	CollectionService:AddTag(chargeOrb, "RayExclude")
	chargeOrb.Position = jawAnchor.Position + fromRoot.CFrame.LookVector * 1.15
	chargeOrb.Parent = Workspace

	TweenService:Create(chargeOrb, TweenInfo.new(0.40, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Size = Vector3.new(1.35, 1.35, 1.35),
	}):Play()

	task.wait(0.40)
	if not spitterModel.Parent or spitterHum.Health <= 0 then
		chargeOrb:Destroy()
		return
	end

	local startPos = jawAnchor.Position + fromRoot.CFrame.LookVector * 1.2
	chargeOrb.Position = startPos

	if fromRoot.Parent and not fromRoot.Anchored then
		fromRoot.CFrame = fromRoot.CFrame * CFrame.new(0, 0, 0.35)
	end

	local trailParticles = Instance.new("ParticleEmitter")
	trailParticles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	trailParticles.Color = ColorSequence.new(boltColor, Color3.fromRGB(210, 255, 150))
	trailParticles.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.38),
		NumberSequenceKeypoint.new(1, 0),
	})
	trailParticles.Lifetime = NumberRange.new(0.18, 0.32)
	trailParticles.Speed = NumberRange.new(1, 3)
	trailParticles.Rate = 36
	trailParticles.Parent = chargeOrb

	task.spawn(function()
		local dist = math.clamp((targetPos - startPos).Magnitude, 6, 92)
		local flightTime = math.clamp(dist / 36.0, 0.32, 2.2)
		local arcHeight = math.clamp(dist * 0.14, 2.2, 8.5)
		local elapsed = 0
		local hitDone = false

		while elapsed < flightTime and chargeOrb.Parent do
			local dt = RunService.Heartbeat:Wait()
			elapsed += dt
			local alpha = math.clamp(elapsed / flightTime, 0, 1)
			local lerped = startPos:Lerp(targetPos, alpha)
			local parabolaY = 4 * arcHeight * alpha * (1 - alpha)
			local pos = lerped + Vector3.new(0, parabolaY, 0)
			chargeOrb.Position = pos

			for _, p in getCityPlayers(false) do
				local c = p.Character
				local h = c and c:FindFirstChildOfClass("Humanoid")
				local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
				if h and r and h.Health > 0 and (r.Position - pos).Magnitude <= 3.3 then
					damagePlayerWithFeedback(p, h, damage, startPos, "AcidGlob")
					hitDone = true
					break
				end
			end
			if hitDone then
				break
			end
		end

		local impactPos = chargeOrb.Position
		if not hitDone and wallDirToHit and not ShelterState.isSideBreached(wallDirToHit) then
			ShelterState.damageSideWall(wallDirToHit, math.max(8, math.floor(damage * 1.15)), impactPos, false)
		elseif not hitDone then
			for _, p in getCityPlayers(false) do
				local c = p.Character
				local h = c and c:FindFirstChildOfClass("Humanoid")
				local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
				if h and r and h.Health > 0 and (r.Position - impactPos).Magnitude <= 3.8 then
					damagePlayerWithFeedback(p, h, math.max(5, math.floor(damage * 0.75)), startPos, "AcidSplash")
				end
			end
		end

		trailParticles.Enabled = false
		TweenService:Create(chargeOrb, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(5.2, 1.2, 5.2),
			Transparency = 1,
		}):Play()
		task.delay(0.28, function()
			if chargeOrb.Parent then
				chargeOrb:Destroy()
			end
		end)
	end)
end

local function fireOverlordVoidVolley(bossModel: Model, bossHum: Humanoid, fromRoot: BasePart, targetRoot: BasePart, damage: number)
	local voidColor = Color3.fromRGB(255, 68, 128)
	local coreColor = Color3.fromRGB(255, 212, 92)
	pulseAlienAttackGlow(bossModel, voidColor, 0.56)

	local chargePos = fromRoot.Position + Vector3.new(0, 4.4, 0)
	local singularity = Instance.new("Part")
	singularity.Name = "OverlordVoidCharge"
	singularity.Shape = Enum.PartType.Ball
	singularity.Material = Enum.Material.Neon
	singularity.Color = coreColor
	singularity.Size = Vector3.new(0.7, 0.7, 0.7)
	singularity.Position = chargePos
	singularity.Anchored = true
	singularity.CanCollide = false
	singularity.CanQuery = false
	singularity.CanTouch = false
	CollectionService:AddTag(singularity, "RayExclude")
	singularity.Parent = Workspace

	TweenService:Create(singularity, TweenInfo.new(0.52, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Size = Vector3.new(2.4, 2.4, 2.4),
		Color = voidColor,
	}):Play()

	task.wait(0.54)
	if not bossModel.Parent or bossHum.Health <= 0 then
		singularity:Destroy()
		return
	end

	local launchOrigin = fromRoot.Position + Vector3.new(0, 3.8, 0)
	local aimPos = targetRoot.Position + Vector3.new(0, 0.6, 0)
	singularity:Destroy()

	local baseDelta = aimPos - launchOrigin
	if baseDelta.Magnitude < 4 or baseDelta.Magnitude > 98 then
		return
	end
	local baseCF = CFrame.lookAt(launchOrigin, aimPos)

	for _, yawDeg in { -13, 0, 13 } do
		local dir = (baseCF * CFrame.Angles(0, math.rad(yawDeg), 0)).LookVector
		local orb = Instance.new("Part")
		orb.Name = "OverlordVoidOrb"
		orb.Shape = Enum.PartType.Ball
		orb.Material = Enum.Material.Neon
		orb.Color = if yawDeg == 0 then coreColor else voidColor
		orb.Size = Vector3.new(1.35, 1.35, 1.35)
		orb.Position = launchOrigin
		orb.Anchored = true
		orb.CanCollide = false
		orb.CanQuery = false
		orb.CanTouch = false
		CollectionService:AddTag(orb, "RayExclude")
		orb.Parent = Workspace

		task.spawn(function()
			local speed = 36
			local traveled = 0
			local pos = launchOrigin
			while traveled < 100 and orb.Parent do
				local dt = RunService.Heartbeat:Wait()
				local step = speed * dt
				pos += dir * step
				traveled += step
				orb.Position = pos

				for _, p in getCityPlayers(false) do
					local c = p.Character
					local h = c and c:FindFirstChildOfClass("Humanoid")
					local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
					if h and r and h.Health > 0 and (r.Position - pos).Magnitude <= 3.1 then
						damagePlayerWithFeedback(p, h, damage, launchOrigin, "VoidBolt")
						orb:Destroy()
						return
					end
				end
				if pos.Y <= GROUND_Y then
					break
				end
			end
			if orb.Parent then
				TweenService:Create(orb, TweenInfo.new(0.16), { Size = Vector3.new(3.2, 3.2, 3.2), Transparency = 1 }):Play()
				task.delay(0.18, function()
					if orb.Parent then
						orb:Destroy()
					end
				end)
			end
		end)
	end
end

local function performAlienCloseAttack(
	model: Model,
	root: BasePart,
	humanoid: Humanoid,
	archetype: Config.ZombieArchetype,
	attackTrack: AnimationTrack?,
	targetPos: Vector3,
	onImpact: (impactPos: Vector3, isHeavySlam: boolean) -> ()
)
	local accent = getSpeciesColor(archetype)
	local flatLook = Vector3.new(targetPos.X, root.Position.Y, targetPos.Z)
	if (flatLook - root.Position).Magnitude > 0.15 then
		root.CFrame = CFrame.lookAt(root.Position, flatLook)
	end

	local isHeavy = (archetype.Id == "ArmoredZombie" or archetype.IsBoss)
	local isRaptor = (archetype.Id == "RunnerZombie")

	pulseAlienAttackGlow(model, accent, archetype.AttackWindup + 0.12)
	if attackTrack then
		attackTrack:Play(0.06, 1, if isRaptor then 1.35 else 1.05)
	end

	local originPos = root.Position
	local forwardFlat = root.CFrame.LookVector
	if isHeavy then
		spawnGroundShockRing(originPos + forwardFlat * 2.0, 2.0, if archetype.IsBoss then 13.5 else 8.5, accent, archetype.AttackWindup)
	elseif root.Parent and not root.Anchored then
		root.CFrame = root.CFrame * CFrame.new(0, 0, 0.32)
	end

	task.wait(archetype.AttackWindup)
	if not model.Parent or humanoid.Health <= 0 or not root.Parent then
		return
	end

	local lungeDist = if isRaptor then 2.8 elseif isHeavy then 0.9 else 1.55
	local currentLook = Vector3.new(targetPos.X - root.Position.X, 0, targetPos.Z - root.Position.Z)
	local dirUnit = if currentLook.Magnitude > 0.15 then currentLook.Unit else forwardFlat
	local maxSafeAdvance = math.max(0.4, currentLook.Magnitude - 1.7)
	local stepForward = math.min(lungeDist, maxSafeAdvance)
	local strikeOrigin = root.Position + dirUnit * stepForward
	root.CFrame = CFrame.lookAt(strikeOrigin, strikeOrigin + dirUnit)

	local impactPoint = strikeOrigin + dirUnit * 2.1 + Vector3.new(0, 0.7, 0)
	local slashBasis = CFrame.lookAt(impactPoint, impactPoint + dirUnit)

	if archetype.IsBoss then
		emit3DSpatialAudio(impactPoint, Config.Audio.BossGroundSlam, 2.1, 1.05, 210, 4.0)
		spawnGroundShockRing(strikeOrigin + dirUnit * 1.6, 3.0, 17.0, accent, 0.40)
		local dome = Instance.new("Part")
		dome.Name = "OverlordSlamDome"
		dome.Shape = Enum.PartType.Ball
		dome.Material = Enum.Material.Neon
		dome.Color = accent
		dome.Size = Vector3.new(3.2, 3.2, 3.2)
		dome.Position = impactPoint
		dome.Anchored = true
		dome.CanCollide = false
		dome.CanQuery = false
		dome.CanTouch = false
		dome.Transparency = 0.28
		CollectionService:AddTag(dome, "RayExclude")
		dome.Parent = Workspace
		TweenService:Create(dome, TweenInfo.new(0.34, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(13.5, 9.5, 13.5),
			Transparency = 1,
		}):Play()
		task.delay(0.38, function()
			dome:Destroy()
		end)
	elseif archetype.Id == "ArmoredZombie" then
		spawnGroundShockRing(strikeOrigin + dirUnit * 1.5, 2.2, 11.2, accent, 0.34)
		spawnClawSlashArc(slashBasis, 0, accent, 5.4)
	elseif isRaptor then
		spawnClawSlashArc(slashBasis, 38, accent, 4.8)
		spawnClawSlashArc(slashBasis, -38, Color3.fromRGB(255, 224, 96), 4.8)
	else
		local tilt = if math.random(1, 2) == 1 then 32 else -32
		spawnClawSlashArc(slashBasis, tilt, accent, 4.4)
	end

	onImpact(impactPoint, isHeavy)

	if not isRaptor and stepForward > 0.8 then
		task.delay(0.14, function()
			if model.Parent and humanoid.Health > 0 and root.Parent and not root.Anchored then
				root.CFrame = root.CFrame * CFrame.new(0, 0, 0.45)
			end
		end)
	end
end

-- ============================================================================
-- PHYSICAL RAGDOLL COLLAPSE + 3D DEATH SCREECH + GROUND CORE EXPLOSION & AUDIO!
-- ============================================================================
local function spawnBouncingChitinShards(origin: Vector3, shardColor: Color3, count: number, isBoss: boolean)
	for i = 1, count do
		local shard = Instance.new("Part")
		shard.Name = "AlienOverloadShard"
		local s = if isBoss then (0.48 + (i % 3) * 0.18) else (0.30 + (i % 3) * 0.11)
		shard.Size = Vector3.new(s * 1.35, s * 0.65, s)
		shard.Material = if i % 2 == 0 then Enum.Material.Neon else Enum.Material.Metal
		shard.Color = if i % 2 == 0 then shardColor else Color3.fromRGB(36, 42, 58)
		shard.Position = origin + Vector3.new(0, 0.9, 0)
		shard.Anchored = false
		shard.CanCollide = true
		shard.CanQuery = false
		shard.CanTouch = false
		shard.CollisionGroup = "DeadAliens"
		CollectionService:AddTag(shard, "RayExclude")
		shard.Parent = Workspace

		local angle = (i / count) * math.pi * 2 + (math.random() - 0.5) * 0.5
		local outSpd = (if isBoss then 18 else 11) + math.random() * 9
		local upSpd = (if isBoss then 20 else 13) + math.random() * 7
		shard.AssemblyLinearVelocity = Vector3.new(math.cos(angle) * outSpd, upSpd, math.sin(angle) * outSpd)
		shard.AssemblyAngularVelocity = Vector3.new(math.random(-14, 14), math.random(-14, 14), math.random(-14, 14))

		task.delay(0.55, function()
			if shard.Parent then
				TweenService:Create(shard, TweenInfo.new(0.32), {
					Transparency = 1,
					Size = Vector3.new(0.05, 0.05, 0.05),
				}):Play()
				task.delay(0.35, function()
					if shard.Parent then
						shard:Destroy()
					end
				end)
			end
		end)
	end
end

local function playHeadshotSkullOverload(headPos: Vector3)
	emit3DSpatialAudio(headPos, Config.Audio.HeadshotElectricPop, 1.4, 1.12, 180, 2.8)

	local flash = Instance.new("Part")
	flash.Name = "HeadshotSkullPop"
	flash.Shape = Enum.PartType.Ball
	flash.Material = Enum.Material.Neon
	flash.Color = Color3.fromRGB(255, 224, 72)
	flash.Size = Vector3.new(1.1, 1.1, 1.1)
	flash.Position = headPos
	flash.Anchored = true
	flash.CanCollide = false
	flash.CanQuery = false
	flash.CanTouch = false
	flash.Transparency = 0.08
	CollectionService:AddTag(flash, "RayExclude")
	flash.Parent = Workspace

	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 232, 92), Color3.fromRGB(92, 238, 255))
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Lifetime = NumberRange.new(0.22, 0.42)
	sparks.Speed = NumberRange.new(14, 24)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Rate = 0
	sparks.Parent = flash
	sparks:Emit(18)

	TweenService:Create(flash, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(4.2, 4.2, 4.2),
		Transparency = 1,
	}):Play()
	task.delay(0.45, function()
		flash:Destroy()
	end)
end

local function playAlienDeathBurst(position: Vector3, archetype: Config.ZombieArchetype, wasHeadshot: boolean)
	local burstColor = getSpeciesColor(archetype)
	local groundPos = findGroundPosition(position)

	-- 0. Verified 3D Spatial Core Overload Explosion Audio!
	emit3DSpatialAudio(
		groundPos + Vector3.new(0, 1.2, 0),
		Config.Audio.AlienCoreExplosion,
		if archetype.IsBoss then 2.6 else 1.55,
		if archetype.IsBoss then 0.85 else (1.02 + math.random() * 0.14),
		215,
		3.2
	)

	-- 1. Ground Shockwave Ring + Ground Scorch Crater Decal Disc
	spawnGroundShockRing(groundPos, 1.6, if archetype.IsBoss then 18.0 else 9.0, burstColor, if archetype.IsBoss then 0.48 else 0.36)

	local scorch = Instance.new("Part")
	scorch.Name = "GroundOverloadScorch"
	scorch.Shape = Enum.PartType.Cylinder
	scorch.Material = Enum.Material.Slate
	scorch.Color = Color3.fromRGB(22, 26, 34)
	local scorchDiam = if archetype.IsBoss then 9.5 else 4.6
	scorch.Size = Vector3.new(0.08, scorchDiam, scorchDiam)
	scorch.CFrame = CFrame.new(groundPos + Vector3.new(0, 0.05, 0)) * CFrame.Angles(0, 0, math.rad(90))
	scorch.Anchored = true
	scorch.CanCollide = false
	scorch.CanQuery = false
	scorch.CanTouch = false
	scorch.Transparency = 0.25
	CollectionService:AddTag(scorch, "RayExclude")
	scorch.Parent = Workspace
	task.delay(1.8, function()
		if scorch.Parent then
			TweenService:Create(scorch, TweenInfo.new(0.7), { Transparency = 1 }):Play()
			task.delay(0.75, function()
				if scorch.Parent then
					scorch:Destroy()
				end
			end)
		end
	end)

	-- 2. Expanding Core Overload Plasma Sphere + Sparks + Rising Dark Plasma Smoke Plume!
	local popPart = Instance.new("Part")
	popPart.Name = "AlienDeathPop"
	popPart.Shape = Enum.PartType.Ball
	popPart.Material = Enum.Material.Neon
	popPart.Color = if wasHeadshot then Color3.fromRGB(255, 224, 84) else burstColor
	popPart.Size = Vector3.new(1.6, 1.6, 1.6)
	popPart.Position = Vector3.new(position.X, math.max(groundPos.Y + 0.9, position.Y), position.Z)
	popPart.Anchored = true
	popPart.CanCollide = false
	popPart.CanQuery = false
	popPart.CanTouch = false
	popPart.Transparency = 0.10
	CollectionService:AddTag(popPart, "RayExclude")
	popPart.Parent = Workspace

	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(burstColor, Color3.fromRGB(255, 255, 255))
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, if archetype.IsBoss then 1.25 else 0.68),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Lifetime = NumberRange.new(0.38, 0.75)
	sparks.Speed = NumberRange.new(15, if archetype.IsBoss then 34 else 24)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Acceleration = Vector3.new(0, -28, 0)
	sparks.Rate = 0
	sparks.Parent = popPart
	sparks:Emit(if archetype.IsBoss then 48 else 28)

	local smoke = Instance.new("ParticleEmitter")
	smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
	smoke.Color = ColorSequence.new(burstColor, Color3.fromRGB(34, 40, 54))
	smoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	smoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, if archetype.IsBoss then 2.2 else 1.1),
		NumberSequenceKeypoint.new(1, if archetype.IsBoss then 5.5 else 2.8),
	})
	smoke.Lifetime = NumberRange.new(0.55, 0.95)
	smoke.Speed = NumberRange.new(6, 13)
	smoke.SpreadAngle = Vector2.new(55, 55)
	smoke.Rate = 0
	smoke.Parent = popPart
	smoke:Emit(if archetype.IsBoss then 18 else 9)

	local targetRadius = if archetype.IsBoss then 14.0 else 7.4
	TweenService:Create(
		popPart,
		TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.new(targetRadius, targetRadius, targetRadius), Transparency = 1 }
	):Play()
	task.delay(1.0, function()
		if popPart.Parent then
			popPart:Destroy()
		end
	end)

	-- 3. Physical Bouncing 3D Glowing Chitin & Core Shards on the Pavement!
	spawnBouncingChitinShards(popPart.Position, burstColor, if archetype.IsBoss then 10 else 6, archetype.IsBoss)

	-- 4. Venom Spitter Bio-Acid Hazard Pool
	if archetype.AcidSplash then
		local puddle = Instance.new("Part")
		puddle.Name = "VenomAcidPuddle"
		puddle.Shape = Enum.PartType.Cylinder
		puddle.Material = Enum.Material.Neon
		puddle.Color = Color3.fromRGB(118, 255, 78)
		puddle.Transparency = 0.35
		puddle.Size = Vector3.new(0.16, 2.2, 2.2)
		puddle.CFrame = CFrame.new(groundPos + Vector3.new(0, 0.08, 0)) * CFrame.Angles(0, 0, math.rad(90))
		puddle.Anchored = true
		puddle.CanCollide = false
		puddle.CanQuery = false
		puddle.CanTouch = false
		CollectionService:AddTag(puddle, "RayExclude")
		puddle.Parent = Workspace

		TweenService:Create(puddle, TweenInfo.new(0.26, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.16, 8.2, 8.2),
		}):Play()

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
					if h and r and h.Health > 0 and math.abs(r.Position.Y - groundPos.Y) <= 3.5 then
						local flat = Vector3.new(r.Position.X - groundPos.X, 0, r.Position.Z - groundPos.Z).Magnitude
						if flat <= 4.1 then
							damagePlayerWithFeedback(p, h, 6, groundPos, "AcidPool")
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

local function triggerAlienRagdollAndOverload(model: Model, humanoid: Humanoid, root: BasePart, archetype: Config.ZombieArchetype)
	local wasHeadshot = (model:GetAttribute("LastDamageHeadshot") == true)
	local wasBlast = (model:GetAttribute("LastBlastKill") == true)
	local rawOrigin = model:GetAttribute("LastDamageOrigin")

	-- Emit 3D Species-Pitched Alien Death Screech right as it collapses!
	local now = os.clock()
	if archetype.IsBoss or (now - lastDeathAudioAt >= 0.14) then
		lastDeathAudioAt = now
		local pitch = if archetype.IsBoss
			then 0.70
			elseif archetype.Id == "ArmoredZombie" then 0.86
			elseif archetype.Id == "RunnerZombie" then 1.28
			else 1.08
		emit3DSpatialAudio(root.Position + Vector3.new(0, 1.5, 0), Config.Audio.AlienDeathScreech, if archetype.IsBoss then 2.2 else 1.25, pitch, 195, 4.2)
	end

	local animator = humanoid:FindFirstChildOfClass("Animator")
	if animator then
		for _, tr in animator:GetPlayingAnimationTracks() do
			tr:Stop(0.05)
		end
	end

	humanoid.PlatformStand = true
	pcall(function()
		humanoid:ChangeState(Enum.HumanoidStateType.Physics)
	end)

	local upperTorso = (model:FindFirstChild("UpperTorso") or root) :: BasePart
	local headPart = model:FindFirstChild("Head") :: BasePart?
	local coreParts: { BasePart } = {}

	for _, desc in model:GetDescendants() do
		if desc:IsA("AnimationConstraint") then
			desc.Enabled = false
		elseif desc:IsA("BallSocketConstraint") then
			desc.Enabled = true
		elseif desc:IsA("BasePart") then
			desc.Anchored = false
			desc.CanQuery = false
			desc.CanTouch = false
			desc.CollisionGroup = "DeadAliens"
			CollectionService:AddTag(desc, "RayExclude")
			if R15_COLLIDE_LIMBS[desc.Name] then
				desc.CanCollide = true
			else
				desc.CanCollide = false
				if desc ~= root then
					desc.Massless = true
				end
			end
			if
				desc.Name == "AlienDorsalCore"
				or desc.Name == "AlienChestShell"
				or desc.Name == "BossCrystalSpire"
				or desc.Name == "Bio_ChestReactor"
			then
				table.insert(coreParts, desc)
			end
		end
	end

	local awayFlat = -root.CFrame.LookVector
	if typeof(rawOrigin) == "Vector3" then
		local delta = Vector3.new(root.Position.X - rawOrigin.X, 0, root.Position.Z - rawOrigin.Z)
		if delta.Magnitude > 0.25 then
			awayFlat = delta.Unit
		end
	end

	local pushSpeed = if wasBlast then 30 elseif wasHeadshot then 23 elseif archetype.IsBoss then 14 else 17
	local liftSpeed = if wasBlast then 16 elseif wasHeadshot then 9.5 else 6.5
	local velocity = awayFlat * pushSpeed + Vector3.new(0, liftSpeed, 0)

	upperTorso.AssemblyLinearVelocity = velocity
	upperTorso.AssemblyAngularVelocity = Vector3.new(
		(math.random() - 0.5) * 10,
		(math.random() - 0.5) * 8,
		(math.random() - 0.5) * 10
	)
	if headPart and wasHeadshot then
		headPart.AssemblyLinearVelocity = awayFlat * (pushSpeed * 1.25) + Vector3.new(0, liftSpeed + 3, 0)
		playHeadshotSkullOverload(headPart.Position)
	end

	local accent = getSpeciesColor(archetype)
	local overloadHl = Instance.new("Highlight")
	overloadHl.Name = "DeathOverloadHighlight"
	overloadHl.FillColor = accent
	overloadHl.FillTransparency = 0.65
	overloadHl.OutlineColor = Color3.new(1, 1, 1)
	overloadHl.OutlineTransparency = 0.25
	overloadHl.DepthMode = Enum.HighlightDepthMode.Occluded
	overloadHl.Parent = model

	task.spawn(function()
		local pulses = if archetype.IsBoss then 5 else 3
		local stepWait = if archetype.IsBoss then 0.17 else 0.18
		for i = 1, pulses do
			if not model.Parent then
				return
			end
			local bright = (i % 2 == 1)
			overloadHl.FillColor = if bright then Color3.new(1, 1, 1) else accent
			overloadHl.FillTransparency = if bright then 0.18 else 0.55
			for _, cp in coreParts do
				if cp.Parent then
					cp.Material = Enum.Material.Neon
					cp.Color = if bright then Color3.new(1, 1, 1) else accent
				end
			end
			if archetype.IsBoss and i >= 2 and i <= 4 and upperTorso.Parent then
				spawnBouncingChitinShards(upperTorso.Position + Vector3.new(0, 1.4, 0), accent, 2, true)
			end
			task.wait(stepWait)
		end

		if not model.Parent then
			return
		end

		local detonatePos = if upperTorso.Parent
			then upperTorso.Position
			elseif root.Parent then root.Position
			else Vector3.new(BASE_X, GROUND_Y + 1, BASE_Z)

		playAlienDeathBurst(detonatePos, archetype, wasHeadshot)

		overloadHl.FillColor = accent
		overloadHl.FillTransparency = 0.05
		TweenService:Create(overloadHl, TweenInfo.new(0.28), {
			FillTransparency = 1,
			OutlineTransparency = 1,
		}):Play()
		for _, desc in model:GetDescendants() do
			if desc:IsA("BasePart") then
				TweenService:Create(desc, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
					Transparency = 1,
				}):Play()
			end
		end

		task.wait(0.32)
		if model.Parent then
			model:Destroy()
		end
	end)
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
	activeDifficulty: Config.DifficultyId,
	spawnIndex: number,
	spawnPoint: BasePart,
	attackDir: Config.AttackDirection,
	isTutorialSlow: boolean,
	onRemoved: () -> ()
)
	local archetype = Config.Zombies[archetypeId] or Config.Zombies.WalkerZombie
	local diffDef = Config.getDifficulty(activeDifficulty)
	local template = templates:FindFirstChild(archetype.Id) or templates:FindFirstChild("WalkerZombie")
	if not template then
		onRemoved()
		return
	end

	local model = template:Clone()
	model.Name = archetype.Id
	model:SetAttribute("AttackDirection", attackDir)
	model:SetAttribute("IsBoss", archetype.IsBoss)
	model:SetAttribute("Difficulty", diffDef.Id)
	model:SetAttribute("SpawnedServerTime", Workspace:GetServerTimeNow())

	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart

	humanoid.BreakJointsOnDeath = false

	local hpScale, dmgScale, wallDmgScale, spdBonus = Config.getAlienScaleForStage(stageNum, diffDef.Id)
	local bossHpMult = if archetype.IsBoss then diffDef.BossHpMult else 1.0
	local maxHp = math.max(20, math.floor(archetype.MaxHealth * hpScale * bossHpMult + 0.5))
	local scaledAttackDmg = math.max(1, math.floor(archetype.AttackDamage * dmgScale + 0.5))
	local scaledWallDmg = math.max(1, math.floor(archetype.WallDamage * wallDmgScale + 0.5))
	local scaledRangedDmg = if archetype.RangedDamage > 0 then math.max(1, math.floor(archetype.RangedDamage * dmgScale + 0.5)) else 0

	humanoid.MaxHealth = maxHp
	humanoid.Health = maxHp
	local rawBaseSpd = if stageNum == 1
		then (math.min(archetype.WalkSpeed, 8.2) + diffDef.SpeedOffset * 0.65)
		else (archetype.WalkSpeed + spdBonus)
	local baseSpd = math.clamp(rawBaseSpd, 5.8, 22.0)
	humanoid.WalkSpeed = if isTutorialSlow then 4.6 else baseSpd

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

	-- 3D Dimensional Warp Portal & UFO Drop-Beam VFX + 3D Arrival Audio!
	playAlienSpawnPortalVFX(groundPos, archetype, model, spawnIndex)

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
			walkTrack:AdjustSpeed(math.clamp(speed / 10.5, 0.5, 1.85))
		elseif walkTrack.IsPlaying then
			walkTrack:Stop(0.2)
		end
	end)

	local flash = Instance.new("Highlight")
	flash.FillColor = Color3.new(1, 1, 1)
	flash.FillTransparency = 0.42
	flash.OutlineColor = getSpeciesColor(archetype)
	flash.OutlineTransparency = 0.30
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
			task.delay(0.36, function()
				if hitTrack.IsPlaying then
					hitTrack:Stop(0.14)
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

		local carriedSock = tonumber(model:GetAttribute("CarriedCrystalSocket"))
		if carriedSock and carriedSock > 0 then
			model:SetAttribute("CarriedCrystalSocket", nil)
			local stolenVisual = model:FindFirstChild("StolenPowerCrystal")
			if stolenVisual then
				stolenVisual:Destroy()
			end
			if crystalEscaped then
				local left = ShelterState.loseCrystalEscaped(carriedSock)
				for _, p in getCityPlayers(true) do
					Remotes.Toast:FireClient(p, string.format("CRYSTAL STOLEN! %d / 8 CRYSTALS LEFT!", left), "Red")
				end
			else
				ShelterState.returnCrystal(carriedSock)
				for _, p in getCityPlayers(true) do
					Remotes.Toast:FireClient(p, "POWER CRYSTAL SAVED! +$45 BONUS!", "Green")
					PlayerProfile.awardRewards(p, 45, 22, true)
				end
			end
		end

		if awardLoot and root.Parent then
			for _, p in getCityPlayers(true) do
				local prof = PlayerProfile.get(p)
				if prof and prof.TutorialStep < 2 then
					prof.TutorialStep = 2
					PlayerProfile.markDirty(p)
					PlayerProfile.syncAttributesAndClient(p)
				end
			end
			local killerId = tonumber(model:GetAttribute("LastDamagerUserId"))
			local killer = if killerId then Players:GetPlayerByUserId(killerId) else nil
			local killCoins = math.max(1, math.floor(archetype.Coins * diffDef.KillCoinMult + 0.5))
			local killXP = math.max(1, math.floor(archetype.XP * diffDef.XpMult + 0.5))
			if killer and killer.Parent then
				PlayerProfile.awardRewards(killer, killCoins, killXP, true)
			else
				for _, p in getCityPlayers(true) do
					PlayerProfile.awardRewards(p, killCoins, killXP, true)
				end
			end

			triggerAlienRagdollAndOverload(model, humanoid, root, archetype)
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

	-- Crystal-Stealing, Signature Species Attack & Perimeter Wall Siege AI Thread
	task.spawn(function()
		local lastAttack = 0
		local lastRanged = os.clock() - math.random() * 1.8

		while humanoid.Health > 0 and model.Parent do
			if wipePending then
				humanoid:MoveTo(root.Position)
				task.wait(0.25)
				continue
			end

			local now = os.clock()
			local carriedSocket = tonumber(model:GetAttribute("CarriedCrystalSocket"))
			local isCarrying = (carriedSocket ~= nil and carriedSocket > 0)

			local lvls = ShelterState.getLevels()
			local _, _, thiefTetherMult = Config.getCoreBonuses(lvls.CoreLevel)
			local slowUntil = tonumber(model:GetAttribute("SlowUntil")) or 0
			local slowMult = if now < slowUntil then (tonumber(model:GetAttribute("SlowMult")) or 0.5) else 1.0
			local rawSpd = if isCarrying
				then ((archetype.ThiefCarrySpeed + math.max(0, spdBonus) * 0.35) * diffDef.ThiefSpeedMult * thiefTetherMult)
				elseif model:GetAttribute("TutorialTarget") == true then 4.6
				else baseSpd
			local desiredSpd = rawSpd * slowMult
			if math.abs(humanoid.WalkSpeed - desiredSpd) > 0.1 then
				humanoid.WalkSpeed = desiredSpd
			end

			local flatFromVault = Vector3.new(root.Position.X - BASE_X, 0, root.Position.Z - BASE_Z)
			local distFromVault = flatFromVault.Magnitude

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

			-- Telegraphed Ranged Attacks: Venom Spitter Arcing Bio-Acid Glob & Alien Overlord 3-Orb Fan Void Volley!
			if scaledRangedDmg > 0 and (now - lastRanged) >= archetype.RangedCooldown and distFromVault <= 64 then
				local roofTarget = findNearestStandingPlayer(root.Position, 74)
				if roofTarget then
					lastRanged = now
					attacking = true
					humanoid:MoveTo(root.Position)
					local lookT = Vector3.new(roofTarget.root.Position.X, root.Position.Y, roofTarget.root.Position.Z)
					if (lookT - root.Position).Magnitude > 0.15 then
						root.CFrame = CFrame.lookAt(root.Position, lookT)
					end
					if attackTrack then
						attackTrack:Play(0.08)
					end
					if archetype.IsBoss then
						fireOverlordVoidVolley(model, humanoid, root, roofTarget.root, scaledRangedDmg)
					else
						fireVenomAcidGlob(model, humanoid, root, roofTarget.root.Position + Vector3.new(0, 0.4, 0), scaledRangedDmg, nil)
					end
					attacking = false
					continue
				elseif not ShelterState.isSideBreached(attackDir) and distFromVault <= 44 and distFromVault >= 29 and not archetype.IsBoss then
					lastRanged = now
					attacking = true
					local _, wallHitPos = ShelterState.getWallAttackSpot(attackDir, spawnIndex)
					humanoid:MoveTo(root.Position)
					root.CFrame = CFrame.lookAt(root.Position, Vector3.new(wallHitPos.X, root.Position.Y, wallHitPos.Z))
					if attackTrack then
						attackTrack:Play(0.08)
					end
					fireVenomAcidGlob(model, humanoid, root, wallHitPos, scaledRangedDmg, attackDir)
					attacking = false
					continue
				end
			end

			-- Ground-level melee check
			local detectRange = if archetype.Id == "RunnerZombie" then 11.5 else 10.0
			local triggerRange = if archetype.Id == "RunnerZombie" then (archetype.AttackRange + 3.2) else archetype.AttackRange
			local groundDefender = findNearestStandingPlayer(root.Position, detectRange)
			if groundDefender and math.abs(groundDefender.root.Position.Y - root.Position.Y) <= 3.9 then
				local dPlayer = (groundDefender.root.Position - root.Position).Magnitude
				if dPlayer <= triggerRange then
					humanoid:MoveTo(root.Position)
					if now - lastAttack >= archetype.AttackCooldown then
						lastAttack = now
						attacking = true
						performAlienCloseAttack(
							model,
							root,
							humanoid,
							archetype,
							attackTrack,
							groundDefender.root.Position,
							function(impactPos: Vector3, isHeavySlam: boolean)
								if humanoid.Health > 0 and groundDefender.humanoid.Health > 0 then
									local hitReach = if isHeavySlam then (archetype.AttackHitRange + 1.8) else (archetype.AttackHitRange + 1.0)
									if (groundDefender.root.Position - root.Position).Magnitude <= hitReach then
										damagePlayerWithFeedback(
											groundDefender.player,
											groundDefender.humanoid,
											scaledAttackDmg,
											impactPos,
											if isHeavySlam then "HeavySlam" else "ClawSlash"
										)
										if archetype.IsBoss and groundDefender.root.Parent then
											local push = Vector3.new(
												groundDefender.root.Position.X - root.Position.X,
												0,
												groundDefender.root.Position.Z - root.Position.Z
											)
											local pushDir = if push.Magnitude > 0.2 then push.Unit else root.CFrame.LookVector
											groundDefender.root.AssemblyLinearVelocity = pushDir * 32 + Vector3.new(0, 14, 0)
										end
									end
								end
							end
						)
						attacking = false
					end
					task.wait(0.14)
					continue
				else
					humanoid:MoveTo(groundDefender.root.Position)
					task.wait(0.18)
					continue
				end
			end

			-- STATE 2: SIEGE OUR DIRECTION'S PERIMETER WALL WHILE INTACT!
			if not ShelterState.isSideBreached(attackDir) and distFromVault >= (Config.Fortress.WallHalfSpan - 1.5) then
				local wallStandPos, wallHitPos = ShelterState.getWallAttackSpot(attackDir, spawnIndex)
				local distToSlot = Vector3.new(wallStandPos.X - root.Position.X, 0, wallStandPos.Z - root.Position.Z).Magnitude

				if distToSlot <= 4.5 then
					humanoid:MoveTo(root.Position)
					if now - lastAttack >= archetype.AttackCooldown then
						lastAttack = now
						attacking = true
						performAlienCloseAttack(
							model,
							root,
							humanoid,
							archetype,
							attackTrack,
							wallHitPos,
							function(impactPos: Vector3, isHeavySlam: boolean)
								if humanoid.Health > 0 and not ShelterState.isSideBreached(attackDir) then
									ShelterState.damageSideWall(attackDir, scaledWallDmg, impactPos, isHeavySlam)
								end
							end
						)
						attacking = false
					end
					task.wait(0.14)
				else
					humanoid:MoveTo(wallStandPos)
					task.wait(0.24)
				end
				continue
			end

			-- STATE 3: WALL BREACHED — STORM THE CENTRAL 8-CRYSTAL REACTOR VAULT & STEAL A POWER CRYSTAL!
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

local function chooseAlienArchetype(
	stage: number,
	index: number,
	total: number,
	hasBoss: boolean,
	activeDifficulty: Config.DifficultyId
): string
	local diffDef = Config.getDifficulty(activeDifficulty)
	if hasBoss and index == total then
		return "MutantBoss"
	end
	if stage >= diffDef.TwinBossWave and hasBoss and index == math.floor(total * 0.5) then
		return "MutantBoss" -- Twin Overlords on high waves!
	end
	if stage == 1 then
		if diffDef.Id == "Hard" then
			return if index % 2 == 0 then "RunnerZombie" else "WalkerZombie"
		elseif diffDef.Id == "Medium" then
			return if index >= math.max(2, total - 1) then "RunnerZombie" else "WalkerZombie"
		else
			return if index == total then "RunnerZombie" else "WalkerZombie"
		end
	end

	local vanguardMod = if diffDef.Id == "Hard" and stage >= 4 then 3 else 4
	local spitterMod = if diffDef.Id == "Hard" then 3 else 4

	if stage >= diffDef.VanguardStartWave and index % vanguardMod == 0 then
		return "ArmoredZombie"
	elseif stage >= diffDef.SpitterStartWave and index % spitterMod == 1 and index > 1 then
		return "ToxicZombie"
	elseif index % 2 == 0 then
		return "RunnerZombie"
	end
	return "WalkerZombie"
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

	clearAllAliens()
	for _, p in getCityPlayers(true) do
		Remotes.WipePrompt:FireClient(p, { Closed = true })
		p:SetAttribute("IsDowned", false)
		p:SetAttribute("IsSprinting", false)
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
		Remotes.Toast:FireClient(p, string.format("CHECKPOINT WAVE %d READY - ALL CASH & GEAR KEPT!", cp), "Gold")
	end
	ShelterState.resetForNewRun()
	return false
end

-- ============================================================================
-- MAIN 360° HORDE WAVE LOOP WITH PAUSED MANUAL-START INTERMISSIONS!
-- ============================================================================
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

	if coreShared:GetAttribute("Difficulty") == nil then
		coreShared:SetAttribute("Difficulty", Config.DefaultDifficulty)
	end
	coreShared:SetAttribute("NextWaveNumber", 1)
	setWaveBeaconReady(false, 1)
	setStageAttributes("WaitingInHangar", 1, 0, 0, "NORTH APPROACH")

	while true do
		local cityAll = getCityPlayers(true)
		if #cityAll == 0 then
			clearAllAliens()
			manualNextWaveRequested = false
			setWaveBeaconReady(false, 1)
			setStageAttributes("WaitingInHangar", 1, 0, 0, "NORTH APPROACH")
			task.wait(0.25)
			continue
		end

		local activeDifficulty = Config.normalizeDifficulty(coreShared:GetAttribute("Difficulty"))
		local diffDef = Config.getDifficulty(activeDifficulty)
		local activeStage = 1
		local needsTutorialSlow = false
		for _, p in cityAll do
			local prof = PlayerProfile.get(p)
			if prof then
				if prof.CurrentStage > activeStage then
					activeStage = prof.CurrentStage
				end
				if prof.TutorialStep < 2 and activeDifficulty == "Easy" then
					needsTutorialSlow = true
				end
			end
		end

		local stageDef = Config.getStageDefinition(activeStage, activeDifficulty)
		local activeDirs = Config.getStageDirections(activeStage, activeDifficulty)
		local remaining = stageDef.TotalZombies
		local spawned = 0
		manualNextWaveRequested = false
		setWaveBeaconReady(false, activeStage + 1)
		coreShared:SetAttribute("NextWaveNumber", activeStage + 1)
		setStageAttributes("Fighting", activeStage, remaining, stageDef.TotalZombies, stageDef.DirectionTag)

		if #activeDirs == 3 then
			for _, p in cityAll do
				Remotes.Toast:FireClient(p, string.format("WAVE %d: NORTH, EAST & WEST FLANKS!", activeStage), "Gold")
			end
		elseif #activeDirs == 4 then
			for _, p in cityAll do
				local msg = if stageDef.HasBoss
					then string.format("WAVE %d: 360 HORDE + ALIEN OVERLORD BOSS!", activeStage)
					else string.format("WAVE %d: 360 HORDE SIEGE FROM ALL 4 SIDES!", activeStage)
				Remotes.Toast:FireClient(p, msg, "Red")
			end
		end

		task.wait(0.75)
		local abortedByWipe = false

		while remaining > 0 do
			local present = getCityPlayers(true)
			if #present == 0 then
				abortedByWipe = true
				break
			end

			local standing = getCityPlayers(false)
			local crystalsLeft = ShelterState.getTotalRemainingCrystals()
			if crystalsLeft <= 0 or #standing == 0 then
				local reason = if crystalsLeft <= 0 then "ALL 8 POWER CRYSTALS STOLEN!" else "ALL DEFENDERS DOWN!"
				local rescued = runWipeSecondChanceSequence(activeStage, reason)
				if not rescued then
					abortedByWipe = true
					break
				end
			end

			if spawned < stageDef.TotalZombies and aliveCount < stageDef.MaxAlive then
				if needsTutorialSlow and activeStage == 1 and spawned >= 1 and aliveCount > 0 then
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
				local archId = chooseAlienArchetype(activeStage, spawned, stageDef.TotalZombies, stageDef.HasBoss, activeDifficulty)
				local slowFirst = (needsTutorialSlow and activeStage == 1 and spawned == 1)

				if sp then
					spawnWaveAlien(archId, activeStage, activeDifficulty, spawned, sp, chosenDir, slowFirst, function()
						remaining = math.max(0, remaining - 1)
						setStageAttributes("Fighting", activeStage, remaining, stageDef.TotalZombies, stageDef.DirectionTag)
					end)
				else
					remaining = math.max(0, remaining - 1)
				end
				local rawGap = if activeStage == 1
					then 0.95
					elseif activeStage <= 3 then 0.68
					else math.max(0.36, 0.64 - activeStage * 0.025)
				local spawnGap = math.clamp(rawGap * diffDef.SpawnGapMult, 0.26, 1.35)
				task.wait(spawnGap)
			else
				task.wait(0.18)
			end
		end

		if abortedByWipe then
			task.wait(0.3)
			continue
		end

		local survivors = getCityPlayers(true)
		if remaining == 0 and #survivors > 0 then
			local nextWaveNum = activeStage + 1
			manualNextWaveRequested = false
			manualNextWaveStarterName = ""
			coreShared:SetAttribute("NextWaveNumber", nextWaveNum)
			setStageAttributes("StageCleared", activeStage, 0, stageDef.TotalZombies, stageDef.DirectionTag)
			setWaveBeaconReady(true, nextWaveNum)
			ShelterState.restoreBetweenStages()

			for _, p in survivors do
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
					if prof.CurrentStage <= activeStage then
						prof.CurrentStage = nextWaveNum
					end
					local newCP = Config.getCheckpointForHighestStage(prof.HighestStage)
					local unlockedNewCP = (newCP > prevCP)
					local earnedCash, earnedXP = PlayerProfile.awardRewards(p, stageDef.ClearBonusCash, stageDef.ClearBonusXP, true)
					if unlockedNewCP then
						Remotes.Toast:FireClient(p, string.format("BOSS DEFEATED! CHECKPOINT WAVE %d UNLOCKED!", newCP), "Gold")
					end
					Remotes.StageResult:FireClient(p, {
						Victory = true,
						Stage = activeStage,
						NextWave = nextWaveNum,
						Difficulty = activeDifficulty,
						RewardTag = diffDef.RewardTag,
						BonusCash = earnedCash,
						BonusXP = earnedXP,
						NewCheckpoint = if unlockedNewCP then newCP else nil,
					})
				end
			end

			-- PAUSED CALM INTERMISSION: NEVER AUTO-ADVANCE!
			-- Wait indefinitely until a player explicitly clicks "START WAVE X >>" or uses the Rooftop Wave Beacon!
			while not manualNextWaveRequested do
				if #getCityPlayers(true) == 0 then
					break
				end
				task.wait(0.15)
			end

			setWaveBeaconReady(false, nextWaveNum)

			if #getCityPlayers(true) > 0 and manualNextWaveRequested then
				emit3DSpatialAudio(Vector3.new(BASE_X, DECK_Y + 3, BASE_Z), Config.Audio.StrongholdPowerUp, 1.5, 1.15, 220, 4.0)
				for _, p in getCityPlayers(true) do
					local prof = PlayerProfile.get(p)
					if prof and prof.CurrentStage < nextWaveNum then
						prof.CurrentStage = nextWaveNum
						PlayerProfile.markDirty(p)
						PlayerProfile.syncAttributesAndClient(p)
					end
					local starterNote = if manualNextWaveStarterName ~= ""
						then string.format("WAVE %d STARTED BY %s!", nextWaveNum, string.upper(manualNextWaveStarterName))
						else string.format("WAVE %d STARTING!", nextWaveNum)
					Remotes.Toast:FireClient(p, starterNote, "Gold")
				end
			end
		end
	end
end)

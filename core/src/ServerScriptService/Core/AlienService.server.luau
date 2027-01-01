--!strict
-- 360° Alien Crystal Defense Horde, Dynamic Multi-Street Spawning & Godzilla Overlord Titan Engine:
--   - 8 / 8 Physical Power Crystals in the Generator Vault from Wave 1
--   - PAUSED INTERMISSION BETWEEN WAVES: Never auto-starts next wave while players build/upgrade!
--   - 28 Street-Snapped 360° Spawn Nodes + Shuffled Wave Assault Formations & Varied Species Pools
--     (never spawns the same alien sequence from the same fixed spot wave after wave!)
--   - GODZILLA-SIZED COLOSSAL OVERLORD TITAN WAVES (Waves 10, 15, 20, 25+): ~65-stud-tall Kaiju Overlord
--     striding down wide city avenues with seismic ground-tremor footsteps & 5-orb volcanic plasma barrages!
local CollectionService = game:GetService("CollectionService")
local MarketplaceService = game:GetService("MarketplaceService")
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

local cityDeploySpawn = coreWorld:WaitForChild("CityDeploySpawn") :: BasePart

local aliveCount = 0
local checkpointPausePending = false
local wipePending = false
local wipeSecondChanceBought = false
local wipeForceSkip = false
local manualNextWaveRequested = false
local manualNextWaveStarterName = ""

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.FilterDescendantsInstances = { aliveFolder :: Instance }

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
		[14] = 1.0,
		[math.max(28, math.floor(maxDistance * 0.42))] = 0.48,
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

-- Blaster hit attribution + Exact Per-Limb Headshot feedback + Knockback origin tracking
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

-- True while any player belongs to the city match, even if their character is mid-respawn.
local function anyPlayerAssignedToCity(): boolean
	for _, p in Players:GetPlayers() do
		if (p:GetAttribute("Location") or "Hangar") == "City" then
			return true
		end
	end
	return false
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
	-- A hit that would kill a defender in the city puts them into the DOWNED (revivable) state instead,
	-- so they never respawn stuck as "downed" without a blaster.
	if (targetPlayer:GetAttribute("Location") or "Hangar") == "City" and targetHum.Health - finalDmg <= 4 then
		if targetHum.Health > 4 then
			targetHum.Health = 4
		end
	else
		targetHum:TakeDamage(finalDmg)
	end
	if targetPlayer.Parent then
		Remotes.PlayerDamaged:FireClient(targetPlayer, finalDmg, attackerPos, kind)
	end
end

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
			Remotes.Toast:FireClient(p, buyer.DisplayName .. " USED SECOND CHANCE! WALLS REPAIRED & CRYSTALS RECOVERED!", "Gold")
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
				local isCol = (al:GetAttribute("IsColossus") == true)
				local delta = Vector3.new(r.Position.X - BASE_X, 0, r.Position.Z - BASE_Z)
				local outUnit = if delta.Magnitude > 0.5 then delta.Unit else Vector3.new(0, 0, -1)
				local minPush = if isCol then 58 else 40
				local yOff = if isCol then 49.0 else 3.2
				if delta.Magnitude < minPush then
					al:PivotTo(CFrame.lookAt(VAULT_POS + outUnit * minPush + Vector3.new(0, yOff, 0), VAULT_POS + Vector3.new(0, yOff, 0)))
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
	local phase = tostring(coreShared:GetAttribute("Phase") or "")
	if phase == "StageCleared" or phase == "CheckpointReady" then
		manualNextWaveStarterName = starter.DisplayName
		manualNextWaveRequested = true
	end
end

local wipePromptHoldUntil = 0

Remotes.StageAction.OnServerEvent:Connect(function(player: Player, action: any)
	if action == "GiveUpSecondChance" and wipePending then
		-- Never let a teammate cancel while someone is looking at the Robux purchase window.
		if os.clock() >= wipePromptHoldUntil then
			wipeForceSkip = true
		else
			Remotes.Toast:FireClient(player, "A TEAMMATE IS USING SECOND CHANCE - PLEASE WAIT!", "Gold")
		end
	elseif action == "SecondChancePrompting" and wipePending then
		wipePromptHoldUntil = os.clock() + 25
	elseif action == "StartNextWave" or action == "NextStage" then
		requestManualNextWave(player)
	elseif action == "EnsureWeaponEquipped" then
		if (player:GetAttribute("Location") or "Hangar") == "City" and player:GetAttribute("IsDowned") ~= true then
			PlayerProfile.applyCharacterLoadout(player)
		end
	end
end)

MarketplaceService.PromptProductPurchaseFinished:Connect(function(_userId: number, productId: number, isPurchased: boolean)
	if productId == Config.Fortress.SecondChanceProductId and not isPurchased then
		wipePromptHoldUntil = 0
	end
end)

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
		orb.Color = if ready then Color3.fromRGB(118, 196, 98) else Color3.fromRGB(92, 98, 104)
		orb.Transparency = if ready then 0.08 else 0.35
	end
	-- The "START NEXT WAVE WHEN READY" sign only shows while the squad can actually start a wave.
	if beacon then
		for _, d in beacon:GetDescendants() do
			if d:IsA("BillboardGui") then
				d.Enabled = ready
			end
		end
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
	local result = Workspace:Raycast(position + Vector3.new(0, 18, 0), Vector3.new(0, -42, 0), groundParams)
	if result and result.Position.Y <= 7.5 then
		return result.Position
	end
	return Vector3.new(position.X, GROUND_Y, position.Z)
end

local function getSpeciesColor(archetype: Config.ZombieArchetype): Color3
	if archetype.IsColossus then
		return Color3.fromRGB(255, 118, 36)
	elseif archetype.IsBoss then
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

local function triggerSeismicShakeNear(worldPos: Vector3, maxRadius: number, peakStrength: number)
	for _, p in getCityPlayers(true) do
		local c = p.Character
		local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
		if r then
			local dist = (r.Position - worldPos).Magnitude
			if dist <= maxRadius then
				local falloff = math.clamp(1 - (dist / maxRadius), 0.2, 1.0)
				p:SetAttribute("OverlordStepShake", math.floor(peakStrength * falloff * 1000 + 0.5) / 1000 + (math.random() * 0.002))
			end
		end
	end
end

local function playAlienSpawnPortalVFX(groundPos: Vector3, archetype: Config.ZombieArchetype, model: Model, spawnIdx: number)
	local accent = getSpeciesColor(archetype)
	local isCol = (archetype.IsColossus == true)
	local ringEndDiam = if isCol then 44.0 elseif archetype.IsBoss then 16.0 else 7.8
	local beamHeight = if isCol then 115.0 elseif archetype.IsBoss then 38.0 else 24.0
	local beamRadius = if isCol then 13.5 elseif archetype.IsBoss then 4.6 else 2.2

	local riftRing = Instance.new("Part")
	riftRing.Name = "AlienWarpPortalRing"
	riftRing.Shape = Enum.PartType.Cylinder
	riftRing.Material = Enum.Material.Neon
	riftRing.Color = accent
	riftRing.Size = Vector3.new(0.28, 2.0, 2.0)
	riftRing.CFrame = CFrame.new(groundPos + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0, math.rad(90))
	riftRing.Anchored = true
	riftRing.CanCollide = false
	riftRing.CanQuery = false
	riftRing.CanTouch = false
	riftRing.Transparency = 0.10
	CollectionService:AddTag(riftRing, "RayExclude")
	riftRing.Parent = Workspace

	TweenService:Create(riftRing, TweenInfo.new(if isCol then 1.05 else 0.68, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.16, ringEndDiam, ringEndDiam),
		Transparency = 1,
	}):Play()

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
	dropBeam.Transparency = 0.32
	CollectionService:AddTag(dropBeam, "RayExclude")
	dropBeam.Parent = Workspace

	TweenService:Create(dropBeam, TweenInfo.new(if isCol then 0.92 else 0.58, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(beamHeight, 0.35, 0.35),
		Transparency = 1,
	}):Play()

	local spawnHl = Instance.new("Highlight")
	spawnHl.Name = "SpawnWarpShimmer"
	spawnHl.FillColor = accent
	spawnHl.FillTransparency = 0.22
	spawnHl.OutlineColor = Color3.new(1, 1, 1)
	spawnHl.OutlineTransparency = 0.08
	spawnHl.DepthMode = Enum.HighlightDepthMode.Occluded
	spawnHl.Parent = model
	TweenService:Create(spawnHl, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		FillTransparency = 1,
		OutlineTransparency = 1,
	}):Play()

	task.delay(1.1, function()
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

	local now = os.clock()
	if isCol then
		emit3DSpatialAudio(groundPos + Vector3.new(0, 25, 0), Config.Audio.BossSpawnRoar, 3.4, 0.64, 420, 7.5)
		triggerSeismicShakeNear(groundPos, 280, 0.38)
	elseif archetype.IsBoss then
		emit3DSpatialAudio(groundPos + Vector3.new(0, 3, 0), Config.Audio.BossSpawnRoar, 2.5, 1.0, 260, 6.5)
	elseif now - lastSpawnAudioAt >= 0.22 then
		lastSpawnAudioAt = now
		local soundId = if spawnIdx % 2 == 0 then Config.Audio.AlienSpawnAlt else Config.Audio.AlienSpawnPortal
		local pitch = 0.94 + ((spawnIdx % 5) * 0.05)
		emit3DSpatialAudio(groundPos + Vector3.new(0, 2.2, 0), soundId, 1.30, pitch, 195, 2.4)
	end
end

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
	ring.Transparency = 0.22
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
	hl.FillTransparency = 0.52
	hl.OutlineColor = Color3.new(1, 1, 1)
	hl.OutlineTransparency = 0.20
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

	task.spawn(function()
		local dist = math.clamp((targetPos - startPos).Magnitude, 6, 96)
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

		TweenService:Create(chargeOrb, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(5.2, 1.2, 5.2),
			Transparency = 1,
		}):Play()
		task.delay(0.26, function()
			if chargeOrb.Parent then
				chargeOrb:Destroy()
			end
		end)
	end)
end

local function fireOverlordVoidVolley(
	bossModel: Model,
	bossHum: Humanoid,
	fromRoot: BasePart,
	targetRoot: BasePart,
	damage: number,
	isColossus: boolean
)
	local voidColor = if isColossus then Color3.fromRGB(255, 118, 38) else Color3.fromRGB(255, 68, 128)
	local coreColor = Color3.fromRGB(255, 218, 96)
	pulseAlienAttackGlow(bossModel, voidColor, 0.56)

	local headPart = bossModel:FindFirstChild("Head") :: BasePart?
	local launchOrigin = if headPart then (headPart.Position + fromRoot.CFrame.LookVector * (if isColossus then 6.5 else 1.8)) else (fromRoot.Position + Vector3.new(0, if isColossus then 18.0 else 3.8, 0))
	local singularity = Instance.new("Part")
	singularity.Name = "OverlordVoidCharge"
	singularity.Shape = Enum.PartType.Ball
	singularity.Material = Enum.Material.Neon
	singularity.Color = coreColor
	local startSz = if isColossus then 2.4 else 0.7
	local chargeSz = if isColossus then 6.2 else 2.4
	singularity.Size = Vector3.new(startSz, startSz, startSz)
	singularity.Position = launchOrigin
	singularity.Anchored = true
	singularity.CanCollide = false
	singularity.CanQuery = false
	singularity.CanTouch = false
	CollectionService:AddTag(singularity, "RayExclude")
	singularity.Parent = Workspace

	TweenService:Create(singularity, TweenInfo.new(0.54, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Size = Vector3.new(chargeSz, chargeSz, chargeSz),
		Color = voidColor,
	}):Play()

	task.wait(0.56)
	if not bossModel.Parent or bossHum.Health <= 0 then
		singularity:Destroy()
		return
	end

	launchOrigin = if headPart and headPart.Parent then (headPart.Position + fromRoot.CFrame.LookVector * (if isColossus then 6.5 else 1.8)) else launchOrigin
	local aimPos = targetRoot.Position + Vector3.new(0, 0.6, 0)
	singularity:Destroy()

	local maxRange = if isColossus then 155 else 98
	local baseDelta = aimPos - launchOrigin
	if baseDelta.Magnitude < 4 or baseDelta.Magnitude > maxRange then
		return
	end
	local baseCF = CFrame.lookAt(launchOrigin, aimPos)
	local yawAngles = if isColossus then { -18, -9, 0, 9, 18 } else { -13, 0, 13 }
	local orbSz = if isColossus then 2.6 else 1.35

	for _, yawDeg in yawAngles do
		local dir = (baseCF * CFrame.Angles(0, math.rad(yawDeg), 0)).LookVector
		local orb = Instance.new("Part")
		orb.Name = "OverlordVoidOrb"
		orb.Shape = Enum.PartType.Ball
		orb.Material = Enum.Material.Neon
		orb.Color = if yawDeg == 0 then coreColor else voidColor
		orb.Size = Vector3.new(orbSz, orbSz, orbSz)
		orb.Position = launchOrigin
		orb.Anchored = true
		orb.CanCollide = false
		orb.CanQuery = false
		orb.CanTouch = false
		CollectionService:AddTag(orb, "RayExclude")
		orb.Parent = Workspace

		task.spawn(function()
			local speed = if isColossus then 46 else 36
			local traveled = 0
			local pos = launchOrigin
			local hitRadius = if isColossus then 4.4 else 3.1
			while traveled < (maxRange + 15) and orb.Parent do
				local dt = RunService.Heartbeat:Wait()
				local step = speed * dt
				pos += dir * step
				traveled += step
				orb.Position = pos

				for _, p in getCityPlayers(false) do
					local c = p.Character
					local h = c and c:FindFirstChildOfClass("Humanoid")
					local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
					if h and r and h.Health > 0 and (r.Position - pos).Magnitude <= hitRadius then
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
				local endBurst = if isColossus then 7.5 else 3.2
				TweenService:Create(orb, TweenInfo.new(0.18), { Size = Vector3.new(endBurst, endBurst, endBurst), Transparency = 1 }):Play()
				task.delay(0.20, function()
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
	local isCol = (archetype.IsColossus == true)
	local flatLook = Vector3.new(targetPos.X, root.Position.Y, targetPos.Z)
	if (flatLook - root.Position).Magnitude > 0.15 then
		root.CFrame = CFrame.lookAt(root.Position, flatLook)
	end

	local isHeavy = (archetype.Id == "ArmoredZombie" or archetype.IsBoss)
	local isRaptor = (archetype.Id == "RunnerZombie")

	pulseAlienAttackGlow(model, accent, archetype.AttackWindup + 0.12)
	if attackTrack then
		attackTrack:Play(0.06, 1, if isCol then 0.72 elseif isRaptor then 1.35 else 1.05)
	end

	local originPos = root.Position
	local forwardFlat = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if forwardFlat.Magnitude > 0.05 then
		forwardFlat = forwardFlat.Unit
	else
		forwardFlat = Vector3.new(0, 0, -1)
	end

	if isHeavy then
		local teleRing = if isCol then 34.0 elseif archetype.IsBoss then 13.5 else 8.5
		spawnGroundShockRing(originPos + forwardFlat * (if isCol then 10.0 else 2.0), 3.0, teleRing, accent, archetype.AttackWindup)
	end

	task.wait(archetype.AttackWindup)
	if not model.Parent or humanoid.Health <= 0 or not root.Parent then
		return
	end

	local lungeDist = if isCol then 2.2 elseif isRaptor then 2.8 elseif isHeavy then 0.9 else 1.55
	local currentLook = Vector3.new(targetPos.X - root.Position.X, 0, targetPos.Z - root.Position.Z)
	local dirUnit = if currentLook.Magnitude > 0.15 then currentLook.Unit else forwardFlat
	local minClearance = if isCol then 14.0 else 1.7
	local maxSafeAdvance = math.max(0.2, currentLook.Magnitude - minClearance)
	local stepForward = math.min(lungeDist, maxSafeAdvance)
	local strikeOrigin = root.Position + dirUnit * stepForward
	root.CFrame = CFrame.lookAt(strikeOrigin, strikeOrigin + dirUnit)

	local reachFwd = if isCol then 14.5 else 2.1
	local groundImpact = findGroundPosition(strikeOrigin + dirUnit * reachFwd) + Vector3.new(0, 1.0, 0)
	local slashBasis = CFrame.lookAt(groundImpact, groundImpact + dirUnit)

	if isCol then
		emit3DSpatialAudio(groundImpact, Config.Audio.BossGroundSlam, 3.2, 0.62, 340, 4.5)
		triggerSeismicShakeNear(groundImpact, 240, 0.34)
		spawnGroundShockRing(groundImpact, 6.0, 42.0, accent, 0.55)
	elseif archetype.IsBoss then
		emit3DSpatialAudio(groundImpact, Config.Audio.BossGroundSlam, 2.1, 1.05, 210, 4.0)
		spawnGroundShockRing(strikeOrigin + dirUnit * 1.6, 3.0, 17.0, accent, 0.40)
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

	onImpact(groundImpact, isHeavy)
end

local function spawnBouncingChitinShards(origin: Vector3, shardColor: Color3, count: number, isBoss: boolean)
	for i = 1, count do
		local shard = Instance.new("Part")
		shard.Name = "AlienOverloadShard"
		local s = if isBoss then (0.55 + (i % 3) * 0.22) else (0.30 + (i % 3) * 0.11)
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
		local outSpd = (if isBoss then 20 else 11) + math.random() * 9
		local upSpd = (if isBoss then 22 else 13) + math.random() * 7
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
	emit3DSpatialAudio(headPos, Config.Audio.HeadshotElectricPop, 1.45, 1.12, 185, 2.8)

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

	TweenService:Create(flash, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(4.4, 4.4, 4.4),
		Transparency = 1,
	}):Play()
	task.delay(0.30, function()
		flash:Destroy()
	end)
end

local function playAlienDeathBurst(position: Vector3, archetype: Config.ZombieArchetype, wasHeadshot: boolean)
	local burstColor = getSpeciesColor(archetype)
	local isCol = (archetype.IsColossus == true)
	local groundPos = findGroundPosition(position)

	emit3DSpatialAudio(
		groundPos + Vector3.new(0, 1.2, 0),
		Config.Audio.AlienCoreExplosion,
		if isCol then 3.2 elseif archetype.IsBoss then 2.6 else 1.55,
		if isCol then 0.62 elseif archetype.IsBoss then 0.85 else (1.02 + math.random() * 0.14),
		if isCol then 360 else 215,
		3.8
	)
	if isCol then
		triggerSeismicShakeNear(groundPos, 280, 0.42)
	end

	spawnGroundShockRing(groundPos, 2.0, if isCol then 46.0 elseif archetype.IsBoss then 18.0 else 9.0, burstColor, if isCol then 0.72 elseif archetype.IsBoss then 0.48 else 0.36)

	local popPart = Instance.new("Part")
	popPart.Name = "AlienDeathPop"
	popPart.Shape = Enum.PartType.Ball
	popPart.Material = Enum.Material.Neon
	popPart.Color = if wasHeadshot then Color3.fromRGB(255, 224, 84) else burstColor
	popPart.Size = Vector3.new(2.0, 2.0, 2.0)
	popPart.Position = Vector3.new(position.X, math.max(groundPos.Y + 1.0, position.Y), position.Z)
	popPart.Anchored = true
	popPart.CanCollide = false
	popPart.CanQuery = false
	popPart.CanTouch = false
	popPart.Transparency = 0.12
	CollectionService:AddTag(popPart, "RayExclude")
	popPart.Parent = Workspace

	local targetRadius = if isCol then 34.0 elseif archetype.IsBoss then 14.0 else 7.4
	TweenService:Create(
		popPart,
		TweenInfo.new(if isCol then 0.58 else 0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.new(targetRadius, targetRadius, targetRadius), Transparency = 1 }
	):Play()
	task.delay(0.85, function()
		if popPart.Parent then
			popPart:Destroy()
		end
	end)

	spawnBouncingChitinShards(popPart.Position, burstColor, if isCol then 14 elseif archetype.IsBoss then 10 else 6, archetype.IsBoss)
end

local function triggerAlienRagdollAndOverload(model: Model, humanoid: Humanoid, root: BasePart, archetype: Config.ZombieArchetype)
	local wasHeadshot = (model:GetAttribute("LastDamageHeadshot") == true)
	local wasBlast = (model:GetAttribute("LastBlastKill") == true)
	local rawOrigin = model:GetAttribute("LastDamageOrigin")

	local now = os.clock()
	if archetype.IsBoss or (now - lastDeathAudioAt >= 0.14) then
		lastDeathAudioAt = now
		local pitch = if archetype.IsColossus
			then 0.52
			elseif archetype.IsBoss then 0.70
			elseif archetype.Id == "ArmoredZombie" then 0.86
			elseif archetype.Id == "RunnerZombie" then 1.28
			else 1.08
		emit3DSpatialAudio(root.Position + Vector3.new(0, 1.5, 0), Config.Audio.AlienDeathScreech, if archetype.IsBoss then 2.4 else 1.25, pitch, 240, 4.5)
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
	overloadHl.FillTransparency = 0.55
	overloadHl.OutlineColor = Color3.new(1, 1, 1)
	overloadHl.OutlineTransparency = 0.25
	overloadHl.DepthMode = Enum.HighlightDepthMode.Occluded
	overloadHl.Parent = model

	task.spawn(function()
		task.wait(if archetype.IsBoss then 0.75 else 0.52)
		if not model.Parent then
			return
		end
		local detonatePos = if upperTorso.Parent
			then upperTorso.Position
			elseif root.Parent then root.Position
			else Vector3.new(BASE_X, GROUND_Y + 1, BASE_Z)

		playAlienDeathBurst(detonatePos, archetype, wasHeadshot)

		TweenService:Create(overloadHl, TweenInfo.new(0.26), { FillTransparency = 1, OutlineTransparency = 1 }):Play()
		for _, desc in model:GetDescendants() do
			if desc:IsA("BasePart") then
				TweenService:Create(desc, TweenInfo.new(0.26, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
					Transparency = 1,
				}):Play()
			end
		end
		task.wait(0.30)
		if model.Parent then
			model:Destroy()
		end
	end)
end

local function attachAlienHealthBar(model: Model, archetype: Config.ZombieArchetype, humanoid: Humanoid)
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff

	local isCol = (archetype.IsColossus == true)
	local head = (if isCol
		then (model:FindFirstChild("AlienSculptedHead") or model:FindFirstChild("Head"))
		else (model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart"))) :: BasePart?
	if not head then
		return
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "ZombieHealthBar"
	bb.Adornee = head
	bb.Size = if isCol then UDim2.fromOffset(176, 16) elseif archetype.IsBoss then UDim2.fromOffset(112, 12) else UDim2.fromOffset(66, 9)
	bb.StudsOffset = Vector3.new(0, if isCol then 14.0 elseif archetype.IsBoss then 3.8 else 2.3, 0)
	bb.MaxDistance = if isCol then 360 elseif archetype.IsBoss then 210 else 135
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
	fill.BackgroundColor3 = if isCol
		then Color3.fromRGB(255, 132, 38)
		elseif archetype.IsBoss then Color3.fromRGB(255, 196, 58)
		else Color3.fromRGB(244, 88, 88)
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
		if archetype.IsBoss and model:GetAttribute("OwnsBossBar") == true then
			coreShared:SetAttribute("BossHP", math.max(0, math.floor(hp + 0.5)))
		end
	end)
end

local function nearestWallDirForPos(pos: Vector3): Config.AttackDirection
	local dx = pos.X - BASE_X
	local dz = pos.Z - BASE_Z
	if math.abs(dz) >= math.abs(dx) then
		return if dz < 0 then "North" else "South"
	else
		return if dx < 0 then "West" else "East"
	end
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
	local template = templates:FindFirstChild(archetype.Id) or templates:FindFirstChild("MutantBoss") or templates:FindFirstChild("WalkerZombie")
	if not template then
		onRemoved()
		return
	end

	local isCol = (archetype.IsColossus == true)
	local model = template:Clone()
	model.Name = archetype.Id
	model:SetAttribute("AttackDirection", attackDir)
	model:SetAttribute("IsBoss", archetype.IsBoss)
	model:SetAttribute("IsColossus", isCol)
	model:SetAttribute("Difficulty", diffDef.Id)
	model:SetAttribute("SpawnedServerTime", Workspace:GetServerTimeNow())

	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	humanoid.BreakJointsOnDeath = false
	if isCol then
		-- Prevent Humanoid AutomaticScalingEnabled from double-applying BodyHeightScale on top of Model:ScaleTo(5.25),
		-- set animated walk HipHeight=39.2 so talons sit flush at Y=1.45, and prevent building awnings from tipping the Titan!
		humanoid.AutomaticScalingEnabled = false
		for _, ch in humanoid:GetChildren() do
			if ch:IsA("NumberValue") then
				ch:Destroy()
			end
		end
		humanoid.HipHeight = 39.2
		humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
	end

	local hpScale, dmgScale, wallDmgScale, spdBonus = Config.getAlienScaleForStage(stageNum, diffDef.Id)
	local bossHpMult = if archetype.IsBoss then diffDef.BossHpMult else 1.0
	local maxHp = math.max(20, math.floor(archetype.MaxHealth * hpScale * bossHpMult + 0.5))
	local scaledAttackDmg = math.max(1, math.floor(archetype.AttackDamage * dmgScale + 0.5))
	local scaledWallDmg = math.max(1, math.floor(archetype.WallDamage * wallDmgScale + 0.5))
	local scaledRangedDmg = if archetype.RangedDamage > 0 then math.max(1, math.floor(archetype.RangedDamage * dmgScale + 0.5)) else 0

	humanoid.MaxHealth = maxHp
	humanoid.Health = maxHp
	local rawBaseSpd = if isCol
		then (archetype.WalkSpeed + math.min(1.6, spdBonus * 0.45))
		elseif stageNum == 1 then (math.min(archetype.WalkSpeed, 8.2) + diffDef.SpeedOffset * 0.65)
		else (archetype.WalkSpeed + spdBonus)
	local baseSpd = math.clamp(rawBaseSpd, 5.8, 22.0)
	humanoid.WalkSpeed = if isTutorialSlow then 4.6 else baseSpd

	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CollisionGroup = "Aliens"
			part:SetAttribute("HeadshotRadius", nil)
			if part.Name == "Head" or part.Name == "AlienSculptedHead" then
				part.CanQuery = true
				part:SetAttribute("IsHeadHitbox", true)
			end
		end
	end

	CollectionService:AddTag(model, NON_STATIC_TAG)
	if isTutorialSlow then
		model:SetAttribute("TutorialTarget", true)
	end

	local jitter = if isCol
		then Vector3.zero
		else Vector3.new((math.random() - 0.5) * 6.5, 0, (math.random() - 0.5) * 6.5)
	local groundPos = findGroundPosition(spawnPoint.Position + jitter)
	local rootYOffset = archetype.RootHeightOffset or (if isCol then 49.0 elseif archetype.IsBoss then 5.8 else 3.1)
	local escapeOrigin = Vector3.new(groundPos.X, GROUND_Y, groundPos.Z)
	local resolvedDir = nearestWallDirForPos(groundPos)
	model:SetAttribute("AttackDirection", resolvedDir)

	model:PivotTo(CFrame.lookAt(groundPos + Vector3.new(0, rootYOffset, 0), Vector3.new(BASE_X, groundPos.Y + rootYOffset, BASE_Z)))
	model.Parent = aliveFolder
	aliveCount += 1

	playAlienSpawnPortalVFX(groundPos, archetype, model, spawnIndex)

	if archetype.IsBoss then
		model:SetAttribute("BossDisplayName", archetype.DisplayName)
		-- Only ONE boss drives the top boss bar at a time (escorts never overwrite the Titan's bar).
		if coreShared:GetAttribute("BossActive") ~= true or isCol then
			for _, other in (aliveFolder :: Folder):GetChildren() do
				if other ~= model then
					other:SetAttribute("OwnsBossBar", nil)
				end
			end
			model:SetAttribute("OwnsBossBar", true)
			coreShared:SetAttribute("BossActive", true)
			coreShared:SetAttribute("BossName", archetype.DisplayName)
			coreShared:SetAttribute("BossMaxHP", maxHp)
			coreShared:SetAttribute("BossHP", maxHp)
		end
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
			local animScale = if isCol then math.clamp(speed / 16.5, 0.36, 0.72) else math.clamp(speed / 10.5, 0.5, 1.85)
			walkTrack:AdjustSpeed(animScale)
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
		if hitTrack and not isCol and not attacking and now - lastHitReact > DEFAULTS.HitReactCooldown then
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
		if archetype.IsBoss then
			-- Hand the boss bar to another living boss, or clear it if none remain.
			local nextBoss: Model? = nil
			local nextHum: Humanoid? = nil
			for _, other in (aliveFolder :: Folder):GetChildren() do
				if other ~= model and other:GetAttribute("IsBoss") == true then
					local oh = other:FindFirstChildOfClass("Humanoid")
					if oh and oh.Health > 0 then
						nextBoss = other :: Model
						nextHum = oh
						break
					end
				end
			end
			if not nextBoss then
				coreShared:SetAttribute("BossActive", false)
			elseif model:GetAttribute("OwnsBossBar") == true and nextHum then
				nextBoss:SetAttribute("OwnsBossBar", true)
				coreShared:SetAttribute("BossName", tostring(nextBoss:GetAttribute("BossDisplayName") or "ALIEN OVERLORD"))
				coreShared:SetAttribute("BossMaxHP", math.floor(nextHum.MaxHealth + 0.5))
				coreShared:SetAttribute("BossHP", math.floor(nextHum.Health + 0.5))
			end
			model:SetAttribute("OwnsBossBar", nil)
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
					local gotCash = PlayerProfile.awardRewards(p, 45, 22, true)
					Remotes.Toast:FireClient(p, string.format("POWER CRYSTAL SAVED! +$%d", gotCash), "Green")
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
			if isCol then
				-- Everyone in the squad celebrates and earns full Titan bounty!
				for _, p in getCityPlayers(true) do
					PlayerProfile.awardRewards(p, killCoins, killXP, true)
					Remotes.Toast:FireClient(p, "COLOSSAL OVERLORD TITAN DEFEATED! MASSIVE BOUNTY!", "Gold")
				end
			elseif killer and killer.Parent then
				PlayerProfile.awardRewards(killer, killCoins, killXP, true)
			else
				-- Base defenses (turrets, trench, mortar, copters) made the kill: share the bounty fairly.
				local squad = getCityPlayers(true)
				local share = math.max(1, math.floor(killCoins / math.max(1, #squad) + 0.5))
				for _, p in squad do
					PlayerProfile.awardRewards(p, share, killXP, true)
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

	-- Godzilla-Sized Overlord Titan Seismic Footstep Thread!
	if isCol then
		task.spawn(function()
			while humanoid.Health > 0 and model.Parent do
				task.wait(1.15)
				if humanoid.Health > 0 and model.Parent and not attacking and not wipePending then
					local flatVel = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
					if flatVel > 1.2 then
						local footPos = findGroundPosition(root.Position)
						emit3DSpatialAudio(footPos, Config.Audio.BossGroundSlam, 1.55, 0.58, 280, 2.2)
						spawnGroundShockRing(footPos, 4.0, 18.0, Color3.fromRGB(255, 132, 48), 0.34)
						triggerSeismicShakeNear(footPos, 210, 0.16)
					end
				end
			end
		end)
	end

	-- AI Combat Thread
	task.spawn(function()
		local lastAttack = 0
		local lastRanged = os.clock() - math.random() * 1.8
		-- Stuck watchdog: an alien that makes no progress for a while is nudged toward the base, and
		-- removed as a last resort, so a wave can never hang on "1 ALIEN LEFT".
		local lastProgressPos = root.Position
		local lastProgressAt = os.clock()
		local stuckNudges = 0

		while humanoid.Health > 0 and model.Parent do
			if wipePending then
				lastProgressAt = os.clock()
				humanoid:MoveTo(root.Position)
				task.wait(0.25)
				continue
			end

			local now = os.clock()
			if (root.Position - lastProgressPos).Magnitude > 2.5 or attacking then
				lastProgressPos = root.Position
				lastProgressAt = now
			end
			if now - lastProgressAt > 16 then
				stuckNudges += 1
				if stuckNudges >= 4 then
					model:Destroy()
					return
				end
				local toVault = Vector3.new(BASE_X - root.Position.X, 0, BASE_Z - root.Position.Z)
				local stepDir = if toVault.Magnitude > 1 then toVault.Unit else Vector3.new(0, 0, 1)
				local nudgeTarget = root.Position + stepDir * math.min(14, math.max(4, toVault.Magnitude - 30))
				local ground = findGroundPosition(Vector3.new(nudgeTarget.X, GROUND_Y + 2, nudgeTarget.Z))
				model:PivotTo(CFrame.lookAt(ground + Vector3.new(0, rootYOffset, 0), Vector3.new(BASE_X, ground.Y + rootYOffset, BASE_Z)))
				lastProgressPos = root.Position
				lastProgressAt = now
			end
			local carriedSocket = tonumber(model:GetAttribute("CarriedCrystalSocket"))
			local isCarrying = (carriedSocket ~= nil and carriedSocket > 0)

			local lvls = ShelterState.getLevels()
			local _, _, thiefTetherMult = Config.getCoreBonuses(lvls.CoreLevel)
			local slowUntil = tonumber(model:GetAttribute("SlowUntil")) or 0
			local rawSlow = if now < slowUntil then (tonumber(model:GetAttribute("SlowMult")) or 0.5) else 1.0
			local slowMult = if isCol then math.max(0.65, rawSlow) else rawSlow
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
				lastProgressAt = now
				humanoid:MoveTo(root.Position)
				root.CFrame = CFrame.lookAt(root.Position, Vector3.new(BASE_X, root.Position.Y, BASE_Z))
				task.wait(0.2)
				continue
			end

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

			local groundSearchOrigin = if isCol then Vector3.new(root.Position.X, GROUND_Y + 3.0, root.Position.Z) else root.Position
			local rangedMaxDist = if isCol then 125 else 64
			if scaledRangedDmg > 0 and (now - lastRanged) >= archetype.RangedCooldown and distFromVault <= rangedMaxDist then
				local roofTarget = findNearestStandingPlayer(groundSearchOrigin, if isCol then 135 else 74)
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
						fireOverlordVoidVolley(model, humanoid, root, roofTarget.root, scaledRangedDmg, isCol)
					else
						fireVenomAcidGlob(model, humanoid, root, roofTarget.root.Position + Vector3.new(0, 0.4, 0), scaledRangedDmg, nil)
					end
					attacking = false
					continue
				elseif not ShelterState.isSideBreached(resolvedDir) and distFromVault <= 44 and distFromVault >= 29 and not archetype.IsBoss then
					lastRanged = now
					attacking = true
					local _, wallHitPos = ShelterState.getWallAttackSpot(resolvedDir, spawnIndex)
					humanoid:MoveTo(root.Position)
					root.CFrame = CFrame.lookAt(root.Position, Vector3.new(wallHitPos.X, root.Position.Y, wallHitPos.Z))
					if attackTrack then
						attackTrack:Play(0.08)
					end
					fireVenomAcidGlob(model, humanoid, root, wallHitPos, scaledRangedDmg, resolvedDir)
					attacking = false
					continue
				end
			end

			local detectRange = if isCol then 28.0 elseif archetype.Id == "RunnerZombie" then 11.5 else 10.0
			local triggerRange = if isCol then archetype.AttackRange elseif archetype.Id == "RunnerZombie" then (archetype.AttackRange + 3.2) else archetype.AttackRange
			local groundDefender = findNearestStandingPlayer(groundSearchOrigin, detectRange)
			local maxVertGap = if isCol then 64.0 else 3.9
			if groundDefender and math.abs(groundDefender.root.Position.Y - root.Position.Y) <= maxVertGap then
				local flatDistPlayer = Vector3.new(groundDefender.root.Position.X - root.Position.X, 0, groundDefender.root.Position.Z - root.Position.Z).Magnitude
				if flatDistPlayer <= triggerRange then
					lastProgressAt = now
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
									local hitReach = if isCol
										then archetype.AttackHitRange
										elseif isHeavySlam then (archetype.AttackHitRange + 1.8)
										else (archetype.AttackHitRange + 1.0)
									local curFlat = Vector3.new(groundDefender.root.Position.X - root.Position.X, 0, groundDefender.root.Position.Z - root.Position.Z).Magnitude
									if curFlat <= hitReach then
										damagePlayerWithFeedback(
											groundDefender.player,
											groundDefender.humanoid,
											scaledAttackDmg,
											impactPos,
											if isHeavySlam then "HeavySlam" else "ClawSlash"
										)
									end
								end
							end
						)
						attacking = false
					end
					task.wait(0.16)
					continue
				elseif not isCol then
					humanoid:MoveTo(groundDefender.root.Position)
					task.wait(0.18)
					continue
				end
			end

			-- Godzilla Colossus stops outside the 50x50 stronghold perimeter and batters the walls with colossal seismic slams!
			local wallStandExtra = if isCol then 14.0 else 0.0
			if isCol or (not ShelterState.isSideBreached(resolvedDir) and distFromVault >= (Config.Fortress.WallHalfSpan - 1.5)) then
				local wallStandPos, wallHitPos = ShelterState.getWallAttackSpot(resolvedDir, spawnIndex, wallStandExtra)
				local distToSlot = Vector3.new(wallStandPos.X - root.Position.X, 0, wallStandPos.Z - root.Position.Z).Magnitude
				local slotReach = if isCol then 10.5 else 4.5

				if distToSlot <= slotReach then
					lastProgressAt = now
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
								if humanoid.Health > 0 then
									if not ShelterState.isSideBreached(resolvedDir) then
										ShelterState.damageSideWall(resolvedDir, scaledWallDmg, impactPos, isHeavySlam)
									elseif isCol then
										-- If this wall is already breached, seismic shockwave damages adjacent intact walls or defenders!
										for _, altDir in { "North" :: Config.AttackDirection, "South", "East", "West" } do
											if not ShelterState.isSideBreached(altDir) then
												ShelterState.damageSideWall(altDir, math.floor(scaledWallDmg * 0.65), impactPos, true)
												break
											end
										end
									end
								end
							end
						)
						attacking = false
					end
					task.wait(0.18)
				else
					humanoid:MoveTo(wallStandPos)
					task.wait(0.26)
				end
				continue
			end

			local availCrystal = ShelterState.getAvailableVaultCrystal()
			if availCrystal ~= nil and archetype.CanStealCrystal then
				if distFromVault <= Config.Fortress.VaultGrabRadius then
					lastProgressAt = now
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

-- Dynamic Varied Species Composition per Wave (randomized weighted pools + wave themes instead of static modulo!)
local function buildVariedWaveRoster(
	stage: number,
	total: number,
	hasBoss: boolean,
	hasColossus: boolean,
	activeDifficulty: Config.DifficultyId
): { string }
	local diffDef = Config.getDifficulty(activeDifficulty)
	local roster: { string } = {}

	-- Pick a dynamic tactical theme for this wave so waves feel distinct and unpredictable!
	local themeIdx = ((stage * 3 + math.random(0, 3)) % 5)
	-- 0: Balanced Mixed, 1: Raptor Blitz, 2: Armored Breakers, 3: Spitter Barrage, 4: Raider Swarm
	local wWalker = 36
	local wRunner = if stage >= 2 then 28 else 14
	local wArmored = if stage >= diffDef.VanguardStartWave then 18 else 0
	local wToxic = if stage >= diffDef.SpitterStartWave then 18 else 0

	if stage >= 3 then
		if themeIdx == 1 then
			wRunner += 28
		elseif themeIdx == 2 and wArmored > 0 then
			wArmored += 24
		elseif themeIdx == 3 and wToxic > 0 then
			wToxic += 24
		elseif themeIdx == 4 then
			wRunner += 15
			wWalker += 15
		end
	end

	local poolSum = math.max(1, wWalker + wRunner + wArmored + wToxic)

	for i = 1, total do
		if stage == 1 and diffDef.Id == "Easy" then
			table.insert(roster, if i == total then "RunnerZombie" else "WalkerZombie")
		else
			local r = math.random() * poolSum
			if r <= wWalker then
				table.insert(roster, "WalkerZombie")
			elseif r <= (wWalker + wRunner) then
				table.insert(roster, "RunnerZombie")
			elseif r <= (wWalker + wRunner + wArmored) then
				table.insert(roster, "ArmoredZombie")
			else
				table.insert(roster, "ToxicZombie")
			end
		end
	end

	-- Inject Bosses & Godzilla-Sized Colossal Overlord Titans!
	if hasColossus then
		-- Spawn the Godzilla-Sized Colossal Overlord Titan early-mid wave so players fight it while fending off raiders!
		local titanSlot = math.clamp(math.floor(total * 0.35), 2, total)
		roster[titanSlot] = "ColossusOverlord"
		roster[total] = "MutantBoss" -- Escort Lieutenant Overlord at climax!
		if stage >= diffDef.TwinBossWave and total >= 12 then
			roster[math.clamp(math.floor(total * 0.75), 4, total - 1)] = "ColossusOverlord"
		end
	elseif hasBoss then
		roster[total] = "MutantBoss"
		if stage >= diffDef.TwinBossWave and total >= 8 then
			roster[math.floor(total * 0.5)] = "MutantBoss"
		end
	end

	return roster
end

-- Builds a shuffled non-repeating sequence of street spawn nodes across active directions!
local function buildShuffledSpawnPlan(
	total: number,
	activeDirs: { Config.AttackDirection },
	spawnsByDir: { [string]: { BasePart } },
	overlordSpawns: { BasePart },
	roster: { string }
): { { Point: BasePart, Dir: Config.AttackDirection } }
	local candidatePool: { { Point: BasePart, Dir: Config.AttackDirection } } = {}
	for _, dir in activeDirs do
		local list = spawnsByDir[dir]
		if list then
			for _, pt in list do
				table.insert(candidatePool, { Point = pt, Dir = dir })
			end
		end
	end

	local plan: { { Point: BasePart, Dir: Config.AttackDirection } } = {}
	if #candidatePool == 0 then
		return plan
	end

	local bag: { { Point: BasePart, Dir: Config.AttackDirection } } = {}
	local lastPicked: BasePart? = nil

	for i = 1, total do
		local archId = roster[i]
		if archId == "ColossusOverlord" and #overlordSpawns > 0 then
			local oPt = overlordSpawns[math.random(1, #overlordSpawns)]
			table.insert(plan, { Point = oPt, Dir = nearestWallDirForPos(oPt.Position) })
			continue
		end

		if #bag == 0 then
			bag = table.clone(candidatePool)
			-- Fisher-Yates shuffle!
			for j = #bag, 2, -1 do
				local k = math.random(1, j)
				bag[j], bag[k] = bag[k], bag[j]
			end
			if #bag > 1 and bag[#bag].Point == lastPicked then
				bag[1], bag[#bag] = bag[#bag], bag[1]
			end
		end

		local entry = table.remove(bag) :: { Point: BasePart, Dir: Config.AttackDirection }
		lastPicked = entry.Point
		table.insert(plan, entry)
	end

	return plan
end

local function clearAllAliens()
	for _, child in (aliveFolder :: Folder):GetChildren() do
		-- Silently put back any crystal a thief was carrying (no "CRYSTAL SAVED" bonus during a reset).
		local sock = tonumber(child:GetAttribute("CarriedCrystalSocket"))
		if sock and sock > 0 then
			child:SetAttribute("CarriedCrystalSocket", nil)
			ShelterState.returnCrystal(sock)
		end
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

	wipePromptHoldUntil = 0
	local sec = 10
	while sec >= 1 do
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
		-- The countdown pauses while a player has the Robux purchase window open.
		if os.clock() >= wipePromptHoldUntil then
			sec -= 1
		end
	end
	wipePromptHoldUntil = 0

	local saved = wipeSecondChanceBought
	wipePending = false
	wipeSecondChanceBought = false
	wipeForceSkip = false

	if saved then
		return true
	end

	clearAllAliens()
	-- In a private squad match server there is no working lobby, so the squad stays together in the city
	-- and restarts from its checkpoint after a calm pause (they press START when ready).
	local stayInCity = (coreShared:GetAttribute("IsReservedMatchServer") == true)
	if stayInCity then
		checkpointPausePending = true
	end
	for slotIdx, p in getCityPlayers(true) do
		Remotes.WipePrompt:FireClient(p, { Closed = true })
		p:SetAttribute("IsDowned", false)
		p:SetAttribute("IsSprinting", false)
		if not stayInCity then
			p:SetAttribute("Location", "Hangar")
		end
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
			if stayInCity then
				c:PivotTo(cityDeploySpawn.CFrame * CFrame.new(((slotIdx - 1) % 4 - 1.5) * 2.4, 0.5, 0))
			else
				c:PivotTo(hangarSpawn.CFrame + Vector3.new((p.UserId % 4 - 1.5) * 3.0, 3.2, 0))
			end
		end
		PlayerProfile.applyCharacterLoadout(p)
		Remotes.Toast:FireClient(p, string.format("BACK TO CHECKPOINT WAVE %d - CASH & GEAR KEPT. REBUILD YOUR BASE!", cp), "Gold")
	end
	ShelterState.resetForNewRun()
	return false
end

-- ============================================================================
-- MAIN 360° HORDE WAVE LOOP WITH DYNAMIC SPAWNS & GODZILLA OVERLORD WAVES!
-- ============================================================================
task.spawn(function()
	local spawnsByDir: { [string]: { BasePart } } = {
		North = {},
		South = {},
		West = {},
		East = {},
	}
	local overlordSpawns: { BasePart } = {}

	local function reloadSpawnPoints()
		for dirName in spawnsByDir do
			table.clear(spawnsByDir[dirName])
			local sub = spawnFoldersRoot:FindFirstChild(dirName)
			if sub then
				for _, ch in sub:GetChildren() do
					if ch:IsA("BasePart") then
						table.insert(spawnsByDir[dirName], ch)
					end
				end
			end
		end
		table.clear(overlordSpawns)
		local ovSub = spawnFoldersRoot:FindFirstChild("Overlord")
		if ovSub then
			for _, ch in ovSub:GetChildren() do
				if ch:IsA("BasePart") then
					table.insert(overlordSpawns, ch)
				end
			end
		end
		if #overlordSpawns == 0 then
			for _, dirName in { "North", "South", "East", "West" } do
				local first = spawnsByDir[dirName][1]
				if first then
					table.insert(overlordSpawns, first)
				end
			end
		end
	end
	reloadSpawnPoints()

	if coreShared:GetAttribute("Difficulty") == nil then
		coreShared:SetAttribute("Difficulty", Config.DefaultDifficulty)
	end
	coreShared:SetAttribute("NextWaveNumber", 1)
	setWaveBeaconReady(false, 1)
	setStageAttributes("WaitingInHangar", 1, 0, 0, "NORTH APPROACH")

	while true do
		local cityAll = getCityPlayers(true)
		if #cityAll == 0 then
			if anyPlayerAssignedToCity() then
				-- Everyone is respawning for a moment: keep the run, don't reset it.
				task.wait(0.25)
				continue
			end
			clearAllAliens()
			manualNextWaveRequested = false
			setWaveBeaconReady(false, 1)
			setStageAttributes("WaitingInHangar", 1, 0, 0, "NORTH APPROACH")
			task.wait(0.25)
			continue
		end

		-- Private squad server: wait (max ~15s) until every squad member who launched together has arrived.
		if coreShared:GetAttribute("SquadAssembling") == true then
			setStageAttributes("Assembling", 1, 0, 0, "SQUAD ARRIVING")
			task.wait(0.25)
			continue
		end

		-- After a wipe inside a private squad server: calm pause at the checkpoint until a player presses START.
		if checkpointPausePending then
			checkpointPausePending = false
			local cpStage = 1
			for _, p in cityAll do
				local prof = PlayerProfile.get(p)
				if prof and prof.CurrentStage > cpStage then
					cpStage = prof.CurrentStage
				end
			end
			manualNextWaveRequested = false
			manualNextWaveStarterName = ""
			coreShared:SetAttribute("NextWaveNumber", cpStage)
			setStageAttributes("CheckpointReady", cpStage, 0, 0, "CHECKPOINT")
			setWaveBeaconReady(true, cpStage)
			while not manualNextWaveRequested and #getCityPlayers(true) > 0 do
				task.wait(0.15)
			end
			setWaveBeaconReady(false, cpStage)
			if #getCityPlayers(true) == 0 then
				continue
			end
			cityAll = getCityPlayers(true)
		end

		reloadSpawnPoints()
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
		local waveRoster = buildVariedWaveRoster(
			activeStage,
			stageDef.TotalZombies,
			stageDef.HasBoss,
			stageDef.HasColossusOverlord,
			activeDifficulty
		)
		local spawnPlan = buildShuffledSpawnPlan(
			stageDef.TotalZombies,
			activeDirs,
			spawnsByDir,
			overlordSpawns,
			waveRoster
		)

		local remaining = stageDef.TotalZombies
		local spawned = 0
		manualNextWaveRequested = false
		setWaveBeaconReady(false, activeStage + 1)
		coreShared:SetAttribute("NextWaveNumber", activeStage + 1)
		setStageAttributes("Fighting", activeStage, remaining, stageDef.TotalZombies, stageDef.DirectionTag)

		for _, p in cityAll do
			if stageDef.HasColossusOverlord then
				Remotes.Toast:FireClient(p, string.format("WARNING! WAVE %d: GODZILLA-CLASS OVERLORD TITAN APPROACHING!", activeStage), "Red")
			elseif stageDef.HasBoss then
				Remotes.Toast:FireClient(p, string.format("WAVE %d: 360 HORDE + ALIEN OVERLORD BOSS!", activeStage), "Red")
			elseif #activeDirs >= 2 then
				Remotes.Toast:FireClient(p, string.format("WAVE %d: %s — CHECK MINI-MAP!", activeStage, stageDef.DirectionTag), "Gold")
			end
		end

		task.wait(0.75)
		local abortedByWipe = false

		while remaining > 0 do
			local present = getCityPlayers(true)
			if #present == 0 then
				if anyPlayerAssignedToCity() then
					task.wait(0.25)
					continue
				end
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
				local archId = waveRoster[spawned] or "WalkerZombie"
				local planEntry = spawnPlan[spawned]
				local slowFirst = (needsTutorialSlow and activeStage == 1 and spawned == 1)

				if planEntry and planEntry.Point then
					if archId == "ColossusOverlord" then
						for _, p in getCityPlayers(true) do
							Remotes.Toast:FireClient(p, string.format("COLOSSAL OVERLORD TITAN SPOTTED (%s AVENUE)!", string.upper(planEntry.Dir)), "Red")
						end
					end
					local spawnOk, spawnErr = pcall(spawnWaveAlien, archId, activeStage, activeDifficulty, spawned, planEntry.Point, planEntry.Dir, slowFirst, function()
						remaining = math.max(0, remaining - 1)
						setStageAttributes("Fighting", activeStage, remaining, stageDef.TotalZombies, stageDef.DirectionTag)
					end)
					if not spawnOk then
						warn("[AlienService] spawn failed:", spawnErr)
						remaining = math.max(0, remaining - 1)
						setStageAttributes("Fighting", activeStage, remaining, stageDef.TotalZombies, stageDef.DirectionTag)
					end
				else
					remaining = math.max(0, remaining - 1)
				end

				local rawGap = if activeStage == 1
					then 0.95
					elseif activeStage <= 3 then 0.68
					else math.max(0.34, 0.64 - activeStage * 0.025)
				local jitterMult = 0.82 + math.random() * 0.36
				local spawnGap = math.clamp(rawGap * diffDef.SpawnGapMult * jitterMult, 0.24, 1.45)
				task.wait(spawnGap)
			else
				task.wait(0.18)
			end
		end

		if not abortedByWipe and #getCityPlayers(true) > 0 then
			local postStanding = getCityPlayers(false)
			local postCrystals = ShelterState.getTotalRemainingCrystals()
			if postCrystals <= 0 or #postStanding == 0 then
				local reason = if postCrystals <= 0 then "ALL 8 POWER CRYSTALS STOLEN!" else "ALL DEFENDERS DOWN!"
				local rescued = runWipeSecondChanceSequence(activeStage, reason)
				if not rescued then
					abortedByWipe = true
				end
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
					end
				end
				PlayerProfile.applyCharacterLoadout(p)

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
						local cpMsg = if stageDef.HasBoss
							then string.format("BOSS DEFEATED! CHECKPOINT WAVE %d UNLOCKED!", newCP)
							else string.format("CHECKPOINT WAVE %d UNLOCKED!", newCP)
						Remotes.Toast:FireClient(p, cpMsg, "Gold")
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

			while not manualNextWaveRequested do
				if #getCityPlayers(true) == 0 then
					break
				end
				task.wait(0.15)
			end

			setWaveBeaconReady(false, nextWaveNum)

			if #getCityPlayers(true) > 0 and manualNextWaveRequested then
				emit3DSpatialAudio(Vector3.new(BASE_X, DECK_Y + 3, BASE_Z), Config.Audio.StrongholdPowerUp, 1.4, 1.12, 220, 4.0)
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

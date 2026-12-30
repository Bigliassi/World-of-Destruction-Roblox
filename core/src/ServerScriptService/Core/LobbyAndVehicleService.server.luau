--!strict
-- Manages Hangar <-> Shelter Base deployment, 3D Auto-Sentry Turret targeting & laser fire,
-- Electric Shock Grid + Shelter Medic healing aura, and 3D parabolic Grenade throwing & explosions.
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
local ShelterState = require(script.Parent.ShelterState)

local coreWorld = Workspace:WaitForChild("Core")
local hangarStage = coreWorld:WaitForChild("HangarStage")
local hangarSpawn = hangarStage:WaitForChild("HangarSpawn") :: BasePart
local cityDeploySpawn = coreWorld:WaitForChild("CityDeploySpawn") :: BasePart
local grenadeTemplates = ServerStorage:WaitForChild("GrenadeTemplates")

local deployCooldown: { [Player]: number } = {}
local grenadeCooldowns: { [Player]: number } = {}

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

local function sendToHangar(player: Player)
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

	ShelterState.rebuildFromPlayers(false)
	if ShelterState.isBreached() then
		ShelterState.repairFull()
	end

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
		character:PivotTo(cityDeploySpawn.CFrame * CFrame.new(idx * 2.8, 0.5, 0))
	end
	PlayerProfile.applyCharacterLoadout(player)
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

-- 3D Parabolic Grenade Throwing & AoE Explosions (Frag / Cryo Freeze / Plasma Cluster)
local function detonateGrenade(player: Player, grenadeDef: Config.GrenadeDef, hitPos: Vector3, dmgMultiplier: number)
	local blastColor = if grenadeDef.Id == "CryoGrenade"
		then Color3.fromRGB(82, 232, 255)
		elseif grenadeDef.Id == "PlasmaGrenade" then Color3.fromRGB(255, 198, 64)
		else Color3.fromRGB(255, 128, 52)

	local sphere = Instance.new("Part")
	sphere.Name = "GrenadeBlast"
	sphere.Shape = Enum.PartType.Ball
	sphere.Material = Enum.Material.Neon
	sphere.Color = blastColor
	sphere.Size = Vector3.new(2.2, 2.2, 2.2)
	sphere.Position = hitPos + Vector3.new(0, 0.8, 0)
	sphere.Anchored = true
	sphere.CanCollide = false
	sphere.CanQuery = false
	sphere.CanTouch = false
	sphere.Transparency = 0.18
	CollectionService:AddTag(sphere, "RayExclude")
	sphere.Parent = Workspace

	local particles = Instance.new("ParticleEmitter")
	particles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	particles.Color = ColorSequence.new(blastColor, Color3.new(1, 1, 1))
	particles.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.1),
		NumberSequenceKeypoint.new(1, 0),
	})
	particles.Lifetime = NumberRange.new(0.35, 0.7)
	particles.Speed = NumberRange.new(16, 34)
	particles.SpreadAngle = Vector2.new(180, 180)
	particles.Rate = 0
	particles.Parent = sphere
	particles:Emit(36)

	local diam = grenadeDef.Radius * 1.65
	TweenService:Create(sphere, TweenInfo.new(0.36, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(diam, diam, diam),
		Transparency = 1,
	}):Play()
	task.delay(0.75, function()
		sphere:Destroy()
	end)

	local finalDamage = math.floor(grenadeDef.Damage * dmgMultiplier + 0.5)
	local aliensFolder = Workspace:FindFirstChild("Aliens")
	if aliensFolder then
		local now = os.clock()
		for _, zombie in aliensFolder:GetChildren() do
			if not zombie:IsA("Model") then
				continue
			end
			local zHum = zombie:FindFirstChildOfClass("Humanoid")
			local zRoot = zombie:FindFirstChild("HumanoidRootPart") :: BasePart?
			if zHum and zRoot and zHum.Health > 0 then
				local dist = (zRoot.Position - hitPos).Magnitude
				if dist <= grenadeDef.Radius then
					local falloff = math.clamp(1.15 - (dist / (grenadeDef.Radius * 1.5)), 0.55, 1.0)
					zombie:SetAttribute("LastDamagerUserId", player.UserId)
					if grenadeDef.SlowPct > 0 and grenadeDef.SlowDuration > 0 then
						zombie:SetAttribute("SlowMult", math.clamp(1 - grenadeDef.SlowPct, 0.25, 1))
						zombie:SetAttribute("SlowUntil", now + grenadeDef.SlowDuration)
					end
					zHum:TakeDamage(math.floor(finalDamage * falloff + 0.5))
				end
			end
		end
	end

	local prof = PlayerProfile.get(player)
	if prof and prof.TutorialStep < 2 then
		prof.TutorialStep = 2
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
	end

	-- Plasma Cluster secondary sub-munitions!
	if grenadeDef.ClusterCount > 0 then
		for i = 1, grenadeDef.ClusterCount do
			local angle = (i / grenadeDef.ClusterCount) * math.pi * 2
			local subPos = hitPos + Vector3.new(math.cos(angle) * 5.5, 0.5, math.sin(angle) * 5.5)
			task.delay(0.18 + i * 0.05, function()
				local spark = Instance.new("Part")
				spark.Shape = Enum.PartType.Ball
				spark.Material = Enum.Material.Neon
				spark.Color = Color3.fromRGB(196, 112, 255)
				spark.Size = Vector3.new(1.5, 1.5, 1.5)
				spark.Position = subPos
				spark.Anchored = true
				spark.CanCollide = false
				spark.CanQuery = false
				spark.CanTouch = false
				CollectionService:AddTag(spark, "RayExclude")
				spark.Parent = Workspace
				TweenService:Create(spark, TweenInfo.new(0.28), { Size = Vector3.new(9, 9, 9), Transparency = 1 }):Play()
				task.delay(0.32, function()
					spark:Destroy()
				end)

				local af = Workspace:FindFirstChild("Aliens")
				if af then
					for _, z in af:GetChildren() do
						local zh = z:IsA("Model") and z:FindFirstChildOfClass("Humanoid")
						local zr = z:IsA("Model") and z:FindFirstChild("HumanoidRootPart") :: BasePart?
						if zh and zr and zh.Health > 0 and (zr.Position - subPos).Magnitude <= 8.5 then
							z:SetAttribute("LastDamagerUserId", player.UserId)
							zh:TakeDamage(math.floor(finalDamage * 0.35 + 0.5))
						end
					end
				end
			end)
		end
	end
end

Remotes.GrenadeAction.OnServerEvent:Connect(function(player: Player, rawOrigin: any, rawDir: any)
	if (player:GetAttribute("Location") or "Hangar") ~= "City" then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not humanoid or not root or humanoid.Health <= 0 then
		return
	end

	local data = PlayerProfile.get(player)
	local grenadeId = if data then data.EquippedGrenade else "FragGrenade"
	local grenadeDef = Config.getGrenade(grenadeId) or Config.Grenades[1]
	local now = os.clock()
	local readyAt = grenadeCooldowns[player] or 0
	if now < readyAt - 0.15 then
		return
	end
	grenadeCooldowns[player] = now + grenadeDef.Cooldown
	player:SetAttribute("GrenadeReadyAt", Workspace:GetServerTimeNow() + grenadeDef.Cooldown)

	local startPos = root.Position + Vector3.new(0, 1.8, 0) + root.CFrame.LookVector * 1.4
	if typeof(rawOrigin) == "Vector3" and (rawOrigin - root.Position).Magnitude <= 12 then
		startPos = rawOrigin
	end
	local aimDir = root.CFrame.LookVector
	if typeof(rawDir) == "Vector3" and rawDir.Magnitude > 0.05 then
		aimDir = rawDir.Unit
	end

	local template = grenadeTemplates:FindFirstChild(grenadeDef.Id) or grenadeTemplates:FindFirstChild("FragGrenade")
	if not template then
		return
	end
	local proj = template:Clone()
	proj.Name = "ActiveGrenade_" .. grenadeDef.Id
	local c, _ = proj:GetBoundingBox()
	proj.WorldPivot = CFrame.new(c.Position)
	proj:ScaleTo(proj:GetScale() * 1.35)
	for _, p in proj:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			CollectionService:AddTag(p, "RayExclude")
		end
	end
	proj:PivotTo(CFrame.new(startPos))
	proj.Parent = Workspace

	local pwrLv = if data then (data.Upgrades.BlasterPower or 0) else 0
	local dmgMult = 1 + pwrLv * 0.20

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { character, proj }

	task.spawn(function()
		local pos = startPos
		local vel = aimDir * 66 + Vector3.new(0, 16, 0)
		local gravity = Vector3.new(0, -92, 0)
		local elapsed = 0
		local spin = 0

		while elapsed < 1.15 and proj.Parent do
			local dt = RunService.Heartbeat:Wait()
			elapsed += dt
			spin += dt * 11
			vel += gravity * dt
			local step = vel * dt
			local hit = Workspace:Raycast(pos, step, rayParams)
			if hit then
				pos = hit.Position
				proj:PivotTo(CFrame.new(pos) * CFrame.Angles(spin, spin * 0.6, 0))
				break
			end
			pos += step
			proj:PivotTo(CFrame.new(pos) * CFrame.Angles(spin, spin * 0.6, 0))
		end

		if proj.Parent then
			proj:Destroy()
		end
		if player.Parent then
			detonateGrenade(player, grenadeDef, pos, dmgMult)
		end
	end)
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
Players.PlayerRemoving:Connect(function(p: Player)
	deployCooldown[p] = nil
	grenadeCooldowns[p] = nil
end)

-- Auto-Sentry Turrets + Electric Shock Grid + Shelter Medic Regen Aura Loop
local lastLeftShot = 0
local lastRightShot = 0
local lastAuraTick = 0

local function fireTurretAtZombie(turretModel: Model, level: number, trackKey: "LeftTurret" | "RightTurret", techLv: number, beamColor: Color3): boolean
	local aliensFolder = Workspace:FindFirstChild("Aliens")
	if not aliensFolder then
		return false
	end

	local pivotPos = turretModel:GetPivot().Position
	local bestZombie: Model? = nil
	local bestHum: Humanoid? = nil
	local bestRoot: BasePart? = nil
	local bestDist = 138

	for _, z in aliensFolder:GetChildren() do
		if z:IsA("Model") and z:GetAttribute("TutorialTarget") ~= true then
			local zh = z:FindFirstChildOfClass("Humanoid")
			local zr = z:FindFirstChild("HumanoidRootPart") :: BasePart?
			if zh and zr and zh.Health > 0 then
				local d = (zr.Position - pivotPos).Magnitude
				if d < bestDist then
					bestDist = d
					bestZombie = z
					bestHum = zh
					bestRoot = zr
				end
			end
		end
	end

	if not bestZombie or not bestHum or not bestRoot then
		return false
	end

	-- Smoothly aim 3D SentryTurret horizontally toward target zombie!
	local flatAim = Vector3.new(bestRoot.Position.X, pivotPos.Y, bestRoot.Position.Z)
	if (flatAim - pivotPos).Magnitude > 0.2 then
		turretModel:PivotTo(CFrame.lookAt(pivotPos, flatAim))
	end

	local muzzleOrigin = pivotPos + (flatAim - pivotPos).Unit * 1.45 + Vector3.new(0, 0.45, 0)
	local targetHit = bestRoot.Position + Vector3.new(0, 0.6, 0)
	local dist = (targetHit - muzzleOrigin).Magnitude

	local beam = Instance.new("Part")
	beam.Name = "SentryLaser"
	beam.Size = Vector3.new(0.18, 0.18, dist)
	beam.Material = Enum.Material.Neon
	beam.Color = beamColor
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanQuery = false
	beam.CanTouch = false
	beam.CFrame = CFrame.lookAt((muzzleOrigin + targetHit) * 0.5, targetHit)
	CollectionService:AddTag(beam, "RayExclude")
	beam.Parent = Workspace

	TweenService:Create(beam, TweenInfo.new(0.09), { Transparency = 1 }):Play()
	task.delay(0.11, function()
		beam:Destroy()
	end)

	local dmgTable = Config.ShelterTurretDamage[trackKey]
	local baseDmg = (dmgTable and dmgTable[level]) or 18
	local dmg = math.floor(baseDmg * (1 + techLv * 0.25) + 0.5)

	local cityPlayers = getActiveCityPlayers()
	if #cityPlayers > 0 then
		bestZombie:SetAttribute("LastDamagerUserId", cityPlayers[1].UserId)
	end
	bestHum:TakeDamage(dmg)
	return true
end

RunService.Heartbeat:Connect(function()
	local cityPlayers = getActiveCityPlayers()
	if #cityPlayers == 0 then
		return
	end

	local now = os.clock()
	local lvls = ShelterState.getLevels()
	local leftModel, rightModel = ShelterState.getTurretModels()

	if leftModel and leftModel.Parent and lvls.LeftTurret > 0 then
		local interval = Config.ShelterTurretInterval.LeftTurret[lvls.LeftTurret] or 0.6
		if now - lastLeftShot >= interval then
			if fireTurretAtZombie(leftModel, lvls.LeftTurret, "LeftTurret", lvls.TechLevel, Color3.fromRGB(78, 224, 255)) then
				lastLeftShot = now
			else
				lastLeftShot = now - interval * 0.7
			end
		end
	end

	if rightModel and rightModel.Parent and lvls.RightTurret > 0 then
		local interval = Config.ShelterTurretInterval.RightTurret[lvls.RightTurret] or 0.55
		if now - lastRightShot >= interval then
			if fireTurretAtZombie(rightModel, lvls.RightTurret, "RightTurret", lvls.TechLevel, Color3.fromRGB(255, 198, 72)) then
				lastRightShot = now
			else
				lastRightShot = now - interval * 0.7
			end
		end
	end

	-- 2 Hz Shock Trap & Shelter Medic Regen tick
	if now - lastAuraTick >= 0.5 then
		lastAuraTick = now

		-- Heal defenders standing inside the Shelter Base (X = 335..369, Z = 299..324)
		local healPerSec = Config.ShelterHealPerSec[lvls.ShockTrap + 1] or 4
		local healTick = healPerSec * 0.5
		for _, p in cityPlayers do
			local c = p.Character
			local h = c and c:FindFirstChildOfClass("Humanoid")
			local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
			if h and r and h.Health > 0 and h.Health < h.MaxHealth then
				if r.Position.X >= 335 and r.Position.X <= 369 and r.Position.Z >= 299 and r.Position.Z <= 325 then
					h.Health = math.min(h.MaxHealth, h.Health + healTick)
				end
			end
		end

		-- Zap & slow zombies crossing the Shock Grid right outside the barricade!
		if lvls.ShockTrap > 0 then
			local aliensFolder = Workspace:FindFirstChild("Aliens")
			if aliensFolder then
				local dps = (Config.ShelterShockDps[lvls.ShockTrap] or 14) * (1 + lvls.TechLevel * 0.25)
				local tickDmg = math.max(1, math.floor(dps * 0.5 + 0.5))
				for _, z in aliensFolder:GetChildren() do
					if z:IsA("Model") and z:GetAttribute("TutorialTarget") ~= true then
						local zh = z:FindFirstChildOfClass("Humanoid")
						local zr = z:FindFirstChild("HumanoidRootPart") :: BasePart?
						if zh and zr and zh.Health > 0 then
							local pos = zr.Position
							if pos.X >= 337 and pos.X <= 367 and pos.Z >= ShelterState.SHOCK_MIN_Z and pos.Z <= ShelterState.SHOCK_MAX_Z then
								z:SetAttribute("SlowMult", 0.62)
								z:SetAttribute("SlowUntil", now + 0.85)
								z:SetAttribute("LastDamagerUserId", cityPlayers[1].UserId)
								zh:TakeDamage(tickDmg)
							end
						end
					end
				end
			end
		end
	end
end)

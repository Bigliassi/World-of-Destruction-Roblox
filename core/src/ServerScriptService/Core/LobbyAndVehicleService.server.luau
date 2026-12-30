--!strict
-- Manages:
--   1. Walkable 3D 4-Player Squad Command Hall & instant Heartbeat-detected Squad Pods (PodA & PodB, 1-4 players, Checkpoint selector, 5s countdown + DEPLOY NOW)
--   2. Elevated Rooftop Fortress Deployment & Co-op 10s Downed Teammate Revive Ring
--   3. 4 Rooftop Segmented Dual-Plasma Auto-Turrets (NW, NE, SW, SE — prioritizing Crystal Thieves first!)
--   4. 360° Electric & Cryo Shock Moat + Crystal Vault Medic & Wall Auto-Regen
--   5. 3D Parabolic Sci-Fi Grenade Throwing (Thermal Frag, Cryo Canister, Plasma Singularity)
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

local BASE_X = Config.Fortress.CenterX
local BASE_Z = Config.Fortress.CenterZ

local coreWorld = Workspace:WaitForChild("Core")
local hangarStage = coreWorld:WaitForChild("HangarStage")
local hangarSpawn = hangarStage:WaitForChild("HangarSpawn") :: BasePart
local podsFolder = hangarStage:WaitForChild("SquadPods") :: Folder
local cityDeploySpawn = coreWorld:WaitForChild("CityDeploySpawn") :: BasePart
local grenadeTemplates = ServerStorage:WaitForChild("GrenadeTemplates")

local deployCooldown: { [Player]: number } = {}
local grenadeCooldowns: { [Player]: number } = {}
local podLeaveSuppressionUntil: { [Player]: number } = {}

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

local function clearDownedVisuals(character: Model?)
	if not character then
		return
	end
	local pr = character:FindFirstChild("TeammateRevivePrompt", true)
	if pr then
		pr:Destroy()
	end
	local rg = character:FindFirstChild("DownedReviveRing")
	if rg then
		rg:Destroy()
	end
end

local function sendToHangar(player: Player)
	player:SetAttribute("IsDowned", false)
	player:SetAttribute("Location", "Hangar")
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	clearDownedVisuals(character)
	if character and humanoid and humanoid.Health > 0 then
		humanoid.Sit = false
		humanoid.Health = humanoid.MaxHealth
		local slot = (player.UserId % 4) - 1.5
		character:PivotTo(hangarSpawn.CFrame * CFrame.new(slot * 3.2, 3.2, 0))
	end
	PlayerProfile.applyCharacterLoadout(player)
end

local function deployPlayerToCity(player: Player, targetStage: number?, advanceNextStage: boolean, slotOffsetIndex: number?)
	local now = os.clock()
	if deployCooldown[player] and now - deployCooldown[player] < 0.30 then
		return
	end
	deployCooldown[player] = now

	local data = PlayerProfile.get(player)
	if data then
		if type(targetStage) == "number" then
			local maxAllowed = math.max(1, data.HighestStage + 1)
			data.CurrentStage = math.clamp(math.floor(targetStage), 1, maxAllowed)
		elseif advanceNextStage and data.HighestStage >= data.CurrentStage then
			data.CurrentStage += 1
		end
		if data.TutorialStep < 1 then
			data.TutorialStep = 1
		end
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
	end

	-- If deploying into a fresh City session (nobody currently in City), ensure full crystals & walls!
	if #getCityPlayers(true) == 0 then
		ShelterState.resetForNewRun()
	else
		ShelterState.rebuildFromPlayers(false)
	end

	player:SetAttribute("IsDowned", false)
	player:SetAttribute("ActivePod", nil)
	player:SetAttribute("Location", "City")

	pcall(function()
		player:RequestStreamAroundAsync(cityDeploySpawn.Position, 3)
	end)

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	clearDownedVisuals(character)
	if character and humanoid and humanoid.Health > 0 then
		humanoid.Sit = false
		humanoid.Health = humanoid.MaxHealth
		local idx = if slotOffsetIndex then (slotOffsetIndex - 2.5) else ((player.UserId % 4) - 1.5)
		character:PivotTo(cityDeploySpawn.CFrame * CFrame.new(idx * 2.4, 0.5, 0))
	end
	PlayerProfile.applyCharacterLoadout(player)
end

-- ============================================================================
-- 4-PLAYER WALKABLE SQUAD DEPLOYMENT PODS (PodA & PodB — instant <0.15s radius detection!)
-- ============================================================================
type PodRuntime = {
	Id: string,
	Title: string,
	Model: Model,
	Center: Vector3,
	Radius: number,
	Occupants: { Player },
	SelectedStage: number,
	CountdownEndsAt: number?,
}

local podRuntimes: { [string]: PodRuntime } = {}
for _, ch in podsFolder:GetChildren() do
	if ch:IsA("Model") and ch.PrimaryPart then
		podRuntimes[ch.Name] = {
			Id = ch.Name,
			Title = tostring(ch:GetAttribute("PodTitle") or ch.Name),
			Model = ch,
			Center = ch.PrimaryPart.Position,
			Radius = tonumber(ch:GetAttribute("Radius")) or 8.2,
			Occupants = {},
			SelectedStage = 1,
			CountdownEndsAt = nil,
		}
	end
end

local function deployPodSquad(pod: PodRuntime)
	local squad = table.clone(pod.Occupants)
	pod.Occupants = {}
	pod.CountdownEndsAt = nil
	for idx, p in squad do
		if p.Parent and (p:GetAttribute("Location") or "Hangar") == "Hangar" then
			Remotes.PodState:FireClient(p, { InPod = false })
			deployPlayerToCity(p, pod.SelectedStage, false, idx)
		end
	end
end

local lastPodTick = 0
local function updateSquadPods(now: number)
	if now - lastPodTick < 0.15 then
		return
	end
	lastPodTick = now

	for _, pod in podRuntimes do
		local prevCount = #pod.Occupants
		local prevSet: { [Player]: boolean } = {}
		for _, op in pod.Occupants do
			prevSet[op] = true
		end

		local nextOccupants: { Player } = {}
		local maxUnlockedCP = 1
		for _, p in Players:GetPlayers() do
			if (p:GetAttribute("Location") or "Hangar") == "Hangar" then
				if (podLeaveSuppressionUntil[p] or 0) <= now then
					local c = p.Character
					local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
					local h = c and c:FindFirstChildOfClass("Humanoid")
					if r and h and h.Health > 0 then
						local flat = Vector3.new(r.Position.X - pod.Center.X, 0, r.Position.Z - pod.Center.Z).Magnitude
						if flat <= pod.Radius and math.abs(r.Position.Y - pod.Center.Y) <= 8 and #nextOccupants < 4 then
							table.insert(nextOccupants, p)
							local prof = PlayerProfile.get(p)
							if prof then
								local cp = Config.getCheckpointForHighestStage(prof.HighestStage)
								if cp > maxUnlockedCP then
									maxUnlockedCP = cp
								end
							end
						end
					end
				end
			end
		end

		-- Notify players who just stepped out of the pod
		for oldP in prevSet do
			local stillIn = false
			for _, np in nextOccupants do
				if np == oldP then
					stillIn = true
					break
				end
			end
			if not stillIn and oldP.Parent then
				oldP:SetAttribute("ActivePod", nil)
				Remotes.PodState:FireClient(oldP, { InPod = false })
			end
		end

		pod.Occupants = nextOccupants
		if #nextOccupants == 0 then
			pod.CountdownEndsAt = nil
			pod.SelectedStage = 1
		else
			if prevCount == 0 then
				-- Default to leader's current stage or highest unlocked checkpoint
				local leaderProf = PlayerProfile.get(nextOccupants[1])
				pod.SelectedStage = if leaderProf then math.max(1, leaderProf.CurrentStage) else 1
				pod.CountdownEndsAt = now + 5.5
			elseif pod.CountdownEndsAt == nil then
				pod.CountdownEndsAt = now + 5.5
			end
		end

		local secsLeft = if pod.CountdownEndsAt then math.max(0, math.ceil(pod.CountdownEndsAt - now)) else 0

		-- Update 3D Arch Billboard right above the Pod in real time!
		local archHeader = pod.Model:FindFirstChild("ArchHeader")
		local bb = archHeader and archHeader:FindFirstChild("PodBillboard")
		local frame = bb and bb:FindFirstChildOfClass("Frame")
		if frame then
			local tLbl = frame:FindFirstChild("TitleLabel") :: TextLabel?
			local sLbl = frame:FindFirstChild("StatusLabel") :: TextLabel?
			if tLbl then
				tLbl.Text = string.format("%s  (%d / 4)", pod.Title, #nextOccupants)
			end
			if sLbl then
				sLbl.Text = if #nextOccupants > 0
					then string.format("STAGE %d  -  START IN %ds", pod.SelectedStage, secsLeft)
					else "STEP IN TO START (1-4 PLAYERS)"
			end
		end

		-- Broadcast live Pod Popup UI state to occupants
		if #nextOccupants > 0 then
			local names = {}
			for _, op in nextOccupants do
				table.insert(names, op.DisplayName)
			end
			local checkpoints = Config.getUnlockedCheckpoints(maxUnlockedCP)
			for _, op in nextOccupants do
				op:SetAttribute("ActivePod", pod.Id)
				Remotes.PodState:FireClient(op, {
					InPod = true,
					PodId = pod.Id,
					PodTitle = pod.Title,
					Count = #nextOccupants,
					Max = 4,
					SecondsLeft = secsLeft,
					SelectedStage = pod.SelectedStage,
					Checkpoints = checkpoints,
					PlayerNames = names,
				})
			end

			if pod.CountdownEndsAt and now >= pod.CountdownEndsAt then
				deployPodSquad(pod)
			end
		end
	end
end

Remotes.SprintAction.OnServerEvent:Connect(function(player: Player, rawSprint: any)
	local wantSprint = (rawSprint == true) and (player:GetAttribute("IsDowned") ~= true)
	player:SetAttribute("IsSprinting", wantSprint)
	local c = player.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	if h and h.Health > 0 and player:GetAttribute("IsDowned") ~= true then
		h.WalkSpeed = PlayerProfile.getTargetWalkSpeed(player)
	end
end)

Remotes.StageAction.OnServerEvent:Connect(function(player: Player, action: any, arg1: any)
	if action == "Deploy" then
		local st = if type(arg1) == "number" then arg1 else nil
		deployPlayerToCity(player, st, false, nil)
	elseif action == "NextStage" then
		deployPlayerToCity(player, nil, true, nil)
	elseif action == "ReturnHangar" then
		sendToHangar(player)
	elseif action == "DeployPodNow" then
		local podId = tostring(player:GetAttribute("ActivePod") or "")
		local pod = podRuntimes[podId]
		if pod and #pod.Occupants > 0 then
			deployPodSquad(pod)
		else
			deployPlayerToCity(player, nil, false, nil)
		end
	elseif action == "SelectPodStage" then
		local podId = tostring(player:GetAttribute("ActivePod") or "")
		local pod = podRuntimes[podId]
		if pod and type(arg1) == "number" then
			local data = PlayerProfile.get(player)
			local maxAllowed = if data then math.max(1, data.HighestStage + 1) else 1
			pod.SelectedStage = math.clamp(math.floor(arg1), 1, maxAllowed)
			pod.CountdownEndsAt = os.clock() + 5.0
		end
	elseif action == "LeavePod" then
		podLeaveSuppressionUntil[player] = os.clock() + 2.5
		player:SetAttribute("ActivePod", nil)
		Remotes.PodState:FireClient(player, { InPod = false })
		local c = player.Character
		if c then
			c:PivotTo(hangarSpawn.CFrame + Vector3.new(0, 3.2, 0))
		end
	end
end)

-- ============================================================================
-- CO-OP 10s DOWNED TEAMMATE REVIVE SYSTEM (intercepts fatal damage in 2-4 player squads!)
-- ============================================================================
local function enterDownedState(player: Player, character: Model, humanoid: Humanoid)
	if player:GetAttribute("IsDowned") == true then
		return
	end
	player:SetAttribute("IsSprinting", false)
	-- In solo play (only 1 defender in City), let AlienService trigger the 6s Second Chance / Checkpoint modal directly!
	local standingOthers = 0
	for _, other in getCityPlayers(false) do
		if other ~= player then
			standingOthers += 1
		end
	end
	if standingOthers == 0 then
		player:SetAttribute("IsDowned", true)
		humanoid.Health = math.max(5, humanoid.MaxHealth * 0.1)
		humanoid.WalkSpeed = 0
		return
	end

	player:SetAttribute("IsDowned", true)
	humanoid.Health = math.max(10, humanoid.MaxHealth * 0.15)
	humanoid.WalkSpeed = 2.5
	for _, ch in character:GetChildren() do
		if ch:IsA("Tool") then
			ch:Destroy()
		end
	end

	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		local ring = Instance.new("Part")
		ring.Name = "DownedReviveRing"
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.2, 7.2, 7.2)
		ring.Material = Enum.Material.Neon
		ring.Color = Color3.fromRGB(96, 248, 128)
		ring.Transparency = 0.35
		ring.Anchored = false
		ring.CanCollide = false
		ring.CanQuery = false
		ring.Massless = true
		local offset = CFrame.new(0, -2.6, 0) * CFrame.Angles(0, 0, math.rad(90))
		ring.CFrame = root.CFrame * offset
		ring.Parent = character
		local m = Instance.new("Motor6D")
		m.Part0 = root
		m.Part1 = ring
		m.C0 = offset
		m.Parent = ring

		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "TeammateRevivePrompt"
		prompt.ActionText = "Revive " .. player.DisplayName
		prompt.ObjectText = "Downed Defender"
		prompt.HoldDuration = 1.2
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.Parent = root

		prompt.Triggered:Connect(function(rescuer: Player)
			if rescuer == player or rescuer:GetAttribute("IsDowned") == true then
				return
			end
			if player:GetAttribute("IsDowned") == true then
				player:SetAttribute("IsDowned", false)
				clearDownedVisuals(character)
				humanoid.Health = math.max(humanoid.Health, math.floor(humanoid.MaxHealth * 0.7))
				PlayerProfile.applyCharacterLoadout(player)
				Remotes.Toast:FireClient(player, "REVIVED BY " .. string.upper(rescuer.DisplayName) .. "!", "Green")
				Remotes.Toast:FireClient(rescuer, "REVIVED " .. string.upper(player.DisplayName) .. "! +$50", "Green")
				PlayerProfile.awardRewards(rescuer, 50, 25, true)
			end
		end)
	end

	for _, p in getCityPlayers(true) do
		Remotes.Toast:FireClient(p, string.upper(player.DisplayName) .. " IS DOWN! REVIVE IN 10s!", "Red")
	end

	-- Auto self-recover at 10s if at least 1 teammate is still holding the fort!
	task.delay(10.0, function()
		if player.Parent and (player:GetAttribute("Location") or "Hangar") == "City" and player:GetAttribute("IsDowned") == true then
			if #getCityPlayers(false) > 0 and humanoid.Parent and humanoid.Health > 0 then
				player:SetAttribute("IsDowned", false)
				clearDownedVisuals(character)
				humanoid.Health = math.floor(humanoid.MaxHealth * 0.5)
				PlayerProfile.applyCharacterLoadout(player)
				Remotes.Toast:FireClient(player, "EMERGENCY SHIELD REBOOTED!", "Gold")
			end
		end
	end)
end

local function hookPlayer(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 5) :: Humanoid?
		if not humanoid then
			return
		end
		humanoid.BreakJointsOnDeath = false
		task.defer(function()
			if (player:GetAttribute("Location") or "Hangar") == "Hangar" then
				local slot = (player.UserId % 4) - 1.5
				character:PivotTo(hangarSpawn.CFrame * CFrame.new(slot * 3.2, 3.2, 0))
			else
				character:PivotTo(cityDeploySpawn.CFrame + Vector3.new(0, 0.8, 0))
			end
		end)

		humanoid.HealthChanged:Connect(function(hp: number)
			if (player:GetAttribute("Location") or "Hangar") == "City" and hp <= 4 and humanoid.MaxHealth > 10 then
				if player:GetAttribute("IsDowned") ~= true then
					enterDownedState(player, character, humanoid)
				else
					humanoid.Health = 5
				end
			end
		end)

		humanoid.Died:Connect(function()
			if (player:GetAttribute("Location") or "Hangar") == "City" then
				player:SetAttribute("IsDowned", true)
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
	podLeaveSuppressionUntil[p] = nil
end)

-- ============================================================================
-- 3D PARABOLIC SCI-FI GRENADES (Thermal Frag / Cryo Canister / Plasma Singularity)
-- ============================================================================
local function detonateGrenade(player: Player, grenadeDef: Config.GrenadeDef, hitPos: Vector3, dmgMultiplier: number)
	local blastColor = if grenadeDef.Id == "CryoGrenade"
		then Color3.fromRGB(82, 232, 255)
		elseif grenadeDef.Id == "PlasmaGrenade" then Color3.fromRGB(198, 102, 255)
		else Color3.fromRGB(255, 134, 52)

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
					zombie:SetAttribute("LastDamageOrigin", hitPos)
					zombie:SetAttribute("LastBlastKill", true)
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
							z:SetAttribute("LastDamageOrigin", subPos)
							z:SetAttribute("LastBlastKill", true)
							zh:TakeDamage(math.floor(finalDamage * 0.35 + 0.5))
						end
					end
				end
			end)
		end
	end
end

Remotes.GrenadeAction.OnServerEvent:Connect(function(player: Player, rawOrigin: any, rawDir: any)
	if (player:GetAttribute("Location") or "Hangar") ~= "City" or player:GetAttribute("IsDowned") == true then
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
	proj:ScaleTo(proj:GetScale() * 1.25)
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
		local vel = aimDir * 68 + Vector3.new(0, 15, 0)
		local gravity = Vector3.new(0, -92, 0)
		local elapsed = 0
		local spin = 0

		while elapsed < 1.35 and proj.Parent do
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

-- ============================================================================
-- 4 CORNER SEGMENTED AUTO-TURRETS + 360° SHOCK MOAT + VAULT MEDIC/WALL REGEN
-- ============================================================================
local lastTurretShots: { [number]: number } = { 0, 0, 0, 0 }
local lastAuraTick = 0

local function fireCornerTurret(turretModel: Model, dmg: number, maxRange: number, beamColor: Color3, creditPlayer: Player?): boolean
	local aliensFolder = Workspace:FindFirstChild("Aliens")
	if not aliensFolder then
		return false
	end

	local pivotPos = turretModel:GetPivot().Position
	local bestZombie: Model? = nil
	local bestHum: Humanoid? = nil
	local bestRoot: BasePart? = nil
	local bestScore = 1e9

	for _, z in aliensFolder:GetChildren() do
		if z:IsA("Model") and z:GetAttribute("TutorialTarget") ~= true then
			local zh = z:FindFirstChildOfClass("Humanoid")
			local zr = z:FindFirstChild("HumanoidRootPart") :: BasePart?
			if zh and zr and zh.Health > 0 then
				local d = (zr.Position - pivotPos).Magnitude
				if d <= maxRange then
					-- Prioritize Crystal-Carrying Thieves FIRST!
					local carrying = (tonumber(z:GetAttribute("CarriedCrystalSocket")) or 0) > 0
					local score = if carrying then (d * 0.25) else d
					if score < bestScore then
						bestScore = score
						bestZombie = z
						bestHum = zh
						bestRoot = zr
					end
				end
			end
		end
	end

	if not bestZombie or not bestHum or not bestRoot then
		return false
	end

	local targetHit = bestRoot.Position + Vector3.new(0, 0.7, 0)
	local muzzleOrigin = ShelterState.aimTurret(turretModel, targetHit)
	local dist = (targetHit - muzzleOrigin).Magnitude

	local beam = Instance.new("Part")
	beam.Name = "SentryLaser"
	beam.Size = Vector3.new(0.20, 0.20, dist)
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

	if creditPlayer then
		bestZombie:SetAttribute("LastDamagerUserId", creditPlayer.UserId)
	end
	bestZombie:SetAttribute("LastDamageOrigin", muzzleOrigin)
	bestZombie:SetAttribute("LastBlastKill", false)
	bestHum:TakeDamage(dmg)
	return true
end

RunService.Heartbeat:Connect(function()
	local now = os.clock()
	updateSquadPods(now)

	local cityPlayers = getCityPlayers(false)
	if #cityPlayers == 0 then
		return
	end

	local lvls = ShelterState.getLevels()
	if lvls.TurretLevel > 0 then
		local dmg, interval, maxRange = Config.getTurretStats(lvls.TurretLevel, lvls.TechLevel)
		local beamColor = if lvls.TurretLevel >= 14
			then Color3.fromRGB(255, 92, 118)
			elseif lvls.TurretLevel >= 9 then Color3.fromRGB(255, 206, 72)
			else Color3.fromRGB(78, 224, 255)

		local activeTurrets = ShelterState.getTurretModels()
		for idx, tModel in activeTurrets do
			if tModel and tModel.Parent then
				local lastShot = lastTurretShots[idx] or 0
				if now - lastShot >= interval then
					if fireCornerTurret(tModel, dmg, maxRange, beamColor, cityPlayers[1]) then
						lastTurretShots[idx] = now
					else
						lastTurretShots[idx] = now - interval * 0.65
					end
				end
			end
		end
	end

	if now - lastAuraTick >= 0.5 then
		lastAuraTick = now

		-- Crystal Vault Medic Aura + Passive Wall Auto-Regen
		local playerHealPerSec, wallRegenPerSec, _ = Config.getCoreBonuses(lvls.CoreLevel)
		if wallRegenPerSec > 0 then
			ShelterState.passiveRegenWalls(wallRegenPerSec * 0.5)
		end

		local healTick = playerHealPerSec * 0.5
		for _, p in cityPlayers do
			local c = p.Character
			local h = c and c:FindFirstChildOfClass("Humanoid")
			local r = c and c:FindFirstChild("HumanoidRootPart") :: BasePart?
			if h and r and h.Health > 0 and h.Health < h.MaxHealth then
				local dx = math.abs(r.Position.X - BASE_X)
				local dz = math.abs(r.Position.Z - BASE_Z)
				if dx <= 25 and dz <= 25 then
					h.Health = math.min(h.MaxHealth, h.Health + healTick)
				end
			end
		end

		-- 360° Electric & Cryo Shock Moat around all 4 fortress sides!
		if lvls.TrapLevel > 0 then
			local aliensFolder = Workspace:FindFirstChild("Aliens")
			if aliensFolder then
				local dps, slowMult, outerR = Config.getMoatStats(lvls.TrapLevel, lvls.TechLevel)
				local innerR = Config.Fortress.MoatInnerRadius - 1.5
				local tickDmg = math.max(1, math.floor(dps * 0.5 + 0.5))
				for _, z in aliensFolder:GetChildren() do
					if z:IsA("Model") and z:GetAttribute("TutorialTarget") ~= true then
						local zh = z:FindFirstChildOfClass("Humanoid")
						local zr = z:FindFirstChild("HumanoidRootPart") :: BasePart?
						if zh and zr and zh.Health > 0 then
							local chebyshev = math.max(math.abs(zr.Position.X - BASE_X), math.abs(zr.Position.Z - BASE_Z))
							if chebyshev >= innerR and chebyshev <= outerR then
								z:SetAttribute("SlowMult", slowMult)
								z:SetAttribute("SlowUntil", now + 0.9)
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

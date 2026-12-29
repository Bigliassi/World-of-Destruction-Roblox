--!strict
-- Visual Ages 4-10 World Guidance & Interactive First-Shot Action Spotlight (Zero Walls of Text):
--   1. Smooth, zero-jitter 3D glowing floor chevrons leading from the player's feet to the active goal
--      (Squad Pod 1 in Lobby -> Wave 1 TutorialTarget / Civic Rescue / Aliens / Safe House / Mothership Core & Escape).
--   2. First-Alien Bullet-Time Fire-Button Spotlight highlighting the exact Shoot trigger for the player's device
--      (Touch Fire button on iPad, [R2] on PS5, Left-Click Mouse icon on PC) until their first shot is fired.
--   3. Physical 3D Golden Magnet Coin Orbs popping from defeated aliens into the player.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage.Core.Remotes)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local coreShared = ReplicatedStorage:WaitForChild("Core")
local coreWorld = Workspace:WaitForChild("Core")

--------------------------------------------------------------------------------
-- 1. Smooth Zero-Jitter 3D Floor Chevrons
--------------------------------------------------------------------------------

local CHEVRON_COUNT = 9
local CHEVRON_SPACING = 5.2

local guideFolder = Instance.new("Folder")
guideFolder.Name = "LocalWorldGuide"
guideFolder.Parent = Workspace

type ChevronPair = { Left: Part, Right: Part }
local chevrons: { ChevronPair } = {}

local function makeWing(name: string): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = Vector3.new(0.22, 0.14, 1.85)
	p.Material = Enum.Material.Neon
	p.Color = Color3.fromRGB(124, 242, 196)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	CollectionService:AddTag(p, "RayExclude")
	p.Parent = guideFolder
	return p
end

for i = 1, CHEVRON_COUNT do
	table.insert(chevrons, {
		Left = makeWing("ChevronL_" .. i),
		Right = makeWing("ChevronR_" .. i),
	})
end

-- Target Beacon Ring placed around the active objective on the ground
local targetBeacon = Instance.new("Part")
targetBeacon.Name = "TargetBeacon"
targetBeacon.Shape = Enum.PartType.Cylinder
targetBeacon.Material = Enum.Material.Neon
targetBeacon.Color = Color3.fromRGB(124, 242, 196)
targetBeacon.Size = Vector3.new(0.22, 7.2, 7.2)
targetBeacon.Anchored = true
targetBeacon.CanCollide = false
targetBeacon.CanQuery = false
targetBeacon.CanTouch = false
targetBeacon.CastShadow = false
targetBeacon.Transparency = 1
CollectionService:AddTag(targetBeacon, "RayExclude")
targetBeacon.Parent = guideFolder

local function hideChevrons()
	for _, pair in chevrons do
		pair.Left.Transparency = 1
		pair.Right.Transparency = 1
	end
	targetBeacon.Transparency = 1
end

local function findTutorialOrNearestAlien(fromPos: Vector3): (Model?, Vector3?)
	local aliensFolder = Workspace:FindFirstChild("Aliens")
	if not aliensFolder then
		return nil, nil
	end
	local bestModel: Model? = nil
	local bestPos: Vector3? = nil
	local bestDist = math.huge

	for _, child in aliensFolder:GetChildren() do
		if child:IsA("Model") then
			local hum = child:FindFirstChildOfClass("Humanoid")
			local root = child:FindFirstChild("HumanoidRootPart") :: BasePart?
			if hum and root and hum.Health > 0 then
				if child:GetAttribute("TutorialTarget") == true then
					return child, root.Position
				end
				local d = (root.Position - fromPos).Magnitude
				if d < bestDist then
					bestDist = d
					bestModel = child
					bestPos = root.Position
				end
			end
		end
	end
	return bestModel, bestPos
end

local function resolveGuideTarget(fromPos: Vector3): (Vector3?, Color3)
	if player:GetAttribute("PlayingIntro") == true then
		return nil, Color3.fromRGB(124, 242, 196)
	end

	local loc = player:GetAttribute("Location") or "Lobby"
	if loc == "Lobby" then
		if (tonumber(player:GetAttribute("ActivePod")) or 0) > 0 then
			return nil, Color3.fromRGB(124, 242, 196)
		end
		local pod1 = coreWorld:FindFirstChild("Lobby")
			and coreWorld.Lobby:FindFirstChild("SquadPods")
			and coreWorld.Lobby.SquadPods:FindFirstChild("Pod1")
		local pad = pod1 and pod1:FindFirstChild("Pad") :: BasePart?
		if pad then
			return pad.Position, Color3.fromRGB(124, 242, 196)
		end
		return nil, Color3.fromRGB(124, 242, 196)
	end

	if loc == "Spaceship" then
		local spTarget = coreShared:GetAttribute("SpaceshipTargetPos")
		if typeof(spTarget) == "Vector3" then
			return spTarget, Color3.fromRGB(78, 238, 255)
		end
		return nil, Color3.fromRGB(78, 238, 255)
	end

	-- In Leo's City:
	-- 1. Low health (<38%) outside Safe House -> guide into Safe House shelter!
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 and humanoid.Health < humanoid.MaxHealth * 0.38 and player:GetAttribute("InSafeHouse") ~= true then
		return Vector3.new(323, 2.2, 292), Color3.fromRGB(110, 250, 165)
	end

	-- 2. TutorialTarget alien during first-shot onboarding
	local alienModel, alienPos = findTutorialOrNearestAlien(fromPos)
	if alienModel and alienModel:GetAttribute("TutorialTarget") == true and alienPos then
		return alienPos, Color3.fromRGB(124, 242, 196)
	end

	-- 3. Active Civic Rescue Mission target
	if coreShared:GetAttribute("CivicActive") == true then
		local civicPos = coreShared:GetAttribute("CivicTargetPos")
		if typeof(civicPos) == "Vector3" then
			return civicPos, Color3.fromRGB(255, 212, 92)
		end
	end

	-- 4. Nearest active wave alien
	if alienPos then
		return alienPos, Color3.fromRGB(124, 242, 196)
	end

	return nil, Color3.fromRGB(124, 242, 196)
end

--------------------------------------------------------------------------------
-- 2. First-Alien Action Spotlight UI (Device-Aware, Zero Text Walls!)
--------------------------------------------------------------------------------

local spotlightGui = Instance.new("ScreenGui")
spotlightGui.Name = "CoreActionSpotlightGui"
spotlightGui.ResetOnSpawn = false
spotlightGui.IgnoreGuiInset = true
spotlightGui.DisplayOrder = 25
spotlightGui.Parent = playerGui

local pulseRing = Instance.new("Frame")
pulseRing.Name = "SpotlightRing"
pulseRing.AnchorPoint = Vector2.new(0.5, 0.5)
pulseRing.Size = UDim2.fromOffset(118, 118)
pulseRing.BackgroundColor3 = Color3.fromRGB(124, 242, 196)
pulseRing.BackgroundTransparency = 0.84
pulseRing.Visible = false
pulseRing.Parent = spotlightGui

local ringCorner = Instance.new("UICorner")
ringCorner.CornerRadius = UDim.new(1, 0)
ringCorner.Parent = pulseRing

local ringStroke = Instance.new("UIStroke")
ringStroke.Color = Color3.fromRGB(124, 242, 196)
ringStroke.Thickness = 4
ringStroke.Parent = pulseRing

local promptBadge = Instance.new("TextLabel")
promptBadge.AnchorPoint = Vector2.new(0.5, 0.5)
promptBadge.Position = UDim2.fromScale(0.5, 0.5)
promptBadge.Size = UDim2.fromScale(0.88, 0.5)
promptBadge.BackgroundTransparency = 1
promptBadge.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
promptBadge.TextSize = 18
promptBadge.TextColor3 = Color3.fromRGB(245, 255, 250)
promptBadge.TextStrokeTransparency = 0.45
promptBadge.Text = "SHOOT!"
promptBadge.Parent = pulseRing

local cameraNudgedToTutorial = false

local function findTouchShootButtonCenter(): Vector2?
	local touchGui = playerGui:FindFirstChild("BlasterTouchGui")
	if not touchGui or not touchGui:IsA("ScreenGui") or not touchGui.Enabled then
		return nil
	end
	local btn = touchGui:FindFirstChild("ShootButton", true)
	if btn and btn:IsA("GuiObject") and btn.AbsoluteSize.X > 10 then
		return btn.AbsolutePosition + btn.AbsoluteSize * 0.5 + Vector2.new(0, 36)
	end
	return nil
end

UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if processed then
		return
	end
	if player:GetAttribute("Location") == "City" and player:GetAttribute("PlayingIntro") ~= true and player:GetAttribute("TutorialShotDone") ~= true then
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.KeyCode == Enum.KeyCode.ButtonR2 then
			pulseRing.Visible = false
			Remotes.IntroAction:FireServer("TutorialShotDone")
		end
	end
end)

--------------------------------------------------------------------------------
-- Render Loop (Smooth Chevrons + Spotlight Positioning)
--------------------------------------------------------------------------------

local smoothedOrigin: Vector3? = nil
local smoothedTarget: Vector3? = nil
local animClock = 0

local groundRayParams = RaycastParams.new()
groundRayParams.FilterType = Enum.RaycastFilterType.Exclude

RunService.RenderStepped:Connect(function(dt: number)
	animClock += dt
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not root or not humanoid or humanoid.Health <= 0 then
		hideChevrons()
		pulseRing.Visible = false
		return
	end

	-- Smooth origin & target with exponential damping so driving NEVER causes arrow jitter!
	local rawOrigin = root.Position - Vector3.new(0, 2.5, 0)
	local alpha = 1 - math.exp(-14 * dt)
	smoothedOrigin = if smoothedOrigin then smoothedOrigin:Lerp(rawOrigin, alpha) else rawOrigin

	local targetPos, guideColor = resolveGuideTarget(root.Position)
	if not targetPos then
		hideChevrons()
	else
		smoothedTarget = if smoothedTarget then smoothedTarget:Lerp(targetPos, alpha) else targetPos
		local orig = smoothedOrigin :: Vector3
		local targ = smoothedTarget :: Vector3
		local flatDelta = Vector3.new(targ.X - orig.X, 0, targ.Z - orig.Z)
		local totalDist = flatDelta.Magnitude

		if totalDist < 5.0 then
			hideChevrons()
		else
			local dir = flatDelta.Unit
			local right = Vector3.new(-dir.Z, 0, dir.X)
			local flowOffset = (animClock * 6.5) % CHEVRON_SPACING

			groundRayParams.FilterDescendantsInstances = { character, guideFolder }

			local startDist = if humanoid.Sit then 8.2 else 3.2
			for i, pair in chevrons do
				local d = startDist + (i - 1) * CHEVRON_SPACING + (flowOffset * 0.35)
				if d >= totalDist - 2.2 then
					pair.Left.Transparency = 1
					pair.Right.Transparency = 1
				else
					local sampleXZ = orig + dir * d
					local groundHit = Workspace:Raycast(sampleXZ + Vector3.new(0, 7, 0), Vector3.new(0, -18, 0), groundRayParams)
					local groundY = if groundHit then groundHit.Position.Y + 0.16 else (orig.Y + 0.16)
					local center = Vector3.new(sampleXZ.X, groundY, sampleXZ.Z)

					local baseCf = CFrame.lookAt(center, center + dir)
					pair.Left.Color = guideColor
					pair.Right.Color = guideColor
					pair.Left.CFrame = baseCf * CFrame.new(-0.56, 0, 0) * CFrame.Angles(0, math.rad(-32), 0)
					pair.Right.CFrame = baseCf * CFrame.new(0.56, 0, 0) * CFrame.Angles(0, math.rad(32), 0)

					local wavePulse = 0.5 + 0.5 * math.sin(animClock * 5.5 - i * 0.7)
					local trans = 0.12 + (1 - wavePulse) * 0.38
					pair.Left.Transparency = trans
					pair.Right.Transparency = trans
					local _ = right
				end
			end

			local pulseRadius = 6.8 + math.sin(animClock * 4.5) * 0.8
			targetBeacon.Color = guideColor
			targetBeacon.Size = Vector3.new(0.22, pulseRadius, pulseRadius)
			targetBeacon.CFrame = CFrame.new(targ.X, orig.Y + 0.18, targ.Z) * CFrame.Angles(0, 0, math.rad(90))
			targetBeacon.Transparency = 0.32
		end
	end

	-- First-Alien Action Spotlight check
	local showSpotlight = false
	if
		player:GetAttribute("Location") == "City"
		and player:GetAttribute("PlayingIntro") ~= true
		and player:GetAttribute("InSafeHouse") ~= true
		and not humanoid.Sit
		and player:GetAttribute("TutorialShotDone") ~= true
		and player:GetAttribute("MenuOpen") ~= true
	then
		local tutAlien, tutPos = findTutorialOrNearestAlien(root.Position)
		if tutAlien and tutAlien:GetAttribute("TutorialTarget") == true and tutPos then
			showSpotlight = true
			local camera = Workspace.CurrentCamera
			if camera and not cameraNudgedToTutorial then
				cameraNudgedToTutorial = true
				camera.CFrame = CFrame.lookAt(camera.CFrame.Position, tutPos + Vector3.new(0, 2.5, 0))
			end

			local pulse = 1 + 0.12 * math.sin(animClock * 7)
			pulseRing.Size = UDim2.fromOffset(math.floor(116 * pulse), math.floor(116 * pulse))

			local preferred = UserInputService.PreferredInput
			if preferred == Enum.PreferredInput.Touch then
				local btnCenter = findTouchShootButtonCenter()
				if btnCenter then
					pulseRing.Position = UDim2.fromOffset(btnCenter.X, btnCenter.Y)
				else
					pulseRing.Position = UDim2.new(0.84, 0, 0.66, 0)
				end
				promptBadge.Text = "TAP FIRE!"
			elseif preferred == Enum.PreferredInput.Gamepad then
				pulseRing.Position = UDim2.new(0.60, 0, 0.52, 0)
				promptBadge.Text = "PRESS [R2]"
			else
				pulseRing.Position = UDim2.new(0.60, 0, 0.52, 0)
				promptBadge.Text = "LEFT CLICK!"
			end
		end
	end
	pulseRing.Visible = showSpotlight
end)

--------------------------------------------------------------------------------
-- 3. Physical 3D Golden Magnet Coin Orbs
--------------------------------------------------------------------------------

Remotes.RewardOrb.OnClientEvent:Connect(function(worldPos: Vector3, _coinAmount: number)
	for i = 1, 3 do
		task.spawn(function()
			local orb = Instance.new("Part")
			orb.Name = "CoinOrb"
			orb.Shape = Enum.PartType.Cylinder
			orb.Material = Enum.Material.Neon
			orb.Color = Color3.fromRGB(255, 208, 64)
			orb.Size = Vector3.new(0.28, 1.15, 1.15)
			orb.Anchored = true
			orb.CanCollide = false
			orb.CanQuery = false
			orb.CanTouch = false
			CollectionService:AddTag(orb, "RayExclude")

			local spread = Vector3.new((i - 2) * 1.4, 1.5 + (i % 2) * 0.8, ((i * 7) % 3 - 1) * 1.2)
			local peakPos = worldPos + spread + Vector3.new(0, 2.6, 0)
			orb.CFrame = CFrame.new(worldPos + Vector3.new(0, 1.2, 0))
			orb.Parent = guideFolder

			TweenService:Create(orb, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				CFrame = CFrame.new(peakPos) * CFrame.Angles(0, math.rad(90 * i), 0),
			}):Play()
			task.wait(0.22)

			local t0 = os.clock()
			while os.clock() - t0 < 0.36 do
				local char = player.Character
				local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
				if not root then
					break
				end
				local a = math.clamp((os.clock() - t0) / 0.36, 0, 1)
				local cur = peakPos:Lerp(root.Position + Vector3.new(0, 1.2, 0), a * a)
				orb.CFrame = CFrame.new(cur) * CFrame.Angles(0, os.clock() * 10, 0)
				RunService.RenderStepped:Wait()
			end
			orb:Destroy()
		end)
	end
end)

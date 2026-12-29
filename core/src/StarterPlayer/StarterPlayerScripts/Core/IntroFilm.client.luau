--!strict
-- Plays the 11-second 3-shot 3D Family Intro Cutscene inside Workspace.Core.IntroSet on first deployment
-- (or when Replay Story is tapped):
--   Shot 1 (0.0 - 3.8s): Bald bearded Dad (no tattoos), Blonde Mom, Leo, and Blonde Little Sister having lunch.
--   Shot 2 (3.8 - 7.6s): Breaking Alert on wall TV + 3D AlienUFO descending outside the picture window.
--   Shot 3 (7.6 - 11.0s): Family evacuates together toward shelter -> smooth camera handoff to Leo's City street.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Core.Config)
local Remotes = require(ReplicatedStorage.Core.Remotes)

local player = Players.LocalPlayer
local coreShared = ReplicatedStorage:WaitForChild("Core")

--------------------------------------------------------------------------------
-- Minimal Cinematic Letterbox + 1-Tap SKIP UI
--------------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "CoreIntroFilmGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 40
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0.09, 0)
topBar.BackgroundColor3 = Color3.fromRGB(6, 8, 12)
topBar.BorderSizePixel = 0
topBar.Parent = gui

local bottomBar = Instance.new("Frame")
bottomBar.AnchorPoint = Vector2.new(0, 1)
bottomBar.Position = UDim2.fromScale(0, 1)
bottomBar.Size = UDim2.new(1, 0, 0.11, 0)
bottomBar.BackgroundColor3 = Color3.fromRGB(6, 8, 12)
bottomBar.BorderSizePixel = 0
bottomBar.Parent = gui

local captionLabel = Instance.new("TextLabel")
captionLabel.AnchorPoint = Vector2.new(0.5, 0.5)
captionLabel.Position = UDim2.fromScale(0.5, 0.5)
captionLabel.Size = UDim2.new(0.8, 0, 0.65, 0)
captionLabel.BackgroundTransparency = 1
captionLabel.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
captionLabel.TextSize = 24
captionLabel.TextColor3 = Color3.fromRGB(244, 248, 255)
captionLabel.Text = ""
captionLabel.Parent = bottomBar

local skipButton = Instance.new("TextButton")
skipButton.Name = "SkipIntroButton"
skipButton.AnchorPoint = Vector2.new(1, 0)
skipButton.Position = UDim2.new(1, -24, 0, 22)
skipButton.Size = UDim2.fromOffset(142, 44)
skipButton.BackgroundColor3 = Color3.fromRGB(24, 30, 42)
skipButton.BackgroundTransparency = 0.12
skipButton.AutoButtonColor = true
skipButton.Modal = true
skipButton.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
skipButton.TextSize = 16
skipButton.TextColor3 = Color3.fromRGB(124, 242, 196)
skipButton.Text = "SKIP  >>"
skipButton.Parent = gui

local skipCorner = Instance.new("UICorner")
skipCorner.CornerRadius = UDim.new(1, 0)
skipCorner.Parent = skipButton

local skipStroke = Instance.new("UIStroke")
skipStroke.Color = Color3.fromRGB(124, 242, 196)
skipStroke.Transparency = 0.35
skipStroke.Thickness = 1.5
skipStroke.Parent = skipButton

local fadeFrame = Instance.new("Frame")
fadeFrame.Size = UDim2.fromScale(1, 1)
fadeFrame.BackgroundColor3 = Color3.fromRGB(6, 8, 12)
fadeFrame.BackgroundTransparency = 1
fadeFrame.BorderSizePixel = 0
fadeFrame.ZIndex = 5
fadeFrame.Parent = gui

--------------------------------------------------------------------------------
-- Cutscene Runner
--------------------------------------------------------------------------------

local playing = false
local skipRequested = false

skipButton.Activated:Connect(function()
	if playing then
		skipRequested = true
	end
end)

UserInputService.InputBegan:Connect(function(input: InputObject, _processed: boolean)
	if not playing then
		return
	end
	if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonA or input.KeyCode == Enum.KeyCode.Escape then
		skipRequested = true
	end
end)

local function playAnimOnRig(rig: Model, animId: string, speed: number?): AnimationTrack?
	local hum = rig:FindFirstChildOfClass("Humanoid")
	if not hum then
		return nil
	end
	local animator = hum:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = hum
	for _, tr in animator:GetPlayingAnimationTracks() do
		tr:Stop(0.1)
	end
	local anim = Instance.new("Animation")
	anim.AnimationId = animId
	local ok, track = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	if ok and track then
		track.Looped = true
		track:Play(0.12, 1, speed or 1)
		return track
	end
	return nil
end

local function positionRig(rig: Model, floorY: number, x: number, z: number, lookAt: Vector3, sittingOffset: number?)
	local hum = rig:FindFirstChildOfClass("Humanoid")
	local root = rig:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or not root then
		return
	end
	local y = floorY + hum.HipHeight + root.Size.Y * 0.5 + (sittingOffset or 0)
	local pos = Vector3.new(x, y, z)
	rig:PivotTo(CFrame.lookAt(pos, Vector3.new(lookAt.X, y, lookAt.Z)))
end

local function runIntroCutscene()
	if playing then
		return
	end
	playing = true
	skipRequested = false

	local coreWorld = Workspace:WaitForChild("Core", 8)
	local introSet = coreWorld and coreWorld:WaitForChild("IntroSet", 8) :: Model?
	local introCast = coreShared:WaitForChild("IntroCast", 8)
	local camera = Workspace.CurrentCamera
	if not introSet or not introCast or not camera then
		playing = false
		Remotes.IntroAction:FireServer("FinishedIntro")
		return
	end

	gui.Enabled = true
	fadeFrame.BackgroundTransparency = 1

	local cleanupFolder = Instance.new("Folder")
	cleanupFolder.Name = "LocalIntroCast"
	cleanupFolder.Parent = introSet

	-- Bright warm dining room fill light + sunny window rim light so the family scene always pops clearly
	local fillPart = Instance.new("Part")
	fillPart.Size = Vector3.new(1, 1, 1)
	fillPart.Position = Vector3.new(352, 94.5, 781)
	fillPart.Transparency = 1
	fillPart.Anchored = true
	fillPart.CanCollide = false
	fillPart.CanQuery = false
	fillPart.Parent = cleanupFolder

	local warmLight = Instance.new("PointLight")
	warmLight.Brightness = 2.6
	warmLight.Range = 42
	warmLight.Color = Color3.fromRGB(255, 238, 210)
	warmLight.Parent = fillPart

	-- Breaking News Screen on NewsTV
	local newsTv = introSet:FindFirstChild("NewsTV") :: BasePart?
	local tvGui: SurfaceGui? = nil
	local tvBanner: TextLabel? = nil
	if newsTv then
		local sg = Instance.new("SurfaceGui")
		sg.Face = Enum.NormalId.Front
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 36
		sg.AlwaysOnTop = false
		sg.Parent = cleanupFolder
		sg.Adornee = newsTv
		tvGui = sg

		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = Color3.fromRGB(24, 58, 92)
		bg.Parent = sg

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(0.92, 0.8)
		lbl.Position = UDim2.fromScale(0.04, 0.1)
		lbl.BackgroundTransparency = 1
		lbl.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
		lbl.TextScaled = true
		lbl.TextColor3 = Color3.fromRGB(240, 248, 255)
		lbl.Text = "LEO'S CITY WEATHER\nCOOL & CLOUDY"
		lbl.Parent = bg
		tvBanner = lbl
	end

	-- Clone the 4 R15 family members
	local function spawnCastMember(name: string): Model?
		local src = introCast:FindFirstChild(name)
		if not src or not src:IsA("Model") then
			return nil
		end
		local clone = src:Clone()
		for _, d in clone:GetDescendants() do
			if d:IsA("BasePart") then
				d.CanCollide = false
				d.CanQuery = false
			end
		end
		local root = clone:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			root.Anchored = true
		end
		clone.Parent = cleanupFolder
		return clone
	end

	local dad = spawnCastMember("FamilyDad")
	local mom = spawnCastMember("FamilyMom")
	local leo = spawnCastMember("LeoBoy")
	local sister = spawnCastMember("LittleSister")

	-- Wait briefly if needed so PBR SurfaceAppearance maps are 100% ready on frame 1
	pcall(function()
		local ContentProvider = game:GetService("ContentProvider")
		local list = {}
		for _, rig in { dad, mom, leo, sister } do
			if rig then
				for _, d in rig:GetDescendants() do
					if d:IsA("SurfaceAppearance") or d:IsA("MeshPart") then
						table.insert(list, d)
					end
				end
			end
		end
		task.spawn(function()
			ContentProvider:PreloadAsync(list)
		end)
	end)

	-- Local Cutscene UFO + cyan tractor beam outside the North picture window
	local baseUfo = introSet:FindFirstChild("CutsceneUFO") :: Model?
	local ufoClone: Model? = nil
	local beamPart: Part? = nil
	if baseUfo then
		local c = baseUfo:Clone()
		for _, d in c:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
				d.CanCollide = false
				d.CanQuery = false
			end
		end
		c:PivotTo(CFrame.new(348, 124, 655))
		c.Parent = cleanupFolder
		ufoClone = c

		local beam = Instance.new("Part")
		beam.Shape = Enum.PartType.Cylinder
		beam.Material = Enum.Material.Neon
		beam.Color = Color3.fromRGB(72, 238, 255)
		beam.Size = Vector3.new(44, 14, 14)
		beam.Transparency = 1
		beam.Anchored = true
		beam.CanCollide = false
		beam.CanQuery = false
		beam.Parent = cleanupFolder
		beamPart = beam
	end

	local floorY = 85.40
	local tableCenter = Vector3.new(352.0, floorY, 780.0)

	-- Seat all 4 family members squarely on their dining chairs for Shot 1
	if dad then
		positionRig(dad, floorY, 347.9, 780.0, tableCenter, -2.15)
		playAnimOnRig(dad, Config.Animations.HumanSit, 1)
	end
	if mom then
		positionRig(mom, floorY, 356.1, 780.0, tableCenter, -2.05)
		playAnimOnRig(mom, Config.Animations.HumanSit, 1)
	end
	if leo then
		positionRig(leo, floorY, 350.5, 783.7, tableCenter, -1.75)
		playAnimOnRig(leo, Config.Animations.HumanSit, 1)
	end
	if sister then
		positionRig(sister, floorY, 353.5, 783.7, tableCenter, -1.65)
		playAnimOnRig(sister, Config.Animations.HumanSit, 1)
	end

	camera.CameraType = Enum.CameraType.Scriptable
	local prevFov = camera.FieldOfView
	camera.FieldOfView = 58

	local shot2Started = false
	local shot3Started = false
	local startTime = os.clock()
	local totalDuration = 11.0

	while not skipRequested and player:GetAttribute("PlayingIntro") == true do
		local elapsed = os.clock() - startTime
		if elapsed >= totalDuration then
			break
		end
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end

		if elapsed < 3.8 then
			-- SHOT 1: Warm Family Lunch (Dad, Blonde Mom, Leo, Blonde Little Sister)
			captionLabel.Text = "SUNDAY LUNCH IN LEO'S CITY"
			local a = math.clamp(elapsed / 3.8, 0, 1)
			local camPos = Vector3.new(352.6, 91.2, 789.2):Lerp(Vector3.new(349.8, 90.4, 786.8), a)
			local lookPos = Vector3.new(352.0, 88.5, 779.6)
			camera.CFrame = CFrame.lookAt(camPos, lookPos)

		elseif elapsed < 7.6 then
			-- SHOT 2: Breaking News TV Alert + Giant 3D UFO Descending Outside the Picture Window!
			if not shot2Started then
				shot2Started = true
				captionLabel.Text = "BREAKING NEWS: ALIEN MOTHERSHIP ARRIVES!"
				if tvBanner and tvGui then
					local bg = tvBanner.Parent :: Frame?
					if bg then
						bg.BackgroundColor3 = Color3.fromRGB(175, 26, 38)
					end
					tvBanner.Text = "BREAKING ALERT!\nUFO OVER LEO'S CITY!"
				end
				local windowLook = Vector3.new(352, floorY, 720)
				if dad then
					positionRig(dad, floorY, 348.2, 781.2, windowLook, 0)
					playAnimOnRig(dad, Config.Animations.HumanIdle, 1)
				end
				if mom then
					positionRig(mom, floorY, 355.8, 781.2, windowLook, 0)
					playAnimOnRig(mom, Config.Animations.HumanIdle, 1)
				end
				if leo then
					positionRig(leo, floorY, 350.6, 779.0, windowLook, 0)
					playAnimOnRig(leo, Config.Animations.HumanIdle, 1)
				end
				if sister then
					positionRig(sister, floorY, 353.4, 779.0, windowLook, 0)
					playAnimOnRig(sister, Config.Animations.HumanIdle, 1)
				end
			end

			local a = math.clamp((elapsed - 3.8) / 3.8, 0, 1)
			local smooth = a * a * (3 - 2 * a)
			if ufoClone then
				local ufoPos = Vector3.new(346, 122, 665):Lerp(Vector3.new(352, 98.5, 724), smooth)
				ufoClone:PivotTo(CFrame.new(ufoPos) * CFrame.Angles(0, elapsed * 1.4, math.rad(4)))
				if beamPart then
					beamPart.Transparency = 0.45
					beamPart.CFrame = CFrame.new(ufoPos.X, ufoPos.Y - 22, ufoPos.Z) * CFrame.Angles(0, 0, math.rad(90))
				end
			end

			local camPos = Vector3.new(349.6, 91.2, 789.8):Lerp(Vector3.new(353.2, 91.0, 788.4), smooth)
			local lookPos = Vector3.new(353.2, 90.8, 748.0)
			camera.CFrame = CFrame.lookAt(camPos, lookPos)

		else
			-- SHOT 3: Family Runs Together to Shelter -> Defend Leo's City!
			if not shot3Started then
				shot3Started = true
				captionLabel.Text = "GET THE FAMILY TO SHELTER — DEFEND LEO'S CITY!"
				for _, rig in { dad, mom, leo, sister } do
					if rig then
						playAnimOnRig(rig, Config.Animations.HumanRun, 1.15)
					end
				end
			end

			local a = math.clamp((elapsed - 7.6) / 3.4, 0, 1)
			local runZ = 780.5 + a * 8.2
			local runTarget = Vector3.new(352, floorY, 795)
			if dad then
				positionRig(dad, floorY, 349.0, runZ, runTarget, 0)
			end
			if mom then
				positionRig(mom, floorY, 355.0, runZ + 0.4, runTarget, 0)
			end
			if leo then
				positionRig(leo, floorY, 351.0, runZ + 1.1, runTarget, 0)
			end
			if sister then
				positionRig(sister, floorY, 353.2, runZ + 0.9, runTarget, 0)
			end

			local camPos = Vector3.new(356.2, 90.2, 774.2)
			local lookPos = Vector3.new(351.8, 88.4, runZ + 0.5)
			camera.CFrame = CFrame.lookAt(camPos, lookPos)

			if a > 0.85 then
				fadeFrame.BackgroundTransparency = 1 - ((a - 0.85) / 0.15)
			end
		end

		RunService.RenderStepped:Wait()
	end

	-- Clean up local cast & restore gameplay camera smoothly
	cleanupFolder:Destroy()
	camera.FieldOfView = prevFov
	camera.CameraType = Enum.CameraType.Custom
	gui.Enabled = false
	playing = false

	Remotes.IntroAction:FireServer("FinishedIntro")
end

local function checkIntroAttribute()
	if player:GetAttribute("PlayingIntro") == true and not playing then
		task.spawn(runIntroCutscene)
	end
end

player:GetAttributeChangedSignal("PlayingIntro"):Connect(checkIntroAttribute)
checkIntroAttribute()

--!strict
-- Manages First-Person (default) vs Third-Person over-the-shoulder aiming (with two-finger pinch / wheel zoom
-- restricted strictly to 3rd person), seamlessly switches to a 3rd-person driving follow camera whenever seated
-- in a vehicle (and restores 1st/3rd person + blaster on exit), yields cleanly during the 3D Family Intro Film
-- and Kiosk Shop modals, and provides a clean Settings modal with Return to Lobby & Replay Story buttons.
local ContentProvider = game:GetService("ContentProvider")
local GamepadService = game:GetService("GamepadService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage.Core.Remotes)

local player = Players.LocalPlayer

local THIRD_PERSON_MIN_ZOOM = 5.5
local THIRD_PERSON_DEFAULT_ZOOM = 9.5
local THIRD_PERSON_MAX_ZOOM = 18
local THIRD_PERSON_OFFSET = Vector3.new(1.85, 0.55, 0)

local VEHICLE_MIN_ZOOM = 13
local VEHICLE_DEFAULT_ZOOM = 16
local VEHICLE_MAX_ZOOM = 26

type ViewMode = "FirstPerson" | "ThirdPerson"

local viewMode: ViewMode = "FirstPerson"
local menuOpen = false
local isDriving = false

player:SetAttribute("CameraView", viewMode)
player:SetAttribute("MenuOpen", false)

--------------------------------------------------------------------------------
-- UI (Settings pill + clean modal card with Return to Lobby & Replay Story)
--------------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "CoreSettingsGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
gui.DisplayOrder = 20
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = player:WaitForChild("PlayerGui")

local guiScale = Instance.new("UIScale")
guiScale.Parent = gui

local topButton = Instance.new("TextButton")
topButton.Name = "SettingsButton"
topButton.AnchorPoint = Vector2.new(1, 0)
topButton.Position = UDim2.new(1, -12, 0, 48)
topButton.Size = UDim2.fromOffset(154, 44)
topButton.BackgroundColor3 = Color3.fromRGB(18, 22, 30)
topButton.BackgroundTransparency = 0.18
topButton.AutoButtonColor = true
topButton.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
topButton.TextSize = 15
topButton.TextColor3 = Color3.fromRGB(240, 244, 250)
topButton.Parent = gui

local topCorner = Instance.new("UICorner")
topCorner.CornerRadius = UDim.new(1, 0)
topCorner.Parent = topButton

local topStroke = Instance.new("UIStroke")
topStroke.Color = Color3.fromRGB(255, 255, 255)
topStroke.Transparency = 0.82
topStroke.Thickness = 1
topStroke.Parent = topButton

local backdrop = Instance.new("TextButton")
backdrop.Name = "Backdrop"
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = Color3.fromRGB(8, 10, 14)
backdrop.BackgroundTransparency = 0.45
backdrop.Text = ""
backdrop.AutoButtonColor = false
backdrop.Selectable = false
backdrop.Modal = true
backdrop.Visible = false
backdrop.Parent = gui

local card = Instance.new("Frame")
card.Name = "SettingsCard"
card.AnchorPoint = Vector2.new(0.5, 0.5)
card.Position = UDim2.fromScale(0.5, 0.5)
card.Size = UDim2.fromOffset(360, 290)
card.BackgroundColor3 = Color3.fromRGB(20, 25, 34)
card.Active = true
card.ZIndex = 3
card.Visible = false
card.Parent = gui

local cardCorner = Instance.new("UICorner")
cardCorner.CornerRadius = UDim.new(0, 18)
cardCorner.Parent = card

local cardStroke = Instance.new("UIStroke")
cardStroke.Color = Color3.fromRGB(255, 255, 255)
cardStroke.Transparency = 0.82
cardStroke.Thickness = 1.5
cardStroke.Parent = card

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Position = UDim2.fromOffset(22, 18)
title.Size = UDim2.new(1, -44, 0, 28)
title.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
title.TextSize = 20
title.TextColor3 = Color3.fromRGB(244, 247, 252)
title.TextXAlignment = Enum.TextXAlignment.Left
title.Text = "OPTIONS & CAMERA"
title.Parent = card

local subtitle = Instance.new("TextLabel")
subtitle.BackgroundTransparency = 1
subtitle.Position = UDim2.fromOffset(22, 46)
subtitle.Size = UDim2.new(1, -44, 0, 20)
subtitle.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Medium)
subtitle.TextSize = 13
subtitle.TextColor3 = Color3.fromRGB(164, 176, 194)
subtitle.TextXAlignment = Enum.TextXAlignment.Left
subtitle.Text = "Switch camera view, lobby, or story film"
subtitle.Parent = card

local function makeChoiceButton(name: string, labelText: string, pos: UDim2, size: UDim2): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Position = pos
	btn.Size = size
	btn.AutoButtonColor = true
	btn.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
	btn.TextSize = 15
	btn.Text = labelText
	btn.Parent = card
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 12)
	c.Parent = btn
	return btn
end

local firstBtn = makeChoiceButton("FirstPersonButton", "1ST PERSON", UDim2.fromOffset(22, 78), UDim2.fromOffset(152, 50))
local thirdBtn = makeChoiceButton("ThirdPersonButton", "3RD PERSON", UDim2.fromOffset(186, 78), UDim2.fromOffset(152, 50))
local lobbyBtn = makeChoiceButton("ReturnLobbyButton", "LOBBY", UDim2.fromOffset(22, 140), UDim2.fromOffset(152, 46))
local replayBtn = makeChoiceButton("ReplayIntroButton", "STORY FILM", UDim2.fromOffset(186, 140), UDim2.fromOffset(152, 46))
local closeBtn = makeChoiceButton("ResumeButton", "RESUME", UDim2.fromOffset(22, 204), UDim2.fromOffset(316, 50))

lobbyBtn.BackgroundColor3 = Color3.fromRGB(34, 48, 66)
lobbyBtn.TextColor3 = Color3.fromRGB(140, 224, 255)
replayBtn.BackgroundColor3 = Color3.fromRGB(34, 48, 66)
replayBtn.TextColor3 = Color3.fromRGB(255, 214, 102)
closeBtn.BackgroundColor3 = Color3.fromRGB(38, 46, 60)
closeBtn.TextColor3 = Color3.fromRGB(240, 244, 250)

firstBtn.NextSelectionRight = thirdBtn
firstBtn.NextSelectionDown = lobbyBtn
thirdBtn.NextSelectionLeft = firstBtn
thirdBtn.NextSelectionDown = replayBtn
lobbyBtn.NextSelectionRight = replayBtn
lobbyBtn.NextSelectionUp = firstBtn
lobbyBtn.NextSelectionDown = closeBtn
replayBtn.NextSelectionLeft = lobbyBtn
replayBtn.NextSelectionUp = thirdBtn
replayBtn.NextSelectionDown = closeBtn
closeBtn.NextSelectionUp = lobbyBtn

--------------------------------------------------------------------------------
-- Camera & Cursor State
--------------------------------------------------------------------------------

local function getHumanoid(): Humanoid?
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local function isAnyOverlayOpen(): boolean
	return menuOpen or (player:GetAttribute("ShopOpen") == true)
end

local function syncMenuOpenAttribute()
	player:SetAttribute("MenuOpen", isAnyOverlayOpen() or GamepadService.GamepadCursorEnabled or (player:GetAttribute("PlayingIntro") == true))
end

GamepadService:GetPropertyChangedSignal("GamepadCursorEnabled"):Connect(syncMenuOpenAttribute)

local function updateButtonLabels()
	local preferred = UserInputService.PreferredInput
	local shortView = if viewMode == "FirstPerson" then "1ST" else "3RD"
	if preferred == Enum.PreferredInput.KeyboardAndMouse then
		topButton.Text = string.format("VIEW: %s  [TAB]", shortView)
		topButton.Size = UDim2.fromOffset(162, 44)
	elseif preferred == Enum.PreferredInput.Gamepad then
		topButton.Text = string.format("VIEW: %s  [▲]", shortView)
		topButton.Size = UDim2.fromOffset(156, 44)
	else
		topButton.Text = string.format("VIEW: %s", shortView)
		topButton.Size = UDim2.fromOffset(126, 44)
	end

	local activeBg = Color3.fromRGB(124, 242, 196)
	local activeFg = Color3.fromRGB(14, 22, 24)
	local idleBg = Color3.fromRGB(34, 41, 54)
	local idleFg = Color3.fromRGB(220, 228, 240)

	firstBtn.BackgroundColor3 = if viewMode == "FirstPerson" then activeBg else idleBg
	firstBtn.TextColor3 = if viewMode == "FirstPerson" then activeFg else idleFg
	thirdBtn.BackgroundColor3 = if viewMode == "ThirdPerson" then activeBg else idleBg
	thirdBtn.TextColor3 = if viewMode == "ThirdPerson" then activeFg else idleFg
end

local function equipAvailableBlaster()
	local character = player.Character
	local humanoid = getHumanoid()
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not character or not humanoid or not backpack or humanoid.Health <= 0 or humanoid.Sit then
		return
	end
	if player:GetAttribute("Location") == "Lobby" or player:GetAttribute("PlayingIntro") == true then
		return
	end
	if character:FindFirstChildOfClass("Tool") == nil then
		local tool = backpack:FindFirstChildOfClass("Tool")
		if tool then
			humanoid:EquipTool(tool)
		end
	end
end

local function applyCameraAndCursor(popOutZoom: boolean?)
	local humanoid = getHumanoid()
	local playingIntro = (player:GetAttribute("PlayingIntro") == true)
	topButton.Visible = not playingIntro

	if playingIntro then
		player.CameraMode = Enum.CameraMode.Classic
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
		return
	end

	if isAnyOverlayOpen() then
		if viewMode == "FirstPerson" and not isDriving and (player:GetAttribute("Location") ~= "Lobby") then
			player.CameraMinZoomDistance = 0.5
			player.CameraMaxZoomDistance = 0.5
		end
		player.CameraMode = Enum.CameraMode.Classic
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
		if humanoid then
			humanoid.AutoRotate = true
		end
		return
	end

	-- Driving a vehicle OR walking inside the peaceful 3D Lobby -> comfortable 3rd-person view!
	local inLobby = (player:GetAttribute("Location") or "Lobby") == "Lobby"
	if isDriving then
		player.CameraMode = Enum.CameraMode.Classic
		player.CameraMaxZoomDistance = VEHICLE_MAX_ZOOM
		player.CameraMinZoomDistance = VEHICLE_DEFAULT_ZOOM
		task.delay(0.1, function()
			if isDriving then
				player.CameraMinZoomDistance = VEHICLE_MIN_ZOOM
			end
		end)
		if humanoid then
			humanoid.CameraOffset = Vector3.zero
			humanoid.AutoRotate = true
		end
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
		return
	end

	if inLobby then
		player.CameraMode = Enum.CameraMode.Classic
		player.CameraMaxZoomDistance = 16
		player.CameraMinZoomDistance = 8.5
		if humanoid then
			humanoid.CameraOffset = Vector3.new(0, 0.5, 0)
			humanoid.AutoRotate = true
		end
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
		return
	end

	if viewMode == "FirstPerson" then
		player.CameraMinZoomDistance = 0.5
		player.CameraMaxZoomDistance = 0.5
		player.CameraMode = Enum.CameraMode.LockFirstPerson
		if humanoid then
			humanoid.CameraOffset = Vector3.zero
			humanoid.AutoRotate = true
		end
		if UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse then
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
			UserInputService.MouseIconEnabled = false
		end
	else
		player.CameraMode = Enum.CameraMode.Classic
		player.CameraMaxZoomDistance = THIRD_PERSON_MAX_ZOOM
		if popOutZoom then
			player.CameraMinZoomDistance = THIRD_PERSON_DEFAULT_ZOOM
			task.delay(0.08, function()
				if viewMode == "ThirdPerson" and not isDriving then
					player.CameraMinZoomDistance = THIRD_PERSON_MIN_ZOOM
				end
			end)
		else
			player.CameraMinZoomDistance = THIRD_PERSON_MIN_ZOOM
		end
		if humanoid then
			humanoid.CameraOffset = THIRD_PERSON_OFFSET
		end
		if UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse then
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
			UserInputService.MouseIconEnabled = false
		else
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
	end
end

local function setMenuOpen(open: boolean)
	if player:GetAttribute("PlayingIntro") == true then
		open = false
	end
	if menuOpen == open then
		return
	end
	menuOpen = open
	syncMenuOpenAttribute()
	backdrop.Visible = menuOpen
	card.Visible = menuOpen
	topButton.Selectable = not menuOpen

	if menuOpen then
		applyCameraAndCursor(false)
		task.defer(function()
			if not menuOpen then
				return
			end
			if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
				local targetBtn = if viewMode == "ThirdPerson" then firstBtn else thirdBtn
				pcall(function()
					GamepadService:EnableGamepadCursor(targetBtn)
				end)
			end
		end)
	else
		pcall(function()
			GamepadService:DisableGamepadCursor()
		end)
		GuiService.SelectedObject = nil
		applyCameraAndCursor(false)
	end
end

local function setViewMode(nextMode: ViewMode)
	local switchingToThird = (viewMode ~= "ThirdPerson" and nextMode == "ThirdPerson")
	viewMode = nextMode
	player:SetAttribute("CameraView", viewMode)
	updateButtonLabels()
	applyCameraAndCursor(switchingToThird)
end

topButton.Activated:Connect(function()
	setMenuOpen(not menuOpen)
end)

backdrop.Activated:Connect(function()
	setMenuOpen(false)
end)

closeBtn.Activated:Connect(function()
	setMenuOpen(false)
end)

firstBtn.Activated:Connect(function()
	setViewMode("FirstPerson")
	setMenuOpen(false)
end)

thirdBtn.Activated:Connect(function()
	setViewMode("ThirdPerson")
	setMenuOpen(false)
end)

lobbyBtn.Activated:Connect(function()
	setMenuOpen(false)
	Remotes.PodAction:FireServer("ReturnToLobby")
end)

replayBtn.Activated:Connect(function()
	setMenuOpen(false)
	Remotes.PodAction:FireServer("ReplayIntro")
end)

for _, attr in { "Location", "PlayingIntro", "ShopOpen" } do
	player:GetAttributeChangedSignal(attr):Connect(function()
		syncMenuOpenAttribute()
		applyCameraAndCursor(viewMode == "ThirdPerson")
		if attr == "PlayingIntro" and player:GetAttribute("PlayingIntro") ~= true then
			task.delay(0.1, equipAvailableBlaster)
		end
	end)
end

UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
	updateButtonLabels()
	applyCameraAndCursor(false)
end)

local function updateResponsiveScale()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local h = camera.ViewportSize.Y
	guiScale.Scale = if h >= 950 then 1.22 elseif h >= 780 then 1.10 else 1
end

if Workspace.CurrentCamera then
	Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveScale)
	updateResponsiveScale()
end

UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	-- ButtonSelect (PS5 Touchpad click) is left untouched for Roblox's native VirtualCursorMode = Enabled
	if input.KeyCode == Enum.KeyCode.Tab or input.KeyCode == Enum.KeyCode.M then
		setMenuOpen(not menuOpen)
		return
	end
	if menuOpen and input.KeyCode == Enum.KeyCode.ButtonB then
		setMenuOpen(false)
		return
	end
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.V or input.KeyCode == Enum.KeyCode.DPadUp then
		setViewMode(if viewMode == "FirstPerson" then "ThirdPerson" else "FirstPerson")
	end
end)

RunService.RenderStepped:Connect(function()
	if player:GetAttribute("PlayingIntro") == true then
		return
	end
	if isAnyOverlayOpen() or isDriving or (player:GetAttribute("Location") or "Lobby") == "Lobby" then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
		return
	end

	if viewMode == "ThirdPerson" then
		if UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse then
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
			UserInputService.MouseIconEnabled = false
		end

		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local camera = Workspace.CurrentCamera
		if character and humanoid and root and camera and humanoid.Health > 0 and not humanoid.Sit then
			local holdingTool = character:FindFirstChildOfClass("Tool") ~= nil
			if holdingTool then
				humanoid.AutoRotate = false
				local look = camera.CFrame.LookVector
				local flatLook = Vector3.new(look.X, 0, look.Z)
				if flatLook.Magnitude > 0.01 then
					root.CFrame = CFrame.lookAt(root.Position, root.Position + flatLook.Unit)
				end
			else
				humanoid.AutoRotate = true
			end
		end
	end
end)

--------------------------------------------------------------------------------
-- Character Spawn, Vehicle Seated Switch, & Auto-Equip Blaster
--------------------------------------------------------------------------------

local function onCharacterAdded(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then
		return
	end

	isDriving = humanoid.Sit
	humanoid.Seated:Connect(function(active: boolean, _seatPart: BasePart?)
		isDriving = active
		if active then
			humanoid:UnequipTools()
			applyCameraAndCursor(false)
		else
			applyCameraAndCursor(viewMode == "ThirdPerson")
			task.delay(0.08, equipAvailableBlaster)
		end
	end)

	task.defer(function()
		applyCameraAndCursor(viewMode == "ThirdPerson")
	end)

	local backpack = player:WaitForChild("Backpack", 10)
	if backpack then
		backpack.ChildAdded:Connect(function(child: Instance)
			if child:IsA("Tool") then
				task.defer(equipAvailableBlaster)
			end
		end)
		task.defer(equipAvailableBlaster)
	end
end

player.CharacterAdded:Connect(onCharacterAdded)
if player.Character then
	task.spawn(onCharacterAdded, player.Character)
end

task.spawn(function()
	for _ = 1, 10 do
		local ok1 = pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
		end)
		local ok2 = pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
		end)
		if ok1 and ok2 then
			break
		end
		task.wait(0.2)
	end
end)

task.spawn(function()
	local coreFolder = ReplicatedStorage:WaitForChild("Core", 10)
	local preload = coreFolder and coreFolder:FindFirstChild("PreloadAssets")
	if preload then
		pcall(function()
			ContentProvider:PreloadAsync(preload:GetDescendants())
		end)
	end
end)

updateButtonLabels()
applyCameraAndCursor(false)

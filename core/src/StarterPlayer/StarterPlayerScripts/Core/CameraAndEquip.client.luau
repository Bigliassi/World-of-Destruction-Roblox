--!strict
-- Auto-equips the player's blaster on spawn, manages First-Person (default) vs Third-Person
-- over-the-shoulder aiming (with two-finger pinch / wheel zoom restricted strictly to 3rd person),
-- and provides a clean Settings modal with rock-solid cursor & PS5 gamepad navigation.
local ContentProvider = game:GetService("ContentProvider")
local GamepadService = game:GetService("GamepadService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer

local THIRD_PERSON_MIN_ZOOM = 5.5
local THIRD_PERSON_DEFAULT_ZOOM = 9.5
local THIRD_PERSON_MAX_ZOOM = 18
local THIRD_PERSON_OFFSET = Vector3.new(1.85, 0.55, 0)

type ViewMode = "FirstPerson" | "ThirdPerson"

local viewMode: ViewMode = "FirstPerson"
local menuOpen = false

player:SetAttribute("CameraView", viewMode)
player:SetAttribute("MenuOpen", false)

--------------------------------------------------------------------------------
-- UI (Settings pill + clean modal card)
--------------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "CoreSettingsGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
gui.DisplayOrder = 10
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
topButton.BackgroundTransparency = 0.22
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
backdrop.Modal = true -- unlocks mouse cursor cleanly whenever visible
backdrop.Visible = false
backdrop.Parent = gui

local card = Instance.new("Frame")
card.Name = "SettingsCard"
card.AnchorPoint = Vector2.new(0.5, 0.5)
card.Position = UDim2.fromScale(0.5, 0.5)
card.Size = UDim2.fromOffset(360, 228)
card.BackgroundColor3 = Color3.fromRGB(20, 25, 34)
card.Parent = backdrop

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
title.Text = "CAMERA VIEW"
title.Parent = card

local subtitle = Instance.new("TextLabel")
subtitle.BackgroundTransparency = 1
subtitle.Position = UDim2.fromOffset(22, 46)
subtitle.Size = UDim2.new(1, -44, 0, 20)
subtitle.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Medium)
subtitle.TextSize = 14
subtitle.TextColor3 = Color3.fromRGB(164, 176, 194)
subtitle.TextXAlignment = Enum.TextXAlignment.Left
subtitle.Text = "Switch perspective anytime"
subtitle.Parent = card

local function makeChoiceButton(name: string, labelText: string, pos: UDim2, size: UDim2): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Position = pos
	btn.Size = size
	btn.AutoButtonColor = true
	btn.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
	btn.TextSize = 16
	btn.Text = labelText
	btn.Parent = card
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 12)
	c.Parent = btn
	return btn
end

local firstBtn = makeChoiceButton("FirstPersonButton", "1ST PERSON", UDim2.fromOffset(22, 82), UDim2.fromOffset(152, 54))
local thirdBtn = makeChoiceButton("ThirdPersonButton", "3RD PERSON", UDim2.fromOffset(186, 82), UDim2.fromOffset(152, 54))
local closeBtn = makeChoiceButton("ResumeButton", "RESUME", UDim2.fromOffset(22, 154), UDim2.fromOffset(316, 50))
closeBtn.BackgroundColor3 = Color3.fromRGB(38, 46, 60)
closeBtn.TextColor3 = Color3.fromRGB(240, 244, 250)

firstBtn.NextSelectionRight = thirdBtn
firstBtn.NextSelectionDown = closeBtn
thirdBtn.NextSelectionLeft = firstBtn
thirdBtn.NextSelectionDown = closeBtn
closeBtn.NextSelectionUp = firstBtn

--------------------------------------------------------------------------------
-- Camera & Cursor State
--------------------------------------------------------------------------------

local function getHumanoid(): Humanoid?
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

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

local function applyCameraAndCursor(popOutThirdPerson: boolean?)
	local humanoid = getHumanoid()

	if menuOpen then
		-- Unlock cursor cleanly while Settings is open without moving camera position.
		if viewMode == "FirstPerson" then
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
		if popOutThirdPerson then
			player.CameraMinZoomDistance = THIRD_PERSON_DEFAULT_ZOOM
			task.delay(0.08, function()
				if viewMode == "ThirdPerson" then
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

local function syncMenuOpenAttribute()
	player:SetAttribute("MenuOpen", menuOpen or GamepadService.GamepadCursorEnabled)
end

GamepadService:GetPropertyChangedSignal("GamepadCursorEnabled"):Connect(syncMenuOpenAttribute)

local function setMenuOpen(open: boolean)
	if menuOpen == open then
		return
	end
	menuOpen = open
	syncMenuOpenAttribute()
	backdrop.Visible = menuOpen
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

UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
	updateButtonLabels()
	applyCameraAndCursor(false)
	if menuOpen and UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
		GuiService.SelectedObject = if viewMode == "FirstPerson" then firstBtn else thirdBtn
	end
end)

local function updateResponsiveScale()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local h = camera.ViewportSize.Y
	guiScale.Scale = if h >= 950 then 1.25 elseif h >= 780 then 1.12 else 1
end

if Workspace.CurrentCamera then
	Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveScale)
	updateResponsiveScale()
end

UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	-- Note: ButtonSelect (PS5 Touchpad click) is left untouched so Roblox's native
	-- StarterGui.VirtualCursorMode = Enabled lets PS5 players freely move the virtual mouse cursor!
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

-- Keep cursor free when menu is open, and orient character forward along aim direction in 3rd person!
RunService.RenderStepped:Connect(function()
	if menuOpen then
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
		if character and humanoid and root and camera and humanoid.Health > 0 then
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
-- Auto-Equip Blaster on Spawn
--------------------------------------------------------------------------------

local function onCharacterAdded(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then
		return
	end

	task.defer(function()
		applyCameraAndCursor(viewMode == "ThirdPerson")
	end)

	local backpack = player:WaitForChild("Backpack", 10)
	if not backpack then
		return
	end

	local tool = backpack:FindFirstChildOfClass("Tool") or backpack:WaitForChild("AutoBlaster", 5)
	if tool and tool:IsA("Tool") and humanoid.Health > 0 and character:FindFirstChildOfClass("Tool") == nil then
		humanoid:EquipTool(tool)
	end
end

player.CharacterAdded:Connect(onCharacterAdded)
if player.Character then
	task.spawn(onCharacterAdded, player.Character)
end

-- Hide default Roblox bottom Backpack bar & top-right PlayerList (FPS System renders its own crisp ammo HUD)
-- and preload alien 3D meshes & animations during the Wave 1 countdown.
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

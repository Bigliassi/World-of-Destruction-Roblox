--!strict
-- Manages Hangar 3D Showcase camera + DepthOfField bokeh + live 3D Turntable Vehicle/Weapon swapping
-- when Location == "Hangar", and seamless First-Person / Third-Person / Driving camera & tool equip
-- when Location == "City".
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage.Core.Remotes)

local player = Players.LocalPlayer
local coreWorld = Workspace:WaitForChild("Core")
local hangarStage = coreWorld:WaitForChild("HangarStage")
local vehicleAnchor = hangarStage:WaitForChild("VehicleAnchor") :: BasePart
local weaponAnchor = hangarStage:WaitForChild("WeaponAnchor") :: BasePart
local cameraAnchor = hangarStage:WaitForChild("CameraAnchor") :: BasePart

local THIRD_PERSON_MIN_ZOOM = 5.5
local THIRD_PERSON_DEFAULT_ZOOM = 9.5
local THIRD_PERSON_MAX_ZOOM = 18
local THIRD_PERSON_OFFSET = Vector3.new(1.85, 0.55, 0)

local VEHICLE_MIN_ZOOM = 13
local VEHICLE_DEFAULT_ZOOM = 16
local VEHICLE_MAX_ZOOM = 26

type ViewMode = "FirstPerson" | "ThirdPerson"
local viewMode: ViewMode = "FirstPerson"
local isDriving = false

player:SetAttribute("CameraView", viewMode)
player:SetAttribute("MenuOpen", false)

-- Subtle Hangar Depth-of-Field bokeh (mirrors IMG_1949 / IMG_1950 background blur!)
local hangarDof = Lighting:FindFirstChild("HangarDepthOfField") :: DepthOfFieldEffect?
if not hangarDof then
	local dof = Instance.new("DepthOfFieldEffect")
	dof.Name = "HangarDepthOfField"
	dof.FarIntensity = 0.36
	dof.FocusDistance = 16.5
	dof.InFocusRadius = 18
	dof.NearIntensity = 0
	dof.Enabled = true
	dof.Parent = Lighting
	hangarDof = dof
end

-- Live 3D Showcase Vehicle & Blaster on the Hangar Turntable
local showcaseContainer = Instance.new("Folder")
showcaseContainer.Name = "ClientHangarShowcase"
showcaseContainer.Parent = hangarStage

local currentVehicleShown = ""
local currentWeaponShown = ""

local function refreshHangarShowcase()
	local coreFolder = ReplicatedStorage:FindFirstChild("Core")
	local previewRoot = coreFolder and coreFolder:FindFirstChild("PreviewModels")
	if not previewRoot then
		return
	end

	local targetVehicle = tostring(player:GetAttribute("PreviewVehicle") or player:GetAttribute("EquippedVehicle") or "CivicSedan")
	local targetWeapon = tostring(player:GetAttribute("PreviewWeapon") or player:GetAttribute("EquippedWeapon") or "AutoBlaster")

	if targetVehicle ~= currentVehicleShown then
		currentVehicleShown = targetVehicle
		local old = showcaseContainer:FindFirstChild("ShowcaseVehicle")
		if old then
			old:Destroy()
		end
		local vBucket = previewRoot:FindFirstChild("Vehicles")
		local src = vBucket and (vBucket:FindFirstChild(targetVehicle) or vBucket:FindFirstChild("CivicSedan"))
		if src then
			local clone = src:Clone()
			clone.Name = "ShowcaseVehicle"
			clone:PivotTo(CFrame.new(0, 0, 0))
			local cf, sz = clone:GetBoundingBox()
			local pivot = clone:GetPivot()
			local bottomY = cf.Position.Y - sz.Y * 0.5
			local lift = pivot.Position.Y - bottomY
			clone:PivotTo(vehicleAnchor.CFrame + Vector3.new(0, lift, 0))
			clone.Parent = showcaseContainer
		end
	end

	-- Keep Hangar turntable focused purely on the hero 3D Vehicle (no miniature floating gun clipping the headlight!)
	currentWeaponShown = targetWeapon
end

local function getHumanoid(): Humanoid?
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local function equipAvailableBlaster()
	local character = player.Character
	local humanoid = getHumanoid()
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not character or not humanoid or not backpack or humanoid.Health <= 0 or humanoid.Sit then
		return
	end
	if (player:GetAttribute("Location") or "Hangar") ~= "City" then
		return
	end
	if character:FindFirstChildOfClass("Tool") == nil then
		local tool = backpack:FindFirstChildOfClass("Tool")
		if tool then
			humanoid:EquipTool(tool)
		end
	end
end

local function applyCameraState(popOutZoom: boolean?)
	local location = tostring(player:GetAttribute("Location") or "Hangar")
	local modalOpen = (player:GetAttribute("ModalOpen") == true)
	local camera = Workspace.CurrentCamera
	local humanoid = getHumanoid()

	player:SetAttribute("MenuOpen", (location == "Hangar") or modalOpen)

	if hangarDof then
		hangarDof.Enabled = (location == "Hangar")
	end

	-- Hide default Touch thumbstick/jump circles while browsing the 3D Hangar Showcase on tablets/phones
	local pGui = player:FindFirstChildOfClass("PlayerGui")
	local touchGui = pGui and pGui:FindFirstChild("TouchGui")
	if touchGui and touchGui:IsA("ScreenGui") then
		touchGui.Enabled = (location == "City")
	end

	if location == "Hangar" then
		refreshHangarShowcase()
		player.CameraMode = Enum.CameraMode.Classic
		player.CameraMinZoomDistance = 8
		player.CameraMaxZoomDistance = 18
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
		if camera then
			camera.CameraType = Enum.CameraType.Scriptable
			camera.FieldOfView = 44
			camera.CFrame = cameraAnchor.CFrame
		end
		return
	end

	-- In City! Restore Custom camera
	if camera then
		if camera.CameraType == Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Custom
		end
		camera.FieldOfView = 70
		if humanoid and not isDriving then
			camera.CameraSubject = humanoid
		end
	end

	if modalOpen then
		player.CameraMode = Enum.CameraMode.Classic
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
		return
	end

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

local function toggleViewMode()
	viewMode = if viewMode == "FirstPerson" then "ThirdPerson" else "FirstPerson"
	player:SetAttribute("CameraView", viewMode)
	applyCameraState(viewMode == "ThirdPerson")
end

player:GetAttributeChangedSignal("CameraView"):Connect(function()
	local requested = tostring(player:GetAttribute("CameraView") or "FirstPerson")
	if (requested == "FirstPerson" or requested == "ThirdPerson") and requested ~= viewMode then
		viewMode = requested :: ViewMode
		applyCameraState(viewMode == "ThirdPerson")
	end
end)

for _, attr in { "Location", "ModalOpen", "EquippedVehicle", "EquippedWeapon", "PreviewVehicle", "PreviewWeapon" } do
	player:GetAttributeChangedSignal(attr):Connect(function()
		if attr == "EquippedVehicle" or attr == "EquippedWeapon" or attr == "PreviewVehicle" or attr == "PreviewWeapon" then
			refreshHangarShowcase()
		else
			applyCameraState(viewMode == "ThirdPerson")
			if attr == "Location" and player:GetAttribute("Location") == "City" then
				task.delay(0.12, equipAvailableBlaster)
			end
		end
	end)
end

UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.Tab or input.KeyCode == Enum.KeyCode.V or input.KeyCode == Enum.KeyCode.DPadUp then
		if (player:GetAttribute("Location") or "Hangar") == "City" then
			toggleViewMode()
		end
	elseif input.KeyCode == Enum.KeyCode.C or input.KeyCode == Enum.KeyCode.ButtonY then
		if (player:GetAttribute("Location") or "Hangar") == "City" then
			Remotes.VehicleAction:FireServer("ToggleVehicle")
		end
	end
end)

local t0 = os.clock()
RunService.RenderStepped:Connect(function()
	local location = tostring(player:GetAttribute("Location") or "Hangar")
	local camera = Workspace.CurrentCamera

	if location == "Hangar" then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
		if camera then
			if camera.CameraType ~= Enum.CameraType.Scriptable then
				camera.CameraType = Enum.CameraType.Scriptable
			end
			camera.FieldOfView = 44
			local t = os.clock() - t0
			local sway = CFrame.new(math.sin(t * 0.45) * 0.18, math.cos(t * 0.35) * 0.08, 0)
			camera.CFrame = cameraAnchor.CFrame * sway
		end
		-- Slowly float & rotate showcase weapon beside the car
		local sw = showcaseContainer:FindFirstChild("ShowcaseWeapon")
		if sw and sw:IsA("Model") then
			local t = os.clock() - t0
			sw:PivotTo(CFrame.new(weaponAnchor.Position + Vector3.new(0, 3.0 + math.sin(t * 1.8) * 0.18, 0)) * CFrame.Angles(0, t * 0.85, math.rad(8)))
		end
		return
	end

	if (player:GetAttribute("ModalOpen") == true) or isDriving then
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
		if character and humanoid and root and camera and humanoid.Health > 0 and not humanoid.Sit then
			if character:FindFirstChildOfClass("Tool") ~= nil then
				humanoid.AutoRotate = false
				local look = camera.CFrame.LookVector
				local flat = Vector3.new(look.X, 0, look.Z)
				if flat.Magnitude > 0.01 then
					root.CFrame = CFrame.lookAt(root.Position, root.Position + flat.Unit)
				end
			else
				humanoid.AutoRotate = true
			end
		end
	end
end)

local function onCharacterAdded(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then
		return
	end
	isDriving = humanoid.Sit
	humanoid.Seated:Connect(function(active: boolean)
		isDriving = active
		if active then
			humanoid:UnequipTools()
			applyCameraState(false)
		else
			applyCameraState(viewMode == "ThirdPerson")
			task.delay(0.08, equipAvailableBlaster)
		end
	end)
	task.defer(function()
		applyCameraState(viewMode == "ThirdPerson")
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

refreshHangarShowcase()
applyCameraState(false)

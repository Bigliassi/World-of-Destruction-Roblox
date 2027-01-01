--!strict
-- Own-Avatar Camera, Multi-Device Sprint (Run), Reload Trigger & Bulletproof Weapon Equip Watchdog:
--   - Lobby ("Hangar"): Smooth 3rd-person Custom camera following THE PLAYER'S OWN ROBLOX AVATAR
--     inside the walkable 3D Civil-Defense Command Warehouse + 1-tap / Shift / L3 Sprint into Squad Bays!
--   - City ("City"): Seamless 1st-Person / 3rd-Person combat camera on the Human-Made 360° Stronghold,
--     continuous 0.25s weapon-equip watchdog (so blasters NEVER vanish on iPad/Tablet!),
--     dynamic Sprint FOV boost (70 -> 76), manual Reload anytime ([R] / [ButtonX] / HUD button),
--     Grenade throw ([G] / [ButtonY]), and PC [LeftAlt] instant cursor unlock to click any HUD option!
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Core.Config)
local Remotes = require(ReplicatedStorage.Core.Remotes)

local player = Players.LocalPlayer

local THIRD_PERSON_MIN_ZOOM = 5.5
local THIRD_PERSON_DEFAULT_ZOOM = 9.5
local THIRD_PERSON_MAX_ZOOM = 18
local THIRD_PERSON_OFFSET = Vector3.new(1.85, 0.55, 0)

local BASE_FOV = 70
local SPRINT_FOV = 76

type ViewMode = "FirstPerson" | "ThirdPerson"
local viewMode: ViewMode = "FirstPerson"

local sprintHeld = false
local sprintToggled = false
local lastSentSprint: boolean? = nil
local altCursorHeld = false
local currentFov = BASE_FOV
local cameraShakeMag = 0

player:SetAttribute("CameraView", viewMode)
player:SetAttribute("MenuOpen", false)
player:SetAttribute("ClientSprinting", false)

local hangarDof = Lighting:FindFirstChild("HangarDepthOfField") :: DepthOfFieldEffect?
if hangarDof then
	hangarDof.Enabled = false
end

local function getHumanoid(): Humanoid?
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local function getEquippedVestSpeedBonus(): number
	local armorId = tostring(player:GetAttribute("EquippedArmor") or "ScoutVest")
	local armorDef = Config.getArmor(armorId)
	return if armorDef then armorDef.WalkSpeedBonus else 0
end

local function syncSprintState(forceSend: boolean?)
	local downed = (player:GetAttribute("IsDowned") == true)
	if downed then
		sprintHeld = false
		sprintToggled = false
	end
	local wantSprint = (sprintHeld or sprintToggled) and not downed
	player:SetAttribute("ClientSprinting", wantSprint)

	local humanoid = getHumanoid()
	if humanoid and humanoid.Health > 0 and not downed then
		humanoid.WalkSpeed = Config.getPlayerMoveSpeed(getEquippedVestSpeedBonus(), wantSprint)
	end

	if forceSend or wantSprint ~= lastSentSprint then
		lastSentSprint = wantSprint
		Remotes.SprintAction:FireServer(wantSprint)
	end
end

local function toggleSprint()
	if player:GetAttribute("IsDowned") == true then
		return
	end
	sprintToggled = not sprintToggled
	syncSprintState(false)
end

player:GetAttributeChangedSignal("ToggleSprintTrigger"):Connect(function()
	toggleSprint()
end)

player:GetAttributeChangedSignal("SetSprintToggle"):Connect(function()
	local desired = (player:GetAttribute("SetSprintToggle") == true)
	sprintToggled = desired
	syncSprintState(false)
end)

player:GetAttributeChangedSignal("EquippedArmor"):Connect(function()
	syncSprintState(false)
end)

player:GetAttributeChangedSignal("OverlordStepShake"):Connect(function()
	local pulse = tonumber(player:GetAttribute("OverlordStepShake")) or 0
	if pulse > 0 then
		cameraShakeMag = math.max(cameraShakeMag, math.min(0.45, pulse))
	end
end)

local missingToolSince: number? = nil
local lastServerRestoreReq = 0

local function equipAvailableBlaster()
	local character = player.Character
	local humanoid = getHumanoid()
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not character or not humanoid or not backpack or humanoid.Health <= 0 then
		missingToolSince = nil
		return
	end
	if (player:GetAttribute("Location") or "Hangar") ~= "City" or player:GetAttribute("IsDowned") == true then
		missingToolSince = nil
		return
	end
	local equippedTool = character:FindFirstChildOfClass("Tool")
	if equippedTool ~= nil then
		equippedTool.CanBeDropped = false
		missingToolSince = nil
		return
	end

	local tool = backpack:FindFirstChildOfClass("Tool")
	if tool then
		tool.CanBeDropped = false
		missingToolSince = nil
		pcall(function()
			humanoid:EquipTool(tool)
		end)
	else
		local now = os.clock()
		if not missingToolSince then
			missingToolSince = now
		elseif (now - missingToolSince) >= 0.65 and (now - lastServerRestoreReq) >= 1.5 then
			lastServerRestoreReq = now
			Remotes.StageAction:FireServer("EnsureWeaponEquipped")
		end
	end
end

-- Continuous 0.25s Watchdog so if a tablet/iPad touch or state transition ever unequips the Tool, it re-equips immediately!
task.spawn(function()
	while true do
		task.wait(0.25)
		equipAvailableBlaster()
	end
end)

local function requestThrowGrenade()
	if (player:GetAttribute("Location") or "Hangar") ~= "City" or player:GetAttribute("IsDowned") == true then
		return
	end
	if player:GetAttribute("ModalOpen") == true then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local cam = Workspace.CurrentCamera
	if not root or not cam then
		return
	end
	local look = (cam.CFrame.LookVector + Vector3.new(0, 0.08, 0)).Unit
	local origin = root.Position + Vector3.new(0, 1.8, 0) + Vector3.new(look.X, 0, look.Z) * 1.2
	Remotes.GrenadeAction:FireServer(origin, look)
end

player:GetAttributeChangedSignal("ThrowGrenadeTrigger"):Connect(function()
	requestThrowGrenade()
end)

local function frameLobbyCameraBehindAvatar()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local camera = Workspace.CurrentCamera
	if root and camera then
		camera.CameraType = Enum.CameraType.Custom
		camera.CFrame = CFrame.lookAt(root.Position + Vector3.new(0, 6.2, 13.5), root.Position + Vector3.new(0, 2.4, -14))
	end
end

local function applyCameraState(popOutZoom: boolean?)
	local location = tostring(player:GetAttribute("Location") or "Hangar")
	local modalOpen = (player:GetAttribute("ModalOpen") == true)
	local unlockCursor = modalOpen or altCursorHeld
	local camera = Workspace.CurrentCamera
	local humanoid = getHumanoid()

	-- Block blaster firing while in Hangar, while a Modal is open, or while holding Alt to click HUD buttons on PC!
	player:SetAttribute("MenuOpen", (location == "Hangar") or unlockCursor)

	-- Keep TouchGui enabled in BOTH Walkable 3D Lobby AND City so mobile/iPad players walk & sprint freely!
	local pGui = player:FindFirstChildOfClass("PlayerGui")
	local touchGui = pGui and pGui:FindFirstChild("TouchGui")
	if touchGui and touchGui:IsA("ScreenGui") then
		touchGui.Enabled = not modalOpen
	end

	if camera then
		if camera.CameraType == Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Custom
		end
		if humanoid then
			camera.CameraSubject = humanoid
		end
	end

	if location == "Hangar" then
		player.CameraMode = Enum.CameraMode.Classic
		player.CameraMaxZoomDistance = 18
		player.CameraMinZoomDistance = 11.5
		task.delay(0.08, function()
			if tostring(player:GetAttribute("Location") or "Hangar") == "Hangar" then
				player.CameraMinZoomDistance = 6.5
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

	if unlockCursor then
		player.CameraMode = Enum.CameraMode.Classic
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
				if viewMode == "ThirdPerson" and (player:GetAttribute("Location") or "Hangar") == "City" then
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

for _, attr in { "Location", "ModalOpen", "IsDowned" } do
	player:GetAttributeChangedSignal(attr):Connect(function()
		syncSprintState(false)
		applyCameraState(viewMode == "ThirdPerson")
		if attr == "Location" then
			if player:GetAttribute("Location") == "City" then
				task.delay(0.08, equipAvailableBlaster)
				task.delay(0.30, equipAvailableBlaster)
			else
				task.delay(0.08, frameLobbyCameraBehindAvatar)
			end
		elseif attr == "ModalOpen" and player:GetAttribute("ModalOpen") ~= true then
			task.delay(0.05, equipAvailableBlaster)
		elseif attr == "IsDowned" and player:GetAttribute("IsDowned") ~= true then
			task.delay(0.12, equipAvailableBlaster)
		end
	end)
end

UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	local typing = (UserInputService:GetFocusedTextBox() ~= nil)
	if not typing then
		if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
			sprintHeld = true
			syncSprintState(false)
			return
		elseif input.KeyCode == Enum.KeyCode.LeftAlt or input.KeyCode == Enum.KeyCode.RightAlt then
			altCursorHeld = true
			applyCameraState(viewMode == "ThirdPerson")
			return
		elseif input.KeyCode == Enum.KeyCode.ButtonL3 then
			toggleSprint()
			return
		end
	end

	if processed then
		return
	end

	if input.KeyCode == Enum.KeyCode.Tab or input.KeyCode == Enum.KeyCode.V then
		if (player:GetAttribute("Location") or "Hangar") == "City" and player:GetAttribute("ModalOpen") ~= true then
			toggleViewMode()
		end
	elseif input.KeyCode == Enum.KeyCode.DPadUp then
		if (player:GetAttribute("Location") or "Hangar") == "City" and player:GetAttribute("ModalOpen") ~= true then
			toggleViewMode()
		end
	elseif input.KeyCode == Enum.KeyCode.G or input.KeyCode == Enum.KeyCode.Q then
		requestThrowGrenade()
	elseif input.KeyCode == Enum.KeyCode.ButtonY then
		if (player:GetAttribute("Location") or "Hangar") == "City" and player:GetAttribute("ModalOpen") ~= true then
			requestThrowGrenade()
		end
	end
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
		sprintHeld = false
		syncSprintState(false)
	elseif input.KeyCode == Enum.KeyCode.LeftAlt or input.KeyCode == Enum.KeyCode.RightAlt then
		altCursorHeld = false
		applyCameraState(viewMode == "ThirdPerson")
	end
end)

RunService.RenderStepped:Connect(function(dt: number)
	local location = tostring(player:GetAttribute("Location") or "Hangar")
	local camera = Workspace.CurrentCamera
	local humanoid = getHumanoid()

	if camera then
		if camera.CameraType == Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Custom
		end
		local activelyRunning = (player:GetAttribute("ClientSprinting") == true)
			and (humanoid ~= nil and humanoid.MoveDirection.Magnitude > 0.12)
		local targetFov = if activelyRunning then SPRINT_FOV else BASE_FOV
		currentFov += (targetFov - currentFov) * math.clamp(dt * 11, 0, 1)
		camera.FieldOfView = currentFov

		-- Subtle ground tremor when a Godzilla-sized Overlord Titan stomps nearby!
		if cameraShakeMag > 0.005 and humanoid then
			local rx = (math.random() - 0.5) * 2 * cameraShakeMag
			local ry = (math.random() - 0.5) * 2 * cameraShakeMag
			local baseOff = if location == "City" and viewMode == "ThirdPerson" then THIRD_PERSON_OFFSET else Vector3.zero
			humanoid.CameraOffset = baseOff + Vector3.new(rx, ry, 0)
			cameraShakeMag = math.max(0, cameraShakeMag - dt * 1.35)
			if cameraShakeMag <= 0.005 then
				cameraShakeMag = 0
				humanoid.CameraOffset = baseOff
			end
		end
	end

	if location == "Hangar" or player:GetAttribute("ModalOpen") == true or altCursorHeld then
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
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if character and humanoid and root and camera and humanoid.Health > 0 then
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

local function silenceSelfRevivePrompt(character: Model)
	local function checkDesc(inst: Instance)
		if inst:IsA("ProximityPrompt") and inst.Name == "TeammateRevivePrompt" then
			inst.MaxActivationDistance = 0
		end
	end
	for _, d in character:GetDescendants() do
		checkDesc(d)
	end
	character.DescendantAdded:Connect(checkDesc)
end

local function onCharacterAdded(character: Model)
	silenceSelfRevivePrompt(character)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then
		return
	end
	character.ChildRemoved:Connect(function(removed: Instance)
		if removed:IsA("Tool") then
			-- Wait 0.08s after unequip frame completes, then auto-re-equip if still in City combat!
			task.delay(0.08, equipAvailableBlaster)
		end
	end)
	task.defer(function()
		syncSprintState(true)
		applyCameraState(viewMode == "ThirdPerson")
		if (player:GetAttribute("Location") or "Hangar") == "Hangar" then
			task.delay(0.12, frameLobbyCameraBehindAvatar)
		end
	end)
	local backpack = player:WaitForChild("Backpack", 10)
	if backpack then
		backpack.ChildAdded:Connect(function(child: Instance)
			if child:IsA("Tool") then
				task.delay(0.06, equipAvailableBlaster)
			end
		end)
		task.delay(0.06, equipAvailableBlaster)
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

applyCameraState(false)

task.spawn(function()
	local pGui = player:WaitForChild("PlayerGui", 10)
	if pGui then
		pGui.ChildAdded:Connect(function(ch: Instance)
			if ch.Name == "TouchGui" and ch:IsA("ScreenGui") then
				ch.Enabled = (player:GetAttribute("ModalOpen") ~= true)
			end
		end)
	end
end)

--!strict
-- Manages Hangar 3D Armory Showcase camera + DepthOfField bokeh + live 3D Defender Mannequin wearing
-- the player's equipped/previewed 3D Armor Vest & holding their 3D Blaster (+ rotating 3D Grenade preview),
-- and seamless First-Person / Third-Person combat camera + Grenade throw hotkey ([G] / [ButtonY]) in Leo's City.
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
local standDisc = (hangarStage:FindFirstChild("DefenderStandDisc") or hangarStage:WaitForChild("VehicleAnchor")) :: BasePart
local cameraAnchor = hangarStage:WaitForChild("CameraAnchor") :: BasePart

-- Hide the old giant yellow car TurntableDisc if present so the Hangar reads cleanly as a tactical Defender Armory!
local oldCarDisc = hangarStage:FindFirstChild("TurntableDisc")
if oldCarDisc and oldCarDisc:IsA("BasePart") then
	oldCarDisc.Transparency = 1
end

local THIRD_PERSON_MIN_ZOOM = 5.5
local THIRD_PERSON_DEFAULT_ZOOM = 9.5
local THIRD_PERSON_MAX_ZOOM = 18
local THIRD_PERSON_OFFSET = Vector3.new(1.85, 0.55, 0)

type ViewMode = "FirstPerson" | "ThirdPerson"
local viewMode: ViewMode = "FirstPerson"

player:SetAttribute("CameraView", viewMode)
player:SetAttribute("MenuOpen", false)

local hangarDof = Lighting:FindFirstChild("HangarDepthOfField") :: DepthOfFieldEffect?
if not hangarDof then
	local dof = Instance.new("DepthOfFieldEffect")
	dof.Name = "HangarDepthOfField"
	dof.FarIntensity = 0.34
	dof.FocusDistance = 12.5
	dof.InFocusRadius = 15
	dof.NearIntensity = 0
	dof.Enabled = true
	dof.Parent = Lighting
	hangarDof = dof
end

local showcaseContainer = Instance.new("Folder")
showcaseContainer.Name = "ClientHangarShowcase"
showcaseContainer.Parent = hangarStage

local shownSignature = ""
local grenadePreviewModel: Model? = nil
local grenadeAnchorPos = standDisc.Position + Vector3.new(2.35, 3.2, 0.85)

local function computeAABB(inst: Instance): (Vector3, Vector3)
	local minV = Vector3.new(1e9, 1e9, 1e9)
	local maxV = Vector3.new(-1e9, -1e9, -1e9)
	for _, p in inst:GetDescendants() do
		if p:IsA("BasePart") then
			local cf = p.CFrame
			local hs = p.Size * 0.5
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local pt = cf:PointToWorldSpace(Vector3.new(sx * hs.X, sy * hs.Y, sz * hs.Z))
						minV = Vector3.new(math.min(minV.X, pt.X), math.min(minV.Y, pt.Y), math.min(minV.Z, pt.Z))
						maxV = Vector3.new(math.max(maxV.X, pt.X), math.max(maxV.Y, pt.Y), math.max(maxV.Z, pt.Z))
					end
				end
			end
		end
	end
	return (minV + maxV) * 0.5, (maxV - minV)
end

local function refreshHangarShowcase()
	local coreFolder = ReplicatedStorage:FindFirstChild("Core")
	local previewRoot = coreFolder and coreFolder:FindFirstChild("PreviewModels")
	if not previewRoot then
		return
	end

	local targetWeapon = tostring(player:GetAttribute("PreviewWeapon") or player:GetAttribute("EquippedWeapon") or "AutoBlaster")
	local targetArmor = tostring(player:GetAttribute("PreviewArmor") or player:GetAttribute("EquippedArmor") or "ScoutVest")
	local targetGrenade = tostring(player:GetAttribute("PreviewGrenade") or player:GetAttribute("EquippedGrenade") or "FragGrenade")

	local sig = targetWeapon .. "|" .. targetArmor .. "|" .. targetGrenade
	if sig == shownSignature then
		return
	end
	shownSignature = sig

	for _, c in showcaseContainer:GetChildren() do
		c:Destroy()
	end
	grenadePreviewModel = nil

	local manTemplate = previewRoot:FindFirstChild("DefenderMannequin")
	if manTemplate and manTemplate:IsA("Model") then
		local man = manTemplate:Clone()
		man.Name = "ShowcaseDefender"
		man.PrimaryPart = nil
		local hum = man:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.EvaluateStateMachine = false
			hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		end
		for _, p in man:GetDescendants() do
			if p:IsA("BasePart") then
				p.Anchored = true
				p.CanCollide = false
			elseif p:IsA("Motor6D") or p:IsA("AnimationConstraint") then
				p:Destroy()
			end
		end
		local mc, msz = computeAABB(man)
		man.WorldPivot = CFrame.new(mc)
		man.Parent = showcaseContainer

		local discHalfHeight = math.min(standDisc.Size.X, standDisc.Size.Y) * 0.5
		local discTopY = standDisc.Position.Y + discHalfHeight
		local lookTarget = Vector3.new(cameraAnchor.Position.X - 1.0, discTopY + msz.Y * 0.5, cameraAnchor.Position.Z)
		local standCenter = Vector3.new(standDisc.Position.X, discTopY + msz.Y * 0.5, standDisc.Position.Z)
		man:PivotTo(CFrame.lookAt(standCenter, lookTarget))

		-- Snap boot soles flush onto DefenderStandDisc top surface
		local lFoot = man:FindFirstChild("LeftFoot") :: BasePart?
		local rFoot = man:FindFirstChild("RightFoot") :: BasePart?
		if lFoot and rFoot then
			local footMinY = math.min(lFoot.Position.Y - lFoot.Size.Y * 0.5, rFoot.Position.Y - rFoot.Size.Y * 0.5)
			local deltaY = discTopY - footMinY
			if math.abs(deltaY) > 0.01 then
				man:PivotTo(man:GetPivot() + Vector3.new(0, deltaY, 0))
			end
		end

		-- Attach 3D Tactical Armor Vest to UpperTorso
		local upperTorso = man:FindFirstChild("UpperTorso") :: BasePart?
		local armorsBucket = previewRoot:FindFirstChild("Armors")
		local armorSrc = armorsBucket and (armorsBucket:FindFirstChild(targetArmor) or armorsBucket:FindFirstChild("ScoutVest"))
		if upperTorso and armorSrc and armorSrc:IsA("Model") then
			local vest = armorSrc:Clone()
			vest.Name = "ShowcaseVest"
			vest.PrimaryPart = nil
			local vc, _ = computeAABB(vest)
			vest.WorldPivot = CFrame.new(vc)
			vest:PivotTo(upperTorso.CFrame * CFrame.new(0, 0.04, 0))
			vest.Parent = man
		end

		-- Attach 3D Blaster held cleanly across the chest in a tactical ready stance!
		local weaponsBucket = previewRoot:FindFirstChild("Weapons")
		local weaponSrc = weaponsBucket and (weaponsBucket:FindFirstChild(targetWeapon) or weaponsBucket:FindFirstChild("AutoBlaster"))
		if upperTorso and weaponSrc and weaponSrc:IsA("Model") then
			-- Pose arms into a natural low-ready rifle cradle
			local rUpper = man:FindFirstChild("RightUpperArm") :: BasePart?
			local rLower = man:FindFirstChild("RightLowerArm") :: BasePart?
			local rHand = man:FindFirstChild("RightHand") :: BasePart?
			local lUpper = man:FindFirstChild("LeftUpperArm") :: BasePart?
			local lLower = man:FindFirstChild("LeftLowerArm") :: BasePart?
			local lHand = man:FindFirstChild("LeftHand") :: BasePart?
			if rUpper and rLower and rHand then
				rUpper.CFrame = upperTorso.CFrame * CFrame.new(1.18, 0.22, -0.24) * CFrame.Angles(math.rad(42), math.rad(14), math.rad(-10))
				rLower.CFrame = rUpper.CFrame * CFrame.new(0, -0.62, -0.18) * CFrame.Angles(math.rad(38), 0, 0)
				rHand.CFrame = rLower.CFrame * CFrame.new(0, -0.52, -0.08)
			end
			if lUpper and lLower and lHand then
				lUpper.CFrame = upperTorso.CFrame * CFrame.new(-1.12, 0.18, -0.34) * CFrame.Angles(math.rad(54), math.rad(-26), math.rad(16))
				lLower.CFrame = lUpper.CFrame * CFrame.new(0.22, -0.58, -0.24) * CFrame.Angles(math.rad(34), math.rad(-18), 0)
				lHand.CFrame = lLower.CFrame * CFrame.new(0.14, -0.48, -0.12)
			end

			local gun = weaponSrc:Clone()
			gun.Name = "ShowcaseWeapon"
			gun.PrimaryPart = nil
			gun:ScaleTo(gun:GetScale() * 1.05)
			local gc, _ = computeAABB(gun)
			gun.WorldPivot = CFrame.new(gc)
			-- Angle across chest (-Z of UpperTorso is front, +X is defender's right; point barrel toward defender's front-left so camera sees full 3D side silhouette!)
			gun:PivotTo(upperTorso.CFrame * CFrame.new(0.12, -0.18, -1.08) * CFrame.Angles(math.rad(10), math.rad(64), math.rad(-6)))
			gun.Parent = man
		end
	end

	-- Floating 3D Grenade display beside the Defender
	local grenadesBucket = previewRoot:FindFirstChild("Grenades")
	local grenSrc = grenadesBucket and (grenadesBucket:FindFirstChild(targetGrenade) or grenadesBucket:FindFirstChild("FragGrenade"))
	if grenSrc and grenSrc:IsA("Model") then
		local g = grenSrc:Clone()
		g.Name = "ShowcaseGrenade"
		g.PrimaryPart = nil
		g:ScaleTo(g:GetScale() * 0.78)
		local gc, _ = computeAABB(g)
		g.WorldPivot = CFrame.new(gc)
		grenadeAnchorPos = standDisc.Position + Vector3.new(2.05, 2.75, 0.55)
		g:PivotTo(CFrame.new(grenadeAnchorPos))
		g.Parent = showcaseContainer
		grenadePreviewModel = g
	end
end

local function getHumanoid(): Humanoid?
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local function equipAvailableBlaster()
	local character = player.Character
	local humanoid = getHumanoid()
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not character or not humanoid or not backpack or humanoid.Health <= 0 then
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

local function requestThrowGrenade()
	if (player:GetAttribute("Location") or "Hangar") ~= "City" then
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

local function applyCameraState(popOutZoom: boolean?)
	local location = tostring(player:GetAttribute("Location") or "Hangar")
	local modalOpen = (player:GetAttribute("ModalOpen") == true)
	local camera = Workspace.CurrentCamera
	local humanoid = getHumanoid()

	player:SetAttribute("MenuOpen", (location == "Hangar") or modalOpen)

	if hangarDof then
		hangarDof.Enabled = (location == "Hangar")
	end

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
			camera.FieldOfView = 42
			camera.CFrame = cameraAnchor.CFrame
		end
		return
	end

	if camera then
		if camera.CameraType == Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Custom
		end
		camera.FieldOfView = 70
		if humanoid then
			camera.CameraSubject = humanoid
		end
	end

	if modalOpen then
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

for _, attr in {
	"Location",
	"ModalOpen",
	"EquippedWeapon",
	"EquippedArmor",
	"EquippedGrenade",
	"PreviewWeapon",
	"PreviewArmor",
	"PreviewGrenade",
} do
	player:GetAttributeChangedSignal(attr):Connect(function()
		if attr == "Location" or attr == "ModalOpen" then
			applyCameraState(viewMode == "ThirdPerson")
			if attr == "Location" and player:GetAttribute("Location") == "City" then
				task.delay(0.12, equipAvailableBlaster)
			end
		else
			refreshHangarShowcase()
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
	elseif input.KeyCode == Enum.KeyCode.G or input.KeyCode == Enum.KeyCode.Q or input.KeyCode == Enum.KeyCode.ButtonY or input.KeyCode == Enum.KeyCode.ButtonL1 then
		requestThrowGrenade()
	end
end)

local t0 = os.clock()
RunService.RenderStepped:Connect(function()
	local location = tostring(player:GetAttribute("Location") or "Hangar")
	local camera = Workspace.CurrentCamera

	if location == "Hangar" then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
		local t = os.clock() - t0
		if camera then
			if camera.CameraType ~= Enum.CameraType.Scriptable then
				camera.CameraType = Enum.CameraType.Scriptable
			end
			camera.FieldOfView = 42
			local sway = CFrame.new(math.sin(t * 0.45) * 0.14, math.cos(t * 0.35) * 0.06, 0)
			camera.CFrame = cameraAnchor.CFrame * sway
		end
		if grenadePreviewModel and grenadePreviewModel.Parent then
			grenadePreviewModel:PivotTo(
				CFrame.new(grenadeAnchorPos + Vector3.new(0, math.sin(t * 2.1) * 0.12, 0))
					* CFrame.Angles(math.rad(10), t * 1.15, 0)
			)
		end
		return
	end

	if camera and camera.CameraType == Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Custom
	end

	if player:GetAttribute("ModalOpen") == true then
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

local function onCharacterAdded(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then
		return
	end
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

task.spawn(function()
	local pGui = player:WaitForChild("PlayerGui", 10)
	if pGui then
		pGui.ChildAdded:Connect(function(ch: Instance)
			if ch.Name == "TouchGui" and ch:IsA("ScreenGui") then
				ch.Enabled = ((player:GetAttribute("Location") or "Hangar") == "City")
			end
		end)
	end
end)

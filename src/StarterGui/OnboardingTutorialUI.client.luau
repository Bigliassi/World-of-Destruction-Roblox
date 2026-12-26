--!strict
--[[
	OnboardingTutorialUI.client.luau
	World of Destruction: Alien City Defense

	Sacred Center-Screen Aim Zone & Silent Onboarding Handshake:
	  1. Renders ZERO 2D on-screen tutorial cards or floating keycap boxes so the
	     center aiming zone and vehicle sightlines remain 100% unobstructed from second 0.
	  2. Softens any server-spawned starter target neon markers into grounded warm
	     tactical amber (`Color3.fromRGB(235, 162, 42)`, `SmoothPlastic`, `Transparency >= 0.48`).
	  3. Completes the server `TutorialEvent` ("Ready" -> "Complete") handshake cleanly
	     as soon as the player moves, drives, or fires.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- Always allow full visual HUD from second 0
player:SetAttribute("TutorialHudStage", 5)

--------------------------------------------------------------------------------
-- Starter Phase Completion Check
--------------------------------------------------------------------------------
local function hasUnlockedBeyondStarter(): boolean
	local eq = tostring(player:GetAttribute("EquippedVehicle") or "Compact")
	if eq ~= "" and eq ~= "Compact" then
		return true
	end
	local unlocked = tostring(player:GetAttribute("UnlockedVehicles") or "Compact")
	for token in string.gmatch(unlocked, "[%w_]+") do
		if token ~= "Compact" then
			return true
		end
	end
	return false
end

local function starterDrivingDone(): boolean
	if player:GetAttribute("TutorialComplete") == true then
		return true
	end
	if hasUnlockedBeyondStarter() then
		return true
	end
	local missionNum = tonumber(player:GetAttribute("MissionNumber")) or 1
	if missionNum >= 2 then
		return true
	end
	return false
end

do
	local deadline = os.clock() + 10
	while player:GetAttribute("DataLoaded") ~= true and os.clock() < deadline do
		if starterDrivingDone() then
			break
		end
		task.wait(0.2)
	end
end

for _, oldName in ipairs({ "WODOnboardingTutorialGui" }) do
	local old = playerGui:FindFirstChild(oldName)
	if old then
		old:Destroy()
	end
end
local old3D = Workspace:FindFirstChild("WODTutorial3DGuide")
if old3D then
	old3D:Destroy()
end

if starterDrivingDone() then
	return
end

--------------------------------------------------------------------------------
-- Remotes & Warm Tactical Amber Token
--------------------------------------------------------------------------------
local COL_TACTICAL_AMBER = Color3.fromRGB(235, 162, 42)

local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 10)
local function getRemote(name: string): RemoteEvent?
	if not remotesFolder then
		return nil
	end
	local r = remotesFolder:FindFirstChild(name) or remotesFolder:WaitForChild(name, 4)
	if r and r:IsA("RemoteEvent") then
		return r
	end
	return nil
end

local TutorialRemote = getRemote("TutorialEvent")

--------------------------------------------------------------------------------
-- Permanently Suppressed ScreenGui (Zero On-Screen Boxes Ever Rendered)
--------------------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "WODOnboardingTutorialGui"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 24
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Enabled = false
gui.Parent = playerGui

local gasPrompt = Instance.new("Frame")
gasPrompt.Name = "WordlessKeycapPrompt"
gasPrompt.Size = UDim2.fromOffset(0, 0)
gasPrompt.Visible = false
gasPrompt.BackgroundTransparency = 1
gasPrompt.Parent = gui

local touchPedalHalo = Instance.new("Frame")
touchPedalHalo.Name = "TouchGasPedalGlow"
touchPedalHalo.Size = UDim2.fromOffset(0, 0)
touchPedalHalo.Visible = false
touchPedalHalo.BackgroundTransparency = 1
touchPedalHalo.Parent = gui

--------------------------------------------------------------------------------
-- Soften Any Server-Spawned Neon Tutorial Props into Muted Warm Amber
--------------------------------------------------------------------------------
local softenedParts: { [Instance]: boolean } = (setmetatable({}, { __mode = "k" }) :: any)

local function softenServerTutorialVisuals()
	local container = Workspace:FindFirstChild("OnboardingTutorialTargets_" .. tostring(player.UserId))
	if not container then
		return
	end
	for _, desc in ipairs(container:GetDescendants()) do
		local d: any = desc
		if not softenedParts[desc] then
			if d:IsA("BasePart") then
				local lname = string.lower(tostring(d.Name))
				if
					string.find(lname, "ring", 1, true)
					or string.find(lname, "arrow", 1, true)
					or string.find(lname, "beacon", 1, true)
					or d.Material == Enum.Material.Neon
				then
					d.Material = Enum.Material.SmoothPlastic
					d.Reflectance = 0
					d.Transparency = math.max(tonumber(d.Transparency) or 0, 0.48)
					local c = d.Color
					if c.R > 0.85 and c.G > 0.85 and c.B > 0.85 then
						d.Color = COL_TACTICAL_AMBER
					end
				end
				softenedParts[desc] = true
			elseif d:IsA("PointLight") or d:IsA("SurfaceLight") or d:IsA("SpotLight") then
				d.Brightness = math.min(tonumber(d.Brightness) or 0.7, 0.7)
				softenedParts[desc] = true
			end
		end
	end
end

--------------------------------------------------------------------------------
-- Silent State Machine: Zero Popup Boxes, Clean Server Completion Handshake
--------------------------------------------------------------------------------
local tutorialRunning = false
local starterPhaseFinished = false
local fullyDisposed = false
local hasFiredOrMovedDeployed = false
local deployedSettleSec = 0.0
local onFootMoveAccum = 0.0

local connections: { RBXScriptConnection } = {}

local function track(conn: RBXScriptConnection)
	table.insert(connections, conn)
end

local function disposeEverything()
	if fullyDisposed then
		return
	end
	fullyDisposed = true
	for _, c in ipairs(connections) do
		c:Disconnect()
	end
	connections = {}
	table.clear(softenedParts)
	gasPrompt.Visible = false
	touchPedalHalo.Visible = false
	gui.Enabled = false
	player:SetAttribute("WODGuideTargetPos", nil)
	player:SetAttribute("TutorialActive", false)
	player:SetAttribute("TutorialHudStage", 5)
	local stray3D = Workspace:FindFirstChild("WODTutorial3DGuide")
	if stray3D then
		stray3D:Destroy()
	end
	if gui.Parent then
		gui:Destroy()
	end
end

local function finishStarterPhase()
	if starterPhaseFinished then
		return
	end
	starterPhaseFinished = true
	tutorialRunning = false
	if TutorialRemote then
		TutorialRemote:FireServer("Complete")
	end
	disposeEverything()
end

local function markDeployedShootOrMove()
	if fullyDisposed or starterPhaseFinished then
		return
	end
	if player:GetAttribute("InCommandLobby") == true then
		return
	end
	local cutsceneOrModal = (player:GetAttribute("HomeMenuActive") == true)
		or (player:GetAttribute("StoryCutscenePlaying") == true)
		or (player:GetAttribute("TriggerStoryCutscene") == true)
		or (tostring(player:GetAttribute("ActiveModal") or "") ~= "")
	if cutsceneOrModal then
		return
	end
	if deployedSettleSec >= 0.25 then
		hasFiredOrMovedDeployed = true
	end
end

track(player:GetAttributeChangedSignal("TriggerFireWeapon"):Connect(markDeployedShootOrMove))
track(player:GetAttributeChangedSignal("TriggerWeaponShot"):Connect(markDeployedShootOrMove))
track(player:GetAttributeChangedSignal("TouchFire"):Connect(function()
	if player:GetAttribute("TouchFire") == true then
		markDeployedShootOrMove()
	end
end))
track(UserInputService.InputBegan:Connect(function(inp: InputObject, processed: boolean)
	if processed or fullyDisposed or starterPhaseFinished then
		return
	end
	if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.KeyCode == Enum.KeyCode.ButtonR2 then
		markDeployedShootOrMove()
	end
end))

track(player.AttributeChanged:Connect(function(attrName: string)
	if fullyDisposed or starterPhaseFinished then
		return
	end
	if
		attrName == "EquippedVehicle"
		or attrName == "UnlockedVehicles"
		or attrName == "TutorialComplete"
		or attrName == "MissionNumber"
	then
		if starterDrivingDone() then
			finishStarterPhase()
		end
	elseif attrName == "OnGaragePad" and player:GetAttribute("OnGaragePad") == true then
		local canAfford = (player:GetAttribute("CanAffordNextVehicle") == true)
			or (player:GetAttribute("WODCanAffordNextCarHUD") == true)
		if canAfford and (tonumber(player:GetAttribute("TotalDestructions")) or 0) >= 3 then
			finishStarterPhase()
		end
	end
end))

if TutorialRemote then
	track(TutorialRemote.OnClientEvent:Connect(function(payload: any)
		if type(payload) ~= "table" or fullyDisposed then
			return
		end
		local kind = payload.Kind
		if kind == "Start" then
			if not tutorialRunning and not starterPhaseFinished then
				tutorialRunning = true
				player:SetAttribute("TutorialActive", true)
				player:SetAttribute("TutorialHudStage", 5)
				-- Keep ScreenGui permanently disabled so ZERO boxes ever appear on screen
				gui.Enabled = false
				gasPrompt.Visible = false
				touchPedalHalo.Visible = false
			end
		elseif kind == "Granted" or kind == "NotNeeded" then
			finishStarterPhase()
		end
	end))
end

local softenAccum = 1.0

local function getSpeedAndSeated(): (number, boolean)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and hum.SeatPart then
		local veh = hum.SeatPart:FindFirstAncestorOfClass("Model")
		local chassis = veh and (veh.PrimaryPart or veh:FindFirstChild("Chassis"))
		if chassis and chassis:IsA("BasePart") then
			local spd = math.max(
				chassis.AssemblyLinearVelocity.Magnitude * 0.68,
				tonumber(player:GetAttribute("VehicleSpeedMPH") or player:GetAttribute("SpeedMPH")) or 0
			)
			return spd, true
		end
	end
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		local spd = tonumber(player:GetAttribute("VehicleSpeedMPH")) or (root.AssemblyLinearVelocity.Magnitude * 0.68)
		return spd, false
	end
	return 0, false
end

track(RunService.RenderStepped:Connect(function(dt: number)
	if fullyDisposed then
		return
	end

	-- Guarantee zero UI boxes ever become visible
	if gui.Enabled then
		gui.Enabled = false
	end
	if gasPrompt.Visible then
		gasPrompt.Visible = false
	end
	if touchPedalHalo.Visible then
		touchPedalHalo.Visible = false
	end

	if player:GetAttribute("InCommandLobby") == true then
		deployedSettleSec = 0.0
		onFootMoveAccum = 0.0
		return
	end

	local cutsceneOrModalBlocking = (player:GetAttribute("HomeMenuActive") == true)
		or (player:GetAttribute("StoryCutscenePlaying") == true)
		or (player:GetAttribute("TriggerStoryCutscene") == true)
		or (tostring(player:GetAttribute("ActiveModal") or "") ~= "")

	if cutsceneOrModalBlocking or not tutorialRunning or starterPhaseFinished then
		return
	end

	deployedSettleSec += dt
	softenAccum += dt
	if softenAccum >= 1.2 then
		softenAccum = 0
		softenServerTutorialVisuals()
	end

	local speedMph, isSeatedInVehicle = getSpeedAndSeated()
	local totalSmashes = tonumber(player:GetAttribute("TotalDestructions")) or 0
	local missionProg = tonumber(player:GetAttribute("MissionProgress")) or 0

	if deployedSettleSec >= 0.35 then
		if isSeatedInVehicle and speedMph >= 3.5 then
			hasFiredOrMovedDeployed = true
		elseif not isSeatedInVehicle then
			local char = player.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hum and hum.MoveDirection.Magnitude > 0.18 then
				onFootMoveAccum += dt
				if onFootMoveAccum >= 0.28 then
					hasFiredOrMovedDeployed = true
				end
			else
				onFootMoveAccum = math.max(0, onFootMoveAccum - dt * 0.5)
			end
		end
		if totalSmashes > 0 or missionProg > 0 then
			hasFiredOrMovedDeployed = true
		end
	end

	if hasFiredOrMovedDeployed then
		finishStarterPhase()
	end
end))

--------------------------------------------------------------------------------
-- Startup: Wait for Home Menu, Opening 3D Story Cutscene & Wardrobe to Finish
--------------------------------------------------------------------------------
local function creatorOpen(): boolean
	local wardrobe = playerGui:FindFirstChild("WorldOfDestructionWardrobeGui")
	if wardrobe and wardrobe:IsA("ScreenGui") and wardrobe.Enabled then
		local modal = wardrobe:FindFirstChild("CreatorModal")
		if modal and modal:IsA("GuiObject") and modal.Visible then
			return true
		end
	end
	return false
end

task.spawn(function()
	task.wait(0.6)
	while not starterPhaseFinished and not fullyDisposed do
		if starterDrivingDone() then
			disposeEverything()
			return
		end
		local homeActive = (player:GetAttribute("HomeMenuActive") == true)
		local cutscenePlaying = (player:GetAttribute("StoryCutscenePlaying") == true)
			or (player:GetAttribute("TriggerStoryCutscene") == true)
		if not homeActive and not cutscenePlaying and not creatorOpen() then
			break
		end
		task.wait(0.15)
	end
	if starterPhaseFinished or fullyDisposed then
		return
	end
	if not player.Character then
		player.CharacterAdded:Wait()
	end
	task.wait(0.25)
	while
		not starterPhaseFinished
		and not fullyDisposed
		and (
			player:GetAttribute("StoryCutscenePlaying") == true
			or player:GetAttribute("TriggerStoryCutscene") == true
			or player:GetAttribute("HomeMenuActive") == true
		)
	do
		task.wait(0.15)
	end
	if starterPhaseFinished or fullyDisposed then
		return
	end
	if TutorialRemote then
		TutorialRemote:FireServer("Ready")
	end
	if not starterPhaseFinished and not tutorialRunning and not fullyDisposed then
		tutorialRunning = true
		player:SetAttribute("TutorialActive", true)
		player:SetAttribute("TutorialHudStage", 5)
		gui.Enabled = false
	end
end)

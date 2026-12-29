--!strict
--[[
	CrossPlatformController.client.luau
	Complete Cross-Platform Controller Compatibility & Haptic Feedback for World of Destruction (Ironhaven).

	Features:
	  1. Automatic Input Device Detection ("Keyboard", "Gamepad", "Touch"):
	     - Detects UserInputService:GetLastInputType() and TouchEnabled / GamepadEnabled
	     - Respects localPlayer:GetAttribute("ControlSchemeOverride") ("Auto", "PC Keyboard", "Console Gamepad", "iPad / Touch")
	     - Publishes localPlayer:SetAttribute("ActiveInputPlatform", platform) ("PC", "Console", or "Touch")
	  2. Console Gamepad Global Navigation, Shortcuts & Modal Focus Management (Xbox / PlayStation DualSense):
	     - ButtonY (Y / Triangle): Enter/Hijack nearest vehicle when on foot, or Exit vehicle when driving
	     - DPadUp: Summon Personal Vehicle (SpawnVehicle remote)
	     - DPadLeft: Toggle Garage & Speed Shop (ToggleShopUI attribute)
	     - DPadRight: Toggle Avatar Shop (ToggleAvatarUI attribute)
	     - DPadDown: Instant Repair Vehicle (RepairVehicle remote)
	     - ButtonStart (PS5 Options / Xbox Menu): Toggle Settings modal cleanly without resetting gameplay
	     - ButtonSelect (PS5 Touchpad Click): Left 100% untouched for native Roblox Virtual Mouse Cursor!
	     - ButtonB (B / Circle): Close any open UI modal (HomeMenu, SpeedShop, AvatarShop, Guide), or Tactical Dodge when on foot
	     - Gamepad Virtual Cursor & Modal Focus Management (GamepadService + GuiService.SelectedObject)
	     - Controller Haptic Rumble (HapticService): Pulses Large/Small vibration motors on DestructionOccurred, IsBoosting, and StyleCallout
	  3. Ergonomic iPad & Mobile Touch Driving/On-Foot HUD (WorldOfDestructionTouchGui):
	     - Left-Thumb Native Driving: Roblox's native left movement thumbstick remains 100% unobstructed while seated
	       (custom thumbstick, GAS, and REV buttons permanently hidden)
	     - Cohesive High-Contrast AAA Circular Glass-Obsidian Tactical Controls:
	       * Seated: BOOST (74x74 amber-gold rim) & EXIT (68x68 coral-red rim) in bottom-right corner
	       * On-Foot: FIRE (amber-gold rim), AIM (cool silver rim + amber-gold ADS active fill), and CAR (cool silver rim)
]]

local CollectionService = game:GetService("CollectionService")
local GamepadService = game:GetService("GamepadService")
local GuiService = game:GetService("GuiService")
local HapticService = game:GetService("HapticService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

pcall(function()
	StarterGui.VirtualCursorMode = Enum.VirtualCursorMode.Enabled
end)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

if localPlayer:GetAttribute("ControlSchemeOverride") == nil then
	localPlayer:SetAttribute("ControlSchemeOverride", "Auto")
end
if localPlayer:GetAttribute("TouchSteer") == nil then
	localPlayer:SetAttribute("TouchSteer", 0)
end
if localPlayer:GetAttribute("TouchThrottle") == nil then
	localPlayer:SetAttribute("TouchThrottle", false)
end
if localPlayer:GetAttribute("TouchBrake") == nil then
	localPlayer:SetAttribute("TouchBrake", false)
end
if localPlayer:GetAttribute("TouchNitro") == nil then
	localPlayer:SetAttribute("TouchNitro", false)
end
if localPlayer:GetAttribute("TouchDrift") == nil then
	localPlayer:SetAttribute("TouchDrift", false)
end
if localPlayer:GetAttribute("TouchHorn") == nil then
	localPlayer:SetAttribute("TouchHorn", false)
end
if localPlayer:GetAttribute("TouchFireWeapon") == nil then
	localPlayer:SetAttribute("TouchFireWeapon", false)
end

local gamepadR1FireHeld = false
local touchFireBtnHeld = false

-- Radial Deadzone & Smooth Cubic Response Tuning (Aiming & Driving)
local AIM_STICK_INNER_DEADZONE = 0.11
local AIM_STICK_OUTER_DEADZONE = 0.96
local AIM_STICK_CUBIC_WEIGHT = 0.65

local DRIVE_STICK_INNER_DEADZONE = 0.10
local DRIVE_STICK_OUTER_DEADZONE = 0.96
local DRIVE_STICK_CUBIC_WEIGHT = 0.58

-- 120ms Input Buffering for Evade-Dash & Vehicle-Interact (landings / reloads / cooldown tails)
local INPUT_BUFFER_WINDOW = 0.12
local bufferedEvadeDashUntil = 0.0
local bufferedVehicleInteractUntil = 0.0
local bufferedVehicleAllowSummon = false

local activeShownPrompt: ProximityPrompt? = nil
local fallbackPromptHoldPrompt: ProximityPrompt? = nil

ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
	activeShownPrompt = prompt
end)
ProximityPromptService.PromptHidden:Connect(function(prompt: ProximityPrompt)
	if activeShownPrompt == prompt then
		activeShownPrompt = nil
	end
	if fallbackPromptHoldPrompt == prompt then
		fallbackPromptHoldPrompt = nil
	end
end)

local function applyRadialCubicStickCurve(
	rawX: number,
	rawY: number,
	innerDeadzone: number,
	outerDeadzone: number,
	cubicWeight: number
): (number, number, number)
	local mag = math.sqrt(rawX * rawX + rawY * rawY)
	if mag <= innerDeadzone or mag < 0.0001 then
		return 0.0, 0.0, 0.0
	end
	local span = math.max(0.05, outerDeadzone - innerDeadzone)
	local norm = math.clamp((mag - innerDeadzone) / span, 0.0, 1.0)
	local curved = cubicWeight * (norm * norm * norm) + (1.0 - cubicWeight) * norm
	local invMag = 1.0 / mag
	return (rawX * invMag) * curved, (rawY * invMag) * curved, norm
end

local function applyDrivingRadialCubicSteer(rawX: number, rawY: number): number
	local radX, _, norm = applyRadialCubicStickCurve(
		rawX,
		rawY,
		DRIVE_STICK_INNER_DEADZONE,
		DRIVE_STICK_OUTER_DEADZONE,
		0.0
	)
	if norm <= 0.0001 then
		return 0.0
	end
	local absX = math.clamp(math.abs(radX), 0.0, 1.0)
	if absX < 0.02 then
		return 0.0
	end
	local curvedSteer = DRIVE_STICK_CUBIC_WEIGHT * (absX * absX * absX) + (1.0 - DRIVE_STICK_CUBIC_WEIGHT) * absX
	return (if radX >= 0 then 1.0 else -1.0) * curvedSteer
end

;(shared :: any).WODApplyRadialCubicStickCurve = applyRadialCubicStickCurve
;(shared :: any).WODApplyDrivingRadialCubicSteer = applyDrivingRadialCubicSteer

local exitRayParams = RaycastParams.new()
exitRayParams.FilterType = Enum.RaycastFilterType.Exclude
exitRayParams.IgnoreWater = true
exitRayParams.RespectCanCollide = true

--------------------------------------------------------------------------------
-- Remote & Seat Helpers
--------------------------------------------------------------------------------
local function getRemoteEvent(name: string): RemoteEvent?
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if remotes then
		local found = remotes:FindFirstChild(name)
		if found and found:IsA("RemoteEvent") then
			return found
		end
	end
	local rootFound = ReplicatedStorage:FindFirstChild(name)
	if rootFound and rootFound:IsA("RemoteEvent") then
		return rootFound
	end
	return nil
end

local function getHumanoid(): Humanoid?
	local char = localPlayer.Character
	return if char then char:FindFirstChildOfClass("Humanoid") else nil
end

local function isPlayerSeated(): boolean
	if localPlayer:GetAttribute("InVehicle") == true then
		return true
	end
	local hum = getHumanoid()
	return (hum ~= nil and (hum.SeatPart ~= nil or hum.Sit == true))
end

local function findNearestVehicle(origin: Vector3, maxDist: number): Model?
	local bestModel: Model? = nil
	local bestDist = maxDist

	for _, veh in ipairs(CollectionService:GetTagged("Vehicle")) do
		if veh:IsA("Model") and veh:GetAttribute("IsWrecked") ~= true and veh:GetAttribute("IsShowcase") ~= true and veh:GetAttribute("NonDrivable") ~= true then
			local seat = veh:FindFirstChild("DriveSeat") :: VehicleSeat?
			if seat and not seat.Disabled then
				local dist = (seat.Position - origin).Magnitude
				if dist < bestDist then
					bestDist = dist
					bestModel = veh
				end
			end
		end
	end

	return bestModel
end

local lastSummonAt = 0
local lastEnterExitAt = 0
local lastRepairAt = 0

local function summonPersonalVehicle()
	local now = os.clock()
	local sharedLast = tonumber(localPlayer:GetAttribute("LastVehicleSummonAt")) or 0
	if (now - lastSummonAt) < 1.0 or (now - sharedLast) < 1.0 then
		return
	end
	lastSummonAt = now
	localPlayer:SetAttribute("LastVehicleSummonAt", now)

	local equipped = localPlayer:GetAttribute("EquippedVehicle")
		or localPlayer:GetAttribute("SelectedVehicle")
		or "Compact"
	local spawnRemote = getRemoteEvent("SpawnVehicle") or getRemoteEvent("SummonVehicle")
	if spawnRemote then
		spawnRemote:FireServer(equipped, true)
	end
end

local function repairCurrentVehicle()
	local now = os.clock()
	localPlayer:SetAttribute("WODTriggerInstantFlip", now)
	if now - lastRepairAt < 0.8 then
		return
	end
	lastRepairAt = now

	local repairRemote = getRemoteEvent("RepairVehicle") or getRemoteEvent("RequestRepair")
	if repairRemote then
		repairRemote:FireServer()
	end
end

local function isTemporarilyLandingOrReloading(hum: Humanoid): boolean
	if
		localPlayer:GetAttribute("IsWeaponReloading") == true
		or localPlayer:GetAttribute("IsReloading") == true
	then
		return true
	end
	local st = hum:GetState()
	return st == Enum.HumanoidStateType.FallingDown
		or st == Enum.HumanoidStateType.GettingUp
		or st == Enum.HumanoidStateType.Ragdoll
end

local function tryExecuteVehicleInteract(now: number, allowSummonFallback: boolean): boolean
	local sharedLast = tonumber(localPlayer:GetAttribute("LastVehicleEnterExitAt")) or 0
	if (now - lastEnterExitAt) < 0.32 or (now - sharedLast) < 0.32 then
		return false
	end

	local char = localPlayer.Character
	local hum = getHumanoid()
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	if not char or not hum or not hrp or hum.Health <= 0 then
		return false
	end

	if hum.SeatPart ~= nil or hum.Sit == true then
		-- Delegate to OnFootController's shared 6-candidate ground-verified vehicle exit when available
		local sharedExitFn = (shared :: any).WODRequestCleanVehicleExit
		if type(sharedExitFn) == "function" then
			bufferedVehicleInteractUntil = 0.0
			lastEnterExitAt = now
			sharedExitFn()
			return true
		end

		bufferedVehicleInteractUntil = 0.0
		lastEnterExitAt = now
		localPlayer:SetAttribute("LastVehicleEnterExitAt", now)

		local camNow = Workspace.CurrentCamera
		if camNow then
			local lk = camNow.CFrame.LookVector
			local flatLk = Vector3.new(lk.X, 0, lk.Z)
			if flatLk.Magnitude > 0.01 then
				local uLk = flatLk.Unit
				localPlayer:SetAttribute("WODExitVehicleLookYaw", math.atan2(-uLk.X, -uLk.Z))
				localPlayer:SetAttribute("WODExitVehicleAt", now)
			end
		end

		local seatPart = hum.SeatPart
		local vehModel = if seatPart then seatPart:FindFirstAncestorOfClass("Model") else nil
		local chassis = if vehModel then (vehModel.PrimaryPart or (vehModel:FindFirstChild("Chassis") :: BasePart?)) else nil
		if chassis then
			local v = chassis.AssemblyLinearVelocity
			chassis.AssemblyLinearVelocity = Vector3.new(v.X * 0.15, math.min(0, v.Y), v.Z * 0.15)
			chassis.AssemblyAngularVelocity = Vector3.zero
		end

		local sharedComputeExitCF = (shared :: any).WODComputeSafeVehicleExitCFrame
		local safeExitCF: CFrame
		if type(sharedComputeExitCF) == "function" then
			safeExitCF = sharedComputeExitCF(char, hrp, seatPart, vehModel)
		else
			local refPart: BasePart = chassis or seatPart or hrp
			local filter: { Instance } = { char }
			if vehModel then
				table.insert(filter, vehModel)
			elseif seatPart then
				table.insert(filter, seatPart)
			end
			exitRayParams.FilterDescendantsInstances = filter

			local refCF = refPart.CFrame
			local flatLook = Vector3.new(refCF.LookVector.X, 0, refCF.LookVector.Z)
			flatLook = if flatLook.Magnitude > 0.05 then flatLook.Unit else Vector3.new(0, 0, -1)
			local flatRight = Vector3.new(refCF.RightVector.X, 0, refCF.RightVector.Z)
			flatRight = if flatRight.Magnitude > 0.05 then flatRight.Unit else Vector3.new(1, 0, 0)
			local sideOffset = math.max(2.4, refPart.Size.X * 0.5) + 3.8
			local rearOffset = math.max(3.5, refPart.Size.Z * 0.5) + 3.9
			local probeOrigin = refPart.Position + Vector3.new(0, 1.8, 0)
			local chosenPos: Vector3? = nil

			local candidates = {
				-flatRight * sideOffset,
				flatRight * sideOffset,
				-flatLook * rearOffset,
				flatLook * rearOffset,
			}
			for _, off in ipairs(candidates) do
				if not Workspace:Raycast(probeOrigin, off.Unit * (off.Magnitude + 0.9), exitRayParams) then
					local candXZ = refPart.Position + off
					local floorHit = Workspace:Raycast(candXZ + Vector3.new(0, 6.0, 0), Vector3.new(0, -24.0, 0), exitRayParams)
					if floorHit and floorHit.Normal.Y >= 0.55 and floorHit.Position.Y > -8.0 then
						chosenPos = Vector3.new(floorHit.Position.X, floorHit.Position.Y + 3.18, floorHit.Position.Z)
						break
					end
				end
			end
			local exitPos = chosenPos or (refPart.Position + Vector3.new(0, math.max(2.2, refPart.Size.Y * 0.5 + 3.4), 0))
			exitRayParams.FilterDescendantsInstances = {}
			safeExitCF = CFrame.lookAt(exitPos, exitPos + flatLook)
		end

		if seatPart then
			local seatWeld = seatPart:FindFirstChild("SeatWeld")
			if seatWeld then
				pcall(function()
					seatWeld:Destroy()
				end)
			end
		end

		hum.AutoRotate = true
		hum.Sit = false
		hum.Jump = true
		hum:ChangeState(Enum.HumanoidStateType.Jumping)
		hrp.CFrame = safeExitCF
		hrp.AssemblyLinearVelocity = Vector3.new(0, 4.5, 0)

		task.defer(function()
			if char and char.Parent and hrp.Parent and hum.Parent and hum.Health > 0 then
				hum.Sit = false
				hrp.CFrame = safeExitCF
				hrp.AssemblyLinearVelocity = Vector3.new(0, 3.5, 0)
			end
		end)

		local exitRemote = getRemoteEvent("VehicleExited")
		if exitRemote then
			exitRemote:FireServer(safeExitCF.Position)
		end
		return true
	else
		if isTemporarilyLandingOrReloading(hum) then
			return false
		end
		-- Enter / Hijack nearest vehicle when on foot, or summon Defender Vehicle if none nearby
		local nearest = findNearestVehicle(hrp.Position, 26)
		if nearest then
			bufferedVehicleInteractUntil = 0.0
			lastEnterExitAt = now
			localPlayer:SetAttribute("LastVehicleEnterExitAt", now)
			local enterRemote = getRemoteEvent("EnterNearestVehicle")
			if enterRemote then
				enterRemote:FireServer(nearest)
			end
			return true
		elseif allowSummonFallback then
			bufferedVehicleInteractUntil = 0.0
			lastEnterExitAt = now
			localPlayer:SetAttribute("LastVehicleEnterExitAt", now)
			summonPersonalVehicle()
			return true
		end
	end

	return false
end

local function enterOrExitVehicleAction()
	local now = os.clock()
	if not tryExecuteVehicleInteract(now, true) then
		-- 120ms input buffer so slightly early vehicle enter/exit presses during landings or reloads execute reliably!
		bufferedVehicleAllowSummon = true
		bufferedVehicleInteractUntil = now + INPUT_BUFFER_WINDOW
	end
end

--------------------------------------------------------------------------------
-- UI Modal Inspection & Gamepad Focus Management (GuiService.SelectedObject)
--------------------------------------------------------------------------------
local function getHomeMenuFrames(): (Frame?, GuiObject?, Frame?, GuiObject?)
	local gui = playerGui:FindFirstChild("WorldOfDestructionHomeMenuGui")
		or playerGui:FindFirstChild("HomeMenuAndSettingsUI")
	if not gui then
		return nil, nil, nil, nil
	end
	local homeOverlay = gui:FindFirstChild("HomeMenuOverlay") :: Frame?
	local settingsModal = (gui:FindFirstChild("SettingsModalBackdrop") or gui:FindFirstChild("SettingsModal")) :: GuiObject?
	local victoryModal = gui:FindFirstChild("GrandFinaleVictoryModal") :: Frame?
	local feedbackModal = gui:FindFirstChild("FeedbackModalBackdrop") :: GuiObject?
	return homeOverlay, settingsModal, victoryModal, feedbackModal
end

local function getSpeedShopModal(): Frame?
	local gui = playerGui:FindFirstChild("WorldOfDestructionShopGui")
		or playerGui:FindFirstChild("SpeedShopUI")
	if not gui then
		return nil
	end
	return gui:FindFirstChild("SpeedShopModal") :: Frame?
end

local function getAvatarShopModal(): Frame?
	local gui = playerGui:FindFirstChild("WorldOfDestructionWardrobeGui")
		or playerGui:FindFirstChild("CharacterCreatorAndWardrobeUI")
	if not gui then
		return nil
	end
	return gui:FindFirstChild("CreatorModal") :: Frame?
end

local function getGuideModal(): GuiObject?
	local gui = playerGui:FindFirstChild("CommanderAwardsGui")
		or playerGui:FindFirstChild("TutorialAndGuideGui")
		or playerGui:FindFirstChild("TutorialAndGuideUI")
	if not gui then
		return nil
	end
	return (gui:FindFirstChild("CommanderAwardsModal", true) or gui:FindFirstChild("ModalBackdrop")) :: GuiObject?
end

local function getMapModal(): GuiObject?
	local gui = playerGui:FindFirstChild("WODMapModalGui")
	if not gui then
		return nil
	end
	return (gui:FindFirstChild("MapModalBackdrop") or gui:FindFirstChild("InteractiveDefenseMapModal") or gui:FindFirstChild("InteractiveIronhavenMapModal")) :: GuiObject?
end

local function getSquadBoothModals(): (GuiObject?, GuiObject?)
	local hud = playerGui:FindFirstChild("WorldOfDestructionHUD")
	if not hud then
		return nil, nil
	end
	local partyModal = hud:FindFirstChild("SquadBoothPartyModal") :: GuiObject?
	local countdownCard = hud:FindFirstChild("SquadLaunchCountdownCard") :: GuiObject?
	return partyModal, countdownCard
end

local function getTopNonSquadModalRoot(): GuiObject?
	local homeOverlay, settingsModal, victoryModal, feedbackModal = getHomeMenuFrames()
	if feedbackModal and feedbackModal.Visible then
		return feedbackModal
	end
	if victoryModal and victoryModal.Visible then
		return victoryModal
	end
	if settingsModal and settingsModal.Visible then
		return settingsModal
	end
	local avatarModal = getAvatarShopModal()
	if avatarModal and avatarModal.Visible then
		return avatarModal
	end
	local shopModal = getSpeedShopModal()
	if shopModal and shopModal.Visible then
		return shopModal
	end
	local mapModal = getMapModal()
	if mapModal and mapModal.Visible then
		return mapModal
	end
	local guideModal = getGuideModal()
	if guideModal and guideModal.Visible then
		return guideModal
	end
	if homeOverlay and homeOverlay.Visible then
		return homeOverlay
	end
	return nil
end

local function getActiveModalRoot(): GuiObject?
	local topModal = getTopNonSquadModalRoot()
	if topModal then
		return topModal
	end
	local partyModal, countdownCard = getSquadBoothModals()
	if partyModal and partyModal.Visible then
		return partyModal
	end
	if countdownCard and countdownCard.Visible and localPlayer:GetAttribute("InCommandLobby") == true then
		return countdownCard
	end
	return nil
end

local function isAnyModalOpen(): boolean
	if
		tostring(localPlayer:GetAttribute("ActiveModal") or "") ~= ""
		or localPlayer:GetAttribute("StoryCutscenePlaying") == true
		or localPlayer:GetAttribute("TriggerStoryCutscene") == true
		or localPlayer:GetAttribute("StoryMoviePlaying") == true
		or localPlayer:GetAttribute("CutsceneActive") == true
	then
		return true
	end
	return getActiveModalRoot() ~= nil
end

local function isGuiChainVisible(obj: GuiObject): boolean
	local cur: Instance? = obj
	while cur and cur ~= playerGui do
		if cur:IsA("GuiObject") then
			if not cur.Visible then
				return false
			end
		elseif cur:IsA("LayerCollector") then
			if not cur.Enabled then
				return false
			end
		end
		cur = cur.Parent
	end
	return true
end

local MODAL_OPEN_FLAG_ATTRS = {
	"WODModalOpen_Garage",
	"WODModalOpen_Map",
	"WODModalOpen_Wardrobe",
	"WODModalOpen_Settings",
	"WODModalOpen_Guide",
}

local function isNonSquadModalOpen(): boolean
	if
		localPlayer:GetAttribute("HomeMenuActive") == true
		or tostring(localPlayer:GetAttribute("ActiveModal") or "") ~= ""
		or localPlayer:GetAttribute("StoryCutscenePlaying") == true
		or localPlayer:GetAttribute("TriggerStoryCutscene") == true
		or localPlayer:GetAttribute("StoryMoviePlaying") == true
		or localPlayer:GetAttribute("CutsceneActive") == true
	then
		return true
	end
	for _, openAttr in ipairs(MODAL_OPEN_FLAG_ATTRS) do
		if localPlayer:GetAttribute(openAttr) == true then
			return true
		end
	end
	return getTopNonSquadModalRoot() ~= nil
end

local PREFERRED_MODAL_BUTTON_NAMES = {
	"PartySizeBtn_1",
	"SquadStartNowBtn",
	"PlayNowBtn",
	"ClaimAllReadyButton",
	"TabBtn_Roadmap",
	"WeaponsTabBtn",
	"VestsTabBtn",
	"PlayCampaignBtn",
	"ContinueOverdriveBtn",
	"ActionBtn",
	"PlayWreckerBtn",
	"SaveAndPlayBtn",
	"TabControls",
	"ToggleBtn_1",
	"CloseButton",
	"CloseBtn",
}

local initializedSelectableModals: { [Instance]: RBXScriptConnection } = setmetatable({}, { __mode = "k" }) :: any
local cachedPrimaryButtonByModal: { [GuiObject]: GuiObject } = setmetatable({}, { __mode = "k" }) :: any

local function isSelectableInteractiveButton(desc: Instance): boolean
	if not (desc:IsA("TextButton") or desc:IsA("ImageButton")) then
		return false
	end
	local nm = desc.Name
	if
		string.find(nm, "Backdrop", 1, true) ~= nil
		or string.find(nm, "Scrim", 1, true) ~= nil
		or nm == "SliderTrack"
	then
		return false
	end
	return true
end

local function ensureButtonsSelectable(root: Instance)
	if initializedSelectableModals[root] ~= nil then
		return
	end
	for _, desc in ipairs(root:GetDescendants()) do
		if isSelectableInteractiveButton(desc) then
			(desc :: GuiButton).Selectable = true
		end
	end
	initializedSelectableModals[root] = root.DescendantAdded:Connect(function(desc: Instance)
		if isSelectableInteractiveButton(desc) then
			(desc :: GuiButton).Selectable = true
		end
	end)
end

local function findPrimaryButtonInModal(modalRoot: GuiObject): GuiObject?
	ensureButtonsSelectable(modalRoot)

	-- Priority primary button candidates by name across SquadBooth, HomeMenu, Settings, SpeedShop, AvatarShop, Guide
	for _, name in ipairs(PREFERRED_MODAL_BUTTON_NAMES) do
		local found = modalRoot:FindFirstChild(name, true)
		if found then
			if (found:IsA("TextButton") or found:IsA("ImageButton")) and isGuiChainVisible(found) then
				cachedPrimaryButtonByModal[modalRoot] = found
				return found
			end
			local face = found:FindFirstChild("ButtonFace")
			if face and face:IsA("TextButton") and isGuiChainVisible(face) then
				cachedPrimaryButtonByModal[modalRoot] = face
				return face
			end
		end
	end

	local cachedBtn = cachedPrimaryButtonByModal[modalRoot]
	if cachedBtn and cachedBtn.Parent and cachedBtn:IsDescendantOf(modalRoot) and isGuiChainVisible(cachedBtn) then
		return cachedBtn
	end

	for _, desc in ipairs(modalRoot:GetDescendants()) do
		if isSelectableInteractiveButton(desc) and (desc :: GuiObject).Visible and isGuiChainVisible(desc :: GuiObject) then
			cachedPrimaryButtonByModal[modalRoot] = desc :: GuiObject
			return desc :: GuiObject
		end
	end

	return nil
end

local lastFocusedModal: GuiObject? = nil
local lastCursorEnabledModal: GuiObject? = nil
local userManualVirtualCursor = false
local autoOpenedModalCursor = false
local wasInCommandLobby = (localPlayer:GetAttribute("InCommandLobby") == true)
local lastSquadDeployAt = 0

local function isGamepadVirtualCursorActive(): boolean
	local ok, enabled = pcall(function()
		return GamepadService.GamepadCursorEnabled
	end)
	return ok and enabled == true
end

local function handleModalClosedCursorEdge()
	if localPlayer:GetAttribute("CoachGamepadFocusActive") == true then
		lastCursorEnabledModal = nil
		lastFocusedModal = nil
		return
	end
	if lastCursorEnabledModal ~= nil then
		lastCursorEnabledModal = nil
		if autoOpenedModalCursor and not userManualVirtualCursor then
			autoOpenedModalCursor = false
			pcall(function()
				GamepadService:DisableGamepadCursor()
			end)
		else
			autoOpenedModalCursor = false
		end
		if not isGamepadVirtualCursorActive() and GuiService.SelectedObject ~= nil then
			GuiService.SelectedObject = nil
		end
	elseif lastFocusedModal ~= nil and not isGamepadVirtualCursorActive() then
		if GuiService.SelectedObject ~= nil then
			GuiService.SelectedObject = nil
		end
	end
	lastFocusedModal = nil
end

local function updateGamepadModalFocus()
	local activePlatform = tostring(localPlayer:GetAttribute("ActiveInputPlatform") or "PC")
	local modalRoot = getActiveModalRoot()
	local modalOpen = (modalRoot ~= nil)
	if localPlayer:GetAttribute("UIModalOpen") ~= modalOpen then
		localPlayer:SetAttribute("UIModalOpen", modalOpen)
	end

	if not modalRoot then
		-- Single edge transition ONLY when an auto-opened modal closes (NEVER disables userManualVirtualCursor in RenderStepped!)
		handleModalClosedCursorEdge()
		return
	end

	if activePlatform ~= "Console" then
		-- NEVER call GamepadService:DisableGamepadCursor() in the 0.12s poll when activePlatform ~= "Console"!
		return
	end

	pcall(function()
		GuiService.GuiNavigationEnabled = true
		GuiService.AutoSelectGuiEnabled = true
	end)
	ensureButtonsSelectable(modalRoot)

	-- Auto-enable PS5 / Xbox Virtual Mouse Cursor ONCE per modal open transition so cursor lands right on primary button!
	if modalRoot ~= lastCursorEnabledModal then
		local primaryBtn = findPrimaryButtonInModal(modalRoot)
		autoOpenedModalCursor = true
		pcall(function()
			GamepadService:EnableGamepadCursor(primaryBtn or modalRoot)
		end)
		lastCursorEnabledModal = modalRoot
		if primaryBtn and not isGamepadVirtualCursorActive() then
			GuiService.SelectedObject = primaryBtn
		end
		lastFocusedModal = modalRoot
		return
	end

	-- CRITICAL: While GamepadService.GamepadCursorEnabled == true on Console, NEVER force-overwrite
	-- GuiService.SelectedObject in RenderStepped (that would yank the PS5 virtual cursor back to the default button!).
	if isGamepadVirtualCursorActive() then
		lastFocusedModal = modalRoot
		return
	end

	local currentSel = GuiService.SelectedObject
	local needsFocus = (modalRoot ~= lastFocusedModal)
		or (currentSel == nil)
		or (not currentSel:IsDescendantOf(modalRoot))
		or (not isGuiChainVisible(currentSel))

	if needsFocus then
		local primaryBtn = findPrimaryButtonInModal(modalRoot)
		if primaryBtn then
			GuiService.SelectedObject = primaryBtn
			lastFocusedModal = modalRoot
		end
	end
end

local function closeAnyOpenModal(): boolean
	local closedAny = false
	local homeOverlay, settingsModal, victoryModal, feedbackModal = getHomeMenuFrames()

	if feedbackModal and feedbackModal.Visible then
		feedbackModal.Visible = false
		closedAny = true
	end
	if victoryModal and victoryModal.Visible then
		victoryModal.Visible = false
		closedAny = true
	end
	if settingsModal and settingsModal.Visible then
		localPlayer:SetAttribute("ToggleSettingsUI", not (localPlayer:GetAttribute("ToggleSettingsUI") == true))
		if settingsModal.Visible then
			settingsModal.Visible = false
		end
		closedAny = true
	end

	local mapModal = getMapModal()
	if mapModal and mapModal.Visible then
		mapModal.Visible = false
		closedAny = true
	end

	local avatarModal = getAvatarShopModal()
	if avatarModal and avatarModal.Visible then
		localPlayer:SetAttribute("ToggleAvatarUI", not (localPlayer:GetAttribute("ToggleAvatarUI") == true))
		if avatarModal.Visible then
			avatarModal.Visible = false
		end
		closedAny = true
	end

	local shopModal = getSpeedShopModal()
	if shopModal and shopModal.Visible then
		localPlayer:SetAttribute("ToggleShopUI", not (localPlayer:GetAttribute("ToggleShopUI") == true))
		if shopModal.Visible then
			shopModal.Visible = false
		end
		closedAny = true
	end

	local guideModal = getGuideModal()
	if guideModal and guideModal.Visible then
		guideModal.Visible = false
		closedAny = true
	end

	if not closedAny and homeOverlay and homeOverlay.Visible then
		homeOverlay.Visible = false
		localPlayer:SetAttribute("HomeMenuActive", false)
		localPlayer:SetAttribute("HomeMenuCameraActive", false)
		closedAny = true
	end

	if tostring(localPlayer:GetAttribute("ActiveModal") or "") ~= "" then
		localPlayer:SetAttribute("ActiveModal", "")
		closedAny = true
	end

	for _, openAttr in ipairs(MODAL_OPEN_FLAG_ATTRS) do
		if localPlayer:GetAttribute(openAttr) == true then
			localPlayer:SetAttribute(openAttr, false)
			closedAny = true
		end
	end

	-- If SquadBoothPartyModal or SquadLaunchCountdownCard is visible in the Command Lobby (InSquadBoothId >= 1),
	-- pressing Circle (ButtonB) cleanly fires SquadDeployNow:FireServer("LeaveBooth", boothId) to exit the squad pod!
	if not closedAny and localPlayer:GetAttribute("InCommandLobby") == true then
		local boothId = tonumber(localPlayer:GetAttribute("InSquadBoothId")) or 0
		local partyModal, countdownCard = getSquadBoothModals()
		local squadUiVisible = (partyModal ~= nil and partyModal.Visible)
			or (countdownCard ~= nil and countdownCard.Visible)
		if boothId >= 1 and squadUiVisible then
			local deployRemote = getRemoteEvent("SquadDeployNow")
			if deployRemote then
				deployRemote:FireServer("LeaveBooth", math.max(1, math.floor(boothId)))
			end
			closedAny = true
		end
	end

	if closedAny then
		local stillOpen = isAnyModalOpen()
		localPlayer:SetAttribute("LastModalClosedAt", os.clock())
		localPlayer:SetAttribute("UIModalOpen", stillOpen)
		if not stillOpen then
			handleModalClosedCursorEdge()
		end
		updateGamepadModalFocus()
	end

	return closedAny
end

local function toggleSettingsOrMenuModal()
	local homeOverlay, settingsModal, _, feedbackModal = getHomeMenuFrames()
	if feedbackModal and feedbackModal.Visible then
		feedbackModal.Visible = false
		updateGamepadModalFocus()
		return
	end

	if settingsModal and settingsModal.Visible then
		local nextFlag = not (localPlayer:GetAttribute("ToggleSettingsUI") == true)
		localPlayer:SetAttribute("ToggleSettingsUI", nextFlag)
		if settingsModal.Visible then
			settingsModal.Visible = false
		end
		if localPlayer:GetAttribute("WODModalOpen_Settings") == true then
			localPlayer:SetAttribute("WODModalOpen_Settings", false)
		end
		if tostring(localPlayer:GetAttribute("ActiveModal") or "") == "Settings" then
			localPlayer:SetAttribute("ActiveModal", if homeOverlay and homeOverlay.Visible then "HomeMenu" else "")
		end
		updateGamepadModalFocus()
		return
	end

	-- If another shop/wardrobe/map modal is currently open, close it cleanly before opening Settings
	if not (homeOverlay and homeOverlay.Visible) and getTopNonSquadModalRoot() ~= nil then
		closeAnyOpenModal()
	end

	local nextFlag = not (localPlayer:GetAttribute("ToggleSettingsUI") == true)
	localPlayer:SetAttribute("ToggleSettingsUI", nextFlag)
	if settingsModal and not settingsModal.Visible then
		localPlayer:SetAttribute("ActiveModal", "Settings")
	end

	task.defer(updateGamepadModalFocus)
end

--------------------------------------------------------------------------------
-- 1. Automatic Device & Input Recognition ("PC", "Tablet", "Phone", "Console")
--    Uses Roblox's UserInputService.PreferredInput + GuiService:IsTenFootInterface()
--    + ViewportSize physical form-factor classification + instant hot-swap!
--------------------------------------------------------------------------------
local touchGui: ScreenGui? = nil
local layoutTouchZonesRef: (() -> ())? = nil
local lastGamepadHardwareInputAt = if string.find(UserInputService:GetLastInputType().Name, "Gamepad") ~= nil
	then os.clock()
	else -100.0

local function isTenFootConsole(): boolean
	local ok, res = pcall(function()
		return GuiService:IsTenFootInterface()
	end)
	return ok and res == true
end

local function readPreferredInputName(): string
	local ok, pref = pcall(function()
		return (UserInputService :: any).PreferredInput
	end)
	if ok and pref ~= nil then
		local pName = if typeof(pref) == "EnumItem" then pref.Name else tostring(pref)
		return pName
	end
	return ""
end

local function isGamepadProtectedFromSyntheticMouse(): boolean
	if isGamepadVirtualCursorActive() then
		return true
	end
	if isTenFootConsole() then
		return true
	end
	if string.find(readPreferredInputName(), "Gamepad") ~= nil then
		return true
	end
	if (os.clock() - lastGamepadHardwareInputAt) < 2.5 then
		return true
	end
	return false
end

local function isMouseInputType(t: Enum.UserInputType): boolean
	return t == Enum.UserInputType.MouseMovement
		or t == Enum.UserInputType.MouseButton1
		or t == Enum.UserInputType.MouseButton2
		or t == Enum.UserInputType.MouseButton3
		or t == Enum.UserInputType.MouseWheel
		or string.find(t.Name, "Mouse") ~= nil
end

local function classifyTouchFormFactor(): ("Tablet" | "Phone")
	local cam = Workspace.CurrentCamera
	local vp = if cam then cam.ViewportSize else Vector2.new(1024, 768)
	if touchGui and touchGui.AbsoluteSize.X > vp.X then
		vp = touchGui.AbsoluteSize
	end
	local minEdge = math.min(vp.X, vp.Y)
	local maxEdge = math.max(vp.X, vp.Y)
	local aspect = if minEdge > 0 then (maxEdge / minEdge) else 1.77
	-- Real phones report shortest logical axis in [100..579] with wide aspect > 1.66; tablets >= 580 or 4:3/16:10 >= 500
	if minEdge >= 100 and minEdge < 580 and not (minEdge >= 500 and aspect <= 1.66) then
		return "Phone"
	end
	return "Tablet"
end

local function detectRawInputDevice(inputType: Enum.UserInputType?): ("Keyboard" | "Gamepad" | "Touch")
	local prefName = readPreferredInputName()
	local isPureTouchPref = (string.find(prefName, "Touch") ~= nil)
		or (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled and not UserInputService.GamepadEnabled)
	local gamepadProtected = isGamepadProtectedFromSyntheticMouse()

	-- 1) Immediate explicit hardware event trigger when switching mid-session
	--    CRITICAL: Roblox GamepadService Virtual Cursor synthesizes MouseMovement & MouseButton1!
	--    NEVER allow Mouse* to return "Keyboard" when gamepadProtected is true; only a physical
	--    Enum.UserInputType.Keyboard press (when not isTenFootConsole()) can switch from Gamepad to Keyboard!
	if inputType ~= nil then
		local eName = inputType.Name
		if string.find(eName, "Gamepad") ~= nil then
			return "Gamepad"
		elseif inputType == Enum.UserInputType.Touch then
			return "Touch"
		elseif inputType == Enum.UserInputType.Keyboard then
			return if isTenFootConsole() then "Gamepad" else "Keyboard"
		elseif isMouseInputType(inputType) then
			if gamepadProtected then
				return "Gamepad"
			elseif UserInputService.KeyboardEnabled and not isPureTouchPref then
				return "Keyboard"
			end
		end
	end

	-- 2) Ten-foot console TV interface (Xbox / PlayStation) or active Gamepad Virtual Cursor / recent Gamepad hardware input
	if isTenFootConsole() or isGamepadVirtualCursorActive() or (os.clock() - lastGamepadHardwareInputAt) < 2.5 then
		return "Gamepad"
	end

	-- 3) Official Roblox UserInputService.PreferredInput (handles hybrid touchscreen laptops, iPads with controllers, etc.)
	if string.find(prefName, "Gamepad") ~= nil then
		return "Gamepad"
	elseif string.find(prefName, "Touch") ~= nil then
		return "Touch"
	elseif string.find(prefName, "Keyboard") ~= nil then
		return "Keyboard"
	end

	-- 4) Fallback to LastInputType & capability flags
	local lastType = UserInputService:GetLastInputType()
	local name = lastType.Name
	if string.find(name, "Gamepad") ~= nil then
		return "Gamepad"
	elseif lastType == Enum.UserInputType.Touch then
		return "Touch"
	elseif lastType == Enum.UserInputType.Keyboard or lastType == Enum.UserInputType.TextInput then
		return if isTenFootConsole() then "Gamepad" else "Keyboard"
	elseif isMouseInputType(lastType) then
		if gamepadProtected then
			return "Gamepad"
		end
		return "Keyboard"
	end

	if UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled then
		return "Gamepad"
	elseif UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return "Touch"
	end
	return "Keyboard"
end

local function resolveActiveInputPlatform(
	lastInputType: Enum.UserInputType?
): ("PC" | "Console" | "Touch", "Keyboard" | "Gamepad" | "Touch", "PC" | "Tablet" | "Phone" | "Console")
	local override = tostring(localPlayer:GetAttribute("ControlSchemeOverride") or "Auto")
	local lower = string.lower(override)

	if string.find(lower, "console") ~= nil or string.find(lower, "gamepad") ~= nil then
		return "Console", "Gamepad", "Console"
	elseif string.find(lower, "ipad") ~= nil or string.find(lower, "tablet") ~= nil then
		return "Touch", "Touch", "Tablet"
	elseif string.find(lower, "phone") ~= nil then
		return "Touch", "Touch", "Phone"
	elseif string.find(lower, "touch") ~= nil or string.find(lower, "mobile") ~= nil then
		return "Touch", "Touch", classifyTouchFormFactor()
	elseif string.find(lower, "pc") ~= nil or string.find(lower, "keyboard") ~= nil then
		return "PC", "Keyboard", "PC"
	end

	local rawDevice = detectRawInputDevice(lastInputType)
	if rawDevice == "Gamepad" then
		return "Console", "Gamepad", "Console"
	elseif rawDevice == "Touch" then
		return "Touch", "Touch", classifyTouchFormFactor()
	else
		return "PC", "Keyboard", "PC"
	end
end

local function refreshInputPlatform(lastInputType: Enum.UserInputType?)
	local platform, device, deviceProfile = resolveActiveInputPlatform(lastInputType)

	if localPlayer:GetAttribute("ActiveInputPlatform") ~= platform then
		localPlayer:SetAttribute("ActiveInputPlatform", platform)
	end
	if localPlayer:GetAttribute("InputDevice") ~= device then
		localPlayer:SetAttribute("InputDevice", device)
	end
	if localPlayer:GetAttribute("ActiveDeviceProfile") ~= deviceProfile then
		localPlayer:SetAttribute("ActiveDeviceProfile", deviceProfile)
	end

	-- Hide legacy basic TouchControls in WorldOfDestructionHUD so only our ergonomic WorldOfDestructionTouchGui renders
	local mainHud = playerGui:FindFirstChild("WorldOfDestructionHUD")
	if mainHud then
		local legacyTouch = mainHud:FindFirstChild("TouchControls")
		if legacyTouch and legacyTouch:IsA("GuiObject") then
			legacyTouch.Visible = false
		end
	end

	if touchGui then
		local homeActive = localPlayer:GetAttribute("HomeMenuActive") == true
		local activeModal = tostring(localPlayer:GetAttribute("ActiveModal") or "")
		local tutStage = tonumber(localPlayer:GetAttribute("TutorialHudStage"))
		local tutHidden = (tutStage ~= nil and tutStage < 1)
		local inLobbyNow = localPlayer:GetAttribute("InCommandLobby") == true
		touchGui.Enabled = (platform == "Touch")
			and (not inLobbyNow)
			and (not homeActive)
			and (activeModal == "")
			and (not isAnyModalOpen())
			and (not tutHidden)
	end

	if layoutTouchZonesRef then
		layoutTouchZonesRef()
	end
	updateGamepadModalFocus()
end

--------------------------------------------------------------------------------
-- 2. Controller Haptic Rumble (HapticService)
--------------------------------------------------------------------------------
local motorToken: { [Enum.VibrationMotor]: number } = {}
local wasBoosting = false

local function setMotorStrength(motor: Enum.VibrationMotor, intensity: number)
	local clamped = math.clamp(intensity, 0, 1)
	pcall(function()
		HapticService:SetMotor(Enum.UserInputType.Gamepad1, motor, clamped)
	end)
end

local function pulseHapticMotor(motor: Enum.VibrationMotor, intensity: number, duration: number)
	local token = (motorToken[motor] or 0) + 1
	motorToken[motor] = token
	setMotorStrength(motor, intensity)

	task.delay(duration, function()
		if motorToken[motor] == token then
			-- Restore gentle boost vibration if still boosting, else 0
			if localPlayer:GetAttribute("IsBoosting") == true then
				setMotorStrength(
					motor,
					if motor == Enum.VibrationMotor.Small then 0.35 else 0.22
				)
			else
				setMotorStrength(motor, 0)
			end
		end
	end)
end

local function triggerSmashHaptics(intensityScale: number?)
	local scale = math.clamp(tonumber(intensityScale) or 1.0, 0.35, 1.0)
	pulseHapticMotor(Enum.VibrationMotor.Large, 0.78 * scale, 0.16)
	pulseHapticMotor(Enum.VibrationMotor.Small, 0.58 * scale, 0.12)
end

local function triggerJackpotOrCalloutHaptics(calloutText: string)
	local upper = string.upper(calloutText)
	local isJackpot = string.find(upper, "JACKPOT") ~= nil
		or string.find(upper, "OVERDRIVE") ~= nil
		or string.find(upper, "LIBERATED") ~= nil
		or string.find(upper, "BOSS") ~= nil

	if isJackpot then
		pulseHapticMotor(Enum.VibrationMotor.Large, 1.0, 0.28)
		pulseHapticMotor(Enum.VibrationMotor.Small, 0.95, 0.28)
		task.delay(0.34, function()
			pulseHapticMotor(Enum.VibrationMotor.Large, 1.0, 0.32)
			pulseHapticMotor(Enum.VibrationMotor.Small, 0.90, 0.32)
		end)
	else
		pulseHapticMotor(Enum.VibrationMotor.Large, 0.55, 0.14)
		pulseHapticMotor(Enum.VibrationMotor.Small, 0.65, 0.14)
	end
end

localPlayer:GetAttributeChangedSignal("IsBoosting"):Connect(function()
	local boostingNow = localPlayer:GetAttribute("IsBoosting") == true
	if localPlayer:GetAttribute("InCommandLobby") == true then
		wasBoosting = false
		setMotorStrength(Enum.VibrationMotor.Large, 0)
		setMotorStrength(Enum.VibrationMotor.Small, 0)
		return
	end
	if boostingNow and not wasBoosting then
		wasBoosting = true
		pulseHapticMotor(Enum.VibrationMotor.Large, 0.62, 0.18)
		pulseHapticMotor(Enum.VibrationMotor.Small, 0.75, 0.22)
	elseif not boostingNow and wasBoosting then
		wasBoosting = false
		setMotorStrength(Enum.VibrationMotor.Large, 0)
		setMotorStrength(Enum.VibrationMotor.Small, 0)
	end
end)

local lastTotalDestructions = tonumber(localPlayer:GetAttribute("TotalDestructions")) or 0
localPlayer:GetAttributeChangedSignal("TotalDestructions"):Connect(function()
	local nowCount = tonumber(localPlayer:GetAttribute("TotalDestructions")) or 0
	if localPlayer:GetAttribute("InCommandLobby") == true then
		lastTotalDestructions = nowCount
		return
	end
	if nowCount > lastTotalDestructions then
		triggerSmashHaptics(0.85)
	end
	lastTotalDestructions = nowCount
end)

task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
	if not remotes then
		return
	end

	local function connectRemote(name: string, callback: (...any) -> ())
		local r = remotes:FindFirstChild(name)
		if r and r:IsA("RemoteEvent") then
			r.OnClientEvent:Connect(callback)
		end
	end

	connectRemote("DestructionOccurred", function(payload: any)
		if localPlayer:GetAttribute("InCommandLobby") == true then
			return
		end
		local isHeavy = type(payload) == "table" and (payload.IsHeavy == true or (tonumber(payload.CashEarned) or 0) >= 250)
		triggerSmashHaptics(if isHeavy then 1.0 else 0.78)
	end)

	connectRemote("ExplosionEffect", function()
		if localPlayer:GetAttribute("InCommandLobby") == true then
			return
		end
		pulseHapticMotor(Enum.VibrationMotor.Large, 1.0, 0.30)
		pulseHapticMotor(Enum.VibrationMotor.Small, 0.85, 0.26)
	end)

	connectRemote("StyleCallout", function(arg1: any, _arg2: any)
		if localPlayer:GetAttribute("InCommandLobby") == true then
			return
		end
		local text = if type(arg1) == "table" then tostring(arg1.Text or arg1.Title or "JACKPOT") else tostring(arg1 or "")
		triggerJackpotOrCalloutHaptics(text)
	end)

	remotes.ChildAdded:Connect(function(child: Instance)
		if not child:IsA("RemoteEvent") then
			return
		end
		if child.Name == "DestructionOccurred" then
			child.OnClientEvent:Connect(function()
				if localPlayer:GetAttribute("InCommandLobby") == true then
					return
				end
				triggerSmashHaptics(0.85)
			end)
		elseif child.Name == "StyleCallout" then
			child.OnClientEvent:Connect(function(arg1: any)
				if localPlayer:GetAttribute("InCommandLobby") == true then
					return
				end
				local text = if type(arg1) == "table" then tostring(arg1.Text or arg1.Title or "JACKPOT") else tostring(arg1 or "")
				triggerJackpotOrCalloutHaptics(text)
			end)
		elseif child.Name == "ExplosionEffect" then
			child.OnClientEvent:Connect(function()
				if localPlayer:GetAttribute("InCommandLobby") == true then
					return
				end
				pulseHapticMotor(Enum.VibrationMotor.Large, 1.0, 0.30)
				pulseHapticMotor(Enum.VibrationMotor.Small, 0.85, 0.26)
			end)
		end
	end)
end)

--------------------------------------------------------------------------------
-- 3. Ergonomic iPad & Mobile Touch Driving/On-Foot HUD (WorldOfDestructionTouchGui)
--------------------------------------------------------------------------------
local existingTouchGui = playerGui:FindFirstChild("WorldOfDestructionTouchGui")
if existingTouchGui then
	existingTouchGui:Destroy()
end

local createdTouchGui = Instance.new("ScreenGui")
createdTouchGui.Name = "WorldOfDestructionTouchGui"
createdTouchGui.IgnoreGuiInset = true
createdTouchGui.ResetOnSpawn = false
createdTouchGui.DisplayOrder = 12
createdTouchGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
createdTouchGui.Enabled = false
createdTouchGui.Parent = playerGui
touchGui = createdTouchGui

local touchScale = Instance.new("UIScale")
touchScale.Name = "TouchHUDAutoScale"
touchScale.Scale = 1.0
touchScale.Parent = createdTouchGui

local function updateTouchHudScale()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local vp = cam.ViewportSize
	if vp.X > 0 and vp.Y > 0 then
		if math.min(vp.X, vp.Y) >= 600 then
			-- 1.0x crisp tablet scale on 1024x768+ iPads so button offsets match Roblox native TouchGui JumpButton!
			touchScale.Scale = math.clamp(math.min(vp.X / 1024, vp.Y / 720), 0.85, 1.05)
		else
			touchScale.Scale = math.clamp(math.min(vp.X / 960, vp.Y / 500), 0.65, 0.90)
		end
	end
end
if Workspace.CurrentCamera then
	Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateTouchHudScale)
	updateTouchHudScale()
end
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	if Workspace.CurrentCamera then
		Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateTouchHudScale)
		updateTouchHudScale()
	end
end)

local TOUCH_OBSIDIAN_FILL = Color3.fromRGB(12, 16, 23)     -- Matte glass-obsidian fill
local TOUCH_AMBER_GOLD = Color3.fromRGB(245, 158, 11)      -- #F59E0B primary rim & ADS active fill
local TOUCH_COOL_SILVER = Color3.fromRGB(203, 213, 225)    -- #CBD5E1 secondary rim
local TOUCH_CORAL_RED = Color3.fromRGB(248, 113, 113)      -- #F87171 exit rim
local TOUCH_LABEL_WHITE = Color3.fromRGB(248, 250, 252)    -- #F8FAFC bold white labels

local function addCorner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function addCircleCorner(parent: Instance)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0.5, 0)
	c.Parent = parent
end

local function addStroke(parent: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0.08
	s.Parent = parent
	return s
end

-- 3A. Dedicated Full-Screen Transparent Containers: touchDriveCluster (Seated) & touchShootCluster (On-Foot)
local touchDriveCluster = Instance.new("Frame")
touchDriveCluster.Name = "TouchDriveCluster"
touchDriveCluster.Size = UDim2.fromScale(1, 1)
touchDriveCluster.Position = UDim2.fromOffset(0, 0)
touchDriveCluster.BackgroundTransparency = 1
touchDriveCluster.Active = false
touchDriveCluster.Visible = false
touchDriveCluster.Parent = createdTouchGui

local touchShootCluster = Instance.new("Frame")
touchShootCluster.Name = "TouchShootCluster"
touchShootCluster.Size = UDim2.fromScale(1, 1)
touchShootCluster.Position = UDim2.fromOffset(0, 0)
touchShootCluster.BackgroundTransparency = 1
touchShootCluster.Active = false
touchShootCluster.Visible = false
touchShootCluster.Parent = createdTouchGui

-- Legacy custom left thumbstick kept permanently hidden & inactive so Roblox's native TouchGui
-- left movement thumbstick remains 100% active and unobstructed for walking-identical driving!
local thumbstickBase = Instance.new("Frame")
thumbstickBase.Name = "VirtualSteeringThumbstick"
thumbstickBase.Size = UDim2.fromOffset(128, 128)
thumbstickBase.Position = UDim2.new(0, 20, 1, -220)
thumbstickBase.AnchorPoint = Vector2.new(0, 1)
thumbstickBase.BackgroundColor3 = TOUCH_OBSIDIAN_FILL
thumbstickBase.BackgroundTransparency = 0.18
thumbstickBase.BorderSizePixel = 0
thumbstickBase.Active = false
thumbstickBase.Visible = false
thumbstickBase.Parent = touchDriveCluster
addCircleCorner(thumbstickBase)
local thumbstickStroke = addStroke(thumbstickBase, TOUCH_COOL_SILVER, 1.8, 0.08)

local axisBar = Instance.new("Frame")
axisBar.Name = "SteerAxisGuide"
axisBar.Size = UDim2.new(1, -28, 0, 3)
axisBar.Position = UDim2.fromScale(0.5, 0.5)
axisBar.AnchorPoint = Vector2.new(0.5, 0.5)
axisBar.BackgroundColor3 = Color3.fromRGB(70, 140, 210)
axisBar.BackgroundTransparency = 0.55
axisBar.BorderSizePixel = 0
axisBar.Parent = thumbstickBase
addCorner(axisBar, 2)

local leftHint = Instance.new("TextLabel")
leftHint.Size = UDim2.fromOffset(24, 24)
leftHint.Position = UDim2.new(0, 8, 0.5, 0)
leftHint.AnchorPoint = Vector2.new(0, 0.5)
leftHint.BackgroundTransparency = 1
leftHint.Font = Enum.Font.GothamBlack
leftHint.Text = "<"
leftHint.TextColor3 = Color3.fromRGB(130, 205, 255)
leftHint.TextSize = 14
leftHint.Parent = thumbstickBase

local rightHint = Instance.new("TextLabel")
rightHint.Size = UDim2.fromOffset(24, 24)
rightHint.Position = UDim2.new(1, -8, 0.5, 0)
rightHint.AnchorPoint = Vector2.new(1, 0.5)
rightHint.BackgroundTransparency = 1
rightHint.Font = Enum.Font.GothamBlack
rightHint.Text = ">"
rightHint.TextColor3 = Color3.fromRGB(130, 205, 255)
rightHint.TextSize = 14
rightHint.Parent = thumbstickBase

local thumbstickKnob = Instance.new("Frame")
thumbstickKnob.Name = "ThumbstickKnob"
thumbstickKnob.Size = UDim2.fromOffset(52, 52)
thumbstickKnob.Position = UDim2.fromScale(0.5, 0.5)
thumbstickKnob.AnchorPoint = Vector2.new(0.5, 0.5)
thumbstickKnob.BackgroundColor3 = Color3.fromRGB(55, 175, 255)
thumbstickKnob.BackgroundTransparency = 0.08
thumbstickKnob.BorderSizePixel = 0
thumbstickKnob.Parent = thumbstickBase
addCorner(thumbstickKnob, 26)
addStroke(thumbstickKnob, Color3.fromRGB(220, 245, 255), 2, 0.15)

local activeSteerInput: InputObject? = nil
local MAX_STICK_RADIUS = 42

local function applyThumbstickScreenPosition(screenPos: Vector2)
	local absPos = thumbstickBase.AbsolutePosition
	local absSize = thumbstickBase.AbsoluteSize
	local center = absPos + absSize * 0.5
	local scale = math.max(0.5, touchScale.Scale)
	local delta = (screenPos - center) / scale

	local clampedX = math.clamp(delta.X, -MAX_STICK_RADIUS, MAX_STICK_RADIUS)
	local clampedY = math.clamp(delta.Y * 0.35, -14, 14)
	thumbstickKnob.Position = UDim2.new(0.5, clampedX, 0.5, clampedY)

	local rawNormX = clampedX / MAX_STICK_RADIUS
	local rawNormY = (clampedY / 14.0) * 0.35
	local curvedSteer = applyDrivingRadialCubicSteer(rawNormX, rawNormY)
	local steerVal = math.floor(curvedSteer * 1000 + 0.5) * 0.001
	localPlayer:SetAttribute("TouchSteer", steerVal)
	localPlayer:SetAttribute("TouchSteerLeft", steerVal < -0.18)
	localPlayer:SetAttribute("TouchSteerRight", steerVal > 0.18)
	thumbstickStroke.Color = if math.abs(steerVal) > 0.05
		then Color3.fromRGB(110, 235, 255)
		else Color3.fromRGB(70, 185, 255)
end

local function resetThumbstick()
	activeSteerInput = nil
	localPlayer:SetAttribute("TouchSteer", 0)
	localPlayer:SetAttribute("TouchSteerLeft", false)
	localPlayer:SetAttribute("TouchSteerRight", false)
	thumbstickStroke.Color = Color3.fromRGB(70, 185, 255)
	TweenService:Create(thumbstickKnob, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = UDim2.fromScale(0.5, 0.5),
	}):Play()
end

thumbstickBase.InputBegan:Connect(function(input: InputObject)
	if not thumbstickBase.Visible then
		return
	end
	if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
		activeSteerInput = input
		applyThumbstickScreenPosition(Vector2.new(input.Position.X, input.Position.Y))
	end
end)

UserInputService.InputChanged:Connect(function(input: InputObject)
	if string.find(input.UserInputType.Name, "Gamepad") ~= nil then
		local pos = input.Position
		local kc = input.KeyCode
		if kc == Enum.KeyCode.Thumbstick1 or kc == Enum.KeyCode.Thumbstick2 then
			if (pos.X * pos.X + pos.Y * pos.Y) > (0.11 * 0.11) then
				lastGamepadHardwareInputAt = os.clock()
			end
		elseif pos.Z > 0.11 or math.abs(pos.X) > 0.11 or math.abs(pos.Y) > 0.11 then
			lastGamepadHardwareInputAt = os.clock()
		end
	end
	if activeSteerInput ~= nil then
		if
			input == activeSteerInput
			or (
				activeSteerInput.UserInputType == Enum.UserInputType.MouseButton1
				and input.UserInputType == Enum.UserInputType.MouseMovement
			)
		then
			applyThumbstickScreenPosition(Vector2.new(input.Position.X, input.Position.Y))
		end
	end
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	if activeSteerInput ~= nil and input == activeSteerInput then
		resetThumbstick()
	end
end)

local function createTouchClusterButton(params: {
	parent: Instance,
	name: string,
	title: string,
	size: UDim2,
	position: UDim2,
	baseColor: Color3,
	strokeColor: Color3,
	pressedColor: Color3?,
	cornerRadius: UDim?,
	textSize: number?,
	onHoldChanged: ((boolean) -> ())?,
	onPressed: (() -> ())?,
}): (TextButton, TextLabel, UIStroke)
	local btn = Instance.new("TextButton")
	btn.Name = params.name
	btn.Size = params.size
	btn.Position = params.position
	btn.AnchorPoint = Vector2.new(1, 1)
	btn.BackgroundColor3 = params.baseColor
	btn.BackgroundTransparency = 0.18
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.Text = ""
	btn.Parent = params.parent
	if params.cornerRadius then
		local c = Instance.new("UICorner")
		c.CornerRadius = params.cornerRadius
		c.Parent = btn
	else
		addCircleCorner(btn)
	end
	local stroke = addStroke(btn, params.strokeColor, 1.8, 0.08)

	local mainLbl = Instance.new("TextLabel")
	mainLbl.Name = "TitleLabel"
	mainLbl.Size = UDim2.new(1, -14, 1, -14)
	mainLbl.Position = UDim2.fromOffset(7, 7)
	mainLbl.BackgroundTransparency = 1
	mainLbl.Font = Enum.Font.GothamBlack
	mainLbl.Text = params.title
	mainLbl.TextColor3 = TOUCH_LABEL_WHITE
	mainLbl.TextStrokeColor3 = TOUCH_OBSIDIAN_FILL
	mainLbl.TextStrokeTransparency = 0.45
	mainLbl.TextSize = params.textSize or 15
	mainLbl.TextScaled = true
	mainLbl.Parent = btn

	local tc = Instance.new("UITextSizeConstraint")
	tc.MinTextSize = 10
	tc.MaxTextSize = params.textSize or 16
	tc.Parent = mainLbl

	local isDown = false
	local heldInputObj: InputObject? = nil
	local isFireLookDragBtn = (params.name == "FireWeaponButton")

	local function setPressed(down: boolean)
		if isDown == down then
			return
		end
		isDown = down
		if not down then
			heldInputObj = nil
		end
		btn.BackgroundColor3 = if down and params.pressedColor then params.pressedColor else params.baseColor
		btn.BackgroundTransparency = if down then 0.05 else 0.18
		stroke.Thickness = if down then 2.8 else 1.8
		if params.onHoldChanged then
			params.onHoldChanged(down)
		end
		if down and params.onPressed then
			params.onPressed()
		end
	end

	btn.InputBegan:Connect(function(inp: InputObject)
		if not btn.Visible then
			return
		end
		if inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType == Enum.UserInputType.MouseButton1 then
			heldInputObj = inp
			setPressed(true)
		end
	end)
	btn.InputEnded:Connect(function(inp: InputObject)
		if inp.UserInputType == Enum.UserInputType.MouseButton1 and inp == heldInputObj then
			setPressed(false)
		end
	end)
	UserInputService.InputChanged:Connect(function(inp: InputObject)
		if isFireLookDragBtn and isDown and inp == heldInputObj and inp.UserInputType == Enum.UserInputType.Touch then
			local lookFn = (shared :: any).WODApplyTouchFireLookDelta
			if type(lookFn) == "function" then
				lookFn(inp.Delta.X, inp.Delta.Y)
			end
		end
	end)
	UserInputService.InputEnded:Connect(function(inp: InputObject)
		if isDown and inp == heldInputObj then
			setPressed(false)
		end
	end)
	btn:GetPropertyChangedSignal("Visible"):Connect(function()
		if not btn.Visible and isDown then
			setPressed(false)
		end
	end)
	btn.MouseLeave:Connect(function()
		if isDown and not UserInputService.TouchEnabled then
			setPressed(false)
		end
	end)

	return btn, mainLbl, stroke
end

-- 3B. Vehicle Driving Touch Cluster (active ONLY while seated in a vehicle and InCommandLobby ~= true):
--     Dedicated tactile right-hand GAS & REV pedals + circular BOOST & EXIT above them, while Roblox's
--     bottom-left thumbstick handles smooth left/right steering ONLY!
local TOUCH_PEDAL_EMERALD = Color3.fromRGB(52, 211, 153)
local TOUCH_PEDAL_EMERALD_ACTIVE = Color3.fromRGB(16, 88, 62)
local TOUCH_PEDAL_REV_ACTIVE = Color3.fromRGB(36, 48, 66)

local gasBtn, gasTitleLbl = createTouchClusterButton({
	parent = touchDriveCluster,
	name = "GasPedal",
	title = "GAS",
	size = UDim2.fromOffset(78, 116),
	position = UDim2.new(1, -18, 1, -18),
	baseColor = TOUCH_OBSIDIAN_FILL,
	pressedColor = TOUCH_PEDAL_EMERALD_ACTIVE,
	strokeColor = TOUCH_PEDAL_EMERALD,
	cornerRadius = UDim.new(0, 18),
	textSize = 18,
	onHoldChanged = function(down: boolean)
		localPlayer:SetAttribute("TouchThrottle", down)
	end,
})
gasTitleLbl.Size = UDim2.new(1, -12, 0, 32)
gasTitleLbl.Position = UDim2.fromOffset(6, 14)
for treadIdx = 1, 3 do
	local tread = Instance.new("Frame")
	tread.Name = "PedalTread_" .. tostring(treadIdx)
	tread.Size = UDim2.new(1, -24, 0, 5)
	tread.Position = UDim2.new(0.5, 0, 1, -(16 + (treadIdx - 1) * 14))
	tread.AnchorPoint = Vector2.new(0.5, 1)
	tread.BackgroundColor3 = TOUCH_PEDAL_EMERALD
	tread.BackgroundTransparency = 0.42
	tread.BorderSizePixel = 0
	tread.Active = false
	tread.Parent = gasBtn
	addCorner(tread, 3)
end

local brakeBtn, brakeTitleLbl = createTouchClusterButton({
	parent = touchDriveCluster,
	name = "BrakePedal",
	title = "REV",
	size = UDim2.fromOffset(68, 86),
	position = UDim2.new(1, -108, 1, -18),
	baseColor = TOUCH_OBSIDIAN_FILL,
	pressedColor = TOUCH_PEDAL_REV_ACTIVE,
	strokeColor = TOUCH_COOL_SILVER,
	cornerRadius = UDim.new(0, 16),
	textSize = 15,
	onHoldChanged = function(down: boolean)
		localPlayer:SetAttribute("TouchBrake", down)
	end,
})
brakeTitleLbl.Size = UDim2.new(1, -10, 0, 26)
brakeTitleLbl.Position = UDim2.fromOffset(5, 11)
for treadIdx = 1, 2 do
	local tread = Instance.new("Frame")
	tread.Name = "BrakeTread_" .. tostring(treadIdx)
	tread.Size = UDim2.new(1, -22, 0, 4)
	tread.Position = UDim2.new(0.5, 0, 1, -(14 + (treadIdx - 1) * 12))
	tread.AnchorPoint = Vector2.new(0.5, 1)
	tread.BackgroundColor3 = TOUCH_COOL_SILVER
	tread.BackgroundTransparency = 0.48
	tread.BorderSizePixel = 0
	tread.Active = false
	tread.Parent = brakeBtn
	addCorner(tread, 2)
end

local boostBtn = createTouchClusterButton({
	parent = touchDriveCluster,
	name = "NitroBoostButton",
	title = "BOOST",
	size = UDim2.fromOffset(68, 68),
	position = UDim2.new(1, -23, 1, -146),
	baseColor = TOUCH_OBSIDIAN_FILL,
	strokeColor = TOUCH_AMBER_GOLD,
	textSize = 14,
	onHoldChanged = function(down: boolean)
		localPlayer:SetAttribute("TouchNitro", down)
		localPlayer:SetAttribute("TouchBoost", down)
	end,
})

local exitDriveBtn = createTouchClusterButton({
	parent = touchDriveCluster,
	name = "ExitCarTouchButton",
	title = "EXIT",
	size = UDim2.fromOffset(62, 62),
	position = UDim2.new(1, -111, 1, -116),
	baseColor = TOUCH_OBSIDIAN_FILL,
	strokeColor = TOUCH_CORAL_RED,
	textSize = 14,
	onPressed = function()
		if isPlayerSeated() then
			enterOrExitVehicleAction()
		end
	end,
})
local _ = { gasBtn, brakeBtn, boostBtn, exitDriveBtn }

-- 3C. On-Foot Combat Touch Cluster (active ONLY when on foot and InCommandLobby ~= true):
--     Cohesive circular glass-obsidian tactical controls framed cleanly around Roblox's native JumpButton!
local fireTouchBtn = createTouchClusterButton({
	parent = touchShootCluster,
	name = "FireWeaponButton",
	title = "FIRE",
	size = UDim2.fromOffset(86, 86),
	position = UDim2.new(1, -18, 1, -132),
	baseColor = TOUCH_OBSIDIAN_FILL,
	strokeColor = TOUCH_AMBER_GOLD,
	textSize = 17,
	onHoldChanged = function(down: boolean)
		touchFireBtnHeld = down
		localPlayer:SetAttribute("TouchFireWeapon", down or gamepadR1FireHeld)
		localPlayer:SetAttribute("TouchFire", down or gamepadR1FireHeld)
	end,
})
fireTouchBtn:SetAttribute("IsTouchFireButton", true)

local aimTouchBtn, _, aimTouchStroke = createTouchClusterButton({
	parent = touchShootCluster,
	name = "AimTouchButton",
	title = "AIM",
	size = UDim2.fromOffset(68, 68),
	position = UDim2.new(1, -116, 1, -136),
	baseColor = TOUCH_OBSIDIAN_FILL,
	strokeColor = TOUCH_COOL_SILVER,
	textSize = 15,
	onPressed = function()
		local curAds = (localPlayer:GetAttribute("TouchADS") == true) or (localPlayer:GetAttribute("IsAimingDownSights") == true)
		local nextAds = not curAds
		localPlayer:SetAttribute("TouchADS", nextAds)
		localPlayer:SetAttribute("IsAimingDownSights", nextAds)
	end,
})

local reloadTouchBtn = createTouchClusterButton({
	parent = touchShootCluster,
	name = "ReloadTouchButton",
	title = "RELOAD",
	size = UDim2.fromOffset(60, 60),
	position = UDim2.new(1, -124, 1, -64),
	baseColor = TOUCH_OBSIDIAN_FILL,
	strokeColor = TOUCH_COOL_SILVER,
	textSize = 12,
	onPressed = function()
		local now = os.clock()
		localPlayer:SetAttribute("TouchReload", now)
		localPlayer:SetAttribute("TriggerReloadWeapon", now)
		local sfxScale = tonumber(localPlayer:GetAttribute("SFXVolume")) or 1.0
		if sfxScale > 0.001 then
			local clickSnd = Instance.new("Sound")
			clickSnd.SoundId = "rbxasset://sounds/electronicpingshort.wav"
			clickSnd.Volume = 0.20 * sfxScale
			clickSnd.PlaybackSpeed = 1.18
			local grp = SoundService:FindFirstChild("WODClientSFXGroup")
			if grp and grp:IsA("SoundGroup") then
				clickSnd.SoundGroup = grp
			end
			clickSnd.Parent = SoundService
			clickSnd:Play()
			task.delay(0.4, function()
				if clickSnd.Parent then
					clickSnd:Destroy()
				end
			end)
		end
	end,
})

local carShootBtn = createTouchClusterButton({
	parent = touchShootCluster,
	name = "EnterCarTouchButton",
	title = "CAR",
	size = UDim2.fromOffset(68, 68),
	position = UDim2.new(1, -198, 1, -64),
	baseColor = TOUCH_OBSIDIAN_FILL,
	strokeColor = TOUCH_COOL_SILVER,
	textSize = 15,
	onPressed = function()
		enterOrExitVehicleAction()
	end,
})

local lastSeatedMode: boolean? = nil
local lastLobbyMode: boolean? = nil
local cachedNativeJumpButton: GuiObject? = nil

local function findNativeRobloxJumpButton(): GuiObject?
	if cachedNativeJumpButton and cachedNativeJumpButton.Parent ~= nil then
		return cachedNativeJumpButton
	end
	local rbxTouchGui = playerGui:FindFirstChild("TouchGui")
	if rbxTouchGui then
		local jb = rbxTouchGui:FindFirstChild("JumpButton", true)
		if jb and jb:IsA("GuiObject") then
			cachedNativeJumpButton = jb
			return jb
		end
	end
	return nil
end

local function clearHeldTouchInputs()
	resetThumbstick()
	if touchFireBtnHeld then
		touchFireBtnHeld = false
		localPlayer:SetAttribute("TouchFireWeapon", gamepadR1FireHeld)
		localPlayer:SetAttribute("TouchFire", gamepadR1FireHeld)
	end
	localPlayer:SetAttribute("TouchThrottle", false)
	localPlayer:SetAttribute("TouchBrake", false)
	localPlayer:SetAttribute("TouchNitro", false)
	localPlayer:SetAttribute("TouchBoost", false)
	localPlayer:SetAttribute("TouchADS", false)
end

local jumpBtnLayoutBound = false
local function layoutTouchZones()
	local jumpBtn = findNativeRobloxJumpButton()
	if jumpBtn and not jumpBtnLayoutBound then
		jumpBtnLayoutBound = true
		jumpBtn:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
			if layoutTouchZonesRef then
				layoutTouchZonesRef()
			end
		end)
		jumpBtn:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			if layoutTouchZonesRef then
				layoutTouchZonesRef()
			end
		end)
	end

	local inLobby = (localPlayer:GetAttribute("InCommandLobby") == true)
	if inLobby then
		if jumpBtn then
			jumpBtn.Visible = true
		end
		touchShootCluster.Visible = false
		touchDriveCluster.Visible = false
		clearHeldTouchInputs()
		return
	end

	local seated = isPlayerSeated()
	touchDriveCluster.Visible = seated
	touchShootCluster.Visible = not seated

	local scale = math.max(0.5, touchScale.Scale)
	local cam = Workspace.CurrentCamera
	local vp = if cam and cam.ViewportSize.X > 0 then cam.ViewportSize else Vector2.new(1024, 768)

	-- Keep custom left thumbstick hidden so Roblox's native TouchGui left thumbstick handles clean left/right steering!
	thumbstickBase.Visible = false
	thumbstickBase.Active = false

	if seated then
		-- Hide Roblox's redundant JumpButton while driving (we provide a dedicated crisp EXIT button!)
		if jumpBtn then
			jumpBtn.Visible = false
		end

		-- Tactile right-hand driving pedal cluster (zero overlap):
		--   GAS (78x116) at (1, -18, 1, -18), REV (68x86) at (1, -108, 1, -18),
		--   BOOST (68x68) above GAS at (1, -23, 1, -146), EXIT (62x62) above REV at (1, -111, 1, -116)
		gasBtn.Visible = true
		gasBtn.Active = true
		gasBtn.AnchorPoint = Vector2.new(1, 1)
		gasBtn.Size = UDim2.fromOffset(78, 116)
		gasBtn.Position = UDim2.new(1, -18, 1, -18)

		brakeBtn.Visible = true
		brakeBtn.Active = true
		brakeBtn.AnchorPoint = Vector2.new(1, 1)
		brakeBtn.Size = UDim2.fromOffset(68, 86)
		brakeBtn.Position = UDim2.new(1, -108, 1, -18)

		boostBtn.Visible = true
		boostBtn.AnchorPoint = Vector2.new(1, 1)
		boostBtn.Size = UDim2.fromOffset(68, 68)
		boostBtn.Position = UDim2.new(1, -23, 1, -146)

		exitDriveBtn.Visible = true
		exitDriveBtn.AnchorPoint = Vector2.new(1, 1)
		exitDriveBtn.Size = UDim2.fromOffset(62, 62)
		exitDriveBtn.Position = UDim2.new(1, -111, 1, -116)
	else
		gasBtn.Visible = false
		gasBtn.Active = false
		brakeBtn.Visible = false
		brakeBtn.Active = false
		if jumpBtn then
			jumpBtn.Visible = true
		end

		reloadTouchBtn.Visible = false

		-- Dynamically frame circular FIRE, AIM & CAR around Roblox's native TouchGui.JumpButton on both Tablet and Phone
		if jumpBtn and jumpBtn.AbsoluteSize.X > 10 and jumpBtn.AbsoluteSize.Y > 10 then
			local jbTopFromBottom = math.ceil((vp.Y - jumpBtn.AbsolutePosition.Y) / scale)
			local jbBottomFromBottom = math.floor((vp.Y - (jumpBtn.AbsolutePosition.Y + jumpBtn.AbsoluteSize.Y)) / scale)
			local jbLeftFromRight = math.ceil((vp.X - jumpBtn.AbsolutePosition.X) / scale)
			local jbRightFromRight = math.max(16, math.floor((vp.X - (jumpBtn.AbsolutePosition.X + jumpBtn.AbsoluteSize.X)) / scale))

			if jbBottomFromBottom >= 92 then
				-- Tablet layout (e.g. iPad 1375x1032 where JumpButton sits mid-lower right with >=130px space below it):
				-- FIRE cleanly ABOVE JumpButton, AIM cleanly LEFT of JumpButton, CAR cleanly BELOW JumpButton!
				fireTouchBtn.Size = UDim2.fromOffset(86, 86)
				fireTouchBtn.Position = UDim2.new(1, -math.max(22, jbRightFromRight - 4), 1, -(jbTopFromBottom + 14))

				local midBottom = math.floor((jbTopFromBottom + jbBottomFromBottom) * 0.5 - 34)
				aimTouchBtn.Size = UDim2.fromOffset(68, 68)
				aimTouchBtn.Position = UDim2.new(1, -(jbLeftFromRight + 14), 1, -math.max(24, midBottom))

				carShootBtn.Size = UDim2.fromOffset(68, 68)
				carShootBtn.Position = UDim2.new(1, -math.max(22, jbRightFromRight + 5), 1, -16)
			else
				-- Compact Phone layout (where JumpButton sits near bottom-right corner):
				-- FIRE above JumpButton, AIM left of FIRE, CAR left of JumpButton!
				local fireBot = math.max(118, jbTopFromBottom + 12)
				fireTouchBtn.Size = UDim2.fromOffset(82, 82)
				fireTouchBtn.Position = UDim2.new(1, -18, 1, -fireBot)

				aimTouchBtn.Size = UDim2.fromOffset(66, 66)
				aimTouchBtn.Position = UDim2.new(1, -110, 1, -(fireBot + 8))

				carShootBtn.Size = UDim2.fromOffset(64, 64)
				carShootBtn.Position = UDim2.new(1, -(jbLeftFromRight + 14), 1, -18)
			end
		else
			fireTouchBtn.Size = UDim2.fromOffset(86, 86)
			fireTouchBtn.Position = UDim2.new(1, -22, 1, -264)

			aimTouchBtn.Size = UDim2.fromOffset(68, 68)
			aimTouchBtn.Position = UDim2.new(1, -182, 1, -168)

			carShootBtn.Size = UDim2.fromOffset(68, 68)
			carShootBtn.Position = UDim2.new(1, -22, 1, -18)
		end
	end
end

local function updateContextCarButtonVisual()
	local inLobby = (localPlayer:GetAttribute("InCommandLobby") == true)
	local seated = isPlayerSeated()
	local adsOn = (localPlayer:GetAttribute("TouchADS") == true) or (localPlayer:GetAttribute("IsAimingDownSights") == true)
	aimTouchBtn.BackgroundColor3 = if adsOn then TOUCH_AMBER_GOLD else TOUCH_OBSIDIAN_FILL
	aimTouchBtn.BackgroundTransparency = if adsOn then 0.08 else 0.18
	aimTouchStroke.Color = if adsOn then TOUCH_AMBER_GOLD else TOUCH_COOL_SILVER

	if seated ~= lastSeatedMode or inLobby ~= lastLobbyMode then
		lastSeatedMode = seated
		lastLobbyMode = inLobby
		if inLobby then
			clearHeldTouchInputs()
		elseif not seated then
			resetThumbstick()
			localPlayer:SetAttribute("TouchThrottle", false)
			localPlayer:SetAttribute("TouchBrake", false)
			localPlayer:SetAttribute("TouchNitro", false)
			localPlayer:SetAttribute("TouchBoost", false)
		else
			localPlayer:SetAttribute("TouchADS", false)
			localPlayer:SetAttribute("IsAimingDownSights", false)
		end
		if layoutTouchZonesRef then
			layoutTouchZonesRef()
		end
	end
end

layoutTouchZonesRef = layoutTouchZones
layoutTouchZones()
touchScale:GetPropertyChangedSignal("Scale"):Connect(layoutTouchZones)
if Workspace.CurrentCamera then
	Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(layoutTouchZones)
end
playerGui.ChildAdded:Connect(function(ch: Instance)
	if ch.Name == "TouchGui" then
		cachedNativeJumpButton = nil
		task.delay(0.15, layoutTouchZones)
	end
end)

--------------------------------------------------------------------------------
-- Console Gamepad Global Navigation & Shortcuts (Xbox / PlayStation DualSense)
--------------------------------------------------------------------------------
UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if string.find(input.UserInputType.Name, "Gamepad") ~= nil then
		lastGamepadHardwareInputAt = os.clock()
	elseif input.UserInputType == Enum.UserInputType.Keyboard and not isTenFootConsole() then
		lastGamepadHardwareInputAt = -100.0
	end
	refreshInputPlatform(input.UserInputType)

	if UserInputService:GetFocusedTextBox() then
		return
	end

	local key = input.KeyCode
	local modalOpen = isAnyModalOpen()
	local tutStage = tonumber(localPlayer:GetAttribute("TutorialHudStage"))
	local tutorialRunning = (localPlayer:GetAttribute("TutorialActive") == true) or (tutStage ~= nil and tutStage < 5)

	-- 0. ButtonSelect (PS5 DualSense Touchpad Click): NEVER sink; guarantee 100% reliable Virtual Mouse Cursor toggle!
	if key == Enum.KeyCode.ButtonSelect then
		lastGamepadHardwareInputAt = os.clock()
		local wasOn = isGamepadVirtualCursorActive()
		task.defer(function()
			local nowOn = isGamepadVirtualCursorActive()
			if nowOn == wasOn then
				if wasOn then
					userManualVirtualCursor = false
					autoOpenedModalCursor = false
					pcall(function()
						GamepadService:DisableGamepadCursor()
					end)
				else
					userManualVirtualCursor = true
					local target = (function()
						local mr = getActiveModalRoot()
						return if mr then (findPrimaryButtonInModal(mr) or mr) else nil
					end)()
					pcall(function()
						GamepadService:EnableGamepadCursor(target)
					end)
				end
			else
				userManualVirtualCursor = nowOn
				if not nowOn then
					autoOpenedModalCursor = false
				end
			end
		end)
		return
	end

	-- 1. ButtonStart ONLY (PS5 Options / Xbox Menu): Toggle Settings modal cleanly without resetting gameplay!
	if key == Enum.KeyCode.ButtonStart then
		if not tutorialRunning then
			toggleSettingsOrMenuModal()
		end
		return
	end

	-- 1B. 4-Player Squad Booth Instant-Start Shortcut (ButtonX / Square on PS5, X on Xbox, or keyboard [E])
	if
		(tonumber(localPlayer:GetAttribute("InSquadBoothId")) or 0) >= 1
		and localPlayer:GetAttribute("InCommandLobby") == true
		and not isNonSquadModalOpen()
	then
		if key == Enum.KeyCode.ButtonX or (key == Enum.KeyCode.E and not gameProcessed) then
			local now = os.clock()
			if (now - lastSquadDeployAt) >= 0.35 then
				lastSquadDeployAt = now
				local bId = tonumber(localPlayer:GetAttribute("InSquadBoothId")) or 1
				local st = tostring(localPlayer:GetAttribute("SquadBoothState") or "")
				local deployRemote = getRemoteEvent("SquadDeployNow")
				if deployRemote then
					if st == "Configuring" or st == "" then
						deployRemote:FireServer("ConfigureBooth", bId, 1)
						task.delay(0.05, function()
							deployRemote:FireServer("StartNow", bId)
						end)
					elseif st == "Countdown" then
						deployRemote:FireServer("StartNow", bId)
					end
				end
			end
			return
		end
	end

	-- 1C. Zero-Swallow Console ProximityPrompt Fallback: if a modal just closed and Roblox didn't mark ButtonX gameProcessed,
	--     directly begin hold on the active visible ProximityPrompt so PS5 Square / Xbox X activates booths on press 1!
	if key == Enum.KeyCode.ButtonX and not modalOpen and not gameProcessed then
		local promptNow = activeShownPrompt
		if promptNow and promptNow.Parent and promptNow.Enabled and promptNow.GamepadKeyCode == Enum.KeyCode.ButtonX then
			fallbackPromptHoldPrompt = promptNow
			pcall(function()
				promptNow:InputHoldBegin()
			end)
			return
		end
	end

	-- 2. ButtonB (B / Circle): Close any open UI modal first, or Tactical Dodge (with 120ms buffer) when on foot!
	if key == Enum.KeyCode.ButtonB then
		if closeAnyOpenModal() then
			return
		end
		if not isPlayerSeated() then
			local now = os.clock()
			bufferedEvadeDashUntil = now + INPUT_BUFFER_WINDOW
			localPlayer:SetAttribute("TriggerTacticalDodge", now)
		end
		return
	end

	-- 3. ButtonY (Y / Triangle): Sole gamepad handler for Enter/Hijack or Exit vehicle (with 120ms buffer)!
	if key == Enum.KeyCode.ButtonY then
		if not modalOpen then
			enterOrExitVehicleAction()
		else
			-- If pressed within 120ms right as a modal is closing, buffer the vehicle interaction cleanly
			bufferedVehicleAllowSummon = true
			bufferedVehicleInteractUntil = os.clock() + INPUT_BUFFER_WINDOW
		end
		return
	end

	-- 3B. Gamepad ButtonR2 (Right Trigger on foot) & ButtonR1 Hold-to-Fire Weapon!
	if key == Enum.KeyCode.ButtonR1 or (key == Enum.KeyCode.ButtonR2 and not isPlayerSeated()) then
		if not modalOpen and localPlayer:GetAttribute("HomeMenuActive") ~= true then
			gamepadR1FireHeld = true
			localPlayer:SetAttribute("TouchFireWeapon", true)
		end
		return
	end

	-- 3B2. Gamepad ButtonR3 (Right Stick Click): Toggle 1st / 3rd Person Camera when on foot!
	if key == Enum.KeyCode.ButtonR3 and not isPlayerSeated() then
		if not modalOpen and localPlayer:GetAttribute("HomeMenuActive") ~= true then
			local curCam = tostring(localPlayer:GetAttribute("OnFootCameraMode") or "FirstPerson")
			localPlayer:SetAttribute("OnFootCameraMode", if curCam == "FirstPerson" then "ThirdPerson" else "FirstPerson")
		end
		return
	end

	-- 3C. Active Vehicle Gadget Trigger (Seated `Q` or Gamepad `ButtonL1`; on-foot `Q` is reserved for Tactical Dodge!)
	if key == Enum.KeyCode.ButtonL1 or (key == Enum.KeyCode.Q and isPlayerSeated()) then
		if not modalOpen and not gameProcessed then
			localPlayer:SetAttribute("WODTriggerGadgetRequest", os.clock())
		end
		return
	end

	-- 4. D-Pad Global Console Shortcuts (Armory, Awards/Milestones Hub, Summon Car, Map / Repair)
	if key == Enum.KeyCode.DPadLeft then
		if not modalOpen or tostring(localPlayer:GetAttribute("ActiveModal") or "") == "Garage" or tostring(localPlayer:GetAttribute("ActiveModal") or "") == "SpeedShop" then
			local curM = tostring(localPlayer:GetAttribute("ActiveModal") or "")
			local wantOpen = (curM ~= "Garage" and curM ~= "SpeedShop")
			localPlayer:SetAttribute("ActiveModal", if wantOpen then "Garage" else "")
			task.defer(function()
				if (localPlayer:GetAttribute("WODModalOpen_Garage") == true) ~= wantOpen then
					localPlayer:SetAttribute("ToggleShopUI", not (localPlayer:GetAttribute("ToggleShopUI") == true))
				end
				updateGamepadModalFocus()
			end)
		end
		return
	elseif key == Enum.KeyCode.DPadRight then
		local curM = tostring(localPlayer:GetAttribute("ActiveModal") or "")
		if not modalOpen or curM == "Awards" or curM == "Guide" then
			if curM == "Awards" or curM == "Guide" then
				localPlayer:SetAttribute("ActiveModal", "")
			else
				localPlayer:SetAttribute("OpenAwardsHubRequested", os.clock())
			end
			task.defer(updateGamepadModalFocus)
		end
		return
	elseif key == Enum.KeyCode.DPadUp then
		if not modalOpen and not gameProcessed then
			summonPersonalVehicle()
		end
		return
	elseif key == Enum.KeyCode.DPadDown then
		if isPlayerSeated() then
			if not modalOpen and not gameProcessed then
				repairCurrentVehicle()
			end
		else
			local curM = tostring(localPlayer:GetAttribute("ActiveModal") or "")
			if not modalOpen or curM == "Map" then
				localPlayer:SetAttribute("ActiveModal", if curM == "Map" then "" else "Map")
				task.defer(updateGamepadModalFocus)
			end
		end
		return
	end
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	if input.KeyCode == Enum.KeyCode.ButtonX and fallbackPromptHoldPrompt ~= nil then
		local heldPrompt = fallbackPromptHoldPrompt
		fallbackPromptHoldPrompt = nil
		if heldPrompt.Parent then
			pcall(function()
				heldPrompt:InputHoldEnd()
			end)
		end
	elseif input.KeyCode == Enum.KeyCode.ButtonR1 or input.KeyCode == Enum.KeyCode.ButtonR2 then
		if gamepadR1FireHeld or localPlayer:GetAttribute("TouchFireWeapon") == true then
			gamepadR1FireHeld = false
			localPlayer:SetAttribute("TouchFireWeapon", touchFireBtnHeld)
		end
	end
end)

UserInputService.LastInputTypeChanged:Connect(function(lastInputType: Enum.UserInputType)
	if string.find(lastInputType.Name, "Gamepad") ~= nil then
		lastGamepadHardwareInputAt = os.clock()
	end
	refreshInputPlatform(lastInputType)
end)

pcall(function()
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		refreshInputPlatform(nil)
	end)
end)
if Workspace.CurrentCamera then
	Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
		refreshInputPlatform(nil)
	end)
end

localPlayer:GetAttributeChangedSignal("ControlSchemeOverride"):Connect(function()
	refreshInputPlatform(nil)
end)

localPlayer:GetAttributeChangedSignal("HomeMenuActive"):Connect(function()
	refreshInputPlatform(nil)
end)

localPlayer:GetAttributeChangedSignal("ActiveModal"):Connect(function()
	refreshInputPlatform(nil)
	task.delay(0.08, updateGamepadModalFocus)
end)

localPlayer:GetAttributeChangedSignal("TutorialHudStage"):Connect(function()
	refreshInputPlatform(nil)
end)

localPlayer:GetAttributeChangedSignal("InCommandLobby"):Connect(function()
	local inLobbyNow = (localPlayer:GetAttribute("InCommandLobby") == true)
	if wasInCommandLobby and not inLobbyNow then
		userManualVirtualCursor = false
		autoOpenedModalCursor = false
		lastCursorEnabledModal = nil
		lastFocusedModal = nil
		if localPlayer:GetAttribute("CoachGamepadFocusActive") ~= true then
			pcall(function()
				GamepadService:DisableGamepadCursor()
			end)
			if GuiService.SelectedObject ~= nil then
				GuiService.SelectedObject = nil
			end
		end
	elseif inLobbyNow then
		wasBoosting = false
		setMotorStrength(Enum.VibrationMotor.Large, 0)
		setMotorStrength(Enum.VibrationMotor.Small, 0)
	end
	wasInCommandLobby = inLobbyNow
	updateContextCarButtonVisual()
	layoutTouchZones()
	refreshInputPlatform(nil)
end)

localPlayer:GetAttributeChangedSignal("InSquadBoothId"):Connect(function()
	task.defer(updateGamepadModalFocus)
end)

localPlayer:GetAttributeChangedSignal("SquadBoothState"):Connect(function()
	task.defer(updateGamepadModalFocus)
end)

localPlayer:GetAttributeChangedSignal("IsAimingDownSights"):Connect(function()
	updateContextCarButtonVisual()
end)

localPlayer:GetAttributeChangedSignal("TouchADS"):Connect(function()
	updateContextCarButtonVisual()
end)

localPlayer:GetAttributeChangedSignal("InVehicle"):Connect(function()
	updateContextCarButtonVisual()
	layoutTouchZones()
end)
local function hookCharacterSeated(char: Model?)
	if not char then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 5)
	if hum and hum:IsA("Humanoid") then
		hum.Seated:Connect(function()
			updateContextCarButtonVisual()
		end)
	end
end
if localPlayer.Character then
	task.spawn(hookCharacterSeated, localPlayer.Character)
end
localPlayer.CharacterAdded:Connect(function(char: Model)
	task.spawn(hookCharacterSeated, char)
end)

-- Zero-allocation per-frame Gamepad Thumbstick Radial+Cubic Sampler & 120ms Input Buffer Processor
local smoothedGamepadDriveSteer = 0.0
local lastPublishedGamepadSteerAttr = 0.0

RunService:BindToRenderStep("WODCrossPlatformInputProcessor", Enum.RenderPriority.Input.Value + 1, function(rawDt: number)
	local dt = math.clamp(rawDt, 1 / 240, 0.1)
	local now = os.clock()

	-- 1. Sample Gamepad1 Thumbstick1 & Thumbstick2 ONCE per frame with circular radial deadzones + cubic curves
	if UserInputService.GamepadEnabled then
		local rawLStickX = 0.0
		local rawLStickY = 0.0
		local rawRStickX = 0.0
		local rawRStickY = 0.0

		local okPad, padState = pcall(function()
			return UserInputService:GetGamepadState(Enum.UserInputType.Gamepad1)
		end)
		if okPad and padState then
			for _, st in ipairs(padState) do
				if st.KeyCode == Enum.KeyCode.Thumbstick1 then
					rawLStickX = st.Position.X
					rawLStickY = st.Position.Y
				elseif st.KeyCode == Enum.KeyCode.Thumbstick2 then
					rawRStickX = st.Position.X
					rawRStickY = st.Position.Y
				end
			end
		end

		local aimX, aimY, aimNorm = applyRadialCubicStickCurve(
			rawRStickX,
			rawRStickY,
			AIM_STICK_INNER_DEADZONE,
			AIM_STICK_OUTER_DEADZONE,
			AIM_STICK_CUBIC_WEIGHT
		)
		local moveX, moveY, moveNorm = applyRadialCubicStickCurve(
			rawLStickX,
			rawLStickY,
			DRIVE_STICK_INNER_DEADZONE,
			DRIVE_STICK_OUTER_DEADZONE,
			0.35
		)
		if aimNorm > 0.001 or moveNorm > 0.001 then
			lastGamepadHardwareInputAt = now
			if tostring(localPlayer:GetAttribute("ActiveInputPlatform") or "PC") ~= "Console" then
				refreshInputPlatform(Enum.UserInputType.Gamepad1)
			end
		end
		local targetSteer = applyDrivingRadialCubicSteer(rawLStickX, rawLStickY)
		smoothedGamepadDriveSteer += (targetSteer - smoothedGamepadDriveSteer) * (1.0 - math.exp(-26.0 * dt))
		if math.abs(smoothedGamepadDriveSteer) < 0.004 and math.abs(targetSteer) < 0.001 then
			smoothedGamepadDriveSteer = 0.0
		end

		;(shared :: any).WODGamepadAimX = aimX
		;(shared :: any).WODGamepadAimY = aimY
		;(shared :: any).WODGamepadAimRawNorm = aimNorm
		;(shared :: any).WODGamepadMoveX = moveX
		;(shared :: any).WODGamepadMoveY = moveY
		;(shared :: any).WODGamepadSteerX = smoothedGamepadDriveSteer
		;(shared :: any).WODGamepadSampleClock = now

		-- Publish smoothed cubic steering when driving on Console if changed meaningfully (zero per-frame signal spam!)
		if tostring(localPlayer:GetAttribute("ActiveInputPlatform") or "PC") == "Console" and isPlayerSeated() then
			if math.abs(smoothedGamepadDriveSteer - lastPublishedGamepadSteerAttr) >= 0.012 or (smoothedGamepadDriveSteer == 0.0 and lastPublishedGamepadSteerAttr ~= 0.0) then
				lastPublishedGamepadSteerAttr = smoothedGamepadDriveSteer
				localPlayer:SetAttribute("TouchSteer", smoothedGamepadDriveSteer)
			end
		elseif lastPublishedGamepadSteerAttr ~= 0.0 and activeSteerInput == nil then
			lastPublishedGamepadSteerAttr = 0.0
			localPlayer:SetAttribute("TouchSteer", 0)
		end
	end

	-- 2. Service 120ms Buffered Evade-Dash & Vehicle-Interact Inputs (landings, reloads, modal-close frame)
	if bufferedEvadeDashUntil > 0.0 then
		if localPlayer:GetAttribute("IsDodging") == true or isPlayerSeated() or now > bufferedEvadeDashUntil then
			bufferedEvadeDashUntil = 0.0
		elseif not isAnyModalOpen() then
			local hum = getHumanoid()
			local lastEvade = tonumber(localPlayer:GetAttribute("LastEvadeDashAt")) or -10.0
			if hum and hum.Health > 0 and not isTemporarilyLandingOrReloading(hum) and (now - lastEvade) >= 1.35 then
				bufferedEvadeDashUntil = 0.0
				localPlayer:SetAttribute("TriggerTacticalDodge", now)
			end
		end
	end

	if bufferedVehicleInteractUntil > 0.0 then
		if now > bufferedVehicleInteractUntil then
			bufferedVehicleInteractUntil = 0.0
		elseif not isAnyModalOpen() then
			tryExecuteVehicleInteract(now, bufferedVehicleAllowSummon)
		end
	end
end)

-- Periodic lightweight sync for modal focus, touch HUD visibility & context button label
local focusPollAccum = 0
RunService.RenderStepped:Connect(function(dt: number)
	focusPollAccum += dt
	if focusPollAccum < 0.12 then
		return
	end
	focusPollAccum = 0

	if touchGui then
		local platform = tostring(localPlayer:GetAttribute("ActiveInputPlatform") or "PC")
		local homeActive = localPlayer:GetAttribute("HomeMenuActive") == true
		local activeModal = tostring(localPlayer:GetAttribute("ActiveModal") or "")
		local tutStage = tonumber(localPlayer:GetAttribute("TutorialHudStage"))
		local tutHidden = (tutStage ~= nil and tutStage < 1)
		local inLobbyNow = (localPlayer:GetAttribute("InCommandLobby") == true)
		local wantTouch = (platform == "Touch")
			and (not inLobbyNow)
			and (not homeActive)
			and (activeModal == "")
			and (not isAnyModalOpen())
			and (not tutHidden)
		if touchGui.Enabled ~= wantTouch then
			touchGui.Enabled = wantTouch
		end
		if inLobbyNow then
			if touchShootCluster.Visible then
				touchShootCluster.Visible = false
			end
			if touchDriveCluster.Visible then
				touchDriveCluster.Visible = false
			end
		end
	end

	if (localPlayer:GetAttribute("HomeMenuActive") == true or isAnyModalOpen()) and (gamepadR1FireHeld or touchFireBtnHeld) then
		gamepadR1FireHeld = false
		touchFireBtnHeld = false
		localPlayer:SetAttribute("TouchFireWeapon", false)
	end

	updateContextCarButtonVisual()
	updateGamepadModalFocus()
end)

refreshInputPlatform(nil)

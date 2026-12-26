--!strict
--[[
	OnFootController.client.luau
	Enhanced on-foot character movement & seamless vehicle hop-in / hop-out controller
	for World of Destruction (Defend Leo's City - Wave 15).

	Features:
	  - Smooth Sprint (LeftShift / L3 / Touch) with speed ramp + IsOnFootSprinting sync
	  - Fluid Tactical Evade Dash (Q / C / ButtonB / TouchEvadeDash) with 72 -> 24 studs/s
	    burst curve over 0.26s, wall anti-clip raycasts, 0.08s evade grace tail, and
	    1.05s EvadeCooldownAlpha recharge
	  - Super Jump (enhanced jump power + double-jump boost in mid-air)
	  - Quick Enter / Hijack nearby vehicle (E when NOT triggering a 3D Booth ProximityPrompt)
	  - Seamless Car <-> On-Foot Toggle (V / HUD TriggerToggleVehicleFoot):
	      * While seated in a vehicle: cleanly exits DriveSeat (Sit = false, Jump = true)
	        and offsets character slightly beside the door so they never immediately re-sit!
	      * While on foot: enters nearby personal Defender Vehicle or summons & auto-enters it!
]]

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer

if localPlayer:GetAttribute("OnFootCameraMode") == nil then
	localPlayer:SetAttribute("OnFootCameraMode", "FirstPerson")
end
if localPlayer:GetAttribute("IsEvadeDodging") == nil then
	localPlayer:SetAttribute("IsEvadeDodging", false)
end
if localPlayer:GetAttribute("EvadeCooldownAlpha") == nil then
	localPlayer:SetAttribute("EvadeCooldownAlpha", 1.0)
end
if localPlayer:GetAttribute("IsOnFootSprinting") == nil then
	localPlayer:SetAttribute("IsOnFootSprinting", false)
end

--------------------------------------------------------------------------------
-- Tuning Constants
--------------------------------------------------------------------------------
local WALK_SPEED = 18
local SPRINT_SPEED = 30
local SPRINT_ACCEL_RESPONSE = 9.5
local SPRINT_DECEL_RESPONSE = 13.5
local MAX_SLOPE_ANGLE = 55

local BASE_JUMP_POWER = 56
local SUPER_JUMP_BOOST = 42
local SUPER_JUMP_COOLDOWN = 0.85

local DODGE_BASE_PEAK_SPEED = 54
local DODGE_MAX_PEAK_SPEED = 66
local DODGE_END_SPEED = 24
local DODGE_DURATION = 0.22
local DODGE_GRACE_TAIL = 0.20
local DODGE_COOLDOWN = 1.35
local DODGE_WALL_STOP_BUFFER = 2.35
local DOUBLE_TAP_SHIFT_WINDOW = 0.30
local DASH_FOV_PULSE_DEG = 5.0
local CAMERA_CONTROLLER_EVADE_FOV_DEG = 3.5

local SUMMON_COOLDOWN = 1.1
local ENTER_VEHICLE_RANGE = 22

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------
local isSprinting = false
local currentTargetSpeed = WALK_SPEED
local smoothedSpeed = WALK_SPEED

local lastDodgeAt = -10.0
local lastLeftShiftTapAt = -10.0
local lastCurbStepAt = -10.0
local isDodging = false
local dodgeStartTime = 0.0
local dodgeEndTime = 0.0
local dodgeGraceEndTime = 0.0
local dodgeToken = 0
local dodgeDirection = Vector3.zero
local currentDodgePeakSpeed = DODGE_BASE_PEAK_SPEED
local dashFovPulseRemaining = 0.0
local lastPublishedCooldownAlpha = 1.0
local activeDodgeHighlight: Highlight? = nil
local activeDashLinearVel: LinearVelocity? = nil

local predictedImpactBE: BindableEvent = (function()
	local existing = SoundService:FindFirstChild("WODClientPredictedImpact")
	if existing and existing:IsA("BindableEvent") then
		return existing
	end
	local be = Instance.new("BindableEvent")
	be.Name = "WODClientPredictedImpact"
	be.Parent = SoundService
	return be
end)()

local dodgeRayParams = RaycastParams.new()
dodgeRayParams.FilterType = Enum.RaycastFilterType.Exclude
dodgeRayParams.IgnoreWater = true
dodgeRayParams.RespectCanCollide = true

local lastSummonAt = 0
local lastSuperJumpAt = 0
local canDoubleJump = false

local shownNonVehiclePrompts: { [ProximityPrompt]: boolean } = {}
local cachedBoothPrompts: { [ProximityPrompt]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local lastNonVehiclePromptAt = 0
local lastToggleAttrTrueAt = 0
local BOOTH_PROMPT_DECONFLICT_RANGE = 14.5

local exitRayParams = RaycastParams.new()
exitRayParams.FilterType = Enum.RaycastFilterType.Exclude
exitRayParams.IgnoreWater = true
exitRayParams.RespectCanCollide = true

local function getRemoteEvent(name: string): RemoteEvent?
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if remotes then
		local r = remotes:FindFirstChild(name)
		if r and r:IsA("RemoteEvent") then
			return r
		end
	end
	local root = ReplicatedStorage:FindFirstChild(name)
	if root and root:IsA("RemoteEvent") then
		return root
	end
	return nil
end

local function isPlayerSeated(): boolean
	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return (hum ~= nil and (hum.SeatPart ~= nil or hum.Sit == true))
end

local function isGuiActuallyVisibleOnScreen(inst: Instance): boolean
	local pGui = localPlayer:FindFirstChild("PlayerGui")
	if not pGui then
		return false
	end
	local cur: Instance? = inst
	while cur and cur ~= pGui do
		if cur:IsA("ScreenGui") then
			if cur.Enabled == false then
				return false
			end
		elseif cur:IsA("LayerCollector") then
			if cur.Enabled == false then
				return false
			end
		elseif cur:IsA("GuiObject") then
			if cur.Visible == false then
				return false
			end
		end
		cur = cur.Parent
	end
	return cur == pGui
end

local function isUiModalBlockingAction(): boolean
	if
		localPlayer:GetAttribute("UIModalOpen") == true
		or localPlayer:GetAttribute("HomeMenuActive") == true
		or localPlayer:GetAttribute("HomeMenuCameraActive") == true
		or localPlayer:GetAttribute("StoryCutscenePlaying") == true
		or localPlayer:GetAttribute("TriggerStoryCutscene") == true
		or localPlayer:GetAttribute("StoryMoviePlaying") == true
		or localPlayer:GetAttribute("CutsceneActive") == true
		or localPlayer:GetAttribute("WODModalOpen_Garage") == true
		or localPlayer:GetAttribute("WODModalOpen_Map") == true
		or localPlayer:GetAttribute("WODModalOpen_Wardrobe") == true
		or localPlayer:GetAttribute("WODModalOpen_Settings") == true
		or localPlayer:GetAttribute("WODModalOpen_Guide") == true
		or tostring(localPlayer:GetAttribute("ActiveModal") or "") ~= ""
	then
		return true
	end
	local lastClosed = tonumber(localPlayer:GetAttribute("LastModalClosedAt")) or 0
	if (os.clock() - lastClosed) < 0.22 then
		return true
	end
	local pGui = localPlayer:FindFirstChild("PlayerGui")
	if pGui then
		for _, modalName in ipairs({
			"HomeMenuOverlay",
			"SettingsModalBackdrop",
			"SettingsModal",
			"SpeedShopModal",
			"CreatorModal",
			"ModalBackdrop",
			"MapModalBackdrop",
			"InteractiveIronhavenMapModal",
			"GrandFinaleVictoryModal",
			"StoryMovieOverlay",
		}) do
			local found = pGui:FindFirstChild(modalName, true)
			if found and found:IsA("GuiObject") and isGuiActuallyVisibleOnScreen(found) then
				return true
			end
		end
	end
	return false
end

--------------------------------------------------------------------------------
-- Booth & Non-Vehicle ProximityPrompt Tracking (Prevents [E] Car Hijack at Booths)
--------------------------------------------------------------------------------
local function isVehicleProximityPrompt(prompt: ProximityPrompt): boolean
	if prompt.Name == "EnterVehiclePrompt" then
		return true
	end
	local curr: Instance? = prompt.Parent
	while curr and curr ~= Workspace do
		if CollectionService:HasTag(curr, "Vehicle") then
			return true
		end
		curr = curr.Parent
	end
	return false
end

local function isBoothOrShopProximityPrompt(prompt: ProximityPrompt): boolean
	if isVehicleProximityPrompt(prompt) then
		return false
	end
	local combined = string.lower(
		prompt.Name .. " " .. tostring(prompt.ObjectText) .. " " .. tostring(prompt.ActionText)
	)
	if
		string.find(combined, "booth", 1, true) ~= nil
		or string.find(combined, "shop", 1, true) ~= nil
		or string.find(combined, "wardrobe", 1, true) ~= nil
		or string.find(combined, "weapon", 1, true) ~= nil
		or string.find(combined, "vehicle", 1, true) ~= nil
		or string.find(combined, "upgrade", 1, true) ~= nil
		or string.find(combined, "vip", 1, true) ~= nil
		or string.find(combined, "armory", 1, true) ~= nil
		or string.find(combined, "outfit", 1, true) ~= nil
	then
		return true
	end
	local curr: Instance? = prompt.Parent
	while curr and curr ~= Workspace do
		if
			curr:GetAttribute("BoothModalTarget") ~= nil
			or curr.Name == "LeoCitySafeShelters"
			or string.find(string.lower(curr.Name), "booth", 1, true) ~= nil
			or string.find(string.lower(curr.Name), "wardrobe", 1, true) ~= nil
		then
			return true
		end
		curr = curr.Parent
	end
	return false
end

local function getProximityPromptWorldPos(prompt: ProximityPrompt): Vector3?
	local adornee = prompt.Parent
	if not adornee then
		return nil
	end
	if adornee:IsA("BasePart") then
		return adornee.Position
	elseif adornee:IsA("Attachment") then
		return adornee.WorldPosition
	elseif adornee:IsA("Model") then
		return adornee:GetPivot().Position
	end
	local partAnc = adornee:FindFirstAncestorWhichIsA("BasePart")
	if partAnc then
		return partAnc.Position
	end
	return nil
end

local function tryCacheBoothPrompt(inst: Instance)
	if inst:IsA("ProximityPrompt") and isBoothOrShopProximityPrompt(inst) then
		cachedBoothPrompts[inst] = true
	end
end

for _, desc in ipairs(Workspace:GetDescendants()) do
	if desc:IsA("ProximityPrompt") then
		tryCacheBoothPrompt(desc)
	end
end
Workspace.DescendantAdded:Connect(function(desc: Instance)
	if desc:IsA("ProximityPrompt") then
		task.defer(tryCacheBoothPrompt, desc)
	end
end)
Workspace.DescendantRemoving:Connect(function(desc: Instance)
	if desc:IsA("ProximityPrompt") then
		cachedBoothPrompts[desc] = nil
		shownNonVehiclePrompts[desc] = nil
	end
end)

ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
	if not isVehicleProximityPrompt(prompt) then
		shownNonVehiclePrompts[prompt] = true
		if isBoothOrShopProximityPrompt(prompt) then
			cachedBoothPrompts[prompt] = true
		end
	end
end)

ProximityPromptService.PromptHidden:Connect(function(prompt: ProximityPrompt)
	shownNonVehiclePrompts[prompt] = nil
end)

ProximityPromptService.PromptButtonHoldBegan:Connect(function(prompt: ProximityPrompt, plr: Player)
	if plr == localPlayer and not isVehicleProximityPrompt(prompt) then
		lastNonVehiclePromptAt = os.clock()
	end
end)

ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, plr: Player)
	if plr == localPlayer and not isVehicleProximityPrompt(prompt) then
		lastNonVehiclePromptAt = os.clock()
	end
end)

local function isNonVehicleProximityPromptActive(): boolean
	if (os.clock() - lastNonVehiclePromptAt) < 0.45 then
		return true
	end
	local char = localPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	for prompt, _ in pairs(shownNonVehiclePrompts) do
		if not prompt.Parent or not prompt.Enabled or not prompt:IsDescendantOf(Workspace) then
			shownNonVehiclePrompts[prompt] = nil
		else
			if not hrp then
				return true
			end
			local promptPos = getProximityPromptWorldPos(prompt)
			if not promptPos or (promptPos - hrp.Position).Magnitude <= math.max(BOOTH_PROMPT_DECONFLICT_RANGE, prompt.MaxActivationDistance + 3.0) then
				return true
			end
		end
	end
	if hrp then
		for prompt, _ in pairs(cachedBoothPrompts) do
			if not prompt.Parent or not prompt:IsDescendantOf(Workspace) then
				cachedBoothPrompts[prompt] = nil
			elseif prompt.Enabled and not isVehicleProximityPrompt(prompt) then
				local promptPos = getProximityPromptWorldPos(prompt)
				if promptPos and (promptPos - hrp.Position).Magnitude <= BOOTH_PROMPT_DECONFLICT_RANGE then
					return true
				end
			end
		end
	end
	return false
end

--------------------------------------------------------------------------------
-- Actions: Tactical Evade Dash, Clean Vehicle Exit, Quick-Enter & Quick-Summon
--------------------------------------------------------------------------------
local function updateDodgeRayFilter(char: Model)
	local filter: { Instance } = { char }
	for _, folderName in ipairs({
		"WODClientDebris",
		"WODWeaponVFX",
		"WODClientMagnetCoins",
		"WODFloatingPopups",
		"WoDDebris",
	}) do
		local f = Workspace:FindFirstChild(folderName)
		if f then
			table.insert(filter, f)
		end
	end
	dodgeRayParams.FilterDescendantsInstances = filter
end

local function isBlockingWallHit(hit: RaycastResult?): boolean
	if not hit then
		return false
	end
	-- Allow smooth dashing up street ramps, curbs, and gentle terrain slopes
	if hit.Normal.Y > 0.68 then
		return false
	end
	local inst = hit.Instance
	if inst:IsA("BasePart") and inst.Material == Enum.Material.ForceField then
		return false
	end
	return true
end

-- Raycasts ahead along desiredDir (waist, chest, lower-hip & shoulder capsule feelers)
-- so tactical evade dashes NEVER clip into walls or buildings!
local function computeWallSafeDodgeVelocity(
	char: Model,
	hrp: BasePart,
	desiredDir: Vector3,
	desiredSpeed: number,
	dt: number
): (Vector3, boolean)
	if desiredSpeed <= 0.1 or desiredDir.Magnitude < 0.01 then
		return Vector3.zero, true
	end
	local unitDir = Vector3.new(desiredDir.X, 0, desiredDir.Z)
	if unitDir.Magnitude < 0.01 then
		return Vector3.zero, true
	end
	unitDir = unitDir.Unit
	local rightVec = Vector3.new(-unitDir.Z, 0, unitDir.X)

	updateDodgeRayFilter(char)

	local stepDist = desiredSpeed * math.max(dt, 1 / 60)
	local lookahead = math.max(3.8, DODGE_WALL_STOP_BUFFER + stepDist * 2.1)
	local basePos = hrp.Position

	local probeOffsets = {
		Vector3.zero,
		Vector3.new(0, 1.35, 0),
		Vector3.new(0, -0.85, 0),
		rightVec * 0.85,
		-rightVec * 0.85,
	}

	local minWallDist = math.huge
	local closestWallNormal = Vector3.zero

	for _, off in ipairs(probeOffsets) do
		local hit = Workspace:Raycast(basePos + off, unitDir * lookahead, dodgeRayParams)
		if isBlockingWallHit(hit) and hit then
			if hit.Distance < minWallDist then
				minWallDist = hit.Distance
				closestWallNormal = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
			end
		end
	end

	if minWallDist == math.huge then
		return unitDir * desiredSpeed, false
	end

	if minWallDist > DODGE_WALL_STOP_BUFFER + 0.15 then
		local clearanceFrac = math.clamp(
			(minWallDist - DODGE_WALL_STOP_BUFFER) / math.max(0.5, lookahead - DODGE_WALL_STOP_BUFFER),
			0.0,
			1.0
		)
		local safeSpeed = math.min(
			desiredSpeed,
			math.max(10.0, desiredSpeed * clearanceFrac),
			(minWallDist - DODGE_WALL_STOP_BUFFER) / math.max(dt, 1 / 60)
		)
		return unitDir * math.max(0.0, safeSpeed), false
	end

	-- Flush against a wall: check if we hit at a glancing angle and can safely slide along the wall plane
	if closestWallNormal.Magnitude > 0.05 then
		local n = closestWallNormal.Unit
		local intoWall = unitDir:Dot(n)
		if intoWall < 0 then
			local slideRaw = unitDir - n * intoWall
			local slideMag = slideRaw.Magnitude
			if slideMag > 0.28 then
				local slideUnit = slideRaw / slideMag
				local slideCheckDist = math.max(3.1, DODGE_WALL_STOP_BUFFER + stepDist * 1.5)
				local slideHitCenter = Workspace:Raycast(basePos, slideUnit * slideCheckDist, dodgeRayParams)
				local slideHitChest = Workspace:Raycast(
					basePos + Vector3.new(0, 1.25, 0),
					slideUnit * slideCheckDist,
					dodgeRayParams
				)
				if not isBlockingWallHit(slideHitCenter) and not isBlockingWallHit(slideHitChest) then
					return slideUnit * (desiredSpeed * slideMag * 0.82), false
				end
			end
		end
	end

	return Vector3.zero, true
end

local function playEvadeDashWhoosh()
	local sfxScale = tonumber(localPlayer:GetAttribute("SFXVolume")) or 1.0
	if sfxScale <= 0.001 then
		return
	end
	local s = Instance.new("Sound")
	s.Name = "WODEvadeDashWhoosh"
	s.SoundId = "rbxasset://sounds/action_jump.mp3"
	s.Volume = 0.24 * sfxScale
	s.PlaybackSpeed = 1.48
	local grp = SoundService:FindFirstChild("WODClientSFXGroup")
	if grp and grp:IsA("SoundGroup") then
		s.SoundGroup = grp
	end
	s.Parent = SoundService
	s:Play()
	task.delay(0.28, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

local function getDashThrustersLevel(): number
	local raw = tonumber(
		localPlayer:GetAttribute("Upgrade_DashThrusters")
			or localPlayer:GetAttribute("DashThrustersLevel")
			or localPlayer:GetAttribute("DashThrusters")
	) or 0
	return math.clamp(math.floor(raw), 0, 25)
end

local function getVestMoveBonusRatio(): number
	local raw = tonumber(localPlayer:GetAttribute("VestMoveBonus")) or 0
	if raw > 1.0 then
		raw *= 0.01
	end
	return math.clamp(raw, 0.0, 0.35)
end

local function computeDashPeakSpeed(): number
	local lvl = getDashThrustersLevel()
	return math.clamp(
		DODGE_BASE_PEAK_SPEED + (lvl / 25.0) * (DODGE_MAX_PEAK_SPEED - DODGE_BASE_PEAK_SPEED),
		DODGE_BASE_PEAK_SPEED,
		DODGE_MAX_PEAK_SPEED
	)
end

local function ensureDashLinearVelocity(hrp: BasePart): LinearVelocity
	if activeDashLinearVel and activeDashLinearVel.Parent == hrp then
		return activeDashLinearVel
	end
	if activeDashLinearVel then
		activeDashLinearVel:Destroy()
		activeDashLinearVel = nil
	end
	local att = hrp:FindFirstChild("WODEvadeDashAttachment") :: Attachment?
	if not att then
		local createdAtt = Instance.new("Attachment")
		createdAtt.Name = "WODEvadeDashAttachment"
		createdAtt.Parent = hrp
		att = createdAtt
	end
	local lv = Instance.new("LinearVelocity")
	lv.Name = "WODEvadeDashVelocity"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	lv.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	lv.MaxForce = 185000
	lv.PlaneVelocity = Vector2.zero
	lv.Enabled = false
	lv.Parent = hrp
	activeDashLinearVel = lv
	return lv
end

local function disableDashLinearVelocity()
	if activeDashLinearVel then
		activeDashLinearVel.Enabled = false
		activeDashLinearVel.PlaneVelocity = Vector2.zero
	end
end

local function resolveDirectionalEvadeVector(hum: Humanoid, hrp: BasePart): Vector3
	local camNow = Workspace.CurrentCamera
	local look = if camNow then camNow.CFrame.LookVector else hrp.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	flatLook = if flatLook.Magnitude > 0.05 then flatLook.Unit else Vector3.new(0, 0, -1)
	local flatRight = Vector3.new(-flatLook.Z, 0, flatLook.X)

	if not UserInputService:GetFocusedTextBox() then
		local fwdAxis = (if UserInputService:IsKeyDown(Enum.KeyCode.W) or UserInputService:IsKeyDown(Enum.KeyCode.Up) then 1 else 0)
			- (if UserInputService:IsKeyDown(Enum.KeyCode.S) or UserInputService:IsKeyDown(Enum.KeyCode.Down) then 1 else 0)
		local rightAxis = (if UserInputService:IsKeyDown(Enum.KeyCode.D) or UserInputService:IsKeyDown(Enum.KeyCode.Right) then 1 else 0)
			- (if UserInputService:IsKeyDown(Enum.KeyCode.A) or UserInputService:IsKeyDown(Enum.KeyCode.Left) then 1 else 0)
		local keyVec = flatLook * fwdAxis + flatRight * rightAxis
		if keyVec.Magnitude > 0.05 then
			return keyVec.Unit
		end
	end

	local moveDir = hum.MoveDirection
	if moveDir.Magnitude > 0.05 then
		local flatMove = Vector3.new(moveDir.X, 0, moveDir.Z)
		if flatMove.Magnitude > 0.05 then
			return flatMove.Unit
		end
	end

	-- Stationary tactical back-step evade out of incoming melee lunges
	return -flatLook
end

local function applySmoothCurbStepUp(char: Model, hum: Humanoid, hrp: BasePart, moveDir: Vector3, now: number)
	if (now - lastCurbStepAt) < 0.075 then
		return
	end
	if hum.FloorMaterial == Enum.Material.Air then
		return
	end
	local flatDir = Vector3.new(moveDir.X, 0, moveDir.Z)
	if flatDir.Magnitude < 0.15 then
		return
	end
	local unitDir = flatDir.Unit
	updateDodgeRayFilter(char)

	local soleOffsetY = hum.HipHeight + hrp.Size.Y * 0.5
	local ankleOrigin = hrp.Position - Vector3.new(0, math.max(0.6, soleOffsetY - 0.34), 0)
	local lowHit = Workspace:Raycast(ankleOrigin, unitDir * 1.95, dodgeRayParams)
	if not lowHit or lowHit.Normal.Y > 0.58 then
		return
	end
	if lowHit.Instance:IsA("BasePart") and not lowHit.Instance.CanCollide then
		return
	end

	-- Ensure knee/waist height above the curb is completely open (low curb/step <= 1.35 studs, not a wall!)
	local kneeOrigin = ankleOrigin + Vector3.new(0, 1.35, 0)
	local highHit = Workspace:Raycast(kneeOrigin, unitDir * 2.15, dodgeRayParams)
	if highHit then
		return
	end

	lastCurbStepAt = now
	local curVel = hrp.AssemblyLinearVelocity
	if curVel.Y < 9.6 then
		hrp.AssemblyLinearVelocity = Vector3.new(curVel.X, math.max(curVel.Y, 9.6), curVel.Z)
	end
end

local function clearActiveDodgeState(clearGraceToo: boolean)
	isDodging = false
	disableDashLinearVelocity()
	if localPlayer:GetAttribute("IsDodging") == true then
		localPlayer:SetAttribute("IsDodging", false)
	end
	if activeDodgeHighlight then
		if activeDodgeHighlight.Parent then
			activeDodgeHighlight:Destroy()
		end
		activeDodgeHighlight = nil
	end
	if clearGraceToo then
		dodgeGraceEndTime = 0.0
		if localPlayer:GetAttribute("IsEvadeDodging") == true then
			localPlayer:SetAttribute("IsEvadeDodging", false)
		end
	end
end

local function performDodgeRoll()
	if isPlayerSeated() or isUiModalBlockingAction() then
		return
	end
	local now = os.clock()
	if now - lastDodgeAt < DODGE_COOLDOWN then
		return
	end

	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not char or not hum or not hrp or hum.Health <= 0 then
		return
	end

	dodgeDirection = resolveDirectionalEvadeVector(hum, hrp)
	currentDodgePeakSpeed = computeDashPeakSpeed()

	dodgeToken += 1
	local myToken = dodgeToken
	lastDodgeAt = now
	dodgeStartTime = now
	dodgeEndTime = now + DODGE_DURATION
	dodgeGraceEndTime = now + DODGE_DURATION + DODGE_GRACE_TAIL
	isDodging = true
	dashFovPulseRemaining = DASH_FOV_PULSE_DEG

	lastPublishedCooldownAlpha = 0.0
	localPlayer:SetAttribute("LastEvadeDashAt", now)
	localPlayer:SetAttribute("EvadeCooldownAlpha", 0.0)
	localPlayer:SetAttribute("IsDodging", true)
	localPlayer:SetAttribute("IsEvadeDodging", true)

	-- Notify server so committed alien lunges honor the 0.42s LastEvadeDashAt dodge immunity window
	local gadgetRemote = getRemoteEvent("ActivateGadget")
	if gadgetRemote then
		gadgetRemote:FireServer("OnFootEvadeDash")
	end

	predictedImpactBE:Fire({
		Kind = "EvadeDash",
		Direction = dodgeDirection,
		FovPulse = DASH_FOV_PULSE_DEG,
		Trauma = 0.05,
	})

	local safeHorizVel, blockedImmediate = computeWallSafeDodgeVelocity(
		char,
		hrp,
		dodgeDirection,
		currentDodgePeakSpeed,
		1 / 60
	)
	local curVel = hrp.AssemblyLinearVelocity
	local grounded = (hum.FloorMaterial ~= Enum.Material.Air)
	local vy = if grounded then math.max(curVel.Y, 2.0) else curVel.Y
	hrp.AssemblyLinearVelocity = Vector3.new(safeHorizVel.X, vy, safeHorizVel.Z)

	if blockedImmediate then
		isDodging = false
		disableDashLinearVelocity()
		localPlayer:SetAttribute("IsDodging", false)
	else
		local lv = ensureDashLinearVelocity(hrp)
		lv.PlaneVelocity = Vector2.new(safeHorizVel.X, safeHorizVel.Z)
		lv.Enabled = true
		smoothedSpeed = math.max(smoothedSpeed, DODGE_END_SPEED)
	end

	playEvadeDashWhoosh()

	-- Brief visual highlight streak in Third-Person mode (avoid full-screen highlight flash in First-Person)
	if activeDodgeHighlight and activeDodgeHighlight.Parent then
		activeDodgeHighlight:Destroy()
	end
	activeDodgeHighlight = nil
	if tostring(localPlayer:GetAttribute("OnFootCameraMode") or "FirstPerson") == "ThirdPerson" then
		local highlight = Instance.new("Highlight")
		highlight.Name = "DodgeTrailHighlight"
		highlight.FillColor = Color3.fromRGB(95, 215, 255)
		highlight.OutlineColor = Color3.fromRGB(235, 252, 255)
		highlight.FillTransparency = 0.68
		highlight.OutlineTransparency = 0.22
		highlight.Parent = char
		activeDodgeHighlight = highlight
	end

	task.delay(DODGE_DURATION, function()
		if dodgeToken == myToken then
			clearActiveDodgeState(false)
		end
	end)

	task.delay(DODGE_DURATION + DODGE_GRACE_TAIL, function()
		if dodgeToken == myToken then
			clearActiveDodgeState(true)
		end
	end)
end

local function isDrivableVehicleCandidate(veh: Model): boolean
	if veh:GetAttribute("IsWrecked") == true or veh:GetAttribute("IsShowcase") == true or veh:GetAttribute("NonDrivable") == true then
		return false
	end
	local seat = veh:FindFirstChild("DriveSeat") :: VehicleSeat?
	if not seat or seat.Disabled then
		return false
	end
	return true
end

local function findNearestVehicle(origin: Vector3, maxRange: number?): Model?
	local bestModel: Model? = nil
	local bestDist = maxRange or ENTER_VEHICLE_RANGE

	for _, veh in ipairs(CollectionService:GetTagged("Vehicle")) do
		if veh:IsA("Model") and isDrivableVehicleCandidate(veh) then
			local seat = veh:FindFirstChild("DriveSeat") :: VehicleSeat?
			local primary = seat or veh.PrimaryPart
			if primary then
				local dist = (primary.Position - origin).Magnitude
				if dist < bestDist then
					bestDist = dist
					bestModel = veh
				end
			end
		end
	end

	return bestModel
end

local function findNearbyOwnedEquippedVehicle(origin: Vector3, equippedType: string, maxRange: number): Model?
	local bestModel: Model? = nil
	local bestDist = maxRange

	for _, veh in ipairs(CollectionService:GetTagged("Vehicle")) do
		if veh:IsA("Model") and isDrivableVehicleCandidate(veh) then
			local ownerId = tonumber(veh:GetAttribute("OwnerUserId")) or 0
			local vType = tostring(veh:GetAttribute("VehicleType") or veh.Name)
			local seat = veh:FindFirstChild("DriveSeat") :: VehicleSeat?
			if ownerId == localPlayer.UserId and vType == equippedType and seat and seat.Occupant == nil then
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

local function computeSafeDoorExitCFrame(char: Model, hrp: BasePart, seatPart: BasePart?, vehModel: Model?): CFrame
	local refPart: BasePart = (vehModel and (vehModel.PrimaryPart or (vehModel:FindFirstChild("Chassis") :: BasePart?)))
		or seatPart
		or hrp

	local filter: { Instance } = { char }
	if vehModel then
		table.insert(filter, vehModel)
	elseif seatPart then
		table.insert(filter, seatPart)
	end
	exitRayParams.FilterDescendantsInstances = filter

	local refCF = refPart.CFrame
	local camNow = Workspace.CurrentCamera
	local camLook = if camNow then camNow.CFrame.LookVector else refCF.LookVector
	local camFlatLook = Vector3.new(camLook.X, 0, camLook.Z)
	camFlatLook = if camFlatLook.Magnitude > 0.05 then camFlatLook.Unit else Vector3.new(0, 0, -1)

	local flatLook = Vector3.new(refCF.LookVector.X, 0, refCF.LookVector.Z)
	flatLook = if flatLook.Magnitude > 0.05 then flatLook.Unit else camFlatLook
	local flatRight = Vector3.new(refCF.RightVector.X, 0, refCF.RightVector.Z)
	flatRight = if flatRight.Magnitude > 0.05 then flatRight.Unit else Vector3.new(1, 0, 0)

	local halfW = math.max(2.4, refPart.Size.X * 0.5)
	local halfL = math.max(3.5, refPart.Size.Z * 0.5)
	local sideOffset = halfW + 3.8
	local probeOrigin = refPart.Position + Vector3.new(0, 1.8, 0)

	-- Prefer driver-side left door, fallback to right door or behind bumper if blocked by a wall/booth
	local exitPos: Vector3
	local leftBlocked = Workspace:Raycast(probeOrigin, -flatRight * (sideOffset + 1.0), exitRayParams)
	if not leftBlocked then
		exitPos = refPart.Position - flatRight * sideOffset + Vector3.new(0, 2.2, 0)
	else
		local rightBlocked = Workspace:Raycast(probeOrigin, flatRight * (sideOffset + 1.0), exitRayParams)
		if not rightBlocked then
			exitPos = refPart.Position + flatRight * sideOffset + Vector3.new(0, 2.2, 0)
		else
			exitPos = refPart.Position - flatLook * (halfL + 3.8) + Vector3.new(0, 2.4, 0)
		end
	end

	local groundHit = Workspace:Raycast(exitPos + Vector3.new(0, 4.0, 0), Vector3.new(0, -12.0, 0), exitRayParams)
	if groundHit then
		exitPos = Vector3.new(exitPos.X, math.max(exitPos.Y, groundHit.Position.Y + 3.1), exitPos.Z)
	end
	exitRayParams.FilterDescendantsInstances = {}

	return CFrame.lookAt(exitPos, exitPos + camFlatLook)
end

local function exitCurrentVehicleCleanly()
	if not isPlayerSeated() or isUiModalBlockingAction() then
		return
	end
	local now = os.clock()
	local sharedLast = tonumber(localPlayer:GetAttribute("LastVehicleEnterExitAt")) or 0
	if (now - sharedLast) < 0.32 then
		return
	end
	localPlayer:SetAttribute("LastVehicleEnterExitAt", now)

	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not char or not hum or not hrp or hum.Health <= 0 then
		return
	end

	local camNow = Workspace.CurrentCamera
	if camNow then
		local lk = camNow.CFrame.LookVector
		local flatLk = Vector3.new(lk.X, 0, lk.Z)
		if flatLk.Magnitude > 0.01 then
			local unitLk = flatLk.Unit
			localPlayer:SetAttribute("WODExitVehicleLookYaw", math.atan2(-unitLk.X, -unitLk.Z))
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

	local safeExitCF = computeSafeDoorExitCFrame(char, hrp, seatPart, vehModel)
	local safeExitPos = safeExitCF.Position

	-- Authoritatively notify VehicleService on Server to detach DriveSeat.SeatWeld & position at safeExitPos
	local exitRemote = getRemoteEvent("VehicleExited")
	if exitRemote then
		exitRemote:FireServer(safeExitPos)
	end

	-- Client prediction for instant zero-latency exit feel
	if seatPart then
		local seatWeld = seatPart:FindFirstChild("SeatWeld")
		if seatWeld then
			pcall(function()
				seatWeld:Destroy()
			end)
		end
	end

	local onFootCamMode = tostring(localPlayer:GetAttribute("OnFootCameraMode") or "FirstPerson")
	hum.AutoRotate = (onFootCamMode == "ThirdPerson")
	hum.Sit = false
	hum.Jump = true
	hum:ChangeState(Enum.HumanoidStateType.Jumping)
	hrp.CFrame = safeExitCF
	hrp.AssemblyLinearVelocity = Vector3.new(0, 6, 0)

	-- Re-apply door offset after physics/SeatWeld detach tick so DriveSeat TouchTransmitter never re-sits the player
	task.defer(function()
		if char.Parent and hrp.Parent and hum.Parent and hum.Health > 0 then
			hum.Sit = false
			hrp.CFrame = safeExitCF
			hrp.AssemblyLinearVelocity = Vector3.new(0, 4, 0)
		end
	end)
	task.delay(0.06, function()
		if char.Parent and hrp.Parent and hum.Parent and hum.Health > 0 and seatPart and hum.SeatPart == seatPart then
			hum.Sit = false
			hum.Jump = true
			hum:ChangeState(Enum.HumanoidStateType.Jumping)
			hrp.CFrame = safeExitCF
			hrp.AssemblyLinearVelocity = Vector3.new(0, 5, 0)
		end
	end)
end

local function tryEnterOrHijackNearestVehicle()
	if isPlayerSeated() or isUiModalBlockingAction() then
		return
	end
	-- Do NOT hijack/enter a parked car when pressing [E] at a 3D Booth ProximityPrompt!
	if isNonVehicleProximityPromptActive() then
		return
	end

	local now = os.clock()
	local sharedLast = tonumber(localPlayer:GetAttribute("LastVehicleEnterExitAt")) or 0
	if (now - sharedLast) < 0.35 then
		return
	end

	local char = localPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then
		return
	end

	local nearest = findNearestVehicle(hrp.Position, ENTER_VEHICLE_RANGE)
	if nearest then
		localPlayer:SetAttribute("LastVehicleEnterExitAt", now)
		local enterRemote = getRemoteEvent("EnterNearestVehicle")
		if enterRemote then
			enterRemote:FireServer(nearest)
		end
	end
end

local function trySummonPersonalVehicle()
	if isUiModalBlockingAction() then
		return
	end
	local now = os.clock()
	local sharedLast = tonumber(localPlayer:GetAttribute("LastVehicleSummonAt")) or 0
	if (now - lastSummonAt) < SUMMON_COOLDOWN or (now - sharedLast) < 0.95 then
		return
	end
	lastSummonAt = now
	localPlayer:SetAttribute("LastVehicleSummonAt", now)
	localPlayer:SetAttribute("LastVehicleEnterExitAt", now)

	local equipped = tostring(
		localPlayer:GetAttribute("EquippedVehicle")
			or localPlayer:GetAttribute("SelectedVehicle")
			or "Compact"
	)
	local summonRemote = getRemoteEvent("SpawnVehicle") or getRemoteEvent("SummonVehicle")
	if summonRemote then
		summonRemote:FireServer(equipped, true)
	end
end

local function toggleVehicleOrFootMode()
	if isUiModalBlockingAction() then
		return
	end
	if isPlayerSeated() then
		exitCurrentVehicleCleanly()
		return
	end

	-- On foot: hop directly into nearby parked personal Defender Vehicle if right next to us, else summon & auto-sit!
	local char = localPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local equipped = tostring(
		localPlayer:GetAttribute("EquippedVehicle")
			or localPlayer:GetAttribute("SelectedVehicle")
			or "Compact"
	)
	if hrp then
		local nearbyOwned = findNearbyOwnedEquippedVehicle(hrp.Position, equipped, 16)
		if nearbyOwned then
			local now = os.clock()
			local sharedLast = tonumber(localPlayer:GetAttribute("LastVehicleEnterExitAt")) or 0
			if (now - sharedLast) >= 0.32 then
				localPlayer:SetAttribute("LastVehicleEnterExitAt", now)
				local enterRemote = getRemoteEvent("EnterNearestVehicle")
				if enterRemote then
					enterRemote:FireServer(nearbyOwned)
					task.delay(0.28, function()
						if not isPlayerSeated() and not isUiModalBlockingAction() then
							trySummonPersonalVehicle()
						end
					end)
					return
				end
			end
		end
	end

	trySummonPersonalVehicle()
end

--------------------------------------------------------------------------------
-- Keyboard, Gamepad & Attribute Input Bindings
--------------------------------------------------------------------------------
local function bindOnFootActions()
	-- Tactical Evade Dash: Keyboard [Q] and [C] on foot (Pass when seated so [Q] Gadget & [C] Car Cam still work!)
	ContextActionService:BindAction("OnFootDodge", function(_, state: Enum.UserInputState)
		if isPlayerSeated() or isUiModalBlockingAction() then
			return Enum.ContextActionResult.Pass
		end
		if state == Enum.UserInputState.Begin and not UserInputService:GetFocusedTextBox() then
			performDodgeRoll()
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.Q, Enum.KeyCode.C)

	-- Quick Enter / Hijack Vehicle (Keyboard E when NOT at a Booth/Shop/Wardrobe ProximityPrompt)
	ContextActionService:BindAction("OnFootEnterVehicle", function(_, state: Enum.UserInputState)
		if isPlayerSeated() or isUiModalBlockingAction() or isNonVehicleProximityPromptActive() then
			return Enum.ContextActionResult.Pass
		end
		if state == Enum.UserInputState.Begin and not UserInputService:GetFocusedTextBox() then
			tryEnterOrHijackNearestVehicle()
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.E)

	-- Seamless Vehicle <-> On-Foot Toggle (Keyboard V: exits car when seated, summons/enters car when on foot!)
	ContextActionService:BindAction("OnFootSummonVehicle", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin and not UserInputService:GetFocusedTextBox() and not isUiModalBlockingAction() then
			toggleVehicleOrFootMode()
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.V)
end

-- Gamepad ButtonB direct fallback & Double-Tap LeftShift Tactical Evade Dash
UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if input.KeyCode == Enum.KeyCode.LeftShift and not UserInputService:GetFocusedTextBox() then
		if isPlayerSeated() or isUiModalBlockingAction() then
			return
		end
		local now = os.clock()
		local gap = now - lastLeftShiftTapAt
		if gap >= 0.04 and gap <= DOUBLE_TAP_SHIFT_WINDOW then
			lastLeftShiftTapAt = -10.0
			performDodgeRoll()
		else
			lastLeftShiftTapAt = now
		end
		return
	end
	if gameProcessed or input.KeyCode ~= Enum.KeyCode.ButtonB then
		return
	end
	if isPlayerSeated() or isUiModalBlockingAction() then
		return
	end
	task.defer(function()
		if not isPlayerSeated() and not isUiModalBlockingAction() then
			performDodgeRoll()
		end
	end)
end)

-- HUD & Mobile Toggle Support: clicking HUD `[V] CAR / FOOT` button toggles cleanly between driving and on-foot!
localPlayer:GetAttributeChangedSignal("TriggerToggleVehicleFoot"):Connect(function()
	local val = localPlayer:GetAttribute("TriggerToggleVehicleFoot")
	if val == nil then
		return
	end
	local now = os.clock()
	if type(val) == "boolean" then
		if val == true then
			lastToggleAttrTrueAt = now
		elseif (now - lastToggleAttrTrueAt) < 0.18 then
			-- Ignore immediate pulse-reset (true -> false) while allowing genuine boolean flip toggles
			return
		end
	elseif type(val) == "number" and val <= 0 then
		return
	end
	toggleVehicleOrFootMode()
end)

localPlayer:GetAttributeChangedSignal("TriggerTacticalDodge"):Connect(function()
	if not isPlayerSeated() and not isUiModalBlockingAction() then
		performDodgeRoll()
	end
end)

localPlayer:GetAttributeChangedSignal("TouchEvadeDash"):Connect(function()
	local val = localPlayer:GetAttribute("TouchEvadeDash")
	if (val == true or (type(val) == "number" and val > 0)) and not isPlayerSeated() and not isUiModalBlockingAction() then
		performDodgeRoll()
	end
end)

localPlayer:GetAttributeChangedSignal("TouchDodge"):Connect(function()
	if localPlayer:GetAttribute("TouchDodge") == true and not isPlayerSeated() and not isUiModalBlockingAction() then
		performDodgeRoll()
	end
end)

-- Super Jump (Double-Jump in mid-air when pressing Jump again)
UserInputService.JumpRequest:Connect(function()
	if isPlayerSeated() or isUiModalBlockingAction() then
		return
	end
	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or not hrp or hum.Health <= 0 then
		return
	end

	local state = hum:GetState()
	local isAir = (state == Enum.HumanoidStateType.Freefall or state == Enum.HumanoidStateType.Jumping)
	local now = os.clock()

	if isAir and canDoubleJump and (now - lastSuperJumpAt) >= SUPER_JUMP_COOLDOWN then
		canDoubleJump = false
		lastSuperJumpAt = now
		local vel = hrp.AssemblyLinearVelocity
		hrp.AssemblyLinearVelocity = Vector3.new(vel.X * 1.12, math.max(vel.Y, 0) + SUPER_JUMP_BOOST, vel.Z * 1.12)
	end
end)

--------------------------------------------------------------------------------
-- Character Setup & Per-Frame Movement Smoothing
--------------------------------------------------------------------------------
local function setOnFootSprintingAttr(active: boolean)
	if localPlayer:GetAttribute("IsOnFootSprinting") ~= active then
		localPlayer:SetAttribute("IsOnFootSprinting", active)
	end
end

local function setupCharacter(character: Model)
	local hum = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not hum then
		return
	end

	if activeDashLinearVel then
		activeDashLinearVel:Destroy()
		activeDashLinearVel = nil
	end

	hum.UseJumpPower = true
	hum.JumpPower = BASE_JUMP_POWER
	hum.MaxSlopeAngle = MAX_SLOPE_ANGLE
	hum.WalkSpeed = WALK_SPEED
	smoothedSpeed = WALK_SPEED
	dashFovPulseRemaining = 0.0
	canDoubleJump = false
	clearActiveDodgeState(true)
	lastDodgeAt = -10.0
	lastPublishedCooldownAlpha = 1.0
	localPlayer:SetAttribute("EvadeCooldownAlpha", 1.0)
	setOnFootSprintingAttr(false)

	hum.StateChanged:Connect(function(_, newState: Enum.HumanoidStateType)
		if newState == Enum.HumanoidStateType.Jumping then
			task.delay(0.12, function()
				canDoubleJump = true
			end)
		elseif newState == Enum.HumanoidStateType.Landed or newState == Enum.HumanoidStateType.Running then
			canDoubleJump = false
		end
	end)
end

if localPlayer.Character then
	task.spawn(setupCharacter, localPlayer.Character)
end
localPlayer.CharacterAdded:Connect(setupCharacter)
bindOnFootActions()

local function syncEvadeCooldownAndGrace(now: number)
	local elapsed = now - lastDodgeAt
	local alpha = if elapsed >= DODGE_COOLDOWN
		then 1.0
		else math.clamp(elapsed / DODGE_COOLDOWN, 0.0, 1.0)
	if alpha ~= lastPublishedCooldownAlpha then
		if alpha >= 1.0 or math.abs(alpha - lastPublishedCooldownAlpha) >= 0.008 then
			lastPublishedCooldownAlpha = alpha
			localPlayer:SetAttribute("EvadeCooldownAlpha", alpha)
		end
	end
	if dodgeGraceEndTime > 0 and now >= dodgeGraceEndTime then
		clearActiveDodgeState(true)
	end
end

-- Subtle +5 deg Evade Dash Camera FOV pulse decay layered cleanly after WODSingleCameraController (Camera.Value + 1)
RunService:BindToRenderStep("WODEvadeDashFovPulse", Enum.RenderPriority.Camera.Value + 2, function(rawDt: number)
	if dashFovPulseRemaining <= 0.01 then
		dashFovPulseRemaining = 0.0
		return
	end
	local dt = math.clamp(rawDt, 1 / 240, 0.1)
	dashFovPulseRemaining *= math.exp(-dt * 8.5)
	if dashFovPulseRemaining <= 0.02 or isPlayerSeated() or isUiModalBlockingAction() then
		if isPlayerSeated() then
			dashFovPulseRemaining = 0.0
		end
		return
	end
	local cam = Workspace.CurrentCamera
	if cam then
		-- CameraAndFXController provides +3.5 deg while IsEvadeDodging; add smooth residual so total peak pulse is +5.0 deg
		local extraBoost = dashFovPulseRemaining * ((DASH_FOV_PULSE_DEG - CAMERA_CONTROLLER_EVADE_FOV_DEG) / DASH_FOV_PULSE_DEG)
		cam.FieldOfView = math.clamp(cam.FieldOfView + extraBoost, 40, 102)
	end
end)

RunService.RenderStepped:Connect(function(dt: number)
	if dt <= 0 or dt > 0.15 then
		return
	end

	local now = os.clock()
	syncEvadeCooldownAndGrace(now)

	if isPlayerSeated() then
		if isDodging or dodgeGraceEndTime > 0 then
			clearActiveDodgeState(true)
		end
		if localPlayer:GetAttribute("IsSprinting") == true then
			localPlayer:SetAttribute("IsSprinting", false)
		end
		setOnFootSprintingAttr(false)
		return
	end

	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not char or not hum or not hrp or hum.Health <= 0 then
		if isDodging or dodgeGraceEndTime > 0 then
			clearActiveDodgeState(true)
		end
		setOnFootSprintingAttr(false)
		return
	end

	if hum.MaxSlopeAngle < MAX_SLOPE_ANGLE then
		hum.MaxSlopeAngle = MAX_SLOPE_ANGLE
	end

	if isDodging then
		if now < dodgeEndTime then
			-- Smooth LinearVelocity burst curve (54..66 -> 24 studs/s over 0.22s) with wall anti-clip raycast
			local t = math.clamp((now - dodgeStartTime) / DODGE_DURATION, 0.0, 1.0)
			local easeOut = t * t
			local curveSpeed = currentDodgePeakSpeed + (DODGE_END_SPEED - currentDodgePeakSpeed) * easeOut
			local safeHorizVel, blockedByWall = computeWallSafeDodgeVelocity(
				char,
				hrp,
				dodgeDirection,
				curveSpeed,
				dt
			)
			if blockedByWall then
				clearActiveDodgeState(false)
			else
				local lv = ensureDashLinearVelocity(hrp)
				lv.PlaneVelocity = Vector2.new(safeHorizVel.X, safeHorizVel.Z)
				lv.Enabled = true
				local currentVel = hrp.AssemblyLinearVelocity
				hrp.AssemblyLinearVelocity = Vector3.new(safeHorizVel.X, currentVel.Y, safeHorizVel.Z)
				return
			end
		else
			clearActiveDodgeState(false)
			smoothedSpeed = math.max(smoothedSpeed, DODGE_END_SPEED)
		end
	end

	-- Smooth tactical sprint momentum curve incorporating VestMoveBonus & DashThrusters
	local isAdsNow = (localPlayer:GetAttribute("IsAimingDownSights") == true)
	local kbSprint = not UserInputService:GetFocusedTextBox()
		and (UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift))
	local gamepadSprint = UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonL3)
	local touchSprint = (localPlayer:GetAttribute("TouchSprint") == true)
		or (localPlayer:GetAttribute("TouchNitro") == true)

	isSprinting = (not isAdsNow) and (kbSprint or gamepadSprint or touchSprint)
	if localPlayer:GetAttribute("IsSprinting") ~= isSprinting then
		localPlayer:SetAttribute("IsSprinting", isSprinting)
	end

	local moveDir = hum.MoveDirection
	local moveMag = moveDir.Magnitude
	local onFootSprinting = isSprinting and (moveMag > 0.1)
	setOnFootSprintingAttr(onFootSprinting)

	if moveMag > 0.15 then
		applySmoothCurbStepUp(char, hum, hrp, moveDir, now)
	end

	local moveMult = 1.0 + getVestMoveBonusRatio() + getDashThrustersLevel() * 0.004
	local effectiveWalk = WALK_SPEED * moveMult
	local effectiveSprint = SPRINT_SPEED * moveMult

	local moving = moveMag > 0.05
	currentTargetSpeed = if isAdsNow
		then (effectiveWalk * 0.86)
		elseif onFootSprinting then effectiveSprint
		elseif (isSprinting and moving) then effectiveSprint
		else effectiveWalk

	local responseRate = if currentTargetSpeed > smoothedSpeed then SPRINT_ACCEL_RESPONSE else SPRINT_DECEL_RESPONSE
	smoothedSpeed += (currentTargetSpeed - smoothedSpeed) * math.clamp(dt * responseRate, 0.0, 1.0)
	if math.abs(currentTargetSpeed - smoothedSpeed) < 0.05 then
		smoothedSpeed = currentTargetSpeed
	end

	hum.WalkSpeed = smoothedSpeed
end)

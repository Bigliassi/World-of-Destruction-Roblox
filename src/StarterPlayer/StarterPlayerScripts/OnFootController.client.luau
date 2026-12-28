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

local DODGE_BASE_PEAK_SPEED = 55
local DODGE_MAX_PEAK_SPEED = 67
local DODGE_END_SPEED = 26
local DODGE_DURATION = 0.24
local DODGE_GRACE_TAIL = 0.20
local DODGE_COOLDOWN = 1.35
local DODGE_WALL_STOP_BUFFER = 2.30
local DOUBLE_TAP_SHIFT_WINDOW = 0.30
local DASH_FOV_PULSE_DEG = 5.0
local CAMERA_CONTROLLER_EVADE_FOV_DEG = 3.5
local POST_DASH_CARRY_DURATION = 0.20
local POST_DASH_DECEL_RESPONSE = 5.8

local STEP_ASSIST_MIN_HEIGHT = 0.30
local STEP_ASSIST_MAX_HEIGHT = 2.65
local STEP_ASSIST_COOLDOWN = 0.055

local INPUT_BUFFER_WINDOW = 0.12

local SUMMON_COOLDOWN = 1.1
local ENTER_VEHICLE_RANGE = 22

local BLOCKING_MODAL_NAMES = {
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
}

local UNIT_PROBE_ANGLES = {
	{ cosA = 1.0, sinA = 0.0, latOffset = 0.0 },
	{ cosA = 1.0, sinA = 0.0, latOffset = 0.58 },
	{ cosA = 1.0, sinA = 0.0, latOffset = -0.58 },
	{ cosA = 0.9135, sinA = 0.4067, latOffset = 0.24 },
	{ cosA = 0.9135, sinA = -0.4067, latOffset = -0.24 },
}

local EXIT_RADIAL_PUSH_DIRS = {
	Vector3.new(1, 0, 0),
	Vector3.new(-1, 0, 0),
	Vector3.new(0, 0, 1),
	Vector3.new(0, 0, -1),
}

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
local currentDodgeExitSpeed = DODGE_END_SPEED
local postDashCarryUntil = 0.0
local fireHeldAtDashStart = false
local dashFovPulseRemaining = 0.0
local lastPublishedCooldownAlpha = 1.0
local activeDodgeHighlight: Highlight? = nil
local activeDashLinearVel: LinearVelocity? = nil

local bufferedDodgeUntil = 0.0
local bufferedVehicleActionUntil = 0.0
local bufferedVehicleActionKind: string = ""

local cachedModalGuiList: { GuiObject } = {}
local lastModalGuiCacheRefreshAt = -10.0

local cachedDodgeFilterList: { Instance } = {}
local cachedDodgeFilterChar: Model? = nil
local lastDodgeFilterRefreshAt = -10.0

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

local function refreshBlockingModalGuiCache(now: number)
	if (now - lastModalGuiCacheRefreshAt) < 0.45 then
		return
	end
	lastModalGuiCacheRefreshAt = now
	table.clear(cachedModalGuiList)
	local pGui = localPlayer:FindFirstChild("PlayerGui")
	if not pGui then
		return
	end
	for _, modalName in ipairs(BLOCKING_MODAL_NAMES) do
		local found = pGui:FindFirstChild(modalName, true)
		if found and found:IsA("GuiObject") then
			table.insert(cachedModalGuiList, found)
		end
	end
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
	local now = os.clock()
	local lastClosed = tonumber(localPlayer:GetAttribute("LastModalClosedAt")) or 0
	if (now - lastClosed) < 0.03 then
		return true
	end
	refreshBlockingModalGuiCache(now)
	for _, guiObj in ipairs(cachedModalGuiList) do
		if guiObj.Parent and isGuiActuallyVisibleOnScreen(guiObj) then
			return true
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
local NON_COLLIDE_VFX_FOLDER_NAMES = {
	"WODClientDebris",
	"WODWeaponVFX",
	"WODClientMagnetCoins",
	"WODFloatingPopups",
	"WoDDebris",
}

local function updateDodgeRayFilter(char: Model)
	local now = os.clock()
	if char == cachedDodgeFilterChar and (now - lastDodgeFilterRefreshAt) < 0.75 then
		return
	end
	cachedDodgeFilterChar = char
	lastDodgeFilterRefreshAt = now
	table.clear(cachedDodgeFilterList)
	table.insert(cachedDodgeFilterList, char)
	for _, folderName in ipairs(NON_COLLIDE_VFX_FOLDER_NAMES) do
		local f = Workspace:FindFirstChild(folderName)
		if f then
			table.insert(cachedDodgeFilterList, f)
		end
	end
	dodgeRayParams.FilterDescendantsInstances = cachedDodgeFilterList
end

local function getCharacterSoleOffset(hum: Humanoid, hrp: BasePart): number
	if hum.RigType == Enum.HumanoidRigType.R6 and hum.HipHeight < 0.5 then
		return hrp.Size.Y * 0.5 + 2.0
	end
	return math.max(1.8, hum.HipHeight + hrp.Size.Y * 0.5)
end

local function isWeaponFireInputActive(): boolean
	if
		localPlayer:GetAttribute("TouchFireWeapon") == true
		or localPlayer:GetAttribute("TouchFire") == true
		or localPlayer:GetAttribute("WODHudFireHeld") == true
	then
		return true
	end
	if
		UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
		and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
	then
		return true
	end
	if not UserInputService:GetFocusedTextBox() and UserInputService:IsKeyDown(Enum.KeyCode.F) then
		return true
	end
	if UserInputService.GamepadEnabled then
		if
			UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonR1)
			or UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonR2)
		then
			return true
		end
	end
	return false
end

local function isBlockingWallHit(hit: RaycastResult?): boolean
	if not hit then
		return false
	end
	-- Allow smooth dashing up street ramps, curbs, and gentle terrain slopes
	if hit.Normal.Y > 0.65 then
		return false
	end
	local inst = hit.Instance
	if inst:IsA("BasePart") then
		if not inst.CanCollide or inst.Material == Enum.Material.ForceField then
			return false
		end
	end
	return true
end

-- Checks whether a low obstacle hit is actually a steppable 0.30..2.65 stud curb, stair, rubble chunk,
-- or plaza plinth with clear upper headroom and a walkable top surface. Returns stepHeight (>0) or nil.
local function evaluateSteppableLedgeHeight(
	soleWorldY: number,
	feelerOriginXZ: Vector3,
	feelerDir: Vector3,
	hit: RaycastResult
): number?
	local headClearDist = hit.Distance + 1.05
	local waistAboveOrigin = Vector3.new(feelerOriginXZ.X, soleWorldY + STEP_ASSIST_MAX_HEIGHT + 0.20, feelerOriginXZ.Z)
	local headAboveOrigin = Vector3.new(feelerOriginXZ.X, soleWorldY + STEP_ASSIST_MAX_HEIGHT + 1.85, feelerOriginXZ.Z)

	if isBlockingWallHit(Workspace:Raycast(waistAboveOrigin, feelerDir * headClearDist, dodgeRayParams)) then
		return nil
	end
	if isBlockingWallHit(Workspace:Raycast(headAboveOrigin, feelerDir * headClearDist, dodgeRayParams)) then
		return nil
	end

	-- Measure top surface of the curb/plinth slightly past the vertical riser face
	local stepProbeXZ = hit.Position + feelerDir * 0.44
	local topProbeOrigin = Vector3.new(stepProbeXZ.X, soleWorldY + STEP_ASSIST_MAX_HEIGHT + 0.30, stepProbeXZ.Z)
	local topHit = Workspace:Raycast(
		topProbeOrigin,
		Vector3.new(0, -(STEP_ASSIST_MAX_HEIGHT + 0.45), 0),
		dodgeRayParams
	)
	if not topHit then
		return nil
	end
	if topHit.Normal.Y < 0.58 then
		return nil
	end
	local stepHeight = topHit.Position.Y - soleWorldY
	if stepHeight < STEP_ASSIST_MIN_HEIGHT or stepHeight > STEP_ASSIST_MAX_HEIGHT then
		return nil
	end
	return stepHeight
end

-- Raycasts ahead along desiredDir (multi-height + shoulder feelers with 0.3..2.65 stud curb step-over
-- and oblique doorway/wall-glide projection) so tactical evade dashes NEVER snag on curbs or clip into walls!
local function computeWallSafeDodgeVelocity(
	char: Model,
	hum: Humanoid,
	hrp: BasePart,
	desiredDir: Vector3,
	desiredSpeed: number,
	dt: number
): (Vector3, number, boolean)
	if desiredSpeed <= 0.1 or desiredDir.Magnitude < 0.01 then
		return Vector3.zero, 0.0, true
	end
	local unitDir = Vector3.new(desiredDir.X, 0, desiredDir.Z)
	if unitDir.Magnitude < 0.01 then
		return Vector3.zero, 0.0, true
	end
	unitDir = unitDir.Unit
	local rightVec = Vector3.new(-unitDir.Z, 0, unitDir.X)

	updateDodgeRayFilter(char)

	local stepDist = desiredSpeed * math.max(dt, 1 / 60)
	local lookahead = math.max(3.8, DODGE_WALL_STOP_BUFFER + stepDist * 2.1)
	local basePos = hrp.Position
	local soleWorldY = basePos.Y - getCharacterSoleOffset(hum, hrp)

	local minWallDist = math.huge
	local closestWallNormal = Vector3.zero
	local maxSteppableHeight = 0.0

	-- Test 5 capsule feelers (waist, chest, ankle, right shoulder, left shoulder) without per-frame table alloc
	for probeIdx = 1, 5 do
		local probeOrigin: Vector3
		local isLowProbe = false
		if probeIdx == 1 then
			probeOrigin = basePos
			isLowProbe = true
		elseif probeIdx == 2 then
			probeOrigin = basePos + Vector3.new(0, 1.35, 0)
		elseif probeIdx == 3 then
			probeOrigin = Vector3.new(basePos.X, soleWorldY + 0.36, basePos.Z)
			isLowProbe = true
		elseif probeIdx == 4 then
			probeOrigin = basePos + rightVec * 0.78
			isLowProbe = true
		else
			probeOrigin = basePos - rightVec * 0.78
			isLowProbe = true
		end

		local hit = Workspace:Raycast(probeOrigin, unitDir * lookahead, dodgeRayParams)
		if isBlockingWallHit(hit) and hit then
			local stepH: number? = nil
			if isLowProbe then
				stepH = evaluateSteppableLedgeHeight(soleWorldY, probeOrigin, unitDir, hit)
			end
			if stepH then
				if hit.Distance <= 3.4 and stepH > maxSteppableHeight then
					maxSteppableHeight = stepH
				end
			elseif hit.Distance < minWallDist then
				minWallDist = hit.Distance
				closestWallNormal = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
			end
		end
	end

	local stepBoostVy = if maxSteppableHeight > 0.0
		then math.clamp(8.5 + maxSteppableHeight * 6.0, 9.8, 23.5)
		else 0.0

	if minWallDist == math.huge then
		return unitDir * desiredSpeed, stepBoostVy, false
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
		return unitDir * math.max(0.0, safeSpeed), stepBoostVy, false
	end

	-- Flush against a wall or doorway frame: smoothly project & glide along the wall tangent plane
	if closestWallNormal.Magnitude > 0.05 then
		local n = closestWallNormal.Unit
		local intoWall = unitDir:Dot(n)
		if intoWall < 0 then
			local slideRaw = unitDir - n * intoWall
			local slideMag = slideRaw.Magnitude
			if slideMag > 0.20 then
				local slideUnit = slideRaw / slideMag
				local slideCheckDist = math.max(2.8, DODGE_WALL_STOP_BUFFER + stepDist * 1.4)
				local slideHitCenter = Workspace:Raycast(basePos + Vector3.new(0, 0.45, 0), slideUnit * slideCheckDist, dodgeRayParams)
				local slideHitChest = Workspace:Raycast(
					basePos + Vector3.new(0, 1.45, 0),
					slideUnit * slideCheckDist,
					dodgeRayParams
				)
				if not isBlockingWallHit(slideHitCenter) and not isBlockingWallHit(slideHitChest) then
					local glideVel = slideUnit * (desiredSpeed * math.clamp(slideMag + 0.14, 0.45, 0.92)) + n * 0.65
					return glideVel, stepBoostVy, false
				end
			end
		end
	end

	return Vector3.zero, 0.0, true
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

-- Multi-angle movement-direction step-assist (0.30..2.65 stud curbs, stairs, rubble, plaza plinths)
-- + smooth oblique wall-glide projection so strafing, backpedaling, or sprinting never snags on doorframes or props!
local function applySmoothCurbStepUp(
	char: Model,
	hum: Humanoid,
	hrp: BasePart,
	moveDir: Vector3,
	desiredHorizSpeed: number,
	now: number
)
	local flatDir = Vector3.new(moveDir.X, 0, moveDir.Z)
	if flatDir.Magnitude < 0.14 then
		return
	end
	local unitDir = flatDir.Unit
	local rightVec = Vector3.new(-unitDir.Z, 0, unitDir.X)
	updateDodgeRayFilter(char)

	local basePos = hrp.Position
	local curVel = hrp.AssemblyLinearVelocity
	local curHorizSpeed = Vector3.new(curVel.X, 0, curVel.Z).Magnitude
	local soleOffset = getCharacterSoleOffset(hum, hrp)
	local soleWorldY = basePos.Y - soleOffset
	local grounded = (hum.FloorMaterial ~= Enum.Material.Air)
	local probeDist = math.clamp(1.75 + math.max(curHorizSpeed, desiredHorizSpeed) * 0.042, 1.85, 3.10)

	local bestStepHeight = 0.0
	local closestTallWallDist = math.huge
	local closestTallWallNormal = Vector3.zero

	for _, spec in ipairs(UNIT_PROBE_ANGLES) do
		local feelerDir = unitDir * spec.cosA + rightVec * spec.sinA
		local originXZ = basePos + rightVec * spec.latOffset

		-- Check ankle-level (0.30..1.35 stud curbs/steps) and shin/knee-level (1.30..2.65 stud plinths/rubble)
		local lowOrigin = Vector3.new(originXZ.X, soleWorldY + 0.30, originXZ.Z)
		local midOrigin = Vector3.new(originXZ.X, soleWorldY + 1.28, originXZ.Z)

		local hit = Workspace:Raycast(lowOrigin, feelerDir * probeDist, dodgeRayParams)
		if not isBlockingWallHit(hit) then
			hit = Workspace:Raycast(midOrigin, feelerDir * probeDist, dodgeRayParams)
		end

		if isBlockingWallHit(hit) and hit then
			local stepH = if grounded then evaluateSteppableLedgeHeight(soleWorldY, originXZ, feelerDir, hit) else nil
			if stepH then
				if stepH > bestStepHeight then
					bestStepHeight = stepH
				end
			elseif hit.Distance < closestTallWallDist then
				closestTallWallDist = hit.Distance
				closestTallWallNormal = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
			end
		end
	end

	-- 1. Smooth proportional step-up across 0.5..2.6 stud curbs, stairs, rubble & plaza plinths in any strafe/backpedal direction
	if grounded and bestStepHeight > 0.0 and (now - lastCurbStepAt) >= STEP_ASSIST_COOLDOWN then
		lastCurbStepAt = now
		local neededVy = math.clamp(7.4 + bestStepHeight * 5.65, 8.8, 22.4)
		local carrySpeed = math.max(curHorizSpeed, desiredHorizSpeed * 0.90, 11.5)
		local carryHoriz = unitDir * carrySpeed
		if curVel.Y < neededVy then
			hrp.AssemblyLinearVelocity = Vector3.new(carryHoriz.X, neededVy, carryHoriz.Z)
		end
		return
	end

	-- 2. Oblique wall-glide projection against tall doorway frames, shop pillars & street props (sprint / strafe anti-snag)
	if closestTallWallDist <= 1.85 and closestTallWallNormal.Magnitude > 0.05 then
		local wallN = closestTallWallNormal.Unit
		local intoWall = unitDir:Dot(wallN)
		if intoWall < -0.05 and intoWall > -0.90 and curHorizSpeed < desiredHorizSpeed * 0.72 then
			local glideRaw = unitDir - wallN * intoWall
			local glideMag = glideRaw.Magnitude
			if glideMag > 0.24 then
				local glideDir = glideRaw / glideMag
				local glideCheck = Workspace:Raycast(basePos + Vector3.new(0, 0.35, 0), glideDir * 2.0, dodgeRayParams)
				if not isBlockingWallHit(glideCheck) then
					local targetGlideSpeed = desiredHorizSpeed * math.clamp(glideMag + 0.16, 0.52, 0.94)
					local blendedHoriz = glideDir * targetGlideSpeed + wallN * 0.55
					hrp.AssemblyLinearVelocity = Vector3.new(blendedHoriz.X, curVel.Y, blendedHoriz.Z)
				end
			end
		end
	end
end

local function clearActiveDodgeState(clearGraceToo: boolean)
	if isDodging then
		postDashCarryUntil = math.max(postDashCarryUntil, os.clock() + POST_DASH_CARRY_DURATION)
		smoothedSpeed = math.max(smoothedSpeed, currentDodgeExitSpeed)
	end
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

local function isTemporarilyReloadOrRecoveryGated(hum: Humanoid): boolean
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

local function tryExecuteDodgeRoll(now: number): boolean
	if isPlayerSeated() or isUiModalBlockingAction() then
		return false
	end
	if (now - lastDodgeAt) < DODGE_COOLDOWN then
		return false
	end

	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not char or not hum or not hrp or hum.Health <= 0 then
		return false
	end
	if isTemporarilyReloadOrRecoveryGated(hum) then
		return false
	end

	bufferedDodgeUntil = 0.0
	dodgeDirection = resolveDirectionalEvadeVector(hum, hrp)
	currentDodgePeakSpeed = computeDashPeakSpeed()

	local moveMult = 1.0 + getVestMoveBonusRatio() + getDashThrustersLevel() * 0.004
	local wantSprintAfter = not (localPlayer:GetAttribute("IsAimingDownSights") == true)
		and (
			(not UserInputService:GetFocusedTextBox() and (UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)))
			or (UserInputService.GamepadEnabled and UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonL3))
			or localPlayer:GetAttribute("TouchSprint") == true
			or localPlayer:GetAttribute("TouchNitro") == true
		)
	currentDodgeExitSpeed = if wantSprintAfter
		then math.max(DODGE_END_SPEED, SPRINT_SPEED * moveMult * 1.10)
		else math.max(DODGE_END_SPEED, WALK_SPEED * moveMult * 1.30)
	fireHeldAtDashStart = isWeaponFireInputActive()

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

	local safeHorizVel, stepBoostVy, blockedImmediate = computeWallSafeDodgeVelocity(
		char,
		hum,
		hrp,
		dodgeDirection,
		currentDodgePeakSpeed,
		1 / 60
	)
	local curVel = hrp.AssemblyLinearVelocity
	local grounded = (hum.FloorMaterial ~= Enum.Material.Air)
	local vy = if stepBoostVy > 0.0
		then math.max(curVel.Y, stepBoostVy)
		elseif grounded then math.max(curVel.Y, 2.0)
		else curVel.Y
	hrp.AssemblyLinearVelocity = Vector3.new(safeHorizVel.X, vy, safeHorizVel.Z)

	if blockedImmediate then
		isDodging = false
		disableDashLinearVelocity()
		localPlayer:SetAttribute("IsDodging", false)
	else
		local lv = ensureDashLinearVelocity(hrp)
		lv.PlaneVelocity = Vector2.new(safeHorizVel.X, safeHorizVel.Z)
		lv.Enabled = true
		smoothedSpeed = math.max(smoothedSpeed, currentDodgeExitSpeed)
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

	return true
end

local function performDodgeRoll()
	local now = os.clock()
	if not tryExecuteDodgeRoll(now) then
		-- 120ms input buffer so slightly early evade presses during landings, reloads, or cooldown tail execute reliably!
		bufferedDodgeUntil = now + INPUT_BUFFER_WINDOW
	end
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

-- Evaluates a candidate horizontal exit offset for line-of-sight wall clearance, verified walkable
-- ground floor below (never thin air or void!), overhead headroom, and radial curb anti-clip spacing.
local function tryValidateExitCandidate(
	refCenter: Vector3,
	horizOffset: Vector3,
	soleClearanceY: number
): Vector3?
	local horizDist = horizOffset.Magnitude
	if horizDist < 0.1 then
		return nil
	end
	local horizDir = horizOffset / horizDist

	-- 1. Dual-height waist & chest line-of-sight check from vehicle center so players never exit through thin walls
	local waistOrigin = refCenter + Vector3.new(0, 1.55, 0)
	local chestOrigin = refCenter + Vector3.new(0, 2.95, 0)
	if Workspace:Raycast(waistOrigin, horizDir * (horizDist + 0.95), exitRayParams) then
		return nil
	end
	if Workspace:Raycast(chestOrigin, horizDir * (horizDist + 0.95), exitRayParams) then
		return nil
	end

	-- 2. Downward floor verification raycast so players NEVER exit into thin air off bridges, ramps, or docks!
	local candXZ = refCenter + horizOffset
	local downOrigin = Vector3.new(candXZ.X, refCenter.Y + 6.2, candXZ.Z)
	local groundHit = Workspace:Raycast(downOrigin, Vector3.new(0, -24.0, 0), exitRayParams)
	if not groundHit then
		return nil
	end
	if groundHit.Normal.Y < 0.55 or groundHit.Position.Y < -8.0 then
		return nil
	end

	-- 3. Overhead headroom verification above the verified ground contact point
	local floorPos = groundHit.Position
	if Workspace:Raycast(floorPos + Vector3.new(0, 0.45, 0), Vector3.new(0, 5.25, 0), exitRayParams) then
		return nil
	end

	-- 4. Radial capsule nudge so the player never spawns clipped into an adjacent curb or wall edge
	local safeX = floorPos.X
	local safeZ = floorPos.Z
	local safeY = floorPos.Y + soleClearanceY
	local capsuleCenter = Vector3.new(safeX, safeY, safeZ)
	for _, pushDir in ipairs(EXIT_RADIAL_PUSH_DIRS) do
		local sideHit = Workspace:Raycast(capsuleCenter, pushDir * 1.05, exitRayParams)
		if sideHit and sideHit.Distance < 1.05 then
			local pushOut = (1.08 - sideHit.Distance)
			safeX -= pushDir.X * pushOut
			safeZ -= pushDir.Z * pushOut
		end
	end

	-- Re-verify floor Y if nudged horizontally off a curb lip
	local reFloorHit = Workspace:Raycast(Vector3.new(safeX, safeY + 2.5, safeZ), Vector3.new(0, -8.5, 0), exitRayParams)
	if reFloorHit and reFloorHit.Normal.Y >= 0.55 then
		safeY = math.max(safeY, reFloorHit.Position.Y + soleClearanceY)
	end

	return Vector3.new(safeX, safeY, safeZ)
end

local function computeSafeDoorExitCFrame(char: Model, hrp: BasePart, seatPart: BasePart?, vehModel: Model?): CFrame
	local refPart: BasePart = (vehModel and (vehModel.PrimaryPart or (vehModel:FindFirstChild("Chassis") :: BasePart?)))
		or seatPart
		or hrp
	local hum = char:FindFirstChildOfClass("Humanoid")
	local soleClearanceY = (if hum then getCharacterSoleOffset(hum, hrp) else 3.0) + 0.18

	local filter: { Instance } = { char }
	if vehModel then
		table.insert(filter, vehModel)
	elseif seatPart then
		table.insert(filter, seatPart)
	end
	for _, folderName in ipairs(NON_COLLIDE_VFX_FOLDER_NAMES) do
		local f = Workspace:FindFirstChild(folderName)
		if f then
			table.insert(filter, f)
		end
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
	local halfH = math.max(1.6, refPart.Size.Y * 0.5)
	local halfL = math.max(3.5, refPart.Size.Z * 0.5)
	local sideOffset = halfW + 3.8
	local rearOffset = halfL + 3.9
	local refPos = refPart.Position

	-- Prioritized ground-verified exit candidates: Left Door -> Right Door -> Left-Rear -> Right-Rear -> Rear -> Front
	local exitPos: Vector3? = tryValidateExitCandidate(refPos, -flatRight * sideOffset, soleClearanceY)
	if not exitPos then
		exitPos = tryValidateExitCandidate(refPos, flatRight * sideOffset, soleClearanceY)
	end
	if not exitPos then
		exitPos = tryValidateExitCandidate(refPos, -flatRight * (sideOffset * 0.85) - flatLook * (halfL * 0.78), soleClearanceY)
	end
	if not exitPos then
		exitPos = tryValidateExitCandidate(refPos, flatRight * (sideOffset * 0.85) - flatLook * (halfL * 0.78), soleClearanceY)
	end
	if not exitPos then
		exitPos = tryValidateExitCandidate(refPos, -flatLook * rearOffset, soleClearanceY)
	end
	if not exitPos then
		exitPos = tryValidateExitCandidate(refPos, flatLook * rearOffset, soleClearanceY)
	end

	-- Roof emergency fallback ONLY if all 6 perimeter spots are completely walled-in or hanging over void
	local finalPos: Vector3
	if exitPos then
		finalPos = exitPos
	else
		local roofCandidate = refPos + Vector3.new(0, halfH + soleClearanceY + 0.65, 0)
		local floorBelowCar = Workspace:Raycast(refPos + Vector3.new(0, 2.0, 0), Vector3.new(0, -18.0, 0), exitRayParams)
		if floorBelowCar and not Workspace:Raycast(roofCandidate, Vector3.new(0, 4.0, 0), exitRayParams) then
			finalPos = roofCandidate
		elseif floorBelowCar then
			finalPos = Vector3.new(refPos.X, floorBelowCar.Position.Y + soleClearanceY + 1.5, refPos.Z)
		else
			finalPos = roofCandidate
		end
	end

	exitRayParams.FilterDescendantsInstances = {}
	return CFrame.lookAt(finalPos, finalPos + camFlatLook)
end

local function tryExecuteExitCurrentVehicle(now: number): boolean
	if not isPlayerSeated() or isUiModalBlockingAction() then
		return false
	end
	local sharedLast = tonumber(localPlayer:GetAttribute("LastVehicleEnterExitAt")) or 0
	if (now - sharedLast) < 0.32 then
		return false
	end

	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not char or not hum or not hrp or hum.Health <= 0 then
		return false
	end

	bufferedVehicleActionUntil = 0.0
	bufferedVehicleActionKind = ""
	localPlayer:SetAttribute("LastVehicleEnterExitAt", now)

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
	hrp.AssemblyLinearVelocity = Vector3.new(0, 4.5, 0)

	-- Re-apply door offset after physics/SeatWeld detach tick so DriveSeat TouchTransmitter never re-sits the player
	task.defer(function()
		if char.Parent and hrp.Parent and hum.Parent and hum.Health > 0 then
			hum.Sit = false
			hrp.CFrame = safeExitCF
			hrp.AssemblyLinearVelocity = Vector3.new(0, 3.5, 0)
		end
	end)
	task.delay(0.06, function()
		if char.Parent and hrp.Parent and hum.Parent and hum.Health > 0 and seatPart and hum.SeatPart == seatPart then
			hum.Sit = false
			hum.Jump = true
			hum:ChangeState(Enum.HumanoidStateType.Jumping)
			hrp.CFrame = safeExitCF
			hrp.AssemblyLinearVelocity = Vector3.new(0, 4.5, 0)
		end
	end)

	return true
end

local function exitCurrentVehicleCleanly()
	local now = os.clock()
	if not tryExecuteExitCurrentVehicle(now) then
		bufferedVehicleActionKind = "ExitVehicle"
		bufferedVehicleActionUntil = now + INPUT_BUFFER_WINDOW
	end
end

local function tryExecuteEnterNearestVehicle(now: number): boolean
	if isPlayerSeated() or isUiModalBlockingAction() then
		return false
	end
	-- Do NOT hijack/enter a parked car when pressing [E] at a 3D Booth ProximityPrompt!
	if isNonVehicleProximityPromptActive() then
		return false
	end

	local sharedLast = tonumber(localPlayer:GetAttribute("LastVehicleEnterExitAt")) or 0
	if (now - sharedLast) < 0.35 then
		return false
	end

	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp or not hum or hum.Health <= 0 then
		return false
	end
	if isTemporarilyReloadOrRecoveryGated(hum) then
		return false
	end

	local nearest = findNearestVehicle(hrp.Position, ENTER_VEHICLE_RANGE)
	if nearest then
		bufferedVehicleActionUntil = 0.0
		bufferedVehicleActionKind = ""
		localPlayer:SetAttribute("LastVehicleEnterExitAt", now)
		local enterRemote = getRemoteEvent("EnterNearestVehicle")
		if enterRemote then
			enterRemote:FireServer(nearest)
		end
		return true
	end
	return false
end

local function tryEnterOrHijackNearestVehicle()
	if isNonVehicleProximityPromptActive() then
		return
	end
	local now = os.clock()
	if not tryExecuteEnterNearestVehicle(now) then
		bufferedVehicleActionKind = "EnterNearest"
		bufferedVehicleActionUntil = now + INPUT_BUFFER_WINDOW
	end
end

local function trySummonPersonalVehicle(): boolean
	if isUiModalBlockingAction() then
		return false
	end
	local now = os.clock()
	local sharedLast = tonumber(localPlayer:GetAttribute("LastVehicleSummonAt")) or 0
	if (now - lastSummonAt) < SUMMON_COOLDOWN or (now - sharedLast) < 0.95 then
		return false
	end
	bufferedVehicleActionUntil = 0.0
	bufferedVehicleActionKind = ""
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
		return true
	end
	return false
end

local function tryExecuteToggleVehicleOrFoot(now: number): boolean
	if isUiModalBlockingAction() then
		return false
	end
	if isPlayerSeated() then
		return tryExecuteExitCurrentVehicle(now)
	end

	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hum and isTemporarilyReloadOrRecoveryGated(hum) then
		return false
	end

	-- On foot: hop directly into nearby parked personal Defender Vehicle if right next to us, else summon & auto-sit!
	local equipped = tostring(
		localPlayer:GetAttribute("EquippedVehicle")
			or localPlayer:GetAttribute("SelectedVehicle")
			or "Compact"
	)
	if hrp then
		local nearbyOwned = findNearbyOwnedEquippedVehicle(hrp.Position, equipped, 16)
		if nearbyOwned then
			local sharedLast = tonumber(localPlayer:GetAttribute("LastVehicleEnterExitAt")) or 0
			if (now - sharedLast) >= 0.32 then
				bufferedVehicleActionUntil = 0.0
				bufferedVehicleActionKind = ""
				localPlayer:SetAttribute("LastVehicleEnterExitAt", now)
				local enterRemote = getRemoteEvent("EnterNearestVehicle")
				if enterRemote then
					enterRemote:FireServer(nearbyOwned)
					task.delay(0.28, function()
						if not isPlayerSeated() and not isUiModalBlockingAction() then
							trySummonPersonalVehicle()
						end
					end)
					return true
				end
			else
				return false
			end
		end
	end

	return trySummonPersonalVehicle()
end

local function toggleVehicleOrFootMode()
	local now = os.clock()
	if not tryExecuteToggleVehicleOrFoot(now) then
		bufferedVehicleActionKind = "ToggleVehicleFoot"
		bufferedVehicleActionUntil = now + INPUT_BUFFER_WINDOW
	end
end

;(shared :: any).WODComputeSafeVehicleExitCFrame = computeSafeDoorExitCFrame
;(shared :: any).WODRequestCleanVehicleExit = exitCurrentVehicleCleanly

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

-- Super Jump (Double-Jump in mid-air) & Responsive Mid-Dash Jump Cancel with Momentum Launch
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

	local now = os.clock()

	-- Responsive Mid-Dash Jump Cancel: release LinearVelocity lock and carry horizontal dash momentum into jump!
	if isDodging and (now - dodgeStartTime) >= 0.035 then
		local curVel = hrp.AssemblyLinearVelocity
		local horiz = Vector3.new(curVel.X, 0, curVel.Z)
		local carryMag = math.clamp(horiz.Magnitude * 0.90, currentDodgeExitSpeed, 43.0)
		local launchDir = if horiz.Magnitude > 0.5 then horiz.Unit else dodgeDirection
		local launchHoriz = launchDir * carryMag

		clearActiveDodgeState(false)
		smoothedSpeed = math.max(smoothedSpeed, math.min(carryMag, SPRINT_SPEED * 1.18))
		postDashCarryUntil = now + 0.26
		hum:ChangeState(Enum.HumanoidStateType.Jumping)
		hrp.AssemblyLinearVelocity = Vector3.new(launchHoriz.X, math.max(curVel.Y, BASE_JUMP_POWER * 1.03), launchHoriz.Z)
		return
	end

	local state = hum:GetState()
	local isAir = (state == Enum.HumanoidStateType.Freefall or state == Enum.HumanoidStateType.Jumping)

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

	-- Service 120ms buffered vehicle-interact & evade-dash inputs as soon as landing/reload/cooldown clears
	if bufferedVehicleActionUntil > 0.0 then
		if now <= bufferedVehicleActionUntil then
			if bufferedVehicleActionKind == "ExitVehicle" then
				tryExecuteExitCurrentVehicle(now)
			elseif bufferedVehicleActionKind == "EnterNearest" then
				tryExecuteEnterNearestVehicle(now)
			elseif bufferedVehicleActionKind == "ToggleVehicleFoot" then
				tryExecuteToggleVehicleOrFoot(now)
			end
		else
			bufferedVehicleActionUntil = 0.0
			bufferedVehicleActionKind = ""
		end
	end

	if isPlayerSeated() then
		bufferedDodgeUntil = 0.0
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
		bufferedDodgeUntil = 0.0
		if isDodging or dodgeGraceEndTime > 0 then
			clearActiveDodgeState(true)
		end
		setOnFootSprintingAttr(false)
		return
	end

	if bufferedDodgeUntil > 0.0 then
		if now <= bufferedDodgeUntil then
			if not isDodging then
				tryExecuteDodgeRoll(now)
			end
		else
			bufferedDodgeUntil = 0.0
		end
	end

	if hum.MaxSlopeAngle < MAX_SLOPE_ANGLE then
		hum.MaxSlopeAngle = MAX_SLOPE_ANGLE
	end

	if isDodging then
		local dashElapsed = now - dodgeStartTime
		local fireNow = isWeaponFireInputActive()
		if not fireNow then
			fireHeldAtDashStart = false
		end

		-- Responsive Mid-Dash Cancel into Weapon Fire (when pressing Fire mid-dash) or Jump state
		local midDashFireCancel = (dashElapsed >= 0.055) and fireNow and (not fireHeldAtDashStart)
		local midDashJumpState = (dashElapsed >= 0.035) and (hum:GetState() == Enum.HumanoidStateType.Jumping)

		if midDashFireCancel or midDashJumpState then
			local curVel = hrp.AssemblyLinearVelocity
			local curHorizMag = Vector3.new(curVel.X, 0, curVel.Z).Magnitude
			clearActiveDodgeState(false)
			smoothedSpeed = math.max(smoothedSpeed, math.clamp(curHorizMag * 0.85, currentDodgeExitSpeed, 36.0))
			postDashCarryUntil = now + POST_DASH_CARRY_DURATION
		elseif now < dodgeEndTime then
			-- Smooth cubic Hermite burst curve (55..67 -> dynamic sprint/walk carry over 0.24s; zero velocity cliff!)
			local t = math.clamp(dashElapsed / DODGE_DURATION, 0.0, 1.0)
			local hermiteEase = t * t * (3.0 - 2.0 * t)
			local curveSpeed = currentDodgePeakSpeed + (currentDodgeExitSpeed - currentDodgePeakSpeed) * hermiteEase
			local safeHorizVel, stepBoostVy, blockedByWall = computeWallSafeDodgeVelocity(
				char,
				hum,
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
				local nextVy = if stepBoostVy > 0.0 then math.max(currentVel.Y, stepBoostVy) else currentVel.Y
				hrp.AssemblyLinearVelocity = Vector3.new(safeHorizVel.X, nextVy, safeHorizVel.Z)
				return
			end
		else
			clearActiveDodgeState(false)
		end
	end

	-- Smooth tactical sprint momentum curve incorporating VestMoveBonus, DashThrusters & Post-Dash Momentum Carry
	local isAdsNow = (localPlayer:GetAttribute("IsAimingDownSights") == true)
	local kbSprint = not UserInputService:GetFocusedTextBox()
		and (UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift))
	local gamepadSprint = UserInputService.GamepadEnabled
		and UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonL3)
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

	local moveMult = 1.0 + getVestMoveBonusRatio() + getDashThrustersLevel() * 0.004
	local effectiveWalk = WALK_SPEED * moveMult
	local effectiveSprint = SPRINT_SPEED * moveMult

	local moving = moveMag > 0.05
	currentTargetSpeed = if isAdsNow
		then (effectiveWalk * 0.86)
		elseif onFootSprinting then effectiveSprint
		elseif (isSprinting and moving) then effectiveSprint
		else effectiveWalk

	local decelRate = if now < postDashCarryUntil then POST_DASH_DECEL_RESPONSE else SPRINT_DECEL_RESPONSE
	local responseRate = if currentTargetSpeed > smoothedSpeed then SPRINT_ACCEL_RESPONSE else decelRate
	smoothedSpeed += (currentTargetSpeed - smoothedSpeed) * (1.0 - math.exp(-responseRate * dt))
	if math.abs(currentTargetSpeed - smoothedSpeed) < 0.05 then
		smoothedSpeed = currentTargetSpeed
	end

	hum.WalkSpeed = smoothedSpeed

	if moveMag > 0.14 then
		applySmoothCurbStepUp(char, hum, hrp, moveDir, smoothedSpeed * math.min(1.0, moveMag), now)
	end
end)

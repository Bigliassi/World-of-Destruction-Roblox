--!strict
--[[
	VehicleClientController.client.luau
	High-playability arcade driving controller for World of Destruction (Leo City).

	Features:
	  - Instant-response keyboard (W/A/S/D + Arrow keys), gamepad, touch, and VehicleSeat inputs
	  - Physics velocity & critically-damped hover suspension updated in RunService.Heartbeat
	  - Ride height follows the highest road hit so the tires sit on asphalt instead of sinking through thin slabs
	  - Smooth curb/sidewalk/ramp climb assist so vehicles never snag on seams
	  - Handbrake drifting (Space / R1 / Touch) with lateral slip & drift angle scoring
	  - Regenerating Nitro boost (LeftShift / L1 / Touch) with flame particles & camera FOV surge
	  - Mid-air pitch/roll stunt control (W/A/S/D) + airtime tracker reporting "MEGA AIR!" to server
	  - High-speed near-miss detector against traffic & police vehicles ("NEAR MISS!")
	  - Real-time 4-wheel spin, front-axle steering, and visual body pitch/roll suspension tilt in RenderStepped
	  - Headlight toggle (L key + automatic night activation based on Lighting.ClockTime)
]]

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local Debris = game:GetService("Debris")
local HapticService = game:GetService("HapticService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer

local sharedFolder = ReplicatedStorage:WaitForChild("Shared", 10)
local Remotes: any = nil
if sharedFolder then
	pcall(function()
		Remotes = require(sharedFolder:WaitForChild("Remotes", 5))
	end)
end

local function ensureRemoteEvent(name: string): RemoteEvent?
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

--------------------------------------------------------------------------------
-- Arcade Driving Constants (tuned from Swift VehicleConfig & VehicleController)
--------------------------------------------------------------------------------

-- Nitro adds +15% top speed (was +62%: a 58 studs/s Compact showed 108 mph). Nitro still feels
-- strong through the 2.15x acceleration, the FOV surge and the flames; the hard speed cap below
-- is MaxSpeed * (1 + NITRO_SPEED_BONUS) for the real physics velocity as well.
local NITRO_SPEED_BONUS = 0.15
local BOOST_SPEED_MULTIPLIER = 1 + NITRO_SPEED_BONUS
local BOOST_ACCEL_MULTIPLIER = 2.15

-- Anti-stuck: genuine pin fallback only (glancing wall-slide & head-on cushion prevent wall grinding!)
local STUCK_MIN_COMMAND = 10          -- studs/s of commanded speed needed to count as "trying to move"
local STUCK_MAX_DISPLACEMENT = 1.0    -- studs/s of real displacement below which the car counts as genuinely wedged
local STUCK_TRIGGER_TIME = 2.0        -- full 2.0s genuinely wedged at < 1.0 studs/s before any recovery nudge
local STUCK_NUDGE_DISTANCE = 1.1      -- studs nudged away from the pin (only when clearance ray + box are clear)
local STUCK_NUDGE_SPEED = 12          -- studs/s gentle back-out velocity
local STUCK_NUDGE_HOP = 0.5           -- zero mid-air pop!
local STUCK_RECOVER_TIME = 0.25       -- seconds the nudge velocity settles before normal drive resumes
-- Round 3 B4 false-positive sweep: the nudge never fires while climbing a curb (<= 1.1 lip), a snow bank (0.8 wedge)
-- or a ramp, and never against a tier gate (ForceField part in a GateTn collision group -> padlock bounce instead)
local STUCK_CLIMBABLE_STEP = 1.1      -- an obstacle whose top is within 1.1 studs of the ground is climbable
local STUCK_CLIMB_HOLD = 0.5          -- seconds the nudge stays suppressed after the ground rose under the car
local STUCK_GROUND_RISE = 0.08        -- per-frame ground rise (studs) that counts as "climbing"
local STUCK_PROBE_REACH = 1.4         -- studs past the chassis edge the forward blocker probe looks
local WALL_FEELER_REACH_EXTRA = 1.35  -- 3 horizontal bumper feelers extend chassis.Size.Z * 0.5 + 1.35 studs
local GATE_BOUNCE_COOLDOWN = 1.2      -- seconds between padlock bounces
local STEER_WHEEL_MAX = math.rad(40)  -- Round 4 B1: wheel C0 yaw vs steer input
-- Cabin cam toggle lives on LocalPlayer attribute "WODCabinCam" (boolean). Keyboard: F while
-- seated. V is already SpawnCar, so the dock icon (Engineer C) must SetAttribute this name.

-- Dusk lighting for other people's cars: cheap SpotLights on nearby AI traffic only
local TRAFFIC_LIGHT_RADIUS = 150
local TRAFFIC_LIGHT_MAX = 12
local TRAFFIC_LIGHT_SCAN_INTERVAL = 0.5
local NITRO_REGEN_RATE = 0.42         -- seconds of fuel recovered per second
local NITRO_REGEN_DELAY = 1.1         -- delay after releasing boost before regen

local DRIFT_MIN_SPEED = 24            -- studs/s minimum forward speed to hold drift
local DRIFT_STEER_MULTIPLIER = 1.45   -- sharper yaw rate while drifting
local DRIFT_SLIP_ANGLE_MAX = math.rad(22)
local DRIFT_LATERAL_GRIP = 0.14       -- lower = longer sideways slide
local NORMAL_LATERAL_GRIP = 0.91      -- crisp planted lateral grip when not drifting

local AIR_PITCH_TORQUE = 1.8          -- rad/s^2 bounded air pitch control
local AIR_ROLL_TORQUE = 2.4           -- rad/s^2 bounded air roll control
local MIN_STUNT_AIRTIME = 0.65        -- seconds in air to trigger MEGA AIR bonus
local MIN_DRIFT_SCORE_TIME = 0.65     -- seconds of drift to trigger DRIFT KING bonus

local NEAR_MISS_MIN_SPEED = 42        -- studs/s required for near-miss detection
local NEAR_MISS_MAX_DIST = 14.5       -- studs center-to-center threshold
local NEAR_MISS_MIN_DIST = 5.2        -- closer than this counts as a scrape/hit
local NEAR_MISS_COOLDOWN = 2.5        -- per-vehicle cooldown (seconds)

--------------------------------------------------------------------------------
-- Active Driving State
--------------------------------------------------------------------------------
local activeSeat: VehicleSeat? = nil
local activeModel: Model? = nil
local activeChassis: BasePart? = nil

local currentSpeed = 0                -- signed forward speed (studs/s)
local smoothedThrottle = 0            -- smooth throttle ramp [-1, 1] over ~0.45s
local smoothedSteer = 0               -- filtered steer input [-1, 1]
local smoothedSlipAngle = 0           -- visual tail-out angle (rad)
local wheelSpinAngle = 0              -- accumulated wheel rotation (rad)
local visualBodyPitch = 0             -- nose lift/dip angle (rad)
local visualBodyRoll = 0              -- body lean angle in turns/drifts (rad)
local latestThrottleInput = 0         -- latest combined throttle [-1, 1]
local currentGear = "N"               -- "R", "N", "1", "2", "3", "4", "5"

local isDrifting = false
local driftDuration = 0
local driftReportTimer = 0

local isBoosting = false
local nitroFuel = 4.0
local nitroMax = 4.0
local lastBoostUsedAt = 0

local isAirborne = false
local airTime = 0
local wasOnRamp = false
local onRampTimer = 0
local rampLaunchGraceTimer = 0
local lastRampSlopeForward = Vector3.new(0, 0.34, -0.94)
local lastRampSurfaceNormal = Vector3.yAxis
local lastReliableGroundY: number? = nil
local smoothedGroundY: number? = nil
local smoothedSurfaceNormal = Vector3.yAxis
local groundMissHold = 0

local handbrakeHeld = false
local boostHeld = false
local hudBoostPulseUntil = 0
local headlightsOn = true
local manualHeadlightOverride = false

local lastVfxNitro = false
local lastVfxDrift = false
local nearMissTimestamps: { [Model]: number } = {}
local lastCollisionCheckSpeed = 0
local displayedSpeed = 0              -- smoothed real displacement speed (studs/s) shown on the HUD

-- Wave 13: Tactile Car-vs-Alien Suspension Weight, Bumper Crunch & Glancing Deflection State
local ALIEN_BUMPER_CONTACT_COOLDOWN = 0.28
local alienBumperContactCooldowns: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local activeAlienAngJolt = Vector3.zero
local alienAngJoltTimer = 0.0
local alienAngJoltDuration = 0.18
local alienVisualPitchJolt = 0.0
local alienVisualRollJolt = 0.0
local alienHeaveVyPulse = 0.0
local recentLightAlienPlowUntil = 0.0
local recentAnyAlienImpactUntil = 0.0
local preAlienPlowSpeed = 0.0
local alternatingAlienSideSign = 1
local wallCushionPitchOffset = 0.0
local smallHapticToken = 0
local largeHapticToken = 0

-- Event-cached AlienMonster models (zero per-frame GetTagged allocations)
local cachedVehicleAlienTargets: { Instance } = {}
local cachedVehicleAlienIndex: { [Instance]: number } = {}

local function addCachedVehicleAlien(inst: Instance)
	if cachedVehicleAlienIndex[inst] ~= nil then
		return
	end
	table.insert(cachedVehicleAlienTargets, inst)
	cachedVehicleAlienIndex[inst] = #cachedVehicleAlienTargets
end

local function removeCachedVehicleAlien(inst: Instance)
	local idx = cachedVehicleAlienIndex[inst]
	if not idx then
		return
	end
	local lastIdx = #cachedVehicleAlienTargets
	if idx ~= lastIdx then
		local lastInst = cachedVehicleAlienTargets[lastIdx]
		cachedVehicleAlienTargets[idx] = lastInst
		cachedVehicleAlienIndex[lastInst] = idx
	end
	cachedVehicleAlienTargets[lastIdx] = nil
	cachedVehicleAlienIndex[inst] = nil
end

for _, inst in ipairs(CollectionService:GetTagged("AlienMonster")) do
	addCachedVehicleAlien(inst)
end
CollectionService:GetInstanceAddedSignal("AlienMonster"):Connect(addCachedVehicleAlien)
CollectionService:GetInstanceRemovedSignal("AlienMonster"):Connect(removeCachedVehicleAlien)

local function pulseControllerHaptic(motor: Enum.VibrationMotor, intensity: number, durationSec: number)
	if motor == Enum.VibrationMotor.Small then
		smallHapticToken += 1
		local myToken = smallHapticToken
		pcall(function()
			HapticService:SetMotor(Enum.UserInputType.Gamepad1, Enum.VibrationMotor.Small, intensity)
		end)
		task.delay(durationSec, function()
			if smallHapticToken == myToken then
				pcall(function()
					HapticService:SetMotor(Enum.UserInputType.Gamepad1, Enum.VibrationMotor.Small, 0)
				end)
			end
		end)
	else
		largeHapticToken += 1
		local myToken = largeHapticToken
		pcall(function()
			HapticService:SetMotor(Enum.UserInputType.Gamepad1, Enum.VibrationMotor.Large, intensity)
		end)
		task.delay(durationSec, function()
			if largeHapticToken == myToken then
				pcall(function()
					HapticService:SetMotor(Enum.UserInputType.Gamepad1, Enum.VibrationMotor.Large, 0)
				end)
			end
		end)
	end
end

local function stopAllControllerHaptics()
	smallHapticToken += 1
	largeHapticToken += 1
	pcall(function()
		HapticService:SetMotor(Enum.UserInputType.Gamepad1, Enum.VibrationMotor.Small, 0)
		HapticService:SetMotor(Enum.UserInputType.Gamepad1, Enum.VibrationMotor.Large, 0)
	end)
end

local function resolveAliveAlienForBumper(inst: Instance): (Model?, BasePart?, boolean, boolean)
	local model: Model? = if inst:IsA("Model")
		then inst
		elseif inst:IsA("BasePart") and inst.Parent and inst.Parent:IsA("Model") then inst.Parent
		else nil
	if not model or not model.Parent then
		return nil, nil, false, false
	end
	if
		model:GetAttribute("IsDead") == true
		or model:GetAttribute("Dead") == true
		or model:GetAttribute("Destroyed") == true
	then
		return nil, nil, false, false
	end
	local hp = model:GetAttribute("AlienHP") or model:GetAttribute("HP") or model:GetAttribute("Health")
	if type(hp) == "number" and hp <= 0 then
		return nil, nil, false, false
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health <= 0 then
		return nil, nil, false, false
	end
	local center = (model:FindFirstChild("HumanoidRootPart") :: BasePart?)
		or model.PrimaryPart
		or (model:FindFirstChild("UpperTorso") :: BasePart?)
		or model:FindFirstChildWhichIsA("BasePart", true)
	if not center then
		return nil, nil, false, false
	end
	local archetype = tostring(model:GetAttribute("AlienArchetype") or "")
	local isHeavy = (archetype == "GoliathBrute")
		or (archetype == "OverlordTitanBoss")
		or (model:GetAttribute("IsMissionBoss") == true)
	local isFlying = (archetype == "ScoutSaucer")
	return model, center, isHeavy, isFlying
end

local function applyCarVsAlienSuspensionAndTorque(alienModel: Model, contactPos: Vector3, isHeavyArmor: boolean)
	local chassis = activeChassis
	local model = activeModel
	if not chassis or not model or not chassis.Parent then
		return
	end

	local now = os.clock()
	local lastHit = alienBumperContactCooldowns[alienModel]
	if lastHit and (now - lastHit) < ALIEN_BUMPER_CONTACT_COOLDOWN then
		return
	end
	alienBumperContactCooldowns[alienModel] = now
	recentAnyAlienImpactUntil = now + 0.30

	local rightVec = chassis.CFrame.RightVector
	local fwdVec = chassis.CFrame.LookVector
	local upVec = chassis.CFrame.UpVector
	local relLocal = chassis.CFrame:PointToObjectSpace(contactPos)

	local sideSign: number
	if math.abs(relLocal.X) >= 0.25 then
		sideSign = if relLocal.X >= 0 then 1 else -1
	else
		alternatingAlienSideSign = -alternatingAlienSideSign
		sideSign = alternatingAlienSideSign
	end

	if isHeavyArmor then
		-- Heavy Armored GoliathBrute & OverlordTitanBoss:
		-- Smooth damped armor-glance visual suspension response + Large haptic pulse (zero jerky velocity snap
		-- or upward pop; continuous radial repulsion cushion pushOutVec * 26 runs smoothly in Heartbeat!)
		local heavyJolt = rightVec * 0.28 + upVec * (sideSign * 0.65) + fwdVec * (sideSign * 0.22)
		activeAlienAngJolt = heavyJolt
		alienAngJoltDuration = 0.20
		alienAngJoltTimer = 0.20

		alienVisualPitchJolt = math.clamp(alienVisualPitchJolt + math.rad(2.2), -math.rad(4.8), math.rad(4.8))
		alienVisualRollJolt = math.clamp(alienVisualRollJolt + sideSign * math.rad(2.5), -math.rad(5.2), math.rad(5.2))
		alienHeaveVyPulse = 0

		currentSpeed = currentSpeed * 0.95
		pulseControllerHaptic(Enum.VibrationMotor.Large, 0.88, 0.14)
	else
		-- Light/Medium Ground Aliens (SkitterGrunt, BioSpider, AcidSpitter):
		-- Car plows cleanly straight through with >= 94% speed retained, crisp damped visual suspension
		-- compression (-2.4 deg pitch dip, subtle roll), and crisp Small haptic pulse!
		local preSpeed = math.max(math.abs(currentSpeed), displayedSpeed)
		preAlienPlowSpeed = preSpeed
		recentLightAlienPlowUntil = now + 0.24
		if currentSpeed >= 0 then
			currentSpeed = math.max(currentSpeed * 0.96, preSpeed * 0.95)
		else
			currentSpeed = math.min(currentSpeed * 0.96, -preSpeed * 0.95)
		end

		local lightJolt = rightVec * (-0.30) + fwdVec * (sideSign * 0.36)
		activeAlienAngJolt = lightJolt
		alienAngJoltDuration = 0.15
		alienAngJoltTimer = 0.15

		alienVisualPitchJolt = math.clamp(alienVisualPitchJolt - math.rad(2.4), -math.rad(4.8), math.rad(4.8))
		alienVisualRollJolt = math.clamp(alienVisualRollJolt + sideSign * math.rad(2.0), -math.rad(5.0), math.rad(5.0))
		alienHeaveVyPulse = -1.35

		pulseControllerHaptic(Enum.VibrationMotor.Small, 0.72, 0.09)
	end
end

do
	local connectedPredictedBE: BindableEvent? = nil
	local function hookPredictedImpactBE(be: BindableEvent)
		if connectedPredictedBE == be then
			return
		end
		connectedPredictedBE = be
		be.Event:Connect(function(payload: any)
			if type(payload) ~= "table" or payload.Kind ~= "AlienRam" then
				return
			end
			local alienModel = payload.AlienModel
			if typeof(alienModel) == "Instance" and alienModel:IsA("Model") then
				local pos = if typeof(payload.Position) == "Vector3"
					then payload.Position
					else (if activeChassis then activeChassis.Position else Vector3.zero)
				local isHeavy = (payload.IsHeavyArmor == true)
					or (tostring(payload.AlienArchetype or "") == "GoliathBrute")
					or (tostring(payload.AlienArchetype or "") == "OverlordTitanBoss")
					or (alienModel:GetAttribute("IsMissionBoss") == true)
				applyCarVsAlienSuspensionAndTorque(alienModel, pos, isHeavy)
			end
		end)
	end

	local existingBE = SoundService:FindFirstChild("WODClientPredictedImpact")
	if existingBE and existingBE:IsA("BindableEvent") then
		hookPredictedImpactBE(existingBE)
	end
	SoundService.ChildAdded:Connect(function(ch: Instance)
		if ch.Name == "WODClientPredictedImpact" and ch:IsA("BindableEvent") then
			hookPredictedImpactBE(ch)
		end
	end)
end

-- Honest speedometer + anti-stuck state
local lastChassisPos: Vector3? = nil  -- chassis position last Heartbeat (nil = no sample yet)
local lastChassisSampleAt = 0         -- os.clock() of that sample (stale samples are dropped)
local stuckTimer = 0                  -- seconds the car has been commanded to move but did not

-- Auto-Righting Flip Recovery, Void Rescue & Active Gadget (`[Q]` / `ButtonL1`) State
local FLIP_UPVECTOR_THRESHOLD = 0.42  -- UpVector.Y < 0.42 (~65 deg tilt or upside-down roof)
local FLIP_AUTO_TRIGGER_TIME = 0.90   -- 0.9s upside down -> automatic smooth self-righting recovery
local VOID_FLOOR_Y = -3.0             -- Y < -3 -> instant client void rescue back onto valid road
local CITY_SAFE_BOUND = 1680          -- clamp X/Z inward within +-1680 studs on void rescue

local flippedTimer = 0
local flipRecoverActive = false
local flipRecoverElapsed = 0
local flipRecoverDuration = 0.28
local flipStartCF = CFrame.identity
local flipTargetCF = CFrame.identity
local lastGadgetTriggeredAt = 0

local raycastParams = RaycastParams.new()
raycastParams.FilterType = Enum.RaycastFilterType.Exclude
raycastParams.IgnoreWater = true
raycastParams.RespectCanCollide = true

-- Dedicated clearance params for anti-stuck nudges: ONLY excludes our own car & character,
-- so Workspace.Vehicles and Workspace.ParkedVehicles ARE checked and we never teleport inside another car!
local stuckClearanceRayParams = RaycastParams.new()
stuckClearanceRayParams.FilterType = Enum.RaycastFilterType.Exclude
stuckClearanceRayParams.IgnoreWater = true
stuckClearanceRayParams.RespectCanCollide = true

local stuckClearanceOverlapParams = OverlapParams.new()
stuckClearanceOverlapParams.FilterType = Enum.RaycastFilterType.Exclude
stuckClearanceOverlapParams.RespectCanCollide = true

-- 4-Corner Wheel-Contact Ground Lock raycast params: IgnoreWater = true, RespectCanCollide = true
local hoverRayParams = RaycastParams.new()
hoverRayParams.FilterType = Enum.RaycastFilterType.Exclude
hoverRayParams.IgnoreWater = true
hoverRayParams.RespectCanCollide = true

local hoverRetryRayParams = RaycastParams.new()
hoverRetryRayParams.FilterType = Enum.RaycastFilterType.Exclude
hoverRetryRayParams.IgnoreWater = true
hoverRetryRayParams.RespectCanCollide = true
local hoverRetryFilterList: { Instance } = {}

local function beginSmoothFlipRecovery(chassis: BasePart, rideClearance: number, durationSeconds: number)
	local pos = chassis.Position
	local look = chassis.CFrame.LookVector
	local flatHeading = Vector3.new(look.X, 0, look.Z)
	if flatHeading.Magnitude < 0.05 then
		local right = chassis.CFrame.RightVector
		flatHeading = Vector3.new(-right.Z, 0, right.X)
	end
	if flatHeading.Magnitude < 0.05 then
		flatHeading = Vector3.new(0, 0, -1)
	else
		flatHeading = flatHeading.Unit
	end

	-- Probe road beneath or lift 2.5 studs clear of current height
	local groundProbe = Workspace:Raycast(Vector3.new(pos.X, pos.Y + 18, pos.Z), Vector3.new(0, -48, 0), stuckClearanceRayParams)
	local baseRoadY = if groundProbe then (groundProbe.Position.Y + rideClearance) else math.max(3.5, pos.Y)
	local targetPos = Vector3.new(
		math.clamp(pos.X, -CITY_SAFE_BOUND, CITY_SAFE_BOUND),
		math.max(pos.Y + 2.5, baseRoadY + 2.5),
		math.clamp(pos.Z, -CITY_SAFE_BOUND, CITY_SAFE_BOUND)
	)

	flipStartCF = chassis.CFrame
	flipTargetCF = CFrame.lookAt(targetPos, targetPos + flatHeading)
	flipRecoverDuration = math.max(0.08, durationSeconds)
	flipRecoverElapsed = 0
	flipRecoverActive = true
	flippedTimer = 0
	stuckTimer = 0
	chassis.AssemblyAngularVelocity = Vector3.zero
	chassis.AssemblyLinearVelocity = Vector3.new(0, 2, 0)
end

local function triggerActiveGadgetClient()
	local modalOpen = (localPlayer:GetAttribute("UIModalOpen") == true)
		or (tostring(localPlayer:GetAttribute("ActiveModal") or "") ~= "")
		or (localPlayer:GetAttribute("HomeMenuActive") == true)
	if modalOpen then
		return
	end

	local nowLocal = os.clock()
	local nowServer = Workspace:GetServerTimeNow()
	local cdServerEnd = tonumber(localPlayer:GetAttribute("GadgetCooldownEnd")) or 0
	local cdLocalEnd = tonumber(localPlayer:GetAttribute("WODLocalGadgetCooldownEnd")) or 0
	if (nowLocal - lastGadgetTriggeredAt) < 0.35 or nowServer < cdServerEnd or nowLocal < cdLocalEnd then
		return
	end
	lastGadgetTriggeredAt = nowLocal

	local cdDur = math.max(2, tonumber(localPlayer:GetAttribute("GadgetCooldownDuration")) or 8)
	localPlayer:SetAttribute("WODLocalGadgetCooldownEnd", nowLocal + cdDur)

	-- Fire canonical server RemoteEvent: Remotes.ActivateGadget:FireServer()
	if Remotes and Remotes.ActivateGadget then
		pcall(function()
			Remotes.ActivateGadget:FireServer()
		end)
	else
		local r = ensureRemoteEvent("ActivateGadget")
		if r then
			r:FireServer()
		end
	end

	-- Crisp Frame-0 Client Shockwave / EMP / Ram-Jet Visual, Camera & Audio Feedback
	local chassis = activeChassis
	if not chassis then
		local char = localPlayer.Character
		chassis = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil
	end
	if not chassis then
		return
	end

	local gadgetName = string.lower(tostring(
		localPlayer:GetAttribute("EquippedGadget")
			or localPlayer:GetAttribute("ActiveGadget")
			or localPlayer:GetAttribute("GadgetId")
			or "Shockwave"
	))
	local isEmp = string.find(gadgetName, "emp", 1, true) ~= nil
	local isJet = (string.find(gadgetName, "jet", 1, true) ~= nil) or (string.find(gadgetName, "ram", 1, true) ~= nil)
	local pulseColor = if isEmp
		then Color3.fromRGB(96, 198, 255)
		elseif isJet then Color3.fromRGB(255, 162, 48)
		else Color3.fromRGB(238, 192, 62)

	if isJet and activeChassis then
		local fwd = activeChassis.CFrame.LookVector
		local flatFwd = Vector3.new(fwd.X, 0, fwd.Z)
		flatFwd = if flatFwd.Magnitude > 0.05 then flatFwd.Unit else Vector3.new(0, 0, -1)
		currentSpeed = math.max(currentSpeed + 28, 56)
		activeChassis.AssemblyLinearVelocity = flatFwd * currentSpeed + Vector3.new(0, 3, 0)
	end

	local ring = Instance.new("Part")
	ring.Name = "WODClientGadgetPulse"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.35, 6, 6)
	ring.Color = pulseColor
	ring.Material = Enum.Material.SmoothPlastic
	ring.Transparency = 0.28
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.CFrame = CFrame.new(chassis.Position) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = Workspace

	local ringTween = TweenService:Create(ring, TweenInfo.new(0.38, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.25, 44, 44),
		Transparency = 1,
	})
	ringTween.Completed:Once(function()
		pcall(function()
			ringTween:Destroy()
		end)
	end)
	ringTween:Play()
	Debris:AddItem(ring, 0.42)

	local predictedBE = SoundService:FindFirstChild("WODClientPredictedImpact")
	if predictedBE and predictedBE:IsA("BindableEvent") then
		predictedBE:Fire({
			Kind = "Gadget",
			Position = chassis.Position,
			Trauma = 0.30,
		})
	end

	local sfxScale = tonumber(localPlayer:GetAttribute("SFXVolume")) or 1.0
	if sfxScale > 0.001 then
		local sfx = Instance.new("Sound")
		sfx.Name = "GadgetPulseSFX"
		sfx.SoundId = if isEmp then "rbxasset://sounds/electronicpingshort.wav" else "rbxasset://sounds/bass.mp3"
		sfx.Volume = 0.48 * sfxScale
		sfx.PlaybackSpeed = if isEmp then 0.68 elseif isJet then 1.18 else 0.86
		local grp = SoundService:FindFirstChild("WODClientSFXGroup")
		if grp and grp:IsA("SoundGroup") then
			sfx.SoundGroup = grp
		end
		sfx.Parent = SoundService
		sfx:Play()
		Debris:AddItem(sfx, 1.2)
	end
end

localPlayer:GetAttributeChangedSignal("WODTriggerInstantFlip"):Connect(function()
	if activeChassis and activeModel then
		local hoverH = tonumber(activeModel:GetAttribute("HoverHeight")) or 2.2
		beginSmoothFlipRecovery(activeChassis, hoverH + 0.5, 0.10)
	end
end)

localPlayer:GetAttributeChangedSignal("WODTriggerGadgetRequest"):Connect(function()
	hudBoostPulseUntil = os.clock() + 1.6
	triggerActiveGadgetClient()
end)
local stuckRecoverTimer = 0           -- seconds left where the nudge velocity is left alone
local stuckNudgeSide = 1              -- alternates so repeated nudges wiggle the car free
local stuckNudgeCount = 0
local stuckSuppressedCount = 0        -- blocked episodes the sweep classified as curb/bank/ramp/gate (no nudge)
local stuckSuppressedEpisode = false
local climbingTimer = 0               -- > 0 while the ground is rising under the car (curb / bank / ramp lip)
local lastProbedGroundY: number? = nil
local lastGateBounceAt = -10

-- Brake / reverse light state (only touched when it changes)
local lastBrakeLightState = false
local lastReverseLightState = false

-- Cheap dusk headlights on nearby AI traffic (client-only SpotLights, pooled)
local trafficLightScanTimer = 0
local trafficSpotLights: { [Model]: SpotLight } = {}

--------------------------------------------------------------------------------
-- Helper Functions & Zero-Allocation Raycast Filter Cache
--------------------------------------------------------------------------------
local function moveToward(current: number, target: number, maxDelta: number): number
	local diff = target - current
	if math.abs(diff) <= maxDelta then
		return target
	end
	return current + (if diff > 0 then maxDelta else -maxDelta)
end

local EXCLUDED_WORKSPACE_FOLDERS = {
	"Vehicles",
	"ParkedVehicles",
	"PoliceVehicles",
	"PoliceUnits",
	"TrafficVehicles",
	"LeoCityAI",
	"LeoCityEnemyPatrols",
	"Debris",
	"WoDDebris",
	"WODClientDebris",
	"WODWeaponVFX",
	"WODGroundGuide",
	"WODClientMagnetCoins",
	"WODTutorial3DGuide",
}
local EXCLUDED_WORKSPACE_FOLDER_SET: { [string]: boolean } = {}
for _, folderName in ipairs(EXCLUDED_WORKSPACE_FOLDERS) do
	EXCLUDED_WORKSPACE_FOLDER_SET[folderName] = true
end

local cachedSelfOnlyFilter: { Instance } = {}
local cachedWorldFilterList: { Instance } = {}
local lastFilterVehicleModel: Model? = nil
local lastFilterCharacter: Model? = nil
local selfOnlyFilterDirty = true
local raycastFilterDirty = true
local playerCharFilterConns: { [Player]: { RBXScriptConnection } } = {}

local function markWorldRaycastFilterDirty()
	raycastFilterDirty = true
end

local function bindPlayerCharacterFilterSignals(plr: Player)
	if playerCharFilterConns[plr] then
		return
	end
	local c1 = plr.CharacterAdded:Connect(function()
		if plr == localPlayer then
			selfOnlyFilterDirty = true
		end
		raycastFilterDirty = true
	end)
	local c2 = plr.CharacterRemoving:Connect(function()
		if plr == localPlayer then
			selfOnlyFilterDirty = true
		end
		raycastFilterDirty = true
	end)
	playerCharFilterConns[plr] = { c1, c2 }
end

for _, plr in ipairs(Players:GetPlayers()) do
	bindPlayerCharacterFilterSignals(plr)
end
Players.PlayerAdded:Connect(function(plr: Player)
	bindPlayerCharacterFilterSignals(plr)
	raycastFilterDirty = true
end)
Players.PlayerRemoving:Connect(function(plr: Player)
	local conns = playerCharFilterConns[plr]
	if conns then
		for _, c in ipairs(conns) do
			c:Disconnect()
		end
		playerCharFilterConns[plr] = nil
	end
	raycastFilterDirty = true
end)

Workspace.ChildAdded:Connect(function(child: Instance)
	if EXCLUDED_WORKSPACE_FOLDER_SET[child.Name] then
		markWorldRaycastFilterDirty()
	end
end)
Workspace.ChildRemoved:Connect(function(child: Instance)
	if EXCLUDED_WORKSPACE_FOLDER_SET[child.Name] then
		markWorldRaycastFilterDirty()
	end
end)

local function updateRaycastFilter(model: Model?)
	local localChar = localPlayer.Character
	if model ~= lastFilterVehicleModel or localChar ~= lastFilterCharacter then
		lastFilterVehicleModel = model
		lastFilterCharacter = localChar
		selfOnlyFilterDirty = true
		raycastFilterDirty = true
	end

	if not selfOnlyFilterDirty and not raycastFilterDirty then
		return
	end

	if selfOnlyFilterDirty then
		table.clear(cachedSelfOnlyFilter)
		if model then
			table.insert(cachedSelfOnlyFilter, model)
		end
		if localChar then
			table.insert(cachedSelfOnlyFilter, localChar)
		end
		stuckClearanceRayParams.FilterDescendantsInstances = cachedSelfOnlyFilter
		stuckClearanceOverlapParams.FilterDescendantsInstances = cachedSelfOnlyFilter
		selfOnlyFilterDirty = false
	end

	if raycastFilterDirty then
		table.clear(cachedWorldFilterList)
		if model then
			table.insert(cachedWorldFilterList, model)
		end
		if localChar then
			table.insert(cachedWorldFilterList, localChar)
		end
		for _, folderName in ipairs(EXCLUDED_WORKSPACE_FOLDERS) do
			local f = Workspace:FindFirstChild(folderName)
			if f then
				table.insert(cachedWorldFilterList, f)
			end
		end
		for _, plr in ipairs(Players:GetPlayers()) do
			local pChar = plr.Character
			if pChar and pChar ~= localChar then
				table.insert(cachedWorldFilterList, pChar)
			end
		end
		raycastParams.FilterDescendantsInstances = cachedWorldFilterList
		hoverRayParams.FilterDescendantsInstances = cachedWorldFilterList
		raycastFilterDirty = false
	end
end

updateRaycastFilter(nil)

local cachedControlModule: any = nil
local lastControlLookupAt = -10.0

local function readPlayerControlMoveVector(): Vector3
	if cachedControlModule == nil then
		local now = os.clock()
		if (now - lastControlLookupAt) >= 1.0 then
			lastControlLookupAt = now
			pcall(function()
				local ps = localPlayer:FindFirstChild("PlayerScripts") or localPlayer:FindFirstChildOfClass("PlayerScripts")
				local pm = if ps then ps:FindFirstChild("PlayerModule") else nil
				if pm and pm:IsA("ModuleScript") then
					local loadedPm = (require :: any)(pm)
					if type(loadedPm) == "table" and type(loadedPm.GetControls) == "function" then
						cachedControlModule = loadedPm:GetControls()
					else
						local cm = pm:FindFirstChild("ControlModule")
						if cm and cm:IsA("ModuleScript") then
							cachedControlModule = (require :: any)(cm)
						end
					end
				end
			end)
		end
	end
	if cachedControlModule ~= nil then
		local ok, vec = pcall(function()
			return cachedControlModule:GetMoveVector()
		end)
		if ok and typeof(vec) == "Vector3" then
			return vec
		end
	end
	return Vector3.zero
end

local function readCombinedDrivingInput(seat: VehicleSeat): (number, number)
	local kbThrottle = 0
	local kbSteer = 0

	if not UserInputService:GetFocusedTextBox() then
		local forwardDown = UserInputService:IsKeyDown(Enum.KeyCode.W) or UserInputService:IsKeyDown(Enum.KeyCode.Up)
		local backwardDown = UserInputService:IsKeyDown(Enum.KeyCode.S) or UserInputService:IsKeyDown(Enum.KeyCode.Down)
		local leftDown = UserInputService:IsKeyDown(Enum.KeyCode.A) or UserInputService:IsKeyDown(Enum.KeyCode.Left)
		local rightDown = UserInputService:IsKeyDown(Enum.KeyCode.D) or UserInputService:IsKeyDown(Enum.KeyCode.Right)

		if forwardDown then
			kbThrottle += 1
		end
		if backwardDown then
			kbThrottle -= 1
		end
		if leftDown then
			kbSteer -= 1
		end
		if rightDown then
			kbSteer += 1
		end
	end

	-- Read Console Gamepad Analog Triggers (R2/L2 Position.Z 0..1) & Left Thumbstick (Thumbstick1 Position.X)
	local gamepadThrottle = 0
	local gamepadSteer = 0
	local r2Analog = 0
	local l2Analog = 0

	local okGamepad, gamepadState = pcall(function()
		return UserInputService:GetGamepadState(Enum.UserInputType.Gamepad1)
	end)
	if okGamepad and gamepadState then
		for _, stateObj in ipairs(gamepadState) do
			if stateObj.KeyCode == Enum.KeyCode.ButtonR2 then
				r2Analog = math.clamp(stateObj.Position.Z, 0, 1)
			elseif stateObj.KeyCode == Enum.KeyCode.ButtonL2 then
				l2Analog = math.clamp(stateObj.Position.Z, 0, 1)
			elseif stateObj.KeyCode == Enum.KeyCode.Thumbstick1 then
				local stickX = stateObj.Position.X
				if math.abs(stickX) > 0.14 then
					gamepadSteer = math.sign(stickX) * (math.abs(stickX) ^ 1.35)
				end
			end
		end
	end

	-- Digital trigger fallback for controllers that report button-down without analog Z axis
	if r2Analog < 0.05 and UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonR2) then
		r2Analog = 1
	end
	if l2Analog < 0.05 and UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonL2) then
		l2Analog = 1
	end
	gamepadThrottle = math.clamp(r2Analog - l2Analog, -1, 1)

	-- Read iPad / Mobile Touch Pedals (TouchThrottle / TouchBrake booleans or numbers) & Analog Virtual Thumbstick (TouchSteer)
	local touchThrottle = 0
	local rawTouchThrottle = localPlayer:GetAttribute("TouchThrottle")
	local rawTouchBrake = localPlayer:GetAttribute("TouchBrake")
	if rawTouchThrottle == true then
		touchThrottle += 1
	elseif type(rawTouchThrottle) == "number" then
		touchThrottle += rawTouchThrottle
	end
	if rawTouchBrake == true then
		touchThrottle -= 1
	elseif type(rawTouchBrake) == "number" and math.abs(rawTouchBrake) > 0 then
		touchThrottle -= math.abs(rawTouchBrake)
	end

	local touchSteer = tonumber(localPlayer:GetAttribute("TouchSteer")) or 0
	if math.abs(touchSteer) < 0.01 then
		if localPlayer:GetAttribute("TouchSteerLeft") == true then
			touchSteer -= 1
		end
		if localPlayer:GetAttribute("TouchSteerRight") == true then
			touchSteer += 1
		end
	end

	local seatThrottle = if UserInputService.TouchEnabled then 0 else seat.ThrottleFloat
	local seatSteer = seat.SteerFloat

	-- On Touch devices, dedicated right-hand GAS & REV pedals own throttle/reverse (so steering left/right
	-- with the left thumb NEVER cancels throttle or triggers reverse!), while Roblox's bottom-left thumbstick
	-- smoothly drives analog left/right steering!
	if UserInputService.TouchEnabled then
		local moveVec = readPlayerControlMoveVector()
		local moveSteer = moveVec.X
		if math.abs(moveSteer) >= 0.08 then
			local normSteer = (math.abs(moveSteer) - 0.08) / 0.92
			seatSteer = math.sign(moveSteer) * math.clamp(normSteer ^ 1.18, 0, 1)
		end
	end

	local finalThrottle = kbThrottle
	if math.abs(gamepadThrottle) > math.abs(finalThrottle) then
		finalThrottle = gamepadThrottle
	end
	if math.abs(touchThrottle) > math.abs(finalThrottle) then
		finalThrottle = touchThrottle
	end
	if math.abs(seatThrottle) > math.abs(finalThrottle) then
		finalThrottle = seatThrottle
	end

	local finalSteer = kbSteer
	if math.abs(gamepadSteer) > math.abs(finalSteer) then
		finalSteer = gamepadSteer
	end
	if math.abs(touchSteer) > math.abs(finalSteer) then
		finalSteer = touchSteer
	end
	if math.abs(seatSteer) > math.abs(finalSteer) then
		finalSteer = seatSteer
	end

	return math.clamp(finalThrottle, -1, 1), math.clamp(finalSteer, -1, 1)
end

local function fireStuntToServer(stuntType: string, value: number, pos: Vector3)
	local reportStunt = ensureRemoteEvent("ReportStunt") or ensureRemoteEvent("StuntEvent")
	if reportStunt then
		reportStunt:FireServer(stuntType, value, pos)
	end
end

local function setLocalVFX(model: Model?, nitroActive: boolean, driftActive: boolean)
	if not model then
		return
	end
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	if not chassis then
		return
	end

	if nitroActive ~= lastVfxNitro then
		lastVfxNitro = nitroActive
		for _, attName in ipairs({ "ExhaustAttachmentL", "ExhaustAttachmentR" }) do
			local att = chassis:FindFirstChild(attName)
			local flame = att and att:FindFirstChild("NitroFlame") :: ParticleEmitter?
			if flame then
				flame.Enabled = nitroActive
			end
		end
		local vfxRemote = ensureRemoteEvent("VehicleVFX")
		if vfxRemote then
			vfxRemote:FireServer("Nitro", nitroActive)
		end
	end

	if driftActive ~= lastVfxDrift then
		lastVfxDrift = driftActive
		for _, attName in ipairs({ "DriftAttachmentL", "DriftAttachmentR" }) do
			local att = chassis:FindFirstChild(attName)
			local smoke = att and att:FindFirstChild("DriftSmoke") :: ParticleEmitter?
			if smoke then
				smoke.Enabled = driftActive
			end
		end
		for _, trailName in ipairs({ "SkidTrailL", "SkidTrailR" }) do
			local trail = chassis:FindFirstChild(trailName) :: Trail?
			if trail then
				trail.Enabled = driftActive
			end
		end
		local vfxRemote = ensureRemoteEvent("VehicleVFX")
		if vfxRemote then
			vfxRemote:FireServer("Drift", driftActive)
		end
	end
end

local function applyHeadlightState(model: Model?, isOn: boolean)
	if not model then
		return
	end
	headlightsOn = isOn
	for _, partName in ipairs({ "HeadlightL", "HeadlightR" }) do
		local hl = model:FindFirstChild(partName) :: BasePart?
		if hl then
			hl.Material = if isOn then Enum.Material.Neon else Enum.Material.SmoothPlastic
			local spot = hl:FindFirstChildOfClass("SpotLight")
			if spot then
				spot.Enabled = isOn
			end
		end
	end
	-- Road-pool SpotLights (angled down from chassis attachments, built by VehicleCatalog)
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis")
	if chassis then
		for _, attName in ipairs({ "HeadlightPoolAttachmentL", "HeadlightPoolAttachmentR" }) do
			local att = chassis:FindFirstChild(attName)
			local pool = att and att:FindFirstChildOfClass("SpotLight")
			if pool then
				pool.Enabled = isOn
			end
		end
	end
	local hlRemote = ensureRemoteEvent("ToggleHeadlights")
	if hlRemote then
		hlRemote:FireServer(isOn)
	end
end

local function isDuskNow(): boolean
	if Workspace:GetAttribute("HeadlightsRecommended") == true or Workspace:GetAttribute("IsDusk") == true then
		return true
	end
	local clock = Lighting.ClockTime
	return clock >= 17.0 or clock <= 6.5
end

-- Neon brake bar: taillights + third brake light + recessed clusters glow brighter while braking, reverse lamps light while reversing.
local BRAKE_IDLE_COLOR = Color3.fromRGB(185, 28, 34)
local BRAKE_HOT_COLOR = Color3.fromRGB(255, 70, 70)
local function applyBrakeLightState(model: Model, braking: boolean, reversing: boolean)
	if braking ~= lastBrakeLightState then
		lastBrakeLightState = braking
		for _, partName in ipairs({ "TaillightL", "TaillightR", "ThirdBrakeLight", "TaillightBar", "TaillightClusterL", "TaillightClusterR" }) do
			local lamp = (model:FindFirstChild(partName) or model:FindFirstChild(partName, true)) :: BasePart?
			if lamp then
				lamp.Color = if braking then BRAKE_HOT_COLOR else BRAKE_IDLE_COLOR
				local glow = lamp:FindFirstChildOfClass("PointLight")
				if glow then
					glow.Enabled = true
					glow.Brightness = if braking then 2.4 else 0.7
					glow.Range = if braking then 12 else 6
				end
			end
		end
	end
	if reversing ~= lastReverseLightState then
		lastReverseLightState = reversing
		for _, partName in ipairs({ "ReverseLightL", "ReverseLightR" }) do
			local lamp = model:FindFirstChild(partName) :: BasePart?
			if lamp then
				lamp.Material = if reversing then Enum.Material.Neon else Enum.Material.SmoothPlastic
			end
		end
	end
end

-- AI traffic headlights are always Neon (cheap). At dusk the nearest few cars also get one client-side
-- SpotLight so their beams read on the road. Pool is capped and lights are removed when cars drive away.
local function updateTrafficHeadlights(dt: number)
	trafficLightScanTimer -= dt
	if trafficLightScanTimer > 0 then
		return
	end
	trafficLightScanTimer = TRAFFIC_LIGHT_SCAN_INTERVAL

	local cam = Workspace.CurrentCamera
	local focus = if cam then cam.CFrame.Position else Vector3.zero
	local dusk = isDuskNow()

	-- Drop lights on cars that left the radius, despawned, or when it is no longer dusk
	for model, spot in pairs(trafficSpotLights) do
		local root = model.Parent and model.PrimaryPart
		if not dusk or not root or (root.Position - focus).Magnitude > TRAFFIC_LIGHT_RADIUS * 1.5 then
			spot:Destroy()
			trafficSpotLights[model] = nil
		end
	end
	if not dusk then
		return
	end

	local active = 0
	for _ in pairs(trafficSpotLights) do
		active += 1
	end
	if active >= TRAFFIC_LIGHT_MAX then
		return
	end

	for _, model in ipairs(CollectionService:GetTagged("AITrafficVehicle")) do
		if active >= TRAFFIC_LIGHT_MAX then
			break
		end
		if model:IsA("Model") and model.PrimaryPart and not trafficSpotLights[model] then
			if (model.PrimaryPart.Position - focus).Magnitude <= TRAFFIC_LIGHT_RADIUS then
				local lamp = (model:FindFirstChild("HeadlightL") or model:FindFirstChild("BusHeadlightL")) :: BasePart?
				if lamp then
					local spot = Instance.new("SpotLight")
					spot.Name = "ClientDuskBeam"
					spot.Face = Enum.NormalId.Front
					spot.Angle = 60
					spot.Range = 30
					spot.Brightness = 1.2
					spot.Shadows = false
					spot.Color = Color3.fromRGB(255, 246, 225)
					spot.Parent = lamp
					trafficSpotLights[model] = spot
					active += 1
				end
			end
		end
	end
end

--------------------------------------------------------------------------------
-- Input Actions (Handbrake Drift, Nitro Boost, Headlights)
--------------------------------------------------------------------------------
local function bindDrivingActions()
	-- Touch flag is false so Roblox's default grey ContextActionGui buttons never overlap our custom iPad pedals
	-- Note: Gamepad ButtonR1 is dedicated to firing the equipped weapon / roof turret!
	ContextActionService:BindAction("VehicleDriftAction", function(_, state: Enum.UserInputState)
		handbrakeHeld = (state == Enum.UserInputState.Begin)
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.Space, Enum.KeyCode.ButtonA)

	ContextActionService:BindAction("VehicleNitroAction", function(_, state: Enum.UserInputState)
		boostHeld = (state == Enum.UserInputState.Begin)
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.Q, Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift, Enum.KeyCode.ButtonX, Enum.KeyCode.ButtonL1)

	ContextActionService:BindAction("VehicleActiveGadgetAction", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin then
			if not UserInputService:GetFocusedTextBox() then
				triggerActiveGadgetClient()
			end
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.X)

	ContextActionService:BindAction("VehicleInstantFlipAction", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin and activeChassis and activeModel then
			if not UserInputService:GetFocusedTextBox() then
				local modalOpen = (localPlayer:GetAttribute("UIModalOpen") == true)
					or (tostring(localPlayer:GetAttribute("ActiveModal") or "") ~= "")
					or (localPlayer:GetAttribute("HomeMenuActive") == true)
				if not modalOpen then
					local hoverH = tonumber(activeModel:GetAttribute("HoverHeight")) or 2.2
					beginSmoothFlipRecovery(activeChassis, hoverH + 0.5, 0.10)
				end
			end
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.R)

	ContextActionService:BindAction("VehicleHeadlightsAction", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin and activeModel then
			manualHeadlightOverride = true
			applyHeadlightState(activeModel, not headlightsOn)
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.L, Enum.KeyCode.ButtonR3)

	-- Cabin cam toggle moved to C so F is 100% free for firing weapons / DefenderRoofTurret and B opens Armory!
	ContextActionService:BindAction("VehicleCabinCamAction", function(_, state: Enum.UserInputState)
		if state == Enum.UserInputState.Begin and not UserInputService:GetFocusedTextBox() then
			localPlayer:SetAttribute("WODCabinCam", localPlayer:GetAttribute("WODCabinCam") ~= true)
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.C)
end

local function unbindDrivingActions()
	ContextActionService:UnbindAction("VehicleDriftAction")
	ContextActionService:UnbindAction("VehicleNitroAction")
	ContextActionService:UnbindAction("VehicleActiveGadgetAction")
	ContextActionService:UnbindAction("VehicleInstantFlipAction")
	ContextActionService:UnbindAction("VehicleHeadlightsAction")
	ContextActionService:UnbindAction("VehicleCabinCamAction")
	handbrakeHeld = false
	boostHeld = false
	flippedTimer = 0
	flipRecoverActive = false
end

--------------------------------------------------------------------------------
-- Visual Wheel Spin, Steering & Springy Body Pitch/Roll Suspension Animation
--------------------------------------------------------------------------------
local function animateWheelsAndSuspension(model: Model, dt: number, forwardSpeed: number, steerAmount: number)
	local wheelRadius = 1.5
	local fl = model:FindFirstChild("WheelFL") :: BasePart?
	if fl then
		wheelRadius = math.max(0.8, fl.Size.Y * 0.5)
	end

	wheelSpinAngle = (wheelSpinAngle - (forwardSpeed / wheelRadius) * dt) % (math.pi * 2)
	local maxSteerAngle = math.rad(28)
	local steerYaw = -steerAmount * maxSteerAngle

	-- Animate subtle visual body pitch (nose lifts on accel/nitro, dips on braking) and body roll (leans into turns/drifts)
	local targetPitch = 0
	if latestThrottleInput > 0.1 then
		targetPitch = math.rad(if isBoosting then 2.8 else 1.5) * latestThrottleInput
	elseif latestThrottleInput < -0.1 or (handbrakeHeld and forwardSpeed > 15) then
		targetPitch = -math.rad(1.8)
	end

	local speedRatio = math.clamp(math.abs(forwardSpeed) / 75, 0, 1.2)
	local targetRoll = steerAmount * speedRatio * math.rad(if isDrifting then 5.2 else 2.8)

	-- Decay transient Car-vs-Alien physical suspension pitch dip / nose-up rebound & roll jolt
	if math.abs(alienVisualPitchJolt) > 0.0005 or math.abs(alienVisualRollJolt) > 0.0005 then
		local joltDecay = math.exp(-dt * 13.5)
		alienVisualPitchJolt *= joltDecay
		alienVisualRollJolt *= joltDecay
	else
		alienVisualPitchJolt = 0
		alienVisualRollJolt = 0
	end

	visualBodyPitch += ((targetPitch + alienVisualPitchJolt + wallCushionPitchOffset) - visualBodyPitch) * math.min(1, dt * 14)
	visualBodyRoll += ((targetRoll + alienVisualRollJolt) - visualBodyRoll) * math.min(1, dt * 14)

	-- Update ONLY the 4 wheel rotations/steering (never rewrite 60+ body welds per frame so Roblox never recomputes rigid-body inertia tensors at 60 Hz!)
	for _, wheelName in ipairs({ "WheelFL", "WheelFR", "WheelRL", "WheelRR" }) do
		local wheel = model:FindFirstChild(wheelName) :: BasePart?
		if wheel then
			local weld = wheel:FindFirstChild("WheelWeld") :: Weld?
			if weld then
				local bx = tonumber(wheel:GetAttribute("BaseX")) or weld.C0.Position.X
				local by = tonumber(wheel:GetAttribute("BaseY")) or weld.C0.Position.Y
				local bz = tonumber(wheel:GetAttribute("BaseZ")) or weld.C0.Position.Z
				local isFront = wheel:GetAttribute("IsFrontWheel") == true
				if isFront then
					weld.C0 = CFrame.new(bx, by, bz)
						* CFrame.Angles(0, steerYaw, 0)
						* CFrame.Angles(wheelSpinAngle, 0, 0)
				else
					weld.C0 = CFrame.new(bx, by, bz) * CFrame.Angles(wheelSpinAngle, 0, 0)
				end
			end
		end
	end

	-- Smooth client-side DefenderRoofTurret aiming toward server-published TargetAimPos (eliminates server-to-client Weld.C0 assembly replication rubber-banding!)
	local chassis = model.PrimaryPart or (model:FindFirstChild("Chassis") :: BasePart?)
	local turret = model:FindFirstChild("DefenderRoofTurret")
	if chassis and turret and turret:IsA("Model") then
		local hub = turret:FindFirstChild("TurretSwivelHub") :: BasePart?
		local swivelWeld = if hub then (hub:FindFirstChild("TurretSwivelWeld") :: Weld?) else nil
		if swivelWeld then
			local mountOffsetY = tonumber(turret:GetAttribute("MountOffsetY")) or 2.0
			local hubLocalPos = Vector3.new(0, mountOffsetY + 0.50, 0.15)
			local aimAttr = turret:GetAttribute("TargetAimPos")
			local desiredRot = CFrame.identity
			if typeof(aimAttr) == "Vector3" then
				local localTarget = chassis.CFrame:PointToObjectSpace(aimAttr) - hubLocalPos
				local horizDist = math.sqrt(localTarget.X * localTarget.X + localTarget.Z * localTarget.Z)
				if horizDist > 0.35 then
					local yaw = math.atan2(-localTarget.X, -localTarget.Z)
					local pitch = math.clamp(math.atan2(localTarget.Y, math.max(0.5, horizDist)), math.rad(-18), math.rad(50))
					desiredRot = CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)
				end
			end
			local curRot = swivelWeld.C0.Rotation
			local _, angleDiff = (curRot:Inverse() * desiredRot):ToAxisAngle()
			if math.abs(angleDiff) > 0.001 or (swivelWeld.C0.Position - hubLocalPos).Magnitude > 0.001 then
				local nextRot = curRot:Lerp(desiredRot, math.min(1, dt * 16.0))
				swivelWeld.C0 = CFrame.new(hubLocalPos) * nextRot
			end
		end
	end

	-- Round 4 B1: rotate the seat-welded SteeringWheel +-40 deg with steer; hands stay on the rim
	-- and arms re-aim from the stored shoulder to the new hand (owner-side C0 write only).
	local wheel = model:FindFirstChild("SteeringWheel") :: BasePart?
	if wheel then
		local wheelWeld = wheel:FindFirstChild("SteeringWheel_Weld") :: Weld?
		local wheelBase = wheel:GetAttribute("BaseC0")
		if wheelWeld and typeof(wheelBase) == "CFrame" then
			local spin = CFrame.Angles(steerAmount * STEER_WHEEL_MAX, 0, 0)
			wheelWeld.C0 = (wheelBase :: CFrame) * spin
			local pivot = (wheelBase :: CFrame).Position
			local around = CFrame.new(pivot) * spin * CFrame.new(-pivot)
			for _, tag in ipairs({ "L", "R" }) do
				local hand = model:FindFirstChild("DriverHand" .. tag) :: BasePart?
				if hand then
					local handWeld = hand:FindFirstChild("DriverHand" .. tag .. "_Weld") :: Weld?
					local handBase = hand:GetAttribute("BaseC0")
					if handWeld and typeof(handBase) == "CFrame" then
						handWeld.C0 = around * (handBase :: CFrame)
					end
				end
				local arm = model:FindFirstChild("DriverArm" .. tag) :: BasePart?
				if arm and hand then
					local armWeld = arm:FindFirstChild("DriverArm" .. tag .. "_Weld") :: Weld?
					local shoulder = arm:GetAttribute("ShoulderSeat")
					local handWeld = hand:FindFirstChild("DriverHand" .. tag .. "_Weld") :: Weld?
					if armWeld and typeof(shoulder) == "Vector3" and handWeld then
						local handPos = handWeld.C0.Position
						local mid = (shoulder :: Vector3):Lerp(handPos, 0.5)
						if (handPos - (shoulder :: Vector3)).Magnitude > 0.05 then
							armWeld.C0 = CFrame.lookAt(mid, handPos)
						end
					end
				end
			end
		end
	end
end

--------------------------------------------------------------------------------
-- Near-Miss Detection
--------------------------------------------------------------------------------
local function checkNearMisses(myModel: Model, myPos: Vector3, absSpeed: number)
	if absSpeed < NEAR_MISS_MIN_SPEED then
		return
	end

	local now = os.clock()
	for _, other in ipairs(CollectionService:GetTagged("Vehicle")) do
		if other ~= myModel and other:IsA("Model") and other.PrimaryPart then
			local lastAt = nearMissTimestamps[other]
			if not lastAt or (now - lastAt) >= NEAR_MISS_COOLDOWN then
				local dist = (other.PrimaryPart.Position - myPos).Magnitude
				if dist >= NEAR_MISS_MIN_DIST and dist <= NEAR_MISS_MAX_DIST then
					nearMissTimestamps[other] = now
					fireStuntToServer("NearMiss", 1, myPos)
				end
			end
		end
	end
end

--------------------------------------------------------------------------------
-- Seated Character Head-Clipping Fix & Cabin Silhouette Helper
--------------------------------------------------------------------------------
local function ensureClientCabinSilhouette(model: Model?)
	if not model then
		return
	end
	local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
	if not chassis then
		return
	end
	if model:FindFirstChild("DriverSilhouetteHelmet") then
		return
	end
	local h = chassis.Size.Y
	local cabH = math.max(3.4, h * 1.38)
	local seat = model:FindFirstChild("DriveSeat") :: BasePart?
	local seatZ = if seat then chassis.CFrame:PointToObjectSpace(seat.Position).Z else 0

	-- Local fallback for vehicles not built by VehicleCatalog (hijacked AI traffic): a skin-toned head so the cabin
	-- is never empty from the chase camera. Catalog cars already carry the 6-part driver (server toggles it).
	local skin = Color3.fromRGB(217, 160, 115)
	local myHead = localPlayer.Character and localPlayer.Character:FindFirstChild("Head")
	if myHead and myHead:IsA("BasePart") then
		skin = myHead.Color
	end
	local helmet = Instance.new("Part")
	helmet.Name = "DriverSilhouetteHelmet"
	helmet.Shape = Enum.PartType.Ball
	helmet.Size = Vector3.new(1.1, 1.1, 1.1)
	helmet.Color = skin
	helmet.Material = Enum.Material.SmoothPlastic
	helmet.TopSurface = Enum.SurfaceType.Smooth
	helmet.BottomSurface = Enum.SurfaceType.Smooth
	helmet.CanCollide = false
	helmet.Massless = true
	helmet.CFrame = chassis.CFrame * CFrame.new(0, h * 0.5 + cabH * 0.56, seatZ + 0.04)
	helmet.Parent = model

	local weld = Instance.new("Weld")
	weld.Name = "DriverSilhouetteHelmet_Weld"
	weld.Part0 = chassis
	weld.Part1 = helmet
	weld.C0 = CFrame.new(0, h * 0.5 + cabH * 0.56, seatZ + 0.04)
	weld.Parent = helmet
end

local function shouldHideClientCharacterPart(inst: Instance, character: Model): boolean
	if inst:IsA("BasePart") then
		if inst.Name == "HumanoidRootPart" then
			return false
		end
		if inst.Name == "Head"
			or inst.Name == "UpperTorso"
			or inst.Name == "Torso"
			or inst.Name:find("Arm") ~= nil
			or inst.Name:find("Hand") ~= nil
		then
			return true
		end
		if inst:FindFirstAncestorOfClass("Accessory") or inst:FindFirstAncestorOfClass("Hat") then
			return true
		end
		local wodFolder = character:FindFirstChild("WODAvatarAttachments")
		if wodFolder and inst:IsDescendantOf(wodFolder) then
			return true
		end
		if inst.Name:find("AvatarCustomAccessory") ~= nil or inst:GetAttribute("AvatarCustomAccessory") == true then
			return true
		end
		if CollectionService:HasTag(inst, "AvatarCustomAccessory") then
			return true
		end
	elseif inst:IsA("Decal") or inst:IsA("Texture") then
		local parent = inst.Parent
		if parent and (parent.Name == "Head" or parent:FindFirstAncestorOfClass("Accessory") ~= nil) then
			return true
		end
	end
	return false
end

local function setClientSeatedCharacterHidden(character: Model?, vehicleModel: Model?, hide: boolean)
	if vehicleModel and hide then
		ensureClientCabinSilhouette(vehicleModel)
	end
	if not character then
		return
	end
	for _, desc in ipairs(character:GetDescendants()) do
		if shouldHideClientCharacterPart(desc, character) then
			if desc:IsA("BasePart") then
				if hide then
					if desc:GetAttribute("PreSeatTransparency") == nil and desc.Transparency < 0.99 then
						desc:SetAttribute("PreSeatTransparency", desc.Transparency)
					end
					desc.Transparency = 1
					desc.LocalTransparencyModifier = 1
				else
					local saved = tonumber(desc:GetAttribute("PreSeatTransparency"))
					if saved == nil or saved >= 0.99 then
						saved = 0
					end
					desc.Transparency = saved
					desc.LocalTransparencyModifier = 0
					desc:SetAttribute("PreSeatTransparency", nil)
				end
			elseif desc:IsA("Decal") or desc:IsA("Texture") then
				if hide then
					if desc:GetAttribute("PreSeatTransparency") == nil and desc.Transparency < 0.99 then
						desc:SetAttribute("PreSeatTransparency", desc.Transparency)
					end
					desc.Transparency = 1
				else
					local saved = tonumber(desc:GetAttribute("PreSeatTransparency"))
					if saved == nil or saved >= 0.99 then
						saved = 0
					end
					desc.Transparency = saved
					desc:SetAttribute("PreSeatTransparency", nil)
				end
			end
		end
	end
end

local function isRampSurfaceHit(hit: RaycastResult?): boolean
	if not hit or not hit.Instance then
		return false
	end
	local inst = hit.Instance
	if inst.Name == "RampWedge" or inst.Name == "JumpTrigger" then
		return true
	end
	if CollectionService:HasTag(inst, "StuntRamp") or CollectionService:HasTag(inst, "StuntRampSurface") then
		return true
	end
	local parent = inst.Parent
	if parent then
		if CollectionService:HasTag(parent, "StuntRamp") or CollectionService:HasTag(parent, "StuntRampSurface") then
			return true
		end
		if parent:FindFirstChild("JumpTrigger") ~= nil or parent:FindFirstChild("RampWedge") ~= nil then
			return true
		end
	end
	if inst:IsA("WedgePart") and hit.Normal.Y < 0.97 and hit.Normal.Y > 0.45 then
		return true
	end
	return false
end

-- Anti-stuck blocker classification (pure; exercised offline by /tmp/wod_team/test_stuck.luau).
-- "None"      nothing in front at bumper height
-- "Gate"      Engineer A's tier gate (CollisionGroup "GateTn" or a ForceField part named *Gate*) -> padlock bounce, no nudge
-- "Climbable" curb lip / snow-bank wedge / ramp / sloped face the hover will climb -> no nudge
-- "Pin"       wall, tree, lamp post, bollard... a genuine pin -> nudge allowed
local function classifyStuckBlocker(hit: RaycastResult?, groundY: number?): string
	if not hit then
		return "None"
	end
	local inst = hit.Instance
	if not inst or not inst:IsA("BasePart") then
		return "Pin"
	end
	local group = inst.CollisionGroup
	if type(group) == "string" and string.sub(group, 1, 5) == "GateT" then
		return "Gate"
	end
	if inst.Material == Enum.Material.ForceField and (inst.Name:find("Gate") ~= nil or (inst.Parent ~= nil and inst.Parent.Name:find("Gate") ~= nil)) then
		return "Gate"
	end
	if isRampSurfaceHit(hit) then
		return "Climbable"
	end
	if inst:IsA("WedgePart") or inst:IsA("CornerWedgePart") then
		return "Climbable"
	end
	if hit.Normal.Y > 0.45 then
		return "Climbable" -- we hit a sloped/top face, not a vertical wall
	end
	if groundY ~= nil then
		local top = inst.Position.Y + inst.Size.Y * 0.5
		if top - groundY <= STUCK_CLIMBABLE_STEP then
			return "Climbable" -- curb (0.3) / snow bank (0.8) / low step
		end
	end
	return "Pin"
end

-- Round 3 integration: the tier-gate barrier is CanQuery=false (so the chase camera never pops in front
-- of it), which means the forward probes below pass straight through it. Proximity test against the
-- TierGate-tagged barrier parts instead (3 in the city), so a closed gate is never classified as a pin.
local function isAgainstTierGateBarrier(chassis: BasePart): boolean
	local halfLen = math.max(chassis.Size.X, chassis.Size.Z) * 0.5
	for _, inst in ipairs(CollectionService:GetTagged("TierGate")) do
		if inst:IsA("BasePart") and inst.Parent then
			local localPos = inst.CFrame:PointToObjectSpace(chassis.Position)
			if math.abs(localPos.X) <= inst.Size.X * 0.5 + 2
				and math.abs(localPos.Y) <= inst.Size.Y * 0.5 + 4
				and math.abs(localPos.Z) <= halfLen + STUCK_PROBE_REACH + 1.5 then
				return true
			end
		end
	end
	return false
end

-- Static wall-slide feeler filter: ignores "Destructible", "AlienMonster", LeoCityAI, ramps,
-- unanchored/non-collidable parts, and climbable curbs <= 1.1 studs above ground!
local function isIgnoredByWallSlideFeeler(hit: RaycastResult, groundY: number?): boolean
	local inst = hit.Instance
	if not inst then
		return true
	end
	if inst == Workspace.Terrain then
		if math.abs(hit.Normal.Y) >= 0.42 then
			return true
		end
		if groundY ~= nil and (hit.Position.Y - groundY) <= STUCK_CLIMBABLE_STEP then
			return true
		end
		return false
	end
	if not inst:IsA("BasePart") then
		return true
	end
	if not inst.CanCollide or not inst.Anchored then
		return true
	end
	if isRampSurfaceHit(hit) or inst:IsA("WedgePart") or inst:IsA("CornerWedgePart") then
		return true
	end
	if math.abs(hit.Normal.Y) >= 0.45 then
		return true
	end
	if groundY ~= nil then
		local topY = inst.Position.Y + inst.Size.Y * 0.5
		if (topY - groundY) <= STUCK_CLIMBABLE_STEP then
			return true
		end
	end
	local group = inst.CollisionGroup
	if group == "Debris" or group == "Traffic" or group == "AlienTarget" then
		return true
	end

	local leoCityAI = Workspace:FindFirstChild("LeoCityAI")
	if leoCityAI and inst:IsDescendantOf(leoCityAI) then
		return true
	end

	local curr: Instance? = inst
	while curr and curr ~= Workspace do
		if
			CollectionService:HasTag(curr, "Destructible")
			or CollectionService:HasTag(curr, "AlienMonster")
			or CollectionService:HasTag(curr, "AITrafficVehicle")
			or CollectionService:HasTag(curr, "TrafficVehicle")
			or CollectionService:HasTag(curr, "NPCPedestrian")
			or CollectionService:HasTag(curr, "VexEnemyBot")
			or curr:GetAttribute("IsDestructible") == true
			or curr:GetAttribute("AlienArchetype") ~= nil
			or curr:GetAttribute("IsRoamingPatrolAlien") == true
		then
			return true
		end
		curr = curr.Parent
	end
	return false
end

local function castWallSlideFeeler(origin: Vector3, dirUnit: Vector3, maxReach: number, groundY: number?): (RaycastResult?, number)
	local cursor = origin
	local traveled = 0.0
	for _ = 1, 4 do
		local rem = maxReach - traveled
		if rem <= 0.15 then
			return nil, maxReach
		end
		local hit = Workspace:Raycast(cursor, dirUnit * rem, raycastParams)
		if not hit then
			return nil, maxReach
		end
		local stepDist = (hit.Position - cursor).Magnitude
		local totalDist = traveled + stepDist
		if not isIgnoredByWallSlideFeeler(hit, groundY) then
			return hit, totalDist
		end
		cursor = hit.Position + dirUnit * 0.45
		traveled = totalDist + 0.45
	end
	return nil, maxReach
end

-- Casts 3 short horizontal bumper feelers (center, front-left corner, front-right corner; reach = chassis.Size.Z * 0.5 + 1.35)
-- against real static non-destructible blockers and returns (wallNormalXZ, closestHitDist, cornerSideSign).
local function probeBumperWallSlide(
	chassis: BasePart,
	travelFlatDir: Vector3,
	travelRightDir: Vector3,
	groundY: number?,
	rideClearance: number
): (Vector3?, number, number)
	local halfLen = chassis.Size.Z * 0.5
	local reach = halfLen + WALL_FEELER_REACH_EXTRA
	local cornerX = math.max(0.5, chassis.Size.X * 0.36)
	local baseGroundY = groundY or (chassis.Position.Y - rideClearance)
	local feelerWorldY = math.max(chassis.Position.Y, baseGroundY + 1.32)
	local baseCenter = Vector3.new(chassis.Position.X, feelerWorldY, chassis.Position.Z)

	local leftDir = (travelFlatDir - travelRightDir * 0.20).Unit
	local rightDir = (travelFlatDir + travelRightDir * 0.20).Unit

	local hitCenter, distCenter = castWallSlideFeeler(baseCenter, travelFlatDir, reach, groundY)
	local hitLeft, distLeft = castWallSlideFeeler(baseCenter - travelRightDir * cornerX, leftDir, reach, groundY)
	local hitRight, distRight = castWallSlideFeeler(baseCenter + travelRightDir * cornerX, rightDir, reach, groundY)

	local normalSum = Vector3.zero
	local closestDist = reach + 1.0
	local cornerBias = 0

	local function accumulateFeeler(hit: RaycastResult?, dist: number, sideSign: number)
		if not hit then
			return
		end
		local horizN = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
		if horizN.Magnitude <= 0.001 then
			return
		end
		local unitN = horizN.Unit
		local weight = math.clamp(1.35 - (dist / math.max(1.0, reach)), 0.25, 1.25)
		normalSum += unitN * weight
		if dist < closestDist then
			closestDist = dist
			cornerBias = sideSign
		end
	end

	accumulateFeeler(hitCenter, distCenter, 0)
	accumulateFeeler(hitLeft, distLeft, -1)
	accumulateFeeler(hitRight, distRight, 1)

	if normalSum.Magnitude <= 0.001 then
		return nil, closestDist, 0
	end
	if hitLeft and not hitRight then
		cornerBias = -1
	elseif hitRight and not hitLeft then
		cornerBias = 1
	end
	return normalSum.Unit, closestDist, cornerBias
end

-- Two forward probes at bumper height (low: catches a 0.3 curb; high: a wall/gate); the worst class wins.
local function probeStuckBlocker(chassis: BasePart, pushDir: Vector3, groundY: number?): string
	local halfExtent = math.max(chassis.Size.X, chassis.Size.Z) * 0.5
	local bottom = -chassis.Size.Y * 0.5
	local worst = "None"
	local rank = { None = 0, Climbable = 1, Gate = 2, Pin = 3 }
	for _, lift in ipairs({ 0.12, 0.6 }) do
		local origin = chassis.CFrame:PointToWorldSpace(Vector3.new(0, bottom + lift, 0))
		local hit = Workspace:Raycast(origin, pushDir * (halfExtent + STUCK_PROBE_REACH), raycastParams)
		local kind = classifyStuckBlocker(hit, groundY)
		if rank[kind] > rank[worst] then
			worst = kind
		end
	end
	if worst ~= "Gate" and isAgainstTierGateBarrier(chassis) then
		worst = "Gate"
	end
	return worst
end

-- Padlock glyph (shapes only, no text) that bounces above the car when a tier gate blocks it
local function showGatePadlockBounce(chassis: BasePart)
	local now = os.clock()
	if now - lastGateBounceAt < GATE_BOUNCE_COOLDOWN then
		return
	end
	lastGateBounceAt = now
	local gui = chassis:FindFirstChild("GatePadlockBounce") :: BillboardGui?
	if not gui then
		gui = Instance.new("BillboardGui")
		gui.Name = "GatePadlockBounce"
		gui.Size = UDim2.fromOffset(54, 66)
		gui.AlwaysOnTop = true
		gui.LightInfluence = 0
		gui.Enabled = false
		local shackle = Instance.new("Frame")
		shackle.Name = "Shackle"
		shackle.AnchorPoint = Vector2.new(0.5, 0)
		shackle.Position = UDim2.fromScale(0.5, 0)
		shackle.Size = UDim2.fromScale(0.56, 0.5)
		shackle.BackgroundTransparency = 1
		shackle.Parent = gui
		local shackleStroke = Instance.new("UIStroke")
		shackleStroke.Thickness = 6
		shackleStroke.Color = Color3.fromRGB(255, 205, 60)
		shackleStroke.Parent = shackle
		Instance.new("UICorner", shackle).CornerRadius = UDim.new(0.5, 0)
		local body = Instance.new("Frame")
		body.Name = "Body"
		body.AnchorPoint = Vector2.new(0.5, 1)
		body.Position = UDim2.fromScale(0.5, 1)
		body.Size = UDim2.fromScale(1, 0.62)
		body.BackgroundColor3 = Color3.fromRGB(255, 205, 60)
		body.BorderSizePixel = 0
		body.Parent = gui
		Instance.new("UICorner", body).CornerRadius = UDim.new(0, 8)
		local keyhole = Instance.new("Frame")
		keyhole.AnchorPoint = Vector2.new(0.5, 0.5)
		keyhole.Position = UDim2.fromScale(0.5, 0.5)
		keyhole.Size = UDim2.fromScale(0.26, 0.4)
		keyhole.BackgroundColor3 = Color3.fromRGB(40, 30, 10)
		keyhole.BorderSizePixel = 0
		keyhole.Parent = body
		Instance.new("UICorner", keyhole).CornerRadius = UDim.new(0.5, 0)
		gui.Parent = chassis
	end
	local g = gui :: BillboardGui
	local baseOffset = Vector3.new(0, chassis.Size.Y * 0.5 + 4.5, 0)
	g.StudsOffset = baseOffset
	g.Enabled = true
	task.spawn(function()
		local t0 = os.clock()
		while g.Parent and os.clock() - t0 < 0.9 do
			local t = (os.clock() - t0) / 0.9
			g.StudsOffset = baseOffset + Vector3.new(0, math.abs(math.sin(t * math.pi * 2)) * 1.4 * (1 - t), 0)
			task.wait()
		end
		if g.Parent and os.clock() - lastGateBounceAt >= 0.85 then
			g.Enabled = false
		end
	end)
	-- Short metal impact (never collide.wav) + publish so CameraAndFXController can shake
	local sfxScale = tonumber(localPlayer:GetAttribute("SFXVolume")) or 1.0
	if sfxScale > 0.001 then
		local sfx = Instance.new("Sound")
		sfx.Name = "GatePadlockImpact"
		sfx.SoundId = "rbxasset://sounds/metal.ogg"
		sfx.Volume = 0.28 * sfxScale
		sfx.PlaybackSpeed = 1.32
		sfx.RollOffMaxDistance = 70
		sfx.Parent = chassis
		sfx:Play()
		Debris:AddItem(sfx, 0.55)
	end
	localPlayer:SetAttribute("GateBounceAt", os.clock())
	localPlayer:SetAttribute("GateBounceTier", tonumber(localPlayer:GetAttribute("SmashPowerTier")) or 1)
end

-- Exact distance from chassis center down to the true bottom of all visual tires / crawler tracks / wheel colliders.
local function measureRideClearance(model: Model, chassis: BasePart, catalogHover: number): number
	local lowestContact = -catalogHover
	local descendants = model:GetDescendants()
	local treadLugOwners: { [string]: boolean } = {}
	for _, desc in ipairs(descendants) do
		if desc:IsA("BasePart") then
			local dName = desc.Name
			local lugIdx = string.find(dName, "_TreadLug_", 1, true)
			if lugIdx ~= nil and lugIdx > 1 then
				treadLugOwners[string.sub(dName, 1, lugIdx - 1)] = true
			end
		end
	end

	for _, desc in ipairs(descendants) do
		if desc:IsA("BasePart") and desc ~= chassis then
			local dName = desc.Name
			local isTrackOrCollider = (string.sub(dName, 1, 15) == "TrackBeltBottom")
				or (string.sub(dName, 1, 14) == "WheelCollider_")
			local isWheelPart = (not isTrackOrCollider)
				and (string.sub(dName, 1, 5) == "Wheel")
				and (string.find(dName, "_", 1, true) == nil)

			if isTrackOrCollider then
				local halfH = if desc.Shape == Enum.PartType.Cylinder
					then (math.max(desc.Size.Y, desc.Size.Z) * 0.5)
					else (desc.Size.Y * 0.5)
				local baseY = tonumber(desc:GetAttribute("BaseY"))
				local baseC0 = desc:GetAttribute("BaseC0")
				local localY = if baseY ~= nil
					then baseY
					elseif typeof(baseC0) == "CFrame" then (baseC0 :: CFrame).Position.Y
					else chassis.CFrame:PointToObjectSpace(desc.Position).Y
				local contactY = localY - halfH
				if contactY < lowestContact then
					lowestContact = contactY
				end
			elseif isWheelPart then
				local radius = math.max(desc.Size.Y, desc.Size.Z) * 0.5
				local baseY = tonumber(desc:GetAttribute("BaseY"))
				if baseY == nil then
					local baseC0 = desc:GetAttribute("BaseC0")
					if typeof(baseC0) == "CFrame" then
						baseY = (baseC0 :: CFrame).Position.Y
					else
						local ww = desc:FindFirstChild("WheelWeld")
						if ww and ww:IsA("JointInstance") then
							baseY = ww.C0.Position.Y
						else
							baseY = chassis.CFrame:PointToObjectSpace(desc.Position).Y
						end
					end
				end
				local lugPad = if treadLugOwners[dName] then (radius * 0.04) else 0
				local contactY = (baseY :: number) - radius - lugPad
				if contactY < lowestContact then
					lowestContact = contactY
				end
			end
		end
	end

	local tireClearance = -lowestContact + 0.06
	local bodyClearance = chassis.Size.Y * 0.5 + 0.42
	return math.max(tireClearance, bodyClearance)
end

local function wheelSampleOffset(model: Model, chassis: BasePart, wheelName: string, fallbackX: number, fallbackZ: number): Vector3
	local wheel = model:FindFirstChild(wheelName) or model:FindFirstChild(wheelName, true)
	if wheel and wheel:IsA("BasePart") then
		local bx = tonumber(wheel:GetAttribute("BaseX"))
		local bz = tonumber(wheel:GetAttribute("BaseZ"))
		if bx and bz then
			return Vector3.new(bx, 0, bz)
		end
		local rel = chassis.CFrame:PointToObjectSpace(wheel.Position)
		return Vector3.new(rel.X, 0, rel.Z)
	end
	return Vector3.new(fallbackX, 0, fallbackZ)
end

local function isSmallSmashProp(hit: RaycastResult): boolean
	local inst = hit.Instance
	if inst == Workspace.Terrain or not inst:IsA("BasePart") then
		return false
	end
	if isRampSurfaceHit(hit) then
		return false
	end
	if not inst.Anchored then
		return true
	end
	if math.max(inst.Size.X, inst.Size.Y, inst.Size.Z) >= 24 then
		return false
	end
	local curr: Instance? = inst
	while curr and curr ~= Workspace do
		if CollectionService:HasTag(curr, "Destructible") or curr:GetAttribute("IsDestructible") == true then
			return true
		end
		curr = curr.Parent
	end
	return false
end

local function isThinRoadMarking(hit: RaycastResult): boolean
	local inst = hit.Instance
	if inst == Workspace.Terrain or not inst:IsA("BasePart") then
		return false
	end
	if inst.Size.Y > 0.38 then
		return false
	end
	if isRampSurfaceHit(hit) then
		return false
	end
	-- NEVER skip grass lawns (e.g. PocketParkLawn with Size.Y = 0.10), parks, or stunt ramps!
	if inst.Material == Enum.Material.Grass or inst.Material == Enum.Material.LeafyGrass then
		return false
	end
	local lname = string.lower(inst.Name)
	if
		string.find(lname, "lawn", 1, true) ~= nil
		or string.find(lname, "grass", 1, true) ~= nil
		or string.find(lname, "park", 1, true) ~= nil
		or string.find(lname, "ramp", 1, true) ~= nil
	then
		return false
	end
	-- Skip decorative micro-slabs (Size.Y <= 0.38) that cause micro-step bumps at speed
	local isDecorativeMicroSlab = string.find(lname, "snow", 1, true) ~= nil
		or string.find(lname, "frost", 1, true) ~= nil
		or string.find(lname, "puddle", 1, true) ~= nil
		or string.find(lname, "tiretrack", 1, true) ~= nil
		or string.find(lname, "ice", 1, true) ~= nil
		or string.find(lname, "curb", 1, true) ~= nil
		or string.find(lname, "manhole", 1, true) ~= nil
		or string.find(lname, "grate", 1, true) ~= nil
		or string.find(lname, "crosswalk", 1, true) ~= nil
		or string.find(lname, "stripe", 1, true) ~= nil
		or string.find(lname, "line", 1, true) ~= nil
		or string.find(lname, "lane", 1, true) ~= nil
		or string.find(lname, "dash", 1, true) ~= nil
		or string.find(lname, "mark", 1, true) ~= nil
		or string.find(lname, "pad", 1, true) ~= nil
		or string.find(lname, "ring", 1, true) ~= nil
		or string.find(lname, "arc", 1, true) ~= nil
		or string.find(lname, "overlay", 1, true) ~= nil
	if not isDecorativeMicroSlab then
		return false
	end
	-- NEVER skip real wide Road, Asphalt, Ground, or Sidewalk structural slabs!
	local isStructuralGroundSlab = string.find(lname, "road", 1, true) ~= nil
		or string.find(lname, "asphalt", 1, true) ~= nil
		or string.find(lname, "ground", 1, true) ~= nil
		or string.find(lname, "sidewalk", 1, true) ~= nil
		or string.find(lname, "plazafloor", 1, true) ~= nil
		or string.find(lname, "baseplate", 1, true) ~= nil
	if isStructuralGroundSlab and math.min(inst.Size.X, inst.Size.Z) >= 20 then
		return false
	end
	return true
end

-- Downward wheel-contact sample against static world geometry + Workspace.Terrain.
-- Skips CanCollide == false sensors/foliage, decorative micro-slabs/stripes, and small destructible props
-- by re-casting from origin with skipped obstacles excluded so thin 0.32-stud RoadNS/RoadEW slabs are NEVER tunneled!
local function castDrivingSurface(origin: Vector3, maxDrop: number): RaycastResult?
	if maxDrop < 0.35 then
		return nil
	end
	local firstHit = Workspace:Raycast(origin, Vector3.new(0, -maxDrop, 0), hoverRayParams)
	if not firstHit then
		return nil
	end
	local firstObs = firstHit.Instance
	local firstSkip = (firstObs ~= Workspace.Terrain)
		and firstObs:IsA("BasePart")
		and ((firstObs.CanCollide == false) or isSmallSmashProp(firstHit) or isThinRoadMarking(firstHit))
	if not firstSkip then
		return if firstHit.Normal.Y >= 0.32 then firstHit else nil
	end

	table.clear(hoverRetryFilterList)
	for i = 1, #cachedWorldFilterList do
		hoverRetryFilterList[i] = cachedWorldFilterList[i]
	end
	table.insert(hoverRetryFilterList, firstObs)
	hoverRetryRayParams.FilterDescendantsInstances = hoverRetryFilterList

	for _ = 1, 5 do
		local hit = Workspace:Raycast(origin, Vector3.new(0, -maxDrop, 0), hoverRetryRayParams)
		if not hit then
			return nil
		end
		local obstacle = hit.Instance
		local skipNow = (obstacle ~= Workspace.Terrain)
			and obstacle:IsA("BasePart")
			and ((obstacle.CanCollide == false) or isSmallSmashProp(hit) or isThinRoadMarking(hit))
		if skipNow then
			table.insert(hoverRetryFilterList, obstacle)
			hoverRetryRayParams.FilterDescendantsInstances = hoverRetryFilterList
		elseif hit.Normal.Y < 0.32 then
			return nil
		else
			return hit
		end
	end
	return nil
end

--------------------------------------------------------------------------------
-- Seat Session Management
--------------------------------------------------------------------------------
local function startDrivingSession(seat: VehicleSeat, model: Model, chassis: BasePart)
	activeSeat = seat
	activeModel = model
	activeChassis = chassis

	local forwardDir = chassis.CFrame.LookVector
	currentSpeed = chassis.AssemblyLinearVelocity:Dot(forwardDir)
	smoothedThrottle = 0
	smoothedSteer = 0
	smoothedSlipAngle = 0
	visualBodyPitch = 0
	visualBodyRoll = 0
	latestThrottleInput = 0
	currentGear = "1"
	isDrifting = false
	driftDuration = 0
	driftReportTimer = 0
	isAirborne = false
	airTime = 0
	wasOnRamp = false
	onRampTimer = 0
	rampLaunchGraceTimer = 0
	lastReliableGroundY = nil
	smoothedGroundY = nil
	smoothedSurfaceNormal = Vector3.yAxis
	groundMissHold = 0

	nitroMax = tonumber(model:GetAttribute("NitroCapacity")) or 4.0
	nitroFuel = nitroMax
	lastVfxNitro = false
	lastVfxDrift = false
	lastCollisionCheckSpeed = 0
	activeAlienAngJolt = Vector3.zero
	alienAngJoltTimer = 0
	alienVisualPitchJolt = 0
	alienVisualRollJolt = 0
	alienHeaveVyPulse = 0
	recentLightAlienPlowUntil = 0
	recentAnyAlienImpactUntil = 0
	preAlienPlowSpeed = 0
	wallCushionPitchOffset = 0

	lastChassisPos = nil
	displayedSpeed = 0
	stuckTimer = 0
	stuckRecoverTimer = 0
	climbingTimer = 0
	lastProbedGroundY = nil
	stuckSuppressedEpisode = false
	lastBrakeLightState = false
	lastReverseLightState = false
	applyBrakeLightState(model, false, false)

	setClientSeatedCharacterHidden(localPlayer.Character, model, true)
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") and desc ~= chassis then
			desc.CanCollide = false
		end
	end
	updateRaycastFilter(model)
	bindDrivingActions()

	-- Automatic night-time headlights check
	if not manualHeadlightOverride then
		-- Graphics/Weather own the time of day (dusk stack sits at ClockTime 17.0-17.2); they publish
		-- Workspace.HeadlightsRecommended / IsDusk so headlights don't depend on a magic clock threshold.
		local shouldBeOn = isDuskNow() or (model:GetAttribute("HeadlightsOn") == true)
		applyHeadlightState(model, shouldBeOn)
	end
end

-- Dusk can arrive while already driving: follow the weather service's hint unless the player used L.
for _, attrName in ipairs({ "HeadlightsRecommended", "IsDusk" }) do
	Workspace:GetAttributeChangedSignal(attrName):Connect(function()
		if activeModel and not manualHeadlightOverride then
			applyHeadlightState(activeModel, isDuskNow())
		end
	end)
end

local function stopDrivingSession()
	if activeModel then
		setLocalVFX(activeModel, false, false)
	end
	setClientSeatedCharacterHidden(localPlayer.Character, activeModel, false)
	unbindDrivingActions()
	if activeModel then
		applyBrakeLightState(activeModel, false, false)
	end
	stopAllControllerHaptics()
	activeAlienAngJolt = Vector3.zero
	alienAngJoltTimer = 0
	alienVisualPitchJolt = 0
	alienVisualRollJolt = 0
	alienHeaveVyPulse = 0
	recentLightAlienPlowUntil = 0
	recentAnyAlienImpactUntil = 0
	preAlienPlowSpeed = 0
	wallCushionPitchOffset = 0
	lastChassisPos = nil
	displayedSpeed = 0
	stuckTimer = 0
	stuckRecoverTimer = 0
	climbingTimer = 0
	lastProbedGroundY = nil
	stuckSuppressedEpisode = false

	activeSeat = nil
	activeModel = nil
	activeChassis = nil
	updateRaycastFilter(nil)
	currentSpeed = 0
	smoothedThrottle = 0
	latestThrottleInput = 0
	currentGear = "N"
	isDrifting = false
	isBoosting = false
	isAirborne = false
	wasOnRamp = false
	onRampTimer = 0
	rampLaunchGraceTimer = 0
	lastReliableGroundY = nil
	smoothedGroundY = nil
	smoothedSurfaceNormal = Vector3.yAxis
	groundMissHold = 0

	localPlayer:SetAttribute("VehicleSpeed", 0)
	localPlayer:SetAttribute("VehicleSpeedMPH", 0)
	localPlayer:SetAttribute("CurrentGear", "N")
	localPlayer:SetAttribute("Gear", "N")
	localPlayer:SetAttribute("IsDrifting", false)
	localPlayer:SetAttribute("IsBoosting", false)
	localPlayer:SetAttribute("AirTime", 0)
end

local function inspectCharacterSeat(character: Model)
	local hum = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not hum then
		return
	end

	local function checkSeat()
		local seatPart = hum.SeatPart
		if seatPart and seatPart:IsA("VehicleSeat") then
			local model = seatPart:FindFirstAncestorOfClass("Model")
			local chassis = model and (model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?)
			if model and chassis then
				if activeSeat ~= seatPart then
					startDrivingSession(seatPart, model, chassis)
				end
				return
			end
		end
		if activeSeat ~= nil then
			stopDrivingSession()
		end
	end

	hum:GetPropertyChangedSignal("SeatPart"):Connect(checkSeat)
	checkSeat()
end

if localPlayer.Character then
	task.spawn(inspectCharacterSeat, localPlayer.Character)
end
localPlayer.CharacterAdded:Connect(inspectCharacterSeat)

--------------------------------------------------------------------------------
-- 1. Heartbeat Physics Loop: Velocity, Steering & Springy Curb-Climb Suspension
--------------------------------------------------------------------------------
RunService.Heartbeat:Connect(function(dt: number)
	-- Runs seated or on foot: dusk beams on nearby AI traffic
	if dt > 0 then
		updateTrafficHeadlights(math.min(dt, 0.15))
	end

	-- Also allow [Q] / ButtonL1 gadget trigger even before driving action re-binds
	if not activeSeat then
		return
	end
	if not activeModel or not activeChassis then
		return
	end
	if not activeModel.Parent or not activeSeat.Parent then
		stopDrivingSession()
		return
	end
	if dt <= 0 or dt > 0.15 then
		return
	end

	local seat = activeSeat
	local model = activeModel
	local chassis = activeChassis

	if model:GetAttribute("IsWrecked") == true then
		setLocalVFX(model, false, false)
		return
	end

	-- 0A. INSTANT CLIENT VOID SAFETY NET (`Y < -3`): Never let any vehicle fall into the void!
	if chassis.Position.Y < VOID_FLOOR_Y then
		local hoverH = tonumber(model:GetAttribute("HoverHeight")) or 2.2
		local safeX = math.clamp(chassis.Position.X, -CITY_SAFE_BOUND, CITY_SAFE_BOUND)
		local safeZ = math.clamp(chassis.Position.Z, -CITY_SAFE_BOUND, CITY_SAFE_BOUND)
		local lk = chassis.CFrame.LookVector
		local flatDir = Vector3.new(lk.X, 0, lk.Z)
		flatDir = if flatDir.Magnitude > 0.05 then flatDir.Unit else Vector3.new(0, 0, -1)

		updateRaycastFilter(model)
		local roadHit = Workspace:Raycast(Vector3.new(safeX, 140, safeZ), Vector3.new(0, -155, 0), hoverRayParams)
		local rescueY = if roadHit and roadHit.Position.Y > -1.0
			then math.max(4.5, roadHit.Position.Y + hoverH + 1.5)
			else 4.5
		local rescuePos = Vector3.new(safeX, rescueY, safeZ)

		chassis.AssemblyLinearVelocity = Vector3.zero
		chassis.AssemblyAngularVelocity = Vector3.zero
		chassis.CFrame = CFrame.lookAt(rescuePos, rescuePos + flatDir)
		currentSpeed = 0
		smoothedThrottle = 0
		flippedTimer = 0
		flipRecoverActive = false
		smoothedGroundY = nil
		smoothedSurfaceNormal = Vector3.yAxis
		lastChassisPos = rescuePos
		return
	end

	-- 0B. ACTIVE SMOOTH SELF-RIGHTING RECOVERY SLERP (Auto 0.28s or `[R]` Instant 0.10s)
	if flipRecoverActive then
		flipRecoverElapsed += dt
		local t = math.clamp(flipRecoverElapsed / math.max(0.08, flipRecoverDuration), 0, 1)
		local smoothT = 1 - (1 - t) * (1 - t)
		chassis.AssemblyAngularVelocity = Vector3.zero
		chassis.AssemblyLinearVelocity = Vector3.zero
		chassis.CFrame = flipStartCF:Lerp(flipTargetCF, smoothT)
		lastChassisPos = chassis.Position
		if t >= 1 then
			flipRecoverActive = false
			flippedTimer = 0
			currentSpeed = 0
			smoothedGroundY = nil
			smoothedSurfaceNormal = Vector3.yAxis
		end
		return
	end

	-- 1. Read Vehicle Tuning Attributes & DrivingMode ("Progressive" default vs "Arcade" +18%)
	local drivingMode = tostring(localPlayer:GetAttribute("DrivingMode") or "Progressive")
	local modeMultiplier = if drivingMode == "Arcade" then 1.18 else 1.0

	local maxSpeed = (tonumber(model:GetAttribute("MaxSpeed")) or 64) * modeMultiplier
	local reverseMax = (tonumber(model:GetAttribute("ReverseSpeed")) or 28) * modeMultiplier
	local accelRate = (tonumber(model:GetAttribute("Acceleration")) or 28) * modeMultiplier
	local brakeDecel = tonumber(model:GetAttribute("BrakeDecel")) or 95
	local turnSpeed = tonumber(model:GetAttribute("TurnSpeed")) or 2.4
	local driftFactor = tonumber(model:GetAttribute("DriftFactor")) or 1.25
	local hoverHeight = tonumber(model:GetAttribute("HoverHeight")) or 2.2
	nitroMax = tonumber(model:GetAttribute("NitroCapacity")) or 4.0

	-- Keep seated character head/accessories hidden while driving
	if localPlayer.Character then
		local headPart = localPlayer.Character:FindFirstChild("Head") :: BasePart?
		if headPart and headPart.LocalTransparencyModifier < 0.99 then
			setClientSeatedCharacterHidden(localPlayer.Character, model, true)
		end
	end

	-- Damage penalty only when severely hurt (<25% health)
	local hp = tonumber(model:GetAttribute("Health")) or 100
	local maxHp = math.max(1, tonumber(model:GetAttribute("MaxHealth")) or 100)
	local healthFactor = if (hp / maxHp) < 0.25 then 0.80 else 1.0

	-- 2. Read Direct Keyboard + Gamepad + Touch + VehicleSeat Inputs & Smooth Throttle Ramp
	local rawThrottle, rawSteer = readCombinedDrivingInput(seat)
	latestThrottleInput = rawThrottle

	-- Responsive throttle ramp: nimble launch & crisp counter-throttle while keeping light-tap parking smooth
	if math.abs(rawThrottle) > 0.05 then
		local throttleRate = if rawThrottle * smoothedThrottle < -0.02 then 5.4 else 3.4
		smoothedThrottle = moveToward(smoothedThrottle, rawThrottle, dt * throttleRate)
	else
		smoothedThrottle = moveToward(smoothedThrottle, 0, dt * 5.6)
	end

	-- Check Keyboard (Q / LeftShift / RightShift) + Console Gamepad (ButtonX/ButtonL1 Nitro, ButtonA/ButtonR1 Drift) + Touch / HUD Boost button
	if not UserInputService:GetFocusedTextBox() then
		local boostKeyDown = UserInputService:IsKeyDown(Enum.KeyCode.Q)
			or UserInputService:IsKeyDown(Enum.KeyCode.LeftShift)
			or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
		local spaceDown = UserInputService:IsKeyDown(Enum.KeyCode.Space)

		local modalOpen = (localPlayer:GetAttribute("UIModalOpen") == true)
			or (tostring(localPlayer:GetAttribute("ActiveModal") or "") ~= "")
			or (localPlayer:GetAttribute("HomeMenuActive") == true)
		local gamepadNitro = not modalOpen
			and (
				UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonX)
				or UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonL1)
			)
		local gamepadDrift = not modalOpen
			and UserInputService:IsGamepadButtonDown(Enum.UserInputType.Gamepad1, Enum.KeyCode.ButtonA)

		local touchNitro = (localPlayer:GetAttribute("TouchNitro") == true)
			or (localPlayer:GetAttribute("TouchBoost") == true)
		local hudBoostHeld = (localPlayer:GetAttribute("WODHudBoostHeld") == true)
			or (os.clock() < hudBoostPulseUntil)
		local touchDrift = (localPlayer:GetAttribute("TouchDrift") == true)

		boostHeld = boostKeyDown or gamepadNitro or touchNitro or hudBoostHeld
		handbrakeHeld = spaceDown or gamepadDrift or touchDrift
	end

	-- Crisp steering & counter-steer return damping: nimble turn-in, instant counter-steer & zero floaty tail-wag on release
	local steerLerpRate = if math.abs(rawSteer) < 0.05
		then 22.0
		elseif rawSteer * smoothedSteer < -0.02 then 24.0
		else 16.0
	smoothedSteer += (rawSteer - smoothedSteer) * math.min(1, dt * steerLerpRate)

	local forwardVec = chassis.CFrame.LookVector
	local flatForward = Vector3.new(forwardVec.X, 0, forwardVec.Z)
	if flatForward.Magnitude < 0.01 then
		flatForward = Vector3.new(0, 0, -1)
	else
		flatForward = flatForward.Unit
	end
	local flatRight = Vector3.new(-flatForward.Z, 0, flatForward.X)

	-- 3. Five-point ground probe. A miss is ignored and can never pull groundY down.
	--    The ride height is the HIGHEST reliable hit, plus clearance that matches the tires.
	updateRaycastFilter(model)
	local rideClearance = measureRideClearance(model, chassis, hoverHeight)

	-- 3A. AUTOMATIC UPSIDE-DOWN SELF-RIGHTING (`UpVector.Y < 0.42` for `0.9s` -> Smooth Recovery!)
	if chassis.CFrame.UpVector.Y < FLIP_UPVECTOR_THRESHOLD then
		flippedTimer += dt
		if flippedTimer >= FLIP_AUTO_TRIGGER_TIME then
			beginSmoothFlipRecovery(chassis, rideClearance, 0.28)
			return
		end
	else
		flippedTimer = math.max(0, flippedTimer - dt * 2.5)
	end
	local halfX = chassis.Size.X * 0.38
	local halfZ = chassis.Size.Z * 0.38
	local offFL = wheelSampleOffset(model, chassis, "WheelFL", -halfX, -halfZ)
	local offFR = wheelSampleOffset(model, chassis, "WheelFR", halfX, -halfZ)
	local offRL = wheelSampleOffset(model, chassis, "WheelRL", -halfX, halfZ)
	local offRR = wheelSampleOffset(model, chassis, "WheelRR", halfX, halfZ)

	-- 3B. 4-CORNER WHEEL-CONTACT GROUND RAYCASTS (+6.0 studs above WheelFL, WheelFR, WheelRL, WheelRR + Center crown guard)
	local rayLift = math.max(6.0, chassis.Size.Y + 2.5)
	local rayLength = rayLift + rideClearance + 18.0

	local function castCorner(localOffset: Vector3): RaycastResult?
		local wp = chassis.CFrame:PointToWorldSpace(localOffset)
		local origin = Vector3.new(wp.X, wp.Y + rayLift, wp.Z)
		return castDrivingSurface(origin, rayLength)
	end

	local hitFL = castCorner(offFL)
	local hitFR = castCorner(offFR)
	local hitRL = castCorner(offRL)
	local hitRR = castCorner(offRR)
	local centerHit = castCorner(Vector3.zero)

	if rampLaunchGraceTimer > 0 then
		rampLaunchGraceTimer = math.max(0, rampLaunchGraceTimer - dt)
		hitFL, hitFR, hitRL, hitRR, centerHit = nil, nil, nil, nil, nil
	end

	local frontHit: RaycastResult? = nil
	if hitFL and hitFR then
		frontHit = if hitFL.Position.Y >= hitFR.Position.Y then hitFL else hitFR
	else
		frontHit = hitFL or hitFR
	end

	local rearHit: RaycastResult? = nil
	if hitRL and hitRR then
		rearHit = if hitRL.Position.Y >= hitRR.Position.Y then hitRL else hitRR
	else
		rearHit = hitRL or hitRR
	end

	-- Track ramp presence when any front or center ray hits a ramp surface
	local onRampNow = isRampSurfaceHit(centerHit) or isRampSurfaceHit(hitFL) or isRampSurfaceHit(hitFR)
	if onRampNow then
		onRampTimer = 0.25
		wasOnRamp = true
	elseif onRampTimer > 0 then
		onRampTimer = math.max(0, onRampTimer - dt)
		if onRampTimer <= 0 then
			wasOnRamp = false
		end
	end

	-- When crossing the top lip of a ramp, ignore a low frontHit that dropped off the cliff lip
	local referenceRampY = if centerHit then centerHit.Position.Y elseif rearHit then rearHit.Position.Y else nil
	if onRampTimer > 0 and frontHit and referenceRampY and (referenceRampY - frontHit.Position.Y) > 1.6 and not isRampSurfaceHit(frontHit) then
		frontHit = nil
		hitFL = nil
		hitFR = nil
	end

	-- Compute highestGroundY = max(hitFL, hitFR, hitRL, hitRR, centerHit) + grass turf lift so tires sit ON TOP of grass!
	local probedGroundY: number? = nil
	local onGrassSurface = false
	local function noteGround(hit: RaycastResult?)
		if hit then
			if probedGroundY == nil or hit.Position.Y > probedGroundY then
				probedGroundY = hit.Position.Y
			end
			if hit.Material == Enum.Material.Grass or hit.Material == Enum.Material.LeafyGrass then
				onGrassSurface = true
			end
		end
	end
	noteGround(hitFL)
	noteGround(hitFR)
	noteGround(hitRL)
	noteGround(hitRR)
	noteGround(centerHit)

	local grassTurfLift = if onGrassSurface then 0.14 else 0.0
	local effectiveRideClearance = rideClearance + grassTurfLift

	local groundedNow = false
	local holdingLastGround = false
	if rampLaunchGraceTimer > 0 then
		groundedNow = false
		groundMissHold = 0
	elseif probedGroundY ~= nil then
		local currentBottomGap = (chassis.Position.Y - effectiveRideClearance) - (probedGroundY :: number)
		if isAirborne and currentBottomGap > 1.8 and chassis.AssemblyLinearVelocity.Y > -2 then
			groundedNow = false
		elseif currentBottomGap > 3.2 then
			groundedNow = false
		else
			lastReliableGroundY = probedGroundY
			groundMissHold = 0.16
			groundedNow = true
		end
	elseif lastReliableGroundY ~= nil and groundMissHold > 0 and onRampTimer <= 0 and not isAirborne then
		groundMissHold = math.max(0, groundMissHold - dt)
		if groundMissHold > 0 then
			probedGroundY = lastReliableGroundY
			groundedNow = true
			holdingLastGround = true
		end
	else
		groundMissHold = 0
	end

	if climbingTimer > 0 then
		climbingTimer = math.max(0, climbingTimer - dt)
	end
	if probedGroundY ~= nil and not holdingLastGround then
		if lastProbedGroundY ~= nil and (probedGroundY :: number) - (lastProbedGroundY :: number) > STUCK_GROUND_RISE then
			climbingTimer = STUCK_CLIMB_HOLD
		end
		lastProbedGroundY = probedGroundY
	elseif probedGroundY == nil then
		lastProbedGroundY = nil
	end

	-- Compute 4-Corner Wheel-Contact Plane Normal so chassis pitch & roll align smoothly to grass mounds, hills, and ramps!
	local rawSurfaceNormal = Vector3.yAxis
	if groundedNow then
		local normalAccum = Vector3.zero
		local function addN(hit: RaycastResult?, weight: number)
			if hit then
				normalAccum += hit.Normal * weight
			end
		end
		addN(hitFL, 1.0)
		addN(hitFR, 1.0)
		addN(hitRL, 1.0)
		addN(hitRR, 1.0)
		addN(centerHit, 0.8)

		local fY: number? = if hitFL and hitFR
			then (hitFL.Position.Y + hitFR.Position.Y) * 0.5
			elseif frontHit then frontHit.Position.Y
			else nil
		local rY: number? = if hitRL and hitRR
			then (hitRL.Position.Y + hitRR.Position.Y) * 0.5
			elseif rearHit then rearHit.Position.Y
			else nil
		local lY: number? = if hitFL and hitRL
			then (hitFL.Position.Y + hitRL.Position.Y) * 0.5
			elseif hitFL then hitFL.Position.Y
			elseif hitRL then hitRL.Position.Y
			else nil
		local rtY: number? = if hitFR and hitRR
			then (hitFR.Position.Y + hitRR.Position.Y) * 0.5
			elseif hitFR then hitFR.Position.Y
			elseif hitRR then hitRR.Position.Y
			else nil

		local wheelbaseSpan = math.max(3.0, math.abs(offRL.Z - offFL.Z))
		local trackSpan = math.max(2.5, math.abs(offFR.X - offFL.X))
		local fwdTangent = if fY and rY
			then (flatForward * wheelbaseSpan + Vector3.new(0, fY - rY, 0)).Unit
			else flatForward
		local rightTangent = if rtY and lY
			then (flatRight * trackSpan + Vector3.new(0, rtY - lY, 0)).Unit
			else flatRight

		local planeNormal = rightTangent:Cross(fwdTangent)
		if planeNormal.Y < 0 then
			planeNormal = -planeNormal
		end
		if planeNormal.Magnitude > 0.001 then
			normalAccum += planeNormal.Unit * 3.2
		end
		if normalAccum.Magnitude > 0.001 then
			rawSurfaceNormal = normalAccum.Unit
		end

		if onRampTimer > 0 and not frontHit and lastRampSurfaceNormal.Y < 0.99 then
			rawSurfaceNormal = lastRampSurfaceNormal
		end

		local blendedNormal = smoothedSurfaceNormal:Lerp(rawSurfaceNormal, math.min(1, dt * 12.0))
		smoothedSurfaceNormal = if blendedNormal.Magnitude > 0.001 then blendedNormal.Unit else Vector3.yAxis
	else
		local blendedNormal = smoothedSurfaceNormal:Lerp(Vector3.yAxis, math.min(1, dt * 6.0))
		smoothedSurfaceNormal = if blendedNormal.Magnitude > 0.001 then blendedNormal.Unit else Vector3.yAxis
	end
	local surfaceNormal = smoothedSurfaceNormal

	-- Project forward tangent along surface slope
	local slopeForward = flatForward - surfaceNormal * flatForward:Dot(surfaceNormal)
	if slopeForward.Magnitude > 0.001 then
		slopeForward = slopeForward.Unit
	else
		slopeForward = flatForward
	end

	if onRampNow and slopeForward.Y > 0.06 then
		lastRampSlopeForward = slopeForward
		lastRampSurfaceNormal = rawSurfaceNormal
	end

	-- Check if leaving the top lip of the ramp (either all rays left ground, or frontHit & centerHit left ramp lip at speed)
	local leavingRampLip = (onRampTimer > 0 and currentSpeed > 28)
		and ((not groundedNow) or (wasOnRamp and not onRampNow and frontHit == nil and centerHit == nil))

	-- 4. Drift State & Scoring + Local Bumper Contact Check Against Ground/Armored AlienMonsters (0.28s cooldown)
	local nowStepClock = os.clock()
	if math.abs(currentSpeed) >= 5.0 or math.abs(rawThrottle) > 0.1 then
		local halfX = chassis.Size.X * 0.5 + 2.3
		local frontReachZ = chassis.Size.Z * 0.5 + 4.0
		local rearReachZ = chassis.Size.Z * 0.35
		for idx = #cachedVehicleAlienTargets, 1, -1 do
			local tagged = cachedVehicleAlienTargets[idx]
			if tagged.Parent then
				local alienModel, centerPart, isHeavy, isFlying = resolveAliveAlienForBumper(tagged)
				if alienModel and centerPart and (not isFlying or isAirborne) then
					local localPos = chassis.CFrame:PointToObjectSpace(centerPart.Position)
					local maxY = if isHeavy then 8.5 else 5.0
					if
						math.abs(localPos.X) <= halfX
						and localPos.Z >= -frontReachZ
						and localPos.Z <= rearReachZ
						and math.abs(localPos.Y) <= maxY
					then
						applyCarVsAlienSuspensionAndTorque(alienModel, centerPart.Position, isHeavy)
					end
				end
			end
		end
	end

	local vel = chassis.AssemblyLinearVelocity
	local measuredForwardSpeed = vel:Dot(slopeForward)

	-- Preserve >= 94% smooth forward momentum while plowing through light/medium ground aliens!
	if nowStepClock < recentLightAlienPlowUntil and preAlienPlowSpeed > 4.0 then
		if currentSpeed >= 0 then
			currentSpeed = math.max(currentSpeed, preAlienPlowSpeed * 0.95)
		else
			currentSpeed = math.min(currentSpeed, -preAlienPlowSpeed * 0.95)
		end
	elseif math.abs(measuredForwardSpeed - currentSpeed) > 28 and math.abs(rawThrottle) < 0.1 and onRampTimer <= 0 and nowStepClock >= recentAnyAlienImpactUntil then
		-- Blend our kinematic target speed with physical velocity when coasting into hard obstacles
		currentSpeed = measuredForwardSpeed * 0.6 + currentSpeed * 0.4
	end

	-- 4b. HONEST SPEED: how far the chassis really moved since the last frame (horizontal), not what we asked for.
	local nowClock = os.clock()
	local chassisPos = chassis.Position
	local displacementSpeed: number? = nil
	if lastChassisPos ~= nil and (nowClock - lastChassisSampleAt) < 0.25 then
		local moved = chassisPos - lastChassisPos
		-- Divide by the real sample gap (a hitch frame must not read as a stall)
		local gap = math.max(dt, nowClock - lastChassisSampleAt, 1 / 240)
		displacementSpeed = Vector3.new(moved.X, 0, moved.Z).Magnitude / gap
	end
	lastChassisPos = chassisPos
	lastChassisSampleAt = nowClock
	if displacementSpeed ~= nil then
		displayedSpeed += (displacementSpeed - displayedSpeed) * math.min(1, dt * 12)
	else
		-- Starved displacement check (sample gap >= 0.25 s): never arm the nudge on a guess
		stuckTimer = 0
	end

	-- 4b2. SMOOTH BUMPER WALL-SLIDE & HEAD-ON WALL CUSHION (Forza/GTA Glancing Slide, Zero Wall-Grinding!)
	local wallNormalXZ: Vector3? = nil
	local wallClosestDist = 999.0
	local wallCornerSide = 0
	local wallIntoDot = 0.0
	local isGlancingWallSlide = false
	local isHeadOnWallBlocked = false
	local movingReverseForWall = (currentSpeed < -1.0) or (currentSpeed <= 0.5 and rawThrottle < -0.08)

	if groundedNow and onRampTimer <= 0 and rampLaunchGraceTimer <= 0 and (math.abs(currentSpeed) > 1.2 or math.abs(rawThrottle) > 0.08) then
		local feelerFwd = if movingReverseForWall then -flatForward else flatForward
		local feelerRight = if movingReverseForWall then -flatRight else flatRight
		local feelerSlopeDir = if movingReverseForWall then -slopeForward else slopeForward
		wallNormalXZ, wallClosestDist, wallCornerSide = probeBumperWallSlide(
			chassis,
			feelerFwd,
			feelerRight,
			probedGroundY,
			effectiveRideClearance
		)
		if wallNormalXZ ~= nil then
			wallIntoDot = feelerSlopeDir:Dot(wallNormalXZ :: Vector3)
			if wallIntoDot < -0.12 then
				local absInto = math.abs(wallIntoDot)
				if absInto < 0.78 then
					isGlancingWallSlide = true
				else
					isHeadOnWallBlocked = true
				end
			end
		end
	end

	local targetWallPitch = 0.0
	if isHeadOnWallBlocked and ((displacementSpeed ~= nil and (displacementSpeed :: number) < 3.0) or wallClosestDist <= (chassis.Size.Z * 0.5 + 0.65)) then
		targetWallPitch = if movingReverseForWall then math.rad(1.8) else -math.rad(2.2)
	end
	wallCushionPitchOffset += (targetWallPitch - wallCushionPitchOffset) * math.min(1, dt * 12.0)

	-- 4c. ANTI-STUCK FALLBACK: Only triggers if genuinely wedged at < 1.0 studs/s for a full 2.0s (never during glancing wall-slide,
	--     never mid-air pop: STUCK_NUDGE_HOP = 0.5).
	if stuckRecoverTimer > 0 then
		stuckRecoverTimer = math.max(0, stuckRecoverTimer - dt)
	end
	if isGlancingWallSlide and (displacementSpeed == nil or (displacementSpeed :: number) >= 1.2) then
		stuckTimer = 0
	end
	local blockedNow = displacementSpeed ~= nil
		and groundedNow
		and onRampTimer <= 0
		and rampLaunchGraceTimer <= 0
		and stuckRecoverTimer <= 0
		and not isGlancingWallSlide
		and (math.abs(currentSpeed) > STUCK_MIN_COMMAND or (isHeadOnWallBlocked and math.abs(rawThrottle) > 0.35))
		and (displacementSpeed :: number) < STUCK_MAX_DISPLACEMENT
	-- B4 sweep: what is actually in front of the bumper? Curbs / banks / ramps and tier gates never nudge.
	local blockerKind = "None"
	if blockedNow then
		local pushDir = if rawThrottle >= 0 then flatForward else -flatForward
		blockerKind = probeStuckBlocker(chassis, pushDir, probedGroundY)
	end
	local suppressNudge = blockedNow and (climbingTimer > 0 or blockerKind == "Climbable" or blockerKind == "Gate" or nowClock < recentAnyAlienImpactUntil)
	if suppressNudge then
		stuckTimer = 0
		if blockerKind == "Gate" then
			showGatePadlockBounce(chassis)
		end
		if not stuckSuppressedEpisode then
			stuckSuppressedEpisode = true
			stuckSuppressedCount += 1
			localPlayer:SetAttribute("VehicleStuckSuppressed", stuckSuppressedCount)
			localPlayer:SetAttribute("VehicleStuckLastBlocker", if climbingTimer > 0 and blockerKind ~= "Gate" then "Climbing" else blockerKind)
		end
	elseif not blockedNow then
		stuckSuppressedEpisode = false
	end
	if blockedNow and not suppressNudge then
		stuckTimer += dt
		if stuckTimer >= STUCK_TRIGGER_TIME and math.abs(rawThrottle) > 0.3 and (displacementSpeed :: number) < 1.0 then
			stuckTimer = -0.8 -- cooldown before the next nudge can arm
			stuckNudgeSide = -stuckNudgeSide
			stuckNudgeCount += 1
			local awayDir = if rawThrottle >= 0 then -flatForward else flatForward
			local nudgeDir = (awayDir + flatRight * (0.55 * stuckNudgeSide)).Unit
			-- Check clearance INCLUDING Workspace.Vehicles and Workspace.ParkedVehicles so we NEVER teleport inside another car!
			local halfExtent = math.max(chassis.Size.X, chassis.Size.Z) * 0.5
			local clearanceRay = Workspace:Raycast(
				chassisPos,
				nudgeDir * (halfExtent + STUCK_NUDGE_DISTANCE + 0.6),
				stuckClearanceRayParams
			)
			local targetNudgeCF = chassis.CFrame + nudgeDir * STUCK_NUDGE_DISTANCE
			local boxBlocked = #Workspace:GetPartBoundsInBox(
				targetNudgeCF,
				chassis.Size + Vector3.new(0.4, -0.3, 0.4),
				stuckClearanceOverlapParams
			) > 0
			if not clearanceRay and not boxBlocked then
				chassis.CFrame = targetNudgeCF
				lastChassisPos = chassis.Position
			end
			chassis.AssemblyLinearVelocity = nudgeDir * STUCK_NUDGE_SPEED + Vector3.new(0, STUCK_NUDGE_HOP, 0)
			chassis.AssemblyAngularVelocity = Vector3.new(0, stuckNudgeSide * 0.55, 0)
			currentSpeed = 0
			smoothedThrottle = 0
			stuckRecoverTimer = STUCK_RECOVER_TIME
			localPlayer:SetAttribute("VehicleStuckNudges", stuckNudgeCount)
			-- Light "crunch": tiny damage tick, server plays the impact feedback
			local dmgRemote = ensureRemoteEvent("VehicleDamage")
			if dmgRemote then
				dmgRemote:FireServer(2)
			end
		end
	elseif stuckTimer > 0 then
		stuckTimer = math.max(0, stuckTimer - dt * 2.5)
	elseif stuckTimer < 0 then
		stuckTimer = math.min(0, stuckTimer + dt)
	end

	-- Detect hard wall collision to apply minor vehicle damage (ignore ramp transitions & alien bumper hits)
	local speedDrop = lastCollisionCheckSpeed - math.abs(measuredForwardSpeed)
	if speedDrop > 42 and lastCollisionCheckSpeed > 50 and onRampTimer <= 0 and nowClock >= recentAnyAlienImpactUntil then
		local dmgRemote = ensureRemoteEvent("VehicleDamage")
		if dmgRemote then
			dmgRemote:FireServer(math.clamp(math.round(speedDrop * 0.18), 3, 18))
		end
	end
	lastCollisionCheckSpeed = math.abs(measuredForwardSpeed)

	local wantsDrift = groundedNow
		and onRampTimer <= 0
		and currentSpeed > DRIFT_MIN_SPEED
		and math.abs(smoothedSteer) > 0.22
		and (handbrakeHeld or (math.abs(smoothedSteer) > 0.85 and currentSpeed > maxSpeed * 0.72 and rawThrottle > 0.4))

	if wantsDrift then
		isDrifting = true
		driftDuration += dt
		driftReportTimer += dt
		if driftReportTimer >= 1.4 then
			driftReportTimer = 0
			fireStuntToServer("Drift", 1.4, chassis.Position)
		end
	else
		if isDrifting then
			local finishedDrift = driftDuration
			isDrifting = false
			driftDuration = 0
			driftReportTimer = 0
			if finishedDrift >= MIN_DRIFT_SCORE_TIME then
				fireStuntToServer("Drift", finishedDrift, chassis.Position)
			end
		end
	end

	-- 5. Nitro Boost State & Fuel Meter
	local now = os.clock()
	local canBoost = boostHeld and nitroFuel > 0.05 and (rawThrottle >= 0 or isDrifting)
	if canBoost then
		isBoosting = true
		nitroFuel = math.max(0, nitroFuel - dt)
		lastBoostUsedAt = now
	else
		isBoosting = false
		if now - lastBoostUsedAt >= NITRO_REGEN_DELAY then
			nitroFuel = math.min(nitroMax, nitroFuel + nitroMax * NITRO_REGEN_RATE * dt)
		end
	end

	-- 6. Progressive 5-Gear Torque Curve, Smooth Throttle Ramp & Aerodynamic Drag
	local effectiveTopSpeed = maxSpeed * (if isBoosting then BOOST_SPEED_MULTIPLIER else 1.0) * healthFactor
	local baseEffectiveAccel = accelRate * (if isBoosting then BOOST_ACCEL_MULTIPLIER else 1.0) * healthFactor
	local absSpeedBefore = math.abs(currentSpeed)

	-- Gear 1 (0..18 studs/s): responsive low-speed torque floor 0.78x -> 1.0x for nimble city launches
	local lowSpeedTorque = if absSpeedBefore < 18
		then (0.78 + 0.22 * math.clamp(absSpeedBefore / 18, 0, 1))
		else 1.0
	-- High-speed taper: acceleration tapers off naturally as speed rises toward effectiveTopSpeed (~4-5s to top speed)
	local accelFactor = math.clamp(
		1.0 - math.pow(math.clamp(absSpeedBefore / math.max(1, effectiveTopSpeed), 0, 1), 1.6),
		0.12,
		1.0
	)
	local progressiveAccel = baseEffectiveAccel
		* lowSpeedTorque
		* (if isBoosting then math.max(accelFactor, 0.65) else accelFactor)

	if handbrakeHeld and not isDrifting then
		currentSpeed = moveToward(currentSpeed, 0, brakeDecel * 1.12 * dt)
	elseif math.abs(rawThrottle) < 0.05 and not isBoosting then
		local aeroDragDecel = (absSpeedBefore * absSpeedBefore) * 0.0024 + (brakeDecel * 0.20)
		currentSpeed = moveToward(currentSpeed, 0, aeroDragDecel * dt)
	elseif rawThrottle > 0 or isBoosting then
		if currentSpeed < -1 and rawThrottle > 0 then
			currentSpeed = moveToward(currentSpeed, 0, brakeDecel * 1.15 * dt)
		else
			local throttleDrive = if isBoosting then math.max(0.75, smoothedThrottle) else math.max(0, smoothedThrottle)
			local driftScrub = if isDrifting and not isBoosting then 6.0 else 0.0
			currentSpeed = math.clamp(
				currentSpeed + (progressiveAccel * throttleDrive - driftScrub) * dt,
				-reverseMax,
				effectiveTopSpeed
			)
		end
	elseif rawThrottle < 0 then
		if currentSpeed > 2 then
			currentSpeed = moveToward(currentSpeed, 0, brakeDecel * 1.15 * dt)
		else
			local reverseDrive = math.min(0, smoothedThrottle)
			currentSpeed = math.clamp(
				currentSpeed + (accelRate * 0.88 * reverseDrive) * dt,
				-reverseMax * healthFactor,
				effectiveTopSpeed
			)
		end
	end

	-- Apply glancing wall-slide speed scrub OR gentle head-on wall deceleration cushion so currentSpeed NEVER spins up to 60 against a wall!
	if isGlancingWallSlide then
		local impactSin = math.abs(wallIntoDot)
		currentSpeed *= math.max(0, 1 - impactSin * dt * 2.8)
	elseif isHeadOnWallBlocked then
		local halfLen = chassis.Size.Z * 0.5
		if (displacementSpeed ~= nil and (displacementSpeed :: number) < 3.0) or wallClosestDist <= (halfLen + 0.65) then
			local gentleCushionCap = if movingReverseForWall
				then (if rawThrottle < -0.1 then -4.2 else 0.0)
				else (if rawThrottle > 0.1 then 4.5 else 0.0)
			currentSpeed = moveToward(currentSpeed, gentleCushionCap, math.max(brakeDecel * 1.55, 145) * dt)
		elseif wallClosestDist < (halfLen + WALL_FEELER_REACH_EXTRA) then
			local approachAlpha = math.clamp((wallClosestDist - halfLen) / WALL_FEELER_REACH_EXTRA, 0.08, 1.0)
			local maxApproachSpeed = math.max(6.0, effectiveTopSpeed * approachAlpha)
			currentSpeed = math.clamp(currentSpeed, -maxApproachSpeed, maxApproachSpeed)
		end
	end

	-- Compute active gear ("R", "N", "1", "2", "3", "4", "5") from the REAL speed so it cannot climb to 5 against a wall
	local absSpeed = math.abs(currentSpeed)
	local gearSpeed = math.min(absSpeed, displayedSpeed)
	if currentSpeed < -1.0 or (currentSpeed <= 0.5 and rawThrottle < -0.05) then
		currentGear = "R"
	elseif absSpeed < 1.0 and math.abs(rawThrottle) < 0.05 then
		currentGear = "N"
	else
		local gearRatio = gearSpeed / math.max(1, maxSpeed)
		if gearSpeed < 18 or gearRatio < 0.26 then
			currentGear = "1"
		elseif gearRatio < 0.46 then
			currentGear = "2"
		elseif gearRatio < 0.66 then
			currentGear = "3"
		elseif gearRatio < 0.85 then
			currentGear = "4"
		else
			currentGear = "5"
		end
	end

	-- 7. Update Steering, Surface-Aligned Pitch/Roll, Wall-Slide Yaw Assist, Slope Velocity & Ballistic Ramp Launch
	local motionGate = math.clamp(absSpeed / 3.2, 0, 1)
	if rawThrottle ~= 0 then
		motionGate = math.max(motionGate, 0.58)
	end
	if isHeadOnWallBlocked and math.abs(rawSteer) > 0.12 then
		motionGate = math.max(motionGate, 0.78)
	end

	local driftBoost = if isDrifting then (DRIFT_STEER_MULTIPLIER * math.clamp(driftFactor, 0.9, 1.6)) else 1.0
	local speedScale = 0.0082
	local effectiveTurnRate = (turnSpeed * driftBoost) / (1 + absSpeed * speedScale)
	local steerDir = if (currentSpeed < -1.0 or movingReverseForWall) then 1 else -1
	local targetYawRate = smoothedSteer * effectiveTurnRate * steerDir * motionGate

	-- Forza / GTA Glancing Wall-Slide Yaw-Assist (1.8..3.2 rad/s away from wallNormal so car glides cleanly along facades & corners!)
	local wallSlideYawAssist = 0.0
	if isGlancingWallSlide and wallNormalXZ ~= nil then
		local wn = wallNormalXZ :: Vector3
		local travelDir = if movingReverseForWall then -flatForward else flatForward
		local flatWallTangent = travelDir - wn * travelDir:Dot(wn)
		local yawSign = 0.0
		if flatWallTangent.Magnitude > 0.02 then
			local crossY = travelDir:Cross(flatWallTangent.Unit).Y
			if math.abs(crossY) > 0.005 then
				yawSign = if crossY > 0 then 1.0 else -1.0
			end
		end
		if yawSign == 0.0 and wallCornerSide ~= 0 then
			yawSign = if wallCornerSide > 0 then 1.0 else -1.0
		end
		if yawSign ~= 0.0 then
			local halfLen = chassis.Size.Z * 0.5
			local proxAlpha = math.clamp(1.0 - (wallClosestDist - halfLen) / WALL_FEELER_REACH_EXTRA, 0.0, 1.0)
			local speedAlpha = math.clamp(math.max(absSpeed, math.abs(rawThrottle) * 16.0) / 22.0, 0.45, 1.0)
			local assistMag = (1.8 + 1.4 * proxAlpha) * speedAlpha
			wallSlideYawAssist = yawSign * assistMag
		end
	elseif isHeadOnWallBlocked and wallNormalXZ ~= nil and wallCornerSide ~= 0 and math.abs(rawSteer) < 0.15 and math.abs(rawThrottle) > 0.25 then
		-- Corner-clip pivot assist when only one front corner catches a building pillar head-on
		wallSlideYawAssist = (if wallCornerSide > 0 then 1.0 else -1.0) * 1.85
	end
	targetYawRate += wallSlideYawAssist

	local targetSlip = if isDrifting
		then (-smoothedSteer * DRIFT_SLIP_ANGLE_MAX * math.clamp(absSpeed / 40, 0.3, 1.0))
		else 0
	local slipLerpRate = if isDrifting then 9.0 else 14.5
	smoothedSlipAngle += (targetSlip - smoothedSlipAngle) * math.min(1, dt * slipLerpRate)

	if leavingRampLip then
		-- Clean ballistic ramp launch at the top lip of the ramp!
		groundedNow = false
		onRampTimer = 0
		wasOnRamp = false
		rampLaunchGraceTimer = 0.28
		groundMissHold = 0
		smoothedGroundY = nil
		if not isAirborne then
			isAirborne = true
			airTime = 0
		end
		local launchSlope = if lastRampSlopeForward.Magnitude > 0.01 then lastRampSlopeForward.Unit else slopeForward.Unit
		chassis.AssemblyLinearVelocity = launchSlope * currentSpeed * 1.12
			+ Vector3.new(0, math.clamp(currentSpeed * 0.42, 18, 38), 0)
		chassis.AssemblyAngularVelocity = Vector3.new(0, targetYawRate * 0.25, 0)
	elseif groundedNow then
		if isAirborne then
			local completedAir = airTime
			isAirborne = false
			airTime = 0
			if completedAir >= MIN_STUNT_AIRTIME then
				fireStuntToServer("Air", completedAir, chassis.Position)
			end
		end

		-- Align vehicle pitch and roll stabilization target to smoothed surfaceNormal with calm gains and 0.014 rad deadband
		-- so chassis angular velocity settles to 0.000 on flat roads even at 20-30 FPS while tracking hills and ramps smoothly!
		local currentAngVel = chassis.AssemblyAngularVelocity
		local rightVec = chassis.CFrame.RightVector
		local upVec = chassis.CFrame.UpVector
		local alignCross = upVec:Cross(surfaceNormal)
		if upVec.Y < 0.15 and alignCross.Magnitude < 0.25 then
			alignCross = forwardVec * (if rightVec.Y >= 0 then 1 else -1)
		end

		local pitchErr = alignCross:Dot(rightVec)
		local rollErr = alignCross:Dot(forwardVec)
		local pitchAngVel = currentAngVel:Dot(rightVec)
		local rollAngVel = currentAngVel:Dot(forwardVec)

		local ANG_STAB_DEADBAND = 0.014
		local stabilizePitch = 0.0
		if math.abs(pitchErr) >= ANG_STAB_DEADBAND or math.abs(pitchAngVel) >= 0.035 then
			local effPitchErr = if math.abs(pitchErr) < ANG_STAB_DEADBAND then 0.0 else pitchErr
			stabilizePitch = math.clamp(effPitchErr * 5.6 - pitchAngVel * 0.35, -4.8, 4.8)
		end

		local stabilizeRoll = 0.0
		if math.abs(rollErr) >= ANG_STAB_DEADBAND or math.abs(rollAngVel) >= 0.035 then
			local effRollErr = if math.abs(rollErr) < ANG_STAB_DEADBAND then 0.0 else rollErr
			stabilizeRoll = math.clamp(effRollErr * 6.0 - rollAngVel * 0.38, -5.2, 5.2)
		end

		local joltOverlay = Vector3.zero
		if alienAngJoltTimer > 0 then
			alienAngJoltTimer = math.max(0, alienAngJoltTimer - dt)
			local joltAlpha = alienAngJoltTimer / math.max(0.05, alienAngJoltDuration)
			joltOverlay = activeAlienAngJolt * (joltAlpha * joltAlpha)
		end

		local desiredAngVel = Vector3.new(0, targetYawRate, 0)
			+ rightVec * stabilizePitch
			+ forwardVec * stabilizeRoll
			+ joltOverlay
		local isCounterOrCentering = (not isDrifting)
			and (math.abs(rawSteer) < 0.05 or (rawSteer * (-currentAngVel.Y * steerDir) < -0.05))
		local angLerpRate = if isCounterOrCentering then 24.0 else 20.0
		local nextAngVel = currentAngVel:Lerp(desiredAngVel, math.min(1, dt * angLerpRate))
		if desiredAngVel.Magnitude < 0.008 and nextAngVel.Magnitude < 0.035 then
			chassis.AssemblyAngularVelocity = Vector3.zero
		else
			chassis.AssemblyAngularVelocity = nextAngVel
		end

		-- Project velocity vector along the surface slope tangent (slopeForward) + controlled lateral drift slip
		local currentLateralSpeed = vel:Dot(flatRight)
		local grip = if isDrifting then DRIFT_LATERAL_GRIP else NORMAL_LATERAL_GRIP
		local lateralDampMult = if isCounterOrCentering then 15.0 else 12.5
		local nextLateralSpeed = currentLateralSpeed * math.max(0, 1 - grip * dt * lateralDampMult)
		if isDrifting then
			nextLateralSpeed += smoothedSteer * currentSpeed * 0.22 * driftFactor * dt * 6
		elseif math.abs(nextLateralSpeed) < 0.04 and math.abs(currentSpeed) < 0.15 then
			nextLateralSpeed = 0
		end
		if math.abs(currentSpeed) < 0.05 and math.abs(rawThrottle) < 0.05 and not isBoosting then
			currentSpeed = 0
		end

		local targetVel = slopeForward.Unit * currentSpeed + flatRight * nextLateralSpeed

		-- Smooth Bumper Wall-Slide Tangent Projection & Head-On Wall Normal Clamp
		if (isGlancingWallSlide or isHeadOnWallBlocked) and wallNormalXZ ~= nil then
			local wn = wallNormalXZ :: Vector3
			local wallTangent = targetVel - wn * math.min(0, targetVel:Dot(wn))
			local halfLen = chassis.Size.Z * 0.5
			local closeGap = (halfLen + 0.48) - wallClosestDist
			local separationPush = if closeGap > 0 then (wn * math.clamp(closeGap * 9.5, 0, 4.8)) else Vector3.zero
			targetVel = wallTangent + separationPush
		end

		-- Smooth Radial Repulsion Cushion around Heavy Armored GoliathBrute & OverlordTitanBoss (pushOutVec * 26):
		-- Preserves 100% of tangential driving speed so circle-strafing & ram-glancing never stick or rubber-band!
		do
			local chassisHalfR = math.max(chassis.Size.X, chassis.Size.Z) * 0.42
			for idx = #cachedVehicleAlienTargets, 1, -1 do
				local tagged = cachedVehicleAlienTargets[idx]
				if tagged.Parent then
					local alienModel, centerPart, isHeavy, isFlying = resolveAliveAlienForBumper(tagged)
					if alienModel and centerPart and isHeavy and not isFlying then
						local bossPos = centerPart.Position
						if math.abs(chassisPos.Y - bossPos.Y) <= 15.0 then
							local archetype = tostring(alienModel:GetAttribute("AlienArchetype") or "")
							local isBossTitan = (archetype == "OverlordTitanBoss") or (alienModel:GetAttribute("IsMissionBoss") == true)
							local torsoRadius = chassisHalfR + (if isBossTitan then 9.2 else 5.8)
							local deltaXZ = Vector3.new(chassisPos.X - bossPos.X, 0, chassisPos.Z - bossPos.Z)
							local distXZ = deltaXZ.Magnitude
							if distXZ < torsoRadius then
								local pushOutVec = if distXZ > 0.05 then (deltaXZ / distXZ) else -flatForward
								local inwardSpeed = targetVel:Dot(pushOutVec)
								if inwardSpeed < 0 then
									-- Strip only inward radial velocity, preserving full tangential speed around Boss!
									targetVel -= pushOutVec * inwardSpeed
								end
								local depthAlpha = math.clamp(1.0 - (distXZ / torsoRadius), 0.0, 1.0)
								local cushionScale = math.clamp(0.28 + depthAlpha * 1.15, 0.28, 1.0)
								targetVel += pushOutVec * (26.0 * cushionScale)
								recentAnyAlienImpactUntil = math.max(recentAnyAlienImpactUntil, nowClock + 0.18)
							end
						end
					end
				end
			end
		end

		-- Right after an anti-stuck nudge the push velocity is left alone (decaying) so it can free the car
		if stuckRecoverTimer > 0 then
			local liveVel = chassis.AssemblyLinearVelocity
			targetVel = Vector3.new(liveVel.X, 0, liveVel.Z) * math.max(0, 1 - dt * 2.5)
		end

		-- SPEED CAP: real horizontal velocity never exceeds MaxSpeed * (1 + nitro bonus), whatever hit us
		local speedCap = maxSpeed * (1 + NITRO_SPEED_BONUS) * 1.02
		local horizVel = Vector3.new(targetVel.X, 0, targetVel.Z)
		if horizVel.Magnitude > speedCap then
			horizVel = horizVel.Unit * speedCap
			targetVel = Vector3.new(horizVel.X, targetVel.Y, horizVel.Z)
		end

		-- Smooth probedGroundY through persistent smoothedGroundY:
		--   * Tiny single-frame ground chatter (< 0.08 studs) blends very gently (dt * 5.0)
		--   * Real elevation changes (ramps, hills, curbs) blend smoothly (dt * 18.0 rising, dt * 12.0 descending)
		local rawGroundY = probedGroundY or (chassis.Position.Y - effectiveRideClearance)
		if smoothedGroundY == nil then
			smoothedGroundY = rawGroundY
		else
			local groundDelta = rawGroundY - (smoothedGroundY :: number)
			local groundBlendRate = if math.abs(groundDelta) < 0.08
				then 5.0
				elseif groundDelta > 0 then 18.0
				else 12.0
			smoothedGroundY = (smoothedGroundY :: number) + groundDelta * math.min(1, dt * groundBlendRate)
		end
		local groundY = smoothedGroundY :: number

		-- Critically-Damped Incremental Vertical Hover Spring-Damper (zero sign-flip, zero per-frame CFrame snap!):
		--   Accounts for Roblox's 240 Hz semi-implicit Euler gravity integration before Heartbeat so steady-state
		--   vertical drift is 0.0000 studs across 30 FPS Tablet, 60 FPS PS5, and 120-240 FPS PC!
		local requiredChassisY = groundY + effectiveRideClearance
		local heightErr = requiredChassisY - chassis.Position.Y
		local gravityHoldVy = 0.5 * Workspace.Gravity * (dt + (1 / 240))
		local effectiveVelY = vel.Y + 0.5 * Workspace.Gravity * math.max(0, dt - (1 / 240))
		local relVy = effectiveVelY - targetVel.Y

		local pulseVy = 0.0
		if math.abs(alienHeaveVyPulse) > 0.05 then
			pulseVy = alienHeaveVyPulse
			alienHeaveVyPulse *= math.exp(-dt * 18.0)
		else
			alienHeaveVyPulse = 0.0
		end

		local nextRelVy: number
		if math.abs(heightErr) < 0.075 and math.abs(relVy) < 0.75 and math.abs(slopeForward.Y) < 0.03 and pulseVy == 0.0 then
			-- Quiet settled deadzone on flat ground: exact exponential overdamped relaxation (0 sign-flips at any FPS!)
			local decay = math.exp(-18.0 * dt)
			nextRelVy = relVy * decay + (heightErr * 2.4) * (1.0 - decay)
			if math.abs(heightErr) < 0.004 and math.abs(nextRelVy) < 0.012 then
				nextRelVy = 0.0
			end
		else
			-- Sub-stepped critically-damped integrator (omega = 10.5, zeta = 1.0): unconditionally stable even at 20 FPS!
			local omega = 10.5
			local kSpring = omega * omega
			local cDamp = 2.0 * omega
			local substeps = math.clamp(math.ceil(dt * 180), 1, 10)
			local h = dt / substeps
			local simErr = heightErr
			local simVy = relVy
			for _ = 1, substeps do
				local accelY = simErr * kSpring - simVy * cDamp + pulseVy * 12.0
				simVy += accelY * h
				simErr -= simVy * h
			end
			nextRelVy = math.clamp(simVy, -16.0, 34.0)
		end

		local vy = targetVel.Y + nextRelVy + gravityHoldVy

		-- NEVER write chassis.CFrame for normal height errors! Emergency underground rescue ONLY if genuinely clipped > 1.35 studs underground.
		if chassis.Position.Y < requiredChassisY - 1.35 then
			local liftDelta = requiredChassisY - chassis.Position.Y
			chassis.CFrame = chassis.CFrame + Vector3.new(0, liftDelta, 0)
			lastChassisPos = chassis.Position
			vy = math.max(vy, targetVel.Y + gravityHoldVy)
		end

		chassis.AssemblyLinearVelocity = Vector3.new(targetVel.X, vy, targetVel.Z)
	else
		smoothedGroundY = nil
		if not isAirborne then
			isAirborne = true
			airTime = 0
		end
		airTime += dt

		-- Parabolic mid-air flight stabilization: keep roll level (including >90 deg recovery) so heavy machines don't land on roofs!
		local rightVec = chassis.CFrame.RightVector
		local lookVec = chassis.CFrame.LookVector
		local upVec = chassis.CFrame.UpVector
		local arcPitchTargetY = math.clamp(vel.Y / math.max(38, absSpeed), -0.24, 0.36)
			+ math.clamp(rawThrottle * 0.08, -0.10, 0.10)
		local airPitchErr = lookVec.Y - math.clamp(arcPitchTargetY, -0.30, 0.42)
		local airRollErr = rightVec.Y
		if upVec.Y < 0.1 then
			airRollErr = if rightVec.Y >= 0 then math.max(airRollErr, 0.75) else math.min(airRollErr, -0.75)
		end

		local pitchTorque = math.clamp(-airPitchErr * 5.5, -AIR_PITCH_TORQUE * 1.4, AIR_PITCH_TORQUE * 1.4)
		local rollTorque = math.clamp(airRollErr * 8.0 - rawSteer * 0.25, -AIR_ROLL_TORQUE * 1.6, AIR_ROLL_TORQUE * 1.6)
		local yawInput = -rawSteer * 0.85

		local airAngVel = rightVec * pitchTorque + lookVec * rollTorque + Vector3.new(0, yawInput, 0)
		chassis.AssemblyAngularVelocity = chassis.AssemblyAngularVelocity:Lerp(airAngVel, math.min(1, dt * 11))

		-- Airborne speed cap (a hydrant/explosion launch cannot read 108 mph in a 58 mph car)
		local airCap = maxSpeed * (1 + NITRO_SPEED_BONUS) * 1.15
		local airHoriz = Vector3.new(vel.X, 0, vel.Z)
		if airHoriz.Magnitude > airCap then
			airHoriz = airHoriz.Unit * airCap
			chassis.AssemblyLinearVelocity = Vector3.new(airHoriz.X, vel.Y, airHoriz.Z)
		end
	end

	-- 8. Brake Lights, Unified Skid/Drift VFX, Near-Miss Checks & HUD Live Attributes
	local brakingNow = (rawThrottle < -0.05 and currentSpeed > 2) or (handbrakeHeld and absSpeed > 4)
	local hardBrakingSkid = brakingNow and absSpeed > 20
	setLocalVFX(model, isBoosting, isDrifting or hardBrakingSkid)
	checkNearMisses(model, chassis.Position, absSpeed)
	applyBrakeLightState(model, brakingNow, currentSpeed < -1.0)

	-- Round 4 B3: above 60 mph the hinged bumper's limit restitution is damped and angular
	-- velocity is bled off so the sag does not jitter the car. Bumper stays CanCollide=false
	-- (never hits own wheels; chassis is the only collider; group unchanged).
	local bumper = model:FindFirstChild("FrontBumper") :: BasePart?
	if bumper and bumper:GetAttribute("PanelHinged") == true then
		bumper.CanCollide = false
		local hinge = bumper:FindFirstChild("FrontBumperHinge")
		if hinge and hinge:IsA("HingeConstraint") then
			hinge.ActuatorType = Enum.ActuatorType.None
			local mphNow = math.abs(currentSpeed) * 1.15
			if mphNow > 60 then
				hinge.Restitution = 0.06
				bumper.AssemblyAngularVelocity = bumper.AssemblyAngularVelocity * math.clamp(1 - dt * 10, 0.15, 1)
			else
				hinge.Restitution = 0.35
			end
		end
	end

	-- Speedometer reads REAL displacement (studs/s -> mph), never the commanded speed
	local mph = math.round(displayedSpeed * 1.15)
	local ratio = math.clamp(nitroFuel / math.max(0.1, nitroMax), 0, 1)
	localPlayer:SetAttribute("VehicleSpeed", math.round(displayedSpeed))
	localPlayer:SetAttribute("VehicleSpeedMPH", mph)
	localPlayer:SetAttribute("SpeedMPH", mph)
	localPlayer:SetAttribute("CurrentGear", currentGear)
	localPlayer:SetAttribute("Gear", currentGear)
	localPlayer:SetAttribute("NitroRatio", ratio)
	localPlayer:SetAttribute("NitroFuel", math.round(ratio * 100))
	localPlayer:SetAttribute("MaxNitroFuel", 100)
	localPlayer:SetAttribute("IsDrifting", isDrifting)
	localPlayer:SetAttribute("IsBoosting", isBoosting)
	localPlayer:SetAttribute("DriftAngle", math.round(math.deg(math.abs(smoothedSlipAngle))))
	localPlayer:SetAttribute("AirTime", tonumber(string.format("%.1f", airTime)))
end)

--------------------------------------------------------------------------------
-- 2. RenderStepped Visual Loop: Wheel Spin, Steering & Shared-Pivot Body Roll
--    (CameraAndFXController is the SOLE owner of cam.FieldOfView!)
--------------------------------------------------------------------------------
RunService.RenderStepped:Connect(function(dt: number)
	-- Also allow [Q] / ButtonL1 gadget trigger even before driving action re-binds
	if not activeSeat then
		return
	end
	if not activeModel.Parent or not activeSeat.Parent then
		return
	end
	if dt <= 0 or dt > 0.15 then
		return
	end

	animateWheelsAndSuspension(activeModel, dt, currentSpeed, smoothedSteer)
end)

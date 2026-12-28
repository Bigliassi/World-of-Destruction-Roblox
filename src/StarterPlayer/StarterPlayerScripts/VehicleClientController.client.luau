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
local WALL_FEELER_REACH_EXTRA = 1.55  -- base forward-corner bumper sweep reach beyond chassis half-length
local WALL_GLANCE_MIN_DOT = 0.12      -- shallowest |dot(forward, wallNormal)| for glancing deflection
local WALL_GLANCE_MAX_DOT = 0.78      -- upper |dot(forward, wallNormal)| bound before head-on block
local PROACTIVE_RIGHTING_COS = 0.616  -- cos(52 deg): proactive roll/pitch self-righting torque threshold
local GATE_BOUNCE_COOLDOWN = 1.2      -- seconds between padlock bounces
local STEER_WHEEL_MAX = math.rad(40)  -- Round 4 B1: wheel C0 yaw vs steer input
-- Cabin cam toggle lives on LocalPlayer attribute "WODCabinCam" (boolean). Keyboard: C while
-- seated. V is already SpawnCar, so the dock icon (Engineer C) must SetAttribute this name.

-- Dusk lighting for other people's cars: cheap SpotLights on nearby AI traffic only (throttled ~9 Hz)
local TRAFFIC_LIGHT_RADIUS = 150
local TRAFFIC_LIGHT_RADIUS_SQ = TRAFFIC_LIGHT_RADIUS * TRAFFIC_LIGHT_RADIUS
local TRAFFIC_LIGHT_DROP_SQ = (TRAFFIC_LIGHT_RADIUS * 1.5) * (TRAFFIC_LIGHT_RADIUS * 1.5)
local TRAFFIC_LIGHT_MAX = 12
local TRAFFIC_LIGHT_SCAN_INTERVAL = 0.11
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
local nearMissTimestamps: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local lastCollisionCheckSpeed = 0
local displayedSpeed = 0              -- smoothed real displacement speed (studs/s) shown on the HUD

-- Dynamic Weight Transfer (critically-damped 2nd-order pitch dive/squat & lateral turn roll)
local dynWeightPitch = 0.0
local dynWeightPitchVel = 0.0
local dynWeightRoll = 0.0
local dynWeightRollVel = 0.0
local filteredLongAccel = 0.0
local prevSpeedForAccel = 0.0

-- Glancing Wall Scrape Feedback Cooldowns
local lastScrapeSparkAt = -10.0
local lastScrapeHapticAt = -10.0
local lastScrapeCameraAt = -10.0

-- Deduplicated HUD Attribute Cache (eliminates redundant per-frame SetAttribute signals)
local lastHudSpeed = -1
local lastHudMPH = -1
local lastHudGear = ""
local lastHudNitroPct = -1
local lastHudNitroRatio = -1.0
local lastHudDrifting: boolean? = nil
local lastHudBoosting: boolean? = nil
local lastHudDriftDeg = -1
local lastHudAirTenths = -1

local function resetHudAttributeCache()
	lastHudSpeed = -1
	lastHudMPH = -1
	lastHudGear = ""
	lastHudNitroPct = -1
	lastHudNitroRatio = -1.0
	lastHudDrifting = nil
	lastHudBoosting = nil
	lastHudDriftDeg = -1
	lastHudAirTenths = -1
end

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

-- Auto-Righting Flip Recovery, Void Rescue & Active Gadget (`[X]` / HUD) State
local FLIP_UPVECTOR_THRESHOLD = 0.42  -- UpVector.Y < 0.42 (~65 deg tilt or upside-down roof)
local FLIP_AUTO_TRIGGER_TIME = 0.36   -- 0.36s trigger + 0.22s slerp = 0.58s (< 0.65s!) automatic flip recovery
local VOID_FLOOR_Y = -3.0             -- Y < -3 -> instant client void rescue back onto valid road
local CITY_SAFE_BOUND = 1680          -- clamp X/Z inward within +-1680 studs on void rescue

local flippedTimer = 0
local flipRecoverActive = false
local flipRecoverElapsed = 0
local flipRecoverDuration = 0.22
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

-- Cheap dusk headlights on nearby AI traffic (client-only SpotLights, pooled, event-cached)
local trafficLightScanTimer = 0
local trafficSpotLights: { [Model]: SpotLight } = {}

type CachedTrafficEntry = {
	Model: Model,
	Lamp: BasePart?,
	LampChecked: boolean,
}

local cachedTrafficList: { CachedTrafficEntry } = {}
local cachedTrafficIndex: { [Model]: number } = {}

local function addCachedTrafficVehicle(inst: Instance)
	if not inst:IsA("Model") or cachedTrafficIndex[inst] ~= nil then
		return
	end
	local lamp = (inst:FindFirstChild("HeadlightL") or inst:FindFirstChild("BusHeadlightL")) :: BasePart?
	table.insert(cachedTrafficList, {
		Model = inst,
		Lamp = lamp,
		LampChecked = (lamp ~= nil),
	})
	cachedTrafficIndex[inst] = #cachedTrafficList
end

local function removeCachedTrafficVehicle(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	local spot = trafficSpotLights[inst]
	if spot then
		spot:Destroy()
		trafficSpotLights[inst] = nil
	end
	local idx = cachedTrafficIndex[inst]
	if not idx then
		return
	end
	local lastIdx = #cachedTrafficList
	if idx ~= lastIdx then
		local moved = cachedTrafficList[lastIdx]
		cachedTrafficList[idx] = moved
		cachedTrafficIndex[moved.Model] = idx
	end
	cachedTrafficList[lastIdx] = nil
	cachedTrafficIndex[inst] = nil
end

for _, inst in ipairs(CollectionService:GetTagged("AITrafficVehicle")) do
	addCachedTrafficVehicle(inst)
end
CollectionService:GetInstanceAddedSignal("AITrafficVehicle"):Connect(addCachedTrafficVehicle)
CollectionService:GetInstanceRemovedSignal("AITrafficVehicle"):Connect(removeCachedTrafficVehicle)

-- Event-cached Vehicle models for zero-allocation near-miss checks
local cachedVehicleModels: { Model } = {}
local cachedVehicleModelIndex: { [Model]: number } = {}

local function addCachedVehicleModel(inst: Instance)
	if not inst:IsA("Model") or cachedVehicleModelIndex[inst] ~= nil then
		return
	end
	table.insert(cachedVehicleModels, inst)
	cachedVehicleModelIndex[inst] = #cachedVehicleModels
end

local function removeCachedVehicleModel(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	nearMissTimestamps[inst] = nil
	local idx = cachedVehicleModelIndex[inst]
	if not idx then
		return
	end
	local lastIdx = #cachedVehicleModels
	if idx ~= lastIdx then
		local moved = cachedVehicleModels[lastIdx]
		cachedVehicleModels[idx] = moved
		cachedVehicleModelIndex[moved] = idx
	end
	cachedVehicleModels[lastIdx] = nil
	cachedVehicleModelIndex[inst] = nil
end

for _, inst in ipairs(CollectionService:GetTagged("Vehicle")) do
	addCachedVehicleModel(inst)
end
CollectionService:GetInstanceAddedSignal("Vehicle"):Connect(addCachedVehicleModel)
CollectionService:GetInstanceRemovedSignal("Vehicle"):Connect(removeCachedVehicleModel)

-- Event-cached TierGate barrier parts (zero GetTagged allocations)
local cachedTierGateParts: { BasePart } = {}
local cachedTierGateIndex: { [BasePart]: number } = {}

local function addCachedTierGate(inst: Instance)
	if not inst:IsA("BasePart") or cachedTierGateIndex[inst] ~= nil then
		return
	end
	table.insert(cachedTierGateParts, inst)
	cachedTierGateIndex[inst] = #cachedTierGateParts
end

local function removeCachedTierGate(inst: Instance)
	if not inst:IsA("BasePart") then
		return
	end
	local idx = cachedTierGateIndex[inst]
	if not idx then
		return
	end
	local lastIdx = #cachedTierGateParts
	if idx ~= lastIdx then
		local moved = cachedTierGateParts[lastIdx]
		cachedTierGateParts[idx] = moved
		cachedTierGateIndex[moved] = idx
	end
	cachedTierGateParts[lastIdx] = nil
	cachedTierGateIndex[inst] = nil
end

for _, inst in ipairs(CollectionService:GetTagged("TierGate")) do
	addCachedTierGate(inst)
end
CollectionService:GetInstanceAddedSignal("TierGate"):Connect(addCachedTierGate)
CollectionService:GetInstanceRemovedSignal("TierGate"):Connect(removeCachedTierGate)

--------------------------------------------------------------------------------
-- Mount-Time Cached Vehicle Rig (Zero Per-Frame GetDescendants / FindFirstChild)
--------------------------------------------------------------------------------
type CachedWheelEntry = {
	Part: BasePart,
	Weld: Weld,
	BaseX: number,
	BaseY: number,
	BaseZ: number,
	IsFront: boolean,
}

type CachedBrakeLamp = {
	Part: BasePart,
	Light: PointLight?,
	RestTransparency: number,
}

type CachedReverseLamp = {
	Part: BasePart,
	Light: PointLight,
	RestMaterial: Enum.Material,
	RestColor: Color3,
	RestTransparency: number,
}

type CachedHeadlight = {
	Part: BasePart,
	Spot: SpotLight?,
	RestTransparency: number,
}

type CachedDriverLimb = {
	HandWeld: Weld?,
	HandBaseC0: CFrame?,
	ArmWeld: Weld?,
	ShoulderPos: Vector3?,
}

type ActiveVehicleRigCache = {
	Model: Model,
	Chassis: BasePart,
	RideClearance: number,
	LowestContactOffset: number,
	WheelRadius: number,
	OffFL: Vector3,
	OffFR: Vector3,
	OffRL: Vector3,
	OffRR: Vector3,
	Wheels: { CachedWheelEntry },
	BrakeLamps: { CachedBrakeLamp },
	ReverseLamps: { CachedReverseLamp },
	Headlights: { CachedHeadlight },
	HeadlightPools: { SpotLight },
	NitroFlames: { ParticleEmitter },
	NitroLights: { PointLight },
	DriftSmokes: { ParticleEmitter },
	SkidTrails: { Trail },
	ScrapeAttachment: Attachment,
	ScrapeEmitter: ParticleEmitter,
	SteeringWheelWeld: Weld?,
	SteeringWheelBaseC0: CFrame?,
	LimbL: CachedDriverLimb,
	LimbR: CachedDriverLimb,
	TurretModel: Model?,
	TurretSwivelWeld: Weld?,
	TurretMountOffsetY: number,
	FrontBumper: BasePart?,
	FrontBumperHinge: HingeConstraint?,
	Conns: { RBXScriptConnection },
}

local activeRigCache: ActiveVehicleRigCache? = nil
local activeCharDescConn: RBXScriptConnection? = nil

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
				local absStick = math.abs(stickX)
				if absStick > 0.12 then
					local norm = math.clamp((absStick - 0.12) / 0.88, 0, 1)
					gamepadSteer = math.sign(stickX) * (norm * (0.42 + 0.58 * norm * norm))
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
	local absTouchSteer = math.abs(touchSteer)
	if absTouchSteer < 0.01 then
		if localPlayer:GetAttribute("TouchSteerLeft") == true then
			touchSteer -= 1
		end
		if localPlayer:GetAttribute("TouchSteerRight") == true then
			touchSteer += 1
		end
	elseif absTouchSteer < 0.98 then
		-- Smooth progressive curve for analog virtual thumbsticks to eliminate center twitchiness
		touchSteer = math.sign(touchSteer) * (absTouchSteer * (0.46 + 0.54 * absTouchSteer * absTouchSteer))
	end

	local seatThrottle = if UserInputService.TouchEnabled then 0 else seat.ThrottleFloat
	local seatSteer = seat.SteerFloat

	-- On Touch devices, dedicated right-hand GAS & REV pedals own throttle/reverse (so steering left/right
	-- with the left thumb NEVER cancels throttle or triggers reverse!), while Roblox's bottom-left thumbstick
	-- smoothly drives analog left/right steering!
	if UserInputService.TouchEnabled then
		local moveVec = readPlayerControlMoveVector()
		local moveSteer = moveVec.X
		local absMoveSteer = math.abs(moveSteer)
		if absMoveSteer >= 0.08 then
			local normSteer = math.clamp((absMoveSteer - 0.08) / 0.92, 0, 1)
			seatSteer = math.sign(moveSteer) * (normSteer * (0.46 + 0.54 * normSteer * normSteer))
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
	local reportStunt = ensureRemoteEvent("ReportStunt")
	if reportStunt then
		reportStunt:FireServer(stuntType, value, pos)
	end
end

local lastDriftSmokeRate = -1

local function setLocalVFX(model: Model?, nitroActive: boolean, slipActive: boolean, slipSmokeRate: number?)
	if not model then
		return
	end
	local rig = activeRigCache

	if nitroActive ~= lastVfxNitro then
		lastVfxNitro = nitroActive
		if rig and rig.Model == model then
			for _, flame in ipairs(rig.NitroFlames) do
				if flame.Parent then
					flame.Enabled = nitroActive
				end
			end
			for _, light in ipairs(rig.NitroLights) do
				if light.Parent then
					light.Enabled = nitroActive
				end
			end
		else
			local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
			if chassis then
				for _, attName in ipairs({ "ExhaustAttachmentL", "ExhaustAttachmentR" }) do
					local att = chassis:FindFirstChild(attName)
					local flame = att and att:FindFirstChild("NitroFlame") :: ParticleEmitter?
					if flame then
						flame.Enabled = nitroActive
					end
					local nLight = att and att:FindFirstChild("NitroExhaustLight") :: PointLight?
					if nLight then
						nLight.Enabled = nitroActive
					end
				end
			end
		end
		local vfxRemote = ensureRemoteEvent("VehicleVFX")
		if vfxRemote then
			vfxRemote:FireServer("Nitro", nitroActive)
		end
	end

	local desiredRate = math.clamp(math.round(slipSmokeRate or 45), 16, 60)
	if slipActive and desiredRate ~= lastDriftSmokeRate and rig and rig.Model == model then
		lastDriftSmokeRate = desiredRate
		for _, smoke in ipairs(rig.DriftSmokes) do
			if smoke.Parent then
				smoke.Rate = desiredRate
			end
		end
	end

	if slipActive ~= lastVfxDrift then
		lastVfxDrift = slipActive
		if not slipActive then
			lastDriftSmokeRate = -1
		end
		if rig and rig.Model == model then
			for _, smoke in ipairs(rig.DriftSmokes) do
				if smoke.Parent then
					smoke.Enabled = slipActive
					if slipActive then
						smoke.Rate = desiredRate
					end
				end
			end
			for _, trail in ipairs(rig.SkidTrails) do
				if trail.Parent then
					trail.Enabled = slipActive
				end
			end
		else
			local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
			if chassis then
				for _, attName in ipairs({ "DriftAttachmentL", "DriftAttachmentR" }) do
					local att = chassis:FindFirstChild(attName)
					local smoke = att and att:FindFirstChild("DriftSmoke") :: ParticleEmitter?
					if smoke then
						smoke.Enabled = slipActive
					end
				end
				for _, trailName in ipairs({ "SkidTrailL", "SkidTrailR" }) do
					local trail = chassis:FindFirstChild(trailName) :: Trail?
					if trail then
						trail.Enabled = slipActive
					end
				end
			end
		end
		local vfxRemote = ensureRemoteEvent("VehicleVFX")
		if vfxRemote then
			vfxRemote:FireServer("Drift", slipActive)
		end
	end
end

local function emitWallScrapeFeedback(contactPos: Vector3, sideSign: number, intensity: number)
	local rig = activeRigCache
	local chassis = activeChassis
	if not rig or not chassis or not chassis.Parent then
		return
	end
	local now = os.clock()
	if (now - lastScrapeSparkAt) >= 0.065 then
		lastScrapeSparkAt = now
		local localContact = chassis.CFrame:PointToObjectSpace(contactPos)
		local halfW = chassis.Size.X * 0.5
		local halfL = chassis.Size.Z * 0.5
		local clampedX = if sideSign ~= 0
			then sideSign * halfW
			else math.clamp(localContact.X, -halfW, halfW)
		local clampedY = math.clamp(localContact.Y, -chassis.Size.Y * 0.45, chassis.Size.Y * 0.5)
		local clampedZ = math.clamp(localContact.Z, -halfL, halfL)
		rig.ScrapeAttachment.Position = Vector3.new(clampedX, clampedY, clampedZ)
		local burstCount = math.clamp(math.round(2 + intensity * 3), 2, 5)
		rig.ScrapeEmitter:Emit(burstCount)
	end
	if (now - lastScrapeHapticAt) >= 0.14 then
		lastScrapeHapticAt = now
		pulseControllerHaptic(Enum.VibrationMotor.Small, math.clamp(0.18 + intensity * 0.24, 0.18, 0.42), 0.055)
	end
	if intensity >= 0.35 and (now - lastScrapeCameraAt) >= 0.48 then
		lastScrapeCameraAt = now
		local predictedBE = SoundService:FindFirstChild("WODClientPredictedImpact")
		if predictedBE and predictedBE:IsA("BindableEvent") then
			predictedBE:Fire({
				Kind = "Resist",
				Position = contactPos,
				Trauma = math.clamp(0.05 + intensity * 0.05, 0.05, 0.10),
			})
		end
	end
end

local function applyHeadlightState(model: Model?, isOn: boolean)
	if not model then
		return
	end
	headlightsOn = isOn
	local rig = activeRigCache
	if rig and rig.Model == model then
		for _, hl in ipairs(rig.Headlights) do
			if hl.Part.Parent then
				hl.Part.Material = if isOn then Enum.Material.Neon else Enum.Material.SmoothPlastic
				hl.Part.Transparency = if isOn then hl.RestTransparency else 0.05
			end
			if hl.Spot and hl.Spot.Parent then
				hl.Spot.Enabled = isOn
			end
		end
		for _, pool in ipairs(rig.HeadlightPools) do
			if pool.Parent then
				pool.Enabled = isOn
			end
		end
	else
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

-- Reactive neon brake & white reverse lighting using mount-cached part references (zero per-frame GetDescendants/FindFirstChild!)
local BRAKE_IDLE_COLOR = Color3.fromRGB(182, 26, 34)
local BRAKE_HOT_COLOR = Color3.fromRGB(255, 58, 58)
local REVERSE_HOT_COLOR = Color3.fromRGB(248, 252, 255)

local function applyBrakeLightState(model: Model, braking: boolean, reversing: boolean)
	local rig = activeRigCache
	if braking ~= lastBrakeLightState then
		lastBrakeLightState = braking
		if rig and rig.Model == model then
			for _, entry in ipairs(rig.BrakeLamps) do
				if entry.Part.Parent then
					entry.Part.Material = Enum.Material.Neon
					entry.Part.Color = if braking then BRAKE_HOT_COLOR else BRAKE_IDLE_COLOR
					entry.Part.Transparency = if braking then 0 else entry.RestTransparency
				end
				if entry.Light and entry.Light.Parent then
					entry.Light.Enabled = true
					entry.Light.Color = if braking then BRAKE_HOT_COLOR else BRAKE_IDLE_COLOR
					entry.Light.Brightness = if braking then 2.8 else (if headlightsOn then 0.85 else 0.65)
					entry.Light.Range = if braking then 13 else 6
				end
			end
		end
		local vfxRemote = ensureRemoteEvent("VehicleVFX")
		if vfxRemote then
			vfxRemote:FireServer("Brake", braking)
		end
	end
	if reversing ~= lastReverseLightState then
		lastReverseLightState = reversing
		if rig and rig.Model == model then
			for _, entry in ipairs(rig.ReverseLamps) do
				if entry.Part.Parent then
					entry.Part.Material = if reversing then Enum.Material.Neon else entry.RestMaterial
					entry.Part.Color = if reversing then REVERSE_HOT_COLOR else entry.RestColor
					entry.Part.Transparency = if reversing then 0 else entry.RestTransparency
				end
				if entry.Light.Parent then
					entry.Light.Enabled = reversing
				end
			end
		end
		local vfxRemote = ensureRemoteEvent("VehicleVFX")
		if vfxRemote then
			vfxRemote:FireServer("Reverse", reversing)
		end
	end
end

-- AI traffic headlights are always Neon (cheap). At dusk the nearest few cars also get one client-side
-- SpotLight so their beams read on the road. Event-cached & throttled cleanly at ~9 Hz with squared distance!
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
	local active = 0
	for model, spot in pairs(trafficSpotLights) do
		local root = model.Parent and model.PrimaryPart
		local keep = false
		if dusk and root then
			local dx = root.Position.X - focus.X
			local dy = root.Position.Y - focus.Y
			local dz = root.Position.Z - focus.Z
			keep = (dx * dx + dy * dy + dz * dz) <= TRAFFIC_LIGHT_DROP_SQ
		end
		if not keep then
			spot:Destroy()
			trafficSpotLights[model] = nil
		else
			active += 1
		end
	end
	if not dusk or active >= TRAFFIC_LIGHT_MAX then
		return
	end

	for i = 1, #cachedTrafficList do
		if active >= TRAFFIC_LIGHT_MAX then
			break
		end
		local entry = cachedTrafficList[i]
		local model = entry.Model
		local root = model.Parent and model.PrimaryPart
		if root and not trafficSpotLights[model] then
			local dx = root.Position.X - focus.X
			local dy = root.Position.Y - focus.Y
			local dz = root.Position.Z - focus.Z
			if (dx * dx + dy * dy + dz * dz) <= TRAFFIC_LIGHT_RADIUS_SQ then
				local lamp = entry.Lamp
				if not lamp and not entry.LampChecked then
					lamp = (model:FindFirstChild("HeadlightL") or model:FindFirstChild("BusHeadlightL")) :: BasePart?
					entry.Lamp = lamp
					entry.LampChecked = true
				end
				if lamp and lamp.Parent then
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
-- Visual Wheel Spin, Steering & Dynamic Suspension Travel (Zero FindFirstChild!)
--------------------------------------------------------------------------------
local function animateWheelsAndSuspension(model: Model, dt: number, forwardSpeed: number, steerAmount: number)
	local rig = activeRigCache
	if not rig or rig.Model ~= model then
		return
	end

	local wheelRadius = rig.WheelRadius
	wheelSpinAngle = (wheelSpinAngle - (forwardSpeed / wheelRadius) * dt) % (math.pi * 2)
	local maxSteerAngle = math.rad(28)
	local steerYaw = -steerAmount * maxSteerAngle

	-- Sync visual suspension travel with critically-damped dynamic weight transfer (pitch dive/squat + lateral roll)
	-- so all 4 or 6 wheels compress/extend cleanly inside wheel arches while keeping tires planted flush on asphalt!
	visualBodyPitch = dynWeightPitch
	visualBodyRoll = dynWeightRoll
	local sinPitch = math.sin(visualBodyPitch)
	local sinRoll = math.sin(visualBodyRoll)
	local maxWheelTravel = math.min(0.24, wheelRadius * 0.16)

	for i = 1, #rig.Wheels do
		local w = rig.Wheels[i]
		if w.Weld.Parent then
			local jounceY = if isAirborne
				then -maxWheelTravel * 0.45
				else math.clamp(w.BaseZ * sinPitch + w.BaseX * sinRoll, -maxWheelTravel, maxWheelTravel)
			local wy = w.BaseY + jounceY
			if w.IsFront then
				w.Weld.C0 = CFrame.new(w.BaseX, wy, w.BaseZ)
					* CFrame.Angles(0, steerYaw, 0)
					* CFrame.Angles(wheelSpinAngle, 0, 0)
			else
				w.Weld.C0 = CFrame.new(w.BaseX, wy, w.BaseZ) * CFrame.Angles(wheelSpinAngle, 0, 0)
			end
		end
	end

	-- Smooth client-side DefenderRoofTurret aiming toward server-published TargetAimPos (zero FindFirstChild!)
	local turret = rig.TurretModel
	local swivelWeld = rig.TurretSwivelWeld
	local chassis = rig.Chassis
	if turret and turret.Parent and swivelWeld and swivelWeld.Parent and chassis.Parent then
		local hubLocalPos = Vector3.new(0, rig.TurretMountOffsetY + 0.50, 0.15)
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
			local lerpAlpha = 1 - math.exp(-16.0 * dt)
			local nextRot = curRot:Lerp(desiredRot, lerpAlpha)
			swivelWeld.C0 = CFrame.new(hubLocalPos) * nextRot
		end
	end

	-- Rotate cached seat-welded SteeringWheel +-40 deg with steer; hands stay on the rim and arms re-aim
	local wheelWeld = rig.SteeringWheelWeld
	local wheelBase = rig.SteeringWheelBaseC0
	if wheelWeld and wheelWeld.Parent and wheelBase then
		local spin = CFrame.Angles(steerAmount * STEER_WHEEL_MAX, 0, 0)
		wheelWeld.C0 = wheelBase * spin
		local pivot = wheelBase.Position
		local around = CFrame.new(pivot) * spin * CFrame.new(-pivot)

		local limbL = rig.LimbL
		if limbL.HandWeld and limbL.HandWeld.Parent and limbL.HandBaseC0 then
			local nextHandCF = around * limbL.HandBaseC0
			limbL.HandWeld.C0 = nextHandCF
			if limbL.ArmWeld and limbL.ArmWeld.Parent and limbL.ShoulderPos then
				local handPos = nextHandCF.Position
				local mid = limbL.ShoulderPos:Lerp(handPos, 0.5)
				if (handPos - limbL.ShoulderPos).Magnitude > 0.05 then
					limbL.ArmWeld.C0 = CFrame.lookAt(mid, handPos)
				end
			end
		end

		local limbR = rig.LimbR
		if limbR.HandWeld and limbR.HandWeld.Parent and limbR.HandBaseC0 then
			local nextHandCF = around * limbR.HandBaseC0
			limbR.HandWeld.C0 = nextHandCF
			if limbR.ArmWeld and limbR.ArmWeld.Parent and limbR.ShoulderPos then
				local handPos = nextHandCF.Position
				local mid = limbR.ShoulderPos:Lerp(handPos, 0.5)
				if (handPos - limbR.ShoulderPos).Magnitude > 0.05 then
					limbR.ArmWeld.C0 = CFrame.lookAt(mid, handPos)
				end
			end
		end
	end
end

--------------------------------------------------------------------------------
-- Near-Miss Detection (Event-Cached Vehicles & Squared Distance)
--------------------------------------------------------------------------------
local NEAR_MISS_MIN_DIST_SQ = NEAR_MISS_MIN_DIST * NEAR_MISS_MIN_DIST
local NEAR_MISS_MAX_DIST_SQ = NEAR_MISS_MAX_DIST * NEAR_MISS_MAX_DIST

local function checkNearMisses(myModel: Model, myPos: Vector3, absSpeed: number)
	if absSpeed < NEAR_MISS_MIN_SPEED then
		return
	end

	local now = os.clock()
	for i = 1, #cachedVehicleModels do
		local other = cachedVehicleModels[i]
		if other ~= myModel and other.Parent then
			local root = other.PrimaryPart
			if root then
				local dx = root.Position.X - myPos.X
				local dy = root.Position.Y - myPos.Y
				local dz = root.Position.Z - myPos.Z
				local distSq = dx * dx + dy * dy + dz * dz
				if distSq >= NEAR_MISS_MIN_DIST_SQ and distSq <= NEAR_MISS_MAX_DIST_SQ then
					local lastAt = nearMissTimestamps[other]
					if not lastAt or (now - lastAt) >= NEAR_MISS_COOLDOWN then
						nearMissTimestamps[other] = now
						fireStuntToServer("NearMiss", 1, myPos)
					end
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
	for i = 1, #cachedTierGateParts do
		local inst = cachedTierGateParts[i]
		if inst.Parent then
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

-- Forward-corner bumper & front-quarter sweep probes against non-destructible static world geometry:
-- Casts front-left & front-right corner rays in the horizontal movement direction, plus center bumper ray
-- and oblique 22-deg front-quarter whiskers at barrier-catching height so bridge dividers, building corners,
-- and retaining walls never snag low sports cars or high-clearance monster trucks!
local function probeBumperWallDeflection(
	chassis: BasePart,
	headingDir: Vector3,
	headingRight: Vector3,
	moveDir: Vector3,
	absSpeed: number,
	groundY: number?,
	rideClearance: number
): (Vector3?, number, number, boolean, Vector3?)
	local halfW = chassis.Size.X * 0.5
	local halfL = chassis.Size.Z * 0.5
	local lookahead = math.clamp(WALL_FEELER_REACH_EXTRA + absSpeed * 0.016, WALL_FEELER_REACH_EXTRA, 2.75)

	-- Sweep at barrier-catching height (~1.42 studs above ground: safely above <=1.1 climbable curbs,
	-- right through bridge barriers, Jersey dividers, and building facades even on lifted MonsterTrucks!)
	local baseGroundY = groundY or (chassis.Position.Y - rideClearance)
	local sweepY = math.clamp(baseGroundY + 1.42, baseGroundY + 1.22, math.max(baseGroundY + 1.48, chassis.Position.Y + 0.25))
	local chassisXZ = Vector3.new(chassis.Position.X, sweepY, chassis.Position.Z)

	-- Start corner & center sweep rays slightly inset inside the chassis core (0.30 * halfL behind front face)
	-- so even when the bumper is pressed 0.0 studs flush against a wall, origins never clip behind the wall face!
	local insetFwd = halfL * 0.30
	local sweepReach = (halfL - insetFwd) + lookahead
	local cornerOffset = math.max(0.55, halfW * 0.92)

	local centerOrigin = chassisXZ + headingDir * insetFwd
	local leftCornerOrigin = centerOrigin - headingRight * cornerOffset
	local rightCornerOrigin = centerOrigin + headingRight * cornerOffset

	local hitCenter, rawDistCenter = castWallSlideFeeler(centerOrigin, moveDir, sweepReach, groundY)
	local hitLeft, rawDistLeft = castWallSlideFeeler(leftCornerOrigin, moveDir, sweepReach, groundY)
	local hitRight, rawDistRight = castWallSlideFeeler(rightCornerOrigin, moveDir, sweepReach, groundY)

	-- High-clearance upper center backup check for overhanging static beams/awnings on tall trucks
	if not hitCenter and chassis.Position.Y > sweepY + 0.85 then
		local upperOrigin = Vector3.new(centerOrigin.X, chassis.Position.Y, centerOrigin.Z)
		hitCenter, rawDistCenter = castWallSlideFeeler(upperOrigin, moveDir, sweepReach, groundY)
	end

	-- Oblique 22-deg front-quarter fender whiskers catch shallow barrier grazes before box corners touch
	local quarterOriginBase = chassisXZ + headingDir * (halfL * 0.52)
	local quarterCornerX = math.max(0.45, halfW * 0.74)
	local quarterReach = (halfL * 0.48) + 1.42
	local leftWhiskerDir = (headingDir - headingRight * 0.40).Unit
	local rightWhiskerDir = (headingDir + headingRight * 0.40).Unit
	local hitWhiskerL, rawDistWhiskerL = castWallSlideFeeler(quarterOriginBase - headingRight * quarterCornerX, leftWhiskerDir, quarterReach, groundY)
	local hitWhiskerR, rawDistWhiskerR = castWallSlideFeeler(quarterOriginBase + headingRight * quarterCornerX, rightWhiskerDir, quarterReach, groundY)

	local normalSum = Vector3.zero
	local closestEffectiveDist = halfL + lookahead + 1.0
	local closestHitPos: Vector3? = nil
	local leftHitAny = (hitLeft ~= nil) or (hitWhiskerL ~= nil)
	local rightHitAny = (hitRight ~= nil) or (hitWhiskerR ~= nil)
	local cornerBias = 0

	local function accumulateSweepHit(hit: RaycastResult?, rawDist: number, maxReachUsed: number, sideSign: number, weightBoost: number)
		if not hit then
			return
		end
		local horizN = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
		if horizN.Magnitude <= 0.001 then
			return
		end
		local unitN = horizN.Unit
		local frac = math.clamp(rawDist / math.max(0.5, maxReachUsed), 0, 1)
		local weight = (1.35 - frac * 0.95) * weightBoost
		normalSum += unitN * weight
		-- Normalize effective distance back to chassis-center reference (halfL = flush with bumper face)
		local effectiveDist = halfL + (rawDist - (maxReachUsed - lookahead))
		if effectiveDist < closestEffectiveDist then
			closestEffectiveDist = effectiveDist
			closestHitPos = hit.Position
			if sideSign ~= 0 then
				cornerBias = sideSign
			end
		end
	end

	accumulateSweepHit(hitCenter, rawDistCenter, sweepReach, 0, 1.10)
	accumulateSweepHit(hitLeft, rawDistLeft, sweepReach, -1, 1.15)
	accumulateSweepHit(hitRight, rawDistRight, sweepReach, 1, 1.15)
	accumulateSweepHit(hitWhiskerL, rawDistWhiskerL, quarterReach, -1, 0.85)
	accumulateSweepHit(hitWhiskerR, rawDistWhiskerR, quarterReach, 1, 0.85)

	if normalSum.Magnitude <= 0.001 then
		return nil, closestEffectiveDist, 0, false, nil
	end
	if leftHitAny and not rightHitAny then
		cornerBias = -1
	elseif rightHitAny and not leftHitAny then
		cornerBias = 1
	end
	return normalSum.Unit, closestEffectiveDist, cornerBias, (hitCenter ~= nil), closestHitPos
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

-- Mount-time vehicle rig inspection & cache builder (runs model:GetDescendants() ONCE on seat mount,
-- eliminating 100% of per-frame GetDescendants/FindFirstChild/GetAttribute calls in Heartbeat & RenderStepped!).
local BRAKE_PART_NAME_SET: { [string]: boolean } = {
	TaillightL = true,
	TaillightR = true,
	TaillightCenterBar = true,
	TaillightBar = true,
	TaillightInnerBarL = true,
	TaillightInnerBarR = true,
	ThirdBrakeLight = true,
	TaillightClusterL = true,
	TaillightClusterR = true,
}

local REVERSE_PART_NAME_SET: { [string]: boolean } = {
	ReverseLightL = true,
	ReverseLightR = true,
}

local WHEEL_PART_ORDER: { [string]: number } = {
	WheelFL = 1,
	WheelFR = 2,
	WheelML = 3,
	WheelMR = 4,
	WheelRL = 5,
	WheelRR = 6,
}

local function destroyActiveVehicleRigCache()
	local rig = activeRigCache
	if rig then
		for i = 1, #rig.Conns do
			rig.Conns[i]:Disconnect()
		end
		table.clear(rig.Conns)
		activeRigCache = nil
	end
	if activeCharDescConn then
		activeCharDescConn:Disconnect()
		activeCharDescConn = nil
	end
end

local function refreshCachedTurret(rig: ActiveVehicleRigCache)
	local turret = rig.Model:FindFirstChild("DefenderRoofTurret")
	if turret and turret:IsA("Model") then
		local hub = turret:FindFirstChild("TurretSwivelHub") :: BasePart?
		local swivelWeld = if hub then (hub:FindFirstChild("TurretSwivelWeld") :: Weld?) else nil
		rig.TurretModel = turret
		rig.TurretSwivelWeld = swivelWeld
		rig.TurretMountOffsetY = tonumber(turret:GetAttribute("MountOffsetY")) or 2.0
	else
		rig.TurretModel = nil
		rig.TurretSwivelWeld = nil
		rig.TurretMountOffsetY = 2.0
	end
end

local function refreshCachedBumperHinge(rig: ActiveVehicleRigCache)
	local bumper = rig.FrontBumper or (rig.Model:FindFirstChild("FrontBumper") :: BasePart?)
	rig.FrontBumper = bumper
	if bumper then
		local hinge = bumper:FindFirstChild("FrontBumperHinge")
		rig.FrontBumperHinge = if hinge and hinge:IsA("HingeConstraint") then hinge else nil
	else
		rig.FrontBumperHinge = nil
	end
end

local function computeCachedRideClearance(rig: ActiveVehicleRigCache, catalogHover: number): number
	local lowest = math.min(rig.LowestContactOffset, -catalogHover)
	local tireClearance = -lowest + 0.06
	local bodyClearance = rig.Chassis.Size.Y * 0.5 + 0.42
	return math.max(tireClearance, bodyClearance)
end

local function buildActiveVehicleRigCache(model: Model, chassis: BasePart, catalogHover: number): ActiveVehicleRigCache
	destroyActiveVehicleRigCache()

	local descendants = model:GetDescendants()
	local treadLugOwners: { [string]: boolean } = {}
	for i = 1, #descendants do
		local desc = descendants[i]
		if desc:IsA("BasePart") then
			if desc ~= chassis then
				desc.CanCollide = false
			end
			local dName = desc.Name
			local lugIdx = string.find(dName, "_TreadLug_", 1, true)
			if lugIdx ~= nil and lugIdx > 1 then
				treadLugOwners[string.sub(dName, 1, lugIdx - 1)] = true
			end
		end
	end

	local lowestContact = 0.0
	local wheelBySlot: { [number]: CachedWheelEntry } = {}
	local wheelRadius = 1.5
	local halfX = chassis.Size.X * 0.38
	local halfZ = chassis.Size.Z * 0.38
	local offFL = Vector3.new(-halfX, 0, -halfZ)
	local offFR = Vector3.new(halfX, 0, -halfZ)
	local offRL = Vector3.new(-halfX, 0, halfZ)
	local offRR = Vector3.new(halfX, 0, halfZ)

	local brakeLamps: { CachedBrakeLamp } = {}
	local reverseLamps: { CachedReverseLamp } = {}
	local headlights: { CachedHeadlight } = {}
	local headlightPools: { SpotLight } = {}
	local nitroFlames: { ParticleEmitter } = {}
	local nitroLights: { PointLight } = {}
	local driftSmokes: { ParticleEmitter } = {}
	local skidTrails: { Trail } = {}

	local steeringWheelPart: BasePart? = nil
	local handLPart: BasePart? = nil
	local handRPart: BasePart? = nil
	local armLPart: BasePart? = nil
	local armRPart: BasePart? = nil
	local frontBumper: BasePart? = nil

	for i = 1, #descendants do
		local desc = descendants[i]
		if desc:IsA("BasePart") and desc ~= chassis then
			local dName = desc.Name

			-- 1. Ride clearance & wheel/track contact measurement
			local isTrackOrCollider = (string.sub(dName, 1, 15) == "TrackBeltBottom")
				or (string.sub(dName, 1, 14) == "WheelCollider_")
			local wheelOrder = WHEEL_PART_ORDER[dName]
			local isWheelPart = (not isTrackOrCollider)
				and (wheelOrder ~= nil or (string.sub(dName, 1, 5) == "Wheel" and string.find(dName, "_", 1, true) == nil))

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
				local ww = desc:FindFirstChild("WheelWeld")
				local weld: Weld? = if ww and ww:IsA("Weld") then ww else nil
				local bx = tonumber(desc:GetAttribute("BaseX"))
				local by = tonumber(desc:GetAttribute("BaseY"))
				local bz = tonumber(desc:GetAttribute("BaseZ"))
				if bx == nil or by == nil or bz == nil then
					local baseC0 = desc:GetAttribute("BaseC0")
					if typeof(baseC0) == "CFrame" then
						local p = (baseC0 :: CFrame).Position
						bx = bx or p.X
						by = by or p.Y
						bz = bz or p.Z
					elseif weld then
						local p = weld.C0.Position
						bx = bx or p.X
						by = by or p.Y
						bz = bz or p.Z
					else
						local p = chassis.CFrame:PointToObjectSpace(desc.Position)
						bx = bx or p.X
						by = by or p.Y
						bz = bz or p.Z
					end
				end
				local lugPad = if treadLugOwners[dName] then (radius * 0.04) else 0
				local contactY = (by :: number) - radius - lugPad
				if contactY < lowestContact then
					lowestContact = contactY
				end

				if dName == "WheelFL" then
					wheelRadius = math.max(0.8, radius)
					offFL = Vector3.new(bx :: number, 0, bz :: number)
				elseif dName == "WheelFR" then
					offFR = Vector3.new(bx :: number, 0, bz :: number)
				elseif dName == "WheelRL" then
					offRL = Vector3.new(bx :: number, 0, bz :: number)
				elseif dName == "WheelRR" then
					offRR = Vector3.new(bx :: number, 0, bz :: number)
				end

				if wheelOrder and weld then
					wheelBySlot[wheelOrder] = {
						Part = desc,
						Weld = weld,
						BaseX = bx :: number,
						BaseY = by :: number,
						BaseZ = bz :: number,
						IsFront = (desc:GetAttribute("IsFrontWheel") == true),
					}
				end
			end

			-- 2. Brake, Reverse & Headlight parts
			if BRAKE_PART_NAME_SET[dName] then
				local glow = desc:FindFirstChildOfClass("PointLight")
				if not glow and (dName == "TaillightL" or dName == "TaillightR") then
					local newGlow = Instance.new("PointLight")
					newGlow.Name = "BrakePointLight"
					newGlow.Color = BRAKE_IDLE_COLOR
					newGlow.Brightness = 0.65
					newGlow.Range = 6
					newGlow.Shadows = false
					newGlow.Parent = desc
					glow = newGlow
				end
				table.insert(brakeLamps, {
					Part = desc,
					Light = glow,
					RestTransparency = math.clamp(desc.Transparency, 0, 0.25),
				})
			elseif REVERSE_PART_NAME_SET[dName] then
				local revGlow = desc:FindFirstChild("ReverseGlow") :: PointLight?
				if not revGlow then
					local existingPt = desc:FindFirstChildOfClass("PointLight")
					if existingPt then
						revGlow = existingPt
					else
						local created = Instance.new("PointLight")
						created.Name = "ReverseGlow"
						created.Color = Color3.fromRGB(240, 248, 255)
						created.Brightness = 1.35
						created.Range = 8
						created.Shadows = false
						created.Enabled = false
						created.Parent = desc
						revGlow = created
					end
				end
				table.insert(reverseLamps, {
					Part = desc,
					Light = revGlow :: PointLight,
					RestMaterial = if desc.Material == Enum.Material.Neon then Enum.Material.Glass else desc.Material,
					RestColor = if desc.Color == REVERSE_HOT_COLOR then Color3.fromRGB(214, 222, 232) else desc.Color,
					RestTransparency = if desc.Transparency < 0.05 then 0.20 else desc.Transparency,
				})
			elseif dName == "HeadlightL" or dName == "HeadlightR" then
				table.insert(headlights, {
					Part = desc,
					Spot = desc:FindFirstChildOfClass("SpotLight"),
					RestTransparency = math.clamp(desc.Transparency, 0, 0.25),
				})
			elseif dName == "SteeringWheel" then
				steeringWheelPart = desc
			elseif dName == "DriverHandL" then
				handLPart = desc
			elseif dName == "DriverHandR" then
				handRPart = desc
			elseif dName == "DriverArmL" then
				armLPart = desc
			elseif dName == "DriverArmR" then
				armRPart = desc
			elseif dName == "FrontBumper" then
				frontBumper = desc
			end
		elseif desc:IsA("Attachment") and desc.Parent == chassis then
			local aName = desc.Name
			if aName == "HeadlightPoolAttachmentL" or aName == "HeadlightPoolAttachmentR" then
				local pool = desc:FindFirstChildOfClass("SpotLight")
				if pool then
					table.insert(headlightPools, pool)
				end
			elseif aName == "ExhaustAttachmentL" or aName == "ExhaustAttachmentR" then
				local flame = desc:FindFirstChild("NitroFlame")
				if flame and flame:IsA("ParticleEmitter") then
					table.insert(nitroFlames, flame)
				end
				local nLight = desc:FindFirstChild("NitroExhaustLight") :: PointLight?
				if not nLight then
					local created = Instance.new("PointLight")
					created.Name = "NitroExhaustLight"
					created.Color = Color3.fromRGB(72, 168, 255)
					created.Brightness = 2.6
					created.Range = 11
					created.Shadows = false
					created.Enabled = false
					created.Parent = desc
					nLight = created
				end
				table.insert(nitroLights, nLight :: PointLight)
			elseif aName == "DriftAttachmentL" or aName == "DriftAttachmentR" then
				local smoke = desc:FindFirstChild("DriftSmoke")
				if smoke and smoke:IsA("ParticleEmitter") then
					table.insert(driftSmokes, smoke)
				end
			end
		elseif desc:IsA("Trail") and desc.Parent == chassis then
			if desc.Name == "SkidTrailL" or desc.Name == "SkidTrailR" then
				table.insert(skidTrails, desc)
			end
		end
	end

	local wheels: { CachedWheelEntry } = {}
	for slot = 1, 6 do
		local entry = wheelBySlot[slot]
		if entry then
			table.insert(wheels, entry)
		end
	end

	-- Cached zero-allocation wall-scrape spark attachment + emitter on chassis
	local scrapeAtt = chassis:FindFirstChild("WODWallScrapeAttachment") :: Attachment?
	if not scrapeAtt then
		local createdAtt = Instance.new("Attachment")
		createdAtt.Name = "WODWallScrapeAttachment"
		createdAtt.Parent = chassis
		scrapeAtt = createdAtt
	end
	local scrapeEmitter = (scrapeAtt :: Attachment):FindFirstChild("WODWallScrapeSparks") :: ParticleEmitter?
	if not scrapeEmitter then
		local em = Instance.new("ParticleEmitter")
		em.Name = "WODWallScrapeSparks"
		em.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 245, 190)),
			ColorSequenceKeypoint.new(0.45, Color3.fromRGB(255, 172, 54)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(235, 86, 24)),
		})
		em.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.24),
			NumberSequenceKeypoint.new(0.5, 0.16),
			NumberSequenceKeypoint.new(1, 0.02),
		})
		em.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.0),
			NumberSequenceKeypoint.new(0.8, 0.25),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		em.LightEmission = 0.95
		em.Lifetime = NumberRange.new(0.10, 0.22)
		em.Speed = NumberRange.new(14, 28)
		em.SpreadAngle = Vector2.new(38, 28)
		em.Acceleration = Vector3.new(0, -36, 0)
		em.EmissionDirection = Enum.NormalId.Back
		em.Enabled = false
		em.Parent = scrapeAtt
		scrapeEmitter = em
	end

	local swWeld: Weld? = nil
	local swBaseC0: CFrame? = nil
	if steeringWheelPart then
		local w = steeringWheelPart:FindFirstChild("SteeringWheel_Weld")
		if w and w:IsA("Weld") then
			swWeld = w
		end
		local b = steeringWheelPart:GetAttribute("BaseC0")
		if typeof(b) == "CFrame" then
			swBaseC0 = b
		end
	end

	local function buildLimb(hand: BasePart?, arm: BasePart?, tag: string): CachedDriverLimb
		local hWeld: Weld? = nil
		local hBase: CFrame? = nil
		local aWeld: Weld? = nil
		local shoulder: Vector3? = nil
		if hand then
			local hw = hand:FindFirstChild("DriverHand" .. tag .. "_Weld")
			if hw and hw:IsA("Weld") then
				hWeld = hw
			end
			local hb = hand:GetAttribute("BaseC0")
			if typeof(hb) == "CFrame" then
				hBase = hb
			end
		end
		if arm then
			local aw = arm:FindFirstChild("DriverArm" .. tag .. "_Weld")
			if aw and aw:IsA("Weld") then
				aWeld = aw
			end
			local sh = arm:GetAttribute("ShoulderSeat")
			if typeof(sh) == "Vector3" then
				shoulder = sh
			end
		end
		return {
			HandWeld = hWeld,
			HandBaseC0 = hBase,
			ArmWeld = aWeld,
			ShoulderPos = shoulder,
		}
	end

	local rig: ActiveVehicleRigCache = {
		Model = model,
		Chassis = chassis,
		RideClearance = 2.2,
		LowestContactOffset = lowestContact,
		WheelRadius = wheelRadius,
		OffFL = offFL,
		OffFR = offFR,
		OffRL = offRL,
		OffRR = offRR,
		Wheels = wheels,
		BrakeLamps = brakeLamps,
		ReverseLamps = reverseLamps,
		Headlights = headlights,
		HeadlightPools = headlightPools,
		NitroFlames = nitroFlames,
		NitroLights = nitroLights,
		DriftSmokes = driftSmokes,
		SkidTrails = skidTrails,
		ScrapeAttachment = scrapeAtt :: Attachment,
		ScrapeEmitter = scrapeEmitter :: ParticleEmitter,
		SteeringWheelWeld = swWeld,
		SteeringWheelBaseC0 = swBaseC0,
		LimbL = buildLimb(handLPart, armLPart, "L"),
		LimbR = buildLimb(handRPart, armRPart, "R"),
		TurretModel = nil,
		TurretSwivelWeld = nil,
		TurretMountOffsetY = 2.0,
		FrontBumper = frontBumper,
		FrontBumperHinge = nil,
		Conns = {},
	}
	rig.RideClearance = computeCachedRideClearance(rig, catalogHover)
	refreshCachedTurret(rig)
	refreshCachedBumperHinge(rig)

	table.insert(
		rig.Conns,
		model.ChildAdded:Connect(function(ch: Instance)
			if ch.Name == "DefenderRoofTurret" then
				task.defer(function()
					if activeRigCache == rig and model.Parent then
						refreshCachedTurret(rig)
					end
				end)
			elseif ch:IsA("BasePart") and ch ~= chassis then
				ch.CanCollide = false
			end
		end)
	)
	if frontBumper then
		table.insert(
			rig.Conns,
			frontBumper.ChildAdded:Connect(function(ch: Instance)
				if ch.Name == "FrontBumperHinge" and ch:IsA("HingeConstraint") then
					rig.FrontBumperHinge = ch
				end
			end)
		)
		table.insert(
			rig.Conns,
			frontBumper.ChildRemoved:Connect(function(ch: Instance)
				if ch == rig.FrontBumperHinge then
					rig.FrontBumperHinge = nil
				end
			end)
		)
	end

	activeRigCache = rig
	return rig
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
	dynWeightPitch = 0
	dynWeightPitchVel = 0
	dynWeightRoll = 0
	dynWeightRollVel = 0
	filteredLongAccel = 0
	prevSpeedForAccel = currentSpeed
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
	lastDriftSmokeRate = -1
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
	resetHudAttributeCache()
	localPlayer:SetAttribute("MaxNitroFuel", 100)

	local hoverH = tonumber(model:GetAttribute("HoverHeight")) or 2.2
	buildActiveVehicleRigCache(model, chassis, hoverH)

	-- Force clean initial brake & reverse lamp reset onto cached rig parts
	lastBrakeLightState = true
	lastReverseLightState = true
	applyBrakeLightState(model, false, false)

	local char = localPlayer.Character
	setClientSeatedCharacterHidden(char, model, true)
	if char then
		activeCharDescConn = char.DescendantAdded:Connect(function(inst: Instance)
			if activeSeat == seat and shouldHideClientCharacterPart(inst, char) then
				task.defer(function()
					if activeSeat == seat and char.Parent then
						setClientSeatedCharacterHidden(char, model, true)
					end
				end)
			end
		end)
	end
	updateRaycastFilter(model)
	bindDrivingActions()

	-- Automatic night-time headlights check
	if not manualHeadlightOverride then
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
		applyBrakeLightState(activeModel, false, false)
	end
	setClientSeatedCharacterHidden(localPlayer.Character, activeModel, false)
	destroyActiveVehicleRigCache()
	unbindDrivingActions()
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
	dynWeightPitch = 0
	dynWeightPitchVel = 0
	dynWeightRoll = 0
	dynWeightRollVel = 0
	filteredLongAccel = 0
	prevSpeedForAccel = 0
	visualBodyPitch = 0
	visualBodyRoll = 0
	lastChassisPos = nil
	displayedSpeed = 0
	stuckTimer = 0
	stuckRecoverTimer = 0
	climbingTimer = 0
	lastProbedGroundY = nil
	stuckSuppressedEpisode = false
	resetHudAttributeCache()

	activeSeat = nil
	activeModel = nil
	activeChassis = nil
	updateRaycastFilter(nil)
	currentSpeed = 0
	smoothedThrottle = 0
	smoothedSteer = 0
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
	localPlayer:SetAttribute("SpeedMPH", 0)
	localPlayer:SetAttribute("CurrentGear", "N")
	localPlayer:SetAttribute("Gear", "N")
	localPlayer:SetAttribute("IsDrifting", false)
	localPlayer:SetAttribute("IsBoosting", false)
	localPlayer:SetAttribute("DriftAngle", 0)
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

	local rig = activeRigCache
	if not rig or rig.Model ~= model then
		rig = buildActiveVehicleRigCache(model, chassis, hoverHeight)
	end

	-- Damage penalty only when severely hurt (<25% health)
	local hp = tonumber(model:GetAttribute("Health")) or 100
	local maxHp = math.max(1, tonumber(model:GetAttribute("MaxHealth")) or 100)
	local healthFactor = if (hp / maxHp) < 0.25 then 0.80 else 1.0

	-- 2. Read Direct Keyboard + Gamepad + Touch + VehicleSeat Inputs & Smooth Throttle Ramp
	local rawThrottle, rawSteer = readCombinedDrivingInput(seat)

	-- Responsive throttle ramp: nimble launch & crisp counter-throttle while keeping light-tap parking smooth
	if math.abs(rawThrottle) > 0.05 then
		local throttleRate = if rawThrottle * smoothedThrottle < -0.02 then 5.4 else 3.5
		smoothedThrottle = moveToward(smoothedThrottle, rawThrottle, dt * throttleRate)
	else
		smoothedThrottle = moveToward(smoothedThrottle, 0, dt * 5.8)
	end

	-- Check Keyboard (Q / LeftShift / RightShift) + Console Gamepad (ButtonX/ButtonL1 Nitro, ButtonA Drift) + Touch / HUD Boost button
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

	-- Progressive speed-sensitive steering ramp & fast self-centering return curve (exact FPS-independent exponential smoothing!)
	local speedNormForSteer = math.clamp(math.abs(currentSpeed) / math.max(25, maxSpeed), 0, 1)
	local steerRate: number
	if math.abs(rawSteer) < 0.04 then
		-- Fast progressive self-centering return curve so releasing steering locks straight effortlessly
		steerRate = 18.5 + 8.5 * speedNormForSteer
	elseif rawSteer * smoothedSteer < -0.02 then
		-- Instant crisp counter-steer response
		steerRate = 25.0
	else
		-- Smooth composed turn-in: eliminates low-speed tap twitchiness & high-speed digital oversteer
		steerRate = 10.5 + 3.2 * (1 - speedNormForSteer * 0.45)
	end
	smoothedSteer += (rawSteer - smoothedSteer) * (1 - math.exp(-steerRate * dt))
	if math.abs(rawSteer) < 0.04 and math.abs(smoothedSteer) < 0.004 then
		smoothedSteer = 0
	end

	local forwardVec = chassis.CFrame.LookVector
	local flatForward = Vector3.new(forwardVec.X, 0, forwardVec.Z)
	if flatForward.Magnitude < 0.01 then
		flatForward = Vector3.new(0, 0, -1)
	else
		flatForward = flatForward.Unit
	end
	local flatRight = Vector3.new(-flatForward.Z, 0, flatForward.X)

	-- 3. Five-point ground probe using mount-cached wheel offsets & rideClearance (ZERO GetDescendants/FindFirstChild!).
	updateRaycastFilter(model)
	local rideClearance = computeCachedRideClearance(rig :: ActiveVehicleRigCache, hoverHeight)

	-- 3A. FAST (< 0.65s) AUTOMATIC INVERTED SELF-RIGHTING (`0.36s` trigger + `0.22s` slerp = `0.58s` total!)
	local chassisUpY = chassis.CFrame.UpVector.Y
	if chassisUpY < FLIP_UPVECTOR_THRESHOLD then
		-- Advance faster if genuinely resting upside down on roof (`UpVector.Y < 0.05` and low vertical velocity)
		local invertRate = if chassisUpY < 0.05 and math.abs(chassis.AssemblyLinearVelocity.Y) < 9.0 then 1.35 else 1.0
		flippedTimer += dt * invertRate
		if flippedTimer >= FLIP_AUTO_TRIGGER_TIME then
			beginSmoothFlipRecovery(chassis, rideClearance, 0.22)
			return
		end
	else
		flippedTimer = math.max(0, flippedTimer - dt * 3.2)
	end

	local offFL = (rig :: ActiveVehicleRigCache).OffFL
	local offFR = (rig :: ActiveVehicleRigCache).OffFR
	local offRL = (rig :: ActiveVehicleRigCache).OffRL
	local offRR = (rig :: ActiveVehicleRigCache).OffRR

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

	-- Compute 4-Corner Wheel-Contact Plane Normal so chassis pitch & roll conform smoothly to ramps, slopes,
	-- and elevation changes, clamped safely so single-wheel curb steps NEVER tip or flip the car!
	local rawSurfaceNormal = Vector3.yAxis
	if groundedNow then
		local normalAccum = Vector3.zero
		local function addN(hit: RaycastResult?, weight: number)
			if hit then
				-- Clamp extreme vertical-edge curb normals so grazing a curb face never tips roll
				local hn = hit.Normal
				if hn.Y < 0.72 and not isRampSurfaceHit(hit) then
					hn = Vector3.new(hn.X * 0.45, math.max(0.84, hn.Y), hn.Z * 0.45).Unit
				end
				normalAccum += hn * weight
			end
		end
		addN(hitFL, 1.0)
		addN(hitFR, 1.0)
		addN(hitRL, 1.0)
		addN(hitRR, 1.0)
		addN(centerHit, 0.85)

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

		local wheelbaseSpan = math.max(3.2, math.abs(offRL.Z - offFL.Z))
		local trackSpan = math.max(2.6, math.abs(offFR.X - offFL.X))

		local maxPitchRise = wheelbaseSpan * math.tan(math.rad(if onRampNow then 42 else 34))
		local pitchDeltaY = if fY and rY then math.clamp(fY - rY, -maxPitchRise, maxPitchRise) else 0.0
		if math.abs(pitchDeltaY) < 0.045 then
			pitchDeltaY = 0.0
		end

		local maxRollRise = trackSpan * math.tan(math.rad(22))
		local rawRollDeltaY = if rtY and lY then (rtY - lY) else 0.0
		-- Attenuate sharp one-side sidewalk curb steps (<= 1.1 studs between flat surfaces) so curbs feel cushioned
		if math.abs(rawRollDeltaY) > 0.04 and math.abs(rawRollDeltaY) <= STUCK_CLIMBABLE_STEP and not onRampNow then
			rawRollDeltaY *= 0.48
		elseif math.abs(rawRollDeltaY) <= 0.04 then
			rawRollDeltaY = 0.0
		end
		local rollDeltaY = math.clamp(rawRollDeltaY, -maxRollRise, maxRollRise)

		local fwdTangent = (flatForward * wheelbaseSpan + Vector3.new(0, pitchDeltaY, 0)).Unit
		local rightTangent = (flatRight * trackSpan + Vector3.new(0, rollDeltaY, 0)).Unit

		local planeNormal = rightTangent:Cross(fwdTangent)
		if planeNormal.Y < 0 then
			planeNormal = -planeNormal
		end
		if planeNormal.Magnitude > 0.001 then
			normalAccum += planeNormal.Unit * 3.4
		end
		if normalAccum.Magnitude > 0.001 then
			rawSurfaceNormal = normalAccum.Unit
		end

		-- Safe cone clamp: never command >34 deg tilt on street/curbs or >42 deg on stunt ramps
		local minAllowedNormalY = if onRampNow or onRampTimer > 0 then 0.743 else 0.829
		if rawSurfaceNormal.Y < minAllowedNormalY then
			local horiz = Vector3.new(rawSurfaceNormal.X, 0, rawSurfaceNormal.Z)
			local maxHoriz = math.sqrt(math.max(0, 1 - minAllowedNormalY * minAllowedNormalY))
			if horiz.Magnitude > 0.001 then
				horiz = horiz.Unit * maxHoriz
			end
			rawSurfaceNormal = Vector3.new(horiz.X, minAllowedNormalY, horiz.Z).Unit
		end

		if onRampTimer > 0 and not frontHit and lastRampSurfaceNormal.Y < 0.99 then
			rawSurfaceNormal = lastRampSurfaceNormal
		end

		local normalAlpha = 1 - math.exp(-13.5 * dt)
		local blendedNormal = smoothedSurfaceNormal:Lerp(rawSurfaceNormal, normalAlpha)
		smoothedSurfaceNormal = if blendedNormal.Magnitude > 0.001 then blendedNormal.Unit else Vector3.yAxis
	else
		local airNormalAlpha = 1 - math.exp(-6.5 * dt)
		local blendedNormal = smoothedSurfaceNormal:Lerp(Vector3.yAxis, airNormalAlpha)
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

	-- 4b2. GLANCING WALL/BUILDING/BARRIER DEFLECTION, CORNER ANTI-SNAG & HEAD-ON WALL CUSHION
	local wallNormalXZ: Vector3? = nil
	local wallClosestDist = 999.0
	local wallCornerSide = 0
	local wallCenterBlocked = false
	local wallContactPos: Vector3? = nil
	local wallForwardDot = 0.0
	local wallMoveDot = 0.0
	local isGlancingWallSlide = false
	local isSingleCornerClip = false
	local isHeadOnWallBlocked = false
	local movingReverseForWall = (currentSpeed < -1.0) or (currentSpeed <= 0.5 and rawThrottle < -0.08)

	local absCurrentForProbe = math.abs(currentSpeed)
	if groundedNow and onRampTimer <= 0 and rampLaunchGraceTimer <= 0 and (absCurrentForProbe > 1.0 or math.abs(rawThrottle) > 0.08) then
		local headingDir = if movingReverseForWall then -flatForward else flatForward
		local headingRight = if movingReverseForWall then -flatRight else flatRight
		local horizVelNow = Vector3.new(vel.X, 0, vel.Z)
		local moveDir = headingDir
		if horizVelNow.Magnitude > 3.2 and horizVelNow.Unit:Dot(headingDir) > 0.20 then
			moveDir = (headingDir * 0.35 + horizVelNow.Unit * 0.65).Unit
		end

		wallNormalXZ, wallClosestDist, wallCornerSide, wallCenterBlocked, wallContactPos = probeBumperWallDeflection(
			chassis,
			headingDir,
			headingRight,
			moveDir,
			absCurrentForProbe,
			probedGroundY,
			effectiveRideClearance
		)
		if wallNormalXZ ~= nil then
			local wn = wallNormalXZ :: Vector3
			wallForwardDot = headingDir:Dot(wn)
			wallMoveDot = moveDir:Dot(wn)
			local absFwdDot = math.abs(wallForwardDot)
			local approachingWall = (wallForwardDot < -0.06) or (wallMoveDot < -0.08)
			if approachingWall then
				if (absFwdDot > WALL_GLANCE_MIN_DOT and absFwdDot < WALL_GLANCE_MAX_DOT)
					or (absFwdDot <= WALL_GLANCE_MIN_DOT and wallMoveDot < -WALL_GLANCE_MIN_DOT)
				then
					isGlancingWallSlide = true
				elseif absFwdDot >= WALL_GLANCE_MAX_DOT then
					-- If ONLY one outer bumper corner caught a building pillar while center lane is clear,
					-- deflect cleanly around the corner instead of slamming into a head-on dead stop!
					if (not wallCenterBlocked) and wallCornerSide ~= 0 and absCurrentForProbe > 10.0 then
						isSingleCornerClip = true
						isGlancingWallSlide = true
					else
						isHeadOnWallBlocked = true
					end
				end
			end
		end
	end

	local targetWallPitch = 0.0
	if isHeadOnWallBlocked and ((displacementSpeed ~= nil and (displacementSpeed :: number) < 3.0) or wallClosestDist <= (chassis.Size.Z * 0.5 + 0.65)) then
		targetWallPitch = if movingReverseForWall then math.rad(1.8) else -math.rad(2.2)
	end
	wallCushionPitchOffset += (targetWallPitch - wallCushionPitchOffset) * (1 - math.exp(-12.0 * dt))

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

	-- Apply glancing wall-deflection scrape damping OR gentle head-on wall deceleration cushion
	local halfChassisLen = chassis.Size.Z * 0.5
	local activeSweepLookahead = math.clamp(WALL_FEELER_REACH_EXTRA + math.abs(currentSpeed) * 0.016, WALL_FEELER_REACH_EXTRA, 2.75)
	local wallProxAlpha = math.clamp(1.0 - (wallClosestDist - halfChassisLen) / activeSweepLookahead, 0.0, 1.0)

	if isGlancingWallSlide then
		if isSingleCornerClip then
			-- Grazing a building edge with one corner: retain ~85% momentum while deflecting past the corner
			currentSpeed *= math.exp(-1.45 * math.max(0.25, wallProxAlpha) * dt)
		else
			local absDot = math.clamp(math.abs(wallForwardDot), WALL_GLANCE_MIN_DOT, WALL_GLANCE_MAX_DOT)
			local angleSeverity = (absDot - WALL_GLANCE_MIN_DOT) / (WALL_GLANCE_MAX_DOT - WALL_GLANCE_MIN_DOT)
			local scrapeFriction = (0.30 + 1.35 * angleSeverity) * math.max(0.25, wallProxAlpha)
			currentSpeed *= math.exp(-scrapeFriction * dt)
		end
	elseif isHeadOnWallBlocked then
		if (displacementSpeed ~= nil and (displacementSpeed :: number) < 3.0) or wallClosestDist <= (halfChassisLen + 0.65) then
			local gentleCushionCap = if movingReverseForWall
				then (if rawThrottle < -0.1 then -4.2 else 0.0)
				else (if rawThrottle > 0.1 then 4.5 else 0.0)
			currentSpeed = moveToward(currentSpeed, gentleCushionCap, math.max(brakeDecel * 1.55, 145) * dt)
		elseif wallClosestDist < (halfChassisLen + activeSweepLookahead) then
			local approachAlpha = math.clamp((wallClosestDist - halfChassisLen) / activeSweepLookahead, 0.08, 1.0)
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

	-- 6b. Dynamic Weight Transfer (critically-damped 2nd-order longitudinal dive/squat + lateral cornering roll)
	local rawLongAccel = math.clamp((currentSpeed - prevSpeedForAccel) / math.max(dt, 1 / 240), -135.0, 115.0)
	prevSpeedForAccel = currentSpeed
	filteredLongAccel += (rawLongAccel - filteredLongAccel) * (1 - math.exp(-14.0 * dt))

	local activeBraking = (rawThrottle < -0.05 and currentSpeed > 1.5) or (handbrakeHeld and absSpeed > 3.5)
	local decelBraking = (currentSpeed > 8.0 and filteredLongAccel < -22.0 and rawThrottle <= 0.05)
	local brakingNow = activeBraking or decelBraking
	local reversingNow = (currentSpeed < -0.85) or (currentSpeed <= 0.35 and rawThrottle < -0.10)

	if math.abs(alienVisualPitchJolt) > 0.0005 or math.abs(alienVisualRollJolt) > 0.0005 then
		local joltDecay = math.exp(-dt * 13.5)
		alienVisualPitchJolt *= joltDecay
		alienVisualRollJolt *= joltDecay
	else
		alienVisualPitchJolt = 0
		alienVisualRollJolt = 0
	end

	local desiredWeightPitch = 0.0
	if groundedNow and onRampTimer <= 0 then
		if activeBraking and currentSpeed > 2.0 then
			local diveStrength = math.clamp(0.38 + (-filteredLongAccel) / 95.0, 0.35, 1.0) * math.clamp(currentSpeed / 14.0, 0, 1)
			desiredWeightPitch = -math.rad(2.35) * diveStrength
		elseif isBoosting and currentSpeed >= -0.5 then
			local boostSquat = math.clamp(0.55 + filteredLongAccel / 80.0, 0.48, 1.0)
			desiredWeightPitch = math.rad(2.75) * boostSquat
		elseif rawThrottle > 0.12 and filteredLongAccel > 3.0 and currentSpeed >= 0 then
			local launchSquat = math.clamp(filteredLongAccel / 42.0, 0, 1) * rawThrottle
			desiredWeightPitch = math.rad(1.85) * launchSquat
		elseif filteredLongAccel < -18.0 and currentSpeed > 6.0 then
			desiredWeightPitch = -math.rad(1.25) * math.clamp((-filteredLongAccel) / 75.0, 0, 1)
		end
	end
	desiredWeightPitch += alienVisualPitchJolt + wallCushionPitchOffset

	-- Lateral body roll: leans smoothly onto outside tires in turns/drifts (zero roll when stationary!)
	local suspensionCompliance = math.clamp(hoverHeight / 2.2, 0.76, 1.18)
	local latSpeedFactor = math.clamp(absSpeed / 58.0, 0, 1.12) * math.clamp(absSpeed / 10.0, 0, 1)
	local maxTurnRollRad = math.rad(if isDrifting then 4.1 else 2.55) * suspensionCompliance
	local steerSignForRoll = if currentSpeed >= -0.5 then -smoothedSteer else smoothedSteer
	local desiredWeightRoll = (if groundedNow then (steerSignForRoll * latSpeedFactor * maxTurnRollRad) else 0.0)
		+ alienVisualRollJolt

	-- Sub-stepped critically-damped 2nd-order integrator (omega = 13.5, zeta = 1.0): zero sign-flip across 30-240 FPS!
	do
		local wtOmega = 13.5
		local wtK = wtOmega * wtOmega
		local wtC = 2.0 * wtOmega
		local wtSteps = math.clamp(math.ceil(dt * 180), 1, 8)
		local wtH = dt / wtSteps
		for _ = 1, wtSteps do
			local pitchAcc = (desiredWeightPitch - dynWeightPitch) * wtK - dynWeightPitchVel * wtC
			dynWeightPitchVel += pitchAcc * wtH
			dynWeightPitch += dynWeightPitchVel * wtH

			local rollAcc = (desiredWeightRoll - dynWeightRoll) * wtK - dynWeightRollVel * wtC
			dynWeightRollVel += rollAcc * wtH
			dynWeightRoll += dynWeightRollVel * wtH
		end
		if math.abs(desiredWeightPitch) < 0.0004 and math.abs(dynWeightPitch) < 0.0004 and math.abs(dynWeightPitchVel) < 0.002 then
			dynWeightPitch = 0
			dynWeightPitchVel = 0
		end
		if math.abs(desiredWeightRoll) < 0.0004 and math.abs(dynWeightRoll) < 0.0004 and math.abs(dynWeightRollVel) < 0.002 then
			dynWeightRoll = 0
			dynWeightRollVel = 0
		end
	end

	-- 7. Progressive Speed-Sensitive Steering, Counter-Steer Stability & Glancing Wall Yaw Alignment Assist
	local motionGate = math.clamp(absSpeed / 7.2, 0, 1)
	if math.abs(rawThrottle) > 0.05 then
		local launchTurnFloor = 0.20 + 0.42 * math.clamp(absSpeed / 5.5, 0, 1)
		motionGate = math.max(motionGate, launchTurnFloor)
	end
	if isHeadOnWallBlocked and math.abs(rawSteer) > 0.12 then
		motionGate = math.max(motionGate, 0.78)
	end

	local driftBoost = if isDrifting then (DRIFT_STEER_MULTIPLIER * math.clamp(driftFactor, 0.9, 1.6)) else 1.0
	local highSpeedRatio = absSpeed / 92.0
	local speedTurnDamp = 1 + absSpeed * 0.0084 + (if isDrifting then 0 else (highSpeedRatio * highSpeedRatio * 0.26))
	local effectiveTurnRate = (turnSpeed * driftBoost) / speedTurnDamp
	local steerDir = if (currentSpeed < -1.0 or movingReverseForWall) then 1 else -1
	local targetYawRate = smoothedSteer * effectiveTurnRate * steerDir * motionGate

	-- Proportional Critically-Damped Glancing Wall-Deflection Yaw Assist (tapers smoothly to 0 as car aligns parallel!)
	local wallSlideYawAssist = 0.0
	local wallTangentHoriz: Vector3? = nil
	if isGlancingWallSlide and wallNormalXZ ~= nil then
		local wn = wallNormalXZ :: Vector3
		local travelDir = if movingReverseForWall then -flatForward else flatForward
		if isSingleCornerClip and wallCornerSide ~= 0 then
			-- Deflect cleanly away from the single clipped building corner
			local speedAlpha = math.clamp(absSpeed / 26.0, 0.45, 1.0)
			local pivotSign = if wallCornerSide < 0 then -1.0 else 1.0
			if movingReverseForWall then
				pivotSign = -pivotSign
			end
			wallSlideYawAssist = pivotSign * (1.55 + 0.95 * wallProxAlpha) * speedAlpha
			local cornerTangent = (travelDir - (if movingReverseForWall then -flatRight else flatRight) * (wallCornerSide * 0.42)).Unit
			wallTangentHoriz = cornerTangent
		else
			local rawWallTangent = travelDir - wn * travelDir:Dot(wn)
			if rawWallTangent.Magnitude > 0.02 then
				local unitTangent = rawWallTangent.Unit
				wallTangentHoriz = unitTangent
				local sinYawErr = travelDir:Cross(unitTangent).Y
				local speedAlpha = math.clamp(math.max(absSpeed, math.abs(rawThrottle) * 16.0) / 24.0, 0.42, 1.0)
				local proxGain = 0.45 + 0.55 * wallProxAlpha
				wallSlideYawAssist = math.clamp(sinYawErr * 4.6, -2.9, 2.9) * proxGain * speedAlpha
			end
		end
		if wallContactPos and absSpeed > 15.0 and wallProxAlpha > 0.18 then
			emitWallScrapeFeedback(wallContactPos, wallCornerSide, math.clamp(wallProxAlpha * (absSpeed / 55.0), 0.15, 1.0))
		end
	elseif isHeadOnWallBlocked and wallNormalXZ ~= nil and wallCornerSide ~= 0 and math.abs(rawSteer) < 0.15 and math.abs(rawThrottle) > 0.25 then
		-- Low-speed corner-clip pivot assist when pressed against a pillar edge
		local pivotSign = if wallCornerSide < 0 then -1.0 else 1.0
		if movingReverseForWall then
			pivotSign = -pivotSign
		end
		wallSlideYawAssist = pivotSign * 1.75
	end
	targetYawRate += wallSlideYawAssist

	local targetSlip = if isDrifting
		then (-smoothedSteer * DRIFT_SLIP_ANGLE_MAX * math.clamp(absSpeed / 40, 0.3, 1.0))
		else 0
	local slipAlpha = 1 - math.exp(-(if isDrifting then 9.5 else 15.0) * dt)
	smoothedSlipAngle += (targetSlip - smoothedSlipAngle) * slipAlpha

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

		-- Combine 4-corner terrain normal with critically-damped dynamic weight-transfer pitch & roll
		local currentAngVel = chassis.AssemblyAngularVelocity
		local rightVec = chassis.CFrame.RightVector
		local upVec = chassis.CFrame.UpVector

		local proactiveGroundRighting = (upVec.Y < PROACTIVE_RIGHTING_COS)
		local targetBodyNormal = surfaceNormal
		if not proactiveGroundRighting then
			local tiltedNormal = surfaceNormal
				- flatForward * math.tan(dynWeightPitch)
				+ flatRight * math.tan(dynWeightRoll)
			if tiltedNormal.Magnitude > 0.001 then
				targetBodyNormal = tiltedNormal.Unit
			end
		end

		local alignCross = upVec:Cross(targetBodyNormal)
		if upVec.Y < 0.15 and alignCross.Magnitude < 0.25 then
			alignCross = forwardVec * (if rightVec.Y >= 0 then 1 else -1)
		end

		local pitchErr = alignCross:Dot(rightVec)
		local rollErr = alignCross:Dot(forwardVec)
		local pitchAngVel = currentAngVel:Dot(rightVec)
		local rollAngVel = currentAngVel:Dot(forwardVec)

		-- Continuous soft-zone deadband (0.0035 rad ~= 0.20 deg) + proactive >52 deg self-righting boost!
		local SOFT_ANG_DEADBAND = 0.0035
		local softPitchErr = math.sign(pitchErr) * math.max(0.0, math.abs(pitchErr) - SOFT_ANG_DEADBAND)
		local softRollErr = math.sign(rollErr) * math.max(0.0, math.abs(rollErr) - SOFT_ANG_DEADBAND)

		local kpPitch = if proactiveGroundRighting then 9.0 else 6.4
		local kdPitch = if proactiveGroundRighting then 0.46 else 0.36
		local maxPitchRate = if proactiveGroundRighting then 7.6 else 4.8

		local kpRoll = if proactiveGroundRighting then 9.6 else 6.8
		local kdRoll = if proactiveGroundRighting then 0.48 else 0.38
		local maxRollRate = if proactiveGroundRighting then 8.2 else 5.2

		local stabilizePitch = 0.0
		if math.abs(softPitchErr) > 0.0 or math.abs(pitchAngVel) >= 0.025 then
			stabilizePitch = math.clamp(softPitchErr * kpPitch - pitchAngVel * kdPitch, -maxPitchRate, maxPitchRate)
		end

		local stabilizeRoll = 0.0
		if math.abs(softRollErr) > 0.0 or math.abs(rollAngVel) >= 0.025 then
			stabilizeRoll = math.clamp(softRollErr * kpRoll - rollAngVel * kdRoll, -maxRollRate, maxRollRate)
		end

		local joltOverlay = Vector3.zero
		if alienAngJoltTimer > 0 then
			alienAngJoltTimer = math.max(0, alienAngJoltTimer - dt)
			local joltAlpha = alienAngJoltTimer / math.max(0.05, alienAngJoltDuration)
			joltOverlay = activeAlienAngJolt * (joltAlpha * joltAlpha)
		end

		local releasingSteer = (math.abs(rawSteer) < 0.04) and (not isDrifting) and (math.abs(wallSlideYawAssist) < 0.01)
		local counterSteering = (not isDrifting) and (rawSteer * (-currentAngVel.Y * steerDir) < -0.04)

		local desiredAngVel = Vector3.new(0, targetYawRate, 0)
			+ rightVec * stabilizePitch
			+ forwardVec * stabilizeRoll
			+ joltOverlay
		local angBlendRate = if releasingSteer then 28.0 elseif counterSteering then 25.0 else 20.0
		local nextAngVel = currentAngVel:Lerp(desiredAngVel, 1 - math.exp(-angBlendRate * dt))
		if releasingSteer and math.abs(targetYawRate) < 0.005 and math.abs(nextAngVel.Y) < 0.045 then
			nextAngVel = Vector3.new(0, 0, 0) + rightVec * nextAngVel:Dot(rightVec) + forwardVec * nextAngVel:Dot(forwardVec)
		end
		if desiredAngVel.Magnitude < 0.006 and nextAngVel.Magnitude < 0.028 then
			chassis.AssemblyAngularVelocity = Vector3.zero
		else
			chassis.AssemblyAngularVelocity = nextAngVel
		end

		-- Project velocity vector along the surface slope tangent + strong straight-line lateral counter-steer damping
		local currentLateralSpeed = vel:Dot(flatRight)
		local grip = if isDrifting then DRIFT_LATERAL_GRIP else NORMAL_LATERAL_GRIP
		local lateralDampMult = if releasingSteer then 18.5 elseif counterSteering then 16.0 else 13.0
		local nextLateralSpeed = currentLateralSpeed * math.exp(-grip * lateralDampMult * dt)
		if isDrifting then
			nextLateralSpeed += smoothedSteer * currentSpeed * 0.22 * driftFactor * dt * 6
		elseif math.abs(nextLateralSpeed) < 0.04 and (absSpeed < 0.20 or releasingSteer) then
			if math.abs(nextLateralSpeed) < 0.04 then
				nextLateralSpeed = 0
			end
		end
		if absSpeed < 0.05 and math.abs(rawThrottle) < 0.05 and not isBoosting then
			currentSpeed = 0
		end

		local targetVel = slopeForward.Unit * currentSpeed + flatRight * nextLateralSpeed

		-- Glancing Wall/Building/Barrier Tangential Velocity Projection + Gentle Outward Normal Push
		if isGlancingWallSlide and wallNormalXZ ~= nil then
			local wn = wallNormalXZ :: Vector3
			if isSingleCornerClip and wallCornerSide ~= 0 then
				-- Smoothly push laterally past the single clipped building corner while stripping inward normal component
				local clearSideDir = (if movingReverseForWall then -flatRight else flatRight) * (-wallCornerSide)
				local lateralClearSpeed = math.clamp(absSpeed * 0.24 + 3.8, 3.8, 12.5) * math.max(0.35, wallProxAlpha)
				targetVel = targetVel - wn * math.min(0, targetVel:Dot(wn)) + clearSideDir * lateralClearSpeed + wn * (1.2 + 2.6 * wallProxAlpha)
			elseif wallTangentHoriz ~= nil then
				local wt = wallTangentHoriz :: Vector3
				local slopeWallTangent = wt - surfaceNormal * wt:Dot(surfaceNormal)
				slopeWallTangent = if slopeWallTangent.Magnitude > 0.01 then slopeWallTangent.Unit else wt
				local preservedSpeed = absSpeed * math.clamp(1.0 - 0.16 * math.abs(wallForwardDot), 0.84, 0.99)
				local outwardPush = wn * (0.95 + 4.15 * wallProxAlpha * wallProxAlpha)
				targetVel = Vector3.new(
					slopeWallTangent.X * preservedSpeed + outwardPush.X,
					slopeWallTangent.Y * preservedSpeed,
					slopeWallTangent.Z * preservedSpeed + outwardPush.Z
				)
			else
				local wallTangent = targetVel - wn * math.min(0, targetVel:Dot(wn))
				targetVel = wallTangent + wn * (0.95 + 3.8 * wallProxAlpha)
			end
		elseif isHeadOnWallBlocked and wallNormalXZ ~= nil then
			local wn = wallNormalXZ :: Vector3
			local wallTangent = targetVel - wn * math.min(0, targetVel:Dot(wn))
			local closeGap = (halfChassisLen + 0.48) - wallClosestDist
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

		-- Parabolic mid-air flight stabilization + proactive >52 deg self-righting torque so cars recover cleanly in air!
		local rightVec = chassis.CFrame.RightVector
		local lookVec = chassis.CFrame.LookVector
		local upVec = chassis.CFrame.UpVector
		local curAirAngVel = chassis.AssemblyAngularVelocity
		local yawInput = -rawSteer * 0.85

		if upVec.Y < PROACTIVE_RIGHTING_COS then
			-- Tilted past 52 degrees: engage strong proactive roll/pitch self-righting torque toward world +Y!
			local rightingCross = upVec:Cross(Vector3.yAxis)
			if rightingCross.Magnitude < 0.18 then
				rightingCross = lookVec * (if rightVec.Y >= 0 then 1 else -1)
			end
			local rightingAxis = rightingCross.Unit
			local tiltExcess = math.clamp((PROACTIVE_RIGHTING_COS - upVec.Y) / PROACTIVE_RIGHTING_COS, 0.0, 1.0)
			local restoreSpeed = 4.6 + 5.2 * tiltExcess
			local proactiveAngVel = rightingAxis * restoreSpeed + Vector3.new(0, yawInput * 0.5, 0)
			chassis.AssemblyAngularVelocity = curAirAngVel:Lerp(proactiveAngVel, 1 - math.exp(-15.5 * dt))
		else
			local arcPitchTargetY = math.clamp(vel.Y / math.max(38, absSpeed), -0.24, 0.36)
				+ math.clamp(rawThrottle * 0.08, -0.10, 0.10)
			local airPitchErr = lookVec.Y - math.clamp(arcPitchTargetY, -0.30, 0.42)
			local airRollErr = rightVec.Y

			local pitchTorque = math.clamp(-airPitchErr * 5.8 - curAirAngVel:Dot(rightVec) * 0.25, -AIR_PITCH_TORQUE * 1.4, AIR_PITCH_TORQUE * 1.4)
			local rollTorque = math.clamp(airRollErr * 8.2 - rawSteer * 0.22 - curAirAngVel:Dot(lookVec) * 0.28, -AIR_ROLL_TORQUE * 1.6, AIR_ROLL_TORQUE * 1.6)

			local airAngVel = rightVec * pitchTorque + lookVec * rollTorque + Vector3.new(0, yawInput, 0)
			chassis.AssemblyAngularVelocity = curAirAngVel:Lerp(airAngVel, 1 - math.exp(-11.5 * dt))
		end

		-- Airborne speed cap (a hydrant/explosion launch cannot read 108 mph in a 58 mph car)
		local airCap = maxSpeed * (1 + NITRO_SPEED_BONUS) * 1.15
		local airHoriz = Vector3.new(vel.X, 0, vel.Z)
		if airHoriz.Magnitude > airCap then
			airHoriz = airHoriz.Unit * airCap
			chassis.AssemblyLinearVelocity = Vector3.new(airHoriz.X, vel.Y, airHoriz.Z)
		end
	end

	-- 8. Reactive Brake/Reverse/Nitro Lights, Tire Slip Feedback, Near-Miss Checks & Deduplicated HUD Attributes
	local lateralSlipAbs = math.abs(vel:Dot(flatRight))
	local hardBrakingSkid = groundedNow and activeBraking and absSpeed > 20
	local corneringTireSlip = groundedNow and (not isDrifting) and absSpeed > 34 and lateralSlipAbs > 9.5 and math.abs(smoothedSteer) > 0.55
	local launchWheelspin = groundedNow and isBoosting and rawThrottle > 0.65 and absSpeed < 24
	local tireSlipActive = isDrifting or hardBrakingSkid or corneringTireSlip or launchWheelspin
	local slipSmokeRate = if isDrifting
		then math.clamp(32 + lateralSlipAbs * 0.9, 32, 56)
		elseif hardBrakingSkid then 38
		elseif launchWheelspin then 34
		else 22

	setLocalVFX(model, isBoosting, tireSlipActive, slipSmokeRate)
	checkNearMisses(model, chassis.Position, absSpeed)
	applyBrakeLightState(model, brakingNow, reversingNow)

	-- Round 4 B3: above 60 mph the cached hinged bumper's limit restitution is damped and angular
	-- velocity is bled off so the sag does not jitter the car. Bumper stays CanCollide=false.
	local bumper = (rig :: ActiveVehicleRigCache).FrontBumper
	if bumper and bumper.Parent and bumper:GetAttribute("PanelHinged") == true then
		bumper.CanCollide = false
		local hinge = (rig :: ActiveVehicleRigCache).FrontBumperHinge
		if not hinge then
			refreshCachedBumperHinge(rig :: ActiveVehicleRigCache)
			hinge = (rig :: ActiveVehicleRigCache).FrontBumperHinge
		end
		if hinge and hinge.Parent then
			hinge.ActuatorType = Enum.ActuatorType.None
			local mphNow = absSpeed * 1.15
			if mphNow > 60 then
				hinge.Restitution = 0.06
				bumper.AssemblyAngularVelocity = bumper.AssemblyAngularVelocity * math.clamp(1 - dt * 10, 0.15, 1)
			else
				hinge.Restitution = 0.35
			end
		end
	end

	-- Speedometer reads REAL displacement (studs/s -> mph); attributes update ONLY on value changes!
	local speedRounded = math.round(displayedSpeed)
	local mph = math.round(displayedSpeed * 1.15)
	local ratio = math.clamp(nitroFuel / math.max(0.1, nitroMax), 0, 1)
	local nitroPct = math.round(ratio * 100)
	local driftDeg = math.round(math.deg(math.abs(smoothedSlipAngle)))
	local airTenths = math.floor(airTime * 10 + 0.5)

	if speedRounded ~= lastHudSpeed then
		lastHudSpeed = speedRounded
		localPlayer:SetAttribute("VehicleSpeed", speedRounded)
	end
	if mph ~= lastHudMPH then
		lastHudMPH = mph
		localPlayer:SetAttribute("VehicleSpeedMPH", mph)
		localPlayer:SetAttribute("SpeedMPH", mph)
	end
	if currentGear ~= lastHudGear then
		lastHudGear = currentGear
		localPlayer:SetAttribute("CurrentGear", currentGear)
		localPlayer:SetAttribute("Gear", currentGear)
	end
	if math.abs(ratio - lastHudNitroRatio) >= 0.004 then
		lastHudNitroRatio = ratio
		localPlayer:SetAttribute("NitroRatio", ratio)
	end
	if nitroPct ~= lastHudNitroPct then
		lastHudNitroPct = nitroPct
		localPlayer:SetAttribute("NitroFuel", nitroPct)
	end
	if isDrifting ~= lastHudDrifting then
		lastHudDrifting = isDrifting
		localPlayer:SetAttribute("IsDrifting", isDrifting)
	end
	if isBoosting ~= lastHudBoosting then
		lastHudBoosting = isBoosting
		localPlayer:SetAttribute("IsBoosting", isBoosting)
	end
	if driftDeg ~= lastHudDriftDeg then
		lastHudDriftDeg = driftDeg
		localPlayer:SetAttribute("DriftAngle", driftDeg)
	end
	if airTenths ~= lastHudAirTenths then
		lastHudAirTenths = airTenths
		localPlayer:SetAttribute("AirTime", airTenths * 0.1)
	end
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

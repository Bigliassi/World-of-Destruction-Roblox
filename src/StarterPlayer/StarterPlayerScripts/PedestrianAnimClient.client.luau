--!strict
--[[
	PedestrianAnimClient.client.luau  (Round 3 B2 + Wave 13 + Wave 15 60FPS Biomechanical & Flight Animator)
	Client-side 60 FPS realistic citizen gait + emotional invasion body language for NPCPedestrians,
	plus 60 FPS RenderStepped / Stepped biomechanical & flight physics animation for AlienMonsters
	(UFO_ScoutSaucer aerodynamics & 6.2->12.5 rad/s attack spin-up, BioSpider 6-leg tripod + -0.65 crouch-coil
	& curb/turn banking + rapid mandible snap, R15 90-stud predatory tracking + speed lean/turn bank +
	AttackState telegraphs + 0.18s twin 3D crescent claw-slash trails + SpitWindup 1.5->3.6 core light pulse +
	GoliathBrute/OverlordTitanBoss ~1.85 Hz footstep dust & <65 stud camera stomp tremors) and
	Sky LeoCityAlienMothership (outer ring hub, void halo, 5 beam pulse rings & 3 figure-8 escort UFOs).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer

--------------------------------------------------------------------------------
-- SECTION 1: 60 FPS REALISTIC CITIZEN GAIT & EMOTIONAL INVASION BODY LANGUAGE
--------------------------------------------------------------------------------

local ANIM_RADIUS = 260 -- studs from the player inside which rigs are animated (sleep > 260 studs)
local LOD_NEAR_RADIUS = 110 -- 60 Hz full biomechanical stride/flee/cower/turn-bank/stumble inside 110 studs
local LOD_NEAR_RADIUS_SQ = LOD_NEAR_RADIUS * LOD_NEAR_RADIUS
local LOD_MID_RADIUS = 240 -- 20 Hz smooth mid-range cadence across 110..240 studs
local LOD_MID_RADIUS_SQ = LOD_MID_RADIUS * LOD_MID_RADIUS
local ANIM_RADIUS_SQ = ANIM_RADIUS * ANIM_RADIUS
local LOD_MID_INTERVAL = 1 / 20 -- 20 Hz mid-range update cadence (0.05s)
local LOD_FRINGE_INTERVAL = 1 / 12 -- 12 Hz outer fringe transition band (240..260 studs on-screen)
local OFFSCREEN_AWAKE_BUBBLE_SQ = 26 * 26 -- keep peds within 26 studs awake so close shadows/edges never pop
local OFFSCREEN_BEHIND_CAM_DOT = -0.22 -- sleep off-screen peds behind camera frustum
local REFRESH_INTERVAL = 0.5 -- seconds between distance re-sorts
local HEAD_TURN_RADIUS = 30 -- studs: heads follow the player/car with living curiosity inside this radius
local HEAD_MAX_YAW = math.rad(72)
local HEAD_MAX_PITCH = math.rad(14)
local HEAD_TURN_RATE = 6.5 -- rad/s easing
local WALK_PHASE_RATE = 8.5 -- rad/s calm walking cadence
local FLEE_CADENCE_MULT = 1.85 -- 1.85x urgent run cadence during "FleeSprint"
local SWING_AMPLITUDE = math.rad(28) -- calm walking arm/leg swing
local FLEE_SWING_AMPLITUDE = math.rad(46) -- deeper 46 deg arm/leg pump during "FleeSprint"
local STRIDE_BOUNCE_AMP = 0.11 -- vertical stride bounce (math.abs(math.sin(phase)) * 0.11)
local TORSO_COUNTER_ROT_AMP = math.rad(5) -- natural shoulder/torso counter-rotation
local STROLLER_ARM_PITCH = math.rad(35)
local MOVING_SPEED = 1.25 -- studs/s of root displacement that counts as walking
local BLEND_RATE = 7.0 -- per second: swing amplitude eases in/out with movement
local MOOD_BLEND_RATE = 8.5 -- per second: smooth emotional transitions across InvasionMood states
local PANIC_MAX_BANK_ROLL = math.rad(16) -- natural lean-into-turn banking angle while fleeing around corners
local PANIC_MAX_TURN_YAW = math.rad(10) -- upper-torso cornering lead twist
local STUMBLE_DURATION = 0.48 -- seconds for natural panic trip-and-catch-balance recovery arc

-- Wave 18 Cloud R15 Creature & Citizen Animations
local ANIM_ALIEN_HUNCHED_PREDATOR_STALK = "rbxassetid://111167460310168"
local ANIM_ALIEN_FERAL_LEAP_COMBO = "rbxassetid://83783233914193"
local ANIM_PARENT_URGENT_EVAC_GESTURE = "rbxassetid://101663433594902"
local ANIM_CITIZEN_SHELTER_RELIEF_CHEER = "rbxassetid://98280234086655"

local LIMB_NAMES = { "LeftUpperArm", "RightUpperArm", "LeftLowerLeg", "RightLowerLeg" }

type PedAnim = {
	model: Model,
	root: BasePart,
	rig: Model?,
	torsoWeld: Weld?,
	limbWelds: { Weld? }, -- indexed 1..4 matching LIMB_NAMES
	limbJointC0: { CFrame? }, -- shoulder/hip pivot sockets in Torso space
	limbHalfDrop: { number }, -- half-length drop from socket to limb part center
	headWeld: Weld?,
	scale: number,
	hasStroller: boolean,
	lastPos: Vector3?,
	lastMoveDirXZ: Vector3?,
	turnBankRoll: number,
	turnTorsoYaw: number,
	stumbleTimer: number,
	stumbleCooldown: number,
	lodAccumDt: number,
	isSleeping: boolean,
	phase: number,
	seedPhase: number,
	blend: number,
	headYaw: number,
	headPitch: number,
	cowerBlend: number,
	fleeBlend: number,
	cheerBlend: number,
	parentEvacBlend: number,
	shelterRestBlend: number,
	activeCloudAnimId: string,
	r15TrackById: { [string]: AnimationTrack },
}

local tracked: { PedAnim } = {}
local byModel: { [Model]: PedAnim } = {}
local restC0: { [Weld]: CFrame } = setmetatable({}, { __mode = "k" }) :: any -- weak keys so despawned/swapped rig welds never leak
local refreshTimer = 0

local function restOf(weld: Weld): CFrame
	local c = restC0[weld]
	if not c then
		c = weld.C0
		restC0[weld] = c
	end
	return c
end

local function findWeld(rig: Model, partName: string): Weld?
	local part = rig:FindFirstChild(partName)
	if not part then
		return nil
	end
	local weld = part:FindFirstChild(partName .. "_Weld")
	if weld and weld:IsA("Weld") then
		return weld
	end
	local anyWeld = part:FindFirstChildOfClass("Weld")
	if anyWeld then
		return anyWeld
	end
	return nil
end

local function resetPedRigWelds(anim: PedAnim)
	if anim.torsoWeld and anim.torsoWeld.Parent then
		anim.torsoWeld.C0 = restOf(anim.torsoWeld)
	end
	for _, weld in ipairs(anim.limbWelds) do
		if weld and weld.Parent then
			weld.C0 = restOf(weld)
		end
	end
	if anim.headWeld and anim.headWeld.Parent then
		anim.headWeld.C0 = restOf(anim.headWeld)
	end
end

-- Rebinds the welds & shoulder/hip socket pivots when the server swaps NearRig <-> FarRig
local function bindRig(anim: PedAnim)
	local rig = (anim.model:FindFirstChild("NearRig") or anim.model:FindFirstChild("FarRig")) :: Model?
	if rig == anim.rig then
		return
	end
	if anim.rig then
		resetPedRigWelds(anim)
	end
	anim.rig = rig
	anim.torsoWeld = nil
	anim.limbWelds = {}
	anim.limbJointC0 = {}
	anim.limbHalfDrop = {}
	anim.headWeld = nil
	anim.hasStroller = false
	if not rig then
		return
	end

	local rawScale = tonumber(anim.model:GetAttribute("NPCScale")) or tonumber(rig:GetAttribute("NPCScale"))
	anim.scale = math.clamp(rawScale or anim.root.Size.Y, 0.60, 1.30)

	anim.torsoWeld = findWeld(rig, "Torso")
	if anim.torsoWeld then
		restOf(anim.torsoWeld)
	end

	for i, name in ipairs(LIMB_NAMES) do
		local w = findWeld(rig, name)
		anim.limbWelds[i] = w
		if w then
			local rest = restOf(w)
			local part = w.Part1
			local attrJoint = if part then part:GetAttribute("JointC0") else nil
			local attrLen = if part then part:GetAttribute("LimbLength") else nil
			if typeof(attrJoint) == "CFrame" and typeof(attrLen) == "number" then
				anim.limbJointC0[i] = attrJoint
				anim.limbHalfDrop[i] = attrLen * 0.5
			else
				-- FarRig silhouette: compute shoulder/hip socket cleanly from rest C0 + limb height
				local drop = if part then (part.Size.Y * 0.395) else (0.85 * anim.scale)
				anim.limbHalfDrop[i] = drop
				anim.limbJointC0[i] = rest * CFrame.new(0, drop, 0)
			end
		else
			anim.limbJointC0[i] = nil
			anim.limbHalfDrop[i] = 0
		end
	end

	anim.headWeld = findWeld(rig, "Head")
	if anim.headWeld then
		restOf(anim.headWeld)
	end
	anim.hasStroller = rig:GetAttribute("HasStroller") == true
end

local function posePedLimb(anim: PedAnim, idx: number, pitch: number, yaw: number, roll: number)
	local w = anim.limbWelds[idx]
	if not w or not w.Parent then
		return
	end
	local joint = anim.limbJointC0[idx]
	local drop = anim.limbHalfDrop[idx] or 0
	if joint then
		w.C0 = joint * CFrame.Angles(pitch, yaw, roll) * CFrame.new(0, -drop, 0)
	else
		w.C0 = restOf(w) * CFrame.Angles(pitch, yaw, roll)
	end
end

local function playerFocusPosition(): Vector3?
	local char = localPlayer.Character
	if char then
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and hum.SeatPart then
			return hum.SeatPart.Position
		end
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			return hrp.Position
		end
	end
	local cam = Workspace.CurrentCamera
	return if cam then cam.CFrame.Position else nil
end

local function refreshTracked(focus: Vector3)
	local nextList: { PedAnim } = {}
	local seen: { [Model]: boolean } = {}
	for _, inst in ipairs(CollectionService:GetTagged("NPCPedestrian")) do
		if inst:IsA("Model") and inst.Parent then
			local root = inst.PrimaryPart or inst:FindFirstChild("Torso")
			if root and root:IsA("BasePart") and (root.Position - focus).Magnitude <= ANIM_RADIUS then
				local anim = byModel[inst]
				if not anim then
					local seedNum = tonumber(inst:GetAttribute("NPCSeed")) or (#nextList * 137)
					local initPhase = (seedNum % 19) * 0.33
					local staggerOffset = ((seedNum % 17) / 17.0) * LOD_MID_INTERVAL
					local initStumbleWait = 4.5 + (seedNum % 23) * 0.38
					anim = {
						model = inst,
						root = root,
						rig = nil,
						torsoWeld = nil,
						limbWelds = {},
						limbJointC0 = {},
						limbHalfDrop = {},
						headWeld = nil,
						scale = math.clamp(root.Size.Y, 0.60, 1.30),
						hasStroller = false,
						lastPos = nil,
						lastMoveDirXZ = nil,
						turnBankRoll = 0,
						turnTorsoYaw = 0,
						stumbleTimer = 0,
						stumbleCooldown = initStumbleWait,
						lodAccumDt = staggerOffset,
						isSleeping = false,
						phase = initPhase,
						seedPhase = initPhase,
						blend = 0,
						headYaw = 0,
						headPitch = 0,
						cowerBlend = 0,
						fleeBlend = 0,
						cheerBlend = 0,
						parentEvacBlend = 0,
						shelterRestBlend = 0,
						activeCloudAnimId = "",
						r15TrackById = {},
					}
					byModel[inst] = anim
				end
				anim.root = root
				table.insert(nextList, anim :: PedAnim)
				seen[inst] = true
			end
		end
	end
	-- Peds that left the radius: rest pose once, then drop them
	for _, anim in ipairs(tracked) do
		if not seen[anim.model] then
			if anim.rig then
				resetPedRigWelds(anim)
				anim.rig = nil
				anim.torsoWeld = nil
				anim.limbWelds = {}
				anim.limbJointC0 = {}
				anim.limbHalfDrop = {}
				anim.headWeld = nil
			end
			if anim.activeCloudAnimId ~= "" then
				for _, tr in pairs(anim.r15TrackById) do
					if tr.IsPlaying then
						pcall(function()
							tr:Stop(0.15)
						end)
					end
				end
				anim.activeCloudAnimId = ""
			end
			anim.lastPos = nil
			if not anim.model.Parent then
				table.clear(anim.r15TrackById)
				byModel[anim.model] = nil
			end
		end
	end
	tracked = nextList
end

local function animatePedestrian(anim: PedAnim, dt: number, focus: Vector3, clock: number, isMidLod: boolean)
	local root = anim.root
	if not root.Parent then
		return
	end
	bindRig(anim)
	if not anim.rig then
		return
	end

	-- Read emotional invasion state ("Calm" | "Cower" | "FleeSprint" | "ShelterCheer")
	-- plus Wave 18 ParentUrgentEvacGesture ("rbxassetid://101663433594902") & CitizenShelterReliefCheer ("rbxassetid://98280234086655")
	local moodRaw = anim.model:GetAttribute("InvasionMood")
	local mood = if typeof(moodRaw) == "string" and moodRaw ~= "" then moodRaw else "Calm"
	local evacAnimAttr = tostring(anim.model:GetAttribute("EvacGestureAnimId") or "")
	local parentUrgentAttr = anim.model:GetAttribute("ParentUrgentEvac") == true
		or evacAnimAttr == ANIM_PARENT_URGENT_EVAC_GESTURE
	local protectingChild = anim.model:GetAttribute("ProtectingNearbyChild") == true
	local shelterCalmRest = anim.model:GetAttribute("ShelterCalmRest") == true
	local isReliefCheer = (mood == "ShelterCheer") or (evacAnimAttr == ANIM_CITIZEN_SHELTER_RELIEF_CHEER)

	-- Drive R15 Animator cloud tracks if this citizen model has a Humanoid/Animator
	local desiredCloudAnim = if isReliefCheer
		then ANIM_CITIZEN_SHELTER_RELIEF_CHEER
		elseif parentUrgentAttr then ANIM_PARENT_URGENT_EVAC_GESTURE
		else ""
	if desiredCloudAnim ~= anim.activeCloudAnimId then
		anim.activeCloudAnimId = desiredCloudAnim
		local pedHum = anim.model:FindFirstChildOfClass("Humanoid")
		local pedAnimator = if pedHum then pedHum:FindFirstChildOfClass("Animator") else nil
		if pedAnimator then
			for idKey, tr in pairs(anim.r15TrackById) do
				if idKey ~= desiredCloudAnim and tr.IsPlaying then
					pcall(function()
						tr:Stop(0.18)
					end)
				end
			end
			if desiredCloudAnim ~= "" then
				local tr = anim.r15TrackById[desiredCloudAnim]
				if not tr then
					local okLoad, loaded = pcall(function()
						local a = Instance.new("Animation")
						a.AnimationId = desiredCloudAnim
						local t = pedAnimator:LoadAnimation(a)
						a:Destroy()
						return t
					end)
					if okLoad and loaded then
						loaded.Priority = Enum.AnimationPriority.Action2
						loaded.Looped = true
						anim.r15TrackById[desiredCloudAnim] = loaded
						tr = loaded
					end
				end
				if tr and not tr.IsPlaying then
					pcall(function()
						tr:Play(0.18, 0.88, 0.94)
					end)
				end
			end
		end
	end

	local moodEase = math.min(1, dt * MOOD_BLEND_RATE)
	anim.cowerBlend += ((if mood == "Cower" then 1 else 0) - anim.cowerBlend) * moodEase
	anim.fleeBlend += ((if mood == "FleeSprint" then 1 else 0) - anim.fleeBlend) * moodEase
	anim.cheerBlend += ((if isReliefCheer then 1 else 0) - anim.cheerBlend) * moodEase
	anim.parentEvacBlend += ((if parentUrgentAttr and not isReliefCheer then 1 else 0) - anim.parentEvacBlend) * moodEase
	anim.shelterRestBlend += ((if shelterCalmRest and mood == "Calm" then 1 else 0) - anim.shelterRestBlend) * moodEase

	local cowerW = anim.cowerBlend
	local fleeW = anim.fleeBlend
	local cheerW = anim.cheerBlend
	local parentW = anim.parentEvacBlend
	local restW = anim.shelterRestBlend

	-- Real horizontal displacement & cornering yaw rate of the server-moved root
	local pos = root.Position
	local speed = 0
	local yawRate = 0
	if anim.lastPos then
		local moved = pos - anim.lastPos
		local flatVec = Vector3.new(moved.X, 0, moved.Z)
		local flatMoved = flatVec.Magnitude
		-- Ignore large respawn/recycle teleports across city blocks
		if flatMoved < 28 then
			speed = flatMoved / math.max(dt, 1 / 240)
			if flatMoved > 0.035 then
				local curDir = flatVec / flatMoved
				local prevDir = anim.lastMoveDirXZ
				if prevDir then
					local crossY = prevDir.X * curDir.Z - prevDir.Z * curDir.X
					local dotXZ = math.clamp(prevDir.X * curDir.X + prevDir.Z * curDir.Z, -1, 1)
					yawRate = math.atan2(crossY, dotXZ) / math.max(dt, 0.016)
				end
				anim.lastMoveDirXZ = curDir
			end
		else
			anim.lastMoveDirXZ = nil
		end
	end
	anim.lastPos = pos

	local movingThreshold = if mood == "FleeSprint" then 0.65 else MOVING_SPEED
	local moving = (speed > movingThreshold) and (mood ~= "Cower") and (mood ~= "ShelterCheer")
	local targetBlend = if moving then 1 else 0
	anim.blend += (targetBlend - anim.blend) * math.min(1, dt * BLEND_RATE)

	-- Natural panic-turn banking & upper-torso lead twist when rounding corners or dodging threats
	local speedBankFactor = math.clamp(speed / 15.0, 0.25, 1.15) * anim.blend * (1.0 - cowerW)
	local bankGain = (0.11 + 0.19 * fleeW) * speedBankFactor
	local targetBankRoll = math.clamp(-yawRate * bankGain, -PANIC_MAX_BANK_ROLL, PANIC_MAX_BANK_ROLL)
	local targetTurnYaw = math.clamp(-yawRate * 0.075 * speedBankFactor, -PANIC_MAX_TURN_YAW, PANIC_MAX_TURN_YAW)
	local turnEase = math.min(1, dt * (7.5 + 4.5 * fleeW))
	anim.turnBankRoll += (targetBankRoll - anim.turnBankRoll) * turnEase
	anim.turnTorsoYaw += (targetTurnYaw - anim.turnTorsoYaw) * turnEase

	-- Natural panic stumble-and-recovery arc for fleeing citizens (stroller parents keep steady grip)
	local stumbleEnvelope = 0.0
	local stumbleCatchOsc = 0.0
	if not anim.hasStroller and fleeW > 0.48 and moving and cowerW < 0.2 then
		if anim.stumbleTimer > 0 then
			anim.stumbleTimer = math.max(0, anim.stumbleTimer - dt)
			local u = 1.0 - (anim.stumbleTimer / STUMBLE_DURATION) -- 0 -> 1 across stumble recovery
			-- Sharp initial trip dip (0..0.34), followed by quick athletic catch-step recovery (0.34..1.0)
			if u < 0.34 then
				local k = u / 0.34
				stumbleEnvelope = k * (2.0 - k)
			else
				local k = (1.0 - u) / 0.66
				stumbleEnvelope = k * k * (3.0 - 2.0 * k)
			end
			stumbleCatchOsc = math.sin(u * math.pi * 2.5) * stumbleEnvelope
		else
			-- Sharp panic turns accelerate stumble likelihood naturally
			local turnStress = if math.abs(yawRate) > 2.3 then 2.8 else 1.0
			anim.stumbleCooldown -= dt * turnStress
			if anim.stumbleCooldown <= 0 then
				anim.stumbleTimer = STUMBLE_DURATION
				anim.stumbleCooldown = 7.2 + ((anim.seedPhase * 3.7 + clock * 1.9) % 6.4)
			end
		end
	elseif anim.stumbleTimer > 0 then
		anim.stumbleTimer = math.max(0, anim.stumbleTimer - dt * 2.2)
	end

	-- Advance gait phase (1.85x urgent run cadence during "FleeSprint", brief rapid catch-step during stumble)
	local cadenceMult = 1.0 + (FLEE_CADENCE_MULT - 1.0) * fleeW + 0.38 * stumbleEnvelope
	if anim.blend > 0.01 then
		anim.phase = (anim.phase + dt * WALK_PHASE_RATE * cadenceMult) % (math.pi * 200)
	end

	local s = anim.scale
	local sinPhase = math.sin(anim.phase)
	local cosPhase = math.cos(anim.phase)
	local absSinPhase = math.abs(sinPhase)

	-- Effective locomotion amplitude (28 deg calm -> 46 deg urgent sprint pump)
	local activeSwingAmp = SWING_AMPLITUDE + (FLEE_SWING_AMPLITUDE - SWING_AMPLITUDE) * fleeW
	local walkActivity = anim.blend * math.clamp(1.0 - cowerW - cheerW * 0.85, 0, 1)
	local swing = sinPhase * activeSwingAmp * walkActivity

	-- Tremble signal for "Cower" & wave signal for "ShelterCheer"
	local tremble = math.sin(clock * 28.0 + anim.seedPhase) * 0.04
	local cheerPhase = clock * 6.2 + anim.seedPhase
	local cheerWave = math.sin(cheerPhase) * math.rad(24)

	-- 1. TORSO KINEMATICS: vertical stride bounce (0.11), counter-rotation (5 deg),
	--    FleeSprint forward lean + panic-turn bank + stumble-recovery dip, Cower crouch, ShelterCheer bounce
	local torsoWeld = anim.torsoWeld
	local fleeLeanPitch = math.rad(-14) * fleeW * math.max(0.45, anim.blend)
	local stumblePitch = math.rad(-13.5) * stumbleEnvelope
	local cowerLeanPitch = (math.rad(-22) + tremble * 0.35) * cowerW
	local totalForwardPitch = fleeLeanPitch + stumblePitch + cowerLeanPitch

	if torsoWeld and torsoWeld.Parent then
		local restT = restOf(torsoWeld)
		local strideBounceY = absSinPhase * (STRIDE_BOUNCE_AMP + 0.05 * fleeW) * walkActivity
		local cheerBounceY = math.abs(math.sin(cheerPhase)) * 0.19 * cheerW
		local idleBreathY = math.sin(clock * 2.1 + anim.seedPhase) * 0.014 * (1.0 - walkActivity) * (1.0 - cowerW)
		local cowerDropY = -0.15 * s * cowerW
		local stumbleDropY = -0.14 * s * stumbleEnvelope

		local counterRotYaw = sinPhase * (TORSO_COUNTER_ROT_AMP + math.rad(3.5) * fleeW) * walkActivity
			+ anim.turnTorsoYaw
			+ stumbleCatchOsc * math.rad(7)
			+ tremble * 0.45 * cowerW
		local swayRoll = cosPhase * math.rad(1.5) * walkActivity
			+ anim.turnBankRoll
			+ stumbleCatchOsc * math.rad(8.5)
			+ math.sin(cheerPhase * 0.5) * math.rad(4.5) * cheerW

		local jitterX = tremble * 0.42 * cowerW
		local jitterZ = math.cos(clock * 31.0 + anim.seedPhase) * 0.016 * cowerW
		local hipY = -1.40 * s

		-- Pivot forward leans & panic turn banking around the hip socket so feet stay grounded over the sidewalk
		torsoWeld.C0 = restT
			* CFrame.new(jitterX, hipY + strideBounceY + cheerBounceY + idleBreathY + cowerDropY + stumbleDropY, jitterZ)
			* CFrame.Angles(totalForwardPitch, counterRotYaw, swayRoll)
			* CFrame.new(0, -hipY, 0)
	end

	-- 2. ARMS: calm swing / stroller grip <-> FleeSprint 46 deg pump + stumble balance flare <-> Cower shield <-> ShelterCheer wave
	local baseLeftArmPitch = if anim.hasStroller then STROLLER_ARM_PITCH else (swing + math.rad(26) * stumbleEnvelope + stumbleCatchOsc * math.rad(18))
	local baseRightArmPitch = if anim.hasStroller then STROLLER_ARM_PITCH else (-swing + math.rad(32) * stumbleEnvelope - stumbleCatchOsc * math.rad(18))
	local baseLeftArmRoll = if anim.hasStroller
		then 0
		else (-math.rad(2.5) * (1.0 + fleeW) - math.rad(21) * stumbleEnvelope + math.min(0, anim.turnBankRoll) * 0.35)
	local baseRightArmRoll = if anim.hasStroller
		then 0
		else (math.rad(2.5) * (1.0 + fleeW) + math.rad(21) * stumbleEnvelope + math.max(0, anim.turnBankRoll) * 0.35)

	-- In FleeSprint even stroller pushers pump arms urgently if fleeing without stroller, else push leaning forward
	if anim.hasStroller and fleeW > 0.1 then
		baseLeftArmPitch = STROLLER_ARM_PITCH + math.rad(8) * fleeW
		baseRightArmPitch = STROLLER_ARM_PITCH + math.rad(8) * fleeW
	end

	local leftArmPitch = baseLeftArmPitch * (1.0 - cowerW - cheerW)
		+ (math.rad(138) + tremble * 0.75) * cowerW
		+ (math.rad(145) + cheerWave * 0.32) * cheerW
	local rightArmPitch = baseRightArmPitch * (1.0 - cowerW - cheerW)
		+ (math.rad(138) - tremble * 0.75) * cowerW
		+ (math.rad(145) - cheerWave * 0.32) * cheerW

	-- Cower: CFrame.Angles(math.rad(138), 0, math.rad(+-18)) converging hands overhead to shield the head!
	-- ShelterCheer (CitizenShelterReliefCheer): relieved dual-arm celebration wave + grateful clap cycle facing defenders!
	local cheerClapCycle = math.sin(cheerPhase * 1.35)
	local leftArmRoll = baseLeftArmRoll * (1.0 - cowerW - cheerW)
		+ (math.rad(18) + tremble * 0.50) * cowerW
		+ (math.rad(-14) + cheerWave + math.max(0, cheerClapCycle) * math.rad(10)) * cheerW
	local rightArmRoll = baseRightArmRoll * (1.0 - cowerW - cheerW)
		+ (math.rad(-18) - tremble * 0.50) * cowerW
		+ (math.rad(14) + cheerWave - math.max(0, cheerClapCycle) * math.rad(10)) * cheerW

	-- Wave 18 ParentUrgentEvacGesture: urgent forward/overhead "THIS WAY TO SHELTER!" beckoning wave on right arm
	-- plus protective escorting reach on left arm when evacuating near children or alien alerts!
	if parentW > 0.01 then
		local beckonPhase = clock * 8.2 + anim.seedPhase
		local urgentPointPitch = math.rad(116) + math.sin(beckonPhase) * math.rad(22)
		local urgentPointRoll = math.rad(-16) + math.cos(beckonPhase) * math.rad(14)
		local blendRight = math.clamp(parentW * (0.72 + 0.28 * fleeW), 0, 0.92)
		rightArmPitch = rightArmPitch * (1.0 - blendRight) + urgentPointPitch * blendRight
		rightArmRoll = rightArmRoll * (1.0 - blendRight) + urgentPointRoll * blendRight

		if protectingChild then
			local shieldLeftPitch = math.rad(62) + math.sin(beckonPhase * 0.5) * math.rad(10)
			local shieldLeftRoll = -math.rad(24)
			local blendLeft = math.clamp(parentW * 0.78, 0, 0.85)
			leftArmPitch = leftArmPitch * (1.0 - blendLeft) + shieldLeftPitch * blendLeft
			leftArmRoll = leftArmRoll * (1.0 - blendLeft) + shieldLeftRoll * blendLeft
		end
	end

	-- Calm shelter rest exhale posture after CitizenShelterReliefCheer completes
	if restW > 0.01 then
		local exhale = math.sin(clock * 2.2 + anim.seedPhase)
		leftArmPitch = leftArmPitch * (1.0 - restW * 0.55) + (math.rad(10) + exhale * math.rad(4)) * (restW * 0.55)
		rightArmPitch = rightArmPitch * (1.0 - restW * 0.55) + (math.rad(12) - exhale * math.rad(4)) * (restW * 0.55)
	end

	posePedLimb(anim, 1, leftArmPitch, 0, leftArmRoll)
	posePedLimb(anim, 2, rightArmPitch, 0, rightArmRoll)

	-- 3. LEGS: counter-compensate hip forward lean & turn bank so feet stay planted, plus stride/sprint swing or braced crouch
	local legLeanComp = -(fleeLeanPitch + stumblePitch * 0.75)
	local leftLegPitch = (-swing + legLeanComp) * (1.0 - cowerW) + math.rad(34) * cowerW
	local rightLegPitch = (swing + legLeanComp) * (1.0 - cowerW) + math.rad(16) * cowerW
	local leftLegRoll = -math.rad(3.5) * cowerW - anim.turnBankRoll * 0.30
	local rightLegRoll = math.rad(3.5) * cowerW - anim.turnBankRoll * 0.30

	posePedLimb(anim, 3, leftLegPitch, 0, leftLegRoll)
	posePedLimb(anim, 4, rightLegPitch, 0, rightLegRoll)

	-- 4. HEAD: curiosity tracking inside near LOD, FleeSprint panicked shoulder-glances, Cower tuck, Cheer lift
	local headWeld = anim.headWeld
	if headWeld and headWeld.Parent then
		local calmTargetYaw = 0
		local calmTargetPitch = 0
		if not isMidLod then
			local toFocus = focus - pos
			local flatDist = Vector3.new(toFocus.X, 0, toFocus.Z).Magnitude
			if flatDist <= HEAD_TURN_RADIUS and flatDist > 0.25 then
				local localDir = root.CFrame:VectorToObjectSpace(toFocus)
				calmTargetYaw = math.clamp(math.atan2(-localDir.X, -localDir.Z), -HEAD_MAX_YAW, HEAD_MAX_YAW)
				calmTargetPitch = math.clamp(math.atan2(localDir.Y, math.max(flatDist, 1.0)) * 0.55, -HEAD_MAX_PITCH, HEAD_MAX_PITCH)
			else
				-- Gentle living-city curiosity glance toward shopfronts while strolling
				calmTargetYaw = math.sin(clock * 0.82 + anim.seedPhase * 2.1) * math.rad(11) * walkActivity
			end
		end

		-- Periodic panicked head-glances over their shoulder during "FleeSprint" (sin(clock * 3.4) * rad(52))
		local panicGlanceYaw = math.sin(clock * 3.4 + anim.seedPhase) * math.rad(52) * (1.0 - stumbleEnvelope * 0.65)
			+ anim.turnTorsoYaw * 0.65
		local cowerHeadPitch = math.rad(-20) + tremble * 0.55
		local cheerHeadPitch = math.rad(10) + math.sin(cheerPhase) * math.rad(4)
		local cheerHeadYaw = math.sin(cheerPhase * 0.5) * math.rad(14)

		local goalYaw = calmTargetYaw * math.clamp(1.0 - fleeW - cowerW - cheerW, 0, 1)
			+ panicGlanceYaw * fleeW
			+ (tremble * 0.85) * cowerW
			+ cheerHeadYaw * cheerW
		local goalPitch = calmTargetPitch * math.clamp(1.0 - fleeW - cowerW - cheerW, 0, 1)
			+ (math.rad(6) + math.rad(9) * stumbleEnvelope) * fleeW
			+ cowerHeadPitch * cowerW
			+ cheerHeadPitch * cheerW

		local headRate = HEAD_TURN_RATE + 5.5 * fleeW + 4.0 * cowerW
		local headAlpha = math.min(1, dt * headRate)
		anim.headYaw += (goalYaw - anim.headYaw) * headAlpha
		anim.headPitch += (goalPitch - anim.headPitch) * headAlpha
		headWeld.C0 = restOf(headWeld) * CFrame.Angles(anim.headPitch, anim.headYaw, 0)
	end
end

-- Forget destroyed pedestrians
CollectionService:GetInstanceRemovedSignal("NPCPedestrian"):Connect(function(inst: Instance)
	if inst:IsA("Model") then
		byModel[inst] = nil
	end
end)

--------------------------------------------------------------------------------
-- SECTION 2: WAVE 13 + WAVE 15 60 FPS ALIEN, UFO, BIOSPIDER & MOTHERSHIP ANIMATOR
--   1. UFO_ScoutSaucer smooth aero pitch/roll banking, 6.2 -> 12.5 rad/s plasma turbine
--      spin-up during "Windup" / attack runs & 60 FPS underdamped harmonic hit-recoil spring.
--   2. BioSpider 6-leg alternating-tripod gait, -0.65 stud predatory crouch-coil + femur flare
--      on PounceWindup / "Windup", curb/turn pitch & roll banking, rapid mandible snap & death curl.
--   3. R15 Alien 90-stud predatory head/waist tracking, speed forward lean & turn banking,
--      AttackState ("Idle"|"Windup"|"Strike"|"SpitWindup"|"SlamWindup"|"Roar") telegraphs,
--      0.18s twin 3D crescent claw-slash trails, SpitWindup 1.5 -> 3.6 carapace/core light pulse,
--      frame-0 bullet-hit flinch, and GoliathBrute / OverlordTitanBoss ~1.85 Hz footstep dust +
--      <65 stud MonsterStompTremorClock / MonsterStompTremorAmp camera tremors!
--   4. Sky Workspace.LeoCityAlienMothership dreadnought outer ring, counter-rotating void halo,
--      5 descending beam pulse rings & 3 escort UFOs in 3D figure-8 patrol orbits.
--------------------------------------------------------------------------------

local ALIEN_ANIM_RADIUS = 340
local ALIEN_ANIM_RADIUS_SQ = ALIEN_ANIM_RADIUS * ALIEN_ANIM_RADIUS

-- Task 1: UFO dynamics constants
local UFO_TURBINE_BASE_RATE = 6.2 -- rad/s base counter-rotating turbine spin
local UFO_TURBINE_ATTACK_RATE = 12.5 -- rad/s engine plasma ring spin-up during "Windup" / attack runs
local UFO_SPRING_STIFFNESS = 50.0
local UFO_SPRING_DAMPING = 8.0
local UFO_MAX_WOBBLE = math.rad(36)
local UFO_MAX_AERO_PITCH = math.rad(20)
local UFO_MAX_AERO_BANK = math.rad(25)

-- Task 2: BioSpider 8-leg alternating-tetrapod stance-and-swing IK gait & threat display constants
local SPIDER_SWEEP_AMP = math.rad(27)
local SPIDER_LIFT_AMP = math.rad(35)
local SPIDER_KNEE_FLEX_AMP = math.rad(41)
local SPIDER_STANCE_DUTY = 0.60 -- 60% grounded backward push stance, 40% parabolic swing arc
local SPIDER_THREAT_FRONT_LIFT = math.rad(68) -- front 2 legs (1 & 2) reared high on AttackState == "Telegraph"
local SPIDER_THREAT_FRONT_SWEEP = math.rad(34)
local SPIDER_THREAT_FRONT_KNEE = math.rad(28)
local SPIDER_COIL_CROUCH_Y = -0.65 -- -0.65 stud body crouch during PounceWindup / "Windup"
local SPIDER_COIL_FEMUR_LIFT = math.rad(44)
local SPIDER_COIL_TIBIA_FLEX = -math.rad(54)
local SPIDER_CURL_DURATION = 0.25
local SPIDER_CURL_FEMUR_LIFT = math.rad(62)
local SPIDER_CURL_TIBIA_FLEX = -math.rad(88)

-- Task 3: R15 predatory lead-tracking, 1.8 Hz ribcage heave, segmented tail whip & stomp tremor constants
local R15_TRACK_RADIUS = 110
local R15_TRACK_RADIUS_SQ = R15_TRACK_RADIUS * R15_TRACK_RADIUS
local R15_MAX_HEAD_YAW = math.rad(48)
local R15_MAX_HEAD_PITCH = math.rad(22)
local R15_WAIST_YAW_RATIO = 0.44
local R15_BREATH_HZ = 1.80 -- 1.8 Hz rhythmic biomechanical ribcage breathing heave
local R15_BREATH_OMEGA = R15_BREATH_HZ * math.pi * 2.0
local TAIL_SCORPION_ARCH_RAD = math.rad(48) -- +48 deg overhead scorpion strike curl
local TAIL_SCORPION_SNAP_RAD = -math.rad(32) -- fast downward forward scorpion whip snap
local R15_FLINCH_DURATION = 0.20
local STOMP_CADENCE_HZ = 1.85 -- ~1.85 Hz heavy brute / titan footstep cadence while moving
local STOMP_TREMOR_MAX_DIST = 65.0 -- studs proximity radius for MonsterStompTremorAmp
local SLASH_TRAIL_DURATION = 0.18 -- 0.18s fast fade for twin 3D crescent claw-slash trails

-- Task 4: Sky Mothership & 3 Escort UFOs constants
local MOTHERSHIP_OUTER_RING_RATE = 0.22 -- rad/s
local MOTHERSHIP_VOID_HALO_RATE = -0.38 -- rad/s
local MOTHERSHIP_BEAM_TOP_Y = 232.0
local MOTHERSHIP_BEAM_BOT_Y = 18.0
local MOTHERSHIP_BEAM_PULSE_RATE = 0.22 -- cycles/s along shaft
local MOTHERSHIP_ESCORT_CENTER = Vector3.new(0, 238, -290)

--------------------------------------------------------------------------------
-- Client-Local Transient Monster VFX Container & Stepper (0 collision/query/shadow)
--------------------------------------------------------------------------------
local existingMonsterFxFolder = Workspace:FindFirstChild("WODClientMonsterFX")
if existingMonsterFxFolder then
	existingMonsterFxFolder:Destroy()
end
local monsterFxFolder = Instance.new("Folder")
monsterFxFolder.Name = "WODClientMonsterFX"
monsterFxFolder.Parent = Workspace

type TransientMonsterFX = {
	kind: string, -- "SlashSegment" | "ClawSheen" | "GroundSwirl" | "StompDust"
	part: BasePart,
	age: number,
	duration: number,
	startCF: CFrame,
	velocity: Vector3,
	spinRate: number,
	startSize: Vector3,
	endSize: Vector3,
	startTrans: number,
	followPart: BasePart?,
	followOffset: Vector3,
}

local MAX_TRANSIENT_MONSTER_FX = 72
local activeMonsterFX: { TransientMonsterFX } = {}

local function makeTransientFxPart(
	name: string,
	shape: Enum.PartType,
	material: Enum.Material,
	color: Color3,
	size: Vector3,
	cf: CFrame,
	transparency: number
): Part
	-- Enforce strict cap so dense swarms never accumulate unbounded FX instances
	if #activeMonsterFX >= MAX_TRANSIENT_MONSTER_FX then
		local oldest = table.remove(activeMonsterFX, 1)
		if oldest and oldest.part and oldest.part.Parent then
			oldest.part:Destroy()
		end
	end

	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Material = material
	p.Color = color
	p.Size = size
	p.CFrame = cf
	p.Transparency = transparency
	p.Reflectance = 0
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.Parent = monsterFxFolder
	return p
end

local function spawnTwinCrescentClawSlashTrails(
	rootCF: CFrame,
	leftOriginPart: BasePart?,
	rightOriginPart: BasePart?,
	rigScale: number,
	glowColor: Color3
)
	local s = math.clamp(rigScale, 0.75, 2.8)
	local hotSlashColor = glowColor:Lerp(Color3.fromRGB(245, 252, 255), 0.38)
	local forward = rootCF.LookVector
	local up = rootCF.UpVector
	local right = rootCF.RightVector

	for sideIdx = 1, 2 do
		local sideSign = if sideIdx == 1 then -1 else 1
		local handPart = if sideIdx == 1 then leftOriginPart else rightOriginPart
		local anchorPos = if handPart and handPart.Parent
			then (handPart.Position + forward * (0.85 * s))
			else (rootCF.Position + right * (sideSign * 1.35 * s) + up * (0.55 * s) + forward * (1.75 * s))

		-- Diagonal 3D slash plane (+34 deg for left claw, -34 deg for right claw)
		local slashPlaneCF = CFrame.lookAt(anchorPos, anchorPos + forward, up)
			* CFrame.Angles(0, math.rad(-sideSign * 10), math.rad(-sideSign * 34))

		local arcRadius = 1.95 * s
		-- 3 curved wedge chords forming a crisp 3D crescent blade trail (0.18s fast fade)
		for seg = -1, 1 do
			local theta = seg * math.rad(29)
			local segLocalPos = Vector3.new(
				math.sin(theta) * arcRadius * 0.82,
				0,
				-(math.cos(theta) * arcRadius - arcRadius * 0.55)
			)
			local segCF = slashPlaneCF
				* CFrame.new(segLocalPos)
				* CFrame.Angles(0, -theta, 0)
			local chordLen = (if seg == 0 then 1.55 else 1.25) * s
			local bladeWidth = (if seg == 0 then 0.52 else 0.34) * s
			local startSz = Vector3.new(chordLen, 0.11 * s, bladeWidth)
			local endSz = Vector3.new(chordLen * 1.24, 0.03 * s, bladeWidth * 0.35)
			local partCol = if seg == 0 then hotSlashColor else glowColor

			local segPart = makeTransientFxPart(
				"AlienClawCrescentArc",
				Enum.PartType.Wedge,
				Enum.Material.Neon,
				partCol,
				startSz,
				segCF,
				0.06
			)
			table.insert(activeMonsterFX, {
				kind = "SlashSegment",
				part = segPart,
				age = 0,
				duration = SLASH_TRAIL_DURATION,
				startCF = segCF,
				velocity = (forward * (14.5 * s)) + (right * (-sideSign * 3.2 * s)) - (up * (2.4 * s)),
				spinRate = 0,
				startSize = startSz,
				endSize = endSz,
				startTrans = 0.06,
				followPart = nil,
				followOffset = Vector3.zero,
			})
		end
	end
end

local function spawnWindupClawSheenAndSwirl(
	rootCF: CFrame,
	groundY: number,
	leftOriginPart: BasePart?,
	rightOriginPart: BasePart?,
	rigScale: number,
	glowColor: Color3,
	isSlamOrHeavy: boolean
)
	local s = math.clamp(rigScale, 0.75, 2.8)
	local sheenCol = glowColor:Lerp(Color3.fromRGB(240, 250, 255), 0.32)

	-- Glowing claw-charge sheen spheres tracking the monster's hands / ClawGauntletBlades
	for sideIdx = 1, 2 do
		local sideSign = if sideIdx == 1 then -1 else 1
		local handPart = if sideIdx == 1 then leftOriginPart else rightOriginPart
		local fallbackOff = Vector3.new(sideSign * 1.55 * s, 0.85 * s, -0.75 * s)
		local initPos = if handPart and handPart.Parent
			then handPart.Position
			else (rootCF * CFrame.new(fallbackOff)).Position
		local startSz = Vector3.new(0.45 * s, 0.45 * s, 1.05 * s)
		local endSz = Vector3.new(0.95 * s, 0.95 * s, 1.85 * s)
		local initCF = if handPart and handPart.Parent then handPart.CFrame else (CFrame.new(initPos) * rootCF.Rotation)

		local sheen = makeTransientFxPart(
			"AlienClawChargeSheen",
			Enum.PartType.Ball,
			Enum.Material.Neon,
			sheenCol,
			startSz,
			initCF,
			0.22
		)
		table.insert(activeMonsterFX, {
			kind = "ClawSheen",
			part = sheen,
			age = 0,
			duration = 0.30,
			startCF = initCF,
			velocity = Vector3.zero,
			spinRate = sideSign * 9.0,
			startSize = startSz,
			endSize = endSz,
			startTrans = 0.22,
			followPart = handPart,
			followOffset = Vector3.zero,
		})
	end

	-- Ground dust / charge swirl under the coiled predator
	local swirlY = groundY + 0.08
	local swirlCF = CFrame.new(rootCF.Position.X, swirlY, rootCF.Position.Z) * CFrame.Angles(0, 0, math.rad(90))
	local startDiam = (if isSlamOrHeavy then 2.8 else 1.9) * s
	local endDiam = (if isSlamOrHeavy then 7.6 else 4.8) * s
	local swirlCol = if isSlamOrHeavy
		then glowColor:Lerp(Color3.fromRGB(162, 168, 178), 0.52)
		else Color3.fromRGB(154, 160, 170)

	local swirl = makeTransientFxPart(
		"AlienWindupGroundSwirl",
		Enum.PartType.Cylinder,
		Enum.Material.SmoothPlastic,
		swirlCol,
		Vector3.new(0.14, startDiam, startDiam),
		swirlCF,
		0.38
	)
	table.insert(activeMonsterFX, {
		kind = "GroundSwirl",
		part = swirl,
		age = 0,
		duration = 0.34,
		startCF = swirlCF,
		velocity = Vector3.new(0, 0.35, 0),
		spinRate = 7.5,
		startSize = Vector3.new(0.14, startDiam, startDiam),
		endSize = Vector3.new(0.05, endDiam, endDiam),
		startTrans = 0.38,
		followPart = nil,
		followOffset = Vector3.zero,
	})
end

local function spawnHeavyFootstepDustRing(footGroundPos: Vector3, rigScale: number, isTitanBoss: boolean)
	local s = math.clamp(rigScale, 0.9, 3.0)
	local ringCF = CFrame.new(footGroundPos.X, footGroundPos.Y + 0.07, footGroundPos.Z)
		* CFrame.Angles(0, 0, math.rad(90))
	local startDiam = (if isTitanBoss then 2.6 else 1.9) * s
	local endDiam = (if isTitanBoss then 8.4 else 6.0) * s

	local ring = makeTransientFxPart(
		"MonsterStompDustRing",
		Enum.PartType.Cylinder,
		Enum.Material.SmoothPlastic,
		Color3.fromRGB(150, 156, 166),
		Vector3.new(0.18 * s, startDiam, startDiam),
		ringCF,
		0.34
	)
	table.insert(activeMonsterFX, {
		kind = "StompDust",
		part = ring,
		age = 0,
		duration = 0.42,
		startCF = ringCF,
		velocity = Vector3.new(0, 0.42, 0),
		spinRate = 0,
		startSize = Vector3.new(0.18 * s, startDiam, startDiam),
		endSize = Vector3.new(0.05 * s, endDiam, endDiam),
		startTrans = 0.34,
		followPart = nil,
		followOffset = Vector3.zero,
	})
end

local function stepTransientMonsterFX(dt: number)
	for i = #activeMonsterFX, 1, -1 do
		local fx = activeMonsterFX[i]
		fx.age += dt
		local part = fx.part
		if not part or not part.Parent or fx.age >= fx.duration then
			if part and part.Parent then
				part:Destroy()
			end
			local n = #activeMonsterFX
			activeMonsterFX[i] = activeMonsterFX[n]
			activeMonsterFX[n] = nil
			continue
		end

		local u = math.clamp(fx.age / fx.duration, 0, 1)
		local easeOut = 1.0 - (1.0 - u) * (1.0 - u)

		part.Size = fx.startSize:Lerp(fx.endSize, easeOut)
		part.Transparency = fx.startTrans + (1.0 - fx.startTrans) * (u * u)

		if fx.followPart and fx.followPart.Parent then
			part.CFrame = fx.followPart.CFrame
				* CFrame.new(fx.followOffset)
				* CFrame.Angles(0, 0, fx.age * fx.spinRate)
		else
			local movedPos = fx.startCF.Position + fx.velocity * fx.age
			if fx.spinRate ~= 0 then
				part.CFrame = CFrame.new(movedPos) * CFrame.Angles(0, fx.age * fx.spinRate, 0) * fx.startCF.Rotation
			else
				part.CFrame = CFrame.new(movedPos) * fx.startCF.Rotation
			end
		end
	end
end

local function emitMonsterStompTremor(monsterPos: Vector3, playerPos: Vector3, baseMaxAmp: number, now: number)
	local dist = (monsterPos - playerPos).Magnitude
	if dist >= STOMP_TREMOR_MAX_DIST then
		return
	end
	local t = math.clamp(1.0 - dist / STOMP_TREMOR_MAX_DIST, 0, 1)
	-- Smooth Hermite distance curve: zero edge discontinuity at 65 studs, heavy weight up close
	local smoothFalloff = t * t * (3.0 - 2.0 * t)
	local amp = math.clamp(baseMaxAmp * smoothFalloff, 0.025, 0.44)
	-- Write Amp before Clock so GetAttributeChangedSignal("MonsterStompTremorClock") reads fresh Amp
	localPlayer:SetAttribute("MonsterStompTremorAmp", amp)
	localPlayer:SetAttribute("MonsterStompTremorClock", now)
end

--------------------------------------------------------------------------------
-- Alien Rig Types & State Tables
--------------------------------------------------------------------------------
type SpiderLegSpec = {
	legIndex: number,
	suffix: string,
	sideSign: number,
	cycleOffset: number, -- [0, 1): Group A (1, 4, 5, 8) @ ~0.0, Group B (2, 3, 6, 7) @ ~0.5
	pairIndex: number,
}

-- 8-Legged Alternating-Tetrapod Foot-Planting IK Arachnid Gait:
--   Group A = legs 1, 4, 5, 8 (L1, R2, L3, R4) @ cycle 0.00 (+ subtle organic metachronal ripple)
--   Group B = legs 2, 3, 6, 7 (R1, L2, R3, L4) @ cycle 0.50 (+ subtle organic metachronal ripple)
--   Compatible with SpiderHip1..8 / SpiderKnee1..8 (Motor6D/Weld) AND SpiderFemurWeld_L1..R4 / SpiderTibiaWeld_L1..R4!
local SPIDER_LEG_SPECS: { SpiderLegSpec } = {
	{ legIndex = 1, suffix = "L1", sideSign = -1, cycleOffset = 0.000, pairIndex = 1 }, -- Group A (Front-Left)
	{ legIndex = 2, suffix = "R1", sideSign = 1, cycleOffset = 0.500, pairIndex = 1 }, -- Group B (Front-Right)
	{ legIndex = 3, suffix = "L2", sideSign = -1, cycleOffset = 0.528, pairIndex = 2 }, -- Group B
	{ legIndex = 4, suffix = "R2", sideSign = 1, cycleOffset = 0.028, pairIndex = 2 }, -- Group A
	{ legIndex = 5, suffix = "L3", sideSign = -1, cycleOffset = 0.974, pairIndex = 3 }, -- Group A
	{ legIndex = 6, suffix = "R3", sideSign = 1, cycleOffset = 0.474, pairIndex = 3 }, -- Group B
	{ legIndex = 7, suffix = "L4", sideSign = -1, cycleOffset = 0.536, pairIndex = 4 }, -- Group B
	{ legIndex = 8, suffix = "R4", sideSign = 1, cycleOffset = 0.036, pairIndex = 4 }, -- Group A
}

type SpiderLegBinding = {
	legIndex: number,
	femurWeld: JointInstance?,
	tibiaWeld: JointInstance?,
	sideSign: number,
	cycleOffset: number,
	pairIndex: number,
	liftAxisInRoot: Vector3,
	tibiaLiftAxis: Vector3,
	curSweep: number,
	curLift: number,
	curKnee: number,
}

type MotorProceduralSlot = {
	motor: Motor6D,
	baseC0: CFrame,
	baseTransform: CFrame,
	lastWritten: CFrame,
	delta: CFrame,
}

type AlienAnimEntry = {
	model: Model,
	kind: string, -- "Unbound" | "None" | "UFO" | "BioSpider" | "R15" | "FallbackWalker"
	archetype: string,
	rigScale: number,
	glowColor: Color3,
	root: BasePart?,
	ancestryConn: RBXScriptConnection?,
	tagRemoved: boolean,
	inRange: boolean,
	bindRetries: number,
	nextBindAt: number,
	seenHitClock: number,
	lastKnownHP: number,
	prevAttackState: string,
	lastSlashFxAt: number,
	lastWindupFxAt: number,

	-- Shared displacement & 60-FPS C++ AssemblyLinearVelocity kinematics (zero client root PivotTo!)
	lastPos: Vector3?,
	velXZ: Vector3,
	velY: number,
	accelXZ: Vector3,
	lastLookXZ: Vector3?,
	smoothedYawRate: number,
	seenHitAt: number,
	lastHumanoidHealth: number,

	-- Task 1: UFO_ScoutSaucer
	turbineWeld: Weld?,
	hullWeld: Weld?,
	cockpitWeld: Weld?,
	tractorBeamWeld: Weld?,
	tractorCoreWeld: Weld?,
	tractorRingWeld: Weld?,
	tractorDiscWeld: Weld?,
	hullBasePos: Vector3,
	turbineInheritsHull: boolean,
	saucerSpinAngle: number,
	hullDriftAngle: number,
	hoverPhase: number,
	aeroPitch: number,
	aeroRoll: number,
	ufoAttackSpinBlend: number,
	ufoBeamVisualBlend: number,
	wobblePitch: number,
	wobbleRoll: number,
	wobblePitchVel: number,
	wobbleRollVel: number,

	-- Task 2: BioSpider / Alien_ArachnidStalkerMesh
	spiderLegs: { SpiderLegBinding },
	spiderBodyWeld: Weld?,
	spiderBodyBasePos: Vector3,
	spiderHitPitch: number,
	spiderHitRoll: number,
	spiderHitPitchVel: number,
	spiderHitRollVel: number,
	spiderSlopePitch: number,
	spiderTurnBank: number,
	spiderBreathPhase: number,
	crouchCoilBlend: number,
	threatRearBlend: number,
	mandibleL: JointInstance?,
	mandibleR: JointInstance?,
	gaitPhase: number,
	gaitCycle: number,
	moveScale: number,
	curlBlend: number,
	pounceBlend: number,
	curMandibleYaw: number,
	disabledConstraints: { WeldConstraint },

	-- Task 3: R15 / Walker Alien, Segmented Tail Whip, Lead-Tracking, 1.8 Hz Breathing & Stomps
	humanoid: Humanoid?,
	animator: Animator?,
	stalkTrack: AnimationTrack?,
	feralLeapTrack: AnimationTrack?,
	torso: BasePart?,
	headPart: BasePart?,
	leftClawPart: BasePart?,
	rightClawPart: BasePart?,
	leftFootPart: BasePart?,
	rightFootPart: BasePart?,
	fallbackTorsoWeld: Weld?,
	fallbackHeadWeld: Weld?,
	waistSlot: MotorProceduralSlot?,
	neckSlot: MotorProceduralSlot?,
	leftShoulderSlot: MotorProceduralSlot?,
	rightShoulderSlot: MotorProceduralSlot?,
	leftElbowSlot: MotorProceduralSlot?,
	rightElbowSlot: MotorProceduralSlot?,
	leftHipSlot: MotorProceduralSlot?,
	rightHipSlot: MotorProceduralSlot?,
	leftKneeSlot: MotorProceduralSlot?,
	rightKneeSlot: MotorProceduralSlot?,
	walkerMandibleL: JointInstance?,
	walkerMandibleR: JointInstance?,
	curWalkerMandibleYaw: number,
	walkerStrideCycle: number,
	tailPrimaryJoint: JointInstance?,
	tailSegmentJoints: { JointInstance },
	tailUpArchSign: number,
	tailWavePhase: number,
	tailCounterYaw: number,
	tailCounterRoll: number,
	tailArchRad: number,
	tailSnapAge: number,
	tailSnapActive: boolean,
	tailSnapFromPreCoil: boolean,
	tailPrevAttackState: string,
	tailNextScanAt: number,
	coreLights: { PointLight },
	coreLightBase: { number },
	spitterGlowParts: { BasePart },
	spitterPartBaseColor: { Color3 },
	spitPulseActive: boolean,
	headYaw: number,
	headPitch: number,
	waistYaw: number,
	waistPitch: number,
	r15SpeedLean: number,
	r15TurnBank: number,
	windupBlend: number,
	slamWindupBlend: number,
	strikeBlend: number,
	spitWindupBlend: number,
	roarBlend: number,
	stompPhase: number,
	stompFootSide: number,
	breathPhase: number,
	flinchTimer: number,
	flinchLocalVec: Vector3,
	hasProceduralPose: boolean,
}

-- Weak-keyed rest C0 cache so destroyed/ragdolled alien joints (Weld or Motor6D) never retain unparented instances
local alienRestC0: { [JointInstance]: CFrame } = setmetatable({}, { __mode = "k" }) :: any

local function alienRestOf(joint: JointInstance): CFrame
	local c = alienRestC0[joint]
	if not c then
		c = joint.C0
		alienRestC0[joint] = c
	end
	return c
end

local alienList: { AlienAnimEntry } = {}
local alienByModel: { [Model]: AlienAnimEntry } = {}
local alienSeedCounter = 0

local function findDescendantWeld(parent: Instance, weldName: string): Weld?
	local inst = parent:FindFirstChild(weldName, true)
	if inst and inst:IsA("Weld") then
		return inst
	end
	return nil
end

local function findDescendantJoint6D(parent: Instance, jointName: string): JointInstance?
	local inst = parent:FindFirstChild(jointName, true)
	if inst and (inst:IsA("Motor6D") or inst:IsA("Weld")) then
		return inst
	end
	return nil
end

local function findChildJoint6DOnPart(model: Model, partNames: { string }): JointInstance?
	for _, pName in ipairs(partNames) do
		local p = model:FindFirstChild(pName, true)
		if p and p:IsA("BasePart") then
			local m6d = p:FindFirstChildOfClass("Motor6D")
			if m6d then
				return m6d
			end
			local w = p:FindFirstChildOfClass("Weld")
			if w then
				return w
			end
		end
	end
	return nil
end

local function findFirstWeldNamed(parent: Instance, names: { string }): Weld?
	for _, nm in ipairs(names) do
		local w = findDescendantWeld(parent, nm)
		if w then
			return w
		end
	end
	return nil
end

local function findChildWeldOnPart(model: Model, partNames: { string }): Weld?
	for _, pName in ipairs(partNames) do
		local p = model:FindFirstChild(pName, true)
		if p and p:IsA("BasePart") then
			local w = p:FindFirstChildOfClass("Weld")
			if w then
				return w
			end
		end
	end
	return nil
end

local function findMotor6D(model: Model, partName: string, motorName: string): Motor6D?
	local part = model:FindFirstChild(partName)
	if part then
		local m = part:FindFirstChild(motorName)
		if m and m:IsA("Motor6D") then
			return m
		end
	end
	local fallback = model:FindFirstChild(motorName, true)
	if fallback and fallback:IsA("Motor6D") then
		return fallback
	end
	return nil
end

local function makeMotorSlot(motor: Motor6D): MotorProceduralSlot
	local cur = motor.Transform
	return {
		motor = motor,
		baseC0 = motor.C0,
		baseTransform = cur,
		lastWritten = cur,
		delta = CFrame.identity,
	}
end

local function cframesNearEqual(a: CFrame, b: CFrame): boolean
	local dp = a.Position - b.Position
	if (dp.X * dp.X + dp.Y * dp.Y + dp.Z * dp.Z) > 1e-6 then
		return false
	end
	return a.RightVector:Dot(b.RightVector) > 0.999995
		and a.UpVector:Dot(b.UpVector) > 0.999995
end

local function applySlotTransform(slot: MotorProceduralSlot?, refreshBaseFromAnimator: boolean)
	if not slot then
		return
	end
	local motor = slot.motor
	if not motor.Parent then
		return
	end
	if refreshBaseFromAnimator then
		local cur = motor.Transform
		if not cframesNearEqual(cur, slot.lastWritten) then
			slot.baseTransform = cur
		end
	end
	local composed = slot.baseTransform * slot.delta
	motor.Transform = composed
	slot.lastWritten = composed
end

local function restoreEntryCoreLights(entry: AlienAnimEntry)
	if not entry.spitPulseActive then
		return
	end
	entry.spitPulseActive = false
	for idx, light in ipairs(entry.coreLights) do
		if light and light.Parent then
			light.Brightness = entry.coreLightBase[idx] or 1.5
		end
	end
	for idx, gPart in ipairs(entry.spitterGlowParts) do
		if gPart and gPart.Parent then
			local baseCol = entry.spitterPartBaseColor[idx]
			if baseCol then
				gPart.Color = baseCol
			end
		end
	end
end

local function resetR15ProceduralTransforms(entry: AlienAnimEntry)
	restoreEntryCoreLights(entry)
	if entry.stalkTrack and entry.stalkTrack.IsPlaying then
		pcall(function()
			entry.stalkTrack:Stop(0.15)
		end)
	end
	if entry.feralLeapTrack and entry.feralLeapTrack.IsPlaying then
		pcall(function()
			entry.feralLeapTrack:Stop(0.12)
		end)
	end
	if entry.tailPrimaryJoint and entry.tailPrimaryJoint.Parent then
		entry.tailPrimaryJoint.C0 = alienRestOf(entry.tailPrimaryJoint)
	end
	for _, segJ in ipairs(entry.tailSegmentJoints) do
		if segJ and segJ.Parent then
			segJ.C0 = alienRestOf(segJ)
		end
	end
	if entry.fallbackTorsoWeld and entry.fallbackTorsoWeld.Parent then
		entry.fallbackTorsoWeld.C0 = alienRestOf(entry.fallbackTorsoWeld)
	end
	if entry.fallbackHeadWeld and entry.fallbackHeadWeld.Parent then
		entry.fallbackHeadWeld.C0 = alienRestOf(entry.fallbackHeadWeld)
	end
	if entry.walkerMandibleL and entry.walkerMandibleL.Parent then
		entry.walkerMandibleL.C0 = alienRestOf(entry.walkerMandibleL)
	end
	if entry.walkerMandibleR and entry.walkerMandibleR.Parent then
		entry.walkerMandibleR.C0 = alienRestOf(entry.walkerMandibleR)
	end
	if not entry.hasProceduralPose then
		return
	end
	entry.hasProceduralPose = false
	local slots = {
		entry.waistSlot,
		entry.neckSlot,
		entry.leftShoulderSlot,
		entry.rightShoulderSlot,
		entry.leftElbowSlot,
		entry.rightElbowSlot,
		entry.leftHipSlot,
		entry.rightHipSlot,
		entry.leftKneeSlot,
		entry.rightKneeSlot,
	}
	for _, slot in ipairs(slots) do
		if slot then
			slot.delta = CFrame.identity
			if slot.motor.Parent then
				local cur = slot.motor.Transform
				if cframesNearEqual(cur, slot.lastWritten) then
					slot.motor.Transform = slot.baseTransform
				end
				slot.lastWritten = slot.motor.Transform
			end
		end
	end
end

local function destroyAlienEntry(model: Model)
	local entry = alienByModel[model]
	if not entry then
		return
	end
	alienByModel[model] = nil

	if entry.ancestryConn then
		entry.ancestryConn:Disconnect()
		entry.ancestryConn = nil
	end

	-- Swap-remove from active array in O(1)
	for i = #alienList, 1, -1 do
		if alienList[i] == entry then
			local n = #alienList
			alienList[i] = alienList[n]
			alienList[n] = nil
			break
		end
	end

	local keepRagdollPose = (model:GetAttribute("AlienRagdolled") == true)
		or (model:GetAttribute("Destroyed") == true)
	for i, wc in ipairs(entry.disabledConstraints) do
		if not keepRagdollPose and wc and wc.Parent then
			wc.Enabled = true
		end
		entry.disabledConstraints[i] = nil :: any
	end
	table.clear(entry.disabledConstraints)

	-- Explicitly clear all Instance references so GC / SceneAnalysisService sees 0 lingering refs
	if entry.stalkTrack then
		pcall(function()
			entry.stalkTrack:Stop(0)
		end)
		entry.stalkTrack = nil
	end
	if entry.feralLeapTrack then
		pcall(function()
			entry.feralLeapTrack:Stop(0)
		end)
		entry.feralLeapTrack = nil
	end
	entry.root = nil
	entry.humanoid = nil
	entry.animator = nil
	entry.turbineWeld = nil
	entry.hullWeld = nil
	entry.cockpitWeld = nil
	entry.tractorBeamWeld = nil
	entry.tractorCoreWeld = nil
	entry.tractorRingWeld = nil
	entry.tractorDiscWeld = nil
	table.clear(entry.spiderLegs)
	entry.spiderBodyWeld = nil
	entry.mandibleL = nil
	entry.mandibleR = nil
	entry.torso = nil
	entry.headPart = nil
	entry.leftClawPart = nil
	entry.rightClawPart = nil
	entry.leftFootPart = nil
	entry.rightFootPart = nil
	entry.fallbackTorsoWeld = nil
	entry.fallbackHeadWeld = nil
	entry.waistSlot = nil
	entry.neckSlot = nil
	entry.leftShoulderSlot = nil
	entry.rightShoulderSlot = nil
	entry.leftElbowSlot = nil
	entry.rightElbowSlot = nil
	entry.leftHipSlot = nil
	entry.rightHipSlot = nil
	entry.leftKneeSlot = nil
	entry.rightKneeSlot = nil
	entry.walkerMandibleL = nil
	entry.walkerMandibleR = nil
	entry.tailPrimaryJoint = nil
	table.clear(entry.tailSegmentJoints)
	table.clear(entry.coreLights)
	table.clear(entry.coreLightBase)
	table.clear(entry.spitterGlowParts)
	table.clear(entry.spitterPartBaseColor)
end

local function resolveAlienRoot(model: Model): BasePart?
	local pp = model.PrimaryPart
	if pp then
		return pp
	end
	for _, name in ipairs({
		"HumanoidRootPart",
		"SaucerRoot",
		"GunshipRoot",
		"BioSpiderRoot",
		"ArachnidRoot",
		"PatrolRoot",
		"AlienFallbackRoot",
		"UpperTorso",
		"Torso",
	}) do
		local ch = model:FindFirstChild(name)
		if ch and ch:IsA("BasePart") then
			return ch
		end
	end
	return model:FindFirstChildWhichIsA("BasePart")
end

local function ensureAnimatablePartWeld(
	root: BasePart,
	part: BasePart,
	weldName: string,
	entry: AlienAnimEntry
): Weld?
	if part == root then
		return nil
	end
	local existingWeld = part:FindFirstChildOfClass("Weld")
	if existingWeld and (existingWeld.Part1 == part or existingWeld.Part0 == part) then
		alienRestOf(existingWeld)
		return existingWeld
	end
	for _, ch in ipairs(root:GetChildren()) do
		if ch:IsA("Weld") and (ch.Part1 == part or ch.Part0 == part) then
			alienRestOf(ch)
			return ch
		end
	end

	-- Wrap any WeldConstraint connecting root <-> part into a 60 FPS animatable client Weld
	local matchedConstraint = false
	for _, d in ipairs(entry.model:GetDescendants()) do
		if d:IsA("WeldConstraint") and d.Enabled then
			if (d.Part0 == root and d.Part1 == part) or (d.Part0 == part and d.Part1 == root) then
				d.Enabled = false
				table.insert(entry.disabledConstraints, d)
				matchedConstraint = true
			end
		end
	end
	if not matchedConstraint and part.Anchored then
		return nil
	end

	local localCF = root.CFrame:ToObjectSpace(part.CFrame)
	part.Anchored = false
	part.Massless = true
	local created = Instance.new("Weld")
	created.Name = weldName
	created.Part0 = root
	created.Part1 = part
	created.C0 = localCF
	created.C1 = CFrame.identity
	created.Parent = part
	alienRestOf(created)
	return created
end

local function findSpiderBodyPart(model: Model, root: BasePart): BasePart?
	for _, partName in ipairs({
		"Alien_ArachnidStalkerMesh",
		"AlienArachnidStalkerMesh",
		"ArachnidStalkerMesh",
		"AlienBioSpiderMesh",
		"Alien_BioSpider",
		"BioSpiderMesh",
		"FallbackSpiderCarapace",
	}) do
		local found = model:FindFirstChild(partName, true)
		if found and found:IsA("BasePart") and found ~= root then
			return found
		end
	end
	for _, ch in ipairs(model:GetChildren()) do
		if ch:IsA("MeshPart") and ch ~= root then
			return ch
		end
	end
	return nil
end

local function isBioSpiderAlienModel(model: Model): boolean
	local arch = tostring(model:GetAttribute("AlienArchetype") or "")
	local patrolKind = tostring(model:GetAttribute("PatrolBotKind") or "")
	local species = tostring(model:GetAttribute("AlienSpecies") or "")
	if
		arch == "BioSpider"
		or arch == "ArachnidStalker"
		or patrolKind == "BioSpider"
		or patrolKind == "ArachnidStalker"
		or species == "BioSpider"
		or species == "ArachnidStalker"
	then
		return true
	end
	if
		model:FindFirstChild("BioSpiderRoot") ~= nil
		or model:FindFirstChild("ArachnidRoot") ~= nil
		or model:FindFirstChild("Alien_ArachnidStalkerMesh", true) ~= nil
		or model:FindFirstChild("AlienArachnidStalkerMesh", true) ~= nil
		or model:FindFirstChild("AlienBioSpiderMesh", true) ~= nil
		or model:FindFirstChild("Alien_BioSpider", true) ~= nil
	then
		return true
	end
	if string.find(model.Name, "BioSpider", 1, true) ~= nil or string.find(model.Name, "Arachnid", 1, true) ~= nil then
		return true
	end
	return false
end

local function isSaucerAlienModel(model: Model): boolean
	local arch = tostring(model:GetAttribute("AlienArchetype") or "")
	local patrolKind = tostring(model:GetAttribute("PatrolBotKind") or "")
	local species = tostring(model:GetAttribute("AlienSpecies") or "")
	if
		arch == "ScoutSaucer"
		or arch == "TacticalGunship"
		or arch == "Gunship"
		or patrolKind == "ScoutSaucer"
		or patrolKind == "TacticalGunship"
		or species == "ScoutSaucer"
		or species == "TacticalGunship"
	then
		return true
	end
	if
		model:FindFirstChild("UFORotatingTurbineRing", true) ~= nil
		or model:FindFirstChild("SaucerRoot") ~= nil
		or model:FindFirstChild("GunshipRoot") ~= nil
		or model:FindFirstChild("UFO_TacticalGunship", true) ~= nil
		or model:FindFirstChild("UFOTacticalGunshipMesh", true) ~= nil
		or model:FindFirstChild("UFOScoutSaucerMesh", true) ~= nil
		or model:FindFirstChild("UFO_ScoutSaucer", true) ~= nil
		or model:FindFirstChild("UFOTractorBeam") ~= nil
	then
		return true
	end
	return false
end

local function resolveMonsterGlowAndAccessories(entry: AlienAnimEntry, root: BasePart)
	local model = entry.model
	entry.archetype = tostring(model:GetAttribute("AlienArchetype") or model:GetAttribute("PatrolBotKind") or "")

	table.clear(entry.coreLights)
	table.clear(entry.coreLightBase)
	table.clear(entry.spitterGlowParts)
	table.clear(entry.spitterPartBaseColor)

	local detectedColor: Color3? = nil
	local leftClaw: BasePart? = nil
	local rightClaw: BasePart? = nil

	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("PointLight") then
			table.insert(entry.coreLights, desc)
			table.insert(entry.coreLightBase, desc.Brightness)
			if not detectedColor then
				detectedColor = desc.Color
			end
		elseif desc:IsA("Highlight") and not detectedColor then
			detectedColor = desc.OutlineColor
		elseif desc:IsA("BasePart") then
			local nm = desc.Name
			if string.find(nm, "Alien_ClawGauntletBlade", 1, true) ~= nil or string.find(nm, "ClawGauntlet", 1, true) ~= nil then
				local localX = root.CFrame:PointToObjectSpace(desc.Position).X
				if string.find(nm, "_L", 1, true) ~= nil or string.find(nm, "Left", 1, true) ~= nil or (localX < -0.05 and not leftClaw) then
					leftClaw = desc
				else
					rightClaw = desc
				end
			elseif
				nm == "Alien_VenomSpitterCarapace"
				or string.find(nm, "VenomSpitterCarapace", 1, true) ~= nil
				or nm == "ChestReactorCore"
				or nm == "AlienChestReactorCore"
				or nm == "AlienSternumBioCore"
				or string.find(nm, "AlienBioCoreRib_", 1, true) ~= nil
				or string.find(nm, "SpiderAbdomenGlowSeam_", 1, true) ~= nil
				or nm == "UFOUnderbellyContainmentRing"
				or nm == "UnderbellyCore"
				or nm == "AlienVenomSacCore_L"
				or nm == "AlienVenomSacCore_R"
				or nm == "AlienVenomSac_L"
				or nm == "AlienVenomSac_R"
				or nm == "AlienMandibleGland_L"
				or nm == "AlienMandibleGland_R"
				or nm == "SaucerUnderEmitter"
			then
				table.insert(entry.spitterGlowParts, desc)
				table.insert(entry.spitterPartBaseColor, desc.Color)
				if not detectedColor and desc.Material == Enum.Material.Neon then
					detectedColor = desc.Color
				end
			end
		end
	end

	if not leftClaw then
		local lh = model:FindFirstChild("LeftHand") or model:FindFirstChild("LeftLowerArm")
		if lh and lh:IsA("BasePart") then
			leftClaw = lh
		end
	end
	if not rightClaw then
		local rh = model:FindFirstChild("RightHand") or model:FindFirstChild("RightLowerArm")
		if rh and rh:IsA("BasePart") then
			rightClaw = rh
		end
	end
	entry.leftClawPart = leftClaw
	entry.rightClawPart = rightClaw

	local lf = model:FindFirstChild("LeftFoot") or model:FindFirstChild("LeftLowerLeg")
	local rf = model:FindFirstChild("RightFoot") or model:FindFirstChild("RightLowerLeg")
	entry.leftFootPart = if lf and lf:IsA("BasePart") then lf else nil
	entry.rightFootPart = if rf and rf:IsA("BasePart") then rf else nil

	if detectedColor then
		entry.glowColor = detectedColor
	elseif entry.archetype == "AcidSpitter" then
		entry.glowColor = Color3.fromRGB(145, 255, 72)
	elseif entry.archetype == "OverlordTitanBoss" or model:GetAttribute("IsMissionBoss") == true then
		entry.glowColor = Color3.fromRGB(255, 72, 118)
	elseif entry.archetype == "CyberMech" then
		entry.glowColor = Color3.fromRGB(68, 226, 255)
	elseif entry.archetype == "GoliathBrute" then
		entry.glowColor = Color3.fromRGB(255, 118, 54)
	else
		entry.glowColor = Color3.fromRGB(72, 232, 255)
	end

	local ut = model:FindFirstChild("UpperTorso", true)
	if ut and ut:IsA("BasePart") then
		entry.rigScale = math.clamp(ut.Size.Y / 1.6, 0.75, 3.0)
	elseif model:GetAttribute("IsMissionBoss") == true or entry.archetype == "OverlordTitanBoss" then
		entry.rigScale = 1.95
	elseif entry.archetype == "GoliathBrute" or entry.archetype == "CyberMech" then
		entry.rigScale = 1.55
	else
		entry.rigScale = math.clamp(root.Size.Y / 3.8, 0.80, 2.50)
	end
end

local function bindAlienTailWhipJoints(entry: AlienAnimEntry)
	local model = entry.model
	local primaryTail: JointInstance? = nil
	local lowerTorso = model:FindFirstChild("LowerTorso", true)
	if lowerTorso then
		local ltJoint = lowerTorso:FindFirstChild("AlienTailWhipWeld")
		if ltJoint and (ltJoint:IsA("Motor6D") or ltJoint:IsA("Weld")) then
			primaryTail = ltJoint
		end
	end
	if not primaryTail then
		primaryTail = findDescendantJoint6D(model, "AlienTailWhipWeld")
	end
	if not primaryTail then
		return
	end

	local restT = alienRestOf(primaryTail)
	entry.tailPrimaryJoint = primaryTail

	-- Auto-detect rest tail extension axis in Part0 (LowerTorso) space so +48 deg ALWAYS arches UPWARD overhead
	local tailCenterInParent = (restT * primaryTail.C1:Inverse()).Position - restT.Position
	-- In Roblox Part0 space (+X right, +Y up, -Z forward, +Z backward):
	-- Rotating (0, 0, +Z) around +X by -theta yields y' = +Z * sin(theta) > 0 (arches up overhead!)
	entry.tailUpArchSign = if tailCenterInParent.Z < -0.05 then 1.0 else -1.0

	-- Discover any chained child tail segments for multi-joint traveling S-curve cascade
	table.clear(entry.tailSegmentJoints)
	local curTipPart = primaryTail.Part1
	local visited: { [Instance]: boolean } = { [primaryTail] = true }
	for _ = 1, 5 do
		if not curTipPart then
			break
		end
		local nextSeg: JointInstance? = nil
		for _, desc in ipairs(model:GetDescendants()) do
			if (desc:IsA("Motor6D") or desc:IsA("Weld")) and not visited[desc] then
				if desc.Part0 == curTipPart and desc.Part1 ~= nil and desc.Part1 ~= entry.root then
					nextSeg = desc
					break
				end
			end
		end
		if not nextSeg then
			break
		end
		visited[nextSeg] = true
		alienRestOf(nextSeg)
		table.insert(entry.tailSegmentJoints, nextSeg)
		curTipPart = nextSeg.Part1
	end
end

local function stepAlienTailWhip(
	entry: AlienAnimEntry,
	dt: number,
	speedXZ: number,
	attackState: string,
	now: number
)
	if not entry.tailPrimaryJoint or not entry.tailPrimaryJoint.Parent then
		if now >= entry.tailNextScanAt then
			entry.tailNextScanAt = now + 0.45
			bindAlienTailWhipJoints(entry)
		end
		if not entry.tailPrimaryJoint or not entry.tailPrimaryJoint.Parent then
			return
		end
	end

	-- 1. Traveling S-curve sinusoidal sway proportional to horizontal ground speed
	local speedNorm = math.clamp(speedXZ / 18.0, 0.0, 1.30)
	local waveOmega = 3.1 + speedNorm * 7.8
	entry.tailWavePhase = (entry.tailWavePhase + dt * waveOmega) % (math.pi * 200)

	-- 2. Counter-banking opposite angular yaw velocity
	local goalCounterYaw = math.clamp(-entry.smoothedYawRate * 0.24, -math.rad(32), math.rad(32))
	local goalCounterRoll = math.clamp(-entry.smoothedYawRate * 0.11, -math.rad(15), math.rad(15))
	local counterEase = math.min(1, dt * 11.5)
	entry.tailCounterYaw += (goalCounterYaw - entry.tailCounterYaw) * counterEase
	entry.tailCounterRoll += (goalCounterRoll - entry.tailCounterRoll) * counterEase

	-- 3. Overhead scorpion strike curl (+48 deg pitch arch followed by fast downward snap)
	--    on AttackState == "Telegraph" | "Lunge" | "Attack" (and compatible with "Windup" | "SlamWindup" | "Strike")
	local isTelegraphCoil = (attackState == "Telegraph")
		or (attackState == "Windup")
		or (attackState == "SlamWindup")
	local isStrikeSnapState = (attackState == "Lunge")
		or (attackState == "Attack")
		or (attackState == "Strike")
	local wasStrikeSnapState = (entry.tailPrevAttackState == "Lunge")
		or (entry.tailPrevAttackState == "Attack")
		or (entry.tailPrevAttackState == "Strike")

	if isStrikeSnapState and not wasStrikeSnapState then
		entry.tailSnapActive = true
		entry.tailSnapAge = 0
		entry.tailSnapFromPreCoil = (entry.tailArchRad >= math.rad(26))
	elseif not isStrikeSnapState and not isTelegraphCoil and not entry.tailSnapActive then
		entry.tailArchRad += (0 - entry.tailArchRad) * math.min(1, dt * 9.5)
	end
	entry.tailPrevAttackState = attackState

	local strikeSwaySuppress = 0.0
	if entry.tailSnapActive then
		entry.tailSnapAge += dt
		strikeSwaySuppress = 0.85
		if entry.tailSnapFromPreCoil then
			-- Already coiled overhead (+48 deg) from Telegraph -> blisteringly fast downward scorpion whip snap!
			local snapDur = 0.15
			local recoverDur = 0.24
			if entry.tailSnapAge <= snapDur then
				local u = math.clamp(entry.tailSnapAge / snapDur, 0, 1)
				local fastSnap = 1.0 - (1.0 - u) * (1.0 - u)
				entry.tailArchRad = TAIL_SCORPION_ARCH_RAD
					+ (TAIL_SCORPION_SNAP_RAD - TAIL_SCORPION_ARCH_RAD) * fastSnap
			elseif entry.tailSnapAge <= (snapDur + recoverDur) then
				local u = math.clamp((entry.tailSnapAge - snapDur) / recoverDur, 0, 1)
				local smoothRec = u * u * (3.0 - 2.0 * u)
				entry.tailArchRad = TAIL_SCORPION_SNAP_RAD * (1.0 - smoothRec)
			else
				entry.tailSnapActive = false
			end
		else
			-- Direct Lunge/Attack without prior Telegraph: 0.10s rapid +48 deg overhead curl -> 0.15s fast downward snap!
			local coilDur = 0.10
			local snapDur = 0.15
			local recoverDur = 0.22
			if entry.tailSnapAge <= coilDur then
				local u = math.clamp(entry.tailSnapAge / coilDur, 0, 1)
				local easeOut = 1.0 - (1.0 - u) * (1.0 - u)
				entry.tailArchRad = TAIL_SCORPION_ARCH_RAD * easeOut
			elseif entry.tailSnapAge <= (coilDur + snapDur) then
				local u = math.clamp((entry.tailSnapAge - coilDur) / snapDur, 0, 1)
				local fastSnap = u * u * (3.0 - 2.0 * u)
				entry.tailArchRad = TAIL_SCORPION_ARCH_RAD
					+ (TAIL_SCORPION_SNAP_RAD - TAIL_SCORPION_ARCH_RAD) * fastSnap
			elseif entry.tailSnapAge <= (coilDur + snapDur + recoverDur) then
				local u = math.clamp((entry.tailSnapAge - coilDur - snapDur) / recoverDur, 0, 1)
				local smoothRec = u * u * (3.0 - 2.0 * u)
				entry.tailArchRad = TAIL_SCORPION_SNAP_RAD * (1.0 - smoothRec)
			else
				entry.tailSnapActive = false
			end
		end
	elseif isTelegraphCoil then
		-- Menacing +48 deg overhead scorpion arch + subtle high-tension predatory quiver
		local quiver = math.sin(now * 31.0) * math.rad(2.4)
		local goalArch = TAIL_SCORPION_ARCH_RAD + quiver
		entry.tailArchRad += (goalArch - entry.tailArchRad) * math.min(1, dt * 15.0)
		strikeSwaySuppress = 0.78
	end

	local swayKeep = 1.0 - strikeSwaySuppress
	local yawAmp = (math.rad(6.5) + speedNorm * math.rad(20.5)) * swayKeep
	local rollAmp = (math.rad(3.8) + speedNorm * math.rad(9.5)) * swayKeep
	local undulatePitchAmp = (math.rad(3.2) + speedNorm * math.rad(6.2)) * swayKeep

	local primaryJoint = entry.tailPrimaryJoint
	if primaryJoint and primaryJoint.Parent then
		local rest0 = alienRestOf(primaryJoint)
		local baseYaw = math.sin(entry.tailWavePhase) * yawAmp + entry.tailCounterYaw * swayKeep
		local baseRoll = math.cos(entry.tailWavePhase - 0.85) * rollAmp + entry.tailCounterRoll * swayKeep
		local basePitch = entry.tailUpArchSign
			* (entry.tailArchRad + math.sin(entry.tailWavePhase * 2.0 - 0.55) * undulatePitchAmp)
		primaryJoint.C0 = CFrame.new(rest0.Position)
			* CFrame.Angles(basePitch, baseYaw, baseRoll)
			* rest0.Rotation
	end

	-- Cascade traveling S-wave + scorpion curl across any chained child tail segments
	for segIdx, segJoint in ipairs(entry.tailSegmentJoints) do
		if segJoint and segJoint.Parent then
			local restS = alienRestOf(segJoint)
			local lagPhase = entry.tailWavePhase - segIdx * 1.05
			local whipGain = 1.0 + segIdx * 0.22
			local segYaw = math.sin(lagPhase) * yawAmp * whipGain + entry.tailCounterYaw * 0.45 * swayKeep
			local segRoll = math.cos(lagPhase - 0.85) * rollAmp * whipGain
			local segPitch = entry.tailUpArchSign
				* (entry.tailArchRad * (0.58 + segIdx * 0.14) + math.sin(lagPhase * 2.0 - 0.55) * undulatePitchAmp * whipGain)
			segJoint.C0 = CFrame.new(restS.Position)
				* CFrame.Angles(segPitch, segYaw, segRoll)
				* restS.Rotation
		end
	end
end

local function tryBindAlienRig(entry: AlienAnimEntry, now: number)
	local model = entry.model
	local root = resolveAlienRoot(model)
	entry.root = root
	if not root then
		entry.bindRetries += 1
		entry.nextBindAt = now + 0.20
		if entry.bindRetries >= 15 then
			entry.kind = "None"
		end
		return
	end

	resolveMonsterGlowAndAccessories(entry, root)
	bindAlienTailWhipJoints(entry)

	-- 1. Check BioSpider 8-Legged / 6-Legged Rig:
	--    Supports Wave 18 SpiderHip1..8 / SpiderKnee1..8 (Motor6D or Weld)
	--    AND SpiderFemurWeld_L1..R4 / SpiderTibiaWeld_L1..R4!
	local function resolveSpiderHipJoint(spec: SpiderLegSpec): JointInstance?
		local idxStr = tostring(spec.legIndex)
		for _, jName in ipairs({
			"SpiderHip" .. idxStr,
			"SpiderHip_" .. idxStr,
			"SpiderFemurWeld_" .. spec.suffix,
			"SpiderHip_" .. spec.suffix,
		}) do
			local named = findDescendantJoint6D(model, jName)
			if named then
				return named
			end
		end
		local childJ = findChildJoint6DOnPart(model, {
			"SpiderHipPart" .. idxStr,
			"SpiderLeg" .. idxStr,
			"SpiderUpperLeg" .. idxStr,
			"SpiderFemur_" .. spec.suffix,
		})
		if childJ then
			return childJ
		end
		for _, pName in ipairs({ "SpiderLeg" .. idxStr, "SpiderUpperLeg" .. idxStr, "SpiderFemur_" .. spec.suffix }) do
			local segPart = model:FindFirstChild(pName, true)
			if segPart and segPart:IsA("BasePart") and segPart ~= root then
				-- Skip 0.1-stud invisible assembly markers on sculpted single-mesh spiders
				if segPart.Transparency < 0.98 or segPart.Size.Magnitude > 0.35 then
					return ensureAnimatablePartWeld(root, segPart, "SpiderHip" .. idxStr, entry)
				end
			end
		end
		return nil
	end

	local function resolveSpiderKneeJoint(spec: SpiderLegSpec): JointInstance?
		local idxStr = tostring(spec.legIndex)
		for _, jName in ipairs({
			"SpiderKnee" .. idxStr,
			"SpiderKnee_" .. idxStr,
			"SpiderTibiaWeld_" .. spec.suffix,
			"SpiderKnee_" .. spec.suffix,
		}) do
			local named = findDescendantJoint6D(model, jName)
			if named then
				return named
			end
		end
		local childJ = findChildJoint6DOnPart(model, {
			"SpiderKneePart" .. idxStr,
			"SpiderShin" .. idxStr,
			"SpiderLowerLeg" .. idxStr,
			"SpiderTibia_" .. spec.suffix,
		})
		if childJ then
			return childJ
		end
		return nil
	end

	local foundAnySpiderJoint = false
	for _, spec in ipairs(SPIDER_LEG_SPECS) do
		local idxStr = tostring(spec.legIndex)
		if
			findDescendantJoint6D(model, "SpiderHip" .. idxStr) ~= nil
			or findDescendantJoint6D(model, "SpiderKnee" .. idxStr) ~= nil
			or findDescendantJoint6D(model, "SpiderFemurWeld_" .. spec.suffix) ~= nil
			or findDescendantJoint6D(model, "SpiderTibiaWeld_" .. spec.suffix) ~= nil
			or findChildJoint6DOnPart(model, { "SpiderFemur_" .. spec.suffix, "SpiderLeg" .. idxStr }) ~= nil
		then
			foundAnySpiderJoint = true
			break
		end
	end

	if foundAnySpiderJoint then
		local has8thLeg = (findDescendantJoint6D(model, "SpiderHip8") ~= nil)
			or (model:FindFirstChild("SpiderFemur_L4", true) ~= nil)
			or (model:FindFirstChild("SpiderLeg8", true) ~= nil)
		local expectLegs = if has8thLeg then 8 else 6
		if entry.bindRetries < 6 then
			local fullCount = 0
			for _, spec in ipairs(SPIDER_LEG_SPECS) do
				local idxStr = tostring(spec.legIndex)
				if
					findDescendantJoint6D(model, "SpiderHip" .. idxStr) ~= nil
					or findDescendantJoint6D(model, "SpiderFemurWeld_" .. spec.suffix) ~= nil
					or findChildJoint6DOnPart(model, { "SpiderFemur_" .. spec.suffix, "SpiderLeg" .. idxStr }) ~= nil
				then
					fullCount += 1
				end
			end
			if fullCount < expectLegs then
				entry.bindRetries += 1
				entry.nextBindAt = now + 0.08
				return
			end
		end

		table.clear(entry.spiderLegs)
		for _, spec in ipairs(SPIDER_LEG_SPECS) do
			local fWeld = resolveSpiderHipJoint(spec)
			local tWeld = resolveSpiderKneeJoint(spec)
			if not fWeld and not tWeld then
				continue
			end

			local resolvedSideSign = spec.sideSign
			local outHoriz = Vector3.new(resolvedSideSign, 0, 0)
			if fWeld then
				local restF = alienRestOf(fWeld)
				if math.abs(restF.Position.X) > 0.06 then
					resolvedSideSign = if restF.Position.X < 0 then -1 else 1
					outHoriz = Vector3.new(resolvedSideSign, 0, 0)
				end
				local femurInParent = restF * fWeld.C1:Inverse()
				local deltaOut = femurInParent.Position - restF.Position
				local flatOut = Vector3.new(deltaOut.X, 0, deltaOut.Z)
				if flatOut.Magnitude > 0.05 then
					outHoriz = flatOut.Unit
					if math.abs(flatOut.X) > 0.04 then
						resolvedSideSign = if flatOut.X < 0 then -1 else 1
					end
				elseif math.abs(restF.Position.X) > 0.08 or math.abs(restF.Position.Z) > 0.08 then
					local socketHoriz = Vector3.new(restF.Position.X, 0, restF.Position.Z)
					if socketHoriz.X * resolvedSideSign > 0.02 then
						outHoriz = socketHoriz.Unit
					end
				end
			end

			local liftAxisRoot = outHoriz:Cross(Vector3.yAxis)
			if liftAxisRoot.Magnitude > 0.001 then
				liftAxisRoot = liftAxisRoot.Unit
			else
				liftAxisRoot = Vector3.new(0, 0, resolvedSideSign)
			end

			local tibiaLiftAxis = liftAxisRoot
			if tWeld then
				alienRestOf(tWeld)
				if fWeld and tWeld.Part0 == fWeld.Part1 then
					local femurInParent = alienRestOf(fWeld) * fWeld.C1:Inverse()
					local localAxis = femurInParent:VectorToObjectSpace(liftAxisRoot)
					if localAxis.Magnitude > 0.001 then
						tibiaLiftAxis = localAxis.Unit
					end
				end
			end

			table.insert(entry.spiderLegs, {
				legIndex = spec.legIndex,
				femurWeld = fWeld,
				tibiaWeld = tWeld,
				sideSign = resolvedSideSign,
				cycleOffset = spec.cycleOffset,
				pairIndex = spec.pairIndex,
				liftAxisInRoot = liftAxisRoot,
				tibiaLiftAxis = tibiaLiftAxis,
				curSweep = 0,
				curLift = 0,
				curKnee = 0,
			})
		end

		entry.mandibleL = findDescendantJoint6D(model, "SpiderMandibleWeld_L")
		entry.mandibleR = findDescendantJoint6D(model, "SpiderMandibleWeld_R")
		if entry.mandibleL then
			alienRestOf(entry.mandibleL)
		end
		if entry.mandibleR then
			alienRestOf(entry.mandibleR)
		end
		local bodyPart = findSpiderBodyPart(model, root)
		if bodyPart then
			local bWeld = ensureAnimatablePartWeld(root, bodyPart, "SpiderClientBodyWeld", entry)
			entry.spiderBodyWeld = bWeld
			if bWeld then
				entry.spiderBodyBasePos = alienRestOf(bWeld).Position
			end
		end
		entry.kind = "BioSpider"
		return
	end

	-- 1B. Single-Mesh BioSpider / Alien_ArachnidStalkerMesh
	if isBioSpiderAlienModel(model) then
		local bodyPart = findSpiderBodyPart(model, root)
		if not bodyPart and entry.bindRetries < 6 then
			entry.bindRetries += 1
			entry.nextBindAt = now + 0.08
			return
		end
		if bodyPart then
			local bWeld = ensureAnimatablePartWeld(root, bodyPart, "SpiderClientBodyWeld", entry)
			if bWeld then
				entry.spiderBodyWeld = bWeld
				entry.spiderBodyBasePos = alienRestOf(bWeld).Position
				entry.mandibleL = findDescendantWeld(model, "SpiderMandibleWeld_L")
				entry.mandibleR = findDescendantWeld(model, "SpiderMandibleWeld_R")
				if entry.mandibleL then
					alienRestOf(entry.mandibleL)
				end
				if entry.mandibleR then
					alienRestOf(entry.mandibleR)
				end
				entry.kind = "BioSpider"
				return
			end
		end
	end

	-- 2. Check UFO_TacticalGunship / UFO_ScoutSaucer Multi-Assembly Rig
	local turbineWeld = findFirstWeldNamed(model, {
		"UFORotatingTurbineWeld",
		"TurbineWeld",
		"UFOTurbineWeld",
	})
	if not turbineWeld then
		local ringPart = model:FindFirstChild("UFORotatingTurbineRing", true)
		if ringPart and ringPart:IsA("BasePart") then
			turbineWeld = ensureAnimatablePartWeld(root, ringPart, "UFORotatingTurbineWeld", entry)
		end
	end

	local isSaucer = (turbineWeld ~= nil) or isSaucerAlienModel(model)
	if isSaucer then
		local hullWeld = findFirstWeldNamed(model, {
			"HullTiltWeld",
			"BotMeshWeld",
			"UFOTacticalGunshipWeld",
			"UFOScoutSaucerWeld",
			"SaucerHullWeld",
			"UFOHullWeld",
		})
		if not hullWeld then
			local hullPartNames = {
				"UFO_TacticalGunship",
				"UFOTacticalGunshipMesh",
				"UFOScoutSaucerMesh",
				"UFO_ScoutSaucer",
				"FallbackSaucerHull",
			}
			hullWeld = findChildWeldOnPart(model, hullPartNames)
			if not hullWeld then
				for _, hName in ipairs(hullPartNames) do
					local hPart = model:FindFirstChild(hName, true)
					if hPart and hPart:IsA("BasePart") and hPart ~= root then
						hullWeld = ensureAnimatablePartWeld(root, hPart, "UFOClientHullWeld", entry)
						if hullWeld then
							break
						end
					end
				end
			end
		end
		local cockpitWeld = findFirstWeldNamed(model, {
			"UFOCockpitWeld",
			"SaucerCockpitWeld",
			"CockpitDomeWeld",
			"UFOCockpitDomeWeld",
			"FallbackSaucerDome_Weld",
		})
		if not cockpitWeld then
			cockpitWeld = findChildWeldOnPart(model, { "UFOCockpitDome", "SaucerCockpit", "FallbackSaucerDome" })
		end

		if turbineWeld or hullWeld or cockpitWeld then
			if turbineWeld then
				alienRestOf(turbineWeld)
			end
			if hullWeld then
				local initHullC0 = alienRestOf(hullWeld)
				entry.hullBasePos = Vector3.new(
					initHullC0.Position.X,
					math.clamp(initHullC0.Position.Y, -1.2, 1.8),
					initHullC0.Position.Z
				)
			end
			if cockpitWeld then
				alienRestOf(cockpitWeld)
			end

			local hullPart1 = if hullWeld then hullWeld.Part1 else nil
			entry.turbineWeld = turbineWeld
			entry.hullWeld = hullWeld
			entry.cockpitWeld = cockpitWeld
			entry.tractorBeamWeld = findDescendantWeld(model, "UFOTractorBeamWeld")
			entry.tractorCoreWeld = findDescendantWeld(model, "UFOTractorBeamCoreWeld")
			entry.tractorRingWeld = findDescendantWeld(model, "UFOTractorGroundRingWeld")
			entry.tractorDiscWeld = findDescendantWeld(model, "UFOTractorGroundDiscWeld")
			entry.turbineInheritsHull = (turbineWeld ~= nil and hullPart1 ~= nil and turbineWeld.Part0 == hullPart1)
			entry.kind = "UFO"
			return
		end
	end

	-- 3. Check R15 Humanoid Alien Rig (direct Humanoid OR nested AlienWalkerRig Humanoid)
	local directHum = model:FindFirstChildOfClass("Humanoid")
	local nestedWalker = model:FindFirstChild("AlienWalkerRig")
	local rigHost: Model = if directHum
		then model
		elseif nestedWalker and nestedWalker:IsA("Model") then nestedWalker
		else model
	local hum = directHum or rigHost:FindFirstChildOfClass("Humanoid")
	if hum then
		local waist = findMotor6D(rigHost, "UpperTorso", "Waist")
		local neck = findMotor6D(rigHost, "Head", "Neck")
		local lShoulder = findMotor6D(rigHost, "LeftUpperArm", "LeftShoulder")
		local rShoulder = findMotor6D(rigHost, "RightUpperArm", "RightShoulder")
		if (not waist or not neck or not lShoulder or not rShoulder) and entry.bindRetries < 6 then
			entry.bindRetries += 1
			entry.nextBindAt = now + 0.08
			return
		end
		if waist or neck then
			local lElbow = findMotor6D(rigHost, "LeftLowerArm", "LeftElbow")
			local rElbow = findMotor6D(rigHost, "RightLowerArm", "RightElbow")
			local lHip = findMotor6D(rigHost, "LeftUpperLeg", "LeftHip")
			local rHip = findMotor6D(rigHost, "RightUpperLeg", "RightHip")
			local lKnee = findMotor6D(rigHost, "LeftLowerLeg", "LeftKnee")
			local rKnee = findMotor6D(rigHost, "RightLowerLeg", "RightKnee")
			local upperTorso = rigHost:FindFirstChild("UpperTorso")
			local headPart = rigHost:FindFirstChild("Head")
			entry.humanoid = hum
			entry.lastHumanoidHealth = hum.Health
			entry.animator = hum:FindFirstChildOfClass("Animator")
			entry.torso = if upperTorso and upperTorso:IsA("BasePart") then upperTorso else root
			entry.headPart = if headPart and headPart:IsA("BasePart") then headPart else entry.torso
			entry.waistSlot = if waist then makeMotorSlot(waist) else nil
			entry.neckSlot = if neck then makeMotorSlot(neck) else nil
			entry.leftShoulderSlot = if lShoulder then makeMotorSlot(lShoulder) else nil
			entry.rightShoulderSlot = if rShoulder then makeMotorSlot(rShoulder) else nil
			entry.leftElbowSlot = if lElbow then makeMotorSlot(lElbow) else nil
			entry.rightElbowSlot = if rElbow then makeMotorSlot(rElbow) else nil
			entry.leftHipSlot = if lHip then makeMotorSlot(lHip) else nil
			entry.rightHipSlot = if rHip then makeMotorSlot(rHip) else nil
			entry.leftKneeSlot = if lKnee then makeMotorSlot(lKnee) else nil
			entry.rightKneeSlot = if rKnee then makeMotorSlot(rKnee) else nil
			entry.walkerMandibleL = findDescendantJoint6D(model, "AlienMandibleWeld_L")
			entry.walkerMandibleR = findDescendantJoint6D(model, "AlienMandibleWeld_R")
			if entry.walkerMandibleL then
				alienRestOf(entry.walkerMandibleL)
			end
			if entry.walkerMandibleR then
				alienRestOf(entry.walkerMandibleR)
			end
			entry.kind = "R15"
			return
		end
	end

	-- 3B. Fallback articulated walker (AlienFallbackRoot + AlienFallbackTorso + AlienFallbackCrestHead)
	local fbTorso = model:FindFirstChild("AlienFallbackTorso")
	if fbTorso and fbTorso:IsA("BasePart") then
		entry.torso = fbTorso
		entry.fallbackTorsoWeld = ensureAnimatablePartWeld(root, fbTorso, "AlienClientFallbackTorsoWeld", entry)
		local fbHead = model:FindFirstChild("AlienFallbackCrestHead")
		if fbHead and fbHead:IsA("BasePart") then
			entry.headPart = fbHead
			entry.fallbackHeadWeld = ensureAnimatablePartWeld(root, fbHead, "AlienClientFallbackHeadWeld", entry)
		else
			entry.headPart = fbTorso
		end
		entry.kind = "FallbackWalker"
		return
	end

	-- Descendant joints may still be streaming/replicating; retry briefly with backoff, then settle as "None"
	entry.bindRetries += 1
	entry.nextBindAt = now + 0.20
	if entry.bindRetries >= 12 then
		entry.kind = "None"
	end
end

local function registerAlienModel(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	if alienByModel[inst] then
		alienByModel[inst].tagRemoved = false
		return
	end
	if not inst:IsDescendantOf(Workspace) then
		return
	end

	alienSeedCounter = (alienSeedCounter + 1) % 997
	local phaseSeed = (alienSeedCounter % 11) * 0.57
	local initHitClock = tonumber(inst:GetAttribute("LastHitClock")) or 0
	local initHitAt = tonumber(inst:GetAttribute("LastHitAt")) or 0
	local initHP = tonumber(inst:GetAttribute("AlienHP")) or tonumber(inst:GetAttribute("BossHP")) or -1
	local initHum = inst:FindFirstChildOfClass("Humanoid") or inst:FindFirstChildWhichIsA("Humanoid", true)
	local initHumHealth = if initHum then initHum.Health else -1

	local entry: AlienAnimEntry = {
		model = inst,
		kind = "Unbound",
		archetype = tostring(inst:GetAttribute("AlienArchetype") or ""),
		rigScale = 1.0,
		glowColor = Color3.fromRGB(72, 232, 255),
		root = nil,
		ancestryConn = nil,
		tagRemoved = false,
		inRange = false,
		bindRetries = 0,
		nextBindAt = 0,
		seenHitClock = initHitClock,
		lastKnownHP = initHP,
		prevAttackState = "Idle",
		lastSlashFxAt = -10,
		lastWindupFxAt = -10,

		lastPos = nil,
		velXZ = Vector3.zero,
		velY = 0,
		accelXZ = Vector3.zero,
		lastLookXZ = nil,
		smoothedYawRate = 0,
		seenHitAt = initHitAt,
		lastHumanoidHealth = initHumHealth,

		turbineWeld = nil,
		hullWeld = nil,
		cockpitWeld = nil,
		tractorBeamWeld = nil,
		tractorCoreWeld = nil,
		tractorRingWeld = nil,
		tractorDiscWeld = nil,
		hullBasePos = Vector3.new(0, 0.20, 0),
		turbineInheritsHull = false,
		saucerSpinAngle = phaseSeed,
		hullDriftAngle = phaseSeed * 0.4,
		hoverPhase = phaseSeed,
		aeroPitch = 0,
		aeroRoll = 0,
		ufoAttackSpinBlend = 0,
		ufoBeamVisualBlend = 0,
		wobblePitch = 0,
		wobbleRoll = 0,
		wobblePitchVel = 0,
		wobbleRollVel = 0,

		spiderLegs = {},
		spiderBodyWeld = nil,
		spiderBodyBasePos = Vector3.zero,
		spiderHitPitch = 0,
		spiderHitRoll = 0,
		spiderHitPitchVel = 0,
		spiderHitRollVel = 0,
		spiderSlopePitch = 0,
		spiderTurnBank = 0,
		spiderBreathPhase = phaseSeed,
		crouchCoilBlend = 0,
		threatRearBlend = 0,
		mandibleL = nil,
		mandibleR = nil,
		gaitPhase = phaseSeed,
		gaitCycle = (phaseSeed / (math.pi * 2)) % 1.0,
		moveScale = 0.12,
		curlBlend = 0,
		pounceBlend = 0,
		curMandibleYaw = math.rad(8),
		disabledConstraints = {},

		humanoid = nil,
		animator = nil,
		stalkTrack = nil,
		feralLeapTrack = nil,
		torso = nil,
		headPart = nil,
		leftClawPart = nil,
		rightClawPart = nil,
		leftFootPart = nil,
		rightFootPart = nil,
		fallbackTorsoWeld = nil,
		fallbackHeadWeld = nil,
		waistSlot = nil,
		neckSlot = nil,
		leftShoulderSlot = nil,
		rightShoulderSlot = nil,
		leftElbowSlot = nil,
		rightElbowSlot = nil,
		leftHipSlot = nil,
		rightHipSlot = nil,
		leftKneeSlot = nil,
		rightKneeSlot = nil,
		walkerMandibleL = nil,
		walkerMandibleR = nil,
		curWalkerMandibleYaw = math.rad(6),
		walkerStrideCycle = (phaseSeed / (math.pi * 2)) % 1.0,
		tailPrimaryJoint = nil,
		tailSegmentJoints = {},
		tailUpArchSign = -1.0,
		tailWavePhase = phaseSeed,
		tailCounterYaw = 0,
		tailCounterRoll = 0,
		tailArchRad = 0,
		tailSnapAge = 0,
		tailSnapActive = false,
		tailSnapFromPreCoil = false,
		tailPrevAttackState = "Idle",
		tailNextScanAt = 0,
		coreLights = {},
		coreLightBase = {},
		spitterGlowParts = {},
		spitterPartBaseColor = {},
		spitPulseActive = false,
		headYaw = 0,
		headPitch = 0,
		waistYaw = 0,
		waistPitch = 0,
		r15SpeedLean = 0,
		r15TurnBank = 0,
		windupBlend = 0,
		slamWindupBlend = 0,
		strikeBlend = 0,
		spitWindupBlend = 0,
		roarBlend = 0,
		stompPhase = (alienSeedCounter % 5) * 0.2,
		stompFootSide = 1,
		breathPhase = phaseSeed,
		flinchTimer = 0,
		flinchLocalVec = Vector3.zero,
		hasProceduralPose = false,
	}

	entry.ancestryConn = inst.AncestryChanged:Connect(function(_, parent: Instance?)
		if not parent or not inst:IsDescendantOf(Workspace) then
			destroyAlienEntry(inst)
		end
	end)

	alienByModel[inst] = entry
	table.insert(alienList, entry)
	tryBindAlienRig(entry, os.clock())
end

local function onAlienTagRemoved(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	local entry = alienByModel[inst]
	if not entry then
		return
	end
	if not inst.Parent or not inst:IsDescendantOf(Workspace) then
		destroyAlienEntry(inst)
		return
	end
	-- Allow BioSpider still parented in Workspace to complete its 0.25s ragdoll death curl, then drop cleanly
	if entry.kind == "BioSpider" and entry.curlBlend < 1 then
		entry.tagRemoved = true
		return
	end
	if entry.kind == "R15" or entry.kind == "FallbackWalker" then
		resetR15ProceduralTransforms(entry)
	end
	destroyAlienEntry(inst)
end

-- Seed currently live AlienMonsters once at startup + event-driven add/remove (0 per-frame GetTagged!)
for _, inst in ipairs(CollectionService:GetTagged("AlienMonster")) do
	registerAlienModel(inst)
end
CollectionService:GetInstanceAddedSignal("AlienMonster"):Connect(registerAlienModel)
CollectionService:GetInstanceRemovedSignal("AlienMonster"):Connect(onAlienTagRemoved)

local function getPlayerAndCameraFocus(): (Vector3?, Vector3?, Vector3?)
	local cam = Workspace.CurrentCamera
	local camPos: Vector3? = if cam then cam.CFrame.Position else nil

	local playerPos: Vector3? = nil
	local eyeTargetPos: Vector3? = nil
	local char = localPlayer.Character
	if char then
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and hum.SeatPart then
			local sp = hum.SeatPart.Position
			playerPos = sp
			eyeTargetPos = sp + Vector3.new(0, 1.8, 0)
		else
			local hrp = char:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				playerPos = hrp.Position
				local head = char:FindFirstChild("Head")
				eyeTargetPos = if head and head:IsA("BasePart") then head.Position else (hrp.Position + Vector3.new(0, 1.4, 0))
			end
		end
	end

	local primaryFocus = playerPos or camPos
	local camFocus = camPos or primaryFocus
	local lookFocus = eyeTargetPos or primaryFocus
	return primaryFocus, camFocus, lookFocus
end

local function detectBulletHitEvent(entry: AlienAnimEntry): boolean
	local model = entry.model
	local triggered = false

	local curHitAt = tonumber(model:GetAttribute("LastHitAt"))
	if curHitAt and curHitAt ~= entry.seenHitAt then
		entry.seenHitAt = curHitAt
		triggered = true
	end

	local curHitClock = tonumber(model:GetAttribute("LastHitClock"))
	if curHitClock and curHitClock ~= entry.seenHitClock then
		entry.seenHitClock = curHitClock
		triggered = true
	end

	local curHP = tonumber(model:GetAttribute("AlienHP")) or tonumber(model:GetAttribute("BossHP"))
	if curHP then
		if entry.lastKnownHP > 0 and curHP < entry.lastKnownHP then
			triggered = true
		end
		entry.lastKnownHP = curHP
	end

	local hum = entry.humanoid
	if hum and hum.Parent then
		local hNow = hum.Health
		if entry.lastHumanoidHealth > 0 and hNow < entry.lastHumanoidHealth then
			triggered = true
		end
		entry.lastHumanoidHealth = hNow
	end

	return triggered
end

local function pulseEntryCoreLights(entry: AlienAnimEntry, shouldPulse: boolean, now: number, targetLow: number, targetHigh: number)
	if shouldPulse then
		-- Lazy re-scan once if lights or spitter carapace replicated slightly after initial bind
		if #entry.coreLights == 0 and entry.root then
			resolveMonsterGlowAndAccessories(entry, entry.root)
		end
		entry.spitPulseActive = true
		local wave01 = 0.5 + 0.5 * math.sin(now * 22.0)
		local bright = targetLow + (targetHigh - targetLow) * wave01
		for _, light in ipairs(entry.coreLights) do
			if light and light.Parent then
				light.Brightness = bright
			end
		end
		local hotGlow = entry.glowColor:Lerp(Color3.fromRGB(245, 255, 225), 0.36 * wave01)
		for _, gPart in ipairs(entry.spitterGlowParts) do
			if gPart and gPart.Parent then
				gPart.Color = hotGlow
			end
		end
	elseif entry.spitPulseActive then
		restoreEntryCoreLights(entry)
	end
end

-- Read live horizontal & vertical velocity cleanly from C++ physics `root.AssemblyLinearVelocity`
-- (with smooth dt position-delta fallback for any static/anchored targets; NEVER calls model:PivotTo!)
local function sampleAlienRootVelocity(entry: AlienAnimEntry, root: BasePart, dt: number): (Vector3, number, Vector3)
	local pos = root.Position
	local moved = Vector3.zero
	local deltaXZ = Vector3.zero
	local deltaY = 0
	if entry.lastPos then
		moved = pos - entry.lastPos
		local flatMoved = Vector3.new(moved.X, 0, moved.Z)
		if flatMoved.Magnitude < 46 and math.abs(moved.Y) < 30 then
			deltaXZ = flatMoved / dt
			deltaY = moved.Y / dt
		end
	end
	entry.lastPos = pos

	local asmVel = root.AssemblyLinearVelocity
	local asmXZ = Vector3.new(asmVel.X, 0, asmVel.Z)

	local rawVelXZ: Vector3
	local rawVelY: number
	if not root.Anchored then
		if asmXZ.Magnitude > 0.08 or math.abs(asmVel.Y) > 0.08 then
			rawVelXZ = asmXZ
			rawVelY = asmVel.Y
		else
			rawVelXZ = deltaXZ
			rawVelY = deltaY
		end
	elseif asmXZ.Magnitude > 0.15 or math.abs(asmVel.Y) > 0.15 then
		rawVelXZ = asmXZ
		rawVelY = asmVel.Y
	else
		rawVelXZ = deltaXZ
		rawVelY = deltaY
	end

	local velEase = math.min(1, dt * 16.0)
	local newVelXZ = entry.velXZ + (rawVelXZ - entry.velXZ) * velEase
	local newVelY = entry.velY + (rawVelY - entry.velY) * velEase
	return newVelXZ, newVelY, moved
end

--------------------------------------------------------------------------------
-- TASK 1: 60 FPS UFO_ScoutSaucer Aerodynamics, 6.2->12.5 rad/s Spin-Up & Harmonic Wobble
--------------------------------------------------------------------------------
local function stepUFOEntry(entry: AlienAnimEntry, dt: number, playerTarget: Vector3, now: number)
	local model = entry.model
	if model:GetAttribute("AlienRagdolled") == true or model:GetAttribute("Destroyed") == true then
		restoreEntryCoreLights(entry)
		return
	end
	local root = entry.root
	if not root or not root.Parent then
		return
	end

	local rootCF = root.CFrame
	local pos = rootCF.Position
	local attackState = tostring(model:GetAttribute("AttackState") or "Idle")

	-- Measure real horizontal velocity (velXZ), vertical climb/dive (velY), and acceleration (accelXZ)
	local newVelXZ, newVelY = sampleAlienRootVelocity(entry, root, dt)

	local rawAccel = (newVelXZ - entry.velXZ) / dt
	entry.accelXZ += (rawAccel - entry.accelXZ) * math.min(1, dt * 10.0)
	entry.velXZ = newVelXZ
	entry.velY = newVelY

	local speedXZ = newVelXZ.Magnitude

	-- Smooth yaw turn rate for coordinated turn-banking roll
	local lookVec = rootCF.LookVector
	local flatLook = Vector3.new(lookVec.X, 0, lookVec.Z)
	local rawYawRate = 0
	if flatLook.Magnitude > 0.01 then
		local unitLook = flatLook.Unit
		if entry.lastLookXZ then
			local crossY = entry.lastLookXZ:Cross(unitLook).Y
			local dotXZ = math.clamp(entry.lastLookXZ:Dot(unitLook), -1, 1)
			rawYawRate = math.atan2(crossY, dotXZ) / dt
		end
		entry.lastLookXZ = unitLook
	end
	entry.smoothedYawRate += (rawYawRate - entry.smoothedYawRate) * math.min(1, dt * 12.0)

	-- Attack run, "Windup" & Tractor-Beam Abduction state: plasma containment ring spools 6.2 -> 12.5..15.5 rad/s
	local beamState = tostring(model:GetAttribute("UFOBeamState") or "Normal")
	local isBeamLockOrAbduct = (beamState == "LockOn" or beamState == "Abducting")
	local beamBlendGoal = if beamState == "Abducting" then 1.0 elseif beamState == "LockOn" then 0.65 else 0.0
	entry.ufoBeamVisualBlend += (beamBlendGoal - entry.ufoBeamVisualBlend) * math.min(1, dt * 8.0)

	local inAttackRun = (attackState == "Windup")
		or (attackState == "Strike")
		or (attackState == "SpitWindup")
		or (attackState == "SlamWindup")
		or (model:GetAttribute("UFOAttacking") == true)
		or isBeamLockOrAbduct
	local spinGoal = if inAttackRun then 1.0 else 0.0
	local spinEase = if spinGoal > entry.ufoAttackSpinBlend then math.min(1, dt * 6.5) else math.min(1, dt * 3.0)
	entry.ufoAttackSpinBlend += (spinGoal - entry.ufoAttackSpinBlend) * spinEase

	-- Subtle plasma core light pulse during UFO "Windup" / "SpitWindup" / Abduction
	pulseEntryCoreLights(
		entry,
		attackState == "Windup" or attackState == "SpitWindup" or isBeamLockOrAbduct,
		now,
		1.5,
		if isBeamLockOrAbduct then 3.8 else 3.2
	)

	local localVel = rootCF:VectorToObjectSpace(newVelXZ)
	local localAccel = rootCF:VectorToObjectSpace(entry.accelXZ)
	local forwardSpeed = -localVel.Z
	local forwardAccel = -localAccel.Z
	local climbTilt = math.clamp(newVelY * 0.0085, -math.rad(6.5), math.rad(6.5))
	local attackNosePitch = if isBeamLockOrAbduct then 0.0 else (-math.rad(6.0) * entry.ufoAttackSpinBlend)

	-- Realistic aerodynamic pitch & banking roll into velocity changes (accelXZ) + sharp yaw turns
	local targetAeroPitch = math.clamp(
		-(forwardSpeed * 0.0102 + forwardAccel * 0.0088) + climbTilt + attackNosePitch,
		-UFO_MAX_AERO_PITCH,
		UFO_MAX_AERO_PITCH
	)
	local targetAeroRoll = math.clamp(
		entry.smoothedYawRate * 0.118 - localAccel.X * 0.0115 - localVel.X * 0.0095,
		-UFO_MAX_AERO_BANK,
		UFO_MAX_AERO_BANK
	)
	local aeroEase = math.min(1, dt * 11.5)
	entry.aeroPitch += (targetAeroPitch - entry.aeroPitch) * aeroEase
	entry.aeroRoll += (targetAeroRoll - entry.aeroRoll) * aeroEase

	-- Bullet impact: inject instant frame-0 angular tilt velocity kick into harmonic wobble spring!
	if detectBulletHitEvent(entry) then
		local rawImpulse = model:GetAttribute("LastHitImpulse")
		local hitVec: Vector3
		local impMag = 1.0
		if typeof(rawImpulse) == "Vector3" and rawImpulse.Magnitude > 0.001 then
			impMag = rawImpulse.Magnitude
			hitVec = rawImpulse / impMag
		else
			local fallback = pos - playerTarget
			hitVec = if fallback.Magnitude > 0.01 then fallback.Unit else Vector3.new(0, 0, 1)
		end

		local localImp = rootCF:VectorToObjectSpace(hitVec)
		local kickMag = math.clamp(6.0 + math.log(1 + impMag) * 1.4, 6.0, 11.8)
		local pitchKick = localImp.Z * kickMag
		local rollKick = -localImp.X * kickMag
		if math.abs(pitchKick) + math.abs(rollKick) < 1.2 then
			pitchKick = kickMag * 0.78
		end

		entry.wobblePitchVel += pitchKick
		entry.wobbleRollVel += rollKick
		local frame0Step = math.max(dt, 1 / 60) * 0.65
		entry.wobblePitch = math.clamp(entry.wobblePitch + pitchKick * frame0Step, -UFO_MAX_WOBBLE, UFO_MAX_WOBBLE)
		entry.wobbleRoll = math.clamp(entry.wobbleRoll + rollKick * frame0Step, -UFO_MAX_WOBBLE, UFO_MAX_WOBBLE)
	end

	-- 60 FPS underdamped harmonic gyroscopic wobble spring
	local steps = if dt > (1 / 45) then 2 else 1
	local subDt = dt / steps
	for _ = 1, steps do
		entry.wobblePitchVel += (-UFO_SPRING_STIFFNESS * entry.wobblePitch - UFO_SPRING_DAMPING * entry.wobblePitchVel) * subDt
		entry.wobblePitch = math.clamp(entry.wobblePitch + entry.wobblePitchVel * subDt, -UFO_MAX_WOBBLE, UFO_MAX_WOBBLE)

		entry.wobbleRollVel += (-UFO_SPRING_STIFFNESS * entry.wobbleRoll - UFO_SPRING_DAMPING * entry.wobbleRollVel) * subDt
		entry.wobbleRoll = math.clamp(entry.wobbleRoll + entry.wobbleRollVel * subDt, -UFO_MAX_WOBBLE, UFO_MAX_WOBBLE)
	end

	-- Engine plasma containment ring spin-up: 6.2 rad/s cruising -> 12.5 rad/s attack -> 15.5 rad/s tractor lock!
	local speedSpinRatio = math.clamp(speedXZ / 28.0, 0, 1)
	local spinDrive = math.max(entry.ufoAttackSpinBlend, speedSpinRatio * 0.85)
	local turbineRate = UFO_TURBINE_BASE_RATE
		+ (UFO_TURBINE_ATTACK_RATE - UFO_TURBINE_BASE_RATE) * spinDrive
		+ 3.0 * entry.ufoBeamVisualBlend
	entry.saucerSpinAngle = (entry.saucerSpinAngle + dt * turbineRate) % (math.pi * 2)
	entry.hoverPhase += dt * (3.1 + 1.4 * entry.ufoAttackSpinBlend)

	-- Gentle organic hover micro-sway (pitch/roll gyroscopic breath + figure-8 drift, keeping hull >= 13.5 studs above ground!)
	local ufoGroundY = tonumber(model:GetAttribute("UFOGroundY")) or 0.16
	local microSwayPitch = math.sin(entry.hoverPhase * 0.77 + 0.4) * math.rad(1.9)
	local microSwayRoll = math.cos(entry.hoverPhase * 0.61) * math.rad(2.3)

	local aeroScale = if root.Anchored then 1.0 else 0.72
	local totalPitch = entry.aeroPitch * aeroScale + microSwayPitch + entry.wobblePitch
	local totalRoll = entry.aeroRoll * aeroScale + microSwayRoll + entry.wobbleRoll
	local tiltCF = CFrame.Angles(totalPitch, 0, totalRoll)

	if (not entry.turbineWeld or not entry.tractorBeamWeld) and entry.bindRetries < 8 then
		if now >= entry.nextBindAt then
			entry.bindRetries += 1
			entry.nextBindAt = now + 0.25
			if not entry.turbineWeld then
				local lateTurbine = findFirstWeldNamed(model, {
					"UFORotatingTurbineWeld",
					"TurbineWeld",
					"UFOTurbineWeld",
				})
				if lateTurbine then
					alienRestOf(lateTurbine)
					entry.turbineWeld = lateTurbine
					local hullPart1 = if entry.hullWeld then entry.hullWeld.Part1 else nil
					entry.turbineInheritsHull = (hullPart1 ~= nil and lateTurbine.Part0 == hullPart1)
				end
			end
			if not entry.tractorBeamWeld then
				entry.tractorBeamWeld = findDescendantWeld(model, "UFOTractorBeamWeld")
				entry.tractorCoreWeld = findDescendantWeld(model, "UFOTractorBeamCoreWeld")
				entry.tractorRingWeld = findDescendantWeld(model, "UFOTractorGroundRingWeld")
				entry.tractorDiscWeld = findDescendantWeld(model, "UFOTractorGroundDiscWeld")
			end
		end
	end

	local hullWeld = entry.hullWeld
	if hullWeld and hullWeld.Parent then
		local restH = alienRestOf(hullWeld)
		local hoverAmp = if model:GetAttribute("IsRoamingPatrolAlien") == true then 0.22 else 0.14
		local rawHoverY = math.sin(entry.hoverPhase) * hoverAmp
		local minSafeLocalY = (ufoGroundY + 13.55) - pos.Y - restH.Position.Y
		local microHoverY = math.max(rawHoverY, minSafeLocalY)
		local microHoverX = math.sin(entry.hoverPhase * 0.58) * 0.15 * (1.0 - entry.ufoBeamVisualBlend * 0.65)
		local microHoverZ = math.cos(entry.hoverPhase * 0.46) * 0.15 * (1.0 - entry.ufoBeamVisualBlend * 0.65)
		hullWeld.C0 = CFrame.new(restH.Position.X + microHoverX, restH.Position.Y + microHoverY, restH.Position.Z + microHoverZ)
			* tiltCF
			* restH.Rotation
	end

	local turbineWeld = entry.turbineWeld
	if turbineWeld and turbineWeld.Parent then
		local restT = alienRestOf(turbineWeld)
		if entry.turbineInheritsHull then
			if math.abs(restT.UpVector.Y) > 0.7 then
				turbineWeld.C0 = restT * CFrame.Angles(0, entry.saucerSpinAngle, 0)
			else
				turbineWeld.C0 = CFrame.new(restT.Position) * CFrame.Angles(0, entry.saucerSpinAngle, 0) * restT.Rotation
			end
		else
			if math.abs(restT.UpVector.Y) > 0.7 then
				turbineWeld.C0 = restT * tiltCF * CFrame.Angles(0, entry.saucerSpinAngle, 0)
			else
				turbineWeld.C0 = CFrame.new(restT.Position) * tiltCF * CFrame.Angles(0, entry.saucerSpinAngle, 0) * restT.Rotation
			end
		end
	end

	local cockpitWeld = entry.cockpitWeld
	if cockpitWeld and cockpitWeld.Parent and cockpitWeld ~= hullWeld and cockpitWeld ~= turbineWeld then
		local hullPart1 = if hullWeld then hullWeld.Part1 else nil
		if cockpitWeld.Part0 ~= hullPart1 then
			local restC = alienRestOf(cockpitWeld)
			cockpitWeld.C0 = CFrame.new(restC.Position) * tiltCF * restC.Rotation
		end
	end

	-- 60 FPS Ground-Locked UFOTractorBeam & Street Ring Alignment (stays razor-vertical even during 25 deg banked turns!)
	local beamWeld = entry.tractorBeamWeld
	if beamWeld and beamWeld.Parent and beamWeld.Part1 then
		local emitterY = pos.Y - 1.35
		local beamHeight = math.max(3.0, emitterY - ufoGroundY)
		local beamMidY = ufoGroundY + beamHeight * 0.5
		local pulseBreath = math.sin(entry.hoverPhase * 1.35) * 0.28
		local shaftWorldCF = CFrame.new(pos.X, beamMidY, pos.Z) * CFrame.Angles(0, 0, math.rad(90))
		beamWeld.C0 = rootCF:ToObjectSpace(shaftWorldCF)
		local baseShaftDiam = if beamState == "Abducting"
			then 14.2
			elseif beamState == "LockOn" then 13.4
			elseif beamState == "Cooldown" then 3.2
			else 10.8
		beamWeld.Part1.Size = Vector3.new(beamHeight, baseShaftDiam + pulseBreath, baseShaftDiam + pulseBreath)

		local coreWeld = entry.tractorCoreWeld
		if coreWeld and coreWeld.Parent and coreWeld.Part1 then
			coreWeld.C0 = beamWeld.C0
			local baseCoreDiam = if beamState == "Abducting"
				then 6.4
				elseif beamState == "LockOn" then 5.8
				elseif beamState == "Cooldown" then 1.4
				else 4.4
			coreWeld.Part1.Size = Vector3.new(beamHeight, baseCoreDiam + pulseBreath * 0.5, baseCoreDiam + pulseBreath * 0.5)
		end

		local ringWeld = entry.tractorRingWeld
		if ringWeld and ringWeld.Parent and ringWeld.Part1 then
			local ringWorldCF = CFrame.new(pos.X, ufoGroundY + 0.08, pos.Z)
				* CFrame.Angles(0, entry.saucerSpinAngle * 0.35, 0)
				* CFrame.Angles(0, 0, math.rad(90))
			ringWeld.C0 = rootCF:ToObjectSpace(ringWorldCF)
			local baseRingDiam = if beamState == "Abducting"
				then 15.0
				elseif beamState == "LockOn" then 14.8
				elseif beamState == "Cooldown" then 7.4
				else 14.4
			ringWeld.Part1.Size = Vector3.new(0.12, baseRingDiam + pulseBreath * 0.4, baseRingDiam + pulseBreath * 0.4)
		end

		local discWeld = entry.tractorDiscWeld
		if discWeld and discWeld.Parent then
			local discWorldCF = CFrame.new(pos.X, ufoGroundY + 0.05, pos.Z) * CFrame.Angles(0, 0, math.rad(90))
			discWeld.C0 = rootCF:ToObjectSpace(discWorldCF)
		end
	end
end

--------------------------------------------------------------------------------
-- TASK 2: 60 FPS BioSpider 6-Leg Gait, -0.65 Crouch-Coil, Curb/Turn Banking & Mandible Snap
--------------------------------------------------------------------------------
local function stepBioSpiderEntry(entry: AlienAnimEntry, dt: number, playerTarget: Vector3, now: number): boolean
	local model = entry.model
	local root = entry.root
	local isDeadOrRagdolled = (model:GetAttribute("AlienRagdolled") == true)
		or (model:GetAttribute("Destroyed") == true)
		or entry.tagRemoved

	local attackState = tostring(model:GetAttribute("AttackState") or "Idle")

	-- Instant frame-0 underdamped bullet-hit recoil spring on the arachnid carapace
	if root and root.Parent and not isDeadOrRagdolled then
		if detectBulletHitEvent(entry) then
			local rawImpulse = model:GetAttribute("LastHitImpulse")
			local hitVec: Vector3
			local impMag = 1.0
			if typeof(rawImpulse) == "Vector3" and rawImpulse.Magnitude > 0.001 then
				impMag = rawImpulse.Magnitude
				hitVec = rawImpulse / impMag
			else
				local fallback = root.Position - playerTarget
				hitVec = if fallback.Magnitude > 0.01 then fallback.Unit else Vector3.new(0, 0, 1)
			end
			local localImp = root.CFrame:VectorToObjectSpace(hitVec)
			local kick = math.clamp(5.2 + math.log(1 + impMag) * 1.25, 5.2, 10.4)
			local pKick = localImp.Z * kick
			local rKick = -localImp.X * kick
			if math.abs(pKick) + math.abs(rKick) < 1.0 then
				pKick = kick * 0.72
			end
			entry.spiderHitPitchVel += pKick
			entry.spiderHitRollVel += rKick
			local f0 = math.max(dt, 1 / 60) * 0.65
			entry.spiderHitPitch = math.clamp(entry.spiderHitPitch + pKick * f0, -math.rad(26), math.rad(26))
			entry.spiderHitRoll = math.clamp(entry.spiderHitRoll + rKick * f0, -math.rad(26), math.rad(26))
		end
	end
	entry.spiderHitPitchVel += (-54.0 * entry.spiderHitPitch - 9.5 * entry.spiderHitPitchVel) * dt
	entry.spiderHitPitch = math.clamp(entry.spiderHitPitch + entry.spiderHitPitchVel * dt, -math.rad(26), math.rad(26))
	entry.spiderHitRollVel += (-54.0 * entry.spiderHitRoll - 9.5 * entry.spiderHitRollVel) * dt
	entry.spiderHitRoll = math.clamp(entry.spiderHitRoll + entry.spiderHitRollVel * dt, -math.rad(26), math.rad(26))

	-- Spawn crisp fang/claw crescent slash when BioSpider enters "Strike" / "Lunge" / "Attack"
	local isSpiderStrikeState = (attackState == "Strike")
		or (attackState == "Lunge")
		or (attackState == "Attack")
	local wasSpiderStrikeState = (entry.prevAttackState == "Strike")
		or (entry.prevAttackState == "Lunge")
		or (entry.prevAttackState == "Attack")
	if not isDeadOrRagdolled and root and root.Parent then
		if isSpiderStrikeState and not wasSpiderStrikeState and (now - entry.lastSlashFxAt) > 0.14 then
			entry.lastSlashFxAt = now
			spawnTwinCrescentClawSlashTrails(root.CFrame, nil, nil, entry.rigScale * 0.82, entry.glowColor)
		end
	end
	entry.prevAttackState = attackState

	local isTelegraphThreat = (attackState == "Telegraph")
	local isCrouchWindup = (model:GetAttribute("PounceWindup") == true)
		or (attackState == "Windup")
		or (attackState == "SlamWindup")
	local isStriking = isSpiderStrikeState
	local isPouncing = (model:GetAttribute("SpiderPouncing") == true)

	local threatGoal = if (isTelegraphThreat and not isDeadOrRagdolled and not isPouncing) then 1.0 else 0.0
	entry.threatRearBlend += (threatGoal - entry.threatRearBlend)
		* math.min(1, dt * (if threatGoal > 0.5 then 16.0 else 11.0))

	local coilGoal = if (isCrouchWindup and not isDeadOrRagdolled and not isPouncing) then 1.0 else 0.0
	entry.crouchCoilBlend += (coilGoal - entry.crouchCoilBlend) * math.min(1, dt * (if coilGoal > 0.5 then 15.0 else 10.0))

	local targetMandibleYaw = math.rad(8)
	local mandibleLerpRate = 18.0
	local bodyOffset = Vector3.zero
	local bodyPitch = 0
	local bodyYaw = 0
	local bodyRoll = 0

	if isDeadOrRagdolled then
		-- Smoothly curl legs / tuck sculpted carapace over 0.25s while tumbling freely
		entry.curlBlend = math.min(1, entry.curlBlend + dt / SPIDER_CURL_DURATION)
		local b = 1 - (1 - entry.curlBlend) * (1 - entry.curlBlend)
		local lerpAlpha = math.clamp(math.max(b, dt * 16.0), 0, 1)

		for _, leg in ipairs(entry.spiderLegs) do
			local curlSweep = if leg.pairIndex == 1
				then math.rad(10)
				elseif leg.pairIndex >= 3 then -math.rad(10)
				else 0
			leg.curSweep += (curlSweep - leg.curSweep) * lerpAlpha
			leg.curLift += (SPIDER_CURL_FEMUR_LIFT - leg.curLift) * lerpAlpha
			leg.curKnee += (SPIDER_CURL_TIBIA_FLEX - leg.curKnee) * lerpAlpha
		end
		bodyOffset = Vector3.new(0, -0.18 * b, 0)
		bodyPitch = -math.rad(16) * b
		targetMandibleYaw = -math.rad(14)
	elseif isPouncing then
		-- Predatory mid-air pounce: rear back tilt, flare legs & rapid mandible snap!
		entry.pounceBlend = math.min(1, entry.pounceBlend + dt * 16.0)
		local fastEase = math.min(1, dt * 18.0)

		for _, leg in ipairs(entry.spiderLegs) do
			local flareSweep = if leg.pairIndex == 1
				then math.rad(28)
				elseif leg.pairIndex == 2 then math.rad(8)
				elseif leg.pairIndex == 3 then -math.rad(12)
				else -math.rad(26)
			local flareLift = if leg.pairIndex == 1
				then math.rad(35)
				elseif leg.pairIndex == 2 then math.rad(28)
				elseif leg.pairIndex == 3 then math.rad(23)
				else math.rad(19)
			local flareKnee = if leg.pairIndex == 1 then math.rad(32) else math.rad(26)

			leg.curSweep += (flareSweep - leg.curSweep) * fastEase
			leg.curLift += (flareLift - leg.curLift) * fastEase
			leg.curKnee += (flareKnee - leg.curKnee) * fastEase
		end
		bodyOffset = Vector3.new(0, 0.24 * entry.pounceBlend, 0.08 * entry.pounceBlend)
		bodyPitch = math.rad(22) * entry.pounceBlend
		-- Rapid mandible snap during mid-air pounce attack
		targetMandibleYaw = math.rad(16) + math.sin(now * 38.0) * math.rad(24)
		mandibleLerpRate = 34.0

		if root and root.Parent then
			entry.lastPos = root.Position
		end
	else
		-- Grounded scuttle, curb/turn banking, predatory -0.65 crouch-coil & attack mandible snap
		entry.pounceBlend = math.max(0, entry.pounceBlend - dt * 10.0)
		local speed = 0
		local goalSlopePitch = 0
		local goalTurnBank = 0

		if root and root.Parent then
			local newVelXZ, newVelY, moved = sampleAlienRootVelocity(entry, root, dt)
			entry.velXZ = newVelXZ
			entry.velY = newVelY
			speed = newVelXZ.Magnitude

			local flatMoved = Vector3.new(moved.X, 0, moved.Z).Magnitude
			if flatMoved < 38 and math.abs(moved.Y) < 18 then
				if flatMoved > 0.03 or math.abs(moved.Y) > 0.02 then
					goalSlopePitch = math.clamp(
						math.atan2(moved.Y, math.max(flatMoved, 0.18)) * 0.55,
						-math.rad(14),
						math.rad(14)
					)
				end
			end

			-- Subtle roll banking into turns + angular yaw rate tracking
			local lookVec = root.CFrame.LookVector
			local flatLook = Vector3.new(lookVec.X, 0, lookVec.Z)
			local rawYawRate = 0
			if flatLook.Magnitude > 0.01 then
				local unitLook = flatLook.Unit
				if entry.lastLookXZ then
					local crossY = entry.lastLookXZ:Cross(unitLook).Y
					local dotXZ = math.clamp(entry.lastLookXZ:Dot(unitLook), -1, 1)
					rawYawRate = math.atan2(crossY, dotXZ) / dt
					goalTurnBank = math.clamp(rawYawRate * 0.085 + speed * rawYawRate * 0.0045, -math.rad(15), math.rad(15))
				end
				entry.lastLookXZ = unitLook
			end
			entry.smoothedYawRate += (rawYawRate - entry.smoothedYawRate) * math.min(1, dt * 11.0)
		end

		local terrainEase = math.min(1, dt * 10.0)
		entry.spiderSlopePitch += (goalSlopePitch - entry.spiderSlopePitch) * terrainEase
		entry.spiderTurnBank += (goalTurnBank - entry.spiderTurnBank) * terrainEase
		entry.spiderBreathPhase = (entry.spiderBreathPhase + dt * (9.74 + math.min(speed, 18.0) * 0.25)) % (math.pi * 2)

		-- Drive AlienTailWhipWeld if present on BioSpider/scorpion hybrids
		stepAlienTailWhip(entry, dt, speed, attackState, now)

		-- 8-leg alternating tetrapod IK gait synced strictly to speed / actualStrideSpan (zero ice-skating across all speeds!)
		local turnFootworkSpeed = math.abs(entry.smoothedYawRate) * 1.75
		local effectiveSpeed = speed + turnFootworkSpeed * 0.62
		local threat = entry.threatRearBlend
		local suppressWalk = math.clamp(1.0 - entry.crouchCoilBlend * 0.85 - threat * 0.82, 0.0, 1.0)
		local walkActivityGate = math.clamp((effectiveSpeed - 0.12) / 1.15, 0.0, 1.0) * suppressWalk
		local targetMoveScale = (0.48 + 0.56 * math.clamp(effectiveSpeed / 15.5, 0.0, 1.25)) * walkActivityGate
		entry.moveScale += (targetMoveScale - entry.moveScale) * math.min(1, dt * 14.0)

		local ms = entry.moveScale
		local actualStrideLength = math.max(2.15, 3.85 * math.clamp(entry.rigScale, 0.8, 2.2) * math.max(0.52, ms))
		local groundTravelStuds = effectiveSpeed * dt
		entry.gaitCycle = (entry.gaitCycle + groundTravelStuds / actualStrideLength) % 1.0
		entry.gaitPhase = entry.gaitCycle * math.pi * 2.0

		local coil = entry.crouchCoilBlend
		local sinG = math.sin(entry.gaitPhase)
		local cosG = math.cos(entry.gaitPhase)
		local sin2G = math.sin(entry.gaitPhase * 2.0)

		-- Subtle idle/stalking abdomen breathing heave + scuttle bob + deep pre-pounce wind-up coil (-0.68 Y, +0.24 Z draw)
		local idleBreathSin = math.sin(entry.spiderBreathPhase)
		local idleBreathY = idleBreathSin * 0.044 * (1.0 - coil * 0.5)
		local idleBreathPitch = idleBreathSin * math.rad(1.9) * (1.0 - math.min(1, ms * 0.6))
		local bobY = (math.abs(sinG) * 0.20 - 0.05) * ms + idleBreathY
		local surgeZ = -sin2G * 0.09 * ms + 0.24 * coil + 0.16 * threat - (if isStriking then 0.32 else 0.0)
		local coilTrembleX = math.sin(now * 34.0) * 0.028 * math.max(coil, threat * 0.75)
		bodyOffset = Vector3.new(
			cosG * 0.07 * ms + coilTrembleX,
			bobY + (SPIDER_COIL_CROUCH_Y - 0.03) * coil + 0.22 * threat,
			surgeZ
		)

		bodyPitch = -math.rad(4.2) * math.min(1, ms)
			+ idleBreathPitch
			+ sin2G * math.rad(3.8) * ms
			+ entry.pounceBlend * math.rad(16)
			+ entry.spiderSlopePitch
			- math.rad(10.5) * coil
			+ math.rad(15.5) * threat
			- (if isStriking then math.rad(10.5) else 0)
		bodyRoll = sinG * math.rad(6.8) * ms + entry.spiderTurnBank
		bodyYaw = cosG * math.rad(4.6) * ms

		if #entry.spiderLegs > 0 then
			local legEase = math.min(1, dt * 26.0)
			local yawStrideBias = math.clamp(entry.smoothedYawRate * 0.085, -0.35, 0.35)

			for _, leg in ipairs(entry.spiderLegs) do
				-- Alternating Tetrapod Stance-and-Swing Foot-Planting IK Cycle:
				--   Group A (legs 1, 4, 5, 8) & Group B (legs 2, 3, 6, 7) alternate 60% grounded stance / 40% parabolic swing!
				local u = (entry.gaitCycle + leg.cycleOffset) % 1.0
				local sideTurnScale = math.clamp(1.0 - leg.sideSign * yawStrideBias, 0.55, 1.45)
				local strideAmp = SPIDER_SWEEP_AMP * ms * sideTurnScale

				local walkSweep: number
				local walkLift: number
				local walkKnee: number

				if u <= SPIDER_STANCE_DUTY then
					-- STANCE PHASE: Claw planted on asphalt, pushing linearly backward parallel to ground at ground velocity!
					local stanceT = u / SPIDER_STANCE_DUTY
					walkSweep = strideAmp * (1.0 - 2.0 * stanceT)
					-- Planar 2-bone IK foreshortening compensation keeps planted foot level with ground plane
					local foreshorten = 1.0 - math.cos(walkSweep)
					walkLift = foreshorten * math.rad(14.0) * math.min(1, ms)
					walkKnee = -math.sin(stanceT * math.pi) * math.rad(6.5) * math.min(1, ms)
				else
					-- SWING PHASE: Parabolic step arc math.sin(swingPhase * math.pi) lifting knee & claw cleanly forward!
					local swingPhase = (u - SPIDER_STANCE_DUTY) / (1.0 - SPIDER_STANCE_DUTY)
					local smoothSwing = swingPhase * swingPhase * (3.0 - 2.0 * swingPhase)
					local stepArc = math.sin(swingPhase * math.pi)
					local reachExt = math.sin((swingPhase - 0.32) * math.pi) * math.rad(14.0)

					walkSweep = -strideAmp + 2.0 * strideAmp * smoothSwing
					walkLift = stepArc * SPIDER_LIFT_AMP * ms
					walkKnee = (-stepArc * SPIDER_KNEE_FLEX_AMP + reachExt) * ms
				end

				-- Femur lift flare during crouch-coil so arched knees tower menacingly over the -0.65 crouched body
				local coilSweep = if leg.pairIndex == 1
					then math.rad(22)
					elseif leg.pairIndex >= 3 then -math.rad(20)
					else 0
				local isFrontPair = (leg.legIndex == 1 or leg.legIndex == 2 or leg.pairIndex == 1)
				local strikeSweep = if isStriking and isFrontPair then math.rad(34) else 0
				local strikeLift = if isStriking and isFrontPair then -math.rad(12) else 0

				local baseBlend = math.clamp(1.0 - coil - threat, 0.0, 1.0)
				local goalSweep = walkSweep * baseBlend + coilSweep * coil + strikeSweep
				local goalLift = walkLift * baseBlend + SPIDER_COIL_FEMUR_LIFT * coil + strikeLift
				local goalKnee = walkKnee * baseBlend + SPIDER_COIL_TIBIA_FLEX * coil

				-- Menacing Threat Display on AttackState == "Telegraph":
				--   Front 2 arachnid legs (1 and 2) rear high in the air while legs 3..8 brace wide on the ground!
				if threat > 0.005 then
					if isFrontPair then
						local waveWiggle = math.sin(now * 13.5 + leg.legIndex * 1.75) * math.rad(7.0)
						goalSweep += (SPIDER_THREAT_FRONT_SWEEP + waveWiggle * 0.45) * threat
						goalLift += (SPIDER_THREAT_FRONT_LIFT + waveWiggle) * threat
						goalKnee += (SPIDER_THREAT_FRONT_KNEE + waveWiggle * 0.65) * threat
					else
						local braceSweep = if leg.pairIndex == 2
							then math.rad(10)
							elseif leg.pairIndex == 3 then -math.rad(14)
							else -math.rad(24)
						goalSweep += braceSweep * threat
						goalLift += math.rad(16) * threat
						goalKnee += -math.rad(22) * threat
					end
				end

				leg.curSweep += (goalSweep - leg.curSweep) * legEase
				leg.curLift += (goalLift - leg.curLift) * legEase
				leg.curKnee += (goalKnee - leg.curKnee) * legEase
			end
		end

		if isStriking then
			-- Rapid predatory mandible snap bite cycle during attacks!
			targetMandibleYaw = math.rad(13) + math.sin(now * 44.0) * math.rad(26)
			mandibleLerpRate = 38.0
		elseif threat > 0.05 or coil > 0.05 then
			-- Quivering wide-open fangs during Telegraph threat display / PounceWindup
			local alertAmt = math.clamp(math.max(threat, coil), 0, 1)
			local idlePinch = math.rad(9) + math.sin(entry.gaitPhase * 1.5) * (math.rad(7) + math.rad(9) * math.min(1, ms))
			local windupFang = math.rad(36) + math.sin(now * 32.0) * math.rad(6)
			targetMandibleYaw = idlePinch * (1.0 - alertAmt) + windupFang * alertAmt
			mandibleLerpRate = 28.0
		else
			-- Organic predatory chelicerae twitch when idle/stalking + rhythmic pinch while scuttling
			local twitchSpike = math.pow(math.max(0, math.sin(now * 2.85 + entry.spiderBreathPhase * 0.37)), 6)
			local pinchAmp = math.rad(5.5) + math.rad(8.5) * math.min(1, ms)
			targetMandibleYaw = math.rad(8.5) + math.sin(entry.gaitPhase * 1.5) * pinchAmp + twitchSpike * math.rad(14.5)
			mandibleLerpRate = 22.0
		end
	end

	-- Apply carapace offset + pitch/yaw/roll + hit flinch
	local bodyWeld = entry.spiderBodyWeld
	if bodyWeld and bodyWeld.Parent then
		local restB = alienRestOf(bodyWeld)
		local totalPitch = bodyPitch + entry.spiderHitPitch
		local totalRoll = bodyRoll + entry.spiderHitRoll
		bodyWeld.C0 = CFrame.new(restB.Position + bodyOffset)
			* CFrame.Angles(totalPitch, bodyYaw, totalRoll)
			* restB.Rotation
	end

	-- Apply solved joint rotations to all 6 femur + tibia weld pairs
	for _, leg in ipairs(entry.spiderLegs) do
		local fWeld = leg.femurWeld
		if fWeld and fWeld.Parent then
			local restF = alienRestOf(fWeld)
			local sweepRot = CFrame.Angles(0, leg.sideSign * leg.curSweep, 0)
			local liftRot = CFrame.fromAxisAngle(leg.liftAxisInRoot, leg.curLift)
			fWeld.C0 = CFrame.new(restF.Position) * sweepRot * liftRot * restF.Rotation
		end

		local tWeld = leg.tibiaWeld
		if tWeld and tWeld.Parent then
			local restT = alienRestOf(tWeld)
			local kneeRot = CFrame.fromAxisAngle(leg.tibiaLiftAxis, leg.curKnee)
			tWeld.C0 = CFrame.new(restT.Position) * kneeRot * restT.Rotation
		end
	end

	-- Apply mandible pincer welds (Left opens +Y yaw, Right opens -Y yaw)
	entry.curMandibleYaw += (targetMandibleYaw - entry.curMandibleYaw) * math.min(1, dt * mandibleLerpRate)
	local mandL = entry.mandibleL
	if mandL and mandL.Parent then
		local restML = alienRestOf(mandL)
		mandL.C0 = CFrame.new(restML.Position) * CFrame.Angles(0, entry.curMandibleYaw, 0) * restML.Rotation
	end
	local mandR = entry.mandibleR
	if mandR and mandR.Parent then
		local restMR = alienRestOf(mandR)
		mandR.C0 = CFrame.new(restMR.Position) * CFrame.Angles(0, -entry.curMandibleYaw, 0) * restMR.Rotation
	end

	if entry.tagRemoved and entry.curlBlend >= 1 then
		return true
	end
	return false
end

--------------------------------------------------------------------------------
-- TASK 3: 60 FPS R15 Monster Predatory Tracking (90 Studs), Speed/Turn Kinematics,
--         AttackState Telegraphs, Claw-Slash Trails, SpitWindup Pulse & Stomp Tremors
--------------------------------------------------------------------------------
local function triggerR15Frame0HitFlinchIfNeeded(entry: AlienAnimEntry, playerTarget: Vector3): boolean
	if not detectBulletHitEvent(entry) then
		return false
	end

	local refPart = entry.torso or entry.root
	if not refPart or not refPart.Parent then
		return false
	end

	local rawImpulse = entry.model:GetAttribute("LastHitImpulse")
	local hitDirWorld: Vector3
	local impScale = 1.0
	if typeof(rawImpulse) == "Vector3" and rawImpulse.Magnitude > 0.001 then
		local mag = rawImpulse.Magnitude
		hitDirWorld = rawImpulse / mag
		impScale = math.clamp(0.88 + math.log(1 + mag) * 0.14, 0.88, 1.45)
	else
		local away = refPart.Position - playerTarget
		hitDirWorld = if away.Magnitude > 0.01 then away.Unit else Vector3.new(0, 0, 1)
	end

	local localDir = refPart.CFrame:VectorToObjectSpace(hitDirWorld)
	local carry = if entry.flinchTimer > 0.02 then (entry.flinchLocalVec * 0.30) else Vector3.zero
	local combined = localDir * impScale + carry
	if combined.Magnitude > 1.55 then
		combined = combined.Unit * 1.55
	end

	entry.flinchLocalVec = combined
	entry.flinchTimer = R15_FLINCH_DURATION
	return true
end

local function estimateWalkerGroundY(entry: AlienAnimEntry, root: BasePart): number
	local lf = entry.leftFootPart
	local rf = entry.rightFootPart
	if lf and lf.Parent and rf and rf.Parent then
		local ly = lf.Position.Y - lf.Size.Y * 0.5
		local ry = rf.Position.Y - rf.Size.Y * 0.5
		return math.min(ly, ry)
	elseif lf and lf.Parent then
		return lf.Position.Y - lf.Size.Y * 0.5
	elseif rf and rf.Parent then
		return rf.Position.Y - rf.Size.Y * 0.5
	end
	return root.Position.Y - math.max(2.6 * entry.rigScale, root.Size.Y * 0.5)
end

local function findNearestCombatTargetEyePos(originPos: Vector3, fallbackTarget: Vector3): (Vector3, number)
	local bestPos = fallbackTarget
	local dFallback = fallbackTarget - originPos
	local bestDistSq = dFallback.X * dFallback.X + dFallback.Y * dFallback.Y + dFallback.Z * dFallback.Z
	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		if char then
			local hrp = char:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				local eye = hrp.Position + Vector3.new(0, 1.45, 0)
				local dp = eye - originPos
				local dSq = dp.X * dp.X + dp.Y * dp.Y + dp.Z * dp.Z
				if dSq < bestDistSq then
					bestDistSq = dSq
					bestPos = eye
				end
			end
		end
	end
	return bestPos, bestDistSq
end

local function computeR15ProceduralDeltas(
	entry: AlienAnimEntry,
	dt: number,
	playerTarget: Vector3,
	playerGroundFocus: Vector3,
	advanceTimers: boolean,
	now: number
)
	local model = entry.model
	if model:GetAttribute("AlienRagdolled") == true or model:GetAttribute("Destroyed") == true then
		resetR15ProceduralTransforms(entry)
		return
	end
	local root = entry.root
	if not root or not root.Parent then
		return
	end

	-- Detect frame-0 bullet impact immediately
	local justHitFrame0 = triggerR15Frame0HitFlinchIfNeeded(entry, playerTarget)

	local rootCF = root.CFrame
	local pos = rootCF.Position
	local arch = tostring(model:GetAttribute("AlienArchetype") or entry.archetype)
	entry.archetype = arch
	local isTitanBoss = (arch == "OverlordTitanBoss") or (model:GetAttribute("IsMissionBoss") == true)
	local isHeavyJuggernaut = isTitanBoss or (arch == "GoliathBrute") or (arch == "CyberMech")
	local attackState = tostring(model:GetAttribute("AttackState") or "Idle")

	-- Predatory head lead-tracking toward nearest combat target AND movement/turn heading before torso finishes turning!
	local refHead = entry.headPart or entry.torso or root
	local nearestTargetPos, distSq = findNearestCombatTargetEyePos(refHead.Position, playerTarget)
	local toTarget = nearestTargetPos - refHead.Position

	local goalHeadYaw = 0
	local goalHeadPitch = 0
	local turnLeadYaw = math.clamp(entry.smoothedYawRate * 0.24, -math.rad(26), math.rad(26))
	if distSq <= R15_TRACK_RADIUS_SQ and distSq > 0.25 then
		local localToTarget = rootCF:VectorToObjectSpace(toTarget)
		local horizDist = math.sqrt(localToTarget.X * localToTarget.X + localToTarget.Z * localToTarget.Z)
		local rawTargetYaw = math.atan2(-localToTarget.X, -localToTarget.Z) * 0.86
		goalHeadYaw = math.clamp(rawTargetYaw + turnLeadYaw * 0.55, -R15_MAX_HEAD_YAW, R15_MAX_HEAD_YAW)
		goalHeadPitch = math.clamp(math.atan2(localToTarget.Y, math.max(horizDist, 0.5)), -R15_MAX_HEAD_PITCH, R15_MAX_HEAD_PITCH)
	else
		-- When patrolling outside combat lock radius, lead head into movement vector & turn rate before torso completes turn
		local speedFlat = entry.velXZ.Magnitude
		if speedFlat > 1.2 then
			local localVelDir = rootCF:VectorToObjectSpace(entry.velXZ / speedFlat)
			local velHeadingYaw = math.atan2(-localVelDir.X, -localVelDir.Z) * 0.72
			goalHeadYaw = math.clamp(velHeadingYaw + turnLeadYaw, -R15_MAX_HEAD_YAW, R15_MAX_HEAD_YAW)
		else
			goalHeadYaw = turnLeadYaw
		end
	end

	if advanceTimers then
		-- 1. Measure real horizontal velocity (velXZ.Magnitude) from root.AssemblyLinearVelocity and turn yawRate
		local newVelXZ, newVelY = sampleAlienRootVelocity(entry, root, dt)
		entry.velXZ = newVelXZ
		entry.velY = newVelY

		local speedXZ = newVelXZ.Magnitude
		local lookVec = rootCF.LookVector
		local flatLook = Vector3.new(lookVec.X, 0, lookVec.Z)
		local rawYawRate = 0
		if flatLook.Magnitude > 0.01 then
			local unitLook = flatLook.Unit
			if entry.lastLookXZ then
				local crossY = entry.lastLookXZ:Cross(unitLook).Y
				local dotXZ = math.clamp(entry.lastLookXZ:Dot(unitLook), -1, 1)
				rawYawRate = math.atan2(crossY, dotXZ) / dt
			end
			entry.lastLookXZ = unitLook
		end
		entry.smoothedYawRate += (rawYawRate - entry.smoothedYawRate) * math.min(1, dt * 10.0)

		-- Drive segmented AlienTailWhipWeld (S-curve speed sway, yaw counter-bank & +48 deg scorpion strike curl/snap)
		stepAlienTailWhip(entry, dt, speedXZ, attackState, now)

		-- Match procedural walker stride frequency proportionally to actual horizontal speed + pivot footwork (speed / strideLength)
		local pivotFootSpeed = math.abs(entry.smoothedYawRate) * 1.35 * math.clamp(entry.rigScale, 0.85, 1.8)
		local effectiveWalkerSpeed = speedXZ + pivotFootSpeed * 0.55
		local walkerStrideLen = (if isHeavyJuggernaut then 6.3 else 5.1) * math.clamp(entry.rigScale, 0.82, 1.9)
		entry.walkerStrideCycle = (entry.walkerStrideCycle + (effectiveWalkerSpeed * dt) / walkerStrideLen) % 1.0

		-- Dynamically scale walk/run AnimationTrack speed 1:1 with effective ground + pivot speed (zero ice-skating!)
		-- and wire AlienHunchedPredatorStalk / AlienFeralLeapCombo tracks cleanly when appropriate
		local animator = entry.animator
		if not animator or not animator.Parent then
			local h = model:FindFirstChildOfClass("Humanoid") or model:FindFirstChildWhichIsA("Humanoid", true)
			animator = if h then h:FindFirstChildOfClass("Animator") else nil
			entry.animator = animator
		end
		if animator then
			local referenceStrideSpeed = if isHeavyJuggernaut
				then (11.2 * math.clamp(entry.rigScale * 0.58, 0.85, 2.25))
				else (14.6 * math.clamp(entry.rigScale, 0.82, 1.38))
			local strideTrackSpeed = if effectiveWalkerSpeed < 0.30
				then 0.05
				else math.clamp(effectiveWalkerSpeed / math.max(1.0, referenceStrideSpeed), 0.18, 2.45)

			local hasAnyMovementTrack = false
			local hasHighActionTrack = false
			for _, trk in ipairs(animator:GetPlayingAnimationTracks()) do
				local prio = trk.Priority
				if trk.Looped and (prio == Enum.AnimationPriority.Movement or prio == Enum.AnimationPriority.Core or prio == Enum.AnimationPriority.Idle) then
					hasAnyMovementTrack = true
					if math.abs(trk.Speed - strideTrackSpeed) > 0.03 then
						pcall(function()
							trk:AdjustSpeed(strideTrackSpeed)
						end)
					end
				elseif prio == Enum.AnimationPriority.Action3 or prio == Enum.AnimationPriority.Action4 then
					if trk ~= entry.feralLeapTrack then
						hasHighActionTrack = true
					end
				end
			end

			if not hasAnyMovementTrack and not isHeavyJuggernaut and effectiveWalkerSpeed > 0.45 then
				if not entry.stalkTrack then
					local okStalk, loadedStalk = pcall(function()
						local a = Instance.new("Animation")
						a.AnimationId = ANIM_ALIEN_HUNCHED_PREDATOR_STALK
						local t = animator:LoadAnimation(a)
						a:Destroy()
						return t
					end)
					if okStalk and loadedStalk then
						loadedStalk.Priority = Enum.AnimationPriority.Movement
						loadedStalk.Looped = true
						entry.stalkTrack = loadedStalk
					end
				end
				if entry.stalkTrack and not entry.stalkTrack.IsPlaying then
					pcall(function()
						entry.stalkTrack:Play(0.20, 0.90, strideTrackSpeed)
					end)
				end
			end

			local enteringFeralAttack = (attackState == "Lunge" or attackState == "Attack")
				and (entry.prevAttackState ~= "Lunge" and entry.prevAttackState ~= "Attack")
			if enteringFeralAttack and not hasHighActionTrack and not isHeavyJuggernaut then
				if not entry.feralLeapTrack then
					local okLeap, loadedLeap = pcall(function()
						local a = Instance.new("Animation")
						a.AnimationId = ANIM_ALIEN_FERAL_LEAP_COMBO
						local t = animator:LoadAnimation(a)
						a:Destroy()
						return t
					end)
					if okLeap and loadedLeap then
						loadedLeap.Priority = Enum.AnimationPriority.Action3
						loadedLeap.Looped = false
						entry.feralLeapTrack = loadedLeap
					end
				end
				if entry.feralLeapTrack then
					pcall(function()
						entry.feralLeapTrack:Play(0.12, 0.92, 1.05)
					end)
				end
			end
		end

		-- Forward predator spine lean (8..16 deg proportional to chase speed) & coordinated banking roll into sharp turns
		local overheatLean = if attackState == "Overheated" then -math.rad(19.0) else 0
		local chaseRatio = math.clamp((speedXZ - 1.2) / 16.8, 0.0, 1.0)
		local moveGate = math.clamp(speedXZ / 1.8, 0.0, 1.0)
		local predatorChaseLean = -math.rad(8.0 + 8.0 * chaseRatio) * moveGate
		local goalSpeedLean = predatorChaseLean + overheatLean
		local goalTurnBank = math.clamp(
			entry.smoothedYawRate * 0.068 + speedXZ * entry.smoothedYawRate * 0.0042,
			-math.rad(13.5),
			math.rad(13.5)
		)
		local kinEase = math.min(1, dt * 9.5)
		entry.r15SpeedLean += (goalSpeedLean - entry.r15SpeedLean) * kinEase
		entry.r15TurnBank += (goalTurnBank - entry.r15TurnBank) * kinEase

		-- 2. AttackState pose blends (supporting both Wave 15 & Wave 18 "Telegraph" | "Lunge" | "Attack" states)
		local isWindupOrTelegraph = (attackState == "Windup") or (attackState == "Telegraph")
		local isStrikeOrAttack = (attackState == "Strike") or (attackState == "Lunge") or (attackState == "Attack")
		local wasStrikeOrAttack = (entry.prevAttackState == "Strike")
			or (entry.prevAttackState == "Lunge")
			or (entry.prevAttackState == "Attack")

		local teleEaseFast = math.min(1, dt * 16.0)
		local teleEaseMed = math.min(1, dt * 12.0)
		entry.windupBlend += ((if isWindupOrTelegraph then 1 else 0) - entry.windupBlend) * teleEaseMed
		entry.slamWindupBlend += ((if attackState == "SlamWindup" then 1 else 0) - entry.slamWindupBlend) * teleEaseMed
		entry.strikeBlend += ((if isStrikeOrAttack then 1 else 0) - entry.strikeBlend) * teleEaseFast
		entry.spitWindupBlend += ((if (attackState == "SpitWindup" or attackState == "MegaBeam") then 1 else 0) - entry.spitWindupBlend) * teleEaseMed
		entry.roarBlend += ((if (attackState == "Roar" or attackState == "MegaBeam") then 1 else 0) - entry.roarBlend) * math.min(1, dt * 9.0)

		-- 3. AttackState client-local VFX & core light telegraphs
		local groundY = estimateWalkerGroundY(entry, root)

		if isWindupOrTelegraph or attackState == "SlamWindup" then
			local enteringWindup = (entry.prevAttackState ~= attackState)
			if enteringWindup or (now - entry.lastWindupFxAt) >= 0.34 then
				entry.lastWindupFxAt = now
				if not entry.leftClawPart and not entry.rightClawPart then
					resolveMonsterGlowAndAccessories(entry, root)
				end
				spawnWindupClawSheenAndSwirl(
					rootCF,
					groundY,
					entry.leftClawPart,
					entry.rightClawPart,
					entry.rigScale,
					entry.glowColor,
					(attackState == "SlamWindup") or isHeavyJuggernaut
				)
			end
		end

		if isStrikeOrAttack and not wasStrikeOrAttack then
			if (now - entry.lastSlashFxAt) > 0.12 then
				entry.lastSlashFxAt = now
				if not entry.leftClawPart and not entry.rightClawPart then
					resolveMonsterGlowAndAccessories(entry, root)
				end
				spawnTwinCrescentClawSlashTrails(
					rootCF,
					entry.leftClawPart,
					entry.rightClawPart,
					entry.rigScale,
					entry.glowColor
				)
			end
			if entry.prevAttackState == "SlamWindup" or isHeavyJuggernaut then
				local slamPos = Vector3.new(pos.X, groundY, pos.Z) + rootCF.LookVector * (1.2 * entry.rigScale)
				spawnHeavyFootstepDustRing(slamPos, entry.rigScale * 1.15, isTitanBoss)
				emitMonsterStompTremor(pos, playerGroundFocus, if isTitanBoss then 0.40 else 0.28, now)
			end
		end

		local shouldPulseCore = (attackState == "SpitWindup")
			or (attackState == "MegaBeam")
			or (attackState == "Overheated")
		local pulseHigh = if attackState == "MegaBeam" or attackState == "Overheated" then 5.2 else 3.6
		pulseEntryCoreLights(entry, shouldPulseCore, now, 1.6, pulseHigh)

		-- 4. Heavy Juggernaut / Boss Footstep Dust & Proximity Camera Tremor (~1.85 Hz while moving)
		if isHeavyJuggernaut and speedXZ > 1.65 then
			local stepHz = STOMP_CADENCE_HZ * math.clamp(0.85 + speedXZ / 26.0, 0.88, 1.22)
			entry.stompPhase += dt * stepHz
			if entry.stompPhase >= 1.0 then
				entry.stompPhase -= math.floor(entry.stompPhase)
				entry.stompFootSide = -entry.stompFootSide

				local footPart = if entry.stompFootSide < 0 then entry.leftFootPart else entry.rightFootPart
				local footGroundPos: Vector3
				if footPart and footPart.Parent then
					footGroundPos = Vector3.new(footPart.Position.X, groundY, footPart.Position.Z)
				else
					local lat = rootCF.RightVector * (entry.stompFootSide * 0.95 * entry.rigScale)
					footGroundPos = Vector3.new(pos.X + lat.X, groundY, pos.Z + lat.Z)
				end

				spawnHeavyFootstepDustRing(footGroundPos, entry.rigScale, isTitanBoss)
				emitMonsterStompTremor(pos, playerGroundFocus, if isTitanBoss then 0.34 else 0.23, now)
			end
		end

		entry.prevAttackState = attackState

		-- 5. Advance fast head lead-tracking (14.5/s), smooth upper-torso waist follow (6.2/s), breathing, mandible twitch & flinch
		local headLeadEase = math.min(1, dt * 14.5)
		local waistLagEase = math.min(1, dt * 6.2)
		entry.headYaw += (goalHeadYaw - entry.headYaw) * headLeadEase
		entry.headPitch += (goalHeadPitch - entry.headPitch) * headLeadEase
		entry.waistYaw += (goalHeadYaw * R15_WAIST_YAW_RATIO - entry.waistYaw) * waistLagEase
		entry.waistPitch += (goalHeadPitch * 0.28 - entry.waistPitch) * waistLagEase
		local breathOmega = R15_BREATH_OMEGA * (1.0 + math.clamp(speedXZ / 22.0, 0.0, 0.55))
		entry.breathPhase = (entry.breathPhase + dt * breathOmega) % (math.pi * 2)

		-- Articulated walker twin lower mandibles: subtle idle/stalking twitch, wide wind-up hiss, and rapid lunge bite snap
		if not entry.walkerMandibleL and not entry.walkerMandibleR and entry.bindRetries < 8 and now >= entry.nextBindAt then
			entry.walkerMandibleL = findDescendantJoint6D(model, "AlienMandibleWeld_L")
			entry.walkerMandibleR = findDescendantJoint6D(model, "AlienMandibleWeld_R")
			if entry.walkerMandibleL then
				alienRestOf(entry.walkerMandibleL)
			end
			if entry.walkerMandibleR then
				alienRestOf(entry.walkerMandibleR)
			end
		end
		if entry.walkerMandibleL or entry.walkerMandibleR then
			local mandGoalYaw: number
			local mandRate: number
			if isStrikeOrAttack then
				mandGoalYaw = math.rad(12) + math.sin(now * 42.0) * math.rad(22)
				mandRate = 36.0
			elseif isWindupOrTelegraph or attackState == "SlamWindup" or attackState == "SpitWindup" or attackState == "Roar" then
				mandGoalYaw = math.rad(30) + math.sin(now * 31.0) * math.rad(6)
				mandRate = 26.0
			else
				local twitchPulse = math.pow(math.max(0, math.sin(now * 2.95 + entry.breathPhase * 0.41)), 6)
				local breathMand = (0.5 + 0.5 * math.sin(entry.breathPhase)) * math.rad(4.5)
				mandGoalYaw = math.rad(5.5) + breathMand + twitchPulse * math.rad(14.0)
				mandRate = 20.0
			end
			entry.curWalkerMandibleYaw += (mandGoalYaw - entry.curWalkerMandibleYaw) * math.min(1, dt * mandRate)
		end

		if entry.flinchTimer > 0 and not justHitFrame0 then
			entry.flinchTimer = math.max(0, entry.flinchTimer - dt)
		end
	end

	-- Apply articulated walker lower mandibles (AlienMandibleWeld_L opens +Y yaw, AlienMandibleWeld_R opens -Y yaw)
	if entry.walkerMandibleL and entry.walkerMandibleL.Parent then
		local restWL = alienRestOf(entry.walkerMandibleL)
		entry.walkerMandibleL.C0 = CFrame.new(restWL.Position)
			* CFrame.Angles(0, entry.curWalkerMandibleYaw, 0)
			* restWL.Rotation
	end
	if entry.walkerMandibleR and entry.walkerMandibleR.Parent then
		local restWR = alienRestOf(entry.walkerMandibleR)
		entry.walkerMandibleR.C0 = CFrame.new(restWR.Position)
			* CFrame.Angles(0, -entry.curWalkerMandibleYaw, 0)
			* restWR.Rotation
	end

	-- 0.20s damped spring bullet-recoil envelope (peaks at 1.0 on exact frame 0)
	local flinchEnv = 0
	if entry.flinchTimer > 0 then
		local u = math.clamp(1.0 - (entry.flinchTimer / R15_FLINCH_DURATION), 0, 1)
		flinchEnv = (1.0 - u) * math.exp(-3.6 * u) * math.cos(8.5 * u)
	end

	local fx = entry.flinchLocalVec * flinchEnv
	local breathSin = math.sin(entry.breathPhase)
	local breathRibHeaveY = breathSin * 0.058 * math.clamp(entry.rigScale, 0.85, 1.75)
	local breathRibPitch = breathSin * math.rad(2.9)
	local sprintCrouchDropY = -math.clamp((-entry.r15SpeedLean) / math.rad(16.0), 0, 1) * 0.095
	local waistTrackYaw = entry.waistYaw
	local waistTrackPitch = entry.waistPitch
	-- Head carries the lead difference (headYaw - waistYaw) so gaze snaps onto prey before torso completes turn
	local neckLeadYaw = entry.headYaw - waistTrackYaw
	local neckLeadPitch = entry.headPitch - waistTrackPitch
	local baseHunchPitch = -math.rad(4.2)
	local hunchPitch = baseHunchPitch + breathRibPitch + entry.r15SpeedLean + waistTrackPitch
	local hunchRoll = math.cos(entry.breathPhase * 0.5) * math.rad(1.5) + entry.r15TurnBank

	-- AttackState biomechanical additive pose angles across Waist, Neck, Shoulders & Hind-Leg Lunge Coil
	local wWind = entry.windupBlend
	local wSlam = entry.slamWindupBlend
	local wStrike = entry.strikeBlend
	local wSpit = entry.spitWindupBlend
	local wRoar = entry.roarBlend
	local coilTotal = math.clamp(wWind + wSlam * 0.85, 0, 1.2)

	local spitThrob = math.sin(now * 24.0) * wSpit
	local roarVibrato = math.sin(now * 34.0) * wRoar
	local coilQuiver = math.sin(now * 30.0) * coilTotal

	local teleWaistPitch = wWind * math.rad(16)
		+ wSlam * math.rad(24)
		- wStrike * math.rad(25)
		+ wSpit * (math.rad(13) + spitThrob * math.rad(3))
		+ wRoar * math.rad(10)
	local teleWaistYaw = wWind * math.rad(12) - wStrike * math.rad(10) + coilQuiver * math.rad(1.6)
	local teleWaistLiftY = breathRibHeaveY
		+ sprintCrouchDropY
		- wWind * 0.18
		- wSlam * 0.12
		- wStrike * 0.08
		+ wRoar * 0.08

	-- Neck counter-compensates hunched spine & ribcage heave so predatory optic visor stays locked on target!
	local teleNeckPitch = -baseHunchPitch * 0.65
		- entry.r15SpeedLean * 0.64
		- breathRibPitch * 0.55
		- wWind * math.rad(10)
		- wSlam * math.rad(12)
		+ wStrike * math.rad(10)
		+ wSpit * (math.rad(15) + spitThrob * math.rad(4))
		+ wRoar * (math.rad(21) + roarVibrato * math.rad(2.2))
	local teleNeckYaw = roarVibrato * math.rad(3.0)

	-- Fallback non-Humanoid walker support
	if entry.kind == "FallbackWalker" then
		if entry.fallbackTorsoWeld and entry.fallbackTorsoWeld.Parent then
			local restFT = alienRestOf(entry.fallbackTorsoWeld)
			entry.fallbackTorsoWeld.C0 = restFT
				* CFrame.new(fx.X * 0.14, teleWaistLiftY, fx.Z * 0.18 + coilTotal * 0.16 - wStrike * 0.20)
				* CFrame.Angles(hunchPitch + teleWaistPitch + fx.Z * math.rad(22), waistTrackYaw + teleWaistYaw, hunchRoll - fx.X * math.rad(15))
		end
		if entry.fallbackHeadWeld and entry.fallbackHeadWeld.Parent then
			local restFH = alienRestOf(entry.fallbackHeadWeld)
			entry.fallbackHeadWeld.C0 = restFH
				* CFrame.Angles(neckLeadPitch + teleNeckPitch + fx.Z * math.rad(24), neckLeadYaw + teleNeckYaw, -fx.X * math.rad(16))
		end
		entry.hasProceduralPose = true
		return
	end

	-- Waist (preserving base C0 cleanly via Transform delta): breathing + 8..16 deg chase lean + wind-up crouch coil + torso tracking
	if entry.waistSlot then
		local wPitch = hunchPitch + teleWaistPitch + fx.Z * math.rad(23)
		local wYaw = waistTrackYaw + teleWaistYaw - fx.X * math.rad(12)
		local wRoll = hunchRoll - fx.X * math.rad(16)
		local wJolt = Vector3.new(
			fx.X * 0.14 + coilQuiver * 0.018,
			math.clamp(fx.Y * 0.08 + teleWaistLiftY, -0.28, 0.28),
			fx.Z * 0.18 + coilTotal * 0.16 - wStrike * 0.22
		)
		entry.waistSlot.delta = CFrame.new(wJolt) * CFrame.Angles(wPitch, wYaw, wRoll)
	end

	-- Neck (preserving base C0 cleanly via Transform delta): fast lead-tracking gaze lock + crouch compensation + frame-0 whip
	if entry.neckSlot then
		local nPitch = neckLeadPitch + teleNeckPitch + fx.Z * math.rad(27) - math.clamp(fx.Y * math.rad(10), -math.rad(12), math.rad(12))
		local nYaw = neckLeadYaw + teleNeckYaw - fx.X * math.rad(11)
		local nRoll = -fx.X * math.rad(18) - entry.r15TurnBank * 0.35
		entry.neckSlot.delta = CFrame.Angles(nPitch, nYaw, nRoll)
	end

	-- LeftShoulder & RightShoulder: 1.8 Hz subtle rib-flare breathing + Windup/SlamWindup flare + Strike sweep + flinch
	local absFlinch = math.abs(flinchEnv)
	local ribShoulderRoll = math.sin(entry.breathPhase - 0.35) * math.rad(2.1)
	local hasShoulderTelegraph = (wWind + wSlam + wStrike + wSpit + wRoar) > 0.002

	if entry.leftShoulderSlot then
		if absFlinch > 0.001 or hasShoulderTelegraph or math.abs(ribShoulderRoll) > 0.001 then
			local sideMult = if entry.flinchLocalVec.X > 0 then 1.35 else 0.85
			local lsPitch = -fx.Z * math.rad(25) * sideMult
				+ wWind * math.rad(36)
				+ wSlam * math.rad(68)
				- wStrike * math.rad(42)
				+ wSpit * math.rad(16)
				+ wRoar * math.rad(18)
			local lsYaw = -fx.X * math.rad(10) - wWind * math.rad(14) + wStrike * math.rad(22)
			local lsRoll = -ribShoulderRoll
				- absFlinch * math.rad(16) * sideMult
				- fx.X * math.rad(8)
				- wWind * math.rad(34)
				- wSlam * math.rad(40)
				+ wStrike * math.rad(18)
				- wSpit * math.rad(14)
				- wRoar * math.rad(30)
			entry.leftShoulderSlot.delta = CFrame.Angles(lsPitch, lsYaw, lsRoll)
		else
			entry.leftShoulderSlot.delta = CFrame.identity
		end
	end

	if entry.rightShoulderSlot then
		if absFlinch > 0.001 or hasShoulderTelegraph or math.abs(ribShoulderRoll) > 0.001 then
			local sideMult = if entry.flinchLocalVec.X < 0 then 1.35 else 0.85
			local rsPitch = -fx.Z * math.rad(25) * sideMult
				+ wWind * math.rad(44)
				+ wSlam * math.rad(68)
				- wStrike * math.rad(44)
				+ wSpit * math.rad(16)
				+ wRoar * math.rad(18)
			local rsYaw = -fx.X * math.rad(10) + wWind * math.rad(16) - wStrike * math.rad(22)
			local rsRoll = ribShoulderRoll
				+ absFlinch * math.rad(16) * sideMult
				- fx.X * math.rad(8)
				+ wWind * math.rad(36)
				+ wSlam * math.rad(40)
				- wStrike * math.rad(18)
				+ wSpit * math.rad(14)
				+ wRoar * math.rad(30)
			entry.rightShoulderSlot.delta = CFrame.Angles(rsPitch, rsYaw, rsRoll)
		else
			entry.rightShoulderSlot.delta = CFrame.identity
		end
	end

	if entry.leftElbowSlot then
		if absFlinch > 0.001 or hasShoulderTelegraph then
			local lePitch = absFlinch * math.rad(20)
				+ wWind * math.rad(28)
				+ wSlam * math.rad(34)
				- wStrike * math.rad(22)
				+ wSpit * math.rad(20)
				+ wRoar * math.rad(14)
			entry.leftElbowSlot.delta = CFrame.Angles(lePitch, 0, -fx.X * math.rad(10))
		else
			entry.leftElbowSlot.delta = CFrame.identity
		end
	end

	if entry.rightElbowSlot then
		if absFlinch > 0.001 or hasShoulderTelegraph then
			local rePitch = absFlinch * math.rad(20)
				+ wWind * math.rad(30)
				+ wSlam * math.rad(34)
				- wStrike * math.rad(24)
				+ wSpit * math.rad(20)
				+ wRoar * math.rad(14)
			entry.rightElbowSlot.delta = CFrame.Angles(rePitch, 0, -fx.X * math.rad(10))
		else
			entry.rightElbowSlot.delta = CFrame.identity
		end
	end

	-- Hind-leg pre-lunge wind-up crouch coil, lunge extension & turn-in-place pivot footwork
	local curGroundSpd = entry.velXZ.Magnitude
	local pivotOnlyBlend = math.clamp(1.0 - curGroundSpd / 1.4, 0.0, 1.0)
		* math.clamp((math.abs(entry.smoothedYawRate) - 0.25) / 1.8, 0.0, 1.0)
	local hasLegDelta = (coilTotal > 0.003) or (wStrike > 0.003) or (pivotOnlyBlend > 0.005)
	local strideAng = entry.walkerStrideCycle * math.pi * 2.0
	local leftPivotStep = math.max(0, math.sin(strideAng)) * pivotOnlyBlend
	local rightPivotStep = math.max(0, -math.sin(strideAng)) * pivotOnlyBlend

	if entry.leftHipSlot then
		if hasLegDelta then
			local lhPitch = coilTotal * math.rad(21) - wStrike * math.rad(14) + leftPivotStep * math.rad(18)
			local lhRoll = -coilTotal * math.rad(5)
			entry.leftHipSlot.delta = CFrame.Angles(lhPitch, 0, lhRoll)
		else
			entry.leftHipSlot.delta = CFrame.identity
		end
	end
	if entry.rightHipSlot then
		if hasLegDelta then
			local rhPitch = coilTotal * math.rad(15) + wStrike * math.rad(12) + rightPivotStep * math.rad(18)
			local rhRoll = coilTotal * math.rad(5)
			entry.rightHipSlot.delta = CFrame.Angles(rhPitch, 0, rhRoll)
		else
			entry.rightHipSlot.delta = CFrame.identity
		end
	end
	if entry.leftKneeSlot then
		if hasLegDelta then
			local lkPitch = -coilTotal * math.rad(26) + wStrike * math.rad(10) - leftPivotStep * math.rad(24)
			entry.leftKneeSlot.delta = CFrame.Angles(lkPitch, 0, 0)
		else
			entry.leftKneeSlot.delta = CFrame.identity
		end
	end
	if entry.rightKneeSlot then
		if hasLegDelta then
			local rkPitch = -coilTotal * math.rad(22) - wStrike * math.rad(12) - rightPivotStep * math.rad(24)
			entry.rightKneeSlot.delta = CFrame.Angles(rkPitch, 0, 0)
		else
			entry.rightKneeSlot.delta = CFrame.identity
		end
	end

	entry.hasProceduralPose = true
end

local function applyR15EntryTransforms(entry: AlienAnimEntry, refreshBaseFromAnimator: boolean)
	if not entry.hasProceduralPose or entry.kind ~= "R15" then
		return
	end
	applySlotTransform(entry.waistSlot, refreshBaseFromAnimator)
	applySlotTransform(entry.neckSlot, refreshBaseFromAnimator)
	applySlotTransform(entry.leftShoulderSlot, refreshBaseFromAnimator)
	applySlotTransform(entry.rightShoulderSlot, refreshBaseFromAnimator)
	applySlotTransform(entry.leftElbowSlot, refreshBaseFromAnimator)
	applySlotTransform(entry.rightElbowSlot, refreshBaseFromAnimator)
	applySlotTransform(entry.leftHipSlot, refreshBaseFromAnimator)
	applySlotTransform(entry.rightHipSlot, refreshBaseFromAnimator)
	applySlotTransform(entry.leftKneeSlot, refreshBaseFromAnimator)
	applySlotTransform(entry.rightKneeSlot, refreshBaseFromAnimator)
end

--------------------------------------------------------------------------------
-- TASK 4: 60 FPS SKY Workspace.LeoCityAlienMothership RING, BEAM PULSES & 3 ESCORT UFOs
--------------------------------------------------------------------------------
type BeamPulseRingSlot = {
	part: BasePart,
	initPos: Vector3,
	initRot: CFrame,
	initSize: Vector3,
	isCylinderX: boolean,
	visibleTrans: number,
}

type EscortOrbitSpec = {
	radiusX: number,
	radiusZ: number,
	altOffset: number,
	omega: number,
	dir: number,
	phase0: number,
	wavePhase: number,
	maxBank: number,
}

type EscortSaucerSlot = {
	inst: Instance,
	isModel: boolean,
	part: BasePart?,
	localShapeFix: CFrame,
	turbineWeld: Weld?,
	spinAngle: number,
	curPitch: number,
	curBank: number,
	spec: EscortOrbitSpec,
}

-- 3 distinct 3D elliptical figure-8 patrol orbits (radius 96..122 studs around (0, 238, -290))
local ESCORT_ORBIT_SPECS: { EscortOrbitSpec } = {
	{
		radiusX = 118,
		radiusZ = 98,
		altOffset = 2.0,
		omega = 0.46,
		dir = 1,
		phase0 = 0,
		wavePhase = 0.3,
		maxBank = math.rad(24),
	},
	{
		radiusX = 104,
		radiusZ = 120,
		altOffset = 8.5,
		omega = 0.42,
		dir = -1,
		phase0 = (math.pi * 2) / 3,
		wavePhase = 1.9,
		maxBank = math.rad(22),
	},
	{
		radiusX = 122,
		radiusZ = 96,
		altOffset = -6.5,
		omega = 0.50,
		dir = 1,
		phase0 = (math.pi * 4) / 3,
		wavePhase = 3.6,
		maxBank = math.rad(26),
	},
}

local cachedMothership: Model? = nil
local mothershipChildConn: RBXScriptConnection? = nil
local mothershipAncestryConn: RBXScriptConnection? = nil

local msHull: BasePart? = nil
local msInitHullPos = Vector3.new(0, 245, -290)

local msOuterRingInst: Instance? = nil
local msOuterRingWeld: Weld? = nil
local msOuterRingOffset = Vector3.zero
local msOuterRingInitRot = CFrame.identity

local msVoidHaloPart: BasePart? = nil
local msVoidHaloWeld: Weld? = nil
local msVoidHaloOffset = Vector3.new(0, -20, 0)
local msVoidHaloInitRot = CFrame.Angles(0, 0, math.rad(90))

local msBeamPulseRings: { BeamPulseRingSlot? } = { nil, nil, nil, nil, nil }
local msEscortSaucers: { EscortSaucerSlot? } = { nil, nil, nil }
local mothershipClock = 0

local function clearMothershipCache()
	if mothershipChildConn then
		mothershipChildConn:Disconnect()
		mothershipChildConn = nil
	end
	if mothershipAncestryConn then
		mothershipAncestryConn:Disconnect()
		mothershipAncestryConn = nil
	end
	cachedMothership = nil
	msHull = nil
	msOuterRingInst = nil
	msOuterRingWeld = nil
	msVoidHaloPart = nil
	msVoidHaloWeld = nil
	for i = 1, 5 do
		msBeamPulseRings[i] = nil
	end
	for i = 1, 3 do
		msEscortSaucers[i] = nil
	end
end

local function scanMothershipChildren(m: Model)
	if not msHull then
		local h = m:FindFirstChild("MothershipHull")
		if h and h:IsA("BasePart") then
			msHull = h
			msInitHullPos = h.Position
		elseif m.PrimaryPart then
			msHull = m.PrimaryPart
			msInitHullPos = m.PrimaryPart.Position
		end
	end

	local refHullPos = if msHull then msHull.Position else msInitHullPos

	if not msOuterRingInst then
		local hub = m:FindFirstChild("MothershipOuterRingHub") or m:FindFirstChild("MothershipOuterRingHub", true)
		if hub and (hub:IsA("BasePart") or hub:IsA("Model")) then
			msOuterRingInst = hub
			local hubCF = if hub:IsA("Model") then hub:GetPivot() else (hub :: BasePart).CFrame
			msOuterRingOffset = hubCF.Position - refHullPos
			msOuterRingInitRot = hubCF.Rotation
			if hub:IsA("BasePart") then
				local w = hub:FindFirstChildOfClass("Weld")
				if w and w.Part1 == hub then
					msOuterRingWeld = w
					alienRestOf(w)
				end
			end
		end
	end

	if not msVoidHaloPart then
		local halo = m:FindFirstChild("MothershipVoidHalo") or m:FindFirstChild("MothershipVoidHalo", true)
		if halo and halo:IsA("BasePart") then
			msVoidHaloPart = halo
			msVoidHaloOffset = halo.Position - refHullPos
			msVoidHaloInitRot = halo.CFrame.Rotation
			local w = halo:FindFirstChildOfClass("Weld")
			if w and w.Part1 == halo then
				msVoidHaloWeld = w
				alienRestOf(w)
			end
		end
	end

	for i = 1, 5 do
		if not msBeamPulseRings[i] then
			local ringName = "MothershipBeamPulseRing_" .. tostring(i)
			local rInst = m:FindFirstChild(ringName) or m:FindFirstChild(ringName, true)
			if rInst and rInst:IsA("BasePart") then
				local sz = rInst.Size
				local isCylX = (sz.X < sz.Y * 0.55 and sz.X < sz.Z * 0.55)
				local baseT = if rInst.Transparency < 0.92 then math.clamp(rInst.Transparency, 0.20, 0.65) else 0.36
				msBeamPulseRings[i] = {
					part = rInst,
					initPos = rInst.Position,
					initRot = rInst.CFrame.Rotation,
					initSize = sz,
					isCylinderX = isCylX,
					visibleTrans = baseT,
				}
			end
		end
	end

	for i = 1, 3 do
		if not msEscortSaucers[i] then
			local escName = "MothershipEscortSaucer_" .. tostring(i)
			local eInst = m:FindFirstChild(escName) or m:FindFirstChild(escName, true)
			if eInst and (eInst:IsA("Model") or eInst:IsA("BasePart")) then
				local isModel = eInst:IsA("Model")
				local bPart: BasePart? = if eInst:IsA("BasePart") then eInst else nil
				local checkPart: BasePart? = if isModel then (eInst :: Model).PrimaryPart else bPart
				local shapeFix = CFrame.identity
				if checkPart and checkPart:IsA("Part") and checkPart.Shape == Enum.PartType.Cylinder then
					shapeFix = CFrame.Angles(0, 0, math.rad(90))
				elseif bPart and math.abs(bPart.CFrame.UpVector.Y) < 0.35 then
					shapeFix = CFrame.Angles(0, 0, math.rad(90))
				end
				local tWeld = findDescendantWeld(eInst, "UFORotatingTurbineWeld")
				if tWeld then
					alienRestOf(tWeld)
				end
				msEscortSaucers[i] = {
					inst = eInst,
					isModel = isModel,
					part = bPart,
					localShapeFix = shapeFix,
					turbineWeld = tWeld,
					spinAngle = i * 1.7,
					curPitch = -math.rad(5.5),
					curBank = 0,
					spec = ESCORT_ORBIT_SPECS[i],
				}
			end
		end
	end
end

local function bindMothership(inst: Instance)
	if not inst:IsA("Model") or inst.Name ~= "LeoCityAlienMothership" then
		return
	end
	if cachedMothership == inst then
		return
	end
	clearMothershipCache()
	cachedMothership = inst
	scanMothershipChildren(inst)

	mothershipChildConn = inst.ChildAdded:Connect(function()
		if cachedMothership == inst then
			scanMothershipChildren(inst)
		end
	end)
	mothershipAncestryConn = inst.AncestryChanged:Connect(function(_, parent: Instance?)
		if not parent or not inst:IsDescendantOf(Workspace) then
			if cachedMothership == inst then
				clearMothershipCache()
			end
		end
	end)
end

-- Initial mothership lookup + event-driven Workspace.ChildAdded fallback (zero polling loops!)
local initialMothership = Workspace:FindFirstChild("LeoCityAlienMothership")
if initialMothership then
	bindMothership(initialMothership)
end
Workspace.ChildAdded:Connect(function(child: Instance)
	if child.Name == "LeoCityAlienMothership" then
		bindMothership(child)
	end
end)

local function sampleEscortOrbitPos(spec: EscortOrbitSpec, t: number): Vector3
	local theta = spec.phase0 + spec.dir * spec.omega * t
	local fig8 = 2.0 * theta + spec.wavePhase
	local x = MOTHERSHIP_ESCORT_CENTER.X + spec.radiusX * math.cos(theta) + 7.5 * math.cos(fig8)
	local z = MOTHERSHIP_ESCORT_CENTER.Z + spec.radiusZ * math.sin(theta) + 7.5 * math.sin(fig8)
	local y = MOTHERSHIP_ESCORT_CENTER.Y + spec.altOffset + 11.5 * math.sin(fig8)
	return Vector3.new(x, y, z)
end

local function stepSkyMothership(dt: number)
	local m = cachedMothership
	if not m then
		return
	end
	if not m.Parent then
		clearMothershipCache()
		return
	end

	mothershipClock += dt

	local hull = msHull
	local hullPos = if hull and hull.Parent then hull.Position else msInitHullPos
	if hullPos.Y > 264 then
		return
	end

	-- 1. Rotate MothershipOuterRingHub (+0.22 rad/s) & counter-rotate MothershipVoidHalo (-0.38 rad/s)
	local outerHub = msOuterRingInst
	if outerHub and outerHub.Parent then
		local ringYaw = (mothershipClock * MOTHERSHIP_OUTER_RING_RATE) % (math.pi * 2)
		if msOuterRingWeld and msOuterRingWeld.Parent then
			local restW = alienRestOf(msOuterRingWeld)
			if math.abs(restW.UpVector.Y) > 0.7 then
				msOuterRingWeld.C0 = restW * CFrame.Angles(0, ringYaw, 0)
			else
				msOuterRingWeld.C0 = CFrame.new(restW.Position) * CFrame.Angles(0, ringYaw, 0) * restW.Rotation
			end
		else
			local targetCF = CFrame.new(hullPos + msOuterRingOffset)
				* CFrame.Angles(0, ringYaw, 0)
				* msOuterRingInitRot
			if outerHub:IsA("Model") then
				outerHub:PivotTo(targetCF)
			elseif outerHub:IsA("BasePart") then
				outerHub.CFrame = targetCF
			end
		end
	end

	local voidHalo = msVoidHaloPart
	if voidHalo and voidHalo.Parent then
		local haloYaw = (mothershipClock * MOTHERSHIP_VOID_HALO_RATE) % (math.pi * 2)
		if msVoidHaloWeld and msVoidHaloWeld.Parent then
			local restH = alienRestOf(msVoidHaloWeld)
			if math.abs(restH.UpVector.Y) > 0.7 then
				msVoidHaloWeld.C0 = restH * CFrame.Angles(0, haloYaw, 0)
			else
				msVoidHaloWeld.C0 = CFrame.new(restH.Position) * CFrame.Angles(0, haloYaw, 0) * restH.Rotation
			end
		else
			voidHalo.CFrame = CFrame.new(hullPos + msVoidHaloOffset)
				* CFrame.Angles(0, haloYaw, 0)
				* msVoidHaloInitRot
		end
	end

	-- 2. Glide MothershipBeamPulseRing_1..5 downward (Y = 232 -> 18)
	local beamSpanY = MOTHERSHIP_BEAM_BOT_Y - MOTHERSHIP_BEAM_TOP_Y
	local pulseSpin = (mothershipClock * 0.65) % (math.pi * 2)
	for i = 1, 5 do
		local slot = msBeamPulseRings[i]
		if slot then
			local part = slot.part
			if part.Parent then
				local u = (mothershipClock * MOTHERSHIP_BEAM_PULSE_RATE + (i - 1) * 0.20) % 1.0
				local ringY = MOTHERSHIP_BEAM_TOP_Y + beamSpanY * u
				local diamScale = 0.88 + 0.46 * u

				if slot.isCylinderX then
					part.Size = Vector3.new(slot.initSize.X, slot.initSize.Y * diamScale, slot.initSize.Z * diamScale)
				else
					part.Size = Vector3.new(slot.initSize.X * diamScale, slot.initSize.Y, slot.initSize.Z * diamScale)
				end

				local fadeIn = math.clamp(u / 0.14, 0, 1)
				local fadeOut = math.clamp((1.0 - u) / 0.20, 0, 1)
				local alpha = fadeIn * fadeOut
				part.Transparency = 1.0 - (1.0 - slot.visibleTrans) * alpha

				part.CFrame = CFrame.new(hullPos.X, ringY, hullPos.Z)
					* CFrame.Angles(0, pulseSpin, 0)
					* slot.initRot
			end
		end
	end

	-- 3. Fly MothershipEscortSaucer_1..3 in 3D elliptical figure-8 orbits
	local eps = 0.025
	local invTwoEps = 1.0 / (2.0 * eps)
	local invEpsSq = 1.0 / (eps * eps)

	for i = 1, 3 do
		local esc = msEscortSaucers[i]
		if esc and esc.inst.Parent then
			local spec = esc.spec
			local pPrev = sampleEscortOrbitPos(spec, mothershipClock - eps)
			local pCur = sampleEscortOrbitPos(spec, mothershipClock)
			local pNext = sampleEscortOrbitPos(spec, mothershipClock + eps)

			local vel = (pNext - pPrev) * invTwoEps
			local accel = (pNext - pCur * 2.0 + pPrev) * invEpsSq

			local flatVel = Vector3.new(vel.X, 0, vel.Z)
			local flatSpeed = flatVel.Magnitude
			local forwardFlat = if flatSpeed > 0.01 then (flatVel / flatSpeed) else Vector3.new(0, 0, -1)
			local rightFlat = forwardFlat:Cross(Vector3.yAxis)
			if rightFlat.Magnitude > 0.001 then
				rightFlat = rightFlat.Unit
			else
				rightFlat = Vector3.xAxis
			end

			local climbPitch = math.atan2(vel.Y, math.max(flatSpeed, 0.5))
			local targetPitch = math.clamp(climbPitch * 0.80 - math.rad(5.5), -math.rad(19), math.rad(15))

			local latAccel = accel:Dot(rightFlat)
			local targetBank = -math.clamp(latAccel / 23.0, -1.06, 1.06) * spec.maxBank

			local attitudeEase = math.min(1, dt * 10.0)
			esc.curPitch += (targetPitch - esc.curPitch) * attitudeEase
			esc.curBank += (targetBank - esc.curBank) * attitudeEase

			local baseHeading = CFrame.lookAt(pCur, pCur + forwardFlat)
			local flightCF = baseHeading * CFrame.Angles(esc.curPitch, 0, esc.curBank)

			if esc.isModel then
				(esc.inst :: Model):PivotTo(flightCF * esc.localShapeFix)
			elseif esc.part then
				esc.part.CFrame = flightCF * esc.localShapeFix
			end

			local tWeld = esc.turbineWeld
			if tWeld and tWeld.Parent then
				esc.spinAngle = (esc.spinAngle + dt * 7.4) % (math.pi * 2)
				local restT = alienRestOf(tWeld)
				if math.abs(restT.UpVector.Y) > 0.7 then
					tWeld.C0 = restT * CFrame.Angles(0, esc.spinAngle, 0)
				else
					tWeld.C0 = CFrame.new(restT.Position) * CFrame.Angles(0, esc.spinAngle, 0) * restT.Rotation
				end
			end
		end
	end
end

--------------------------------------------------------------------------------
-- 60 FPS HEARTBEAT (CITIZENS), STEPPED (POST-ANIMATOR R15) & RENDERSTEPPED MASTER LOOPS
--------------------------------------------------------------------------------
RunService.Heartbeat:Connect(function(rawDt: number)
	local focus = playerFocusPosition()
	if not focus then
		return
	end
	refreshTimer -= rawDt
	if refreshTimer <= 0 then
		refreshTimer = REFRESH_INTERVAL
		refreshTracked(focus)
	end
	local clampedDt = math.clamp(rawDt, 1 / 240, 0.1)
	local now = os.clock()
	local cam = Workspace.CurrentCamera
	local camPos = if cam then cam.CFrame.Position else focus
	local camLook = if cam then cam.CFrame.LookVector else nil

	for i = 1, #tracked do
		local anim = tracked[i]
		local root = anim.root
		if not root or not root.Parent then
			continue
		end

		local pos = root.Position
		local df = pos - focus
		local distFocusSq = df.X * df.X + df.Y * df.Y + df.Z * df.Z

		-- Sleep tier (> 260 studs OR off-screen behind camera beyond close personal bubble)
		local shouldSleep = (distFocusSq > ANIM_RADIUS_SQ)
		if not shouldSleep and camLook then
			local dc = pos - camPos
			local distCamSq = dc.X * dc.X + dc.Y * dc.Y + dc.Z * dc.Z
			if distCamSq > OFFSCREEN_AWAKE_BUBBLE_SQ then
				local invDist = 1.0 / math.sqrt(distCamSq)
				local camDot = (dc.X * camLook.X + dc.Y * camLook.Y + dc.Z * camLook.Z) * invDist
				if camDot < OFFSCREEN_BEHIND_CAM_DOT then
					shouldSleep = true
				end
			end
		end

		if shouldSleep then
			if not anim.isSleeping then
				anim.isSleeping = true
				anim.lastPos = nil
				anim.lastMoveDirXZ = nil
				anim.lodAccumDt = 0
			end
			continue
		end

		if anim.isSleeping then
			anim.isSleeping = false
			anim.lastPos = pos
		end

		-- Tier 0 (<= 110 studs): smooth 60 Hz full biomechanics
		if distFocusSq <= LOD_NEAR_RADIUS_SQ then
			anim.lodAccumDt = 0
			animatePedestrian(anim, clampedDt, focus, now, false)
		else
			-- Tier 1 (110..240 studs @ 20 Hz, 240..260 fringe @ 12 Hz): staggered accumulated step
			local stepInterval = if distFocusSq <= LOD_MID_RADIUS_SQ then LOD_MID_INTERVAL else LOD_FRINGE_INTERVAL
			anim.lodAccumDt += clampedDt
			if anim.lodAccumDt >= stepInterval then
				local simDt = math.min(anim.lodAccumDt, 0.16)
				anim.lodAccumDt %= stepInterval
				animatePedestrian(anim, simDt, focus, now, true)
			end
		end
	end
end)

RunService.Stepped:Connect(function(_, stepDt: number)
	if #alienList == 0 then
		return
	end
	local playerFocus, _, lookFocus = getPlayerAndCameraFocus()
	if not playerFocus or not lookFocus then
		return
	end
	local dt = math.clamp(stepDt, 1 / 240, 0.1)
	local now = os.clock()
	for i = 1, #alienList do
		local entry = alienList[i]
		if entry and entry.kind == "R15" and entry.inRange and entry.model.Parent then
			-- Runs immediately after Roblox Animator evaluates AnimationTracks so frame-0 hit flinch,
			-- AttackState telegraphs, and 90-stud predatory tracking compose cleanly onto Motor6D.Transform!
			computeR15ProceduralDeltas(entry, dt, lookFocus, playerFocus, false, now)
			applyR15EntryTransforms(entry, true)
		end
	end
end)

RunService.RenderStepped:Connect(function(rawDt: number)
	local dt = math.clamp(rawDt, 1 / 240, 0.1)
	local now = os.clock()

	-- Step transient claw-slash crescents, windup claw sheens, ground swirls & boss footstep dust rings
	if #activeMonsterFX > 0 then
		stepTransientMonsterFX(dt)
	end

	-- Always animate the colossal sky LeoCityAlienMothership, beam pulse rings & 3 escort UFOs at 60 FPS
	stepSkyMothership(dt)

	if #alienList == 0 then
		return
	end

	local playerFocus, camFocus, lookFocus = getPlayerAndCameraFocus()
	if not playerFocus or not camFocus or not lookFocus then
		return
	end

	for i = #alienList, 1, -1 do
		local entry = alienList[i]
		local model = entry.model
		if not model.Parent then
			destroyAlienEntry(model)
			continue
		end

		if entry.kind == "Unbound" then
			if now >= entry.nextBindAt then
				tryBindAlienRig(entry, now)
			end
			if entry.kind == "Unbound" or entry.kind == "None" then
				continue
			end
		elseif entry.kind == "None" then
			continue
		end

		local root = entry.root
		if not root or not root.Parent then
			root = resolveAlienRoot(model)
			entry.root = root
			if not root then
				if entry.tagRemoved then
					destroyAlienEntry(model)
				end
				continue
			end
		end

		-- Distance cull at <= 340 studs from camera or player
		local pos = root.Position
		local dp = pos - playerFocus
		local dc = pos - camFocus
		local distPlayerSq = dp.X * dp.X + dp.Y * dp.Y + dp.Z * dp.Z
		local distCamSq = dc.X * dc.X + dc.Y * dc.Y + dc.Z * dc.Z
		local within340 = (distPlayerSq <= ALIEN_ANIM_RADIUS_SQ) or (distCamSq <= ALIEN_ANIM_RADIUS_SQ)

		if not within340 then
			if entry.inRange then
				entry.inRange = false
				entry.lastPos = nil
				entry.velXZ = Vector3.zero
				entry.velY = 0
				entry.accelXZ = Vector3.zero
				if entry.kind == "R15" or entry.kind == "FallbackWalker" then
					resetR15ProceduralTransforms(entry)
				else
					restoreEntryCoreLights(entry)
				end
			end
			if entry.tagRemoved then
				destroyAlienEntry(model)
			end
			continue
		end

		entry.inRange = true

		-- STRICTLY animate internal local joints (Motor6D.Transform & local Weld.C0); NEVER call model:PivotTo on server-replicated AlienMonsters!
		if entry.kind == "UFO" then
			stepUFOEntry(entry, dt, lookFocus, now)
		elseif entry.kind == "BioSpider" then
			local doneDeadCurl = stepBioSpiderEntry(entry, dt, lookFocus, now)
			if doneDeadCurl then
				destroyAlienEntry(model)
			end
		elseif entry.kind == "R15" then
			computeR15ProceduralDeltas(entry, dt, lookFocus, playerFocus, true, now)
			applyR15EntryTransforms(entry, false)
		elseif entry.kind == "FallbackWalker" then
			computeR15ProceduralDeltas(entry, dt, lookFocus, playerFocus, true, now)
		end
	end
end)

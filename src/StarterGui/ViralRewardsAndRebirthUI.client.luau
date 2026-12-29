--!strict
--[[
	ViralRewardsAndRebirthUI.client.luau
	World of Destruction (Roblox) -- Defend Leo's City

	Bright, Brisk, Fluid 12.5-Second 3-Shot Opening Story Film, Calm 4.8s Tactical Radio Comms & 6.8s Major Boss Cinema:
	  1. Legacy `WorldOfDestructionViralRewardsGui` cleanup + `WODModalOpen_Gifts = false`.
	  2. Bright, High-Emotion 12.5-Second 3-Shot Opening Story Film (`13.5s` failsafe, `INTRO_CINEMA_VERSION = 17`,
	     instant 1-click `SKIP >>` button at `0.05s`, Gamepad `ButtonA`/`ButtonB`, or Hold-`[W]`/`[Space]` >= `0.6s`,
	     ZERO dark blackout curtains!):
	     - Shot 1 (`0.0s - 4.2s` -- Bright Family Lunch & Live TV Breaking News):
	         Bright warm interior camera (`7.3..8.1` studs inside room) showing bald bearded Dad (warm-navy rolled-cuff
	         sweater, clean natural skin arms), golden-blonde Mom, Leo, and blonde Little Sister animated with seated
	         conversation gestures, breathing, and eye-contact head turns. At `2.0s`, the TV flashes
	         `"BREAKING NEWS: ALIEN MOTHERSHIP OVER LEO'S CITY!"` + alert chime and all 4 react in surprise!
	     - Shot 2 (`4.2s - 8.2s` -- Colossal Alien Mothership & Scout Saucers Outside the Panoramic Window):
	         Wide interior-to-window arc framing the family and daytime skyline as the 3D Alien Mothership, Scout
	         Saucers, and `CutsceneWindowUFO` descend outside with cyan-emerald beams. At `4.6s`, Dad & Mom rise by
	         smoothly straightening `LeftHip`/`RightHip`/`LeftKnee`/`RightKnee` (`90 deg -> 0 deg`) while sliding
	         dining chairs back `0.85` studs and shielding Leo & Little Sister!
	     - Shot 3 (`8.2s - 12.5s` -- Family Runs Into HQ Safe House & Alien Drop-Pod Lands Ahead on Grand Avenue):
	         Bright street-level tracking shot at HQ Plaza as the family runs (`Z = -18 -> +24`) with guaranteed active
	         procedural + R15 running leg/knee/arm pumping on every frame while `Alien_ArmoredDropPod` slams into
	         `(0, gY, -34)` ahead, petals burst open, and the Alien unfolds & roars. From `11.3s -> 12.5s`, smoothly
	         interpolates (`CFrame:Lerp` + `FOV`) directly into `computeOpeningFirstPersonHandoffState()` with zero black screen!
	  3. Non-Blocking Top-Left Tactical Radio Comms Pill (`4.8s` readable hold) for Species Debuts.
	  4. Weighty `6.8-Second` Ground-Level `"MothershipBossDrop"` Landfall Cinema + Paced `8.5s` Victory Finale & `6.2s` Finale Intro.
]]

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

-- Keep legacy ViralRewards cleanup & modal attribute reset intact
do
	local legacy = playerGui:FindFirstChild("WorldOfDestructionViralRewardsGui")
	if legacy then
		legacy:Destroy()
	end
	if localPlayer:GetAttribute("WODModalOpen_Gifts") ~= nil then
		localPlayer:SetAttribute("WODModalOpen_Gifts", false)
	end
end

local SharedFolder = ReplicatedStorage:WaitForChild("Shared", 10)
local GameConfig: any = nil
local Remotes: any = nil
local NPCAppearanceFactory: any = nil
if SharedFolder then
	local gcMod = SharedFolder:FindFirstChild("GameConfig")
	if gcMod and gcMod:IsA("ModuleScript") then
		local ok, mod = pcall(require, gcMod)
		if ok then
			GameConfig = mod
		end
	end
	local remMod = SharedFolder:FindFirstChild("Remotes")
	if remMod and remMod:IsA("ModuleScript") then
		local ok, mod = pcall(require, remMod)
		if ok then
			Remotes = mod
		end
	end
	local npcMod = SharedFolder:FindFirstChild("NPCAppearanceFactory")
	if npcMod and npcMod:IsA("ModuleScript") then
		local ok, mod = pcall(require, npcMod)
		if ok then
			NPCAppearanceFactory = mod
		end
	end
end

local ANIM_R15_SIT = tostring(
	(GameConfig and GameConfig.AlienAnimations and GameConfig.AlienAnimations.R15Sit) or "rbxassetid://2506281703"
)
local ANIM_R15_RUN = tostring(
	(GameConfig and GameConfig.AlienAnimations and GameConfig.AlienAnimations.R15Run) or "rbxassetid://507767714"
)
local ANIM_FAMILY_NEWS_SHOCK = tostring(
	(GameConfig and GameConfig.AlienAnimations and GameConfig.AlienAnimations.FamilyNewsShock)
		or "rbxassetid://111262394667442"
)
local ANIM_FAMILY_PROTECTIVE_SHOCK = tostring(
	(GameConfig and GameConfig.AlienAnimations and GameConfig.AlienAnimations.FamilyProtectiveShock)
		or "rbxassetid://93405453158118"
)
local ANIM_CITIZEN_COWER_PANIC = tostring(
	(GameConfig and GameConfig.AlienAnimations and GameConfig.AlienAnimations.CitizenCowerPanicRun)
		or "rbxassetid://121779690531611"
)
local ANIM_ALIEN_ROAR_TAUNT = tostring(
	(GameConfig and GameConfig.AlienAnimations and GameConfig.AlienAnimations.AlienRoarTaunt)
		or "rbxassetid://135105514988274"
)
local ANIM_ALIEN_HUNCHED_STALK = tostring(
	(GameConfig and GameConfig.AlienAnimations and GameConfig.AlienAnimations.AlienHunchedPredatorStalk)
		or "rbxassetid://111167460310168"
)
local ANIM_ALIEN_FERAL_LEAP_COMBO = tostring(
	(GameConfig and GameConfig.AlienAnimations and GameConfig.AlienAnimations.AlienFeralLeapCombo)
		or "rbxassetid://83783233914193"
)
local ANIM_FAMILY_DINNER_CONVO = tostring(
	(GameConfig and GameConfig.AlienAnimations and GameConfig.AlienAnimations.FamilyDinnerConversation)
		or "rbxassetid://121572421956135"
)
local ANIM_PARENT_URGENT_EVAC = tostring(
	(GameConfig and GameConfig.AlienAnimations and GameConfig.AlienAnimations.ParentUrgentEvacGesture)
		or "rbxassetid://101663433594902"
)
local ANIM_CITIZEN_SHELTER_RELIEF = tostring(
	(GameConfig and GameConfig.AlienAnimations and GameConfig.AlienAnimations.CitizenShelterReliefCheer)
		or "rbxassetid://98280234086655"
)

local STORY_STAGE_ORIGIN = Vector3.new(650, 380, 650)
local FALLBACK_STAGE_ORIGIN = Vector3.new(650, 445, 650)
local SKY_MOTHERSHIP_FALLBACK_POS = Vector3.new(0, 245, -290)
local HQ_SHELTER_CAM_POS = Vector3.new(0, 4.85, 20)
local HQ_FIRST_PERSON_EYE_POS = Vector3.new(0, 4.85, 20)
local HQ_FIRST_PERSON_LOOK_POS = Vector3.new(0, 3.5, -45)

-- Pre-stream the 3D family dining room stage at `(650, 380, 650)` while player is on the Start Screen
task.spawn(function()
	pcall(function()
		localPlayer:RequestStreamAroundAsync(STORY_STAGE_ORIGIN, 2.5)
	end)
end)

local existingStoryGui = playerGui:FindFirstChild("WODStoryDirectorGui")
if existingStoryGui then
	existingStoryGui:Destroy()
end

local CUTSCENE_BIND_NAME = "WODStoryIntroCutscene"

-- Ensure clean camera/cutscene flags on script boot
pcall(function()
	RunService:UnbindFromRenderStep(CUTSCENE_BIND_NAME)
end)
if localPlayer:GetAttribute("StoryCutscenePlaying") == nil then
	localPlayer:SetAttribute("StoryCutscenePlaying", false)
end
do
	local lastSyncedStoryPlaying: boolean? = nil
	local function syncStoryCutsceneStateToServer()
		local isPlaying = (localPlayer:GetAttribute("StoryCutscenePlaying") == true)
		if lastSyncedStoryPlaying == isPlaying then
			return
		end
		lastSyncedStoryPlaying = isPlaying
		local payload = if isPlaying then "CutsceneStarted" else "CutsceneEnded"
		if Remotes and type(Remotes.GetEvent) == "function" then
			pcall(function()
				Remotes.GetEvent("MarkIntroCinemaSeen"):FireServer(payload)
			end)
		else
			local remFolder = ReplicatedStorage:FindFirstChild("Remotes")
			local markEv = remFolder and remFolder:FindFirstChild("MarkIntroCinemaSeen")
			if markEv and markEv:IsA("RemoteEvent") then
				pcall(function()
					markEv:FireServer(payload)
				end)
			end
		end
	end
	localPlayer:GetAttributeChangedSignal("StoryCutscenePlaying"):Connect(syncStoryCutsceneStateToServer)
end

local storyGui = Instance.new("ScreenGui")
storyGui.Name = "WODStoryDirectorGui"
storyGui.IgnoreGuiInset = true
storyGui.DisplayOrder = 22
storyGui.ResetOnSpawn = false
storyGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
storyGui.Parent = playerGui

local uiScale = Instance.new("UIScale")
uiScale.Name = "StoryDirectorScale"
uiScale.Scale = 1.0
uiScale.Parent = storyGui

--------------------------------------------------------------------------------
-- Palette, Audio Foley & Pure-Vector Icon Helpers (Zero Tofu, 100% ASCII)
--------------------------------------------------------------------------------
local COL_CINEMA_BAR = Color3.fromRGB(5, 7, 12)
local COL_GLASS_DARK = Color3.fromRGB(11, 14, 20) -- #0B0E14 Matte Obsidian
local COL_OBSIDIAN_BG = Color3.fromRGB(11, 14, 20) -- #0B0E14
local COL_OBSIDIAN_ELEVATED = Color3.fromRGB(16, 21, 30)
local COL_SLATE_BORDER = Color3.fromRGB(42, 52, 70) -- #2A3446 Thin Border
local COL_TEXT_WHITE = Color3.fromRGB(248, 250, 252) -- #F8FAFC Pure White
local COL_TEXT_MUTED_SILVER = Color3.fromRGB(148, 163, 184) -- #94A3B8 Muted Silver
local COL_AMBER_PRIMARY = Color3.fromRGB(245, 158, 11) -- #F59E0B Warm Tactical Amber-Gold
local COL_AMBER_HOVER = Color3.fromRGB(251, 191, 36)

local COL_WARM_LUNCH = COL_AMBER_PRIMARY
local COL_WARM_LUNCH_TEXT = COL_TEXT_WHITE

local COL_ALIEN_GREEN = Color3.fromRGB(78, 255, 118)
local COL_NEWS_CRIMSON = Color3.fromRGB(248, 52, 68)
local COL_NEWS_BRIGHT = COL_TEXT_WHITE

local COL_DEFEND_CYAN = COL_AMBER_PRIMARY
local COL_DEFEND_TEXT = COL_TEXT_WHITE

local COL_BOSS_PURPLE = Color3.fromRGB(198, 86, 255)
local COL_BOSS_TEXT = COL_TEXT_WHITE

local COL_SPARKS_EMERALD = COL_AMBER_PRIMARY
local COL_SPARKS_BRIGHT = COL_TEXT_WHITE
local COL_SPARKS_GOLD = COL_AMBER_PRIMARY
local COL_SPARKS_CYAN = COL_AMBER_PRIMARY

local COL_VEX_CRIMSON = Color3.fromRGB(244, 46, 66)
local COL_VEX_CORE = Color3.fromRGB(255, 224, 228)
local COL_GOLD = COL_AMBER_PRIMARY
local COL_CHEN_VIOLET = COL_AMBER_PRIMARY
local COL_CHEN_TEXT = COL_TEXT_WHITE

local function addCorner(parent: Instance, radius: number): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
	return c
end

local function addStroke(parent: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0.12
	s.Parent = parent
	return s
end

local function smoothStep(t: number): number
	local x = math.clamp(t, 0, 1)
	return x * x * (3 - 2 * x)
end

--------------------------------------------------------------------------------
-- Wave 18 Catmull-Rom 4-Point Spline Camera, 35mm Handheld Drift, Harmonic Shake
-- & Temporary Cinema DepthOfFieldEffect Rack-Focus Engine
--------------------------------------------------------------------------------
local function catmullRomSegment(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	local t2 = t * t
	local t3 = t2 * t
	return (
		(p1 * 2.0)
		+ (p2 - p0) * t
		+ (p0 * 2.0 - p1 * 5.0 + p2 * 4.0 - p3) * t2
		+ (p1 * 3.0 - p0 - p2 * 3.0 + p3) * t3
	) * 0.5
end

-- Evaluates a smooth C1-continuous 4-waypoint Catmull-Rom spline across pts[1]..pts[4] for u in [0, 1]
local function evalCatmullRom4(p1: Vector3, p2: Vector3, p3: Vector3, p4: Vector3, u: number): Vector3
	local clamped = math.clamp(u, 0, 1)
	local p0 = p1 + (p1 - p2)
	local p5 = p4 + (p4 - p3)
	local scaled = clamped * 3.0
	if scaled <= 1.0 then
		return catmullRomSegment(p0, p1, p2, p3, scaled)
	elseif scaled <= 2.0 then
		return catmullRomSegment(p1, p2, p3, p4, scaled - 1.0)
	else
		return catmullRomSegment(p2, p3, p4, p5, scaled - 2.0)
	end
end

local function catmullRomCFrame(
	camPts: { Vector3 },
	lookPts: { Vector3 },
	uRaw: number,
	maxBankDeg: number?
): (CFrame, Vector3, Vector3)
	local u = smoothStep(math.clamp(uRaw, 0, 1))
	local c1 = camPts[1]
	local c2 = camPts[2] or c1
	local c3 = camPts[3] or c2
	local c4 = camPts[4] or c3

	local l1 = lookPts[1]
	local l2 = lookPts[2] or l1
	local l3 = lookPts[3] or l2
	local l4 = lookPts[4] or l3

	local camPos = evalCatmullRom4(c1, c2, c3, c4, u)
	local lookPos = evalCatmullRom4(l1, l2, l3, l4, u)
	if (lookPos - camPos).Magnitude < 0.05 then
		lookPos = camPos + Vector3.new(0, 0, -1)
	end
	local baseCF = CFrame.lookAt(camPos, lookPos)

	-- Smooth cubic Hermite lateral curvature banking along the spline
	local bankLimit = math.rad(maxBankDeg or 2.4)
	local eps = 0.025
	local uPrev = math.max(0, u - eps)
	local uNext = math.min(1, u + eps)
	local pPrev = evalCatmullRom4(c1, c2, c3, c4, uPrev)
	local pNext = evalCatmullRom4(c1, c2, c3, c4, uNext)
	local curvatureVec = pNext - (camPos * 2.0) + pPrev
	local latCurv = curvatureVec:Dot(baseCF.RightVector)
	-- Taper bank cleanly to 0 at u=0 and u=1 so cuts and handoffs stay level
	local endEnvelope = math.sin(u * math.pi)
	local rawBank = math.clamp(-latCurv * 1.45, -bankLimit, bankLimit) * endEnvelope
	return baseCF * CFrame.Angles(0, 0, rawBank), camPos, lookPos
end

-- Subtle 35mm cinema handheld breathing drift (~0.09 deg multi-frequency Perlin/sine micro-sway)
local function applyHandheldCinemaDrift(baseCF: CFrame, clockSec: number, scaleMult: number?): CFrame
	local mult = scaleMult or 1.0
	local maxAng = math.rad(0.09) * mult
	local nPitch = math.noise(clockSec * 0.48, 1.37, 0.21) * 0.65
		+ math.sin(clockSec * 1.46) * 0.25
		+ math.sin(clockSec * 2.71) * 0.10
	local nYaw = math.noise(clockSec * 0.41, 4.92, 0.73) * 0.65
		+ math.cos(clockSec * 1.18) * 0.25
		+ math.sin(clockSec * 2.29) * 0.10
	local nRoll = math.noise(clockSec * 0.36, 8.15, 0.44) * 0.60
		+ math.sin(clockSec * 0.93) * 0.40
	local floatX = math.sin(clockSec * 1.12) * 0.018 * mult
	local floatY = math.cos(clockSec * 1.48) * 0.022 * mult
	return baseCF
		* CFrame.new(floatX, floatY, 0)
		* CFrame.Angles(nPitch * maxAng, nYaw * maxAng, nRoll * maxAng * 0.85)
end

-- Damped harmonic shockwave shake decay on orbital drop-pod impacts and monster roars
local function computeHarmonicImpactShake(
	ageSec: number,
	posAmp: number,
	degAmp: number,
	decayRate: number,
	freqHz: number
): (Vector3, CFrame)
	if ageSec < 0 or ageSec > 3.2 then
		return Vector3.zero, CFrame.identity
	end
	local env = math.exp(-decayRate * ageSec)
	if env < 0.002 then
		return Vector3.zero, CFrame.identity
	end
	local w = freqHz * math.pi * 2.0
	local sx = math.sin(ageSec * w) * posAmp * env
	local sy = math.cos(ageSec * w * 1.23) * posAmp * 0.88 * env
	local pitch = math.cos(ageSec * w * 0.94) * math.rad(degAmp) * env
	local roll = math.sin(ageSec * w * 1.15) * math.rad(degAmp * 0.75) * env
	return Vector3.new(sx, sy, 0), CFrame.Angles(pitch, 0, roll)
end

local activeCinemaDOF: DepthOfFieldEffect? = nil

local function destroyCinemaRackFocusDOF()
	if activeCinemaDOF then
		if activeCinemaDOF.Parent then
			activeCinemaDOF:Destroy()
		end
		activeCinemaDOF = nil
	end
	local cam = Workspace.CurrentCamera
	if cam then
		local stray = cam:FindFirstChild("WODCinemaRackFocusDOF")
		if stray then
			stray:Destroy()
		end
	end
end

local function stepCinemaRackFocus(
	cam: Camera,
	dt: number,
	goalFocusDist: number,
	goalInFocusRadius: number,
	goalFarIntensity: number,
	goalNearIntensity: number,
	snapImmediate: boolean?
)
	if localPlayer:GetAttribute("PostFXEnabled") == false then
		destroyCinemaRackFocusDOF()
		return
	end
	local dof = activeCinemaDOF
	if not dof or dof.Parent ~= cam then
		destroyCinemaRackFocusDOF()
		local created = Instance.new("DepthOfFieldEffect")
		created.Name = "WODCinemaRackFocusDOF"
		created.Enabled = true
		created.FocusDistance = math.clamp(goalFocusDist, 4.0, 420.0)
		created.InFocusRadius = math.clamp(goalInFocusRadius, 4.0, 95.0)
		created.FarIntensity = math.clamp(goalFarIntensity, 0.0, 0.45)
		created.NearIntensity = math.clamp(goalNearIntensity, 0.0, 0.25)
		created.Parent = cam
		activeCinemaDOF = created
		return
	end

	local clampedDist = math.clamp(goalFocusDist, 4.0, 420.0)
	local clampedRadius = math.clamp(goalInFocusRadius, 4.0, 95.0)
	local clampedFar = math.clamp(goalFarIntensity, 0.0, 0.45)
	local clampedNear = math.clamp(goalNearIntensity, 0.0, 0.25)
	if snapImmediate then
		dof.FocusDistance = clampedDist
		dof.InFocusRadius = clampedRadius
		dof.FarIntensity = clampedFar
		dof.NearIntensity = clampedNear
	else
		local alpha = math.min(1, dt * 5.8)
		dof.FocusDistance += (clampedDist - dof.FocusDistance) * alpha
		dof.InFocusRadius += (clampedRadius - dof.InFocusRadius) * alpha
		dof.FarIntensity += (clampedFar - dof.FarIntensity) * alpha
		dof.NearIntensity += (clampedNear - dof.NearIntensity) * alpha
	end
end

local function horizontalUnit(vec: Vector3, fallback: Vector3): Vector3
	local flat = Vector3.new(vec.X, 0, vec.Z)
	if flat.Magnitude > 0.05 then
		return flat.Unit
	end
	return fallback
end

local activeCutsceneSounds: { Sound } = {}

local function stopAllCutsceneSounds()
	for _, snd in ipairs(activeCutsceneSounds) do
		if snd and snd.Parent then
			pcall(function()
				snd:Stop()
				snd:Destroy()
			end)
		end
	end
	table.clear(activeCutsceneSounds)
end

local function playCutsceneSound(
	soundId: string,
	volume: number,
	speed: number,
	duration: number,
	pitchOctave: number?,
	trackInCutscene: boolean?
)
	local sfxScale = tonumber(localPlayer:GetAttribute("SFXVolume")) or 1.0
	if sfxScale <= 0.001 then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = soundId
	s.Volume = volume * sfxScale
	s.PlaybackSpeed = math.max(0.3, speed)
	s.Looped = false
	if pitchOctave and math.abs(pitchOctave - 1.0) > 0.01 then
		local ps = Instance.new("PitchShiftSoundEffect")
		ps.Octave = math.clamp(pitchOctave, 0.5, 2.0)
		ps.Parent = s
	end
	local grp = SoundService:FindFirstChild("WODClientSFXGroup")
	if grp and grp:IsA("SoundGroup") then
		s.SoundGroup = grp
	end
	s.Parent = SoundService
	s:Play()
	if trackInCutscene then
		table.insert(activeCutsceneSounds, s)
	end
	task.delay(math.max(0.15, duration - 0.12), function()
		if s.Parent then
			TweenService:Create(s, TweenInfo.new(0.10, Enum.EasingStyle.Linear), { Volume = 0 }):Play()
		end
	end)
	task.delay(duration + 0.05, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

local function playPeacefulLunchChime()
	playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.18, 1.02, 0.55, 1.0, true)
	task.delay(0.14, function()
		playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.16, 1.28, 0.55, 1.0, true)
	end)
end

local function playUfoInvasionThunderAndNewsAlert()
	-- Deep distant invasion thunder rumble + calm broadcast alert double-chime
	playCutsceneSound("rbxasset://sounds/bass.mp3", 0.44, 0.40, 3.2, 0.54, true)
	task.delay(0.18, function()
		playCutsceneSound("rbxasset://sounds/bass.mp3", 0.34, 0.56, 2.2, 0.68, true)
	end)
	task.delay(0.06, function()
		playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.24, 0.84, 0.45, 1.0, true)
	end)
	task.delay(0.24, function()
		playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.26, 0.72, 0.55, 1.0, true)
	end)
end

local function playOminousWindowGunshipHum()
	playCutsceneSound("rbxasset://sounds/bass.mp3", 0.48, 0.38, 3.6, 0.52, true)
	playCutsceneSound("rbxasset://sounds/metal.ogg", 0.20, 0.42, 2.2, 0.60, true)
end

local function playOrbitalDropPodImpactSFX()
	playCutsceneSound("rbxasset://sounds/bass.mp3", 0.56, 0.44, 2.2, 0.54, true)
	playCutsceneSound("rbxasset://sounds/metal.ogg", 0.28, 0.52, 1.35, 0.66, true)
end

local function playPredatoryAlienRoarSFX()
	-- Heavy predatory monster roar + deep bio-resonator growl
	playCutsceneSound("rbxasset://sounds/bass.mp3", 0.58, 0.38, 2.10, 0.50, true)
	playCutsceneSound("rbxasset://sounds/metal.ogg", 0.32, 0.50, 1.65, 0.58, true)
	task.delay(0.10, function()
		playCutsceneSound("rbxasset://sounds/metal.ogg", 0.26, 0.70, 1.30, 0.72, true)
		playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.16, 0.42, 0.90, 0.54, true)
	end)
end

local function playHeroicCallToArmsSting()
	playCutsceneSound("rbxasset://sounds/bass.mp3", 0.42, 0.62, 1.4, 0.74, true)
	playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.25, 1.05, 0.45, 1.0, true)
	task.delay(0.09, function()
		playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.28, 1.32, 0.50, 1.0, true)
	end)
	task.delay(0.18, function()
		playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.30, 1.58, 0.55, 1.0, true)
	end)
end

local function playRadioCommsChirpSFX(accentMode: string)
	local p1 = if accentMode == "AMBER" then 0.92 elseif accentMode == "EMERALD" then 1.16 else 1.08
	local p2 = if accentMode == "AMBER" then 0.78 elseif accentMode == "EMERALD" then 1.38 else 1.28
	playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.15, p1, 0.22, nil, false)
	task.delay(0.06, function()
		playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.17, p2, 0.26, nil, false)
	end)
end

local function playBossDropThunder()
	playCutsceneSound("rbxasset://sounds/bass.mp3", 0.54, 0.46, 2.2, 0.58, true)
	playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.26, 0.68, 0.55, 0.85, true)
end

local function playBossFightAlertSting()
	playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.26, 0.74, 0.45, nil, false)
	task.delay(0.08, function()
		playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.24, 0.62, 0.45, nil, false)
	end)
end

local function playWaveClearSting()
	playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.28, 1.08, 0.45, nil, false)
	task.delay(0.08, function()
		playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.30, 1.36, 0.45, nil, false)
	end)
	task.delay(0.16, function()
		playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.32, 1.62, 0.50, nil, false)
	end)
end

--------------------------------------------------------------------------------
-- 1. PURE-VECTOR SCENE & EMOTE ICON BUILDER (Zero External Decals, Zero Tofu)
--------------------------------------------------------------------------------
local function buildVectorBadgeIcon(
	parent: Instance,
	iconKind: string,
	boxPx: number,
	posOffset: Vector2,
	zBase: number
): Frame
	local k = boxPx / 40.0
	local function px(v: number): number
		return math.max(1, math.round(v * k))
	end

	local bgCol = COL_OBSIDIAN_ELEVATED
	local strokeCol = COL_SLATE_BORDER

	local root = Instance.new("Frame")
	root.Name = "VectorIcon_" .. iconKind
	root.Size = UDim2.fromOffset(boxPx, boxPx)
	root.Position = UDim2.fromOffset(posOffset.X, posOffset.Y)
	root.BackgroundColor3 = bgCol
	root.BorderSizePixel = 0
	root.ClipsDescendants = true
	root.ZIndex = zBase
	root.Parent = parent
	addCorner(root, px(9))
	addStroke(root, strokeCol, 1.5, 0.1)

	local function part(
		name: string,
		w: number,
		h: number,
		cx: number,
		cy: number,
		col: Color3,
		cornerRadius: number?,
		rotation: number?,
		zOffset: number?
	): Frame
		local f = Instance.new("Frame")
		f.Name = name
		f.Size = UDim2.fromOffset(px(w), px(h))
		f.Position = UDim2.fromOffset(math.round(cx * k), math.round(cy * k))
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.BackgroundColor3 = col
		f.BorderSizePixel = 0
		f.ZIndex = zBase + (zOffset or 1)
		if rotation then
			f.Rotation = rotation
		end
		f.Parent = root
		if cornerRadius and cornerRadius > 0 then
			addCorner(f, px(cornerRadius))
		end
		return f
	end

	if iconKind == "LUNCH" then
		-- Cozy Home Roof + Warm Lunch Bowl
		part("RoofL", 16, 4, 14, 11, COL_WARM_LUNCH, 2, -32, 2)
		part("RoofR", 16, 4, 26, 11, COL_WARM_LUNCH, 2, 32, 2)
		part("Bowl", 18, 9, 20, 26, COL_TEXT_WHITE, 5, 0, 3)
		part("Steam1", 3, 6, 16, 18, COL_WARM_LUNCH_TEXT, 2, 0, 2)
		part("Steam2", 3, 6, 24, 18, COL_WARM_LUNCH_TEXT, 2, 0, 2)
	elseif iconKind == "UFO_NEWS" then
		-- Flying Saucer + Green Beam + Red Alert Dot
		part("Beam", 12, 16, 20, 28, Color3.fromRGB(58, 195, 92), 3, 0, 1)
		part("Dome", 12, 9, 20, 14, COL_ALIEN_GREEN, 5, 0, 3)
		part("Disc", 28, 7, 20, 18, Color3.fromRGB(168, 182, 204), 4, 0, 4)
		part("AlertLamp", 6, 6, 20, 18, COL_NEWS_CRIMSON, 3, 0, 5)
	elseif iconKind == "DEFEND" then
		-- Cyan Safe Shelter Dome + Defender Star Core
		part("DomeOuter", 26, 18, 20, 22, Color3.fromRGB(32, 148, 196), 9, 0, 2)
		part("DomeCore", 16, 11, 20, 23, COL_DEFEND_CYAN, 6, 0, 3)
		part("BaseBar", 30, 4, 20, 31, COL_TEXT_WHITE, 2, 0, 4)
		part("Beacon", 4, 9, 20, 11, COL_GOLD, 2, 0, 4)
	elseif iconKind == "VICTORY" then
		-- Golden Champion Trophy Cup + Cyan Victory Rays
		part("RayL", 4, 14, 10, 13, COL_DEFEND_CYAN, 2, -28, 1)
		part("RayR", 4, 14, 30, 13, COL_DEFEND_CYAN, 2, 28, 1)
		part("CupBowl", 18, 13, 20, 16, COL_GOLD, 5, 0, 3)
		part("CupStem", 5, 8, 20, 25, COL_GOLD, 2, 0, 2)
		part("CupBase", 16, 4, 20, 31, COL_WARM_LUNCH_TEXT, 2, 0, 4)
		part("StarGem", 6, 6, 20, 15, COL_TEXT_WHITE, 3, 45, 5)
	elseif iconKind == "RADIO_MEDIC" or iconKind == "VANCE" then
		-- Dr. Elena Vance / Xeno-Bio Lab & Shelter Medical Responder Crest
		part("ShieldOuter", 24, 26, 20, 21, Color3.fromRGB(18, 96, 66), 7, 0, 2)
		part("HelixL", 4, 18, 14, 21, COL_SPARKS_BRIGHT, 2, 22, 3)
		part("HelixR", 4, 18, 26, 21, COL_SPARKS_EMERALD, 2, -22, 3)
		part("CrossV", 5, 14, 20, 21, COL_TEXT_WHITE, 2, 0, 4)
		part("CrossH", 14, 5, 20, 21, COL_TEXT_WHITE, 2, 0, 4)
		part("HeadsetArc", 26, 3, 20, 9, COL_SPARKS_BRIGHT, 2, 0, 3)
	elseif iconKind == "REED" then
		-- Capt. Marcus Reed / Ironhaven Armored Vanguard Twin-Chevron Shield
		part("ArmorPlate", 26, 26, 20, 21, Color3.fromRGB(70, 46, 12), 7, 0, 1)
		part("PlateCore", 20, 20, 20, 21, Color3.fromRGB(28, 20, 10), 5, 0, 2)
		part("ChevTopL", 11, 4, 16, 16, COL_WARM_LUNCH, 2, -28, 4)
		part("ChevTopR", 11, 4, 24, 16, COL_WARM_LUNCH, 2, 28, 4)
		part("ChevBotL", 11, 4, 16, 24, COL_WARM_LUNCH_TEXT, 2, -28, 5)
		part("ChevBotR", 11, 4, 24, 24, COL_WARM_LUNCH_TEXT, 2, 28, 5)
	elseif iconKind == "RADIO_RADAR" or iconKind == "VOSS" then
		-- Sgt. Kaelen Voss / Recon & Tactical Sky Radar Reticle
		part("RingOuter", 26, 26, 20, 20, Color3.fromRGB(72, 52, 16), 13, 0, 1)
		part("RingCore", 18, 18, 20, 20, Color3.fromRGB(24, 20, 12), 9, 0, 2)
		part("CrossH", 24, 2, 20, 20, Color3.fromRGB(168, 128, 42), 1, 0, 3)
		part("CrossV", 2, 24, 20, 20, Color3.fromRGB(168, 128, 42), 1, 0, 3)
		part("SweepArm", 13, 3, 24, 16, COL_WARM_LUNCH, 2, -32, 4)
		part("CenterHub", 5, 5, 20, 20, COL_WARM_LUNCH_TEXT, 3, 0, 5)
		part("ThreatBlip", 5, 5, 28, 13, COL_NEWS_CRIMSON, 3, 0, 5)
	elseif iconKind == "CHEN" then
		-- Director Aria Chen / Aegis Orbital Command Diamond & Star Crest
		part("DiamondOuter", 20, 20, 20, 20, Color3.fromRGB(82, 38, 138), 4, 45, 2)
		part("DiamondInner", 13, 13, 20, 20, Color3.fromRGB(24, 14, 42), 3, 45, 3)
		part("OrbitBarH", 28, 3, 20, 20, COL_CHEN_VIOLET, 2, -18, 4)
		part("AegisCore", 7, 7, 20, 20, COL_CHEN_TEXT, 3, 45, 5)
	elseif iconKind == "BOSS_DROP" or iconKind == "VEX" then
		-- Alien Overlord Horned Crown + Glowing Void Visor
		part("HornL", 5, 13, 8, 13, COL_BOSS_PURPLE, 2, -18, 1)
		part("HornR", 5, 13, 32, 13, COL_BOSS_PURPLE, 2, 18, 1)
		part("HeadShell", 24, 26, 20, 20, Color3.fromRGB(28, 22, 44), 7, 0, 2)
		part("CrownCrest", 6, 9, 20, 8, COL_VEX_CRIMSON, 2, 0, 3)
		part("VisorL", 11, 4, 15, 19, COL_ALIEN_GREEN, 2, 18, 4)
		part("VisorR", 11, 4, 25, 19, COL_ALIEN_GREEN, 2, -18, 4)
		part("VisorCoreL", 7, 2, 15, 19, COL_VEX_CORE, 1, 18, 5)
		part("VisorCoreR", 7, 2, 25, 19, COL_VEX_CORE, 1, -18, 5)
	else
		-- Friendly Defender Commander Helmet + Emerald Shield
		part("Shoulders", 28, 11, 20, 36, Color3.fromRGB(28, 138, 84), 5, 0, 1)
		part("HeadShell", 20, 20, 20, 22, Color3.fromRGB(32, 50, 62), 7, 0, 2)
		part("HardhatDome", 24, 12, 20, 11, COL_SPARKS_GOLD, 6, 0, 3)
		part("HardhatStripe", 6, 8, 20, 8, COL_SPARKS_EMERALD, 2, 0, 4)
		part("CyanVisor", 16, 6, 20, 21, COL_SPARKS_CYAN, 3, 0, 4)
		part("Smile", 8, 3, 20, 28, Color3.fromRGB(244, 252, 255), 2, 0, 4)
	end

	return root
end

--------------------------------------------------------------------------------
-- 2. CINEMA LETTERBOX OVERLAY, `CinemaCrossfadeVeil` (`ZIndex = 11`), `SKIP INTRO [SPACE]` & Caption
--------------------------------------------------------------------------------
local cutsceneLayer = Instance.new("Frame")
cutsceneLayer.Name = "OpeningCutsceneLayer"
cutsceneLayer.Size = UDim2.fromScale(1, 1)
cutsceneLayer.BackgroundTransparency = 1
cutsceneLayer.Visible = false
cutsceneLayer.ZIndex = 10
cutsceneLayer.Parent = storyGui

-- Smooth black crossfade veil (`ZIndex = 11`, below letterbox bars `12`, caption `15`, and skip button `18`)
local cinemaCrossfadeVeil = Instance.new("Frame")
cinemaCrossfadeVeil.Name = "CinemaCrossfadeVeil"
cinemaCrossfadeVeil.Size = UDim2.fromScale(1, 1)
cinemaCrossfadeVeil.BackgroundColor3 = Color3.fromRGB(4, 6, 10)
cinemaCrossfadeVeil.BackgroundTransparency = 1
cinemaCrossfadeVeil.BorderSizePixel = 0
cinemaCrossfadeVeil.Active = false
cinemaCrossfadeVeil.ZIndex = 11
cinemaCrossfadeVeil.Parent = cutsceneLayer

-- Standalone non-blocking post-cutscene dissolve veil so camera handoffs into gameplay never pop
local postCutsceneFadeVeil = Instance.new("Frame")
postCutsceneFadeVeil.Name = "PostCutsceneFadeVeil"
postCutsceneFadeVeil.Size = UDim2.fromScale(1, 1)
postCutsceneFadeVeil.BackgroundColor3 = Color3.fromRGB(4, 6, 10)
postCutsceneFadeVeil.BackgroundTransparency = 1
postCutsceneFadeVeil.BorderSizePixel = 0
postCutsceneFadeVeil.Active = false
postCutsceneFadeVeil.Visible = false
postCutsceneFadeVeil.ZIndex = 11
postCutsceneFadeVeil.Parent = storyGui

local postFadeToken = 0
local function triggerPostCutsceneDissolve(initialAlpha: number, fadeDuration: number)
	postFadeToken += 1
	local myFadeToken = postFadeToken
	local clampedAlpha = math.clamp(initialAlpha, 0, 1)
	if clampedAlpha <= 0.02 then
		postCutsceneFadeVeil.Visible = false
		postCutsceneFadeVeil.BackgroundTransparency = 1
		return
	end
	postCutsceneFadeVeil.BackgroundTransparency = 1.0 - clampedAlpha
	postCutsceneFadeVeil.Visible = true
	TweenService:Create(
		postCutsceneFadeVeil,
		TweenInfo.new(math.max(0.10, fadeDuration), Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
		{ BackgroundTransparency = 1 }
	):Play()
	task.delay(math.max(0.10, fadeDuration) + 0.04, function()
		if postFadeToken == myFadeToken then
			postCutsceneFadeVeil.Visible = false
			postCutsceneFadeVeil.BackgroundTransparency = 1
		end
	end)
end

local function computeSceneCrossfadeAlpha(
	elapsed: number,
	cutSpecs: { { time: number, halfWindow: number } },
	totalDuration: number,
	entryWindow: number,
	exitWindow: number
): number
	local alpha = 0.0
	if entryWindow > 0 and elapsed < entryWindow then
		alpha = math.max(alpha, 1.0 - smoothStep(elapsed / entryWindow))
	end
	for _, cut in ipairs(cutSpecs) do
		local hw = math.max(0.05, cut.halfWindow)
		local delta = elapsed - cut.time
		if delta >= -hw and delta < 0 then
			local fadeOut = smoothStep((delta + hw) / hw)
			alpha = math.max(alpha, fadeOut)
		elseif delta >= 0 and delta <= hw then
			local fadeIn = 1.0 - smoothStep(delta / hw)
			alpha = math.max(alpha, fadeIn)
		end
	end
	if exitWindow > 0 and elapsed > (totalDuration - exitWindow) then
		local fadeEnd = smoothStep((elapsed - (totalDuration - exitWindow)) / exitWindow)
		alpha = math.max(alpha, fadeEnd)
	end
	return math.clamp(alpha, 0, 1)
end

local topLetterboxBar = Instance.new("Frame")
topLetterboxBar.Name = "TopBar"
topLetterboxBar.Size = UDim2.new(1, 0, 0, 52)
topLetterboxBar.Position = UDim2.fromOffset(0, 0)
topLetterboxBar.BackgroundColor3 = COL_CINEMA_BAR
topLetterboxBar.BackgroundTransparency = 0.04
topLetterboxBar.BorderSizePixel = 0
topLetterboxBar.ZIndex = 12
topLetterboxBar.Parent = cutsceneLayer

local bottomLetterboxBar = Instance.new("Frame")
bottomLetterboxBar.Name = "BottomBar"
bottomLetterboxBar.Size = UDim2.new(1, 0, 0, 68)
bottomLetterboxBar.Position = UDim2.new(0, 0, 1, -68)
bottomLetterboxBar.BackgroundColor3 = COL_CINEMA_BAR
bottomLetterboxBar.BackgroundTransparency = 0.04
bottomLetterboxBar.BorderSizePixel = 0
bottomLetterboxBar.ZIndex = 12
bottomLetterboxBar.Parent = cutsceneLayer

--------------------------------------------------------------------------------
-- AAA Sci-Fi Brushed-Titanium & Layered Glass UI Chrome Builder
--   * Multi-stop slate-navy UIGradient ((18, 27, 42) -> (9, 13, 22)), BackgroundTransparency = 0.10
--   * Outer 1.5px UIStroke (ApplyStrokeMode.Border)
--   * Top 1px inner specular rim highlight
--   * 4px left vertical faction accent bar
--   * 4 L-shaped 8x8px tactical corner brackets
--------------------------------------------------------------------------------
type TitaniumCardChrome = {
	outerStroke: UIStroke,
	topRim: Frame,
	leftAccentBar: Frame,
	cornerParts: { Frame },
}

local function applyBrushedTitaniumGlassChrome(
	card: GuiObject,
	_accentColor: Color3,
	cornerRadiusPx: number,
	zBase: number,
	_bracketSizePx: number?
): TitaniumCardChrome
	card.BackgroundColor3 = COL_OBSIDIAN_BG
	card.BackgroundTransparency = 0.06
	card.BorderSizePixel = 0
	addCorner(card, cornerRadiusPx)

	local outerStroke = addStroke(card, COL_SLATE_BORDER, 1.4, 0.08)

	-- Top 1px subtle steel bevel
	local topRim = Instance.new("Frame")
	topRim.Name = "TopSpecularRimHighlight"
	topRim.Size = UDim2.new(1, -18, 0, 1)
	topRim.Position = UDim2.fromOffset(9, 1)
	topRim.BackgroundColor3 = COL_SLATE_BORDER
	topRim.BackgroundTransparency = 0.45
	topRim.BorderSizePixel = 0
	topRim.Active = false
	topRim.ZIndex = zBase + 2
	topRim.Parent = card

	-- 3px left vertical Warm Tactical Amber-Gold (#F59E0B) primary accent spine
	local leftBar = Instance.new("Frame")
	leftBar.Name = "LeftFactionAccentBar"
	leftBar.Size = UDim2.new(0, 3, 1, -14)
	leftBar.Position = UDim2.fromOffset(5, 7)
	leftBar.BackgroundColor3 = COL_AMBER_PRIMARY
	leftBar.BackgroundTransparency = 0.02
	leftBar.BorderSizePixel = 0
	leftBar.Active = false
	leftBar.ZIndex = zBase + 3
	leftBar.Parent = card
	addCorner(leftBar, 2)

	return {
		outerStroke = outerStroke,
		topRim = topRim,
		leftAccentBar = leftBar,
		cornerParts = {},
	}
end

local function setTitaniumCardAccent(chrome: TitaniumCardChrome, _accentColor: Color3)
	chrome.outerStroke.Color = COL_SLATE_BORDER
	chrome.topRim.BackgroundColor3 = COL_SLATE_BORDER
	chrome.leftAccentBar.BackgroundColor3 = COL_AMBER_PRIMARY
end

local function resolveStoryDeviceProfile(vp: Vector2?): string
	local explicit = tostring(localPlayer:GetAttribute("ActiveDeviceProfile") or "")
	if explicit == "Console" or explicit == "Tablet" or explicit == "Phone" or explicit == "PC" then
		return explicit
	end
	local okTen, isTen = pcall(function()
		return GuiService:IsTenFootInterface()
	end)
	if (okTen and isTen) or (UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled) then
		return "Console"
	elseif UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		if vp and math.min(vp.X, vp.Y) < 600 then
			return "Phone"
		end
		return "Tablet"
	end
	return "PC"
end

local activeSkipLabelMode = "INTRO"

local function resolveSkipButtonPrompt(): string
	local plat = tostring(localPlayer:GetAttribute("ActiveInputPlatform") or "")
	local prof = resolveStoryDeviceProfile(nil)
	if plat == "Gamepad" or plat == "Console" or prof == "Console" then
		return "SKIP >> [B]"
	end
	return "SKIP >>"
end

local skipIntroBtn = Instance.new("TextButton")
skipIntroBtn.Name = "SkipIntroButton"
skipIntroBtn.Size = UDim2.fromOffset(178, 46)
skipIntroBtn.Position = UDim2.new(1, -20, 0, 12)
skipIntroBtn.AnchorPoint = Vector2.new(1, 0)
skipIntroBtn.BackgroundColor3 = Color3.fromRGB(16, 158, 102)
skipIntroBtn.BackgroundTransparency = 0.02
skipIntroBtn.BorderSizePixel = 0
skipIntroBtn.AutoButtonColor = false
skipIntroBtn.Active = true
skipIntroBtn.Selectable = true
skipIntroBtn.Font = Enum.Font.GothamBlack
skipIntroBtn.Text = ""
skipIntroBtn.TextSize = 18
skipIntroBtn.TextColor3 = COL_TEXT_WHITE
skipIntroBtn.ZIndex = 24
skipIntroBtn.Parent = cutsceneLayer

local skipBtnLabel = Instance.new("TextLabel")
skipBtnLabel.Name = "SkipPillLabel"
skipBtnLabel.Size = UDim2.new(1, -16, 1, 0)
skipBtnLabel.Position = UDim2.fromOffset(8, 0)
skipBtnLabel.BackgroundTransparency = 1
skipBtnLabel.Font = Enum.Font.GothamBlack
skipBtnLabel.Text = resolveSkipButtonPrompt()
skipBtnLabel.TextSize = 19
skipBtnLabel.TextColor3 = Color3.fromRGB(255, 244, 196)
skipBtnLabel.TextXAlignment = Enum.TextXAlignment.Center
skipBtnLabel.ZIndex = 26
skipBtnLabel.Parent = skipIntroBtn
do
	local skipEmerald = Color3.fromRGB(16, 158, 102)
	local skipEmeraldHover = Color3.fromRGB(26, 192, 126)
	local skipGoldBorder = Color3.fromRGB(252, 206, 54)
	local skipGoldText = Color3.fromRGB(255, 244, 196)

	local skipTextStroke = Instance.new("UIStroke")
	skipTextStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	skipTextStroke.Color = Color3.fromRGB(4, 16, 12)
	skipTextStroke.Thickness = 1.8
	skipTextStroke.Transparency = 0.10
	skipTextStroke.Parent = skipBtnLabel

	addCorner(skipIntroBtn, 14)
	local skipGrad = Instance.new("UIGradient")
	skipGrad.Rotation = 90
	skipGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(44, 214, 136)),
		ColorSequenceKeypoint.new(0.55, Color3.fromRGB(18, 162, 104)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(12, 124, 82)),
	})
	skipGrad.Parent = skipIntroBtn

	local skipGoldStroke = addStroke(skipIntroBtn, skipGoldBorder, 2.2, 0.04)

	local skipLeftGoldPill = Instance.new("Frame")
	skipLeftGoldPill.Name = "LeftGoldAccentBar"
	skipLeftGoldPill.Size = UDim2.new(0, 4, 1, -16)
	skipLeftGoldPill.Position = UDim2.fromOffset(7, 8)
	skipLeftGoldPill.BackgroundColor3 = skipGoldBorder
	skipLeftGoldPill.BorderSizePixel = 0
	skipLeftGoldPill.Active = false
	skipLeftGoldPill.ZIndex = 25
	skipLeftGoldPill.Parent = skipIntroBtn
	addCorner(skipLeftGoldPill, 2)

	local function highlightSkip(active: boolean)
		skipIntroBtn.BackgroundColor3 = if active then skipEmeraldHover else skipEmerald
		skipIntroBtn.BackgroundTransparency = if active then 0.0 else 0.02
		skipGoldStroke.Color = if active then Color3.fromRGB(255, 232, 118) else skipGoldBorder
		skipGoldStroke.Thickness = if active then 2.6 else 2.2
		skipBtnLabel.TextColor3 = if active then COL_TEXT_WHITE else skipGoldText
	end
	skipIntroBtn.MouseEnter:Connect(function()
		highlightSkip(true)
	end)
	skipIntroBtn.MouseLeave:Connect(function()
		highlightSkip(false)
	end)
	skipIntroBtn.SelectionGained:Connect(function()
		highlightSkip(true)
	end)
	skipIntroBtn.SelectionLost:Connect(function()
		highlightSkip(false)
	end)
end

local captionPill = Instance.new("Frame")
captionPill.Name = "CinemaCaptionPill"
captionPill.Size = UDim2.fromOffset(780, 108)
captionPill.Position = UDim2.new(0.5, 0, 1, -18)
captionPill.AnchorPoint = Vector2.new(0.5, 1)
captionPill.ZIndex = 15
captionPill.Parent = cutsceneLayer

local captionStroke: UIStroke
local captionEqBars: { Frame } = {}
local activeCaptionKey = ""
local setCinemaCaption: (
	iconKey: string,
	text: string,
	borderCol: Color3,
	textCol: Color3,
	widthPx: number?,
	eyebrowOverride: string?,
	subtitleOverride: string?
) -> ()

;(function()
	local captionChrome = applyBrushedTitaniumGlassChrome(captionPill, COL_WARM_LUNCH, 11, 15, 9)
	captionStroke = captionChrome.outerStroke

	local captionPortraitRim = Instance.new("Frame")
	captionPortraitRim.Name = "SubtitleEmblemFrame"
	captionPortraitRim.Size = UDim2.fromOffset(74, 74)
	captionPortraitRim.Position = UDim2.fromOffset(16, 17)
	captionPortraitRim.BackgroundColor3 = COL_OBSIDIAN_ELEVATED
	captionPortraitRim.BackgroundTransparency = 0.06
	captionPortraitRim.BorderSizePixel = 0
	captionPortraitRim.ZIndex = 16
	captionPortraitRim.Parent = captionPill
	addCorner(captionPortraitRim, 11)
	local captionPortraitStroke = addStroke(captionPortraitRim, COL_SLATE_BORDER, 1.4, 0.12)

	local captionIcons: { [string]: Frame } = {
		LUNCH = buildVectorBadgeIcon(captionPortraitRim, "LUNCH", 66, Vector2.new(4, 4), 17),
		UFO_NEWS = buildVectorBadgeIcon(captionPortraitRim, "UFO_NEWS", 66, Vector2.new(4, 4), 17),
		DEFEND = buildVectorBadgeIcon(captionPortraitRim, "DEFEND", 66, Vector2.new(4, 4), 17),
		BOSS_DROP = buildVectorBadgeIcon(captionPortraitRim, "BOSS_DROP", 66, Vector2.new(4, 4), 17),
		VICTORY = buildVectorBadgeIcon(captionPortraitRim, "VICTORY", 66, Vector2.new(4, 4), 17),
	}

	local captionEyebrowLabel = Instance.new("TextLabel")
	captionEyebrowLabel.Name = "CinemaTelemetryEyebrow"
	captionEyebrowLabel.Size = UDim2.new(1, -156, 0, 15)
	captionEyebrowLabel.Position = UDim2.fromOffset(102, 8)
	captionEyebrowLabel.BackgroundTransparency = 1
	captionEyebrowLabel.Font = Enum.Font.GothamBold
	captionEyebrowLabel.Text = "CINEMA // SCENE 01  |  LEO'S HOME"
	captionEyebrowLabel.TextSize = 12
	captionEyebrowLabel.TextColor3 = Color3.fromRGB(168, 198, 232)
	captionEyebrowLabel.TextXAlignment = Enum.TextXAlignment.Left
	captionEyebrowLabel.ZIndex = 18
	captionEyebrowLabel.Parent = captionPill

	local captionEqHost = Instance.new("Frame")
	captionEqHost.Name = "CinemaWaveformHost"
	captionEqHost.Size = UDim2.fromOffset(27, 16)
	captionEqHost.Position = UDim2.new(1, -16, 0, 9)
	captionEqHost.AnchorPoint = Vector2.new(1, 0)
	captionEqHost.BackgroundTransparency = 1
	captionEqHost.ZIndex = 18
	captionEqHost.Parent = captionPill

	for barIdx = 1, 5 do
		local cBar = Instance.new("Frame")
		cBar.Name = "CinemaEqBar_" .. tostring(barIdx)
		cBar.Size = UDim2.fromOffset(3, 7)
		cBar.Position = UDim2.fromOffset((barIdx - 1) * 6, 16)
		cBar.AnchorPoint = Vector2.new(0, 1)
		cBar.BackgroundColor3 = COL_WARM_LUNCH
		cBar.BorderSizePixel = 0
		cBar.ZIndex = 19
		cBar.Parent = captionEqHost
		addCorner(cBar, 1)
		table.insert(captionEqBars, cBar)
	end

	local captionLabel = Instance.new("TextLabel")
	captionLabel.Name = "BadgeLabel"
	captionLabel.Size = UDim2.new(1, -120, 0, 24)
	captionLabel.Position = UDim2.fromOffset(102, 23)
	captionLabel.BackgroundTransparency = 1
	captionLabel.Font = Enum.Font.GothamBlack
	captionLabel.Text = "SUNDAY LUNCH IN LEO'S CITY"
	captionLabel.TextSize = 20
	captionLabel.TextColor3 = COL_WARM_LUNCH_TEXT
	captionLabel.TextXAlignment = Enum.TextXAlignment.Left
	captionLabel.TextTruncate = Enum.TextTruncate.AtEnd
	captionLabel.ZIndex = 18
	captionLabel.Parent = captionPill
	do
		local hlStroke = Instance.new("UIStroke")
		hlStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
		hlStroke.Color = Color3.fromRGB(4, 8, 14)
		hlStroke.Thickness = 1.8
		hlStroke.Transparency = 0.20
		hlStroke.Parent = captionLabel
	end

	local captionSubLabel = Instance.new("TextLabel")
	captionSubLabel.Name = "NarrativeSubtitleLabel"
	captionSubLabel.Size = UDim2.new(1, -120, 0, 54)
	captionSubLabel.Position = UDim2.fromOffset(102, 48)
	captionSubLabel.BackgroundTransparency = 1
	captionSubLabel.Font = Enum.Font.GothamBold
	captionSubLabel.Text = "Warm conversation around the family table before the sky darkens."
	captionSubLabel.TextSize = 23
	captionSubLabel.TextWrapped = true
	captionSubLabel.TextYAlignment = Enum.TextYAlignment.Top
	captionSubLabel.TextColor3 = Color3.fromRGB(248, 251, 255)
	captionSubLabel.TextXAlignment = Enum.TextXAlignment.Left
	captionSubLabel.TextTruncate = Enum.TextTruncate.AtEnd
	captionSubLabel.ZIndex = 18
	captionSubLabel.Parent = captionPill
	do
		local subStroke = Instance.new("UIStroke")
		subStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
		subStroke.Color = Color3.fromRGB(4, 8, 14)
		subStroke.Thickness = 1.8
		subStroke.Transparency = 0.20
		subStroke.Parent = captionSubLabel
	end

	local DEFAULT_CINEMA_SUBTITLES: { [string]: { eyebrow: string, sub: string } } = {
		LUNCH = {
			eyebrow = "CINEMA // SCENE 01  |  IRONHAVEN HIGH-RISE  12:14",
			sub = "Dad, Mom, Leo, and his little sister share a warm Sunday lunch together.",
		},
		UFO_NEWS = {
			eyebrow = "EMERGENCY BROADCAST // FREQ 144.8 MHz  |  RED ALERT",
			sub = "Colossal alien dreadnought detected descending over Leo Plaza.",
		},
		DEFEND = {
			eyebrow = "DEFENDER COMMAND // GRAND AVENUE EVACUATION",
			sub = "Escort evacuating families into the HQ Safe Shelter perimeter!",
		},
		BOSS_DROP = {
			eyebrow = "ORBITAL THREAT // HIGH-ENERGY DROP POD LANDFALL",
			sub = "Heavy armored vanguard deployed -- target glowing core weakpoints!",
		},
		VICTORY = {
			eyebrow = "DEFENDER COMMAND // IRONHAVEN LIBERATION",
			sub = "Mothership repelled -- citizens and shelters across Leo's City are safe!",
		},
	}

	setCinemaCaption = function(
		iconKey: string,
		text: string,
		_borderCol: Color3,
		_textCol: Color3,
		widthPx: number?,
		eyebrowOverride: string?,
		subtitleOverride: string?
	)
		local fallbackMeta = DEFAULT_CINEMA_SUBTITLES[iconKey] or DEFAULT_CINEMA_SUBTITLES.DEFEND
		local eyebrow = eyebrowOverride or fallbackMeta.eyebrow
		local subLine = subtitleOverride or fallbackMeta.sub
		local key = iconKey .. "|" .. text .. "|" .. eyebrow .. "|" .. subLine
		if activeCaptionKey == key then
			return
		end
		activeCaptionKey = key
		for k, frame in pairs(captionIcons) do
			frame.Visible = (k == iconKey)
		end
		local resolvedWidth = math.max(760, (widthPx or 500) + 320)
		captionPill.Size = UDim2.fromOffset(resolvedWidth, 108)
		setTitaniumCardAccent(captionChrome, COL_AMBER_PRIMARY)
		captionPortraitStroke.Color = COL_SLATE_BORDER
		captionEyebrowLabel.Text = eyebrow
		captionEyebrowLabel.TextColor3 = COL_AMBER_PRIMARY
		captionLabel.Text = text
		captionLabel.TextColor3 = COL_TEXT_WHITE
		captionSubLabel.Text = subLine
		captionSubLabel.TextColor3 = COL_TEXT_MUTED_SILVER
		for _, cBar in ipairs(captionEqBars) do
			cBar.BackgroundColor3 = COL_AMBER_PRIMARY
		end
	end
end)()

local function getSafeTopScaled(): number
	local insetY = 46
	local ok, inset = pcall(function()
		return GuiService:GetGuiInset()
	end)
	if ok and typeof(inset) == "Vector2" and inset.Y > 0 then
		insetY = math.max(46, inset.Y)
	end
	local scale = math.max(0.65, uiScale.Scale)
	return math.ceil(insetY / scale)
end

local emotePillRef: Frame? = nil
local emotePillAnimating = false
local radioPillRef: Frame? = nil
local radioPillAnimating = false

local function getEmoteRestY(): number
	local bossActive = ((tonumber(Workspace:GetAttribute("ActiveRaidBossCount")) or 0) > 0)
		or ((tonumber(localPlayer:GetAttribute("MissionStep")) or 1) == 2)
		or (tostring(Workspace:GetAttribute("ActiveBossName") or "") ~= "")
	if bossActive then
		return getSafeTopScaled() + 174
	end
	return getSafeTopScaled() + 78
end

local function getRadioRestY(): number
	return math.max(296, getSafeTopScaled() + 244)
end

local camScaleConn: RBXScriptConnection? = nil
local function updateStoryScale()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local vp = cam.ViewportSize
	if vp.X > 0 and vp.Y > 0 then
		local devProfile = resolveStoryDeviceProfile(vp)
		if devProfile == "Console" then
			uiScale.Scale = math.clamp(math.min(vp.X / 1080, vp.Y / 620), 0.92, 1.28)
		elseif devProfile == "Tablet" then
			uiScale.Scale = math.clamp(math.min(vp.X / 1100, vp.Y / 660), 0.85, 1.15)
		elseif devProfile == "Phone" then
			uiScale.Scale = math.clamp(math.min(vp.X / 1240, vp.Y / 700), 0.68, 0.96)
		else
			uiScale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 720), 0.82, 1.14)
		end
	end
	skipBtnLabel.Text = resolveSkipButtonPrompt()
	local safeTop = getSafeTopScaled()
	local barHeight = math.max(72, safeTop + 58)
	topLetterboxBar.Size = UDim2.new(1, 0, 0, barHeight)
	local skipTop = math.max(12, barHeight - 54)
	skipIntroBtn.Position = UDim2.new(1, -20, 0, skipTop)
	if emotePillRef and not emotePillAnimating then
		emotePillRef.Position = UDim2.new(0.5, 0, 0, getEmoteRestY())
	end
	if radioPillRef and radioPillRef.Visible and not radioPillAnimating then
		radioPillRef.Position = UDim2.fromOffset(16, getRadioRestY())
	end
end

localPlayer:GetAttributeChangedSignal("ActiveDeviceProfile"):Connect(updateStoryScale)
localPlayer:GetAttributeChangedSignal("ActiveInputPlatform"):Connect(updateStoryScale)

local function bindViewportScale()
	if camScaleConn then
		camScaleConn:Disconnect()
		camScaleConn = nil
	end
	local cam = Workspace.CurrentCamera
	if cam then
		camScaleConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateStoryScale)
		updateStoryScale()
	end
end
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindViewportScale)
bindViewportScale()

--------------------------------------------------------------------------------
-- 3. BIG TV & TABLET GAMEPLAY WAVE ALERT PILL (`430x68px`, `24px` GothamBlack + 2px Stroke)
--------------------------------------------------------------------------------
local emotePill = Instance.new("Frame")
emotePill.Name = "GameplayVisualEmotePill"
emotePill.Size = UDim2.fromOffset(430, 68)
emotePill.Position = UDim2.new(0.5, 0, 0, getEmoteRestY())
emotePill.AnchorPoint = Vector2.new(0.5, 0)
emotePill.Visible = false
emotePill.ZIndex = 8
emotePill.Parent = storyGui
local emotePillChrome = applyBrushedTitaniumGlassChrome(emotePill, COL_VEX_CRIMSON, 10, 8, 8)
local emotePillStroke = emotePillChrome.outerStroke
emotePillRef = emotePill

local emoteBossIcon = buildVectorBadgeIcon(emotePill, "VEX", 52, Vector2.new(14, 8), 11)
local emoteClearIcon = buildVectorBadgeIcon(emotePill, "SPARKS", 52, Vector2.new(14, 8), 11)
local emoteUfoIcon = buildVectorBadgeIcon(emotePill, "UFO_NEWS", 52, Vector2.new(14, 8), 11)
local emoteVictoryIcon = buildVectorBadgeIcon(emotePill, "VICTORY", 52, Vector2.new(14, 8), 11)
emoteClearIcon.Visible = false
emoteUfoIcon.Visible = false
emoteVictoryIcon.Visible = false

local emoteTextLabel = Instance.new("TextLabel")
emoteTextLabel.Name = "EmoteWordLabel"
emoteTextLabel.Size = UDim2.new(1, -86, 1, 0)
emoteTextLabel.Position = UDim2.fromOffset(74, 0)
emoteTextLabel.BackgroundTransparency = 1
emoteTextLabel.Font = Enum.Font.GothamBlack
emoteTextLabel.Text = "BOSS FIGHT!"
emoteTextLabel.TextSize = 24
emoteTextLabel.TextColor3 = COL_TEXT_WHITE
emoteTextLabel.TextXAlignment = Enum.TextXAlignment.Center
emoteTextLabel.ZIndex = 12
emoteTextLabel.Parent = emotePill

local emoteTextStroke = Instance.new("UIStroke")
emoteTextStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
emoteTextStroke.Color = Color3.fromRGB(4, 8, 14)
emoteTextStroke.Thickness = 2.0
emoteTextStroke.Transparency = 0.14
emoteTextStroke.Parent = emoteTextLabel

local cutsceneActive = false
local cutsceneKind = "NONE"
local cutsceneStartedAt = 0.0
local cutsceneRunToken = 0
local emoteToken = 0
local lastEmoteShownAt = -10.0

local function hideEmotePillImmediate()
	emoteToken += 1
	emotePillAnimating = false
	emotePill.Visible = false
end

local function isAnyBlockingShopOrMenuOpen(): boolean
	if localPlayer:GetAttribute("HomeMenuActive") == true then
		return true
	end
	if localPlayer:GetAttribute("InCommandLobby") == true then
		return true
	end
	local activeModal = tostring(localPlayer:GetAttribute("ActiveModal") or "")
	if activeModal ~= "" then
		return true
	end
	if
		localPlayer:GetAttribute("WODModalOpen_Garage") == true
		or localPlayer:GetAttribute("WODModalOpen_Weapons") == true
		or localPlayer:GetAttribute("WODModalOpen_Armory") == true
		or localPlayer:GetAttribute("WODModalOpen_Wardrobe") == true
		or localPlayer:GetAttribute("WODModalOpen_Settings") == true
		or localPlayer:GetAttribute("WODModalOpen_Map") == true
		or localPlayer:GetAttribute("SpeedShopOpen") == true
	then
		return true
	end
	return false
end

local function showGameplayEmotePill(kind: string)
	if cutsceneActive or isAnyBlockingShopOrMenuOpen() then
		return
	end
	local now = os.clock()
	if now - lastEmoteShownAt < 0.40 then
		return
	end
	lastEmoteShownAt = now

	emoteToken += 1
	local myToken = emoteToken
	emotePillAnimating = true

	local pillText = "WAVE CLEAR!"
	local strokeCol = COL_SPARKS_EMERALD
	local textCol = COL_SPARKS_BRIGHT
	local iconMode = "CLEAR"
	local widthPx = 212
	local isAlertSting = false

	if kind == "BOSS_FIGHT" then
		pillText = "BOSS FIGHT!"
		strokeCol = COL_BOSS_PURPLE
		textCol = COL_BOSS_TEXT
		iconMode = "BOSS"
		widthPx = 212
		isAlertSting = true
	elseif kind == "BIO_SPIDER" then
		pillText = "FAST BIO-SPIDERS!"
		strokeCol = COL_ALIEN_GREEN
		textCol = COL_SPARKS_BRIGHT
		iconMode = "UFO"
		widthPx = 248
		isAlertSting = true
	elseif kind == "SCOUT_SAUCER" then
		pillText = "FLYING UFOs - AIM UP!"
		strokeCol = COL_DEFEND_CYAN
		textCol = COL_DEFEND_TEXT
		iconMode = "UFO"
		widthPx = 268
		isAlertSting = true
	elseif kind == "GOLIATH_BRUTE" then
		pillText = "ARMORED GOLIATH!"
		strokeCol = COL_VEX_CRIMSON
		textCol = COL_NEWS_BRIGHT
		iconMode = "BOSS"
		widthPx = 248
		isAlertSting = true
	elseif kind == "MOTHERSHIP_FINALE" then
		pillText = "FINAL WAVE: OVERLORD!"
		strokeCol = COL_BOSS_PURPLE
		textCol = COL_BOSS_TEXT
		iconMode = "BOSS"
		widthPx = 278
		isAlertSting = true
	elseif kind == "VICTORY" then
		pillText = "LEO'S CITY IS SAVED!"
		strokeCol = COL_GOLD
		textCol = COL_WARM_LUNCH_TEXT
		iconMode = "VICTORY"
		widthPx = 264
		isAlertSting = false
	end

	emoteBossIcon.Visible = (iconMode == "BOSS")
	emoteClearIcon.Visible = (iconMode == "CLEAR")
	emoteUfoIcon.Visible = (iconMode == "UFO")
	emoteVictoryIcon.Visible = (iconMode == "VICTORY")

	emotePill.Size = UDim2.fromOffset(math.max(430, widthPx + 184), 68)
	setTitaniumCardAccent(emotePillChrome, strokeCol)
	emotePillStroke.Transparency = 0.12
	emoteTextLabel.Text = pillText
	emoteTextLabel.TextColor3 = textCol
	emoteTextLabel.TextTransparency = 0
	emoteTextStroke.Transparency = 0.14

	local restY = getEmoteRestY()
	emotePill.BackgroundTransparency = 0.10
	emotePill.Position = UDim2.new(0.5, 0, 0, restY - 12)
	emotePill.Visible = true

	if isAlertSting then
		playBossFightAlertSting()
	else
		playWaveClearSting()
	end

	TweenService:Create(
		emotePill,
		TweenInfo.new(0.20, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Position = UDim2.new(0.5, 0, 0, restY) }
	):Play()

	task.delay(2.25, function()
		if emoteToken ~= myToken then
			return
		end
		local exitRestY = getEmoteRestY()
		TweenService:Create(emotePill, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Position = UDim2.new(0.5, 0, 0, exitRestY - 10),
			BackgroundTransparency = 1,
		}):Play()
		TweenService:Create(emotePillStroke, TweenInfo.new(0.20), { Transparency = 1 }):Play()
		TweenService:Create(emoteTextLabel, TweenInfo.new(0.20), { TextTransparency = 1 }):Play()
		TweenService:Create(emoteTextStroke, TweenInfo.new(0.20), { Transparency = 1 }):Play()
		task.delay(0.24, function()
			if emoteToken == myToken then
				emotePillAnimating = false
				emotePill.Visible = false
			end
		end)
	end)
end

--------------------------------------------------------------------------------
-- 3B. AAA BRUSHED-TITANIUM & LAYERED GLASS TACTICAL RADIO COMMS CARD (`384x78px`, `4.8s` HOLD)
--     Faction Accents:
--       * Cyan    -> Chief Sparks (HQ Defender Command, 144.8 MHz)
--       * Emerald -> Dr. Elena Vance / Shelter Medic (Xeno-Bio & Evac, 146.2 MHz)
--       * Amber   -> Capt. Marcus Reed / Sgt. Kaelen Voss / Sky Radar (Armor & Recon, 148.5 MHz)
--       * Violet  -> Director Aria Chen (Aegis Orbital Command, 151.4 MHz)
--       * Crimson -> Boss Alert / Mothership Threat (Red Alert, 155.0 MHz)
--------------------------------------------------------------------------------
type PendingRadioTransmission = {
	speaker: string,
	message: string,
	accentMode: string,
	durationSec: number,
	queuedAt: number,
}

local pendingPostCutsceneRadio: PendingRadioTransmission? = nil
local hasPlayedFirstDeployFamilyMovie = false
local checkInitialDeployedCityState: (() -> ())? = nil
local startOpeningFamilyStoryMovie: () -> () = function() end
local startFrontlineArrivalMiniCutscene: (() -> ())? = nil
local cleanupCutsceneRef: ((wasSkipped: boolean?) -> ())? = nil
if localPlayer:GetAttribute("PlayedFirstDeployFamilyMovie") == nil then
	localPlayer:SetAttribute("PlayedFirstDeployFamilyMovie", false)
end
local hideTacticalRadioImmediate: () -> ()
local showTacticalRadioTransmission: (
	speaker: string,
	message: string,
	accentMode: string,
	queueDuringCutscene: boolean?,
	durationSec: number?
) -> ()
local queueTacticalRadioTransmission: (
	speaker: string,
	message: string,
	accentMode: string,
	durationSec: number?
) -> ()
local routeSpeciesDebutToTacticalRadio: (movieId: string) -> ()

do
local RADIO_CARD_W = 258
local RADIO_CARD_H = 82
local RADIO_OFFSCREEN_X = -(RADIO_CARD_W + 28)
local COL_RADIO_AMBER = Color3.fromRGB(255, 184, 48)

local radioPill = Instance.new("Frame")
radioPill.Name = "TacticalRadioCommsPill"
radioPill.Size = UDim2.fromOffset(RADIO_CARD_W, RADIO_CARD_H)
radioPill.Position = UDim2.fromOffset(RADIO_OFFSCREEN_X, getRadioRestY())
radioPill.AnchorPoint = Vector2.new(0, 0)
radioPill.Visible = false
radioPill.ZIndex = 9
radioPill.Parent = storyGui
local radioCardChrome = applyBrushedTitaniumGlassChrome(radioPill, COL_DEFEND_CYAN, 10, 9, 8)
local radioPillStroke = radioCardChrome.outerStroke
radioPillRef = radioPill

-- Recessed glowing portrait/emblem housing (46x46px)
local radioPortraitHousing = Instance.new("Frame")
radioPortraitHousing.Name = "TacticalPortraitBadge"
radioPortraitHousing.Size = UDim2.fromOffset(46, 46)
radioPortraitHousing.Position = UDim2.fromOffset(10, 18)
radioPortraitHousing.BackgroundColor3 = Color3.fromRGB(9, 14, 23)
radioPortraitHousing.BackgroundTransparency = 0.10
radioPortraitHousing.BorderSizePixel = 0
radioPortraitHousing.ZIndex = 11
radioPortraitHousing.Parent = radioPill
addCorner(radioPortraitHousing, 9)
local radioPortraitStroke = addStroke(radioPortraitHousing, COL_DEFEND_CYAN, 1.5, 0.20)

local radioPortraits: { [string]: Frame } = {
	SPARKS = buildVectorBadgeIcon(radioPortraitHousing, "SPARKS", 38, Vector2.new(4, 4), 12),
	VANCE = buildVectorBadgeIcon(radioPortraitHousing, "VANCE", 38, Vector2.new(4, 4), 12),
	MEDIC = buildVectorBadgeIcon(radioPortraitHousing, "RADIO_MEDIC", 38, Vector2.new(4, 4), 12),
	REED = buildVectorBadgeIcon(radioPortraitHousing, "REED", 38, Vector2.new(4, 4), 12),
	VOSS = buildVectorBadgeIcon(radioPortraitHousing, "VOSS", 38, Vector2.new(4, 4), 12),
	RADAR = buildVectorBadgeIcon(radioPortraitHousing, "RADIO_RADAR", 38, Vector2.new(4, 4), 12),
	CHEN = buildVectorBadgeIcon(radioPortraitHousing, "CHEN", 38, Vector2.new(4, 4), 12),
	BOSS = buildVectorBadgeIcon(radioPortraitHousing, "VEX", 38, Vector2.new(4, 4), 12),
}
for pKey, pFrame in pairs(radioPortraits) do
	pFrame.Visible = (pKey == "SPARKS")
end

-- Tiny glowing live TX beacon dot on bottom-right corner of portrait housing
local radioLiveDot = Instance.new("Frame")
radioLiveDot.Name = "LiveTxDot"
radioLiveDot.Size = UDim2.fromOffset(8, 8)
radioLiveDot.Position = UDim2.new(1, -2, 1, -2)
radioLiveDot.AnchorPoint = Vector2.new(1, 1)
radioLiveDot.BackgroundColor3 = COL_DEFEND_CYAN
radioLiveDot.BorderSizePixel = 0
radioLiveDot.ZIndex = 18
radioLiveDot.Parent = radioPortraitHousing
addCorner(radioLiveDot, 4)
addStroke(radioLiveDot, Color3.fromRGB(9, 13, 22), 1.2, 0.05)

-- Hidden legacy frequency telemetry line (kept for reference compatibility, hidden for clean TV/Tablet layout)
local radioEyebrowLabel = Instance.new("TextLabel")
radioEyebrowLabel.Name = "RadioFreqEyebrowLabel"
radioEyebrowLabel.Size = UDim2.fromOffset(1, 1)
radioEyebrowLabel.Position = UDim2.fromOffset(64, 4)
radioEyebrowLabel.BackgroundTransparency = 1
radioEyebrowLabel.Font = Enum.Font.Code
radioEyebrowLabel.Text = ""
radioEyebrowLabel.TextSize = 9
radioEyebrowLabel.Visible = false
radioEyebrowLabel.Parent = radioPill

-- Bold speaker callsign (`12px` GothamBlack)
local radioSpeakerLabel = Instance.new("TextLabel")
radioSpeakerLabel.Name = "SpeakerTagLabel"
radioSpeakerLabel.Size = UDim2.fromOffset(152, 16)
radioSpeakerLabel.Position = UDim2.fromOffset(64, 7)
radioSpeakerLabel.BackgroundTransparency = 1
radioSpeakerLabel.Font = Enum.Font.GothamBlack
radioSpeakerLabel.Text = "CHIEF SPARKS"
radioSpeakerLabel.TextSize = 12
radioSpeakerLabel.TextColor3 = COL_DEFEND_TEXT
radioSpeakerLabel.TextXAlignment = Enum.TextXAlignment.Left
radioSpeakerLabel.TextTruncate = Enum.TextTruncate.AtEnd
radioSpeakerLabel.ZIndex = 13
radioSpeakerLabel.Parent = radioPill
do
	local spkStroke = Instance.new("UIStroke")
	spkStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	spkStroke.Color = Color3.fromRGB(4, 8, 14)
	spkStroke.Thickness = 1.3
	spkStroke.Transparency = 0.25
	spkStroke.Parent = radioSpeakerLabel
end

-- Live 5-bar animated audio equalizer waveform
local radioEqHost = Instance.new("Frame")
radioEqHost.Name = "EqualizerBarsHost"
radioEqHost.Size = UDim2.fromOffset(27, 14)
radioEqHost.Position = UDim2.new(1, -10, 0, 8)
radioEqHost.AnchorPoint = Vector2.new(1, 0)
radioEqHost.BackgroundTransparency = 1
radioEqHost.ZIndex = 13
radioEqHost.Parent = radioPill

local radioEqBars: { Frame } = {}
for barIdx = 1, 5 do
	local bar = Instance.new("Frame")
	bar.Name = "EqBar_" .. tostring(barIdx)
	bar.Size = UDim2.fromOffset(3, 8)
	bar.Position = UDim2.fromOffset((barIdx - 1) * 6, 14)
	bar.AnchorPoint = Vector2.new(0, 1)
	bar.BackgroundColor3 = COL_DEFEND_CYAN
	bar.BorderSizePixel = 0
	bar.ZIndex = 14
	bar.Parent = radioEqHost
	addCorner(bar, 1)
	table.insert(radioEqBars, bar)
end

-- Crisp High-Contrast Wrapped Radio Message Text (`14px` GothamBold, `#F8FBFF` + dark UIStroke)
local radioMessageLabel = Instance.new("TextLabel")
radioMessageLabel.Name = "VoiceMessageLabel"
radioMessageLabel.Size = UDim2.fromOffset(184, 50)
radioMessageLabel.Position = UDim2.fromOffset(64, 24)
radioMessageLabel.BackgroundTransparency = 1
radioMessageLabel.Font = Enum.Font.GothamBold
radioMessageLabel.Text = "Hold Grand Avenue!"
radioMessageLabel.TextSize = 14
radioMessageLabel.TextColor3 = Color3.fromRGB(248, 251, 255)
radioMessageLabel.TextXAlignment = Enum.TextXAlignment.Left
radioMessageLabel.TextYAlignment = Enum.TextYAlignment.Top
radioMessageLabel.TextWrapped = true
radioMessageLabel.TextScaled = false
radioMessageLabel.TextTruncate = Enum.TextTruncate.AtEnd
radioMessageLabel.ZIndex = 13
radioMessageLabel.Parent = radioPill
do
	local msgStroke = Instance.new("UIStroke")
	msgStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	msgStroke.Color = Color3.fromRGB(4, 8, 14)
	msgStroke.Thickness = 1.4
	msgStroke.Transparency = 0.25
	msgStroke.Parent = radioMessageLabel
end

-- Thin bottom transmission duration progress filament
local radioTimerBar = Instance.new("Frame")
radioTimerBar.Name = "TransmissionHoldProgress"
radioTimerBar.Size = UDim2.new(1, -20, 0, 2)
radioTimerBar.Position = UDim2.new(0, 10, 1, -4)
radioTimerBar.BackgroundColor3 = COL_DEFEND_CYAN
radioTimerBar.BackgroundTransparency = 0.35
radioTimerBar.BorderSizePixel = 0
radioTimerBar.ZIndex = 14
radioTimerBar.Parent = radioPill
addCorner(radioTimerBar, 1)

local radioToken = 0
local lastRadioChirpAt = -10.0
local lastAnyRadioDisplayedAt = -30.0
local lastFrontlineDeployAt = os.clock()
local radioActiveStartedAt = 0.0
local radioActiveHoldSec = 4.2

hideTacticalRadioImmediate = function()
	radioToken += 1
	radioPillAnimating = false
	radioPill.Visible = false
end

local wasInCommandLobbyState = (localPlayer:GetAttribute("InCommandLobby") == true)
local isCurrentlyDeployedInCity = false

local function handlePlayerDeployedToCity()
	if isCurrentlyDeployedInCity then
		return
	end
	if localPlayer:GetAttribute("InCommandLobby") == true then
		return
	end
	isCurrentlyDeployedInCity = true
	wasInCommandLobbyState = false
	lastFrontlineDeployAt = os.clock()
	pendingPostCutsceneRadio = nil
	hideTacticalRadioImmediate()

	if not hasPlayedFirstDeployFamilyMovie then
		hasPlayedFirstDeployFamilyMovie = true
		localPlayer:SetAttribute("PlayedFirstDeployFamilyMovie", true)
		localPlayer:SetAttribute("StoryCutscenePlaying", true)
		localPlayer:SetAttribute("WODIntroCamActive", true)
		task.defer(function()
			if localPlayer:GetAttribute("InCommandLobby") ~= true and localPlayer:GetAttribute("HomeMenuActive") ~= true then
				if not (cutsceneActive and cutsceneKind == "OPENING") then
					startOpeningFamilyStoryMovie()
				end
			elseif not cutsceneActive then
				localPlayer:SetAttribute("StoryCutscenePlaying", false)
				localPlayer:SetAttribute("WODIntroCamActive", false)
			end
		end)
	elseif startFrontlineArrivalMiniCutscene then
		task.defer(function()
			if localPlayer:GetAttribute("InCommandLobby") ~= true and localPlayer:GetAttribute("HomeMenuActive") ~= true then
				if not (cutsceneActive and cutsceneKind == "OPENING") and startFrontlineArrivalMiniCutscene then
					startFrontlineArrivalMiniCutscene()
				end
			end
		end)
	end
end

checkInitialDeployedCityState = function()
	if localPlayer:GetAttribute("HasDeployedOnce") == true and localPlayer:GetAttribute("InCommandLobby") ~= true then
		handlePlayerDeployedToCity()
	end
end

localPlayer:GetAttributeChangedSignal("InCommandLobby"):Connect(function()
	local nowInLobby = (localPlayer:GetAttribute("InCommandLobby") == true)
	if nowInLobby then
		wasInCommandLobbyState = true
		isCurrentlyDeployedInCity = false
		if cutsceneActive and (cutsceneKind == "FRONTLINE_ARRIVAL" or cutsceneKind == "OPENING") then
			-- Abort deploy cutscene cleanly if player immediately returned to lobby
			if cleanupCutsceneRef then
				cleanupCutsceneRef(true)
			else
				pcall(function()
					RunService:UnbindFromRenderStep(CUTSCENE_BIND_NAME)
				end)
				cutsceneActive = false
				cutsceneKind = "NONE"
				cutsceneLayer.Visible = false
				localPlayer:SetAttribute("StoryCutscenePlaying", false)
				localPlayer:SetAttribute("WODIntroCamActive", false)
			end
		end
		hideEmotePillImmediate()
		hideTacticalRadioImmediate()
	elseif localPlayer:GetAttribute("InCommandLobby") == false then
		if wasInCommandLobbyState or localPlayer:GetAttribute("HasDeployedOnce") == true then
			handlePlayerDeployedToCity()
		end
	end
end)

localPlayer:GetAttributeChangedSignal("HasDeployedOnce"):Connect(function()
	if localPlayer:GetAttribute("HasDeployedOnce") == true and localPlayer:GetAttribute("InCommandLobby") ~= true then
		handlePlayerDeployedToCity()
	end
end)

local function isRadioCommsBlocked(): boolean
	if cutsceneActive or localPlayer:GetAttribute("StoryCutscenePlaying") == true then
		return true
	end
	return isAnyBlockingShopOrMenuOpen()
end

local function resolveRadioFactionTheme(
	rawSpeaker: string,
	rawAccentMode: string
): (Color3, Color3, string, string, string)
	local upperSpeaker = string.upper(rawSpeaker)
	local upperAccent = string.upper(rawAccentMode)

	-- Auto-resolve NPC persona -> Faction Color, Emblem Key, Callsign & Frequency
	if string.find(upperSpeaker, "VANCE", 1, true) ~= nil or string.find(upperSpeaker, "ELENA", 1, true) ~= nil then
		local callsign = if string.find(upperSpeaker, "//", 1, true) ~= nil
			then upperSpeaker
			else "DR. ELENA VANCE // XENO-BIO LAB"
		return COL_SPARKS_EMERALD, COL_SPARKS_BRIGHT, "VANCE", callsign, "COMMS // LIVE FREQ 146.2 MHz"
	elseif string.find(upperSpeaker, "CHEN", 1, true) ~= nil or string.find(upperSpeaker, "ARIA", 1, true) ~= nil then
		local callsign = if string.find(upperSpeaker, "//", 1, true) ~= nil
			then upperSpeaker
			else "DIRECTOR ARIA CHEN // AEGIS COMMAND"
		return COL_CHEN_VIOLET, COL_CHEN_TEXT, "CHEN", callsign, "COMMS // LIVE FREQ 151.4 MHz"
	elseif string.find(upperSpeaker, "REED", 1, true) ~= nil or string.find(upperSpeaker, "MARCUS", 1, true) ~= nil then
		local callsign = if string.find(upperSpeaker, "//", 1, true) ~= nil
			then upperSpeaker
			else "CAPT. MARCUS REED // ARMOR VANGUARD"
		return COL_RADIO_AMBER, COL_WARM_LUNCH_TEXT, "REED", callsign, "COMMS // LIVE FREQ 148.5 MHz"
	elseif string.find(upperSpeaker, "VOSS", 1, true) ~= nil or string.find(upperSpeaker, "KAELEN", 1, true) ~= nil then
		local callsign = if string.find(upperSpeaker, "//", 1, true) ~= nil
			then upperSpeaker
			else "SGT. KAELEN VOSS // RECON SQUAD"
		return COL_RADIO_AMBER, COL_WARM_LUNCH_TEXT, "VOSS", callsign, "COMMS // LIVE FREQ 149.1 MHz"
	elseif string.find(upperSpeaker, "BOSS", 1, true) ~= nil or string.find(upperSpeaker, "OVERLORD", 1, true) ~= nil or upperAccent == "CRIMSON" then
		local callsign = if upperSpeaker ~= "" then upperSpeaker else "BOSS ALERT // ORBITAL THREAT"
		return COL_VEX_CRIMSON, COL_NEWS_BRIGHT, "BOSS", callsign, "ALERT // PRIORITY FREQ 155.0 MHz"
	elseif string.find(upperSpeaker, "MEDIC", 1, true) ~= nil then
		return COL_SPARKS_EMERALD, COL_SPARKS_BRIGHT, "MEDIC", upperSpeaker, "COMMS // LIVE FREQ 146.2 MHz"
	elseif string.find(upperSpeaker, "RADAR", 1, true) ~= nil then
		return COL_RADIO_AMBER, COL_WARM_LUNCH_TEXT, "RADAR", upperSpeaker, "COMMS // LIVE FREQ 148.5 MHz"
	end

	-- Fallback by explicit accentMode
	if upperAccent == "EMERALD" then
		return COL_SPARKS_EMERALD, COL_SPARKS_BRIGHT, "VANCE", upperSpeaker, "COMMS // LIVE FREQ 146.2 MHz"
	elseif upperAccent == "AMBER" then
		return COL_RADIO_AMBER, COL_WARM_LUNCH_TEXT, "REED", upperSpeaker, "COMMS // LIVE FREQ 148.5 MHz"
	elseif upperAccent == "VIOLET" or upperAccent == "PURPLE" then
		return COL_CHEN_VIOLET, COL_CHEN_TEXT, "CHEN", upperSpeaker, "COMMS // LIVE FREQ 151.4 MHz"
	end

	local sparksCallsign = if upperSpeaker ~= "" then upperSpeaker else "CHIEF SPARKS // HQ COMMAND"
	return COL_DEFEND_CYAN, COL_DEFEND_TEXT, "SPARKS", sparksCallsign, "COMMS // LIVE FREQ 144.8 MHz"
end

local function isEarlyWaveRadioSuppressed(speaker: string, accentMode: string): boolean
	local curWave = math.max(
		1,
		math.floor(
			tonumber(
				localPlayer:GetAttribute("MissionNumber")
					or localPlayer:GetAttribute("AlienWaveNumber")
					or Workspace:GetAttribute("ActiveAlienWave")
			) or 1
		)
	)
	local upSpeaker = string.upper(speaker)
	local upAccent = string.upper(accentMode)
	local isBossAlert = (string.find(upSpeaker, "BOSS", 1, true) ~= nil) or (upAccent == "CRIMSON")
	local now = os.clock()

	-- Suppress random/ambient chatter during the first 25s of Wave 1 right after deploying!
	if not isBossAlert and curWave <= 1 and (now - lastFrontlineDeployAt) < 25.0 then
		return true
	end
	-- Throttle popup frequency during early waves (Waves 1-2: 20s cooldown; Waves 3+: 10s cooldown)
	local minGap = if curWave <= 2 then 20.0 else 10.0
	if not isBossAlert and (now - lastAnyRadioDisplayedAt) < minGap then
		return true
	end
	return false
end

showTacticalRadioTransmission = function(
	speaker: string,
	message: string,
	accentMode: string,
	queueDuringCutscene: boolean?,
	durationSec: number?
)
	local holdSeconds = math.max(2.6, tonumber(durationSec) or 4.6)
	if isEarlyWaveRadioSuppressed(speaker, accentMode) then
		return
	end
	if tostring(localPlayer:GetAttribute("ActiveNPCDialogueText") or "") ~= "" then
		return
	end
	if cutsceneActive or localPlayer:GetAttribute("StoryCutscenePlaying") == true then
		if queueDuringCutscene then
			pendingPostCutsceneRadio = {
				speaker = speaker,
				message = message,
				accentMode = accentMode,
				durationSec = holdSeconds,
				queuedAt = os.clock(),
			}
		end
		return
	end
	if isAnyBlockingShopOrMenuOpen() then
		return
	end

	radioToken += 1
	local myRadioToken = radioToken

	local _, _, portraitKey, formattedCallsign, freqText =
		resolveRadioFactionTheme(speaker, accentMode)

	for key, iconFrame in pairs(radioPortraits) do
		iconFrame.Visible = (key == portraitKey)
	end

	setTitaniumCardAccent(radioCardChrome, COL_AMBER_PRIMARY)
	radioPillStroke.Color = COL_SLATE_BORDER
	radioPillStroke.Transparency = 0.08
	radioPortraitHousing.BackgroundColor3 = COL_OBSIDIAN_ELEVATED
	radioPortraitStroke.Color = COL_SLATE_BORDER
	radioLiveDot.BackgroundColor3 = COL_AMBER_PRIMARY
	radioEyebrowLabel.Text = freqText
	radioEyebrowLabel.TextColor3 = COL_TEXT_MUTED_SILVER
	radioSpeakerLabel.Text = formattedCallsign
	radioSpeakerLabel.TextColor3 = COL_TEXT_MUTED_SILVER
	radioMessageLabel.Text = message
	radioMessageLabel.TextColor3 = COL_TEXT_WHITE
	radioTimerBar.BackgroundColor3 = COL_AMBER_PRIMARY
	radioTimerBar.Size = UDim2.new(1, -24, 0, 2)
	for _, bar in ipairs(radioEqBars) do
		bar.BackgroundColor3 = COL_AMBER_PRIMARY
	end

	local now = os.clock()
	lastAnyRadioDisplayedAt = now
	radioActiveStartedAt = now
	radioActiveHoldSec = holdSeconds

	local targetY = getRadioRestY()
	local wasVisible = radioPill.Visible
	radioPill.BackgroundTransparency = 0.06
	radioPill.Position = if wasVisible
		then UDim2.fromOffset(10, targetY)
		else UDim2.fromOffset(RADIO_OFFSCREEN_X, targetY)
	radioPill.Visible = true
	radioPillAnimating = true

	if (now - lastRadioChirpAt) >= 0.35 then
		lastRadioChirpAt = now
		playRadioCommsChirpSFX(accentMode)
	end

	TweenService:Create(
		radioPill,
		TweenInfo.new(0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		{ Position = UDim2.fromOffset(16, targetY) }
	):Play()
	task.delay(0.29, function()
		if radioToken == myRadioToken then
			radioPillAnimating = false
		end
	end)

	task.delay(holdSeconds, function()
		if radioToken ~= myRadioToken then
			return
		end
		radioPillAnimating = true
		local exitY = getRadioRestY()
		TweenService:Create(
			radioPill,
			TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ Position = UDim2.fromOffset(RADIO_OFFSCREEN_X, exitY) }
		):Play()
		task.delay(0.29, function()
			if radioToken == myRadioToken then
				radioPillAnimating = false
				radioPill.Visible = false
			end
		end)
	end)
end

queueTacticalRadioTransmission = function(
	speaker: string,
	message: string,
	accentMode: string,
	durationSec: number?
)
	showTacticalRadioTransmission(speaker, message, accentMode, true, durationSec or 4.8)
end

-- Calm, non-hijacking `4.8s` Tactical Radio alerts for Species Debuts (100% uninterrupted player camera!)
routeSpeciesDebutToTacticalRadio = function(movieId: string)
	if localPlayer:GetAttribute("HomeMenuActive") == true then
		return
	end
	if movieId == "SpeciesDebut_BioSpider" then
		queueTacticalRadioTransmission(
			"DR. ELENA VANCE // XENO-BIO LAB",
			"Arachnid Bio-Spiders breaching Grand Avenue -- watch their front-leg rear telegraph!",
			"EMERALD",
			5.0
		)
		showGameplayEmotePill("BIO_SPIDER")
	elseif movieId == "SpeciesDebut_ScoutSaucer" then
		queueTacticalRadioTransmission(
			"SGT. KAELEN VOSS // RECON SQUAD",
			"Flying Alien Saucers overhead -- aim up at their glowing plasma cores!",
			"AMBER",
			5.0
		)
		showGameplayEmotePill("SCOUT_SAUCER")
	elseif movieId == "SpeciesDebut_GoliathBrute" then
		queueTacticalRadioTransmission(
			"CAPT. MARCUS REED // ARMOR VANGUARD",
			"Armored Goliath Brute on the street -- shatter its chest carapace!",
			"AMBER",
			5.0
		)
		showGameplayEmotePill("GOLIATH_BRUTE")
	elseif movieId == "SpeciesDebut_CyberMech" then
		queueTacticalRadioTransmission(
			"DIRECTOR ARIA CHEN // AEGIS COMMAND",
			"Cyber-Mech Behemoth deployed -- focus fire on its reactor core!",
			"VIOLET",
			5.0
		)
		showGameplayEmotePill("GOLIATH_BRUTE")
	else
		queueTacticalRadioTransmission(
			"CHIEF SPARKS // HQ COMMAND",
			"New alien vanguard detected ahead -- hold the line, Defender!",
			"CYAN",
			5.0
		)
	end
end

-- Animate 5-bar voice equalizer waveforms on TacticalRadioCommsPill & CinemaCaptionPill
RunService.Heartbeat:Connect(function()
	local t = os.clock()
	if cutsceneLayer.Visible then
		for idx, cBar in ipairs(captionEqBars) do
			local env = 0.45 + 0.55 * math.abs(math.sin(t * 2.4))
			local wave = 0.5 + 0.5 * math.sin(t * (8.4 + idx * 2.7) + idx * 1.35)
			local h = math.clamp(math.round(3 + wave * 11 * env), 3, 14)
			cBar.Size = UDim2.fromOffset(3, h)
		end
	end

	if not radioPill.Visible then
		return
	end
	if isRadioCommsBlocked() then
		hideTacticalRadioImmediate()
		return
	end

	for idx, bar in ipairs(radioEqBars) do
		local env = 0.52 + 0.48 * math.abs(math.sin(t * 3.1 + 0.4))
		local wave = 0.5 + 0.5 * math.sin(t * (10.2 + idx * 2.9) + idx * 1.55)
		local h = math.clamp(math.round(3 + wave * 13 * env), 3, 16)
		bar.Size = UDim2.fromOffset(3, h)
	end

	-- Pulse live TX indicator LED & shrink bottom hold-timer filament smoothly
	radioLiveDot.BackgroundTransparency = 0.05 + 0.40 * (0.5 + 0.5 * math.sin(t * 7.5))
	local remAlpha = math.clamp(1.0 - ((t - radioActiveStartedAt) / math.max(0.5, radioActiveHoldSec)), 0, 1)
	radioTimerBar.Size = UDim2.new(remAlpha, math.round(-24 * remAlpha), 0, 2)
end)
end

--------------------------------------------------------------------------------
-- 4. 3D FAMILY DINING ROOM STAGE LOCATOR, CLIENT FALLBACK & R15 ANIMATION RIGS
--------------------------------------------------------------------------------
type FamilyActorRig = {
	model: Model,
	role: string,
	scale: number,
	origPivot: CFrame,
	origAnchored: { [BasePart]: boolean },
	sitTrack: AnimationTrack?,
	dinnerConvoTrack: AnimationTrack?,
	shockTrack: AnimationTrack?,
	urgentEvacTrack: AnimationTrack?,
	waistMotor: Motor6D?,
	waistOrigC0: CFrame,
	neckMotor: Motor6D?,
	neckOrigC0: CFrame,
	leftShoulderMotor: Motor6D?,
	leftShoulderOrigC0: CFrame,
	rightShoulderMotor: Motor6D?,
	rightShoulderOrigC0: CFrame,
	leftElbowMotor: Motor6D?,
	leftElbowOrigC0: CFrame,
	rightElbowMotor: Motor6D?,
	rightElbowOrigC0: CFrame,
	leftHipMotor: Motor6D?,
	leftHipOrigC0: CFrame,
	rightHipMotor: Motor6D?,
	rightHipOrigC0: CFrame,
	leftKneeMotor: Motor6D?,
	leftKneeOrigC0: CFrame,
	rightKneeMotor: Motor6D?,
	rightKneeOrigC0: CFrame,
	leftAnkleMotor: Motor6D?,
	leftAnkleOrigC0: CFrame,
	rightAnkleMotor: Motor6D?,
	rightAnkleOrigC0: CFrame,
	curNeckYaw: number,
	curNeckPitch: number,
	curArmPoseBlend: number,
	phase: number,
	shockTriggered: boolean,
	evacGestureTriggered: boolean,
}

type SavedStageLight = {
	light: Light,
	origColor: Color3,
	origBrightness: number,
}

type SavedPendantItem = {
	inst: Instance,
	origCF: CFrame,
}

type SavedDiningChair = {
	inst: Instance,
	origCF: CFrame,
	slideDir: Vector3,
}

type SavedStageRimPart = {
	part: BasePart,
	origTransparency: number,
}

type SavedLiveBossTrack = {
	track: AnimationTrack,
	origSpeed: number,
	stopOnCleanup: boolean,
}

type PreparedStoryStage = {
	stageModel: Instance,
	floorY: number,
	tablePos: Vector3,
	tvPos: Vector3,
	tvFrontNormal: Vector3,
	ufoInst: Instance,
	ufoRestPivot: CFrame,
	ufoRestoreOnCleanup: boolean,
	tractorBeamPart: BasePart,
	tractorBeamSheathPart: BasePart,
	windowBlueVioletLight: PointLight,
	stormLightningSheet: BasePart,
	stormLightningLight: PointLight,
	lunchSteamEmitter: ParticleEmitter,
	lunchSteamPuffs: { BasePart },
	pendantSwingItems: { SavedPendantItem },
	pendantHingePos: Vector3,
	diningChairs: { SavedDiningChair },
	fillLights: { PointLight },
	roomLights: { SavedStageLight },
	windowRimParts: { SavedStageRimPart },
	tvPeacefulLayer: Frame,
	tvStaticLayer: Frame,
	tvStaticBars: { Frame },
	tvBreakingLayer: Frame,
	tvAlertBanner: Frame,
	actors: { FamilyActorRig },
}

local clientFallbackStage: Model? = nil
local tempCutsceneFolder: Folder? = nil
local fadedStageParts: { [BasePart]: number } = {}
local savedLiveBossTracks: { SavedLiveBossTrack } = {}
local activePreparedStage: PreparedStoryStage? = nil
local activeMothershipRestore: {
	inst: Instance,
	origPivot: CFrame,
	beamParts: { [BasePart]: number },
}? = nil

local function getMeshTemplatesFolder(): Folder?
	local f = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	if f and f:IsA("Folder") then
		return f
	end
	return nil
end

local function cloneMeshTemplate(templateName: string): BasePart?
	local folder = getMeshTemplatesFolder()
	if not folder then
		return nil
	end
	local src = folder:FindFirstChild(templateName)
	if src and src:IsA("BasePart") then
		local c = src:Clone()
		c.Anchored = true
		c.CanCollide = false
		c.CanQuery = false
		c.CanTouch = false
		return c
	end
	return nil
end

local function getInstanceWorldPosition(inst: Instance, fallbackPos: Vector3): Vector3
	if inst:IsA("Model") then
		return inst:GetPivot().Position
	elseif inst:IsA("BasePart") then
		return inst.Position
	end
	local part = inst:FindFirstChildWhichIsA("BasePart", true)
	if part then
		return part.Position
	end
	return fallbackPos
end

local function pivotInstance(inst: Instance, cf: CFrame)
	if inst:IsA("Model") then
		inst:PivotTo(cf)
	elseif inst:IsA("BasePart") then
		inst.CFrame = cf
	end
end

local function getInstancePivot(inst: Instance, fallbackCF: CFrame): CFrame
	if inst:IsA("Model") then
		return inst:GetPivot()
	elseif inst:IsA("BasePart") then
		return inst.CFrame
	end
	return fallbackCF
end

local function makeSimplePart(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material?,
	transparency: number?,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	if shape then
		p.Shape = shape
	end
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Transparency = transparency or 0
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = parent
	return p
end

local function buildFallbackR15FamilyMember(
	parent: Instance,
	name: string,
	shirtColor: Color3,
	pantsColor: Color3,
	skinColor: Color3,
	hairColor: Color3,
	heightScale: number,
	seatCF: CFrame
): Model
	local builtRig: Model? = nil

	-- 1. Primary path: authentic Roblox R15 rig with full Motor6D joints & Animator
	local okDesc, created = pcall(function()
		local desc = Instance.new("HumanoidDescription")
		desc.HeadColor = skinColor
		desc.LeftArmColor = skinColor
		desc.RightArmColor = skinColor
		desc.TorsoColor = shirtColor
		desc.LeftLegColor = pantsColor
		desc.RightLegColor = pantsColor
		desc.HeightScale = heightScale
		desc.WidthScale = math.clamp(heightScale * 0.96, 0.75, 1.05)
		desc.DepthScale = math.clamp(heightScale * 0.96, 0.75, 1.05)
		desc.HeadScale = if heightScale < 0.85 then 0.94 else 1.0
		return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	end)
	if okDesc and created and created:IsA("Model") then
		builtRig = created
	end

	-- 2. Offline Studio fallback: clone embedded R15 rig from WODMeshTemplates and recolor into family attire
	if not builtRig then
		local folder = getMeshTemplatesFolder()
		local templateRig = folder and folder:FindFirstChild("AlienRig_SkitterGrunt")
		if templateRig and templateRig:IsA("Model") then
			local cloned = templateRig:Clone()
			for _, d in ipairs(cloned:GetDescendants()) do
				if d:IsA("SurfaceAppearance") or (d:IsA("SpecialMesh") and d.Name == "AlienHelmet") then
					d:Destroy()
				elseif d:IsA("BasePart") then
					d.Material = Enum.Material.SmoothPlastic
					local lower = string.lower(d.Name)
					if string.find(lower, "head") or string.find(lower, "hand") then
						d.Color = skinColor
					elseif string.find(lower, "torso") or string.find(lower, "arm") then
						d.Color = shirtColor
					elseif string.find(lower, "leg") or string.find(lower, "foot") then
						d.Color = pantsColor
					end
					if heightScale < 0.9 then
						d.Size = d.Size * heightScale
					end
				end
			end
			builtRig = cloned
		end
	end

	-- 3. Minimal articulated fallback if neither asset source is present
	if not builtRig then
		local m = Instance.new("Model")
		local hrp = makeSimplePart(m, "HumanoidRootPart", Vector3.new(1.8, 2.0, 1.0) * heightScale, seatCF, shirtColor, nil, 1)
		local torso = makeSimplePart(m, "UpperTorso", Vector3.new(1.9, 2.1, 1.0) * heightScale, seatCF, shirtColor)
		local head = makeSimplePart(
			m,
			"Head",
			Vector3.new(1.25, 1.25, 1.25) * heightScale,
			seatCF * CFrame.new(0, 1.7 * heightScale, 0),
			skinColor
		)
		torso.Anchored = false
		head.Anchored = false
		local rootM6D = Instance.new("Motor6D")
		rootM6D.Name = "Root"
		rootM6D.Part0 = hrp
		rootM6D.Part1 = torso
		rootM6D.Parent = hrp
		local neckM6D = Instance.new("Motor6D")
		neckM6D.Name = "Neck"
		neckM6D.Part0 = torso
		neckM6D.Part1 = head
		neckM6D.C0 = CFrame.new(0, 1.65 * heightScale, 0)
		neckM6D.Parent = torso
		local hum = Instance.new("Humanoid")
		hum.RigType = Enum.HumanoidRigType.R15
		hum.Parent = m
		m.PrimaryPart = hrp
		builtRig = m
	end

	local rig = builtRig :: Model
	rig.Name = name

	local hum = rig:FindFirstChildOfClass("Humanoid")
	if not hum then
		hum = Instance.new("Humanoid")
		hum.RigType = Enum.HumanoidRigType.R15
		hum.Parent = rig
	end
	if hum then
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		if not hum:FindFirstChildOfClass("Animator") then
			local anim = Instance.new("Animator")
			anim.Parent = hum
		end
	end

	-- Add a cozy hair cap welded to Head for fallback characters (Dad is sculpted completely bald below!)
	local isDadRig = (string.find(string.lower(name), "dad", 1, true) ~= nil)
	local headPart = rig:FindFirstChild("Head")
	if not isDadRig and headPart and headPart:IsA("BasePart") and not rig:FindFirstChild("FamilyHairCap") then
		local hair = Instance.new("Part")
		hair.Name = "FamilyHairCap"
		hair.Size = Vector3.new(headPart.Size.X * 1.06, headPart.Size.Y * 0.48, headPart.Size.Z * 1.08)
		hair.Color = hairColor
		hair.Material = Enum.Material.SmoothPlastic
		hair.Anchored = false
		hair.CanCollide = false
		hair.CanQuery = false
		hair.CanTouch = false
		hair.CFrame = headPart.CFrame * CFrame.new(0, headPart.Size.Y * 0.34, 0.04)
		hair.Parent = rig
		local wc = Instance.new("WeldConstraint")
		wc.Part0 = headPart
		wc.Part1 = hair
		wc.Parent = hair
	end

	local hrp = (rig:FindFirstChild("HumanoidRootPart") or rig.PrimaryPart or rig:FindFirstChildWhichIsA("BasePart")) :: BasePart?
	if hrp then
		rig.PrimaryPart = hrp
		hrp.Anchored = true
		for _, d in ipairs(rig:GetDescendants()) do
			if d:IsA("BasePart") and d ~= hrp then
				d.CanCollide = false
				d.CanQuery = false
				d.CanTouch = false
				d.Anchored = false
			end
		end
	end

	rig.Parent = parent
	rig:PivotTo(seatCF)
	return rig
end

--------------------------------------------------------------------------------
-- 4B. SCULPTED 3D FAMILY APPEARANCE OVERHAUL:
--     1) Dad: Clean sculpted bald cranium dome + 3D ears, full 3D beard & mustache,
--        fitted warm-navy rolled-cuff sweater/henley (46, 68, 96), and clean
--        natural skin-tone forearms & hands!
--     2) Mom: Warm golden blonde layered 3D hair (238, 198, 88) + (250, 222, 132)
--        highlight strands, side-swept bangs & shoulder waves welded to Head!
--     3) Blonde Little Girl (Leo's younger sister, ~0.70x child scale):
--        Golden blonde (244, 208, 102) hair with cute twin pigtails, pastel
--        pink/sky-blue ribbons, and cheerful pastel cardigan + pleated skirt!
--------------------------------------------------------------------------------
local function addWeldedFamilyCosmeticPart(
	container: Instance,
	targetLimb: BasePart,
	partName: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	localOffset: CFrame,
	shapeKind: string?
): Part
	local p = Instance.new("Part")
	p.Name = partName
	p.Size = size
	p.Color = color
	p.Material = material
	p.Reflectance = 0
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shapeKind == "Cylinder" then
		p.Shape = Enum.PartType.Cylinder
	elseif shapeKind == "Ellipsoid" then
		local sm = Instance.new("SpecialMesh")
		sm.MeshType = Enum.MeshType.Sphere
		sm.Parent = p
	end
	p.CFrame = targetLimb.CFrame * localOffset
	p.Parent = container
	local w = Instance.new("Weld")
	w.Name = partName .. "_Weld"
	w.Part0 = targetLimb
	w.Part1 = p
	w.C0 = localOffset
	w.C1 = CFrame.identity
	w.Parent = p
	return p
end

local function clearExistingRigHairParts(rigModel: Model)
	for _, desc in ipairs(rigModel:GetDescendants()) do
		if desc:IsA("BasePart") then
			local nm = desc.Name
			if nm == "FamilyHairCap" or string.sub(nm, 1, 4) == "Hair" then
				desc:Destroy()
			end
		elseif desc:IsA("Accessory") then
			desc:Destroy()
		end
	end
end

local function resolveRigScale(rigModel: Model, headPart: BasePart): number
	local attrScale = tonumber(rigModel:GetAttribute("NPCScale"))
	if attrScale and attrScale > 0.3 then
		return attrScale
	end
	return math.clamp(headPart.Size.Y / 1.2, 0.58, 1.35)
end

local function applyDadBaldBeardVisuals(rigModel: Model)
	local head = rigModel:FindFirstChild("Head")
	if not (head and head:IsA("BasePart")) then
		return
	end
	local prevFolder = rigModel:FindFirstChild("WODDadSculptedVisuals")
	if prevFolder then
		prevFolder:Destroy()
	end

	-- 1. Remove ALL hair parts/caps so Dad is 100% cleanly bald
	clearExistingRigHairParts(rigModel)

	local s = resolveRigScale(rigModel, head)
	local skinCol = Color3.fromRGB(234, 186, 148)
	local skinContour = skinCol:Lerp(Color3.fromRGB(194, 138, 102), 0.22)
	head.Color = skinCol
	head.Material = Enum.Material.SmoothPlastic

	local henleyCol = Color3.fromRGB(46, 68, 96)
	local henleyTrimCol = Color3.fromRGB(32, 48, 70)
	local henleyButtonCol = Color3.fromRGB(224, 228, 236)
	local beardMainCol = Color3.fromRGB(40, 30, 24)
	local beardDeepCol = Color3.fromRGB(26, 20, 16)
	local beardHighlightCol = Color3.fromRGB(56, 42, 32)

	local dadFolder = Instance.new("Folder")
	dadFolder.Name = "WODDadSculptedVisuals"
	dadFolder.Parent = rigModel

	-- Strip old long-sleeve wrist cuffs & jacket lapels so Dad wears a clean warm-navy rolled-cuff henley sweater!
	local stripNames: { [string]: boolean } = {
		RoundedElbowCuff_L = true,
		RoundedElbowCuff_R = true,
		KnitElbowPatch_L = true,
		KnitElbowPatch_R = true,
		RibbedWristCuff_L = true,
		RibbedWristCuff_R = true,
		InnerShirtWristTrim_L = true,
		InnerShirtWristTrim_R = true,
		SweaterWristCuff_L = true,
		SweaterWristCuff_R = true,
		RoundedSleeveShoulder_L = true,
		RoundedSleeveShoulder_R = true,
		SweaterShoulderL = true,
		SweaterShoulderR = true,
		SweaterCrewCollar = true,
		SweaterChestPanel = true,
		DadOxfordShirtPlacket = true,
		DadShirtCollarWing_L = true,
		DadShirtCollarWing_R = true,
		DadJacketLapel_L = true,
		DadJacketLapel_R = true,
		DadKnitJacketLapel_L = true,
		DadKnitJacketLapel_R = true,
		DadJacketButton_1 = true,
		DadJacketButton_2 = true,
		DadJacketButton_3 = true,
		DadPocketWelt = true,
	}
	for _, desc in ipairs(rigModel:GetDescendants()) do
		if desc:IsA("BasePart") and stripNames[desc.Name] then
			desc:Destroy()
		end
	end

	-- 2. Clean sculpted skin-tone bald cranium dome, strong brow ridge & 3D ears welded to Head
	addWeldedFamilyCosmeticPart(
		dadFolder,
		head,
		"DadBaldCraniumDome",
		Vector3.new(1.16 * s, 0.44 * s, 1.18 * s),
		skinCol,
		Enum.Material.SmoothPlastic,
		CFrame.new(0, 0.39 * s, 0.01 * s),
		"Ellipsoid"
	)
	addWeldedFamilyCosmeticPart(
		dadFolder,
		head,
		"DadStrongBrowRidge",
		Vector3.new(0.78 * s, 0.12 * s, 0.18 * s),
		skinContour,
		Enum.Material.SmoothPlastic,
		CFrame.new(0, 0.25 * s, -0.535 * s),
		"Ellipsoid"
	)

	-- Update or add bold dark-charcoal eyebrows
	for _, desc in ipairs(rigModel:GetDescendants()) do
		if desc:IsA("BasePart") and (string.find(desc.Name, "Eyebrow", 1, true) ~= nil) then
			desc.Color = beardDeepCol
		end
	end
	if rigModel:FindFirstChild("FaceEyebrow_L", true) == nil and rigModel:FindFirstChild("LeftEyebrow", true) == nil then
		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			addWeldedFamilyCosmeticPart(
				dadFolder,
				head,
				"DadBrow_" .. tag,
				Vector3.new(0.23 * s, 0.068 * s, 0.09 * s),
				beardDeepCol,
				Enum.Material.SmoothPlastic,
				CFrame.new(sx * 0.21 * s, 0.24 * s, -0.585 * s) * CFrame.Angles(0, math.rad(-sx * 11), math.rad(sx * 4))
			)
		end
	end

	-- Sculpted 3D Ears
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		addWeldedFamilyCosmeticPart(
			dadFolder,
			head,
			"DadOuterEar_" .. tag,
			Vector3.new(0.14 * s, 0.32 * s, 0.22 * s),
			skinCol,
			Enum.Material.SmoothPlastic,
			CFrame.new(sx * 0.585 * s, 0.02 * s, -0.04 * s) * CFrame.Angles(0, math.rad(-sx * 12), 0),
			"Ellipsoid"
		)
		addWeldedFamilyCosmeticPart(
			dadFolder,
			head,
			"DadInnerEar_" .. tag,
			Vector3.new(0.08 * s, 0.19 * s, 0.13 * s),
			skinContour,
			Enum.Material.SmoothPlastic,
			CFrame.new(sx * 0.615 * s, 0.02 * s, -0.045 * s) * CFrame.Angles(0, math.rad(-sx * 12), 0),
			"Ellipsoid"
		)
	end

	-- 3. Full Sculpted 3D Beard & Mustache welded cleanly to Head (animates with Neck turns!)
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		-- Sideburns connecting temple/ear to jawline beard
		addWeldedFamilyCosmeticPart(
			dadFolder,
			head,
			"DadSideburn_" .. tag,
			Vector3.new(0.14 * s, 0.42 * s, 0.22 * s),
			beardMainCol,
			Enum.Material.SmoothPlastic,
			CFrame.new(sx * 0.555 * s, -0.08 * s, -0.20 * s) * CFrame.Angles(math.rad(8), 0, 0),
			"Ellipsoid"
		)
		-- Contoured cheek & jawline beard sweeps
		addWeldedFamilyCosmeticPart(
			dadFolder,
			head,
			"DadCheekBeard_" .. tag,
			Vector3.new(0.20 * s, 0.30 * s, 0.44 * s),
			beardMainCol,
			Enum.Material.SmoothPlastic,
			CFrame.new(sx * 0.46 * s, -0.28 * s, -0.34 * s)
				* CFrame.Angles(math.rad(14), math.rad(-sx * 22), math.rad(-sx * 10)),
			"Ellipsoid"
		)
		addWeldedFamilyCosmeticPart(
			dadFolder,
			head,
			"DadJawlineBeard_" .. tag,
			Vector3.new(0.26 * s, 0.28 * s, 0.46 * s),
			beardDeepCol,
			Enum.Material.SmoothPlastic,
			CFrame.new(sx * 0.31 * s, -0.43 * s, -0.43 * s)
				* CFrame.Angles(math.rad(10), math.rad(-sx * 32), math.rad(-sx * 12)),
			"Ellipsoid"
		)
		-- Full sculpted chevron/handlebar mustache halves above mouth
		addWeldedFamilyCosmeticPart(
			dadFolder,
			head,
			"DadMustache_" .. tag,
			Vector3.new(0.23 * s, 0.105 * s, 0.14 * s),
			beardHighlightCol,
			Enum.Material.SmoothPlastic,
			CFrame.new(sx * 0.125 * s, -0.145 * s, -0.605 * s)
				* CFrame.Angles(0, math.rad(-sx * 11), math.rad(-sx * 15)),
			"Ellipsoid"
		)
	end

	-- Full rounded chin beard mass + tapered beard base + soul patch
	addWeldedFamilyCosmeticPart(
		dadFolder,
		head,
		"DadChinBeardCore",
		Vector3.new(0.62 * s, 0.34 * s, 0.46 * s),
		beardMainCol,
		Enum.Material.SmoothPlastic,
		CFrame.new(0, -0.46 * s, -0.45 * s),
		"Ellipsoid"
	)
	addWeldedFamilyCosmeticPart(
		dadFolder,
		head,
		"DadChinBeardLower",
		Vector3.new(0.48 * s, 0.26 * s, 0.38 * s),
		beardDeepCol,
		Enum.Material.SmoothPlastic,
		CFrame.new(0, -0.57 * s, -0.44 * s),
		"Ellipsoid"
	)
	addWeldedFamilyCosmeticPart(
		dadFolder,
		head,
		"DadSoulPatch",
		Vector3.new(0.14 * s, 0.13 * s, 0.12 * s),
		beardHighlightCol,
		Enum.Material.SmoothPlastic,
		CFrame.new(0, -0.275 * s, -0.595 * s),
		"Ellipsoid"
	)

	-- 4. Clean Warm-Navy Fitted Rolled-Cuff Henley/Sweater Torso & Clean Natural Skin Neck
	local upperTorso = rigModel:FindFirstChild("UpperTorso")
	if upperTorso and upperTorso:IsA("BasePart") then
		upperTorso.Color = henleyCol
		upperTorso.Material = Enum.Material.Fabric
		local existingHem = rigModel:FindFirstChild("SweaterHemBand", true)
		if existingHem and existingHem:IsA("BasePart") then
			existingHem.Color = henleyTrimCol
		end
		local neckColPart = rigModel:FindFirstChild("NeckSkinColumn", true)
		if neckColPart and neckColPart:IsA("BasePart") then
			neckColPart.Color = skinCol
			neckColPart.Material = Enum.Material.SmoothPlastic
		end

		-- Fitted chest contour + henley collar ring & 3-button placket
		addWeldedFamilyCosmeticPart(
			dadFolder,
			upperTorso,
			"DadBroadChestMuscle",
			Vector3.new(1.80 * s, 0.66 * s, 1.00 * s),
			henleyCol,
			Enum.Material.Fabric,
			CFrame.new(0, 0.26 * s, -0.02 * s),
			"Ellipsoid"
		)
		addWeldedFamilyCosmeticPart(
			dadFolder,
			upperTorso,
			"DadHenleyCollarRing",
			Vector3.new(0.14 * s, 0.66 * s, 0.66 * s),
			henleyTrimCol,
			Enum.Material.Fabric,
			CFrame.new(0, 0.72 * s, -0.02 * s) * CFrame.Angles(0, 0, math.rad(90)),
			"Cylinder"
		)
		addWeldedFamilyCosmeticPart(
			dadFolder,
			upperTorso,
			"DadHenleyPlacket",
			Vector3.new(0.20 * s, 0.56 * s, 0.08 * s),
			henleyTrimCol,
			Enum.Material.Fabric,
			CFrame.new(0, 0.42 * s, -0.495 * s)
		)
		for bIdx = 1, 3 do
			addWeldedFamilyCosmeticPart(
				dadFolder,
				upperTorso,
				"DadHenleyButton_" .. tostring(bIdx),
				Vector3.new(0.06 * s, 0.06 * s, 0.04 * s),
				henleyButtonCol,
				Enum.Material.SmoothPlastic,
				CFrame.new(0, (0.60 - (bIdx - 1) * 0.16) * s, -0.525 * s),
				"Ellipsoid"
			)
		end
	end

	-- 5. Fitted Warm-Navy Rolled-Cuff Upper Sleeves + Clean Natural Skin-Tone Forearms & Hands (zero bands or patches!)
	for _, side in ipairs({
		{ Tag = "L", UArm = "LeftUpperArm", LArm = "LeftLowerArm", Hand = "LeftHand" },
		{ Tag = "R", UArm = "RightUpperArm", LArm = "RightLowerArm", Hand = "RightHand" },
	}) do
		local uArm = rigModel:FindFirstChild(side.UArm)
		local lArm = rigModel:FindFirstChild(side.LArm)
		local hand = rigModel:FindFirstChild(side.Hand)

		if hand and hand:IsA("BasePart") then
			hand.Color = skinCol
			hand.Material = Enum.Material.SmoothPlastic
		end

		if uArm and uArm:IsA("BasePart") then
			uArm.Color = henleyCol
			uArm.Material = Enum.Material.Fabric

			addWeldedFamilyCosmeticPart(
				dadFolder,
				uArm,
				"DadSleeveShoulderCap_" .. side.Tag,
				Vector3.new(0.64 * s, 0.50 * s, 0.64 * s),
				henleyCol,
				Enum.Material.Fabric,
				CFrame.new(0, 0.30 * s, 0),
				"Ellipsoid"
			)
			addWeldedFamilyCosmeticPart(
				dadFolder,
				uArm,
				"DadRolledSleeveCuff_" .. side.Tag,
				Vector3.new(0.16 * s, 0.65 * s, 0.65 * s),
				henleyTrimCol,
				Enum.Material.Fabric,
				CFrame.new(0, -0.36 * s, 0) * CFrame.Angles(0, 0, math.rad(90)),
				"Cylinder"
			)
		end

		if lArm and lArm:IsA("BasePart") then
			lArm.Color = skinCol
			lArm.Material = Enum.Material.SmoothPlastic
			local wristSkin = lArm:FindFirstChild("WristSkin_" .. side.Tag)
			if wristSkin and wristSkin:IsA("BasePart") then
				wristSkin.Color = skinCol
			end

			addWeldedFamilyCosmeticPart(
				dadFolder,
				lArm,
				"DadCleanForearmContour_" .. side.Tag,
				Vector3.new(0.55 * s, 0.54 * s, 0.55 * s),
				skinCol,
				Enum.Material.SmoothPlastic,
				CFrame.new(0, 0.10 * s, 0),
				"Ellipsoid"
			)
		end
	end
end

local function applyMomGoldenBlondeHairVisuals(rigModel: Model)
	local head = rigModel:FindFirstChild("Head")
	if not (head and head:IsA("BasePart")) then
		return
	end
	local prevFolder = rigModel:FindFirstChild("WODMomBlondeHairVisuals")
	if prevFolder then
		prevFolder:Destroy()
	end

	clearExistingRigHairParts(rigModel)

	local s = resolveRigScale(rigModel, head)
	local blondeBase = Color3.fromRGB(238, 198, 88) -- Warm golden blonde
	local blondeHighlight = Color3.fromRGB(250, 222, 132) -- Sunlit golden highlight strands
	local blondeHoneyLow = Color3.fromRGB(212, 168, 66) -- Rich honey depth
	local blondeBrowCol = Color3.fromRGB(168, 126, 52)

	for _, desc in ipairs(rigModel:GetDescendants()) do
		if desc:IsA("BasePart") and (string.find(desc.Name, "Eyebrow", 1, true) ~= nil) then
			desc.Color = blondeBrowCol
		end
	end

	local momHair = Instance.new("Folder")
	momHair.Name = "WODMomBlondeHairVisuals"
	momHair.Parent = rigModel

	-- Layered golden blonde crown + upper volume + back nape welded to Head
	addWeldedFamilyCosmeticPart(
		momHair,
		head,
		"MomBlondeCrownCap",
		Vector3.new(1.34 * s, 0.58 * s, 1.36 * s),
		blondeBase,
		Enum.Material.SmoothPlastic,
		CFrame.new(0, 0.43 * s, 0.04 * s),
		"Ellipsoid"
	)
	addWeldedFamilyCosmeticPart(
		momHair,
		head,
		"MomBlondeCrownHighlight",
		Vector3.new(0.86 * s, 0.24 * s, 1.12 * s),
		blondeHighlight,
		Enum.Material.SmoothPlastic,
		CFrame.new(-0.12 * s, 0.62 * s, 0.02 * s) * CFrame.Angles(0, 0, math.rad(8)),
		"Ellipsoid"
	)
	addWeldedFamilyCosmeticPart(
		momHair,
		head,
		"MomBlondeBackNape",
		Vector3.new(1.26 * s, 0.72 * s, 0.48 * s),
		blondeHoneyLow,
		Enum.Material.SmoothPlastic,
		CFrame.new(0, 0.06 * s, 0.48 * s) * CFrame.Angles(math.rad(8), 0, 0),
		"Ellipsoid"
	)

	-- Side-swept golden bangs & sunlit highlight strands framing Mom's face (-Z front)
	addWeldedFamilyCosmeticPart(
		momHair,
		head,
		"MomBlondeSideSweepBangL",
		Vector3.new(0.74 * s, 0.26 * s, 0.36 * s),
		blondeBase,
		Enum.Material.SmoothPlastic,
		CFrame.new(-0.20 * s, 0.44 * s, -0.50 * s) * CFrame.Angles(math.rad(10), math.rad(10), math.rad(12)),
		"Ellipsoid"
	)
	addWeldedFamilyCosmeticPart(
		momHair,
		head,
		"MomBlondeBangHighlightStrand",
		Vector3.new(0.56 * s, 0.16 * s, 0.32 * s),
		blondeHighlight,
		Enum.Material.SmoothPlastic,
		CFrame.new(-0.16 * s, 0.47 * s, -0.53 * s) * CFrame.Angles(math.rad(10), math.rad(11), math.rad(13)),
		"Ellipsoid"
	)
	addWeldedFamilyCosmeticPart(
		momHair,
		head,
		"MomBlondeSideBangR",
		Vector3.new(0.58 * s, 0.23 * s, 0.34 * s),
		blondeHighlight,
		Enum.Material.SmoothPlastic,
		CFrame.new(0.28 * s, 0.45 * s, -0.49 * s) * CFrame.Angles(math.rad(10), math.rad(-12), math.rad(-11)),
		"Ellipsoid"
	)

	-- Flowing shoulder & back golden-blonde waves
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		addWeldedFamilyCosmeticPart(
			momHair,
			head,
			"MomBlondeWaveUpper_" .. tag,
			Vector3.new(0.36 * s, 0.82 * s, 0.78 * s),
			blondeBase,
			Enum.Material.SmoothPlastic,
			CFrame.new(sx * 0.57 * s, 0.02 * s, 0.05 * s) * CFrame.Angles(0, 0, math.rad(-sx * 8)),
			"Ellipsoid"
		)
		addWeldedFamilyCosmeticPart(
			momHair,
			head,
			"MomBlondeWaveHighlight_" .. tag,
			Vector3.new(0.22 * s, 0.68 * s, 0.42 * s),
			blondeHighlight,
			Enum.Material.SmoothPlastic,
			CFrame.new(sx * 0.62 * s, -0.04 * s, -0.10 * s) * CFrame.Angles(math.rad(-6), 0, math.rad(-sx * 7)),
			"Ellipsoid"
		)
		addWeldedFamilyCosmeticPart(
			momHair,
			head,
			"MomBlondeShoulderLock_" .. tag,
			Vector3.new(0.34 * s, 0.72 * s, 0.54 * s),
			blondeHighlight,
			Enum.Material.SmoothPlastic,
			CFrame.new(sx * 0.56 * s, -0.48 * s, -0.07 * s) * CFrame.Angles(math.rad(-11), 0, math.rad(sx * 10)),
			"Ellipsoid"
		)
	end
	addWeldedFamilyCosmeticPart(
		momHair,
		head,
		"MomBlondeBackCascade",
		Vector3.new(1.26 * s, 0.96 * s, 0.46 * s),
		blondeBase,
		Enum.Material.SmoothPlastic,
		CFrame.new(0, -0.30 * s, 0.53 * s) * CFrame.Angles(math.rad(-8), 0, 0),
		"Ellipsoid"
	)
	addWeldedFamilyCosmeticPart(
		momHair,
		head,
		"MomBlondeBackHighlight",
		Vector3.new(0.84 * s, 0.84 * s, 0.34 * s),
		blondeHighlight,
		Enum.Material.SmoothPlastic,
		CFrame.new(0, -0.32 * s, 0.62 * s) * CFrame.Angles(math.rad(-8), 0, 0),
		"Ellipsoid"
	)
end

local function applyBlondeLittleGirlVisuals(rigModel: Model)
	local head = rigModel:FindFirstChild("Head")
	if not (head and head:IsA("BasePart")) then
		return
	end
	local prevFolder = rigModel:FindFirstChild("WODLittleSisterVisuals")
	if prevFolder then
		prevFolder:Destroy()
	end

	clearExistingRigHairParts(rigModel)

	local s = resolveRigScale(rigModel, head)
	local skinCol = Color3.fromRGB(248, 210, 180)
	local blondeGirl = Color3.fromRGB(244, 208, 102) -- Golden blonde child hair
	local blondeGirlHi = Color3.fromRGB(252, 230, 148) -- Sunny blonde highlight
	local ribbonPink = Color3.fromRGB(248, 152, 184) -- Pastel pink hair ribbon
	local ribbonSkyBlue = Color3.fromRGB(142, 208, 248) -- Pastel sky-blue ribbon trim
	local cardiganPink = Color3.fromRGB(244, 156, 182) -- Cheerful pastel rose cardigan
	local creamTop = Color3.fromRGB(252, 244, 226) -- Soft cream inner blouse
	local pastelSkirtBlue = Color3.fromRGB(150, 206, 244) -- Pastel sky-blue pleated skirt
	local leggingsCream = Color3.fromRGB(244, 238, 232) -- Cozy cream leggings
	local shoeRose = Color3.fromRGB(236, 132, 166) -- Cute pastel pink shoes

	head.Color = skinCol
	head.Material = Enum.Material.SmoothPlastic

	-- Strip any KidLeo hoodie hood/emblem parts if cloned from KidLeo preset
	for _, desc in ipairs(rigModel:GetDescendants()) do
		if desc:IsA("BasePart") then
			local nm = desc.Name
			if
				nm == "HoodieGoldStripe"
				or nm == "HoodieHeroEmblem"
				or nm == "HoodieFrontPocket"
				or nm == "HoodieFoldedHood"
				or nm == "SweaterCrewCollar"
				or nm == "SweaterChestPanel"
			then
				desc:Destroy()
			elseif string.find(nm, "Eyebrow", 1, true) ~= nil then
				desc.Color = Color3.fromRGB(178, 136, 58)
			end
		end
	end

	local sisFolder = Instance.new("Folder")
	sisFolder.Name = "WODLittleSisterVisuals"
	sisFolder.Parent = rigModel

	-- Recolor R15 limbs into cheerful pastel cardigan + cozy cream leggings + pastel pink shoes
	for _, armName in ipairs({ "LeftUpperArm", "LeftLowerArm", "RightUpperArm", "RightLowerArm" }) do
		local limb = rigModel:FindFirstChild(armName)
		if limb and limb:IsA("BasePart") then
			limb.Color = cardiganPink
			limb.Material = Enum.Material.Fabric
		end
	end
	for _, handName in ipairs({ "LeftHand", "RightHand" }) do
		local hand = rigModel:FindFirstChild(handName)
		if hand and hand:IsA("BasePart") then
			hand.Color = skinCol
			hand.Material = Enum.Material.SmoothPlastic
		end
	end
	for _, legName in ipairs({ "LeftUpperLeg", "LeftLowerLeg", "RightUpperLeg", "RightLowerLeg" }) do
		local leg = rigModel:FindFirstChild(legName)
		if leg and leg:IsA("BasePart") then
			leg.Color = leggingsCream
			leg.Material = Enum.Material.Fabric
		end
	end
	for _, footName in ipairs({ "LeftFoot", "RightFoot" }) do
		local foot = rigModel:FindFirstChild(footName)
		if foot and foot:IsA("BasePart") then
			foot.Color = shoeRose
			foot.Material = Enum.Material.SmoothPlastic
		end
	end
	for _, desc in ipairs(rigModel:GetDescendants()) do
		if desc:IsA("BasePart") then
			if string.find(desc.Name, "SweaterShoulder", 1, true) ~= nil then
				desc.Color = cardiganPink
				desc.Material = Enum.Material.Fabric
			elseif string.find(desc.Name, "SweaterWristCuff", 1, true) ~= nil then
				desc.Color = ribbonSkyBlue
				desc.Material = Enum.Material.Fabric
			elseif string.find(desc.Name, "ShoeToeCap", 1, true) ~= nil then
				desc.Color = shoeRose
			end
		end
	end

	local upperTorso = rigModel:FindFirstChild("UpperTorso")
	if upperTorso and upperTorso:IsA("BasePart") then
		upperTorso.Color = cardiganPink
		upperTorso.Material = Enum.Material.Fabric
		local existingHem = rigModel:FindFirstChild("SweaterHemBand", true)
		if existingHem and existingHem:IsA("BasePart") then
			existingHem.Color = cardiganPink:Lerp(Color3.fromRGB(190, 96, 130), 0.25)
		end

		-- Cheerful pastel cardigan front insert, sky-blue collar trim & cute pastel buttons
		addWeldedFamilyCosmeticPart(
			sisFolder,
			upperTorso,
			"SisterBlouseFront",
			Vector3.new(0.64 * s, 1.30 * s, 0.08 * s),
			creamTop,
			Enum.Material.Fabric,
			CFrame.new(0, 0.04 * s, -0.465 * s)
		)
		addWeldedFamilyCosmeticPart(
			sisFolder,
			upperTorso,
			"SisterCollarRibbonTrim",
			Vector3.new(0.66 * s, 0.14 * s, 0.10 * s),
			ribbonSkyBlue,
			Enum.Material.Fabric,
			CFrame.new(0, 0.60 * s, -0.475 * s)
		)
		for bIdx = 1, 3 do
			addWeldedFamilyCosmeticPart(
				sisFolder,
				upperTorso,
				"SisterCardiganButton_" .. tostring(bIdx),
				Vector3.new(0.08 * s, 0.08 * s, 0.05 * s),
				ribbonSkyBlue,
				Enum.Material.SmoothPlastic,
				CFrame.new(0.28 * s, (0.36 - (bIdx - 1) * 0.28) * s, -0.49 * s),
				"Ellipsoid"
			)
		end
	end

	local lowerTorso = rigModel:FindFirstChild("LowerTorso")
	if lowerTorso and lowerTorso:IsA("BasePart") then
		lowerTorso.Color = pastelSkirtBlue
		lowerTorso.Material = Enum.Material.Fabric

		-- Flared pastel sky-blue pleated skirt + pastel pink hem ribbon welded to LowerTorso
		addWeldedFamilyCosmeticPart(
			sisFolder,
			lowerTorso,
			"SisterPastelSkirtMain",
			Vector3.new(2.04 * s, 0.66 * s, 1.24 * s),
			pastelSkirtBlue,
			Enum.Material.Fabric,
			CFrame.new(0, -0.22 * s, 0),
			"Ellipsoid"
		)
		addWeldedFamilyCosmeticPart(
			sisFolder,
			lowerTorso,
			"SisterPastelSkirtHem",
			Vector3.new(2.10 * s, 0.14 * s, 1.28 * s),
			ribbonPink,
			Enum.Material.Fabric,
			CFrame.new(0, -0.44 * s, 0),
			"Ellipsoid"
		)
	end

	-- Expressive 3D child face if built via fallback rig (when FaceEyeSclera_L is not already present)
	if rigModel:FindFirstChild("FaceEyeSclera_L", true) == nil then
		for _, sx in ipairs({ -1, 1 }) do
			local tag = if sx < 0 then "L" else "R"
			addWeldedFamilyCosmeticPart(
				sisFolder,
				head,
				"FaceEyeSclera_" .. tag,
				Vector3.new(0.19 * s, 0.22 * s, 0.08 * s),
				Color3.fromRGB(250, 252, 255),
				Enum.Material.SmoothPlastic,
				CFrame.new(sx * 0.20 * s, 0.05 * s, -0.585 * s),
				"Ellipsoid"
			)
			addWeldedFamilyCosmeticPart(
				sisFolder,
				head,
				"FaceEyeIris_" .. tag,
				Vector3.new(0.135 * s, 0.165 * s, 0.07 * s),
				Color3.fromRGB(58, 138, 206),
				Enum.Material.SmoothPlastic,
				CFrame.new(sx * 0.19 * s, 0.05 * s, -0.608 * s),
				"Ellipsoid"
			)
			addWeldedFamilyCosmeticPart(
				sisFolder,
				head,
				"FaceEyeSparkle_" .. tag,
				Vector3.new(0.05 * s, 0.05 * s, 0.05 * s),
				Color3.fromRGB(255, 255, 255),
				Enum.Material.SmoothPlastic,
				CFrame.new(sx * 0.20 * s - 0.025 * s, 0.09 * s, -0.632 * s),
				"Ellipsoid"
			)
			addWeldedFamilyCosmeticPart(
				sisFolder,
				head,
				"FaceRosyCheek_" .. tag,
				Vector3.new(0.15 * s, 0.085 * s, 0.06 * s),
				Color3.fromRGB(246, 152, 162),
				Enum.Material.SmoothPlastic,
				CFrame.new(sx * 0.31 * s, -0.09 * s, -0.555 * s),
				"Ellipsoid"
			)
		end
		addWeldedFamilyCosmeticPart(
			sisFolder,
			head,
			"FaceSmileCenter",
			Vector3.new(0.20 * s, 0.055 * s, 0.075 * s),
			Color3.fromRGB(206, 94, 108),
			Enum.Material.SmoothPlastic,
			CFrame.new(0, -0.19 * s, -0.602 * s)
		)
	end

	-- Golden Blonde Hair Crown, Soft Bangs & Cute Twin Pigtails with Pastel Pink & Sky-Blue Ribbons!
	addWeldedFamilyCosmeticPart(
		sisFolder,
		head,
		"SisterBlondeCrown",
		Vector3.new(1.32 * s, 0.56 * s, 1.34 * s),
		blondeGirl,
		Enum.Material.SmoothPlastic,
		CFrame.new(0, 0.42 * s, 0.04 * s),
		"Ellipsoid"
	)
	addWeldedFamilyCosmeticPart(
		sisFolder,
		head,
		"SisterBlondeBackNape",
		Vector3.new(1.20 * s, 0.62 * s, 0.44 * s),
		blondeGirl,
		Enum.Material.SmoothPlastic,
		CFrame.new(0, 0.08 * s, 0.46 * s),
		"Ellipsoid"
	)
	addWeldedFamilyCosmeticPart(
		sisFolder,
		head,
		"SisterBlondeBangL",
		Vector3.new(0.58 * s, 0.24 * s, 0.34 * s),
		blondeGirlHi,
		Enum.Material.SmoothPlastic,
		CFrame.new(-0.24 * s, 0.44 * s, -0.49 * s) * CFrame.Angles(math.rad(8), math.rad(12), math.rad(12)),
		"Ellipsoid"
	)
	addWeldedFamilyCosmeticPart(
		sisFolder,
		head,
		"SisterBlondeBangR",
		Vector3.new(0.58 * s, 0.24 * s, 0.34 * s),
		blondeGirlHi,
		Enum.Material.SmoothPlastic,
		CFrame.new(0.24 * s, 0.44 * s, -0.49 * s) * CFrame.Angles(math.rad(8), math.rad(-12), math.rad(-12)),
		"Ellipsoid"
	)

	-- Twin Pigtails + Pastel Pink & Sky-Blue Ribbon Bows welded cleanly to Left & Right sides of Head!
	for _, sx in ipairs({ -1, 1 }) do
		local tag = if sx < 0 then "L" else "R"
		-- Pastel Pink Bow Wings + Pastel Sky-Blue Center Ribbon Knot
		addWeldedFamilyCosmeticPart(
			sisFolder,
			head,
			"SisterRibbonBowTop_" .. tag,
			Vector3.new(0.16 * s, 0.22 * s, 0.32 * s),
			ribbonPink,
			Enum.Material.SmoothPlastic,
			CFrame.new(sx * 0.63 * s, 0.30 * s, 0.06 * s) * CFrame.Angles(math.rad(22), 0, math.rad(-sx * 16)),
			"Ellipsoid"
		)
		addWeldedFamilyCosmeticPart(
			sisFolder,
			head,
			"SisterRibbonBowBot_" .. tag,
			Vector3.new(0.15 * s, 0.20 * s, 0.30 * s),
			ribbonPink,
			Enum.Material.SmoothPlastic,
			CFrame.new(sx * 0.63 * s, 0.22 * s, 0.08 * s) * CFrame.Angles(math.rad(-22), 0, math.rad(-sx * 16)),
			"Ellipsoid"
		)
		addWeldedFamilyCosmeticPart(
			sisFolder,
			head,
			"SisterRibbonCenterKnot_" .. tag,
			Vector3.new(0.18 * s, 0.16 * s, 0.16 * s),
			ribbonSkyBlue,
			Enum.Material.SmoothPlastic,
			CFrame.new(sx * 0.64 * s, 0.26 * s, 0.07 * s),
			"Ellipsoid"
		)

		-- Bouncy 2-segment sculpted golden blonde twin pigtails
		addWeldedFamilyCosmeticPart(
			sisFolder,
			head,
			"SisterPigtailUpper_" .. tag,
			Vector3.new(0.36 * s, 0.56 * s, 0.38 * s),
			blondeGirl,
			Enum.Material.SmoothPlastic,
			CFrame.new(sx * 0.78 * s, 0.08 * s, 0.10 * s) * CFrame.Angles(math.rad(-6), 0, math.rad(-sx * 24)),
			"Ellipsoid"
		)
		addWeldedFamilyCosmeticPart(
			sisFolder,
			head,
			"SisterPigtailHighlight_" .. tag,
			Vector3.new(0.22 * s, 0.48 * s, 0.26 * s),
			blondeGirlHi,
			Enum.Material.SmoothPlastic,
			CFrame.new(sx * 0.84 * s, 0.06 * s, 0.05 * s) * CFrame.Angles(math.rad(-6), 0, math.rad(-sx * 24)),
			"Ellipsoid"
		)
		addWeldedFamilyCosmeticPart(
			sisFolder,
			head,
			"SisterPigtailTip_" .. tag,
			Vector3.new(0.28 * s, 0.44 * s, 0.30 * s),
			blondeGirlHi,
			Enum.Material.SmoothPlastic,
			CFrame.new(sx * 0.90 * s, -0.28 * s, 0.12 * s) * CFrame.Angles(math.rad(-10), 0, math.rad(-sx * 14)),
			"Ellipsoid"
		)
	end
end

local function buildFamilyDiningChair(
	parent: Instance,
	chairName: string,
	seatCenterFloorPos: Vector3,
	faceTargetPos: Vector3,
	seatHeight: number,
	cushionColor: Color3
): Model
	local existing = parent:FindFirstChild(chairName)
	if existing and existing:IsA("Model") then
		return existing
	end
	local chair = Instance.new("Model")
	chair.Name = chairName
	local woodCol = Color3.fromRGB(108, 70, 44)
	local baseCF = CFrame.lookAt(
		Vector3.new(seatCenterFloorPos.X, seatCenterFloorPos.Y, seatCenterFloorPos.Z),
		Vector3.new(faceTargetPos.X, seatCenterFloorPos.Y, faceTargetPos.Z)
	)
	local seatPad = makeSimplePart(
		chair,
		"ChairWoodFrame",
		Vector3.new(1.52, 0.16, 1.48),
		baseCF * CFrame.new(0, seatHeight - 0.14, 0),
		woodCol,
		Enum.Material.Wood
	)
	chair.PrimaryPart = seatPad
	makeSimplePart(
		chair,
		"ChairCushion",
		Vector3.new(1.42, 0.14, 1.38),
		baseCF * CFrame.new(0, seatHeight - 0.02, 0),
		cushionColor,
		Enum.Material.Fabric
	)
	makeSimplePart(
		chair,
		"ChairBackrestTop",
		Vector3.new(1.48, 0.92, 0.16),
		baseCF * CFrame.new(0, seatHeight + 0.95, 0.68),
		woodCol,
		Enum.Material.Wood
	)
	for _, lx in ipairs({ -0.62, 0.62 }) do
		makeSimplePart(
			chair,
			"ChairBackPost",
			Vector3.new(0.16, 1.42, 0.16),
			baseCF * CFrame.new(lx, seatHeight + 0.66, 0.68),
			woodCol,
			Enum.Material.Wood
		)
		for _, lz in ipairs({ -0.60, 0.60 }) do
			makeSimplePart(
				chair,
				"ChairLeg",
				Vector3.new(0.16, seatHeight - 0.16, 0.16),
				baseCF * CFrame.new(lx, (seatHeight - 0.16) * 0.5, lz),
				woodCol,
				Enum.Material.Wood
			)
		end
	end
	chair.Parent = parent
	return chair
end

-- Ensures Dad is cleanly bald/bearded in a warm-navy rolled-cuff sweater, Mom is golden blonde, and all 4 family
-- members sit in their own individual dining chairs with plates & cups around the bright family lunch table!
local function resolveDiningFloorY(stageRoot: Instance, tablePos: Vector3): number
	local floorY = tablePos.Y - 1.70
	local floorPart = stageRoot:FindFirstChild("DiningFloor", true)
		or stageRoot:FindFirstChild("LivingRoomFloor", true)
		or stageRoot:FindFirstChild("ApartmentOakFloor", true)
	if floorPart and floorPart:IsA("BasePart") then
		floorY = floorPart.Position.Y + floorPart.Size.Y * 0.5
	elseif math.abs(tablePos.Y - 381.7) <= 1.2 then
		floorY = 380.0
	elseif math.abs(tablePos.Y - 446.7) <= 2.0 then
		floorY = 445.0
	end
	return floorY
end

local function ensureFamilyStageFourSeatSetup(stageRoot: Instance, tablePos: Vector3, ufoPos: Vector3)
	local toWindow = horizontalUnit(ufoPos - tablePos, Vector3.new(0, 0, -1))
	local roomBack = -toWindow
	local roomRight = Vector3.new(-toWindow.Z, 0, toWindow.X)

	local floorY = resolveDiningFloorY(stageRoot, tablePos)
	local tabletopY = floorY + 2.74
	local runnerPart = stageRoot:FindFirstChild("DiningTableLinenRunner", true)
	if runnerPart and runnerPart:IsA("BasePart") then
		tabletopY = runnerPart.Position.Y + runnerPart.Size.Y * 0.5
	end

	local tableFlatCenter = Vector3.new(tablePos.X, floorY, tablePos.Z)

	-- 1. Upgrade Dad & Mom on BOTH server-streamed LeoFamilyStoryStage and client fallback stage
	local dadModel = stageRoot:FindFirstChild("FamilyDad", true)
	local dadSeatFloor = tableFlatCenter + roomRight * 2.82
	if dadModel and dadModel:IsA("Model") then
		applyDadBaldBeardVisuals(dadModel)
		local dp = dadModel:GetPivot().Position
		dadSeatFloor = Vector3.new(dp.X, floorY, dp.Z)
	end
	local momModel = stageRoot:FindFirstChild("FamilyMom", true)
	local momSeatFloor = tableFlatCenter - roomRight * 3.05
	if momModel and momModel:IsA("Model") then
		applyMomGoldenBlondeHairVisuals(momModel)
		local mp = momModel:GetPivot().Position
		momSeatFloor = Vector3.new(mp.X, floorY, mp.Z)
	end

	-- 2. Arrange Kid Leo & Blonde Little Sister side-by-side on the window (-Z) side of the table facing +Z camera!
	local leoSeatFloor = tableFlatCenter - roomRight * 1.02 + toWindow * 2.54
	local leoSeatCF = CFrame.lookAt(
		leoSeatFloor + Vector3.new(0, 2.22, 0),
		tableFlatCenter - roomRight * 0.15 + roomBack * 7.5 + Vector3.new(0, 2.22, 0)
	)
	local leoModel = stageRoot:FindFirstChild("FamilyKidLeo", true)
	if leoModel and leoModel:IsA("Model") and leoModel:GetAttribute("WODFourSeatArranged") ~= true then
		leoModel:SetAttribute("WODFourSeatArranged", true)
		leoModel:PivotTo(leoSeatCF)
	end

	local sisterSeatFloor = tableFlatCenter + roomRight * 1.06 + toWindow * 2.50
	local sisterSeatCF = CFrame.lookAt(
		sisterSeatFloor + Vector3.new(0, 2.12, 0),
		tableFlatCenter + roomRight * 0.15 + roomBack * 7.5 + Vector3.new(0, 2.12, 0)
	)

	local sisterModel = stageRoot:FindFirstChild("FamilyLittleGirl", true)
	if not (sisterModel and sisterModel:IsA("Model")) then
		local builtSister: Model? = nil
		if NPCAppearanceFactory and type(NPCAppearanceFactory.BuildAnimatedR15FamilyMember) == "function" then
			local okSis, resSis = pcall(NPCAppearanceFactory.BuildAnimatedR15FamilyMember, {
				Name = "FamilyLittleGirl",
				Preset = "KidLeo",
				Scale = 0.70,
				SweaterColor = Color3.fromRGB(244, 156, 182),
				AccentColor = Color3.fromRGB(142, 208, 248),
				PantsColor = Color3.fromRGB(244, 238, 232),
				ShoeColor = Color3.fromRGB(236, 132, 166),
				SkinColor = Color3.fromRGB(248, 210, 180),
				HairColor = Color3.fromRGB(244, 208, 102),
				Anchored = true,
				CFrame = sisterSeatCF,
				Parent = stageRoot,
			})
			if okSis and type(resSis) == "table" and typeof(resSis.Model) == "Instance" and resSis.Model:IsA("Model") then
				builtSister = resSis.Model
			end
		end
		if not builtSister then
			builtSister = buildFallbackR15FamilyMember(
				stageRoot,
				"FamilyLittleGirl",
				Color3.fromRGB(244, 156, 182),
				Color3.fromRGB(244, 238, 232),
				Color3.fromRGB(248, 210, 180),
				Color3.fromRGB(244, 208, 102),
				0.70,
				sisterSeatCF
			)
		end
		sisterModel = builtSister
	end
	if sisterModel and sisterModel:IsA("Model") then
		applyBlondeLittleGirlVisuals(sisterModel)
		if sisterModel:GetAttribute("WODFourSeatArranged") ~= true then
			sisterModel:SetAttribute("WODFourSeatArranged", true)
			sisterModel:PivotTo(sisterSeatCF)
		end
	end

	-- 3. Individual Dining Chairs under Dad, Mom, Kid Leo & Little Sister so chairs slide back cleanly when standing!
	buildFamilyDiningChair(
		stageRoot,
		"FamilyDadChair",
		dadSeatFloor + roomRight * 0.14,
		tableFlatCenter,
		1.64,
		Color3.fromRGB(186, 174, 156)
	)
	buildFamilyDiningChair(
		stageRoot,
		"FamilyMomChair",
		momSeatFloor - roomRight * 0.14,
		tableFlatCenter,
		1.60,
		Color3.fromRGB(186, 174, 156)
	)
	buildFamilyDiningChair(
		stageRoot,
		"FamilyLittleGirlChair",
		sisterSeatFloor + toWindow * 0.14,
		tableFlatCenter,
		1.58,
		Color3.fromRGB(242, 182, 202)
	)
	buildFamilyDiningChair(
		stageRoot,
		"FamilyKidLeoChair",
		leoSeatFloor + toWindow * 0.14,
		tableFlatCenter,
		1.56,
		Color3.fromRGB(196, 182, 162)
	)

	-- 4. Adjust Kid Leo's place setting slightly left & add Little Sister's own Ceramic Plate + Pastel Cup + Straw!
	local plate1 = stageRoot:FindFirstChild("DiningPlacePlate_1", true)
	if plate1 and plate1:IsA("BasePart") and plate1:GetAttribute("WODFourSeatShifted") ~= true then
		plate1:SetAttribute("WODFourSeatShifted", true)
		local leoPlatePos = tableFlatCenter - roomRight * 0.86 + toWindow * 1.04 + Vector3.new(0, tabletopY - floorY + 0.04, 0)
		plate1.CFrame = CFrame.new(leoPlatePos) * CFrame.Angles(0, 0, math.rad(90))
	end
	local tumbler1 = stageRoot:FindFirstChild("DiningWaterTumbler_1", true)
	if tumbler1 and tumbler1:IsA("BasePart") and tumbler1:GetAttribute("WODFourSeatShifted") ~= true then
		tumbler1:SetAttribute("WODFourSeatShifted", true)
		local leoCupPos = tableFlatCenter - roomRight * 0.42 + toWindow * 0.92 + Vector3.new(0, tabletopY - floorY + 0.18, 0)
		tumbler1.CFrame = CFrame.new(leoCupPos) * CFrame.Angles(0, 0, math.rad(90))
	end

	if stageRoot:FindFirstChild("DiningPlacePlate_Sister", true) == nil then
		local sisPlatePos = tableFlatCenter + roomRight * 0.88 + toWindow * 1.02 + Vector3.new(0, tabletopY - floorY + 0.04, 0)
		makeSimplePart(
			stageRoot,
			"DiningPlacePlate_Sister",
			Vector3.new(0.06, 0.68, 0.68),
			CFrame.new(sisPlatePos) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(250, 244, 246),
			Enum.Material.Marble,
			0,
			Enum.PartType.Cylinder
		)
		makeSimplePart(
			stageRoot,
			"DiningLunchRoll_Sister",
			Vector3.new(0.24, 0.16, 0.28),
			CFrame.new(sisPlatePos + Vector3.new(0, 0.09, 0)),
			Color3.fromRGB(224, 172, 96),
			Enum.Material.SmoothPlastic,
			0,
			Enum.PartType.Ball
		)
		local sisCupPos = tableFlatCenter + roomRight * 1.32 + toWindow * 0.90 + Vector3.new(0, tabletopY - floorY + 0.17, 0)
		makeSimplePart(
			stageRoot,
			"DiningCup_Sister",
			Vector3.new(0.32, 0.22, 0.22),
			CFrame.new(sisCupPos) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(248, 168, 196),
			Enum.Material.SmoothPlastic,
			0.08,
			Enum.PartType.Cylinder
		)
		makeSimplePart(
			stageRoot,
			"DiningCupStraw_Sister",
			Vector3.new(0.26, 0.04, 0.04),
			CFrame.new(sisCupPos + Vector3.new(0.02, 0.18, 0)) * CFrame.Angles(0, 0, math.rad(78)),
			Color3.fromRGB(142, 208, 248),
			Enum.Material.SmoothPlastic,
			0,
			Enum.PartType.Cylinder
		)
	end
end

local function ensureClientFallbackDiningStage(): Model
	if clientFallbackStage and clientFallbackStage.Parent then
		return clientFallbackStage
	end

	local stage = Instance.new("Model")
	stage.Name = "WODClientFamilyStoryStage"
	local origin = FALLBACK_STAGE_ORIGIN
	local warmPlaster = Color3.fromRGB(226, 218, 206)
	local warmWalnut = Color3.fromRGB(108, 70, 44)
	local darkBronze = Color3.fromRGB(46, 38, 34)

	-- Richly furnished modern high-rise apartment shell (34 x 15 x 30)
	makeSimplePart(
		stage,
		"DiningFloor",
		Vector3.new(34, 1, 30),
		CFrame.new(origin + Vector3.new(0, -0.5, 0)),
		Color3.fromRGB(148, 104, 66),
		Enum.Material.WoodPlanks
	)
	makeSimplePart(
		stage,
		"DiningRugOuter",
		Vector3.new(16.5, 0.08, 14.2),
		CFrame.new(origin + Vector3.new(0, 0.04, 0.4)),
		Color3.fromRGB(196, 182, 158),
		Enum.Material.Fabric
	)
	makeSimplePart(
		stage,
		"DiningRug",
		Vector3.new(13.8, 0.12, 11.6),
		CFrame.new(origin + Vector3.new(0, 0.06, 0.4)),
		Color3.fromRGB(158, 76, 62),
		Enum.Material.Fabric
	)
	makeSimplePart(
		stage,
		"DiningCeiling",
		Vector3.new(34, 1, 30),
		CFrame.new(origin + Vector3.new(0, 14.5, 0)),
		Color3.fromRGB(238, 232, 222)
	)
	for _, bxOff in ipairs({ -10, -3.4, 3.4, 10 }) do
		makeSimplePart(
			stage,
			"CeilingCofferBeamZ",
			Vector3.new(0.75, 0.7, 29.2),
			CFrame.new(origin + Vector3.new(bxOff, 13.7, 0)),
			warmWalnut,
			Enum.Material.Wood
		)
	end
	for _, bzOff in ipairs({ -9, -3, 3, 9 }) do
		makeSimplePart(
			stage,
			"CeilingCofferBeamX",
			Vector3.new(33.2, 0.7, 0.75),
			CFrame.new(origin + Vector3.new(0, 13.7, bzOff)),
			warmWalnut,
			Enum.Material.Wood
		)
	end
	makeSimplePart(
		stage,
		"BackWall",
		Vector3.new(34, 14, 1),
		CFrame.new(origin + Vector3.new(0, 7, 15)),
		warmPlaster
	)
	makeSimplePart(
		stage,
		"LeftSofaWall",
		Vector3.new(1, 14, 30),
		CFrame.new(origin + Vector3.new(-17, 7, 0)),
		warmPlaster
	)
	makeSimplePart(
		stage,
		"RightSideWall",
		Vector3.new(1, 14, 30),
		CFrame.new(origin + Vector3.new(17, 7, 0)),
		warmPlaster
	)

	-- Architectural dark-bronze mullioned panoramic window wall on -Z + draped linen curtains
	makeSimplePart(
		stage,
		"WindowWallLower",
		Vector3.new(34, 3.2, 1),
		CFrame.new(origin + Vector3.new(0, 1.6, -15)),
		warmWalnut,
		Enum.Material.Wood
	)
	makeSimplePart(
		stage,
		"WindowWallUpper",
		Vector3.new(34, 1.8, 1),
		CFrame.new(origin + Vector3.new(0, 13.1, -15)),
		warmPlaster
	)
	makeSimplePart(
		stage,
		"WindowWallLeftPier",
		Vector3.new(5.5, 9.2, 1),
		CFrame.new(origin + Vector3.new(-14.25, 7.8, -15)),
		warmPlaster
	)
	makeSimplePart(
		stage,
		"WindowWallRightPier",
		Vector3.new(5.5, 9.2, 1),
		CFrame.new(origin + Vector3.new(14.25, 7.8, -15)),
		warmPlaster
	)
	makeSimplePart(
		stage,
		"WindowBronzeSill",
		Vector3.new(23.6, 0.36, 1.45),
		CFrame.new(origin + Vector3.new(0, 3.25, -14.85)),
		darkBronze,
		Enum.Material.Metal
	)
	for _, mx in ipairs({ -11.4, -5.8, 5.8, 11.4 }) do
		makeSimplePart(
			stage,
			"WindowBronzeMullion",
			Vector3.new(0.28, 9.2, 0.36),
			CFrame.new(origin + Vector3.new(mx, 7.8, -14.95)),
			darkBronze,
			Enum.Material.Metal
		)
	end
	makeSimplePart(
		stage,
		"WindowBronzeTransom",
		Vector3.new(23.0, 0.26, 0.36),
		CFrame.new(origin + Vector3.new(0, 10.6, -14.95)),
		darkBronze,
		Enum.Material.Metal
	)
	makeSimplePart(
		stage,
		"PictureWindowGlass",
		Vector3.new(23.0, 9.0, 0.14),
		CFrame.new(origin + Vector3.new(0, 7.8, -15)),
		Color3.fromRGB(168, 208, 236),
		Enum.Material.SmoothPlastic,
		0.88
	)
	makeSimplePart(
		stage,
		"WindowCurtainL",
		Vector3.new(2.2, 10.4, 0.65),
		CFrame.new(origin + Vector3.new(-10.8, 7.5, -14.2)),
		Color3.fromRGB(166, 154, 140),
		Enum.Material.Fabric
	)
	makeSimplePart(
		stage,
		"WindowCurtainR",
		Vector3.new(2.2, 10.4, 0.65),
		CFrame.new(origin + Vector3.new(10.8, 7.5, -14.2)),
		Color3.fromRGB(166, 154, 140),
		Enum.Material.Fabric
	)
	local skyBackdropPart = makeSimplePart(
		stage,
		"ExteriorSkyBackdrop",
		Vector3.new(92, 52, 1),
		CFrame.new(origin + Vector3.new(0, 12, -52)),
		Color3.fromRGB(162, 188, 216),
		Enum.Material.SmoothPlastic
	)
	do
		local skyGui = Instance.new("SurfaceGui")
		skyGui.Name = "ExteriorDaylightSkyMatte"
		skyGui.Face = Enum.NormalId.Back
		skyGui.LightInfluence = 0
		skyGui.Brightness = 1.05
		skyGui.AlwaysOnTop = false
		skyGui.Parent = skyBackdropPart
		local skyFrame = Instance.new("Frame")
		skyFrame.Size = UDim2.fromScale(1, 1)
		skyFrame.BackgroundColor3 = Color3.fromRGB(162, 188, 216)
		skyFrame.BorderSizePixel = 0
		skyFrame.Parent = skyGui
		local skyGrad = Instance.new("UIGradient")
		skyGrad.Rotation = 90
		skyGrad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(134, 172, 214)),
			ColorSequenceKeypoint.new(0.58, Color3.fromRGB(168, 196, 224)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(210, 226, 240)),
		})
		skyGrad.Parent = skyFrame
	end

	-- 4 Clean Distant Daytime Skyline Building Silhouettes outside the panoramic window!
	for sIdx, towerSpec in ipairs({
		{ x = -16.5, z = -39.0, w = 7.2, h = 25.0, col = Color3.fromRGB(92, 112, 136), spire = true },
		{ x = -6.8, z = -42.5, w = 6.6, h = 29.0, col = Color3.fromRGB(104, 124, 148), spire = true },
		{ x = 6.8, z = -41.5, w = 7.0, h = 27.5, col = Color3.fromRGB(100, 120, 144), spire = false },
		{ x = 16.4, z = -38.0, w = 6.8, h = 23.5, col = Color3.fromRGB(90, 110, 134), spire = true },
	}) do
		local baseH = towerSpec.h
		makeSimplePart(
			stage,
			"ExteriorSkylineTower_" .. tostring(sIdx),
			Vector3.new(towerSpec.w, baseH, 4.6),
			CFrame.new(origin + Vector3.new(towerSpec.x, -8.0 + baseH * 0.5, towerSpec.z)),
			towerSpec.col,
			Enum.Material.SmoothPlastic
		)
		local crownH = 3.4
		makeSimplePart(
			stage,
			"ExteriorSkylineCrown_" .. tostring(sIdx),
			Vector3.new(towerSpec.w * 0.66, crownH, 3.2),
			CFrame.new(origin + Vector3.new(towerSpec.x, -8.0 + baseH + crownH * 0.5, towerSpec.z)),
			towerSpec.col:Lerp(Color3.fromRGB(132, 152, 176), 0.25),
			Enum.Material.SmoothPlastic
		)
		if towerSpec.spire then
			makeSimplePart(
				stage,
				"ExteriorSkylineSpire_" .. tostring(sIdx),
				Vector3.new(4.8, 0.28, 0.28),
				CFrame.new(origin + Vector3.new(towerSpec.x, -8.0 + baseH + crownH + 2.4, towerSpec.z))
					* CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(172, 192, 214),
				Enum.Material.Metal,
				0,
				Enum.PartType.Cylinder
			)
		end
	end

	-- Modern hanging bronze & warm-linen pendant lamp (`ApartmentPendantLamp`) over Home_LunchTableSet
	local pendantModel = Instance.new("Model")
	pendantModel.Name = "ApartmentPendantLamp"
	pendantModel.Parent = stage
	makeSimplePart(
		pendantModel,
		"PendantDownrod",
		Vector3.new(0.18, 3.8, 0.18),
		CFrame.new(origin + Vector3.new(0, 12.1, 0.4)),
		darkBronze,
		Enum.Material.Metal
	)
	makeSimplePart(
		pendantModel,
		"PendantDrumShade",
		Vector3.new(0.95, 3.0, 3.0),
		CFrame.new(origin + Vector3.new(0, 9.85, 0.4)) * CFrame.Angles(0, 0, math.rad(90)),
		darkBronze,
		Enum.Material.Metal,
		0,
		Enum.PartType.Cylinder
	)
	local lampBulb = makeSimplePart(
		pendantModel,
		"DiningPendantLamp",
		Vector3.new(0.24, 2.7, 2.7),
		CFrame.new(origin + Vector3.new(0, 9.42, 0.4)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(255, 228, 174),
		Enum.Material.SmoothPlastic,
		0.05,
		Enum.PartType.Cylinder
	)
	pendantModel.PrimaryPart = lampBulb
	local warmLight = Instance.new("PointLight")
	warmLight.Name = "WarmChandelierLight"
	warmLight.Color = Color3.fromRGB(255, 228, 184)
	warmLight.Brightness = 1.60
	warmLight.Range = 26
	warmLight.Shadows = false
	warmLight.Parent = lampBulb

	local poolSpot = Instance.new("SpotLight")
	poolSpot.Name = "DiningTablePoolSpot"
	poolSpot.Face = Enum.NormalId.Bottom
	poolSpot.Color = Color3.fromRGB(255, 232, 196)
	poolSpot.Brightness = 1.85
	poolSpot.Range = 20
	poolSpot.Angle = 62
	poolSpot.Shadows = false
	poolSpot.Parent = makeSimplePart(
		stage,
		"PendantSpotEmitter",
		Vector3.new(0.3, 0.3, 0.3),
		CFrame.new(origin + Vector3.new(0, 9.35, 0.4)),
		Color3.fromRGB(255, 224, 170),
		Enum.Material.SmoothPlastic,
		1.0
	)

	-- 4 Bright Shadowless Warm Interior Fill PointLights on the camera & window sides of the family table!
	for fillIdx, fillOff in ipairs({
		Vector3.new(-4.2, 5.6, 5.6),
		Vector3.new(4.2, 5.6, 5.6),
		Vector3.new(0.0, 6.2, 2.8),
		Vector3.new(0.0, 5.8, -5.8),
	}) do
		local fillHost = makeSimplePart(
			stage,
			"FallbackInteriorFillHost_" .. tostring(fillIdx),
			Vector3.new(0.3, 0.3, 0.3),
			CFrame.new(origin + fillOff),
			Color3.fromRGB(255, 238, 210),
			Enum.Material.SmoothPlastic,
			1.0
		)
		local fillLight = Instance.new("PointLight")
		fillLight.Name = "FallbackInteriorFillLight_" .. tostring(fillIdx)
		fillLight.Color = Color3.fromRGB(255, 238, 210)
		fillLight.Brightness = 1.65
		fillLight.Range = 32
		fillLight.Shadows = false
		fillLight.Parent = fillHost
	end

	-- 3D Home_ModernSofaLamp against left -X wall facing +X into the room
	local sofaMesh = cloneMeshTemplate("Home_ModernSofaLamp")
	if sofaMesh then
		sofaMesh.Name = "Home_ModernSofaLamp"
		sofaMesh.Size = Vector3.new(8.8, 3.0, 3.4)
		sofaMesh.CFrame = CFrame.lookAt(
			origin + Vector3.new(-14.6, 1.5, -1.0),
			origin + Vector3.new(0, 1.5, -1.0)
		)
		sofaMesh.Parent = stage
	end

	-- 3D Home_DiningBookshelfHutch angled into the room behind Mom & Dad
	local hutchMesh = cloneMeshTemplate("Home_DiningBookshelfHutch")
	if hutchMesh then
		hutchMesh.Name = "Home_DiningBookshelfHutch"
		hutchMesh.Size = Vector3.new(5.6, 6.4, 2.2)
		hutchMesh.CFrame = CFrame.lookAt(
			origin + Vector3.new(-12.6, 3.2, -11.4),
			origin + Vector3.new(0.5, 3.2, 4.0)
		)
		hutchMesh.Parent = stage
	end

	-- 3D Home_LunchTableSet at room center
	local tableMesh = cloneMeshTemplate("Home_LunchTableSet")
	if tableMesh then
		tableMesh.Name = "Home_LunchTableSet"
		tableMesh.CFrame = CFrame.new(origin + Vector3.new(0, tableMesh.Size.Y * 0.5, 0.5))
		tableMesh.Parent = stage
	else
		local tblModel = Instance.new("Model")
		tblModel.Name = "Home_LunchTableSet"
		local top = makeSimplePart(
			tblModel,
			"TableTop",
			Vector3.new(6.8, 0.45, 4.6),
			CFrame.new(origin + Vector3.new(0, 2.65, 0.5)),
			Color3.fromRGB(168, 114, 68),
			Enum.Material.WoodPlanks
		)
		tblModel.PrimaryPart = top
		makeSimplePart(
			tblModel,
			"TablePedestal",
			Vector3.new(1.4, 2.5, 1.4),
			CFrame.new(origin + Vector3.new(0, 1.25, 0.5)),
			Color3.fromRGB(122, 82, 48),
			Enum.Material.WoodPlanks
		)
		makeSimplePart(
			tblModel,
			"PlateDad",
			Vector3.new(0.16, 1.15, 1.15),
			CFrame.new(origin + Vector3.new(-2.0, 2.95, 0.5)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(246, 248, 252),
			nil,
			0,
			Enum.PartType.Cylinder
		)
		makeSimplePart(
			tblModel,
			"PlateMom",
			Vector3.new(0.16, 1.15, 1.15),
			CFrame.new(origin + Vector3.new(2.0, 2.95, 0.5)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(246, 248, 252),
			nil,
			0,
			Enum.PartType.Cylinder
		)
		makeSimplePart(
			tblModel,
			"PlateLeo",
			Vector3.new(0.16, 1.05, 1.05),
			CFrame.new(origin + Vector3.new(0, 2.95, 1.6)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(246, 248, 252),
			nil,
			0,
			Enum.PartType.Cylinder
		)
		tblModel.Parent = stage
	end

	-- 3D Home_LivingRoomTV + BreakingNewsScreenPanel on Right Wall angled toward the room & +Z camera!
	local tvBase = origin + Vector3.new(10.5, 0, -3.2)
	local tvLookRoom = CFrame.lookAt(tvBase, origin + Vector3.new(1.5, 0, 6.2))
	makeSimplePart(
		stage,
		"TVConsoleStand",
		Vector3.new(6.8, 1.7, 2.2),
		tvLookRoom * CFrame.new(0, 0.85, 0),
		Color3.fromRGB(118, 80, 50),
		Enum.Material.WoodPlanks
	)

	local tvCenterCF = tvLookRoom * CFrame.new(0, 1.7 + 2.45, 0)
	local tvMesh = cloneMeshTemplate("Home_LivingRoomTV")
	if tvMesh then
		tvMesh.Name = "Home_LivingRoomTV"
		tvMesh.Size = Vector3.new(6.8, 4.9, 1.6)
		tvMesh.CFrame = tvCenterCF * CFrame.Angles(0, math.rad(180), 0)
		tvMesh.Parent = stage
	else
		makeSimplePart(stage, "Home_LivingRoomTV", Vector3.new(6.4, 3.8, 0.45), tvCenterCF, Color3.fromRGB(22, 26, 34), Enum.Material.Metal)
	end

	makeSimplePart(
		stage,
		"BreakingNewsScreenPanel",
		Vector3.new(5.8, 3.35, 0.08),
		tvLookRoom * CFrame.new(0, 1.7 + 4.9 * 0.52, -0.92),
		Color3.fromRGB(16, 22, 34)
	)

	-- 3D CutsceneWindowUFO (UFO_TacticalGunship) outside the mullioned picture window!
	local ufoRestPos = origin + Vector3.new(0, 5.4, -28.0)
	local ufoMesh = cloneMeshTemplate("UFO_TacticalGunship")
		or cloneMeshTemplate("UFO_ScoutSaucer")
		or cloneMeshTemplate("UFO_AlienMothership")
	if ufoMesh then
		ufoMesh.Name = "CutsceneWindowUFO"
		ufoMesh.Size = Vector3.new(15.5, 6.0, 15.0)
		ufoMesh.CFrame = CFrame.lookAt(ufoRestPos, origin + Vector3.new(0, 3.5, 0))
		ufoMesh.Parent = stage
	else
		local ufoModel = Instance.new("Model")
		ufoModel.Name = "CutsceneWindowUFO"
		local disc = makeSimplePart(
			ufoModel,
			"SaucerHull",
			Vector3.new(5.0, 20, 20),
			CFrame.new(ufoRestPos) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(58, 66, 82),
			Enum.Material.Metal,
			0,
			Enum.PartType.Cylinder
		)
		ufoModel.PrimaryPart = disc
		makeSimplePart(
			ufoModel,
			"AlienCoreDome",
			Vector3.new(8.5, 4.8, 8.5),
			CFrame.new(ufoRestPos + Vector3.new(0, 2.9, 0)),
			COL_ALIEN_GREEN,
			Enum.Material.Neon,
			0.12,
			Enum.PartType.Ball
		)
		ufoModel.Parent = stage
	end

	-- R15 Family Rigs (`FamilyDad`, `FamilyMom`, `FamilyKidLeo`, `FamilyLittleGirl`) ALL facing toward +Z camera!
	local fallbackSeats = {
		{
			Name = "FamilyKidLeo",
			Preset = "KidLeo",
			Scale = 0.78,
			Shirt = Color3.fromRGB(236, 72, 64),
			Pants = Color3.fromRGB(54, 98, 172),
			Skin = Color3.fromRGB(246, 206, 174),
			Hair = Color3.fromRGB(68, 44, 28),
			CF = CFrame.lookAt(origin + Vector3.new(-1.02, 2.22, -2.54), origin + Vector3.new(-0.15, 2.22, 7.5)),
		},
		{
			Name = "FamilyLittleGirl",
			Preset = "KidLeo",
			Scale = 0.70,
			Shirt = Color3.fromRGB(244, 156, 182),
			Pants = Color3.fromRGB(244, 238, 232),
			Skin = Color3.fromRGB(248, 210, 180),
			Hair = Color3.fromRGB(244, 208, 102),
			CF = CFrame.lookAt(origin + Vector3.new(1.06, 2.12, -2.50), origin + Vector3.new(0.15, 2.12, 7.5)),
		},
		{
			Name = "FamilyMom",
			Preset = "Mom",
			Scale = 0.96,
			Shirt = Color3.fromRGB(46, 184, 142),
			Pants = Color3.fromRGB(232, 222, 206),
			Skin = Color3.fromRGB(244, 202, 170),
			Hair = Color3.fromRGB(238, 198, 88),
			CF = CFrame.lookAt(origin + Vector3.new(-3.25, 2.32, -0.15), origin + Vector3.new(1.5, 2.32, 5.0)),
		},
		{
			Name = "FamilyDad",
			Preset = "Dad",
			Scale = 1.04,
			Shirt = Color3.fromRGB(46, 68, 96),
			Pants = Color3.fromRGB(168, 146, 114),
			Skin = Color3.fromRGB(234, 186, 148),
			Hair = Color3.fromRGB(40, 30, 24),
			CF = CFrame.lookAt(origin + Vector3.new(2.90, 2.40, 0.05), origin + Vector3.new(-2.0, 2.40, 5.0)),
		},
	}
	for _, fs in ipairs(fallbackSeats) do
		if NPCAppearanceFactory and type(NPCAppearanceFactory.BuildAnimatedR15FamilyMember) == "function" then
			local okBuilt = pcall(NPCAppearanceFactory.BuildAnimatedR15FamilyMember, {
				Name = fs.Name,
				Preset = fs.Preset,
				Scale = fs.Scale,
				SweaterColor = fs.Shirt,
				PantsColor = fs.Pants,
				SkinColor = fs.Skin,
				HairColor = fs.Hair,
				Anchored = true,
				CFrame = fs.CF,
				Parent = stage,
			})
			if not okBuilt then
				buildFallbackR15FamilyMember(stage, fs.Name, fs.Shirt, fs.Pants, fs.Skin, fs.Hair, fs.Scale, fs.CF)
			end
		else
			buildFallbackR15FamilyMember(stage, fs.Name, fs.Shirt, fs.Pants, fs.Skin, fs.Hair, fs.Scale, fs.CF)
		end
	end
	ensureFamilyStageFourSeatSetup(stage, origin + Vector3.new(0, 1.7, 0.5), origin + Vector3.new(0, 5.4, -28.0))

	stage.Parent = Workspace
	clientFallbackStage = stage
	return stage
end

local function normalFromSurfaceFace(cf: CFrame, face: Enum.NormalId): Vector3
	if face == Enum.NormalId.Front then
		return cf.LookVector
	elseif face == Enum.NormalId.Back then
		return -cf.LookVector
	elseif face == Enum.NormalId.Right then
		return cf.RightVector
	elseif face == Enum.NormalId.Left then
		return -cf.RightVector
	elseif face == Enum.NormalId.Top then
		return cf.UpVector
	end
	return -cf.UpVector
end

local function resolveTVScreenBasePart(tvInst: Instance?): BasePart?
	if not tvInst then
		return nil
	end
	if tvInst:IsA("BasePart") then
		return tvInst
	end
	if tvInst:IsA("SurfaceGui") then
		local adornee = tvInst.Adornee
		if adornee and adornee:IsA("BasePart") then
			return adornee
		end
		local par = tvInst.Parent
		if par and par:IsA("BasePart") then
			return par
		end
	end
	local panel = tvInst:FindFirstChild("BreakingNewsScreenPanel", true)
	if panel and panel:IsA("BasePart") then
		return panel
	end
	local screenGuiOrPart = tvInst:FindFirstChild("BreakingNewsTVScreen", true)
	if screenGuiOrPart then
		if screenGuiOrPart:IsA("BasePart") then
			return screenGuiOrPart
		elseif screenGuiOrPart:IsA("SurfaceGui") then
			local ad = screenGuiOrPart.Adornee or screenGuiOrPart.Parent
			if ad and ad:IsA("BasePart") then
				return ad
			end
		end
	end
	return tvInst:FindFirstChildWhichIsA("BasePart", true)
end

local function attachBreakingNewsOverlay(
	tvInst: Instance,
	tablePos: Vector3,
	fxParent: Instance
): (Vector3, Vector3, Frame, Frame, { Frame }, Frame, Frame)
	local resolvedPart = resolveTVScreenBasePart(tvInst)
	local tvPart: BasePart = resolvedPart
		or makeSimplePart(
			fxParent,
			"BreakingNewsScreenPanel",
			Vector3.new(5.8, 3.35, 0.08),
			CFrame.lookAt(tablePos + Vector3.new(10.5, 2.5, -2.5), tablePos + Vector3.new(1.5, 2.5, 5.5)),
			Color3.fromRGB(16, 22, 34)
		)

	local tvPos = tvPart.Position
	local toRoom = horizontalUnit(tablePos - tvPos, Vector3.new(0, 0, 1))

	-- Choose the BasePart face whose normal points most strongly toward the dining table / room
	local existingSG = tvPart:FindFirstChild("BreakingNewsTVScreen")
	local bestFace = Enum.NormalId.Front
	if existingSG and existingSG:IsA("SurfaceGui") then
		bestFace = existingSG.Face
	else
		local candidates = {
			Enum.NormalId.Front,
			Enum.NormalId.Back,
			Enum.NormalId.Right,
			Enum.NormalId.Left,
		}
		local bestDot = -2.0
		for _, face in ipairs(candidates) do
			local n = normalFromSurfaceFace(tvPart.CFrame, face)
			local d = n:Dot(toRoom)
			if d > bestDot then
				bestDot = d
				bestFace = face
			end
		end
	end

	local frontNormal = horizontalUnit(normalFromSurfaceFace(tvPart.CFrame, bestFace), toRoom)
	if frontNormal:Dot(toRoom) < -0.15 then
		frontNormal = toRoom
	end

	-- Attach high-contrast SurfaceGui (ZOffset = 2 so it never Z-fights server's live BreakingNewsTVScreen!)
	local sg = Instance.new("SurfaceGui")
	sg.Name = "WODCutsceneBreakingNewsGui"
	sg.Adornee = tvPart
	sg.Face = bestFace
	sg.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	sg.CanvasSize = Vector2.new(640, 360)
	sg.LightInfluence = 0
	sg.Brightness = 1.35
	sg.ZOffset = 2
	sg.AlwaysOnTop = false
	sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	sg.Parent = fxParent

	-- Layer 1: Peaceful Daytime Leo's City Broadcast (`0.0s - 2.8s`, 6% safe margin each side)
	local peacefulLayer = Instance.new("Frame")
	peacefulLayer.Name = "PeacefulDayBroadcast"
	peacefulLayer.Size = UDim2.fromScale(1, 1)
	peacefulLayer.BackgroundColor3 = Color3.fromRGB(44, 134, 208)
	peacefulLayer.BorderSizePixel = 0
	peacefulLayer.ZIndex = 2
	peacefulLayer.Parent = sg

	local calmHeader = Instance.new("TextLabel")
	calmHeader.Size = UDim2.fromScale(0.88, 0.24)
	calmHeader.Position = UDim2.fromScale(0.06, 0.14)
	calmHeader.BackgroundTransparency = 1
	calmHeader.Font = Enum.Font.GothamBlack
	calmHeader.Text = "LEO'S CITY TV"
	calmHeader.TextScaled = true
	calmHeader.TextColor3 = COL_TEXT_WHITE
	calmHeader.ZIndex = 3
	calmHeader.Parent = peacefulLayer

	local calmSubFrame = Instance.new("Frame")
	calmSubFrame.Size = UDim2.fromScale(0.88, 0.24)
	calmSubFrame.Position = UDim2.fromScale(0.06, 0.50)
	calmSubFrame.BackgroundColor3 = Color3.fromRGB(22, 76, 134)
	calmSubFrame.BorderSizePixel = 0
	calmSubFrame.ZIndex = 3
	calmSubFrame.Parent = peacefulLayer
	addCorner(calmSubFrame, 10)

	local calmSub = Instance.new("TextLabel")
	calmSub.Size = UDim2.fromScale(0.88, 0.78)
	calmSub.Position = UDim2.fromScale(0.06, 0.11)
	calmSub.BackgroundTransparency = 1
	calmSub.Font = Enum.Font.GothamBold
	calmSub.Text = "SUNNY LUNCH FORECAST"
	calmSub.TextScaled = true
	calmSub.TextColor3 = COL_WARM_LUNCH_TEXT
	calmSub.ZIndex = 4
	calmSub.Parent = calmSubFrame

	-- Layer 1B: Brief Analog/Digital Static Flicker (`6.45s - 6.60s`) before Emergency Broadcast
	local staticLayer = Instance.new("Frame")
	staticLayer.Name = "BroadcastStaticFlickerLayer"
	staticLayer.Size = UDim2.fromScale(1, 1)
	staticLayer.BackgroundColor3 = Color3.fromRGB(20, 26, 36)
	staticLayer.BorderSizePixel = 0
	staticLayer.Visible = false
	staticLayer.ZIndex = 4
	staticLayer.Parent = sg

	local staticBars: { Frame } = {}
	for barIdx = 1, 9 do
		local sBar = Instance.new("Frame")
		sBar.Name = "StaticScanBar_" .. tostring(barIdx)
		sBar.Size = UDim2.fromScale(1, 0.065)
		sBar.Position = UDim2.fromScale(0, (barIdx - 1) * 0.11 + 0.02)
		sBar.BackgroundColor3 = if barIdx % 2 == 0
			then Color3.fromRGB(196, 214, 236)
			else Color3.fromRGB(88, 108, 134)
		sBar.BackgroundTransparency = 0.25
		sBar.BorderSizePixel = 0
		sBar.ZIndex = 5
		sBar.Parent = staticLayer
		table.insert(staticBars, sBar)
	end

	-- Layer 2: High-Contrast Emergency Broadcast (`6.6s - 18.0s`, held > 5 full seconds in Scene 2!)
	local breakingLayer = Instance.new("Frame")
	breakingLayer.Name = "BreakingNewsLayer"
	breakingLayer.Size = UDim2.fromScale(1, 1)
	breakingLayer.BackgroundColor3 = Color3.fromRGB(14, 18, 30)
	breakingLayer.BorderSizePixel = 0
	breakingLayer.Visible = false
	breakingLayer.ZIndex = 6
	breakingLayer.Parent = sg
	addStroke(breakingLayer, COL_DEFEND_CYAN, 4, 0.08)

	local alertBanner = Instance.new("Frame")
	alertBanner.Name = "BreakingHeaderBar"
	alertBanner.Size = UDim2.fromScale(0.88, 0.22)
	alertBanner.Position = UDim2.fromScale(0.06, 0.06)
	alertBanner.BackgroundColor3 = COL_NEWS_CRIMSON
	alertBanner.BorderSizePixel = 0
	alertBanner.ZIndex = 7
	alertBanner.Parent = breakingLayer
	addCorner(alertBanner, 10)

	local breakingTitle = Instance.new("TextLabel")
	breakingTitle.Size = UDim2.fromScale(0.88, 0.80)
	breakingTitle.Position = UDim2.fromScale(0.06, 0.10)
	breakingTitle.BackgroundTransparency = 1
	breakingTitle.Font = Enum.Font.GothamBlack
	breakingTitle.Text = "EMERGENCY BROADCAST"
	breakingTitle.TextScaled = true
	breakingTitle.TextColor3 = COL_TEXT_WHITE
	breakingTitle.ZIndex = 8
	breakingTitle.Parent = alertBanner

	local headlineMain = Instance.new("TextLabel")
	headlineMain.Name = "AliensAttackHeadline"
	headlineMain.Size = UDim2.fromScale(0.90, 0.44)
	headlineMain.Position = UDim2.fromScale(0.05, 0.31)
	headlineMain.BackgroundTransparency = 1
	headlineMain.Font = Enum.Font.GothamBlack
	headlineMain.Text = "BREAKING NEWS: ALIEN MOTHERSHIP OVER LEO'S CITY!"
	headlineMain.TextScaled = true
	headlineMain.TextWrapped = true
	headlineMain.TextColor3 = COL_WARM_LUNCH
	headlineMain.ZIndex = 8
	headlineMain.Parent = breakingLayer

	local tickerFrame = Instance.new("Frame")
	tickerFrame.Size = UDim2.fromScale(0.88, 0.17)
	tickerFrame.Position = UDim2.fromScale(0.06, 0.78)
	tickerFrame.BackgroundColor3 = COL_NEWS_CRIMSON
	tickerFrame.BorderSizePixel = 0
	tickerFrame.ZIndex = 7
	tickerFrame.Parent = breakingLayer
	addCorner(tickerFrame, 8)

	local tickerBar = Instance.new("TextLabel")
	tickerBar.Size = UDim2.fromScale(0.88, 0.80)
	tickerBar.Position = UDim2.fromScale(0.06, 0.10)
	tickerBar.BackgroundTransparency = 1
	tickerBar.Font = Enum.Font.GothamBlack
	tickerBar.Text = "PROCEED TO SAFE SHELTER IMMEDIATELY"
	tickerBar.TextScaled = true
	tickerBar.TextColor3 = COL_TEXT_WHITE
	tickerBar.ZIndex = 8
	tickerBar.Parent = tickerFrame

	return tvPos, frontNormal, peacefulLayer, staticLayer, staticBars, breakingLayer, alertBanner
end

local function prepareFamilyActorRig(rigModel: Model, role: string, phase: number): FamilyActorRig
	local origPivot = rigModel:GetPivot()
	local origAnchored: { [BasePart]: boolean } = {}

	local headPart = rigModel:FindFirstChild("Head")
	local resolvedScale = if headPart and headPart:IsA("BasePart")
		then resolveRigScale(rigModel, headPart)
		elseif role == "Sister" then 0.70
		elseif role == "Leo" then 0.78
		elseif role == "Mom" then 0.96
		else 1.03

	local hrp = (
		rigModel:FindFirstChild("HumanoidRootPart")
		or rigModel.PrimaryPart
		or rigModel:FindFirstChildWhichIsA("BasePart")
	) :: BasePart?
	if hrp then
		origAnchored[hrp] = hrp.Anchored
		hrp.Anchored = true
	end

	-- Ensure Motor6D child limbs are unanchored while HumanoidRootPart stays anchored so R15 joints animate every limb!
	for _, d in ipairs(rigModel:GetDescendants()) do
		if d:IsA("Motor6D") and d.Part0 and d.Part1 and d.Part1 ~= hrp then
			local limb = d.Part1
			if origAnchored[limb] == nil then
				origAnchored[limb] = limb.Anchored
			end
			limb.CanCollide = false
			limb.Anchored = false
		end
	end

	local function findRigMotor(motorName: string): (Motor6D?, CFrame)
		local found = rigModel:FindFirstChild(motorName, true)
		if found and found:IsA("Motor6D") then
			return found, found.C0
		end
		return nil, CFrame.identity
	end

	local waistMotor, waistOrigC0 = findRigMotor("Waist")
	local neckMotor, neckOrigC0 = findRigMotor("Neck")
	local leftShoulderMotor, leftShoulderOrigC0 = findRigMotor("LeftShoulder")
	local rightShoulderMotor, rightShoulderOrigC0 = findRigMotor("RightShoulder")
	local leftElbowMotor, leftElbowOrigC0 = findRigMotor("LeftElbow")
	local rightElbowMotor, rightElbowOrigC0 = findRigMotor("RightElbow")
	local leftHipMotor, leftHipOrigC0 = findRigMotor("LeftHip")
	local rightHipMotor, rightHipOrigC0 = findRigMotor("RightHip")
	local leftKneeMotor, leftKneeOrigC0 = findRigMotor("LeftKnee")
	local rightKneeMotor, rightKneeOrigC0 = findRigMotor("RightKnee")
	local leftAnkleMotor, leftAnkleOrigC0 = findRigMotor("LeftAnkle")
	local rightAnkleMotor, rightAnkleOrigC0 = findRigMotor("RightAnkle")

	local hum = rigModel:FindFirstChildOfClass("Humanoid")
	if hum then
		local animator = hum:FindFirstChildOfClass("Animator")
		if not animator then
			local createdAnim = Instance.new("Animator")
			createdAnim.Parent = hum
			animator = createdAnim
		end
		if animator then
			-- Stop server/idle tracks during the cutscene so 60-FPS full-body R15 procedural seated-to-standing
			-- hip/knee/waist/arm/neck Motor6Ds drive exact limb angles with zero double-rotation or streaming delay!
			for _, oldTrack in ipairs(animator:GetPlayingAnimationTracks()) do
				pcall(function()
					oldTrack:Stop(0)
				end)
			end
		end
	end

	return {
		model = rigModel,
		role = role,
		scale = resolvedScale,
		origPivot = origPivot,
		origAnchored = origAnchored,
		sitTrack = nil,
		dinnerConvoTrack = nil,
		shockTrack = nil,
		urgentEvacTrack = nil,
		waistMotor = waistMotor,
		waistOrigC0 = waistOrigC0,
		neckMotor = neckMotor,
		neckOrigC0 = neckOrigC0,
		leftShoulderMotor = leftShoulderMotor,
		leftShoulderOrigC0 = leftShoulderOrigC0,
		rightShoulderMotor = rightShoulderMotor,
		rightShoulderOrigC0 = rightShoulderOrigC0,
		leftElbowMotor = leftElbowMotor,
		leftElbowOrigC0 = leftElbowOrigC0,
		rightElbowMotor = rightElbowMotor,
		rightElbowOrigC0 = rightElbowOrigC0,
		leftHipMotor = leftHipMotor,
		leftHipOrigC0 = leftHipOrigC0,
		rightHipMotor = rightHipMotor,
		rightHipOrigC0 = rightHipOrigC0,
		leftKneeMotor = leftKneeMotor,
		leftKneeOrigC0 = leftKneeOrigC0,
		rightKneeMotor = rightKneeMotor,
		rightKneeOrigC0 = rightKneeOrigC0,
		leftAnkleMotor = leftAnkleMotor,
		leftAnkleOrigC0 = leftAnkleOrigC0,
		rightAnkleMotor = rightAnkleMotor,
		rightAnkleOrigC0 = rightAnkleOrigC0,
		curNeckYaw = 0,
		curNeckPitch = 0,
		curArmPoseBlend = 0,
		phase = phase,
		shockTriggered = false,
		evacGestureTriggered = false,
	}
end

local function restorePreparedStage()
	local function resetActorMotor6D(m: Motor6D?, origC0: CFrame)
		if m and m.Parent then
			m.C0 = origC0
			m.Transform = CFrame.identity
		end
	end

	for part, prevMod in pairs(fadedStageParts) do
		if part and part.Parent then
			part.LocalTransparencyModifier = prevMod
		end
	end
	table.clear(fadedStageParts)

	for _, savedBossTr in ipairs(savedLiveBossTracks) do
		pcall(function()
			if savedBossTr.stopOnCleanup then
				savedBossTr.track:Stop(0.15)
			else
				savedBossTr.track:AdjustSpeed(savedBossTr.origSpeed)
			end
		end)
	end
	table.clear(savedLiveBossTracks)

	local st = activePreparedStage
	activePreparedStage = nil
	if st then
		for _, saved in ipairs(st.roomLights) do
			if saved.light and saved.light.Parent then
				saved.light.Color = saved.origColor
				saved.light.Brightness = saved.origBrightness
			end
		end
		for _, savedRim in ipairs(st.windowRimParts) do
			if savedRim.part and savedRim.part.Parent then
				savedRim.part.Transparency = savedRim.origTransparency
			end
		end
		for _, savedPendant in ipairs(st.pendantSwingItems) do
			if savedPendant.inst and savedPendant.inst.Parent then
				pivotInstance(savedPendant.inst, savedPendant.origCF)
			end
		end
		for _, savedChair in ipairs(st.diningChairs) do
			if savedChair.inst and savedChair.inst.Parent then
				pivotInstance(savedChair.inst, savedChair.origCF)
			end
		end
		if st.stageModel and st.stageModel.Parent then
			for _, d in ipairs(st.stageModel:GetDescendants()) do
				if d:IsA("SurfaceGui") and string.find(d.Name, "BreakingNews", 1, true) ~= nil then
					d.Enabled = true
				elseif (d.Name == "CutsceneUFOInvasionBeam" or d.Name == "CutsceneUFOSearchBeamSheath") and d:IsA("BasePart") then
					d.Transparency = if d.Name == "CutsceneUFOSearchBeamSheath" then 0.72 else 0.46
				end
			end
		end
		if st.ufoRestoreOnCleanup and st.ufoInst and st.ufoInst.Parent then
			pivotInstance(st.ufoInst, st.ufoRestPivot)
		end
		for _, actor in ipairs(st.actors) do
			resetActorMotor6D(actor.waistMotor, actor.waistOrigC0)
			resetActorMotor6D(actor.neckMotor, actor.neckOrigC0)
			resetActorMotor6D(actor.leftShoulderMotor, actor.leftShoulderOrigC0)
			resetActorMotor6D(actor.rightShoulderMotor, actor.rightShoulderOrigC0)
			resetActorMotor6D(actor.leftElbowMotor, actor.leftElbowOrigC0)
			resetActorMotor6D(actor.rightElbowMotor, actor.rightElbowOrigC0)
			resetActorMotor6D(actor.leftHipMotor, actor.leftHipOrigC0)
			resetActorMotor6D(actor.rightHipMotor, actor.rightHipOrigC0)
			resetActorMotor6D(actor.leftKneeMotor, actor.leftKneeOrigC0)
			resetActorMotor6D(actor.rightKneeMotor, actor.rightKneeOrigC0)
			resetActorMotor6D(actor.leftAnkleMotor, actor.leftAnkleOrigC0)
			resetActorMotor6D(actor.rightAnkleMotor, actor.rightAnkleOrigC0)
			if actor.model and actor.model.Parent then
				if NPCAppearanceFactory and type(NPCAppearanceFactory.ApplyEmotionalExpression) == "function" then
					pcall(NPCAppearanceFactory.ApplyEmotionalExpression, actor.model, "Calm")
				end
				actor.model:PivotTo(actor.origPivot)
				for part, wasAnchored in pairs(actor.origAnchored) do
					if part and part.Parent then
						part.Anchored = wasAnchored
					end
				end
				-- Re-enter calm seated idle on the stage rig after cleanup
				local hum = actor.model:FindFirstChildOfClass("Humanoid")
				local anim = hum and hum:FindFirstChildOfClass("Animator")
				if anim then
					pcall(function()
						local sitIdle = Instance.new("Animation")
						sitIdle.AnimationId = ANIM_R15_SIT
						local trk = anim:LoadAnimation(sitIdle)
						sitIdle:Destroy()
						trk.Looped = true
						trk:Play(0.05, 1.0, 1.0)
					end)
				end
			end
		end
	end

	local mRestore = activeMothershipRestore
	activeMothershipRestore = nil
	if mRestore then
		for beamPart, prevMod in pairs(mRestore.beamParts) do
			if beamPart and beamPart.Parent then
				beamPart.LocalTransparencyModifier = prevMod
			end
		end
		if mRestore.inst and mRestore.inst.Parent then
			pivotInstance(mRestore.inst, mRestore.origPivot)
		end
	end

	if tempCutsceneFolder then
		for _, desc in ipairs(tempCutsceneFolder:GetDescendants()) do
			if desc:IsA("Animator") then
				for _, tr in ipairs(desc:GetPlayingAnimationTracks()) do
					pcall(function()
						tr:Stop(0)
					end)
				end
			end
		end
		tempCutsceneFolder:Destroy()
		tempCutsceneFolder = nil
	end
end

local function fadeBlockingRoomWalls(stageRoot: Instance, camPos: Vector3, subjectPos: Vector3)
	for part, prevMod in pairs(fadedStageParts) do
		if part and part.Parent then
			part.LocalTransparencyModifier = prevMod
		end
	end
	table.clear(fadedStageParts)

	local seg = subjectPos - camPos
	local segLen = seg.Magnitude
	if segLen < 1.5 then
		return
	end
	local segDir = seg / segLen

	-- Never fade RightWallX, LeftWallX, Window walls, or Floor/Ceiling so floating skyscrapers 380 studs below are NEVER exposed!
	for _, d in ipairs(stageRoot:GetDescendants()) do
		if d:IsA("BasePart") and d.Transparency < 0.65 and math.max(d.Size.X, d.Size.Y, d.Size.Z) >= 7.5 then
			local n = d.Name
			local isBackWallOnly = (n == "BackWallZ" or n == "BackWall")
			if isBackWallOnly then
				local toPart = d.Position - camPos
				local proj = toPart:Dot(segDir)
				if proj > 0.2 and proj < (segLen - 1.5) then
					local closest = camPos + segDir * proj
					local localPt = d.CFrame:PointToObjectSpace(closest)
					local half = d.Size * 0.5
					if
						math.abs(localPt.X) <= half.X + 0.5
						and math.abs(localPt.Y) <= half.Y + 0.5
						and math.abs(localPt.Z) <= half.Z + 0.8
					then
						fadedStageParts[d] = d.LocalTransparencyModifier
						d.LocalTransparencyModifier = 0.88
					end
				end
			end
		end
	end
end

local function prepareOpeningStoryStage(): PreparedStoryStage
	local function isServerStoryStageFullyStreamed(candidateStage: Instance?): boolean
		if not candidateStage then
			return false
		end
		local hasFloor = (candidateStage:FindFirstChild("LivingRoomFloor", true) ~= nil)
			or (candidateStage:FindFirstChild("DiningFloor", true) ~= nil)
		local hasTable = (candidateStage:FindFirstChild("Home_LunchTableSet", true) ~= nil)
			or (candidateStage:FindFirstChild("FallbackLunchTable", true) ~= nil)
		local hasTV = (candidateStage:FindFirstChild("BreakingNewsScreenPanel", true) ~= nil)
		if not (hasFloor and hasTable and hasTV) then
			return false
		end
		for _, memberName in ipairs({ "FamilyDad", "FamilyMom", "FamilyKidLeo" }) do
			local m = candidateStage:FindFirstChild(memberName, true)
			if not (m and m:IsA("Model")) then
				return false
			end
			if m:FindFirstChild("Head") == nil or m:FindFirstChild("UpperTorso") == nil or m:FindFirstChild("LeftUpperLeg") == nil then
				return false
			end
		end
		return true
	end

	restorePreparedStage()

	local fxFolder = Instance.new("Folder")
	fxFolder.Name = "WODTempStoryMovieFX"
	fxFolder.Parent = Workspace
	tempCutsceneFolder = fxFolder

	-- Use server's `Workspace.LeoFamilyStoryStage` ONLY when completely streamed (floor, table, TV, and R15 family rigs!);
	-- otherwise immediately use the bright 100%-client 3D apartment stage with zero streaming delay!
	local serverStage = Workspace:FindFirstChild("LeoFamilyStoryStage")
	local stageRoot: Instance
	if isServerStoryStageFullyStreamed(serverStage) and serverStage ~= nil then
		if clientFallbackStage then
			clientFallbackStage:Destroy()
			clientFallbackStage = nil
		end
		stageRoot = serverStage
	else
		stageRoot = ensureClientFallbackDiningStage()
	end

	-- Ensure any exterior sky backdrop outside the panoramic window is bright overcast daylight (never night-black!)
	for _, skyName in ipairs({ "WindowSkyBackdrop", "ExteriorSkyBackdrop" }) do
		local skyPart = stageRoot:FindFirstChild(skyName, true)
		if skyPart and skyPart:IsA("BasePart") then
			skyPart.Color = Color3.fromRGB(162, 188, 216)
			skyPart.Material = Enum.Material.SmoothPlastic
			local matteGui = skyPart:FindFirstChild("WindowSkyDuskMatte")
			if matteGui and matteGui:IsA("SurfaceGui") then
				matteGui.Brightness = 1.05
				local fr = matteGui:FindFirstChildOfClass("Frame")
				if fr then
					fr.BackgroundColor3 = Color3.fromRGB(162, 188, 216)
					local ug = fr:FindFirstChildOfClass("UIGradient")
					if ug then
						ug.Color = ColorSequence.new({
							ColorSequenceKeypoint.new(0, Color3.fromRGB(134, 172, 214)),
							ColorSequenceKeypoint.new(0.58, Color3.fromRGB(168, 196, 224)),
							ColorSequenceKeypoint.new(1, Color3.fromRGB(210, 226, 240)),
						})
					end
				end
			end
		end
	end

	local stageOrigin = getInstanceWorldPosition(stageRoot, STORY_STAGE_ORIGIN)

	local tableInst = stageRoot:FindFirstChild("Home_LunchTableSet", true)
	if not tableInst then
		for _, d in ipairs(stageRoot:GetDescendants()) do
			if string.find(string.lower(d.Name), "table") then
				tableInst = d
				break
			end
		end
	end
	local tablePos = if tableInst then getInstanceWorldPosition(tableInst, stageOrigin + Vector3.new(0, 2.5, 0)) else (stageOrigin + Vector3.new(0, 2.5, 0))
	local floorY = resolveDiningFloorY(stageRoot, tablePos)

	-- Query BreakingNewsScreenPanel FIRST; resolve SurfaceGui.Adornee/Parent if needed; NEVER spawn FallbackTVScreen when BreakingNewsScreenPanel exists!
	local tvInst: Instance? = stageRoot:FindFirstChild("BreakingNewsScreenPanel", true)
	if not tvInst then
		local sgOrPart = stageRoot:FindFirstChild("BreakingNewsTVScreen", true)
		if sgOrPart then
			tvInst = resolveTVScreenBasePart(sgOrPart) or sgOrPart
		end
	end
	if not tvInst then
		tvInst = stageRoot:FindFirstChild("Home_LivingRoomTV", true)
	end
	if not tvInst then
		for _, d in ipairs(stageRoot:GetDescendants()) do
			if d:IsA("BasePart") and string.find(string.upper(d.Name), "TV", 1, true) ~= nil then
				tvInst = d
				break
			end
		end
	end
	local tvTargetInst: Instance = tvInst
		or makeSimplePart(
			fxFolder,
			"BreakingNewsScreenPanel",
			Vector3.new(5.8, 3.35, 0.08),
			CFrame.lookAt(tablePos + Vector3.new(10.5, 2.5, -2.5), tablePos + Vector3.new(1.5, 2.5, 5.5)),
			Color3.fromRGB(16, 22, 34)
		)

	local tvPos, tvFrontNormal, tvPeacefulLayer, tvStaticLayer, tvStaticBars, tvBreakingLayer, tvAlertBanner =
		attachBreakingNewsOverlay(tvTargetInst, tablePos, fxFolder)

	local ufoInst = stageRoot:FindFirstChild("CutsceneWindowUFO", true)
		or stageRoot:FindFirstChild("UFO_TacticalGunship", true)
		or stageRoot:FindFirstChild("UFO_AlienMothership", true)
	local ufoRestore = true
	if not ufoInst then
		ufoRestore = false
		local fallbackUfoPos = tablePos + Vector3.new(0, 4.95, -24.0)
		local clonedUfo = cloneMeshTemplate("UFO_TacticalGunship")
			or cloneMeshTemplate("UFO_ScoutSaucer")
			or cloneMeshTemplate("UFO_AlienMothership")
		if clonedUfo then
			clonedUfo.Name = "CutsceneWindowUFO"
			clonedUfo.Size = Vector3.new(15.5, 6.0, 15.0)
			clonedUfo.CFrame = CFrame.lookAt(fallbackUfoPos, tablePos + Vector3.new(0, 1.5, 0))
			clonedUfo.Parent = fxFolder
			ufoInst = clonedUfo
		else
			ufoInst = makeSimplePart(
				fxFolder,
				"CutsceneWindowUFO",
				Vector3.new(4.2, 15.5, 15.5),
				CFrame.new(fallbackUfoPos) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(58, 66, 82),
				Enum.Material.Metal,
				0,
				Enum.PartType.Cylinder
			)
		end
	end

	local resolvedUfo = ufoInst :: Instance
	local rawUfoPivot = getInstancePivot(resolvedUfo, CFrame.new(tablePos + Vector3.new(0, 4.95, -24.0)))
	local ufoRestPivot = rawUfoPivot
	if rawUfoPivot.Position.Y > tablePos.Y + 7.2 then
		ufoRestPivot = CFrame.new(rawUfoPivot.Position.X, tablePos.Y + 4.95, rawUfoPivot.Position.Z) * rawUfoPivot.Rotation
	end
	-- Keep UFO parked high out of frame during peaceful Shot 1 (`0.0s - 4.2s`)
	pivotInstance(resolvedUfo, ufoRestPivot + Vector3.new(0, 42, 0))

	local toWindow = horizontalUnit(ufoRestPivot.Position - tablePos, Vector3.new(0, 0, -1))
	local roomBack = -toWindow
	local roomRight = Vector3.new(-toWindow.Z, 0, toWindow.X)

	-- 4 Bright Shadowless Warm Interior Fill PointLights inside the apartment (especially on the camera side!)
	local fillLights: { PointLight } = {}
	for fillIdx, fillWorldPos in ipairs({
		tablePos + roomBack * 5.2 - roomRight * 4.0 + Vector3.new(0, 4.0, 0),
		tablePos + roomBack * 5.2 + roomRight * 4.0 + Vector3.new(0, 4.0, 0),
		tablePos + roomBack * 2.6 + Vector3.new(0, 4.6, 0),
		tablePos + toWindow * 3.4 + roomRight * 1.8 + Vector3.new(0, 4.2, 0),
	}) do
		local fillHost = makeSimplePart(
			fxFolder,
			"CutsceneWarmInteriorFillHost_" .. tostring(fillIdx),
			Vector3.new(0.3, 0.3, 0.3),
			CFrame.new(fillWorldPos),
			Color3.fromRGB(255, 238, 210),
			Enum.Material.SmoothPlastic,
			1.0
		)
		local fl = Instance.new("PointLight")
		fl.Name = "CutsceneWarmInteriorFillLight_" .. tostring(fillIdx)
		fl.Color = Color3.fromRGB(255, 238, 210)
		fl.Range = 32
		fl.Brightness = 1.65
		fl.Shadows = false
		fl.Parent = fillHost
		table.insert(fillLights, fl)
	end

	-- Vivid Cyan-Emerald Searchlight Cone & Exterior-Only Rim Light outside the panoramic window!
	local beamPart = makeSimplePart(
		fxFolder,
		"CutsceneWindowSearchlightCone",
		Vector3.new(26, 3.6, 3.6),
		CFrame.new(ufoRestPivot.Position),
		Color3.fromRGB(58, 248, 186),
		Enum.Material.Neon,
		1.0,
		Enum.PartType.Cylinder
	)
	local beamSheathPart = makeSimplePart(
		fxFolder,
		"CutsceneWindowSearchlightSheath",
		Vector3.new(26, 7.6, 7.6),
		CFrame.new(ufoRestPivot.Position),
		Color3.fromRGB(72, 224, 255),
		Enum.Material.ForceField,
		1.0,
		Enum.PartType.Cylinder
	)

	-- Positioned OUTSIDE the panoramic glass (`0.74` toward exterior UFO) with restrained range/brightness
	local lightHost = makeSimplePart(
		fxFolder,
		"WindowExteriorCyanEmeraldRimHost",
		Vector3.new(0.5, 0.5, 0.5),
		CFrame.new(tablePos:Lerp(ufoRestPivot.Position, 0.74) + Vector3.new(0, 2.4, 0)),
		Color3.fromRGB(64, 236, 198),
		Enum.Material.SmoothPlastic,
		1.0
	)
	local blueVioletLight = Instance.new("PointLight")
	blueVioletLight.Color = Color3.fromRGB(64, 236, 198)
	blueVioletLight.Range = 20
	blueVioletLight.Brightness = 0
	blueVioletLight.Shadows = false
	blueVioletLight.Parent = lightHost

	local roomLights: { SavedStageLight } = {}
	for _, d in ipairs(stageRoot:GetDescendants()) do
		if d:IsA("PointLight") or d:IsA("SpotLight") then
			local parentPart = d.Parent
			if not (parentPart and parentPart.Name == "BreakingNewsScreenPanel") then
				table.insert(roomLights, {
					light = d,
					origColor = d.Color,
					origBrightness = d.Brightness,
				})
			end
		end
	end

	local windowRimParts: { SavedStageRimPart } = {}
	for _, rimName in ipairs({ "WindowEmergencyRimRed", "WindowEmergencyRimCyan" }) do
		local rimPart = stageRoot:FindFirstChild(rimName, true)
		if rimPart and rimPart:IsA("BasePart") then
			table.insert(windowRimParts, {
				part = rimPart,
				origTransparency = rimPart.Transparency,
			})
		end
	end

	-- Rising warm lunch steam over Home_LunchTableSet (Beat 1)
	local steamHost = makeSimplePart(
		fxFolder,
		"WarmLunchSteamHost",
		Vector3.new(2.2, 0.2, 2.2),
		CFrame.new(tablePos + Vector3.new(0, 0.85, 0)),
		Color3.fromRGB(255, 246, 232),
		Enum.Material.SmoothPlastic,
		1.0
	)
	local steamEmitter = Instance.new("ParticleEmitter")
	steamEmitter.Name = "WarmLunchSteamEmitter"
	steamEmitter.Color = ColorSequence.new(Color3.fromRGB(255, 248, 236))
	steamEmitter.LightEmission = 0
	steamEmitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.14),
		NumberSequenceKeypoint.new(0.5, 0.22),
		NumberSequenceKeypoint.new(1, 0.30),
	})
	steamEmitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.88),
		NumberSequenceKeypoint.new(0.35, 0.84),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	steamEmitter.Lifetime = NumberRange.new(0.9, 1.3)
	steamEmitter.Rate = 2
	steamEmitter.Speed = NumberRange.new(0.65, 1.05)
	steamEmitter.SpreadAngle = Vector2.new(10, 10)
	steamEmitter.EmissionDirection = Enum.NormalId.Top
	steamEmitter.Parent = steamHost

	local steamPuffs: { BasePart } = {}
	for puffIdx = 1, 3 do
		local puff = makeSimplePart(
			fxFolder,
			"WarmLunchSteamPuff_" .. tostring(puffIdx),
			Vector3.new(0.55, 0.55, 0.55),
			CFrame.new(tablePos + Vector3.new((puffIdx - 2) * 0.95, 1.15, 0)),
			Color3.fromRGB(255, 246, 232),
			Enum.Material.SmoothPlastic,
			0.74,
			Enum.PartType.Ball
		)
		table.insert(steamPuffs, puff)
	end

	-- Distant storm lightning flash outside the mullioned window (Beat 2)
	local lightningSheet = makeSimplePart(
		fxFolder,
		"WindowStormLightningSheet",
		Vector3.new(46, 24, 0.4),
		CFrame.lookAt(ufoRestPivot.Position + Vector3.new(0, 4.5, -13.0), tablePos + Vector3.new(0, 4.5, 0)),
		Color3.fromRGB(205, 236, 255),
		Enum.Material.Neon,
		1.0
	)
	local lightningHost = makeSimplePart(
		fxFolder,
		"WindowStormLightningHost",
		Vector3.new(0.4, 0.4, 0.4),
		CFrame.new(tablePos:Lerp(ufoRestPivot.Position, 0.58) + Vector3.new(0, 4.2, 0)),
		Color3.fromRGB(205, 236, 255),
		Enum.Material.SmoothPlastic,
		1.0
	)
	local lightningLight = Instance.new("PointLight")
	lightningLight.Name = "WindowStormLightningLight"
	lightningLight.Color = Color3.fromRGB(196, 232, 255)
	lightningLight.Range = 36
	lightningLight.Brightness = 0
	lightningLight.Shadows = false
	lightningLight.Parent = lightningHost

	-- Pendant lamp physical pendulum discovery (`ApartmentPendantLamp` first, fallback to stage chandelier parts)
	local pendantSwingItems: { SavedPendantItem } = {}
	local pendantHingePos = Vector3.new(tablePos.X, tablePos.Y + 13.2, tablePos.Z)
	local apartmentPendant = stageRoot:FindFirstChild("ApartmentPendantLamp", true)
	if apartmentPendant and (apartmentPendant:IsA("Model") or apartmentPendant:IsA("BasePart")) then
		local origCF = getInstancePivot(apartmentPendant, CFrame.new(tablePos + Vector3.new(0, 7.5, 0)))
		table.insert(pendantSwingItems, {
			inst = apartmentPendant,
			origCF = origCF,
		})
		if apartmentPendant:IsA("Model") then
			local bbCF, bbSize = apartmentPendant:GetBoundingBox()
			pendantHingePos = Vector3.new(bbCF.Position.X, bbCF.Position.Y + bbSize.Y * 0.5, bbCF.Position.Z)
		elseif apartmentPendant:IsA("BasePart") then
			pendantHingePos = origCF.Position + Vector3.new(0, apartmentPendant.Size.Y * 0.5 + 1.8, 0)
		end
	else
		local topY = -math.huge
		local centerX = tablePos.X
		local centerZ = tablePos.Z
		for _, partName in ipairs({
			"ChandelierRod",
			"PendantOuterShade",
			"PendantLinenBand",
			"ChandelierLamp",
			"PendantPoolSpotHost",
			"PendantDownrod",
			"PendantDrumShade",
			"DiningPendantLamp",
			"PendantSpotEmitter",
		}) do
			local p = stageRoot:FindFirstChild(partName, true)
			if p and p:IsA("BasePart") then
				table.insert(pendantSwingItems, {
					inst = p,
					origCF = p.CFrame,
				})
				local candidateTop = p.Position.Y + p.Size.Y * 0.5
				if candidateTop > topY then
					topY = candidateTop
					centerX = p.Position.X
					centerZ = p.Position.Z
				end
			end
		end
		if topY > -math.huge then
			pendantHingePos = Vector3.new(centerX, topY, centerZ)
		end
	end

	-- Upgrade Dad (bald, bearded, warm-navy rolled-cuff sweater) & Mom (golden blonde), and seat all 4 in individual chairs!
	ensureFamilyStageFourSeatSetup(stageRoot, tablePos, ufoRestPivot.Position)

	local diningChairs: { SavedDiningChair } = {}
	for _, chairSpec in ipairs({
		{ Name = "FamilyDadChair", FallbackDir = roomRight },
		{ Name = "FamilyMomChair", FallbackDir = -roomRight },
		{ Name = "FamilyKidLeoChair", FallbackDir = horizontalUnit(toWindow * 0.78 - roomRight * 0.62, toWindow) },
		{ Name = "FamilyLittleGirlChair", FallbackDir = horizontalUnit(toWindow * 0.78 + roomRight * 0.62, toWindow) },
	}) do
		local chairInst = stageRoot:FindFirstChild(chairSpec.Name, true)
		if chairInst and (chairInst:IsA("Model") or chairInst:IsA("BasePart")) then
			local origCF = getInstancePivot(chairInst, CFrame.new(tablePos))
			local awayDir = if chairSpec.Name == "FamilyDadChair" or chairSpec.Name == "FamilyMomChair"
				then horizontalUnit(origCF.Position - tablePos, chairSpec.FallbackDir)
				else chairSpec.FallbackDir
			table.insert(diningChairs, {
				inst = chairInst,
				origCF = origCF,
				slideDir = awayDir,
			})
		end
	end

	local actors: { FamilyActorRig } = {}
	for idx, spec in ipairs({
		{ Name = "FamilyDad", Role = "Dad" },
		{ Name = "FamilyMom", Role = "Mom" },
		{ Name = "FamilyKidLeo", Role = "Leo" },
		{ Name = "FamilyLittleGirl", Role = "Sister" },
	}) do
		local found = stageRoot:FindFirstChild(spec.Name, true)
		if found and found:IsA("Model") then
			table.insert(actors, prepareFamilyActorRig(found, spec.Role, idx * 1.15))
		end
	end

	local prepared: PreparedStoryStage = {
		stageModel = stageRoot,
		floorY = floorY,
		tablePos = tablePos,
		tvPos = tvPos,
		tvFrontNormal = tvFrontNormal,
		ufoInst = resolvedUfo,
		ufoRestPivot = ufoRestPivot,
		ufoRestoreOnCleanup = ufoRestore,
		tractorBeamPart = beamPart,
		tractorBeamSheathPart = beamSheathPart,
		windowBlueVioletLight = blueVioletLight,
		stormLightningSheet = lightningSheet,
		stormLightningLight = lightningLight,
		lunchSteamEmitter = steamEmitter,
		lunchSteamPuffs = steamPuffs,
		pendantSwingItems = pendantSwingItems,
		pendantHingePos = pendantHingePos,
		diningChairs = diningChairs,
		fillLights = fillLights,
		roomLights = roomLights,
		windowRimParts = windowRimParts,
		tvPeacefulLayer = tvPeacefulLayer,
		tvStaticLayer = tvStaticLayer,
		tvStaticBars = tvStaticBars,
		tvBreakingLayer = tvBreakingLayer,
		tvAlertBanner = tvAlertBanner,
		actors = actors,
	}
	activePreparedStage = prepared
	return prepared
end

--------------------------------------------------------------------------------
-- 5. SCENE 4 & 5 STREET EVACUATION, `Alien_ArmoredDropPod`, UNFOLDING GOLIATH & HQ FOB
--------------------------------------------------------------------------------
type DroppingArmoredPod = {
	pod: BasePart,
	wake: BasePart,
	startPos: Vector3,
	endPos: Vector3,
	delaySec: number,
	isPrimary: boolean,
}

type ArmoredPodPetal = {
	part: BasePart,
	dir: Vector3,
	yawRad: number,
}

type EvacCitizenActor = {
	model: Model,
	rolePreset: string,
	scale: number,
	runSpeedMult: number,
	hipHeight: number,
	laneX: number,
	startZ: number,
	endZ: number,
	cowerTrack: AnimationTrack?,
	runTrack: AnimationTrack?,
	urgentEvacTrack: AnimationTrack?,
	shelterReliefTrack: AnimationTrack?,
	leftHipMotor: Motor6D?,
	leftHipOrigC0: CFrame,
	rightHipMotor: Motor6D?,
	rightHipOrigC0: CFrame,
	leftKneeMotor: Motor6D?,
	leftKneeOrigC0: CFrame,
	rightKneeMotor: Motor6D?,
	rightKneeOrigC0: CFrame,
	leftShoulderMotor: Motor6D?,
	leftShoulderOrigC0: CFrame,
	rightShoulderMotor: Motor6D?,
	rightShoulderOrigC0: CFrame,
	leftElbowMotor: Motor6D?,
	leftElbowOrigC0: CFrame,
	rightElbowMotor: Motor6D?,
	rightElbowOrigC0: CFrame,
	reliefTriggered: boolean,
	fadeParts: { [BasePart]: number },
}

type StreetEvacVignette = {
	groundY: number,
	craterPart: BasePart,
	craterCoreGlow: BasePart,
	shockwaveRing: BasePart,
	secondaryRingL: BasePart,
	secondaryRingR: BasePart,
	podPetals: { ArmoredPodPetal },
	craterSmokeEmitter: ParticleEmitter,
	podEmberEmitter: ParticleEmitter,
	avenueMistEmitter: ParticleEmitter,
	shelterPerimeterArc: BasePart,
	evacCitizens: { EvacCitizenActor },
	monsterModel: Model,
	monsterRoarTrack: AnimationTrack?,
	monsterStalkTrack: AnimationTrack?,
	monsterLeapComboTrack: AnimationTrack?,
	monsterTailMotor: Motor6D?,
	monsterTailOrigC0: CFrame,
	monsterFadeParts: { [BasePart]: number },
	heroCarPos: Vector3,
	heroShowcaseFadeParts: { [BasePart]: number },
	stalkTriggered: boolean,
	roarTriggered: boolean,
	leapTriggered: boolean,
	petalsBlown: boolean,
}

local function resolveGrandAvenueGroundY(fxFolder: Instance): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { fxFolder }
	if localPlayer.Character then
		table.insert(exclude, localPlayer.Character)
	end
	params.FilterDescendantsInstances = exclude
	params.IgnoreWater = true
	local hit = Workspace:Raycast(Vector3.new(0, 24, -28), Vector3.new(0, -40, 0), params)
	if hit and hit.Position.Y >= -0.5 and hit.Position.Y <= 3.0 then
		return hit.Position.Y
	end
	return 0.20
end

local function buildCutsceneEvacCitizen(
	fxFolder: Instance,
	name: string,
	preset: string,
	scale: number,
	sweaterColor: Color3,
	pantsColor: Color3,
	laneX: number,
	startZ: number,
	endZ: number
): EvacCitizenActor
	local parkedCF = CFrame.new(laneX, -85, startZ)
	local builtModel: Model? = nil
	-- Grounded standing/running HipHeight (2.86 * scale keeps planted shoe sole flush on asphalt during R15Run flex!)
	local hipHeight = 2.86 * scale
	local factoryPreset = if preset == "LittleGirl" then "KidLeo" else preset
	local defaultHair = if preset == "Mom"
		then Color3.fromRGB(238, 198, 88)
		elseif preset == "LittleGirl" then Color3.fromRGB(244, 208, 102)
		elseif preset == "Dad" then Color3.fromRGB(40, 30, 24)
		else Color3.fromRGB(68, 44, 28)
	local defaultSkin = if preset == "LittleGirl"
		then Color3.fromRGB(248, 210, 180)
		elseif preset == "Dad" then Color3.fromRGB(234, 186, 148)
		else Color3.fromRGB(242, 202, 170)

	if NPCAppearanceFactory and type(NPCAppearanceFactory.BuildAnimatedR15FamilyMember) == "function" then
		local ok, res = pcall(NPCAppearanceFactory.BuildAnimatedR15FamilyMember, {
			Name = name,
			Preset = factoryPreset,
			Scale = scale,
			SweaterColor = sweaterColor,
			PantsColor = pantsColor,
			SkinColor = defaultSkin,
			HairColor = defaultHair,
			Anchored = true,
			PlaySitIdle = false,
			CFrame = parkedCF,
			Parent = fxFolder,
		})
		if ok and type(res) == "table" and typeof(res.Model) == "Instance" and res.Model:IsA("Model") then
			builtModel = res.Model
			if type(res.HipHeight) == "number" then
				hipHeight = math.max(1.80 * scale, res.HipHeight - 0.08 * scale)
			end
		end
	end

	if not builtModel then
		builtModel = buildFallbackR15FamilyMember(
			fxFolder,
			name,
			sweaterColor,
			pantsColor,
			defaultSkin,
			defaultHair,
			scale,
			parkedCF
		)
	end

	local rig = builtModel :: Model
	if preset == "Dad" then
		applyDadBaldBeardVisuals(rig)
	elseif preset == "Mom" then
		applyMomGoldenBlondeHairVisuals(rig)
	elseif preset == "LittleGirl" then
		applyBlondeLittleGirlVisuals(rig)
	end

	local hrp = (rig:FindFirstChild("HumanoidRootPart") or rig.PrimaryPart or rig:FindFirstChildWhichIsA("BasePart")) :: BasePart?
	if hrp then
		rig.PrimaryPart = hrp
		hrp.Anchored = true
	end
	local fadeParts: { [BasePart]: number } = {}
	for _, d in ipairs(rig:GetDescendants()) do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			if d ~= hrp then
				d.Anchored = false
			end
			if d.Transparency < 0.99 then
				fadeParts[d] = d.Transparency
			end
		end
	end

	local function getEvacMotor(motorName: string): (Motor6D?, CFrame)
		local found = rig:FindFirstChild(motorName, true)
		if found and found:IsA("Motor6D") then
			return found, found.C0
		end
		return nil, CFrame.identity
	end
	local lHip, lHipC0 = getEvacMotor("LeftHip")
	local rHip, rHipC0 = getEvacMotor("RightHip")
	local lKnee, lKneeC0 = getEvacMotor("LeftKnee")
	local rKnee, rKneeC0 = getEvacMotor("RightKnee")
	local lSho, lShoC0 = getEvacMotor("LeftShoulder")
	local rSho, rShoC0 = getEvacMotor("RightShoulder")
	local lElb, lElbC0 = getEvacMotor("LeftElbow")
	local rElb, rElbC0 = getEvacMotor("RightElbow")

	local cowerTrack: AnimationTrack? = nil
	local runTrack: AnimationTrack? = nil
	local urgentEvacTrack: AnimationTrack? = nil
	local shelterReliefTrack: AnimationTrack? = nil
	local hum = rig:FindFirstChildOfClass("Humanoid")
	local animator: Animator? = nil
	if hum then
		animator = hum:FindFirstChildOfClass("Animator")
		if not animator then
			local created = Instance.new("Animator")
			created.Parent = hum
			animator = created
		end
	end
	if animator then
		for _, oldTr in ipairs(animator:GetPlayingAnimationTracks()) do
			pcall(function()
				oldTr:Stop(0)
			end)
		end
		local okRun, trRun = pcall(function()
			local a = Instance.new("Animation")
			a.AnimationId = ANIM_R15_RUN
			local loaded = animator:LoadAnimation(a)
			a:Destroy()
			return loaded
		end)
		if okRun and trRun then
			trRun.Priority = Enum.AnimationPriority.Movement
			trRun.Looped = true
			runTrack = trRun
		end

		local okCower, trCower = pcall(function()
			local a = Instance.new("Animation")
			a.AnimationId = ANIM_CITIZEN_COWER_PANIC
			local loaded = animator:LoadAnimation(a)
			a:Destroy()
			return loaded
		end)
		if okCower and trCower then
			trCower.Priority = Enum.AnimationPriority.Action4
			trCower.Looped = true
			cowerTrack = trCower
		end

		if preset == "Dad" or preset == "Mom" then
			local okEvac, trEvac = pcall(function()
				local a = Instance.new("Animation")
				a.AnimationId = ANIM_PARENT_URGENT_EVAC
				local loaded = animator:LoadAnimation(a)
				a:Destroy()
				return loaded
			end)
			if okEvac and trEvac then
				trEvac.Priority = Enum.AnimationPriority.Action2
				trEvac.Looped = true
				urgentEvacTrack = trEvac
			end
		end

		local okRelief, trRelief = pcall(function()
			local a = Instance.new("Animation")
			a.AnimationId = ANIM_CITIZEN_SHELTER_RELIEF
			local loaded = animator:LoadAnimation(a)
			a:Destroy()
			return loaded
		end)
		if okRelief and trRelief then
			trRelief.Priority = Enum.AnimationPriority.Action3
			trRelief.Looped = true
			shelterReliefTrack = trRelief
		end
	end

	-- Child-cadence stride multiplier so shorter child legs pump naturally at ~11 studs/sec without sliding!
	local runSpeedMult = math.clamp(0.91 / math.max(0.64, math.pow(scale, 0.80)), 0.86, 1.22)

	return {
		model = rig,
		rolePreset = preset,
		scale = scale,
		runSpeedMult = runSpeedMult,
		hipHeight = hipHeight,
		laneX = laneX,
		startZ = startZ,
		endZ = endZ,
		cowerTrack = cowerTrack,
		runTrack = runTrack,
		urgentEvacTrack = urgentEvacTrack,
		shelterReliefTrack = shelterReliefTrack,
		leftHipMotor = lHip,
		leftHipOrigC0 = lHipC0,
		rightHipMotor = rHip,
		rightHipOrigC0 = rHipC0,
		leftKneeMotor = lKnee,
		leftKneeOrigC0 = lKneeC0,
		rightKneeMotor = rKnee,
		rightKneeOrigC0 = rKneeC0,
		leftShoulderMotor = lSho,
		leftShoulderOrigC0 = lShoC0,
		rightShoulderMotor = rSho,
		rightShoulderOrigC0 = rShoC0,
		leftElbowMotor = lElb,
		leftElbowOrigC0 = lElbC0,
		rightElbowMotor = rElb,
		rightElbowOrigC0 = rElbC0,
		reliefTriggered = false,
		fadeParts = fadeParts,
	}
end

local function buildArmoredPodPetalsAndEmbers(
	fxFolder: Instance,
	impactCenter: Vector3,
	petalScale: number,
	accentColor: Color3
): ({ ArmoredPodPetal }, ParticleEmitter)
	local petals: { ArmoredPodPetal } = {}
	for i = 1, 4 do
		local yaw = ((i - 1) * 0.5 + 0.25) * math.pi
		local dir = Vector3.new(math.sin(yaw), 0, math.cos(yaw))
		local petal = makeSimplePart(
			fxFolder,
			"ArmoredPodPetal_" .. tostring(i),
			Vector3.new(2.2 * petalScale, 5.4 * petalScale, 0.75 * petalScale),
			CFrame.new(impactCenter.X, -90, impactCenter.Z),
			Color3.fromRGB(42, 46, 62),
			Enum.Material.Metal,
			0
		)
		local seam = makeSimplePart(
			fxFolder,
			"ArmoredPodPetalSeam_" .. tostring(i),
			Vector3.new(0.32 * petalScale, 4.6 * petalScale, 0.82 * petalScale),
			petal.CFrame,
			accentColor,
			Enum.Material.Neon,
			0.12
		)
		seam.Anchored = false
		local wc = Instance.new("WeldConstraint")
		wc.Part0 = petal
		wc.Part1 = seam
		wc.Parent = seam

		table.insert(petals, {
			part = petal,
			dir = dir,
			yawRad = yaw,
		})
	end

	local emberHost = makeSimplePart(
		fxFolder,
		"DropPodImpactEmberHost",
		Vector3.new(4.2, 0.3, 4.2),
		CFrame.new(impactCenter + Vector3.new(0, 0.5, 0)),
		accentColor,
		Enum.Material.SmoothPlastic,
		1.0
	)
	local emberEmitter = Instance.new("ParticleEmitter")
	emberEmitter.Name = "DropPodGlowingEmbers"
	emberEmitter.Enabled = false
	emberEmitter.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 214, 128)),
		ColorSequenceKeypoint.new(0.45, accentColor),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(72, 44, 96)),
	})
	emberEmitter.LightEmission = 0.85
	emberEmitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.38),
		NumberSequenceKeypoint.new(0.5, 0.24),
		NumberSequenceKeypoint.new(1, 0.04),
	})
	emberEmitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.05),
		NumberSequenceKeypoint.new(0.7, 0.35),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	emberEmitter.Lifetime = NumberRange.new(0.75, 1.45)
	emberEmitter.Rate = 48
	emberEmitter.Speed = NumberRange.new(9.0, 21.0)
	emberEmitter.Acceleration = Vector3.new(0, -18.0, 0)
	emberEmitter.SpreadAngle = Vector2.new(58, 58)
	emberEmitter.EmissionDirection = Enum.NormalId.Top
	emberEmitter.Parent = emberHost

	return petals, emberEmitter
end

local function buildCutsceneUnfoldingGoliath(
	fxFolder: Instance,
	withWeakpointCore: boolean
): (Model, AnimationTrack?, { [BasePart]: number }, AnimationTrack?, AnimationTrack?, Motor6D?, CFrame)
	local templates = getMeshTemplatesFolder()
	local goliathSrc = templates and (templates:FindFirstChild("AlienRig_GoliathBrute") or templates:FindFirstChild("AlienRig_SkitterGrunt"))
	local isGoliathTemplate = (goliathSrc ~= nil and goliathSrc.Name == "AlienRig_GoliathBrute")
	local monsterRig: Model

	if goliathSrc and goliathSrc:IsA("Model") then
		-- Preserve 100% of baked MeshPart TextureIDs & SurfaceAppearances on AlienRig_GoliathBrute!
		monsterRig = goliathSrc:Clone()
		monsterRig.Name = "CutsceneUnfoldingAlienGoliath"
	else
		monsterRig = Instance.new("Model")
		monsterRig.Name = "CutsceneUnfoldingAlienGoliath"
		local hrpFallback = makeSimplePart(
			monsterRig,
			"HumanoidRootPart",
			Vector3.new(2.8, 2.8, 1.4),
			CFrame.new(0, -85, -45),
			Color3.fromRGB(32, 28, 44),
			Enum.Material.SmoothPlastic,
			1.0
		)
		local torsoFallback = makeSimplePart(
			monsterRig,
			"UpperTorso",
			Vector3.new(3.4, 3.6, 2.0),
			CFrame.new(0, -85, -45),
			Color3.fromRGB(44, 36, 58),
			Enum.Material.Metal,
			0
		)
		local headFallback = makeSimplePart(
			monsterRig,
			"Head",
			Vector3.new(1.8, 1.8, 1.8),
			CFrame.new(0, -82.4, -45),
			Color3.fromRGB(52, 42, 68),
			Enum.Material.Metal,
			0
		)
		torsoFallback.Anchored = false
		headFallback.Anchored = false
		local mRoot = Instance.new("Motor6D")
		mRoot.Name = "Root"
		mRoot.Part0 = hrpFallback
		mRoot.Part1 = torsoFallback
		mRoot.Parent = torsoFallback
		local mNeck = Instance.new("Motor6D")
		mNeck.Name = "Neck"
		mNeck.Part0 = torsoFallback
		mNeck.Part1 = headFallback
		mNeck.C0 = CFrame.new(0, 2.55, 0)
		mNeck.Parent = headFallback
		local humFallback = Instance.new("Humanoid")
		humFallback.RigType = Enum.HumanoidRigType.R15
		humFallback.Parent = monsterRig
		monsterRig.PrimaryPart = hrpFallback
	end

	local rigHrp = (
		monsterRig:FindFirstChild("HumanoidRootPart")
		or monsterRig.PrimaryPart
		or monsterRig:FindFirstChildWhichIsA("BasePart")
	) :: BasePart?
	if rigHrp then
		monsterRig.PrimaryPart = rigHrp
		rigHrp.Anchored = true
		rigHrp.Transparency = 1
	end

	for _, d in ipairs(monsterRig:GetDescendants()) do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			if d ~= rigHrp then
				d.Anchored = false
			end
		end
	end

	local rigHum = monsterRig:FindFirstChildOfClass("Humanoid")
	if rigHum then
		rigHum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		rigHum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	end

	-- Attach sculpted Alien_VoidOverlordHead / Alien_XenomorphCrestHead onto Head while preserving all limb TextureIDs!
	local rigHead = monsterRig:FindFirstChild("Head")
	if rigHead and rigHead:IsA("BasePart") then
		local headTplName = if isGoliathTemplate then "Alien_VoidOverlordHead" else "Alien_XenomorphCrestHead"
		local crestTemplate = templates and (templates:FindFirstChild(headTplName) or templates:FindFirstChild("Alien_XenomorphCrestHead"))
		if crestTemplate and crestTemplate:IsA("BasePart") and monsterRig:FindFirstChild(crestTemplate.Name) == nil then
			rigHead.Transparency = 1
			local crest = crestTemplate:Clone()
			crest.Name = crestTemplate.Name
			crest.Size = if isGoliathTemplate then Vector3.new(2.6, 2.9, 2.8) else Vector3.new(1.95, 2.25, 2.75)
			crest.Anchored = false
			crest.CanCollide = false
			crest.CanQuery = false
			crest.CanTouch = false
			crest.Massless = true
			crest.CFrame = rigHead.CFrame * CFrame.new(0, 0.22, -0.06)
			crest.Parent = monsterRig

			local weld = Instance.new("WeldConstraint")
			weld.Name = "AlienHelmetWeld"
			weld.Part0 = rigHead
			weld.Part1 = crest
			weld.Parent = crest
		end
	end

	-- Optional glowing weakpoint chest core for Boss Landfall readability
	local upperTorso = monsterRig:FindFirstChild("UpperTorso")
	if withWeakpointCore and upperTorso and upperTorso:IsA("BasePart") then
		local core = makeSimplePart(
			monsterRig,
			"CutsceneBossGlowingWeakpoint",
			Vector3.new(1.35, 1.35, 0.75),
			upperTorso.CFrame * CFrame.new(0, 0.15, -upperTorso.Size.Z * 0.48),
			COL_ALIEN_GREEN,
			Enum.Material.Neon,
			0.05,
			Enum.PartType.Ball
		)
		core.Anchored = false
		local wc = Instance.new("WeldConstraint")
		wc.Part0 = upperTorso
		wc.Part1 = core
		wc.Parent = core
	end

	-- Ensure segmented armored scorpion tail with Motor6D "AlienTailWhipWeld" on LowerTorso for cutscene tail whip choreography!
	local tailHostPart = (monsterRig:FindFirstChild("LowerTorso") or monsterRig:FindFirstChild("UpperTorso")) :: BasePart?
	local existingTailM6D = monsterRig:FindFirstChild("AlienTailWhipWeld", true)
	local tailMotor: Motor6D? = if existingTailM6D and existingTailM6D:IsA("Motor6D") then existingTailM6D else nil
	if not tailMotor and tailHostPart then
		local tailBase = makeSimplePart(
			monsterRig,
			"CutsceneAlienTailSeg1",
			Vector3.new(0.58, 0.58, 2.35),
			tailHostPart.CFrame * CFrame.new(0, -0.15, 1.45),
			Color3.fromRGB(28, 24, 42),
			Enum.Material.SmoothPlastic,
			0
		)
		tailBase.Anchored = false
		local tailMid = makeSimplePart(
			monsterRig,
			"CutsceneAlienTailSeg2",
			Vector3.new(0.42, 0.42, 2.05),
			tailBase.CFrame * CFrame.new(0, 0.36, 1.85) * CFrame.Angles(math.rad(22), 0, 0),
			Color3.fromRGB(36, 30, 54),
			Enum.Material.SmoothPlastic,
			0
		)
		tailMid.Anchored = false
		local tailStinger = makeSimplePart(
			monsterRig,
			"CutsceneAlienTailStinger",
			Vector3.new(0.32, 0.52, 1.15),
			tailMid.CFrame * CFrame.new(0, 0.38, 1.32) * CFrame.Angles(math.rad(28), 0, 0),
			if withWeakpointCore then COL_BOSS_PURPLE else COL_ALIEN_GREEN,
			Enum.Material.Neon,
			0.06
		)
		tailStinger.Anchored = false
		local wcMid = Instance.new("WeldConstraint")
		wcMid.Part0 = tailBase
		wcMid.Part1 = tailMid
		wcMid.Parent = tailMid
		local wcTip = Instance.new("WeldConstraint")
		wcTip.Part0 = tailMid
		wcTip.Part1 = tailStinger
		wcTip.Parent = tailStinger

		local createdTailM6D = Instance.new("Motor6D")
		createdTailM6D.Name = "AlienTailWhipWeld"
		createdTailM6D.Part0 = tailHostPart
		createdTailM6D.Part1 = tailBase
		createdTailM6D.C0 = CFrame.new(0, -0.15, tailHostPart.Size.Z * 0.46)
		createdTailM6D.C1 = CFrame.new(0, 0, -1.10)
		createdTailM6D.Parent = tailHostPart
		tailMotor = createdTailM6D
	end
	local tailOrigC0 = if tailMotor then tailMotor.C0 else CFrame.identity

	monsterRig.Parent = fxFolder
	monsterRig:PivotTo(CFrame.new(0, -85, -45))

	local fadeParts: { [BasePart]: number } = {}
	for _, d in ipairs(monsterRig:GetDescendants()) do
		if d:IsA("BasePart") and d ~= rigHrp and d.Transparency < 0.99 then
			fadeParts[d] = d.Transparency
		end
	end

	local roarTrack: AnimationTrack? = nil
	local stalkTrack: AnimationTrack? = nil
	local leapComboTrack: AnimationTrack? = nil
	if rigHum then
		local animator = rigHum:FindFirstChildOfClass("Animator")
		if not animator then
			local created = Instance.new("Animator")
			created.Parent = rigHum
			animator = created
		end
		if animator then
			local okStalk, trStalk = pcall(function()
				local a = Instance.new("Animation")
				a.AnimationId = ANIM_ALIEN_HUNCHED_STALK
				local loaded = animator:LoadAnimation(a)
				a:Destroy()
				return loaded
			end)
			if okStalk and trStalk then
				trStalk.Priority = Enum.AnimationPriority.Movement
				trStalk.Looped = true
				stalkTrack = trStalk
			end

			local okLeap, trLeap = pcall(function()
				local a = Instance.new("Animation")
				a.AnimationId = ANIM_ALIEN_FERAL_LEAP_COMBO
				local loaded = animator:LoadAnimation(a)
				a:Destroy()
				return loaded
			end)
			if okLeap and trLeap then
				trLeap.Priority = Enum.AnimationPriority.Action3
				trLeap.Looped = false
				leapComboTrack = trLeap
			end

			local okRoar, trRoar = pcall(function()
				local a = Instance.new("Animation")
				a.AnimationId = ANIM_ALIEN_ROAR_TAUNT
				local loaded = animator:LoadAnimation(a)
				a:Destroy()
				return loaded
			end)
			if okRoar and trRoar then
				trRoar.Priority = Enum.AnimationPriority.Action4
				trRoar.Looped = false
				roarTrack = trRoar
			end
		end
	end

	return monsterRig, roarTrack, fadeParts, stalkTrack, leapComboTrack, tailMotor, tailOrigC0
end

local function prepareSkyMothershipPodsAndStreetDrama(
	fxFolder: Instance
): (Vector3, { DroppingArmoredPod }, StreetEvacVignette)
	local serverMothership = Workspace:FindFirstChild("LeoCityAlienMothership")
	local mothershipPos = SKY_MOTHERSHIP_FALLBACK_POS
	local hasStreamedMothership = false
	if serverMothership then
		if serverMothership:IsA("BasePart") then
			mothershipPos = serverMothership.Position
			hasStreamedMothership = true
		elseif serverMothership:IsA("Model") and serverMothership:FindFirstChildWhichIsA("BasePart", true) ~= nil then
			mothershipPos = serverMothership:GetPivot().Position
			hasStreamedMothership = true
		end
	end

	if not hasStreamedMothership then
		local skyUfo = cloneMeshTemplate("UFO_AlienMothership")
		if skyUfo then
			skyUfo.Name = "TempSkyAlienMothership"
			skyUfo.Size = Vector3.new(118, 44, 118)
			skyUfo.CFrame = CFrame.new(mothershipPos)
			skyUfo.Parent = fxFolder
		else
			makeSimplePart(
				fxFolder,
				"TempSkyAlienMothership",
				Vector3.new(24, 118, 118),
				CFrame.new(mothershipPos) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(48, 56, 72),
				Enum.Material.Metal,
				0,
				Enum.PartType.Cylinder
			)
		end
		makeSimplePart(
			fxFolder,
			"TempSkyMothershipCore",
			Vector3.new(38, 12, 38),
			CFrame.new(mothershipPos - Vector3.new(0, 12, 0)),
			COL_ALIEN_GREEN,
			Enum.Material.Neon,
			0.15,
			Enum.PartType.Ball
		)
	end

	local groundY = resolveGrandAvenueGroundY(fxFolder)

	-- Primary 3D `Alien_ArmoredDropPod` 34 studs down Grand Avenue (`(0, groundY, -34)`) + 2 flanking background pods
	local dropSpecs = {
		{
			startPos = Vector3.new(-3, groundY + 104, -42),
			endPos = Vector3.new(0, groundY + 2.4, -34),
			delaySec = 0.0,
			size = Vector3.new(7.8, 11.4, 7.8),
			primary = true,
		},
		{
			startPos = Vector3.new(-22, groundY + 124, -58),
			endPos = Vector3.new(-16, groundY + 1.8, -50),
			delaySec = 0.25,
			size = Vector3.new(5.8, 8.6, 5.8),
			primary = false,
		},
		{
			startPos = Vector3.new(24, groundY + 132, -66),
			endPos = Vector3.new(17, groundY + 1.8, -58),
			delaySec = 0.48,
			size = Vector3.new(5.6, 8.4, 5.6),
			primary = false,
		},
	}
	local pods: { DroppingArmoredPod } = {}
	for i, spec in ipairs(dropSpecs) do
		local podPart = cloneMeshTemplate("Alien_ArmoredDropPod") or cloneMeshTemplate("Alien_EggPod")
		if podPart then
			podPart.Name = "CutsceneArmoredDropPod_" .. tostring(i)
			podPart.Size = spec.size
			podPart.Parent = fxFolder
		else
			podPart = makeSimplePart(
				fxFolder,
				"CutsceneArmoredDropPod_" .. tostring(i),
				spec.size,
				CFrame.new(spec.startPos),
				Color3.fromRGB(48, 52, 70),
				Enum.Material.Metal,
				0,
				Enum.PartType.Ball
			)
		end
		local resolvedPod = podPart :: BasePart
		resolvedPod.CFrame = CFrame.new(spec.startPos + Vector3.new(0, 60, 0))
		local glow = Instance.new("PointLight")
		glow.Color = if spec.primary then COL_BOSS_PURPLE else COL_ALIEN_GREEN
		glow.Range = 24
		glow.Brightness = 2.0
		glow.Shadows = false
		glow.Parent = resolvedPod

		local wake = makeSimplePart(
			fxFolder,
			"ArmoredPodDropTrail_" .. tostring(i),
			Vector3.new(30, 2.2, 2.2),
			CFrame.new(spec.startPos + Vector3.new(0, 75, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			if spec.primary then COL_BOSS_PURPLE else COL_ALIEN_GREEN,
			Enum.Material.Neon,
			1.0,
			Enum.PartType.Cylinder
		)

		table.insert(pods, {
			pod = resolvedPod,
			wake = wake,
			startPos = spec.startPos,
			endPos = spec.endPos,
			delaySec = spec.delaySec,
			isPrimary = spec.primary,
		})
	end

	-- Smoking 3D Alien_CrashPodCrater + shockwave rings + 4 Armored Pod Petals at 34 studs down-avenue `(0, groundY, -34)`
	local craterImpactPos = Vector3.new(0, groundY, -34)
	local craterPart = cloneMeshTemplate("Alien_CrashPodCrater")
	if craterPart then
		craterPart.Name = "CutsceneCrashPodCrater"
		craterPart.Size = Vector3.new(16.5, 2.4, 16.5)
		craterPart.CFrame = CFrame.new(0, -85, -34)
		craterPart.Parent = fxFolder
	else
		craterPart = makeSimplePart(
			fxFolder,
			"CutsceneCrashPodCrater",
			Vector3.new(1.4, 16.0, 16.0),
			CFrame.new(0, -85, -34) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(36, 40, 46),
			Enum.Material.Slate,
			0,
			Enum.PartType.Cylinder
		)
	end
	local resolvedCrater = craterPart :: BasePart

	local craterCoreGlow = makeSimplePart(
		fxFolder,
		"CutsceneCraterEmeraldCore",
		Vector3.new(0.45, 8.2, 8.2),
		CFrame.new(0, -85, -34) * CFrame.Angles(0, 0, math.rad(90)),
		COL_BOSS_PURPLE,
		Enum.Material.Neon,
		1.0,
		Enum.PartType.Cylinder
	)

	local shockwaveRing = makeSimplePart(
		fxFolder,
		"CutsceneCraterEmeraldShockRing",
		Vector3.new(0.55, 8.5, 8.5),
		CFrame.new(0, groundY + 0.25, -34) * CFrame.Angles(0, 0, math.rad(90)),
		COL_BOSS_PURPLE,
		Enum.Material.Neon,
		1.0,
		Enum.PartType.Cylinder
	)
	local secondaryRingL = makeSimplePart(
		fxFolder,
		"CutsceneSecondaryShockRingL",
		Vector3.new(0.4, 6.5, 6.5),
		CFrame.new(-16, groundY + 0.22, -50) * CFrame.Angles(0, 0, math.rad(90)),
		COL_ALIEN_GREEN,
		Enum.Material.Neon,
		1.0,
		Enum.PartType.Cylinder
	)
	local secondaryRingR = makeSimplePart(
		fxFolder,
		"CutsceneSecondaryShockRingR",
		Vector3.new(0.4, 6.5, 6.5),
		CFrame.new(17, groundY + 0.22, -58) * CFrame.Angles(0, 0, math.rad(90)),
		COL_ALIEN_GREEN,
		Enum.Material.Neon,
		1.0,
		Enum.PartType.Cylinder
	)

	local podPetals, podEmberEmitter = buildArmoredPodPetalsAndEmbers(fxFolder, craterImpactPos, 1.0, COL_BOSS_PURPLE)

	local smokeHost = makeSimplePart(
		fxFolder,
		"CutsceneCraterSmokeHost",
		Vector3.new(4.0, 0.3, 4.0),
		CFrame.new(0, groundY + 0.45, -34),
		Color3.fromRGB(36, 42, 52),
		Enum.Material.SmoothPlastic,
		1.0
	)
	local craterSmoke = Instance.new("ParticleEmitter")
	craterSmoke.Name = "CraterEmeraldSmokeEmitter"
	craterSmoke.Enabled = false
	craterSmoke.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(168, 112, 238)),
		ColorSequenceKeypoint.new(0.45, Color3.fromRGB(68, 64, 76)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(32, 36, 44)),
	})
	craterSmoke.LightEmission = 0.20
	craterSmoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.6),
		NumberSequenceKeypoint.new(0.5, 3.6),
		NumberSequenceKeypoint.new(1, 5.8),
	})
	craterSmoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.38),
		NumberSequenceKeypoint.new(0.6, 0.65),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	craterSmoke.Lifetime = NumberRange.new(1.2, 1.9)
	craterSmoke.Rate = 28
	craterSmoke.Speed = NumberRange.new(3.0, 6.2)
	craterSmoke.SpreadAngle = Vector2.new(32, 32)
	craterSmoke.EmissionDirection = Enum.NormalId.Top
	craterSmoke.Parent = smokeHost

	local shelterArc = makeSimplePart(
		fxFolder,
		"CutsceneSafeShelterPerimeterGlow",
		Vector3.new(0.32, 28.0, 28.0),
		CFrame.new(0, groundY + 0.14, 16.5) * CFrame.Angles(0, 0, math.rad(90)),
		COL_DEFEND_CYAN,
		Enum.Material.Neon,
		1.0,
		Enum.PartType.Cylinder
	)

	-- Atmospheric street-level cold misty avenue emitter
	local mistHost = makeSimplePart(
		fxFolder,
		"CutsceneMistyAvenueHost",
		Vector3.new(26, 0.4, 38),
		CFrame.new(0, groundY + 0.65, -28),
		Color3.fromRGB(142, 168, 196),
		Enum.Material.SmoothPlastic,
		1.0
	)
	local avenueMist = Instance.new("ParticleEmitter")
	avenueMist.Name = "CutsceneAvenueMistEmitter"
	avenueMist.Enabled = false
	avenueMist.Color = ColorSequence.new(Color3.fromRGB(174, 206, 232))
	avenueMist.LightEmission = 0.12
	avenueMist.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 3.8),
		NumberSequenceKeypoint.new(0.5, 6.2),
		NumberSequenceKeypoint.new(1, 8.4),
	})
	avenueMist.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.84),
		NumberSequenceKeypoint.new(0.5, 0.76),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	avenueMist.Lifetime = NumberRange.new(1.5, 2.4)
	avenueMist.Rate = 16
	avenueMist.Speed = NumberRange.new(0.9, 2.1)
	avenueMist.SpreadAngle = Vector2.new(35, 18)
	avenueMist.EmissionDirection = Enum.NormalId.Top
	avenueMist.Parent = mistHost

	-- Bald bearded Dad (warm-navy rolled-cuff sweater, clean arms) & golden-blonde Mom escorting Kid Leo & Blonde Little Sister
	-- together into HQ Safe House (`Z = -18 -> +24`) at brisk ~10 studs/sec!
	local evacDad = buildCutsceneEvacCitizen(
		fxFolder,
		"CutsceneEvacDad",
		"Dad",
		1.04,
		Color3.fromRGB(46, 68, 96),
		Color3.fromRGB(44, 52, 68),
		1.35,
		-19.2,
		23.4
	)
	local evacKid = buildCutsceneEvacCitizen(
		fxFolder,
		"CutsceneEvacKid",
		"KidLeo",
		0.78,
		Color3.fromRGB(236, 72, 64),
		Color3.fromRGB(54, 98, 172),
		2.90,
		-18.0,
		24.2
	)
	local evacSister = buildCutsceneEvacCitizen(
		fxFolder,
		"CutsceneEvacLittleGirl",
		"LittleGirl",
		0.70,
		Color3.fromRGB(244, 156, 182),
		Color3.fromRGB(244, 238, 232),
		4.45,
		-17.3,
		24.8
	)
	local evacMom = buildCutsceneEvacCitizen(
		fxFolder,
		"CutsceneEvacMom",
		"Mom",
		0.96,
		Color3.fromRGB(46, 184, 142),
		Color3.fromRGB(224, 214, 198),
		5.95,
		-16.6,
		25.4
	)

	-- Unfolding Alien Goliath (`AlienRig_GoliathBrute`) at `(0, groundY, -34)` with segmented tail & predator tracks!
	local monsterRig, monsterRoarTrack, monsterFadeParts, monsterStalkTrack, monsterLeapComboTrack, monsterTailMotor, monsterTailOrigC0 =
		buildCutsceneUnfoldingGoliath(fxFolder, false)

	-- Optional side vehicle / sandbags at HQ Plaza (kept well clear of the player's `(0, 4.85, 20)` first-person camera lane!)
	local heroCarPos = Vector3.new(7.4, groundY + 1.9, 14.8)
	local heroShowcaseFadeParts: { [BasePart]: number } = {}
	do
		local hasNearbyPlayerCar = false
		for _, veh in ipairs(CollectionService:GetTagged("Vehicle")) do
			if veh:IsA("Model") and veh:GetAttribute("OwnerUserId") == localPlayer.UserId then
				local p = veh:GetPivot().Position
				if (Vector3.new(p.X, 0, p.Z) - Vector3.new(0, 0, 18)).Magnitude <= 28 then
					heroCarPos = p
					hasNearbyPlayerCar = true
					break
				end
			end
		end

		if not hasNearbyPlayerCar then
			local heroChassisCF = CFrame.lookAt(
				Vector3.new(7.8, groundY + 1.65, 14.2),
				Vector3.new(3.2, groundY + 1.65, -26.0)
			)
			local carMesh = cloneMeshTemplate("CarBody_CyberHoverInterceptor")
				or cloneMeshTemplate("CarBody_ArmoredSUV")
				or cloneMeshTemplate("CarBody_SportsCoupe")
			local carBodyPart: BasePart
			if carMesh then
				carMesh.Name = "CutsceneHeroDefenderCar"
				carMesh.Size = Vector3.new(6.4, 3.1, 12.4)
				carMesh.Color = Color3.fromRGB(28, 38, 54)
				carMesh.Material = Enum.Material.Metal
				carMesh.CFrame = heroChassisCF
				carMesh.Parent = fxFolder
				carBodyPart = carMesh
			else
				carBodyPart = makeSimplePart(
					fxFolder,
					"CutsceneHeroDefenderCar",
					Vector3.new(6.2, 2.4, 12.0),
					heroChassisCF,
					Color3.fromRGB(28, 38, 54),
					Enum.Material.Metal,
					0
				)
			end
			heroShowcaseFadeParts[carBodyPart] = 0
		end
	end

	local vignette: StreetEvacVignette = {
		groundY = groundY,
		craterPart = resolvedCrater,
		craterCoreGlow = craterCoreGlow,
		shockwaveRing = shockwaveRing,
		secondaryRingL = secondaryRingL,
		secondaryRingR = secondaryRingR,
		podPetals = podPetals,
		craterSmokeEmitter = craterSmoke,
		podEmberEmitter = podEmberEmitter,
		avenueMistEmitter = avenueMist,
		shelterPerimeterArc = shelterArc,
		evacCitizens = { evacDad, evacKid, evacSister, evacMom },
		monsterModel = monsterRig,
		monsterRoarTrack = monsterRoarTrack,
		monsterStalkTrack = monsterStalkTrack,
		monsterLeapComboTrack = monsterLeapComboTrack,
		monsterTailMotor = monsterTailMotor,
		monsterTailOrigC0 = monsterTailOrigC0,
		monsterFadeParts = monsterFadeParts,
		heroCarPos = heroCarPos,
		heroShowcaseFadeParts = heroShowcaseFadeParts,
		stalkTriggered = false,
		roarTriggered = false,
		leapTriggered = false,
		petalsBlown = false,
	}

	return mothershipPos, pods, vignette
end

local function findPlayerLiveVehicleRoot(): (BasePart?, Model?)
	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local seat = hum and hum.SeatPart
	if seat and seat:IsA("BasePart") then
		local vehModel = seat:FindFirstAncestorOfClass("Model")
		if vehModel then
			return (vehModel.PrimaryPart or seat), vehModel
		end
		return seat, nil
	end
	for _, veh in ipairs(CollectionService:GetTagged("Vehicle")) do
		if veh:IsA("Model") and veh:GetAttribute("OwnerUserId") == localPlayer.UserId then
			local prim = veh.PrimaryPart or veh:FindFirstChildWhichIsA("BasePart")
			if prim then
				return prim, veh
			end
		end
	end
	local vehiclesFolder = Workspace:FindFirstChild("Vehicles")
	if vehiclesFolder then
		for _, child in ipairs(vehiclesFolder:GetChildren()) do
			if child:IsA("Model") and child:GetAttribute("OwnerUserId") == localPlayer.UserId then
				local prim = child.PrimaryPart or child:FindFirstChildWhichIsA("BasePart")
				if prim then
					return prim, child
				end
			end
		end
	end
	return nil, nil
end

-- Computes the exact live chase camera CFrame & FOV matching CameraAndFXController 1-to-1 (0.00-stud pop!)
local function computeLivePlayerChaseCameraState(): (Vector3, Vector3, number)
	local char = localPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local seated = (hum ~= nil and (hum.Sit or hum.SeatPart ~= nil))
		or (localPlayer:GetAttribute("IsDriving") == true)
		or (localPlayer:GetAttribute("InVehicle") == true)

	local vehRoot, vehModel = findPlayerLiveVehicleRoot()
	if seated and vehRoot then
		local camMode = tostring(localPlayer:GetAttribute("WODCameraMode") or "Chase")
		if camMode == "Hood" then
			local roofTopY = if vehModel then tonumber(vehModel:GetAttribute("RoofTopY")) else nil
			local hoodTopY = if vehModel then tonumber(vehModel:GetAttribute("HoodTopY")) else nil
			local mountY = if hoodTopY
				then (hoodTopY + 1.15)
				elseif roofTopY then (roofTopY - 0.35)
				else (vehRoot.Size.Y * 0.5 + 1.8)
			local look = vehRoot.CFrame.LookVector
			local up = vehRoot.CFrame.UpVector
			local eye = (vehRoot.CFrame * CFrame.new(0, mountY, -vehRoot.Size.Z * 0.08)).Position
			return eye, (eye + look * 18 - up * 1.1), 72
		end

		local rawLook = vehRoot.CFrame.LookVector
		local flatLook = Vector3.new(rawLook.X, 0, rawLook.Z)
		flatLook = if flatLook.Magnitude > 0.01 then flatLook.Unit else Vector3.new(0, 0, -1)

		local carPitchRad = math.asin(math.clamp(rawLook.Y, -0.68, 0.68)) * 0.55
		local totalYaw = math.atan2(-flatLook.X, -flatLook.Z)
		local backDist = if camMode == "Wide" then 26.5 else 20.0
		local upHeight = if camMode == "Wide" then 12.0 else 9.3
		local baseElevRad = math.clamp(math.atan2(upHeight - 1.5, backDist) - carPitchRad, math.rad(7), math.rad(52))

		local planarDist = math.cos(baseElevRad) * backDist
		local vertHeight = 1.5 + math.sin(baseElevRad) * backDist
		local camPos = vehRoot.Position + Vector3.new(math.sin(totalYaw) * planarDist, vertHeight, math.cos(totalYaw) * planarDist)

		local minBack = if camMode == "Wide" then 23.0 else 18.5
		local rel = camPos - vehRoot.Position
		local horiz = Vector3.new(rel.X, 0, rel.Z)
		if horiz.Magnitude < minBack then
			local pushDir = if horiz.Magnitude > 0.1 then horiz.Unit else -flatLook
			horiz = pushDir * minBack
		end
		local minY = vehRoot.Position.Y + 4.5
		camPos = Vector3.new(vehRoot.Position.X + horiz.X, math.max(camPos.Y, minY), vehRoot.Position.Z + horiz.Z)

		local aimForward = Vector3.new(-math.sin(totalYaw), math.sin(carPitchRad) * 0.8, -math.cos(totalYaw))
		local lookTarget = vehRoot.Position + aimForward * 9.5 + Vector3.new(0, 1.6, 0)
		local fov = if camMode == "Wide" then 78 else 70
		return camPos, lookTarget, fov
	end

	-- If player's Turret Car exists in HQ even before seated attribute flips, or player is on foot:
	local anchorPart: BasePart? = hrp or vehRoot
	if anchorPart then
		local rawLook = anchorPart.CFrame.LookVector
		local flatLook = horizontalUnit(rawLook, Vector3.new(0, 0, -1))
		local camPos = anchorPart.Position - flatLook * 12.5 + Vector3.new(0, 4.4, 0)
		local lookTarget = anchorPart.Position + Vector3.new(0, 1.6, 0)
		return camPos, lookTarget, 70
	end

	return Vector3.new(0, 13.5, 38.0), Vector3.new(0, 4.2, 10.0), 70
end

--------------------------------------------------------------------------------
-- 6. CUTSCENE LIFECYCLE, CLEANUP & GUARANTEED WALL-CLOCK CAMERA RESTORE
--------------------------------------------------------------------------------
local function isSeatedInVehicle(): boolean
	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return (hum ~= nil and (hum.Sit or hum.SeatPart ~= nil))
		or (localPlayer:GetAttribute("IsDriving") == true)
		or (localPlayer:GetAttribute("InVehicle") == true)
end

-- Computes clean camera handoff state for Opening Movie (supports BOTH Orbital Command Atrium Lobby & Ground HQ!)
local function computeOpeningFirstPersonHandoffState(): (Vector3, Vector3, number)
	local char = localPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local seated = (hum ~= nil and (hum.Sit or hum.SeatPart ~= nil))
		or (localPlayer:GetAttribute("IsDriving") == true)
		or (localPlayer:GetAttribute("InVehicle") == true)
	if seated then
		return computeLivePlayerChaseCameraState()
	end

	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if localPlayer:GetAttribute("InCommandLobby") == true or (hrp ~= nil and hrp.Position.Y > 240.0) then
		local lobbyX = if hrp and hrp.Position.Y > 240.0 then hrp.Position.X else 0.0
		local lobbyY = if hrp and hrp.Position.Y > 240.0 then hrp.Position.Y else 323.55
		local lobbyZ = if hrp and hrp.Position.Y > 240.0 then hrp.Position.Z else 480.0
		local onFootMode = tostring(localPlayer:GetAttribute("OnFootCameraMode") or "FirstPerson")
		if onFootMode == "ThirdPerson" then
			return Vector3.new(lobbyX, lobbyY + 4.0, lobbyZ + 10.5), Vector3.new(lobbyX, lobbyY + 1.4, 380.5), 70
		end
		return Vector3.new(lobbyX, lobbyY + 1.5, lobbyZ), Vector3.new(lobbyX, lobbyY + 1.3, 380.5), 70
	end

	local eyePos = HQ_FIRST_PERSON_EYE_POS
	if hrp then
		local flatDelta = Vector3.new(hrp.Position.X, 0, hrp.Position.Z - 14.0)
		if flatDelta.Magnitude <= 26.0 then
			local head = char and char:FindFirstChild("Head") :: BasePart?
			local eyeY = if head and math.abs(head.Position.Y - 4.85) <= 0.85
				then head.Position.Y
				else math.clamp(hrp.Position.Y + 1.5, 4.4, 5.4)
			local onFootMode = tostring(localPlayer:GetAttribute("OnFootCameraMode") or "FirstPerson")
			if onFootMode == "ThirdPerson" then
				return Vector3.new(hrp.Position.X, hrp.Position.Y + 3.2, hrp.Position.Z + 8.5),
					Vector3.new(hrp.Position.X * 0.4, 3.6, -45.0),
					70
			end
			eyePos = Vector3.new(hrp.Position.X, eyeY, hrp.Position.Z)
		end
	end
	return eyePos, HQ_FIRST_PERSON_LOOK_POS, 70
end

local function cleanupCutscene(wasSkipped: boolean?)
	local wasOpening = (cutsceneKind == "OPENING")
	local wasFrontlineArrival = (cutsceneKind == "FRONTLINE_ARRIVAL")
	local lastVeilAlpha = 1.0 - cinemaCrossfadeVeil.BackgroundTransparency
	local fpEyePos, fpLookPos, fpFov = HQ_FIRST_PERSON_EYE_POS, HQ_FIRST_PERSON_LOOK_POS, 70
	if wasOpening or wasFrontlineArrival then
		fpEyePos, fpLookPos, fpFov = computeOpeningFirstPersonHandoffState()
	end

	pcall(function()
		RunService:UnbindFromRenderStep(CUTSCENE_BIND_NAME)
	end)

	cutsceneActive = false
	cutsceneKind = "NONE"
	activeSkipLabelMode = "INTRO"
	cutsceneRunToken += 1
	activeCaptionKey = ""

	stopAllCutsceneSounds()
	destroyCinemaRackFocusDOF()
	restorePreparedStage()

	cinemaCrossfadeVeil.BackgroundTransparency = 1
	captionStroke.Thickness = 1.4
	skipIntroBtn.Visible = true
	cutsceneLayer.Visible = false

	localPlayer:SetAttribute("StoryCutscenePlaying", false)
	localPlayer:SetAttribute("WODIntroCamActive", false)
	if localPlayer:GetAttribute("TriggerStoryCutscene") == true then
		localPlayer:SetAttribute("TriggerStoryCutscene", false)
	end

	local cam = Workspace.CurrentCamera
	if cam and localPlayer:GetAttribute("HomeMenuActive") ~= true then
		if wasOpening or wasFrontlineArrival then
			-- Keep screen 100% bright on Opening & Frontline Arrival handoff (NEVER darken screen as gameplay starts!)
			postFadeToken += 1
			postCutsceneFadeVeil.Visible = false
			postCutsceneFadeVeil.BackgroundTransparency = 1
			cinemaCrossfadeVeil.BackgroundTransparency = 1
		else
			local dissolveAlpha = if wasSkipped then 0.32 else math.min(0.45, lastVeilAlpha)
			local dissolveDur = if wasSkipped then 0.14 else 0.22
			triggerPostCutsceneDissolve(dissolveAlpha, dissolveDur)
		end

		if not isSeatedInVehicle() then
			if wasOpening or wasFrontlineArrival then
				cam.FieldOfView = fpFov
				cam.CFrame = CFrame.lookAt(fpEyePos, fpLookPos)
			end
			cam.CameraType = Enum.CameraType.Custom
			local char = localPlayer.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hum then
				cam.CameraSubject = hum
			end
			if wasOpening or wasFrontlineArrival then
				cam.CFrame = CFrame.lookAt(fpEyePos, fpLookPos)
			end
		end

		if wasOpening or wasFrontlineArrival then
			pendingPostCutsceneRadio = nil
		elseif pendingPostCutsceneRadio ~= nil then
			local queued = pendingPostCutsceneRadio
			pendingPostCutsceneRadio = nil
			if (os.clock() - queued.queuedAt) <= 32.0 then
				task.defer(function()
					showTacticalRadioTransmission(
						queued.speaker,
						queued.message,
						queued.accentMode,
						false,
						queued.durationSec
					)
				end)
			end
		end
	end
end
cleanupCutsceneRef = cleanupCutscene

local INTRO_CINEMA_VERSION = 17

local function recordWave17IntroCinemaSeen()
	local curVer = tonumber(localPlayer:GetAttribute("IntroCinemaSeenVersion")) or 0
	if curVer < INTRO_CINEMA_VERSION then
		localPlayer:SetAttribute("IntroCinemaSeenVersion", INTRO_CINEMA_VERSION)
	end
	if localPlayer:GetAttribute("HasSeenOpeningStory") ~= true then
		localPlayer:SetAttribute("HasSeenOpeningStory", true)
	end
	if Remotes and type(Remotes.GetEvent) == "function" then
		pcall(function()
			Remotes.GetEvent("MarkIntroCinemaSeen"):FireServer(INTRO_CINEMA_VERSION)
		end)
	else
		local remFolder = ReplicatedStorage:FindFirstChild("Remotes")
		local markEv = remFolder and remFolder:FindFirstChild("MarkIntroCinemaSeen")
		if markEv and markEv:IsA("RemoteEvent") then
			pcall(function()
				markEv:FireServer(INTRO_CINEMA_VERSION)
			end)
		end
	end
end

local function skipStoryCutscene()
	if not cutsceneActive then
		return
	end
	if cutsceneKind == "OPENING" then
		recordWave17IntroCinemaSeen()
	end
	cleanupCutscene(true)
end

skipIntroBtn.Activated:Connect(function()
	skipStoryCutscene()
end)
skipIntroBtn.MouseButton1Click:Connect(function()
	skipStoryCutscene()
end)

--------------------------------------------------------------------------------
-- 7. BRIGHT, BRISK, FLUID 3-SHOT OPENING STORY FILM (`12.5s` + `13.5s` FAILSAFE)
--    Shot 1 (`0.0s - 4.2s`): Bright Family Lunch & Live `2.0s` TV Breaking News
--    Shot 2 (`4.2s - 8.2s`): Mothership & Scout Saucers Outside Panoramic Window;
--                            Dad & Mom Stand Smoothly (`LeftHip/RightHip/LeftKnee/RightKnee`
--                            `90 deg -> 0 deg` + `0.85`-stud Chair Slide-Back) & Shield Kids!
--    Shot 3 (`8.2s - 12.5s`): Family Runs Into HQ Safe House (`Z = -18 -> +24`) as
--                             `Alien_ArmoredDropPod` Slams Into `(0, gY, -34)` & Alien Roars;
--                             `11.3s -> 12.5s` Seamless `CFrame:Lerp` + `FOV` Gameplay Handoff!
--------------------------------------------------------------------------------
do
local OPENING_TOTAL_DURATION = 12.5
local OPENING_FAILSAFE_DURATION = 13.5

local function computeBrightOpeningWhipAlpha(elapsed: number): number
	-- Zero blackouts! Tiny soft 0.16s open (max 0.18 alpha) and subtle 0.16s 0.24-alpha whip at 8.2s apartment->street cut!
	if elapsed < 0.16 then
		return (1.0 - smoothStep(elapsed / 0.16)) * 0.18
	end
	local deltaStreetCut = math.abs(elapsed - 8.20)
	if deltaStreetCut < 0.08 then
		return (1.0 - smoothStep(deltaStreetCut / 0.08)) * 0.24
	end
	return 0.0
end

local function poseActorMotor(m: Motor6D?, origC0: CFrame, rotOffset: CFrame)
	if m and m.Parent then
		m.C0 = origC0 * rotOffset
		m.Transform = CFrame.identity
	end
end

startOpeningFamilyStoryMovie = function()
	if localPlayer:GetAttribute("HomeMenuActive") == true then
		return
	end
	if localPlayer:GetAttribute("TriggerStoryCutscene") == true then
		localPlayer:SetAttribute("TriggerStoryCutscene", false)
	end
	recordWave17IntroCinemaSeen()

	pcall(function()
		RunService:UnbindFromRenderStep(CUTSCENE_BIND_NAME)
	end)

	hideEmotePillImmediate()
	hideTacticalRadioImmediate()
	stopAllCutsceneSounds()

	local stage = prepareOpeningStoryStage()
	local fxFolder = tempCutsceneFolder :: Folder
	local _, droppingPods, streetDrama = prepareSkyMothershipPodsAndStreetDrama(fxFolder)

	cutsceneRunToken += 1
	local myRunToken = cutsceneRunToken
	cutsceneActive = true
	cutsceneKind = "OPENING"
	cutsceneStartedAt = os.clock()

	localPlayer:SetAttribute("StoryCutscenePlaying", true)
	localPlayer:SetAttribute("WODIntroCamActive", true)

	-- Derive natural room orientation vectors from the actual 3D dining table and mullioned panoramic window
	local toWindow = horizontalUnit(stage.ufoRestPivot.Position - stage.tablePos, Vector3.new(0, 0, -1))
	local roomBack = -toWindow
	local roomRight = Vector3.new(-toWindow.Z, 0, toWindow.X)

	local dadBasePos = stage.tablePos + roomRight * 2.85
	local momBasePos = stage.tablePos - roomRight * 3.10
	local leoBasePos = stage.tablePos - roomRight * 1.02 + toWindow * 2.54
	local sisterBasePos = stage.tablePos + roomRight * 1.06 + toWindow * 2.50
	for _, actor in ipairs(stage.actors) do
		if actor.role == "Leo" then
			leoBasePos = actor.origPivot.Position
		elseif actor.role == "Sister" then
			sisterBasePos = actor.origPivot.Position
		elseif actor.role == "Dad" then
			dadBasePos = actor.origPivot.Position
		elseif actor.role == "Mom" then
			momBasePos = actor.origPivot.Position
		end
	end

	-- Colossal 3D Alien Mothership + Cyan-Emerald Mother-Beam + 2 Flanking Scout Saucers outside the panoramic window for Shot 2!
	local windowVistaMothershipPos = stage.tablePos + toWindow * 62.0 + roomRight * 1.5 + Vector3.new(0, 15.5, 0)
	local vistaMothershipPart: BasePart? = nil
	local vistaMothershipCorePart: BasePart? = nil
	local vistaMothershipBeamPart: BasePart? = nil
	type WindowScoutSaucer = {
		hull: BasePart,
		beam: BasePart,
		restOffset: Vector3,
		phase: number,
	}
	local windowScoutSaucers: { WindowScoutSaucer } = {}
	do
		local vistaMothership = cloneMeshTemplate("UFO_AlienMothership")
		if vistaMothership then
			vistaMothership.Name = "CutsceneWindowSkylineMothership"
			vistaMothership.Size = Vector3.new(46, 16, 46)
			vistaMothership.Transparency = 1
			vistaMothership.CFrame = CFrame.lookAt(windowVistaMothershipPos + Vector3.new(0, 26.0, 0), stage.tablePos + Vector3.new(0, 5.0, 0))
			vistaMothership.Parent = fxFolder
			vistaMothershipPart = vistaMothership
		else
			vistaMothershipPart = makeSimplePart(
				fxFolder,
				"CutsceneWindowSkylineMothership",
				Vector3.new(9.0, 44, 44),
				CFrame.new(windowVistaMothershipPos + Vector3.new(0, 26.0, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(46, 56, 74),
				Enum.Material.Metal,
				1,
				Enum.PartType.Cylinder
			)
		end
		vistaMothershipCorePart = makeSimplePart(
			fxFolder,
			"CutsceneWindowSkylineMothershipCore",
			Vector3.new(14, 4.8, 14),
			CFrame.new(windowVistaMothershipPos + Vector3.new(0, 21.8, 0)),
			Color3.fromRGB(64, 252, 188),
			Enum.Material.Neon,
			1,
			Enum.PartType.Ball
		)
		vistaMothershipBeamPart = makeSimplePart(
			fxFolder,
			"CutsceneWindowSkylineMothershipBeam",
			Vector3.new(38, 8.5, 8.5),
			CFrame.new(windowVistaMothershipPos - Vector3.new(0, 18.0, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(64, 244, 206),
			Enum.Material.Neon,
			1,
			Enum.PartType.Cylinder
		)

		for sIdx, sSpec in ipairs({
			{ side = -11.5, depth = 38.0, yOff = 10.2, ph = 0.4 },
			{ side = 12.2, depth = 41.0, yOff = 11.4, ph = 2.1 },
		}) do
			local saucerRest = stage.tablePos + toWindow * sSpec.depth + roomRight * sSpec.side + Vector3.new(0, sSpec.yOff, 0)
			local saucerHull = cloneMeshTemplate("UFO_ScoutSaucer") or cloneMeshTemplate("UFO_TacticalGunship")
			local hullPart: BasePart
			if saucerHull then
				saucerHull.Name = "CutsceneWindowScoutSaucer_" .. tostring(sIdx)
				saucerHull.Size = Vector3.new(10.8, 4.2, 10.8)
				saucerHull.Transparency = 1
				saucerHull.CFrame = CFrame.new(saucerRest + Vector3.new(0, 22, 0))
				saucerHull.Parent = fxFolder
				hullPart = saucerHull
			else
				hullPart = makeSimplePart(
					fxFolder,
					"CutsceneWindowScoutSaucer_" .. tostring(sIdx),
					Vector3.new(2.8, 10.8, 10.8),
					CFrame.new(saucerRest + Vector3.new(0, 22, 0)) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(58, 70, 88),
					Enum.Material.Metal,
					1,
					Enum.PartType.Cylinder
				)
			end
			local saucerBeam = makeSimplePart(
				fxFolder,
				"CutsceneWindowScoutBeam_" .. tostring(sIdx),
				Vector3.new(22, 2.8, 2.8),
				CFrame.new(saucerRest) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(58, 248, 192),
				Enum.Material.Neon,
				1,
				Enum.PartType.Cylinder
			)
			table.insert(windowScoutSaucers, {
				hull = hullPart,
				beam = saucerBeam,
				restOffset = saucerRest,
				phase = sSpec.ph,
			})
		end
	end

	-- Shot 1 (`0.0s - 4.2s` -- Bright Family Lunch & Live TV Breaking News):
	-- Completely inside the room (`7.3..8.1` studs from table, >6 studs inside walls!) framing ALL 4 family members + TV + window!
	local shot1CamSpline = {
		stage.tablePos + roomBack * 8.1 - roomRight * 2.4 + Vector3.new(0, 2.20, 0),
		stage.tablePos + roomBack * 7.9 - roomRight * 1.8 + Vector3.new(0, 2.14, 0),
		stage.tablePos + roomBack * 7.6 - roomRight * 1.0 + Vector3.new(0, 2.08, 0),
		stage.tablePos + roomBack * 7.3 - roomRight * 0.5 + Vector3.new(0, 2.04, 0),
	}
	local shot1LookSpline = {
		stage.tablePos + roomRight * 1.0 + toWindow * 1.3 + Vector3.new(0, 1.18, 0),
		stage.tablePos + roomRight * 1.5 + toWindow * 1.4 + Vector3.new(0, 1.22, 0),
		stage.tablePos + roomRight * 3.0 + toWindow * 1.8 + Vector3.new(0, 1.38, 0),
		stage.tablePos + roomRight * 3.3 + toWindow * 2.0 + Vector3.new(0, 1.44, 0),
	}

	-- Shot 2 (`4.2s - 8.2s` -- Colossal Alien Mothership & Scout Saucers Outside Panoramic Window; Dad & Mom Stand & Shield Kids):
	local shot2CamSpline = {
		stage.tablePos + roomBack * 8.3 + roomRight * 3.4 + Vector3.new(0, 2.25, 0),
		stage.tablePos + roomBack * 8.0 + roomRight * 1.2 + Vector3.new(0, 2.18, 0),
		stage.tablePos + roomBack * 7.6 - roomRight * 1.2 + Vector3.new(0, 2.10, 0),
		stage.tablePos + roomBack * 7.2 - roomRight * 2.6 + Vector3.new(0, 2.02, 0),
	}
	local shot2LookSpline = {
		stage.tablePos + toWindow * 4.4 - roomRight * 0.3 + Vector3.new(0, 2.38, 0),
		stage.tablePos + toWindow * 4.8 - roomRight * 0.1 + Vector3.new(0, 2.28, 0),
		stage.tablePos + toWindow * 3.8 + roomRight * 0.2 + Vector3.new(0, 2.04, 0),
		stage.tablePos + toWindow * 3.2 + roomRight * 0.4 + Vector3.new(0, 1.88, 0),
	}

	-- Shot 3 (`8.2s - 12.5s` -- Street-Level Family Runs Into HQ Safe House & Drop-Pod Lands at `(0, gY, -34)` + `11.3..12.5s` Handoff):
	local gY = streetDrama.groundY
	local shot3CamSpline = {
		Vector3.new(-5.6, gY + 4.35, -2.5),
		Vector3.new(-4.6, gY + 4.45, 5.5),
		Vector3.new(-3.0, gY + 4.55, 13.0),
		Vector3.new(-1.0, gY + 4.65, 17.8),
	}
	local shot3LookSpline = {
		Vector3.new(2.2, gY + 3.15, -25.0),
		Vector3.new(1.5, gY + 3.55, -31.5),
		Vector3.new(0.8, gY + 3.70, -33.5),
		Vector3.new(0.2, gY + 3.60, -35.0),
	}

	local startClock = os.clock()
	local lastFrameClock = startClock
	local holdSkipDuration = 0.0

	local tvStaticTriggered = false
	local tvBroadcastTriggered = false
	local shot2Triggered = false
	local shot3Triggered = false
	local shot3CraterSlammed = false
	local lastRackSceneIdx = 0

	local warmDaylightIndoor = Color3.fromRGB(255, 234, 202)

	activeSkipLabelMode = "INTRO"
	skipBtnLabel.Text = resolveSkipButtonPrompt()
	skipIntroBtn.Visible = false
	task.delay(0.05, function()
		if cutsceneActive and cutsceneRunToken == myRunToken then
			skipIntroBtn.Visible = true
		end
	end)

	-- Start immediately bright (NEVER start with BackgroundTransparency = 0 solid black screen!)
	cinemaCrossfadeVeil.BackgroundTransparency = 1
	postFadeToken += 1
	postCutsceneFadeVeil.Visible = false
	postCutsceneFadeVeil.BackgroundTransparency = 1

	setCinemaCaption(
		"LUNCH",
		"SUNDAY LUNCH IN LEO'S CITY...",
		COL_AMBER_PRIMARY,
		COL_TEXT_WHITE,
		390,
		"LEO'S HOME  |  SUNNY FAMILY LUNCH",
		"Dad, Mom, Leo, and his little sister share lunch before an urgent broadcast breaks in!"
	)
	cutsceneLayer.Visible = true
	playPeacefulLunchChime()

	local evacGroundRayParams = RaycastParams.new()
	evacGroundRayParams.FilterType = Enum.RaycastFilterType.Exclude
	local evacRayExcludes: { Instance } = { fxFolder }
	if localPlayer.Character then
		table.insert(evacRayExcludes, localPlayer.Character)
	end
	evacGroundRayParams.FilterDescendantsInstances = evacRayExcludes
	evacGroundRayParams.IgnoreWater = true
	pcall(function()
		evacGroundRayParams.RespectCanCollide = true
	end)

	-- Guaranteed wall-clock `13.5s` failsafe unbind (even if Studio window is minimized!)
	task.delay(OPENING_FAILSAFE_DURATION, function()
		if cutsceneActive and cutsceneRunToken == myRunToken then
			cleanupCutscene(false)
		end
	end)

	local function applyHeavyPendulumSway(rumbleAge: number, maxDegZ: number, maxDegX: number, rampSec: number)
		if #stage.pendantSwingItems == 0 then
			return
		end
		local ramp = smoothStep(math.clamp(rumbleAge / math.max(0.2, rampSec), 0, 1))
		local swingZ = math.sin(rumbleAge * 3.2) * math.rad(maxDegZ) * ramp
		local swingX = math.cos(rumbleAge * 2.4) * math.rad(maxDegX) * ramp
		local hinge = stage.pendantHingePos
		local swingCF = CFrame.new(hinge) * CFrame.Angles(swingX, 0, swingZ) * CFrame.new(-hinge)
		for _, savedPendant in ipairs(stage.pendantSwingItems) do
			if savedPendant.inst and savedPendant.inst.Parent then
				pivotInstance(savedPendant.inst, swingCF * savedPendant.origCF)
			end
		end
	end

	local function stepOpeningMovie()
		if not cutsceneActive or cutsceneRunToken ~= myRunToken then
			pcall(function()
				RunService:UnbindFromRenderStep(CUTSCENE_BIND_NAME)
			end)
			return
		end

		local now = os.clock()
		local dt = math.clamp(now - lastFrameClock, 0, 0.1)
		lastFrameClock = now
		local elapsed = now - startClock

		if elapsed >= 0.05 and not skipIntroBtn.Visible then
			skipIntroBtn.Visible = true
		end

		-- Skippable via holding W / Up / Space for 0.6s (in addition to 1-click SKIP >> or instant Space/Enter/Esc/ButtonA/ButtonB press!)
		local skipKeyHeld = (not UserInputService:GetFocusedTextBox())
			and (
				UserInputService:IsKeyDown(Enum.KeyCode.W)
				or UserInputService:IsKeyDown(Enum.KeyCode.Up)
				or UserInputService:IsKeyDown(Enum.KeyCode.Space)
			)
		if skipKeyHeld then
			holdSkipDuration += dt
		else
			holdSkipDuration = 0.0
		end
		if holdSkipDuration >= 0.60 then
			skipStoryCutscene()
			return
		end

		if elapsed >= OPENING_TOTAL_DURATION then
			cleanupCutscene(false)
			return
		end

		local veilAlpha = computeBrightOpeningWhipAlpha(elapsed)
		cinemaCrossfadeVeil.BackgroundTransparency = 1.0 - veilAlpha

		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		cam.CameraType = Enum.CameraType.Scriptable

		-- Exterior Mothership & 2 Flanking Scout Saucers descend outside the panoramic window during Shot 2 (`4.0s - 8.2s`)!
		if vistaMothershipPart and vistaMothershipPart.Parent then
			if elapsed < 3.95 or elapsed >= 8.25 then
				vistaMothershipPart.Transparency = 1
				if vistaMothershipCorePart and vistaMothershipCorePart.Parent then
					vistaMothershipCorePart.Transparency = 1
				end
				if vistaMothershipBeamPart and vistaMothershipBeamPart.Parent then
					vistaMothershipBeamPart.Transparency = 1
				end
				for _, sc in ipairs(windowScoutSaucers) do
					if sc.hull.Parent then
						sc.hull.Transparency = 1
					end
					if sc.beam.Parent then
						sc.beam.Transparency = 1
					end
				end
			else
				local descU = smoothStep(math.clamp((elapsed - 3.95) / 1.45, 0, 1))
				local hoverBob = math.sin(elapsed * 1.6) * 0.45
				local curVistaPos = windowVistaMothershipPos + Vector3.new(0, (1.0 - descU) * 20.0 + hoverBob, 0)
				vistaMothershipPart.Transparency = (1.0 - descU) * 0.72
				if vistaMothershipPart:IsA("Part") and vistaMothershipPart.Shape == Enum.PartType.Cylinder then
					vistaMothershipPart.CFrame = CFrame.new(curVistaPos) * CFrame.Angles(0, elapsed * 0.28, math.rad(90))
				else
					vistaMothershipPart.CFrame = CFrame.lookAt(curVistaPos, stage.tablePos + Vector3.new(0, 5.0, 0))
						* CFrame.Angles(0, elapsed * 0.22, 0)
				end
				if vistaMothershipCorePart and vistaMothershipCorePart.Parent then
					vistaMothershipCorePart.Transparency = 0.08 + (1.0 - descU) * 0.85
					vistaMothershipCorePart.CFrame = CFrame.new(curVistaPos - Vector3.new(0, 4.2, 0))
				end
				if vistaMothershipBeamPart and vistaMothershipBeamPart.Parent then
					local beamPulse = 0.5 + 0.5 * math.sin(elapsed * 4.2)
					vistaMothershipBeamPart.Transparency = 1.0 - descU * (0.44 + beamPulse * 0.10)
					vistaMothershipBeamPart.CFrame = CFrame.new(curVistaPos - Vector3.new(0, 21.0, 0))
						* CFrame.Angles(0, 0, math.rad(90))
				end
				for idx, sc in ipairs(windowScoutSaucers) do
					local scU = smoothStep(math.clamp((elapsed - (4.10 + (idx - 1) * 0.20)) / 1.25, 0, 1))
					local lateralDrift = roomRight * (math.sin(elapsed * 1.35 + sc.phase) * 3.2)
					local scPos = sc.restOffset + lateralDrift + Vector3.new(0, (1.0 - scU) * 16.0 + math.cos(elapsed * 2.2 + sc.phase) * 0.35, 0)
					local bankAng = math.cos(elapsed * 1.35 + sc.phase) * math.rad(8.0)
					if sc.hull.Parent then
						sc.hull.Transparency = (1.0 - scU) * 0.85
						if sc.hull:IsA("Part") and sc.hull.Shape == Enum.PartType.Cylinder then
							sc.hull.CFrame = CFrame.new(scPos) * CFrame.Angles(bankAng, 0, math.rad(90))
						else
							sc.hull.CFrame = CFrame.lookAt(scPos, stage.tablePos + Vector3.new(0, 3.0, 0))
								* CFrame.Angles(0, 0, bankAng)
						end
					end
					if sc.beam.Parent then
						sc.beam.Transparency = 1.0 - scU * 0.42
						sc.beam.CFrame = CFrame.new(scPos - Vector3.new(0, 11.5, 0) + lateralDrift * 0.15)
							* CFrame.Angles(0, 0, math.rad(90))
					end
				end
			end
		end

		if elapsed < 4.2 then
			--------------------------------------------------------------------
			-- SHOT 1 (`0.0s - 4.2s` -- Bright Family Lunch & `2.0s` Live TV Breaking News)
			--------------------------------------------------------------------
			pivotInstance(stage.ufoInst, stage.ufoRestPivot + Vector3.new(0, 44, 0))
			stage.tractorBeamPart.Transparency = 1
			stage.tractorBeamSheathPart.Transparency = 1
			stage.windowBlueVioletLight.Brightness = 0
			stage.stormLightningSheet.Transparency = 1
			stage.stormLightningLight.Brightness = 0

			for _, savedRim in ipairs(stage.windowRimParts) do
				if savedRim.part and savedRim.part.Parent then
					savedRim.part.Transparency = 1
				end
			end
			for _, fl in ipairs(stage.fillLights) do
				if fl.Parent then
					fl.Brightness = 0.28
				end
			end
			for _, saved in ipairs(stage.roomLights) do
				if saved.light and saved.light.Parent then
					saved.light.Color = saved.origColor:Lerp(warmDaylightIndoor, 0.35)
					saved.light.Brightness = math.clamp(saved.origBrightness * 0.32, 0.18, 0.42)
				end
			end

			-- Live TV Breaking News Flash at `2.0s` (with brief `1.86s - 2.00s` static flicker)
			if elapsed < 1.86 then
				stage.tvPeacefulLayer.Visible = true
				stage.tvStaticLayer.Visible = false
				stage.tvBreakingLayer.Visible = false
				for _, d in ipairs(stage.stageModel:GetDescendants()) do
					if d:IsA("SurfaceGui") and string.find(d.Name, "BreakingNews", 1, true) ~= nil then
						d.Enabled = false
					elseif (d.Name == "CutsceneUFOInvasionBeam" or d.Name == "CutsceneUFOSearchBeamSheath") and d:IsA("BasePart") then
						d.Transparency = 1
					end
				end

				-- Subtle warm soup steam wisps above Home_LunchTableSet (never obscuring faces)
				for puffIdx, puff in ipairs(stage.lunchSteamPuffs) do
					if puff.Parent then
						local cyc = ((elapsed * 0.55) + (puffIdx - 1) * 0.33) % 1.0
						local rise = cyc * 0.95
						local sway = math.sin(elapsed * 1.6 + puffIdx * 1.6) * 0.10
						local sz = 0.20 + cyc * 0.18
						puff.Size = Vector3.new(sz, sz * 0.82, sz)
						puff.CFrame = CFrame.new(stage.tablePos + Vector3.new((puffIdx - 2) * 0.55 + sway, 0.88 + rise, 0))
						puff.Transparency = 0.86 + cyc * 0.14
					end
				end
			elseif elapsed < 2.00 then
				if not tvStaticTriggered then
					tvStaticTriggered = true
					playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.20, 1.48, 0.18, 0.88, true)
				end
				stage.tvPeacefulLayer.Visible = false
				stage.tvStaticLayer.Visible = true
				stage.tvBreakingLayer.Visible = false
				for bIdx, sBar in ipairs(stage.tvStaticBars) do
					local jitter = ((math.sin(now * 64.0 + bIdx * 2.3) + 1) * 0.5)
					sBar.BackgroundTransparency = 0.10 + jitter * 0.58
				end
			else
				if not tvBroadcastTriggered then
					tvBroadcastTriggered = true
					stage.lunchSteamEmitter.Enabled = false
					for _, puff in ipairs(stage.lunchSteamPuffs) do
						if puff.Parent then
							puff.Transparency = 1
						end
					end
					for _, d in ipairs(stage.stageModel:GetDescendants()) do
						if d:IsA("SurfaceGui") and string.find(d.Name, "BreakingNews", 1, true) ~= nil then
							d.Enabled = true
						end
					end
					stage.tvPeacefulLayer.Visible = false
					stage.tvStaticLayer.Visible = false
					stage.tvBreakingLayer.Visible = true
					playUfoInvasionThunderAndNewsAlert()
					setCinemaCaption(
						"UFO_NEWS",
						"BREAKING NEWS: ALIEN MOTHERSHIP OVER LEO'S CITY!",
						COL_NEWS_CRIMSON,
						COL_NEWS_BRIGHT,
						442,
						"LIVE CH-07 EMERGENCY BROADCAST  |  RED ALERT",
						"All families in Leo's City: proceed immediately to the nearest Safe Shelter!"
					)
				end
				local alertAge = elapsed - 2.00
				local bannerPulse = (math.floor(alertAge * 3.2) % 2) == 0
				stage.tvAlertBanner.BackgroundColor3 = if bannerPulse then COL_NEWS_CRIMSON else Color3.fromRGB(178, 22, 40)
				applyHeavyPendulumSway(alertAge, 4.5, 2.0, 1.4)
			end

			-- Seated conversation (`0.0s - 2.0s`) blending smoothly into surprised TV & window reaction (`2.0s - 4.2s`) across ALL 4 family members!
			local surpriseAlpha = smoothStep(math.clamp((elapsed - 2.00) / 0.55, 0, 1))
			local windowGlanceAlpha = smoothStep(math.clamp((elapsed - 3.25) / 0.85, 0, 1))

			local activeSpeakerTarget = if elapsed < 0.70
				then dadBasePos
				elseif elapsed < 1.35 then momBasePos
				else sisterBasePos
			local activeSpeakerRole = if elapsed < 0.70
				then "Dad"
				elseif elapsed < 1.35 then "Mom"
				else "Sister"

			for _, actor in ipairs(stage.actors) do
				if actor.model.Parent then
					if elapsed >= 2.02 and not actor.shockTriggered then
						actor.shockTriggered = true
						if NPCAppearanceFactory and type(NPCAppearanceFactory.ApplyEmotionalExpression) == "function" then
							pcall(NPCAppearanceFactory.ApplyEmotionalExpression, actor.model, "Shock")
						end
					end

					local isKid = (actor.role == "Leo" or actor.role == "Sister")
					-- Seated 90-deg hips & knees on all 4 family members (with playful gentle foot swing on kids before 2.0s)
					local kidKick = if isKid then math.sin(elapsed * 3.4 + actor.phase) * math.rad(5.0) * (1.0 - surpriseAlpha) else 0
					poseActorMotor(actor.leftHipMotor, actor.leftHipOrigC0, CFrame.Angles(math.rad(88), math.rad(4), 0))
					poseActorMotor(actor.rightHipMotor, actor.rightHipOrigC0, CFrame.Angles(math.rad(88), math.rad(-4), 0))
					poseActorMotor(actor.leftKneeMotor, actor.leftKneeOrigC0, CFrame.Angles(math.rad(-88) + kidKick, 0, 0))
					poseActorMotor(actor.rightKneeMotor, actor.rightKneeOrigC0, CFrame.Angles(math.rad(-88) - kidKick, 0, 0))
					poseActorMotor(actor.leftAnkleMotor, actor.leftAnkleOrigC0, CFrame.identity)
					poseActorMotor(actor.rightAnkleMotor, actor.rightAnkleOrigC0, CFrame.identity)

					-- Upper-body breathing + conversational sway -> surprised turn toward TV & panoramic window
					local breathPitch = math.sin(elapsed * 2.4 + actor.phase) * math.rad(2.6)
					local convoYaw = math.sin(elapsed * 1.3 + actor.phase) * math.rad(3.2) * (1.0 - surpriseAlpha)
					local shockTurnYaw = (if actor.role == "Dad"
						then -0.22
						elseif actor.role == "Mom" then 0.30
						elseif actor.role == "Sister" then 0.32
						else 0.28) * surpriseAlpha * (1.0 - windowGlanceAlpha * 0.45)

					local curBodyCF = actor.origPivot * CFrame.Angles(0, shockTurnYaw * 0.45, 0)
					actor.model:PivotTo(curBodyCF)

					poseActorMotor(
						actor.waistMotor,
						actor.waistOrigC0,
						CFrame.Angles(breathPitch - math.rad(4.0) * surpriseAlpha, convoYaw + shockTurnYaw * 0.55, 0)
					)

					-- Smooth eye-contact Neck head turns -> TV alert -> panoramic window
					if actor.neckMotor and actor.neckMotor.Parent then
						local convoPeerPos = if actor.role == activeSpeakerRole
							then (if actor.role == "Dad"
								then leoBasePos
								elseif actor.role == "Mom" then sisterBasePos
								else momBasePos)
							else activeSpeakerTarget
						local windowFocusPos = stage.tablePos + toWindow * 22.0 + Vector3.new(0, 8.0, 0)
						local alertFocusPos = stage.tvPos:Lerp(windowFocusPos, windowGlanceAlpha)
						local finalLookPos = convoPeerPos:Lerp(alertFocusPos, surpriseAlpha)

						local localTarget = curBodyCF:PointToObjectSpace(finalLookPos + Vector3.new(0, 0.9 * (1.0 - surpriseAlpha), 0))
						local goalYaw = math.clamp(math.atan2(-localTarget.X, -localTarget.Z) * 0.72, -math.rad(36), math.rad(36))
						local talkNod = math.sin(elapsed * 5.8 + actor.phase) * math.rad(4.2) * (1.0 - surpriseAlpha)
						local goalPitch = math.clamp(talkNod + math.rad(5.0) * surpriseAlpha, -math.rad(12), math.rad(14))
						local neckEase = math.min(1, dt * 7.5)
						actor.curNeckYaw += (goalYaw - actor.curNeckYaw) * neckEase
						actor.curNeckPitch += (goalPitch - actor.curNeckPitch) * neckEase
						poseActorMotor(actor.neckMotor, actor.neckOrigC0, CFrame.Angles(actor.curNeckPitch, actor.curNeckYaw, 0))
					end

					-- Natural 2-arm seated conversation gestures -> surprised raised hands at 2.0s for ALL 4 family members!
					local g1 = 0.5 + 0.5 * math.sin(elapsed * 3.6 + actor.phase)
					local g2 = math.sin(elapsed * 4.4 + actor.phase * 1.3)
					local tremble = math.sin(elapsed * 13.0 + actor.phase) * math.rad(2.0) * surpriseAlpha

					local lShoP, lShoY, lShoR, lElbP
					local rShoP, rShoY, rShoR, rElbP
					if actor.role == "Dad" then
						-- Warm storytelling hand gestures -> alert protective raised hands
						lShoP = math.rad(38 + g1 * 12) * (1 - surpriseAlpha) + math.rad(62) * surpriseAlpha
						lShoY = math.rad(10) * (1 - surpriseAlpha) + math.rad(-14) * surpriseAlpha
						lShoR = math.rad(-6)
						lElbP = math.rad(44 + g1 * 14) * (1 - surpriseAlpha) + math.rad(38) * surpriseAlpha

						rShoP = math.rad(44 + g1 * 20) * (1 - surpriseAlpha) + math.rad(72) * surpriseAlpha + tremble
						rShoY = math.rad(-12 + g2 * 8) * (1 - surpriseAlpha) + math.rad(-18) * surpriseAlpha
						rShoR = math.rad(8 + g2 * 6)
						rElbP = math.rad(42 + g1 * 22) * (1 - surpriseAlpha) + math.rad(48) * surpriseAlpha
					elseif actor.role == "Mom" then
						-- Warm lunch gesture -> startled hand to heart/cheek + protective reach toward kids
						lShoP = math.rad(36 + g1 * 18) * (1 - surpriseAlpha) + math.rad(84) * surpriseAlpha + tremble
						lShoY = math.rad(10 + g2 * 6) * (1 - surpriseAlpha) + math.rad(18) * surpriseAlpha
						lShoR = math.rad(-6) * (1 - surpriseAlpha) + math.rad(14) * surpriseAlpha
						lElbP = math.rad(40 + g1 * 18) * (1 - surpriseAlpha) + math.rad(74) * surpriseAlpha

						rShoP = math.rad(40 + (1 - g1) * 14) * (1 - surpriseAlpha) + math.rad(64) * surpriseAlpha
						rShoY = math.rad(-10) * (1 - surpriseAlpha) + math.rad(14) * surpriseAlpha
						rShoR = math.rad(6)
						rElbP = math.rad(48 + g1 * 14) * (1 - surpriseAlpha) + math.rad(34) * surpriseAlpha
					elseif actor.role == "Leo" then
						-- Enthusiastic kid table talk -> both hands raised in wide-eyed surprise
						lShoP = math.rad(36 + g1 * 20) * (1 - surpriseAlpha) + math.rad(76) * surpriseAlpha + tremble
						lShoY = math.rad(10) * (1 - surpriseAlpha) + math.rad(14) * surpriseAlpha
						lShoR = math.rad(-8 + g2 * 6)
						lElbP = math.rad(38 + g1 * 20) * (1 - surpriseAlpha) + math.rad(56) * surpriseAlpha

						rShoP = math.rad(40 + (1 - g1) * 22) * (1 - surpriseAlpha) + math.rad(80) * surpriseAlpha - tremble
						rShoY = math.rad(-10) * (1 - surpriseAlpha) + math.rad(-14) * surpriseAlpha
						rShoR = math.rad(8 - g2 * 6)
						rElbP = math.rad(42 + (1 - g1) * 20) * (1 - surpriseAlpha) + math.rad(58) * surpriseAlpha
					else
						-- Little Sister cheerful eating/cup waves -> startled hands raised near cheeks
						lShoP = math.rad(30 + g1 * 16) * (1 - surpriseAlpha) + math.rad(88) * surpriseAlpha + tremble
						lShoY = math.rad(8) * (1 - surpriseAlpha) + math.rad(16) * surpriseAlpha
						lShoR = math.rad(-6) * (1 - surpriseAlpha) + math.rad(14) * surpriseAlpha
						lElbP = math.rad(28 + g1 * 18) * (1 - surpriseAlpha) + math.rad(68) * surpriseAlpha

						rShoP = math.rad(36 + g1 * 26) * (1 - surpriseAlpha) + math.rad(88) * surpriseAlpha - tremble
						rShoY = math.rad(-10) * (1 - surpriseAlpha) + math.rad(-16) * surpriseAlpha
						rShoR = math.rad(8 + g2 * 7) * (1 - surpriseAlpha) + math.rad(-14) * surpriseAlpha
						rElbP = math.rad(30 + g1 * 32) * (1 - surpriseAlpha) + math.rad(68) * surpriseAlpha
					end

					poseActorMotor(actor.leftShoulderMotor, actor.leftShoulderOrigC0, CFrame.Angles(lShoP, lShoY, lShoR))
					poseActorMotor(actor.leftElbowMotor, actor.leftElbowOrigC0, CFrame.Angles(lElbP, 0, 0))
					poseActorMotor(actor.rightShoulderMotor, actor.rightShoulderOrigC0, CFrame.Angles(rShoP, rShoY, rShoR))
					poseActorMotor(actor.rightElbowMotor, actor.rightElbowOrigC0, CFrame.Angles(rElbP, 0, 0))
				end
			end

			local shot1U = elapsed / 4.2
			local splineCF, camPos, _ = catmullRomCFrame(shot1CamSpline, shot1LookSpline, shot1U, 1.4)
			cam.FieldOfView = 58 - 3.0 * smoothStep(shot1U)
			fadeBlockingRoomWalls(stage.stageModel, camPos, stage.tablePos + Vector3.new(0, 1.4, 0))
			stepCinemaRackFocus(cam, dt, (stage.tablePos - camPos).Magnitude, 14.0, 0.16, 0.04, lastRackSceneIdx ~= 1)
			lastRackSceneIdx = 1
			cam.CFrame = applyHandheldCinemaDrift(splineCF, now, 0.75)
		elseif elapsed < 8.2 then
			--------------------------------------------------------------------
			-- SHOT 2 (`4.2s - 8.2s` -- Colossal Alien Mothership & Scout Saucers Descend Outside Window;
			--          Dad & Mom Stand Smoothly (`LeftHip/RightHip/LeftKnee/RightKnee` 90->0 deg + 0.85 Chair Slide))
			--------------------------------------------------------------------
			if not shot2Triggered then
				shot2Triggered = true
				stage.lunchSteamEmitter.Enabled = false
				for _, puff in ipairs(stage.lunchSteamPuffs) do
					if puff.Parent then
						puff.Transparency = 1
					end
				end
				stage.tvPeacefulLayer.Visible = false
				stage.tvStaticLayer.Visible = false
				stage.tvBreakingLayer.Visible = true
				for _, d in ipairs(stage.stageModel:GetDescendants()) do
					if (d.Name == "CutsceneUFOInvasionBeam" or d.Name == "CutsceneUFOSearchBeamSheath") and d:IsA("BasePart") then
						d.Transparency = 1
					end
				end
				playOminousWindowGunshipHum()
				setCinemaCaption(
					"UFO_NEWS",
					"MOTHERSHIP OVERHEAD - TO THE SAFE SHELTER!",
					COL_DEFEND_CYAN,
					COL_DEFEND_TEXT,
					432,
					"SKYLINE INVASION  |  PROTECT THE FAMILY",
					"Alien saucers descend outside the window as Dad & Mom shield Leo and his sister!"
				)
			end

			local s2Elapsed = elapsed - 4.2
			local s2Norm = math.clamp(s2Elapsed / 4.0, 0, 1)

			-- Balanced sunlit indoor exposure (crisp faces & hair without overexposed white glare!)
			for _, fl in ipairs(stage.fillLights) do
				if fl.Parent then
					fl.Brightness = 0.24
				end
			end
			for _, saved in ipairs(stage.roomLights) do
				if saved.light and saved.light.Parent then
					saved.light.Color = saved.origColor:Lerp(warmDaylightIndoor, 0.32)
					saved.light.Brightness = math.clamp(saved.origBrightness * 0.30, 0.16, 0.38)
				end
			end

			applyHeavyPendulumSway(2.20 + s2Elapsed, 6.8, 3.0, 0.5)

			-- `CutsceneWindowUFO` Gunship/Saucer descends vividly outside the panoramic window with exterior searchlight!
			local ufoDescentAlpha = smoothStep(math.clamp(s2Elapsed / 1.85, 0, 1))
			local ufoHover = math.sin(s2Elapsed * 2.1) * 0.30
			local currentUfoPos = stage.ufoRestPivot.Position + Vector3.new(0, 16.5 * (1 - ufoDescentAlpha) + ufoHover, 0)
			local sweepOffset = roomRight * (math.sin(s2Elapsed * 1.15) * 4.5)
			local gunshipLookTarget = leoBasePos + sweepOffset * 0.35 + Vector3.new(0, 1.3, 0)
			local gunshipBank = math.sin(s2Elapsed * 1.35) * math.rad(4.5)
			pivotInstance(
				stage.ufoInst,
				CFrame.lookAt(currentUfoPos, gunshipLookTarget) * CFrame.Angles(math.rad(-3), 0, gunshipBank)
			)

			-- Keep searchlight beam strictly OUTSIDE the panoramic glass (`toWindow * 18.0`) so it never clips inside the room!
			local coneAppear = smoothStep(math.clamp((s2Elapsed - 0.20) / 0.85, 0, 1))
			local beamTarget = stage.tablePos + toWindow * 18.0 + sweepOffset + Vector3.new(0, -2.5, 0)
			local beamMid = currentUfoPos:Lerp(beamTarget, 0.5)
			local beamLen = (beamTarget - currentUfoPos).Magnitude
			local beamPulse = 0.5 + 0.5 * math.sin(s2Elapsed * 3.6)
			local beamAlignCF = CFrame.lookAt(beamMid, beamTarget) * CFrame.Angles(0, math.rad(90), 0)
			stage.tractorBeamPart.Size = Vector3.new(beamLen, 1.8 + beamPulse * 0.3, 1.8 + beamPulse * 0.3)
			stage.tractorBeamPart.CFrame = beamAlignCF
			stage.tractorBeamPart.Transparency = 1.0 - coneAppear * (0.30 + beamPulse * 0.06)
			stage.tractorBeamSheathPart.Transparency = 1.0
			stage.windowBlueVioletLight.Brightness = coneAppear * (0.18 + beamPulse * 0.06)

			-- Slide all 4 dining chairs smoothly back `0.85` studs as the family rises at `4.6s` (`s2Elapsed = 0.40s`)!
			local chairSlideAlpha = smoothStep(math.clamp((elapsed - 4.55) / 0.85, 0, 1))
			for _, savedChair in ipairs(stage.diningChairs) do
				if savedChair.inst and savedChair.inst.Parent then
					pivotInstance(savedChair.inst, savedChair.origCF + savedChair.slideDir * (0.85 * chairSlideAlpha))
				end
			end

			local kidsMidBasePos = leoBasePos:Lerp(sisterBasePos, 0.50)
			local pointUrgentAlpha = smoothStep(math.clamp((elapsed - 6.00) / 0.70, 0, 1))

			for _, actor in ipairs(stage.actors) do
				if actor.model.Parent then
					local origPos = actor.origPivot.Position
					local isParent = (actor.role == "Dad" or actor.role == "Mom")
					local standStart = if actor.role == "Dad"
						then 4.60
						elseif actor.role == "Mom" then 4.66
						else 4.82
					local standRaw = math.clamp((elapsed - standStart) / 0.92, 0, 1)
					local standAlpha = smoothStep(standRaw)

					local stepStart = standStart + 0.32
					local stepRaw = math.clamp((elapsed - stepStart) / 1.45, 0, 1)
					local stepAlpha = smoothStep(stepRaw)

					-- Natural walking step cycle while moving horizontally into protective huddle (ZERO stiff sliding!)
					local walkEnv = math.sin(stepRaw * math.pi)
					local walkPhase = elapsed * 9.2 + actor.phase
					local walkHipSwing = math.sin(walkPhase) * math.rad(24) * walkEnv
					local walkKneeFlexL = -math.max(0, -math.cos(walkPhase)) * math.rad(34) * walkEnv
					local walkKneeFlexR = -math.max(0, math.cos(walkPhase)) * math.rad(34) * walkEnv

					-- Smoothly straighten LeftHip, RightHip, LeftKnee, RightKnee from seated (88 deg) -> standing (0 deg)!
					local seatedHip = math.rad(88) * (1.0 - standAlpha)
					local seatedKnee = -math.rad(88) * (1.0 - standAlpha)
					local seatedSplay = math.rad(4) * (1.0 - standAlpha)
					poseActorMotor(
						actor.leftHipMotor,
						actor.leftHipOrigC0,
						CFrame.Angles(seatedHip + walkHipSwing, seatedSplay, 0)
					)
					poseActorMotor(
						actor.rightHipMotor,
						actor.rightHipOrigC0,
						CFrame.Angles(seatedHip - walkHipSwing, -seatedSplay, 0)
					)
					poseActorMotor(
						actor.leftKneeMotor,
						actor.leftKneeOrigC0,
						CFrame.Angles(seatedKnee + walkKneeFlexL, 0, 0)
					)
					poseActorMotor(
						actor.rightKneeMotor,
						actor.rightKneeOrigC0,
						CFrame.Angles(seatedKnee + walkKneeFlexR, 0, 0)
					)
					poseActorMotor(actor.leftAnkleMotor, actor.leftAnkleOrigC0, CFrame.identity)
					poseActorMotor(actor.rightAnkleMotor, actor.rightAnkleOrigC0, CFrame.identity)

					-- Natural forward torso push-up lean while rising out of chair!
					local riseLeanPitch = math.sin(standRaw * math.pi) * math.rad(-15)
					poseActorMotor(
						actor.waistMotor,
						actor.waistOrigC0,
						CFrame.Angles(riseLeanPitch - math.rad(4) * stepAlpha, 0, 0)
					)

					-- Exact floor-planted standing HRP Y height (`floorY + 2.96 * scale`)
					local standingHrpY = stage.floorY + 2.96 * actor.scale
					local walkBobY = math.abs(math.sin(walkPhase)) * 0.04 * walkEnv
					local curY = origPos.Y + (standingHrpY - origPos.Y) * standAlpha + walkBobY

					local curBodyCF: CFrame
					if actor.role == "Dad" then
						local clearArc = roomRight * (math.sin(stepAlpha * math.pi) * 0.45)
						local dadTargetXZ = stage.tablePos + roomRight * 2.65 + toWindow * 1.45
						local curPos = Vector3.new(
							origPos.X + (dadTargetXZ.X - origPos.X) * stepAlpha + clearArc.X,
							curY,
							origPos.Z + (dadTargetXZ.Z - origPos.Z) * stepAlpha + clearArc.Z
						)
						local shieldFace = curPos + roomBack * 0.78 - roomRight * 0.42
						local targetCF = CFrame.lookAt(curPos, Vector3.new(shieldFace.X, curPos.Y, shieldFace.Z))
						curBodyCF = (CFrame.new(curPos) * actor.origPivot.Rotation):Lerp(targetCF, stepAlpha * 0.90)

						-- Dad's left arm sweeps protectively toward Leo & Sister; right arm points urgently toward Safe Shelter exit!
						poseActorMotor(
							actor.leftShoulderMotor,
							actor.leftShoulderOrigC0,
							CFrame.Angles(math.rad(64 * standAlpha), math.rad(-24 * standAlpha), math.rad(-18 * standAlpha))
						)
						poseActorMotor(
							actor.leftElbowMotor,
							actor.leftElbowOrigC0,
							CFrame.Angles(math.rad(34 * standAlpha), 0, 0)
						)
						poseActorMotor(
							actor.rightShoulderMotor,
							actor.rightShoulderOrigC0,
							CFrame.Angles(
								math.rad(56 * standAlpha + 30 * pointUrgentAlpha),
								math.rad(-16 * standAlpha - 18 * pointUrgentAlpha),
								math.rad(14 * standAlpha)
							)
						)
						poseActorMotor(
							actor.rightElbowMotor,
							actor.rightElbowOrigC0,
							CFrame.Angles(math.rad(44 * (1 - pointUrgentAlpha) + 12 * pointUrgentAlpha) * standAlpha, 0, 0)
						)
					elseif actor.role == "Mom" then
						local clearArc = -roomRight * (math.sin(stepAlpha * math.pi) * 0.45)
						local momTargetXZ = stage.tablePos - roomRight * 2.75 + toWindow * 1.45
						local curPos = Vector3.new(
							origPos.X + (momTargetXZ.X - origPos.X) * stepAlpha + clearArc.X,
							curY,
							origPos.Z + (momTargetXZ.Z - origPos.Z) * stepAlpha + clearArc.Z
						)
						local momFace = curPos + roomRight * 0.48 + roomBack * 0.76
						local targetCF = CFrame.lookAt(curPos, Vector3.new(momFace.X, curPos.Y, momFace.Z))
						curBodyCF = (CFrame.new(curPos) * actor.origPivot.Rotation):Lerp(targetCF, stepAlpha * 0.88)

						-- Mom wraps right arm lovingly toward the kids & gestures toward the exit with her left arm!
						poseActorMotor(
							actor.rightShoulderMotor,
							actor.rightShoulderOrigC0,
							CFrame.Angles(math.rad(62 * standAlpha), math.rad(20 * standAlpha), math.rad(14 * standAlpha))
						)
						poseActorMotor(
							actor.rightElbowMotor,
							actor.rightElbowOrigC0,
							CFrame.Angles(math.rad(44 * standAlpha), 0, 0)
						)
						poseActorMotor(
							actor.leftShoulderMotor,
							actor.leftShoulderOrigC0,
							CFrame.Angles(
								math.rad(54 * standAlpha + 24 * pointUrgentAlpha),
								math.rad(18 * standAlpha + 14 * pointUrgentAlpha),
								math.rad(-12 * standAlpha)
							)
						)
						poseActorMotor(
							actor.leftElbowMotor,
							actor.leftElbowOrigC0,
							CFrame.Angles(math.rad(46 * (1 - pointUrgentAlpha) + 18 * pointUrgentAlpha) * standAlpha, 0, 0)
						)
					elseif actor.role == "Leo" then
						local leoPos = Vector3.new(
							origPos.X - roomRight.X * (0.18 * stepAlpha) + toWindow.X * (0.28 * stepAlpha),
							curY,
							origPos.Z - roomRight.Z * (0.18 * stepAlpha) + toWindow.Z * (0.28 * stepAlpha)
						)
						local leoFace = leoPos + roomBack * 0.85 + roomRight * 0.25
						local targetCF = CFrame.lookAt(leoPos, Vector3.new(leoFace.X, leoPos.Y, leoFace.Z))
						curBodyCF = (CFrame.new(leoPos) * actor.origPivot.Rotation):Lerp(targetCF, standAlpha * 0.82)

						poseActorMotor(
							actor.leftShoulderMotor,
							actor.leftShoulderOrigC0,
							CFrame.Angles(math.rad(54), math.rad(12), math.rad(-8))
						)
						poseActorMotor(actor.leftElbowMotor, actor.leftElbowOrigC0, CFrame.Angles(math.rad(48), 0, 0))
						poseActorMotor(
							actor.rightShoulderMotor,
							actor.rightShoulderOrigC0,
							CFrame.Angles(math.rad(58), math.rad(-14), math.rad(10))
						)
						poseActorMotor(actor.rightElbowMotor, actor.rightElbowOrigC0, CFrame.Angles(math.rad(52), 0, 0))
					else
						local sisPos = Vector3.new(
							origPos.X + roomRight.X * (0.18 * stepAlpha) + toWindow.X * (0.28 * stepAlpha),
							curY,
							origPos.Z + roomRight.Z * (0.18 * stepAlpha) + toWindow.Z * (0.28 * stepAlpha)
						)
						local sisFace = sisPos + roomBack * 0.85 - roomRight * 0.25
						local targetCF = CFrame.lookAt(sisPos, Vector3.new(sisFace.X, sisPos.Y, sisFace.Z))
						curBodyCF = (CFrame.new(sisPos) * actor.origPivot.Rotation):Lerp(targetCF, standAlpha * 0.82)

						local pulse = math.sin(s2Elapsed * 8.0) * math.rad(3.0)
						poseActorMotor(
							actor.leftShoulderMotor,
							actor.leftShoulderOrigC0,
							CFrame.Angles(math.rad(82) + pulse, math.rad(16), math.rad(12))
						)
						poseActorMotor(actor.leftElbowMotor, actor.leftElbowOrigC0, CFrame.Angles(math.rad(62), 0, 0))
						poseActorMotor(
							actor.rightShoulderMotor,
							actor.rightShoulderOrigC0,
							CFrame.Angles(math.rad(82) - pulse, math.rad(-16), math.rad(-12))
						)
						poseActorMotor(actor.rightElbowMotor, actor.rightElbowOrigC0, CFrame.Angles(math.rad(62), 0, 0))
					end

					actor.model:PivotTo(curBodyCF)

					if actor.neckMotor and actor.neckMotor.Parent then
						local exitLookTarget = stage.tablePos + roomBack * 8.0 + roomRight * 5.0 + Vector3.new(0, 2.2, 0)
						local lookGoal = if isParent
							then currentUfoPos:Lerp(kidsMidBasePos + Vector3.new(0, 1.8, 0), stepAlpha * 0.65):Lerp(exitLookTarget, pointUrgentAlpha * 0.55)
							else currentUfoPos:Lerp(dadBasePos + Vector3.new(0, 2.2, 0), pointUrgentAlpha * 0.65)
						local localToGoal = curBodyCF:PointToObjectSpace(lookGoal)
						local goalYaw = math.clamp(math.atan2(-localToGoal.X, -localToGoal.Z) * 0.65, -math.rad(34), math.rad(34))
						local goalPitch = math.clamp(math.rad(7.0) * (1.0 - pointUrgentAlpha * 0.5), -math.rad(8), math.rad(12))
						actor.curNeckYaw += (goalYaw - actor.curNeckYaw) * math.min(1, dt * 6.5)
						actor.curNeckPitch += (goalPitch - actor.curNeckPitch) * math.min(1, dt * 6.5)
						poseActorMotor(actor.neckMotor, actor.neckOrigC0, CFrame.Angles(actor.curNeckPitch, actor.curNeckYaw, 0))
					end
				end
			end

			local splineCF, camPos, _ = catmullRomCFrame(shot2CamSpline, shot2LookSpline, s2Norm, 1.8)
			fadeBlockingRoomWalls(stage.stageModel, camPos, leoBasePos + Vector3.new(0, 1.4, 0))
			cam.FieldOfView = 58 - 4.0 * smoothStep(s2Norm)

			local rackPull = smoothStep(math.clamp((s2Elapsed - 1.45) / 1.15, 0, 1))
			local extDist = (currentUfoPos:Lerp(windowVistaMothershipPos, 0.35) - camPos).Magnitude
			local famDist = (kidsMidBasePos - camPos).Magnitude
			stepCinemaRackFocus(
				cam,
				dt,
				extDist + (famDist - extDist) * rackPull,
				26.0 + (13.0 - 26.0) * rackPull,
				0.18,
				0.05,
				lastRackSceneIdx ~= 2
			)
			lastRackSceneIdx = 2
			cam.CFrame = applyHandheldCinemaDrift(splineCF, now, 0.90)
		else
			--------------------------------------------------------------------
			-- SHOT 3 (`8.2s - 12.5s` -- Family Runs Into HQ Safe House (`Z = -18 -> +24`),
			--          `Alien_ArmoredDropPod` Slams Into `(0, gY, -34)` & Alien Roars;
			--          `11.3s -> 12.5s` Seamless `CFrame:Lerp` + `FOV` Handoff to Gameplay!)
			--------------------------------------------------------------------
			if not shot3Triggered then
				shot3Triggered = true
				for part, prevMod in pairs(fadedStageParts) do
					if part and part.Parent then
						part.LocalTransparencyModifier = prevMod
					end
				end
				table.clear(fadedStageParts)
				stage.tractorBeamPart.Transparency = 1
				stage.tractorBeamSheathPart.Transparency = 1
				stage.windowBlueVioletLight.Brightness = 0
				stage.stormLightningSheet.Transparency = 1
				stage.stormLightningLight.Brightness = 0

				streetDrama.shelterPerimeterArc.Transparency = 0.34
				streetDrama.avenueMistEmitter.Enabled = true
				for _, cit in ipairs(streetDrama.evacCitizens) do
					if NPCAppearanceFactory and type(NPCAppearanceFactory.ApplyEmotionalExpression) == "function" then
						pcall(NPCAppearanceFactory.ApplyEmotionalExpression, cit.model, "Panic")
					end
					if cit.runTrack then
						pcall(function()
							cit.runTrack:Play(0.08, 1.0, cit.runSpeedMult)
						end)
					end
				end

				playHeroicCallToArmsSting()
				setCinemaCaption(
					"DEFEND",
					"FAMILY SAFE IN HQ - DEFEND GRAND AVENUE!",
					COL_DEFEND_CYAN,
					COL_DEFEND_TEXT,
					432,
					"HQ SAFE SHELTER  |  ALIEN VANGUARD LANDFALL",
					"The family reaches HQ Safe House as an armored alien drop-pod lands ahead!"
				)
			end

			local s3Elapsed = elapsed - 8.2
			local s3Norm = math.clamp(s3Elapsed / 4.3, 0, 1)
			local handoffAlpha = smoothStep(math.clamp((elapsed - 11.3) / 1.2, 0, 1))
			local endPropFade = smoothStep(math.clamp((elapsed - 11.92) / 0.54, 0, 1))

			-- 3D `Alien_ArmoredDropPod` streaks into `(0, gY, -34)` at `0.85s` (`elapsed = 9.05s`)!
			for _, ep in ipairs(droppingPods) do
				local dropDuration = if ep.isPrimary then 0.85 else 1.15
				local tPod = math.clamp((s3Elapsed - ep.delaySec) / dropDuration, 0, 1)
				local dropCurve = tPod * tPod
				local pos = ep.startPos:Lerp(ep.endPos, dropCurve)
				local spinRate = if ep.isPrimary then 0.65 else 1.05
				ep.pod.CFrame = CFrame.new(pos) * CFrame.Angles(0, s3Elapsed * spinRate, 0)
				ep.wake.CFrame = CFrame.new(pos + Vector3.new(0, 15, 0)) * CFrame.Angles(0, 0, math.rad(90))
				ep.wake.Transparency = if tPod <= 0.01 or tPod >= 0.98 then 1.0 else (0.38 + endPropFade * 0.62)
				if not ep.isPrimary then
					ep.pod.Transparency = endPropFade
				end
			end

			local alienFocusPos = Vector3.new(0, gY + 3.8, -34)

			if s3Elapsed >= 0.85 then
				if not shot3CraterSlammed then
					shot3CraterSlammed = true
					if streetDrama.craterPart.Name == "CutsceneCrashPodCrater" and streetDrama.craterPart:IsA("MeshPart") then
						streetDrama.craterPart.CFrame = CFrame.new(0, gY + 0.55, -34)
					else
						streetDrama.craterPart.CFrame = CFrame.new(0, gY + 0.25, -34) * CFrame.Angles(0, 0, math.rad(90))
					end
					streetDrama.craterCoreGlow.CFrame = CFrame.new(0, gY + 0.26, -34) * CFrame.Angles(0, 0, math.rad(90))
					streetDrama.craterCoreGlow.Transparency = 0.22
					streetDrama.craterSmokeEmitter.Enabled = true
					streetDrama.podEmberEmitter.Enabled = true
					pcall(function()
						streetDrama.podEmberEmitter:Emit(28)
					end)
					task.delay(0.75, function()
						if streetDrama.podEmberEmitter and streetDrama.podEmberEmitter.Parent then
							streetDrama.podEmberEmitter.Enabled = false
						end
					end)
					playOrbitalDropPodImpactSFX()
				end

				if endPropFade > 0.15 then
					streetDrama.craterSmokeEmitter.Enabled = false
					streetDrama.avenueMistEmitter.Enabled = false
				end

				local impactAge = s3Elapsed - 0.85
				local ringAlpha = math.clamp(impactAge / 1.15, 0, 1)
				local ringDiam = 8.5 + smoothStep(ringAlpha) * 34.0
				streetDrama.shockwaveRing.Size = Vector3.new(0.55, ringDiam, ringDiam)
				streetDrama.shockwaveRing.Transparency = 0.18 + ringAlpha * 0.82

				local secAlpha = math.clamp((impactAge - 0.25) / 1.05, 0, 1)
				local secDiam = 6.5 + smoothStep(secAlpha) * 22.0
				streetDrama.secondaryRingL.Size = Vector3.new(0.4, secDiam, secDiam)
				streetDrama.secondaryRingL.Transparency = if impactAge < 0.25 then 1.0 else (0.28 + secAlpha * 0.72)
				streetDrama.secondaryRingR.Size = Vector3.new(0.4, secDiam, secDiam)
				streetDrama.secondaryRingR.Transparency = if impactAge < 0.48 then 1.0 else (0.28 + secAlpha * 0.72)

				-- 4 Armored pod petals burst radially open around `(0, gY, -34)`!
				local petalAlpha = smoothStep(math.clamp((impactAge - 0.10) / 0.68, 0, 1))
				if droppingPods[1] then
					droppingPods[1].pod.Transparency = math.max(petalAlpha * 0.88, endPropFade)
				end
				streetDrama.craterPart.Transparency = endPropFade
				streetDrama.craterCoreGlow.Transparency = 0.22 + endPropFade * 0.78
				for _, petal in ipairs(streetDrama.podPetals) do
					if petal.part.Parent then
						local radialDist = 2.5 + petalAlpha * 7.2
						local petalY = gY + 2.4 - petalAlpha * 1.55
						local pitchOut = petalAlpha * math.rad(72)
						local pPos = Vector3.new(petal.dir.X * radialDist, petalY, -34 + petal.dir.Z * radialDist)
						petal.part.CFrame = CFrame.new(pPos)
							* CFrame.Angles(0, petal.yawRad, 0)
							* CFrame.Angles(pitchOut, 0, 0)
						petal.part.Transparency = endPropFade
					end
				end

				if not streetDrama.stalkTriggered and impactAge >= 0.12 then
					streetDrama.stalkTriggered = true
					if streetDrama.monsterStalkTrack then
						pcall(function()
							streetDrama.monsterStalkTrack:Play(0.14, 0.92, 0.92)
						end)
					end
				end

				local unfoldAlpha = smoothStep(math.clamp((impactAge - 0.12) / 0.82, 0, 1))
				local heavyStrideZ = smoothStep(math.clamp((impactAge - 0.75) / 2.20, 0, 1)) * 5.2
				local hrpY = gY + 1.85 + (4.55 - 1.85) * unfoldAlpha
				local crouchToRoarPitch = math.rad(-18) * (1 - unfoldAlpha)
					+ (
						if impactAge > 0.80
							then math.sin(math.clamp((impactAge - 0.80) / 1.55, 0, 1) * math.pi) * math.rad(12)
							else 0
					)
				local heavySwayX = math.sin(impactAge * 2.8) * 0.34 * unfoldAlpha
				local monsterPos = Vector3.new(heavySwayX, hrpY, -34 + heavyStrideZ)
				alienFocusPos = monsterPos + Vector3.new(0, 1.0, 0)
				streetDrama.monsterModel:PivotTo(
					CFrame.lookAt(monsterPos, Vector3.new(0.0, hrpY, 18))
						* CFrame.Angles(crouchToRoarPitch, 0, 0)
				)

				for mPart, baseT in pairs(streetDrama.monsterFadeParts) do
					if mPart.Parent then
						mPart.Transparency = baseT + (1.0 - baseT) * endPropFade
					end
				end

				local tailM6D = streetDrama.monsterTailMotor
				if tailM6D and tailM6D.Parent then
					local restTail = streetDrama.monsterTailOrigC0
					local tailArchDeg = 0.0
					local swaySuppress = 0.0
					if s3Elapsed >= 1.60 and s3Elapsed < 2.25 then
						local coilU = smoothStep((s3Elapsed - 1.60) / 0.65)
						tailArchDeg = 48.0 * coilU + math.sin(now * 30.0) * 2.2 * coilU
						swaySuppress = 0.80 * coilU
					elseif s3Elapsed >= 2.25 and s3Elapsed < 2.48 then
						local snapU = smoothStep((s3Elapsed - 2.25) / 0.23)
						tailArchDeg = 48.0 + (-30.0 - 48.0) * snapU
						swaySuppress = 0.85
					elseif s3Elapsed >= 2.48 and s3Elapsed < 2.90 then
						local recU = smoothStep((s3Elapsed - 2.48) / 0.42)
						tailArchDeg = -30.0 * (1.0 - recU)
						swaySuppress = 0.55 * (1.0 - recU)
					end
					local tailSwayYaw = math.sin(impactAge * 6.4) * math.rad(22.0) * (1.0 - swaySuppress)
					local tailSwayRoll = math.cos(impactAge * 6.4 - 0.85) * math.rad(10.0) * (1.0 - swaySuppress)
					tailM6D.C0 = CFrame.new(restTail.Position)
						* CFrame.Angles(-math.rad(tailArchDeg), tailSwayYaw, tailSwayRoll)
						* restTail.Rotation
				end

				if not streetDrama.roarTriggered and s3Elapsed >= 1.72 then
					streetDrama.roarTriggered = true
					if streetDrama.monsterRoarTrack then
						pcall(function()
							streetDrama.monsterRoarTrack:Play(0.16, 0.90, 0.92)
						end)
					end
					playPredatoryAlienRoarSFX()
				end

				if not streetDrama.leapTriggered and s3Elapsed >= 2.20 then
					streetDrama.leapTriggered = true
					if streetDrama.monsterLeapComboTrack then
						pcall(function()
							streetDrama.monsterLeapComboTrack:Play(0.14, 0.94, 0.94)
						end)
					end
				end
			end

			streetDrama.shelterPerimeterArc.Transparency = 0.34 + endPropFade * 0.66
			for part, baseTrans in pairs(streetDrama.heroShowcaseFadeParts) do
				if part.Parent then
					part.Transparency = baseTrans + (1.0 - baseTrans) * endPropFade
				end
			end

			-- Dad (bald, bearded, clean warm-navy sweater), Mom, Leo & Little Sister run into HQ Safe House (`Z = -18 -> +24`)
			-- with GUARANTEED active procedural + R15 running leg/knee/arm pumping on EVERY frame!
			local familyCenterPos = Vector3.new(3.6, gY + 2.8, 2.0)
			for idx, cit in ipairs(streetDrama.evacCitizens) do
				if cit.model.Parent then
					local curZ = cit.startZ + (cit.endZ - cit.startZ) * s3Norm
					local cadenceFreq = 8.4 * cit.runSpeedMult
					local stridePhase = s3Elapsed * cadenceFreq + idx * 1.15
					local strideBob = math.abs(math.sin(stridePhase)) * (0.065 * cit.scale)
					local lateralWeave = math.sin(s3Elapsed * 2.2 + idx * 1.6) * 0.06
					local curX = cit.laneX + lateralWeave

					local footFloorY = gY
					local gHit = Workspace:Raycast(Vector3.new(curX, gY + 5.0, curZ), Vector3.new(0, -8.0, 0), evacGroundRayParams)
					if gHit and math.abs(gHit.Position.Y - gY) <= 0.65 then
						footFloorY = gHit.Position.Y
					end

					local curPos = Vector3.new(curX, footFloorY + cit.hipHeight + strideBob, curZ)
					if idx == 2 then
						familyCenterPos = curPos
					end

					-- Check BOTH track readiness (`runTrack == nil or not runTrack.IsPlaying or runTrack.Length <= 0.05`)
					-- AND live leg Motor6D.Transform angle so characters NEVER glide stiffly even on frame 1 of instant boot!
					local trackReady = (cit.runTrack ~= nil and cit.runTrack.IsPlaying and cit.runTrack.Length > 0.05)
					local maxLegTransformAngle = 0.0
					if trackReady then
						for _, legM6D in ipairs({ cit.leftHipMotor, cit.rightHipMotor, cit.leftKneeMotor, cit.rightKneeMotor }) do
							if legM6D and legM6D.Parent then
								local _, ang = legM6D.Transform:ToAxisAngle()
								if ang > maxLegTransformAngle then
									maxLegTransformAngle = ang
								end
							end
						end
					end

					if (not trackReady) or (maxLegTransformAngle < 0.045) then
						local legSwing = math.sin(stridePhase) * math.rad(46)
						local kneeL = -math.rad(12)
							- math.max(0, -math.cos(stridePhase)) * math.rad(58)
							- math.max(0, math.sin(stridePhase)) * math.rad(10)
						local kneeR = -math.rad(12)
							- math.max(0, math.cos(stridePhase)) * math.rad(58)
							- math.max(0, -math.sin(stridePhase)) * math.rad(10)
						local armSwing = math.sin(stridePhase) * math.rad(42)
						local elbowFlexL = math.rad(52 + math.max(0, -math.sin(stridePhase)) * 16)
						local elbowFlexR = math.rad(52 + math.max(0, math.sin(stridePhase)) * 16)

						if cit.leftHipMotor and cit.leftHipMotor.Parent then
							cit.leftHipMotor.C0 = cit.leftHipOrigC0 * CFrame.Angles(legSwing, 0, 0)
						end
						if cit.rightHipMotor and cit.rightHipMotor.Parent then
							cit.rightHipMotor.C0 = cit.rightHipOrigC0 * CFrame.Angles(-legSwing, 0, 0)
						end
						if cit.leftKneeMotor and cit.leftKneeMotor.Parent then
							cit.leftKneeMotor.C0 = cit.leftKneeOrigC0 * CFrame.Angles(kneeL, 0, 0)
						end
						if cit.rightKneeMotor and cit.rightKneeMotor.Parent then
							cit.rightKneeMotor.C0 = cit.rightKneeOrigC0 * CFrame.Angles(kneeR, 0, 0)
						end
						if cit.leftShoulderMotor and cit.leftShoulderMotor.Parent then
							cit.leftShoulderMotor.C0 = cit.leftShoulderOrigC0 * CFrame.Angles(-armSwing + math.rad(12), 0, math.rad(-5))
						end
						if cit.rightShoulderMotor and cit.rightShoulderMotor.Parent then
							cit.rightShoulderMotor.C0 = cit.rightShoulderOrigC0 * CFrame.Angles(armSwing + math.rad(12), 0, math.rad(5))
						end
						if cit.leftElbowMotor and cit.leftElbowMotor.Parent then
							cit.leftElbowMotor.C0 = cit.leftElbowOrigC0 * CFrame.Angles(elbowFlexL, 0, 0)
						end
						if cit.rightElbowMotor and cit.rightElbowMotor.Parent then
							cit.rightElbowMotor.C0 = cit.rightElbowOrigC0 * CFrame.Angles(elbowFlexR, 0, 0)
						end
					else
						if cit.leftHipMotor and cit.leftHipMotor.Parent then
							cit.leftHipMotor.C0 = cit.leftHipOrigC0
						end
						if cit.rightHipMotor and cit.rightHipMotor.Parent then
							cit.rightHipMotor.C0 = cit.rightHipOrigC0
						end
						if cit.leftKneeMotor and cit.leftKneeMotor.Parent then
							cit.leftKneeMotor.C0 = cit.leftKneeOrigC0
						end
						if cit.rightKneeMotor and cit.rightKneeMotor.Parent then
							cit.rightKneeMotor.C0 = cit.rightKneeOrigC0
						end
						if cit.leftShoulderMotor and cit.leftShoulderMotor.Parent then
							cit.leftShoulderMotor.C0 = cit.leftShoulderOrigC0
						end
						if cit.rightShoulderMotor and cit.rightShoulderMotor.Parent then
							cit.rightShoulderMotor.C0 = cit.rightShoulderOrigC0
						end
						if cit.leftElbowMotor and cit.leftElbowMotor.Parent then
							cit.leftElbowMotor.C0 = cit.leftElbowOrigC0
						end
						if cit.rightElbowMotor and cit.rightElbowMotor.Parent then
							cit.rightElbowMotor.C0 = cit.rightElbowOrigC0
						end
					end

					if not cit.reliefTriggered and curZ >= 18.0 then
						cit.reliefTriggered = true
						if NPCAppearanceFactory and type(NPCAppearanceFactory.ApplyEmotionalExpression) == "function" then
							pcall(NPCAppearanceFactory.ApplyEmotionalExpression, cit.model, "Relief")
						end
					end

					-- Smoothly fade family members out once they enter the Safe House threshold (`Z >= 20.5 -> 24.2`)!
					local safeHouseFade = smoothStep(math.clamp((curZ - 20.5) / 3.6, 0, 1))
					local finalFade = math.max(safeHouseFade, endPropFade)
					for fPart, baseT in pairs(cit.fadeParts) do
						if fPart.Parent then
							fPart.Transparency = baseT + (1.0 - baseT) * finalFade
						end
					end

					local glanceBack = if idx == 1 and s3Elapsed > 1.05 and s3Elapsed < 2.15
						then math.sin(((s3Elapsed - 1.05) / 1.10) * math.pi) * math.rad(-22)
						elseif cit.rolePreset == "LittleGirl" and s3Elapsed > 0.90 and s3Elapsed < 1.85
						then math.sin(((s3Elapsed - 0.90) / 0.95) * math.pi) * math.rad(18)
						else 0
					cit.model:PivotTo(
						CFrame.lookAt(curPos, curPos + Vector3.new(0, 0, 12))
							* CFrame.Angles(math.rad(-6), glanceBack, 0)
					)
				end
			end

			-- Street tracking spline (`8.2s -> 11.3s`) smoothly interpolating (`11.3s -> 12.5s`) directly into
			-- `computeOpeningFirstPersonHandoffState()` with zero camera jump and zero black screen!
			local trackU = math.clamp(s3Elapsed / 3.1, 0, 1)
			local splineCF, camPos, _ = catmullRomCFrame(shot3CamSpline, shot3LookSpline, trackU, 2.0 * (1.0 - handoffAlpha))
			local podShakePos, podShakeRot = computeHarmonicImpactShake(s3Elapsed - 0.85, 0.14, 0.62, 3.8, 13.5)
			local roarShakePos, roarShakeRot = computeHarmonicImpactShake(s3Elapsed - 1.74, 0.08, 0.40, 3.2, 17.0)
			local shakeScale = 1.0 - handoffAlpha
			local driftedCF = applyHandheldCinemaDrift(splineCF, now, 0.95 * shakeScale)
			local trackingCF = (driftedCF + (podShakePos + roarShakePos) * shakeScale)
				* CFrame.identity:Lerp(podShakeRot * roarShakeRot, shakeScale)
			local trackingFov = 66 + 2.0 * smoothStep(trackU)

			local handoffEye, handoffLook, handoffFov = computeOpeningFirstPersonHandoffState()
			if (handoffLook - handoffEye).Magnitude < 0.05 then
				handoffLook = handoffEye + Vector3.new(0, 0, -1)
			end
			local handoffCF = CFrame.lookAt(handoffEye, handoffLook)

			cam.FieldOfView = trackingFov + (handoffFov - trackingFov) * handoffAlpha
			cam.CFrame = trackingCF:Lerp(handoffCF, handoffAlpha)

			local rackToAlien = smoothStep(math.clamp((s3Elapsed - 0.80) / 0.85, 0, 1))
			local famDist = (familyCenterPos - camPos).Magnitude
			local alienDist = (alienFocusPos - camPos).Magnitude
			local s3FocusDist = famDist + (alienDist - famDist) * rackToAlien
			stepCinemaRackFocus(
				cam,
				dt,
				s3FocusDist,
				15.0 + 35.0 * handoffAlpha,
				0.18 * (1.0 - handoffAlpha),
				0.04 * (1.0 - handoffAlpha),
				lastRackSceneIdx ~= 3
			)
			lastRackSceneIdx = 3
		end
	end

	RunService:BindToRenderStep(CUTSCENE_BIND_NAME, Enum.RenderPriority.Last.Value + 45, function()
		local ok = pcall(stepOpeningMovie)
		if not ok then
			cleanupCutscene(false)
		end
	end)

	-- Heartbeat backup runner ensures all 3 shots progress smoothly even if RenderStepped is throttled
	local hbConn: RBXScriptConnection? = nil
	hbConn = RunService.Heartbeat:Connect(function()
		if not cutsceneActive or cutsceneRunToken ~= myRunToken then
			if hbConn then
				hbConn:Disconnect()
				hbConn = nil
			end
			return
		end
		if (os.clock() - lastFrameClock) > 0.08 then
			local ok = pcall(stepOpeningMovie)
			if not ok then
				cleanupCutscene(false)
			end
		end
	end)
end
end

--------------------------------------------------------------------------------
-- 7B. UNIFIED 3D BOUNDING-BOX ALIEN ARRIVAL HERO CAMERA ENGINE (`FOV = 70`)
--     * Dynamically locates live Workspace `AlienMonster` (or stage showcase rig)
--     * Measures live `GetBoundingBox()` (`focusPos` + subtitle-aware `aimPos`)
--     * Ample framing distance `max(24.0, maxDim * 2.45 + 8.0)` at `+5..+11` hero 3/4 angle
--     * 6-angle `Workspace:Raycast` line-of-sight check (`0, +35, -35, +70, -70, +135` deg)
--     * Smooth every-frame `CFrame.lookAt` tracking so the alien is ALWAYS centered & clear!
--------------------------------------------------------------------------------
local ALIEN_HERO_CANDIDATE_ANGLES_DEG = { 0, 35, -35, 70, -70, 135, -135 }

local function rotateHorizontalXZ(dirXZ: Vector3, angleRad: number): Vector3
	local c = math.cos(angleRad)
	local s = math.sin(angleRad)
	return Vector3.new(dirXZ.X * c - dirXZ.Z * s, 0, dirXZ.X * s + dirXZ.Z * c)
end

local function getAlienFramingBounds(alienModel: Model): (CFrame, Vector3)
	local rawCF, rawSize = alienModel:GetBoundingBox()
	local maxRaw = math.max(rawSize.X, rawSize.Y, rawSize.Z)
	if maxRaw >= 0.8 and maxRaw <= 65.0 then
		return rawCF, Vector3.new(
			math.max(3.5, rawSize.X),
			math.max(4.0, rawSize.Y),
			math.max(3.5, rawSize.Z)
		)
	end

	-- Filter out any attached 100+ stud tractor beams, shock rings, or invisible hit volumes
	local minX, minY, minZ = math.huge, math.huge, math.huge
	local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge
	local foundCount = 0
	for _, d in ipairs(alienModel:GetDescendants()) do
		if d:IsA("BasePart") and d.Transparency < 0.94 then
			local pMax = math.max(d.Size.X, d.Size.Y, d.Size.Z)
			local nm = d.Name
			local isVfxCyl = (pMax > 65.0)
				or (string.find(nm, "Beam", 1, true) ~= nil)
				or (string.find(nm, "Sheath", 1, true) ~= nil)
				or (string.find(nm, "ShockRing", 1, true) ~= nil)
			if not isVfxCyl then
				foundCount += 1
				local p = d.Position
				local r = d.Size * 0.5
				if p.X - r.X < minX then minX = p.X - r.X end
				if p.Y - r.Y < minY then minY = p.Y - r.Y end
				if p.Z - r.Z < minZ then minZ = p.Z - r.Z end
				if p.X + r.X > maxX then maxX = p.X + r.X end
				if p.Y + r.Y > maxY then maxY = p.Y + r.Y end
				if p.Z + r.Z > maxZ then maxZ = p.Z + r.Z end
			end
		end
	end
	if foundCount > 0 then
		local center = Vector3.new((minX + maxX) * 0.5, (minY + maxY) * 0.5, (minZ + maxZ) * 0.5)
		local sz = Vector3.new(
			math.max(3.5, maxX - minX),
			math.max(4.0, maxY - minY),
			math.max(3.5, maxZ - minZ)
		)
		return CFrame.new(center) * rawCF.Rotation, sz
	end

	return rawCF, Vector3.new(
		math.clamp(rawSize.X, 3.5, 36.0),
		math.clamp(rawSize.Y, 4.0, 36.0),
		math.clamp(rawSize.Z, 3.5, 36.0)
	)
end

local function computeAlienFramingTargets(
	alienModel: Model
): (Vector3, Vector3, Vector3, number, number, CFrame)
	local modelCF, modelSize = getAlienFramingBounds(alienModel)
	local center = modelCF.Position
	local focusPos = Vector3.new(center.X, center.Y + modelSize.Y * 0.08, center.Z)
	-- Aim slightly below center so the alien sits cleanly in the upper-middle 70% above the bottom caption bar!
	local aimPos = focusPos - Vector3.new(0, modelSize.Y * 0.06, 0)
	local maxDim = math.max(modelSize.X, modelSize.Y, modelSize.Z)
	local dist = math.max(24.0, maxDim * 2.45 + 8.0)
	local elevY = math.clamp(5.4 + maxDim * 0.28, 5.0, 11.0)
	return focusPos, aimPos, modelSize, dist, elevY, modelCF
end

local function resolveUnobstructedAlienCamPos(
	focusPos: Vector3,
	baseHeroDirXZ: Vector3,
	dist: number,
	elevY: number,
	minCamY: number,
	baseExcludes: { Instance },
	preferredAngleDeg: number
): (Vector3, number)
	local cleanDir = horizontalUnit(baseHeroDirXZ, Vector3.new(0, 0, 1))
	local camY = math.max(minCamY, focusPos.Y + elevY)

	local function checkLineOfSight(candPos: Vector3): (boolean, number)
		local filterList: { Instance } = table.clone(baseExcludes)
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.IgnoreWater = true
		pcall(function()
			params.RespectCanCollide = true
		end)

		local rayVec = candPos - focusPos
		local totalLen = rayVec.Magnitude
		if totalLen < 0.5 then
			return true, totalLen
		end

		-- Step past up to 4 non-collidable, translucent, or ForceField VFX/dome volumes
		for _ = 1, 4 do
			params.FilterDescendantsInstances = filterList
			local hit = Workspace:Raycast(focusPos, rayVec, params)
			if not hit then
				return true, totalLen
			end
			local hitPart = hit.Instance
			if
				not hitPart.CanCollide
				or hitPart.Transparency >= 0.70
				or hitPart.Material == Enum.Material.ForceField
			then
				table.insert(filterList, hitPart)
			else
				return false, (hit.Position - focusPos).Magnitude
			end
		end
		return true, totalLen
	end

	-- Hysteresis: if preferredAngleDeg is still completely unobstructed, keep it stable!
	for _, candDeg in ipairs(ALIEN_HERO_CANDIDATE_ANGLES_DEG) do
		if math.abs(candDeg - preferredAngleDeg) <= 1.0 then
			local prefDir = rotateHorizontalXZ(cleanDir, math.rad(preferredAngleDeg))
			local prefPos = Vector3.new(focusPos.X + prefDir.X * dist, camY, focusPos.Z + prefDir.Z * dist)
			local clearPref, _ = checkLineOfSight(prefPos)
			if clearPref then
				return prefPos, preferredAngleDeg
			end
			break
		end
	end

	local bestClearance = -1.0
	local bestFallbackPos = Vector3.new(focusPos.X + cleanDir.X * dist, camY, focusPos.Z + cleanDir.Z * dist)
	local bestFallbackDeg = 0

	for _, deg in ipairs(ALIEN_HERO_CANDIDATE_ANGLES_DEG) do
		local candDir = rotateHorizontalXZ(cleanDir, math.rad(deg))
		local candPos = Vector3.new(focusPos.X + candDir.X * dist, camY, focusPos.Z + candDir.Z * dist)
		local isClear, clearDist = checkLineOfSight(candPos)
		if isClear then
			return candPos, deg
		end
		if clearDist > bestClearance then
			bestClearance = clearDist
			local safePullDist = math.max(14.0, clearDist - 2.0)
			bestFallbackPos = Vector3.new(
				focusPos.X + candDir.X * safePullDist,
				camY,
				focusPos.Z + candDir.Z * safePullDist
			)
			bestFallbackDeg = deg
		end
	end

	return bestFallbackPos, bestFallbackDeg
end

local function isAirborneAlienModel(alienModel: Model, groundY: number): boolean
	local upName = string.upper(alienModel.Name)
	if
		string.find(upName, "SAUCER", 1, true) ~= nil
		or string.find(upName, "GUNSHIP", 1, true) ~= nil
		or string.find(upName, "UFO", 1, true) ~= nil
		or string.find(upName, "DRONE", 1, true) ~= nil
	then
		return true
	end
	local bbCF, _ = getAlienFramingBounds(alienModel)
	return (bbCF.Position.Y > groundY + 8.5)
end

local function findNearbyLiveAlienModel(
	centerPos: Vector3,
	maxHorizRadius: number,
	requireBoss: boolean,
	archetypeHint: string?
): Model?
	local bestScore = math.huge
	local bestModel: Model? = nil
	local upHint = if archetypeHint and archetypeHint ~= "" then string.upper(archetypeHint) else ""

	for _, tagged in ipairs(CollectionService:GetTagged("AlienMonster")) do
		if tagged:IsA("Model") and tagged.Parent ~= nil and tagged:GetAttribute("Destroyed") ~= true then
			local isBossCandidate = (tagged:GetAttribute("IsBoss") == true)
				or (string.find(tagged.Name, "Boss", 1, true) ~= nil)
			local isMarked = (tagged:GetAttribute("IsMissionMarkedTarget") == true)
				or CollectionService:HasTag(tagged, "MissionMarkedTarget")
			if (not requireBoss) or isBossCandidate then
				local bbCF, _ = getAlienFramingBounds(tagged)
				local p = bbCF.Position
				local flatD = Vector3.new(p.X - centerPos.X, 0, p.Z - centerPos.Z).Magnitude
				if flatD <= maxHorizRadius then
					local score = flatD
					if upHint ~= "" and string.find(string.upper(tagged.Name), upHint, 1, true) ~= nil then
						score -= 60.0
					end
					if isBossCandidate then
						score -= 30.0
					elseif isMarked then
						score -= 15.0
					end
					if score < bestScore then
						bestScore = score
						bestModel = tagged
					end
				end
			end
		end
	end
	return bestModel
end

--------------------------------------------------------------------------------
-- 7C. SMOOTH 4.2-SECOND FRONTLINE ARRIVAL MINI-CUTSCENE ON SQUAD DEPLOY
--     Frames the actual arriving Wave 1 alien scout at `FOV = 70` using live
--     `GetBoundingBox()` + unobstructed 6-angle `Workspace:Raycast` hero angle!
--------------------------------------------------------------------------------
startFrontlineArrivalMiniCutscene = function()
	if localPlayer:GetAttribute("HomeMenuActive") == true or localPlayer:GetAttribute("InCommandLobby") == true then
		return
	end
	if cutsceneActive then
		return
	end

	pcall(function()
		RunService:UnbindFromRenderStep(CUTSCENE_BIND_NAME)
	end)

	hideEmotePillImmediate()
	hideTacticalRadioImmediate()
	stopAllCutsceneSounds()
	restorePreparedStage()

	local fxFolder = Instance.new("Folder")
	fxFolder.Name = "WODTempFrontlineArrivalFX"
	fxFolder.Parent = Workspace
	tempCutsceneFolder = fxFolder

	local gY = resolveGrandAvenueGroundY(fxFolder)
	local scoutPodPos = Vector3.new(2.2, gY, -44.0)
	local arrivalFadeParts: { [BasePart]: number } = {}

	-- Crashed Alien Scout Pod & Smoking Impact Rim ahead on Grand Central Avenue
	local craterMesh = cloneMeshTemplate("Alien_CrashPodCrater")
	local craterPart: BasePart
	if craterMesh then
		craterMesh.Name = "FrontlineScoutCrater"
		craterMesh.Size = Vector3.new(8.8, 1.4, 8.8)
		craterMesh.CFrame = CFrame.new(scoutPodPos + Vector3.new(0, 0.45, 0))
		craterMesh.Parent = fxFolder
		craterPart = craterMesh
	else
		craterPart = makeSimplePart(
			fxFolder,
			"FrontlineScoutCrater",
			Vector3.new(0.8, 8.4, 8.4),
			CFrame.new(scoutPodPos + Vector3.new(0, 0.20, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(32, 36, 42),
			Enum.Material.Slate,
			0.12,
			Enum.PartType.Cylinder
		)
	end
	arrivalFadeParts[craterPart] = craterPart.Transparency

	local podMesh = cloneMeshTemplate("Alien_ArmoredDropPod") or cloneMeshTemplate("UFO_ScoutSaucer")
	local podPart: BasePart
	if podMesh then
		podMesh.Name = "FrontlineCrashedScoutPod"
		podMesh.Size = Vector3.new(4.8, 4.4, 4.8)
		podMesh.CFrame = CFrame.new(scoutPodPos + Vector3.new(0, 1.85, 0))
			* CFrame.Angles(math.rad(19), math.rad(28), math.rad(-14))
		podMesh.Parent = fxFolder
		podPart = podMesh
	else
		podPart = makeSimplePart(
			fxFolder,
			"FrontlineCrashedScoutPod",
			Vector3.new(4.2, 4.4, 4.2),
			CFrame.new(scoutPodPos + Vector3.new(0, 1.85, 0)) * CFrame.Angles(math.rad(19), math.rad(28), math.rad(-14)),
			Color3.fromRGB(42, 48, 60),
			Enum.Material.Metal,
			0,
			Enum.PartType.Ball
		)
	end
	arrivalFadeParts[podPart] = podPart.Transparency

	local scoutSmoke = Instance.new("ParticleEmitter")
	scoutSmoke.Name = "FrontlinePodSmoke"
	scoutSmoke.Rate = 12
	scoutSmoke.Lifetime = NumberRange.new(1.2, 2.0)
	scoutSmoke.Speed = NumberRange.new(2.0, 4.2)
	scoutSmoke.SpreadAngle = Vector2.new(22, 22)
	scoutSmoke.Color = ColorSequence.new(Color3.fromRGB(54, 58, 66), Color3.fromRGB(24, 28, 34))
	scoutSmoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.1),
		NumberSequenceKeypoint.new(1, 3.4),
	})
	scoutSmoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	scoutSmoke.Parent = podPart

	-- Animated 3D Showcase Alien Scout fallback right beside the pod (used ONLY until a live Workspace AlienMonster replicates!)
	local showcaseAlien, showcaseRoar, showcaseParts, showcaseStalk, _, showcaseTail, showcaseTailC0 =
		buildCutsceneUnfoldingGoliath(fxFolder, false)
	showcaseAlien.Name = "FrontlineShowcaseScoutAlien"
	local showcaseSpawnPos = Vector3.new(scoutPodPos.X - 2.6, gY + 3.2, scoutPodPos.Z + 3.2)
	showcaseAlien:PivotTo(CFrame.lookAt(showcaseSpawnPos, Vector3.new(0, gY + 3.2, 16.0)))
	if showcaseStalk then
		pcall(function()
			showcaseStalk:Play(0.12, 0.90, 0.92)
		end)
	end
	if showcaseRoar then
		task.delay(0.85, function()
			if showcaseAlien.Parent then
				pcall(function()
					showcaseRoar:Play(0.18, 0.86, 0.90)
				end)
			end
		end)
	end

	local duration = 4.2
	cutsceneRunToken += 1
	local myRunToken = cutsceneRunToken
	cutsceneActive = true
	cutsceneKind = "FRONTLINE_ARRIVAL"
	cutsceneStartedAt = os.clock()

	localPlayer:SetAttribute("StoryCutscenePlaying", true)
	localPlayer:SetAttribute("WODIntroCamActive", true)

	activeSkipLabelMode = "SHORT"
	skipBtnLabel.Text = resolveSkipButtonPrompt()
	skipIntroBtn.Visible = false
	task.delay(0.05, function()
		if cutsceneActive and cutsceneRunToken == myRunToken then
			skipIntroBtn.Visible = true
		end
	end)

	cinemaCrossfadeVeil.BackgroundTransparency = 1
	setCinemaCaption(
		"DEFEND",
		"CHAPTER 1  -  GRAND CENTRAL AVENUE",
		COL_AMBER_PRIMARY,
		COL_TEXT_WHITE,
		410,
		"FRONTLINE DEPLOYMENT  |  LEO CITY DEFENSE",
		"Alien vanguard spotted ahead -- lock onto the arriving alien!"
	)
	cutsceneLayer.Visible = true
	playHeroicCallToArmsSting()

	-- Guaranteed wall-clock 4.9s failsafe unbind
	task.delay(duration + 0.70, function()
		if cutsceneActive and cutsceneRunToken == myRunToken then
			cleanupCutscene(false)
		end
	end)

	local startClock = os.clock()
	local lastBeatClock = startClock
	local chosenHeroAngleDeg = 0
	local smoothedCamPos: Vector3? = nil
	local smoothedAimPos: Vector3? = nil
	local smoothedFocusPos: Vector3? = nil

	local function stepFrontlineArrival()
		if not cutsceneActive or cutsceneRunToken ~= myRunToken then
			pcall(function()
				RunService:UnbindFromRenderStep(CUTSCENE_BIND_NAME)
			end)
			return
		end

		local now = os.clock()
		local dt = math.clamp(now - lastBeatClock, 0, 0.1)
		lastBeatClock = now
		local elapsed = now - startClock

		if elapsed >= 0.05 and not skipIntroBtn.Visible then
			skipIntroBtn.Visible = true
		end

		if elapsed >= duration then
			cleanupCutscene(false)
			return
		end

		local veilAlpha = if elapsed < 0.15 then (1.0 - smoothStep(elapsed / 0.15)) * 0.16 else 0.0
		cinemaCrossfadeVeil.BackgroundTransparency = 1.0 - veilAlpha

		-- Dynamically locate the actual live Wave 1 / frontline AlienMonster in Workspace every frame!
		local liveAlien = findNearbyLiveAlienModel(scoutPodPos, 145.0, false, nil)
		local fadePropsU = smoothStep(math.clamp((elapsed - (duration - 0.55)) / 0.50, 0, 1))
		if fadePropsU > 0.05 and scoutSmoke.Enabled then
			scoutSmoke.Enabled = false
		end
		for part, baseTrans in pairs(arrivalFadeParts) do
			if part.Parent then
				part.Transparency = baseTrans + (1.0 - baseTrans) * fadePropsU
			end
		end

		-- Hide fallback showcase alien immediately when a live Workspace AlienMonster is present!
		local useLiveAlien = (liveAlien ~= nil and liveAlien.Parent ~= nil)
		for part, baseTrans in pairs(showcaseParts) do
			if part.Parent then
				part.Transparency = if useLiveAlien then 1.0 else (baseTrans + (1.0 - baseTrans) * fadePropsU)
			end
		end
		if not useLiveAlien and showcaseAlien.Parent then
			local stalkAdvance = smoothStep(math.clamp(elapsed / duration, 0, 1)) * 2.8
			local curShowPos = showcaseSpawnPos + Vector3.new(0, 0, stalkAdvance)
			showcaseAlien:PivotTo(CFrame.lookAt(curShowPos, Vector3.new(0, curShowPos.Y, 18.0)))
			if showcaseTail and showcaseTail.Parent then
				local tailYaw = math.sin(elapsed * 5.4) * math.rad(18.0)
				showcaseTail.C0 = CFrame.new(showcaseTailC0.Position)
					* CFrame.Angles(-math.rad(16), tailYaw, 0)
					* showcaseTailC0.Rotation
			end
		end

		local targetAlien: Model = if useLiveAlien then (liveAlien :: Model) else showcaseAlien
		local focusPos, aimPos, _, dist, elevY = computeAlienFramingTargets(targetAlien)

		local char = localPlayer.Character
		local hrp = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil
		local playerRef = if hrp and hrp.Position.Y < 80.0 then hrp.Position else Vector3.new(0, gY + 3.0, 16.0)
		local toPlayerXZ = horizontalUnit(playerRef - focusPos, Vector3.new(0, 0, 1))

		local rawU = math.clamp(elapsed / duration, 0, 1)
		local u = smoothStep(rawU)
		-- Gentle elevated 3/4 hero orbit (+26 deg -> +10 deg toward player line) keeping alien dead-center!
		local heroSweepRad = math.rad(26.0 - 16.0 * u)
		local baseHeroDir = rotateHorizontalXZ(toPlayerXZ, heroSweepRad)

		local excludes: { Instance } = { fxFolder, targetAlien, showcaseAlien }
		if char then
			table.insert(excludes, char)
		end
		for _, taggedAlien in ipairs(CollectionService:GetTagged("AlienMonster")) do
			table.insert(excludes, taggedAlien)
		end

		local goalCamPos, resolvedDeg = resolveUnobstructedAlienCamPos(
			focusPos,
			baseHeroDir,
			dist,
			elevY + (1.0 - u) * 2.2,
			gY + 3.6,
			excludes,
			chosenHeroAngleDeg
		)
		chosenHeroAngleDeg = resolvedDeg

		if smoothedCamPos == nil or smoothedAimPos == nil or smoothedFocusPos == nil then
			smoothedCamPos = goalCamPos
			smoothedAimPos = aimPos
			smoothedFocusPos = focusPos
		else
			local camAlpha = 1.0 - math.exp(-dt * 6.5)
			local aimAlpha = 1.0 - math.exp(-dt * 11.0)
			smoothedCamPos = (smoothedCamPos :: Vector3):Lerp(goalCamPos, camAlpha)
			smoothedAimPos = (smoothedAimPos :: Vector3):Lerp(aimPos, aimAlpha)
			smoothedFocusPos = (smoothedFocusPos :: Vector3):Lerp(focusPos, aimAlpha)
		end

		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		cam.CameraType = Enum.CameraType.Scriptable
		cam.FieldOfView = 70

		local finalCamPos = smoothedCamPos :: Vector3
		local finalAimPos = smoothedAimPos :: Vector3
		if (finalAimPos - finalCamPos).Magnitude < 0.1 then
			finalAimPos = finalCamPos + Vector3.new(0, 0, -1)
		end
		local baseLookCF = CFrame.lookAt(finalCamPos, finalAimPos)
		stepCinemaRackFocus(
			cam,
			dt,
			((smoothedFocusPos :: Vector3) - finalCamPos).Magnitude,
			24.0,
			0.14,
			0.03,
			elapsed < 0.05
		)
		cam.CFrame = applyHandheldCinemaDrift(baseLookCF, now, 0.55 * (1.0 - u * 0.45))
	end

	RunService:BindToRenderStep(CUTSCENE_BIND_NAME, Enum.RenderPriority.Last.Value + 45, function()
		local ok = pcall(stepFrontlineArrival)
		if not ok then
			cleanupCutscene(false)
		end
	end)

	local hbConn: RBXScriptConnection? = nil
	hbConn = RunService.Heartbeat:Connect(function()
		if not cutsceneActive or cutsceneRunToken ~= myRunToken then
			if hbConn then
				hbConn:Disconnect()
				hbConn = nil
			end
			return
		end
		if (os.clock() - lastBeatClock) > 0.08 then
			local ok = pcall(stepFrontlineArrival)
			if not ok then
				cleanupCutscene(false)
			end
		end
	end)
end

--------------------------------------------------------------------------------
-- 8. WEIGHTY, FILMIC `6.8-SECOND` `"MothershipBossDrop"` LANDFALL CINEMA (`FOV = 70`)
--    Dynamically tracks the arriving Boss/Apex Alien's live 3D `GetBoundingBox()`
--    (including airborne `ScoutSaucer` Gunships at `Y + 15..28` & moving Titans)
--    with 6-angle `Workspace:Raycast` obstacle avoidance!
--------------------------------------------------------------------------------
local function resolveGroundYAtXZ(x: number, z: number, fallbackY: number, fxFolder: Instance): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { fxFolder }
	if localPlayer.Character then
		table.insert(exclude, localPlayer.Character)
	end
	for _, tagged in ipairs(CollectionService:GetTagged("AlienMonster")) do
		table.insert(exclude, tagged)
	end
	params.FilterDescendantsInstances = exclude
	params.IgnoreWater = true
	local hit = Workspace:Raycast(Vector3.new(x, math.max(36, fallbackY + 28), z), Vector3.new(0, -68, 0), params)
	if hit then
		return hit.Position.Y
	end
	return math.max(0.20, fallbackY - 2.5)
end

local function findNearbyLiveBossModel(centerPos: Vector3): Model?
	local bossFound = findNearbyLiveAlienModel(centerPos, 155.0, true, nil)
	if bossFound then
		return bossFound
	end
	-- Fallback: check marked mission alien targets within 95 studs if boss attribute is still replicating
	return findNearbyLiveAlienModel(centerPos, 95.0, false, nil)
end

local function startMothershipBossDropMiniMovie(payload: any)
	if cutsceneActive or isAnyBlockingShopOrMenuOpen() then
		return
	end

	local rawBossPos = Vector3.new(0, 3.2, -62)
	local bossTitle = ""
	if type(payload) == "table" then
		if typeof(payload.BossPos) == "Vector3" then
			rawBossPos = payload.BossPos
		elseif typeof(payload.TargetPos) == "Vector3" then
			rawBossPos = payload.TargetPos
		end
		if type(payload.BossName) == "string" and payload.BossName ~= "" then
			bossTitle = string.upper(payload.BossName)
		end
	elseif typeof(payload) == "Vector3" then
		rawBossPos = payload
	end

	pcall(function()
		RunService:UnbindFromRenderStep(CUTSCENE_BIND_NAME)
	end)

	hideEmotePillImmediate()
	hideTacticalRadioImmediate()
	stopAllCutsceneSounds()
	restorePreparedStage()

	local fxFolder = Instance.new("Folder")
	fxFolder.Name = "WODTempBossDropMovieFX"
	fxFolder.Parent = Workspace
	tempCutsceneFolder = fxFolder

	local groundY = resolveGroundYAtXZ(rawBossPos.X, rawBossPos.Z, rawBossPos.Y, fxFolder)
	local groundBossPos = Vector3.new(rawBossPos.X, groundY, rawBossPos.Z)

	-- Bind live Boss Model (whether already spawned or replicating shortly after PlayStoryMovie arrives!)
	local liveBossModel: Model? = nil
	local liveBossIsAirborne = false
	local liveBossParts: { BasePart } = {}
	local liveBossRoarTrack: AnimationTrack? = nil

	local function bindDiscoveredLiveBoss(candidate: Model, hideInsidePod: boolean)
		liveBossModel = candidate
		liveBossIsAirborne = isAirborneAlienModel(candidate, groundY)
		table.clear(liveBossParts)
		for _, d in ipairs(candidate:GetDescendants()) do
			if d:IsA("BasePart") and d.Transparency < 0.98 then
				if fadedStageParts[d] == nil then
					fadedStageParts[d] = d.LocalTransparencyModifier
				end
				if hideInsidePod and not liveBossIsAirborne then
					d.LocalTransparencyModifier = 1
				else
					d.LocalTransparencyModifier = 0
				end
				table.insert(liveBossParts, d)
			end
		end
		local bossHum = candidate:FindFirstChildOfClass("Humanoid")
		local bossAnim = bossHum and bossHum:FindFirstChildOfClass("Animator")
		if bossAnim then
			for _, tr in ipairs(bossAnim:GetPlayingAnimationTracks()) do
				table.insert(savedLiveBossTracks, {
					track = tr,
					origSpeed = tr.Speed,
					stopOnCleanup = false,
				})
				pcall(function()
					tr:AdjustSpeed(0.80)
				end)
			end
			local okRoar, trRoar = pcall(function()
				local a = Instance.new("Animation")
				a.AnimationId = ANIM_ALIEN_ROAR_TAUNT
				local loaded = bossAnim:LoadAnimation(a)
				a:Destroy()
				return loaded
			end)
			if okRoar and trRoar then
				trRoar.Priority = Enum.AnimationPriority.Action4
				trRoar.Looped = false
				liveBossRoarTrack = trRoar
				table.insert(savedLiveBossTracks, {
					track = trRoar,
					origSpeed = 1.0,
					stopOnCleanup = true,
				})
			end
		end
	end

	local initialBoss = findNearbyLiveBossModel(groundBossPos)
	if initialBoss then
		bindDiscoveredLiveBoss(initialBoss, true)
	end

	-- High-detail 3D Boss Showcase (with glowing weakpoint core & AlienTailWhipWeld) used only when live Boss hasn't replicated yet
	local showcaseBossModel: Model? = nil
	local showcaseBossParts: { [BasePart]: number } = {}
	local showcaseRoarTrack: AnimationTrack? = nil
	local showcaseStalkTrack: AnimationTrack? = nil
	local showcaseLeapTrack: AnimationTrack? = nil
	local showcaseTailMotor: Motor6D? = nil
	local showcaseTailOrigC0 = CFrame.identity
	if not liveBossModel then
		local builtBoss, builtRoar, builtFadeParts, builtStalk, builtLeap, builtTail, builtTailC0 =
			buildCutsceneUnfoldingGoliath(fxFolder, true)
		showcaseBossModel = builtBoss
		showcaseBossParts = builtFadeParts
		showcaseRoarTrack = builtRoar
		showcaseStalkTrack = builtStalk
		showcaseLeapTrack = builtLeap
		showcaseTailMotor = builtTail
		showcaseTailOrigC0 = builtTailC0
	end

	-- Glowing violet tractor beam connecting sky down onto groundBossPos
	local skyAnchorPos = Vector3.new(groundBossPos.X, groundY + 155, groundBossPos.Z)
	local beamLen = skyAnchorPos.Y - groundY
	local beamMid = skyAnchorPos:Lerp(groundBossPos, 0.5)
	local purpleBeam = makeSimplePart(
		fxFolder,
		"BossPurpleTractorBeam",
		Vector3.new(beamLen, 11.5, 11.5),
		CFrame.lookAt(beamMid, groundBossPos) * CFrame.Angles(0, math.rad(90), 0),
		COL_BOSS_PURPLE,
		Enum.Material.Neon,
		0.48,
		Enum.PartType.Cylinder
	)
	local beamSheath = makeSimplePart(
		fxFolder,
		"BossPurpleTractorSheath",
		Vector3.new(beamLen, 20.0, 20.0),
		CFrame.lookAt(beamMid, groundBossPos) * CFrame.Angles(0, math.rad(90), 0),
		Color3.fromRGB(132, 54, 232),
		Enum.Material.ForceField,
		0.76,
		Enum.PartType.Cylinder
	)

	-- Real 3D `Alien_ArmoredDropPod` streaking down along the violet tractor beam
	local dropPodPart = cloneMeshTemplate("Alien_ArmoredDropPod") or cloneMeshTemplate("Alien_EggPod")
	if dropPodPart then
		dropPodPart.Name = "BossOrbitalArmoredDropPod"
		dropPodPart.Size = Vector3.new(9.2, 13.4, 9.2)
		dropPodPart.Parent = fxFolder
	else
		dropPodPart = makeSimplePart(
			fxFolder,
			"BossOrbitalArmoredDropPod",
			Vector3.new(9.0, 13.0, 9.0),
			CFrame.new(skyAnchorPos),
			Color3.fromRGB(46, 42, 66),
			Enum.Material.Metal,
			0,
			Enum.PartType.Ball
		)
	end
	local resolvedDropPod = dropPodPart :: BasePart
	local podStartPos = groundBossPos + Vector3.new(0, 112, 0)
	local podLandPos = groundBossPos + Vector3.new(0, 3.0, 0)
	resolvedDropPod.CFrame = CFrame.new(podStartPos)
	if liveBossIsAirborne then
		resolvedDropPod.Transparency = 1
	end

	local podLight = Instance.new("PointLight")
	podLight.Color = COL_BOSS_PURPLE
	podLight.Range = 28
	podLight.Brightness = 2.4
	podLight.Shadows = false
	podLight.Parent = resolvedDropPod

	-- Impact Crater, Shockwave Rings, 4 Armored Pod Petals, Glowing Embers & Shockwave Dust
	local bossCrater = cloneMeshTemplate("Alien_CrashPodCrater")
	if bossCrater then
		bossCrater.Name = "BossDropImpactCrater"
		bossCrater.Size = Vector3.new(19.0, 2.6, 19.0)
		bossCrater.CFrame = CFrame.new(groundBossPos.X, -90, groundBossPos.Z)
		bossCrater.Parent = fxFolder
	else
		bossCrater = makeSimplePart(
			fxFolder,
			"BossDropImpactCrater",
			Vector3.new(1.5, 18.5, 18.5),
			CFrame.new(groundBossPos.X, -90, groundBossPos.Z) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(36, 40, 48),
			Enum.Material.Slate,
			0,
			Enum.PartType.Cylinder
		)
	end
	local resolvedBossCrater = bossCrater :: BasePart

	local landingRing = makeSimplePart(
		fxFolder,
		"BossLandingShockRing",
		Vector3.new(0.75, 10, 10),
		CFrame.new(groundBossPos + Vector3.new(0, 0.28, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		COL_BOSS_PURPLE,
		Enum.Material.Neon,
		1.0,
		Enum.PartType.Cylinder
	)
	local outerDustRing = makeSimplePart(
		fxFolder,
		"BossLandingOuterRing",
		Vector3.new(0.45, 14, 14),
		CFrame.new(groundBossPos + Vector3.new(0, 0.18, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		COL_VEX_CRIMSON,
		Enum.Material.Neon,
		1.0,
		Enum.PartType.Cylinder
	)

	local podPetals, podEmberEmitter = buildArmoredPodPetalsAndEmbers(fxFolder, groundBossPos, 1.18, COL_BOSS_PURPLE)

	local dustHost = makeSimplePart(
		fxFolder,
		"BossShockwaveDustHost",
		Vector3.new(5.2, 0.3, 5.2),
		CFrame.new(groundBossPos + Vector3.new(0, 0.45, 0)),
		Color3.fromRGB(58, 56, 68),
		Enum.Material.SmoothPlastic,
		1.0
	)
	local dustEmitter = Instance.new("ParticleEmitter")
	dustEmitter.Name = "BossImpactShockwaveDust"
	dustEmitter.Enabled = false
	dustEmitter.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(182, 122, 248)),
		ColorSequenceKeypoint.new(0.4, Color3.fromRGB(84, 78, 96)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(38, 40, 48)),
	})
	dustEmitter.LightEmission = 0.22
	dustEmitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 2.0),
		NumberSequenceKeypoint.new(0.5, 4.6),
		NumberSequenceKeypoint.new(1, 7.2),
	})
	dustEmitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(0.6, 0.65),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	dustEmitter.Lifetime = NumberRange.new(1.2, 2.0)
	dustEmitter.Rate = 32
	dustEmitter.Speed = NumberRange.new(4.0, 8.5)
	dustEmitter.SpreadAngle = Vector2.new(48, 48)
	dustEmitter.EmissionDirection = Enum.NormalId.Top
	dustEmitter.Parent = dustHost

	cutsceneRunToken += 1
	local myRunToken = cutsceneRunToken
	cutsceneActive = true
	cutsceneKind = "BOSS_DROP"
	cutsceneStartedAt = os.clock()

	localPlayer:SetAttribute("StoryCutscenePlaying", true)
	localPlayer:SetAttribute("WODIntroCamActive", true)

	local char = localPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local playerRefPos = if hrp then hrp.Position else HQ_SHELTER_CAM_POS
	local outDir = horizontalUnit(playerRefPos - groundBossPos, Vector3.new(0, 0, 1))

	activeSkipLabelMode = "SHORT"
	skipBtnLabel.Text = resolveSkipButtonPrompt()
	skipIntroBtn.Visible = true
	cinemaCrossfadeVeil.BackgroundTransparency = 0
	setCinemaCaption(
		"BOSS_DROP",
		if liveBossIsAirborne and bossTitle ~= "" then (bossTitle .. " DESCENDING!") else "ORBITAL DROP POD INBOUND...",
		COL_VEX_CRIMSON,
		COL_NEWS_BRIGHT,
		360,
		"BOSS ALERT // PRIORITY FREQ 155.0 MHz  |  ORBITAL BREACH",
		"Stand clear of the violet tractor beam -- heavy apex alien incoming!"
	)
	cutsceneLayer.Visible = true
	playBossDropThunder()

	-- Guaranteed wall-clock `7.5s` failsafe unbind
	task.delay(7.5, function()
		if cutsceneActive and cutsceneRunToken == myRunToken then
			cleanupCutscene(false)
		end
	end)

	local startClock = os.clock()
	local lastBeatClock = startClock
	local wHoldSec = 0.0
	local podSlammed = false
	local petalsOpened = false
	local showcaseStalkStarted = false
	local bossRoared = false
	local chosenHeroAngleDeg = 0
	local smoothedCamPos: Vector3? = nil
	local smoothedAimPos: Vector3? = nil
	local smoothedFocusPos: Vector3? = nil

	local function stepBossLandfallCinema()
		if not cutsceneActive or cutsceneRunToken ~= myRunToken then
			pcall(function()
				RunService:UnbindFromRenderStep(CUTSCENE_BIND_NAME)
			end)
			return
		end

		local now = os.clock()
		local dt = math.clamp(now - lastBeatClock, 0, 0.1)
		lastBeatClock = now
		local elapsed = now - startClock

		local gasHeld = (not UserInputService:GetFocusedTextBox())
			and (UserInputService:IsKeyDown(Enum.KeyCode.W) or UserInputService:IsKeyDown(Enum.KeyCode.Up))
		if gasHeld then
			wHoldSec += dt
		else
			wHoldSec = 0.0
		end
		if elapsed >= 0.90 and wHoldSec > 0.95 then
			cleanupCutscene(true)
			return
		end

		if elapsed >= 6.8 then
			cleanupCutscene(false)
			return
		end

		-- Smooth `0.38s` black entry fade-in & `0.38s` exit fade-out (continuous tracking shot, zero jarring jump-cut!)
		local veilAlpha = computeSceneCrossfadeAlpha(elapsed, {}, 6.8, 0.38, 0.38)
		cinemaCrossfadeVeil.BackgroundTransparency = 1.0 - veilAlpha

		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		cam.CameraType = Enum.CameraType.Scriptable

		-- Re-check for newly replicated live Boss Model every frame if it hadn't streamed on frame 0!
		if not liveBossModel or not liveBossModel.Parent then
			local newlyStreamed = findNearbyLiveBossModel(groundBossPos)
			if newlyStreamed then
				bindDiscoveredLiveBoss(newlyStreamed, elapsed < 2.25)
				if showcaseBossModel and showcaseBossModel.Parent then
					for part, _ in pairs(showcaseBossParts) do
						if part.Parent then
							part.Transparency = 1
						end
					end
				end
			end
		else
			liveBossIsAirborne = isAirborneAlienModel(liveBossModel, groundY)
		end

		-- Violet tractor beam pulses during descent and dissipates smoothly during emergence
		local pulse = 0.5 + 0.5 * math.sin(elapsed * 6.5)
		local beamFade = smoothStep(math.clamp((elapsed - 2.2) / 1.8, 0, 1))
		purpleBeam.Size = Vector3.new(beamLen, 10.5 + pulse * 2.2, 10.5 + pulse * 2.2)
		purpleBeam.Transparency = math.clamp(0.46 + beamFade * 0.54, 0, 1)
		beamSheath.Transparency = math.clamp(0.76 + beamFade * 0.24, 0, 1)

		-- Orbital `Alien_ArmoredDropPod` streak (`0.0s - 1.48s`) -> Slam into asphalt (hidden if Boss is an airborne Gunship/Saucer!)
		local tDrop = math.clamp(elapsed / 1.48, 0, 1)
		local podCurPos = podStartPos:Lerp(podLandPos, tDrop * tDrop)
		resolvedDropPod.CFrame = CFrame.new(podCurPos) * CFrame.Angles(0, elapsed * 0.75, 0)
		if liveBossIsAirborne then
			resolvedDropPod.Transparency = 1
			for _, bp in ipairs(liveBossParts) do
				if bp.Parent then
					bp.LocalTransparencyModifier = 0
				end
			end
		end

		if elapsed >= 1.48 and not liveBossIsAirborne then
			if not podSlammed then
				podSlammed = true
				if resolvedBossCrater:IsA("MeshPart") then
					resolvedBossCrater.CFrame = CFrame.new(groundBossPos + Vector3.new(0, 0.55, 0))
				else
					resolvedBossCrater.CFrame = CFrame.new(groundBossPos + Vector3.new(0, 0.25, 0))
						* CFrame.Angles(0, 0, math.rad(90))
				end
				dustEmitter.Enabled = true
				podEmberEmitter.Enabled = true
				pcall(function()
					podEmberEmitter:Emit(38)
					dustEmitter:Emit(20)
				end)
				task.delay(1.15, function()
					if podEmberEmitter and podEmberEmitter.Parent then
						podEmberEmitter.Enabled = false
					end
				end)
				task.delay(2.4, function()
					if dustEmitter and dustEmitter.Parent then
						dustEmitter.Enabled = false
					end
				end)
				playOrbitalDropPodImpactSFX()
			end

			local impactAge = elapsed - 1.48
			local ringU = math.clamp(impactAge / 1.55, 0, 1)
			local innerD = 10.0 + smoothStep(ringU) * 38.0
			landingRing.Size = Vector3.new(0.75, innerD, innerD)
			landingRing.Transparency = 0.18 + ringU * 0.82

			local outerU = math.clamp((impactAge - 0.12) / 1.65, 0, 1)
			local outerD = 14.0 + smoothStep(outerU) * 46.0
			outerDustRing.Size = Vector3.new(0.45, outerD, outerD)
			outerDustRing.Transparency = if impactAge < 0.12 then 1.0 else (0.28 + outerU * 0.72)
		end

		-- `2.25s - 6.8s`: Armored pod petals blow outward & Boss emerges at heavy `0.80x` speed and roars!
		if elapsed >= 2.25 or liveBossIsAirborne then
			if not petalsOpened and elapsed >= 2.25 then
				petalsOpened = true
				local emergeLabel = if bossTitle ~= "" then (bossTitle .. " EMERGES!") else "COLOSSAL BOSS EMERGING!"
				setCinemaCaption("BOSS_DROP", emergeLabel, COL_BOSS_PURPLE, COL_BOSS_TEXT, 360)
				if not liveBossIsAirborne then
					playCutsceneSound("rbxasset://sounds/metal.ogg", 0.28, 0.48, 1.2, 0.62, true)
				end
			end

			local petalU = if liveBossIsAirborne
				then 1.0
				else smoothStep(math.clamp((elapsed - 2.25) / 0.95, 0, 1))
			if not liveBossIsAirborne then
				resolvedDropPod.Transparency = petalU * 0.92
				podLight.Brightness = 2.4 * (1 - petalU * 0.65)
				for _, petal in ipairs(podPetals) do
					if petal.part.Parent then
						local radialDist = 3.0 + petalU * 9.2
						local petalY = groundY + 2.8 - petalU * 1.85
						local pitchOut = petalU * math.rad(74)
						local pPos = groundBossPos
							+ Vector3.new(petal.dir.X * radialDist, petalY - groundY, petal.dir.Z * radialDist)
						petal.part.CFrame = CFrame.new(pPos)
							* CFrame.Angles(0, petal.yawRad, 0)
							* CFrame.Angles(pitchOut, 0, 0)
					end
				end
			end

			-- Reveal live Boss cleanly as the pod opens (and slow any newly started live Boss tracks to `0.80x`!)
			for _, bp in ipairs(liveBossParts) do
				if bp.Parent then
					bp.LocalTransparencyModifier = 1.0 - petalU
				end
			end
			if liveBossModel and liveBossModel.Parent then
				local bossHum = liveBossModel:FindFirstChildOfClass("Humanoid")
				local bossAnim = bossHum and bossHum:FindFirstChildOfClass("Animator")
				if bossAnim then
					for _, tr in ipairs(bossAnim:GetPlayingAnimationTracks()) do
						if tr ~= liveBossRoarTrack and math.abs(tr.Speed - 0.80) > 0.04 then
							local alreadySaved = false
							for _, s in ipairs(savedLiveBossTracks) do
								if s.track == tr then
									alreadySaved = true
									break
								end
							end
							if not alreadySaved then
								table.insert(savedLiveBossTracks, {
									track = tr,
									origSpeed = tr.Speed,
									stopOnCleanup = false,
								})
							end
							pcall(function()
								tr:AdjustSpeed(0.80)
							end)
						end
					end
				end
			end

			-- Animate 3D Boss Showcase (when live Boss isn't present yet) striding forward with stalk/leap & AlienTailWhipWeld!
			if (not liveBossModel or not liveBossModel.Parent) and showcaseBossModel and showcaseBossModel.Parent then
				if not showcaseStalkStarted then
					showcaseStalkStarted = true
					if showcaseStalkTrack then
						pcall(function()
							showcaseStalkTrack:Play(0.18, 0.90, 0.82)
						end)
					end
				end
				local emergeAge = math.max(0, elapsed - 2.25)
				local strideDist = smoothStep(math.clamp(emergeAge / 2.35, 0, 1)) * 5.2
				local hrpY = groundY + 2.2 + 2.75 * petalU
				local roarPitch = if elapsed >= 3.05
					then math.sin(math.clamp((elapsed - 3.05) / 1.75, 0, 1) * math.pi) * math.rad(14)
					else 0
				local showcasePos = groundBossPos + outDir * strideDist + Vector3.new(0, hrpY - groundY, 0)
				showcaseBossModel:PivotTo(
					CFrame.lookAt(showcasePos, showcasePos + outDir * 12) * CFrame.Angles(roarPitch, 0, 0)
				)
				if showcaseTailMotor and showcaseTailMotor.Parent then
					local archDeg = 0.0
					if elapsed >= 2.55 and elapsed < 3.25 then
						archDeg = 48.0 * smoothStep((elapsed - 2.55) / 0.70)
					elseif elapsed >= 3.25 and elapsed < 3.55 then
						local su = smoothStep((elapsed - 3.25) / 0.30)
						archDeg = 48.0 + (-30.0 - 48.0) * su
					elseif elapsed >= 3.55 and elapsed < 4.05 then
						archDeg = -30.0 * (1.0 - smoothStep((elapsed - 3.55) / 0.50))
					end
					local tailYaw = math.sin(emergeAge * 5.8) * math.rad(18.0)
					showcaseTailMotor.C0 = CFrame.new(showcaseTailOrigC0.Position)
						* CFrame.Angles(-math.rad(archDeg), tailYaw, 0)
						* showcaseTailOrigC0.Rotation
				end
			end

			if not bossRoared and elapsed >= 3.05 then
				bossRoared = true
				if liveBossRoarTrack then
					pcall(function()
						liveBossRoarTrack:Play(0.20, 1.0, 0.80)
					end)
				end
				if showcaseRoarTrack then
					pcall(function()
						showcaseRoarTrack:Play(0.20, 0.88, 0.80)
					end)
				end
				if showcaseLeapTrack then
					pcall(function()
						showcaseLeapTrack:Play(0.18, 0.72, 0.84)
					end)
				end
				playPredatoryAlienRoarSFX()
			end
		elseif showcaseBossModel and showcaseBossModel.Parent then
			-- Keep fallback showcase positioned cleanly at landing site prior to 2.25s so bounding-box sizing is accurate!
			showcaseBossModel:PivotTo(CFrame.lookAt(groundBossPos + Vector3.new(0, 4.5, 0), groundBossPos + outDir * 12 + Vector3.new(0, 4.5, 0)))
		end

		if elapsed >= 4.8 then
			setCinemaCaption(
				"BOSS_DROP",
				"MAJOR BOSS: AIM FOR GLOWING WEAKPOINTS!",
				COL_VEX_CRIMSON,
				COL_NEWS_BRIGHT,
				418,
				"BOSS ALERT // PRIORITY FREQ 155.0 MHz  |  TARGET LOCK",
				"Shatter glowing weakpoints and armored plates to stagger the apex alien!"
			)
		end

		-- Measure actual live 3D Bounding Box of the arriving Boss/Alien EVERY frame (never fixed ground XZ!)
		local activeBossTarget: Model? = if liveBossModel and liveBossModel.Parent
			then liveBossModel
			else showcaseBossModel
		local focusPos: Vector3
		local aimPos: Vector3
		local dist: number
		local elevY: number

		if activeBossTarget then
			local bFocus, bAim, bSize, bDist, bElev = computeAlienFramingTargets(activeBossTarget)
			focusPos = bFocus
			aimPos = bAim
			dist = bDist
			elevY = bElev
			-- During initial 0..1.48s orbital pod streak (ground bosses only), track pod touchdown settling onto boss center
			if not liveBossIsAirborne and elapsed < 1.48 then
				local podTrackBlend = smoothStep(elapsed / 1.48)
				local podLeadY = math.clamp(podCurPos.Y * 0.42, bFocus.Y, bFocus.Y + 14.0)
				local blendedY = podLeadY + (bFocus.Y - podLeadY) * podTrackBlend
				focusPos = Vector3.new(
					groundBossPos.X + (bFocus.X - groundBossPos.X) * podTrackBlend,
					blendedY,
					groundBossPos.Z + (bFocus.Z - groundBossPos.Z) * podTrackBlend
				)
				aimPos = focusPos - Vector3.new(0, bSize.Y * 0.06, 0)
			end
		else
			focusPos = groundBossPos + Vector3.new(0, 5.5, 0)
			aimPos = focusPos - Vector3.new(0, 0.6, 0)
			dist = 34.0
			elevY = 7.5
		end

		-- Flattering elevated 3/4 hero angle sweeping gently (+24 deg -> -10 deg) with 6-angle Raycast obstacle avoidance!
		local liveChar = localPlayer.Character
		local liveHrp = if liveChar then (liveChar:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil
		local livePlayerPos = if liveHrp then liveHrp.Position else playerRefPos
		local toPlayerDir = horizontalUnit(livePlayerPos - focusPos, outDir)
		local orbitProgress = smoothStep(math.clamp(elapsed / 6.8, 0, 1))
		local baseHeroDir = rotateHorizontalXZ(toPlayerDir, math.rad(24.0 - 34.0 * orbitProgress))

		local excludes: { Instance } = { fxFolder }
		if activeBossTarget then
			table.insert(excludes, activeBossTarget)
		end
		if showcaseBossModel then
			table.insert(excludes, showcaseBossModel)
		end
		if liveChar then
			table.insert(excludes, liveChar)
		end
		for _, taggedAlien in ipairs(CollectionService:GetTagged("AlienMonster")) do
			table.insert(excludes, taggedAlien)
		end

		local goalCamPos, resolvedAngleDeg = resolveUnobstructedAlienCamPos(
			focusPos,
			baseHeroDir,
			dist,
			elevY,
			groundY + 3.8,
			excludes,
			chosenHeroAngleDeg
		)
		chosenHeroAngleDeg = resolvedAngleDeg

		if smoothedCamPos == nil or smoothedAimPos == nil or smoothedFocusPos == nil then
			smoothedCamPos = goalCamPos
			smoothedAimPos = aimPos
			smoothedFocusPos = focusPos
		else
			local camAlpha = 1.0 - math.exp(-dt * 6.8)
			local aimAlpha = 1.0 - math.exp(-dt * 12.0)
			smoothedCamPos = (smoothedCamPos :: Vector3):Lerp(goalCamPos, camAlpha)
			smoothedAimPos = (smoothedAimPos :: Vector3):Lerp(aimPos, aimAlpha)
			smoothedFocusPos = (smoothedFocusPos :: Vector3):Lerp(focusPos, aimAlpha)
		end

		local finalCamPos = smoothedCamPos :: Vector3
		local finalAimPos = smoothedAimPos :: Vector3
		if (finalAimPos - finalCamPos).Magnitude < 0.1 then
			finalAimPos = finalCamPos + Vector3.new(0, 0, -1)
		end
		local heroLookCF = CFrame.lookAt(finalCamPos, finalAimPos)

		-- Natural wide-medium cinematic FOV = 70 (never narrow 35-48 telephoto!)
		cam.FieldOfView = 70
		stepCinemaRackFocus(
			cam,
			dt,
			((smoothedFocusPos :: Vector3) - finalCamPos).Magnitude,
			22.0,
			0.18,
			0.04,
			elapsed < 0.05
		)
		local slamPos = Vector3.zero
		local slamRot = CFrame.identity
		if not liveBossIsAirborne then
			slamPos, slamRot = computeHarmonicImpactShake(elapsed - 1.48, 0.16, 0.70, 3.4, 13.0)
		end
		local roarPos, roarRot = computeHarmonicImpactShake(elapsed - 3.08, 0.09, 0.42, 2.7, 16.5)
		captionStroke.Thickness = 1.5 + pulse * 0.35
		local driftedCF = applyHandheldCinemaDrift(heroLookCF, now, 0.85)
		cam.CFrame = (driftedCF + slamPos + roarPos) * slamRot * roarRot
	end

	RunService:BindToRenderStep(CUTSCENE_BIND_NAME, Enum.RenderPriority.Last.Value + 45, function()
		local ok = pcall(stepBossLandfallCinema)
		if not ok then
			cleanupCutscene(false)
		end
	end)

	local hbConn: RBXScriptConnection? = nil
	hbConn = RunService.Heartbeat:Connect(function()
		if not cutsceneActive or cutsceneRunToken ~= myRunToken then
			if hbConn then
				hbConn:Disconnect()
				hbConn = nil
			end
			return
		end
		if (os.clock() - lastBeatClock) > 0.08 then
			local ok = pcall(stepBossLandfallCinema)
			if not ok then
				cleanupCutscene(false)
			end
		end
	end)
end

--------------------------------------------------------------------------------
-- 8B. SPECIES ARRIVAL SHOWCASE, `MothershipFinaleIntro` (`6.2s`) & `Wave10VictoryFinale` (`8.5s`)
--     Every arriving alien / finale boss frames live `GetBoundingBox()` at `FOV = 70`
--     with unobstructed 6-angle `Workspace:Raycast` hero framing!
--------------------------------------------------------------------------------
local VICTORY_FINALE_CUT_SPECS = {
	{ time = 3.0, halfWindow = 0.38 },
	{ time = 5.8, halfWindow = 0.38 },
}

local function getPlayerStreetReference(): (Vector3, Vector3)
	local vehRoot = findPlayerLiveVehicleRoot()
	local char = localPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local refPart = vehRoot or hrp
	if refPart then
		local fwd = horizontalUnit(refPart.CFrame.LookVector, Vector3.new(0, 0, -1))
		return Vector3.new(refPart.Position.X, math.max(0.4, refPart.Position.Y - 1.5), refPart.Position.Z), fwd
	end
	return Vector3.new(0, 0.4, 18), Vector3.new(0, 0, -1)
end

local function resolveSkyMothershipWorldPos(): (Vector3, Instance?)
	local serverMothership = Workspace:FindFirstChild("LeoCityAlienMothership")
	if serverMothership then
		if serverMothership:IsA("BasePart") then
			return serverMothership.Position, serverMothership
		elseif serverMothership:IsA("Model") and serverMothership:FindFirstChildWhichIsA("BasePart", true) ~= nil then
			return serverMothership:GetPivot().Position, serverMothership
		end
	end
	return Vector3.new(0, 245, -290), nil
end

local function playVictoryCelebrationFanfare()
	playCutsceneSound("rbxasset://sounds/bass.mp3", 0.45, 0.62, 1.8, 0.78, true)
	local notes = { 1.00, 1.26, 1.50, 2.00 }
	for i, spd in ipairs(notes) do
		task.delay((i - 1) * 0.16, function()
			playCutsceneSound("rbxasset://sounds/electronicpingshort.wav", 0.28, spd, 0.55, 1.0, true)
		end)
	end
end

local function buildSpeciesShowcaseFallbackModel(
	fxFolder: Instance,
	archetypeHint: string,
	groundOrigin: Vector3,
	faceDir: Vector3
): (Model, { [BasePart]: number })
	local up = string.upper(archetypeHint)
	local fadeMap: { [BasePart]: number } = {}
	if string.find(up, "SAUCER", 1, true) ~= nil or string.find(up, "GUNSHIP", 1, true) ~= nil or string.find(up, "UFO", 1, true) ~= nil then
		local m = Instance.new("Model")
		m.Name = "ShowcaseArrivingScoutSaucer"
		local hoverPos = groundOrigin + Vector3.new(0, 15.0, 0)
		local ufoPart = cloneMeshTemplate("UFO_TacticalGunship") or cloneMeshTemplate("UFO_ScoutSaucer")
		local hull: BasePart
		if ufoPart then
			ufoPart.Name = "UFO_TacticalGunship"
			ufoPart.Size = Vector3.new(15.5, 6.0, 15.0)
			ufoPart.CFrame = CFrame.lookAt(hoverPos, hoverPos + faceDir * 10)
			ufoPart.Parent = m
			hull = ufoPart
		else
			hull = makeSimplePart(
				m,
				"UFO_TacticalGunship",
				Vector3.new(4.8, 15.5, 15.5),
				CFrame.new(hoverPos) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(58, 66, 82),
				Enum.Material.Metal,
				0,
				Enum.PartType.Cylinder
			)
		end
		m.PrimaryPart = hull
		fadeMap[hull] = hull.Transparency
		local core = makeSimplePart(
			m,
			"SaucerPlasmaCore",
			Vector3.new(5.4, 2.4, 5.4),
			CFrame.new(hoverPos - Vector3.new(0, 1.8, 0)),
			COL_ALIEN_GREEN,
			Enum.Material.Neon,
			0.08,
			Enum.PartType.Ball
		)
		fadeMap[core] = core.Transparency
		m.Parent = fxFolder
		return m, fadeMap
	elseif string.find(up, "SPIDER", 1, true) ~= nil or string.find(up, "ARACHNID", 1, true) ~= nil then
		local m = Instance.new("Model")
		m.Name = "ShowcaseArrivingBioSpider"
		local spiderPos = groundOrigin + Vector3.new(0, 2.8, 0)
		local spMesh = cloneMeshTemplate("Alien_ArachnidStalkerMesh") or cloneMeshTemplate("Alien_BioSpider")
		local body: BasePart
		if spMesh then
			spMesh.Name = "Alien_ArachnidStalkerMesh"
			spMesh.Size = Vector3.new(7.4, 4.6, 8.2)
			spMesh.CFrame = CFrame.lookAt(spiderPos, spiderPos + faceDir * 10)
			spMesh.Parent = m
			body = spMesh
		else
			body = makeSimplePart(
				m,
				"Alien_ArachnidStalkerMesh",
				Vector3.new(6.6, 4.0, 7.2),
				CFrame.lookAt(spiderPos, spiderPos + faceDir * 10),
				Color3.fromRGB(38, 44, 56),
				Enum.Material.SmoothPlastic,
				0,
				Enum.PartType.Ball
			)
		end
		m.PrimaryPart = body
		fadeMap[body] = body.Transparency
		m.Parent = fxFolder
		return m, fadeMap
	end

	local builtRig, builtRoar, builtFade, builtStalk, _, _, _ = buildCutsceneUnfoldingGoliath(fxFolder, true)
	builtRig.Name = "ShowcaseArrivingApexAlien"
	builtRig:PivotTo(CFrame.lookAt(groundOrigin + Vector3.new(0, 4.6, 0), groundOrigin + faceDir * 12 + Vector3.new(0, 4.6, 0)))
	if builtStalk then
		pcall(function()
			builtStalk:Play(0.12, 0.90, 0.85)
		end)
	end
	if builtRoar then
		task.delay(0.95, function()
			if builtRig.Parent then
				pcall(function()
					builtRoar:Play(0.18, 0.88, 0.84)
				end)
			end
		end)
	end
	return builtRig, builtFade
end

local function startSpeciesOrFinaleStoryMovie(movieId: string, payload: any)
	local isSpeciesDebut = (string.sub(movieId, 1, 13) == "SpeciesDebut_")
	local isExplicitAlienArrival = (movieId == "NewAlienArrival" or movieId == "AlienArrival")
	local hasShowcaseTargetPayload = type(payload) == "table"
		and (
			payload.ForceCinema == true
			or payload.ShowCamera == true
			or typeof(payload.TargetPos) == "Vector3"
			or typeof(payload.FocusPos) == "Vector3"
			or typeof(payload.BossPos) == "Vector3"
			or (typeof(payload.AlienModel) == "Instance" and payload.AlienModel:IsA("Model"))
		)

	-- Passive SpeciesDebut_* calls with no target payload route non-blockingly to Tactical Radio
	if isSpeciesDebut and not hasShowcaseTargetPayload then
		routeSpeciesDebutToTacticalRadio(movieId)
		return
	end

	local isVictory = (movieId == "Wave10VictoryFinale")
	local isAlienArrivalShowcase = (movieId == "MothershipFinaleIntro") or isSpeciesDebut or isExplicitAlienArrival
	if localPlayer:GetAttribute("HomeMenuActive") == true then
		return
	end

	if not isVictory then
		if cutsceneActive or isAnyBlockingShopOrMenuOpen() then
			if not cutsceneActive then
				if isSpeciesDebut then
					routeSpeciesDebutToTacticalRadio(movieId)
				elseif movieId == "MothershipFinaleIntro" then
					queueTacticalRadioTransmission(
						"CHIEF SPARKS // RADIO",
						"Final Overlord Mothership descending -- save Leo's City!",
						"AMBER",
						4.8
					)
					showGameplayEmotePill("MOTHERSHIP_FINALE")
				end
			end
			return
		end
	else
		if cutsceneActive and (cutsceneKind == "VICTORY" or cutsceneKind == "OPENING") then
			return
		end
	end

	pcall(function()
		RunService:UnbindFromRenderStep(CUTSCENE_BIND_NAME)
	end)

	hideEmotePillImmediate()
	hideTacticalRadioImmediate()
	stopAllCutsceneSounds()
	restorePreparedStage()

	local fxFolder = Instance.new("Folder")
	fxFolder.Name = "WODTempFinaleOrVictoryFX"
	fxFolder.Parent = Workspace
	tempCutsceneFolder = fxFolder

	local duration = if isVictory then 8.5 elseif (isSpeciesDebut or isExplicitAlienArrival) then 4.4 else 6.2
	local followUpPillKind = if isVictory
		then "VICTORY"
		elseif movieId == "SpeciesDebut_BioSpider" then "BIO_SPIDER"
		elseif movieId == "SpeciesDebut_ScoutSaucer" then "SCOUT_SAUCER"
		elseif movieId == "SpeciesDebut_GoliathBrute" or movieId == "SpeciesDebut_CyberMech" then "GOLIATH_BRUTE"
		else "MOTHERSHIP_FINALE"
	local playerBase, playerFwd = getPlayerStreetReference()

	local mothershipPos, liveMothership = resolveSkyMothershipWorldPos()
	local finaleBeamW: BasePart? = nil
	local finaleBeamE: BasePart? = nil
	local finaleHalo: BasePart? = nil

	local arrivalArchetype = ""
	local explicitAlienModel: Model? = nil
	local arrivalGroundOrigin = playerBase + playerFwd * 48.0
	if type(payload) == "table" then
		if typeof(payload.AlienModel) == "Instance" and payload.AlienModel:IsA("Model") then
			explicitAlienModel = payload.AlienModel
		end
		if type(payload.Archetype) == "string" and payload.Archetype ~= "" then
			arrivalArchetype = payload.Archetype
		end
		local rawTarget = if typeof(payload.BossPos) == "Vector3"
			then payload.BossPos
			elseif typeof(payload.TargetPos) == "Vector3" then payload.TargetPos
			elseif typeof(payload.FocusPos) == "Vector3" then payload.FocusPos
			else nil
		if rawTarget then
			local gy = resolveGroundYAtXZ(rawTarget.X, rawTarget.Z, rawTarget.Y, fxFolder)
			arrivalGroundOrigin = Vector3.new(rawTarget.X, gy, rawTarget.Z)
		end
	end
	if arrivalArchetype == "" and isSpeciesDebut then
		arrivalArchetype = string.sub(movieId, 14)
	elseif arrivalArchetype == "" and movieId == "MothershipFinaleIntro" then
		arrivalArchetype = "OverlordTitanBoss"
	end

	local arrivalShowcaseFallback: Model? = nil
	local arrivalShowcaseFadeParts: { [BasePart]: number } = {}

	local victoryTargetMothership: Instance? = nil
	local victoryRingCyan: BasePart? = nil
	local victoryRingGold: BasePart? = nil
	local victoryCoreFlash: BasePart? = nil
	local victoryChampionHalo: BasePart? = nil

	if isAlienArrivalShowcase then
		local toPlayerDir = horizontalUnit(playerBase - arrivalGroundOrigin, Vector3.new(0, 0, 1))
		local builtShowcase, builtFade =
			buildSpeciesShowcaseFallbackModel(fxFolder, arrivalArchetype, arrivalGroundOrigin, toPlayerDir)
		arrivalShowcaseFallback = builtShowcase
		arrivalShowcaseFadeParts = builtFade

		if movieId == "MothershipFinaleIntro" then
			if not liveMothership then
				local skyUfo = cloneMeshTemplate("UFO_AlienMothership")
				if skyUfo then
					skyUfo.Name = "TempFinaleMothership"
					skyUfo.Size = Vector3.new(145, 48, 145)
					skyUfo.CFrame = CFrame.new(mothershipPos)
					skyUfo.Parent = fxFolder
				end
			end
			local beamLen = math.max(120, mothershipPos.Y - arrivalGroundOrigin.Y)
			local midY = arrivalGroundOrigin.Y + beamLen * 0.5
			finaleBeamW = makeSimplePart(
				fxFolder,
				"TwinVoidBeamWest",
				Vector3.new(beamLen, 14, 14),
				CFrame.new(arrivalGroundOrigin.X - 20, midY, arrivalGroundOrigin.Z - 14) * CFrame.Angles(0, 0, math.rad(90)),
				COL_BOSS_PURPLE,
				Enum.Material.Neon,
				0.36,
				Enum.PartType.Cylinder
			)
			finaleBeamE = makeSimplePart(
				fxFolder,
				"TwinVoidBeamEast",
				Vector3.new(beamLen, 14, 14),
				CFrame.new(arrivalGroundOrigin.X + 20, midY, arrivalGroundOrigin.Z - 14) * CFrame.Angles(0, 0, math.rad(90)),
				COL_VEX_CRIMSON,
				Enum.Material.Neon,
				0.38,
				Enum.PartType.Cylinder
			)
			finaleHalo = makeSimplePart(
				fxFolder,
				"OverlordVoidCrownHalo",
				Vector3.new(0.8, 32, 32),
				CFrame.new(arrivalGroundOrigin + Vector3.new(0, 0.25, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				COL_BOSS_PURPLE,
				Enum.Material.Neon,
				0.28,
				Enum.PartType.Cylinder
			)
			setCinemaCaption("BOSS_DROP", "FINAL WAVE: OVERLORD TITAN ARRIVES!", COL_BOSS_PURPLE, COL_BOSS_TEXT, 396)
			playBossDropThunder()
		else
			local speciesTitle = if type(payload) == "table" and type(payload.SpeciesName) == "string" and payload.SpeciesName ~= ""
				then (string.upper(payload.SpeciesName) .. " DETECTED!")
				elseif string.find(string.upper(arrivalArchetype), "SAUCER", 1, true) ~= nil
				then "FLYING ALIEN SAUCER OVERHEAD!"
				elseif string.find(string.upper(arrivalArchetype), "SPIDER", 1, true) ~= nil
				then "FAST BIO-SPIDER SWARM ARRIVING!"
				elseif string.find(string.upper(arrivalArchetype), "GOLIATH", 1, true) ~= nil
				then "ARMORED GOLIATH BRUTE LANDED!"
				else "NEW ALIEN VANGUARD ARRIVING!"
			setCinemaCaption("UFO_NEWS", speciesTitle, COL_DEFEND_CYAN, COL_DEFEND_TEXT, 388)
			playBossFightAlertSting()
		end
	elseif movieId == "Wave10VictoryFinale" then
		if liveMothership then
			local beamMap: { [BasePart]: number } = {}
			for _, d in ipairs(liveMothership:GetDescendants()) do
				if d:IsA("BasePart") and string.find(d.Name, "TractorBeam", 1, true) ~= nil then
					beamMap[d] = d.LocalTransparencyModifier
					d.LocalTransparencyModifier = 1
				end
			end
			activeMothershipRestore = {
				inst = liveMothership,
				origPivot = getInstancePivot(liveMothership, CFrame.new(mothershipPos)),
				beamParts = beamMap,
			}
			victoryTargetMothership = liveMothership
		else
			local skyUfo = cloneMeshTemplate("UFO_AlienMothership")
			if skyUfo then
				skyUfo.Name = "TempVictoryMothership"
				skyUfo.Size = Vector3.new(145, 48, 145)
				skyUfo.CFrame = CFrame.new(mothershipPos)
				skyUfo.Parent = fxFolder
				victoryTargetMothership = skyUfo
			else
				victoryTargetMothership = makeSimplePart(
					fxFolder,
					"TempVictoryMothership",
					Vector3.new(28, 140, 140),
					CFrame.new(mothershipPos) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(52, 60, 78),
					Enum.Material.Metal,
					0,
					Enum.PartType.Cylinder
				)
			end
		end

		victoryRingCyan = makeSimplePart(
			fxFolder,
			"VictoryShockRingCyan",
			Vector3.new(2.2, 42, 42),
			CFrame.new(mothershipPos) * CFrame.Angles(0, 0, math.rad(90)),
			COL_DEFEND_CYAN,
			Enum.Material.Neon,
			0.18,
			Enum.PartType.Cylinder
		)
		victoryRingGold = makeSimplePart(
			fxFolder,
			"VictoryShockRingGold",
			Vector3.new(2.6, 30, 30),
			CFrame.new(mothershipPos) * CFrame.Angles(0, 0, math.rad(90)),
			COL_GOLD,
			Enum.Material.Neon,
			0.15,
			Enum.PartType.Cylinder
		)
		victoryCoreFlash = makeSimplePart(
			fxFolder,
			"VictoryCoreFlash",
			Vector3.new(36, 36, 36),
			CFrame.new(mothershipPos),
			COL_GOLD,
			Enum.Material.Neon,
			0.22,
			Enum.PartType.Ball
		)

		for idx = 1, 6 do
			local ang = (idx / 6) * math.pi * 2
			local px = math.cos(ang) * 26
			local pz = 22 + math.sin(ang) * 26
			makeSimplePart(
				fxFolder,
				"HQVictoryBeacon_" .. tostring(idx),
				Vector3.new(44, 1.8, 1.8),
				CFrame.new(px, 22, pz) * CFrame.Angles(0, 0, math.rad(90)),
				if idx % 2 == 0 then COL_GOLD else COL_DEFEND_CYAN,
				Enum.Material.Neon,
				0.48,
				Enum.PartType.Cylinder
			)
		end

		victoryChampionHalo = makeSimplePart(
			fxFolder,
			"ChampionDefenderHalo",
			Vector3.new(0.45, 16, 16),
			CFrame.new(playerBase + Vector3.new(0, 0.25, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			COL_GOLD,
			Enum.Material.Neon,
			0.30,
			Enum.PartType.Cylinder
		)

		setCinemaCaption("VICTORY", "MOTHERSHIP DEFEATED!", COL_GOLD, COL_WARM_LUNCH_TEXT, 276)
		playVictoryCelebrationFanfare()
	end

	cutsceneRunToken += 1
	local myRunToken = cutsceneRunToken
	cutsceneActive = true
	cutsceneKind = if isVictory then "VICTORY" else "FINALE_INTRO"
	cutsceneStartedAt = os.clock()

	localPlayer:SetAttribute("StoryCutscenePlaying", true)
	localPlayer:SetAttribute("WODIntroCamActive", true)
	activeSkipLabelMode = "SHORT"
	skipBtnLabel.Text = resolveSkipButtonPrompt()
	skipIntroBtn.Visible = true
	cinemaCrossfadeVeil.BackgroundTransparency = 0
	cutsceneLayer.Visible = true

	-- Guaranteed wall-clock failsafe unbind
	task.delay(duration + 0.75, function()
		if cutsceneActive and cutsceneRunToken == myRunToken then
			cleanupCutscene(false)
		end
	end)

	local startClock = os.clock()
	local lastBeatClock = startClock
	local wHoldSec = 0.0
	local victoryShot2Sounded = false
	local victoryShot3Sounded = false
	local chosenHeroAngleDeg = 0
	local smoothedCamPos: Vector3? = nil
	local smoothedAimPos: Vector3? = nil
	local smoothedFocusPos: Vector3? = nil

	local function finishAndShowPill(skipped: boolean)
		cleanupCutscene(skipped)
		if isSpeciesDebut then
			task.defer(function()
				routeSpeciesDebutToTacticalRadio(movieId)
			end)
		elseif followUpPillKind then
			task.defer(function()
				showGameplayEmotePill(followUpPillKind)
			end)
		end
	end

	local function stepFinaleOrVictory()
		if not cutsceneActive or cutsceneRunToken ~= myRunToken then
			pcall(function()
				RunService:UnbindFromRenderStep(CUTSCENE_BIND_NAME)
			end)
			return
		end

		local now = os.clock()
		local dt = math.clamp(now - lastBeatClock, 0, 0.1)
		lastBeatClock = now
		local elapsed = now - startClock

		local gasHeld = (not UserInputService:GetFocusedTextBox())
			and (UserInputService:IsKeyDown(Enum.KeyCode.W) or UserInputService:IsKeyDown(Enum.KeyCode.Up))
		if gasHeld then
			wHoldSec += dt
		else
			wHoldSec = 0.0
		end
		if not isVictory and elapsed >= 0.85 and wHoldSec > 0.95 then
			finishAndShowPill(true)
			return
		end

		if elapsed >= duration then
			finishAndShowPill(false)
			return
		end

		local cuts = if isVictory then VICTORY_FINALE_CUT_SPECS else {}
		local veilAlpha = computeSceneCrossfadeAlpha(elapsed, cuts, duration, 0.35, 0.35)
		cinemaCrossfadeVeil.BackgroundTransparency = 1.0 - veilAlpha

		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		cam.CameraType = Enum.CameraType.Scriptable

		if isAlienArrivalShowcase then
			local u = smoothStep(elapsed / duration)
			local pulse = 0.5 + 0.5 * math.sin(elapsed * 4.5)
			if finaleBeamW then
				local w = 13 + pulse * 3.0
				finaleBeamW.Size = Vector3.new(finaleBeamW.Size.X, w, w)
				finaleBeamW.Transparency = 0.34 + (1 - pulse) * 0.14
			end
			if finaleBeamE then
				local w = 13 + (1 - pulse) * 3.0
				finaleBeamE.Size = Vector3.new(finaleBeamE.Size.X, w, w)
				finaleBeamE.Transparency = 0.34 + pulse * 0.14
			end
			if finaleHalo then
				local hd = 30 + pulse * 6
				finaleHalo.Size = Vector3.new(0.8, hd, hd)
			end
			if movieId == "MothershipFinaleIntro" and elapsed >= 3.2 then
				setCinemaCaption(
					"BOSS_DROP",
					"SHATTER THE OVERLORD - SAVE LEO'S CITY!",
					COL_BOSS_PURPLE,
					COL_BOSS_TEXT,
					404
				)
			end

			-- Dynamically locate the live arriving alien/boss in Workspace (preferring matching archetype/boss!)
			local liveArrivingAlien: Model? = if explicitAlienModel and explicitAlienModel.Parent
				then explicitAlienModel
				else findNearbyLiveAlienModel(
					arrivalGroundOrigin,
					160.0,
					movieId == "MothershipFinaleIntro",
					arrivalArchetype
				)
			if not liveArrivingAlien and movieId == "MothershipFinaleIntro" then
				liveArrivingAlien = findNearbyLiveAlienModel(arrivalGroundOrigin, 150.0, false, nil)
			end

			local useLive = (liveArrivingAlien ~= nil and liveArrivingAlien.Parent ~= nil)
			local fadeEndU = smoothStep(math.clamp((elapsed - (duration - 0.50)) / 0.45, 0, 1))
			for part, baseTrans in pairs(arrivalShowcaseFadeParts) do
				if part.Parent then
					part.Transparency = if useLive then 1.0 else (baseTrans + (1.0 - baseTrans) * fadeEndU)
				end
			end
			if not useLive and arrivalShowcaseFallback and arrivalShowcaseFallback.Parent then
				if arrivalShowcaseFallback.Name == "ShowcaseArrivingScoutSaucer" then
					local hoverBob = math.sin(elapsed * 2.4) * 0.85
					local hoverPos = arrivalGroundOrigin + Vector3.new(math.sin(elapsed * 1.1) * 1.6, 15.0 + hoverBob, 0)
					local toPlr = horizontalUnit(playerBase - hoverPos, Vector3.new(0, 0, 1))
					arrivalShowcaseFallback:PivotTo(
						CFrame.lookAt(hoverPos, hoverPos + toPlr * 10)
							* CFrame.Angles(0, 0, math.sin(elapsed * 1.6) * math.rad(4))
					)
				end
			end

			local targetAlien: Model? = if useLive then liveArrivingAlien else arrivalShowcaseFallback
			local focusPos = arrivalGroundOrigin + Vector3.new(0, 5.0, 0)
			local aimPos = focusPos - Vector3.new(0, 0.5, 0)
			local dist = 32.0
			local elevY = 7.0
			if targetAlien and targetAlien.Parent then
				local aFocus, aAim, _, aDist, aElev = computeAlienFramingTargets(targetAlien)
				focusPos = aFocus
				aimPos = aAim
				dist = aDist
				elevY = aElev
			end

			local livePlayerBase, _ = getPlayerStreetReference()
			local toPlayerXZ = horizontalUnit(livePlayerBase - focusPos, Vector3.new(0, 0, 1))
			local baseHeroDir = rotateHorizontalXZ(toPlayerXZ, math.rad(24.0 - 30.0 * u))

			local excludes: { Instance } = { fxFolder }
			if targetAlien then
				table.insert(excludes, targetAlien)
			end
			if arrivalShowcaseFallback then
				table.insert(excludes, arrivalShowcaseFallback)
			end
			if localPlayer.Character then
				table.insert(excludes, localPlayer.Character)
			end
			for _, taggedAlien in ipairs(CollectionService:GetTagged("AlienMonster")) do
				table.insert(excludes, taggedAlien)
			end

			local goalCamPos, resolvedDeg = resolveUnobstructedAlienCamPos(
				focusPos,
				baseHeroDir,
				dist,
				elevY,
				arrivalGroundOrigin.Y + 3.8,
				excludes,
				chosenHeroAngleDeg
			)
			chosenHeroAngleDeg = resolvedDeg

			if smoothedCamPos == nil or smoothedAimPos == nil or smoothedFocusPos == nil then
				smoothedCamPos = goalCamPos
				smoothedAimPos = aimPos
				smoothedFocusPos = focusPos
			else
				local camAlpha = 1.0 - math.exp(-dt * 6.8)
				local aimAlpha = 1.0 - math.exp(-dt * 12.0)
				smoothedCamPos = (smoothedCamPos :: Vector3):Lerp(goalCamPos, camAlpha)
				smoothedAimPos = (smoothedAimPos :: Vector3):Lerp(aimPos, aimAlpha)
				smoothedFocusPos = (smoothedFocusPos :: Vector3):Lerp(focusPos, aimAlpha)
			end

			local finalCamPos = smoothedCamPos :: Vector3
			local finalAimPos = smoothedAimPos :: Vector3
			if (finalAimPos - finalCamPos).Magnitude < 0.1 then
				finalAimPos = finalCamPos + Vector3.new(0, 0, -1)
			end
			local lookCF = CFrame.lookAt(finalCamPos, finalAimPos)
			local rumblePos, rumbleRot = computeHarmonicImpactShake(elapsed, 0.08, 0.35, 0.55, 11.0)
			captionStroke.Thickness = 1.5 + pulse * 0.4
			cam.FieldOfView = 70
			stepCinemaRackFocus(
				cam,
				dt,
				((smoothedFocusPos :: Vector3) - finalCamPos).Magnitude,
				26.0,
				0.15,
				0.04,
				elapsed < 0.05
			)
			cam.CFrame = (applyHandheldCinemaDrift(lookCF, now, 0.85) + rumblePos) * rumbleRot
		elseif movieId == "Wave10VictoryFinale" then
			if elapsed < 3.0 then
				setCinemaCaption("VICTORY", "MOTHERSHIP DEFEATED!", COL_GOLD, COL_WARM_LUNCH_TEXT, 276)
				local u = math.clamp(elapsed / 3.0, 0, 1)
				local blastAlpha = math.pow(math.clamp((u - 0.16) / 0.84, 0, 1), 2.1)
				local liftY = blastAlpha * 240
				if victoryTargetMothership then
					local wobble = math.sin(elapsed * 7.5) * math.rad(5) * (1 - blastAlpha * 0.5)
					pivotInstance(
						victoryTargetMothership,
						CFrame.new(mothershipPos + Vector3.new(0, liftY, -blastAlpha * 42))
							* CFrame.Angles(wobble, elapsed * 0.85, -wobble * 0.7)
					)
				end
				if victoryRingCyan then
					local dC = 42 + smoothStep(u) * 185
					victoryRingCyan.Size = Vector3.new(2.2, dC, dC)
					victoryRingCyan.Transparency = 0.14 + u * 0.78
				end
				if victoryRingGold then
					local dG = 28 + smoothStep(u) * 148
					victoryRingGold.Size = Vector3.new(2.6, dG, dG)
					victoryRingGold.Transparency = 0.12 + u * 0.76
				end
				if victoryCoreFlash then
					local fS = 24 + math.sin(math.clamp(u * 1.3, 0, 1) * math.pi) * 54
					victoryCoreFlash.Size = Vector3.new(fS, fS, fS)
					victoryCoreFlash.Transparency = 0.16 + u * 0.82
				end

				local vicSpline1 = {
					mothershipPos + Vector3.new(-68, 16, 152),
					mothershipPos + Vector3.new(-62, 18, 148),
					mothershipPos + Vector3.new(-56, 20, 145),
					mothershipPos + Vector3.new(-52, 22, 142),
				}
				local lookM = mothershipPos + Vector3.new(0, math.min(100, liftY * 0.42) - 10, 0)
				local splineCF, camPos, _ = catmullRomCFrame(vicSpline1, { lookM, lookM, lookM, lookM }, u, 1.5)
				cam.FieldOfView = 70
				stepCinemaRackFocus(cam, dt, (lookM - camPos).Magnitude, 52.0, 0.14, 0.04, elapsed < 0.05)
				cam.CFrame = applyHandheldCinemaDrift(splineCF, now, 0.85)
			elseif elapsed < 5.8 then
				if not victoryShot2Sounded then
					victoryShot2Sounded = true
					playWaveClearSting()
				end
				setCinemaCaption("DEFEND", "LEO'S CITY IS SAVED!", COL_DEFEND_CYAN, COL_DEFEND_TEXT, 272)
				local rawU = (elapsed - 3.0) / 2.8
				local hqSpline = {
					Vector3.new(-16, 15.5, -22),
					Vector3.new(-12.5, 15.0, -21),
					Vector3.new(-9.0, 14.6, -20),
					Vector3.new(-6.0, 14.2, -19),
				}
				local hqLookSpline = {
					Vector3.new(-1.5, 7.8, 18),
					Vector3.new(-0.8, 7.6, 18.7),
					Vector3.new(-0.1, 7.4, 19.4),
					Vector3.new(0.5, 7.2, 20),
				}
				local splineCF, camPos, lookPos = catmullRomCFrame(hqSpline, hqLookSpline, rawU, 1.6)
				cam.FieldOfView = 70
				stepCinemaRackFocus(cam, dt, (lookPos - camPos).Magnitude, 24.0, 0.18, 0.05)
				cam.CFrame = applyHandheldCinemaDrift(splineCF, now, 0.80)
			else
				if not victoryShot3Sounded then
					victoryShot3Sounded = true
					playWaveClearSting()
				end
				setCinemaCaption("VICTORY", "CHAMPION DEFENDERS!", COL_GOLD, COL_WARM_LUNCH_TEXT, 276)
				local u = smoothStep(math.clamp((elapsed - 5.8) / 2.7, 0, 1))
				local liveHeroBase, liveHeroFwd = getPlayerStreetReference()
				local baseAngle = math.atan2(liveHeroFwd.X, liveHeroFwd.Z)
				local orbitAngle = baseAngle + math.rad(42) - math.rad(34) * u
				local orbitR = 21.5
				local orbitCam = liveHeroBase
					+ Vector3.new(math.sin(orbitAngle) * orbitR, 4.8 + u * 1.1, math.cos(orbitAngle) * orbitR)
				local orbitLook = liveHeroBase + Vector3.new(0, 2.3, 0)

				if victoryChampionHalo then
					local hd = 14 + math.sin(elapsed * 3.0) * 1.4
					victoryChampionHalo.Size = Vector3.new(0.45, hd, hd)
					victoryChampionHalo.CFrame = CFrame.new(liveHeroBase + Vector3.new(0, 0.22, 0))
						* CFrame.Angles(0, 0, math.rad(90))
				end

				cam.FieldOfView = 70
				stepCinemaRackFocus(cam, dt, (orbitLook - orbitCam).Magnitude, 18.0, 0.18, 0.05)
				cam.CFrame = applyHandheldCinemaDrift(CFrame.lookAt(orbitCam, orbitLook), now, 0.75)
			end
		end
	end

	RunService:BindToRenderStep(CUTSCENE_BIND_NAME, Enum.RenderPriority.Last.Value + 45, function()
		local ok = pcall(stepFinaleOrVictory)
		if not ok then
			cleanupCutscene(false)
		end
	end)

	local hbConn: RBXScriptConnection? = nil
	hbConn = RunService.Heartbeat:Connect(function()
		if not cutsceneActive or cutsceneRunToken ~= myRunToken then
			if hbConn then
				hbConn:Disconnect()
				hbConn = nil
			end
			return
		end
		if (os.clock() - lastBeatClock) > 0.08 then
			local ok = pcall(stepFinaleOrVictory)
			if not ok then
				cleanupCutscene(false)
			end
		end
	end)
end

--------------------------------------------------------------------------------
-- 9. EVENT WIRING: SKIP INPUTS, REMOTES (`PlayStoryMovie`, `AlienWaveStateUpdated`) & PILLS
--------------------------------------------------------------------------------
UserInputService.InputBegan:Connect(function(input: InputObject, _processed: boolean)
	if not cutsceneActive then
		return
	end
	if UserInputService:GetFocusedTextBox() then
		return
	end
	local kc = input.KeyCode
	if
		kc == Enum.KeyCode.Space
		or kc == Enum.KeyCode.Return
		or kc == Enum.KeyCode.Escape
		or kc == Enum.KeyCode.ButtonA
		or kc == Enum.KeyCode.ButtonB
		or kc == Enum.KeyCode.ButtonX
	then
		skipStoryCutscene()
	end
end)

localPlayer.CharacterRemoving:Connect(function()
	if
		cutsceneActive
		and (cutsceneKind == "BOSS_DROP" or cutsceneKind == "FINALE_INTRO" or (os.clock() - cutsceneStartedAt) > 2.5)
	then
		cleanupCutscene(true)
	end
end)

script.Destroying:Connect(function()
	cleanupCutscene(true)
	if clientFallbackStage then
		clientFallbackStage:Destroy()
		clientFallbackStage = nil
	end
end)

local hasHandledInitialAutoJoinOpening = false
local lastSettingsModalOpenClock = if tostring(localPlayer:GetAttribute("ActiveModal") or "") == "Settings"
	or localPlayer:GetAttribute("WODModalOpen_Settings") == true
	then os.clock()
	else -20.0

local function hasReturningSavedProgressOrSeenOpening(): boolean
	return (localPlayer:GetAttribute("HasSavedProgress") == true)
		or (localPlayer:GetAttribute("HasSeenOpeningStory") == true)
end

local function consumeExplicitOpeningReplayFlag(payload: any?): boolean
	if type(payload) == "table" then
		if payload.Replay == true or payload.Force == true or payload.ExplicitReplay == true then
			return true
		end
	end
	for _, replayAttr in ipairs({
		"ForceReplayStoryCutscene",
		"ReplayStoryCutscene",
		"ExplicitStoryReplay",
		"ManualStoryReplay",
		"ReplayOpeningStory",
	}) do
		if localPlayer:GetAttribute(replayAttr) == true then
			localPlayer:SetAttribute(replayAttr, false)
			return true
		end
	end
	-- Clicking "REPLAY INTRO MOVIE" inside the Settings Modal closes Settings right before setting TriggerStoryCutscene = true
	if (os.clock() - lastSettingsModalOpenClock) <= 2.2 then
		return true
	end
	return false
end

local function checkCutsceneTrigger()
	if localPlayer:GetAttribute("TriggerStoryCutscene") ~= true then
		return
	end
	if localPlayer:GetAttribute("HomeMenuActive") == true then
		return
	end
	local isExplicitReplay = consumeExplicitOpeningReplayFlag(nil)
	if isExplicitReplay then
		hasHandledInitialAutoJoinOpening = true
		startOpeningFamilyStoryMovie()
		return
	end
	if localPlayer:GetAttribute("InCommandLobby") == true then
		-- Do not auto-play inside the Sky Command Lobby; clear trigger and wait for first deployment!
		localPlayer:SetAttribute("TriggerStoryCutscene", false)
		if not cutsceneActive then
			if localPlayer:GetAttribute("StoryCutscenePlaying") == true then
				localPlayer:SetAttribute("StoryCutscenePlaying", false)
			end
			if localPlayer:GetAttribute("WODIntroCamActive") == true then
				localPlayer:SetAttribute("WODIntroCamActive", false)
			end
		end
		return
	end
	if hasPlayedFirstDeployFamilyMovie and hasReturningSavedProgressOrSeenOpening() then
		hasHandledInitialAutoJoinOpening = true
		localPlayer:SetAttribute("TriggerStoryCutscene", false)
		if not cutsceneActive then
			if localPlayer:GetAttribute("StoryCutscenePlaying") == true then
				localPlayer:SetAttribute("StoryCutscenePlaying", false)
			end
			if localPlayer:GetAttribute("WODIntroCamActive") == true then
				localPlayer:SetAttribute("WODIntroCamActive", false)
			end
		end
		return
	end
	hasHandledInitialAutoJoinOpening = true
	startOpeningFamilyStoryMovie()
end

localPlayer:GetAttributeChangedSignal("TriggerStoryCutscene"):Connect(function()
	if localPlayer:GetAttribute("TriggerStoryCutscene") == true then
		checkCutsceneTrigger()
	end
end)

localPlayer:GetAttributeChangedSignal("WODModalOpen_Settings"):Connect(function()
	lastSettingsModalOpenClock = os.clock()
end)

localPlayer:GetAttributeChangedSignal("HomeMenuActive"):Connect(function()
	local homeOpen = (localPlayer:GetAttribute("HomeMenuActive") == true)
	if homeOpen then
		if cutsceneActive then
			cleanupCutscene(true)
		end
		hideEmotePillImmediate()
		hideTacticalRadioImmediate()
	else
		if localPlayer:GetAttribute("TriggerStoryCutscene") == true then
			checkCutsceneTrigger()
		end
	end
end)

localPlayer:GetAttributeChangedSignal("ActiveModal"):Connect(function()
	local activeModal = tostring(localPlayer:GetAttribute("ActiveModal") or "")
	if activeModal == "Settings" then
		lastSettingsModalOpenClock = os.clock()
	end
	if activeModal ~= "" then
		hideEmotePillImmediate()
		hideTacticalRadioImmediate()
	end
end)

localPlayer:GetAttributeChangedSignal("StoryCutscenePlaying"):Connect(function()
	if localPlayer:GetAttribute("StoryCutscenePlaying") == true then
		hideTacticalRadioImmediate()
	end
end)

localPlayer:GetAttributeChangedSignal("ActiveNPCDialogueStamp"):Connect(function()
	if tostring(localPlayer:GetAttribute("ActiveNPCDialogueText") or "") ~= "" then
		hideTacticalRadioImmediate()
	end
end)

--------------------------------------------------------------------------------
-- 9B. REACTIVE EMOTIONAL TACTICAL RADIO COMMS & SIDE-STORY NPC CALLSIGN SYSTEM
--------------------------------------------------------------------------------
;(function()
local lastWaveClearRadioAt = -20.0
local waveClearRosterIdx = 0
local function triggerWaveClearRadioTransmission()
	local now = os.clock()
	if (now - lastWaveClearRadioAt) < 3.0 then
		return
	end
	lastWaveClearRadioAt = now
	waveClearRosterIdx = (waveClearRosterIdx % 4) + 1
	if waveClearRosterIdx == 1 then
		showTacticalRadioTransmission(
			"DR. ELENA VANCE // XENO-BIO LAB",
			"Wave cleared! Rescued families are cheering in the Safe Shelter -- upgrade at Armory [B]!",
			"EMERALD",
			true
		)
	elseif waveClearRosterIdx == 2 then
		showTacticalRadioTransmission(
			"CHIEF SPARKS // HQ COMMAND",
			"Clean sweep on Grand Avenue! Rearm your weapons & armor vest at Armory [B]!",
			"CYAN",
			true
		)
	elseif waveClearRosterIdx == 3 then
		showTacticalRadioTransmission(
			"CAPT. MARCUS REED // ARMOR VANGUARD",
			"Perimeter holding strong, Defender! Reinforce vehicle plating before the next drop!",
			"AMBER",
			true
		)
	else
		showTacticalRadioTransmission(
			"DIRECTOR ARIA CHEN // AEGIS COMMAND",
			"Orbital sensors confirm sector clear -- claim your tactical awards & prep for incoming!",
			"VIOLET",
			true
		)
	end
end

local lastAnnouncedWaveNum = 0
local function triggerWaveAdvanceRadioTransmission(rawWaveNum: number)
	local waveNum = math.max(1, math.floor(rawWaveNum))
	if waveNum == lastAnnouncedWaveNum then
		return
	end
	lastAnnouncedWaveNum = waveNum
	local totalWaves = math.max(1, math.floor(tonumber(localPlayer:GetAttribute("MissionTotalCount")) or 10))
	local waveIdx = ((waveNum - 1) % totalWaves) + 1

	if waveIdx == 2 then
		showTacticalRadioTransmission(
			"DR. ELENA VANCE // XENO-BIO LAB",
			"Fast Bio-Spiders breaching the avenue -- watch when their front legs rear up!",
			"EMERALD",
			true
		)
	elseif waveIdx == 3 then
		showTacticalRadioTransmission(
			"DR. ELENA VANCE // XENO-BIO LAB",
			"Venom Spitters incoming -- evade their glowing acid ground rings!",
			"EMERALD",
			true
		)
	elseif waveIdx == 4 then
		showTacticalRadioTransmission(
			"SGT. KAELEN VOSS // RECON SQUAD",
			"Tactical Gunships overhead -- aim high for the cockpit plasma core!",
			"AMBER",
			true
		)
	elseif waveIdx == 5 then
		showTacticalRadioTransmission(
			"CAPT. MARCUS REED // ARMOR VANGUARD",
			"Heavy Goliath Brute dropped -- shatter its glowing chest carapace!",
			"AMBER",
			true
		)
	elseif waveIdx == 7 then
		showTacticalRadioTransmission(
			"DIRECTOR ARIA CHEN // AEGIS COMMAND",
			"Aegis orbital telemetry tracks elite vanguard drop-pods -- focus heavy fire!",
			"VIOLET",
			true
		)
	elseif waveIdx == 10 then
		showTacticalRadioTransmission(
			"BOSS ALERT // ORBITAL THREAT",
			"Final Overlord Titan descending over Leo Plaza -- defend Leo's City!",
			"CRIMSON",
			true
		)
	elseif waveIdx >= 6 then
		showTacticalRadioTransmission(
			"CAPT. MARCUS REED // ARMOR VANGUARD",
			"Armored vanguard surging down the boulevard -- watch their scorpion tail strikes!",
			"AMBER",
			true
		)
	elseif waveNum > 1 then
		showTacticalRadioTransmission(
			"CHIEF SPARKS // HQ COMMAND",
			"Families are evacuating to the Safe Shelters -- hold Grand Avenue!",
			"CYAN",
			true
		)
	end
end

-- Smart parser & deduplicator for Remotes.SideStoryStateUpdated & Remotes.SideMissionUpdated
local liberationBaselineReady = (localPlayer:GetAttribute("DataLoaded") == true)
local lastSideStorySig = ""
local lastSideStoryRadioAt = -20.0
local lastSideMissionSig = ""
local lastSideMissionRadioAt = -20.0

local SIDE_STORY_NPC_ROSTER = {
	{
		match = "VANCE",
		speaker = "DR. ELENA VANCE // XENO-BIO LAB",
		accent = "EMERALD",
		defaultLine = "Xeno-bio samples detected nearby -- secure the anomaly before the swarm adapts!",
	},
	{
		match = "REED",
		speaker = "CAPT. MARCUS REED // ARMOR VANGUARD",
		accent = "AMBER",
		defaultLine = "Vanguard convoy under alien pressure -- clear the blockade on the avenue!",
	},
	{
		match = "VOSS",
		speaker = "SGT. KAELEN VOSS // RECON SQUAD",
		accent = "AMBER",
		defaultLine = "Recon beacon locked onto enemy drop coordinates -- intercept their scouts!",
	},
	{
		match = "CHEN",
		speaker = "DIRECTOR ARIA CHEN // AEGIS COMMAND",
		accent = "VIOLET",
		defaultLine = "Aegis uplink online -- neutralize the orbital relay to weaken the Mothership!",
	},
	{
		match = "SPARKS",
		speaker = "CHIEF SPARKS // HQ COMMAND",
		accent = "CYAN",
		defaultLine = "District side objective active -- assist our teams for bonus Alien Cores!",
	},
}

local function pickNPCProfileByHint(hintText: string, seedIdx: number): (string, string, string)
	local up = string.upper(hintText)
	if string.find(up, "VANCE", 1, true) or string.find(up, "ELENA", 1, true) or string.find(up, "BIO", 1, true) or string.find(up, "LAB", 1, true) or string.find(up, "SPORE", 1, true) or string.find(up, "EGG", 1, true) or string.find(up, "MEDIC", 1, true) then
		local r = SIDE_STORY_NPC_ROSTER[1]
		return r.speaker, r.accent, r.defaultLine
	elseif string.find(up, "CHEN", 1, true) or string.find(up, "ARIA", 1, true) or string.find(up, "AEGIS", 1, true) or string.find(up, "ORBIT", 1, true) or string.find(up, "RELAY", 1, true) or string.find(up, "SIGNAL", 1, true) or string.find(up, "SHIELD", 1, true) then
		local r = SIDE_STORY_NPC_ROSTER[4]
		return r.speaker, r.accent, r.defaultLine
	elseif string.find(up, "VOSS", 1, true) or string.find(up, "KAELEN", 1, true) or string.find(up, "RECON", 1, true) or string.find(up, "RADAR", 1, true) or string.find(up, "UFO", 1, true) or string.find(up, "SAUCER", 1, true) or string.find(up, "DRONE", 1, true) then
		local r = SIDE_STORY_NPC_ROSTER[3]
		return r.speaker, r.accent, r.defaultLine
	elseif string.find(up, "REED", 1, true) or string.find(up, "MARCUS", 1, true) or string.find(up, "CONVOY", 1, true) or string.find(up, "ARMOR", 1, true) or string.find(up, "BRUTE", 1, true) or string.find(up, "PATROL", 1, true) then
		local r = SIDE_STORY_NPC_ROSTER[2]
		return r.speaker, r.accent, r.defaultLine
	elseif string.find(up, "BOSS", 1, true) or string.find(up, "OVERLORD", 1, true) or string.find(up, "TITAN", 1, true) then
		return "BOSS ALERT // ORBITAL THREAT", "CRIMSON", "High-priority apex signature detected -- engage with heavy ordnance!"
	end
	local slot = SIDE_STORY_NPC_ROSTER[((seedIdx - 1) % #SIDE_STORY_NPC_ROSTER) + 1]
	return slot.speaker, slot.accent, slot.defaultLine
end

local sideStoryRotationCounter = 0
local function handleSideStoryStateRadio(arg1: any, arg2: any)
	if not liberationBaselineReady then
		return
	end
	local payload: any = if type(arg1) == "table" then arg1 elseif type(arg2) == "table" then arg2 else nil
	local eventKind = if type(arg1) == "string" then arg1 elseif type(payload) == "table" then tostring(payload.Event or payload.State or payload.Action or "") else ""
	if type(payload) ~= "table" and eventKind == "" then
		return
	end

	-- Suppress silent full-catalog syncs unless a radio line, active arc transition, or step completion is present
	if type(payload) == "table" then
		local isSilentSync = (payload.Silent == true) or (payload.SuppressRadio == true)
		if isSilentSync then
			return
		end
	end

	local rawSpeaker = ""
	local rawLine = ""
	local rawTitle = ""
	local rawArcId = ""
	local rawAccent = ""
	local completed = false
	local stepNum = 0

	if type(payload) == "table" then
		rawSpeaker = tostring(
			payload.Speaker
				or payload.NPCName
				or payload.Character
				or payload.CharacterName
				or payload.Callsign
				or payload.LeadNPC
				or ""
		)
		rawLine = tostring(
			payload.RadioLine
				or payload.VoiceLine
				or payload.Dialogue
				or payload.Message
				or payload.RadioMessage
				or payload.Subtitle
				or payload.ObjectiveText
				or ""
		)
		rawTitle = tostring(payload.Title or payload.ArcTitle or payload.ChapterTitle or payload.StoryTitle or "")
		rawArcId = tostring(payload.ActiveArcId or payload.ArcId or payload.Id or "")
		rawAccent = tostring(payload.AccentMode or payload.Accent or payload.FactionColor or "")
		completed = (payload.Completed == true) or (payload.ArcCompleted == true) or (string.upper(eventKind) == "COMPLETED")
		stepNum = tonumber(payload.Step or payload.Chapter or payload.Stage) or 0

		-- If payload carries an ActiveArc sub-table, extract speaker/dialogue from it cleanly
		local activeArc = payload.ActiveArc or payload.CurrentArc
		if type(activeArc) == "table" then
			if rawSpeaker == "" then
				rawSpeaker = tostring(activeArc.Speaker or activeArc.NPCName or activeArc.Character or "")
			end
			if rawLine == "" then
				rawLine = tostring(activeArc.RadioLine or activeArc.Dialogue or activeArc.ObjectiveText or activeArc.Description or "")
			end
			if rawTitle == "" then
				rawTitle = tostring(activeArc.Title or activeArc.Name or "")
			end
			if rawArcId == "" then
				rawArcId = tostring(activeArc.Id or activeArc.ArcId or "")
			end
		end
	end

	if rawLine == "" and rawTitle == "" and rawArcId == "" then
		return
	end

	local sig = table.concat({
		rawArcId,
		tostring(stepNum),
		tostring(completed),
		rawSpeaker,
		rawTitle,
		rawLine,
	}, "|")
	if sig == lastSideStorySig then
		return
	end
	local now = os.clock()
	if (now - lastSideStoryRadioAt) < 1.25 and rawLine == "" then
		return
	end
	lastSideStorySig = sig
	lastSideStoryRadioAt = now
	sideStoryRotationCounter += 1

	local hint = rawSpeaker .. " " .. rawArcId .. " " .. rawTitle .. " " .. rawLine
	local fallbackSpeaker, fallbackAccent, fallbackLine = pickNPCProfileByHint(hint, sideStoryRotationCounter)
	local finalSpeaker = if rawSpeaker ~= "" then rawSpeaker else fallbackSpeaker
	local finalAccent = if rawAccent ~= "" then rawAccent else fallbackAccent
	local finalLine = rawLine
	if finalLine == "" then
		if completed and rawTitle ~= "" then
			finalLine = "Chronicle complete: " .. rawTitle .. " -- outstanding work, Defender!"
		elseif rawTitle ~= "" then
			finalLine = rawTitle .. " -- " .. fallbackLine
		else
			finalLine = fallbackLine
		end
	end

	showTacticalRadioTransmission(finalSpeaker, finalLine, finalAccent, true, 5.2)
end

local sideMissionRotationCounter = 0
local function handleSideMissionRadio(payload: any)
	if not liberationBaselineReady or type(payload) ~= "table" then
		return
	end
	local active = (payload.Active == true)
	local completed = (payload.Completed == true)
	local missionId = tostring(payload.SideMissionId or payload.Id or "")
	local title = tostring(payload.SideMissionTitle or payload.Title or "")
	local rewardText = tostring(payload.SideMissionRewardText or payload.RewardText or "")
	if not active and not completed then
		return
	end
	if missionId == "" and title == "" then
		return
	end

	local stateTag = if completed then "DONE" else "START"
	local sig = missionId .. "|" .. title .. "|" .. stateTag
	if sig == lastSideMissionSig then
		return
	end
	local now = os.clock()
	if (now - lastSideMissionRadioAt) < 2.2 and not completed then
		return
	end
	lastSideMissionSig = sig
	lastSideMissionRadioAt = now
	sideMissionRotationCounter += 1

	local explicitSpeaker = tostring(payload.Speaker or payload.NPCName or "")
	local explicitLine = tostring(payload.RadioLine or payload.Dialogue or payload.Message or "")
	local speaker, accent, _ = pickNPCProfileByHint(explicitSpeaker .. " " .. missionId .. " " .. title, sideMissionRotationCounter)
	local finalSpeaker = if explicitSpeaker ~= "" then explicitSpeaker else speaker

	local line: string
	if explicitLine ~= "" then
		line = explicitLine
	elseif completed then
		line = if rewardText ~= ""
			then ("Side mission cleared: " .. title .. " (" .. rewardText .. ")!")
			else ("District objective cleared: " .. title .. " -- sector stabilized!")
	else
		line = if rewardText ~= ""
			then ("Priority call: " .. title .. " -- clear target for " .. rewardText .. "!")
			else ("Priority district call: " .. title .. " -- follow tactical waypoint!")
	end

	showTacticalRadioTransmission(finalSpeaker, line, accent, true, 5.0)
end

local function readCurrentWaveNumber(): number
	return math.max(
		1,
		math.floor(
			tonumber(localPlayer:GetAttribute("MissionNumber") or localPlayer:GetAttribute("AlienWaveNumber")) or 1
		)
	)
end

local function readCitizensProtectedCount(): number
	local pVal = tonumber(localPlayer:GetAttribute("CitizensProtected")) or 0
	local wVal = tonumber(Workspace:GetAttribute("CitizensProtected")) or 0
	return math.max(0, math.floor(math.max(pVal, wVal)))
end

local function readCityIntegrityValue(): number
	local raw = tonumber(localPlayer:GetAttribute("CityIntegrity"))
	if raw == nil then
		raw = tonumber(Workspace:GetAttribute("CityIntegrity"))
	end
	return math.clamp(math.floor((raw or 100) + 0.5), 0, 100)
end

-- Remote Listeners: `PlayStoryMovie`, `AlienWaveStateUpdated` & `ShelterStatusUpdated`
task.spawn(function()
	if Remotes and type(Remotes.GetEvent) == "function" then
		local playMovieEvent = Remotes:GetEvent("PlayStoryMovie")
		if playMovieEvent then
			playMovieEvent.OnClientEvent:Connect(function(movieId: any, payload: any)
				local idStr = tostring(movieId or "")
				if idStr == "MothershipBossDrop" then
					startMothershipBossDropMiniMovie(payload)
				elseif idStr == "NewAlienArrival" or idStr == "AlienArrival" then
					startSpeciesOrFinaleStoryMovie(idStr, payload)
				elseif string.sub(idStr, 1, 13) == "SpeciesDebut_" then
					if
						type(payload) == "table"
						and (
							payload.ForceCinema == true
							or payload.ShowCamera == true
							or typeof(payload.TargetPos) == "Vector3"
							or typeof(payload.FocusPos) == "Vector3"
							or (typeof(payload.AlienModel) == "Instance" and payload.AlienModel:IsA("Model"))
						)
					then
						startSpeciesOrFinaleStoryMovie(idStr, payload)
					else
						routeSpeciesDebutToTacticalRadio(idStr)
					end
				elseif idStr == "MothershipFinaleIntro" or idStr == "Wave10VictoryFinale" then
					startSpeciesOrFinaleStoryMovie(idStr, payload)
				elseif idStr == "OpeningFamilyIntro" or idStr == "FamilyLunchIntro" or idStr == "Intro" then
					if localPlayer:GetAttribute("HomeMenuActive") ~= true then
						local explicitReplay = consumeExplicitOpeningReplayFlag(payload)
						if explicitReplay then
							hasHandledInitialAutoJoinOpening = true
							startOpeningFamilyStoryMovie()
						elseif localPlayer:GetAttribute("InCommandLobby") ~= true then
							if (not hasPlayedFirstDeployFamilyMovie) or (not hasReturningSavedProgressOrSeenOpening()) then
								hasPlayedFirstDeployFamilyMovie = true
								localPlayer:SetAttribute("PlayedFirstDeployFamilyMovie", true)
								hasHandledInitialAutoJoinOpening = true
								startOpeningFamilyStoryMovie()
							end
						end
					end
				end
			end)
		end

		local waveEvent = Remotes:GetEvent("AlienWaveStateUpdated")
		if waveEvent then
			waveEvent.OnClientEvent:Connect(function(stateOrPayload: any)
				local stateStr = ""
				if type(stateOrPayload) == "string" then
					stateStr = stateOrPayload
				elseif type(stateOrPayload) == "table" then
					stateStr = tostring(stateOrPayload.State or stateOrPayload.Event or stateOrPayload.Phase or "")
					if typeof(stateOrPayload.CitizensProtected) == "number" then
						local curAttr = tonumber(localPlayer:GetAttribute("CitizensProtected")) or 0
						if stateOrPayload.CitizensProtected > curAttr then
							localPlayer:SetAttribute("CitizensProtected", stateOrPayload.CitizensProtected)
						end
					end
				end
				local upper = string.upper(stateStr)
				if upper == "WAVECLEAR" or upper == "WAVECLEARED" or upper == "CLEARED" then
					showGameplayEmotePill("WAVE_CLEAR")
					triggerWaveClearRadioTransmission()
				elseif upper == "BOSSFIGHT" or upper == "BOSSWAVE" then
					showGameplayEmotePill("BOSS_FIGHT")
				elseif upper == "SPECIESDEBUT_BIOSPIDER" or upper == "BIOSPIDER" then
					showGameplayEmotePill("BIO_SPIDER")
				elseif upper == "SPECIESDEBUT_SCOUTSAUCER" or upper == "SCOUTSAUCER" then
					showGameplayEmotePill("SCOUT_SAUCER")
				elseif upper == "SPECIESDEBUT_GOLIATHBRUTE" or upper == "GOLIATHBRUTE" then
					showGameplayEmotePill("GOLIATH_BRUTE")
				elseif upper == "WAVE10VICTORY" or upper == "VICTORY" then
					showGameplayEmotePill("VICTORY")
				end
			end)
		end

		local shelterEvent = Remotes:GetEvent("ShelterStatusUpdated")
		if shelterEvent then
			shelterEvent.OnClientEvent:Connect(function(payload: any)
				if type(payload) == "table" and typeof(payload.CitizensProtected) == "number" then
					local curAttr = tonumber(localPlayer:GetAttribute("CitizensProtected")) or 0
					if payload.CitizensProtected > curAttr then
						localPlayer:SetAttribute("CitizensProtected", payload.CitizensProtected)
					end
				end
			end)
		end

		local sideStoryEvent = Remotes:GetEvent("SideStoryStateUpdated")
		if sideStoryEvent then
			sideStoryEvent.OnClientEvent:Connect(function(arg1: any, arg2: any)
				handleSideStoryStateRadio(arg1, arg2)
			end)
		end

		local sideMissionEvent = Remotes:GetEvent("SideMissionUpdated")
		if sideMissionEvent then
			sideMissionEvent.OnClientEvent:Connect(function(payload: any)
				handleSideMissionRadio(payload)
			end)
		end
	end
end)

-- A. Boss Fight Micro-Pill Trigger (`MissionStep` transitions to `2`)
local lastMissionStep = tonumber(localPlayer:GetAttribute("MissionStep")) or 1
localPlayer:GetAttributeChangedSignal("MissionStep"):Connect(function()
	local curStep = tonumber(localPlayer:GetAttribute("MissionStep")) or 1
	if curStep == 2 and lastMissionStep ~= 2 then
		lastMissionStep = curStep
		showGameplayEmotePill("BOSS_FIGHT")
	else
		lastMissionStep = curStep
	end
end)

-- B. Wave Clear, Wave Advance, CitizensProtected & CityIntegrity Radio Storytelling Triggers
local lastLiberatedCount = tonumber(localPlayer:GetAttribute("StoryLiberatedCount")) or 0
local lastWavesCleared = tonumber(localPlayer:GetAttribute("AlienWavesCleared") or localPlayer:GetAttribute("WavesCleared")) or 0
local lastTrackedWaveNum = readCurrentWaveNumber()
local lastCitizensProtected = readCitizensProtectedCount()
local lastCitizenRadioMilestone = lastCitizensProtected
local lastCitizenRadioAt = -30.0
local lastTrackedIntegrity = readCityIntegrityValue()
local lastCriticalIntegrityRadioAt = -40.0
liberationBaselineReady = (localPlayer:GetAttribute("DataLoaded") == true)

localPlayer:GetAttributeChangedSignal("SideStoryRadioLine"):Connect(function()
	local attrLine = tostring(localPlayer:GetAttribute("SideStoryRadioLine") or "")
	if attrLine ~= "" then
		local attrSpeaker = tostring(localPlayer:GetAttribute("SideStorySpeaker") or "")
		local attrArc = tostring(localPlayer:GetAttribute("SideStoryArcId") or "")
		handleSideStoryStateRadio({
			ArcId = attrArc,
			Speaker = attrSpeaker,
			RadioLine = attrLine,
		}, nil)
	end
end)

if not liberationBaselineReady then
	task.spawn(function()
		local deadline = os.clock() + 4.0
		while localPlayer:GetAttribute("DataLoaded") ~= true and os.clock() < deadline do
			task.wait(0.15)
		end
		lastLiberatedCount = tonumber(localPlayer:GetAttribute("StoryLiberatedCount")) or lastLiberatedCount
		lastWavesCleared = tonumber(localPlayer:GetAttribute("AlienWavesCleared") or localPlayer:GetAttribute("WavesCleared"))
			or lastWavesCleared
		lastTrackedWaveNum = readCurrentWaveNumber()
		lastAnnouncedWaveNum = lastTrackedWaveNum
		lastCitizensProtected = readCitizensProtectedCount()
		lastCitizenRadioMilestone = lastCitizensProtected
		lastTrackedIntegrity = readCityIntegrityValue()
		liberationBaselineReady = true
	end)
else
	lastAnnouncedWaveNum = lastTrackedWaveNum
end

local function onWaveNumberAttrChanged()
	local curWave = readCurrentWaveNumber()
	if not liberationBaselineReady then
		lastTrackedWaveNum = curWave
		lastAnnouncedWaveNum = curWave
		return
	end
	if curWave ~= lastTrackedWaveNum then
		lastTrackedWaveNum = curWave
		triggerWaveAdvanceRadioTransmission(curWave)
	end
end
localPlayer:GetAttributeChangedSignal("MissionNumber"):Connect(onWaveNumberAttrChanged)
localPlayer:GetAttributeChangedSignal("AlienWaveNumber"):Connect(onWaveNumberAttrChanged)

local function onCitizensProtectedChanged()
	local cur = readCitizensProtectedCount()
	if not liberationBaselineReady then
		lastCitizensProtected = cur
		lastCitizenRadioMilestone = cur
		return
	end
	if cur > lastCitizensProtected then
		local isMilestone = (cur >= 5 and cur % 5 == 0)
			or ((cur - lastCitizenRadioMilestone) >= 5)
		lastCitizensProtected = cur
		local now = os.clock()
		if isMilestone and (now - lastCitizenRadioAt) >= 42.0 then
			lastCitizenRadioAt = now
			lastCitizenRadioMilestone = cur
			showTacticalRadioTransmission(
				"DR. ELENA VANCE // XENO-BIO LAB",
				"Rescued families reached the Safe Shelter -- keep defending the corridor!",
				"EMERALD",
				false
			)
		end
	elseif cur < lastCitizensProtected then
		lastCitizensProtected = cur
		lastCitizenRadioMilestone = cur
	end
end
localPlayer:GetAttributeChangedSignal("CitizensProtected"):Connect(onCitizensProtectedChanged)
Workspace:GetAttributeChangedSignal("CitizensProtected"):Connect(onCitizensProtectedChanged)

local function onCityIntegrityChanged()
	local curIntegrity = readCityIntegrityValue()
	if not liberationBaselineReady then
		lastTrackedIntegrity = curIntegrity
		return
	end
	if curIntegrity <= 45 and curIntegrity > 0 and curIntegrity < lastTrackedIntegrity then
		local now = os.clock()
		if (now - lastCriticalIntegrityRadioAt) >= 25.0 then
			lastCriticalIntegrityRadioAt = now
			showTacticalRadioTransmission(
				"DIRECTOR ARIA CHEN // AEGIS COMMAND",
				"Shelter shield integrity critical! Push the alien horde back from the perimeter!",
				"VIOLET",
				false
			)
		end
	end
	lastTrackedIntegrity = curIntegrity
end
localPlayer:GetAttributeChangedSignal("CityIntegrity"):Connect(onCityIntegrityChanged)
Workspace:GetAttributeChangedSignal("CityIntegrity"):Connect(onCityIntegrityChanged)

localPlayer:GetAttributeChangedSignal("StoryLiberatedCount"):Connect(function()
	local cur = tonumber(localPlayer:GetAttribute("StoryLiberatedCount")) or 0
	if not liberationBaselineReady then
		lastLiberatedCount = cur
		return
	end
	if cur > lastLiberatedCount then
		lastLiberatedCount = cur
		showGameplayEmotePill("WAVE_CLEAR")
		triggerWaveClearRadioTransmission()
	elseif cur < lastLiberatedCount then
		lastLiberatedCount = cur
	end
end)

local function onWavesClearedAttrChanged()
	local cur = tonumber(localPlayer:GetAttribute("AlienWavesCleared") or localPlayer:GetAttribute("WavesCleared")) or 0
	if not liberationBaselineReady then
		lastWavesCleared = cur
		return
	end
	if cur > lastWavesCleared then
		lastWavesCleared = cur
		showGameplayEmotePill("WAVE_CLEAR")
		triggerWaveClearRadioTransmission()
	elseif cur < lastWavesCleared then
		lastWavesCleared = cur
	end
end
localPlayer:GetAttributeChangedSignal("AlienWavesCleared"):Connect(onWavesClearedAttrChanged)
localPlayer:GetAttributeChangedSignal("WavesCleared"):Connect(onWavesClearedAttrChanged)

-- Handle case where TriggerStoryCutscene is already true at startup or player spawned already deployed
if localPlayer:GetAttribute("TriggerStoryCutscene") == true and localPlayer:GetAttribute("HomeMenuActive") ~= true then
	task.defer(function()
		checkCutsceneTrigger()
	end)
end
if checkInitialDeployedCityState then
	task.defer(function()
		if checkInitialDeployedCityState then
			checkInitialDeployedCityState()
		end
	end)
end
end)()

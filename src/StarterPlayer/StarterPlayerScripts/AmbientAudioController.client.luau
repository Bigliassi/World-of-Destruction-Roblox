--!strict
--[[
	AmbientAudioController.client.luau
	World of Destruction - client-side ambient audio bed, gradual 30-40s weather crossfades,
	boss-wave civil-defense siren undertone + engine loop (Round 2 G4 + Wave 15 Atmospheric Audio).

	Layers (all local, all built from Roblox-owned rbxasset:// sounds - see Roblox/docs/ASSETS.md):
	  WIND      2D loop. impact_water.mp3 slowed and low-passed; smoothly crossfades over
	            WeatherTransitionDuration (up to 38s) with organic multi-sine wind gusts.
	  RAIN      2D loop. impact_water.mp3 shaped with mid/high patter EQ; ramps gradually with
	            RainIntensity over the full WeatherTransitionDuration (zero abrupt volume/pitch snaps).
	  STORM     2D loop. impact_explosion_03.mp3 slowed to 0.11x deep low-passed pressure rumble;
	            swells smoothly during ColdRainStorm & HeavySnowCover squalls over 30-38s.
	  TRAFFIC   2D loop. impact_explosion_03.mp3 slowed to 0.14x (long low rumble = distant city roar),
	            slow swells; quieter at the city edge and gently ducked during heavy storms.
	  BOSS WAVE Distant 3D civil-defense air-raid siren harmonic sweep + subtle 2D low atmospheric
	            tension undertone at the start of high-intensity alien boss waves
	            (IsBossWave / MissionStep == 2), carefully mixed below weapon SFX.
	  SIREN     3D one-shot every 35-75 s: a part 220-380 studs away drifts past while a looped
	            electronicpingshort.wav sweeps PlaybackSpeed 0.78 -> 1.26 -> 0.78 (wail), RollOffMax 600.
	  HOLIDAY   3D music box at the plaza winter tree: public-domain "Jingle Bells" chorus played as
	            pitched electronicpingshort.wav notes (PlaybackSpeed = 2^(semitone/12)). RollOffMax 120.
	  ENGINE    2D loop while seated in a vehicle: action_footsteps_plastic.mp3 at 0.5x..1.2x with a
	            low-shelf boost = chugging low engine. PlaybackSpeed and Volume follow VehicleSpeedMPH.

	Settings hooks (LocalPlayer attributes): SFXVolume (0 = mute everything, existing settings toggle),
	AmbientVolume (0..1, default 1), MusicVolume (0..1, default 1), EngineVolume (0..1, default 1).
]]

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer

local function isInSkyCommandLobby(): boolean
	return localPlayer:GetAttribute("InCommandLobby") == true
end

local function isInAlienSpaceship(): boolean
	return localPlayer:GetAttribute("InsideAlienSpaceship") == true
end

--------------------------------------------------------------------------------
-- Asset table (keep in sync with Roblox/docs/ASSETS.md - verified rbxasset:// only)
--------------------------------------------------------------------------------
local ASSETS = {
	WindCandidates = { "rbxasset://sounds/impact_water.mp3", "rbxasset://sounds/action_footsteps_plastic.mp3" },
	WindSpeeds = { 0.25, 0.50 },
	RainSpeeds = { 0.92, 1.16 },
	TrafficCandidates = { "rbxasset://sounds/impact_explosion_03.mp3", "rbxasset://sounds/bass.mp3" },
	TrafficSpeeds = { 0.14, 0.40 },
	StormSpeeds = { 0.11, 0.33 },
	TensionSpeeds = { 0.10, 0.28 },
	SirenTone = "rbxasset://sounds/electronicpingshort.wav",
	MusicBoxTone = "rbxasset://sounds/electronicpingshort.wav",
	EngineCandidates = { "rbxasset://sounds/action_footsteps_plastic.mp3", "rbxasset://sounds/bass.mp3" },
	EngineSpeeds = { 0.50, 0.60 },
}

--------------------------------------------------------------------------------
-- Settings defaults
--------------------------------------------------------------------------------
for _, pair in ipairs({ { "AmbientVolume", 1.0 }, { "MusicVolume", 1.0 }, { "EngineVolume", 1.0 } }) do
	local name = pair[1] :: string
	if localPlayer:GetAttribute(name) == nil then
		localPlayer:SetAttribute(name, pair[2])
	end
end

local function attrNumber(name: string, default: number): number
	local v = localPlayer:GetAttribute(name)
	return if typeof(v) == "number" then math.clamp(v, 0, 1) else default
end

local function masterScale(): number
	return attrNumber("SFXVolume", 1.0)
end

--------------------------------------------------------------------------------
-- SoundService setup (per-client; City reverb for a canyon of facades)
--------------------------------------------------------------------------------
pcall(function()
	-- Enum.ReverbType.City (looked up by name: tools/verify_v1.py's enum table predates ReverbType)
	local city = Enum.ReverbType:FromName("City")
	if city then
		SoundService.AmbientReverb = city
	end
end)

local existingFolder = SoundService:FindFirstChild("WoDAmbientAudio")
if existingFolder then
	existingFolder:Destroy()
end
local folder = Instance.new("Folder")
folder.Name = "WoDAmbientAudio"
folder.Parent = SoundService

local ambientGroup = Instance.new("SoundGroup")
ambientGroup.Name = "WoDAmbientGroup"
ambientGroup.Volume = 1
ambientGroup.Parent = folder

local musicGroup = Instance.new("SoundGroup")
musicGroup.Name = "WoDMusicGroup"
musicGroup.Volume = 1
musicGroup.Parent = folder

local engineGroup = Instance.new("SoundGroup")
engineGroup.Name = "WoDEngineGroup"
engineGroup.Volume = 1
engineGroup.Parent = folder

local function refreshGroupVolumes()
	local sfxMaster = masterScale()
	local engineAllowed = if localPlayer:GetAttribute("EngineSoundEnabled") == false then 0.0 else 1.0
	ambientGroup.Volume = sfxMaster * attrNumber("AmbientVolume", 1.0)
	musicGroup.Volume = attrNumber("MusicVolume", 1.0)
	engineGroup.Volume = sfxMaster * attrNumber("EngineVolume", 1.0) * engineAllowed
end
refreshGroupVolumes()
for _, name in ipairs({ "SFXVolume", "AmbientVolume", "MusicVolume", "EngineVolume", "EngineSoundEnabled" }) do
	localPlayer:GetAttributeChangedSignal(name):Connect(refreshGroupVolumes)
end

--------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------
local function addEq(sound: Sound, low: number, mid: number, high: number)
	local eq = Instance.new("EqualizerSoundEffect")
	eq.LowGain = low
	eq.MidGain = mid
	eq.HighGain = high
	eq.Parent = sound
end

-- Preload each candidate and return the first that reports Success (nil if none load).
local function pickLoadable(candidates: { string }): (string?, number)
	for idx, id in ipairs(candidates) do
		local probe = Instance.new("Sound")
		probe.Name = "WoDProbe"
		probe.SoundId = id
		probe.Volume = 0
		probe.Parent = folder
		local statusName = ""
		local ok = pcall(function()
			ContentProvider:PreloadAsync({ probe }, function(_assetId: string, fetchStatus: EnumItem)
				statusName = fetchStatus.Name -- "Success" | "Failure" | "TimedOut" (Enum.AssetFetchStatus)
			end)
		end)
		local loaded = probe.IsLoaded
		probe:Destroy()
		if ok and (statusName == "Success" or loaded) then
			return id, idx
		end
	end
	return nil, 0
end

local function makeLoop(name: string, soundId: string, speed: number, group: SoundGroup, parent: Instance): Sound
	local s = Instance.new("Sound")
	s.Name = name
	s.SoundId = soundId
	s.Looped = true
	s.Volume = 0
	s.PlaybackSpeed = speed
	s.SoundGroup = group
	s.Parent = parent
	return s
end

local function tweenVolume(sound: Sound, target: number, duration: number)
	TweenService:Create(sound, TweenInfo.new(duration, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
		Volume = target,
	}):Play()
end

local function readWorkspaceNumber(name: string, default: number): number
	local v = Workspace:GetAttribute(name)
	return if typeof(v) == "number" then v else default
end

--------------------------------------------------------------------------------
-- WAVE 15: GRADUAL 30-40s WEATHER SOUNDSCAPE CROSSFADES & BOSS-WAVE TENSION
--   Eliminates all abrupt volume/pitch snaps on WeatherName, RainIntensity,
--   SnowIntensity, WindGust & WeatherTransitionDuration changes by continuously
--   damping all weather parameters per frame via dt / math.max(3.5, transitionDur * 0.45)
--   (up to 38s organic crossfades).
--------------------------------------------------------------------------------
local windSound: Sound? = nil
local rainSound: Sound? = nil
local stormSound: Sound? = nil
local trafficSound: Sound? = nil
local bossTensionSound: Sound? = nil

local windBaseSpeed = ASSETS.WindSpeeds[1]
local rainBaseSpeed = ASSETS.RainSpeeds[1]
local trafficBaseSpeed = ASSETS.TrafficSpeeds[1]
local stormBaseSpeed = ASSETS.StormSpeeds[1]
local tensionBaseSpeed = ASSETS.TensionSpeeds[1]

local WIND_CALM_VOLUME = 0.115
local WIND_MAX_VOLUME = 0.215
local RAIN_MAX_VOLUME = 0.165
local STORM_MAX_VOLUME = 0.090
local TRAFFIC_BASE_VOLUME = 0.068
local BOSS_TENSION_MAX_VOLUME = 0.052 -- subtle sub-undertone; never overpowers weapon SFX (0.36..0.52)

type WeatherAudioTargets = {
	rain: number,
	snow: number,
	gust: number,
	windNorm: number,
	storm: number,
	transitionDur: number,
}

local function sampleWeatherTargets(): WeatherAudioTargets
	local weatherName = tostring(
		Workspace:GetAttribute("WeatherName")
			or Workspace:GetAttribute("CurrentWeather")
			or localPlayer:GetAttribute("WeatherName")
			or "OvercastCold"
	)
	local mode = tostring(localPlayer:GetAttribute("WeatherMode") or "")

	local defaultRain = 0.0
	local defaultSnow = 0.0
	local defaultGust = 0.15
	if weatherName == "ColdRainStorm" or weatherName == "RainStorm" or mode == "Rainy" then
		defaultRain = 0.90
		defaultGust = 0.60
	elseif weatherName == "HeavySnowCover" or weatherName == "WinterSnow" then
		defaultSnow = 1.00
		defaultGust = 0.85
	elseif weatherName == "SnowFlurry" or mode == "Snowy" then
		defaultSnow = 0.45
		defaultGust = 0.40
	end

	local rawRainAttr = Workspace:GetAttribute("RainIntensity")
	local rain = if typeof(rawRainAttr) == "number"
		then math.clamp(rawRainAttr, 0, 1)
		elseif Workspace:GetAttribute("IsRaining") == true then math.max(defaultRain, 0.75)
		else defaultRain

	if mode == "Rainy" and rain < 0.75 then
		rain = 0.85
	end

	local rawSnowAttr = Workspace:GetAttribute("SnowIntensity")
	local snow = if typeof(rawSnowAttr) == "number"
		then math.clamp(rawSnowAttr, 0, 1)
		elseif Workspace:GetAttribute("IsSnowing") == true then math.max(defaultSnow, 0.45)
		else defaultSnow

	local rawGustAttr = Workspace:GetAttribute("WindGust")
	local gust = if typeof(rawGustAttr) == "number" then math.clamp(rawGustAttr, 0, 1) else defaultGust

	local wx = readWorkspaceNumber("WindX", -2.2)
	local wz = readWorkspaceNumber("WindZ", 1.0)
	local windMag = math.sqrt(wx * wx + wz * wz)
	local windNorm = math.clamp(windMag / 10.0, 0.12, 1.0)

	local storm = math.clamp(rain * 0.92 + snow * 0.44 + gust * 0.22, 0, 1)

	local rawDur = readWorkspaceNumber("WeatherTransitionDuration", 34.0)
	-- Honor WeatherTransitionDuration up to 38s (and guarantee gradual 30-38s crossfade if legacy <=8.5s is published)
	local effectiveDur = if rawDur > 8.5 then math.clamp(rawDur, 3.5, 38.0) else 34.0

	return {
		rain = rain,
		snow = snow,
		gust = gust,
		windNorm = windNorm,
		storm = storm,
		transitionDur = effectiveDur,
	}
end

local initTargets = sampleWeatherTargets()
local curRain = 0.0
local curSnow = initTargets.snow * 0.35
local curGust = initTargets.gust
local curWindNorm = initTargets.windNorm
local curStorm = 0.0
local curBootFade = 0.0
local curTrafficEdge = 1.0
local curBossTension = 0.0
local activeWeatherTargets: WeatherAudioTargets = initTargets

local function refreshWeatherAudioTargets()
	activeWeatherTargets = sampleWeatherTargets()
end

for _, attrName in ipairs({
	"WeatherName",
	"CurrentWeather",
	"RainIntensity",
	"SnowIntensity",
	"IsRaining",
	"IsSnowing",
	"WindGust",
	"WindX",
	"WindZ",
	"WeatherTransitionDuration",
}) do
	Workspace:GetAttributeChangedSignal(attrName):Connect(refreshWeatherAudioTargets)
end
localPlayer:GetAttributeChangedSignal("WeatherName"):Connect(refreshWeatherAudioTargets)
localPlayer:GetAttributeChangedSignal("WeatherMode"):Connect(refreshWeatherAudioTargets)

task.spawn(function()
	local windId, windIdx = pickLoadable(ASSETS.WindCandidates)
	if windId then
		windBaseSpeed = ASSETS.WindSpeeds[windIdx]
		rainBaseSpeed = ASSETS.RainSpeeds[windIdx]

		local w = makeLoop("WindLoop", windId, windBaseSpeed, ambientGroup, folder)
		addEq(w, 3, -6, -16)
		w.Volume = 0
		w:Play()
		windSound = w

		local r = makeLoop("RainPatterLoop", windId, rainBaseSpeed, ambientGroup, folder)
		addEq(r, -10, 2, 3)
		r.Volume = 0
		rainSound = r
	else
		warn("[AmbientAudioController] No wind/rain sample could be loaded; wind & rain layers disabled.")
	end

	local trafficId, trafficIdx = pickLoadable(ASSETS.TrafficCandidates)
	if trafficId then
		trafficBaseSpeed = ASSETS.TrafficSpeeds[trafficIdx]
		stormBaseSpeed = ASSETS.StormSpeeds[trafficIdx]
		tensionBaseSpeed = ASSETS.TensionSpeeds[trafficIdx]

		local t = makeLoop("DistantTrafficLoop", trafficId, trafficBaseSpeed, ambientGroup, folder)
		addEq(t, 4, -4, -18)
		t.Volume = 0
		if not isInSkyCommandLobby() and not isInAlienSpaceship() then
			t:Play()
		end
		trafficSound = t

		local st = makeLoop("DistantStormLoop", trafficId, stormBaseSpeed, ambientGroup, folder)
		addEq(st, 6, -7, -20)
		st.Volume = 0
		stormSound = st

		local bt = makeLoop("BossWaveTensionUndertone", trafficId, tensionBaseSpeed, ambientGroup, folder)
		addEq(bt, 6, -9, -20)
		bt.Volume = 0
		bossTensionSound = bt
	else
		warn("[AmbientAudioController] No traffic/storm sample could be loaded; low rumble layers disabled.")
	end
end)

--------------------------------------------------------------------------------
-- BOSS WAVE DISTANT CIVIL-DEFENSE SIREN & ATMOSPHERIC TENSION UNDERTONE
--   Triggers subtly at the start of high-intensity alien boss waves
--   (IsBossWave == true or MissionStep == 2) without overpowering weapon SFX.
--------------------------------------------------------------------------------
local bossWaveWasActive = false
local lastCivilDefenseSirenAt = -60.0
local activeCivilSirenToken = 0

local function isHighIntensityBossWaveActive(): boolean
	if
		localPlayer:GetAttribute("HomeMenuActive") == true
		or isInSkyCommandLobby()
		or isInAlienSpaceship()
	then
		return false
	end
	if Workspace:GetAttribute("IsBossWave") == true or localPlayer:GetAttribute("IsBossWave") == true then
		return true
	end
	local pStep = tonumber(localPlayer:GetAttribute("MissionStep"))
	if pStep == 2 then
		return true
	end
	local wStep = tonumber(Workspace:GetAttribute("MissionStep"))
	if wStep == 2 then
		return true
	end
	return false
end

local function spawnDistantCivilDefenseSiren()
	if isInSkyCommandLobby() or isInAlienSpaceship() then
		return
	end
	local now = os.clock()
	if now - lastCivilDefenseSirenAt < 18.0 then
		return
	end
	if masterScale() <= 0.001 then
		return
	end
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end

	lastCivilDefenseSirenAt = now
	activeCivilSirenToken += 1
	local myToken = activeCivilSirenToken

	task.spawn(function()
		local camNow = Workspace.CurrentCamera
		local origin = if camNow then camNow.CFrame.Position else Vector3.new(0, 24, 0)
		local bearing = math.random() * math.pi * 2
		local dist = 310 + math.random() * 80
		local emitterPos = origin + Vector3.new(math.cos(bearing) * dist, 58, math.sin(bearing) * dist)

		local host = Instance.new("Part")
		host.Name = "WoDCivilDefenseSirenEmitter"
		host.Size = Vector3.new(1, 1, 1)
		host.Anchored = true
		host.CanCollide = false
		host.CanQuery = false
		host.CanTouch = false
		host.CastShadow = false
		host.Transparency = 1
		host.CFrame = CFrame.new(emitterPos)
		host.Parent = Workspace

		-- Low-pitched, heavily canyon-filtered distant air-raid wail (subtle Volume <= 0.095)
		local s = Instance.new("Sound")
		s.Name = "CivilDefenseUndertone"
		s.SoundId = ASSETS.SirenTone
		s.Looped = true
		s.Volume = 0
		s.PlaybackSpeed = 0.40
		s.RollOffMode = Enum.RollOffMode.InverseTapered
		s.RollOffMinDistance = 95
		s.RollOffMaxDistance = 920
		s.SoundGroup = ambientGroup
		addEq(s, 3, -4, -16)
		s.Parent = host
		s:Play()

		-- 2 slow, atmospheric civil-defense air-raid wail cycles (~19s total), then clean fade-out
		for cycle = 1, 2 do
			if activeCivilSirenToken ~= myToken or not isHighIntensityBossWaveActive() then
				break
			end
			local peakVol = if cycle == 1 then 0.092 else 0.074
			TweenService:Create(s, TweenInfo.new(4.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
				Volume = peakVol,
				PlaybackSpeed = 0.67,
			}):Play()
			task.wait(4.4)
			if activeCivilSirenToken ~= myToken or not isHighIntensityBossWaveActive() then
				break
			end
			task.wait(1.2)
			TweenService:Create(s, TweenInfo.new(4.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
				Volume = peakVol * 0.42,
				PlaybackSpeed = 0.39,
			}):Play()
			task.wait(5.0)
		end

		if s.Parent then
			tweenVolume(s, 0, 2.4)
		end
		task.wait(2.5)
		if host.Parent then
			host:Destroy()
		end
	end)
end

local function evaluateBossWaveAudioState()
	local active = isHighIntensityBossWaveActive()
	if active and not bossWaveWasActive then
		bossWaveWasActive = true
		spawnDistantCivilDefenseSiren()
	elseif not active and bossWaveWasActive then
		bossWaveWasActive = false
		activeCivilSirenToken += 1 -- gracefully wind down any in-progress siren cycle
	end
end

for _, bossAttr in ipairs({ "IsBossWave", "MissionStep", "HomeMenuActive", "InCommandLobby", "InsideAlienSpaceship" }) do
	localPlayer:GetAttributeChangedSignal(bossAttr):Connect(evaluateBossWaveAudioState)
end
for _, wsBossAttr in ipairs({ "IsBossWave", "MissionStep" }) do
	Workspace:GetAttributeChangedSignal(wsBossAttr):Connect(evaluateBossWaveAudioState)
end
task.defer(evaluateBossWaveAudioState)

--------------------------------------------------------------------------------
-- Distant SIREN (3D city emergency traffic, occasional)
--------------------------------------------------------------------------------
task.spawn(function()
	task.wait(20 + math.random() * 20)
	while true do
		local cam = Workspace.CurrentCamera
		if
			cam
			and masterScale() > 0.001
			and not bossWaveWasActive
			and not isInSkyCommandLobby()
			and not isInAlienSpaceship()
		then
			local camPos = cam.CFrame.Position
			local bearing = math.random() * math.pi * 2
			local dist = 220 + math.random() * 160
			local start = camPos + Vector3.new(math.cos(bearing) * dist, 18, math.sin(bearing) * dist)
			-- the siren "car" drives tangentially past, ~70 studs/s
			local drift = Vector3.new(-math.sin(bearing), 0, math.cos(bearing)) * 70

			local host = Instance.new("Part")
			host.Name = "WoDSirenEmitter"
			host.Size = Vector3.new(1, 1, 1)
			host.Anchored = true
			host.CanCollide = false
			host.CanQuery = false
			host.CanTouch = false
			host.CastShadow = false
			host.Transparency = 1
			host.CFrame = CFrame.new(start)
			host.Parent = Workspace

			local s = Instance.new("Sound")
			s.Name = "DistantSiren"
			s.SoundId = ASSETS.SirenTone
			s.Looped = true
			s.Volume = 0.20
			s.PlaybackSpeed = 0.78
			s.RollOffMode = Enum.RollOffMode.InverseTapered
			s.RollOffMinDistance = 60
			s.RollOffMaxDistance = 600
			s.SoundGroup = ambientGroup
			addEq(s, -2, 0, -10)
			s.Parent = host
			s:Play()

			local sweeps = 4 + math.random(0, 2)
			local elapsed = 0
			local abortedForIsolation = false
			for _ = 1, sweeps do
				if isInSkyCommandLobby() or isInAlienSpaceship() then
					abortedForIsolation = true
					break
				end
				TweenService:Create(s, TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { PlaybackSpeed = 1.26 }):Play()
				for _ = 1, 7 do
					task.wait(0.1)
					if isInSkyCommandLobby() or isInAlienSpaceship() then
						abortedForIsolation = true
						break
					end
					elapsed += 0.1
					host.CFrame = CFrame.new(start + drift * elapsed)
				end
				if abortedForIsolation then
					break
				end
				TweenService:Create(s, TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { PlaybackSpeed = 0.78 }):Play()
				for _ = 1, 7 do
					task.wait(0.1)
					if isInSkyCommandLobby() or isInAlienSpaceship() then
						abortedForIsolation = true
						break
					end
					elapsed += 0.1
					host.CFrame = CFrame.new(start + drift * elapsed)
				end
				if abortedForIsolation then
					break
				end
			end
			local fadeDur = if abortedForIsolation then 0.25 else 1.2
			tweenVolume(s, 0, fadeDur)
			task.wait(fadeDur + 0.1)
			host:Destroy()
		end
		task.wait(35 + math.random() * 40)
	end
end)

--------------------------------------------------------------------------------
-- HOLIDAY music box at the plaza tree (3D, ~120 studs)
--------------------------------------------------------------------------------
-- Jingle Bells chorus, semitones relative to the sample's base pitch; { semitone, beats }. -99 = rest.
local JINGLE_BELLS: { { number } } = {
	{ 4, 1 }, { 4, 1 }, { 4, 2 },
	{ 4, 1 }, { 4, 1 }, { 4, 2 },
	{ 4, 1 }, { 7, 1 }, { 0, 1.5 }, { 2, 0.5 }, { 4, 4 },
	{ 5, 1 }, { 5, 1 }, { 5, 1.5 }, { 5, 0.5 }, { 5, 1 }, { 4, 1 }, { 4, 1 }, { 4, 0.5 }, { 4, 0.5 },
	{ 4, 1 }, { 2, 1 }, { 2, 1 }, { 4, 1 }, { 2, 2 }, { 7, 2 },
	{ 4, 1 }, { 4, 1 }, { 4, 2 },
	{ 4, 1 }, { 4, 1 }, { 4, 2 },
	{ 4, 1 }, { 7, 1 }, { 0, 1.5 }, { 2, 0.5 }, { 4, 4 },
	{ 5, 1 }, { 5, 1 }, { 5, 1.5 }, { 5, 0.5 }, { 5, 1 }, { 4, 1 }, { 4, 1 }, { 4, 0.5 }, { 4, 0.5 },
	{ 7, 1 }, { 7, 1 }, { 5, 1 }, { 2, 1 }, { 0, 4 },
}
local MUSIC_BPM = 152
local MUSIC_RANGE = 120
local MUSIC_TREE_NAMES = { "IronhavenPlazaTree", "PlazaWinterTree", "SnowyChristmasTree" }

local function findPlazaTree(): BasePart?
	-- Timeout: never Infinite-yield if LeoCity is late (streaming A/B or a slow WorldBuilder boot).
	local city = Workspace:FindFirstChild("LeoCity") or Workspace:WaitForChild("LeoCity", 15)
	local roots: { Instance } = { Workspace }
	if city then
		table.insert(roots, 1, city)
	end
	for _, name in ipairs(MUSIC_TREE_NAMES) do
		for _, root in ipairs(roots) do
			local found = root:FindFirstChild(name, true)
			if found then
				if found:IsA("BasePart") then
					return found
				elseif found:IsA("Model") then
					local trunk = found:FindFirstChild("TreeTrunk") or found.PrimaryPart or found:FindFirstChildWhichIsA("BasePart", true)
					if trunk and trunk:IsA("BasePart") then
						return trunk
					end
				end
			end
		end
	end
	return nil
end

task.spawn(function()
	local tree: BasePart? = nil
	local deadline = os.clock() + 90
	while not tree and os.clock() < deadline do
		tree = findPlazaTree()
		if not tree then
			task.wait(3)
		end
	end
	if not tree then
		print("[AmbientAudioController] No plaza Christmas tree found; holiday music layer idle.")
		return
	end

	local host = Instance.new("Part")
	host.Name = "WoDHolidayMusicEmitter"
	host.Size = Vector3.new(1, 1, 1)
	host.Anchored = true
	host.CanCollide = false
	host.CanQuery = false
	host.CanTouch = false
	host.CastShadow = false
	host.Transparency = 1
	host.CFrame = CFrame.new(tree.Position + Vector3.new(0, 10, 0))
	host.Parent = Workspace

	-- Small pool of note voices so overlapping ring-outs do not allocate per note
	local voices: { Sound } = {}
	for i = 1, 4 do
		local v = Instance.new("Sound")
		v.Name = "MusicBoxVoice" .. i
		v.SoundId = ASSETS.MusicBoxTone
		v.Looped = false
		v.Volume = 0.26
		v.RollOffMode = Enum.RollOffMode.InverseTapered
		v.RollOffMinDistance = 24
		v.RollOffMaxDistance = MUSIC_RANGE
		v.SoundGroup = musicGroup
		addEq(v, -4, 2, 4)
		v.Parent = host
		voices[i] = v
	end
	localPlayer:SetAttribute("HolidayMusicActive", true)

	local voiceIndex = 1
	local beat = 60 / MUSIC_BPM
	while host.Parent do
		local cam = Workspace.CurrentCamera
		local near = cam ~= nil and (cam.CFrame.Position - host.Position).Magnitude <= MUSIC_RANGE + 40
		if near and attrNumber("MusicVolume", 1) > 0.001 then
			for _, note in ipairs(JINGLE_BELLS) do
				local semitone, beats = note[1], note[2]
				if semitone > -90 then
					local v = voices[voiceIndex]
					voiceIndex = (voiceIndex % #voices) + 1
					v.PlaybackSpeed = 2 ^ (semitone / 12)
					v.TimePosition = 0
					v:Play()
				end
				task.wait(beats * beat)
				if not host.Parent then
					return
				end
			end
			task.wait(5)
		else
			task.wait(2)
		end
	end
end)

--------------------------------------------------------------------------------
-- ENGINE loop + CONTINUOUS PER-FRAME WEATHER & BOSS-WAVE SOUNDSCAPE MIXER
--------------------------------------------------------------------------------
local engineSound: Sound? = nil
local engineBaseSpeed = ASSETS.EngineSpeeds[1]
local ENGINE_IDLE_VOLUME = 0.10
local ENGINE_MAX_VOLUME = 0.24
local ENGINE_MAX_MPH = 90

task.spawn(function()
	local id, idx = pickLoadable(ASSETS.EngineCandidates)
	if not id then
		warn("[AmbientAudioController] No engine sample could be loaded; engine layer disabled.")
		return
	end
	engineBaseSpeed = ASSETS.EngineSpeeds[idx]
	local s = makeLoop("EngineLoop", id, engineBaseSpeed, engineGroup, folder)
	addEq(s, 8, -2, -18)
	engineSound = s
end)

local function isSeated(): boolean
	local char = localPlayer.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if hum and hum.SeatPart ~= nil then
		return true
	end
	return localPlayer:GetAttribute("IsDriving") == true or localPlayer:GetAttribute("InVehicle") == true
end

local smoothedRatio = 0
local engineAccum = 0

local function stepWeatherAndBossSoundscape(dt: number)
	local now = os.clock()
	local targets = activeWeatherTargets
	local inSkyLobby = (localPlayer:GetAttribute("InCommandLobby") == true)
	local inSpaceship = (localPlayer:GetAttribute("InsideAlienSpaceship") == true)
	local inIsolatedZone = inSkyLobby or inSpaceship
	local fastIsolationFade = math.clamp(dt * 4.5, 0, 1)

	-- Smooth per-frame exponential damping across the full WeatherTransitionDuration (up to 38s)
	local transitionDur = math.clamp(targets.transitionDur, 3.5, 38.0)
	local weatherAlpha = math.clamp(dt / math.max(3.5, transitionDur * 0.45), 0, 1)

	curRain += (targets.rain - curRain) * weatherAlpha
	curSnow += (targets.snow - curSnow) * weatherAlpha
	curGust += (targets.gust - curGust) * weatherAlpha
	curWindNorm += (targets.windNorm - curWindNorm) * weatherAlpha
	curStorm += (targets.storm - curStorm) * weatherAlpha
	curBootFade = math.min(1.0, curBootFade + dt * 0.22) -- gentle 4.5s initial fade-in on join

	-- Organic multi-sine wind & storm swell envelopes (zero abrupt step jumps!)
	local gustWave = 0.5 + 0.5 * (0.64 * math.sin(now * 0.31) + 0.36 * math.sin(now * 0.71 + 1.3))
	local stormSwell = 0.5 + 0.5 * (0.70 * math.sin(now * 0.19 + 0.7) + 0.30 * math.sin(now * 0.47 + 2.4))
	local trafficSwell = 0.86 + 0.24 * (0.5 + 0.5 * math.sin(now * 0.16 + 2.1))

	-- 1. WIND BED: gradual 30-38s volume & pitch crossfade in City; ultra-soft <= 0.028 whisper in Sky Lobby; 0.0 in Spaceship
	local w = windSound
	if w and w.Parent then
		local targetWindVol: number
		local targetWindSpeed: number
		if inSpaceship then
			targetWindVol = 0.0
			targetWindSpeed = windBaseSpeed
		elseif inSkyLobby then
			targetWindVol = math.min(0.026, (0.017 + 0.008 * gustWave) * curBootFade)
			targetWindSpeed = windBaseSpeed * (1.02 + 0.04 * gustWave)
		else
			local weatherLift = math.clamp(curSnow * 0.70 + curRain * 0.55 + curWindNorm * 0.35, 0, 1)
			local baseWindVol = WIND_CALM_VOLUME + (WIND_MAX_VOLUME - WIND_CALM_VOLUME) * weatherLift
			local gustBoost = 1.0 + 0.44 * curGust * gustWave
			targetWindVol = baseWindVol * gustBoost * curBootFade
			targetWindSpeed = windBaseSpeed * (0.95 + 0.17 * curWindNorm + 0.11 * curGust * gustWave)
		end

		if targetWindVol > 0.0008 or w.Volume > 0.0008 then
			if not w.IsPlaying then
				w.Volume = 0
				w:Play()
			end
			local windFollow = if inIsolatedZone and w.Volume > targetWindVol
				then fastIsolationFade
				else math.clamp(dt * 1.8, 0, 1)
			w.Volume += (targetWindVol - w.Volume) * windFollow
			w.PlaybackSpeed += (targetWindSpeed - w.PlaybackSpeed) * windFollow
		elseif w.IsPlaying then
			w.Volume = 0
			w:Stop()
		end
	end

	-- 2. RAIN PATTER BED: smooth 30-38s fade-in/out in City; fast 0.0 silence in Sky Lobby / Spaceship
	local r = rainSound
	if r and r.Parent then
		local targetRainVol = if inIsolatedZone
			then 0.0
			else (RAIN_MAX_VOLUME * curRain * (0.88 + 0.22 * gustWave) * curBootFade)
		local targetRainSpeed = rainBaseSpeed * (0.95 + 0.08 * curRain + 0.05 * curGust * gustWave)
		if targetRainVol > 0.0015 or r.Volume > 0.0015 then
			if not r.IsPlaying and not inIsolatedZone then
				r.Volume = 0
				r:Play()
			end
			local rainFollow = if inIsolatedZone then fastIsolationFade else math.clamp(dt * 2.0, 0, 1)
			r.Volume += (targetRainVol - r.Volume) * rainFollow
			r.PlaybackSpeed += (targetRainSpeed - r.PlaybackSpeed) * rainFollow
			if inIsolatedZone and r.Volume <= 0.0015 and r.IsPlaying then
				r.Volume = 0
				r:Stop()
			end
		elseif r.IsPlaying then
			r.Volume = 0
			r:Stop()
		end
	end

	-- 3. DISTANT STORM AMBIENCE BED: deep rolling cloud/blizzard pressure in City; 0.0 in Sky Lobby / Spaceship
	local st = stormSound
	if st and st.Parent then
		local targetStormVol = if inIsolatedZone
			then 0.0
			else (STORM_MAX_VOLUME * curStorm * (0.80 + 0.34 * stormSwell) * curBootFade)
		local targetStormSpeed = stormBaseSpeed * (0.94 + 0.12 * curStorm + 0.05 * stormSwell)
		if targetStormVol > 0.0015 or st.Volume > 0.0015 then
			if not st.IsPlaying and not inIsolatedZone then
				st.Volume = 0
				st:Play()
			end
			local stormFollow = if inIsolatedZone then fastIsolationFade else math.clamp(dt * 1.6, 0, 1)
			st.Volume += (targetStormVol - st.Volume) * stormFollow
			st.PlaybackSpeed += (targetStormSpeed - st.PlaybackSpeed) * stormFollow
			if inIsolatedZone and st.Volume <= 0.0015 and st.IsPlaying then
				st.Volume = 0
				st:Stop()
			end
		elseif st.IsPlaying then
			st.Volume = 0
			st:Stop()
		end
	end

	-- 4. DISTANT TRAFFIC BED (`impact_explosion_03.mp3` at 0.14x): 0.0 silence in Sky Lobby / Spaceship!
	local t = trafficSound
	if t and t.Parent then
		local targetTrafficVol = 0.0
		if not inIsolatedZone then
			local cam = Workspace.CurrentCamera
			local goalEdge = 1.0
			if cam then
				local p = cam.CFrame.Position
				local extent = math.max(math.abs(p.X), math.abs(p.Z))
				goalEdge = math.clamp(1.25 - extent / 1600, 0.25, 1.0)
			end
			curTrafficEdge += (goalEdge - curTrafficEdge) * math.clamp(dt * 0.8, 0, 1)
			local weatherDuck = 1.0 - 0.28 * math.clamp(curRain * 0.85 + curSnow * 0.65, 0, 1)
			targetTrafficVol = TRAFFIC_BASE_VOLUME * curTrafficEdge * weatherDuck * trafficSwell * curBootFade
		end

		if targetTrafficVol > 0.0015 or t.Volume > 0.0015 then
			if not t.IsPlaying and not inIsolatedZone then
				t.Volume = 0
				t:Play()
			end
			local trafficFollow = if inIsolatedZone then fastIsolationFade else math.clamp(dt * 1.2, 0, 1)
			t.Volume += (targetTrafficVol - t.Volume) * trafficFollow
			if inIsolatedZone and t.Volume <= 0.0015 and t.IsPlaying then
				t.Volume = 0
				t:Stop()
			end
		elseif t.IsPlaying then
			t.Volume = 0
			t:Stop()
		end
	end

	-- 5. SUBTLE BOSS-WAVE ATMOSPHERIC TENSION UNDERTONE (0.0 in Sky Lobby / Spaceship!)
	local bt = bossTensionSound
	if bt and bt.Parent then
		local wantBoss = if (not inIsolatedZone and isHighIntensityBossWaveActive()) then 1.0 else 0.0
		local tensionRate = if inIsolatedZone
			then (dt * 4.5)
			elseif wantBoss > curBossTension then (dt / 4.5)
			else (dt / 6.0)
		curBossTension += (wantBoss - curBossTension) * math.clamp(tensionRate, 0, 1)

		if (not inIsolatedZone and curBossTension > 0.002) or bt.Volume > 0.0015 then
			if not bt.IsPlaying and not inIsolatedZone then
				bt.Volume = 0
				bt:Play()
			end
			local pulse = 0.84 + 0.28 * (0.5 + 0.5 * math.sin(now * 0.55))
			local targetTensionVol = if inIsolatedZone then 0.0 else (BOSS_TENSION_MAX_VOLUME * curBossTension * pulse)
			local targetTensionSpeed = tensionBaseSpeed * (0.96 + 0.08 * math.sin(now * 0.28))
			local btFollow = if inIsolatedZone then fastIsolationFade else math.clamp(dt * 2.2, 0, 1)
			bt.Volume += (targetTensionVol - bt.Volume) * btFollow
			bt.PlaybackSpeed += (targetTensionSpeed - bt.PlaybackSpeed) * math.clamp(dt * 1.8, 0, 1)
			if inIsolatedZone and bt.Volume <= 0.0015 and bt.IsPlaying then
				bt.Volume = 0
				bt:Stop()
			end
		elseif bt.IsPlaying then
			bt.Volume = 0
			bt:Stop()
		end
	end
end

RunService.Heartbeat:Connect(function(rawDt: number)
	local dt = math.clamp(rawDt, 1 / 240, 0.25)
	stepWeatherAndBossSoundscape(dt)

	local s = engineSound
	if not s or not s.Parent then
		return
	end
	engineAccum += dt
	if engineAccum < 0.05 then
		return
	end
	local step = engineAccum
	engineAccum = 0

	local seated = (not isInSkyCommandLobby() and not isInAlienSpaceship()) and isSeated()
	local mph = tonumber(localPlayer:GetAttribute("VehicleSpeedMPH")) or 0
	local targetRatio = if seated then math.clamp(math.abs(mph) / ENGINE_MAX_MPH, 0, 1) else 0
	-- engines spool slower than they slow down; smooth both ways
	local k = if targetRatio > smoothedRatio then 2.2 else 3.0
	smoothedRatio += (targetRatio - smoothedRatio) * math.clamp(step * k, 0, 1)

	if seated then
		if not s.IsPlaying then
			s.Volume = 0
			s:Play()
		end
		local boosting = localPlayer:GetAttribute("IsBoosting") == true
		local targetVolume = ENGINE_IDLE_VOLUME + (ENGINE_MAX_VOLUME - ENGINE_IDLE_VOLUME) * smoothedRatio + (if boosting then 0.04 else 0)
		s.Volume += (targetVolume - s.Volume) * math.clamp(step * 4, 0, 1)
		-- 0.5x idle chug -> ~1.2x at top speed; a bounded ratio, never a rising whine
		s.PlaybackSpeed = engineBaseSpeed * (1 + 1.4 * smoothedRatio) + (if boosting then 0.08 else 0)
	else
		if s.IsPlaying then
			s.Volume += (0 - s.Volume) * math.clamp(step * 5, 0, 1)
			if s.Volume < 0.005 then
				s:Stop()
			end
		end
	end
end)

print("[AmbientAudioController] Ambient bed online (30-38s weather crossfades + rain/storm layers + boss siren undertone + traffic + plaza music box + engine loop).")

--!strict
--[[
	ClientWeatherAndQualityController.client.luau
	World of Destruction - client-side weather particles + device quality guard.

	WEATHER (cheap, camera-attached; never a world-wide server emitter)
	  * One invisible anchor part follows the camera (leads ahead when driving fast).
	  * SnowEmitter + RainEmitter on that anchor. Rates, wind vectors, and snowflake scale come from
	    Workspace attributes published by WeatherTimeService and crossfade smoothly with Sine.InOut
	    over WeatherTransitionDuration (38.0s natural cycle, 5.5s manual Settings choice) in Heartbeat,
	    with dry crisp baseline ("OvercastCold" -> 0 precipitation, cold breath puffs still active)
	    and sinusoidal 3D wind swirl on falling snowflakes.
	  * Cold breath: tiny puffs from the character's head while on foot (not when seated in a car).
	  * Round 4 (D3): client-local snow cap on the player's car roof, fading in over 60 s of HeavySnow
	    (Anchored + CFrame follow; no WeldConstraint, CanCollide/CanQuery false, not in the part budget).
	  * Soft edge vignette (4 gradient strips, no image assets) under all HUD layers; off on Low tier.
	  * Depth-of-field FocusDistance tracks the player's car/character so it is always inside the sharp window.

	QUALITY GUARD
	  Tier detection (High / Medium / Low):
	    - Touch-only device (no keyboard) with a short viewport side (< 760 px, phones) -> Low
	    - Touch-only device with a larger viewport (iPads)                                -> Medium
	    - UserGameSettings.SavedQualityLevel 1-3 -> Low, 4-6 -> Medium (when not Automatic)
	    - Everything else -> High
	  Runtime watchdog (after 18 s boot grace + LeoCityReady + no active StoryCutscenePlaying):
	  if the 5 s average FPS stays < 26 for three consecutive windows the tier drops one
	  step (floor Low); if it stays >= 48 for three consecutive windows it climbs back, never above ceiling.
	  Tier effects (local only; server-replicated values are untouched except Enabled flags):
	    High   : particle scale 1.0, DoF on, SunRays on, Bloom on, Clouds on
	    Medium : particle scale 0.55, DoF off, SunRays off, Bloom on, Clouds on
	    Low    : particle scale 0.3, DoF off, SunRays off, Bloom off, breath off, Clouds OFF (local only)
	  Settings hooks (stubs for the Settings UI, read as LocalPlayer attributes):
	    GraphicsQuality         "Auto" | "Low" | "Medium" | "High"   (default "Auto")
	    WeatherParticlesEnabled bool (default true)
	    PostFXEnabled           bool (default true)
	    VignetteEnabled         bool (default true)
	    CloudsEnabled           bool (default true; false forces the cloud deck off on any tier)
	    WeatherMode             "Snowy" | "Rainy" | "Sunny" (already written by the Settings weather tile)
	  Published for HUD / debugging:
	    ActiveGraphicsTier (string), DetectedGraphicsTier (string), MeasuredFPS (number)
]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer

type Tier = "Low" | "Medium" | "High"

local TIER_ORDER: { Tier } = { "Low", "Medium", "High" }
local TIER_INDEX: { [string]: number } = { Low = 1, Medium = 2, High = 3 }

local TIER_CONFIG: { [string]: { particleScale: number, dof: boolean, sunRays: boolean, bloom: boolean, breath: boolean, clouds: boolean } } = {
	High = { particleScale = 1.0, dof = true, sunRays = false, bloom = true, breath = true, clouds = true },
	Medium = { particleScale = 0.6, dof = false, sunRays = false, bloom = true, breath = true, clouds = true },
	-- Low: volumetric Clouds are the most expensive sky feature on phones (temporal upsample pass);
	-- the Atmosphere alone keeps the sky grey-blue overcast, so the deck is disabled locally here.
	Low = { particleScale = 0.35, dof = false, sunRays = false, bloom = false, breath = false, clouds = false },
}

--------------------------------------------------------------------------------
-- Settings attribute defaults (Settings UI may overwrite these)
--------------------------------------------------------------------------------
if localPlayer:GetAttribute("GraphicsQuality") == nil then
	localPlayer:SetAttribute("GraphicsQuality", "Auto")
end
if localPlayer:GetAttribute("WeatherParticlesEnabled") == nil then
	localPlayer:SetAttribute("WeatherParticlesEnabled", true)
end
if localPlayer:GetAttribute("PostFXEnabled") == nil then
	localPlayer:SetAttribute("PostFXEnabled", true)
end

--------------------------------------------------------------------------------
-- Device tier detection
--------------------------------------------------------------------------------
local function getViewportShortSide(): number
	local cam = Workspace.CurrentCamera
	if cam then
		local vp = cam.ViewportSize
		return math.min(vp.X, vp.Y)
	end
	return 1080
end

local function getSavedQualityLevel(): number
	-- 0 = Automatic, 1..10 = manual level. pcall: UserGameSettings can be unavailable in some test harnesses.
	local ok, level = pcall(function()
		local ugs = UserSettings():GetService("UserGameSettings")
		local setting = ugs.SavedQualityLevel
		return setting.Value
	end)
	if ok and typeof(level) == "number" then
		return level
	end
	return 0
end

local function detectDeviceTier(): Tier
	local touchOnly = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled and not UserInputService.GamepadEnabled
	local shortSide = getViewportShortSide()
	local tier: Tier = "High"

	if touchOnly then
		tier = if shortSide < 760 then "Low" else "Medium"
	end

	local saved = getSavedQualityLevel()
	if saved >= 1 and saved <= 3 then
		tier = "Low"
	elseif saved >= 4 and saved <= 6 and tier == "High" then
		tier = "Medium"
	end

	return tier
end

local detectedTier: Tier = detectDeviceTier()
local activeTier: Tier = detectedTier
localPlayer:SetAttribute("DetectedGraphicsTier", detectedTier)

--------------------------------------------------------------------------------
-- Post-effect scaling (Enabled flags only; server owns the numeric values)
--------------------------------------------------------------------------------
local function findEffect(className: string): Instance?
	return Lighting:FindFirstChildOfClass(className)
end

local function applyPostFxForTier(tier: Tier)
	local cfg = TIER_CONFIG[tier]
	local postEnabled = localPlayer:GetAttribute("PostFXEnabled") ~= false

	local dof = findEffect("DepthOfFieldEffect")
	if dof and dof:IsA("DepthOfFieldEffect") then
		dof.Enabled = false
		dof.FarIntensity = 0
	end
	local sunRays = findEffect("SunRaysEffect")
	if sunRays and sunRays:IsA("SunRaysEffect") then
		sunRays.Enabled = postEnabled and cfg.sunRays
	end
	local bloom = findEffect("BloomEffect")
	if bloom and bloom:IsA("BloomEffect") then
		bloom.Enabled = postEnabled and cfg.bloom
		-- Clamp bloom locally so cold overcast skies and headlights never produce blinding white glare
		if bloom.Intensity > 0.28 then
			bloom.Intensity = 0.28
		end
		if bloom.Threshold < 1.80 then
			bloom.Threshold = 1.80
		end
	end
	-- ColorCorrection is nearly free and carries the whole grade; keep it unless PostFX is fully off
	local cc = findEffect("ColorCorrectionEffect")
	if cc and cc:IsA("ColorCorrectionEffect") then
		cc.Enabled = postEnabled
	end

	-- Volumetric cloud deck (Workspace.Terrain.Clouds, owned by GraphicsAndAtmosphereService). Client-side
	-- Enabled flips are local only and never replicate, so the server stack is untouched.
	-- Note: the Studio log line "shader CloudsUpsampleNoHistoryFS is not available" is emitted by the
	-- engine's Metal shader pack on macOS (first-frame "no history" variant of the clouds temporal
	-- upsample) and is not something Lua can influence; clouds still render via the history path.
	local clouds = Workspace.Terrain:FindFirstChildOfClass("Clouds")
	if clouds then
		local wantClouds = cfg.clouds and localPlayer:GetAttribute("CloudsEnabled") ~= false
		if clouds.Enabled ~= wantClouds then
			clouds.Enabled = wantClouds
		end
	end
end

local postFxPending = false
local function scheduleApplyPostFx()
	if postFxPending then
		return
	end
	postFxPending = true
	task.spawn(function()
		postFxPending = false
		applyPostFxForTier(activeTier)
	end)
end

-- Effects may be created by the server a moment after this script starts
Lighting.ChildAdded:Connect(function()
	scheduleApplyPostFx()
end)
Workspace.Terrain.ChildAdded:Connect(function(child: Instance)
	if child:IsA("Clouds") then
		scheduleApplyPostFx()
		-- A server-side re-enable (self-heal) would replicate Enabled=true; re-assert the local tier choice.
		child:GetPropertyChangedSignal("Enabled"):Connect(function()
			scheduleApplyPostFx()
		end)
	end
end)
do
	local existingClouds = Workspace.Terrain:FindFirstChildOfClass("Clouds")
	if existingClouds then
		existingClouds:GetPropertyChangedSignal("Enabled"):Connect(function()
			scheduleApplyPostFx()
		end)
	end
end

--------------------------------------------------------------------------------
-- Weather anchor + emitters
--------------------------------------------------------------------------------
local existingAnchor = Workspace:FindFirstChild("WoDClientWeatherAnchor")
if existingAnchor then
	existingAnchor:Destroy()
end

local anchor = Instance.new("Part")
anchor.Name = "WoDClientWeatherAnchor"
anchor.Size = Vector3.new(70, 2, 70)
anchor.Anchored = true
anchor.CanCollide = false
anchor.CanQuery = false
anchor.CanTouch = false
anchor.CastShadow = false
anchor.Transparency = 1
anchor.Position = Vector3.new(0, 60, 0)
anchor.Parent = Workspace

local snowEmitter = Instance.new("ParticleEmitter")
snowEmitter.Name = "SnowEmitter"
snowEmitter.Color = ColorSequence.new(Color3.fromRGB(226, 232, 240))
snowEmitter.LightEmission = 0.2
snowEmitter.LightInfluence = 0.6
snowEmitter.Size = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.22, 0.06),
	NumberSequenceKeypoint.new(0.5, 0.3, 0.08),
	NumberSequenceKeypoint.new(1, 0.18),
})
snowEmitter.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.9),
	NumberSequenceKeypoint.new(0.1, 0.3),
	NumberSequenceKeypoint.new(0.85, 0.4),
	NumberSequenceKeypoint.new(1, 1),
})
snowEmitter.Lifetime = NumberRange.new(2.6, 3.6)
snowEmitter.Speed = NumberRange.new(9, 14)
snowEmitter.SpreadAngle = Vector2.new(22, 22)
snowEmitter.Acceleration = Vector3.new(-3, -2, 1.5)
snowEmitter.Drag = 0.6
snowEmitter.RotSpeed = NumberRange.new(-60, 60)
snowEmitter.Rotation = NumberRange.new(0, 360)
snowEmitter.EmissionDirection = Enum.NormalId.Bottom
snowEmitter.Rate = 0
snowEmitter.Enabled = true
snowEmitter.Parent = anchor

local rainEmitter = Instance.new("ParticleEmitter")
rainEmitter.Name = "RainEmitter"
rainEmitter.Color = ColorSequence.new(Color3.fromRGB(170, 184, 202))
rainEmitter.LightEmission = 0.1
rainEmitter.LightInfluence = 0.8
rainEmitter.Size = NumberSequence.new(0.1, 0.14)
rainEmitter.Squash = NumberSequence.new(2.4) -- stretch along velocity into streaks
rainEmitter.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.8),
	NumberSequenceKeypoint.new(0.15, 0.5),
	NumberSequenceKeypoint.new(1, 0.85),
})
rainEmitter.Lifetime = NumberRange.new(0.55, 0.75)
rainEmitter.Speed = NumberRange.new(62, 78)
rainEmitter.SpreadAngle = Vector2.new(3, 3)
rainEmitter.Acceleration = Vector3.new(-6, -40, 2)
rainEmitter.Orientation = Enum.ParticleOrientation.VelocityParallel
rainEmitter.EmissionDirection = Enum.NormalId.Bottom
rainEmitter.Rate = 0
rainEmitter.Enabled = false
rainEmitter.Parent = anchor

-- Ground-skimming street sheen anchor (follows road elevation ahead of camera for subtle wet splash mist & snow spindrift)
local existingGroundAnchor = Workspace:FindFirstChild("WoDClientGroundWeatherAnchor")
if existingGroundAnchor then
	existingGroundAnchor:Destroy()
end

local groundAnchor = Instance.new("Part")
groundAnchor.Name = "WoDClientGroundWeatherAnchor"
groundAnchor.Size = Vector3.new(54, 0.5, 54)
groundAnchor.Anchored = true
groundAnchor.CanCollide = false
groundAnchor.CanQuery = false
groundAnchor.CanTouch = false
groundAnchor.CastShadow = false
groundAnchor.Transparency = 1
groundAnchor.Position = Vector3.new(0, 1.0, 0)
groundAnchor.Parent = Workspace

local roadSplashMistEmitter = Instance.new("ParticleEmitter")
roadSplashMistEmitter.Name = "RoadSplashMistEmitter"
roadSplashMistEmitter.Color = ColorSequence.new(Color3.fromRGB(178, 192, 208))
roadSplashMistEmitter.LightEmission = 0.08
roadSplashMistEmitter.LightInfluence = 0.85
roadSplashMistEmitter.Size = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.35),
	NumberSequenceKeypoint.new(0.45, 0.95),
	NumberSequenceKeypoint.new(1, 1.55),
})
roadSplashMistEmitter.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.94),
	NumberSequenceKeypoint.new(0.30, 0.80),
	NumberSequenceKeypoint.new(1, 1.0),
})
roadSplashMistEmitter.Lifetime = NumberRange.new(0.45, 0.75)
roadSplashMistEmitter.Speed = NumberRange.new(1.4, 3.2)
roadSplashMistEmitter.SpreadAngle = Vector2.new(55, 55)
roadSplashMistEmitter.Acceleration = Vector3.new(-2.0, -4.5, 1.0)
roadSplashMistEmitter.Drag = 1.8
roadSplashMistEmitter.EmissionDirection = Enum.NormalId.Top
roadSplashMistEmitter.Rate = 0
roadSplashMistEmitter.Enabled = false
roadSplashMistEmitter.Parent = groundAnchor

local snowSpindriftEmitter = Instance.new("ParticleEmitter")
snowSpindriftEmitter.Name = "SnowSpindriftEmitter"
snowSpindriftEmitter.Color = ColorSequence.new(Color3.fromRGB(220, 228, 238))
snowSpindriftEmitter.LightEmission = 0.14
snowSpindriftEmitter.LightInfluence = 0.75
snowSpindriftEmitter.Size = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.25),
	NumberSequenceKeypoint.new(0.5, 0.72),
	NumberSequenceKeypoint.new(1, 1.25),
})
snowSpindriftEmitter.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.95),
	NumberSequenceKeypoint.new(0.35, 0.76),
	NumberSequenceKeypoint.new(1, 1.0),
})
snowSpindriftEmitter.Lifetime = NumberRange.new(1.1, 1.7)
snowSpindriftEmitter.Speed = NumberRange.new(2.2, 4.8)
snowSpindriftEmitter.SpreadAngle = Vector2.new(65, 18)
snowSpindriftEmitter.Acceleration = Vector3.new(-3.5, 0.25, 1.5)
snowSpindriftEmitter.Drag = 1.1
snowSpindriftEmitter.EmissionDirection = Enum.NormalId.Top
snowSpindriftEmitter.Rate = 0
snowSpindriftEmitter.Enabled = false
snowSpindriftEmitter.Parent = groundAnchor

--------------------------------------------------------------------------------
-- Event-cached street puddles & frost curb overlays (zero GetDescendants scans)
--------------------------------------------------------------------------------
local cachedStormPuddles: { BasePart } = {}
local cachedStormPuddleIdx: { [BasePart]: number } = {}
local cachedFrostOverlays: { BasePart } = {}
local cachedFrostOverlayIdx: { [BasePart]: number } = {}

local function registerTaggedSurfacePart(inst: Instance, list: { BasePart }, indexMap: { [BasePart]: number })
	if not inst:IsA("BasePart") or indexMap[inst] ~= nil then
		return
	end
	table.insert(list, inst)
	indexMap[inst] = #list
end

local function unregisterTaggedSurfacePart(inst: Instance, list: { BasePart }, indexMap: { [BasePart]: number })
	if not inst:IsA("BasePart") then
		return
	end
	local idx = indexMap[inst]
	if not idx then
		return
	end
	local lastIdx = #list
	if idx ~= lastIdx then
		local tail = list[lastIdx]
		list[idx] = tail
		indexMap[tail] = idx
	end
	list[lastIdx] = nil
	indexMap[inst] = nil
end

for _, inst in ipairs(CollectionService:GetTagged("StormPuddle")) do
	registerTaggedSurfacePart(inst, cachedStormPuddles, cachedStormPuddleIdx)
end
CollectionService:GetInstanceAddedSignal("StormPuddle"):Connect(function(inst: Instance)
	registerTaggedSurfacePart(inst, cachedStormPuddles, cachedStormPuddleIdx)
end)
CollectionService:GetInstanceRemovedSignal("StormPuddle"):Connect(function(inst: Instance)
	unregisterTaggedSurfacePart(inst, cachedStormPuddles, cachedStormPuddleIdx)
end)

for _, inst in ipairs(CollectionService:GetTagged("FrostCurbOverlay")) do
	registerTaggedSurfacePart(inst, cachedFrostOverlays, cachedFrostOverlayIdx)
end
CollectionService:GetInstanceAddedSignal("FrostCurbOverlay"):Connect(function(inst: Instance)
	registerTaggedSurfacePart(inst, cachedFrostOverlays, cachedFrostOverlayIdx)
end)
CollectionService:GetInstanceRemovedSignal("FrostCurbOverlay"):Connect(function(inst: Instance)
	unregisterTaggedSurfacePart(inst, cachedFrostOverlays, cachedFrostOverlayIdx)
end)

--------------------------------------------------------------------------------
-- Weather state from server attributes (continuous Heartbeat interpolation + 3D wind swirl + road sheen)
--------------------------------------------------------------------------------
local rainGustTarget = 1.0
local rainGustCurrent = 1.0

-- Snow gust state: WindGust (0..1, from WeatherTimeService) drives periodic 2.5-4 s gusts that tilt the
-- snow emitter sideways and swell flake density, eased smoothly in Heartbeat.
local snowGustTarget = 1.0
local snowGustCurrent = 1.0
local snowGustRateTarget = 1.0
local snowGustRateCurrent = 1.0

-- Precipitation rates, wind vectors, snowflake scale, sleet tint, and road puddle/snow sheen interpolate
-- smoothly over WeatherTransitionDuration (38.0s natural cycle, 5.5s player choice) using Sine.InOut.
local snowRateStart = 0.0
local snowRateTarget = 0.0
local snowRateCurrent = 0.0

local rainRateStart = 0.0
local rainRateTarget = 0.0
local rainRateCurrent = 0.0

local windXStart = -2.2
local windXTarget = -2.2
local windXCurrent = -2.2

local windZStart = 1.0
local windZTarget = 1.0
local windZCurrent = 1.0

local flakeScaleStart = 0.85
local flakeScaleTarget = 0.85
local flakeScaleCurrent = 0.85

local windGustStart = 0.12
local windGustTarget = 0.12
local windGustCurrent = 0.12

local sleetBlendStart = 0.0
local sleetBlendTarget = 0.0
local sleetBlendCurrent = 0.0

local puddleSheenStart = 0.0
local puddleSheenTarget = 0.0
local puddleSheenCurrent = 0.0

local snowSheenStart = 0.0
local snowSheenTarget = 0.0
local snowSheenCurrent = 0.0

local frostTargetTransparencyStart = 1.0
local frostTargetTransparencyGoal = 1.0
local frostTargetTransparencyCurrent = 1.0

local rateTransitionSeconds = 38.0
local weatherBlendDuration = 38.0
local weatherBlendElapsed = 38.0
local hasInitializedWeatherState = false
local wasIndoorWeatherSuppressed = false
local outdoorExposureAlpha = 1.0 -- smoothly ramps 0 -> 1 over 1.35s when stepping outdoors from a Safe Shelter / roof
local swirlClock = 0.0

-- Throttled 5 Hz physical overhead roof detector (catches Safe Shelter roofs, parking decks & tunnels)
local overheadRoofRayParams = RaycastParams.new()
overheadRoofRayParams.FilterType = Enum.RaycastFilterType.Exclude
overheadRoofRayParams.IgnoreWater = true
local overheadFilterList: { Instance } = { anchor, groundAnchor }
local cachedOverheadChar: Model? = nil
local cachedOverheadVeh: Model? = nil
local hasPhysicalOverheadRoof = false
local roofProbeAccum = 0.25

local function isIndoorDimensionOrShelterAttribute(): boolean
	return localPlayer:GetAttribute("InCommandLobby") == true
		or localPlayer:GetAttribute("InsideAlienSpaceship") == true
		or localPlayer:GetAttribute("InsideSafeShelter") == true
		or localPlayer:GetAttribute("InSafeShelter") == true
end

local function isOutdoorWeatherSuppressed(): boolean
	return isIndoorDimensionOrShelterAttribute() or hasPhysicalOverheadRoof
end

local function probePhysicalOverheadRoof()
	if isIndoorDimensionOrShelterAttribute() then
		hasPhysicalOverheadRoof = true
		return
	end
	local char = localPlayer.Character
	local probeOrigin: Vector3? = nil
	local activeVeh: Model? = nil
	if char then
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and hum.SeatPart then
			activeVeh = hum.SeatPart:FindFirstAncestorOfClass("Model")
			local root = if activeVeh then (activeVeh.PrimaryPart or activeVeh:FindFirstChild("Chassis")) else nil
			if root and root:IsA("BasePart") then
				probeOrigin = root.Position + Vector3.new(0, 1.5, 0)
			else
				probeOrigin = hum.SeatPart.Position + Vector3.new(0, 1.5, 0)
			end
		else
			local hrp = char:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				probeOrigin = hrp.Position + Vector3.new(0, 1.6, 0)
			end
		end
	end
	if not probeOrigin then
		local cam = Workspace.CurrentCamera
		if cam then
			probeOrigin = cam.CFrame.Position
		end
	end
	if not probeOrigin then
		hasPhysicalOverheadRoof = false
		return
	end

	if char ~= cachedOverheadChar or activeVeh ~= cachedOverheadVeh then
		cachedOverheadChar = char
		cachedOverheadVeh = activeVeh
		table.clear(overheadFilterList)
		table.insert(overheadFilterList, anchor)
		table.insert(overheadFilterList, groundAnchor)
		if char then
			table.insert(overheadFilterList, char)
		end
		if activeVeh then
			table.insert(overheadFilterList, activeVeh)
		end
		local mothership = Workspace:FindFirstChild("LeoCityAlienMothership")
		if mothership then
			table.insert(overheadFilterList, mothership)
		end
		local leoCity = Workspace:FindFirstChild("LeoCity")
		local trees = if leoCity then leoCity:FindFirstChild("Trees") else nil
		if trees then
			table.insert(overheadFilterList, trees)
		end
		overheadRoofRayParams.FilterDescendantsInstances = overheadFilterList
	end

	local curOrigin = probeOrigin
	local remHeight = 46.0
	local foundRoof = false
	for _ = 1, 3 do
		if remHeight <= 0.5 then
			break
		end
		local hit = Workspace:Raycast(curOrigin, Vector3.new(0, remHeight, 0), overheadRoofRayParams)
		if not hit then
			break
		end
		local hitInst = hit.Instance
		if hitInst:IsA("BasePart") then
			local isShelterStructure = false
			local anc: Instance? = hitInst
			while anc and anc ~= Workspace do
				local nm = anc.Name
				if
					CollectionService:HasTag(anc, "SafeShelter")
					or string.find(nm, "SafeShelter", 1, true) ~= nil
					or string.find(nm, "ShelterDome", 1, true) ~= nil
					or string.find(nm, "ShelterRoof", 1, true) ~= nil
					or string.find(nm, "CommandLobby", 1, true) ~= nil
				then
					isShelterStructure = true
					break
				end
				anc = anc.Parent
			end
			if isShelterStructure or (hitInst.CanCollide and hitInst.Transparency < 0.45 and hitInst.Size.X >= 6.0 and hitInst.Size.Z >= 6.0) then
				foundRoof = true
				break
			end
		end
		local step = math.max(0.35, hit.Distance + 0.35)
		curOrigin += Vector3.new(0, step, 0)
		remHeight -= step
	end
	hasPhysicalOverheadRoof = foundRoof
end

local function clearActivePrecipitationEmitters()
	snowEmitter.Rate = 0
	rainEmitter.Rate = 0
	roadSplashMistEmitter.Rate = 0
	snowSpindriftEmitter.Rate = 0
	if snowEmitter.Enabled then
		snowEmitter.Enabled = false
	end
	if rainEmitter.Enabled then
		rainEmitter.Enabled = false
	end
	if roadSplashMistEmitter.Enabled then
		roadSplashMistEmitter.Enabled = false
	end
	if snowSpindriftEmitter.Enabled then
		snowSpindriftEmitter.Enabled = false
	end
	pcall(function()
		snowEmitter:Clear()
		rainEmitter:Clear()
		roadSplashMistEmitter:Clear()
		snowSpindriftEmitter:Clear()
	end)
end

local function lerpNum(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function readNumberAttr(name: string, default: number): number
	local v = Workspace:GetAttribute(name)
	return if typeof(v) == "number" then v else default
end

local SNOW_FLAKE_COLOR = Color3.fromRGB(226, 232, 240)
local SLEET_GRAIN_COLOR = Color3.fromRGB(176, 188, 204)
local lastFlakeScaleApplied = -1.0
local lastSleetBlendApplied = -1.0

local function applySnowFlakeLook(flakeScale: number, sleetAlpha: number)
	local clampedSleet = math.clamp(sleetAlpha, 0.0, 1.0)
	if math.abs(flakeScale - lastFlakeScaleApplied) < 0.008 and math.abs(clampedSleet - lastSleetBlendApplied) < 0.015 then
		return
	end
	lastFlakeScaleApplied = flakeScale
	lastSleetBlendApplied = clampedSleet
	snowEmitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.22 * flakeScale, 0.06 * flakeScale),
		NumberSequenceKeypoint.new(0.5, 0.30 * flakeScale, 0.08 * flakeScale),
		NumberSequenceKeypoint.new(1, 0.18 * flakeScale),
	})
	-- Continuously crossfade snow flakes <-> sleet grains so mixed transitions never pop color or fall speed
	snowEmitter.Color = ColorSequence.new(SNOW_FLAKE_COLOR:Lerp(SLEET_GRAIN_COLOR, clampedSleet))
	local speedBoost = math.clamp((flakeScale - 0.85) * 3.0, -0.8, 2.0)
	local minSpd = lerpNum(8.8 + speedBoost, 16.0, clampedSleet)
	local maxSpd = lerpNum(13.6 + speedBoost, 24.0, clampedSleet)
	local minLife = lerpNum(2.7, 1.8, clampedSleet)
	local maxLife = lerpNum(3.8, 2.4, clampedSleet)
	snowEmitter.Speed = NumberRange.new(minSpd, maxSpd)
	snowEmitter.Lifetime = NumberRange.new(minLife, maxLife)
end

local lastAppliedPuddleSheen = -1.0
local lastAppliedSnowSheen = -1.0
local lastAppliedFrostGoalTrans = -1.0
local hasManualLocalWeatherOverride = false

local function stepSmoothStreetSheen(puddleSheen: number, snowSheen: number, frostVisibleTrans: number, forceSync: boolean)
	-- Only drive 60 FPS sub-stepped surface sheen while actively blending or when local WeatherMode overrides server
	local isBlending = (weatherBlendElapsed < weatherBlendDuration) or hasManualLocalWeatherOverride or forceSync
	if not isBlending then
		return
	end

	if forceSync or math.abs(puddleSheen - lastAppliedPuddleSheen) >= 0.003 then
		lastAppliedPuddleSheen = puddleSheen
		local puddleTrans = lerpNum(1.0, 0.16, puddleSheen)
		local puddleRefl = lerpNum(0.0, 0.28, puddleSheen)
		for idx = #cachedStormPuddles, 1, -1 do
			local puddle = cachedStormPuddles[idx]
			if puddle and puddle.Parent then
				puddle.Transparency = puddleTrans
				puddle.Reflectance = puddleRefl
			end
		end
	end

	if
		forceSync
		or math.abs(snowSheen - lastAppliedSnowSheen) >= 0.003
		or math.abs(frostVisibleTrans - lastAppliedFrostGoalTrans) >= 0.003
	then
		lastAppliedSnowSheen = snowSheen
		lastAppliedFrostGoalTrans = frostVisibleTrans
		local frostTrans = lerpNum(1.0, frostVisibleTrans, snowSheen)
		local frostRefl = lerpNum(0.0, 0.035, snowSheen)
		for idx = #cachedFrostOverlays, 1, -1 do
			local frost = cachedFrostOverlays[idx]
			if frost and frost.Parent then
				frost.Transparency = frostTrans
				frost.Reflectance = frostRefl
			end
		end
	end
end

local function refreshEmitterRates()
	local suppressedNow = isOutdoorWeatherSuppressed()
	if suppressedNow then
		wasIndoorWeatherSuppressed = true
		outdoorExposureAlpha = 0.0
		clearActivePrecipitationEmitters()
	elseif wasIndoorWeatherSuppressed then
		-- Stepping back outdoors from InsideSafeShelter / InsideAlienSpaceship / InCommandLobby:
		-- keep weather targets continuous and ramp outdoorExposureAlpha 0 -> 1 smoothly with zero pop!
		wasIndoorWeatherSuppressed = false
		outdoorExposureAlpha = 0.0
	end

	local cfg = TIER_CONFIG[activeTier]
	local particlesEnabled = localPlayer:GetAttribute("WeatherParticlesEnabled") ~= false
	local scale = if particlesEnabled then cfg.particleScale else 0.0

	local isSnowing = Workspace:GetAttribute("IsSnowing") == true
	local isRaining = Workspace:GetAttribute("IsRaining") == true
	local snowRate = readNumberAttr("SnowRate", 0)
	local rainRate = readNumberAttr("RainRate", 0)
	local windX = readNumberAttr("WindX", -2.2)
	local windZ = readNumberAttr("WindZ", 1.0)
	local flakeScale = math.clamp(readNumberAttr("SnowFlakeScale", 0.95), 0.3, 2.5)
	local windGust = math.clamp(readNumberAttr("WindGust", 0.12), 0.0, 1.0)
	local rainSheenAttr = math.clamp(readNumberAttr("RainSheen", 0.05), 0.0, 1.0)
	local snowIntensityAttr = math.clamp(readNumberAttr("SnowIntensity", 0.0), 0.0, 1.0)
	local puddlesActive = Workspace:GetAttribute("PuddlesActive") == true
	local snowCoverActive = Workspace:GetAttribute("SnowCoverActive") == true
	local frostDustingActive = Workspace:GetAttribute("FrostDustingActive") == true
	rateTransitionSeconds = math.clamp(readNumberAttr("WeatherTransitionDuration", 38.0), 0.25, 120.0)

	-- Sync cleanly with the 4 Canonical Cold Overcast modes:
	--   1. "OvercastCold"   -> Crisp dry cold overcast baseline (0 snow, 0 rain; cold breath puffs still active!)
	--   2. "SnowFlurry"     -> Gentle swirling snow flurries (0 -> 95 over 38s, light curb frost sheen)
	--   3. "HeavySnowCover" -> Full winter snowfall & snow-covered streets (190 rate, 1.30 flake scale, full snow sheen)
	--   4. "ColdRainStorm"  -> Cold slate rain & reflective storm puddles (165 rain rate, wet puddle sheen)
	local wsWeather = Workspace:GetAttribute("WeatherName")
	local weatherName = if typeof(wsWeather) == "string" and wsWeather ~= ""
		then wsWeather
		else tostring(localPlayer:GetAttribute("WeatherName") or "OvercastCold")
	local mode = tostring(localPlayer:GetAttribute("WeatherMode") or "")
	hasManualLocalWeatherOverride = (mode == "Rainy" or mode == "Snowy" or mode == "Sunny")

	local nextPuddleSheen = if puddlesActive then math.clamp(rainSheenAttr / 0.80, 0.25, 1.0) else 0.0
	local nextSnowSheen = if snowCoverActive
		then 1.0
		elseif frostDustingActive then math.max(0.55, snowIntensityAttr)
		else 0.0
	local nextFrostTrans = if snowCoverActive then 0.0 elseif frostDustingActive then 0.38 else 0.65

	if weatherName == "OvercastCold" and not hasManualLocalWeatherOverride then
		isSnowing = false
		isRaining = false
		snowRate = 0
		rainRate = 0
		nextPuddleSheen = 0.0
		nextSnowSheen = 0.0
	elseif weatherName == "SnowFlurry" and not hasManualLocalWeatherOverride then
		isSnowing = true
		isRaining = false
		snowRate = if snowRate > 0 then snowRate else 95
		flakeScale = readNumberAttr("SnowFlakeScale", 0.95)
		nextPuddleSheen = 0.0
		nextSnowSheen = 0.62
		nextFrostTrans = 0.38
	elseif (weatherName == "HeavySnowCover" or weatherName == "WinterSnow") and not hasManualLocalWeatherOverride then
		isSnowing = true
		isRaining = false
		snowRate = if snowRate > 0 then snowRate else 190
		flakeScale = readNumberAttr("SnowFlakeScale", 1.30)
		nextPuddleSheen = 0.0
		nextSnowSheen = 1.0
		nextFrostTrans = 0.0
	elseif (weatherName == "ColdRainStorm" or weatherName == "RainStorm") and not hasManualLocalWeatherOverride then
		isSnowing = false
		isRaining = true
		rainRate = if rainRate > 0 then rainRate else 165
		nextPuddleSheen = 1.0
		nextSnowSheen = 0.0
	elseif mode == "Rainy" then
		isSnowing = false
		isRaining = true
		rainRate = if rainRate > 0 then rainRate else 155
		nextPuddleSheen = 1.0
		nextSnowSheen = 0.0
		rateTransitionSeconds = math.min(rateTransitionSeconds, 5.5)
	elseif mode == "Snowy" then
		isSnowing = true
		isRaining = false
		snowRate = if snowRate > 0 then snowRate else 115
		nextPuddleSheen = 0.0
		nextSnowSheen = 0.78
		nextFrostTrans = 0.22
		rateTransitionSeconds = math.min(rateTransitionSeconds, 5.5)
	elseif mode == "Sunny" then
		isSnowing = false
		isRaining = false
		snowRate = 0
		rainRate = 0
		nextPuddleSheen = 0.0
		nextSnowSheen = 0.0
		rateTransitionSeconds = math.min(rateTransitionSeconds, 5.5)
	end

	local nextSnowTarget = if isSnowing then (snowRate * scale) else 0.0
	local nextRainTarget = if isRaining then (rainRate * scale) else 0.0
	local nextSleetTarget = if (isSnowing and isRaining) then 1.0 else 0.0

	if scale <= 0.0 then
		snowRateStart = 0.0
		snowRateTarget = 0.0
		snowRateCurrent = 0.0
		rainRateStart = 0.0
		rainRateTarget = 0.0
		rainRateCurrent = 0.0
		clearActivePrecipitationEmitters()
		return
	end

	if not hasInitializedWeatherState then
		hasInitializedWeatherState = true
		snowRateStart = nextSnowTarget
		snowRateTarget = nextSnowTarget
		snowRateCurrent = nextSnowTarget
		rainRateStart = nextRainTarget
		rainRateTarget = nextRainTarget
		rainRateCurrent = nextRainTarget
		windXStart = windX
		windXTarget = windX
		windXCurrent = windX
		windZStart = windZ
		windZTarget = windZ
		windZCurrent = windZ
		flakeScaleStart = flakeScale
		flakeScaleTarget = flakeScale
		flakeScaleCurrent = flakeScale
		windGustStart = windGust
		windGustTarget = windGust
		windGustCurrent = windGust
		sleetBlendStart = nextSleetTarget
		sleetBlendTarget = nextSleetTarget
		sleetBlendCurrent = nextSleetTarget
		puddleSheenStart = nextPuddleSheen
		puddleSheenTarget = nextPuddleSheen
		puddleSheenCurrent = nextPuddleSheen
		snowSheenStart = nextSnowSheen
		snowSheenTarget = nextSnowSheen
		snowSheenCurrent = nextSnowSheen
		frostTargetTransparencyStart = nextFrostTrans
		frostTargetTransparencyGoal = nextFrostTrans
		frostTargetTransparencyCurrent = nextFrostTrans
		weatherBlendDuration = rateTransitionSeconds
		weatherBlendElapsed = rateTransitionSeconds
		applySnowFlakeLook(flakeScaleCurrent, sleetBlendCurrent)
		stepSmoothStreetSheen(puddleSheenCurrent, snowSheenCurrent, frostTargetTransparencyCurrent, true)
		if not suppressedNow then
			snowEmitter.Rate = snowRateCurrent
			rainEmitter.Rate = rainRateCurrent
			snowEmitter.Enabled = snowRateCurrent > 0.05
			rainEmitter.Enabled = rainRateCurrent > 0.05
		end
		return
	end

	local targetsChanged = math.abs(nextSnowTarget - snowRateTarget) > 0.05
		or math.abs(nextRainTarget - rainRateTarget) > 0.05
		or math.abs(windX - windXTarget) > 0.02
		or math.abs(windZ - windZTarget) > 0.02
		or math.abs(flakeScale - flakeScaleTarget) > 0.005
		or math.abs(windGust - windGustTarget) > 0.01
		or math.abs(nextSleetTarget - sleetBlendTarget) > 0.01
		or math.abs(nextPuddleSheen - puddleSheenTarget) > 0.01
		or math.abs(nextSnowSheen - snowSheenTarget) > 0.01
		or math.abs(nextFrostTrans - frostTargetTransparencyGoal) > 0.01

	if targetsChanged then
		snowRateStart = snowRateCurrent
		snowRateTarget = nextSnowTarget
		rainRateStart = rainRateCurrent
		rainRateTarget = nextRainTarget
		windXStart = windXCurrent
		windXTarget = windX
		windZStart = windZCurrent
		windZTarget = windZ
		flakeScaleStart = flakeScaleCurrent
		flakeScaleTarget = flakeScale
		windGustStart = windGustCurrent
		windGustTarget = windGust
		sleetBlendStart = sleetBlendCurrent
		sleetBlendTarget = nextSleetTarget
		puddleSheenStart = puddleSheenCurrent
		puddleSheenTarget = nextPuddleSheen
		snowSheenStart = snowSheenCurrent
		snowSheenTarget = nextSnowSheen
		frostTargetTransparencyStart = frostTargetTransparencyCurrent
		frostTargetTransparencyGoal = nextFrostTrans
		weatherBlendDuration = rateTransitionSeconds
		weatherBlendElapsed = 0.0
	end
end

-- Coalesce bursty multi-attribute replication ticks from WeatherTimeService into a single smooth blend start
local emitterRefreshPending = false
local function scheduleRefreshEmitterRates()
	if isIndoorDimensionOrShelterAttribute() then
		wasIndoorWeatherSuppressed = true
		outdoorExposureAlpha = 0.0
		clearActivePrecipitationEmitters()
	end
	if emitterRefreshPending then
		return
	end
	emitterRefreshPending = true
	task.defer(function()
		emitterRefreshPending = false
		refreshEmitterRates()
	end)
end

-- Continuous Heartbeat weather physics: Sine.InOut crossfades on precipitation rates, windX, windZ,
-- flakeScale, sleet tint, and street puddle/snow sheen over WeatherTransitionDuration, plus 3D wind swirl.
local function stepWeatherPhysicsHeartbeat(dt: number)
	swirlClock += dt

	roofProbeAccum += dt
	if roofProbeAccum >= 0.20 then
		roofProbeAccum = 0.0
		local prevRoof = hasPhysicalOverheadRoof
		probePhysicalOverheadRoof()
		if prevRoof ~= hasPhysicalOverheadRoof then
			refreshEmitterRates()
		end
	end

	-- Advance background weather blend even while sheltered indoors so stepping back outside reveals the live weather!
	if weatherBlendElapsed < weatherBlendDuration then
		weatherBlendElapsed = math.min(weatherBlendElapsed + dt, weatherBlendDuration)
	end
	local blendT = if weatherBlendDuration <= 0.05
		then 1.0
		else math.clamp(weatherBlendElapsed / weatherBlendDuration, 0.0, 1.0)
	local smoothAlpha = 0.5 - 0.5 * math.cos(math.pi * blendT)

	snowRateCurrent = lerpNum(snowRateStart, snowRateTarget, smoothAlpha)
	rainRateCurrent = lerpNum(rainRateStart, rainRateTarget, smoothAlpha)
	windXCurrent = lerpNum(windXStart, windXTarget, smoothAlpha)
	windZCurrent = lerpNum(windZStart, windZTarget, smoothAlpha)
	flakeScaleCurrent = lerpNum(flakeScaleStart, flakeScaleTarget, smoothAlpha)
	windGustCurrent = lerpNum(windGustStart, windGustTarget, smoothAlpha)
	sleetBlendCurrent = lerpNum(sleetBlendStart, sleetBlendTarget, smoothAlpha)
	puddleSheenCurrent = lerpNum(puddleSheenStart, puddleSheenTarget, smoothAlpha)
	snowSheenCurrent = lerpNum(snowSheenStart, snowSheenTarget, smoothAlpha)
	frostTargetTransparencyCurrent = lerpNum(frostTargetTransparencyStart, frostTargetTransparencyGoal, smoothAlpha)

	stepSmoothStreetSheen(puddleSheenCurrent, snowSheenCurrent, frostTargetTransparencyCurrent, false)

	if isOutdoorWeatherSuppressed() then
		outdoorExposureAlpha = 0.0
		if
			not wasIndoorWeatherSuppressed
			or snowEmitter.Enabled
			or rainEmitter.Enabled
			or roadSplashMistEmitter.Enabled
			or snowSpindriftEmitter.Enabled
		then
			wasIndoorWeatherSuppressed = true
			clearActivePrecipitationEmitters()
		end
		return
	end

	if wasIndoorWeatherSuppressed then
		wasIndoorWeatherSuppressed = false
		outdoorExposureAlpha = 0.0
	end
	if outdoorExposureAlpha < 1.0 then
		outdoorExposureAlpha = math.min(1.0, outdoorExposureAlpha + dt / 1.35)
	end
	local exposureEase = outdoorExposureAlpha * outdoorExposureAlpha * (3.0 - 2.0 * outdoorExposureAlpha)

	local particlesEnabled = localPlayer:GetAttribute("WeatherParticlesEnabled") ~= false
	local scale = if particlesEnabled then TIER_CONFIG[activeTier].particleScale else 0.0
	if scale <= 0.0 then
		if snowEmitter.Enabled or rainEmitter.Enabled or roadSplashMistEmitter.Enabled or snowSpindriftEmitter.Enabled then
			clearActivePrecipitationEmitters()
		end
		return
	end

	-- Smoothly ease dynamic gust multipliers so gusts swell and subside organically without snapping
	local gustEase = math.clamp(dt * 1.8, 0.0, 1.0)
	snowGustCurrent = lerpNum(snowGustCurrent, snowGustTarget, gustEase)
	snowGustRateCurrent = lerpNum(snowGustRateCurrent, snowGustRateTarget, gustEase)
	rainGustCurrent = lerpNum(rainGustCurrent, rainGustTarget, math.clamp(dt * 1.4, 0.0, 1.0))

	applySnowFlakeLook(flakeScaleCurrent, sleetBlendCurrent)

	-- Scale snow gust intensity down while the very first light snowflakes are just starting to drift in
	local snowPresence = math.clamp(snowRateCurrent / 55.0, 0.15, 1.0)
	local effectiveSnowGustTilt = 1.0 + (snowGustCurrent - 1.0) * snowPresence
	local effectiveSnowGustBonus = 1.0 + (snowGustRateCurrent - 1.0) * snowPresence

	local finalSnowRate = snowRateCurrent * effectiveSnowGustBonus * exposureEase
	local finalRainRate = rainRateCurrent * rainGustCurrent * exposureEase

	snowEmitter.Rate = finalSnowRate
	rainEmitter.Rate = finalRainRate

	-- Keep outgoing emitters enabled until their eased rate gently tapers down to zero!
	local wantSnowEnabled = (finalSnowRate > 0.05) or (snowRateTarget > 0.0 and exposureEase > 0.02)
	local wantRainEnabled = (finalRainRate > 0.05) or (rainRateTarget > 0.0 and exposureEase > 0.02)
	if snowEmitter.Enabled ~= wantSnowEnabled then
		snowEmitter.Enabled = wantSnowEnabled
	end
	if rainEmitter.Enabled ~= wantRainEnabled then
		rainEmitter.Enabled = wantRainEnabled
	end

	-- Subtle ground-skimming road rain-splash mist & snow spindrift sheen (off on Low tier)
	local allowGroundSheenFX = (activeTier ~= "Low") and (scale > 0.36)
	local splashMistRate = if allowGroundSheenFX
		then (puddleSheenCurrent * math.clamp(finalRainRate / 145.0, 0.0, 1.25) * 24.0 * scale * exposureEase)
		else 0.0
	local spindriftRate = if allowGroundSheenFX
		then (snowSheenCurrent * (0.30 + 0.70 * windGustCurrent) * math.clamp(finalSnowRate / 130.0, 0.12, 1.15) * 18.0 * scale * exposureEase)
		else 0.0

	roadSplashMistEmitter.Rate = splashMistRate
	snowSpindriftEmitter.Rate = spindriftRate
	local wantSplashEnabled = splashMistRate > 0.08
	local wantSpindriftEnabled = spindriftRate > 0.08
	if roadSplashMistEmitter.Enabled ~= wantSplashEnabled then
		roadSplashMistEmitter.Enabled = wantSplashEnabled
	end
	if snowSpindriftEmitter.Enabled ~= wantSpindriftEnabled then
		snowSpindriftEmitter.Enabled = wantSpindriftEnabled
	end

	-- Organic layered sinusoidal 3D wind swirl on falling snowflakes + wind-sheet sway on rain
	if wantSnowEnabled then
		local swirlAmp = (0.60 + 0.80 * windGustCurrent) * (0.45 + 0.55 * snowPresence)
		local swirlX = (math.sin(swirlClock * 0.83) * 1.65 + math.cos(swirlClock * 1.91) * 0.72) * swirlAmp
		local swirlY = (math.sin(swirlClock * 1.13 + 0.8) * 0.80 + math.cos(swirlClock * 2.07) * 0.34)
			* (0.50 + 0.40 * windGustCurrent)
		local swirlZ = (math.cos(swirlClock * 0.71) * 1.45 + math.sin(swirlClock * 1.63) * 0.64) * swirlAmp
		snowEmitter.Acceleration = Vector3.new(
			windXCurrent * effectiveSnowGustTilt + swirlX,
			-2.0 + swirlY,
			windZCurrent * effectiveSnowGustTilt + swirlZ
		)
	end

	if wantSpindriftEnabled then
		snowSpindriftEmitter.Acceleration = Vector3.new(
			windXCurrent * 1.25 + math.sin(swirlClock * 0.95) * 1.4,
			0.22 + math.sin(swirlClock * 1.35) * 0.18,
			windZCurrent * 1.25 + math.cos(swirlClock * 0.87) * 1.2
		)
	end

	if wantRainEnabled then
		local rainSwayX = math.sin(swirlClock * 0.61) * 1.35 + math.cos(swirlClock * 1.37) * 0.55
		local rainSwayZ = math.cos(swirlClock * 0.53) * 1.10 + math.sin(swirlClock * 1.19) * 0.45
		rainEmitter.Acceleration = Vector3.new(
			(windXCurrent * 2.0 + rainSwayX) * rainGustCurrent,
			-40.0,
			(windZCurrent * 2.0 + rainSwayZ) * rainGustCurrent
		)
	end

	if wantSplashEnabled then
		roadSplashMistEmitter.Acceleration = Vector3.new(windXCurrent * 0.45, -4.2, windZCurrent * 0.45)
	end
end

for _, attrName in ipairs({
	"IsSnowing",
	"IsRaining",
	"SnowRate",
	"RainRate",
	"WindX",
	"WindZ",
	"CurrentWeather",
	"WeatherName",
	"SnowFlakeScale",
	"WindGust",
	"RainSheen",
	"SnowIntensity",
	"RainIntensity",
	"PuddlesActive",
	"SnowCoverActive",
	"FrostDustingActive",
	"WeatherTransitionDuration",
}) do
	Workspace:GetAttributeChangedSignal(attrName):Connect(scheduleRefreshEmitterRates)
end

-- Rain sheen pass: periodic 4.5 s wind-driven shower swells while raining (eased smoothly in Heartbeat)
task.spawn(function()
	while true do
		task.wait(22 + math.random() * 18)
		if (rainRateCurrent > 15 or Workspace:GetAttribute("IsRaining") == true) and TIER_CONFIG[activeTier].particleScale > 0.3 then
			rainGustTarget = 1.85
			task.wait(4.5)
			rainGustTarget = 1.0
		else
			rainGustTarget = 1.0
		end
	end
end)

-- Snow wind gusts: periodic 2.5-4 s swirling gusts driven by WindGust (eased smoothly in Heartbeat)
task.spawn(function()
	while true do
		local gust = math.clamp(windGustCurrent, 0, 1)
		if gust <= 0.05 or (snowRateCurrent < 8.0 and Workspace:GetAttribute("IsSnowing") ~= true) then
			snowGustTarget = 1.0
			snowGustRateTarget = 1.0
			task.wait(2.0)
			continue
		end
		task.wait((5.5 + math.random() * 4.5) / math.max(gust, 0.28))
		snowGustTarget = 1.0 + 2.6 * gust
		snowGustRateTarget = 1.0 + 0.50 * gust
		task.wait(2.6 + math.random() * 1.6 * gust)
		snowGustTarget = 1.0
		snowGustRateTarget = 1.0
	end
end)

--------------------------------------------------------------------------------
-- Cold breath (on foot only)
--------------------------------------------------------------------------------
local breathEmitter: ParticleEmitter? = nil
local breathAttachment: Attachment? = nil

local function ensureBreath(character: Model)
	local head = character:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return
	end
	if breathAttachment and breathAttachment.Parent == head then
		return
	end
	if breathAttachment then
		breathAttachment:Destroy()
	end
	local att = Instance.new("Attachment")
	att.Name = "WoDBreathAttachment"
	att.CFrame = CFrame.new(0, -0.15, -0.55)
	att.Parent = head

	local pe = Instance.new("ParticleEmitter")
	pe.Name = "BreathEmitter"
	pe.Color = ColorSequence.new(Color3.fromRGB(205, 212, 222))
	pe.LightEmission = 0.05
	pe.LightInfluence = 0.9
	pe.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.18),
		NumberSequenceKeypoint.new(0.4, 0.5),
		NumberSequenceKeypoint.new(1, 0.9),
	})
	pe.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.7),
		NumberSequenceKeypoint.new(0.3, 0.6),
		NumberSequenceKeypoint.new(1, 1),
	})
	pe.Lifetime = NumberRange.new(0.9, 1.3)
	pe.Speed = NumberRange.new(1.2, 1.8)
	pe.SpreadAngle = Vector2.new(12, 12)
	pe.Acceleration = Vector3.new(0, 0.6, 0)
	pe.Drag = 1.5
	pe.EmissionDirection = Enum.NormalId.Front
	pe.Rate = 0
	pe.Enabled = false
	pe.Parent = att

	breathAttachment = att
	breathEmitter = pe
end

local function isOnFoot(): boolean
	local char = localPlayer.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if not hum or hum.Health <= 0 then
		return false
	end
	if hum.SeatPart ~= nil or hum.Sit then
		return false
	end
	if localPlayer:GetAttribute("IsDriving") == true or localPlayer:GetAttribute("InVehicle") == true then
		return false
	end
	return true
end

task.spawn(function()
	while true do
		task.wait(3.2 + math.random() * 0.8)
		if not TIER_CONFIG[activeTier].breath then
			continue
		end
		if localPlayer:GetAttribute("WeatherParticlesEnabled") == false or isOutdoorWeatherSuppressed() then
			continue
		end
		local char = localPlayer.Character
		if char and isOnFoot() then
			ensureBreath(char)
			if breathEmitter and breathEmitter.Parent then
				breathEmitter:Emit(2)
			end
		end
	end
end)

localPlayer.CharacterAdded:Connect(function()
	breathEmitter = nil
	breathAttachment = nil
end)

--------------------------------------------------------------------------------
-- Soft edge vignette (four gradient strips, no image assets; sits under every HUD layer)
-- Darkens only the outer ~16% of the frame so the car / HUD centre stays untouched.
--------------------------------------------------------------------------------
if localPlayer:GetAttribute("VignetteEnabled") == nil then
	localPlayer:SetAttribute("VignetteEnabled", true)
end

local playerGui = localPlayer:WaitForChild("PlayerGui", 15) or localPlayer:WaitForChild("PlayerGui")
local existingVignette = playerGui:FindFirstChild("WoDGraphicsVignette")
if existingVignette then
	existingVignette:Destroy()
end

local vignetteGui = Instance.new("ScreenGui")
vignetteGui.Name = "WoDGraphicsVignette"
vignetteGui.IgnoreGuiInset = true
vignetteGui.ResetOnSpawn = false
vignetteGui.DisplayOrder = -5
vignetteGui.Parent = playerGui

local VIGNETTE_COLOR = Color3.fromRGB(10, 13, 18)
local VIGNETTE_MAX_ALPHA = 0.08 -- ultra-subtle outer frame hint; zero blinding or heavy dark vignette!

local function makeVignetteStrip(name: string, size: UDim2, position: UDim2, anchor: Vector2, rotation: number)
	local strip = Instance.new("Frame")
	strip.Name = name
	strip.Size = size
	strip.Position = position
	strip.AnchorPoint = anchor
	strip.BackgroundColor3 = VIGNETTE_COLOR
	strip.BackgroundTransparency = 0.75
	strip.BorderSizePixel = 0
	strip.ZIndex = 1
	strip.Parent = vignetteGui

	local grad = Instance.new("UIGradient")
	grad.Rotation = rotation
	-- Rotation points from the screen edge (subtle) toward the centre (fully transparent)
	grad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1 - VIGNETTE_MAX_ALPHA),
		NumberSequenceKeypoint.new(0.55, 1 - VIGNETTE_MAX_ALPHA * 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	grad.Parent = strip
end

makeVignetteStrip("Top", UDim2.fromScale(1, 0.045), UDim2.fromScale(0, 0), Vector2.new(0, 0), 90)
makeVignetteStrip("Bottom", UDim2.fromScale(1, 0.045), UDim2.fromScale(0, 1), Vector2.new(0, 1), 270)
makeVignetteStrip("Left", UDim2.fromScale(0.04, 1), UDim2.fromScale(0, 0), Vector2.new(0, 0), 0)
makeVignetteStrip("Right", UDim2.fromScale(0.04, 1), UDim2.fromScale(1, 0), Vector2.new(1, 0), 180)

local function refreshVignette()
	local wanted = localPlayer:GetAttribute("VignetteEnabled") ~= false
		and localPlayer:GetAttribute("PostFXEnabled") ~= false
		and activeTier ~= "Low"
	vignetteGui.Enabled = wanted
end

localPlayer:GetAttributeChangedSignal("VignetteEnabled"):Connect(refreshVignette)

--------------------------------------------------------------------------------
-- Tier application + settings hooks
--------------------------------------------------------------------------------
local function resolveRequestedTier(): Tier
	local requested = tostring(localPlayer:GetAttribute("GraphicsQuality") or "Auto")
	if requested == "Low" or requested == "Medium" or requested == "High" then
		return requested :: Tier
	end
	return detectedTier
end

local function setActiveTier(tier: Tier, reason: string)
	if activeTier == tier then
		return
	end
	activeTier = tier
	localPlayer:SetAttribute("ActiveGraphicsTier", tier)
	applyPostFxForTier(tier)
	refreshEmitterRates()
	refreshVignette()
	print(string.format("[ClientWeatherAndQualityController] Graphics tier -> %s (%s)", tier, reason))
end

localPlayer:SetAttribute("ActiveGraphicsTier", activeTier)
applyPostFxForTier(activeTier)
refreshEmitterRates()
refreshVignette()

localPlayer:GetAttributeChangedSignal("GraphicsQuality"):Connect(function()
	setActiveTier(resolveRequestedTier(), "settings")
end)
localPlayer:GetAttributeChangedSignal("WeatherParticlesEnabled"):Connect(scheduleRefreshEmitterRates)
localPlayer:GetAttributeChangedSignal("WeatherMode"):Connect(scheduleRefreshEmitterRates)
localPlayer:GetAttributeChangedSignal("WeatherName"):Connect(scheduleRefreshEmitterRates)
localPlayer:GetAttributeChangedSignal("InCommandLobby"):Connect(refreshEmitterRates)
localPlayer:GetAttributeChangedSignal("InsideAlienSpaceship"):Connect(refreshEmitterRates)
localPlayer:GetAttributeChangedSignal("InsideSafeShelter"):Connect(refreshEmitterRates)
localPlayer:GetAttributeChangedSignal("InSafeShelter"):Connect(refreshEmitterRates)
localPlayer:GetAttributeChangedSignal("PostFXEnabled"):Connect(function()
	applyPostFxForTier(activeTier)
	refreshVignette()
end)
localPlayer:GetAttributeChangedSignal("CloudsEnabled"):Connect(function()
	applyPostFxForTier(activeTier)
end)

--------------------------------------------------------------------------------
-- FPS watchdog (only active while GraphicsQuality == "Auto")
--------------------------------------------------------------------------------
local BOOT_WARMUP_GRACE_SEC = 18.0
local scriptBootClock = os.clock()
local frameAccum = 0.0
local frameSamples = 0
local lowWindows = 0
local highWindows = 0
local WINDOW_SECONDS = 5.0

local function onWindow(avgFps: number)
	localPlayer:SetAttribute("MeasuredFPS", math.floor(avgFps + 0.5))
	if tostring(localPlayer:GetAttribute("GraphicsQuality") or "Auto") ~= "Auto" then
		lowWindows = 0
		highWindows = 0
		return
	end

	local idx = TIER_INDEX[activeTier]
	local ceiling = TIER_INDEX[detectedTier]

	if avgFps < 26 then
		lowWindows += 1
		highWindows = 0
		if lowWindows >= 3 and idx > 1 then
			lowWindows = 0
			setActiveTier(TIER_ORDER[idx - 1], string.format("fps %.0f < 26", avgFps))
		end
	elseif avgFps >= 48 then
		highWindows += 1
		lowWindows = 0
		if highWindows >= 3 and idx < ceiling then
			highWindows = 0
			setActiveTier(TIER_ORDER[idx + 1], string.format("fps %.0f >= 48", avgFps))
		end
	else
		lowWindows = 0
		highWindows = 0
	end
end

--------------------------------------------------------------------------------
-- Depth-of-field focus tracking: keep the player's car / character inside the sharp window
-- (server ships FocusDistance 60 / InFocusRadius 40; we only nudge FocusDistance locally, throttled)
--------------------------------------------------------------------------------
local dofAccum = 0.0

local function getFocusSubjectPosition(): Vector3?
	local char = localPlayer.Character
	if not char then
		return nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum and hum.SeatPart then
		local veh = hum.SeatPart:FindFirstAncestorOfClass("Model")
		local root = if veh then (veh.PrimaryPart or veh:FindFirstChild("Chassis")) else nil
		if root and root:IsA("BasePart") then
			return root.Position
		end
		return hum.SeatPart.Position
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		return hrp.Position
	end
	return nil
end

local function updateDepthOfFieldFocus(camPos: Vector3)
	if not TIER_CONFIG[activeTier].dof then
		return
	end
	local dof = findEffect("DepthOfFieldEffect")
	if not dof or not dof:IsA("DepthOfFieldEffect") or not dof.Enabled then
		return
	end
	local subject = getFocusSubjectPosition()
	if not subject then
		return
	end
	local dist = (subject - camPos).Magnitude
	-- Focus slightly beyond the subject so the road ahead is sharp and only the far skyline softens
	local target = math.clamp(dist + 28, 40, 110)
	dof.FocusDistance = dof.FocusDistance + (target - dof.FocusDistance) * 0.35
end

--------------------------------------------------------------------------------
-- WinterSnow roof cap (client-local, +1 part, not replicated).
-- Positioned strictly using `model:GetAttribute("RoofTopY")` (NEVER `chassis.Size.Y * 0.5 + 0.08`
-- inside the driver's chest!), and ONLY accumulates when `WeatherName == "WinterSnow"`.
--------------------------------------------------------------------------------
local SNOW_CAP_FADE_SECONDS = 60
local snowCapPart: Part? = nil
local snowCapAccum = 0.0

local function getLocalCarModelAndChassis(): (Model?, BasePart?)
	local char = localPlayer.Character
	if not char then
		return nil, nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or not hum.SeatPart then
		return nil, nil
	end
	local veh = hum.SeatPart:FindFirstAncestorOfClass("Model")
	if not veh then
		return nil, nil
	end
	local chassis = veh.PrimaryPart or veh:FindFirstChild("Chassis")
	if chassis and chassis:IsA("BasePart") then
		return veh, chassis
	end
	return nil, nil
end

local function resolveVehicleRoofTopOffset(veh: Model, chassis: BasePart): (number?, number, number)
	local attrRoofY = tonumber(veh:GetAttribute("RoofTopY"))
	local cabFrontZ = tonumber(veh:GetAttribute("CabinFrontZ")) or (-chassis.Size.Z * 0.15)
	local cabRearZ = tonumber(veh:GetAttribute("CabinRearZ")) or (chassis.Size.Z * 0.11)
	local cabLen = math.max(2.2, math.abs(cabRearZ - cabFrontZ))
	local cabCenterZ = (cabFrontZ + cabRearZ) * 0.5
	if attrRoofY then
		return attrRoofY, cabCenterZ, cabLen
	end
	local roofPart = (veh:FindFirstChild("RoofCap") or veh:FindFirstChild("Cabin")) :: BasePart?
	if roofPart then
		local localPos = chassis.CFrame:PointToObjectSpace(roofPart.Position)
		return localPos.Y + roofPart.Size.Y * 0.5, localPos.Z, math.max(2.2, roofPart.Size.Z * 0.8)
	end
	return nil, cabCenterZ, cabLen
end

local function ensureSnowCap(): Part
	local existing = snowCapPart
	if existing and existing.Parent then
		return existing
	end
	local p = Instance.new("Part")
	p.Name = "WoDRoofSnowCap"
	p.Material = Enum.Material.Snow
	p.Color = Color3.fromRGB(214, 222, 232)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.Transparency = 1
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = Workspace
	snowCapPart = p
	return p
end

local function stepSnowCap(dt: number)
	local serverWeatherName = Workspace:GetAttribute("WeatherName")
	local effectiveWeatherName = if typeof(serverWeatherName) == "string" and serverWeatherName ~= ""
		then serverWeatherName
		else tostring(localPlayer:GetAttribute("WeatherName") or "OvercastCold")
	local veh, chassis = getLocalCarModelAndChassis()
	local roofTopY: number? = nil
	local cabCenterZ = 0.0
	local cabLen = 3.2
	if veh and chassis then
		roofTopY, cabCenterZ, cabLen = resolveVehicleRoofTopOffset(veh, chassis)
	end

	local isHeavySnow = (effectiveWeatherName == "HeavySnowCover" or effectiveWeatherName == "WinterSnow")
	local isLightFlurry = (effectiveWeatherName == "SnowFlurry")
	local accumulating = (not isOutdoorWeatherSuppressed()) and (isHeavySnow or isLightFlurry) and (chassis ~= nil) and (roofTopY ~= nil)
	if accumulating then
		local maxCap = if isHeavySnow then SNOW_CAP_FADE_SECONDS else (SNOW_CAP_FADE_SECONDS * 0.45)
		local rate = if isHeavySnow then 1.6 else 0.7
		snowCapAccum = math.min(maxCap, snowCapAccum + dt * rate)
	else
		snowCapAccum = math.max(0, snowCapAccum - dt * 1.6)
	end

	if snowCapAccum > 0.4 and chassis and roofTopY then
		local cap = ensureSnowCap()
		local size = chassis.Size
		cap.Size = Vector3.new(size.X * 0.68, 0.11, math.min(size.Z * 0.46, cabLen * 0.88))
		cap.CFrame = chassis.CFrame * CFrame.new(0, roofTopY + 0.06, cabCenterZ)
		cap.Transparency = 1 - 0.68 * (snowCapAccum / SNOW_CAP_FADE_SECONDS)
	elseif snowCapPart then
		if snowCapAccum <= 0.05 then
			snowCapPart:Destroy()
			snowCapPart = nil
		else
			snowCapPart.Transparency = 1
		end
	end
end

--------------------------------------------------------------------------------
-- Per-frame: Heartbeat drives continuous weather interpolation + 3D wind swirl;
-- RenderStepped follows camera, leads ahead when driving fast, and samples FPS.
--------------------------------------------------------------------------------
local lastCamPos: Vector3? = nil
local smoothedVelocity = Vector3.zero
local groundProbeAccum = 0.25
local smoothedGroundY = 0.6
local groundRayParams = RaycastParams.new()
groundRayParams.FilterType = Enum.RaycastFilterType.Exclude
groundRayParams.IgnoreWater = true
groundRayParams.FilterDescendantsInstances = { anchor, groundAnchor }

RunService.Heartbeat:Connect(function(dt: number)
	stepWeatherPhysicsHeartbeat(dt)
	stepSnowCap(dt)
end)

RunService.RenderStepped:Connect(function(dt: number)
	-- FPS sampling (paused & reset during initial 18s world warmup, city build, or opening story movie)
	local pauseWatchdog = ((os.clock() - scriptBootClock) < BOOT_WARMUP_GRACE_SEC)
		or (localPlayer:GetAttribute("StoryCutscenePlaying") == true)
		or (Workspace:GetAttribute("LeoCityReady") ~= true)
	if pauseWatchdog then
		frameAccum = 0.0
		frameSamples = 0
		lowWindows = 0
		highWindows = 0
	else
		frameAccum += dt
		frameSamples += 1
		if frameAccum >= WINDOW_SECONDS then
			onWindow(frameSamples / frameAccum)
			frameAccum = 0.0
			frameSamples = 0
		end
	end

	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local camPos = cam.CFrame.Position
	if lastCamPos and dt > 0 then
		local v = (camPos - lastCamPos) / dt
		if v.Magnitude < 400 then -- ignore teleports
			smoothedVelocity = smoothedVelocity:Lerp(v, math.clamp(dt * 4, 0, 1))
		end
	end
	lastCamPos = camPos

	local look = cam.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	if flatLook.Magnitude > 0.01 then
		flatLook = flatLook.Unit
	else
		flatLook = Vector3.zero
	end
	local lead = flatLook * 12 + Vector3.new(smoothedVelocity.X, 0, smoothedVelocity.Z) * 1.1
	if lead.Magnitude > 60 then
		lead = lead.Unit * 60
	end
	local leadCenter = camPos + lead
	anchor.CFrame = CFrame.new(leadCenter + Vector3.new(0, 22, 0))

	if roadSplashMistEmitter.Enabled or snowSpindriftEmitter.Enabled then
		groundProbeAccum += dt
		if groundProbeAccum >= 0.12 then
			groundProbeAccum = 0.0
			local gHit = Workspace:Raycast(Vector3.new(leadCenter.X, camPos.Y + 14, leadCenter.Z), Vector3.new(0, -80, 0), groundRayParams)
			if gHit then
				smoothedGroundY = gHit.Position.Y
			end
		end
		groundAnchor.CFrame = CFrame.new(leadCenter.X, smoothedGroundY + 0.32, leadCenter.Z)
	end

	dofAccum += dt
	if dofAccum >= 0.2 then
		dofAccum = 0
		updateDepthOfFieldFocus(camPos)
	end
end)

-- Re-detect once the viewport is known (first frame can report 0x0 on some devices)
task.delay(2, function()
	local fresh = detectDeviceTier()
	if fresh ~= detectedTier then
		detectedTier = fresh
		localPlayer:SetAttribute("DetectedGraphicsTier", detectedTier)
		if tostring(localPlayer:GetAttribute("GraphicsQuality") or "Auto") == "Auto" then
			setActiveTier(detectedTier, "viewport re-detect")
		end
	end
	refreshEmitterRates()
end)

print(string.format("[ClientWeatherAndQualityController] Camera weather online; detected tier %s.", detectedTier))

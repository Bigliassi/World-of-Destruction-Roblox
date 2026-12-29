--!strict
--[[
	GraphicsAndAtmosphereService.script.luau
	World of Destruction (Roblox)

	Owns the BRIGHT DAYTIME COLD NORDIC OVERCAST PBR LIGHTING & ATMOSPHERE STACK for Leo City:
	  * Bright Daytime Readability & PBR Material Richness: calibrated bright overcast daylight
	    (ClockTime = 14.3 in 13.5..15.2, Brightness = 1.92 <= 2.0, ExposureCompensation = 0.14,
	    Ambient = RGB(134,144,160), OutdoorAmbient = RGB(162,174,190), Contrast = 0.12, Saturation = -0.04,
	    ccBrightness = 0.04, EnvironmentDiffuseScale = 0.95, EnvironmentSpecularScale = 1.0,
	    Atmosphere.Density = 0.130 <= 0.20, Clouds.Cover = 0.90 >= 0.85) so Leo's City streets,
	    skyscrapers, vehicles, Hangar Showcase skylight, and props are bright, warm, and crystal-clear.
	  * Anti-bloom glare protection: WoDBloom.Threshold = 2.4 (>= 2.2), Intensity = 0.06, Size = 16,
	    Brightness strictly in 1.68..1.96 (<= 2.0) so cars, crates, and sidewalk props NEVER blow out.
	  * Subtle AAA horizon DepthOfField (WoDDepthOfField: FocusDistance = 115, InFocusRadius = 90,
	    FarIntensity = 0.09, NearIntensity = 0) so foreground vehicles and streets stay razor-sharp.
	  * Hidden direct sun across all states: CelestialBodiesShown = false, SunAngularSize = 0,
	    WoDSunRays.Enabled = false, volumetric grey cloud deck Cover = 0.90..0.97.

	Supports 4 Canonical Cold Overcast Weather Presets (plus legacy aliases):
	  1. "OvercastCold"   (Default) - Crisp cold Nordic grey overcast sky, dry matte slate streets
	  2. "SnowFlurry"               - Swirling cold snow flurries & light frost dusting
	  3. "HeavySnowCover"           - Snow-covered city streets, roofs, and plazas with dark tire grooves
	  4. "ColdRainStorm"            - Cold slate rainclouds, reflective storm puddles & subtle cloud-flash

	Entry points:
	  * ServerStorage.WoDSetLightingPreset : BindableFunction
	        :Invoke(presetName: string?, opts: { instant: boolean?, duration: number? }?) -> table
	  * ReplicatedStorage.Remotes.SelectWeatherPreset : RemoteEvent
	        Client-callable preset selector (5.5s responsive smooth crossfade, synced with
	        WeatherTimeService via ServerStorage.WoDWeatherSyncEvent; natural cycle uses 38.0s).
]]

local Lighting = game:GetService("Lighting")
local MaterialService = game:GetService("MaterialService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

--------------------------------------------------------------------------------
-- Static baseline values (Anti-Bloom + Crisp Overcast Daylight)
--------------------------------------------------------------------------------
local STATIC_LIGHTING = {
	EnvironmentDiffuseScale = 0.95,
	EnvironmentSpecularScale = 1.0,
	GeographicLatitude = 58.0,
	ColorShift_Bottom = Color3.fromRGB(116, 126, 142),
}

local BASE_BLOOM = { Intensity = 0.06, Size = 16, Threshold = 2.4 }
local BASE_DOF = { FarIntensity = 0.09, FocusDistance = 115, InFocusRadius = 90, NearIntensity = 0 }

export type LightingPreset = {
	name: string,
	clockTime: number,
	brightness: number,
	exposureCompensation: number,
	shadowSoftness: number,
	ambient: Color3,
	outdoorAmbient: Color3,
	colorShiftTop: Color3,
	fogColor: Color3,
	fogStart: number,
	fogEnd: number,
	atmosphereDensity: number,
	atmosphereOffset: number,
	atmosphereGlare: number,
	atmosphereHaze: number,
	atmosphereColor: Color3,
	atmosphereDecay: Color3,
	cloudCover: number,
	cloudDensity: number,
	cloudColor: Color3,
	bloomIntensity: number,
	ccBrightness: number,
	ccContrast: number,
	ccSaturation: number,
	ccTintColor: Color3,
	sunRaysIntensity: number,
	sunRaysSpread: number,
	celestialBodiesShown: boolean,
	sunAngularSize: number,
	moonAngularSize: number,
	starCount: number,
}

local PRESETS: { [string]: LightingPreset } = {
	OvercastCold = {
		name = "OvercastCold",
		clockTime = 14.3,
		brightness = 1.92,
		exposureCompensation = 0.14,
		shadowSoftness = 0.24,
		ambient = Color3.fromRGB(134, 144, 160),
		outdoorAmbient = Color3.fromRGB(162, 174, 190),
		colorShiftTop = Color3.fromRGB(204, 214, 226),
		fogColor = Color3.fromRGB(178, 190, 206),
		fogStart = 1600,
		fogEnd = 5400,
		atmosphereDensity = 0.130,
		atmosphereOffset = 0.08,
		atmosphereGlare = 0.0,
		atmosphereHaze = 0.22,
		atmosphereColor = Color3.fromRGB(178, 190, 206),
		atmosphereDecay = Color3.fromRGB(142, 154, 172),
		cloudCover = 0.90,
		cloudDensity = 0.58,
		cloudColor = Color3.fromRGB(178, 188, 202),
		bloomIntensity = 0.06,
		ccBrightness = 0.04,
		ccContrast = 0.12,
		ccSaturation = -0.04,
		ccTintColor = Color3.fromRGB(250, 252, 255),
		sunRaysIntensity = 0.0,
		sunRaysSpread = 0.0,
		celestialBodiesShown = false,
		sunAngularSize = 0,
		moonAngularSize = 0,
		starCount = 0,
	},

	SnowFlurry = {
		name = "SnowFlurry",
		clockTime = 14.1,
		brightness = 1.82,
		exposureCompensation = 0.12,
		shadowSoftness = 0.42,
		ambient = Color3.fromRGB(128, 138, 154),
		outdoorAmbient = Color3.fromRGB(156, 168, 184),
		colorShiftTop = Color3.fromRGB(198, 208, 222),
		fogColor = Color3.fromRGB(174, 186, 202),
		fogStart = 1450,
		fogEnd = 4900,
		atmosphereDensity = 0.138,
		atmosphereOffset = 0.10,
		atmosphereGlare = 0.0,
		atmosphereHaze = 0.34,
		atmosphereColor = Color3.fromRGB(176, 188, 204),
		atmosphereDecay = Color3.fromRGB(138, 150, 168),
		cloudCover = 0.92,
		cloudDensity = 0.65,
		cloudColor = Color3.fromRGB(172, 182, 196),
		bloomIntensity = 0.06,
		ccBrightness = 0.03,
		ccContrast = 0.12,
		ccSaturation = -0.05,
		ccTintColor = Color3.fromRGB(246, 250, 255),
		sunRaysIntensity = 0.0,
		sunRaysSpread = 0.0,
		celestialBodiesShown = false,
		sunAngularSize = 0,
		moonAngularSize = 0,
		starCount = 0,
	},

	HeavySnowCover = {
		name = "HeavySnowCover",
		clockTime = 13.9,
		brightness = 1.76,
		exposureCompensation = 0.10,
		shadowSoftness = 0.48,
		ambient = Color3.fromRGB(126, 136, 152),
		outdoorAmbient = Color3.fromRGB(154, 166, 182),
		colorShiftTop = Color3.fromRGB(196, 206, 220),
		fogColor = Color3.fromRGB(176, 188, 204),
		fogStart = 1280,
		fogEnd = 4400,
		atmosphereDensity = 0.144,
		atmosphereOffset = 0.11,
		atmosphereGlare = 0.0,
		atmosphereHaze = 0.42,
		atmosphereColor = Color3.fromRGB(180, 190, 206),
		atmosphereDecay = Color3.fromRGB(140, 152, 170),
		cloudCover = 0.94,
		cloudDensity = 0.72,
		cloudColor = Color3.fromRGB(168, 178, 192),
		bloomIntensity = 0.06,
		ccBrightness = 0.03,
		ccContrast = 0.12,
		ccSaturation = -0.06,
		ccTintColor = Color3.fromRGB(245, 249, 255),
		sunRaysIntensity = 0.0,
		sunRaysSpread = 0.0,
		celestialBodiesShown = false,
		sunAngularSize = 0,
		moonAngularSize = 0,
		starCount = 0,
	},

	ColdRainStorm = {
		name = "ColdRainStorm",
		clockTime = 14.6,
		brightness = 1.70,
		exposureCompensation = 0.09,
		shadowSoftness = 0.52,
		ambient = Color3.fromRGB(120, 130, 146),
		outdoorAmbient = Color3.fromRGB(148, 160, 176),
		colorShiftTop = Color3.fromRGB(184, 194, 210),
		fogColor = Color3.fromRGB(162, 174, 190),
		fogStart = 1220,
		fogEnd = 4200,
		atmosphereDensity = 0.148,
		atmosphereOffset = 0.11,
		atmosphereGlare = 0.0,
		atmosphereHaze = 0.46,
		atmosphereColor = Color3.fromRGB(164, 176, 194),
		atmosphereDecay = Color3.fromRGB(130, 142, 160),
		cloudCover = 0.95,
		cloudDensity = 0.78,
		cloudColor = Color3.fromRGB(156, 166, 182),
		bloomIntensity = 0.06,
		ccBrightness = 0.03,
		ccContrast = 0.13,
		ccSaturation = -0.06,
		ccTintColor = Color3.fromRGB(244, 248, 254),
		sunRaysIntensity = 0.0,
		sunRaysSpread = 0.0,
		celestialBodiesShown = false,
		sunAngularSize = 0,
		moonAngularSize = 0,
		starCount = 0,
	},
}

local PRESET_ORDER = { "OvercastCold", "SnowFlurry", "HeavySnowCover", "ColdRainStorm" }

local PRESET_ALIASES: { [string]: string } = {
	overcastcold = "OvercastCold",
	overcast = "OvercastCold",
	cold = "OvercastCold",
	cloudy = "OvercastCold",
	goldensun = "OvercastCold",
	sunny = "OvercastCold",
	sunnyday = "OvercastCold",
	sun = "OvercastCold",
	goldenhour = "OvercastCold",
	day = "OvercastCold",
	neondusk = "OvercastCold",
	dusk = "OvercastCold",
	sunset = "OvercastCold",
	night = "OvercastCold",
	snowflurry = "SnowFlurry",
	flurry = "SnowFlurry",
	lightsnow = "SnowFlurry",
	overcastsnow = "SnowFlurry",
	heavysnowcover = "HeavySnowCover",
	heavysnow = "HeavySnowCover",
	wintersnow = "HeavySnowCover",
	snowywinter = "HeavySnowCover",
	snow = "HeavySnowCover",
	snowy = "HeavySnowCover",
	blizzard = "HeavySnowCover",
	coldrainstorm = "ColdRainStorm",
	rainstorm = "ColdRainStorm",
	rainydusk = "ColdRainStorm",
	rain = "ColdRainStorm",
	rainy = "ColdRainStorm",
	storm = "ColdRainStorm",
	sleetmix = "ColdRainStorm",
}

local CANONICAL_PRESET_NAME = "OvercastCold"
local NATURAL_TRANSITION_DURATION = 38.0
local PLAYER_CHOICE_TRANSITION = 5.5
local DEFAULT_TRANSITION = NATURAL_TRANSITION_DURATION

local function resolvePresetName(raw: any): string?
	if typeof(raw) ~= "string" or raw == "" then
		return nil
	end
	if PRESETS[raw] then
		return raw
	end
	return PRESET_ALIASES[string.lower(raw)]
end

--------------------------------------------------------------------------------
-- Instance Helpers
--------------------------------------------------------------------------------
local function ensureSingleLightingChild(className: string, name: string): Instance
	local keep: Instance? = nil
	for _, child in ipairs(Lighting:GetChildren()) do
		if child.ClassName == className then
			if keep == nil then
				keep = child
			else
				child:Destroy()
			end
		end
	end
	local result: Instance
	if keep == nil then
		result = Instance.new(className)
		result.Parent = Lighting
	else
		result = keep
	end
	result.Name = name
	return result
end

local function ensureVolumetricClouds(): Clouds
	local terrain = Workspace.Terrain
	local existing = terrain:FindFirstChildOfClass("Clouds")
	if existing then
		return existing
	end
	local clouds = Instance.new("Clouds")
	clouds.Name = "Clouds"
	clouds.Parent = terrain
	return clouds
end

local function getAtmosphere(): Atmosphere
	return ensureSingleLightingChild("Atmosphere", "WoDAtmosphere") :: Atmosphere
end

local function getBloom(): BloomEffect
	return ensureSingleLightingChild("BloomEffect", "WoDBloom") :: BloomEffect
end

local function getColorCorrection(): ColorCorrectionEffect
	return ensureSingleLightingChild("ColorCorrectionEffect", "WoDColorCorrection") :: ColorCorrectionEffect
end

local function getSunRays(): SunRaysEffect
	return ensureSingleLightingChild("SunRaysEffect", "WoDSunRays") :: SunRaysEffect
end

local function getSky(): Sky
	return ensureSingleLightingChild("Sky", "WoDSky") :: Sky
end

--------------------------------------------------------------------------------
-- Static Stack & Harbor Water
--------------------------------------------------------------------------------
-- Cold steel-slate harbor water (mean RGB = 0.214 < 0.28).
local HARBOR_WATER_COLOR = Color3.fromRGB(32, 56, 76)

local function pinHarborWater()
	pcall(function()
		local terrain = Workspace.Terrain
		terrain.WaterColor = HARBOR_WATER_COLOR
		terrain.WaterReflectance = 0.52
		terrain.WaterTransparency = 0.18
		terrain.WaterWaveSize = 0.14
		terrain.WaterWaveSpeed = 9
	end)
end

local function enable2022Materials()
	pcall(function()
		(MaterialService :: any).Use2022Materials = true
	end)
end

local function applyStaticLighting()
	pcall(function()
		local anyLighting: any = Lighting
		anyLighting.Technology = Enum.Technology.Future
	end)
	enable2022Materials()
	pinHarborWater()

	Lighting.GlobalShadows = true
	Lighting.EnvironmentDiffuseScale = STATIC_LIGHTING.EnvironmentDiffuseScale
	Lighting.EnvironmentSpecularScale = STATIC_LIGHTING.EnvironmentSpecularScale
	Lighting.GeographicLatitude = STATIC_LIGHTING.GeographicLatitude
	Lighting.ColorShift_Bottom = STATIC_LIGHTING.ColorShift_Bottom
end

local function applyPostEffectsBase()
	local bloom = getBloom()
	bloom.Enabled = true
	bloom.Intensity = BASE_BLOOM.Intensity
	bloom.Size = BASE_BLOOM.Size
	bloom.Threshold = BASE_BLOOM.Threshold

	local cc = getColorCorrection()
	cc.Enabled = true

	local sunRays = getSunRays()
	sunRays.Enabled = false
	sunRays.Intensity = 0
	sunRays.Spread = 0

	local dof = ensureSingleLightingChild("DepthOfFieldEffect", "WoDDepthOfField") :: DepthOfFieldEffect
	dof.Enabled = true
	dof.FarIntensity = BASE_DOF.FarIntensity
	dof.FocusDistance = BASE_DOF.FocusDistance
	dof.InFocusRadius = BASE_DOF.InFocusRadius
	dof.NearIntensity = BASE_DOF.NearIntensity

	for _, child in ipairs(Lighting:GetChildren()) do
		if child:IsA("BlurEffect") then
			child:Destroy()
		end
	end
end

local function cleanupLegacyClutter()
	local leoCity = Workspace:FindFirstChild("LeoCity")
	if leoCity then
		local beacons = leoCity:FindFirstChild("CityNavigationBeacons")
		if beacons then
			beacons:Destroy()
		end
	end
	local wsBeacons = Workspace:FindFirstChild("CityNavigationBeacons")
	if wsBeacons then
		wsBeacons:Destroy()
	end
	local viral = Workspace:FindFirstChild("LeoCityViralZones")
	if viral then
		viral:Destroy()
	end
	local canopy = Workspace:FindFirstChild("LegacyPrecipitationCanopy")
	if canopy then
		canopy:Destroy()
	end
end

local function publishCanonicalValues()
	local base = PRESETS[CANONICAL_PRESET_NAME]
	Lighting:SetAttribute("WoDBaseBloomIntensity", BASE_BLOOM.Intensity)
	Lighting:SetAttribute("WoDBaseBloomSize", BASE_BLOOM.Size)
	Lighting:SetAttribute("WoDBaseBloomThreshold", BASE_BLOOM.Threshold)
	Lighting:SetAttribute("WoDBaseSunRays", 0)
	Lighting:SetAttribute("WoDBaseDoFFar", BASE_DOF.FarIntensity)
	Lighting:SetAttribute("WoDBaseShadowSoftness", base.shadowSoftness)
	Lighting:SetAttribute("WoDBaseClockTime", base.clockTime)
	Lighting:SetAttribute("WoDBaseContrast", base.ccContrast)
	Lighting:SetAttribute("WoDBaseSaturation", base.ccSaturation)
	Lighting:SetAttribute("WoDLightingPresets", table.concat(PRESET_ORDER, ","))
	Lighting:SetAttribute("GraphicsConfiguredV3", true)
	Lighting:SetAttribute("GraphicsConfiguredV2", true)
	Lighting:SetAttribute("GraphicsConfiguredV1", true)
end

--------------------------------------------------------------------------------
-- Safety Clamp Guard (Enforces Anti-Bloom & Never-Too-Dark Visibility)
--------------------------------------------------------------------------------
local function enforceColdOvercastSafetyClamps(p: LightingPreset)
	local bloom = getBloom()
	bloom.Threshold = BASE_BLOOM.Threshold
	bloom.Size = BASE_BLOOM.Size
	bloom.Intensity = math.clamp(p.bloomIntensity, 0.05, 0.14)

	local sunRays = getSunRays()
	sunRays.Enabled = false
	sunRays.Intensity = 0

	local sky = getSky()
	sky.CelestialBodiesShown = false
	sky.SunAngularSize = 0
	sky.MoonAngularSize = 0
	sky.StarCount = 0
end

--------------------------------------------------------------------------------
-- Preset Application (Snap or Tween)
--------------------------------------------------------------------------------
local activePresetName = CANONICAL_PRESET_NAME
local activeTweens: { Tween } = {}

local function cancelActiveTweens()
	for _, tw in ipairs(activeTweens) do
		pcall(function()
			tw:Cancel()
		end)
		pcall(function()
			tw:Destroy()
		end)
	end
	table.clear(activeTweens)
end

local function lightingGoals(p: LightingPreset): { [string]: any }
	return {
		ClockTime = math.clamp(p.clockTime, 13.5, 15.2),
		Brightness = math.clamp(p.brightness, 1.68, 1.96),
		ExposureCompensation = math.clamp(p.exposureCompensation, -0.05, 0.20),
		ShadowSoftness = p.shadowSoftness,
		Ambient = Color3.new(
			math.max(p.ambient.R, 118 / 255),
			math.max(p.ambient.G, 128 / 255),
			math.max(p.ambient.B, 144 / 255)
		),
		OutdoorAmbient = Color3.new(
			math.max(p.outdoorAmbient.R, 146 / 255),
			math.max(p.outdoorAmbient.G, 158 / 255),
			math.max(p.outdoorAmbient.B, 174 / 255)
		),
		ColorShift_Top = p.colorShiftTop,
		FogColor = p.fogColor,
		FogStart = p.fogStart,
		FogEnd = p.fogEnd,
	}
end

local function atmosphereGoals(p: LightingPreset): { [string]: any }
	return {
		Density = math.clamp(p.atmosphereDensity, 0.115, 0.162),
		Offset = p.atmosphereOffset,
		Glare = 0,
		Haze = math.clamp(p.atmosphereHaze, 0.15, 0.75),
		Color = p.atmosphereColor,
		Decay = p.atmosphereDecay,
	}
end

local function cloudGoals(p: LightingPreset): { [string]: any }
	return {
		Cover = math.clamp(p.cloudCover, 0.89, 0.97),
		Density = p.cloudDensity,
		Color = p.cloudColor,
	}
end

local function ccGoals(p: LightingPreset): { [string]: any }
	return {
		Brightness = p.ccBrightness,
		Contrast = p.ccContrast,
		Saturation = p.ccSaturation,
		TintColor = p.ccTintColor,
	}
end

local function setProps(inst: Instance, goals: { [string]: any })
	local anyInst: any = inst
	for k, v in pairs(goals) do
		anyInst[k] = v
	end
end

local function applyPreset(p: LightingPreset, instant: boolean, duration: number)
	cancelActiveTweens()
	local atmosphere = getAtmosphere()
	local clouds = ensureVolumetricClouds()
	local bloom = getBloom()
	local cc = getColorCorrection()
	clouds.Enabled = true

	activePresetName = p.name
	Lighting:SetAttribute("WoDActivePreset", p.name)
	Lighting:SetAttribute("WoDActivePresetClockTime", p.clockTime)
	Lighting:SetAttribute("WoDActivePresetFogEnd", p.fogEnd)
	enforceColdOvercastSafetyClamps(p)

	local targetBloomIntensity = math.clamp(p.bloomIntensity, 0.05, 0.14)
	if instant or duration <= 0.05 then
		setProps(Lighting, lightingGoals(p))
		setProps(atmosphere, atmosphereGoals(p))
		setProps(clouds, cloudGoals(p))
		setProps(cc, ccGoals(p))
		bloom.Intensity = targetBloomIntensity
		bloom.Size = BASE_BLOOM.Size
		bloom.Threshold = BASE_BLOOM.Threshold
		Lighting:SetAttribute("WoDPresetTransitionEnd", os.clock())
		return
	end

	local info = TweenInfo.new(duration, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
	local tweens = {
		TweenService:Create(Lighting, info, lightingGoals(p)),
		TweenService:Create(atmosphere, info, atmosphereGoals(p)),
		TweenService:Create(clouds, info, cloudGoals(p)),
		TweenService:Create(cc, info, ccGoals(p)),
		TweenService:Create(bloom, info, {
			Intensity = targetBloomIntensity,
			Size = BASE_BLOOM.Size,
			Threshold = BASE_BLOOM.Threshold,
		}),
	}
	for _, tw in ipairs(tweens) do
		table.insert(activeTweens, tw)
		tw.Completed:Once(function()
			local idx = table.find(activeTweens, tw)
			if idx then
				table.remove(activeTweens, idx)
			end
			pcall(function()
				tw:Destroy()
			end)
		end)
		tw:Play()
	end
	Lighting:SetAttribute("WoDPresetTransitionEnd", os.clock() + duration)
	task.delay(duration + 0.05, function()
		if activePresetName == p.name then
			setProps(Lighting, lightingGoals(p))
			setProps(atmosphere, atmosphereGoals(p))
			setProps(clouds, cloudGoals(p))
			setProps(cc, ccGoals(p))
			enforceColdOvercastSafetyClamps(p)
		end
	end)
end

local function snapshot(p: LightingPreset): { [string]: any }
	local out: { [string]: any } = {}
	for k, v in pairs(p :: any) do
		out[k] = v
	end
	return out
end

--------------------------------------------------------------------------------
-- Entry Points: ServerStorage.WoDSetLightingPreset + Remotes.SelectWeatherPreset
--------------------------------------------------------------------------------
local function ensureEntryPoint(): BindableFunction
	local existing = ServerStorage:FindFirstChild("WoDSetLightingPreset")
	if existing and existing:IsA("BindableFunction") then
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local bf = Instance.new("BindableFunction")
	bf.Name = "WoDSetLightingPreset"
	bf.Parent = ServerStorage
	return bf
end

local function ensureWeatherSyncBindable(): BindableEvent
	local existing = ServerStorage:FindFirstChild("WoDWeatherSyncEvent")
	if existing and existing:IsA("BindableEvent") then
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local be = Instance.new("BindableEvent")
	be.Name = "WoDWeatherSyncEvent"
	be.Parent = ServerStorage
	return be
end

local function ensureSelectWeatherRemote(): RemoteEvent
	local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
	if not remotesFolder then
		remotesFolder = Instance.new("Folder")
		remotesFolder.Name = "Remotes"
		remotesFolder.Parent = ReplicatedStorage
	end
	local existing = remotesFolder:FindFirstChild("SelectWeatherPreset")
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local re = Instance.new("RemoteEvent")
	re.Name = "SelectWeatherPreset"
	re.Parent = remotesFolder
	return re
end

local entryPoint = ensureEntryPoint()
local weatherSyncBindable = ensureWeatherSyncBindable()
local selectWeatherRemote = ensureSelectWeatherRemote()

entryPoint.OnInvoke = function(presetName: any, opts: any): { [string]: any }
	local resolved = if presetName == nil or presetName == ""
		then activePresetName
		else resolvePresetName(presetName)
	local preset = if resolved then PRESETS[resolved] else nil
	if not preset then
		warn(string.format("[GraphicsAndAtmosphereService] Unknown lighting preset '%s'; keeping '%s'.", tostring(presetName), activePresetName))
		return snapshot(PRESETS[activePresetName])
	end
	local instant = false
	local duration = NATURAL_TRANSITION_DURATION
	local fromWeatherService = false
	if typeof(opts) == "table" then
		if opts.instant == true then
			instant = true
		end
		if typeof(opts.duration) == "number" then
			duration = math.clamp(opts.duration, 0, 120)
		end
		if opts.fromWeatherService == true then
			fromWeatherService = true
		end
	elseif opts == true then
		instant = true
	end
	applyPreset(preset, instant, duration)
	if not fromWeatherService then
		weatherSyncBindable:Fire(preset.name, instant, duration, false)
	end
	return snapshot(preset)
end

-- Client preset selection via Remotes.SelectWeatherPreset (delegates through WoDWeatherSyncEvent so
-- snow cover, storm puddles, precipitation, and lighting crossfade smoothly over 5.5s together).
local lastClientSelectAt: { [number]: number } = {}
selectWeatherRemote.OnServerEvent:Connect(function(player: Player, requestedPreset: any, instantOpt: any)
	local now = os.clock()
	if now - (lastClientSelectAt[player.UserId] or 0) < 0.35 then
		return
	end
	lastClientSelectAt[player.UserId] = now
	local resolved = resolvePresetName(requestedPreset)
	if not resolved then
		return
	end
	local instant = instantOpt == true
	local duration = if instant then 0 else PLAYER_CHOICE_TRANSITION
	applyPreset(PRESETS[resolved], instant, duration)
	weatherSyncBindable:Fire(resolved, instant, duration, true)
end)

--------------------------------------------------------------------------------
-- Boot
--------------------------------------------------------------------------------
local function configureGraphics()
	applyStaticLighting()
	applyPostEffectsBase()
	applyPreset(PRESETS[activePresetName], true, 0)
	cleanupLegacyClutter()
	publishCanonicalValues()
end

configureGraphics()

task.delay(3, function()
	if Lighting:FindFirstChildOfClass("Atmosphere") == nil or Workspace.Terrain:FindFirstChildOfClass("Clouds") == nil then
		configureGraphics()
	end
end)

print(string.format(
	"[GraphicsAndAtmosphereService] Cold Nordic overcast stack active (preset=%s, ClockTime=%.2f, Brightness=%.2f, BloomThreshold=%.2f, BloomIntensity=%.2f); 4 cold presets ready.",
	activePresetName,
	PRESETS[activePresetName].clockTime,
	PRESETS[activePresetName].brightness,
	BASE_BLOOM.Threshold,
	BASE_BLOOM.Intensity
))

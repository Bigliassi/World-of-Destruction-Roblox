--!strict
--[[
	WeatherTimeService.script.luau
	World of Destruction - Dynamic Cold Overcast, Snow Cover & Rain-Storm Director (Server)

	Responsibilities:
	  1. Boots into crisp cold Nordic overcast daylight ("OvercastCold") and cycles organically
	     every 185 seconds with ultra-gradual 38-second crossfades (5.5s on manual player choice)
	     across 4 Canonical Cold Overcast Weather Presets:
	       "OvercastCold" -> "SnowFlurry" -> "HeavySnowCover" -> "ColdRainStorm"
	     Syncs with GraphicsAndAtmosphereService via ServerStorage.WoDSetLightingPreset and
	     ServerStorage.WoDWeatherSyncEvent / ReplicatedStorage.Remotes.SelectWeatherPreset.
	  2. Publishes Workspace weather attributes:
	     WeatherName, CurrentWeather, SnowRate, RainRate, SnowIntensity, RainIntensity,
	     SnowCoverActive, PuddlesActive, FrostDustingActive, SnowFlakeScale, WindGust,
	     RainSheen, RoadGripMultiplier, StreetLightsOn, WeatherTransitionDuration, etc.
	  3. Progressive 16-Slice Snow Accumulation & Melt ("HeavySnowCover", SnowCoverActive = true):
	     Gradually frosts and transforms streets, sidewalks, plazas, and building roofs into soft
	     cool white-grey winter snow (RGB(212, 220, 230) Enum.Material.Snow -- zero blinding 255 glare!)
	     with anti-pop late material swap (>= 0.80 alpha accumulate, >= 0.18 alpha melt) while keeping
	     dual dark matte tire-track grooves crisply visible along avenues.
	     In "SnowFlurry", smoothly tweens light frost dusting ("FrostCurbOverlay") along curbs & park edges.
	  4. Gradual Rainwater Puddle Pooling/Evaporation & Smooth Cloud-Flash ("ColdRainStorm"):
	     Tweens reflective rainwater puddles ("StormPuddle") across avenues and intersections over
	     the full transition duration, interpolates wet-asphalt sheen (Reflectance <= 0.075), and triggers
	     smooth distant cool cloud-flash swells (0.09s rise -> 0.75s Sine.Out decay, Brightness <= 1.90).
	  5. Individual Room Window Bays & District Streetlamps:
	     Staggers 1.8s interior fades across individual room WindowBays (NEVER wide horizontal planks!)
	     over 60% of the weather transition so city office rooms flicker on naturally as storms roll in.
]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Palette = require(Shared:WaitForChild("MaterialPalette"))

--------------------------------------------------------------------------------
-- Lighting & Sync Entry Points (owned by GraphicsAndAtmosphereService)
--------------------------------------------------------------------------------
local setLightingPreset: BindableFunction? = nil
do
	local found = ServerStorage:WaitForChild("WoDSetLightingPreset", 15)
	if found and found:IsA("BindableFunction") then
		setLightingPreset = found
	else
		warn("[WeatherTimeService] ServerStorage.WoDSetLightingPreset missing; lighting stays on boot preset.")
	end
end

local weatherSyncEvent: BindableEvent? = nil
do
	local found = ServerStorage:FindFirstChild("WoDWeatherSyncEvent") or ServerStorage:WaitForChild("WoDWeatherSyncEvent", 10)
	if found and found:IsA("BindableEvent") then
		weatherSyncEvent = found
	end
end

local function requestLightingPreset(name: string, instant: boolean, duration: number): number?
	local bf = setLightingPreset
	if not bf then
		return nil
	end
	local ok, result = pcall(function()
		return bf:Invoke(name, {
			instant = instant,
			duration = duration,
			fromWeatherService = true,
		})
	end)
	if ok and typeof(result) == "table" then
		return tonumber((result :: any).clockTime)
	end
	if not ok then
		warn("[WeatherTimeService] WoDSetLightingPreset failed: " .. tostring(result))
	end
	return nil
end

--------------------------------------------------------------------------------
-- 4 Canonical Cold Overcast Weather Presets
--------------------------------------------------------------------------------
type WeatherPreset = {
	name: string,
	displayName: string,
	timeOfDayState: string,
	clockTime: number,
	brightness: number,
	exposureCompensation: number,
	ambient: Color3,
	outdoorAmbient: Color3,
	dwellSeconds: number,
	gripMultiplier: number,
	isSnowing: boolean,
	isRaining: boolean,
	snowRate: number,
	rainRate: number,
	snowIntensity: number,
	rainIntensity: number,
	snowCoverActive: boolean,
	frostDustingActive: boolean,
	puddlesActive: boolean,
	roadReflectance: number,
	rainSheen: number,
	windX: number,
	windZ: number,
	snowFlakeScale: number,
	windGust: number,
	windowLitFraction: number,
	headlightsRecommended: boolean,
	streetLightsOn: boolean,
}

local PRESETS: { WeatherPreset } = {
	{
		name = "OvercastCold",
		displayName = "Cold Nordic Grey Overcast",
		timeOfDayState = "OvercastDay",
		clockTime = 14.3,
		brightness = 1.92,
		exposureCompensation = 0.14,
		ambient = Color3.fromRGB(134, 144, 160),
		outdoorAmbient = Color3.fromRGB(162, 174, 190),
		dwellSeconds = 185.0,
		gripMultiplier = 1.0,
		isSnowing = false,
		isRaining = false,
		snowRate = 0,
		rainRate = 0,
		snowIntensity = 0.0,
		rainIntensity = 0.0,
		snowCoverActive = false,
		frostDustingActive = false,
		puddlesActive = false,
		roadReflectance = 0.03,
		rainSheen = 0.05,
		windX = -2.2,
		windZ = 1.0,
		snowFlakeScale = 0.85,
		windGust = 0.12,
		windowLitFraction = 0.28,
		headlightsRecommended = false,
		streetLightsOn = false,
	},
	{
		name = "SnowFlurry",
		displayName = "Cold Grey Sky & Swirling Snow Flurries",
		timeOfDayState = "OvercastFlurry",
		clockTime = 14.1,
		brightness = 1.82,
		exposureCompensation = 0.12,
		ambient = Color3.fromRGB(128, 138, 154),
		outdoorAmbient = Color3.fromRGB(156, 168, 184),
		dwellSeconds = 185.0,
		gripMultiplier = 0.96,
		isSnowing = true,
		isRaining = false,
		snowRate = 95,
		rainRate = 0,
		snowIntensity = 0.48,
		rainIntensity = 0.0,
		snowCoverActive = false,
		frostDustingActive = true,
		puddlesActive = false,
		roadReflectance = 0.04,
		rainSheen = 0.15,
		windX = -5.0,
		windZ = 2.0,
		snowFlakeScale = 0.95,
		windGust = 0.40,
		windowLitFraction = 0.42,
		headlightsRecommended = true,
		streetLightsOn = true,
	},
	{
		name = "HeavySnowCover",
		displayName = "Winter Snowfall & Snow-Covered Streets",
		timeOfDayState = "OvercastWinter",
		clockTime = 13.9,
		brightness = 1.76,
		exposureCompensation = 0.10,
		ambient = Color3.fromRGB(126, 136, 152),
		outdoorAmbient = Color3.fromRGB(154, 166, 182),
		dwellSeconds = 185.0,
		gripMultiplier = 0.91,
		isSnowing = true,
		isRaining = false,
		snowRate = 190,
		rainRate = 0,
		snowIntensity = 1.0,
		rainIntensity = 0.0,
		snowCoverActive = true,
		frostDustingActive = true,
		puddlesActive = false,
		roadReflectance = 0.0,
		rainSheen = 0.10,
		windX = -8.2,
		windZ = 3.1,
		snowFlakeScale = 1.30,
		windGust = 0.85,
		windowLitFraction = 0.56,
		headlightsRecommended = true,
		streetLightsOn = true,
	},
	{
		name = "ColdRainStorm",
		displayName = "Cold Grey Rain & Storm Puddles",
		timeOfDayState = "OvercastStorm",
		clockTime = 14.6,
		brightness = 1.70,
		exposureCompensation = 0.09,
		ambient = Color3.fromRGB(120, 130, 146),
		outdoorAmbient = Color3.fromRGB(148, 160, 176),
		dwellSeconds = 185.0,
		gripMultiplier = 0.89,
		isSnowing = false,
		isRaining = true,
		snowRate = 0,
		rainRate = 165,
		snowIntensity = 0.0,
		rainIntensity = 0.90,
		snowCoverActive = false,
		frostDustingActive = false,
		puddlesActive = true,
		roadReflectance = 0.07,
		rainSheen = 0.80,
		windX = -7.5,
		windZ = 2.8,
		snowFlakeScale = 0.65,
		windGust = 0.60,
		windowLitFraction = 0.60,
		headlightsRecommended = true,
		streetLightsOn = true,
	},
}

local PRESET_ALIASES: { [string]: string } = {
	overcastcold = "OvercastCold",
	overcast = "OvercastCold",
	goldensun = "OvercastCold",
	sunny = "OvercastCold",
	neondusk = "OvercastCold",
	snowflurry = "SnowFlurry",
	flurry = "SnowFlurry",
	heavysnowcover = "HeavySnowCover",
	heavysnow = "HeavySnowCover",
	wintersnow = "HeavySnowCover",
	snow = "HeavySnowCover",
	coldrainstorm = "ColdRainStorm",
	rainstorm = "ColdRainStorm",
	rain = "ColdRainStorm",
	storm = "ColdRainStorm",
}

local PRESET_INDEX_BY_NAME: { [string]: number } = {}
for idx, p in ipairs(PRESETS) do
	PRESET_INDEX_BY_NAME[p.name] = idx
end

local function resolveWeatherIndex(raw: any): number?
	local key = tostring(raw or "")
	if PRESET_INDEX_BY_NAME[key] then
		return PRESET_INDEX_BY_NAME[key]
	end
	local aliased = PRESET_ALIASES[string.lower(key)]
	if aliased then
		return PRESET_INDEX_BY_NAME[aliased]
	end
	return nil
end

local NATURAL_TRANSITION_DURATION = 38.0
local PLAYER_CHOICE_TRANSITION = 5.5
local TRANSITION_DURATION = NATURAL_TRANSITION_DURATION
local MANUAL_HOLD_DURATION = 240.0
local SURFACE_SLICE_COUNT = 16
local SURFACE_YIELD_BATCH = 500
local currentPresetIndex = 1
local manualHoldUntil = 0.0

-- Soft cool winter snow colors (NEVER blinding 255 white!)
local SNOW_ACCUM_COLOR = Color3.fromRGB(212, 220, 230)
local SNOW_STREET_COLOR = Color3.fromRGB(204, 212, 224)
local TIRE_GROOVE_SNOW_COLOR = Color3.fromRGB(54, 58, 66)
local STORM_PUDDLE_COLOR = Color3.fromRGB(68, 82, 102)

-- Anti-glare interior window colors (warm amber vs cool blue-grey contrast)
local WINDOW_LIT_WARM = Color3.fromRGB(224, 192, 138)
local WINDOW_LIT_COOL = Color3.fromRGB(178, 198, 222)

--------------------------------------------------------------------------------
-- Surface Caches: Roads, Roofs/Sidewalks/Plazas, Tire Tracks, Frost & Puddles
--------------------------------------------------------------------------------
type SurfaceBackup = {
	material: Enum.Material,
	color: Color3,
	reflectance: number,
	transparency: number,
}

local roadsFolderRef: Instance? = nil
local surfaceBackups: { [BasePart]: SurfaceBackup } = {}
local roadAsphaltParts: { BasePart } = {}
local snowCoverSurfaceParts: { BasePart } = {}
local tireTrackParts: { BasePart } = {}
local frostOverlayParts: { BasePart } = {}
local stormPuddleParts: { BasePart } = {}
local surfacePassGeneration = 0
local citySurfacesCollected = false
local activeSurfaceTweens: { Tween } = {}
local activeCloudFlashTween: Tween? = nil
local cloudFlashGeneration = 0

local function cancelActiveSurfaceTweens()
	for _, tw in ipairs(activeSurfaceTweens) do
		pcall(function()
			tw:Cancel()
		end)
		pcall(function()
			tw:Destroy()
		end)
	end
	table.clear(activeSurfaceTweens)
end

local function cancelCloudFlashTween()
	cloudFlashGeneration += 1
	local tw = activeCloudFlashTween
	activeCloudFlashTween = nil
	if tw then
		pcall(function()
			tw:Cancel()
		end)
		pcall(function()
			tw:Destroy()
		end)
	end
end

local function lerpNum(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function cacheBackup(part: BasePart)
	if not surfaceBackups[part] then
		surfaceBackups[part] = {
			material = part.Material,
			color = part.Color,
			reflectance = part.Reflectance,
			transparency = part.Transparency,
		}
	end
end

local function isDrivableAsphaltPart(part: BasePart): boolean
	if Palette.isRoadPart(part) then
		return true
	end
	local n = part.Name
	return n == "SurfaceParkingLot"
		or n == "ParkDriveNS"
		or n == "ParkDriveEW"
		or n == "OuterRingHighway"
		or n == "RingCornerApron"
end

local function isSnowAccumulableSurface(part: BasePart): boolean
	if CollectionService:HasTag(part, "SnowSurface") then
		return true
	end
	local n = part.Name
	if string.sub(n, 1, 13) == "SidewalkBlock" then
		return true
	end
	return n == "ParapetCrown"
		or n == "RoofScreen"
		or n == "Deck"
		or n == "ExpoGranitePlaza"
		or n == "DemolitionDerbyArena"
		or n == "CampusQuadStone"
		or n == "BlockCourtyard"
		or n == "LeoCentralCourt"
		or n == "VaultForecourt"
		or n == "ArchPlazaStone"
		or n == "QuarryBenchTop"
		or n == "GazeboRoof"
		or n == "ParkLawnSlab"
		or n == "ParkKnollEllipsoid"
		or n == "MansardRoofSlope"
		or n == "CopperCivicRoof"
end

local function collectCityWeatherSurfaces(city: Instance)
	table.clear(roadAsphaltParts)
	table.clear(snowCoverSurfaceParts)
	table.clear(tireTrackParts)
	table.clear(frostOverlayParts)
	table.clear(stormPuddleParts)

	for _, inst in ipairs(city:GetDescendants()) do
		if inst:IsA("BasePart") then
			if CollectionService:HasTag(inst, "StormPuddle") or inst.Name == "StormPuddle" or inst.Name == "GutterPuddle" then
				cacheBackup(inst)
				table.insert(stormPuddleParts, inst)
			elseif CollectionService:HasTag(inst, "FrostCurbOverlay") or inst.Name == "FrostCurbOverlay" then
				cacheBackup(inst)
				table.insert(frostOverlayParts, inst)
			elseif inst.Name == "TireTrack" then
				cacheBackup(inst)
				table.insert(tireTrackParts, inst)
			elseif isDrivableAsphaltPart(inst) then
				Palette.applyAsphalt(inst, false)
				cacheBackup(inst)
				table.insert(roadAsphaltParts, inst)
			elseif isSnowAccumulableSurface(inst) then
				cacheBackup(inst)
				table.insert(snowCoverSurfaceParts, inst)
			end
		end
	end
	citySurfacesCollected = true
end

local function applyWeatherSurfacesForPreset(preset: WeatherPreset, instant: boolean, duration: number?)
	if not citySurfacesCollected then
		return
	end
	surfacePassGeneration += 1
	local myGen = surfacePassGeneration
	cancelActiveSurfaceTweens()

	local dur = if instant then 0.0 else math.max(tonumber(duration) or NATURAL_TRANSITION_DURATION, 0.25)
	local useInstant = instant or dur <= 0.05
	local targetFrostTrans = if preset.snowCoverActive
		then 0.0
		elseif preset.frostDustingActive then 0.38
		else 1.0
	local targetPuddleTrans = if preset.puddlesActive then 0.16 else 1.0
	local targetPuddleRefl = if preset.puddlesActive then 0.30 else 0.0
	local targetRoadRefl = if preset.snowCoverActive
		then 0.0
		else math.clamp(preset.roadReflectance, 0.0, 0.075)

	if useInstant then
		-- 1. Frost overlays (instant boot / sync snap)
		for _, frost in ipairs(frostOverlayParts) do
			if frost and frost.Parent then
				frost.Material = Enum.Material.Snow
				frost.Color = SNOW_ACCUM_COLOR
				frost.Reflectance = 0
				frost.Transparency = targetFrostTrans
			end
		end

		-- 2. Storm puddles (instant boot / sync snap)
		for _, puddle in ipairs(stormPuddleParts) do
			if puddle and puddle.Parent then
				puddle.Material = Enum.Material.Glass
				puddle.Color = STORM_PUDDLE_COLOR
				puddle.Reflectance = targetPuddleRefl
				puddle.Transparency = targetPuddleTrans
			end
		end

		-- 3. Tire-track grooves (clamped Reflectance <= 0.07)
		for _, track in ipairs(tireTrackParts) do
			if track and track.Parent then
				local orig = surfaceBackups[track]
				if preset.snowCoverActive then
					track.Material = Enum.Material.Asphalt
					track.Color = TIRE_GROOVE_SNOW_COLOR
					track.Reflectance = 0.04
					track.Transparency = 0.08
				elseif orig then
					track.Material = orig.material
					track.Color = orig.color
					track.Reflectance = math.clamp(if preset.puddlesActive then 0.07 else orig.reflectance, 0.0, 0.07)
					track.Transparency = orig.transparency
				end
			end
		end

		-- 4. Roads + Sidewalks/Plazas/Building Roofs (instant boot / sync snap)
		for _, road in ipairs(roadAsphaltParts) do
			if road and road.Parent then
				local orig = surfaceBackups[road]
				if preset.snowCoverActive then
					road.Material = Enum.Material.Snow
					road.Color = SNOW_STREET_COLOR
					road.Reflectance = 0.0
				elseif orig then
					road.Material = Enum.Material.Asphalt
					road.Color = if preset.puddlesActive then Palette.Colors.WetAsphalt else orig.color
					road.Reflectance = targetRoadRefl
				end
			end
		end

		for _, surf in ipairs(snowCoverSurfaceParts) do
			if surf and surf.Parent then
				local orig = surfaceBackups[surf]
				if preset.snowCoverActive then
					surf.Material = Enum.Material.Snow
					surf.Color = SNOW_ACCUM_COLOR
					surf.Reflectance = 0.0
				elseif orig then
					surf.Material = orig.material
					surf.Color = orig.color
					surf.Reflectance = math.clamp(
						if preset.puddlesActive then math.min(orig.reflectance + 0.03, 0.075) else orig.reflectance,
						0.0,
						0.075
					)
				end
			end
		end
		return
	end

	-- Progressive non-instant surface accumulation & melt director over `dur` seconds
	local tweenInfo = TweenInfo.new(dur, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)

	-- 1. Frost overlays: set Snow material & soft winter color, then tween Transparency over `dur`
	for _, frost in ipairs(frostOverlayParts) do
		if frost and frost.Parent then
			frost.Material = Enum.Material.Snow
			frost.Color = SNOW_ACCUM_COLOR
			frost.Reflectance = 0
			if math.abs(frost.Transparency - targetFrostTrans) > 0.001 then
				local tw = TweenService:Create(frost, tweenInfo, {
					Transparency = targetFrostTrans,
				})
				table.insert(activeSurfaceTweens, tw)
				tw:Play()
			else
				frost.Transparency = targetFrostTrans
			end
		end
	end

	-- 2. Storm puddles: keep current Transparency (e.g. 1.0), set Glass + puddle color, and tween
	--    pooling ({ Transparency = 0.16, Reflectance = 0.30 }) or evaporation ({ Transparency = 1.0, Reflectance = 0.0 })
	for _, puddle in ipairs(stormPuddleParts) do
		if puddle and puddle.Parent then
			puddle.Material = Enum.Material.Glass
			puddle.Color = STORM_PUDDLE_COLOR
			if math.abs(puddle.Transparency - targetPuddleTrans) > 0.001 or math.abs(puddle.Reflectance - targetPuddleRefl) > 0.001 then
				local tw = TweenService:Create(puddle, tweenInfo, {
					Transparency = targetPuddleTrans,
					Reflectance = targetPuddleRefl,
				})
				table.insert(activeSurfaceTweens, tw)
				tw:Play()
			else
				puddle.Transparency = targetPuddleTrans
				puddle.Reflectance = targetPuddleRefl
			end
		end
	end

	-- 3. Tire-track grooves: tween Transparency, Color, and Reflectance (strictly clamped <= 0.07)
	for _, track in ipairs(tireTrackParts) do
		if track and track.Parent then
			local orig = surfaceBackups[track]
			local targetCol: Color3? = nil
			local targetRefl = 0.04
			local targetTrans = 0.08
			if preset.snowCoverActive then
				track.Material = Enum.Material.Asphalt
				targetCol = TIRE_GROOVE_SNOW_COLOR
				targetRefl = 0.04
				targetTrans = 0.08
			elseif orig then
				track.Material = orig.material
				targetCol = orig.color
				targetRefl = math.clamp(if preset.puddlesActive then 0.07 else orig.reflectance, 0.0, 0.07)
				targetTrans = orig.transparency
			end
			if targetCol then
				track.Reflectance = math.clamp(track.Reflectance, 0.0, 0.07)
				local tw = TweenService:Create(track, tweenInfo, {
					Color = targetCol,
					Transparency = targetTrans,
					Reflectance = targetRefl,
				})
				table.insert(activeSurfaceTweens, tw)
				tw:Play()
			end
		end
	end

	-- 4. Roads + Snow-Accumulable Surfaces: 16-Slice Progressive Accumulation & Melt (Zero Pop!)
	local roadCount = #roadAsphaltParts
	local roadStartCol: { Color3 } = table.create(roadCount)
	local roadTargetCol: { Color3 } = table.create(roadCount)
	local roadStartRefl: { number } = table.create(roadCount)
	local roadWasSnow: { boolean } = table.create(roadCount)
	for i = 1, roadCount do
		local road = roadAsphaltParts[i]
		local orig = surfaceBackups[road]
		if road and road.Parent then
			roadStartCol[i] = road.Color
			roadStartRefl[i] = math.clamp(road.Reflectance, 0.0, 0.075)
			roadWasSnow[i] = (road.Material == Enum.Material.Snow)
			if preset.snowCoverActive then
				roadTargetCol[i] = SNOW_STREET_COLOR
			elseif orig then
				roadTargetCol[i] = if preset.puddlesActive then Palette.Colors.WetAsphalt else orig.color
			else
				roadTargetCol[i] = road.Color
			end
		else
			roadStartCol[i] = SNOW_STREET_COLOR
			roadTargetCol[i] = SNOW_STREET_COLOR
			roadStartRefl[i] = 0.0
			roadWasSnow[i] = false
		end
	end

	local surfCount = #snowCoverSurfaceParts
	local surfStartCol: { Color3 } = table.create(surfCount)
	local surfTargetCol: { Color3 } = table.create(surfCount)
	local surfStartRefl: { number } = table.create(surfCount)
	local surfTargetRefl: { number } = table.create(surfCount)
	local surfOrigMat: { Enum.Material } = table.create(surfCount)
	local surfWasSnow: { boolean } = table.create(surfCount)
	for i = 1, surfCount do
		local surf = snowCoverSurfaceParts[i]
		local orig = surfaceBackups[surf]
		if surf and surf.Parent then
			surfStartCol[i] = surf.Color
			surfStartRefl[i] = math.clamp(surf.Reflectance, 0.0, 0.075)
			surfWasSnow[i] = (surf.Material == Enum.Material.Snow)
			surfOrigMat[i] = if orig then orig.material else surf.Material
			if preset.snowCoverActive then
				surfTargetCol[i] = SNOW_ACCUM_COLOR
				surfTargetRefl[i] = 0.0
			elseif orig then
				surfTargetCol[i] = orig.color
				surfTargetRefl[i] = math.clamp(
					if preset.puddlesActive then math.min(orig.reflectance + 0.03, 0.075) else orig.reflectance,
					0.0,
					0.075
				)
			else
				surfTargetCol[i] = surf.Color
				surfTargetRefl[i] = surfStartRefl[i]
			end
		else
			surfStartCol[i] = SNOW_ACCUM_COLOR
			surfTargetCol[i] = SNOW_ACCUM_COLOR
			surfStartRefl[i] = 0.0
			surfTargetRefl[i] = 0.0
			surfOrigMat[i] = Enum.Material.Concrete
			surfWasSnow[i] = false
		end
	end

	task.spawn(function()
		local startClock = os.clock()
		local wantSnowCover = preset.snowCoverActive

		for slice = 1, SURFACE_SLICE_COUNT do
			local targetSliceClock = startClock + (dur * slice / SURFACE_SLICE_COUNT)
			local remainingWait = targetSliceClock - os.clock()
			if remainingWait > 0 then
				task.wait(remainingWait)
			end
			if surfacePassGeneration ~= myGen then
				return
			end

			local t = slice / SURFACE_SLICE_COUNT
			local smoothAlpha = if slice == SURFACE_SLICE_COUNT
				then 1.0
				else (0.5 - 0.5 * math.cos(math.pi * t))

			local processedInSlice = 0

			for i = 1, roadCount do
				if surfacePassGeneration ~= myGen then
					return
				end
				local road = roadAsphaltParts[i]
				if road and road.Parent then
					road.Color = roadStartCol[i]:Lerp(roadTargetCol[i], smoothAlpha)
					road.Reflectance = math.clamp(lerpNum(roadStartRefl[i], targetRoadRefl, smoothAlpha), 0.0, 0.075)

					if wantSnowCover then
						-- Keep Asphalt while frosting whiter until >= 0.80 alpha so Snow grain never pops early
						local desiredMat = if (roadWasSnow[i] or smoothAlpha >= 0.80)
							then Enum.Material.Snow
							else Enum.Material.Asphalt
						if road.Material ~= desiredMat then
							road.Material = desiredMat
						end
					else
						-- When melting from snow, switch back to Asphalt early at >= 0.18 while still pale snow-grey
						local desiredMat = if (roadWasSnow[i] and smoothAlpha < 0.18)
							then Enum.Material.Snow
							else Enum.Material.Asphalt
						if road.Material ~= desiredMat then
							road.Material = desiredMat
						end
					end

					processedInSlice += 1
					if processedInSlice % SURFACE_YIELD_BATCH == 0 then
						task.wait()
					end
				end
			end

			for i = 1, surfCount do
				if surfacePassGeneration ~= myGen then
					return
				end
				local surf = snowCoverSurfaceParts[i]
				if surf and surf.Parent then
					surf.Color = surfStartCol[i]:Lerp(surfTargetCol[i], smoothAlpha)
					surf.Reflectance = math.clamp(lerpNum(surfStartRefl[i], surfTargetRefl[i], smoothAlpha), 0.0, 0.075)

					local baseMat = surfOrigMat[i]
					if wantSnowCover then
						local desiredMat = if (surfWasSnow[i] or smoothAlpha >= 0.80)
							then Enum.Material.Snow
							else baseMat
						if surf.Material ~= desiredMat then
							surf.Material = desiredMat
						end
					else
						local desiredMat = if (surfWasSnow[i] and smoothAlpha < 0.18)
							then Enum.Material.Snow
							else baseMat
						if surf.Material ~= desiredMat then
							surf.Material = desiredMat
						end
					end

					processedInSlice += 1
					if processedInSlice % SURFACE_YIELD_BATCH == 0 then
						task.wait()
					end
				end
			end
		end
	end)
end

--------------------------------------------------------------------------------
-- Individual Room Window Bays & District Streetlamps (Anti-Glare)
--------------------------------------------------------------------------------
local windowPanes: { BasePart } = {}
local litState: { [BasePart]: boolean } = {}
local rng = Random.new(os.time())
local windowPassGeneration = 0
local cityReadyForWindows = false

local function isIndividualRoomWindowBay(part: BasePart): boolean
	if part:GetAttribute("IsWindowBay") == false then
		return false
	end
	local owner = part:FindFirstAncestorOfClass("Model")
	if owner then
		local propType = owner:GetAttribute("PropType")
		if propType == "TrafficVehicle"
			or propType == "CityBus"
			or propType == "ParkedVehicle"
			or propType == "ParkedCar"
		then
			return false
		end
	end
	if part:GetAttribute("IsWindowBay") == true then
		return true
	end
	if not Palette.isWindowPart(part) then
		return false
	end
	local s = part.Size
	-- Strictly reject wide horizontal barcode planks (> 13.5 studs wide) and curtain wall sheets!
	local horizSpan = math.max(s.X, s.Z)
	local faceArea = horizSpan * s.Y
	return horizSpan <= 13.5 and faceArea <= 85
end

local function setWindowLit(part: BasePart, lit: boolean, duration: number)
	if not part.Parent then
		return
	end
	litState[part] = lit
	local target: Color3
	local reflect: number
	if lit then
		target = if rng:NextNumber() < 0.72 then WINDOW_LIT_WARM else WINDOW_LIT_COOL
		reflect = 0.14
	else
		target = Palette.Colors.GlassDark
		reflect = 0.20
	end
	part.Material = Enum.Material.Glass
	if duration <= 0.05 then
		part.Color = target
		part.Reflectance = reflect
		return
	end
	TweenService:Create(part, TweenInfo.new(duration, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
		Color = target,
		Reflectance = reflect,
	}):Play()
end

local function softClampColor(c: Color3, maxChannel: number): Color3
	return Color3.new(
		math.min(c.R, maxChannel),
		math.min(c.G, maxChannel),
		math.min(c.B, maxChannel)
	)
end

local function applyDistrictStreetLamps(lightsOn: boolean)
	for _, bulb in ipairs(CollectionService:GetTagged("DistrictLampBulb")) do
		if bulb:IsA("BasePart") and bulb.Parent then
			local lampCol = bulb:GetAttribute("DistrictLampColor")
			local rawColor = if typeof(lampCol) == "Color3" then lampCol else Palette.Colors.WarmLamp
			local activeColor = softClampColor(rawColor, 0.86)
			if lightsOn then
				bulb.Material = Enum.Material.SmoothPlastic
				bulb.Color = activeColor
				bulb.Reflectance = 0.08
				bulb.Transparency = 0.05
			else
				bulb.Material = Enum.Material.Glass
				bulb.Color = Color3.fromRGB(186, 194, 206)
				bulb.Transparency = 0.25
			end
			local pl = bulb:FindFirstChildOfClass("PointLight")
			if pl then
				pl.Color = activeColor
				pl.Brightness = math.min(pl.Brightness, 1.15)
				pl.Enabled = lightsOn
			end
		end
	end
end

local function syncWindowsAndLampsForPreset(preset: WeatherPreset, instant: boolean, duration: number?)
	applyDistrictStreetLamps(preset.streetLightsOn)
	if not cityReadyForWindows or #windowPanes == 0 then
		return
	end

	windowPassGeneration += 1
	local myGen = windowPassGeneration

	local total = #windowPanes
	local order: { number } = table.create(total)
	for i = 1, total do
		order[i] = i
	end
	for i = total, 2, -1 do
		local j = rng:NextInteger(1, i)
		order[i], order[j] = order[j], order[i]
	end

	local toLight = math.floor(total * math.clamp(preset.windowLitFraction, 0, 0.75))
	local dur = if instant then 0.0 else math.max(tonumber(duration) or NATURAL_TRANSITION_DURATION, 1.0)
	local useInstant = instant or dur <= 0.05

	if useInstant then
		for idx = 1, total do
			local pane = windowPanes[order[idx]]
			if pane and pane.Parent then
				local wantLit = idx <= toLight
				setWindowLit(pane, wantLit, 0)
			end
		end
		return
	end

	-- Collect only windows whose lit state is changing so already-lit warm windows don't randomly re-roll color,
	-- and stagger their 1.8s smooth fades gently across `dur * 0.6` as storms roll in or clear out!
	local changingPanes: { BasePart } = {}
	local changingTargets: { boolean } = {}
	for idx = 1, total do
		local pane = windowPanes[order[idx]]
		if pane and pane.Parent then
			local wantLit = idx <= toLight
			if (litState[pane] == true) ~= wantLit then
				table.insert(changingPanes, pane)
				table.insert(changingTargets, wantLit)
			end
		end
	end

	if #changingPanes == 0 then
		return
	end

	task.spawn(function()
		local staggerSpan = dur * 0.6
		local changeCount = #changingPanes
		local staggerSteps = math.clamp(changeCount, 1, 40)
		local perStep = math.max(1, math.ceil(changeCount / staggerSteps))
		local stepWait = staggerSpan / staggerSteps

		for idx = 1, changeCount do
			if windowPassGeneration ~= myGen then
				return
			end
			local pane = changingPanes[idx]
			if pane and pane.Parent then
				setWindowLit(pane, changingTargets[idx], 1.8)
			end
			if idx < changeCount and idx % perStep == 0 and stepWait > 0 then
				task.wait(stepWait)
			end
		end
	end)
end

local function collectWindows(city: Instance)
	windowPanes = {}
	for _, inst in ipairs(city:GetDescendants()) do
		if inst:IsA("BasePart") and isIndividualRoomWindowBay(inst) then
			table.insert(windowPanes, inst)
			litState[inst] = false
		end
	end
end

--------------------------------------------------------------------------------
-- Preset Publishing & Application
--------------------------------------------------------------------------------
local function publishAttributes(preset: WeatherPreset, transitionSec: number)
	-- Publish WeatherTransitionDuration first so client listeners on WeatherName/SnowRate immediately read the new duration
	Workspace:SetAttribute("WeatherTransitionDuration", transitionSec)
	Workspace:SetAttribute("WeatherName", preset.name)
	Workspace:SetAttribute("CurrentWeather", preset.name)
	Workspace:SetAttribute("WeatherState", preset.name)
	Workspace:SetAttribute("WeatherDisplayName", preset.displayName)
	Workspace:SetAttribute("TimeOfDayState", preset.timeOfDayState)
	Workspace:SetAttribute("RoadGripMultiplier", preset.gripMultiplier)
	Workspace:SetAttribute("IsSnowing", preset.isSnowing)
	Workspace:SetAttribute("IsRaining", preset.isRaining)
	Workspace:SetAttribute("SnowRate", preset.snowRate)
	Workspace:SetAttribute("RainRate", preset.rainRate)
	Workspace:SetAttribute("SnowIntensity", preset.snowIntensity)
	Workspace:SetAttribute("RainIntensity", preset.rainIntensity)
	Workspace:SetAttribute("SnowCoverActive", preset.snowCoverActive)
	Workspace:SetAttribute("FrostDustingActive", preset.frostDustingActive)
	Workspace:SetAttribute("PuddlesActive", preset.puddlesActive)
	Workspace:SetAttribute("RainSheen", preset.rainSheen)
	Workspace:SetAttribute("WindX", preset.windX)
	Workspace:SetAttribute("WindZ", preset.windZ)
	Workspace:SetAttribute("SnowFlakeScale", preset.snowFlakeScale)
	Workspace:SetAttribute("WindGust", preset.windGust)
	Workspace:SetAttribute("IsDusk", false)
	Workspace:SetAttribute("HeadlightsRecommended", preset.headlightsRecommended)
	Workspace:SetAttribute("StreetLightsOn", preset.streetLightsOn)
end

local function applyPreset(preset: WeatherPreset, instant: boolean, customDuration: number?, skipLightingInvoke: boolean?)
	cancelCloudFlashTween()
	local dur = if instant then 0 else (customDuration or NATURAL_TRANSITION_DURATION)
	publishAttributes(preset, if dur > 0 then dur else NATURAL_TRANSITION_DURATION)

	if not skipLightingInvoke then
		local clockTime = requestLightingPreset(preset.name, instant, dur)
		if clockTime then
			Workspace:SetAttribute("ClockTime", clockTime)
		else
			-- Bright daytime safety fallback if WoDSetLightingPreset is still booting
			Workspace:SetAttribute("ClockTime", preset.clockTime)
			if instant then
				Lighting.ClockTime = math.clamp(preset.clockTime, 13.5, 15.2)
				Lighting.Brightness = math.clamp(preset.brightness, 1.68, 1.96)
				Lighting.ExposureCompensation = preset.exposureCompensation
				Lighting.Ambient = Color3.new(
					math.max(preset.ambient.R, 118 / 255),
					math.max(preset.ambient.G, 128 / 255),
					math.max(preset.ambient.B, 144 / 255)
				)
				Lighting.OutdoorAmbient = preset.outdoorAmbient
			end
		end
	else
		Workspace:SetAttribute("ClockTime", preset.clockTime)
	end

	applyWeatherSurfacesForPreset(preset, instant, dur)
	syncWindowsAndLampsForPreset(preset, instant, dur)
end

if weatherSyncEvent then
	weatherSyncEvent.Event:Connect(function(presetName: any, instant: any, duration: any, isPlayerChoice: any)
		local idx = resolveWeatherIndex(presetName)
		if not idx then
			return
		end
		currentPresetIndex = idx
		local defaultDur = if isPlayerChoice == true then PLAYER_CHOICE_TRANSITION else NATURAL_TRANSITION_DURATION
		if isPlayerChoice == true then
			manualHoldUntil = os.clock() + MANUAL_HOLD_DURATION
		end
		local resolvedDur = tonumber(duration) or defaultDur
		applyPreset(PRESETS[idx], instant == true, resolvedDur, true)
	end)
end

--------------------------------------------------------------------------------
-- Smooth Distant Cool Cloud-Flash Swells During ColdRainStorm
-- (0.09s rise -> 0.75s Sine.Out decay, strictly Brightness <= 1.90, soft steel-blue)
--------------------------------------------------------------------------------
Lighting:GetAttributeChangedSignal("WoDPresetTransitionEnd"):Connect(function()
	local transEnd = tonumber(Lighting:GetAttribute("WoDPresetTransitionEnd")) or 0
	if os.clock() < transEnd then
		cancelCloudFlashTween()
	end
end)

task.spawn(function()
	while true do
		task.wait(25 + rng:NextNumber() * 15)
		local active = PRESETS[currentPresetIndex]
		local transEnd = tonumber(Lighting:GetAttribute("WoDPresetTransitionEnd")) or 0
		if active and active.puddlesActive and os.clock() >= (transEnd + 0.25) then
			cancelCloudFlashTween()
			local myFlashGen = cloudFlashGeneration
			local baseBright = math.clamp(Lighting.Brightness, 1.68, 1.92)
			local baseAmbient = Color3.new(
				math.max(Lighting.Ambient.R, 118 / 255),
				math.max(Lighting.Ambient.G, 128 / 255),
				math.max(Lighting.Ambient.B, 144 / 255)
			)
			local baseOutdoor = Color3.new(
				math.max(Lighting.OutdoorAmbient.R, 146 / 255),
				math.max(Lighting.OutdoorAmbient.G, 158 / 255),
				math.max(Lighting.OutdoorAmbient.B, 174 / 255)
			)
			local peakBright = math.clamp(baseBright + 0.20, 1.76, 1.96)
			local flashOutdoor = Color3.fromRGB(182, 194, 212)

			local riseTw = TweenService:Create(
				Lighting,
				TweenInfo.new(0.09, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
				{
					Brightness = peakBright,
					OutdoorAmbient = flashOutdoor,
				}
			)
			activeCloudFlashTween = riseTw
			riseTw:Play()
			task.wait(0.09)

			if cloudFlashGeneration ~= myFlashGen or PRESETS[currentPresetIndex] ~= active then
				continue
			end
			pcall(function()
				riseTw:Destroy()
			end)

			local decayTw = TweenService:Create(
				Lighting,
				TweenInfo.new(0.75, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
				{
					Brightness = baseBright,
					Ambient = baseAmbient,
					OutdoorAmbient = baseOutdoor,
				}
			)
			activeCloudFlashTween = decayTw
			decayTw:Play()
			task.wait(0.76)

			if cloudFlashGeneration == myFlashGen and activeCloudFlashTween == decayTw then
				activeCloudFlashTween = nil
				pcall(function()
					decayTw:Destroy()
				end)
			end
		end
	end
end)

--------------------------------------------------------------------------------
-- City Hook-Up
--------------------------------------------------------------------------------
task.spawn(function()
	local city = Workspace:FindFirstChild("LeoCity") or Workspace:WaitForChild("LeoCity", 60)
	if not city then
		warn("[WeatherTimeService] LeoCity not found within 60 s; weather surface & window passes skipped.")
		return
	end

	local roads = city:FindFirstChild("Roads") or city:WaitForChild("Roads", 30)
	if roads then
		roadsFolderRef = roads
	end

	local deadline = os.clock() + 30
	while Workspace:GetAttribute("LeoCityReady") ~= true and os.clock() < deadline do
		task.wait(0.2)
	end
	task.wait(0.4)

	collectCityWeatherSurfaces(city)
	collectWindows(city)
	cityReadyForWindows = true

	print(string.format(
		"[WeatherTimeService] Indexed %d roads, %d snow surfaces, %d tire tracks, %d frost curbs, %d storm puddles, %d room window bays.",
		#roadAsphaltParts,
		#snowCoverSurfaceParts,
		#tireTrackParts,
		#frostOverlayParts,
		#stormPuddleParts,
		#windowPanes
	))

	applyWeatherSurfacesForPreset(PRESETS[currentPresetIndex], true, 0)
	syncWindowsAndLampsForPreset(PRESETS[currentPresetIndex], true, 0)

	-- Gentle ambient office window toggling (1.8s smooth fade)
	task.spawn(function()
		while true do
			task.wait(18 + rng:NextNumber() * 7)
			if #windowPanes > 0 then
				for _ = 1, rng:NextInteger(1, 3) do
					local pane = windowPanes[rng:NextInteger(1, #windowPanes)]
					if pane and pane.Parent then
						setWindowLit(pane, not (litState[pane] == true), 1.8)
					end
				end
			end
		end
	end)
end)

--------------------------------------------------------------------------------
-- Boot + Dynamic 185s Cold-Weather Cycle (38s Ultra-Gradual Crossfades)
--------------------------------------------------------------------------------
applyPreset(PRESETS[1], true, 0, false)

task.spawn(function()
	while true do
		local dwell = PRESETS[currentPresetIndex].dwellSeconds
		task.wait(dwell)
		if os.clock() < manualHoldUntil then
			continue
		end
		currentPresetIndex = (currentPresetIndex % #PRESETS) + 1
		applyPreset(PRESETS[currentPresetIndex], false, NATURAL_TRANSITION_DURATION, false)
	end
end)

print("[WeatherTimeService] Cold Nordic overcast weather director active (38s organic crossfades: OvercastCold -> SnowFlurry -> HeavySnowCover -> ColdRainStorm).")

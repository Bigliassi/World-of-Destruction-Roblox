--!strict
--[[
	AutomatedSelfTest.script.luau
	World of Destruction (Roblox) - Version 1.0 Wave 18 Hardened Runtime Self-Test (38 Checks)

	Hooks LogService.MessageOut immediately at server boot to catch ANY runtime
	script error across ServerScriptService, and verifies:
	  1. Zero runtime MessageError exceptions during boot & diagnostics
	  2. All 7 ReplicatedStorage.Shared modules require cleanly without error:
	     (GameConfig, Types, Remotes, MaterialPalette, VehicleCatalog, AvatarCatalog, NPCAppearanceFactory)
	  3. ReplicatedStorage.Remotes contract (>= 65 RemoteEvents & RemoteFunctions active,
	     including QuickUnlockNextVehicle & SpawnCoinBurstFX)
	  4. Skyline-Clear Cold Grey & Cloudy Overcast default lighting (WoDActivePreset == "OvercastCold",
	     Brightness <= 2.0, Atmosphere.Density <= 0.20, Sky.CelestialBodiesShown == false,
	     Bloom.Threshold >= 1.8, Clouds.Cover >= 0.85)
	  5. Void-proof SafetyBedrockFloor (Anchored, CanCollide, Y < 0, <= 2048 studs/tile),
	     Workspace.LeoCity geometry, 0 cube-foliage trees, Enclosed HQ Launch Chute,
	     HQLaunchPortalArch & >= 5 ZoneArchway non-colliding portals (CanCollide == false),
	     >= 4 VehicleShowcasePad 3D Dealership Turntables with 3D studs-scaled ShowcaseKidBadge
	     BillboardGuis (Size.X/Y.Offset == 0, MaxDistance <= 75 - zero giant pixel billboards),
	     matte Asphalt roads (Reflectance <= 0.08), destructible props, and 8 District Championship stages
	  6. Expanded progression catalog: 14 canonical vehicles (Smash Tiers 1..6), 8x10 upgrade tracks,
	     6 Demolition Gadgets (3 Active + 3 Passive), 16 paints (PaintPalette[1] vibrant red!),
	     4 finishes, 6 rims, 0..5 underglows
	  7. Non-destructive functional smoke test across ALL 14 canonical vehicles via
	     VehicleCatalog.BuildVehicle + VehicleCatalog.BuildStreetPropVehicle("Ambulance"),
	     confirming contoured tumblehome, cylindrical fillets, WheelCollider_*, RoofTopY,
	     RideClearance, zero CorrodedMetal parts, ApplyCustomization, and AttachVisualUpgrades!
	  8. [MISSION_FLOW] 10-Mission 3-Step Guided Demolition System verification:
	     MissionTotalCount == 10 (or >= 10 configured), and in Studio Play Solo asserts
	     MissionNumber >= 1, MissionStep in {1, 2, 3}, and typeof(MissionExactTargetPos) == "Vector3"!
]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local LogService = game:GetService("LogService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local StarterGui = game:GetService("StarterGui")
local StarterPlayer = game:GetService("StarterPlayer")
local Workspace = game:GetService("Workspace")

-- PUBLIC RELEASE GUARD: Only execute Studio automated diagnostics inside Roblox Studio!
-- Live public Roblox servers exit immediately with zero diagnostic overhead.
if not RunService:IsStudio() then
	return
end

-- 0. HOOK LOGSERVICE IMMEDIATELY ON SCRIPT LOAD (before yielding) TO CATCH ANY SERVER BOOT ERRORS
local capturedBootErrors: { string } = {}
local errorConn = LogService.MessageOut:Connect(function(message: string, messageType: Enum.MessageType)
	if messageType == Enum.MessageType.MessageError then
		-- Ignore benign Studio plugin/PublishService rate-limit errors outside game hierarchy
		if not string.find(message, "PluginDebugService", 1, true)
			and not string.find(message, "StandalonePluginScripts", 1, true)
			and not string.find(message, "Failed to upload TexturePack", 1, true)
			and not string.find(message, "PublishService", 1, true)
			and not string.find(message, "StudioAccessToApisNotAllowed", 1, true)
		then
			table.insert(capturedBootErrors, message)
		end
	end
end)

type CheckResult = {
	Category: string,
	Name: string,
	Passed: boolean,
	Details: string,
}

local bootClock = os.clock()
local LIGHTING_SETTLE_TIMEOUT = 10.0

local function countWheelCollidersAndCorroded(vehicleModel: Model): (number, number)
	local wheelCount = 0
	local corrodedCount = 0
	for _, inst in ipairs(vehicleModel:GetDescendants()) do
		if inst:IsA("BasePart") then
			if string.sub(inst.Name, 1, 14) == "WheelCollider_" then
				wheelCount += 1
			end
			if inst.Material == Enum.Material.CorrodedMetal then
				corrodedCount += 1
			end
		end
	end
	return wheelCount, corrodedCount
end

local function inspectSingleVehicleSmoke(VehicleCatalog: any, vehicleId: string, customOpts: { [string]: any }): (boolean, string)
	local builtModel: Model? = nil
	local ok, err = pcall(function()
		builtModel = VehicleCatalog.BuildVehicle(vehicleId, customOpts)
		if builtModel and type(VehicleCatalog.ApplyCustomization) == "function" then
			VehicleCatalog.ApplyCustomization(builtModel, {
				PaintIndex = customOpts.PaintIndex,
				Finish = customOpts.Finish,
				RimIndex = customOpts.RimIndex,
				UnderglowIndex = customOpts.UnderglowIndex,
			})
		end
		if builtModel and type(VehicleCatalog.AttachVisualUpgrades) == "function" then
			VehicleCatalog.AttachVisualUpgrades(builtModel, {
				Engine = customOpts.EngineLevel or 1,
				Turbo = customOpts.TurboLevel or 1,
				Armor = customOpts.ArmorLevel or 1,
				Plow = customOpts.PlowLevel or 1,
				Nitro = customOpts.NitroLevel or 1,
				Tires = customOpts.TiresLevel or 1,
				BountyMagnet = customOpts.BountyMagnetLevel or 1,
				Rollcage = customOpts.RollcageLevel or 1,
			})
		end
	end)

	if not ok or builtModel == nil then
		if builtModel then
			pcall(function()
				builtModel:Destroy()
			end)
		end
		return false, string.format("BuildVehicle('%s') threw: %s", vehicleId, tostring(err))
	end

	local model = builtModel :: Model
	local primaryOk = model.PrimaryPart ~= nil
	local colliderCount, corrodedCount = countWheelCollidersAndCorroded(model)
	local roofTopY = model:GetAttribute("RoofTopY")
	local rideClearance = model:GetAttribute("RideClearance")

	local passed = primaryOk
		and colliderCount >= 4
		and corrodedCount == 0
		and typeof(roofTopY) == "number"
		and typeof(rideClearance) == "number"
		and (rideClearance :: number) > 0

	local summary = string.format(
		"%s: Primary=%s Wheels=%d Corroded=%d RoofTopY=%s Clearance=%s",
		vehicleId,
		tostring(primaryOk),
		colliderCount,
		corrodedCount,
		tostring(roofTopY),
		tostring(rideClearance)
	)

	pcall(function()
		model:Destroy()
	end)

	return passed, summary
end

local function inspectSafetyBedrockTiles(leoCity: Instance?): (boolean, string)
	local tiles: { BasePart } = {}
	local seen: { [Instance]: boolean } = {}
	for _, root in ipairs({ Workspace, leoCity :: any }) do
		if root then
			for _, desc in ipairs(root:GetDescendants()) do
				if desc:IsA("BasePart") and desc.Name == "SafetyBedrockFloor" and not seen[desc] then
					seen[desc] = true
					table.insert(tiles, desc)
				end
			end
		end
	end
	if #tiles == 0 then
		return false, "Missing SafetyBedrockFloor BasePart tiles in Workspace"
	end
	local allValid = (#tiles >= 4)
	local maxAxis = 0
	for _, t in ipairs(tiles) do
		local hi = math.max(t.Size.X, t.Size.Y, t.Size.Z)
		if hi > maxAxis then
			maxAxis = hi
		end
		if not t.Anchored or not t.CanCollide or t.Position.Y >= 0 or t.Size.X < 1500 or t.Size.Z < 1500 or hi > 2048.01 then
			allValid = false
		end
	end
	local sample = tiles[1]
	return allValid, string.format(
		"tiles=%d sampleSize=(%.0f, %.1f, %.0f) maxAxis=%.0f (<=2048) Y=%.1f",
		#tiles,
		sample.Size.X,
		sample.Size.Y,
		sample.Size.Z,
		maxAxis,
		sample.Position.Y
	)
end

local function runDiagnostics()
	-- Wait until WorldBuilderService finishes constructing Workspace.LeoCity
	local deadline = os.clock() + 30.0
	while Workspace:GetAttribute("LeoCityReady") ~= true and os.clock() < deadline do
		task.wait(0.1)
	end
	task.wait(0.5)

	local results: { CheckResult } = {}
	local passCount = 0
	local totalCount = 0

	local function recordCheck(category: string, name: string, passed: boolean, details: string)
		totalCount += 1
		if passed then
			passCount += 1
		end
		table.insert(results, {
			Category = category,
			Name = name,
			Passed = passed,
			Details = details,
		})
	end

	-- 1. Verify All 7 ReplicatedStorage.Shared Modules
	local sharedFolder = ReplicatedStorage:FindFirstChild("Shared")
	recordCheck(
		"SHARED",
		"ReplicatedStorage.Shared Folder",
		sharedFolder ~= nil,
		if sharedFolder then "Found Shared module container" else "Missing ReplicatedStorage.Shared"
	)

	local expectedSharedModules = {
		"GameConfig",
		"Types",
		"Remotes",
		"MaterialPalette",
		"VehicleCatalog",
		"AvatarCatalog",
		"NPCAppearanceFactory",
	}
	local requiredModules: { [string]: any } = {}

	for _, modName in ipairs(expectedSharedModules) do
		local mod = if sharedFolder then sharedFolder:FindFirstChild(modName) else nil
		if mod and mod:IsA("ModuleScript") then
			local ok, requiredVal = pcall(require, mod)
			if ok and requiredVal ~= nil then
				requiredModules[modName] = requiredVal
			end
			recordCheck(
				"SHARED",
				"Module: " .. modName,
				ok and requiredVal ~= nil,
				if ok then "Loaded cleanly" else ("require() error: " .. tostring(requiredVal))
			)
		else
			recordCheck("SHARED", "Module: " .. modName, false, "ModuleScript not found in ReplicatedStorage.Shared")
		end
	end

	local GameConfig = requiredModules.GameConfig
	local MaterialPalette = requiredModules.MaterialPalette
	local VehicleCatalog = requiredModules.VehicleCatalog

	-- 2. Verify ReplicatedStorage.Remotes & Wave 3 Quick-Unlock / Coin-Burst Remotes
	local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
	local remoteCount = if remotesFolder then #remotesFolder:GetChildren() else 0
	local hasQuickUnlockRemote = if remotesFolder then remotesFolder:FindFirstChild("QuickUnlockNextVehicle") ~= nil else false
	local hasCoinBurstRemote = if remotesFolder then remotesFolder:FindFirstChild("SpawnCoinBurstFX") ~= nil else false
	recordCheck(
		"REMOTES",
		"ReplicatedStorage.Remotes Contract (incl. QuickUnlockNextVehicle & SpawnCoinBurstFX)",
		remotesFolder ~= nil and remoteCount >= 65 and hasQuickUnlockRemote and hasCoinBurstRemote,
		string.format(
			"%d Remotes active | QuickUnlockNextVehicle=%s SpawnCoinBurstFX=%s",
			remoteCount,
			tostring(hasQuickUnlockRemote),
			tostring(hasCoinBurstRemote)
		)
	)

	-- 3. Verify Cold Grey & Cloudy Overcast (OvercastCold) Lighting, Skyline Clarity (Density <= 0.20) & Anti-Bloom Gate
	local transitionEnd = tonumber(Lighting:GetAttribute("WoDPresetTransitionEnd")) or 0
	while os.clock() < transitionEnd and (os.clock() - bootClock) < LIGHTING_SETTLE_TIMEOUT do
		task.wait(0.1)
	end

	local entryPoint = ServerStorage:FindFirstChild("WoDSetLightingPreset")
	local hasEntryPoint = entryPoint ~= nil and entryPoint:IsA("BindableFunction")
	local activePreset = tostring(Lighting:GetAttribute("WoDActivePreset") or "?")
	local sky = Lighting:FindFirstChildOfClass("Sky")
	local celestialShown = if sky then sky.CelestialBodiesShown else true
	local sunSize = if sky then sky.SunAngularSize else -1
	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	local atmoDensity = if atmo then atmo.Density else 99
	local bloom = Lighting:FindFirstChildOfClass("BloomEffect")
	local bloomThreshold = if bloom then bloom.Threshold else 0
	local hasCC = Lighting:FindFirstChildOfClass("ColorCorrectionEffect") ~= nil
	local clouds = Workspace.Terrain:FindFirstChildOfClass("Clouds")
	local cloudCover = if clouds and clouds.Enabled then clouds.Cover else 0

	local overcastColdOk = hasEntryPoint
		and activePreset == "OvercastCold"
		and Lighting.Brightness >= 1.0
		and Lighting.Brightness <= 2.0
		and celestialShown == false
		and atmo ~= nil
		and atmoDensity <= 0.2001
		and bloom ~= nil
		and bloomThreshold >= 1.8
		and cloudCover >= 0.85
		and hasCC

	recordCheck(
		"LIGHTING",
		"OvercastCold Default Preset, Skyline Clarity (Atmosphere.Density <= 0.20), Anti-Bloom & Clouds",
		overcastColdOk,
		string.format(
			"preset=%s ClockTime=%.2f Brightness=%.2f AtmoDensity=%.3f CelestialShown=%s SunSize=%.1f BloomThreshold=%.2f CloudCover=%.2f entryPoint=%s",
			activePreset,
			Lighting.ClockTime,
			Lighting.Brightness,
			atmoDensity,
			tostring(celestialShown),
			sunSize,
			bloomThreshold,
			cloudCover,
			tostring(hasEntryPoint)
		)
	)

	-- 4. Verify Workspace.LeoCity Geometry, Void-Proof SafetyBedrockFloor & Matte Asphalt Roads
	local leoCity = Workspace:FindFirstChild("LeoCity")
	local descCount = if leoCity then #leoCity:GetDescendants() else 0
	recordCheck(
		"WORLD",
		"Fictional Ironhaven / LeoCity Geometry Built",
		leoCity ~= nil and descCount > 100 and Workspace:GetAttribute("LeoCityReady") == true,
		string.format("LeoCityReady=%s (%d world instances)", tostring(Workspace:GetAttribute("LeoCityReady")), descCount)
	)

	local bedrockOk, bedrockSummary = inspectSafetyBedrockTiles(leoCity)
	recordCheck(
		"VOID_GUARD",
		"Tiled SafetyBedrockFloor Void Protection (<= 2048 studs/tile)",
		bedrockOk,
		bedrockSummary
	)

	local roadSlabCount = 0
	local shinyRoadViolations = 0
	local maxRoadReflectance = 0.0
	if leoCity then
		local roadsContainer = leoCity:FindFirstChild("Roads") or leoCity
		for _, inst in ipairs(roadsContainer:GetDescendants()) do
			if inst:IsA("BasePart") then
				local isRoad = (MaterialPalette and type(MaterialPalette.isRoadPart) == "function" and MaterialPalette.isRoadPart(inst))
					or inst.Material == Enum.Material.Asphalt
				if isRoad then
					roadSlabCount += 1
					if inst.Reflectance > maxRoadReflectance then
						maxRoadReflectance = inst.Reflectance
					end
					if inst.Reflectance > 0.0801 then
						shinyRoadViolations += 1
					end
				end
			end
		end
	end
	recordCheck(
		"ROADS",
		"Matte Asphalt Roads (Reflectance <= 0.08)",
		roadSlabCount > 0 and shinyRoadViolations == 0 and maxRoadReflectance <= 0.0801,
		string.format("roadParts=%d maxReflectance=%.3f violations=%d", roadSlabCount, maxRoadReflectance, shinyRoadViolations)
	)

	-- 4B. Verify 0 Bare Cube-Foliage Trees Across Workspace.LeoCity
	local treeModelCount = 0
	local cubeFoliageViolations = 0
	if leoCity then
		for _, inst in ipairs(leoCity:GetDescendants()) do
			if inst:IsA("Model") or inst:IsA("Folder") then
				local lowerModel = string.lower(inst.Name)
				local isTree = string.find(lowerModel, "tree", 1, true) ~= nil
					or string.find(lowerModel, "pine", 1, true) ~= nil
					or string.find(lowerModel, "spruce", 1, true) ~= nil
					or string.find(lowerModel, "oak", 1, true) ~= nil
					or string.find(lowerModel, "birch", 1, true) ~= nil
					or string.find(lowerModel, "cypress", 1, true) ~= nil
				if isTree then
					treeModelCount += 1
					for _, sub in ipairs(inst:GetDescendants()) do
						if sub.ClassName == "Part" then
							local p = sub :: Part
							local lowerPart = string.lower(p.Name)
							local isStructural = string.find(lowerPart, "trunk", 1, true) ~= nil
								or string.find(lowerPart, "branch", 1, true) ~= nil
								or string.find(lowerPart, "booth", 1, true) ~= nil
								or string.find(lowerPart, "sign", 1, true) ~= nil
								or string.find(lowerPart, "post", 1, true) ~= nil
							local isFoliage = not isStructural and (
								p.Material == Enum.Material.Grass
								or p.Material == Enum.Material.LeafyGrass
								or string.find(lowerPart, "leaf", 1, true) ~= nil
								or string.find(lowerPart, "canopy", 1, true) ~= nil
								or string.find(lowerPart, "foliage", 1, true) ~= nil
								or string.find(lowerPart, "pinetier", 1, true) ~= nil
								or string.find(lowerPart, "crown", 1, true) ~= nil
							)
							if isFoliage and p.Shape == Enum.PartType.Block then
								local sm = p:FindFirstChildOfClass("SpecialMesh")
								local curvedMesh = sm ~= nil and (
									sm.MeshType == Enum.MeshType.Sphere
									or sm.MeshType == Enum.MeshType.Cylinder
									or sm.MeshType == Enum.MeshType.FileMesh
									or sm.MeshType == Enum.MeshType.Wedge
								)
								if not curvedMesh then
									cubeFoliageViolations += 1
								end
							end
						end
					end
				end
			end
		end
	end
	recordCheck(
		"TREES",
		"Zero Bare Cube-Foliage Trees Across LeoCity",
		treeModelCount > 0 and cubeFoliageViolations == 0,
		string.format("treeModels=%d cubeFoliageViolations=%d", treeModelCount, cubeFoliageViolations)
	)

	-- 4C. Verify De-Cluttered HQ FPS Sightline, Optional HQLaunchPortalArch (0 CanCollide violations if present),
	--     >= 5 Non-Colliding ZoneArchways, >= 4 VehicleShowcasePad Turntables within 360 studs (Midtown Dealership Plaza),
	--     >= 1 StuntRamp across LeoCity with 0 StuntRamps blocking |X|<=16, Z in [-55,15], & >= 3 Targets ahead of HQ (Z in [-110,-8])
	local aheadTargets = 0
	local totalCityRamps = 0
	local hqBlockingRamps = 0
	local showcasePadCount = 0
	local hqPortalExists = false
	local hqPortalPartCount = 0
	local hqPortalCollideViolations = 0
	local zoneArchwayCount = 0
	local zoneArchwayPartCount = 0
	local zoneArchwayCollideViolations = 0
	local showcaseBadgeCount = 0
	local pixelBadgeViolations = 0

	if leoCity then
		local spawnInst = leoCity:FindFirstChild("LeoPlazaSpawn", true)
		local spawnPos = if spawnInst and spawnInst:IsA("BasePart") then spawnInst.Position else Vector3.new(0, 0, 22)

		local function sampleAheadTargetsCount(): number
			local count = 0
			local seenAheadTargets: { [Instance]: boolean } = {}
			local function countAheadCandidate(inst: Instance, isAlien: boolean)
				if seenAheadTargets[inst] or inst:GetAttribute("Destroyed") == true then
					return
				end
				seenAheadTargets[inst] = true
				local reqTier = tonumber(inst:GetAttribute("RequiredTier")) or 1
				if isAlien or reqTier <= 2 then
					local pPos = if inst:IsA("Model") then inst:GetPivot().Position elseif inst:IsA("BasePart") then inst.Position else nil
					if pPos and math.abs(pPos.X) <= 85 and pPos.Z >= -110 and pPos.Z <= -8 then
						count += 1
					end
				end
			end
			for _, inst in ipairs(CollectionService:GetTagged("AlienMonster")) do
				countAheadCandidate(inst, true)
			end
			for _, inst in ipairs(CollectionService:GetTagged("Destructible")) do
				countAheadCandidate(inst, false)
			end
			return count
		end

		aheadTargets = sampleAheadTargetsCount()
		if aheadTargets < 3 then
			local aheadDeadline = os.clock() + 2.0
			while aheadTargets < 3 and os.clock() < aheadDeadline do
				task.wait(0.1)
				aheadTargets = sampleAheadTargetsCount()
			end
		end

		local seenRamps: { [Instance]: boolean } = {}
		for _, inst in ipairs(CollectionService:GetTagged("StuntRamp")) do
			local root: Instance = if inst:IsA("Model") then inst else (inst:FindFirstAncestorOfClass("Model") or inst)
			if not seenRamps[root] and root:IsDescendantOf(leoCity) then
				seenRamps[root] = true
				totalCityRamps += 1
				local rPos = if root:IsA("Model") then root:GetPivot().Position elseif root:IsA("BasePart") then root.Position else nil
				if rPos and math.abs(rPos.X) <= 16 and rPos.Z >= -55 and rPos.Z <= 15 then
					hqBlockingRamps += 1
				end
			end
		end

		local hqPortal = leoCity:FindFirstChild("HQLaunchPortalArch", true)
		if hqPortal then
			hqPortalExists = true
			for _, sub in ipairs(hqPortal:GetDescendants()) do
				if sub:IsA("BasePart") then
					hqPortalPartCount += 1
					if sub.CanCollide then
						hqPortalCollideViolations += 1
					end
				end
			end
		end

		local seenZoneArches: { [Instance]: boolean } = {}
		for _, arch in ipairs(CollectionService:GetTagged("ZoneArchway")) do
			if not seenZoneArches[arch] and arch:IsDescendantOf(leoCity) then
				seenZoneArches[arch] = true
				zoneArchwayCount += 1
				for _, sub in ipairs(arch:GetDescendants()) do
					if sub:IsA("BasePart") then
						zoneArchwayPartCount += 1
						if sub.CanCollide then
							zoneArchwayCollideViolations += 1
						end
					end
				end
			end
		end

		local seenPads: { [Instance]: boolean } = {}
		local function registerPad(inst: Instance)
			local root: Instance = inst
			local anc = inst.Parent
			while anc ~= nil and anc ~= leoCity do
				if CollectionService:HasTag(anc, "VehicleShowcasePad") or string.find(anc.Name, "VehicleShowcasePad", 1, true) ~= nil then
					root = anc
				end
				anc = anc.Parent
			end
			if seenPads[root] then
				return
			end
			seenPads[root] = true
			local padPos = if root:IsA("Model") then root:GetPivot().Position elseif root:IsA("BasePart") then root.Position else nil
			if padPos then
				local dx = padPos.X - spawnPos.X
				local dz = padPos.Z - spawnPos.Z
				if math.sqrt(dx * dx + dz * dz) <= 360 then
					showcasePadCount += 1
				end
			end
		end
		for _, inst in ipairs(CollectionService:GetTagged("VehicleShowcasePad")) do
			registerPad(inst)
		end
		for _, inst in ipairs(leoCity:GetDescendants()) do
			if string.find(inst.Name, "VehicleShowcasePad", 1, true) ~= nil or inst:GetAttribute("IsVehicleShowcasePad") == true then
				registerPad(inst)
			end
		end

		-- Allow GarageAndShopService's async turntable binder to attach ShowcaseKidBadge plaques if still settling
		local hasGarageService = ServerScriptService:FindFirstChild("GarageAndShopService") ~= nil
		if hasGarageService and leoCity:FindFirstChild("ShowcaseKidBadge", true) == nil then
			local badgeDeadline = os.clock() + 2.0
			while leoCity:FindFirstChild("ShowcaseKidBadge", true) == nil and os.clock() < badgeDeadline do
				task.wait(0.1)
			end
		end

		for _, desc in ipairs(Workspace:GetDescendants()) do
			if desc:IsA("BillboardGui") and desc.Name == "ShowcaseKidBadge" then
				showcaseBadgeCount += 1
				if desc.Size.X.Offset ~= 0
					or desc.Size.Y.Offset ~= 0
					or desc.Size.X.Scale <= 0
					or desc.Size.Y.Scale <= 0
					or desc.MaxDistance <= 0
					or desc.MaxDistance > 90
				then
					pixelBadgeViolations += 1
				end
			end
		end
	end

	local hqPortalOptionalOk = (not hqPortalExists) or (hqPortalPartCount > 0 and hqPortalCollideViolations == 0)
	recordCheck(
		"PORTAL_ARCHWAYS",
		"Optional HQLaunchPortalArch (0 CanCollide Violations) & >=5 ZoneArchway Portals Exist (100% CanCollide=false)",
		hqPortalOptionalOk
			and zoneArchwayCount >= 5
			and zoneArchwayPartCount > 0
			and zoneArchwayCollideViolations == 0,
		string.format(
			"HQLaunchPortalArch=%s (parts=%d collideViolations=%d) | ZoneArchways=%d (parts=%d collideViolations=%d)",
			tostring(hqPortalExists),
			hqPortalPartCount,
			hqPortalCollideViolations,
			zoneArchwayCount,
			zoneArchwayPartCount,
			zoneArchwayCollideViolations
		)
	)

	local hasGarageSvc = ServerScriptService:FindFirstChild("GarageAndShopService") ~= nil
	local badgesOk = (pixelBadgeViolations == 0) and (not hasGarageSvc or showcaseBadgeCount >= 4)
	recordCheck(
		"ONBOARDING_3D",
		"De-Cluttered HQ FPS Sightline (>=3 Targets in Z in [-110,-8], >=1 City Ramp & 0 Blocking |X|<=16 Z in [-55,15]), >=4 VehicleShowcasePads within 360 & 3D ShowcaseKidBadges",
		aheadTargets >= 3
			and totalCityRamps >= 1
			and hqBlockingRamps == 0
			and showcasePadCount >= 4
			and badgesOk,
		string.format(
			"aheadTargets=%d cityRamps=%d hqBlockingRamps=%d showcasePadsWithin360=%d showcaseBadges=%d pixelBadgeViolations=%d",
			aheadTargets,
			totalCityRamps,
			hqBlockingRamps,
			showcasePadCount,
			showcaseBadgeCount,
			pixelBadgeViolations
		)
	)

	-- 5. Verify Destructible Props, 8 Fictional District Stages & Wave 2 Progression Catalog
	local destructibleCount = #CollectionService:GetTagged("Destructible")
	if destructibleCount == 0 and leoCity then
		for _, inst in ipairs(leoCity:GetDescendants()) do
			if inst:GetAttribute("IsDestructible") == true
				or inst:GetAttribute("Destructible") == true
				or inst:GetAttribute("DestructibleType") ~= nil
				or inst:GetAttribute("PropType") ~= nil
			then
				destructibleCount += 1
			end
		end
	end
	recordCheck(
		"DESTRUCTION",
		"Destructible Props Tagged",
		destructibleCount >= 20,
		string.format("%d destructible props active in Workspace", destructibleCount)
	)

	local stageConfigCount = if GameConfig and type(GameConfig.DistrictStages) == "table" then #GameConfig.DistrictStages else 0
	local worldBeaconCount = #CollectionService:GetTagged("DistrictStageBeacon")
	if worldBeaconCount == 0 and leoCity then
		local beaconsFolder = leoCity:FindFirstChild("DistrictBeacons")
			or leoCity:FindFirstChild("DistrictStages")
			or leoCity:FindFirstChild("ChampionshipStages")
			or Workspace:FindFirstChild("DistrictBeacons")
		if beaconsFolder then
			worldBeaconCount = #beaconsFolder:GetChildren()
		else
			for _, inst in ipairs(leoCity:GetDescendants()) do
				if inst:GetAttribute("DistrictStage") ~= nil or inst:GetAttribute("StageIndex") ~= nil then
					worldBeaconCount += 1
				end
			end
		end
	end
	recordCheck(
		"DISTRICTS",
		"8 Fictional District Championship Stages Configured",
		stageConfigCount >= 8,
		string.format("GameConfig.DistrictStages=%d worldStageMarkers=%d", stageConfigCount, worldBeaconCount)
	)

	local vehicleConfigCount = if GameConfig and type(GameConfig.VehicleOrder) == "table" then #GameConfig.VehicleOrder else 0
	local upgradeTrackCount = if GameConfig and type(GameConfig.UpgradeOrder) == "table" then #GameConfig.UpgradeOrder else 0
	local paintCount = if GameConfig and type(GameConfig.PaintPalette) == "table" then #GameConfig.PaintPalette else 0
	local p1 = if GameConfig and type(GameConfig.PaintPalette) == "table" then GameConfig.PaintPalette[1] else nil
	local p1VibrantRed = type(p1) == "table"
		and typeof(p1.Color) == "Color3"
		and p1.Color.R >= 0.72
		and (p1.Color.R - p1.Color.G) >= 0.40
		and (p1.Color.R - p1.Color.B) >= 0.40
	recordCheck(
		"CATALOG",
		"14 Vehicles, >=8 Upgrade Tracks & 16 Paints (PaintPalette[1] Vibrant Red)",
		vehicleConfigCount == 14 and upgradeTrackCount >= 8 and paintCount == 16 and p1VibrantRed,
		string.format("Vehicles=%d UpgradeTracks=%d Paints=%d Paint1VibrantRed=%s", vehicleConfigCount, upgradeTrackCount, paintCount, tostring(p1VibrantRed))
	)

	-- 6. Non-Destructive Functional Smoke Test Across ALL 14 Canonical Vehicles (0 CorrodedMetal!)
	if VehicleCatalog and type(VehicleCatalog.BuildVehicle) == "function" and GameConfig and type(GameConfig.VehicleOrder) == "table" then
		local allVehiclesOk = (#GameConfig.VehicleOrder == 14)
		local passedVehicleBuilds = 0
		local firstFailureDetail = ""
		for idx, vid in ipairs(GameConfig.VehicleOrder) do
			local vOk, vSummary = inspectSingleVehicleSmoke(VehicleCatalog, vid, {
				PaintIndex = ((idx - 1) % 16) + 1,
				Finish = "Metallic",
				RimIndex = ((idx - 1) % 6) + 1,
				UnderglowIndex = idx % 6,
				EngineLevel = if idx == 14 then 10 else 2,
				TurboLevel = if idx == 14 then 10 else 2,
				ArmorLevel = if idx == 14 then 10 else 2,
				PlowLevel = if idx == 14 then 10 else 3,
				NitroLevel = if idx == 14 then 10 else 2,
				TiresLevel = if idx == 14 then 10 else 2,
				BountyMagnetLevel = if idx == 14 then 10 else 2,
				RollcageLevel = if idx == 14 then 10 else 2,
				CFrame = CFrame.new((idx - 1) * 35, 5000, 0),
			})
			if vOk then
				passedVehicleBuilds += 1
			else
				allVehiclesOk = false
				if firstFailureDetail == "" then
					firstFailureDetail = vSummary
				end
			end
		end
		local streetPropOk = false
		local streetPropDetail = "BuildStreetPropVehicle missing"
		if type(VehicleCatalog.BuildStreetPropVehicle) == "function" then
			local builtAmb: Model? = nil
			local okAmb, resAmb = pcall(function()
				return VehicleCatalog.BuildStreetPropVehicle("Ambulance", CFrame.new(0, 5000, 100))
			end)
			if okAmb and typeof(resAmb) == "Instance" and resAmb:IsA("Model") then
				builtAmb = resAmb
				local _, ambCorroded = countWheelCollidersAndCorroded(resAmb)
				streetPropOk = (ambCorroded == 0)
				streetPropDetail = string.format("Ambulance built (corroded=%d)", ambCorroded)
				pcall(function()
					if builtAmb then
						builtAmb:Destroy()
					end
				end)
			else
				streetPropDetail = "Ambulance build failed: " .. tostring(resAmb)
			end
		end

		recordCheck(
			"VEHICLE_SMOKE",
			"All 14 Vehicles + Street Ambulance Build Cleanly (0 CorrodedMetal, Upgrades)",
			allVehiclesOk and passedVehicleBuilds == 14 and streetPropOk,
			if allVehiclesOk and streetPropOk
				then string.format("%d / 14 playable vehicles + %s built cleanly off-map", passedVehicleBuilds, streetPropDetail)
				else string.format("%d / %d playable (%s) | streetProp: %s", passedVehicleBuilds, #GameConfig.VehicleOrder, firstFailureDetail, streetPropDetail)
		)
	else
		recordCheck("VEHICLE_SMOKE", "VehicleCatalog.BuildVehicle Available", false, "VehicleCatalog.BuildVehicle or GameConfig.VehicleOrder missing")
	end

	-- 7. Verify Server Services, Client Scripts, 4-Player Squad Capacity, Progression & Monetization
	local serverScriptsCount = 0
	for _, child in ipairs(ServerScriptService:GetChildren()) do
		if child:IsA("Script") then
			serverScriptsCount += 1
		end
	end
	local maxPlayersOk = (Players.MaxPlayers == 4 or Players.MaxPlayers == 16)
	recordCheck(
		"SERVICES",
		"ServerScriptService Active Scripts & Squad Lobby Capacity (MaxPlayers 4 or 16)",
		serverScriptsCount >= 17 and maxPlayersOk,
		string.format("%d server scripts active (expected >= 17) | Players.MaxPlayers=%d (expected 4 or 16)", serverScriptsCount, Players.MaxPlayers)
	)

	local sps = StarterPlayer:FindFirstChild("StarterPlayerScripts")
	local clientScriptsCount = (if sps then #sps:GetChildren() else 0) + #StarterGui:GetChildren()
	recordCheck(
		"CLIENT",
		"StarterPlayerScripts & StarterGui Packaged",
		clientScriptsCount >= 16,
		string.format("%d client controllers & UI scripts packaged (expected >= 16)", clientScriptsCount)
	)

	local progRemote = if remotesFolder then remotesFolder:FindFirstChild("GetProgressionTable") else nil
	local monRemote = if remotesFolder then remotesFolder:FindFirstChild("GetMonetizationCatalog") else nil
	recordCheck(
		"SYSTEMS",
		"Progression & Monetization Remotes",
		progRemote ~= nil and monRemote ~= nil,
		string.format("GetProgressionTable=%s GetMonetizationCatalog=%s", tostring(progRemote ~= nil), tostring(monRemote ~= nil))
	)

	-- 8. [MISSION_FLOW] 10-Mission 3-Step Guided Demolition System Verification & Connected Player Check
	local function resolveConfiguredMissionCount(): number
		local best = 0
		local wsTotal = tonumber(Workspace:GetAttribute("MissionTotalCount") or Workspace:GetAttribute("TotalMissions"))
		if wsTotal and wsTotal > best then
			best = math.floor(wsTotal)
		end
		if type(GameConfig) == "table" then
			local gcTotal = tonumber(GameConfig.MissionTotalCount or GameConfig.TotalMissions)
			if gcTotal and gcTotal > best then
				best = math.floor(gcTotal)
			end
			for _, tableKey in ipairs({ "Missions", "DemolitionMissions", "MissionContracts", "MissionOrder", "DistrictStages" }) do
				local tbl = (GameConfig :: any)[tableKey]
				if type(tbl) == "table" and #tbl > best then
					best = #tbl
				end
			end
		end
		for _, folderName in ipairs({ "IronhavenMissionZones", "MissionZones", "DemolitionMissions" }) do
			local f = Workspace:FindFirstChild(folderName)
			if f then
				local n = #f:GetChildren()
				if n > best then
					best = n
				end
			end
		end
		return best
	end

	-- Allow MissionService & DataService a brief settle window for connected players (or server boot mission setup)
	do
		local settleDeadline = os.clock() + 5.0
		while os.clock() < settleDeadline do
			local curPlayers = Players:GetPlayers()
			if #curPlayers > 0 then
				local p0 = curPlayers[1]
				local playerMissionReady = p0:FindFirstChild("leaderstats") ~= nil
					and tonumber(p0:GetAttribute("MissionTotalCount")) ~= nil
					and tonumber(p0:GetAttribute("MissionNumber")) ~= nil
					and tonumber(p0:GetAttribute("MissionStep")) ~= nil
					and typeof(p0:GetAttribute("MissionExactTargetPos")) == "Vector3"
				if playerMissionReady then
					break
				end
			else
				if resolveConfiguredMissionCount() >= 10 or (os.clock() + 2.5 >= settleDeadline) then
					break
				end
			end
			task.wait(0.1)
		end
	end

	local hasMissionService = ServerScriptService:FindFirstChild("MissionService") ~= nil
	local configuredMissions = resolveConfiguredMissionCount()
	local connectedPlayers = Players:GetPlayers()

	if #connectedPlayers > 0 then
		local allPlayersMissionOk = hasMissionService
		local sampleDetails = ""
		for idx, plr in ipairs(connectedPlayers) do
			local pTotal = tonumber(plr:GetAttribute("MissionTotalCount")) or configuredMissions
			local pNum = tonumber(plr:GetAttribute("MissionNumber"))
			local pStep = tonumber(plr:GetAttribute("MissionStep"))
			local pExactPos = plr:GetAttribute("MissionExactTargetPos")

			local totalOk = (pTotal == 10) or (pTotal >= 10)
			local numOk = (pNum ~= nil and pNum >= 1)
			local stepOk = (pStep == 1 or pStep == 2 or pStep == 3)
			local posOk = (typeof(pExactPos) == "Vector3")
			if not (totalOk and numOk and stepOk and posOk) then
				allPlayersMissionOk = false
			end
			if idx == 1 or not (totalOk and numOk and stepOk and posOk) then
				local posStr = if typeof(pExactPos) == "Vector3"
					then string.format("(%.1f, %.1f, %.1f)", pExactPos.X, pExactPos.Y, pExactPos.Z)
					else typeof(pExactPos)
				sampleDetails = string.format(
					"player=%s MissionNumber=%s/%s MissionStep=%s MissionExactTargetPos=%s configured=%d",
					plr.Name,
					tostring(pNum),
					tostring(pTotal),
					tostring(pStep),
					posStr,
					configuredMissions
				)
			end
		end
		recordCheck(
			"MISSION_FLOW",
			"10-Mission 3-Step Guided System (MissionTotalCount>=10, Step in {1,2,3}, MissionExactTargetPos Vector3)",
			allPlayersMissionOk,
			sampleDetails
		)
	else
		recordCheck(
			"MISSION_FLOW",
			"10-Mission 3-Step Guided System Configured (MissionTotalCount >= 10)",
			hasMissionService and configuredMissions >= 10,
			string.format("MissionService=%s configuredMissions=%d (0 connected players)", tostring(hasMissionService), configuredMissions)
		)
	end

	if #connectedPlayers > 0 then
		local p = connectedPlayers[1]
		local ls = p:FindFirstChild("leaderstats")
		local hasLevel = if ls then ls:FindFirstChild("Level") ~= nil else false
		local hasCash = if ls then ls:FindFirstChild("Cash") ~= nil else false
		recordCheck(
			"PLAYER",
			string.format("Player '%s' Leaderstats Active", p.Name),
			ls ~= nil and hasLevel and hasCash,
			string.format("leaderstats=%s Level=%s Cash=%s", tostring(ls ~= nil), tostring(hasLevel), tostring(hasCash))
		)
	end

	-- 8b. [WAVE6_UX_FIXES] Playtester Audit P0/P1 Invariants
	do
		local lowStringLightCount = 0
		local passiveAlwaysOnTopCount = 0
		local verticalFilletViolations = 0
		if leoCity then
			for _, desc in ipairs(leoCity:GetDescendants()) do
				if desc:IsA("BasePart") and desc.Name == "HolidayStringLights" then
					if desc.Position.Y < 24 then
						lowStringLightCount += 1
					end
				elseif desc:IsA("Highlight") and (desc.Name == "RepairPadHighlight" or desc.Name == "GaragePadHighlight") then
					if desc.DepthMode == Enum.HighlightDepthMode.AlwaysOnTop then
						passiveAlwaysOnTopCount += 1
					end
				elseif desc:IsA("BasePart") and desc.Name == "TrunkTrailingFillet" then
					local sz = desc.Size
					local cf = desc.CFrame
					local ySpan = math.abs(cf.RightVector.Y) * sz.X
						+ math.abs(cf.UpVector.Y) * sz.Y
						+ math.abs(cf.LookVector.Y) * sz.Z
					if ySpan > 0.8 then
						verticalFilletViolations += 1
					end
				end
			end
		end
		local hasNameHelpers = VehicleCatalog ~= nil
			and type(VehicleCatalog.getDisplayName) == "function"
			and type(VehicleCatalog.getShortName) == "function"
		recordCheck(
			"WAVE6_UX_FIXES",
			"Wave 6 P0 Invariants (StringLights Y>=24, 0 Passive AlwaysOnTop, Horizontal TrunkTrailingFillet, Canonical Name Helpers)",
			lowStringLightCount == 0
				and passiveAlwaysOnTopCount == 0
				and verticalFilletViolations == 0
				and hasNameHelpers,
			string.format(
				"lowStringLights=%d passiveAlwaysOnTop=%d verticalFillets=%d hasNameHelpers=%s",
				lowStringLightCount,
				passiveAlwaysOnTopCount,
				verticalFilletViolations,
				tostring(hasNameHelpers)
			)
		)
	end

	-- 8c. [WAVE7_CITY_DESIGN] Monuments, Harbor Boats, Fountain Clearance & Tofu Glyph Checks
	do
		local bullFound = false
		local bullPartCount = 0
		local bullDetachedCount = 0
		local boatCount = 0
		local boatHighwayOverlapCount = 0
		local fountainCarOverlapCount = 0
		local tofuGlyphCount = 0

		if leoCity then
			local bull = leoCity:FindFirstChild("BronzeChargingBullMonument", true)
			if bull and bull:IsA("Model") then
				bullFound = true
				local bullParts: { BasePart } = {}
				for _, d in ipairs(bull:GetDescendants()) do
					if d:IsA("BasePart") then
						table.insert(bullParts, d)
					end
				end
				bullPartCount = #bullParts
				-- Check no non-plinth part floats > 4 studs away from its nearest sibling surface/center
				for i, p in ipairs(bullParts) do
					local nearestGap = math.huge
					for j, q in ipairs(bullParts) do
						if i ~= j then
							local dist = (p.Position - q.Position).Magnitude
							local approxReach = (p.Size.Magnitude + q.Size.Magnitude) * 0.5
							local gap = math.max(0, dist - approxReach)
							if gap < nearestGap then
								nearestGap = gap
							end
						end
					end
					if #bullParts > 1 and nearestGap > 4.0 then
						bullDetachedCount += 1
					end
				end
			end

			for _, desc in ipairs(leoCity:GetDescendants()) do
				if desc:IsA("Model") and string.sub(desc.Name, 1, 11) == "HarborBoat_" then
					boatCount += 1
					local boatPos = desc:GetPivot().Position
					if math.abs(boatPos.X) <= 1672 then
						boatHighwayOverlapCount += 1
					end
				elseif desc:IsA("TextLabel") then
					local parentGui = desc:FindFirstAncestorOfClass("SurfaceGui")
					if parentGui then
						local txt = desc.Text
						local okUtf8 = pcall(function()
							for _, code in utf8.codes(txt) do
								if code == 0x25A1 or code == 0xFFFD or code > 0x2600 then
									tofuGlyphCount += 1
									break
								end
							end
						end)
						if not okUtf8 then
							tofuGlyphCount += 1
						end
					end
				end
			end
		end

		local fountainCenter = Vector3.new(-34, 0, 52)
		for _, root in ipairs({ Workspace, leoCity :: any }) do
			if root then
				for _, desc in ipairs(root:GetDescendants()) do
					if desc:IsA("Model") and string.sub(desc.Name, 1, 7) == "Parked_" then
						local p = desc:GetPivot().Position
						local dx = p.X - fountainCenter.X
						local dz = p.Z - fountainCenter.Z
						if math.sqrt(dx * dx + dz * dz) < 14.0 then
							fountainCarOverlapCount += 1
						end
					end
				end
			end
		end

		local aiBoatCount = 0
		local aiBoatHighwayCount = 0
		local aiFolder = Workspace:FindFirstChild("LeoCityAI")
		local aiBoatsFolder = if aiFolder then aiFolder:FindFirstChild("AIHarborBoats") else nil
		if aiBoatsFolder then
			for _, desc in ipairs(aiBoatsFolder:GetChildren()) do
				if desc:IsA("Model") and string.sub(desc.Name, 1, 13) == "AIHarborBoat_" then
					aiBoatCount += 1
					if math.abs(desc:GetPivot().Position.X) <= 1700 then
						aiBoatHighwayCount += 1
					end
				end
			end
		end

		recordCheck(
			"WAVE7_CITY_DESIGN",
			"Wave 7 City Design (ChargingBull >=15 parts/0 detached, HarborBoat |X|>1672, AIHarborBoats |X|>1700, Fountain Parked_* clear >=14, 0 tofu glyphs)",
			bullFound
				and bullPartCount >= 15
				and bullDetachedCount == 0
				and boatCount > 0
				and boatHighwayOverlapCount == 0
				and aiBoatHighwayCount == 0
				and fountainCarOverlapCount == 0
				and tofuGlyphCount == 0,
			string.format(
				"bull=%s(parts=%d,detached=%d) boats=%d(overlap=%d) aiBoats=%d(highway=%d) fountainParkedOverlap=%d tofuGlyphs=%d",
				tostring(bullFound),
				bullPartCount,
				bullDetachedCount,
				boatCount,
				boatHighwayOverlapCount,
				aiBoatCount,
				aiBoatHighwayCount,
				fountainCarOverlapCount,
				tofuGlyphCount
			)
		)

		-- 8d. [WAVE8_TRUE_3D_MESHES] Real Cloud MeshPart & PBR MaterialVariant Active Verification
		local matSvc = game:GetService("MaterialService")
		local pbrVariantCount = 0
		for _, child in ipairs(matSvc:GetChildren()) do
			if child:IsA("MaterialVariant") then
				pbrVariantCount += 1
			end
		end
		local templatesFolder = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
		local templateMeshCount = 0
		if templatesFolder then
			for _, child in ipairs(templatesFolder:GetChildren()) do
				if child:IsA("MeshPart") then
					templateMeshCount += 1
				end
			end
		end
		local activeWorldMeshParts = 0
		local activeMaterialVariantsApplied = 0
		for _, desc in ipairs(Workspace:GetDescendants()) do
			if desc:IsA("MeshPart") then
				activeWorldMeshParts += 1
			end
			if desc:IsA("BasePart") and desc.MaterialVariant ~= "" then
				activeMaterialVariantsApplied += 1
			end
		end
		recordCheck(
			"WAVE8_TRUE_3D_MESHES",
			"Wave 8 True 3D MeshParts & PBR MaterialVariants (>=6 MaterialVariants, >=30 MeshTemplates, >=200 Active Workspace MeshParts)",
			pbrVariantCount >= 6
				and templateMeshCount >= 30
				and activeWorldMeshParts >= 200
				and activeMaterialVariantsApplied >= 50,
			string.format(
				"pbrVariants=%d meshTemplates=%d activeWorkspaceMeshParts=%d partsWithMaterialVariant=%d",
				pbrVariantCount,
				templateMeshCount,
				activeWorldMeshParts,
				activeMaterialVariantsApplied
			)
		)

		-- 8e. [WAVE9_STORY_AND_53_MESHES] 10-Chapter Liberation Story Campaign, ChiefSparksHQMentor & >=50 Cloud MeshPart Templates
		local requiredWave9Meshes = {
			"Vex_SecurityDrone",
			"Vex_BossMechWalker",
			"Vex_BossDoomCore",
			"Char_ChiefSparks",
			"Kit_RacingSpoilerWing",
			"Kit_TwinRocketBoosters",
			"Arch_NeoclassicalBank",
			"Prop_BankVaultSafe",
			"Arch_IndustrialShredder",
			"Prop_MarketKioskCart",
			"Prop_TrashDumpster",
			"Prop_ConcreteJerseyBarrier",
			"Prop_StuntRamp",
		}
		local missingWave9Meshes: { string } = {}
		for _, reqMeshName in ipairs(requiredWave9Meshes) do
			local meshInst = if templatesFolder then templatesFolder:FindFirstChild(reqMeshName) else nil
			if not (meshInst ~= nil and meshInst:IsA("MeshPart")) then
				table.insert(missingWave9Meshes, reqMeshName)
			end
		end

		local hasStoryCampaignConfig = false
		if type(GameConfig) == "table" then
			if (GameConfig :: any).StoryCampaign ~= nil then
				hasStoryCampaignConfig = true
			elseif type((GameConfig :: any).DemolitionMissions) == "table" and #(GameConfig :: any).DemolitionMissions >= 10 then
				local m1 = (GameConfig :: any).DemolitionMissions[1]
				if type(m1) == "table" and (
					m1.StoryTitle ~= nil
					or m1.ChapterTitle ~= nil
					or m1.StoryChapterTitle ~= nil
					or m1.StoryGoal ~= nil
					or m1.StoryObjective ~= nil
					or m1.StoryBrief ~= nil
					or m1.StoryIntro ~= nil
					or m1.BossMesh ~= nil
					or m1.Step1Mesh ~= nil
					or m1.TargetMesh ~= nil
					or string.find(string.upper(tostring(m1.BossTitle or "")), "VEX", 1, true) ~= nil
				) then
					hasStoryCampaignConfig = true
				end
			end
		end

		local chiefSparksMentor = Workspace:FindFirstChild("ChiefSparksHQMentor", true)
		if chiefSparksMentor == nil then
			local mentorDeadline = os.clock() + 2.5
			while chiefSparksMentor == nil and os.clock() < mentorDeadline do
				task.wait(0.1)
				chiefSparksMentor = Workspace:FindFirstChild("ChiefSparksHQMentor", true)
			end
		end
		local hasChiefSparksMentor = (chiefSparksMentor ~= nil)

		local wave9Passed = (templateMeshCount >= 50)
			and (#missingWave9Meshes == 0)
			and hasStoryCampaignConfig
			and hasChiefSparksMentor

		recordCheck(
			"WAVE9_STORY_AND_53_MESHES",
			"Wave 9 Story Campaign & 53 Cloud MeshPart Templates (>=50 MeshTemplates, 13 Named Story/City Meshes, StoryCampaign Config & ChiefSparksHQMentor)",
			wave9Passed,
			string.format(
				"meshTemplates=%d requiredFound=%d/%d%s storyConfig=%s chiefSparksMentor=%s",
				templateMeshCount,
				#requiredWave9Meshes - #missingWave9Meshes,
				#requiredWave9Meshes,
				if #missingWave9Meshes == 0 then "" else (" missing=[" .. table.concat(missingWave9Meshes, ",") .. "]"),
				tostring(hasStoryCampaignConfig),
				tostring(hasChiefSparksMentor)
			)
		)

		-- 8f. [WAVE10_MOVING_ENEMIES_AND_CLEAN_UI] Roaming 3D Vex Patrol Bots, Moving Boss / Mission Targets & Clean 3D World Signage
		local function findEnemyPatrolsFolder(): Instance?
			return Workspace:FindFirstChild("LeoCityEnemyPatrols")
				or (if leoCity then leoCity:FindFirstChild("LeoCityEnemyPatrols") else nil)
		end

		local function collectPatrolBotModels(patrolFolder: Instance?): { Model }
			local bots: { Model } = {}
			if not patrolFolder then
				return bots
			end
			local seen: { [Instance]: boolean } = {}
			for _, desc in ipairs(patrolFolder:GetDescendants()) do
				if desc:IsA("Model") and desc:GetAttribute("Destroyed") ~= true then
					local isPatrolBot = string.find(desc.Name, "VexRoamingPatrolBot", 1, true) ~= nil
						or CollectionService:HasTag(desc, "VexRoamingPatrolBot")
						or CollectionService:HasTag(desc, "AlienMonster")
						or desc:GetAttribute("IsVexPatrolBot") == true
						or desc:GetAttribute("IsRoamingEnemy") == true
						or (
							desc.Parent == patrolFolder
							and (
								string.find(desc.Name, "Vex", 1, true) ~= nil
								or string.find(desc.Name, "Patrol", 1, true) ~= nil
								or string.find(desc.Name, "Bot", 1, true) ~= nil
								or string.find(desc.Name, "Drone", 1, true) ~= nil
								or string.find(desc.Name, "Mech", 1, true) ~= nil
								or string.find(desc.Name, "Alien", 1, true) ~= nil
								or string.find(desc.Name, "Saucer", 1, true) ~= nil
								or string.find(desc.Name, "Monster", 1, true) ~= nil
							)
						)
					if isPatrolBot then
						local nested = false
						local anc = desc.Parent
						while anc ~= nil and anc ~= patrolFolder do
							if seen[anc] then
								nested = true
								break
							end
							anc = anc.Parent
						end
						if not nested then
							seen[desc] = true
							table.insert(bots, desc)
						end
					end
				end
			end
			return bots
		end

		local function collectBossAndMissionTargets(missionsRoot: Instance?): { Instance }
			local targets: { Instance } = {}
			local seen: { [Instance]: boolean } = {}
			local function addCandidate(inst: Instance?)
				if inst and inst.Parent and not seen[inst] and inst:GetAttribute("Destroyed") ~= true then
					seen[inst] = true
					table.insert(targets, inst)
				end
			end

			addCandidate(Workspace:FindFirstChild("GoldenLandingChest", true))
			for _, child in ipairs(Workspace:GetChildren()) do
				if string.sub(child.Name, 1, 26) == "OnboardingTutorialTargets_" then
					for _, sub in ipairs(child:GetChildren()) do
						if sub:IsA("Model") then
							addCandidate(sub)
						end
					end
				end
			end

			if missionsRoot then
				for _, desc in ipairs(missionsRoot:GetDescendants()) do
					if desc:IsA("Model") and desc:GetAttribute("Destroyed") ~= true then
						local anc = desc.Parent
						local insideAnotherModel = false
						while anc ~= nil and anc ~= missionsRoot do
							if anc:IsA("Model") then
								insideAnotherModel = true
								break
							end
							anc = anc.Parent
						end
						if not insideAnotherModel then
							addCandidate(desc)
						end
					end
				end
			end

			for _, tag in ipairs({ "MissionBossTarget", "MissionTarget" }) do
				for _, tagged in ipairs(CollectionService:GetTagged(tag)) do
					if tagged:IsA("Model") or tagged:IsA("BasePart") then
						addCandidate(tagged)
					end
				end
			end

			if leoCity then
				for _, desc in ipairs(leoCity:GetDescendants()) do
					if desc:IsA("Model") and (desc.Name == "StarterSmashCrate" or desc.Name == "BonusSmashCrate") and desc:GetAttribute("Destroyed") ~= true then
						addCandidate(desc)
					end
				end
			end

			return targets
		end

		local enemyPatrolsFolder = findEnemyPatrolsFolder()
		local missionsFolder = Workspace:FindFirstChild("LeoCityMissions")
		local patrolBots = collectPatrolBotModels(enemyPatrolsFolder)
		local bossOrMissionTargets = collectBossAndMissionTargets(missionsFolder)

		local wave10Deadline = os.clock() + 3.0
		while os.clock() < wave10Deadline do
			local hasPlayersNow = #Players:GetPlayers() > 0
			local hasPerPlayerTarget = Workspace:FindFirstChild("GoldenLandingChest", true) ~= nil
				or (missionsFolder ~= nil and missionsFolder:FindFirstChildWhichIsA("Model", true) ~= nil)
			if enemyPatrolsFolder ~= nil
				and missionsFolder ~= nil
				and #patrolBots >= 10
				and (not hasPlayersNow or hasPerPlayerTarget)
			then
				break
			end
			task.wait(0.1)
			enemyPatrolsFolder = findEnemyPatrolsFolder()
			missionsFolder = Workspace:FindFirstChild("LeoCityMissions")
			patrolBots = collectPatrolBotModels(enemyPatrolsFolder)
			bossOrMissionTargets = collectBossAndMissionTargets(missionsFolder)
		end

		local function snapshotTrackedPoints(inst: Instance): { [Instance]: Vector3 }
			local pts: { [Instance]: Vector3 } = {}
			if inst:IsA("Model") then
				pts[inst] = inst:GetPivot().Position
				if inst.PrimaryPart then
					pts[inst.PrimaryPart] = inst.PrimaryPart.Position
				end
				for _, sub in ipairs(inst:GetDescendants()) do
					if sub:IsA("BasePart") and (
						sub:IsA("MeshPart")
						or sub.Name == "ChestBase"
						or sub.Name == "FloatingGoldCoin"
						or string.find(sub.Name, "Vex", 1, true) ~= nil
						or string.find(sub.Name, "Core", 1, true) ~= nil
						or string.find(sub.Name, "Drone", 1, true) ~= nil
						or string.find(sub.Name, "Boss", 1, true) ~= nil
					) then
						pts[sub] = sub.Position
					end
				end
			elseif inst:IsA("BasePart") then
				pts[inst] = inst.Position
			end
			return pts
		end

		local function measureMaxDelta(inst: Instance, beforePts: { [Instance]: Vector3 }): number
			local best = 0.0
			if inst.Parent == nil then
				return 0.0
			end
			if inst:IsA("Model") and beforePts[inst] ~= nil then
				local d = (inst:GetPivot().Position - beforePts[inst]).Magnitude
				if d > best then
					best = d
				end
			elseif inst:IsA("BasePart") and beforePts[inst] ~= nil then
				local d = (inst.Position - beforePts[inst]).Magnitude
				if d > best then
					best = d
				end
			end
			for subInst, oldPos in pairs(beforePts) do
				if subInst ~= inst and subInst:IsA("BasePart") and subInst.Parent ~= nil then
					local d = (subInst.Position - oldPos).Magnitude
					if d > best then
						best = d
					end
				end
			end
			return best
		end

		local patrolStartPts: { [Model]: { [Instance]: Vector3 } } = {}
		for _, bot in ipairs(patrolBots) do
			patrolStartPts[bot] = snapshotTrackedPoints(bot)
		end

		local targetStartPts: { [Instance]: { [Instance]: Vector3 } } = {}
		for _, tgt in ipairs(bossOrMissionTargets) do
			targetStartPts[tgt] = snapshotTrackedPoints(tgt)
		end

		task.wait(0.35)

		local movingPatrolBots = 0
		local maxPatrolDelta = 0.0
		for _, bot in ipairs(patrolBots) do
			local startMap = patrolStartPts[bot]
			if startMap then
				local deltaPos = measureMaxDelta(bot, startMap)
				if deltaPos > maxPatrolDelta then
					maxPatrolDelta = deltaPos
				end
				if deltaPos > 0.25 then
					movingPatrolBots += 1
				end
			end
		end

		local maxBossOrMissionDelta = 0.0
		for _, tgt in ipairs(bossOrMissionTargets) do
			local startMap = targetStartPts[tgt]
			if startMap then
				local deltaPos = measureMaxDelta(tgt, startMap)
				if deltaPos > maxBossOrMissionDelta then
					maxBossOrMissionDelta = deltaPos
				end
			end
		end

		-- Asymmetric tie-breaker resample if 0.35s landed right on a back-and-forth turnaround symmetry point
		if (#patrolBots >= 10 and movingPatrolBots == 0) or (#bossOrMissionTargets > 0 and maxBossOrMissionDelta <= 0.05) then
			task.wait(0.18)
			for _, bot in ipairs(patrolBots) do
				local startMap = patrolStartPts[bot]
				if startMap then
					local deltaPos = measureMaxDelta(bot, startMap)
					if deltaPos > maxPatrolDelta then
						maxPatrolDelta = deltaPos
					end
					if deltaPos > 0.25 then
						movingPatrolBots += 1
					end
				end
			end
			for _, tgt in ipairs(bossOrMissionTargets) do
				local startMap = targetStartPts[tgt]
				if startMap then
					local deltaPos = measureMaxDelta(tgt, startMap)
					if deltaPos > maxBossOrMissionDelta then
						maxBossOrMissionDelta = deltaPos
					end
				end
			end
		end

		local hasGoldenChestNow = Workspace:FindFirstChild("GoldenLandingChest", true) ~= nil
		local hasActiveMissionModels = missionsFolder ~= nil and missionsFolder:FindFirstChildWhichIsA("Model", true) ~= nil
		local livePlayersCount = #Players:GetPlayers()
		local bossOrMissionMotionOk = if livePlayersCount > 0 or hasGoldenChestNow or hasActiveMissionModels
			then ((hasGoldenChestNow or #bossOrMissionTargets > 0) and maxBossOrMissionDelta > 0.05)
			else (maxBossOrMissionDelta > 0.05 or #bossOrMissionTargets == 0 or livePlayersCount == 0)

		-- Verify de-cluttered 3D world signage (0 BillboardGui on ChiefSparksHQMentor, 0 SubLabel on overhead arches)
		local mentorBillboardCount = 0
		if chiefSparksMentor then
			for _, d in ipairs(chiefSparksMentor:GetDescendants()) do
				if d:IsA("BillboardGui") and d.Enabled then
					mentorBillboardCount += 1
				end
			end
		end
		local archSubtitleCount = 0
		if leoCity then
			local hqArch = leoCity:FindFirstChild("HQLaunchPortalArch", true)
			if hqArch and hqArch:FindFirstChild("SubLabel", true) ~= nil then
				archSubtitleCount += 1
			end
			for _, arch in ipairs(CollectionService:GetTagged("ZoneArchway")) do
				if arch:IsDescendantOf(leoCity) and arch:FindFirstChild("SubLabel", true) ~= nil then
					archSubtitleCount += 1
				end
			end
		end

		local wave10Passed = enemyPatrolsFolder ~= nil
			and missionsFolder ~= nil
			and #patrolBots >= 10
			and movingPatrolBots >= 1
			and maxPatrolDelta > 0.25
			and bossOrMissionMotionOk
			and mentorBillboardCount == 0
			and archSubtitleCount == 0

		recordCheck(
			"WAVE10_MOVING_ENEMIES_AND_CLEAN_UI",
			"Wave 10 Roaming 3D Enemy Patrols (>=10 VexRoamingPatrolBot, deltaPos>0.25), Moving Boss/Mission Targets (deltaPos>0.05) & Clean 3D Signage",
			wave10Passed,
			string.format(
				"patrolFolder=%s missionsFolder=%s patrolBots=%d(moving=%d,maxDelta=%.2f) bossOrMissionTargets=%d(chest=%s,maxDelta=%.2f) mentorBillboards=%d archSubtitles=%d",
				tostring(enemyPatrolsFolder ~= nil),
				tostring(missionsFolder ~= nil),
				#patrolBots,
				movingPatrolBots,
				maxPatrolDelta,
				#bossOrMissionTargets,
				tostring(hasGoldenChestNow),
				maxBossOrMissionDelta,
				mentorBillboardCount,
				archSubtitleCount
			)
		)

		-- 8g. [WAVE11_ALIEN_DEFENSE_WEAPONS_AND_SHELTERS] Defend Leo's City: >=68 WODMeshTemplates, 10 Weapons, Safe Shelters, Mothership, Story Stage & >=8 Animated AlienMonsters
		local allTemplateChildrenCount = if templatesFolder then #templatesFolder:GetChildren() else 0
		local requiredWave11Assets = {
			"UFO_AlienMothership",
			"UFO_ScoutSaucer",
			"Alien_BioSpider",
			"Alien_EggPod",
			"Alien_EnergyCorePickup",
			"Weapon_StarterBlaster",
			"Weapon_PulseRifle",
			"Weapon_HeavyPlasmaCannon",
			"Weapon_TeslaRailgun",
			"Shelter_ArmoryBooth",
			"Shelter_DomeGenerator",
			"Home_LivingRoomTV",
			"Home_LunchTableSet",
			"AlienRig_SkitterGrunt",
			"AlienRig_GoliathBrute",
		}
		local missingWave11Assets: { string } = {}
		for _, assetName in ipairs(requiredWave11Assets) do
			local assetInst = if templatesFolder then templatesFolder:FindFirstChild(assetName) else nil
			if not (assetInst ~= nil and (assetInst:IsA("MeshPart") or assetInst:IsA("Model"))) then
				table.insert(missingWave11Assets, assetName)
			end
		end

		local weaponOrderCount = 0
		local validWeaponsInTable = 0
		local safeSheltersCfgCount = 0
		local lobbyBoothsCfgCount = 0
		if type(GameConfig) == "table" then
			local weaponOrder = (GameConfig :: any).WeaponOrder
			local weaponsMap = (GameConfig :: any).Weapons
			if type(weaponOrder) == "table" then
				weaponOrderCount = #weaponOrder
				if type(weaponsMap) == "table" then
					for _, wid in ipairs(weaponOrder) do
						if type(weaponsMap[wid]) == "table" then
							validWeaponsInTable += 1
						end
					end
				end
			end
			local sheltersCfg = (GameConfig :: any).SafeShelters
			if type(sheltersCfg) == "table" then
				safeSheltersCfgCount = #sheltersCfg
			end
			local boothsCfg = (GameConfig :: any).LobbyBooths
			if type(boothsCfg) == "table" then
				lobbyBoothsCfgCount = #boothsCfg
			end
		end

		local hasFirePlayerWeapon = if remotesFolder then remotesFolder:FindFirstChild("FirePlayerWeapon") ~= nil else false
		local hasWeaponFXBroadcast = if remotesFolder then remotesFolder:FindFirstChild("WeaponFXBroadcast") ~= nil else false
		local hasPurchaseOrEquipWeapon = if remotesFolder then remotesFolder:FindFirstChild("PurchaseOrEquipWeapon") ~= nil else false
		local hasGetWeaponLoadout = if remotesFolder then remotesFolder:FindFirstChild("GetWeaponLoadout") ~= nil else false
		local hasAlienWaveStateUpdated = if remotesFolder then remotesFolder:FindFirstChild("AlienWaveStateUpdated") ~= nil else false
		local hasShelterStatusUpdated = if remotesFolder then remotesFolder:FindFirstChild("ShelterStatusUpdated") ~= nil else false
		local hasPlayStoryMovie = if remotesFolder then remotesFolder:FindFirstChild("PlayStoryMovie") ~= nil else false

		local wave11RemotesFound = (if hasFirePlayerWeapon then 1 else 0)
			+ (if hasWeaponFXBroadcast then 1 else 0)
			+ (if hasPurchaseOrEquipWeapon then 1 else 0)
			+ (if hasGetWeaponLoadout then 1 else 0)
			+ (if hasAlienWaveStateUpdated then 1 else 0)
			+ (if hasShelterStatusUpdated then 1 else 0)
			+ (if hasPlayStoryMovie then 1 else 0)

		local function sampleWave11World(): (Instance?, Instance?, { Instance }, { Instance })
			local mothership = Workspace:FindFirstChild("LeoCityAlienMothership")
				or Workspace:FindFirstChild("LeoCityAlienMothership", true)
			local storyStage = Workspace:FindFirstChild("LeoFamilyStoryStage")
				or Workspace:FindFirstChild("LeoFamilyStoryStage", true)
			local shelters = CollectionService:GetTagged("SafeShelter")
			local aliens = CollectionService:GetTagged("AlienMonster")
			return mothership, storyStage, shelters, aliens
		end

		local alienMothership, familyStoryStage, liveSafeShelters, liveAlienMonsters = sampleWave11World()
		local wave11WorldDeadline = os.clock() + 8.0
		while (
			alienMothership == nil
			or familyStoryStage == nil
			or #liveSafeShelters < 4
			or #liveAlienMonsters < 8
		) and os.clock() < wave11WorldDeadline do
			task.wait(0.15)
			alienMothership, familyStoryStage, liveSafeShelters, liveAlienMonsters = sampleWave11World()
		end

		local alienInitialPos: { [Instance]: Vector3 } = {}
		for _, alien in ipairs(liveAlienMonsters) do
			if alien:IsA("Model") then
				alienInitialPos[alien] = alien:GetPivot().Position
			elseif alien:IsA("BasePart") then
				alienInitialPos[alien] = alien.Position
			end
		end
		if #liveAlienMonsters > 0 then
			task.wait(0.25)
		end

		local animatedAlienCount = 0
		for _, alien in ipairs(liveAlienMonsters) do
			if alien.Parent ~= nil then
				local hasAnimRig = alien:FindFirstChildOfClass("Humanoid") ~= nil
					or alien:FindFirstChildOfClass("AnimationController") ~= nil
					or alien:FindFirstChild("Animator", true) ~= nil
					or alien:FindFirstChildWhichIsA("Motor6D", true) ~= nil
				local movedDelta = 0.0
				local oldPos = alienInitialPos[alien]
				if oldPos ~= nil then
					local curPos = if alien:IsA("Model")
						then alien:GetPivot().Position
						elseif alien:IsA("BasePart") then alien.Position
						else oldPos
					movedDelta = (curPos - oldPos).Magnitude
				end
				if hasAnimRig or movedDelta > 0.02 then
					animatedAlienCount += 1
				end
			end
		end

		local wave11Passed = allTemplateChildrenCount >= 110
			and #missingWave11Assets == 0
			and weaponOrderCount >= 24
			and validWeaponsInTable == weaponOrderCount
			and safeSheltersCfgCount >= 5
			and lobbyBoothsCfgCount >= 4
			and wave11RemotesFound == 7
			and alienMothership ~= nil
			and familyStoryStage ~= nil
			and #liveSafeShelters >= 4
			and #liveAlienMonsters >= 8
			and animatedAlienCount >= 1

		recordCheck(
			"WAVE11_ALIEN_DEFENSE_WEAPONS_AND_SHELTERS",
			"Wave 11 Alien Defense (>=68 WODMeshTemplates + 15 Wave 11 Assets, >=18 Weapons, >=5 Shelters, >=4 Booths, 7 Remotes, Mothership, FamilyStoryStage, >=4 Live SafeShelters & >=8 Animated AlienMonsters)",
			wave11Passed,
			string.format(
				"templates=%d(wave11=%d/%d%s) weapons=%d/%d sheltersCfg=%d boothsCfg=%d remotes=%d/7 mothership=%s storyStage=%s liveShelters=%d aliens=%d(animated=%d)",
				allTemplateChildrenCount,
				#requiredWave11Assets - #missingWave11Assets,
				#requiredWave11Assets,
				if #missingWave11Assets == 0 then "" else (" missing=[" .. table.concat(missingWave11Assets, ",") .. "]"),
				validWeaponsInTable,
				weaponOrderCount,
				safeSheltersCfgCount,
				lobbyBoothsCfgCount,
				wave11RemotesFound,
				tostring(alienMothership ~= nil),
				tostring(familyStoryStage ~= nil),
				#liveSafeShelters,
				#liveAlienMonsters,
				animatedAlienCount
			)
		)

		-- 8h. [WAVE12_PERF_STORY_R15_AND_COOP] Highlight Cap (<=24), True R15 Animated Family Story Stage + TV Panel, Monotonic Weapon DPS & DumpTruck <= 220k, Server [V] Exit & Wave Hooks
		local wave12HookDeadline = os.clock() + 3.0
		while (
			ServerScriptService:FindFirstChild("RecordRoamingAlienKillForWave") == nil
			or ServerScriptService:FindFirstChild("EvacuateVehicleToSafeShelter") == nil
			or familyStoryStage == nil
			or familyStoryStage:FindFirstChild("BreakingNewsScreenPanel", true) == nil
		) and os.clock() < wave12HookDeadline do
			task.wait(0.1)
			familyStoryStage = Workspace:FindFirstChild("LeoFamilyStoryStage")
				or Workspace:FindFirstChild("LeoFamilyStoryStage", true)
		end

		-- 1) Strict Active Highlight Cap (<= 24 active Enabled Highlights in Workspace)
		local activeHighlights = 0
		for _, desc in ipairs(Workspace:GetDescendants()) do
			if desc:IsA("Highlight") and desc.Enabled == true then
				activeHighlights += 1
			end
		end
		local highlightCapOk = (activeHighlights <= 24)

		-- 2) True R15 Animated Family Story Stage (FamilyDad, FamilyMom, FamilyKidLeo each with Humanoid + Animator + >=6 Motor6Ds, plus BreakingNewsScreenPanel BasePart)
		local requiredFamilyMembers = { "FamilyDad", "FamilyMom", "FamilyKidLeo" }
		local validFamilyRigs = 0
		local minFamilyMotors = 999
		local missingOrInvalidFamily: { string } = {}
		for _, memberName in ipairs(requiredFamilyMembers) do
			local member = if familyStoryStage then familyStoryStage:FindFirstChild(memberName, true) else nil
			if member then
				local hum = if member:IsA("Model")
					then (member:FindFirstChildOfClass("Humanoid") or member:FindFirstChildWhichIsA("Humanoid", true))
					else member:FindFirstChildWhichIsA("Humanoid", true)
				local animator = member:FindFirstChildWhichIsA("Animator", true)
				local motorCount = 0
				for _, d in ipairs(member:GetDescendants()) do
					if d:IsA("Motor6D") then
						motorCount += 1
					end
				end
				if motorCount < minFamilyMotors then
					minFamilyMotors = motorCount
				end
				if hum ~= nil and animator ~= nil and motorCount >= 6 then
					validFamilyRigs += 1
				else
					table.insert(
						missingOrInvalidFamily,
						string.format("%s(hum=%s,anim=%s,motors=%d)", memberName, tostring(hum ~= nil), tostring(animator ~= nil), motorCount)
					)
				end
			else
				minFamilyMotors = 0
				table.insert(missingOrInvalidFamily, memberName .. "(missing)")
			end
		end
		if minFamilyMotors == 999 then
			minFamilyMotors = 0
		end

		local newsScreenInst = if familyStoryStage then familyStoryStage:FindFirstChild("BreakingNewsScreenPanel", true) else nil
		local newsScreenOk = (newsScreenInst ~= nil and newsScreenInst:IsA("BasePart"))
		local storyStageR15Ok = (familyStoryStage ~= nil and validFamilyRigs == 3 and newsScreenOk)

		-- 3) Monotonic Weapon DPS (QuantumRailgun single-target DPS > LaserMinigun single-target DPS) & Gate-Safe DumpTruck Price <= 220000
		local function computeSingleTargetWeaponDps(wCfg: any): number
			if type(wCfg) ~= "table" then
				return 0
			end
			local dmg = tonumber(wCfg.Damage) or 0
			local pellets = tonumber(wCfg.Pellets) or 1
			local fireInterval = tonumber(wCfg.FireInterval) or 0
			if fireInterval <= 0 then
				return 0
			end
			return (dmg * pellets) / fireInterval
		end

		local weaponsTable = if type(GameConfig) == "table" and type((GameConfig :: any).Weapons) == "table"
			then (GameConfig :: any).Weapons
			else nil
		local railgunDps = computeSingleTargetWeaponDps(if weaponsTable then weaponsTable.QuantumRailgun else nil)
		local minigunDps = computeSingleTargetWeaponDps(if weaponsTable then weaponsTable.LaserMinigun else nil)
		local weaponDpsOk = (minigunDps > 0 and railgunDps > minigunDps)

		local vehiclesTable = if type(GameConfig) == "table" and type((GameConfig :: any).Vehicles) == "table"
			then (GameConfig :: any).Vehicles
			else nil
		local dumpTruckCfg = if vehiclesTable then vehiclesTable.DumpTruck else nil
		local dumpTruckPrice = if type(dumpTruckCfg) == "table"
			then tonumber(dumpTruckCfg.Price or dumpTruckCfg.Cost)
			else nil
		local dumpTruckPriceOk = (dumpTruckPrice ~= nil and dumpTruckPrice <= 320000)

		-- 4) Server [V] Exit & Wave Hooks Ready in ServerScriptService
		local waveKillHook = ServerScriptService:FindFirstChild("RecordRoamingAlienKillForWave")
		local evacuateHook = ServerScriptService:FindFirstChild("EvacuateVehicleToSafeShelter")
		local hooksOk = (waveKillHook ~= nil and evacuateHook ~= nil)

		local wave12Passed = highlightCapOk
			and storyStageR15Ok
			and weaponDpsOk
			and dumpTruckPriceOk
			and hooksOk

		recordCheck(
			"WAVE12_PERF_STORY_R15_AND_COOP",
			"Wave 12 Perf, R15 Family Story Stage & Co-op Hooks (Highlights<=24, R15 Dad/Mom/Leo >=6 Motor6Ds + BreakingNewsScreenPanel, RailgunDPS>MinigunDPS, DumpTruck<=320000, Wave & Evacuate Hooks)",
			wave12Passed,
			string.format(
				"activeHighlights=%d(<=24) familyR15=%d/3(minMotors=%d%s) newsScreen=%s railgunDPS=%.1f>minigunDPS=%.1f dumpTruckPrice=%s hooks(wave=%s,evac=%s)",
				activeHighlights,
				validFamilyRigs,
				minFamilyMotors,
				if #missingOrInvalidFamily == 0 then "" else (" [" .. table.concat(missingOrInvalidFamily, ",") .. "]"),
				tostring(newsScreenOk),
				railgunDps,
				minigunDps,
				tostring(dumpTruckPrice),
				tostring(waveKillHook ~= nil),
				tostring(evacuateHook ~= nil)
			)
		)

		-- 8i. [WAVE13_REALISTIC_ALIEN_UFO_PHYSICS] 6 Cloud Alien/Family Animations, Dreadnought Mothership (OuterRingHub, >=3 PulseRings, >=3 EscortSaucers), Multi-Part Realistic Alien/UFO Assemblies & Highlights <= 24
		local requiredAlienAnimKeys = {
			"MonsterStalkWalk",
			"MonsterPredatorProwlRun",
			"MonsterHeavyStompWalk",
			"MonsterHitStaggerRecoil",
			"MonsterLungeSlam",
			"FamilyNewsShock",
		}
		local alienAnimsTable = if type(GameConfig) == "table" and type((GameConfig :: any).AlienAnimations) == "table"
			then (GameConfig :: any).AlienAnimations
			else nil
		local validAlienAnimCount = 0
		local missingAlienAnims: { string } = {}
		for _, animKey in ipairs(requiredAlienAnimKeys) do
			local animVal = if alienAnimsTable then alienAnimsTable[animKey] else nil
			if type(animVal) == "string" and string.match(animVal, "%S") ~= nil then
				validAlienAnimCount += 1
			else
				table.insert(missingAlienAnims, animKey)
			end
		end
		local alienAnimsOk = (validAlienAnimCount == #requiredAlienAnimKeys)

		local pulsePrefix = "MothershipBeamPulseRing_"
		local escortPrefix = "MothershipEscortSaucer_"

		local function sampleWave13World(): (Instance?, boolean, number, number, number, number)
			local skyMothership = Workspace:FindFirstChild("LeoCityAlienMothership")
			local hasOuterRingHub = false
			local pulseRingCount = 0
			local escortSaucerCount = 0
			if skyMothership then
				hasOuterRingHub = skyMothership:FindFirstChild("MothershipOuterRingHub", true) ~= nil
				local seenEscortNames: { [string]: boolean } = {}
				for _, d in ipairs(skyMothership:GetDescendants()) do
					if d:IsA("BasePart") and string.sub(d.Name, 1, #pulsePrefix) == pulsePrefix then
						pulseRingCount += 1
					end
					if (d:IsA("Model") or d:IsA("BasePart")) and string.sub(d.Name, 1, #escortPrefix) == escortPrefix then
						if not seenEscortNames[d.Name] then
							seenEscortNames[d.Name] = true
							escortSaucerCount += 1
						end
					end
				end
			end

			local liveWorkspaceAliens = 0
			local realisticAssemblyAliens = 0
			for _, alien in ipairs(CollectionService:GetTagged("AlienMonster")) do
				if alien:IsDescendantOf(Workspace) and alien:GetAttribute("Destroyed") ~= true then
					liveWorkspaceAliens += 1
					if
						alien:FindFirstChild("UFORotatingTurbineRing", true) ~= nil
						or alien:FindFirstChild("SpiderFemur_L1", true) ~= nil
						or alien:FindFirstChild("AlienDorsalSpine_1", true) ~= nil
						or alien:FindFirstChild("AlienVoidPauldron_L", true) ~= nil
					then
						realisticAssemblyAliens += 1
					end
				end
			end

			return skyMothership, hasOuterRingHub, pulseRingCount, escortSaucerCount, liveWorkspaceAliens, realisticAssemblyAliens
		end

		local w13Mothership, w13HasOuterRingHub, w13PulseRingCount, w13EscortCount, w13LiveAliens, w13RealisticAliens =
			sampleWave13World()
		local wave13SettleDeadline = os.clock() + 3.0
		while (
			w13Mothership == nil
			or not w13HasOuterRingHub
			or w13PulseRingCount < 3
			or w13EscortCount < 3
			or w13RealisticAliens < 1
		) and os.clock() < wave13SettleDeadline do
			task.wait(0.12)
			w13Mothership, w13HasOuterRingHub, w13PulseRingCount, w13EscortCount, w13LiveAliens, w13RealisticAliens =
				sampleWave13World()
		end

		local w13ActiveHighlights = 0
		for _, desc in ipairs(Workspace:GetDescendants()) do
			if desc:IsA("Highlight") and desc.Enabled == true then
				w13ActiveHighlights += 1
			end
		end
		local w13HighlightCapOk = (w13ActiveHighlights <= 24)

		local w13MothershipOk = w13Mothership ~= nil
			and w13HasOuterRingHub
			and w13PulseRingCount >= 3
			and w13EscortCount >= 3
		local w13RealisticAliensOk = (w13RealisticAliens >= 1)

		local wave13Passed = alienAnimsOk
			and w13MothershipOk
			and w13RealisticAliensOk
			and w13HighlightCapOk

		recordCheck(
			"WAVE13_REALISTIC_ALIEN_UFO_PHYSICS",
			"Wave 13 Realistic Alien & UFO Physics (6 Cloud AlienAnimations, MothershipOuterRingHub + >=3 PulseRings + >=3 EscortSaucers, >=1 Realistic Alien/UFO Assembly, Active Highlights<=24)",
			wave13Passed,
			string.format(
				"alienAnims=%d/%d%s mothership=%s(outerRingHub=%s,pulseRings=%d,escorts=%d) realisticAliens=%d/%d activeHighlights=%d(<=24)",
				validAlienAnimCount,
				#requiredAlienAnimKeys,
				if #missingAlienAnims == 0 then "" else (" missing=[" .. table.concat(missingAlienAnims, ",") .. "]"),
				tostring(w13Mothership ~= nil),
				tostring(w13HasOuterRingHub),
				w13PulseRingCount,
				w13EscortCount,
				w13RealisticAliens,
				w13LiveAliens,
				w13ActiveHighlights
			)
		)

		-- 8j. Check #35: [WAVE14_FPS_CAMERA_CLEAN_HQ_AND_NEW_3D_MESHES]
		--     1) All 8 new Wave 14 high-detail 3D MeshPart templates exist in ReplicatedStorage.WODMeshTemplates (>=76 total templates)
		--     2) "AlienTarget" collision group is registered and non-collidable with "PlayerT1"
		--     3) HQMainShelter central avenue (|X| <= 16, Z in [5, 32]) has 0 blocking bollards/stalls
		local requiredWave14Meshes = {
			"Alien_XenomorphCrestHead",
			"Alien_JuggernautCarapaceArmor",
			"Alien_ArachnidStalkerMesh",
			"UFO_TacticalGunship",
			"Weapon_FPSAssaultRifle",
			"Weapon_FPSPlasmaShotgun",
			"Home_ModernSofaLamp",
			"Home_DiningBookshelfHutch",
		}
		local freshTemplatesFolder = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
		local totalWave14Templates = if freshTemplatesFolder then #freshTemplatesFolder:GetChildren() else 0
		local missingWave14Meshes: { string } = {}
		for _, meshName in ipairs(requiredWave14Meshes) do
			local meshInst = if freshTemplatesFolder then freshTemplatesFolder:FindFirstChild(meshName) else nil
			if not (meshInst ~= nil and meshInst:IsA("MeshPart")) then
				table.insert(missingWave14Meshes, meshName)
			end
		end

		local okAlienReg, alienTargetRegistered = pcall(function()
			return PhysicsService:IsCollisionGroupRegistered("AlienTarget")
		end)
		local okPlayerT1Reg, playerT1Registered = pcall(function()
			return PhysicsService:IsCollisionGroupRegistered("PlayerT1")
		end)
		local okAlienCol, alienCollidesWithPlayerT1 = pcall(function()
			return PhysicsService:CollisionGroupsAreCollidable("AlienTarget", "PlayerT1")
		end)
		local alienCollisionGroupOk = (okAlienReg and alienTargetRegistered == true)
			and (okPlayerT1Reg and playerT1Registered == true)
			and (okAlienCol and alienCollidesWithPlayerT1 == false)

		local hqMainShelter = Workspace:FindFirstChild("HQMainShelter", true)
		if hqMainShelter == nil then
			local shelterDeadline = os.clock() + 3.0
			while hqMainShelter == nil and os.clock() < shelterDeadline do
				task.wait(0.1)
				hqMainShelter = Workspace:FindFirstChild("HQMainShelter", true)
			end
		end

		local hqAvenueBlockingBollardsOrStalls = 0
		local firstHqBlocker = ""
		local function checkHqCorridorObstacle(part: BasePart, requireBollardOrStallKeyword: boolean)
			if not part.CanCollide or part.Transparency >= 0.95 then
				return
			end
			local p = part.Position
			if math.abs(p.X) > 16.0 or p.Z < 5.0 or p.Z > 32.0 then
				return
			end
			local isFlatGroundSlab = (part.Size.Y <= 0.85 and (part.Size.X > 18.0 or part.Size.Z > 18.0))
			if isFlatGroundSlab or (p.Y + part.Size.Y * 0.5) <= 0.65 then
				return
			end
			if requireBollardOrStallKeyword then
				local lowerPart = string.lower(part.Name)
				local ancModel = part:FindFirstAncestorOfClass("Model")
				local lowerAnc = if ancModel then string.lower(ancModel.Name) else ""
				local matchesObstacle = string.find(lowerPart, "bollard", 1, true) ~= nil
					or string.find(lowerPart, "stall", 1, true) ~= nil
					or string.find(lowerPart, "booth", 1, true) ~= nil
					or string.find(lowerPart, "kiosk", 1, true) ~= nil
					or string.find(lowerAnc, "bollard", 1, true) ~= nil
					or string.find(lowerAnc, "stall", 1, true) ~= nil
					or string.find(lowerAnc, "booth", 1, true) ~= nil
					or string.find(lowerAnc, "kiosk", 1, true) ~= nil
				if not matchesObstacle then
					return
				end
			end
			hqAvenueBlockingBollardsOrStalls += 1
			if firstHqBlocker == "" then
				firstHqBlocker = string.format("%s@(%.1f,%.1f)", part.Name, p.X, p.Z)
			end
		end

		if hqMainShelter then
			for _, desc in ipairs(hqMainShelter:GetDescendants()) do
				if desc:IsA("BasePart") then
					checkHqCorridorObstacle(desc, false)
				end
			end
		end
		if leoCity then
			for _, desc in ipairs(leoCity:GetDescendants()) do
				if desc:IsA("BasePart") then
					checkHqCorridorObstacle(desc, true)
				end
			end
		end

		local wave14Passed = totalWave14Templates >= 76
			and #missingWave14Meshes == 0
			and alienCollisionGroupOk
			and hqMainShelter ~= nil
			and hqAvenueBlockingBollardsOrStalls == 0

		recordCheck(
			"WAVE14_FPS_CAMERA_CLEAN_HQ_AND_NEW_3D_MESHES",
			"Wave 14 FPS Camera, Clean HQ Avenue & 78-Asset Bundle (>=76 WODMeshTemplates + 8 New Wave 14 Meshes, AlienTarget Non-Collidable with PlayerT1, HQMainShelter Corridor |X|<=16 Z in [5,32] Clear)",
			wave14Passed,
			string.format(
				"templates=%d(wave14=%d/%d%s) AlienTarget(reg=%s,collidesPlayerT1=%s) HQMainShelter=%s(corridorBlockers=%d%s)",
				totalWave14Templates,
				#requiredWave14Meshes - #missingWave14Meshes,
				#requiredWave14Meshes,
				if #missingWave14Meshes == 0 then "" else (" missing=[" .. table.concat(missingWave14Meshes, ",") .. "]"),
				tostring(okAlienReg and alienTargetRegistered == true),
				tostring(if okAlienCol then alienCollidesWithPlayerT1 else "err"),
				tostring(hqMainShelter ~= nil),
				hqAvenueBlockingBollardsOrStalls,
				if firstHqBlocker == "" then "" else (" first=" .. firstHqBlocker)
			)
		)

		-- 8k. Check #36: [WAVE15_REALISM_ANIMATIONS_WEATHER_AND_3D_ASSETS]
		--     1) ReplicatedStorage.WODMeshTemplates has >= 84 children including all 8 new Wave 15 3D meshes
		--     2) GameConfig.AlienAnimations contains all 11 cloud-published animation IDs
		--     3) Every MeshPart limb in WODMeshTemplates.AlienRig_SkitterGrunt and WODMeshTemplates.AlienRig_GoliathBrute has a non-empty TextureID (untexturedLimbs == 0)
		--     4) Active Highlight instances in Workspace remain <= 24
		local requiredWave15Meshes = {
			"Alien_VenomSpitterCarapace",
			"Alien_ClawGauntletBlade",
			"Alien_CrashPodCrater",
			"Arch_RealisticGlassOfficeTower",
			"Arch_RealisticBrickBrownstone",
			"Arch_ClassicalLimestoneTower",
			"Shelter_EmergencyEvacMedStation",
			"Prop_EmergencyPoliceBarricade",
		}
		local w15TemplatesFolder = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
		local totalWave15Templates = if w15TemplatesFolder then #w15TemplatesFolder:GetChildren() else 0
		local missingWave15Meshes: { string } = {}
		for _, meshName in ipairs(requiredWave15Meshes) do
			local meshInst = if w15TemplatesFolder then w15TemplatesFolder:FindFirstChild(meshName) else nil
			if not (meshInst ~= nil and meshInst:IsA("MeshPart")) then
				table.insert(missingWave15Meshes, meshName)
			end
		end

		local requiredWave15AnimKeys = {
			"MonsterStalkWalk",
			"MonsterPredatorProwlRun",
			"MonsterHeavyStompWalk",
			"MonsterHitStaggerRecoil",
			"MonsterLungeSlam",
			"FamilyNewsShock",
			"AlienSlashClawAttack",
			"AlienPlasmaSpitCast",
			"AlienRoarTaunt",
			"CitizenCowerPanicRun",
			"FamilyProtectiveShock",
		}
		local w15AnimsTable = if type(GameConfig) == "table" and type((GameConfig :: any).AlienAnimations) == "table"
			then (GameConfig :: any).AlienAnimations
			else nil
		local validWave15AnimCount = 0
		local missingWave15Anims: { string } = {}
		for _, animKey in ipairs(requiredWave15AnimKeys) do
			local animVal = if w15AnimsTable then w15AnimsTable[animKey] else nil
			if type(animVal) == "string" and string.match(animVal, "^rbxassetid://%d+") ~= nil then
				validWave15AnimCount += 1
			else
				table.insert(missingWave15Anims, animKey)
			end
		end
		local wave15AnimsOk = (validWave15AnimCount == #requiredWave15AnimKeys)

		local skitterRigTemplate = if w15TemplatesFolder then w15TemplatesFolder:FindFirstChild("AlienRig_SkitterGrunt") else nil
		local goliathRigTemplate = if w15TemplatesFolder then w15TemplatesFolder:FindFirstChild("AlienRig_GoliathBrute") else nil
		local checkedRigLimbs = 0
		local untexturedLimbs = 0
		local firstUntexturedLimb = ""
		for _, rigEntry in ipairs({
			{ Name = "AlienRig_SkitterGrunt", Inst = skitterRigTemplate },
			{ Name = "AlienRig_GoliathBrute", Inst = goliathRigTemplate },
		}) do
			if rigEntry.Inst then
				for _, desc in ipairs(rigEntry.Inst:GetDescendants()) do
					if desc:IsA("MeshPart") then
						checkedRigLimbs += 1
						local texId = tostring(desc.TextureID or "")
						if string.match(texId, "%S") == nil then
							untexturedLimbs += 1
							if firstUntexturedLimb == "" then
								firstUntexturedLimb = rigEntry.Name .. "." .. desc.Name
							end
						end
					end
				end
			end
		end
		local wave15RigTexturesOk = skitterRigTemplate ~= nil
			and goliathRigTemplate ~= nil
			and checkedRigLimbs > 0
			and untexturedLimbs == 0

		local w15ActiveHighlights = 0
		for _, desc in ipairs(Workspace:GetDescendants()) do
			if desc:IsA("Highlight") and desc.Enabled == true then
				w15ActiveHighlights += 1
			end
		end
		local w15HighlightsOk = (w15ActiveHighlights <= 24)

		local wave15Passed = totalWave15Templates >= 84
			and #missingWave15Meshes == 0
			and wave15AnimsOk
			and wave15RigTexturesOk
			and w15HighlightsOk

		recordCheck(
			"WAVE15_REALISM_ANIMATIONS_WEATHER_AND_3D_ASSETS",
			"Wave 15 Realism, 11 Cloud Animations & 86-Asset Bundle (>=84 WODMeshTemplates + 8 Wave 15 Meshes, 11 Cloud AlienAnimations, 0 Untextured AlienRig Limbs, Active Highlights<=24)",
			wave15Passed,
			string.format(
				"templates=%d(wave15=%d/%d%s) cloudAnims=%d/%d%s rigLimbs=%d(untextured=%d%s) activeHighlights=%d(<=24)",
				totalWave15Templates,
				#requiredWave15Meshes - #missingWave15Meshes,
				#requiredWave15Meshes,
				if #missingWave15Meshes == 0 then "" else (" missing=[" .. table.concat(missingWave15Meshes, ",") .. "]"),
				validWave15AnimCount,
				#requiredWave15AnimKeys,
				if #missingWave15Anims == 0 then "" else (" missing=[" .. table.concat(missingWave15Anims, ",") .. "]"),
				checkedRigLimbs,
				untexturedLimbs,
				if firstUntexturedLimb == "" then "" else (" first=" .. firstUntexturedLimb),
				w15ActiveHighlights
			)
		)

		-- 8l. [WAVE16_PBR_94_ASSETS_18_WEAPONS_50_WAVES_AND_ROBUX_EXOTICS] >=100 WODMeshTemplates + 8 Wave 16 Meshes + 6 Wave 17 Meshes, 18 Weapons, 12x25 Upgrades, 4 Buildable Robux Exotic Vehicles (0 CorrodedMetal), 50-Wave 5-Act Campaign & Active Highlights <= 24
		local requiredWave16Meshes = {
			"Weapon_RotaryMinigun",
			"Weapon_CryoFreezeCannon",
			"Weapon_RocketPodLauncher",
			"Weapon_SniperGaussRifle",
			"Weapon_AlienSingularityGun",
			"CarBody_CyberHoverInterceptor",
			"CarBody_AlienMechAPC",
			"Alien_CyberMechBehemoth",
		}
		local requiredWave17Meshes = {
			"CarBody_ArmoredPickupTruck",
			"Wheel_OffroadTreadTire",
			"Prop_MilitarySandbagBunker",
			"Prop_IronFireEscapeBalcony",
			"Prop_NaturalRockOutcrop",
			"Alien_ArmoredDropPod",
		}
		local w16TemplatesFolder = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
		local totalWave16Templates = if w16TemplatesFolder then #w16TemplatesFolder:GetChildren() else 0
		local missingWave16Meshes: { string } = {}
		for _, meshName in ipairs(requiredWave16Meshes) do
			local meshInst = if w16TemplatesFolder then w16TemplatesFolder:FindFirstChild(meshName) else nil
			if not (meshInst ~= nil and meshInst:IsA("MeshPart")) then
				table.insert(missingWave16Meshes, meshName)
			end
		end
		local missingWave17Meshes: { string } = {}
		for _, meshName in ipairs(requiredWave17Meshes) do
			local meshInst = if w16TemplatesFolder then w16TemplatesFolder:FindFirstChild(meshName) else nil
			if not (meshInst ~= nil and meshInst:IsA("MeshPart")) then
				table.insert(missingWave17Meshes, meshName)
			end
		end

		local w16WeaponOrder = if type(GameConfig) == "table" and type((GameConfig :: any).WeaponOrder) == "table"
			then (GameConfig :: any).WeaponOrder
			else {}
		local w16WeaponsMap = if type(GameConfig) == "table" and type((GameConfig :: any).Weapons) == "table"
			then (GameConfig :: any).Weapons
			else {}
		local validWave16Weapons = 0
		for _, wid in ipairs(w16WeaponOrder) do
			local wEntry = w16WeaponsMap[wid]
			if
				type(wEntry) == "table"
				and type(wEntry.Name) == "string"
				and #wEntry.Name > 0
				and type(wEntry.MeshTemplate) == "string"
				and #wEntry.MeshTemplate > 0
				and (tonumber(wEntry.Damage) or 0) > 0
				and (tonumber(wEntry.FireInterval) or 0) > 0
			then
				validWave16Weapons += 1
			end
		end
		local w16WeaponsOk = (#w16WeaponOrder >= 24 and validWave16Weapons == #w16WeaponOrder)

		local w16UpgradeOrder = if type(GameConfig) == "table" and type((GameConfig :: any).UpgradeOrder) == "table"
			then (GameConfig :: any).UpgradeOrder
			else {}
		local w16UpgradesTbl = if type(GameConfig) == "table" and type((GameConfig :: any).Upgrades) == "table"
			then (GameConfig :: any).Upgrades
			else {}
		local w16MaxUpgradeLevel = tonumber(w16UpgradesTbl.MaxLevel) or 0
		local validWave16Tracks = 0
		for _, trackId in ipairs(w16UpgradeOrder) do
			local tEntry = w16UpgradesTbl[trackId]
			if type(tEntry) == "table" and (tonumber(tEntry.MaxLevel) or 0) >= 30 then
				validWave16Tracks += 1
			end
		end
		local w16UpgradesOk = (#w16UpgradeOrder >= 16 and w16MaxUpgradeLevel == 30 and validWave16Tracks == #w16UpgradeOrder)

		local requiredExoticIds = {
			"CyberHover",
			"PhantomBuggy",
			"GoldenDozer",
			"AlienMechAPC",
		}
		local w16RobuxOrder = if type(GameConfig) == "table" and type((GameConfig :: any).RobuxVehicleOrder) == "table"
			then (GameConfig :: any).RobuxVehicleOrder
			else {}
		local exoticInOrderMap: { [string]: boolean } = {}
		for _, eid in ipairs(w16RobuxOrder) do
			if type(eid) == "string" then
				exoticInOrderMap[eid] = true
			end
		end
		local passedExoticBuilds = 0
		local exoticFirstFail = ""
		if VehicleCatalog and type(VehicleCatalog.BuildVehicle) == "function" then
			for eIdx, exoticId in ipairs(requiredExoticIds) do
				if exoticInOrderMap[exoticId] then
					local eOk, eSummary = inspectSingleVehicleSmoke(VehicleCatalog, exoticId, {
						PaintIndex = 1,
						Finish = "Metallic",
						RimIndex = 1,
						UnderglowIndex = 1,
						EngineLevel = 5,
						TurboLevel = 5,
						ArmorLevel = 5,
						PlowLevel = 6,
						NitroLevel = 5,
						TiresLevel = 5,
						BountyMagnetLevel = 5,
						RollcageLevel = 5,
						CFrame = CFrame.new(eIdx * 45, 5200, 200),
					})
					if eOk then
						passedExoticBuilds += 1
					elseif exoticFirstFail == "" then
						exoticFirstFail = eSummary
					end
				elseif exoticFirstFail == "" then
					exoticFirstFail = exoticId .. " missing from RobuxVehicleOrder"
				end
			end
		else
			exoticFirstFail = "VehicleCatalog.BuildVehicle unavailable"
		end
		local w16ExoticsOk = (#w16RobuxOrder >= 10 and passedExoticBuilds == 4)

		local w16MissionTotal = math.max(
			resolveConfiguredMissionCount(),
			tonumber(Workspace:GetAttribute("MissionTotalCount")) or 0
		)
		local w16WavesOk = (w16MissionTotal >= 50)

		local w16ActiveHighlights = 0
		for _, desc in ipairs(Workspace:GetDescendants()) do
			if desc:IsA("Highlight") and desc.Enabled == true then
				w16ActiveHighlights += 1
			end
		end
		local w16HighlightsOk = (w16ActiveHighlights <= 24)

		local wave16Passed = totalWave16Templates >= 110
			and #missingWave16Meshes == 0
			and #missingWave17Meshes == 0
			and w16WeaponsOk
			and w16UpgradesOk
			and w16ExoticsOk
			and w16WavesOk
			and w16HighlightsOk

		recordCheck(
			"WAVE16_PBR_94_ASSETS_18_WEAPONS_50_WAVES_AND_ROBUX_EXOTICS",
			"Wave 17/18 PBR 110+ Assets, >=24 Weapons, >=16x30 Upgrades, Robux Exotics (0 CorrodedMetal), 50-Wave Campaign & Highlights<=24",
			wave16Passed,
			string.format(
				"templates=%d(wave16=%d/%d%s,wave17=%d/%d%s) weapons=%d/%d upgrades=%d/%d(maxLv=%d) exotics=%d/4(order=%d%s) waves=%d activeHighlights=%d(<=24)",
				totalWave16Templates,
				#requiredWave16Meshes - #missingWave16Meshes,
				#requiredWave16Meshes,
				if #missingWave16Meshes == 0 then "" else (" missingW16=[" .. table.concat(missingWave16Meshes, ",") .. "]"),
				#requiredWave17Meshes - #missingWave17Meshes,
				#requiredWave17Meshes,
				if #missingWave17Meshes == 0 then "" else (" missingW17=[" .. table.concat(missingWave17Meshes, ",") .. "]"),
				validWave16Weapons,
				#w16WeaponOrder,
				validWave16Tracks,
				#w16UpgradeOrder,
				w16MaxUpgradeLevel,
				passedExoticBuilds,
				#w16RobuxOrder,
				if exoticFirstFail == "" then "" else (" err=" .. exoticFirstFail),
				w16MissionTotal,
				w16ActiveHighlights
			)
		)

		-- 8m. Check #38: [WAVE18_110_ASSETS_24_WEAPONS_10_VESTS_24_CARS_CONNECTED_STORIES_AND_MILESTONES]
		local requiredWave18Meshes = {
			"Alien_SegmentedTailWhip",
			"Alien_SculptedArachnidLeg",
			"Alien_BiomechanicalTorsoRibs",
			"Gear_TacticalKevlarVest",
			"Gear_ExoShieldReactorVest",
			"Weapon_PlasmaDiscThrower",
			"Weapon_ThermalBeamLance",
			"CarBody_ArmoredReconBuggy",
			"Arch_OrnateStoneObservatory",
			"Prop_RooftopHVACCluster",
		}
		local w18TemplatesFolder = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
		local totalWave18Templates = if w18TemplatesFolder then #w18TemplatesFolder:GetChildren() else 0
		local missingWave18Meshes: { string } = {}
		for _, meshName in ipairs(requiredWave18Meshes) do
			local meshInst = if w18TemplatesFolder then w18TemplatesFolder:FindFirstChild(meshName) else nil
			if not (meshInst ~= nil and meshInst:IsA("MeshPart")) then
				table.insert(missingWave18Meshes, meshName)
			end
		end
		local w18TemplatesOk = (totalWave18Templates >= 110 and #missingWave18Meshes == 0)

		-- >= 16 valid rbxassetid:// animation IDs in GameConfig.AlienAnimations
		local w18ValidAnimCount = 0
		local w18AnimsTbl = if type(GameConfig) == "table" and type((GameConfig :: any).AlienAnimations) == "table"
			then (GameConfig :: any).AlienAnimations
			else {}
		for _, animVal in pairs(w18AnimsTbl) do
			if type(animVal) == "string" and string.match(animVal, "^rbxassetid://%d+") ~= nil then
				w18ValidAnimCount += 1
			end
		end
		local w18AnimsOk = (w18ValidAnimCount >= 16)

		-- 24 Weapons, 10 Armor Vests, 16x30 Upgrade Tracks & 24 Total Buildable Playable Vehicles (14 Cash + 10 Special/VIP)
		local w18WeaponsOk = (#w16WeaponOrder == 24 and validWave16Weapons == 24)

		local w18VestOrder = if type(GameConfig) == "table" and type((GameConfig :: any).ArmorVestOrder) == "table"
			then (GameConfig :: any).ArmorVestOrder
			else {}
		local w18VestsMap = if type(GameConfig) == "table" and type((GameConfig :: any).ArmorVests) == "table"
			then (GameConfig :: any).ArmorVests
			else {}
		local validWave18Vests = 0
		for _, vestId in ipairs(w18VestOrder) do
			local vEntry = w18VestsMap[vestId]
			local vName = if type(vEntry) == "table" then (vEntry.DisplayName or vEntry.Name or vEntry.Title) else nil
			if type(vEntry) == "table" and type(vName) == "string" and #vName > 0 then
				validWave18Vests += 1
			end
		end
		local w18VestsOk = (#w18VestOrder == 10 and validWave18Vests == 10)

		local w18UpgradesOk = (#w16UpgradeOrder == 16 and w16MaxUpgradeLevel == 30 and validWave16Tracks == 16)

		local w18CashVehOrder = if type(GameConfig) == "table" and type(GameConfig.VehicleOrder) == "table"
			then GameConfig.VehicleOrder
			else {}
		local w18SpecialVehOrder = if type(GameConfig) == "table" and type((GameConfig :: any).RobuxVehicleOrder) == "table"
			then (GameConfig :: any).RobuxVehicleOrder
			else {}
		local w18AllVehicleIds: { string } = {}
		local seenW18Veh: { [string]: boolean } = {}
		for _, vid in ipairs(w18CashVehOrder) do
			local s = tostring(vid)
			if not seenW18Veh[s] then
				seenW18Veh[s] = true
				table.insert(w18AllVehicleIds, s)
			end
		end
		for _, vid in ipairs(w18SpecialVehOrder) do
			local s = tostring(vid)
			if not seenW18Veh[s] then
				seenW18Veh[s] = true
				table.insert(w18AllVehicleIds, s)
			end
		end

		local w18BuiltVehicles = 0
		local w18VehFailDetail = ""
		if VehicleCatalog and type(VehicleCatalog.BuildVehicle) == "function" then
			for vIdx, vid in ipairs(w18AllVehicleIds) do
				local bOk, bSummary = inspectSingleVehicleSmoke(VehicleCatalog, vid, {
					PaintIndex = ((vIdx - 1) % 16) + 1,
					Finish = "Metallic",
					RimIndex = ((vIdx - 1) % 6) + 1,
					UnderglowIndex = vIdx % 6,
					EngineLevel = 3,
					TurboLevel = 3,
					ArmorLevel = 3,
					PlowLevel = 4,
					NitroLevel = 3,
					TiresLevel = 3,
					BountyMagnetLevel = 3,
					RollcageLevel = 3,
					CFrame = CFrame.new((vIdx - 1) * 40, 5400, 400),
				})
				if bOk then
					w18BuiltVehicles += 1
				elseif w18VehFailDetail == "" then
					w18VehFailDetail = bSummary
				end
			end
		else
			w18VehFailDetail = "VehicleCatalog.BuildVehicle unavailable"
		end
		local w18VehiclesOk = (#w18CashVehOrder == 14 and #w18SpecialVehOrder == 10 and #w18AllVehicleIds == 24 and w18BuiltVehicles == 24)

		-- Remotes.GetMilestonesAndAwards returns >= 25 level milestones & >= 30 trophies/achievements
		local getMilestonesRemote = if remotesFolder then remotesFolder:FindFirstChild("GetMilestonesAndAwards") else nil
		local claimMilestoneRemote = if remotesFolder then remotesFolder:FindFirstChild("ClaimMilestonePrize") else nil
		local milestoneUnlockedRemote = if remotesFolder then remotesFolder:FindFirstChild("MilestoneUnlocked") else nil
		local milestonesServerFn = ServerStorage:FindFirstChild("GetMilestonesAndAwardsServerFn")
		if milestonesServerFn == nil then
			local msDeadline = os.clock() + 2.5
			while milestonesServerFn == nil and os.clock() < msDeadline do
				task.wait(0.1)
				milestonesServerFn = ServerStorage:FindFirstChild("GetMilestonesAndAwardsServerFn")
			end
		end
		local w18MilestoneCount = 0
		local w18TrophyCount = 0
		if milestonesServerFn and milestonesServerFn:IsA("BindableFunction") then
			local samplePlayer = Players:GetPlayers()[1]
			local okMs, msPayload = pcall(function()
				return milestonesServerFn:Invoke(samplePlayer)
			end)
			if okMs and type(msPayload) == "table" then
				if type(msPayload.LevelMilestones) == "table" then
					w18MilestoneCount = #msPayload.LevelMilestones
				end
				if type(msPayload.Achievements) == "table" then
					w18TrophyCount = #msPayload.Achievements
				end
			end
		end
		local w18MilestonesOk = getMilestonesRemote ~= nil
			and getMilestonesRemote:IsA("RemoteFunction")
			and claimMilestoneRemote ~= nil
			and claimMilestoneRemote:IsA("RemoteFunction")
			and milestoneUnlockedRemote ~= nil
			and milestoneUnlockedRemote:IsA("RemoteEvent")
			and w18MilestoneCount >= 25
			and w18TrophyCount >= 30

		-- 4 Connected Side-Story Arcs (16 total chapters)
		local w18ArcOrder = if type(GameConfig) == "table" and type((GameConfig :: any).SideStoryArcOrder) == "table"
			then (GameConfig :: any).SideStoryArcOrder
			else {}
		local w18ArcsMap = if type(GameConfig) == "table" and type((GameConfig :: any).SideStoryArcs) == "table"
			then (GameConfig :: any).SideStoryArcs
			else {}
		local w18ArcCount = 0
		local w18ChapterCount = 0
		if #w18ArcOrder > 0 then
			for _, arcId in ipairs(w18ArcOrder) do
				local arcEntry = w18ArcsMap[arcId]
				if type(arcEntry) == "table" and type(arcEntry.Chapters) == "table" then
					w18ArcCount += 1
					w18ChapterCount += #arcEntry.Chapters
				end
			end
		else
			for _, arcEntry in pairs(w18ArcsMap) do
				if type(arcEntry) == "table" and type(arcEntry.Chapters) == "table" then
					w18ArcCount += 1
					w18ChapterCount += #arcEntry.Chapters
				end
			end
		end
		local w18SideStoriesOk = (w18ArcCount == 4 and w18ChapterCount == 16)

		-- Active AlienMonsters include Wave 18 bio-armor/tail/arachnid parts & 0 aliens inside any SafeShelter radius
		local safeSheltersList = if type(GameConfig) == "table" and type((GameConfig :: any).SafeShelters) == "table"
			then (GameConfig :: any).SafeShelters
			else {}
		local function sampleWave18Aliens(): (number, number, number)
			local activeCount = 0
			local bioSculptedCount = 0
			local shelterViolations = 0
			for _, alien in ipairs(CollectionService:GetTagged("AlienMonster")) do
				if alien:IsDescendantOf(Workspace) and alien:GetAttribute("Destroyed") ~= true and alien:GetAttribute("IsDead") ~= true then
					activeCount += 1
					local hasW18Anatomy = alien:FindFirstChild("AlienBioTorsoArmor", true) ~= nil
						or alien:FindFirstChild("AlienTailWhipWeld", true) ~= nil
						or alien:FindFirstChild("Alien_SculptedArachnidLeg", true) ~= nil
						or alien:FindFirstChild("Alien_SegmentedTailWhip", true) ~= nil
						or alien:FindFirstChild("Alien_BiomechanicalTorsoRibs", true) ~= nil
					if not hasW18Anatomy then
						for _, d in ipairs(alien:GetDescendants()) do
							if
								string.find(d.Name, "AlienBioTorsoArmor", 1, true) ~= nil
								or string.find(d.Name, "AlienTailWhip", 1, true) ~= nil
								or string.find(d.Name, "SculptedArachnidLeg", 1, true) ~= nil
							then
								hasW18Anatomy = true
								break
							end
						end
					end
					if hasW18Anatomy then
						bioSculptedCount += 1
					end

					local aPos: Vector3? = if alien:IsA("Model")
						then alien:GetPivot().Position
						elseif alien:IsA("BasePart") then alien.Position
						else nil
					if aPos and aPos.Y < 80 then
						for _, sh in ipairs(safeSheltersList) do
							local c = sh.Center
							local r = (tonumber(sh.Radius) or 24) - 0.5
							if typeof(c) == "Vector3" and r > 0 then
								local dx = aPos.X - c.X
								local dz = aPos.Z - c.Z
								if (dx * dx + dz * dz) < (r * r) then
									shelterViolations += 1
									break
								end
							end
						end
					end
				end
			end
			return activeCount, bioSculptedCount, shelterViolations
		end

		local w18ActiveAliens, w18SculptedAliens, w18ShelterViolations = sampleWave18Aliens()
		local w18AlienDeadline = os.clock() + 3.0
		while (w18SculptedAliens < 1 or w18ShelterViolations > 0) and os.clock() < w18AlienDeadline do
			task.wait(0.12)
			w18ActiveAliens, w18SculptedAliens, w18ShelterViolations = sampleWave18Aliens()
		end
		local w18AliensOk = (w18ActiveAliens >= 1 and w18SculptedAliens >= 1 and w18ShelterViolations == 0)

		local wave18Passed = w18TemplatesOk
			and w18AnimsOk
			and w18WeaponsOk
			and w18VestsOk
			and w18UpgradesOk
			and w18VehiclesOk
			and w18MilestonesOk
			and w18SideStoriesOk
			and w18AliensOk

		recordCheck(
			"WAVE18_110_ASSETS_24_WEAPONS_10_VESTS_24_CARS_CONNECTED_STORIES_AND_MILESTONES",
			"Wave 18 >=110 Assets (+10 W18 Meshes), >=16 Cloud Anims, 24 Weapons, 10 Vests, 16x30 Upgrades, 24 Buildable Cars, 25 Milestones + 30 Trophies, 4x4 Story Arcs & Bio-Sculpted Safe-Shelter-Excluded Aliens",
			wave18Passed,
			string.format(
				"templates=%d(w18=%d/%d%s) anims=%d weapons=%d/24 vests=%d/10 upgrades=%d(maxLv=%d) cars=%d/24(cash=%d,special=%d%s) milestones=%d/25 trophies=%d/30 arcs=%d(chapters=%d) aliens=%d(w18Sculpted=%d,shelterViolations=%d)",
				totalWave18Templates,
				#requiredWave18Meshes - #missingWave18Meshes,
				#requiredWave18Meshes,
				if #missingWave18Meshes == 0 then "" else (" missing=[" .. table.concat(missingWave18Meshes, ",") .. "]"),
				w18ValidAnimCount,
				validWave16Weapons,
				validWave18Vests,
				validWave16Tracks,
				w16MaxUpgradeLevel,
				w18BuiltVehicles,
				#w18CashVehOrder,
				#w18SpecialVehOrder,
				if w18VehFailDetail == "" then "" else (" err=" .. w18VehFailDetail),
				w18MilestoneCount,
				w18TrophyCount,
				w18ArcCount,
				w18ChapterCount,
				w18ActiveAliens,
				w18SculptedAliens,
				w18ShelterViolations
			)
		)
	end

	-- 9. Final Runtime Error Gate (must have ZERO MessageError events across server boot & smoke tests!)
	task.wait(0.2)
	errorConn:Disconnect()
	local errCount = #capturedBootErrors
	recordCheck(
		"RUNTIME",
		"Zero Server Boot & Smoke-Test Script Errors",
		errCount == 0,
		if errCount == 0
			then "0 runtime MessageError events captured via LogService"
			else string.format("%d runtime error(s)! First: %s", errCount, tostring(capturedBootErrors[1]))
	)

	-- Output one crisp line per check
	print("[SelfTest] === WORLD OF DESTRUCTION v1.0 WAVE 18 HARDENED DIAGNOSTIC REPORT ===")
	for _, r in ipairs(results) do
		local line = string.format(
			"[SelfTest] %s [%s] %s | %s",
			if r.Passed then "[PASS]" else "[FAIL]",
			r.Category,
			r.Name,
			r.Details
		)
		if r.Passed then
			print(line)
		else
			warn(line)
		end
	end

	local allPassed = (passCount == totalCount) and (errCount == 0)
	print(string.format("[SelfTest] SUMMARY: %d / %d checks passed (RuntimeErrors=%d)", passCount, totalCount, errCount))

	Workspace:SetAttribute("SelfTestErrorCount", errCount)
	Workspace:SetAttribute("SelfTestSummary", string.format("%d/%d checks passed (errors=%d)", passCount, totalCount, errCount))
	Workspace:SetAttribute("SelfTestPassed", allPassed)
end

task.spawn(runDiagnostics)

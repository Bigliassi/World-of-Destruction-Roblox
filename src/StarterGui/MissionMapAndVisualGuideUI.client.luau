--!strict
--[[
	MissionMapAndVisualGuideUI.client.luau
	World of Destruction (Roblox)

	3-Layer Unmistakable 3D Navigation & Target Marker System + [M] 10-Mission Tactical Map:
	  1. LAYER 1 -- Sleek 3D Mesh Overhead Navigation Arrow Above Vehicle ONLY (WODOverheadCompassArrow):
	     - Shown ONLY while driving a vehicle and dist > 45 studs (hidden on foot so ground chevrons lead
	       cleanly from the player's feet without floating behind the top-center WAVE N HUD pill).
	     - Styled in sleek semi-translucent SmoothPlastic cyan/emerald (Transparency = 0.22).
	  2. LAYER 2 -- Continuous 8-Chevron Curved Road Path (groundChevrons, 8 Pairs):
	     - Fast Enum.RaycastFilterType.Include road surface raycast cache targeting { LeoCity.Roads, LeoCity.GroundSlabs },
	       re-raycasting ONLY when the player moves > 1.2 studs or turns > 3 degrees.
	  3. LAYER 3 -- Unmistakable 3D Target Beacon Over the Exact Objective (WODExactTargetBeacon).
	  4. [M] "DEFENSE MAP" 10-Wave Leo's City Alien Invasion Defense Map Modal:
	     - All 10 cohesive Alien Invasion Defense waves (W1..W10), 22x22px de-overlapped Safe Shelter pins,
	       and GO > GPS + nearest Safe Shelter fast-travel.
]]

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local Shared = ReplicatedStorage:WaitForChild("Shared", 10)
local GameConfig: any = nil
local Remotes: any = nil
if Shared then
	local gcMod = Shared:FindFirstChild("GameConfig")
	if gcMod and gcMod:IsA("ModuleScript") then
		local ok, mod = pcall(require, gcMod)
		if ok then
			GameConfig = mod
		end
	end
	local remMod = Shared:FindFirstChild("Remotes")
	if remMod and remMod:IsA("ModuleScript") then
		local okR, rMod = pcall(require, remMod)
		if okR then
			Remotes = rMod
		end
	end
end

-- Destroy any leftover legacy ScreenGuis
for _, oldGuiName in ipairs({ "WODMissionMapAndVisualGuideGui", "WODMapModalGui", "WODEdgeIndicatorGui" }) do
	local old = playerGui:FindFirstChild(oldGuiName)
	if old then
		old:Destroy()
	end
end

--------------------------------------------------------------------------------
-- AAA High-Contrast Matte-Obsidian, Cool-Slate & Warm-Amber Palette
--------------------------------------------------------------------------------
local COL_BACKDROP = Color3.fromRGB(4, 6, 10)
local COL_SLATE = Color3.fromRGB(11, 14, 20) -- #0B0E14 Matte-Obsidian
local COL_CARD = Color3.fromRGB(20, 26, 36) -- #141A24 Elevated-Slate
local COL_STEEL = Color3.fromRGB(40, 50, 68) -- #283244 Cool-Slate
local COL_TEXT = Color3.fromRGB(248, 250, 252) -- #F8FAFC Pure-White
local COL_MUTED = Color3.fromRGB(148, 163, 184) -- #94A3B8 Cool-Silver
local COL_AMBER = Color3.fromRGB(245, 158, 11) -- #F59E0B Warm-Amber CTA
local COL_TACTICAL_AMBER = Color3.fromRGB(235, 162, 42) -- Grounded 3D Path Amber
local COL_TACTICAL_AMBER_HI = Color3.fromRGB(248, 184, 72)
local COL_EMERALD = Color3.fromRGB(16, 185, 129) -- #10B981 Shelter / Cleared
local COL_EMERALD_HI = Color3.fromRGB(110, 231, 183)
local COL_CRIMSON_TARGET = Color3.fromRGB(239, 68, 68) -- #EF4444 Enemy Threat
local COL_GOLD_SIDE = Color3.fromRGB(245, 158, 11)
local COL_VIOLET_SIDE = Color3.fromRGB(148, 163, 184)
local COL_CYAN_EXOTIC = Color3.fromRGB(96, 165, 250)
local COL_CYAN_EXOTIC_HI = Color3.fromRGB(191, 219, 254)

local function formatShortRewardMoney(amount: number): string
	local v = math.max(0, math.floor(amount + 0.5))
	if v >= 1000000 then
		return string.format("+$%.1fM", v / 1000000)
	elseif v >= 1000 then
		local k = v / 1000
		if math.abs(k - math.floor(k + 0.5)) < 0.05 then
			return string.format("+$%dK", math.floor(k + 0.5))
		end
		return string.format("+$%.1fK", k)
	end
	return "+$" .. tostring(v)
end

-- Live Optional Side Mission, Tiered Spacecraft Raid & Heroic Civic State Cache
type RaidTeleporterMapPinUI = {
	halo: Frame,
	btn: TextButton,
	tag: TextLabel,
	worldPos: Vector3?,
}
type CivicRescueMapPinUI = {
	btn: TextButton,
	stroke: UIStroke,
	icon: Frame,
	tag: TextLabel,
	tagStroke: UIStroke,
	worldPos: Vector3?,
}

local liveSideMission = {
	remoteActive = nil :: boolean?,
	remotePos = nil :: Vector3?,
	remoteTitle = "",
	remoteCash = nil :: number?,
	remoteCores = nil :: number?,
	raidViolationColor = Color3.fromRGB(168, 85, 247),
	raidVioletHi = Color3.fromRGB(221, 214, 254),
	civicCyan = Color3.fromRGB(34, 211, 238),
	civicAmber = Color3.fromRGB(251, 146, 60),
	raidPinPool = {} :: { RaidTeleporterMapPinUI },
	civicPinPool = {} :: { CivicRescueMapPinUI },
	onDynamicPinActivated = nil :: ((Vector3) -> ())?,
	isInsideSpaceship = function(): boolean
		return (player:GetAttribute("AbductedInSpaceship") == true)
			or (player:GetAttribute("InsideAlienSpaceship") == true)
	end,
	isShelterObjective = function(): boolean
		return false
	end,
	resolveGuideVerb = function(): string
		return "FIGHT"
	end,
}

local function readSideMissionInfo(): (boolean, Vector3?, string, number, number)
	local attrActive = player:GetAttribute("SideMissionActive")
	if attrActive == nil then
		attrActive = Workspace:GetAttribute("SideMissionActive")
	end
	local isActive = if type(attrActive) == "boolean"
		then attrActive
		elseif liveSideMission.remoteActive ~= nil then liveSideMission.remoteActive
		else false

	local rawPos = player:GetAttribute("SideMissionWorldPos")
		or player:GetAttribute("SideMissionPos")
		or Workspace:GetAttribute("SideMissionWorldPos")
		or Workspace:GetAttribute("SideMissionPos")
		or liveSideMission.remotePos
	local worldPos: Vector3? = if typeof(rawPos) == "Vector3" then rawPos else nil
	if not isActive or worldPos == nil then
		return false, nil, "EGG NEST", 3500, 15
	end

	local rawTitle = tostring(
		player:GetAttribute("SideMissionShortTitle")
			or player:GetAttribute("SideMissionTitle")
			or player:GetAttribute("SideMissionType")
			or Workspace:GetAttribute("SideMissionShortTitle")
			or Workspace:GetAttribute("SideMissionTitle")
			or Workspace:GetAttribute("SideMissionType")
			or liveSideMission.remoteTitle
			or "EGG NEST"
	)
	local up = string.upper((string.gsub(rawTitle, "[^\32-\126]", "")))
	up = string.gsub(up, "^SIDE%s*MISSION%s*[:%-|]*%s*", "")
	up = string.gsub(up, "^SIDE%s*[:%-|]*%s*", "")
	up = string.gsub(up, "^PURGE%s+", "")
	up = string.gsub(up, "^CLEAR%s+", "")
	up = string.gsub(up, "^DESTROY%s+", "")
	up = string.gsub(up, "^RESCUE%s+", "")
	up = string.gsub(up, "^DEFEND%s+", "")
	up = string.gsub(up, "^SECURE%s+", "")
	up = string.gsub(up, "%s+", " ")
	up = string.gsub(up, "^%s+", "")
	up = string.gsub(up, "%s+$", "")
	if #up > 14 then
		local w1, w2 = string.match(up, "^(%S+)%s+(%S+)")
		if w1 and w2 and (#w1 + 1 + #w2) <= 14 then
			up = w1 .. " " .. w2
		elseif w1 then
			up = string.sub(w1, 1, 14)
		else
			up = string.sub(up, 1, 14)
		end
	end
	if up == "" then
		up = "EGG NEST"
	end

	local cashReward = tonumber(
		player:GetAttribute("SideMissionCashReward")
			or player:GetAttribute("SideMissionRewardCash")
			or player:GetAttribute("SideMissionReward")
			or Workspace:GetAttribute("SideMissionCashReward")
			or Workspace:GetAttribute("SideMissionReward")
			or liveSideMission.remoteCash
	) or 3500
	local coreReward = tonumber(
		player:GetAttribute("SideMissionCoreReward")
			or player:GetAttribute("SideMissionCores")
			or Workspace:GetAttribute("SideMissionCoreReward")
			or Workspace:GetAttribute("SideMissionCores")
			or liveSideMission.remoteCores
	) or 15

	return true, worldPos, up, math.max(0, math.floor(cashReward)), math.max(0, math.floor(coreReward))
end

-- Grounded Warm Tactical Amber & Threat Step Color Modes (Zero Neon Rainbow):
local COL_MODE_GOLD = COL_TACTICAL_AMBER
local COL_MODE_BOSS = COL_CRIMSON_TARGET
local COL_MODE_BOSS_HI = Color3.fromRGB(248, 113, 113)
local COL_MODE_GREEN = COL_AMBER
local COL_MODE_GREEN_HI = Color3.fromRGB(251, 191, 36)

local STARTER_CHUTE_CHEST_POS = Vector3.new(0, 1.5, -62.5)

export type TargetColorMode = "GOLD" | "BOSS" | "GREEN"

local function cleanAscii(raw: string): string
	local s = string.gsub(raw, "\226\128\162", "|")
	s = string.gsub(s, "\226\128\148", "-")
	s = string.gsub(s, "\226\128\147", "-")
	s = string.gsub(s, "[\128-\255]", "")
	s = string.gsub(s, "%s%s+", " ")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return s
end

local function scrubFictionalName(raw: string, fallback: string): string
	local up = string.upper(cleanAscii(raw))
	if up == "" then
		return fallback
	end
	return up
end

local function addCorner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function addStroke(parent: Instance, color: Color3, thickness: number, trans: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = trans or 0.22
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local SEMANTIC = {
	Cyan = COL_AMBER, -- Warm-Amber #F59E0B primary accent
	Gold = COL_AMBER, -- Warm-Amber #F59E0B CTA
	Emerald = COL_EMERALD, -- #10B981 Shelter / Cleared
	Crimson = COL_CRIMSON_TARGET, -- #EF4444 Threat
}

export type TacticalPanelOptions = {
	cornerRadius: number?,
	transparency: number?,
	spine: boolean?,
	corners: boolean?,
	elevated: boolean?,
}

export type TacticalPanelHandle = {
	stroke: UIStroke,
	spine: Frame?,
	sheen: Frame,
	corners: { Frame },
	setAccent: (newAccent: Color3) -> (),
}

local function styleTacticalPanel(
	frame: GuiObject,
	accentColor: Color3?,
	options: TacticalPanelOptions?
): TacticalPanelHandle
	local opts: TacticalPanelOptions = options or {}
	local accent = accentColor or COL_AMBER
	local radius = opts.cornerRadius or 8

	frame.BackgroundColor3 = if opts.elevated == false then COL_SLATE else COL_CARD
	frame.BackgroundTransparency = math.clamp(opts.transparency or 0.05, 0.02, 0.14)
	frame.BorderSizePixel = 0

	local existingCorner = frame:FindFirstChildOfClass("UICorner")
	if existingCorner then
		existingCorner.CornerRadius = UDim.new(0, radius)
	else
		addCorner(frame, radius)
	end

	for _, childName in ipairs({ "WODTacticalDecor", "WODBrushedGradient", "WODTacticalBorder" }) do
		local old = frame:FindFirstChild(childName)
		if old then
			old:Destroy()
		end
	end
	for _, ch in ipairs(frame:GetChildren()) do
		local obj: any = ch
		if obj:IsA("UIStroke") then
			obj:Destroy()
		end
	end

	local outerStroke = Instance.new("UIStroke")
	outerStroke.Name = "WODTacticalBorder"
	outerStroke.Color = COL_STEEL
	outerStroke.Thickness = 1
	outerStroke.Transparency = 0.20
	outerStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	outerStroke.Parent = frame

	local decor = Instance.new("Frame")
	decor.Name = "WODTacticalDecor"
	decor.Size = UDim2.fromScale(1, 1)
	decor.BackgroundTransparency = 1
	decor.BorderSizePixel = 0
	decor.Active = false
	decor.ZIndex = frame.ZIndex
	decor.Parent = frame

	local baseZ = frame.ZIndex

	local sheen = Instance.new("Frame")
	sheen.Name = "TopSpecularSheen"
	sheen.Size = UDim2.fromOffset(0, 0)
	sheen.BackgroundTransparency = 1
	sheen.BorderSizePixel = 0
	sheen.Active = false
	sheen.Visible = false
	sheen.Parent = decor

	local spineFrame: Frame? = nil
	if opts.spine ~= false then
		local sp = Instance.new("Frame")
		sp.Name = "CategoryAccentSpine"
		sp.Size = UDim2.new(0, 3, 1, -14)
		sp.Position = UDim2.fromOffset(0, 7)
		sp.BackgroundColor3 = accent
		sp.BackgroundTransparency = 0.04
		sp.BorderSizePixel = 0
		sp.Active = false
		sp.ZIndex = baseZ + 2
		sp.Parent = decor
		addCorner(sp, 2)
		spineFrame = sp
	end

	local cornerFrames: { Frame } = {}

	local function setAccent(newAccent: Color3)
		if spineFrame then
			spineFrame.BackgroundColor3 = newAccent
		end
	end

	return {
		stroke = outerStroke,
		spine = spineFrame,
		sheen = sheen,
		corners = cornerFrames,
		setAccent = setAccent,
	}
end

local function playMapUiPing(pitch: number)
	local sfxScale = tonumber(player:GetAttribute("SFXVolume")) or 1.0
	if sfxScale <= 0.001 then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = "rbxasset://sounds/electronicpingshort.wav"
	s.Volume = 0.25 * sfxScale
	s.PlaybackSpeed = pitch
	local grp = SoundService:FindFirstChild("WODClientSFXGroup")
	if grp and grp:IsA("SoundGroup") then
		s.SoundGroup = grp
	end
	s.Parent = SoundService
	s:Play()
	task.delay(0.6, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

local function formatNumber(n: number): string
	local formatted = tostring(math.floor(math.max(0, n)))
	while true do
		local k
		formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1,%2")
		if k == 0 then
			break
		end
	end
	return formatted
end

local function flatVec(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function normalizeVehicleId(rawId: any): string
	local str = tostring(rawId or "")
	if str == "" then
		return "Compact"
	end
	if GameConfig and type(GameConfig.NormalizeVehicleId) == "function" then
		local ok, norm = pcall(GameConfig.NormalizeVehicleId, str)
		if ok and type(norm) == "string" and norm ~= "" then
			return norm
		end
	end
	return str
end

local function getVehiclePrice(vehicleId: string): number
	if vehicleId == "" then
		return 0
	end
	if GameConfig then
		if type(GameConfig.GetVehicle) == "function" then
			local ok, v = pcall(GameConfig.GetVehicle, vehicleId)
			if ok and type(v) == "table" then
				return tonumber(v.Price or v.Cost or v.UnlockCost) or 0
			end
		end
		if type(GameConfig.Vehicles) == "table" then
			local v = GameConfig.Vehicles[vehicleId]
			if type(v) == "table" then
				return tonumber(v.Price or v.Cost or v.UnlockCost) or 0
			end
		end
	end
	return 0
end

--------------------------------------------------------------------------------
-- Safe Bays / Pit-Stop Pads & 3D Dealership Showcase Turntable Caches
--------------------------------------------------------------------------------
local DEFAULT_GARAGE_POS = (GameConfig and GameConfig.City and GameConfig.City.GaragePosition) or Vector3.new(48, 2, -24)

local extractPadPos: (Instance) -> Vector3?
local resolveNearestGaragePad: (Vector3?) -> Vector3
local resolveNearestAffordableShowcasePad: (Vector3, number, string, string) -> (Vector3?, number)
do
	local DEFAULT_SHOWCASE_POS = Vector3.new(28, 1.5, -60)

	type ShowcasePadEntry = {
		inst: Instance,
		pos: Vector3,
		vehicleId: string,
	}

	local garagePadPositions: { Vector3 } = { DEFAULT_GARAGE_POS }
	local dealershipShowcasePads: { ShowcasePadEntry } = {}

	extractPadPos = function(inst: Instance): Vector3?
		if inst:IsA("BasePart") then
			return inst.Position
		elseif inst:IsA("Model") then
			local ok, cf = pcall(function()
				return inst:GetPivot()
			end)
			if ok then
				return cf.Position
			end
		end
		return nil
	end

	local function resolveShowcaseRoot(inst: Instance): Instance
		local root: Instance = inst
		local anc = inst.Parent
		while anc ~= nil and anc ~= Workspace do
			if anc:IsA("Model") and (
				CollectionService:HasTag(anc, "VehicleShowcasePad")
				or anc:GetAttribute("IsVehicleShowcasePad") == true
				or anc:GetAttribute("ShowcaseVehicleId") ~= nil
				or string.find(anc.Name, "VehicleShowcasePad", 1, true) ~= nil
			) then
				root = anc
			end
			anc = anc.Parent
		end
		return root
	end

	local GARAGE_TAGS = {
		"SafeBay",
		"MissionSafeBay",
		"GreenSafeBay",
		"PitStop",
		"PitStopPad",
		"PitStopArch",
		"SafeArch",
		"GaragePad",
		"GarageArch",
		"DriveThruPitStop",
		"SpeedShopPad",
		"MechanicSpot",
	}

	local SHOWCASE_TAG = "VehicleShowcasePad"

	local function refreshGaragePads()
		local found: { Vector3 } = {}
		local seen: { [Instance]: boolean } = {}
		for _, tag in ipairs(GARAGE_TAGS) do
			for _, inst in ipairs(CollectionService:GetTagged(tag)) do
				if not seen[inst] then
					seen[inst] = true
					local p = extractPadPos(inst)
					if p then
						table.insert(found, p)
					end
				end
			end
		end
		if #found == 0 then
			table.insert(found, DEFAULT_GARAGE_POS)
		end
		garagePadPositions = found
	end

	local function refreshDealershipPads()
		local found: { ShowcasePadEntry } = {}
		local seen: { [Instance]: boolean } = {}

		for _, inst in ipairs(CollectionService:GetTagged(SHOWCASE_TAG)) do
			local root = resolveShowcaseRoot(inst)
			if not seen[root] then
				seen[root] = true
				local p = extractPadPos(root)
				if p then
					local rawVid = tostring(
						root:GetAttribute("ShowcaseVehicleId")
						or root:GetAttribute("VehicleId")
						or inst:GetAttribute("ShowcaseVehicleId")
						or inst:GetAttribute("VehicleId")
						or ""
					)
					local vid = if rawVid ~= "" then normalizeVehicleId(rawVid) else ""
					table.insert(found, {
						inst = root,
						pos = p,
						vehicleId = vid,
					})
				end
			end
		end

		dealershipShowcasePads = found
	end

	refreshGaragePads()
	refreshDealershipPads()

	local garagePadsRefreshPending = false
	local dealershipPadsRefreshPending = false
	local function scheduleRefreshGaragePads()
		if garagePadsRefreshPending then
			return
		end
		garagePadsRefreshPending = true
		task.defer(function()
			garagePadsRefreshPending = false
			refreshGaragePads()
		end)
	end

	local function scheduleRefreshDealershipPads()
		if dealershipPadsRefreshPending then
			return
		end
		dealershipPadsRefreshPending = true
		task.defer(function()
			dealershipPadsRefreshPending = false
			refreshDealershipPads()
		end)
	end

	for _, tag in ipairs(GARAGE_TAGS) do
		CollectionService:GetInstanceAddedSignal(tag):Connect(scheduleRefreshGaragePads)
		CollectionService:GetInstanceRemovedSignal(tag):Connect(scheduleRefreshGaragePads)
	end
	CollectionService:GetInstanceAddedSignal(SHOWCASE_TAG):Connect(scheduleRefreshDealershipPads)
	CollectionService:GetInstanceRemovedSignal(SHOWCASE_TAG):Connect(scheduleRefreshDealershipPads)
	Workspace:GetAttributeChangedSignal("LeoCityReady"):Connect(function()
		if Workspace:GetAttribute("LeoCityReady") == true then
			scheduleRefreshGaragePads()
			scheduleRefreshDealershipPads()
		end
	end)

	resolveNearestGaragePad = function(refPos: Vector3?): Vector3
		local serverNearest = player:GetAttribute("NearestPitStopPos")
		if typeof(serverNearest) == "Vector3" then
			return serverNearest
		end
		local origin = refPos or DEFAULT_GARAGE_POS
		local best = garagePadPositions[1] or DEFAULT_GARAGE_POS
		local bestDist = math.huge
		for _, pos in ipairs(garagePadPositions) do
			local d = (flatVec(pos) - flatVec(origin)).Magnitude
			if d < bestDist then
				bestDist = d
				best = pos
			end
		end
		return best
	end

	resolveNearestAffordableShowcasePad = function(
		refPos: Vector3,
		cash: number,
		equippedVeh: string,
		nextUnlockId: string
	): (Vector3?, number)
		if #dealershipShowcasePads == 0 then
			refreshDealershipPads()
		end
		if #dealershipShowcasePads == 0 then
			local fallbackDist = (flatVec(DEFAULT_SHOWCASE_POS) - flatVec(refPos)).Magnitude
			return DEFAULT_SHOWCASE_POS, fallbackDist
		end

		local bestExactPos: Vector3? = nil
		local bestExactDist = math.huge
		local bestAffordablePos: Vector3? = nil
		local bestAffordableDist = math.huge

		for _, entry in ipairs(dealershipShowcasePads) do
			if entry.inst and entry.inst.Parent then
				local livePos = extractPadPos(entry.inst) or entry.pos
				local d = (flatVec(livePos) - flatVec(refPos)).Magnitude
				local rawVid = tostring(
					entry.inst:GetAttribute("ShowcaseVehicleId")
					or entry.inst:GetAttribute("VehicleId")
					or entry.vehicleId
					or ""
				)
				local vid = if rawVid ~= "" then normalizeVehicleId(rawVid) else ""

				local isAffordableUnowned = false
				if vid == "" then
					isAffordableUnowned = true
				else
					local isOwned = (vid == equippedVeh)
						or (player:GetAttribute("Unlocked_" .. vid) == true)
						or (player:GetAttribute("Owned_" .. vid) == true)
					if not isOwned then
						local attrPrice = tonumber(entry.inst:GetAttribute("Price") or entry.inst:GetAttribute("UnlockCost"))
						local price = attrPrice or getVehiclePrice(vid)
						if (nextUnlockId ~= "" and vid == nextUnlockId) or (price > 0 and cash >= price) then
							isAffordableUnowned = true
						end
					end
				end

				if isAffordableUnowned then
					if d < bestAffordableDist then
						bestAffordableDist = d
						bestAffordablePos = livePos
					end
					if nextUnlockId ~= "" and vid == nextUnlockId and d < bestExactDist then
						bestExactDist = d
						bestExactPos = livePos
					end
				end
			end
		end

		if bestExactPos and bestExactDist <= 220 then
			return bestExactPos, bestExactDist
		end
		return bestAffordablePos, bestAffordableDist
	end
end

--------------------------------------------------------------------------------
-- 1. 3-LAYER 3D NAVIGATION & TARGET BEACON GEOMETRY IN WORKSPACE
--------------------------------------------------------------------------------
for _, legacyName in ipairs({
	"WODKidGuideArrow3D",
	"WODKidGroundChevron",
	"WODVisualGuidePath",
	"WODGroundGuide",
	"WODOverheadCompassArrow",
	"WODExactTargetBeacon",
}) do
	local legacy = Workspace:FindFirstChild(legacyName)
	if legacy then
		legacy:Destroy()
	end
end

-- Layer 2 Constants: High-contrast 3D ground chevrons (Lobby Booth floor path + Combat on-foot & vehicle guidance)
local LOBBY_CENTER_SQUAD_BOOTH_POS = Vector3.new(0, 320.55, 381.5)
local CHEVRON_COUNT = 8
local CHEVRON_START_AHEAD = 10.5
local CHEVRON_ON_FOOT_START_AHEAD = 3.6
local CHEVRON_LOBBY_START_AHEAD = 2.5
local CHEVRON_SPACING = 8.0
local CHEVRON_MIN_SPACING = 3.0
local CHEVRON_LOBBY_MIN_SPACING = 1.45
local CHEVRON_GROUND_LIFT = 0.24
local CHEVRON_WING_ANGLE_RAD = math.rad(38)
local CHEVRON_WING_LATERAL = 0.96
local COMBAT_CHEVRON_MIN_DIST = 14.0
local VEHICLE_GUIDE_MIN_DIST_DISTRICT = 45.0

-- Layer 1 Constants: Sleek Semi-Translucent SmoothPlastic Vehicle-Only Navigation Arrow (dist > 65 studs)
local OVERHEAD_ROOF_HOVER = 6.2
local OVERHEAD_BOB_AMP = 0.18
local OVERHEAD_CAM_TILT_DEG = 14.0
local OVERHEAD_HIDE_FWD_DOT = -0.15
local OVERHEAD_ARROW_MESH_SIZE = Vector3.new(2.8, 0.55, 2.6)
local COL_OVERHEAD_CYAN_EMERALD = COL_TACTICAL_AMBER
local COL_OBSIDIAN_SHELL = Color3.fromRGB(11, 14, 20)

local gpsEnabled = true
player:SetAttribute("WODGpsEnabled", true)

local guideModel = Instance.new("Model")
guideModel.Name = "WODGroundGuide"
guideModel.Parent = Workspace

local function configureNonPhysicalPart(p: BasePart, name: string, size: Vector3, color: Color3, material: Enum.Material, parent: Instance)
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.Reflectance = 0
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
end

local function makeGuidePart(
	parent: Instance,
	name: string,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	if shape then
		p.Shape = shape
	end
	configureNonPhysicalPart(p, name, size, color, material, parent)
	return p
end

type RelPartEntry = {
	part: BasePart,
	relCF: CFrame,
	isBacking: boolean,
}

--------------------------------------------------------------------------------
-- LAYER 1: WODOverheadCompassArrow (Sleek 3D Mesh Prop_NavigationArrow, ~2.8 x 0.55 x 2.6)
-- Uses ReplicatedStorage.WODMeshTemplates.Prop_NavigationArrow (TextureID = "", Reflectance = 0.25)
-- with zero dark backing cubes, plus a minimal sleek procedural chevron fallback if absent.
--------------------------------------------------------------------------------
local overheadArrowModel = Instance.new("Model")
overheadArrowModel.Name = "WODOverheadCompassArrow"
overheadArrowModel.Parent = guideModel

local overheadArrowParts: { RelPartEntry } = {}
local overheadUsingMeshTemplate = false

-- Unpitched Anchor for Crisp Dark-Pill Distance & Action BillboardGui
local overheadTagAnchor = makeGuidePart(
	overheadArrowModel,
	"OverheadTagAnchor",
	Vector3.new(0.4, 0.4, 0.4),
	COL_MODE_GOLD,
	Enum.Material.SmoothPlastic,
	nil
)
overheadTagAnchor.CFrame = CFrame.new(0, -500, 0)

local function addOverheadArrowPiece(part: BasePart, relCF: CFrame, isBacking: boolean)
	part.CFrame = CFrame.new(0, -500, 0)
	table.insert(overheadArrowParts, {
		part = part,
		relCF = relCF,
		isBacking = isBacking,
	})
end

local function rebuildOverheadArrowBody()
	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local propNavArrow = if meshTemplates then meshTemplates:FindFirstChild("Prop_NavigationArrow") else nil

	if propNavArrow and propNavArrow:IsA("BasePart") then
		if overheadUsingMeshTemplate and #overheadArrowParts > 0 then
			return
		end
		for _, entry in ipairs(overheadArrowParts) do
			entry.part:Destroy()
		end
		table.clear(overheadArrowParts)

		local navClone = propNavArrow:Clone()
		for _, child in ipairs(navClone:GetChildren()) do
			if child:IsA("Decal") or child:IsA("Texture") or child:IsA("SurfaceAppearance") then
				child:Destroy()
			end
		end
		if navClone:IsA("MeshPart") then
			navClone.TextureID = ""
		end
		navClone.Name = "NavigationArrowMesh"
		navClone.Size = OVERHEAD_ARROW_MESH_SIZE
		navClone.Color = COL_OVERHEAD_CYAN_EMERALD
		navClone.Material = Enum.Material.SmoothPlastic
		navClone.Reflectance = 0.22
		navClone.Anchored = true
		navClone.CanCollide = false
		navClone.CanQuery = false
		navClone.CanTouch = false
		navClone.Massless = true
		navClone.CastShadow = false
		navClone.Transparency = 1
		navClone.Parent = overheadArrowModel

		addOverheadArrowPiece(navClone, CFrame.identity, false)
		overheadUsingMeshTemplate = true
		return
	end

	if #overheadArrowParts > 0 then
		return
	end

	-- Minimal sleek aerodynamic procedural chevron fallback (SmoothPlastic cyan/emerald, zero flat neon)
	local wingL = makeGuidePart(overheadArrowModel, "SleekChevronWingL", Vector3.new(0.46, 0.28, 2.10), COL_OVERHEAD_CYAN_EMERALD, Enum.Material.SmoothPlastic, nil)
	wingL.Reflectance = 0.22
	local wingR = makeGuidePart(overheadArrowModel, "SleekChevronWingR", Vector3.new(0.46, 0.28, 2.10), COL_OVERHEAD_CYAN_EMERALD, Enum.Material.SmoothPlastic, nil)
	wingR.Reflectance = 0.22
	addOverheadArrowPiece(wingL, CFrame.new(-0.56, 0, -0.05) * CFrame.Angles(0, -math.rad(35), 0), false)
	addOverheadArrowPiece(wingR, CFrame.new(0.56, 0, -0.05) * CFrame.Angles(0, math.rad(35), 0), false)
end

rebuildOverheadArrowBody()
if not overheadUsingMeshTemplate then
	local existingTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	if existingTemplates then
		existingTemplates.ChildAdded:Connect(function(child)
			if child.Name == "Prop_NavigationArrow" then
				rebuildOverheadArrowBody()
			end
		end)
	else
		ReplicatedStorage.ChildAdded:Connect(function(folder)
			if folder.Name == "WODMeshTemplates" then
				rebuildOverheadArrowBody()
				folder.ChildAdded:Connect(function(child)
					if child.Name == "Prop_NavigationArrow" then
						rebuildOverheadArrowBody()
					end
				end)
			end
		end)
	end
end

local overheadBillboard = Instance.new("BillboardGui")
overheadBillboard.Name = "OverheadCompassTag"
overheadBillboard.Adornee = overheadTagAnchor
overheadBillboard.Size = UDim2.fromScale(5.2, 0.96)
overheadBillboard.StudsOffset = Vector3.new(0, 1.35, 0)
overheadBillboard.AlwaysOnTop = true
overheadBillboard.LightInfluence = 0
overheadBillboard.MaxDistance = 190
overheadBillboard.Enabled = false
overheadBillboard.Parent = overheadTagAnchor

local overheadTagCard = Instance.new("Frame")
overheadTagCard.Size = UDim2.fromScale(1, 1)
overheadTagCard.Parent = overheadBillboard
styleTacticalPanel(overheadTagCard, COL_MODE_GOLD, {
	cornerRadius = 8,
	transparency = 0.10,
	spine = true,
	corners = false,
})

local overheadTagLabel = Instance.new("TextLabel")
overheadTagLabel.Size = UDim2.fromScale(0.90, 0.76)
overheadTagLabel.Position = UDim2.fromScale(0.06, 0.12)
overheadTagLabel.BackgroundTransparency = 1
overheadTagLabel.Font = Enum.Font.GothamBlack
overheadTagLabel.Text = "> HUNT ALIENS  |  38m"
overheadTagLabel.TextScaled = true
overheadTagLabel.TextColor3 = COL_MODE_GOLD
overheadTagLabel.TextStrokeColor3 = Color3.fromRGB(6, 8, 14)
overheadTagLabel.TextStrokeTransparency = 0.45
overheadTagLabel.Parent = overheadTagCard

--------------------------------------------------------------------------------
-- LAYER 2: WODVisualGuidePath (Subtle Vehicle-Only Road Chevrons When > 85..90 Studs)
--------------------------------------------------------------------------------
local visualGuidePathModel = Instance.new("Model")
visualGuidePathModel.Name = "WODVisualGuidePath"
visualGuidePathModel.Parent = guideModel

type ChevronPair = {
	leftWing: Part,
	rightWing: Part,
	leftBack: Part,
	rightBack: Part,
}

local groundChevrons: { ChevronPair } = {}
for i = 1, CHEVRON_COUNT do
	table.insert(groundChevrons, {
		leftWing = makeGuidePart(visualGuidePathModel, "ChevronL_" .. tostring(i), Vector3.new(0.74, 0.12, 2.75), COL_TACTICAL_AMBER, Enum.Material.SmoothPlastic, nil),
		rightWing = makeGuidePart(visualGuidePathModel, "ChevronR_" .. tostring(i), Vector3.new(0.74, 0.12, 2.75), COL_TACTICAL_AMBER, Enum.Material.SmoothPlastic, nil),
		leftBack = makeGuidePart(visualGuidePathModel, "ChevronBackL_" .. tostring(i), Vector3.new(0.96, 0.08, 2.95), COL_OBSIDIAN_SHELL, Enum.Material.SmoothPlastic, nil),
		rightBack = makeGuidePart(visualGuidePathModel, "ChevronBackR_" .. tostring(i), Vector3.new(0.96, 0.08, 2.95), COL_OBSIDIAN_SHELL, Enum.Material.SmoothPlastic, nil),
	})
end

--------------------------------------------------------------------------------
-- LAYER 3: WODExactTargetBeacon (Big High-Contrast TV & Tablet Target Marker)
--------------------------------------------------------------------------------
local targetBeaconModel = Instance.new("Model")
targetBeaconModel.Name = "WODExactTargetBeacon"
targetBeaconModel.Parent = guideModel

local beaconGroundRing = makeGuidePart(
	targetBeaconModel,
	"TargetGroundRingCylinder",
	Vector3.new(0.1, 0.1, 0.1),
	COL_MODE_GOLD,
	Enum.Material.SmoothPlastic,
	Enum.PartType.Cylinder
)
beaconGroundRing.CFrame = CFrame.new(0, -500, 0)

local beaconPerimeterSegs: { Part } = {}
local downPointerParts: { RelPartEntry } = {}
do
	local ptrWingL = makeGuidePart(
		targetBeaconModel,
		"TargetDownChevronL",
		Vector3.new(0.30, 1.25, 0.24),
		COL_MODE_GOLD,
		Enum.Material.SmoothPlastic,
		nil
	)
	ptrWingL.Reflectance = 0.18
	ptrWingL.CFrame = CFrame.new(0, -500, 0)
	table.insert(downPointerParts, {
		part = ptrWingL,
		relCF = CFrame.new(-0.34, 0, 0) * CFrame.Angles(0, 0, math.rad(34)),
		isBacking = false,
	})

	local ptrWingR = makeGuidePart(
		targetBeaconModel,
		"TargetDownChevronR",
		Vector3.new(0.30, 1.25, 0.24),
		COL_MODE_GOLD,
		Enum.Material.SmoothPlastic,
		nil
	)
	ptrWingR.Reflectance = 0.18
	ptrWingR.CFrame = CFrame.new(0, -500, 0)
	table.insert(downPointerParts, {
		part = ptrWingR,
		relCF = CFrame.new(0.34, 0, 0) * CFrame.Angles(0, 0, -math.rad(34)),
		isBacking = false,
	})
end

local beaconSignAnchor = makeGuidePart(
	targetBeaconModel,
	"ExactTargetSignAnchor",
	Vector3.new(0.3, 0.3, 0.3),
	COL_MODE_GOLD,
	Enum.Material.SmoothPlastic,
	nil
)
beaconSignAnchor.CFrame = CFrame.new(0, -500, 0)

local beaconSignBillboard = Instance.new("BillboardGui")
beaconSignBillboard.Name = "WODExactTargetSign"
beaconSignBillboard.Adornee = beaconSignAnchor
beaconSignBillboard.Size = UDim2.fromOffset(156, 66)
beaconSignBillboard.StudsOffset = Vector3.new(0, 2.35, 0)
beaconSignBillboard.AlwaysOnTop = true
beaconSignBillboard.LightInfluence = 0
beaconSignBillboard.MaxDistance = 980
beaconSignBillboard.Enabled = false
beaconSignBillboard.Parent = beaconSignAnchor

local beaconSignCard = Instance.new("Frame")
beaconSignCard.Name = "DistanceMicroTag"
beaconSignCard.Size = UDim2.fromOffset(0, 26)
beaconSignCard.AutomaticSize = Enum.AutomaticSize.X
beaconSignCard.Position = UDim2.new(0.5, 0, 0, 2)
beaconSignCard.AnchorPoint = Vector2.new(0.5, 0)
beaconSignCard.BackgroundColor3 = Color3.fromRGB(28, 38, 56)
beaconSignCard.BackgroundTransparency = 0.08
beaconSignCard.BorderSizePixel = 0
beaconSignCard.Parent = beaconSignBillboard
addCorner(beaconSignCard, 13)
local beaconCardStroke = addStroke(beaconSignCard, COL_MODE_GOLD, 2.0, 0.04)
do
	local tagPad = Instance.new("UIPadding")
	tagPad.PaddingLeft = UDim.new(0, 10)
	tagPad.PaddingRight = UDim.new(0, 10)
	tagPad.Parent = beaconSignCard
end

local beaconSignSubLbl = Instance.new("TextLabel")
beaconSignSubLbl.Size = UDim2.fromOffset(0, 26)
beaconSignSubLbl.AutomaticSize = Enum.AutomaticSize.X
beaconSignSubLbl.Position = UDim2.fromOffset(0, 0)
beaconSignSubLbl.BackgroundTransparency = 1
beaconSignSubLbl.Font = Enum.Font.FredokaOne
beaconSignSubLbl.Text = "SHOOT  28m"
beaconSignSubLbl.TextSize = 15
beaconSignSubLbl.TextColor3 = Color3.fromRGB(248, 251, 255)
beaconSignSubLbl.TextXAlignment = Enum.TextXAlignment.Center
beaconSignSubLbl.Parent = beaconSignCard
do
	local beaconTxtStroke = Instance.new("UIStroke")
	beaconTxtStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	beaconTxtStroke.Color = Color3.fromRGB(10, 15, 24)
	beaconTxtStroke.Thickness = 1.8
	beaconTxtStroke.Transparency = 0.06
	beaconTxtStroke.Parent = beaconSignSubLbl
end

local tacticalDiamondOuter = Instance.new("Frame")
tacticalDiamondOuter.Name = "TacticalObjectiveDiamond"
tacticalDiamondOuter.Size = UDim2.fromOffset(22, 22)
tacticalDiamondOuter.Position = UDim2.new(0.5, 0, 0, 44)
tacticalDiamondOuter.AnchorPoint = Vector2.new(0.5, 0.5)
tacticalDiamondOuter.Rotation = 45
tacticalDiamondOuter.BackgroundColor3 = Color3.fromRGB(18, 26, 40)
tacticalDiamondOuter.BackgroundTransparency = 0.05
tacticalDiamondOuter.BorderSizePixel = 0
tacticalDiamondOuter.Parent = beaconSignBillboard
addCorner(tacticalDiamondOuter, 4)
local tacticalDiamondStroke = addStroke(tacticalDiamondOuter, COL_MODE_GOLD, 2.5, 0.0)

local tacticalDiamondCore = Instance.new("Frame")
tacticalDiamondCore.Name = "DiamondCore"
tacticalDiamondCore.Size = UDim2.fromOffset(9, 9)
tacticalDiamondCore.Position = UDim2.fromScale(0.5, 0.5)
tacticalDiamondCore.AnchorPoint = Vector2.new(0.5, 0.5)
tacticalDiamondCore.BackgroundColor3 = COL_MODE_GOLD
tacticalDiamondCore.BorderSizePixel = 0
tacticalDiamondCore.Parent = tacticalDiamondOuter
addCorner(tacticalDiamondCore, 2)

-- Optional Live Side Mission 3D Gold Star Beacon (`WODSideMissionBeacon`)
local sideBeaconAnchor = makeGuidePart(
	targetBeaconModel,
	"SideMissionSignAnchor",
	Vector3.new(0.3, 0.3, 0.3),
	COL_GOLD_SIDE,
	Enum.Material.SmoothPlastic,
	nil
)
sideBeaconAnchor.CFrame = CFrame.new(0, -500, 0)

local sideBeaconBillboard = Instance.new("BillboardGui")
sideBeaconBillboard.Name = "WODSideMissionBeacon"
sideBeaconBillboard.Adornee = sideBeaconAnchor
sideBeaconBillboard.Size = UDim2.fromOffset(286, 72)
sideBeaconBillboard.StudsOffset = Vector3.new(0, 7.6, 0)
sideBeaconBillboard.AlwaysOnTop = true
sideBeaconBillboard.LightInfluence = 0
sideBeaconBillboard.MaxDistance = 1200
sideBeaconBillboard.Enabled = false
sideBeaconBillboard.Parent = sideBeaconAnchor

local sideStarHost = Instance.new("Frame")
sideStarHost.Name = "GoldStarEmblem"
sideStarHost.Size = UDim2.fromOffset(20, 20)
sideStarHost.Position = UDim2.new(0.5, 0, 0, 12)
sideStarHost.AnchorPoint = Vector2.new(0.5, 0.5)
sideStarHost.BackgroundTransparency = 1
sideStarHost.Parent = sideBeaconBillboard
for _, rotDeg in ipairs({ 0, 45 }) do
	local pt = Instance.new("Frame")
	pt.Size = UDim2.fromOffset(14, 14)
	pt.Position = UDim2.fromScale(0.5, 0.5)
	pt.AnchorPoint = Vector2.new(0.5, 0.5)
	pt.Rotation = rotDeg
	pt.BackgroundColor3 = COL_GOLD_SIDE
	pt.BorderSizePixel = 0
	pt.Parent = sideStarHost
	addCorner(pt, 2)
	addStroke(pt, COL_VIOLET_SIDE, 1.2, 0.20)
end

local sideBeaconCard = Instance.new("Frame")
sideBeaconCard.Size = UDim2.fromOffset(282, 40)
sideBeaconCard.Position = UDim2.new(0.5, 0, 0, 28)
sideBeaconCard.AnchorPoint = Vector2.new(0.5, 0)
sideBeaconCard.Parent = sideBeaconBillboard
styleTacticalPanel(sideBeaconCard, SEMANTIC.Gold, {
	cornerRadius = 8,
	transparency = 0.08,
	spine = true,
	corners = false,
})

local sideBeaconLbl = Instance.new("TextLabel")
sideBeaconLbl.Size = UDim2.new(1, -18, 1, -4)
sideBeaconLbl.Position = UDim2.fromOffset(11, 2)
sideBeaconLbl.BackgroundTransparency = 1
sideBeaconLbl.Font = Enum.Font.GothamBlack
sideBeaconLbl.Text = "BONUS  145m (+$3.5K)"
sideBeaconLbl.TextSize = 19
sideBeaconLbl.TextScaled = true
sideBeaconLbl.TextColor3 = Color3.fromRGB(255, 236, 158)
sideBeaconLbl.TextStrokeColor3 = Color3.fromRGB(6, 6, 14)
sideBeaconLbl.TextStrokeTransparency = 0.14
sideBeaconLbl.Parent = sideBeaconCard
do
	local sideTc = Instance.new("UITextSizeConstraint")
	sideTc.MinTextSize = 15
	sideTc.MaxTextSize = 19
	sideTc.Parent = sideBeaconLbl

	local sideTxtStroke = Instance.new("UIStroke")
	sideTxtStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	sideTxtStroke.Color = Color3.fromRGB(4, 8, 14)
	sideTxtStroke.Thickness = 2.0
	sideTxtStroke.Transparency = 0.12
	sideTxtStroke.Parent = sideBeaconLbl
end

local zoneSkyPillar = makeGuidePart(
	targetBeaconModel,
	"ActiveZoneSkyPillar",
	Vector3.new(0.1, 0.1, 0.1),
	COL_MODE_GOLD,
	Enum.Material.SmoothPlastic,
	Enum.PartType.Cylinder
)
zoneSkyPillar.CFrame = CFrame.new(0, -500, 0)

local zonePinAnchor = makeGuidePart(
	targetBeaconModel,
	"ActiveZonePinAnchor",
	Vector3.new(0.5, 0.5, 0.5),
	COL_MODE_GOLD,
	Enum.Material.SmoothPlastic,
	nil
)
zonePinAnchor.CFrame = CFrame.new(0, -500, 0)

local zonePinBillboard = Instance.new("BillboardGui")
zonePinBillboard.Name = "ActiveZoneSkyPin"
zonePinBillboard.Adornee = zonePinAnchor
zonePinBillboard.Size = UDim2.fromScale(0, 0)
zonePinBillboard.Enabled = false
zonePinBillboard.Parent = zonePinAnchor

--------------------------------------------------------------------------------
-- Fast Road Surface Raycast Setup (`FilterType.Include` on `{ LeoCity.Roads, LeoCity.GroundSlabs }`)
--------------------------------------------------------------------------------
local groundRayParams = RaycastParams.new()
groundRayParams.FilterType = Enum.RaycastFilterType.Exclude
groundRayParams.IgnoreWater = true

local function refreshGroundRaycastFilter()
	local includeTargets: { Instance } = {}
	local leoCity = Workspace:FindFirstChild("LeoCity")
	if leoCity then
		local roads = leoCity:FindFirstChild("Roads")
		if roads and #roads:GetChildren() > 0 then
			table.insert(includeTargets, roads)
		end
		local groundSlabs = leoCity:FindFirstChild("GroundSlabs")
		if groundSlabs and #groundSlabs:GetChildren() > 0 then
			table.insert(includeTargets, groundSlabs)
		end
		local cityLobby = leoCity:FindFirstChild("CommandLobby") or leoCity:FindFirstChild("HQCommandLobby")
		if cityLobby then
			table.insert(includeTargets, cityLobby)
		end
	end
	for _, lobbyName in ipairs({ "CommandLobby", "WODCommandLobby", "HQCommandLobby" }) do
		local lobbyInst = Workspace:FindFirstChild(lobbyName)
		if lobbyInst then
			table.insert(includeTargets, lobbyInst)
		end
	end
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate then
		table.insert(includeTargets, baseplate)
	end

	if #includeTargets > 0 then
		groundRayParams.FilterType = Enum.RaycastFilterType.Include
		groundRayParams.FilterDescendantsInstances = includeTargets
		return
	end

	-- Clean fallback before LeoCity.Roads / LeoCity.GroundSlabs finish spawning
	local excludeFilter: { Instance } = { guideModel }
	if player.Character then
		table.insert(excludeFilter, player.Character)
	end
	for _, fname in ipairs({
		"Vehicles",
		"ParkedVehicles",
		"TrafficVehicles",
		"PoliceUnits",
		"PoliceVehicles",
		"AlienMonsters",
		"WODClientMagnetCoins",
		"LeoCityMissions",
		"MissionZones",
		"DemolitionMissionTargets",
		"MissionTargets",
		"Debris",
	}) do
		local f = Workspace:FindFirstChild(fname)
		if f then
			table.insert(excludeFilter, f)
		end
	end
	if leoCity then
		for _, subName in ipairs({ "DestructibleProps", "Props", "Buildings", "TrafficLights" }) do
			local sub = leoCity:FindFirstChild(subName)
			if sub then
				table.insert(excludeFilter, sub)
			end
		end
	end
	local tutTargets = Workspace:FindFirstChild("OnboardingTutorialTargets_" .. tostring(player.UserId))
	if tutTargets then
		table.insert(excludeFilter, tutTargets)
	end
	groundRayParams.FilterType = Enum.RaycastFilterType.Exclude
	groundRayParams.FilterDescendantsInstances = excludeFilter
end

refreshGroundRaycastFilter()
do
	local function bindLeoCityFolders(cityInst: Instance)
		refreshGroundRaycastFilter()
		cityInst.ChildAdded:Connect(function(ch: Instance)
			if ch.Name == "Roads" or ch.Name == "GroundSlabs" then
				task.defer(refreshGroundRaycastFilter)
			end
		end)
	end
	local existingCity = Workspace:FindFirstChild("LeoCity")
	if existingCity then
		bindLeoCityFolders(existingCity)
	end
	Workspace.ChildAdded:Connect(function(ch: Instance)
		if ch.Name == "LeoCity" then
			bindLeoCityFolders(ch)
		end
	end)
end

local function sampleRoadSurface(x: number, z: number, refY: number): (number, Vector3)
	local hit = Workspace:Raycast(Vector3.new(x, refY + 28, z), Vector3.new(0, -76, 0), groundRayParams)
	if hit then
		local normal = if hit.Normal.Y > 0.72 then hit.Normal else Vector3.yAxis
		return hit.Position.Y, normal
	end
	return math.max(0.2, refY - 2.0), Vector3.yAxis
end

local lobbyFloorRayParams = RaycastParams.new()
lobbyFloorRayParams.FilterType = Enum.RaycastFilterType.Exclude
lobbyFloorRayParams.IgnoreWater = true

local function sampleLobbySurface(x: number, z: number, refY: number): (number, Vector3)
	local exclude: { Instance } = { guideModel }
	if player.Character then
		table.insert(exclude, player.Character)
	end
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	lobbyFloorRayParams.FilterDescendantsInstances = exclude
	if refY >= 300 then
		local skyHit = Workspace:Raycast(Vector3.new(x, refY + 1.5, z), Vector3.new(0, -12, 0), lobbyFloorRayParams)
		if skyHit and skyHit.Normal.Y > 0.65 and math.abs(skyHit.Position.Y - 320.55) <= 4.0 then
			return skyHit.Position.Y, skyHit.Normal
		end
		return 320.55, Vector3.yAxis
	end
	local hit = Workspace:Raycast(Vector3.new(x, refY + 4, z), Vector3.new(0, -18, 0), lobbyFloorRayParams)
	if hit and hit.Normal.Y > 0.65 then
		return hit.Position.Y, hit.Normal
	end
	local rY, rN = sampleRoadSurface(x, z, refY)
	if math.abs(rY - refY) <= 10 then
		return rY, rN
	end
	return if refY <= 12 then 1.2 else math.max(0.2, refY - 2.8), Vector3.yAxis
end

local function isDestructibleHitInstance(inst: Instance): Instance?
	local cur: Instance? = inst
	while cur ~= nil and cur ~= Workspace do
		if CollectionService:HasTag(cur, "Destructible")
			or cur:GetAttribute("IsDestructible") == true
			or cur:GetAttribute("IsMissionTarget") == true
			or cur:GetAttribute("IsBossTarget") == true
		then
			return cur
		end
		cur = cur.Parent
	end
	return nil
end

-- Ensures the target ground ring lands flat on the pavement/plaza underneath tall crates or Boss models
local function sampleTargetGroundSurface(targetPos: Vector3, refY: number): number
	local startY = math.max(targetPos.Y, refY) + 32
	local hit = Workspace:Raycast(Vector3.new(targetPos.X, startY, targetPos.Z), Vector3.new(0, -96, 0), groundRayParams)
	if not hit then
		return math.max(0.2, math.min(targetPos.Y, refY))
	end
	if groundRayParams.FilterType == Enum.RaycastFilterType.Include then
		return hit.Position.Y
	end
	local destructibleRoot = isDestructibleHitInstance(hit.Instance)
	if not destructibleRoot then
		return hit.Position.Y
	end
	-- Drill past the destructible prop/boss model to reach the road/plaza slab beneath it
	local drillParams = RaycastParams.new()
	drillParams.FilterType = Enum.RaycastFilterType.Exclude
	drillParams.IgnoreWater = true
	local extendedFilter: { Instance } = table.clone(groundRayParams.FilterDescendantsInstances)
	table.insert(extendedFilter, destructibleRoot)
	for hop = 1, 3 do
		drillParams.FilterDescendantsInstances = extendedFilter
		local subHit = Workspace:Raycast(Vector3.new(targetPos.X, startY, targetPos.Z), Vector3.new(0, -96, 0), drillParams)
		if not subHit then
			break
		end
		local nextDestructible = isDestructibleHitInstance(subHit.Instance)
		if not nextDestructible or hop == 3 then
			return subHit.Position.Y
		end
		table.insert(extendedFilter, nextDestructible)
	end
	return math.max(0.2, targetPos.Y - 1.5)
end

local overheadVisibleNow = false
local chevronsVisibleNow = false
local beaconVisibleNow = false
local pillarVisibleNow = false

local function hideOverheadArrow()
	if not overheadVisibleNow and not overheadBillboard.Enabled then
		return
	end
	overheadVisibleNow = false
	overheadBillboard.Enabled = false
	overheadTagAnchor.CFrame = CFrame.new(0, -500, 0)
	for _, entry in ipairs(overheadArrowParts) do
		entry.part.Transparency = 1
		entry.part.CFrame = CFrame.new(0, -500, 0)
	end
end

local function hideChevrons()
	if not chevronsVisibleNow then
		return
	end
	chevronsVisibleNow = false
	for _, ch in ipairs(groundChevrons) do
		ch.leftWing.Transparency = 1
		ch.rightWing.Transparency = 1
		ch.leftBack.Transparency = 1
		ch.rightBack.Transparency = 1
	end
end

local function hideSkyPillar()
	if not pillarVisibleNow and not zonePinBillboard.Enabled then
		return
	end
	pillarVisibleNow = false
	zoneSkyPillar.Transparency = 1
	zonePinBillboard.Enabled = false
end

local function hideTargetBeacon()
	if not beaconVisibleNow and not beaconSignBillboard.Enabled then
		return
	end
	beaconVisibleNow = false
	beaconGroundRing.Transparency = 1
	for _, seg in ipairs(beaconPerimeterSegs) do
		seg.Transparency = 1
	end
	for _, entry in ipairs(downPointerParts) do
		entry.part.Transparency = 1
	end
	beaconSignBillboard.Enabled = false
end

local edgeIndicator: Frame
local sideEdgePill: TextButton
local isTrackingSideMission = false

local function hideAll3DGuides()
	hideOverheadArrow()
	hideChevrons()
	hideTargetBeacon()
	hideSkyPillar()
	sideBeaconBillboard.Enabled = false
	if edgeIndicator then
		edgeIndicator.Visible = false
	end
	if sideEdgePill then
		sideEdgePill.Visible = false
	end
end

--------------------------------------------------------------------------------
-- 2. OFFSCREEN 2D EDGE DIRECTIONAL ARROW INDICATOR (B2: >40 deg or behind cam)
--------------------------------------------------------------------------------
local edgeUI: {
	stroke: UIStroke,
	chevronBox: Frame,
	arrowGroup: Frame,
	uTurnGroup: Frame,
	uTurnLegUp: Frame,
	uTurnLegDown: Frame,
	uTurnTipA: Frame,
	uTurnTipB: Frame,
	iconParts: { Frame },
	distLbl: TextLabel,
} = {} :: any
do
	local edgeGui = Instance.new("ScreenGui")
	edgeGui.Name = "WODEdgeIndicatorGui"
	edgeGui.IgnoreGuiInset = true
	edgeGui.ResetOnSpawn = false
	edgeGui.DisplayOrder = 24
	edgeGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	edgeGui.Parent = playerGui

	local edgeScale = Instance.new("UIScale")
	edgeScale.Name = "EdgeIndicatorAutoScale"
	edgeScale.Scale = 1.0
	edgeScale.Parent = edgeGui

	local function updateEdgeScale()
		local cam = Workspace.CurrentCamera
		if not cam or cam.ViewportSize.X <= 0 or cam.ViewportSize.Y <= 0 then
			return
		end
		local vp = cam.ViewportSize
		-- Capped at 1.0 so the 104x34px edge pill pinned at 14px never enters X in [0.12, 0.88] at any resolution!
		edgeScale.Scale = math.clamp(math.min(vp.X / 1180, vp.Y / 680), 0.72, 1.0)
	end
	player:GetAttributeChangedSignal("ActiveDeviceProfile"):Connect(updateEdgeScale)
	player:GetAttributeChangedSignal("ActiveInputPlatform"):Connect(updateEdgeScale)
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		if Workspace.CurrentCamera then
			Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateEdgeScale)
			updateEdgeScale()
		end
	end)
	if Workspace.CurrentCamera then
		Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateEdgeScale)
		updateEdgeScale()
	end

	local EDGE_BG_COLOR = Color3.fromRGB(28, 38, 56)

	edgeIndicator = Instance.new("Frame")
	edgeIndicator.Name = "OffscreenTargetEdgeIndicator"
	edgeIndicator.Size = UDim2.fromOffset(112, 36)
	edgeIndicator.Position = UDim2.new(1, -14, 0.5, 0)
	edgeIndicator.AnchorPoint = Vector2.new(1, 0.5)
	edgeIndicator.BackgroundColor3 = EDGE_BG_COLOR
	edgeIndicator.BackgroundTransparency = 0.06
	edgeIndicator.BorderSizePixel = 0
	edgeIndicator.Visible = false
	edgeIndicator.Parent = edgeGui
	addCorner(edgeIndicator, 18)
	edgeUI.stroke = addStroke(edgeIndicator, COL_AMBER, 2.0, 0.06)

	-- High-Contrast Directional Chevron + Target Diamond + Distance Pill (`28m`)
	local edgeChevronBox = Instance.new("Frame")
	edgeChevronBox.Name = "DirectionalChevron"
	edgeChevronBox.Size = UDim2.fromOffset(24, 24)
	edgeChevronBox.Position = UDim2.new(1, -17, 0.5, 0)
	edgeChevronBox.AnchorPoint = Vector2.new(0.5, 0.5)
	edgeChevronBox.BackgroundTransparency = 1
	edgeChevronBox.Parent = edgeIndicator
	edgeUI.chevronBox = edgeChevronBox

	local edgeArrowGroup = Instance.new("Frame")
	edgeArrowGroup.Name = "EdgeArrowIcon"
	edgeArrowGroup.Size = UDim2.fromScale(1, 1)
	edgeArrowGroup.BackgroundTransparency = 1
	edgeArrowGroup.Parent = edgeChevronBox
	edgeUI.arrowGroup = edgeArrowGroup

	local edgeDiamondPip = Instance.new("Frame")
	edgeDiamondPip.Name = "TargetDiamondPip"
	edgeDiamondPip.Size = UDim2.fromOffset(8, 8)
	edgeDiamondPip.Position = UDim2.new(0.5, -5, 0.5, 0)
	edgeDiamondPip.AnchorPoint = Vector2.new(0.5, 0.5)
	edgeDiamondPip.Rotation = 45
	edgeDiamondPip.BackgroundColor3 = COL_AMBER
	edgeDiamondPip.BorderSizePixel = 0
	edgeDiamondPip.Parent = edgeArrowGroup
	addCorner(edgeDiamondPip, 2)

	local edgeChevBarA = Instance.new("Frame")
	edgeChevBarA.Size = UDim2.fromOffset(11, 3)
	edgeChevBarA.Position = UDim2.new(0.5, 4, 0.5, -3)
	edgeChevBarA.AnchorPoint = Vector2.new(0.5, 0.5)
	edgeChevBarA.Rotation = 42
	edgeChevBarA.BackgroundColor3 = COL_AMBER
	edgeChevBarA.BorderSizePixel = 0
	edgeChevBarA.Parent = edgeArrowGroup
	addCorner(edgeChevBarA, 2)

	local edgeChevBarB = Instance.new("Frame")
	edgeChevBarB.Size = UDim2.fromOffset(11, 3)
	edgeChevBarB.Position = UDim2.new(0.5, 4, 0.5, 3)
	edgeChevBarB.AnchorPoint = Vector2.new(0.5, 0.5)
	edgeChevBarB.Rotation = -42
	edgeChevBarB.BackgroundColor3 = COL_AMBER
	edgeChevBarB.BorderSizePixel = 0
	edgeChevBarB.Parent = edgeArrowGroup
	addCorner(edgeChevBarB, 2)

	local edgeUTurnGroup = Instance.new("Frame")
	edgeUTurnGroup.Name = "CurvedUTurnIcon"
	edgeUTurnGroup.Size = UDim2.fromOffset(0, 0)
	edgeUTurnGroup.BackgroundTransparency = 1
	edgeUTurnGroup.Visible = false
	edgeUTurnGroup.Parent = edgeChevronBox
	edgeUI.uTurnGroup = edgeUTurnGroup
	edgeUI.uTurnLegUp = edgeDiamondPip
	edgeUI.uTurnLegDown = edgeDiamondPip
	edgeUI.uTurnTipA = edgeChevBarA
	edgeUI.uTurnTipB = edgeChevBarB

	edgeUI.iconParts = {
		edgeDiamondPip,
		edgeChevBarA,
		edgeChevBarB,
	}

	local edgeDistLbl = Instance.new("TextLabel")
	edgeDistLbl.Name = "DistanceLabel"
	edgeDistLbl.Size = UDim2.new(1, -38, 1, 0)
	edgeDistLbl.Position = UDim2.fromOffset(10, 0)
	edgeDistLbl.BackgroundTransparency = 1
	edgeDistLbl.Font = Enum.Font.FredokaOne
	edgeDistLbl.Text = "28m"
	edgeDistLbl.TextSize = 16
	edgeDistLbl.TextColor3 = COL_TEXT
	edgeDistLbl.TextXAlignment = Enum.TextXAlignment.Right
	edgeDistLbl.TextYAlignment = Enum.TextYAlignment.Center
	edgeDistLbl.Parent = edgeIndicator
	do
		local edgeDistStroke = Instance.new("UIStroke")
		edgeDistStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
		edgeDistStroke.Color = Color3.fromRGB(10, 15, 24)
		edgeDistStroke.Thickness = 1.6
		edgeDistStroke.Transparency = 0.08
		edgeDistStroke.Parent = edgeDistLbl
	end
	edgeUI.distLbl = edgeDistLbl

	sideEdgePill = Instance.new("TextButton")
	sideEdgePill.Name = "SideMissionGuidancePill"
	sideEdgePill.Size = UDim2.fromOffset(0, 0)
	sideEdgePill.BackgroundTransparency = 1
	sideEdgePill.Text = ""
	sideEdgePill.Visible = false
	sideEdgePill.Parent = edgeGui
end

--------------------------------------------------------------------------------
-- 3. INTERACTIVE [M] TACTICAL DEFENSE MAP + CONNECTED RESISTANCE ARCS DRAWER (4 ARCS / 16 CHAPTERS)
--------------------------------------------------------------------------------
local MAP_MODAL_W = 1148
local MAP_MODAL_H = 536

local mapGui = Instance.new("ScreenGui")
mapGui.Name = "WODMapModalGui"
mapGui.IgnoreGuiInset = true
mapGui.ResetOnSpawn = false
mapGui.DisplayOrder = 54
mapGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
mapGui.Parent = playerGui

local mapScale = Instance.new("UIScale")
mapScale.Name = "MapModalAutoScale"
mapScale.Scale = 1.0
mapScale.Parent = mapGui

local mapModal: Frame

local function computeSafeTop(): number
	local insetY = 58
	local ok, inset = pcall(function()
		return GuiService:GetGuiInset()
	end)
	if ok and typeof(inset) == "Vector2" and inset.Y > 0 then
		insetY = math.max(58, inset.Y)
	end
	return math.ceil((insetY + 10) / math.max(0.50, mapScale.Scale))
end

local function updateMapScale()
	local cam = Workspace.CurrentCamera
	if cam and cam.ViewportSize.X > 0 and cam.ViewportSize.Y > 0 then
		local availW = math.max(360, cam.ViewportSize.X - 28)
		local availH = math.max(260, cam.ViewportSize.Y - 70)
		mapScale.Scale = math.clamp(math.min(availW / MAP_MODAL_W, availH / MAP_MODAL_H), 0.50, 1.05)
		if mapModal then
			local safeTop = computeSafeTop()
			local scaledH = cam.ViewportSize.Y / math.max(0.50, mapScale.Scale)
			local centerY = math.max(safeTop + (MAP_MODAL_H * 0.5), (scaledH + safeTop) * 0.5)
			mapModal.Position = UDim2.new(0.5, 0, 0, math.floor(centerY))
		end
	end
end
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	if Workspace.CurrentCamera then
		Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateMapScale)
		updateMapScale()
	end
end)
if Workspace.CurrentCamera then
	Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateMapScale)
end

local mapBackdrop = Instance.new("TextButton")
mapBackdrop.Name = "MapModalBackdrop"
mapBackdrop.Size = UDim2.fromScale(1, 1)
mapBackdrop.BackgroundColor3 = COL_BACKDROP
mapBackdrop.BackgroundTransparency = 0.26
mapBackdrop.BorderSizePixel = 0
mapBackdrop.AutoButtonColor = false
mapBackdrop.Text = ""
mapBackdrop.Active = true
mapBackdrop.Selectable = false
mapBackdrop.Visible = false
mapBackdrop.Parent = mapGui

mapModal = Instance.new("Frame")
mapModal.Name = "InteractiveDefenseMapModal"
mapModal.Size = UDim2.fromOffset(MAP_MODAL_W, MAP_MODAL_H)
mapModal.Position = UDim2.new(0.5, 0, 0.5, 32)
mapModal.AnchorPoint = Vector2.new(0.5, 0.5)
mapModal.Active = true
mapModal.Visible = false
mapModal.Parent = mapBackdrop
styleTacticalPanel(mapModal, COL_AMBER, {
	cornerRadius = 12,
	transparency = 0.03,
	spine = false,
	corners = false,
	elevated = false,
})
updateMapScale()

local refreshRightPanelInfo: () -> ()
local refreshResistanceArcsDrawer: (() -> ())? = nil

local function setMapOpen(open: boolean)
	if mapBackdrop.Visible == open and mapModal.Visible == open then
		return
	end
	mapBackdrop.Visible = open
	mapModal.Visible = open
	player:SetAttribute("WODModalOpen_Map", open)
	if open then
		updateMapScale()
		if refreshResistanceArcsDrawer then
			refreshResistanceArcsDrawer()
		end
		if refreshRightPanelInfo then
			refreshRightPanelInfo()
		end
		if tostring(player:GetAttribute("ActiveModal") or "") ~= "Map" then
			player:SetAttribute("ActiveModal", "Map")
		end
	else
		if tostring(player:GetAttribute("ActiveModal") or "") == "Map" then
			player:SetAttribute("ActiveModal", "")
		end
	end
end

mapBackdrop:GetPropertyChangedSignal("Visible"):Connect(function()
	local vis = mapBackdrop.Visible
	if mapModal.Visible ~= vis then
		mapModal.Visible = vis
	end
	if not vis and player:GetAttribute("WODModalOpen_Map") == true then
		player:SetAttribute("WODModalOpen_Map", false)
	end
end)

mapBackdrop.Activated:Connect(function()
	setMapOpen(false)
end)

player:GetAttributeChangedSignal("ActiveModal"):Connect(function()
	local active = tostring(player:GetAttribute("ActiveModal") or "")
	if active == "Map" then
		if not mapBackdrop.Visible then
			setMapOpen(true)
		end
	elseif mapBackdrop.Visible then
		setMapOpen(false)
	end
end)

-- Map Header: Two-Tier Tactical Command Title + Arc Progress Pill + Liberation Counter Pill + "X" Close Button
local headerActiveStepBadge: TextLabel
local headerLiberationStroke: UIStroke
local headerArcProgressBadge: TextLabel
do
	local mapHeader = Instance.new("Frame")
	mapHeader.Name = "MapHeader"
	mapHeader.Size = UDim2.new(1, -24, 0, 48)
	mapHeader.Position = UDim2.fromOffset(12, 10)
	mapHeader:SetAttribute("MapCategory", "CITY MAP")
	mapHeader.Parent = mapModal
	styleTacticalPanel(mapHeader, SEMANTIC.Cyan, {
		cornerRadius = 9,
		transparency = 0.10,
		spine = true,
		corners = false,
	})

	local mapEyebrow = Instance.new("TextLabel")
	mapEyebrow.Size = UDim2.fromOffset(320, 12)
	mapEyebrow.Position = UDim2.fromOffset(16, 6)
	mapEyebrow.BackgroundTransparency = 1
	mapEyebrow.Font = Enum.Font.GothamBold
	mapEyebrow.Text = "IRONHAVEN TACTICAL COMMAND // [M]"
	mapEyebrow.TextSize = 10
	mapEyebrow.TextColor3 = COL_MUTED
	mapEyebrow.TextXAlignment = Enum.TextXAlignment.Left
	mapEyebrow.Parent = mapHeader

	local mapTitle = Instance.new("TextLabel")
	mapTitle.Size = UDim2.fromOffset(340, 22)
	mapTitle.Position = UDim2.fromOffset(16, 20)
	mapTitle.BackgroundTransparency = 1
	mapTitle.Font = Enum.Font.GothamBlack
	mapTitle.Text = "DEFENSE MAP & RESISTANCE ARCS"
	mapTitle.TextSize = 17
	mapTitle.TextColor3 = COL_TEXT
	mapTitle.TextXAlignment = Enum.TextXAlignment.Left
	mapTitle.Parent = mapHeader

	headerArcProgressBadge = Instance.new("TextLabel")
	headerArcProgressBadge.Name = "HeaderArcProgressBadge"
	headerArcProgressBadge.Size = UDim2.fromOffset(164, 30)
	headerArcProgressBadge.Position = UDim2.new(1, -372, 0.5, -15)
	headerArcProgressBadge.BackgroundColor3 = COL_SLATE
	headerArcProgressBadge.BorderSizePixel = 0
	headerArcProgressBadge.Font = Enum.Font.GothamBlack
	headerArcProgressBadge.Text = "STORY: 0 / 16 CH."
	headerArcProgressBadge.TextSize = 11
	headerArcProgressBadge.TextColor3 = COL_TEXT
	headerArcProgressBadge.Parent = mapHeader
	addCorner(headerArcProgressBadge, 7)
	addStroke(headerArcProgressBadge, COL_STEEL, 1, 0.20)

	headerActiveStepBadge = Instance.new("TextLabel")
	headerActiveStepBadge.Name = "HeaderLiberationCounterBadge"
	headerActiveStepBadge.Size = UDim2.fromOffset(152, 30)
	headerActiveStepBadge.Position = UDim2.new(1, -200, 0.5, -15)
	headerActiveStepBadge.BackgroundColor3 = COL_SLATE
	headerActiveStepBadge.BorderSizePixel = 0
	headerActiveStepBadge.Font = Enum.Font.GothamBlack
	headerActiveStepBadge.Text = "0 / 10 CLEARED"
	headerActiveStepBadge.TextSize = 12
	headerActiveStepBadge.TextColor3 = COL_AMBER
	headerActiveStepBadge.Parent = mapHeader
	addCorner(headerActiveStepBadge, 7)
	headerLiberationStroke = addStroke(headerActiveStepBadge, COL_STEEL, 1, 0.20)

	local mapCloseBtn = Instance.new("TextButton")
	mapCloseBtn.Name = "CloseMapButton"
	mapCloseBtn.Size = UDim2.fromOffset(34, 32)
	mapCloseBtn.Position = UDim2.new(1, -42, 0.5, -16)
	mapCloseBtn.BackgroundColor3 = COL_SLATE
	mapCloseBtn.BorderSizePixel = 0
	mapCloseBtn.Font = Enum.Font.GothamBlack
	mapCloseBtn.Text = "X"
	mapCloseBtn.TextSize = 14
	mapCloseBtn.TextColor3 = COL_TEXT
	mapCloseBtn.Active = true
	mapCloseBtn.Selectable = true
	mapCloseBtn.Parent = mapHeader
	addCorner(mapCloseBtn, 7)
	addStroke(mapCloseBtn, COL_STEEL, 1, 0.20)
	mapCloseBtn.Activated:Connect(function()
		setMapOpen(false)
	end)
end

--------------------------------------------------------------------------------
-- 3A. LEFT DRAWER: CONNECTED RESISTANCE ARCS (4 ARCS / 16 CHAPTERS)
--------------------------------------------------------------------------------
type ResistanceArcEntry = {
	id: string,
	speaker: string,
	title: string,
	permanentBonus: string,
	accentColor: Color3,
}

type ArcCardUI = {
	entry: ResistanceArcEntry,
	card: Frame,
	panelStyle: TacticalPanelHandle,
	speakerLbl: TextLabel,
	chapTagLbl: TextLabel,
	titleLbl: TextLabel,
	bonusPill: TextLabel,
	pips: { { box: Frame, stroke: UIStroke, num: TextLabel, link: Frame? } },
	trackBtn: TextButton,
	trackStroke: UIStroke,
}

local liveSideStoryMapCache = {
	activeArcId = "",
	activeChapter = nil :: number?,
	activeCompleted = false,
	chapterByArc = {} :: { [string]: number },
	completedByArc = {} :: { [string]: boolean },
}

local function resolveResistanceArcList(): { ResistanceArcEntry }
	local out: { ResistanceArcEntry } = {}
	local FALLBACK_ARCS: { ResistanceArcEntry } = {
		{
			id = "VanceXenoLab",
			speaker = "DR. MIRA VANCE // XENO LAB",
			title = "XENO-GENOME CONTAINMENT",
			permanentBonus = "BONUS: +12% WEAPON DMG",
			accentColor = COL_AMBER,
		},
		{
			id = "MetroSurvivors",
			speaker = "CAPT. ELENA CHEN // METRO",
			title = "METRO EVAC CORRIDOR",
			permanentBonus = "BONUS: +15% MAX SHIELD",
			accentColor = COL_AMBER,
		},
		{
			id = "RogueMechSignal",
			speaker = "SGT. JAX IRON // FOUNDRY",
			title = "ROGUE MECH FOUNDRY",
			permanentBonus = "BONUS: +15% TURRET & RAM",
			accentColor = COL_AMBER,
		},
		{
			id = "OrbitalIonProject",
			speaker = "CHIEF SPARKS // SKYLINE GRID",
			title = "ORBITAL ION DEFENDER",
			permanentBonus = "BONUS: +15% CASH & CORES",
			accentColor = COL_AMBER,
		},
	}

	local gcOrder = GameConfig and (GameConfig :: any).SideStoryArcOrder
	local gcMap = GameConfig and ((GameConfig :: any).SideStoryArcs or (GameConfig :: any).ResistanceArcs)
	if type(gcOrder) == "table" and #gcOrder > 0 and type(gcMap) == "table" then
		local accentCycle = { COL_AMBER, COL_AMBER, COL_AMBER, COL_AMBER }
		for idx, rawArcId in ipairs(gcOrder) do
			local arcId = tostring(rawArcId)
			local src = gcMap[arcId]
			if type(src) == "table" then
				local fb = FALLBACK_ARCS[((idx - 1) % #FALLBACK_ARCS) + 1]
				local spk = cleanAscii(tostring(src.Speaker or src.Giver or src.Callsign or src.NPCName or fb.speaker))
				local ttl = cleanAscii(tostring(src.Title or src.ArcTitle or src.Name or fb.title))
				local bns = cleanAscii(tostring(
					src.PermanentBonusText
						or src.CompletionBonusText
						or src.ArcBonusText
						or src.BonusDescription
						or src.PermanentBonus
						or src.BonusText
						or fb.permanentBonus
				))
				if not string.find(string.upper(bns), "BONUS", 1, true) then
					bns = "BONUS: " .. bns
				end
				local acc = if typeof(src.AccentColor) == "Color3"
					then src.AccentColor
					elseif typeof(src.Color) == "Color3" then src.Color
					else accentCycle[((idx - 1) % #accentCycle) + 1]
				table.insert(out, {
					id = arcId,
					speaker = string.upper(spk),
					title = string.upper(ttl),
					permanentBonus = string.upper(bns),
					accentColor = acc,
				})
			end
		end
	end

	if #out == 0 then
		return FALLBACK_ARCS
	end
	return out
end

do
	local arcsDrawer = Instance.new("Frame")
	arcsDrawer.Name = "ConnectedResistanceArcsDrawer"
	arcsDrawer.Size = UDim2.fromOffset(258, 458)
	arcsDrawer.Position = UDim2.fromOffset(12, 66)
	arcsDrawer.Parent = mapModal
	styleTacticalPanel(arcsDrawer, SEMANTIC.Emerald, {
		cornerRadius = 10,
		transparency = 0.10,
		spine = true,
		corners = true,
	})

	local drawerEyebrow = Instance.new("TextLabel")
	drawerEyebrow.Name = "DrawerEyebrow"
	drawerEyebrow.Size = UDim2.new(1, -22, 0, 12)
	drawerEyebrow.Position = UDim2.fromOffset(12, 6)
	drawerEyebrow.BackgroundTransparency = 1
	drawerEyebrow.Font = Enum.Font.GothamBold
	drawerEyebrow.Text = "4 ARCS / 16 CHAPTERS"
	drawerEyebrow.TextSize = 9
	drawerEyebrow.TextColor3 = SEMANTIC.Emerald
	drawerEyebrow.TextXAlignment = Enum.TextXAlignment.Left
	drawerEyebrow.Parent = arcsDrawer

	local drawerTitle = Instance.new("TextLabel")
	drawerTitle.Name = "DrawerTitle"
	drawerTitle.Size = UDim2.new(1, -22, 0, 16)
	drawerTitle.Position = UDim2.fromOffset(12, 18)
	drawerTitle.BackgroundTransparency = 1
	drawerTitle.Font = Enum.Font.GothamBlack
	drawerTitle.Text = "CONNECTED RESISTANCE ARCS"
	drawerTitle.TextSize = 11
	drawerTitle.TextColor3 = COL_TEXT
	drawerTitle.TextXAlignment = Enum.TextXAlignment.Left
	drawerTitle.Parent = arcsDrawer

	local arcsScroll = Instance.new("ScrollingFrame")
	arcsScroll.Name = "ResistanceArcsList"
	arcsScroll.Size = UDim2.new(1, -18, 1, -44)
	arcsScroll.Position = UDim2.fromOffset(11, 38)
	arcsScroll.BackgroundTransparency = 1
	arcsScroll.BorderSizePixel = 0
	arcsScroll.ScrollBarThickness = 3
	arcsScroll.ScrollBarImageColor3 = SEMANTIC.Emerald
	arcsScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	arcsScroll.CanvasSize = UDim2.fromOffset(0, 0)
	arcsScroll.Parent = arcsDrawer

	local arcsLayout = Instance.new("UIListLayout")
	arcsLayout.Padding = UDim.new(0, 5)
	arcsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	arcsLayout.Parent = arcsScroll

	local arcCatalog = resolveResistanceArcList()
	local arcCards: { ArcCardUI } = {}

	local function fireSelectSideStoryArcServer(arcId: string)
		playMapUiPing(1.22)
		liveSideStoryMapCache.activeArcId = arcId
		if Remotes and type(Remotes.GetEvent) == "function" then
			pcall(function()
				Remotes:GetEvent("SelectSideStoryArc"):FireServer(arcId)
			end)
		else
			local remFolder = ReplicatedStorage:FindFirstChild("Remotes")
			local ev = remFolder and remFolder:FindFirstChild("SelectSideStoryArc")
			if ev and ev:IsA("RemoteEvent") then
				ev:FireServer(arcId)
			end
		end
		if refreshResistanceArcsDrawer then
			refreshResistanceArcsDrawer()
		end
	end

	for idx, arc in ipairs(arcCatalog) do
		local card = Instance.new("Frame")
		card.Name = "ArcCard_" .. arc.id
		card.LayoutOrder = idx
		card.Size = UDim2.new(1, -4, 0, 98)
		card.Parent = arcsScroll
		local pStyle = styleTacticalPanel(card, arc.accentColor, {
			cornerRadius = 8,
			transparency = 0.10,
			spine = true,
			corners = false,
		})

		local speakerLbl = Instance.new("TextLabel")
		speakerLbl.Name = "SpeakerCallsign"
		speakerLbl.Size = UDim2.new(1, -66, 0, 12)
		speakerLbl.Position = UDim2.fromOffset(11, 5)
		speakerLbl.BackgroundTransparency = 1
		speakerLbl.Font = Enum.Font.GothamBold
		speakerLbl.Text = arc.speaker
		speakerLbl.TextSize = 8
		speakerLbl.TextTruncate = Enum.TextTruncate.AtEnd
		speakerLbl.TextColor3 = Color3.fromRGB(142, 188, 224)
		speakerLbl.TextXAlignment = Enum.TextXAlignment.Left
		speakerLbl.Parent = card

		local chapTagLbl = Instance.new("TextLabel")
		chapTagLbl.Name = "ChapterProgressTag"
		chapTagLbl.Size = UDim2.fromOffset(48, 13)
		chapTagLbl.Position = UDim2.new(1, -7, 0, 5)
		chapTagLbl.AnchorPoint = Vector2.new(1, 0)
		chapTagLbl.BackgroundColor3 = Color3.fromRGB(10, 16, 26)
		chapTagLbl.BackgroundTransparency = 0.15
		chapTagLbl.BorderSizePixel = 0
		chapTagLbl.Font = Enum.Font.GothamBlack
		chapTagLbl.Text = "CH. 1/4"
		chapTagLbl.TextSize = 8
		chapTagLbl.TextColor3 = arc.accentColor
		chapTagLbl.Parent = card
		addCorner(chapTagLbl, 4)

		local titleLbl = Instance.new("TextLabel")
		titleLbl.Name = "ArcTitle"
		titleLbl.Size = UDim2.new(1, -18, 0, 15)
		titleLbl.Position = UDim2.fromOffset(11, 18)
		titleLbl.BackgroundTransparency = 1
		titleLbl.Font = Enum.Font.GothamBlack
		titleLbl.Text = arc.title
		titleLbl.TextSize = 11
		titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		titleLbl.TextColor3 = COL_TEXT
		titleLbl.TextXAlignment = Enum.TextXAlignment.Left
		titleLbl.Parent = card

		-- 4-Chapter Chain Pips ([1]-[2]-[3]-[4]) + TRACK ARC Button
		local pipsHost = Instance.new("Frame")
		pipsHost.Name = "ChapterPipsHost"
		pipsHost.Size = UDim2.fromOffset(114, 18)
		pipsHost.Position = UDim2.fromOffset(11, 38)
		pipsHost.BackgroundTransparency = 1
		pipsHost.Parent = card

		local cardPips: { { box: Frame, stroke: UIStroke, num: TextLabel, link: Frame? } } = {}
		for pIdx = 1, 4 do
			local xOff = (pIdx - 1) * 28
			local pBox = Instance.new("Frame")
			pBox.Name = "Pip_" .. tostring(pIdx)
			pBox.Size = UDim2.fromOffset(20, 16)
			pBox.Position = UDim2.fromOffset(xOff, 1)
			pBox.BackgroundColor3 = Color3.fromRGB(9, 13, 21)
			pBox.BorderSizePixel = 0
			pBox.Parent = pipsHost
			addCorner(pBox, 4)
			local pSt = addStroke(pBox, COL_STEEL, 1.1, 0.30)

			local pNum = Instance.new("TextLabel")
			pNum.Size = UDim2.fromScale(1, 1)
			pNum.BackgroundTransparency = 1
			pNum.Font = Enum.Font.GothamBlack
			pNum.Text = tostring(pIdx)
			pNum.TextSize = 9
			pNum.TextColor3 = COL_MUTED
			pNum.Parent = pBox

			local linkF: Frame? = nil
			if pIdx < 4 then
				local lf = Instance.new("Frame")
				lf.Size = UDim2.fromOffset(8, 2)
				lf.Position = UDim2.fromOffset(xOff + 20, 8)
				lf.BackgroundColor3 = COL_STEEL
				lf.BackgroundTransparency = 0.35
				lf.BorderSizePixel = 0
				lf.Parent = pipsHost
				linkF = lf
			end

			table.insert(cardPips, { box = pBox, stroke = pSt, num = pNum, link = linkF })
		end

		local trackBtn = Instance.new("TextButton")
		trackBtn.Name = "TrackArcBtn"
		trackBtn.Size = UDim2.fromOffset(86, 22)
		trackBtn.Position = UDim2.new(1, -7, 0, 36)
		trackBtn.AnchorPoint = Vector2.new(1, 0)
		trackBtn.BackgroundColor3 = Color3.fromRGB(16, 28, 44)
		trackBtn.BorderSizePixel = 0
		trackBtn.AutoButtonColor = true
		trackBtn.Font = Enum.Font.GothamBlack
		trackBtn.Text = "TRACK ARC"
		trackBtn.TextSize = 9
		trackBtn.TextColor3 = COL_TEXT
		trackBtn.Parent = card
		addCorner(trackBtn, 5)
		local trackSt = addStroke(trackBtn, arc.accentColor, 1.2, 0.20)

		local bonusPill = Instance.new("TextLabel")
		bonusPill.Name = "PermanentArcBonusPill"
		bonusPill.Size = UDim2.new(1, -18, 0, 20)
		bonusPill.Position = UDim2.fromOffset(11, 68)
		bonusPill.BackgroundColor3 = Color3.fromRGB(10, 22, 30)
		bonusPill.BackgroundTransparency = 0.14
		bonusPill.BorderSizePixel = 0
		bonusPill.Font = Enum.Font.GothamBold
		bonusPill.Text = arc.permanentBonus
		bonusPill.TextSize = 9
		bonusPill.TextTruncate = Enum.TextTruncate.AtEnd
		bonusPill.TextColor3 = COL_EMERALD_HI
		bonusPill.Parent = card
		addCorner(bonusPill, 5)
		addStroke(bonusPill, SEMANTIC.Emerald, 1, 0.45)

		local capturedArcId = arc.id
		trackBtn.Activated:Connect(function()
			fireSelectSideStoryArcServer(capturedArcId)
		end)

		table.insert(arcCards, {
			entry = arc,
			card = card,
			panelStyle = pStyle,
			speakerLbl = speakerLbl,
			chapTagLbl = chapTagLbl,
			titleLbl = titleLbl,
			bonusPill = bonusPill,
			pips = cardPips,
			trackBtn = trackBtn,
			trackStroke = trackSt,
		})
	end

	local function decodeArcProgressJson(): { [string]: any }
		for _, attrKey in ipairs({ "SideStoryArcsJson", "SideStoryProgressJson", "SideStoryStateJson" }) do
			local raw = player:GetAttribute(attrKey)
			if type(raw) == "string" and raw ~= "" then
				local ok, tbl = pcall(HttpService.JSONDecode, HttpService, raw)
				if ok and type(tbl) == "table" then
					return tbl
				end
			end
		end
		return {}
	end

	refreshResistanceArcsDrawer = function()
		local decodedMap = decodeArcProgressJson()
		local jsonActiveArc = if type(decodedMap.ActiveArcId) == "string" and decodedMap.ActiveArcId ~= "" then decodedMap.ActiveArcId else nil
		local jsonArcChapters = if type(decodedMap.ArcChapters) == "table" then decodedMap.ArcChapters else nil
		local jsonCompletedArcs = if type(decodedMap.CompletedArcs) == "table" then decodedMap.CompletedArcs else nil

		local activeArcId = cleanAscii(tostring(
			player:GetAttribute("SideStoryArcId")
				or player:GetAttribute("ActiveSideStoryArc")
				or (if liveSideStoryMapCache.activeArcId ~= "" then liveSideStoryMapCache.activeArcId else nil)
				or jsonActiveArc
				or (if arcCards[1] then arcCards[1].entry.id else "")
		))
		local activeChapAttr = tonumber(player:GetAttribute("SideStoryChapter") or player:GetAttribute("SideStoryChapterIndex") or liveSideStoryMapCache.activeChapter) or 1
		local activeDoneAttr = (player:GetAttribute("SideStoryArcCompleted") == true) or liveSideStoryMapCache.activeCompleted or (activeChapAttr > 4)

		local totalChaptersDone = 0

		for _, ui in ipairs(arcCards) do
			local aid = ui.entry.id
			local isTracked = (aid == activeArcId)
			local arcEntryTbl = decodedMap[aid]

			local isArcDone = (player:GetAttribute("SideStoryCompleted_" .. aid) == true)
				or (player:GetAttribute("SideStoryArcCompleted_" .. aid) == true)
				or (liveSideStoryMapCache.completedByArc[aid] == true)
				or (jsonCompletedArcs ~= nil and jsonCompletedArcs[aid] == true)
				or (type(arcEntryTbl) == "table" and (arcEntryTbl.Completed == true or (tonumber(arcEntryTbl.Chapter) or 1) > 4))
				or (isTracked and activeDoneAttr)

			local arcChap = tonumber(
				player:GetAttribute("SideStoryChapter_" .. aid)
					or player:GetAttribute("SideStoryArcChapter_" .. aid)
					or liveSideStoryMapCache.chapterByArc[aid]
					or (jsonArcChapters and jsonArcChapters[aid])
					or (type(arcEntryTbl) == "table" and (arcEntryTbl.Chapter or arcEntryTbl.ChapterIndex))
					or (type(arcEntryTbl) == "number" and arcEntryTbl)
					or (if isTracked then activeChapAttr else 1)
			) or 1
			if arcChap > 4 then
				isArcDone = true
			end
			local clampedChap = math.clamp(math.floor(arcChap), 1, 4)
			local completedInArc = if isArcDone then 4 else math.max(0, clampedChap - 1)
			totalChaptersDone += completedInArc

			ui.chapTagLbl.Text = if isArcDone then "4/4 DONE" else string.format("CH. %d/4", clampedChap)
			ui.chapTagLbl.TextColor3 = if isArcDone then SEMANTIC.Emerald elseif isTracked then SEMANTIC.Gold else ui.entry.accentColor

			ui.panelStyle.setAccent(if isTracked then SEMANTIC.Emerald else ui.entry.accentColor)
			ui.panelStyle.stroke.Thickness = if isTracked then 2.0 else 1.5
			ui.panelStyle.stroke.Transparency = if isTracked then 0.10 else 0.32

			for pIdx, pSlot in ipairs(ui.pips) do
				local pipDone = isArcDone or (pIdx < clampedChap)
				local pipCurrent = (not isArcDone) and (pIdx == clampedChap)
				if pipDone then
					pSlot.box.BackgroundColor3 = SEMANTIC.Emerald
					pSlot.stroke.Color = COL_EMERALD_HI
					pSlot.num.TextColor3 = Color3.fromRGB(8, 22, 16)
				elseif pipCurrent and isTracked then
					pSlot.box.BackgroundColor3 = Color3.fromRGB(52, 38, 12)
					pSlot.stroke.Color = SEMANTIC.Gold
					pSlot.num.TextColor3 = SEMANTIC.Gold
				elseif pipCurrent then
					pSlot.box.BackgroundColor3 = Color3.fromRGB(16, 26, 40)
					pSlot.stroke.Color = ui.entry.accentColor
					pSlot.num.TextColor3 = COL_TEXT
				else
					pSlot.box.BackgroundColor3 = Color3.fromRGB(9, 13, 21)
					pSlot.stroke.Color = COL_STEEL
					pSlot.num.TextColor3 = COL_MUTED
				end
				if pSlot.link then
					pSlot.link.BackgroundColor3 = if pipDone then SEMANTIC.Emerald else COL_STEEL
					pSlot.link.BackgroundTransparency = if pipDone then 0.06 else 0.40
				end
			end

			if isTracked and not isArcDone then
				ui.trackBtn.Text = "TRACKING"
				ui.trackBtn.BackgroundColor3 = COL_AMBER
				ui.trackBtn.TextColor3 = COL_SLATE
				ui.trackStroke.Color = COL_AMBER
			elseif isArcDone then
				ui.trackBtn.Text = if isTracked then "ACTIVE 4/4" else "COMPLETED"
				ui.trackBtn.BackgroundColor3 = COL_SLATE
				ui.trackBtn.TextColor3 = COL_EMERALD
				ui.trackStroke.Color = COL_EMERALD
			else
				ui.trackBtn.Text = "TRACK ARC"
				ui.trackBtn.BackgroundColor3 = COL_SLATE
				ui.trackBtn.TextColor3 = COL_TEXT
				ui.trackStroke.Color = COL_STEEL
			end
		end

		headerArcProgressBadge.Text = string.format("STORY: %d / 16 CH.", math.clamp(totalChaptersDone, 0, 16))
	end

	refreshResistanceArcsDrawer()
end

-- Center Column: Procedural Leo's City 2D Map Canvas (492x418) + 5-Icon Tactical Legend Below (492x32)
local MAP_CANVAS_W = 492
local MAP_CANVAS_H = 418

local mapCanvas = Instance.new("Frame")
mapCanvas.Name = "Defense2DMapCanvas"
mapCanvas.Size = UDim2.fromOffset(MAP_CANVAS_W, MAP_CANVAS_H)
mapCanvas.Position = UDim2.fromOffset(280, 66)
mapCanvas.BackgroundColor3 = Color3.fromRGB(15, 20, 29)
mapCanvas.ClipsDescendants = true
mapCanvas.BorderSizePixel = 0
mapCanvas.Parent = mapModal
addCorner(mapCanvas, 10)
addStroke(mapCanvas, COL_STEEL, 1, 0.20)

-- Tight city projection bounds fitted to actual Leo's City districts & all 10 waves (zero empty void!)
local worldToMapPx: (Vector3) -> Vector2
local worldToMapUDim2: (Vector3) -> UDim2
local worldToMapPxRaw: (number, number) -> Vector2
do
	local MAP_MIN_X = -1020
	local MAP_MAX_X = 1400
	local MAP_MIN_Z = -1020
	local MAP_MAX_Z = 560
	local MAP_PAD_X = 22
	local MAP_PAD_TOP = 24
	local MAP_PAD_BOT = 24

	worldToMapPx = function(worldPos: Vector3): Vector2
		local u = (worldPos.X - MAP_MIN_X) / (MAP_MAX_X - MAP_MIN_X)
		local v = (worldPos.Z - MAP_MIN_Z) / (MAP_MAX_Z - MAP_MIN_Z)
		local px = MAP_PAD_X + u * (MAP_CANVAS_W - MAP_PAD_X * 2)
		local py = MAP_PAD_TOP + v * (MAP_CANVAS_H - MAP_PAD_TOP - MAP_PAD_BOT)
		return Vector2.new(
			math.clamp(px, 14, MAP_CANVAS_W - 14),
			math.clamp(py, 14, MAP_CANVAS_H - 14)
		)
	end

	worldToMapUDim2 = function(worldPos: Vector3): UDim2
		local p = worldToMapPx(worldPos)
		return UDim2.fromOffset(math.floor(p.X + 0.5), math.floor(p.Y + 0.5))
	end

	worldToMapPxRaw = function(x: number, z: number): Vector2
		local u = (x - MAP_MIN_X) / (MAP_MAX_X - MAP_MIN_X)
		local v = (z - MAP_MIN_Z) / (MAP_MAX_Z - MAP_MIN_Z)
		return Vector2.new(
			MAP_PAD_X + u * (MAP_CANVAS_W - MAP_PAD_X * 2),
			MAP_PAD_TOP + v * (MAP_CANVAS_H - MAP_PAD_TOP - MAP_PAD_BOT)
		)
	end
end

do
	-- Subtle City Block Land Base
	local function makeMapRectRaw(
	name: string,
	minX: number,
	minZ: number,
	maxX: number,
	maxZ: number,
	color: Color3,
	transparency: number,
	zIndex: number,
	cornerRadius: number?
): Frame
	local p0 = worldToMapPxRaw(minX, minZ)
	local p1 = worldToMapPxRaw(maxX, maxZ)
	local f = Instance.new("Frame")
	f.Name = name
	f.Position = UDim2.fromOffset(math.floor(p0.X), math.floor(p0.Y))
	f.Size = UDim2.fromOffset(math.max(2, math.ceil(p1.X - p0.X)), math.max(2, math.ceil(p1.Y - p0.Y)))
	f.BackgroundColor3 = color
	f.BackgroundTransparency = transparency
	f.BorderSizePixel = 0
	f.ZIndex = zIndex
	f.Parent = mapCanvas
	if cornerRadius and cornerRadius > 0 then
		addCorner(f, cornerRadius)
	end
	return f
end

	local function makeMapLabel(name: string, x: number, z: number, text: string, color: Color3, textSize: number, zIndex: number, width: number?)
	local p = worldToMapPxRaw(x, z)
	local lbl = Instance.new("TextLabel")
	lbl.Name = name
	lbl.Size = UDim2.fromOffset(width or 96, textSize + 4)
	lbl.Position = UDim2.fromOffset(math.floor(p.X), math.floor(p.Y))
	lbl.AnchorPoint = Vector2.new(0.5, 0.5)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = text
	lbl.TextSize = textSize
	lbl.TextColor3 = color
	lbl.TextTransparency = 0.08
	lbl.TextStrokeColor3 = Color3.fromRGB(10, 14, 22)
	lbl.TextStrokeTransparency = 0.35
	lbl.ZIndex = zIndex
	lbl.Parent = mapCanvas
	return lbl
end

-- 1. Dark Tactical Coastal Waters (East Harbor Quay + subtle North/West Bay rim)
makeMapRectRaw("EastHarborWater", 1255, -1200, 1600, 800, Color3.fromRGB(10, 20, 34), 0, 1)
makeMapRectRaw("EastHarborWave", 1295, -1200, 1600, 800, Color3.fromRGB(14, 28, 46), 0.35, 1)
makeMapRectRaw("EastSeawall", 1245, -1200, 1262, 800, Color3.fromRGB(46, 58, 76), 0, 2)
makeMapRectRaw("NorthBayWater", -1200, -1200, 1600, -985, Color3.fromRGB(10, 20, 34), 0, 1)
makeMapRectRaw("NorthSeawall", -1200, -990, 1262, -978, Color3.fromRGB(46, 58, 76), 0, 2)
makeMapRectRaw("WestBayWater", -1200, -1200, -995, 800, Color3.fromRGB(10, 20, 34), 0, 1)
makeMapLabel("HarborWaterLabel", 1342, -320, "DEEPWATER HARBOR", COL_MUTED, 7, 2, 58)

-- 2. Muted Tactical Park Zones (Actual WorldBuilderService Coordinates)
makeMapRectRaw("FrostpeakStuntPark", -990, -90, -450, 810, Color3.fromRGB(20, 34, 28), 0.12, 2, 8)
makeMapRectRaw("FrostpeakInnerMeadow", -945, -45, -495, 765, Color3.fromRGB(26, 42, 34), 0.30, 2, 10)
makeMapRectRaw("MiniParkNW", -248, -68, -112, 68, Color3.fromRGB(20, 34, 28), 0.20, 2, 6)
makeMapRectRaw("MiniParkSW", -248, 112, -112, 248, Color3.fromRGB(20, 34, 28), 0.20, 2, 6)
makeMapRectRaw("MiniParkWest", -428, 292, -292, 428, Color3.fromRGB(20, 34, 28), 0.20, 2, 6)

	-- 3. Unified Cool-Slate Tactical Sector Rectangles (Zero Rainbow District Clutter)
	local SECTOR_SLATE_FILL = Color3.fromRGB(28, 36, 49)
	local SECTOR_SLATE_RIM = Color3.fromRGB(52, 64, 84)
	local MAP_DISTRICTS = {
	{ name = "HQ PLAZA", minX = -86, minZ = -86, maxX = 86, maxZ = 86, lx = 0, lz = 44 },
	{ name = "NEON ARCADE", minX = -125, minZ = -390, maxX = 125, maxZ = -125, lx = 0, lz = -210 },
	{ name = "GOLD BANK", minX = 112, minZ = -86, maxX = 420, maxZ = 86, lx = 266, lz = 58 },
	{ name = "FOUNDRY", minX = -425, minZ = 108, maxX = -112, maxZ = 258, lx = -268, lz = 228 },
	{ name = "FUEL DEPOT", minX = -120, minZ = -595, maxX = 120, maxZ = -405, lx = 0, lz = -465 },
	{ name = "STUNT ARENA", minX = -900, minZ = 110, maxX = -480, maxZ = 440, lx = -700, lz = 158 },
	{ name = "DIAMOND FORT", minX = -120, minZ = -865, maxX = 120, maxZ = -610, lx = 0, lz = -665 },
	{ name = "SKYLINE", minX = 235, minZ = -275, maxX = 525, maxZ = -98, lx = 380, lz = -246 },
	{ name = "QUARRY", minX = 225, minZ = -955, maxX = 495, maxZ = -490, lx = 360, lz = -615 },
	{ name = "HARBOR", minX = 510, minZ = -135, maxX = 1245, maxZ = 135, lx = 860, lz = 98 },
}

for _, d in ipairs(MAP_DISTRICTS) do
	local zf = makeMapRectRaw("District_" .. d.name, d.minX, d.minZ, d.maxX, d.maxZ, SECTOR_SLATE_FILL, 0.45, 2, 6)
	addStroke(zf, SECTOR_SLATE_RIM, 1.0, 0.35)
	makeMapLabel("DistrictLbl_" .. d.name, d.lx, d.lz, d.name, COL_MUTED, 8, 4, 88)
end

	-- 4. Procedural Leo's City 180-Stud Road Grid (matches WorldBuilderService; omits inside Frostpeak Park!)
	local PARK_WEST_RX, PARK_EAST_RX = -990, -450
	local PARK_SOUTH_RZ, PARK_NORTH_RZ = -90, 810
	local NS_ROADS = { -990, -810, -630, -450, -270, -90, 0, 90, 270, 450, 630, 810, 990, 1170 }
	local EW_ROADS = { -990, -810, -630, -450, -270, -90, 0, 90, 270, 450 }

	local function drawRoadSegment(x1: number, z1: number, x2: number, z2: number, thickness: number, col: Color3, zIdx: number)
	local p1 = worldToMapPxRaw(x1, z1)
	local p2 = worldToMapPxRaw(x2, z2)
	local seg = Instance.new("Frame")
	seg.BorderSizePixel = 0
	seg.BackgroundColor3 = col
	seg.ZIndex = zIdx
	if math.abs(x1 - x2) < 1 then
		seg.Size = UDim2.fromOffset(thickness, math.max(1, math.ceil(math.abs(p2.Y - p1.Y))))
		seg.Position = UDim2.fromOffset(math.floor(p1.X - thickness * 0.5), math.floor(math.min(p1.Y, p2.Y)))
	else
		seg.Size = UDim2.fromOffset(math.max(1, math.ceil(math.abs(p2.X - p1.X))), thickness)
		seg.Position = UDim2.fromOffset(math.floor(math.min(p1.X, p2.X)), math.floor(p1.Y - thickness * 0.5))
	end
	seg.Parent = mapCanvas
end

for _, rx in ipairs(NS_ROADS) do
	local isMain = (rx == 0 or rx == 360 or rx == -450 or rx == 450)
	local thick = if rx == 0 then 7 elseif isMain then 5 else 3
	local rCol = if rx == 0 then Color3.fromRGB(78, 92, 114) elseif isMain then Color3.fromRGB(60, 72, 92) else Color3.fromRGB(48, 58, 76)
	if rx > PARK_WEST_RX and rx < PARK_EAST_RX then
		drawRoadSegment(rx, -990, rx, PARK_SOUTH_RZ, thick, rCol, 3)
		drawRoadSegment(rx, PARK_NORTH_RZ, rx, 560, thick, rCol, 3)
	else
		drawRoadSegment(rx, -990, rx, 560, thick, rCol, 3)
	end
	if rx == 0 then
		drawRoadSegment(0, -990, 0, 560, 1, Color3.fromRGB(224, 188, 66), 3)
	end
end

for _, rz in ipairs(EW_ROADS) do
	local isMain = (rz == 0 or rz == -90 or rz == 90)
	local thick = if rz == 0 then 6 elseif isMain then 4 else 3
	local rCol = if rz == 0 then Color3.fromRGB(76, 90, 112) elseif isMain then Color3.fromRGB(58, 70, 90) else Color3.fromRGB(48, 58, 76)
	if rz > PARK_SOUTH_RZ and rz < PARK_NORTH_RZ then
		drawRoadSegment(-990, rz, PARK_WEST_RX, rz, thick, rCol, 3)
		drawRoadSegment(PARK_EAST_RX, rz, 1245, rz, thick, rCol, 3)
	else
		drawRoadSegment(-990, rz, 1245, rz, thick, rCol, 3)
	end
	if rz == 0 then
		drawRoadSegment(-90, 0, 1245, 0, 1, Color3.fromRGB(214, 182, 64), 3)
	end
end

-- Named Main Avenue Micro-Labels (subtle, legible, Leo's City avenue names!)
makeMapLabel("AveLblGrand", -22, -310, "GRAND AVE", Color3.fromRGB(178, 198, 224), 7, 4, 62).Rotation = -90
makeMapLabel("AveLblHarbor", 850, -24, "HARBOR PKWY", Color3.fromRGB(186, 206, 232), 7, 4, 72)
makeMapLabel("AveLblBank", 268, -22, "BANK ROW", Color3.fromRGB(246, 214, 112), 7, 4, 58)
makeMapLabel("AveLblPark", -720, 415, "STUNT PARK", Color3.fromRGB(168, 240, 182), 8, 4, 72)

	-- Clean N Compass Rose (top-right inside map canvas)
	local compassRose = Instance.new("Frame")
compassRose.Name = "CompassRoseN"
compassRose.Size = UDim2.fromOffset(30, 30)
compassRose.Position = UDim2.new(1, -10, 0, 10)
compassRose.AnchorPoint = Vector2.new(1, 0)
compassRose.BackgroundColor3 = Color3.fromRGB(14, 20, 30)
compassRose.BackgroundTransparency = 0.14
compassRose.BorderSizePixel = 0
compassRose.ZIndex = 12
compassRose.Parent = mapCanvas
addCorner(compassRose, 15)
addStroke(compassRose, Color3.fromRGB(168, 194, 224), 1.4, 0.25)
do
	local nTipL = Instance.new("Frame")
	nTipL.Size = UDim2.fromOffset(7, 2)
	nTipL.Position = UDim2.new(0.5, -2, 0, 7)
	nTipL.AnchorPoint = Vector2.new(0.5, 0.5)
	nTipL.Rotation = -55
	nTipL.BackgroundColor3 = Color3.fromRGB(255, 86, 76)
	nTipL.BorderSizePixel = 0
	nTipL.ZIndex = 13
	nTipL.Parent = compassRose

	local nTipR = Instance.new("Frame")
	nTipR.Size = UDim2.fromOffset(7, 2)
	nTipR.Position = UDim2.new(0.5, 2, 0, 7)
	nTipR.AnchorPoint = Vector2.new(0.5, 0.5)
	nTipR.Rotation = 55
	nTipR.BackgroundColor3 = Color3.fromRGB(255, 86, 76)
	nTipR.BorderSizePixel = 0
	nTipR.ZIndex = 13
	nTipR.Parent = compassRose

	local nLbl = Instance.new("TextLabel")
	nLbl.Size = UDim2.fromOffset(20, 14)
	nLbl.Position = UDim2.new(0.5, 0, 1, -2)
	nLbl.AnchorPoint = Vector2.new(0.5, 1)
	nLbl.BackgroundTransparency = 1
	nLbl.Font = Enum.Font.GothamBlack
	nLbl.Text = "N"
	nLbl.TextSize = 11
	nLbl.TextColor3 = Color3.new(1, 1, 1)
	nLbl.ZIndex = 13
	nLbl.Parent = compassRose
end
end

local PIN_TIER_COLORS: { [number]: Color3 } = {
	[1] = Color3.fromRGB(58, 178, 238),
	[2] = Color3.fromRGB(48, 134, 250),
	[3] = Color3.fromRGB(242, 176, 34),
	[4] = Color3.fromRGB(244, 108, 36),
	[5] = Color3.fromRGB(162, 74, 248),
	[6] = Color3.fromRGB(238, 48, 68),
}

type MissionSpec = {
	number: number,
	id: string,
	missionId: string,
	title: string,
	districtName: string,
	requiredTier: number,
	tierLabel: string,
	bossTitle: string,
	storyGoal: string,
	summary: string,
	pos: Vector3,
	beaconPos: Vector3,
	mapPinScale: Vector2,
	pinTruePx: Vector2,
	pinDisplayPx: Vector2,
	zoneRect: { pos: Vector2, size: Vector2 },
	reward: number,
	color: Color3,
}

local function stripChapterPrefix(rawTitle: string): string
	local cleaned = scrubFictionalName(rawTitle, "")
	for _ = 1, 3 do
		local nextStr = cleaned
		nextStr = string.gsub(nextStr, "^WAVE%s*%d+%s*[:%-|]%s*", "")
		nextStr = string.gsub(nextStr, "^W%d+%s*[:%-|]%s*", "")
		nextStr = string.gsub(nextStr, "^CHAPTER%s*%d+%s*[:%-|]%s*", "")
		nextStr = string.gsub(nextStr, "^CH%.?%s*%d+%s*[:%-|]%s*", "")
		if nextStr == cleaned then
			break
		end
		cleaned = nextStr
	end
	return cleaned
end

local function isLegacyVexTitle(rawTitle: string): boolean
	local up = string.upper(rawTitle)
	return string.find(up, "VEX", 1, true) ~= nil
		or string.find(up, "LOCKDOWN", 1, true) ~= nil
		or string.find(up, "SHUT DOWN", 1, true) ~= nil
		or string.find(up, "HEIST", 1, true) ~= nil
		or string.find(up, "IRONCLAD", 1, true) ~= nil
end

local function makeMissionEntry(
	num: number,
	id: string,
	missionId: string,
	title: string,
	districtName: string,
	reqTier: number,
	bossTitle: string,
	storyGoal: string,
	pos: Vector3,
	beaconPos: Vector3,
	reward: number,
	color: Color3
): MissionSpec
	local truePx = worldToMapPx(pos)
	local pin = Vector2.new(truePx.X / MAP_CANVAS_W, truePx.Y / MAP_CANVAS_H)
	return {
		number = num,
		id = id,
		missionId = missionId,
		title = title,
		districtName = districtName,
		requiredTier = reqTier,
		tierLabel = string.format("REQUIRED CAR: TIER %d", reqTier),
		bossTitle = bossTitle,
		storyGoal = storyGoal,
		summary = storyGoal,
		pos = pos,
		beaconPos = beaconPos,
		mapPinScale = pin,
		pinTruePx = truePx,
		pinDisplayPx = truePx,
		zoneRect = {
			pos = Vector2.new(math.clamp(pin.X - 0.06, 0.05, 0.85), math.clamp(pin.Y - 0.06, 0.05, 0.85)),
			size = Vector2.new(0.12, 0.12),
		},
		reward = reward,
		color = color,
	}
end

-- Canonical 10 Leo's City Alien Invasion Defense Waves (W1 .. W10; 100% cohesive Alien Defense!)
local MISSIONS: { MissionSpec } = {
	makeMissionEntry(1, "CentralPlaza", "Mission_1_HQProvingChute", "DEFEND HQ OUTSKIRTS", "HQ PLAZA", 1, "ALIEN SKITTER ALPHA", "BLAST INVADING ALIEN SKITTERS & DEFEND LEO'S CITY HQ!", Vector3.new(0, 2.4, -62.5), Vector3.new(0, 2.4, -62.5), 650, Color3.fromRGB(52, 214, 118)),
	makeMissionEntry(2, "NeonArcade", "Mission_2_NeonArcade", "BIO-SPIDER ARCADE SWARM", "NEON ARCADE", 1, "VOID GOLIATH BRUTE", "CLEAR BIO-SPIDER SWARMS & CRUSH THE ARCADE GOLIATH!", Vector3.new(0, 2.4, -325), Vector3.new(0, 2.4, -325), 1200, Color3.fromRGB(224, 58, 146)),
	makeMissionEntry(3, "GoldVaultRow", "Mission_3_GoldBankHeist", "FLYING UFO GOLD BANK", "GOLD BANK", 2, "ALIEN OVERLORD TITAN", "SHOOT DOWN FLYING UFO SAUCERS & DEFEND GOLD BANK ROW!", Vector3.new(335, 2.4, 0), Vector3.new(335, 2.4, 0), 2200, Color3.fromRGB(246, 196, 36)),
	makeMissionEntry(4, "ScrapyardFoundry", "Mission_4_ScrapyardFoundry", "GOLIATH FOUNDRY SIEGE", "FOUNDRY", 2, "FOUNDRY ALIEN OVERLORD", "REPEL VOID GOLIATH BRUTES & BREAK THE FOUNDRY SIEGE!", Vector3.new(-355, 2.4, 180), Vector3.new(-355, 2.4, 180), 3800, Color3.fromRGB(228, 110, 42)),
	makeMissionEntry(5, "FuelDepot", "Mission_5_FuelConvoyDepot", "PLASMA CONVOY INTERCEPT", "TECH DOME", 3, "CONVOY ALIEN OVERLORD", "INTERCEPT VENOM SPITTERS & PLASMA SAUCERS ALONG GRAND AVE!", Vector3.new(0, 2.4, -555), Vector3.new(0, 2.4, -555), 6800, Color3.fromRGB(248, 118, 36)),
	makeMissionEntry(6, "FrostpeakPark", "Mission_6_FrostpeakStuntArena", "FROSTPEAK SAUCER ASSAULT", "STUNT ARENA", 3, "FROSTPEAK ALIEN OVERLORD", "LAUNCH INTO FROSTPEAK ARENA & DOWN THE UFO SQUADRON!", Vector3.new(-730, 2.4, 330), Vector3.new(-730, 2.4, 330), 12500, Color3.fromRGB(78, 212, 58)),
	makeMissionEntry(7, "DiamondFortress", "Mission_7_DiamondFortress", "CYBER FORTRESS BREACH", "CYBER FORT", 4, "FORTRESS ALIEN OVERLORD", "SHATTER VOID ASSAULT PODS & RECLAIM CYBER FORTRESS!", Vector3.new(0, 2.4, -785), Vector3.new(0, 2.4, -785), 24000, Color3.fromRGB(36, 196, 232)),
	makeMissionEntry(8, "DeepwaterHarbor", "Mission_8_DeepwaterHarbor", "HARBOR LEVIATHAN LANDING", "HARBOR", 4, "HARBOR ALIEN LEVIATHAN", "DEFEND DEEPWATER PORT FROM THE HARBOR UFO ARMADA!", Vector3.new(1160, 2.4, 0), Vector3.new(1160, 2.4, 0), 46000, Color3.fromRGB(220, 48, 60)),
	makeMissionEntry(9, "NorthridgeQuarry", "Mission_9_NorthridgeQuarry", "QUARRY METEOR HIVE", "QUARRY", 5, "QUARRY HIVE OVERLORD", "PURGE THE METEOR HIVE GOLIATHS IN NORTHRIDGE QUARRY!", Vector3.new(360, 2.4, -890), Vector3.new(360, 2.4, -890), 86000, Color3.fromRGB(238, 162, 24)),
	makeMissionEntry(10, "SkyscraperCollapse", "Mission_10_SkyscraperCollapse", "FINAL BOSS: ALIEN MOTHERSHIP", "SKYLINE", 5, "MOTHERSHIP OVERLORD", "DEFEAT THE MOTHERSHIP ELITE GUARD & SAVE LEO'S CITY!", Vector3.new(430, 2.4, -180), Vector3.new(430, 2.4, -180), 165000, Color3.fromRGB(168, 82, 246)),
}

-- Sync exact world BossPos coordinates, tiers, mission IDs & rewards from GameConfig (preserving Alien Defense wave titles!)
do
	local cfgList: any = nil
	if GameConfig then
		for _, key in ipairs({ "DemolitionMissions", "DemolitionCrewMissions", "CrewMissions", "Missions" }) do
			local candidate = (GameConfig :: any)[key]
			if type(candidate) == "table" and #candidate >= 10 then
				cfgList = candidate
				break
			end
		end
	end

	for i = 1, 10 do
		local slot = MISSIONS[i]
		local cfg = if type(cfgList) == "table" then cfgList[i] else nil
		if slot and type(cfg) == "table" then
			if type(cfg.Id) == "string" and cfg.Id ~= "" then
				slot.missionId = cfg.Id
			end
			local rawPos = cfg.BossPos or cfg.Position or cfg.ZoneCenter or cfg.Center
			if typeof(rawPos) == "Vector3" then
				slot.pos = rawPos
				slot.beaconPos = Vector3.new(rawPos.X, 1.5, rawPos.Z)
				local truePx = worldToMapPx(rawPos)
				slot.pinTruePx = truePx
				slot.pinDisplayPx = truePx
				slot.mapPinScale = Vector2.new(truePx.X / MAP_CANVAS_W, truePx.Y / MAP_CANVAS_H)
			end
			if type(cfg.RequiredTier or cfg.RecommendedTier) == "number" then
				local rt = math.clamp(math.floor(tonumber(cfg.RequiredTier or cfg.RecommendedTier) or 1), 1, 6)
				slot.requiredTier = rt
				slot.tierLabel = string.format("REQUIRED CAR: TIER %d", rt)
			end
			if type(cfg.BaseReward or cfg.Reward or cfg.RewardCash) == "number" then
				slot.reward = math.max(slot.reward, tonumber(cfg.BaseReward or cfg.Reward or cfg.RewardCash) or slot.reward)
			end
			if typeof(cfg.Color) == "Color3" then
				slot.color = cfg.Color
			end
		end
	end
end

-- Canonical 5 Safe Shelters from GameConfig.SafeShelters (plotted as interactive glowing Cyan Shield Pins!)
type SafeShelterEntry = {
	Id: string,
	Name: string,
	ShortTag: string,
	Center: Vector3,
	Radius: number,
	IsMainLobby: boolean,
	MapPx: Vector2,
}

local SAFE_SHELTERS: { SafeShelterEntry } = {}
do
	local fallbackShelters = {
		{ Id = "HQMainShelter", Name = "HQ DEFENDER BASE", Center = Vector3.new(0, 0, 22), Radius = 30, IsMainLobby = true },
		{ Id = "MidtownShelter", Name = "MIDTOWN SHELTER", Center = Vector3.new(0, 0, -180), Radius = 24, IsMainLobby = false },
		{ Id = "ParkShelter", Name = "PARK SHELTER", Center = Vector3.new(-540, 0, 180), Radius = 24, IsMainLobby = false },
		{ Id = "HarborShelter", Name = "HARBOR SHELTER", Center = Vector3.new(540, 0, -360), Radius = 24, IsMainLobby = false },
		{ Id = "FinancialShelter", Name = "VAULT SHELTER", Center = Vector3.new(-360, 0, -540), Radius = 24, IsMainLobby = false },
	}
	local srcShelters = if GameConfig and type(GameConfig.SafeShelters) == "table" and #GameConfig.SafeShelters > 0
		then GameConfig.SafeShelters
		else fallbackShelters

	for idx, entry in ipairs(srcShelters) do
		local center = if typeof(entry.Center) == "Vector3" then entry.Center else Vector3.zero
		local fullName = cleanAscii(string.upper(tostring(entry.Name or ("SHELTER " .. tostring(idx)))))
		local shortTag = fullName
		shortTag = string.gsub(shortTag, "%s*DEFENDER%s*BASE$", "")
		shortTag = string.gsub(shortTag, "%s*SHELTER$", "")
		if shortTag == "" or shortTag == "HQ" then
			shortTag = if entry.IsMainLobby == true then "HQ BASE" else ("S" .. tostring(idx))
		end
		local shelterId = tostring(entry.Id or ("Shelter_" .. tostring(idx)))
		local basePx = worldToMapPx(center)
		-- Offset + MIDTOWN and + PARK Safe Shelter map pins by 18px so they never collide on top of wave pins 2 and 4!
		if shelterId == "MidtownShelter" or shortTag == "MIDTOWN" then
			basePx += Vector2.new(-18, -6)
		elseif shelterId == "ParkShelter" or shortTag == "PARK" then
			basePx += Vector2.new(-18, -16)
		end
		basePx = Vector2.new(
			math.clamp(basePx.X, 22, MAP_CANVAS_W - 22),
			math.clamp(basePx.Y, 22, MAP_CANVAS_H - 26)
		)
		table.insert(SAFE_SHELTERS, {
			Id = shelterId,
			Name = fullName,
			ShortTag = "+ " .. shortTag,
			Center = center,
			Radius = tonumber(entry.Radius) or 24,
			IsMainLobby = entry.IsMainLobby == true,
			MapPx = basePx,
		})
	end
end

-- Deterministic Minimum Screen-Space Separation Pass (>= 34 px between ALL 10 Wave pins & 5 Cyan Shelter Pins!)
do
	local MIN_PIN_SEP = 34.0
	local MIN_SHELTER_SEP = 36.0
	local n = #MISSIONS
	local pts: { Vector2 } = {}
	for i = 1, n do
		pts[i] = MISSIONS[i].pinTruePx
	end
	for _iter = 1, 56 do
		local movedAny = false
		for i = 1, n do
			for j = i + 1, n do
				local delta = pts[j] - pts[i]
				local d = delta.Magnitude
				if d < MIN_PIN_SEP then
					movedAny = true
					local dir = if d > 0.01 then (delta / d) else Vector2.new(math.cos(j * 1.1), math.sin(j * 1.1))
					local push = (MIN_PIN_SEP - d) * 0.52
					pts[i] -= dir * push
					pts[j] += dir * push
				end
			end
			for sIdx, sh in ipairs(SAFE_SHELTERS) do
				local deltaS = pts[i] - sh.MapPx
				local dS = deltaS.Magnitude
				if dS < MIN_SHELTER_SEP then
					movedAny = true
					local dirS = if dS > 0.01 then (deltaS / dS) else Vector2.new(math.cos((i + sIdx) * 1.3), math.sin((i + sIdx) * 1.3))
					pts[i] += dirS * ((MIN_SHELTER_SEP - dS) * 0.72)
				end
			end
		end
		for i = 1, n do
			pts[i] = Vector2.new(
				math.clamp(pts[i].X, 24, MAP_CANVAS_W - 24),
				math.clamp(pts[i].Y, 26, MAP_CANVAS_H - 28)
			)
		end
		if not movedAny then
			break
		end
	end
	for i = 1, n do
		MISSIONS[i].pinDisplayPx = pts[i]
		MISSIONS[i].mapPinScale = Vector2.new(pts[i].X / MAP_CANVAS_W, pts[i].Y / MAP_CANVAS_H)
		-- Tiny leader line + true anchor dot if pin was nudged > 5px
		local diff = pts[i] - MISSIONS[i].pinTruePx
		if diff.Magnitude > 5.0 then
			local dot = Instance.new("Frame")
			dot.Name = "PinAnchorDot_" .. tostring(i)
			dot.Size = UDim2.fromOffset(5, 5)
			dot.Position = UDim2.fromOffset(math.floor(MISSIONS[i].pinTruePx.X), math.floor(MISSIONS[i].pinTruePx.Y))
			dot.AnchorPoint = Vector2.new(0.5, 0.5)
			dot.BackgroundColor3 = MISSIONS[i].color
			dot.BorderSizePixel = 0
			dot.ZIndex = 4
			dot.Parent = mapCanvas
			addCorner(dot, 3)

			local mid = (MISSIONS[i].pinTruePx + pts[i]) * 0.5
			local line = Instance.new("Frame")
			line.Name = "PinLeaderLine_" .. tostring(i)
			line.Size = UDim2.fromOffset(math.max(2, math.floor(diff.Magnitude)), 2)
			line.Position = UDim2.fromOffset(math.floor(mid.X), math.floor(mid.Y))
			line.AnchorPoint = Vector2.new(0.5, 0.5)
			line.Rotation = math.deg(math.atan2(diff.Y, diff.X))
			line.BackgroundColor3 = MISSIONS[i].color
			line.BackgroundTransparency = 0.25
			line.BorderSizePixel = 0
			line.ZIndex = 4
			line.Parent = mapCanvas
		end
	end
end

local function isPlayerStunnedForFastTravel(): boolean
	if player:GetAttribute("IsStunned") == true or player:GetAttribute("Stunned") == true then
		return true
	end
	local stunUntil = tonumber(player:GetAttribute("StunnedUntil") or player:GetAttribute("AlienStunUntil")) or 0
	if stunUntil > Workspace:GetServerTimeNow() and stunUntil > os.clock() then
		return true
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and (hum.Health <= 0 or hum.PlatformStand == true) then
		return true
	end
	return false
end

-- Active Alien Wave Zone Radar Circle on 2D Defense Map
local activeAlienWaveZone = Instance.new("Frame")
activeAlienWaveZone.Name = "ActiveAlienWaveZone"
activeAlienWaveZone.Size = UDim2.fromOffset(64, 64)
activeAlienWaveZone.Position = worldToMapUDim2(Vector3.zero)
activeAlienWaveZone.AnchorPoint = Vector2.new(0.5, 0.5)
activeAlienWaveZone.BackgroundColor3 = COL_MODE_GOLD
activeAlienWaveZone.BackgroundTransparency = 0.78
activeAlienWaveZone.BorderSizePixel = 0
activeAlienWaveZone.ZIndex = 4
activeAlienWaveZone.Parent = mapCanvas
addCorner(activeAlienWaveZone, 36)
local activeAlienWaveZoneStroke = addStroke(activeAlienWaveZone, COL_MODE_GOLD, 1.8, 0.18)

-- Nearest Active Shelter / Bay Marker on 2D Map
local garageMapPin = Instance.new("Frame")
garageMapPin.Name = "GaragePadMapMarker"
garageMapPin.Size = UDim2.fromOffset(14, 14)
garageMapPin.Position = worldToMapUDim2(DEFAULT_GARAGE_POS)
garageMapPin.AnchorPoint = Vector2.new(0.5, 0.5)
garageMapPin.BackgroundColor3 = COL_MODE_GREEN
garageMapPin.BackgroundTransparency = 0.35
garageMapPin.BorderSizePixel = 0
garageMapPin.ZIndex = 5
garageMapPin.Parent = mapCanvas
addCorner(garageMapPin, 7)

-- 5 Interactive Glowing Emerald Shield Pins for GameConfig.SafeShelters (Safe Shelters & Armory, Click to Fast-Travel!)
local safeShelterHalos: { Frame } = {}
local fastTravelToSafeShelter: ((SafeShelterEntry) -> ())? = nil
do
	for idx, sh in ipairs(SAFE_SHELTERS) do
		local halo = Instance.new("Frame")
		halo.Name = "SafeShelterDomeHalo_" .. tostring(idx)
		halo.Size = UDim2.fromOffset(if sh.IsMainLobby then 36 else 32, if sh.IsMainLobby then 36 else 32)
		halo.Position = UDim2.fromOffset(math.floor(sh.MapPx.X), math.floor(sh.MapPx.Y))
		halo.AnchorPoint = Vector2.new(0.5, 0.5)
		halo.BackgroundColor3 = COL_EMERALD
		halo.BackgroundTransparency = 0.68
		halo.BorderSizePixel = 0
		halo.ZIndex = 9
		halo.Parent = mapCanvas
		addCorner(halo, 20)
		addStroke(halo, COL_EMERALD_HI, 1.3, 0.22)
		table.insert(safeShelterHalos, halo)

		local shBtn = Instance.new("TextButton")
		shBtn.Name = "SafeShelterShieldPin_" .. sh.Id
		shBtn.Size = UDim2.fromOffset(22, 22)
		shBtn.Position = UDim2.fromOffset(math.floor(sh.MapPx.X), math.floor(sh.MapPx.Y))
		shBtn.AnchorPoint = Vector2.new(0.5, 0.5)
		shBtn.BackgroundColor3 = Color3.fromRGB(10, 48, 32)
		shBtn.BorderSizePixel = 0
		shBtn.AutoButtonColor = true
		shBtn.Text = ""
		shBtn.ZIndex = 10
		shBtn.Parent = mapCanvas
		addCorner(shBtn, 7)
		addStroke(shBtn, COL_EMERALD_HI, 2.0, 0.04)

		-- Pure-Vector Glowing Emerald Shield Crest Icon inside 22x22px pin
		local crest = Instance.new("Frame")
		crest.Name = "EmeraldShieldCrest"
		crest.Size = UDim2.fromOffset(12, 13)
		crest.Position = UDim2.fromScale(0.5, 0.5)
		crest.AnchorPoint = Vector2.new(0.5, 0.5)
		crest.BackgroundColor3 = COL_EMERALD
		crest.BorderSizePixel = 0
		crest.Active = false
		crest.ZIndex = 11
		crest.Parent = shBtn
		addCorner(crest, 4)

		local crossH = Instance.new("Frame")
		crossH.Size = UDim2.fromOffset(8, 2)
		crossH.Position = UDim2.fromScale(0.5, 0.5)
		crossH.AnchorPoint = Vector2.new(0.5, 0.5)
		crossH.BackgroundColor3 = Color3.new(1, 1, 1)
		crossH.BorderSizePixel = 0
		crossH.Active = false
		crossH.ZIndex = 12
		crossH.Parent = crest
		addCorner(crossH, 1)

		local crossV = Instance.new("Frame")
		crossV.Size = UDim2.fromOffset(2, 8)
		crossV.Position = UDim2.fromScale(0.5, 0.5)
		crossV.AnchorPoint = Vector2.new(0.5, 0.5)
		crossV.BackgroundColor3 = Color3.new(1, 1, 1)
		crossV.BorderSizePixel = 0
		crossV.Active = false
		crossV.ZIndex = 12
		crossV.Parent = crest
		addCorner(crossV, 1)

		local tagPill = Instance.new("TextLabel")
		tagPill.Name = "ShelterMicroTag"
		tagPill.Size = UDim2.fromOffset(58, 11)
		tagPill.Position = UDim2.new(0.5, 0, 1, 1)
		tagPill.AnchorPoint = Vector2.new(0.5, 0)
		tagPill.BackgroundColor3 = Color3.fromRGB(10, 36, 26)
		tagPill.BackgroundTransparency = 0.08
		tagPill.BorderSizePixel = 0
		tagPill.Font = Enum.Font.GothamBlack
		tagPill.Text = if sh.IsMainLobby then "+ HQ ARMORY" else sh.ShortTag
		tagPill.TextSize = 7
		tagPill.TextColor3 = COL_EMERALD_HI
		tagPill.Active = false
		tagPill.ZIndex = 11
		tagPill.Parent = shBtn
		addCorner(tagPill, 3)

		local capturedShelter = sh
		shBtn.Activated:Connect(function()
			if fastTravelToSafeShelter then
				fastTravelToSafeShelter(capturedShelter)
			end
		end)
	end
end

-- Interactive Cyan Car Pin for Exotic Vehicle Showroom (`ExoticShowroomMapPin`)
local EXOTIC_SHOWROOM_POS = Vector3.new(72, 2, -48)
local exoticShowroomPinBtn = Instance.new("TextButton")
do
	local exPx = worldToMapPx(EXOTIC_SHOWROOM_POS)
	exPx = Vector2.new(math.clamp(exPx.X + 18, 24, MAP_CANVAS_W - 24), math.clamp(exPx.Y - 10, 24, MAP_CANVAS_H - 28))
	exoticShowroomPinBtn.Name = "ExoticShowroomMapPin"
	exoticShowroomPinBtn.Size = UDim2.fromOffset(22, 20)
	exoticShowroomPinBtn.Position = UDim2.fromOffset(math.floor(exPx.X), math.floor(exPx.Y))
	exoticShowroomPinBtn.AnchorPoint = Vector2.new(0.5, 0.5)
	exoticShowroomPinBtn.BackgroundColor3 = Color3.fromRGB(10, 34, 52)
	exoticShowroomPinBtn.BorderSizePixel = 0
	exoticShowroomPinBtn.AutoButtonColor = true
	exoticShowroomPinBtn.Active = true
	exoticShowroomPinBtn.Selectable = true
	exoticShowroomPinBtn.Text = ""
	exoticShowroomPinBtn.ZIndex = 10
	exoticShowroomPinBtn.Parent = mapCanvas
	addCorner(exoticShowroomPinBtn, 6)
	addStroke(exoticShowroomPinBtn, COL_CYAN_EXOTIC_HI, 1.8, 0.06)

	local cab = Instance.new("Frame")
	cab.Size = UDim2.fromOffset(8, 3)
	cab.Position = UDim2.new(0.5, 0, 0, 4)
	cab.AnchorPoint = Vector2.new(0.5, 0)
	cab.BackgroundColor3 = COL_CYAN_EXOTIC_HI
	cab.BorderSizePixel = 0
	cab.Active = false
	cab.ZIndex = 11
	cab.Parent = exoticShowroomPinBtn
	addCorner(cab, 1)

	local chassis = Instance.new("Frame")
	chassis.Size = UDim2.fromOffset(14, 5)
	chassis.Position = UDim2.new(0.5, 0, 0, 7)
	chassis.AnchorPoint = Vector2.new(0.5, 0)
	chassis.BackgroundColor3 = COL_CYAN_EXOTIC
	chassis.BorderSizePixel = 0
	chassis.Active = false
	chassis.ZIndex = 11
	chassis.Parent = exoticShowroomPinBtn
	addCorner(chassis, 2)

	for _, wx in ipairs({ -4, 4 }) do
		local wh = Instance.new("Frame")
		wh.Size = UDim2.fromOffset(3, 3)
		wh.Position = UDim2.new(0.5, wx, 0, 12)
		wh.AnchorPoint = Vector2.new(0.5, 0)
		wh.BackgroundColor3 = Color3.new(1, 1, 1)
		wh.BorderSizePixel = 0
		wh.Active = false
		wh.ZIndex = 12
		wh.Parent = exoticShowroomPinBtn
		addCorner(wh, 2)
	end

	local exTag = Instance.new("TextLabel")
	exTag.Size = UDim2.fromOffset(48, 10)
	exTag.Position = UDim2.new(0.5, 0, 1, 1)
	exTag.AnchorPoint = Vector2.new(0.5, 0)
	exTag.BackgroundColor3 = Color3.fromRGB(8, 26, 42)
	exTag.BackgroundTransparency = 0.08
	exTag.BorderSizePixel = 0
	exTag.Font = Enum.Font.GothamBlack
	exTag.Text = "EXOTICS"
	exTag.TextSize = 7
	exTag.TextColor3 = COL_CYAN_EXOTIC_HI
	exTag.Active = false
	exTag.ZIndex = 11
	exTag.Parent = exoticShowroomPinBtn
	addCorner(exTag, 3)
end

-- Interactive Gold Star Pin for Optional Side Mission (`SideMissionGoldStarPin` with Reward Preview & Click-to-Track / Fast-Travel!)
local sideMissionMapHalo = Instance.new("Frame")
sideMissionMapHalo.Name = "SideMissionStarHalo"
sideMissionMapHalo.Size = UDim2.fromOffset(36, 36)
sideMissionMapHalo.AnchorPoint = Vector2.new(0.5, 0.5)
sideMissionMapHalo.BackgroundColor3 = COL_GOLD_SIDE
sideMissionMapHalo.BackgroundTransparency = 0.65
sideMissionMapHalo.BorderSizePixel = 0
sideMissionMapHalo.Visible = false
sideMissionMapHalo.ZIndex = 11
sideMissionMapHalo.Parent = mapCanvas
addCorner(sideMissionMapHalo, 18)
addStroke(sideMissionMapHalo, COL_VIOLET_SIDE, 1.5, 0.18)

local sideMissionMapPinBtn = Instance.new("TextButton")
sideMissionMapPinBtn.Name = "SideMissionGoldStarPin"
sideMissionMapPinBtn.Size = UDim2.fromOffset(24, 24)
sideMissionMapPinBtn.AnchorPoint = Vector2.new(0.5, 0.5)
sideMissionMapPinBtn.BackgroundColor3 = Color3.fromRGB(38, 24, 52)
sideMissionMapPinBtn.BorderSizePixel = 0
sideMissionMapPinBtn.AutoButtonColor = true
sideMissionMapPinBtn.Active = true
sideMissionMapPinBtn.Selectable = true
sideMissionMapPinBtn.Text = ""
sideMissionMapPinBtn.Visible = false
sideMissionMapPinBtn.ZIndex = 12
sideMissionMapPinBtn.Parent = mapCanvas
addCorner(sideMissionMapPinBtn, 12)
addStroke(sideMissionMapPinBtn, COL_GOLD_SIDE, 2.0, 0.04)

for _, rotDeg in ipairs({ 0, 45 }) do
	local st = Instance.new("Frame")
	st.Size = UDim2.fromOffset(11, 11)
	st.Position = UDim2.fromScale(0.5, 0.5)
	st.AnchorPoint = Vector2.new(0.5, 0.5)
	st.Rotation = rotDeg
	st.BackgroundColor3 = COL_GOLD_SIDE
	st.BorderSizePixel = 0
	st.Active = false
	st.ZIndex = 13
	st.Parent = sideMissionMapPinBtn
	addCorner(st, 2)
end

local sideMissionMapRewardTag = Instance.new("TextLabel")
sideMissionMapRewardTag.Name = "SideMissionRewardPreview"
sideMissionMapRewardTag.Size = UDim2.fromOffset(66, 12)
sideMissionMapRewardTag.Position = UDim2.new(0.5, 0, 1, 2)
sideMissionMapRewardTag.AnchorPoint = Vector2.new(0.5, 0)
sideMissionMapRewardTag.BackgroundColor3 = Color3.fromRGB(22, 16, 36)
sideMissionMapRewardTag.BackgroundTransparency = 0.05
sideMissionMapRewardTag.BorderSizePixel = 0
sideMissionMapRewardTag.Font = Enum.Font.GothamBlack
sideMissionMapRewardTag.Text = "+$3.5K"
sideMissionMapRewardTag.TextSize = 8
sideMissionMapRewardTag.TextColor3 = COL_GOLD_SIDE
sideMissionMapRewardTag.Active = false
sideMissionMapRewardTag.ZIndex = 13
sideMissionMapRewardTag.Parent = sideMissionMapPinBtn
addCorner(sideMissionMapRewardTag, 3)
addStroke(sideMissionMapRewardTag, COL_GOLD_SIDE, 1, 0.28)

-- Dynamic Tiered Alien Spacecraft Raid Teleporter Map Pins (`Workspace.AlienRaidTeleporters`, "SHIP RAID T1/T2/T3" in Violet)
do
	for i = 1, 6 do
		local rHalo = Instance.new("Frame")
		rHalo.Name = "AlienRaidPortalHalo_" .. tostring(i)
		rHalo.Size = UDim2.fromOffset(32, 32)
		rHalo.AnchorPoint = Vector2.new(0.5, 0.5)
		rHalo.BackgroundColor3 = liveSideMission.raidViolationColor
		rHalo.BackgroundTransparency = 0.68
		rHalo.BorderSizePixel = 0
		rHalo.Visible = false
		rHalo.ZIndex = 11
		rHalo.Parent = mapCanvas
		addCorner(rHalo, 16)
		addStroke(rHalo, liveSideMission.raidVioletHi, 1.3, 0.20)

		local rBtn = Instance.new("TextButton")
		rBtn.Name = "AlienRaidTeleporterPin_" .. tostring(i)
		rBtn.Size = UDim2.fromOffset(22, 22)
		rBtn.AnchorPoint = Vector2.new(0.5, 0.5)
		rBtn.BackgroundColor3 = Color3.fromRGB(36, 18, 58)
		rBtn.BorderSizePixel = 0
		rBtn.AutoButtonColor = true
		rBtn.Active = true
		rBtn.Selectable = true
		rBtn.Text = ""
		rBtn.Visible = false
		rBtn.ZIndex = 12
		rBtn.Parent = mapCanvas
		addCorner(rBtn, 11)
		addStroke(rBtn, liveSideMission.raidVioletHi, 1.9, 0.04)

		local portalDiamond = Instance.new("Frame")
		portalDiamond.Size = UDim2.fromOffset(10, 10)
		portalDiamond.Position = UDim2.fromScale(0.5, 0.5)
		portalDiamond.AnchorPoint = Vector2.new(0.5, 0.5)
		portalDiamond.Rotation = 45
		portalDiamond.BackgroundColor3 = liveSideMission.raidViolationColor
		portalDiamond.BorderSizePixel = 0
		portalDiamond.Active = false
		portalDiamond.ZIndex = 13
		portalDiamond.Parent = rBtn
		addCorner(portalDiamond, 2)
		addStroke(portalDiamond, liveSideMission.raidVioletHi, 1.0, 0.12)

		local rTag = Instance.new("TextLabel")
		rTag.Name = "ShipRaidTierTag"
		rTag.Size = UDim2.fromOffset(68, 11)
		rTag.Position = UDim2.new(0.5, 0, 1, 2)
		rTag.AnchorPoint = Vector2.new(0.5, 0)
		rTag.BackgroundColor3 = Color3.fromRGB(24, 12, 40)
		rTag.BackgroundTransparency = 0.05
		rTag.BorderSizePixel = 0
		rTag.Font = Enum.Font.GothamBlack
		rTag.Text = "SHIP RAID T1"
		rTag.TextSize = 7
		rTag.TextColor3 = liveSideMission.raidVioletHi
		rTag.Active = false
		rTag.ZIndex = 13
		rTag.Parent = rBtn
		addCorner(rTag, 3)
		addStroke(rTag, liveSideMission.raidViolationColor, 1.0, 0.25)

		local slotEntry: RaidTeleporterMapPinUI = {
			halo = rHalo,
			btn = rBtn,
			tag = rTag,
			worldPos = nil,
		}
		rBtn.Activated:Connect(function()
			if slotEntry.worldPos and liveSideMission.onDynamicPinActivated then
				liveSideMission.onDynamicPinActivated(slotEntry.worldPos)
			end
		end)
		table.insert(liveSideMission.raidPinPool, slotEntry)
	end

	-- Dynamic Heroic Civic Rescue Map Pins (`Workspace.HeroicCivicMissions`, "BABY", "FIRE", "CAT", "POLICE" in Cyan/Amber)
	for i = 1, 12 do
		local cBtn = Instance.new("TextButton")
		cBtn.Name = "HeroicCivicMissionPin_" .. tostring(i)
		cBtn.Size = UDim2.fromOffset(20, 20)
		cBtn.AnchorPoint = Vector2.new(0.5, 0.5)
		cBtn.BackgroundColor3 = Color3.fromRGB(12, 32, 44)
		cBtn.BorderSizePixel = 0
		cBtn.AutoButtonColor = true
		cBtn.Active = true
		cBtn.Selectable = true
		cBtn.Text = ""
		cBtn.Visible = false
		cBtn.ZIndex = 11
		cBtn.Parent = mapCanvas
		addCorner(cBtn, 6)
		local cStroke = addStroke(cBtn, liveSideMission.civicCyan, 1.8, 0.05)

		local cIcon = Instance.new("Frame")
		cIcon.Size = UDim2.fromOffset(9, 9)
		cIcon.Position = UDim2.fromScale(0.5, 0.5)
		cIcon.AnchorPoint = Vector2.new(0.5, 0.5)
		cIcon.Rotation = 45
		cIcon.BackgroundColor3 = liveSideMission.civicCyan
		cIcon.BorderSizePixel = 0
		cIcon.Active = false
		cIcon.ZIndex = 12
		cIcon.Parent = cBtn
		addCorner(cIcon, 2)

		local cTag = Instance.new("TextLabel")
		cTag.Name = "CivicKindTag"
		cTag.Size = UDim2.fromOffset(44, 11)
		cTag.Position = UDim2.new(0.5, 0, 1, 1)
		cTag.AnchorPoint = Vector2.new(0.5, 0)
		cTag.BackgroundColor3 = Color3.fromRGB(10, 24, 34)
		cTag.BackgroundTransparency = 0.06
		cTag.BorderSizePixel = 0
		cTag.Font = Enum.Font.GothamBlack
		cTag.Text = "BABY"
		cTag.TextSize = 7
		cTag.TextColor3 = liveSideMission.civicCyan
		cTag.Active = false
		cTag.ZIndex = 12
		cTag.Parent = cBtn
		addCorner(cTag, 3)
		local cTagStroke = addStroke(cTag, liveSideMission.civicCyan, 1.0, 0.28)

		local slotEntry: CivicRescueMapPinUI = {
			btn = cBtn,
			stroke = cStroke,
			icon = cIcon,
			tag = cTag,
			tagStroke = cTagStroke,
			worldPos = nil,
		}
		cBtn.Activated:Connect(function()
			if slotEntry.worldPos and liveSideMission.onDynamicPinActivated then
				liveSideMission.onDynamicPinActivated(slotEntry.worldPos)
			end
		end)
		table.insert(liveSideMission.civicPinPool, slotEntry)
	end
end

-- Live Main Alien Wave Target Red Diamond Blips Pool on 2D Map
local MAX_MAP_ALIEN_DIAMONDS = 8
local mapAlienDiamondFrames: { Frame } = {}
for i = 1, MAX_MAP_ALIEN_DIAMONDS do
	local ad = Instance.new("Frame")
	ad.Name = "AlienWaveTargetDiamond_" .. tostring(i)
	ad.Size = UDim2.fromOffset(8, 8)
	ad.AnchorPoint = Vector2.new(0.5, 0.5)
	ad.Rotation = 45
	ad.BackgroundColor3 = COL_CRIMSON_TARGET
	ad.BorderSizePixel = 0
	ad.Visible = false
	ad.ZIndex = 9
	ad.Parent = mapCanvas
	addCorner(ad, 1)
	addStroke(ad, Color3.new(1, 1, 1), 1.0, 0.10)
	table.insert(mapAlienDiamondFrames, ad)
end

-- Bright Glowing Route Line (Player Car -> Active Mission Target)
local mapRouteCasing = Instance.new("Frame")
mapRouteCasing.Name = "ActiveRouteLineCasing"
mapRouteCasing.Size = UDim2.fromOffset(0, 6)
mapRouteCasing.AnchorPoint = Vector2.new(0.5, 0.5)
mapRouteCasing.BackgroundColor3 = Color3.fromRGB(10, 14, 22)
mapRouteCasing.BackgroundTransparency = 0.25
mapRouteCasing.BorderSizePixel = 0
mapRouteCasing.Visible = false
mapRouteCasing.ZIndex = 6
mapRouteCasing.Parent = mapCanvas
addCorner(mapRouteCasing, 3)

local mapRouteLine = Instance.new("Frame")
mapRouteLine.Name = "ActiveRouteLine"
mapRouteLine.Size = UDim2.fromOffset(0, 3)
mapRouteLine.AnchorPoint = Vector2.new(0.5, 0.5)
mapRouteLine.BackgroundColor3 = COL_MODE_GOLD
mapRouteLine.BorderSizePixel = 0
mapRouteLine.Visible = false
mapRouteLine.ZIndex = 7
mapRouteLine.Parent = mapCanvas
addCorner(mapRouteLine, 2)

-- Live Flashing Red/Blue Police Blips Pool (shown whenever wanted!)
local MAX_POLICE_BLIPS = 12
local policeBlipFrames: { Frame } = {}
for i = 1, MAX_POLICE_BLIPS do
	local pb = Instance.new("Frame")
	pb.Name = "PoliceBlip_" .. tostring(i)
	pb.Size = UDim2.fromOffset(10, 10)
	pb.AnchorPoint = Vector2.new(0.5, 0.5)
	pb.BackgroundColor3 = Color3.fromRGB(255, 52, 62)
	pb.BorderSizePixel = 0
	pb.Visible = false
	pb.ZIndex = 10
	pb.Parent = mapCanvas
	addCorner(pb, 5)
	addStroke(pb, Color3.new(1, 1, 1), 1.2, 0)
	table.insert(policeBlipFrames, pb)
end

-- Live Exact Step Target Beacon Pin on 2D Map (Red Diamond for Alien Wave Targets)
local liveTargetMapPin = Instance.new("Frame")
liveTargetMapPin.Name = "LiveStepTargetMapPin"
liveTargetMapPin.Size = UDim2.fromOffset(12, 12)
liveTargetMapPin.Position = worldToMapUDim2(Vector3.zero)
liveTargetMapPin.AnchorPoint = Vector2.new(0.5, 0.5)
liveTargetMapPin.Rotation = 45
liveTargetMapPin.BackgroundColor3 = COL_CRIMSON_TARGET
liveTargetMapPin.BorderSizePixel = 0
liveTargetMapPin.ZIndex = 10
liveTargetMapPin.Parent = mapCanvas
addCorner(liveTargetMapPin, 2)
local liveTargetMapStroke = addStroke(liveTargetMapPin, Color3.new(1, 1, 1), 1.6, 0)

-- Color-Coded Tactical Map Legend Bar (Main Alien Wave Red Diamond, Side Mission Gold Star, Safe Shelters Emerald Shield, Exotic Showroom Cyan Car)
do
	local mapLegendBar = Instance.new("Frame")
	mapLegendBar.Name = "MapLegendBar"
	mapLegendBar.Size = UDim2.fromOffset(MAP_CANVAS_W, 32)
	mapLegendBar.Position = UDim2.fromOffset(280, 492)
	mapLegendBar.Parent = mapModal
	styleTacticalPanel(mapLegendBar, SEMANTIC.Cyan, {
		cornerRadius = 8,
		transparency = 0.10,
		spine = false,
		corners = false,
	})

	local legendItemsHost = Instance.new("Frame")
	legendItemsHost.Name = "LegendRowHost"
	legendItemsHost.Size = UDim2.fromScale(1, 1)
	legendItemsHost.BackgroundTransparency = 1
	legendItemsHost.BorderSizePixel = 0
	legendItemsHost.Parent = mapLegendBar

	local legendLayout = Instance.new("UIListLayout")
	legendLayout.FillDirection = Enum.FillDirection.Horizontal
	legendLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	legendLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	legendLayout.Padding = UDim.new(0, 6)
	legendLayout.Parent = legendItemsHost

	local function addLegendItem(labelText: string, widthPx: number, iconBuilder: (Frame) -> ())
		local item = Instance.new("Frame")
		item.Name = "Legend_" .. labelText
		item.Size = UDim2.fromOffset(widthPx, 22)
		item.BackgroundTransparency = 1
		item.Parent = legendItemsHost

		local iconHost = Instance.new("Frame")
		iconHost.Size = UDim2.fromOffset(15, 15)
		iconHost.Position = UDim2.new(0, 0, 0.5, 0)
		iconHost.AnchorPoint = Vector2.new(0, 0.5)
		iconHost.BackgroundTransparency = 1
		iconHost.Parent = item
		iconBuilder(iconHost)

		local txt = Instance.new("TextLabel")
		txt.Size = UDim2.new(1, -18, 1, 0)
		txt.Position = UDim2.fromOffset(18, 0)
		txt.BackgroundTransparency = 1
		txt.Font = Enum.Font.GothamBlack
		txt.Text = labelText
		txt.TextSize = 9
		txt.TextColor3 = COL_TEXT
		txt.TextXAlignment = Enum.TextXAlignment.Left
		txt.Parent = item
	end

	addLegendItem("YOU", 44, function(host)
		local dot = Instance.new("Frame")
		dot.Size = UDim2.fromOffset(12, 12)
		dot.Position = UDim2.fromScale(0.5, 0.5)
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.BackgroundColor3 = COL_AMBER
		dot.BorderSizePixel = 0
		dot.Parent = host
		addCorner(dot, 6)
		addStroke(dot, Color3.new(1, 1, 1), 1.2, 0)
		local nose = Instance.new("Frame")
		nose.Size = UDim2.fromOffset(3, 4)
		nose.Position = UDim2.new(0.5, 0, 0, 1)
		nose.AnchorPoint = Vector2.new(0.5, 0)
		nose.BackgroundColor3 = Color3.fromRGB(14, 18, 28)
		nose.BorderSizePixel = 0
		nose.Parent = dot
	end)

	addLegendItem("WAVE", 56, function(host)
		local dot = Instance.new("Frame")
		dot.Size = UDim2.fromOffset(10, 10)
		dot.Position = UDim2.fromScale(0.5, 0.5)
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Rotation = 45
		dot.BackgroundColor3 = COL_CRIMSON_TARGET
		dot.BorderSizePixel = 0
		dot.Parent = host
		addCorner(dot, 2)
		addStroke(dot, Color3.new(1, 1, 1), 1.1, 0)
	end)

	addLegendItem("SHIP RAID", 76, function(host)
		local dot = Instance.new("Frame")
		dot.Size = UDim2.fromOffset(10, 10)
		dot.Position = UDim2.fromScale(0.5, 0.5)
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Rotation = 45
		dot.BackgroundColor3 = liveSideMission.raidViolationColor
		dot.BorderSizePixel = 0
		dot.Parent = host
		addCorner(dot, 2)
		addStroke(dot, liveSideMission.raidVioletHi, 1.1, 0)
	end)

	addLegendItem("CIVIC", 54, function(host)
		local dot = Instance.new("Frame")
		dot.Size = UDim2.fromOffset(10, 10)
		dot.Position = UDim2.fromScale(0.5, 0.5)
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Rotation = 45
		dot.BackgroundColor3 = liveSideMission.civicCyan
		dot.BorderSizePixel = 0
		dot.Parent = host
		addCorner(dot, 2)
		addStroke(dot, liveSideMission.civicAmber, 1.1, 0)
	end)

	addLegendItem("SIDE", 50, function(host)
		for _, rotDeg in ipairs({ 0, 45 }) do
			local st = Instance.new("Frame")
			st.Size = UDim2.fromOffset(9, 9)
			st.Position = UDim2.fromScale(0.5, 0.5)
			st.AnchorPoint = Vector2.new(0.5, 0.5)
			st.Rotation = rotDeg
			st.BackgroundColor3 = COL_GOLD_SIDE
			st.BorderSizePixel = 0
			st.Parent = host
			addCorner(st, 2)
		end
	end)

	addLegendItem("SHELTER", 68, function(host)
		local sq = Instance.new("Frame")
		sq.Size = UDim2.fromOffset(12, 13)
		sq.Position = UDim2.fromScale(0.5, 0.5)
		sq.AnchorPoint = Vector2.new(0.5, 0.5)
		sq.BackgroundColor3 = COL_EMERALD
		sq.BorderSizePixel = 0
		sq.Parent = host
		addCorner(sq, 4)
		addStroke(sq, Color3.new(1, 1, 1), 1.0, 0)
		local ch = Instance.new("Frame")
		ch.Size = UDim2.fromOffset(6, 2)
		ch.Position = UDim2.fromScale(0.5, 0.5)
		ch.AnchorPoint = Vector2.new(0.5, 0.5)
		ch.BackgroundColor3 = Color3.new(1, 1, 1)
		ch.BorderSizePixel = 0
		ch.Parent = sq
		local cv = Instance.new("Frame")
		cv.Size = UDim2.fromOffset(2, 6)
		cv.Position = UDim2.fromScale(0.5, 0.5)
		cv.AnchorPoint = Vector2.new(0.5, 0.5)
		cv.BackgroundColor3 = Color3.new(1, 1, 1)
		cv.BorderSizePixel = 0
		cv.Parent = sq
	end)

	addLegendItem("EXOTICS", 68, function(host)
		local cab = Instance.new("Frame")
		cab.Size = UDim2.fromOffset(7, 3)
		cab.Position = UDim2.new(0.5, 0, 0, 3)
		cab.AnchorPoint = Vector2.new(0.5, 0)
		cab.BackgroundColor3 = COL_CYAN_EXOTIC_HI
		cab.BorderSizePixel = 0
		cab.Parent = host
		addCorner(cab, 1)
		local car = Instance.new("Frame")
		car.Size = UDim2.fromOffset(12, 5)
		car.Position = UDim2.new(0.5, 0, 0, 6)
		car.AnchorPoint = Vector2.new(0.5, 0)
		car.BackgroundColor3 = COL_CYAN_EXOTIC
		car.BorderSizePixel = 0
		car.Parent = host
		addCorner(car, 2)
	end)
end

-- Right Side: Brushed-Titanium Selected Sector Dispatch Card (Title + 3 Visual Badges + GO >) & 10-Wave List
local rightPanel = Instance.new("Frame")
rightPanel.Name = "SelectedMissionPanel"
rightPanel.Size = UDim2.fromOffset(352, 458)
rightPanel.Position = UDim2.fromOffset(784, 66)
rightPanel.Parent = mapModal
local rightPanelStyle = styleTacticalPanel(rightPanel, SEMANTIC.Cyan, {
	cornerRadius = 10,
	transparency = 0.10,
	spine = true,
	corners = true,
})
local rightPanelStroke = rightPanelStyle.stroke

local selectedEyebrowLbl = Instance.new("TextLabel")
selectedEyebrowLbl.Name = "SectorDispatchEyebrow"
selectedEyebrowLbl.Size = UDim2.new(1, -24, 0, 12)
selectedEyebrowLbl.Position = UDim2.fromOffset(14, 6)
selectedEyebrowLbl.BackgroundTransparency = 1
selectedEyebrowLbl.Font = Enum.Font.GothamBold
selectedEyebrowLbl.Text = "SECTOR WAVE DISPATCH"
selectedEyebrowLbl.TextSize = 9
selectedEyebrowLbl.TextColor3 = Color3.fromRGB(142, 188, 224)
selectedEyebrowLbl.TextXAlignment = Enum.TextXAlignment.Left
selectedEyebrowLbl.Parent = rightPanel

local selectedTitleLbl = Instance.new("TextLabel")
selectedTitleLbl.Size = UDim2.new(1, -24, 0, 20)
selectedTitleLbl.Position = UDim2.fromOffset(14, 18)
selectedTitleLbl.BackgroundTransparency = 1
selectedTitleLbl.Font = Enum.Font.GothamBlack
selectedTitleLbl.Text = "WAVE 1: DEFEND HQ OUTSKIRTS"
selectedTitleLbl.TextSize = 14
selectedTitleLbl.TextTruncate = Enum.TextTruncate.AtEnd
selectedTitleLbl.TextColor3 = COL_TEXT
selectedTitleLbl.TextXAlignment = Enum.TextXAlignment.Left
selectedTitleLbl.Parent = rightPanel

-- 3 Clean Visual Badges: TIER X | BOSS | +$REWARD
local selectedTierLbl = Instance.new("TextLabel")
selectedTierLbl.Name = "RequiredTierBadge"
selectedTierLbl.Size = UDim2.fromOffset(104, 28)
selectedTierLbl.Position = UDim2.fromOffset(12, 40)
selectedTierLbl.BackgroundColor3 = COL_SLATE
selectedTierLbl.BorderSizePixel = 0
selectedTierLbl.Font = Enum.Font.GothamBlack
selectedTierLbl.Text = "TIER 1"
selectedTierLbl.TextSize = 11
selectedTierLbl.TextColor3 = COL_TEXT
selectedTierLbl.Parent = rightPanel
addCorner(selectedTierLbl, 6)
addStroke(selectedTierLbl, COL_STEEL, 1, 0.20)

local selectedBossLbl = Instance.new("TextLabel")
selectedBossLbl.Name = "BossVisualBadge"
selectedBossLbl.Size = UDim2.fromOffset(104, 28)
selectedBossLbl.Position = UDim2.fromOffset(124, 40)
selectedBossLbl.BackgroundColor3 = COL_SLATE
selectedBossLbl.BorderSizePixel = 0
selectedBossLbl.Font = Enum.Font.GothamBlack
selectedBossLbl.Text = "BOSS"
selectedBossLbl.TextSize = 11
selectedBossLbl.TextColor3 = COL_CRIMSON_TARGET
selectedBossLbl.Parent = rightPanel
addCorner(selectedBossLbl, 6)
addStroke(selectedBossLbl, COL_STEEL, 1, 0.20)

local selectedRewardLbl = Instance.new("TextLabel")
selectedRewardLbl.Name = "ChapterBountyBadge"
selectedRewardLbl.Size = UDim2.fromOffset(104, 28)
selectedRewardLbl.Position = UDim2.fromOffset(236, 40)
selectedRewardLbl.BackgroundColor3 = COL_SLATE
selectedRewardLbl.BorderSizePixel = 0
selectedRewardLbl.Font = Enum.Font.GothamBlack
selectedRewardLbl.Text = "+$650"
selectedRewardLbl.TextSize = 11
selectedRewardLbl.TextColor3 = COL_AMBER
selectedRewardLbl.Parent = rightPanel
addCorner(selectedRewardLbl, 6)
addStroke(selectedRewardLbl, COL_STEEL, 1, 0.20)

-- Action Row: Compact GPS Toggle + High-Contrast Warm-Amber "DEPLOY >" Button
local selectMissionBtn = Instance.new("TextButton")
selectMissionBtn.Name = "SelectOrToggleMissionBtn"
selectMissionBtn.Size = UDim2.fromOffset(82, 40)
selectMissionBtn.Position = UDim2.fromOffset(12, 76)
selectMissionBtn.BackgroundColor3 = COL_SLATE
selectMissionBtn.BorderSizePixel = 0
selectMissionBtn.Font = Enum.Font.GothamBlack
selectMissionBtn.Text = "GPS ON"
selectMissionBtn.TextSize = 11
selectMissionBtn.TextColor3 = COL_TEXT
selectMissionBtn.Active = true
selectMissionBtn.Selectable = true
selectMissionBtn.Parent = rightPanel
addCorner(selectMissionBtn, 8)
addStroke(selectMissionBtn, COL_STEEL, 1, 0.20)

local teleportMissionBtn = Instance.new("TextButton")
teleportMissionBtn.Name = "TeleportToMissionBtn"
teleportMissionBtn.Size = UDim2.fromOffset(238, 40)
teleportMissionBtn.Position = UDim2.fromOffset(102, 76)
teleportMissionBtn.BackgroundColor3 = COL_AMBER
teleportMissionBtn.BorderSizePixel = 0
teleportMissionBtn.Font = Enum.Font.GothamBlack
teleportMissionBtn.Text = "DEPLOY  >"
teleportMissionBtn.TextSize = 16
teleportMissionBtn.TextColor3 = COL_SLATE
teleportMissionBtn.Active = true
teleportMissionBtn.Selectable = true
teleportMissionBtn.Parent = rightPanel
addCorner(teleportMissionBtn, 8)
addStroke(teleportMissionBtn, Color3.fromRGB(251, 191, 36), 1, 0.16)

-- Optional Live Side Mission Quick-Track & Fast-Travel Card inside Right Panel
local sideMissionQuickCard = Instance.new("TextButton")
sideMissionQuickCard.Name = "SideMissionQuickCard"
sideMissionQuickCard.Size = UDim2.new(1, -24, 0, 30)
sideMissionQuickCard.Position = UDim2.fromOffset(12, 124)
sideMissionQuickCard.AutoButtonColor = true
sideMissionQuickCard.Font = Enum.Font.GothamBlack
sideMissionQuickCard.Text = "  SIDE: EGG NEST (+$3.5K +15 CORES)  [GO >]"
sideMissionQuickCard.TextSize = 10
sideMissionQuickCard.TextTruncate = Enum.TextTruncate.AtEnd
sideMissionQuickCard.TextColor3 = COL_GOLD_SIDE
sideMissionQuickCard.Active = true
sideMissionQuickCard.Selectable = true
sideMissionQuickCard.Visible = false
sideMissionQuickCard.Parent = rightPanel
styleTacticalPanel(sideMissionQuickCard, SEMANTIC.Gold, {
	cornerRadius = 7,
	transparency = 0.10,
	spine = true,
	corners = false,
})

-- 10-District Scrollable Side List
local pinListScroll = Instance.new("ScrollingFrame")
pinListScroll.Name = "DemolitionCrewMissionList"
pinListScroll.Size = UDim2.new(1, -24, 0, 310)
pinListScroll.Position = UDim2.fromOffset(12, 128)
pinListScroll.BackgroundTransparency = 1
pinListScroll.BorderSizePixel = 0
pinListScroll.ScrollBarThickness = 4
pinListScroll.ScrollBarImageColor3 = COL_STEEL
pinListScroll.CanvasSize = UDim2.fromOffset(0, #MISSIONS * 30 + 8)
pinListScroll.Parent = rightPanel

local pinListLayout = Instance.new("UIListLayout")
pinListLayout.Padding = UDim.new(0, 3)
pinListLayout.SortOrder = Enum.SortOrder.LayoutOrder
pinListLayout.Parent = pinListScroll

local requestedGarageGuideGoal: Vector3? = nil

local function getRawWaveNumber(): number
	local raw = tonumber(
		player:GetAttribute("AlienWaveNumber")
		or player:GetAttribute("MissionNumber")
		or player:GetAttribute("StoryChapterNumber")
		or player:GetAttribute("MissionStageNum")
		or player:GetAttribute("ActiveMissionStage")
		or player:GetAttribute("MainMissionIndex")
	) or 1
	return math.max(1, math.floor(raw))
end

local function getActiveMissionNumber(): number
	return ((getRawWaveNumber() - 1) % #MISSIONS) + 1
end

local function getMissionTotalCount(): number
	local raw = tonumber(player:GetAttribute("MissionTotalCount") or Workspace:GetAttribute("MissionTotalCount"))
	if raw and raw >= 1 then
		return math.floor(raw)
	end
	if GameConfig then
		local gcTotal = tonumber((GameConfig :: any).TotalAlienWaves or (GameConfig :: any).MissionTotalCount)
		if gcTotal and gcTotal >= 1 then
			return math.floor(gcTotal)
		end
	end
	return #MISSIONS
end

local function isChapterLiberated(chapterIdx: number, activeNum: number): boolean
	if Workspace:GetAttribute("LiberatedChapter_" .. tostring(chapterIdx)) == true then
		return true
	end
	if player:GetAttribute("LiberatedChapter_" .. tostring(chapterIdx)) == true then
		return true
	end
	local prestige = tonumber(player:GetAttribute("MissionPrestige")) or 1
	if prestige > 1 then
		return true
	end
	return chapterIdx < activeNum
end

local function computeLiberatedDistrictCount(activeNum: number, totalCount: number): number
	local rawWave = getRawWaveNumber()
	local clearedWaves = math.max(0, rawWave - 1)
	local attrWavesCleared = tonumber(player:GetAttribute("AlienWavesCleared") or player:GetAttribute("WavesCleared"))
	if attrWavesCleared and attrWavesCleared > clearedWaves then
		clearedWaves = math.floor(attrWavesCleared)
	end
	if totalCount > #MISSIONS then
		return math.clamp(clearedWaves, 0, totalCount)
	end
	local count = 0
	for i = 1, math.min(totalCount, #MISSIONS) do
		if isChapterLiberated(i, activeNum) then
			count += 1
		end
	end
	local attrCount = tonumber(player:GetAttribute("StoryLiberatedCount"))
	if attrCount and attrCount > count then
		count = math.floor(attrCount)
	end
	return math.clamp(math.max(count, clearedWaves), 0, totalCount)
end

liveSideMission.isShelterObjective = function(): boolean
	local verb = string.upper(cleanAscii(tostring(player:GetAttribute("MissionVerb") or "")))
	if verb == "SHELTER" then
		return true
	end
	local rawStep = tonumber(player:GetAttribute("MissionStep"))
	if rawStep ~= nil then
		return math.floor(rawStep) == 3
	end
	return false
end

liveSideMission.resolveGuideVerb = function(): string
	if liveSideMission.isShelterObjective() then
		return "REACH SHELTER"
	end
	local verb = string.upper(cleanAscii(tostring(player:GetAttribute("MissionVerb") or "")))
	local stepLabel = string.upper(cleanAscii(tostring(player:GetAttribute("MissionStepLabel") or "")))
	if verb == "TALK" or string.find(stepLabel, "TALK", 1, true) or string.find(stepLabel, "SPEAK", 1, true) or string.find(stepLabel, "MEET", 1, true) then
		return "TALK"
	elseif verb == "FIRE" or string.find(stepLabel, "FIRE", 1, true) or string.find(stepLabel, "FLAME", 1, true) or string.find(stepLabel, "EXTINGUISH", 1, true) then
		return "FIRE"
	elseif verb == "POLICE" or string.find(stepLabel, "POLICE", 1, true) or string.find(stepLabel, "BARRICADE", 1, true) then
		return "POLICE"
	elseif
		verb == "RESCUE"
		or verb == "BABY"
		or verb == "BABIES"
		or verb == "CAT"
		or verb == "CATS"
		or string.find(stepLabel, "RESCUE", 1, true)
		or string.find(stepLabel, "BABY", 1, true)
		or string.find(stepLabel, "BABIES", 1, true)
		or string.find(stepLabel, "CAT", 1, true)
		or string.find(stepLabel, "SAVE", 1, true)
		or string.find(stepLabel, "SURVIVOR", 1, true)
	then
		return "RESCUE"
	elseif verb == "ACTIVATE" or verb == "DEVICE" or string.find(stepLabel, "ACTIVATE", 1, true) or string.find(stepLabel, "POWER UP", 1, true) or string.find(stepLabel, "PYLON", 1, true) or string.find(stepLabel, "RELAY", 1, true) then
		return "ACTIVATE"
	elseif verb == "COLLECT" or string.find(stepLabel, "COLLECT", 1, true) or string.find(stepLabel, "GATHER", 1, true) or string.find(stepLabel, "SAMPLE", 1, true) then
		return "COLLECT"
	elseif verb == "RAID" or string.find(stepLabel, "SPACECRAFT", 1, true) or string.find(stepLabel, "MOTHERSHIP", 1, true) or string.find(stepLabel, "SHIP RAID", 1, true) then
		return "SHIP RAID"
	elseif tonumber(player:GetAttribute("MissionStep")) == 2 then
		return "RAID BOSS"
	end
	return "FIGHT"
end

local function getActiveMissionStep(): number
	local rawStep = tonumber(player:GetAttribute("MissionStep"))
	if rawStep and rawStep >= 1 then
		return math.clamp(math.floor(rawStep), 1, 3)
	end
	local mode = string.upper(tostring(player:GetAttribute("MissionTargetColorMode") or ""))
	if mode == "BOSS" or mode == "RED" or mode == "ORANGE" then
		return 2
	elseif liveSideMission.isShelterObjective() then
		return 3
	end
	return 1
end

local function resolveStepColorMode(): TargetColorMode
	local rawMode = string.upper(cleanAscii(tostring(player:GetAttribute("MissionTargetColorMode") or "")))
	if rawMode == "BOSS" or rawMode == "PURPLE" or rawMode == "RED" or rawMode == "ORANGE" then
		return "BOSS"
	elseif rawMode == "GREEN" or rawMode == "SHELTER" or rawMode == "CYAN" or rawMode == "SAFE" or rawMode == "EMERALD" then
		return "GREEN"
	elseif rawMode == "GOLD" or rawMode == "ALIEN" or rawMode == "YELLOW" then
		return "GOLD"
	end
	local step = getActiveMissionStep()
	if step == 2 then
		return "BOSS"
	elseif step == 3 then
		return "GREEN"
	end
	return "GOLD"
end

type PinUIRefs = {
	btn: TextButton,
	stroke: UIStroke,
	freeHalo: Frame,
	statusBadge: TextLabel,
	bossIcon: Frame,
	row: TextButton,
	rowTitleLbl: TextLabel,
	rowStepTag: TextLabel,
}

local selectedMission: MissionSpec = MISSIONS[1]
local circularPinUIs: { [number]: PinUIRefs } = {}

local function setGpsEnabled(enabled: boolean)
	gpsEnabled = enabled
	player:SetAttribute("WODGpsEnabled", enabled)
	if not enabled then
		requestedGarageGuideGoal = nil
		hideAll3DGuides()
	end
	if refreshRightPanelInfo then
		refreshRightPanelInfo()
	end
end

player:GetAttributeChangedSignal("WODRequestGarageGPS"):Connect(function()
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	requestedGarageGuideGoal = resolveNearestGaragePad(root and root.Position or nil)
	if not gpsEnabled then
		setGpsEnabled(true)
	end
end)

refreshRightPanelInfo = function()
	local m = selectedMission
	local activeNum = getActiveMissionNumber()
	local totalCount = getMissionTotalCount()
	local isCurrentActive = (m.number == activeNum)
	local isLiberated = isChapterLiberated(m.number, activeNum)
	local freedCount = computeLiberatedDistrictCount(activeNum, totalCount)

	local liveReward = tonumber(player:GetAttribute("MissionReward") or player:GetAttribute("ActiveMissionReward"))
	local liveStoryTitle = stripChapterPrefix(tostring(player:GetAttribute("StoryChapterTitle") or ""))

	-- Header live wave counter pill ("X / 50 CLEARED" or "X / 10 CLEARED")
	headerActiveStepBadge.Text = string.format("%d / %d CLEARED", freedCount, totalCount)
	if freedCount >= totalCount then
		headerActiveStepBadge.BackgroundColor3 = COL_EMERALD
		headerActiveStepBadge.TextColor3 = COL_SLATE
		headerLiberationStroke.Color = COL_EMERALD
	else
		headerActiveStepBadge.BackgroundColor3 = COL_SLATE
		headerActiveStepBadge.TextColor3 = COL_AMBER
		headerLiberationStroke.Color = COL_STEEL
	end

	-- Optional Side Mission quick-track & fast-travel banner in right panel
	local sideActive, sidePos, sideShortTitle, sideCash, sideCores = readSideMissionInfo()
	if sideActive and sidePos then
		sideMissionQuickCard.Visible = true
		sideMissionQuickCard.Text = string.format(
			"  SIDE: %s (%s +%d CORES)  [GO >]",
			sideShortTitle,
			formatShortRewardMoney(sideCash),
			sideCores
		)
		pinListScroll.Position = UDim2.fromOffset(12, 160)
		pinListScroll.Size = UDim2.new(1, -24, 0, 286)
	else
		sideMissionQuickCard.Visible = false
		pinListScroll.Position = UDim2.fromOffset(12, 128)
		pinListScroll.Size = UDim2.new(1, -24, 0, 318)
	end

	if refreshResistanceArcsDrawer then
		refreshResistanceArcsDrawer()
	end

	local liveStepLabel = cleanAscii(string.upper(tostring(player:GetAttribute("MissionStepLabel") or "")))
	if isCurrentActive then
		local activeVerb = liveSideMission.resolveGuideVerb()
		if liveSideMission.isShelterObjective() then
			selectedEyebrowLbl.Text = "SECTOR CLEAR // REACH SAFE SHELTER"
			selectedEyebrowLbl.TextColor3 = COL_EMERALD_HI
		elseif liveStepLabel ~= "" then
			selectedEyebrowLbl.Text = string.format("%s // %s", activeVerb, liveStepLabel)
			selectedEyebrowLbl.TextTruncate = Enum.TextTruncate.AtEnd
			selectedEyebrowLbl.TextColor3 = COL_AMBER
		else
			selectedEyebrowLbl.Text = "ACTIVE WAVE OBJECTIVE // " .. activeVerb
			selectedEyebrowLbl.TextColor3 = Color3.fromRGB(142, 188, 224)
		end
	else
		selectedEyebrowLbl.Text = "SECTOR WAVE DISPATCH"
		selectedEyebrowLbl.TextColor3 = Color3.fromRGB(142, 188, 224)
	end

	local displayTitle = m.title
	if isCurrentActive and liveStoryTitle ~= "" and not isLegacyVexTitle(liveStoryTitle) then
		displayTitle = liveStoryTitle
	end
	displayTitle = stripChapterPrefix(displayTitle)
	if displayTitle == "" then
		displayTitle = m.title
	end
	local shownWaveNum = if isCurrentActive then getRawWaveNumber() else m.number
	selectedTitleLbl.Text = string.format("WAVE %d: %s", shownWaveNum, displayTitle)

	-- 3 Clean Matte Badges: TIER X | ALIEN BOSS | +$REWARD
	selectedTierLbl.Text = string.format("TIER %d", m.requiredTier)
	selectedTierLbl.BackgroundColor3 = COL_SLATE
	selectedTierLbl.TextColor3 = COL_TEXT

	selectedBossLbl.Text = if isLiberated then "CLEARED" else "ALIEN BOSS"
	selectedBossLbl.BackgroundColor3 = COL_SLATE
	selectedBossLbl.TextColor3 = if isLiberated then COL_EMERALD else COL_CRIMSON_TARGET

	local shownReward = if isCurrentActive and liveReward and liveReward > 0 then liveReward else m.reward
	selectedRewardLbl.Text = "+$" .. formatNumber(shownReward)

	if isCurrentActive then
		if gpsEnabled then
			selectMissionBtn.Text = "GPS ON"
			selectMissionBtn.BackgroundColor3 = COL_SLATE
			selectMissionBtn.TextColor3 = COL_AMBER
		else
			selectMissionBtn.Text = "GPS OFF"
			selectMissionBtn.BackgroundColor3 = COL_SLATE
			selectMissionBtn.TextColor3 = COL_MUTED
		end
	else
		selectMissionBtn.Text = "GPS"
		selectMissionBtn.BackgroundColor3 = COL_SLATE
		selectMissionBtn.TextColor3 = COL_TEXT
	end

	teleportMissionBtn.Text = "DEPLOY  >"
	teleportMissionBtn.BackgroundColor3 = COL_AMBER
	teleportMissionBtn.TextColor3 = COL_SLATE

	rightPanelStroke.Color = if isCurrentActive then COL_AMBER else COL_STEEL

	for idx, ui in pairs(circularPinUIs) do
		local spec = MISSIONS[idx]
		local isSel = (idx == m.number)
		local isAct = (idx == activeNum)
		local isFree = isChapterLiberated(idx, activeNum)

		ui.btn.Size = if isSel then UDim2.fromOffset(30, 30) elseif isAct then UDim2.fromOffset(28, 28) else UDim2.fromOffset(26, 26)
		ui.btn.BackgroundColor3 = if isFree
			then COL_EMERALD
			elseif isAct then COL_AMBER
			else COL_CARD
		ui.btn.TextColor3 = if isAct and not isFree then COL_SLATE else COL_TEXT
		ui.stroke.Thickness = if isSel then 2.2 elseif isAct then 1.8 else 1.2
		ui.stroke.Color = if isFree
			then COL_EMERALD_HI
			elseif isSel or isAct then COL_AMBER
			else COL_STEEL

		ui.freeHalo.Visible = isFree
		ui.bossIcon.Visible = not isFree

		if isFree then
			ui.statusBadge.Text = "CLEAR"
			ui.statusBadge.BackgroundColor3 = COL_SLATE
			ui.statusBadge.TextColor3 = COL_EMERALD
		else
			ui.statusBadge.Text = "T" .. tostring(spec.requiredTier)
			ui.statusBadge.BackgroundColor3 = if isAct then COL_AMBER else COL_SLATE
			ui.statusBadge.TextColor3 = if isAct then COL_SLATE else COL_MUTED
		end

		ui.row.BackgroundColor3 = if isSel then Color3.fromRGB(29, 38, 54) elseif isAct then Color3.fromRGB(24, 32, 46) else COL_SLATE
		ui.rowTitleLbl.TextColor3 = if isFree then COL_EMERALD elseif isAct then COL_TEXT else COL_MUTED

		if isFree then
			ui.rowStepTag.Text = "CLEAR"
			ui.rowStepTag.BackgroundColor3 = COL_CARD
			ui.rowStepTag.TextColor3 = COL_EMERALD
		elseif isAct then
			ui.rowStepTag.Text = "ACTIVE"
			ui.rowStepTag.BackgroundColor3 = COL_AMBER
			ui.rowStepTag.TextColor3 = COL_SLATE
		else
			ui.rowStepTag.Text = string.format("T%d | $%s", spec.requiredTier, if spec.reward >= 1000 then string.format("%dK", math.floor(spec.reward / 1000)) else tostring(spec.reward))
			ui.rowStepTag.BackgroundColor3 = COL_CARD
			ui.rowStepTag.TextColor3 = COL_MUTED
		end
	end
end

local function selectMissionInUI(spec: MissionSpec)
	selectedMission = spec
	refreshRightPanelInfo()
end

-- Create 10 De-Overlapped Wave Pins (Emerald FREE glow vs Smash Tier + Alien Boss Icon) + Side-List Rows
for _, m in ipairs(MISSIONS) do
	local pinBtn = Instance.new("TextButton")
	pinBtn.Name = "MissionCirclePin_" .. tostring(m.number)
	pinBtn.Size = UDim2.fromOffset(26, 26)
	pinBtn.Position = UDim2.fromOffset(math.floor(m.pinDisplayPx.X), math.floor(m.pinDisplayPx.Y))
	pinBtn.AnchorPoint = Vector2.new(0.5, 0.5)
	pinBtn.BackgroundColor3 = m.color
	pinBtn.BorderSizePixel = 0
	pinBtn.Font = Enum.Font.GothamBlack
	pinBtn.Text = tostring(m.number)
	pinBtn.TextSize = 13
	pinBtn.TextColor3 = Color3.new(1, 1, 1)
	pinBtn.TextStrokeColor3 = Color3.fromRGB(10, 14, 22)
	pinBtn.TextStrokeTransparency = 0.25
	pinBtn.Active = true
	pinBtn.Selectable = true
	pinBtn.ZIndex = 8
	pinBtn.Parent = mapCanvas
	addCorner(pinBtn, 16)
	local pStroke = addStroke(pinBtn, Color3.fromRGB(12, 18, 28), 1.8, 0)

	-- Soft Emerald Liberation Glow Halo behind pin when chapter is freed
	local freeHalo = Instance.new("Frame")
	freeHalo.Name = "LiberatedEmeraldGlow"
	freeHalo.Size = UDim2.new(1, 8, 1, 8)
	freeHalo.Position = UDim2.fromScale(0.5, 0.5)
	freeHalo.AnchorPoint = Vector2.new(0.5, 0.5)
	freeHalo.BackgroundColor3 = COL_MODE_GREEN
	freeHalo.BackgroundTransparency = 0.68
	freeHalo.BorderSizePixel = 0
	freeHalo.Visible = false
	freeHalo.ZIndex = 7
	freeHalo.Parent = pinBtn
	addCorner(freeHalo, 20)
	addStroke(freeHalo, COL_MODE_GREEN_HI, 1.4, 0.25)

	-- Top-Right Pure-Vector Alien Overlord Boss Crest on active/upcoming waves (zero Unicode!)
	local bossIcon = Instance.new("Frame")
	bossIcon.Name = "AlienBossVectorCrest"
	bossIcon.Size = UDim2.fromOffset(13, 12)
	bossIcon.Position = UDim2.new(1, 4, 0, -4)
	bossIcon.AnchorPoint = Vector2.new(1, 0)
	bossIcon.BackgroundColor3 = Color3.fromRGB(20, 14, 24)
	bossIcon.BorderSizePixel = 0
	bossIcon.ZIndex = 10
	bossIcon.Parent = pinBtn
	addCorner(bossIcon, 3)
	addStroke(bossIcon, COL_MODE_BOSS, 1.2, 0.05)
	do
		local horn = Instance.new("Frame")
		horn.Size = UDim2.fromOffset(3, 3)
		horn.Position = UDim2.new(0.5, 0, 0, -2)
		horn.AnchorPoint = Vector2.new(0.5, 0)
		horn.BackgroundColor3 = COL_MODE_BOSS_HI
		horn.BorderSizePixel = 0
		horn.ZIndex = 11
		horn.Parent = bossIcon
		addCorner(horn, 1)

		local eyeL = Instance.new("Frame")
		eyeL.Size = UDim2.fromOffset(3, 2)
		eyeL.Position = UDim2.fromOffset(2, 4)
		eyeL.BackgroundColor3 = Color3.fromRGB(255, 76, 42)
		eyeL.BorderSizePixel = 0
		eyeL.ZIndex = 11
		eyeL.Parent = bossIcon

		local eyeR = Instance.new("Frame")
		eyeR.Size = UDim2.fromOffset(3, 2)
		eyeR.Position = UDim2.new(1, -5, 0, 4)
		eyeR.BackgroundColor3 = Color3.fromRGB(255, 76, 42)
		eyeR.BorderSizePixel = 0
		eyeR.ZIndex = 11
		eyeR.Parent = bossIcon

		local grille = Instance.new("Frame")
		grille.Size = UDim2.fromOffset(7, 2)
		grille.Position = UDim2.new(0.5, 0, 1, -2)
		grille.AnchorPoint = Vector2.new(0.5, 1)
		grille.BackgroundColor3 = COL_AMBER
		grille.BorderSizePixel = 0
		grille.ZIndex = 11
		grille.Parent = bossIcon
	end

	-- Bottom Status Pill: Emerald "FREE" when cleared, or Smash Tier "T1..T5" on active/upcoming Alien waves
	local statusBadge = Instance.new("TextLabel")
	statusBadge.Name = "PinStatusBadge"
	statusBadge.Size = UDim2.fromOffset(30, 11)
	statusBadge.Position = UDim2.new(0.5, 0, 1, 1)
	statusBadge.AnchorPoint = Vector2.new(0.5, 0)
	statusBadge.BackgroundColor3 = PIN_TIER_COLORS[m.requiredTier] or COL_AMBER
	statusBadge.BorderSizePixel = 0
	statusBadge.Font = Enum.Font.GothamBlack
	statusBadge.Text = "T" .. tostring(m.requiredTier)
	statusBadge.TextSize = 8
	statusBadge.TextColor3 = Color3.fromRGB(10, 14, 22)
	statusBadge.Visible = true
	statusBadge.ZIndex = 9
	statusBadge.Parent = pinBtn
	addCorner(statusBadge, 4)

	local rowBtn = Instance.new("TextButton")
	rowBtn.Name = "MissionRow_" .. tostring(m.number)
	rowBtn.LayoutOrder = m.number
	rowBtn.Size = UDim2.new(1, -6, 0, 27)
	rowBtn.BackgroundColor3 = COL_CARD
	rowBtn.BorderSizePixel = 0
	rowBtn.Active = true
	rowBtn.Selectable = true
	rowBtn.Text = ""
	rowBtn.Parent = pinListScroll
	addCorner(rowBtn, 6)

	local rowTitleLbl = Instance.new("TextLabel")
	rowTitleLbl.Name = "RowChapterTitle"
	rowTitleLbl.Size = UDim2.new(1, -78, 1, 0)
	rowTitleLbl.Position = UDim2.fromOffset(8, 0)
	rowTitleLbl.BackgroundTransparency = 1
	rowTitleLbl.Font = Enum.Font.GothamBlack
	rowTitleLbl.Text = string.format("W%d  %s", m.number, m.title)
	rowTitleLbl.TextSize = 10
	rowTitleLbl.TextTruncate = Enum.TextTruncate.AtEnd
	rowTitleLbl.TextColor3 = Color3.fromRGB(238, 244, 252)
	rowTitleLbl.TextXAlignment = Enum.TextXAlignment.Left
	rowTitleLbl.Parent = rowBtn

	local rowStepTag = Instance.new("TextLabel")
	rowStepTag.Name = "RowStepOrRewardTag"
	rowStepTag.Size = UDim2.fromOffset(66, 19)
	rowStepTag.Position = UDim2.new(1, -70, 0.5, -9)
	rowStepTag.BackgroundColor3 = COL_SLATE
	rowStepTag.BorderSizePixel = 0
	rowStepTag.Font = Enum.Font.GothamBlack
	rowStepTag.Text = "+$" .. formatNumber(m.reward)
	rowStepTag.TextSize = 9
	rowStepTag.TextColor3 = COL_EMERALD
	rowStepTag.Parent = rowBtn
	addCorner(rowStepTag, 4)

	circularPinUIs[m.number] = {
		btn = pinBtn,
		stroke = pStroke,
		freeHalo = freeHalo,
		statusBadge = statusBadge,
		bossIcon = bossIcon,
		row = rowBtn,
		rowTitleLbl = rowTitleLbl,
		rowStepTag = rowStepTag,
	}

	pinBtn.Activated:Connect(function()
		selectMissionInUI(m)
	end)
	rowBtn.Activated:Connect(function()
		selectMissionInUI(m)
	end)
end

local activeStageRing = Instance.new("Frame")
activeStageRing.Name = "ActiveMissionMapRing"
activeStageRing.Size = UDim2.fromOffset(38, 38)
activeStageRing.Position = UDim2.fromScale(0.50, 0.50)
activeStageRing.AnchorPoint = Vector2.new(0.5, 0.5)
activeStageRing.BackgroundTransparency = 1
activeStageRing.ZIndex = 5
activeStageRing.Parent = mapCanvas
addCorner(activeStageRing, 19)
local activeStageRingStroke = addStroke(activeStageRing, COL_MODE_GOLD, 2.0, 0.15)

local playerMapArrow = Instance.new("Frame")
playerMapArrow.Name = "LivePlayerMapChevron"
playerMapArrow.Size = UDim2.fromOffset(20, 20)
playerMapArrow.Position = UDim2.fromScale(0.50, 0.50)
playerMapArrow.AnchorPoint = Vector2.new(0.5, 0.5)
playerMapArrow.BackgroundColor3 = COL_AMBER
playerMapArrow.BorderSizePixel = 0
playerMapArrow.ZIndex = 11
playerMapArrow.Parent = mapCanvas
addCorner(playerMapArrow, 10)
addStroke(playerMapArrow, Color3.new(1, 1, 1), 1.8, 0)
do
	local ptr = Instance.new("Frame")
	ptr.Size = UDim2.fromOffset(5, 9)
	ptr.Position = UDim2.new(0.5, 0, 0, 2)
	ptr.AnchorPoint = Vector2.new(0.5, 0)
	ptr.BackgroundColor3 = Color3.fromRGB(12, 16, 22)
	ptr.BorderSizePixel = 0
	ptr.Parent = playerMapArrow
	addCorner(ptr, 2)
end

local function fireSelectMissionServer(spec: MissionSpec)
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local selRemote = remotes and remotes:FindFirstChild("SelectMission")
	if selRemote and selRemote:IsA("RemoteEvent") then
		selRemote:FireServer(spec.number, spec.missionId)
	end
end

local function fireTeleportToMissionServer(spec: MissionSpec)
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local tpRemote = remotes and remotes:FindFirstChild("TeleportToMission")
	if tpRemote and tpRemote:IsA("RemoteEvent") then
		tpRemote:FireServer(spec.number, spec.missionId)
	end
end

local function findNearestSafeShelterForPos(worldPos: Vector3): SafeShelterEntry?
	local best: SafeShelterEntry? = SAFE_SHELTERS[1]
	local bestDistSq = math.huge
	for _, sh in ipairs(SAFE_SHELTERS) do
		local dx = sh.Center.X - worldPos.X
		local dz = sh.Center.Z - worldPos.Z
		local dSq = dx * dx + dz * dz
		if dSq < bestDistSq then
			bestDistSq = dSq
			best = sh
		end
	end
	return best
end

local function pivotPlayerToShelterDome(shelter: SafeShelterEntry)
	if isPlayerStunnedForFastTravel() then
		return
	end

	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if remotes then
		local tpRemote = remotes:FindFirstChild("TeleportToMission")
		if tpRemote and tpRemote:IsA("RemoteEvent") then
			tpRemote:FireServer("SafeShelter", shelter.Id, shelter.Center)
		end
		local shelterRemote = remotes:FindFirstChild("ShelterStatusUpdated")
		if shelterRemote and shelterRemote:IsA("RemoteEvent") then
			shelterRemote:FireServer("TeleportToShelter", shelter.Id, shelter.Center)
		end
	end

	-- Instant smooth client-owned safe-ground pivot into the Safe Shelter dome
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if char and hrp and (not hum or hum.Health > 0) then
		refreshGroundRaycastFilter()
		local groundY = sampleTargetGroundSurface(shelter.Center, hrp.Position.Y)
		local destPos = Vector3.new(shelter.Center.X, math.max(1.5, groundY) + 3.8, shelter.Center.Z)
		local seatPart = if hum then hum.SeatPart else nil
		local veh = if seatPart then seatPart:FindFirstAncestorOfClass("Model") else nil
		if veh then
			for _, desc in ipairs(veh:GetDescendants()) do
				if desc:IsA("BasePart") then
					desc.AssemblyLinearVelocity = Vector3.zero
					desc.AssemblyAngularVelocity = Vector3.zero
				end
			end
			local curPivot = veh:GetPivot()
			local rotOnly = curPivot - curPivot.Position
			veh:PivotTo(CFrame.new(destPos) * rotOnly)
		else
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
			local curCF = hrp.CFrame
			local rotOnly = curCF - curCF.Position
			hrp.CFrame = CFrame.new(destPos) * rotOnly
		end
	end
end

fastTravelToSafeShelter = function(shelter: SafeShelterEntry)
	if isPlayerStunnedForFastTravel() then
		return
	end
	isTrackingSideMission = false
	requestedGarageGuideGoal = shelter.Center
	setGpsEnabled(true)
	pivotPlayerToShelterDome(shelter)
	setMapOpen(false)
end

local function trackAndFastTravelToSideMission()
	local sideActive, sidePos = readSideMissionInfo()
	if not sideActive or not sidePos then
		return
	end
	isTrackingSideMission = true
	requestedGarageGuideGoal = nil
	setGpsEnabled(true)
	if not isPlayerStunnedForFastTravel() then
		local nearestShelter = findNearestSafeShelterForPos(sidePos)
		if nearestShelter then
			pivotPlayerToShelterDome(nearestShelter)
		end
	end
	setMapOpen(false)
end

sideMissionMapPinBtn.Activated:Connect(trackAndFastTravelToSideMission)
sideMissionQuickCard.Activated:Connect(trackAndFastTravelToSideMission)

exoticShowroomPinBtn.Activated:Connect(function()
	isTrackingSideMission = false
	requestedGarageGuideGoal = EXOTIC_SHOWROOM_POS
	setGpsEnabled(true)
	if not isPlayerStunnedForFastTravel() then
		local nearestShelter = findNearestSafeShelterForPos(EXOTIC_SHOWROOM_POS)
		if nearestShelter then
			pivotPlayerToShelterDome(nearestShelter)
		end
	end
	setMapOpen(false)
end)

liveSideMission.onDynamicPinActivated = function(destPos: Vector3)
	playMapUiPing(1.25)
	isTrackingSideMission = false
	requestedGarageGuideGoal = destPos
	setGpsEnabled(true)
	if not isPlayerStunnedForFastTravel() then
		local nearestShelter = findNearestSafeShelterForPos(destPos)
		if nearestShelter then
			pivotPlayerToShelterDome(nearestShelter)
		end
	end
	setMapOpen(false)
end

selectMissionBtn.Activated:Connect(function()
	local m = selectedMission
	local activeNum = getActiveMissionNumber()
	if m.number == activeNum then
		setGpsEnabled(not gpsEnabled)
		return
	end

	requestedGarageGuideGoal = nil
	setGpsEnabled(true)
	fireSelectMissionServer(m)
	refreshRightPanelInfo()
	setMapOpen(false)
end)

teleportMissionBtn.Activated:Connect(function()
	local m = selectedMission
	requestedGarageGuideGoal = nil
	setGpsEnabled(true)
	if m.number ~= getActiveMissionNumber() then
		fireSelectMissionServer(m)
	end
	fireTeleportToMissionServer(m)
	local nearestShelter = findNearestSafeShelterForPos(m.pos)
	if nearestShelter then
		pivotPlayerToShelterDome(nearestShelter)
	end
	refreshRightPanelInfo()
	setMapOpen(false)
end)

selectMissionInUI(MISSIONS[getActiveMissionNumber()] or MISSIONS[1])

ContextActionService:BindActionAtPriority(
	"WODToggleDefenseMissionMap",
	function(_actionName: string, inputState: Enum.UserInputState, _inputObj: InputObject)
		if inputState == Enum.UserInputState.Begin then
			if UserInputService:GetFocusedTextBox() then
				return Enum.ContextActionResult.Pass
			end
			setMapOpen(not mapBackdrop.Visible)
			return Enum.ContextActionResult.Sink
		end
		return Enum.ContextActionResult.Pass
	end,
	false,
	3000,
	Enum.KeyCode.M
)

--------------------------------------------------------------------------------
-- 3. LIVE MISSION & PRIORITY TARGET RESOLUTION (INSTANT + 0.25s FALLBACK)
--------------------------------------------------------------------------------
do
	local priorityEvalDirty = true

	local WATCHED_PLAYER_ATTRS = {
	"MissionExactTargetPos",
	"MissionTargetPos",
	"MissionTargetColorMode",
	"MissionNumber",
	"MissionTotalCount",
	"MissionTitle",
	"MissionStep",
	"MissionStepLabel",
	"MissionVerb",
	"MissionProgress",
	"MissionGoal",
	"MissionReward",
	"MissionPendingPayout",
	"MissionPrestige",
	"StoryChapterNumber",
	"StoryChapterTitle",
	"StoryLiberatedCount",
	"SmashPowerTier",
	"MissionStageNum",
	"ActiveMissionStage",
	"ActiveMissionPos",
	"ActiveMissionProgress",
	"ActiveMissionGoal",
	"ActiveMissionReward",
	"MainMissionIndex",
	"TutorialComplete",
	"TutorialCompleted",
	"TutorialTargetPos",
	"Cash",
	"EquippedVehicle",
	"SelectedVehicle",
	"HeatLevel",
	"HeatStars",
	"WantedLevel",
	"UnbankedBounty",
	"CanAffordNextVehicle",
	"NextUnlockVehicleId",
	"AlienWaveNumber",
	"AlienWavesCleared",
	"SideMissionActive",
	"SideMissionWorldPos",
	"SideMissionPos",
	"SideMissionTitle",
	"SideMissionShortTitle",
	"SideMissionCashReward",
	"SideMissionCoreReward",
	"InsideSafeShelter",
	"DefenderShield",
	"SideStoryArcId",
	"ActiveSideStoryArc",
	"SideStoryChapter",
	"SideStoryChapterIndex",
	"SideStoryProgress",
	"SideStoryGoal",
	"SideStoryGiver",
	"SideStoryArcTitle",
	"SideStoryArcCompleted",
	"SideStoryArcsJson",
	"SideStoryProgressJson",
	"InCommandLobby",
	"InsideAlienSpaceship",
	"AbductedInSpaceship",
	"SpaceshipStage",
	"SpaceshipEscapeStage",
	"SpaceshipDifficultyTier",
	"SpaceshipMissionTitle",
	"SpaceshipObjectiveText",
	"SpaceshipEscapeUnlocked",
	"InSquadBoothId",
	"SquadBoothCount",
	"SquadBoothMax",
}

for _, watchAttr in ipairs(WATCHED_PLAYER_ATTRS) do
	player:GetAttributeChangedSignal(watchAttr):Connect(function()
		priorityEvalDirty = true
		if watchAttr == "MissionExactTargetPos" or watchAttr == "MissionStep" or watchAttr == "MissionNumber" or watchAttr == "StoryChapterNumber" then
			requestedGarageGuideGoal = nil
		end
		if watchAttr == "MissionNumber" or watchAttr == "StoryChapterNumber" or watchAttr == "MissionStageNum" or watchAttr == "ActiveMissionStage" then
			local mNum = getActiveMissionNumber()
			if MISSIONS[mNum] then
				selectedMission = MISSIONS[mNum]
			end
		end
		if mapBackdrop.Visible then
			refreshRightPanelInfo()
		end
	end)
end

for chIdx = 1, 10 do
	local libAttr = "LiberatedChapter_" .. tostring(chIdx)
	Workspace:GetAttributeChangedSignal(libAttr):Connect(function()
		if mapBackdrop.Visible then
			refreshRightPanelInfo()
		end
	end)
	player:GetAttributeChangedSignal(libAttr):Connect(function()
		if mapBackdrop.Visible then
			refreshRightPanelInfo()
		end
	end)
end

-- Remote Listeners: MissionStateUpdated, MissionUpdate & Notification
task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
	if not remotes then
		return
	end
	for _, rName in ipairs({ "MissionStateUpdated", "MissionUpdate", "AlienWaveStateUpdated", "ShelterStatusUpdated" }) do
		local r = remotes:FindFirstChild(rName)
		if r and r:IsA("RemoteEvent") then
			r.OnClientEvent:Connect(function(_payload: any)
				priorityEvalDirty = true
				local mNum = getActiveMissionNumber()
				if MISSIONS[mNum] then
					selectedMission = MISSIONS[mNum]
				end
				if mapBackdrop.Visible then
					refreshRightPanelInfo()
				end
			end)
		end
	end
	local sideRemote = remotes:FindFirstChild("SideMissionUpdated")
	if sideRemote and sideRemote:IsA("RemoteEvent") then
		sideRemote.OnClientEvent:Connect(function(payload: any)
			if type(payload) == "table" then
				if type(payload.Active) == "boolean" then
					liveSideMission.remoteActive = payload.Active
				elseif type(payload.SideMissionActive) == "boolean" then
					liveSideMission.remoteActive = payload.SideMissionActive
				end
				local pPos = payload.WorldPos or payload.SideMissionWorldPos or payload.Pos or payload.Position
				if typeof(pPos) == "Vector3" then
					liveSideMission.remotePos = pPos
				elseif liveSideMission.remoteActive == false then
					liveSideMission.remotePos = nil
					isTrackingSideMission = false
				end
				if type(payload.ShortTitle or payload.Title or payload.Name) == "string" then
					liveSideMission.remoteTitle = tostring(payload.ShortTitle or payload.Title or payload.Name)
				end
				if type(payload.CashReward or payload.RewardCash or payload.Reward) == "number" then
					liveSideMission.remoteCash = tonumber(payload.CashReward or payload.RewardCash or payload.Reward)
				end
				if type(payload.CoreReward or payload.Cores) == "number" then
					liveSideMission.remoteCores = tonumber(payload.CoreReward or payload.Cores)
				end
			elseif type(payload) == "boolean" then
				liveSideMission.remoteActive = payload
				if not payload then
					liveSideMission.remotePos = nil
					isTrackingSideMission = false
				end
			end
			priorityEvalDirty = true
			if mapBackdrop.Visible then
				refreshRightPanelInfo()
			end
		end)
	end
	local sideStoryRemote = remotes:FindFirstChild("SideStoryStateUpdated")
	if sideStoryRemote and sideStoryRemote:IsA("RemoteEvent") then
		sideStoryRemote.OnClientEvent:Connect(function(payload: any)
			if type(payload) == "table" then
				local aid = payload.ArcId or payload.ActiveArcId
				if type(aid) == "string" and aid ~= "" then
					liveSideStoryMapCache.activeArcId = aid
				end
				local chap = tonumber(payload.Chapter or payload.ChapterIndex)
				if chap then
					liveSideStoryMapCache.activeChapter = chap
					if liveSideStoryMapCache.activeArcId ~= "" then
						liveSideStoryMapCache.chapterByArc[liveSideStoryMapCache.activeArcId] = chap
					end
				end
				if type(payload.Completed or payload.ArcCompleted) == "boolean" then
					local done = (payload.Completed == true or payload.ArcCompleted == true)
					liveSideStoryMapCache.activeCompleted = done
					if liveSideStoryMapCache.activeArcId ~= "" then
						liveSideStoryMapCache.completedByArc[liveSideStoryMapCache.activeArcId] = done
					end
				end
				local arcMap = payload.Arcs or payload.ArcProgress or payload.ProgressByArc
				if type(arcMap) == "table" then
					for k, v in pairs(arcMap) do
						if type(k) == "string" then
							if type(v) == "table" then
								if tonumber(v.Chapter or v.ChapterIndex) then
									liveSideStoryMapCache.chapterByArc[k] = tonumber(v.Chapter or v.ChapterIndex) :: number
								end
								if v.Completed == true or v.ArcCompleted == true then
									liveSideStoryMapCache.completedByArc[k] = true
								end
							elseif type(v) == "number" then
								liveSideStoryMapCache.chapterByArc[k] = v
								if v > 4 then
									liveSideStoryMapCache.completedByArc[k] = true
								end
							end
						end
					end
				end
			end
			if mapBackdrop.Visible and refreshResistanceArcsDrawer then
				refreshResistanceArcsDrawer()
			end
		end)
	end
	local notifRemote = remotes:FindFirstChild("Notification")
	if notifRemote and notifRemote:IsA("RemoteEvent") then
		notifRemote.OnClientEvent:Connect(function(arg1: any, arg2: any)
			if type(arg1) == "table" then
				local t = cleanAscii(tostring(arg1.Title or "LEO CITY"))
				local m = cleanAscii(tostring(arg1.Message or arg1.Text or ""))
				player:SetAttribute("LastMapNotification", t .. ": " .. m)
			elseif typeof(arg1) == "string" then
				local combined = if typeof(arg2) == "string" and #arg2 > 0
					then (cleanAscii(arg1) .. ": " .. cleanAscii(arg2))
					else cleanAscii(arg1)
				player:SetAttribute("LastMapNotification", combined)
			end
		end)
	end
end)

	local function getPlayerCash(): number
		local attrCash = tonumber(player:GetAttribute("Cash"))
		if attrCash ~= nil then
			return attrCash
		end
		local ls = player:FindFirstChild("leaderstats")
		local cashVal = ls and ls:FindFirstChild("Cash")
		if cashVal and cashVal:IsA("IntValue") then
			return cashVal.Value
		end
		return 0
	end

	local function getPlayerHeatLevel(): number
		local attrHeat = tonumber(
			player:GetAttribute("HeatLevel")
			or player:GetAttribute("HeatStars")
			or player:GetAttribute("WantedLevel")
		)
		if attrHeat ~= nil and attrHeat > 0 then
			return attrHeat
		end
		local ls = player:FindFirstChild("leaderstats")
		local heatVal = ls and ls:FindFirstChild("HeatLevel")
		if heatVal and heatVal:IsA("IntValue") then
			return heatVal.Value
		end
		return attrHeat or 0
	end

	-- Event-cached PoliceUnit & AlienMonster sets for Live Wave Target Fallback, 2D Map & Gunfight Detection
	local mapCachedPoliceUnits: { [Instance]: boolean } = {}
	for _, pInst in ipairs(CollectionService:GetTagged("PoliceUnit")) do
		mapCachedPoliceUnits[pInst] = true
	end
	CollectionService:GetInstanceAddedSignal("PoliceUnit"):Connect(function(pInst: Instance)
		mapCachedPoliceUnits[pInst] = true
	end)
	CollectionService:GetInstanceRemovedSignal("PoliceUnit"):Connect(function(pInst: Instance)
		mapCachedPoliceUnits[pInst] = nil
	end)

	local mapCachedAlienMonsters: { [Instance]: boolean } = {}
	for _, tagName in ipairs({ "AlienMonster", "AlienEnemy", "MissionMarkedTarget", "MissionBossTarget" }) do
		for _, aInst in ipairs(CollectionService:GetTagged(tagName)) do
			mapCachedAlienMonsters[aInst] = true
		end
		CollectionService:GetInstanceAddedSignal(tagName):Connect(function(aInst: Instance)
			mapCachedAlienMonsters[aInst] = true
			priorityEvalDirty = true
		end)
		CollectionService:GetInstanceRemovedSignal(tagName):Connect(function(aInst: Instance)
			mapCachedAlienMonsters[aInst] = nil
			priorityEvalDirty = true
		end)
	end
	do
		local boundEnemyFolders: { [Instance]: boolean } = {}
		local function bindEnemyFolder(folder: Instance)
			if boundEnemyFolders[folder] then
				return
			end
			boundEnemyFolders[folder] = true
			for _, ch in ipairs(folder:GetChildren()) do
				mapCachedAlienMonsters[ch] = true
			end
			folder.ChildAdded:Connect(function(ch: Instance)
				mapCachedAlienMonsters[ch] = true
				priorityEvalDirty = true
			end)
			folder.ChildRemoved:Connect(function(ch: Instance)
				mapCachedAlienMonsters[ch] = nil
				priorityEvalDirty = true
			end)
		end
		for _, fName in ipairs({ "AlienMonsters", "Aliens", "LeoCityEnemyPatrols" }) do
			local f = Workspace:FindFirstChild(fName)
			if f then
				bindEnemyFolder(f)
			end
		end
		Workspace.ChildAdded:Connect(function(ch: Instance)
			if ch.Name == "AlienMonsters" or ch.Name == "Aliens" or ch.Name == "LeoCityEnemyPatrols" then
				bindEnemyFolder(ch)
			end
		end)
	end

	local function isTargetAtDistantOpenWorldCivicSite(targetPos: Vector3, refPos: Vector3): boolean
		local civicFolder = Workspace:FindFirstChild("HeroicCivicMissions")
		if not civicFolder then
			return false
		end
		for _, site in ipairs(civicFolder:GetChildren()) do
			if site:GetAttribute("Active") ~= false then
				local rawW = site:GetAttribute("WorldPos")
				local sitePos: Vector3? = if typeof(rawW) == "Vector3" then rawW else extractPadPos(site)
				if sitePos then
					local dxT = targetPos.X - sitePos.X
					local dzT = targetPos.Z - sitePos.Z
					if (dxT * dxT + dzT * dzT) <= (24.0 * 24.0) then
						local dxP = sitePos.X - refPos.X
						local dzP = sitePos.Z - refPos.Z
						if (dxP * dxP + dzP * dzP) > (45.0 * 45.0) then
							return true
						end
					end
				end
			end
		end
		return false
	end

	local function findNearestLiveWaveAlienTarget(refPos: Vector3, rawWaveNum: number, nearHintPos: Vector3?): (Vector3?, boolean)
		local bestPos: Vector3? = nil
		local bestIsBoss = false
		local bestTier = 99
		local bestDistSq = math.huge
		local hintRadiusSq = 18.0 * 18.0

		for alienInst in pairs(mapCachedAlienMonsters) do
			if alienInst.Parent ~= nil and alienInst:IsDescendantOf(Workspace) and alienInst:GetAttribute("Destroyed") ~= true then
				local aHp = alienInst:GetAttribute("AlienHP")
				if type(aHp) ~= "number" or aHp > 0 then
					local aPos = extractPadPos(alienInst)
					if aPos then
						local isBoss = CollectionService:HasTag(alienInst, "MissionBossTarget")
							or (alienInst:GetAttribute("IsMissionBoss") == true)
						local isMarked = isBoss
							or CollectionService:HasTag(alienInst, "MissionMarkedTarget")
							or (alienInst:GetAttribute("IsMissionMarkedTarget") == true)

						if nearHintPos then
							local hdx = aPos.X - nearHintPos.X
							local hdz = aPos.Z - nearHintPos.Z
							local hdSq = hdx * hdx + hdz * hdz
							if hdSq <= hintRadiusSq and hdSq < bestDistSq then
								bestDistSq = hdSq
								bestPos = Vector3.new(aPos.X, math.max(2.2, aPos.Y), aPos.Z)
								bestIsBoss = isBoss
							end
						else
							local onGrandAveAhead = (rawWaveNum == 1)
								and (math.abs(aPos.X) <= 95.0)
								and (aPos.Z <= refPos.Z + 24.0)
								and (aPos.Z >= -220.0)
							local isRoaming = (alienInst:GetAttribute("IsRoamingPatrolAlien") == true)
								or (alienInst.Name == "VexRoamingPatrolBot")

							local tier = if isMarked and (rawWaveNum ~= 1 or onGrandAveAhead)
								then 1
								elseif onGrandAveAhead and not isRoaming then 2
								elseif isMarked then 2
								elseif onGrandAveAhead then 3
								elseif not isRoaming then 4
								else 5

							local dx = aPos.X - refPos.X
							local dz = aPos.Z - refPos.Z
							local dSq = dx * dx + dz * dz
							if tier < bestTier or (tier == bestTier and dSq < bestDistSq) then
								bestTier = tier
								bestDistSq = dSq
								bestPos = Vector3.new(aPos.X, math.max(2.2, aPos.Y), aPos.Z)
								bestIsBoss = isBoss
							end
						end
					end
				end
			end
		end

		return bestPos, bestIsBoss
	end

	local currentTargetPos: Vector3 = MISSIONS[1].beaconPos
	local currentColorMode: TargetColorMode = "GOLD"
	local _currentOverrideContext: "" | "STARTER" | "POLICE_BANK" | "SHOWROOM" | "GARAGE_GPS" = ""

	local function resolveTargetAndColorMode(refPos: Vector3, refreshRayFilter: boolean)
		if refreshRayFilter then
			refreshGroundRaycastFilter()
		end

		-- 0. Explicit temporary Garage / Map Pin GPS request from HUD/Map button (clears automatically within 18 studs)
		if requestedGarageGuideGoal ~= nil then
			local gDist = (flatVec(requestedGarageGuideGoal) - flatVec(refPos)).Magnitude
			if gDist < 18.0 then
				requestedGarageGuideGoal = nil
			else
				currentTargetPos = requestedGarageGuideGoal
				currentColorMode = "GREEN"
				_currentOverrideContext = "GARAGE_GPS"
				player:SetAttribute("WODActiveGuidePriority", 2)
				return
			end
		end

		local rawWaveNum = getRawWaveNumber()
		local stepMode = resolveStepColorMode()

		-- 1. Primary Live MissionService Exact Target Position (`MissionExactTargetPos`)
		local exactPos = player:GetAttribute("MissionExactTargetPos")
		if typeof(exactPos) == "Vector3" then
			-- Guard Wave 1 from ever being hijacked by a distant (>45 studs) open-world HeroicCivicMissions site
			if rawWaveNum == 1 and stepMode ~= "GREEN" and isTargetAtDistantOpenWorldCivicSite(exactPos, refPos) then
				local liveWave1AlienPos, isBossAlien = findNearestLiveWaveAlienTarget(refPos, 1, nil)
				if liveWave1AlienPos then
					currentTargetPos = liveWave1AlienPos
					currentColorMode = if isBossAlien then "BOSS" else "GOLD"
					_currentOverrideContext = ""
					player:SetAttribute("WODActiveGuidePriority", 4)
					return
				end
			end
			if stepMode ~= "GREEN" then
				local trackedLiveAlienPos, _ = findNearestLiveWaveAlienTarget(refPos, rawWaveNum, exactPos)
				currentTargetPos = trackedLiveAlienPos or exactPos
			else
				currentTargetPos = exactPos
			end
			currentColorMode = stepMode
			_currentOverrideContext = ""
			player:SetAttribute("WODActiveGuidePriority", 4)
			return
		end

		-- 2. Immediate Live Alien Fallback (e.g. Wave 1 Grand Avenue AlienMonsters right as deploy finishes!)
		if stepMode ~= "GREEN" then
			local liveAlienPos, isBossAlien = findNearestLiveWaveAlienTarget(refPos, rawWaveNum, nil)
			if liveAlienPos then
				currentTargetPos = liveAlienPos
				currentColorMode = if isBossAlien then "BOSS" else stepMode
				_currentOverrideContext = ""
				player:SetAttribute("WODActiveGuidePriority", 4)
				return
			end
		end

		-- 3. Secondary Attribute Fallback (`MissionTargetPos` / `ActiveMissionPos` / District Beacon)
		local mNum = getActiveMissionNumber()
		local spec = MISSIONS[mNum] or MISSIONS[1]
		local missionTarget = player:GetAttribute("MissionTargetPos")
		local activePos = player:GetAttribute("ActiveMissionPos")

		currentTargetPos = if typeof(missionTarget) == "Vector3"
			then missionTarget
			elseif typeof(activePos) == "Vector3" then activePos
			else spec.beaconPos
		currentColorMode = stepMode
		_currentOverrideContext = ""
		player:SetAttribute("WODActiveGuidePriority", 4)
	end

	--------------------------------------------------------------------------------
	-- 4. RENDERSTEPPED: 3-LAYER 3D NAVIGATION + LIVE [M] TACTICAL MAP MARKERS
	--------------------------------------------------------------------------------
	local animClock = 0.0
	local nextPeriodicEvalAt = 0.0
	local smoothedTargetDir: Vector3? = nil
	local stabilizedGuideTargetPos: Vector3? = nil
	local smoothedCarStartAngle: number? = nil
	local smoothedOriginXZ: Vector3? = nil
	local smoothedOverheadAngle: number? = nil

	local lastEdgeOnLeft = false
	local edgeBeaconActive = false
	local smoothedEdgeTurnScore = 0.0
	local smoothedEdgeYScale = 0.5
	local smoothedEdgeArrowRot = 0.0
	local chevronCombatFadeAlpha = 0.0

	-- Fast 2.5-Stud Quantized Road Surface Cache + Exponentially Damped Per-Chevron Pose (zeroshake, zero curb-snap!)
	local roadSurfaceGridCache: { [number]: { y: number, n: Vector3 } } = {}
	local roadSurfaceGridCount = 0
	local nextRoadCacheClearAt = 0.0
	local smoothedChevronY: { number } = {}
	local smoothedChevronXZ: { Vector3 } = {}
	local smoothedChevronYaw: { number } = {}
	local smoothedChevronNormal: { Vector3 } = {}
	local cachedChevronLeftCF: { CFrame } = {}
	local cachedChevronRightCF: { CFrame } = {}
	local cachedChevronBackOffset: { Vector3 } = {}

	local function resetWayfindingSmoothing()
		smoothedTargetDir = nil
		stabilizedGuideTargetPos = nil
		smoothedCarStartAngle = nil
		smoothedOriginXZ = nil
		smoothedOverheadAngle = nil
		edgeBeaconActive = false
		smoothedEdgeTurnScore = 0.0
		smoothedEdgeYScale = 0.5
		table.clear(smoothedChevronY)
		table.clear(smoothedChevronXZ)
		table.clear(smoothedChevronYaw)
		table.clear(smoothedChevronNormal)
	end

	player:GetAttributeChangedSignal("InCommandLobby"):Connect(function()
		resetWayfindingSmoothing()
		priorityEvalDirty = true
		if player:GetAttribute("InCommandLobby") == true then
			hideAll3DGuides()
		end
	end)
	player:GetAttributeChangedSignal("StoryCutscenePlaying"):Connect(function()
		resetWayfindingSmoothing()
		priorityEvalDirty = true
		if player:GetAttribute("StoryCutscenePlaying") == true then
			hideAll3DGuides()
		end
	end)
	player:GetAttributeChangedSignal("TriggerStoryCutscene"):Connect(function()
		priorityEvalDirty = true
	end)
	local function handleSpaceshipTransition()
		resetWayfindingSmoothing()
		priorityEvalDirty = true
		if liveSideMission.isInsideSpaceship() then
			if mapBackdrop.Visible then
				mapBackdrop.Visible = false
				mapModal.Visible = false
			end
			hideAll3DGuides()
		end
	end
	player:GetAttributeChangedSignal("InsideAlienSpaceship"):Connect(handleSpaceshipTransition)
	player:GetAttributeChangedSignal("AbductedInSpaceship"):Connect(handleSpaceshipTransition)

	local function sampleRoadSurfaceCached(x: number, z: number, refY: number, nowAnim: number): (number, Vector3)
		if nowAnim >= nextRoadCacheClearAt or roadSurfaceGridCount > 640 then
			table.clear(roadSurfaceGridCache)
			roadSurfaceGridCount = 0
			nextRoadCacheClearAt = nowAnim + 5.0
		end
		local qx = math.floor(x / 2.5 + 0.5)
		local qz = math.floor(z / 2.5 + 0.5)
		local key = (qx + 32768) * 65536 + (qz + 32768)
		local hitEntry = roadSurfaceGridCache[key]
		if hitEntry and math.abs(hitEntry.y - refY) <= 22.0 then
			return hitEntry.y, hitEntry.n
		end
		local sy, sn = sampleRoadSurface(qx * 2.5, qz * 2.5, refY)
		roadSurfaceGridCache[key] = { y = sy, n = sn }
		roadSurfaceGridCount += 1
		return sy, sn
	end

	local function isLookingAtEnemyWithin55Studs(originPos: Vector3, lookDirFlat: Vector3): boolean
		local maxDistSq = 55.0 * 55.0
		for alienInst in pairs(mapCachedAlienMonsters) do
			if alienInst.Parent ~= nil and alienInst:GetAttribute("Destroyed") ~= true then
				local aHp = alienInst:GetAttribute("AlienHP")
				if type(aHp) ~= "number" or aHp > 0 then
					local aPos = extractPadPos(alienInst)
					if aPos then
						local dx = aPos.X - originPos.X
						local dz = aPos.Z - originPos.Z
						local dSq = dx * dx + dz * dz
						if dSq <= maxDistSq then
							if dSq < 9.0 then
								return true
							end
							local invLen = 1.0 / math.sqrt(dSq)
							local dot = (dx * invLen) * lookDirFlat.X + (dz * invLen) * lookDirFlat.Z
							if dot > 0.22 then
								return true
							end
						end
					end
				end
			end
		end
		return false
	end

	local function isPlayerCriticalLowHp(): boolean
		if player:GetAttribute("InsideSafeShelter") == true then
			return false
		end
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum and hum.MaxHealth > 0 then
			local hpRatio = hum.Health / hum.MaxHealth
			if hpRatio > 0 and hpRatio < 0.22 then
				return true
			end
		end
		return false
	end

	local function extractDynamicMissionNodePos(inst: Instance): Vector3?
		for _, attrKey in ipairs({ "WorldPos", "Position", "PadPos", "Center", "TargetPos" }) do
			local v = inst:GetAttribute(attrKey)
			if typeof(v) == "Vector3" then
				return v
			end
		end
		local p = extractPadPos(inst)
		if p then
			return p
		end
		local childPart = inst:FindFirstChildWhichIsA("BasePart")
		return if childPart then childPart.Position else nil
	end

	local function resolveRaidTeleporterTier(inst: Instance, fallbackIdx: number): number
		local numTier = tonumber(
			inst:GetAttribute("DifficultyTier")
				or inst:GetAttribute("SpaceshipDifficultyTier")
				or inst:GetAttribute("RaidTier")
				or inst:GetAttribute("Tier")
		)
		if numTier then
			return math.clamp(math.floor(numTier + 0.5), 1, 3)
		end
		local up = string.upper(cleanAscii(tostring(inst:GetAttribute("Title") or inst:GetAttribute("RaidTitle") or inst.Name)))
		if string.find(up, "TIER 3", 1, true) or string.find(up, "TIER III", 1, true) or string.find(up, "T3", 1, true) or string.find(up, "HARD", 1, true) or string.find(up, "EXTREME", 1, true) or string.find(up, "3", 1, true) then
			return 3
		elseif string.find(up, "TIER 2", 1, true) or string.find(up, "TIER II", 1, true) or string.find(up, "T2", 1, true) or string.find(up, "MEDIUM", 1, true) or string.find(up, "2", 1, true) then
			return 2
		elseif string.find(up, "1", 1, true) then
			return 1
		end
		return math.clamp(((fallbackIdx - 1) % 3) + 1, 1, 3)
	end

	local function classifyCivicMissionNode(inst: Instance, parentTag: string): (string, Color3)
		local rawStr = string.upper(
			cleanAscii(
				tostring(
					inst:GetAttribute("CivicKind")
						or inst:GetAttribute("CivicType")
						or inst:GetAttribute("MissionType")
						or inst:GetAttribute("Category")
						or inst:GetAttribute("Title")
						or inst.Name
				) .. " " .. parentTag
			)
		)
		if string.find(rawStr, "FIRE", 1, true) or string.find(rawStr, "FLAME", 1, true) or string.find(rawStr, "BLAZE", 1, true) or string.find(rawStr, "BURN", 1, true) then
			return "FIRE", liveSideMission.civicAmber
		elseif string.find(rawStr, "POLICE", 1, true) or string.find(rawStr, "BARRICADE", 1, true) or string.find(rawStr, "OFFICER", 1, true) or string.find(rawStr, "COP", 1, true) then
			return "POLICE", COL_CYAN_EXOTIC
		elseif string.find(rawStr, "CAT", 1, true) or string.find(rawStr, "KITTEN", 1, true) or string.find(rawStr, "PET", 1, true) then
			return "CAT", COL_AMBER
		elseif string.find(rawStr, "BABY", 1, true) or string.find(rawStr, "BABIES", 1, true) or string.find(rawStr, "CRADLE", 1, true) or string.find(rawStr, "STROLLER", 1, true) or string.find(rawStr, "INFANT", 1, true) then
			return "BABY", liveSideMission.civicCyan
		end
		return "RESCUE", liveSideMission.civicCyan
	end

	local function isDynamicMissionNodeActive(inst: Instance): boolean
		if
			inst:GetAttribute("Completed") == true
			or inst:GetAttribute("Cleared") == true
			or inst:GetAttribute("Rescued") == true
			or inst:GetAttribute("Extinguished") == true
			or inst:GetAttribute("Destroyed") == true
			or inst:GetAttribute("Active") == false
		then
			return false
		end
		return true
	end

	local function isFullscreenModalOpen(): boolean
	if
		player:GetAttribute("HomeMenuActive") == true
		or player:GetAttribute("StoryCutscenePlaying") == true
		or player:GetAttribute("TriggerStoryCutscene") == true
		or player:GetAttribute("WODIntroCamActive") == true
	then
		return true
	end
	if mapBackdrop.Visible then
		return true
	end
	local activeModal = tostring(player:GetAttribute("ActiveModal") or "")
	if activeModal ~= "" then
		return true
	end
	return false
end

RunService.RenderStepped:Connect(function(dt: number)
	animClock += dt
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?

	-- Resolve live vehicle chassis / focus part, driving state, roof offset, and heading
	local focusPart: BasePart? = root
	local isDrivingVehicle = false
	local roofOffset = 2.4
	local extraLargeCarOffset = 0.0
	if char and root then
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and (hum.Sit == true or hum.SeatPart ~= nil) then
			isDrivingVehicle = true
			if hum.SeatPart then
				local veh = hum.SeatPart:FindFirstAncestorOfClass("Model")
				local chassis = veh and (veh.PrimaryPart or veh:FindFirstChild("Chassis"))
				if veh and chassis and chassis:IsA("BasePart") then
					focusPart = chassis
					local attrRoof = tonumber(veh:GetAttribute("RoofTopY"))
					roofOffset = math.max(2.2, attrRoof or (chassis.Size.Y * 0.85))
					local halfLen = chassis.Size.Z * 0.5
					if halfLen > 8.0 then
						extraLargeCarOffset = halfLen - 8.0
					end
				end
			end
		end
	elseif (player:GetAttribute("InVehicle") == true) or (player:GetAttribute("IsDriving") == true) then
		isDrivingVehicle = true
	end

	local refPos = if focusPart then focusPart.Position else Vector3.zero

	-- Refresh live target immediately on attribute changes or every 0.20s
	if priorityEvalDirty or animClock >= nextPeriodicEvalAt then
		local doFilterRefresh = (animClock >= nextPeriodicEvalAt)
		priorityEvalDirty = false
		nextPeriodicEvalAt = animClock + 0.20
		resolveTargetAndColorMode(refPos, doFilterRefresh)
	else
		-- Sub-frame live tracking of MissionExactTargetPos & moving Wave aliens with zero lag!
		local liveExact = player:GetAttribute("MissionExactTargetPos")
		if typeof(liveExact) == "Vector3" and requestedGarageGuideGoal == nil then
			local stepModeNow = resolveStepColorMode()
			local rawWNow = getRawWaveNumber()
			if not (rawWNow == 1 and stepModeNow ~= "GREEN" and isTargetAtDistantOpenWorldCivicSite(liveExact, refPos)) then
				local liveMovedPos = if stepModeNow ~= "GREEN"
					then select(1, findNearestLiveWaveAlienTarget(refPos, rawWNow, liveExact))
					else nil
				currentTargetPos = liveMovedPos or liveExact
				currentColorMode = stepModeNow
				_currentOverrideContext = ""
			end
		end
	end

	-- Update 2D [M] Tactical Map live markers, glowing route line & flashing police blips
	if mapBackdrop.Visible then
		local gPos = resolveNearestGaragePad(focusPart and focusPart.Position or nil)
		garageMapPin.Position = worldToMapUDim2(gPos)

		local activeNum = getActiveMissionNumber()
		local stgEntry = MISSIONS[activeNum]
		local mapTargetCol = if currentColorMode == "GREEN"
			then COL_EMERALD
			elseif currentColorMode == "BOSS" then COL_MODE_BOSS
			else COL_CRIMSON_TARGET
		if stgEntry then
			activeStageRing.Position = UDim2.fromOffset(math.floor(stgEntry.pinDisplayPx.X), math.floor(stgEntry.pinDisplayPx.Y))
		end
		activeStageRingStroke.Color = mapTargetCol
		local pulseSz = math.floor(34 + (math.sin(animClock * 4.5) + 1) * 3)
		activeStageRing.Size = UDim2.fromOffset(pulseSz, pulseSz)

		local sideActiveNow, sideWorldPosNow, _, sideCashNow, _ = readSideMissionInfo()
		local activeMapDestination = if isTrackingSideMission and sideActiveNow and sideWorldPosNow
			then sideWorldPosNow
			else currentTargetPos

		local targetPx = worldToMapPx(activeMapDestination)
		liveTargetMapPin.Position = UDim2.fromOffset(math.floor(targetPx.X), math.floor(targetPx.Y))
		liveTargetMapPin.BackgroundColor3 = if isTrackingSideMission and sideActiveNow then COL_GOLD_SIDE else mapTargetCol
		local targetPinSz = math.floor(11 + (math.sin(animClock * 5.2) + 1) * 2)
		liveTargetMapPin.Size = UDim2.fromOffset(targetPinSz, targetPinSz)
		liveTargetMapStroke.Color = Color3.new(1, 1, 1)

		-- Live Red Diamond Blips for Main Alien Wave Targets on [M] Tactical Map
		local alienDiamondUsed = 0
		for alienInst in pairs(mapCachedAlienMonsters) do
			if alienDiamondUsed >= MAX_MAP_ALIEN_DIAMONDS then
				break
			end
			if alienInst.Parent ~= nil and alienInst:GetAttribute("Destroyed") ~= true then
				local aHp = alienInst:GetAttribute("AlienHP")
				if type(aHp) ~= "number" or aHp > 0 then
					local aPos = extractPadPos(alienInst)
					if aPos then
						alienDiamondUsed += 1
						local ad = mapAlienDiamondFrames[alienDiamondUsed]
						local aPx = worldToMapPx(aPos)
						ad.Position = UDim2.fromOffset(math.floor(aPx.X), math.floor(aPx.Y))
						ad.BackgroundColor3 = if alienInst:GetAttribute("IsMissionBoss") == true
							then COL_MODE_BOSS
							else COL_CRIMSON_TARGET
						ad.Visible = true
					end
				end
			end
		end
		for idx = alienDiamondUsed + 1, MAX_MAP_ALIEN_DIAMONDS do
			mapAlienDiamondFrames[idx].Visible = false
		end

		-- Optional Side Mission Gold Star Pin with Reward Preview on [M] Tactical Map
		if sideActiveNow and sideWorldPosNow then
			local sPx = worldToMapPx(sideWorldPosNow)
			sideMissionMapPinBtn.Position = UDim2.fromOffset(math.floor(sPx.X), math.floor(sPx.Y))
			sideMissionMapHalo.Position = UDim2.fromOffset(math.floor(sPx.X), math.floor(sPx.Y))
			local sHaloD = math.floor(32 + (math.sin(animClock * 5.0) + 1) * 4)
			sideMissionMapHalo.Size = UDim2.fromOffset(sHaloD, sHaloD)
			sideMissionMapRewardTag.Text = formatShortRewardMoney(sideCashNow)
			sideMissionMapPinBtn.Visible = true
			sideMissionMapHalo.Visible = true
		else
			sideMissionMapPinBtn.Visible = false
			sideMissionMapHalo.Visible = false
		end

		-- Tiered Alien Spacecraft Raid Teleporters (`Workspace.AlienRaidTeleporters`, "SHIP RAID T1/T2/T3" in Violet)
		local raidPool = liveSideMission.raidPinPool
		local raidUsed = 0
		local raidFolder = Workspace:FindFirstChild("AlienRaidTeleporters")
		if raidFolder then
			local rHaloSz = math.floor(28 + (math.sin(animClock * 4.8) + 1) * 3)
			for childIdx, rNode in ipairs(raidFolder:GetChildren()) do
				if raidUsed >= #raidPool then
					break
				end
				if isDynamicMissionNodeActive(rNode) then
					local rPos = extractDynamicMissionNodePos(rNode)
					if rPos then
						raidUsed += 1
						local slot = raidPool[raidUsed]
						local tierNum = resolveRaidTeleporterTier(rNode, childIdx)
						local rPx = worldToMapPx(rPos)
						slot.worldPos = rPos
						slot.btn.Position = UDim2.fromOffset(math.floor(rPx.X), math.floor(rPx.Y))
						slot.halo.Position = UDim2.fromOffset(math.floor(rPx.X), math.floor(rPx.Y))
						slot.halo.Size = UDim2.fromOffset(rHaloSz, rHaloSz)
						slot.tag.Text = string.format("SHIP RAID T%d", tierNum)
						slot.btn.Visible = true
						slot.halo.Visible = true
					end
				end
			end
		end
		for idx = raidUsed + 1, #raidPool do
			raidPool[idx].btn.Visible = false
			raidPool[idx].halo.Visible = false
			raidPool[idx].worldPos = nil
		end

		-- Heroic Civic Rescue Side Missions (`Workspace.HeroicCivicMissions`, "BABY", "FIRE", "CAT", "POLICE" in Cyan/Amber)
		local civicPool = liveSideMission.civicPinPool
		local civicUsed = 0
		local civicFolder = Workspace:FindFirstChild("HeroicCivicMissions")
		if civicFolder then
			local placedCivic: { { kind: string, pos: Vector3 } } = {}
			local function tryPlaceCivicNode(cNode: Instance, groupHint: string)
				if civicUsed >= #civicPool or not isDynamicMissionNodeActive(cNode) then
					return
				end
				local cPos = extractDynamicMissionNodePos(cNode)
				if not cPos then
					return
				end
				local kindStr, kindCol = classifyCivicMissionNode(cNode, groupHint)
				for _, prev in ipairs(placedCivic) do
					if prev.kind == kindStr and (flatVec(prev.pos) - flatVec(cPos)).Magnitude < 34.0 then
						return
					end
				end
				table.insert(placedCivic, { kind = kindStr, pos = cPos })
				civicUsed += 1
				local slot = civicPool[civicUsed]
				local cPx = worldToMapPx(cPos)
				slot.worldPos = cPos
				slot.btn.Position = UDim2.fromOffset(math.floor(cPx.X), math.floor(cPx.Y))
				slot.stroke.Color = kindCol
				slot.icon.BackgroundColor3 = kindCol
				slot.tag.Text = kindStr
				slot.tag.TextColor3 = kindCol
				slot.tagStroke.Color = kindCol
				slot.btn.Visible = true
			end

			for _, topChild in ipairs(civicFolder:GetChildren()) do
				if civicUsed >= #civicPool then
					break
				end
				if topChild:IsA("Folder") then
					for _, subChild in ipairs(topChild:GetChildren()) do
						tryPlaceCivicNode(subChild, topChild.Name)
					end
				else
					tryPlaceCivicNode(topChild, "")
				end
			end
		end
		for idx = civicUsed + 1, #civicPool do
			civicPool[idx].btn.Visible = false
			civicPool[idx].worldPos = nil
		end

		-- Active Alien Wave Zone pulsing ring & 5 Safe Shelter Emerald Shield Halo pulse
		local zonePx = if stgEntry and currentColorMode ~= "GREEN" then stgEntry.pinTruePx else targetPx
		local zoneSz = math.floor(58 + (math.sin(animClock * 3.8) + 1) * 6)
		activeAlienWaveZone.Position = UDim2.fromOffset(math.floor(zonePx.X), math.floor(zonePx.Y))
		activeAlienWaveZone.Size = UDim2.fromOffset(zoneSz, zoneSz)
		activeAlienWaveZone.BackgroundColor3 = mapTargetCol
		activeAlienWaveZoneStroke.Color = mapTargetCol

		local shelterPulse = (math.sin(animClock * 4.2) + 1) * 0.5
		for idx, shHalo in ipairs(safeShelterHalos) do
			local baseD = if SAFE_SHELTERS[idx] and SAFE_SHELTERS[idx].IsMainLobby then 34 else 30
			local dNow = math.floor(baseD + shelterPulse * 6)
			shHalo.Size = UDim2.fromOffset(dNow, dNow)
			shHalo.BackgroundTransparency = 0.78 - shelterPulse * 0.16
		end

		if focusPart then
			local playerPx = worldToMapPx(focusPart.Position)
			playerMapArrow.Position = UDim2.fromOffset(math.floor(playerPx.X), math.floor(playerPx.Y))
			local lk = focusPart.CFrame.LookVector
			playerMapArrow.Rotation = math.deg(math.atan2(lk.X, -lk.Z))

			-- Bright glowing route line connecting Player Car -> Active Target
			local rDelta = targetPx - playerPx
			local rLen = rDelta.Magnitude
			if rLen >= 8 then
				local rMid = (playerPx + targetPx) * 0.5
				local rRot = math.deg(math.atan2(rDelta.Y, rDelta.X))
				mapRouteCasing.Position = UDim2.fromOffset(math.floor(rMid.X), math.floor(rMid.Y))
				mapRouteCasing.Size = UDim2.fromOffset(math.floor(rLen), 6)
				mapRouteCasing.Rotation = rRot
				mapRouteCasing.Visible = true

				mapRouteLine.Position = UDim2.fromOffset(math.floor(rMid.X), math.floor(rMid.Y))
				mapRouteLine.Size = UDim2.fromOffset(math.floor(rLen), 3)
				mapRouteLine.Rotation = rRot
				mapRouteLine.BackgroundColor3 = if isTrackingSideMission and sideActiveNow then COL_GOLD_SIDE else mapTargetCol
				mapRouteLine.Visible = true
			else
				mapRouteCasing.Visible = false
				mapRouteLine.Visible = false
			end
		else
			mapRouteCasing.Visible = false
			mapRouteLine.Visible = false
		end

		-- Live flashing Red/Blue Police blips when wanted
		local heatNow = getPlayerHeatLevel()
		local blipUsed = 0
		if heatNow >= 1 then
			local policeFlashRed = (math.floor(animClock * 7.5) % 2 == 0)
			local policeCol = if policeFlashRed then Color3.fromRGB(255, 52, 62) else Color3.fromRGB(48, 148, 255)
			local seenPolice: { [Instance]: boolean } = {}
			local function pushPoliceInst(inst: Instance)
				if blipUsed >= MAX_POLICE_BLIPS or seenPolice[inst] then
					return
				end
				seenPolice[inst] = true
				local pPos = extractPadPos(inst)
				if pPos then
					blipUsed += 1
					local pb = policeBlipFrames[blipUsed]
					local pPx = worldToMapPx(pPos)
					pb.Position = UDim2.fromOffset(math.floor(pPx.X), math.floor(pPx.Y))
					pb.BackgroundColor3 = policeCol
					pb.Visible = true
				end
			end
			for _, fName in ipairs({ "PoliceUnits", "PoliceVehicles" }) do
				local folder = Workspace:FindFirstChild(fName)
				if folder then
					for _, child in ipairs(folder:GetChildren()) do
						pushPoliceInst(child)
					end
				end
			end
			for pUnit in pairs(mapCachedPoliceUnits) do
				if pUnit.Parent ~= nil then
					pushPoliceInst(pUnit)
				end
			end
		end
		for idx = blipUsed + 1, MAX_POLICE_BLIPS do
			policeBlipFrames[idx].Visible = false
		end
	end

	-- Hide all 3D guides ONLY when character missing, GPS toggled off, or fullscreen modal / [M] map open
	if not focusPart or not gpsEnabled or isFullscreenModalOpen() then
		hideAll3DGuides()
		return
	end

	-- Suppress all outdoor city GPS arrows & off-screen beacons cleanly whenever `InCommandLobby == true` or inside Alien Spacecraft Raid
	local inCommandLobby = (player:GetAttribute("InCommandLobby") == true)
	local insideAlienSpaceship = liveSideMission.isInsideSpaceship()
	if inCommandLobby or insideAlienSpaceship then
		edgeBeaconActive = false
		isTrackingSideMission = false
		hideAll3DGuides()
		return
	end
	local inLobbyNeedSquad = false

	-- Keep primary 3D directional guide & chevrons locked strictly onto the active mission / tracked side-mission target!
	-- Never hijack NPC ("TALK"), Civic ("RESCUE"/"FIRE"/"POLICE"), or Device ("ACTIVATE") guidance to a Safe Shelter.
	local sideActive, sideWorldPos = readSideMissionInfo()
	if not sideActive then
		isTrackingSideMission = false
	end

	local criticalLowHp = isPlayerCriticalLowHp()
	if player:GetAttribute("WODLowHpSafeHouseHint") ~= criticalLowHp then
		player:SetAttribute("WODLowHpSafeHouseHint", criticalLowHp)
	end
	local effectiveTargetPos = currentTargetPos
	local effectiveMode: TargetColorMode = currentColorMode
	if isTrackingSideMission and sideActive and sideWorldPos then
		effectiveTargetPos = sideWorldPos
	end

	-- Clamp dt cleanly for frame-rate-independent exponential damping (`1 - math.exp(-dt * rate)`)
	local safeDt = math.clamp(dt, 0.0005, 0.12)

	-- Stabilize live guide destination so strafing/swapping wave aliens never whips arrows back and forth!
	if not stabilizedGuideTargetPos then
		stabilizedGuideTargetPos = effectiveTargetPos
	else
		local jumpDist = (flatVec(effectiveTargetPos) - flatVec(stabilizedGuideTargetPos)).Magnitude
		if jumpDist > 260.0 then
			stabilizedGuideTargetPos = effectiveTargetPos
		elseif jumpDist > 0.02 then
			local posAlpha = 1.0 - math.exp(-safeDt * 6.5)
			stabilizedGuideTargetPos = stabilizedGuideTargetPos:Lerp(effectiveTargetPos, posAlpha)
		end
	end
	local guideDestPos = stabilizedGuideTargetPos :: Vector3

	-- Exponentially damp breadcrumb origin XZ so vehicle suspension bounce never shakes ground chevrons
	local rawOriginXZ = flatVec(refPos)
	if not smoothedOriginXZ or (rawOriginXZ - smoothedOriginXZ).Magnitude > 36.0 then
		smoothedOriginXZ = rawOriginXZ
	else
		smoothedOriginXZ = smoothedOriginXZ:Lerp(rawOriginXZ, 1.0 - math.exp(-safeDt * 24.0))
	end
	local dampedOriginXZ = smoothedOriginXZ :: Vector3

	-- Compute flat direction & distance from player/car to guideDestPos
	local flatDelta = flatVec(guideDestPos) - dampedOriginXZ
	local dist = flatDelta.Magnitude
	local meters = math.max(1, math.floor(dist / 3.5))

	local rawCarLook = flatVec(focusPart.CFrame.LookVector)
	local carFwd = if rawCarLook.Magnitude > 0.01 then rawCarLook.Unit else Vector3.new(0, 0, -1)
	local rawDirToTarget = if dist > 0.25 then (flatDelta / dist) else (smoothedTargetDir or carFwd)

	local prevDir = smoothedTargetDir
	if not prevDir then
		smoothedTargetDir = rawDirToTarget
	else
		local prevAng = math.atan2(prevDir.Z, prevDir.X)
		local rawAng = math.atan2(rawDirToTarget.Z, rawDirToTarget.X)
		local angDiff = math.atan2(math.sin(rawAng - prevAng), math.cos(rawAng - prevAng))
		local nextAng = prevAng + angDiff * (1.0 - math.exp(-safeDt * 9.0))
		smoothedTargetDir = Vector3.new(math.cos(nextAng), 0, math.sin(nextAng))
	end
	local flatDirToTarget = smoothedTargetDir :: Vector3

	local camNow = Workspace.CurrentCamera
	local vp = Vector3.new(0, 0, 1)
	local fwdDot = 1.0
	local rightDot = 0.0
	local arrowFwdDot = 1.0
	local rawArrowFwdDot = 1.0
	local lookUnitFlat = carFwd
	if camNow then
		vp = camNow:WorldToViewportPoint(guideDestPos)
		local camFwdFlat = flatVec(camNow.CFrame.LookVector)
		local camRightFlat = flatVec(camNow.CFrame.RightVector)
		local toTgtFlat = flatVec(guideDestPos - camNow.CFrame.Position)
		if camFwdFlat.Magnitude > 0.01 then
			local camFwdUnit = camFwdFlat.Unit
			lookUnitFlat = camFwdUnit
			if toTgtFlat.Magnitude > 0.01 then
				fwdDot = camFwdUnit:Dot(toTgtFlat.Unit)
			end
			arrowFwdDot = camFwdUnit:Dot(flatDirToTarget)
			rawArrowFwdDot = camFwdUnit:Dot(rawDirToTarget)
		end
		if camRightFlat.Magnitude > 0.01 then
			local camRightUnit = camRightFlat.Unit
			rightDot = camRightUnit:Dot(flatDirToTarget)
		end
	end

	-- Active Gunfight Check: True whenever within 55 studs of an active enemy and looking toward it!
	local guideVerbNow = liveSideMission.resolveGuideVerb()
	local isNonCombatObjective = (guideVerbNow == "TALK" or guideVerbNow == "RESCUE" or guideVerbNow == "FIRE" or guideVerbNow == "POLICE" or guideVerbNow == "ACTIVATE" or guideVerbNow == "COLLECT" or guideVerbNow == "SHIP RAID" or guideVerbNow == "REACH SHELTER")
	local isAlienTarget = (not isNonCombatObjective) and (effectiveMode ~= "GREEN")
	local engagedInGunfight = (isAlienTarget and dist <= 55.0 and fwdDot > 0.22)
		or isLookingAtEnemyWithin55Studs(refPos, lookUnitFlat)
	local fadeTarget = if engagedInGunfight then 1.0 else 0.0
	local fadeRate = if engagedInGunfight then 10.0 else 5.5
	chevronCombatFadeAlpha += (fadeTarget - chevronCombatFadeAlpha) * (1.0 - math.exp(-safeDt * fadeRate))

	-- Resolve concise 1-word action + live accent color for 3D Target Diamond & Screen-Edge Chevron
	local rawWNow = getRawWaveNumber()
	local effectiveVerb = guideVerbNow
	if rawWNow == 1 and effectiveMode ~= "GREEN" and effectiveMode ~= "BOSS" then
		effectiveVerb = "FIGHT"
	end

	local shortMarkerWord = if requestedGarageGuideGoal ~= nil
		then "GO"
		elseif isTrackingSideMission and sideActive then "BONUS"
		elseif effectiveMode == "GREEN" or effectiveVerb == "REACH SHELTER" then "SHELTER"
		elseif effectiveMode == "BOSS" or effectiveVerb == "RAID BOSS" then "BOSS"
		elseif effectiveVerb == "TALK" then "TALK"
		elseif effectiveVerb == "RESCUE" then "RESCUE"
		elseif effectiveVerb == "FIRE" then "FIRE"
		elseif effectiveVerb == "POLICE" then "POLICE"
		elseif effectiveVerb == "ACTIVATE" then "ACTIVATE"
		elseif effectiveVerb == "COLLECT" then "COLLECT"
		elseif effectiveVerb == "SHIP RAID" then "RAID"
		else "SHOOT"

	local markerAccentCol = if effectiveMode == "GREEN" or shortMarkerWord == "SHELTER"
		then COL_EMERALD_HI
		elseif effectiveMode == "BOSS" or shortMarkerWord == "BOSS" then COL_MODE_BOSS_HI
		elseif shortMarkerWord == "TALK" or shortMarkerWord == "RESCUE" or shortMarkerWord == "POLICE" then Color3.fromRGB(56, 189, 248)
		elseif shortMarkerWord == "RAID" then liveSideMission.raidViolationColor
		else Color3.fromRGB(255, 204, 52)

	overheadTagLabel.Text = string.format("> %s  |  %dm", shortMarkerWord, meters)
	beaconSignSubLbl.Text = string.format("%s  %dm", shortMarkerWord, meters)

	overheadBillboard.Enabled = false
	sideBeaconBillboard.Enabled = false
	sideEdgePill.Visible = false
	hideSkyPillar()

	-- High-Contrast, Non-Cluttered 3D Target Diamond + Floating Downward Arrow + Subtle Ground Ring
	if dist >= 2.2 then
		beaconVisibleNow = true
		local markerPulse = (math.sin(animClock * 4.4) + 1.0) * 0.5
		local hoverBob = math.sin(animClock * 3.8) * 0.36
		local groundY, _ = sampleRoadSurfaceCached(guideDestPos.X, guideDestPos.Z, guideDestPos.Y, animClock)
		local safeBaseY = math.max(guideDestPos.Y, groundY + 1.6)
		local anchorPos = Vector3.new(guideDestPos.X, safeBaseY + 3.9 + hoverBob, guideDestPos.Z)

		beaconSignAnchor.CFrame = CFrame.new(anchorPos)
		beaconCardStroke.Color = markerAccentCol
		tacticalDiamondStroke.Color = markerAccentCol
		tacticalDiamondCore.BackgroundColor3 = if shortMarkerWord == "SHOOT" or shortMarkerWord == "BOSS"
			then COL_CRIMSON_TARGET
			else markerAccentCol
		local diamondSz = math.floor(21 + markerPulse * 3 + 0.5)
		tacticalDiamondOuter.Size = UDim2.fromOffset(diamondSz, diamondSz)
		beaconSignBillboard.Enabled = true

		-- 3D Floating Downward V-Chevron facing camera yaw below the diamond
		local faceYawDir = if camNow and flatVec(camNow.CFrame.Position - anchorPos).Magnitude > 0.25
			then flatVec(camNow.CFrame.Position - anchorPos).Unit
			else -flatDirToTarget
		local ptrRootCF = CFrame.lookAt(anchorPos - Vector3.new(0, 0.55, 0), (anchorPos - Vector3.new(0, 0.55, 0)) + faceYawDir)
		for _, entry in ipairs(downPointerParts) do
			entry.part.CFrame = ptrRootCF * entry.relCF
			entry.part.Color = markerAccentCol
			entry.part.Material = Enum.Material.SmoothPlastic
			entry.part.Transparency = 0.14
		end

		-- Subtle pulsing ground target ring under objective
		local ringDiam = 5.6 + markerPulse * 1.1
		beaconGroundRing.Size = Vector3.new(0.14, ringDiam, ringDiam)
		beaconGroundRing.CFrame = CFrame.new(guideDestPos.X, groundY + 0.11, guideDestPos.Z)
			* CFrame.Angles(0, 0, math.rad(90))
		beaconGroundRing.Color = markerAccentCol
		beaconGroundRing.Transparency = 0.52 - markerPulse * 0.12
	else
		hideTargetBeacon()
	end

	local minVehicleGuideDist = if isAlienTarget then 65.0 else VEHICLE_GUIDE_MIN_DIST_DISTRICT
	local allowOverheadVehicleArrow = (not engagedInGunfight) and isDrivingVehicle and (dist > minVehicleGuideDist)

	local cullOverheadArrow = (not allowOverheadVehicleArrow)
		or (fwdDot < OVERHEAD_HIDE_FWD_DOT)
		or (arrowFwdDot < OVERHEAD_HIDE_FWD_DOT)
		or (rawArrowFwdDot < OVERHEAD_HIDE_FWD_DOT)
		or (vp.Z < 0 and fwdDot < 0.05)

	if cullOverheadArrow then
		hideOverheadArrow()
	else
		local targetOverAng = math.atan2(flatDirToTarget.Z, flatDirToTarget.X)
		if smoothedOverheadAngle == nil then
			smoothedOverheadAngle = targetOverAng
		else
			local oDiff = math.atan2(math.sin(targetOverAng - smoothedOverheadAngle), math.cos(targetOverAng - smoothedOverheadAngle))
			smoothedOverheadAngle = smoothedOverheadAngle + oDiff * (1.0 - math.exp(-safeDt * 12.0))
		end
		local overDir = Vector3.new(math.cos(smoothedOverheadAngle :: number), 0, math.sin(smoothedOverheadAngle :: number))
		local bobY = math.sin(animClock * 3.0) * OVERHEAD_BOB_AMP
		local arrowPos = refPos + Vector3.new(0, roofOffset + OVERHEAD_ROOF_HOVER + bobY, 0)
		local baseArrowCF = CFrame.lookAt(arrowPos, arrowPos + overDir)
		local camTiltCF = CFrame.identity
		if camNow then
			local toCamFlat = flatVec(camNow.CFrame.Position - arrowPos)
			if toCamFlat.Magnitude > 0.5 then
				local localCam = baseArrowCF:VectorToObjectSpace(toCamFlat.Unit)
				local localCamXZ = Vector3.new(localCam.X, 0, localCam.Z)
				if localCamXZ.Magnitude > 0.01 then
					local tiltAxis = Vector3.yAxis:Cross(localCamXZ.Unit)
					if tiltAxis.Magnitude > 0.01 then
						local fwdFade = math.clamp((arrowFwdDot + 0.15) / 0.55, 0.25, 1.0)
						camTiltCF = CFrame.fromAxisAngle(tiltAxis.Unit, math.rad(OVERHEAD_CAM_TILT_DEG * fwdFade))
					end
				end
			end
		end

		local arrowRootCF = baseArrowCF * camTiltCF
		overheadVisibleNow = true
		for _, entry in ipairs(overheadArrowParts) do
			entry.part.CFrame = arrowRootCF * entry.relCF
			entry.part.Color = COL_TACTICAL_AMBER
			entry.part.Material = Enum.Material.SmoothPlastic
			entry.part.Transparency = 0.42
		end
	end

	-- High-Contrast Screen-Edge Directional Chevron (`112x36px`, True Viewport Bounds + Hysteresis!)
	local vpW = if camNow then math.max(1, camNow.ViewportSize.X) else 1280
	local vpH = if camNow then math.max(1, camNow.ViewportSize.Y) else 720
	if edgeBeaconActive then
		local comfortablyOnScreen = (vp.Z > 0)
			and (vp.X >= 76)
			and (vp.X <= vpW - 76)
			and (vp.Y >= 68)
			and (vp.Y <= vpH - 68)
			and (fwdDot > 0.50)
		if comfortablyOnScreen or (dist < 7.0) then
			edgeBeaconActive = false
		end
	else
		local offScreenNow = (vp.Z <= 0)
			or (vp.X < 40)
			or (vp.X > vpW - 40)
			or (vp.Y < 44)
			or (vp.Y > vpH - 44)
			or (fwdDot < 0.40)
		if offScreenNow and (dist > 9.0) then
			edgeBeaconActive = true
		end
	end

	if camNow and edgeBeaconActive then
		local turnDamp = 1.0 - math.exp(-safeDt * 12.0)
		smoothedEdgeTurnScore += (rightDot - smoothedEdgeTurnScore) * turnDamp

		local dockLeft = if smoothedEdgeTurnScore < -0.10
			then true
			elseif smoothedEdgeTurnScore > 0.10 then false
			else lastEdgeOnLeft
		lastEdgeOnLeft = dockLeft

		local rawYScale = if vp.Z > 0 then math.clamp(vp.Y / vpH, 0.28, 0.72) else 0.50
		smoothedEdgeYScale += (rawYScale - smoothedEdgeYScale) * (1.0 - math.exp(-safeDt * 12.0))

		local targetArrowRot = if dockLeft then 180.0 else 0.0
		local rotDiff = math.deg(
			math.atan2(
				math.sin(math.rad(targetArrowRot - smoothedEdgeArrowRot)),
				math.cos(math.rad(targetArrowRot - smoothedEdgeArrowRot))
			)
		)
		smoothedEdgeArrowRot += rotDiff * (1.0 - math.exp(-safeDt * 16.0))

		local chevNudge = math.floor(((math.sin(animClock * 5.2) + 1.0) * 0.5) * 3.0 + 0.5)

		edgeIndicator.Visible = true
		edgeIndicator.BackgroundColor3 = Color3.fromRGB(28, 38, 56)
		edgeIndicator.BackgroundTransparency = 0.06
		edgeUI.stroke.Thickness = 2.0
		edgeUI.stroke.Color = markerAccentCol
		for _, partFrame in ipairs(edgeUI.iconParts) do
			partFrame.BackgroundColor3 = markerAccentCol
		end
		edgeUI.distLbl.Text = string.format("%dm", meters)
		edgeUI.distLbl.TextColor3 = COL_TEXT

		edgeIndicator.Size = UDim2.fromOffset(112, 36)
		edgeUI.uTurnGroup.Visible = false
		edgeUI.arrowGroup.Visible = true
		edgeUI.chevronBox.Rotation = smoothedEdgeArrowRot

		if dockLeft then
			edgeIndicator.AnchorPoint = Vector2.new(0, 0.5)
			edgeIndicator.Position = UDim2.new(0, 14, smoothedEdgeYScale, 0)
			edgeUI.chevronBox.Position = UDim2.new(0, 18 - chevNudge, 0.5, 0)
			edgeUI.distLbl.Position = UDim2.fromOffset(34, 0)
			edgeUI.distLbl.Size = UDim2.new(1, -46, 1, 0)
			edgeUI.distLbl.TextXAlignment = Enum.TextXAlignment.Left
		else
			edgeIndicator.AnchorPoint = Vector2.new(1, 0.5)
			edgeIndicator.Position = UDim2.new(1, -14, smoothedEdgeYScale, 0)
			edgeUI.chevronBox.Position = UDim2.new(1, -18 + chevNudge, 0.5, 0)
			edgeUI.distLbl.Position = UDim2.fromOffset(12, 0)
			edgeUI.distLbl.Size = UDim2.new(1, -46, 1, 0)
			edgeUI.distLbl.TextXAlignment = Enum.TextXAlignment.Right
		end
	else
		edgeIndicator.Visible = false
	end

	------------------------------------------------------------------------
	-- LAYER 2: WODVisualGuidePath -- Grounded Warm Tactical Amber Chevrons
	--   * Color3.fromRGB(235, 162, 42), SmoothPlastic, Transparency = 0.42
	--   * Frame-rate-independent exponential damping across XZ, Y, Yaw & Normal!
	------------------------------------------------------------------------
	local showGroundChevrons = (dist > COMBAT_CHEVRON_MIN_DIST and chevronCombatFadeAlpha < 0.96)

	if not showGroundChevrons then
		hideChevrons()
		return
	end

	local targetAngle = math.atan2(flatDirToTarget.Z, flatDirToTarget.X)
	local rawStartAngle = if isDrivingVehicle
		then math.atan2(carFwd.Z, carFwd.X)
		else targetAngle
	if smoothedCarStartAngle == nil then
		smoothedCarStartAngle = rawStartAngle
	else
		local sDiff = math.atan2(math.sin(rawStartAngle - smoothedCarStartAngle), math.cos(rawStartAngle - smoothedCarStartAngle))
		smoothedCarStartAngle = smoothedCarStartAngle + sDiff * (1.0 - math.exp(-safeDt * 10.0))
	end
	local startAngle = smoothedCarStartAngle :: number
	local deltaAngle = math.atan2(math.sin(targetAngle - startAngle), math.cos(targetAngle - startAngle))

	local wavePhase = (animClock * 2.8) % CHEVRON_COUNT

	local baseFirstAhead = if isDrivingVehicle
		then (CHEVRON_START_AHEAD + extraLargeCarOffset)
		else CHEVRON_ON_FOOT_START_AHEAD
	local minStepSpacing = CHEVRON_MIN_SPACING
	local firstAhead = math.min(baseFirstAhead, math.max(1.8, dist * 0.22))
	local endBuffer = 5.0
	local availSpan = math.max(minStepSpacing * (CHEVRON_COUNT - 1), dist - firstAhead - endBuffer)
	local dynamicSpacing = math.clamp(availSpan / (CHEVRON_COUNT - 1), minStepSpacing, CHEVRON_SPACING)

	local cursorX = dampedOriginXZ.X
	local cursorZ = dampedOriginXZ.Z
	local xzSmoothAlpha = 1.0 - math.exp(-safeDt * 18.0)
	local yawSmoothAlpha = 1.0 - math.exp(-safeDt * 15.0)
	local ySmoothAlpha = 1.0 - math.exp(-safeDt * 20.0)
	local normalSmoothAlpha = 1.0 - math.exp(-safeDt * 14.0)

	for i = 1, CHEVRON_COUNT do
		local u = (i - 1) / (CHEVRON_COUNT - 1)
		local t = 0.15 + 0.85 * u
		local rawTheta = startAngle + deltaAngle * t
		local rawTangent = Vector3.new(math.cos(rawTheta), 0, math.sin(rawTheta))

		local stepAdvance = if i == 1 then firstAhead else dynamicSpacing
		cursorX += rawTangent.X * stepAdvance
		cursorZ += rawTangent.Z * stepAdvance

		local targetXZ = Vector3.new(cursorX, 0, cursorZ)
		local prevXZ = smoothedChevronXZ[i]
		local dampedXZ = if prevXZ == nil or (targetXZ - prevXZ).Magnitude > 36.0
			then targetXZ
			else prevXZ:Lerp(targetXZ, xzSmoothAlpha)
		smoothedChevronXZ[i] = dampedXZ

		local prevYaw = smoothedChevronYaw[i]
		local dampedTheta: number
		if prevYaw == nil then
			dampedTheta = rawTheta
		else
			local yDiff = math.atan2(math.sin(rawTheta - prevYaw), math.cos(rawTheta - prevYaw))
			dampedTheta = prevYaw + yDiff * yawSmoothAlpha
		end
		smoothedChevronYaw[i] = dampedTheta
		local tangent = Vector3.new(math.cos(dampedTheta), 0, math.sin(dampedTheta))

		local rawGroundY: number, rawGroundNormal: Vector3
		if inLobbyNeedSquad then
			rawGroundY, rawGroundNormal = sampleLobbySurface(dampedXZ.X, dampedXZ.Z, refPos.Y)
		else
			rawGroundY, rawGroundNormal = sampleRoadSurfaceCached(dampedXZ.X, dampedXZ.Z, refPos.Y, animClock)
		end
		local prevY = smoothedChevronY[i]
		local groundY = if prevY == nil or math.abs(rawGroundY - prevY) > 6.0
			then rawGroundY
			else (prevY + (rawGroundY - prevY) * ySmoothAlpha)
		smoothedChevronY[i] = groundY

		local prevNormal = smoothedChevronNormal[i]
		local blendedNormal = if prevNormal == nil
			then rawGroundNormal
			else prevNormal:Lerp(rawGroundNormal, normalSmoothAlpha)
		local groundNormal = if blendedNormal.Magnitude > 0.01 then blendedNormal.Unit else Vector3.yAxis
		smoothedChevronNormal[i] = groundNormal

		local center = Vector3.new(dampedXZ.X, groundY + CHEVRON_GROUND_LIFT, dampedXZ.Z)

		local projFwd = tangent - groundNormal * tangent:Dot(groundNormal)
		local fwdOnGround = if projFwd.Magnitude > 0.01 then projFwd.Unit else tangent
		local rightOnGround = fwdOnGround:Cross(groundNormal)
		rightOnGround = if rightOnGround.Magnitude > 0.01 then rightOnGround.Unit else Vector3.new(-tangent.Z, 0, tangent.X)
		local backOnGround = -fwdOnGround

		local leftCenter = center - rightOnGround * CHEVRON_WING_LATERAL
		local rightCenter = center + rightOnGround * CHEVRON_WING_LATERAL
		cachedChevronLeftCF[i] = CFrame.fromMatrix(leftCenter, rightOnGround, groundNormal, backOnGround)
			* CFrame.Angles(0, -CHEVRON_WING_ANGLE_RAD, 0)
		cachedChevronRightCF[i] = CFrame.fromMatrix(rightCenter, rightOnGround, groundNormal, backOnGround)
			* CFrame.Angles(0, CHEVRON_WING_ANGLE_RAD, 0)
		cachedChevronBackOffset[i] = groundNormal * -0.03
	end

	local fadeMul = if inLobbyNeedSquad then 0.0 else math.clamp(chevronCombatFadeAlpha, 0.0, 1.0)

	chevronsVisibleNow = true
	for i, ch in ipairs(groundChevrons) do
		local distAlongApprox = if inLobbyNeedSquad then ((i - 1) * (dist / CHEVRON_COUNT)) else 0
		if inLobbyNeedSquad and distAlongApprox > (dist - 0.6) and i > 2 then
			ch.leftWing.Transparency = 1
			ch.rightWing.Transparency = 1
			ch.leftBack.Transparency = 1
			ch.rightBack.Transparency = 1
		else
			local dWave = math.abs((i - 1) - wavePhase)
			dWave = math.min(dWave, CHEVRON_COUNT - dWave)
			local waveCrest = math.clamp(1.0 - (dWave / 2.2), 0.0, 1.0)

			-- Grounded warm tactical amber (`Color3.fromRGB(235, 162, 42)`, SmoothPlastic, Transparency = 0.42)
			local baseTrans = 0.46 - waveCrest * 0.08
			local finalTrans = math.clamp(baseTrans + (1.0 - baseTrans) * fadeMul, 0.36, 1.0)
			local backTrans = math.clamp(0.62 + 0.38 * fadeMul, 0.62, 1.0)
			local wingColor = COL_TACTICAL_AMBER:Lerp(COL_TACTICAL_AMBER_HI, waveCrest * 0.35)

			ch.leftWing.Material = Enum.Material.SmoothPlastic
			ch.rightWing.Material = Enum.Material.SmoothPlastic
			ch.leftWing.Color = wingColor
			ch.rightWing.Color = wingColor
			ch.leftWing.Transparency = finalTrans
			ch.rightWing.Transparency = finalTrans
			ch.leftBack.Transparency = backTrans
			ch.rightBack.Transparency = backTrans

			local backOff = cachedChevronBackOffset[i] or Vector3.new(0, -0.03, 0)
			ch.leftWing.CFrame = cachedChevronLeftCF[i]
			ch.rightWing.CFrame = cachedChevronRightCF[i]
			ch.leftBack.CFrame = cachedChevronLeftCF[i] + backOff
			ch.rightBack.CFrame = cachedChevronRightCF[i] + backOff
		end
	end
end)
end

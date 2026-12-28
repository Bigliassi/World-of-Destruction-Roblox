--!strict
--[[
	SpeedShopUI.client.luau
	World of Destruction (Ironhaven Defense - Wave 18)

	AAA High-Contrast Tactical Armory, Vehicle Showroom, 3D Armor Bay, Tech Upgrades & VIP Store:
	  1. Sleek High-Contrast Matte Design System:
	     - Deep Matte Obsidian Shell (#0B0E14) with subtle 1.5px neutral slate border (#2E3848)
	     - Clean #111620 Header Bar with pure-white #F8FAFC section title & #18202E wallet pills
	     - Uniform #141A24 -> #1E2738 Category Tabs with 3px warm-amber (#F59E0B) active underline
	     - High-Contrast Item Cards (#141A24 idle -> #1C2536 selected with 2px #F59E0B border & 4px gold spine)
	     - Neutral #0D1118 Studio 3D Viewports with balanced bright neutral lighting
	  2. Direct Client+Server Robux Purchase Prompt Flow (`triggerRobuxPurchase`):
	     - Calls `MarketplaceService:PromptGamePassPurchase` / `PromptProductPurchase` directly inside
	       every client Robux tap across VIP, WEAPONS, CARS, and ARMOR tabs when IDs > 0
	     - Studio sandbox fallback in Studio, plus high-contrast centered status popup on live servers when ID == 0
]]

local ContentProvider = game:GetService("ContentProvider")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

-- Warm-cache all 3D weapon, vest, vehicle, and diorama MeshParts in background so ViewportFrames render instantaneously
task.spawn(function()
	local tplFolder = ReplicatedStorage:WaitForChild("WODMeshTemplates", 10)
	if tplFolder then
		pcall(function()
			ContentProvider:PreloadAsync(tplFolder:GetChildren())
		end)
	end
end)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local VehicleCatalog: any = require(Shared:WaitForChild("VehicleCatalog"))
local GameConfig: any = require(Shared:WaitForChild("GameConfig"))
local Remotes: any = require(Shared:WaitForChild("Remotes"))
local Palette: any = nil
pcall(function()
	local palMod = Shared:FindFirstChild("MaterialPalette")
	if palMod and palMod:IsA("ModuleScript") then
		Palette = require(palMod)
	end
end)

do
	local existingShop = playerGui:FindFirstChild("WorldOfDestructionShopGui")
	if existingShop then
		existingShop:Destroy()
	end
end

--------------------------------------------------------------------------------
-- AAA High-Contrast Tactical Armory Palette (100% Pure ASCII)
--------------------------------------------------------------------------------
local SEMANTIC = {
	Cyan = Color3.fromRGB(226, 232, 240), -- #E2E8F0 Neutral Platinum (replaces garish neon cyan)
	Gold = Color3.fromRGB(245, 158, 11), -- #F59E0B Warm-Gold Primary Action / Active / Selection
	Emerald = Color3.fromRGB(16, 185, 129), -- #10B981 Equipped / Positive Stat Delta
	Crimson = Color3.fromRGB(239, 68, 68), -- #EF4444 Close Hover / Insufficient Funds
}

local THEME = {
	Backdrop = Color3.fromRGB(4, 6, 10),
	ModalBg = Color3.fromRGB(11, 14, 20), -- #0B0E14
	ModalBorder = Color3.fromRGB(46, 56, 72), -- #2E3848
	HeaderBg = Color3.fromRGB(17, 22, 32), -- #111620
	WalletBg = Color3.fromRGB(24, 32, 46), -- #18202E
	WalletBorder = Color3.fromRGB(46, 58, 78), -- #2E3A4E
	TabIdle = Color3.fromRGB(20, 26, 36), -- #141A24
	TabActive = Color3.fromRGB(30, 39, 56), -- #1E2738
	FilterIdle = Color3.fromRGB(21, 27, 38), -- #151B26
	Surface = Color3.fromRGB(20, 26, 36), -- #141A24
	SurfaceHover = Color3.fromRGB(28, 37, 54), -- #1C2536
	SurfaceRecessed = Color3.fromRGB(13, 17, 24), -- #0D1118
	SurfaceElevated = Color3.fromRGB(28, 37, 54), -- #1C2536
	ShowroomBg = Color3.fromRGB(19, 24, 34), -- #131822
	StatTrack = Color3.fromRGB(31, 39, 53), -- #1F2735
	BtnMuted = Color3.fromRGB(30, 38, 54), -- #1E2636
	BorderHairline = Color3.fromRGB(46, 58, 78), -- #2E3A4E
	BorderMuted = Color3.fromRGB(37, 47, 63), -- #252F3F
	ThumbBorder = Color3.fromRGB(36, 46, 62), -- #242E3E
	TacticalCyan = Color3.fromRGB(248, 250, 252), -- #F8FAFC Clean Pure White for stat bars
	TacticalCyanBright = Color3.fromRGB(203, 213, 225), -- #CBD5E1 Cool Silver
	TacticalCyanDark = Color3.fromRGB(24, 32, 46),
	TacticalCyanSoft = Color3.fromRGB(30, 39, 56),
	CoreTeal = SEMANTIC.Emerald,
	CoreTealBright = Color3.fromRGB(148, 163, 184), -- #94A3B8 Cool Silver
	CoreTealDark = Color3.fromRGB(15, 38, 30),
	ExoticGold = SEMANTIC.Gold,
	ExoticGoldBright = Color3.fromRGB(251, 191, 36), -- #FBBF24
	ExoticGoldDark = Color3.fromRGB(42, 31, 14),
	MythicViolet = SEMANTIC.Gold,
	MythicVioletDark = Color3.fromRGB(42, 31, 14),
	CrimsonDanger = SEMANTIC.Crimson,
	CloseSurface = Color3.fromRGB(31, 41, 55), -- #1F2937
	CloseBorder = Color3.fromRGB(55, 65, 81), -- #374151
	CloseIcon = Color3.fromRGB(248, 250, 252),
	EyebrowSteel = Color3.fromRGB(148, 163, 184), -- #94A3B8
	TextPrimary = Color3.fromRGB(248, 250, 252), -- #F8FAFC
	TextOwned = Color3.fromRGB(203, 213, 225), -- #CBD5E1
	TextSecondary = Color3.fromRGB(148, 163, 184), -- #94A3B8
	TextMuted = Color3.fromRGB(100, 116, 139), -- #64748B
	DarkInk = Color3.fromRGB(11, 14, 20), -- #0B0E14
}

local function sanitizeAscii(raw: any): string
	local s = tostring(raw or "")
	return (string.gsub(s, "[^\32-\126]", ""))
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

local function formatCompactPrice(n: number): string
	if n >= 1000000 then
		return string.format("$%.2fM", n / 1000000)
	elseif n >= 100000 then
		return string.format("$%dK", math.floor(n / 1000 + 0.5))
	end
	return "$" .. formatNumber(n)
end

local function addCorner(parent: Instance, radius: number): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
	return c
end

local function addStroke(parent: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0.0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

export type TacticalPanelOptions = {
	cornerRadius: number?,
	transparency: number?,
	spine: boolean?,
	corners: boolean?,
	bgColor: Color3?,
	borderColor: Color3?,
	borderThickness: number?,
}

export type TacticalPanelHandle = {
	stroke: UIStroke,
	spine: Frame?,
	sheen: Frame,
	gradient: UIGradient,
	corners: { Frame },
	setAccent: (newAccent: Color3) -> (),
	setSelected: (isSelected: boolean, selAccent: Color3?) -> (),
}

local GRAD_MATTE = ColorSequence.new({
	ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
	ColorSequenceKeypoint.new(1.0, Color3.fromRGB(255, 255, 255)),
})

local function styleTacticalPanel(
	frame: GuiObject,
	accentColor: Color3?,
	options: TacticalPanelOptions?
): TacticalPanelHandle
	local opts: TacticalPanelOptions = options or {}
	local currentAccent = accentColor or SEMANTIC.Gold
	local radius = opts.cornerRadius or 8
	local idleBg = opts.bgColor or THEME.Surface
	local idleBorder = opts.borderColor or THEME.BorderMuted
	local idleThick = opts.borderThickness or 1.0
	local baseTrans = if opts.transparency ~= nil then math.clamp(opts.transparency, 0.0, 0.20) else 0.0

	frame.BackgroundColor3 = idleBg
	frame.BackgroundTransparency = baseTrans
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
		if ch:IsA("UIStroke") then
			ch:Destroy()
		end
	end

	local grad = Instance.new("UIGradient")
	grad.Name = "WODBrushedGradient"
	grad.Color = GRAD_MATTE
	grad.Enabled = false
	grad.Parent = frame

	local outerStroke = Instance.new("UIStroke")
	outerStroke.Name = "WODTacticalBorder"
	outerStroke.Color = idleBorder
	outerStroke.Thickness = idleThick
	outerStroke.Transparency = 0.0
	outerStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	outerStroke.Parent = frame

	local baseZ = frame.ZIndex

	local decor = Instance.new("Frame")
	decor.Name = "WODTacticalDecor"
	decor.Size = UDim2.fromScale(1, 1)
	decor.BackgroundTransparency = 1
	decor.BorderSizePixel = 0
	decor.Active = false
	decor.ZIndex = baseZ
	decor.Parent = frame

	-- Subtle architectural top edge (no cyan glare)
	local sheen = Instance.new("Frame")
	sheen.Name = "TopSpecularSheen"
	sheen.Size = UDim2.new(1, -20, 0, 1)
	sheen.Position = UDim2.fromOffset(10, 1)
	sheen.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	sheen.BackgroundTransparency = 0.94
	sheen.BorderSizePixel = 0
	sheen.Active = false
	sheen.ZIndex = baseZ + 1
	sheen.Parent = decor

	-- Clean 4px Left Selection / Status Spine (hidden when idle unless explicitly activated)
	local spineFrame: Frame? = nil
	if opts.spine ~= false then
		local sp = Instance.new("Frame")
		sp.Name = "CategoryAccentSpine"
		sp.Size = UDim2.new(0, 4, 1, -16)
		sp.Position = UDim2.fromOffset(3, 8)
		sp.BackgroundColor3 = currentAccent
		sp.BackgroundTransparency = 1.0
		sp.BorderSizePixel = 0
		sp.Active = false
		sp.ZIndex = baseZ + 2
		sp.Parent = decor
		addCorner(sp, 2)
		spineFrame = sp
	end

	-- Zero noisy L-shaped corner brackets
	local cornerFrames: { Frame } = {}

	local function setAccent(newAccent: Color3)
		currentAccent = newAccent
		if spineFrame then
			spineFrame.BackgroundColor3 = newAccent
		end
	end

	local function setSelected(isSelected: boolean, selAccent: Color3?)
		local useAcc = selAccent or currentAccent
		frame.BackgroundColor3 = if isSelected then THEME.SurfaceHover else idleBg
		outerStroke.Color = if isSelected then useAcc else idleBorder
		outerStroke.Thickness = if isSelected then 2.0 else idleThick
		outerStroke.Transparency = 0.0
		if spineFrame then
			spineFrame.BackgroundColor3 = useAcc
			spineFrame.BackgroundTransparency = if isSelected then 0.0 else 1.0
		end
	end

	return {
		stroke = outerStroke,
		spine = spineFrame,
		sheen = sheen,
		gradient = grad,
		corners = cornerFrames,
		setAccent = setAccent,
		setSelected = setSelected,
	}
end

--------------------------------------------------------------------------------
-- 1. 24 Playable Vehicles (14 Canonical Cash Fleet + 10 Special/Milestone/VIP Rigs)
--------------------------------------------------------------------------------
type VehicleCardInfo = {
	id: string,
	name: string,
	shortName: string,
	roleSubtitle: string,
	price: number,
	coreCost: number,
	milestoneLevel: number?,
	storyArcUnlock: string?,
	isSpecialOrVip: boolean,
	isRobuxExotic: boolean,
	robuxPrice: number,
	productKey: string,
	exoticPerk: string,
	meshTemplate: string?,
	buildFallback: string?,
	accentColor: Color3,
	primaryColor: Color3,
	baseTier: number,
	topSpeed: number,
	accel: number,
	maxHealth: number,
	nitroPower: number,
}

local VEHICLE_CLASSES: { VehicleCardInfo } = {}
local CASH_VEHICLE_CLASSES: { VehicleCardInfo } = {}
local SPECIAL_VEHICLE_CLASSES: { VehicleCardInfo } = {}
local VEHICLE_BY_ID: { [string]: VehicleCardInfo } = {}
do
	local VEHICLE_ROLE_SUBTITLES: { [string]: string } = {
		Compact = "Tier 1 Urban Interceptor // Nimble Drift Handling",
		Sedan = "Tier 2 Street Bruiser V6 // Reinforced Ram Bumpers",
		Muscle = "Tier 2 Supercharged V8 // Wide Drift & Heavy Torque",
		Rally = "Tier 2 All-Weather AWD // Snow & Wet Precision Grip",
		SUV = "Tier 3 Ballistic 4x4 // Heavy Roadblock Breaker",
		Pickup = "Tier 3 6x6 Expedition Rammer // Wedge Bullbar",
		Sports = "Tier 3 Carbon Hypercar // Blistering 90 MPH Velocity",
		Van = "Tier 4 Vaultbreaker Rig // Riveted Bullion Armor",
		MonsterTruck = "Tier 4 66-Inch Monster // Stunt Ramp Crusher",
		SemiTruck = "Tier 4 Twin-Stack Semi // Steel Wedge Cowcatcher",
		DumpTruck = "Tier 5 Quarry Titan Hauler // Mining Momentum",
		Bulldozer = "Tier 5 Tracked Siege Dozer // Hydraulic Blade",
		WreckerCrane = "Tier 6 8x8 Siege Wrecker // Tungsten Ram Prow",
		ApexLeviathan = "Tier 6 Twin-Track Juggernaut // Sovereign Crusher",
		ValkyrieBuggy = "SPECIAL T4 Recon Strike Buggy // +20% Off-Road & Turret Tracking",
		InterceptorAPC = "SPECIAL T5 Tactical 6x6 APC // 760 HP & +25% Shelter Defense",
		CryoHalftrack = "SPECIAL T5 Cryo-Siege Halftrack // Frost Ram Slow & +25% Turret",
		RailgunTank = "SPECIAL T6 Aegis Twin-Rail Tank // 1,100 HP & +35% Boss Turret DMG",
		CyberHover = "VIP T5 Mag-Lev Hover-Interceptor // 104 MPH & +25% Turret Rate",
		PhantomBuggy = "VIP T5 Carbon Stealth Striker // -50% Heat & +30% Crit",
		GoldenDozer = "VIP T6 Sovereign 24K Siege Dozer // 980 HP & 1.5X Ram Loot",
		NebulaHypercar = "VIP T6 Nebula Mach-X Hypercar // 118 MPH & +35% Turret Rate",
		AlienMechAPC = "VIP T6 Captured Mothership 8x8 APC // 1,250 HP & +40% Turret DMG",
		OverlordCrawler = "APEX T6 Hex-Track Siege Crawler // 1,500 HP & 1.6X Smash Loot",
	}

	local FALLBACK_SPECIAL_SPECS: { [string]: any } = {
		ValkyrieBuggy = {
			DisplayName = "Valkyrie Recon Buggy",
			ShortName = "VALKYRIE",
			Tier = 4,
			Price = 24000,
			CoreCost = 45,
			MilestoneLevel = 20,
			RobuxPrice = 0,
			ProductKey = "",
			MeshTemplate = "CarBody_ArmoredReconBuggy",
			BuildArchetypeFallback = "Rally",
			ExoticPerk = "+20% TURRET LOCK & RECON SPEED",
			TopSpeed = 96,
			Acceleration = 46,
			MaxHealth = 520,
			PrimaryColor = Color3.fromRGB(48, 86, 68),
			AccentColor = SEMANTIC.Emerald,
		},
		InterceptorAPC = {
			DisplayName = "Vanguard 6x6 Interceptor APC",
			ShortName = "VANGUARD APC",
			Tier = 5,
			Price = 52000,
			CoreCost = 85,
			RobuxPrice = 0,
			ProductKey = "",
			MeshTemplate = "CarBody_ArmoredPickupTruck",
			BuildArchetypeFallback = "Pickup",
			ExoticPerk = "+25% ARMOR & TURRET STABILITY",
			TopSpeed = 88,
			Acceleration = 40,
			MaxHealth = 760,
			PrimaryColor = Color3.fromRGB(42, 62, 88),
			AccentColor = SEMANTIC.Cyan,
		},
		CryoHalftrack = {
			DisplayName = "Glacier Cryo-Halftrack",
			ShortName = "CRYO TRACK",
			Tier = 5,
			Price = 95000,
			CoreCost = 140,
			RobuxPrice = 0,
			ProductKey = "",
			MeshTemplate = "CarBody_ArmoredPickupTruck",
			BuildArchetypeFallback = "MonsterTruck",
			ExoticPerk = "CRYO FROST WAKE & +25% TURRET",
			TopSpeed = 84,
			Acceleration = 42,
			MaxHealth = 890,
			PrimaryColor = Color3.fromRGB(54, 128, 178),
			AccentColor = Color3.fromRGB(122, 236, 255),
		},
		RailgunTank = {
			DisplayName = "Aegis Twin-Rail Battle Tank",
			ShortName = "RAIL TANK",
			Tier = 6,
			Price = 165000,
			CoreCost = 220,
			MilestoneLevel = 40,
			RobuxPrice = 0,
			ProductKey = "",
			MeshTemplate = "CarBody_AlienMechAPC",
			BuildArchetypeFallback = "Bulldozer",
			ExoticPerk = "+35% BOSS RAIL-TURRET DMG",
			TopSpeed = 78,
			Acceleration = 38,
			MaxHealth = 1100,
			PrimaryColor = Color3.fromRGB(36, 50, 70),
			AccentColor = SEMANTIC.Cyan,
		},
		CyberHover = {
			DisplayName = "Cyber Hover-Interceptor",
			ShortName = "CYBER HOVER",
			Tier = 5,
			Price = 0,
			CoreCost = 0,
			RobuxPrice = 249,
			ProductKey = "ExoticCyberHover",
			MeshTemplate = "CarBody_CyberHoverInterceptor",
			BuildArchetypeFallback = "Sports",
			ExoticPerk = "+25% TURRET FIRE RATE",
			TopSpeed = 104,
			Acceleration = 50,
			MaxHealth = 640,
			PrimaryColor = Color3.fromRGB(24, 42, 66),
			AccentColor = Color3.fromRGB(45, 232, 255),
		},
		PhantomBuggy = {
			DisplayName = "Phantom Stealth Striker",
			ShortName = "PHANTOM",
			Tier = 5,
			Price = 0,
			CoreCost = 0,
			RobuxPrice = 349,
			ProductKey = "ExoticPhantomBuggy",
			MeshTemplate = "CarBody_ArmoredReconBuggy",
			BuildArchetypeFallback = "Rally",
			ExoticPerk = "-50% HEAT & +30% CRIT",
			TopSpeed = 110,
			Acceleration = 52,
			MaxHealth = 680,
			PrimaryColor = Color3.fromRGB(22, 24, 34),
			AccentColor = Color3.fromRGB(168, 72, 255),
		},
		GoldenDozer = {
			DisplayName = "Sovereign 24K Siege Dozer",
			ShortName = "24K DOZER",
			Tier = 6,
			Price = 0,
			CoreCost = 0,
			RobuxPrice = 499,
			ProductKey = "ExoticGoldenDozer",
			BuildArchetypeFallback = "Bulldozer",
			ExoticPerk = "980 HP & 1.5X RAM LOOT",
			TopSpeed = 82,
			Acceleration = 42,
			MaxHealth = 980,
			PrimaryColor = Color3.fromRGB(255, 205, 46),
			AccentColor = SEMANTIC.Gold,
		},
		NebulaHypercar = {
			DisplayName = "Nebula Mach-X Hypercar",
			ShortName = "NEBULA X",
			Tier = 6,
			Price = 0,
			CoreCost = 0,
			RobuxPrice = 599,
			ProductKey = "NebulaHypercar",
			MeshTemplate = "CarBody_CyberHoverInterceptor",
			BuildArchetypeFallback = "Sports",
			ExoticPerk = "118 MPH & +35% TURRET RATE",
			TopSpeed = 118,
			Acceleration = 56,
			MaxHealth = 860,
			PrimaryColor = Color3.fromRGB(24, 34, 68),
			AccentColor = Color3.fromRGB(92, 224, 255),
		},
		AlienMechAPC = {
			DisplayName = "Xeno-Tech Dreadnought APC",
			ShortName = "XENO APC",
			Tier = 6,
			Price = 0,
			CoreCost = 0,
			RobuxPrice = 799,
			ProductKey = "ExoticAlienMechAPC",
			MeshTemplate = "CarBody_AlienMechAPC",
			BuildArchetypeFallback = "ApexLeviathan",
			ExoticPerk = "1,250 HP & +40% TURRET DMG",
			TopSpeed = 88,
			Acceleration = 44,
			MaxHealth = 1250,
			PrimaryColor = Color3.fromRGB(24, 34, 48),
			AccentColor = Color3.fromRGB(72, 255, 196),
		},
		OverlordCrawler = {
			DisplayName = "Overlord Siege Crawler",
			ShortName = "OVERLORD",
			Tier = 6,
			Price = 0,
			CoreCost = 0,
			MilestoneLevel = 100,
			RobuxPrice = 899,
			ProductKey = "OverlordCrawler",
			MeshTemplate = "CarBody_AlienMechAPC",
			BuildArchetypeFallback = "ApexLeviathan",
			ExoticPerk = "1,500 HP & 1.6X SMASH LOOT",
			TopSpeed = 86,
			Acceleration = 46,
			MaxHealth = 1500,
			PrimaryColor = Color3.fromRGB(34, 24, 52),
			AccentColor = Color3.fromRGB(196, 88, 255),
		},
	}

	local DEFAULT_VEHICLE_ORDER: { string } = {
		"Compact",
		"Sedan",
		"Muscle",
		"Rally",
		"SUV",
		"Pickup",
		"Sports",
		"Van",
		"MonsterTruck",
		"SemiTruck",
		"DumpTruck",
		"Bulldozer",
		"WreckerCrane",
		"ApexLeviathan",
	}
	local DEFAULT_SPECIAL_ORDER: { string } = {
		"ValkyrieBuggy",
		"InterceptorAPC",
		"CryoHalftrack",
		"RailgunTank",
		"CyberHover",
		"PhantomBuggy",
		"GoldenDozer",
		"NebulaHypercar",
		"AlienMechAPC",
		"OverlordCrawler",
	}

	local CANONICAL_IDS: { string } = {}
	if type(GameConfig.VehicleOrder) == "table" and #GameConfig.VehicleOrder >= 14 then
		for _, vid in ipairs(GameConfig.VehicleOrder) do
			if type(vid) == "string" and not table.find(CANONICAL_IDS, vid) then
				table.insert(CANONICAL_IDS, vid)
			end
		end
	else
		CANONICAL_IDS = table.clone(DEFAULT_VEHICLE_ORDER)
	end

	local SPECIAL_VEHICLE_IDS: { string } = {}
	local seenSpecial: { [string]: boolean } = {}
	if type(GameConfig.RobuxVehicleOrder) == "table" and #GameConfig.RobuxVehicleOrder > 0 then
		for _, vid in ipairs(GameConfig.RobuxVehicleOrder) do
			local s = tostring(vid)
			if s ~= "" and not seenSpecial[s] and not table.find(CANONICAL_IDS, s) then
				seenSpecial[s] = true
				table.insert(SPECIAL_VEHICLE_IDS, s)
			end
		end
	end
	for _, fbVid in ipairs(DEFAULT_SPECIAL_ORDER) do
		if not seenSpecial[fbVid] and not table.find(CANONICAL_IDS, fbVid) then
			seenSpecial[fbVid] = true
			table.insert(SPECIAL_VEHICLE_IDS, fbVid)
		end
	end

	local function buildVehicleEntry(vid: string, isSpecialSlot: boolean): VehicleCardInfo
		local gcVeh: any = nil
		if type(GameConfig.GetVehicleConfig) == "function" then
			local ok, cfg = pcall(GameConfig.GetVehicleConfig, vid)
			if ok and type(cfg) == "table" then
				gcVeh = cfg
			end
		end
		if not gcVeh then
			if isSpecialSlot and type(GameConfig.RobuxVehicles) == "table" and type(GameConfig.RobuxVehicles[vid]) == "table" then
				gcVeh = GameConfig.RobuxVehicles[vid]
			elseif type(GameConfig.Vehicles) == "table" and type(GameConfig.Vehicles[vid]) == "table" then
				gcVeh = GameConfig.Vehicles[vid]
			end
		end
		local fbSpec = FALLBACK_SPECIAL_SPECS[vid]
		local src = gcVeh or fbSpec or {}

		local price = 0
		if not isSpecialSlot then
			if type(GameConfig.GetVehiclePrice) == "function" and gcVeh then
				local okP, p = pcall(GameConfig.GetVehiclePrice, vid)
				if okP and type(p) == "number" then
					price = math.max(0, math.floor(p))
				end
			elseif tonumber(src.Price or src.Cost) then
				price = math.max(0, math.floor(tonumber(src.Price or src.Cost) :: number))
			end
		else
			price = math.max(0, math.floor(tonumber(src.Price or src.Cost) or 0))
		end

		local coreCost = math.max(0, math.floor(tonumber(src.CoreCost) or 0))
		local robuxPrice = math.max(0, math.floor(tonumber(src.RobuxPrice) or 0))
		local rawProdKey = tostring(src.ProductKey or src.GamePassKey or (fbSpec and fbSpec.ProductKey) or "")
		if isSpecialSlot and robuxPrice > 0 and rawProdKey == "" then
			rawProdKey = "Exotic" .. vid
		end
		local isRobuxOnly = isSpecialSlot and robuxPrice > 0 and price <= 0 and coreCost <= 0
		local milestoneLvl = tonumber(src.MilestoneLevel or (fbSpec and fbSpec.MilestoneLevel))
		local storyArc = if type(src.StoryArcUnlock) == "string" and src.StoryArcUnlock ~= "" then src.StoryArcUnlock else nil

		local pCol = if typeof(src.PrimaryColor) == "Color3"
			then src.PrimaryColor
			elseif fbSpec and typeof(fbSpec.PrimaryColor) == "Color3" then fbSpec.PrimaryColor
			else Color3.fromRGB(45, 130, 230)
		local aCol = if typeof(src.AccentColor) == "Color3"
			then src.AccentColor
			elseif fbSpec and typeof(fbSpec.AccentColor) == "Color3" then fbSpec.AccentColor
			else THEME.TacticalCyan

		local dispName = sanitizeAscii(src.DisplayName or src.Name or (fbSpec and fbSpec.DisplayName) or vid)
		local shortName = sanitizeAscii(src.ShortName or (fbSpec and fbSpec.ShortName) or dispName)
		local subtitle = sanitizeAscii(src.Tagline or VEHICLE_ROLE_SUBTITLES[vid] or "Armored Combat Platform")

		return {
			id = vid,
			name = string.upper(if dispName ~= "" then dispName else vid),
			shortName = string.upper(if shortName ~= "" then shortName else vid),
			roleSubtitle = subtitle,
			price = price,
			coreCost = coreCost,
			milestoneLevel = if milestoneLvl and milestoneLvl > 0 then math.floor(milestoneLvl) else nil,
			storyArcUnlock = storyArc,
			isSpecialOrVip = isSpecialSlot,
			isRobuxExotic = isRobuxOnly or (robuxPrice > 0 and rawProdKey ~= ""),
			robuxPrice = robuxPrice,
			productKey = rawProdKey,
			exoticPerk = sanitizeAscii(src.ExoticPerk or (fbSpec and fbSpec.ExoticPerk) or (if isSpecialSlot then "SPECIAL COMBAT PERK" else "")),
			meshTemplate = if type(src.MeshTemplate) == "string" and src.MeshTemplate ~= ""
				then src.MeshTemplate
				elseif fbSpec and type(fbSpec.MeshTemplate) == "string" then fbSpec.MeshTemplate
				else nil,
			buildFallback = if type(src.BuildArchetypeFallback) == "string" and src.BuildArchetypeFallback ~= ""
				then src.BuildArchetypeFallback
				elseif fbSpec and type(fbSpec.BuildArchetypeFallback) == "string" then fbSpec.BuildArchetypeFallback
				else nil,
			accentColor = aCol,
			primaryColor = pCol,
			baseTier = math.clamp(math.floor(tonumber(src.BaseSmashTier or src.SmashTier or src.Tier) or (if isSpecialSlot then 5 else 1)), 1, 6),
			topSpeed = tonumber(src.TopSpeed) or (if isSpecialSlot then 96 else 65),
			accel = tonumber(src.Acceleration) or (if isSpecialSlot then 44 else 30),
			maxHealth = tonumber(src.MaxHealth) or (if isSpecialSlot then 650 else 150),
			nitroPower = tonumber(src.NitroMultiplier) or 1.65,
		}
	end

	for _, vid in ipairs(CANONICAL_IDS) do
		local entry = buildVehicleEntry(vid, false)
		table.insert(VEHICLE_CLASSES, entry)
		table.insert(CASH_VEHICLE_CLASSES, entry)
		VEHICLE_BY_ID[vid] = entry
	end
	for _, vid in ipairs(SPECIAL_VEHICLE_IDS) do
		local entry = buildVehicleEntry(vid, true)
		table.insert(VEHICLE_CLASSES, entry)
		table.insert(SPECIAL_VEHICLE_CLASSES, entry)
		VEHICLE_BY_ID[vid] = entry
	end
end

local function normalizeVehicleId(rawId: any): string
	if type(rawId) ~= "string" or rawId == "" then
		return "Compact"
	end
	if VEHICLE_BY_ID[rawId] then
		return rawId
	end
	if type(GameConfig.ResolveVehicleId) == "function" then
		local ok, res = pcall(GameConfig.ResolveVehicleId, rawId)
		if ok and type(res) == "string" and VEHICLE_BY_ID[res] then
			return res
		end
	end
	if type(GameConfig.NormalizeVehicleId) == "function" then
		local ok, res = pcall(GameConfig.NormalizeVehicleId, rawId)
		if ok and type(res) == "string" and VEHICLE_BY_ID[res] then
			return res
		end
	end
	local lower = string.lower(rawId)
	for _, v in ipairs(VEHICLE_CLASSES) do
		if string.lower(v.id) == lower then
			return v.id
		end
	end
	if lower == "hatchback" then
		return "Compact"
	elseif lower == "tank" or lower == "armoredtank" then
		return "Bulldozer"
	elseif lower == "boxtruck" then
		return "Van"
	end
	return "Compact"
end

local function computeSmashTier(baseTier: number, plowLvl: number): number
	if type(GameConfig.ComputeSmashPowerTier) == "function" then
		local ok, t = pcall(GameConfig.ComputeSmashPowerTier, baseTier, plowLvl)
		if ok and type(t) == "number" then
			return math.clamp(math.floor(t), 1, 6)
		end
	end
	local bonus = if plowLvl >= 18 then 2 elseif plowLvl >= 6 then 1 else 0
	return math.clamp(baseTier + bonus, baseTier, 6)
end

--------------------------------------------------------------------------------
-- 2. 10 Tactical Armor Vests (`GameConfig.ArmorVestOrder` & `GameConfig.ArmorVests`)
--------------------------------------------------------------------------------
type ArmorVestCardInfo = {
	id: string,
	order: number,
	tier: number,
	name: string,
	shortName: string,
	description: string,
	cost: number,
	coreCost: number,
	milestoneLevel: number?,
	gamePassKey: string?,
	robuxPrice: number?,
	meshTemplate: string,
	bonusShield: number,
	damageReductionPct: number,
	moveSpeedPct: number,
	hazardResistPct: number,
	overclockPct: number,
	recommendedWave: number,
	primaryColor: Color3,
	accentColor: Color3,
}

local ARMOR_VEST_ITEMS: { ArmorVestCardInfo } = {}
local ARMOR_VEST_BY_ID: { [string]: ArmorVestCardInfo } = {}
do
	local DEFAULT_VEST_ORDER: { string } = {
		"StarterTacShirt",
		"LightKevlarVest",
		"RiotPlateCarrier",
		"HazmatBioVest",
		"ShockTrooperRig",
		"ExoShieldHarness",
		"CryoReactiveArmor",
		"TitanDefenderSuit",
		"QuantumAegisRig",
		"ApexCommanderExo",
	}

	local FALLBACK_VESTS: { [string]: any } = {
		StarterTacShirt = {
			Tier = 1,
			DisplayName = "Defender Tac-Shirt",
			ShortName = "TAC-SHIRT",
			Price = 0,
			CoreCost = 0,
			MeshTemplate = "Gear_TacticalKevlarVest",
			BonusShield = 0,
			DamageReduction = 0.05,
			MoveSpeedBonus = 0.00,
			HazardResist = 0.00,
			OverclockBonus = 0.00,
			RecommendedWave = 1,
			PrimaryColor = Color3.fromRGB(40, 52, 68),
			AccentColor = SEMANTIC.Cyan,
			Description = "Standard Ironhaven patrol weave // Light 5% ballistic trauma buffer",
		},
		LightKevlarVest = {
			Tier = 2,
			DisplayName = "Recon Kevlar Vest",
			ShortName = "RECON KEVLAR",
			Price = 1200,
			CoreCost = 0,
			MilestoneLevel = 5,
			MeshTemplate = "Gear_TacticalKevlarVest",
			BonusShield = 30,
			DamageReduction = 0.10,
			MoveSpeedBonus = 0.02,
			HazardResist = 0.08,
			OverclockBonus = 0.02,
			RecommendedWave = 1,
			PrimaryColor = Color3.fromRGB(46, 68, 86),
			AccentColor = SEMANTIC.Cyan,
			Description = "Layered aramid patrol plates // +30 Shield & -10% alien bolt damage",
		},
		RiotPlateCarrier = {
			Tier = 3,
			DisplayName = "Vanguard Plate Carrier",
			ShortName = "PLATE CARRIER",
			Price = 3800,
			CoreCost = 8,
			MeshTemplate = "Gear_TacticalKevlarVest",
			BonusShield = 60,
			DamageReduction = 0.15,
			MoveSpeedBonus = 0.04,
			HazardResist = 0.14,
			OverclockBonus = 0.03,
			RecommendedWave = 2,
			PrimaryColor = Color3.fromRGB(52, 64, 78),
			AccentColor = Color3.fromRGB(96, 205, 255),
			Description = "Ceramic trauma inserts // +60 Shield & -15% kinetic/plasma impact",
		},
		HazmatBioVest = {
			Tier = 4,
			DisplayName = "Bio-Hazard Seal Rig",
			ShortName = "BIO-SEAL RIG",
			Price = 8500,
			CoreCost = 18,
			MeshTemplate = "Gear_TacticalKevlarVest",
			BonusShield = 95,
			DamageReduction = 0.20,
			MoveSpeedBonus = 0.06,
			HazardResist = 0.35,
			OverclockBonus = 0.04,
			RecommendedWave = 3,
			PrimaryColor = Color3.fromRGB(38, 72, 58),
			AccentColor = SEMANTIC.Emerald,
			Description = "Sealed neutralizer rig // +95 Shield, -20% DMG & +35% acid pool resist",
		},
		ShockTrooperRig = {
			Tier = 5,
			DisplayName = "Shock Trooper Carapace",
			ShortName = "SHOCK RIG",
			Price = 18000,
			CoreCost = 35,
			MeshTemplate = "Gear_TacticalKevlarVest",
			BonusShield = 130,
			DamageReduction = 0.25,
			MoveSpeedBonus = 0.08,
			HazardResist = 0.25,
			OverclockBonus = 0.05,
			RecommendedWave = 4,
			PrimaryColor = Color3.fromRGB(58, 48, 76),
			AccentColor = Color3.fromRGB(132, 196, 255),
			Description = "Heavy tungsten chest rig // +130 Shield, -25% DMG & +8% dash mobility",
		},
		ExoShieldHarness = {
			Tier = 6,
			DisplayName = "Exo-Shield Reactor Harness",
			ShortName = "EXO HARNESS",
			Price = 36000,
			CoreCost = 65,
			MilestoneLevel = 30,
			MeshTemplate = "Gear_ExoShieldReactorVest",
			BonusShield = 168,
			DamageReduction = 0.31,
			MoveSpeedBonus = 0.09,
			HazardResist = 0.32,
			OverclockBonus = 0.07,
			RecommendedWave = 5,
			PrimaryColor = Color3.fromRGB(28, 48, 72),
			AccentColor = SEMANTIC.Cyan,
			Description = "Chest-mounted xeno reactor // +168 Shield, -31% DMG & +7% gun overclock",
		},
		CryoReactiveArmor = {
			Tier = 7,
			DisplayName = "Cryo-Reactive Exo-Vest",
			ShortName = "CRYO EXO",
			Price = 68000,
			CoreCost = 110,
			MeshTemplate = "Gear_ExoShieldReactorVest",
			BonusShield = 205,
			DamageReduction = 0.37,
			MoveSpeedBonus = 0.11,
			HazardResist = 0.45,
			OverclockBonus = 0.09,
			RecommendedWave = 6,
			PrimaryColor = Color3.fromRGB(30, 62, 88),
			AccentColor = Color3.fromRGB(125, 240, 255),
			Description = "Sub-zero thermal baffles // +205 Shield, -37% DMG & +45% hazard resist",
		},
		TitanDefenderSuit = {
			Tier = 8,
			DisplayName = "Titan Siege Exo-Suit",
			ShortName = "TITAN EXO",
			Price = 125000,
			CoreCost = 175,
			MeshTemplate = "Gear_ExoShieldReactorVest",
			BonusShield = 245,
			DamageReduction = 0.43,
			MoveSpeedBonus = 0.12,
			HazardResist = 0.50,
			OverclockBonus = 0.11,
			RecommendedWave = 8,
			PrimaryColor = Color3.fromRGB(54, 46, 32),
			AccentColor = SEMANTIC.Gold,
			Description = "Goliath-grade siege armor // +245 Shield, -43% DMG & +11% weapon output",
		},
		QuantumAegisRig = {
			Tier = 9,
			DisplayName = "Quantum Aegis Reactor Rig",
			ShortName = "QUANTUM AEGIS",
			Price = 220000,
			CoreCost = 260,
			MilestoneLevel = 50,
			MeshTemplate = "Gear_ExoShieldReactorVest",
			BonusShield = 285,
			DamageReduction = 0.49,
			MoveSpeedBonus = 0.14,
			HazardResist = 0.58,
			OverclockBonus = 0.13,
			RecommendedWave = 9,
			PrimaryColor = Color3.fromRGB(40, 26, 68),
			AccentColor = Color3.fromRGB(186, 104, 255),
			Description = "Phase-deflection matrix // +285 Shield, -49% DMG & +14% dash speed",
		},
		ApexCommanderExo = {
			Tier = 10,
			DisplayName = "Apex Commander War-Rig",
			ShortName = "APEX WAR-RIG",
			Price = 360000,
			CoreCost = 360,
			MilestoneLevel = 85,
			GamePassKey = "ApexCommanderExo",
			RobuxPrice = 449,
			MeshTemplate = "Gear_ExoShieldReactorVest",
			BonusShield = 320,
			DamageReduction = 0.54,
			MoveSpeedBonus = 0.15,
			HazardResist = 0.65,
			OverclockBonus = 0.15,
			RecommendedWave = 10,
			PrimaryColor = Color3.fromRGB(58, 44, 18),
			AccentColor = SEMANTIC.Gold,
			Description = "Sovereign Tier 10 War-Rig // +320 Shield, -54% DMG, +15% Dash & +15% OC",
		},
	}

	local vestOrder: { string } = {}
	local seenVest: { [string]: boolean } = {}
	if type((GameConfig :: any).ArmorVestOrder) == "table" and #(GameConfig :: any).ArmorVestOrder > 0 then
		for _, vid in ipairs((GameConfig :: any).ArmorVestOrder) do
			local s = tostring(vid)
			if s ~= "" and not seenVest[s] then
				seenVest[s] = true
				table.insert(vestOrder, s)
			end
		end
	end
	for _, fbId in ipairs(DEFAULT_VEST_ORDER) do
		if not seenVest[fbId] then
			seenVest[fbId] = true
			table.insert(vestOrder, fbId)
		end
	end

	local function toPercentInt(val: any, defaultPct: number): number
		local n = tonumber(val)
		if n == nil then
			return defaultPct
		end
		if n > 0 and n <= 1.0 then
			return math.floor(n * 100 + 0.5)
		end
		return math.floor(n + 0.5)
	end

	local gcVests = if type((GameConfig :: any).ArmorVests) == "table" then (GameConfig :: any).ArmorVests else {}
	for idx, vestId in ipairs(vestOrder) do
		local gc = gcVests[vestId]
		local fb = FALLBACK_VESTS[vestId] or {}
		local src = if type(gc) == "table" then gc else fb
		local tier = math.clamp(math.floor(tonumber(src.Tier or fb.Tier) or idx), 1, 10)
		local defaultMesh = if tier >= 6 then "Gear_ExoShieldReactorVest" else "Gear_TacticalKevlarVest"
		local meshTpl = tostring(src.MeshTemplate or fb.MeshTemplate or defaultMesh)
		local cost = math.max(0, math.floor(tonumber(src.Price or src.Cost or fb.Price) or 0))
		local coreCost = math.max(0, math.floor(tonumber(src.CoreCost or fb.CoreCost) or 0))
		if vestId == "StarterTacShirt" then
			cost = 0
			coreCost = 0
		end
		local msLvl = tonumber(src.MilestoneLevel or fb.MilestoneLevel)
		local gpKey = if type(src.GamePassKey or src.ProductKey or fb.GamePassKey) == "string"
			then tostring(src.GamePassKey or src.ProductKey or fb.GamePassKey)
			else nil
		if gpKey == "" then
			gpKey = nil
		end
		local rbxPrice = tonumber(src.RobuxPrice or fb.RobuxPrice)

		local pCol = if typeof(src.PrimaryColor) == "Color3"
			then src.PrimaryColor
			elseif typeof(fb.PrimaryColor) == "Color3" then fb.PrimaryColor
			else Color3.fromRGB(36, 50, 68)
		local aCol = if typeof(src.AccentColor) == "Color3"
			then src.AccentColor
			elseif typeof(fb.AccentColor) == "Color3" then fb.AccentColor
			else (if tier >= 8 then SEMANTIC.Gold elseif tier >= 6 then SEMANTIC.Cyan else SEMANTIC.Emerald)

		local entry: ArmorVestCardInfo = {
			id = vestId,
			order = idx,
			tier = tier,
			name = string.upper(sanitizeAscii(src.DisplayName or src.Name or fb.DisplayName or vestId)),
			shortName = string.upper(sanitizeAscii(src.ShortName or fb.ShortName or vestId)),
			description = sanitizeAscii(src.Description or fb.Description or "Tactical ballistic & energy defense rig"),
			cost = cost,
			coreCost = coreCost,
			milestoneLevel = if msLvl and msLvl > 0 then math.floor(msLvl) else nil,
			gamePassKey = gpKey,
			robuxPrice = if rbxPrice and rbxPrice > 0 then math.floor(rbxPrice) else nil,
			meshTemplate = meshTpl,
			bonusShield = math.max(0, math.floor(tonumber(src.BonusShield or fb.BonusShield) or 0)),
			damageReductionPct = math.clamp(toPercentInt(src.DamageReduction or fb.DamageReduction, 5 * tier), 0, 80),
			moveSpeedPct = math.clamp(toPercentInt(src.MoveSpeedBonus or fb.MoveSpeedBonus, tier), 0, 35),
			hazardResistPct = math.clamp(toPercentInt(src.HazardResist or fb.HazardResist, tier * 5), 0, 90),
			overclockPct = math.clamp(toPercentInt(src.OverclockBonus or fb.OverclockBonus, tier), 0, 35),
			recommendedWave = math.clamp(math.floor(tonumber(src.RecommendedWave or fb.RecommendedWave) or tier), 1, 10),
			primaryColor = pCol,
			accentColor = aCol,
		}
		table.insert(ARMOR_VEST_ITEMS, entry)
		ARMOR_VEST_BY_ID[vestId] = entry
	end
end

--------------------------------------------------------------------------------
-- 3. Customization Palettes (16 Paints, 4 Roof Kits, 6 Rims, 0..5 Underglows)
--------------------------------------------------------------------------------
type PaintOption = { Index: number, Id: string, Name: string, Color: Color3, Price: number }
type FinishOption = { Id: string, Name: string, Subtitle: string, Material: Enum.Material, Reflectance: number, NeonTrim: boolean, Matte: boolean, Price: number }
type RimOption = { Index: number, Name: string, Color: Color3, Material: Enum.Material, Reflectance: number, Price: number }
type UnderglowOption = { Index: number, Name: string, Color: Color3, Enabled: boolean, Price: number }

local PAINT_OPTIONS: { PaintOption } = {
	{ Index = 1, Id = "ApexCrimson", Name = "Apex Crimson", Color = Color3.fromRGB(214, 38, 46), Price = 0 },
	{ Index = 2, Id = "ElectricCobalt", Name = "Electric Cobalt", Color = Color3.fromRGB(34, 112, 232), Price = 0 },
	{ Index = 3, Id = "GlacierWhite", Name = "Glacier White", Color = Color3.fromRGB(236, 242, 250), Price = 0 },
	{ Index = 4, Id = "ArcticCyan", Name = "Arctic Cyan", Color = Color3.fromRGB(38, 210, 238), Price = 300 },
	{ Index = 5, Id = "AmberHazard", Name = "Amber Hazard", Color = Color3.fromRGB(245, 168, 28), Price = 450 },
	{ Index = 6, Id = "ToxicLime", Name = "Toxic Lime", Color = Color3.fromRGB(92, 232, 58), Price = 500 },
	{ Index = 7, Id = "HyperViolet", Name = "Hyper Violet", Color = Color3.fromRGB(138, 56, 238), Price = 650 },
	{ Index = 8, Id = "SunsetCopper", Name = "Sunset Copper", Color = Color3.fromRGB(218, 102, 42), Price = 800 },
	{ Index = 9, Id = "EmeraldFrost", Name = "Emerald Frost", Color = Color3.fromRGB(24, 178, 118), Price = 950 },
	{ Index = 10, Id = "NordicSlate", Name = "Nordic Slate", Color = Color3.fromRGB(74, 88, 108), Price = 1100 },
	{ Index = 11, Id = "ObsidianMatte", Name = "Obsidian Matte", Color = Color3.fromRGB(24, 27, 34), Price = 1500 },
	{ Index = 12, Id = "TitaniumChrome", Name = "Titanium Chrome", Color = Color3.fromRGB(172, 184, 200), Price = 2000 },
	{ Index = 13, Id = "MidnightRose", Name = "Midnight Rose", Color = Color3.fromRGB(210, 44, 128), Price = 2600 },
	{ Index = 14, Id = "FrostbiteBlue", Name = "Frostbite Blue", Color = Color3.fromRGB(96, 174, 245), Price = 3400 },
	{ Index = 15, Id = "CrimsonCarbon", Name = "Crimson Carbon", Color = Color3.fromRGB(128, 22, 34), Price = 5000 },
	{ Index = 16, Id = "Sovereign24KGold", Name = "Sovereign 24K Gold", Color = Color3.fromRGB(255, 208, 46), Price = 15000 },
}
local GOLD_PAINT_INDEX = 16
if type(GameConfig.PaintPalette) == "table" then
	for idx = 1, math.max(16, #GameConfig.PaintPalette) do
		local src = GameConfig.PaintPalette[idx]
		if type(src) == "table" and typeof(src.Color) == "Color3" then
			local fb = PAINT_OPTIONS[idx]
			local pId = tostring(src.Id or (if fb then fb.Id else "Paint" .. tostring(idx)))
			local pName = sanitizeAscii(src.Name or (if fb then fb.Name else pId))
			local resolvedPrice = math.max(0, math.floor(tonumber(src.Price or src.Cost) or (if fb then fb.Price else 500)))
			if idx <= 3 then
				resolvedPrice = 0
			end
			PAINT_OPTIONS[idx] = {
				Index = idx,
				Id = pId,
				Name = pName,
				Color = src.Color,
				Price = resolvedPrice,
			}
			if string.find(string.lower(pId), "24k") or string.find(string.lower(pName), "24k") then
				GOLD_PAINT_INDEX = idx
			end
		end
	end
end

local FINISH_OPTIONS: { FinishOption } = {
	{ Id = "Metallic", Name = "STOCK ROOF", Subtitle = "Clean factory profile", Material = Enum.Material.Metal, Reflectance = 0.18, NeonTrim = false, Matte = false, Price = 0 },
	{ Id = "Gloss", Name = "GT AERO WING", Subtitle = "3D carbon spoiler", Material = Enum.Material.SmoothPlastic, Reflectance = 0.28, NeonTrim = false, Matte = false, Price = 0 },
	{ Id = "MatteArmor", Name = "TACTICAL RACK", Subtitle = "3D armored roof rack", Material = Enum.Material.SmoothPlastic, Reflectance = 0.02, NeonTrim = false, Matte = true, Price = 400 },
	{ Id = "NeonTrim", Name = "TWIN THRUSTERS", Subtitle = "3D rear booster pods", Material = Enum.Material.Metal, Reflectance = 0.24, NeonTrim = true, Matte = false, Price = 1200 },
}
if type(GameConfig.Finishes) == "table" then
	for _, fOpt in ipairs(FINISH_OPTIONS) do
		for k, src in pairs(GameConfig.Finishes) do
			if type(src) == "table" and tostring(src.Id or k) == fOpt.Id then
				if typeof(src.Material) == "EnumItem" then
					fOpt.Material = src.Material
				end
				if tonumber(src.Reflectance) ~= nil then
					fOpt.Reflectance = tonumber(src.Reflectance) :: number
				end
				fOpt.Price = math.max(0, math.floor(tonumber(src.Price or src.Cost) or fOpt.Price))
				break
			end
		end
	end
end

local RIM_OPTIONS: { RimOption } = {
	{ Index = 1, Name = "Stock Alloy", Color = Color3.fromRGB(202, 210, 222), Material = Enum.Material.Metal, Reflectance = 0.24, Price = 0 },
	{ Index = 2, Name = "Carbon Black", Color = Color3.fromRGB(36, 40, 48), Material = Enum.Material.Metal, Reflectance = 0.14, Price = 350 },
	{ Index = 3, Name = "24K Gold", Color = Color3.fromRGB(255, 204, 42), Material = Enum.Material.Metal, Reflectance = 0.34, Price = 650 },
	{ Index = 4, Name = "Neon Cyan", Color = Color3.fromRGB(40, 228, 255), Material = Enum.Material.Neon, Reflectance = 0.0, Price = 900 },
	{ Index = 5, Name = "Crimson Blaze", Color = Color3.fromRGB(242, 46, 62), Material = Enum.Material.Metal, Reflectance = 0.22, Price = 1600 },
	{ Index = 6, Name = "Emerald Plasma", Color = Color3.fromRGB(46, 238, 116), Material = Enum.Material.Neon, Reflectance = 0.0, Price = 3500 },
}
if type((VehicleCatalog :: any).CustomWheelStyles) == "table" then
	for idx = 1, 6 do
		local ws = (VehicleCatalog :: any).CustomWheelStyles[idx]
		if type(ws) == "table" and typeof(ws.Color) == "Color3" then
			RIM_OPTIONS[idx].Name = sanitizeAscii(ws.Name or RIM_OPTIONS[idx].Name)
			RIM_OPTIONS[idx].Color = ws.Color
			if typeof(ws.Material) == "EnumItem" then
				RIM_OPTIONS[idx].Material = ws.Material
			end
			if tonumber(ws.Reflectance) ~= nil then
				RIM_OPTIONS[idx].Reflectance = tonumber(ws.Reflectance) :: number
			end
		end
	end
end
if type(GameConfig.RimPalette) == "table" then
	for idx = 1, math.min(6, #GameConfig.RimPalette) do
		local src = GameConfig.RimPalette[idx]
		if type(src) == "table" then
			RIM_OPTIONS[idx].Price = math.max(0, math.floor(tonumber(src.Price or src.Cost) or RIM_OPTIONS[idx].Price))
		end
	end
end

local UNDERGLOW_OPTIONS: { UnderglowOption } = {
	{ Index = 0, Name = "Off", Color = Color3.fromRGB(46, 54, 68), Enabled = false, Price = 0 },
	{ Index = 1, Name = "Ice Cyan", Color = Color3.fromRGB(40, 225, 255), Enabled = true, Price = 650 },
	{ Index = 2, Name = "Hazard Amber", Color = Color3.fromRGB(255, 178, 28), Enabled = true, Price = 750 },
	{ Index = 3, Name = "Ultraviolet", Color = Color3.fromRGB(158, 62, 255), Enabled = true, Price = 950 },
	{ Index = 4, Name = "Toxic Emerald", Color = Color3.fromRGB(48, 242, 118), Enabled = true, Price = 1100 },
	{ Index = 5, Name = "Crimson Pulse", Color = Color3.fromRGB(255, 45, 72), Enabled = true, Price = 1400 },
}
if type(GameConfig.UnderglowPalette) == "table" then
	for _, uOpt in ipairs(UNDERGLOW_OPTIONS) do
		for k, src in pairs(GameConfig.UnderglowPalette) do
			if type(src) == "table" and tonumber(src.Index or src.Id or k) == uOpt.Index then
				uOpt.Name = sanitizeAscii(src.Name or uOpt.Name)
				if typeof(src.Color) == "Color3" and uOpt.Index > 0 then
					uOpt.Color = src.Color
				end
				if type(src.Enabled) == "boolean" then
					uOpt.Enabled = src.Enabled
				end
				uOpt.Price = math.max(0, math.floor(tonumber(src.Price or src.Cost) or uOpt.Price))
				break
			end
		end
	end
end

--------------------------------------------------------------------------------
-- 4. 16 Upgrade Tracks x 30 Levels (480 Total Steps!) + Before -> After Guidance
--------------------------------------------------------------------------------
type UpgradeGroupId = "WeaponCrit" | "VestDash" | "Vehicle"

type UpgradeTrackSpec = {
	id: string,
	group: UpgradeGroupId,
	order: number,
	title: string,
	howItHelps: string,
	previewMode: "Weapon" | "Vest" | "Vehicle" | "Diorama",
	dioramaId: string?,
	basePriority: number,
	beforeAfterText: (lvl: number, maxLvl: number) -> string,
}

local MAX_UPGRADE_LEVEL = if type(GameConfig.Upgrades) == "table" and tonumber(GameConfig.Upgrades.MaxLevel)
	then math.max(30, math.floor(tonumber(GameConfig.Upgrades.MaxLevel) :: number))
	else 30

local UPGRADE_STEP_COSTS = {
	350, 550, 850, 1300, 2000, 3000, 4500, 6500, 9500, 13500,
	19000, 26500, 36500, 50000, 68000, 92000, 124000, 165000, 215000, 275000,
	345000, 430000, 530000, 650000, 790000, 950000, 1140000, 1360000, 1620000,
}

local UPGRADE_TRACKS: { UpgradeTrackSpec } = {
	-- 4 WEAPON & CRIT TRACKS
	{
		id = "WeaponOverclock",
		group = "WeaponCrit",
		order = 2,
		title = "WEAPON OVERCLOCK CORE",
		howItHelps = "HOW IT HELPS: Melts alien bosses, UFO gunships & Goliath armor faster",
		previewMode = "Weapon",
		basePriority = 100,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local curPct = (lvl - 1) * 8
			if lvl >= maxLvl then
				return string.format("Weapon DMG: +%d%% (MAX OVERCLOCK)", curPct)
			end
			return string.format("Weapon DMG: +%d%% -> +%d%% (+8%%)", curPct, curPct + 8)
		end,
	},
	{
		id = "WeakpointOptics",
		group = "WeaponCrit",
		order = 3,
		title = "WEAKPOINT CRIT OPTICS",
		howItHelps = "HOW IT HELPS: Boosts weakpoint/headshot crit damage & precision lock range",
		previewMode = "Weapon",
		basePriority = 95,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local curCrit = (lvl - 1) * 5
			if lvl >= maxLvl then
				return string.format("Weakpoint Crit DMG: +%d%% (MAX OPTICS)", curCrit)
			end
			return string.format("Weakpoint Crit DMG: +%d%% -> +%d%% (+5%%)", curCrit, curCrit + 5)
		end,
	},
	{
		id = "ReloadServos",
		group = "WeaponCrit",
		order = 4,
		title = "RAPID CYCLING SERVOS",
		howItHelps = "HOW IT HELPS: Accelerates weapon fire rate, chamber cooling & reload speed",
		previewMode = "Weapon",
		basePriority = 91,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local curRate = math.floor((lvl - 1) * 3.5 + 0.5)
			local nextRate = math.floor(lvl * 3.5 + 0.5)
			if lvl >= maxLvl then
				return string.format("Fire Rate & Cooling: +%d%% (MAX SERVOS)", curRate)
			end
			return string.format("Fire Rate & Cooling: +%d%% -> +%d%%", curRate, nextRate)
		end,
	},
	{
		id = "RoofTurretCore",
		group = "WeaponCrit",
		order = 5,
		title = "AUTO ROOF-TURRET AI",
		howItHelps = "HOW IT HELPS: Turns every vehicle's roof cannon into a long-range UFO shredder",
		previewMode = "Diorama",
		dioramaId = "AutoTurretGimbal",
		basePriority = 92,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local curDmg = (lvl - 1) * 12
			local curRng = (lvl - 1) * 4
			if lvl >= maxLvl then
				return string.format("Turret: +%d%% DMG | +%dm Range (MAX)", curDmg, curRng)
			end
			return string.format("Turret DMG: +%d%% -> +%d%% | Range: +%dm -> +%dm", curDmg, curDmg + 12, curRng, curRng + 4)
		end,
	},

	-- 4 VEST & DASH TRACKS
	{
		id = "ExoShield",
		group = "VestDash",
		order = 11,
		title = "EXO-SUIT ENERGY SHIELD",
		howItHelps = "HOW IT HELPS: Absorbs alien acid & laser hits on foot + faster shelter regen",
		previewMode = "Vest",
		basePriority = 97,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local passBonus = (if player:GetAttribute("Pass_VIPBundle") == true or player:GetAttribute("VIPBundle") == true then 100 else 0)
				+ (if player:GetAttribute("Pass_HeatShieldScanner") == true or player:GetAttribute("HeatShieldScanner") == true then 50 else 0)
			local curShield = 100 + passBonus + (lvl - 1) * 18
			if lvl >= maxLvl then
				return string.format("Base Shield: %d HP (MAX +%d%% Regen)", curShield, (lvl - 1) * 8)
			end
			return string.format("Base Shield: %d -> %d (+18 HP & +8%% Regen)", curShield, curShield + 18)
		end,
	},
	{
		id = "VestPlating",
		group = "VestDash",
		order = 12,
		title = "COMPOSITE VEST PLATING",
		howItHelps = "HOW IT HELPS: Reinforces equipped armor vest shield capacity & trauma buffer",
		previewMode = "Vest",
		basePriority = 93,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local curBonus = (lvl - 1) * 12
			if lvl >= maxLvl then
				return string.format("Vest Bonus Shield: +%d HP (MAX PLATING)", curBonus)
			end
			return string.format("Vest Bonus Shield: +%d -> +%d HP (+12 HP)", curBonus, curBonus + 12)
		end,
	},
	{
		id = "DashThrusters",
		group = "VestDash",
		order = 13,
		title = "TACTICAL DASH THRUSTERS",
		howItHelps = "HOW IT HELPS: Faster on-foot sprint & evade dash to dodge boss shockwaves",
		previewMode = "Vest",
		basePriority = 89,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local curSpd = (lvl - 1) * 2
			if lvl >= maxLvl then
				return string.format("Sprint & Dash Impulse: +%d%% (MAX)", curSpd)
			end
			return string.format("Sprint & Dash Impulse: +%d%% -> +%d%% (+2%%)", curSpd, curSpd + 2)
		end,
	},
	{
		id = "CoreExtractor",
		group = "VestDash",
		order = 14,
		title = "XENO-CORE EXTRACTOR",
		howItHelps = "HOW IT HELPS: Multiplies Alien Cores & Wave Cash to unlock vests & guns faster",
		previewMode = "Diorama",
		dioramaId = "DoubleExtractorReactor",
		basePriority = 94,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local curPct = (lvl - 1) * 10
			if lvl >= maxLvl then
				return string.format("Cores & Wave Cash: +%d%% (MAX)", curPct)
			end
			return string.format("Cores & Wave Cash: +%d%% -> +%d%% (+10%%)", curPct, curPct + 10)
		end,
	},

	-- 8 VEHICLE COMBAT & MOBILITY TRACKS
	{
		id = "Plow",
		group = "Vehicle",
		order = 21,
		title = "HYDRAULIC WRECKING PLOW",
		howItHelps = "HOW IT HELPS: Crushes heavier props & adds +1 Smash Tier at Lv.6 (+2 at Lv.18)",
		previewMode = "Vehicle",
		basePriority = 88,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local curPct = (lvl - 1) * 10
			if lvl >= maxLvl then
				return string.format("Ram Force: +%d%% | +2 Smash Tiers Active (MAX)", curPct)
			end
			local tierNote = if lvl == 5 then " (UNLOCKS +1 TIER!)" elseif lvl == 17 then " (UNLOCKS +2 TIER!)" else ""
			return string.format("Ram Force: +%d%% -> +%d%%%s", curPct, curPct + 10, tierNote)
		end,
	},
	{
		id = "Armor",
		group = "Vehicle",
		order = 22,
		title = "BALLISTIC CHASSIS PLATING",
		howItHelps = "HOW IT HELPS: Survive Goliath slams, UFO plasma blasts & patrol collisions",
		previewMode = "Vehicle",
		basePriority = 85,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local curPct = (lvl - 1) * 12
			if lvl >= maxLvl then
				return string.format("Vehicle HP: +%d%% (MAX ARMOR)", curPct)
			end
			return string.format("Vehicle HP: +%d%% -> +%d%% (+12%%)", curPct, curPct + 12)
		end,
	},
	{
		id = "Turbo",
		group = "Vehicle",
		order = 23,
		title = "TWIN-SCROLL TURBO & COOLING",
		howItHelps = "HOW IT HELPS: Escape alien ambushes fast & speed up weapon cooling",
		previewMode = "Vehicle",
		basePriority = 84,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local curAcc = (lvl - 1) * 4
			local curRate = (lvl - 1) * 3
			if lvl >= maxLvl then
				return string.format("Accel: +%d%% | Fire Rate: +%d%% (MAX)", curAcc, curRate)
			end
			return string.format("Accel: +%d%% -> +%d%% | Fire Rate: +%d%% -> +%d%%", curAcc, curAcc + 4, curRate, curRate + 3)
		end,
	},
	{
		id = "Engine",
		group = "Vehicle",
		order = 24,
		title = "V12 INTERCEPTOR ENGINE",
		howItHelps = "HOW IT HELPS: Sprint across districts to rescue besieged Safe Shelters",
		previewMode = "Vehicle",
		basePriority = 80,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local curPct = (lvl - 1) * 3
			if lvl >= maxLvl then
				return string.format("Top Speed: +%d%% (MAX)", curPct)
			end
			return string.format("Top Speed: +%d%% -> +%d%% (+3%%)", curPct, curPct + 3)
		end,
	},
	{
		id = "Nitro",
		group = "Vehicle",
		order = 25,
		title = "CRYO-PLASMA THRUSTERS",
		howItHelps = "HOW IT HELPS: Stronger nitro bursts, quicker tank refill & faster breach speed",
		previewMode = "Vehicle",
		basePriority = 78,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local curPct = (lvl - 1) * 6
			if lvl >= maxLvl then
				return string.format("Boost & Recharge: +%d%% (MAX)", curPct)
			end
			return string.format("Boost & Recharge: +%d%% -> +%d%% (+6%%)", curPct, curPct + 6)
		end,
	},
	{
		id = "BountyMagnet",
		group = "Vehicle",
		order = 26,
		title = "SMASH & CRATE MAGNET",
		howItHelps = "HOW IT HELPS: Boosts cash earned from every smashed prop & supply crate",
		previewMode = "Vehicle",
		basePriority = 82,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local curPct = (lvl - 1) * 6
			if lvl >= maxLvl then
				return string.format("Smash & Crate Cash: +%d%% (MAX)", curPct)
			end
			return string.format("Smash & Crate Cash: +%d%% -> +%d%% (+6%%)", curPct, curPct + 6)
		end,
	},
	{
		id = "Tires",
		group = "Vehicle",
		order = 27,
		title = "STUDDED MAG-GRIP TIRES",
		howItHelps = "HOW IT HELPS: Razor-sharp cornering & zero spinouts on wet or snowy roads",
		previewMode = "Vehicle",
		basePriority = 74,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local curPct = (lvl - 1) * 5
			if lvl >= maxLvl then
				return string.format("Cornering Grip: +%d%% (MAX)", curPct)
			end
			return string.format("Cornering Grip: +%d%% -> +%d%% (+5%%)", curPct, curPct + 5)
		end,
	},
	{
		id = "Rollcage",
		group = "Vehicle",
		order = 28,
		title = "GYRO IMPACT ROLLCAGE",
		howItHelps = "HOW IT HELPS: Cuts incoming collision damage & keeps your car upright",
		previewMode = "Vehicle",
		basePriority = 72,
		beforeAfterText = function(lvl: number, maxLvl: number): string
			local curPct = (lvl - 1) * 8
			if lvl >= maxLvl then
				return string.format("Collision Defense: +%d%% (MAX)", curPct)
			end
			return string.format("Collision Defense: +%d%% -> +%d%% (+8%%)", curPct, curPct + 8)
		end,
	},
}

local UPGRADE_TRACK_BY_ID: { [string]: UpgradeTrackSpec } = {}
for _, trk in ipairs(UPGRADE_TRACKS) do
	if type(GameConfig.Upgrades) == "table" and type(GameConfig.Upgrades[trk.id]) == "table" then
		local gcUpg = GameConfig.Upgrades[trk.id]
		if type(gcUpg.DisplayName) == "string" and gcUpg.DisplayName ~= "" then
			trk.title = string.upper(sanitizeAscii(gcUpg.DisplayName))
		end
		if type(gcUpg.HowItHelps) == "string" and gcUpg.HowItHelps ~= "" then
			local h = sanitizeAscii(gcUpg.HowItHelps)
			trk.howItHelps = if string.find(string.upper(h), "HOW IT HELPS", 1, true) then h else ("HOW IT HELPS: " .. h)
		end
	end
	UPGRADE_TRACK_BY_ID[trk.id] = trk
end

-- Dynamically append any extra tracks from GameConfig.UpgradeOrder if added in the future
if type(GameConfig.UpgradeOrder) == "table" and type(GameConfig.Upgrades) == "table" then
	for idx, rawId in ipairs(GameConfig.UpgradeOrder) do
		local tid = tostring(rawId)
		if tid ~= "" and not UPGRADE_TRACK_BY_ID[tid] and type(GameConfig.Upgrades[tid]) == "table" then
			local gcT = GameConfig.Upgrades[tid]
			local catStr = string.upper(tostring(gcT.Category or "DEFENDER"))
			local grp: UpgradeGroupId = if catStr == "VEHICLE"
				then "Vehicle"
				elseif string.find(string.lower(tid), "vest") or string.find(string.lower(tid), "dash") or string.find(string.lower(tid), "shield") then "VestDash"
				else "WeaponCrit"
			local bonusPct = math.max(2, math.floor((tonumber(gcT.BonusPerLevel) or 0.05) * 100 + 0.5))
			local dynSpec: UpgradeTrackSpec = {
				id = tid,
				group = grp,
				order = 18 + idx,
				title = string.upper(sanitizeAscii(gcT.DisplayName or gcT.Name or tid)),
				howItHelps = "HOW IT HELPS: " .. sanitizeAscii(gcT.HowItHelps or gcT.Description or "Upgrades combat performance"),
				previewMode = if grp == "Vehicle" then "Vehicle" elseif grp == "VestDash" then "Vest" else "Weapon",
				basePriority = 82,
				beforeAfterText = function(lvl: number, maxLvl: number): string
					local cur = (lvl - 1) * bonusPct
					if lvl >= maxLvl then
						return string.format("Bonus: +%d%% (MAX)", cur)
					end
					return string.format("Bonus: +%d%% -> +%d%% (+%d%%)", cur, cur + bonusPct, bonusPct)
				end,
			}
			table.insert(UPGRADE_TRACKS, dynSpec)
			UPGRADE_TRACK_BY_ID[tid] = dynSpec
		end
	end
end

type GadgetCardInfo = {
	id: string,
	slot: "Active" | "Passive",
	keybind: string,
	name: string,
	price: number,
	subtitle: string,
}

local GADGET_ITEMS: { GadgetCardInfo } = {
	{
		id = "ShockwaveSlam",
		slot = "Active",
		keybind = "[Q] ACTIVE",
		name = "KINETIC SHOCKWAVE",
		price = 3500,
		subtitle = "36-Stud Concussive Pulse [Q] // Knocks Back Swarms",
	},
	{
		id = "EMPJammer",
		slot = "Active",
		keybind = "[Q] ACTIVE",
		name = "ALIEN EMP DISRUPTOR",
		price = 9000,
		subtitle = "Electromagnetic Pulse [Q] // Stuns Aliens & UFOs 6s",
	},
	{
		id = "RamJet",
		slot = "Active",
		keybind = "[Q] ACTIVE",
		name = "SUPERSONIC THRUSTER",
		price = 22000,
		subtitle = "Forward Surge Thruster [Q] // High-Impact Breach",
	},
	{
		id = "LootMagnetPulse",
		slot = "Passive",
		keybind = "PASSIVE",
		name = "SUPPLY CORE MAGNET",
		price = 6500,
		subtitle = "Passive Module // Auto-Pulls Crates & +20% Crit",
	},
	{
		id = "ChainDetonator",
		slot = "Passive",
		keybind = "PASSIVE",
		name = "CHAIN DETONATOR",
		price = 18000,
		subtitle = "Passive Module // Defeated Targets Trigger Blast Wave",
	},
	{
		id = "SpikedDozerBlade",
		slot = "Passive",
		keybind = "PASSIVE",
		name = "SIEGE BREAKER PROW",
		price = 45000,
		subtitle = "Passive Module // +35% Heavy Armor & Boss Impact",
	},
}

if type(GameConfig.Gadgets) == "table" then
	for _, gItem in ipairs(GADGET_ITEMS) do
		local src = GameConfig.Gadgets[gItem.id]
		if type(src) == "table" then
			gItem.price = math.max(0, math.floor(tonumber(src.Price) or gItem.price))
		end
	end
end

--------------------------------------------------------------------------------
-- 5. 24 Visually & Mechanically Unique 3D Weapons + Categorized VIP Store Items
--------------------------------------------------------------------------------
type TabId = "Weapons" | "Vests" | "Upgrades" | "Vehicles" | "Customize" | "VIP"
type WeaponFilterId = "ALL" | "MY_GEAR" | "CAN_BUY"
type VestFilterId = "ALL" | "MY_GEAR" | "CAN_BUY"
type UpgradeFilterId = "ALL" | "WEAPON_CRIT" | "VEST_DASH" | "VEHICLE"
type VehicleFilterId = "ALL" | "MY_GEAR" | "CAN_BUY"
type VipFilterId = "ALL" | "EXOTIC_CARS" | "MYTHIC_GEAR" | "PASSES_VAULTS"

type WeaponCardInfo = {
	id: string,
	name: string,
	displayName: string,
	category: string,
	specialEffect: string,
	tacticalRole: string,
	attachmentStyle: string,
	accentColor: Color3,
	receiverColor: Color3,
	level: number,
	requiredLevel: number,
	milestoneLevel: number?,
	meshTemplate: string,
	preferredMeshCandidates: { string },
	cost: number,
	coreCost: number,
	robuxPassKey: string?,
	robuxPrice: number?,
	damage: number,
	pellets: number,
	critMultiplier: number,
	splashRadius: number,
	chainCount: number,
	slowFactor: number,
	fireInterval: number,
	range: number,
	handlingScore: number,
	boltColor: Color3,
	style: string,
}

type VipStatBarRow = {
	label: string,
	valueText: string,
	fillNorm: number,
}

type VipCardInfo = {
	index: number,
	categoryGroup: "EXOTIC_CARS" | "MYTHIC_GEAR" | "PASSES_VAULTS",
	categoryHeader: string,
	productKey: string,
	title: string,
	subtitle: string,
	priceRobux: number,
	previewKind: "Vehicle" | "Weapon" | "Vest" | "Diorama",
	previewVehicleId: string?,
	previewWeaponId: string?,
	previewVestId: string?,
	dioramaId: string?,
	isPass: boolean,
	accentColor: Color3,
	benefitBars: { VipStatBarRow }?,
}

local WEAPON_ITEMS: { WeaponCardInfo } = {}
local WEAPON_BY_ID: { [string]: WeaponCardInfo } = {}
do
	local DEFAULT_24_ORDER = {
		"StarterBlaster",
		"DualShockPistols",
		"PulseRifle",
		"ScatterShotgun",
		"BurstMarksmanAR",
		"EMPStunCarbine",
		"CryoBeam",
		"AcidBioRifle",
		"CryoFreezeCannon",
		"HeavyPlasmaCannon",
		"NapalmFlamer",
		"PlasmaDiscThrower",
		"TeslaCaster",
		"LaserMinigun",
		"RocketPodLauncher",
		"ClusterMortarLauncher",
		"QuantumRailgun",
		"ThermalBeamLance",
		"SniperGaussRifle",
		"NovaLauncher",
		"VoidSingularityRifle",
		"SolarAnnihilator",
		"OmegaDisruptor",
		"OrbitalStrikeDesignator",
	}

	local WAVE18_WEAPON_FALLBACKS: { [string]: any } = {
		EMPStunCarbine = {
			Name = "EMP Stun Carbine",
			Category = "ASSAULT",
			SpecialEffect = "EMP Stun",
			TacticalRole = "BEST VS: SHIELDED DRONES & UFOS // Arc disruption stun carbine",
			MeshTemplate = "Weapon_PulseRifle",
			AttachmentStyle = "EMPArcDisruptorCoils",
			AccentColor = Color3.fromRGB(52, 226, 255),
			ReceiverColor = Color3.fromRGB(26, 40, 58),
			BoltColor = Color3.fromRGB(72, 236, 255),
			Cost = 4200,
			CoreCost = 10,
			MilestoneLevel = 10,
			Damage = 135,
			FireInterval = 0.16,
			Range = 190,
			SplashRadius = 7,
			ChainCount = 2,
			CritMultiplier = 1.65,
			Handling = 88,
		},
		AcidBioRifle = {
			Name = "Corrosive Bio-Acid Rifle",
			Category = "SHOTGUN/CRYO",
			SpecialEffect = "Armor Melt",
			TacticalRole = "BEST VS: ARMORED BRUTES // Corrosive xeno-acid shreds plating",
			MeshTemplate = "Weapon_FPSAssaultRifle",
			AttachmentStyle = "CorrosiveBioCanister",
			AccentColor = Color3.fromRGB(142, 255, 54),
			ReceiverColor = Color3.fromRGB(30, 46, 32),
			BoltColor = Color3.fromRGB(156, 255, 64),
			Cost = 9800,
			CoreCost = 22,
			MilestoneLevel = 15,
			Damage = 175,
			FireInterval = 0.20,
			Range = 185,
			SplashRadius = 8,
			CritMultiplier = 1.75,
			Handling = 84,
		},
		PlasmaDiscThrower = {
			Name = "Plasma Disc Thrower",
			Category = "SHOTGUN/CRYO",
			SpecialEffect = "Disc Cleave",
			TacticalRole = "BEST VS: SWARM PACKS // Launches serrated cleaving plasma discs",
			MeshTemplate = "Weapon_PlasmaDiscThrower",
			AttachmentStyle = "SpinningPlasmaDiscRail",
			AccentColor = Color3.fromRGB(64, 248, 232),
			ReceiverColor = Color3.fromRGB(28, 44, 54),
			BoltColor = Color3.fromRGB(80, 255, 240),
			Cost = 42000,
			CoreCost = 75,
			MilestoneLevel = 65,
			Damage = 440,
			FireInterval = 0.42,
			Range = 210,
			SplashRadius = 9,
			CritMultiplier = 1.85,
			Handling = 82,
		},
		ClusterMortarLauncher = {
			Name = "Cluster Mortar Launcher",
			Category = "HEAVY",
			SpecialEffect = "Cluster Salvo",
			TacticalRole = "BEST VS: NEST CLUSTERS // Splits into explosive sub-munitions",
			MeshTemplate = "Weapon_RocketPodLauncher",
			AttachmentStyle = "ClusterSubmunitionDrum",
			AccentColor = Color3.fromRGB(255, 148, 38),
			ReceiverColor = Color3.fromRGB(52, 38, 28),
			BoltColor = Color3.fromRGB(255, 162, 48),
			Cost = 96000,
			CoreCost = 145,
			Damage = 860,
			FireInterval = 0.68,
			Range = 235,
			SplashRadius = 16,
			CritMultiplier = 1.60,
			Handling = 70,
		},
		ThermalBeamLance = {
			Name = "Thermal Beam Lance",
			Category = "HEAVY",
			SpecialEffect = "Thermal Melt",
			TacticalRole = "BEST VS: RAID BOSSES & GOLIATHS // Superheated fusion lance beam",
			MeshTemplate = "Weapon_ThermalBeamLance",
			AttachmentStyle = "ThermalLanceEmitter",
			AccentColor = Color3.fromRGB(255, 86, 36),
			ReceiverColor = Color3.fromRGB(54, 28, 24),
			BoltColor = Color3.fromRGB(255, 108, 44),
			Cost = 148000,
			CoreCost = 210,
			MilestoneLevel = 75,
			Damage = 1280,
			FireInterval = 0.52,
			Range = 285,
			SplashRadius = 6,
			CritMultiplier = 2.25,
			Handling = 78,
		},
		OrbitalStrikeDesignator = {
			Name = "Orbital Strike Designator",
			Category = "APEX MYTHIC",
			SpecialEffect = "Orbital Beam",
			TacticalRole = "BEST VS: MOTHERSHIP & APEX BOSSES // Calls down orbital ion lance",
			MeshTemplate = "Weapon_SniperGaussRifle",
			AttachmentStyle = "OrbitalLaserUplink",
			AccentColor = Color3.fromRGB(115, 232, 255),
			ReceiverColor = Color3.fromRGB(26, 36, 54),
			BoltColor = Color3.fromRGB(135, 242, 255),
			Cost = 420000,
			CoreCost = 420,
			Damage = 2650,
			FireInterval = 0.88,
			Range = 330,
			SplashRadius = 24,
			ChainCount = 2,
			CritMultiplier = 2.20,
			Handling = 86,
		},
	}

	local orderSrc: { string } = {}
	local seenWep: { [string]: boolean } = {}
	if type(GameConfig.WeaponOrder) == "table" and #GameConfig.WeaponOrder > 0 then
		for _, wid in ipairs(GameConfig.WeaponOrder) do
			local s = tostring(wid)
			if s ~= "" and not seenWep[s] then
				seenWep[s] = true
				table.insert(orderSrc, s)
			end
		end
	end
	for _, fbWid in ipairs(DEFAULT_24_ORDER) do
		if not seenWep[fbWid] then
			seenWep[fbWid] = true
			table.insert(orderSrc, fbWid)
		end
	end

	local mapSrc = if type(GameConfig.Weapons) == "table" then GameConfig.Weapons else {}

	for idx, wid in ipairs(orderSrc) do
		local key = tostring(wid)
		local gcEntry = mapSrc[key]
		local fbEntry = WAVE18_WEAPON_FALLBACKS[key] or {}
		local src = if type(gcEntry) == "table" then gcEntry else fbEntry
		local configuredMesh = tostring(src.MeshTemplate or fbEntry.MeshTemplate or "Weapon_FPSAssaultRifle")
		local candidates: { string } = { configuredMesh }
		for _, fbMesh in ipairs({
			"Weapon_PlasmaDiscThrower",
			"Weapon_ThermalBeamLance",
			"Weapon_FPSAssaultRifle",
			"Weapon_FPSPlasmaShotgun",
			"Weapon_PulseRifle",
			"Weapon_HeavyPlasmaCannon",
			"Weapon_RocketPodLauncher",
			"Weapon_SniperGaussRifle",
			"Weapon_TeslaRailgun",
			"Weapon_StarterBlaster",
		}) do
			if not table.find(candidates, fbMesh) then
				table.insert(candidates, fbMesh)
			end
		end

		local boltCol = if typeof(src.BoltColor) == "Color3"
			then src.BoltColor
			elseif typeof(fbEntry.BoltColor) == "Color3" then fbEntry.BoltColor
			else THEME.TacticalCyan
		local accentCol = if typeof(src.AccentColor) == "Color3"
			then src.AccentColor
			elseif typeof(fbEntry.AccentColor) == "Color3" then fbEntry.AccentColor
			else boltCol
		local recvCol = if typeof(src.ReceiverColor) == "Color3"
			then src.ReceiverColor
			elseif typeof(fbEntry.ReceiverColor) == "Color3" then fbEntry.ReceiverColor
			else Color3.fromRGB(32, 40, 54)

		local msLvl = tonumber(src.MilestoneLevel or fbEntry.MilestoneLevel)
		local rawRole = sanitizeAscii(src.TacticalRole or fbEntry.TacticalRole or "BEST VS: ALIEN INVASION WAVES // High-output energy weapon")

		local info: WeaponCardInfo = {
			id = key,
			name = string.upper(sanitizeAscii(src.Name or fbEntry.Name or key)),
			displayName = string.upper(sanitizeAscii(src.Name or src.ShortName or fbEntry.Name or key)),
			category = string.upper(sanitizeAscii(src.Category or fbEntry.Category or "ASSAULT")),
			specialEffect = sanitizeAscii(src.SpecialEffect or fbEntry.SpecialEffect or "Precision"),
			tacticalRole = rawRole,
			attachmentStyle = tostring(src.AttachmentStyle or fbEntry.AttachmentStyle or "TacticalLaserSidearm"),
			accentColor = accentCol,
			receiverColor = recvCol,
			level = math.clamp(math.floor(tonumber(src.Level) or idx), 1, 24),
			requiredLevel = math.max(1, math.floor(tonumber(src.RequiredLevel) or 1)),
			milestoneLevel = if msLvl and msLvl > 0 then math.floor(msLvl) else nil,
			meshTemplate = configuredMesh,
			preferredMeshCandidates = candidates,
			cost = math.max(0, math.floor(tonumber(src.Cost or src.Price or fbEntry.Cost) or 0)),
			coreCost = math.max(0, math.floor(tonumber(src.CoreCost or fbEntry.CoreCost) or 0)),
			robuxPassKey = if type(src.RobuxPassKey) == "string" and src.RobuxPassKey ~= "" then src.RobuxPassKey else nil,
			robuxPrice = tonumber(src.RobuxPrice),
			damage = math.max(1, tonumber(src.Damage or fbEntry.Damage) or 28),
			pellets = math.max(1, math.floor(tonumber(src.Pellets or fbEntry.Pellets) or 1)),
			critMultiplier = math.max(1.2, tonumber(src.CritMultiplier or fbEntry.CritMultiplier) or 1.25),
			splashRadius = tonumber(src.SplashRadius or fbEntry.SplashRadius) or 0,
			chainCount = math.floor(tonumber(src.ChainCount or fbEntry.ChainCount) or 0),
			slowFactor = tonumber(src.SlowFactor or fbEntry.SlowFactor) or 0,
			fireInterval = math.max(0.04, tonumber(src.FireInterval or fbEntry.FireInterval) or 0.24),
			range = math.max(60, tonumber(src.Range or fbEntry.Range) or 135),
			handlingScore = math.clamp(math.floor(tonumber(src.Handling or fbEntry.Handling) or 80), 50, 99),
			boltColor = boltCol,
			style = string.upper(sanitizeAscii(src.Style or "BOLT")),
		}
		table.insert(WEAPON_ITEMS, info)
		WEAPON_BY_ID[info.id] = info
	end
end

-- Categorized VIP / Robux Store Items (6 VIP Exotic Vehicles + Apex War-Rig + 3 Mythic Guns + 3 Passes + 2 Vaults = 15!)
local VIP_ITEMS: { VipCardInfo } = {
	-- Category 1: 6 Exclusive VIP Combat Vehicles
	{
		index = 1,
		categoryGroup = "EXOTIC_CARS",
		categoryHeader = "CATEGORY 1: EXCLUSIVE VIP COMBAT VEHICLES (6)",
		productKey = "ExoticCyberHover",
		title = "CYBER HOVER-INTERCEPTOR",
		subtitle = "Tier 5 Mag-Lev Hover Car  |  104 MPH & +25% Roof Turret Rate",
		priceRobux = 249,
		previewKind = "Vehicle",
		previewVehicleId = "CyberHover",
		isPass = true,
		accentColor = Color3.fromRGB(45, 232, 255),
	},
	{
		index = 2,
		categoryGroup = "EXOTIC_CARS",
		categoryHeader = "CATEGORY 1: EXCLUSIVE VIP COMBAT VEHICLES (6)",
		productKey = "ExoticPhantomBuggy",
		title = "PHANTOM STEALTH STRIKER",
		subtitle = "Tier 5 Carbon Stealth Raid Striker  |  110 MPH & +30% Crit",
		priceRobux = 349,
		previewKind = "Vehicle",
		previewVehicleId = "PhantomBuggy",
		isPass = true,
		accentColor = Color3.fromRGB(168, 72, 255),
	},
	{
		index = 3,
		categoryGroup = "EXOTIC_CARS",
		categoryHeader = "CATEGORY 1: EXCLUSIVE VIP COMBAT VEHICLES (6)",
		productKey = "ExoticGoldenDozer",
		title = "SOVEREIGN 24K SIEGE DOZER",
		subtitle = "Tier 6 24K Gold Siege Crawler  |  980 HP & 1.5X Ram Loot",
		priceRobux = 499,
		previewKind = "Vehicle",
		previewVehicleId = "GoldenDozer",
		isPass = true,
		accentColor = THEME.ExoticGold,
	},
	{
		index = 4,
		categoryGroup = "EXOTIC_CARS",
		categoryHeader = "CATEGORY 1: EXCLUSIVE VIP COMBAT VEHICLES (6)",
		productKey = "NebulaHypercar",
		title = "NEBULA MACH-X HYPERCAR",
		subtitle = "Tier 6 Plasma Warp Hypercar  |  118 MPH & +35% Turret Rate",
		priceRobux = 599,
		previewKind = "Vehicle",
		previewVehicleId = "NebulaHypercar",
		isPass = true,
		accentColor = Color3.fromRGB(92, 224, 255),
	},
	{
		index = 5,
		categoryGroup = "EXOTIC_CARS",
		categoryHeader = "CATEGORY 1: EXCLUSIVE VIP COMBAT VEHICLES (6)",
		productKey = "ExoticAlienMechAPC",
		title = "XENO-TECH DREADNOUGHT APC",
		subtitle = "Tier 6 Mothership 8x8 Plasma APC  |  1,250 HP & +40% Turret DMG",
		priceRobux = 799,
		previewKind = "Vehicle",
		previewVehicleId = "AlienMechAPC",
		isPass = true,
		accentColor = Color3.fromRGB(72, 255, 196),
	},
	{
		index = 6,
		categoryGroup = "EXOTIC_CARS",
		categoryHeader = "CATEGORY 1: EXCLUSIVE VIP COMBAT VEHICLES (6)",
		productKey = "OverlordCrawler",
		title = "OVERLORD SIEGE CRAWLER",
		subtitle = "Tier 6 Hex-Track Siege Crawler  |  1,500 HP & 1.6X Smash Loot",
		priceRobux = 899,
		previewKind = "Vehicle",
		previewVehicleId = "OverlordCrawler",
		isPass = true,
		accentColor = Color3.fromRGB(196, 88, 255),
	},

	-- Category 2: Apex War-Rig Armor & Mythic 3D Weapons
	{
		index = 7,
		categoryGroup = "MYTHIC_GEAR",
		categoryHeader = "CATEGORY 2: APEX EXO-ARMOR & MYTHIC 3D WEAPONS (4)",
		productKey = "ApexCommanderExo",
		title = "APEX COMMANDER WAR-RIG",
		subtitle = "Tier 10 Sovereign Exo-Reactor Vest  |  +320 Shield & -54% DMG",
		priceRobux = 449,
		previewKind = "Vest",
		previewVestId = "ApexCommanderExo",
		isPass = true,
		accentColor = THEME.ExoticGold,
	},
	{
		index = 8,
		categoryGroup = "MYTHIC_GEAR",
		categoryHeader = "CATEGORY 2: APEX EXO-ARMOR & MYTHIC 3D WEAPONS (4)",
		productKey = "VoidSingularityPass",
		title = "VOID SINGULARITY RIFLE PASS",
		subtitle = "Xeno Singularity Rifle  |  1,650 DMG, 16m Implosion & 50% Slow",
		priceRobux = 199,
		previewKind = "Weapon",
		previewWeaponId = "VoidSingularityRifle",
		isPass = true,
		accentColor = THEME.MythicViolet,
	},
	{
		index = 9,
		categoryGroup = "MYTHIC_GEAR",
		categoryHeader = "CATEGORY 2: APEX EXO-ARMOR & MYTHIC 3D WEAPONS (4)",
		productKey = "SolarAnnihilatorPass",
		title = "SOLAR ANNIHILATOR PASS",
		subtitle = "24K Gold Fusion Cannon  |  2,050 DMG & 20m Solar Burn Flare",
		priceRobux = 299,
		previewKind = "Weapon",
		previewWeaponId = "SolarAnnihilator",
		isPass = true,
		accentColor = THEME.ExoticGold,
	},
	{
		index = 10,
		categoryGroup = "MYTHIC_GEAR",
		categoryHeader = "CATEGORY 2: APEX EXO-ARMOR & MYTHIC 3D WEAPONS (4)",
		productKey = "OmegaDisruptorPass",
		title = "OMEGA DISRUPTOR APEX PASS",
		subtitle = "Crowned Apex Disruptor  |  2,450 DMG & 4-Target Chain",
		priceRobux = 399,
		previewKind = "Weapon",
		previewWeaponId = "OmegaDisruptor",
		isPass = true,
		accentColor = Color3.fromRGB(95, 255, 240),
	},

	-- Category 3: Permanent Commander Game Passes
	{
		index = 11,
		categoryGroup = "PASSES_VAULTS",
		categoryHeader = "CATEGORY 3: PERMANENT COMMANDER GAME PASSES (3)",
		productKey = "DoubleCash",
		title = "2X EXTRACTOR MULTIPLIER",
		subtitle = "Permanent 2.0X Cash & 2.0X Alien Cores From All Waves & Missions",
		priceRobux = 149,
		previewKind = "Diorama",
		dioramaId = "DoubleExtractorReactor",
		isPass = true,
		accentColor = THEME.CoreTeal,
		benefitBars = {
			{ label = "CASH MULTIPLIER", valueText = "2.0X PERMANENT", fillNorm = 1.00 },
			{ label = "ALIEN CORE YIELD", valueText = "2.0X PERMANENT", fillNorm = 1.00 },
			{ label = "MISSION PAYOUT", valueText = "2.0X WAVE CASH", fillNorm = 1.00 },
			{ label = "DURATION", valueText = "FOREVER", fillNorm = 1.00 },
		},
	},
	{
		index = 12,
		categoryGroup = "PASSES_VAULTS",
		categoryHeader = "CATEGORY 3: PERMANENT COMMANDER GAME PASSES (3)",
		productKey = "TurretOverdrive",
		title = "AUTO-TURRET OVERDRIVE PASS",
		subtitle = "Auto-Unlocks Roof Turret  |  +50% Fire Rate & +35% Range on 24 Cars",
		priceRobux = 179,
		previewKind = "Diorama",
		dioramaId = "AutoTurretGimbal",
		isPass = true,
		accentColor = THEME.TacticalCyan,
		benefitBars = {
			{ label = "ROOF TURRET", valueText = "AUTO-UNLOCKED", fillNorm = 1.00 },
			{ label = "TURRET FIRE RATE", valueText = "+50% OVERDRIVE", fillNorm = 0.92 },
			{ label = "TARGET RANGE", valueText = "+35% LOCK RANGE", fillNorm = 0.88 },
			{ label = "FLEET SUPPORT", valueText = "ALL 24 VEHICLES", fillNorm = 1.00 },
		},
	},
	{
		index = 13,
		categoryGroup = "PASSES_VAULTS",
		categoryHeader = "CATEGORY 3: PERMANENT COMMANDER GAME PASSES (3)",
		productKey = "VIPBundle",
		title = "VIP COMMANDER STARTER BUNDLE",
		subtitle = "+30% XP Speed, +100 Max Exo-Shield, +$35K & +80 Cores + Gold VIP Tag",
		priceRobux = 299,
		previewKind = "Diorama",
		dioramaId = "VIPCommanderArmoryCrate",
		isPass = true,
		accentColor = THEME.ExoticGold,
		benefitBars = {
			{ label = "XP & RANK SPEED", valueText = "+30% PERMANENT", fillNorm = 0.86 },
			{ label = "MAX EXO-SHIELD", valueText = "+100 SHIELD HP", fillNorm = 0.92 },
			{ label = "INSTANT GRANT", valueText = "+$35K & +80 CORES", fillNorm = 0.96 },
			{ label = "COMMANDER TAG", valueText = "GOLD VIP FLAIR", fillNorm = 1.00 },
		},
	},

	-- Category 4: Instant Supply Vaults
	{
		index = 14,
		categoryGroup = "PASSES_VAULTS",
		categoryHeader = "CATEGORY 4: INSTANT SUPPLY VAULTS (2)",
		productKey = "TacticalSupplyCache",
		title = "TACTICAL SUPPLY CACHE",
		subtitle = "+$25,000 Instant Cash, +75 Alien Cores & Full Shield/Armor Refill",
		priceRobux = 99,
		previewKind = "Diorama",
		dioramaId = "TacticalSupplyCacheCrate",
		isPass = false,
		accentColor = THEME.CoreTeal,
		benefitBars = {
			{ label = "INSTANT CASH", valueText = "+$25,000", fillNorm = 0.65 },
			{ label = "ALIEN CORES", valueText = "+75 CORES", fillNorm = 0.72 },
			{ label = "COMBAT REFILL", valueText = "FULL SHIELD & HP", fillNorm = 1.00 },
			{ label = "VAULT TYPE", valueText = "REPEATABLE BOOST", fillNorm = 1.00 },
		},
	},
	{
		index = 15,
		categoryGroup = "PASSES_VAULTS",
		categoryHeader = "CATEGORY 4: INSTANT SUPPLY VAULTS (2)",
		productKey = "WarlordMegaVault",
		title = "WARLORD MEGA-VAULT",
		subtitle = "+$200,000 Instant Cash, +400 Alien Cores & +2 Commander Ranks",
		priceRobux = 399,
		previewKind = "Diorama",
		dioramaId = "WarlordMegaVaultSafe",
		isPass = false,
		accentColor = THEME.ExoticGold,
		benefitBars = {
			{ label = "INSTANT CASH", valueText = "+$200,000", fillNorm = 1.00 },
			{ label = "ALIEN CORES", valueText = "+400 CORES", fillNorm = 1.00 },
			{ label = "RANK BOOST", valueText = "+2 RANKS INSTANT", fillNorm = 1.00 },
			{ label = "VAULT TIER", valueText = "BEST VALUE VAULT", fillNorm = 1.00 },
		},
	},
}

--------------------------------------------------------------------------------
-- Live State & Ownership / Filter Resolvers
--------------------------------------------------------------------------------
local unlockedVehicles: { [string]: boolean } = { Compact = true }
local equippedVehicleId: string = normalizeVehicleId(player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle"))
local focusedVehicle: VehicleCardInfo = VEHICLE_BY_ID[equippedVehicleId] or VEHICLE_CLASSES[1]

local unlockedWeapons: { [string]: boolean } = { StarterBlaster = true }
local equippedWeaponId: string = tostring(player:GetAttribute("EquippedWeapon") or GameConfig.StarterWeapon or "StarterBlaster")
if not WEAPON_BY_ID[equippedWeaponId] then
	equippedWeaponId = "StarterBlaster"
end
local focusedWeapon: WeaponCardInfo = WEAPON_BY_ID[equippedWeaponId] or WEAPON_ITEMS[1]

local unlockedVests: { [string]: boolean } = { StarterTacShirt = true }
local equippedVestId: string = tostring(player:GetAttribute("EquippedArmorVest") or "StarterTacShirt")
if not ARMOR_VEST_BY_ID[equippedVestId] then
	equippedVestId = "StarterTacShirt"
end
local focusedVest: ArmorVestCardInfo = ARMOR_VEST_BY_ID[equippedVestId] or ARMOR_VEST_ITEMS[1]

local focusedVipItem: VipCardInfo = VIP_ITEMS[1]
local ownedVipPasses: { [string]: boolean } = {}

local activeTab: TabId = "Weapons"
local activeWeaponFilter: WeaponFilterId = "ALL"
local activeVestFilter: VestFilterId = "ALL"
local activeUpgradeFilter: UpgradeFilterId = "ALL"
local activeVehicleFilter: VehicleFilterId = "ALL"
local activeVipFilter: VipFilterId = "ALL"
local previewTrackHighlight: string? = "WeaponOverclock"

type SelectedCustomItem = {
	Category: string,
	Value: any,
	Name: string,
	Price: number,
	IsUnlocked: boolean,
	IsEquipped: boolean,
}

local previewPaintIdx: number? = nil
local previewFinishId: string? = nil
local previewRimIdx: number? = nil
local previewGlowIdx: number? = nil
local pendingCustomPurchase: { Category: string, Value: any, Name: string, Price: number }? = nil
local lastSelectedCustomItem: SelectedCustomItem? = nil
local previewTiltPopTimer = 0.0

local function getPlayerCash(): number
	local c = player:GetAttribute("Cash")
	if typeof(c) == "number" then
		return math.max(0, math.floor(c))
	end
	local ls = player:FindFirstChild("leaderstats")
	local val = ls and ls:FindFirstChild("Cash")
	if val and val:IsA("ValueBase") then
		return math.max(0, math.floor(tonumber((val :: any).Value) or 0))
	end
	return 0
end

local function getPlayerCores(): number
	local c = player:GetAttribute("AlienCores")
	if typeof(c) == "number" then
		return math.max(0, math.floor(c))
	end
	local ls = player:FindFirstChild("leaderstats")
	local val = ls and (ls:FindFirstChild("AlienCores") or ls:FindFirstChild("Cores"))
	if val and val:IsA("ValueBase") then
		return math.max(0, math.floor(tonumber((val :: any).Value) or 0))
	end
	return 0
end

local function getPlayerLevel(): number
	local lvl = tonumber(player:GetAttribute("Level") or player:GetAttribute("CommanderLevel"))
	return math.max(1, math.floor(lvl or 1))
end

local function getCurrentWaveNumber(): number
	local w = tonumber(player:GetAttribute("MissionNumber") or Workspace:GetAttribute("ActiveAlienWave"))
	return math.clamp(math.floor(w or 1), 1, 10)
end

local function getUpgradeLevel(trackId: string): number
	local attr = player:GetAttribute("Upgrade_" .. trackId) or player:GetAttribute(trackId .. "Level")
	if trackId == "BountyMagnet" and attr == nil then
		attr = player:GetAttribute("Upgrade_Magnet")
			or player:GetAttribute("MagnetLevel")
			or player:GetAttribute("Upgrade_CashMagnet")
			or player:GetAttribute("CashMagnetLevel")
	end
	return math.clamp(math.floor(tonumber(attr) or 1), 1, MAX_UPGRADE_LEVEL)
end

local function getUpgradeNextCost(trackId: string, lvl: number): number?
	if lvl >= MAX_UPGRADE_LEVEL then
		return nil
	end
	if type(GameConfig.Upgrades) == "table" then
		local t = GameConfig.Upgrades[trackId]
		if type(t) == "table" then
			local costTbl = t.Costs or t.LevelCosts
			if type(costTbl) == "table" and tonumber(costTbl[lvl]) then
				return math.floor(tonumber(costTbl[lvl]) :: number)
			end
		end
	end
	if type(GameConfig.GetUpgradeNextCost) == "function" then
		local ok, c = pcall(GameConfig.GetUpgradeNextCost, lvl)
		if ok and type(c) == "number" then
			return math.floor(c)
		end
	end
	return UPGRADE_STEP_COSTS[lvl] or 1620000
end

local function getUpgradeNextCoreCost(trackId: string, lvl: number): number
	if lvl >= MAX_UPGRADE_LEVEL then
		return 0
	end
	if type(GameConfig.Upgrades) == "table" then
		local t = GameConfig.Upgrades[trackId]
		if type(t) == "table" then
			local coreTbl = t.CoreCosts or t.LevelCoreCosts
			if type(coreTbl) == "table" and tonumber(coreTbl[lvl]) then
				return math.max(0, math.floor(tonumber(coreTbl[lvl]) :: number))
			end
			if tonumber(t.CoreCost) then
				return math.max(0, math.floor(tonumber(t.CoreCost) :: number))
			end
		end
	end
	if type(GameConfig.GetUpgradeNextCoreCost) == "function" then
		local ok, c = pcall(GameConfig.GetUpgradeNextCoreCost, trackId, lvl)
		if ok and type(c) == "number" then
			return math.max(0, math.floor(c))
		end
		local ok2, c2 = pcall(GameConfig.GetUpgradeNextCoreCost, lvl)
		if ok2 and type(c2) == "number" then
			return math.max(0, math.floor(c2))
		end
	end
	if type(GameConfig.GetUpgradeCoreCost) == "function" then
		local ok, c = pcall(GameConfig.GetUpgradeCoreCost, trackId, lvl)
		if ok and type(c) == "number" then
			return math.max(0, math.floor(c))
		end
		local ok2, c2 = pcall(GameConfig.GetUpgradeCoreCost, lvl)
		if ok2 and type(c2) == "number" then
			return math.max(0, math.floor(c2))
		end
	end
	return 0
end

local function computeRecommendedUpgradeTrackId(): string?
	local cash = getPlayerCash()
	local cores = getPlayerCores()
	local wave = getCurrentWaveNumber()
	local bestAffordableId: string? = nil
	local bestAffordableScore = -math.huge
	local cheapestNextId: string? = nil
	local cheapestNextCost = math.huge

	for _, trk in ipairs(UPGRADE_TRACKS) do
		local lvl = getUpgradeLevel(trk.id)
		local cost = getUpgradeNextCost(trk.id, lvl)
		local coreCost = getUpgradeNextCoreCost(trk.id, lvl)
		if cost and lvl < MAX_UPGRADE_LEVEL then
			if cost < cheapestNextCost then
				cheapestNextCost = cost
				cheapestNextId = trk.id
			end
			if cash >= cost and cores >= coreCost then
				local score = trk.basePriority - (lvl * 4.2)
				if wave <= 3 and (trk.id == "WeaponOverclock" or trk.id == "ExoShield" or trk.id == "CoreExtractor" or trk.id == "VestPlating") then
					score += 18
				elseif wave >= 4 and (trk.id == "RoofTurretCore" or trk.id == "WeakpointOptics" or trk.id == "Plow" or trk.id == "Armor") then
					score += 14
				end
				if trk.id == "Plow" and (lvl == 5 or lvl == 17) then
					score += 32
				end
				if score > bestAffordableScore then
					bestAffordableScore = score
					bestAffordableId = trk.id
				end
			end
		end
	end
	return bestAffordableId or cheapestNextId
end

local function decodeJsonSet(rawAttr: any): { [string]: boolean }
	local set: { [string]: boolean } = {}
	if type(rawAttr) == "string" and rawAttr ~= "" then
		local ok, decoded = pcall(HttpService.JSONDecode, HttpService, rawAttr)
		if ok and type(decoded) == "table" then
			for k, v in pairs(decoded) do
				if type(k) == "number" and (type(v) == "string" or type(v) == "number") then
					set[tostring(v)] = true
				elseif (type(k) == "string" or type(k) == "number") and v == true then
					set[tostring(k)] = true
				end
			end
		end
	end
	return set
end

local function isArmorVestUnlocked(vestId: string): boolean
	if vestId == "StarterTacShirt" or unlockedVests[vestId] or vestId == equippedVestId then
		unlockedVests[vestId] = true
		return true
	end
	if player:GetAttribute("OwnedArmorVest_" .. vestId) == true or player:GetAttribute("UnlockedArmorVest_" .. vestId) == true then
		unlockedVests[vestId] = true
		return true
	end
	local vestInfo = ARMOR_VEST_BY_ID[vestId]
	if vestInfo and vestInfo.gamePassKey then
		local pk = vestInfo.gamePassKey
		if ownedVipPasses[pk] == true or player:GetAttribute("Pass_" .. pk) == true or player:GetAttribute(pk) == true then
			unlockedVests[vestId] = true
			return true
		end
	end
	for _, attrKey in ipairs({ "OwnedArmorVestsCSV", "OwnedArmorVestsJson", "OwnedArmorVests", "UnlockedArmorVests" }) do
		local raw = player:GetAttribute(attrKey)
		local set = decodeJsonSet(raw)
		if set[vestId] == true then
			unlockedVests[vestId] = true
			return true
		end
		if type(raw) == "string" and raw ~= "" then
			for token in string.gmatch(raw, "[%w_]+") do
				if token == vestId then
					unlockedVests[vestId] = true
					return true
				end
			end
		end
	end
	return false
end

local function computeRecommendedArmorVestId(): string?
	local cash = getPlayerCash()
	local cores = getPlayerCores()
	local eqVest = ARMOR_VEST_BY_ID[equippedVestId] or ARMOR_VEST_ITEMS[1]
	local curTier = if eqVest then eqVest.tier else 1
	local bestId: string? = nil
	local bestTier = curTier

	for _, v in ipairs(ARMOR_VEST_ITEMS) do
		if v.tier > bestTier and not isArmorVestUnlocked(v.id) then
			local hasBuyCost = (v.cost > 0 or v.coreCost > 0)
			if hasBuyCost and cash >= v.cost and cores >= v.coreCost then
				bestTier = v.tier
				bestId = v.id
			end
		end
	end
	return bestId
end

local function isVehicleUnlocked(vid: string): boolean
	if vid == "Compact" or unlockedVehicles[vid] or player:GetAttribute("Unlocked_" .. vid) == true or player:GetAttribute("Owned_" .. vid) == true then
		unlockedVehicles[vid] = true
		return true
	end
	local vInfo = VEHICLE_BY_ID[vid]
	if vInfo and vInfo.productKey ~= "" then
		if ownedVipPasses[vInfo.productKey] == true
			or player:GetAttribute("Pass_" .. vInfo.productKey) == true
			or player:GetAttribute(vInfo.productKey) == true
		then
			unlockedVehicles[vid] = true
			return true
		end
	end
	if vid == "Bulldozer" and (player:GetAttribute("GoldenBulldozerUnlocked") == true or player:GetAttribute("Pass_GoldenBulldozerPass") == true) then
		return true
	end
	local set = decodeJsonSet(player:GetAttribute("UnlockedVehicles"))
	for k in pairs(set) do
		if normalizeVehicleId(k) == vid then
			if k == "sports" and player:GetAttribute("Unlocked_Sports") ~= true then
				continue
			end
			unlockedVehicles[vid] = true
			return true
		end
	end
	return false
end

local function isGadgetUnlocked(gadgetId: string): boolean
	if player:GetAttribute("UnlockedGadget_" .. gadgetId) == true then
		return true
	end
	local setJ = decodeJsonSet(player:GetAttribute("UnlockedGadgetsJson"))
	local setB = decodeJsonSet(player:GetAttribute("UnlockedGadgets"))
	return setJ[gadgetId] == true or setB[gadgetId] == true
end

local function getEquippedActiveGadget(): string
	return tostring(player:GetAttribute("EquippedActiveGadget") or player:GetAttribute("ActiveGadget") or "")
end

local function getEquippedPassiveGadget(): string
	return tostring(player:GetAttribute("EquippedPassiveGadget") or player:GetAttribute("EquippedPassiveMod") or player:GetAttribute("PassiveGadget") or "")
end

local function getEquippedPaintIdx(): number
	local raw = tonumber(player:GetAttribute("VehiclePaintIndex") or player:GetAttribute("SelectedPaint")) or 1
	return math.clamp(math.floor(if raw <= 0 then 1 else raw), 1, #PAINT_OPTIONS)
end

local function getEquippedFinishId(): string
	local raw = tostring(player:GetAttribute("VehicleFinish") or "Metallic")
	for _, f in ipairs(FINISH_OPTIONS) do
		if string.lower(f.Id) == string.lower(raw) then
			return f.Id
		end
	end
	return "Metallic"
end

local function getEquippedRimIdx(): number
	return math.clamp(math.floor(tonumber(player:GetAttribute("VehicleRimIndex")) or 1), 1, #RIM_OPTIONS)
end

local function getEquippedGlowIdx(): number
	return math.clamp(math.floor(tonumber(player:GetAttribute("VehicleUnderglowIndex")) or 0), 0, #UNDERGLOW_OPTIONS - 1)
end

local function isPaintUnlocked(idx: number): boolean
	local opt = PAINT_OPTIONS[idx]
	if not opt or opt.Price <= 0 or player:GetAttribute("UnlockedPaint_" .. tostring(idx)) == true then
		return true
	end
	if idx == GOLD_PAINT_INDEX and (player:GetAttribute("GoldenBulldozerUnlocked") == true or player:GetAttribute("Pass_GoldenBulldozerPass") == true) then
		return true
	end
	local setJ = decodeJsonSet(player:GetAttribute("UnlockedPaintsJson"))
	local setB = decodeJsonSet(player:GetAttribute("UnlockedPaints"))
	return setJ[tostring(idx)] == true or setB[tostring(idx)] == true
end

local function isFinishUnlocked(finishId: string): boolean
	if player:GetAttribute("UnlockedFinish_" .. finishId) == true then
		return true
	end
	if finishId == "Gloss" and (Workspace:GetAttribute("LiberatedChapter_1") == true or player:GetAttribute("LiberatedChapter_1") == true) then
		return true
	end
	for _, f in ipairs(FINISH_OPTIONS) do
		if f.Id == finishId and f.Price <= 0 then
			return true
		end
	end
	local setJ = decodeJsonSet(player:GetAttribute("UnlockedFinishesJson"))
	local setB = decodeJsonSet(player:GetAttribute("UnlockedFinishes"))
	return setJ[finishId] == true or setB[finishId] == true
end

local function isRimUnlocked(idx: number): boolean
	local opt = RIM_OPTIONS[idx]
	if not opt or opt.Price <= 0 or player:GetAttribute("UnlockedRim_" .. tostring(idx)) == true then
		return true
	end
	local setJ = decodeJsonSet(player:GetAttribute("UnlockedRimsJson"))
	local setB = decodeJsonSet(player:GetAttribute("UnlockedRims"))
	return setJ[tostring(idx)] == true or setB[tostring(idx)] == true
end

local function isGlowUnlocked(idx: number): boolean
	local opt = UNDERGLOW_OPTIONS[idx + 1]
	if not opt or opt.Price <= 0 or player:GetAttribute("UnlockedUnderglow_" .. tostring(idx)) == true then
		return true
	end
	local setJ = decodeJsonSet(player:GetAttribute("UnlockedUnderglowsJson"))
	local setB = decodeJsonSet(player:GetAttribute("UnlockedUnderglows"))
	return setJ[tostring(idx)] == true or setB[tostring(idx)] == true
end

local function isWeaponUnlocked(wid: string): boolean
	if wid == "StarterBlaster" or unlockedWeapons[wid] or wid == equippedWeaponId then
		return true
	end
	if player:GetAttribute("UnlockedWeapon_" .. wid) == true or player:GetAttribute("Unlocked_" .. wid) == true then
		unlockedWeapons[wid] = true
		return true
	end
	if wid == "VoidSingularityRifle" and (ownedVipPasses["VoidSingularityPass"] == true or player:GetAttribute("Pass_VoidSingularityPass") == true or player:GetAttribute("VoidSingularityPass") == true) then
		unlockedWeapons[wid] = true
		return true
	end
	if wid == "SolarAnnihilator" and (ownedVipPasses["SolarAnnihilatorPass"] == true or player:GetAttribute("Pass_SolarAnnihilatorPass") == true or player:GetAttribute("SolarAnnihilatorPass") == true) then
		unlockedWeapons[wid] = true
		return true
	end
	if wid == "OmegaDisruptor" and (
		ownedVipPasses["OmegaDisruptorPass"] == true
		or ownedVipPasses["VIPOmegaDisruptor"] == true
		or player:GetAttribute("Pass_OmegaDisruptorPass") == true
		or player:GetAttribute("OmegaDisruptorPass") == true
		or player:GetAttribute("Pass_VIPOmegaDisruptor") == true
		or player:GetAttribute("VIPOmegaDisruptor") == true
	) then
		unlockedWeapons[wid] = true
		return true
	end
	for _, attrKey in ipairs({ "OwnedWeaponsCSV", "UnlockedWeaponsJson", "UnlockedWeapons", "OwnedWeapons" }) do
		local raw = player:GetAttribute(attrKey)
		local set = decodeJsonSet(raw)
		if set[wid] == true then
			unlockedWeapons[wid] = true
			return true
		end
		if type(raw) == "string" and raw ~= "" then
			for token in string.gmatch(raw, "[%w_]+") do
				if token == wid then
					unlockedWeapons[wid] = true
					return true
				end
			end
		end
	end
	return false
end

local function isVipItemOwned(item: VipCardInfo): boolean
	if not item.isPass then
		return false
	end
	if ownedVipPasses[item.productKey] == true
		or player:GetAttribute("Pass_" .. item.productKey) == true
		or player:GetAttribute(item.productKey) == true
	then
		return true
	end
	if item.productKey == "DoubleCash" and (
		ownedVipPasses["DoubleCoresPass"] == true
		or player:GetAttribute("Pass_DoubleCoresPass") == true
		or player:GetAttribute("DoubleCoresPass") == true
	) then
		return true
	end
	if item.productKey == "OmegaDisruptorPass" and (
		ownedVipPasses["VIPOmegaDisruptor"] == true
		or player:GetAttribute("Pass_VIPOmegaDisruptor") == true
		or player:GetAttribute("VIPOmegaDisruptor") == true
	) then
		return true
	end
	if item.previewVehicleId and isVehicleUnlocked(item.previewVehicleId) then
		return true
	end
	if item.previewWeaponId and isWeaponUnlocked(item.previewWeaponId) then
		return true
	end
	if item.previewVestId and isArmorVestUnlocked(item.previewVestId) then
		return true
	end
	return false
end

local function matchesWeaponFilter(w: WeaponCardInfo, filterId: WeaponFilterId): boolean
	if filterId == "ALL" then
		return true
	elseif filterId == "MY_GEAR" then
		return isWeaponUnlocked(w.id)
	elseif filterId == "CAN_BUY" then
		local hasBuyCost = (w.cost > 0 or w.coreCost > 0)
		return (not isWeaponUnlocked(w.id)) and hasBuyCost and (getPlayerCash() >= w.cost) and (getPlayerCores() >= w.coreCost)
	end
	return true
end

local function matchesVestFilter(v: ArmorVestCardInfo, filterId: VestFilterId): boolean
	if filterId == "ALL" then
		return true
	elseif filterId == "MY_GEAR" then
		return isArmorVestUnlocked(v.id)
	elseif filterId == "CAN_BUY" then
		local hasBuyCost = (v.cost > 0 or v.coreCost > 0)
		return (not isArmorVestUnlocked(v.id)) and hasBuyCost and (getPlayerCash() >= v.cost) and (getPlayerCores() >= v.coreCost)
	end
	return true
end

local function matchesVehicleFilter(v: VehicleCardInfo, filterId: VehicleFilterId): boolean
	if filterId == "ALL" then
		return true
	elseif filterId == "MY_GEAR" then
		return isVehicleUnlocked(v.id) or (not v.isSpecialOrVip and v.price <= 0)
	elseif filterId == "CAN_BUY" then
		local hasCost = (v.price > 0 or v.coreCost > 0)
		return (not isVehicleUnlocked(v.id)) and hasCost and (getPlayerCash() >= v.price) and (getPlayerCores() >= v.coreCost)
	end
	return true
end

local function isPlayerInLobby(): boolean
	if player:GetAttribute("InCommandLobby") == true or player:GetAttribute("InLobby") == true or player:GetAttribute("IsInLobby") == true then
		return true
	end
	if player:GetAttribute("InsideSafeShelter") == true or player:GetAttribute("InSafeShelter") == true then
		return true
	end
	return false
end

local lockedBoothScope: TabId? = nil
local BoothScopeUI = {
	tabBar = nil :: Frame?,
	banner = nil :: Frame?,
	refreshChrome = nil :: (() -> ())?,
}

local BOOTH_SCOPE_SPECS: { [string]: { accent: Color3, badgeBg: Color3, headerTitle: string, bannerText: string } } = {
	Weapons = {
		accent = Color3.fromRGB(34, 211, 238), -- Cyan #22D3EE
		badgeBg = Color3.fromRGB(10, 44, 56),
		headerTitle = "WEAPONS ARMORY",
		bannerText = "HANDHELD WEAPONS BOOTH  //  UNLOCK & EQUIP FIREARMS",
	},
	Vests = {
		accent = Color3.fromRGB(16, 185, 129), -- Emerald #10B981
		badgeBg = Color3.fromRGB(10, 46, 36),
		headerTitle = "BODY ARMOR BOOTH",
		bannerText = "TACTICAL ARMOR VESTS  //  BOOST MAX SHIELD & DEFENSE",
	},
	Upgrades = {
		accent = Color3.fromRGB(245, 158, 11), -- Amber #F59E0B
		badgeBg = Color3.fromRGB(48, 32, 10),
		headerTitle = "TECH UPGRADES LAB",
		bannerText = "ENGINEERING UPGRADES  //  BOOST POWER, TURRETS & ENGINES",
	},
	Vehicles = {
		accent = Color3.fromRGB(239, 68, 68), -- Crimson #EF4444
		badgeBg = Color3.fromRGB(52, 18, 22),
		headerTitle = "VEHICLE SHOWROOM",
		bannerText = "VEHICLE DEALERSHIP  //  UNLOCK CARS, TRUCKS & CUSTOM PAINT",
	},
	VIP = {
		accent = Color3.fromRGB(251, 191, 36), -- Royal Gold #FBBF24
		badgeBg = Color3.fromRGB(50, 38, 12),
		headerTitle = "VIP & EXOTICS STORE",
		bannerText = "SPECIAL EXOTICS & PASSES  //  ROBUX MECHS, VIP & BOOSTS",
	},
}

local function parseRequestedShopTarget(rawTab: any): (TabId?, boolean)
	if type(rawTab) ~= "string" or rawTab == "" then
		return nil, false
	end
	local trimmed = string.gsub(rawTab, "^%s*(.-)%s*$", "%1")
	local lowerRaw = string.lower(trimmed)
	local hasBoothPrefix = (string.sub(lowerRaw, 1, 6) == "booth_")
		or (string.sub(lowerRaw, 1, 6) == "booth-")
		or (string.sub(lowerRaw, 1, 13) == "skyshopbooth_")
		or (string.sub(lowerRaw, 1, 13) == "skyshopbooth-")

	local key = string.lower((string.gsub(trimmed, "[%s_%-]+", "")))
	local isBoothKey = hasBoothPrefix
		or (string.sub(key, 1, 12) == "skyshopbooth")
		or (string.sub(key, 1, 5) == "booth")
		or (string.sub(key, -5) == "booth")

	local cleanKey = key
	if string.sub(cleanKey, 1, 12) == "skyshopbooth" and #cleanKey > 12 then
		cleanKey = string.sub(cleanKey, 13)
	elseif string.sub(cleanKey, 1, 5) == "booth" and #cleanKey > 5 then
		cleanKey = string.sub(cleanKey, 6)
	end

	if cleanKey == "weapons" or cleanKey == "weapon" or cleanKey == "guns" or cleanKey == "gun" or cleanKey == "armory" or key == "weaponarmorybooth" then
		return "Weapons", isBoothKey
	elseif cleanKey == "vests" or cleanKey == "vest" or cleanKey == "armor" or cleanKey == "armorvest" or cleanKey == "armorvests" or key == "vestarmorybooth" or key == "armorbooth" then
		return "Vests", isBoothKey
	elseif cleanKey == "upgrades" or cleanKey == "upgrade" or cleanKey == "power" or cleanKey == "tech" or cleanKey == "gadgets" or key == "techupgradebooth" then
		return "Upgrades", isBoothKey
	elseif cleanKey == "vehicles" or cleanKey == "vehicle" or cleanKey == "cars" or cleanKey == "car" or cleanKey == "garage" or cleanKey == "hangar" or key == "vehiclebaybooth" then
		return "Vehicles", isBoothKey
	elseif cleanKey == "customize" or cleanKey == "style" or cleanKey == "paint" or cleanKey == "rims" then
		return "Customize", isBoothKey
	elseif cleanKey == "vip" or cleanKey == "robux" or cleanKey == "robuxvip" or cleanKey == "store" or key == "vipsupplybooth" then
		return "VIP", isBoothKey
	end
	return nil, false
end

local function resolveRequestedTab(rawTab: any): TabId?
	local tab, _ = parseRequestedShopTarget(rawTab)
	return tab
end

local function isCustomCategoryUnlocked(category: string, value: any): boolean
	if category == "Paint" then
		return isPaintUnlocked(tonumber(value) or 1)
	elseif category == "Finish" then
		return isFinishUnlocked(tostring(value))
	elseif category == "Rim" then
		return isRimUnlocked(tonumber(value) or 1)
	elseif category == "Underglow" then
		return isGlowUnlocked(tonumber(value) or 0)
	end
	return false
end

local function isCustomCategoryEquipped(category: string, value: any): boolean
	if category == "Paint" then
		return getEquippedPaintIdx() == (tonumber(value) or 1)
	elseif category == "Finish" then
		return string.lower(getEquippedFinishId()) == string.lower(tostring(value))
	elseif category == "Rim" then
		return getEquippedRimIdx() == (tonumber(value) or 1)
	elseif category == "Underglow" then
		return getEquippedGlowIdx() == (tonumber(value) or 0)
	end
	return false
end

local function getDefaultSelectedCustomItem(): SelectedCustomItem
	local eqFin = getEquippedFinishId()
	if eqFin ~= "Metallic" then
		for _, fo in ipairs(FINISH_OPTIONS) do
			if fo.Id == eqFin then
				return {
					Category = "Finish",
					Value = fo.Id,
					Name = fo.Name,
					Price = fo.Price,
					IsUnlocked = true,
					IsEquipped = true,
				}
			end
		end
	end
	local eqPaint = getEquippedPaintIdx()
	local po = PAINT_OPTIONS[eqPaint] or PAINT_OPTIONS[1]
	return {
		Category = "Paint",
		Value = po.Index,
		Name = po.Name,
		Price = po.Price,
		IsUnlocked = true,
		IsEquipped = true,
	}
end

local function callRemote(names: { string }, ...: any): (boolean, any)
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if not remotes then
		return false, nil
	end
	for _, name in ipairs(names) do
		local r = remotes:FindFirstChild(name)
		if r then
			if r:IsA("RemoteFunction") then
				local ok, res = pcall(function(...)
					return r:InvokeServer(...)
				end, ...)
				return ok, res
			elseif r:IsA("RemoteEvent") then
				r:FireServer(...)
				return true, true
			end
		end
	end
	return false, nil
end

--------------------------------------------------------------------------------
-- 6. Modal Shell, High-Contrast Header, Category Tabs, Filter Bars & 3D Showroom
--------------------------------------------------------------------------------
local MODAL_W = 1120
local MODAL_H = 680
local LEFT_W = 648
local RIGHT_W = 428

local RobuxState = {
	catalogPassIds = {
		ExoticCyberHover = 2134036319,
		ExoticPhantomBuggy = 2133862460,
		ExoticGoldenDozer = 2133537872,
		NebulaHypercar = 2133892540,
		ExoticAlienMechAPC = 2133810769,
		OverlordCrawler = 2134174304,
		ApexCommanderExo = 2133918623,
		VoidSingularityPass = 2134100398,
		SolarAnnihilatorPass = 2133934417,
		OmegaDisruptorPass = 2133493837,
		DoubleCash = 2134084334,
		TurretOverdrive = 2133641019,
		VIPBundle = 2133958643,
		VIP2xCash = 2134038491,
		UnlimitedNitro = 2133870891,
		GoldenBulldozerPass = 2133537872,
		HeatShieldScanner = 2133760836,
		MegaMagnetPass = 2133545822,
		VIPOmegaDisruptor = 2133493837,
		DoubleCoresPass = 2134084334,
	} :: { [string]: number },
	catalogProductIds = {
		TacticalSupplyCache = 3752829117,
		WarlordMegaVault = 3752829124,
		CashPackStarter = 3752829129,
		CashPackPro = 3752829378,
		CashPackTycoon = 3752829381,
		AlienCorePack50 = 3752829385,
		BribePoliceChief = 3752829658,
		InstantMaxRepairAndBoost = 3752829661,
	} :: { [string]: number },
	keyAliases = {
		VIP2xCoresAndCoins = "DoubleCash",
		CyberHover = "ExoticCyberHover",
		PhantomBuggy = "ExoticPhantomBuggy",
		GoldenDozer = "ExoticGoldenDozer",
		AlienMechAPC = "ExoticAlienMechAPC",
		ExoticNebulaHypercar = "NebulaHypercar",
		NebulaHypercarPass = "NebulaHypercar",
		ExoticOverlordCrawler = "OverlordCrawler",
		OverlordCrawlerPass = "OverlordCrawler",
		ExoticApexCommanderExo = "ApexCommanderExo",
		ApexCommanderExoPass = "ApexCommanderExo",
		VoidSingularityRifle = "VoidSingularityPass",
		SolarAnnihilator = "SolarAnnihilatorPass",
		OmegaDisruptor = "OmegaDisruptorPass",
	} :: { [string]: string },
	devProductKeys = {
		TacticalSupplyCache = true,
		WarlordMegaVault = true,
		CashPackStarter = true,
		CashPackPro = true,
		CashPackTycoon = true,
		AlienCorePack50 = true,
		BribePoliceChief = true,
		InstantMaxRepairAndBoost = true,
	} :: { [string]: boolean },
	showPendingNotice = function(_displayTitle: string, _priceRobux: number) end,
	dismissPendingNotice = function() end,
	isNoticeOpen = function(): boolean
		return false
	end,
}

local gui = Instance.new("ScreenGui")
gui.Name = "WorldOfDestructionShopGui"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 56
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = playerGui

local blankSelectionCursor = Instance.new("Frame")
blankSelectionCursor.Name = "WODBlankGamepadCursor"
blankSelectionCursor.Size = UDim2.fromScale(1, 1)
blankSelectionCursor.BackgroundTransparency = 1
blankSelectionCursor.BorderSizePixel = 0

type InteractiveHighlightHandle = {
	refreshBase: (baseColor: Color3, baseThickness: number, baseTransp: number, cardColor: Color3?, cardThick: number?, cardTransp: number?) -> (),
	isFocused: () -> boolean,
}

local function wireInteractiveHighlight(
	btn: TextButton,
	stroke: UIStroke,
	highlightColor: Color3?,
	onHoverOrSelect: (() -> ())?,
	cardStroke: UIStroke?
): InteractiveHighlightHandle
	btn.Active = true
	btn.Selectable = true
	btn.SelectionImageObject = blankSelectionCursor

	local hovered = false
	local selected = false
	local baseCol = stroke.Color
	local baseThick = stroke.Thickness
	local baseTrans = stroke.Transparency
	local cardBaseCol = if cardStroke then cardStroke.Color else stroke.Color
	local cardBaseThick = if cardStroke then cardStroke.Thickness else 1.0
	local cardBaseTrans = if cardStroke then cardStroke.Transparency else 0.0
	local glowCol = highlightColor or SEMANTIC.Gold

	local function applyVisual()
		local activeFocus = hovered or selected
		btn:SetAttribute("WODFocused", activeFocus)
		if activeFocus then
			stroke.Color = glowCol
			stroke.Thickness = math.max(2.0, baseThick)
			stroke.Transparency = 0.0
			if cardStroke then
				cardStroke.Color = SEMANTIC.Gold
				cardStroke.Thickness = 2.0
				cardStroke.Transparency = 0.0
			end
		else
			stroke.Color = baseCol
			stroke.Thickness = baseThick
			stroke.Transparency = baseTrans
			if cardStroke then
				cardStroke.Color = cardBaseCol
				cardStroke.Thickness = cardBaseThick
				cardStroke.Transparency = cardBaseTrans
			end
		end
	end

	btn.MouseEnter:Connect(function()
		hovered = true
		applyVisual()
	end)
	btn.MouseLeave:Connect(function()
		hovered = false
		applyVisual()
	end)
	btn.SelectionGained:Connect(function()
		selected = true
		applyVisual()
		if onHoverOrSelect then
			local okCursor, cursorOn = pcall(function()
				return game:GetService("GamepadService").GamepadCursorEnabled
			end)
			if not (okCursor and cursorOn == true) then
				onHoverOrSelect()
			end
		end
	end)
	btn.SelectionLost:Connect(function()
		selected = false
		applyVisual()
	end)

	return {
		refreshBase = function(bCol: Color3, bThick: number, bTrans: number, cCol: Color3?, cThick: number?, cTrans: number?)
			baseCol = bCol
			baseThick = bThick
			baseTrans = bTrans
			if cardStroke then
				cardBaseCol = cCol or cardStroke.Color
				cardBaseThick = cThick or cardStroke.Thickness
				cardBaseTrans = if cTrans ~= nil then cTrans else cardStroke.Transparency
			end
			applyVisual()
		end,
		isFocused = function(): boolean
			return hovered or selected
		end,
	}
end

local function buildVectorCrossIcon(parent: GuiObject, barColor: Color3, barLen: number?, barThick: number?)
	local len = barLen or 16
	local thick = barThick or 2.5
	for _, angle in ipairs({ 45, -45 }) do
		local bar = Instance.new("Frame")
		bar.Name = "CrossBar"
		bar.Size = UDim2.fromOffset(len, thick)
		bar.Position = UDim2.fromScale(0.5, 0.5)
		bar.AnchorPoint = Vector2.new(0.5, 0.5)
		bar.Rotation = angle
		bar.BackgroundColor3 = barColor
		bar.BorderSizePixel = 0
		bar.Active = false
		bar.Selectable = false
		bar.ZIndex = parent.ZIndex + 1
		bar.Parent = parent
		addCorner(bar, 2)
	end
end

local function buildTabVectorIcon(parent: GuiObject, kind: string, iconColor: Color3): { Frame }
	local parts: { Frame } = {}
	local holder = Instance.new("Frame")
	holder.Name = "TabVectorIcon"
	holder.Size = UDim2.fromOffset(22, 22)
	holder.Position = UDim2.new(0, 14, 0.5, -11)
	holder.BackgroundTransparency = 1
	holder.Active = false
	holder.ZIndex = parent.ZIndex + 2
	holder.Parent = parent

	local function addPiece(sz: Vector2, pos: Vector2, rot: number?, radius: number?)
		local f = Instance.new("Frame")
		f.Size = UDim2.fromOffset(sz.X, sz.Y)
		f.Position = UDim2.fromOffset(pos.X, pos.Y)
		if rot then
			f.Rotation = rot
		end
		f.BackgroundColor3 = iconColor
		f.BorderSizePixel = 0
		f.Active = false
		f.ZIndex = holder.ZIndex + 1
		f.Parent = holder
		if radius and radius > 0 then
			addCorner(f, radius)
		end
		table.insert(parts, f)
	end

	if kind == "Weapons" then
		addPiece(Vector2.new(14, 5), Vector2.new(2, 7), 0, 2)
		addPiece(Vector2.new(6, 2), Vector2.new(15, 8), 0, 1)
		addPiece(Vector2.new(4, 7), Vector2.new(5, 11), -16, 2)
		addPiece(Vector2.new(5, 2), Vector2.new(6, 4), 0, 1)
	elseif kind == "Vehicles" then
		addPiece(Vector2.new(18, 5), Vector2.new(2, 10), 0, 2)
		addPiece(Vector2.new(11, 4), Vector2.new(5, 6), 0, 2)
		addPiece(Vector2.new(4, 4), Vector2.new(4, 14), 0, 2)
		addPiece(Vector2.new(4, 4), Vector2.new(14, 14), 0, 2)
	elseif kind == "Vests" then
		addPiece(Vector2.new(5, 5), Vector2.new(3, 3), 0, 2)
		addPiece(Vector2.new(5, 5), Vector2.new(14, 3), 0, 2)
		addPiece(Vector2.new(16, 11), Vector2.new(3, 7), 0, 3)
	elseif kind == "Upgrades" then
		addPiece(Vector2.new(5, 10), Vector2.new(8, 9), 0, 2)
		addPiece(Vector2.new(9, 3), Vector2.new(4, 6), -38, 2)
		addPiece(Vector2.new(9, 3), Vector2.new(9, 6), 38, 2)
	else
		addPiece(Vector2.new(16, 4), Vector2.new(3, 14), 0, 2)
		addPiece(Vector2.new(3, 8), Vector2.new(4, 7), -14, 2)
		addPiece(Vector2.new(3, 10), Vector2.new(9, 5), 0, 2)
		addPiece(Vector2.new(3, 8), Vector2.new(15, 7), 14, 2)
	end

	return parts
end

local backdrop = Instance.new("Frame")
backdrop.Name = "GarageBackdrop"
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = Color3.fromRGB(4, 6, 10)
backdrop.BackgroundTransparency = 0.28
backdrop.BorderSizePixel = 0
backdrop.Active = true
backdrop.Visible = false
backdrop.ZIndex = 1
backdrop.Parent = gui

local outsideCloseCatcher = Instance.new("TextButton")
outsideCloseCatcher.Name = "BackdropSink"
outsideCloseCatcher.Size = UDim2.fromScale(1, 1)
outsideCloseCatcher.BackgroundTransparency = 1
outsideCloseCatcher.Text = ""
outsideCloseCatcher.AutoButtonColor = false
outsideCloseCatcher.Selectable = false
outsideCloseCatcher.Modal = false
outsideCloseCatcher.Visible = false
outsideCloseCatcher.ZIndex = 1
outsideCloseCatcher.Parent = backdrop

-- Parented directly to `WorldOfDestructionShopGui` so CrossPlatformController `gui:FindFirstChild("SpeedShopModal")` resolves 100%!
local modal = Instance.new("Frame")
modal.Name = "SpeedShopModal"
modal.Size = UDim2.fromOffset(MODAL_W, MODAL_H)
modal.AnchorPoint = Vector2.new(0.5, 0.5)
modal.Position = UDim2.new(0.5, 0, 0.5, 10)
modal.Active = true
modal.Visible = false
modal.ZIndex = 4
modal.Parent = gui
styleTacticalPanel(modal, THEME.ModalBorder, {
	cornerRadius = 12,
	transparency = 0.02,
	spine = false,
	corners = false,
	bgColor = THEME.ModalBg,
	borderColor = THEME.ModalBorder,
	borderThickness = 1.5,
})

-- High-Contrast Centered Robux Pending Notice Modal (for live servers before Creator Hub IDs are published)
do
	local noticeScrim = Instance.new("TextButton")
	noticeScrim.Name = "RobuxSetupPendingScrim"
	noticeScrim.Size = UDim2.fromScale(1, 1)
	noticeScrim.BackgroundColor3 = Color3.fromRGB(4, 6, 10)
	noticeScrim.BackgroundTransparency = 0.30
	noticeScrim.BorderSizePixel = 0
	noticeScrim.Text = ""
	noticeScrim.AutoButtonColor = false
	noticeScrim.Selectable = false
	noticeScrim.Visible = false
	noticeScrim.ZIndex = 40
	noticeScrim.Parent = gui

	local dialog = Instance.new("Frame")
	dialog.Name = "RobuxSetupPendingDialog"
	dialog.Size = UDim2.fromOffset(470, 214)
	dialog.AnchorPoint = Vector2.new(0.5, 0.5)
	dialog.Position = UDim2.fromScale(0.5, 0.5)
	dialog.BackgroundColor3 = THEME.ModalBg
	dialog.BorderSizePixel = 0
	dialog.Active = true
	dialog.Visible = false
	dialog.ZIndex = 41
	dialog.Parent = noticeScrim
	addCorner(dialog, 12)
	addStroke(dialog, SEMANTIC.Gold, 2.0, 0.0)

	local topBar = Instance.new("Frame")
	topBar.Size = UDim2.new(1, 0, 0, 4)
	topBar.BackgroundColor3 = SEMANTIC.Gold
	topBar.BorderSizePixel = 0
	topBar.ZIndex = 42
	topBar.Parent = dialog
	addCorner(topBar, 2)

	local badgeLbl = Instance.new("TextLabel")
	badgeLbl.Size = UDim2.new(1, -40, 0, 20)
	badgeLbl.Position = UDim2.fromOffset(20, 18)
	badgeLbl.BackgroundTransparency = 1
	badgeLbl.Font = Enum.Font.GothamBlack
	badgeLbl.Text = "ROBUX STORE NOTICE"
	badgeLbl.TextSize = 12
	badgeLbl.TextColor3 = SEMANTIC.Gold
	badgeLbl.TextXAlignment = Enum.TextXAlignment.Center
	badgeLbl.ZIndex = 42
	badgeLbl.Parent = dialog

	local itemTitleLbl = Instance.new("TextLabel")
	itemTitleLbl.Size = UDim2.new(1, -40, 0, 26)
	itemTitleLbl.Position = UDim2.fromOffset(20, 40)
	itemTitleLbl.BackgroundTransparency = 1
	itemTitleLbl.Font = Enum.Font.GothamBlack
	itemTitleLbl.Text = "VIP ITEM"
	itemTitleLbl.TextSize = 18
	itemTitleLbl.TextTruncate = Enum.TextTruncate.AtEnd
	itemTitleLbl.TextColor3 = THEME.TextPrimary
	itemTitleLbl.TextXAlignment = Enum.TextXAlignment.Center
	itemTitleLbl.ZIndex = 42
	itemTitleLbl.Parent = dialog

	local bodyLbl = Instance.new("TextLabel")
	bodyLbl.Size = UDim2.new(1, -48, 0, 58)
	bodyLbl.Position = UDim2.fromOffset(24, 72)
	bodyLbl.BackgroundTransparency = 1
	bodyLbl.Font = Enum.Font.GothamBold
	bodyLbl.Text = "ROBUX STORE ITEM ACTIVATING SOON - Pass ID setup pending in Roblox Creator Hub"
	bodyLbl.TextSize = 14
	bodyLbl.TextWrapped = true
	bodyLbl.TextColor3 = THEME.TextOwned
	bodyLbl.TextXAlignment = Enum.TextXAlignment.Center
	bodyLbl.TextYAlignment = Enum.TextYAlignment.Center
	bodyLbl.ZIndex = 42
	bodyLbl.Parent = dialog

	local okBtn = Instance.new("TextButton")
	okBtn.Name = "NoticeOkBtn"
	okBtn.Size = UDim2.fromOffset(180, 44)
	okBtn.AnchorPoint = Vector2.new(0.5, 1)
	okBtn.Position = UDim2.new(0.5, 0, 1, -18)
	okBtn.BackgroundColor3 = SEMANTIC.Gold
	okBtn.AutoButtonColor = true
	okBtn.Font = Enum.Font.GothamBlack
	okBtn.Text = "OK"
	okBtn.TextSize = 16
	okBtn.TextColor3 = THEME.DarkInk
	okBtn.ZIndex = 43
	okBtn.Parent = dialog
	addCorner(okBtn, 8)
	local okStroke = addStroke(okBtn, THEME.ExoticGoldBright, 1.5, 0.0)
	wireInteractiveHighlight(okBtn, okStroke, THEME.TextPrimary, nil, nil)

	RobuxState.dismissPendingNotice = function()
		dialog.Visible = false
		noticeScrim.Visible = false
	end

	RobuxState.showPendingNotice = function(displayTitle: string, priceRobux: number)
		local cleanTitle = sanitizeAscii(displayTitle)
		itemTitleLbl.Text = if priceRobux > 0
			then string.format("%s (%d ROBUX)", string.upper(cleanTitle), priceRobux)
			else string.upper(cleanTitle)
		noticeScrim.Visible = true
		dialog.Visible = true
		if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
			GuiService.SelectedObject = okBtn
		end
	end

	RobuxState.isNoticeOpen = function(): boolean
		return noticeScrim.Visible
	end

	okBtn.Activated:Connect(RobuxState.dismissPendingNotice)
	noticeScrim.Activated:Connect(RobuxState.dismissPendingNotice)
end

local updateModalScale: () -> ()
local refreshBumperHintsVisibility: (() -> ())? = nil
do
	local modalScale = Instance.new("UIScale")
	modalScale.Name = "ResponsiveScale"
	modalScale.Parent = modal

	updateModalScale = function()
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local vp = cam.ViewportSize
		if vp.X <= 0 or vp.Y <= 0 then
			return
		end

		local devProfile = tostring(player:GetAttribute("ActiveDeviceProfile") or "")
		local isTenFoot = false
		pcall(function()
			isTenFoot = GuiService:IsTenFootInterface()
		end)
		local isConsoleOrTablet = (devProfile == "Console")
			or (devProfile == "Tablet")
			or isTenFoot
			or (UserInputService.PreferredInput == Enum.PreferredInput.Gamepad)
			or (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled and math.min(vp.X, vp.Y) >= 600)

		local topInset = 0
		pcall(function()
			local ins = GuiService:GetGuiInset()
			topInset = math.clamp(ins.Y, 0, 56)
		end)

		if isConsoleOrTablet then
			local rawFit = math.min((vp.X - 36) / MODAL_W, (vp.Y - math.max(64, topInset + 20)) / MODAL_H)
			modalScale.Scale = math.clamp(rawFit * 0.96, 0.54, 1.85)
			modal.Position = UDim2.new(0.5, 0, 0.5, math.floor(topInset * 0.22))
		else
			local availW = math.max(360, vp.X - 44)
			local availH = math.max(260, vp.Y - math.max(72, topInset + 26))
			modalScale.Scale = math.clamp(math.min(availW / MODAL_W, availH / MODAL_H) * 0.95, 0.54, 1.35)
			modal.Position = UDim2.new(0.5, 0, 0.5, math.floor(topInset * 0.28))
		end

		if refreshBumperHintsVisibility then
			refreshBumperHintsVisibility()
		end
	end

	if Workspace.CurrentCamera then
		Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateModalScale)
		updateModalScale()
	end
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		if Workspace.CurrentCamera then
			Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateModalScale)
			updateModalScale()
		end
	end)
	player:GetAttributeChangedSignal("ActiveDeviceProfile"):Connect(updateModalScale)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(updateModalScale)
end

local titleLabel: TextLabel
local subtitleHeaderLbl: TextLabel
local cashLabel: TextLabel
local coresLabel: TextLabel
local closeBtn: TextButton
local lastExplicitToastAt = -10.0
local setToast: (string, Color3?) -> ()
local setAmbientBannerHint: (string, Color3?) -> ()
do
	local statusDot: Frame
	local currentAmbientMsg = ""
	local header = Instance.new("Frame")
	header.Name = "Header"
	header.Size = UDim2.new(1, -32, 0, 58)
	header.Position = UDim2.fromOffset(16, 12)
	header.ZIndex = 5
	header.Parent = modal
	styleTacticalPanel(header, THEME.BorderMuted, {
		cornerRadius = 8,
		transparency = 0.0,
		spine = false,
		corners = false,
		bgColor = THEME.HeaderBg,
		borderColor = THEME.BorderMuted,
		borderThickness = 1.0,
	})

	titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "HeaderTitle"
	titleLabel.Size = UDim2.fromOffset(580, 26)
	titleLabel.Position = UDim2.fromOffset(16, 7)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = Enum.Font.GothamBlack
	titleLabel.Text = "ARMORY"
	titleLabel.TextSize = 22
	titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	titleLabel.TextColor3 = THEME.TextPrimary
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.ZIndex = 7
	titleLabel.Parent = header

	statusDot = Instance.new("Frame")
	statusDot.Name = "HeaderStatusDot"
	statusDot.Size = UDim2.fromOffset(6, 6)
	statusDot.Position = UDim2.fromOffset(17, 40)
	statusDot.BackgroundColor3 = THEME.TextMuted
	statusDot.BorderSizePixel = 0
	statusDot.ZIndex = 7
	statusDot.Parent = header
	addCorner(statusDot, 3)

	subtitleHeaderLbl = Instance.new("TextLabel")
	subtitleHeaderLbl.Name = "HeaderSubtitle"
	subtitleHeaderLbl.Size = UDim2.fromOffset(580, 18)
	subtitleHeaderLbl.Position = UDim2.fromOffset(29, 34)
	subtitleHeaderLbl.BackgroundTransparency = 1
	subtitleHeaderLbl.Font = Enum.Font.GothamBold
	subtitleHeaderLbl.Text = "SELECT LOADOUT OR UNLOCK TACTICAL EQUIPMENT"
	subtitleHeaderLbl.TextSize = 12
	subtitleHeaderLbl.TextTruncate = Enum.TextTruncate.AtEnd
	subtitleHeaderLbl.TextColor3 = THEME.TextSecondary
	subtitleHeaderLbl.TextXAlignment = Enum.TextXAlignment.Left
	subtitleHeaderLbl.ZIndex = 7
	subtitleHeaderLbl.Parent = header

	local cashPill = Instance.new("Frame")
	cashPill.Name = "CashBalancePill"
	cashPill.Size = UDim2.fromOffset(186, 40)
	cashPill.Position = UDim2.new(1, -438, 0.5, -20)
	cashPill.BackgroundColor3 = THEME.WalletBg
	cashPill.BorderSizePixel = 0
	cashPill.ZIndex = 6
	cashPill.Parent = header
	addCorner(cashPill, 7)
	addStroke(cashPill, THEME.WalletBorder, 1.0, 0.0)

	local cashPrefix = Instance.new("TextLabel")
	cashPrefix.Size = UDim2.fromOffset(20, 40)
	cashPrefix.Position = UDim2.fromOffset(10, 0)
	cashPrefix.BackgroundTransparency = 1
	cashPrefix.Font = Enum.Font.GothamBlack
	cashPrefix.Text = "$"
	cashPrefix.TextSize = 18
	cashPrefix.TextColor3 = SEMANTIC.Emerald
	cashPrefix.ZIndex = 8
	cashPrefix.Parent = cashPill

	cashLabel = Instance.new("TextLabel")
	cashLabel.Size = UDim2.new(1, -36, 1, 0)
	cashLabel.Position = UDim2.fromOffset(30, 0)
	cashLabel.BackgroundTransparency = 1
	cashLabel.Font = Enum.Font.GothamBlack
	cashLabel.Text = "350"
	cashLabel.TextSize = 18
	cashLabel.TextScaled = true
	cashLabel.TextColor3 = THEME.TextPrimary
	cashLabel.TextXAlignment = Enum.TextXAlignment.Left
	cashLabel.ZIndex = 8
	cashLabel.Parent = cashPill
	do
		local cLim = Instance.new("UITextSizeConstraint")
		cLim.MinTextSize = 13
		cLim.MaxTextSize = 18
		cLim.Parent = cashLabel
	end

	local coresPill = Instance.new("Frame")
	coresPill.Name = "AlienCoresBalancePill"
	coresPill.Size = UDim2.fromOffset(182, 40)
	coresPill.Position = UDim2.new(1, -244, 0.5, -20)
	coresPill.BackgroundColor3 = THEME.WalletBg
	coresPill.BorderSizePixel = 0
	coresPill.ZIndex = 6
	coresPill.Parent = header
	addCorner(coresPill, 7)
	addStroke(coresPill, THEME.WalletBorder, 1.0, 0.0)

	local crystalDiamond = Instance.new("Frame")
	crystalDiamond.Name = "CoreDiamondIcon"
	crystalDiamond.Size = UDim2.fromOffset(10, 10)
	crystalDiamond.Position = UDim2.fromOffset(16, 20)
	crystalDiamond.AnchorPoint = Vector2.new(0.5, 0.5)
	crystalDiamond.Rotation = 45
	crystalDiamond.BackgroundColor3 = SEMANTIC.Gold
	crystalDiamond.BorderSizePixel = 0
	crystalDiamond.ZIndex = 8
	crystalDiamond.Parent = coresPill
	addCorner(crystalDiamond, 2)

	coresLabel = Instance.new("TextLabel")
	coresLabel.Name = "AlienCoresText"
	coresLabel.Size = UDim2.new(1, -36, 1, 0)
	coresLabel.Position = UDim2.fromOffset(29, 0)
	coresLabel.BackgroundTransparency = 1
	coresLabel.Font = Enum.Font.GothamBlack
	coresLabel.Text = "0 CORES"
	coresLabel.TextSize = 17
	coresLabel.TextScaled = true
	coresLabel.TextColor3 = THEME.TextPrimary
	coresLabel.TextXAlignment = Enum.TextXAlignment.Left
	coresLabel.ZIndex = 8
	coresLabel.Parent = coresPill
	do
		local coreLim = Instance.new("UITextSizeConstraint")
		coreLim.MinTextSize = 13
		coreLim.MaxTextSize = 17
		coreLim.Parent = coresLabel
	end

	closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseBtn"
	closeBtn.Size = UDim2.fromOffset(42, 40)
	closeBtn.Position = UDim2.new(1, -52, 0.5, -20)
	closeBtn.BackgroundColor3 = THEME.CloseSurface
	closeBtn.Text = ""
	closeBtn.AutoButtonColor = false
	closeBtn.ZIndex = 7
	closeBtn.Parent = header
	addCorner(closeBtn, 8)
	local closeStroke = addStroke(closeBtn, THEME.CloseBorder, 1.0, 0.0)
	buildVectorCrossIcon(closeBtn, THEME.CloseIcon, 16, 2.4)
	closeBtn.MouseEnter:Connect(function()
		closeBtn.BackgroundColor3 = SEMANTIC.Crimson
		closeStroke.Color = SEMANTIC.Crimson
	end)
	closeBtn.MouseLeave:Connect(function()
		closeBtn.BackgroundColor3 = THEME.CloseSurface
		closeStroke.Color = THEME.CloseBorder
	end)
	closeBtn.SelectionGained:Connect(function()
		closeBtn.BackgroundColor3 = SEMANTIC.Crimson
		closeStroke.Color = SEMANTIC.Gold
	end)
	closeBtn.SelectionLost:Connect(function()
		closeBtn.BackgroundColor3 = THEME.CloseSurface
		closeStroke.Color = THEME.CloseBorder
	end)
	closeBtn.Active = true
	closeBtn.Selectable = true
	closeBtn.SelectionImageObject = blankSelectionCursor

	-- Clean integrated header status readout (replaces the loud middle instruction banner to reclaim 44px vertical space!)
	setToast = function(msg: string, color: Color3?)
		if type(msg) == "string" and msg ~= "" then
			local stamp = os.clock()
			lastExplicitToastAt = stamp
			local tone = color or SEMANTIC.Gold
			subtitleHeaderLbl.Text = string.upper(sanitizeAscii(msg))
			subtitleHeaderLbl.TextColor3 = if tone == SEMANTIC.Crimson
				then Color3.fromRGB(252, 165, 165)
				elseif tone == SEMANTIC.Emerald then SEMANTIC.Emerald
				else SEMANTIC.Gold
			statusDot.BackgroundColor3 = tone
			task.delay(3.8, function()
				if math.abs(lastExplicitToastAt - stamp) < 0.02 and currentAmbientMsg ~= "" then
					subtitleHeaderLbl.Text = currentAmbientMsg
					subtitleHeaderLbl.TextColor3 = THEME.TextSecondary
					statusDot.BackgroundColor3 = THEME.TextMuted
				end
			end)
		end
	end

	setAmbientBannerHint = function(msg: string, _color: Color3?)
		if type(msg) == "string" and msg ~= "" then
			currentAmbientMsg = string.upper(sanitizeAscii(msg))
			if (os.clock() - lastExplicitToastAt) >= 3.8 then
				subtitleHeaderLbl.Text = currentAmbientMsg
				subtitleHeaderLbl.TextColor3 = THEME.TextSecondary
				statusDot.BackgroundColor3 = THEME.TextMuted
			end
		end
	end
end

--------------------------------------------------------------------------------
-- 7. 5 Top Category Tabs (WEAPONS | CARS | ARMOR | UPGRADES | VIP)
--------------------------------------------------------------------------------
type TabBtnRefs = {
	btn: TextButton,
	panel: TacticalPanelHandle,
	highlight: InteractiveHighlightHandle,
	iconParts: { Frame },
	line: Frame,
	dot: Frame,
	accent: Color3,
}

local tabRefs: { [TabId]: TabBtnRefs } = {} :: any
local bumperL1Btn: TextButton
local bumperR1Btn: TextButton
do
	local tabBar = Instance.new("Frame")
	tabBar.Name = "TabBar"
	tabBar.Size = UDim2.new(1, -32, 0, 44)
	tabBar.Position = UDim2.fromOffset(16, 78)
	tabBar.BackgroundTransparency = 1
	tabBar.ZIndex = 5
	tabBar.Parent = modal
	BoothScopeUI.tabBar = tabBar

	-- Dedicated Specialist Booth Identity Banner (`44px` tall at `Y = 78`, visible ONLY when `lockedBoothScope ~= nil`)
	local boothBanner = Instance.new("Frame")
	boothBanner.Name = "BoothScopeBanner"
	boothBanner.Size = UDim2.new(1, -32, 0, 44)
	boothBanner.Position = UDim2.fromOffset(16, 78)
	boothBanner.BackgroundColor3 = Color3.fromRGB(14, 19, 28)
	boothBanner.BorderSizePixel = 0
	boothBanner.Visible = false
	boothBanner.ZIndex = 5
	boothBanner.Parent = modal
	addCorner(boothBanner, 8)
	local boothBannerStroke = addStroke(boothBanner, Color3.fromRGB(34, 211, 238), 1.4, 0.08)
	BoothScopeUI.banner = boothBanner

	local boothAccentSpine = Instance.new("Frame")
	boothAccentSpine.Name = "BoothAccentSpine"
	boothAccentSpine.Size = UDim2.fromOffset(4, 28)
	boothAccentSpine.Position = UDim2.fromOffset(10, 8)
	boothAccentSpine.BackgroundColor3 = Color3.fromRGB(34, 211, 238)
	boothAccentSpine.BorderSizePixel = 0
	boothAccentSpine.ZIndex = 6
	boothAccentSpine.Parent = boothBanner
	addCorner(boothAccentSpine, 2)

	local boothTagPill = Instance.new("Frame")
	boothTagPill.Name = "BoothModeTagPill"
	boothTagPill.Size = UDim2.fromOffset(132, 26)
	boothTagPill.Position = UDim2.fromOffset(22, 9)
	boothTagPill.BackgroundColor3 = Color3.fromRGB(10, 44, 56)
	boothTagPill.BorderSizePixel = 0
	boothTagPill.ZIndex = 6
	boothTagPill.Parent = boothBanner
	addCorner(boothTagPill, 6)
	local boothTagStroke = addStroke(boothTagPill, Color3.fromRGB(34, 211, 238), 1.0, 0.20)

	local boothTagLbl = Instance.new("TextLabel")
	boothTagLbl.Name = "BoothModeTagLabel"
	boothTagLbl.Size = UDim2.fromScale(1, 1)
	boothTagLbl.BackgroundTransparency = 1
	boothTagLbl.Font = Enum.Font.GothamBlack
	boothTagLbl.Text = "SPECIALIST BOOTH"
	boothTagLbl.TextSize = 11
	boothTagLbl.TextColor3 = Color3.fromRGB(34, 211, 238)
	boothTagLbl.TextXAlignment = Enum.TextXAlignment.Center
	boothTagLbl.ZIndex = 7
	boothTagLbl.Parent = boothTagPill

	local boothBannerLbl = Instance.new("TextLabel")
	boothBannerLbl.Name = "BoothScopeBannerLabel"
	boothBannerLbl.Size = UDim2.new(1, -176, 1, 0)
	boothBannerLbl.Position = UDim2.fromOffset(166, 0)
	boothBannerLbl.BackgroundTransparency = 1
	boothBannerLbl.Font = Enum.Font.GothamBlack
	boothBannerLbl.Text = "HANDHELD WEAPONS BOOTH  //  UNLOCK & EQUIP FIREARMS"
	boothBannerLbl.TextSize = 14
	boothBannerLbl.TextTruncate = Enum.TextTruncate.AtEnd
	boothBannerLbl.TextColor3 = THEME.TextPrimary
	boothBannerLbl.TextXAlignment = Enum.TextXAlignment.Left
	boothBannerLbl.ZIndex = 6
	boothBannerLbl.Parent = boothBanner

	local boothCustomizePillBtn = Instance.new("TextButton")
	boothCustomizePillBtn.Name = "BoothCustomizeToggleBtn"
	boothCustomizePillBtn.Size = UDim2.fromOffset(148, 30)
	boothCustomizePillBtn.AnchorPoint = Vector2.new(1, 0.5)
	boothCustomizePillBtn.Position = UDim2.new(1, -10, 0.5, 0)
	boothCustomizePillBtn.BackgroundColor3 = Color3.fromRGB(28, 36, 50)
	boothCustomizePillBtn.AutoButtonColor = false
	boothCustomizePillBtn.Font = Enum.Font.GothamBlack
	boothCustomizePillBtn.Text = "PAINT & RIMS"
	boothCustomizePillBtn.TextSize = 12
	boothCustomizePillBtn.TextColor3 = THEME.TextPrimary
	boothCustomizePillBtn.Visible = false
	boothCustomizePillBtn.ZIndex = 7
	boothCustomizePillBtn.Parent = boothBanner
	addCorner(boothCustomizePillBtn, 7)
	local boothCustomizeStroke = addStroke(boothCustomizePillBtn, Color3.fromRGB(239, 68, 68), 1.3, 0.0)
	local boothCustomizeHl = wireInteractiveHighlight(boothCustomizePillBtn, boothCustomizeStroke, SEMANTIC.Gold, nil, nil)
	boothCustomizePillBtn.Activated:Connect(function()
		if lockedBoothScope == "Vehicles" and switchTabRef then
			switchTabRef(if activeTab == "Customize" then "Vehicles" else "Customize")
		end
	end)

	BoothScopeUI.refreshChrome = function()
		local scope = lockedBoothScope
		local isBoothLocked = (scope ~= nil)
		tabBar.Visible = not isBoothLocked
		boothBanner.Visible = isBoothLocked
		if not isBoothLocked or not scope then
			boothCustomizePillBtn.Visible = false
			boothCustomizePillBtn.Active = false
			boothCustomizePillBtn.Selectable = false
			return
		end

		local spec = BOOTH_SCOPE_SPECS[scope] or BOOTH_SCOPE_SPECS.Weapons
		boothBannerStroke.Color = spec.accent
		boothAccentSpine.BackgroundColor3 = spec.accent
		boothTagPill.BackgroundColor3 = spec.badgeBg
		boothTagStroke.Color = spec.accent
		boothTagLbl.TextColor3 = spec.accent
		boothBannerLbl.Text = spec.bannerText

		local showCarPaintToggle = (scope == "Vehicles")
		boothCustomizePillBtn.Visible = showCarPaintToggle
		boothCustomizePillBtn.Active = showCarPaintToggle
		boothCustomizePillBtn.Selectable = showCarPaintToggle
		if showCarPaintToggle then
			boothBannerLbl.Size = UDim2.new(1, -332, 1, 0)
			local onCustomize = (activeTab == "Customize")
			boothCustomizePillBtn.Text = if onCustomize then "< VEHICLES" else "PAINT & RIMS"
			boothCustomizePillBtn.TextColor3 = if onCustomize then SEMANTIC.Gold else THEME.TextPrimary
			boothCustomizeHl.refreshBase(if onCustomize then SEMANTIC.Gold else spec.accent, 1.3, 0.0)
		else
			boothBannerLbl.Size = UDim2.new(1, -176, 1, 0)
		end
	end

	local TOTAL_BAR_W = MODAL_W - 32
	local BUMPER_W = 54
	local TAB_GAP = 6

	local function makeBumperBtn(name: string, label: string, xPos: number): (TextButton, UIStroke)
		local b = Instance.new("TextButton")
		b.Name = name
		b.Size = UDim2.fromOffset(BUMPER_W, 44)
		b.Position = UDim2.fromOffset(xPos, 0)
		b.BackgroundColor3 = THEME.TabIdle
		b.AutoButtonColor = true
		b.Font = Enum.Font.GothamBlack
		b.Text = label
		b.TextSize = 14
		b.TextColor3 = THEME.TextOwned
		b.ZIndex = 6
		b.Parent = tabBar
		addCorner(b, 8)
		local st = addStroke(b, THEME.BorderMuted, 1.0, 0.0)
		wireInteractiveHighlight(b, st, SEMANTIC.Gold, nil, nil)
		return b, st
	end

	local l1Stroke: UIStroke
	local r1Stroke: UIStroke
	bumperL1Btn, l1Stroke = makeBumperBtn("ConsoleBumperL1Btn", "[L1]", 0)
	bumperR1Btn, r1Stroke = makeBumperBtn("ConsoleBumperR1Btn", "[R1]", TOTAL_BAR_W - BUMPER_W)

	local MAIN_TABS_START_X = BUMPER_W + TAB_GAP
	local MAIN_TABS_AVAIL_W = TOTAL_BAR_W - (BUMPER_W * 2) - (TAB_GAP * 2)

	local TAB_DEFS: { { id: TabId, name: string, label: string, accent: Color3 } } = {
		{ id = "Weapons", name = "WeaponsTabBtn", label = "WEAPONS", accent = SEMANTIC.Gold },
		{ id = "Vehicles", name = "VehiclesTabBtn", label = "CARS", accent = SEMANTIC.Gold },
		{ id = "Vests", name = "VestsTabBtn", label = "ARMOR", accent = SEMANTIC.Gold },
		{ id = "Upgrades", name = "UpgradesTabBtn", label = "UPGRADES", accent = SEMANTIC.Gold },
		{ id = "VIP", name = "VipTabBtn", label = "VIP", accent = SEMANTIC.Gold },
	}

	local TAB_BTN_W = math.floor((MAIN_TABS_AVAIL_W - (#TAB_DEFS - 1) * TAB_GAP) / #TAB_DEFS)

	for index, def in ipairs(TAB_DEFS) do
		local xOffset = MAIN_TABS_START_X + (index - 1) * (TAB_BTN_W + TAB_GAP)
		local btnW = if index == #TAB_DEFS then (TOTAL_BAR_W - BUMPER_W - TAB_GAP - xOffset) else TAB_BTN_W

		local btn = Instance.new("TextButton")
		btn.Name = def.name
		btn.Size = UDim2.fromOffset(btnW, 44)
		btn.Position = UDim2.fromOffset(xOffset, 0)
		btn.AutoButtonColor = false
		btn.Font = Enum.Font.GothamBlack
		btn.Text = "    " .. def.label
		btn.TextSize = 15
		btn.TextColor3 = THEME.TextSecondary
		btn.ZIndex = 6
		btn.Parent = tabBar
		local pStyle = styleTacticalPanel(btn, def.accent, {
			cornerRadius = 8,
			transparency = 0.0,
			spine = false,
			corners = false,
			bgColor = THEME.TabIdle,
			borderColor = THEME.BorderMuted,
			borderThickness = 1.0,
		})
		local hl = wireInteractiveHighlight(btn, pStyle.stroke, SEMANTIC.Gold, nil, nil)
		local iconParts = buildTabVectorIcon(btn, def.id, THEME.TextSecondary)

		local bottomBar = Instance.new("Frame")
		bottomBar.Size = UDim2.new(1, -24, 0, 3)
		bottomBar.Position = UDim2.new(0, 12, 1, -4)
		bottomBar.BackgroundColor3 = SEMANTIC.Gold
		bottomBar.BorderSizePixel = 0
		bottomBar.Visible = false
		bottomBar.ZIndex = 8
		bottomBar.Parent = btn
		addCorner(bottomBar, 2)

		local notifDot = Instance.new("Frame")
		notifDot.Name = "AffordableNotifDot"
		notifDot.Size = UDim2.fromOffset(8, 8)
		notifDot.Position = UDim2.new(1, -12, 0, 10)
		notifDot.AnchorPoint = Vector2.new(0.5, 0.5)
		notifDot.BackgroundColor3 = SEMANTIC.Gold
		notifDot.BorderSizePixel = 0
		notifDot.Visible = false
		notifDot.ZIndex = 9
		notifDot.Parent = btn
		addCorner(notifDot, 4)

		tabRefs[def.id] = {
			btn = btn,
			panel = pStyle,
			highlight = hl,
			iconParts = iconParts,
			line = bottomBar,
			dot = notifDot,
			accent = def.accent,
		}
	end

	refreshBumperHintsVisibility = function()
		local inputPlatform = tostring(player:GetAttribute("ActiveInputPlatform") or "")
		local isConsole = (inputPlatform == "Console") or (UserInputService.PreferredInput == Enum.PreferredInput.Gamepad)

		bumperL1Btn.Visible = isConsole
		bumperR1Btn.Visible = isConsole
		bumperL1Btn.Active = isConsole
		bumperR1Btn.Active = isConsole
		bumperL1Btn.Selectable = isConsole
		bumperR1Btn.Selectable = isConsole

		if isConsole then
			bumperL1Btn.BackgroundColor3 = THEME.WalletBg
			bumperR1Btn.BackgroundColor3 = THEME.WalletBg
			bumperL1Btn.TextColor3 = THEME.TextOwned
			bumperR1Btn.TextColor3 = THEME.TextOwned
			l1Stroke.Color = THEME.WalletBorder
			r1Stroke.Color = THEME.WalletBorder
		end

		local tabsStartX = if isConsole then (BUMPER_W + TAB_GAP) else 0
		local tabsAvailW = if isConsole then (TOTAL_BAR_W - (BUMPER_W * 2) - (TAB_GAP * 2)) else TOTAL_BAR_W
		local rightLimitX = if isConsole then (TOTAL_BAR_W - BUMPER_W - TAB_GAP) else TOTAL_BAR_W
		local dynBtnW = math.floor((tabsAvailW - (#TAB_DEFS - 1) * TAB_GAP) / #TAB_DEFS)

		for index, def in ipairs(TAB_DEFS) do
			local ref = tabRefs[def.id]
			if ref then
				local xOffset = tabsStartX + (index - 1) * (dynBtnW + TAB_GAP)
				local btnW = if index == #TAB_DEFS then (rightLimitX - xOffset) else dynBtnW
				ref.btn.Size = UDim2.fromOffset(btnW, 44)
				ref.btn.Position = UDim2.fromOffset(xOffset, 0)
			end
		end
	end
	player:GetAttributeChangedSignal("ActiveInputPlatform"):Connect(function()
		if refreshBumperHintsVisibility then
			refreshBumperHintsVisibility()
		end
	end)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		if refreshBumperHintsVisibility then
			refreshBumperHintsVisibility()
		end
	end)
	refreshBumperHintsVisibility()
end

local function refreshTabNotificationDots()
	local cash = getPlayerCash()
	local cores = getPlayerCores()

	local canBuyWeapon = false
	for _, w in ipairs(WEAPON_ITEMS) do
		if (w.cost > 0 or w.coreCost > 0) and not isWeaponUnlocked(w.id) and cash >= w.cost and cores >= w.coreCost then
			canBuyWeapon = true
			break
		end
	end
	if tabRefs.Weapons then
		tabRefs.Weapons.dot.Visible = canBuyWeapon
	end

	local canBuyVest = (computeRecommendedArmorVestId() ~= nil)
	if tabRefs.Vests then
		tabRefs.Vests.dot.Visible = canBuyVest
	end

	local canBuyUpgrade = false
	for _, track in ipairs(UPGRADE_TRACKS) do
		local lvl = getUpgradeLevel(track.id)
		local cost = getUpgradeNextCost(track.id, lvl)
		local coreCost = getUpgradeNextCoreCost(track.id, lvl)
		if cost and cost > 0 and lvl < MAX_UPGRADE_LEVEL and cash >= cost and cores >= coreCost then
			canBuyUpgrade = true
			break
		end
	end
	if tabRefs.Upgrades then
		tabRefs.Upgrades.dot.Visible = canBuyUpgrade
	end

	local canBuyVehicle = false
	for _, v in ipairs(VEHICLE_CLASSES) do
		if (v.price > 0 or v.coreCost > 0) and not isVehicleUnlocked(v.id) and cash >= v.price and cores >= v.coreCost then
			canBuyVehicle = true
			break
		end
	end
	if tabRefs.Vehicles then
		tabRefs.Vehicles.dot.Visible = canBuyVehicle
	end

	if tabRefs.VIP then
		tabRefs.VIP.dot.Visible = false
	end
end

local FilterBars: {
	weapons: Frame,
	vests: Frame,
	upgrades: Frame,
	vehicles: Frame,
	customize: Frame,
	vip: Frame,
} = {} :: any
local weaponsPage: ScrollingFrame
local vestsPage: ScrollingFrame
local upgradesPage: ScrollingFrame
local vehiclesPage: ScrollingFrame
local customizePage: ScrollingFrame
local vipPage: ScrollingFrame
do
	local PAGE_TOP = 174
	local PAGE_H = 492
	local function makeScrollPage(name: string, visible: boolean, topOffset: number?, heightOverride: number?): ScrollingFrame
		local sf = Instance.new("ScrollingFrame")
		sf.Name = name
		sf.Size = UDim2.fromOffset(LEFT_W, heightOverride or PAGE_H)
		sf.Position = UDim2.fromOffset(16, topOffset or PAGE_TOP)
		sf.BackgroundColor3 = Color3.fromRGB(14, 18, 26)
		sf.BackgroundTransparency = 0.0
		sf.BorderSizePixel = 0
		sf.ScrollBarThickness = 5
		sf.ScrollBarImageColor3 = Color3.fromRGB(82, 98, 122)
		sf.AutomaticCanvasSize = Enum.AutomaticSize.Y
		sf.CanvasSize = UDim2.fromOffset(0, 0)
		sf.Selectable = false
		sf.Visible = visible
		sf.ZIndex = 5
		sf.Parent = modal
		addCorner(sf, 9)
		addStroke(sf, THEME.BorderMuted, 1.0, 0.0)
		return sf
	end

	local function makeFilterBarContainer(name: string, visible: boolean): Frame
		local bar = Instance.new("Frame")
		bar.Name = name
		bar.Size = UDim2.fromOffset(LEFT_W, 34)
		bar.Position = UDim2.fromOffset(16, 132)
		bar.BackgroundTransparency = 1
		bar.Visible = visible
		bar.ZIndex = 6
		bar.Parent = modal
		return bar
	end

	FilterBars.weapons = makeFilterBarContainer("WeaponsFilterBar", true)
	FilterBars.vests = makeFilterBarContainer("VestsFilterBar", false)
	FilterBars.upgrades = makeFilterBarContainer("UpgradesFilterBar", false)
	FilterBars.vehicles = makeFilterBarContainer("VehiclesFilterBar", false)
	FilterBars.customize = makeFilterBarContainer("CustomizeFilterBar", false)
	FilterBars.vip = makeFilterBarContainer("VipFilterBar", false)

	weaponsPage = makeScrollPage("WeaponsPage", true)
	vestsPage = makeScrollPage("VestsPage", false)
	upgradesPage = makeScrollPage("UpgradesPage", false)
	vehiclesPage = makeScrollPage("VehiclesPage", false)
	customizePage = makeScrollPage("CustomizePage", false)
	vipPage = makeScrollPage("VipPage", false)
end

--------------------------------------------------------------------------------
-- 8. Right Panel: High-Contrast 3D Showroom + Stat Inspector + Full-Width CTA
--------------------------------------------------------------------------------
type StatGraphRow = {
	nameLabel: TextLabel,
	compareBar: Frame,
	baseBar: Frame,
	deltaBar: Frame,
	valLabel: TextLabel,
}
local statGraphs: { [number]: StatGraphRow } = {}

local viewport: ViewportFrame
local vpCam: Camera
local vpWorld: WorldModel
local previewCategoryStroke: UIStroke
local previewCategoryLbl: TextLabel
local previewItemTitle: TextLabel
local previewRoleSubtitle: TextLabel
local actionBtn: TextButton
local actionBtnHighlight: InteractiveHighlightHandle
do
	local studioLightRig: Model
	local previewCategoryPill: Frame
	local showroomCard = Instance.new("Frame")
	showroomCard.Name = "Showroom3DCard"
	showroomCard.Size = UDim2.fromOffset(RIGHT_W, 534)
	showroomCard.Position = UDim2.fromOffset(676, 132)
	showroomCard.ZIndex = 5
	showroomCard.Parent = modal
	styleTacticalPanel(showroomCard, THEME.BorderMuted, {
		cornerRadius = 10,
		transparency = 0.0,
		spine = false,
		corners = false,
		bgColor = THEME.ShowroomBg,
		borderColor = Color3.fromRGB(38, 49, 66),
		borderThickness = 1.0,
	})

	viewport = Instance.new("ViewportFrame")
	viewport.Name = "Vehicle3DViewport"
	viewport.Size = UDim2.new(1, -24, 0, 232)
	viewport.Position = UDim2.fromOffset(12, 12)
	viewport.BackgroundColor3 = Color3.fromRGB(12, 16, 23)
	viewport.Ambient = Color3.fromRGB(170, 178, 192)
	viewport.LightColor = Color3.fromRGB(250, 252, 255)
	viewport.LightDirection = Vector3.new(-0.55, -0.90, -0.65)
	viewport.Active = true
	viewport.ZIndex = 6
	viewport.Parent = showroomCard
	addCorner(viewport, 8)
	addStroke(viewport, THEME.ThumbBorder, 1.0, 0.0)

	vpCam = Instance.new("Camera")
	vpCam.FieldOfView = 35
	vpCam.Parent = viewport
	viewport.CurrentCamera = vpCam

	vpWorld = Instance.new("WorldModel")
	vpWorld.Parent = viewport

	studioLightRig = Instance.new("Model")
	studioLightRig.Name = "StudioThreePointRig"
	studioLightRig.Parent = vpWorld
	do
		local function addStudioEmitter(name: string, pos: Vector3, col: Color3, brightness: number, range: number)
			local node = Instance.new("Part")
			node.Name = name
			node.Size = Vector3.new(0.2, 0.2, 0.2)
			node.Position = pos
			node.Transparency = 1
			node.Anchored = true
			node.CanCollide = false
			node.CastShadow = false
			node.Parent = studioLightRig

			local pl = Instance.new("PointLight")
			pl.Name = name .. "_Light"
			pl.Color = col
			pl.Brightness = brightness
			pl.Range = range
			pl.Shadows = false
			pl.Parent = node
		end
		addStudioEmitter("StudioKeyLight", Vector3.new(10, 12, -10), Color3.fromRGB(255, 251, 246), 2.10, 48)
		addStudioEmitter("StudioFillLight", Vector3.new(-12, 6, -8), Color3.fromRGB(224, 232, 246), 1.35, 42)
		addStudioEmitter("StudioRimLight", Vector3.new(0, 10, 14), Color3.fromRGB(238, 244, 255), 1.50, 44)
	end

	previewCategoryPill = Instance.new("Frame")
	previewCategoryPill.Name = "PreviewCategoryPill"
	previewCategoryPill.Size = UDim2.fromOffset(0, 22)
	previewCategoryPill.AutomaticSize = Enum.AutomaticSize.X
	previewCategoryPill.Position = UDim2.fromOffset(10, 10)
	previewCategoryPill.BackgroundColor3 = THEME.HeaderBg
	previewCategoryPill.BackgroundTransparency = 0.08
	previewCategoryPill.BorderSizePixel = 0
	previewCategoryPill.ZIndex = 9
	previewCategoryPill.Parent = viewport
	addCorner(previewCategoryPill, 5)
	previewCategoryStroke = addStroke(previewCategoryPill, THEME.WalletBorder, 1.0, 0.0)
	do
		local pcPad = Instance.new("UIPadding")
		pcPad.PaddingLeft = UDim.new(0, 8)
		pcPad.PaddingRight = UDim.new(0, 8)
		pcPad.Parent = previewCategoryPill
	end

	previewCategoryLbl = Instance.new("TextLabel")
	previewCategoryLbl.Size = UDim2.fromOffset(0, 22)
	previewCategoryLbl.AutomaticSize = Enum.AutomaticSize.X
	previewCategoryLbl.BackgroundTransparency = 1
	previewCategoryLbl.Font = Enum.Font.GothamBlack
	previewCategoryLbl.Text = "EQUIPPED"
	previewCategoryLbl.TextSize = 11
	previewCategoryLbl.TextColor3 = THEME.TextOwned
	previewCategoryLbl.ZIndex = 10
	previewCategoryLbl.Parent = previewCategoryPill

	local dragHintLbl = Instance.new("TextLabel")
	dragHintLbl.Name = "Spin3DHintPill"
	dragHintLbl.Size = UDim2.fromOffset(78, 20)
	dragHintLbl.Position = UDim2.new(1, -88, 1, -28)
	dragHintLbl.BackgroundColor3 = THEME.HeaderBg
	dragHintLbl.BackgroundTransparency = 0.14
	dragHintLbl.BorderSizePixel = 0
	dragHintLbl.Font = Enum.Font.GothamBold
	dragHintLbl.Text = "DRAG 3D"
	dragHintLbl.TextSize = 11
	dragHintLbl.TextColor3 = THEME.TextSecondary
	dragHintLbl.ZIndex = 9
	dragHintLbl.Parent = viewport
	addCorner(dragHintLbl, 4)
	addStroke(dragHintLbl, THEME.BorderMuted, 1.0, 0.25)

	previewItemTitle = Instance.new("TextLabel")
	previewItemTitle.Name = "PreviewCarTitle"
	previewItemTitle.Size = UDim2.new(1, -28, 0, 24)
	previewItemTitle.Position = UDim2.fromOffset(14, 254)
	previewItemTitle.BackgroundTransparency = 1
	previewItemTitle.Font = Enum.Font.GothamBlack
	previewItemTitle.Text = "DEFENDER TACTICAL PISTOL"
	previewItemTitle.TextSize = 19
	previewItemTitle.TextTruncate = Enum.TextTruncate.AtEnd
	previewItemTitle.TextColor3 = THEME.TextPrimary
	previewItemTitle.TextXAlignment = Enum.TextXAlignment.Left
	previewItemTitle.ZIndex = 6
	previewItemTitle.Parent = showroomCard

	previewRoleSubtitle = Instance.new("TextLabel")
	previewRoleSubtitle.Name = "PreviewRoleSubtitle"
	previewRoleSubtitle.Size = UDim2.new(1, -28, 0, 34)
	previewRoleSubtitle.Position = UDim2.fromOffset(14, 279)
	previewRoleSubtitle.BackgroundTransparency = 1
	previewRoleSubtitle.Font = Enum.Font.GothamMedium
	previewRoleSubtitle.Text = "Pinpoint zero-recoil starter blaster"
	previewRoleSubtitle.TextSize = 13
	previewRoleSubtitle.TextWrapped = true
	previewRoleSubtitle.TextTruncate = Enum.TextTruncate.AtEnd
	previewRoleSubtitle.TextColor3 = THEME.TextSecondary
	previewRoleSubtitle.TextXAlignment = Enum.TextXAlignment.Left
	previewRoleSubtitle.TextYAlignment = Enum.TextYAlignment.Top
	previewRoleSubtitle.ZIndex = 6
	previewRoleSubtitle.Parent = showroomCard

	local divider = Instance.new("Frame")
	divider.Size = UDim2.new(1, -28, 0, 1)
	divider.Position = UDim2.fromOffset(14, 319)
	divider.BackgroundColor3 = THEME.BorderMuted
	divider.BackgroundTransparency = 0.0
	divider.BorderSizePixel = 0
	divider.ZIndex = 6
	divider.Parent = showroomCard

	local DEFAULT_STAT_LABELS = { "DAMAGE", "FIRE SPEED", "RANGE", "HANDLING" }
	for idx = 1, 4 do
		local yPos = 327 + (idx - 1) * 33

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromOffset(150, 16)
		lbl.Position = UDim2.fromOffset(14, yPos)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.GothamBold
		lbl.Text = DEFAULT_STAT_LABELS[idx]
		lbl.TextSize = 12
		lbl.TextTruncate = Enum.TextTruncate.AtEnd
		lbl.TextColor3 = THEME.TextSecondary
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.ZIndex = 6
		lbl.Parent = showroomCard

		local valLbl = Instance.new("TextLabel")
		valLbl.Size = UDim2.fromOffset(244, 16)
		valLbl.Position = UDim2.new(1, -258, 0, yPos)
		valLbl.BackgroundTransparency = 1
		valLbl.Font = Enum.Font.GothamBlack
		valLbl.Text = ""
		valLbl.TextSize = 13
		valLbl.TextTruncate = Enum.TextTruncate.AtEnd
		valLbl.TextColor3 = THEME.TextPrimary
		valLbl.TextXAlignment = Enum.TextXAlignment.Right
		valLbl.ZIndex = 6
		valLbl.Parent = showroomCard

		local trackBg = Instance.new("Frame")
		trackBg.Size = UDim2.new(1, -28, 0, 7)
		trackBg.Position = UDim2.fromOffset(14, yPos + 18)
		trackBg.BackgroundColor3 = THEME.StatTrack
		trackBg.BorderSizePixel = 0
		trackBg.ClipsDescendants = true
		trackBg.ZIndex = 6
		trackBg.Parent = showroomCard
		addCorner(trackBg, 4)

		local compareFill = Instance.new("Frame")
		compareFill.Name = "EquippedBaselineFill"
		compareFill.Size = UDim2.fromScale(0.0, 1)
		compareFill.BackgroundColor3 = Color3.fromRGB(71, 85, 105)
		compareFill.BackgroundTransparency = 0.40
		compareFill.BorderSizePixel = 0
		compareFill.ZIndex = 7
		compareFill.Parent = trackBg
		addCorner(compareFill, 4)

		local deltaFill = Instance.new("Frame")
		deltaFill.Name = "UpgradeDeltaFill"
		deltaFill.Size = UDim2.fromScale(0.45, 1)
		deltaFill.BackgroundColor3 = SEMANTIC.Emerald
		deltaFill.BorderSizePixel = 0
		deltaFill.ZIndex = 8
		deltaFill.Parent = trackBg
		addCorner(deltaFill, 4)

		local baseFill = Instance.new("Frame")
		baseFill.Name = "BaseStatFill"
		baseFill.Size = UDim2.fromScale(0.40, 1)
		baseFill.BackgroundColor3 = THEME.TextPrimary
		baseFill.BorderSizePixel = 0
		baseFill.ZIndex = 9
		baseFill.Parent = trackBg
		addCorner(baseFill, 4)

		statGraphs[idx] = {
			nameLabel = lbl,
			compareBar = compareFill,
			baseBar = baseFill,
			deltaBar = deltaFill,
			valLabel = valLbl,
		}
	end

	actionBtn = Instance.new("TextButton")
	actionBtn.Name = "ActionBtn"
	actionBtn.Size = UDim2.new(1, -24, 0, 52)
	actionBtn.Position = UDim2.new(0, 12, 1, -64)
	actionBtn.BackgroundColor3 = SEMANTIC.Gold
	actionBtn.AutoButtonColor = true
	actionBtn.Font = Enum.Font.GothamBlack
	actionBtn.Text = "EQUIP WEAPON"
	actionBtn.TextSize = 17
	actionBtn.TextScaled = true
	actionBtn.TextWrapped = false
	actionBtn.TextColor3 = THEME.DarkInk
	actionBtn.ZIndex = 7
	actionBtn.Parent = showroomCard
	addCorner(actionBtn, 8)
	do
		local actConstraint = Instance.new("UITextSizeConstraint")
		actConstraint.MinTextSize = 13
		actConstraint.MaxTextSize = 18
		actConstraint.Parent = actionBtn
		local actPad = Instance.new("UIPadding")
		actPad.PaddingLeft = UDim.new(0, 12)
		actPad.PaddingRight = UDim.new(0, 12)
		actPad.PaddingTop = UDim.new(0, 10)
		actPad.PaddingBottom = UDim.new(0, 10)
		actPad.Parent = actionBtn
	end
	local actionBtnStroke = addStroke(actionBtn, THEME.ExoticGoldBright, 1.5, 0.0)
	actionBtnHighlight = wireInteractiveHighlight(actionBtn, actionBtnStroke, THEME.TextPrimary, nil, nil)
end

--------------------------------------------------------------------------------
-- 9. 3D Showroom Builders:
--    A) 24-Weapon Shared Attachment Builder (`Weapon_PlasmaDiscThrower` & `Weapon_ThermalBeamLance`)
--    B) 10-Vest 3D Tactical Armor Diorama (`Gear_TacticalKevlarVest` & `Gear_ExoShieldReactorVest`)
--    C) 24-Vehicle Fleet + 10 Special/VIP Combat Vehicles (`ValkyrieBuggy` -> `CarBody_ArmoredReconBuggy`)
--    D) Bespoke 3D Tech & VIP Dioramas
--------------------------------------------------------------------------------
local activePreviewModel: Model? = nil
local activePreviewSignature = ""
local previewCamDistance = 18.5
local previewCamHeight = 5.6
local previewLookTarget = Vector3.new(0, 0.9, 0)
local turntableYaw = 58.0
local isDraggingViewport = false
local lastDragX = 0

viewport.InputBegan:Connect(function(inp: InputObject)
	if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
		isDraggingViewport = true
		lastDragX = inp.Position.X
	end
end)
UserInputService.InputEnded:Connect(function(inp: InputObject)
	if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
		isDraggingViewport = false
	end
end)
UserInputService.InputChanged:Connect(function(inp: InputObject)
	if isDraggingViewport and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
		local dx = inp.Position.X - lastDragX
		lastDragX = inp.Position.X
		turntableYaw = (turntableYaw - dx * 0.55) % 360
	end
end)

local build3DWeaponShowcaseModel: (w: WeaponCardInfo, includePedestal: boolean) -> Model
local build3DArmorVestShowcaseModel: (v: ArmorVestCardInfo, includePedestal: boolean) -> Model
local build3DDioramaShowcaseModel: (dioramaId: string, includePedestal: boolean) -> Model
local build3DVehicleOrExoticModel: (v: VehicleCardInfo, applyPlayerCustom: boolean, engVis: number, armVis: number, nitVis: number, plwVis: number, magVis: number) -> Model?
local getOrBuildCachedVehicleRowThumbTemplate: (v: VehicleCardInfo) -> Model?
local cachedVehicleRowThumbTemplates: { [string]: Model } = {}
local cachedVehicleRowThumbExtents: { [string]: Vector3 } = {}
local applyCustomizationToPreviewModel: (Model) -> ()
local refreshShowroomPanel: () -> ()
local switchTabRef: ((TabId) -> ())? = nil
local closeGarageModalRef: (() -> ())? = nil

local function stripRolePrefix(rawText: string): string
	local cleaned = string.gsub(rawText, "^BEST VS:%s*", "VS ")
	cleaned = string.gsub(cleaned, "^HOW IT HELPS:%s*", "")
	cleaned = string.gsub(cleaned, "%s*//%s*", " - ")
	return cleaned
end

local THUMBNAIL_SIGNATURE_COLORS: { [string]: Color3 } = {
	Compact = Color3.fromRGB(206, 44, 52),
	Sedan = Color3.fromRGB(52, 134, 232),
	Muscle = Color3.fromRGB(214, 48, 58),
	Rally = Color3.fromRGB(48, 198, 236),
	SUV = Color3.fromRGB(52, 168, 124),
	Pickup = Color3.fromRGB(218, 108, 44),
	Sports = Color3.fromRGB(132, 68, 236),
	Van = Color3.fromRGB(148, 164, 186),
	MonsterTruck = Color3.fromRGB(84, 168, 242),
	SemiTruck = Color3.fromRGB(168, 36, 48),
	DumpTruck = Color3.fromRGB(232, 168, 36),
	Bulldozer = Color3.fromRGB(236, 178, 38),
	WreckerCrane = Color3.fromRGB(82, 104, 132),
	ApexLeviathan = Color3.fromRGB(44, 54, 72),
	ValkyrieBuggy = Color3.fromRGB(46, 84, 66),
	InterceptorAPC = Color3.fromRGB(42, 62, 88),
	CryoHalftrack = Color3.fromRGB(54, 128, 178),
	RailgunTank = Color3.fromRGB(36, 50, 70),
	CyberHover = Color3.fromRGB(24, 42, 66),
	PhantomBuggy = Color3.fromRGB(22, 24, 34),
	GoldenDozer = Color3.fromRGB(255, 205, 46),
	NebulaHypercar = Color3.fromRGB(24, 34, 68),
	AlienMechAPC = Color3.fromRGB(24, 34, 48),
	OverlordCrawler = Color3.fromRGB(34, 24, 52),
}

do
local BUILD_FALLBACK_ARCHETYPES: { [string]: string } = {
	Rally = "Compact",
	Van = "SUV",
	SemiTruck = "Pickup",
	DumpTruck = "MonsterTruck",
	WreckerCrane = "MonsterTruck",
	ApexLeviathan = "Bulldozer",
	ValkyrieBuggy = "Rally",
	InterceptorAPC = "Pickup",
	CryoHalftrack = "MonsterTruck",
	RailgunTank = "Bulldozer",
	CyberHover = "Sports",
	PhantomBuggy = "Rally",
	GoldenDozer = "Bulldozer",
	NebulaHypercar = "Sports",
	AlienMechAPC = "ApexLeviathan",
	OverlordCrawler = "ApexLeviathan",
}

local function scaleTo5VisualTier(lvl: number): number
	if lvl <= 1 then
		return 1
	end
	return math.clamp(1 + math.ceil(((lvl - 1) / math.max(1, MAX_UPGRADE_LEVEL - 1)) * 4), 2, 5)
end

local function makeAnchoredPreviewPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	col: Color3,
	mat: Enum.Material,
	shape: Enum.PartType?,
	refl: number?,
	transp: number?
): Part
	local p = Instance.new("Part")
	p.Name = name
	if shape then
		p.Shape = shape
	end
	p.Size = size
	p.CFrame = cf
	p.Color = col
	p.Material = mat
	p.Reflectance = refl or 0
	p.Transparency = transp or 0
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = true
	p.CanCollide = false
	p.CastShadow = false
	p.Parent = parent
	return p
end

local function addTurntablePedestal(targetModel: Model, _ringColor: Color3, minDiameter: number?)
	local bboxCF, ext = targetModel:GetBoundingBox()
	local bottomY = bboxCF.Position.Y - ext.Y * 0.5 - 0.24
	local maxSpan = math.max(ext.X, ext.Z, 2.4)
	local pedDiam = math.max(minDiameter or 3.8, maxSpan * 1.16)

	makeAnchoredPreviewPart(
		targetModel,
		"ShowroomObsidianPedestal",
		Vector3.new(0.16, pedDiam, pedDiam),
		CFrame.new(bboxCF.Position.X, bottomY, bboxCF.Position.Z) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(22, 27, 36),
		Enum.Material.Metal,
		Enum.PartType.Cylinder,
		0.14
	)
	makeAnchoredPreviewPart(
		targetModel,
		"ShowroomTurntableRing",
		Vector3.new(0.05, pedDiam + 0.16, pedDiam + 0.16),
		CFrame.new(bboxCF.Position.X, bottomY - 0.01, bboxCF.Position.Z) * CFrame.Angles(0, 0, math.rad(90)),
		if activeTab == "VIP" then SEMANTIC.Gold else Color3.fromRGB(122, 134, 152),
		Enum.Material.Metal,
		Enum.PartType.Cylinder,
		0.24,
		0.15
	)
end

local sanitizedMeshTemplateCache: { [string]: Instance } = {}

type CachedShowroomEntry = {
	sig: string,
	model: Model,
	lookTarget: Vector3,
	camDistance: number,
	camHeight: number,
	lastUsedClock: number,
}
local MAX_SHOWROOM_POOL_ENTRIES = 32
local cachedShowroomPool: { [string]: CachedShowroomEntry } = {}
local cachedShowroomCount = 0

local function clearAllShowroomAndMeshCaches()
	for _, proto in pairs(sanitizedMeshTemplateCache) do
		proto:Destroy()
	end
	table.clear(sanitizedMeshTemplateCache)
	table.clear(cachedVehicleRowThumbExtents)
	if activePreviewModel then
		activePreviewModel.Parent = nil
		activePreviewModel = nil
	end
	for _, entry in pairs(cachedShowroomPool) do
		entry.model:Destroy()
	end
	table.clear(cachedShowroomPool)
	cachedShowroomCount = 0
end

local function storeShowroomPoolEntry(sig: string, model: Model, lookTarget: Vector3, camDist: number, camHeight: number)
	if cachedShowroomPool[sig] == nil then
		if cachedShowroomCount >= MAX_SHOWROOM_POOL_ENTRIES then
			local oldestKey: string? = nil
			local oldestTime = math.huge
			for k, entry in pairs(cachedShowroomPool) do
				if entry.model ~= activePreviewModel and entry.lastUsedClock < oldestTime then
					oldestTime = entry.lastUsedClock
					oldestKey = k
				end
			end
			if oldestKey then
				local evicted = cachedShowroomPool[oldestKey]
				cachedShowroomPool[oldestKey] = nil
				cachedShowroomCount = math.max(0, cachedShowroomCount - 1)
				if evicted and evicted.model ~= activePreviewModel then
					evicted.model:Destroy()
				end
			end
		end
		cachedShowroomCount += 1
	end
	cachedShowroomPool[sig] = {
		sig = sig,
		model = model,
		lookTarget = lookTarget,
		camDistance = camDist,
		camHeight = camHeight,
		lastUsedClock = os.clock(),
	}
end

local function sanitizeTemplateHierarchyOnce(rootInst: Instance)
	local stack: { Instance } = { rootInst }
	local top = 1
	while top > 0 do
		local node = stack[top]
		stack[top] = nil :: any
		top -= 1
		if node:IsA("BasePart") then
			node.Anchored = true
			node.CanCollide = false
			node.CastShadow = false
		elseif
			node ~= rootInst
			and (
				node:IsA("Script")
				or node:IsA("LocalScript")
				or node:IsA("ProximityPrompt")
				or node:IsA("Weld")
				or node:IsA("WeldConstraint")
			)
		then
			node:Destroy()
			continue
		end
		for _, ch in ipairs(node:GetChildren()) do
			top += 1
			stack[top] = ch
		end
	end
end

local function cloneSanitizedTemplate(templateName: string): Instance?
	local cachedProto = sanitizedMeshTemplateCache[templateName]
	if cachedProto then
		return cachedProto:Clone()
	end
	local folder = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local tpl = if folder then folder:FindFirstChild(templateName) else nil
	if not tpl then
		return nil
	end
	local proto = tpl:Clone()
	sanitizeTemplateHierarchyOnce(proto)
	sanitizedMeshTemplateCache[templateName] = proto
	return proto:Clone()
end

local function resolveBestWeaponTemplateName(w: WeaponCardInfo): string?
	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	if not meshTemplates then
		return nil
	end
	if meshTemplates:FindFirstChild(w.meshTemplate) then
		return w.meshTemplate
	end
	for _, candidateName in ipairs(w.preferredMeshCandidates) do
		if meshTemplates:FindFirstChild(candidateName) then
			return candidateName
		end
	end
	return nil
end

-- Shared 24-Style 3D Weapon Attachment Builder (Matches First-Person Viewmodel 1:1!)
local function attach3DWeaponAttachmentsToShowcaseModel(weaponModel: Model, w: WeaponCardInfo)
	local bboxCF, ext = weaponModel:GetBoundingBox()
	local isZLong = (ext.Z >= ext.X)
	local basisCF = if isZLong
		then CFrame.new(bboxCF.Position)
		else (CFrame.new(bboxCF.Position) * CFrame.Angles(0, math.rad(90), 0))
	local lenZ = math.max(ext.Z, ext.X, 1.8)
	local widX = math.min(ext.X, ext.Z)
	if widX < 0.24 then
		widX = 0.36
	end
	local hgtY = math.max(ext.Y, 0.52)
	local frontZ = -lenZ * 0.5
	local topY = hgtY * 0.42
	local botY = -hgtY * 0.34

	local style = w.attachmentStyle
	local accent = w.accentColor
	local bolt = w.boltColor
	local darkMetal = Color3.fromRGB(22, 27, 36)
	local slateMetal = Color3.fromRGB(38, 48, 64)
	local goldMetal = Color3.fromRGB(248, 200, 46)

	local function partAt(name: string, sz: Vector3, localOffset: CFrame, col: Color3, mat: Enum.Material, shape: Enum.PartType?, refl: number?, transp: number?)
		return makeAnchoredPreviewPart(weaponModel, name, sz, basisCF * localOffset, col, mat, shape, refl, transp)
	end

	partAt("SignatureOpticRail", Vector3.new(math.max(0.07, widX * 0.24), 0.06, lenZ * 0.52), CFrame.new(0, topY * 0.65, -lenZ * 0.04), accent, Enum.Material.Neon)

	if style == "TacticalLaserSidearm" then
		partAt("UnderbarrelLaserBox", Vector3.new(widX * 0.46, 0.14, lenZ * 0.30), CFrame.new(0, botY * 0.55, frontZ + lenZ * 0.22), darkMetal, Enum.Material.Metal, nil, 0.18)
		partAt("LaserLens", Vector3.new(0.08, 0.07, 0.07), CFrame.new(0, botY * 0.55, frontZ + 0.04) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		partAt("MicroReflexHood", Vector3.new(widX * 0.44, 0.13, 0.20), CFrame.new(0, topY + 0.07, 0.06), slateMetal, Enum.Material.Metal, nil, 0.18)
	elseif style == "AkimboTwinBarrel" then
		local twinOffset = widX * 1.35 + 0.28
		partAt("TwinAkimboReceiver", Vector3.new(widX * 0.88, hgtY * 0.56, lenZ * 0.92), CFrame.new(-twinOffset, 0.05, 0), w.receiverColor, Enum.Material.Metal, nil, 0.22)
		partAt("TwinAkimboGrip", Vector3.new(widX * 0.62, hgtY * 0.58, 0.30), CFrame.new(-twinOffset, botY - 0.10, lenZ * 0.24) * CFrame.Angles(math.rad(-16), 0, 0), darkMetal, Enum.Material.SmoothPlastic)
		for _, xPos in ipairs({ 0, -twinOffset }) do
			partAt("ShockMuzzleNode", Vector3.new(0.14, 0.15, 0.15), CFrame.new(xPos, 0.08, frontZ - 0.06) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
			partAt("ShockSideCoil", Vector3.new(lenZ * 0.44, 0.08, 0.08), CFrame.new(xPos + widX * 0.52, 0.06, -0.10) * CFrame.Angles(0, math.rad(90), 0), bolt, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
	elseif style == "CompactSuppressorSMG" then
		partAt("TacticalSuppressor", Vector3.new(0.68, 0.24, 0.24), CFrame.new(0, 0.08, frontZ - 0.30) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.16)
		partAt("SuppressorCollar", Vector3.new(0.07, 0.26, 0.26), CFrame.new(0, 0.08, frontZ - 0.04) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		partAt("AngledForegrip", Vector3.new(0.14, 0.36, 0.18), CFrame.new(0, botY - 0.08, -lenZ * 0.16) * CFrame.Angles(math.rad(24), 0, 0), darkMetal, Enum.Material.SmoothPlastic)
		partAt("SidePowerCell", Vector3.new(0.32, 0.12, 0.22), CFrame.new(widX * 0.72, 0, -0.05), accent, Enum.Material.Neon)
	elseif style == "BreacherPump" then
		partAt("HeavyPumpSlide", Vector3.new(widX * 1.12, 0.22, lenZ * 0.32), CFrame.new(0, botY * 0.55, -lenZ * 0.16), slateMetal, Enum.Material.Metal, nil, 0.14)
		partAt("TriChokeMuzzle", Vector3.new(widX * 1.18, 0.28, 0.26), CFrame.new(0, 0.08, frontZ - 0.10), darkMetal, Enum.Material.Metal, nil, 0.22)
		for sIdx = 1, 4 do
			partAt("ShellSaddle_" .. tostring(sIdx), Vector3.new(0.20, 0.075, 0.075), CFrame.new(widX * 0.58, 0.06, 0.24 - (sIdx - 1) * 0.13) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
	elseif style == "MarksmanACOGBarrel" then
		partAt("ACOGScopeTube", Vector3.new(0.66, 0.21, 0.21), CFrame.new(0, topY + 0.13, -0.02) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.20)
		partAt("ACOGFiberOptic", Vector3.new(0.05, 0.045, 0.42), CFrame.new(0, topY + 0.25, -0.02), accent, Enum.Material.Neon)
		partAt("FlutedMarksmanBarrel", Vector3.new(0.56, 0.13, 0.13), CFrame.new(0, 0.08, frontZ - 0.25) * CFrame.Angles(0, math.rad(90), 0), slateMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.24)
		for _, side in ipairs({ -1, 1 }) do
			partAt("FoldedBipod", Vector3.new(0.52, 0.07, 0.07), CFrame.new(side * widX * 0.48, botY * 0.70, frontZ + 0.34) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
	elseif style == "EMPArcDisruptorCoils" or w.id == "EMPStunCarbine" then
		for cIdx = 1, 3 do
			partAt("EMPDisruptorRing_" .. tostring(cIdx), Vector3.new(0.06, 0.36, 0.36), CFrame.new(0, 0.08, frontZ + 0.28 - (cIdx - 1) * 0.20) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
		for _, side in ipairs({ -1, 1 }) do
			partAt("EMPCapacitorPod", Vector3.new(0.10, 0.14, lenZ * 0.42), CFrame.new(side * (widX * 0.64), 0.06, -0.10), bolt, Enum.Material.Neon)
		end
	elseif style == "HoloTacticalAR" then
		partAt("BoxedHoloSight", Vector3.new(0.22, 0.21, 0.30), CFrame.new(0, topY + 0.12, 0.02), slateMetal, Enum.Material.Metal, nil, 0.16, 0.15)
		for _, side in ipairs({ -1, 1 }) do
			partAt("CryoCoolantTube", Vector3.new(lenZ * 0.52, 0.09, 0.09), CFrame.new(side * widX * 0.62, 0.02, -0.14) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
	elseif style == "CorrosiveBioCanister" or w.id == "AcidBioRifle" then
		for _, side in ipairs({ -1, 1 }) do
			partAt("BioAcidVial", Vector3.new(lenZ * 0.42, 0.24, 0.24), CFrame.new(side * (widX * 0.66 + 0.06), -0.04, -0.06) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(142, 255, 54), Enum.Material.Neon, Enum.PartType.Cylinder)
			partAt("BioVialCollar", Vector3.new(0.08, 0.27, 0.27), CFrame.new(side * (widX * 0.66 + 0.06), -0.04, -0.06) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		partAt("AcidAtomizerNozzle", Vector3.new(0.24, 0.30, 0.30), CFrame.new(0, 0.08, frontZ - 0.10) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
	elseif style == "CryoFrostCanister" then
		for _, side in ipairs({ -1, 1 }) do
			partAt("LiquidNitrogenTank", Vector3.new(lenZ * 0.44, 0.28, 0.28), CFrame.new(side * (widX * 0.68 + 0.08), -0.04, -0.05) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(115, 232, 255), Enum.Material.Neon, Enum.PartType.Cylinder)
			partAt("CryoClampBand", Vector3.new(0.10, 0.31, 0.31), CFrame.new(side * (widX * 0.68 + 0.08), -0.04, -0.05) * CFrame.Angles(0, math.rad(90), 0), slateMetal, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		partAt("FrostNozzleBell", Vector3.new(0.28, 0.40, 0.40), CFrame.new(0, 0.08, frontZ - 0.12) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Glass, Enum.PartType.Cylinder, 0.2, 0.18)
	elseif style == "OverchargedPlasmaCoils" then
		for cIdx = 1, 4 do
			partAt("AmberPlasmaCoil_" .. tostring(cIdx), Vector3.new(0.08, hgtY * 0.62, hgtY * 0.62), CFrame.new(0, 0.06, 0.20 - (cIdx - 1) * (lenZ * 0.18)) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
		partAt("HeavyTopCarryBar", Vector3.new(0.12, 0.09, lenZ * 0.42), CFrame.new(0, topY + 0.15, 0.05), darkMetal, Enum.Material.Metal)
	elseif style == "IncendiaryFuelTorch" then
		for _, disp in ipairs(weaponModel:GetChildren()) do
			if disp:IsA("BasePart") and disp.Name ~= "SignatureOpticRail" then
				disp.Color = Color3.fromRGB(76, 38, 26)
			end
		end
		for _, side in ipairs({ -1, 1 }) do
			partAt("OrangePromethiumTank", Vector3.new(lenZ * 0.48, 0.30, 0.30), CFrame.new(side * (widX * 0.70 + 0.08), -0.06, -0.02) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(255, 96, 24), Enum.Material.Neon, Enum.PartType.Cylinder)
			partAt("PromethiumCap", Vector3.new(0.09, 0.32, 0.32), CFrame.new(side * (widX * 0.70 + 0.08), -0.06, -0.02 - lenZ * 0.24) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		partAt("PilotIgniterCage", Vector3.new(0.16, 0.16, 0.16), CFrame.new(0, -0.08, frontZ - 0.16), Color3.fromRGB(255, 200, 56), Enum.Material.Neon, Enum.PartType.Ball)
	elseif style == "SpinningPlasmaDiscRail" or w.id == "PlasmaDiscThrower" then
		partAt("ChamberedPlasmaDisc", Vector3.new(0.06, 0.68, 0.68), CFrame.new(0, 0.10, frontZ - 0.08) * CFrame.Angles(0, 0, math.rad(90)), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		partAt("DiscHubCore", Vector3.new(0.09, 0.26, 0.26), CFrame.new(0, 0.10, frontZ - 0.08) * CFrame.Angles(0, 0, math.rad(90)), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.28)
		for _, side in ipairs({ -1, 1 }) do
			partAt("MagneticDiscGuideArm", Vector3.new(0.09, 0.12, lenZ * 0.56), CFrame.new(side * (widX * 0.68 + 0.08), 0.10, frontZ + lenZ * 0.20), slateMetal, Enum.Material.Metal, nil, 0.24)
		end
		partAt("DorsalDiscMagazine", Vector3.new(0.10, 0.46, 0.46), CFrame.new(0, topY + 0.08, 0.08) * CFrame.Angles(0, 0, math.rad(90)), bolt, Enum.Material.Neon, Enum.PartType.Cylinder, 0, 0.16)
	elseif style == "TriProngTeslaEmitter" then
		for pIdx = 1, 3 do
			local ang = (pIdx - 1) * ((math.pi * 2) / 3) - math.pi * 0.5
			partAt(
				"TeslaTuningProng_" .. tostring(pIdx),
				Vector3.new(0.075, 0.075, 0.62),
				CFrame.new(math.cos(ang) * 0.22, 0.08 + math.sin(ang) * 0.22, frontZ - 0.18),
				accent,
				Enum.Material.Neon
			)
		end
		partAt("TeslaArcCore", Vector3.new(0.22, 0.22, 0.22), CFrame.new(0, 0.08, frontZ - 0.10), bolt, Enum.Material.Neon, Enum.PartType.Ball)
	elseif style == "RotarySixBarrelGatling" then
		for bIdx = 1, 6 do
			local ang = (bIdx - 1) * (math.pi / 3)
			partAt(
				"RotaryBarrel_" .. tostring(bIdx),
				Vector3.new(0.82, 0.08, 0.08),
				CFrame.new(math.cos(ang) * 0.15, 0.06 + math.sin(ang) * 0.15, frontZ - 0.18) * CFrame.Angles(0, math.rad(90), 0),
				if bIdx % 2 == 0 then accent else slateMetal,
				if bIdx % 2 == 0 then Enum.Material.Neon else Enum.Material.Metal,
				Enum.PartType.Cylinder
			)
		end
		partAt("RotaryBarrelCollar", Vector3.new(0.09, 0.44, 0.44), CFrame.new(0, 0.06, frontZ - 0.36) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder)
		partAt("UnderslungGoldDrum", Vector3.new(0.46, 0.46, 0.46), CFrame.new(0, botY - 0.12, 0.05) * CFrame.Angles(0, math.rad(90), 0), goldMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.30)
	elseif style == "QuadMissilePodRack" then
		partAt("QuadMissileBox", Vector3.new(0.58, 0.54, lenZ * 0.48), CFrame.new(0, 0.14, -lenZ * 0.10), Color3.fromRGB(44, 50, 60), Enum.Material.Metal, nil, 0.14)
		for _, sx in ipairs({ -0.14, 0.14 }) do
			for _, sy in ipairs({ 0.01, 0.27 }) do
				partAt("RocketWarheadTip", Vector3.new(0.18, 0.18, 0.18), CFrame.new(sx, sy, -lenZ * 0.34 - 0.05), accent, Enum.Material.Neon, Enum.PartType.Ball)
			end
		end
		partAt("SideTargetFinder", Vector3.new(0.16, 0.18, 0.42), CFrame.new(0.37, 0.16, -lenZ * 0.08), slateMetal, Enum.Material.Metal)
	elseif style == "ClusterSubmunitionDrum" or w.id == "ClusterMortarLauncher" then
		partAt("ClusterRotaryDrum", Vector3.new(0.54, 0.58, 0.58), CFrame.new(0, 0.04, 0.02) * CFrame.Angles(0, math.rad(90), 0), slateMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.22)
		for cIdx = 1, 6 do
			local ang = (cIdx - 1) * (math.pi / 3)
			partAt("SubmunitionCap_" .. tostring(cIdx), Vector3.new(0.14, 0.14, 0.14), CFrame.new(math.cos(ang) * 0.20, 0.04 + math.sin(ang) * 0.20, -0.26), accent, Enum.Material.Neon, Enum.PartType.Ball)
		end
	elseif style == "QuantumAcceleratorRails" then
		for _, side in ipairs({ -1, 1 }) do
			partAt("QuantumFloatingBlade", Vector3.new(0.075, 0.16, lenZ * 0.72), CFrame.new(side * (widX * 0.62 + 0.06), 0.08, frontZ + lenZ * 0.24), accent, Enum.Material.Neon)
		end
		for rIdx = 1, 4 do
			partAt("QuantumCapacitorRing_" .. tostring(rIdx), Vector3.new(0.07, 0.50, 0.50), CFrame.new(0, 0.08, 0.12 - (rIdx - 1) * 0.32) * CFrame.Angles(0, math.rad(90), 0), bolt, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
	elseif style == "ThermalLanceEmitter" or w.id == "ThermalBeamLance" then
		partAt("ThermalLanceEmitterRod", Vector3.new(0.82, 0.15, 0.15), CFrame.new(0, 0.08, frontZ - 0.36) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		for fIdx = 1, 3 do
			partAt("ThermalRadiatorCollar_" .. tostring(fIdx), Vector3.new(0.07, 0.42, 0.42), CFrame.new(0, 0.08, frontZ + 0.10 - (fIdx - 1) * 0.22) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(255, 142, 52), Enum.Material.Neon, Enum.PartType.Cylinder)
		end
		for _, side in ipairs({ -1, 1 }) do
			partAt("FusionHeatSinkVane", Vector3.new(0.08, 0.22, lenZ * 0.50), CFrame.new(side * (widX * 0.64 + 0.06), 0.08, -0.06), slateMetal, Enum.Material.Metal, nil, 0.24)
		end
	elseif style == "LongRangeGaussOptic" then
		partAt("DualZoomSniperScope", Vector3.new(1.06, 0.22, 0.22), CFrame.new(0, topY + 0.16, -0.04) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.24)
		partAt("ScopeObjectiveLens", Vector3.new(0.05, 0.25, 0.25), CFrame.new(0, topY + 0.16, -0.58) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		partAt("UltraLongGaussBarrel", Vector3.new(0.84, 0.125, 0.125), CFrame.new(0, 0.08, frontZ - 0.38) * CFrame.Angles(0, math.rad(90), 0), slateMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.26)
		partAt("GaussMuzzleBrake", Vector3.new(0.30, 0.18, 0.24), CFrame.new(0, 0.08, frontZ - 0.82), darkMetal, Enum.Material.Metal, nil, 0.22)
	elseif style == "SupernovaSiegeMortar" then
		partAt("SupernovaMortarBell", Vector3.new(0.42, 0.54, 0.54), CFrame.new(0, 0.10, frontZ - 0.14) * CFrame.Angles(0, math.rad(90), 0), darkMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.22)
		partAt("SupernovaInnerCore", Vector3.new(0.14, 0.46, 0.46), CFrame.new(0, 0.10, frontZ - 0.30) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		for _, side in ipairs({ -1, 1 }) do
			partAt("DorsalFusionSphere", Vector3.new(0.26, 0.26, 0.26), CFrame.new(side * (widX * 0.62), topY + 0.06, -0.10), Color3.fromRGB(255, 174, 52), Enum.Material.Neon, Enum.PartType.Ball)
		end
	elseif style == "VoidSingularityOrb" then
		partAt("VoidSingularitySphere", Vector3.new(0.38, 0.38, 0.38), CFrame.new(0, 0.16, -lenZ * 0.16), Color3.fromRGB(168, 68, 255), Enum.Material.Neon, Enum.PartType.Ball)
		partAt("VoidEventHorizonRing", Vector3.new(0.05, 0.62, 0.62), CFrame.new(0, 0.16, -lenZ * 0.16) * CFrame.Angles(math.rad(28), 0, math.rad(90)), Color3.fromRGB(228, 158, 255), Enum.Material.Neon, Enum.PartType.Cylinder, 0, 0.18)
		for _, side in ipairs({ -1, 1 }) do
			partAt("XenoContainmentRib", Vector3.new(0.07, 0.15, lenZ * 0.56), CFrame.new(side * (widX * 0.66 + 0.08), 0.12, -lenZ * 0.16), Color3.fromRGB(36, 20, 58), Enum.Material.Metal, nil, 0.26)
		end
	elseif style == "SolarGoldPrisms" then
		for _, disp in ipairs(weaponModel:GetChildren()) do
			if disp:IsA("BasePart") and disp.Name ~= "SignatureOpticRail" then
				disp.Color = goldMetal
				disp.Material = Enum.Material.Metal
				disp.Reflectance = 0.36
			end
		end
		partAt("SolarSunCore", Vector3.new(0.32, 0.32, 0.32), CFrame.new(0, 0.12, frontZ - 0.10), Color3.fromRGB(255, 240, 140), Enum.Material.Neon, Enum.PartType.Ball)
		for _, side in ipairs({ -1, 1 }) do
			for _, ySign in ipairs({ -1, 1 }) do
				partAt(
					"SolarGoldPrismWing",
					Vector3.new(0.065, 0.22, lenZ * 0.52),
					CFrame.new(side * (widX * 0.72 + 0.12), 0.10 + ySign * 0.20, -lenZ * 0.14) * CFrame.Angles(0, 0, math.rad(side * ySign * 26)),
					accent,
					Enum.Material.Neon
				)
			end
		end
	elseif style == "OmegaApexCrown" then
		for finIdx = 1, 6 do
			local ang = (finIdx - 1) * (math.pi / 3) + (math.pi / 6)
			partAt(
				"OmegaApexCrownFin_" .. tostring(finIdx),
				Vector3.new(0.06, 0.16, lenZ * 0.48),
				CFrame.new(math.cos(ang) * 0.34, 0.10 + math.sin(ang) * 0.32, -lenZ * 0.18) * CFrame.Angles(0, 0, ang),
				if finIdx % 2 == 0 then goldMetal else accent,
				if finIdx % 2 == 0 then Enum.Material.Metal else Enum.Material.Neon,
				nil,
				if finIdx % 2 == 0 then 0.38 else 0
			)
		end
		partAt("OmegaDiamondCore", Vector3.new(0.30, 0.30, 0.30), CFrame.new(0, 0.10, frontZ - 0.14), accent, Enum.Material.Neon, Enum.PartType.Ball)
	elseif style == "OrbitalLaserUplink" or w.id == "OrbitalStrikeDesignator" then
		partAt("OrbitalTelemetryDish", Vector3.new(0.08, 0.44, 0.44), CFrame.new(widX * 0.72, topY + 0.12, -0.04) * CFrame.Angles(0, math.rad(35), math.rad(90)), goldMetal, Enum.Material.Metal, Enum.PartType.Cylinder, 0.34)
		partAt("OrbitalUplinkSpire", Vector3.new(0.54, 0.06, 0.06), CFrame.new(widX * 0.72, topY + 0.38, -0.04) * CFrame.Angles(0, 0, math.rad(90)), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
		partAt("DesignatorLaserBarrel", Vector3.new(0.76, 0.16, 0.16), CFrame.new(0, 0.08, frontZ - 0.32) * CFrame.Angles(0, math.rad(90), 0), accent, Enum.Material.Neon, Enum.PartType.Cylinder)
	end
end

build3DWeaponShowcaseModel = function(w: WeaponCardInfo, includePedestal: boolean): Model
	local weaponModel = Instance.new("Model")
	weaponModel.Name = "WeaponPreview_" .. w.id

	local tplName = resolveBestWeaponTemplateName(w)
	local clone = if tplName then cloneSanitizedTemplate(tplName) else nil
	local clonedMesh = false

	if clone then
		if clone:IsA("BasePart") then
			clone.CFrame = CFrame.new(0, 0.9, 0)
			clone.Parent = weaponModel
			clonedMesh = true
		elseif clone:IsA("Model") then
			clone:PivotTo(CFrame.new(0, 0.9, 0))
			for _, ch in ipairs(clone:GetChildren()) do
				ch.Parent = weaponModel
			end
			clone:Destroy()
			clonedMesh = true
		end
	end

	if not clonedMesh then
		local len = 1.9 + (w.level * 0.06)
		makeAnchoredPreviewPart(weaponModel, "TacticalReceiver", Vector3.new(0.42, 0.56, len), CFrame.new(0, 0.95, 0), w.receiverColor, Enum.Material.Metal, nil, 0.16)
		makeAnchoredPreviewPart(weaponModel, "TacticalBarrel", Vector3.new(0.18, 0.18, len * 0.45), CFrame.new(0, 1.02, -len * 0.62), Color3.fromRGB(20, 26, 36), Enum.Material.Metal)
		makeAnchoredPreviewPart(weaponModel, "TacticalGrip", Vector3.new(0.28, 0.60, 0.36), CFrame.new(0, 0.52, len * 0.18) * CFrame.Angles(math.rad(-16), 0, 0), Color3.fromRGB(18, 24, 34), Enum.Material.SmoothPlastic)
	end

	attach3DWeaponAttachmentsToShowcaseModel(weaponModel, w)

	if includePedestal then
		addTurntablePedestal(weaponModel, w.accentColor, 3.8)
	end

	return weaponModel
end

-- 10-Vest 3D Tactical Armor Diorama Builder (`Gear_TacticalKevlarVest` & `Gear_ExoShieldReactorVest`)
build3DArmorVestShowcaseModel = function(v: ArmorVestCardInfo, includePedestal: boolean): Model
	local mdl = Instance.new("Model")
	mdl.Name = "ArmorVestPreview_" .. v.id

	local darkStand = Color3.fromRGB(18, 25, 36)
	local gold24K = Color3.fromRGB(252, 204, 48)
	local useColor = if v.tier == 10 then gold24K else v.primaryColor
	local acc = v.accentColor

	-- Tactical display mannequin spine & collar mount
	makeAnchoredPreviewPart(mdl, "ArmorStandPost", Vector3.new(1.85, 0.28, 0.28), CFrame.new(0, 1.02, 0) * CFrame.Angles(0, 0, math.rad(90)), darkStand, Enum.Material.Metal, Enum.PartType.Cylinder, 0.22)
	makeAnchoredPreviewPart(mdl, "MannequinTorsoCore", Vector3.new(1.42, 1.62, 0.78), CFrame.new(0, 1.38, 0), Color3.fromRGB(22, 30, 44), Enum.Material.SmoothPlastic)

	local clonedVest = cloneSanitizedTemplate(v.meshTemplate)
		or cloneSanitizedTemplate(if v.tier >= 6 then "Gear_ExoShieldReactorVest" else "Gear_TacticalKevlarVest")
		or cloneSanitizedTemplate("Gear_TacticalKevlarVest")

	local mountedCloudMesh = false
	if clonedVest then
		if clonedVest:IsA("BasePart") then
			local maxDim = math.max(clonedVest.Size.X, clonedVest.Size.Y, clonedVest.Size.Z, 0.5)
			local targetScale = (2.05 + v.tier * 0.03) / maxDim
			clonedVest.Size = clonedVest.Size * targetScale
			clonedVest.CFrame = CFrame.new(0, 1.40, 0)
			if v.tier == 10 then
				clonedVest.Color = gold24K
				clonedVest.Reflectance = 0.28
			end
			clonedVest.Parent = mdl
			mountedCloudMesh = true
		elseif clonedVest:IsA("Model") then
			clonedVest:PivotTo(CFrame.new(0, 1.40, 0))
			for _, ch in ipairs(clonedVest:GetChildren()) do
				ch.Parent = mdl
			end
			clonedVest:Destroy()
			mountedCloudMesh = true
		end
	end

	if not mountedCloudMesh then
		makeAnchoredPreviewPart(mdl, "FallbackChestPlate", Vector3.new(1.62, 1.48, 0.98), CFrame.new(0, 1.40, 0), useColor, Enum.Material.Metal, nil, 0.22)
	end

	-- Tier-Scaled Tactical Armor Plates, Shoulder Pauldrons & Chest Reactor Core so all 10 Vests look distinct!
	local bboxCF, ext = mdl:GetBoundingBox()
	local center = bboxCF.Position
	local halfX = math.max(0.76, ext.X * 0.48)
	local halfZ = math.max(0.46, ext.Z * 0.48)

	if v.tier >= 2 then
		makeAnchoredPreviewPart(mdl, "FrontTraumaPlate", Vector3.new(0.86, 0.76, 0.12), CFrame.new(center.X, center.Y + 0.12, center.Z - halfZ - 0.03), useColor, Enum.Material.Metal, nil, if v.tier >= 8 then 0.34 else 0.18)
		makeAnchoredPreviewPart(mdl, "PlateAccentTrim", Vector3.new(0.68, 0.08, 0.14), CFrame.new(center.X, center.Y + 0.34, center.Z - halfZ - 0.04), acc, Enum.Material.Neon)
	end

	if v.tier >= 3 then
		for _, side in ipairs({ -1, 1 }) do
			local pauldronScale = 0.46 + (v.tier * 0.025)
			makeAnchoredPreviewPart(
				mdl,
				"ShoulderPauldron_" .. tostring(side),
				Vector3.new(pauldronScale, 0.32, 0.76),
				CFrame.new(center.X + side * (halfX + 0.08), center.Y + 0.68, center.Z) * CFrame.Angles(0, 0, math.rad(side * -18)),
				useColor,
				Enum.Material.Metal,
				nil,
				if v.tier >= 8 then 0.34 else 0.20
			)
			makeAnchoredPreviewPart(
				mdl,
				"PauldronNeonPip_" .. tostring(side),
				Vector3.new(pauldronScale * 0.78, 0.06, 0.14),
				CFrame.new(center.X + side * (halfX + 0.10), center.Y + 0.78, center.Z - 0.18) * CFrame.Angles(0, 0, math.rad(side * -18)),
				acc,
				Enum.Material.Neon
			)
		end
	end

	if v.tier == 4 then
		for _, side in ipairs({ -1, 1 }) do
			makeAnchoredPreviewPart(mdl, "BioNeutralizerCanister", Vector3.new(0.64, 0.24, 0.24), CFrame.new(center.X + side * 0.36, center.Y + 0.14, center.Z + halfZ + 0.10) * CFrame.Angles(0, 0, math.rad(90)), SEMANTIC.Emerald, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
	end

	if v.tier >= 6 then
		-- Glowing Exo-Shield Chest Reactor Node + Dorsal Power Spine
		makeAnchoredPreviewPart(mdl, "ExoReactorBezel", Vector3.new(0.14, 0.48, 0.48), CFrame.new(center.X, center.Y + 0.14, center.Z - halfZ - 0.06) * CFrame.Angles(0, math.rad(90), 0), darkStand, Enum.Material.Metal, Enum.PartType.Cylinder, 0.30)
		makeAnchoredPreviewPart(mdl, "ExoReactorCore", Vector3.new(0.16, 0.32, 0.32), CFrame.new(center.X, center.Y + 0.14, center.Z - halfZ - 0.08) * CFrame.Angles(0, math.rad(90), 0), acc, Enum.Material.Neon, Enum.PartType.Cylinder)
		for ribIdx = 1, 3 do
			makeAnchoredPreviewPart(mdl, "DorsalSpineNode_" .. tostring(ribIdx), Vector3.new(0.28, 0.10, 0.14), CFrame.new(center.X, center.Y + 0.46 - (ribIdx - 1) * 0.24, center.Z + halfZ + 0.06), acc, Enum.Material.Neon)
		end
	end

	if v.tier >= 8 then
		-- Halo energy shield emitters / sovereign wings for Tier 8-10
		for _, side in ipairs({ -1, 1 }) do
			makeAnchoredPreviewPart(
				mdl,
				"ApexExoWingFin_" .. tostring(side),
				Vector3.new(0.10, 0.88, 0.36),
				CFrame.new(center.X + side * (halfX + 0.16), center.Y + 0.48, center.Z + halfZ * 0.55) * CFrame.Angles(math.rad(-14), 0, math.rad(side * -22)),
				if v.tier == 10 then gold24K else acc,
				if v.tier == 10 then Enum.Material.Metal else Enum.Material.Neon,
				nil,
				if v.tier == 10 then 0.42 else 0
			)
		end
	end

	if v.tier >= 9 then
		makeAnchoredPreviewPart(mdl, "AegisHoloShieldHalo", Vector3.new(0.06, 2.35, 2.35), CFrame.new(center.X, center.Y + 0.20, center.Z) * CFrame.Angles(math.rad(16), 0, math.rad(90)), acc, Enum.Material.Neon, Enum.PartType.Cylinder, 0, 0.35)
	end

	if includePedestal then
		addTurntablePedestal(mdl, acc, 3.9)
	end

	return mdl
end

-- Bespoke 3D Diorama Builder for Passes, Supply Vaults & Tech Upgrades
build3DDioramaShowcaseModel = function(dioramaId: string, includePedestal: boolean): Model
	local mdl = Instance.new("Model")
	mdl.Name = "DioramaPreview_" .. dioramaId

	local obsidian = Color3.fromRGB(20, 27, 40)
	local slate = Color3.fromRGB(38, 50, 68)
	local gold24K = Color3.fromRGB(255, 204, 46)
	local coreGreen = Color3.fromRGB(76, 242, 176)
	local cyanGlow = THEME.TacticalCyan
	local pedRingCol = cyanGlow

	local function spawnGoldBullionStack(basePos: Vector3, yawDeg: number, rows: number)
		local rot = CFrame.new(basePos) * CFrame.Angles(0, math.rad(yawDeg), 0)
		for r = 1, rows do
			local count = rows - r + 1
			for i = 1, count do
				local xOff = (i - (count + 1) * 0.5) * 0.44
				local yOff = (r - 0.5) * 0.22
				makeAnchoredPreviewPart(mdl, "GoldBullionBar", Vector3.new(0.38, 0.20, 0.86), rot * CFrame.new(xOff, yOff, 0), gold24K, Enum.Material.Metal, nil, 0.42)
			end
		end
	end

	local function spawnEnergyCoreCrystal(pos: Vector3, scale: number, tint: Color3?)
		local col = tint or coreGreen
		local coreClone = cloneSanitizedTemplate("Alien_EnergyCorePickup")
		if coreClone and coreClone:IsA("BasePart") then
			coreClone.Size = Vector3.new(0.85, 1.15, 0.85) * scale
			coreClone.Color = col
			coreClone.CFrame = CFrame.new(pos) * CFrame.Angles(math.rad(12), math.rad(25), math.rad(-10))
			coreClone.Parent = mdl
		else
			makeAnchoredPreviewPart(mdl, "XenoEnergyCrystal", Vector3.new(0.62, 1.05, 0.62) * scale, CFrame.new(pos) * CFrame.Angles(math.rad(18), math.rad(35), math.rad(18)), col, Enum.Material.Neon)
		end
	end

	if dioramaId == "DoubleExtractorReactor" then
		pedRingCol = coreGreen
		local gen = cloneSanitizedTemplate("Shelter_DomeGenerator")
		if gen and gen:IsA("BasePart") then
			local zScale = 2.4 / math.max(1.0, math.max(gen.Size.X, gen.Size.Y, gen.Size.Z))
			gen.Size = gen.Size * zScale
			gen.CFrame = CFrame.new(0, 1.15, 0)
			gen.Parent = mdl
		elseif gen and gen:IsA("Model") then
			gen:PivotTo(CFrame.new(0, 1.15, 0))
			for _, ch in ipairs(gen:GetChildren()) do
				ch.Parent = mdl
			end
			gen:Destroy()
		else
			makeAnchoredPreviewPart(mdl, "ReactorCoreColumn", Vector3.new(2.1, 1.4, 1.4), CFrame.new(0, 1.15, 0) * CFrame.Angles(0, 0, math.rad(90)), slate, Enum.Material.Metal, Enum.PartType.Cylinder, 0.24)
			makeAnchoredPreviewPart(mdl, "ReactorPlasmaSphere", Vector3.new(1.15, 1.15, 1.15), CFrame.new(0, 1.35, 0), coreGreen, Enum.Material.Neon, Enum.PartType.Ball)
		end
		makeAnchoredPreviewPart(mdl, "ExtractorOrbitRingA", Vector3.new(0.08, 3.3, 3.3), CFrame.new(0, 1.35, 0) * CFrame.Angles(math.rad(22), 0, math.rad(90)), coreGreen, Enum.Material.Neon, Enum.PartType.Cylinder, 0, 0.24)
		makeAnchoredPreviewPart(mdl, "ExtractorOrbitRingB", Vector3.new(0.08, 3.3, 3.3), CFrame.new(0, 1.35, 0) * CFrame.Angles(math.rad(-22), math.rad(60), math.rad(90)), gold24K, Enum.Material.Neon, Enum.PartType.Cylinder, 0, 0.30)
		spawnEnergyCoreCrystal(Vector3.new(-1.55, 1.55, -0.35), 1.05, coreGreen)
		spawnEnergyCoreCrystal(Vector3.new(1.55, 1.55, 0.35), 1.05, cyanGlow)
		spawnGoldBullionStack(Vector3.new(-0.95, 0.20, 1.15), 18, 2)
		spawnGoldBullionStack(Vector3.new(0.95, 0.20, -1.15), -22, 2)
	elseif dioramaId == "AutoTurretGimbal" then
		pedRingCol = cyanGlow
		makeAnchoredPreviewPart(mdl, "ArmoredRoofMountBase", Vector3.new(0.42, 2.8, 2.8), CFrame.new(0, 0.32, 0) * CFrame.Angles(0, 0, math.rad(90)), obsidian, Enum.Material.Metal, Enum.PartType.Cylinder, 0.20)
		makeAnchoredPreviewPart(mdl, "TurretBaseHalo", Vector3.new(0.12, 3.05, 3.05), CFrame.new(0, 0.46, 0) * CFrame.Angles(0, 0, math.rad(90)), cyanGlow, Enum.Material.Neon, Enum.PartType.Cylinder)
		makeAnchoredPreviewPart(mdl, "GimbalYolkHub", Vector3.new(1.45, 0.95, 1.55), CFrame.new(0, 1.05, 0.15), slate, Enum.Material.Metal, nil, 0.22)
		for _, side in ipairs({ -1, 1 }) do
			makeAnchoredPreviewPart(mdl, "GimbalSideArm", Vector3.new(0.24, 0.95, 0.85), CFrame.new(side * 0.86, 1.38, 0.10), obsidian, Enum.Material.Metal, nil, 0.18)
			makeAnchoredPreviewPart(mdl, "HeavyAutocannonBarrel", Vector3.new(2.45, 0.26, 0.26), CFrame.new(side * 0.44, 1.52, -0.88) * CFrame.Angles(math.rad(8), 0, 0) * CFrame.Angles(0, math.rad(90), 0), slate, Enum.Material.Metal, Enum.PartType.Cylinder, 0.26)
			makeAnchoredPreviewPart(mdl, "OverdriveMuzzleRing", Vector3.new(0.14, 0.32, 0.32), CFrame.new(side * 0.44, 1.68, -2.06) * CFrame.Angles(math.rad(8), 0, 0) * CFrame.Angles(0, math.rad(90), 0), cyanGlow, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
		makeAnchoredPreviewPart(mdl, "TurretRadarPod", Vector3.new(0.62, 0.36, 0.72), CFrame.new(0, 1.98, 0.20), obsidian, Enum.Material.Metal, nil, 0.20)
		makeAnchoredPreviewPart(mdl, "TargetLockOpticEye", Vector3.new(0.24, 0.24, 0.24), CFrame.new(0, 1.98, -0.18), coreGreen, Enum.Material.Neon, Enum.PartType.Ball)
	elseif dioramaId == "VIPCommanderArmoryCrate" then
		pedRingCol = gold24K
		makeAnchoredPreviewPart(mdl, "CommanderCrateHull", Vector3.new(2.65, 1.15, 1.75), CFrame.new(0, 0.68, 0.15), obsidian, Enum.Material.Metal, nil, 0.20)
		makeAnchoredPreviewPart(mdl, "CommanderCrateGoldTrim", Vector3.new(2.74, 0.16, 1.84), CFrame.new(0, 1.22, 0.15), gold24K, Enum.Material.Metal, nil, 0.40)
		makeAnchoredPreviewPart(mdl, "VIPGoldShieldCrest", Vector3.new(1.35, 1.55, 0.22), CFrame.new(0, 2.12, -0.05), gold24K, Enum.Material.Metal, nil, 0.44)
		makeAnchoredPreviewPart(mdl, "VIPShieldCyanCore", Vector3.new(0.78, 0.94, 0.26), CFrame.new(0, 2.12, -0.05), cyanGlow, Enum.Material.Neon)
		spawnEnergyCoreCrystal(Vector3.new(-1.05, 1.58, 0.15), 0.95, coreGreen)
		spawnEnergyCoreCrystal(Vector3.new(1.05, 1.58, 0.15), 0.95, cyanGlow)
		spawnGoldBullionStack(Vector3.new(0, 0.20, -1.12), 0, 2)
	elseif dioramaId == "TacticalSupplyCacheCrate" then
		pedRingCol = coreGreen
		makeAnchoredPreviewPart(mdl, "SupplyCacheBase", Vector3.new(2.55, 1.05, 1.75), CFrame.new(0, 0.62, 0.10), slate, Enum.Material.Metal, nil, 0.16)
		makeAnchoredPreviewPart(mdl, "SupplyCacheOpenLid", Vector3.new(2.55, 0.16, 1.65), CFrame.new(0, 1.62, 0.88) * CFrame.Angles(math.rad(-58), 0, 0), obsidian, Enum.Material.Metal, nil, 0.22)
		makeAnchoredPreviewPart(mdl, "SupplyCacheGlowBed", Vector3.new(2.25, 0.14, 1.45), CFrame.new(0, 1.16, 0.10), coreGreen, Enum.Material.Neon, nil, 0, 0.18)
		spawnEnergyCoreCrystal(Vector3.new(-0.62, 1.58, 0.05), 1.0, coreGreen)
		spawnEnergyCoreCrystal(Vector3.new(0.05, 1.74, -0.05), 1.15, coreGreen)
		spawnEnergyCoreCrystal(Vector3.new(0.68, 1.55, 0.12), 0.95, cyanGlow)
		spawnGoldBullionStack(Vector3.new(-0.75, 0.20, -1.08), 14, 2)
		spawnGoldBullionStack(Vector3.new(0.75, 0.20, -1.08), -14, 2)
	elseif dioramaId == "WarlordMegaVaultSafe" then
		pedRingCol = gold24K
		local safe = cloneSanitizedTemplate("Prop_BankVaultSafe")
		if safe and safe:IsA("BasePart") then
			local sc = 2.45 / math.max(1.0, math.max(safe.Size.X, safe.Size.Y, safe.Size.Z))
			safe.Size = safe.Size * sc
			safe.CFrame = CFrame.new(0, 1.32, 0.15)
			safe.Parent = mdl
		elseif safe and safe:IsA("Model") then
			safe:PivotTo(CFrame.new(0, 1.32, 0.15))
			for _, ch in ipairs(safe:GetChildren()) do
				ch.Parent = mdl
			end
			safe:Destroy()
		else
			makeAnchoredPreviewPart(mdl, "MegaVaultSafeBody", Vector3.new(2.15, 2.35, 1.85), CFrame.new(0, 1.28, 0.15), slate, Enum.Material.Metal, nil, 0.28)
			makeAnchoredPreviewPart(mdl, "MegaVaultGoldWheel", Vector3.new(0.18, 1.15, 1.15), CFrame.new(0, 1.32, -0.82) * CFrame.Angles(0, math.rad(90), 0), gold24K, Enum.Material.Metal, Enum.PartType.Cylinder, 0.44)
		end
		spawnGoldBullionStack(Vector3.new(-1.35, 0.20, -0.65), 22, 3)
		spawnGoldBullionStack(Vector3.new(1.35, 0.20, -0.65), -22, 3)
		spawnGoldBullionStack(Vector3.new(0, 0.20, -1.25), 0, 2)
		spawnEnergyCoreCrystal(Vector3.new(-1.45, 1.35, 0.55), 1.1, coreGreen)
		spawnEnergyCoreCrystal(Vector3.new(1.45, 1.35, 0.55), 1.1, cyanGlow)
	else
		pedRingCol = cyanGlow
		makeAnchoredPreviewPart(mdl, "ExoShieldEmitterBase", Vector3.new(0.35, 2.4, 2.4), CFrame.new(0, 0.28, 0) * CFrame.Angles(0, 0, math.rad(90)), obsidian, Enum.Material.Metal, Enum.PartType.Cylinder, 0.22)
		makeAnchoredPreviewPart(mdl, "ExoShieldCoreOrb", Vector3.new(1.10, 1.10, 1.10), CFrame.new(0, 1.35, 0), cyanGlow, Enum.Material.Neon, Enum.PartType.Ball)
		makeAnchoredPreviewPart(mdl, "ExoShieldForceDome", Vector3.new(2.55, 2.55, 2.55), CFrame.new(0, 1.35, 0), cyanGlow, Enum.Material.ForceField, Enum.PartType.Ball, 0, 0.35)
	end

	if includePedestal then
		addTurntablePedestal(mdl, pedRingCol, 4.4)
	end
	return mdl
end

local highlight3DUpgradePartOnModel: (Model, string?) -> ()
local indexAndAnchorVehiclePreviewModel: (Model, boolean) -> ()
local applySignaturePaintToIndexedVehicle: (Model, VehicleCardInfo) -> ()
local countVisibleNonWheelPartsStack: (Model) -> number
do
	local TRACK_PART_PREFIXES: { [string]: { string } } = {
		Plow = { "Plow", "BulldozerBlade" },
		Engine = { "EngineSupercharger", "EngineIntake", "EngineAeroExtractor", "EngineExtractorGlow", "EngineCowlRamp", "EngineCowlScoop", "RearAirFilterCanister", "Supercharger", "Blower" },
		Turbo = { "RearTwinTurbo", "RearAirFilterCanister", "DozerTurboDrum", "EngineSupercharger", "Blower" },
		Armor = { "ArmorSideBar", "ArmorRoofCage" },
		Rollcage = { "ArmorRoofCage", "ArmorSideBar" },
		Nitro = { "NitroBottle", "NitroCollarBand", "NitroMountCradle", "NitroGlowBand" },
		Tires = { "_Rim", "_Wheel", "_Tire", "WODCustomRimCap", "WheelFL", "WheelFR", "WheelRL", "WheelRR" },
		BountyMagnet = { "MagnetPedestal", "MagnetGoldCoil", "MagnetRail", "MagnetFlux", "MagnetFront" },
	}

	local NEON_TRIM_PARTS: { [string]: boolean } = {
		RockerPanelL = true,
		RockerPanelR = true,
		FrontSplitter = true,
		RearDiffuser = true,
		BeltlineTrimL = true,
		BeltlineTrimR = true,
		SpoilerWing = true,
		RoofStripe = true,
		NeonSideStrip = true,
		NeonFrontStrip = true,
		RacingStripe = true,
	}

	type IndexedVehiclePreviewRig = {
		bodyPaintParts: { BasePart },
		rimParts: { BasePart },
		neonTrimParts: { BasePart },
		defaultTrimState: { { part: BasePart, color: Color3, material: Enum.Material, reflectance: number } },
		upgradePartsByTrack: { [string]: { BasePart } },
		selectionBoxes: { SelectionBox },
		activeTrackId: string,
	}

	local indexedVehicleRigs: { [Model]: IndexedVehiclePreviewRig } = setmetatable({}, { __mode = "k" }) :: any

	countVisibleNonWheelPartsStack = function(carModel: Model): number
		local count = 0
		local stack: { Instance } = { carModel }
		local top = 1
		while top > 0 do
			local node = stack[top]
			stack[top] = nil :: any
			top -= 1
			if node:IsA("BasePart") then
				if node.Transparency < 0.98 and string.find(node.Name, "WheelCollider", 1, true) == nil then
					count += 1
				end
			end
			for _, ch in ipairs(node:GetChildren()) do
				top += 1
				stack[top] = ch
			end
		end
		return count
	end

	indexAndAnchorVehiclePreviewModel = function(carModel: Model, isGoldenDozer: boolean)
		local bodyPaintParts: { BasePart } = {}
		local rimParts: { BasePart } = {}
		local neonTrimParts: { BasePart } = {}
		local defaultTrimState: { { part: BasePart, color: Color3, material: Enum.Material, reflectance: number } } = {}
		local upgradePartsByTrack: { [string]: { BasePart } } = {}
		for trackKey, _ in pairs(TRACK_PART_PREFIXES) do
			upgradePartsByTrack[trackKey] = {}
		end

		local stack: { Instance } = { carModel }
		local top = 1
		while top > 0 do
			local node = stack[top]
			stack[top] = nil :: any
			top -= 1
			if node:IsA("BasePart") then
				node.Anchored = true
				node.CanCollide = false
				local n = node.Name
				if n ~= "PreviewUnderglow" and n ~= "PreviewUnderglowFloor" and n ~= "ShowroomTurntable" and n ~= "ShowroomTurntableRing" then
					if node:GetAttribute("BodyPaint") == true then
						table.insert(bodyPaintParts, node)
						if isGoldenDozer then
							node.Color = Color3.fromRGB(255, 205, 46)
							node.Material = Enum.Material.Metal
							node.Reflectance = 0.40
						end
					elseif string.find(n, "_Rim", 1, true) or string.find(n, "_Spoke", 1, true) or n == "SpareTireHub" then
						table.insert(rimParts, node)
					elseif NEON_TRIM_PARTS[n] or node:GetAttribute("NeonTrimCandidate") == true then
						table.insert(neonTrimParts, node)
						table.insert(defaultTrimState, {
							part = node,
							color = node.Color,
							material = node.Material,
							reflectance = node.Reflectance,
						})
					end
					local pName = if node.Parent then node.Parent.Name else ""
					for trackKey, prefixes in pairs(TRACK_PART_PREFIXES) do
						for _, pre in ipairs(prefixes) do
							if string.find(n, pre, 1, true) ~= nil or (pName ~= "" and string.find(pName, pre, 1, true) ~= nil) then
								table.insert(upgradePartsByTrack[trackKey], node)
								break
							end
						end
					end
				end
			elseif node:IsA("ProximityPrompt") then
				node:Destroy()
				continue
			end
			for _, ch in ipairs(node:GetChildren()) do
				top += 1
				stack[top] = ch
			end
		end

		indexedVehicleRigs[carModel] = {
			bodyPaintParts = bodyPaintParts,
			rimParts = rimParts,
			neonTrimParts = neonTrimParts,
			defaultTrimState = defaultTrimState,
			upgradePartsByTrack = upgradePartsByTrack,
			selectionBoxes = {},
			activeTrackId = "",
		}
	end

	applySignaturePaintToIndexedVehicle = function(carModel: Model, v: VehicleCardInfo)
		local rig = indexedVehicleRigs[carModel]
		if not rig then
			indexAndAnchorVehiclePreviewModel(carModel, v.id == "GoldenDozer")
			rig = indexedVehicleRigs[carModel]
		end
		if not rig then
			return
		end
		for _, child in ipairs(carModel:GetChildren()) do
			if child.Name == "PreviewUnderglow" or child.Name == "PreviewUnderglowFloor" then
				child:Destroy()
			end
		end
		local isGolden = (v.id == "GoldenDozer")
		local sigCol = if isGolden
			then Color3.fromRGB(255, 205, 46)
			else (THUMBNAIL_SIGNATURE_COLORS[v.id] or v.primaryColor)
		local sigMat = if isGolden then Enum.Material.Metal else FINISH_OPTIONS[1].Material
		local sigRefl = if isGolden then 0.40 else FINISH_OPTIONS[1].Reflectance
		for _, bp in ipairs(rig.bodyPaintParts) do
			bp.Color = sigCol
			bp.Material = sigMat
			bp.Reflectance = sigRefl
		end
		local defRim = RIM_OPTIONS[if isGolden then 3 elseif v.baseTier >= 5 then 6 else 1] or RIM_OPTIONS[1]
		for _, rp in ipairs(rig.rimParts) do
			rp.Color = defRim.Color
			rp.Material = defRim.Material
			rp.Reflectance = defRim.Reflectance
		end
		for _, st in ipairs(rig.defaultTrimState) do
			st.part.Color = st.color
			st.part.Material = st.material
			st.part.Reflectance = st.reflectance
		end
	end

	applyCustomizationToPreviewModel = function(carModel: Model)
		local rig = indexedVehicleRigs[carModel]
		if not rig then
			indexAndAnchorVehiclePreviewModel(carModel, false)
			rig = indexedVehicleRigs[carModel]
		end
		if not rig then
			return
		end

		local pIdx = previewPaintIdx or getEquippedPaintIdx()
		local fId = previewFinishId or getEquippedFinishId()
		local rIdx = previewRimIdx or getEquippedRimIdx()
		local gIdx = if previewGlowIdx ~= nil then previewGlowIdx else getEquippedGlowIdx()

		local paintOpt = PAINT_OPTIONS[pIdx] or PAINT_OPTIONS[1]
		local finishOpt = FINISH_OPTIONS[1]
		for _, fo in ipairs(FINISH_OPTIONS) do
			if fo.Id == fId then
				finishOpt = fo
				break
			end
		end
		local rimOpt = RIM_OPTIONS[rIdx] or RIM_OPTIONS[1]
		local glowOpt = UNDERGLOW_OPTIONS[gIdx + 1] or UNDERGLOW_OPTIONS[1]
		local neonAccent = if glowOpt.Enabled then glowOpt.Color elseif rimOpt.Material == Enum.Material.Neon then rimOpt.Color else THEME.TacticalCyan

		for _, child in ipairs(carModel:GetChildren()) do
			if child.Name == "PreviewUnderglow" or child.Name == "PreviewUnderglowFloor" then
				child:Destroy()
			end
		end

		for _, bp in ipairs(rig.bodyPaintParts) do
			if Palette and type(Palette.applyVehicleFinish) == "function" then
				Palette.applyVehicleFinish(bp, paintOpt.Color, fId)
			else
				bp.Color = paintOpt.Color
				bp.Material = finishOpt.Material
				bp.Reflectance = finishOpt.Reflectance
			end
		end

		for _, rp in ipairs(rig.rimParts) do
			rp.Color = rimOpt.Color
			rp.Material = rimOpt.Material
			rp.Reflectance = rimOpt.Reflectance
		end

		if finishOpt.NeonTrim then
			for _, np in ipairs(rig.neonTrimParts) do
				np.Color = neonAccent
				np.Material = Enum.Material.Neon
				np.Reflectance = 0
			end
		else
			for _, st in ipairs(rig.defaultTrimState) do
				st.part.Color = st.color
				st.part.Material = st.material
				st.part.Reflectance = st.reflectance
			end
		end

		local chassis = carModel.PrimaryPart or carModel:FindFirstChild("Chassis") :: BasePart?
		if chassis and glowOpt.Enabled and gIdx > 0 then
			local cSize = chassis.Size
			local bottomY = -cSize.Y * 0.48
			local bars = {
				{ Size = Vector3.new(0.24, 0.16, cSize.Z * 0.70), CF = chassis.CFrame * CFrame.new(-cSize.X * 0.45, bottomY, 0) },
				{ Size = Vector3.new(0.24, 0.16, cSize.Z * 0.70), CF = chassis.CFrame * CFrame.new(cSize.X * 0.45, bottomY, 0) },
				{ Size = Vector3.new(cSize.X * 0.74, 0.16, 0.24), CF = chassis.CFrame * CFrame.new(0, bottomY, -cSize.Z * 0.41) },
				{ Size = Vector3.new(cSize.X * 0.74, 0.16, 0.24), CF = chassis.CFrame * CFrame.new(0, bottomY, cSize.Z * 0.41) },
			}
			for _, b in ipairs(bars) do
				makeAnchoredPreviewPart(carModel, "PreviewUnderglow", b.Size, b.CF, glowOpt.Color, Enum.Material.Neon)
			end
			local bboxCF, extSize = carModel:GetBoundingBox()
			local floorY = (bboxCF.Position.Y - extSize.Y * 0.5) + 0.05
			makeAnchoredPreviewPart(
				carModel,
				"PreviewUnderglowFloor",
				Vector3.new(0.08, cSize.Z * 0.88, cSize.X * 1.15),
				CFrame.new(bboxCF.Position.X, floorY, bboxCF.Position.Z) * CFrame.Angles(0, 0, math.rad(90)),
				glowOpt.Color,
				Enum.Material.Neon,
				Enum.PartType.Cylinder,
				0,
				0.54
			)
		end
	end

	highlight3DUpgradePartOnModel = function(carModel: Model, trackId: string?)
		local rig = indexedVehicleRigs[carModel]
		if not rig then
			indexAndAnchorVehiclePreviewModel(carModel, false)
			rig = indexedVehicleRigs[carModel]
		end
		if not rig then
			return
		end
		local wantedTrack = trackId or ""
		if rig.activeTrackId == wantedTrack then
			return
		end
		rig.activeTrackId = wantedTrack

		local targetParts = if wantedTrack ~= "" then rig.upgradePartsByTrack[wantedTrack] else nil
		local needed = if targetParts then #targetParts else 0
		for i = 1, needed do
			local box = rig.selectionBoxes[i]
			if not box then
				box = Instance.new("SelectionBox")
				box.Name = "UpgradeHighlight"
				box.Color3 = THEME.TacticalCyan
				box.LineThickness = 0.04
				box.SurfaceColor3 = THEME.TacticalCyan
				box.SurfaceTransparency = 0.78
				box.Parent = carModel
				rig.selectionBoxes[i] = box
			end
			box.Adornee = (targetParts :: { BasePart })[i]
			box.Visible = true
		end
		for i = needed + 1, #rig.selectionBoxes do
			local box = rig.selectionBoxes[i]
			box.Adornee = nil
			box.Visible = false
		end
	end
end

local compactBaselineSignature: { partCount: number, extents: Vector3 }? = nil

local function measureVisibleVehicleSignature(carModel: Model): (number, Vector3)
	local count = countVisibleNonWheelPartsStack(carModel)
	local _, ext = carModel:GetBoundingBox()
	return count, ext
end

local function ensureCompactBaselineSignature()
	if compactBaselineSignature ~= nil then
		return
	end
	local okC, cModel = pcall(VehicleCatalog.BuildVehicle, "Compact", {
		PaintIndex = 1,
		CFrame = CFrame.new(Vector3.zero),
	})
	if okC and cModel then
		local pCount, ext = measureVisibleVehicleSignature(cModel :: Model)
		compactBaselineSignature = { partCount = pCount, extents = ext }
		(cModel :: Model):Destroy()
	end
end

local function isSilentCompactFallback(requestedId: string, builtModel: Model): boolean
	if requestedId == "Compact" then
		return false
	end
	local attrVid = tostring(builtModel:GetAttribute("VehicleId") or builtModel:GetAttribute("Archetype") or builtModel:GetAttribute("VehicleType") or "")
	if attrVid ~= "" then
		return string.lower(attrVid) == "compact"
	end
	local lowerName = string.lower(builtModel.Name)
	if lowerName == "compact" or lowerName == "vehicle_compact" then
		return true
	end
	ensureCompactBaselineSignature()
	if compactBaselineSignature then
		local pCount, ext = measureVisibleVehicleSignature(builtModel)
		if pCount == compactBaselineSignature.partCount and (ext - compactBaselineSignature.extents).Magnitude < 0.08 then
			return true
		end
	end
	return false
end

local function augmentSpecialOrVipVehicleModel(carModel: Model, v: VehicleCardInfo)
	local chassis = carModel.PrimaryPart or (carModel:FindFirstChild("Chassis") :: BasePart?)
	if not chassis then
		return
	end
	local cCF = chassis.CFrame
	local cSz = chassis.Size

	if v.id == "ValkyrieBuggy" then
		local buggyHull = cloneSanitizedTemplate(v.meshTemplate or "CarBody_ArmoredReconBuggy")
			or cloneSanitizedTemplate("CarBody_ArmoredReconBuggy")
		if buggyHull and buggyHull:IsA("BasePart") then
			local scaleF = math.clamp((cSz.Z * 1.02) / math.max(buggyHull.Size.X, buggyHull.Size.Z, 4.0), 0.75, 1.85)
			buggyHull.Size = buggyHull.Size * scaleF
			buggyHull.CFrame = cCF * CFrame.new(0, 1.15, 0)
			buggyHull.Parent = carModel
		end
		for _, side in ipairs({ -1, 1 }) do
			makeAnchoredPreviewPart(carModel, "ValkyrieRollbarRail", Vector3.new(0.22, 0.24, cSz.Z * 0.68), cCF * CFrame.new(side * (cSz.X * 0.46), 1.48, 0.15), v.accentColor, Enum.Material.Neon)
		end
		makeAnchoredPreviewPart(carModel, "ValkyrieLightBar", Vector3.new(cSz.X * 0.72, 0.22, 0.28), cCF * CFrame.new(0, 1.92, -0.45), v.accentColor, Enum.Material.Neon)
	elseif v.id == "InterceptorAPC" then
		local apcBody = cloneSanitizedTemplate(v.meshTemplate or "CarBody_ArmoredPickupTruck")
		if apcBody and apcBody:IsA("BasePart") then
			local scaleF = math.clamp((cSz.Z * 1.02) / math.max(apcBody.Size.X, apcBody.Size.Z, 4.0), 0.75, 1.85)
			apcBody.Size = apcBody.Size * scaleF
			apcBody.CFrame = cCF * CFrame.new(0, 1.25, 0)
			apcBody.Parent = carModel
		end
		makeAnchoredPreviewPart(carModel, "InterceptorRoofTurretPod", Vector3.new(1.55, 0.65, 1.85), cCF * CFrame.new(0, 2.25, 0.25), Color3.fromRGB(30, 44, 62), Enum.Material.Metal, nil, 0.24)
		makeAnchoredPreviewPart(carModel, "InterceptorAutocannon", Vector3.new(2.20, 0.22, 0.22), cCF * CFrame.new(0, 2.32, -1.35) * CFrame.Angles(0, math.rad(90), 0), v.accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
	elseif v.id == "CryoHalftrack" then
		for _, side in ipairs({ -1, 1 }) do
			makeAnchoredPreviewPart(carModel, "CryoRearTrackPod", Vector3.new(0.86, 1.15, cSz.Z * 0.48), cCF * CFrame.new(side * (cSz.X * 0.54), -0.35, cSz.Z * 0.22), Color3.fromRGB(28, 38, 52), Enum.Material.Metal, nil, 0.18)
			makeAnchoredPreviewPart(carModel, "CryoCoolantTank", Vector3.new(cSz.Z * 0.44, 0.72, 0.72), cCF * CFrame.new(side * (cSz.X * 0.42), 1.32, 0.65) * CFrame.Angles(0, math.rad(90), 0), v.accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
	elseif v.id == "RailgunTank" then
		makeAnchoredPreviewPart(carModel, "RailgunTurretDeck", Vector3.new(cSz.X * 0.86, 0.92, cSz.Z * 0.54), cCF * CFrame.new(0, 1.85, 0.15), Color3.fromRGB(30, 42, 58), Enum.Material.Metal, nil, 0.26)
		for _, side in ipairs({ -1, 1 }) do
			makeAnchoredPreviewPart(carModel, "TwinRailBarrel", Vector3.new(0.24, 0.28, cSz.Z * 0.62), cCF * CFrame.new(side * 0.48, 2.02, -cSz.Z * 0.42), v.accentColor, Enum.Material.Neon)
		end
	elseif v.id == "CyberHover" or v.id == "NebulaHypercar" then
		local hoverMesh = if v.meshTemplate then cloneSanitizedTemplate(v.meshTemplate) else nil
		if hoverMesh and hoverMesh:IsA("BasePart") then
			local scaleF = math.clamp((cSz.Z * 1.02) / math.max(hoverMesh.Size.X, hoverMesh.Size.Z, 4.0), 0.75, 1.85)
			hoverMesh.Size = hoverMesh.Size * scaleF
			hoverMesh.CFrame = cCF * CFrame.new(0, 1.05, 0)
			hoverMesh.Parent = carModel
		end
		for _, side in ipairs({ -1, 1 }) do
			for _, zSign in ipairs({ -1, 1 }) do
				makeAnchoredPreviewPart(
					carModel,
					"CyberMagLevHoverPod",
					Vector3.new(0.48, 2.0, 2.0),
					cCF * CFrame.new(side * (cSz.X * 0.54), -cSz.Y * 0.22, zSign * (cSz.Z * 0.34)) * CFrame.Angles(0, 0, math.rad(90)),
					v.accentColor,
					Enum.Material.Neon,
					Enum.PartType.Cylinder
				)
			end
			makeAnchoredPreviewPart(carModel, "CyberSideWing", Vector3.new(0.36, 0.38, cSz.Z * 0.84), cCF * CFrame.new(side * (cSz.X * 0.53), 0.22, 0), Color3.fromRGB(20, 34, 54), Enum.Material.Metal, nil, 0.28)
		end
		if v.id == "NebulaHypercar" then
			for _, side in ipairs({ -1, 1 }) do
				makeAnchoredPreviewPart(carModel, "NebulaWarpTurbine", Vector3.new(1.85, 0.78, 0.78), cCF * CFrame.new(side * (cSz.X * 0.34), 1.18, cSz.Z * 0.34) * CFrame.Angles(0, math.rad(90), 0), v.accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
			end
		end
	elseif v.id == "PhantomBuggy" then
		local buggyBody = if v.meshTemplate then cloneSanitizedTemplate(v.meshTemplate) else nil
		if buggyBody and buggyBody:IsA("BasePart") then
			local scaleF = math.clamp((cSz.Z * 1.0) / math.max(buggyBody.Size.X, buggyBody.Size.Z, 4.0), 0.75, 1.80)
			buggyBody.Size = buggyBody.Size * scaleF
			buggyBody.Color = Color3.fromRGB(22, 24, 34)
			buggyBody.CFrame = cCF * CFrame.new(0, 1.12, 0)
			buggyBody.Parent = carModel
		end
		for _, side in ipairs({ -1, 1 }) do
			makeAnchoredPreviewPart(carModel, "PhantomStealthFin", Vector3.new(0.18, 0.72, cSz.Z * 0.74), cCF * CFrame.new(side * (cSz.X * 0.50), 0.62, 0.25) * CFrame.Angles(0, 0, math.rad(side * -20)), Color3.fromRGB(168, 72, 255), Enum.Material.Neon)
		end
		makeAnchoredPreviewPart(carModel, "PhantomRamWedge", Vector3.new(cSz.X * 0.94, 0.55, 0.95), cCF * CFrame.new(0, -0.05, -(cSz.Z * 0.53)), Color3.fromRGB(22, 24, 34), Enum.Material.Metal, nil, 0.22)
	elseif v.id == "GoldenDozer" then
		makeAnchoredPreviewPart(carModel, "Sovereign24KBlade", Vector3.new(cSz.X * 1.18, 2.45, 0.90), cCF * CFrame.new(0, 0.18, -(cSz.Z * 0.56)), Color3.fromRGB(255, 205, 46), Enum.Material.Metal, nil, 0.42)
	elseif v.id == "AlienMechAPC" or v.id == "OverlordCrawler" then
		local apcHull = cloneSanitizedTemplate(v.meshTemplate or "CarBody_AlienMechAPC")
		if apcHull and apcHull:IsA("BasePart") then
			apcHull.CFrame = cCF * CFrame.new(0, 1.35, 0)
			if v.id == "OverlordCrawler" then
				apcHull.Color = Color3.fromRGB(40, 28, 62)
			end
			apcHull.Parent = carModel
		end
		for _, side in ipairs({ -1, 1 }) do
			makeAnchoredPreviewPart(carModel, "XenoPlasmaSpine", Vector3.new(0.30, 0.38, cSz.Z * 0.80), cCF * CFrame.new(side * (cSz.X * 0.52), 1.10, 0), v.accentColor, Enum.Material.Neon)
		end
		if v.id == "OverlordCrawler" then
			for _, side in ipairs({ -1, 1 }) do
				makeAnchoredPreviewPart(carModel, "OverlordPlasmaCannon", Vector3.new(3.1, 0.34, 0.34), cCF * CFrame.new(side * 0.72, 2.55, -1.25) * CFrame.Angles(0, math.rad(90), 0), v.accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
			end
		end
	elseif v.meshTemplate then
		local customHull = cloneSanitizedTemplate(v.meshTemplate)
		if customHull and customHull:IsA("BasePart") then
			local scaleF = math.clamp((cSz.Z * 1.0) / math.max(customHull.Size.X, customHull.Size.Z, 4.0), 0.75, 1.85)
			customHull.Size = customHull.Size * scaleF
			customHull.CFrame = cCF * CFrame.new(0, 1.15, 0)
			customHull.Parent = carModel
		end
	end
end

local function buildVehicleCatalogModelWithFallback(v: VehicleCardInfo, buildOpts: { [string]: any }): (Model?, boolean)
	local okDirect, directModel = pcall(VehicleCatalog.BuildVehicle, v.id, buildOpts)
	if okDirect and directModel then
		local mdl = directModel :: Model
		if not isSilentCompactFallback(v.id, mdl) then
			return mdl, false
		end
		mdl:Destroy()
	end

	local fallbackArch = v.buildFallback or BUILD_FALLBACK_ARCHETYPES[v.id] or "Compact"
	local okFb, fbModel = pcall(VehicleCatalog.BuildVehicle, fallbackArch, buildOpts)
	if okFb and fbModel then
		local mdl = fbModel :: Model
		if fallbackArch ~= "Compact" and isSilentCompactFallback(fallbackArch, mdl) then
			local secondFallback = BUILD_FALLBACK_ARCHETYPES[fallbackArch]
			if secondFallback and secondFallback ~= fallbackArch then
				local okFb2, fbModel2 = pcall(VehicleCatalog.BuildVehicle, secondFallback, buildOpts)
				if okFb2 and fbModel2 then
					mdl:Destroy()
					return fbModel2 :: Model, true
				end
			end
		end
		return mdl, true
	end
	return nil, true
end

local function stripRuntimeVehicleThumbInstances(carModel: Model, bodyColor: Color3?, isGoldenDozer: boolean)
	-- Step 1: Single explicit stack walk to anchor visible BaseParts and prune invisible hitboxes/runtime instances
	local toDestroy: { Instance } = {}
	local stack: { Instance } = { carModel }
	local top = 1
	while top > 0 do
		local desc = stack[top]
		stack[top] = nil :: any
		top -= 1
		if desc:IsA("BasePart") then
			if string.find(desc.Name, "WheelCollider", 1, true) ~= nil or desc.Transparency >= 0.98 then
				table.insert(toDestroy, desc)
				continue
			else
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanQuery = false
				desc.CanTouch = false
				desc.CastShadow = false
				if desc:GetAttribute("BodyPaint") == true then
					if isGoldenDozer then
						desc.Color = Color3.fromRGB(255, 205, 46)
						desc.Material = Enum.Material.Metal
						desc.Reflectance = 0.40
					elseif bodyColor then
						desc.Color = bodyColor
					end
				end
			end
		elseif
			desc ~= carModel
			and (
				desc:IsA("Script")
				or desc:IsA("LocalScript")
				or desc:IsA("Constraint")
				or desc:IsA("WeldConstraint")
				or desc:IsA("Motor6D")
				or desc:IsA("JointInstance")
				or desc:IsA("PointLight")
				or desc:IsA("SpotLight")
				or desc:IsA("SurfaceLight")
				or desc:IsA("ParticleEmitter")
				or desc:IsA("Trail")
				or desc:IsA("Beam")
				or desc:IsA("Sound")
				or desc:IsA("BillboardGui")
				or desc:IsA("ProximityPrompt")
			)
		then
			table.insert(toDestroy, desc)
			continue
		end
		for _, ch in ipairs(desc:GetChildren()) do
			top += 1
			stack[top] = ch
		end
	end
	for _, inst in ipairs(toDestroy) do
		if inst.Parent ~= nil then
			inst:Destroy()
		end
	end
end

getOrBuildCachedVehicleRowThumbTemplate = function(v: VehicleCardInfo): Model?
	local existing = cachedVehicleRowThumbTemplates[v.id]
	if existing then
		return existing
	end

	local defaultPaintIdx = 1
	local sigColor = if v.id == "GoldenDozer"
		then Color3.fromRGB(255, 205, 46)
		else (THUMBNAIL_SIGNATURE_COLORS[v.id] or v.primaryColor)

	local buildOpts = {
		PaintIndex = defaultPaintIdx,
		PrimaryColor = sigColor,
		Finish = "Gloss",
		RimIndex = if v.id == "GoldenDozer" then 3 elseif v.baseTier >= 5 then 6 else 1,
		UnderglowIndex = 0,
		CFrame = CFrame.new(Vector3.zero),
	}

	local carModel, usedFallback = buildVehicleCatalogModelWithFallback(v, buildOpts)
	if not carModel then
		return nil
	end

	if v.isSpecialOrVip and usedFallback then
		augmentSpecialOrVipVehicleModel(carModel, v)
	end

	stripRuntimeVehicleThumbInstances(carModel, sigColor, v.id == "GoldenDozer")

	-- Center visual bounding box at origin while keeping strict -Z forward orientation
	carModel.PrimaryPart = nil
	local bboxCF, ext = carModel:GetBoundingBox()
	carModel.WorldPivot = CFrame.new(bboxCF.Position)
	carModel:PivotTo(CFrame.new(Vector3.zero))

	cachedVehicleRowThumbExtents[v.id] = ext
	cachedVehicleRowThumbTemplates[v.id] = carModel
	return carModel
end

-- Builds any of the 24 Playable Vehicles (14 Cash Fleet + 10 Special/Milestone/VIP Combat Rigs including `ValkyrieBuggy` with `CarBody_ArmoredReconBuggy`)
build3DVehicleOrExoticModel = function(v: VehicleCardInfo, applyPlayerCustom: boolean, engVis: number, armVis: number, nitVis: number, plwVis: number, magVis: number): Model?
	local pIdx = if applyPlayerCustom then (previewPaintIdx or getEquippedPaintIdx()) else 1
	local fId = if applyPlayerCustom then (previewFinishId or getEquippedFinishId()) else "Gloss"
	local rIdx = if applyPlayerCustom then (previewRimIdx or getEquippedRimIdx()) else (if v.baseTier >= 5 then 6 else 1)
	local gIdx = if applyPlayerCustom then (if previewGlowIdx ~= nil then previewGlowIdx else getEquippedGlowIdx()) else (if v.isSpecialOrVip then 1 else 0)
	local primaryCol = if applyPlayerCustom
		then (PAINT_OPTIONS[pIdx] or PAINT_OPTIONS[1]).Color
		else (THUMBNAIL_SIGNATURE_COLORS[v.id] or v.primaryColor)

	if v.id == "GoldenDozer" and not applyPlayerCustom then
		primaryCol = Color3.fromRGB(255, 205, 46)
		rIdx = 3
	end

	local buildOpts = {
		PrimaryColor = primaryCol,
		PaintIndex = if applyPlayerCustom then pIdx else nil,
		Finish = fId,
		RimIndex = rIdx,
		UnderglowIndex = gIdx,
		CFrame = CFrame.new(0, 0, 0),
		EngineLevel = engVis,
		ArmorLevel = armVis,
		NitroLevel = nitVis,
		PlowLevel = plwVis,
		MagnetLevel = magVis,
	}

	local carModel, usedFallback = buildVehicleCatalogModelWithFallback(v, buildOpts)
	if not carModel then
		return nil
	end

	if v.isSpecialOrVip and usedFallback then
		augmentSpecialOrVipVehicleModel(carModel, v)
	end

	-- Single one-time stack pass to anchor parts and pre-index BodyPaint, Rims, Trim & Upgrade highlight groups!
	indexAndAnchorVehiclePreviewModel(carModel, v.id == "GoldenDozer")

	if applyPlayerCustom and not v.isSpecialOrVip then
		applyCustomizationToPreviewModel(carModel)
	end

	return carModel
end

type ShowroomTargetSpec = {
	mode: "Weapon" | "Vest" | "Vehicle" | "Diorama",
	weapon: WeaponCardInfo?,
	vest: ArmorVestCardInfo?,
	vehicle: VehicleCardInfo?,
	dioramaId: string?,
}

local function resolveActiveShowroomTarget(): ShowroomTargetSpec
	if activeTab == "Weapons" then
		return { mode = "Weapon", weapon = focusedWeapon }
	elseif activeTab == "Vests" then
		return { mode = "Vest", vest = focusedVest }
	elseif activeTab == "VIP" then
		if focusedVipItem.previewKind == "Vehicle" and focusedVipItem.previewVehicleId then
			local v = VEHICLE_BY_ID[focusedVipItem.previewVehicleId]
			if v then
				return { mode = "Vehicle", vehicle = v }
			end
		elseif focusedVipItem.previewKind == "Weapon" and focusedVipItem.previewWeaponId then
			local w = WEAPON_BY_ID[focusedVipItem.previewWeaponId]
			if w then
				return { mode = "Weapon", weapon = w }
			end
		elseif focusedVipItem.previewKind == "Vest" and focusedVipItem.previewVestId then
			local av = ARMOR_VEST_BY_ID[focusedVipItem.previewVestId]
			if av then
				return { mode = "Vest", vest = av }
			end
		end
		return { mode = "Diorama", dioramaId = focusedVipItem.dioramaId or "DoubleExtractorReactor" }
	elseif activeTab == "Upgrades" then
		local trk = UPGRADE_TRACK_BY_ID[previewTrackHighlight or "WeaponOverclock"] or UPGRADE_TRACKS[1]
		if trk.previewMode == "Weapon" then
			return { mode = "Weapon", weapon = WEAPON_BY_ID[equippedWeaponId] or focusedWeapon }
		elseif trk.previewMode == "Vest" then
			return { mode = "Vest", vest = ARMOR_VEST_BY_ID[equippedVestId] or focusedVest }
		elseif trk.previewMode == "Diorama" and trk.dioramaId then
			return { mode = "Diorama", dioramaId = trk.dioramaId }
		end
		return { mode = "Vehicle", vehicle = VEHICLE_BY_ID[equippedVehicleId] or focusedVehicle }
	elseif activeTab == "Vehicles" then
		return { mode = "Vehicle", vehicle = focusedVehicle }
	else
		return { mode = "Vehicle", vehicle = VEHICLE_BY_ID[equippedVehicleId] or focusedVehicle }
	end
end

local function positionShowroomCameraNow()
	local initRad = math.rad(turntableYaw)
	local initCamPos = Vector3.new(
		previewLookTarget.X + math.sin(initRad) * previewCamDistance,
		previewCamHeight,
		previewLookTarget.Z - math.cos(initRad) * previewCamDistance
	)
	vpCam.CFrame = CFrame.lookAt(initCamPos, previewLookTarget)
end

local function mountCachedShowroomEntry(entry: CachedShowroomEntry)
	entry.lastUsedClock = os.clock()
	if activePreviewModel and activePreviewModel ~= entry.model then
		activePreviewModel.Parent = nil
	end
	activePreviewSignature = entry.sig
	previewLookTarget = entry.lookTarget
	previewCamDistance = entry.camDistance
	previewCamHeight = entry.camHeight
	if entry.model.Parent ~= vpWorld then
		entry.model.Parent = vpWorld
	end
	activePreviewModel = entry.model
	positionShowroomCameraNow()
end

local function rebuild3DShowroomModel()
	local target = resolveActiveShowroomTarget()

	if target.mode == "Weapon" and target.weapon then
		local w = target.weapon
		local tplKey = resolveBestWeaponTemplateName(w) or "fallback"
		local wSig = string.format("WEAPON|%s|%s|%s|%s", w.id, w.attachmentStyle, tplKey, if activeTab == "VIP" then "GOLD" else "STD")
		if activePreviewModel and activePreviewModel.Parent == vpWorld and activePreviewSignature == wSig then
			return
		end
		local cachedEntry = cachedShowroomPool[wSig]
		if cachedEntry and cachedEntry.model then
			mountCachedShowroomEntry(cachedEntry)
			return
		end
		if activePreviewModel then
			activePreviewModel.Parent = nil
			activePreviewModel = nil
		end
		activePreviewSignature = wSig

		local wModel = build3DWeaponShowcaseModel(w, true)
		local bboxCF, extSize = wModel:GetBoundingBox()
		local centerPos = bboxCF.Position
		local maxSpan = math.max(extSize.X, extSize.Z, 2.4)
		local lookTarget = Vector3.new(centerPos.X, centerPos.Y + extSize.Y * 0.06, centerPos.Z)
		local camDist = math.clamp(maxSpan * 1.24, 3.8, 8.2)
		local camHeight = lookTarget.Y + math.clamp(extSize.Y * 0.42 + 0.55, 1.1, 3.1)

		storeShowroomPoolEntry(wSig, wModel, lookTarget, camDist, camHeight)
		mountCachedShowroomEntry(cachedShowroomPool[wSig])
		return
	end

	if target.mode == "Vest" and target.vest then
		local av = target.vest
		local tplReady = if ReplicatedStorage:FindFirstChild("WODMeshTemplates") ~= nil then "tpl" else "proc"
		local vSig = string.format("VEST|%s|%d|%s|%s", av.id, av.tier, tplReady, if activeTab == "VIP" then "GOLD" else "STD")
		if activePreviewModel and activePreviewModel.Parent == vpWorld and activePreviewSignature == vSig then
			return
		end
		local cachedEntry = cachedShowroomPool[vSig]
		if cachedEntry and cachedEntry.model then
			mountCachedShowroomEntry(cachedEntry)
			return
		end
		if activePreviewModel then
			activePreviewModel.Parent = nil
			activePreviewModel = nil
		end
		activePreviewSignature = vSig

		local vestModel = build3DArmorVestShowcaseModel(av, true)
		local bboxCF, extSize = vestModel:GetBoundingBox()
		local centerPos = bboxCF.Position
		local maxSpan = math.max(extSize.X, extSize.Z, 2.8)
		local lookTarget = Vector3.new(centerPos.X, centerPos.Y + extSize.Y * 0.06, centerPos.Z)
		local camDist = math.clamp(maxSpan * 1.38, 4.5, 8.2)
		local camHeight = lookTarget.Y + math.clamp(extSize.Y * 0.36 + 0.55, 1.2, 3.2)

		storeShowroomPoolEntry(vSig, vestModel, lookTarget, camDist, camHeight)
		mountCachedShowroomEntry(cachedShowroomPool[vSig])
		return
	end

	if target.mode == "Diorama" and target.dioramaId then
		local dId = target.dioramaId
		local tplReady = if ReplicatedStorage:FindFirstChild("WODMeshTemplates") ~= nil then "tpl" else "proc"
		local dSig = string.format("DIORAMA|%s|%s|%s", dId, tplReady, if activeTab == "VIP" then "GOLD" else "STD")
		if activePreviewModel and activePreviewModel.Parent == vpWorld and activePreviewSignature == dSig then
			return
		end
		local cachedEntry = cachedShowroomPool[dSig]
		if cachedEntry and cachedEntry.model then
			mountCachedShowroomEntry(cachedEntry)
			return
		end
		if activePreviewModel then
			activePreviewModel.Parent = nil
			activePreviewModel = nil
		end
		activePreviewSignature = dSig

		local dModel = build3DDioramaShowcaseModel(dId, true)
		local bboxCF, extSize = dModel:GetBoundingBox()
		local centerPos = bboxCF.Position
		local maxSpan = math.max(extSize.X, extSize.Z, 3.2)
		local lookTarget = Vector3.new(centerPos.X, centerPos.Y + extSize.Y * 0.08, centerPos.Z)
		local camDist = math.clamp(maxSpan * 1.38, 5.2, 9.6)
		local camHeight = lookTarget.Y + math.clamp(extSize.Y * 0.52 + 0.9, 1.8, 4.2)

		storeShowroomPoolEntry(dSig, dModel, lookTarget, camDist, camHeight)
		mountCachedShowroomEntry(cachedShowroomPool[dSig])
		return
	end

	local previewVeh = target.vehicle or VEHICLE_BY_ID[equippedVehicleId] or focusedVehicle
	local applyCustom = (activeTab == "Customize" or (not previewVeh.isSpecialOrVip and previewVeh.id == equippedVehicleId))

	local engVis = scaleTo5VisualTier(math.max(getUpgradeLevel("Engine"), getUpgradeLevel("Turbo")))
	local armVis = scaleTo5VisualTier(math.max(getUpgradeLevel("Armor"), getUpgradeLevel("Rollcage")))
	local nitVis = scaleTo5VisualTier(getUpgradeLevel("Nitro"))
	local plwVis = scaleTo5VisualTier(getUpgradeLevel("Plow"))
	local magVis = scaleTo5VisualTier(getUpgradeLevel("BountyMagnet"))

	if activeTab == "Upgrades" and previewTrackHighlight then
		if previewTrackHighlight == "Engine" or previewTrackHighlight == "Turbo" then
			engVis = math.max(engVis, 3)
		elseif previewTrackHighlight == "Armor" or previewTrackHighlight == "Rollcage" then
			armVis = math.max(armVis, 3)
		elseif previewTrackHighlight == "Nitro" then
			nitVis = math.max(nitVis, 3)
		elseif previewTrackHighlight == "Plow" then
			plwVis = math.max(plwVis, 3)
		elseif previewTrackHighlight == "BountyMagnet" then
			magVis = math.max(magVis, 3)
		end
	end

	local tplReady = if ReplicatedStorage:FindFirstChild("WODMeshTemplates") ~= nil then "tpl" else "proc"
	local baseVehSig = string.format(
		"VEHICLE|%s|%s|%d|%d|%d|%d|%d",
		previewVeh.id,
		tplReady,
		engVis,
		armVis,
		nitVis,
		plwVis,
		magVis
	)

	local cachedVehEntry = cachedShowroomPool[baseVehSig]
	if cachedVehEntry and cachedVehEntry.model then
		local cachedCar = cachedVehEntry.model
		if not previewVeh.isSpecialOrVip then
			if applyCustom then
				applyCustomizationToPreviewModel(cachedCar)
			else
				applySignaturePaintToIndexedVehicle(cachedCar, previewVeh)
			end
		end
		highlight3DUpgradePartOnModel(cachedCar, if activeTab == "Upgrades" then previewTrackHighlight else nil)
		mountCachedShowroomEntry(cachedVehEntry)
		return
	end

	if activePreviewModel then
		activePreviewModel.Parent = nil
		activePreviewModel = nil
	end
	activePreviewSignature = baseVehSig

	local carModel = build3DVehicleOrExoticModel(previewVeh, applyCustom, engVis, armVis, nitVis, plwVis, magVis)
	if not carModel then
		return
	end

	local bboxCF, extSize = carModel:GetBoundingBox()
	local centerPos = bboxCF.Position
	local bottomY = centerPos.Y - extSize.Y * 0.5
	local maxSpan = math.max(extSize.X, extSize.Z, 12)
	local pedestalDiam = math.max(21.5, maxSpan * 1.16)
	local lookTarget = Vector3.new(centerPos.X, centerPos.Y + extSize.Y * 0.04, centerPos.Z)
	local camDist = math.clamp(maxSpan * 1.18, 17.5, 31.0)
	local camHeight = lookTarget.Y + math.clamp(extSize.Y * 0.68 + 2.0, 4.6, 9.8)

	local floorGlow = carModel:FindFirstChild("PreviewUnderglowFloor")
	if floorGlow and floorGlow:IsA("BasePart") then
		floorGlow.CFrame = CFrame.new(centerPos.X, bottomY + 0.05, centerPos.Z) * CFrame.Angles(0, 0, math.rad(90))
	end

	local ringCol = if previewVeh.isSpecialOrVip then SEMANTIC.Gold else Color3.fromRGB(122, 134, 152)
	makeAnchoredPreviewPart(carModel, "ShowroomTurntable", Vector3.new(0.28, pedestalDiam, pedestalDiam), CFrame.new(centerPos.X, bottomY - 0.16, centerPos.Z) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(22, 27, 36), Enum.Material.Metal, Enum.PartType.Cylinder, 0.14)
	makeAnchoredPreviewPart(carModel, "ShowroomTurntableRing", Vector3.new(0.08, pedestalDiam + 0.34, pedestalDiam + 0.34), CFrame.new(centerPos.X, bottomY - 0.18, centerPos.Z) * CFrame.Angles(0, 0, math.rad(90)), ringCol, Enum.Material.Metal, Enum.PartType.Cylinder, 0.24, 0.16)

	highlight3DUpgradePartOnModel(carModel, if activeTab == "Upgrades" then previewTrackHighlight else nil)

	storeShowroomPoolEntry(baseVehSig, carModel, lookTarget, camDist, camHeight)
	mountCachedShowroomEntry(cachedShowroomPool[baseVehSig])
end

--------------------------------------------------------------------------------
-- 10. Right Showroom High-Contrast Stat Inspector & Full-Width Primary CTA
--------------------------------------------------------------------------------
local function stylePrimaryCTA(mode: "Active" | "Equipped" | "BuyReady" | "Locked" | "Robux" | "Milestone", labelText: string)
	actionBtn.Text = labelText
	local bgCol = SEMANTIC.Gold
	local txtCol = THEME.DarkInk
	local stCol = THEME.ExoticGoldBright
	local stThick = 1.5
	local stTrans = 0.0

	if mode == "Equipped" then
		bgCol = SEMANTIC.Emerald
		txtCol = Color3.fromRGB(6, 19, 14)
		stCol = Color3.fromRGB(52, 211, 153)
		stThick = 1.5
		stTrans = 0.0
	elseif mode == "BuyReady" or mode == "Robux" or mode == "Active" or mode == "Milestone" then
		bgCol = SEMANTIC.Gold
		txtCol = THEME.DarkInk
		stCol = THEME.ExoticGoldBright
		stThick = 1.5
		stTrans = 0.0
	else
		bgCol = THEME.BtnMuted
		txtCol = THEME.TextSecondary
		stCol = THEME.WalletBorder
		stThick = 1.0
		stTrans = 0.0
	end

	actionBtn.BackgroundColor3 = bgCol
	actionBtn.TextColor3 = txtCol
	actionBtnHighlight.refreshBase(stCol, stThick, stTrans)
end

local function setCategoryBadge(text: string, tone: "Equipped" | "Gold" | "Neutral")
	previewCategoryLbl.Text = string.upper(text)
	if tone == "Equipped" then
		previewCategoryLbl.TextColor3 = SEMANTIC.Emerald
		previewCategoryStroke.Color = SEMANTIC.Emerald
	elseif tone == "Gold" then
		previewCategoryLbl.TextColor3 = SEMANTIC.Gold
		previewCategoryStroke.Color = SEMANTIC.Gold
	else
		previewCategoryLbl.TextColor3 = THEME.TextOwned
		previewCategoryStroke.Color = THEME.WalletBorder
	end
end

refreshShowroomPanel = function()
	local cash = getPlayerCash()
	local cores = getPlayerCores()
	local playerLvl = getPlayerLevel()
	cashLabel.Text = formatNumber(cash)
	coresLabel.Text = formatNumber(cores) .. " CORES"

	local boothSpec = if lockedBoothScope then BOOTH_SCOPE_SPECS[lockedBoothScope] else nil

	if activeTab == "Weapons" then
		titleLabel.Text = if boothSpec then boothSpec.headerTitle else "ARMORY"
		local eqName = (WEAPON_BY_ID[equippedWeaponId] or WEAPON_ITEMS[1]).displayName
		setAmbientBannerHint(string.format("24 TACTICAL WEAPONS  |  EQUIPPED: %s", eqName))
	elseif activeTab == "Vehicles" then
		titleLabel.Text = if boothSpec then boothSpec.headerTitle else "VEHICLE SHOWROOM"
		local eqCarName = (VEHICLE_BY_ID[equippedVehicleId] or VEHICLE_CLASSES[1]).name
		setAmbientBannerHint(string.format("24 COMBAT VEHICLES  |  ACTIVE: %s", eqCarName))
	elseif activeTab == "Vests" then
		titleLabel.Text = if boothSpec then boothSpec.headerTitle else "TACTICAL ARMOR"
		local eqVestObj = ARMOR_VEST_BY_ID[equippedVestId] or ARMOR_VEST_ITEMS[1]
		setAmbientBannerHint(string.format("10 ARMOR RIGS  |  EQUIPPED: %s (+%d SHIELD)", eqVestObj.name, eqVestObj.bonusShield))
	elseif activeTab == "Upgrades" then
		titleLabel.Text = if boothSpec then boothSpec.headerTitle else "TECH UPGRADES"
		local recTrackId = computeRecommendedUpgradeTrackId()
		local recTrack = if recTrackId then UPGRADE_TRACK_BY_ID[recTrackId] else nil
		if recTrack then
			setAmbientBannerHint(string.format("16 UPGRADE TRACKS  |  RECOMMENDED: %s", recTrack.title))
		else
			setAmbientBannerHint("16 WEAPON, ARMOR & VEHICLE UPGRADE TRACKS")
		end
	elseif activeTab == "Customize" then
		titleLabel.Text = if boothSpec then boothSpec.headerTitle else "VEHICLE CUSTOMIZATION"
		setAmbientBannerHint("PAINTS, 3D ROOF KITS, RIMS & UNDERGLOW")
	else
		titleLabel.Text = if boothSpec then boothSpec.headerTitle else "VIP STORE"
		setAmbientBannerHint("EXOTIC VEHICLES, MYTHIC WEAPONS, PASSES & SUPPLY VAULTS")
	end
	if BoothScopeUI.refreshChrome then
		BoothScopeUI.refreshChrome()
	end

	local function setStatRow(idx: number, rowTitle: string, baseNorm: number, totalNorm: number, compareNorm: number, textVal: string, useGoldFill: boolean?, isBetter: boolean?)
		local row = statGraphs[idx]
		if not row then
			return
		end
		row.nameLabel.Text = rowTitle
		local b = math.clamp(baseNorm, 0.06, 1.0)
		local c = math.clamp(compareNorm, 0.0, 1.0)
		local primaryFill = if useGoldFill then SEMANTIC.Gold else THEME.TextPrimary
		if isBetter then
			local t = math.clamp(math.max(b, totalNorm, if c > 0 then (c + 0.07) else 0.14), 0.14, 1.0)
			local baseShown = if c > 0
				then math.clamp(c, 0.04, math.max(0.05, t - 0.07))
				else math.max(0.05, t - 0.18)
			row.compareBar.Size = UDim2.fromScale(baseShown, 1)
			row.baseBar.Size = UDim2.fromScale(baseShown, 1)
			row.deltaBar.Size = UDim2.fromScale(t, 1)
			row.deltaBar.BackgroundColor3 = SEMANTIC.Emerald
		else
			local t = math.clamp(math.max(b, totalNorm), 0.06, 1.0)
			row.compareBar.Size = UDim2.fromScale(c, 1)
			row.baseBar.Size = UDim2.fromScale(b, 1)
			row.deltaBar.Size = UDim2.fromScale(t, 1)
			row.deltaBar.BackgroundColor3 = primaryFill
		end
		row.baseBar.BackgroundColor3 = primaryFill
		row.valLabel.Text = textVal
		row.valLabel.TextColor3 = if isBetter then SEMANTIC.Emerald else THEME.TextPrimary
	end

	-- 1) ARMOR VESTS TAB
	if activeTab == "Vests" then
		local v = focusedVest
		local eqV = ARMOR_VEST_BY_ID[equippedVestId] or ARMOR_VEST_ITEMS[1]
		local platingLvl = getUpgradeLevel("VestPlating")
		local dashLvl = getUpgradeLevel("DashThrusters")
		local platingBonus = (platingLvl - 1) * 12
		local dashBonus = (dashLvl - 1) * 2

		local totalShield = v.bonusShield + platingBonus
		local eqTotalShield = eqV.bonusShield + platingBonus
		local shieldDiff = totalShield - eqTotalShield

		local drDiff = v.damageReductionPct - eqV.damageReductionPct
		local mobSpd = v.moveSpeedPct + math.floor(dashBonus * 0.25)
		local eqMobSpd = eqV.moveSpeedPct + math.floor(dashBonus * 0.25)
		local mobDiff = mobSpd - eqMobSpd

		local hazOcScore = v.hazardResistPct * 0.6 + v.overclockPct * 2.2
		local eqHazOcScore = eqV.hazardResistPct * 0.6 + eqV.overclockPct * 2.2

		local isRec = (computeRecommendedArmorVestId() == v.id)
		local unlocked = isArmorVestUnlocked(v.id)
		local isEq = (v.id == equippedVestId)

		previewItemTitle.Text = v.name
		previewRoleSubtitle.Text = stripRolePrefix(v.description)
		previewRoleSubtitle.TextColor3 = THEME.TextSecondary
		setCategoryBadge(
			if isEq then "EQUIPPED"
			elseif isRec then "RECOMMENDED"
			elseif unlocked then "OWNED"
			else string.format("TIER %d ARMOR", v.tier),
			if isEq then "Equipped" elseif isRec then "Gold" else "Neutral"
		)

		setStatRow(
			1,
			"SHIELD BONUS",
			math.clamp(totalShield / 360, 0.08, 1.0),
			math.clamp(totalShield / 360, 0.08, 1.0),
			math.clamp(eqTotalShield / 360, 0.08, 1.0),
			if shieldDiff > 0 then string.format("+%d HP (+%d)", totalShield, shieldDiff) else string.format("+%d SHIELD HP", totalShield),
			false,
			shieldDiff > 0
		)
		setStatRow(
			2,
			"DAMAGE REDUCTION",
			math.clamp(v.damageReductionPct / 54, 0.08, 1.0),
			math.clamp(v.damageReductionPct / 54, 0.08, 1.0),
			math.clamp(eqV.damageReductionPct / 54, 0.08, 1.0),
			if drDiff > 0 then string.format("%d%% (+%d%%)", v.damageReductionPct, drDiff) else string.format("%d%% REDUCTION", v.damageReductionPct),
			false,
			drDiff > 0
		)
		setStatRow(
			3,
			"MOBILITY & DASH",
			math.clamp(mobSpd / 18, 0.08, 1.0),
			math.clamp(mobSpd / 18, 0.08, 1.0),
			math.clamp(eqMobSpd / 18, 0.08, 1.0),
			if mobDiff > 0 then string.format("+%d%% (+%d%%)", mobSpd, mobDiff) else string.format("+%d%% SPEED", mobSpd),
			false,
			mobDiff > 0
		)
		setStatRow(
			4,
			"HAZARD & OVERCLOCK",
			math.clamp(hazOcScore / 72, 0.08, 1.0),
			math.clamp(hazOcScore / 72, 0.08, 1.0),
			math.clamp(eqHazOcScore / 72, 0.08, 1.0),
			string.format("%d%% HAZARD  |  +%d%% DMG", v.hazardResistPct, v.overclockPct),
			false,
			hazOcScore > eqHazOcScore + 0.5
		)

		local hasCashCost = (v.cost > 0 or v.coreCost > 0)
		local affordable = (not unlocked) and hasCashCost and (cash >= v.cost) and (cores >= v.coreCost)
		local vestBuyText = if v.coreCost > 0
			then string.format("BUY - $%s + %d CORES", formatNumber(v.cost), v.coreCost)
			else string.format("BUY - $%s", formatNumber(v.cost))

		if isEq and unlocked then
			stylePrimaryCTA("Equipped", "EQUIPPED")
		elseif unlocked then
			stylePrimaryCTA("Active", "EQUIP ARMOR")
		elseif affordable then
			stylePrimaryCTA("BuyReady", vestBuyText)
		elseif v.gamePassKey and v.robuxPrice and not hasCashCost then
			stylePrimaryCTA("Robux", string.format("UNLOCK - %d ROBUX", v.robuxPrice))
		elseif not hasCashCost and v.milestoneLevel then
			if playerLvl >= v.milestoneLevel then
				stylePrimaryCTA("Milestone", string.format("CLAIM LV.%d ARMOR", v.milestoneLevel))
			else
				stylePrimaryCTA("Locked", string.format("LOCKED - LEVEL %d", v.milestoneLevel))
			end
		else
			stylePrimaryCTA("Locked", vestBuyText)
		end

		rebuild3DShowroomModel()
		return
	end

	-- 2) VIP TAB
	if activeTab == "VIP" then
		local vip = focusedVipItem
		local owned = isVipItemOwned(vip)
		previewItemTitle.Text = vip.title
		previewRoleSubtitle.Text = vip.subtitle
		previewRoleSubtitle.TextColor3 = THEME.TextSecondary
		setCategoryBadge(
			if owned then "OWNED VIP"
			elseif vip.previewKind == "Vehicle" then "VIP VEHICLE"
			elseif vip.previewKind == "Vest" then "TIER 10 WAR-RIG"
			elseif vip.previewKind == "Weapon" then "MYTHIC WEAPON"
			elseif vip.isPass then "GAME PASS"
			else "SUPPLY VAULT",
			if owned then "Equipped" else "Gold"
		)

		if vip.previewKind == "Vehicle" and vip.previewVehicleId and VEHICLE_BY_ID[vip.previewVehicleId] then
			local v = VEHICLE_BY_ID[vip.previewVehicleId]
			local eqVeh = VEHICLE_BY_ID[equippedVehicleId] or VEHICLE_CLASSES[1]
			setStatRow(1, "TOP SPEED", v.topSpeed / 125, v.topSpeed / 125, eqVeh.topSpeed / 125, if v.topSpeed > eqVeh.topSpeed then string.format("%d MPH (+%d)", v.topSpeed, v.topSpeed - eqVeh.topSpeed) else string.format("%d MPH", v.topSpeed), true, v.topSpeed > eqVeh.topSpeed)
			setStatRow(2, "ACCELERATION", v.accel / 60, v.accel / 60, eqVeh.accel / 60, if v.accel > eqVeh.accel then string.format("%d PWR (+%d)", v.accel, v.accel - eqVeh.accel) else string.format("%d PWR", v.accel), true, v.accel > eqVeh.accel)
			setStatRow(3, "ARMOR HP", v.maxHealth / 1550, v.maxHealth / 1550, eqVeh.maxHealth / 1550, if v.maxHealth > eqVeh.maxHealth then string.format("%s HP (+%s)", formatNumber(v.maxHealth), formatNumber(v.maxHealth - eqVeh.maxHealth)) else string.format("%s HP", formatNumber(v.maxHealth)), true, v.maxHealth > eqVeh.maxHealth)
			setStatRow(4, "EXOTIC PERK", 1.0, 1.0, 0, string.upper(v.exoticPerk), true, true)

			if owned then
				local isEq = (equippedVehicleId == v.id)
				stylePrimaryCTA(if isEq then "Equipped" else "Active", if isEq then "SPAWN VEHICLE" else "DRIVE VEHICLE")
			else
				stylePrimaryCTA("Robux", string.format("UNLOCK - %d ROBUX", vip.priceRobux))
			end
		elseif vip.previewKind == "Vest" and vip.previewVestId and ARMOR_VEST_BY_ID[vip.previewVestId] then
			local av = ARMOR_VEST_BY_ID[vip.previewVestId]
			local eqV = ARMOR_VEST_BY_ID[equippedVestId] or ARMOR_VEST_ITEMS[1]
			local platingBonus = (getUpgradeLevel("VestPlating") - 1) * 12
			local dashBonus = (getUpgradeLevel("DashThrusters") - 1) * 2
			local totalShield = av.bonusShield + platingBonus
			local eqTotalShield = eqV.bonusShield + platingBonus
			local shieldDiff = totalShield - eqTotalShield
			local drDiff = av.damageReductionPct - eqV.damageReductionPct
			local mobSpd = av.moveSpeedPct + math.floor(dashBonus * 0.25)
			local eqMobSpd = eqV.moveSpeedPct + math.floor(dashBonus * 0.25)
			local mobDiff = mobSpd - eqMobSpd
			local hazOcScore = av.hazardResistPct * 0.6 + av.overclockPct * 2.2
			local eqHazOcScore = eqV.hazardResistPct * 0.6 + eqV.overclockPct * 2.2

			setStatRow(
				1,
				"SHIELD BONUS",
				math.clamp(totalShield / 360, 0.08, 1.0),
				math.clamp(totalShield / 360, 0.08, 1.0),
				math.clamp(eqTotalShield / 360, 0.08, 1.0),
				if shieldDiff > 0 then string.format("+%d HP (+%d)", totalShield, shieldDiff) else string.format("+%d SHIELD HP", totalShield),
				true,
				shieldDiff > 0
			)
			setStatRow(
				2,
				"DAMAGE REDUCTION",
				math.clamp(av.damageReductionPct / 54, 0.08, 1.0),
				math.clamp(av.damageReductionPct / 54, 0.08, 1.0),
				math.clamp(eqV.damageReductionPct / 54, 0.08, 1.0),
				if drDiff > 0 then string.format("%d%% (+%d%%)", av.damageReductionPct, drDiff) else string.format("%d%% REDUCTION", av.damageReductionPct),
				true,
				drDiff > 0
			)
			setStatRow(
				3,
				"MOBILITY & DASH",
				math.clamp(mobSpd / 18, 0.08, 1.0),
				math.clamp(mobSpd / 18, 0.08, 1.0),
				math.clamp(eqMobSpd / 18, 0.08, 1.0),
				if mobDiff > 0 then string.format("+%d%% (+%d%%)", mobSpd, mobDiff) else string.format("+%d%% SPEED", mobSpd),
				true,
				mobDiff > 0
			)
			setStatRow(
				4,
				"HAZARD & OVERCLOCK",
				math.clamp(hazOcScore / 72, 0.08, 1.0),
				math.clamp(hazOcScore / 72, 0.08, 1.0),
				math.clamp(eqHazOcScore / 72, 0.08, 1.0),
				string.format("%d%% HAZARD  |  +%d%% DMG", av.hazardResistPct, av.overclockPct),
				true,
				hazOcScore > eqHazOcScore + 0.5
			)

			if owned then
				local isEq = (equippedVestId == av.id)
				stylePrimaryCTA(if isEq then "Equipped" else "Active", if isEq then "EQUIPPED" else "EQUIP ARMOR")
			else
				stylePrimaryCTA("Robux", string.format("UNLOCK - %d ROBUX", vip.priceRobux))
			end
		elseif vip.previewKind == "Weapon" and vip.previewWeaponId and WEAPON_BY_ID[vip.previewWeaponId] then
			local w = WEAPON_BY_ID[vip.previewWeaponId]
			local eqW = WEAPON_BY_ID[equippedWeaponId] or WEAPON_ITEMS[1]
			local overclockLvl = getUpgradeLevel("WeaponOverclock")
			local servosLvl = getUpgradeLevel("ReloadServos")
			local coolingLvl = getUpgradeLevel("Turbo")
			local eqVest = ARMOR_VEST_BY_ID[equippedVestId]
			local vestOcBonus = if eqVest then (eqVest.overclockPct * 0.01) else 0
			local overclockMult = 1.0 + (overclockLvl - 1) * 0.08 + vestOcBonus
			local coolingMult = 1.0 + (coolingLvl - 1) * 0.03 + (servosLvl - 1) * 0.035

			local boostedDmg = math.floor((w.damage * math.max(1, w.pellets)) * overclockMult + 0.5)
			local eqBoostedDmg = math.floor((eqW.damage * math.max(1, eqW.pellets)) * overclockMult + 0.5)
			local dmgDiff = boostedDmg - eqBoostedDmg

			local boostedRps = (1.0 / math.max(0.04, w.fireInterval)) * coolingMult
			local eqBoostedRps = (1.0 / math.max(0.04, eqW.fireInterval)) * coolingMult
			local rpsDiff = boostedRps - eqBoostedRps

			local blastScore = math.clamp((w.splashRadius * 3.5 + math.max(1, w.chainCount) * 14 + w.range * 0.2) / 140, 0.22, 1.0)
			local eqBlastScore = math.clamp((eqW.splashRadius * 3.5 + math.max(1, eqW.chainCount) * 14 + eqW.range * 0.2) / 140, 0.14, 1.0)
			local handDiff = w.handlingScore - eqW.handlingScore

			setStatRow(
				1,
				"DAMAGE",
				math.clamp((boostedDmg / 2650) ^ 0.45, 0.12, 1.0),
				math.clamp((boostedDmg / 2650) ^ 0.45, 0.12, 1.0),
				math.clamp((eqBoostedDmg / 2650) ^ 0.45, 0.10, 1.0),
				if dmgDiff > 0 then string.format("%s DMG (+%s)", formatNumber(boostedDmg), formatNumber(dmgDiff)) else string.format("%s DMG", formatNumber(boostedDmg)),
				true,
				dmgDiff > 0
			)
			setStatRow(
				2,
				"FIRE RATE",
				math.clamp(boostedRps / 14.0, 0.12, 1.0),
				math.clamp(boostedRps / 14.0, 0.12, 1.0),
				math.clamp(eqBoostedRps / 14.0, 0.12, 1.0),
				if rpsDiff > 0.08 then string.format("%.1f/S (+%.1f)", boostedRps, rpsDiff) else string.format("%.1f/S", boostedRps),
				true,
				rpsDiff > 0.08
			)
			setStatRow(
				3,
				"BLAST & CHAIN",
				blastScore,
				blastScore,
				eqBlastScore,
				string.format("%dM BLAST  |  %dX CHAIN", math.floor(w.splashRadius), math.max(1, w.chainCount)),
				true,
				(w.id ~= eqW.id) and (blastScore > eqBlastScore)
			)
			setStatRow(
				4,
				"SPECIAL EFFECT",
				math.clamp(w.handlingScore / 100, 0.18, 1.0),
				math.clamp(w.handlingScore / 100, 0.18, 1.0),
				math.clamp(eqW.handlingScore / 100, 0.18, 1.0),
				if handDiff > 0 then string.format("%s (+%d)", string.upper(w.specialEffect), handDiff) else string.format("%s", string.upper(w.specialEffect)),
				true,
				(w.id ~= eqW.id) and (handDiff >= 0)
			)

			if owned then
				local isEq = (equippedWeaponId == w.id)
				stylePrimaryCTA(if isEq then "Equipped" else "Active", if isEq then "EQUIPPED" else "USE WEAPON")
			else
				stylePrimaryCTA("Robux", string.format("UNLOCK - %d ROBUX", vip.priceRobux))
			end
		else
			local bars = vip.benefitBars or {}
			for idx = 1, 4 do
				local b = bars[idx]
				if b then
					setStatRow(idx, b.label, b.fillNorm, b.fillNorm, 0, b.valueText, true, true)
				end
			end
			if owned then
				stylePrimaryCTA("Equipped", "ACTIVE PASS")
			else
				stylePrimaryCTA("Robux", string.format("UNLOCK - %d ROBUX", vip.priceRobux))
			end
		end

		rebuild3DShowroomModel()
		return
	end

	-- 3) UPGRADES TAB
	if activeTab == "Upgrades" then
		local focTrack = UPGRADE_TRACK_BY_ID[previewTrackHighlight or "WeaponOverclock"] or UPGRADE_TRACKS[1]
		local trkLvl = getUpgradeLevel(focTrack.id)
		local trkCost = getUpgradeNextCost(focTrack.id, trkLvl)
		local trkCoreCost = getUpgradeNextCoreCost(focTrack.id, trkLvl)
		local isRec = (computeRecommendedUpgradeTrackId() == focTrack.id)

		local groupLabel = if focTrack.group == "WeaponCrit"
			then "WEAPON TECH"
			elseif focTrack.group == "VestDash" then "ARMOR TECH"
			else "VEHICLE TECH"

		setCategoryBadge(if isRec then "RECOMMENDED" else groupLabel, if isRec then "Gold" else "Neutral")
		previewItemTitle.Text = focTrack.title
		previewRoleSubtitle.Text = focTrack.beforeAfterText(trkLvl, MAX_UPGRADE_LEVEL) .. " - " .. stripRolePrefix(focTrack.howItHelps)
		previewRoleSubtitle.TextColor3 = THEME.TextSecondary

		local progNorm = trkLvl / MAX_UPGRADE_LEVEL
		local nextNorm = math.min(1.0, (trkLvl + 1) / MAX_UPGRADE_LEVEL)

		if focTrack.group == "WeaponCrit" then
			local ovLvl = getUpgradeLevel("WeaponOverclock")
			local wpLvl = getUpgradeLevel("WeakpointOptics")
			local rlLvl = getUpgradeLevel("ReloadServos")
			local tuLvl = getUpgradeLevel("RoofTurretCore")
			setStatRow(1, "TRACK LEVEL", progNorm, nextNorm, progNorm, if trkLvl < MAX_UPGRADE_LEVEL then string.format("LV.%d -> LV.%d", trkLvl, trkLvl + 1) else "MAX LEVEL 30", true, trkLvl < MAX_UPGRADE_LEVEL)
			setStatRow(2, "WEAPON DAMAGE", math.max(0.08, ovLvl / MAX_UPGRADE_LEVEL), math.max(0.08, ovLvl / MAX_UPGRADE_LEVEL), 0, string.format("+%d%% DAMAGE", (ovLvl - 1) * 8), false, ovLvl > 1)
			setStatRow(3, "CRIT & CYCLING", math.max(0.08, math.max(wpLvl, rlLvl) / MAX_UPGRADE_LEVEL), math.max(0.08, math.max(wpLvl, rlLvl) / MAX_UPGRADE_LEVEL), 0, string.format("+%d%% CRIT  |  +%d%% RATE", (wpLvl - 1) * 5, math.floor((rlLvl - 1) * 3.5 + 0.5)), false, wpLvl > 1 or rlLvl > 1)
			setStatRow(4, "ROOF TURRET", math.max(0.08, tuLvl / MAX_UPGRADE_LEVEL), math.max(0.08, tuLvl / MAX_UPGRADE_LEVEL), 0, string.format("+%d%% TURRET DMG", (tuLvl - 1) * 12), false, tuLvl > 1)
		elseif focTrack.group == "VestDash" then
			local shLvl = getUpgradeLevel("ExoShield")
			local vpLvl = getUpgradeLevel("VestPlating")
			local dsLvl = getUpgradeLevel("DashThrusters")
			local exLvl = getUpgradeLevel("CoreExtractor")
			setStatRow(1, "TRACK LEVEL", progNorm, nextNorm, progNorm, if trkLvl < MAX_UPGRADE_LEVEL then string.format("LV.%d -> LV.%d", trkLvl, trkLvl + 1) else "MAX LEVEL 30", true, trkLvl < MAX_UPGRADE_LEVEL)
			setStatRow(2, "BONUS SHIELD", math.max(0.08, math.max(shLvl, vpLvl) / MAX_UPGRADE_LEVEL), math.max(0.08, math.max(shLvl, vpLvl) / MAX_UPGRADE_LEVEL), 0, string.format("+%d SHIELD HP", (shLvl - 1) * 18 + (vpLvl - 1) * 12), false, shLvl > 1 or vpLvl > 1)
			setStatRow(3, "DASH MOBILITY", math.max(0.08, dsLvl / MAX_UPGRADE_LEVEL), math.max(0.08, dsLvl / MAX_UPGRADE_LEVEL), 0, string.format("+%d%% SPEED", (dsLvl - 1) * 2), false, dsLvl > 1)
			setStatRow(4, "CORE YIELD", math.max(0.08, exLvl / MAX_UPGRADE_LEVEL), math.max(0.08, exLvl / MAX_UPGRADE_LEVEL), 0, string.format("+%d%% CASH & CORES", (exLvl - 1) * 10), false, exLvl > 1)
		else
			local eqVeh = VEHICLE_BY_ID[equippedVehicleId] or VEHICLE_CLASSES[1]
			local engLvl = getUpgradeLevel("Engine")
			local armLvl = getUpgradeLevel("Armor")
			local plwLvl = getUpgradeLevel("Plow")
			setStatRow(1, "TRACK LEVEL", progNorm, nextNorm, progNorm, if trkLvl < MAX_UPGRADE_LEVEL then string.format("LV.%d -> LV.%d", trkLvl, trkLvl + 1) else "MAX LEVEL 30", true, trkLvl < MAX_UPGRADE_LEVEL)
			setStatRow(2, "TOP SPEED", math.min(1, (eqVeh.topSpeed * (1 + 0.03 * (engLvl - 1))) / 155), math.min(1, (eqVeh.topSpeed * (1 + 0.03 * (engLvl - 1))) / 155), 0, string.format("+%d%% TOP SPEED", (engLvl - 1) * 3), false, engLvl > 1)
			setStatRow(3, "CHASSIS ARMOR", math.min(1, (eqVeh.maxHealth * (1 + 0.12 * (armLvl - 1))) / 2800), math.min(1, (eqVeh.maxHealth * (1 + 0.12 * (armLvl - 1))) / 2800), 0, string.format("+%d%% ARMOR HP", (armLvl - 1) * 12), false, armLvl > 1)
			setStatRow(4, "SMASH TIER", computeSmashTier(eqVeh.baseTier, plwLvl) / 6, computeSmashTier(eqVeh.baseTier, plwLvl) / 6, 0, string.format("TIER %d (+%d%%)", computeSmashTier(eqVeh.baseTier, plwLvl), (plwLvl - 1) * 10), false, plwLvl > 1)
		end

		if not trkCost or trkLvl >= MAX_UPGRADE_LEVEL then
			stylePrimaryCTA("Equipped", "MAX LEVEL")
		else
			local upgCtaText = if trkCoreCost > 0
				then string.format("UPGRADE - $%s + %d CORES", formatNumber(trkCost), trkCoreCost)
				else string.format("UPGRADE - $%s", formatNumber(trkCost))
			if cash >= trkCost and cores >= trkCoreCost then
				stylePrimaryCTA("BuyReady", upgCtaText)
			else
				stylePrimaryCTA("Locked", upgCtaText)
			end
		end

		rebuild3DShowroomModel()
		return
	end

	-- 4) WEAPONS TAB
	if activeTab == "Weapons" then
		local w = focusedWeapon
		local eqW = WEAPON_BY_ID[equippedWeaponId] or WEAPON_ITEMS[1]
		local overclockLvl = getUpgradeLevel("WeaponOverclock")
		local servosLvl = getUpgradeLevel("ReloadServos")
		local coolingLvl = getUpgradeLevel("Turbo")
		local eqVest = ARMOR_VEST_BY_ID[equippedVestId]
		local vestOcBonus = if eqVest then (eqVest.overclockPct * 0.01) else 0
		local overclockMult = 1.0 + (overclockLvl - 1) * 0.08 + vestOcBonus
		local coolingMult = 1.0 + (coolingLvl - 1) * 0.03 + (servosLvl - 1) * 0.035

		local baseDmg = w.damage * math.max(1, w.pellets)
		local boostedDmg = math.floor(baseDmg * overclockMult + 0.5)
		local eqBoostedDmg = math.floor((eqW.damage * math.max(1, eqW.pellets)) * overclockMult + 0.5)
		local dmgDiff = boostedDmg - eqBoostedDmg

		local boostedRps = (1.0 / math.max(0.04, w.fireInterval)) * coolingMult
		local eqBoostedRps = (1.0 / math.max(0.04, eqW.fireInterval)) * coolingMult
		local rpsDiff = boostedRps - eqBoostedRps

		local meters = math.floor(w.range / 3.5 + 0.5)
		local eqMeters = math.floor(eqW.range / 3.5 + 0.5)
		local rangeDiff = meters - eqMeters

		local handDiff = w.handlingScore - eqW.handlingScore

		local totalFirepowerNorm = math.clamp((boostedDmg / 2650) ^ 0.45, 0.10, 1.0)
		local eqFirepowerNorm = math.clamp((eqBoostedDmg / 2650) ^ 0.45, 0.10, 1.0)
		local totalRateNorm = math.clamp(boostedRps / 14.0, 0.12, 1.0)
		local eqRateNorm = math.clamp(eqBoostedRps / 14.0, 0.12, 1.0)
		local rangeNorm = math.clamp(w.range / 330, 0.18, 1.0)
		local eqRangeNorm = math.clamp(eqW.range / 330, 0.18, 1.0)
		local handlingNorm = math.clamp(w.handlingScore / 100, 0.18, 1.0)
		local eqHandlingNorm = math.clamp(eqW.handlingScore / 100, 0.18, 1.0)

		local unlocked = isWeaponUnlocked(w.id)
		local isEq = (w.id == equippedWeaponId)
		local hasBuyCost = (w.cost > 0 or w.coreCost > 0)
		local affordable = (not unlocked) and hasBuyCost and (cash >= w.cost) and (cores >= w.coreCost)

		setCategoryBadge(
			if isEq then "EQUIPPED"
			elseif unlocked then "OWNED"
			elseif affordable then "AVAILABLE"
			else w.category,
			if isEq then "Equipped" elseif affordable or (w.robuxPassKey ~= nil and not hasBuyCost) then "Gold" else "Neutral"
		)

		setStatRow(
			1,
			"DAMAGE",
			totalFirepowerNorm,
			totalFirepowerNorm,
			eqFirepowerNorm,
			if dmgDiff > 0 then string.format("%s DMG (+%s)", formatNumber(boostedDmg), formatNumber(dmgDiff)) else string.format("%s DMG", formatNumber(boostedDmg)),
			false,
			dmgDiff > 0
		)
		setStatRow(
			2,
			"FIRE RATE",
			totalRateNorm,
			totalRateNorm,
			eqRateNorm,
			if rpsDiff > 0.08 then string.format("%.1f/S (+%.1f)", boostedRps, rpsDiff) else string.format("%.1f/S", boostedRps),
			false,
			rpsDiff > 0.08
		)
		setStatRow(
			3,
			"EFFECTIVE RANGE",
			rangeNorm,
			rangeNorm,
			eqRangeNorm,
			if rangeDiff > 0 then string.format("%dM (+%dM)", meters, rangeDiff) else string.format("%dM", meters),
			false,
			rangeDiff > 0
		)
		setStatRow(
			4,
			"HANDLING & PERK",
			handlingNorm,
			handlingNorm,
			eqHandlingNorm,
			if handDiff > 0 then string.format("%s (+%d)", string.upper(w.specialEffect), handDiff) else string.format("%s (%d)", string.upper(w.specialEffect), w.handlingScore),
			false,
			handDiff > 0
		)

		previewItemTitle.Text = w.displayName
		previewRoleSubtitle.TextColor3 = THEME.TextSecondary
		previewRoleSubtitle.Text = stripRolePrefix(w.tacticalRole)

		local wepBuyText = if w.coreCost > 0
			then string.format("BUY - $%s + %d CORES", formatNumber(w.cost), w.coreCost)
			else string.format("BUY - $%s", formatNumber(w.cost))

		if isEq and unlocked then
			stylePrimaryCTA("Equipped", "EQUIPPED")
		elseif unlocked then
			stylePrimaryCTA("Active", "USE WEAPON")
		elseif affordable then
			stylePrimaryCTA("BuyReady", wepBuyText)
		elseif w.robuxPassKey and w.robuxPrice and not hasBuyCost then
			stylePrimaryCTA("Robux", string.format("UNLOCK - %d ROBUX", w.robuxPrice))
		elseif not hasBuyCost and w.milestoneLevel then
			if playerLvl >= w.milestoneLevel then
				stylePrimaryCTA("Milestone", string.format("CLAIM LV.%d WEAPON", w.milestoneLevel))
			else
				stylePrimaryCTA("Locked", string.format("LOCKED - LEVEL %d", w.milestoneLevel))
			end
		else
			stylePrimaryCTA("Locked", wepBuyText)
		end

		rebuild3DShowroomModel()
		return
	end

	-- 5) CARS (`Vehicles`) & CUSTOMIZE TABS
	local displayVeh = focusedVehicle
	if activeTab ~= "Vehicles" then
		displayVeh = VEHICLE_BY_ID[equippedVehicleId] or focusedVehicle
	end
	local eqVeh = VEHICLE_BY_ID[equippedVehicleId] or VEHICLE_CLASSES[1]

	local engLvl = getUpgradeLevel("Engine")
	local trbLvl = getUpgradeLevel("Turbo")
	local armLvl = getUpgradeLevel("Armor")
	local plwLvl = getUpgradeLevel("Plow")
	local turLvl = getUpgradeLevel("RoofTurretCore")

	local upgSpeed = math.floor(displayVeh.topSpeed * (1.0 + 0.03 * (engLvl - 1)) + 0.5)
	local eqSpeed = math.floor(eqVeh.topSpeed * (1.0 + 0.03 * (engLvl - 1)) + 0.5)
	local spdDiff = upgSpeed - eqSpeed

	local upgAccel = math.floor(displayVeh.accel * (1.0 + 0.04 * (trbLvl - 1) + 0.015 * (engLvl - 1)) + 0.5)
	local eqAccel = math.floor(eqVeh.accel * (1.0 + 0.04 * (trbLvl - 1) + 0.015 * (engLvl - 1)) + 0.5)
	local accDiff = upgAccel - eqAccel

	local upgHp = math.floor(displayVeh.maxHealth * (1.0 + 0.12 * (armLvl - 1)) + 0.5)
	local eqHp = math.floor(eqVeh.maxHealth * (1.0 + 0.12 * (armLvl - 1)) + 0.5)
	local hpDiff = upgHp - eqHp

	local effTier = computeSmashTier(displayVeh.baseTier, plwLvl)
	local eqEffTier = computeSmashTier(eqVeh.baseTier, plwLvl)
	local tierDiff = effTier - eqEffTier
	local turretOverclockPct = 15 + (turLvl - 1) * 12

	setStatRow(
		1,
		"TOP SPEED",
		upgSpeed / 140,
		upgSpeed / 140,
		eqSpeed / 140,
		if spdDiff > 0 then string.format("%d MPH (+%d)", upgSpeed, spdDiff) else string.format("%d MPH", upgSpeed),
		displayVeh.isSpecialOrVip,
		spdDiff > 0
	)
	setStatRow(
		2,
		"ACCELERATION",
		upgAccel / 70,
		upgAccel / 70,
		eqAccel / 70,
		if accDiff > 0 then string.format("%d PWR (+%d)", upgAccel, accDiff) else string.format("%d PWR", upgAccel),
		displayVeh.isSpecialOrVip,
		accDiff > 0
	)
	setStatRow(
		3,
		"CHASSIS ARMOR",
		upgHp / 2400,
		upgHp / 2400,
		eqHp / 2400,
		if hpDiff > 0 then string.format("%s HP (+%s)", formatNumber(upgHp), formatNumber(hpDiff)) else string.format("%s HP", formatNumber(upgHp)),
		displayVeh.isSpecialOrVip,
		hpDiff > 0
	)
	setStatRow(
		4,
		"SMASH & TURRET",
		effTier / 6,
		effTier / 6,
		eqEffTier / 6,
		if tierDiff > 0 then string.format("TIER %d (+%d)", effTier, tierDiff) else string.format("TIER %d  |  +%d%% TURRET", effTier, turretOverclockPct),
		displayVeh.isSpecialOrVip,
		tierDiff > 0
	)

	if activeTab == "Customize" then
		local sel = lastSelectedCustomItem or getDefaultSelectedCustomItem()
		sel.IsUnlocked = sel.IsUnlocked or (sel.Price <= 0) or isCustomCategoryUnlocked(sel.Category, sel.Value)
		sel.IsEquipped = if sel.IsUnlocked and not pendingCustomPurchase
			then (sel.IsEquipped or isCustomCategoryEquipped(sel.Category, sel.Value))
			else false
		lastSelectedCustomItem = sel

		setCategoryBadge("CUSTOMIZATION", "Neutral")
		previewItemTitle.Text = displayVeh.name
		previewRoleSubtitle.Text = string.format("SELECTED: %s", string.upper(sel.Name))
		previewRoleSubtitle.TextColor3 = THEME.TextSecondary

		if not sel.IsUnlocked and sel.Price > 0 then
			local buyStyleText = string.format("BUY STYLE - $%s", formatNumber(sel.Price))
			if cash >= sel.Price then
				stylePrimaryCTA("BuyReady", buyStyleText)
			else
				stylePrimaryCTA("Locked", buyStyleText)
			end
		elseif sel.IsEquipped then
			stylePrimaryCTA("Equipped", "EQUIPPED")
		else
			stylePrimaryCTA("Active", "APPLY STYLE")
		end
	else
		local unlocked = isVehicleUnlocked(displayVeh.id) or (not displayVeh.isSpecialOrVip and displayVeh.price <= 0)
		local isEquipped = (displayVeh.id == equippedVehicleId)
		local hasCashOrCoreCost = (displayVeh.price > 0 or displayVeh.coreCost > 0)
		local canAffordCashCore = (not unlocked) and hasCashOrCoreCost and (cash >= displayVeh.price) and (cores >= displayVeh.coreCost)
		local carBuyText = if displayVeh.coreCost > 0
			then string.format("BUY - $%s + %d CORES", formatNumber(displayVeh.price), displayVeh.coreCost)
			else string.format("BUY - $%s", formatNumber(displayVeh.price))

		setCategoryBadge(
			if isEquipped then "EQUIPPED"
			elseif unlocked then "OWNED"
			elseif canAffordCashCore then "AVAILABLE"
			elseif displayVeh.robuxPrice > 0 and displayVeh.price <= 0 then "VIP VEHICLE"
			else string.format("TIER %d", effTier),
			if isEquipped then "Equipped" elseif canAffordCashCore or (displayVeh.robuxPrice > 0 and displayVeh.price <= 0) then "Gold" else "Neutral"
		)

		previewItemTitle.Text = displayVeh.name
		previewRoleSubtitle.Text = if displayVeh.isSpecialOrVip and displayVeh.exoticPerk ~= ""
			then stripRolePrefix(displayVeh.exoticPerk .. " - " .. displayVeh.roleSubtitle)
			else stripRolePrefix(displayVeh.roleSubtitle)
		previewRoleSubtitle.TextColor3 = THEME.TextSecondary

		if isEquipped and unlocked then
			stylePrimaryCTA("Equipped", if isPlayerInLobby() then "SELECTED" else "SPAWN VEHICLE")
		elseif unlocked then
			stylePrimaryCTA("Active", "DRIVE VEHICLE")
		elseif canAffordCashCore then
			stylePrimaryCTA("BuyReady", carBuyText)
		elseif displayVeh.robuxPrice > 0 and displayVeh.productKey ~= "" and not hasCashOrCoreCost then
			stylePrimaryCTA("Robux", string.format("UNLOCK - %d ROBUX", displayVeh.robuxPrice))
		elseif not hasCashOrCoreCost and displayVeh.milestoneLevel then
			if playerLvl >= displayVeh.milestoneLevel then
				stylePrimaryCTA("Milestone", string.format("CLAIM LV.%d VEHICLE", displayVeh.milestoneLevel))
			else
				stylePrimaryCTA("Locked", string.format("LOCKED - LEVEL %d", displayVeh.milestoneLevel))
			end
		else
			stylePrimaryCTA("Locked", carBuyText)
		end
	end

	rebuild3DShowroomModel()
end
end

--------------------------------------------------------------------------------
-- 11. Large Quick-Filter Bars (40px, 15px-16px) & Color-Coded 90px Item Cards
--------------------------------------------------------------------------------
local refreshAllTabs: () -> ()

type CleanListRowUI = {
	row: TextButton,
	panel: TacticalPanelHandle,
	thumbViewport: ViewportFrame,
	thumbStroke: UIStroke,
	stateBadge: Frame,
	stateStroke: UIStroke,
	stateLbl: TextLabel,
	nameLbl: TextLabel,
	statBadgeLbl: TextLabel,
	pillBtn: TextButton,
	pillStroke: UIStroke,
	pillHighlight: InteractiveHighlightHandle,
	pillLbl: TextLabel,
	lastFocusedAt: number,
}

local Rows: any = {
	weaponRowUIs = {} :: { [string]: CleanListRowUI },
	vestRowUIs = {} :: { [string]: CleanListRowUI },
	vehicleRowUIs = {} :: { [string]: CleanListRowUI },
	vipRowUIs = {} :: { [string]: CleanListRowUI },
	vipSectionHeaders = {} :: { [string]: Frame },
	builtWeaponThumbs = {} :: { [string]: boolean },
	builtVestThumbs = {} :: { [string]: boolean },
	builtVehicleThumbs = {} :: { [string]: boolean },
	builtVipThumbs = {} :: { [string]: boolean },
	allMiniThumbsComplete = false,
	isAmortizedThumbWorkerRunning = false,
	refreshWeaponsFilterChips = nil :: (() -> ())?,
	refreshVestsFilterChips = nil :: (() -> ())?,
	refreshVehiclesFilterChips = nil :: (() -> ())?,
	refreshUpgradesFilterChips = nil :: (() -> ())?,
	refreshVipFilterChips = nil :: (() -> ())?,
	upgWeaponHeader = nil :: Frame?,
	upgVestHeader = nil :: Frame?,
	upgVehicleHeader = nil :: Frame?,
	upgGadgetHeader = nil :: Frame?,
	upgradeRows = {} :: { [string]: any },
	gadgetRows = {} :: { [string]: any },
	paintSwatches = {} :: { [number]: { cell: TextButton, stroke: UIStroke, highlight: InteractiveHighlightHandle, badge: TextLabel } },
	finishCards = {} :: { [string]: { btn: TextButton, stroke: UIStroke, highlight: InteractiveHighlightHandle, sub: TextLabel } },
	rimCards = {} :: { [number]: { btn: TextButton, stroke: UIStroke, highlight: InteractiveHighlightHandle, sub: TextLabel } },
	glowCards = {} :: { [number]: { btn: TextButton, stroke: UIStroke, highlight: InteractiveHighlightHandle, sub: TextLabel } },
	ensureMiniThumbnailsBuilt = nil :: (() -> ())?,
	applyWeaponAndVestPayload = nil :: ((any) -> ())?,
	computeBestAffordableWeaponId = nil :: ((number, number) -> string?)?,
	computeBestAffordableVehicleId = nil :: ((number, number) -> string?)?,
}

do
local function buildFilterChipsBar(
	parentBar: Frame,
	chips: { { id: string, label: string, nameOverride: string?, gold: boolean?, emerald: boolean?, isAction: boolean?, hideWhenBoothLocked: boolean? } },
	getCurrent: () -> string,
	onSelect: (string) -> ()
): () -> ()
	local refs: { { id: string, btn: TextButton, lbl: TextLabel, stroke: UIStroke, highlight: InteractiveHighlightHandle, isAction: boolean, isGoldAction: boolean, weight: number, hideWhenBoothLocked: boolean } } = {}
	local count = #chips
	local gap = 6
	local totalAvailW = LEFT_W - (count - 1) * gap

	local weights: { number } = {}
	local totalWeight = 0
	for idx, ch in ipairs(chips) do
		local wgt = math.max(5, #ch.label) + 4
		weights[idx] = wgt
		totalWeight += wgt
	end

	local runningX = 0
	for idx, ch in ipairs(chips) do
		local xPos = runningX
		local w = if idx == count
			then (LEFT_W - xPos)
			else math.max(76, math.floor((totalAvailW * weights[idx]) / math.max(1, totalWeight) + 0.5))
		runningX += w + gap

		local btn = Instance.new("TextButton")
		btn.Name = ch.nameOverride or ("FilterChip_" .. ch.id)
		btn.Size = UDim2.fromOffset(w, 34)
		btn.Position = UDim2.fromOffset(xPos, 0)
		btn.BackgroundColor3 = THEME.FilterIdle
		btn.AutoButtonColor = false
		btn.Text = ""
		btn.ZIndex = 7
		btn.Parent = parentBar
		addCorner(btn, 6)
		local st = addStroke(btn, THEME.BorderMuted, 1.0, 0.0)

		local lbl = Instance.new("TextLabel")
		lbl.Name = "ChipLabel"
		lbl.Size = UDim2.new(1, -14, 0, 18)
		lbl.Position = UDim2.new(0, 7, 0.5, -9)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.GothamBlack
		lbl.Text = ch.label
		lbl.TextSize = 12
		lbl.TextScaled = true
		lbl.TextWrapped = false
		lbl.TextColor3 = THEME.TextSecondary
		lbl.ZIndex = 8
		lbl.Parent = btn
		do
			local fc = Instance.new("UITextSizeConstraint")
			fc.MinTextSize = 10
			fc.MaxTextSize = 13
			fc.Parent = lbl
		end
		local hl = wireInteractiveHighlight(btn, st, SEMANTIC.Gold, nil, nil)
		table.insert(refs, {
			id = ch.id,
			btn = btn,
			lbl = lbl,
			stroke = st,
			highlight = hl,
			isAction = ch.isAction == true,
			isGoldAction = ch.gold == true,
			weight = weights[idx],
			hideWhenBoothLocked = ch.hideWhenBoothLocked == true,
		})

		btn.Activated:Connect(function()
			onSelect(ch.id)
		end)
	end

	return function()
		local cur = getCurrent()
		local boothLocked = (lockedBoothScope ~= nil)
		local visibleRefs: { typeof(refs[1]) } = {}
		local visWeight = 0
		for _, r in ipairs(refs) do
			local isVis = not (r.hideWhenBoothLocked and boothLocked)
			r.btn.Visible = isVis
			r.btn.Active = isVis
			r.btn.Selectable = isVis
			if isVis then
				table.insert(visibleRefs, r)
				visWeight += r.weight
			end
		end

		local visCount = #visibleRefs
		local availW = LEFT_W - math.max(0, visCount - 1) * gap
		local dynX = 0
		for idx, r in ipairs(visibleRefs) do
			local w = if idx == visCount
				then math.max(76, LEFT_W - dynX)
				else math.max(76, math.floor((availW * r.weight) / math.max(1, visWeight) + 0.5))
			r.btn.Position = UDim2.fromOffset(dynX, 0)
			r.btn.Size = UDim2.fromOffset(w, 34)
			dynX += w + gap

			if r.isAction then
				r.btn.BackgroundColor3 = THEME.SurfaceHover
				r.lbl.TextColor3 = if r.isGoldAction then SEMANTIC.Gold else THEME.TextPrimary
				r.highlight.refreshBase(THEME.WalletBorder, 1.0, 0.0)
			else
				local active = (r.id == cur)
				r.btn.BackgroundColor3 = if active then SEMANTIC.Gold else THEME.FilterIdle
				r.lbl.TextColor3 = if active then THEME.DarkInk else THEME.TextSecondary
				r.highlight.refreshBase(
					if active then THEME.ExoticGoldBright else THEME.BorderMuted,
					1.0,
					0.0
				)
			end
		end
	end
end

local function styleSelfExplanatoryCard(
	ui: CleanListRowUI,
	state: "Equipped" | "Unlocked" | "Affordable" | "Locked" | "Robux" | "Milestone",
	stateBadgeText: string,
	actionBtnText: string,
	statBadgeText: string,
	statBadgeColor: Color3,
	isSelected: boolean,
	_isBestUpgrade: boolean?
)
	ui.stateLbl.Text = stateBadgeText
	ui.pillLbl.Text = actionBtnText
	ui.statBadgeLbl.Text = statBadgeText
	ui.statBadgeLbl.TextColor3 = statBadgeColor

	-- Card Surface & Selection Hierarchy:
	-- Idle: Matte #141A24 + 1px #252F3F border
	-- Selected: Elevated #1C2536 + crisp 2px #F59E0B warm-gold border + 4px left gold accent spine
	local cardBg = if isSelected then THEME.SurfaceHover else THEME.Surface
	local cardBorderCol = if isSelected then SEMANTIC.Gold else THEME.BorderMuted
	local cardBorderThick = if isSelected then 2.0 else 1.0
	local cardBorderTrans = 0.0

	if ui.panel.spine then
		if isSelected then
			ui.panel.spine.BackgroundColor3 = SEMANTIC.Gold
			ui.panel.spine.BackgroundTransparency = 0.0
		elseif state == "Equipped" then
			ui.panel.spine.BackgroundColor3 = SEMANTIC.Emerald
			ui.panel.spine.BackgroundTransparency = 0.0
			cardBorderCol = Color3.fromRGB(24, 92, 68)
		else
			ui.panel.spine.BackgroundTransparency = 1.0
		end
	end

	ui.row.BackgroundColor3 = cardBg
	ui.thumbStroke.Color = THEME.ThumbBorder

	local pillBorderCol = THEME.WalletBorder
	local pillBorderThick = 1.0
	local pillBorderTrans = 0.0

	-- Status Tag & Right Action Button (Strict 3-State High-Contrast Palette):
	-- #10B981 emerald for EQUIPPED / IN USE
	-- #F59E0B warm-gold with dark #0B0E14 bold text for USE / SELECT / affordable BUY / R$ Robux unlock
	-- #1E2636 muted slate with #94A3B8 text when unaffordable / locked
	if state == "Equipped" then
		ui.stateBadge.BackgroundColor3 = Color3.fromRGB(15, 41, 34)
		ui.stateStroke.Color = SEMANTIC.Emerald
		ui.stateLbl.TextColor3 = SEMANTIC.Emerald

		ui.pillBtn.BackgroundColor3 = SEMANTIC.Emerald
		pillBorderCol = Color3.fromRGB(52, 211, 153)
		ui.pillLbl.TextColor3 = Color3.fromRGB(6, 19, 14)
	elseif state == "Unlocked" then
		ui.stateBadge.BackgroundColor3 = Color3.fromRGB(28, 36, 51)
		ui.stateStroke.Color = Color3.fromRGB(56, 70, 94)
		ui.stateLbl.TextColor3 = THEME.TextOwned

		ui.pillBtn.BackgroundColor3 = SEMANTIC.Gold
		pillBorderCol = THEME.ExoticGoldBright
		ui.pillLbl.TextColor3 = THEME.DarkInk
	elseif state == "Affordable" then
		ui.stateBadge.BackgroundColor3 = Color3.fromRGB(43, 33, 16)
		ui.stateStroke.Color = SEMANTIC.Gold
		ui.stateLbl.TextColor3 = SEMANTIC.Gold

		ui.pillBtn.BackgroundColor3 = SEMANTIC.Gold
		pillBorderCol = THEME.ExoticGoldBright
		ui.pillLbl.TextColor3 = THEME.DarkInk
	elseif state == "Robux" then
		ui.stateBadge.BackgroundColor3 = Color3.fromRGB(43, 33, 16)
		ui.stateStroke.Color = SEMANTIC.Gold
		ui.stateLbl.TextColor3 = SEMANTIC.Gold

		ui.pillBtn.BackgroundColor3 = SEMANTIC.Gold
		pillBorderCol = THEME.ExoticGoldBright
		ui.pillLbl.TextColor3 = THEME.DarkInk
	elseif state == "Milestone" then
		ui.stateBadge.BackgroundColor3 = Color3.fromRGB(26, 33, 46)
		ui.stateStroke.Color = THEME.WalletBorder
		ui.stateLbl.TextColor3 = THEME.TextOwned

		ui.pillBtn.BackgroundColor3 = THEME.BtnMuted
		pillBorderCol = THEME.WalletBorder
		ui.pillLbl.TextColor3 = THEME.TextSecondary
	else
		ui.stateBadge.BackgroundColor3 = Color3.fromRGB(24, 31, 44)
		ui.stateStroke.Color = THEME.BorderMuted
		ui.stateLbl.TextColor3 = THEME.TextSecondary

		ui.pillBtn.BackgroundColor3 = THEME.BtnMuted
		pillBorderCol = THEME.WalletBorder
		ui.pillLbl.TextColor3 = THEME.TextSecondary
	end

	ui.pillHighlight.refreshBase(pillBorderCol, pillBorderThick, pillBorderTrans, cardBorderCol, cardBorderThick, cardBorderTrans)
end

local function createSelfExplanatoryItemCard(
	parentPage: ScrollingFrame,
	rowName: string,
	orderIdx: number,
	titleText: string,
	statSummaryText: string,
	_accentColor: Color3,
	pillBtnName: string,
	onFocusPreview: () -> ()
): CleanListRowUI
	local row = Instance.new("TextButton")
	row.Name = rowName
	row.LayoutOrder = orderIdx
	row.Size = UDim2.new(1, 0, 0, 86)
	row.AutoButtonColor = false
	row.Selectable = false
	row.Active = true
	row.Text = ""
	row.ClipsDescendants = true
	row.ZIndex = 6
	row.Parent = parentPage
	local panelStyle = styleTacticalPanel(row, SEMANTIC.Gold, {
		cornerRadius = 8,
		transparency = 0.0,
		spine = true,
		corners = false,
		bgColor = THEME.Surface,
		borderColor = THEME.BorderMuted,
		borderThickness = 1.0,
	})

	local thumbVp = Instance.new("ViewportFrame")
	thumbVp.Name = if string.sub(rowName, 1, 10) == "WeaponCard"
		then "MiniWeapon3DThumb"
		elseif string.sub(rowName, 1, 8) == "VestCard" then "MiniVest3DThumb"
		else "MiniCar3DThumb"
	thumbVp.Size = UDim2.fromOffset(106, 66)
	thumbVp.Position = UDim2.fromOffset(12, 10)
	thumbVp.BackgroundColor3 = Color3.fromRGB(13, 17, 24)
	thumbVp.Ambient = Color3.fromRGB(170, 178, 192)
	thumbVp.LightColor = Color3.fromRGB(248, 250, 255)
	thumbVp.LightDirection = Vector3.new(-0.50, -0.90, -0.68)
	thumbVp.BorderSizePixel = 0
	thumbVp.Active = false
	thumbVp.ZIndex = 7
	thumbVp.Parent = row
	addCorner(thumbVp, 6)
	local thumbStroke = addStroke(thumbVp, THEME.ThumbBorder, 1.0, 0.0)

	local stateBadge = Instance.new("Frame")
	stateBadge.Name = "VisualStateBadge"
	stateBadge.Size = UDim2.fromOffset(0, 18)
	stateBadge.AutomaticSize = Enum.AutomaticSize.X
	stateBadge.Position = UDim2.fromOffset(130, 10)
	stateBadge.BackgroundColor3 = Color3.fromRGB(24, 31, 44)
	stateBadge.BorderSizePixel = 0
	stateBadge.Active = false
	stateBadge.ZIndex = 7
	stateBadge.Parent = row
	addCorner(stateBadge, 4)
	local stateStroke = addStroke(stateBadge, THEME.BorderMuted, 1.0, 0.0)
	do
		local sbPad = Instance.new("UIPadding")
		sbPad.PaddingLeft = UDim.new(0, 6)
		sbPad.PaddingRight = UDim.new(0, 6)
		sbPad.Parent = stateBadge
		local sbLim = Instance.new("UISizeConstraint")
		sbLim.MinSize = Vector2.new(48, 18)
		sbLim.MaxSize = Vector2.new(240, 18)
		sbLim.Parent = stateBadge
	end

	local stateLbl = Instance.new("TextLabel")
	stateLbl.Size = UDim2.fromOffset(0, 18)
	stateLbl.AutomaticSize = Enum.AutomaticSize.X
	stateLbl.Position = UDim2.fromOffset(0, 0)
	stateLbl.BackgroundTransparency = 1
	stateLbl.Font = Enum.Font.GothamBlack
	stateLbl.Text = "OWNED"
	stateLbl.TextSize = 10
	stateLbl.TextWrapped = false
	stateLbl.TextColor3 = THEME.TextOwned
	stateLbl.TextXAlignment = Enum.TextXAlignment.Left
	stateLbl.ZIndex = 8
	stateLbl.Parent = stateBadge

	local nameLbl = Instance.new("TextLabel")
	nameLbl.Name = "ItemNameLabel"
	nameLbl.Size = UDim2.new(1, -298, 0, 22)
	nameLbl.Position = UDim2.fromOffset(130, 32)
	nameLbl.BackgroundTransparency = 1
	nameLbl.Font = Enum.Font.GothamBlack
	nameLbl.Text = titleText
	nameLbl.TextSize = 16
	nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
	nameLbl.TextColor3 = THEME.TextPrimary
	nameLbl.TextXAlignment = Enum.TextXAlignment.Left
	nameLbl.ZIndex = 7
	nameLbl.Parent = row

	local statBadgeLbl = Instance.new("TextLabel")
	statBadgeLbl.Name = "KeyStatBadgeLabel"
	statBadgeLbl.Size = UDim2.new(1, -298, 0, 18)
	statBadgeLbl.Position = UDim2.fromOffset(130, 56)
	statBadgeLbl.BackgroundTransparency = 1
	statBadgeLbl.Font = Enum.Font.GothamBold
	statBadgeLbl.Text = statSummaryText
	statBadgeLbl.TextSize = 13
	statBadgeLbl.TextTruncate = Enum.TextTruncate.AtEnd
	statBadgeLbl.TextColor3 = THEME.TextSecondary
	statBadgeLbl.TextXAlignment = Enum.TextXAlignment.Left
	statBadgeLbl.ZIndex = 7
	statBadgeLbl.Parent = row

	local pillBtn = Instance.new("TextButton")
	pillBtn.Name = pillBtnName
	pillBtn.Size = UDim2.fromOffset(146, 50)
	pillBtn.Position = UDim2.new(1, -12, 0.5, 0)
	pillBtn.AnchorPoint = Vector2.new(1, 0.5)
	pillBtn.BackgroundColor3 = SEMANTIC.Gold
	pillBtn.AutoButtonColor = true
	pillBtn.Text = ""
	pillBtn.ZIndex = 8
	pillBtn.Parent = row
	addCorner(pillBtn, 7)
	local pillStroke = addStroke(pillBtn, THEME.ExoticGoldBright, 1.0, 0.0)

	local pillLbl = Instance.new("TextLabel")
	pillLbl.Size = UDim2.new(1, -14, 1, -8)
	pillLbl.Position = UDim2.fromOffset(7, 4)
	pillLbl.BackgroundTransparency = 1
	pillLbl.Font = Enum.Font.GothamBlack
	pillLbl.Text = "USE"
	pillLbl.TextSize = 14
	pillLbl.TextWrapped = true
	pillLbl.TextScaled = true
	pillLbl.TextColor3 = THEME.DarkInk
	pillLbl.ZIndex = 9
	pillLbl.Parent = pillBtn
	do
		local pLim = Instance.new("UITextSizeConstraint")
		pLim.MinTextSize = 11
		pLim.MaxTextSize = 15
		pLim.Parent = pillLbl
	end

	local uiRecord: CleanListRowUI = nil :: any

	local function handleHoverPreview()
		if uiRecord then
			uiRecord.lastFocusedAt = os.clock()
		end
		onFocusPreview()
	end

	local pillHighlight = wireInteractiveHighlight(pillBtn, pillStroke, THEME.TextPrimary, handleHoverPreview, panelStyle.stroke)
	row.MouseEnter:Connect(function()
		panelStyle.stroke.Color = SEMANTIC.Gold
		panelStyle.stroke.Thickness = 2.0
		panelStyle.stroke.Transparency = 0.0
	end)
	row.MouseLeave:Connect(function()
		if uiRecord and not pillHighlight.isFocused() then
			pillHighlight.refreshBase(
				pillStroke.Color,
				pillStroke.Thickness,
				pillStroke.Transparency
			)
		end
	end)

	uiRecord = {
		row = row,
		panel = panelStyle,
		thumbViewport = thumbVp,
		thumbStroke = thumbStroke,
		stateBadge = stateBadge,
		stateStroke = stateStroke,
		stateLbl = stateLbl,
		nameLbl = nameLbl,
		statBadgeLbl = statBadgeLbl,
		pillBtn = pillBtn,
		pillStroke = pillStroke,
		pillHighlight = pillHighlight,
		pillLbl = pillLbl,
		lastFocusedAt = -10.0,
	}
	return uiRecord
end

local ensureMiniThumbnailsBuilt: () -> ()
do
local function setupMiniViewportCameraAndWorld(vp: ViewportFrame): (Camera, WorldModel)
	local existingWorld = vp:FindFirstChildOfClass("WorldModel")
	if existingWorld then
		existingWorld:Destroy()
	end
	local existingCam = vp:FindFirstChildOfClass("Camera")
	if existingCam then
		existingCam:Destroy()
	end
	local cam = Instance.new("Camera")
	cam.FieldOfView = 30
	cam.Parent = vp
	vp.CurrentCamera = cam
	local wm = Instance.new("WorldModel")
	wm.Parent = vp
	return cam, wm
end

local function populateMiniWeaponThumbnail(vp: ViewportFrame, w: WeaponCardInfo): boolean
	if Rows.builtWeaponThumbs[w.id] or not backdrop.Visible or not gui.Enabled or gui.Parent == nil then
		return false
	end
	local cam, wm = setupMiniViewportCameraAndWorld(vp)
	local wModel = build3DWeaponShowcaseModel(w, false)
	wModel.Parent = wm

	local bboxCF, ext = wModel:GetBoundingBox()
	local maxSpan = math.max(ext.X, ext.Z, 1.8)
	local dist = math.clamp(maxSpan * 1.34, 3.1, 7.6)
	local height = math.clamp(ext.Y * 0.24 + 0.24, 0.35, 1.55)
	local sideYawDeg = if ext.Z >= ext.X then 72 else 18
	local rad = math.rad(sideYawDeg)
	local lookTarget = bboxCF.Position
	cam.CFrame = CFrame.lookAt(lookTarget + Vector3.new(math.sin(rad) * dist, height, -math.cos(rad) * dist), lookTarget)

	Rows.builtWeaponThumbs[w.id] = true
	return true
end

local function populateMiniVestThumbnail(vp: ViewportFrame, av: ArmorVestCardInfo): boolean
	if Rows.builtVestThumbs[av.id] or not backdrop.Visible or not gui.Enabled or gui.Parent == nil then
		return false
	end
	local cam, wm = setupMiniViewportCameraAndWorld(vp)
	local vestModel = build3DArmorVestShowcaseModel(av, false)
	vestModel.Parent = wm

	local bboxCF, ext = vestModel:GetBoundingBox()
	local maxSpan = math.max(ext.X, ext.Z, 2.0)
	local dist = math.clamp(maxSpan * 1.52, 3.6, 6.8)
	local rad = math.rad(28)
	local lookTarget = bboxCF.Position + Vector3.new(0, 0.08, 0)
	cam.CFrame = CFrame.lookAt(lookTarget + Vector3.new(math.sin(rad) * dist, 0.55, -math.cos(rad) * dist), lookTarget)

	Rows.builtVestThumbs[av.id] = true
	return true
end

local function mountCachedVehicleThumbClone(vp: ViewportFrame, v: VehicleCardInfo): boolean
	local tpl = getOrBuildCachedVehicleRowThumbTemplate(v)
	if not tpl then
		return false
	end
	local clone = tpl:Clone()
	local cam, wm = setupMiniViewportCameraAndWorld(vp)
	cam.FieldOfView = 36
	clone.Parent = wm

	local ext = cachedVehicleRowThumbExtents[v.id]
	if not ext then
		local _, measuredExt = clone:GetBoundingBox()
		ext = measuredExt
		cachedVehicleRowThumbExtents[v.id] = measuredExt
	end

	local maxDim = math.max(ext.X, ext.Y, ext.Z, 4)
	-- VehicleCatalog cars face -Z; placing camera at (+X, +Y, -Z) shows the unmistakable front-3/4 hood/grille dealership angle
	cam.CFrame = CFrame.lookAt(
		Vector3.new(maxDim * 0.82, maxDim * 0.44, -maxDim * 0.92),
		Vector3.new(0, ext.Y * 0.06, 0)
	)
	return true
end

local function populateMiniVehicleThumbnail(vp: ViewportFrame, v: VehicleCardInfo): boolean
	if Rows.builtVehicleThumbs[v.id] or not backdrop.Visible or not gui.Enabled or gui.Parent == nil then
		return false
	end
	local okMount = mountCachedVehicleThumbClone(vp, v)
	Rows.builtVehicleThumbs[v.id] = true
	return okMount
end

local function populateMiniVipThumbnail(vp: ViewportFrame, vip: VipCardInfo): boolean
	if Rows.builtVipThumbs[vip.productKey] or not backdrop.Visible or not gui.Enabled or gui.Parent == nil then
		return false
	end
	if vip.previewKind == "Vehicle" and vip.previewVehicleId and VEHICLE_BY_ID[vip.previewVehicleId] then
		local v = VEHICLE_BY_ID[vip.previewVehicleId]
		mountCachedVehicleThumbClone(vp, v)
	elseif vip.previewKind == "Vest" and vip.previewVestId and ARMOR_VEST_BY_ID[vip.previewVestId] then
		local av = ARMOR_VEST_BY_ID[vip.previewVestId]
		local cam, wm = setupMiniViewportCameraAndWorld(vp)
		local vestModel = build3DArmorVestShowcaseModel(av, false)
		vestModel.Parent = wm
		local bboxCF, ext = vestModel:GetBoundingBox()
		local dist = math.clamp(math.max(ext.X, ext.Z, 2.0) * 1.52, 3.6, 6.8)
		local rad = math.rad(28)
		cam.CFrame = CFrame.lookAt(bboxCF.Position + Vector3.new(math.sin(rad) * dist, 0.55, -math.cos(rad) * dist), bboxCF.Position)
	elseif vip.previewKind == "Weapon" and vip.previewWeaponId and WEAPON_BY_ID[vip.previewWeaponId] then
		local w = WEAPON_BY_ID[vip.previewWeaponId]
		local cam, wm = setupMiniViewportCameraAndWorld(vp)
		local wModel = build3DWeaponShowcaseModel(w, false)
		wModel.Parent = wm
		local bboxCF, ext = wModel:GetBoundingBox()
		local dist = math.clamp(math.max(ext.X, ext.Z, 2.0) * 1.32, 3.2, 7.6)
		local rad = math.rad(if ext.Z >= ext.X then 72 else 18)
		cam.CFrame = CFrame.lookAt(bboxCF.Position + Vector3.new(math.sin(rad) * dist, 0.55, -math.cos(rad) * dist), bboxCF.Position)
	else
		local cam, wm = setupMiniViewportCameraAndWorld(vp)
		local dModel = build3DDioramaShowcaseModel(vip.dioramaId or "DoubleExtractorReactor", false)
		dModel.Parent = wm
		local bboxCF, ext = dModel:GetBoundingBox()
		local dist = math.clamp(math.max(ext.X, ext.Z, 2.6) * 1.45, 4.4, 8.8)
		local rad = math.rad(36)
		cam.CFrame = CFrame.lookAt(bboxCF.Position + Vector3.new(math.sin(rad) * dist, ext.Y * 0.45 + 0.9, -math.cos(rad) * dist), bboxCF.Position)
	end
	Rows.builtVipThumbs[vip.productKey] = true
	return true
end

ensureMiniThumbnailsBuilt = function()
	if Rows.allMiniThumbsComplete or Rows.isAmortizedThumbWorkerRunning then
		return
	end
	if not backdrop.Visible or not gui.Enabled or gui.Parent == nil then
		return
	end
	Rows.isAmortizedThumbWorkerRunning = true

	task.spawn(function()
		local function tryNextWep(): boolean
			for _, w in ipairs(WEAPON_ITEMS) do
				if not Rows.builtWeaponThumbs[w.id] then
					local ui = Rows.weaponRowUIs[w.id]
					if ui then
						return populateMiniWeaponThumbnail(ui.thumbViewport, w)
					end
					Rows.builtWeaponThumbs[w.id] = true
				end
			end
			return false
		end
		local function tryNextVest(): boolean
			for _, av in ipairs(ARMOR_VEST_ITEMS) do
				if not Rows.builtVestThumbs[av.id] then
					local ui = Rows.vestRowUIs[av.id]
					if ui then
						return populateMiniVestThumbnail(ui.thumbViewport, av)
					end
					Rows.builtVestThumbs[av.id] = true
				end
			end
			return false
		end
		local function tryNextVeh(): boolean
			for _, v in ipairs(VEHICLE_CLASSES) do
				if not Rows.builtVehicleThumbs[v.id] then
					local ui = Rows.vehicleRowUIs[v.id]
					if ui then
						return populateMiniVehicleThumbnail(ui.thumbViewport, v)
					end
					Rows.builtVehicleThumbs[v.id] = true
				end
			end
			return false
		end
		local function tryNextVip(): boolean
			for _, vip in ipairs(VIP_ITEMS) do
				if not Rows.builtVipThumbs[vip.productKey] then
					local ui = Rows.vipRowUIs[vip.productKey]
					if ui then
						return populateMiniVipThumbnail(ui.thumbViewport, vip)
					end
					Rows.builtVipThumbs[vip.productKey] = true
				end
			end
			return false
		end

		while backdrop.Visible and gui.Enabled and gui.Parent ~= nil do
			local builtCount = 0
			for _ = 1, 4 do
				local builtOne = false
				if activeTab == "Vests" then
					builtOne = tryNextVest() or tryNextWep() or tryNextVeh() or tryNextVip()
				elseif activeTab == "Vehicles" then
					builtOne = tryNextVeh() or tryNextVest() or tryNextWep() or tryNextVip()
				elseif activeTab == "VIP" then
					builtOne = tryNextVip() or tryNextVest() or tryNextWep() or tryNextVeh()
				else
					builtOne = tryNextWep() or tryNextVest() or tryNextVeh() or tryNextVip()
				end
				if not builtOne then
					break
				end
				builtCount += 1
			end
			if builtCount == 0 then
				Rows.allMiniThumbsComplete = true
				break
			end
			RunService.Heartbeat:Wait()
		end
		Rows.isAmortizedThumbWorkerRunning = false
	end)
end
end

ReplicatedStorage.ChildAdded:Connect(function(child: Instance)
	if child.Name == "WODMeshTemplates" then
		clearAllShowroomAndMeshCaches()
		for _, cachedMdl in pairs(cachedVehicleRowThumbTemplates) do
			cachedMdl:Destroy()
		end
		table.clear(cachedVehicleRowThumbTemplates)
		table.clear(Rows.builtWeaponThumbs)
		table.clear(Rows.builtVestThumbs)
		table.clear(Rows.builtVehicleThumbs)
		table.clear(Rows.builtVipThumbs)
		Rows.allMiniThumbsComplete = false
		activePreviewSignature = ""
		if backdrop.Visible then
			ensureMiniThumbnailsBuilt()
			refreshShowroomPanel()
		end
	end
end)

local function applyWeaponAndVestPayload(payload: any)
	if type(payload) ~= "table" then
		return
	end
	local eq = payload.EquippedWeapon or payload.Equipped or payload.WeaponId
	if type(eq) == "string" and WEAPON_BY_ID[eq] then
		equippedWeaponId = eq
		unlockedWeapons[eq] = true
	end
	local owned = payload.UnlockedWeapons or payload.OwnedWeapons or payload.Weapons
	if type(owned) == "table" then
		for k, v in pairs(owned) do
			if type(k) == "number" and type(v) == "string" and WEAPON_BY_ID[v] then
				unlockedWeapons[v] = true
			elseif type(k) == "string" and v == true and WEAPON_BY_ID[k] then
				unlockedWeapons[k] = true
			end
		end
	end
	local eqVest = payload.EquippedArmorVest or payload.VestId
	if type(eqVest) == "string" and ARMOR_VEST_BY_ID[eqVest] then
		equippedVestId = eqVest
		unlockedVests[eqVest] = true
	end
	local ownedV = payload.OwnedArmorVests or payload.UnlockedArmorVests
	if type(ownedV) == "table" then
		for k, v in pairs(ownedV) do
			if type(k) == "number" and type(v) == "string" and ARMOR_VEST_BY_ID[v] then
				unlockedVests[v] = true
			elseif type(k) == "string" and v == true and ARMOR_VEST_BY_ID[k] then
				unlockedVests[k] = true
			end
		end
	end
end

local function computeBestAffordableWeaponId(cash: number, cores: number): string?
	local bestId: string? = nil
	local eqWep = WEAPON_BY_ID[equippedWeaponId]
	local bestLvl = if eqWep then eqWep.level else 0
	for _, w in ipairs(WEAPON_ITEMS) do
		if not isWeaponUnlocked(w.id) and (w.cost > 0 or w.coreCost > 0) and cash >= w.cost and cores >= w.coreCost then
			if w.level >= bestLvl then
				bestLvl = w.level
				bestId = w.id
			end
		end
	end
	return bestId
end

local function computeClosestLockedWeaponId(): string?
	local bestId: string? = nil
	local bestCost = math.huge
	for _, w in ipairs(WEAPON_ITEMS) do
		if not isWeaponUnlocked(w.id) and (w.cost > 0 or w.coreCost > 0) then
			if w.cost < bestCost then
				bestCost = w.cost
				bestId = w.id
			end
		end
	end
	return bestId
end

-- Unified Direct Client+Server Robux Purchase Prompt Handler across VIP, WEAPONS, CARS & ARMOR
local function triggerRobuxPurchase(productKey: string, isPassHint: boolean?, displayTitle: string, priceRobux: number)
	local rawKey = tostring(productKey or "")
	if rawKey == "" then
		return
	end
	local key = RobuxState.keyAliases[rawKey] or rawKey
	local isPass = if RobuxState.devProductKeys[key] then false elseif isPassHint ~= nil then isPassHint else true

	-- 1) Check if already owned; if owned, fire RequestMonetizationPurchase to re-equip immediately!
	local alreadyOwned = false
	if isPass then
		if ownedVipPasses[key] == true or player:GetAttribute("Pass_" .. key) == true or player:GetAttribute(key) == true then
			alreadyOwned = true
		else
			for _, vipEntry in ipairs(VIP_ITEMS) do
				if vipEntry.productKey == key and isVipItemOwned(vipEntry) then
					alreadyOwned = true
					break
				end
			end
		end
	end

	if alreadyOwned then
		pcall(function()
			Remotes:GetEvent("RequestMonetizationPurchase"):FireServer("GamePass", key, true)
		end)
		setToast(string.format("EQUIPPED %s", displayTitle), SEMANTIC.Emerald)
		refreshAllTabs()
		return
	end

	-- 2) Read live PassId / ProductId from Workspace attributes or cached MonetizationCatalog
	local passId = math.floor(
		tonumber(Workspace:GetAttribute("WODPassId_" .. key))
			or tonumber(Workspace:GetAttribute("WODPassId_" .. rawKey))
			or RobuxState.catalogPassIds[key]
			or RobuxState.catalogPassIds[rawKey]
			or 0
	)
	local prodId = math.floor(
		tonumber(Workspace:GetAttribute("WODProductId_" .. key))
			or tonumber(Workspace:GetAttribute("WODProductId_" .. rawKey))
			or RobuxState.catalogProductIds[key]
			or RobuxState.catalogProductIds[rawKey]
			or 0
	)

	-- 3) Direct Client MarketplaceService Prompt right inside user tap!
	if passId > 0 and (isPass or prodId <= 0) then
		local okPrompt = pcall(function()
			MarketplaceService:PromptGamePassPurchase(player, passId)
		end)
		if not okPrompt then
			pcall(function()
				Remotes:GetEvent("RequestMonetizationPurchase"):FireServer("GamePass", key, false)
			end)
		end
		setToast(string.format("ROBUX CHECKOUT: %s (%d R$)", displayTitle, priceRobux), SEMANTIC.Gold)
		refreshAllTabs()
		return
	elseif prodId > 0 then
		local okPrompt = pcall(function()
			MarketplaceService:PromptProductPurchase(player, prodId)
		end)
		if not okPrompt then
			pcall(function()
				Remotes:GetEvent("RequestMonetizationPurchase"):FireServer("DevProduct", key, false)
			end)
		end
		setToast(string.format("ROBUX CHECKOUT: %s (%d R$)", displayTitle, priceRobux), SEMANTIC.Gold)
		refreshAllTabs()
		return
	end

	-- 4) Unconfigured ID (passId == 0 and prodId == 0): Studio Sandbox vs Live Server Notice Popup
	local kindStr = if isPass then "GamePass" else "DevProduct"
	pcall(function()
		Remotes:GetEvent("RequestMonetizationPurchase"):FireServer(kindStr, key, false)
	end)
	if RunService:IsStudio() then
		setToast(string.format("STUDIO SANDBOX UNLOCK: %s", displayTitle), SEMANTIC.Gold)
	else
		RobuxState.showPendingNotice(displayTitle, priceRobux)
		setToast("ROBUX STORE ITEM ACTIVATING SOON - PASS ID PENDING", SEMANTIC.Gold)
	end
	refreshAllTabs()
end

-- WEAPONS (24) 1-Click Buy & Equip
local function triggerPurchaseOrEquipWeapon(w: WeaponCardInfo, allowRobuxFallback: boolean?)
	focusedWeapon = w
	local unlocked = isWeaponUnlocked(w.id)
	local cash = getPlayerCash()
	local cores = getPlayerCores()
	local hasBuyCost = (w.cost > 0 or w.coreCost > 0)

	if unlocked and w.id == equippedWeaponId then
		setToast(string.format("%s IS EQUIPPED", w.displayName), SEMANTIC.Emerald)
		refreshAllTabs()
		return
	end

	if not unlocked and not hasBuyCost and w.robuxPassKey and w.robuxPrice and w.robuxPrice > 0 then
		triggerRobuxPurchase(w.robuxPassKey, true, w.displayName, w.robuxPrice)
		return
	end

	if not unlocked and not hasBuyCost and w.milestoneLevel and not (allowRobuxFallback and w.robuxPassKey) then
		if getPlayerLevel() >= w.milestoneLevel then
			player:SetAttribute("OpenAwardsHubRequested", os.clock())
			setToast(string.format("CLAIM LV.%d %s IN AWARDS", w.milestoneLevel, w.displayName), SEMANTIC.Gold)
		else
			setToast(string.format("UNLOCKS AT LEVEL %d: %s", w.milestoneLevel, w.displayName), SEMANTIC.Gold)
		end
		refreshAllTabs()
		return
	end

	if not unlocked and (cash < w.cost or cores < w.coreCost) then
		if allowRobuxFallback and w.robuxPassKey and w.robuxPrice and w.robuxPrice > 0 then
			triggerRobuxPurchase(w.robuxPassKey, true, w.displayName, w.robuxPrice)
			return
		end
		local missCash = math.max(0, w.cost - cash)
		local missCores = math.max(0, w.coreCost - cores)
		if missCash > 0 and missCores > 0 then
			setToast(string.format("INSUFFICIENT FUNDS: NEED $%s & %d CORES", formatNumber(missCash), missCores), SEMANTIC.Crimson)
		elseif missCores > 0 then
			setToast(string.format("INSUFFICIENT CORES: NEED %d MORE CORES", missCores), SEMANTIC.Crimson)
		else
			setToast(string.format("INSUFFICIENT FUNDS: NEED $%s MORE", formatNumber(math.max(1, missCash))), SEMANTIC.Crimson)
		end
		refreshAllTabs()
		return
	end

	local wasUnlocked = unlocked
	local actionMode = if unlocked then "Equip" else "Buy"
	local ok, res = pcall(function()
		local fn = Remotes:GetFunction("PurchaseOrEquipWeapon")
		return fn:InvokeServer(actionMode, w.id)
	end)

	if ok then
		local succeeded = (res == true)
			or (type(res) == "table" and (res.Success == true or res.Ok == true or res.EquippedWeapon == w.id))
		if type(res) == "table" then
			applyWeaponAndVestPayload(res)
			if not succeeded and type(res.Message) == "string" and res.Message ~= "" then
				setToast(res.Message, SEMANTIC.Crimson)
			end
		end
		if succeeded then
			unlockedWeapons[w.id] = true
			equippedWeaponId = w.id
			turntableYaw = (turntableYaw + 18) % 360
			previewTiltPopTimer = 0.24
			if wasUnlocked then
				setToast(string.format("EQUIPPED %s", w.displayName), SEMANTIC.Emerald)
			else
				setToast(string.format("PURCHASED & EQUIPPED %s", w.displayName), SEMANTIC.Emerald)
			end
		end
	end

	refreshAllTabs()
end

local function refreshWeaponsTab()
	if Rows.refreshWeaponsFilterChips then
		Rows.refreshWeaponsFilterChips()
	end
	local cash = getPlayerCash()
	local cores = getPlayerCores()
	local bestRecWepId = computeBestAffordableWeaponId(cash, cores)
	local closestGoalId = computeClosestLockedWeaponId()

	local eqWep = WEAPON_BY_ID[equippedWeaponId] or WEAPON_ITEMS[1]
	local overclockLvl = getUpgradeLevel("WeaponOverclock")
	local eqVest = ARMOR_VEST_BY_ID[equippedVestId]
	local vestOcBonus = if eqVest then (eqVest.overclockPct * 0.01) else 0
	local overclockMult = 1.0 + (overclockLvl - 1) * 0.08 + vestOcBonus
	local eqDmg = math.floor((eqWep.damage * math.max(1, eqWep.pellets)) * overclockMult + 0.5)

	local anyCanBuy = false
	if activeWeaponFilter == "CAN_BUY" then
		for _, w in ipairs(WEAPON_ITEMS) do
			if matchesWeaponFilter(w, "CAN_BUY") then
				anyCanBuy = true
				break
			end
		end
	end

	for orderIdx, w in ipairs(WEAPON_ITEMS) do
		local ui = Rows.weaponRowUIs[w.id]
		if not ui then
			continue
		end

		local unlocked = isWeaponUnlocked(w.id)
		local isEq = (w.id == equippedWeaponId)
		local isSelected = (w.id == focusedWeapon.id)
		local hasBuyCost = (w.cost > 0 or w.coreCost > 0)
		local affordable = (not unlocked) and hasBuyCost and (cash >= w.cost) and (cores >= w.coreCost)
		local isMythicOnly = (w.robuxPassKey ~= nil and w.robuxPrice ~= nil and not hasBuyCost)
		local isBest = (w.id == bestRecWepId)

		if isEq and unlocked then
			ui.row.LayoutOrder = 100 + orderIdx
		elseif isBest then
			ui.row.LayoutOrder = 200 + orderIdx
		elseif affordable then
			ui.row.LayoutOrder = 300 + orderIdx
		elseif unlocked then
			ui.row.LayoutOrder = 400 + orderIdx
		else
			ui.row.LayoutOrder = 500 + orderIdx
		end

		local visible = matchesWeaponFilter(w, activeWeaponFilter)
		if activeWeaponFilter == "CAN_BUY" and not anyCanBuy and w.id == closestGoalId then
			visible = true
		end
		ui.row.Visible = visible

		local itemDmg = math.floor((w.damage * math.max(1, w.pellets)) * overclockMult + 0.5)
		local rps = 1.0 / math.max(0.04, w.fireInterval)
		local statText = if itemDmg > eqDmg and not isEq
			then string.format("%s DMG (+%s)  |  %.1f/S", formatNumber(itemDmg), formatNumber(itemDmg - eqDmg), rps)
			else string.format("%s DMG  |  %.1f/S", formatNumber(itemDmg), rps)
		local statCol = if itemDmg > eqDmg and not isEq then SEMANTIC.Emerald else THEME.TextSecondary

		if isEq and unlocked then
			styleSelfExplanatoryCard(ui, "Equipped", "EQUIPPED", "EQUIPPED", statText, THEME.TextSecondary, isSelected, false)
		elseif unlocked then
			styleSelfExplanatoryCard(ui, "Unlocked", "OWNED", "USE", statText, statCol, isSelected, false)
		elseif affordable then
			local buyBtnStr = if w.coreCost > 0
				then string.format("BUY %s\n+%d CORES", formatCompactPrice(w.cost), w.coreCost)
				else string.format("BUY %s", formatCompactPrice(w.cost))
			styleSelfExplanatoryCard(
				ui,
				"Affordable",
				if isBest then "RECOMMENDED" else w.category,
				buyBtnStr,
				statText,
				statCol,
				isSelected,
				isBest
			)
		elseif isMythicOnly and w.robuxPrice then
			styleSelfExplanatoryCard(ui, "Robux", "VIP", string.format("R$ %d", w.robuxPrice), statText, THEME.TextSecondary, isSelected, false)
		elseif not hasBuyCost and w.milestoneLevel then
			styleSelfExplanatoryCard(
				ui,
				"Milestone",
				string.format("LEVEL %d", w.milestoneLevel),
				string.format("LV.%d", w.milestoneLevel),
				statText,
				THEME.TextSecondary,
				isSelected,
				false
			)
		else
			local lockBtnStr = if w.coreCost > 0
				then string.format("%s\n+%d CORES", formatCompactPrice(w.cost), w.coreCost)
				else formatCompactPrice(w.cost)
			styleSelfExplanatoryCard(ui, "Locked", w.category, lockBtnStr, statText, THEME.TextSecondary, isSelected, false)
		end
	end
end

do
	Rows.refreshWeaponsFilterChips = buildFilterChipsBar(
		FilterBars.weapons,
		{
			{ id = "ALL", label = "ALL" },
			{ id = "MY_GEAR", label = "OWNED" },
			{ id = "CAN_BUY", label = "CAN BUY" },
			{ id = "FIND_BEST", label = "RECOMMENDED", gold = true, isAction = true },
		},
		function()
			return activeWeaponFilter
		end,
		function(nextFilter: string)
			if nextFilter == "FIND_BEST" then
				activeWeaponFilter = "ALL"
				weaponsPage.CanvasPosition = Vector2.new(0, 0)
				local bestId = computeBestAffordableWeaponId(getPlayerCash(), getPlayerCores()) or computeClosestLockedWeaponId()
				if bestId and WEAPON_BY_ID[bestId] then
					focusedWeapon = WEAPON_BY_ID[bestId]
					if isWeaponUnlocked(bestId) or getPlayerCash() >= focusedWeapon.cost then
						setToast(string.format("RECOMMENDED: %s", focusedWeapon.displayName), SEMANTIC.Gold)
					else
						setToast(string.format("NEXT UNLOCK: %s (%s)", focusedWeapon.displayName, formatCompactPrice(focusedWeapon.cost)), SEMANTIC.Gold)
					end
				end
				refreshAllTabs()
				return
			end
			activeWeaponFilter = nextFilter :: WeaponFilterId
			weaponsPage.CanvasPosition = Vector2.new(0, 0)
			if activeWeaponFilter == "CAN_BUY" then
				local bestId = computeBestAffordableWeaponId(getPlayerCash(), getPlayerCores())
				if bestId and WEAPON_BY_ID[bestId] then
					focusedWeapon = WEAPON_BY_ID[bestId]
				else
					local goalId = computeClosestLockedWeaponId()
					if goalId and WEAPON_BY_ID[goalId] then
						focusedWeapon = WEAPON_BY_ID[goalId]
						setToast(string.format("NEXT TARGET: %s (%s)", focusedWeapon.displayName, formatCompactPrice(focusedWeapon.cost)), SEMANTIC.Gold)
					end
				end
			elseif not matchesWeaponFilter(focusedWeapon, activeWeaponFilter) then
				for _, w in ipairs(WEAPON_ITEMS) do
					if matchesWeaponFilter(w, activeWeaponFilter) then
						focusedWeapon = w
						break
					end
				end
			end
			refreshAllTabs()
		end
	)

	local wepPad = Instance.new("UIPadding")
	wepPad.PaddingTop = UDim.new(0, 8)
	wepPad.PaddingBottom = UDim.new(0, 12)
	wepPad.PaddingLeft = UDim.new(0, 8)
	wepPad.PaddingRight = UDim.new(0, 12)
	wepPad.Parent = weaponsPage

	local wepList = Instance.new("UIListLayout")
	wepList.Padding = UDim.new(0, 6)
	wepList.SortOrder = Enum.SortOrder.LayoutOrder
	wepList.Parent = weaponsPage

	for orderIdx, w in ipairs(WEAPON_ITEMS) do
		local ui = createSelfExplanatoryItemCard(
			weaponsPage,
			"WeaponCard_" .. w.id,
			orderIdx,
			w.displayName,
			string.format("%s DMG", formatNumber(w.damage)),
			SEMANTIC.Gold,
			"WeaponActionBtn",
			function()
				if focusedWeapon.id ~= w.id then
					focusedWeapon = w
					refreshShowroomPanel()
				end
			end
		)
		Rows.weaponRowUIs[w.id] = ui

		ui.row.Activated:Connect(function()
			focusedWeapon = w
			refreshAllTabs()
		end)

		ui.pillBtn.Activated:Connect(function()
			triggerPurchaseOrEquipWeapon(w, w.robuxPassKey ~= nil and w.cost <= 0)
		end)
	end
end

-- ARMOR VESTS (10) 1-Click Buy & Wear
local function triggerPurchaseOrEquipArmorVest(v: ArmorVestCardInfo, allowRobuxFallback: boolean?)
	focusedVest = v
	local unlocked = isArmorVestUnlocked(v.id)
	local cash = getPlayerCash()
	local cores = getPlayerCores()
	local hasBuyCost = (v.cost > 0 or v.coreCost > 0)

	if unlocked and v.id == equippedVestId then
		setToast(string.format("%s IS EQUIPPED (+%d SHIELD)", v.name, v.bonusShield), SEMANTIC.Emerald)
		refreshAllTabs()
		return
	end

	if not unlocked and not hasBuyCost and v.gamePassKey and v.robuxPrice and v.robuxPrice > 0 then
		triggerRobuxPurchase(v.gamePassKey, true, v.name, v.robuxPrice)
		return
	end

	if not unlocked and not hasBuyCost and v.milestoneLevel and not (allowRobuxFallback and v.gamePassKey) then
		if getPlayerLevel() >= v.milestoneLevel then
			player:SetAttribute("OpenAwardsHubRequested", os.clock())
			setToast(string.format("CLAIM LV.%d %s IN AWARDS", v.milestoneLevel, v.name), SEMANTIC.Gold)
		else
			setToast(string.format("UNLOCKS AT LEVEL %d: %s", v.milestoneLevel, v.name), SEMANTIC.Gold)
		end
		refreshAllTabs()
		return
	end

	if not unlocked and hasBuyCost and (cash < v.cost or cores < v.coreCost) then
		if allowRobuxFallback and v.gamePassKey and v.robuxPrice and v.robuxPrice > 0 then
			triggerRobuxPurchase(v.gamePassKey, true, v.name, v.robuxPrice)
			return
		end
		local missCash = math.max(0, v.cost - cash)
		local missCores = math.max(0, v.coreCost - cores)
		if missCash > 0 and missCores > 0 then
			setToast(string.format("INSUFFICIENT FUNDS: NEED $%s & %d CORES", formatNumber(missCash), missCores), SEMANTIC.Crimson)
		elseif missCores > 0 then
			setToast(string.format("INSUFFICIENT CORES: NEED %d MORE CORES", missCores), SEMANTIC.Crimson)
		else
			setToast(string.format("INSUFFICIENT FUNDS: NEED $%s MORE", formatNumber(math.max(1, missCash))), SEMANTIC.Crimson)
		end
		refreshAllTabs()
		return
	end

	local wasUnlocked = unlocked
	local ok, res = pcall(function()
		local fn = Remotes:GetFunction("PurchaseOrEquipArmorVest")
		return fn:InvokeServer(v.id)
	end)

	if ok then
		local succeeded = (res == true)
			or (type(res) == "table" and (res.Success == true or res.Ok == true or res.EquippedArmorVest == v.id or res.VestId == v.id))
		if type(res) == "table" then
			applyWeaponAndVestPayload(res)
			if not succeeded and type(res.Message) == "string" and res.Message ~= "" then
				setToast(res.Message, SEMANTIC.Crimson)
			end
		end
		if succeeded then
			unlockedVests[v.id] = true
			equippedVestId = v.id
			turntableYaw = (turntableYaw + 18) % 360
			previewTiltPopTimer = 0.24
			if wasUnlocked then
				setToast(string.format("EQUIPPED %s (+%d SHIELD)", v.name, v.bonusShield), SEMANTIC.Emerald)
			else
				setToast(string.format("PURCHASED & EQUIPPED %s (+%d SHIELD)", v.name, v.bonusShield), SEMANTIC.Emerald)
			end
		end
	end

	refreshAllTabs()
end

local function refreshVestsTab()
	if Rows.refreshVestsFilterChips then
		Rows.refreshVestsFilterChips()
	end
	local cash = getPlayerCash()
	local cores = getPlayerCores()
	local recVestId = computeRecommendedArmorVestId()
	local eqVestObj = ARMOR_VEST_BY_ID[equippedVestId] or ARMOR_VEST_ITEMS[1]

	local closestVestId: string? = nil
	local anyCanBuy = false
	for _, v in ipairs(ARMOR_VEST_ITEMS) do
		if not isArmorVestUnlocked(v.id) and (v.cost > 0 or v.coreCost > 0) then
			if not closestVestId then
				closestVestId = v.id
			end
			if cash >= v.cost and cores >= v.coreCost then
				anyCanBuy = true
			end
		end
	end

	for orderIdx, v in ipairs(ARMOR_VEST_ITEMS) do
		local ui = Rows.vestRowUIs[v.id]
		if not ui then
			continue
		end

		local unlocked = isArmorVestUnlocked(v.id)
		local isEq = (v.id == equippedVestId)
		local isSelected = (v.id == focusedVest.id)
		local hasBuyCost = (v.cost > 0 or v.coreCost > 0)
		local affordable = (not unlocked) and hasBuyCost and (cash >= v.cost) and (cores >= v.coreCost)
		local isBest = (v.id == recVestId)

		if isEq and unlocked then
			ui.row.LayoutOrder = 100 + orderIdx
		elseif isBest then
			ui.row.LayoutOrder = 200 + orderIdx
		elseif affordable then
			ui.row.LayoutOrder = 300 + orderIdx
		elseif unlocked then
			ui.row.LayoutOrder = 400 + orderIdx
		else
			ui.row.LayoutOrder = 500 + orderIdx
		end

		local visible = matchesVestFilter(v, activeVestFilter)
		if activeVestFilter == "CAN_BUY" and not anyCanBuy and v.id == closestVestId then
			visible = true
		end
		ui.row.Visible = visible

		local shieldGain = v.bonusShield - eqVestObj.bonusShield
		local statText = if shieldGain > 0 and not isEq
			then string.format("+%d SHIELD (+%d)  |  %d%% BLOCK", v.bonusShield, shieldGain, v.damageReductionPct)
			else string.format("+%d SHIELD  |  %d%% BLOCK", v.bonusShield, v.damageReductionPct)
		local statCol = if shieldGain > 0 and not isEq then SEMANTIC.Emerald else THEME.TextSecondary

		if isEq and unlocked then
			styleSelfExplanatoryCard(ui, "Equipped", "EQUIPPED", "EQUIPPED", statText, THEME.TextSecondary, isSelected, false)
		elseif unlocked then
			styleSelfExplanatoryCard(ui, "Unlocked", "OWNED", "EQUIP", statText, statCol, isSelected, false)
		elseif affordable then
			local costStr = if v.coreCost > 0
				then string.format("BUY %s\n+%d CORES", formatCompactPrice(v.cost), v.coreCost)
				else string.format("BUY %s", formatCompactPrice(v.cost))
			styleSelfExplanatoryCard(ui, "Affordable", if isBest then "RECOMMENDED" else string.format("TIER %d", v.tier), costStr, statText, statCol, isSelected, isBest)
		elseif v.gamePassKey and v.robuxPrice and not hasBuyCost then
			styleSelfExplanatoryCard(ui, "Robux", "VIP", string.format("R$ %d", v.robuxPrice), statText, THEME.TextSecondary, isSelected, false)
		elseif not hasBuyCost and v.milestoneLevel then
			styleSelfExplanatoryCard(ui, "Milestone", string.format("LEVEL %d", v.milestoneLevel), string.format("LV.%d", v.milestoneLevel), statText, THEME.TextSecondary, isSelected, false)
		else
			local btnCost = if v.coreCost > 0
				then string.format("%s\n+%d CORES", formatCompactPrice(v.cost), v.coreCost)
				else formatCompactPrice(v.cost)
			styleSelfExplanatoryCard(ui, "Locked", string.format("TIER %d", v.tier), btnCost, statText, THEME.TextSecondary, isSelected, false)
		end
	end
end

do
	Rows.refreshVestsFilterChips = buildFilterChipsBar(
		FilterBars.vests,
		{
			{ id = "ALL", label = "ALL" },
			{ id = "MY_GEAR", label = "OWNED" },
			{ id = "CAN_BUY", label = "CAN BUY" },
			{ id = "GO_SHIELD_UPG", label = "SHIELD TECH", isAction = true, hideWhenBoothLocked = true },
		},
		function()
			return activeVestFilter
		end,
		function(nextFilter: string)
			if nextFilter == "GO_SHIELD_UPG" then
				activeUpgradeFilter = "VEST_DASH"
				previewTrackHighlight = "ExoShield"
				if switchTabRef then
					switchTabRef("Upgrades")
				end
				return
			end
			activeVestFilter = nextFilter :: VestFilterId
			vestsPage.CanvasPosition = Vector2.new(0, 0)
			if activeVestFilter == "CAN_BUY" then
				local recId = computeRecommendedArmorVestId()
				if recId and ARMOR_VEST_BY_ID[recId] then
					focusedVest = ARMOR_VEST_BY_ID[recId]
				else
					setToast("EARN MORE CASH & CORES TO UNLOCK HIGHER TIER ARMOR", SEMANTIC.Gold)
				end
			elseif not matchesVestFilter(focusedVest, activeVestFilter) then
				for _, v in ipairs(ARMOR_VEST_ITEMS) do
					if matchesVestFilter(v, activeVestFilter) then
						focusedVest = v
						break
					end
				end
			end
			refreshAllTabs()
		end
	)

	local vestPad = Instance.new("UIPadding")
	vestPad.PaddingTop = UDim.new(0, 8)
	vestPad.PaddingBottom = UDim.new(0, 12)
	vestPad.PaddingLeft = UDim.new(0, 8)
	vestPad.PaddingRight = UDim.new(0, 12)
	vestPad.Parent = vestsPage

	local vestList = Instance.new("UIListLayout")
	vestList.Padding = UDim.new(0, 6)
	vestList.SortOrder = Enum.SortOrder.LayoutOrder
	vestList.Parent = vestsPage

	for orderIdx, v in ipairs(ARMOR_VEST_ITEMS) do
		local statSummary = string.format("+%d SHIELD  |  %d%% BLOCK", v.bonusShield, v.damageReductionPct)
		local ui = createSelfExplanatoryItemCard(
			vestsPage,
			"VestCard_" .. v.id,
			orderIdx,
			v.name,
			statSummary,
			SEMANTIC.Gold,
			"VestActionBtn",
			function()
				if focusedVest.id ~= v.id then
					focusedVest = v
					refreshShowroomPanel()
				end
			end
		)
		Rows.vestRowUIs[v.id] = ui

		ui.row.Activated:Connect(function()
			focusedVest = v
			refreshAllTabs()
		end)

		ui.pillBtn.Activated:Connect(function()
			triggerPurchaseOrEquipArmorVest(v, v.gamePassKey ~= nil and v.cost <= 0)
		end)
	end
end

-- CARS / VEHICLES (24) 1-Click Buy, Equip & Immediate Spawn (`Remotes.SpawnVehicle:FireServer(v.id, not isInLobby)`)
local function summonOwnedVehicleNow(v: VehicleCardInfo, justBought: boolean)
	local isInLobby = isPlayerInLobby()
	pcall(function()
		local spawnEv = (Remotes :: any).SpawnVehicle or Remotes:GetEvent("SpawnVehicle")
		if spawnEv then
			spawnEv:FireServer(v.id, not isInLobby)
		end
	end)

	if not isInLobby then
		setToast(
			if justBought then string.format("PURCHASED & DEPLOYED %s", v.name) else string.format("DEPLOYED %s", v.name),
			SEMANTIC.Emerald
		)
		if closeGarageModalRef then
			closeGarageModalRef()
		end
	else
		setToast(
			if justBought then string.format("PURCHASED & SELECTED %s", v.name) else string.format("SELECTED %s", v.name),
			SEMANTIC.Emerald
		)
	end
end

local function triggerQuickUnlockOrEquipVehicle(v: VehicleCardInfo, spawnNow: boolean?)
	focusedVehicle = v
	local shouldSpawn = (spawnNow ~= false)
	local cash = getPlayerCash()
	local cores = getPlayerCores()
	local unlocked = isVehicleUnlocked(v.id) or (not v.isSpecialOrVip and v.price <= 0)
	local hasCashOrCoreCost = (v.price > 0 or v.coreCost > 0)

	if not unlocked then
		-- 1) Special Combat Vehicle with Cash + Core Cost -> Purchase via `Remotes.PurchaseVehicle`
		if v.isSpecialOrVip and hasCashOrCoreCost then
			if cash >= v.price and cores >= v.coreCost then
				pcall(function()
					Remotes:GetEvent("PurchaseVehicle"):FireServer(v.id)
				end)
				unlockedVehicles[v.id] = true
				equippedVehicleId = v.id
				turntableYaw = (turntableYaw + 18) % 360
				previewTiltPopTimer = 0.24
				refreshAllTabs()
				if shouldSpawn then
					task.delay(0.16, function()
						summonOwnedVehicleNow(v, true)
					end)
				end
				return
			else
				local missCash = math.max(0, v.price - cash)
				local missCores = math.max(0, v.coreCost - cores)
				if missCash > 0 and missCores > 0 then
					setToast(string.format("INSUFFICIENT FUNDS: NEED $%s & %d CORES", formatNumber(missCash), missCores), SEMANTIC.Crimson)
				elseif missCores > 0 then
					setToast(string.format("INSUFFICIENT CORES: NEED %d MORE CORES", missCores), SEMANTIC.Crimson)
				else
					setToast(string.format("INSUFFICIENT FUNDS: NEED $%s MORE", formatNumber(math.max(1, missCash))), SEMANTIC.Crimson)
				end
				refreshAllTabs()
				return
			end
		end

		-- 2) VIP Robux-only Combat Vehicle
		if v.robuxPrice > 0 and v.productKey ~= "" then
			triggerRobuxPurchase(v.productKey, true, v.name, v.robuxPrice)
			return
		end

		-- 3) Milestone-only Combat Vehicle
		if not hasCashOrCoreCost and v.milestoneLevel then
			if getPlayerLevel() >= v.milestoneLevel then
				player:SetAttribute("OpenAwardsHubRequested", os.clock())
				setToast(string.format("CLAIM LV.%d %s IN AWARDS", v.milestoneLevel, v.name), SEMANTIC.Gold)
			else
				setToast(string.format("UNLOCKS AT LEVEL %d: %s", v.milestoneLevel, v.name), SEMANTIC.Gold)
			end
			refreshAllTabs()
			return
		end

		-- 4) Standard Cash Vehicle affordability check
		if v.price > 0 and cash < v.price then
			setToast(string.format("INSUFFICIENT FUNDS: NEED $%s MORE", formatNumber(math.max(1, v.price - cash))), SEMANTIC.Crimson)
			refreshAllTabs()
			return
		end
	end

	local wasAlreadyUnlocked = unlocked
	local succeeded = false

	if unlocked and equippedVehicleId == v.id then
		succeeded = true
	else
		local ok, res = callRemote({ "QuickUnlockNextVehicle" }, v.id)
		if ok and type(res) == "table" then
			if res.Success == true then
				unlockedVehicles[v.id] = true
				equippedVehicleId = v.id
				turntableYaw = (turntableYaw + 18) % 360
				previewTiltPopTimer = 0.24
				succeeded = true
			elseif unlocked then
				callRemote({ "SelectVehicle" }, v.id)
				equippedVehicleId = v.id
				succeeded = true
			elseif type(res.Message) == "string" and res.Message ~= "" then
				setToast(res.Message, SEMANTIC.Crimson)
			end
		else
			callRemote({ "SelectVehicle", "PurchaseVehicle" }, v.id)
			unlockedVehicles[v.id] = true
			equippedVehicleId = v.id
			succeeded = true
		end
	end

	refreshAllTabs()
	if succeeded and shouldSpawn then
		summonOwnedVehicleNow(v, not wasAlreadyUnlocked)
	end
end

local function computeBestAffordableVehicleId(cash: number, cores: number): string?
	local bestId: string? = nil
	local bestPrice = -1
	for _, v in ipairs(VEHICLE_CLASSES) do
		local hasCost = (v.price > 0 or v.coreCost > 0)
		if hasCost and not isVehicleUnlocked(v.id) and cash >= v.price and cores >= v.coreCost then
			local score = v.price + v.coreCost * 500
			if score > bestPrice then
				bestPrice = score
				bestId = v.id
			end
		end
	end
	return bestId
end

local function computeClosestLockedVehicleId(): string?
	local bestId: string? = nil
	local bestCost = math.huge
	for _, v in ipairs(VEHICLE_CLASSES) do
		if not isVehicleUnlocked(v.id) and v.price > 0 and v.coreCost <= 0 then
			if v.price < bestCost then
				bestCost = v.price
				bestId = v.id
			end
		end
	end
	return bestId
end

local function refreshVehiclesTab()
	if Rows.refreshVehiclesFilterChips then
		Rows.refreshVehiclesFilterChips()
	end
	local cash = getPlayerCash()
	local cores = getPlayerCores()
	local bestVehId = computeBestAffordableVehicleId(cash, cores)
	local closestVehId = computeClosestLockedVehicleId()
	local eqVeh = VEHICLE_BY_ID[equippedVehicleId] or VEHICLE_CLASSES[1]

	local anyCanBuy = false
	if activeVehicleFilter == "CAN_BUY" then
		for _, v in ipairs(VEHICLE_CLASSES) do
			if matchesVehicleFilter(v, "CAN_BUY") then
				anyCanBuy = true
				break
			end
		end
	end

	for orderIdx, v in ipairs(VEHICLE_CLASSES) do
		local ui = Rows.vehicleRowUIs[v.id]
		if not ui then
			continue
		end

		local unlocked = isVehicleUnlocked(v.id) or (not v.isSpecialOrVip and v.price <= 0)
		local isEq = (v.id == equippedVehicleId)
		local isSelected = (v.id == focusedVehicle.id)
		local hasCashOrCore = (v.price > 0 or v.coreCost > 0)
		local affordable = (not unlocked) and hasCashOrCore and (cash >= v.price) and (cores >= v.coreCost)
		local isBest = (v.id == bestVehId)

		if isEq and unlocked then
			ui.row.LayoutOrder = 100 + orderIdx
		elseif isBest then
			ui.row.LayoutOrder = 200 + orderIdx
		elseif affordable then
			ui.row.LayoutOrder = 300 + orderIdx
		elseif unlocked then
			ui.row.LayoutOrder = 400 + orderIdx
		else
			ui.row.LayoutOrder = 500 + orderIdx
		end

		local visible = matchesVehicleFilter(v, activeVehicleFilter)
		if activeVehicleFilter == "CAN_BUY" and not anyCanBuy and v.id == closestVehId then
			visible = true
		end
		ui.row.Visible = visible

		local statText = if v.topSpeed > eqVeh.topSpeed and not isEq
			then string.format("%d MPH (+%d)  |  %s HP", v.topSpeed, v.topSpeed - eqVeh.topSpeed, formatNumber(v.maxHealth))
			else string.format("%d MPH  |  %s HP", v.topSpeed, formatNumber(v.maxHealth))
		local statCol = if (v.topSpeed > eqVeh.topSpeed or v.maxHealth > eqVeh.maxHealth) and not isEq then SEMANTIC.Emerald else THEME.TextSecondary

		if isEq and unlocked then
			styleSelfExplanatoryCard(ui, "Equipped", "EQUIPPED", "SPAWN", statText, THEME.TextSecondary, isSelected, false)
		elseif unlocked then
			styleSelfExplanatoryCard(ui, "Unlocked", "OWNED", "DRIVE", statText, statCol, isSelected, false)
		elseif affordable then
			local costStr = if v.coreCost > 0
				then string.format("BUY %s\n+%d CORES", formatCompactPrice(v.price), v.coreCost)
				else string.format("BUY %s", formatCompactPrice(v.price))
			styleSelfExplanatoryCard(ui, "Affordable", if isBest then "RECOMMENDED" else string.format("TIER %d", v.baseTier), costStr, statText, statCol, isSelected, isBest)
		elseif v.robuxPrice > 0 and v.productKey ~= "" and not hasCashOrCore then
			styleSelfExplanatoryCard(ui, "Robux", "VIP", string.format("R$ %d", v.robuxPrice), statText, THEME.TextSecondary, isSelected, false)
		elseif not hasCashOrCore and v.milestoneLevel then
			styleSelfExplanatoryCard(ui, "Milestone", string.format("LEVEL %d", v.milestoneLevel), string.format("LV.%d", v.milestoneLevel), statText, THEME.TextSecondary, isSelected, false)
		else
			local btnCost = if v.coreCost > 0
				then string.format("%s\n+%d CORES", formatCompactPrice(v.price), v.coreCost)
				else formatCompactPrice(v.price)
			styleSelfExplanatoryCard(ui, "Locked", string.format("TIER %d", v.baseTier), btnCost, statText, THEME.TextSecondary, isSelected, false)
		end
	end
end

do
	Rows.refreshVehiclesFilterChips = buildFilterChipsBar(
		FilterBars.vehicles,
		{
			{ id = "ALL", label = "ALL" },
			{ id = "MY_GEAR", label = "OWNED" },
			{ id = "CAN_BUY", label = "CAN BUY" },
			{ id = "OPEN_CUSTOMIZE", label = "PAINT & RIMS", nameOverride = "CustomizeTabBtn", isAction = true },
		},
		function()
			return activeVehicleFilter
		end,
		function(nextFilter: string)
			if nextFilter == "OPEN_CUSTOMIZE" then
				if switchTabRef then
					switchTabRef("Customize")
				end
				return
			end
			activeVehicleFilter = nextFilter :: VehicleFilterId
			vehiclesPage.CanvasPosition = Vector2.new(0, 0)
			if activeVehicleFilter == "CAN_BUY" then
				local bestId = computeBestAffordableVehicleId(getPlayerCash(), getPlayerCores())
				if bestId and VEHICLE_BY_ID[bestId] then
					focusedVehicle = VEHICLE_BY_ID[bestId]
				else
					local goalId = computeClosestLockedVehicleId()
					if goalId and VEHICLE_BY_ID[goalId] then
						focusedVehicle = VEHICLE_BY_ID[goalId]
						setToast(string.format("NEXT TARGET: %s (%s)", focusedVehicle.name, formatCompactPrice(focusedVehicle.price)), SEMANTIC.Gold)
					end
				end
			elseif not matchesVehicleFilter(focusedVehicle, activeVehicleFilter) then
				for _, v in ipairs(VEHICLE_CLASSES) do
					if matchesVehicleFilter(v, activeVehicleFilter) then
						focusedVehicle = v
						break
					end
				end
			end
			refreshAllTabs()
		end
	)

	-- Back-to-Cars bar on Customize sub-tab
	buildFilterChipsBar(
		FilterBars.customize,
		{
			{ id = "BACK_TO_CARS", label = "< BACK TO VEHICLE SHOWROOM", gold = true, isAction = true },
		},
		function()
			return ""
		end,
		function(_id: string)
			if switchTabRef then
				switchTabRef("Vehicles")
			end
		end
	)

	local vehPad = Instance.new("UIPadding")
	vehPad.PaddingTop = UDim.new(0, 8)
	vehPad.PaddingBottom = UDim.new(0, 12)
	vehPad.PaddingLeft = UDim.new(0, 8)
	vehPad.PaddingRight = UDim.new(0, 12)
	vehPad.Parent = vehiclesPage

	local vehList = Instance.new("UIListLayout")
	vehList.Padding = UDim.new(0, 6)
	vehList.SortOrder = Enum.SortOrder.LayoutOrder
	vehList.Parent = vehiclesPage

	for orderIdx, v in ipairs(VEHICLE_CLASSES) do
		local ui = createSelfExplanatoryItemCard(
			vehiclesPage,
			"Card_" .. v.id,
			orderIdx,
			v.name,
			string.format("%d MPH  |  %s HP", v.topSpeed, formatNumber(v.maxHealth)),
			SEMANTIC.Gold,
			"QuickUnlockBtn",
			function()
				if focusedVehicle.id ~= v.id then
					focusedVehicle = v
					refreshShowroomPanel()
				end
			end
		)
		Rows.vehicleRowUIs[v.id] = ui

		ui.row.Activated:Connect(function()
			focusedVehicle = v
			refreshAllTabs()
		end)

		ui.pillBtn.Activated:Connect(function()
			triggerQuickUnlockOrEquipVehicle(v, true)
		end)
	end
end

--------------------------------------------------------------------------------
-- 12. UPGRADES WORKBENCH TAB: High-Contrast 16 Tracks x 30 Levels
--------------------------------------------------------------------------------
do
	local upgPad = Instance.new("UIPadding")
	upgPad.PaddingTop = UDim.new(0, 8)
	upgPad.PaddingBottom = UDim.new(0, 14)
	upgPad.PaddingLeft = UDim.new(0, 8)
	upgPad.PaddingRight = UDim.new(0, 12)
	upgPad.Parent = upgradesPage

	local upgLayout = Instance.new("UIListLayout")
	upgLayout.Padding = UDim.new(0, 6)
	upgLayout.SortOrder = Enum.SortOrder.LayoutOrder
	upgLayout.Parent = upgradesPage
end

local function createSectionHeader(parentPage: ScrollingFrame, order: number, titleText: string, rightHint: string, _accentCol: Color3?): Frame
	local hdr = Instance.new("Frame")
	hdr.Name = "SectionHeader_" .. tostring(order)
	hdr.LayoutOrder = order
	hdr.Size = UDim2.new(1, 0, 0, 32)
	hdr.ZIndex = 6
	hdr.Parent = parentPage
	local hPanel = styleTacticalPanel(hdr, SEMANTIC.Gold, {
		cornerRadius = 6,
		transparency = 0.0,
		spine = true,
		corners = false,
		bgColor = THEME.HeaderBg,
		borderColor = THEME.BorderMuted,
		borderThickness = 1.0,
	})
	if hPanel.spine then
		hPanel.spine.BackgroundTransparency = 0.0
	end

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(0.62, -18, 1, 0)
	lbl.Position = UDim2.fromOffset(16, 0)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = titleText
	lbl.TextSize = 13
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.TextColor3 = THEME.TextPrimary
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.ZIndex = 7
	lbl.Parent = hdr

	local hint = Instance.new("TextLabel")
	hint.Size = UDim2.new(0.38, -14, 1, 0)
	hint.Position = UDim2.new(0.62, 0, 0, 0)
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.GothamBold
	hint.Text = rightHint
	hint.TextSize = 12
	hint.TextTruncate = Enum.TextTruncate.AtEnd
	hint.TextColor3 = THEME.TextSecondary
	hint.TextXAlignment = Enum.TextXAlignment.Right
	hint.ZIndex = 7
	hint.Parent = hdr
	return hdr
end

Rows.upgWeaponHeader = createSectionHeader(upgradesPage, 1, "WEAPON & TURRET SYSTEMS", "DAMAGE  |  CRIT  |  FIRE RATE")
Rows.upgVestHeader = createSectionHeader(upgradesPage, 10, "ARMOR & SHIELD SYSTEMS", "SHIELD HP  |  DASH  |  EXTRACTOR")
Rows.upgVehicleHeader = createSectionHeader(upgradesPage, 20, "VEHICLE PERFORMANCE", "PLOW  |  ARMOR  |  ENGINE")
Rows.upgGadgetHeader = createSectionHeader(upgradesPage, 40, "TACTICAL MODULES", "[Q] ACTIVE & PASSIVE SKILLS")

type UpgradeRowUI = {
	card: TextButton,
	panel: TacticalPanelHandle,
	recBadge: Frame,
	lvlLabel: TextLabel,
	beforeAfterLbl: TextLabel,
	howHelpsLbl: TextLabel,
	progFill: Frame,
	buyBtn: TextButton,
	buyStroke: UIStroke,
	buyHighlight: InteractiveHighlightHandle,
	buyTitleLbl: TextLabel,
	buyCostLbl: TextLabel,
}
Rows.upgradeRows = {} :: { [string]: UpgradeRowUI }

local function refreshUpgradesTab()
	if Rows.refreshUpgradesFilterChips then
		Rows.refreshUpgradesFilterChips()
	end
	local cash = getPlayerCash()
	local cores = getPlayerCores()
	local recId = computeRecommendedUpgradeTrackId()

	Rows.upgWeaponHeader.Visible = (activeUpgradeFilter == "ALL" or activeUpgradeFilter == "WEAPON_CRIT")
	Rows.upgVestHeader.Visible = (activeUpgradeFilter == "ALL" or activeUpgradeFilter == "VEST_DASH")
	Rows.upgVehicleHeader.Visible = (activeUpgradeFilter == "ALL" or activeUpgradeFilter == "VEHICLE")
	Rows.upgGadgetHeader.Visible = (activeUpgradeFilter == "ALL" or activeUpgradeFilter == "VEHICLE")

	for _, track in ipairs(UPGRADE_TRACKS) do
		local ui = Rows.upgradeRows[track.id]
		if not ui then
			continue
		end
		local visible = (activeUpgradeFilter == "ALL")
			or (activeUpgradeFilter == "WEAPON_CRIT" and track.group == "WeaponCrit")
			or (activeUpgradeFilter == "VEST_DASH" and track.group == "VestDash")
			or (activeUpgradeFilter == "VEHICLE" and track.group == "Vehicle")
		ui.card.Visible = visible

		local lvl = getUpgradeLevel(track.id)
		local nextCost = getUpgradeNextCost(track.id, lvl)
		local nextCoreCost = getUpgradeNextCoreCost(track.id, lvl)
		local isSelected = (previewTrackHighlight == track.id)
		local isRec = (recId == track.id and lvl < MAX_UPGRADE_LEVEL)
		local isAffordable = (nextCost ~= nil and lvl < MAX_UPGRADE_LEVEL and cash >= nextCost and cores >= nextCoreCost)

		ui.card.BackgroundColor3 = if isSelected then THEME.SurfaceHover else THEME.Surface
		if ui.panel.spine then
			ui.panel.spine.BackgroundColor3 = if isSelected then SEMANTIC.Gold elseif lvl >= MAX_UPGRADE_LEVEL then SEMANTIC.Emerald else SEMANTIC.Gold
			ui.panel.spine.BackgroundTransparency = if isSelected or lvl >= MAX_UPGRADE_LEVEL then 0.0 else 1.0
		end

		ui.recBadge.Visible = isRec
		ui.lvlLabel.Text = if lvl >= MAX_UPGRADE_LEVEL
			then string.format("MAX %d/%d", MAX_UPGRADE_LEVEL, MAX_UPGRADE_LEVEL)
			else string.format("LV. %d / %d", lvl, MAX_UPGRADE_LEVEL)
		ui.lvlLabel.TextColor3 = if lvl >= MAX_UPGRADE_LEVEL then SEMANTIC.Emerald else THEME.TextOwned
		ui.beforeAfterLbl.Text = track.beforeAfterText(lvl, MAX_UPGRADE_LEVEL)
		ui.beforeAfterLbl.TextColor3 = if lvl >= MAX_UPGRADE_LEVEL then SEMANTIC.Emerald else THEME.TextOwned
		ui.howHelpsLbl.Text = stripRolePrefix(track.howItHelps)
		ui.progFill.Size = UDim2.fromScale(math.clamp(lvl / MAX_UPGRADE_LEVEL, 0.04, 1.0), 1)
		ui.progFill.BackgroundColor3 = if lvl >= MAX_UPGRADE_LEVEL then SEMANTIC.Emerald else SEMANTIC.Gold

		local cardBorderCol = if isSelected then SEMANTIC.Gold else THEME.BorderMuted
		local cardBorderThick = if isSelected then 2.0 else 1.0

		if not nextCost or lvl >= MAX_UPGRADE_LEVEL then
			ui.buyBtn.BackgroundColor3 = SEMANTIC.Emerald
			ui.buyTitleLbl.Text = "MAXED"
			ui.buyTitleLbl.Position = UDim2.fromOffset(6, 17)
			ui.buyTitleLbl.Size = UDim2.new(1, -12, 0, 26)
			ui.buyTitleLbl.TextColor3 = Color3.fromRGB(6, 19, 14)
			ui.buyCostLbl.Visible = false
			ui.buyHighlight.refreshBase(Color3.fromRGB(52, 211, 153), 1.0, 0.0, cardBorderCol, cardBorderThick, 0.0)
		else
			local costBadgeText = if nextCoreCost > 0
				then string.format("%s + %dC", formatCompactPrice(nextCost), nextCoreCost)
				else formatCompactPrice(nextCost)
			if isAffordable then
				ui.buyBtn.BackgroundColor3 = SEMANTIC.Gold
				ui.buyTitleLbl.Text = "UPGRADE"
				ui.buyTitleLbl.Position = UDim2.fromOffset(6, 8)
				ui.buyTitleLbl.Size = UDim2.new(1, -12, 0, 18)
				ui.buyTitleLbl.TextColor3 = THEME.DarkInk
				ui.buyCostLbl.Visible = true
				ui.buyCostLbl.Text = costBadgeText
				ui.buyCostLbl.TextColor3 = THEME.DarkInk
				ui.buyHighlight.refreshBase(THEME.ExoticGoldBright, 1.0, 0.0, cardBorderCol, cardBorderThick, 0.0)
			else
				ui.buyBtn.BackgroundColor3 = THEME.BtnMuted
				ui.buyTitleLbl.Text = "UPGRADE"
				ui.buyTitleLbl.Position = UDim2.fromOffset(6, 8)
				ui.buyTitleLbl.Size = UDim2.new(1, -12, 0, 18)
				ui.buyTitleLbl.TextColor3 = THEME.TextSecondary
				ui.buyCostLbl.Visible = true
				ui.buyCostLbl.Text = costBadgeText
				ui.buyCostLbl.TextColor3 = THEME.TextSecondary
				ui.buyHighlight.refreshBase(THEME.WalletBorder, 1.0, 0.0, cardBorderCol, cardBorderThick, 0.0)
			end
		end
	end
end

do
	Rows.refreshUpgradesFilterChips = buildFilterChipsBar(
		FilterBars.upgrades,
		{
			{ id = "ALL", label = "ALL" },
			{ id = "WEAPON_CRIT", label = "WEAPONS" },
			{ id = "VEST_DASH", label = "ARMOR" },
			{ id = "VEHICLE", label = "VEHICLES" },
			{ id = "GO_3D_ARMOR", label = "ARMOR BAY", isAction = true, hideWhenBoothLocked = true },
		},
		function()
			return activeUpgradeFilter
		end,
		function(nextFilter: string)
			if nextFilter == "GO_3D_ARMOR" then
				if switchTabRef then
					switchTabRef("Vests")
				end
				return
			end
			activeUpgradeFilter = nextFilter :: UpgradeFilterId
			upgradesPage.CanvasPosition = Vector2.new(0, 0)
			local cur = UPGRADE_TRACK_BY_ID[previewTrackHighlight or ""]
			if activeUpgradeFilter == "WEAPON_CRIT" and (not cur or cur.group ~= "WeaponCrit") then
				previewTrackHighlight = "WeaponOverclock"
			elseif activeUpgradeFilter == "VEST_DASH" and (not cur or cur.group ~= "VestDash") then
				previewTrackHighlight = "ExoShield"
			elseif activeUpgradeFilter == "VEHICLE" and (not cur or cur.group ~= "Vehicle") then
				previewTrackHighlight = "Plow"
			end
			refreshAllTabs()
		end
	)
end

local function triggerPurchaseUpgradeTrack(track: UpgradeTrackSpec)
	previewTrackHighlight = track.id
	local lvl = getUpgradeLevel(track.id)
	local cost = getUpgradeNextCost(track.id, lvl)
	local coreCost = getUpgradeNextCoreCost(track.id, lvl)
	if not cost or lvl >= MAX_UPGRADE_LEVEL then
		setToast(string.format("%s IS AT MAX LEVEL", track.title), SEMANTIC.Emerald)
		refreshAllTabs()
		return
	end
	local cash = getPlayerCash()
	local cores = getPlayerCores()
	if cash < cost or cores < coreCost then
		local missCash = math.max(0, cost - cash)
		local missCores = math.max(0, coreCost - cores)
		if missCash > 0 and missCores > 0 then
			setToast(string.format("INSUFFICIENT FUNDS: NEED $%s & %d CORES", formatNumber(missCash), missCores), SEMANTIC.Crimson)
		elseif missCores > 0 then
			setToast(string.format("INSUFFICIENT CORES: NEED %d MORE CORES", missCores), SEMANTIC.Crimson)
		else
			setToast(string.format("INSUFFICIENT FUNDS: NEED $%s MORE", formatNumber(math.max(1, missCash))), SEMANTIC.Crimson)
		end
		refreshAllTabs()
		return
	end
	local ok, res = callRemote({ "PurchaseUpgrade", "UpgradeStat", "BuyUpgrade", "UpgradeVehicle" }, track.id)
	if ok and res ~= false then
		turntableYaw = (turntableYaw + 14) % 360
		previewTiltPopTimer = 0.22
		setToast(string.format("UPGRADED %s TO LV.%d", track.title, math.min(MAX_UPGRADE_LEVEL, lvl + 1)), SEMANTIC.Emerald)
	end
	refreshAllTabs()
end

for _, track in ipairs(UPGRADE_TRACKS) do
	local card = Instance.new("TextButton")
	card.Name = "Upgrade_" .. track.id
	card.LayoutOrder = track.order
	card.Size = UDim2.new(1, 0, 0, 96)
	card.AutoButtonColor = false
	card.Selectable = false
	card.Active = true
	card.Text = ""
	card.ZIndex = 6
	card.Parent = upgradesPage
	local panel = styleTacticalPanel(card, SEMANTIC.Gold, {
		cornerRadius = 8,
		transparency = 0.0,
		spine = true,
		corners = false,
		bgColor = THEME.Surface,
		borderColor = THEME.BorderMuted,
		borderThickness = 1.0,
	})

	local title = Instance.new("TextLabel")
	title.Size = UDim2.fromOffset(252, 20)
	title.Position = UDim2.fromOffset(14, 9)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBlack
	title.Text = track.title
	title.TextSize = 15
	title.TextTruncate = Enum.TextTruncate.AtEnd
	title.TextColor3 = THEME.TextPrimary
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.ZIndex = 7
	title.Parent = card

	local recBadge = Instance.new("Frame")
	recBadge.Name = "RecommendedNextBadge"
	recBadge.Size = UDim2.fromOffset(96, 18)
	recBadge.Position = UDim2.fromOffset(270, 10)
	recBadge.BackgroundColor3 = Color3.fromRGB(43, 33, 16)
	recBadge.BorderSizePixel = 0
	recBadge.Visible = false
	recBadge.ZIndex = 8
	recBadge.Parent = card
	addCorner(recBadge, 4)
	addStroke(recBadge, SEMANTIC.Gold, 1.0, 0.0)

	local recLbl = Instance.new("TextLabel")
	recLbl.Size = UDim2.fromScale(1, 1)
	recLbl.BackgroundTransparency = 1
	recLbl.Font = Enum.Font.GothamBlack
	recLbl.Text = "RECOMMENDED"
	recLbl.TextSize = 10
	recLbl.TextColor3 = SEMANTIC.Gold
	recLbl.ZIndex = 9
	recLbl.Parent = recBadge

	local lvlLbl = Instance.new("TextLabel")
	lvlLbl.Size = UDim2.fromOffset(92, 18)
	lvlLbl.Position = UDim2.fromOffset(368, 10)
	lvlLbl.BackgroundTransparency = 1
	lvlLbl.Font = Enum.Font.GothamBlack
	lvlLbl.Text = string.format("LV. 1 / %d", MAX_UPGRADE_LEVEL)
	lvlLbl.TextSize = 12
	lvlLbl.TextColor3 = THEME.TextOwned
	lvlLbl.TextXAlignment = Enum.TextXAlignment.Right
	lvlLbl.ZIndex = 7
	lvlLbl.Parent = card

	local beforeAfterLbl = Instance.new("TextLabel")
	beforeAfterLbl.Size = UDim2.fromOffset(446, 18)
	beforeAfterLbl.Position = UDim2.fromOffset(14, 32)
	beforeAfterLbl.BackgroundTransparency = 1
	beforeAfterLbl.Font = Enum.Font.GothamBold
	beforeAfterLbl.Text = track.beforeAfterText(1, MAX_UPGRADE_LEVEL)
	beforeAfterLbl.TextSize = 13
	beforeAfterLbl.TextTruncate = Enum.TextTruncate.AtEnd
	beforeAfterLbl.TextColor3 = THEME.TextOwned
	beforeAfterLbl.TextXAlignment = Enum.TextXAlignment.Left
	beforeAfterLbl.ZIndex = 7
	beforeAfterLbl.Parent = card

	local howHelpsLbl = Instance.new("TextLabel")
	howHelpsLbl.Size = UDim2.fromOffset(446, 17)
	howHelpsLbl.Position = UDim2.fromOffset(14, 52)
	howHelpsLbl.BackgroundTransparency = 1
	howHelpsLbl.Font = Enum.Font.GothamMedium
	howHelpsLbl.Text = stripRolePrefix(track.howItHelps)
	howHelpsLbl.TextSize = 12
	howHelpsLbl.TextTruncate = Enum.TextTruncate.AtEnd
	howHelpsLbl.TextColor3 = THEME.TextSecondary
	howHelpsLbl.TextXAlignment = Enum.TextXAlignment.Left
	howHelpsLbl.ZIndex = 7
	howHelpsLbl.Parent = card

	local progTrack = Instance.new("Frame")
	progTrack.Size = UDim2.fromOffset(446, 7)
	progTrack.Position = UDim2.fromOffset(14, 76)
	progTrack.BackgroundColor3 = THEME.StatTrack
	progTrack.BorderSizePixel = 0
	progTrack.ClipsDescendants = true
	progTrack.ZIndex = 7
	progTrack.Parent = card
	addCorner(progTrack, 4)

	local progFill = Instance.new("Frame")
	progFill.Size = UDim2.fromScale(0.05, 1)
	progFill.BackgroundColor3 = SEMANTIC.Gold
	progFill.BorderSizePixel = 0
	progFill.ZIndex = 8
	progFill.Parent = progTrack
	addCorner(progFill, 4)

	local buyBtn = Instance.new("TextButton")
	buyBtn.Name = "UpgradeBtn"
	buyBtn.Size = UDim2.fromOffset(146, 60)
	buyBtn.Position = UDim2.new(1, -12, 0.5, 0)
	buyBtn.AnchorPoint = Vector2.new(1, 0.5)
	buyBtn.BackgroundColor3 = SEMANTIC.Gold
	buyBtn.AutoButtonColor = true
	buyBtn.Text = ""
	buyBtn.ZIndex = 8
	buyBtn.Parent = card
	addCorner(buyBtn, 7)
	local buyStroke = addStroke(buyBtn, THEME.ExoticGoldBright, 1.0, 0.0)

	local buyTitleLbl = Instance.new("TextLabel")
	buyTitleLbl.Size = UDim2.new(1, -12, 0, 18)
	buyTitleLbl.Position = UDim2.fromOffset(6, 8)
	buyTitleLbl.BackgroundTransparency = 1
	buyTitleLbl.Font = Enum.Font.GothamBlack
	buyTitleLbl.Text = "UPGRADE"
	buyTitleLbl.TextSize = 13
	buyTitleLbl.TextScaled = true
	buyTitleLbl.TextWrapped = false
	buyTitleLbl.TextColor3 = THEME.DarkInk
	buyTitleLbl.ZIndex = 9
	buyTitleLbl.Parent = buyBtn
	do
		local btLim = Instance.new("UITextSizeConstraint")
		btLim.MinTextSize = 10
		btLim.MaxTextSize = 14
		btLim.Parent = buyTitleLbl
	end

	local buyCostLbl = Instance.new("TextLabel")
	buyCostLbl.Size = UDim2.new(1, -12, 0, 20)
	buyCostLbl.Position = UDim2.fromOffset(6, 30)
	buyCostLbl.BackgroundTransparency = 1
	buyCostLbl.Font = Enum.Font.GothamBlack
	buyCostLbl.Text = "$350"
	buyCostLbl.TextSize = 13
	buyCostLbl.TextScaled = true
	buyCostLbl.TextWrapped = false
	buyCostLbl.TextColor3 = THEME.DarkInk
	buyCostLbl.ZIndex = 9
	buyCostLbl.Parent = buyBtn
	do
		local bcLim = Instance.new("UITextSizeConstraint")
		bcLim.MinTextSize = 10
		bcLim.MaxTextSize = 14
		bcLim.Parent = buyCostLbl
	end

	local function previewTrackOnly()
		if previewTrackHighlight ~= track.id then
			previewTrackHighlight = track.id
			refreshShowroomPanel()
		end
	end

	local buyHighlight = wireInteractiveHighlight(buyBtn, buyStroke, THEME.TextPrimary, previewTrackOnly, panel.stroke)

	Rows.upgradeRows[track.id] = {
		card = card,
		panel = panel,
		recBadge = recBadge,
		lvlLabel = lvlLbl,
		beforeAfterLbl = beforeAfterLbl,
		howHelpsLbl = howHelpsLbl,
		progFill = progFill,
		buyBtn = buyBtn,
		buyStroke = buyStroke,
		buyHighlight = buyHighlight,
		buyTitleLbl = buyTitleLbl,
		buyCostLbl = buyCostLbl,
	}

	card.Activated:Connect(function()
		previewTrackHighlight = track.id
		refreshAllTabs()
	end)
	buyBtn.Activated:Connect(function()
		triggerPurchaseUpgradeTrack(track)
	end)
end

--------------------------------------------------------------------------------
-- 13. Special Combat Skills ([Q] Active & Passive Gadgets inside UPGRADES)
--------------------------------------------------------------------------------
type GadgetRowUI = {
	card: Frame,
	panel: TacticalPanelHandle,
	btn: TextButton,
	btnStroke: UIStroke,
	btnHighlight: InteractiveHighlightHandle,
	btnLbl: TextLabel,
}
Rows.gadgetRows = {} :: { [string]: GadgetRowUI }

local function refreshGadgetsTab()
	local cash = getPlayerCash()
	local eqActive = getEquippedActiveGadget()
	local eqPassive = getEquippedPassiveGadget()
	local showGadgets = (activeUpgradeFilter == "ALL" or activeUpgradeFilter == "VEHICLE")

	for _, g in ipairs(GADGET_ITEMS) do
		local ui = Rows.gadgetRows[g.id]
		if not ui then
			continue
		end
		ui.card.Visible = showGadgets
		local owned = isGadgetUnlocked(g.id)
		local isEq = if g.slot == "Active" then (eqActive == g.id) else (eqPassive == g.id)
		local affordable = (not owned) and (cash >= g.price)

		if ui.panel.spine then
			ui.panel.spine.BackgroundColor3 = SEMANTIC.Emerald
			ui.panel.spine.BackgroundTransparency = if isEq then 0.0 else 1.0
		end

		if isEq then
			ui.btn.BackgroundColor3 = SEMANTIC.Emerald
			ui.btnLbl.TextColor3 = Color3.fromRGB(6, 19, 14)
			ui.btnLbl.Text = "EQUIPPED"
			ui.btnHighlight.refreshBase(Color3.fromRGB(52, 211, 153), 1.0, 0.0, Color3.fromRGB(24, 92, 68), 1.0, 0.0)
		elseif owned then
			ui.btn.BackgroundColor3 = SEMANTIC.Gold
			ui.btnLbl.TextColor3 = THEME.DarkInk
			ui.btnLbl.Text = "EQUIP"
			ui.btnHighlight.refreshBase(THEME.ExoticGoldBright, 1.0, 0.0, THEME.BorderMuted, 1.0, 0.0)
		elseif affordable then
			ui.btn.BackgroundColor3 = SEMANTIC.Gold
			ui.btnLbl.TextColor3 = THEME.DarkInk
			ui.btnLbl.Text = "BUY " .. formatCompactPrice(g.price)
			ui.btnHighlight.refreshBase(THEME.ExoticGoldBright, 1.0, 0.0, THEME.BorderMuted, 1.0, 0.0)
		else
			ui.btn.BackgroundColor3 = THEME.BtnMuted
			ui.btnLbl.TextColor3 = THEME.TextSecondary
			ui.btnLbl.Text = formatCompactPrice(g.price)
			ui.btnHighlight.refreshBase(THEME.WalletBorder, 1.0, 0.0, THEME.BorderMuted, 1.0, 0.0)
		end
	end
end

for idx, g in ipairs(GADGET_ITEMS) do
	local card = Instance.new("Frame")
	card.Name = "Gadget_" .. g.id
	card.LayoutOrder = 40 + idx
	card.Size = UDim2.new(1, 0, 0, 78)
	card.ZIndex = 6
	card.Parent = upgradesPage
	local gPanel = styleTacticalPanel(card, SEMANTIC.Gold, {
		cornerRadius = 8,
		transparency = 0.0,
		spine = true,
		corners = false,
		bgColor = THEME.Surface,
		borderColor = THEME.BorderMuted,
		borderThickness = 1.0,
	})

	local keyPill = Instance.new("TextLabel")
	keyPill.Size = UDim2.fromOffset(92, 18)
	keyPill.Position = UDim2.fromOffset(14, 11)
	keyPill.BackgroundColor3 = Color3.fromRGB(28, 36, 51)
	keyPill.BorderSizePixel = 0
	keyPill.Font = Enum.Font.GothamBlack
	keyPill.Text = g.keybind
	keyPill.TextSize = 11
	keyPill.TextColor3 = SEMANTIC.Gold
	keyPill.ZIndex = 7
	keyPill.Parent = card
	addCorner(keyPill, 4)
	addStroke(keyPill, THEME.WalletBorder, 1.0, 0.0)

	local title = Instance.new("TextLabel")
	title.Size = UDim2.fromOffset(338, 20)
	title.Position = UDim2.fromOffset(114, 10)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBlack
	title.Text = g.name
	title.TextSize = 15
	title.TextTruncate = Enum.TextTruncate.AtEnd
	title.TextColor3 = THEME.TextPrimary
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.ZIndex = 7
	title.Parent = card

	local sub = Instance.new("TextLabel")
	sub.Size = UDim2.fromOffset(446, 18)
	sub.Position = UDim2.fromOffset(14, 43)
	sub.BackgroundTransparency = 1
	sub.Font = Enum.Font.GothamMedium
	sub.Text = stripRolePrefix(g.subtitle)
	sub.TextSize = 12
	sub.TextTruncate = Enum.TextTruncate.AtEnd
	sub.TextColor3 = THEME.TextSecondary
	sub.TextXAlignment = Enum.TextXAlignment.Left
	sub.ZIndex = 7
	sub.Parent = card

	local btn = Instance.new("TextButton")
	btn.Size = UDim2.fromOffset(146, 48)
	btn.Position = UDim2.new(1, -12, 0.5, 0)
	btn.AnchorPoint = Vector2.new(1, 0.5)
	btn.BackgroundColor3 = THEME.BtnMuted
	btn.AutoButtonColor = true
	btn.Text = ""
	btn.ZIndex = 8
	btn.Parent = card
	addCorner(btn, 7)
	local btnStroke = addStroke(btn, THEME.WalletBorder, 1.0, 0.0)
	local btnHighlight = wireInteractiveHighlight(btn, btnStroke, THEME.TextPrimary, nil, gPanel.stroke)

	local btnLbl = Instance.new("TextLabel")
	btnLbl.Size = UDim2.new(1, -12, 1, 0)
	btnLbl.Position = UDim2.fromOffset(6, 0)
	btnLbl.BackgroundTransparency = 1
	btnLbl.Font = Enum.Font.GothamBlack
	btnLbl.TextSize = 14
	btnLbl.TextScaled = true
	btnLbl.TextColor3 = THEME.TextPrimary
	btnLbl.ZIndex = 9
	btnLbl.Parent = btn
	do
		local gl = Instance.new("UITextSizeConstraint")
		gl.MinTextSize = 11
		gl.MaxTextSize = 15
		gl.Parent = btnLbl
	end

	Rows.gadgetRows[g.id] = {
		card = card,
		panel = gPanel,
		btn = btn,
		btnStroke = btnStroke,
		btnHighlight = btnHighlight,
		btnLbl = btnLbl,
	}

	btn.Activated:Connect(function()
		local owned = isGadgetUnlocked(g.id)
		local cash = getPlayerCash()
		if not owned and cash < g.price then
			setToast(string.format("INSUFFICIENT FUNDS: NEED $%s MORE", formatNumber(math.max(1, g.price - cash))), SEMANTIC.Crimson)
			refreshGadgetsTab()
			return
		end
		local ok, res = callRemote({ "PurchaseOrEquipGadget" }, g.id)
		if not ok then
			callRemote({ "GarageAction" }, "PurchaseOrEquipGadget", g.id)
		elseif type(res) == "table" and type(res.Message) == "string" and res.Message ~= "" then
			setToast(res.Message, SEMANTIC.Emerald)
		end
		refreshAllTabs()
	end)
end

--------------------------------------------------------------------------------
-- 14. CUSTOMIZE SUB-TAB (Large-Text 16 Paints, 4 3D Roof Kits, 6 Rims, 6 Underglows)
--------------------------------------------------------------------------------
do
	local custPad = Instance.new("UIPadding")
	custPad.PaddingTop = UDim.new(0, 8)
	custPad.PaddingBottom = UDim.new(0, 14)
	custPad.PaddingLeft = UDim.new(0, 8)
	custPad.PaddingRight = UDim.new(0, 14)
	custPad.Parent = customizePage

	local custLayout = Instance.new("UIListLayout")
	custLayout.Padding = UDim.new(0, 10)
	custLayout.SortOrder = Enum.SortOrder.LayoutOrder
	custLayout.Parent = customizePage
end

local refreshCustomizeTab: () -> ()
do
local function createCustomizeSectionCard(
	order: number,
	titleText: string,
	itemCount: number,
	cols: number,
	cellW: number,
	cellH: number
): (Frame, TextLabel, Frame, number)
	local rows = math.max(1, math.ceil(itemCount / cols))
	local gapX = 8
	local gapY = 8
	local gridH = rows * cellH + (rows - 1) * gapY
	local totalCardH = 40 + gridH + 14

	local section = Instance.new("Frame")
	section.Name = "Section_" .. tostring(order)
	section.LayoutOrder = order
	section.Size = UDim2.new(1, 0, 0, totalCardH)
	section.ClipsDescendants = true
	section.ZIndex = 6
	section.Parent = customizePage
	styleTacticalPanel(section, SEMANTIC.Cyan, {
		cornerRadius = 10,
		transparency = 0.09,
		spine = true,
		corners = false,
	})

	local hdrLbl = Instance.new("TextLabel")
	hdrLbl.Size = UDim2.new(1, -24, 0, 26)
	hdrLbl.Position = UDim2.fromOffset(16, 7)
	hdrLbl.BackgroundTransparency = 1
	hdrLbl.Font = Enum.Font.GothamBlack
	hdrLbl.Text = titleText
	hdrLbl.TextSize = 16
	hdrLbl.TextColor3 = THEME.TacticalCyan
	hdrLbl.TextXAlignment = Enum.TextXAlignment.Left
	hdrLbl.ZIndex = 7
	hdrLbl.Parent = section

	local gridHolder = Instance.new("Frame")
	gridHolder.Size = UDim2.new(1, -24, 0, gridH)
	gridHolder.Position = UDim2.fromOffset(12, 40)
	gridHolder.BackgroundTransparency = 1
	gridHolder.ZIndex = 7
	gridHolder.Parent = section

	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(cellW, cellH)
	grid.CellPadding = UDim2.fromOffset(gapX, gapY)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = gridHolder

	return section, hdrLbl, gridHolder, totalCardH
end

local function handleCustomSelection(category: string, value: any, displayName: string, price: number, isUnlocked: boolean)
	if category == "Paint" then
		previewPaintIdx = value
	elseif category == "Finish" then
		previewFinishId = value
	elseif category == "Rim" then
		previewRimIdx = value
	elseif category == "Underglow" then
		previewGlowIdx = value
	end

	turntableYaw = (turntableYaw + 18) % 360
	previewTiltPopTimer = 0.24
	if activePreviewModel and activePreviewModel.Parent == vpWorld then
		applyCustomizationToPreviewModel(activePreviewModel)
	end

	if isUnlocked or price <= 0 then
		pendingCustomPurchase = nil
		lastSelectedCustomItem = {
			Category = category,
			Value = value,
			Name = displayName,
			Price = price,
			IsUnlocked = true,
			IsEquipped = true,
		}
		callRemote({ "CustomizeVehicle" }, category, value)
		setToast(string.format("APPLIED %s TO YOUR CAR!", displayName), SEMANTIC.Emerald)
	else
		local cash = getPlayerCash()
		if cash >= price then
			pendingCustomPurchase = nil
			lastSelectedCustomItem = {
				Category = category,
				Value = value,
				Name = displayName,
				Price = price,
				IsUnlocked = true,
				IsEquipped = true,
			}
			callRemote({ "CustomizeVehicle" }, category, value)
			setToast(string.format("BOUGHT & APPLIED %s!", displayName), SEMANTIC.Emerald)
		else
			pendingCustomPurchase = { Category = category, Value = value, Name = displayName, Price = price }
			lastSelectedCustomItem = {
				Category = category,
				Value = value,
				Name = displayName,
				Price = price,
				IsUnlocked = false,
				IsEquipped = false,
			}
			setToast(string.format("NEED $%s MORE CASH FOR %s!", formatNumber(math.max(1, price - cash)), displayName), SEMANTIC.Crimson)
		end
	end

	refreshAllTabs()
end

do
	local _, _, paintGridHolder, _ = createCustomizeSectionCard(1, "CAR PAINT COLORS (16)", #PAINT_OPTIONS, 3, 198, 64)
	for _, pOpt in ipairs(PAINT_OPTIONS) do
		local cell = Instance.new("TextButton")
		cell.Name = "Paint_" .. tostring(pOpt.Index)
		cell.LayoutOrder = pOpt.Index
		cell.BackgroundColor3 = THEME.SurfaceRecessed
		cell.AutoButtonColor = false
		cell.Text = ""
		cell.ZIndex = 8
		cell.Parent = paintGridHolder
		addCorner(cell, 8)
		local cStroke = addStroke(cell, THEME.BorderHairline, 1.5, 0.22)
		local cHl = wireInteractiveHighlight(cell, cStroke, SEMANTIC.Gold, nil, nil)

		local swatch = Instance.new("Frame")
		swatch.Size = UDim2.fromOffset(22, 22)
		swatch.Position = UDim2.fromOffset(10, 9)
		swatch.BackgroundColor3 = pOpt.Color
		swatch.BorderSizePixel = 0
		swatch.Active = false
		swatch.ZIndex = 9
		swatch.Parent = cell
		addCorner(swatch, 11)
		addStroke(swatch, THEME.BorderHairline, 1.2, 0.25)

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Size = UDim2.new(1, -44, 0, 22)
		nameLbl.Position = UDim2.fromOffset(38, 9)
		nameLbl.BackgroundTransparency = 1
		nameLbl.Font = Enum.Font.GothamBold
		nameLbl.Text = pOpt.Name
		nameLbl.TextSize = 15
		nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
		nameLbl.TextColor3 = THEME.TextPrimary
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		nameLbl.ZIndex = 9
		nameLbl.Parent = cell

		local badge = Instance.new("TextLabel")
		badge.Size = UDim2.new(1, -20, 0, 18)
		badge.Position = UDim2.fromOffset(10, 38)
		badge.BackgroundTransparency = 1
		badge.Font = Enum.Font.GothamBlack
		badge.TextSize = 14
		badge.TextColor3 = THEME.TextSecondary
		badge.TextXAlignment = Enum.TextXAlignment.Right
		badge.ZIndex = 9
		badge.Parent = cell

		Rows.paintSwatches[pOpt.Index] = { cell = cell, stroke = cStroke, highlight = cHl, badge = badge }
		cell.Activated:Connect(function()
			handleCustomSelection("Paint", pOpt.Index, pOpt.Name, pOpt.Price, isPaintUnlocked(pOpt.Index))
		end)
	end

	local _, _, finishGridHolder, _ = createCustomizeSectionCard(2, "3D ROOF KITS (4)", #FINISH_OPTIONS, 2, 300, 68)
	for idx, fOpt in ipairs(FINISH_OPTIONS) do
		local btn = Instance.new("TextButton")
		btn.LayoutOrder = idx
		btn.BackgroundColor3 = THEME.SurfaceRecessed
		btn.AutoButtonColor = false
		btn.Text = ""
		btn.ZIndex = 8
		btn.Parent = finishGridHolder
		addCorner(btn, 8)
		local fStroke = addStroke(btn, THEME.BorderHairline, 1.5, 0.22)
		local fHl = wireInteractiveHighlight(btn, fStroke, SEMANTIC.Gold, nil, nil)

		local t = Instance.new("TextLabel")
		t.Size = UDim2.new(1, -20, 0, 22)
		t.Position = UDim2.fromOffset(12, 8)
		t.BackgroundTransparency = 1
		t.Font = Enum.Font.GothamBlack
		t.Text = fOpt.Name
		t.TextSize = 16
		t.TextColor3 = THEME.TextPrimary
		t.TextXAlignment = Enum.TextXAlignment.Left
		t.ZIndex = 9
		t.Parent = btn

		local desc = Instance.new("TextLabel")
		desc.Size = UDim2.fromOffset(186, 20)
		desc.Position = UDim2.fromOffset(12, 38)
		desc.BackgroundTransparency = 1
		desc.Font = Enum.Font.GothamMedium
		desc.Text = fOpt.Subtitle
		desc.TextSize = 14
		desc.TextTruncate = Enum.TextTruncate.AtEnd
		desc.TextColor3 = THEME.TextSecondary
		desc.TextXAlignment = Enum.TextXAlignment.Left
		desc.ZIndex = 9
		desc.Parent = btn

		local sub = Instance.new("TextLabel")
		sub.Size = UDim2.fromOffset(92, 20)
		sub.Position = UDim2.new(1, -104, 0, 38)
		sub.BackgroundTransparency = 1
		sub.Font = Enum.Font.GothamBlack
		sub.TextSize = 14
		sub.TextXAlignment = Enum.TextXAlignment.Right
		sub.ZIndex = 9
		sub.Parent = btn

		Rows.finishCards[fOpt.Id] = { btn = btn, stroke = fStroke, highlight = fHl, sub = sub }
		btn.Activated:Connect(function()
			handleCustomSelection("Finish", fOpt.Id, fOpt.Name, fOpt.Price, isFinishUnlocked(fOpt.Id))
		end)
	end

	local _, _, rimGridHolder, _ = createCustomizeSectionCard(3, "WHEEL RIMS (6)", #RIM_OPTIONS, 3, 198, 64)
	for _, rOpt in ipairs(RIM_OPTIONS) do
		local btn = Instance.new("TextButton")
		btn.LayoutOrder = rOpt.Index
		btn.BackgroundColor3 = THEME.SurfaceRecessed
		btn.AutoButtonColor = false
		btn.Text = ""
		btn.ZIndex = 8
		btn.Parent = rimGridHolder
		addCorner(btn, 8)
		local rStroke = addStroke(btn, THEME.BorderHairline, 1.5, 0.22)
		local rHl = wireInteractiveHighlight(btn, rStroke, SEMANTIC.Gold, nil, nil)

		local ring = Instance.new("Frame")
		ring.Size = UDim2.fromOffset(18, 18)
		ring.Position = UDim2.fromOffset(10, 10)
		ring.BackgroundColor3 = rOpt.Color
		ring.BorderSizePixel = 0
		ring.Active = false
		ring.ZIndex = 9
		ring.Parent = btn
		addCorner(ring, 9)

		local t = Instance.new("TextLabel")
		t.Size = UDim2.new(1, -38, 0, 22)
		t.Position = UDim2.fromOffset(34, 8)
		t.BackgroundTransparency = 1
		t.Font = Enum.Font.GothamBold
		t.Text = rOpt.Name
		t.TextSize = 15
		t.TextTruncate = Enum.TextTruncate.AtEnd
		t.TextColor3 = THEME.TextPrimary
		t.TextXAlignment = Enum.TextXAlignment.Left
		t.ZIndex = 9
		t.Parent = btn

		local sub = Instance.new("TextLabel")
		sub.Size = UDim2.new(1, -20, 0, 18)
		sub.Position = UDim2.fromOffset(10, 38)
		sub.BackgroundTransparency = 1
		sub.Font = Enum.Font.GothamBlack
		sub.TextSize = 14
		sub.TextXAlignment = Enum.TextXAlignment.Right
		sub.ZIndex = 9
		sub.Parent = btn

		Rows.rimCards[rOpt.Index] = { btn = btn, stroke = rStroke, highlight = rHl, sub = sub }
		btn.Activated:Connect(function()
			handleCustomSelection("Rim", rOpt.Index, rOpt.Name, rOpt.Price, isRimUnlocked(rOpt.Index))
		end)
	end

	local _, _, glowGridHolder, _ = createCustomizeSectionCard(4, "NEON UNDERGLOW (6)", #UNDERGLOW_OPTIONS, 3, 198, 64)
	for orderIdx, uOpt in ipairs(UNDERGLOW_OPTIONS) do
		local btn = Instance.new("TextButton")
		btn.LayoutOrder = orderIdx
		btn.BackgroundColor3 = THEME.SurfaceRecessed
		btn.AutoButtonColor = false
		btn.Text = ""
		btn.ZIndex = 8
		btn.Parent = glowGridHolder
		addCorner(btn, 8)
		local gStroke = addStroke(btn, THEME.BorderHairline, 1.5, 0.22)
		local gHl = wireInteractiveHighlight(btn, gStroke, SEMANTIC.Gold, nil, nil)

		local orb = Instance.new("Frame")
		orb.Size = UDim2.fromOffset(18, 18)
		orb.Position = UDim2.fromOffset(10, 10)
		orb.BackgroundColor3 = uOpt.Color
		orb.BorderSizePixel = 0
		orb.Active = false
		orb.ZIndex = 9
		orb.Parent = btn
		addCorner(orb, 9)

		local t = Instance.new("TextLabel")
		t.Size = UDim2.new(1, -38, 0, 22)
		t.Position = UDim2.fromOffset(34, 8)
		t.BackgroundTransparency = 1
		t.Font = Enum.Font.GothamBold
		t.Text = uOpt.Name
		t.TextSize = 15
		t.TextTruncate = Enum.TextTruncate.AtEnd
		t.TextColor3 = THEME.TextPrimary
		t.TextXAlignment = Enum.TextXAlignment.Left
		t.ZIndex = 9
		t.Parent = btn

		local sub = Instance.new("TextLabel")
		sub.Size = UDim2.new(1, -20, 0, 18)
		sub.Position = UDim2.fromOffset(10, 38)
		sub.BackgroundTransparency = 1
		sub.Font = Enum.Font.GothamBlack
		sub.TextSize = 14
		sub.TextXAlignment = Enum.TextXAlignment.Right
		sub.ZIndex = 9
		sub.Parent = btn

		Rows.glowCards[uOpt.Index] = { btn = btn, stroke = gStroke, highlight = gHl, sub = sub }
		btn.Activated:Connect(function()
			handleCustomSelection("Underglow", uOpt.Index, uOpt.Name, uOpt.Price, isGlowUnlocked(uOpt.Index))
		end)
	end
end

local function styleCustomOptionCell(
	btn: TextButton,
	hl: InteractiveHighlightHandle,
	statusLbl: TextLabel,
	isSelected: boolean,
	isEq: boolean,
	owned: boolean,
	price: number,
	cash: number
)
	btn.BackgroundColor3 = if isSelected then THEME.SurfaceHover else THEME.Surface
	local stCol = if isSelected then SEMANTIC.Gold elseif isEq then SEMANTIC.Emerald else THEME.BorderMuted
	local stThick = if isSelected then 2.0 elseif isEq then 1.5 else 1.0
	hl.refreshBase(stCol, stThick, 0.0)

	if isEq then
		statusLbl.Text = "EQUIPPED"
		statusLbl.TextColor3 = SEMANTIC.Emerald
	elseif owned or price <= 0 then
		statusLbl.Text = "OWNED"
		statusLbl.TextColor3 = THEME.TextOwned
	elseif cash >= price then
		statusLbl.Text = "$" .. formatNumber(price)
		statusLbl.TextColor3 = SEMANTIC.Gold
	else
		statusLbl.Text = "$" .. formatNumber(price)
		statusLbl.TextColor3 = THEME.TextSecondary
	end
end

refreshCustomizeTab = function()
	local cash = getPlayerCash()
	local eqPaint = getEquippedPaintIdx()
	local curPaint = previewPaintIdx or eqPaint
	for _, pOpt in ipairs(PAINT_OPTIONS) do
		local ui = Rows.paintSwatches[pOpt.Index]
		if ui then
			styleCustomOptionCell(ui.cell, ui.highlight, ui.badge, curPaint == pOpt.Index, eqPaint == pOpt.Index, isPaintUnlocked(pOpt.Index), pOpt.Price, cash)
		end
	end

	local eqFinish = getEquippedFinishId()
	local curFinish = previewFinishId or eqFinish
	for _, fOpt in ipairs(FINISH_OPTIONS) do
		local ui = Rows.finishCards[fOpt.Id]
		if ui then
			styleCustomOptionCell(ui.btn, ui.highlight, ui.sub, curFinish == fOpt.Id, eqFinish == fOpt.Id, isFinishUnlocked(fOpt.Id), fOpt.Price, cash)
		end
	end

	local eqRim = getEquippedRimIdx()
	local curRim = previewRimIdx or eqRim
	for _, rOpt in ipairs(RIM_OPTIONS) do
		local ui = Rows.rimCards[rOpt.Index]
		if ui then
			styleCustomOptionCell(ui.btn, ui.highlight, ui.sub, curRim == rOpt.Index, eqRim == rOpt.Index, isRimUnlocked(rOpt.Index), rOpt.Price, cash)
		end
	end

	local eqGlow = getEquippedGlowIdx()
	local curGlow = if previewGlowIdx ~= nil then previewGlowIdx else eqGlow
	for _, uOpt in ipairs(UNDERGLOW_OPTIONS) do
		local ui = Rows.glowCards[uOpt.Index]
		if ui then
			styleCustomOptionCell(ui.btn, ui.highlight, ui.sub, curGlow == uOpt.Index, eqGlow == uOpt.Index, isGlowUnlocked(uOpt.Index), uOpt.Price, cash)
		end
	end
end
end

--------------------------------------------------------------------------------
-- 15. VIP STORE TAB (15 Categorized 3D Items + Direct Client+Server Robux Checkout)
--------------------------------------------------------------------------------
local function triggerVipPurchase(vip: VipCardInfo)
	focusedVipItem = vip
	if isVipItemOwned(vip) then
		if vip.previewVehicleId and VEHICLE_BY_ID[vip.previewVehicleId] then
			triggerQuickUnlockOrEquipVehicle(VEHICLE_BY_ID[vip.previewVehicleId], true)
			return
		elseif vip.previewVestId and ARMOR_VEST_BY_ID[vip.previewVestId] then
			triggerPurchaseOrEquipArmorVest(ARMOR_VEST_BY_ID[vip.previewVestId], false)
			return
		elseif vip.previewWeaponId and WEAPON_BY_ID[vip.previewWeaponId] then
			triggerPurchaseOrEquipWeapon(WEAPON_BY_ID[vip.previewWeaponId], false)
			return
		end
	end
	triggerRobuxPurchase(vip.productKey, vip.isPass, vip.title, vip.priceRobux)
end

local function refreshVipTab()
	if Rows.refreshVipFilterChips then
		Rows.refreshVipFilterChips()
	end

	local visibleByHeader: { [string]: boolean } = {}
	for _, vip in ipairs(VIP_ITEMS) do
		local ui = Rows.vipRowUIs[vip.productKey]
		if not ui then
			continue
		end
		local visible = (activeVipFilter == "ALL") or (vip.categoryGroup == activeVipFilter)
		ui.row.Visible = visible
		if visible then
			visibleByHeader[vip.categoryHeader] = true
		end

		local owned = isVipItemOwned(vip)
		local isSelected = (focusedVipItem.productKey == vip.productKey)

		if owned then
			if vip.previewVehicleId then
				local isEq = (equippedVehicleId == vip.previewVehicleId)
				styleSelfExplanatoryCard(ui, if isEq then "Equipped" else "Unlocked", if isEq then "EQUIPPED" else "OWNED", if isEq then "SPAWN" else "DRIVE", vip.subtitle, THEME.TextSecondary, isSelected, false)
			elseif vip.previewVestId then
				local isEq = (equippedVestId == vip.previewVestId)
				styleSelfExplanatoryCard(ui, if isEq then "Equipped" else "Unlocked", if isEq then "EQUIPPED" else "OWNED", if isEq then "EQUIPPED" else "EQUIP", vip.subtitle, THEME.TextSecondary, isSelected, false)
			elseif vip.previewWeaponId then
				local isEq = (equippedWeaponId == vip.previewWeaponId)
				styleSelfExplanatoryCard(ui, if isEq then "Equipped" else "Unlocked", if isEq then "EQUIPPED" else "OWNED", if isEq then "EQUIPPED" else "USE", vip.subtitle, THEME.TextSecondary, isSelected, false)
			else
				styleSelfExplanatoryCard(ui, "Equipped", "ACTIVE", "ACTIVE", vip.subtitle, THEME.TextSecondary, isSelected, false)
			end
		else
			local hdrTag = if vip.previewVehicleId
				then "VIP VEHICLE"
				elseif vip.previewVestId then "VIP ARMOR"
				elseif vip.previewWeaponId then "VIP WEAPON"
				elseif vip.isPass then "GAME PASS"
				else "SUPPLY VAULT"
			styleSelfExplanatoryCard(ui, "Robux", hdrTag, string.format("R$ %d", vip.priceRobux), vip.subtitle, THEME.TextSecondary, isSelected, false)
		end
	end

	for hdrName, hdrFrame in pairs(Rows.vipSectionHeaders) do
		hdrFrame.Visible = (visibleByHeader[hdrName] == true)
	end
end

do
	Rows.refreshVipFilterChips = buildFilterChipsBar(
		FilterBars.vip,
		{
			{ id = "ALL", label = "ALL" },
			{ id = "EXOTIC_CARS", label = "VEHICLES" },
			{ id = "MYTHIC_GEAR", label = "WEAPONS & RIG" },
			{ id = "PASSES_VAULTS", label = "PASSES & VAULTS" },
		},
		function()
			return activeVipFilter
		end,
		function(nextFilter: string)
			activeVipFilter = nextFilter :: VipFilterId
			vipPage.CanvasPosition = Vector2.new(0, 0)
			if activeVipFilter ~= "ALL" and focusedVipItem.categoryGroup ~= activeVipFilter then
				for _, vip in ipairs(VIP_ITEMS) do
					if vip.categoryGroup == activeVipFilter then
						focusedVipItem = vip
						break
					end
				end
			end
			refreshAllTabs()
		end
	)

	local vipPad = Instance.new("UIPadding")
	vipPad.PaddingTop = UDim.new(0, 8)
	vipPad.PaddingBottom = UDim.new(0, 14)
	vipPad.PaddingLeft = UDim.new(0, 8)
	vipPad.PaddingRight = UDim.new(0, 12)
	vipPad.Parent = vipPage

	local vipList = Instance.new("UIListLayout")
	vipList.Padding = UDim.new(0, 6)
	vipList.SortOrder = Enum.SortOrder.LayoutOrder
	vipList.Parent = vipPage

	local seenHeaders: { [string]: boolean } = {}
	local layoutCounter = 0

	for _, vip in ipairs(VIP_ITEMS) do
		if not seenHeaders[vip.categoryHeader] then
			seenHeaders[vip.categoryHeader] = true
			layoutCounter += 1
			local cleanHeader = if vip.categoryGroup == "EXOTIC_CARS"
				then "EXOTIC COMBAT VEHICLES (6)"
				elseif vip.categoryGroup == "MYTHIC_GEAR" then "APEX ARMOR & MYTHIC WEAPONS (4)"
				elseif vip.isPass then "PERMANENT COMMANDER PASSES"
				else "INSTANT SUPPLY VAULTS"
			local rightHint = if vip.isPass then "PERMANENT" else "INSTANT GRANT"
			local hdr = createSectionHeader(vipPage, layoutCounter, cleanHeader, rightHint)
			Rows.vipSectionHeaders[vip.categoryHeader] = hdr
		end

		layoutCounter += 1
		local ui = createSelfExplanatoryItemCard(
			vipPage,
			"VipCard_" .. vip.productKey,
			layoutCounter,
			vip.title,
			vip.subtitle,
			SEMANTIC.Gold,
			"VipBuyBtn",
			function()
				if focusedVipItem.productKey ~= vip.productKey then
					focusedVipItem = vip
					refreshShowroomPanel()
				end
			end
		)
		Rows.vipRowUIs[vip.productKey] = ui

		ui.row.Activated:Connect(function()
			focusedVipItem = vip
			refreshAllTabs()
		end)

		ui.pillBtn.Activated:Connect(function()
			triggerVipPurchase(vip)
		end)
	end
end

--------------------------------------------------------------------------------
-- 16. Primary Showroom 58px CTA Button Handler
--------------------------------------------------------------------------------
actionBtn.Activated:Connect(function()
	local cash = getPlayerCash()

	if activeTab == "Weapons" then
		triggerPurchaseOrEquipWeapon(focusedWeapon, focusedWeapon.robuxPassKey ~= nil and focusedWeapon.cost <= 0)
		return
	end

	if activeTab == "Vests" then
		triggerPurchaseOrEquipArmorVest(focusedVest, focusedVest.gamePassKey ~= nil and focusedVest.cost <= 0)
		return
	end

	if activeTab == "VIP" then
		triggerVipPurchase(focusedVipItem)
		return
	end

	if activeTab == "Customize" then
		local targetPurchase = pendingCustomPurchase
		if not targetPurchase and lastSelectedCustomItem and not lastSelectedCustomItem.IsUnlocked and lastSelectedCustomItem.Price > 0 then
			targetPurchase = {
				Category = lastSelectedCustomItem.Category,
				Value = lastSelectedCustomItem.Value,
				Name = lastSelectedCustomItem.Name,
				Price = lastSelectedCustomItem.Price,
			}
		end
		if targetPurchase then
			if cash < targetPurchase.Price then
				setToast(string.format("NEED $%s MORE CASH FOR %s!", formatNumber(math.max(1, targetPurchase.Price - cash)), targetPurchase.Name), SEMANTIC.Crimson)
				return
			end
			pendingCustomPurchase = nil
			lastSelectedCustomItem = {
				Category = targetPurchase.Category,
				Value = targetPurchase.Value,
				Name = targetPurchase.Name,
				Price = targetPurchase.Price,
				IsUnlocked = true,
				IsEquipped = true,
			}
			turntableYaw = (turntableYaw + 18) % 360
			previewTiltPopTimer = 0.24
			callRemote({ "CustomizeVehicle" }, targetPurchase.Category, targetPurchase.Value)
			setToast(string.format("BOUGHT & APPLIED %s!", targetPurchase.Name), SEMANTIC.Emerald)
			refreshAllTabs()
			return
		end
		if lastSelectedCustomItem and (lastSelectedCustomItem.IsUnlocked or lastSelectedCustomItem.Price <= 0) and not lastSelectedCustomItem.IsEquipped then
			lastSelectedCustomItem.IsUnlocked = true
			lastSelectedCustomItem.IsEquipped = true
			turntableYaw = (turntableYaw + 18) % 360
			previewTiltPopTimer = 0.24
			callRemote({ "CustomizeVehicle" }, lastSelectedCustomItem.Category, lastSelectedCustomItem.Value)
			setToast(string.format("APPLIED %s!", lastSelectedCustomItem.Name), SEMANTIC.Emerald)
			refreshAllTabs()
		end
		return
	end

	if activeTab == "Upgrades" then
		local focTrack = UPGRADE_TRACK_BY_ID[previewTrackHighlight or "WeaponOverclock"] or UPGRADE_TRACKS[1]
		triggerPurchaseUpgradeTrack(focTrack)
		return
	end

	triggerQuickUnlockOrEquipVehicle(focusedVehicle, true)
end)

Rows.ensureMiniThumbnailsBuilt = ensureMiniThumbnailsBuilt
Rows.applyWeaponAndVestPayload = applyWeaponAndVestPayload
Rows.computeBestAffordableWeaponId = computeBestAffordableWeaponId
Rows.computeBestAffordableVehicleId = computeBestAffordableVehicleId

local hasInitializedAllShopTabsOnce = false

refreshAllTabs = function()
	if not hasInitializedAllShopTabsOnce then
		hasInitializedAllShopTabsOnce = true
		refreshWeaponsTab()
		refreshVestsTab()
		refreshUpgradesTab()
		refreshGadgetsTab()
		refreshVehiclesTab()
		refreshCustomizeTab()
		refreshVipTab()
		refreshShowroomPanel()
		refreshTabNotificationDots()
		return
	end

	-- Instant 0ms Active-Tab-Only Refresh: never mutate 6 hidden scrolling pages on tab switches or purchases!
	if activeTab == "Weapons" then
		refreshWeaponsTab()
	elseif activeTab == "Vests" then
		refreshVestsTab()
	elseif activeTab == "Upgrades" then
		refreshUpgradesTab()
		refreshGadgetsTab()
	elseif activeTab == "Vehicles" then
		refreshVehiclesTab()
	elseif activeTab == "Customize" then
		refreshCustomizeTab()
	elseif activeTab == "VIP" then
		refreshVipTab()
	end
	refreshShowroomPanel()
	refreshTabNotificationDots()
end
end

--------------------------------------------------------------------------------
-- 17. 5-Tab Console L1/R1 Cycling, Seamless Lobby Booth Routing & Modal Lifecycle
--------------------------------------------------------------------------------
do
	-- Exact 5-Tab Console Cycle: WEAPONS -> CARS -> ARMOR -> UPGRADES -> VIP
	local CONSOLE_5_TABS: { TabId } = { "Weapons", "Vehicles", "Vests", "Upgrades", "VIP" }
	local REQUESTED_TAB_ATTRS = {
		"OpenGarageTab",
		"ShopRequestedTab",
		"ModalTarget",
		"RequestedShopTab",
		"SpeedShopTab",
		"GarageInitialTab",
	}

	local function clearUnpurchasedPreviews()
		previewPaintIdx = nil
		previewFinishId = nil
		previewRimIdx = nil
		previewGlowIdx = nil
		pendingCustomPurchase = nil
		lastSelectedCustomItem = nil
		previewTiltPopTimer = 0.0
	end

	local function styleTab(tabId: TabId, isActive: boolean)
		local ref = tabRefs[tabId]
		if not ref then
			return
		end
		ref.btn.BackgroundColor3 = if isActive then THEME.TabActive else THEME.TabIdle
		ref.btn.TextColor3 = if isActive then Color3.fromRGB(255, 255, 255) else THEME.TextSecondary
		ref.line.Visible = isActive
		ref.line.BackgroundColor3 = SEMANTIC.Gold
		local iconCol = if isActive then Color3.fromRGB(255, 255, 255) else THEME.TextSecondary
		for _, piece in ipairs(ref.iconParts) do
			piece.BackgroundColor3 = iconCol
		end
		ref.highlight.refreshBase(
			if isActive then Color3.fromRGB(56, 70, 94) else THEME.BorderMuted,
			1.0,
			0.0
		)
	end

	local function focusBestConsoleButtonForActiveTab()
		if not modal.Visible then
			return
		end
		local devProfile = tostring(player:GetAttribute("ActiveDeviceProfile") or "")
		local isGamepad = (devProfile == "Console") or (UserInputService.PreferredInput == Enum.PreferredInput.Gamepad)
		if not isGamepad then
			return
		end

		local candidate: GuiObject? = nil
		if activeTab == "Weapons" then
			local ui = Rows.weaponRowUIs[focusedWeapon.id]
			if ui and ui.row.Visible then
				candidate = ui.pillBtn
			end
		elseif activeTab == "Vehicles" then
			local ui = Rows.vehicleRowUIs[focusedVehicle.id]
			if ui and ui.row.Visible then
				candidate = ui.pillBtn
			end
		elseif activeTab == "Vests" then
			local ui = Rows.vestRowUIs[focusedVest.id]
			if ui and ui.row.Visible then
				candidate = ui.pillBtn
			end
		elseif activeTab == "Upgrades" then
			local trkId = previewTrackHighlight or computeRecommendedUpgradeTrackId() or "WeaponOverclock"
			local ui = Rows.upgradeRows[trkId]
			if ui and ui.card.Visible then
				candidate = ui.buyBtn
			end
		elseif activeTab == "VIP" then
			local ui = Rows.vipRowUIs[focusedVipItem.productKey]
			if ui and ui.row.Visible then
				candidate = ui.pillBtn
			end
		end

		GuiService.SelectedObject = candidate or actionBtn
	end

	local gamepadServiceRef = game:GetService("GamepadService")

	local function normalizeBoothScopeTab(tab: TabId): TabId
		return if tab == "Customize" then "Vehicles" else tab
	end

	local function clampTabToBoothScope(tab: TabId): TabId
		local scope = lockedBoothScope
		if scope == nil then
			return tab
		end
		if scope == "Vehicles" then
			return if tab == "Vehicles" or tab == "Customize" then tab else "Vehicles"
		end
		return scope
	end

	local function applyVisibleTabLayout(rawTab: TabId)
		local tab = clampTabToBoothScope(rawTab)
		activeTab = tab
		FilterBars.weapons.Visible = (tab == "Weapons")
		weaponsPage.Visible = (tab == "Weapons")
		FilterBars.vests.Visible = (tab == "Vests")
		vestsPage.Visible = (tab == "Vests")
		FilterBars.upgrades.Visible = (tab == "Upgrades")
		upgradesPage.Visible = (tab == "Upgrades")
		FilterBars.vehicles.Visible = (tab == "Vehicles")
		vehiclesPage.Visible = (tab == "Vehicles")
		FilterBars.customize.Visible = (tab == "Customize")
		customizePage.Visible = (tab == "Customize")
		FilterBars.vip.Visible = (tab == "VIP")
		vipPage.Visible = (tab == "VIP")

		local highlightTopTab: TabId = if tab == "Customize" then "Vehicles" else tab
		for _, id in ipairs(CONSOLE_5_TABS) do
			styleTab(id, id == highlightTopTab)
		end
		if tab == "Upgrades" then
			previewTrackHighlight = previewTrackHighlight or computeRecommendedUpgradeTrackId() or "WeaponOverclock"
		end
		if BoothScopeUI.refreshChrome then
			BoothScopeUI.refreshChrome()
		end
	end

	local function switchTab(tab: TabId)
		local allowedTab = clampTabToBoothScope(tab)
		if lockedBoothScope ~= nil and allowedTab ~= tab then
			return
		end
		clearUnpurchasedPreviews()
		lastExplicitToastAt = -10.0
		applyVisibleTabLayout(allowedTab)
		if Rows.ensureMiniThumbnailsBuilt then
			Rows.ensureMiniThumbnailsBuilt()
		end
		refreshAllTabs()
		task.defer(focusBestConsoleButtonForActiveTab)
	end
	switchTabRef = switchTab

	local function cycleMain5Tab(delta: number)
		if lockedBoothScope ~= nil then
			-- Dedicated Booth Kiosk Mode: disable cross-category L1/R1 switching
			-- (Exception: inside Vehicle Showroom Booth, allow toggling ONLY between Vehicles and Customize!)
			if lockedBoothScope == "Vehicles" then
				switchTab(if activeTab == "Customize" then "Vehicles" else "Customize")
			end
			return
		end
		local effectiveCur: TabId = if activeTab == "Customize" then "Vehicles" else activeTab
		local curIdx = table.find(CONSOLE_5_TABS, effectiveCur) or 1
		local nextIdx = ((curIdx - 1 + delta) % #CONSOLE_5_TABS) + 1
		switchTab(CONSOLE_5_TABS[nextIdx])
	end

	bumperL1Btn.Activated:Connect(function()
		cycleMain5Tab(-1)
	end)
	bumperR1Btn.Activated:Connect(function()
		cycleMain5Tab(1)
	end)

	local isSyncingModalAttr = false
	local isConsumingOpenTabAttr = false
	local isClosingGarageModal = false
	local wasOnGaragePadWhileOpen = false
	local openedParkedOrigin: Vector3? = nil

	local function consumeRequestedShopTabWithScope(): (TabId?, boolean)
		if isConsumingOpenTabAttr then
			return nil, false
		end
		isConsumingOpenTabAttr = true
		local resolved: TabId? = nil
		local sawBoothTarget = false
		for _, attrName in ipairs(REQUESTED_TAB_ATTRS) do
			local val = player:GetAttribute(attrName)
			if type(val) == "string" and val ~= "" then
				local parsedTab, parsedIsBooth = parseRequestedShopTarget(val)
				if parsedTab and not resolved then
					resolved = parsedTab
				end
				if parsedIsBooth then
					sawBoothTarget = true
				end
				player:SetAttribute(attrName, "")
			end
		end
		isConsumingOpenTabAttr = false
		return resolved, sawBoothTarget
	end

	local function consumeRequestedShopTab(): TabId?
		local tab, _ = consumeRequestedShopTabWithScope()
		return tab
	end

	local function isPlayerSeatedInVehicle(): boolean
		local char = player.Character
		if not char then
			return false
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		return hum ~= nil and hum.SeatPart ~= nil
	end

	local function getDefaultOpenTab(): TabId
		return if isPlayerSeatedInVehicle() then "Vehicles" else "Weapons"
	end

	local function getPlayerOrVehicleWorldPos(): Vector3?
		local char = player.Character
		if not char then
			return nil
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and hum.SeatPart then
			return hum.SeatPart.Position
		end
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			return hrp.Position
		end
		return nil
	end

	local function closeGarageModal()
		if isClosingGarageModal then
			return
		end
		local curModalCheck = tostring(player:GetAttribute("ActiveModal") or "")
		local ownsActiveModal = (curModalCheck == "Garage" or curModalCheck == "Weapons" or curModalCheck == "Armory" or curModalCheck == "SpeedShop")
		if not backdrop.Visible and not modal.Visible and player:GetAttribute("WODModalOpen_Garage") ~= true and not ownsActiveModal then
			if lockedBoothScope ~= nil or tostring(player:GetAttribute("LobbyBoothScope") or "") ~= "" then
				lockedBoothScope = nil
				player:SetAttribute("LobbyBoothScope", "")
				if BoothScopeUI.refreshChrome then
					BoothScopeUI.refreshChrome()
				end
			end
			return
		end
		isClosingGarageModal = true
		isDraggingViewport = false
		wasOnGaragePadWhileOpen = false
		openedParkedOrigin = nil
		lockedBoothScope = nil
		clearUnpurchasedPreviews()
		RobuxState.dismissPendingNotice()

		backdrop.Visible = false
		modal.Visible = false
		outsideCloseCatcher.Visible = false
		outsideCloseCatcher.Modal = false
		if BoothScopeUI.refreshChrome then
			BoothScopeUI.refreshChrome()
		end

		player:SetAttribute("LobbyBoothScope", "")
		player:SetAttribute("WODModalOpen_Garage", false)
		player:SetAttribute("WODModalOpen_Weapons", false)
		player:SetAttribute("WODModalOpen_Armory", false)
		player:SetAttribute("SpeedShopOpen", false)
		player:SetAttribute("LastModalClosedAt", os.clock())

		local prevSync = isSyncingModalAttr
		isSyncingModalAttr = true
		local curModal = tostring(player:GetAttribute("ActiveModal") or "")
		if curModal == "Garage" or curModal == "Weapons" or curModal == "Armory" or curModal == "SpeedShop" then
			player:SetAttribute("ActiveModal", "")
		end
		isSyncingModalAttr = prevSync

		if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(gui) then
			GuiService.SelectedObject = nil
		end

		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		if remotes then
			local ga = remotes:FindFirstChild("GarageAction")
			if ga and ga:IsA("RemoteEvent") then
				ga:FireServer("CloseSpeedShop")
			end
		end
		isClosingGarageModal = false
	end
	closeGarageModalRef = closeGarageModal

	-- Immediately force-close shop modal when squad deploys out of Command Lobby (`InCommandLobby`: true -> false)
	local lastInCommandLobby = (player:GetAttribute("InCommandLobby") == true)
	player:GetAttributeChangedSignal("InCommandLobby"):Connect(function()
		local nowInCommandLobby = (player:GetAttribute("InCommandLobby") == true)
		if not nowInCommandLobby then
			lockedBoothScope = nil
			player:SetAttribute("LobbyBoothScope", "")
		end
		if (lastInCommandLobby and not nowInCommandLobby) or (not nowInCommandLobby and (modal.Visible or backdrop.Visible)) then
			closeGarageModal()
		end
		lastInCommandLobby = nowInCommandLobby
	end)

	-- Sync clean close if CrossPlatformController sets `SpeedShopModal.Visible = false`
	modal:GetPropertyChangedSignal("Visible"):Connect(function()
		if not modal.Visible and backdrop.Visible and not isClosingGarageModal then
			closeGarageModal()
		end
	end)

	local function resolveOpenShopTarget(explicitRaw: any): (TabId, TabId?)
		local explicitTab, explicitIsBooth = parseRequestedShopTarget(explicitRaw)
		local attrTab, attrIsBooth = consumeRequestedShopTabWithScope()
		local rawLobbyScope = tostring(player:GetAttribute("LobbyBoothScope") or "")
		local lobbyScopeTab, _ = parseRequestedShopTarget(rawLobbyScope)
		local inCmdLobby = (player:GetAttribute("InCommandLobby") == true)

		local targetTab: TabId = explicitTab or attrTab or (if inCmdLobby then lobbyScopeTab else nil) or getDefaultOpenTab()
		local shouldLockBooth = false
		if explicitIsBooth or attrIsBooth then
			shouldLockBooth = true
		elseif not inCmdLobby and explicitTab ~= nil and not explicitIsBooth then
			shouldLockBooth = false
		elseif lobbyScopeTab ~= nil then
			shouldLockBooth = true
		elseif inCmdLobby and (explicitTab ~= nil or attrTab ~= nil) then
			shouldLockBooth = true
		end

		local nextScope: TabId? = if shouldLockBooth then normalizeBoothScopeTab(targetTab) else nil
		return targetTab, nextScope
	end

	local function setShopOpen(open: boolean, explicitRawOrTab: any)
		if not open then
			closeGarageModal()
			return
		end

		local wasAlreadyOpen = modal.Visible
		local prevActiveTab = activeTab
		local targetTab, nextBoothScope = resolveOpenShopTarget(explicitRawOrTab)
		local stayingOnSameTab = wasAlreadyOpen
			and (prevActiveTab == targetTab or (targetTab == "Vehicles" and prevActiveTab == "Customize"))

		if stayingOnSameTab and lockedBoothScope ~= nil and nextBoothScope == nil then
			nextBoothScope = lockedBoothScope
		end

		lockedBoothScope = nextBoothScope
		if nextBoothScope ~= nil then
			local canonicalBoothStr = "Booth_" .. nextBoothScope
			if tostring(player:GetAttribute("LobbyBoothScope") or "") ~= canonicalBoothStr then
				player:SetAttribute("LobbyBoothScope", canonicalBoothStr)
			end
		elseif tostring(player:GetAttribute("LobbyBoothScope") or "") ~= "" then
			player:SetAttribute("LobbyBoothScope", "")
		end

		if stayingOnSameTab then
			if BoothScopeUI.refreshChrome then
				BoothScopeUI.refreshChrome()
			end
			refreshAllTabs()
			return
		end

		if not wasAlreadyOpen then
			-- Reset filters to ALL only on fresh modal open (closed -> open)
			activeWeaponFilter = "ALL"
			activeVehicleFilter = "ALL"
			activeVestFilter = "ALL"
			lastExplicitToastAt = -10.0
		end

		backdrop.Visible = true
		modal.Visible = true
		outsideCloseCatcher.Visible = true
		outsideCloseCatcher.Modal = true
		player:SetAttribute("WODModalOpen_Garage", gui.Enabled)
		player:SetAttribute("WODModalOpen_Weapons", gui.Enabled)
		player:SetAttribute("WODModalOpen_Armory", gui.Enabled)
		player:SetAttribute("SpeedShopOpen", true)

		wasOnGaragePadWhileOpen = (player:GetAttribute("OnGaragePad") == true) or (player:GetAttribute("NearSpeedShop") == true)
		local curSpeedMph = tonumber(player:GetAttribute("VehicleSpeedMPH") or player:GetAttribute("SpeedMPH")) or 0
		if not wasAlreadyOpen then
			openedParkedOrigin = if curSpeedMph < 14 then getPlayerOrVehicleWorldPos() else nil
		end

		if not isSyncingModalAttr then
			isSyncingModalAttr = true
			player:SetAttribute("ActiveModal", "Garage")
			isSyncingModalAttr = false
		end

		clearUnpurchasedPreviews()

		local rawEqWep = tostring(player:GetAttribute("EquippedWeapon") or equippedWeaponId)
		if WEAPON_BY_ID[rawEqWep] then
			equippedWeaponId = rawEqWep
			unlockedWeapons[rawEqWep] = true
		end
		local rawEqVest = tostring(player:GetAttribute("EquippedArmorVest") or equippedVestId)
		if ARMOR_VEST_BY_ID[rawEqVest] then
			equippedVestId = rawEqVest
			unlockedVests[rawEqVest] = true
		end
		equippedVehicleId = normalizeVehicleId(player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle"))

		applyVisibleTabLayout(targetTab)
		if Rows.ensureMiniThumbnailsBuilt then
			Rows.ensureMiniThumbnailsBuilt()
		end

		local cash = getPlayerCash()
		local cores = getPlayerCores()

		if not wasAlreadyOpen or prevActiveTab ~= activeTab then
			if activeTab == "Weapons" then
				weaponsPage.CanvasPosition = Vector2.new(0, 0)
				local bestWepId = if Rows.computeBestAffordableWeaponId then Rows.computeBestAffordableWeaponId(cash, cores) else nil
				focusedWeapon = (if bestWepId then WEAPON_BY_ID[bestWepId] else nil)
					or WEAPON_BY_ID[equippedWeaponId]
					or WEAPON_ITEMS[1]
			elseif activeTab == "Vests" then
				vestsPage.CanvasPosition = Vector2.new(0, 0)
				local recVestId = computeRecommendedArmorVestId()
				focusedVest = (if recVestId then ARMOR_VEST_BY_ID[recVestId] else nil)
					or ARMOR_VEST_BY_ID[equippedVestId]
					or ARMOR_VEST_ITEMS[1]
			elseif activeTab == "Vehicles" then
				vehiclesPage.CanvasPosition = Vector2.new(0, 0)
				local bestCarId = if Rows.computeBestAffordableVehicleId then Rows.computeBestAffordableVehicleId(cash, cores) else nil
				focusedVehicle = (if bestCarId then VEHICLE_BY_ID[bestCarId] else nil)
					or VEHICLE_BY_ID[equippedVehicleId]
					or VEHICLE_CLASSES[1]
			elseif activeTab == "Upgrades" then
				upgradesPage.CanvasPosition = Vector2.new(0, 0)
				previewTrackHighlight = computeRecommendedUpgradeTrackId() or previewTrackHighlight or "WeaponOverclock"
			elseif not wasAlreadyOpen then
				focusedWeapon = WEAPON_BY_ID[equippedWeaponId] or focusedWeapon
				focusedVest = ARMOR_VEST_BY_ID[equippedVestId] or focusedVest
				focusedVehicle = VEHICLE_BY_ID[equippedVehicleId] or focusedVehicle
			end
		end

		updateModalScale()
		refreshAllTabs()
		if not wasAlreadyOpen or prevActiveTab ~= activeTab or GuiService.SelectedObject == nil or not GuiService.SelectedObject:IsDescendantOf(gui) then
			task.defer(focusBestConsoleButtonForActiveTab)
		end
	end

	for _, reqAttrName in ipairs({ "OpenGarageTab", "ShopRequestedTab", "ModalTarget", "RequestedShopTab" }) do
		player:GetAttributeChangedSignal(reqAttrName):Connect(function()
			if isConsumingOpenTabAttr then
				return
			end
			local rawVal = player:GetAttribute(reqAttrName)
			if resolveRequestedTab(rawVal) ~= nil then
				setShopOpen(true, rawVal)
			end
		end)
	end

	player:GetAttributeChangedSignal("ActiveModal"):Connect(function()
		if isSyncingModalAttr then
			return
		end
		local current = tostring(player:GetAttribute("ActiveModal") or "")
		local isShopTarget = (current == "Garage" or current == "Weapons" or current == "Armory" or current == "SpeedShop")
		isSyncingModalAttr = true
		if isShopTarget and not modal.Visible then
			local fallbackTab: TabId? = if current == "Weapons" then "Weapons" else nil
			setShopOpen(true, fallbackTab)
		elseif not isShopTarget and modal.Visible then
			closeGarageModal()
		end
		isSyncingModalAttr = false
	end)

	for _, tabId in ipairs(CONSOLE_5_TABS) do
		local ref = tabRefs[tabId]
		if ref then
			ref.btn.Activated:Connect(function()
				switchTab(tabId)
			end)
		end
	end

	applyVisibleTabLayout("Weapons")

	closeBtn.Active = true
	closeBtn.Selectable = true
	closeBtn.Activated:Connect(closeGarageModal)

	GuiService.MenuOpened:Connect(function()
		if modal.Visible then
			closeGarageModal()
		end
	end)

	outsideCloseCatcher.InputBegan:Connect(function(inp: InputObject)
		if not modal.Visible or RobuxState.isNoticeOpen() then
			return
		end
		local okCursor, cursorActive = pcall(function()
			return gamepadServiceRef.GamepadCursorEnabled
		end)
		if okCursor and cursorActive == true then
			return
		end
		if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
			local p = inp.Position
			local mPos = modal.AbsolutePosition
			local mSize = modal.AbsoluteSize
			local insetY = 0
			pcall(function()
				insetY = GuiService:GetGuiInset().Y
			end)
			local insideX = p.X >= mPos.X and p.X <= (mPos.X + mSize.X)
			local insideYRaw = p.Y >= mPos.Y and p.Y <= (mPos.Y + mSize.Y)
			local insideYInset = (p.Y + insetY) >= mPos.Y and (p.Y + insetY) <= (mPos.Y + mSize.Y)
			if not (insideX and (insideYRaw or insideYInset)) then
				closeGarageModal()
			end
		end
	end)

	-- Keyboard [B] / [Esc], Console [ButtonB] close & [L1]/[R1] 5-tab cycle (leaves DualSense touchpad cursor free!)
	UserInputService.InputBegan:Connect(function(input: InputObject, _processed: boolean)
		if UserInputService:GetFocusedTextBox() ~= nil then
			return
		end
		if RobuxState.isNoticeOpen() and (input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB or input.KeyCode == Enum.KeyCode.Return) then
			RobuxState.dismissPendingNotice()
			return
		end
		if input.KeyCode == Enum.KeyCode.B then
			if modal.Visible then
				closeGarageModal()
			else
				setShopOpen(true, nil)
			end
		elseif modal.Visible and (input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB) then
			closeGarageModal()
		elseif modal.Visible and input.KeyCode == Enum.KeyCode.ButtonL1 then
			cycleMain5Tab(-1)
		elseif modal.Visible and input.KeyCode == Enum.KeyCode.ButtonR1 then
			cycleMain5Tab(1)
		end
	end)

	player:GetAttributeChangedSignal("ToggleShopUI"):Connect(function()
		if modal.Visible then
			closeGarageModal()
		else
			setShopOpen(true, nil)
		end
	end)

	player.AttributeChanged:Connect(function(attr: string)
		if attr == "EquippedVehicle" or attr == "SelectedVehicle" then
			equippedVehicleId = normalizeVehicleId(player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle"))
		elseif attr == "EquippedWeapon" then
			local eqW = tostring(player:GetAttribute("EquippedWeapon") or "")
			if WEAPON_BY_ID[eqW] then
				equippedWeaponId = eqW
				unlockedWeapons[eqW] = true
			end
		elseif attr == "EquippedArmorVest" then
			local eqV = tostring(player:GetAttribute("EquippedArmorVest") or "")
			if ARMOR_VEST_BY_ID[eqV] then
				equippedVestId = eqV
				unlockedVests[eqV] = true
			end
		elseif attr == "OnGaragePad" or attr == "NearSpeedShop" then
			if modal.Visible then
				local nowOnPad = (player:GetAttribute("OnGaragePad") == true) or (player:GetAttribute("NearSpeedShop") == true)
				if nowOnPad then
					wasOnGaragePadWhileOpen = true
				elseif wasOnGaragePadWhileOpen then
					closeGarageModal()
				end
			end
			return
		end
		if modal.Visible
			and attr ~= "ActiveModal"
			and attr ~= "LobbyBoothScope"
			and attr ~= "OpenGarageTab"
			and attr ~= "ShopRequestedTab"
			and attr ~= "ModalTarget"
			and attr ~= "RequestedShopTab"
			and attr ~= "SpeedShopTab"
			and attr ~= "GarageInitialTab"
			and attr ~= "WODModalOpen_Garage"
			and attr ~= "WODModalOpen_Weapons"
			and attr ~= "WODModalOpen_Armory"
			and attr ~= "SpeedShopOpen"
			and attr ~= "NextUnlockVehicleId"
			and attr ~= "NextUnlockVehiclePrice"
		then
			refreshAllTabs()
		end
	end)

	RunService.RenderStepped:Connect(function(dt: number)
		if not modal.Visible then
			return
		end

		if wasOnGaragePadWhileOpen and player:GetAttribute("OnGaragePad") == false and player:GetAttribute("NearSpeedShop") == false then
			closeGarageModal()
			return
		end
		if openedParkedOrigin ~= nil then
			local curPos = getPlayerOrVehicleWorldPos()
			if curPos and (curPos - openedParkedOrigin).Magnitude > 38 then
				closeGarageModal()
				return
			end
		end

		if not activePreviewModel then
			return
		end
		if previewTiltPopTimer > 0 then
			previewTiltPopTimer = math.max(0, previewTiltPopTimer - dt)
		end
		if not isDraggingViewport then
			turntableYaw = (turntableYaw + dt * 20) % 360
		end
		local tiltLift = if previewTiltPopTimer > 0 then math.sin((previewTiltPopTimer / 0.24) * math.pi) * 0.95 else 0.0
		local rad = math.rad(turntableYaw)
		local camPos = Vector3.new(
			previewLookTarget.X + math.sin(rad) * previewCamDistance,
			previewCamHeight + tiltLift,
			previewLookTarget.Z - math.cos(rad) * previewCamDistance
		)
		vpCam.CFrame = CFrame.lookAt(camPos, previewLookTarget)
	end)

	local function isShopCloseSignal(arg: any): boolean
		if arg == false then
			return true
		end
		if type(arg) == "string" then
			local u = string.upper((string.gsub(arg, "%s+", "")))
			return u == "CLOSE" or u == "HIDE" or u == "EXIT" or u == "DEPLOY" or u == "CLOSED"
		end
		if type(arg) == "table" then
			if arg.Open == false or arg.Close == true then
				return true
			end
			local act = string.upper(tostring(arg.Action or arg.Mode or arg.Tab or arg.Command or ""))
			if act == "CLOSE" or act == "HIDE" or act == "DEPLOY" then
				return true
			end
		end
		return false
	end

	player:GetAttributeChangedSignal("StoryCutscenePlaying"):Connect(function()
		if player:GetAttribute("StoryCutscenePlaying") == true and modal.Visible then
			closeGarageModal()
		end
	end)

	Remotes:GetEvent("OpenSpeedShop").OnClientEvent:Connect(function(arg1: any, arg2: any)
		if isShopCloseSignal(arg1) or isShopCloseSignal(arg2) then
			closeGarageModal()
			return
		end
		if player:GetAttribute("StoryCutscenePlaying") == true then
			return
		end
		local rawTab: any = nil
		if type(arg1) == "string" then
			rawTab = arg1
		elseif type(arg1) == "table" then
			rawTab = arg1.Tab or arg1.ModalTarget or arg1.BoothTab or arg1.Category or arg1.ShopTab
		elseif type(arg2) == "string" then
			rawTab = arg2
		end
		setShopOpen(true, rawTab)
	end)

	task.spawn(function()
		local initialTab, initialIsBooth = consumeRequestedShopTabWithScope()
		if initialTab then
			local initArg = if initialIsBooth then ("Booth_" .. normalizeBoothScopeTab(initialTab)) else initialTab
			setShopOpen(true, initArg)
		end

		local remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
		if not remotes then
			return
		end

		local toggleRemote = remotes:FindFirstChild("SpeedShopToggle")
		if toggleRemote and toggleRemote:IsA("RemoteEvent") then
			toggleRemote.OnClientEvent:Connect(function(openState: any, maybeTab: any)
				if isShopCloseSignal(openState) or isShopCloseSignal(maybeTab) then
					closeGarageModal()
				elseif openState == true or (type(openState) == "string" and resolveRequestedTab(openState) ~= nil) then
					local rawReq = if type(maybeTab) == "string" and resolveRequestedTab(maybeTab) ~= nil
						then maybeTab
						elseif type(openState) == "string" and resolveRequestedTab(openState) ~= nil then openState
						else nil
					setShopOpen(true, rawReq)
				end
			end)
		end

		local notifRemote = remotes:FindFirstChild("GarageNotification")
		if notifRemote and notifRemote:IsA("RemoteEvent") then
			notifRemote.OnClientEvent:Connect(function(_action: any, ok: any, msg: any, snapshot: any)
				if type(snapshot) == "table" then
					if type(snapshot.UnlockedVehicles) == "table" then
						for k, v in pairs(snapshot.UnlockedVehicles) do
							if v == true then
								unlockedVehicles[normalizeVehicleId(k)] = true
							end
						end
					end
					if Rows.applyWeaponAndVestPayload then
						Rows.applyWeaponAndVestPayload(snapshot)
					end
				end
				if type(msg) == "string" and msg ~= "" and modal.Visible then
					if tostring(_action or "") ~= "CustomizeVehicle" or not ok then
						setToast(msg, if ok then SEMANTIC.Emerald else SEMANTIC.Crimson)
					end
				end
				if modal.Visible then
					refreshAllTabs()
				end
			end)
		end

		local monNotif = remotes:FindFirstChild("MonetizationNotification")
		if monNotif and monNotif:IsA("RemoteEvent") then
			monNotif.OnClientEvent:Connect(function(payload: any, maybeOk: any)
				if type(payload) == "table" then
					local pKey = tostring(payload.PassKey or payload.ProductKey or payload.Key or "")
					local status = tostring(payload.Status or "")
					local wasUnlocked = (payload.Success == true) and (status == "Unlocked" or status == "AlreadyOwned")
					local wasGranted = (payload.Success == true) and (status == "Granted")
					if pKey ~= "" and wasUnlocked then
						ownedVipPasses[pKey] = true
						if pKey == "ExoticCyberHover" then
							unlockedVehicles.CyberHover = true
							equippedVehicleId = "CyberHover"
						elseif pKey == "ExoticPhantomBuggy" then
							unlockedVehicles.PhantomBuggy = true
							equippedVehicleId = "PhantomBuggy"
						elseif pKey == "ExoticGoldenDozer" then
							unlockedVehicles.GoldenDozer = true
							equippedVehicleId = "GoldenDozer"
						elseif pKey == "NebulaHypercar" then
							unlockedVehicles.NebulaHypercar = true
							equippedVehicleId = "NebulaHypercar"
						elseif pKey == "ExoticAlienMechAPC" then
							unlockedVehicles.AlienMechAPC = true
							equippedVehicleId = "AlienMechAPC"
						elseif pKey == "OverlordCrawler" then
							unlockedVehicles.OverlordCrawler = true
							equippedVehicleId = "OverlordCrawler"
						elseif pKey == "ApexCommanderExo" then
							unlockedVests.ApexCommanderExo = true
							equippedVestId = "ApexCommanderExo"
						elseif pKey == "VoidSingularityPass" then
							unlockedWeapons.VoidSingularityRifle = true
							equippedWeaponId = "VoidSingularityRifle"
						elseif pKey == "SolarAnnihilatorPass" then
							unlockedWeapons.SolarAnnihilator = true
							equippedWeaponId = "SolarAnnihilator"
						elseif pKey == "OmegaDisruptorPass" or pKey == "VIPOmegaDisruptor" then
							unlockedWeapons.OmegaDisruptor = true
							equippedWeaponId = "OmegaDisruptor"
						end
					elseif status == "Unavailable" and not RunService:IsStudio() and modal.Visible and not RobuxState.isNoticeOpen() then
						RobuxState.showPendingNotice(tostring(payload.Title or pKey), 0)
					end
					if type(payload.Message) == "string" and payload.Message ~= "" and modal.Visible then
						setToast(payload.Message, if (wasUnlocked or wasGranted) then SEMANTIC.Emerald else SEMANTIC.Gold)
					end
					if Rows.applyWeaponAndVestPayload then
						Rows.applyWeaponAndVestPayload(payload)
					end
				elseif type(payload) == "string" and maybeOk == true then
					ownedVipPasses[payload] = true
				end
				if modal.Visible then
					refreshAllTabs()
				end
			end)
		end

		local milestoneEv = remotes:FindFirstChild("MilestoneUnlocked")
		if milestoneEv and milestoneEv:IsA("RemoteEvent") then
			milestoneEv.OnClientEvent:Connect(function(payload: any)
				if type(payload) == "table" then
					local gKind = tostring(payload.GearKind or "")
					local gId = tostring(payload.GearId or "")
					if payload.Claimed == true and gId ~= "" then
						if gKind == "ArmorVest" and ARMOR_VEST_BY_ID[gId] then
							unlockedVests[gId] = true
						elseif gKind == "Weapon" and WEAPON_BY_ID[gId] then
							unlockedWeapons[gId] = true
						elseif gKind == "Vehicle" and VEHICLE_BY_ID[gId] then
							unlockedVehicles[gId] = true
						end
					end
				end
				if modal.Visible then
					refreshAllTabs()
				end
			end)
		end

		local getWepFn = remotes:FindFirstChild("GetWeaponLoadout")
		if getWepFn and getWepFn:IsA("RemoteFunction") then
			local okW, loadout = pcall(function()
				return getWepFn:InvokeServer()
			end)
			if okW and type(loadout) == "table" then
				if Rows.applyWeaponAndVestPayload then
					Rows.applyWeaponAndVestPayload(loadout)
				end
			end
		end

		local getMonFn = remotes:FindFirstChild("GetMonetizationCatalog")
		if getMonFn and getMonFn:IsA("RemoteFunction") then
			local okM, cat = pcall(function()
				return getMonFn:InvokeServer()
			end)
			if okM and type(cat) == "table" then
				local ownedMap = cat.OwnedPasses or cat.Owned or cat.Passes
				if type(ownedMap) == "table" then
					for k, v in pairs(ownedMap) do
						if type(k) == "string" and (v == true or (type(v) == "table" and v.Owned == true)) then
							ownedVipPasses[k] = true
						end
					end
				end
				if type(cat.GamePasses) == "table" then
					for _, rawGp in ipairs(cat.GamePasses) do
						if type(rawGp) == "table" then
							local gp: any = rawGp
							if type(gp.Key) == "string" then
								local pid = math.floor(tonumber(gp.PassId) or 0)
								if pid > 0 then
									RobuxState.catalogPassIds[gp.Key] = pid
								end
								if gp.Owned == true then
									ownedVipPasses[gp.Key] = true
								end
							end
						end
					end
				end
				if type(cat.DevProducts) == "table" then
					for _, rawDp in ipairs(cat.DevProducts) do
						if type(rawDp) == "table" then
							local dp: any = rawDp
							if type(dp.Key) == "string" then
								local prodId = math.floor(tonumber(dp.ProductId) or 0)
								if prodId > 0 then
									RobuxState.catalogProductIds[dp.Key] = prodId
								end
							end
						end
					end
				end
			end
		end

		local getGarageFn = remotes:FindFirstChild("GetGarageData")
		if getGarageFn and getGarageFn:IsA("RemoteFunction") then
			local ok, snap = pcall(function()
				return getGarageFn:InvokeServer()
			end)
			if ok and type(snap) == "table" then
				if type(snap.UnlockedVehicles) == "table" then
					for k, v in pairs(snap.UnlockedVehicles) do
						if v == true then
							unlockedVehicles[normalizeVehicleId(k)] = true
						end
					end
				end
				if Rows.applyWeaponAndVestPayload then
					Rows.applyWeaponAndVestPayload(snap)
				end
			end
		end

		local profileSyncEv = remotes:FindFirstChild("ProfileSync")
		if profileSyncEv and profileSyncEv:IsA("RemoteEvent") then
			profileSyncEv.OnClientEvent:Connect(function(profile: any)
				if type(profile) == "table" then
					if type(profile.UnlockedVehicles) == "table" then
						for k, v in pairs(profile.UnlockedVehicles) do
							if v == true then
								unlockedVehicles[normalizeVehicleId(k)] = true
							end
						end
					end
					if Rows.applyWeaponAndVestPayload then
						Rows.applyWeaponAndVestPayload(profile)
					end
					if modal.Visible then
						refreshAllTabs()
					end
				end
			end)
		end

		if modal.Visible then
			refreshAllTabs()
		end
	end)
end

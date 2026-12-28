--!strict
--[[
	GarageAndShopService.script.luau
	World of Destruction (Ironhaven Edition v1.0)

	Authoritative Server Service for:
	  1. Frictionless Anywhere-Access Garage ([B] key or HUD GARAGE button anywhere in Ironhaven -- zero pad lock!)
	  2. Canonical 14-Vehicle Unlock & Equip Ladder across 6 Smash Tiers (T1..T6), synced 100% with GameConfig:
	     Compact ($0) -> ApexLeviathan ($1,350,000)
	  3. 8 Deep Performance Upgrade Tracks x 10 Levels (80 upgrades):
	     Engine, Turbo, Armor, Plow, Nitro, Tires, BountyMagnet, Rollcage
	     - Syncs Upgrade_<Track> & <Track>Level attributes (plus CashMagnet/Magnet aliases) + SmashPowerTier (1..6)
	     - Publishes ShopMagnetMultiplier without clobbering CashMagnetMultiplier (VIP & Overdrive safe!)
	  4. 6 Unlockable Demolition Gadgets (Remotes.PurchaseOrEquipGadget):
	     - 3 Active [Q] Gadgets: ShockwaveSlam, EMPJammer, RamJet (equips 1 into EquippedActiveGadget)
	     - 3 Passive Demolition Mods: LootMagnetPulse, ChainDetonator, SpikedDozerBlade (equips 1 into EquippedPassiveGadget)
	  5. Expanded 4-Category Live Car Customizer (Remotes.CustomizeVehicle + SelectPaint):
	     - Paint (1..16 curated finishes, 1, 2 & 3 Free Starter Paints, 16 = Sovereign 24K Gold)
	     - Finish ("Metallic" | "Gloss" | "MatteArmor" | "NeonTrim")
	     - Rim (1..6 forged wheel rim styles)
	     - Underglow (0..5 chassis neon underglow)
	     Updates active vehicles in Workspace.Vehicles live in place without ejecting the driver,
	     and fires ServerStorage.SpawnPlayerVehicleEvent when switching vehicle archetypes!
	  6. Never-Stuck Drive-Thru Pit-Stop Bays (GaragePad / PitStop / MechanicSpot):
	     - Forces pad.CanCollide = false & disables pad auto-shop prompts so cars NEVER snag or get trapped in modals
	     - Instant free 100% Vehicle Repair + fires ServerStorage.BankHeatBountyEvent (banks UnbankedBounty)
	     - Non-blocking toast: "PIT-STOP: 100% REPAIRED! Press [B] for Garage" (NEVER auto-opens SpeedShopUI!)
]]

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

--------------------------------------------------------------------------------
-- Shared Modules (GameConfig, VehicleCatalog, MaterialPalette)
--------------------------------------------------------------------------------
local sharedFolder = ReplicatedStorage:WaitForChild("Shared", 10)
local GameConfig: any = nil
local VehicleCatalog: any = nil
local Palette: any = nil

if sharedFolder then
	pcall(function()
		local gcMod = sharedFolder:FindFirstChild("GameConfig")
		if gcMod and gcMod:IsA("ModuleScript") then
			GameConfig = require(gcMod)
		end
	end)
	pcall(function()
		local vcMod = sharedFolder:FindFirstChild("VehicleCatalog")
		if vcMod and vcMod:IsA("ModuleScript") then
			VehicleCatalog = require(vcMod)
		end
	end)
	pcall(function()
		local palMod = sharedFolder:FindFirstChild("MaterialPalette")
		if palMod and palMod:IsA("ModuleScript") then
			Palette = require(palMod)
		end
	end)
end

local function formatCommaInt(n: number): string
	local s = tostring(math.floor(math.max(0, n)))
	while true do
		local k
		s, k = string.gsub(s, "^(-?%d+)(%d%d%d)", "%1,%2")
		if k == 0 then
			break
		end
	end
	return s
end

--------------------------------------------------------------------------------
-- 1. Canonical 14-Vehicle Catalog & Normalization (Synced 100% with GameConfig)
--------------------------------------------------------------------------------
export type VehicleSpec = {
	Id: string,
	DisplayName: string,
	Tagline: string,
	Order: number,
	BaseSmashTier: number,
	Price: number,
	CoreCost: number?,
	BaseHealth: number,
	BaseTopSpeed: number,
	BaseAccel: number,
	BaseSteer: number,
	BaseWreckPower: number,
	BaseArmorFactor: number,
	IsRobuxExotic: boolean?,
	IsSpecialVehicle: boolean?,
	RobuxPrice: number?,
	ProductKey: string?,
	GamePassKey: string?,
	MilestoneLevel: number?,
	StoryArcUnlock: string?,
}

local CANONICAL_VEHICLE_ORDER: { string } = {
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

local ROBUX_VEHICLE_ORDER: { string } = {
	"CyberHover",
	"PhantomBuggy",
	"GoldenDozer",
	"AlienMechAPC",
	"ValkyrieBuggy",
	"InterceptorAPC",
	"CryoHalftrack",
	"RailgunTank",
	"NebulaHypercar",
	"OverlordCrawler",
}

local ALL_VEHICLE_ORDER: { string } = {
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
	"CyberHover",
	"PhantomBuggy",
	"GoldenDozer",
	"AlienMechAPC",
	"ValkyrieBuggy",
	"InterceptorAPC",
	"CryoHalftrack",
	"RailgunTank",
	"NebulaHypercar",
	"OverlordCrawler",
}

local VEHICLE_CATALOG: { [string]: VehicleSpec } = {
	Compact = {
		Id = "Compact",
		DisplayName = "IRONHAVEN TURBO HATCH",
		Tagline = "Nimble starter hatchback with sharp drifts",
		Order = 1,
		BaseSmashTier = 1,
		Price = 0,
		BaseHealth = 100,
		BaseTopSpeed = 0.98,
		BaseAccel = 1.06,
		BaseSteer = 1.14,
		BaseWreckPower = 1.00,
		BaseArmorFactor = 0.96,
	},
	Sedan = {
		Id = "Sedan",
		DisplayName = "STREET BRUISER V6",
		Tagline = "Reinforced V6 street sedan with steel bumpers",
		Order = 2,
		BaseSmashTier = 1,
		Price = 650,
		BaseHealth = 125,
		BaseTopSpeed = 1.02,
		BaseAccel = 1.04,
		BaseSteer = 1.05,
		BaseWreckPower = 1.18,
		BaseArmorFactor = 0.92,
	},
	Muscle = {
		Id = "Muscle",
		DisplayName = "TEMPEST V8 MUSCLE",
		Tagline = "Supercharged Tier 2 V8 drift & smash torque",
		Order = 3,
		BaseSmashTier = 2,
		Price = 2200,
		BaseHealth = 155,
		BaseTopSpeed = 1.06,
		BaseAccel = 1.10,
		BaseSteer = 1.02,
		BaseWreckPower = 1.45,
		BaseArmorFactor = 0.88,
	},
	Rally = {
		Id = "Rally",
		DisplayName = "FROSTBITE AWD RALLY",
		Tagline = "Studded AWD Tier 2 rally fighter for snow & jumps",
		Order = 4,
		BaseSmashTier = 2,
		Price = 5000,
		BaseHealth = 165,
		BaseTopSpeed = 1.09,
		BaseAccel = 1.15,
		BaseSteer = 1.14,
		BaseWreckPower = 1.58,
		BaseArmorFactor = 0.86,
	},
	SUV = {
		Id = "SUV",
		DisplayName = "SENTINEL 4X4 ARMORED",
		Tagline = "Ballistic Tier 3 tactical 4x4 roadblock breaker",
		Order = 5,
		BaseSmashTier = 3,
		Price = 11000,
		BaseHealth = 225,
		BaseTopSpeed = 1.00,
		BaseAccel = 1.00,
		BaseSteer = 0.96,
		BaseWreckPower = 1.82,
		BaseArmorFactor = 0.78,
	},
	Pickup = {
		Id = "Pickup",
		DisplayName = "TUNDRA RAMMER 6X6",
		Tagline = "Six-wheel Tier 3 expedition battering truck",
		Order = 6,
		BaseSmashTier = 3,
		Price = 22000,
		BaseHealth = 255,
		BaseTopSpeed = 1.03,
		BaseAccel = 1.04,
		BaseSteer = 0.95,
		BaseWreckPower = 2.05,
		BaseArmorFactor = 0.75,
	},
	Sports = {
		Id = "Sports",
		DisplayName = "VORTEX GT HYPERCAR",
		Tagline = "Blistering Tier 3 twin-turbo carbon hypercar",
		Order = 7,
		BaseSmashTier = 3,
		Price = 42000,
		BaseHealth = 200,
		BaseTopSpeed = 1.22,
		BaseAccel = 1.24,
		BaseSteer = 1.16,
		BaseWreckPower = 2.00,
		BaseArmorFactor = 0.85,
	},
	Van = {
		Id = "Van",
		DisplayName = "VAULTBREAKER HEAVY RIG",
		Tagline = "Armored Tier 4 bullion transport with ram prow",
		Order = 8,
		BaseSmashTier = 4,
		Price = 48000,
		BaseHealth = 310,
		BaseTopSpeed = 0.99,
		BaseAccel = 0.98,
		BaseSteer = 0.92,
		BaseWreckPower = 2.40,
		BaseArmorFactor = 0.70,
	},
	MonsterTruck = {
		Id = "MonsterTruck",
		DisplayName = "GLACIER XL MONSTER",
		Tagline = "Towering Tier 4 66-inch tire stunt crusher",
		Order = 9,
		BaseSmashTier = 4,
		Price = 88000,
		BaseHealth = 350,
		BaseTopSpeed = 1.03,
		BaseAccel = 1.05,
		BaseSteer = 0.93,
		BaseWreckPower = 2.75,
		BaseArmorFactor = 0.66,
	},
	SemiTruck = {
		Id = "SemiTruck",
		DisplayName = "COLOSSAL WEDGE SEMI",
		Tagline = "Twin-stack Tier 4 highway tractor with wedge plow",
		Order = 10,
		BaseSmashTier = 4,
		Price = 130000,
		BaseHealth = 410,
		BaseTopSpeed = 1.08,
		BaseAccel = 1.01,
		BaseSteer = 0.89,
		BaseWreckPower = 3.10,
		BaseArmorFactor = 0.62,
	},
	DumpTruck = {
		Id = "DumpTruck",
		DisplayName = "QUARRY TITAN HAULER",
		Tagline = "Mining-grade Tier 5 open-pit mega hauler",
		Order = 11,
		BaseSmashTier = 5,
		Price = 180000,
		BaseHealth = 480,
		BaseTopSpeed = 0.96,
		BaseAccel = 0.96,
		BaseSteer = 0.87,
		BaseWreckPower = 3.55,
		BaseArmorFactor = 0.58,
	},
	Bulldozer = {
		Id = "Bulldozer",
		DisplayName = "GOLIATH TRACKED DOZER",
		Tagline = "Armored Tier 5 crawler dozer with siege blade",
		Order = 12,
		BaseSmashTier = 5,
		Price = 420000,
		BaseHealth = 560,
		BaseTopSpeed = 0.92,
		BaseAccel = 0.95,
		BaseSteer = 0.88,
		BaseWreckPower = 4.05,
		BaseArmorFactor = 0.54,
	},
	WreckerCrane = {
		Id = "WreckerCrane",
		DisplayName = "IRONCLAD SIEGE WRECKER",
		Tagline = "Colossal Tier 6 8x8 boom gantry siege rig",
		Order = 13,
		BaseSmashTier = 6,
		Price = 820000,
		BaseHealth = 660,
		BaseTopSpeed = 0.98,
		BaseAccel = 1.00,
		BaseSteer = 0.88,
		BaseWreckPower = 4.65,
		BaseArmorFactor = 0.50,
	},
	ApexLeviathan = {
		Id = "ApexLeviathan",
		DisplayName = "LEVIATHAN TWIN-TRACK",
		Tagline = "Ultimate Tier 6 twin-track apex siege juggernaut",
		Order = 14,
		BaseSmashTier = 6,
		Price = 1350000,
		BaseHealth = 800,
		BaseTopSpeed = 1.04,
		BaseAccel = 1.08,
		BaseSteer = 0.91,
		BaseWreckPower = 5.50,
		BaseArmorFactor = 0.45,
	},
	CyberHover = {
		Id = "CyberHover",
		DisplayName = "CYBER HOVER-INTERCEPTOR",
		Tagline = "Anti-gravity mag-lev interceptor with +25% turret fire rate",
		Order = 15,
		BaseSmashTier = 5,
		Price = 0,
		BaseHealth = 520,
		BaseTopSpeed = 1.32,
		BaseAccel = 1.36,
		BaseSteer = 1.24,
		BaseWreckPower = 3.80,
		BaseArmorFactor = 0.56,
		IsRobuxExotic = true,
		RobuxPrice = 249,
		ProductKey = "ExoticCyberHover",
	},
	PhantomBuggy = {
		Id = "PhantomBuggy",
		DisplayName = "PHANTOM STEALTH STRIKER",
		Tagline = "Carbon-stealth AWD raid striker with -50% heat & +30% crit",
		Order = 16,
		BaseSmashTier = 5,
		Price = 0,
		BaseHealth = 620,
		BaseTopSpeed = 1.38,
		BaseAccel = 1.42,
		BaseSteer = 1.26,
		BaseWreckPower = 4.25,
		BaseArmorFactor = 0.52,
		IsRobuxExotic = true,
		RobuxPrice = 349,
		ProductKey = "ExoticPhantomBuggy",
	},
	GoldenDozer = {
		Id = "GoldenDozer",
		DisplayName = "SOVEREIGN 24K SIEGE DOZER",
		Tagline = "24K gold-plated Tier 6 siege crawler with 1.5X ram loot",
		Order = 17,
		BaseSmashTier = 6,
		Price = 0,
		BaseHealth = 980,
		BaseTopSpeed = 1.12,
		BaseAccel = 1.16,
		BaseSteer = 0.96,
		BaseWreckPower = 5.65,
		BaseArmorFactor = 0.42,
		IsRobuxExotic = true,
		RobuxPrice = 499,
		ProductKey = "ExoticGoldenDozer",
	},
	AlienMechAPC = {
		Id = "AlienMechAPC",
		DisplayName = "XENO-TECH DREADNOUGHT APC",
		Tagline = "Captured Mothership Tier 6 8x8 plasma dreadnought APC",
		Order = 18,
		BaseSmashTier = 6,
		Price = 0,
		CoreCost = 0,
		BaseHealth = 1250,
		BaseTopSpeed = 1.22,
		BaseAccel = 1.28,
		BaseSteer = 1.04,
		BaseWreckPower = 6.40,
		BaseArmorFactor = 0.38,
		IsRobuxExotic = true,
		RobuxPrice = 799,
		ProductKey = "ExoticAlienMechAPC",
	},
	ValkyrieBuggy = {
		Id = "ValkyrieBuggy",
		DisplayName = "VALKYRIE RECON BUGGY",
		Tagline = "High-mobility AWD armored recon buggy with roof twin rapid turret",
		Order = 19,
		BaseSmashTier = 5,
		Price = 95000,
		CoreCost = 75,
		BaseHealth = 640,
		BaseTopSpeed = 1.26,
		BaseAccel = 1.30,
		BaseSteer = 1.22,
		BaseWreckPower = 4.10,
		BaseArmorFactor = 0.54,
		IsRobuxExotic = false,
		IsSpecialVehicle = true,
		MilestoneLevel = 20,
		StoryArcUnlock = "RogueMechSignal",
	},
	InterceptorAPC = {
		Id = "InterceptorAPC",
		DisplayName = "VANGUARD 6X6 TACTICAL APC",
		Tagline = "Sloped-armor 6x6 tactical APC with reactive skirts & heavy flak turret",
		Order = 20,
		BaseSmashTier = 5,
		Price = 185000,
		CoreCost = 140,
		BaseHealth = 820,
		BaseTopSpeed = 1.14,
		BaseAccel = 1.18,
		BaseSteer = 1.06,
		BaseWreckPower = 4.55,
		BaseArmorFactor = 0.48,
		IsRobuxExotic = false,
		IsSpecialVehicle = true,
	},
	CryoHalftrack = {
		Id = "CryoHalftrack",
		DisplayName = "FROSTBITE ARMORED HALFTRACK",
		Tagline = "Armored halftrack rig with rear crawler bogies & glowing cryo-beam turret",
		Order = 21,
		BaseSmashTier = 5,
		Price = 320000,
		CoreCost = 240,
		BaseHealth = 920,
		BaseTopSpeed = 1.10,
		BaseAccel = 1.15,
		BaseSteer = 1.05,
		BaseWreckPower = 4.85,
		BaseArmorFactor = 0.46,
		IsRobuxExotic = false,
		IsSpecialVehicle = true,
	},
	RailgunTank = {
		Id = "RailgunTank",
		DisplayName = "AEGIS TWIN-RAIL BATTLE TANK",
		Tagline = "Tier 6 composite battle tank mounting a rotating twin-railgun turret",
		Order = 22,
		BaseSmashTier = 6,
		Price = 620000,
		CoreCost = 420,
		BaseHealth = 1120,
		BaseTopSpeed = 1.06,
		BaseAccel = 1.12,
		BaseSteer = 0.98,
		BaseWreckPower = 5.45,
		BaseArmorFactor = 0.40,
		IsRobuxExotic = false,
		IsSpecialVehicle = true,
		MilestoneLevel = 40,
	},
	NebulaHypercar = {
		Id = "NebulaHypercar",
		DisplayName = "NEBULA PLASMA HYPERCAR",
		Tagline = "Carbon-and-cyan plasma hypercar with active aero wing & dual repeaters",
		Order = 23,
		BaseSmashTier = 6,
		Price = 850000,
		CoreCost = 550,
		BaseHealth = 780,
		BaseTopSpeed = 1.42,
		BaseAccel = 1.46,
		BaseSteer = 1.28,
		BaseWreckPower = 5.15,
		BaseArmorFactor = 0.46,
		IsRobuxExotic = true,
		IsSpecialVehicle = true,
		RobuxPrice = 349,
		ProductKey = "NebulaHypercar",
		GamePassKey = "NebulaHypercar",
	},
	OverlordCrawler = {
		Id = "OverlordCrawler",
		DisplayName = "OVERLORD SIEGE CRAWLER",
		Tagline = "Colossal quad-track mobile fortress with orbital beam cannon & deflectors",
		Order = 24,
		BaseSmashTier = 6,
		Price = 1450000,
		CoreCost = 900,
		BaseHealth = 1500,
		BaseTopSpeed = 1.12,
		BaseAccel = 1.20,
		BaseSteer = 0.98,
		BaseWreckPower = 6.80,
		BaseArmorFactor = 0.34,
		IsRobuxExotic = true,
		IsSpecialVehicle = true,
		RobuxPrice = 599,
		ProductKey = "OverlordCrawler",
		GamePassKey = "OverlordCrawler",
		MilestoneLevel = 100,
	},
}

local VEHICLE_ALIASES: { [string]: string } = {
	compact = "Compact",
	hatchback = "Compact",
	ironhaventurbohatch = "Compact",
	turbopocket = "Compact",
	sedan = "Sedan",
	streetbruiserv6 = "Sedan",
	cruiserv8 = "Sedan",
	muscle = "Muscle",
	tempestv8muscle = "Muscle",
	thunderv8 = "Muscle",
	hellfiregt = "Muscle",
	rally = "Rally",
	frostbiteawdrally = "Rally",
	frostbiterally = "Rally",
	suv = "SUV",
	sentinel4x4armored = "SUV",
	titan4x4 = "SUV",
	pickup = "Pickup",
	tundrarammer6x6 = "Pickup",
	ranchrammer = "Pickup",
	sports = "Sports",
	vortexgthypercar = "Sports",
	apexgt = "Sports",
	supercar = "Sports",
	motorcycle = "Sports",
	van = "Van",
	vaultbreakerheavyrig = "Van",
	ironvan = "Van",
	boxtruck = "Van",
	monstertruck = "MonsterTruck",
	monster = "MonsterTruck",
	glacierxlmonster = "MonsterTruck",
	crusherxl = "MonsterTruck",
	semitruck = "SemiTruck",
	semi = "SemiTruck",
	colossalwedgesemi = "SemiTruck",
	wedgesemi = "SemiTruck",
	dumptruck = "DumpTruck",
	dump = "DumpTruck",
	quarrytitanhauler = "DumpTruck",
	bulldozer = "Bulldozer",
	dozer = "Bulldozer",
	goliathtrackeddozer = "Bulldozer",
	goliathdozer = "Bulldozer",
	tank = "Bulldozer",
	armoredtank = "Bulldozer",
	goldenbulldozer = "Bulldozer",
	wreckercrane = "WreckerCrane",
	wrecker = "WreckerCrane",
	ironcladsiegewrecker = "WreckerCrane",
	siegewrecker = "WreckerCrane",
	apexleviathan = "ApexLeviathan",
	leviathan = "ApexLeviathan",
	leviathantwintrack = "ApexLeviathan",
	cyberhover = "CyberHover",
	cyberhoverinterceptor = "CyberHover",
	exoticcyberhover = "CyberHover",
	phantombuggy = "PhantomBuggy",
	phantomstealthstriker = "PhantomBuggy",
	phantomstriker = "PhantomBuggy",
	exoticphantombuggy = "PhantomBuggy",
	goldendozer = "GoldenDozer",
	sovereign24ksiegedozer = "GoldenDozer",
	exoticgoldendozer = "GoldenDozer",
	alienmechapc = "AlienMechAPC",
	xenotechdreadnoughtapc = "AlienMechAPC",
	xenodreadnought = "AlienMechAPC",
	exoticalienmechapc = "AlienMechAPC",
	valkyriebuggy = "ValkyrieBuggy",
	valkyriereconbuggy = "ValkyrieBuggy",
	armoredreconbuggy = "ValkyrieBuggy",
	interceptorapc = "InterceptorAPC",
	vanguard6x6tacticalapc = "InterceptorAPC",
	vanguardapc = "InterceptorAPC",
	cryohalftrack = "CryoHalftrack",
	frostbitearmoredhalftrack = "CryoHalftrack",
	frostbitehalftrack = "CryoHalftrack",
	railguntank = "RailgunTank",
	aegistwinrailbattletank = "RailgunTank",
	battletank = "RailgunTank",
	nebulahypercar = "NebulaHypercar",
	nebulaplasmahypercar = "NebulaHypercar",
	overlordcrawler = "OverlordCrawler",
	overlordsiegecrawler = "OverlordCrawler",
}

local function rebuildAllVehicleOrder()
	ALL_VEHICLE_ORDER = {}
	local seen: { [string]: boolean } = {}
	for _, vid in ipairs(CANONICAL_VEHICLE_ORDER) do
		if not seen[vid] then
			seen[vid] = true
			table.insert(ALL_VEHICLE_ORDER, vid)
		end
	end
	for _, vid in ipairs(ROBUX_VEHICLE_ORDER) do
		if not seen[vid] then
			seen[vid] = true
			table.insert(ALL_VEHICLE_ORDER, vid)
		end
	end
end

local function syncCatalogFromGameConfig()
	if type(GameConfig) ~= "table" or type(GameConfig.Vehicles) ~= "table" then
		return
	end
	if type(GameConfig.VehicleOrder) == "table" and #GameConfig.VehicleOrder >= 8 then
		CANONICAL_VEHICLE_ORDER = {}
		for _, vid in ipairs(GameConfig.VehicleOrder) do
			if type(vid) == "string" then
				table.insert(CANONICAL_VEHICLE_ORDER, vid)
			end
		end
	end
	if type(GameConfig.RobuxVehicleOrder) == "table" and #GameConfig.RobuxVehicleOrder > 0 then
		ROBUX_VEHICLE_ORDER = {}
		for _, vid in ipairs(GameConfig.RobuxVehicleOrder) do
			if type(vid) == "string" then
				table.insert(ROBUX_VEHICLE_ORDER, vid)
			end
		end
	end
	rebuildAllVehicleOrder()

	for idx, vid in ipairs(ALL_VEHICLE_ORDER) do
		local isSpecialEntry = (type(GameConfig.RobuxVehicles) == "table" and GameConfig.RobuxVehicles[vid] ~= nil)
		local gcVeh = GameConfig.Vehicles[vid]
			or (if isSpecialEntry then GameConfig.RobuxVehicles[vid] else nil)
		local spec = VEHICLE_CATALOG[vid]
		if not spec and type(gcVeh) == "table" then
			spec = {
				Id = vid,
				DisplayName = string.upper(tostring(gcVeh.DisplayName or gcVeh.Name or vid)),
				Tagline = tostring(gcVeh.Tagline or ""),
				Order = idx,
				BaseSmashTier = math.clamp(math.floor(tonumber(gcVeh.BaseSmashTier or gcVeh.SmashTier or gcVeh.Tier) or 1), 1, 6),
				Price = math.max(0, math.floor(tonumber(gcVeh.Price or gcVeh.Cost) or 0)),
				CoreCost = math.max(0, math.floor(tonumber(gcVeh.CoreCost) or 0)),
				BaseHealth = math.max(50, math.floor(tonumber(gcVeh.MaxHealth) or 120)),
				BaseTopSpeed = 1.0,
				BaseAccel = 1.0,
				BaseSteer = 1.0,
				BaseWreckPower = tonumber(gcVeh.SmashPower) or 1.0,
				BaseArmorFactor = 0.85,
				IsRobuxExotic = (gcVeh.IsRobuxExotic == true),
				IsSpecialVehicle = (gcVeh.IsSpecialVehicle == true or isSpecialEntry),
				RobuxPrice = tonumber(gcVeh.RobuxPrice),
				ProductKey = if type(gcVeh.ProductKey) == "string" then gcVeh.ProductKey else nil,
				GamePassKey = if type(gcVeh.GamePassKey) == "string" then gcVeh.GamePassKey else nil,
				MilestoneLevel = tonumber(gcVeh.MilestoneLevel),
				StoryArcUnlock = if type(gcVeh.StoryArcUnlock) == "string" then gcVeh.StoryArcUnlock else nil,
			}
			VEHICLE_CATALOG[vid] = spec
		end
		if spec and type(gcVeh) == "table" then
			spec.Order = idx
			local resolvedPrice = math.max(0, math.floor(tonumber(gcVeh.Price or gcVeh.Cost) or 0))
			if not isSpecialEntry and type(GameConfig.GetVehiclePrice) == "function" then
				local okP, p = pcall(GameConfig.GetVehiclePrice, vid)
				if okP and type(p) == "number" then
					resolvedPrice = math.max(0, math.floor(p))
				end
			end
			local resolvedCores = math.max(0, math.floor(tonumber(gcVeh.CoreCost) or (spec.CoreCost or 0)))
			spec.Price = resolvedPrice
			spec.CoreCost = resolvedCores
			spec.IsSpecialVehicle = (gcVeh.IsSpecialVehicle == true or isSpecialEntry)
			spec.IsRobuxExotic = (gcVeh.IsRobuxExotic == true) or (isSpecialEntry and resolvedPrice <= 0 and resolvedCores <= 0)
			if tonumber(gcVeh.RobuxPrice) then
				spec.RobuxPrice = math.floor(tonumber(gcVeh.RobuxPrice) :: number)
			end
			if type(gcVeh.ProductKey) == "string" and gcVeh.ProductKey ~= "" then
				spec.ProductKey = gcVeh.ProductKey
			end
			if type(gcVeh.GamePassKey) == "string" and gcVeh.GamePassKey ~= "" then
				spec.GamePassKey = gcVeh.GamePassKey
			end
			if tonumber(gcVeh.MilestoneLevel) then
				spec.MilestoneLevel = math.floor(tonumber(gcVeh.MilestoneLevel) :: number)
			end
			if type(gcVeh.StoryArcUnlock) == "string" and gcVeh.StoryArcUnlock ~= "" then
				spec.StoryArcUnlock = gcVeh.StoryArcUnlock
			end
			if type(gcVeh.MaxHealth) == "number" and gcVeh.MaxHealth > 0 then
				spec.BaseHealth = gcVeh.MaxHealth
			end
			local tier = tonumber(gcVeh.BaseSmashTier or gcVeh.SmashTier or gcVeh.Tier)
			if tier then
				spec.BaseSmashTier = math.clamp(math.floor(tier), 1, 6)
			end
			if type(gcVeh.DisplayName) == "string" and gcVeh.DisplayName ~= "" then
				spec.DisplayName = string.upper(gcVeh.DisplayName)
			end
			if type(gcVeh.Tagline) == "string" and gcVeh.Tagline ~= "" then
				spec.Tagline = gcVeh.Tagline
			end
			if type(gcVeh.SmashPower) == "number" and gcVeh.SmashPower > 0 then
				spec.BaseWreckPower = gcVeh.SmashPower
			end
		end
	end
end
syncCatalogFromGameConfig()

local function normalizeVehicleId(rawId: any): string?
	if type(rawId) ~= "string" then
		return nil
	end
	local trimmed = (string.gsub(rawId, "^%s*(.-)%s*$", "%1"))
	if trimmed == "" then
		return nil
	end
	if GameConfig then
		if type(GameConfig.ResolveVehicleId) == "function" then
			local ok, norm = pcall(GameConfig.ResolveVehicleId, trimmed)
			if ok and type(norm) == "string" and VEHICLE_CATALOG[norm] then
				return norm
			end
		end
		if type(GameConfig.NormalizeVehicleId) == "function" then
			local ok, norm = pcall(GameConfig.NormalizeVehicleId, trimmed)
			if ok and type(norm) == "string" and VEHICLE_CATALOG[norm] then
				if norm ~= "Compact" or string.lower(trimmed) == "compact" or string.lower(trimmed) == "hatchback" then
					return norm
				end
			end
		end
	end
	if VEHICLE_CATALOG[trimmed] then
		return VEHICLE_CATALOG[trimmed].Id
	end
	local stripped = string.lower((string.gsub(trimmed, "[^%w]", "")))
	return VEHICLE_ALIASES[stripped] or VEHICLE_ALIASES[string.lower(trimmed)]
end

local function getVehiclePrice(vehicleId: string): number
	if GameConfig and type(GameConfig.GetVehiclePrice) == "function" then
		local ok, p = pcall(GameConfig.GetVehiclePrice, vehicleId)
		if ok and type(p) == "number" then
			return math.max(0, math.floor(p))
		end
	end
	local spec = VEHICLE_CATALOG[vehicleId]
	return if spec then spec.Price else 0
end

local function getVehicleCoreCost(vehicleId: string): number
	if GameConfig and type(GameConfig.GetVehicleCoreCost) == "function" then
		local ok, c = pcall(GameConfig.GetVehicleCoreCost, vehicleId)
		if ok and type(c) == "number" then
			return math.max(0, math.floor(c))
		end
	end
	local spec = VEHICLE_CATALOG[vehicleId]
	return if spec and spec.CoreCost then math.max(0, math.floor(spec.CoreCost)) else 0
end

local function isRobuxOnlyVehicle(spec: VehicleSpec, price: number, coreCost: number): boolean
	return spec.IsRobuxExotic == true and price <= 0 and coreCost <= 0 and (tonumber(spec.RobuxPrice) or 0) > 0
end

local function computeSmashPowerTier(baseTier: number, plowLvl: number): number
	if GameConfig and type(GameConfig.ComputeSmashPowerTier) == "function" then
		local ok, t = pcall(GameConfig.ComputeSmashPowerTier, baseTier, plowLvl)
		if ok and type(t) == "number" then
			return math.clamp(math.floor(t), 1, 6)
		end
	end
	local bonus = if plowLvl >= 6 then 1 else 0
	return math.clamp(baseTier + bonus, 1, 6)
end

--------------------------------------------------------------------------------
-- 2. Expanded 4-Category Car Customization Catalogs (16 Paints, 4 Finishes, 6 Rims, 0..5 Underglows)
--------------------------------------------------------------------------------
export type PaintEntry = {
	Index: number,
	Id: string,
	Name: string,
	Color: Color3,
	Price: number,
}

export type FinishEntry = {
	Id: string,
	Name: string,
	Material: Enum.Material,
	Reflectance: number,
	NeonTrim: boolean,
	Matte: boolean,
	Price: number,
}

export type RimEntry = {
	Index: number,
	Name: string,
	Color: Color3,
	Material: Enum.Material,
	Reflectance: number,
	Price: number,
}

export type UnderglowEntry = {
	Index: number,
	Name: string,
	Color: Color3,
	Enabled: boolean,
	Price: number,
}

local PAINT_PALETTE: { [number]: PaintEntry } = {
	[1] = { Index = 1, Id = "ApexCrimson", Name = "Apex Crimson", Color = Color3.fromRGB(214, 38, 46), Price = 0 },
	[2] = { Index = 2, Id = "ElectricCobalt", Name = "Electric Cobalt", Color = Color3.fromRGB(34, 112, 232), Price = 0 },
	[3] = { Index = 3, Id = "SolarGold", Name = "Solar Gold", Color = Color3.fromRGB(245, 184, 46), Price = 0 },
	[4] = { Index = 4, Id = "ArcticCyan", Name = "Arctic Cyan", Color = Color3.fromRGB(38, 210, 238), Price = 300 },
	[5] = { Index = 5, Id = "ArcticCyan", Name = "Arctic Cyan", Color = Color3.fromRGB(38, 210, 238), Price = 450 },
	[6] = { Index = 6, Id = "AmberHazard", Name = "Amber Hazard", Color = Color3.fromRGB(245, 168, 28), Price = 500 },
	[7] = { Index = 7, Id = "ToxicLime", Name = "Toxic Lime", Color = Color3.fromRGB(92, 232, 58), Price = 650 },
	[8] = { Index = 8, Id = "HyperViolet", Name = "Hyper Violet", Color = Color3.fromRGB(138, 56, 238), Price = 800 },
	[9] = { Index = 9, Id = "SunsetCopper", Name = "Sunset Copper", Color = Color3.fromRGB(218, 102, 42), Price = 950 },
	[10] = { Index = 10, Id = "EmeraldFrost", Name = "Emerald Frost", Color = Color3.fromRGB(24, 178, 118), Price = 1200 },
	[11] = { Index = 11, Id = "ObsidianMatte", Name = "Obsidian Matte", Color = Color3.fromRGB(24, 27, 34), Price = 1500 },
	[12] = { Index = 12, Id = "TitaniumChrome", Name = "Titanium Chrome", Color = Color3.fromRGB(172, 184, 200), Price = 2000 },
	[13] = { Index = 13, Id = "MidnightRose", Name = "Midnight Rose", Color = Color3.fromRGB(210, 44, 128), Price = 2600 },
	[14] = { Index = 14, Id = "FrostbiteBlue", Name = "Frostbite Blue", Color = Color3.fromRGB(96, 174, 245), Price = 3400 },
	[15] = { Index = 15, Id = "CrimsonCarbon", Name = "Crimson Carbon", Color = Color3.fromRGB(128, 22, 34), Price = 5000 },
	[16] = { Index = 16, Id = "Sovereign24KGold", Name = "Sovereign 24K Gold", Color = Color3.fromRGB(255, 208, 46), Price = 15000 },
}
local MAX_PAINT_INDEX = 16

local FINISH_ORDER: { string } = { "Metallic", "Gloss", "MatteArmor", "NeonTrim" }
local FINISH_PALETTE: { [string]: FinishEntry } = {
	Metallic = {
		Id = "Metallic",
		Name = "Metallic Clearcoat",
		Material = Enum.Material.Metal,
		Reflectance = 0.18,
		NeonTrim = false,
		Matte = false,
		Price = 0,
	},
	Gloss = {
		Id = "Gloss",
		Name = "Showroom Gloss",
		Material = Enum.Material.SmoothPlastic,
		Reflectance = 0.28,
		NeonTrim = false,
		Matte = false,
		Price = 250,
	},
	MatteArmor = {
		Id = "MatteArmor",
		Name = "Tactical Matte Armor",
		Material = Enum.Material.SmoothPlastic,
		Reflectance = 0.02,
		NeonTrim = false,
		Matte = true,
		Price = 400,
	},
	NeonTrim = {
		Id = "NeonTrim",
		Name = "Cyber Neon Trim",
		Material = Enum.Material.Metal,
		Reflectance = 0.24,
		NeonTrim = true,
		Matte = false,
		Price = 1200,
	},
}

local RIM_PALETTE: { [number]: RimEntry } = {
	[1] = { Index = 1, Name = "Alloy Silver", Color = Color3.fromRGB(202, 210, 222), Material = Enum.Material.Metal, Reflectance = 0.26, Price = 0 },
	[2] = { Index = 2, Name = "Tactical Matte Black", Color = Color3.fromRGB(26, 29, 36), Material = Enum.Material.SmoothPlastic, Reflectance = 0.06, Price = 350 },
	[3] = { Index = 3, Name = "Forged Bronze", Color = Color3.fromRGB(178, 124, 62), Material = Enum.Material.Metal, Reflectance = 0.22, Price = 650 },
	[4] = { Index = 4, Name = "Arctic White", Color = Color3.fromRGB(238, 244, 252), Material = Enum.Material.SmoothPlastic, Reflectance = 0.16, Price = 900 },
	[5] = { Index = 5, Name = "Neon Ice Cyan", Color = Color3.fromRGB(45, 228, 255), Material = Enum.Material.Neon, Reflectance = 0.0, Price = 1600 },
	[6] = { Index = 6, Name = "24K Gold", Color = Color3.fromRGB(255, 205, 48), Material = Enum.Material.Metal, Reflectance = 0.34, Price = 3500 },
}
local MAX_RIM_INDEX = 6

local UNDERGLOW_PALETTE: { [number]: UnderglowEntry } = {
	[0] = { Index = 0, Name = "Off", Color = Color3.fromRGB(40, 46, 58), Enabled = false, Price = 0 },
	[1] = { Index = 1, Name = "Ice Cyan", Color = Color3.fromRGB(40, 225, 255), Enabled = true, Price = 650 },
	[2] = { Index = 2, Name = "Hazard Amber", Color = Color3.fromRGB(255, 178, 28), Enabled = true, Price = 750 },
	[3] = { Index = 3, Name = "Ultraviolet", Color = Color3.fromRGB(158, 62, 255), Enabled = true, Price = 950 },
	[4] = { Index = 4, Name = "Toxic Emerald", Color = Color3.fromRGB(48, 242, 118), Enabled = true, Price = 1100 },
	[5] = { Index = 5, Name = "Crimson Pulse", Color = Color3.fromRGB(255, 45, 72), Enabled = true, Price = 1400 },
}
local MAX_UNDERGLOW_INDEX = 5
local GOLD_PAINT_INDEX = 16

-- Overlay customization palettes from GameConfig
do
	local gc = GameConfig :: any
	if type(gc) == "table" then
		local gcAny = gc :: any
		if type(gcAny.PaintPalette) == "table" then
			local count = math.max(16, #(gcAny.PaintPalette :: any))
			MAX_PAINT_INDEX = count
			for idx = 1, count do
				local src: any = (gcAny.PaintPalette :: any)[idx]
				if type(src) == "table" then
					local s = src :: any
					if typeof(s.Color) == "Color3" then
						local fallback = PAINT_PALETTE[idx]
						local pId = tostring(s.Id or (if fallback then fallback.Id else "Paint" .. tostring(idx)))
						local pName = tostring(s.Name or (if fallback then fallback.Name else pId))
						local resolvedPrice = math.max(0, math.floor(tonumber(s.Price or s.Cost) or (if fallback then fallback.Price else 500)))
						if idx <= 3 then
							resolvedPrice = 0
						end
						PAINT_PALETTE[idx] = {
							Index = idx,
							Id = pId,
							Name = pName,
							Color = s.Color,
							Price = resolvedPrice,
						}
						if string.find(string.lower(pId), "24k") or string.find(string.lower(pName), "24k") then
							GOLD_PAINT_INDEX = idx
						end
					end
				end
			end
		end
		if type(gcAny.Finishes) == "table" then
			for k, src in pairs(gcAny.Finishes :: any) do
				if type(src) == "table" then
					local s = src :: any
					local id = tostring(s.Id or k)
					local base = FINISH_PALETTE[id]
					if base then
						FINISH_PALETTE[id] = {
							Id = id,
							Name = tostring(s.Name or base.Name),
							Material = if typeof(s.Material) == "EnumItem" then s.Material else base.Material,
							Reflectance = tonumber(s.Reflectance) or base.Reflectance,
							NeonTrim = if type(s.NeonTrim) == "boolean" then s.NeonTrim else (id == "NeonTrim"),
							Matte = if type(s.Matte) == "boolean" then s.Matte else (id == "MatteArmor"),
							Price = math.max(0, math.floor(tonumber(s.Price or s.Cost) or base.Price)),
						}
					end
				end
			end
		end
		if type(gcAny.RimPalette) == "table" then
			local count = math.max(6, #(gcAny.RimPalette :: any))
			MAX_RIM_INDEX = count
			for idx = 1, count do
				local src: any = (gcAny.RimPalette :: any)[idx]
				if type(src) == "table" then
					local s = src :: any
					if typeof(s.Color) == "Color3" then
						local base = RIM_PALETTE[idx] or RIM_PALETTE[1]
						RIM_PALETTE[idx] = {
							Index = idx,
							Name = tostring(s.Name or base.Name),
							Color = s.Color,
							Material = if typeof(s.Material) == "EnumItem" then s.Material else base.Material,
							Reflectance = tonumber(s.Reflectance) or base.Reflectance,
							Price = math.max(0, math.floor(tonumber(s.Price or s.Cost) or base.Price)),
						}
					end
				end
			end
		end
		if type(gcAny.UnderglowPalette) == "table" then
			for k, src in pairs(gcAny.UnderglowPalette :: any) do
				if type(src) == "table" then
					local s = src :: any
					local rawIdx = tonumber(s.Index or s.Id or k)
					if rawIdx ~= nil then
						local idx = math.floor(rawIdx)
						if idx >= 0 and idx <= 8 then
							if idx > MAX_UNDERGLOW_INDEX then
								MAX_UNDERGLOW_INDEX = idx
							end
							local base = UNDERGLOW_PALETTE[idx] or UNDERGLOW_PALETTE[1]
							UNDERGLOW_PALETTE[idx] = {
								Index = idx,
								Name = tostring(s.Name or base.Name),
								Color = if typeof(s.Color) == "Color3" then s.Color else base.Color,
								Enabled = if type(s.Enabled) == "boolean" then s.Enabled else (idx > 0),
								Price = math.max(0, math.floor(tonumber(s.Price or s.Cost) or base.Price)),
							}
						end
					end
				end
			end
		end
	end
end

--------------------------------------------------------------------------------
-- 3. 16 Deep Performance Upgrade Tracks x 30 Levels (480 Total Upgrades)
--------------------------------------------------------------------------------
export type TrackName =
	"Engine"
	| "Turbo"
	| "Armor"
	| "Plow"
	| "Nitro"
	| "Tires"
	| "BountyMagnet"
	| "Rollcage"
	| "ExoShield"
	| "WeaponOverclock"
	| "RoofTurretCore"
	| "CoreExtractor"
	| "VestPlating"
	| "DashThrusters"
	| "WeakpointOptics"
	| "ReloadServos"

local CANONICAL_UPGRADE_ORDER: { TrackName } = {
	"Engine",
	"Turbo",
	"Armor",
	"Plow",
	"Nitro",
	"Tires",
	"BountyMagnet",
	"Rollcage",
	"ExoShield",
	"WeaponOverclock",
	"RoofTurretCore",
	"CoreExtractor",
	"VestPlating",
	"DashThrusters",
	"WeakpointOptics",
	"ReloadServos",
}

local MAX_UPGRADE_LEVEL = if GameConfig and type(GameConfig.Upgrades) == "table" and tonumber(GameConfig.Upgrades.MaxLevel)
	then math.max(5, math.floor(tonumber(GameConfig.Upgrades.MaxLevel) :: number))
	else 30

local FALLBACK_UPGRADE_COSTS: { [number]: number } = {
	[1] = 350,
	[2] = 550,
	[3] = 850,
	[4] = 1300,
	[5] = 2000,
	[6] = 3000,
	[7] = 4500,
	[8] = 6500,
	[9] = 9500,
	[10] = 13500,
	[11] = 19000,
	[12] = 26500,
	[13] = 36500,
	[14] = 50000,
	[15] = 68000,
	[16] = 92000,
	[17] = 124000,
	[18] = 165000,
	[19] = 215000,
	[20] = 275000,
	[21] = 345000,
	[22] = 430000,
	[23] = 530000,
	[24] = 650000,
	[25] = 790000,
	[26] = 955000,
	[27] = 1145000,
	[28] = 1365000,
	[29] = 1620000,
}

local TRACK_METADATA: { [string]: { Name: TrackName, Category: string, DisplayName: string, Description: string } } = {
	Engine = {
		Name = "Engine",
		Category = "VEHICLE",
		DisplayName = "V12 INTERCEPTOR ENGINE",
		Description = "Increases maximum vehicle top speed by +3% per level (up to +87% at Lv.30)",
	},
	Turbo = {
		Name = "Turbo",
		Category = "VEHICLE",
		DisplayName = "TWIN-SCROLL TURBO & COOLING",
		Description = "Boosts vehicle acceleration by +4% and weapon cooling rate by +3% per level",
	},
	Armor = {
		Name = "Armor",
		Category = "VEHICLE",
		DisplayName = "BALLISTIC CHASSIS PLATING",
		Description = "Increases max vehicle HP by +12% per level (up to +348% durability)",
	},
	Plow = {
		Name = "Plow",
		Category = "VEHICLE",
		DisplayName = "HYDRAULIC WRECKING PLOW",
		Description = "Adds +10% ram impact force per level and +1 Smash Tier at Lv.6 (+2 at Lv.18)",
	},
	Nitro = {
		Name = "Nitro",
		Category = "VEHICLE",
		DisplayName = "CRYO-PLASMA THRUSTERS",
		Description = "Increases nitro thrust, recharge speed, and evade dash mobility by +6% per level",
	},
	Tires = {
		Name = "Tires",
		Category = "VEHICLE",
		DisplayName = "STUDDED MAG-GRIP TIRES",
		Description = "Improves cornering bite, rain/snow traction, and drift control by +5% per level",
	},
	BountyMagnet = {
		Name = "BountyMagnet",
		Category = "VEHICLE",
		DisplayName = "SMASH & CRATE MAGNET",
		Description = "Increases prop smash payouts and Mystery Crate cash bonuses by +6% per level",
	},
	Rollcage = {
		Name = "Rollcage",
		Category = "VEHICLE",
		DisplayName = "GYRO IMPACT ROLLCAGE",
		Description = "Boosts collision defense and auto-righting recovery by +8% per level",
	},
	ExoShield = {
		Name = "ExoShield",
		Category = "DEFENDER",
		DisplayName = "EXO-SUIT ENERGY SHIELD",
		Description = "Adds +18 Max On-Foot Shield & +8% faster regen per level (up to +522 Shield!)",
	},
	WeaponOverclock = {
		Name = "WeaponOverclock",
		Category = "DEFENDER",
		DisplayName = "WEAPON OVERCLOCK CORE",
		Description = "Increases ALL 24 handheld & turret weapon damage by +8% per level (up to +232%!)",
	},
	RoofTurretCore = {
		Name = "RoofTurretCore",
		Category = "DEFENDER",
		DisplayName = "AUTO ROOF-TURRET AI",
		Description = "Adds +12% Roof Turret damage and +4m targeting range per level while driving!",
	},
	CoreExtractor = {
		Name = "CoreExtractor",
		Category = "DEFENDER",
		DisplayName = "XENO-CORE EXTRACTOR",
		Description = "Grants +10% Bonus Alien Cores & Invasion Wave Cash per level (up to +290%!)",
	},
	VestPlating = {
		Name = "VestPlating",
		Category = "DEFENDER",
		DisplayName = "NANO-CERAMIC VEST PLATING",
		Description = "+8 Max Shield & +1.5% Alien Damage Reduction per level",
	},
	DashThrusters = {
		Name = "DashThrusters",
		Category = "DEFENDER",
		DisplayName = "TACTICAL DASH MICRO-SERVOS",
		Description = "+1.5% Sprint/Dash Velocity & Faster Evade Cooldown per level",
	},
	WeakpointOptics = {
		Name = "WeakpointOptics",
		Category = "DEFENDER",
		DisplayName = "TARGET WEAKPOINT OPTICS",
		Description = "+3% Alien & Boss Weakpoint Critical Damage per level",
	},
	ReloadServos = {
		Name = "ReloadServos",
		Category = "DEFENDER",
		DisplayName = "RAPID CYCLING BOLT SERVOS",
		Description = "+1.2% Faster Weapon Fire & Reload Cycling per level",
	},
}

local TRACK_ALIASES: { [string]: TrackName } = {
	engine = "Engine",
	interceptorengine = "Engine",
	speed = "Engine",
	turbo = "Turbo",
	twinscroll = "Turbo",
	rapidcooling = "Turbo",
	rapidcoolingcapacitor = "Turbo",
	coolingcapacitor = "Turbo",
	firerate = "Turbo",
	accel = "Turbo",
	acceleration = "Turbo",
	armor = "Armor",
	defendershield = "Armor",
	defendershieldandarmor = "Armor",
	health = "Armor",
	hull = "Armor",
	plow = "Plow",
	wreckingplow = "Plow",
	wreckingball = "Plow",
	wrecking = "Plow",
	ram = "Plow",
	nitro = "Nitro",
	tacticalthrusters = "Nitro",
	thrusters = "Nitro",
	boost = "Nitro",
	tires = "Tires",
	allterraingrip = "Tires",
	tire = "Tires",
	grip = "Tires",
	wheels = "Tires",
	bountymagnet = "BountyMagnet",
	lootextractor = "BountyMagnet",
	cashmagnet = "BountyMagnet",
	magnet = "BountyMagnet",
	multiplier = "BountyMagnet",
	rollcage = "Rollcage",
	chassisimpactframe = "Rollcage",
	impactframe = "Rollcage",
	cage = "Rollcage",
	stability = "Rollcage",
	exoshield = "ExoShield",
	exosuitshield = "ExoShield",
	exosuitenergyshield = "ExoShield",
	energyshield = "ExoShield",
	shield = "ExoShield",
	weaponoverclock = "WeaponOverclock",
	weaponoverclockcore = "WeaponOverclock",
	overclock = "WeaponOverclock",
	weapondamage = "WeaponOverclock",
	roofturretcore = "RoofTurretCore",
	autoroofturretai = "RoofTurretCore",
	roofturretai = "RoofTurretCore",
	roofturret = "RoofTurretCore",
	turretcore = "RoofTurretCore",
	coreextractor = "CoreExtractor",
	xenocoreextractor = "CoreExtractor",
	alienextractor = "CoreExtractor",
	vestplating = "VestPlating",
	nanoceramicvestplating = "VestPlating",
	ceramicvestplating = "VestPlating",
	armorplating = "VestPlating",
	dashthrusters = "DashThrusters",
	tacticaldashmicroservos = "DashThrusters",
	dashmicroservos = "DashThrusters",
	dashservos = "DashThrusters",
	weakpointoptics = "WeakpointOptics",
	targetweakpointoptics = "WeakpointOptics",
	critoptics = "WeakpointOptics",
	weakpointcrit = "WeakpointOptics",
	reloadservos = "ReloadServos",
	rapidcyclingboltservos = "ReloadServos",
	boltservos = "ReloadServos",
	rapidreload = "ReloadServos",
}

local function getUpgradeCostForLevel(track: TrackName, currentLevel: number): number?
	if currentLevel >= MAX_UPGRADE_LEVEL then
		return nil
	end
	if GameConfig and type(GameConfig.Upgrades) == "table" then
		local tCfg = GameConfig.Upgrades[track]
		if type(tCfg) == "table" and type(tCfg.Costs) == "table" then
			local c = tonumber(tCfg.Costs[currentLevel])
			if c and c > 0 then
				return math.floor(c)
			end
		end
	end
	if GameConfig and type(GameConfig.GetUpgradeNextCost) == "function" then
		local ok, c = pcall(GameConfig.GetUpgradeNextCost, currentLevel)
		if ok and type(c) == "number" and c > 0 then
			return math.floor(c)
		end
	end
	return FALLBACK_UPGRADE_COSTS[currentLevel] or 95000
end

--------------------------------------------------------------------------------
-- 4. 6 Unlockable Demolition Gadgets (3 Active [Q] + 3 Passive Mods)
--------------------------------------------------------------------------------
export type GadgetSpec = {
	Id: string,
	Order: number,
	Slot: "Active" | "Passive",
	Keybind: string?,
	DisplayName: string,
	ShortName: string,
	Price: number,
	Cooldown: number?,
	Description: string,
}

local GADGET_ORDER: { string } = {
	"ShockwaveSlam",
	"EMPJammer",
	"RamJet",
	"LootMagnetPulse",
	"ChainDetonator",
	"SpikedDozerBlade",
}

local GADGET_CATALOG: { [string]: GadgetSpec } = {
	ShockwaveSlam = {
		Id = "ShockwaveSlam",
		Order = 1,
		Slot = "Active",
		Keybind = "Q",
		DisplayName = "Kinetic Shockwave Pulse",
		ShortName = "SHOCKWAVE",
		Price = 3500,
		Cooldown = 14,
		Description = "Emits a 36-stud shockwave shattering nearby props & knocking back patrol cars",
	},
	EMPJammer = {
		Id = "EMPJammer",
		Order = 2,
		Slot = "Active",
		Keybind = "Q",
		DisplayName = "Alien EMP Disruptor",
		ShortName = "EMP JAMMER",
		Price = 9000,
		Cooldown = 20,
		Description = "Stuns nearby Alien Monsters & UFOs for 6s with an EMP shockwave!",
	},
	RamJet = {
		Id = "RamJet",
		Order = 3,
		Slot = "Active",
		Keybind = "Q",
		DisplayName = "Supersonic Ram Thruster",
		ShortName = "RAM THRUSTER",
		Price = 22000,
		Cooldown = 12,
		Description = "Launches a supersonic forward ram burst that obliterates vehicles on impact",
	},
	LootMagnetPulse = {
		Id = "LootMagnetPulse",
		Order = 4,
		Slot = "Passive",
		Keybind = nil,
		DisplayName = "Mystery Crate Magnet",
		ShortName = "CRATE MAGNET",
		Price = 6500,
		Cooldown = nil,
		Description = "Auto-collects nearby Mystery Supply Crates & adds +20% Critical Smash chance",
	},
	ChainDetonator = {
		Id = "ChainDetonator",
		Order = 5,
		Slot = "Passive",
		Keybind = nil,
		DisplayName = "Explosive Wreck Detonator",
		ShortName = "DETONATOR",
		Price = 18000,
		Cooldown = nil,
		Description = "Wrecked vehicles trigger a secondary concussive blast damaging nearby targets",
	},
	SpikedDozerBlade = {
		Id = "SpikedDozerBlade",
		Order = 6,
		Slot = "Passive",
		Keybind = nil,
		DisplayName = "Siege Breaker Ram",
		ShortName = "SIEGE RAM",
		Price = 45000,
		Cooldown = nil,
		Description = "+35% damage against District Mega-Towers, Vaults & Police Enforcers",
	},
}

local GADGET_ALIASES: { [string]: string } = {
	shockwaveslam = "ShockwaveSlam",
	kineticshockwavepulse = "ShockwaveSlam",
	shockwavepulse = "ShockwaveSlam",
	shockwave = "ShockwaveSlam",
	empjammer = "EMPJammer",
	patrolempdisruptor = "EMPJammer",
	empdisruptor = "EMPJammer",
	emp = "EMPJammer",
	ramjet = "RamJet",
	supersonicramthruster = "RamJet",
	ramthruster = "RamJet",
	lootmagnetpulse = "LootMagnetPulse",
	mysterycratemagnet = "LootMagnetPulse",
	cratemagnet = "LootMagnetPulse",
	chaindetonator = "ChainDetonator",
	explosivewreckdetonator = "ChainDetonator",
	wreckdetonator = "ChainDetonator",
	spikeddozerblade = "SpikedDozerBlade",
	siegebreakerram = "SpikedDozerBlade",
	siegebreaker = "SpikedDozerBlade",
}

local function syncGadgetsFromGameConfig()
	if type(GameConfig) ~= "table" or type(GameConfig.Gadgets) ~= "table" then
		return
	end
	if type(GameConfig.GadgetOrder) == "table" and #GameConfig.GadgetOrder > 0 then
		GADGET_ORDER = {}
		for _, gid in ipairs(GameConfig.GadgetOrder) do
			if type(gid) == "string" then
				table.insert(GADGET_ORDER, gid)
			end
		end
	end
	for idx, gid in ipairs(GADGET_ORDER) do
		local g = GameConfig.Gadgets[gid]
		if type(g) == "table" then
			local slot: "Active" | "Passive" = if tostring(g.Slot) == "Passive" then "Passive" else "Active"
			GADGET_CATALOG[gid] = {
				Id = gid,
				Order = tonumber(g.Order) or idx,
				Slot = slot,
				Keybind = if type(g.Keybind) == "string" then g.Keybind else (if slot == "Active" then "Q" else nil),
				DisplayName = tostring(g.DisplayName or g.Name or gid),
				ShortName = tostring(g.ShortName or gid),
				Price = math.max(0, math.floor(tonumber(g.Price) or 0)),
				Cooldown = tonumber(g.Cooldown),
				Description = tostring(g.Description or ""),
			}
		end
	end
end
syncGadgetsFromGameConfig()

local function resolveGadgetId(rawId: any): string?
	if type(rawId) ~= "string" or rawId == "" then
		return nil
	end
	if GADGET_CATALOG[rawId] then
		return rawId
	end
	if GameConfig and type(GameConfig.GetGadget) == "function" then
		local ok, g = pcall(GameConfig.GetGadget, rawId)
		if ok and type(g) == "table" and type(g.Id) == "string" and GADGET_CATALOG[g.Id] then
			return g.Id
		end
	end
	local stripped = string.lower((string.gsub(rawId, "[^%w]", "")))
	return GADGET_ALIASES[stripped]
end

--------------------------------------------------------------------------------
-- 5. Shared Infrastructure Helpers (Bindables & Remotes)
--------------------------------------------------------------------------------
local function ensureFolder(parent: Instance, name: string): Folder
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

local function ensureBindableEvent(parent: Instance, name: string): BindableEvent
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("BindableEvent") then
		return existing
	end
	local ev = Instance.new("BindableEvent")
	ev.Name = name
	ev.Parent = parent
	return ev
end

local function ensureBindableFunction(parent: Instance, name: string): BindableFunction
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("BindableFunction") then
		return existing
	end
	local fn = Instance.new("BindableFunction")
	fn.Name = name
	fn.Parent = parent
	return fn
end

local function ensureRemoteEvent(parent: Instance, name: string): RemoteEvent
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	local re = Instance.new("RemoteEvent")
	re.Name = name
	re.Parent = parent
	return re
end

local function ensureRemoteFunction(parent: Instance, name: string): RemoteFunction
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("RemoteFunction") then
		return existing
	end
	local rf = Instance.new("RemoteFunction")
	rf.Name = name
	rf.Parent = parent
	return rf
end

local serverEventsFolder = ensureFolder(ServerStorage, "Events")
local sharedServerEventsFolder = ensureFolder(ServerStorage, "ServerEvents")
local remotesFolder = ensureFolder(ReplicatedStorage, "Remotes")

-- ServerStorage Bindables (Aligned with VehicleService, PlayerDataService & PoliceHeatService)
local SpendCashFunction = ensureBindableFunction(ServerStorage, "SpendCashFunction")
local AddCashEvent = ensureBindableEvent(ServerStorage, "AddCashEvent")
local BankHeatBountyEvent = ensureBindableEvent(ServerStorage, "BankHeatBountyEvent")
local UpdatePlayerDataEvent = ensureBindableEvent(ServerStorage, "UpdatePlayerDataEvent")
local SavePlayerDataEvent = ensureBindableEvent(ServerStorage, "SavePlayerDataEvent")
local PlayerDataLoadedEvent = ensureBindableEvent(ServerStorage, "PlayerDataLoadedEvent")
local GetPlayerDataFunction = ensureBindableFunction(ServerStorage, "GetPlayerDataFunction")
local FolderPlayerDataLoadedEvent = ensureBindableEvent(serverEventsFolder, "PlayerDataLoadedEvent")
local SpawnPlayerVehicleEvent = ensureBindableEvent(ServerStorage, "SpawnPlayerVehicleEvent")
local RepairPlayerVehicleEvent = ensureBindableEvent(ServerStorage, "RepairPlayerVehicleEvent")
local VehicleRepairedEvent = ensureBindableEvent(ServerStorage, "VehicleRepairedEvent")
local VehicleUpgradedEvent = ensureBindableEvent(ServerStorage, "VehicleUpgradedEvent")
local VehicleSpawnRequestEvent = ensureBindableEvent(ServerStorage, "VehicleSpawnRequestEvent")
local UnlockCustomizationBindable = ensureBindableEvent(ServerStorage, "UnlockVehicleCustomizationEvent")
local _AwardAlienCoresBindable = ensureBindableEvent(ServerStorage, "AwardAlienCoresBindable")
local AlienWeaponDamageBindable = ensureBindableEvent(ServerStorage, "AlienWeaponDamageBindable")
local RoamingAlienDamageBindable = ensureBindableEvent(ServerStorage, "RoamingAlienDamageBindable")

ensureBindableEvent(serverEventsFolder, "SpawnPlayerVehicleEvent")
ensureBindableEvent(serverEventsFolder, "RepairPlayerVehicleEvent")
ensureBindableEvent(serverEventsFolder, "VehicleRepairedEvent")
ensureBindableEvent(serverEventsFolder, "VehicleUpgradedEvent")
ensureBindableEvent(serverEventsFolder, "BankHeatBountyEvent")
ensureBindableEvent(serverEventsFolder, "AddCashEvent")
local PlayerEnteredSafeBayEvent = ensureBindableEvent(sharedServerEventsFolder, "PlayerEnteredSafeBay")
local Mission1ChestOpenedEvent = ensureBindableEvent(sharedServerEventsFolder, "Mission1ChestOpened")
local Mission1Step3CompletedEvent = ensureBindableEvent(sharedServerEventsFolder, "Mission1Step3Completed")

-- Client Remotes
local GetGarageDataFunction = ensureRemoteFunction(remotesFolder, "GetGarageData")
local BuyUpgradeRemote = ensureRemoteEvent(remotesFolder, "BuyUpgrade")
local UpgradeVehicleRemote = ensureRemoteEvent(remotesFolder, "UpgradeVehicle")
local PurchaseUpgradeFunction = ensureRemoteFunction(remotesFolder, "PurchaseUpgrade")
local PurchaseOrEquipGadgetFunction = ensureRemoteFunction(remotesFolder, "PurchaseOrEquipGadget")
local QuickUnlockNextVehicleFunction = ensureRemoteFunction(remotesFolder, "QuickUnlockNextVehicle")
local UnlockVehicleRemote = ensureRemoteEvent(remotesFolder, "UnlockVehicle")
local PurchaseVehicleRemote = ensureRemoteEvent(remotesFolder, "PurchaseVehicle")
local EquipVehicleRemote = ensureRemoteEvent(remotesFolder, "EquipVehicle")
local SelectVehicleRemote = ensureRemoteEvent(remotesFolder, "SelectVehicle")
local SelectPaintRemote = ensureRemoteEvent(remotesFolder, "SelectPaint")
local CustomizeVehicleFunction = ensureRemoteFunction(remotesFolder, "CustomizeVehicle")
local RepairVehicleRemote = ensureRemoteEvent(remotesFolder, "RepairVehicle")
local GarageActionRemote = ensureRemoteEvent(remotesFolder, "GarageAction")
local SpeedShopActionRemote = ensureRemoteEvent(remotesFolder, "SpeedShopAction")
local SpeedShopToggleRemote = ensureRemoteEvent(remotesFolder, "SpeedShopToggle")
local GarageNotificationRemote = ensureRemoteEvent(remotesFolder, "GarageNotification")
local NotificationRemote = ensureRemoteEvent(remotesFolder, "Notification")
local StyleCalloutRemote = ensureRemoteEvent(remotesFolder, "StyleCallout")
local SpawnCoinBurstFXRemote = ensureRemoteEvent(remotesFolder, "SpawnCoinBurstFX")
local VehicleEnteredRemote = ensureRemoteEvent(remotesFolder, "VehicleEntered")
local FirePlayerWeaponRemote = ensureRemoteEvent(remotesFolder, "FirePlayerWeapon")
local WeaponFXBroadcastRemote = ensureRemoteEvent(remotesFolder, "WeaponFXBroadcast")
local PurchaseOrEquipWeaponFunction = ensureRemoteFunction(remotesFolder, "PurchaseOrEquipWeapon")
local PurchaseOrEquipArmorVestFunction = ensureRemoteFunction(remotesFolder, "PurchaseOrEquipArmorVest")
local GetWeaponLoadoutFunction = ensureRemoteFunction(remotesFolder, "GetWeaponLoadout")

local RootGarageRemote = ensureRemoteEvent(ReplicatedStorage, "GarageEvent")
local RootSpeedShopRemote = ensureRemoteEvent(ReplicatedStorage, "SpeedShopEvent")
local RootMechanicRemote = ensureRemoteEvent(ReplicatedStorage, "MechanicRepairEvent")

--------------------------------------------------------------------------------
-- 6. Unlocked Sets & Persistence Helpers
--------------------------------------------------------------------------------
local function resolveTrackName(rawTrack: any): TrackName?
	if type(rawTrack) ~= "string" or rawTrack == "" then
		return nil
	end
	if GameConfig and type(GameConfig.NormalizeUpgradeTrack) == "function" then
		local ok, norm = pcall(GameConfig.NormalizeUpgradeTrack, rawTrack)
		if ok and type(norm) == "string" and TRACK_METADATA[norm] then
			return norm :: TrackName
		end
	end
	local key = string.lower((string.gsub(rawTrack, "[^%w]", "")))
	return TRACK_ALIASES[key]
end

local function decodeStringOrNumberSet(rawJson: any, defaults: { [string]: boolean }): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for k, v in pairs(defaults) do
		if v then
			out[k] = true
		end
	end
	if type(rawJson) == "string" and rawJson ~= "" then
		local ok, decoded = pcall(HttpService.JSONDecode, HttpService, rawJson)
		if ok and type(decoded) == "table" then
			for k, v in pairs(decoded) do
				if type(k) == "number" and (type(v) == "string" or type(v) == "number") then
					out[tostring(v)] = true
				elseif (type(k) == "string" or type(k) == "number") and v == true then
					out[tostring(k)] = true
				end
			end
		end
	end
	return out
end

local function encodeSetToJsonList(setMap: { [string]: boolean }): string
	local numList: { number } = {}
	local strList: { string } = {}
	local allNumeric = true
	for k, isOn in pairs(setMap) do
		if isOn then
			local asNum = tonumber(k)
			if asNum ~= nil and tostring(math.floor(asNum)) == tostring(k) then
				table.insert(numList, math.floor(asNum))
			else
				allNumeric = false
			end
			table.insert(strList, tostring(k))
		end
	end
	if allNumeric and #numList > 0 then
		table.sort(numList)
		local okN, encN = pcall(HttpService.JSONEncode, HttpService, numList)
		return if okN then encN else "[]"
	end
	table.sort(strList)
	local ok, enc = pcall(HttpService.JSONEncode, HttpService, strList)
	return if ok then enc else "[]"
end

local function getDefaultPaintUnlocks(): { [string]: boolean }
	local map: { [string]: boolean } = {
		["1"] = true,
		["2"] = true,
		["3"] = true,
	}
	for idx, entry in pairs(PAINT_PALETTE) do
		if idx <= 3 or entry.Price <= 0 then
			map[tostring(idx)] = true
		end
	end
	return map
end

local function getUnlockedPaints(player: Player): { [string]: boolean }
	local defaults = getDefaultPaintUnlocks()
	local map = decodeStringOrNumberSet(player:GetAttribute("UnlockedPaintsJson") or player:GetAttribute("UnlockedPaints"), defaults)
	map["1"] = true
	map["2"] = true
	map["3"] = true
	if player:GetAttribute("GoldenBulldozerUnlocked") == true or player:GetAttribute("Pass_GoldenBulldozerPass") == true then
		map[tostring(GOLD_PAINT_INDEX)] = true
	end
	return map
end

local function getUnlockedFinishes(player: Player): { [string]: boolean }
	local defaults: { [string]: boolean } = { Metallic = true }
	for id, entry in pairs(FINISH_PALETTE) do
		if entry.Price <= 0 then
			defaults[id] = true
		end
	end
	local map = decodeStringOrNumberSet(player:GetAttribute("UnlockedFinishesJson") or player:GetAttribute("UnlockedFinishes"), defaults)
	for _, fid in ipairs(FINISH_ORDER) do
		if player:GetAttribute("UnlockedFinish_" .. fid) == true then
			map[fid] = true
		end
	end
	if player:GetAttribute("TutorialComplete") == true
		or player:GetAttribute("TutorialCompleted") == true
		or (tonumber(player:GetAttribute("MissionsCompleted")) or 0) >= 1
	then
		map.Gloss = true
	end
	return map
end

local function getUnlockedRims(player: Player): { [string]: boolean }
	local defaults: { [string]: boolean } = { ["1"] = true }
	for idx, entry in pairs(RIM_PALETTE) do
		if entry.Price <= 0 then
			defaults[tostring(idx)] = true
		end
	end
	return decodeStringOrNumberSet(player:GetAttribute("UnlockedRimsJson") or player:GetAttribute("UnlockedRims"), defaults)
end

local function getUnlockedUnderglows(player: Player): { [string]: boolean }
	local defaults: { [string]: boolean } = { ["0"] = true }
	for idx, entry in pairs(UNDERGLOW_PALETTE) do
		if entry.Price <= 0 then
			defaults[tostring(idx)] = true
		end
	end
	return decodeStringOrNumberSet(player:GetAttribute("UnlockedUnderglowsJson") or player:GetAttribute("UnlockedUnderglows"), defaults)
end

local function getUnlockedGadgets(player: Player): { [string]: boolean }
	local defaults: { [string]: boolean } = {}
	for gid, spec in pairs(GADGET_CATALOG) do
		if spec.Price <= 0 then
			defaults[gid] = true
		end
	end
	local raw = decodeStringOrNumberSet(
		player:GetAttribute("UnlockedGadgetsJson")
			or player:GetAttribute("UnlockedGadgets")
			or player:GetAttribute("OwnedGadgetsJson")
			or player:GetAttribute("OwnedGadgets"),
		defaults
	)
	local clean: { [string]: boolean } = {}
	for k, isOn in pairs(raw) do
		if isOn then
			local resolved = resolveGadgetId(k)
			if resolved then
				clean[resolved] = true
			end
		end
	end
	for _, gid in ipairs(GADGET_ORDER) do
		if player:GetAttribute("UnlockedGadget_" .. gid) == true then
			clean[gid] = true
		end
	end
	return clean
end

local function setSyncedUnlockAttribute(player: Player, baseName: string, map: { [string]: boolean })
	local encoded = encodeSetToJsonList(map)
	player:SetAttribute(baseName, encoded)
	player:SetAttribute(baseName .. "Json", encoded)
	if baseName == "UnlockedGadgets" then
		player:SetAttribute("OwnedGadgets", encoded)
		player:SetAttribute("OwnedGadgetsJson", encoded)
		for _, gid in ipairs(GADGET_ORDER) do
			player:SetAttribute("UnlockedGadget_" .. gid, map[gid] == true)
		end
	end
end

type PerVehicleCustomization = {
	Paint: number,
	Finish: string,
	Rims: number,
	Underglow: number,
}
local playerVehicleCustomizations: { [number]: { [string]: PerVehicleCustomization } } = {}

local function getOrInitPlayerVehicleCustomizations(player: Player): { [string]: PerVehicleCustomization }
	local map = playerVehicleCustomizations[player.UserId]
	if not map then
		map = {}
		local rawJson = player:GetAttribute("VehicleCustomizationsJson")
		if type(rawJson) == "string" and rawJson ~= "" then
			local ok, decoded = pcall(HttpService.JSONDecode, HttpService, rawJson)
			if ok and type(decoded) == "table" then
				for rawVid, entry in pairs(decoded) do
					if type(rawVid) == "string" and type(entry) == "table" then
						local vid = normalizeVehicleId(rawVid)
						if vid then
							map[vid] = {
								Paint = math.clamp(math.floor(tonumber(entry.Paint or entry.PaintIndex) or 1), 1, MAX_PAINT_INDEX),
								Finish = if type(entry.Finish) == "string" and FINISH_PALETTE[entry.Finish] then entry.Finish else "Metallic",
								Rims = math.clamp(math.floor(tonumber(entry.Rims or entry.RimIndex) or 1), 1, MAX_RIM_INDEX),
								Underglow = math.clamp(math.floor(tonumber(entry.Underglow or entry.UnderglowIndex) or 0), 0, MAX_UNDERGLOW_INDEX),
							}
						end
					end
				end
			end
		end
		playerVehicleCustomizations[player.UserId] = map
	end
	return map
end

local function getUnlockedVehiclesMap(player: Player): { [string]: boolean }
	local unlocked: { [string]: boolean } = {
		Compact = true,
	}
	for _, rawJson in ipairs({
		player:GetAttribute("UnlockedVehicles"),
		player:GetAttribute("UnlockedVehiclesJson"),
		player:GetAttribute("OwnedVehicles"),
		player:GetAttribute("OwnedVehiclesJson"),
	}) do
		if type(rawJson) == "string" and rawJson ~= "" then
			local ok, decoded = pcall(HttpService.JSONDecode, HttpService, rawJson)
			if ok and type(decoded) == "table" then
				for k, v in pairs(decoded) do
					local candidate = if type(k) == "number" and type(v) == "string"
						then v
						elseif type(k) == "string" and v == true then k
						else nil
					if candidate then
						local norm = normalizeVehicleId(candidate)
						if norm then
							if candidate == "sports" and player:GetAttribute("Unlocked_Sports") ~= true then
								-- ignore unpurchased legacy lowercase default
							else
								unlocked[norm] = true
							end
						end
					end
				end
			end
		end
	end
	for _, vid in ipairs(ALL_VEHICLE_ORDER) do
		if player:GetAttribute("Unlocked_" .. vid) == true
			or player:GetAttribute("Owned_" .. vid) == true
			or player:GetAttribute("MilestoneUnlocked_" .. vid) == true
			or player:GetAttribute("StoryUnlocked_" .. vid) == true
		then
			unlocked[vid] = true
		end
		local spec = VEHICLE_CATALOG[vid]
		if spec then
			if type(spec.GamePassKey) == "string" and spec.GamePassKey ~= "" then
				if player:GetAttribute("Pass_" .. spec.GamePassKey) == true or player:GetAttribute(spec.GamePassKey) == true then
					unlocked[vid] = true
				end
			end
			if type(spec.ProductKey) == "string" and spec.ProductKey ~= "" then
				if player:GetAttribute("Pass_" .. spec.ProductKey) == true or player:GetAttribute(spec.ProductKey) == true then
					unlocked[vid] = true
				end
			end
			if type(spec.StoryArcUnlock) == "string" and spec.StoryArcUnlock ~= "" then
				local arc = spec.StoryArcUnlock
				if player:GetAttribute("StoryArcCompleted_" .. arc) == true
					or player:GetAttribute("CompletedStoryArc_" .. arc) == true
					or player:GetAttribute("SideStoryCompleted_" .. arc) == true
				then
					unlocked[vid] = true
				end
			end
		end
	end
	if player:GetAttribute("Pass_ExoticCyberHover") == true or player:GetAttribute("ExoticCyberHover") == true then
		unlocked.CyberHover = true
	end
	if player:GetAttribute("Pass_ExoticPhantomBuggy") == true or player:GetAttribute("ExoticPhantomBuggy") == true then
		unlocked.PhantomBuggy = true
	end
	if player:GetAttribute("Pass_ExoticGoldenDozer") == true or player:GetAttribute("ExoticGoldenDozer") == true then
		unlocked.GoldenDozer = true
	end
	if player:GetAttribute("Pass_ExoticAlienMechAPC") == true or player:GetAttribute("ExoticAlienMechAPC") == true then
		unlocked.AlienMechAPC = true
	end
	if player:GetAttribute("Pass_NebulaHypercar") == true or player:GetAttribute("NebulaHypercar") == true then
		unlocked.NebulaHypercar = true
	end
	if player:GetAttribute("Pass_OverlordCrawler") == true or player:GetAttribute("OverlordCrawler") == true then
		unlocked.OverlordCrawler = true
	end
	if player:GetAttribute("GoldenBulldozerUnlocked") == true or player:GetAttribute("Pass_GoldenBulldozerPass") == true then
		unlocked.Bulldozer = true
	end
	return unlocked
end

local function setUnlockedVehiclesMap(player: Player, unlocked: { [string]: boolean })
	unlocked.Compact = true
	local orderedList: { string } = {}
	for _, vid in ipairs(ALL_VEHICLE_ORDER) do
		local isOwned = unlocked[vid] == true
		player:SetAttribute("Unlocked_" .. vid, isOwned)
		player:SetAttribute("Owned_" .. vid, isOwned)
		if isOwned then
			table.insert(orderedList, vid)
		end
	end
	local ok, encoded = pcall(HttpService.JSONEncode, HttpService, orderedList)
	if ok then
		player:SetAttribute("UnlockedVehicles", encoded)
		player:SetAttribute("UnlockedVehiclesJson", encoded)
		player:SetAttribute("OwnedVehicles", encoded)
		player:SetAttribute("OwnedVehiclesJson", encoded)
	end
end

local function getTrackLevel(player: Player, track: TrackName): number
	local raw = player:GetAttribute("Upgrade_" .. track)
	if raw == nil then
		raw = player:GetAttribute(track .. "Level")
	end
	if track == "BountyMagnet" and raw == nil then
		raw = player:GetAttribute("Upgrade_Magnet")
			or player:GetAttribute("MagnetLevel")
			or player:GetAttribute("Upgrade_CashMagnet")
			or player:GetAttribute("CashMagnetLevel")
	end
	local n = tonumber(raw)
	if not n then
		return 1
	end
	return math.clamp(math.floor(n), 1, MAX_UPGRADE_LEVEL)
end

local function getPlayerPaintIndex(player: Player): number
	local raw = tonumber(player:GetAttribute("VehiclePaintIndex") or player:GetAttribute("SelectedPaint"))
	if not raw or raw < 1 then
		return 1
	end
	return math.clamp(math.floor(raw), 1, MAX_PAINT_INDEX)
end

local function getPlayerFinishId(player: Player): string
	local raw = tostring(player:GetAttribute("VehicleFinish") or "Metallic")
	if FINISH_PALETTE[raw] then
		return raw
	end
	for _, fid in ipairs(FINISH_ORDER) do
		if string.lower(fid) == string.lower(raw) then
			return fid
		end
	end
	return "Metallic"
end

local function getPlayerRimIndex(player: Player): number
	local raw = tonumber(player:GetAttribute("VehicleRimIndex")) or 1
	return math.clamp(math.floor(raw), 1, MAX_RIM_INDEX)
end

local function getPlayerUnderglowIndex(player: Player): number
	local raw = tonumber(player:GetAttribute("VehicleUnderglowIndex")) or 0
	return math.clamp(math.floor(raw), 0, MAX_UNDERGLOW_INDEX)
end

local function getEquippedActiveGadget(player: Player): string
	local raw = tostring(player:GetAttribute("EquippedActiveGadget") or player:GetAttribute("ActiveGadget") or "")
	local resolved = resolveGadgetId(raw)
	if resolved and GADGET_CATALOG[resolved] and GADGET_CATALOG[resolved].Slot == "Active" then
		local unlocked = getUnlockedGadgets(player)
		if unlocked[resolved] then
			return resolved
		end
	end
	return ""
end

local function getEquippedPassiveGadget(player: Player): string
	local raw = tostring(player:GetAttribute("EquippedPassiveGadget") or player:GetAttribute("EquippedPassiveMod") or player:GetAttribute("PassiveGadget") or "")
	local resolved = resolveGadgetId(raw)
	if resolved and GADGET_CATALOG[resolved] and GADGET_CATALOG[resolved].Slot == "Passive" then
		local unlocked = getUnlockedGadgets(player)
		if unlocked[resolved] then
			return resolved
		end
	end
	return ""
end

--------------------------------------------------------------------------------
-- 7. Live Active Vehicle Lookup & Instant In-Place Customization Application
--------------------------------------------------------------------------------
local function findPlayerVehicleModel(player: Player): Model?
	local char = player.Character
	if char then
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and hum.SeatPart then
			local seatModel = hum.SeatPart:FindFirstAncestorOfClass("Model")
			if seatModel then
				return seatModel
			end
		end
	end

	for _, fName in ipairs({ "Vehicles", "PlayerVehicles" }) do
		local folder = Workspace:FindFirstChild(fName)
		if folder then
			for _, child in ipairs(folder:GetChildren()) do
				if child:IsA("Model")
					and child:GetAttribute("IsShowcaseDisplay") ~= true
					and (child:GetAttribute("OwnerUserId") == player.UserId or child:GetAttribute("Owner") == player.Name)
				then
					return child
				end
			end
		end
	end
	return nil
end

local FALLBACK_SMASH_TIER_COLORS: { [number]: Color3 } = {
	[1] = Color3.fromRGB(72, 214, 98),
	[2] = Color3.fromRGB(56, 188, 245),
	[3] = Color3.fromRGB(245, 184, 46),
	[4] = Color3.fromRGB(245, 112, 42),
	[5] = Color3.fromRGB(178, 84, 245),
	[6] = Color3.fromRGB(238, 52, 92),
}

local function getSmashTierColor(tier: number): Color3
	local clamped = math.clamp(math.floor(tonumber(tier) or 1), 1, 6)
	if GameConfig then
		if type(GameConfig.GetSmashTierColor) == "function" then
			local ok, col = pcall(GameConfig.GetSmashTierColor, clamped)
			if ok and typeof(col) == "Color3" then
				return col
			end
		end
		if type(GameConfig.SmashTierVisuals) == "table" then
			local entry = GameConfig.SmashTierVisuals[clamped]
			if type(entry) == "table" and typeof(entry.Color) == "Color3" then
				return entry.Color
			end
		end
	end
	return FALLBACK_SMASH_TIER_COLORS[clamped] or FALLBACK_SMASH_TIER_COLORS[1]
end

local NEON_TRIM_PART_NAMES: { [string]: boolean } = {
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

local function scale10To5VisualTier(lvl10: number): number
	if lvl10 <= 1 then
		return 1
	end
	return math.clamp(1 + math.ceil(((lvl10 - 1) / math.max(1, MAX_UPGRADE_LEVEL - 1)) * 4), 2, 5)
end

local attachLiveExoticVehicleKitIfNeeded: (player: Player, model: Model) -> ()
local applyLiveCustomizationToVehicle: (player: Player, model: Model, onlyUpgradeTrack: string?) -> ()
do
	type GarageCachedVehicleParts = {
		ChildCount: number,
		BodyPaintParts: { BasePart },
		RimParts: { BasePart },
		NeonTrimParts: { BasePart },
	}

	local garageVehiclePartCache: { [Model]: GarageCachedVehicleParts } = setmetatable({} :: any, { __mode = "k" })

	local function getCachedGarageVehicleParts(model: Model): GarageCachedVehicleParts
		local childCount = #model:GetChildren()
		local cached = garageVehiclePartCache[model]
		if cached and cached.ChildCount == childCount then
			return cached
		end

		local bodyPaintParts: { BasePart } = {}
		local rimParts: { BasePart } = {}
		local neonTrimParts: { BasePart } = {}
		for _, desc in ipairs(model:GetDescendants()) do
			if desc:IsA("BasePart") then
				local pName = desc.Name
				if desc:GetAttribute("BodyPaint") == true then
					table.insert(bodyPaintParts, desc)
				elseif string.find(pName, "_Rim", 1, true) or string.find(pName, "_Spoke", 1, true) or pName == "SpareTireHub" then
					table.insert(rimParts, desc)
				elseif NEON_TRIM_PART_NAMES[pName] or desc:GetAttribute("NeonTrimCandidate") == true then
					table.insert(neonTrimParts, desc)
				end
			end
		end

		local entry: GarageCachedVehicleParts = {
			ChildCount = childCount,
			BodyPaintParts = bodyPaintParts,
			RimParts = rimParts,
			NeonTrimParts = neonTrimParts,
		}
		garageVehiclePartCache[model] = entry
		return entry
	end

	local VISUAL_VEHICLE_UPGRADE_TRACKS: { [string]: boolean } = {
		Engine = true,
		Turbo = true,
		Armor = true,
		Rollcage = true,
		Nitro = true,
		Plow = true,
		BountyMagnet = true,
	}

	attachLiveExoticVehicleKitIfNeeded = function(player: Player, model: Model)
	local equippedId = normalizeVehicleId(player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle")) or "Compact"
	local spec = VEHICLE_CATALOG[equippedId]
	local existingKit = model:FindFirstChild("WODExoticCombatKit")
	if not spec or spec.IsRobuxExotic ~= true then
		if existingKit then
			existingKit:Destroy()
		end
		return
	end
	-- If VehicleCatalog already has native Archetypes[equippedId] and built it natively, skip fallback kit
	if VehicleCatalog and type(VehicleCatalog.Archetypes) == "table" and VehicleCatalog.Archetypes[equippedId] ~= nil and model:GetAttribute("VehicleType") == equippedId then
		return
	end
	if existingKit and existingKit:GetAttribute("ExoticId") == equippedId then
		return
	end
	if existingKit then
		existingKit:Destroy()
	end

	local chassis = model.PrimaryPart or (model:FindFirstChild("Chassis") :: BasePart?)
	if not chassis then
		return
	end

	local kit = Instance.new("Model")
	kit.Name = "WODExoticCombatKit"
	kit:SetAttribute("ExoticId", equippedId)
	kit.Parent = model

	local groupName = tostring(model:GetAttribute("CollisionGroupName") or "")
	local function addWeldedExoticPart(name: string, size: Vector3, offsetCF: CFrame, col: Color3, mat: Enum.Material, refl: number?, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name = name
		if shape then
			p.Shape = shape
		end
		p.Size = size
		p.Color = col
		p.Material = mat
		p.Reflectance = refl or 0.1
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.CastShadow = false
		if groupName ~= "" then
			pcall(function()
				p.CollisionGroup = groupName
			end)
		end
		p.CFrame = chassis.CFrame * offsetCF
		p.Parent = kit
		local w = Instance.new("WeldConstraint")
		w.Part0 = chassis
		w.Part1 = p
		w.Parent = p
		return p
	end

	local cSize = chassis.Size
	if equippedId == "CyberHover" then
		for _, side in ipairs({ -1, 1 }) do
			for _, zSign in ipairs({ -1, 1 }) do
				addWeldedExoticPart(
					"MagLevHoverPod",
					Vector3.new(0.45, 1.85, 1.85),
					CFrame.new(side * (cSize.X * 0.54), -cSize.Y * 0.25, zSign * (cSize.Z * 0.34)) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(45, 232, 255),
					Enum.Material.Neon,
					0,
					Enum.PartType.Cylinder
				)
			end
			addWeldedExoticPart(
				"CyberAeroStrake",
				Vector3.new(0.32, 0.42, cSize.Z * 0.84),
				CFrame.new(side * (cSize.X * 0.52), 0.18, 0),
				Color3.fromRGB(22, 34, 52),
				Enum.Material.Metal,
				0.28
			)
		end
	elseif equippedId == "PhantomBuggy" then
		for _, side in ipairs({ -1, 1 }) do
			addWeldedExoticPart(
				"StealthEmpBlade",
				Vector3.new(0.18, 0.65, cSize.Z * 0.72),
				CFrame.new(side * (cSize.X * 0.50), 0.55, 0.3) * CFrame.Angles(0, 0, math.rad(side * -18)),
				Color3.fromRGB(168, 72, 255),
				Enum.Material.Neon,
				0
			)
		end
		addWeldedExoticPart(
			"PhantomBullbar",
			Vector3.new(cSize.X * 0.92, 0.52, 0.85),
			CFrame.new(0, -0.05, -(cSize.Z * 0.52)),
			Color3.fromRGB(24, 26, 36),
			Enum.Material.Metal,
			0.18
		)
	elseif equippedId == "GoldenDozer" then
		local cachedParts = getCachedGarageVehicleParts(model)
		for _, desc in ipairs(cachedParts.BodyPaintParts) do
			if desc.Parent then
				desc.Color = Color3.fromRGB(255, 205, 46)
				desc.Material = Enum.Material.Metal
				desc.Reflectance = 0.38
			end
		end
		addWeldedExoticPart(
			"Sovereign24KCrusherBlade",
			Vector3.new(cSize.X * 1.18, 2.35, 0.85),
			CFrame.new(0, 0.15, -(cSize.Z * 0.55)),
			Color3.fromRGB(255, 205, 46),
			Enum.Material.Metal,
			0.40
		)
	elseif equippedId == "AlienMechAPC" then
		local templates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
		local apcTpl = if templates then templates:FindFirstChild("CarBody_AlienMechAPC") else nil
		if apcTpl and apcTpl:IsA("BasePart") then
			local hull = apcTpl:Clone()
			hull.Name = "XenoDreadnoughtHullMesh"
			hull.Anchored = false
			hull.CanCollide = false
			hull.CanQuery = false
			hull.CanTouch = false
			hull.Massless = true
			hull.CFrame = chassis.CFrame * CFrame.new(0, 1.35, 0)
			hull.Parent = kit
			local hw = Instance.new("WeldConstraint")
			hw.Part0 = chassis
			hw.Part1 = hull
			hw.Parent = hull
		end
		for _, side in ipairs({ -1, 1 }) do
			addWeldedExoticPart(
				"XenoReactorSpine",
				Vector3.new(0.28, 0.36, cSize.Z * 0.78),
				CFrame.new(side * (cSize.X * 0.50), 1.05, 0),
				Color3.fromRGB(72, 255, 196),
				Enum.Material.Neon,
				0
			)
		end
	end
end

local function refreshVehicleVisualUpgradesOnly(player: Player, model: Model)
	if not model or not model.Parent then
		return
	end
	if not (VehicleCatalog and type(VehicleCatalog.AttachVisualUpgrades) == "function") then
		return
	end

	local finishId = getPlayerFinishId(player)
	local rimIdx = getPlayerRimIndex(player)
	local glowIdx = getPlayerUnderglowIndex(player)
	local finishEntry = FINISH_PALETTE[finishId] or FINISH_PALETTE.Metallic
	local rimEntry = RIM_PALETTE[rimIdx] or RIM_PALETTE[1]
	local glowEntry = UNDERGLOW_PALETTE[glowIdx] or UNDERGLOW_PALETTE[0]
	local neonTrimColor = if glowEntry.Enabled
		then glowEntry.Color
		elseif rimEntry.Material == Enum.Material.Neon then rimEntry.Color
		else Color3.fromRGB(45, 228, 255)

	local engVis = scale10To5VisualTier(math.max(getTrackLevel(player, "Engine"), getTrackLevel(player, "Turbo")))
	local armVis = scale10To5VisualTier(math.max(getTrackLevel(player, "Armor"), getTrackLevel(player, "Rollcage")))
	local nitVis = scale10To5VisualTier(getTrackLevel(player, "Nitro"))
	local plwVis = scale10To5VisualTier(getTrackLevel(player, "Plow"))
	local magVis = scale10To5VisualTier(getTrackLevel(player, "BountyMagnet"))
	local vType = tostring(model:GetAttribute("VehicleType") or "")
	if (vType == "Bulldozer" or vType == "ApexLeviathan" or vType == "GoldenDozer") and plwVis < 3 then
		plwVis = 3
	end

	local accentOpt: Color3? = if finishEntry.NeonTrim then neonTrimColor else nil
	local accentSig = if accentOpt
		then string.format("%d_%d_%d", math.round(accentOpt.R * 255), math.round(accentOpt.G * 255), math.round(accentOpt.B * 255))
		else "none"
	local visSig = string.format("%d|%d|%d|%d|%d|%s", engVis, armVis, nitVis, plwVis, magVis, accentSig)
	if model:GetAttribute("_GarageVisUpgSig") == visSig then
		return
	end

	pcall(VehicleCatalog.AttachVisualUpgrades, model, {
		Engine = engVis,
		Armor = armVis,
		Nitro = nitVis,
		Plow = plwVis,
		Magnet = magVis,
		AccentColor = accentOpt,
	})
	model:SetAttribute("_GarageVisUpgSig", visSig)
end

	applyLiveCustomizationToVehicle = function(player: Player, model: Model, onlyUpgradeTrack: string?)
		if not model or not model.Parent then
			return
		end

		if onlyUpgradeTrack ~= nil then
			if VISUAL_VEHICLE_UPGRADE_TRACKS[onlyUpgradeTrack] then
				refreshVehicleVisualUpgradesOnly(player, model)
			elseif onlyUpgradeTrack == "RoofTurretCore" then
				local attachFn = (shared :: any)._attachWoDRoofTurret
				if type(attachFn) == "function" then
					attachFn(player, model)
				end
			end
			return
		end

	local paintIdx = getPlayerPaintIndex(player)
	local finishId = getPlayerFinishId(player)
	local rimIdx = getPlayerRimIndex(player)
	local glowIdx = getPlayerUnderglowIndex(player)

	local paintEntry = PAINT_PALETTE[paintIdx] or PAINT_PALETTE[1]
	local finishEntry = FINISH_PALETTE[finishId] or FINISH_PALETTE.Metallic
	local rimEntry = RIM_PALETTE[rimIdx] or RIM_PALETTE[1]
	local glowEntry = UNDERGLOW_PALETTE[glowIdx] or UNDERGLOW_PALETTE[0]

	model:SetAttribute("VehiclePaintIndex", paintIdx)
	model:SetAttribute("VehicleFinish", finishId)
	model:SetAttribute("VehicleRimIndex", rimIdx)
	model:SetAttribute("VehicleUnderglowIndex", glowIdx)
	model:SetAttribute("EquippedActiveGadget", getEquippedActiveGadget(player))
	model:SetAttribute("EquippedPassiveGadget", getEquippedPassiveGadget(player))

	local neonTrimColor = if glowEntry.Enabled
		then glowEntry.Color
		elseif rimEntry.Material == Enum.Material.Neon then rimEntry.Color
		else Color3.fromRGB(45, 228, 255)

	local hasRebirthOverride = (tonumber(player:GetAttribute("RebirthCount")) or 0) >= 1
	local custSig = string.format("%d|%s|%d|%d|%d", paintIdx, finishId, rimIdx, glowIdx, if hasRebirthOverride then 1 else 0)
	if model:GetAttribute("_GarageCustSig") ~= custSig then
		local appliedViaCatalog = false
		if VehicleCatalog and type(VehicleCatalog.ApplyCustomization) == "function" then
			local ok = pcall(VehicleCatalog.ApplyCustomization, model, {
				PaintIndex = paintIdx,
				PrimaryColor = paintEntry.Color,
				PaintColor = paintEntry.Color,
				Finish = finishId,
				RimIndex = rimIdx,
				UnderglowIndex = glowIdx,
			})
			appliedViaCatalog = ok
		end

		-- Refresh cached part buckets if ApplyCustomization mounted/removed roof or rim kits
		garageVehiclePartCache[model] = nil
		local cachedParts = getCachedGarageVehicleParts(model)

		-- Deterministic part-level sync ensures MatteArmor, Rims 5..6, and Underglow 5 always apply cleanly without repeated GetDescendants scans
		if not hasRebirthOverride then
			for _, desc in ipairs(cachedParts.BodyPaintParts) do
				if desc.Parent and desc:GetAttribute("RebirthGoldApplied") ~= true then
					if Palette and type(Palette.applyVehicleFinish) == "function" then
						Palette.applyVehicleFinish(desc, paintEntry.Color, finishId)
					else
						desc.Color = paintEntry.Color
						desc.Material = finishEntry.Material
						desc.Reflectance = finishEntry.Reflectance
					end
				end
			end
		end

		for _, desc in ipairs(cachedParts.RimParts) do
			if desc.Parent then
				desc.Color = rimEntry.Color
				desc.Material = rimEntry.Material
				desc.Reflectance = rimEntry.Reflectance
			end
		end

		for _, desc in ipairs(cachedParts.NeonTrimParts) do
			if desc.Parent then
				if finishEntry.NeonTrim then
					if desc:GetAttribute("OrigTrimColor") == nil then
						desc:SetAttribute("OrigTrimColor", desc.Color)
						desc:SetAttribute("OrigTrimMat", desc.Material.Name)
						desc:SetAttribute("OrigTrimRefl", desc.Reflectance)
					end
					desc.Color = neonTrimColor
					desc.Material = Enum.Material.Neon
					desc.Reflectance = 0
				elseif desc:GetAttribute("OrigTrimColor") ~= nil then
					local origCol = desc:GetAttribute("OrigTrimColor")
					if typeof(origCol) == "Color3" then
						desc.Color = origCol
					end
					local origMat = desc:GetAttribute("OrigTrimMat")
					if type(origMat) == "string" then
						pcall(function()
							desc.Material = (Enum.Material :: any)[origMat]
						end)
					end
					desc.Reflectance = tonumber(desc:GetAttribute("OrigTrimRefl")) or 0.05
				end
			end
		end

		if not appliedViaCatalog then
			local existingGlow = model:FindFirstChild("CustomUnderglowKit")
			if existingGlow then
				existingGlow:Destroy()
			end

			local chassis = model.PrimaryPart or model:FindFirstChild("Chassis") :: BasePart?
			if chassis and glowEntry.Enabled and glowIdx > 0 then
				local glowContainer = Instance.new("Model")
				glowContainer.Name = "CustomUnderglowKit"
				glowContainer.Parent = model

				local cSize = chassis.Size
				local bottomY = -cSize.Y * 0.48
				local groupName = tostring(model:GetAttribute("CollisionGroupName") or "")

				local barSpecs = {
					{ Name = "UnderglowL", Size = Vector3.new(0.22, 0.14, cSize.Z * 0.68), Offset = CFrame.new(-cSize.X * 0.44, bottomY, 0) },
					{ Name = "UnderglowR", Size = Vector3.new(0.22, 0.14, cSize.Z * 0.68), Offset = CFrame.new(cSize.X * 0.44, bottomY, 0) },
					{ Name = "UnderglowF", Size = Vector3.new(cSize.X * 0.72, 0.14, 0.22), Offset = CFrame.new(0, bottomY, -cSize.Z * 0.40) },
					{ Name = "UnderglowB", Size = Vector3.new(cSize.X * 0.72, 0.14, 0.22), Offset = CFrame.new(0, bottomY, cSize.Z * 0.40) },
				}

				for idx, bs in ipairs(barSpecs) do
					local bar = Instance.new("Part")
					bar.Name = bs.Name
					bar.Size = bs.Size
					bar.Color = glowEntry.Color
					bar.Material = Enum.Material.Neon
					bar.CanCollide = false
					bar.Massless = true
					if groupName ~= "" then
						pcall(function()
							bar.CollisionGroup = groupName
						end)
					end
					bar.CFrame = chassis.CFrame * bs.Offset
					bar.Parent = glowContainer

					local weld = Instance.new("Weld")
					weld.Name = bs.Name .. "_Weld"
					weld.Part0 = chassis
					weld.Part1 = bar
					weld.C0 = bs.Offset
					weld.Parent = bar

					if idx == 1 or idx == 2 then
						local pl = Instance.new("PointLight")
						pl.Name = "UnderglowPool"
						pl.Color = glowEntry.Color
						pl.Range = 20
						pl.Brightness = 2.2
						pl.Shadows = false
						pl.Parent = bar
					end
				end
			end
		end

		model:SetAttribute("_GarageCustSig", custSig)
	end

	-- Refresh 3D Visual Upgrades only when visual tier or accent changed (0ms memoized fast-path)
	refreshVehicleVisualUpgradesOnly(player, model)

	attachLiveExoticVehicleKitIfNeeded(player, model)

	if player and player.Parent then
		task.defer(function()
			if player.Parent and model.Parent then
				local attachFn = (shared :: any)._attachWoDRoofTurret
				if type(attachFn) == "function" then
					attachFn(player, model)
				end
			end
		end)
	end
	end
end

local function captureExactRoadHeadingCFrame(player: Player, activeVeh: Model?): (CFrame?, Vector3)
	local refPart: BasePart? = nil
	if activeVeh then
		refPart = activeVeh.PrimaryPart or (activeVeh:FindFirstChild("Chassis") :: BasePart?) or activeVeh:FindFirstChildWhichIsA("BasePart")
	end
	if not refPart and player.Character then
		refPart = player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	end
	if not refPart then
		return nil, Vector3.zero
	end

	local rawCF = refPart.CFrame
	local look = rawCF.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	local yaw = if flatLook.Magnitude > 0.01 then math.atan2(-flatLook.X, -flatLook.Z) else 0
	local uprightRoadCF = CFrame.new(rawCF.Position) * CFrame.Angles(0, yaw, 0)

	local vel = refPart.AssemblyLinearVelocity
	local horizVel = Vector3.new(vel.X, 0, vel.Z)
	return uprightRoadCF, horizVel
end

local function triggerVehicleMorphCelebration(player: Player, spec: VehicleSpec, isNewUnlock: boolean)
	task.defer(function()
		if not player.Parent then
			return
		end
		local veh = findPlayerVehicleModel(player)
		local rootPart: BasePart? = if veh
			then (veh.PrimaryPart or (veh:FindFirstChild("Chassis") :: BasePart?))
			elseif player.Character then (player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?)
			else nil
		if not rootPart then
			return
		end

		local originPos = rootPart.Position
		local tierColor = getSmashTierColor(spec.BaseSmashTier)
		local goldColor = Color3.fromRGB(255, 212, 54)

		local fxHolder = Instance.new("Model")
		fxHolder.Name = "VehicleMorphCelebrationFX"
		fxHolder.Parent = Workspace
		Debris:AddItem(fxHolder, 1.35)

		-- 1. Expanding Golden Shockwave Ring at road level
		local goldRing = Instance.new("Part")
		goldRing.Name = "GoldenMorphShockwave"
		goldRing.Shape = Enum.PartType.Cylinder
		goldRing.Size = Vector3.new(0.28, 7.5, 7.5)
		goldRing.CFrame = CFrame.new(originPos.X, math.max(0.4, originPos.Y - 1.5), originPos.Z) * CFrame.Angles(0, 0, math.rad(90))
		goldRing.Color = goldColor
		goldRing.Material = Enum.Material.Neon
		goldRing.Transparency = 0.08
		goldRing.Anchored = true
		goldRing.CanCollide = false
		goldRing.CanTouch = false
		goldRing.CanQuery = false
		goldRing.CastShadow = false
		goldRing.Parent = fxHolder

		TweenService:Create(
			goldRing,
			TweenInfo.new(0.68, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
			{
				Size = Vector3.new(0.12, if isNewUnlock then 38.0 else 28.0, if isNewUnlock then 38.0 else 28.0),
				Transparency = 1.0,
			}
		):Play()

		-- 2. Secondary Smash-Tier Colored Inner Halo Ring
		local tierRing = Instance.new("Part")
		tierRing.Name = "TierMorphShockwave"
		tierRing.Shape = Enum.PartType.Cylinder
		tierRing.Size = Vector3.new(0.42, 5.5, 5.5)
		tierRing.CFrame = CFrame.new(originPos.X, math.max(0.6, originPos.Y - 0.8), originPos.Z) * CFrame.Angles(0, 0, math.rad(90))
		tierRing.Color = tierColor
		tierRing.Material = Enum.Material.Neon
		tierRing.Transparency = 0.12
		tierRing.Anchored = true
		tierRing.CanCollide = false
		tierRing.CanTouch = false
		tierRing.CanQuery = false
		tierRing.CastShadow = false
		tierRing.Parent = fxHolder

		TweenService:Create(
			tierRing,
			TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				Size = Vector3.new(0.16, 26.0, 26.0),
				Transparency = 1.0,
			}
		):Play()

		-- 3. Vertical Golden Transformation Light Pillar
		local beam = Instance.new("Part")
		beam.Name = "MorphBeaconColumn"
		beam.Shape = Enum.PartType.Cylinder
		beam.Size = Vector3.new(26.0, 9.5, 9.5)
		beam.CFrame = CFrame.new(originPos.X, originPos.Y + 11.0, originPos.Z) * CFrame.Angles(0, 0, math.rad(90))
		beam.Color = if isNewUnlock then goldColor else tierColor
		beam.Material = Enum.Material.Neon
		beam.Transparency = 0.35
		beam.Anchored = true
		beam.CanCollide = false
		beam.CanTouch = false
		beam.CanQuery = false
		beam.CastShadow = false
		beam.Parent = fxHolder

		TweenService:Create(
			beam,
			TweenInfo.new(0.52, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{
				Size = Vector3.new(34.0, 1.2, 1.2),
				Transparency = 1.0,
			}
		):Play()

		-- 4. Celebratory Arcade Chime Sound attached to the morphed vehicle
		local chime = Instance.new("Sound")
		chime.Name = "MorphUnlockChime"
		chime.SoundId = "rbxassetid://9125402735"
		chime.Volume = if isNewUnlock then 0.9 else 0.65
		chime.PlaybackSpeed = if isNewUnlock then 1.08 else 1.18
		chime.RollOffMaxDistance = 120
		chime.Parent = rootPart
		chime:Play()
		Debris:AddItem(chime, 2.5)
	end)
end

local EXOTIC_SPAWN_FALLBACKS: { [string]: string } = {
	CyberHover = "Sports",
	PhantomBuggy = "Rally",
	GoldenDozer = "Bulldozer",
	AlienMechAPC = "ApexLeviathan",
	ValkyrieBuggy = "Rally",
	InterceptorAPC = "Van",
	CryoHalftrack = "Pickup",
	RailgunTank = "Bulldozer",
	NebulaHypercar = "Sports",
	OverlordCrawler = "ApexLeviathan",
}

--------------------------------------------------------------------------------
-- 7B. 10 Wearable 3D Tactical Body Armor Vests (State, Helpers & 3D Torso Rig)
--------------------------------------------------------------------------------
export type ArmorVestDef = {
	Id: string,
	Order: number,
	Name: string,
	DisplayName: string,
	ShortName: string,
	Tier: number,
	Price: number,
	Cost: number,
	CoreCost: number,
	RobuxPrice: number?,
	GamePassKey: string?,
	MilestoneLevel: number?,
	MeshTemplate: string,
	BonusShield: number,
	DamageReduction: number,
	MoveSpeedBonus: number,
	HazardResist: number,
	OverclockBonus: number,
	RecommendedWave: number,
	PrimaryColor: Color3,
	AccentColor: Color3,
	Description: string,
}

local FALLBACK_ARMOR_VEST_ORDER: { string } = {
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

local FALLBACK_STARTER_VEST: ArmorVestDef = {
	Id = "StarterTacShirt",
	Order = 1,
	Name = "Civilian Patrol Harness",
	DisplayName = "Civilian Patrol Harness",
	ShortName = "PATROL HARNESS",
	Tier = 1,
	Price = 0,
	Cost = 0,
	CoreCost = 0,
	MeshTemplate = "Gear_TacticalKevlarVest",
	BonusShield = 0,
	DamageReduction = 0.05,
	MoveSpeedBonus = 0.00,
	HazardResist = 0.00,
	OverclockBonus = 0.00,
	RecommendedWave = 1,
	PrimaryColor = Color3.fromRGB(52, 62, 76),
	AccentColor = Color3.fromRGB(88, 196, 236),
	Description = "Standard-issue Defender patrol webbing providing 5% baseline alien impact reduction.",
}

local playerArmorProfiles: { [number]: { OwnedArmorVests: { [string]: boolean }, EquippedArmorVest: string } } = {}

local function getArmorVestOrderList(): { string }
	if GameConfig and type(GameConfig.ArmorVestOrder) == "table" and #GameConfig.ArmorVestOrder > 0 then
		local out: { string } = {}
		for _, vid in ipairs(GameConfig.ArmorVestOrder) do
			if type(vid) == "string" and vid ~= "" then
				table.insert(out, vid)
			end
		end
		if #out > 0 then
			return out
		end
	end
	return FALLBACK_ARMOR_VEST_ORDER
end

local function resolveArmorVestId(rawId: any): string?
	if type(rawId) ~= "string" or rawId == "" then
		return nil
	end
	local trimmed = (string.gsub(rawId, "^%s*(.-)%s*$", "%1"))
	if trimmed == "" then
		return nil
	end
	if GameConfig and type(GameConfig.ResolveArmorVestId) == "function" then
		local ok, resolved = pcall(GameConfig.ResolveArmorVestId, trimmed)
		if ok and type(resolved) == "string" and resolved ~= "" then
			return resolved
		end
	end
	if GameConfig and type(GameConfig.ArmorVests) == "table" then
		if GameConfig.ArmorVests[trimmed] ~= nil then
			return trimmed
		end
		local lower = string.lower(trimmed)
		for vid in pairs(GameConfig.ArmorVests) do
			if type(vid) == "string" and string.lower(vid) == lower then
				return vid
			end
		end
	else
		local lower = string.lower(trimmed)
		for _, vid in ipairs(FALLBACK_ARMOR_VEST_ORDER) do
			if string.lower(vid) == lower then
				return vid
			end
		end
	end
	return nil
end

local function getArmorVestConfigById(vestId: string?): ArmorVestDef
	local key = resolveArmorVestId(vestId) or "StarterTacShirt"
	if GameConfig and type(GameConfig.GetArmorVestConfig) == "function" then
		local ok, cfg = pcall(GameConfig.GetArmorVestConfig, key)
		if ok and type(cfg) == "table" then
			return cfg :: ArmorVestDef
		end
	end
	if GameConfig and type(GameConfig.ArmorVests) == "table" and type(GameConfig.ArmorVests[key]) == "table" then
		return GameConfig.ArmorVests[key] :: ArmorVestDef
	end
	return FALLBACK_STARTER_VEST
end

local function playerHasArmorVestPass(player: Player, vestId: string): boolean
	local cfg = getArmorVestConfigById(vestId)
	local passKey = cfg.GamePassKey
	if type(passKey) == "string" and passKey ~= "" then
		if player:GetAttribute(passKey) == true or player:GetAttribute("Pass_" .. passKey) == true then
			return true
		end
	end
	if vestId == "ApexCommanderExo" then
		return player:GetAttribute("ApexCommanderExo") == true or player:GetAttribute("Pass_ApexCommanderExo") == true
	end
	return false
end

local function getPlayerOwnedArmorVestsMap(player: Player): { [string]: boolean }
	local owned: { [string]: boolean } = {
		StarterTacShirt = true,
	}
	local mem = playerArmorProfiles[player.UserId]
	if mem and type(mem.OwnedArmorVests) == "table" then
		for vid, isOn in pairs(mem.OwnedArmorVests) do
			if isOn == true then
				local resolved = resolveArmorVestId(vid)
				if resolved then
					owned[resolved] = true
				end
			end
		end
	end
	local rawCsv = tostring(player:GetAttribute("OwnedArmorVestsCSV") or "")
	if rawCsv ~= "" then
		for tok in string.gmatch(rawCsv, "([^,%s\"'%[%]]+)") do
			local vid = resolveArmorVestId(tok)
			if vid then
				owned[vid] = true
			end
		end
	end
	local rawJson = player:GetAttribute("OwnedArmorVestsJson") or player:GetAttribute("OwnedArmorVests")
	if type(rawJson) == "string" and rawJson ~= "" then
		local ok, decoded = pcall(HttpService.JSONDecode, HttpService, rawJson)
		if ok and type(decoded) == "table" then
			for k, v in pairs(decoded) do
				local cand = if type(k) == "number" and type(v) == "string"
					then v
					elseif type(k) == "string" and v == true then k
					else nil
				if cand then
					local resolved = resolveArmorVestId(cand)
					if resolved then
						owned[resolved] = true
					end
				end
			end
		else
			for tok in string.gmatch(rawJson, "([^,%s\"'%[%]]+)") do
				local vid = resolveArmorVestId(tok)
				if vid then
					owned[vid] = true
				end
			end
		end
	end
	for _, vid in ipairs(getArmorVestOrderList()) do
		if player:GetAttribute("UnlockedArmorVest_" .. vid) == true
			or player:GetAttribute("MilestoneUnlocked_" .. vid) == true
			or playerHasArmorVestPass(player, vid)
		then
			owned[vid] = true
		end
	end
	return owned
end

local function encodePlayerOwnedArmorVestsCSV(ownedMap: { [string]: boolean }): string
	local ordered: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, vid in ipairs(getArmorVestOrderList()) do
		if (vid == "StarterTacShirt" or ownedMap[vid] == true) and not seen[vid] then
			seen[vid] = true
			table.insert(ordered, vid)
		end
	end
	for vid, isOn in pairs(ownedMap) do
		if isOn == true and not seen[vid] then
			local resolved = resolveArmorVestId(vid)
			if resolved and not seen[resolved] then
				seen[resolved] = true
				table.insert(ordered, resolved)
			end
		end
	end
	if #ordered == 0 then
		return "StarterTacShirt"
	end
	return table.concat(ordered, ",")
end

local function syncPlayerArmorVestState(player: Player, ownedMap: { [string]: boolean }, equippedId: string): string
	ownedMap.StarterTacShirt = true
	local resolvedEq = resolveArmorVestId(equippedId) or "StarterTacShirt"
	if not ownedMap[resolvedEq] then
		resolvedEq = "StarterTacShirt"
	end
	playerArmorProfiles[player.UserId] = {
		OwnedArmorVests = ownedMap,
		EquippedArmorVest = resolvedEq,
	}
	local csv = encodePlayerOwnedArmorVestsCSV(ownedMap)
	player:SetAttribute("OwnedArmorVestsCSV", csv)
	setSyncedUnlockAttribute(player, "OwnedArmorVests", ownedMap)
	for _, vid in ipairs(getArmorVestOrderList()) do
		if ownedMap[vid] == true then
			player:SetAttribute("UnlockedArmorVest_" .. vid, true)
		end
	end
	player:SetAttribute("EquippedArmorVest", resolvedEq)
	return csv
end

local function getAuthoritativeEquippedArmorVestId(player: Player): string
	local owned = getPlayerOwnedArmorVestsMap(player)
	local attrEq = resolveArmorVestId(player:GetAttribute("EquippedArmorVest"))
	if attrEq and owned[attrEq] == true then
		return attrEq
	end
	local mem = playerArmorProfiles[player.UserId]
	if mem then
		local memEq = resolveArmorVestId(mem.EquippedArmorVest)
		if memEq and owned[memEq] == true then
			return memEq
		end
	end
	return "StarterTacShirt"
end

local function resolveSpawnArchetypeForVehicleService(targetVehicleId: string): string
	if VehicleCatalog and type(VehicleCatalog.Archetypes) == "table" and VehicleCatalog.Archetypes[targetVehicleId] ~= nil then
		return targetVehicleId
	end
	return EXOTIC_SPAWN_FALLBACKS[targetVehicleId] or targetVehicleId
end

local function spawnOrRefreshPlayerVehicle(player: Player, targetVehicleId: string, forceRespawnArchetype: boolean)
	local activeVeh = findPlayerVehicleModel(player)
	local spawnArchetype = resolveSpawnArchetypeForVehicleService(targetVehicleId)
	local currentType = if activeVeh then normalizeVehicleId(activeVeh:GetAttribute("VehicleType") or activeVeh.Name) else nil

	if not activeVeh or forceRespawnArchetype or (currentType ~= targetVehicleId and currentType ~= spawnArchetype) then
		local spawnCF, prevHorizVel = captureExactRoadHeadingCFrame(player, activeVeh)
		SpawnPlayerVehicleEvent:Fire(player, spawnArchetype, spawnCF, true)
		local folderSpawn = serverEventsFolder:FindFirstChild("SpawnPlayerVehicleEvent") :: BindableEvent?
		if folderSpawn then
			folderSpawn:Fire(player, spawnArchetype, spawnCF, true)
		end
		VehicleSpawnRequestEvent:Fire(player, spawnArchetype, spawnCF, true)
		task.defer(function()
			if player.Parent then
				local newVeh = findPlayerVehicleModel(player)
				if newVeh then
					applyLiveCustomizationToVehicle(player, newVeh)
					if prevHorizVel.Magnitude > 3.5 then
						local newChassis = newVeh.PrimaryPart or (newVeh:FindFirstChild("Chassis") :: BasePart?)
						if newChassis then
							newChassis.AssemblyLinearVelocity = Vector3.new(prevHorizVel.X, newChassis.AssemblyLinearVelocity.Y, prevHorizVel.Z)
						end
					end
				end
			end
		end)
	else
		applyLiveCustomizationToVehicle(player, activeVeh)
	end
end

--------------------------------------------------------------------------------
-- 8. Authoritative Stat Calculation & Sync (12 Tracks x 25 Levels + 6 Gadgets)
--------------------------------------------------------------------------------
local function getTrackMult(track: TrackName, lvl: number, fallbackStep: number): number
	if GameConfig and type(GameConfig.GetUpgradeMultiplier) == "function" then
		local ok, m = pcall(GameConfig.GetUpgradeMultiplier, track, lvl)
		if ok and type(m) == "number" and m > 0 then
			return m
		end
	end
	return 1.0 + (lvl - 1) * fallbackStep
end

local function recomputeAndApplyStats(player: Player, fullHeal: boolean?)
	syncCatalogFromGameConfig()
	syncGadgetsFromGameConfig()

	local equippedId = normalizeVehicleId(player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle")) or "Compact"
	local unlockedMap = getUnlockedVehiclesMap(player)
	if not unlockedMap[equippedId] then
		equippedId = "Compact"
	end

	local spec = VEHICLE_CATALOG[equippedId] or VEHICLE_CATALOG.Compact
	local paintIndex = getPlayerPaintIndex(player)
	local paintInfo = PAINT_PALETTE[paintIndex] or PAINT_PALETTE[1]
	local finishId = getPlayerFinishId(player)
	local rimIndex = getPlayerRimIndex(player)
	local glowIndex = getPlayerUnderglowIndex(player)

	local engineLvl = getTrackLevel(player, "Engine")
	local turboLvl = getTrackLevel(player, "Turbo")
	local armorLvl = getTrackLevel(player, "Armor")
	local plowLvl = getTrackLevel(player, "Plow")
	local nitroLvl = getTrackLevel(player, "Nitro")
	local tiresLvl = getTrackLevel(player, "Tires")
	local bountyLvl = getTrackLevel(player, "BountyMagnet")
	local rollcageLvl = getTrackLevel(player, "Rollcage")
	local exoShieldLvl = getTrackLevel(player, "ExoShield")
	local weaponOverclockLvl = getTrackLevel(player, "WeaponOverclock")
	local roofTurretLvl = getTrackLevel(player, "RoofTurretCore")
	local coreExtractorLvl = getTrackLevel(player, "CoreExtractor")
	local vestPlatingLvl = getTrackLevel(player, "VestPlating")
	local dashThrustersLvl = getTrackLevel(player, "DashThrusters")
	local weakpointOpticsLvl = getTrackLevel(player, "WeakpointOptics")
	local reloadServosLvl = getTrackLevel(player, "ReloadServos")

	local equippedVestId = getAuthoritativeEquippedArmorVestId(player)
	local vestCfg = getArmorVestConfigById(equippedVestId)
	local vestBonusShield = math.max(0, math.floor(tonumber(vestCfg.BonusShield) or 0))
	local vestDamageReduction = math.clamp(tonumber(vestCfg.DamageReduction) or 0, 0, 0.75)
	local vestMoveBonus = math.max(0, tonumber(vestCfg.MoveSpeedBonus) or 0)
	local vestHazardResist = math.clamp(tonumber(vestCfg.HazardResist) or 0, 0, 0.90)
	local vestOverclockBonus = math.max(0, tonumber(vestCfg.OverclockBonus) or 0)

	local activeGadget = getEquippedActiveGadget(player)
	local passiveGadget = getEquippedPassiveGadget(player)

	local engineMult = getTrackMult("Engine", engineLvl, 0.03)
	local turboMult = getTrackMult("Turbo", turboLvl, 0.04)
	local armorMult = getTrackMult("Armor", armorLvl, 0.12)
	local plowMult = getTrackMult("Plow", plowLvl, 0.10)
	local nitroMult = getTrackMult("Nitro", nitroLvl, 0.06)
	local tiresMult = getTrackMult("Tires", tiresLvl, 0.05)
	local bountyMult = getTrackMult("BountyMagnet", bountyLvl, 0.06)
	local rollcageMult = getTrackMult("Rollcage", rollcageLvl, 0.08)

	local exoticLootMult = if equippedId == "GoldenDozer" then 1.50 else 1.0
	local coreExtractorCashMult = 1.0 + (coreExtractorLvl - 1) * 0.05
	local shopMagnetMult = bountyMult * coreExtractorCashMult * exoticLootMult

	local topSpeedMult = spec.BaseTopSpeed * engineMult
	local accelMult = spec.BaseAccel * turboMult * (1.0 + 0.015 * (engineLvl - 1))
	local steerMult = spec.BaseSteer * (1.0 + 0.025 * (tiresLvl - 1))
	local gripMult = tiresMult

	local maxHealth = math.floor(spec.BaseHealth * armorMult)
	local incomingDamageScale = math.max(0.18, spec.BaseArmorFactor / (1.0 + 0.06 * (armorLvl - 1) + 0.05 * (rollcageLvl - 1)))
	local impactResistanceMult = (1.0 / incomingDamageScale) * (1.0 + 0.04 * (rollcageLvl - 1))

	local nitroPowerMult = nitroMult
	local nitroRechargeMult = 1.0 + 0.08 * (nitroLvl - 1)

	local passiveStructBonus = if passiveGadget == "SpikedDozerBlade" then 0.35 else 0.0
	local passiveCritBonus = if passiveGadget == "LootMagnetPulse" then 0.20 else 0.0

	local rammingForceMult = spec.BaseWreckPower * plowMult * (1.0 + passiveStructBonus * 0.5)
	local destructionThresholdReduction = 0.04 * (plowLvl - 1)
	local smashPowerTier = computeSmashPowerTier(spec.BaseSmashTier, plowLvl)

	-- Sync BOTH Upgrade_<Track> and <Track>Level attributes across ALL 12 tracks (+ legacy aliases)
	for _, tName in ipairs(CANONICAL_UPGRADE_ORDER) do
		local lvl = getTrackLevel(player, tName)
		player:SetAttribute("Upgrade_" .. tName, lvl)
		player:SetAttribute(tName .. "Level", lvl)
	end
	player:SetAttribute("Upgrade_Magnet", bountyLvl)
	player:SetAttribute("Upgrade_CashMagnet", bountyLvl)
	player:SetAttribute("MagnetLevel", bountyLvl)
	player:SetAttribute("CashMagnetLevel", bountyLvl)

	player:SetAttribute("EquippedVehicle", spec.Id)
	player:SetAttribute("SelectedVehicle", spec.Id)
	player:SetAttribute("VehicleDisplayName", spec.DisplayName)
	player:SetAttribute("SmashPowerTier", smashPowerTier)

	-- Publish lowest-priced unowned CASH vehicle target on Player attributes for 1-Tap HUD Morph buttons
	local nextUnlockId = ""
	local nextUnlockPrice = 0
	for _, vid in ipairs(CANONICAL_VEHICLE_ORDER) do
		if not unlockedMap[vid] then
			local p = getVehiclePrice(vid)
			if nextUnlockId == "" or p < nextUnlockPrice then
				nextUnlockId = vid
				nextUnlockPrice = p
			end
		end
	end
	player:SetAttribute("NextUnlockVehicleId", nextUnlockId)
	player:SetAttribute("NextUnlockVehiclePrice", nextUnlockPrice)

	player:SetAttribute("EquippedActiveGadget", activeGadget)
	player:SetAttribute("ActiveGadget", activeGadget)
	player:SetAttribute("EquippedPassiveGadget", passiveGadget)
	player:SetAttribute("EquippedPassiveMod", passiveGadget)
	player:SetAttribute("PassiveGadget", passiveGadget)
	player:SetAttribute("EquippedGadget", if activeGadget ~= "" then activeGadget else passiveGadget)
	player:SetAttribute("GadgetCritChanceBonus", passiveCritBonus)
	player:SetAttribute("GadgetStructureDamageBonus", passiveStructBonus)

	player:SetAttribute("VehiclePaintIndex", paintIndex)
	player:SetAttribute("SelectedPaint", paintIndex)
	player:SetAttribute("SelectedPaintColor", paintInfo.Color)
	player:SetAttribute("VehicleFinish", finishId)
	player:SetAttribute("VehicleRimIndex", rimIndex)
	player:SetAttribute("VehicleUnderglowIndex", glowIndex)

	do
		local perVehMap = getOrInitPlayerVehicleCustomizations(player)
		perVehMap[spec.Id] = {
			Paint = paintIndex,
			Finish = finishId,
			Rims = rimIndex,
			Underglow = glowIndex,
		}
		local okVC, encVC = pcall(HttpService.JSONEncode, HttpService, perVehMap)
		if okVC then
			player:SetAttribute("VehicleCustomizationsJson", encVC)
		end
	end

	player:SetAttribute("TopSpeedMultiplier", tonumber(string.format("%.3f", topSpeedMult)))
	player:SetAttribute("AccelerationMultiplier", tonumber(string.format("%.3f", accelMult)))
	player:SetAttribute("SteerMultiplier", tonumber(string.format("%.3f", steerMult)))
	player:SetAttribute("GripMultiplier", tonumber(string.format("%.3f", gripMult)))
	player:SetAttribute("RollcageMultiplier", tonumber(string.format("%.3f", rollcageMult)))
	player:SetAttribute("MaxHealthMultiplier", tonumber(string.format("%.3f", armorMult)))
	player:SetAttribute("DamageResistanceMultiplier", tonumber(string.format("%.3f", impactResistanceMult)))
	player:SetAttribute("IncomingDamageScale", tonumber(string.format("%.3f", incomingDamageScale)))
	player:SetAttribute("NitroPowerMultiplier", tonumber(string.format("%.3f", nitroPowerMult)))
	player:SetAttribute("NitroRechargeMultiplier", tonumber(string.format("%.3f", nitroRechargeMult)))
	player:SetAttribute("RammingForceMultiplier", tonumber(string.format("%.3f", rammingForceMult)))
	player:SetAttribute("DestructionThresholdReduction", tonumber(string.format("%.3f", destructionThresholdReduction)))

	-- 8 Defender, Exo-Suit, Armor Vest & Tactical Servo Tracks
	local dashBonus = (dashThrustersLvl - 1) * 0.015
	local dashVelocityMult = 1.0 + dashBonus
	local evadeCooldownMult = 1.0 / math.max(1.0, dashVelocityMult)
	local onFootMoveSpeedMult = 1.0 + vestMoveBonus + dashBonus
	local weakpointCritBonus = (weakpointOpticsLvl - 1) * 0.03
	local weakpointDamageMult = 1.0 + weakpointCritBonus
	local reloadServoBonus = (reloadServosLvl - 1) * 0.012
	local reloadServoMult = 1.0 + reloadServoBonus

	local weaponOverclockMult = (1.0 + (weaponOverclockLvl - 1) * 0.08) * (1.0 + vestOverclockBonus)
	local weaponFireRateMult = (1.0 + (turboLvl - 1) * 0.03) * reloadServoMult
	local roofTurretDmgMult = 1.0 + (roofTurretLvl - 1) * 0.12
	local roofTurretBonusMeters = (roofTurretLvl - 1) * 4
	local roofTurretBonusStuds = roofTurretBonusMeters * 3.5
	local coreExtractorMult = 1.0 + (coreExtractorLvl - 1) * 0.10

	local vestPlatingShieldBonus = (vestPlatingLvl - 1) * 8
	local vestPlatingDRBonus = (vestPlatingLvl - 1) * 0.015
	local totalAlienDR = math.clamp(vestDamageReduction + vestPlatingDRBonus, 0, 0.80)

	player:SetAttribute("EquippedArmorVest", equippedVestId)
	player:SetAttribute("VestBonusShield", vestBonusShield)
	player:SetAttribute("VestDamageReduction", tonumber(string.format("%.4f", vestDamageReduction)))
	player:SetAttribute("VestMoveBonus", tonumber(string.format("%.4f", vestMoveBonus)))
	player:SetAttribute("VestOverclockBonus", tonumber(string.format("%.4f", vestOverclockBonus)))
	player:SetAttribute("VestHazardResist", tonumber(string.format("%.4f", vestHazardResist)))
	player:SetAttribute("VestPlatingShieldBonus", vestPlatingShieldBonus)
	player:SetAttribute("VestPlatingDamageReduction", tonumber(string.format("%.4f", vestPlatingDRBonus)))
	player:SetAttribute("AlienDamageReduction", tonumber(string.format("%.4f", totalAlienDR)))

	player:SetAttribute("DashVelocityMultiplier", tonumber(string.format("%.3f", dashVelocityMult)))
	player:SetAttribute("EvadeCooldownMultiplier", tonumber(string.format("%.3f", evadeCooldownMult)))
	player:SetAttribute("OnFootMoveSpeedMultiplier", tonumber(string.format("%.3f", onFootMoveSpeedMult)))
	player:SetAttribute("WeakpointCritBonus", tonumber(string.format("%.3f", weakpointCritBonus)))
	player:SetAttribute("WeakpointDamageMultiplier", tonumber(string.format("%.3f", weakpointDamageMult)))
	player:SetAttribute("ReloadServoMultiplier", tonumber(string.format("%.3f", reloadServoMult)))

	player:SetAttribute("WeaponOverclockLevel", weaponOverclockLvl)
	player:SetAttribute("WeaponOverclockMultiplier", tonumber(string.format("%.3f", weaponOverclockMult)))
	player:SetAttribute("WeaponFireRateMultiplier", tonumber(string.format("%.3f", weaponFireRateMult)))
	player:SetAttribute("RoofTurretDamageMultiplier", tonumber(string.format("%.3f", roofTurretDmgMult)))
	player:SetAttribute("RoofTurretBonusRangeMeters", roofTurretBonusMeters)
	player:SetAttribute("RoofTurretBonusRangeStuds", roofTurretBonusStuds)
	player:SetAttribute("CoreLootExtractorMultiplier", tonumber(string.format("%.3f", coreExtractorMult)))

	-- Apply ExoShield (+18/Lv) + Wearable 3D Armor Vest BonusShield + VestPlating (+8/Lv)
	local exoShieldBonus = (exoShieldLvl - 1) * 18
	local vipBundleBonus = if player:GetAttribute("Pass_VIPBundle") == true or player:GetAttribute("VIPBundle") == true then 100 else 0
	local heatScannerBonus = if player:GetAttribute("Pass_HeatShieldScanner") == true or player:GetAttribute("HeatShieldScanner") == true then 50 else 0
	local totalBonusShield = exoShieldBonus + vestBonusShield + vestPlatingShieldBonus + vipBundleBonus + heatScannerBonus
	local targetMaxShield = 100 + totalBonusShield

	player:SetAttribute("ExoShieldBonus", exoShieldBonus)
	player:SetAttribute("ShieldRegenMultiplier", tonumber(string.format("%.3f", 1.0 + (exoShieldLvl - 1) * 0.08)))

	local prevMaxShield = tonumber(player:GetAttribute("PlayerMaxShield")) or tonumber(player:GetAttribute("MaxShield")) or 100
	local prevShield = tonumber(player:GetAttribute("PlayerShield")) or tonumber(player:GetAttribute("Shield"))
	local resolvedShield = targetMaxShield
	if fullHeal or prevShield == nil then
		resolvedShield = targetMaxShield
	elseif targetMaxShield > prevMaxShield then
		resolvedShield = math.clamp(prevShield + (targetMaxShield - prevMaxShield), 0, targetMaxShield)
	else
		resolvedShield = math.clamp(prevShield, 0, targetMaxShield)
	end
	player:SetAttribute("MaxShield", targetMaxShield)
	player:SetAttribute("Shield", resolvedShield)
	player:SetAttribute("PlayerMaxShield", targetMaxShield)
	player:SetAttribute("PlayerShield", resolvedShield)

	-- Sync on-foot Humanoid MaxHealth & WalkSpeed from Armor Vest bonuses + DashThrusters + Avatar Outfit perks
	if player.Character then
		local charHum = player.Character:FindFirstChildOfClass("Humanoid")
		if charHum and charHum.Health > 0 then
			local vestBonusHP = math.max(0, math.floor(tonumber((vestCfg :: any).BonusHealth or (vestCfg :: any).MaxHealthBonus) or 0))
			local targetMaxHP = 100 + vestBonusHP
			if math.abs(charHum.MaxHealth - targetMaxHP) >= 1 then
				local prevMaxHP = charHum.MaxHealth
				charHum.MaxHealth = targetMaxHP
				if fullHeal or charHum.Health >= prevMaxHP - 0.5 then
					charHum.Health = targetMaxHP
				elseif targetMaxHP > prevMaxHP then
					charHum.Health = math.min(targetMaxHP, charHum.Health + (targetMaxHP - prevMaxHP))
				else
					charHum.Health = math.min(targetMaxHP, charHum.Health)
				end
			elseif fullHeal and charHum.Health < charHum.MaxHealth then
				charHum.Health = charHum.MaxHealth
			end
			if charHum.SeatPart == nil then
				local avatarSprintMult = math.max(1.0, tonumber(player:GetAttribute("AvatarPerkSprintMult")) or 1.0)
				charHum.WalkSpeed = math.clamp(16.0 * onFootMoveSpeedMult * avatarSprintMult, 16.0, 30.0)
			end
		end
	end

	-- Keep DefenderShieldLevel / ShieldCoreLevel synced so GameHUD & PlayerDataService reflect ExoShield + Vest capacity
	local syncedCoreSteps = math.clamp(math.ceil(totalBonusShield / 35), 0, 29)
	local curCoreSteps = math.max(0, math.floor(tonumber(player:GetAttribute("ShieldCoreLevel")) or 0))
	if syncedCoreSteps > curCoreSteps then
		player:SetAttribute("ShieldCoreLevel", syncedCoreSteps)
		player:SetAttribute("DefenderShieldLevel", syncedCoreSteps + 1)
	end
	local minDefShield = math.max(targetMaxShield, 100 + math.max(syncedCoreSteps, curCoreSteps) * 35)
	local prevDefMax = tonumber(player:GetAttribute("DefenderMaxShield")) or 100
	local prevDefCur = tonumber(player:GetAttribute("DefenderShield"))
	player:SetAttribute("DefenderMaxShield", math.max(prevDefMax, minDefShield))
	local resolvedDefMax = math.max(minDefShield, tonumber(player:GetAttribute("DefenderMaxShield")) or minDefShield)
	if fullHeal or prevDefCur == nil then
		player:SetAttribute("DefenderShield", resolvedDefMax)
	elseif resolvedDefMax > prevDefMax then
		player:SetAttribute("DefenderShield", math.clamp(prevDefCur + (resolvedDefMax - prevDefMax), 0, resolvedDefMax))
	end

	-- CRITICAL: Publish ShopMagnetMultiplier so MonetizationService composes VIP & Overdrive without being clobbered!
	player:SetAttribute("ShopMagnetMultiplier", tonumber(string.format("%.3f", shopMagnetMult)))
	player:SetAttribute("ChaosPointMultiplier", tonumber(string.format("%.3f", shopMagnetMult)))
	if player:GetAttribute("CashMagnetMultiplier") == nil then
		player:SetAttribute("CashMagnetMultiplier", tonumber(string.format("%.2f", shopMagnetMult)))
	end

	player:SetAttribute("VehicleMaxHealth", maxHealth)
	local currentHealth = tonumber(player:GetAttribute("VehicleHealth"))
	if fullHeal or currentHealth == nil or currentHealth <= 0 then
		currentHealth = maxHealth
	else
		currentHealth = math.min(maxHealth, currentHealth)
	end
	player:SetAttribute("VehicleHealth", currentHealth)

	local vehicleModel = findPlayerVehicleModel(player)
	if vehicleModel then
		vehicleModel:SetAttribute("TopSpeedMultiplier", topSpeedMult)
		vehicleModel:SetAttribute("AccelerationMultiplier", accelMult)
		vehicleModel:SetAttribute("SteerMultiplier", steerMult)
		vehicleModel:SetAttribute("GripMultiplier", gripMult)
		vehicleModel:SetAttribute("RollcageMultiplier", rollcageMult)
		vehicleModel:SetAttribute("RammingForceMultiplier", rammingForceMult)
		vehicleModel:SetAttribute("DestructionThresholdReduction", destructionThresholdReduction)
		vehicleModel:SetAttribute("NitroPowerMultiplier", nitroPowerMult)
		vehicleModel:SetAttribute("NitroRechargeMultiplier", nitroRechargeMult)
		vehicleModel:SetAttribute("DamageResistanceMultiplier", impactResistanceMult)
		vehicleModel:SetAttribute("MaxHealth", maxHealth)
		vehicleModel:SetAttribute("Health", currentHealth)
		vehicleModel:SetAttribute("PlowLevel", plowLvl)
		vehicleModel:SetAttribute("ArmorLevel", armorLvl)
		vehicleModel:SetAttribute("TiresLevel", tiresLvl)
		vehicleModel:SetAttribute("TurboLevel", turboLvl)
		vehicleModel:SetAttribute("RollcageLevel", rollcageLvl)
		vehicleModel:SetAttribute("SmashPowerTier", smashPowerTier)
		vehicleModel:SetAttribute("EquippedActiveGadget", activeGadget)
		vehicleModel:SetAttribute("EquippedPassiveGadget", passiveGadget)

		local seat = vehicleModel:FindFirstChildOfClass("VehicleSeat")
		if seat then
			seat.MaxSpeed = 0
			seat.Torque = 0
		end
	end
end

--------------------------------------------------------------------------------
-- 9. Cash Debit Helper
--------------------------------------------------------------------------------
local function trySpendCash(player: Player, amount: number, reason: string): boolean
	local cost = math.floor(amount)
	if cost <= 0 then
		return true
	end

	local currentCash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
	if currentCash < cost then
		return false
	end

	local ok, spent = pcall(function()
		return SpendCashFunction:Invoke(player, cost, reason)
	end)
	if ok and spent == true then
		return true
	end

	local freshCash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
	if freshCash < cost then
		return false
	end
	local remaining = freshCash - cost
	player:SetAttribute("Cash", remaining)
	local ls = player:FindFirstChild("leaderstats")
	if ls then
		local cashVal = ls:FindFirstChild("Cash") :: IntValue?
		if cashVal then
			cashVal.Value = remaining
		end
	end
	return true
end

--------------------------------------------------------------------------------
-- 10. Garage Snapshot & Core Actions (14 Vehicles, 8x10 Upgrades, 6 Gadgets, Customizer)
--------------------------------------------------------------------------------
local function buildGarageSnapshot(player: Player)
	syncCatalogFromGameConfig()
	syncGadgetsFromGameConfig()
	local unlocked = getUnlockedVehiclesMap(player)
	local upgrades: { [string]: number } = {}
	local nextCosts: { [string]: number? } = {}
	for _, tName in ipairs(CANONICAL_UPGRADE_ORDER) do
		local lvl = getTrackLevel(player, tName)
		upgrades[tName] = lvl
		nextCosts[tName] = getUpgradeCostForLevel(tName, lvl)
	end
	upgrades.Magnet = upgrades.BountyMagnet
	upgrades.CashMagnet = upgrades.BountyMagnet
	nextCosts.Magnet = nextCosts.BountyMagnet
	nextCosts.CashMagnet = nextCosts.BountyMagnet

	local ownedVests = getPlayerOwnedArmorVestsMap(player)
	local equippedVest = getAuthoritativeEquippedArmorVestId(player)

	return {
		Cash = tonumber(player:GetAttribute("Cash")) or 0,
		EquippedVehicle = normalizeVehicleId(player:GetAttribute("EquippedVehicle")) or "Compact",
		SmashPowerTier = tonumber(player:GetAttribute("SmashPowerTier")) or 1,
		SelectedPaint = getPlayerPaintIndex(player),
		VehiclePaintIndex = getPlayerPaintIndex(player),
		VehicleFinish = getPlayerFinishId(player),
		VehicleRimIndex = getPlayerRimIndex(player),
		VehicleUnderglowIndex = getPlayerUnderglowIndex(player),
		UnlockedVehicles = unlocked,
		UnlockedPaints = getUnlockedPaints(player),
		UnlockedFinishes = getUnlockedFinishes(player),
		UnlockedRims = getUnlockedRims(player),
		UnlockedUnderglows = getUnlockedUnderglows(player),
		UnlockedGadgets = getUnlockedGadgets(player),
		EquippedActiveGadget = getEquippedActiveGadget(player),
		EquippedPassiveGadget = getEquippedPassiveGadget(player),
		Upgrades = upgrades,
		NextCosts = nextCosts,
		MaxLevel = MAX_UPGRADE_LEVEL,
		Catalog = VEHICLE_CATALOG,
		VehicleOrder = CANONICAL_VEHICLE_ORDER,
		RobuxVehicleOrder = ROBUX_VEHICLE_ORDER,
		AllVehicleOrder = ALL_VEHICLE_ORDER,
		Tracks = TRACK_METADATA,
		UpgradeOrder = CANONICAL_UPGRADE_ORDER,
		Gadgets = GADGET_CATALOG,
		VehicleHealth = tonumber(player:GetAttribute("VehicleHealth")) or 100,
		VehicleMaxHealth = tonumber(player:GetAttribute("VehicleMaxHealth")) or 100,
		EquippedWeapon = tostring(player:GetAttribute("EquippedWeapon") or "StarterBlaster"),
		WeaponLevel = tonumber(player:GetAttribute("WeaponLevel")) or 1,
		AlienCores = math.max(0, math.floor(tonumber(player:GetAttribute("AlienCores")) or 0)),
		OwnedWeaponsCSV = tostring(player:GetAttribute("OwnedWeaponsCSV") or "StarterBlaster"),
		EquippedArmorVest = equippedVest,
		OwnedArmorVests = ownedVests,
		OwnedArmorVestsCSV = encodePlayerOwnedArmorVestsCSV(ownedVests),
		ArmorVestOrder = getArmorVestOrderList(),
		ArmorVests = if GameConfig and type(GameConfig.ArmorVests) == "table" then GameConfig.ArmorVests else { StarterTacShirt = FALLBACK_STARTER_VEST },
		PlayerShield = tonumber(player:GetAttribute("PlayerShield")) or tonumber(player:GetAttribute("Shield")) or 100,
		PlayerMaxShield = tonumber(player:GetAttribute("PlayerMaxShield")) or tonumber(player:GetAttribute("MaxShield")) or 100,
	}
end

local function purchaseUpgrade(player: Player, rawTrack: any): (boolean, string)
	local track = resolveTrackName(rawTrack)
	if not track then
		return false, "Invalid upgrade track."
	end

	local currentLevel = getTrackLevel(player, track)
	if currentLevel >= MAX_UPGRADE_LEVEL then
		return false, string.format("%s is already MAX LEVEL (%d)!", track, MAX_UPGRADE_LEVEL)
	end

	local cost = getUpgradeCostForLevel(track, currentLevel) or 95000
	local cash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
	if not trySpendCash(player, cost, "Upgrade_" .. track) then
		local shortfall = math.max(1, cost - cash)
		local msg = string.format("Need $%s more for %s Lv.%d!", formatCommaInt(shortfall), track, currentLevel + 1)
		GarageNotificationRemote:FireClient(player, "BuyUpgrade", false, msg, buildGarageSnapshot(player))
		return false, msg
	end

	local newLevel = currentLevel + 1
	player:SetAttribute("Upgrade_" .. track, newLevel)
	player:SetAttribute(track .. "Level", newLevel)
	if track == "BountyMagnet" then
		player:SetAttribute("Upgrade_Magnet", newLevel)
		player:SetAttribute("Upgrade_CashMagnet", newLevel)
		player:SetAttribute("MagnetLevel", newLevel)
		player:SetAttribute("CashMagnetLevel", newLevel)
	elseif track == "ExoShield" then
		local exoBonus = (newLevel - 1) * 18
		local nextCoreSteps = math.clamp(math.ceil(exoBonus / 35), 0, 19)
		local nextDefLvl = math.max(math.floor(tonumber(player:GetAttribute("DefenderShieldLevel")) or 1), nextCoreSteps + 1)
		player:SetAttribute("DefenderShieldLevel", nextDefLvl)
		player:SetAttribute("ShieldCoreLevel", nextDefLvl - 1)
		UpdatePlayerDataEvent:Fire(player, "UpgradeDefenderShield", nextDefLvl)
	end

	recomputeAndApplyStats(player, track == "Armor")

	local activeVeh = findPlayerVehicleModel(player)
	if activeVeh then
		applyLiveCustomizationToVehicle(player, activeVeh, track)
	else
		local eq = normalizeVehicleId(player:GetAttribute("EquippedVehicle")) or "Compact"
		spawnOrRefreshPlayerVehicle(player, eq, false)
	end

	UpdatePlayerDataEvent:Fire(player, "UpgradeTrack", {
		Track = track,
		Level = newLevel,
	})
	VehicleUpgradedEvent:Fire(player, track, newLevel)
	local folderEv = serverEventsFolder:FindFirstChild("VehicleUpgradedEvent") :: BindableEvent?
	if folderEv then
		folderEv:Fire(player, track, newLevel)
	end

	local meta = TRACK_METADATA[track]
	local label = if meta then meta.DisplayName else string.upper(track)
	local msg = string.format("%s UPGRADED TO LV.%d/%d!", label, newLevel, MAX_UPGRADE_LEVEL)
	StyleCalloutRemote:FireClient(player, {
		Callout = msg,
		Multiplier = tonumber(player:GetAttribute("ComboMultiplier")) or 1,
		ComboCount = tonumber(player:GetAttribute("ComboCount")) or 0,
		CashAwarded = 0,
	})
	GarageNotificationRemote:FireClient(player, "BuyUpgrade", true, msg, buildGarageSnapshot(player))
	return true, msg
end

-- ANYWHERE VEHICLE PURCHASE & EQUIP (14 Canonical Vehicles, Zero Pad Restriction!)
local function unlockOrSelectVehicle(player: Player, rawVehicleId: any, optionalPaintIndex: any): (boolean, string)
	syncCatalogFromGameConfig()
	local vehicleId = normalizeVehicleId(rawVehicleId)
	if not vehicleId or not VEHICLE_CATALOG[vehicleId] then
		return false, "Unknown vehicle class."
	end

	local spec = VEHICLE_CATALOG[vehicleId]
	local price = getVehiclePrice(vehicleId)
	local coreCost = getVehicleCoreCost(vehicleId)
	spec.Price = price
	spec.CoreCost = coreCost
	local unlocked = getUnlockedVehiclesMap(player)
	local justUnlocked = false

	if not unlocked[vehicleId] and isRobuxOnlyVehicle(spec, price, coreCost) then
		local robuxMsg = string.format("Unlock %s in the VIP / Exotic R$ Store!", spec.DisplayName)
		GarageNotificationRemote:FireClient(player, "SelectVehicle", false, robuxMsg, buildGarageSnapshot(player))
		return false, robuxMsg
	elseif not unlocked[vehicleId] and (price > 0 or coreCost > 0) then
		local currentCash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
		local currentCores = math.max(0, math.floor(tonumber(player:GetAttribute("AlienCores")) or 0))
		if currentCash < price or currentCores < coreCost then
			local missCash = math.max(0, price - currentCash)
			local missCores = math.max(0, coreCost - currentCores)
			local failMsg = if missCash > 0 and missCores > 0
				then string.format("Need $%s and %d more Alien Cores to unlock %s!", formatCommaInt(missCash), missCores, spec.DisplayName)
				elseif missCash > 0 then string.format("Need $%s more to unlock %s!", formatCommaInt(missCash), spec.DisplayName)
				else string.format("Need %d more Alien Cores to unlock %s!", missCores, spec.DisplayName)
			GarageNotificationRemote:FireClient(player, "SelectVehicle", false, failMsg, buildGarageSnapshot(player))
			return false, failMsg
		end
		if price > 0 and not trySpendCash(player, price, "UnlockVehicle_" .. vehicleId) then
			local freshCash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
			local shortfall = math.max(1, price - freshCash)
			local failMsg = string.format("Need $%s more to unlock %s!", formatCommaInt(shortfall), spec.DisplayName)
			GarageNotificationRemote:FireClient(player, "SelectVehicle", false, failMsg, buildGarageSnapshot(player))
			return false, failMsg
		end
		if coreCost > 0 then
			local remainingCores = math.max(0, currentCores - coreCost)
			player:SetAttribute("AlienCores", remainingCores)
			UpdatePlayerDataEvent:Fire(player, "SetAlienCores", remainingCores)
			UpdatePlayerDataEvent:Fire(player, { AlienCores = remainingCores })
		end
		unlocked[vehicleId] = true
		justUnlocked = true
		setUnlockedVehiclesMap(player, unlocked)
		player:SetAttribute("LastVehiclePurchased", vehicleId)
		player:SetAttribute("LastVehiclePurchasedAt", os.clock())
		UpdatePlayerDataEvent:Fire(player, "UnlockVehicle", vehicleId)
		SavePlayerDataEvent:Fire(player, "UnlockVehicle")
	elseif not unlocked[vehicleId] then
		unlocked[vehicleId] = true
		setUnlockedVehiclesMap(player, unlocked)
	end

	local previousId = normalizeVehicleId(player:GetAttribute("EquippedVehicle")) or "Compact"
	player:SetAttribute("EquippedVehicle", vehicleId)
	player:SetAttribute("SelectedVehicle", vehicleId)

	if type(optionalPaintIndex) == "number" then
		local paintIdx = math.clamp(math.floor(optionalPaintIndex), 1, MAX_PAINT_INDEX)
		local unlockedPaints = getUnlockedPaints(player)
		if unlockedPaints[tostring(paintIdx)] then
			player:SetAttribute("VehiclePaintIndex", paintIdx)
			player:SetAttribute("SelectedPaint", paintIdx)
			UpdatePlayerDataEvent:Fire(player, "SelectedPaint", paintIdx)
		end
	else
		local perVehMap = getOrInitPlayerVehicleCustomizations(player)
		local savedCustom = perVehMap[vehicleId]
		if savedCustom then
			local unlockedPaints = getUnlockedPaints(player)
			local unlockedFinishes = getUnlockedFinishes(player)
			local unlockedRims = getUnlockedRims(player)
			local unlockedGlows = getUnlockedUnderglows(player)
			if unlockedPaints[tostring(savedCustom.Paint)] then
				player:SetAttribute("VehiclePaintIndex", savedCustom.Paint)
				player:SetAttribute("SelectedPaint", savedCustom.Paint)
			end
			if unlockedFinishes[savedCustom.Finish] then
				player:SetAttribute("VehicleFinish", savedCustom.Finish)
			end
			if unlockedRims[tostring(savedCustom.Rims)] then
				player:SetAttribute("VehicleRimIndex", savedCustom.Rims)
			end
			if unlockedGlows[tostring(savedCustom.Underglow)] then
				player:SetAttribute("VehicleUnderglowIndex", savedCustom.Underglow)
			end
		end
	end

	recomputeAndApplyStats(player, true)
	UpdatePlayerDataEvent:Fire(player, "EquipVehicle", vehicleId)

	spawnOrRefreshPlayerVehicle(player, vehicleId, previousId ~= vehicleId or findPlayerVehicleModel(player) == nil)
	if justUnlocked or previousId ~= vehicleId then
		triggerVehicleMorphCelebration(player, spec, justUnlocked)
	end

	local msg = if justUnlocked
		then string.format("UNLOCKED & EQUIPPED %s!", spec.DisplayName)
		else string.format("EQUIPPED %s!", spec.DisplayName)

	StyleCalloutRemote:FireClient(player, {
		Callout = msg,
		Multiplier = tonumber(player:GetAttribute("ComboMultiplier")) or 1,
		ComboCount = tonumber(player:GetAttribute("ComboCount")) or 0,
		CashAwarded = 0,
	})
	GarageNotificationRemote:FireClient(player, "SelectVehicle", true, msg, buildGarageSnapshot(player))
	return true, msg
end

-- 1-TAP & DRIVE-ON INSTANT CAR UNLOCK + LIVE 3D MORPH (Remotes.QuickUnlockNextVehicle)
local function getPlayerWorldPosition(player: Player): Vector3
	local veh = findPlayerVehicleModel(player)
	if veh then
		if veh.PrimaryPart then
			return veh.PrimaryPart.Position
		end
		local ok, piv = pcall(function()
			return veh:GetPivot()
		end)
		if ok and typeof(piv) == "CFrame" then
			return piv.Position
		end
	end
	if player.Character then
		local hrp = player.Character:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			return hrp.Position
		end
	end
	return Vector3.new(0, 0.5, -38)
end

local function firePlayerEnteredSafeBay(player: Player, padPos: Vector3?)
	local resolvedPos = if typeof(padPos) == "Vector3" then padPos else getPlayerWorldPosition(player)
	PlayerEnteredSafeBayEvent:Fire(player, resolvedPos)
end

local function findLowestPricedUnownedVehicle(player: Player): (string?, number)
	syncCatalogFromGameConfig()
	local unlocked = getUnlockedVehiclesMap(player)
	local bestId: string? = nil
	local bestPrice = math.huge
	for _, vid in ipairs(CANONICAL_VEHICLE_ORDER) do
		if not unlocked[vid] then
			local p = getVehiclePrice(vid)
			if p < bestPrice then
				bestPrice = p
				bestId = vid
			end
		end
	end
	if not bestId then
		return nil, 0
	end
	return bestId, math.max(0, math.floor(bestPrice))
end

local function quickUnlockNextVehicle(player: Player, optionalTargetVehicleId: any, optionalSafeBayPos: Vector3?): { [string]: any }
	syncCatalogFromGameConfig()
	local unlocked = getUnlockedVehiclesMap(player)
	local currentEq = normalizeVehicleId(player:GetAttribute("EquippedVehicle")) or "Compact"

	local targetId: string? = nil
	if optionalTargetVehicleId ~= nil and tostring(optionalTargetVehicleId) ~= "" then
		local cand = normalizeVehicleId(optionalTargetVehicleId)
		if cand and VEHICLE_CATALOG[cand] then
			targetId = cand
		end
	end

	if not targetId then
		local lowestId, _lowestPrice = findLowestPricedUnownedVehicle(player)
		targetId = lowestId
	end

	if not targetId or not VEHICLE_CATALOG[targetId] then
		return {
			Success = false,
			AllOwned = true,
			VehicleId = currentEq,
			Message = "ALL VEHICLES UNLOCKED!",
			Snapshot = buildGarageSnapshot(player),
		}
	end

	local spec = VEHICLE_CATALOG[targetId]
	local price = getVehiclePrice(targetId)
	local coreCost = getVehicleCoreCost(targetId)
	spec.Price = price
	spec.CoreCost = coreCost

	-- Unowned Robux-Only Exotic vehicle cannot be unlocked via cash QuickUnlock
	if not unlocked[targetId] and isRobuxOnlyVehicle(spec, price, coreCost) then
		local robuxMsg = string.format("Unlock %s (%d R$) in the VIP Store!", spec.DisplayName, tonumber(spec.RobuxPrice) or 249)
		GarageNotificationRemote:FireClient(player, "QuickUnlockNextVehicle", false, robuxMsg, buildGarageSnapshot(player))
		return {
			Success = false,
			JustUnlocked = false,
			IsRobuxExotic = true,
			VehicleId = targetId,
			DisplayName = spec.DisplayName,
			SmashTier = spec.BaseSmashTier,
			Price = tonumber(spec.RobuxPrice) or 249,
			Message = robuxMsg,
			Snapshot = buildGarageSnapshot(player),
		}
	end

	-- Already owned: equip & morph live on the road immediately!
	if unlocked[targetId] or (price <= 0 and coreCost <= 0) then
		if not unlocked[targetId] then
			unlocked[targetId] = true
			setUnlockedVehiclesMap(player, unlocked)
			UpdatePlayerDataEvent:Fire(player, "UnlockVehicle", targetId)
		end

		player:SetAttribute("EquippedVehicle", targetId)
		player:SetAttribute("SelectedVehicle", targetId)
		recomputeAndApplyStats(player, true)
		UpdatePlayerDataEvent:Fire(player, "EquipVehicle", targetId)
		SavePlayerDataEvent:Fire(player, "QuickEquipVehicle")

		local changedCar = (currentEq ~= targetId) or (findPlayerVehicleModel(player) == nil)
		spawnOrRefreshPlayerVehicle(player, targetId, changedCar)
		if changedCar then
			triggerVehicleMorphCelebration(player, spec, false)
		end

		local msg = string.format("T%d %s!", spec.BaseSmashTier, spec.DisplayName)
		StyleCalloutRemote:FireClient(player, {
			Callout = msg,
			Multiplier = tonumber(player:GetAttribute("ComboMultiplier")) or 1,
			ComboCount = tonumber(player:GetAttribute("ComboCount")) or 0,
			CashAwarded = 0,
		})
		GarageNotificationRemote:FireClient(player, "QuickUnlockNextVehicle", true, msg, buildGarageSnapshot(player))
		firePlayerEnteredSafeBay(player, optionalSafeBayPos)
		return {
			Success = true,
			JustUnlocked = false,
			Equipped = true,
			VehicleId = targetId,
			DisplayName = spec.DisplayName,
			SmashTier = spec.BaseSmashTier,
			Price = price,
			CoreCost = coreCost,
			Message = msg,
			Snapshot = buildGarageSnapshot(player),
		}
	end

	-- Unowned: verify cash & Alien Cores, deduct, unlock, persist immediately, and morph at exact current road CFrame & heading!
	local currentCores = math.max(0, math.floor(tonumber(player:GetAttribute("AlienCores")) or 0))
	local currentCashPre = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
	if currentCashPre < price or currentCores < coreCost then
		local missCash = math.max(0, price - currentCashPre)
		local missCores = math.max(0, coreCost - currentCores)
		local progressMsg = if coreCost > 0
			then string.format("$%s/$%s | %d/%d Cores", formatCommaInt(currentCashPre), formatCommaInt(price), currentCores, coreCost)
			else string.format("$%s / $%s", formatCommaInt(currentCashPre), formatCommaInt(price))
		return {
			Success = false,
			JustUnlocked = false,
			VehicleId = targetId,
			DisplayName = spec.DisplayName,
			SmashTier = spec.BaseSmashTier,
			Price = price,
			CoreCost = coreCost,
			Cash = currentCashPre,
			AlienCores = currentCores,
			Shortfall = missCash,
			ShortfallCores = missCores,
			Message = progressMsg,
			Snapshot = buildGarageSnapshot(player),
		}
	end

	if price > 0 and not trySpendCash(player, price, "QuickUnlock_" .. targetId) then
		local freshCash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
		local progressMsg = string.format("$%s / $%s", formatCommaInt(freshCash), formatCommaInt(price))
		return {
			Success = false,
			JustUnlocked = false,
			VehicleId = targetId,
			DisplayName = spec.DisplayName,
			SmashTier = spec.BaseSmashTier,
			Price = price,
			CoreCost = coreCost,
			Cash = freshCash,
			Shortfall = math.max(1, price - freshCash),
			Message = progressMsg,
			Snapshot = buildGarageSnapshot(player),
		}
	end

	if coreCost > 0 then
		local remainingCores = math.max(0, currentCores - coreCost)
		player:SetAttribute("AlienCores", remainingCores)
		UpdatePlayerDataEvent:Fire(player, "SetAlienCores", remainingCores)
		UpdatePlayerDataEvent:Fire(player, { AlienCores = remainingCores })
	end

	unlocked[targetId] = true
	setUnlockedVehiclesMap(player, unlocked)
	player:SetAttribute("LastVehiclePurchased", targetId)
	player:SetAttribute("LastVehiclePurchasedAt", os.clock())
	player:SetAttribute("EquippedVehicle", targetId)
	player:SetAttribute("SelectedVehicle", targetId)

	recomputeAndApplyStats(player, true)
	UpdatePlayerDataEvent:Fire(player, "UnlockVehicle", targetId)
	UpdatePlayerDataEvent:Fire(player, "EquipVehicle", targetId)
	SavePlayerDataEvent:Fire(player, "QuickUnlockVehicle")

	spawnOrRefreshPlayerVehicle(player, targetId, true)
	triggerVehicleMorphCelebration(player, spec, true)

	local unlockMsg = string.format("NEW T%d CAR: %s!", spec.BaseSmashTier, spec.DisplayName)
	StyleCalloutRemote:FireClient(player, {
		Callout = unlockMsg,
		Multiplier = tonumber(player:GetAttribute("ComboMultiplier")) or 1,
		ComboCount = tonumber(player:GetAttribute("ComboCount")) or 0,
		CashAwarded = 0,
		IsOverdrive = true,
	})
	NotificationRemote:FireClient(player, {
		Title = string.format("T%d UNLOCKED!", spec.BaseSmashTier),
		Message = spec.DisplayName,
		Category = "Success",
		Color = getSmashTierColor(spec.BaseSmashTier),
		Duration = 2.6,
	})
	GarageNotificationRemote:FireClient(player, "QuickUnlockNextVehicle", true, unlockMsg, buildGarageSnapshot(player))
	firePlayerEnteredSafeBay(player, optionalSafeBayPos)

	return {
		Success = true,
		JustUnlocked = true,
		Equipped = true,
		VehicleId = targetId,
		DisplayName = spec.DisplayName,
		SmashTier = spec.BaseSmashTier,
		Price = price,
		Message = unlockMsg,
		Snapshot = buildGarageSnapshot(player),
	}
end

-- PURCHASE OR EQUIP DEMOLITION GADGET (3 Active [Q] + 3 Passive Mods)
local function purchaseOrEquipGadget(player: Player, rawGadgetId: any): (boolean, string)
	syncGadgetsFromGameConfig()
	local gadgetId = resolveGadgetId(rawGadgetId)
	if not gadgetId or not GADGET_CATALOG[gadgetId] then
		return false, "Unknown gadget system."
	end

	local spec = GADGET_CATALOG[gadgetId]
	local unlocked = getUnlockedGadgets(player)
	local cash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
	local boughtNow = false

	if not unlocked[gadgetId] and spec.Price > 0 then
		if not trySpendCash(player, spec.Price, "Gadget_" .. gadgetId) then
			local need = math.max(1, spec.Price - cash)
			local failMsg = string.format("Need $%s more to unlock %s!", formatCommaInt(need), spec.DisplayName)
			GarageNotificationRemote:FireClient(player, "PurchaseOrEquipGadget", false, failMsg, buildGarageSnapshot(player))
			return false, failMsg
		end
		unlocked[gadgetId] = true
		boughtNow = true
		player:SetAttribute("UnlockedGadget_" .. gadgetId, true)
		setSyncedUnlockAttribute(player, "UnlockedGadgets", unlocked)
		UpdatePlayerDataEvent:Fire(player, "UnlockGadget", gadgetId)
	elseif not unlocked[gadgetId] then
		unlocked[gadgetId] = true
		player:SetAttribute("UnlockedGadget_" .. gadgetId, true)
		setSyncedUnlockAttribute(player, "UnlockedGadgets", unlocked)
	end

	if spec.Slot == "Active" then
		player:SetAttribute("EquippedActiveGadget", gadgetId)
		player:SetAttribute("ActiveGadget", gadgetId)
		UpdatePlayerDataEvent:Fire(player, "EquipActiveGadget", gadgetId)
	else
		player:SetAttribute("EquippedPassiveGadget", gadgetId)
		player:SetAttribute("EquippedPassiveMod", gadgetId)
		player:SetAttribute("PassiveGadget", gadgetId)
		UpdatePlayerDataEvent:Fire(player, "EquipPassiveGadget", gadgetId)
	end

	recomputeAndApplyStats(player, false)
	local activeVeh = findPlayerVehicleModel(player)
	if activeVeh then
		applyLiveCustomizationToVehicle(player, activeVeh)
	end

	local slotTag = if spec.Slot == "Active" then "[Q] GADGET" else "PASSIVE MOD"
	local msg = if boughtNow
		then string.format("UNLOCKED & EQUIPPED %s: %s!", slotTag, string.upper(spec.DisplayName))
		else string.format("EQUIPPED %s: %s!", slotTag, string.upper(spec.DisplayName))

	StyleCalloutRemote:FireClient(player, {
		Callout = msg,
		Multiplier = tonumber(player:GetAttribute("ComboMultiplier")) or 1,
		ComboCount = tonumber(player:GetAttribute("ComboCount")) or 0,
		CashAwarded = 0,
	})
	GarageNotificationRemote:FireClient(player, "PurchaseOrEquipGadget", true, msg, buildGarageSnapshot(player))
	return true, msg
end

--------------------------------------------------------------------------------
-- 10B. Wave 11 Alien Defense: 3D Handheld Weapons, 3D Car Roof Turrets,
--      Authoritative Server Shooting & Armory Weapon Purchase / Equip
--------------------------------------------------------------------------------
export type WeaponDef = {
	Id: string,
	Name: string,
	DisplayName: string?,
	ShortName: string,
	Category: string?,
	Tier: number?,
	SpecialEffect: string?,
	TacticalRole: string?,
	BestAgainst: string?,
	Description: string?,
	RecommendedWave: number?,
	MilestoneLevel: number?,
	AttachmentStyle: string?,
	AccentColor: Color3?,
	ReceiverColor: Color3?,
	Handling: number?,
	Level: number,
	RequiredLevel: number,
	MeshTemplate: string,
	Price: number?,
	Cost: number,
	CoreCost: number,
	RobuxPassKey: string?,
	LegacyRobuxPassKey: string?,
	RobuxPrice: number?,
	Damage: number,
	Pellets: number,
	CritMultiplier: number?,
	BurnBonus: number?,
	SplashRadius: number,
	ArmorPierce: number?,
	ChainCount: number,
	SlowFactor: number,
	Cooldown: number?,
	FireInterval: number,
	Range: number,
	BoltColor: Color3,
	Style: string,
}

local FALLBACK_WEAPON_ORDER: { string } = {
	"StarterBlaster",
	"DualShockPistols",
	"PulseRifle",
	"ScatterShotgun",
	"EMPStunCarbine",
	"BurstMarksmanAR",
	"CryoBeam",
	"AcidBioRifle",
	"CryoFreezeCannon",
	"HeavyPlasmaCannon",
	"PlasmaDiscThrower",
	"NapalmFlamer",
	"TeslaCaster",
	"ClusterMortarLauncher",
	"LaserMinigun",
	"RocketPodLauncher",
	"QuantumRailgun",
	"ThermalBeamLance",
	"SniperGaussRifle",
	"NovaLauncher",
	"VoidSingularityRifle",
	"SolarAnnihilator",
	"OmegaDisruptor",
	"OrbitalStrikeDesignator",
}

local FALLBACK_STARTER_WEAPON: WeaponDef = {
	Id = "StarterBlaster",
	Name = "Defender Blaster",
	ShortName = "BLASTER",
	Level = 1,
	RequiredLevel = 1,
	MeshTemplate = "Weapon_StarterBlaster",
	Cost = 0,
	CoreCost = 0,
	Damage = 26,
	Pellets = 1,
	SplashRadius = 0,
	ChainCount = 0,
	SlowFactor = 0,
	FireInterval = 0.25,
	Range = 135,
	BoltColor = Color3.fromRGB(65, 225, 255),
	Style = "Bolt",
}

local lastWeaponFireAt: { [number]: number } = {}
local weaponWorldRayParams = RaycastParams.new()
weaponWorldRayParams.FilterType = Enum.RaycastFilterType.Exclude
weaponWorldRayParams.IgnoreWater = true

local function getWeaponOrderList(): { string }
	if GameConfig and type(GameConfig.WeaponOrder) == "table" and #GameConfig.WeaponOrder > 0 then
		local out: { string } = {}
		for _, wid in ipairs(GameConfig.WeaponOrder) do
			if type(wid) == "string" and wid ~= "" then
				table.insert(out, wid)
			end
		end
		if #out > 0 then
			return out
		end
	end
	return FALLBACK_WEAPON_ORDER
end

local function resolveWeaponId(rawId: any): string?
	if type(rawId) ~= "string" or rawId == "" then
		return nil
	end
	local trimmed = (string.gsub(rawId, "^%s*(.-)%s*$", "%1"))
	if trimmed == "" then
		return nil
	end
	if GameConfig and type(GameConfig.Weapons) == "table" then
		if GameConfig.Weapons[trimmed] ~= nil then
			return trimmed
		end
		local lower = string.lower(trimmed)
		for wid in pairs(GameConfig.Weapons) do
			if type(wid) == "string" and string.lower(wid) == lower then
				return wid
			end
		end
	else
		local lower = string.lower(trimmed)
		for _, wid in ipairs(FALLBACK_WEAPON_ORDER) do
			if string.lower(wid) == lower then
				return wid
			end
		end
	end
	return nil
end

local function getWeaponConfigById(weaponId: string?): WeaponDef
	local key = resolveWeaponId(weaponId) or "StarterBlaster"
	if GameConfig and type(GameConfig.GetWeaponConfig) == "function" then
		local ok, cfg = pcall(GameConfig.GetWeaponConfig, key)
		if ok and type(cfg) == "table" then
			return cfg :: WeaponDef
		end
	end
	if GameConfig and type(GameConfig.Weapons) == "table" and type(GameConfig.Weapons[key]) == "table" then
		return GameConfig.Weapons[key] :: WeaponDef
	end
	return FALLBACK_STARTER_WEAPON
end

local function playerHasVipOmegaPass(player: Player): boolean
	return player:GetAttribute("VIPOmegaDisruptor") == true
		or player:GetAttribute("Pass_VIPOmegaDisruptor") == true
		or player:GetAttribute("OmegaDisruptorPass") == true
		or player:GetAttribute("Pass_OmegaDisruptorPass") == true
end

local function playerHasMythicWeaponPass(player: Player, weaponId: string): boolean
	if weaponId == "OmegaDisruptor" then
		return playerHasVipOmegaPass(player)
	elseif weaponId == "VoidSingularityRifle" then
		return player:GetAttribute("VoidSingularityPass") == true
			or player:GetAttribute("Pass_VoidSingularityPass") == true
	elseif weaponId == "SolarAnnihilator" then
		return player:GetAttribute("SolarAnnihilatorPass") == true
			or player:GetAttribute("Pass_SolarAnnihilatorPass") == true
	end
	return false
end

local function getPlayerOwnedWeaponsMap(player: Player): { [string]: boolean }
	local owned: { [string]: boolean } = {
		StarterBlaster = true,
	}
	local rawCsv = tostring(player:GetAttribute("OwnedWeaponsCSV") or "")
	if rawCsv ~= "" then
		for tok in string.gmatch(rawCsv, "([^,%s\"'%[%]]+)") do
			local wid = resolveWeaponId(tok)
			if wid then
				owned[wid] = true
			end
		end
	end
	for _, rawJson in ipairs({ player:GetAttribute("OwnedWeaponsJson"), player:GetAttribute("OwnedWeapons") }) do
		if type(rawJson) == "string" and rawJson ~= "" then
			local ok, decoded = pcall(HttpService.JSONDecode, HttpService, rawJson)
			if ok and type(decoded) == "table" then
				for k, v in pairs(decoded) do
					local cand = if type(k) == "number" and type(v) == "string"
						then v
						elseif type(k) == "string" and v == true then k
						else nil
					if cand then
						local wid = resolveWeaponId(cand)
						if wid then
							owned[wid] = true
						end
					end
				end
			end
		end
	end
	for _, wid in ipairs(getWeaponOrderList()) do
		if player:GetAttribute("UnlockedWeapon_" .. wid) == true
			or player:GetAttribute("OwnedWeapon_" .. wid) == true
			or player:GetAttribute("MilestoneUnlocked_" .. wid) == true
		then
			owned[wid] = true
		end
	end
	if playerHasMythicWeaponPass(player, "VoidSingularityRifle") then
		owned.VoidSingularityRifle = true
	end
	if playerHasMythicWeaponPass(player, "SolarAnnihilator") then
		owned.SolarAnnihilator = true
	end
	if playerHasMythicWeaponPass(player, "OmegaDisruptor") then
		owned.OmegaDisruptor = true
	end
	return owned
end

local function encodePlayerOwnedWeaponsCSV(ownedMap: { [string]: boolean }): string
	local ordered: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, wid in ipairs(getWeaponOrderList()) do
		if (wid == "StarterBlaster" or ownedMap[wid] == true) and not seen[wid] then
			seen[wid] = true
			table.insert(ordered, wid)
		end
	end
	for wid, isOn in pairs(ownedMap) do
		if isOn == true and not seen[wid] then
			local resolved = resolveWeaponId(wid)
			if resolved and not seen[resolved] then
				seen[resolved] = true
				table.insert(ordered, resolved)
			end
		end
	end
	if #ordered == 0 then
		return "StarterBlaster"
	end
	return table.concat(ordered, ",")
end

local function syncPlayerWeaponAttributes(player: Player, ownedMap: { [string]: boolean }, equippedId: string): string
	ownedMap.StarterBlaster = true
	local resolvedEq = resolveWeaponId(equippedId) or "StarterBlaster"
	if not ownedMap[resolvedEq] then
		resolvedEq = "StarterBlaster"
	end
	local wCfg = getWeaponConfigById(resolvedEq)
	local csv = encodePlayerOwnedWeaponsCSV(ownedMap)
	player:SetAttribute("OwnedWeaponsCSV", csv)
	setSyncedUnlockAttribute(player, "OwnedWeapons", ownedMap)
	for _, wid in ipairs(getWeaponOrderList()) do
		local isOwned = (wid == "StarterBlaster") or (ownedMap[wid] == true)
		player:SetAttribute("UnlockedWeapon_" .. wid, isOwned)
		player:SetAttribute("OwnedWeapon_" .. wid, isOwned)
	end
	player:SetAttribute("EquippedWeapon", resolvedEq)
	player:SetAttribute("WeaponLevel", wCfg.Level)
	return csv
end

local function getAuthoritativeEquippedWeaponId(player: Player): string
	local owned = getPlayerOwnedWeaponsMap(player)
	local candidate = resolveWeaponId(player:GetAttribute("EquippedWeapon"))
	if candidate and owned[candidate] == true then
		return candidate
	end
	return "StarterBlaster"
end

local function configureNonPhysicalWeaponPart(p: BasePart)
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CastShadow = false
end

local function buildWeaponVisualBody(weaponCfg: WeaponDef, scaleMult: number): (BasePart, { BasePart }, number)
	local extraParts: { BasePart } = {}
	local boltColor = if typeof(weaponCfg.BoltColor) == "Color3"
		then weaponCfg.BoltColor
		else Color3.fromRGB(65, 225, 255)
	local accentColor = if typeof(weaponCfg.AccentColor) == "Color3"
		then (weaponCfg.AccentColor :: Color3)
		else boltColor
	local attachStyle = tostring(weaponCfg.AttachmentStyle or "")
	local darkTitanium = Color3.fromRGB(28, 34, 44)
	local brushedSteel = Color3.fromRGB(64, 74, 90)
	local warmGold = Color3.fromRGB(245, 198, 48)
	local warheadRed = Color3.fromRGB(235, 58, 48)

	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local meshName = tostring(weaponCfg.MeshTemplate or "Weapon_StarterBlaster")
	local templateInst = if meshTemplates then meshTemplates:FindFirstChild(meshName) else nil
	if not templateInst and meshTemplates then
		local fallbackCandidates = {
			"Weapon_AlienSingularityGun",
			"Weapon_CryoFreezeCannon",
			"Weapon_FPSAssaultRifle",
			"Weapon_FPSPlasmaShotgun",
			"Weapon_HeavyPlasmaCannon",
			"Weapon_PlasmaDiscThrower",
			"Weapon_PulseRifle",
			"Weapon_RocketPodLauncher",
			"Weapon_RotaryMinigun",
			"Weapon_SniperGaussRifle",
			"Weapon_StarterBlaster",
			"Weapon_TeslaRailgun",
			"Weapon_ThermalBeamLance",
		}
		for _, fbName in ipairs(fallbackCandidates) do
			local found = meshTemplates:FindFirstChild(fbName)
			if found then
				templateInst = found
				break
			end
		end
	end

	local corePart: BasePart
	local barrelHalfLen = 1.1 * scaleMult

	if templateInst and templateInst:IsA("BasePart") then
		local cloned = templateInst:Clone()
		cloned.Name = "WeaponMeshBody"
		local baseSize = cloned.Size
		local maxZ = 3.65
		local zScale = if baseSize.Z > maxZ then (maxZ / baseSize.Z) else 1.0
		cloned.Size = Vector3.new(
			math.max(0.28, baseSize.X * zScale * scaleMult),
			math.max(0.45, baseSize.Y * zScale * scaleMult),
			math.max(1.25, baseSize.Z * zScale * scaleMult)
		)
		if attachStyle == "SolarGoldPrisms" then
			cloned.Color = warmGold
		elseif attachStyle == "IncendiaryFuelTorch" then
			cloned.Color = Color3.fromRGB(72, 34, 24)
		end
		configureNonPhysicalWeaponPart(cloned)
		corePart = cloned
		barrelHalfLen = cloned.Size.Z * 0.5
	else
		local receiver = Instance.new("Part")
		receiver.Name = "WeaponMeshBody"
		receiver.Size = Vector3.new(0.46 * scaleMult, 0.78 * scaleMult, 1.95 * scaleMult)
		receiver.Color = if typeof(weaponCfg.ReceiverColor) == "Color3" then (weaponCfg.ReceiverColor :: Color3) else Color3.fromRGB(34, 42, 56)
		receiver.Material = Enum.Material.Metal
		receiver.Reflectance = 0.16
		receiver.TopSurface = Enum.SurfaceType.Smooth
		receiver.BottomSurface = Enum.SurfaceType.Smooth
		configureNonPhysicalWeaponPart(receiver)
		corePart = receiver
		barrelHalfLen = receiver.Size.Z * 0.5

		local upperRail = Instance.new("Part")
		upperRail.Name = "SciFiEnergyRail"
		upperRail.Size = Vector3.new(0.24 * scaleMult, 0.22 * scaleMult, 1.55 * scaleMult)
		upperRail.Color = accentColor
		upperRail.Material = Enum.Material.Neon
		upperRail.TopSurface = Enum.SurfaceType.Smooth
		upperRail.BottomSurface = Enum.SurfaceType.Smooth
		configureNonPhysicalWeaponPart(upperRail)
		upperRail.CFrame = receiver.CFrame * CFrame.new(0, 0.34 * scaleMult, -0.10 * scaleMult)
		table.insert(extraParts, upperRail)
	end

	local function addExtra(
		name: string,
		size: Vector3,
		relCF: CFrame,
		col: Color3,
		mat: Enum.Material,
		shape: Enum.PartType?,
		refl: number?
	): Part
		local p = Instance.new("Part")
		p.Name = name
		if shape then
			p.Shape = shape
		end
		p.Size = size
		p.Color = col
		p.Material = mat
		if refl then
			p.Reflectance = refl
		elseif mat == Enum.Material.Metal then
			p.Reflectance = 0.16
		end
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		configureNonPhysicalWeaponPart(p)
		p.CFrame = corePart.CFrame * relCF
		table.insert(extraParts, p)
		return p
	end

	local muzzleExtraZ = 0.0

	-- Distinct high-detail 3D attachment kits across all 24 weapon archetypes (3rd-person hands & car roof turrets)
	if attachStyle == "TacticalLaserSidearm" then
		addExtra("UnderbarrelLaserHousing", Vector3.new(0.22 * scaleMult, 0.18 * scaleMult, 0.62 * scaleMult), CFrame.new(0, -corePart.Size.Y * 0.34, -barrelHalfLen * 0.42), darkTitanium, Enum.Material.Metal)
		addExtra("UnderbarrelLaserEmitter", Vector3.new(0.10 * scaleMult, 0.12 * scaleMult, 0.12 * scaleMult), CFrame.new(0, -corePart.Size.Y * 0.34, -(barrelHalfLen * 0.42 + 0.32 * scaleMult)) * CFrame.Angles(0, math.rad(90), 0), accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
		addExtra("SlideCompensatorHood", Vector3.new(0.26 * scaleMult, 0.24 * scaleMult, 0.28 * scaleMult), CFrame.new(0, 0.12 * scaleMult, -(barrelHalfLen + 0.08 * scaleMult)), brushedSteel, Enum.Material.Metal, nil, 0.22)
		addExtra("TopMicroReflexSight", Vector3.new(0.16 * scaleMult, 0.14 * scaleMult, 0.22 * scaleMult), CFrame.new(0, corePart.Size.Y * 0.50, 0.12 * scaleMult), accentColor, Enum.Material.Neon)
		muzzleExtraZ = 0.14 * scaleMult
	elseif attachStyle == "AkimboTwinBarrel" then
		local twinX = -corePart.Size.X * 1.18
		addExtra("TwinShockSideBarrel", corePart.Size * Vector3.new(0.86, 0.86, 0.96), CFrame.new(twinX, 0, 0), Color3.fromRGB(32, 42, 60), Enum.Material.Metal)
		addExtra("TwinShockBridgeYoke", Vector3.new(math.abs(twinX), 0.14 * scaleMult, 0.38 * scaleMult), CFrame.new(twinX * 0.5, -0.04 * scaleMult, -0.06 * scaleMult), darkTitanium, Enum.Material.Metal)
		for _, xOff in ipairs({ 0.0, twinX }) do
			addExtra("ShockArcRail", Vector3.new(0.12 * scaleMult, 0.12 * scaleMult, corePart.Size.Z * 0.72), CFrame.new(xOff, corePart.Size.Y * 0.44, -0.08 * scaleMult), accentColor, Enum.Material.Neon)
			addExtra("ShockUnderCapacitor", Vector3.new(0.46 * scaleMult, 0.16 * scaleMult, 0.16 * scaleMult), CFrame.new(xOff, -corePart.Size.Y * 0.34, -barrelHalfLen * 0.38) * CFrame.Angles(0, math.rad(90), 0), boltColor, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
	elseif attachStyle == "CompactSuppressorSMG" then
		addExtra("TacticalSuppressorBody", Vector3.new(0.78 * scaleMult, 0.26 * scaleMult, 0.26 * scaleMult), CFrame.new(0, 0.08 * scaleMult, -(barrelHalfLen + 0.34 * scaleMult)) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		addExtra("SuppressorVentCollar", Vector3.new(0.14 * scaleMult, 0.30 * scaleMult, 0.30 * scaleMult), CFrame.new(0, 0.08 * scaleMult, -(barrelHalfLen + 0.12 * scaleMult)) * CFrame.Angles(0, math.rad(90), 0), accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
		addExtra("AngledForegrip", Vector3.new(0.18 * scaleMult, 0.34 * scaleMult, 0.20 * scaleMult), CFrame.new(0, -corePart.Size.Y * 0.44, -barrelHalfLen * 0.42) * CFrame.Angles(math.rad(22), 0, 0), darkTitanium, Enum.Material.Metal)
		addExtra("HoloSightFrame", Vector3.new(0.20 * scaleMult, 0.18 * scaleMult, 0.30 * scaleMult), CFrame.new(0, corePart.Size.Y * 0.52, 0.06 * scaleMult), brushedSteel, Enum.Material.Metal)
		muzzleExtraZ = 0.68 * scaleMult
	elseif attachStyle == "HoloTacticalAR" then
		addExtra("HoloReflexHood", Vector3.new(0.24 * scaleMult, 0.22 * scaleMult, 0.36 * scaleMult), CFrame.new(0, corePart.Size.Y * 0.54, 0.04 * scaleMult), darkTitanium, Enum.Material.Metal)
		addExtra("HoloReflexLens", Vector3.new(0.18 * scaleMult, 0.16 * scaleMult, 0.08 * scaleMult), CFrame.new(0, corePart.Size.Y * 0.54, 0.04 * scaleMult), accentColor, Enum.Material.Neon)
		for _, side in ipairs({ -1, 1 }) do
			addExtra("CryoHeatPipe", Vector3.new(0.68 * scaleMult, 0.12 * scaleMult, 0.12 * scaleMult), CFrame.new(side * (corePart.Size.X * 0.56), 0.06 * scaleMult, -barrelHalfLen * 0.32) * CFrame.Angles(0, math.rad(90), 0), accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
		addExtra("CryoMuzzleDiffuser", Vector3.new(0.26 * scaleMult, 0.28 * scaleMult, 0.28 * scaleMult), CFrame.new(0, 0.10 * scaleMult, -(barrelHalfLen + 0.10 * scaleMult)) * CFrame.Angles(0, math.rad(90), 0), brushedSteel, Enum.Material.Metal, Enum.PartType.Cylinder)
		muzzleExtraZ = 0.18 * scaleMult
	elseif attachStyle == "BreacherPump" then
		addExtra("BreacherUnderPump", Vector3.new(0.34 * scaleMult, 0.24 * scaleMult, 0.82 * scaleMult), CFrame.new(0, -corePart.Size.Y * 0.36, -barrelHalfLen * 0.36), darkTitanium, Enum.Material.Metal)
		addExtra("BreacherChokeShroud", Vector3.new(0.38 * scaleMult, 0.34 * scaleMult, 0.34 * scaleMult), CFrame.new(0, 0.08 * scaleMult, -(barrelHalfLen + 0.06 * scaleMult)), brushedSteel, Enum.Material.Metal)
		for shellIdx = 1, 3 do
			local zPos = (-0.24 + (shellIdx - 1) * 0.22) * scaleMult
			addExtra("SidePlasmaShell_" .. tostring(shellIdx), Vector3.new(0.24 * scaleMult, 0.11 * scaleMult, 0.11 * scaleMult), CFrame.new(corePart.Size.X * 0.58, 0.06 * scaleMult, zPos) * CFrame.Angles(0, math.rad(90), 0), accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
		end
	elseif attachStyle == "CryoFrostCanister" or attachStyle == "IncendiaryFuelTorch" then
		-- Twin ribbed pressurized side tanks + braided manifold bridge + shrouded nozzle collar
		local isTorch = (attachStyle == "IncendiaryFuelTorch")
		local tankCol = if isTorch then Color3.fromRGB(255, 98, 28) else Color3.fromRGB(108, 228, 255)
		local tankBodyCol = if isTorch then Color3.fromRGB(156, 46, 26) else Color3.fromRGB(48, 96, 128)
		local tankOffsetX = corePart.Size.X * 0.68 + 0.08 * scaleMult
		for _, side in ipairs({ -1, 1 }) do
			local sideTag = if side < 0 then "L" else "R"
			addExtra("SidePressurizedTank_" .. sideTag, Vector3.new(0.92 * scaleMult, 0.30 * scaleMult, 0.30 * scaleMult), CFrame.new(side * tankOffsetX, -0.04 * scaleMult, 0.04 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), tankBodyCol, Enum.Material.Metal, Enum.PartType.Cylinder, 0.20)
			addExtra("TankGlowCore_" .. sideTag, Vector3.new(0.76 * scaleMult, 0.24 * scaleMult, 0.24 * scaleMult), CFrame.new(side * (tankOffsetX + side * 0.03 * scaleMult), -0.04 * scaleMult, 0.04 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), tankCol, Enum.Material.Neon, Enum.PartType.Cylinder)
			for ribIdx = -1, 1 do
				addExtra(
					string.format("TankPressureRib_%s_%d", sideTag, ribIdx + 2),
					Vector3.new(0.08 * scaleMult, 0.34 * scaleMult, 0.34 * scaleMult),
					CFrame.new(side * tankOffsetX, -0.04 * scaleMult, (0.04 + ribIdx * 0.28) * scaleMult) * CFrame.Angles(0, math.rad(90), 0),
					darkTitanium,
					Enum.Material.Metal,
					Enum.PartType.Cylinder
				)
			end
		end
		addExtra("BraidedManifoldBridge", Vector3.new(tankOffsetX * 2.05, 0.14 * scaleMult, 0.22 * scaleMult), CFrame.new(0, corePart.Size.Y * 0.42, -0.08 * scaleMult), brushedSteel, Enum.Material.Metal, nil, 0.24)
		for _, side in ipairs({ -1, 1 }) do
			addExtra("ManifoldRiser_" .. tostring(side), Vector3.new(0.12 * scaleMult, corePart.Size.Y * 0.46, 0.16 * scaleMult), CFrame.new(side * tankOffsetX, corePart.Size.Y * 0.18, -0.08 * scaleMult), brushedSteel, Enum.Material.Metal)
		end
		addExtra("ManifoldGaugePod", Vector3.new(0.18 * scaleMult, 0.20 * scaleMult, 0.20 * scaleMult), CFrame.new(0, corePart.Size.Y * 0.50, -0.08 * scaleMult) * CFrame.Angles(0, 0, math.rad(90)), tankCol, Enum.Material.Neon, Enum.PartType.Cylinder)
		addExtra("ShroudedNozzleCollar", Vector3.new(0.42 * scaleMult, 0.42 * scaleMult, 0.42 * scaleMult), CFrame.new(0, 0.08 * scaleMult, -(barrelHalfLen + 0.16 * scaleMult)) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		addExtra("NozzleInjectorRing", Vector3.new(0.12 * scaleMult, 0.34 * scaleMult, 0.34 * scaleMult), CFrame.new(0, 0.08 * scaleMult, -(barrelHalfLen + 0.32 * scaleMult)) * CFrame.Angles(0, math.rad(90), 0), tankCol, Enum.Material.Neon, Enum.PartType.Cylinder)
		muzzleExtraZ = 0.34 * scaleMult
	elseif attachStyle == "MarksmanACOGBarrel" then
		addExtra("PrecisionOpticScope", Vector3.new(0.72 * scaleMult, 0.22 * scaleMult, 0.22 * scaleMult), CFrame.new(0, corePart.Size.Y * 0.58, -0.05 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		addExtra("ScopeObjectiveBell", Vector3.new(0.16 * scaleMult, 0.28 * scaleMult, 0.28 * scaleMult), CFrame.new(0, corePart.Size.Y * 0.58, -0.42 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		addExtra("ScopeObjectiveLens", Vector3.new(0.06 * scaleMult, 0.22 * scaleMult, 0.22 * scaleMult), CFrame.new(0, corePart.Size.Y * 0.58, -0.48 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
		addExtra("MarksmanMuzzleBrake", Vector3.new(0.24 * scaleMult, 0.22 * scaleMult, 0.34 * scaleMult), CFrame.new(0, 0.10 * scaleMult, -(barrelHalfLen + 0.14 * scaleMult)), brushedSteel, Enum.Material.Metal)
		muzzleExtraZ = 0.26 * scaleMult
	elseif attachStyle == "LongRangeGaussOptic" or attachStyle == "QuantumAcceleratorRails" then
		-- Dual parallel magnetic accelerator rails + objective bell scope lenses + barrel compensator brake
		local isGaussSniper = (attachStyle == "LongRangeGaussOptic")
		local railLen = (if isGaussSniper then 1.38 else 1.26) * scaleMult
		local railCenterZ = -(barrelHalfLen * 0.52 + 0.16 * scaleMult)
		for _, side in ipairs({ -1, 1 }) do
			local sideTag = if side < 0 then "L" else "R"
			addExtra("MagneticAccelOuterRail_" .. sideTag, Vector3.new(0.12 * scaleMult, 0.16 * scaleMult, railLen), CFrame.new(side * (corePart.Size.X * 0.46), 0.14 * scaleMult, railCenterZ), darkTitanium, Enum.Material.Metal, nil, 0.22)
			addExtra("MagneticAccelFluxCore_" .. sideTag, Vector3.new(0.07 * scaleMult, 0.09 * scaleMult, railLen * 0.94), CFrame.new(side * (corePart.Size.X * 0.34), 0.14 * scaleMult, railCenterZ), accentColor, Enum.Material.Neon)
		end
		for bridgeIdx = 1, 3 do
			local bZ = railCenterZ + (bridgeIdx - 2) * (railLen * 0.32)
			addExtra("AcceleratorBridgeClamp_" .. tostring(bridgeIdx), Vector3.new(corePart.Size.X * 1.04, 0.08 * scaleMult, 0.12 * scaleMult), CFrame.new(0, 0.24 * scaleMult, bZ), brushedSteel, Enum.Material.Metal)
		end
		local scopeLen = if isGaussSniper then 1.08 else 0.78
		local scopeY = corePart.Size.Y * 0.60
		addExtra("GaussOpticTube", Vector3.new(scopeLen * scaleMult, 0.22 * scaleMult, 0.22 * scaleMult), CFrame.new(0, scopeY, -0.04 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		addExtra("GaussFrontObjectiveBell", Vector3.new(0.22 * scaleMult, 0.32 * scaleMult, 0.32 * scaleMult), CFrame.new(0, scopeY, -(0.04 + scopeLen * 0.50) * scaleMult) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		addExtra("GaussFrontObjectiveLens", Vector3.new(0.06 * scaleMult, 0.26 * scaleMult, 0.26 * scaleMult), CFrame.new(0, scopeY, -(0.04 + scopeLen * 0.58) * scaleMult) * CFrame.Angles(0, math.rad(90), 0), accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
		addExtra("GaussRearEyepieceBell", Vector3.new(0.16 * scaleMult, 0.27 * scaleMult, 0.27 * scaleMult), CFrame.new(0, scopeY, (-0.04 + scopeLen * 0.50) * scaleMult) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		addExtra("GaussRearEyepieceLens", Vector3.new(0.05 * scaleMult, 0.20 * scaleMult, 0.20 * scaleMult), CFrame.new(0, scopeY, (-0.04 + scopeLen * 0.56) * scaleMult) * CFrame.Angles(0, math.rad(90), 0), boltColor, Enum.Material.Neon, Enum.PartType.Cylinder)
		for _, mZ in ipairs({ -0.24, 0.18 }) do
			addExtra("GaussOpticRiser", Vector3.new(0.14 * scaleMult, 0.20 * scaleMult, 0.12 * scaleMult), CFrame.new(0, corePart.Size.Y * 0.44, mZ * scaleMult), brushedSteel, Enum.Material.Metal)
		end
		local brakeZ = -(barrelHalfLen + 0.24 * scaleMult)
		addExtra("BarrelCompensatorBrake", Vector3.new(0.36 * scaleMult, 0.26 * scaleMult, 0.42 * scaleMult), CFrame.new(0, 0.12 * scaleMult, brakeZ), darkTitanium, Enum.Material.Metal, nil, 0.22)
		addExtra("CompensatorBaffleSlot", Vector3.new(0.40 * scaleMult, 0.10 * scaleMult, 0.22 * scaleMult), CFrame.new(0, 0.12 * scaleMult, brakeZ), accentColor, Enum.Material.Neon)
		muzzleExtraZ = 0.42 * scaleMult
	elseif attachStyle == "OverchargedPlasmaCoils" then
		for _, side in ipairs({ -1, 1 }) do
			local sideTag = if side < 0 then "L" else "R"
			addExtra("OverchargedPlasmaCoil_" .. sideTag, Vector3.new(0.18 * scaleMult, 0.28 * scaleMult, 0.96 * scaleMult), CFrame.new(side * (corePart.Size.X * 0.62), 0.10 * scaleMult, -0.10 * scaleMult), accentColor, Enum.Material.Neon)
			for ribIdx = -1, 1 do
				addExtra(
					string.format("PlasmaContainmentRib_%s_%d", sideTag, ribIdx + 2),
					Vector3.new(0.24 * scaleMult, 0.34 * scaleMult, 0.10 * scaleMult),
					CFrame.new(side * (corePart.Size.X * 0.62), 0.10 * scaleMult, (-0.10 + ribIdx * 0.30) * scaleMult),
					darkTitanium,
					Enum.Material.Metal
				)
			end
		end
		addExtra("PlasmaMuzzleTorus", Vector3.new(0.20 * scaleMult, 0.44 * scaleMult, 0.44 * scaleMult), CFrame.new(0, 0.10 * scaleMult, -(barrelHalfLen + 0.08 * scaleMult)) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		muzzleExtraZ = 0.16 * scaleMult
	elseif attachStyle == "TriProngTeslaEmitter" then
		for prong = 1, 3 do
			local ang = (prong - 1) * ((math.pi * 2) / 3) - math.pi * 0.5
			local px = math.cos(ang) * 0.20 * scaleMult
			local py = 0.12 * scaleMult + math.sin(ang) * 0.20 * scaleMult
			addExtra("TeslaArcProng_" .. tostring(prong), Vector3.new(0.09 * scaleMult, 0.12 * scaleMult, 0.64 * scaleMult), CFrame.new(px, py, -(barrelHalfLen + 0.20 * scaleMult)), accentColor, Enum.Material.Neon)
		end
		for ringIdx = 1, 2 do
			addExtra("TeslaInductionToroid_" .. tostring(ringIdx), Vector3.new(0.10 * scaleMult, 0.48 * scaleMult, 0.48 * scaleMult), CFrame.new(0, 0.12 * scaleMult, -(barrelHalfLen * (0.35 + ringIdx * 0.25))) * CFrame.Angles(0, math.rad(90), 0), brushedSteel, Enum.Material.Metal, Enum.PartType.Cylinder, 0.24)
		end
		muzzleExtraZ = 0.44 * scaleMult
	elseif attachStyle == "RotarySixBarrelGatling" then
		-- 6 individual cylindrical barrels arranged in a ring + front muzzle clamp plate + side ammo drum
		local clusterLen = 1.24 * scaleMult
		local clusterCenterZ = -(barrelHalfLen * 0.62 + 0.28 * scaleMult)
		local ringRadius = 0.17 * scaleMult
		addExtra("RotaryCentralSpindle", Vector3.new(clusterLen, 0.14 * scaleMult, 0.14 * scaleMult), CFrame.new(0, 0.08 * scaleMult, clusterCenterZ) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		for bIdx = 1, 6 do
			local ang = (bIdx - 1) * (math.pi / 3)
			local bx = math.cos(ang) * ringRadius
			local by = 0.08 * scaleMult + math.sin(ang) * ringRadius
			addExtra(
				"RotaryGatlingBarrel_" .. tostring(bIdx),
				Vector3.new(clusterLen, 0.095 * scaleMult, 0.095 * scaleMult),
				CFrame.new(bx, by, clusterCenterZ) * CFrame.Angles(0, math.rad(90), 0),
				brushedSteel,
				Enum.Material.Metal,
				Enum.PartType.Cylinder,
				0.24
			)
		end
		local frontClampZ = clusterCenterZ - clusterLen * 0.44
		local midClampZ = clusterCenterZ + clusterLen * 0.08
		addExtra("RotaryFrontMuzzleClampPlate", Vector3.new(0.14 * scaleMult, 0.54 * scaleMult, 0.54 * scaleMult), CFrame.new(0, 0.08 * scaleMult, frontClampZ) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder, 0.22)
		addExtra("RotaryFrontClampGlowRing", Vector3.new(0.08 * scaleMult, 0.56 * scaleMult, 0.56 * scaleMult), CFrame.new(0, 0.08 * scaleMult, frontClampZ + 0.05 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
		addExtra("RotaryMidCoolingClamp", Vector3.new(0.12 * scaleMult, 0.52 * scaleMult, 0.52 * scaleMult), CFrame.new(0, 0.08 * scaleMult, midClampZ) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		local drumX = corePart.Size.X * 0.68 + 0.16 * scaleMult
		addExtra("RotarySideAmmoDrum", Vector3.new(0.56 * scaleMult, 0.58 * scaleMult, 0.58 * scaleMult), CFrame.new(drumX, -0.10 * scaleMult, 0.12 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		addExtra("RotaryAmmoDrumCoreWindow", Vector3.new(0.60 * scaleMult, 0.30 * scaleMult, 0.30 * scaleMult), CFrame.new(drumX, -0.10 * scaleMult, 0.12 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
		addExtra("RotaryAmmoFeedChute", Vector3.new(drumX, 0.18 * scaleMult, 0.32 * scaleMult), CFrame.new(drumX * 0.5, -0.02 * scaleMult, 0.12 * scaleMult), brushedSteel, Enum.Material.Metal)
		muzzleExtraZ = math.max(0.28 * scaleMult, -(clusterCenterZ - clusterLen * 0.5) - barrelHalfLen)
	elseif attachStyle == "QuadMissilePodRack" then
		-- 4 distinct cylindrical launcher tubes + red/gold warhead nose cones + side rangefinder optic
		local podZ = -0.06 * scaleMult
		local podY = corePart.Size.Y * 0.24
		local tubeLen = 1.28 * scaleMult
		addExtra("QuadPodArmoredCasing", Vector3.new(0.76 * scaleMult, 0.72 * scaleMult, tubeLen * 0.88), CFrame.new(0, podY, podZ), darkTitanium, Enum.Material.Metal)
		local tubeIdx = 0
		for _, rowY in ipairs({ -0.17, 0.17 }) do
			for _, colX in ipairs({ -0.18, 0.18 }) do
				tubeIdx += 1
				local tubePos = Vector3.new(colX * scaleMult, podY + rowY * scaleMult, podZ)
				addExtra(
					"MissileLauncherTube_" .. tostring(tubeIdx),
					Vector3.new(tubeLen, 0.28 * scaleMult, 0.28 * scaleMult),
					CFrame.new(tubePos) * CFrame.Angles(0, math.rad(90), 0),
					brushedSteel,
					Enum.Material.Metal,
					Enum.PartType.Cylinder,
					0.20
				)
				local noseZ = podZ - tubeLen * 0.50
				addExtra(
					"WarheadGoldCollar_" .. tostring(tubeIdx),
					Vector3.new(0.10 * scaleMult, 0.22 * scaleMult, 0.22 * scaleMult),
					CFrame.new(tubePos.X, tubePos.Y, noseZ + 0.04 * scaleMult) * CFrame.Angles(0, math.rad(90), 0),
					warmGold,
					Enum.Material.Metal,
					Enum.PartType.Cylinder,
					0.32
				)
				addExtra(
					"WarheadNoseCone_" .. tostring(tubeIdx),
					Vector3.new(0.20 * scaleMult, 0.20 * scaleMult, 0.26 * scaleMult),
					CFrame.new(tubePos.X, tubePos.Y, noseZ - 0.05 * scaleMult),
					warheadRed,
					Enum.Material.Neon,
					Enum.PartType.Ball
				)
			end
		end
		local opticX = 0.50 * scaleMult
		addExtra("SideRangefinderOpticPod", Vector3.new(0.24 * scaleMult, 0.24 * scaleMult, 0.56 * scaleMult), CFrame.new(opticX, podY + 0.06 * scaleMult, podZ - 0.08 * scaleMult), darkTitanium, Enum.Material.Metal)
		addExtra("SideRangefinderOpticLens", Vector3.new(0.08 * scaleMult, 0.16 * scaleMult, 0.16 * scaleMult), CFrame.new(opticX, podY + 0.06 * scaleMult, podZ - 0.36 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
	elseif attachStyle == "SupernovaSiegeMortar" then
		addExtra("SupernovaDrumCell", Vector3.new(0.52 * scaleMult, 0.58 * scaleMult, 0.58 * scaleMult), CFrame.new(0, -corePart.Size.Y * 0.34, 0.06 * scaleMult) * CFrame.Angles(0, 0, math.rad(90)), accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
		addExtra("SupernovaDrumCradle", Vector3.new(0.58 * scaleMult, 0.32 * scaleMult, 0.64 * scaleMult), CFrame.new(0, -corePart.Size.Y * 0.42, 0.06 * scaleMult), darkTitanium, Enum.Material.Metal)
		for _, side in ipairs({ -1, 1 }) do
			addExtra("SiegeRecoilPiston_" .. tostring(side), Vector3.new(0.92 * scaleMult, 0.14 * scaleMult, 0.14 * scaleMult), CFrame.new(side * (corePart.Size.X * 0.58), 0.14 * scaleMult, -0.18 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), brushedSteel, Enum.Material.Metal, Enum.PartType.Cylinder, 0.24)
		end
		addExtra("SiegeBlastBell", Vector3.new(0.32 * scaleMult, 0.46 * scaleMult, 0.46 * scaleMult), CFrame.new(0, 0.10 * scaleMult, -(barrelHalfLen + 0.12 * scaleMult)) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		muzzleExtraZ = 0.22 * scaleMult
	elseif attachStyle == "VoidSingularityOrb" then
		-- Glowing dark-violet singularity sphere + 2 crossed tilted gyroscope containment rings
		local orbPos = Vector3.new(0, corePart.Size.Y * 0.36, -0.18 * scaleMult)
		addExtra("VoidEventHorizonCore", Vector3.new(0.30 * scaleMult, 0.30 * scaleMult, 0.30 * scaleMult), CFrame.new(orbPos), Color3.fromRGB(16, 8, 28), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		local outerOrb = addExtra("VoidSingularitySphere", Vector3.new(0.46 * scaleMult, 0.46 * scaleMult, 0.46 * scaleMult), CFrame.new(orbPos), Color3.fromRGB(142, 46, 255), Enum.Material.Neon, Enum.PartType.Ball)
		outerOrb.Transparency = 0.22
		for idx, tiltDeg in ipairs({ 38, -38 }) do
			local ringCF = CFrame.new(orbPos) * CFrame.Angles(math.rad(tiltDeg), math.rad(idx * 32), math.rad(90))
			addExtra("GyroContainmentRing_" .. tostring(idx), Vector3.new(0.06 * scaleMult, 0.72 * scaleMult, 0.72 * scaleMult), ringCF, darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder, 0.26)
			local neonTrim = addExtra("GyroNeonArc_" .. tostring(idx), Vector3.new(0.04 * scaleMult, 0.75 * scaleMult, 0.75 * scaleMult), ringCF, Color3.fromRGB(192, 96, 255), Enum.Material.Neon, Enum.PartType.Cylinder)
			neonTrim.Transparency = 0.35
		end
		for _, side in ipairs({ -1, 1 }) do
			addExtra("GravimetricForkProng_" .. tostring(side), Vector3.new(0.10 * scaleMult, 0.16 * scaleMult, 0.96 * scaleMult), CFrame.new(side * (corePart.Size.X * 0.56), 0.16 * scaleMult, -(barrelHalfLen * 0.48)), Color3.fromRGB(168, 68, 255), Enum.Material.Neon)
		end
	elseif attachStyle == "SolarGoldPrisms" then
		for _, side in ipairs({ -1, 1 }) do
			addExtra("SolarGoldPrismFin_" .. tostring(side), Vector3.new(0.10 * scaleMult, 0.38 * scaleMult, 1.12 * scaleMult), CFrame.new(side * (corePart.Size.X * 0.74), 0.18 * scaleMult, -0.16 * scaleMult) * CFrame.Angles(0, 0, math.rad(side * -24)), warmGold, Enum.Material.Neon)
			addExtra("SolarCollectorStrut_" .. tostring(side), Vector3.new(0.12 * scaleMult, 0.12 * scaleMult, 1.18 * scaleMult), CFrame.new(side * (corePart.Size.X * 0.50), -0.06 * scaleMult, -0.18 * scaleMult), warmGold, Enum.Material.Metal, nil, 0.35)
		end
		addExtra("SolarSunCrystalCore", Vector3.new(0.30 * scaleMult, 0.30 * scaleMult, 0.56 * scaleMult), CFrame.new(0, corePart.Size.Y * 0.48, -0.12 * scaleMult), Color3.fromRGB(255, 236, 128), Enum.Material.Neon, Enum.PartType.Ball)
	elseif attachStyle == "OmegaApexCrown" then
		for finIdx = 1, 4 do
			local ang = (finIdx - 1) * (math.pi * 0.5) + math.pi * 0.25
			addExtra("OmegaCrownFin_" .. tostring(finIdx), Vector3.new(0.09 * scaleMult, 0.30 * scaleMult, 1.02 * scaleMult), CFrame.new(math.cos(ang) * 0.36 * scaleMult, 0.10 * scaleMult + math.sin(ang) * 0.36 * scaleMult, -0.26 * scaleMult) * CFrame.Angles(0, 0, ang), accentColor, Enum.Material.Neon)
		end
		addExtra("OmegaApexMuzzleHalo", Vector3.new(0.10 * scaleMult, 0.64 * scaleMult, 0.64 * scaleMult), CFrame.new(0, 0.10 * scaleMult, -(barrelHalfLen * 0.72)) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder, 0.28)
		addExtra("OmegaReactorOrb", Vector3.new(0.36 * scaleMult, 0.36 * scaleMult, 0.36 * scaleMult), CFrame.new(0, corePart.Size.Y * 0.42, -0.08 * scaleMult), boltColor, Enum.Material.Neon, Enum.PartType.Ball)
	elseif attachStyle == "EMPCapacitorCarbine" then
		for _, side in ipairs({ -1, 1 }) do
			addExtra("EMPSideCapacitor_" .. tostring(side), Vector3.new(0.64 * scaleMult, 0.18 * scaleMult, 0.18 * scaleMult), CFrame.new(side * (corePart.Size.X * 0.62), 0.08 * scaleMult, -0.14 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
			addExtra("EMPCapacitorClamp_" .. tostring(side), Vector3.new(0.16 * scaleMult, 0.24 * scaleMult, 0.24 * scaleMult), CFrame.new(side * (corePart.Size.X * 0.62), 0.08 * scaleMult, -0.14 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		addExtra("EMPArcBridge", Vector3.new(corePart.Size.X * 1.24, 0.10 * scaleMult, 0.18 * scaleMult), CFrame.new(0, corePart.Size.Y * 0.44, -0.14 * scaleMult), brushedSteel, Enum.Material.Metal)
	elseif attachStyle == "BioAcidCanisterRifle" then
		local bioGreen = Color3.fromRGB(132, 255, 72)
		addExtra("PressurizedBioCanister", Vector3.new(0.88 * scaleMult, 0.26 * scaleMult, 0.26 * scaleMult), CFrame.new(0, -corePart.Size.Y * 0.40, -0.12 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), bioGreen, Enum.Material.Neon, Enum.PartType.Cylinder)
		for _, cZ in ipairs({ -0.36, 0.12 }) do
			addExtra("BioCanisterStrap", Vector3.new(0.10 * scaleMult, 0.32 * scaleMult, 0.32 * scaleMult), CFrame.new(0, -corePart.Size.Y * 0.40, cZ * scaleMult) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		addExtra("BioInjectorFeedPipe", Vector3.new(0.10 * scaleMult, 0.32 * scaleMult, 0.10 * scaleMult), CFrame.new(0, -corePart.Size.Y * 0.18, -0.24 * scaleMult), brushedSteel, Enum.Material.Metal)
	elseif attachStyle == "SerratedPlasmaDiscRotor" then
		local rotorZ = -(barrelHalfLen * 0.62)
		addExtra("PlasmaDiscRotorHalo", Vector3.new(0.08 * scaleMult, 0.78 * scaleMult, 0.78 * scaleMult), CFrame.new(0, 0.10 * scaleMult, rotorZ) * CFrame.Angles(0, 0, math.rad(90)), accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
		addExtra("PlasmaDiscHubCap", Vector3.new(0.14 * scaleMult, 0.32 * scaleMult, 0.32 * scaleMult), CFrame.new(0, 0.10 * scaleMult, rotorZ) * CFrame.Angles(0, 0, math.rad(90)), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		for _, side in ipairs({ -1, 1 }) do
			addExtra("RotorLaunchFork_" .. tostring(side), Vector3.new(0.10 * scaleMult, 0.12 * scaleMult, 0.86 * scaleMult), CFrame.new(side * 0.42 * scaleMult, 0.10 * scaleMult, rotorZ + 0.12 * scaleMult), darkTitanium, Enum.Material.Metal)
		end
	elseif attachStyle == "ClusterDrumMortar" then
		addExtra("ClusterRotaryDrum", Vector3.new(0.56 * scaleMult, 0.62 * scaleMult, 0.62 * scaleMult), CFrame.new(0, -corePart.Size.Y * 0.28, 0.08 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(48, 42, 36), Enum.Material.Metal, Enum.PartType.Cylinder)
		for cellIdx = 1, 6 do
			local ang = (cellIdx - 1) * (math.pi / 3)
			addExtra(
				"ClusterDrumCell_" .. tostring(cellIdx),
				Vector3.new(0.58 * scaleMult, 0.14 * scaleMult, 0.14 * scaleMult),
				CFrame.new(math.cos(ang) * 0.20 * scaleMult, -corePart.Size.Y * 0.28 + math.sin(ang) * 0.20 * scaleMult, 0.08 * scaleMult) * CFrame.Angles(0, math.rad(90), 0),
				accentColor,
				Enum.Material.Neon,
				Enum.PartType.Cylinder
			)
		end
		addExtra("MortarQuadrantSight", Vector3.new(0.12 * scaleMult, 0.26 * scaleMult, 0.28 * scaleMult), CFrame.new(corePart.Size.X * 0.56, corePart.Size.Y * 0.34, -0.06 * scaleMult), accentColor, Enum.Material.Neon)
	elseif attachStyle == "ThermalFusionLanceCore" then
		for _, side in ipairs({ -1, 1 }) do
			addExtra("ThermalFocusRail_" .. tostring(side), Vector3.new(0.10 * scaleMult, 0.14 * scaleMult, 1.32 * scaleMult), CFrame.new(side * (corePart.Size.X * 0.56), 0.12 * scaleMult, -(barrelHalfLen * 0.44)), accentColor, Enum.Material.Neon)
			addExtra("ThermalRadiatorFin_" .. tostring(side), Vector3.new(0.08 * scaleMult, 0.26 * scaleMult, 0.68 * scaleMult), CFrame.new(side * (corePart.Size.X * 0.64), -0.04 * scaleMult, 0.04 * scaleMult), darkTitanium, Enum.Material.Metal)
		end
		for ringIdx = 1, 3 do
			addExtra("FusionFocusRing_" .. tostring(ringIdx), Vector3.new(0.08 * scaleMult, 0.38 * scaleMult, 0.38 * scaleMult), CFrame.new(0, 0.12 * scaleMult, -(barrelHalfLen * (0.25 + ringIdx * 0.24))) * CFrame.Angles(0, math.rad(90), 0), brushedSteel, Enum.Material.Metal, Enum.PartType.Cylinder, 0.24)
		end
	elseif attachStyle == "OrbitalLaserDesignator" then
		addExtra("OrbitalUplinkOptic", Vector3.new(0.78 * scaleMult, 0.26 * scaleMult, 0.26 * scaleMult), CFrame.new(0, corePart.Size.Y * 0.58, -0.12 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), darkTitanium, Enum.Material.Metal, Enum.PartType.Cylinder)
		addExtra("OrbitalTargetLens", Vector3.new(0.08 * scaleMult, 0.22 * scaleMult, 0.22 * scaleMult), CFrame.new(0, corePart.Size.Y * 0.58, -0.52 * scaleMult) * CFrame.Angles(0, math.rad(90), 0), accentColor, Enum.Material.Neon, Enum.PartType.Cylinder)
		addExtra("SatelliteTelemetryPod", Vector3.new(0.24 * scaleMult, 0.20 * scaleMult, 0.42 * scaleMult), CFrame.new(-corePart.Size.X * 0.58, 0.14 * scaleMult, 0.08 * scaleMult), brushedSteel, Enum.Material.Metal)
		addExtra("SatelliteUplinkAntenna", Vector3.new(0.06 * scaleMult, 0.58 * scaleMult, 0.06 * scaleMult), CFrame.new(-corePart.Size.X * 0.62, 0.44 * scaleMult, 0.20 * scaleMult) * CFrame.Angles(math.rad(-14), 0, 0), accentColor, Enum.Material.Neon)
	end

	-- Signature glowing energy core strip + front muzzle emitter tip tinted to accentColor
	local coreStrip = Instance.new("Part")
	coreStrip.Name = "EnergyCoreStrip"
	coreStrip.Size = Vector3.new(corePart.Size.X * 1.06, 0.14 * scaleMult, corePart.Size.Z * 0.52)
	coreStrip.Color = accentColor
	coreStrip.Material = Enum.Material.Neon
	coreStrip.TopSurface = Enum.SurfaceType.Smooth
	coreStrip.BottomSurface = Enum.SurfaceType.Smooth
	configureNonPhysicalWeaponPart(coreStrip)
	coreStrip.CFrame = corePart.CFrame * CFrame.new(0, 0.16 * scaleMult, -corePart.Size.Z * 0.10)
	table.insert(extraParts, coreStrip)

	local muzzleTip = Instance.new("Part")
	muzzleTip.Name = "MuzzlePoint"
	muzzleTip.Size = Vector3.new(0.22 * scaleMult, 0.22 * scaleMult, 0.28 * scaleMult)
	muzzleTip.Color = boltColor
	muzzleTip.Material = Enum.Material.Neon
	muzzleTip.TopSurface = Enum.SurfaceType.Smooth
	muzzleTip.BottomSurface = Enum.SurfaceType.Smooth
	configureNonPhysicalWeaponPart(muzzleTip)
	muzzleTip.CFrame = corePart.CFrame * CFrame.new(0, 0.12 * scaleMult, -(barrelHalfLen + 0.10 * scaleMult + muzzleExtraZ))
	table.insert(extraParts, muzzleTip)

	return corePart, extraParts, barrelHalfLen
end

-- 3D Handheld Weapon Attachment ("EquippedDefenderWeapon") welded to RightHand / Right Arm
local function attachHandheldWeaponToCharacter(player: Player, characterArg: Model?)
	if not player or not player.Parent then
		return
	end
	local character = characterArg or player.Character
	if not character or not character.Parent then
		return
	end

	local handInst = character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
	if not (handInst and handInst:IsA("BasePart")) then
		task.spawn(function()
			if not character.Parent then
				return
			end
			local waited = character:WaitForChild("RightHand", 3) or character:FindFirstChild("Right Arm")
			if waited and waited:IsA("BasePart") and player.Parent and character.Parent == Workspace then
				local existing = character:FindFirstChild("EquippedDefenderWeapon")
				if not existing then
					attachHandheldWeaponToCharacter(player, character)
				end
			end
		end)
		return
	end
	local hand: BasePart = handInst

	local equippedId = getAuthoritativeEquippedWeaponId(player)
	local weaponCfg = getWeaponConfigById(equippedId)

	local existingModel = character:FindFirstChild("EquippedDefenderWeapon")
	if existingModel then
		existingModel:Destroy()
	end

	local weaponModel = Instance.new("Model")
	weaponModel.Name = "EquippedDefenderWeapon"
	weaponModel:SetAttribute("WeaponId", weaponCfg.Id)
	weaponModel:SetAttribute("WeaponLevel", weaponCfg.Level)

	local corePart, extraParts, barrelHalfLen = buildWeaponVisualBody(weaponCfg, 0.92)
	local forwardOffset = math.clamp(barrelHalfLen * 0.62 + 0.28, 0.65, 1.55)

	-- Orient barrel (-Z) forward along the hand's LookVector
	local targetCF = hand.CFrame * CFrame.new(0, -0.16, -forwardOffset)
	local relTransforms: { CFrame } = {}
	for i, ep in ipairs(extraParts) do
		relTransforms[i] = corePart.CFrame:ToObjectSpace(ep.CFrame)
	end

	corePart.CFrame = targetCF
	corePart.Parent = weaponModel

	local handWeld = Instance.new("WeldConstraint")
	handWeld.Name = "HandheldWeaponWeld"
	handWeld.Part0 = hand
	handWeld.Part1 = corePart
	handWeld.Parent = corePart

	for i, ep in ipairs(extraParts) do
		ep.CFrame = targetCF * relTransforms[i]
		ep.Parent = weaponModel
		local subWeld = Instance.new("WeldConstraint")
		subWeld.Name = ep.Name .. "_Weld"
		subWeld.Part0 = corePart
		subWeld.Part1 = ep
		subWeld.Parent = ep
	end

	weaponModel.PrimaryPart = corePart
	weaponModel.Parent = character
end

local function isShowcaseDisplayHierarchy(inst: Instance): boolean
	local cur: Instance? = inst
	while cur and cur ~= Workspace do
		if cur:GetAttribute("IsShowcaseDisplay") == true
			or cur:GetAttribute("IsShowroom") == true
			or CollectionService:HasTag(cur, "ShowcaseDisplayCar")
			or CollectionService:HasTag(cur, "ShowroomVehicle")
			or string.find(cur.Name, "^ShowcaseDisplay_") ~= nil
			or string.find(cur.Name, "^Showroom_") ~= nil
		then
			return true
		end
		cur = cur.Parent
	end
	return false
end

-- 3D Car-Mounted Roof Energy Turret ("DefenderRoofTurret") welded >= 2.4 studs above PrimaryPart/Chassis
local function attachOrUpdateVehicleRoofTurret(player: Player, vehicleModelArg: Model?)
	if not player or not player.Parent then
		return
	end
	local veh = vehicleModelArg or findPlayerVehicleModel(player)
	if not veh or not veh.Parent then
		return
	end
	if isShowcaseDisplayHierarchy(veh)
		or veh:GetAttribute("StreetPropVehicle") == true
		or veh:GetAttribute("IsTraffic") == true
		or CollectionService:HasTag(veh, "AITrafficVehicle")
	then
		return
	end

	local chassis = veh.PrimaryPart or (veh:FindFirstChild("Chassis") :: BasePart?)
	if not chassis or not chassis.Parent then
		return
	end

	local equippedId = getAuthoritativeEquippedWeaponId(player)
	local weaponCfg = getWeaponConfigById(equippedId)
	local turretCoreLvl = math.max(
		getTrackLevel(player, "RoofTurretCore"),
		math.floor(tonumber(player:GetAttribute("Upgrade_RoofTurret")) or 1),
		math.floor(tonumber(player:GetAttribute("RoofTurretLevel")) or 1),
		math.floor(tonumber(veh:GetAttribute("RoofTurretCoreLevel")) or 1)
	)
	local hasTurretOverdrive = (player:GetAttribute("Pass_TurretOverdrive") == true)
		or (player:GetAttribute("TurretOverdrive") == true)
		or (veh:GetAttribute("Pass_TurretOverdrive") == true)
	local rawVehType = tostring(veh:GetAttribute("VehicleType") or veh.Name)
	local vehicleType = if VehicleCatalog and type(VehicleCatalog.ResolveArchetypeId) == "function"
		then VehicleCatalog.ResolveArchetypeId(rawVehType)
		else (normalizeVehicleId(rawVehType) or rawVehType)

	local existingTurret = veh:FindFirstChild("DefenderRoofTurret")

	-- Starter "Compact" hatchback mounts its roof turret once RoofTurretCore reaches Lv.2+ or Pass_TurretOverdrive is owned (matching VehicleService!)
	if vehicleType == "Compact" and turretCoreLvl < 2 and not hasTurretOverdrive then
		veh:SetAttribute("RoofTurretActive", false)
		return
	end
	veh:SetAttribute("RoofTurretActive", true)
	veh:SetAttribute("RoofTurretCoreLevel", turretCoreLvl)

	if existingTurret and existingTurret:IsA("Model") then
		if existingTurret:GetAttribute("IsArmoredDualBarrelRWS") == true
			and existingTurret:GetAttribute("WeaponId") == weaponCfg.Id
			and existingTurret:GetAttribute("RoofTurretCoreLevel") == turretCoreLvl
			and existingTurret.PrimaryPart ~= nil
		then
			return
		end
		existingTurret:Destroy()
	elseif existingTurret then
		existingTurret:Destroy()
	end

	local boltColor = if typeof(weaponCfg.BoltColor) == "Color3"
		then weaponCfg.BoltColor
		else Color3.fromRGB(65, 225, 255)
	local roofTopY = tonumber(veh:GetAttribute("RoofTopY")) or 2.4
	local mountOffsetY = math.max(2.4, roofTopY + 0.12)
	local barrelScale = 1.0 + math.min(20, turretCoreLvl - 1) * 0.015

	local turretModel = Instance.new("Model")
	turretModel.Name = "DefenderRoofTurret"
	turretModel:SetAttribute("IsArmoredDualBarrelRWS", true)
	turretModel:SetAttribute("WeaponId", weaponCfg.Id)
	turretModel:SetAttribute("WeaponLevel", weaponCfg.Level)
	turretModel:SetAttribute("RoofTurretCoreLevel", turretCoreLvl)
	turretModel:SetAttribute("MountOffsetY", mountOffsetY)

	-- 1. Sculpted dark-titanium recessed base ring bezel & turret bearing pedestal welded to vehicle Chassis
	local darkTitanium = Color3.fromRGB(26, 32, 42)
	local midTitanium = Color3.fromRGB(44, 52, 68)
	local trimSteel = Color3.fromRGB(68, 78, 96)
	local chromeSteel = Color3.fromRGB(205, 214, 226)
	local brassFeedCol = Color3.fromRGB(206, 162, 68)
	local sensorCyan = Color3.fromRGB(72, 238, 255)
	local laserRuby = Color3.fromRGB(255, 62, 84)
	local baseOriginCF = chassis.CFrame * CFrame.new(0, mountOffsetY, 0.15)

	local pedestal = Instance.new("Part")
	pedestal.Name = "TurretMountPedestal"
	pedestal.Shape = Enum.PartType.Cylinder
	pedestal.Size = Vector3.new(0.36, 2.24, 2.24)
	pedestal.Color = darkTitanium
	pedestal.Material = Enum.Material.Metal
	pedestal.Reflectance = 0.16
	pedestal.TopSurface = Enum.SurfaceType.Smooth
	pedestal.BottomSurface = Enum.SurfaceType.Smooth
	configureNonPhysicalWeaponPart(pedestal)
	pedestal.CFrame = baseOriginCF * CFrame.Angles(0, 0, math.rad(90))
	pedestal.Parent = turretModel

	local pedestalWeld = Instance.new("WeldConstraint")
	pedestalWeld.Name = "PedestalChassisWeld"
	pedestalWeld.Part0 = chassis
	pedestalWeld.Part1 = pedestal
	pedestalWeld.Parent = pedestal

	local function addBaseBezelPart(
		partName: string,
		size: Vector3,
		relCF: CFrame,
		col: Color3,
		mat: Enum.Material,
		shape: Enum.PartType?,
		refl: number?
	): Part
		local p = Instance.new("Part")
		p.Name = partName
		if shape then
			p.Shape = shape
		end
		p.Size = size
		p.Color = col
		p.Material = mat
		if refl then
			p.Reflectance = refl
		elseif mat == Enum.Material.Metal then
			p.Reflectance = 0.16
		end
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		configureNonPhysicalWeaponPart(p)
		p.CFrame = baseOriginCF * relCF
		p.Parent = turretModel
		local wc = Instance.new("WeldConstraint")
		wc.Name = partName .. "_Weld"
		wc.Part0 = pedestal
		wc.Part1 = p
		wc.Parent = p
		return p
	end

	addBaseBezelPart(
		"TurretBaseOuterBezel",
		Vector3.new(0.18, 2.78, 2.78),
		CFrame.new(0, -0.10, 0) * CFrame.Angles(0, 0, math.rad(90)),
		darkTitanium,
		Enum.Material.Metal,
		Enum.PartType.Cylinder,
		0.18
	)
	addBaseBezelPart(
		"TurretBaseRecessedRing",
		Vector3.new(0.22, 2.48, 2.48),
		CFrame.new(0, -0.03, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(16, 20, 28),
		Enum.Material.Metal,
		Enum.PartType.Cylinder,
		0.08
	)
	for lugIdx = 1, 4 do
		local lugYaw = (lugIdx - 1) * (math.pi * 0.5) + math.pi * 0.25
		addBaseBezelPart(
			"TurretBaseAnchorLug_" .. tostring(lugIdx),
			Vector3.new(0.34, 0.24, 0.44),
			CFrame.Angles(0, lugYaw, 0) * CFrame.new(0, -0.06, -1.26) * CFrame.Angles(math.rad(-14), 0, 0),
			midTitanium,
			Enum.Material.Metal,
			nil,
			0.20
		)
		addBaseBezelPart(
			"TurretStatusPip_" .. tostring(lugIdx),
			Vector3.new(0.14, 0.08, 0.24),
			CFrame.Angles(0, (lugIdx - 1) * (math.pi * 0.5), 0) * CFrame.new(0, 0.14, -1.16),
			boltColor,
			Enum.Material.Neon
		)
	end

	local haloRing = addBaseBezelPart(
		"TurretEnergyHalo",
		Vector3.new(0.12, 2.38, 2.38),
		CFrame.new(0, 0.11, 0) * CFrame.Angles(0, 0, math.rad(90)),
		boltColor,
		Enum.Material.Neon,
		Enum.PartType.Cylinder
	)
	local _ = haloRing

	-- 2. Armored RWS Gimbal Swivel Hub (Weld allows smooth 360-degree yaw & elevation pitch toward flying UFOs!)
	local swivelHub = Instance.new("Part")
	swivelHub.Name = "TurretSwivelHub"
	swivelHub.Size = Vector3.new(1.18, 0.62, 1.32)
	swivelHub.Color = midTitanium
	swivelHub.Material = Enum.Material.Metal
	swivelHub.Reflectance = 0.18
	swivelHub.TopSurface = Enum.SurfaceType.Smooth
	swivelHub.BottomSurface = Enum.SurfaceType.Smooth
	configureNonPhysicalWeaponPart(swivelHub)
	local hubOffset = CFrame.new(0, mountOffsetY + 0.50, 0.15)
	swivelHub.CFrame = chassis.CFrame * hubOffset
	swivelHub.Parent = turretModel

	local swivelWeld = Instance.new("Weld")
	swivelWeld.Name = "TurretSwivelWeld"
	swivelWeld.Part0 = chassis
	swivelWeld.Part1 = swivelHub
	swivelWeld.C0 = hubOffset
	swivelWeld.Parent = swivelHub

	local function addGimbalPart(
		partName: string,
		size: Vector3,
		relCF: CFrame,
		col: Color3,
		mat: Enum.Material,
		shape: Enum.PartType?,
		refl: number?
	): Part
		local p = Instance.new("Part")
		p.Name = partName
		if shape then
			p.Shape = shape
		end
		p.Size = size
		p.Color = col
		p.Material = mat
		if refl then
			p.Reflectance = refl
		elseif mat == Enum.Material.Metal then
			p.Reflectance = 0.18
		end
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		configureNonPhysicalWeaponPart(p)
		p.CFrame = swivelHub.CFrame * relCF
		p.Parent = turretModel
		local wc = Instance.new("WeldConstraint")
		wc.Name = partName .. "_Weld"
		wc.Part0 = swivelHub
		wc.Part1 = p
		wc.Parent = p
		return p
	end

	-- Sloped front composite glacis shield
	addGimbalPart(
		"TurretFrontGlacis",
		Vector3.new(1.06, 0.36, 0.62),
		CFrame.new(0, 0.28, -0.58) * CFrame.Angles(math.rad(24), 0, 0),
		trimSteel,
		Enum.Material.Metal,
		nil,
		0.22
	)

	-- Left/Right sculpted dark-titanium RWS trunnion cheek armor plates, pivot axle caps & hydraulic elevation actuators
	for _, side in ipairs({ -1, 1 }) do
		local sideTag = if side < 0 then "L" else "R"
		addGimbalPart(
			"TurretTrunnionCheek_" .. sideTag,
			Vector3.new(0.24, 0.94, 1.46),
			CFrame.new(side * 0.66, 0.34, -0.06) * CFrame.Angles(0, 0, math.rad(side * 10)),
			darkTitanium,
			Enum.Material.Metal,
			nil,
			0.20
		)
		addGimbalPart(
			"TurretCheekUpperSlope_" .. sideTag,
			Vector3.new(0.20, 0.42, 1.18),
			CFrame.new(side * 0.56, 0.80, -0.10) * CFrame.Angles(0, 0, math.rad(side * 28)),
			midTitanium,
			Enum.Material.Metal,
			nil,
			0.22
		)
		addGimbalPart(
			"TurretTrunnionAxleCap_" .. sideTag,
			Vector3.new(0.18, 0.52, 0.52),
			CFrame.new(side * 0.78, 0.46, -0.10),
			trimSteel,
			Enum.Material.Metal,
			Enum.PartType.Cylinder,
			0.26
		)
		-- Hydraulic elevation actuator sleeve & polished chrome piston rod
		addGimbalPart(
			"TurretElevationCylinder_" .. sideTag,
			Vector3.new(0.46, 0.16, 0.16),
			CFrame.new(side * 0.46, 0.14, -0.34) * CFrame.Angles(math.rad(34), 0, 0) * CFrame.Angles(0, math.rad(90), 0),
			darkTitanium,
			Enum.Material.Metal,
			Enum.PartType.Cylinder,
			0.24
		)
		addGimbalPart(
			"TurretElevationPiston_" .. sideTag,
			Vector3.new(0.42, 0.10, 0.10),
			CFrame.new(side * 0.46, 0.34, -0.48) * CFrame.Angles(math.rad(34), 0, 0) * CFrame.Angles(0, math.rad(90), 0),
			chromeSteel,
			Enum.Material.Metal,
			Enum.PartType.Cylinder,
			0.48
		)

		-- Coaxial recoil-animated dual RWS barrels (compatible with VehicleService auto-fire recoil!)
		local barrelLen = 1.95 * barrelScale
		local barrelRestC0 = CFrame.new(side * 0.28, 0.46, -0.52 - barrelLen * 0.5) * CFrame.Angles(0, math.rad(90), 0)
		local barrel = Instance.new("Part")
		barrel.Name = "TurretBarrel" .. sideTag
		barrel.Shape = Enum.PartType.Cylinder
		barrel.Size = Vector3.new(barrelLen, 0.18, 0.18)
		barrel.Color = darkTitanium
		barrel.Material = Enum.Material.Metal
		barrel.Reflectance = 0.24
		barrel.TopSurface = Enum.SurfaceType.Smooth
		barrel.BottomSurface = Enum.SurfaceType.Smooth
		configureNonPhysicalWeaponPart(barrel)
		barrel.CFrame = swivelHub.CFrame * barrelRestC0
		barrel.Parent = turretModel

		local bWeld = Instance.new("Weld")
		bWeld.Name = "TurretBarrelWeld" .. sideTag
		bWeld.Part0 = swivelHub
		bWeld.Part1 = barrel
		bWeld.C0 = barrelRestC0
		bWeld:SetAttribute("RestBarrelC0", barrelRestC0)
		bWeld.Parent = barrel
	end

	-- Side armored ammo-cell drum + articulated 4-segment curved Ammo Feed Chute sweeping into the breech!
	addGimbalPart(
		"TurretArmoredAmmoBox",
		Vector3.new(0.58, 0.68, 0.98),
		CFrame.new(-1.04, 0.38, 0.04),
		darkTitanium,
		Enum.Material.Metal,
		nil,
		0.18
	)
	addGimbalPart(
		"TurretAmmoCellChargeStrip",
		Vector3.new(0.08, 0.16, 0.70),
		CFrame.new(-1.31, 0.42, 0.04),
		boltColor,
		Enum.Material.Neon
	)
	local chuteArcSpecs = {
		{ X = -0.82, Y = 0.54, Z = 0.00, RollDeg = 12 },
		{ X = -0.64, Y = 0.61, Z = -0.06, RollDeg = 22 },
		{ X = -0.45, Y = 0.65, Z = -0.12, RollDeg = 14 },
		{ X = -0.26, Y = 0.64, Z = -0.18, RollDeg = 4 },
	}
	for segIdx, cs in ipairs(chuteArcSpecs) do
		addGimbalPart(
			"TurretAmmoFeedChuteSeg_" .. tostring(segIdx),
			Vector3.new(0.24, 0.16, 0.38),
			CFrame.new(cs.X, cs.Y, cs.Z) * CFrame.Angles(0, 0, math.rad(cs.RollDeg)),
			trimSteel,
			Enum.Material.Metal,
			nil,
			0.24
		)
		if segIdx <= 3 then
			addGimbalPart(
				"TurretAmmoBrassLink_" .. tostring(segIdx),
				Vector3.new(0.14, 0.06, 0.26),
				CFrame.new(cs.X, cs.Y + 0.08, cs.Z) * CFrame.Angles(0, 0, math.rad(cs.RollDeg)),
				brassFeedCol,
				Enum.Material.Metal,
				nil,
				0.34
			)
		end
	end

	-- Rear counterweight & Dual-Lens Optical Laser Rangefinder + Target-Designator Pod (right elevation gimbal)
	addGimbalPart(
		"TurretRearCounterweightShroud",
		Vector3.new(1.06, 0.52, 0.48),
		CFrame.new(0, 0.28, 0.72) * CFrame.Angles(math.rad(-14), 0, 0),
		darkTitanium,
		Enum.Material.Metal,
		nil,
		0.18
	)
	addGimbalPart(
		"TurretSensorOpticStalk",
		Vector3.new(0.22, 0.36, 0.28),
		CFrame.new(0.88, 0.54, 0.24),
		midTitanium,
		Enum.Material.Metal
	)
	addGimbalPart(
		"TurretLaserRangefinderPod",
		Vector3.new(0.48, 0.40, 0.82),
		CFrame.new(0.96, 0.80, 0.08),
		darkTitanium,
		Enum.Material.Metal,
		nil,
		0.24
	)
	addGimbalPart(
		"TurretRangefinderSunshade",
		Vector3.new(0.52, 0.10, 0.24),
		CFrame.new(0.96, 0.98, -0.26) * CFrame.Angles(math.rad(10), 0, 0),
		midTitanium,
		Enum.Material.Metal,
		nil,
		0.22
	)
	addGimbalPart(
		"TurretRangefinderPrimaryLens",
		Vector3.new(0.10, 0.22, 0.22),
		CFrame.new(0.87, 0.80, -0.31) * CFrame.Angles(0, math.rad(90), 0),
		sensorCyan,
		Enum.Material.Neon,
		Enum.PartType.Cylinder
	)
	addGimbalPart(
		"TurretLaserDesignatorLens",
		Vector3.new(0.10, 0.13, 0.13),
		CFrame.new(1.08, 0.80, -0.31) * CFrame.Angles(0, math.rad(90), 0),
		laserRuby,
		Enum.Material.Neon,
		Enum.PartType.Cylinder
	)
	addGimbalPart(
		"TurretRangefinderWhipAntenna",
		Vector3.new(0.62, 0.06, 0.06),
		CFrame.new(1.08, 1.24, 0.34) * CFrame.Angles(math.rad(-14), 0, math.rad(90)),
		chromeSteel,
		Enum.Material.Metal,
		Enum.PartType.Cylinder,
		0.32
	)

	-- 3. Scaled 3D Sci-Fi Weapon Mesh + Sculpted Multi-Baffle Slotted Muzzle Brake mounted atop the swiveling hub
	local corePart, extraParts, barrelHalfLen = buildWeaponVisualBody(weaponCfg, 1.28)
	local relTransforms: { CFrame } = {}
	for i, ep in ipairs(extraParts) do
		relTransforms[i] = corePart.CFrame:ToObjectSpace(ep.CFrame)
	end

	local cannonMountCF = swivelHub.CFrame * CFrame.new(0, 0.58, -0.32)
	corePart.CFrame = cannonMountCF
	corePart.Parent = turretModel

	local cannonWeld = Instance.new("WeldConstraint")
	cannonWeld.Name = "TurretCannonWeld"
	cannonWeld.Part0 = swivelHub
	cannonWeld.Part1 = corePart
	cannonWeld.Parent = corePart

	local muzzlePart: BasePart? = nil
	for i, ep in ipairs(extraParts) do
		if ep.Name == "MuzzlePoint" then
			ep.Name = "TurretMuzzle"
			muzzlePart = ep
		end
		ep.CFrame = cannonMountCF * relTransforms[i]
		ep.Parent = turretModel
		local subWeld = Instance.new("WeldConstraint")
		subWeld.Name = ep.Name .. "_Weld"
		subWeld.Part0 = corePart
		subWeld.Part1 = ep
		subWeld.Parent = ep
	end

	local muzzleForwardZ = -(math.max(1.25, barrelHalfLen) + 0.18)
	if not muzzlePart then
		local fallbackMuz = Instance.new("Part")
		fallbackMuz.Name = "TurretMuzzle"
		fallbackMuz.Size = Vector3.new(0.24, 0.24, 0.24)
		fallbackMuz.Transparency = 1
		configureNonPhysicalWeaponPart(fallbackMuz)
		fallbackMuz.CFrame = cannonMountCF * CFrame.new(0, 0, muzzleForwardZ - 0.34)
		fallbackMuz.Parent = turretModel
		local mw = Instance.new("WeldConstraint")
		mw.Name = "TurretMuzzle_Weld"
		mw.Part0 = corePart
		mw.Part1 = fallbackMuz
		mw.Parent = fallbackMuz
		muzzlePart = fallbackMuz
	end

	if muzzlePart then
		local glow = Instance.new("PointLight")
		glow.Name = "TurretMuzzleGlow"
		glow.Color = boltColor
		glow.Brightness = 1.45
		glow.Range = 11
		glow.Shadows = false
		glow.Parent = muzzlePart

		local flash = Instance.new("ParticleEmitter")
		flash.Name = "TurretMuzzleFlash"
		flash.Color = ColorSequence.new(Color3.fromRGB(255, 245, 196), boltColor)
		flash.LightEmission = 1
		flash.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.65),
			NumberSequenceKeypoint.new(1, 0.0),
		})
		flash.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.05),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		flash.Lifetime = NumberRange.new(0.05, 0.09)
		flash.Speed = NumberRange.new(3, 8)
		flash.SpreadAngle = Vector2.new(16, 16)
		flash.Rate = 0
		flash.Enabled = false
		flash.Parent = muzzlePart

		-- Sculpted 3D perforated barrel thermal shroud & multi-baffle slotted muzzle brake around the muzzle axis
		local muzzleLocalPos = swivelHub.CFrame:PointToObjectSpace(muzzlePart.Position)
		local brakeZ = muzzleLocalPos.Z + 0.16
		local brakeY = muzzleLocalPos.Y
		addGimbalPart(
			"TurretBarrelThermalShroud",
			Vector3.new(0.62, 0.34, 0.34),
			CFrame.new(0, brakeY, brakeZ + 0.52) * CFrame.Angles(0, math.rad(90), 0),
			midTitanium,
			Enum.Material.DiamondPlate,
			Enum.PartType.Cylinder,
			0.16
		)
		addGimbalPart(
			"TurretMuzzleBrakeBody",
			Vector3.new(0.44, 0.32, 0.48),
			CFrame.new(0, brakeY, brakeZ),
			darkTitanium,
			Enum.Material.Metal,
			nil,
			0.28
		)
		for bIdx = 1, 2 do
			local bz = brakeZ + (if bIdx == 1 then 0.12 else -0.10)
			addGimbalPart(
				"TurretMuzzleBrakeBaffle_" .. tostring(bIdx),
				Vector3.new(0.52, 0.36, 0.08),
				CFrame.new(0, brakeY, bz),
				chromeSteel,
				Enum.Material.Metal,
				nil,
				0.36
			)
		end
		for _, vSide in ipairs({ -1, 1 }) do
			local vTag = if vSide < 0 then "L" else "R"
			addGimbalPart(
				"TurretMuzzleBrakeVent_" .. vTag,
				Vector3.new(0.06, 0.14, 0.28),
				CFrame.new(vSide * 0.23, brakeY, brakeZ + 0.01),
				boltColor,
				Enum.Material.Neon
			)
		end
	end

	turretModel.PrimaryPart = swivelHub
	turretModel.Parent = veh
end

;(shared :: any)._attachWoDRoofTurret = attachOrUpdateVehicleRoofTurret

local function aimRoofTurretAtWorldPos(veh: Model, targetWorldPos: Vector3)
	local turret = veh:FindFirstChild("DefenderRoofTurret")
	local chassis = veh.PrimaryPart or (veh:FindFirstChild("Chassis") :: BasePart?)
	if not (turret and turret:IsA("Model") and chassis) then
		return
	end
	local hub = turret:FindFirstChild("TurretSwivelHub")
	local swivelWeld = if hub then hub:FindFirstChild("TurretSwivelWeld") else nil
	if not (swivelWeld and swivelWeld:IsA("Weld")) then
		return
	end
	local mountOffsetY = tonumber(turret:GetAttribute("MountOffsetY")) or 2.4
	local hubLocalPos = Vector3.new(0, mountOffsetY + 0.50, 0.15)
	local localTarget = chassis.CFrame:PointToObjectSpace(targetWorldPos) - hubLocalPos
	if localTarget.Magnitude < 0.5 then
		return
	end
	local horizDist = math.sqrt(localTarget.X * localTarget.X + localTarget.Z * localTarget.Z)
	local yaw = if horizDist > 0.05 then math.atan2(-localTarget.X, -localTarget.Z) else 0
	local pitch = math.clamp(math.atan2(localTarget.Y, math.max(0.5, horizDist)), math.rad(-16), math.rad(52))
	swivelWeld.C0 = CFrame.new(hubLocalPos) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)
end

-- 3D Wearable Tactical Body Armor Vest ("ArmorVest3DModel") welded to UpperTorso / Torso
local attachArmorVestToCharacter: (player: Player, characterArg: Model?) -> ()
do
	local characterVestPartsCache: { [Model]: { BasePart } } = setmetatable({} :: any, { __mode = "k" })

	attachArmorVestToCharacter = function(player: Player, characterArg: Model?)
	if not player or not player.Parent then
		return
	end
	local character = characterArg or player.Character
	if not character or not character.Parent then
		return
	end

	local torsoInst = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	if not (torsoInst and torsoInst:IsA("BasePart")) then
		task.spawn(function()
			if not character.Parent then
				return
			end
			local waited = character:WaitForChild("UpperTorso", 3) or character:FindFirstChild("Torso")
			if waited and waited:IsA("BasePart") and player.Parent and character.Parent == Workspace then
				if not character:FindFirstChild("ArmorVest3DModel") then
					attachArmorVestToCharacter(player, character)
				end
			end
		end)
		return
	end
	local torso: BasePart = torsoInst

	local vestId = getAuthoritativeEquippedArmorVestId(player)
	local vestCfg = getArmorVestConfigById(vestId)
	local tier = math.clamp(math.floor(tonumber(vestCfg.Tier) or 1), 1, 10)
	local primaryCol = if typeof(vestCfg.PrimaryColor) == "Color3" then vestCfg.PrimaryColor else Color3.fromRGB(44, 54, 68)
	local accentCol = if typeof(vestCfg.AccentColor) == "Color3" then vestCfg.AccentColor else Color3.fromRGB(64, 218, 255)

	local hum = character:FindFirstChildOfClass("Humanoid")
	local isSeatedInVehicle = (hum ~= nil and hum.SeatPart ~= nil)

	local existingVest = character:FindFirstChild("ArmorVest3DModel")
	if existingVest and existingVest:IsA("Model") and existingVest:GetAttribute("ArmorVestId") == vestCfg.Id and existingVest.PrimaryPart ~= nil then
		-- O(1) seat-visibility toggle without rebuilding or calling GetDescendants()
		if existingVest:GetAttribute("SeatedHidden") ~= isSeatedInVehicle then
			existingVest:SetAttribute("SeatedHidden", isSeatedInVehicle)
			local cachedParts = characterVestPartsCache[existingVest]
			if cachedParts then
				for _, vp in ipairs(cachedParts) do
					if vp.Parent then
						if isSeatedInVehicle then
							vp:SetAttribute("PreSeatTransparency", vp.Transparency)
							vp.Transparency = 1
						else
							vp.Transparency = tonumber(vp:GetAttribute("PreSeatTransparency")) or 0
						end
					end
				end
			end
		end
		return
	end
	if existingVest then
		characterVestPartsCache[existingVest :: any] = nil
		existingVest:Destroy()
	end

	local vestModel = Instance.new("Model")
	vestModel.Name = "ArmorVest3DModel"
	vestModel:SetAttribute("ArmorVestId", vestCfg.Id)
	vestModel:SetAttribute("VestTier", tier)
	vestModel:SetAttribute("MeshTemplate", vestCfg.MeshTemplate)
	vestModel:SetAttribute("SeatedHidden", isSeatedInVehicle)

	local vestParts: { BasePart } = {}

	local tSize = torso.Size
	local isExoTemplate = (vestCfg.MeshTemplate == "Gear_ExoShieldReactorVest") or (tier >= 6)
	local targetVestSize = if isExoTemplate
		then Vector3.new(math.max(1.90, tSize.X * 1.14), math.max(1.50, tSize.Y * 1.04), math.max(1.18, tSize.Z * 1.30))
		else Vector3.new(math.max(1.78, tSize.X * 1.06), math.max(1.42, tSize.Y * 0.98), math.max(1.08, tSize.Z * 1.20))
	local centerCF = torso.CFrame * CFrame.new(0, -0.04, -0.02)

	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local tpl = if meshTemplates then meshTemplates:FindFirstChild(vestCfg.MeshTemplate) else nil
	if not tpl and meshTemplates then
		tpl = meshTemplates:FindFirstChild("Gear_TacticalKevlarVest") or meshTemplates:FindFirstChild("Gear_ExoShieldReactorVest")
	end

	local vestCore: BasePart
	if tpl and tpl:IsA("BasePart") then
		local cloned = tpl:Clone()
		cloned.Name = "ArmorVestBody"
		cloned.Size = targetVestSize
		if not (cloned:IsA("MeshPart") and cloned.TextureID ~= "") then
			cloned.Color = primaryCol
		end
		configureNonPhysicalWeaponPart(cloned)
		cloned.CFrame = centerCF
		cloned.Parent = vestModel
		vestCore = cloned
	else
		local plate = Instance.new("Part")
		plate.Name = "ArmorVestBody"
		plate.Size = targetVestSize
		plate.Color = primaryCol
		plate.Material = Enum.Material.Metal
		plate.Reflectance = 0.14
		plate.TopSurface = Enum.SurfaceType.Smooth
		plate.BottomSurface = Enum.SurfaceType.Smooth
		configureNonPhysicalWeaponPart(plate)
		plate.CFrame = centerCF
		plate.Parent = vestModel
		vestCore = plate
	end
	vestCore:SetAttribute("ArmorVestId", vestCfg.Id)
	table.insert(vestParts, vestCore)

	local torsoWeld = Instance.new("WeldConstraint")
	torsoWeld.Name = "ArmorVestTorsoWeld"
	torsoWeld.Part0 = torso
	torsoWeld.Part1 = vestCore
	torsoWeld.Parent = vestCore

	local function addVestDetail(
		partName: string,
		size: Vector3,
		relCF: CFrame,
		col: Color3,
		mat: Enum.Material,
		shape: Enum.PartType?,
		refl: number?
	): Part
		local p = Instance.new("Part")
		p.Name = partName
		if shape then
			p.Shape = shape
		end
		p.Size = size
		p.Color = col
		p.Material = mat
		if refl then
			p.Reflectance = refl
		elseif mat == Enum.Material.Metal then
			p.Reflectance = 0.16
		end
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		configureNonPhysicalWeaponPart(p)
		p:SetAttribute("ArmorVestId", vestCfg.Id)
		p.CFrame = centerCF * relCF
		p.Parent = vestModel
		local w = Instance.new("WeldConstraint")
		w.Name = partName .. "_Weld"
		w.Part0 = vestCore
		w.Part1 = p
		w.Parent = p
		table.insert(vestParts, p)
		return p
	end

	local darkPlateCol = Color3.fromRGB(
		math.clamp(math.round(primaryCol.R * 255 * 0.68), 16, 220),
		math.clamp(math.round(primaryCol.G * 255 * 0.68), 18, 220),
		math.clamp(math.round(primaryCol.B * 255 * 0.72), 22, 230)
	)
	local pouchFabricCol = Color3.fromRGB(28, 34, 44)
	local chromeTrimCol = Color3.fromRGB(196, 206, 220)
	local chestFrontZ = -(targetVestSize.Z * 0.50 + 0.025)
	local backRearZ = (targetVestSize.Z * 0.50 + 0.025)

	-- All Tiers (1..10): Sculpted 3D ballistic front trauma strike plate, 3 chest-rig mag pouches, clavicle shoulder straps & dorsal spine pack!
	addVestDetail(
		"VestFrontTraumaPlate",
		Vector3.new(targetVestSize.X * 0.62, targetVestSize.Y * 0.58, 0.07),
		CFrame.new(0, 0.05, chestFrontZ) * CFrame.Angles(math.rad(-5), 0, 0),
		darkPlateCol,
		Enum.Material.Metal,
		nil,
		0.20
	)
	for pouchIdx = 1, 3 do
		local px = (pouchIdx - 2) * (targetVestSize.X * 0.21)
		addVestDetail(
			"VestMagPouch_" .. tostring(pouchIdx),
			Vector3.new(0.24, 0.30, 0.13),
			CFrame.new(px, -targetVestSize.Y * 0.24, chestFrontZ - 0.05),
			pouchFabricCol,
			Enum.Material.SmoothPlastic
		)
	end
	for _, side in ipairs({ -1, 1 }) do
		local tag = if side < 0 then "L" else "R"
		addVestDetail(
			"VestHarnessStrap" .. tag,
			Vector3.new(0.24, 0.10, targetVestSize.Z * 0.88),
			CFrame.new(side * (targetVestSize.X * 0.32), targetVestSize.Y * 0.49, 0),
			darkPlateCol,
			Enum.Material.Metal,
			nil,
			0.18
		)
	end
	addVestDetail(
		"VestDorsalSpinePlate",
		Vector3.new(targetVestSize.X * 0.54, targetVestSize.Y * 0.66, 0.09),
		CFrame.new(0, 0.04, backRearZ),
		darkPlateCol,
		Enum.Material.Metal,
		nil,
		0.18
	)
	addVestDetail(
		"VestTacticalBackPack",
		Vector3.new(targetVestSize.X * 0.44, targetVestSize.Y * 0.44, 0.18),
		CFrame.new(0, 0.06, backRearZ + 0.09),
		pouchFabricCol,
		Enum.Material.Metal,
		nil,
		0.14
	)

	-- Tier 2+: Sculpted 3D angled shoulder pauldron plates, side cummerbund armor & glowing chest reactor core
	if tier >= 2 then
		local shoulderX = targetVestSize.X * 0.48
		local shoulderY = targetVestSize.Y * 0.38
		local stripDepth = targetVestSize.Z * 0.64
		for _, side in ipairs({ -1, 1 }) do
			local tag = if side < 0 then "L" else "R"
			addVestDetail(
				"VestShoulderPauldron" .. tag,
				Vector3.new(0.32, 0.18, stripDepth + 0.12),
				CFrame.new(side * (shoulderX + 0.04), shoulderY - 0.02, 0) * CFrame.Angles(0, 0, math.rad(side * -18)),
				primaryCol,
				Enum.Material.Metal,
				nil,
				0.24
			)
			addVestDetail(
				"VestPauldronStrip" .. tag,
				Vector3.new(0.14, 0.07, stripDepth),
				CFrame.new(side * (shoulderX + 0.05), shoulderY + 0.06, 0) * CFrame.Angles(0, 0, math.rad(side * -18)),
				accentCol,
				Enum.Material.Neon,
				nil
			)
			addVestDetail(
				"VestSidePlate" .. tag,
				Vector3.new(0.08, targetVestSize.Y * 0.48, targetVestSize.Z * 0.66),
				CFrame.new(side * (targetVestSize.X * 0.51), -0.08, 0),
				darkPlateCol,
				Enum.Material.Metal,
				nil,
				0.20
			)
		end

		local coreDiam = if tier >= 6 then 0.40 else 0.30
		local chestZ = chestFrontZ - 0.04
		addVestDetail(
			"VestReactorHousing",
			Vector3.new(0.09, coreDiam + 0.13, coreDiam + 0.13),
			CFrame.new(0, 0.14, chestZ + 0.02) * CFrame.Angles(0, math.rad(90), 0),
			Color3.fromRGB(24, 30, 40),
			Enum.Material.Metal,
			Enum.PartType.Cylinder,
			0.26
		)
		local reactorCore = addVestDetail(
			"VestReactorCore",
			Vector3.new(0.10, coreDiam, coreDiam),
			CFrame.new(0, 0.14, chestZ) * CFrame.Angles(0, math.rad(90), 0),
			accentCol,
			Enum.Material.Neon,
			Enum.PartType.Cylinder
		)
		local coreLight = Instance.new("PointLight")
		coreLight.Name = "VestReactorLight"
		coreLight.Color = accentCol
		coreLight.Range = if tier >= 6 then 7.5 else 5.5
		coreLight.Brightness = 0.70 + tier * 0.08
		coreLight.Shadows = false
		coreLight.Parent = reactorCore
	end

	-- Tier 4+: Twin dorsal pressurized exo-shield canisters + shoulder threat-scanner comms antenna
	if tier >= 4 then
		for _, side in ipairs({ -1, 1 }) do
			local tag = if side < 0 then "L" else "R"
			addVestDetail(
				"VestBackCanister" .. tag,
				Vector3.new(targetVestSize.Y * 0.46, 0.20, 0.20),
				CFrame.new(side * (targetVestSize.X * 0.22), 0.08, backRearZ + 0.16) * CFrame.Angles(0, 0, math.rad(90)),
				chromeTrimCol,
				Enum.Material.Metal,
				Enum.PartType.Cylinder,
				0.34
			)
			addVestDetail(
				"VestBackCanisterCore" .. tag,
				Vector3.new(targetVestSize.Y * 0.26, 0.22, 0.22),
				CFrame.new(side * (targetVestSize.X * 0.22), 0.08, backRearZ + 0.16) * CFrame.Angles(0, 0, math.rad(90)),
				accentCol,
				Enum.Material.Neon,
				Enum.PartType.Cylinder
			)
		end
		addVestDetail(
			"VestCommsAntenna",
			Vector3.new(0.46, 0.05, 0.05),
			CFrame.new(targetVestSize.X * 0.38, targetVestSize.Y * 0.62, backRearZ * 0.55) * CFrame.Angles(math.rad(-10), 0, math.rad(90)),
			chromeTrimCol,
			Enum.Material.Metal,
			Enum.PartType.Cylinder,
			0.30
		)
	end

	-- Tier 7+: Commander Exo-Aegis dorsal energy winglets & high-polish chest armor trim ribs
	if tier >= 7 then
		for _, side in ipairs({ -1, 1 }) do
			local tag = if side < 0 then "L" else "R"
			addVestDetail(
				"VestExoWinglet" .. tag,
				Vector3.new(0.08, 0.48, 0.26),
				CFrame.new(side * (targetVestSize.X * 0.38), 0.24, backRearZ + 0.20)
					* CFrame.Angles(math.rad(-16), math.rad(side * 22), math.rad(side * -14)),
				accentCol,
				Enum.Material.Neon
			)
			addVestDetail(
				"VestExoTrimRib" .. tag,
				Vector3.new(0.08, 0.36, 0.06),
				CFrame.new(side * (targetVestSize.X * 0.25), 0.14, chestFrontZ - 0.03) * CFrame.Angles(0, 0, math.rad(side * 16)),
				chromeTrimCol,
				Enum.Material.Metal,
				nil,
				0.38
			)
		end
	end

	characterVestPartsCache[vestModel] = vestParts

	if isSeatedInVehicle then
		for _, vp in ipairs(vestParts) do
			vp:SetAttribute("PreSeatTransparency", vp.Transparency)
			vp.Transparency = 1
		end
	end

	vestModel.PrimaryPart = vestCore
	vestModel.Parent = character
	end
end

local function refreshPlayerWeaponVisuals(player: Player)
	attachHandheldWeaponToCharacter(player, player.Character)
	attachArmorVestToCharacter(player, player.Character)
	local veh = findPlayerVehicleModel(player)
	if veh then
		attachOrUpdateVehicleRoofTurret(player, veh)
	end
end

local function buildWeaponLoadoutSnapshot(player: Player): { [string]: any }
	local ownedMap = getPlayerOwnedWeaponsMap(player)
	local equippedId = getAuthoritativeEquippedWeaponId(player)
	local equippedCfg = getWeaponConfigById(equippedId)
	local ownedCsv = encodePlayerOwnedWeaponsCSV(ownedMap)
	local orderList = getWeaponOrderList()

	local ownedList: { string } = {}
	local catalogList: { { [string]: any } } = {}
	for _, wid in ipairs(orderList) do
		local wCfg = getWeaponConfigById(wid)
		local isOwned = (wid == "StarterBlaster") or (ownedMap[wid] == true)
		if isOwned then
			table.insert(ownedList, wid)
		end
		table.insert(catalogList, {
			Id = wCfg.Id,
			Name = wCfg.Name,
			DisplayName = wCfg.DisplayName or wCfg.Name,
			ShortName = wCfg.ShortName,
			Tier = wCfg.Tier or wCfg.RequiredLevel or 1,
			Level = wCfg.Level,
			RequiredLevel = wCfg.RequiredLevel,
			MilestoneLevel = wCfg.MilestoneLevel,
			RecommendedWave = wCfg.RecommendedWave,
			BestAgainst = wCfg.BestAgainst,
			Description = wCfg.Description,
			MeshTemplate = wCfg.MeshTemplate,
			AccentColor = wCfg.AccentColor or wCfg.BoltColor,
			Price = wCfg.Price or wCfg.Cost,
			Cost = wCfg.Cost,
			CoreCost = wCfg.CoreCost,
			RobuxPassKey = wCfg.RobuxPassKey,
			RobuxPrice = wCfg.RobuxPrice,
			Damage = wCfg.Damage,
			Pellets = wCfg.Pellets,
			SplashRadius = wCfg.SplashRadius,
			ArmorPierce = wCfg.ArmorPierce or 0,
			ChainCount = wCfg.ChainCount,
			SlowFactor = wCfg.SlowFactor,
			Cooldown = wCfg.Cooldown or wCfg.FireInterval,
			FireInterval = wCfg.FireInterval,
			Range = wCfg.Range,
			BoltColor = wCfg.BoltColor,
			Style = wCfg.Style,
			Owned = isOwned,
			Equipped = (wid == equippedId),
		})
	end

	local ownedVestsMap = getPlayerOwnedArmorVestsMap(player)
	local equippedVestId = getAuthoritativeEquippedArmorVestId(player)
	local ownedVestsCsv = encodePlayerOwnedArmorVestsCSV(ownedVestsMap)
	local vestOrder = getArmorVestOrderList()

	return {
		Success = true,
		EquippedWeapon = equippedId,
		WeaponLevel = equippedCfg.Level,
		Cash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0)),
		AlienCores = math.max(0, math.floor(tonumber(player:GetAttribute("AlienCores")) or 0)),
		PlayerLevel = math.max(1, math.floor(tonumber(player:GetAttribute("Level")) or 1)),
		VIPOmegaDisruptor = playerHasVipOmegaPass(player),
		OwnedWeapons = ownedMap,
		OwnedWeaponsList = ownedList,
		OwnedWeaponsCSV = ownedCsv,
		WeaponOrder = orderList,
		Weapons = if GameConfig and type(GameConfig.Weapons) == "table" then GameConfig.Weapons else { StarterBlaster = FALLBACK_STARTER_WEAPON },
		WeaponList = catalogList,
		EquippedArmorVest = equippedVestId,
		OwnedArmorVests = ownedVestsMap,
		OwnedArmorVestsCSV = ownedVestsCsv,
		ArmorVestOrder = vestOrder,
		ArmorVests = if GameConfig and type(GameConfig.ArmorVests) == "table" then GameConfig.ArmorVests else { StarterTacShirt = FALLBACK_STARTER_VEST },
		PlayerShield = tonumber(player:GetAttribute("PlayerShield")) or tonumber(player:GetAttribute("Shield")) or 100,
		PlayerMaxShield = tonumber(player:GetAttribute("PlayerMaxShield")) or tonumber(player:GetAttribute("MaxShield")) or 100,
		DefenderShield = tonumber(player:GetAttribute("DefenderShield")) or 100,
		DefenderMaxShield = tonumber(player:GetAttribute("DefenderMaxShield")) or 100,
		DefenderShieldLevel = tonumber(player:GetAttribute("DefenderShieldLevel")) or 1,
	}
end

local function purchaseOrEquipArmorVest(player: Player, requestedVestId: any): { [string]: any }
	local vestId = resolveArmorVestId(requestedVestId)
	local ownedMap = getPlayerOwnedArmorVestsMap(player)
	local currentEq = getAuthoritativeEquippedArmorVestId(player)
	if not vestId then
		return {
			Success = false,
			Message = "Unknown armor vest ID.",
			EquippedArmorVest = currentEq,
			OwnedArmorVests = ownedMap,
			OwnedArmorVestsCSV = encodePlayerOwnedArmorVestsCSV(ownedMap),
			Snapshot = buildGarageSnapshot(player),
		}
	end

	local vestCfg = getArmorVestConfigById(vestId)
	local hasPass = playerHasArmorVestPass(player, vestId)
	local costCash = math.max(0, math.floor(tonumber(vestCfg.Price or vestCfg.Cost) or 0))
	local costCores = math.max(0, math.floor(tonumber(vestCfg.CoreCost) or 0))
	local isFreeVest = (vestId == "StarterTacShirt") or (costCash <= 0 and costCores <= 0)

	if ownedMap[vestId] == true or hasPass or isFreeVest then
		ownedMap[vestId] = true
		local csv = syncPlayerArmorVestState(player, ownedMap, vestId)
		recomputeAndApplyStats(player, true)
		attachArmorVestToCharacter(player, player.Character)

		UpdatePlayerDataEvent:Fire(player, {
			OwnedArmorVests = ownedMap,
			EquippedArmorVest = vestId,
		})

		local eqMsg = string.format("EQUIPPED %s!", string.upper(tostring(vestCfg.DisplayName or vestCfg.Name or vestId)))
		GarageNotificationRemote:FireClient(player, "PurchaseOrEquipArmorVest", true, eqMsg, buildGarageSnapshot(player))
		return {
			Success = true,
			Action = "Equipped",
			JustPurchased = false,
			Message = eqMsg,
			EquippedArmorVest = vestId,
			OwnedArmorVests = ownedMap,
			OwnedArmorVestsCSV = csv,
			PlayerShield = tonumber(player:GetAttribute("PlayerShield")) or 100,
			PlayerMaxShield = tonumber(player:GetAttribute("PlayerMaxShield")) or 100,
			Snapshot = buildGarageSnapshot(player),
		}
	end

	local currentCash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
	local currentCores = math.max(0, math.floor(tonumber(player:GetAttribute("AlienCores")) or 0))
	if currentCash < costCash or currentCores < costCores then
		local missCash = math.max(0, costCash - currentCash)
		local missCores = math.max(0, costCores - currentCores)
		local failMsg = if missCash > 0 and missCores > 0
			then string.format("Need $%s and %d more Alien Cores for %s!", formatCommaInt(missCash), missCores, tostring(vestCfg.DisplayName or vestCfg.Name))
			elseif missCash > 0 then string.format("Need $%s more Coins for %s!", formatCommaInt(missCash), tostring(vestCfg.DisplayName or vestCfg.Name))
			else string.format("Need %d more Alien Cores for %s!", missCores, tostring(vestCfg.DisplayName or vestCfg.Name))
		GarageNotificationRemote:FireClient(player, "PurchaseOrEquipArmorVest", false, failMsg, buildGarageSnapshot(player))
		return {
			Success = false,
			ShortfallCash = missCash,
			ShortfallCores = missCores,
			Message = failMsg,
			EquippedArmorVest = currentEq,
			OwnedArmorVests = ownedMap,
			OwnedArmorVestsCSV = encodePlayerOwnedArmorVestsCSV(ownedMap),
			Snapshot = buildGarageSnapshot(player),
		}
	end

	if costCash > 0 and not trySpendCash(player, costCash, "PurchaseArmorVest_" .. vestId) then
		local freshCash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
		local missCash = math.max(1, costCash - freshCash)
		local failMsg = string.format("Need $%s more Coins for %s!", formatCommaInt(missCash), tostring(vestCfg.DisplayName or vestCfg.Name))
		return {
			Success = false,
			ShortfallCash = missCash,
			ShortfallCores = 0,
			Message = failMsg,
			EquippedArmorVest = currentEq,
			OwnedArmorVests = ownedMap,
			OwnedArmorVestsCSV = encodePlayerOwnedArmorVestsCSV(ownedMap),
			Snapshot = buildGarageSnapshot(player),
		}
	end

	local remainingCores = math.max(0, currentCores - costCores)
	if costCores > 0 then
		player:SetAttribute("AlienCores", remainingCores)
		UpdatePlayerDataEvent:Fire(player, "SetAlienCores", remainingCores)
	end

	ownedMap[vestId] = true
	local updatedCsv = syncPlayerArmorVestState(player, ownedMap, vestId)
	recomputeAndApplyStats(player, true)
	attachArmorVestToCharacter(player, player.Character)

	UpdatePlayerDataEvent:Fire(player, {
		OwnedArmorVests = ownedMap,
		EquippedArmorVest = vestId,
		AlienCores = remainingCores,
	})
	SavePlayerDataEvent:Fire(player, "PurchaseArmorVest")

	local unlockMsg = string.format("UNLOCKED T%d ARMOR: %s!", vestCfg.Tier, string.upper(tostring(vestCfg.DisplayName or vestCfg.Name or vestId)))
	StyleCalloutRemote:FireClient(player, {
		Callout = unlockMsg,
		Multiplier = tonumber(player:GetAttribute("ComboMultiplier")) or 1,
		ComboCount = tonumber(player:GetAttribute("ComboCount")) or 0,
		CashAwarded = 0,
	})
	GarageNotificationRemote:FireClient(player, "PurchaseOrEquipArmorVest", true, unlockMsg, buildGarageSnapshot(player))

	local charRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if charRoot and charRoot:IsA("BasePart") then
		local sfx = Instance.new("Sound")
		sfx.Name = "ArmorVestUnlockChime"
		sfx.SoundId = "rbxassetid://9125402735"
		sfx.Volume = 0.72
		sfx.PlaybackSpeed = 1.14
		sfx.RollOffMaxDistance = 90
		sfx.Parent = charRoot
		sfx:Play()
		Debris:AddItem(sfx, 2.2)
	end

	return {
		Success = true,
		Action = "Purchased",
		JustPurchased = true,
		Message = unlockMsg,
		EquippedArmorVest = vestId,
		OwnedArmorVests = ownedMap,
		OwnedArmorVestsCSV = updatedCsv,
		PlayerShield = tonumber(player:GetAttribute("PlayerShield")) or 100,
		PlayerMaxShield = tonumber(player:GetAttribute("PlayerMaxShield")) or 100,
		Snapshot = buildGarageSnapshot(player),
	}
end

local function purchaseOrEquipWeapon(player: Player, requestedWeaponId: any): { [string]: any }
	local weaponId = resolveWeaponId(requestedWeaponId)
	if not weaponId then
		local snap = buildWeaponLoadoutSnapshot(player)
		snap.Success = false
		snap.Message = "Unknown weapon ID."
		return snap
	end

	local weaponCfg = getWeaponConfigById(weaponId)
	local ownedMap = getPlayerOwnedWeaponsMap(player)
	local hasVipForThis = playerHasMythicWeaponPass(player, weaponId)
	local costCash = math.max(0, math.floor(tonumber(weaponCfg.Cost) or 0))
	local costCores = math.max(0, math.floor(tonumber(weaponCfg.CoreCost) or 0))
	local isFreeWeapon = (weaponId == "StarterBlaster") or (costCash <= 0 and costCores <= 0)

	-- Already owned (or VIPOmegaDisruptor pass owned): equip immediately!
	if ownedMap[weaponId] == true or hasVipForThis or isFreeWeapon then
		ownedMap[weaponId] = true
		syncPlayerWeaponAttributes(player, ownedMap, weaponId)

		UpdatePlayerDataEvent:Fire(player, {
			OwnedWeapons = ownedMap,
			EquippedWeapon = weaponId,
		})
		refreshPlayerWeaponVisuals(player)

		local snap = buildWeaponLoadoutSnapshot(player)
		snap.Success = true
		snap.Action = "Equipped"
		snap.JustPurchased = false
		snap.EquippedWeapon = weaponId
		snap.Message = string.format("EQUIPPED %s!", string.upper(tostring(weaponCfg.Name or weaponId)))
		return snap
	end

	-- Buying new weapon: verify Cash >= weaponCfg.Cost AND AlienCores >= weaponCfg.CoreCost
	local currentCash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
	local currentCores = math.max(0, math.floor(tonumber(player:GetAttribute("AlienCores")) or 0))
	if currentCash < costCash or currentCores < costCores then
		local missCash = math.max(0, costCash - currentCash)
		local missCores = math.max(0, costCores - currentCores)
		local failMsg = if missCash > 0 and missCores > 0
			then string.format("Need $%s and %d more Alien Cores!", formatCommaInt(missCash), missCores)
			elseif missCash > 0 then string.format("Need $%s more Coins!", formatCommaInt(missCash))
			else string.format("Need %d more Alien Cores!", missCores)

		local snap = buildWeaponLoadoutSnapshot(player)
		snap.Success = false
		snap.ShortfallCash = missCash
		snap.ShortfallCores = missCores
		snap.Message = failMsg
		return snap
	end

	if costCash > 0 and not trySpendCash(player, costCash, "PurchaseWeapon_" .. weaponId) then
		local freshCash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
		local snap = buildWeaponLoadoutSnapshot(player)
		snap.Success = false
		snap.ShortfallCash = math.max(1, costCash - freshCash)
		snap.Message = string.format("Need $%s more Coins!", formatCommaInt(math.max(1, costCash - freshCash)))
		return snap
	end

	local remainingCores = math.max(0, currentCores - costCores)
	player:SetAttribute("AlienCores", remainingCores)

	ownedMap[weaponId] = true
	syncPlayerWeaponAttributes(player, ownedMap, weaponId)

	UpdatePlayerDataEvent:Fire(player, {
		OwnedWeapons = ownedMap,
		EquippedWeapon = weaponId,
		AlienCores = remainingCores,
	})
	SavePlayerDataEvent:Fire(player)
	refreshPlayerWeaponVisuals(player)

	-- Celebratory Armory upgrade sound & banner
	local unlockMsg = string.format("UNLOCKED LV.%d %s!", weaponCfg.Level, string.upper(tostring(weaponCfg.Name or weaponId)))
	StyleCalloutRemote:FireClient(player, {
		Callout = unlockMsg,
		Multiplier = tonumber(player:GetAttribute("ComboMultiplier")) or 1,
		ComboCount = tonumber(player:GetAttribute("ComboCount")) or 0,
		CashAwarded = 0,
	})

	local charRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if charRoot and charRoot:IsA("BasePart") then
		local sfx = Instance.new("Sound")
		sfx.Name = "WeaponUnlockChime"
		sfx.SoundId = "rbxassetid://9125402735"
		sfx.Volume = 0.72
		sfx.PlaybackSpeed = 1.16
		sfx.RollOffMaxDistance = 90
		sfx.Parent = charRoot
		sfx:Play()
		Debris:AddItem(sfx, 2.2)
	end

	local snap = buildWeaponLoadoutSnapshot(player)
	snap.Success = true
	snap.Action = "Purchased"
	snap.JustPurchased = true
	snap.EquippedWeapon = weaponId
	snap.Message = unlockMsg
	return snap
end

-- Generous Kid-Friendly Hit Detection & Authoritative Shooting (Remotes.FirePlayerWeapon)
type CandidateAlien = {
	Model: Model,
	Pos: Vector3,
}

local function isAliveAlienCandidate(model: Model): boolean
	if not model.Parent then
		return false
	end
	if model:GetAttribute("Destroyed") == true or model:GetAttribute("IsDead") == true then
		return false
	end
	if Players:GetPlayerFromCharacter(model) ~= nil then
		return false
	end
	if (tonumber(model:GetAttribute("OwnerUserId")) or 0) > 0 or isShowcaseDisplayHierarchy(model) then
		return false
	end
	local alienHp = tonumber(model:GetAttribute("AlienHP"))
	if alienHp ~= nil then
		return alienHp > 0
	end
	local genericHp = tonumber(model:GetAttribute("HP") or model:GetAttribute("Health"))
	if genericHp ~= nil then
		return genericHp > 0
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum and hum.MaxHealth > 0 and hum.Health <= 0 then
		return false
	end
	return true
end

local function getAlienAimCenter(model: Model): Vector3
	local primary = model.PrimaryPart
	if primary then
		return primary.Position
	end
	local hrp = model:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		return hrp.Position
	end
	return model:GetPivot().Position
end

local function collectAliveAlienCandidates(): ({ CandidateAlien }, { [Model]: CandidateAlien })
	local list: { CandidateAlien } = {}
	local byModel: { [Model]: CandidateAlien } = {}

	local function registerModel(inst: Instance?)
		if not inst or not inst.Parent then
			return
		end
		local model: Model? = if inst:IsA("Model") then inst else inst:FindFirstAncestorOfClass("Model")
		if not model or byModel[model] ~= nil then
			return
		end
		if not isAliveAlienCandidate(model) then
			return
		end
		local entry: CandidateAlien = {
			Model = model,
			Pos = getAlienAimCenter(model),
		}
		byModel[model] = entry
		table.insert(list, entry)
	end

	for _, tagged in ipairs(CollectionService:GetTagged("AlienMonster")) do
		registerModel(tagged)
	end

	local patrolsFolder = Workspace:FindFirstChild("LeoCityEnemyPatrols")
	if patrolsFolder then
		for _, child in ipairs(patrolsFolder:GetChildren()) do
			if child:IsA("Model") then
				registerModel(child)
			end
		end
	end

	local missionsFolder = Workspace:FindFirstChild("LeoCityMissions")
	if missionsFolder then
		for _, child in ipairs(missionsFolder:GetChildren()) do
			if child:IsA("Model") then
				registerModel(child)
			elseif child:IsA("Folder") then
				for _, sub in ipairs(child:GetChildren()) do
					if sub:IsA("Model") then
						registerModel(sub)
					end
				end
			end
		end
	end

	for _, tag in ipairs({ "MissionBossTarget", "MissionTarget" }) do
		for _, tagged in ipairs(CollectionService:GetTagged(tag)) do
			registerModel(tagged)
		end
	end

	local goldenChest = Workspace:FindFirstChild("GoldenLandingChest", true)
	if goldenChest then
		registerModel(goldenChest)
	end

	for _, wsChild in ipairs(Workspace:GetChildren()) do
		if string.sub(wsChild.Name, 1, 26) == "OnboardingTutorialTargets_" then
			for _, sub in ipairs(wsChild:GetChildren()) do
				if sub:IsA("Model") then
					registerModel(sub)
				end
			end
		end
	end

	return list, byModel
end

local function distanceToSegment(point: Vector3, segA: Vector3, segB: Vector3): (number, Vector3)
	local ab = segB - segA
	local abLenSq = ab:Dot(ab)
	if abLenSq <= 0.0001 then
		return (point - segA).Magnitude, segA
	end
	local t = math.clamp((point - segA):Dot(ab) / abLenSq, 0, 1)
	local closest = segA + ab * t
	return (point - closest).Magnitude, closest
end

local function minAlienDistanceToSegment(alienPos: Vector3, segA: Vector3, segB: Vector3): (number, Vector3)
	local d0, c0 = distanceToSegment(alienPos, segA, segB)
	local d1, c1 = distanceToSegment(alienPos + Vector3.new(0, 2.1, 0), segA, segB)
	if d1 < d0 then
		return d1, c1
	end
	return d0, c0
end

local function resolveCandidateFromTargetArg(rawTarget: any, byModel: { [Model]: CandidateAlien }): CandidateAlien?
	if typeof(rawTarget) ~= "Instance" then
		return nil
	end
	local cur: Instance? = rawTarget
	while cur and cur ~= Workspace do
		if cur:IsA("Model") and byModel[cur] ~= nil then
			return byModel[cur]
		end
		cur = cur.Parent
	end
	if rawTarget:IsA("Model") and isAliveAlienCandidate(rawTarget) then
		local isKnownTarget = CollectionService:HasTag(rawTarget, "AlienMonster")
			or rawTarget:GetAttribute("IsRoamingPatrolAlien") == true
			or rawTarget:GetAttribute("AlienHP") ~= nil
			or rawTarget.Name == "GoldenLandingChest"
		if isKnownTarget then
			return {
				Model = rawTarget,
				Pos = getAlienAimCenter(rawTarget),
			}
		end
	end
	return nil
end

local function computeAuthoritativeMuzzleAndForward(player: Player, aimHint: Vector3?): (Vector3, Vector3, BasePart?, Model?)
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local hrp = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil

	if hum and hum.SeatPart then
		local seatModel = hum.SeatPart:FindFirstAncestorOfClass("Model")
		if seatModel and not isShowcaseDisplayHierarchy(seatModel) then
			attachOrUpdateVehicleRoofTurret(player, seatModel)
			if aimHint then
				aimRoofTurretAtWorldPos(seatModel, aimHint)
			end
			local turret = seatModel:FindFirstChild("DefenderRoofTurret")
			local muzzle = if turret then (turret:FindFirstChild("TurretMuzzle", true) :: BasePart?) else nil
			local chassis = seatModel.PrimaryPart or (seatModel:FindFirstChild("Chassis") :: BasePart?)
			local fwd = if chassis then chassis.CFrame.LookVector else hum.SeatPart.CFrame.LookVector
			if muzzle then
				return muzzle.Position, fwd, muzzle, seatModel
			elseif turret and turret:IsA("Model") and turret.PrimaryPart then
				return turret.PrimaryPart.Position + Vector3.new(0, 0.35, 0), fwd, turret.PrimaryPart, seatModel
			elseif chassis then
				return chassis.Position + Vector3.new(0, 2.8, 0), fwd, chassis, seatModel
			end
		end
	end

	if char then
		local handWeapon = char:FindFirstChild("EquippedDefenderWeapon")
		if not handWeapon then
			attachHandheldWeaponToCharacter(player, char)
			handWeapon = char:FindFirstChild("EquippedDefenderWeapon")
		end
		local muzzle = if handWeapon then (handWeapon:FindFirstChild("MuzzlePoint", true) :: BasePart?) else nil
		local hand = (char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm")) :: BasePart?
		local fwd = if hrp then hrp.CFrame.LookVector elseif hand then hand.CFrame.LookVector else Vector3.new(0, 0, -1)
		if muzzle then
			return muzzle.Position, fwd, muzzle, nil
		elseif hand then
			return hand.Position + fwd * 0.65, fwd, hand, nil
		elseif hrp then
			return hrp.Position + Vector3.new(0, 1.8, 0), fwd, hrp, nil
		end
	end

	return Vector3.new(0, 4.0, 22), Vector3.new(0, 0, -1), nil, nil
end

local function isFiniteVector3(v: any): boolean
	if typeof(v) ~= "Vector3" then
		return false
	end
	return v.X == v.X and v.Y == v.Y and v.Z == v.Z and math.abs(v.X) < 1e6 and math.abs(v.Y) < 1e6 and math.abs(v.Z) < 1e6
end

local function playMuzzleZapAndRecoil(muzzleHost: BasePart?, seatedVeh: Model?, weaponCfg: WeaponDef)
	if muzzleHost and muzzleHost.Parent then
		local zap = Instance.new("Sound")
		zap.Name = "DefenderLaserZap"
		zap.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		zap.Volume = 0.20
		local lvl = math.clamp(tonumber(weaponCfg.Level) or 1, 1, 10)
		zap.PlaybackSpeed = math.clamp(1.65 - (lvl - 1) * 0.06 + (math.random() - 0.5) * 0.08, 0.85, 1.85)
		zap.RollOffMaxDistance = 95
		zap.Parent = muzzleHost
		zap:Play()
		Debris:AddItem(zap, 0.65)
	end

	if seatedVeh then
		local turret = seatedVeh:FindFirstChild("DefenderRoofTurret")
		local hub = if turret then turret:FindFirstChild("TurretSwivelHub") else nil
		local swivelWeld = if hub then hub:FindFirstChild("TurretSwivelWeld") else nil
		if swivelWeld and swivelWeld:IsA("Weld") then
			local baseC0 = swivelWeld.C0
			swivelWeld.C0 = baseC0 * CFrame.new(0, 0, 0.16)
			task.delay(0.06, function()
				if swivelWeld.Parent then
					swivelWeld.C0 = baseC0
				end
			end)
		end
		if turret then
			local muz = turret:FindFirstChild("TurretMuzzle")
			local flash = if muz then muz:FindFirstChild("TurretMuzzleFlash") else nil
			if flash and flash:IsA("ParticleEmitter") then
				flash:Emit(3)
			end
			for _, sideTag in ipairs({ "L", "R" }) do
				local barrel = turret:FindFirstChild("TurretBarrel" .. sideTag)
				local bWeld = if barrel then barrel:FindFirstChild("TurretBarrelWeld" .. sideTag) else nil
				if bWeld and bWeld:IsA("Weld") then
					local restAttr = bWeld:GetAttribute("RestBarrelC0")
					local restC0 = if typeof(restAttr) == "CFrame" then restAttr else bWeld.C0
					bWeld.C0 = restC0 * CFrame.new(-0.20, 0, 0)
					task.delay(0.07, function()
						if bWeld.Parent then
							bWeld.C0 = restC0
						end
					end)
				end
			end
		end
	end
end

local WEAKPOINT_PART_NAMES: { [string]: boolean } = {
	Head = true,
	Alien_XenomorphCrestHead = true,
	Alien_VoidOverlordHead = true,
	ChestReactorCore = true,
	AlienChestReactorCore = true,
	UnderbellyCore = true,
	SaucerUnderEmitter = true,
	SpiderEyeClusterCore = true,
	Alien_VenomSpitterCarapace = true,
	AlienVenomPustuleCore = true,
	AlienVenomPustuleAmber = true,
	FallbackSpiderEyes = true,
	AlienFallbackCrestHead = true,
	PylonReactorCrystal = true,
}

local ENERGY_SHIELD_BREAKER_WEAPONS: { [string]: boolean } = {
	DualShockPistols = true,
	PulseRifle = true,
	EMPStunCarbine = true,
	CryoBeam = true,
	CryoFreezeCannon = true,
	HeavyPlasmaCannon = true,
	PlasmaDiscThrower = true,
	TeslaCaster = true,
	LaserMinigun = true,
	QuantumRailgun = true,
	ThermalBeamLance = true,
	VoidSingularityRifle = true,
	SolarAnnihilator = true,
	OmegaDisruptor = true,
	OrbitalStrikeDesignator = true,
}

local weaponWeakpointRayParams = RaycastParams.new()
weaponWeakpointRayParams.FilterType = Enum.RaycastFilterType.Include
weaponWeakpointRayParams.IgnoreWater = true

local function isWeakpointInstance(inst: Instance?): (boolean, BasePart?)
	local cur = inst
	while cur and cur ~= Workspace and not cur:IsA("Model") do
		if cur:IsA("BasePart") then
			if WEAKPOINT_PART_NAMES[cur.Name] == true
				or cur:GetAttribute("IsAlienWeakpoint") == true
				or CollectionService:HasTag(cur, "AlienWeakpoint")
			then
				return true, cur
			end
		end
		cur = cur.Parent
	end
	return false, nil
end

local function isEnergyShieldBreakerWeapon(weaponId: string, weaponCfg: WeaponDef): boolean
	if weaponId == "StarterBlaster" then
		return false
	end
	if ENERGY_SHIELD_BREAKER_WEAPONS[weaponId] == true then
		return true
	end
	local styleLower = string.lower(tostring(weaponCfg.Style or ""))
	if string.find(styleLower, "cryo", 1, true) ~= nil
		or string.find(styleLower, "plasma", 1, true) ~= nil
		or string.find(styleLower, "lightning", 1, true) ~= nil
		or string.find(styleLower, "omega", 1, true) ~= nil
	then
		return true
	end
	return false
end

local function probeAlienWeakpointHit(
	alienModel: Model,
	segStart: Vector3,
	segEnd: Vector3,
	isOnFoot: boolean
): (boolean, BasePart?, Vector3?)
	local segVec = segEnd - segStart
	if segVec.Magnitude <= 0.1 then
		return false, nil, nil
	end

	weaponWeakpointRayParams.FilterDescendantsInstances = { alienModel }
	local directHit = Workspace:Raycast(segStart, segVec, weaponWeakpointRayParams)
	if directHit and directHit.Instance then
		local isWp, wpPart = isWeakpointInstance(directHit.Instance)
		if isWp and wpPart then
			return true, wpPart, directHit.Position
		end
	end

	-- Tight ray-to-weakpoint proximity check so deliberate on-foot / ADS shots aimed at glowing cores & heads register crisply
	local bestWp: BasePart? = nil
	local bestClosest: Vector3? = nil
	local bestDist = math.huge
	local assistScale = if isOnFoot then 0.72 else 0.42

	for _, desc in ipairs(alienModel:GetDescendants()) do
		if desc:IsA("BasePart") then
			if WEAKPOINT_PART_NAMES[desc.Name] == true
				or desc:GetAttribute("IsAlienWeakpoint") == true
				or CollectionService:HasTag(desc, "AlienWeakpoint")
			then
				local maxAxis = math.max(desc.Size.X, desc.Size.Y, desc.Size.Z)
				local wpRadius = math.clamp(maxAxis * assistScale, 0.95, 2.85)
				if directHit then
					local dToHit = (directHit.Position - desc.Position).Magnitude
					if dToHit <= wpRadius and dToHit < bestDist then
						bestDist = dToHit
						bestWp = desc
						bestClosest = directHit.Position
					end
				else
					local segDist, closestPt = distanceToSegment(desc.Position, segStart, segEnd)
					if segDist <= wpRadius and segDist < bestDist then
						bestDist = segDist
						bestWp = desc
						bestClosest = desc.Position:Lerp(closestPt, 0.35)
					end
				end
			end
		end
	end

	if bestWp then
		return true, bestWp, bestClosest or bestWp.Position
	end
	if directHit then
		return false, nil, directHit.Position
	end
	return false, nil, nil
end

local function handleFirePlayerWeapon(
	player: Player,
	_requestedWeaponId: any,
	_clientOrigin: any,
	clientAimPoint: any,
	optionalTargetModel: any
)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or not player.Parent then
		return
	end

	local equippedId = getAuthoritativeEquippedWeaponId(player)
	local weaponCfg = getWeaponConfigById(equippedId)
	local isEnergyWeapon = isEnergyShieldBreakerWeapon(equippedId, weaponCfg)

	local aimHint: Vector3? = if isFiniteVector3(clientAimPoint) then (clientAimPoint :: Vector3) else nil
	local origin, fallbackFwd, muzzleHost, seatedVeh = computeAuthoritativeMuzzleAndForward(player, aimHint)
	local hasRoofTurret = (seatedVeh ~= nil and seatedVeh:FindFirstChild("DefenderRoofTurret") ~= nil)
	local hasTurretOverdrive = player:GetAttribute("Pass_TurretOverdrive") == true or player:GetAttribute("TurretOverdrive") == true
	local equippedVehId = normalizeVehicleId(player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle")) or "Compact"

	local now = os.clock()
	local turboCoolingLvl = getTrackLevel(player, "Turbo")
	local reloadServosLvl = getTrackLevel(player, "ReloadServos")
	local coolingFireRateMult = (1.0 + (turboCoolingLvl - 1) * 0.03) * (1.0 + (reloadServosLvl - 1) * 0.012)
	if hasRoofTurret then
		if hasTurretOverdrive then
			coolingFireRateMult *= 1.50
		end
		if equippedVehId == "CyberHover" then
			coolingFireRateMult *= 1.25
		elseif equippedVehId == "ValkyrieBuggy" then
			coolingFireRateMult *= 1.20
		elseif equippedVehId == "NebulaHypercar" then
			coolingFireRateMult *= 1.30
		end
	end
	local minInterval = math.max(0.03, ((tonumber(weaponCfg.FireInterval) or 0.24) / coolingFireRateMult) * 0.82)
	local prevShotAt = lastWeaponFireAt[player.UserId] or 0
	if (now - prevShotAt) < minInterval then
		return
	end
	lastWeaponFireAt[player.UserId] = now

	local roofTurretLvl = getTrackLevel(player, "RoofTurretCore")
	local bonusTurretStuds = if hasRoofTurret then ((roofTurretLvl - 1) * 14.0) else 0.0
	local turretRangeMult = if (hasRoofTurret and hasTurretOverdrive) then 1.35 else 1.0
	local maxRange = math.clamp(((tonumber(weaponCfg.Range) or 135) + bonusTurretStuds) * turretRangeMult, 30, 520)
	local aimDir = fallbackFwd
	local rawAimDist = maxRange
	if aimHint then
		local delta = aimHint - origin
		local dist = delta.Magnitude
		if dist > 0.08 then
			aimDir = delta / dist
			rawAimDist = dist
		end
	end
	if aimDir.Magnitude < 0.05 then
		aimDir = Vector3.new(0, 0, -1)
	else
		aimDir = aimDir.Unit
	end

	local clampedAimPoint = origin + aimDir * math.clamp(rawAimDist, 4.0, maxRange + 12.0)
	local endPos = origin + aimDir * maxRange

	local weaponOverclockLvl = math.max(
		getTrackLevel(player, "WeaponOverclock"),
		math.max(1, math.floor(tonumber(player:GetAttribute("WeaponOverclockLevel")) or 1))
	)
	local vestOverclockBonus = math.max(0, tonumber(player:GetAttribute("VestOverclockBonus")) or 0)
	local weaponOverclockMult = (1.0 + (weaponOverclockLvl - 1) * 0.08) * (1.0 + vestOverclockBonus)
	local weakpointOpticsLvl = getTrackLevel(player, "WeakpointOptics")
	local weakpointOpticsMult = 1.0 + (weakpointOpticsLvl - 1) * 0.03
	local weaponUpgradeBonus = math.max(0, tonumber(player:GetAttribute("WeaponUpgradeBonus")) or 0)
	-- Roof Turret Damage scales with RoofTurretCore (+12%/Lv) + Exotic/Special Combat Perks + base 1.15x turret overcharge!
	local turretDamageMult = 1.0
	if hasRoofTurret then
		turretDamageMult = 1.15 * (1.0 + (roofTurretLvl - 1) * 0.12)
		if equippedVehId == "AlienMechAPC" then
			turretDamageMult *= 1.40
		elseif equippedVehId == "InterceptorAPC" then
			turretDamageMult *= 1.25
		elseif equippedVehId == "RailgunTank" then
			turretDamageMult *= 1.35
		elseif equippedVehId == "OverlordCrawler" then
			turretDamageMult *= 1.50
		end
	end
	local burnMult = 1.0 + math.max(0, tonumber(weaponCfg.BurnBonus) or 0)
	local pelletBaseDamage = math.max(
		1,
		(tonumber(weaponCfg.Damage) or 28)
			* weaponOverclockMult
			* (1.0 + 0.12 * weaponUpgradeBonus)
			* turretDamageMult
			* burnMult
	)
	local configuredCritMult = math.max(1.20, tonumber(weaponCfg.CritMultiplier) or 1.20)
	if hasRoofTurret and equippedVehId == "PhantomBuggy" then
		configuredCritMult = math.max(configuredCritMult, 1.30)
	end
	local pellets = math.clamp(math.floor(tonumber(weaponCfg.Pellets) or 1), 1, 10)
	local splashRadius = math.max(0, tonumber(weaponCfg.SplashRadius) or 0)
	local chainCount = math.clamp(math.floor(tonumber(weaponCfg.ChainCount) or 0), 0, 8)
	local slowFactor = math.clamp(tonumber(weaponCfg.SlowFactor) or 0, 0, 0.9)

	local candidates, byModel = collectAliveAlienCandidates()
	local explicitTarget = resolveCandidateFromTargetArg(optionalTargetModel, byModel)

	local damageByAlien: { [Model]: number } = {}
	local hitPosByAlien: { [Model]: Vector3 } = {}
	local weakpointHitByAlien: { [Model]: boolean } = {}
	local weakpointPartByAlien: { [Model]: BasePart } = {}
	local primaryHitAlien: CandidateAlien? = nil
	local finalHitPos = endPos
	local didLandAnyWeakpoint = false

	-- Static world geometry raycast fallback so missed shots land on streets/walls cleanly
	local filterList: { Instance } = {}
	if player.Character then
		table.insert(filterList, player.Character)
	end
	if seatedVeh then
		table.insert(filterList, seatedVeh)
	end
	local enemyFolder = Workspace:FindFirstChild("LeoCityEnemyPatrols")
	if enemyFolder then
		table.insert(filterList, enemyFolder)
	end
	weaponWorldRayParams.FilterDescendantsInstances = filterList
	local worldHit = Workspace:Raycast(origin, aimDir * maxRange, weaponWorldRayParams)
	if worldHit then
		finalHitPos = worldHit.Position
	elseif aimHint and rawAimDist <= maxRange then
		finalHitPos = origin + aimDir * rawAimDist
	end

	-- Orthogonal basis around aimDir for multi-pellet spread
	local upRef = if math.abs(aimDir.Y) < 0.92 then Vector3.new(0, 1, 0) else Vector3.new(1, 0, 0)
	local rightAxis = aimDir:Cross(upRef).Unit
	local upAxis = rightAxis:Cross(aimDir).Unit

	for pelletIdx = 1, pellets do
		local pelletDir = aimDir
		if pelletIdx > 1 then
			local angle = ((pelletIdx - 2) / math.max(1, pellets - 1)) * math.pi * 2.0
			local spreadTan = 0.055 -- ~3.1 deg kid-friendly tight cluster spread
			pelletDir = (aimDir + (rightAxis * math.cos(angle) + upAxis * math.sin(angle)) * spreadTan).Unit
		end
		local pelletEnd = origin + pelletDir * maxRange
		local hitCand: CandidateAlien? = nil
		local hitSpot = pelletEnd

		-- 1) Explicit target assist on center ray (within Range + 12 AND within 18 studs of [origin, aimPoint])
		if pelletIdx == 1 and explicitTarget ~= nil then
			local distFromOrigin = (explicitTarget.Pos - origin).Magnitude
			if distFromOrigin <= (maxRange + 12.0) then
				local segDist, closestPt = minAlienDistanceToSegment(explicitTarget.Pos, origin, clampedAimPoint)
				if segDist <= 18.0 then
					hitCand = explicitTarget
					hitSpot = closestPt
				end
			end
		end

		-- 2) Closest alive alien within 7.5 studs of [origin, pelletEnd]
		if not hitCand then
			local bestAlongDist = math.huge
			for _, cand in ipairs(candidates) do
				local distFromOrigin = (cand.Pos - origin).Magnitude
				if distFromOrigin <= (maxRange + 6.0) then
					local segDist, closestPt = minAlienDistanceToSegment(cand.Pos, origin, pelletEnd)
					if segDist <= 7.5 and distFromOrigin < bestAlongDist then
						bestAlongDist = distFromOrigin
						hitCand = cand
						hitSpot = closestPt
					end
				end
			end
		end

		if hitCand then
			local isOnFoot = (seatedVeh == nil)
			local isWeakpointCrit, wpPart, exactRayPos = probeAlienWeakpointHit(
				hitCand.Model,
				origin,
				pelletEnd,
				isOnFoot
			)
			if exactRayPos then
				hitSpot = exactRayPos
			else
				hitSpot = hitCand.Pos:Lerp(hitSpot, 0.55)
			end

			local pelletDamage = pelletBaseDamage
			local isMissionWaveAlien = (hitCand.Model:GetAttribute("IsAlienMonster") == true)
			if isWeakpointCrit then
				weakpointHitByAlien[hitCand.Model] = true
				if wpPart then
					weakpointPartByAlien[hitCand.Model] = wpPart
				end
				didLandAnyWeakpoint = true
				-- MissionService applies authoritative 2.2x / 2.6x weakpoint crits on wave aliens & bosses;
				-- WeakpointOptics (+3%/Lv) + precision marksman/sniper rifles stack cleanly on top!
				if isMissionWaveAlien then
					pelletDamage *= weakpointOpticsMult
					if configuredCritMult >= 1.8 then
						pelletDamage *= 1.18
					end
				else
					pelletDamage *= configuredCritMult * weakpointOpticsMult
				end
			elseif not isOnFoot and equippedVehId == "PhantomBuggy" then
				pelletDamage *= 1.15
			end

			damageByAlien[hitCand.Model] = (damageByAlien[hitCand.Model] or 0) + pelletDamage
			if not hitPosByAlien[hitCand.Model] or isWeakpointCrit then
				hitPosByAlien[hitCand.Model] = hitSpot
			end
			if not primaryHitAlien then
				primaryHitAlien = hitCand
				finalHitPos = hitSpot
			end
		end
	end

	-- 3) AoE Splash (75% damage to all alive aliens within SplashRadius of impact center)
	if splashRadius > 0 then
		local splashCenter = if primaryHitAlien then primaryHitAlien.Pos else finalHitPos
		local splashDmg = pelletBaseDamage * 0.75
		for _, cand in ipairs(candidates) do
			if damageByAlien[cand.Model] == nil then
				if (cand.Pos - splashCenter).Magnitude <= splashRadius then
					damageByAlien[cand.Model] = splashDmg
					hitPosByAlien[cand.Model] = cand.Pos
					if not primaryHitAlien then
						primaryHitAlien = cand
					end
				end
			end
		end
	end

	-- 4) Chain Lightning (hops to up to ChainCount nearby alive aliens within 28 studs for 65% damage)
	if chainCount > 0 and primaryHitAlien ~= nil then
		local chainDmg = pelletBaseDamage * 0.65
		local currentAnchorPos = primaryHitAlien.Pos
		for _hop = 1, chainCount do
			local bestChainCand: CandidateAlien? = nil
			local bestChainDist = 28.0
			for _, cand in ipairs(candidates) do
				if damageByAlien[cand.Model] == nil then
					local d = (cand.Pos - currentAnchorPos).Magnitude
					if d <= bestChainDist then
						bestChainDist = d
						bestChainCand = cand
					end
				end
			end
			if not bestChainCand then
				break
			end
			damageByAlien[bestChainCand.Model] = chainDmg
			hitPosByAlien[bestChainCand.Model] = bestChainCand.Pos
			currentAnchorPos = bestChainCand.Pos
		end
	end

	-- 5) Dispatch authoritative damage Bindables & sum totalDamage
	local didHitAlien = false
	local totalDamage = 0
	for alienModel, rawDmg in pairs(damageByAlien) do
		local dealt = math.max(1, math.floor(rawDmg + 0.5))
		local hPos = hitPosByAlien[alienModel] or getAlienAimCenter(alienModel)
		local isWeakHit = (weakpointHitByAlien[alienModel] == true)
		didHitAlien = true
		totalDamage += dealt

		AlienWeaponDamageBindable:Fire(player, alienModel, dealt, equippedId, slowFactor, hPos, {
			IsWeakpoint = isWeakHit,
			HitPart = weakpointPartByAlien[alienModel],
			FromRoofTurret = hasRoofTurret,
			IsEnergyWeapon = isEnergyWeapon,
			ArmorPierce = tonumber(weaponCfg.ArmorPierce) or 0,
			WeaponId = equippedId,
		})
		if alienModel:GetAttribute("IsRoamingPatrolAlien") == true then
			RoamingAlienDamageBindable:Fire(player, alienModel, dealt, hPos)
		end
	end

	if seatedVeh then
		aimRoofTurretAtWorldPos(seatedVeh, finalHitPos)
	end
	playMuzzleZapAndRecoil(muzzleHost, seatedVeh, weaponCfg)

	-- 6) Replicate laser beams, cryo rays, plasma explosions & lightning arcs to all squad clients!
	WeaponFXBroadcastRemote:FireAllClients(
		player,
		equippedId,
		origin,
		finalHitPos,
		didHitAlien,
		math.floor(totalDamage),
		didLandAnyWeakpoint
	)
end

-- FULL 4-CATEGORY VEHICLE CUSTOMIZATION HANDLER (16 Paints, 4 Finishes, 6 Rims, 0..5 Underglows)
local function customizeVehicle(player: Player, rawCategory: any, rawValue: any): (boolean, string)
	local cat = string.lower((string.gsub(tostring(rawCategory or ""), "%s+", "")))
	local cash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))

	if cat == "paint" or cat == "color" then
		local idx = tonumber(rawValue)
		if not idx then
			return false, "Invalid paint index."
		end
		local paintIdx = math.clamp(math.floor(if idx == 0 then 1 else idx), 1, MAX_PAINT_INDEX)
		local entry = PAINT_PALETTE[paintIdx]
		if not entry then
			return false, "Paint option not found."
		end

		local unlocked = getUnlockedPaints(player)
		local key = tostring(paintIdx)
		local effectiveCost = if paintIdx <= 3 then 0 else entry.Price
		local boughtNow = false
		if not unlocked[key] and effectiveCost > 0 then
			if not trySpendCash(player, effectiveCost, "Paint_" .. entry.Name) then
				local need = math.max(1, effectiveCost - cash)
				local failMsg = string.format("Need $%s more for %s Paint!", formatCommaInt(need), entry.Name)
				GarageNotificationRemote:FireClient(player, "CustomizeVehicle", false, failMsg, buildGarageSnapshot(player))
				return false, failMsg
			end
			unlocked[key] = true
			boughtNow = true
			setSyncedUnlockAttribute(player, "UnlockedPaints", unlocked)
		elseif not unlocked[key] then
			unlocked[key] = true
			setSyncedUnlockAttribute(player, "UnlockedPaints", unlocked)
		end

		player:SetAttribute("VehiclePaintIndex", paintIdx)
		player:SetAttribute("SelectedPaint", paintIdx)
		player:SetAttribute("SelectedPaintColor", entry.Color)
		recomputeAndApplyStats(player, false)
		UpdatePlayerDataEvent:Fire(player, "UnlockPaint", paintIdx)

		local veh = findPlayerVehicleModel(player)
		if veh then
			applyLiveCustomizationToVehicle(player, veh)
		else
			spawnOrRefreshPlayerVehicle(player, normalizeVehicleId(player:GetAttribute("EquippedVehicle")) or "Compact", false)
		end

		local msg = if boughtNow
			then string.format("UNLOCKED PAINT: %s!", string.upper(entry.Name))
			else string.format("APPLIED PAINT: %s!", string.upper(entry.Name))
		GarageNotificationRemote:FireClient(player, "CustomizeVehicle", true, msg, buildGarageSnapshot(player))
		return true, msg

	elseif cat == "finish" then
		local finishId = tostring(rawValue or "")
		local matchedId: string? = nil
		for _, fid in ipairs(FINISH_ORDER) do
			if string.lower(fid) == string.lower(finishId) then
				matchedId = fid
				break
			end
		end
		if not matchedId then
			return false, "Invalid finish style."
		end
		local entry = FINISH_PALETTE[matchedId]
		local unlocked = getUnlockedFinishes(player)
		local isFreeUnlocked = unlocked[matchedId] == true or player:GetAttribute("UnlockedFinish_" .. matchedId) == true
		local effectiveFinishCost = if isFreeUnlocked then 0 else entry.Price
		local boughtNow = false

		if not isFreeUnlocked and effectiveFinishCost > 0 then
			if not trySpendCash(player, effectiveFinishCost, "Finish_" .. matchedId) then
				local need = math.max(1, effectiveFinishCost - cash)
				local failMsg = string.format("Need $%s more for %s!", formatCommaInt(need), entry.Name)
				GarageNotificationRemote:FireClient(player, "CustomizeVehicle", false, failMsg, buildGarageSnapshot(player))
				return false, failMsg
			end
			unlocked[matchedId] = true
			boughtNow = true
			player:SetAttribute("UnlockedFinish_" .. matchedId, true)
			setSyncedUnlockAttribute(player, "UnlockedFinishes", unlocked)
		else
			unlocked[matchedId] = true
			player:SetAttribute("UnlockedFinish_" .. matchedId, true)
			setSyncedUnlockAttribute(player, "UnlockedFinishes", unlocked)
		end

		player:SetAttribute("VehicleFinish", matchedId)
		recomputeAndApplyStats(player, false)
		UpdatePlayerDataEvent:Fire(player, "UnlockFinish", matchedId)

		local veh = findPlayerVehicleModel(player)
		if veh then
			applyLiveCustomizationToVehicle(player, veh)
		else
			spawnOrRefreshPlayerVehicle(player, normalizeVehicleId(player:GetAttribute("EquippedVehicle")) or "Compact", false)
		end

		local msg = if boughtNow
			then string.format("UNLOCKED FINISH: %s!", string.upper(entry.Name))
			else string.format("APPLIED FINISH: %s!", string.upper(entry.Name))
		GarageNotificationRemote:FireClient(player, "CustomizeVehicle", true, msg, buildGarageSnapshot(player))
		return true, msg

	elseif cat == "rim" or cat == "rims" or cat == "wheel" then
		local rimIdx = math.clamp(math.floor(tonumber(rawValue) or 1), 1, MAX_RIM_INDEX)
		local entry = RIM_PALETTE[rimIdx]
		if not entry then
			return false, "Invalid rim style."
		end

		local unlocked = getUnlockedRims(player)
		local key = tostring(rimIdx)
		local boughtNow = false
		if not unlocked[key] and entry.Price > 0 then
			if not trySpendCash(player, entry.Price, "Rim_" .. entry.Name) then
				local need = math.max(1, entry.Price - cash)
				local failMsg = string.format("Need $%s more for %s Rims!", formatCommaInt(need), entry.Name)
				GarageNotificationRemote:FireClient(player, "CustomizeVehicle", false, failMsg, buildGarageSnapshot(player))
				return false, failMsg
			end
			unlocked[key] = true
			boughtNow = true
			setSyncedUnlockAttribute(player, "UnlockedRims", unlocked)
		end

		player:SetAttribute("VehicleRimIndex", rimIdx)
		recomputeAndApplyStats(player, false)
		UpdatePlayerDataEvent:Fire(player, "UnlockRim", rimIdx)

		local veh = findPlayerVehicleModel(player)
		if veh then
			applyLiveCustomizationToVehicle(player, veh)
		else
			spawnOrRefreshPlayerVehicle(player, normalizeVehicleId(player:GetAttribute("EquippedVehicle")) or "Compact", false)
		end

		local msg = if boughtNow
			then string.format("UNLOCKED RIMS: %s!", string.upper(entry.Name))
			else string.format("APPLIED RIMS: %s!", string.upper(entry.Name))
		GarageNotificationRemote:FireClient(player, "CustomizeVehicle", true, msg, buildGarageSnapshot(player))
		return true, msg

	elseif cat == "underglow" or cat == "glow" or cat == "neon" then
		local glowIdx = math.clamp(math.floor(tonumber(rawValue) or 0), 0, MAX_UNDERGLOW_INDEX)
		local entry = UNDERGLOW_PALETTE[glowIdx]
		if not entry then
			return false, "Invalid underglow option."
		end

		local unlocked = getUnlockedUnderglows(player)
		local key = tostring(glowIdx)
		local boughtNow = false
		if not unlocked[key] and entry.Price > 0 then
			if not trySpendCash(player, entry.Price, "Underglow_" .. entry.Name) then
				local need = math.max(1, entry.Price - cash)
				local failMsg = string.format("Need $%s more for %s Underglow!", formatCommaInt(need), entry.Name)
				GarageNotificationRemote:FireClient(player, "CustomizeVehicle", false, failMsg, buildGarageSnapshot(player))
				return false, failMsg
			end
			unlocked[key] = true
			boughtNow = true
			setSyncedUnlockAttribute(player, "UnlockedUnderglows", unlocked)
		end

		player:SetAttribute("VehicleUnderglowIndex", glowIdx)
		recomputeAndApplyStats(player, false)
		UpdatePlayerDataEvent:Fire(player, "UnlockUnderglow", glowIdx)

		local veh = findPlayerVehicleModel(player)
		if veh then
			applyLiveCustomizationToVehicle(player, veh)
		else
			spawnOrRefreshPlayerVehicle(player, normalizeVehicleId(player:GetAttribute("EquippedVehicle")) or "Compact", false)
		end

		local msg = if glowIdx == 0
			then "UNDERGLOW: OFF"
			elseif boughtNow then string.format("UNLOCKED UNDERGLOW: %s!", string.upper(entry.Name))
			else string.format("APPLIED UNDERGLOW: %s!", string.upper(entry.Name))
		GarageNotificationRemote:FireClient(player, "CustomizeVehicle", true, msg, buildGarageSnapshot(player))
		return true, msg
	end

	return false, "Unknown customization category."
end

--------------------------------------------------------------------------------
-- 11. Drive-Thru Pit-Stop Instant 100% Repair + Heat Bounty Banking
--     (NEVER auto-opens SpeedShopUI and NEVER traps the player!)
--------------------------------------------------------------------------------
local repairCooldowns: { [number]: number } = {}

local function bankPlayerBountyAtPitStop(player: Player): number
	local preBounty = math.max(0, math.floor(tonumber(player:GetAttribute("UnbankedBounty") or player:GetAttribute("PendingHeatBounty")) or 0))

	BankHeatBountyEvent:Fire(player, "Pit-Stop Repair Arch")
	local folderBank = serverEventsFolder:FindFirstChild("BankHeatBountyEvent") :: BindableEvent?
	if folderBank then
		folderBank:Fire(player, "Pit-Stop Repair Arch")
	end

	-- Trigger ChaosAndEconomyService's authoritative Pit-Stop Repair Arch bounty bank Bindable
	local chaosEvents = ServerStorage:FindFirstChild("ServerEvents")
	if chaosEvents then
		local mechTrig = chaosEvents:FindFirstChild("MechanicTriggered")
		if mechTrig and mechTrig:IsA("BindableEvent") then
			mechTrig:Fire(player)
		end
	end

	-- If OnGaragePad listener already banked synchronously milliseconds earlier, read the exact banked amount!
	local reportedBanked = preBounty
	if reportedBanked == 0 then
		local lastAt = tonumber(player:GetAttribute("LastBankedBountyAt")) or 0
		if lastAt > 0 and (os.clock() - lastAt) <= 0.25 then
			reportedBanked = math.max(0, math.floor(tonumber(player:GetAttribute("LastBankedBountyAmount")) or 0))
		end
	end

	-- Fallback guarantee: if no external listener consumed UnbankedBounty, bank it directly into Cash
	if preBounty > 0 then
		task.defer(function()
			if not player.Parent then
				return
			end
			local stillPending = math.max(0, math.floor(tonumber(player:GetAttribute("UnbankedBounty")) or 0))
			if stillPending > 0 then
				player:SetAttribute("UnbankedBounty", 0)
				local cashBefore = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
				AddCashEvent:Fire(player, stillPending, "PitStopBountyBank")
				local folderAdd = serverEventsFolder:FindFirstChild("AddCashEvent") :: BindableEvent?
				if folderAdd then
					folderAdd:Fire(player, stillPending, "PitStopBountyBank")
				end
				SpawnCoinBurstFXRemote:FireClient(
					player,
					getPlayerWorldPosition(player) + Vector3.new(0, 3.8, 0),
					10,
					stillPending,
					true
				)
				task.defer(function()
					if player.Parent then
						local cashAfter = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
						if cashAfter <= cashBefore then
							player:SetAttribute("Cash", cashBefore + stillPending)
						end
					end
				end)
			end
		end)
	end

	return reportedBanked
end

local function pitStopRepairAndBank(player: Player, stationName: string?, respawnCFrame: CFrame?, isPitStopBay: boolean?): (boolean, string)
	local now = os.clock()
	if repairCooldowns[player.UserId] and now - repairCooldowns[player.UserId] < 2.5 then
		return false, "Pit-Stop cooling down."
	end
	repairCooldowns[player.UserId] = now

	recomputeAndApplyStats(player, true)
	local maxHealth = tonumber(player:GetAttribute("VehicleMaxHealth")) or 100
	player:SetAttribute("VehicleHealth", maxHealth)
	player:SetAttribute("VehicleDamageRatio", 0)
	player:SetAttribute("LastRepairTime", os.time())

	if respawnCFrame then
		player:SetAttribute("LastMechanicRespawnCFrame", respawnCFrame)
	end

	local vehicleModel = findPlayerVehicleModel(player)
	if vehicleModel then
		vehicleModel:SetAttribute("Health", maxHealth)
		vehicleModel:SetAttribute("Damage", 0)
		vehicleModel:SetAttribute("IsWrecked", false)
	end

	RepairPlayerVehicleEvent:Fire(player)
	local folderRepairPlayer = serverEventsFolder:FindFirstChild("RepairPlayerVehicleEvent") :: BindableEvent?
	if folderRepairPlayer then
		folderRepairPlayer:Fire(player)
	end

	local bankedBounty = bankPlayerBountyAtPitStop(player)
	local _ = isPitStopBay
	local _ = bankedBounty

	local label = if stationName and stationName ~= "" then stationName else "SAFE BAY"

	VehicleRepairedEvent:Fire(player, label, 0)
	local folderRepairEv = serverEventsFolder:FindFirstChild("VehicleRepairedEvent") :: BindableEvent?
	if folderRepairEv then
		folderRepairEv:Fire(player, label, 0)
	end

	-- Silent Safe Bay repair & banking: physical flying coins (SpawnCoinBurstFX) & instant green HP refill communicate 100% visually with zero toast box spam!
	GarageNotificationRemote:FireClient(player, "RepairVehicle", true, "", buildGarageSnapshot(player))
	return true, ""
end

--------------------------------------------------------------------------------
-- 12. RemoteEvent, RemoteFunction & Inter-Service Bindable Wiring
--------------------------------------------------------------------------------
GetGarageDataFunction.OnServerInvoke = function(player: Player)
	return buildGarageSnapshot(player)
end

GetWeaponLoadoutFunction.OnServerInvoke = function(player: Player)
	return buildWeaponLoadoutSnapshot(player)
end

PurchaseOrEquipWeaponFunction.OnServerInvoke = function(player: Player, arg1: any, arg2: any)
	local weaponId = arg1
	if arg2 ~= nil then
		local s1 = tostring(arg1 or "")
		local s2 = tostring(arg2 or "")
		if s1 == "Buy" or s1 == "Equip" or (GameConfig and type(GameConfig.Weapons) == "table" and GameConfig.Weapons[s2] ~= nil) then
			weaponId = arg2
		end
	end
	return purchaseOrEquipWeapon(player, weaponId)
end

PurchaseOrEquipArmorVestFunction.OnServerInvoke = function(player: Player, arg1: any, arg2: any)
	local vestId = arg1
	if arg2 ~= nil then
		local s1 = tostring(arg1 or "")
		local s2 = tostring(arg2 or "")
		if s1 == "Buy" or s1 == "Equip" or (GameConfig and type(GameConfig.ArmorVests) == "table" and GameConfig.ArmorVests[s2] ~= nil) then
			vestId = arg2
		end
	end
	return purchaseOrEquipArmorVest(player, vestId)
end

FirePlayerWeaponRemote.OnServerEvent:Connect(handleFirePlayerWeapon)

VehicleEnteredRemote.OnServerEvent:Connect(function(player: Player)
	task.defer(function()
		if player and player.Parent then
			local veh = findPlayerVehicleModel(player)
			if veh then
				attachOrUpdateVehicleRoofTurret(player, veh)
			end
		end
	end)
end)

BuyUpgradeRemote.OnServerEvent:Connect(function(player: Player, trackName: any)
	purchaseUpgrade(player, trackName)
end)

UpgradeVehicleRemote.OnServerEvent:Connect(function(player: Player, trackName: any)
	purchaseUpgrade(player, trackName)
end)

PurchaseUpgradeFunction.OnServerInvoke = function(player: Player, trackName: any)
	local ok, _msg = purchaseUpgrade(player, trackName)
	return ok
end

PurchaseOrEquipGadgetFunction.OnServerInvoke = function(player: Player, gadgetId: any)
	local ok, msg = purchaseOrEquipGadget(player, gadgetId)
	return {
		Success = ok,
		Message = msg,
		Snapshot = buildGarageSnapshot(player),
	}
end

QuickUnlockNextVehicleFunction.OnServerInvoke = function(player: Player, optionalTargetVehicleId: any)
	return quickUnlockNextVehicle(player, optionalTargetVehicleId)
end

UnlockVehicleRemote.OnServerEvent:Connect(function(player: Player, vehicleId: any)
	unlockOrSelectVehicle(player, vehicleId, nil)
end)

PurchaseVehicleRemote.OnServerEvent:Connect(function(player: Player, vehicleId: any)
	unlockOrSelectVehicle(player, vehicleId, nil)
end)

EquipVehicleRemote.OnServerEvent:Connect(function(player: Player, vehicleId: any)
	unlockOrSelectVehicle(player, vehicleId, nil)
end)

SelectVehicleRemote.OnServerEvent:Connect(function(player: Player, vehicleId: any, paintIndex: any)
	unlockOrSelectVehicle(player, vehicleId, paintIndex)
end)

SelectPaintRemote.OnServerEvent:Connect(function(player: Player, paintIndex: any)
	customizeVehicle(player, "Paint", paintIndex)
end)

CustomizeVehicleFunction.OnServerInvoke = function(player: Player, category: any, value: any)
	local ok, msg = customizeVehicle(player, category, value)
	return { Success = ok, Message = msg, Snapshot = buildGarageSnapshot(player) }
end

RepairVehicleRemote.OnServerEvent:Connect(function(player: Player, stationName: any)
	pitStopRepairAndBank(player, if type(stationName) == "string" then stationName else "Pit-Stop", nil, true)
end)

RootMechanicRemote.OnServerEvent:Connect(function(player: Player, stationName: any)
	pitStopRepairAndBank(player, if type(stationName) == "string" then stationName else "Pit-Stop", nil, true)
end)

-- Allow MonetizationService (e.g. GoldenBulldozerPass) to unlock vehicles & cosmetics cleanly
UnlockCustomizationBindable.Event:Connect(function(player: Player, kind: any, value: any, autoEquip: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	local k = string.lower(tostring(kind or ""))
	if k == "vehicle" then
		local vid = normalizeVehicleId(value)
		if vid then
			local unlocked = getUnlockedVehiclesMap(player)
			unlocked[vid] = true
			setUnlockedVehiclesMap(player, unlocked)
			UpdatePlayerDataEvent:Fire(player, "UnlockVehicle", vid)
			if autoEquip == true then
				player:SetAttribute("EquippedVehicle", vid)
				player:SetAttribute("SelectedVehicle", vid)
				recomputeAndApplyStats(player, true)
				spawnOrRefreshPlayerVehicle(player, vid, true)
			end
		end
	elseif k == "paint" then
		local pIdx = math.clamp(math.floor(tonumber(value) or GOLD_PAINT_INDEX), 1, MAX_PAINT_INDEX)
		local unlocked = getUnlockedPaints(player)
		unlocked[tostring(pIdx)] = true
		setSyncedUnlockAttribute(player, "UnlockedPaints", unlocked)
		UpdatePlayerDataEvent:Fire(player, "UnlockPaint", pIdx)
		if autoEquip == true then
			player:SetAttribute("VehiclePaintIndex", pIdx)
			player:SetAttribute("SelectedPaint", pIdx)
			local entry = PAINT_PALETTE[pIdx]
			if entry then
				player:SetAttribute("SelectedPaintColor", entry.Color)
			end
			local veh = findPlayerVehicleModel(player)
			if veh then
				applyLiveCustomizationToVehicle(player, veh)
			end
		end
	elseif k == "finish" then
		local rawFid = tostring(value or "Gloss")
		local matchedFid: string? = nil
		for _, fid in ipairs(FINISH_ORDER) do
			if string.lower(fid) == string.lower(rawFid) then
				matchedFid = fid
				break
			end
		end
		if matchedFid then
			local unlocked = getUnlockedFinishes(player)
			unlocked[matchedFid] = true
			player:SetAttribute("UnlockedFinish_" .. matchedFid, true)
			setSyncedUnlockAttribute(player, "UnlockedFinishes", unlocked)
			UpdatePlayerDataEvent:Fire(player, { UnlockedFinishes = unlocked })
			if autoEquip == true then
				player:SetAttribute("VehicleFinish", matchedFid)
				UpdatePlayerDataEvent:Fire(player, "UnlockFinish", matchedFid)
				local veh = findPlayerVehicleModel(player)
				if veh then
					applyLiveCustomizationToVehicle(player, veh)
				end
			end
		end
	elseif k == "weapon" then
		local wid = resolveWeaponId(value)
		if wid then
			local owned = getPlayerOwnedWeaponsMap(player)
			owned[wid] = true
			player:SetAttribute("OwnedWeaponsCSV", encodePlayerOwnedWeaponsCSV(owned))
			if autoEquip == true then
				local wCfg = getWeaponConfigById(wid)
				player:SetAttribute("EquippedWeapon", wid)
				player:SetAttribute("WeaponLevel", wCfg.Level)
				UpdatePlayerDataEvent:Fire(player, {
					OwnedWeapons = owned,
					EquippedWeapon = wid,
				})
			else
				UpdatePlayerDataEvent:Fire(player, "UnlockWeapon", wid)
			end
			refreshPlayerWeaponVisuals(player)
		end
	elseif k == "armorvest" or k == "vest" then
		local vid = resolveArmorVestId(value)
		if vid then
			local owned = getPlayerOwnedArmorVestsMap(player)
			owned[vid] = true
			local nextEq = if autoEquip == true then vid else getAuthoritativeEquippedArmorVestId(player)
			syncPlayerArmorVestState(player, owned, nextEq)
			recomputeAndApplyStats(player, true)
			attachArmorVestToCharacter(player, player.Character)
			UpdatePlayerDataEvent:Fire(player, {
				OwnedArmorVests = owned,
				EquippedArmorVest = nextEq,
			})
		end
	elseif k == "turretoverdrive" or k == "vipbundle" or k == "apexcommanderexo" then
		if k == "apexcommanderexo" then
			local owned = getPlayerOwnedArmorVestsMap(player)
			owned.ApexCommanderExo = true
			syncPlayerArmorVestState(player, owned, if autoEquip == false then getAuthoritativeEquippedArmorVestId(player) else "ApexCommanderExo")
		end
		recomputeAndApplyStats(player, true)
		refreshPlayerWeaponVisuals(player)
	end
	GarageNotificationRemote:FireClient(player, "Sync", true, "", buildGarageSnapshot(player))
end)

-- Chapter 1 Gatekeeper Boss Defeated -> Free 3D GT Racing Wing ("Gloss" Finish) Unlock Gift!
local function grantChapter1FreeGlossWing(playerArg: any)
	if typeof(playerArg) ~= "Instance" or not playerArg:IsA("Player") or not playerArg.Parent then
		return
	end
	local player: Player = playerArg
	local unlocked = getUnlockedFinishes(player)
	local alreadyGranted = (unlocked.Gloss == true) and (player:GetAttribute("UnlockedFinish_Gloss") == true)

	unlocked.Gloss = true
	player:SetAttribute("UnlockedFinish_Gloss", true)
	setSyncedUnlockAttribute(player, "UnlockedFinishes", unlocked)
	UpdatePlayerDataEvent:Fire(player, {
		UnlockedFinishes = unlocked,
	})

	if not alreadyGranted then
		GarageNotificationRemote:FireClient(
			player,
			"Sync",
			true,
			"FREE 3D GT RACING WING UNLOCKED!",
			buildGarageSnapshot(player)
		)
	end
end

Mission1ChestOpenedEvent.Event:Connect(function(playerArg: any)
	grantChapter1FreeGlossWing(playerArg)
end)

Mission1Step3CompletedEvent.Event:Connect(function(playerArg: any)
	grantChapter1FreeGlossWing(playerArg)
end)

task.spawn(function()
	local svEvents = ServerStorage:WaitForChild("ServerEvents", 15)
	if not svEvents then
		return
	end
	local chestEv = svEvents:WaitForChild("Mission1ChestOpened", 15)
	if chestEv and chestEv:IsA("BindableEvent") and chestEv ~= Mission1ChestOpenedEvent then
		chestEv.Event:Connect(function(playerArg: any)
			grantChapter1FreeGlossWing(playerArg)
		end)
	end
	local step3Ev = svEvents:WaitForChild("Mission1Step3Completed", 15)
	if step3Ev and step3Ev:IsA("BindableEvent") and step3Ev ~= Mission1Step3CompletedEvent then
		step3Ev.Event:Connect(function(playerArg: any)
			grantChapter1FreeGlossWing(playerArg)
		end)
	end
end)

local function handleCompositeGarageAction(player: Player, action: any, arg1: any, arg2: any)
	local act = string.lower(tostring(action or ""))
	if act == "buyupgrade" or act == "upgrade" then
		purchaseUpgrade(player, arg1)
	elseif act == "unlockvehicle" or act == "buyvehicle" or act == "selectvehicle" or act == "equipvehicle" then
		unlockOrSelectVehicle(player, arg1, arg2)
	elseif act == "quickunlocknextvehicle" or act == "quickunlock" then
		quickUnlockNextVehicle(player, arg1)
	elseif act == "purchaseorequipgadget" or act == "gadget" or act == "equipgadget" or act == "buygadget" then
		purchaseOrEquipGadget(player, arg1)
	elseif act == "purchaseorequipweapon" or act == "weapon" or act == "equipweapon" or act == "buyweapon" then
		purchaseOrEquipWeapon(player, arg1)
	elseif act == "purchaseorequiparmorvest" or act == "armorvest" or act == "vest" or act == "equipvest" or act == "buyvest" then
		purchaseOrEquipArmorVest(player, arg1)
	elseif act == "customize" or act == "customizevehicle" then
		customizeVehicle(player, arg1, arg2)
	elseif act == "selectpaint" or act == "paint" then
		customizeVehicle(player, "Paint", arg1)
	elseif act == "repair" or act == "repairvehicle" or act == "mechanicspot" or act == "pitstop" then
		pitStopRepairAndBank(player, if type(arg1) == "string" then arg1 else "Pit-Stop", nil, true)
	elseif act == "closespeedshop" then
		player:SetAttribute("SpeedShopOpen", false)
		SpeedShopToggleRemote:FireClient(player, false, buildGarageSnapshot(player))
	end
end

GarageActionRemote.OnServerEvent:Connect(handleCompositeGarageAction)
SpeedShopActionRemote.OnServerEvent:Connect(handleCompositeGarageAction)
RootGarageRemote.OnServerEvent:Connect(handleCompositeGarageAction)
RootSpeedShopRemote.OnServerEvent:Connect(handleCompositeGarageAction)

--------------------------------------------------------------------------------
-- 13. Never-Stuck Physical Pit-Stop Bays (GaragePad / PitStop / MechanicSpot)
--------------------------------------------------------------------------------
local GARAGE_PAD_RADIUS = 24
local SAFE_BAY_DRIVE_THRU_RADIUS = 16.5
type SafeBayPadEntry = {
	Pad: BasePart,
	SpotName: string,
	IsGarageBay: boolean,
}
local garagePads: { BasePart } = {}
local garagePadSet: { [Instance]: boolean } = {}
local safeBayPads: { SafeBayPadEntry } = {}
local boundPads: { [Instance]: boolean } = {}
local garageBayDebounces: { [number]: number } = {}

local function resolvePlayerFromHit(hit: BasePart): Player?
	local model = hit:FindFirstAncestorOfClass("Model")
	if model then
		if model:GetAttribute("IsShowcaseDisplay") == true then
			return nil
		end
		local directPlayer = Players:GetPlayerFromCharacter(model)
		if directPlayer then
			return directPlayer
		end
		local ownerId = model:GetAttribute("OwnerUserId")
		if type(ownerId) == "number" then
			return Players:GetPlayerByUserId(ownerId)
		end
		local seat = model:FindFirstChildOfClass("VehicleSeat")
		if seat and seat.Occupant and seat.Occupant.Parent then
			return Players:GetPlayerFromCharacter(seat.Occupant.Parent)
		end
	end
	return nil
end

--------------------------------------------------------------------------------
-- 13B. Physical 3D Dealership Showcase Pads ("VehicleShowcasePad")
--      Drive onto any rotating 3D showcase car to instantly buy/equip & morph!
--------------------------------------------------------------------------------
type ShowcasePadState = {
	Root: Instance,
	BasePart: BasePart,
	VehicleId: string,
	DisplayCar: Model?,
	BaseCarPivot: CFrame?,
	YawDeg: number,
	Rings: { BasePart },
	BaseRingSize: Vector3,
	NameLabel: TextLabel?,
	PriceLabel: TextLabel?,
	TierBadge: Frame?,
	TierLabel: TextLabel?,
	ProgressFill: Frame?,
	CoinBadge: Frame?,
}

local showcasePads: { ShowcasePadState } = {}
local boundShowcaseRoots: { [Instance]: boolean } = {}
local showcaseTouchDebounces: { [number]: number } = {}

local SHOWCASE_SHORT_NAMES: { [string]: string } = {
	Compact = "TURBO HATCH",
	Sedan = "BRUISER V6",
	Muscle = "MUSCLE V8",
	Rally = "FROSTBITE AWD",
	SUV = "SENTINEL 4X4",
	Pickup = "RAMMER 6X6",
	Sports = "VORTEX GT",
	Van = "VAULT RIG",
	MonsterTruck = "MONSTER XL",
	SemiTruck = "WEDGE SEMI",
	DumpTruck = "TITAN HAULER",
	Bulldozer = "GOLIATH DOZER",
	WreckerCrane = "SIEGE WRECKER",
	ApexLeviathan = "LEVIATHAN",
}

local function getShowcaseShortName(vehId: string, spec: VehicleSpec): string
	if VehicleCatalog and type(VehicleCatalog.getShortName) == "function" then
		local ok, shortName = pcall(VehicleCatalog.getShortName, vehId)
		if ok and type(shortName) == "string" and shortName ~= "" and shortName ~= vehId then
			return string.upper(shortName)
		end
	end
	local mapped = SHOWCASE_SHORT_NAMES[vehId]
	if mapped then
		return mapped
	end
	if type(GameConfig) == "table" and type(GameConfig.Vehicles) == "table" then
		local gcVeh = GameConfig.Vehicles[vehId]
		if type(gcVeh) == "table" and type(gcVeh.ShortName) == "string" and gcVeh.ShortName ~= "" then
			return string.upper(gcVeh.ShortName)
		end
	end
	return string.upper(spec.DisplayName or vehId)
end

local SHOWCASE_BUILD_FALLBACKS: { [string]: string } = {
	Rally = "Compact",
	Van = "SUV",
	SemiTruck = "Pickup",
	DumpTruck = "MonsterTruck",
	WreckerCrane = "MonsterTruck",
	ApexLeviathan = "Bulldozer",
}

local SHOWCASE_DEFAULT_PAINTS: { [string]: number } = {
	Sedan = 4,
	Muscle = 3,
	Rally = 5,
	SUV = 10,
	Pickup = 9,
	Sports = 8,
	Van = 12,
	MonsterTruck = 6,
	SemiTruck = 15,
	DumpTruck = 6,
	Bulldozer = 16,
	WreckerCrane = 5,
	ApexLeviathan = 16,
}

local function isPartOfShowcasePad(inst: Instance): boolean
	if isShowcaseDisplayHierarchy(inst) then
		return false
	end
	if CollectionService:HasTag(inst, "VehicleShowcasePad") or inst:GetAttribute("ShowcaseVehicleId") ~= nil then
		return true
	end
	local p = inst.Parent
	while p and p ~= Workspace do
		if CollectionService:HasTag(p, "VehicleShowcasePad") or p:GetAttribute("ShowcaseVehicleId") ~= nil then
			return true
		end
		p = p.Parent
	end
	return false
end

local function computeWorldPartTopY(part: BasePart): (number, number)
	local cf = part.CFrame
	local sz = part.Size
	local halfWorldY = 0.5 * (
		math.abs(cf.RightVector.Y) * sz.X
		+ math.abs(cf.UpVector.Y) * sz.Y
		+ math.abs(cf.LookVector.Y) * sz.Z
	)
	return cf.Position.Y + halfWorldY, cf.Position.Y - halfWorldY
end

local function pulseShowcaseInsufficientRing(state: ShowcasePadState, player: Player, cash: number, price: number)
	local spec = VEHICLE_CATALOG[state.VehicleId] or VEHICLE_CATALOG.Sedan
	local tierColor = getSmashTierColor(spec.BaseSmashTier)
	local warnAmber = Color3.fromRGB(255, 172, 38)

	for _, ring in ipairs(state.Rings) do
		if ring.Parent then
			ring.Color = warnAmber
			local pulseSize = Vector3.new(state.BaseRingSize.X + 0.14, state.BaseRingSize.Y + 2.2, state.BaseRingSize.Z + 2.2)
			ring.Size = pulseSize
			TweenService:Create(
				ring,
				TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{
					Size = state.BaseRingSize,
					Color = tierColor,
				}
			):Play()
		end
	end

	local ratio = if price > 0 then math.clamp(cash / price, 0.06, 0.98) else 1.0
	if state.ProgressFill then
		state.ProgressFill.Size = UDim2.fromScale(ratio, 1)
		state.ProgressFill.BackgroundColor3 = warnAmber
	end
	if state.PriceLabel then
		state.PriceLabel.Text = string.format("T%d - $%s", spec.BaseSmashTier, formatCommaInt(price))
		state.PriceLabel.TextColor3 = warnAmber
	end

	local tickSfx = Instance.new("Sound")
	tickSfx.Name = "ShowcaseProgressTick"
	tickSfx.SoundId = "rbxassetid://9119713951"
	tickSfx.Volume = 0.5
	tickSfx.PlaybackSpeed = 1.15
	tickSfx.RollOffMaxDistance = 80
	tickSfx.Parent = state.BasePart
	tickSfx:Play()
	Debris:AddItem(tickSfx, 1.5)

	-- Non-blocking visual coin counter (zero blocking menus!)
	StyleCalloutRemote:FireClient(player, {
		Callout = string.format("$%s / $%s", formatCommaInt(cash), formatCommaInt(price)),
		Multiplier = tonumber(player:GetAttribute("ComboMultiplier")) or 1,
		ComboCount = tonumber(player:GetAttribute("ComboCount")) or 0,
		CashAwarded = 0,
	})
end

local function updateShowcasePadVisualForNearestPlayer(state: ShowcasePadState, pulseAlpha: number)
	if not state.BasePart.Parent then
		return
	end
	syncCatalogFromGameConfig()
	local spec = VEHICLE_CATALOG[state.VehicleId] or VEHICLE_CATALOG.Sedan
	local price = getVehiclePrice(state.VehicleId)
	local tierColor = getSmashTierColor(spec.BaseSmashTier)
	local emeraldReady = Color3.fromRGB(42, 236, 122):Lerp(Color3.fromRGB(115, 255, 168), pulseAlpha)
	local equippedCyan = Color3.fromRGB(88, 214, 255)

	local padPos = state.BasePart.Position
	local nearestPlayer: Player? = nil
	local bestDistSq = 180 * 180

	for _, plr in ipairs(Players:GetPlayers()) do
		local veh = findPlayerVehicleModel(plr)
		local pPos: Vector3? = if veh and veh.PrimaryPart then veh.PrimaryPart.Position else nil
		if not pPos and plr.Character then
			local hrp = plr.Character:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				pPos = hrp.Position
			end
		end
		if pPos then
			local dx = pPos.X - padPos.X
			local dz = pPos.Z - padPos.Z
			local dSq = dx * dx + dz * dz
			if dSq < bestDistSq then
				bestDistSq = dSq
				nearestPlayer = plr
			end
		end
	end

	local ringColor = tierColor
	local tierPriceText = string.format("T%d - $%s", spec.BaseSmashTier, formatCommaInt(price))
	local labelText = tierPriceText
	local labelColor = Color3.fromRGB(244, 248, 255)
	local fillRatio = 0.0
	local fillColor = tierColor
	local showCoin = true

	if nearestPlayer then
		local unlocked = getUnlockedVehiclesMap(nearestPlayer)
		local curEq = normalizeVehicleId(nearestPlayer:GetAttribute("EquippedVehicle")) or "Compact"
		local cash = math.max(0, math.floor(tonumber(nearestPlayer:GetAttribute("Cash")) or 0))

		if curEq == state.VehicleId and unlocked[state.VehicleId] then
			ringColor = equippedCyan
			labelText = string.format("T%d - EQUIPPED", spec.BaseSmashTier)
			labelColor = equippedCyan
			fillRatio = 1.0
			fillColor = equippedCyan
			showCoin = false
		elseif unlocked[state.VehicleId] or price <= 0 then
			ringColor = emeraldReady
			labelText = string.format("T%d - OWNED", spec.BaseSmashTier)
			labelColor = emeraldReady
			fillRatio = 1.0
			fillColor = emeraldReady
			showCoin = false
		elseif cash >= price then
			ringColor = emeraldReady
			labelText = tierPriceText
			labelColor = emeraldReady
			fillRatio = 1.0
			fillColor = emeraldReady
			showCoin = false
		else
			ringColor = tierColor
			fillRatio = math.clamp(cash / math.max(1, price), 0.06, 0.96)
			labelText = tierPriceText
			labelColor = Color3.fromRGB(242, 246, 252)
			fillColor = tierColor
			showCoin = true
		end
	end

	for _, ring in ipairs(state.Rings) do
		if ring.Parent then
			ring.Color = ringColor
		end
	end
	if state.TierBadge then
		state.TierBadge.BackgroundColor3 = tierColor
	end
	if state.TierLabel then
		state.TierLabel.Text = string.format("T%d", spec.BaseSmashTier)
	end
	if state.CoinBadge then
		state.CoinBadge.Visible = showCoin
	end
	if state.PriceLabel then
		state.PriceLabel.Position = UDim2.fromScale(0.05, 0.12)
		state.PriceLabel.Size = UDim2.fromScale(0.90, 0.66)
		state.PriceLabel.Text = labelText
		state.PriceLabel.TextColor3 = labelColor
	end
	if state.ProgressFill then
		state.ProgressFill.Size = UDim2.fromScale(fillRatio, 1)
		state.ProgressFill.BackgroundColor3 = fillColor
	end
end

local function bindVehicleShowcasePad(inst: Instance)
	if not inst or not inst.Parent or isShowcaseDisplayHierarchy(inst) then
		return
	end

	local rootContainer: Instance = inst
	local walk = inst.Parent
	while walk and walk ~= Workspace do
		if walk:IsA("Model") and (
			CollectionService:HasTag(walk, "VehicleShowcasePad")
			or walk:GetAttribute("ShowcaseVehicleId") ~= nil
			or walk:GetAttribute("IsVehicleShowcasePad") == true
		) then
			rootContainer = walk
			break
		end
		walk = walk.Parent
	end

	if boundShowcaseRoots[rootContainer] or boundShowcaseRoots[inst] then
		return
	end
	boundShowcaseRoots[rootContainer] = true
	boundShowcaseRoots[inst] = true

	local rawVehId = inst:GetAttribute("ShowcaseVehicleId")
		or inst:GetAttribute("VehicleId")
		or inst:GetAttribute("Archetype")
		or rootContainer:GetAttribute("ShowcaseVehicleId")
		or rootContainer:GetAttribute("VehicleId")
	if rawVehId == nil and rootContainer:IsA("Model") then
		for _, d in ipairs(rootContainer:GetDescendants()) do
			local dv = d:GetAttribute("ShowcaseVehicleId") or d:GetAttribute("VehicleId")
			if dv ~= nil then
				rawVehId = dv
				break
			end
		end
	end

	local basePart: BasePart? = nil
	if rootContainer:IsA("Model") then
		basePart = rootContainer.PrimaryPart
			or (rootContainer:FindFirstChild("TurntableBase", true) :: BasePart?)
			or (rootContainer:FindFirstChild("PedestalBase", true) :: BasePart?)
			or (rootContainer:FindFirstChild("ShowcasePad", true) :: BasePart?)
			or (if inst:IsA("BasePart") then inst else nil)
			or rootContainer:FindFirstChildWhichIsA("BasePart", true)
	elseif inst:IsA("BasePart") then
		basePart = inst
	end
	if not basePart then
		return
	end

	local vehId = normalizeVehicleId(rawVehId) or "Sedan"

	boundShowcaseRoots[rootContainer] = true
	boundShowcaseRoots[basePart] = true
	syncCatalogFromGameConfig()
	local spec = VEHICLE_CATALOG[vehId] or VEHICLE_CATALOG.Sedan
	local tierColor = getSmashTierColor(spec.BaseSmashTier)

	local hostParent: Instance = if rootContainer:IsA("Model") then rootContainer else (basePart.Parent or Workspace)
	local topY, bottomY = computeWorldPartTopY(basePart)
	local baseHorizSpan = math.max(11.5, math.min(24.0, math.max(basePart.Size.Y, basePart.Size.Z, basePart.Size.X)))

	-- 1. Find or mount gleaming anchored 3D Showcase Display Clone
	local displayCar: Model? = nil
	if rootContainer:IsA("Model") then
		for _, child in ipairs(rootContainer:GetChildren()) do
			if child:IsA("Model") and (
				child:GetAttribute("IsShowcaseDisplay") == true
				or CollectionService:HasTag(child, "ShowcaseDisplayCar")
				or child:FindFirstChild("Chassis") ~= nil
				or string.find(string.lower(child.Name), "display") ~= nil
				or string.find(string.lower(child.Name), "showcasecar") ~= nil
			) then
				displayCar = child
				break
			end
		end
	end

	if not displayCar and VehicleCatalog and type(VehicleCatalog.BuildVehicle) == "function" then
		local clearance = 2.1
		if type(VehicleCatalog.GetRideClearance) == "function" then
			local okC, cVal = pcall(VehicleCatalog.GetRideClearance, vehId, 1.0)
			if okC and type(cVal) == "number" then
				clearance = cVal
			end
		end
		local paintIdx = SHOWCASE_DEFAULT_PAINTS[vehId] or 5
		local paintCol = (PAINT_PALETTE[paintIdx] or PAINT_PALETTE[1]).Color
		local poseYawDeg = (spec.Order * 37) % 360
		local mountCF = CFrame.new(basePart.Position.X, topY + clearance + 0.08, basePart.Position.Z)
			* CFrame.Angles(0, math.rad(poseYawDeg), 0)

		local buildOpts = {
			PaintIndex = paintIdx,
			PrimaryColor = paintCol,
			Finish = "Gloss",
			RimIndex = if spec.BaseSmashTier >= 5 then 6 else 5,
			UnderglowIndex = 1,
			EngineLevel = 2,
			PlowLevel = if spec.BaseSmashTier >= 4 then 3 else 2,
			IsTraffic = false,
			IsShowcaseDisplay = true,
			CFrame = mountCF,
		}
		local okB, built = pcall(VehicleCatalog.BuildVehicle, vehId, buildOpts)
		if not okB or not built then
			local fbId = SHOWCASE_BUILD_FALLBACKS[vehId] or "Sedan"
			okB, built = pcall(VehicleCatalog.BuildVehicle, fbId, buildOpts)
		end
		if okB and built then
			displayCar = built :: Model
			displayCar.Name = "ShowcaseDisplay_" .. vehId
			displayCar.Parent = hostParent
		end
	end

	if displayCar then
		displayCar:SetAttribute("IsShowcaseDisplay", true)
		CollectionService:RemoveTag(displayCar, "Vehicle")
		CollectionService:RemoveTag(displayCar, "TrafficVehicle")
		CollectionService:AddTag(displayCar, "ShowcaseDisplayCar")
		if displayCar:GetAttribute("ShowcaseSanitized") ~= true then
			for _, d in ipairs(displayCar:GetDescendants()) do
				if d:IsA("VehicleSeat") or d:IsA("Seat") then
					(d :: any).Disabled = true
					d.Anchored = true
					d.CanCollide = false
					d.CanTouch = false
					d.CanQuery = false
				elseif d:IsA("BasePart") then
					d.Anchored = true
					d.CanCollide = false
					d.CanTouch = false
					d.CanQuery = false
					d.CastShadow = false
				elseif d:IsA("ParticleEmitter") or d:IsA("Trail") then
					d.Enabled = false
				elseif d:IsA("ProximityPrompt") or d:IsA("BaseScript") or d:IsA("Sound") or d:IsA("JointInstance") or d:IsA("WeldConstraint") then
					d:Destroy()
				end
			end
			displayCar:SetAttribute("ShowcaseSanitized", true)
		end
	end

	-- 1b. Sleek flush 3D Showroom Turntable Plinth & 4 angled perimeter uplight pods (non-colliding, zero drive-thru snags!)
	if not hostParent:FindFirstChild("ShowcaseTurntablePlinth") then
		local plinthFolder = Instance.new("Model")
		plinthFolder.Name = "ShowcaseTurntablePlinth"
		local deckDiam = math.max(13.8, baseHorizSpan + 1.6)
		local deckCenter = Vector3.new(basePart.Position.X, topY + 0.03, basePart.Position.Z)

		local deck = Instance.new("Part")
		deck.Name = "ShowcaseTurntableDeck"
		deck.Shape = Enum.PartType.Cylinder
		deck.Size = Vector3.new(0.08, deckDiam, deckDiam)
		deck.CFrame = CFrame.new(deckCenter) * CFrame.Angles(0, 0, math.rad(90))
		deck.Color = Color3.fromRGB(24, 30, 40)
		deck.Material = Enum.Material.Metal
		deck.Reflectance = 0.22
		deck.Anchored = true
		deck.CanCollide = false
		deck.CanTouch = false
		deck.CanQuery = false
		deck.CastShadow = false
		deck.Parent = plinthFolder

		local centerDisc = Instance.new("Part")
		centerDisc.Name = "ShowcaseTurntableCenterDisc"
		centerDisc.Shape = Enum.PartType.Cylinder
		centerDisc.Size = Vector3.new(0.10, deckDiam * 0.78, deckDiam * 0.78)
		centerDisc.CFrame = CFrame.new(deckCenter + Vector3.new(0, 0.015, 0)) * CFrame.Angles(0, 0, math.rad(90))
		centerDisc.Color = Color3.fromRGB(40, 48, 62)
		centerDisc.Material = Enum.Material.DiamondPlate
		centerDisc.Reflectance = 0.14
		centerDisc.Anchored = true
		centerDisc.CanCollide = false
		centerDisc.CanTouch = false
		centerDisc.CanQuery = false
		centerDisc.CastShadow = false
		centerDisc.Parent = plinthFolder

		local spotRadius = deckDiam * 0.46
		for spotIdx = 1, 4 do
			local yaw = (spotIdx - 1) * (math.pi * 0.5) + math.pi * 0.25
			local podCF = CFrame.new(deckCenter)
				* CFrame.Angles(0, yaw, 0)
				* CFrame.new(0, 0.12, -spotRadius)
				* CFrame.Angles(math.rad(28), 0, 0)

			local pod = Instance.new("Part")
			pod.Name = "ShowcaseSpotProjector_" .. tostring(spotIdx)
			pod.Size = Vector3.new(0.42, 0.22, 0.48)
			pod.CFrame = podCF
			pod.Color = Color3.fromRGB(30, 36, 48)
			pod.Material = Enum.Material.Metal
			pod.Reflectance = 0.24
			pod.Anchored = true
			pod.CanCollide = false
			pod.CanTouch = false
			pod.CanQuery = false
			pod.CastShadow = false
			pod.Parent = plinthFolder

			local lens = Instance.new("Part")
			lens.Name = "ShowcaseSpotLens_" .. tostring(spotIdx)
			lens.Size = Vector3.new(0.32, 0.06, 0.30)
			lens.CFrame = podCF * CFrame.new(0, 0.10, -0.02)
			lens.Color = tierColor
			lens.Material = Enum.Material.Neon
			lens.Transparency = 0.15
			lens.Anchored = true
			lens.CanCollide = false
			lens.CanTouch = false
			lens.CanQuery = false
			lens.CastShadow = false
			lens.Parent = plinthFolder
		end

		plinthFolder.Parent = hostParent
	end

	-- 2. Collect existing neon rings on pedestal (strictly excluding displayCar parts like "SteeringWheel" / "SpringCoil" / "Fairing"!) + ensure crisp outer 3D Price/Tier Color Ring
	local rings: { BasePart } = {}
	if rootContainer:IsA("Model") then
		for _, d in ipairs(rootContainer:GetDescendants()) do
			if d:IsA("BasePart")
				and d ~= basePart
				and not (displayCar and (d == displayCar or d:IsDescendantOf(displayCar)))
			then
				local ln = string.lower(d.Name)
				if (string.find(ln, "ring") ~= nil or string.find(ln, "halo") ~= nil)
					and string.find(ln, "mask") == nil
				then
					d.CanCollide = false
					d.Material = Enum.Material.Neon
					table.insert(rings, d)
				end
			end
		end
	end

	local ringDiam = math.max(15.5, baseHorizSpan + 3.2)
	local baseRingSize = Vector3.new(0.18, ringDiam, ringDiam)
	if #rings == 0 then
		local statusRing = Instance.new("Part")
		statusRing.Name = "ShowcaseStatusRing"
		statusRing.Shape = Enum.PartType.Cylinder
		statusRing.Size = baseRingSize
		statusRing.CFrame = CFrame.new(basePart.Position.X, bottomY + 0.10, basePart.Position.Z) * CFrame.Angles(0, 0, math.rad(90))
		statusRing.Color = tierColor
		statusRing.Material = Enum.Material.Neon
		statusRing.Transparency = 0.12
		statusRing.Anchored = true
		statusRing.CanCollide = false
		statusRing.CanTouch = false
		statusRing.CanQuery = false
		statusRing.CastShadow = false
		statusRing.Parent = hostParent
		table.insert(rings, statusRing)
	else
		baseRingSize = rings[1].Size
	end

	-- 3. Compact 3D-Stud Showroom Plaque (7.5 x 2.2 studs, single-line "T2 - $650" tier + price, zero multi-line prose!)
	local _ = getShowcaseShortName
	local nameLblRef: TextLabel? = nil
	local priceLbl: TextLabel? = nil
	local tierBadgeFrame: Frame? = nil
	local tierBadgeLbl: TextLabel? = nil
	local progressFill: Frame? = nil

	local existingBb = if rootContainer:IsA("Model") then rootContainer:FindFirstChildWhichIsA("BillboardGui", true) else basePart:FindFirstChildOfClass("BillboardGui")
	if existingBb then
		existingBb.Enabled = false
	end

	local bb = Instance.new("BillboardGui")
	bb.Name = "ShowcaseKidBadge"
	bb.Size = UDim2.fromScale(7.5, 2.2)
	bb.StudsOffset = Vector3.new(0, 5.2, 0)
	bb.MaxDistance = 75
	bb.LightInfluence = 0
	bb.AlwaysOnTop = false
	bb.Adornee = if displayCar and displayCar.PrimaryPart then displayCar.PrimaryPart else basePart

	local card = Instance.new("Frame")
	card.Size = UDim2.fromScale(1, 1)
	card.Position = UDim2.fromScale(0, 0)
	card.BackgroundColor3 = Color3.fromRGB(15, 19, 25)
	card.BackgroundTransparency = 0.08
	card.BorderSizePixel = 0
	card.Parent = bb
	local cardCorner = Instance.new("UICorner")
	cardCorner.CornerRadius = UDim.new(0.22, 0)
	cardCorner.Parent = card
	local cardStroke = Instance.new("UIStroke")
	cardStroke.Color = tierColor
	cardStroke.Transparency = 0.35
	cardStroke.Thickness = 1.4
	cardStroke.Parent = card

	local pLbl = Instance.new("TextLabel")
	pLbl.Name = "VehiclePriceLabel"
	pLbl.Size = UDim2.fromScale(0.90, 0.66)
	pLbl.Position = UDim2.fromScale(0.05, 0.12)
	pLbl.BackgroundTransparency = 1
	pLbl.Font = Enum.Font.GothamBlack
	pLbl.Text = string.format("T%d - $%s", spec.BaseSmashTier, formatCommaInt(getVehiclePrice(vehId)))
	pLbl.TextScaled = true
	pLbl.TextWrapped = false
	pLbl.TextColor3 = Color3.fromRGB(242, 246, 252)
	pLbl.TextXAlignment = Enum.TextXAlignment.Center
	pLbl.Parent = card
	local priceSizeLimit = Instance.new("UITextSizeConstraint")
	priceSizeLimit.MinTextSize = 8
	priceSizeLimit.MaxTextSize = 28
	priceSizeLimit.Parent = pLbl

	local barTrack = Instance.new("Frame")
	barTrack.Size = UDim2.fromScale(0.84, 0.10)
	barTrack.Position = UDim2.fromScale(0.08, 0.83)
	barTrack.BackgroundColor3 = Color3.fromRGB(28, 35, 46)
	barTrack.BorderSizePixel = 0
	barTrack.ClipsDescendants = true
	barTrack.Parent = card
	local btCorner = Instance.new("UICorner")
	btCorner.CornerRadius = UDim.new(0.5, 0)
	btCorner.Parent = barTrack

	local barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(0.25, 1)
	barFill.Position = UDim2.fromScale(0, 0)
	barFill.BackgroundColor3 = tierColor
	barFill.BorderSizePixel = 0
	barFill.Parent = barTrack
	local bfCorner = Instance.new("UICorner")
	bfCorner.CornerRadius = UDim.new(0.5, 0)
	bfCorner.Parent = barFill

	priceLbl = pLbl
	tierBadgeFrame = nil
	tierBadgeLbl = nil
	progressFill = barFill
	bb.Parent = hostParent

	-- 4. Non-colliding flush drive-on touch zone around the showcase pad (zero snags!)
	basePart.CanTouch = true
	local sensor = Instance.new("Part")
	sensor.Name = "ShowcaseDriveSensor"
	sensor.Size = Vector3.new(ringDiam + 3.0, 7.5, ringDiam + 3.0)
	sensor.CFrame = CFrame.new(basePart.Position.X, bottomY + 3.2, basePart.Position.Z)
	sensor.Transparency = 1
	sensor.Anchored = true
	sensor.CanCollide = false
	sensor.CanTouch = true
	sensor.CanQuery = false
	sensor.CastShadow = false
	sensor.Parent = hostParent

	local padState: ShowcasePadState = {
		Root = rootContainer,
		BasePart = basePart,
		VehicleId = vehId,
		DisplayCar = displayCar,
		BaseCarPivot = if displayCar then displayCar:GetPivot() else nil,
		YawDeg = (spec.Order * 37) % 360,
		Rings = rings,
		BaseRingSize = baseRingSize,
		NameLabel = nameLblRef,
		PriceLabel = priceLbl,
		TierBadge = tierBadgeFrame,
		TierLabel = tierBadgeLbl,
		ProgressFill = progressFill,
		CoinBadge = nil,
	}
	table.insert(showcasePads, padState)

	local function onShowcasePadTouched(hit: BasePart)
		local player = resolvePlayerFromHit(hit)
		if not player then
			return
		end

		local now = os.clock()
		if showcaseTouchDebounces[player.UserId] and (now - showcaseTouchDebounces[player.UserId]) < 2.5 then
			return
		end
		showcaseTouchDebounces[player.UserId] = now

		syncCatalogFromGameConfig()
		local price = getVehiclePrice(padState.VehicleId)
		local unlocked = getUnlockedVehiclesMap(player)
		local curEq = normalizeVehicleId(player:GetAttribute("EquippedVehicle")) or "Compact"
		local cash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))

		if unlocked[padState.VehicleId] or price <= 0 then
			if curEq ~= padState.VehicleId then
				quickUnlockNextVehicle(player, padState.VehicleId, padState.BasePart.Position)
			end
		elseif cash >= price then
			quickUnlockNextVehicle(player, padState.VehicleId, padState.BasePart.Position)
		else
			pulseShowcaseInsufficientRing(padState, player, cash, price)
		end
		updateShowcasePadVisualForNearestPlayer(padState, 0.5)
	end

	sensor.Touched:Connect(onShowcasePadTouched)
	basePart.Touched:Connect(onShowcasePadTouched)

	rootContainer.Destroying:Connect(function()
		boundShowcaseRoots[rootContainer] = nil
		local idx = table.find(showcasePads, padState)
		if idx then
			table.remove(showcasePads, idx)
		end
	end)

	updateShowcasePadVisualForNearestPlayer(padState, 0.0)
end

local function makePadNonBlockingDriveThru(pad: BasePart)
	-- Guarantee vehicles NEVER physically catch, snag, or get wedged on an upgrade/pit-stop pad!
	pad.CanCollide = false
	pad.CanTouch = true
	for _, child in ipairs(pad:GetDescendants()) do
		if child:IsA("ProximityPrompt") then
			child.Enabled = false
		end
	end
	pad.DescendantAdded:Connect(function(child: Instance)
		if child:IsA("ProximityPrompt") then
			child.Enabled = false
		end
	end)
end

local function registerGaragePad(inst: Instance)
	if garagePadSet[inst] or not inst:IsA("BasePart") then
		return
	end
	makePadNonBlockingDriveThru(inst)
	garagePadSet[inst] = true
	table.insert(garagePads, inst)
	inst.Destroying:Connect(function()
		garagePadSet[inst] = nil
		local idx = table.find(garagePads, inst)
		if idx then
			table.remove(garagePads, idx)
		end
	end)
end

local function bindPitStopPad(pad: BasePart, spotName: string, isGarageBay: boolean)
	if isGarageBay then
		registerGaragePad(pad)
	else
		makePadNonBlockingDriveThru(pad)
	end
	if boundPads[pad] then
		return
	end
	boundPads[pad] = true
	local entry: SafeBayPadEntry = {
		Pad = pad,
		SpotName = spotName,
		IsGarageBay = isGarageBay,
	}
	table.insert(safeBayPads, entry)
	pad.Destroying:Connect(function()
		boundPads[pad] = nil
		local idx = table.find(safeBayPads, entry)
		if idx then
			table.remove(safeBayPads, idx)
		end
	end)

	pad.Touched:Connect(function(hit: BasePart)
		local player = resolvePlayerFromHit(hit)
		if not player then
			return
		end

		-- Always fire PlayerEnteredSafeBay EVEN IF the 4s repair debounce is active so Step 3 mission banking NEVER misses!
		firePlayerEnteredSafeBay(player, pad.Position)

		local now = os.clock()
		local shouldRunPitStop = not (garageBayDebounces[player.UserId] and now - garageBayDebounces[player.UserId] < 4.0)
		if shouldRunPitStop then
			garageBayDebounces[player.UserId] = now
			local respawnCF = pad.CFrame + Vector3.new(0, 4, 0)
			-- Drive-Thru Green Safe Bay repairs 100% & banks Heat Bounty BEFORE flipping OnGaragePad (preserving exact preBounty!)
			pitStopRepairAndBank(player, spotName, respawnCF, true)
		end

		if isGarageBay then
			player:SetAttribute("OnGaragePad", true)
			player:SetAttribute("NearSpeedShop", true)
		end
	end)
end

local function bindExistingWorldPads()
	for _, inst in ipairs(CollectionService:GetTagged("VehicleShowcasePad")) do
		bindVehicleShowcasePad(inst)
	end

	for _, tag in ipairs({ "GaragePad", "PitStop", "PitStopPad", "SpeedShop", "SpeedShopPad" }) do
		for _, inst in ipairs(CollectionService:GetTagged(tag)) do
			if not isPartOfShowcasePad(inst) then
				if inst:IsA("BasePart") then
					bindPitStopPad(inst, "GREEN SAFE BAY", true)
				elseif inst:IsA("Model") and inst.PrimaryPart then
					bindPitStopPad(inst.PrimaryPart, "GREEN SAFE BAY", true)
				end
			end
		end
	end
	for _, tag in ipairs({ "MechanicSpot", "MechanicPad", "GreenSafeBay" }) do
		for _, inst in ipairs(CollectionService:GetTagged(tag)) do
			if not isPartOfShowcasePad(inst) then
				if inst:IsA("BasePart") then
					bindPitStopPad(inst, "GREEN SAFE BAY", false)
				elseif inst:IsA("Model") and inst.PrimaryPart then
					bindPitStopPad(inst.PrimaryPart, "GREEN SAFE BAY", false)
				end
			end
		end
	end
end

task.spawn(bindExistingWorldPads)

CollectionService:GetInstanceAddedSignal("VehicleShowcasePad"):Connect(function(inst: Instance)
	bindVehicleShowcasePad(inst)
end)

for _, tag in ipairs({ "GaragePad", "PitStop", "PitStopPad", "SpeedShop", "SpeedShopPad" }) do
	CollectionService:GetInstanceAddedSignal(tag):Connect(function(inst: Instance)
		if inst:IsA("BasePart") then
			bindPitStopPad(inst, "GREEN SAFE BAY", true)
		elseif inst:IsA("Model") and inst.PrimaryPart then
			bindPitStopPad(inst.PrimaryPart, "GREEN SAFE BAY", true)
		end
	end)
end
for _, tag in ipairs({ "MechanicSpot", "MechanicPad", "GreenSafeBay" }) do
	CollectionService:GetInstanceAddedSignal(tag):Connect(function(inst: Instance)
		if inst:IsA("BasePart") then
			bindPitStopPad(inst, "GREEN SAFE BAY", false)
		elseif inst:IsA("Model") and inst.PrimaryPart then
			bindPitStopPad(inst.PrimaryPart, "GREEN SAFE BAY", false)
		end
	end)
end

CollectionService:GetInstanceAddedSignal("Vehicle"):Connect(function(inst: Instance)
	if inst:IsA("Model") and not isShowcaseDisplayHierarchy(inst) then
		local ownerId = tonumber(inst:GetAttribute("OwnerUserId"))
		if ownerId and ownerId > 0 then
			task.spawn(function()
				if not inst.Parent then
					return
				end
				local owner = Players:GetPlayerByUserId(ownerId)
				if owner then
					applyLiveCustomizationToVehicle(owner, inst)
				end
			end)
		end
	end
end)

--------------------------------------------------------------------------------
-- 14. Player Lifecycle Integration (Strictly Hydrates All 24 Cars, 16x30 Upgrades,
--     24 Weapons, 10 Armor Vests, 6 Gadgets & Customizations Without Pre-Load Clobber!)
--------------------------------------------------------------------------------
local initializedGarageHooks: { [number]: boolean } = {}

local function fetchSavedProfileForPlayer(player: Player): any?
	local ok, prof = pcall(function()
		return GetPlayerDataFunction:Invoke(player)
	end)
	if ok and type(prof) == "table" then
		return prof
	end
	return nil
end

local function hydratePlayerGarageFromSavedData(player: Player, profileHint: any?)
	if not player or not player.Parent then
		return
	end
	local prof = if type(profileHint) == "table" then profileHint else fetchSavedProfileForPlayer(player)

	-- 1. Restore ALL 16 Upgrade Tracks (Lv. 1..30) onto Player Attributes
	for _, track in ipairs(CANONICAL_UPGRADE_ORDER) do
		local savedLvl: number? = nil
		if type(prof) == "table" and type(prof.Upgrades) == "table" then
			local rawVal = prof.Upgrades[track]
			if track == "BountyMagnet" and rawVal == nil then
				rawVal = prof.Upgrades.CashMagnet or prof.Upgrades.Magnet
			end
			if tonumber(rawVal) ~= nil then
				savedLvl = math.clamp(math.floor(tonumber(rawVal) :: number), 1, MAX_UPGRADE_LEVEL)
			end
		end
		local finalLvl = savedLvl or getTrackLevel(player, track)
		player:SetAttribute("Upgrade_" .. track, finalLvl)
		player:SetAttribute(track .. "Level", finalLvl)
		if track == "BountyMagnet" then
			player:SetAttribute("Upgrade_Magnet", finalLvl)
			player:SetAttribute("Upgrade_CashMagnet", finalLvl)
			player:SetAttribute("MagnetLevel", finalLvl)
			player:SetAttribute("CashMagnetLevel", finalLvl)
		end
	end

	-- 2. Restore All 24 Vehicles + EquippedVehicle + Per-Vehicle & Active Customizations
	local unlockedVehicles = getUnlockedVehiclesMap(player)
	if type(prof) == "table" then
		for _, vMap in ipairs({ prof.UnlockedVehicles, prof.OwnedVehicles }) do
			if type(vMap) == "table" then
				for k, v in pairs(vMap) do
					local cand = if type(k) == "string" and v == true
						then k
						elseif type(k) == "number" and type(v) == "string" then v
						else nil
					if cand then
						local norm = normalizeVehicleId(cand)
						if norm then
							unlockedVehicles[norm] = true
						end
					end
				end
			end
		end
	end
	setUnlockedVehiclesMap(player, unlockedVehicles)

	local rawEqVeh = if type(prof) == "table" and type(prof.EquippedVehicle) == "string" and prof.EquippedVehicle ~= ""
		then prof.EquippedVehicle
		else (player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle"))
	local normVeh = normalizeVehicleId(rawEqVeh) or "Compact"
	if not unlockedVehicles[normVeh] then
		normVeh = "Compact"
	end
	player:SetAttribute("EquippedVehicle", normVeh)
	player:SetAttribute("SelectedVehicle", normVeh)

	if type(prof) == "table" and type(prof.VehicleCustomizations) == "table" then
		local perVehMap = getOrInitPlayerVehicleCustomizations(player)
		for rawVid, entry in pairs(prof.VehicleCustomizations) do
			if type(rawVid) == "string" and type(entry) == "table" then
				local vid = normalizeVehicleId(rawVid)
				if vid then
					perVehMap[vid] = {
						Paint = math.clamp(math.floor(tonumber(entry.Paint or entry.PaintIndex) or 1), 1, MAX_PAINT_INDEX),
						Finish = if type(entry.Finish) == "string" and FINISH_PALETTE[entry.Finish] then entry.Finish else "Metallic",
						Rims = math.clamp(math.floor(tonumber(entry.Rims or entry.RimIndex) or 1), 1, MAX_RIM_INDEX),
						Underglow = math.clamp(math.floor(tonumber(entry.Underglow or entry.UnderglowIndex) or 0), 0, MAX_UNDERGLOW_INDEX),
					}
				end
			end
		end
	end

	local unlockedPaints = getUnlockedPaints(player)
	if type(prof) == "table" and type(prof.UnlockedPaints) == "table" then
		for k, v in pairs(prof.UnlockedPaints) do
			local idx = if type(v) == "boolean" and v == true
				then tonumber(k)
				elseif type(k) == "number" and type(v) == "number" then v
				else nil
			if idx and idx >= 1 and idx <= MAX_PAINT_INDEX then
				unlockedPaints[tostring(math.floor(idx))] = true
			end
		end
	end
	player:SetAttribute("UnlockedPaint_1", true)
	player:SetAttribute("UnlockedPaint_2", true)
	player:SetAttribute("UnlockedPaint_3", true)
	setSyncedUnlockAttribute(player, "UnlockedPaints", unlockedPaints)

	local paintIdx = if type(prof) == "table" and tonumber(prof.VehiclePaintIndex or prof.SelectedPaint)
		then math.clamp(math.floor(tonumber(prof.VehiclePaintIndex or prof.SelectedPaint) :: number), 1, MAX_PAINT_INDEX)
		else getPlayerPaintIndex(player)
	if not unlockedPaints[tostring(paintIdx)] then
		paintIdx = 1
	end
	player:SetAttribute("VehiclePaintIndex", paintIdx)
	player:SetAttribute("SelectedPaint", paintIdx)

	local unlockedFinishes = getUnlockedFinishes(player)
	if type(prof) == "table" and type(prof.UnlockedFinishes) == "table" then
		for k, v in pairs(prof.UnlockedFinishes) do
			local fid = if type(k) == "string" and v == true
				then k
				elseif type(k) == "number" and type(v) == "string" then v
				else nil
			if fid and FINISH_PALETTE[fid] then
				unlockedFinishes[fid] = true
			end
		end
	end
	for _, fid in ipairs(FINISH_ORDER) do
		if unlockedFinishes[fid] then
			player:SetAttribute("UnlockedFinish_" .. fid, true)
		end
	end
	setSyncedUnlockAttribute(player, "UnlockedFinishes", unlockedFinishes)

	local finishId = if type(prof) == "table" and type(prof.VehicleFinish) == "string" and FINISH_PALETTE[prof.VehicleFinish]
		then prof.VehicleFinish
		else getPlayerFinishId(player)
	if not unlockedFinishes[finishId] then
		finishId = "Metallic"
	end
	player:SetAttribute("VehicleFinish", finishId)

	local unlockedRims = getUnlockedRims(player)
	if type(prof) == "table" and type(prof.UnlockedRims) == "table" then
		for k, v in pairs(prof.UnlockedRims) do
			local idx = if type(v) == "boolean" and v == true
				then tonumber(k)
				elseif type(k) == "number" and type(v) == "number" then v
				else nil
			if idx and idx >= 1 and idx <= MAX_RIM_INDEX then
				unlockedRims[tostring(math.floor(idx))] = true
			end
		end
	end
	setSyncedUnlockAttribute(player, "UnlockedRims", unlockedRims)
	local rimIdx = if type(prof) == "table" and tonumber(prof.VehicleRimIndex)
		then math.clamp(math.floor(tonumber(prof.VehicleRimIndex) :: number), 1, MAX_RIM_INDEX)
		else getPlayerRimIndex(player)
	if not unlockedRims[tostring(rimIdx)] then
		rimIdx = 1
	end
	player:SetAttribute("VehicleRimIndex", rimIdx)

	local unlockedGlows = getUnlockedUnderglows(player)
	if type(prof) == "table" and type(prof.UnlockedUnderglows) == "table" then
		for k, v in pairs(prof.UnlockedUnderglows) do
			local idx = if type(v) == "boolean" and v == true
				then tonumber(k)
				elseif type(k) == "number" and type(v) == "number" then v
				else nil
			if idx and idx >= 0 and idx <= MAX_UNDERGLOW_INDEX then
				unlockedGlows[tostring(math.floor(idx))] = true
			end
		end
	end
	setSyncedUnlockAttribute(player, "UnlockedUnderglows", unlockedGlows)
	local glowIdx = if type(prof) == "table" and tonumber(prof.VehicleUnderglowIndex)
		then math.clamp(math.floor(tonumber(prof.VehicleUnderglowIndex) :: number), 0, MAX_UNDERGLOW_INDEX)
		else getPlayerUnderglowIndex(player)
	if not unlockedGlows[tostring(glowIdx)] then
		glowIdx = 0
	end
	player:SetAttribute("VehicleUnderglowIndex", glowIdx)

	-- 3. Restore All 6 Gadgets (Active & Passive)
	local unlockedGadgets = getUnlockedGadgets(player)
	if type(prof) == "table" then
		for _, gMap in ipairs({ prof.UnlockedGadgets, prof.OwnedGadgets }) do
			if type(gMap) == "table" then
				for k, v in pairs(gMap) do
					local cand = if type(k) == "string" and v == true
						then k
						elseif type(k) == "number" and type(v) == "string" then v
						else nil
					if cand then
						local resolved = resolveGadgetId(cand)
						if resolved then
							unlockedGadgets[resolved] = true
						end
					end
				end
			end
		end
	end
	setSyncedUnlockAttribute(player, "UnlockedGadgets", unlockedGadgets)

	if type(prof) == "table" then
		if type(prof.EquippedActiveGadget) == "string" then
			local gAct = resolveGadgetId(prof.EquippedActiveGadget)
			player:SetAttribute("EquippedActiveGadget", if gAct and unlockedGadgets[gAct] then gAct else "")
		end
		if type(prof.EquippedPassiveGadget) == "string" then
			local gPas = resolveGadgetId(prof.EquippedPassiveGadget)
			player:SetAttribute("EquippedPassiveGadget", if gPas and unlockedGadgets[gPas] then gPas else "")
		end
	end

	-- 4. Restore All 24 Weapons & All 10 Armor Vests
	local ownedWeapons = getPlayerOwnedWeaponsMap(player)
	if type(prof) == "table" and type(prof.OwnedWeapons) == "table" then
		for k, v in pairs(prof.OwnedWeapons) do
			local cand = if type(k) == "string" and v == true
				then k
				elseif type(k) == "number" and type(v) == "string" then v
				else nil
			if cand then
				local wid = resolveWeaponId(cand)
				if wid then
					ownedWeapons[wid] = true
				end
			end
		end
	end
	local rawEqWep = if type(prof) == "table" and type(prof.EquippedWeapon) == "string" and prof.EquippedWeapon ~= ""
		then prof.EquippedWeapon
		else player:GetAttribute("EquippedWeapon")
	local resolvedEqWep = resolveWeaponId(rawEqWep) or "StarterBlaster"
	if not ownedWeapons[resolvedEqWep] then
		resolvedEqWep = "StarterBlaster"
	end
	syncPlayerWeaponAttributes(player, ownedWeapons, resolvedEqWep)

	local ownedVests = getPlayerOwnedArmorVestsMap(player)
	if type(prof) == "table" and type(prof.OwnedArmorVests) == "table" then
		for k, v in pairs(prof.OwnedArmorVests) do
			local cand = if type(k) == "string" and v == true
				then k
				elseif type(k) == "number" and type(v) == "string" then v
				else nil
			if cand then
				local vid = resolveArmorVestId(cand)
				if vid then
					ownedVests[vid] = true
				end
			end
		end
	end
	local rawEqVest = if type(prof) == "table" and type(prof.EquippedArmorVest) == "string" and prof.EquippedArmorVest ~= ""
		then prof.EquippedArmorVest
		else player:GetAttribute("EquippedArmorVest")
	local resolvedEqVest = resolveArmorVestId(rawEqVest) or "StarterTacShirt"
	if not ownedVests[resolvedEqVest] then
		resolvedEqVest = "StarterTacShirt"
	end
	syncPlayerArmorVestState(player, ownedVests, resolvedEqVest)

	-- 5. Recompute All Stats Immediately & Attach Saved Weapon, Vest & Vehicle Visuals
	recomputeAndApplyStats(player, true)
	refreshPlayerWeaponVisuals(player)

	local veh = findPlayerVehicleModel(player)
	if veh then
		applyLiveCustomizationToVehicle(player, veh)
		attachOrUpdateVehicleRoofTurret(player, veh)
	end

	if player:GetAttribute("DataLoaded") == true then
		UpdatePlayerDataEvent:Fire(player, {
			UnlockedPaints = { [1] = true, [2] = true, [3] = true },
			UnlockedFinishes = if unlockedFinishes.Gloss then unlockedFinishes else nil,
		})
	end
end

local function applyCharacterSpawnGearAndStats(player: Player, char: Model)
	if not player.Parent or not char.Parent then
		return
	end
	recomputeAndApplyStats(player, true)
	attachHandheldWeaponToCharacter(player, char)
	attachArmorVestToCharacter(player, char)

	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum and char:GetAttribute("GarageSeatHookBound") ~= true then
		char:SetAttribute("GarageSeatHookBound", true)
		hum.Seated:Connect(function(isSeated: boolean, seatPart: BasePart?)
			if not player.Parent then
				return
			end
			attachArmorVestToCharacter(player, char)
			if isSeated and seatPart then
				local seatVeh = seatPart:FindFirstAncestorOfClass("Model")
				if seatVeh then
					attachOrUpdateVehicleRoofTurret(player, seatVeh)
				end
			elseif not isSeated then
				local moveMult = tonumber(player:GetAttribute("OnFootMoveSpeedMultiplier")) or 1.0
				local avatarSprintMult = math.max(1.0, tonumber(player:GetAttribute("AvatarPerkSprintMult")) or 1.0)
				if hum.Health > 0 then
					hum.WalkSpeed = math.clamp(16.0 * moveMult * avatarSprintMult, 16.0, 30.0)
				end
			end
		end)
	end
end

local function initPlayerGarage(player: Player)
	if initializedGarageHooks[player.UserId] then
		return
	end
	initializedGarageHooks[player.UserId] = true

	if player:GetAttribute("OnGaragePad") == nil then
		player:SetAttribute("OnGaragePad", false)
	end

	-- Only seed non-destructive nil defaults while DataLoaded is still pending so saved data is NEVER clobbered!
	if player:GetAttribute("DataLoaded") ~= true then
		for _, track in ipairs(CANONICAL_UPGRADE_ORDER) do
			if player:GetAttribute("Upgrade_" .. track) == nil then
				player:SetAttribute("Upgrade_" .. track, 1)
			end
			if player:GetAttribute(track .. "Level") == nil then
				player:SetAttribute(track .. "Level", 1)
			end
		end
		if player:GetAttribute("EquippedVehicle") == nil then
			player:SetAttribute("EquippedVehicle", "Compact")
		end
		if player:GetAttribute("SelectedVehicle") == nil then
			player:SetAttribute("SelectedVehicle", "Compact")
		end
		if player:GetAttribute("VehiclePaintIndex") == nil then
			player:SetAttribute("VehiclePaintIndex", 1)
		end
		if player:GetAttribute("SelectedPaint") == nil then
			player:SetAttribute("SelectedPaint", 1)
		end
		if player:GetAttribute("VehicleFinish") == nil then
			player:SetAttribute("VehicleFinish", "Metallic")
		end
		if player:GetAttribute("VehicleRimIndex") == nil then
			player:SetAttribute("VehicleRimIndex", 1)
		end
		if player:GetAttribute("VehicleUnderglowIndex") == nil then
			player:SetAttribute("VehicleUnderglowIndex", 0)
		end
		if player:GetAttribute("EquippedActiveGadget") == nil then
			player:SetAttribute("EquippedActiveGadget", "")
		end
		if player:GetAttribute("EquippedPassiveGadget") == nil then
			player:SetAttribute("EquippedPassiveGadget", "")
		end
		if player:GetAttribute("EquippedWeapon") == nil then
			player:SetAttribute("EquippedWeapon", "StarterBlaster")
		end
		if player:GetAttribute("WeaponLevel") == nil then
			player:SetAttribute("WeaponLevel", 1)
		end
		if player:GetAttribute("OwnedWeaponsCSV") == nil then
			player:SetAttribute("OwnedWeaponsCSV", "StarterBlaster")
		end
		if player:GetAttribute("EquippedArmorVest") == nil then
			player:SetAttribute("EquippedArmorVest", "StarterTacShirt")
		end
		if player:GetAttribute("OwnedArmorVestsCSV") == nil then
			player:SetAttribute("OwnedArmorVestsCSV", "StarterTacShirt")
		end
		if player:GetAttribute("AlienCores") == nil then
			player:SetAttribute("AlienCores", 0)
		end
	end

	local function connectCharacterWeaponHooks(char: Model)
		task.spawn(function()
			applyCharacterSpawnGearAndStats(player, char)
			task.wait(0.25)
			if player.Parent and char.Parent then
				applyCharacterSpawnGearAndStats(player, char)
			end
		end)
	end

	if player.Character then
		connectCharacterWeaponHooks(player.Character)
	end

	player:GetAttributeChangedSignal("EquippedWeapon"):Connect(function()
		if player.Parent then
			refreshPlayerWeaponVisuals(player)
		end
	end)

	player:GetAttributeChangedSignal("EquippedArmorVest"):Connect(function()
		if player.Parent then
			recomputeAndApplyStats(player, false)
			attachArmorVestToCharacter(player, player.Character)
		end
	end)

	player:GetAttributeChangedSignal("AvatarPerkSprintMult"):Connect(function()
		if player.Parent and player.Character then
			recomputeAndApplyStats(player, false)
		end
	end)

	player:GetAttributeChangedSignal("VIPOmegaDisruptor"):Connect(function()
		if player.Parent and playerHasVipOmegaPass(player) then
			refreshPlayerWeaponVisuals(player)
		end
	end)

	player.CharacterAdded:Connect(function(newChar: Model)
		connectCharacterWeaponHooks(newChar)
		task.wait(0.35)
		if player.Parent then
			recomputeAndApplyStats(player, true)
			refreshPlayerWeaponVisuals(player)
			local veh = findPlayerVehicleModel(player)
			if veh then
				applyLiveCustomizationToVehicle(player, veh)
				attachOrUpdateVehicleRoofTurret(player, veh)
			end
		end
	end)

	if player:GetAttribute("DataLoaded") == true then
		hydratePlayerGarageFromSavedData(player, nil)
	else
		local loadConn: RBXScriptConnection? = nil
		loadConn = player:GetAttributeChangedSignal("DataLoaded"):Connect(function()
			if player:GetAttribute("DataLoaded") == true then
				if loadConn then
					loadConn:Disconnect()
					loadConn = nil
				end
				hydratePlayerGarageFromSavedData(player, nil)
			end
		end)
	end
end

local function onGaragePlayerDataLoaded(player: Player, profileSnapshot: any?)
	if typeof(player) == "Instance" and player:IsA("Player") then
		initPlayerGarage(player)
		hydratePlayerGarageFromSavedData(player, profileSnapshot)
	end
end

PlayerDataLoadedEvent.Event:Connect(onGaragePlayerDataLoaded)
FolderPlayerDataLoadedEvent.Event:Connect(onGaragePlayerDataLoaded)

for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(initPlayerGarage, player)
end
Players.PlayerAdded:Connect(initPlayerGarage)

Players.PlayerRemoving:Connect(function(player: Player)
	initializedGarageHooks[player.UserId] = nil
	repairCooldowns[player.UserId] = nil
	garageBayDebounces[player.UserId] = nil
	showcaseTouchDebounces[player.UserId] = nil
	lastWeaponFireAt[player.UserId] = nil
	playerArmorProfiles[player.UserId] = nil
	playerVehicleCustomizations[player.UserId] = nil
end)

-- Dynamic Price/Tier Ring Color & Pit-Stop Proximity Loop (zero 60-Hz server :PivotTo spam on 140-part models!)
local padAccum = 0
local showcaseRingAccum = 0
RunService.Heartbeat:Connect(function(dt: number)
	if #showcasePads > 0 then
		showcaseRingAccum += dt
		if showcaseRingAccum >= 0.35 then
			showcaseRingAccum = 0
			local pulseAlpha = 0.5 + 0.5 * math.sin(os.clock() * 4.5)
			for _, sp in ipairs(showcasePads) do
				updateShowcasePadVisualForNearestPlayer(sp, pulseAlpha)
			end
		end
	end

	padAccum += dt
	if padAccum < 0.5 then
		return
	end
	padAccum = 0

	-- Keep 3D Roof Energy Turret mounted on every player's active vehicle
	for _, player in ipairs(Players:GetPlayers()) do
		local activeVeh = findPlayerVehicleModel(player)
		if activeVeh then
			attachOrUpdateVehicleRoofTurret(player, activeVeh)
		end
	end

	if #garagePads == 0 and #safeBayPads == 0 then
		return
	end
	local now = os.clock()
	for _, player in ipairs(Players:GetPlayers()) do
		local veh = findPlayerVehicleModel(player)
		local pos: Vector3? = if veh and veh.PrimaryPart then veh.PrimaryPart.Position else nil
		if not pos and player.Character then
			local hrp = player.Character:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				pos = hrp.Position
			end
		end

		local onPad = false
		if pos then
			for _, pad in ipairs(garagePads) do
				local d = pos - pad.Position
				if (d.X * d.X + d.Z * d.Z) <= (GARAGE_PAD_RADIUS * GARAGE_PAD_RADIUS) then
					onPad = true
					break
				end
			end
			for _, entry in ipairs(safeBayPads) do
				if entry.Pad.Parent then
					local pPos = entry.Pad.Position
					local dx = pos.X - pPos.X
					local dz = pos.Z - pPos.Z
					if (dx * dx + dz * dz) <= (SAFE_BAY_DRIVE_THRU_RADIUS * SAFE_BAY_DRIVE_THRU_RADIUS) and math.abs(pos.Y - pPos.Y) <= 12.0 then
						firePlayerEnteredSafeBay(player, pPos)
						local shouldRunPitStop = not (garageBayDebounces[player.UserId] and now - garageBayDebounces[player.UserId] < 4.0)
						if shouldRunPitStop then
							garageBayDebounces[player.UserId] = now
							pitStopRepairAndBank(player, entry.SpotName, entry.Pad.CFrame + Vector3.new(0, 4, 0), true)
						end
						break
					end
				end
			end
		end
		if player:GetAttribute("OnGaragePad") ~= onPad then
			player:SetAttribute("OnGaragePad", onPad)
		end
		if player:GetAttribute("NearSpeedShop") ~= onPad then
			player:SetAttribute("NearSpeedShop", onPad)
		end
	end
end)

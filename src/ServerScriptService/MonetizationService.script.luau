--!strict
--[[
	MonetizationService.script.luau
	World of Destruction (Ironhaven Edition v1.0)

	Secure Roblox MarketplaceService Integration for GamePasses & Developer Products:
	  - GamePasses (Permanent Perks):
	    1. VIP2xCash            -- 2x Cash & XP permanently
	    2. UnlimitedNitro       -- Infinite Nitro boost + blue plasma flames
	    3. GoldenBulldozerPass  -- Unlocks canonical "Bulldozer" + "Sovereign 24K Gold" paint (16)
	    4. HeatShieldScanner    -- Defender Forcefield Shield +50% (+50 Max Shield & refill)
	    5. MegaMagnetPass       -- 2x Combo Timer window & +50% Bounty/Cash Magnet
	    6. VIPOmegaDisruptor    -- Unlocks Lv.10 OmegaDisruptor super-weapon + +25 Alien Cores
	    7. DoubleCoresPass      -- 2x Alien Energy Cores & Coins
	  - Developer Products (Repeatable Consumables, balanced for 14-Vehicle Ironhaven Ladder):
	    1. CashPackStarter           -- +$25,000 Cash
	    2. CashPackPro               -- +$125,000 Cash
	    3. CashPackTycoon            -- +$600,000 Cash
	    4. BribePoliceChief          -- Calls down Orbital Allied Laser Strike on nearby wave aliens
	    5. InstantMaxRepairAndBoost  -- Reads VehicleMaxHealth, fires ServerStorage.RepairPlayerVehicleEvent + 60s 2x Overdrive
	    6. AlienCorePack50           -- +50 Alien Energy Cores + +$10,000 Coins
	  - Security & Receipt Safety:
	    * NEVER grants free passes/cash on live servers when PassId/ProductId <= 0 (returns "Available after store ID setup").
	    * Studio Sandbox grants ONLY run when RunService:IsStudio() == true and ID <= 0.
	    * ProcessReceipt tracks PurchaseId idempotently and returns NotProcessedYet for unhandled IDs or transient failures.
]]

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local GameConfig: any = nil
pcall(function()
	local sharedFolder = ReplicatedStorage:WaitForChild("Shared", 5)
	if sharedFolder then
		local gcMod = sharedFolder:FindFirstChild("GameConfig")
		if gcMod and gcMod:IsA("ModuleScript") then
			GameConfig = require(gcMod)
		end
	end
end)

local GOLD_PAINT_INDEX = 16
if GameConfig and type(GameConfig.GetPaint) == "function" then
	local ok, opt = pcall(GameConfig.GetPaint, "Sovereign24KGold")
	if ok and type(opt) == "table" and tonumber(opt.Index) then
		GOLD_PAINT_INDEX = math.floor(tonumber(opt.Index) :: number)
	end
end

--------------------------------------------------------------------------------
-- Live Roblox Cloud ID Maps (Single Source of Truth for GamePasses & DevProducts)
--------------------------------------------------------------------------------
local LIVE_GAMEPASS_IDS: { [string]: number } = {
	-- 13 Active VIP Store GamePasses (Live Universe 10794658101)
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
	-- 7 Additional / Legacy Compatible GamePasses
	VIP2xCash = 2134038491,
	UnlimitedNitro = 2133870891,
	GoldenBulldozerPass = 2133537872,
	HeatShieldScanner = 2133760836,
	MegaMagnetPass = 2133545822,
	VIPOmegaDisruptor = 2133493837,
	DoubleCoresPass = 2134084334,
}

local LIVE_DEVPRODUCT_IDS: { [string]: number } = {
	-- 2 Primary Instant Supply Vaults (Live Universe 10794658101)
	TacticalSupplyCache = 3752829117,
	WarlordMegaVault = 3752829124,
	-- 6 Additional Repeatable Developer Products
	CashPackStarter = 3752829129,
	CashPackPro = 3752829378,
	CashPackTycoon = 3752829381,
	AlienCorePack50 = 3752829385,
	BribePoliceChief = 3752829658,
	InstantMaxRepairAndBoost = 3752829661,
}

--------------------------------------------------------------------------------
-- GamePass & Developer Product Catalog (Ironhaven Balanced)
--------------------------------------------------------------------------------
export type GamePassEntry = {
	Key: string,
	PassId: number,
	Title: string,
	PriceRobux: number,
	Description: string,
	IconText: string,
	AccentColor: { number },
}

export type DevProductEntry = {
	Key: string,
	ProductId: number,
	Title: string,
	PriceRobux: number,
	Description: string,
	IconText: string,
	AccentColor: { number },
}

local GAMEPASS_CATALOG: { GamePassEntry } = {
	-- Category 1: 4 Exclusive Robux Exotic Combat Vehicles
	{
		Key = "ExoticCyberHover",
		PassId = 0, -- Replace 0 with live Roblox GamePass ID upon publishing
		Title = "Cyber Hover-Interceptor",
		PriceRobux = 249,
		Description = "Unlocks the Tier 5 Cyber Hover-Interceptor with mag-lev hover thrusters & +25% turret fire rate!",
		IconText = "HOVER",
		AccentColor = { 45, 232, 255 },
	},
	{
		Key = "ExoticPhantomBuggy",
		PassId = 0,
		Title = "Phantom Stealth Striker",
		PriceRobux = 349,
		Description = "Unlocks the Tier 5 Phantom Stealth Striker with carbon stealth armor, -50% heat & +30% crit!",
		IconText = "PHANTOM",
		AccentColor = { 168, 72, 255 },
	},
	{
		Key = "ExoticGoldenDozer",
		PassId = 0,
		Title = "Sovereign 24K Siege Dozer",
		PriceRobux = 499,
		Description = "Unlocks the Tier 6 Sovereign 24K Gold Siege Dozer (980 HP, 1.5X ram loot & 24K Gold paint)!",
		IconText = "24K DOZER",
		AccentColor = { 255, 208, 46 },
	},
	{
		Key = "ExoticAlienMechAPC",
		PassId = 0,
		Title = "Xeno-Tech Dreadnought APC",
		PriceRobux = 799,
		Description = "Unlocks the Tier 6 Captured Mothership 8x8 Dreadnought APC (1,250 HP & +40% roof turret DMG)!",
		IconText = "XENO APC",
		AccentColor = { 72, 255, 196 },
	},
	{
		Key = "NebulaHypercar",
		PassId = 0,
		Title = "Nebula Mach-X Hypercar",
		PriceRobux = 599,
		Description = "Unlocks the Tier 6 Nebula Mach-X Plasma Hypercar with twin warp turbines & +35% turret rate!",
		IconText = "NEBULA",
		AccentColor = { 92, 224, 255 },
	},
	{
		Key = "OverlordCrawler",
		PassId = 0,
		Title = "Overlord Siege Crawler",
		PriceRobux = 899,
		Description = "Unlocks the Tier 6 Overlord Hex-Track Siege Crawler (1,500 HP, dual plasma turrets & 1.6X smash)!",
		IconText = "OVERLORD",
		AccentColor = { 196, 88, 255 },
	},
	{
		Key = "ApexCommanderExo",
		PassId = 0,
		Title = "Apex Commander War-Rig",
		PriceRobux = 449,
		Description = "Instantly unlocks & equips the Tier 10 Apex Commander Exo-Armor War-Rig (+450 Max Shield & +25% Crit)!",
		IconText = "APEX EXO",
		AccentColor = { 255, 198, 58 },
	},
	-- Category 2: 3 Mythic Apex Weapons
	{
		Key = "VoidSingularityPass",
		PassId = 0,
		Title = "Void Singularity Rifle Pass",
		PriceRobux = 199,
		Description = "Instantly unlocks & equips the Lv.16 Void Singularity Rifle (1,650 DMG, 16m implosion & 50% slow)!",
		IconText = "VOID",
		AccentColor = { 178, 82, 255 },
	},
	{
		Key = "SolarAnnihilatorPass",
		PassId = 0,
		Title = "Solar Annihilator Pass",
		PriceRobux = 299,
		Description = "Instantly unlocks & equips the Lv.17 Solar Annihilator 24K Fusion Cannon (2,050 DMG & 20m flare)!",
		IconText = "SOLAR",
		AccentColor = { 255, 208, 46 },
	},
	{
		Key = "OmegaDisruptorPass",
		PassId = 0,
		Title = "Omega Disruptor Apex Pass",
		PriceRobux = 399,
		Description = "Instantly unlocks & equips the Lv.18 Omega Apex Disruptor (2,450 DMG & 4-target chain) + 25 Cores!",
		IconText = "OMEGA",
		AccentColor = { 95, 255, 240 },
	},
	-- Category 3: 3 Permanent Commander Game Passes
	{
		Key = "DoubleCash",
		PassId = 0,
		Title = "2X Extractor Multiplier",
		PriceRobux = 149,
		Description = "Permanently doubles all Cash (2.0X) and Alien Energy Cores (2.0X) across all waves & missions!",
		IconText = "2X CORE",
		AccentColor = { 76, 232, 176 },
	},
	{
		Key = "TurretOverdrive",
		PassId = 0,
		Title = "Auto-Turret Overdrive Pass",
		PriceRobux = 179,
		Description = "Auto-unlocks Roof Turret with +50% turret fire rate and +35% target lock range on all 18 vehicles!",
		IconText = "TURRET+",
		AccentColor = { 56, 205, 255 },
	},
	{
		Key = "VIPBundle",
		PassId = 0,
		Title = "VIP Commander Starter Bundle",
		PriceRobux = 299,
		Description = "+30% permanent XP speed, +100 Max Exo-Shield, instant +$35,000 & +80 Cores, and Gold VIP Tag!",
		IconText = "VIP CMD",
		AccentColor = { 255, 205, 52 },
	},
	-- Legacy / Additional Passes Kept 100% Compatible
	{
		Key = "VIP2xCash",
		PassId = 0,
		Title = "VIP 2x Cash & XP",
		PriceRobux = 399,
		Description = "Permanently doubles all Cash and XP earned from smashing, stunts, combos, and districts!",
		IconText = "2X VIP",
		AccentColor = { 242, 178, 56 },
	},
	{
		Key = "UnlimitedNitro",
		PassId = 0,
		Title = "Unlimited Cryo-Plasma Nitro",
		PriceRobux = 299,
		Description = "Infinite Nitro boost meter that never depletes + twin Cryo-Plasma exhaust flames!",
		IconText = "NITRO+",
		AccentColor = { 88, 196, 236 },
	},
	{
		Key = "GoldenBulldozerPass",
		PassId = 0,
		Title = "Sovereign Gold Bulldozer",
		PriceRobux = 499,
		Description = "Unlocks the Tier 5 Goliath Tracked Dozer & exclusive Sovereign 24K Gold paint!",
		IconText = "DOZER",
		AccentColor = { 255, 208, 46 },
	},
	{
		Key = "HeatShieldScanner",
		PassId = 0,
		Title = "Defender Forcefield Shield +50%",
		PriceRobux = 249,
		Description = "Permanently grants +50 Defender Forcefield Max Shield and refills your shield to full!",
		IconText = "SHIELD+",
		AccentColor = { 55, 210, 255 },
	},
	{
		Key = "MegaMagnetPass",
		PassId = 0,
		Title = "Mega Combo & Bounty Magnet",
		PriceRobux = 199,
		Description = "Doubles your Combo Timer window (8.0s) and grants a permanent +50% Bounty Magnet boost!",
		IconText = "MAGNET",
		AccentColor = { 178, 108, 250 },
	},
	{
		Key = "VIPOmegaDisruptor",
		PassId = 0,
		Title = "VIP Omega Disruptor + 25 Cores",
		PriceRobux = 399,
		Description = "Instantly unlocks the Lv.18 Omega Disruptor super-weapon plus +25 Alien Energy Cores!",
		IconText = "OMEGA",
		AccentColor = { 95, 255, 240 },
	},
	{
		Key = "DoubleCoresPass",
		PassId = 0,
		Title = "2x Alien Cores & Coins",
		PriceRobux = 149,
		Description = "Permanently doubles all Alien Energy Cores and Coins earned across Leo's City!",
		IconText = "2X CORE",
		AccentColor = { 95, 255, 135 },
	},
}

local DEVPRODUCT_CATALOG: { DevProductEntry } = {
	-- Category 4: 2 Primary Instant Supply Vaults
	{
		Key = "TacticalSupplyCache",
		ProductId = 0, -- Replace 0 with live Roblox Developer Product ID upon publishing
		Title = "Tactical Supply Cache",
		PriceRobux = 99,
		Description = "Instantly grants +$25,000 Cash, +75 Alien Energy Cores, and 100% Shield & Vehicle Armor refill!",
		IconText = "+75 CORE",
		AccentColor = { 76, 232, 176 },
	},
	{
		Key = "WarlordMegaVault",
		ProductId = 0,
		Title = "Warlord Mega-Vault",
		PriceRobux = 399,
		Description = "Instantly grants +$200,000 Cash, +400 Alien Energy Cores, and +2 Instant Commander Ranks!",
		IconText = "MEGA VAULT",
		AccentColor = { 255, 204, 48 },
	},
	-- Legacy / Additional Developer Products Kept 100% Compatible
	{
		Key = "CashPackStarter",
		ProductId = 0,
		Title = "Ironhaven Starter Crate (+$25,000)",
		PriceRobux = 49,
		Description = "Instantly adds $25,000 Cash to your wallet for Tier 2-3 vehicles, gadgets & upgrades!",
		IconText = "+$25K",
		AccentColor = { 52, 199, 128 },
	},
	{
		Key = "CashPackPro",
		ProductId = 0,
		Title = "Foundry Bullion Vault (+$125,000)",
		PriceRobux = 199,
		Description = "Instantly adds $125,000 Cash to unlock Tier 4 heavy rigs & high-level upgrades!",
		IconText = "+$125K",
		AccentColor = { 88, 196, 236 },
	},
	{
		Key = "CashPackTycoon",
		ProductId = 0,
		Title = "Sovereign Siege Reserve (+$600,000)",
		PriceRobux = 699,
		Description = "Instantly adds $600,000 Cash toward Tier 5-6 siege juggernauts & max upgrades!",
		IconText = "+$600K",
		AccentColor = { 242, 178, 56 },
	},
	{
		Key = "BribePoliceChief",
		ProductId = 0,
		Title = "Orbital Allied Laser Strike",
		PriceRobux = 35,
		Description = "Calls down an Allied Orbital Laser Strike dealing heavy beam damage to nearby wave aliens!",
		IconText = "ORBITAL",
		AccentColor = { 65, 225, 255 },
	},
	{
		Key = "InstantMaxRepairAndBoost",
		ProductId = 0,
		Title = "Max Repair + 60s Overdrive",
		PriceRobux = 29,
		Description = "Instantly repairs your vehicle to 100% Max HP, refills Nitro, and triggers 60s 2x Overdrive!",
		IconText = "BOOST",
		AccentColor = { 224, 66, 78 },
	},
	{
		Key = "AlienCorePack50",
		ProductId = 0,
		Title = "50 Alien Energy Cores + $10,000",
		PriceRobux = 99,
		Description = "Instantly grants +50 Alien Energy Cores and +$10,000 Coins for Armory weapons & upgrades!",
		IconText = "+50 CORE",
		AccentColor = { 75, 255, 165 },
	},
}

local MONETIZATION_KEY_ALIASES: { [string]: string } = {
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
}

local GAMEPASS_BY_KEY: { [string]: GamePassEntry } = {}
local GAMEPASS_BY_ID: { [number]: GamePassEntry } = {}
for _, entry in ipairs(GAMEPASS_CATALOG) do
	local mappedPassId = tonumber(LIVE_GAMEPASS_IDS[entry.Key]) or 0
	if mappedPassId > 0 then
		entry.PassId = math.floor(mappedPassId)
	else
		entry.PassId = math.max(0, math.floor(tonumber(entry.PassId) or 0))
	end
	GAMEPASS_BY_KEY[entry.Key] = entry
	if entry.PassId > 0 and not GAMEPASS_BY_ID[entry.PassId] then
		GAMEPASS_BY_ID[entry.PassId] = entry
	end
end

-- Auto-register any additional Wave 18 RobuxVehicles / ArmorVests ProductKeys from GameConfig so Studio Sandbox & VIP Store stay 100% synced
local DYNAMIC_PASS_TO_VEHICLE: { [string]: string } = {}
local DYNAMIC_PASS_TO_ARMOR_VEST: { [string]: string } = {}
if GameConfig then
	if type((GameConfig :: any).RobuxVehicles) == "table" then
		for vehId, rawVCfg in pairs((GameConfig :: any).RobuxVehicles) do
			if type(vehId) == "string" and type(rawVCfg) == "table" then
				local vCfg: any = rawVCfg
				local pKey = tostring(vCfg.ProductKey or vCfg.RobuxPassKey or vehId)
				local rPrice = math.max(49, math.floor(tonumber(vCfg.RobuxPrice) or 399))
				local cfgPassId = math.max(0, math.floor(tonumber(vCfg.PassId or vCfg.GamePassId) or 0))
				local targetKey = pKey
				if MONETIZATION_KEY_ALIASES[pKey] and GAMEPASS_BY_KEY[MONETIZATION_KEY_ALIASES[pKey]] then
					targetKey = MONETIZATION_KEY_ALIASES[pKey]
				elseif GAMEPASS_BY_KEY[vehId] then
					targetKey = vehId
					if pKey ~= vehId then
						MONETIZATION_KEY_ALIASES[pKey] = vehId
					end
				elseif not GAMEPASS_BY_KEY[pKey] then
					local resolvedId = if (tonumber(LIVE_GAMEPASS_IDS[pKey]) or 0) > 0
						then math.floor(tonumber(LIVE_GAMEPASS_IDS[pKey]) :: number)
						else cfgPassId
					local dynEntry: GamePassEntry = {
						Key = pKey,
						PassId = resolvedId,
						Title = tostring(vCfg.DisplayName or vCfg.Name or vehId),
						PriceRobux = rPrice,
						Description = tostring(vCfg.Description or vCfg.Tagline or ("Unlocks " .. tostring(vCfg.DisplayName or vehId) .. "!")),
						IconText = string.sub(string.upper(tostring(vCfg.ShortName or vehId)), 1, 9),
						AccentColor = { 72, 228, 255 },
					}
					table.insert(GAMEPASS_CATALOG, dynEntry)
					GAMEPASS_BY_KEY[pKey] = dynEntry
					if dynEntry.PassId > 0 and not GAMEPASS_BY_ID[dynEntry.PassId] then
						GAMEPASS_BY_ID[dynEntry.PassId] = dynEntry
					end
					if pKey ~= vehId and not MONETIZATION_KEY_ALIASES[vehId] then
						MONETIZATION_KEY_ALIASES[vehId] = pKey
					end
				end
				if cfgPassId > 0 and GAMEPASS_BY_KEY[targetKey] and GAMEPASS_BY_KEY[targetKey].PassId <= 0 then
					GAMEPASS_BY_KEY[targetKey].PassId = cfgPassId
					if not GAMEPASS_BY_ID[cfgPassId] then
						GAMEPASS_BY_ID[cfgPassId] = GAMEPASS_BY_KEY[targetKey]
					end
				end
				DYNAMIC_PASS_TO_VEHICLE[targetKey] = vehId
				DYNAMIC_PASS_TO_VEHICLE[vehId] = vehId
			end
		end
	end
	if type((GameConfig :: any).ArmorVests) == "table" then
		for vestId, rawACfg in pairs((GameConfig :: any).ArmorVests) do
			if type(vestId) == "string" and type(rawACfg) == "table" then
				local aCfg: any = rawACfg
				local rPrice = tonumber(aCfg.RobuxPrice)
				local pKey = tostring(aCfg.RobuxPassKey or aCfg.ProductKey or aCfg.GamePassKey or "")
				local cfgPassId = math.max(0, math.floor(tonumber(aCfg.PassId or aCfg.GamePassId) or 0))
				if (rPrice and rPrice > 0) or pKey ~= "" then
					local effKey = if pKey ~= "" then pKey else vestId
					if GAMEPASS_BY_KEY[vestId] then
						effKey = vestId
						if pKey ~= "" and pKey ~= vestId then
							MONETIZATION_KEY_ALIASES[pKey] = vestId
						end
					elseif not GAMEPASS_BY_KEY[effKey] then
						local resolvedId = if (tonumber(LIVE_GAMEPASS_IDS[effKey]) or 0) > 0
							then math.floor(tonumber(LIVE_GAMEPASS_IDS[effKey]) :: number)
							else cfgPassId
						local dynVest: GamePassEntry = {
							Key = effKey,
							PassId = resolvedId,
							Title = tostring(aCfg.DisplayName or aCfg.Name or vestId),
							PriceRobux = math.max(49, math.floor(rPrice or 449)),
							Description = tostring(aCfg.Description or ("Instantly unlocks & equips " .. tostring(aCfg.Name or vestId) .. "!")),
							IconText = "EXO VEST",
							AccentColor = { 255, 198, 58 },
						}
						table.insert(GAMEPASS_CATALOG, dynVest)
						GAMEPASS_BY_KEY[effKey] = dynVest
						if dynVest.PassId > 0 and not GAMEPASS_BY_ID[dynVest.PassId] then
							GAMEPASS_BY_ID[dynVest.PassId] = dynVest
						end
						if effKey ~= vestId and not MONETIZATION_KEY_ALIASES[vestId] then
							MONETIZATION_KEY_ALIASES[vestId] = effKey
						end
					end
					if cfgPassId > 0 and GAMEPASS_BY_KEY[effKey] and GAMEPASS_BY_KEY[effKey].PassId <= 0 then
						GAMEPASS_BY_KEY[effKey].PassId = cfgPassId
						if not GAMEPASS_BY_ID[cfgPassId] then
							GAMEPASS_BY_ID[cfgPassId] = GAMEPASS_BY_KEY[effKey]
						end
					end
					DYNAMIC_PASS_TO_ARMOR_VEST[effKey] = vestId
					DYNAMIC_PASS_TO_ARMOR_VEST[vestId] = vestId
				end
			end
		end
	end
end

local DEVPRODUCT_BY_KEY: { [string]: DevProductEntry } = {}
local DEVPRODUCT_BY_ID: { [number]: DevProductEntry } = {}
for _, entry in ipairs(DEVPRODUCT_CATALOG) do
	local mappedProductId = tonumber(LIVE_DEVPRODUCT_IDS[entry.Key]) or 0
	if mappedProductId > 0 then
		entry.ProductId = math.floor(mappedProductId)
	else
		entry.ProductId = math.max(0, math.floor(tonumber(entry.ProductId) or 0))
	end
	DEVPRODUCT_BY_KEY[entry.Key] = entry
	if entry.ProductId > 0 and not DEVPRODUCT_BY_ID[entry.ProductId] then
		DEVPRODUCT_BY_ID[entry.ProductId] = entry
	end
end

-- Publish every configured GamePass & DevProduct ID (plus aliases) onto Workspace attributes for instant client direct-prompt lookup
local isPublishingWorkspaceIds = false
local function syncMonetizationIdsToWorkspace()
	if isPublishingWorkspaceIds then
		return
	end
	isPublishingWorkspaceIds = true
	for _, entry in ipairs(GAMEPASS_CATALOG) do
		local wsOverride = tonumber(Workspace:GetAttribute("WODPassId_" .. entry.Key))
		if wsOverride and wsOverride > 0 and entry.PassId <= 0 then
			entry.PassId = math.floor(wsOverride)
		end
		if entry.PassId > 0 and not GAMEPASS_BY_ID[entry.PassId] then
			GAMEPASS_BY_ID[entry.PassId] = entry
		end
		Workspace:SetAttribute("WODPassId_" .. entry.Key, entry.PassId)
	end
	for _, entry in ipairs(DEVPRODUCT_CATALOG) do
		local wsOverride = tonumber(Workspace:GetAttribute("WODProductId_" .. entry.Key))
		if wsOverride and wsOverride > 0 and entry.ProductId <= 0 then
			entry.ProductId = math.floor(wsOverride)
		end
		if entry.ProductId > 0 and not DEVPRODUCT_BY_ID[entry.ProductId] then
			DEVPRODUCT_BY_ID[entry.ProductId] = entry
		end
		Workspace:SetAttribute("WODProductId_" .. entry.Key, entry.ProductId)
	end
	for aliasKey, targetKey in pairs(MONETIZATION_KEY_ALIASES) do
		local gp = GAMEPASS_BY_KEY[targetKey]
		local dp = DEVPRODUCT_BY_KEY[targetKey]
		if gp then
			Workspace:SetAttribute("WODPassId_" .. aliasKey, gp.PassId)
		elseif dp then
			Workspace:SetAttribute("WODProductId_" .. aliasKey, dp.ProductId)
		end
	end
	isPublishingWorkspaceIds = false
end

syncMonetizationIdsToWorkspace()

Workspace.AttributeChanged:Connect(function(attrName: string)
	if isPublishingWorkspaceIds then
		return
	end
	if string.sub(attrName, 1, 10) == "WODPassId_" then
		local rawKey = string.sub(attrName, 11)
		local canonicalKey = MONETIZATION_KEY_ALIASES[rawKey] or rawKey
		local gp = GAMEPASS_BY_KEY[canonicalKey]
		local newId = math.max(0, math.floor(tonumber(Workspace:GetAttribute(attrName)) or 0))
		if gp and newId ~= gp.PassId then
			gp.PassId = newId
			if newId > 0 then
				GAMEPASS_BY_ID[newId] = gp
			end
			syncMonetizationIdsToWorkspace()
		end
	elseif string.sub(attrName, 1, 13) == "WODProductId_" then
		local rawKey = string.sub(attrName, 14)
		local canonicalKey = MONETIZATION_KEY_ALIASES[rawKey] or rawKey
		local dp = DEVPRODUCT_BY_KEY[canonicalKey]
		local newId = math.max(0, math.floor(tonumber(Workspace:GetAttribute(attrName)) or 0))
		if dp and newId ~= dp.ProductId then
			dp.ProductId = newId
			if newId > 0 then
				DEVPRODUCT_BY_ID[newId] = dp
			end
			syncMonetizationIdsToWorkspace()
		end
	end
end)

--------------------------------------------------------------------------------
-- Shared Infrastructure Helpers (Bindables & Remotes)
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
local remotesFolder = ensureFolder(ReplicatedStorage, "Remotes")

local AddCashBindable = ensureBindableEvent(ServerStorage, "AddCashEvent")
local AwardXPBindable = ensureBindableEvent(ServerStorage, "AwardXPEvent")
local AwardAlienCoresBindable = ensureBindableEvent(ServerStorage, "AwardAlienCoresBindable")
local AlienWeaponDamageBindable = ensureBindableEvent(ServerStorage, "AlienWeaponDamageBindable")
local RoamingAlienDamageBindable = ensureBindableEvent(ServerStorage, "RoamingAlienDamageBindable")
local UpdatePlayerDataBindable = ensureBindableEvent(ServerStorage, "UpdatePlayerDataEvent")
local ClearHeatBindable = ensureBindableEvent(ServerStorage, "ClearHeatEvent")
local RepairPlayerVehicleBindable = ensureBindableEvent(ServerStorage, "RepairPlayerVehicleEvent")
local LegacyRepairVehicleBindable = ensureBindableEvent(ServerStorage, "RepairVehicleEvent")
local UnlockCustomizationBindable = ensureBindableEvent(ServerStorage, "UnlockVehicleCustomizationEvent")

ensureBindableEvent(serverEventsFolder, "AddCashEvent")
ensureBindableEvent(serverEventsFolder, "ClearHeatEvent")
ensureBindableEvent(serverEventsFolder, "RepairPlayerVehicleEvent")
ensureBindableEvent(serverEventsFolder, "RepairVehicleEvent")

local RequestPurchaseRemote = ensureRemoteEvent(remotesFolder, "RequestMonetizationPurchase")
local MonetizationNotificationRemote = ensureRemoteEvent(remotesFolder, "MonetizationNotification")
local StyleCalloutRemote = ensureRemoteEvent(remotesFolder, "StyleCallout")
local NotificationRemote = ensureRemoteEvent(remotesFolder, "Notification")
local GetMonetizationCatalogRemote = ensureRemoteFunction(remotesFolder, "GetMonetizationCatalog")

local RootStyleCalloutRemote = ensureRemoteEvent(ReplicatedStorage, "StyleCalloutEvent")

--------------------------------------------------------------------------------
-- Per-Player Owned GamePasses, Active Boosts & Multiplier Composition
--------------------------------------------------------------------------------
local ownedGamePasses: { [number]: { [string]: boolean } } = {}
local overdriveEndTime: { [number]: number } = {}
local lastHeatProgress: { [number]: number } = {}
local isAdjustingHeat: { [number]: boolean } = {}

local function recomputePlayerMultipliers(player: Player)
	local owned = ownedGamePasses[player.UserId] or {}

	-- Read ShopMagnetMultiplier published by GarageAndShopService (fallback to BountyMagnet level 1..25)
	local shopMult = tonumber(player:GetAttribute("ShopMagnetMultiplier"))
	if not shopMult or shopMult <= 0 then
		local bountyLvl = math.clamp(
			math.floor(
				tonumber(
					player:GetAttribute("Upgrade_BountyMagnet")
						or player:GetAttribute("BountyMagnetLevel")
						or player:GetAttribute("Upgrade_Magnet")
						or player:GetAttribute("MagnetLevel")
				) or 1
			),
			1,
			30
		)
		shopMult = 1.0 + (bountyLvl - 1) * 0.06
	end
	local magnetMult = shopMult

	if owned["MegaMagnetPass"] then
		magnetMult += 0.5
		player:SetAttribute("ComboMaxTime", 8.0)
	else
		player:SetAttribute("ComboMaxTime", 4.0)
	end

	local hasDoubleCash = owned["VIP2xCash"] == true or owned["DoubleCash"] == true or owned["DoubleCoresPass"] == true
	local xpMult = if owned["VIP2xCash"] == true then 2.0 else 1.0
	if owned["VIPBundle"] == true then
		xpMult = tonumber(string.format("%.2f", xpMult * 1.30)) or (xpMult * 1.30)
	end
	player:SetAttribute("XPMultiplier", xpMult)

	if hasDoubleCash then
		magnetMult *= 2.0
	end

	if owned["DoubleCash"] == true or owned["DoubleCoresPass"] == true then
		player:SetAttribute("AlienCoreMultiplier", 2.0)
	else
		player:SetAttribute("AlienCoreMultiplier", 1.0)
	end

	local isOverdrive = (overdriveEndTime[player.UserId] or 0) > os.clock()
	player:SetAttribute("OverdriveBoostActive", isOverdrive)
	if isOverdrive then
		magnetMult *= 2.0
	end

	player:SetAttribute("CashMagnetMultiplier", tonumber(string.format("%.2f", magnetMult)))
end

local function appendJsonListEntry(rawJson: any, defaultList: { string }, newValue: string): string
	local map: { [string]: boolean } = {}
	for _, d in ipairs(defaultList) do
		map[d] = true
	end
	if type(rawJson) == "string" and rawJson ~= "" then
		local ok, decoded = pcall(HttpService.JSONDecode, HttpService, rawJson)
		if ok and type(decoded) == "table" then
			for k, v in pairs(decoded) do
				if type(k) == "number" and (type(v) == "string" or type(v) == "number") then
					map[tostring(v)] = true
				elseif (type(k) == "string" or type(k) == "number") and v == true then
					map[tostring(k)] = true
				end
			end
		end
	end
	map[newValue] = true

	local out: { string } = {}
	for k in pairs(map) do
		table.insert(out, k)
	end
	table.sort(out)
	local okEnc, enc = pcall(HttpService.JSONEncode, HttpService, out)
	return if okEnc then enc else HttpService:JSONEncode(defaultList)
end

local EXOTIC_PASS_TO_VEHICLE: { [string]: string } = {
	ExoticCyberHover = "CyberHover",
	ExoticPhantomBuggy = "PhantomBuggy",
	ExoticGoldenDozer = "GoldenDozer",
	ExoticAlienMechAPC = "AlienMechAPC",
	NebulaHypercar = "NebulaHypercar",
	OverlordCrawler = "OverlordCrawler",
}
for k, vid in pairs(DYNAMIC_PASS_TO_VEHICLE) do
	if not EXOTIC_PASS_TO_VEHICLE[k] then
		EXOTIC_PASS_TO_VEHICLE[k] = vid
	end
end

local PASS_TO_ARMOR_VEST: { [string]: string } = {
	ApexCommanderExo = "ApexCommanderExo",
}
for k, avid in pairs(DYNAMIC_PASS_TO_ARMOR_VEST) do
	if not PASS_TO_ARMOR_VEST[k] then
		PASS_TO_ARMOR_VEST[k] = avid
	end
end

local MYTHIC_PASS_TO_WEAPON: { [string]: string } = {
	VoidSingularityPass = "VoidSingularityRifle",
	SolarAnnihilatorPass = "SolarAnnihilator",
	OmegaDisruptorPass = "OmegaDisruptor",
	VIPOmegaDisruptor = "OmegaDisruptor",
}

local function grantArmorVestUnlockAndEquip(player: Player, vestId: string, silent: boolean?)
	local existingCsv = tostring(player:GetAttribute("OwnedArmorVestsCSV") or "StarterTacShirt")
	local hasVest = false
	local tokens: { string } = {}
	for tok in string.gmatch(existingCsv, "([^,%s]+)") do
		if tok == vestId then
			hasVest = true
		end
		table.insert(tokens, tok)
	end
	if #tokens == 0 then
		table.insert(tokens, "StarterTacShirt")
	end
	if not hasVest then
		table.insert(tokens, vestId)
	end

	player:SetAttribute("OwnedArmorVest_" .. vestId, true)
	player:SetAttribute("UnlockedArmorVest_" .. vestId, true)
	player:SetAttribute("OwnedArmorVestsCSV", table.concat(tokens, ","))
	player:SetAttribute("OwnedArmorVestsJson", appendJsonListEntry(player:GetAttribute("OwnedArmorVestsJson"), { "StarterTacShirt" }, vestId))
	player:SetAttribute("EquippedArmorVest", vestId)

	local vestMap = if GameConfig and type((GameConfig :: any).ArmorVests) == "table" then (GameConfig :: any).ArmorVests else nil
	local vCfg = if vestMap then vestMap[vestId] else nil
	local shieldBonus = if type(vCfg) == "table"
		then math.max(0, math.floor(tonumber(vCfg.ShieldBonus or vCfg.BonusShield or vCfg.MaxShieldBonus) or 0))
		else (if vestId == "ApexCommanderExo" then 450 else 0)
	if shieldBonus > 0 then
		local baseMax = math.max(100, tonumber(player:GetAttribute("DefenderMaxShield")) or 100)
		local targetMax = math.max(baseMax, 100 + shieldBonus)
		player:SetAttribute("MaxShield", math.max(tonumber(player:GetAttribute("MaxShield")) or 100, targetMax))
		player:SetAttribute("Shield", tonumber(player:GetAttribute("MaxShield")) or targetMax)
		player:SetAttribute("DefenderMaxShield", targetMax)
		player:SetAttribute("DefenderShield", targetMax)
	end

	UpdatePlayerDataBindable:Fire(player, "UnlockAndEquipArmorVest", vestId)
	UnlockCustomizationBindable:Fire(player, "ArmorVest", vestId, not silent)
end

local function grantWeaponUnlockAndEquip(player: Player, weaponId: string)
	local existingCsv = tostring(player:GetAttribute("OwnedWeaponsCSV") or "StarterBlaster")
	local hasWep = false
	local tokens: { string } = {}
	for tok in string.gmatch(existingCsv, "([^,%s]+)") do
		if tok == weaponId then
			hasWep = true
		end
		table.insert(tokens, tok)
	end
	if #tokens == 0 then
		table.insert(tokens, "StarterBlaster")
	end
	if not hasWep then
		table.insert(tokens, weaponId)
	end
	local wCfg = if GameConfig and type(GameConfig.Weapons) == "table" then GameConfig.Weapons[weaponId] else nil
	local wLevel = if type(wCfg) == "table" and tonumber(wCfg.Level) then math.floor(tonumber(wCfg.Level) :: number) else 16
	player:SetAttribute("UnlockedWeapon_" .. weaponId, true)
	player:SetAttribute("OwnedWeaponsCSV", table.concat(tokens, ","))
	player:SetAttribute("EquippedWeapon", weaponId)
	player:SetAttribute("WeaponLevel", wLevel)

	UpdatePlayerDataBindable:Fire(player, "UnlockAndEquipWeapon", weaponId)
	UnlockCustomizationBindable:Fire(player, "Weapon", weaponId, true)
end

local function refillAllPlayerShieldsAndVehicleArmor(player: Player)
	local maxShield = math.max(100, tonumber(player:GetAttribute("MaxShield")) or 100)
	local defMaxShield = math.max(100, tonumber(player:GetAttribute("DefenderMaxShield")) or maxShield)
	player:SetAttribute("MaxShield", maxShield)
	player:SetAttribute("Shield", maxShield)
	player:SetAttribute("DefenderMaxShield", defMaxShield)
	player:SetAttribute("DefenderShield", defMaxShield)

	local maxHp = math.max(100, tonumber(player:GetAttribute("VehicleMaxHealth")) or 100)
	local maxNitro = math.max(100, tonumber(player:GetAttribute("MaxNitroFuel")) or 100)
	player:SetAttribute("VehicleMaxHealth", maxHp)
	player:SetAttribute("VehicleHealth", maxHp)
	player:SetAttribute("VehicleDamageRatio", 0)
	player:SetAttribute("NitroFuel", maxNitro)

	if player.Character then
		local hum = player.Character:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.Health = hum.MaxHealth
		end
	end

	for _, fName in ipairs({ "Vehicles", "PlayerVehicles" }) do
		local vehiclesFolder = Workspace:FindFirstChild(fName)
		if vehiclesFolder then
			for _, veh in ipairs(vehiclesFolder:GetChildren()) do
				if veh:IsA("Model") and (veh:GetAttribute("OwnerUserId") == player.UserId or veh:GetAttribute("Owner") == player.Name) then
					local vehMax = math.max(maxHp, tonumber(veh:GetAttribute("MaxHealth")) or maxHp)
					veh:SetAttribute("MaxHealth", vehMax)
					veh:SetAttribute("Health", vehMax)
					veh:SetAttribute("Damage", 0)
					veh:SetAttribute("IsWrecked", false)
				end
			end
		end
	end

	RepairPlayerVehicleBindable:Fire(player)
	local folderRepair = serverEventsFolder:FindFirstChild("RepairPlayerVehicleEvent") :: BindableEvent?
	if folderRepair then
		folderRepair:Fire(player)
	end
end

local function computeRawXPForRankGain(player: Player, ranksToGain: number): number
	local maxLevel = if GameConfig and GameConfig.Progression and tonumber(GameConfig.Progression.MaxLevel)
		then math.max(100, math.floor(tonumber(GameConfig.Progression.MaxLevel) :: number))
		else 100
	local curLvl = math.clamp(math.floor(tonumber(player:GetAttribute("Level")) or 1), 1, maxLevel)
	local curXP = math.max(0, math.floor(tonumber(player:GetAttribute("XP")) or 0))
	if curLvl >= maxLevel then
		return 500
	end
	local neededTotal = 0
	for step = 0, math.max(1, ranksToGain) - 1 do
		local lvl = curLvl + step
		if lvl >= maxLevel then
			break
		end
		local req = math.floor(200 + (lvl * 85) + math.pow(lvl, 1.85) * 14)
		if step == 0 then
			neededTotal += math.max(1, req - curXP)
		else
			neededTotal += req
		end
	end
	local xpMult = math.max(1.0, tonumber(player:GetAttribute("XPMultiplier")) or 1.0)
	if player:GetAttribute("OverdriveActive") == true or player:GetAttribute("OverdriveBoostActive") == true then
		local odMult = if GameConfig and GameConfig.Overdrive and tonumber(GameConfig.Overdrive.XPMultiplier)
			then tonumber(GameConfig.Overdrive.XPMultiplier) :: number
			else 1.35
		xpMult *= odMult
	end
	return math.max(200, math.ceil((neededTotal + 4) / xpMult))
end

local function applyGamePassBenefits(player: Player, passKey: string, silent: boolean?)
	local userId = player.UserId
	if not ownedGamePasses[userId] then
		ownedGamePasses[userId] = {}
	end
	ownedGamePasses[userId][passKey] = true

	player:SetAttribute("Pass_" .. passKey, true)
	player:SetAttribute(passKey, true)

	local exoticVehId = EXOTIC_PASS_TO_VEHICLE[passKey]
	local armorVestId = PASS_TO_ARMOR_VEST[passKey]
	local mythicWepId = MYTHIC_PASS_TO_WEAPON[passKey]

	if exoticVehId then
		player:SetAttribute("Unlocked_" .. exoticVehId, true)
		player:SetAttribute("Owned_" .. exoticVehId, true)
		player:SetAttribute("UnlockedVehicles", appendJsonListEntry(player:GetAttribute("UnlockedVehicles"), { "Compact" }, exoticVehId))
		if not silent then
			player:SetAttribute("EquippedVehicle", exoticVehId)
			player:SetAttribute("SelectedVehicle", exoticVehId)
		end
		if exoticVehId == "GoldenDozer" then
			player:SetAttribute("GoldenBulldozerUnlocked", true)
			player:SetAttribute("UnlockedPaintsJson", appendJsonListEntry(player:GetAttribute("UnlockedPaintsJson"), { "1", "2" }, tostring(GOLD_PAINT_INDEX)))
			UnlockCustomizationBindable:Fire(player, "Paint", GOLD_PAINT_INDEX, false)
		end
		UpdatePlayerDataBindable:Fire(player, "UnlockVehicle", exoticVehId)
		UnlockCustomizationBindable:Fire(player, "Vehicle", exoticVehId, not silent)
	elseif armorVestId then
		grantArmorVestUnlockAndEquip(player, armorVestId, silent)
	elseif mythicWepId then
		if mythicWepId == "OmegaDisruptor" then
			ownedGamePasses[userId]["OmegaDisruptorPass"] = true
			ownedGamePasses[userId]["VIPOmegaDisruptor"] = true
			player:SetAttribute("Pass_OmegaDisruptorPass", true)
			player:SetAttribute("OmegaDisruptorPass", true)
			player:SetAttribute("Pass_VIPOmegaDisruptor", true)
			player:SetAttribute("VIPOmegaDisruptor", true)
			if not silent and player:GetAttribute("VIPOmegaCoresGranted") ~= true then
				player:SetAttribute("VIPOmegaCoresGranted", true)
				AwardAlienCoresBindable:Fire(player, 25, "RobuxGrant")
			end
		end
		grantWeaponUnlockAndEquip(player, mythicWepId)
	elseif passKey == "DoubleCash" or passKey == "DoubleCoresPass" then
		ownedGamePasses[userId]["DoubleCash"] = true
		ownedGamePasses[userId]["DoubleCoresPass"] = true
		player:SetAttribute("Pass_DoubleCash", true)
		player:SetAttribute("DoubleCash", true)
		player:SetAttribute("Pass_DoubleCoresPass", true)
		player:SetAttribute("DoubleCoresPass", true)
		player:SetAttribute("Pass_VIP2xCash", true)
		recomputePlayerMultipliers(player)
	elseif passKey == "TurretOverdrive" then
		player:SetAttribute("AutoRoofTurretUnlocked", true)
		player:SetAttribute("TurretOverdriveFireRateMult", 1.50)
		player:SetAttribute("TurretOverdriveRangeMult", 1.35)
		UnlockCustomizationBindable:Fire(player, "TurretOverdrive", true, true)
	elseif passKey == "VIPBundle" then
		player:SetAttribute("VIPGoldTag", true)
		player:SetAttribute("CommanderTag", "[VIP]")
		player:SetAttribute("VIPBundleShieldBonus", 100)
		recomputePlayerMultipliers(player)

		local exoBonus = math.max(0, tonumber(player:GetAttribute("ExoShieldBonus")) or 0)
		local heatBonus = if ownedGamePasses[userId]["HeatShieldScanner"] then 50 else 0
		local targetMax = 100 + exoBonus + 100 + heatBonus
		player:SetAttribute("MaxShield", math.max(tonumber(player:GetAttribute("MaxShield")) or 100, targetMax))
		player:SetAttribute("Shield", tonumber(player:GetAttribute("MaxShield")) or targetMax)
		local targetCoreSteps = math.clamp(math.ceil((exoBonus + 100 + heatBonus) / 35), 0, 19)
		player:SetAttribute("ShieldCoreLevel", math.max(tonumber(player:GetAttribute("ShieldCoreLevel")) or 0, targetCoreSteps))
		player:SetAttribute("DefenderShieldLevel", (tonumber(player:GetAttribute("ShieldCoreLevel")) or targetCoreSteps) + 1)
		local defMax = 100 + (tonumber(player:GetAttribute("ShieldCoreLevel")) or targetCoreSteps) * 35
		player:SetAttribute("DefenderMaxShield", math.max(defMax, targetMax))
		player:SetAttribute("DefenderShield", tonumber(player:GetAttribute("DefenderMaxShield")) or targetMax)
		UnlockCustomizationBindable:Fire(player, "VIPBundle", true, true)

		if not silent and player:GetAttribute("VIPBundleStarterGranted") ~= true then
			player:SetAttribute("VIPBundleStarterGranted", true)
			AddCashBindable:Fire(player, 35000, "GamePass_VIPBundle")
			AwardAlienCoresBindable:Fire(player, 80, "RobuxGrant")
		end
	elseif passKey == "VIP2xCash" then
		recomputePlayerMultipliers(player)
	elseif passKey == "UnlimitedNitro" then
		player:SetAttribute("UnlimitedNitro", true)
		local maxNitro = math.max(100, tonumber(player:GetAttribute("MaxNitroFuel")) or 100)
		player:SetAttribute("MaxNitroFuel", maxNitro)
		player:SetAttribute("NitroFuel", maxNitro)
		player:SetAttribute("NitroFlameColor", "BluePlasma")
	elseif passKey == "GoldenBulldozerPass" then
		-- Unlock canonical "Bulldozer" + "Sovereign 24K Gold" paint (GOLD_PAINT_INDEX = 16)!
		player:SetAttribute("GoldenBulldozerUnlocked", true)
		player:SetAttribute("Unlocked_Bulldozer", true)
		player:SetAttribute("UnlockedVehicles", appendJsonListEntry(player:GetAttribute("UnlockedVehicles"), { "Compact" }, "Bulldozer"))
		player:SetAttribute("UnlockedPaintsJson", appendJsonListEntry(player:GetAttribute("UnlockedPaintsJson"), { "1", "2" }, tostring(GOLD_PAINT_INDEX)))

		UpdatePlayerDataBindable:Fire(player, "UnlockVehicle", "Bulldozer")
		UnlockCustomizationBindable:Fire(player, "Vehicle", "Bulldozer", false)
		UnlockCustomizationBindable:Fire(player, "Paint", GOLD_PAINT_INDEX, true)
	elseif passKey == "HeatShieldScanner" then
		player:SetAttribute("HeatBuildupMultiplier", 0.5)
		player:SetAttribute("HeatEvadeMultiplier", 1.5)
		local exoBonus = math.max(0, tonumber(player:GetAttribute("ExoShieldBonus")) or 0)
		local vipBonus = if ownedGamePasses[userId]["VIPBundle"] then 100 else 0
		local boostedMax = 100 + exoBonus + vipBonus + 50
		player:SetAttribute("HeatShieldScannerBonusApplied", true)
		player:SetAttribute("MaxShield", math.max(tonumber(player:GetAttribute("MaxShield")) or 100, boostedMax))
		player:SetAttribute("Shield", tonumber(player:GetAttribute("MaxShield")) or boostedMax)
		player:SetAttribute("DefenderMaxShield", math.max(tonumber(player:GetAttribute("DefenderMaxShield")) or 100, boostedMax))
		player:SetAttribute("DefenderShield", tonumber(player:GetAttribute("DefenderMaxShield")) or boostedMax)
	elseif passKey == "MegaMagnetPass" then
		recomputePlayerMultipliers(player)
	end

	if not silent then
		local entry = GAMEPASS_BY_KEY[passKey]
		local title = if entry then entry.Title else passKey
		MonetizationNotificationRemote:FireClient(player, {
			Kind = "GamePass",
			Key = passKey,
			PassKey = passKey,
			Title = title,
			Status = "Unlocked",
			Success = true,
			Owned = true,
			Message = string.format("UNLOCKED: %s!", title),
		})
		local calloutPayload = {
			Callout = string.format("VIP UNLOCKED: %s!", string.upper(title)),
			Multiplier = tonumber(player:GetAttribute("ComboMultiplier")) or 1,
			ComboCount = tonumber(player:GetAttribute("ComboCount")) or 1,
			CashAwarded = 0,
			ChaosAwarded = 250,
			IsMonetizationBanner = true,
		}
		StyleCalloutRemote:FireClient(player, calloutPayload)
		RootStyleCalloutRemote:FireClient(player, calloutPayload)
	end
end

local function executeDevProductGrant(player: Player, productKey: string): boolean
	local entry = DEVPRODUCT_BY_KEY[productKey]
	if not entry then
		return false
	end

	if productKey == "TacticalSupplyCache" then
		AddCashBindable:Fire(player, 25000, "DevProduct_TacticalSupplyCache")
		AwardAlienCoresBindable:Fire(player, 75, "RobuxGrant")
		refillAllPlayerShieldsAndVehicleArmor(player)
	elseif productKey == "WarlordMegaVault" then
		AddCashBindable:Fire(player, 200000, "DevProduct_WarlordMegaVault")
		AwardAlienCoresBindable:Fire(player, 400, "RobuxGrant")
		refillAllPlayerShieldsAndVehicleArmor(player)
		local rawXP = computeRawXPForRankGain(player, 2)
		AwardXPBindable:Fire(player, rawXP, "DevProduct_WarlordMegaVault")
		local folderXP = serverEventsFolder:FindFirstChild("AwardXPEvent") :: BindableEvent?
		if folderXP and folderXP ~= AwardXPBindable then
			-- AwardXPBindable is primary; only fire folderXP if primary had no listeners
		end
	elseif productKey == "CashPackStarter" then
		AddCashBindable:Fire(player, 25000, "DevProduct_CashPackStarter")
	elseif productKey == "CashPackPro" then
		AddCashBindable:Fire(player, 125000, "DevProduct_CashPackPro")
	elseif productKey == "CashPackTycoon" then
		AddCashBindable:Fire(player, 600000, "DevProduct_CashPackTycoon")
	elseif productKey == "BribePoliceChief" then
		isAdjustingHeat[player.UserId] = true
		player:SetAttribute("TotalHeat", 0)
		player:SetAttribute("HeatStars", 0)
		player:SetAttribute("WantedLevel", 0)
		player:SetAttribute("HeatProgress", 0)
		player:SetAttribute("HeatProgressNormalized", 0)
		player:SetAttribute("IsBusted", false)
		lastHeatProgress[player.UserId] = 0
		isAdjustingHeat[player.UserId] = false

		ClearHeatBindable:Fire(player, "BribePoliceChief")
		local folderClear = serverEventsFolder:FindFirstChild("ClearHeatEvent") :: BindableEvent?
		if folderClear then
			folderClear:Fire(player, "BribePoliceChief")
		end

		-- Orbital Allied Laser Strike: blasts active nearby wave & roaming AlienMonsters with cyan orbital pillars!
		local strikeOrigin = Vector3.new(0, 3.0, 22)
		local char = player.Character
		local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
		if hum and hum.SeatPart then
			strikeOrigin = hum.SeatPart.Position
		elseif char then
			local hrp = char:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				strikeOrigin = hrp.Position
			end
		end

		local seenAliens: { [Model]: boolean } = {}
		local targets: { { Model: Model, Pos: Vector3, Dist: number } } = {}
		local function considerAlienInst(inst: Instance?)
			if not inst or not inst.Parent then
				return
			end
			local mdl: Model? = if inst:IsA("Model") then inst else inst:FindFirstAncestorOfClass("Model")
			if not mdl or seenAliens[mdl] then
				return
			end
			if mdl:GetAttribute("Destroyed") == true or mdl:GetAttribute("IsDead") == true then
				return
			end
			if Players:GetPlayerFromCharacter(mdl) ~= nil or (tonumber(mdl:GetAttribute("OwnerUserId")) or 0) > 0 then
				return
			end
			local hp = tonumber(mdl:GetAttribute("AlienHP") or mdl:GetAttribute("BossHP") or mdl:GetAttribute("HP"))
			if hp ~= nil and hp <= 0 then
				return
			end
			seenAliens[mdl] = true
			local pPos = if mdl.PrimaryPart
				then mdl.PrimaryPart.Position
				else mdl:GetPivot().Position
			table.insert(targets, {
				Model = mdl,
				Pos = pPos,
				Dist = (pPos - strikeOrigin).Magnitude,
			})
		end

		for _, tagged in ipairs(CollectionService:GetTagged("AlienMonster")) do
			considerAlienInst(tagged)
		end
		for _, folderName in ipairs({ "LeoCityMissions", "LeoCityEnemyPatrols" }) do
			local f = Workspace:FindFirstChild(folderName)
			if f then
				for _, desc in ipairs(f:GetChildren()) do
					if desc:IsA("Model") then
						considerAlienInst(desc)
					elseif desc:IsA("Folder") then
						for _, sub in ipairs(desc:GetChildren()) do
							if sub:IsA("Model") then
								considerAlienInst(sub)
							end
						end
					end
				end
			end
		end

		table.sort(targets, function(a, b)
			return a.Dist < b.Dist
		end)

		local fxFolder = Workspace:FindFirstChild("Effects") or Workspace
		local struckCount = 0
		for _, tgt in ipairs(targets) do
			if tgt.Dist <= 280 or struckCount < 6 then
				struckCount += 1
				local isBoss = tgt.Model:GetAttribute("IsBoss") == true or tgt.Model:GetAttribute("BossHP") ~= nil
				local maxAlienHp = math.max(120, tonumber(tgt.Model:GetAttribute("AlienMaxHP") or tgt.Model:GetAttribute("BossMaxHP")) or 650)
				local orbitalDamage = if isBoss
					then math.max(2200, math.floor(maxAlienHp * 0.45))
					else math.max(1800, math.floor(maxAlienHp * 1.25))

				local beamHeight = 135.0
				local beam = Instance.new("Part")
				beam.Name = "AlliedOrbitalLaserBeam"
				beam.Shape = Enum.PartType.Cylinder
				beam.Size = Vector3.new(beamHeight, if isBoss then 4.2 else 2.6, if isBoss then 4.2 else 2.6)
				beam.Color = Color3.fromRGB(75, 240, 255)
				beam.Material = Enum.Material.Neon
				beam.Transparency = 0.12
				beam.Anchored = true
				beam.CanCollide = false
				beam.CanQuery = false
				beam.CanTouch = false
				beam.CastShadow = false
				beam.CFrame = CFrame.new(tgt.Pos.X, tgt.Pos.Y + beamHeight * 0.5, tgt.Pos.Z) * CFrame.Angles(0, 0, math.rad(90))
				beam.Parent = fxFolder
				Debris:AddItem(beam, 0.50)

				local ring = Instance.new("Part")
				ring.Name = "AlliedOrbitalShockRing"
				ring.Shape = Enum.PartType.Cylinder
				ring.Size = Vector3.new(0.25, 11.0, 11.0)
				ring.Color = Color3.fromRGB(145, 250, 255)
				ring.Material = Enum.Material.Neon
				ring.Transparency = 0.25
				ring.Anchored = true
				ring.CanCollide = false
				ring.CanQuery = false
				ring.CanTouch = false
				ring.CastShadow = false
				ring.CFrame = CFrame.new(tgt.Pos.X, math.max(0.4, tgt.Pos.Y - 1.6), tgt.Pos.Z) * CFrame.Angles(0, 0, math.rad(90))
				ring.Parent = fxFolder
				Debris:AddItem(ring, 0.45)

				AlienWeaponDamageBindable:Fire(player, tgt.Model, orbitalDamage, "OrbitalLaserStrike", 0.55, tgt.Pos)
				if tgt.Model:GetAttribute("IsRoamingPatrolAlien") == true then
					RoamingAlienDamageBindable:Fire(player, tgt.Model, orbitalDamage, tgt.Pos)
				end
				if struckCount >= 10 then
					break
				end
			end
		end

		if struckCount == 0 then
			local fallbackBeam = Instance.new("Part")
			fallbackBeam.Name = "AlliedOrbitalLaserBeam"
			fallbackBeam.Shape = Enum.PartType.Cylinder
			fallbackBeam.Size = Vector3.new(135.0, 3.0, 3.0)
			fallbackBeam.Color = Color3.fromRGB(75, 240, 255)
			fallbackBeam.Material = Enum.Material.Neon
			fallbackBeam.Transparency = 0.15
			fallbackBeam.Anchored = true
			fallbackBeam.CanCollide = false
			fallbackBeam.CanQuery = false
			fallbackBeam.CanTouch = false
			fallbackBeam.CastShadow = false
			fallbackBeam.CFrame = CFrame.new(strikeOrigin.X, strikeOrigin.Y + 67.5, strikeOrigin.Z - 16) * CFrame.Angles(0, 0, math.rad(90))
			fallbackBeam.Parent = fxFolder
			Debris:AddItem(fallbackBeam, 0.50)
		end
	elseif productKey == "InstantMaxRepairAndBoost" then
		local maxHp = math.max(100, tonumber(player:GetAttribute("VehicleMaxHealth")) or 100)
		local maxNitro = math.max(100, tonumber(player:GetAttribute("MaxNitroFuel")) or 100)
		player:SetAttribute("VehicleMaxHealth", maxHp)
		player:SetAttribute("VehicleHealth", maxHp)
		player:SetAttribute("VehicleDamageRatio", 0)
		player:SetAttribute("NitroFuel", maxNitro)

		if player.Character then
			local hum = player.Character:FindFirstChildOfClass("Humanoid")
			if hum then
				hum.Health = hum.MaxHealth
			end
		end

		for _, fName in ipairs({ "Vehicles", "PlayerVehicles" }) do
			local vehiclesFolder = Workspace:FindFirstChild(fName)
			if vehiclesFolder then
				for _, veh in ipairs(vehiclesFolder:GetChildren()) do
					if veh:IsA("Model") and (veh:GetAttribute("OwnerUserId") == player.UserId or veh:GetAttribute("Owner") == player.Name) then
						local vehMax = math.max(maxHp, tonumber(veh:GetAttribute("MaxHealth")) or maxHp)
						veh:SetAttribute("MaxHealth", vehMax)
						veh:SetAttribute("Health", vehMax)
						veh:SetAttribute("Damage", 0)
						veh:SetAttribute("IsWrecked", false)
					end
				end
			end
		end

		RepairPlayerVehicleBindable:Fire(player)
		local folderRepair = serverEventsFolder:FindFirstChild("RepairPlayerVehicleEvent") :: BindableEvent?
		if folderRepair then
			folderRepair:Fire(player)
		end
		LegacyRepairVehicleBindable:Fire(player, "InstantMaxRepairAndBoost")

		overdriveEndTime[player.UserId] = os.clock() + 60
		player:SetAttribute("OverdriveRemaining", 60)
		recomputePlayerMultipliers(player)
	elseif productKey == "AlienCorePack50" then
		AwardAlienCoresBindable:Fire(player, 50, "RobuxGrant")
		AddCashBindable:Fire(player, 10000, "DevProduct_AlienCorePack50")
	else
		return false
	end

	MonetizationNotificationRemote:FireClient(player, {
		Kind = "DevProduct",
		Key = productKey,
		ProductKey = productKey,
		Title = entry.Title,
		Status = "Granted",
		Success = true,
		Owned = false,
		Message = string.format("PURCHASE COMPLETE: %s!", entry.Title),
	})

	local calloutPayload = {
		Callout = string.format("UNLOCKED: %s!", string.upper(entry.Title)),
		Multiplier = tonumber(player:GetAttribute("ComboMultiplier")) or 1,
		ComboCount = tonumber(player:GetAttribute("ComboCount")) or 1,
		CashAwarded = 0,
		ChaosAwarded = 300,
		IsMonetizationBanner = true,
	}
	StyleCalloutRemote:FireClient(player, calloutPayload)
	RootStyleCalloutRemote:FireClient(player, calloutPayload)
	return true
end

--------------------------------------------------------------------------------
-- Secure Purchase Request & Idempotent ProcessReceipt Pipeline
--------------------------------------------------------------------------------
local MONETIZATION_UNLOCK_DELAY_SEC = 0

local function isMonetizationUnlocked(_player: Player): boolean
	return true
end

local function notifyStoreUnavailable(player: Player, kind: string, key: string, title: string)
	local msg = "ROBUX STORE ITEM ACTIVATING SOON - Pass ID setup pending in Roblox Creator Hub"
	MonetizationNotificationRemote:FireClient(player, {
		Kind = kind,
		Key = key,
		Title = title,
		Status = "Unavailable",
		Success = false,
		Owned = false,
		Message = msg,
	})
	NotificationRemote:FireClient(player, {
		Title = title,
		Message = msg,
		Category = "Info",
		Color = Color3.fromRGB(245, 158, 11),
		Duration = 3.5,
	})
end

local function handlePurchaseRequest(player: Player, kind: any, itemKey: any, thirdArg: any)
	if not isMonetizationUnlocked(player) then
		return
	end

	local clientAlreadyPrompted = false
	local rawKind = ""
	local rawKey = ""
	if type(itemKey) == "boolean" then
		rawKey = tostring(kind or "")
		clientAlreadyPrompted = (itemKey == true)
	elseif type(itemKey) == "table" then
		rawKey = tostring((itemKey :: any).Key or kind or "")
		rawKind = tostring((itemKey :: any).Kind or "")
		clientAlreadyPrompted = ((itemKey :: any).ClientAlreadyPrompted == true)
	else
		rawKind = tostring(kind or "")
		rawKey = tostring(itemKey or "")
		clientAlreadyPrompted = (thirdArg == true)
	end
	if rawKey == "" and rawKind ~= "" then
		rawKey = rawKind
	end
	if MONETIZATION_KEY_ALIASES[rawKey] then
		rawKey = MONETIZATION_KEY_ALIASES[rawKey]
	end

	local category = rawKind
	local key = rawKey
	if GAMEPASS_BY_KEY[key] then
		category = "GamePass"
	elseif DEVPRODUCT_BY_KEY[key] then
		category = "DevProduct"
	elseif category == "" then
		category = "GamePass"
	end
	local isStudio = RunService:IsStudio()

	if category == "GamePass" then
		local passEntry = GAMEPASS_BY_KEY[key]
		if not passEntry then
			return
		end
		if ownedGamePasses[player.UserId] and ownedGamePasses[player.UserId][key] then
			-- Re-apply equip action for Exotic Vehicles, Armor Vests & Mythic Weapons when clicked again!
			local reEquipVeh = EXOTIC_PASS_TO_VEHICLE[key]
			local reEquipVest = PASS_TO_ARMOR_VEST[key]
			local reEquipWep = MYTHIC_PASS_TO_WEAPON[key]
			if reEquipVeh then
				player:SetAttribute("EquippedVehicle", reEquipVeh)
				player:SetAttribute("SelectedVehicle", reEquipVeh)
				UnlockCustomizationBindable:Fire(player, "Vehicle", reEquipVeh, true)
			elseif reEquipVest then
				grantArmorVestUnlockAndEquip(player, reEquipVest, true)
			elseif reEquipWep then
				grantWeaponUnlockAndEquip(player, reEquipWep)
			end
			MonetizationNotificationRemote:FireClient(player, {
				Kind = "GamePass",
				Key = key,
				PassKey = key,
				Title = passEntry.Title,
				Status = "AlreadyOwned",
				Success = true,
				Owned = true,
				Message = string.format("Equipped %s!", passEntry.Title),
			})
			return
		end

		if passEntry.PassId > 0 then
			local okOwns, ownsNow = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passEntry.PassId)
			end)
			if okOwns and ownsNow == true then
				applyGamePassBenefits(player, key, false)
				return
			end
			if clientAlreadyPrompted ~= true then
				pcall(function()
					MarketplaceService:PromptGamePassPurchase(player, passEntry.PassId)
				end)
			end
		elseif isStudio then
			applyGamePassBenefits(player, key, false)
		else
			-- Live server with placeholder ID <= 0: NEVER grant for free!
			notifyStoreUnavailable(player, "GamePass", key, passEntry.Title)
		end
	elseif category == "DevProduct" then
		local prodEntry = DEVPRODUCT_BY_KEY[key]
		if not prodEntry then
			return
		end

		if prodEntry.ProductId > 0 then
			if clientAlreadyPrompted ~= true then
				pcall(function()
					MarketplaceService:PromptProductPurchase(player, prodEntry.ProductId)
				end)
			end
		elseif isStudio then
			executeDevProductGrant(player, key)
		else
			-- Live server with placeholder ID <= 0: NEVER grant free Cash!
			notifyStoreUnavailable(player, "DevProduct", key, prodEntry.Title)
		end
	end
end

RequestPurchaseRemote.OnServerEvent:Connect(handlePurchaseRequest)

MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, gamePassId: number, wasPurchased: boolean)
	if not wasPurchased or not player or gamePassId <= 0 then
		return
	end
	local entry = GAMEPASS_BY_ID[gamePassId]
	if not entry then
		for _, candidate in ipairs(GAMEPASS_CATALOG) do
			if candidate.PassId == gamePassId then
				entry = candidate
				GAMEPASS_BY_ID[gamePassId] = candidate
				break
			end
		end
	end
	if entry then
		applyGamePassBenefits(player, entry.Key, false)
	end
end)

local processedPurchaseIds: { [string]: boolean } = {}
local processedPurchaseOrder: { string } = {}
local MAX_RECEIPT_CACHE = 2048

local function markReceiptProcessed(purchaseId: string)
	if purchaseId == "" or processedPurchaseIds[purchaseId] then
		return
	end
	processedPurchaseIds[purchaseId] = true
	table.insert(processedPurchaseOrder, purchaseId)
	if #processedPurchaseOrder > MAX_RECEIPT_CACHE then
		local oldest = table.remove(processedPurchaseOrder, 1)
		if oldest then
			processedPurchaseIds[oldest] = nil
		end
	end
end

MarketplaceService.ProcessReceipt = function(receiptInfo: { [string]: any }): Enum.ProductPurchaseDecision
	local purchaseId = tostring(receiptInfo.PurchaseId or "")
	if purchaseId ~= "" and processedPurchaseIds[purchaseId] == true then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end

	local userId = tonumber(receiptInfo.PlayerId)
	local productId = tonumber(receiptInfo.ProductId)
	if not userId or not productId or productId <= 0 then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local player = Players:GetPlayerByUserId(userId)
	if not player or not player.Parent then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local entry = DEVPRODUCT_BY_ID[productId]
	if not entry then
		for _, candidate in ipairs(DEVPRODUCT_CATALOG) do
			if candidate.ProductId == productId then
				entry = candidate
				DEVPRODUCT_BY_ID[productId] = candidate
				break
			end
		end
	end
	if entry then
		local ok, granted = pcall(executeDevProductGrant, player, entry.Key)
		if ok and granted == true then
			markReceiptProcessed(purchaseId)
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local avatarGrantFn = ServerStorage:FindFirstChild("GrantAvatarRobuxItemFunction")
	if avatarGrantFn and avatarGrantFn:IsA("BindableFunction") then
		local ok, granted = pcall(function()
			return avatarGrantFn:Invoke(player, productId)
		end)
		if ok and granted == true then
			markReceiptProcessed(purchaseId)
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
	end

	warn(string.format("[MonetizationService] Unhandled ProductId %d for userId %d; returning NotProcessedYet", productId, userId))
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

GetMonetizationCatalogRemote.OnServerInvoke = function(player: Player)
	local owned = ownedGamePasses[player.UserId] or {}
	local ownedCopy: { [string]: boolean } = {}
	for k, v in pairs(owned) do
		if v == true then
			ownedCopy[k] = true
		end
	end
	local passesOut = {}
	for _, entry in ipairs(GAMEPASS_CATALOG) do
		table.insert(passesOut, {
			Key = entry.Key,
			PassId = entry.PassId,
			Title = entry.Title,
			PriceRobux = entry.PriceRobux,
			Description = entry.Description,
			IconText = entry.IconText,
			AccentColor = entry.AccentColor,
			Owned = owned[entry.Key] == true,
			Available = RunService:IsStudio() or entry.PassId > 0,
		})
	end

	local productsOut = {}
	for _, entry in ipairs(DEVPRODUCT_CATALOG) do
		table.insert(productsOut, {
			Key = entry.Key,
			ProductId = entry.ProductId,
			Title = entry.Title,
			PriceRobux = entry.PriceRobux,
			Description = entry.Description,
			IconText = entry.IconText,
			AccentColor = entry.AccentColor,
			Available = RunService:IsStudio() or entry.ProductId > 0,
		})
	end

	return {
		IsStudioSandbox = RunService:IsStudio(),
		Unlocked = isMonetizationUnlocked(player),
		UnlockedAt = tonumber(player:GetAttribute("MonetizationUnlockedAt")) or 0,
		OwnedPasses = ownedCopy,
		GamePasses = passesOut,
		DevProducts = productsOut,
	}
end

--------------------------------------------------------------------------------
-- Player Initialization & Runtime Perk Enforcement Loop
--------------------------------------------------------------------------------
local function onPlayerAdded(player: Player)
	ownedGamePasses[player.UserId] = {}
	overdriveEndTime[player.UserId] = 0
	lastHeatProgress[player.UserId] = 0
	player:SetAttribute("MonetizationUnlockedAt", os.time() + MONETIZATION_UNLOCK_DELAY_SEC)

	local isExperienceCreator = (player.UserId > 0 and player.UserId == game.CreatorId)
	for _, entry in ipairs(GAMEPASS_CATALOG) do
		player:SetAttribute("Pass_" .. entry.Key, false)
		if entry.PassId > 0 and not isExperienceCreator then
			task.spawn(function()
				local ok, owns = pcall(function()
					return MarketplaceService:UserOwnsGamePassAsync(player.UserId, entry.PassId)
				end)
				if ok and owns and player.Parent then
					applyGamePassBenefits(player, entry.Key, true)
				end
			end)
		end
	end

	recomputePlayerMultipliers(player)

	for _, attrName in ipairs({ "ShopMagnetMultiplier", "Upgrade_BountyMagnet", "BountyMagnetLevel", "Upgrade_Magnet", "MagnetLevel" }) do
		player:GetAttributeChangedSignal(attrName):Connect(function()
			recomputePlayerMultipliers(player)
		end)
	end

	for _, shieldAttr in ipairs({ "DataLoaded", "DefenderShieldLevel", "ShieldCoreLevel" }) do
		player:GetAttributeChangedSignal(shieldAttr):Connect(function()
			local owned = ownedGamePasses[player.UserId]
			if owned and owned["HeatShieldScanner"] then
				task.defer(function()
					if not player.Parent then
						return
					end
					local lvl = math.clamp(math.floor(tonumber(player:GetAttribute("DefenderShieldLevel")) or 1), 1, 20)
					local targetMax = 100 + (lvl - 1) * 25 + 50
					local curMax = tonumber(player:GetAttribute("DefenderMaxShield")) or 100
					if curMax < targetMax then
						local delta = targetMax - curMax
						local curShield = tonumber(player:GetAttribute("DefenderShield")) or curMax
						player:SetAttribute("DefenderMaxShield", targetMax)
						player:SetAttribute("DefenderShield", math.clamp(curShield + delta, 0, targetMax))
					end
				end)
			end
		end)
	end

	player:GetAttributeChangedSignal("HeatProgress"):Connect(function()
		if isAdjustingHeat[player.UserId] then
			return
		end
		local currentHeat = tonumber(player:GetAttribute("HeatProgress")) or 0
		local prevHeat = lastHeatProgress[player.UserId] or 0
		local owned = ownedGamePasses[player.UserId]
		if owned and owned["HeatShieldScanner"] and currentHeat > prevHeat then
			local delta = currentHeat - prevHeat
			isAdjustingHeat[player.UserId] = true
			local dampened = prevHeat + (delta * 0.5)
			player:SetAttribute("HeatProgress", dampened)
			lastHeatProgress[player.UserId] = dampened
			isAdjustingHeat[player.UserId] = false
		else
			lastHeatProgress[player.UserId] = currentHeat
		end
	end)

	player:GetAttributeChangedSignal("ComboCount"):Connect(function()
		local owned = ownedGamePasses[player.UserId]
		local chain = tonumber(player:GetAttribute("ComboCount")) or 0
		if owned and owned["MegaMagnetPass"] and chain > 0 then
			player:SetAttribute("ComboMaxTime", 8.0)
			local currentTimer = tonumber(player:GetAttribute("ComboTimer")) or 0
			if currentTimer > 3.8 and currentTimer <= 4.1 then
				player:SetAttribute("ComboTimer", 8.0)
			end
		end
	end)
end

local function onPlayerRemoving(player: Player)
	ownedGamePasses[player.UserId] = nil
	overdriveEndTime[player.UserId] = nil
	lastHeatProgress[player.UserId] = nil
	isAdjustingHeat[player.UserId] = nil
end

for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, player)
end
Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)

task.spawn(function()
	while true do
		task.wait(0.5)
		local now = os.clock()
		for _, player in ipairs(Players:GetPlayers()) do
			local userId = player.UserId
			local owned = ownedGamePasses[userId]

			if owned and owned["UnlimitedNitro"] then
				local maxNitro = math.max(100, tonumber(player:GetAttribute("MaxNitroFuel")) or 100)
				if (tonumber(player:GetAttribute("NitroFuel")) or 0) < maxNitro then
					player:SetAttribute("NitroFuel", maxNitro)
				end
			end

			local endAt = overdriveEndTime[userId] or 0
			if endAt > 0 then
				if now < endAt then
					player:SetAttribute("OverdriveRemaining", math.ceil(endAt - now))
				else
					overdriveEndTime[userId] = 0
					player:SetAttribute("OverdriveRemaining", 0)
					recomputePlayerMultipliers(player)
				end
			end
		end
	end
end)

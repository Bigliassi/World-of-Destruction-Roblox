--!strict
--[[
	ChaosAndEconomyService.script.luau
	World of Destruction (Roblox)

	Wave 2 Calibrated Destruction Economy, Mystery Loot Drops, Unbanked Police Heat Bounty Pot
	& Skill-Earned 2x GOLDEN OVERDRIVE:

	1. Anti-Hyper-Inflation Calibrated Economy:
	   - Combo Multiplier capped cleanly at 5.0x (1.0x -> 1.5x -> 2.0x -> 2.5x -> 3.5x -> 5.0x at 25+ hits).
	   - Direct wallet multiplier (`Combo * ShopMagnet * Overdrive * VIP * AvatarPerk`) capped at 12.0x MAX.
	   - `+15%` Combo Finish Bank Bonus computed strictly from unmultiplied base combo pot and capped
	     cleanly (`<= $1,200` early, scaling gently with vehicle Smash Tier).
	   - Strictly server-authoritative destruction payouts via `ServerStorage.ServerEvents.DestructionOccurred`.

	2. Variable-Reward Dopamine Hook (Kid-Safe Mystery Supply Drops & Critical Jackpot Smashes):
	   - Critical Jackpot Smash (12% base chance, +20% = 32% with `LootMagnetPulse` passive gadget):
	     rolls `CRITICAL SMASH! (3x)` or `JACKPOT BREAK! (5x)`.
	   - Physical Mystery Supply Drops (`Workspace.IronhavenLootDrops`): spawned every 8-12 smashes,
	     and 100% guaranteed when wrecking a Patrol Cruiser or toppling a District Mega-Tower!
	     Auto-magnetizes from 38 studs with `LootMagnetPulse` (14-stud drive-over pickup otherwise):
	       * 60%: Bonus Cash Bundle (+$150 to +$1,800 scaled by Smash Tier)
	       * 25%: Instant +40% Overdrive Surge
	       * 15%: `RARE VAULT JACKPOT` (+$600 to +$4,500 + 200 XP + golden shockwave!)

	3. Crystal-Clear Police Purpose -- "UNBANKED HEAT BOUNTY POT":
	   - At 1..5 Star Wanted Heat (`HeatBountyMultiplier` = 1.25x..3.5x), the extra Heat Bonus portion of
	     every smash + `+$350..$1,200` Patrol Takedown Bounty accumulates in `UnbankedBounty`.
	   - Players BANK 100% of `UnbankedBounty` into permanent `Cash` by:
	       (a) Driving through ANY Pit-Stop / Repair Arch (`GaragePad`), OR
	       (b) Outrunning / Evading Patrol (`WantedLevel` drops to 0)!
	   - Getting `BUSTED!` forfeits `UnbankedBounty` (resets to 0) + tiny `$100` tow fee.
]]

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

--------------------------------------------------------------------------------
-- Constants & Calibrated Wave 2 Tuning
--------------------------------------------------------------------------------
local COMBO_BASE_WINDOW = 4.2 -- seconds before an active combo finishes & banks +15% bonus
local COMBO_BONUS_RATE = 0.15 -- +15% bonus computed strictly on unmultiplied base combo pot
local MAX_COMBINED_WALLET_MULT = 12.0 -- hard cap on direct wallet multiplier
local OVERDRIVE_DURATION = 15.0 -- 15 seconds of 2x GOLDEN OVERDRIVE
local STUNT_COOLDOWN = 1.5 -- minimum interval between verified vehicle stunts
local TAKEDOWN_DEBOUNCE = 0.25 -- prevents duplicate cop takedown payouts
local BUSTED_DEBOUNCE = 0.35 -- prevents duplicate busted tow fines
local BANK_PAD_COOLDOWN = 1.5 -- debounce on Pit-Stop Arch bounty banking

-- Calibrated Combo Multiplier Tiers (Capped cleanly at 5.0x at 25+ hits!)
local MULTIPLIER_TIERS = {
	{ MinChain = 25, Multiplier = 5.0, IsMaxChain = true, Label = "5.0x MAX COMBO!" },
	{ MinChain = 18, Multiplier = 3.5, IsMaxChain = false, Label = "3.5x MAYHEM!" },
	{ MinChain = 11, Multiplier = 2.5, IsMaxChain = false, Label = "2.5x RAMPAGE!" },
	{ MinChain = 6, Multiplier = 2.0, IsMaxChain = false, Label = "2.0x DESTRUCTION!" },
	{ MinChain = 3, Multiplier = 1.5, IsMaxChain = false, Label = "1.5x COMBO!" },
	{ MinChain = 0, Multiplier = 1.0, IsMaxChain = false, Label = "1.0x" },
}

-- Wanted Heat Bounty Pot Multipliers (extra portion above 1.0x routes into UnbankedBounty!)
local WANTED_BOUNTY_MULTIPLIER: { [number]: number } = {
	[0] = 1.00,
	[1] = 1.25,
	[2] = 1.50,
	[3] = 2.00,
	[4] = 2.75,
	[5] = 3.50,
}

local SHOP_MAGNET_TABLE = { 1.00, 1.08, 1.16, 1.24, 1.32, 1.40, 1.48, 1.56, 1.64, 1.72 }

-- Mystery Supply Drop / Wave 11 Alien Energy Core Drop Constants
local MAX_LIVE_LOOT_DROPS = 18
local LOOT_DROP_LIFETIME = 22.0
local LOOT_BASE_PICKUP_RADIUS = 14.0
local LOOT_MAGNET_PULL_RADIUS = 38.0
local LOOT_ALIEN_CORE_REWARD = 2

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

local serverEventsFolder = ensureFolder(ServerStorage, "ServerEvents")
local legacyEventsFolder = ensureFolder(ServerStorage, "Events")
local remotesFolder = ensureFolder(ReplicatedStorage, "Remotes")

-- Clean & initialize Workspace.IronhavenLootDrops
local existingDrops = Workspace:FindFirstChild("IronhavenLootDrops")
if existingDrops then
	existingDrops:Destroy()
end
local LootDropsFolder = Instance.new("Folder")
LootDropsFolder.Name = "IronhavenLootDrops"
LootDropsFolder.Parent = Workspace
Workspace:SetAttribute("EconomyHandlesCoinBurst", true)

-- Single Canonical Server Bindables
local VerifiedDestructionBindable = ensureBindableEvent(serverEventsFolder, "DestructionOccurred")
local MechanicTriggeredBindable = ensureBindableEvent(serverEventsFolder, "MechanicTriggered")
local SpeedShopTriggeredBindable = ensureBindableEvent(serverEventsFolder, "SpeedShopTriggered")
local BankHeatBountyBindable = ensureBindableEvent(ServerStorage, "BankHeatBountyEvent")
local FolderBankHeatBountyBindable = ensureBindableEvent(serverEventsFolder, "BankHeatBountyEvent")
local LegacyBankHeatBountyBindable = ensureBindableEvent(legacyEventsFolder, "BankHeatBountyEvent")
local StuntBindable = ensureBindableEvent(ServerStorage, "StuntEvent")
local PoliceTakedownBindable = ensureBindableEvent(ServerStorage, "PoliceTakedownEvent")
local PlayerBustedBindable = ensureBindableEvent(ServerStorage, "PlayerBustedEvent")
local PoliceEvadedBindable = ensureBindableEvent(ServerStorage, "PoliceEvadedEvent")
local AddCashBindable = ensureBindableEvent(ServerStorage, "AddCashEvent")
local FolderAddCashBindable = ensureBindableEvent(legacyEventsFolder, "AddCashEvent")
local SpendCashFunction = ensureBindableFunction(ServerStorage, "SpendCashFunction")
local AddHeatBindable = ensureBindableEvent(ServerStorage, "AddHeatEvent")
local ClearHeatBindable = ensureBindableEvent(ServerStorage, "ClearHeatEvent")
local UpdatePlayerDataBindable = ensureBindableEvent(ServerStorage, "UpdatePlayerDataEvent")
local AwardXPBindable = ensureBindableEvent(ServerStorage, "AwardXPEvent")

-- ReplicatedStorage Remotes
local ReportStuntRemote = ensureRemoteEvent(remotesFolder, "ReportStunt")
local StyleCalloutRemote = ensureRemoteEvent(remotesFolder, "StyleCallout")
local ComboUpdatedRemote = ensureRemoteEvent(remotesFolder, "ComboUpdated")
local ComboCompletedRemote = ensureRemoteEvent(remotesFolder, "ComboCompleted")
local OverdriveStateChangedRemote = ensureRemoteEvent(remotesFolder, "OverdriveStateChanged")
local WalletUpdatedRemote = ensureRemoteEvent(remotesFolder, "WalletUpdated")
local BossUpdateRemote = ensureRemoteEvent(remotesFolder, "BossUpdate")
local ReportBossImpactRemote = ensureRemoteEvent(remotesFolder, "ReportBossImpact")
local NotificationRemote = ensureRemoteEvent(remotesFolder, "Notification")
local ExplosionRemote = ensureRemoteEvent(remotesFolder, "ExplosionEffect")
local SpawnCoinBurstFXRemote = ensureRemoteEvent(remotesFolder, "SpawnCoinBurstFX")

local RootStyleCalloutRemote = ensureRemoteEvent(ReplicatedStorage, "StyleCalloutEvent")

--------------------------------------------------------------------------------
-- GameConfig Vehicle Unlock Ladder Lookup
--------------------------------------------------------------------------------
local GameConfig: any = (function()
	local ok, mod = pcall(function()
		return require(ReplicatedStorage:WaitForChild("Shared", 10):WaitForChild("GameConfig", 10))
	end)
	return if ok and type(mod) == "table" then mod else nil
end)()

export type VehicleUnlockMilestone = {
	Id: string,
	DisplayName: string,
	Tier: string,
	UnlockCost: number,
}

local function buildVehicleUnlockLadder(): { VehicleUnlockMilestone }
	local ladder: { VehicleUnlockMilestone } = {}
	if GameConfig and type(GameConfig.VehicleOrder) == "table" and type(GameConfig.Vehicles) == "table" then
		for _, vehId in ipairs(GameConfig.VehicleOrder) do
			local spec = GameConfig.Vehicles[vehId]
			if type(spec) == "table" then
				local price = tonumber(spec.Price or spec.Cost or spec.UnlockCost) or 0
				if price > 0 then
					table.insert(ladder, {
						Id = tostring(spec.Id or vehId),
						DisplayName = tostring(spec.DisplayName or spec.Name or vehId),
						Tier = "T" .. tostring(spec.SmashTier or spec.BaseSmashTier or spec.Tier or 1),
						UnlockCost = price,
					})
				end
			end
		end
	elseif GameConfig and type(GameConfig.VehicleLadder) == "table" and #GameConfig.VehicleLadder > 0 then
		for _, entry in ipairs(GameConfig.VehicleLadder) do
			local price = tonumber(entry.Price or entry.Cost or entry.UnlockCost) or 0
			if price > 0 then
				table.insert(ladder, {
					Id = tostring(entry.Id),
					DisplayName = tostring(entry.DisplayName or entry.Name or entry.Id),
					Tier = "T" .. tostring(entry.SmashTier or entry.BaseSmashTier or 1),
					UnlockCost = price,
				})
			end
		end
	end
	if #ladder == 0 then
		ladder = {
			{ Id = "Sedan", DisplayName = "Street Bruiser V6", Tier = "T2", UnlockCost = 650 },
			{ Id = "Muscle", DisplayName = "Tempest V8 Muscle", Tier = "T2", UnlockCost = 2200 },
			{ Id = "Rally", DisplayName = "Frostbite AWD Rally", Tier = "T2", UnlockCost = 5000 },
			{ Id = "SUV", DisplayName = "Sentinel 4x4 Armored", Tier = "T3", UnlockCost = 10000 },
			{ Id = "Pickup", DisplayName = "Ranch Rammer 4x4", Tier = "T3", UnlockCost = 16000 },
			{ Id = "Sports", DisplayName = "Apex GT Supercar", Tier = "T3", UnlockCost = 25000 },
			{ Id = "MonsterTruck", DisplayName = "Crusher XL Monster", Tier = "T4", UnlockCost = 55000 },
			{ Id = "Bulldozer", DisplayName = "Goliath Tracked Dozer", Tier = "T5", UnlockCost = 165000 },
		}
	end
	return ladder
end

local VEHICLE_UNLOCK_LADDER: { VehicleUnlockMilestone } = buildVehicleUnlockLadder()

--------------------------------------------------------------------------------
-- Per-Player Runtime State
--------------------------------------------------------------------------------
type PlayerChaosState = {
	ComboCount: number,
	ComboMultiplier: number,
	ComboTimer: number,
	UnbankedComboCash: number,
	ComboBasePot: number,
	CurrentStreakName: string,
	UnbankedBounty: number,
	OverdriveCharge: number,
	OverdriveActive: boolean,
	OverdriveRemaining: number,
	SmashesUntilLootDrop: number,
	LastCritCalloutAt: number,
	LastStuntAt: number,
	LastTakedownAt: number,
	LastBustedAt: number,
	LastBossHitAt: number,
	LastBountyBankAt: number,
}

local playerStates: { [number]: PlayerChaosState } = {}

--------------------------------------------------------------------------------
-- Multiplier & Unlock Ladder Helpers (Popup Spam Silenced -- Visual Coins & HUD Meters Only!)
--------------------------------------------------------------------------------
local _ = NotificationRemote
local _ = StyleCalloutRemote
local _ = RootStyleCalloutRemote

local function hasLootMagnetPulse(player: Player): boolean
	return tostring(player:GetAttribute("EquippedPassiveGadget") or player:GetAttribute("EquippedPassiveMod") or "") == "LootMagnetPulse"
end

local function isVehicleOwnedByPlayer(player: Player, vehicleId: string): boolean
	if player:GetAttribute("Unlocked_" .. vehicleId) == true or player:GetAttribute("Owned_" .. vehicleId) == true then
		return true
	end
	local eq = tostring(player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle") or "")
	if string.lower(eq) == string.lower(vehicleId) then
		return true
	end
	local ownedJson = tostring(player:GetAttribute("OwnedVehicles") or player:GetAttribute("UnlockedVehicles") or "")
	if ownedJson ~= "" then
		local lowerOwned = string.lower(ownedJson)
		local lowerId = string.lower(vehicleId)
		if string.find(lowerOwned, '"' .. lowerId .. '"', 1, true) ~= nil
			or string.find("," .. lowerOwned .. ",", "," .. lowerId .. ",", 1, true) ~= nil
		then
			return true
		end
	end
	return false
end

local function updateNextVehicleUnlockAttributes(player: Player)
	local cash = math.max(0, tonumber(player:GetAttribute("Cash")) or 0)

	local targetVehicle: VehicleUnlockMilestone? = nil
	for _, milestone in ipairs(VEHICLE_UNLOCK_LADDER) do
		if not isVehicleOwnedByPlayer(player, milestone.Id) then
			targetVehicle = milestone
			break
		end
	end

	if not targetVehicle then
		local lastMilestone = VEHICLE_UNLOCK_LADDER[#VEHICLE_UNLOCK_LADDER]
		player:SetAttribute("NextUnlockVehicleId", lastMilestone.Id)
		player:SetAttribute("NextUnlockVehicleName", lastMilestone.DisplayName .. " (MAXED!)")
		player:SetAttribute("NextUnlockVehicleCost", lastMilestone.UnlockCost)
		player:SetAttribute("NextUnlockVehicleTier", lastMilestone.Tier)
		player:SetAttribute("NextUnlockProgressRatio", 1.0)
		player:SetAttribute("CanAffordNextVehicle", cash >= lastMilestone.UnlockCost)
		return
	end

	local canAfford = cash >= targetVehicle.UnlockCost
	local progressRatio = if canAfford then 1.0 else math.clamp(cash / math.max(1, targetVehicle.UnlockCost), 0, 1)

	player:SetAttribute("NextUnlockVehicleId", targetVehicle.Id)
	player:SetAttribute("NextUnlockVehicleName", targetVehicle.DisplayName)
	player:SetAttribute("NextUnlockVehicleCost", targetVehicle.UnlockCost)
	player:SetAttribute("NextUnlockVehicleTier", targetVehicle.Tier)
	player:SetAttribute("NextUnlockProgressRatio", tonumber(string.format("%.3f", progressRatio)))
	player:SetAttribute("CanAffordNextVehicle", canAfford)
end

local function getComboWindowForPlayer(player: Player): number
	local attrWindow = tonumber(player:GetAttribute("ComboMaxTime"))
	if attrWindow and attrWindow >= COMBO_BASE_WINDOW then
		return math.clamp(attrWindow, 3.5, 8.0)
	end
	if player:GetAttribute("Pass_MegaMagnetPass") == true or player:GetAttribute("MegaMagnetPass") == true then
		return 7.0
	end
	return COMBO_BASE_WINDOW
end

local function getShopMagnetMultiplier(player: Player): number
	local shopMult = tonumber(player:GetAttribute("ShopMagnetMultiplier"))
	if not shopMult or shopMult < 1.0 then
		local magnetLvl = tonumber(
			player:GetAttribute("Upgrade_BountyMagnet")
			or player:GetAttribute("BountyMagnetLevel")
			or player:GetAttribute("Upgrade_Magnet")
			or player:GetAttribute("Upgrade_CashMagnet")
			or player:GetAttribute("MagnetLevel")
		) or 1
		shopMult = SHOP_MAGNET_TABLE[math.clamp(math.floor(magnetLvl), 1, #SHOP_MAGNET_TABLE)] or 1.0
	end
	shopMult = math.clamp(shopMult, 1.0, 1.75)
	if player:GetAttribute("Pass_MegaMagnetPass") == true or player:GetAttribute("MegaMagnetPass") == true then
		shopMult += 0.25
	end
	return math.min(2.0, shopMult)
end

local function getHeatBountyMultiplier(player: Player): number
	local explicit = tonumber(player:GetAttribute("HeatBountyMultiplier"))
	if explicit and explicit >= 1.0 then
		return math.clamp(explicit, 1.0, 3.5)
	end
	local stars = math.clamp(math.floor(tonumber(player:GetAttribute("WantedLevel") or player:GetAttribute("HeatStars")) or 0), 0, 5)
	return WANTED_BOUNTY_MULTIPLIER[stars] or 1.0
end

local function getVIPCashMultiplier(player: Player): number
	local isVip = (player:GetAttribute("Pass_VIP2xCash") == true) or (player:GetAttribute("VIP2xCash") == true)
	local storeOverdrive = player:GetAttribute("OverdriveBoostActive") == true
	local mult = if isVip then 2.0 else 1.0
	if storeOverdrive then
		mult *= 1.35
	end
	return mult
end

local function getAvatarPerkCashMultiplier(player: Player): number
	return math.clamp(tonumber(player:GetAttribute("AvatarPerkCashMult")) or 1.0, 1.0, 1.35)
end

-- Direct wallet multiplier (Heat bonus is routed into UnbankedBounty instead of direct wallet!)
-- Strictly capped at 12.0x MAX so 5-minute hyper-inflation is mathematically impossible!
local function computeDirectWalletScalar(player: Player, state: PlayerChaosState): number
	local comboMult = math.min(5.0, state.ComboMultiplier)
	local shopMagnetMult = getShopMagnetMultiplier(player)
	local overdriveMult = if state.OverdriveActive then 2.0 else 1.0
	local vipCashMult = getVIPCashMultiplier(player)
	local avatarPerkCashMult = getAvatarPerkCashMultiplier(player)
	local combined = comboMult * shopMagnetMult * overdriveMult * vipCashMult * avatarPerkCashMult
	return math.min(MAX_COMBINED_WALLET_MULT, combined)
end

local function computeMultiplierTier(chain: number): (number, boolean, string)
	for _, tier in ipairs(MULTIPLIER_TIERS) do
		if chain >= tier.MinChain then
			return tier.Multiplier, tier.IsMaxChain, tier.Label
		end
	end
	return 1.0, false, "1.0x"
end

--------------------------------------------------------------------------------
-- Leaderstats & Attributes Setup
--------------------------------------------------------------------------------
local function ensurePlayerSetup(player: Player): Folder
	local ls = player:FindFirstChild("leaderstats")
	if not (ls and ls:IsA("Folder")) then
		ls = Instance.new("Folder")
		ls.Name = "leaderstats"
		ls.Parent = player
	end

	local function ensureIntValue(name: string, defaultValue: number): IntValue
		local existing = ls:FindFirstChild(name)
		if existing and existing:IsA("IntValue") then
			return existing
		end
		local iv = Instance.new("IntValue")
		iv.Name = name
		iv.Value = defaultValue
		iv.Parent = ls
		return iv
	end

	local attrCash = tonumber(player:GetAttribute("Cash"))
	local initialCash = if attrCash ~= nil then attrCash else 250
	local initialChaos = tonumber(player:GetAttribute("ChaosScore")) or 0
	local initialMaxCombo = tonumber(player:GetAttribute("MaxCombo")) or 0
	local initialHeat = tonumber(player:GetAttribute("HeatStars")) or 0

	ensureIntValue("Cash", initialCash)
	ensureIntValue("ChaosScore", initialChaos)
	ensureIntValue("MaxCombo", initialMaxCombo)
	ensureIntValue("HeatLevel", initialHeat)

	if player:GetAttribute("Cash") == nil then
		player:SetAttribute("Cash", initialCash)
	end
	if player:GetAttribute("ChaosScore") == nil then
		player:SetAttribute("ChaosScore", initialChaos)
	end
	if player:GetAttribute("MaxCombo") == nil then
		player:SetAttribute("MaxCombo", initialMaxCombo)
	end

	player:SetAttribute("ComboCount", 0)
	player:SetAttribute("ComboMultiplier", 1)
	player:SetAttribute("ComboTimer", 0)
	player:SetAttribute("ComboTimerRatio", 0)
	player:SetAttribute("ComboMaxTime", getComboWindowForPlayer(player))
	player:SetAttribute("CurrentStreakName", "")
	player:SetAttribute("UnbankedComboCash", 0)
	player:SetAttribute("UnbankedBounty", 0)
	player:SetAttribute("HeatBountyMultiplier", 1.0)

	player:SetAttribute("OverdriveCharge", 0)
	player:SetAttribute("OverdriveActive", false)
	player:SetAttribute("OverdriveRemaining", 0)

	if player:GetAttribute("HeatStars") == nil then
		player:SetAttribute("HeatStars", 0)
	end
	if player:GetAttribute("WantedLevel") == nil then
		player:SetAttribute("WantedLevel", 0)
	end
	if player:GetAttribute("HeatProgress") == nil then
		player:SetAttribute("HeatProgress", 0)
	end

	updateNextVehicleUnlockAttributes(player)

	-- Ensure AlienCores & Shield attributes exist if no sibling service initialized an alias first
	task.delay(0.5, function()
		if not player.Parent then
			return
		end
		if
			player:GetAttribute("AlienCores") == nil
			and player:GetAttribute("AlienEnergyCores") == nil
			and player:GetAttribute("EnergyCores") == nil
			and player:GetAttribute("Cores") == nil
		then
			player:SetAttribute("AlienCores", 0)
		end
		if
			player:GetAttribute("Shield") == nil
			and player:GetAttribute("DefenderShield") == nil
			and player:GetAttribute("PlayerShield") == nil
		then
			if player:GetAttribute("MaxShield") == nil then
				player:SetAttribute("MaxShield", 100)
			end
			player:SetAttribute("Shield", tonumber(player:GetAttribute("MaxShield")) or 100)
		end
	end)

	return ls
end

--------------------------------------------------------------------------------
-- Economy Helpers (Cash, ChaosScore & Unbanked Police Heat Bounty Pot)
--------------------------------------------------------------------------------
local function addCash(player: Player, amount: number, reason: string?): number
	local delta = math.floor(amount)
	if delta <= 0 then
		return tonumber(player:GetAttribute("Cash")) or 0
	end

	local current = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
	local newCash = current + delta
	player:SetAttribute("Cash", newCash)

	local ls = player:FindFirstChild("leaderstats")
	if ls then
		local cashVal = ls:FindFirstChild("Cash") :: IntValue?
		if cashVal then
			cashVal.Value = newCash
		end
	end

	updateNextVehicleUnlockAttributes(player)
	WalletUpdatedRemote:FireClient(player, newCash, delta, reason or "Destruction")
	return newCash
end

local function debitCash(player: Player, amount: number, reason: string?): boolean
	local cost = math.floor(amount)
	if cost <= 0 then
		return true
	end
	local current = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
	if current < cost then
		return false
	end

	local newCash = current - cost
	player:SetAttribute("Cash", newCash)

	local ls = player:FindFirstChild("leaderstats")
	if ls then
		local cashVal = ls:FindFirstChild("Cash") :: IntValue?
		if cashVal then
			cashVal.Value = newCash
		end
	end

	updateNextVehicleUnlockAttributes(player)
	WalletUpdatedRemote:FireClient(player, newCash, -cost, reason or "Purchase")
	return true
end

local function addChaosScore(player: Player, points: number)
	local delta = math.floor(points)
	if delta <= 0 then
		return
	end
	local current = math.max(0, math.floor(tonumber(player:GetAttribute("ChaosScore")) or 0))
	local newScore = current + delta
	player:SetAttribute("ChaosScore", newScore)

	local highScore = math.max(0, math.floor(tonumber(player:GetAttribute("HighScore")) or 0))
	if newScore > highScore then
		player:SetAttribute("HighScore", newScore)
	end

	local ls = player:FindFirstChild("leaderstats")
	if ls then
		local chaosVal = ls:FindFirstChild("ChaosScore") :: IntValue?
		if chaosVal then
			chaosVal.Value = newScore
		end
	end
end

local function addUnbankedHeatBounty(player: Player, state: PlayerChaosState, bonusAmount: number)
	local delta = math.floor(bonusAmount)
	if delta <= 0 then
		return
	end
	-- Cap unbanked pot at $25,000 per chase so stakes are thrilling without runaway inflation
	state.UnbankedBounty = math.clamp(state.UnbankedBounty + delta, 0, 25000)
	player:SetAttribute("UnbankedBounty", state.UnbankedBounty)
end

local function getPlayerBurstPosition(player: Player): Vector3?
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and hum.SeatPart then
		return hum.SeatPart.Position
	end
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		return hrp.Position
	end
	local vehiclesFolder = Workspace:FindFirstChild("Vehicles")
	if vehiclesFolder then
		for _, child in ipairs(vehiclesFolder:GetChildren()) do
			if child:IsA("Model") and tonumber(child:GetAttribute("OwnerUserId")) == player.UserId then
				local pp = child.PrimaryPart or child:FindFirstChildWhichIsA("BasePart")
				if pp then
					return pp.Position
				end
			end
		end
	end
	return nil
end

local function fireCoinBurstFX(player: Player, impactPos: Vector3?, cashEarned: number, isCrit: boolean, forcedCount: number?)
	if cashEarned <= 0 then
		return
	end
	local burstPos = impactPos or getPlayerBurstPosition(player)
	if not burstPos then
		return
	end
	local computedCount = if forcedCount ~= nil
		then math.clamp(math.floor(forcedCount), 3, 12)
		elseif isCrit then math.clamp(math.floor(7 + math.sqrt(cashEarned) * 0.28), 8, 12)
		else math.clamp(math.floor(3 + math.sqrt(cashEarned) * 0.35), 3, 12)
	SpawnCoinBurstFXRemote:FireClient(player, burstPos, computedCount, math.floor(cashEarned), isCrit)
end

local function bankHeatBountyPot(player: Player, reasonLabel: string, extraEscapeBonus: number?)
	local state = playerStates[player.UserId]
	if not state then
		return
	end
	local isPitStopArch = string.find(string.lower(reasonLabel), "outran", 1, true) == nil
		and string.find(string.lower(reasonLabel), "evad", 1, true) == nil

	local pot = state.UnbankedBounty
	local bonus = math.max(0, math.floor(tonumber(extraEscapeBonus) or 0))
	local totalToBank = pot + bonus

	-- Driving through a Green Pit-Stop Safe-Zone Arch ALWAYS shakes off pursuing police!
	if isPitStopArch then
		local activeStars = tonumber(player:GetAttribute("WantedLevel") or player:GetAttribute("HeatStars")) or 0
		if activeStars > 0 then
			ClearHeatBindable:Fire(player, "PitStopSafeArch")
		end
	end

	if totalToBank <= 0 then
		return
	end

	local now = os.clock()
	if pot == 0 and (now - state.LastBountyBankAt) < BANK_PAD_COOLDOWN then
		return
	end
	state.LastBountyBankAt = now
	state.UnbankedBounty = 0
	player:SetAttribute("UnbankedBounty", 0)
	player:SetAttribute("LastBankedBountyAmount", totalToBank)
	player:SetAttribute("LastBankedBountyAt", now)

	addCash(player, totalToBank, "HeatBountyBanked")
	addChaosScore(player, totalToBank * 2)
	fireCoinBurstFX(player, getPlayerBurstPosition(player), totalToBank, true, 12)
end

--------------------------------------------------------------------------------
-- Deterministic Skill-Earned 2x GOLDEN OVERDRIVE Meter
--------------------------------------------------------------------------------
local function computeOverdriveChargeGain(
	requiredTier: number,
	isPartialHit: boolean,
	isVehicleWreck: boolean,
	isExplosion: boolean,
	isMegaTowerCollapse: boolean
): number
	if isMegaTowerCollapse then
		return 14
	elseif isPartialHit then
		return 5
	elseif requiredTier >= 3 then
		return 12
	elseif requiredTier == 2 or isExplosion then
		return 9
	elseif isVehicleWreck then
		return 8
	end
	return 6
end

local function addOverdriveCharge(player: Player, rawGain: number, worldPos: Vector3?, allowSurgeOverflow: boolean?)
	local state = playerStates[player.UserId]
	if not state then
		return
	end

	if state.OverdriveActive then
		if allowSurgeOverflow then
			state.OverdriveRemaining = math.min(20.0, state.OverdriveRemaining + 6.0)
			player:SetAttribute("OverdriveRemaining", tonumber(string.format("%.1f", state.OverdriveRemaining)))
			OverdriveStateChangedRemote:FireClient(player, {
				Active = true,
				Remaining = state.OverdriveRemaining,
				Charge = 0,
				Multiplier = 2.0,
			})
		end
		return
	end

	local maxStep = if allowSurgeOverflow then 100 else 14
	local gain = math.clamp(math.floor(rawGain), 5, maxStep)
	state.OverdriveCharge = math.clamp(state.OverdriveCharge + gain, 0, 100)

	if state.OverdriveCharge >= 100 then
		state.OverdriveCharge = 0
		state.OverdriveActive = true
		state.OverdriveRemaining = OVERDRIVE_DURATION

		player:SetAttribute("OverdriveCharge", 0)
		player:SetAttribute("OverdriveActive", true)
		player:SetAttribute("OverdriveRemaining", OVERDRIVE_DURATION)

		OverdriveStateChangedRemote:FireClient(player, {
			Active = true,
			Remaining = OVERDRIVE_DURATION,
			Charge = 0,
			Multiplier = 2.0,
		})
		local _ = worldPos
	else
		player:SetAttribute("OverdriveCharge", state.OverdriveCharge)
		OverdriveStateChangedRemote:FireClient(player, {
			Active = false,
			Remaining = 0,
			Charge = state.OverdriveCharge,
			Multiplier = 1.0,
		})
	end
end

--------------------------------------------------------------------------------
-- PHYSICAL MYSTERY SUPPLY DROPS (`Workspace.IronhavenLootDrops`)
--------------------------------------------------------------------------------
type ActiveLootDrop = {
	Model: Model,
	Core: BasePart,
	BasePos: Vector3,
	SpawnedAt: number,
	Variant: "GoldCrate" | "TechCore",
	Claimed: boolean,
}

local activeLootDrops: { ActiveLootDrop } = {}
local lootRayParams = RaycastParams.new()
lootRayParams.FilterType = Enum.RaycastFilterType.Exclude
lootRayParams.IgnoreWater = true

local function spawnGoldenShockwave(originPos: Vector3)
	local ring = Instance.new("Part")
	ring.Name = "VaultJackpotShockwave"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.4, 3.0, 3.0)
	ring.CFrame = CFrame.new(originPos + Vector3.new(0, 0.9, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Color = Color3.fromRGB(255, 215, 50)
	ring.Material = Enum.Material.Neon
	ring.Transparency = 0.15
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Parent = Workspace

	TweenService:Create(
		ring,
		TweenInfo.new(0.55, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{ Size = Vector3.new(0.25, 42, 42), Transparency = 1.0 }
	):Play()
	Debris:AddItem(ring, 0.6)

	if ExplosionRemote then
		ExplosionRemote:FireAllClients(originPos + Vector3.new(0, 1.5, 0), 22, "VaultJackpot")
	end
end

local function spawnMysteryLootDrop(rawPos: Vector3, forceRareVisual: boolean?)
	while #activeLootDrops >= MAX_LIVE_LOOT_DROPS do
		local oldest = table.remove(activeLootDrops, 1)
		if oldest and oldest.Model and oldest.Model.Parent then
			oldest.Model:Destroy()
		end
	end

	local exclude: { Instance } = { LootDropsFolder }
	local vehiclesFolder = Workspace:FindFirstChild("Vehicles")
	if vehiclesFolder then
		table.insert(exclude, vehiclesFolder)
	end
	lootRayParams.FilterDescendantsInstances = exclude

	local groundY = 0.4
	local hit = Workspace:Raycast(Vector3.new(rawPos.X, rawPos.Y + 18, rawPos.Z), Vector3.new(0, -45, 0), lootRayParams)
	if hit then
		groundY = hit.Position.Y
	end
	local spawnPos = Vector3.new(rawPos.X, groundY + 2.4, rawPos.Z)
	local variant: "GoldCrate" | "TechCore" = if forceRareVisual or math.random() < 0.35 then "TechCore" else "GoldCrate"

	local dropModel = Instance.new("Model")
	dropModel.Name = if variant == "TechCore" then "AlienHyperCoreDrop" else "AlienEnergyCoreDrop"
	dropModel:SetAttribute("LootVariant", variant)
	dropModel:SetAttribute("IsAlienEnergyCoreDrop", true)
	dropModel:SetAttribute("AlienCoreReward", LOOT_ALIEN_CORE_REWARD)

	local primaryColor = if variant == "TechCore" then Color3.fromRGB(55, 235, 255) else Color3.fromRGB(55, 245, 165)
	local trimColor = if variant == "TechCore" then Color3.fromRGB(75, 255, 195) else Color3.fromRGB(35, 210, 245)

	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local coreTemplate = if meshTemplates then meshTemplates:FindFirstChild("Alien_EnergyCorePickup") else nil

	local core: BasePart
	if coreTemplate and coreTemplate:IsA("BasePart") then
		local cloned = coreTemplate:Clone()
		cloned.Name = "LootCore"
		cloned.Size = if variant == "TechCore" then Vector3.new(3.3, 3.1, 1.55) else Vector3.new(2.9, 2.75, 1.38)
		if not (cloned:IsA("MeshPart") and cloned.TextureID ~= "") then
			cloned.Color = primaryColor
			cloned.Material = Enum.Material.Neon
		end
		cloned.CFrame = CFrame.new(spawnPos)
		cloned.Anchored = true
		cloned.CanCollide = false
		cloned.CanQuery = false
		cloned.CanTouch = false
		cloned.CastShadow = false
		cloned.Parent = dropModel
		core = cloned
	else
		-- Fallback glowing cyan/green crystal part when WODMeshTemplates.Alien_EnergyCorePickup is nil
		local fallbackCrystal = Instance.new("Part")
		fallbackCrystal.Name = "LootCore"
		fallbackCrystal.Size = if variant == "TechCore" then Vector3.new(2.5, 3.4, 2.5) else Vector3.new(2.2, 3.0, 2.2)
		fallbackCrystal.Shape = Enum.PartType.Ball
		fallbackCrystal.CFrame = CFrame.new(spawnPos)
		fallbackCrystal.Color = primaryColor
		fallbackCrystal.Material = Enum.Material.Neon
		fallbackCrystal.Reflectance = 0.2
		fallbackCrystal.Anchored = true
		fallbackCrystal.CanCollide = false
		fallbackCrystal.CanQuery = false
		fallbackCrystal.CanTouch = false
		fallbackCrystal.CastShadow = false
		fallbackCrystal.Parent = dropModel
		core = fallbackCrystal
	end
	dropModel.PrimaryPart = core

	local band = Instance.new("Part")
	band.Name = "LootTrimRing"
	band.Shape = Enum.PartType.Cylinder
	band.Size = Vector3.new(0.28, 3.6, 3.6)
	band.CFrame = core.CFrame * CFrame.Angles(0, 0, math.rad(90))
	band.Color = trimColor
	band.Material = Enum.Material.Neon
	band.Transparency = 0.25
	band.Anchored = false
	band.CanCollide = false
	band.CanQuery = false
	band.CanTouch = false
	band.CastShadow = false
	band.Parent = dropModel

	local w = Instance.new("WeldConstraint")
	w.Part0 = core
	w.Part1 = band
	w.Parent = band

	local glow = Instance.new("PointLight")
	glow.Color = primaryColor
	glow.Brightness = 1.8
	glow.Range = 15
	glow.Shadows = false
	glow.Parent = core

	-- No Highlight on field energy core drops: Neon LootCore + LootTrimRing + PointLight
	-- glow vividly while freeing 18 global Highlight slots under Roblox's 31-Highlight cap.
	dropModel.Parent = LootDropsFolder
	table.insert(activeLootDrops, {
		Model = dropModel,
		Core = core,
		BasePos = spawnPos,
		SpawnedAt = os.clock(),
		Variant = variant,
		Claimed = false,
	})
end

local CORE_ATTR_CANDIDATES = { "AlienCores", "AlienEnergyCores", "EnergyCores", "Cores" }
local SHIELD_ATTR_PAIRS = {
	{ Current = "Shield", Max = "MaxShield" },
	{ Current = "DefenderShield", Max = "DefenderMaxShield" },
	{ Current = "PlayerShield", Max = "PlayerMaxShield" },
	{ Current = "ShieldHP", Max = "MaxShieldHP" },
	{ Current = "EnergyShield", Max = "MaxEnergyShield" },
}

local function grantAlienEnergyCores(player: Player, deltaCores: number): number
	local gain = math.max(1, math.floor(deltaCores))
	local updatedAny = false
	local primaryNewValue = 0

	for _, attrName in ipairs(CORE_ATTR_CANDIDATES) do
		local cur = player:GetAttribute(attrName)
		if cur ~= nil then
			local nextVal = math.max(0, math.floor(tonumber(cur) or 0)) + gain
			player:SetAttribute(attrName, nextVal)
			if not updatedAny then
				primaryNewValue = nextVal
			end
			updatedAny = true
		end
	end

	if not updatedAny then
		primaryNewValue = gain
		player:SetAttribute("AlienCores", primaryNewValue)
	end

	local ls = player:FindFirstChild("leaderstats")
	if ls then
		for _, statName in ipairs(CORE_ATTR_CANDIDATES) do
			local iv = ls:FindFirstChild(statName)
			if iv and iv:IsA("IntValue") then
				iv.Value = primaryNewValue
			end
		end
	end

	UpdatePlayerDataBindable:Fire(player, {
		AlienCores = primaryNewValue,
	})
	return primaryNewValue
end

local function rechargeDefenderShield(player: Player, occupiedVehicle: Model?)
	local rechargedAnyAttr = false
	for _, pair in ipairs(SHIELD_ATTR_PAIRS) do
		local curVal = player:GetAttribute(pair.Current)
		local maxVal = player:GetAttribute(pair.Max)
		if curVal ~= nil or maxVal ~= nil then
			local cap = math.max(25, tonumber(maxVal) or 100)
			local cur = math.max(0, tonumber(curVal) or 0)
			local restore = math.max(40, math.floor(cap * 0.50))
			player:SetAttribute(pair.Current, math.min(cap, cur + restore))
			if maxVal == nil then
				player:SetAttribute(pair.Max, cap)
			end
			rechargedAnyAttr = true
		end
	end

	if not rechargedAnyAttr then
		local cap = math.max(25, tonumber(player:GetAttribute("MaxShield")) or 100)
		player:SetAttribute("MaxShield", cap)
		player:SetAttribute("Shield", cap)
	end

	local char = player.Character
	if char then
		if char:GetAttribute("Shield") ~= nil or char:GetAttribute("MaxShield") ~= nil then
			local cMax = math.max(25, tonumber(char:GetAttribute("MaxShield")) or 100)
			local cCur = math.max(0, tonumber(char:GetAttribute("Shield")) or 0)
			char:SetAttribute("Shield", math.min(cMax, cCur + math.max(40, math.floor(cMax * 0.50))))
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 and hum.MaxHealth > 0 then
			hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * 0.35)
		end
	end

	local vehMax = tonumber(player:GetAttribute("VehicleMaxHealth"))
	local vehCur = tonumber(player:GetAttribute("VehicleHealth"))
	if vehMax and vehMax > 0 and vehCur ~= nil then
		local repaired = math.min(vehMax, math.max(0, vehCur) + math.max(30, math.floor(vehMax * 0.35)))
		player:SetAttribute("VehicleHealth", repaired)
		if occupiedVehicle and occupiedVehicle.Parent then
			occupiedVehicle:SetAttribute("Health", repaired)
			if occupiedVehicle:GetAttribute("Shield") ~= nil then
				local vShieldMax = math.max(25, tonumber(occupiedVehicle:GetAttribute("MaxShield")) or 100)
				local vShieldCur = math.max(0, tonumber(occupiedVehicle:GetAttribute("Shield")) or 0)
				occupiedVehicle:SetAttribute("Shield", math.min(vShieldMax, vShieldCur + math.floor(vShieldMax * 0.50)))
			end
		end
	end
end

local function grantMysteryLootRoll(player: Player, dropPos: Vector3, occupiedVehicle: Model?)
	local smashTier = math.clamp(math.floor(tonumber(player:GetAttribute("SmashPowerTier")) or 1), 1, 6)
	local roll = math.random()

	-- Every Alien Energy Core field drop grants Coins + +2 Alien Energy Cores + Shield Recharge (0 toast spam!)
	grantAlienEnergyCores(player, LOOT_ALIEN_CORE_REWARD)
	rechargeDefenderShield(player, occupiedVehicle)

	if roll <= 0.85 then
		local minCashByTier = { 150, 260, 480, 800, 1150, 1350 }
		local maxCashByTier = { 260, 480, 820, 1250, 1650, 1800 }
		local lo = minCashByTier[smashTier] or 150
		local hi = maxCashByTier[smashTier] or 300
		local cashBundle = math.random(lo, hi)

		addCash(player, cashBundle, "AlienEnergyCorePickup")
		addChaosScore(player, cashBundle * 2)
		if roll > 0.60 then
			addOverdriveCharge(player, 40, dropPos, true)
		else
			addOverdriveCharge(player, 15, dropPos, false)
		end
		fireCoinBurstFX(player, dropPos, cashBundle, false, 9)
	else
		-- 15%: Hyper Core Surge (+$600 to +$4,500 + 200 XP + shockwave + Coins + +2 Cores + Shield Recharge!)
		local jackpotByTier = { 600, 1050, 1750, 2700, 3800, 4500 }
		local baseJackpot = jackpotByTier[smashTier] or 600
		local jackpotCash = math.clamp(math.floor(baseJackpot * (0.9 + math.random() * 0.2)), 600, 4500)

		addCash(player, jackpotCash, "HyperCoreJackpot")
		addChaosScore(player, jackpotCash * 3)
		AwardXPBindable:Fire(player, 200, "HyperCoreJackpot")
		addOverdriveCharge(player, 40, dropPos, true)
		spawnGoldenShockwave(dropPos)
		fireCoinBurstFX(player, dropPos, jackpotCash, true, 12)
	end
end

--------------------------------------------------------------------------------
-- Chaos Combo Tracker, Critical Jackpot Smashes & Style Callouts
--------------------------------------------------------------------------------
local function resolveDestructionCallout(
	objectType: string,
	isChainExplosion: boolean?,
	isVehicleWreck: boolean?,
	calloutOverride: string?,
	multiplier: number,
	overdriveActive: boolean
): string
	if type(calloutOverride) == "string" and calloutOverride ~= "" then
		return calloutOverride
	end
	if isVehicleWreck then
		return "CAR WRECKED!"
	end
	local upper = string.upper(objectType)
	if isChainExplosion or string.find(upper, "EXPLOS") or string.find(upper, "TANK") or string.find(upper, "BARREL") or string.find(upper, "GAS") then
		return "CHAIN EXPLOSION!"
	elseif string.find(upper, "HYDRANT") or string.find(upper, "WATER") or string.find(upper, "FOUNTAIN") then
		return "HYDRO BLAST!"
	elseif string.find(upper, "ROADBLOCK") or string.find(upper, "PATROL") or string.find(upper, "CRUISER") then
		return "ROADBLOCK SMASH!"
	elseif overdriveActive then
		return "2X OVERDRIVE SMASH!"
	elseif multiplier >= 5.0 then
		return "5.0x MAX COMBO!"
	else
		return "SMASH!"
	end
end

local function syncComboAttributes(player: Player, state: PlayerChaosState)
	local window = getComboWindowForPlayer(player)
	player:SetAttribute("ComboCount", state.ComboCount)
	player:SetAttribute("ComboMultiplier", state.ComboMultiplier)
	player:SetAttribute("ComboTimer", tonumber(string.format("%.2f", state.ComboTimer)))
	player:SetAttribute("ComboTimerRatio", math.clamp(state.ComboTimer / math.max(1, window), 0, 1))
	player:SetAttribute("ComboMaxTime", window)
	player:SetAttribute("CurrentStreakName", state.CurrentStreakName)
	player:SetAttribute("UnbankedComboCash", state.UnbankedComboCash)

	local maxCombo = math.max(0, math.floor(tonumber(player:GetAttribute("MaxCombo")) or 0))
	if state.ComboCount > maxCombo then
		player:SetAttribute("MaxCombo", state.ComboCount)
		local ls = player:FindFirstChild("leaderstats")
		if ls then
			local mcVal = ls:FindFirstChild("MaxCombo") :: IntValue?
			if mcVal then
				mcVal.Value = state.ComboCount
			end
		end
	end

	ComboUpdatedRemote:FireClient(player, {
		Chain = state.ComboCount,
		Hits = state.ComboCount,
		Multiplier = state.ComboMultiplier,
		ComboCash = state.UnbankedComboCash,
		TimeRemaining = state.ComboTimer,
		Window = window,
		Label = state.CurrentStreakName,
	})
end

local function registerComboAction(
	player: Player,
	baseCash: number,
	baseChaos: number,
	styleCallout: string,
	heatDelta: number,
	worldPosition: Vector3?,
	canRollCritical: boolean?
): (number, number)
	local state = playerStates[player.UserId]
	if not state then
		return 0, 0
	end

	local comboWindow = getComboWindowForPlayer(player)
	state.ComboCount += 1
	state.ComboTimer = comboWindow

	local mult, isMaxChain, _tierLabel = computeMultiplierTier(state.ComboCount)
	state.ComboMultiplier = mult

	-- Roll Critical Jackpot Smash (12% base chance, +20% = 32% with LootMagnetPulse!)
	local critMult = 1.0
	local critPrefix: string? = nil
	if canRollCritical then
		local hasMagnetGadget = hasLootMagnetPulse(player)
		local jackpotChance = if hasMagnetGadget then 0.08 else 0.03
		local critChance = if hasMagnetGadget then 0.32 else 0.12
		local r = math.random()
		if r <= jackpotChance then
			critMult = 5.0
			critPrefix = "JACKPOT BREAK! (5x)"
		elseif r <= critChance then
			critMult = 3.0
			critPrefix = "CRITICAL SMASH! (3x)"
		end
	end

	local finalCallout = styleCallout
	if critPrefix and (os.clock() - state.LastCritCalloutAt >= 0.35) then
		state.LastCritCalloutAt = os.clock()
		finalCallout = critPrefix
	elseif isMaxChain and state.ComboCount == 25 then
		finalCallout = "5.0x MAX COMBO!"
	end
	state.CurrentStreakName = finalCallout

	local directWalletScalar = computeDirectWalletScalar(player, state)
	local awardedCash = math.max(1, math.floor(baseCash * directWalletScalar * critMult))
	local awardedChaos = math.max(5, math.floor(baseChaos * directWalletScalar * critMult))

	-- Direct wallet deposit (without Heat multiplier; Heat bonus routes into UnbankedBounty!)
	addCash(player, awardedCash, finalCallout)
	addChaosScore(player, awardedChaos)
	state.UnbankedComboCash += awardedCash
	state.ComboBasePot += baseCash

	-- 3D Flying Magnet Gold Coins bursting out of every smashed prop, vehicle, or vault!
	if worldPosition then
		fireCoinBurstFX(player, worldPosition, awardedCash, critMult > 1.0)
	end

	-- Route Wanted Heat bonus portion into UnbankedBounty Pot when WantedLevel >= 1 Star!
	local heatBountyMult = getHeatBountyMultiplier(player)
	if heatBountyMult > 1.0 then
		local heatBonusPortion = math.max(4, math.floor(baseCash * math.min(state.ComboMultiplier, 2.5) * (heatBountyMult - 1.0)))
		addUnbankedHeatBounty(player, state, heatBonusPortion)
	end

	syncComboAttributes(player, state)

	if heatDelta > 0 then
		AddHeatBindable:Fire(player, heatDelta, finalCallout, worldPosition)
	end

	return awardedCash, awardedChaos
end

local function finishAndBankCombo(player: Player, state: PlayerChaosState)
	local completedChain = state.ComboCount
	local comboEarned = state.UnbankedComboCash
	local basePot = state.ComboBasePot

	-- +15% Combo Finish Bank Bonus computed strictly from unmultiplied basePot & capped by Smash Tier!
	local bankedBonus = 0
	if completedChain >= 3 and basePot > 0 then
		local smashTier = math.clamp(math.floor(tonumber(player:GetAttribute("SmashPowerTier")) or 1), 1, 6)
		local tierBonusCap = math.min(1200, 320 + (smashTier - 1) * 220)
		local chainScale = math.min(2.2, 1.0 + completedChain * 0.04)
		local rawBonus = math.floor(basePot * COMBO_BONUS_RATE * chainScale)
		bankedBonus = math.clamp(rawBonus, 15, tierBonusCap)
		addCash(player, bankedBonus, "ComboBankBonus")
		addChaosScore(player, bankedBonus * 2)
	end

	state.ComboCount = 0
	state.ComboMultiplier = 1
	state.ComboTimer = 0
	state.UnbankedComboCash = 0
	state.ComboBasePot = 0
	state.CurrentStreakName = ""
	syncComboAttributes(player, state)

	if completedChain >= 2 then
		ComboCompletedRemote:FireClient(player, {
			CompletedChain = completedChain,
			BankedBonusCash = bankedBonus,
			TotalComboCash = comboEarned + bankedBonus,
		})
	end
end

--------------------------------------------------------------------------------
-- Repeatable Foundry / Derby Avenue Boss Target (Ironclad Goliath Juggernaut)
--------------------------------------------------------------------------------
local BOSS_MAX_HEALTH = 1200
local BOSS_PATROL_CENTER_Z = 360
local BOSS_PATROL_SPAN_Z = 95
local activeBossModel: Model? = nil
local activeBossHull: BasePart? = nil
local activeBossBillboard: BillboardGui? = nil
local activeBossHpFill: Frame? = nil
local activeBossHpLabel: TextLabel? = nil
local activeBossHealth = BOSS_MAX_HEALTH
local bossPatrolPhase = 0
local bossRespawnScheduled = false
local bossContributors: { [number]: boolean } = {}

local function spawnGoliathStadiumBoss(): Model
	if activeBossModel and activeBossModel.Parent then
		return activeBossModel
	end

	local existing = Workspace:FindFirstChild("StadiumGoliathConvoy") or Workspace:FindFirstChild("MegaCorpBossConvoy")
	if existing and existing:IsA("Model") then
		existing:Destroy()
	end

	table.clear(bossContributors)
	activeBossHealth = BOSS_MAX_HEALTH

	local m = Instance.new("Model")
	m.Name = "StadiumGoliathConvoy"
	m:SetAttribute("IsBossConvoy", true)
	m:SetAttribute("RequiredTier", 5)
	m:SetAttribute("BossMaxHealth", BOSS_MAX_HEALTH)
	m:SetAttribute("BossHealth", BOSS_MAX_HEALTH)

	local hull = Instance.new("Part")
	hull.Name = "GoliathHull"
	hull.Size = Vector3.new(9.5, 6.2, 22.0)
	hull.CFrame = CFrame.new(0, 3.8, BOSS_PATROL_CENTER_Z)
	hull.Color = Color3.fromRGB(28, 30, 40)
	hull.Material = Enum.Material.Metal
	hull.Anchored = true
	hull.CanCollide = true
	hull.TopSurface = Enum.SurfaceType.Smooth
	hull.BottomSurface = Enum.SurfaceType.Smooth
	hull.Parent = m

	local goldTrim = Instance.new("Part")
	goldTrim.Name = "GoldArmorBelt"
	goldTrim.Size = Vector3.new(9.9, 1.4, 22.4)
	goldTrim.CFrame = hull.CFrame * CFrame.new(0, 0.4, 0)
	goldTrim.Color = Color3.fromRGB(255, 200, 45)
	goldTrim.Material = Enum.Material.Metal
	goldTrim.Anchored = false
	goldTrim.CanCollide = false
	goldTrim.Parent = m

	local plow = Instance.new("WedgePart")
	plow.Name = "GoliathRamPlow"
	plow.Size = Vector3.new(10.4, 3.8, 4.2)
	plow.CFrame = hull.CFrame * CFrame.new(0, -1.0, -12.6)
	plow.Color = Color3.fromRGB(255, 185, 35)
	plow.Material = Enum.Material.DiamondPlate
	plow.Anchored = false
	plow.CanCollide = false
	plow.Parent = m

	for _, child in ipairs({ goldTrim, plow }) do
		local w = Instance.new("Weld")
		w.Name = child.Name .. "_Weld"
		w.Part0 = hull
		w.Part1 = child
		w.C0 = hull.CFrame:Inverse() * child.CFrame
		w.Parent = child
	end

	-- Sleek compact proximity-only visual HP bar (140x20) + "T4" pill (zero skyline text clutter!)
	local bb = Instance.new("BillboardGui")
	bb.Name = "BossHealthBillboard"
	bb.Size = UDim2.fromOffset(140, 20)
	bb.StudsOffset = Vector3.new(0, 7.2, 0)
	bb.AlwaysOnTop = false
	bb.MaxDistance = 75
	bb.Enabled = false
	bb.Parent = hull

	local card = Instance.new("Frame")
	card.Size = UDim2.fromScale(1, 1)
	card.BackgroundColor3 = Color3.fromRGB(16, 18, 28)
	card.BackgroundTransparency = 0.12
	card.BorderSizePixel = 0
	card.Parent = bb
	Instance.new("UICorner", card).CornerRadius = UDim.new(0, 6)
	local stroke = Instance.new("UIStroke", card)
	stroke.Color = Color3.fromRGB(255, 200, 45)
	stroke.Thickness = 1.6

	local tierPill = Instance.new("Frame")
	tierPill.Name = "TierPill"
	tierPill.Size = UDim2.fromOffset(28, 14)
	tierPill.Position = UDim2.fromOffset(3, 3)
	tierPill.BackgroundColor3 = Color3.fromRGB(255, 200, 45)
	tierPill.BorderSizePixel = 0
	tierPill.Parent = card
	Instance.new("UICorner", tierPill).CornerRadius = UDim.new(0, 4)

	local tierLbl = Instance.new("TextLabel")
	tierLbl.Size = UDim2.fromScale(1, 1)
	tierLbl.BackgroundTransparency = 1
	tierLbl.Font = Enum.Font.GothamBlack
	tierLbl.Text = "T4"
	tierLbl.TextColor3 = Color3.fromRGB(16, 18, 26)
	tierLbl.TextScaled = true
	tierLbl.Parent = tierPill

	local barBg = Instance.new("Frame")
	barBg.Size = UDim2.new(1, -38, 0, 12)
	barBg.Position = UDim2.fromOffset(34, 4)
	barBg.BackgroundColor3 = Color3.fromRGB(36, 20, 24)
	barBg.BorderSizePixel = 0
	barBg.Parent = card
	Instance.new("UICorner", barBg).CornerRadius = UDim.new(0, 4)

	local barFill = Instance.new("Frame")
	barFill.Name = "Fill"
	barFill.Size = UDim2.fromScale(1, 1)
	barFill.BackgroundColor3 = Color3.fromRGB(255, 75, 55)
	barFill.BorderSizePixel = 0
	barFill.Parent = barBg
	Instance.new("UICorner", barFill).CornerRadius = UDim.new(0, 4)

	m.PrimaryPart = hull
	m.Parent = Workspace

	activeBossModel = m
	activeBossHull = hull
	activeBossBillboard = bb
	activeBossHpFill = barFill
	activeBossHpLabel = nil
	return m
end

local function damageStadiumBoss(player: Player, rawDamage: number)
	local state = playerStates[player.UserId]
	if not state or not activeBossHull or not activeBossHull.Parent or activeBossHealth <= 0 then
		return
	end
	local now = os.clock()
	if now - state.LastBossHitAt < 0.45 then
		return
	end
	state.LastBossHitAt = now

	local smashTier = tonumber(player:GetAttribute("SmashPowerTier")) or 1
	if smashTier < 4 then
		return
	end

	local plowMult = tonumber(player:GetAttribute("PlowDamageMultiplier")) or 1.0
	local bladeMult = if tostring(player:GetAttribute("EquippedPassiveGadget") or "") == "SpikedDozerBlade" then 1.35 else 1.0
	local dmg = math.clamp(math.floor(rawDamage * plowMult * bladeMult), 180, 460)
	local bossPos = activeBossHull.Position
	bossContributors[player.UserId] = true

	activeBossHealth = math.max(0, activeBossHealth - dmg)
	if activeBossBillboard then
		activeBossBillboard.Enabled = true
	end
	if activeBossModel then
		activeBossModel:SetAttribute("BossHealth", activeBossHealth)
	end
	if activeBossHpFill then
		activeBossHpFill.Size = UDim2.fromScale(math.clamp(activeBossHealth / BOSS_MAX_HEALTH, 0, 1), 1)
	end
	if activeBossHpLabel then
		activeBossHpLabel.Text = string.format("HP %d / %d", activeBossHealth, BOSS_MAX_HEALTH)
	end

	registerComboAction(player, 140, 260, string.format("GOLIATH RAM! -%d HP", dmg), 8.0, bossPos, false)
	addOverdriveCharge(player, 12, bossPos)
	BossUpdateRemote:FireClient(player, {
		BossHealth = activeBossHealth,
		BossMaxHealth = BOSS_MAX_HEALTH,
		DamageDealt = dmg,
	})

	if activeBossHealth <= 0 then
		if activeBossModel and activeBossModel.Parent then
			activeBossModel:Destroy()
		end
		activeBossModel = nil
		activeBossHull = nil
		activeBossBillboard = nil

		-- Drop 2 guaranteed Mystery Supply Crates where Goliath fell!
		spawnMysteryLootDrop(bossPos + Vector3.new(-4, 0, 0), true)
		spawnMysteryLootDrop(bossPos + Vector3.new(4, 0, 0), false)

		for _, plr in ipairs(Players:GetPlayers()) do
			if bossContributors[plr.UserId] then
				addCash(plr, 2200, "IroncladGoliathWrecked")
				addChaosScore(plr, 4500)
				AwardXPBindable:Fire(plr, 650, "IroncladGoliathWrecked")
				fireCoinBurstFX(plr, bossPos, 2200, true, 12)
				VerifiedDestructionBindable:Fire({
					player = plr,
					Player = plr,
					propType = "BossGoliath",
					Type = "BossGoliath",
					cashEarned = 500,
					CashReward = 500,
					chaosPoints = 1000,
					position = bossPos,
					Position = bossPos,
					requiredTier = 5,
					RequiredTier = 5,
					isMegaTowerCollapse = true,
					fromBossDefeat = true,
				})
			end
		end
		table.clear(bossContributors)

		if not bossRespawnScheduled then
			bossRespawnScheduled = true
			task.delay(50.0, function()
				bossRespawnScheduled = false
				spawnGoliathStadiumBoss()
			end)
		end
	end
end

local function getOccupiedPlayerVehicleChassis(player: Player): (BasePart?, Model?)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not (hum and hum.SeatPart) then
		return nil, nil
	end
	local vehModel = hum.SeatPart:FindFirstAncestorOfClass("Model")
	if not vehModel or vehModel == char then
		return nil, nil
	end
	local chassis = vehModel.PrimaryPart or vehModel:FindFirstChild("Chassis") :: BasePart? or hum.SeatPart
	return chassis, vehModel
end

ReportBossImpactRemote.OnServerEvent:Connect(function(player: Player, _impactSpeed: any)
	if not activeBossHull or not activeBossHull.Parent then
		return
	end
	local chassis = getOccupiedPlayerVehicleChassis(player)
	if not chassis then
		return
	end
	local dist = (chassis.Position - activeBossHull.Position).Magnitude
	local realSpeed = math.max(chassis.AssemblyLinearVelocity.Magnitude, tonumber(player:GetAttribute("VehicleSpeed")) or 0)
	if dist <= 30.0 and realSpeed >= 18.0 then
		damageStadiumBoss(player, math.clamp(realSpeed * 3.4, 180, 340))
	end
end)

task.delay(4.0, spawnGoliathStadiumBoss)

--------------------------------------------------------------------------------
-- Verified Server Event Handlers: Destruction, Stunts, Cop Takedowns, Busted, Banking
--------------------------------------------------------------------------------
local function handleVerifiedDestruction(payload: any)
	if type(payload) ~= "table" then
		return
	end
	if payload.fromBossDefeat == true then
		return
	end

	local player: Player? = payload.player or payload.Player
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	local state = playerStates[player.UserId]
	if not state then
		return
	end

	local objectType = tostring(payload.propType or payload.Type or "Prop")
	-- Respect DestructionService's calibrated Wave 2 base cash strictly (no secondary baseCash re-inflation!)
	local baseCash = math.clamp(math.floor(tonumber(payload.cashEarned or payload.CashReward) or 15), 8, 2500)
	local pos: Vector3? = if typeof(payload.position) == "Vector3"
		then payload.position
		elseif typeof(payload.Position) == "Vector3" then payload.Position
		else nil
	local isExplosion = payload.isExplosion == true or payload.IsExplosion == true
	local isPartialHit = payload.isPartialHit == true or payload.IsPartialHit == true
	local isVehicleWreck = payload.isVehicleWreck == true or payload.IsVehicleWreck == true
	local isMegaTowerCollapse = payload.isMegaTowerCollapse == true or payload.IsMegaTowerCollapse == true
	local requiredTier = math.clamp(math.floor(tonumber(payload.requiredTier or payload.RequiredTier) or 1), 1, 6)
	local calloutOverride = if type(payload.calloutOverride) == "string" then payload.calloutOverride else nil

	local upperType = string.upper(objectType)
	local heatGenerated = if isPartialHit then 1.5 else 3.5

	if string.find(upperType, "VAULT") or isMegaTowerCollapse then
		heatGenerated = 18.0
	elseif string.find(upperType, "ARMORED") or string.find(upperType, "CASHTRUCK") or string.find(upperType, "BANKVAN") then
		heatGenerated = 14.0
	elseif isExplosion or string.find(upperType, "GASPUMP") or string.find(upperType, "BARREL") or string.find(upperType, "TANKER") then
		heatGenerated = 12.0
	elseif string.find(upperType, "ATM") then
		heatGenerated = 8.0
	elseif string.find(upperType, "HYDRANT") or string.find(upperType, "FOUNTAIN") then
		heatGenerated = 4.5
	elseif string.find(upperType, "LIGHT") or string.find(upperType, "BUS") or string.find(upperType, "BILLBOARD") or string.find(upperType, "KIOSK") then
		heatGenerated = 5.5
	end

	local baseChaos = math.max(10, tonumber(payload.chaosPoints) or math.floor(baseCash * 1.5))
	local nextMult = select(1, computeMultiplierTier(state.ComboCount + 1))
	local callout = resolveDestructionCallout(objectType, isExplosion, isVehicleWreck, calloutOverride, nextMult, state.OverdriveActive)

	if not isPartialHit then
		local totalDest = (tonumber(player:GetAttribute("TotalDestructions")) or 0) + 1
		player:SetAttribute("TotalDestructions", totalDest)
	end

	local canRollCrit = (not isPartialHit) and (not isMegaTowerCollapse)
	registerComboAction(player, baseCash, baseChaos, callout, heatGenerated, pos, canRollCrit)

	local chargeGain = computeOverdriveChargeGain(requiredTier, isPartialHit, isVehicleWreck, isExplosion, isMegaTowerCollapse)
	addOverdriveCharge(player, chargeGain, pos)

	-- Mystery Supply Drop Hook: guaranteed on Mega-Tower collapse, or every 8-12 full smashes!
	if pos and player:GetAttribute("TutorialActive") ~= true then
		if isMegaTowerCollapse then
			spawnMysteryLootDrop(pos, true)
		elseif not isPartialHit then
			state.SmashesUntilLootDrop -= 1
			if state.SmashesUntilLootDrop <= 0 then
				state.SmashesUntilLootDrop = math.random(8, 12)
				spawnMysteryLootDrop(pos, false)
			end
		end
	end
end

local function handleVerifiedStunt(player: Player, stuntType: string, rawValue: number?, worldPos: Vector3?)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	local state = playerStates[player.UserId]
	if not state then
		return
	end
	local now = os.clock()
	if now - state.LastStuntAt < STUNT_COOLDOWN then
		return
	end
	state.LastStuntAt = now

	local kind = string.upper(tostring(stuntType or "STUNT"))
	local val = math.clamp(tonumber(rawValue) or 1.0, 0.5, 3.0)
	local pos = if typeof(worldPos) == "Vector3" then worldPos else nil

	if string.find(kind, "AIR") or string.find(kind, "JUMP") then
		registerComboAction(player, math.floor(18 * val), math.floor(65 * val), "MEGA AIR!", 1.5, pos, false)
		addOverdriveCharge(player, 6, pos)
	elseif string.find(kind, "DRIFT") then
		local normalized = if val > 10 then math.clamp(val / 100, 0.5, 2.5) else math.clamp(val, 0.5, 2.5)
		registerComboAction(player, math.floor(14 * normalized), math.floor(55 * normalized), "DRIFT KING!", 1.0, pos, false)
		addOverdriveCharge(player, 5, pos)
	elseif string.find(kind, "NEAR") or string.find(kind, "MISS") then
		registerComboAction(player, 16, 60, "NEAR MISS!", 1.0, pos, false)
		addOverdriveCharge(player, 5, pos)
	end
end

local function handlePoliceTakedown(player: Player, _unitType: string?, worldPos: Vector3?, customBountyCash: number?)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	local state = playerStates[player.UserId]
	if not state then
		return
	end
	local now = os.clock()
	if now - state.LastTakedownAt < TAKEDOWN_DEBOUNCE then
		return
	end
	state.LastTakedownAt = now

	-- Route Patrol Takedown Bounty (+$350..$1,200) directly into UnbankedBounty Pot!
	local patrolBounty = math.clamp(math.floor(tonumber(customBountyCash) or 350), 350, 1200)
	local pos = if typeof(worldPos) == "Vector3" then worldPos else nil

	local takedowns = (tonumber(player:GetAttribute("CopTakedowns")) or 0) + 1
	player:SetAttribute("CopTakedowns", takedowns)

	addUnbankedHeatBounty(player, state, patrolBounty)
	-- Small direct scrap chip + combo chain upkeep
	registerComboAction(
		player,
		45,
		patrolBounty * 2,
		string.format("PATROL WRECKED! +$%d BOUNTY POT!", patrolBounty),
		10,
		pos,
		false
	)
	addOverdriveCharge(player, 14, pos)

	-- Guaranteed Physical Mystery Supply Crate drop right where the Patrol Cruiser was wrecked!
	if pos then
		spawnMysteryLootDrop(pos, false)
	end

	UpdatePlayerDataBindable:Fire(player, {
		CopTakedowns = takedowns,
	})
end

local function onPlayerBusted(player: Player, penaltyOverride: number?)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	local state = playerStates[player.UserId]
	if not state then
		return
	end
	local now = os.clock()
	if now - state.LastBustedAt < BUSTED_DEBOUNCE then
		return
	end
	state.LastBustedAt = now

	-- Forfeit UnbankedBounty Pot + tiny $100 tow fee (never touches banked savings!)
	state.UnbankedBounty = 0
	player:SetAttribute("UnbankedBounty", 0)

	local currentCash = math.max(0, math.floor(tonumber(player:GetAttribute("Cash")) or 0))
	local confiscated = if type(penaltyOverride) == "number"
		then math.clamp(math.floor(penaltyOverride), 0, 100)
		else (if currentCash < 200 then 0 else 100)

	if confiscated > 0 then
		debitCash(player, confiscated, "BustedTowFee")
	end

	state.ComboCount = 0
	state.ComboMultiplier = 1
	state.ComboTimer = 0
	state.UnbankedComboCash = 0
	state.ComboBasePot = 0
	state.CurrentStreakName = "BUSTED!"
	syncComboAttributes(player, state)
end

local function onPoliceEvaded(player: Player, _prevStars: number?, escapeBonus: number?)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	bankHeatBountyPot(player, "Outran Ironhaven Patrol", escapeBonus or 120)
end

--------------------------------------------------------------------------------
-- Wire Single Authoritative Bindables, Pit-Stop Banking & Validated Stunt Remote
--------------------------------------------------------------------------------
VerifiedDestructionBindable.Event:Connect(handleVerifiedDestruction)
StuntBindable.Event:Connect(handleVerifiedStunt)
PoliceTakedownBindable.Event:Connect(handlePoliceTakedown)
PlayerBustedBindable.Event:Connect(onPlayerBusted)
PoliceEvadedBindable.Event:Connect(onPoliceEvaded)

MechanicTriggeredBindable.Event:Connect(function(player: any)
	if typeof(player) == "Instance" and player:IsA("Player") then
		bankHeatBountyPot(player, "Pit-Stop Repair Arch", 0)
	end
end)

SpeedShopTriggeredBindable.Event:Connect(function(player: any)
	if typeof(player) == "Instance" and player:IsA("Player") then
		bankHeatBountyPot(player, "Garage Pit-Stop Pad", 0)
	end
end)

local function onBankHeatBountySignal(player: any, reason: any)
	if typeof(player) == "Instance" and player:IsA("Player") then
		local label = if type(reason) == "string" and reason ~= "" then reason else "Pit-Stop Arch"
		bankHeatBountyPot(player, label, 0)
	end
end
BankHeatBountyBindable.Event:Connect(onBankHeatBountySignal)
FolderBankHeatBountyBindable.Event:Connect(onBankHeatBountySignal)
LegacyBankHeatBountyBindable.Event:Connect(onBankHeatBountySignal)

local lastAddCashToken: { [Player]: number } = {}
local function handleExternalAddCash(player: Player, amount: number, reason: string?)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return
	end
	local now = os.clock()
	if lastAddCashToken[player] and (now - lastAddCashToken[player]) < 0.005 then
		return
	end
	lastAddCashToken[player] = now
	addCash(player, tonumber(amount) or 0, reason)
end

AddCashBindable.Event:Connect(handleExternalAddCash)
FolderAddCashBindable.Event:Connect(handleExternalAddCash)

SpendCashFunction.OnInvoke = function(player: Player, amount: number, reason: string?): boolean
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		return false
	end
	return debitCash(player, tonumber(amount) or 0, reason)
end

ReportStuntRemote.OnServerEvent:Connect(function(player: Player, stuntType: any, value: any, _worldPos: any)
	local state = playerStates[player.UserId]
	if not state then
		return
	end
	if os.clock() - state.LastStuntAt < STUNT_COOLDOWN then
		return
	end
	local chassis, vehModel = getOccupiedPlayerVehicleChassis(player)
	if not chassis or not vehModel then
		return
	end
	local ownerId = tonumber(vehModel:GetAttribute("OwnerUserId"))
	if ownerId and ownerId > 0 and ownerId ~= player.UserId then
		return
	end
	local measuredSpeed = math.max(
		chassis.AssemblyLinearVelocity.Magnitude,
		math.abs(tonumber(player:GetAttribute("VehicleSpeed")) or 0)
	)
	if measuredSpeed < 22.0 then
		return
	end
	local clampedVal = math.clamp(tonumber(value) or 1.0, 0.5, 3.0)
	handleVerifiedStunt(player, tostring(stuntType or "Jump"), clampedVal, chassis.Position)
end)

--------------------------------------------------------------------------------
-- Cached Pit-Stop / GaragePad Positions (for instant drive-through Bounty Banking)
--------------------------------------------------------------------------------
local cachedGaragePadPositions: { Vector3 } = {}

local function refreshGaragePadPositions()
	local list: { Vector3 } = {}
	for _, tag in ipairs({ "GaragePad", "SpeedShopPad", "MechanicSpot" }) do
		for _, inst in ipairs(CollectionService:GetTagged(tag)) do
			if inst:IsA("BasePart") then
				table.insert(list, inst.Position)
			elseif inst:IsA("Model") then
				table.insert(list, inst:GetPivot().Position)
			end
		end
	end
	cachedGaragePadPositions = list
end
refreshGaragePadPositions()
CollectionService:GetInstanceAddedSignal("GaragePad"):Connect(function()
	task.defer(refreshGaragePadPositions)
end)
task.delay(5.0, refreshGaragePadPositions)

--------------------------------------------------------------------------------
-- Player Lifecycle
--------------------------------------------------------------------------------
local function onPlayerAdded(player: Player)
	local ls = ensurePlayerSetup(player)
	local state: PlayerChaosState = {
		ComboCount = 0,
		ComboMultiplier = 1,
		ComboTimer = 0,
		UnbankedComboCash = 0,
		ComboBasePot = 0,
		CurrentStreakName = "",
		UnbankedBounty = 0,
		OverdriveCharge = 0,
		OverdriveActive = false,
		OverdriveRemaining = 0,
		SmashesUntilLootDrop = math.random(8, 11),
		LastCritCalloutAt = 0,
		LastStuntAt = 0,
		LastTakedownAt = 0,
		LastBustedAt = 0,
		LastBossHitAt = 0,
		LastBountyBankAt = 0,
	}
	playerStates[player.UserId] = state
	updateNextVehicleUnlockAttributes(player)

	for _, attrName in ipairs({ "Cash", "Level", "EquippedVehicle", "SelectedVehicle", "OwnedVehicles", "UnlockedVehicles", "DataLoaded" }) do
		player:GetAttributeChangedSignal(attrName):Connect(function()
			updateNextVehicleUnlockAttributes(player)
		end)
	end
	for _, milestone in ipairs(VEHICLE_UNLOCK_LADDER) do
		player:GetAttributeChangedSignal("Unlocked_" .. milestone.Id):Connect(function()
			updateNextVehicleUnlockAttributes(player)
		end)
	end

	-- Instant Heat Bounty Banking whenever player drives onto ANY GaragePad / Pit-Stop Arch!
	player:GetAttributeChangedSignal("OnGaragePad"):Connect(function()
		if player:GetAttribute("OnGaragePad") == true then
			bankHeatBountyPot(player, "Pit-Stop Garage Pad", 0)
		end
	end)

	player:GetAttributeChangedSignal("HeatStars"):Connect(function()
		local stars = math.clamp(math.floor(tonumber(player:GetAttribute("HeatStars")) or 0), 0, 5)
		local heatVal = ls:FindFirstChild("HeatLevel") :: IntValue?
		if heatVal then
			heatVal.Value = stars
		end
		-- Safety net: if WantedLevel drops to 0 while not busted and UnbankedBounty > 0, bank it!
		if stars == 0 and player:GetAttribute("IsBusted") ~= true then
			local curState = playerStates[player.UserId]
			if curState and curState.UnbankedBounty > 0 then
				task.defer(function()
					if player.Parent and player:GetAttribute("IsBusted") ~= true then
						bankHeatBountyPot(player, "Outran Ironhaven Patrol", 0)
					end
				end)
			end
		end
	end)
end

local function onPlayerRemoving(player: Player)
	playerStates[player.UserId] = nil
	lastAddCashToken[player] = nil
	bossContributors[player.UserId] = nil
end

for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, player)
end
Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)

--------------------------------------------------------------------------------
-- Main Heartbeat Loop: Combo Timer, Overdrive, Mystery Loot Drops & Boss Patrol
--------------------------------------------------------------------------------
local overdriveBroadcastAccum = 0
local lootSpinClock = 0

RunService.Heartbeat:Connect(function(dt: number)
	overdriveBroadcastAccum += dt
	lootSpinClock += dt
	local tickHalfSec = overdriveBroadcastAccum >= 0.5
	if tickHalfSec then
		overdriveBroadcastAccum = 0
	end

	local now = os.clock()

	-- 1. Spin, Magnetize & Pickup Physical Mystery Supply Drops (`Workspace.IronhavenLootDrops`)
	if #activeLootDrops > 0 then
		for i = #activeLootDrops, 1, -1 do
			local drop = activeLootDrops[i]
			if drop.Claimed or not drop.Model.Parent or not drop.Core.Parent or (now - drop.SpawnedAt >= LOOT_DROP_LIFETIME) then
				if drop.Model and drop.Model.Parent then
					drop.Model:Destroy()
				end
				table.remove(activeLootDrops, i)
				continue
			end

			local bestPlayer: Player? = nil
			local bestPos: Vector3? = nil
			local bestVeh: Model? = nil
			local bestDist = math.huge
			local pullTowardPos: Vector3? = nil

			for _, plr in ipairs(Players:GetPlayers()) do
				local chassis, vehModel = getOccupiedPlayerVehicleChassis(plr)
				local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
				local pPos = if chassis then chassis.Position elseif hrp then hrp.Position else nil
				if pPos then
					local d = (pPos - drop.Core.Position).Magnitude
					local hasMagnet = hasLootMagnetPulse(plr)
					if d <= LOOT_BASE_PICKUP_RADIUS and d < bestDist then
						bestDist = d
						bestPlayer = plr
						bestPos = pPos
						bestVeh = vehModel
					elseif hasMagnet and d <= LOOT_MAGNET_PULL_RADIUS then
						pullTowardPos = pPos
						if d <= 16.5 and d < bestDist then
							bestDist = d
							bestPlayer = plr
							bestPos = pPos
							bestVeh = vehModel
						end
					end
				end
			end

			if bestPlayer and bestPos then
				drop.Claimed = true
				local claimPos = drop.Core.Position
				if drop.Model.Parent then
					drop.Model:Destroy()
				end
				table.remove(activeLootDrops, i)
				grantMysteryLootRoll(bestPlayer, claimPos, bestVeh)
			elseif pullTowardPos then
				-- Smooth magnetic pull into bumper when player owns `LootMagnetPulse`!
				local nextPos = drop.Core.Position:Lerp(pullTowardPos + Vector3.new(0, 1.5, 0), math.min(1, dt * 9.5))
				drop.BasePos = nextPos
				drop.Core.CFrame = CFrame.new(nextPos) * CFrame.Angles(0, lootSpinClock * 4.5, 0)
			else
				local bob = math.sin(lootSpinClock * 3.2 + i) * 0.45
				drop.Core.CFrame = CFrame.new(drop.BasePos + Vector3.new(0, bob, 0))
					* CFrame.Angles(0, lootSpinClock * 2.6 + i, math.rad(12))
			end
		end
	end

	-- 2. Patrol Avenue Goliath Boss & reveal health bar ONLY within 75 studs or when damaged
	if activeBossHull and activeBossHull.Parent and activeBossHealth > 0 then
		bossPatrolPhase += dt * 0.42
		local zPos = BOSS_PATROL_CENTER_Z + math.sin(bossPatrolPhase) * BOSS_PATROL_SPAN_Z
		local dirZ = math.cos(bossPatrolPhase)
		local yaw = if dirZ >= 0 then math.pi else 0
		activeBossHull.CFrame = CFrame.new(0, 3.8, zPos) * CFrame.Angles(0, yaw, 0)

		local anyNearBoss = activeBossHealth < BOSS_MAX_HEALTH
		for _, plr in ipairs(Players:GetPlayers()) do
			local chassis = getOccupiedPlayerVehicleChassis(plr)
			if chassis then
				local dist = (chassis.Position - activeBossHull.Position).Magnitude
				if dist <= 75.0 then
					anyNearBoss = true
				end
				local spd = math.max(chassis.AssemblyLinearVelocity.Magnitude, tonumber(plr:GetAttribute("VehicleSpeed")) or 0)
				if dist <= 22.0 and spd >= 22.0 then
					damageStadiumBoss(plr, math.clamp(spd * 3.6, 180, 340))
				end
			end
		end
		if activeBossBillboard then
			activeBossBillboard.Enabled = anyNearBoss
		end
	end

	-- 3. Per-player Combo Timer, Overdrive Countdown & Pit-Stop Pad Proximity Check
	for _, player in ipairs(Players:GetPlayers()) do
		local state = playerStates[player.UserId]
		if not state then
			continue
		end

		if state.ComboCount > 0 and state.ComboTimer > 0 then
			local window = getComboWindowForPlayer(player)
			state.ComboTimer = math.max(0, state.ComboTimer - dt)
			player:SetAttribute("ComboTimer", tonumber(string.format("%.2f", state.ComboTimer)))
			player:SetAttribute("ComboTimerRatio", math.clamp(state.ComboTimer / math.max(1, window), 0, 1))

			if state.ComboTimer <= 0 then
				finishAndBankCombo(player, state)
			end
		end

		if state.OverdriveActive then
			state.OverdriveRemaining = math.max(0, state.OverdriveRemaining - dt)
			if state.OverdriveRemaining <= 0 then
				state.OverdriveActive = false
				state.OverdriveRemaining = 0
				player:SetAttribute("OverdriveActive", false)
				player:SetAttribute("OverdriveRemaining", 0)
				OverdriveStateChangedRemote:FireClient(player, {
					Active = false,
					Remaining = 0,
					Charge = state.OverdriveCharge,
					Multiplier = 1.0,
				})
			elseif tickHalfSec then
				player:SetAttribute("OverdriveRemaining", tonumber(string.format("%.1f", state.OverdriveRemaining)))
			end
		end

		-- Check Pit-Stop / GaragePad proximity every 0.5s when player carries UnbankedBounty > 0
		if tickHalfSec and state.UnbankedBounty > 0 and #cachedGaragePadPositions > 0 then
			local chassis = getOccupiedPlayerVehicleChassis(player)
			local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local pPos = if chassis then chassis.Position elseif hrp then hrp.Position else nil
			if pPos then
				for _, padPos in ipairs(cachedGaragePadPositions) do
					if (Vector3.new(pPos.X, 0, pPos.Z) - Vector3.new(padPos.X, 0, padPos.Z)).Magnitude <= 23.0 then
						bankHeatBountyPot(player, "Pit-Stop Repair Arch", 0)
						break
					end
				end
			end
		end
	end
end)

-- Also spawn physical Alien Energy Core field drops periodically on weapon Alien defeats!
local hookedAlienDropBindables: { [Instance]: boolean } = {}
local function tryHookAlienDropBindable(inst: Instance?)
	if not inst or not inst:IsA("BindableEvent") or hookedAlienDropBindables[inst] then
		return
	end
	if inst.Name ~= "AlienWeaponDamageBindable" then
		return
	end
	hookedAlienDropBindables[inst] = true
	inst.Event:Connect(function(arg1: any, arg2: any, _arg3: any, arg4: any)
		local player: Player? = nil
		local isKill = false
		local dropPos: Vector3? = nil

		if typeof(arg1) == "Instance" and arg1:IsA("Player") then
			player = arg1
			if arg4 == true then
				isKill = true
			elseif typeof(arg2) == "Instance" then
				local remHp = tonumber(arg2:GetAttribute("HP") or arg2:GetAttribute("Health"))
				if arg2:GetAttribute("Destroyed") == true or arg2:GetAttribute("Dead") == true or (remHp ~= nil and remHp <= 0) then
					isKill = true
				end
			end
			if typeof(arg2) == "Instance" then
				if arg2:IsA("Model") then
					dropPos = arg2:GetPivot().Position
				elseif arg2:IsA("BasePart") then
					dropPos = arg2.Position
				end
			end
		elseif type(arg1) == "table" then
			local p = arg1.Player or arg1.player
			if typeof(p) == "Instance" and p:IsA("Player") then
				player = p
			end
			if
				arg1.Killed == true
				or arg1.killed == true
				or arg1.IsKill == true
				or arg1.Defeated == true
				or arg1.Destroyed == true
				or (tonumber(arg1.RemainingHP or arg1.HP) ~= nil and (tonumber(arg1.RemainingHP or arg1.HP) :: number) <= 0)
			then
				isKill = true
			end
			if typeof(arg1.Position) == "Vector3" then
				dropPos = arg1.Position
			elseif typeof(arg1.position) == "Vector3" then
				dropPos = arg1.position
			elseif typeof(arg1.Target) == "Instance" and arg1.Target:IsA("Model") then
				dropPos = arg1.Target:GetPivot().Position
			end
		end

		if player and isKill and dropPos then
			local st = playerStates[player.UserId]
			if st then
				st.SmashesUntilLootDrop -= 2
				if st.SmashesUntilLootDrop <= 0 then
					st.SmashesUntilLootDrop = math.random(8, 12)
					spawnMysteryLootDrop(dropPos, false)
				end
			end
		end
	end)
end

tryHookAlienDropBindable(ServerStorage:FindFirstChild("AlienWeaponDamageBindable"))
tryHookAlienDropBindable(serverEventsFolder:FindFirstChild("AlienWeaponDamageBindable"))
ServerStorage.ChildAdded:Connect(tryHookAlienDropBindable)
serverEventsFolder.ChildAdded:Connect(tryHookAlienDropBindable)

print("[ChaosAndEconomyService] Ready: Wave 11 Calibrated Economy, Alien_EnergyCorePickup Field Drops (Coins + +2 Cores + Shield Recharge), 2x Golden Overdrive.")

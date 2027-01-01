--!strict
-- Handles player profile lifecycle, ShopAction purchases/equips (9 Blasters, Per-Weapon Lv.1-10 Upgrades + Max Mastery,
-- 4 Exo-Shield Harnesses, 3 High-Impact Grenades, 4 Armory Upgrades, 106 levels across 8 Stronghold Tracks + Max Track Bonuses),
-- automatic "NEED_CASH:<shortfall>" return for seamless Robux Cash Pack top-up prompts,
-- GamePass unlocks, and Developer Product receipts (including 49 R$ Second Chance Revive).
local CollectionService = game:GetService("CollectionService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Core.Config)
local Remotes = require(ReplicatedStorage.Core.Remotes)
local PlayerProfile = require(script.Parent.PlayerProfile)
local ShelterState = require(script.Parent.ShelterState)

pcall(function()
	SoundService.DefaultListenerLocation = Enum.ListenerLocation.Camera
end)

local function emitStrongholdUpgradeSound()
	local host = Instance.new("Part")
	host.Name = "StrongholdUpgradeAudio"
	host.Size = Vector3.new(0.5, 0.5, 0.5)
	host.Position = Vector3.new(Config.Fortress.CenterX, Config.Fortress.DeckY + 2.5, Config.Fortress.CenterZ)
	host.Anchored = true
	host.CanCollide = false
	host.CanQuery = false
	host.CanTouch = false
	host.Transparency = 1
	CollectionService:AddTag(host, "RayExclude")
	host.Parent = Workspace

	local ap = Instance.new("AudioPlayer")
	ap.Asset = Config.Audio.StrongholdPowerUp
	ap.Volume = 1.3
	ap.PlaybackSpeed = 1.06
	ap.Parent = host

	local ae = Instance.new("AudioEmitter")
	ae:SetDistanceAttenuation({ [15] = 1.0, [95] = 0.55, [220] = 0.0 })
	ae.Parent = host

	local wire = Instance.new("Wire")
	wire.SourceInstance = ap
	wire.TargetInstance = ae
	wire.Parent = host

	ap:Play()
	task.delay(4.2, function()
		if host.Parent then
			host:Destroy()
		end
	end)
end

local function onPlayerAdded(player: Player)
	if player:GetAttribute("Location") == nil then
		player:SetAttribute("Location", "Hangar")
	end
	PlayerProfile.load(player)
	player.CharacterAdded:Connect(function()
		task.defer(function()
			PlayerProfile.applyCharacterLoadout(player)
		end)
	end)
	if player.Character then
		task.defer(function()
			PlayerProfile.applyCharacterLoadout(player)
		end)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

Players.PlayerRemoving:Connect(function(player: Player)
	PlayerProfile.release(player)
end)

game:BindToClose(function()
	for _, player in Players:GetPlayers() do
		PlayerProfile.save(player, true)
	end
end)

task.spawn(function()
	while true do
		task.wait(75)
		for _, player in Players:GetPlayers() do
			PlayerProfile.save(player, false)
		end
	end
end)

Remotes.GetProfile.OnServerInvoke = function(player: Player)
	return PlayerProfile.waitFor(player)
end

Remotes.TutorialAction.OnServerEvent:Connect(function(player: Player, stepCompleted: any)
	if type(stepCompleted) ~= "number" then
		return
	end
	local data = PlayerProfile.get(player)
	if data and stepCompleted > data.TutorialStep then
		data.TutorialStep = math.clamp(math.floor(stepCompleted), 0, 3)
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
	end
end)

local function shortfallReply(have: number, cost: number): (boolean, string)
	local missing = math.max(1, cost - have)
	return false, "NEED_CASH:" .. tostring(missing)
end

Remotes.ShopAction.OnServerInvoke = function(player: Player, category: any, itemId: any): (boolean, string)
	if type(category) ~= "string" or type(itemId) ~= "string" then
		return false, "Invalid request"
	end
	local data = PlayerProfile.get(player)
	if not data then
		return false, "Loading profile"
	end

	if category == "Weapon" then
		local def = Config.getWeapon(itemId)
		if not def then
			return false, "Unknown blaster"
		end
		if not data.OwnedWeapons[itemId] then
			if def.RobuxOnly then
				if def.GamePassId then
					pcall(function()
						MarketplaceService:PromptGamePassPurchase(player, def.GamePassId)
					end)
				end
				return false, "ROBUX_ONLY"
			end
			if data.Coins < def.CostCoins then
				return shortfallReply(data.Coins, def.CostCoins)
			end
			data.Coins -= def.CostCoins
			data.OwnedWeapons[itemId] = true
			if (data.WeaponLevels[itemId] or 0) < 1 then
				data.WeaponLevels[itemId] = 1
			end
		end
		data.EquippedWeapon = itemId
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
		PlayerProfile.applyCharacterLoadout(player)
		return true, "Equipped " .. def.Name

	elseif category == "WeaponUpgrade" then
		local def = Config.getWeapon(itemId)
		if not def then
			return false, "Unknown blaster"
		end
		if not data.OwnedWeapons[itemId] then
			return false, "Unlock " .. def.Name .. " first!"
		end
		local curLv = math.clamp(math.floor(data.WeaponLevels[itemId] or 1), 1, Config.WeaponMaxLevel)
		if curLv >= Config.WeaponMaxLevel then
			return false, "WEAPON AT MAX LEVEL!"
		end
		local cost = Config.getWeaponUpgradeCost(itemId, curLv)
		if data.Coins < cost then
			return shortfallReply(data.Coins, cost)
		end
		data.Coins -= cost
		local nextLv = curLv + 1
		data.WeaponLevels[itemId] = nextLv
		if data.TutorialStep < 3 then
			data.TutorialStep = 3
		end
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
		-- Update blaster attributes IN-PLACE without destroying/unequipping the weapon!
		PlayerProfile.refreshEquippedToolBonuses(player)
		if nextLv >= Config.WeaponMaxLevel then
			return true, string.format("MAX LV.%d MASTERY UNLOCKED: %s!", nextLv, def.Name)
		end
		return true, string.format("%s UPGRADED TO LV.%d/%d!", def.Name, nextLv, Config.WeaponMaxLevel)

	elseif category == "Armor" then
		local def = Config.getArmor(itemId)
		if not def then
			return false, "Unknown shield rig"
		end
		if not data.OwnedArmors[itemId] then
			if def.RobuxOnly then
				if def.GamePassId then
					pcall(function()
						MarketplaceService:PromptGamePassPurchase(player, def.GamePassId)
					end)
				end
				return false, "ROBUX_ONLY"
			end
			if data.Coins < def.CostCoins then
				return shortfallReply(data.Coins, def.CostCoins)
			end
			data.Coins -= def.CostCoins
			data.OwnedArmors[itemId] = true
		end
		data.EquippedArmor = itemId
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
		PlayerProfile.applyCharacterLoadout(player)
		return true, "Equipped " .. def.Name

	elseif category == "Grenade" then
		local def = Config.getGrenade(itemId)
		if not def then
			return false, "Unknown grenade"
		end
		if not data.OwnedGrenades[itemId] then
			if data.Coins < def.CostCoins then
				return shortfallReply(data.Coins, def.CostCoins)
			end
			data.Coins -= def.CostCoins
			data.OwnedGrenades[itemId] = true
		end
		data.EquippedGrenade = itemId
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
		return true, "Equipped " .. def.Name

	elseif category == "Upgrade" then
		local track = Config.getUpgradeTrack(itemId)
		if not track then
			return false, "Unknown upgrade"
		end
		local cur = data.Upgrades[itemId] or 0
		if cur >= track.MaxLevel then
			return false, "MAX LEVEL"
		end
		local cost = Config.getUpgradeCost(itemId, cur)
		if data.Coins < cost then
			return shortfallReply(data.Coins, cost)
		end
		data.Coins -= cost
		data.Upgrades[itemId] = cur + 1
		if data.TutorialStep < 3 then
			data.TutorialStep = 3
		end
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
		-- Update health/speed/weapon stats without destroying the equipped blaster!
		PlayerProfile.applyCharacterLoadout(player)
		PlayerProfile.refreshEquippedToolBonuses(player)
		if itemId == "ShelterCore" then
			ShelterState.rebuildFromPlayers(true)
			emitStrongholdUpgradeSound()
		end
		return true, string.format("%s %d/5!", track.Name, cur + 2)

	elseif category == "ShelterUpgrade" then
		local track = Config.getShelterTrack(itemId)
		if not track then
			return false, "Unknown base upgrade"
		end
		-- In co-op the base shows the BEST level among the squad, so never charge for levels already visible.
		local own = (data.Shelter :: any)[itemId] or track.StartLevel
		local shared = (ShelterState.getLevels() :: any)[itemId] or track.StartLevel
		local cur = math.max(own, shared)
		if cur >= track.MaxLevel then
			return false, "MAX LEVEL"
		end
		local cost = Config.getShelterUpgradeCost(itemId, cur)
		if data.Coins < cost then
			return shortfallReply(data.Coins, cost)
		end
		data.Coins -= cost
		local nextLv = cur + 1
		;(data.Shelter :: any)[itemId] = nextLv
		if data.TutorialStep < 3 then
			data.TutorialStep = 3
		end
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
		ShelterState.rebuildFromPlayers(true)
		if (player:GetAttribute("Location") or "Hangar") == "City" then
			emitStrongholdUpgradeSound()
		end
		if nextLv >= track.MaxLevel then
			return true, string.format("MAX BONUS UNLOCKED: %s!", track.Name)
		end
		return true, "BUILT: " .. Config.getShelterTierTitle(itemId, nextLv)

	elseif category == "RepairShelter" then
		local hp, maxHp = ShelterState.getHP()
		if hp >= maxHp then
			return false, "Walls are already at 100%!"
		end
		local cost = Config.getShelterRepairCost(hp, maxHp, ShelterState.getLevels().WallLevel)
		if data.Coins < cost then
			return shortfallReply(data.Coins, cost)
		end
		data.Coins -= cost
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
		ShelterState.repairFull()
		if (player:GetAttribute("Location") or "Hangar") == "City" then
			emitStrongholdUpgradeSound()
		end
		return true, "ALL 4 WALLS REPAIRED!"

	elseif category == "BuyCrateCash" then
		local count = if itemId == "3" then 3 elseif itemId == "10" then 10 else 1
		local cost = if count == 3 then Config.CratePrices.ThreeBoxesCash elseif count == 10 then Config.CratePrices.TenBoxesCash else Config.CratePrices.OneBoxCash
		if data.Coins < cost then
			return shortfallReply(data.Coins, cost)
		end
		data.Coins -= cost
		PlayerProfile.openCrates(player, count)
		return true, string.format("Opened %d Box%s!", count, if count > 1 then "es" else "")

	elseif category == "OpenOwnedBoxes" then
		if data.BoxesOwned <= 0 then
			return false, "No boxes owned"
		end
		local toOpen = data.BoxesOwned
		data.BoxesOwned = 0
		PlayerProfile.openCrates(player, toOpen)
		return true, "Opened Box!"

	elseif category == "ClaimReward" then
		local idx = tonumber(itemId)
		if not idx then
			return false, "Invalid reward"
		end
		local card: Config.RewardCardDef? = nil
		for _, c in Config.RewardCards do
			if c.Index == idx then
				card = c
				break
			end
		end
		if not card then
			return false, "Unknown reward"
		end
		local key = "Card_" .. tostring(card.Index)
		if data.ClaimedRewards[key] then
			return false, "Already claimed"
		end
		if data.HighestStage < card.RequiredStage then
			return false, string.format("Clear Wave %d first!", card.RequiredStage)
		end
		data.ClaimedRewards[key] = true
		if card.CashReward > 0 then
			data.Coins += card.CashReward
		end
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
		if card.CrateReward > 0 then
			PlayerProfile.openCrates(player, card.CrateReward)
		end
		return true, "Reward Claimed!"

	elseif category == "ClaimFreeGift" then
		if data.FreeGiftClaimed then
			return false, "Already claimed"
		end
		data.FreeGiftClaimed = true
		data.Coins += Config.FreeGift.CashReward
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
		if Config.FreeGift.CrateReward > 0 then
			PlayerProfile.openCrates(player, Config.FreeGift.CrateReward)
		end
		return true, "Free Gift Claimed!"
	end

	return false, "Unsupported action"
end

-- Live Universe 10794658101 GamePasses
local passIdToKey: { [number]: string } = {
	[2134084334] = "DoubleCash",
	[2133493837] = "OmegaDisruptorPass",
	[2133918623] = "ApexCommanderWarRig",
	[2133958643] = "VIPBundle",
}

MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, gamePassId: number, wasPurchased: boolean)
	if not wasPurchased then
		return
	end
	local data = PlayerProfile.get(player)
	local passKey = passIdToKey[gamePassId]
	if not data or not passKey then
		return
	end
	data.OwnedPasses[passKey] = true
	PlayerProfile.applyPassEntitlements(data)
	if passKey == "OmegaDisruptorPass" then
		data.EquippedWeapon = "OmegaDisruptor"
	elseif passKey == "ApexCommanderWarRig" then
		data.EquippedArmor = "ExoArmor"
	elseif passKey == "VIPBundle" then
		if not data.OwnedWeapons.OmegaDisruptor then
			data.EquippedWeapon = "HeavyPulseRifle"
		end
		if not data.OwnedArmors.ExoArmor then
			data.EquippedArmor = "JuggernautVest"
		end
		data.EquippedGrenade = "PlasmaGrenade"
	end
	PlayerProfile.markDirty(player)
	PlayerProfile.syncAttributesAndClient(player)
	PlayerProfile.applyCharacterLoadout(player)
	PlayerProfile.save(player, true)
	Remotes.Toast:FireClient(player, "PREMIUM GEAR UNLOCKED!", "Gold")
end)

-- Live Universe 10794658101 Developer Products
local productRewards: { [number]: { Cash: number, XP: number } } = {
	[3752829129] = { Cash = 1500, XP = 50 },
	[3752829117] = { Cash = 3800, XP = 180 },
	[3752829378] = { Cash = 9500, XP = 350 },
	[3752829124] = { Cash = 28000, XP = 1000 },
}

MarketplaceService.ProcessReceipt = function(receiptInfo: { [string]: any }): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local data = PlayerProfile.waitFor(player)
	if not data then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local purchaseId = tostring(receiptInfo.PurchaseId)
	for _, seen in data.ProcessedReceipts do
		if seen == purchaseId then
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
	end

	local reward = productRewards[receiptInfo.ProductId]
	if not reward then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local usedAsSecondChance = false
	if receiptInfo.ProductId == Config.Fortress.SecondChanceProductId then
		usedAsSecondChance = PlayerProfile.tryConsumeSecondChance(player)
	end

	if usedAsSecondChance then
		-- Second Chance shares this product with the starter cash pack: the buyer always gets the full cash too.
		data.Coins += reward.Cash
	else
		data.Coins += reward.Cash
	end
	PlayerProfile.awardRewards(player, 0, reward.XP, false)

	table.insert(data.ProcessedReceipts, purchaseId)
	while #data.ProcessedReceipts > 40 do
		table.remove(data.ProcessedReceipts, 1)
	end
	PlayerProfile.markDirty(player)
	PlayerProfile.syncAttributesAndClient(player)
	if not RunService:IsStudio() and not PlayerProfile.save(player, true) then
		-- Roblox will retry the receipt later; ProcessedReceipts prevents granting it twice.
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if usedAsSecondChance then
		Remotes.Toast:FireClient(player, string.format("SECOND CHANCE + $%s CASH!", tostring(reward.Cash)), "Gold")
	else
		Remotes.Toast:FireClient(player, string.format("+$%d CASH ADDED!", reward.Cash), "Gold")
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

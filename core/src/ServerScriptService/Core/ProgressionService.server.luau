--!strict
-- Handles player profile lifecycle, ShopAction purchases/equips (Weapons, Vehicles, Armors, Upgrades),
-- GamePass completions, idempotent ProcessReceipt for Developer Products, and periodic auto-save.
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Core.Config)
local Remotes = require(ReplicatedStorage.Core.Remotes)
local PlayerProfile = require(script.Parent.PlayerProfile)

--------------------------------------------------------------------------------
-- Player Join / Leave / Auto-Save
--------------------------------------------------------------------------------

local function onPlayerAdded(player: Player)
	if player:GetAttribute("Location") == nil then
		player:SetAttribute("Location", "Lobby")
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

--------------------------------------------------------------------------------
-- Remotes: GetProfile & ShopAction
--------------------------------------------------------------------------------

Remotes.GetProfile.OnServerInvoke = function(player: Player)
	return PlayerProfile.waitFor(player)
end

Remotes.IntroAction.OnServerEvent:Connect(function(player: Player, action: any)
	local data = PlayerProfile.get(player)
	if not data then
		return
	end
	if action == "FinishedIntro" then
		data.SeenIntro = true
		PlayerProfile.markDirty(player)
		player:SetAttribute("PlayingIntro", false)
		PlayerProfile.syncAttributesAndClient(player)
		PlayerProfile.applyCharacterLoadout(player)
	elseif action == "TutorialShotDone" then
		if not data.TutorialShotDone then
			data.TutorialShotDone = true
			PlayerProfile.markDirty(player)
			PlayerProfile.syncAttributesAndClient(player)
		end
	end
end)

Remotes.ShopAction.OnServerInvoke = function(player: Player, category: any, itemId: any): (boolean, string)
	if type(category) ~= "string" or type(itemId) ~= "string" then
		return false, "Invalid request"
	end
	local data = PlayerProfile.get(player)
	if not data then
		return false, "Profile loading"
	end

	if category == "Weapon" then
		local def = Config.getWeapon(itemId)
		if not def then
			return false, "Unknown blaster"
		end
		if not data.OwnedWeapons[itemId] then
			if data.Level < def.MinLevel then
				return false, string.format("Requires Level %d", def.MinLevel)
			end
			if data.Coins < def.CostCoins then
				return false, string.format("Need %d Coins", def.CostCoins)
			end
			data.Coins -= def.CostCoins
			data.OwnedWeapons[itemId] = true
		end
		data.EquippedWeapon = itemId
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
		PlayerProfile.applyCharacterLoadout(player)
		return true, "Equipped " .. def.Name

	elseif category == "Vehicle" then
		local def = Config.getVehicle(itemId)
		if not def then
			return false, "Unknown vehicle"
		end
		if not data.OwnedVehicles[itemId] then
			if data.Level < def.MinLevel then
				return false, string.format("Requires Level %d", def.MinLevel)
			end
			if data.Coins < def.CostCoins then
				return false, string.format("Need %d Coins", def.CostCoins)
			end
			data.Coins -= def.CostCoins
			data.OwnedVehicles[itemId] = true
		end
		data.EquippedVehicle = itemId
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
		-- If player is already deployed in Leo's City, notify Vehicle service via attribute
		if player:GetAttribute("Location") == "City" then
			Remotes.Toast:FireClient(player, def.Name .. " selected! Step onto the Street Car Pad to drive.", "Mint")
		end
		return true, "Selected " .. def.Name

	elseif category == "Armor" then
		local def = Config.getArmor(itemId)
		if not def then
			return false, "Unknown armor"
		end
		if not data.OwnedArmors[itemId] then
			if data.Level < def.MinLevel then
				return false, string.format("Requires Level %d", def.MinLevel)
			end
			if data.Coins < def.CostCoins then
				return false, string.format("Need %d Coins", def.CostCoins)
			end
			data.Coins -= def.CostCoins
			data.OwnedArmors[itemId] = true
		end
		data.EquippedArmor = itemId
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
		PlayerProfile.applyCharacterLoadout(player)
		return true, "Equipped " .. def.Name

	elseif category == "Upgrade" then
		local trackFound: Config.UpgradeTrackDef? = nil
		for _, t in Config.UpgradeTracks do
			if t.Id == itemId then
				trackFound = t
				break
			end
		end
		if not trackFound then
			return false, "Unknown upgrade"
		end
		local cur = data.Upgrades[itemId] or 0
		if cur >= trackFound.MaxLevel then
			return false, "Max level reached"
		end
		local cost = Config.getUpgradeCost(itemId, cur)
		if data.Coins < cost then
			return false, string.format("Need %d Coins", cost)
		end
		data.Coins -= cost
		data.Upgrades[itemId] = cur + 1
		PlayerProfile.markDirty(player)
		PlayerProfile.syncAttributesAndClient(player)
		PlayerProfile.applyCharacterLoadout(player)
		return true, string.format("%s Lv.%d!", trackFound.Name, cur + 1)
	end

	return false, "Unsupported action"
end

--------------------------------------------------------------------------------
-- MarketplaceService: GamePasses & Developer Products
--------------------------------------------------------------------------------

local passIdToKey: { [number]: string } = {
	[2134084334] = "DoubleCash",
	[2133493837] = "OmegaDisruptorPass",
	[2134036319] = "ExoticCyberHover",
	[2133892540] = "NebulaHypercar",
	[2133918623] = "ApexCommanderExo",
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

	if passKey == "OmegaDisruptorPass" or passKey == "VIPBundle" then
		data.EquippedWeapon = "OmegaDisruptor"
	end
	if passKey == "ExoticCyberHover" or passKey == "VIPBundle" then
		data.EquippedVehicle = "CyberInterceptor"
	elseif passKey == "NebulaHypercar" then
		data.EquippedVehicle = "ApexSupercar"
	end
	if passKey == "ApexCommanderExo" or passKey == "VIPBundle" then
		data.EquippedArmor = "ApexExoArmor"
	end

	PlayerProfile.markDirty(player)
	PlayerProfile.syncAttributesAndClient(player)
	PlayerProfile.applyCharacterLoadout(player)
	PlayerProfile.save(player, true)
	Remotes.Toast:FireClient(player, "VIP Pass Unlocked! Gear added to your loadout.", "Gold")
end)

local productGrants: { [number]: { Coins: number, XP: number, Label: string } } = {
	[3752829129] = { Coins = 1200, XP = 0, Label = "Starter Coin Crate" },
	[3752829117] = { Coins = 3200, XP = 350, Label = "Tactical Supply Cache" },
	[3752829378] = { Coins = 8000, XP = 0, Label = "Commander Coin Vault" },
	[3752829124] = { Coins = 24000, XP = 1500, Label = "Mega Defense Treasury" },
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
	if table.find(data.ProcessedReceipts, purchaseId) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end

	local grant = productGrants[receiptInfo.ProductId]
	if not grant then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	data.Coins += grant.Coins
	data.XP += grant.XP
	while data.XP >= Config.getXpForNextLevel(data.Level) do
		data.XP -= Config.getXpForNextLevel(data.Level)
		data.Level += 1
		data.Coins += Config.getMilestonePrizeCoins(data.Level)
	end

	table.insert(data.ProcessedReceipts, purchaseId)
	while #data.ProcessedReceipts > 40 do
		table.remove(data.ProcessedReceipts, 1)
	end

	PlayerProfile.markDirty(player)
	PlayerProfile.syncAttributesAndClient(player)
	PlayerProfile.save(player, true)
	Remotes.Toast:FireClient(player, string.format("%s Delivered! +%d Coins", grant.Label, grant.Coins), "Gold")
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

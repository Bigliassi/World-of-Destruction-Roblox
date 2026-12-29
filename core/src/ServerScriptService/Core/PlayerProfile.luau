--!strict
-- Shared server module holding per-player profile data, DataStore persistence ("User_" .. UserId
-- with RTBF userIds metadata), weapon/armor loadout application, and coin/XP milestone awards.
local DataStoreService = game:GetService("DataStoreService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Core.Config)
local Remotes = require(ReplicatedStorage.Core.Remotes)

local STORE_NAME = "WODCoreProfile_v1"

export type ProfileData = {
	Coins: number,
	Level: number,
	XP: number,
	HighestWave: number,
	RescuesCompleted: number,
	SpaceshipsCleared: number,
	SeenIntro: boolean,
	TutorialShotDone: boolean,
	EquippedWeapon: string,
	EquippedVehicle: string,
	EquippedArmor: string,
	OwnedWeapons: { [string]: boolean },
	OwnedVehicles: { [string]: boolean },
	OwnedArmors: { [string]: boolean },
	OwnedPasses: { [string]: boolean },
	Upgrades: { [string]: number },
	ProcessedReceipts: { string },
}

local PlayerProfile = {}

local profiles: { [Player]: ProfileData } = {}
local dirty: { [Player]: boolean } = {}

local dataStore: GlobalDataStore? = nil
pcall(function()
	dataStore = DataStoreService:GetDataStore(STORE_NAME)
end)

local function makeDefaultProfile(): ProfileData
	return {
		Coins = Config.Player.StartingCoins,
		Level = 1,
		XP = 0,
		HighestWave = 0,
		RescuesCompleted = 0,
		SpaceshipsCleared = 0,
		SeenIntro = false,
		TutorialShotDone = false,
		EquippedWeapon = "AutoBlaster",
		EquippedVehicle = "CivicSedan",
		EquippedArmor = "RecruitVest",
		OwnedWeapons = { AutoBlaster = true },
		OwnedVehicles = { CivicSedan = true },
		OwnedArmors = { RecruitVest = true },
		OwnedPasses = {},
		Upgrades = {
			WeaponPower = 0,
			SprintBoots = 0,
			CoinMagnet = 0,
		},
		ProcessedReceipts = {},
	}
end

local function reconcile(raw: any): ProfileData
	local def = makeDefaultProfile()
	if type(raw) ~= "table" then
		return def
	end
	if type(raw.Coins) == "number" then
		def.Coins = math.max(0, math.floor(raw.Coins))
	end
	if type(raw.Level) == "number" then
		def.Level = math.max(1, math.floor(raw.Level))
	end
	if type(raw.XP) == "number" then
		def.XP = math.max(0, math.floor(raw.XP))
	end
	if type(raw.HighestWave) == "number" then
		def.HighestWave = math.max(0, math.floor(raw.HighestWave))
	end
	if type(raw.RescuesCompleted) == "number" then
		def.RescuesCompleted = math.max(0, math.floor(raw.RescuesCompleted))
	end
	if type(raw.SpaceshipsCleared) == "number" then
		def.SpaceshipsCleared = math.max(0, math.floor(raw.SpaceshipsCleared))
	end
	if type(raw.SeenIntro) == "boolean" then
		def.SeenIntro = raw.SeenIntro
	end
	if type(raw.TutorialShotDone) == "boolean" then
		def.TutorialShotDone = raw.TutorialShotDone
	end
	if type(raw.OwnedWeapons) == "table" then
		for k, v in raw.OwnedWeapons do
			if type(k) == "string" and v == true and Config.getWeapon(k) then
				def.OwnedWeapons[k] = true
			end
		end
	end
	if type(raw.OwnedVehicles) == "table" then
		for k, v in raw.OwnedVehicles do
			if type(k) == "string" and v == true and Config.getVehicle(k) then
				def.OwnedVehicles[k] = true
			end
		end
	end
	if type(raw.OwnedArmors) == "table" then
		for k, v in raw.OwnedArmors do
			if type(k) == "string" and v == true and Config.getArmor(k) then
				def.OwnedArmors[k] = true
			end
		end
	end
	if type(raw.OwnedPasses) == "table" then
		for k, v in raw.OwnedPasses do
			if type(k) == "string" and v == true then
				def.OwnedPasses[k] = true
			end
		end
	end
	if type(raw.Upgrades) == "table" then
		for _, track in Config.UpgradeTracks do
			local lvl = raw.Upgrades[track.Id]
			if type(lvl) == "number" then
				def.Upgrades[track.Id] = math.clamp(math.floor(lvl), 0, track.MaxLevel)
			end
		end
	end
	if type(raw.EquippedWeapon) == "string" and def.OwnedWeapons[raw.EquippedWeapon] then
		def.EquippedWeapon = raw.EquippedWeapon
	end
	if type(raw.EquippedVehicle) == "string" and def.OwnedVehicles[raw.EquippedVehicle] then
		def.EquippedVehicle = raw.EquippedVehicle
	end
	if type(raw.EquippedArmor) == "string" and def.OwnedArmors[raw.EquippedArmor] then
		def.EquippedArmor = raw.EquippedArmor
	end
	if type(raw.ProcessedReceipts) == "table" then
		for _, id in raw.ProcessedReceipts do
			if type(id) == "string" then
				table.insert(def.ProcessedReceipts, id)
			end
		end
	end
	return def
end

function PlayerProfile.get(player: Player): ProfileData?
	return profiles[player]
end

function PlayerProfile.waitFor(player: Player): ProfileData?
	local deadline = os.clock() + 8
	while player.Parent and not profiles[player] and os.clock() < deadline do
		task.wait(0.05)
	end
	return profiles[player]
end

function PlayerProfile.applyPassEntitlements(data: ProfileData)
	if data.OwnedPasses.VIPBundle then
		data.OwnedPasses.DoubleCash = true
		data.OwnedPasses.OmegaDisruptorPass = true
		data.OwnedPasses.ExoticCyberHover = true
		data.OwnedPasses.ApexCommanderExo = true
	end
	if data.OwnedPasses.OmegaDisruptorPass then
		data.OwnedWeapons.OmegaDisruptor = true
	end
	if data.OwnedPasses.ExoticCyberHover then
		data.OwnedVehicles.CyberInterceptor = true
	end
	if data.OwnedPasses.NebulaHypercar then
		data.OwnedVehicles.ApexSupercar = true
	end
	if data.OwnedPasses.ApexCommanderExo then
		data.OwnedArmors.ApexExoArmor = true
	end
end

function PlayerProfile.syncAttributesAndClient(player: Player)
	local data = profiles[player]
	if not data then
		return
	end
	player:SetAttribute("Coins", data.Coins)
	player:SetAttribute("Level", data.Level)
	player:SetAttribute("XP", data.XP)
	player:SetAttribute("NextXP", Config.getXpForNextLevel(data.Level))
	player:SetAttribute("RankTitle", Config.getRankTitle(data.Level))
	player:SetAttribute("EquippedWeapon", data.EquippedWeapon)
	player:SetAttribute("EquippedVehicle", data.EquippedVehicle)
	player:SetAttribute("EquippedArmor", data.EquippedArmor)
	player:SetAttribute("SeenIntro", data.SeenIntro)
	player:SetAttribute("TutorialShotDone", data.TutorialShotDone)

	local leaderstats = player:FindFirstChild("leaderstats")
	if leaderstats then
		local lvlVal = leaderstats:FindFirstChild("Level") :: IntValue?
		local coinVal = leaderstats:FindFirstChild("Coins") :: IntValue?
		if lvlVal then
			lvlVal.Value = data.Level
		end
		if coinVal then
			coinVal.Value = data.Coins
		end
	end

	Remotes.ProfileUpdated:FireClient(player, data)
end

function PlayerProfile.applyCharacterLoadout(player: Player)
	local data = profiles[player]
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not data or not character or not humanoid or not backpack then
		return
	end

	-- Apply Armor + SprintBoots stats
	local armorDef = Config.getArmor(data.EquippedArmor)
	local bonusHp = if armorDef then armorDef.BonusHealth else 0
	local targetMaxHp = Config.Player.BaseHealth + bonusHp
	local hpRatio = if humanoid.MaxHealth > 0 then math.clamp(humanoid.Health / humanoid.MaxHealth, 0.25, 1) else 1
	humanoid.MaxHealth = targetMaxHp
	humanoid.Health = math.max(humanoid.Health, math.floor(targetMaxHp * hpRatio))

	local sprintLv = data.Upgrades.SprintBoots or 0
	humanoid.WalkSpeed = Config.Player.BaseWalkSpeed * (1 + sprintLv * 0.05)

	-- Only give live blasters when deployed outside Lobby and not playing the intro film
	local location = player:GetAttribute("Location") or "Lobby"
	local playingIntro = player:GetAttribute("PlayingIntro") == true

	for _, child in character:GetChildren() do
		if child:IsA("Tool") then
			child:Destroy()
		end
	end
	for _, child in backpack:GetChildren() do
		if child:IsA("Tool") then
			child:Destroy()
		end
	end

	if location == "Lobby" or playingIntro then
		return
	end

	local weaponTools = ServerStorage:FindFirstChild("WeaponTools")
	local template = weaponTools and weaponTools:FindFirstChild(data.EquippedWeapon)
	if not template then
		template = weaponTools and weaponTools:FindFirstChild("AutoBlaster")
	end
	if template and template:IsA("Tool") then
		local tool = template:Clone()
		local baseDmg = tonumber(tool:GetAttribute("damage")) or 18
		local powerLv = data.Upgrades.WeaponPower or 0
		local scaledDmg = math.floor(baseDmg * (1 + powerLv * 0.06) + 0.5)
		tool:SetAttribute("damage", scaledDmg)
		tool.Parent = backpack
		if humanoid.Health > 0 and not humanoid.Sit then
			humanoid:EquipTool(tool)
		end
	end
end

function PlayerProfile.awardRewards(player: Player, baseCoins: number, baseXp: number, reason: string?, worldOrbPos: Vector3?)
	local data = profiles[player]
	if not data then
		return
	end

	local coinMult = 1 + (data.Upgrades.CoinMagnet or 0) * 0.07
	local xpMult = 1
	if data.OwnedPasses.DoubleCash then
		coinMult *= 2
		xpMult *= 2
	end

	local addCoins = math.max(0, math.floor(baseCoins * coinMult + 0.5))
	local addXp = math.max(0, math.floor(baseXp * xpMult + 0.5))

	data.Coins += addCoins
	data.XP += addXp
	dirty[player] = true

	if worldOrbPos and addCoins > 0 then
		Remotes.RewardOrb:FireClient(player, worldOrbPos, addCoins)
	end

	-- Check level-ups & award Milestone Prizes!
	local leveledUp = false
	local totalPrize = 0
	while data.XP >= Config.getXpForNextLevel(data.Level) do
		data.XP -= Config.getXpForNextLevel(data.Level)
		data.Level += 1
		local prize = Config.getMilestonePrizeCoins(data.Level)
		data.Coins += prize
		totalPrize += prize
		leveledUp = true
	end

	PlayerProfile.syncAttributesAndClient(player)

	if leveledUp then
		Remotes.Toast:FireClient(
			player,
			string.format("LEVEL %d! %s  (+%d Milestone Coins)", data.Level, Config.getRankTitle(data.Level), totalPrize),
			"Gold"
		)
	elseif reason and reason ~= "" then
		Remotes.Toast:FireClient(player, string.format("%s  +%d Coins", reason, addCoins), "Mint")
	end
end

function PlayerProfile.markDirty(player: Player)
	if profiles[player] then
		dirty[player] = true
	end
end

function PlayerProfile.load(player: Player): ProfileData
	local loaded: any = nil
	if dataStore and player.UserId > 0 then
		local key = "User_" .. tostring(player.UserId)
		local ok, res = pcall(function()
			return dataStore:GetAsync(key)
		end)
		if ok then
			loaded = res
		end
	end

	local data = reconcile(loaded)

	-- Check live owned GamePasses asynchronously so returning Robux buyers keep everything
	if player.UserId > 0 then
		for _, offer in Config.VipOffers do
			if offer.Kind == "GamePass" then
				local ok, owns = pcall(function()
					return MarketplaceService:UserOwnsGamePassAsync(player.UserId, offer.RobloxId)
				end)
				if ok and owns then
					data.OwnedPasses[offer.Id] = true
				end
			end
		end
		for _, v in Config.Vehicles do
			if v.GamePassId and v.Id == "ApexSupercar" then
				local ok, owns = pcall(function()
					return MarketplaceService:UserOwnsGamePassAsync(player.UserId, v.GamePassId :: number)
				end)
				if ok and owns then
					data.OwnedPasses.NebulaHypercar = true
				end
			end
		end
	end

	PlayerProfile.applyPassEntitlements(data)
	profiles[player] = data
	dirty[player] = false

	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	leaderstats.Parent = player

	local levelVal = Instance.new("IntValue")
	levelVal.Name = "Level"
	levelVal.Value = data.Level
	levelVal.Parent = leaderstats

	local coinsVal = Instance.new("IntValue")
	coinsVal.Name = "Coins"
	coinsVal.Value = data.Coins
	coinsVal.Parent = leaderstats

	PlayerProfile.syncAttributesAndClient(player)
	return data
end

function PlayerProfile.save(player: Player, force: boolean?)
	local data = profiles[player]
	if not data then
		return
	end
	if not force and not dirty[player] then
		return
	end
	dirty[player] = false
	if dataStore and player.UserId > 0 then
		local key = "User_" .. tostring(player.UserId)
		local userIds = { player.UserId }
		pcall(function()
			dataStore:SetAsync(key, data, userIds)
		end)
	end
end

function PlayerProfile.release(player: Player)
	PlayerProfile.save(player, true)
	profiles[player] = nil
	dirty[player] = nil
end

return PlayerProfile

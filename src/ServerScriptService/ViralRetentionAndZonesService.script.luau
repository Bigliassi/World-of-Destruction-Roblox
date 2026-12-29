--!strict
--[[
	ViralRetentionAndZonesService.script.luau
	World of Destruction (Roblox)

	Physical 3D Interactive Toy & Tier-Progression Courtyard Zones:
	1. HARD CUTS (Retired Clutter & Exploits):
	   - Deleted the $44,200 auto-claiming AFK gift chests (`PLAYTIME_GIFTS`).
	   - Deleted the unsaved/cash-wiping `Rebirth` multiplier loop.
	   - Deleted the floating neon Mario-Kart `DriveCoin` cylinders spawning ahead of the bumper.
	   (RemoteFunctions `ClaimPlaytimeGift` and `RequestRebirth` remain registered as safe no-op
	   stubs so legacy callers never error or hang.)

	2. PHYSICAL 3D TOY & TIERED COURTYARD ZONES (`Workspace.LeoCityViralZones`):
	   - **Mega Shredder Toy Pit**: Drive your vehicle up the industrial DiamondPlate ramp into
	     counter-rotating steel crusher jaws -> metallic crunch sparks & flying car-colored scrap ->
	     awards `+$450` Cash + auto-respawns a fresh vehicle at the exit apron (`30s` per-player
	     cooldown so it is a fun physical toy, never an infinite-cash exploit).
	   - **Off-Avenue Gold Bank Courtyard (Tier 2 Breakable Gate)**: Tucked off the main roadway in
	     Gold Bullion Vault Row; sealed by a physical destructible `GoldBankGate` (`RequiredTier = 2`)
	     guarding 6 high-value Gold Bullion / ATM smash targets (`RequiredTier = 2`).
	   - **Off-Avenue Diamond Vault Courtyard (Tier 4 Breakable Gate)**: Tucked off the main roadway
	     in the outer Gold Vault / Ironclad Harbor Heavy Zone; sealed by a heavy destructible
	     `DiamondVaultGate` (`RequiredTier = 4`) guarding 6 `ReinforcedVaultSafe` diamond targets
	     (`RequiredTier = 4`).
]]

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local SharedFolder = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(SharedFolder:WaitForChild("GameConfig"))
local NPCAppearanceFactory = require(SharedFolder:WaitForChild("NPCAppearanceFactory"))
local Remotes = require(SharedFolder:WaitForChild("Remotes"))
local VehicleCatalog = require(SharedFolder:WaitForChild("VehicleCatalog"))

--------------------------------------------------------------------------------
-- Cleanup legacy folders (DriveCoins, old ViralZones & old SafeShelters)
--------------------------------------------------------------------------------
local legacyCoins = Workspace:FindFirstChild("WoDDriveCoins")
if legacyCoins then
	legacyCoins:Destroy()
end

local existingZones = Workspace:FindFirstChild("LeoCityViralZones")
if existingZones then
	existingZones:Destroy()
end

local existingShelters = Workspace:FindFirstChild("LeoCitySafeShelters")
if existingShelters then
	existingShelters:Destroy()
end

local existingCommandLobby = Workspace:FindFirstChild("CommandLobbyBase")
if existingCommandLobby then
	existingCommandLobby:Destroy()
end

local existingLeoCommandLobby = Workspace:FindFirstChild("LeoCityCommandLobby")
if existingLeoCommandLobby then
	existingLeoCommandLobby:Destroy()
end

--------------------------------------------------------------------------------
-- Remotes (Safe stubs for retired AFK gifts/rebirth + active feedback remotes)
--------------------------------------------------------------------------------
local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
if not (remotesFolder and remotesFolder:IsA("Folder")) then
	local f = Instance.new("Folder")
	f.Name = "Remotes"
	f.Parent = ReplicatedStorage
	remotesFolder = f
end

local function ensureRemoteFunction(name: string): RemoteFunction
	local existing = (remotesFolder :: Folder):FindFirstChild(name)
	if existing and existing:IsA("RemoteFunction") then
		return existing
	end
	local rf = Instance.new("RemoteFunction")
	rf.Name = name
	rf.Parent = remotesFolder
	return rf
end

local function ensureRemoteEvent(name: string): RemoteEvent
	local existing = (remotesFolder :: Folder):FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	local re = Instance.new("RemoteEvent")
	re.Name = name
	re.Parent = remotesFolder
	return re
end

local claimPlaytimeGiftRF = ensureRemoteFunction("ClaimPlaytimeGift")
local requestRebirthRF = ensureRemoteFunction("RequestRebirth")
local NotificationRemote = ensureRemoteEvent("Notification")
local StyleCalloutRemote = ensureRemoteEvent("StyleCallout")
local WalletUpdatedRemote = ensureRemoteEvent("WalletUpdated")
local SpawnCoinBurstFXRemote = ensureRemoteEvent("SpawnCoinBurstFX")
local SquadDeployNowRemote = ensureRemoteEvent("SquadDeployNow")
local ReturnToCommandLobbyRemote = ensureRemoteEvent("ReturnToCommandLobby")

requestRebirthRF.OnServerInvoke = function(_player: Player)
	return {
		Success = false,
		Disabled = true,
		Message = "Rebirth retired -- progress through the 8-District Ironhaven Demolition Championship!",
	}
end

--------------------------------------------------------------------------------
-- Economy, Hangar Daily Rewards, Free Gift, Supply Boxes & Vehicle Helpers
--------------------------------------------------------------------------------
local SHREDDER_REWARD_CASH = 450
local SHREDDER_COOLDOWN_SEC = 30.0

local shredderCooldownUntil: { [number]: number } = {}
local shredderNotifyUntil: { [number]: number } = {}
local shreddingLock: { [number]: boolean } = {}

local function getPlayerCash(player: Player): number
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

local function awardZoneCash(player: Player, amount: number, reason: string)
	local addCashBindable = ServerStorage:FindFirstChild("AddCashEvent")
	if addCashBindable and addCashBindable:IsA("BindableEvent") then
		addCashBindable:Fire(player, amount, reason)
	else
		local newCash = math.max(0, getPlayerCash(player) + amount)
		player:SetAttribute("Cash", newCash)
		local ls = player:FindFirstChild("leaderstats")
		local cashVal = ls and ls:FindFirstChild("Cash")
		if cashVal and cashVal:IsA("IntValue") then
			cashVal.Value = newCash
		end
		WalletUpdatedRemote:FireClient(player, newCash, amount, reason)
	end
end

local function addPlayerAlienCores(player: Player, deltaCores: number): number
	local curCores = math.max(0, math.floor(tonumber(player:GetAttribute("AlienCores")) or 0))
	local nextCores = math.max(0, curCores + math.floor(deltaCores))
	player:SetAttribute("AlienCores", nextCores)
	local ls = player:FindFirstChild("leaderstats")
	if ls then
		for _, coreName in ipairs({ "AlienCores", "Cores" }) do
			local coreVal = ls:FindFirstChild(coreName)
			if coreVal and coreVal:IsA("IntValue") then
				coreVal.Value = nextCores
			end
		end
	end
	return nextCores
end

local function trimToken(raw: string): string
	return (string.gsub(raw, "^%s*(.-)%s*$", "%1"))
end

local function unlockPlayerCatalogItem(
	player: Player,
	attrName: string,
	starterDefault: string,
	itemId: string
): boolean
	if itemId == "" or itemId == starterDefault then
		return false
	end
	local rawAttr = player:GetAttribute(attrName)
	if type(rawAttr) == "string" and string.sub(trimToken(rawAttr), 1, 1) == "[" then
		local okDec, decoded = pcall(function()
			return HttpService:JSONDecode(rawAttr)
		end)
		if okDec and type(decoded) == "table" then
			local hasStarter = false
			for _, entry in ipairs(decoded) do
				local s = tostring(entry)
				if s == starterDefault then
					hasStarter = true
				end
				if s == itemId then
					return false
				end
			end
			if not hasStarter and starterDefault ~= "" then
				table.insert(decoded, 1, starterDefault)
			end
			table.insert(decoded, itemId)
			local okEnc, encoded = pcall(function()
				return HttpService:JSONEncode(decoded)
			end)
			if okEnc and type(encoded) == "string" then
				player:SetAttribute(attrName, encoded)
				return true
			end
		end
	end

	local list: { string } = {}
	local seen: { [string]: boolean } = {}
	if starterDefault ~= "" then
		table.insert(list, starterDefault)
		seen[starterDefault] = true
	end
	if type(rawAttr) == "string" and rawAttr ~= "" then
		for token in string.gmatch(rawAttr, "[^,]+") do
			local cleaned = trimToken(token)
			cleaned = (string.gsub(cleaned, '^"(.-)"$', "%1"))
			if cleaned ~= "" and not seen[cleaned] then
				seen[cleaned] = true
				table.insert(list, cleaned)
			end
		end
	end
	if seen[itemId] then
		return false
	end
	table.insert(list, itemId)
	player:SetAttribute(attrName, table.concat(list, ","))
	return true
end

type SupplyBoxPoolEntry = {
	Kind: string,
	Id: string,
}

local SUPPLY_BOX_POOLS: { [string]: { SupplyBoxPoolEntry } } = {
	COMMON = {
		{ Kind = "Vehicle", Id = "Sedan" },
		{ Kind = "Vehicle", Id = "Muscle" },
		{ Kind = "Vehicle", Id = "Rally" },
		{ Kind = "Weapon", Id = "DualShockPistols" },
		{ Kind = "Weapon", Id = "PulseRifle" },
		{ Kind = "Weapon", Id = "ScatterShotgun" },
		{ Kind = "Weapon", Id = "EMPStunCarbine" },
	},
	RARE = {
		{ Kind = "Vehicle", Id = "SUV" },
		{ Kind = "Vehicle", Id = "Pickup" },
		{ Kind = "Vehicle", Id = "Sports" },
		{ Kind = "Weapon", Id = "BurstMarksmanAR" },
		{ Kind = "Weapon", Id = "CryoBeam" },
		{ Kind = "Weapon", Id = "AcidBioRifle" },
		{ Kind = "Weapon", Id = "CryoFreezeCannon" },
	},
	EPIC = {
		{ Kind = "Vehicle", Id = "Van" },
		{ Kind = "Vehicle", Id = "MonsterTruck" },
		{ Kind = "Vehicle", Id = "SemiTruck" },
		{ Kind = "Vehicle", Id = "ValkyrieBuggy" },
		{ Kind = "Weapon", Id = "HeavyPlasmaCannon" },
		{ Kind = "Weapon", Id = "TeslaCaster" },
		{ Kind = "Weapon", Id = "LaserMinigun" },
		{ Kind = "Weapon", Id = "RocketPodLauncher" },
	},
	GODLY = {
		{ Kind = "Vehicle", Id = "Bulldozer" },
		{ Kind = "Vehicle", Id = "WreckerCrane" },
		{ Kind = "Vehicle", Id = "ApexLeviathan" },
		{ Kind = "Vehicle", Id = "RailgunTank" },
		{ Kind = "Weapon", Id = "QuantumRailgun" },
		{ Kind = "Weapon", Id = "SniperGaussRifle" },
		{ Kind = "Weapon", Id = "VoidSingularityRifle" },
		{ Kind = "Weapon", Id = "SolarAnnihilator" },
	},
}

local DUPLICATE_SALVAGE_BY_RARITY: { [string]: { Cash: number, Cores: number } } = {
	COMMON = { Cash = 200, Cores = 1 },
	RARE = { Cash = 550, Cores = 3 },
	EPIC = { Cash = 1400, Cores = 7 },
	GODLY = { Cash = 4000, Cores = 18 },
}

local supplyBoxRng = Random.new()

local function rollSupplyBoxRarity(): string
	local roll = supplyBoxRng:NextNumber() * 100.0
	if roll < 58.0 then
		return "COMMON"
	elseif roll < 85.0 then
		return "RARE"
	elseif roll < 96.0 then
		return "EPIC"
	else
		return "GODLY"
	end
end

local function resolveSupplyItemNames(kind: string, itemId: string): (string, string, number)
	if kind == "Vehicle" then
		local vCfg = if type(GameConfig.GetVehicleConfig) == "function"
			then GameConfig.GetVehicleConfig(itemId)
			else nil
		if type(vCfg) == "table" then
			local disp = tostring(vCfg.DisplayName or vCfg.Name or itemId)
			local short = tostring(vCfg.ShortName or disp)
			local tier = tonumber(vCfg.BaseSmashTier or vCfg.SmashTier or vCfg.Tier) or 1
			return disp, short, tier
		end
		local catCfg = VehicleCatalog.GetConfig(itemId)
		return tostring(catCfg.DisplayName or itemId), tostring(catCfg.ShortDisplayName or catCfg.DisplayName or itemId), tonumber(catCfg.BaseSmashTier) or 1
	else
		local wCfg = if type(GameConfig.GetWeaponConfig) == "function"
			then GameConfig.GetWeaponConfig(itemId)
			else (GameConfig.Weapons and GameConfig.Weapons[itemId])
		if type(wCfg) == "table" then
			local disp = tostring(wCfg.DisplayName or wCfg.Name or itemId)
			local short = tostring(wCfg.ShortName or disp)
			local tier = tonumber(wCfg.Tier or wCfg.Level) or 1
			return disp, short, tier
		end
		return itemId, itemId, 1
	end
end

local DAILY_REWARD_SCHEDULE: { { Cash: number, Boxes: number, BoostAttr: string?, BoostSec: number? } } = {
	[1] = { Cash = 2500, Boxes = 0 },
	[2] = { Cash = 2000, Boxes = 0, BoostAttr = "DoubleXPBoostUntil", BoostSec = 600 },
	[3] = { Cash = 5000, Boxes = 0 },
	[4] = { Cash = 3500, Boxes = 0, BoostAttr = "DoubleCashBoostUntil", BoostSec = 600 },
	[5] = { Cash = 4000, Boxes = 1 },
	[6] = { Cash = 7500, Boxes = 0 },
	[7] = { Cash = 10000, Boxes = 2 },
}

claimPlaytimeGiftRF.OnServerInvoke = function(player: Player, actionOrIndex: any, extraArg: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or player.Parent ~= Players then
		return {
			Success = false,
			Message = "Invalid player session.",
		}
	end

	if type(actionOrIndex) == "string" then
		if actionOrIndex == "GetHangarRewardsState" then
			return {
				Success = true,
				DailyDay = math.clamp(math.floor(tonumber(player:GetAttribute("DailyRewardDay")) or 1), 1, 7),
				CanClaimDaily = (player:GetAttribute("DailyRewardClaimedSession") ~= true),
				FreeGiftClaimed = (player:GetAttribute("FreeGiftClaimed") == true),
				SupplyBoxes = math.max(0, math.floor(tonumber(player:GetAttribute("OwnedSupplyBoxes")) or 0)),
			}
		elseif actionOrIndex == "ClaimDailyReward" then
			if player:GetAttribute("DailyRewardClaimedSession") == true then
				return {
					Success = false,
					Message = "Already claimed today!",
				}
			end

			local day = math.clamp(math.floor(tonumber(player:GetAttribute("DailyRewardDay")) or 1), 1, 7)
			local rewardSpec = DAILY_REWARD_SCHEDULE[day] or DAILY_REWARD_SCHEDULE[1]
			local cashAmt = rewardSpec.Cash
			local boxesBonus = rewardSpec.Boxes

			if rewardSpec.BoostAttr and rewardSpec.BoostSec then
				local nowUnix = os.time()
				local existingUntil = tonumber(player:GetAttribute(rewardSpec.BoostAttr)) or 0
				local baseTime = math.max(nowUnix, existingUntil)
				player:SetAttribute(rewardSpec.BoostAttr, baseTime + rewardSpec.BoostSec)
			end

			if boxesBonus > 0 then
				local curBoxes = math.max(0, math.floor(tonumber(player:GetAttribute("OwnedSupplyBoxes")) or 0))
				player:SetAttribute("OwnedSupplyBoxes", curBoxes + boxesBonus)
			end

			awardZoneCash(player, cashAmt, "DailyReward")
			player:SetAttribute("DailyRewardClaimedSession", true)
			local nextDay = (day % 7) + 1
			player:SetAttribute("DailyRewardDay", nextDay)
			SpawnCoinBurstFXRemote:FireClient(player, cashAmt)

			return {
				Success = true,
				DayClaimed = day,
				CashAwarded = cashAmt,
				BoxesAwarded = boxesBonus,
				NextDay = nextDay,
				SupplyBoxes = math.max(0, math.floor(tonumber(player:GetAttribute("OwnedSupplyBoxes")) or 0)),
			}
		elseif actionOrIndex == "ClaimFreeGift" then
			if player:GetAttribute("FreeGiftClaimed") == true then
				return {
					Success = false,
					Message = "Free gift already claimed!",
				}
			end

			player:SetAttribute("FreeGiftClaimed", true)
			awardZoneCash(player, 5000, "FreeGift")
			addPlayerAlienCores(player, 6)
			local curBoxes = math.max(0, math.floor(tonumber(player:GetAttribute("OwnedSupplyBoxes")) or 0))
			local updatedBoxes = curBoxes + 2
			player:SetAttribute("OwnedSupplyBoxes", updatedBoxes)
			SpawnCoinBurstFXRemote:FireClient(player, 5000)

			return {
				Success = true,
				CashAwarded = 5000,
				CoresAwarded = 6,
				BoxesAwarded = 2,
				SupplyBoxes = updatedBoxes,
			}
		elseif actionOrIndex == "OpenSupplyBox" then
			local rawCount = tonumber(extraArg)
			local count = if rawCount == 10 then 10 elseif rawCount == 3 then 3 else 1
			local cost = if count == 10 then 3900 elseif count == 3 then 1250 else 450

			local ownedBoxes = math.max(0, math.floor(tonumber(player:GetAttribute("OwnedSupplyBoxes")) or 0))
			local usedFreeBoxes = false
			if ownedBoxes >= count then
				ownedBoxes -= count
				player:SetAttribute("OwnedSupplyBoxes", ownedBoxes)
				cost = 0
				usedFreeBoxes = true
			else
				local curCash = getPlayerCash(player)
				if curCash < cost then
					return {
						Success = false,
						InsufficientCash = true,
						Cost = cost,
						Cash = curCash,
						SupplyBoxes = ownedBoxes,
					}
				end
				awardZoneCash(player, -cost, "SupplyBoxOpen")
			end

			local rolledList = {}
			local totalDupCash = 0
			local totalDupCores = 0
			local curEquippedVeh = tostring(player:GetAttribute("EquippedVehicle") or GameConfig.StarterVehicle or "Compact")
			local _, _, curEquippedVehTier = resolveSupplyItemNames("Vehicle", curEquippedVeh)

			for _ = 1, count do
				local rarity = rollSupplyBoxRarity()
				local pool = SUPPLY_BOX_POOLS[rarity] or SUPPLY_BOX_POOLS.COMMON
				local picked = pool[supplyBoxRng:NextInteger(1, #pool)]
				local displayName, shortName, itemTier = resolveSupplyItemNames(picked.Kind, picked.Id)

				local isNewUnlock: boolean
				if picked.Kind == "Vehicle" then
					isNewUnlock = unlockPlayerCatalogItem(
						player,
						"UnlockedVehicles",
						tostring(GameConfig.StarterVehicle or "Compact"),
						picked.Id
					)
					if isNewUnlock and itemTier >= curEquippedVehTier then
						curEquippedVeh = picked.Id
						curEquippedVehTier = itemTier
						player:SetAttribute("EquippedVehicle", picked.Id)
					end
				else
					isNewUnlock = unlockPlayerCatalogItem(
						player,
						"UnlockedWeapons",
						tostring(GameConfig.StarterWeapon or "StarterBlaster"),
						picked.Id
					)
				end

				local dupCash = 0
				local dupCores = 0
				if not isNewUnlock then
					local salvage = DUPLICATE_SALVAGE_BY_RARITY[rarity] or DUPLICATE_SALVAGE_BY_RARITY.COMMON
					dupCash = salvage.Cash
					dupCores = salvage.Cores
					totalDupCash += dupCash
					totalDupCores += dupCores
				end

				table.insert(rolledList, {
					Id = picked.Id,
					ItemId = picked.Id,
					Kind = picked.Kind,
					Type = picked.Kind,
					Name = displayName,
					DisplayName = displayName,
					ShortName = shortName,
					Rarity = rarity,
					Tier = itemTier,
					IsNew = isNewUnlock,
					IsDuplicate = not isNewUnlock,
					DuplicateCash = dupCash,
					DuplicateCores = dupCores,
				})
			end

			if totalDupCash > 0 then
				awardZoneCash(player, totalDupCash, "SupplyBoxDuplicate")
			end
			if totalDupCores > 0 then
				addPlayerAlienCores(player, totalDupCores)
			end
			if totalDupCash > 0 then
				SpawnCoinBurstFXRemote:FireClient(player, totalDupCash)
			end

			return {
				Success = true,
				Count = count,
				UsedFreeBoxes = usedFreeBoxes,
				Cost = cost,
				DuplicateCashAwarded = totalDupCash,
				DuplicateCoresAwarded = totalDupCores,
				RolledItems = rolledList,
				Cash = getPlayerCash(player),
				SupplyBoxes = math.max(0, math.floor(tonumber(player:GetAttribute("OwnedSupplyBoxes")) or 0)),
			}
		end
	end

	-- Legacy numeric index / retired AFK playtime gift fallback
	return {
		Success = false,
		Disabled = true,
		Message = "AFK gifts retired -- smash props, cars, and district targets to earn cash!",
	}
end

local function isPlayerDeployedInCity(plr: Player): boolean
	if plr:GetAttribute("InCommandLobby") == true then
		return false
	end
	local char = plr.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if hrp and hrp:IsA("BasePart") then
		return hrp.Position.Y < 240.0
	end
	return plr:GetAttribute("HasDeployedOnce") == true
end

local function hasAnyDeployedPlayerInCity(): boolean
	for _, plr in ipairs(Players:GetPlayers()) do
		if isPlayerDeployedInCity(plr) then
			return true
		end
	end
	return false
end

local function findVehicleAndDriver(hit: BasePart): (Model?, Player?)
	if hit.Anchored or hit:GetAttribute("WoDDebris") == true then
		return nil, nil
	end
	local current: Instance? = hit
	local vehModel: Model? = nil
	while current and current ~= Workspace do
		if current:IsA("Model") then
			if current:FindFirstChildOfClass("Humanoid") then
				return nil, nil
			end
			if current:GetAttribute("OwnerUserId") ~= nil or current:FindFirstChildWhichIsA("VehicleSeat", true) then
				vehModel = current
				break
			end
		end
		current = current.Parent
	end
	if not vehModel then
		return nil, nil
	end

	-- 1) Check seated occupant first
	local seat = vehModel:FindFirstChildWhichIsA("VehicleSeat", true)
	if seat and seat.Occupant and seat.Occupant.Parent then
		local p = Players:GetPlayerFromCharacter(seat.Occupant.Parent)
		if p and isPlayerDeployedInCity(p) then
			return vehModel, p
		end
	end

	-- 2) Fallback to OwnerUserId / name prefix ONLY for players actively deployed in Leo's City
	local ownerId = tonumber(vehModel:GetAttribute("OwnerUserId"))
	if ownerId then
		local p = Players:GetPlayerByUserId(ownerId)
		if p and isPlayerDeployedInCity(p) then
			return vehModel, p
		end
	end
	for _, p in ipairs(Players:GetPlayers()) do
		if isPlayerDeployedInCity(p) then
			local prefix = p.Name .. "_"
			if string.sub(vehModel.Name, 1, #prefix) == prefix then
				return vehModel, p
			end
		end
	end
	return nil, nil
end

local function sampleVehicleColor(veh: Model): Color3
	for _, desc in ipairs(veh:GetDescendants()) do
		if desc:IsA("BasePart") and desc.Transparency < 0.5 then
			local n = string.lower(desc.Name)
			if string.find(n, "body") or string.find(n, "hood") or string.find(n, "chassis") then
				return desc.Color
			end
		end
	end
	if veh.PrimaryPart then
		return veh.PrimaryPart.Color
	end
	return Color3.fromRGB(220, 75, 55)
end

--------------------------------------------------------------------------------
-- Geometry & Off-Avenue Placement Helpers
--------------------------------------------------------------------------------
local NS_ROAD_LINES = { -630, -450, -270, -90, 0, 90, 270, 450, 630 }
local EW_ROAD_LINES = { -630, -450, -270, -90, 90, 270, 450, 630 }
local ROAD_CLEARANCE_HALF = 23.0 -- Road half-width is 19; 23 keeps structures strictly off asphalt & curbs!

type PlacementCandidate = {
	Pos: Vector3,
	YawDeg: number,
}

local placedCenters: { Vector3 } = {}

local function isClearOfAllRoadways(pos: Vector3, halfSpan: number): boolean
	for _, rx in ipairs(NS_ROAD_LINES) do
		if math.abs(pos.X - rx) < (ROAD_CLEARANCE_HALF + halfSpan) then
			return false
		end
	end
	for _, rz in ipairs(EW_ROAD_LINES) do
		if math.abs(pos.Z - rz) < (ROAD_CLEARANCE_HALF + halfSpan) then
			return false
		end
	end
	return true
end

local function isBoxFreeOfBuildings(cf: CFrame, boxSize: Vector3, zonesFolder: Folder): boolean
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { zonesFolder }
	local vehiclesFolder = Workspace:FindFirstChild("Vehicles")
	if vehiclesFolder then
		table.insert(exclude, vehiclesFolder)
	end
	local trafficFolder = Workspace:FindFirstChild("TrafficVehicles")
	if trafficFolder then
		table.insert(exclude, trafficFolder)
	end
	params.FilterDescendantsInstances = exclude

	-- Query above Y = 1.6 so sidewalks, curbs, snowbanks, and baseplates are ignored
	local checkCF = cf * CFrame.new(0, boxSize.Y * 0.5 + 1.6, 0)
	local parts = Workspace:GetPartBoundsInBox(checkCF, boxSize, params)
	for _, p in ipairs(parts) do
		if p.CanCollide and p.Transparency < 0.95 then
			-- Ignore small street-clutter destructibles; reject solid buildings, shops, landmarks, or towers
			local isSmallProp = CollectionService:HasTag(p, "Destructible")
				and p.Size.Magnitude < 22
				and p:GetAttribute("PropType") ~= "DistrictMegaTower"
			if not isSmallProp then
				return false
			end
		end
	end
	return true
end

local function clearOverlappingSmallClutter(cf: CFrame, boxSize: Vector3, zonesFolder: Folder)
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { zonesFolder }
	local checkCF = cf * CFrame.new(0, boxSize.Y * 0.5 + 1.0, 0)
	local parts = Workspace:GetPartBoundsInBox(checkCF, boxSize, params)
	for _, p in ipairs(parts) do
		if CollectionService:HasTag(p, "Destructible")
			and p.Size.Magnitude < 22
			and p:GetAttribute("PropType") ~= "DistrictMegaTower"
		then
			local model = p:FindFirstAncestorOfClass("Model")
			if model and model.Parent and model.Name ~= "LeoCity" and CollectionService:HasTag(model, "Destructible") then
				model:Destroy()
			elseif p.Parent then
				p:Destroy()
			end
		end
	end
end

local function pickOffAvenuePlacement(
	candidates: { PlacementCandidate },
	footprintSize: Vector3,
	zonesFolder: Folder
): CFrame
	local halfSpan = math.max(footprintSize.X, footprintSize.Z) * 0.5
	for _, cand in ipairs(candidates) do
		local tooClose = false
		for _, prev in ipairs(placedCenters) do
			if (Vector3.new(cand.Pos.X, 0, cand.Pos.Z) - Vector3.new(prev.X, 0, prev.Z)).Magnitude < 72 then
				tooClose = true
				break
			end
		end
		local towersFolder = Workspace:FindFirstChild("LeoCityDistrictTowers")
		if not tooClose and towersFolder then
			for _, t in ipairs(towersFolder:GetChildren()) do
				if t:IsA("Model") then
					local tp = t:GetPivot().Position
					if (Vector3.new(cand.Pos.X, 0, cand.Pos.Z) - Vector3.new(tp.X, 0, tp.Z)).Magnitude < 36 then
						tooClose = true
						break
					end
				end
			end
		end

		if not tooClose and isClearOfAllRoadways(cand.Pos, halfSpan) then
			local cf = CFrame.new(cand.Pos) * CFrame.Angles(0, math.rad(cand.YawDeg), 0)
			if isBoxFreeOfBuildings(cf, footprintSize, zonesFolder) then
				clearOverlappingSmallClutter(cf, footprintSize, zonesFolder)
				table.insert(placedCenters, cand.Pos)
				return cf
			end
		end
	end

	-- Guaranteed off-road fallback if all candidates had dense props
	for _, cand in ipairs(candidates) do
		if isClearOfAllRoadways(cand.Pos, halfSpan) then
			local cf = CFrame.new(cand.Pos) * CFrame.Angles(0, math.rad(cand.YawDeg), 0)
			table.insert(placedCenters, cand.Pos)
			return cf
		end
	end
	local fallback = candidates[1]
	table.insert(placedCenters, fallback.Pos)
	return CFrame.new(fallback.Pos) * CFrame.Angles(0, math.rad(fallback.YawDeg), 0)
end

local function makeAnchoredPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = true
	p.CastShadow = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function makeInvisibleCollider(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Transparency = 1
	p.Anchored = true
	p.CanCollide = true
	p.CanQuery = true
	p.CanTouch = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function findWODMeshTemplate(meshTemplates: Instance?, templateName: string): BasePart?
	if not meshTemplates then
		return nil
	end
	local inst = meshTemplates:FindFirstChild(templateName)
	if inst and inst:IsA("BasePart") then
		return inst
	end
	return nil
end

local function spawnStaticMeshShell(
	template: BasePart,
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame
): BasePart
	local clone = template:Clone()
	clone.Name = name
	clone.Size = size
	clone.CFrame = cf
	clone.Anchored = true
	clone.CanCollide = false
	clone.CanTouch = false
	clone.CanQuery = false
	clone.CastShadow = true
	clone.Parent = parent
	return clone
end

local function attachHeaderSign(
	signBoard: BasePart,
	titleText: string,
	subText: string,
	accentColor: Color3
)
	for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
		local sg = Instance.new("SurfaceGui")
		sg.Name = "ZoneHeaderGui_" .. face.Name
		sg.Face = face
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 36
		sg.LightInfluence = 0.2
		sg.AlwaysOnTop = false
		sg.Parent = signBoard

		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = Color3.fromRGB(18, 22, 30)
		bg.BorderSizePixel = 0
		bg.Parent = sg

		local stroke = Instance.new("UIStroke")
		stroke.Color = accentColor
		stroke.Thickness = 4
		stroke.Parent = bg

		local title = Instance.new("TextLabel")
		title.Size = UDim2.new(0.96, 0, 0.56, 0)
		title.Position = UDim2.new(0.02, 0, 0.06, 0)
		title.BackgroundTransparency = 1
		title.Font = Enum.Font.GothamBlack
		title.Text = titleText
		title.TextColor3 = accentColor
		title.TextScaled = true
		title.Parent = bg

		local sub = Instance.new("TextLabel")
		sub.Size = UDim2.new(0.94, 0, 0.32, 0)
		sub.Position = UDim2.new(0.03, 0, 0.62, 0)
		sub.BackgroundTransparency = 1
		sub.Font = Enum.Font.GothamBold
		sub.Text = subText
		sub.TextColor3 = Color3.fromRGB(238, 242, 248)
		sub.TextScaled = true
		sub.Parent = bg
	end
end

--------------------------------------------------------------------------------
-- 1. PHYSICAL 3D MEGA SHREDDER TOY PIT (+$750 + Fresh Car Respawn, 25s Cooldown)
--------------------------------------------------------------------------------
local rollerLeftPart: BasePart? = nil
local rollerRightPart: BasePart? = nil
local rollerLeftBaseCF: CFrame = CFrame.identity
local rollerRightBaseCF: CFrame = CFrame.identity

local function spawnShredderScrapBurst(originCF: CFrame, carColor: Color3)
	for i = 1, 14 do
		local chunk = Instance.new("Part")
		chunk.Name = "ShredderScrapChunk"
		chunk.Size = Vector3.new(
			1.1 + (i % 3) * 0.45,
			0.55 + (i % 2) * 0.35,
			1.2 + ((i + 1) % 3) * 0.45
		)
		local spreadX = ((i * 37) % 10 - 5) * 0.85
		local spreadZ = ((i * 53) % 8 - 4) * 0.75
		chunk.CFrame = originCF * CFrame.new(spreadX, 2.2 + (i % 3) * 0.6, spreadZ)
		chunk.Color = if i % 3 == 0 then Color3.fromRGB(58, 62, 70) else carColor
		chunk.Material = if i % 3 == 0 then Enum.Material.DiamondPlate else Enum.Material.Metal
		chunk.Anchored = false
		chunk.CanCollide = true
		chunk.CanTouch = false
		chunk.TopSurface = Enum.SurfaceType.Smooth
		chunk.BottomSurface = Enum.SurfaceType.Smooth
		chunk:SetAttribute("WoDDebris", true)
		pcall(function()
			chunk.CollisionGroup = "Debris"
		end)
		chunk.Parent = Workspace

		local vx = ((i * 71) % 24) - 12
		local vy = 24 + (i % 5) * 5
		local vz = 14 + (i % 4) * 4 -- eject forward out toward the ramp apron for visual drama
		chunk.AssemblyLinearVelocity = originCF:VectorToWorldSpace(Vector3.new(vx, vy, vz))
		chunk.AssemblyAngularVelocity = Vector3.new((i % 7) * 4 - 12, (i % 5) * 5 - 10, (i % 6) * 4 - 10)
		Debris:AddItem(chunk, 3.0)
	end
end

local function buildMegaShredderPit(zonesFolder: Folder)
	-- Local coordinates: Front entrance ramp is on +Z (`Z = +12`), facing outward along -LookVector (`+Z`)
	-- Wait: in Roblox CFrame, `CFrame.new(0, 0, +12)` is behind `-LookVector`, so let's place the entry ramp
	-- on `-Z` (`CFrame.new(0, 0, -11)`, which is `+LookVector`!) so `YawDeg = 0` opens North (`-Z`),
	-- `YawDeg = 180` opens South (`+Z`), `YawDeg = -90` opens East (`+X`), `YawDeg = 90` opens West (`-X`)!
	-- Keep HQ Plaza (|X| <= 95, |Z| <= 95) 100% open & uncluttered for the 4 VehicleShowcasePads and HQ Safe Shelter!
	local candidates: { PlacementCandidate } = {
		{ Pos = Vector3.new(-140, 0.38, -52), YawDeg = 0 },   -- Park south corner facing Z=-90 avenue (-Z)
		{ Pos = Vector3.new(140, 0.38, -52), YawDeg = 0 },    -- Bank west-south pocket facing Z=-90 avenue (-Z)
		{ Pos = Vector3.new(-48, 0.38, -138), YawDeg = -90 }, -- Midtown west sidewalk pocket facing Grand Central Ave (+X)
		{ Pos = Vector3.new(48, 0.38, 138), YawDeg = 90 },    -- South avenue off-road pocket facing Grand Central Ave (-X)
	}

	local baseCF = pickOffAvenuePlacement(candidates, Vector3.new(24, 14, 26), zonesFolder)
	Workspace:SetAttribute("MegaShredderPitPos", baseCF.Position)

	local pitModel = Instance.new("Model")
	pitModel.Name = "MegaShredderToyPit"
	pitModel.Parent = zonesFolder

	local darkSteel = Color3.fromRGB(36, 40, 48)
	local gunmetal = Color3.fromRGB(62, 68, 78)
	local hazardAmber = Color3.fromRGB(245, 182, 32)
	local crusherRed = Color3.fromRGB(195, 48, 42)

	-- Base industrial deck
	local deck = makeAnchoredPart(
		pitModel,
		"ShredderBaseDeck",
		Vector3.new(22, 0.8, 22),
		baseCF * CFrame.new(0, 0.4, 1.0),
		darkSteel,
		Enum.Material.Concrete
	)
	pitModel.PrimaryPart = deck

	-- Gentle drivable DiamondPlate entry ramp on the front (-Z) side rising from Y=0 to Y=2.8
	local ramp = Instance.new("WedgePart")
	ramp.Name = "ShredderEntryRamp"
	ramp.Size = Vector3.new(15.5, 2.8, 9.5)
	ramp.CFrame = baseCF * CFrame.new(0, 1.4, -8.5)
	ramp.Color = gunmetal
	ramp.Material = Enum.Material.DiamondPlate
	ramp.Anchored = true
	ramp.CanCollide = true
	ramp.TopSurface = Enum.SurfaceType.Smooth
	ramp.BottomSurface = Enum.SurfaceType.Smooth
	ramp.Parent = pitModel

	-- Flush crusher feed deck connecting ramp crest directly into the rollers so axles never snag
	makeAnchoredPart(
		pitModel,
		"ShredderFeedDeck",
		Vector3.new(15.5, 2.0, 6.2),
		baseCF * CFrame.new(0, 1.8, -0.65),
		gunmetal,
		Enum.Material.DiamondPlate
	)

	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local shredderTemplate = findWODMeshTemplate(meshTemplates, "Arch_IndustrialShredder")
	local jerseyTemplate = findWODMeshTemplate(meshTemplates, "Prop_ConcreteJerseyBarrier")

	if jerseyTemplate then
		-- Smooth invisible inner wheel-guide colliders + 3D tapered Concrete Jersey Barriers (rotated 90 deg Y)
		makeInvisibleCollider(pitModel, "RampGuideLeft", Vector3.new(1.3, 2.2, 9.4), baseCF * CFrame.new(-8.35, 1.8, -8.5))
		makeInvisibleCollider(pitModel, "RampGuideRight", Vector3.new(1.3, 2.2, 9.4), baseCF * CFrame.new(8.35, 1.8, -8.5))

		for segIdx, segOffset in ipairs({
			{ Z = -10.85, Y = 1.35 },
			{ Z = -6.15, Y = 2.05 },
		}) do
			spawnStaticMeshShell(
				jerseyTemplate,
				pitModel,
				"RampJerseyLeft_" .. tostring(segIdx),
				Vector3.new(4.7, 2.2, 1.45),
				baseCF * CFrame.new(-8.45, segOffset.Y, segOffset.Z) * CFrame.Angles(0, math.rad(90), 0)
			)
			spawnStaticMeshShell(
				jerseyTemplate,
				pitModel,
				"RampJerseyRight_" .. tostring(segIdx),
				Vector3.new(4.7, 2.2, 1.45),
				baseCF * CFrame.new(8.45, segOffset.Y, segOffset.Z) * CFrame.Angles(0, math.rad(-90), 0)
			)
		end
	else
		-- Fallback hazard guide rails along the ramp edges
		makeAnchoredPart(pitModel, "RampGuideLeft", Vector3.new(1.2, 1.4, 9.4), baseCF * CFrame.new(-8.3, 1.8, -8.5), hazardAmber, Enum.Material.Metal)
		makeAnchoredPart(pitModel, "RampGuideRight", Vector3.new(1.2, 1.4, 9.4), baseCF * CFrame.new(8.3, 1.8, -8.5), hazardAmber, Enum.Material.Metal)
	end

	local signY = 14.2
	local signZ = -2.8
	if shredderTemplate then
		-- Sculpted 3D Arch_IndustrialShredder (-Z loading mouth faces straight down the -Z entry ramp!)
		spawnStaticMeshShell(
			shredderTemplate,
			pitModel,
			"Arch_IndustrialShredder",
			Vector3.new(20.5, 14.2, 16.0),
			baseCF * CFrame.new(0, 0.8 + 7.1, 3.2)
		)

		-- Invisible side/back safety colliders funneling vehicles cleanly into ShredderTriggerZone
		makeInvisibleCollider(pitModel, "HopperWallLeft", Vector3.new(2.2, 8.6, 14.8), baseCF * CFrame.new(-9.2, 4.7, 3.5))
		makeInvisibleCollider(pitModel, "HopperWallRight", Vector3.new(2.2, 8.6, 14.8), baseCF * CFrame.new(9.2, 4.7, 3.5))
		makeInvisibleCollider(pitModel, "HopperWallBack", Vector3.new(20.6, 9.2, 2.4), baseCF * CFrame.new(0, 5.0, 10.4))

		rollerLeftPart = nil
		rollerRightPart = nil
		signY = 16.2
		signZ = -3.8
	else
		-- Fallback primitive hopper side & back walls
		makeAnchoredPart(pitModel, "HopperWallLeft", Vector3.new(2.2, 7.2, 14.5), baseCF * CFrame.new(-9.4, 4.0, 3.5), darkSteel, Enum.Material.Metal)
		makeAnchoredPart(pitModel, "HopperWallRight", Vector3.new(2.2, 7.2, 14.5), baseCF * CFrame.new(9.4, 4.0, 3.5), darkSteel, Enum.Material.Metal)
		makeAnchoredPart(pitModel, "HopperWallBack", Vector3.new(21.0, 8.2, 2.4), baseCF * CFrame.new(0, 4.5, 10.6), darkSteel, Enum.Material.Metal)

		makeAnchoredPart(pitModel, "HazardTrimLeft", Vector3.new(2.35, 0.9, 14.6), baseCF * CFrame.new(-9.4, 6.8, 3.5), hazardAmber, Enum.Material.Metal)
		makeAnchoredPart(pitModel, "HazardTrimRight", Vector3.new(2.35, 0.9, 14.6), baseCF * CFrame.new(9.4, 6.8, 3.5), hazardAmber, Enum.Material.Metal)

		makeAnchoredPart(pitModel, "GantryPillarL", Vector3.new(1.8, 13.5, 1.8), baseCF * CFrame.new(-9.4, 7.1, -2.8), gunmetal, Enum.Material.Metal)
		makeAnchoredPart(pitModel, "GantryPillarR", Vector3.new(1.8, 13.5, 1.8), baseCF * CFrame.new(9.4, 7.1, -2.8), gunmetal, Enum.Material.Metal)

		rollerLeftBaseCF = baseCF * CFrame.new(0, 2.9, 2.2)
		rollerRightBaseCF = baseCF * CFrame.new(0, 2.9, 6.4)

		local r1 = makeAnchoredPart(pitModel, "CrusherRollerFront", Vector3.new(16.2, 3.4, 3.4), rollerLeftBaseCF, crusherRed, Enum.Material.DiamondPlate)
		r1.Shape = Enum.PartType.Cylinder
		r1.CanCollide = false
		rollerLeftPart = r1

		local r2 = makeAnchoredPart(pitModel, "CrusherRollerRear", Vector3.new(16.2, 3.6, 3.6), rollerRightBaseCF, gunmetal, Enum.Material.DiamondPlate)
		r2.Shape = Enum.PartType.Cylinder
		r2.CanCollide = false
		rollerRightPart = r2
	end

	local signBoard = makeAnchoredPart(
		pitModel,
		"ShredderHeaderSign",
		Vector3.new(20.4, 3.4, 1.3),
		baseCF * CFrame.new(0, signY, signZ),
		darkSteel,
		Enum.Material.Metal
	)
	signBoard.CanCollide = false
	attachHeaderSign(
		signBoard,
		"ALIEN SCRAP CRUSHER",
		string.format("CRUSH CAR -> +$%d & FRESH RIDE!", SHREDDER_REWARD_CASH),
		hazardAmber
	)

	-- Warm industrial work light + spark emitter inside the crusher jaws
	local emitterHost = makeAnchoredPart(
		pitModel,
		"ShredderFXEmitter",
		Vector3.new(2, 1, 2),
		baseCF * CFrame.new(0, 3.6, 4.2),
		darkSteel,
		Enum.Material.Metal
	)
	emitterHost.Transparency = 1
	emitterHost.CanCollide = false

	local workLight = Instance.new("PointLight")
	workLight.Color = Color3.fromRGB(255, 175, 65)
	workLight.Brightness = 1.8
	workLight.Range = 22
	workLight.Shadows = false
	workLight.Parent = emitterHost

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "CrunchSparks"
	sparks.Enabled = false
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 225, 110), Color3.fromRGB(255, 115, 30))
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	sparks.Lifetime = NumberRange.new(0.35, 0.75)
	sparks.Speed = NumberRange.new(22, 46)
	sparks.SpreadAngle = Vector2.new(75, 75)
	sparks.Acceleration = Vector3.new(0, -45, 0)
	sparks.Parent = emitterHost

	-- Inner trigger volume inside the crusher hopper
	local trigger = makeAnchoredPart(
		pitModel,
		"ShredderTriggerZone",
		Vector3.new(15.2, 6.5, 9.5),
		baseCF * CFrame.new(0, 4.2, 4.0),
		hazardAmber,
		Enum.Material.SmoothPlastic
	)
	trigger.Transparency = 1
	trigger.CanCollide = false
	trigger.CanQuery = false
	trigger.CanTouch = true

	-- Safe exit CFrame out in front of the entry ramp facing clear space (`-Z` in baseCF)
	local safeExitPos = (baseCF * CFrame.new(0, 3.2, -18.5)).Position
	local safeExitLook = (baseCF * CFrame.new(0, 3.2, -28.5)).Position
	local safeExitCF = CFrame.lookAt(safeExitPos, safeExitLook)

	trigger.Touched:Connect(function(hit: BasePart)
		-- Never trigger shredder or play ShredderCrunchSFX when 0 players are deployed in Leo's City!
		if not hasAnyDeployedPlayerInCity() then
			return
		end
		local veh, driver = findVehicleAndDriver(hit)
		if not veh or not driver or not isPlayerDeployedInCity(driver) then
			return
		end
		local uid = driver.UserId
		if shreddingLock[uid] then
			return
		end

		local now = os.clock()
		local readyAt = shredderCooldownUntil[uid] or 0
		if now < readyAt then
			shreddingLock[uid] = true
			-- Safely eject vehicle out onto the exit apron so it never gets wedged on cooldown
			for _, desc in ipairs(veh:GetDescendants()) do
				if desc:IsA("BasePart") then
					desc.AssemblyLinearVelocity = Vector3.zero
					desc.AssemblyAngularVelocity = Vector3.zero
				end
			end
			veh:PivotTo(safeExitCF)
			task.delay(0.6, function()
				shreddingLock[uid] = false
			end)

			local rem = math.max(1, math.ceil(readyAt - now))
			if now >= (shredderNotifyUntil[uid] or 0) then
				shredderNotifyUntil[uid] = now + 1.8
				NotificationRemote:FireClient(driver, {
					Title = "COOLDOWN " .. tostring(rem) .. "s",
					Message = "SHREDDER READY IN " .. tostring(rem) .. "s",
					Category = "Zone",
					Duration = 1.8,
				})
			end
			return
		end

		-- Activate shredder spectacle!
		shreddingLock[uid] = true
		shredderCooldownUntil[uid] = now + SHREDDER_COOLDOWN_SEC
		driver:SetAttribute("ShredderCooldownRemaining", SHREDDER_COOLDOWN_SEC)

		local carColor = sampleVehicleColor(veh)
		sparks:Emit(48)
		local shredOriginCF = baseCF * CFrame.new(0, 2.5, 3.0)
		spawnShredderScrapBurst(shredOriginCF, carColor)

		local crunchSound = Instance.new("Sound")
		crunchSound.Name = "ShredderCrunchSFX"
		crunchSound.SoundId = "rbxasset://sounds/metal.ogg"
		crunchSound.Volume = 0.9
		crunchSound.PlaybackSpeed = 0.76
		crunchSound.RollOffMaxDistance = 160
		crunchSound.Parent = emitterHost
		crunchSound:Play()
		Debris:AddItem(crunchSound, 2.5)

		-- Award +$450 shredder bonus + fountain of 11 physical flying 3D Gold Coins!
		awardZoneCash(driver, SHREDDER_REWARD_CASH, "MegaShredderPit")
		SpawnCoinBurstFXRemote:FireClient(driver, shredOriginCF.Position, 11, SHREDDER_REWARD_CASH, true)
		StyleCalloutRemote:FireClient(driver, {
			Callout = string.format("SHREDDED! +$%d!", SHREDDER_REWARD_CASH),
			Multiplier = 2,
			IsOverdrive = true,
			IsCritical = true,
			CashAwarded = SHREDDER_REWARD_CASH,
			Position = shredOriginCF.Position,
		})

		-- Unseat cleanly, destroy shredded hull, and hot-spawn a brand-new car at the exit apron
		local char = driver.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.Sit = false
		end

		local spawnVehEvent = ServerStorage:FindFirstChild("SpawnPlayerVehicleEvent")
		if spawnVehEvent and spawnVehEvent:IsA("BindableEvent") then
			if veh.Parent then
				veh:Destroy()
			end
			task.delay(0.18, function()
				if driver.Parent then
					spawnVehEvent:Fire(driver, nil, safeExitCF, true)
				end
				task.delay(0.9, function()
					shreddingLock[uid] = false
				end)
			end)
		else
			-- Fallback if VehicleService Bindable is absent: heal & move existing car to exit apron
			for _, desc in ipairs(veh:GetDescendants()) do
				if desc:IsA("BasePart") then
					desc.AssemblyLinearVelocity = Vector3.zero
					desc.AssemblyAngularVelocity = Vector3.zero
				end
			end
			local maxHp = tonumber(veh:GetAttribute("MaxHealth")) or 100
			veh:SetAttribute("Health", maxHp)
			veh:PivotTo(safeExitCF)
			task.delay(0.9, function()
				shreddingLock[uid] = false
			end)
		end
	end)
end

--------------------------------------------------------------------------------
-- 2. OFF-AVENUE BREAKABLE TIERED COURTYARDS (Tier 2 Gold Bank & Tier 4 Diamond Vault)
--------------------------------------------------------------------------------
type CourtyardSpec = {
	ModelName: string,
	WorkspaceAttr: string,
	HeaderTitle: string,
	HeaderSubtitle: string,
	GatePropType: string,
	LootPropType: string,
	RequiredTier: number,
	GateCash: number,
	GateChaos: number,
	LootCash: number,
	LootChaos: number,
	WallColor: Color3,
	WallMaterial: Enum.Material,
	TrimColor: Color3,
	BarColor: Color3,
	CoreColor: Color3,
	Candidates: { PlacementCandidate },
}

local function buildBreakableGateModel(parent: Instance, baseCF: CFrame, spec: CourtyardSpec): Model
	local gate = Instance.new("Model")
	gate.Name = spec.GatePropType

	local gateCenterCF = baseCF * CFrame.new(0, 0, -11.4)
	-- Solid collision frame bar across the entrance so vehicle bumpers reliably trigger .Touched
	local mainBeam = makeAnchoredPart(
		gate,
		"GateMainCrossBeam",
		Vector3.new(15.6, 2.4, 1.4),
		gateCenterCF * CFrame.new(0, 3.0, 0),
		spec.BarColor,
		Enum.Material.Metal
	)
	gate.PrimaryPart = mainBeam

	makeAnchoredPart(
		gate,
		"GateUpperCrossBeam",
		Vector3.new(15.6, 1.2, 1.1),
		gateCenterCF * CFrame.new(0, 6.4, 0),
		spec.TrimColor,
		Enum.Material.Metal
	)

	-- Vertical security vault bars
	for i = -3, 3 do
		makeAnchoredPart(
			gate,
			"GateSecurityBar_" .. tostring(i + 4),
			Vector3.new(0.85, 7.2, 0.85),
			gateCenterCF * CFrame.new(i * 2.1, 4.0, 0),
			if i % 2 == 0 then spec.TrimColor else spec.BarColor,
			Enum.Material.Metal
		)
	end

	-- Color-coded wordless Tier Lock Crest Badge matching GameConfig.SmashTierVisuals (Blue=T2, Orange=T4)!
	local tierBadgeColor = if spec.RequiredTier == 2
		then Color3.fromRGB(45, 135, 255)
		elseif spec.RequiredTier == 3 then Color3.fromRGB(255, 205, 40)
		elseif spec.RequiredTier == 4 then Color3.fromRGB(255, 125, 30)
		else Color3.fromRGB(170, 70, 255)

	local crest = makeAnchoredPart(
		gate,
		"GateLockCrest",
		Vector3.new(4.2, 3.2, 1.7),
		gateCenterCF * CFrame.new(0, 3.8, 0),
		Color3.fromRGB(18, 22, 30),
		Enum.Material.Metal
	)
	attachHeaderSign(
		crest,
		"LOCKED",
		string.format("T%d", spec.RequiredTier),
		tierBadgeColor
	)

	gate:SetAttribute("PropType", spec.GatePropType)
	gate:SetAttribute("DestructibleType", spec.GatePropType)
	gate:SetAttribute("IsDestructible", true)
	gate:SetAttribute("RequiredTier", spec.RequiredTier)
	gate:SetAttribute("ForceRequiredTier", true)
	gate:SetAttribute("BreakThreshold", if spec.RequiredTier >= 4 then 5 else 4)
	gate:SetAttribute("CashValue", spec.GateCash)
	gate:SetAttribute("CashReward", spec.GateCash)
	gate:SetAttribute("ChaosPoints", spec.GateChaos)
	gate.Parent = parent
	CollectionService:AddTag(gate, "Destructible")
	return gate
end

local function buildCourtyardLootTarget(
	parent: Instance,
	targetCF: CFrame,
	index: number,
	spec: CourtyardSpec
): Model
	local target = Instance.new("Model")
	target.Name = string.format("%s_%d", spec.LootPropType, index)

	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local safeTemplate = findWODMeshTemplate(meshTemplates, "Prop_BankVaultSafe")
	local podTemplate = findWODMeshTemplate(meshTemplates, "Vex_TaxVaultPod")
	local chosenTemplate: BasePart? = if index % 2 == 0
		then (safeTemplate or podTemplate)
		else (podTemplate or safeTemplate)

	local body = makeAnchoredPart(
		target,
		"VaultTargetCore",
		Vector3.new(4.4, 4.8, 4.4),
		targetCF * CFrame.new(0, 2.4, 0),
		spec.BarColor,
		Enum.Material.Metal
	)
	target.PrimaryPart = body

	if chosenTemplate then
		-- Invisible anchored collision PrimaryPart + welded sculpted 3D safe/pod shell!
		body.Transparency = 1
		body.CastShadow = false

		local useBankSafe = (chosenTemplate == safeTemplate)
		local meshSize = if useBankSafe then Vector3.new(4.8, 5.0, 4.8) else Vector3.new(4.6, 5.2, 4.6)
		local meshCenterY = meshSize.Y * 0.5

		local visualMesh = chosenTemplate:Clone()
		visualMesh.Name = if useBankSafe then "Prop_BankVaultSafe" else "Vex_TaxVaultPod"
		visualMesh.Size = meshSize
		visualMesh.CFrame = targetCF * CFrame.new(0, meshCenterY, 0)
		visualMesh.Anchored = false
		visualMesh.CanCollide = false
		visualMesh.CastShadow = true
		visualMesh.Parent = target

		local weld = Instance.new("WeldConstraint")
		weld.Name = "VaultMeshWeld"
		weld.Part0 = body
		weld.Part1 = visualMesh
		weld.Parent = visualMesh
	else
		-- Fallback bullion / diamond core trim bands
		makeAnchoredPart(
			target,
			"BullionFrontPlate",
			Vector3.new(3.4, 3.4, 0.45),
			targetCF * CFrame.new(0, 2.4, -1.85),
			spec.CoreColor,
			if spec.RequiredTier >= 4 then Enum.Material.Glass else Enum.Material.Metal
		)
		makeAnchoredPart(
			target,
			"VaultCapTrim",
			Vector3.new(4.5, 0.55, 4.1),
			targetCF * CFrame.new(0, 4.75, 0),
			spec.TrimColor,
			Enum.Material.Metal
		)
	end

	local glow = Instance.new("PointLight")
	glow.Color = spec.TrimColor
	glow.Brightness = 1.2
	glow.Range = 11
	glow.Shadows = false
	glow.Parent = body

	target:SetAttribute("PropType", spec.LootPropType)
	target:SetAttribute("DestructibleType", spec.LootPropType)
	target:SetAttribute("IsDestructible", true)
	target:SetAttribute("RequiredTier", spec.RequiredTier)
	target:SetAttribute("ForceRequiredTier", true)
	target:SetAttribute("BreakThreshold", if spec.RequiredTier >= 4 then 4 else 3)
	target:SetAttribute("CashValue", spec.LootCash)
	target:SetAttribute("CashReward", spec.LootCash)
	target:SetAttribute("ChaosPoints", spec.LootChaos)
	target.Parent = parent
	CollectionService:AddTag(target, "Destructible")
	return target
end

local function buildTieredCourtyard(zonesFolder: Folder, spec: CourtyardSpec)
	local baseCF = pickOffAvenuePlacement(spec.Candidates, Vector3.new(28, 15, 26), zonesFolder)
	Workspace:SetAttribute(spec.WorkspaceAttr, baseCF.Position)

	local courtyard = Instance.new("Model")
	courtyard.Name = spec.ModelName
	courtyard.Parent = zonesFolder

	-- Courtyard stone/steel floor pad
	local pad = makeAnchoredPart(
		courtyard,
		"CourtyardFloorPad",
		Vector3.new(26, 0.6, 24),
		baseCF * CFrame.new(0, 0.3, 0),
		spec.WallColor,
		spec.WallMaterial
	)
	courtyard.PrimaryPart = pad

	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local trussPortalTemplate = findWODMeshTemplate(meshTemplates, "Arch_HighwayTrussPortal")
	local jerseyTemplate = findWODMeshTemplate(meshTemplates, "Prop_ConcreteJerseyBarrier")

	if trussPortalTemplate and jerseyTemplate then
		-- Invisible smooth perimeter collision walls keeping loot protected behind the breakable entrance gate
		makeInvisibleCollider(courtyard, "WallLeft", Vector3.new(2.0, 5.2, 24.0), baseCF * CFrame.new(-12.0, 2.9, 0))
		makeInvisibleCollider(courtyard, "WallRight", Vector3.new(2.0, 5.2, 24.0), baseCF * CFrame.new(12.0, 2.9, 0))
		makeInvisibleCollider(courtyard, "WallBack", Vector3.new(26.0, 5.8, 2.0), baseCF * CFrame.new(0, 3.2, 11.0))
		makeInvisibleCollider(courtyard, "SideWingLeft", Vector3.new(4.4, 5.2, 2.0), baseCF * CFrame.new(-10.3, 2.9, -11.2))
		makeInvisibleCollider(courtyard, "SideWingRight", Vector3.new(4.4, 5.2, 2.0), baseCF * CFrame.new(10.3, 2.9, -11.2))

		-- Curved 3D Steel Truss Portal Archway over the courtyard entrance
		spawnStaticMeshShell(
			trussPortalTemplate,
			courtyard,
			"Arch_HighwayTrussPortal",
			Vector3.new(25.5, 15.8, 2.8),
			baseCF * CFrame.new(0, 0.6 + 7.9, -11.2)
		)

		-- 3D Concrete Jersey Barrier perimeter walls (Left, Right, Back, and Entrance Side Wings)
		for segIdx, spanOff in ipairs({ -8.25, -2.75, 2.75, 8.25 }) do
			spawnStaticMeshShell(
				jerseyTemplate,
				courtyard,
				"PerimeterBarrierLeft_" .. tostring(segIdx),
				Vector3.new(5.4, 3.1, 1.9),
				baseCF * CFrame.new(-12.0, 2.15, spanOff) * CFrame.Angles(0, math.rad(90), 0)
			)
			spawnStaticMeshShell(
				jerseyTemplate,
				courtyard,
				"PerimeterBarrierRight_" .. tostring(segIdx),
				Vector3.new(5.4, 3.1, 1.9),
				baseCF * CFrame.new(12.0, 2.15, spanOff) * CFrame.Angles(0, math.rad(-90), 0)
			)
			spawnStaticMeshShell(
				jerseyTemplate,
				courtyard,
				"PerimeterBarrierBack_" .. tostring(segIdx),
				Vector3.new(5.4, 3.1, 1.9),
				baseCF * CFrame.new(spanOff, 2.15, 11.0)
			)
		end

		spawnStaticMeshShell(
			jerseyTemplate,
			courtyard,
			"EntranceWingBarrierLeft",
			Vector3.new(4.6, 3.1, 1.9),
			baseCF * CFrame.new(-10.3, 2.15, -11.2)
		)
		spawnStaticMeshShell(
			jerseyTemplate,
			courtyard,
			"EntranceWingBarrierRight",
			Vector3.new(4.6, 3.1, 1.9),
			baseCF * CFrame.new(10.3, 2.15, -11.2)
		)
	else
		-- Fallback 3 Perimeter walls (Left, Right, Back) + front entrance pillars
		makeAnchoredPart(courtyard, "WallLeft", Vector3.new(2.0, 5.2, 24.0), baseCF * CFrame.new(-12.0, 2.9, 0), spec.WallColor, spec.WallMaterial)
		makeAnchoredPart(courtyard, "WallRight", Vector3.new(2.0, 5.2, 24.0), baseCF * CFrame.new(12.0, 2.9, 0), spec.WallColor, spec.WallMaterial)
		makeAnchoredPart(courtyard, "WallBack", Vector3.new(26.0, 5.8, 2.0), baseCF * CFrame.new(0, 3.2, 11.0), spec.WallColor, spec.WallMaterial)

		makeAnchoredPart(courtyard, "TrimLeft", Vector3.new(2.2, 0.55, 24.2), baseCF * CFrame.new(-12.0, 5.65, 0), spec.TrimColor, Enum.Material.Metal)
		makeAnchoredPart(courtyard, "TrimRight", Vector3.new(2.2, 0.55, 24.2), baseCF * CFrame.new(12.0, 5.65, 0), spec.TrimColor, Enum.Material.Metal)
		makeAnchoredPart(courtyard, "TrimBack", Vector3.new(26.2, 0.55, 2.2), baseCF * CFrame.new(0, 6.25, 11.0), spec.TrimColor, Enum.Material.Metal)

		makeAnchoredPart(courtyard, "ArchPillarLeft", Vector3.new(2.6, 13.6, 2.6), baseCF * CFrame.new(-9.5, 7.1, -11.2), spec.WallColor, spec.WallMaterial)
		makeAnchoredPart(courtyard, "ArchPillarRight", Vector3.new(2.6, 13.6, 2.6), baseCF * CFrame.new(9.5, 7.1, -11.2), spec.WallColor, spec.WallMaterial)
		makeAnchoredPart(courtyard, "SideWingLeft", Vector3.new(3.2, 5.2, 2.0), baseCF * CFrame.new(-10.8, 2.9, -11.2), spec.WallColor, spec.WallMaterial)
		makeAnchoredPart(courtyard, "SideWingRight", Vector3.new(3.2, 5.2, 2.0), baseCF * CFrame.new(10.8, 2.9, -11.2), spec.WallColor, spec.WallMaterial)
	end

	local signBoard = makeAnchoredPart(
		courtyard,
		"CourtyardHeaderArch",
		Vector3.new(20.6, 3.4, 3.05),
		baseCF * CFrame.new(0, 14.8, -11.2),
		Color3.fromRGB(20, 24, 32),
		Enum.Material.Metal
	)
	signBoard.CanCollide = false
	attachHeaderSign(signBoard, spec.HeaderTitle, spec.HeaderSubtitle, spec.TrimColor)

	-- Breakable Tiered Security Gate across the entrance
	buildBreakableGateModel(courtyard, baseCF, spec)

	-- 6 High-Value Destructible Vault Targets stocked neatly inside the courtyard (2 rows x 3 columns)
	local lootOffsets: { Vector3 } = {
		Vector3.new(-6.6, 0.5, -2.2),
		Vector3.new(0.0, 0.5, -2.2),
		Vector3.new(6.6, 0.5, -2.2),
		Vector3.new(-6.6, 0.5, 5.6),
		Vector3.new(0.0, 0.5, 5.6),
		Vector3.new(6.6, 0.5, 5.6),
	}
	for idx, rel in ipairs(lootOffsets) do
		buildCourtyardLootTarget(courtyard, baseCF * CFrame.new(rel), idx, spec)
	end
end

--------------------------------------------------------------------------------
-- 3. 5 FORTIFIED RESIDENTIAL SAFE HOUSES & 4 INDOOR MINI-LOBBY SHOP STATIONS
--------------------------------------------------------------------------------
type ShelterSafeBox = {
	MinX: number,
	MaxX: number,
	MinZ: number,
	MaxZ: number,
}

type ShelterRuntimeRecord = {
	Id: string,
	Name: string,
	Center: Vector3,
	HouseCenter: Vector3,
	GroundY: number,
	Radius: number,
	IsMainLobby: boolean,
	ExtraBoxes: { ShelterSafeBox },
}

type SpinningBoothPropPart = {
	Part: BasePart,
	RelOffset: CFrame,
}

type SpinningBoothWeapon = {
	Parts: { SpinningBoothPropPart },
	BaseCF: CFrame,
	PhaseOffset: number,
	TiltZRad: number,
}

type CheeringShelterCitizen = {
	Rig: any,
	PhaseOffset: number,
	BaseRootCF: CFrame,
	ActionMode: string,
}

type FlickeringCrashLight = {
	Light: PointLight,
	BaseBrightness: number,
	PhaseOffset: number,
}

local activeShelters: { ShelterRuntimeRecord } = {}
local spinningBoothWeapons: { SpinningBoothWeapon } = {}
local cheeringShelterCitizens: { CheeringShelterCitizen } = {}
local flickeringCrashLights: { FlickeringCrashLight } = {}
local shelterCheerBoostUntil = 0.0
local lastObservedAlienWave = tonumber(Workspace:GetAttribute("ActiveAlienWave")) or 1

type ShopBoothPadRecord = {
	Id: string,
	ModalTarget: string,
	Header: string,
	PadCenter: Vector3,
	GroundY: number,
	NeonRing: BasePart,
	AccentColor: Color3,
	TriggerRadius: number?,
	ReleaseRadius: number?,
}

type SquadReadyCircleVisual = {
	Ring: BasePart,
	BadgeLabel: TextLabel,
}

type SquadSignVisualPair = {
	TitleLabel: TextLabel,
	StatusLabel: TextLabel,
	StatusBg: Frame,
	BorderStroke: UIStroke,
}

type SquadMatchmakingBoothRuntime = {
	BoothIndex: number,
	ModelName: string,
	SquadTitle: string,
	Center: Vector3,
	GroundY: number,
	BaseAccent: Color3,
	SignVisuals: { SquadSignVisualPair },
	ReadyCircles: { SquadReadyCircleVisual },
	PerimeterStrips: { BasePart },
	ApproachChevrons: { { BasePart } },
	PortalEnergyField: BasePart?,
	JoinRing: BasePart,
	DeployPrompt: ProximityPrompt,
	Occupants: { Player },
	State: string,
	HostUserId: number,
	MaxPlayers: number,
	ConfiguringElapsed: number,
	CountdownRemaining: number,
	LastCount: number,
	FullFlashUntil: number,
}

local activeShopBoothPads: { ShopBoothPadRecord } = {}
local skyShopBoothPads: { ShopBoothPadRecord } = {}
local skySpinningBoothItems: { SpinningBoothWeapon } = {}
local skyHoloThreatSpinParts: { SpinningBoothPropPart } = {}
local skyHoloThreatBaseCF: CFrame = CFrame.new(0, 325.85, 434.0)
local skyFloorGuidePulseParts: { BasePart } = {}
local activeSquadBooths: { SquadMatchmakingBoothRuntime } = {}
local playerActiveShopPad: { [number]: string } = {}
local fullBoothNotifyUntil: { [number]: number } = {}
local leaveBoothGraceUntil: { [number]: number } = {}
local clientEnteredBoothHoldUntil: { [number]: number } = {}
local returnLobbyCooldownUntil: { [number]: number } = {}
local nextSquadIdCounter = 0
local deploySquadBoothRef: ((boothIndex: number) -> ())? = nil
local removePlayerFromAllSquadBoothsRef: ((player: Player) -> ())? = nil
local triggerImmediateBoothEvalRef: (() -> ())? = nil

local SHELTER_CYAN = Color3.fromRGB(96, 138, 176)
local SHELTER_SLATE = Color3.fromRGB(34, 42, 54)
local SQUAD_EMERALD = Color3.fromRGB(16, 185, 129)
local SQUAD_GOLD = Color3.fromRGB(245, 158, 11)
local SQUAD_OPEN_SLATE = Color3.fromRGB(42, 52, 70)

local function sampleShelterGroundY(x: number, z: number, sheltersFolder: Folder, fallbackY: number): number
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	local excludes: { Instance } = { sheltersFolder }
	for _, folderName in ipairs({ "Vehicles", "PlayerVehicles", "LeoCityAI", "LeoCityMissions", "LeoCityEnemyPatrols" }) do
		local f = Workspace:FindFirstChild(folderName)
		if f then
			table.insert(excludes, f)
		end
	end
	local leoCity = Workspace:FindFirstChild("LeoCity")
	if leoCity then
		for _, subName in ipairs({ "DestructibleProps", "InteractiveZones", "TrafficLights" }) do
			local sub = leoCity:FindFirstChild(subName)
			if sub then
				table.insert(excludes, sub)
			end
		end
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			table.insert(excludes, plr.Character)
		end
	end
	rp.FilterDescendantsInstances = excludes
	rp.IgnoreWater = true

	local hit = Workspace:Raycast(Vector3.new(x, 45, z), Vector3.new(0, -65, 0), rp)
	if hit and hit.Position.Y >= -1.0 and hit.Position.Y <= 8.0 then
		return hit.Position.Y
	end
	return fallbackY
end

local function attachCrispShelterSign(signBoard: BasePart, headerText: string, accentColor: Color3)
	for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
		local sg = Instance.new("SurfaceGui")
		sg.Name = "ShelterHeaderGui_" .. face.Name
		sg.Face = face
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 36
		sg.MaxDistance = 165
		sg.LightInfluence = 0
		sg.AlwaysOnTop = false
		sg.Parent = signBoard

		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = Color3.fromRGB(14, 20, 30)
		bg.BackgroundTransparency = 0.08
		bg.BorderSizePixel = 0
		bg.Parent = sg

		local stroke = Instance.new("UIStroke")
		stroke.Color = accentColor
		stroke.Thickness = 3
		stroke.Parent = bg

		local lbl = Instance.new("TextLabel")
		lbl.Name = "TitleLabel"
		lbl.Size = UDim2.fromScale(0.92, 0.78)
		lbl.Position = UDim2.fromScale(0.04, 0.11)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.GothamBlack
		lbl.Text = headerText
		lbl.TextColor3 = accentColor
		lbl.TextScaled = true
		lbl.TextStrokeTransparency = 0.2
		lbl.Parent = bg
	end
end

local function attachMilitaryStencilPlaca(signBoard: BasePart, stencilHeader: string, subCode: string, accentColor: Color3)
	for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
		local sg = Instance.new("SurfaceGui")
		sg.Name = "FOBStencilPlacaGui_" .. face.Name
		sg.Face = face
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 44
		sg.MaxDistance = 175
		sg.LightInfluence = 0
		sg.AlwaysOnTop = false
		sg.Parent = signBoard

		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = Color3.fromRGB(10, 15, 24)
		bg.BackgroundTransparency = 0.02
		bg.BorderSizePixel = 0
		bg.Parent = sg

		local stroke = Instance.new("UIStroke")
		stroke.Color = accentColor
		stroke.Thickness = 4
		stroke.Parent = bg

		local topBar = Instance.new("Frame")
		topBar.Size = UDim2.fromScale(1, 0.10)
		topBar.Position = UDim2.fromScale(0, 0)
		topBar.BackgroundColor3 = accentColor
		topBar.BorderSizePixel = 0
		topBar.Parent = bg

		local titleLbl = Instance.new("TextLabel")
		titleLbl.Name = "TitleLabel"
		titleLbl.Size = UDim2.fromScale(0.94, 0.52)
		titleLbl.Position = UDim2.fromScale(0.03, 0.12)
		titleLbl.BackgroundTransparency = 1
		titleLbl.Font = Enum.Font.GothamBlack
		titleLbl.Text = stencilHeader
		titleLbl.TextColor3 = Color3.fromRGB(250, 252, 255)
		titleLbl.TextScaled = true
		titleLbl.TextStrokeColor3 = Color3.fromRGB(6, 10, 16)
		titleLbl.TextStrokeTransparency = 0.10
		titleLbl.Parent = bg

		local subPill = Instance.new("Frame")
		subPill.Name = "ActionHintPill"
		subPill.Size = UDim2.fromScale(0.92, 0.28)
		subPill.Position = UDim2.fromScale(0.04, 0.66)
		subPill.BackgroundColor3 = accentColor
		subPill.BorderSizePixel = 0
		subPill.Parent = bg
		local subCorner = Instance.new("UICorner")
		subCorner.CornerRadius = UDim.new(0.28, 0)
		subCorner.Parent = subPill

		local subLbl = Instance.new("TextLabel")
		subLbl.Name = "StencilSubLabel"
		subLbl.Size = UDim2.fromScale(0.94, 0.86)
		subLbl.Position = UDim2.fromScale(0.03, 0.07)
		subLbl.BackgroundTransparency = 1
		subLbl.Font = Enum.Font.GothamBlack
		subLbl.Text = subCode
		subLbl.TextColor3 = Color3.fromRGB(10, 14, 20)
		subLbl.TextScaled = true
		subLbl.Parent = subPill
	end
end

local SAFE_HOUSE_LAYOUT_BY_ID: {
	[string]: {
		HouseX: number,
		HouseZ: number,
		YawDeg: number,
		ExtraBoxes: { ShelterSafeBox },
	}
} = {
	HQMainShelter = {
		HouseX = 34.8,
		HouseZ = 22.0,
		YawDeg = 90,
		ExtraBoxes = {
			{ MinX = 18.0, MaxX = 50.0, MinZ = 5.0, MaxZ = 39.0 },
			{ MinX = -38.0, MaxX = -18.0, MinZ = 10.0, MaxZ = 34.0 },
		},
	},
	MidtownShelter = {
		HouseX = 34.8,
		HouseZ = -191.0,
		YawDeg = 90,
		ExtraBoxes = {
			{ MinX = -22.0, MaxX = 50.0, MinZ = -208.0, MaxZ = -174.0 },
		},
	},
	ParkShelter = {
		HouseX = -517.5,
		HouseZ = 173.0,
		YawDeg = 90,
		ExtraBoxes = {
			{ MinX = -564.0, MaxX = -501.0, MinZ = 157.0, MaxZ = 198.0 },
		},
	},
	HarborShelter = {
		HouseX = 563.5,
		HouseZ = -360.0,
		YawDeg = 90,
		ExtraBoxes = {
			{ MinX = 514.0, MaxX = 580.0, MinZ = -377.0, MaxZ = -343.0 },
		},
	},
	FinancialShelter = {
		HouseX = -383.5,
		HouseZ = -540.0,
		YawDeg = -90,
		ExtraBoxes = {
			{ MinX = -400.0, MaxX = -334.0, MinZ = -557.0, MaxZ = -523.0 },
		},
	},
}

local function attachSafeHouseMatGui(matPart: BasePart, labelText: string, accentColor: Color3)
	local sg = Instance.new("SurfaceGui")
	sg.Name = "StationMatGui"
	sg.Face = Enum.NormalId.Right
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 36
	sg.MaxDistance = 75
	sg.LightInfluence = 0.05
	sg.AlwaysOnTop = false
	sg.Parent = matPart

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromScale(0.84, 0.34)
	lbl.Position = UDim2.fromScale(0.08, 0.33)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = labelText
	lbl.TextColor3 = accentColor
	lbl.TextScaled = true
	lbl.TextStrokeColor3 = Color3.fromRGB(8, 12, 18)
	lbl.TextStrokeTransparency = 0.12
	lbl.Parent = sg
end

local function attachCityEvacMapGui(boardPart: BasePart)
	local sg = Instance.new("SurfaceGui")
	sg.Name = "EvacRouteMapGui"
	sg.Face = Enum.NormalId.Front
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 48
	sg.MaxDistance = 85
	sg.LightInfluence = 0.05
	sg.AlwaysOnTop = false
	sg.Parent = boardPart

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(234, 224, 198)
	bg.BorderSizePixel = 0
	bg.Parent = sg

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(92, 66, 42)
	stroke.Thickness = 3
	stroke.Parent = bg

	local hdr = Instance.new("TextLabel")
	hdr.Size = UDim2.fromScale(0.92, 0.28)
	hdr.Position = UDim2.fromScale(0.04, 0.05)
	hdr.BackgroundTransparency = 1
	hdr.Font = Enum.Font.GothamBlack
	hdr.Text = "LEO'S CITY EVAC ROUTES"
	hdr.TextColor3 = Color3.fromRGB(48, 34, 22)
	hdr.TextScaled = true
	hdr.Parent = bg

	for rIdx, rPos in ipairs({ 0.42, 0.62, 0.80 }) do
		local roadLine = Instance.new("Frame")
		roadLine.Name = "MapRoute_" .. tostring(rIdx)
		roadLine.Size = UDim2.fromScale(0.84, 0.05)
		roadLine.Position = UDim2.fromScale(0.08, rPos)
		roadLine.BackgroundColor3 = if rIdx == 2 then Color3.fromRGB(22, 168, 108) else Color3.fromRGB(142, 128, 104)
		roadLine.BorderSizePixel = 0
		roadLine.Parent = bg
	end
end

local function buildSafeHouseIndoorShopStations(
	shelterModel: Model,
	shelterId: string,
	sheltersFolder: Folder,
	meshTemplates: Instance?,
	shelterIndex: number
)
	local layout = SAFE_HOUSE_LAYOUT_BY_ID[shelterId] or SAFE_HOUSE_LAYOUT_BY_ID.HQMainShelter
	local baseGroundY = math.max(0.16, sampleShelterGroundY(layout.HouseX, layout.HouseZ, sheltersFolder, 0.40))
	local houseFloorTopY = baseGroundY + 0.50
	local houseFloorRot = CFrame.new(layout.HouseX, houseFloorTopY, layout.HouseZ)
		* CFrame.Angles(0, math.rad(layout.YawDeg), 0)

	local fpsRifleTemplate = findWODMeshTemplate(meshTemplates, "Weapon_FPSAssaultRifle")
	local fpsShotgunTemplate = findWODMeshTemplate(meshTemplates, "Weapon_FPSPlasmaShotgun")
	local pulseTemplate = findWODMeshTemplate(meshTemplates, "Weapon_PulseRifle")
	local railgunTemplate = findWODMeshTemplate(meshTemplates, "Weapon_TeslaRailgun")
	local kevlarVestTemplate = findWODMeshTemplate(meshTemplates, "Gear_TacticalKevlarVest")
	local exoVestTemplate = findWODMeshTemplate(meshTemplates, "Gear_ExoShieldReactorVest")
	local energyCoreTemplate = findWODMeshTemplate(meshTemplates, "Alien_EnergyCorePickup")

	local INDOOR_TRIGGER_RADIUS = 2.95
	local INDOOR_RELEASE_RADIUS = 3.85

	local STATIONS = {
		{
			Key = "Weapons",
			ModalTarget = "Booth_Weapons",
			Header = "WEAPONS",
			Sub = "RIFLES & AMMO",
			ObjectName = "TACTICAL GUN CABINET",
			PromptAction = "OPEN WEAPONS",
			Accent = Color3.fromRGB(245, 182, 38),
			WallLocalCF = CFrame.new(-11.35, 0, -6.05) * CFrame.Angles(0, math.rad(90), 0),
			MatLocalPos = Vector3.new(-9.15, 0.015, -6.05),
		},
		{
			Key = "Vests",
			ModalTarget = "Booth_Vests",
			Header = "ARMOR & MEDS",
			Sub = "VESTS & MEDKITS",
			ObjectName = "ARMOR & MEDKIT CLOSET",
			PromptAction = "OPEN ARMOR & MEDS",
			Accent = Color3.fromRGB(38, 214, 242),
			WallLocalCF = CFrame.new(11.35, 0, -6.05) * CFrame.Angles(0, math.rad(-90), 0),
			MatLocalPos = Vector3.new(9.15, 0.015, -6.05),
		},
		{
			Key = "Upgrades",
			ModalTarget = "Booth_Upgrades",
			Header = "UPGRADES",
			Sub = "TINKERER BENCH",
			ObjectName = "TINKERER WORKBENCH",
			PromptAction = "OPEN UPGRADES",
			Accent = Color3.fromRGB(168, 85, 247),
			WallLocalCF = CFrame.new(-11.20, 0, 8.15) * CFrame.Angles(0, math.rad(90), 0),
			MatLocalPos = Vector3.new(-9.15, 0.015, 8.15),
		},
		{
			Key = "Vehicles",
			ModalTarget = "Booth_Vehicles",
			Header = "VEHICLES",
			Sub = "KEYS & DISPATCH",
			ObjectName = "GARAGE KEY BOARD",
			PromptAction = "OPEN VEHICLES",
			Accent = Color3.fromRGB(16, 198, 129),
			WallLocalCF = CFrame.new(11.25, 0, 7.75) * CFrame.Angles(0, math.rad(-90), 0),
			MatLocalPos = Vector3.new(9.15, 0.015, 7.75),
		},
	}

	local darkOak = Color3.fromRGB(78, 52, 34)
	local warmCedar = Color3.fromRGB(132, 92, 58)
	local gunmetal = Color3.fromRGB(48, 56, 68)
	local brushedSteel = Color3.fromRGB(116, 128, 142)
	local oliveTin = Color3.fromRGB(78, 92, 66)
	local medWhite = Color3.fromRGB(242, 244, 248)
	local medCrossRed = Color3.fromRGB(218, 48, 48)
	local brassCol = Color3.fromRGB(198, 156, 74)

	for stIdx, st in ipairs(STATIONS) do
		local boothModel = Instance.new("Model")
		boothModel.Name = string.format("%s_IndoorStation_%s", shelterId, st.Key)
		boothModel:SetAttribute("ModalTarget", st.ModalTarget)
		boothModel:SetAttribute("BoothModalTarget", st.ModalTarget)
		boothModel:SetAttribute("BoothTitle", st.Header)
		boothModel:SetAttribute("TriggerRadius", INDOOR_TRIGGER_RADIUS)
		boothModel.Parent = shelterModel

		-- Station local space: +Z points OUTWARD into the room toward the player!
		local stationRot = houseFloorRot * st.WallLocalCF

		local function stPart(
			name: string,
			size: Vector3,
			relCF: CFrame,
			col: Color3,
			mat: Enum.Material,
			shape: Enum.PartType?,
			trans: number?
		): Part
			local p = makeAnchoredPart(boothModel, name, size, stationRot * relCF, col, mat)
			if shape then
				p.Shape = shape
			end
			if trans then
				p.Transparency = trans
			end
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.CastShadow = false
			return p
		end

		if st.Key == "Weapons" then
			-- 1) Tactical Gun Cabinet: Open wooden & gunmetal rifle rack with 3D blasters & olive ammo tins!
			local cabBack = stPart("GunCabinetBackboard", Vector3.new(3.5, 5.8, 0.22), CFrame.new(0, 2.9, -0.45), darkOak, Enum.Material.Wood)
			boothModel.PrimaryPart = cabBack
			stPart("GunCabinetSideL", Vector3.new(0.22, 5.8, 1.15), CFrame.new(-1.64, 2.9, 0.02), darkOak, Enum.Material.Wood)
			stPart("GunCabinetSideR", Vector3.new(0.22, 5.8, 1.15), CFrame.new(1.64, 2.9, 0.02), darkOak, Enum.Material.Wood)
			stPart("GunCabinetBaseChest", Vector3.new(3.5, 1.35, 1.22), CFrame.new(0, 0.68, 0.05), warmCedar, Enum.Material.Wood)
			stPart("GunCabinetCrown", Vector3.new(3.7, 0.26, 1.32), CFrame.new(0, 5.88, 0.08), darkOak, Enum.Material.Wood)
			stPart("GunCabinetShelfMid", Vector3.new(3.2, 0.14, 1.05), CFrame.new(0, 2.15, 0.0), gunmetal, Enum.Material.Metal)

			local weaponRows = {
				{ Y = 4.65, Tpl = fpsRifleTemplate or railgunTemplate, Tag = "RifleTop" },
				{ Y = 3.55, Tpl = fpsShotgunTemplate or pulseTemplate, Tag = "ShotgunMid" },
				{ Y = 2.65, Tpl = pulseTemplate or fpsRifleTemplate, Tag = "CarbineLow" },
			}
			for _, wRow in ipairs(weaponRows) do
				stPart("RackSteelBracketL_" .. wRow.Tag, Vector3.new(0.12, 0.18, 0.38), CFrame.new(-0.78, wRow.Y - 0.14, -0.18), brushedSteel, Enum.Material.Metal)
				stPart("RackSteelBracketR_" .. wRow.Tag, Vector3.new(0.12, 0.18, 0.38), CFrame.new(0.78, wRow.Y - 0.14, -0.18), brushedSteel, Enum.Material.Metal)
				if wRow.Tpl then
					local wMesh = spawnStaticMeshShell(
						wRow.Tpl,
						boothModel,
						"CabinetMountedWeapon_" .. wRow.Tag,
						Vector3.new(0.36, 0.92, 2.55),
						stationRot * CFrame.new(0, wRow.Y, -0.06) * CFrame.Angles(0, math.rad(90), 0)
					)
					wMesh.CastShadow = false
				else
					stPart("FallbackRifleBody_" .. wRow.Tag, Vector3.new(2.35, 0.32, 0.22), CFrame.new(0, wRow.Y, -0.06), gunmetal, Enum.Material.Metal)
					stPart("FallbackRifleBarrel_" .. wRow.Tag, Vector3.new(0.85, 0.12, 0.12), CFrame.new(1.15, wRow.Y + 0.06, -0.06), brushedSteel, Enum.Material.Metal)
				end
			end

			for tIdx, tx in ipairs({ -0.95, 0.0, 0.95 }) do
				stPart("GunCabinetAmmoTin_" .. tostring(tIdx), Vector3.new(0.74, 0.56, 0.86), CFrame.new(tx, 1.64, 0.05), oliveTin, Enum.Material.Metal)
				stPart("AmmoTinStripe_" .. tostring(tIdx), Vector3.new(0.76, 0.10, 0.88), CFrame.new(tx, 1.72, 0.05), st.Accent, Enum.Material.SmoothPlastic)
			end
		elseif st.Key == "Vests" then
			-- 2) Armor & Medkit Closet: Fortified wooden hall closet with tactical vest stands & red-cross first-aid shelves!
			local closetBack = stPart("ArmorClosetBackboard", Vector3.new(3.5, 5.8, 0.22), CFrame.new(0, 2.9, -0.45), darkOak, Enum.Material.Wood)
			boothModel.PrimaryPart = closetBack
			stPart("ArmorClosetSideL", Vector3.new(0.22, 5.8, 1.20), CFrame.new(-1.64, 2.9, 0.04), darkOak, Enum.Material.Wood)
			stPart("ArmorClosetSideR", Vector3.new(0.22, 5.8, 1.20), CFrame.new(1.64, 2.9, 0.04), darkOak, Enum.Material.Wood)
			stPart("ArmorClosetBase", Vector3.new(3.5, 0.55, 1.24), CFrame.new(0, 0.28, 0.05), warmCedar, Enum.Material.Wood)
			stPart("ArmorClosetTopShelf", Vector3.new(3.26, 0.16, 1.12), CFrame.new(0, 4.18, 0.02), warmCedar, Enum.Material.Wood)
			stPart("ArmorClosetCrown", Vector3.new(3.7, 0.26, 1.32), CFrame.new(0, 5.88, 0.08), darkOak, Enum.Material.Wood)

			for vIdx, vSpec in ipairs({
				{ X = -0.82, Tpl = kevlarVestTemplate, Col = Color3.fromRGB(52, 74, 92) },
				{ X = 0.82, Tpl = exoVestTemplate or kevlarVestTemplate, Col = Color3.fromRGB(38, 138, 168) },
			}) do
				stPart("VestStandRod_" .. tostring(vIdx), Vector3.new(2.2, 0.14, 0.14), CFrame.new(vSpec.X, 1.65, 0.08) * CFrame.Angles(0, 0, math.rad(90)), brushedSteel, Enum.Material.Metal, Enum.PartType.Cylinder)
				if vSpec.Tpl then
					local vestClone = spawnStaticMeshShell(
						vSpec.Tpl,
						boothModel,
						"ClosetVestDisplay_" .. tostring(vIdx),
						Vector3.new(1.32, 1.68, 0.84),
						stationRot * CFrame.new(vSpec.X, 2.65, 0.10)
					)
					vestClone.CastShadow = false
				else
					stPart("ClosetVestDisplay_" .. tostring(vIdx), Vector3.new(1.24, 1.54, 0.68), CFrame.new(vSpec.X, 2.65, 0.10), vSpec.Col, Enum.Material.Fabric)
				end
			end

			for mIdx, mx in ipairs({ -0.88, 0.88 }) do
				stPart("FirstAidMedkitBox_" .. tostring(mIdx), Vector3.new(1.12, 0.84, 0.66), CFrame.new(mx, 4.68, 0.08), medWhite, Enum.Material.SmoothPlastic)
				stPart("MedkitRedCrossH_" .. tostring(mIdx), Vector3.new(0.46, 0.14, 0.06), CFrame.new(mx, 4.68, 0.42), medCrossRed, Enum.Material.SmoothPlastic)
				stPart("MedkitRedCrossV_" .. tostring(mIdx), Vector3.new(0.14, 0.46, 0.06), CFrame.new(mx, 4.68, 0.42), medCrossRed, Enum.Material.SmoothPlastic)
			end
		elseif st.Key == "Upgrades" then
			-- 3) Survivor Tinkerer Workbench: Heavy timber bench, pegboard wall tools, desk lamp & glowing Alien Core Analyzer!
			local benchTop = stPart("TinkerWorkbenchTableTop", Vector3.new(3.6, 0.24, 1.48), CFrame.new(0, 2.55, 0.15), warmCedar, Enum.Material.Wood)
			boothModel.PrimaryPart = benchTop
			for lIdx, lx in ipairs({ -1.55, 1.55 }) do
				stPart("TinkerWorkbenchLegF_" .. tostring(lIdx), Vector3.new(0.24, 2.45, 0.24), CFrame.new(lx, 1.22, 0.72), darkOak, Enum.Material.Wood)
				stPart("TinkerWorkbenchLegR_" .. tostring(lIdx), Vector3.new(0.24, 2.45, 0.24), CFrame.new(lx, 1.22, -0.42), darkOak, Enum.Material.Wood)
			end
			stPart("WorkbenchLowerShelf", Vector3.new(3.2, 0.14, 1.15), CFrame.new(0, 0.75, 0.15), darkOak, Enum.Material.WoodPlanks)
			stPart("WorkbenchPegboardBack", Vector3.new(3.5, 2.75, 0.14), CFrame.new(0, 4.15, -0.48), Color3.fromRGB(112, 82, 54), Enum.Material.Wood)
			stPart("PegboardToolWrench", Vector3.new(0.18, 1.15, 0.08), CFrame.new(-1.05, 4.25, -0.38) * CFrame.Angles(0, 0, math.rad(18)), brushedSteel, Enum.Material.Metal)
			stPart("PegboardToolHammerHandle", Vector3.new(0.12, 1.05, 0.08), CFrame.new(-0.35, 4.18, -0.38), warmCedar, Enum.Material.Wood)
			stPart("PegboardToolHammerHead", Vector3.new(0.52, 0.20, 0.14), CFrame.new(-0.35, 4.68, -0.38), gunmetal, Enum.Material.Metal)
			stPart("PegboardToolDriver", Vector3.new(0.12, 0.92, 0.08), CFrame.new(0.32, 4.25, -0.38), Color3.fromRGB(218, 158, 38), Enum.Material.SmoothPlastic)

			-- Gooseneck Brass Desk Lamp with downward warm SpotLight
			stPart("WorkbenchDeskLampBase", Vector3.new(0.14, 0.56, 0.56), CFrame.new(1.18, 2.74, -0.05) * CFrame.Angles(0, 0, math.rad(90)), brassCol, Enum.Material.Metal, Enum.PartType.Cylinder)
			stPart("WorkbenchDeskLampArm", Vector3.new(1.25, 0.10, 0.10), CFrame.new(1.06, 3.32, 0.05) * CFrame.Angles(0, 0, math.rad(72)), brassCol, Enum.Material.Metal, Enum.PartType.Cylinder)
			local lampShade = stPart("WorkbenchDeskLampShade", Vector3.new(0.38, 0.62, 0.62), CFrame.new(0.76, 3.78, 0.15) * CFrame.Angles(0, 0, math.rad(115)), brassCol, Enum.Material.Metal, Enum.PartType.Cylinder)
			local benchSpot = Instance.new("SpotLight")
			benchSpot.Face = Enum.NormalId.Bottom
			benchSpot.Color = Color3.fromRGB(255, 224, 168)
			benchSpot.Brightness = 1.8
			benchSpot.Range = 10
			benchSpot.Angle = 68
			benchSpot.Shadows = false
			benchSpot.Parent = lampShade

			-- Glowing Spinning Alien Core Analyzer Cradle on the Workbench
			stPart("CoreAnalyzerCradle", Vector3.new(0.18, 1.15, 1.15), CFrame.new(-0.35, 2.76, 0.22) * CFrame.Angles(0, 0, math.rad(90)), gunmetal, Enum.Material.Metal, Enum.PartType.Cylinder)
			local coreSpinCF = stationRot * CFrame.new(-0.35, 3.46, 0.22)
			local coreParts: { SpinningBoothPropPart } = {}
			if energyCoreTemplate then
				local coreClone = spawnStaticMeshShell(
					energyCoreTemplate,
					boothModel,
					"Alien_EnergyCorePickup",
					Vector3.new(0.96, 0.96, 0.56),
					coreSpinCF
				)
				coreClone.CastShadow = false
				table.insert(coreParts, { Part = coreClone, RelOffset = CFrame.identity })
			else
				local fallbackCore = stPart("Alien_EnergyCorePickup", Vector3.new(0.72, 0.72, 0.72), CFrame.new(-0.35, 3.46, 0.22), st.Accent, Enum.Material.Neon, Enum.PartType.Ball, 0.12)
				table.insert(coreParts, { Part = fallbackCore, RelOffset = CFrame.identity })
			end
			local gyro = stPart("CoreAnalyzerGyroRing", Vector3.new(0.06, 1.28, 1.28), CFrame.new(-0.35, 3.46, 0.22), st.Accent, Enum.Material.Neon, Enum.PartType.Cylinder, 0.22)
			table.insert(coreParts, { Part = gyro, RelOffset = CFrame.Angles(math.rad(28), 0, math.rad(90)) })
			table.insert(spinningBoothWeapons, {
				Parts = coreParts,
				BaseCF = coreSpinCF,
				PhaseOffset = shelterIndex * 1.1 + stIdx * 0.9,
				TiltZRad = 0,
			})
		else
			-- 4) Garage Key Board & Dispatch Radio (0 vehicle models -> 100% safe for Frostpeak Park & indoor living rooms!):
			--    Wall key-hook board with dangling car keys, Leo's City Evacuation Route Map, CB Dispatch Radio & red tool chest!
			local toolChest = stPart("GarageToolChestCabinet", Vector3.new(3.3, 2.25, 1.28), CFrame.new(0, 1.12, 0.10), Color3.fromRGB(178, 44, 42), Enum.Material.Metal)
			boothModel.PrimaryPart = toolChest
			for dIdx = 1, 3 do
				stPart("GarageToolChestDrawer_" .. tostring(dIdx), Vector3.new(2.85, 0.42, 0.08), CFrame.new(0, 0.48 + (dIdx - 1) * 0.56, 0.76), brushedSteel, Enum.Material.Metal)
			end
			stPart("GarageDeskCounterTop", Vector3.new(3.45, 0.16, 1.38), CFrame.new(0, 2.32, 0.10), darkOak, Enum.Material.Wood)

			-- Vintage CB Dispatch Radio with glowing emerald frequency dial & whip antenna
			stPart("DispatchRadioConsole", Vector3.new(1.38, 0.68, 0.88), CFrame.new(0.76, 2.74, 0.12), gunmetal, Enum.Material.Metal)
			stPart("DispatchRadioDial", Vector3.new(0.78, 0.24, 0.06), CFrame.new(0.62, 2.78, 0.58), st.Accent, Enum.Material.Neon, nil, 0.12)
			stPart("DispatchRadioWhipAntenna", Vector3.new(2.15, 0.06, 0.06), CFrame.new(1.32, 4.10, -0.18) * CFrame.Angles(0, 0, math.rad(86)), brushedSteel, Enum.Material.Metal, Enum.PartType.Cylinder)

			-- Wall-Mounted Wooden Key-Hook Pegboard with 4 Hanging Brass/Steel Vehicle Keys
			stPart("GarageKeyBoardPlaque", Vector3.new(1.65, 1.35, 0.14), CFrame.new(-0.85, 4.35, -0.46), darkOak, Enum.Material.Wood)
			for kIdx = 1, 4 do
				local kx = -1.42 + (kIdx - 1) * 0.38
				stPart("KeyHookPeg_" .. tostring(kIdx), Vector3.new(0.08, 0.08, 0.18), CFrame.new(kx, 4.62, -0.34), brassCol, Enum.Material.Metal)
				stPart("HangingVehicleKeyFob_" .. tostring(kIdx), Vector3.new(0.18, 0.36, 0.06), CFrame.new(kx, 4.36, -0.28), if kIdx % 2 == 0 then st.Accent else brassCol, Enum.Material.Metal)
			end

			-- Framed Leo's City Evacuation Route Map beside the Key Board
			local mapBoard = stPart("CityEvacMapBoard", Vector3.new(1.68, 1.35, 0.12), CFrame.new(0.92, 4.35, -0.46), Color3.fromRGB(234, 224, 198), Enum.Material.SmoothPlastic)
			attachCityEvacMapGui(mapBoard)
		end

		-- Mounted Station Header Plaque above the station (clear, warm, readable at a glance!)
		local plaque = stPart("StationWoodenPlaque", Vector3.new(3.55, 1.05, 0.18), CFrame.new(0, 6.58, 0.18), Color3.fromRGB(16, 22, 32), Enum.Material.Metal)
		attachMilitaryStencilPlaca(plaque, st.Header, st.Sub, st.Accent)

		-- Cozy Color-Coded Indoor Floor Mat (TriggerRadius = 2.95, ReleaseRadius = 3.85; spaced >= 13.8 studs apart!)
		local padPos = (houseFloorRot * CFrame.new(st.MatLocalPos)).Position
		local steelOuterRing = makeAnchoredPart(
			boothModel,
			"BoothFloorSteelOuterRing",
			Vector3.new(0.05, 4.65, 4.65),
			CFrame.new(padPos) * CFrame.Angles(0, 0, math.rad(90)),
			brushedSteel,
			Enum.Material.Metal
		)
		steelOuterRing.Shape = Enum.PartType.Cylinder
		steelOuterRing.Reflectance = 0.14
		steelOuterRing.CanCollide = false
		steelOuterRing.CanQuery = false
		steelOuterRing.CanTouch = false
		steelOuterRing.CastShadow = false
		steelOuterRing:SetAttribute("ModalTarget", st.ModalTarget)
		steelOuterRing:SetAttribute("BoothModalTarget", st.ModalTarget)
		steelOuterRing:SetAttribute("TriggerRadius", INDOOR_TRIGGER_RADIUS)

		local neonOuterRing = makeAnchoredPart(
			boothModel,
			"BoothFloorNeonRing",
			Vector3.new(0.065, 4.28, 4.28),
			CFrame.new(padPos + Vector3.new(0, 0.005, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			st.Accent,
			Enum.Material.Neon
		)
		neonOuterRing.Shape = Enum.PartType.Cylinder
		neonOuterRing.Transparency = 0.24
		neonOuterRing.CanCollide = false
		neonOuterRing.CanQuery = false
		neonOuterRing.CanTouch = false
		neonOuterRing.CastShadow = false

		local padInner = makeAnchoredPart(
			boothModel,
			"BoothFloorPadInner",
			Vector3.new(0.08, 3.76, 3.76),
			CFrame.new(padPos + Vector3.new(0, 0.012, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(26, 30, 38),
			Enum.Material.Fabric
		)
		padInner.Shape = Enum.PartType.Cylinder
		padInner.CanCollide = false
		padInner.CanQuery = false
		padInner.CanTouch = false
		padInner.CastShadow = false
		attachSafeHouseMatGui(padInner, st.Header, st.Accent)

		local stationLight = Instance.new("PointLight")
		stationLight.Color = st.Accent
		stationLight.Brightness = 0.75
		stationLight.Range = 9
		stationLight.Shadows = false
		stationLight.Parent = plaque

		-- Zero-Hold ProximityPrompt for effortless click / controller / mobile tap access
		local promptHost = stPart("BoothPromptAnchor", Vector3.new(0.8, 0.8, 0.8), CFrame.new(0, 3.4, 1.15), st.Accent, Enum.Material.SmoothPlastic, nil, 1.0)
		local modalTarget = st.ModalTarget
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "SafeHouseStationPrompt"
		prompt.Enabled = true
		prompt.ActionText = st.PromptAction
		prompt.ObjectText = st.ObjectName
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
		prompt.MaxActivationDistance = 6.4
		prompt.RequiresLineOfSight = false
		prompt.HoldDuration = 0
		prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
		prompt.Parent = promptHost

		prompt.Triggered:Connect(function(player: Player)
			if removePlayerFromAllSquadBoothsRef then
				removePlayerFromAllSquadBoothsRef(player)
			end
			playerActiveShopPad[player.UserId] = modalTarget
			Remotes.OpenSpeedShop:FireClient(player, modalTarget)
		end)

		local groundShopSensor = makeAnchoredPart(
			boothModel,
			"ShopBoothSensorZone",
			Vector3.new(6.2, 5.8, 5.8),
			CFrame.new(padPos + Vector3.new(0, 3.1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			st.Accent,
			Enum.Material.SmoothPlastic
		)
		groundShopSensor.Shape = Enum.PartType.Cylinder
		groundShopSensor.Transparency = 1
		groundShopSensor.CanCollide = false
		groundShopSensor.CanQuery = false
		groundShopSensor.CanTouch = true
		groundShopSensor.CastShadow = false
		groundShopSensor.Touched:Connect(function(hit: BasePart)
			local hitModel = hit:FindFirstAncestorOfClass("Model")
			if hitModel and Players:GetPlayerFromCharacter(hitModel) then
				if triggerImmediateBoothEvalRef then
					triggerImmediateBoothEvalRef()
				end
			end
		end)

		table.insert(activeShopBoothPads, {
			Id = boothModel.Name,
			ModalTarget = modalTarget,
			Header = st.Header,
			PadCenter = padPos,
			GroundY = houseFloorTopY,
			NeonRing = neonOuterRing,
			AccentColor = st.Accent,
			TriggerRadius = INDOOR_TRIGGER_RADIUS,
			ReleaseRadius = INDOOR_RELEASE_RADIUS,
		})
	end
end

local function refreshSquadBoothVisuals(booth: SquadMatchmakingBoothRuntime)
	local now = os.clock()
	local count = math.clamp(#booth.Occupants, 0, 4)
	local bState = booth.State
	local isOccupied = (count >= 1) and (bState ~= "Idle")
	local capSlots = if bState == "Countdown" and booth.MaxPlayers > 0
		then math.clamp(booth.MaxPlayers, 1, 4)
		else 4
	local isFull = isOccupied and (count >= capSlots)

	local topTitleText: string
	local bottomStatusText: string
	local activeAccent: Color3
	local pillTextCol = Color3.fromRGB(8, 12, 18)

	if not isOccupied then
		topTitleText = "PLAY - DEPLOY TO CITY"
		bottomStatusText = string.format("SQUAD POD %d (1-4 PLAYERS)", booth.BoothIndex)
		activeAccent = SQUAD_EMERALD
	elseif bState == "Configuring" then
		if now < booth.FullFlashUntil and count >= 4 then
			topTitleText = "POD FULL (4/4)"
		else
			topTitleText = string.format("SQUAD POD %d (1-4 PLAYERS)", booth.BoothIndex)
		end
		bottomStatusText = "SELECT SQUAD SIZE OR PRESS DEPLOY!"
		activeAccent = SQUAD_GOLD
	else
		local remSec = math.max(1, math.ceil(math.max(0, booth.CountdownRemaining)))
		if isFull then
			if now < booth.FullFlashUntil then
				topTitleText = string.format("POD FULL (%d/%d)", count, capSlots)
			else
				topTitleText = string.format("SQUAD POD %d  |  POD FULL (%d/%d)", booth.BoothIndex, count, capSlots)
			end
			bottomStatusText = string.format("%d / %d FULL  |  DEPLOYING IN %ds!", count, capSlots, remSec)
		else
			topTitleText = string.format("SQUAD POD %d  [ %d / %d ]", booth.BoothIndex, count, capSlots)
			bottomStatusText = string.format("%d / %d PLAYERS  |  DEPLOYING IN %ds", count, capSlots, remSec)
		end
		activeAccent = if remSec <= 3 then SQUAD_EMERALD else SQUAD_GOLD
	end

	for _, sv in ipairs(booth.SignVisuals) do
		sv.TitleLabel.Text = topTitleText
		sv.TitleLabel.TextColor3 = if not isOccupied then Color3.fromRGB(110, 255, 198) else Color3.fromRGB(255, 255, 255)
		sv.StatusLabel.Text = bottomStatusText
		sv.StatusLabel.TextColor3 = pillTextCol
		sv.StatusBg.BackgroundColor3 = activeAccent
		sv.BorderStroke.Color = activeAccent
	end

	if booth.JoinRing and booth.JoinRing.Parent then
		booth.JoinRing.Material = Enum.Material.Neon
		booth.JoinRing.Color = if isOccupied then activeAccent else SQUAD_EMERALD
		booth.JoinRing.Transparency = if isOccupied then 0.06 else 0.20
	end

	if booth.PortalEnergyField and booth.PortalEnergyField.Parent then
		booth.PortalEnergyField.Color = if isOccupied then Color3.fromRGB(34, 218, 158) else SQUAD_EMERALD
		booth.PortalEnergyField.Transparency = if isOccupied then 0.68 else 0.82
	end

	for stepIdx, chevParts in ipairs(booth.ApproachChevrons) do
		local baseTrans = if isOccupied then 0.06 else (0.12 + (stepIdx - 1) * 0.07)
		local chevCol = if isOccupied then activeAccent else SQUAD_EMERALD
		for _, cp in ipairs(chevParts) do
			if cp and cp.Parent then
				cp.Color = chevCol
				cp.Transparency = baseTrans
			end
		end
	end

	for slotIdx, circle in ipairs(booth.ReadyCircles) do
		local lit = (slotIdx <= count) and isOccupied
		local allowed = (slotIdx <= capSlots)
		if circle.Ring and circle.Ring.Parent then
			circle.Ring.Color = if lit
				then (if isFull then SQUAD_GOLD else SQUAD_EMERALD)
				else SQUAD_OPEN_SLATE
			circle.Ring.Material = if lit then Enum.Material.Neon else Enum.Material.Metal
			circle.Ring.Transparency = if lit then 0.14 elseif allowed then 0.18 else 0.62
		end
		if circle.BadgeLabel and circle.BadgeLabel.Parent then
			circle.BadgeLabel.Text = if lit
				then (tostring(slotIdx) .. " READY")
				elseif allowed then tostring(slotIdx)
				else "LOCKED"
			circle.BadgeLabel.TextColor3 = if lit
				then (if isFull then SQUAD_GOLD else SQUAD_EMERALD)
				elseif allowed then Color3.fromRGB(203, 213, 225)
				else Color3.fromRGB(100, 116, 139)
		end
	end

	if booth.DeployPrompt and booth.DeployPrompt.Parent then
		booth.DeployPrompt.Enabled = false
		booth.DeployPrompt.ObjectText = string.format("SQUAD POD %d (%d/%d)", booth.BoothIndex, count, capSlots)
		booth.DeployPrompt.ActionText = "DEPLOY TO CITY"
	end

	local prefix = "SquadBooth" .. tostring(booth.BoothIndex)
	local wsCountAttr = prefix .. "Count"
	if Workspace:GetAttribute(wsCountAttr) ~= count then
		Workspace:SetAttribute(wsCountAttr, count)
	end
	local wsStateAttr = prefix .. "State"
	if Workspace:GetAttribute(wsStateAttr) ~= bState then
		Workspace:SetAttribute(wsStateAttr, bState)
	end
	local wsMaxAttr = prefix .. "Max"
	if Workspace:GetAttribute(wsMaxAttr) ~= capSlots then
		Workspace:SetAttribute(wsMaxAttr, capSlots)
	end
	local cdAttrVal = if bState == "Countdown"
		then math.max(1, math.ceil(math.max(0, booth.CountdownRemaining)))
		else -1
	local wsCdAttr = prefix .. "Countdown"
	if Workspace:GetAttribute(wsCdAttr) ~= cdAttrVal then
		Workspace:SetAttribute(wsCdAttr, cdAttrVal)
	end
end

local SKY_LOBBY_CENTER = Vector3.new(0.0, 320.4, 440.0)
local HANGAR_STAGE_BAY_CENTER = Vector3.new(160.0, 320.4, 440.0)
local HANGAR_STAGE_TURNTABLE_Y = 320.465
local HANGAR_STAGE_VEHICLE_YAW_DEG = 128.0
local SKY_LOBBY_ROTUNDA_Z = 434.0
local SKY_LOBBY_FLOOR_TOP_Y = 320.4
local SKY_LOBBY_CEILING_Y = 356.4
local SKY_LOBBY_WIDTH = 188.0 -- X in [-94.0, +94.0]
local SKY_LOBBY_DEPTH = 148.0 -- Z in [366.0, 514.0]
local SKY_LOBBY_SPAWN_STAND_Y = 323.55
local SKY_LOBBY_SPAWN_Z = 480.0
local SKY_LOBBY_SQUAD_Z = 380.5

local COL_FASCIA_OBSIDIAN = Color3.fromRGB(11, 14, 20) -- #0B0E14
local COL_FASCIA_BORDER = Color3.fromRGB(42, 52, 70) -- #2A3446
local COL_FASCIA_AMBER = Color3.fromRGB(245, 158, 11) -- #F59E0B
local COL_FASCIA_WHITE = Color3.fromRGB(255, 255, 255) -- #FFFFFF
local COL_FASCIA_SILVER = Color3.fromRGB(203, 213, 225) -- #CBD5E1
local COL_ARCH_BRASS = Color3.fromRGB(218, 158, 52)

-- Signature Ages 4-10 Color Identity for the 5 Sky Command Lobby Specialist Pavilions
local COL_BOOTH_WEAPONS = Color3.fromRGB(34, 211, 238) -- Tactical Cyan
local COL_BOOTH_VESTS = Color3.fromRGB(16, 185, 129) -- Emerald-Teal
local COL_BOOTH_UPGRADES = Color3.fromRGB(245, 158, 11) -- Warm Amber-Orange
local COL_BOOTH_VEHICLES = Color3.fromRGB(239, 68, 68) -- Racing Crimson-Red
local COL_BOOTH_VIP_GOLD = Color3.fromRGB(251, 191, 36) -- Royal Gold
local COL_BOOTH_VIP_VIOLET = Color3.fromRGB(168, 85, 247) -- Royal Violet

type SkyShopBoothSpec = {
	Id: string,
	ModalTarget: string,
	Header: string,
	Sub: string,
	Accent: Color3,
	SecondaryAccent: Color3,
	BoothX: number,
	PadX: number,
	Z: number,
	PavWidth: number,
	PavDepth: number,
	PavHeight: number,
	FaceDir: Vector3,
}

local SKY_SHOP_BOOTH_LAYOUT: { SkyShopBoothSpec } = {
	{
		Id = "SkyShopBooth_Weapons",
		ModalTarget = "Booth_Weapons",
		Header = "WEAPONS ARMORY",
		Sub = "GUNS & PLASMA RIFLES",
		Accent = COL_BOOTH_WEAPONS,
		SecondaryAccent = Color3.fromRGB(14, 165, 233),
		BoothX = -73.0,
		PadX = -61.0,
		Z = 406.0,
		PavWidth = 21.0,
		PavDepth = 13.5,
		PavHeight = 14.5,
		FaceDir = Vector3.new(1, 0, 0),
	},
	{
		Id = "SkyShopBooth_Vests",
		ModalTarget = "Booth_Vests",
		Header = "BODY ARMOR",
		Sub = "VESTS & EXO-SHIELDS",
		Accent = COL_BOOTH_VESTS,
		SecondaryAccent = Color3.fromRGB(52, 211, 153),
		BoothX = -73.0,
		PadX = -61.0,
		Z = 442.0,
		PavWidth = 21.0,
		PavDepth = 13.5,
		PavHeight = 14.5,
		FaceDir = Vector3.new(1, 0, 0),
	},
	{
		Id = "SkyShopBooth_Upgrades",
		ModalTarget = "Booth_Upgrades",
		Header = "TECH UPGRADES",
		Sub = "POWER, ENGINE & TURRET LAB",
		Accent = COL_BOOTH_UPGRADES,
		SecondaryAccent = Color3.fromRGB(251, 191, 36),
		BoothX = -73.0,
		PadX = -61.0,
		Z = 478.0,
		PavWidth = 21.0,
		PavDepth = 13.5,
		PavHeight = 14.5,
		FaceDir = Vector3.new(1, 0, 0),
	},
	{
		Id = "SkyShopBooth_Vehicles",
		ModalTarget = "Booth_Vehicles",
		Header = "VEHICLES",
		Sub = "CARS, TRUCKS & CUSTOM PAINT",
		Accent = COL_BOOTH_VEHICLES,
		SecondaryAccent = Color3.fromRGB(248, 113, 113),
		BoothX = 72.0,
		PadX = 58.5,
		Z = 415.0,
		PavWidth = 28.0,
		PavDepth = 16.5,
		PavHeight = 15.5,
		FaceDir = Vector3.new(-1, 0, 0),
	},
	{
		Id = "SkyShopBooth_VIP",
		ModalTarget = "Booth_VIP",
		Header = "VIP & EXOTICS",
		Sub = "SPECIAL MECHS & PASSES",
		Accent = COL_BOOTH_VIP_GOLD,
		SecondaryAccent = COL_BOOTH_VIP_VIOLET,
		BoothX = 72.0,
		PadX = 59.0,
		Z = 467.0,
		PavWidth = 25.0,
		PavDepth = 15.5,
		PavHeight = 15.5,
		FaceDir = Vector3.new(-1, 0, 0),
	},
}

local function attachSingleBuiltInShopSurfaceHeader(
	signBoard: BasePart,
	headerText: string,
	subText: string,
	accentColor: Color3?
)
	local accent = accentColor or COL_FASCIA_AMBER
	local sg = Instance.new("SurfaceGui")
	sg.Name = "SkyShopSingleHeaderGui"
	sg.Face = Enum.NormalId.Front
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 48
	sg.MaxDistance = 235
	sg.LightInfluence = 0
	sg.AlwaysOnTop = false
	sg.Parent = signBoard

	local bg = Instance.new("Frame")
	bg.Name = "HeaderFrame"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = COL_FASCIA_OBSIDIAN
	bg.BackgroundTransparency = 0.02
	bg.BorderSizePixel = 0
	bg.Parent = sg

	local stroke = Instance.new("UIStroke")
	stroke.Color = accent
	stroke.Thickness = 3
	stroke.Parent = bg

	local accentSpine = Instance.new("Frame")
	accentSpine.Name = "WarmGoldAccentSpine"
	accentSpine.Size = UDim2.new(1, 0, 0, 5)
	accentSpine.Position = UDim2.fromOffset(0, 0)
	accentSpine.BackgroundColor3 = accent
	accentSpine.BorderSizePixel = 0
	accentSpine.Parent = bg

	local leftSpine = Instance.new("Frame")
	leftSpine.Name = "WarmGoldLeftSpine"
	leftSpine.Size = UDim2.new(0, 5, 1, -18)
	leftSpine.Position = UDim2.fromOffset(8, 10)
	leftSpine.BackgroundColor3 = accent
	leftSpine.BorderSizePixel = 0
	leftSpine.Parent = bg

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Name = "TitleLabel"
	titleLbl.Size = UDim2.fromScale(0.90, 0.50)
	titleLbl.Position = UDim2.fromScale(0.05, 0.10)
	titleLbl.BackgroundTransparency = 1
	titleLbl.Font = Enum.Font.GothamBlack
	titleLbl.Text = headerText
	titleLbl.TextColor3 = COL_FASCIA_WHITE
	titleLbl.TextScaled = true
	titleLbl.Parent = bg

	local subPill = Instance.new("Frame")
	subPill.Name = "SubAccentPill"
	subPill.Size = UDim2.fromScale(0.88, 0.28)
	subPill.Position = UDim2.fromScale(0.06, 0.64)
	subPill.BackgroundColor3 = accent
	subPill.BorderSizePixel = 0
	subPill.Parent = bg
	local subCorner = Instance.new("UICorner")
	subCorner.CornerRadius = UDim.new(0.30, 0)
	subCorner.Parent = subPill

	local subLbl = Instance.new("TextLabel")
	subLbl.Name = "SubLabel"
	subLbl.Size = UDim2.fromScale(0.94, 0.86)
	subLbl.Position = UDim2.fromScale(0.03, 0.07)
	subLbl.BackgroundTransparency = 1
	subLbl.Font = Enum.Font.GothamBlack
	subLbl.Text = subText
	subLbl.TextColor3 = COL_FASCIA_OBSIDIAN
	subLbl.TextScaled = true
	subLbl.Parent = subPill
end

local function preserveShowcaseMeshAppearance(
	meshClone: BasePart,
	origTemplate: BasePart,
	optionalTint: Color3?
)
	meshClone:SetAttribute("WODTintableAppearance", true)
	meshClone:SetAttribute("WODOrigColor", origTemplate.Color)
	if meshClone:IsA("MeshPart") then
		local existingSA = meshClone:FindFirstChildOfClass("SurfaceAppearance")
		if existingSA then
			if optionalTint then
				local saTint = Color3.fromRGB(255, 255, 255):Lerp(optionalTint, 0.88)
				pcall(function()
					(existingSA :: any).Color = saTint
				end)
				meshClone.Color = optionalTint
			end
			return
		end
		if meshClone.TextureID ~= "" and optionalTint then
			meshClone.Color = Color3.fromRGB(255, 255, 255):Lerp(optionalTint, 0.88)
			return
		end
	end
	if optionalTint then
		meshClone.Color = optionalTint
	end
end

local function buildSkyCommandLobbyShopBooths(lobbyModel: Model, meshTemplates: Instance?)
	local existingShopFolder = lobbyModel:FindFirstChild("SkyShopBooths")
	if existingShopFolder then
		existingShopFolder:Destroy()
	end
	table.clear(skyShopBoothPads)
	table.clear(skySpinningBoothItems)

	local shopFolder = Instance.new("Folder")
	shopFolder.Name = "SkyShopBooths"
	shopFolder.Parent = lobbyModel

	-- Weapons templates
	local fpsRifleTemplate = findWODMeshTemplate(meshTemplates, "Weapon_FPSAssaultRifle")
	local fpsShotgunTemplate = findWODMeshTemplate(meshTemplates, "Weapon_FPSPlasmaShotgun")
	local minigunTemplate = findWODMeshTemplate(meshTemplates, "Weapon_RotaryMinigun")
	local railgunTemplate = findWODMeshTemplate(meshTemplates, "Weapon_TeslaRailgun")
	local rocketPodTemplate = findWODMeshTemplate(meshTemplates, "Weapon_RocketPodLauncher")
	local plasmaTemplate = findWODMeshTemplate(meshTemplates, "Weapon_HeavyPlasmaCannon")
	local pulseTemplate = findWODMeshTemplate(meshTemplates, "Weapon_PulseRifle")
	local singularityTemplate = findWODMeshTemplate(meshTemplates, "Weapon_AlienSingularityGun")

	-- Body Armor & Shield templates
	local kevlarVestTemplate = findWODMeshTemplate(meshTemplates, "Gear_TacticalKevlarVest")
	local exoVestTemplate = findWODMeshTemplate(meshTemplates, "Gear_ExoShieldReactorVest")
	local domeGenTemplate = findWODMeshTemplate(meshTemplates, "Shelter_DomeGenerator")

	-- Tech Upgrades template
	local energyCoreTemplate = findWODMeshTemplate(meshTemplates, "Alien_EnergyCorePickup")

	-- Vehicles & VIP Exotics templates
	local supercarTemplate = findWODMeshTemplate(meshTemplates, "CarBody_Supercar")
	local monsterTruckTemplate = findWODMeshTemplate(meshTemplates, "CarBody_MonsterTruck")
	local alloyWheelTemplate = findWODMeshTemplate(meshTemplates, "Wheel_SportAlloy")
	local offroadWheelTemplate = findWODMeshTemplate(meshTemplates, "Wheel_OffroadTreadTire")
	local cyberHoverTemplate = findWODMeshTemplate(meshTemplates, "CarBody_CyberHoverInterceptor")
	local alienMechAPCTemplate = findWODMeshTemplate(meshTemplates, "CarBody_AlienMechAPC")

	local darkSteel = Color3.fromRGB(24, 29, 38)
	local slateConcrete = Color3.fromRGB(44, 50, 60)
	local brushedSteel = Color3.fromRGB(92, 104, 120)
	local matteObsidian = Color3.fromRGB(13, 16, 24)
	local gold24K = Color3.fromRGB(238, 186, 48)
	local tireRubberDark = Color3.fromRGB(24, 27, 32)

	local function makeSkyBoothPart(
		parent: Instance,
		name: string,
		size: Vector3,
		cf: CFrame,
		color: Color3,
		material: Enum.Material
	): Part
		local p = makeAnchoredPart(parent, name, size, cf, color, material)
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		return p
	end

	local function mountWallWeaponDisplay(
		parent: Instance,
		mountCF: CFrame,
		tag: string,
		tpl: BasePart?,
		fallbackKind: string,
		accentCol: Color3
	)
		local bracketL = makeSkyBoothPart(
			parent,
			"WeaponRackHookL_" .. tag,
			Vector3.new(0.14, 0.24, 0.44),
			mountCF * CFrame.new(-0.92, -0.20, -0.18),
			brushedSteel,
			Enum.Material.Metal
		)
		bracketL.Reflectance = 0.18
		local bracketR = makeSkyBoothPart(
			parent,
			"WeaponRackHookR_" .. tag,
			Vector3.new(0.14, 0.24, 0.44),
			mountCF * CFrame.new(0.92, -0.20, -0.18),
			brushedSteel,
			Enum.Material.Metal
		)
		bracketR.Reflectance = 0.18

		local glowUnderline = makeSkyBoothPart(
			parent,
			"WeaponRackGlowBar_" .. tag,
			Vector3.new(2.55, 0.06, 0.08),
			mountCF * CFrame.new(0, -0.58, -0.06),
			accentCol,
			Enum.Material.Neon
		)
		glowUnderline.Transparency = 0.20

		if tpl then
			local wClone = tpl:Clone()
			wClone.Name = "ArmoryWallWeapon_" .. tag
			wClone.Size = if fallbackKind == "Minigun"
				then Vector3.new(0.68, 1.48, 3.65)
				elseif fallbackKind == "RocketPod" then Vector3.new(0.84, 1.52, 3.45)
				elseif fallbackKind == "Railgun" then Vector3.new(0.48, 1.38, 3.70)
				elseif fallbackKind == "Shotgun" then Vector3.new(0.44, 1.32, 3.05)
				else Vector3.new(0.42, 1.32, 3.35)
			wClone.CFrame = mountCF * CFrame.new(0, 0.10, -0.34) * CFrame.Angles(0, math.rad(90), 0)
			wClone.Anchored = true
			wClone.CanCollide = false
			wClone.CanQuery = false
			wClone.CanTouch = false
			wClone.CastShadow = false
			preserveShowcaseMeshAppearance(wClone, tpl, nil)
			wClone.Parent = parent
		elseif fallbackKind == "Minigun" then
			local housing = makeSkyBoothPart(
				parent,
				"ArmoryMinigunHousing_" .. tag,
				Vector3.new(1.55, 0.72, 0.62),
				mountCF * CFrame.new(-0.62, 0.08, -0.34),
				darkSteel,
				Enum.Material.Metal
			)
			housing.Reflectance = 0.20
			for bIdx = 1, 6 do
				local ang = (bIdx - 1) * (math.pi / 3)
				local by = 0.08 + math.sin(ang) * 0.19
				local bz = -0.34 + math.cos(ang) * 0.19
				local barrel = makeSkyBoothPart(
					parent,
					string.format("ArmoryMinigunBarrel_%s_%d", tag, bIdx),
					Vector3.new(2.05, 0.10, 0.10),
					mountCF * CFrame.new(0.88, by, bz) * CFrame.Angles(0, 0, math.rad(90)),
					brushedSteel,
					Enum.Material.Metal
				)
				barrel.Shape = Enum.PartType.Cylinder
				barrel.Reflectance = 0.24
			end
			local clamp = makeSkyBoothPart(
				parent,
				"ArmoryMinigunClamp_" .. tag,
				Vector3.new(0.16, 0.56, 0.56),
				mountCF * CFrame.new(1.42, 0.08, -0.34),
				accentCol,
				Enum.Material.Neon
			)
			clamp.Shape = Enum.PartType.Cylinder
			clamp.Transparency = 0.18
		elseif fallbackKind == "RocketPod" then
			local podBox = makeSkyBoothPart(
				parent,
				"ArmoryRocketPodBody_" .. tag,
				Vector3.new(2.85, 0.92, 0.78),
				mountCF * CFrame.new(0.05, 0.14, -0.36),
				Color3.fromRGB(58, 72, 56),
				Enum.Material.Metal
			)
			podBox.Reflectance = 0.14
			for rRow = -1, 1, 2 do
				for rCol = -1, 1, 2 do
					local tube = makeSkyBoothPart(
						parent,
						string.format("ArmoryRocketTube_%s_%d_%d", tag, rRow + 2, rCol + 2),
						Vector3.new(2.96, 0.30, 0.30),
						mountCF * CFrame.new(0.05, 0.14 + rRow * 0.20, -0.36 + rCol * 0.18),
						matteObsidian,
						Enum.Material.Metal
					)
					tube.Shape = Enum.PartType.Cylinder
				end
			end
			makeSkyBoothPart(
				parent,
				"ArmoryRocketGrip_" .. tag,
				Vector3.new(0.32, 0.55, 0.26),
				mountCF * CFrame.new(-0.45, -0.45, -0.36),
				matteObsidian,
				Enum.Material.SmoothPlastic
			)
		else
			local bodyLen = if fallbackKind == "Railgun" then 3.55 elseif fallbackKind == "Shotgun" then 2.85 else 3.15
			local receiver = makeSkyBoothPart(
				parent,
				"ArmoryWallReceiver_" .. tag,
				Vector3.new(bodyLen * 0.62, 0.50, 0.30),
				mountCF * CFrame.new(-0.22, 0.10, -0.32),
				if fallbackKind == "Railgun" then darkSteel else brushedSteel,
				Enum.Material.Metal
			)
			receiver.Reflectance = 0.20
			makeSkyBoothPart(
				parent,
				"ArmoryWallBarrel_" .. tag,
				Vector3.new(bodyLen * 0.48, 0.18, 0.18),
				mountCF * CFrame.new(bodyLen * 0.42, 0.18, -0.32),
				darkSteel,
				Enum.Material.Metal
			)
			makeSkyBoothPart(
				parent,
				"ArmoryWallStock_" .. tag,
				Vector3.new(0.86, 0.38, 0.24),
				mountCF * CFrame.new(-bodyLen * 0.42, -0.02, -0.32),
				matteObsidian,
				Enum.Material.SmoothPlastic
			)
			makeSkyBoothPart(
				parent,
				"ArmoryWallCore_" .. tag,
				Vector3.new(1.15, 0.08, 0.32),
				mountCF * CFrame.new(0.18, 0.22, -0.32),
				accentCol,
				Enum.Material.Neon
			)
		end
	end

	local function buildArmoredMannequinStand(
		parent: Instance,
		standCF: CFrame,
		tag: string,
		vestTpl: BasePart?,
		primaryVestCol: Color3,
		accentCol: Color3,
		withEnergyAegis: boolean
	)
		local plinth = makeSkyBoothPart(
			parent,
			"MannequinStandPlinth_" .. tag,
			Vector3.new(0.32, 3.2, 3.2),
			standCF * CFrame.new(0, 0.16, 0) * CFrame.Angles(0, 0, math.rad(90)),
			darkSteel,
			Enum.Material.Metal
		)
		plinth.Shape = Enum.PartType.Cylinder
		plinth.Reflectance = 0.14

		local plinthGlow = makeSkyBoothPart(
			parent,
			"MannequinStandGlow_" .. tag,
			Vector3.new(0.08, 3.36, 3.36),
			standCF * CFrame.new(0, 0.30, 0) * CFrame.Angles(0, 0, math.rad(90)),
			accentCol,
			Enum.Material.Neon
		)
		plinthGlow.Shape = Enum.PartType.Cylinder
		plinthGlow.Transparency = 0.22

		local spinePost = makeSkyBoothPart(
			parent,
			"MannequinSpinePost_" .. tag,
			Vector3.new(4.1, 0.38, 0.38),
			standCF * CFrame.new(0, 2.25, 0) * CFrame.Angles(0, 0, math.rad(90)),
			brushedSteel,
			Enum.Material.Metal
		)
		spinePost.Shape = Enum.PartType.Cylinder
		spinePost.Reflectance = 0.22

		-- Sculpted anatomical mannequin torso under-suit & neck/head bust
		makeSkyBoothPart(
			parent,
			"MannequinUnderTorso_" .. tag,
			Vector3.new(2.15, 2.45, 1.08),
			standCF * CFrame.new(0, 4.45, 0),
			Color3.fromRGB(30, 36, 46),
			Enum.Material.SmoothPlastic
		)
		local neck = makeSkyBoothPart(
			parent,
			"MannequinNeck_" .. tag,
			Vector3.new(0.55, 0.56, 0.56),
			standCF * CFrame.new(0, 5.88, 0) * CFrame.Angles(0, 0, math.rad(90)),
			brushedSteel,
			Enum.Material.Metal
		)
		neck.Shape = Enum.PartType.Cylinder
		local visorHead = makeSkyBoothPart(
			parent,
			"MannequinHelmetBust_" .. tag,
			Vector3.new(1.06, 1.12, 1.12),
			standCF * CFrame.new(0, 6.45, 0),
			darkSteel,
			Enum.Material.Metal
		)
		visorHead.Shape = Enum.PartType.Ball
		visorHead.Reflectance = 0.18
		makeSkyBoothPart(
			parent,
			"MannequinHelmetVisor_" .. tag,
			Vector3.new(0.84, 0.24, 0.28),
			standCF * CFrame.new(0, 6.48, -0.46),
			accentCol,
			Enum.Material.Neon
		).Transparency = 0.14

		if vestTpl then
			local vestClone = vestTpl:Clone()
			vestClone.Name = "MannequinArmorVestMesh_" .. tag
			vestClone.Size = Vector3.new(2.68, 2.65, 1.56)
			vestClone.CFrame = standCF * CFrame.new(0, 4.52, -0.04)
			vestClone.Anchored = true
			vestClone.CanCollide = false
			vestClone.CanQuery = false
			vestClone.CanTouch = false
			vestClone.CastShadow = false
			preserveShowcaseMeshAppearance(vestClone, vestTpl, nil)
			vestClone.Parent = parent
		else
			-- Multi-part 3D ballistic armor fallback
			local chestPlate = makeSkyBoothPart(
				parent,
				"FallbackVestChestPlate_" .. tag,
				Vector3.new(2.26, 1.88, 1.34),
				standCF * CFrame.new(0, 4.65, -0.04),
				primaryVestCol,
				Enum.Material.Metal
			)
			chestPlate.Reflectance = 0.18
			makeSkyBoothPart(
				parent,
				"FallbackVestTraumaInsert_" .. tag,
				Vector3.new(1.56, 1.22, 1.44),
				standCF * CFrame.new(0, 4.78, -0.06),
				darkSteel,
				Enum.Material.DiamondPlate
			)
			makeSkyBoothPart(
				parent,
				"FallbackVestBelt_" .. tag,
				Vector3.new(2.30, 0.28, 1.38),
				standCF * CFrame.new(0, 3.56, -0.02),
				matteObsidian,
				Enum.Material.SmoothPlastic
			)
			local reactorBadge = makeSkyBoothPart(
				parent,
				"FallbackVestReactorCore_" .. tag,
				Vector3.new(0.18, 0.68, 0.68),
				standCF * CFrame.new(0, 4.86, -0.74) * CFrame.Angles(0, math.rad(90), 0),
				accentCol,
				Enum.Material.Neon
			)
			reactorBadge.Shape = Enum.PartType.Cylinder
		end

		for _, sx in ipairs({ -1.36, 1.36 }) do
			local pTag = if sx < 0 then "L" else "R"
			local pauldron = makeSkyBoothPart(
				parent,
				string.format("MannequinPauldron_%s_%s", tag, pTag),
				Vector3.new(0.76, 0.68, 1.38),
				standCF * CFrame.new(sx, 5.45, 0) * CFrame.Angles(0, 0, math.rad(-sx * 10)),
				primaryVestCol,
				Enum.Material.Metal
			)
			pauldron.Reflectance = 0.20
		end

		if withEnergyAegis then
			local aegisBubble = makeSkyBoothPart(
				parent,
				"MannequinExoShieldBubble_" .. tag,
				Vector3.new(3.95, 4.35, 3.95),
				standCF * CFrame.new(0, 4.65, 0),
				accentCol,
				Enum.Material.ForceField
			)
			aegisBubble.Shape = Enum.PartType.Ball
			aegisBubble.Transparency = 0.45
		end
	end

	local function buildPavilionRoofEmblem(
		boothModel: Model,
		baseCF: CFrame,
		pavH: number,
		halfD: number,
		spec: SkyShopBoothSpec
	)
		local emblemFolder = Instance.new("Model")
		emblemFolder.Name = "SkyBoothRoofEmblem_" .. spec.ModalTarget
		emblemFolder.Parent = boothModel

		local roofAnchorCF = baseCF * CFrame.new(0, pavH + 0.98, -halfD * 0.28)
		-- Dual architectural steel support struts lifting the sculptural 3D roof icon cleanly above the header fascia!
		for _, sx in ipairs({ -2.4, 2.4 }) do
			local strut = makeSkyBoothPart(
				emblemFolder,
				"RoofEmblemStrut_" .. (if sx < 0 then "L" else "R"),
				Vector3.new(0.42, 3.6, 0.42),
				roofAnchorCF * CFrame.new(sx, 1.8, 0),
				darkSteel,
				Enum.Material.Metal
			)
			strut.Reflectance = 0.16
		end
		local plinthBar = makeSkyBoothPart(
			emblemFolder,
			"RoofEmblemPedestalBar",
			Vector3.new(7.4, 0.42, 1.45),
			roofAnchorCF * CFrame.new(0, 3.65, 0),
			matteObsidian,
			Enum.Material.Metal
		)
		plinthBar.Reflectance = 0.14
		emblemFolder.PrimaryPart = plinthBar

		makeSkyBoothPart(
			emblemFolder,
			"RoofEmblemPedestalGlow",
			Vector3.new(7.5, 0.12, 1.54),
			roofAnchorCF * CFrame.new(0, 3.90, 0),
			spec.Accent,
			Enum.Material.Neon
		).Transparency = 0.12

		local iconCF = roofAnchorCF * CFrame.new(0, 6.25, 0)

		if spec.ModalTarget == "Booth_Weapons" then
			-- Giant 11.2-stud Sculptural 3D Plasma Assault Rifle Emblem facing the concourse!
			local receiver = makeSkyBoothPart(
				emblemFolder,
				"RoofRifleReceiver",
				Vector3.new(5.4, 1.35, 0.72),
				iconCF * CFrame.new(-0.35, 0.15, 0),
				brushedSteel,
				Enum.Material.Metal
			)
			receiver.Reflectance = 0.24
			local barrel = makeSkyBoothPart(
				emblemFolder,
				"RoofRifleBarrel",
				Vector3.new(4.2, 0.46, 0.46),
				iconCF * CFrame.new(4.1, 0.36, 0),
				darkSteel,
				Enum.Material.Metal
			)
			barrel.Shape = Enum.PartType.Cylinder
			local muzzle = makeSkyBoothPart(
				emblemFolder,
				"RoofRifleMuzzle",
				Vector3.new(0.85, 0.68, 0.68),
				iconCF * CFrame.new(6.1, 0.36, 0),
				spec.Accent,
				Enum.Material.Neon
			)
			muzzle.Shape = Enum.PartType.Cylinder
			makeSkyBoothPart(
				emblemFolder,
				"RoofRifleStock",
				Vector3.new(2.55, 1.15, 0.62),
				iconCF * CFrame.new(-4.1, -0.15, 0) * CFrame.Angles(0, 0, math.rad(8)),
				matteObsidian,
				Enum.Material.Metal
			)
			makeSkyBoothPart(
				emblemFolder,
				"RoofRifleMag",
				Vector3.new(0.88, 1.85, 0.54),
				iconCF * CFrame.new(0.55, -1.22, 0) * CFrame.Angles(0, 0, math.rad(-18)),
				darkSteel,
				Enum.Material.Metal
			)
			local scope = makeSkyBoothPart(
				emblemFolder,
				"RoofRifleOpticScope",
				Vector3.new(2.15, 0.56, 0.56),
				iconCF * CFrame.new(-0.15, 1.15, 0),
				matteObsidian,
				Enum.Material.Metal
			)
			scope.Shape = Enum.PartType.Cylinder
			makeSkyBoothPart(
				emblemFolder,
				"RoofRiflePlasmaCore",
				Vector3.new(4.4, 0.28, 0.78),
				iconCF * CFrame.new(0.15, 0.28, 0),
				spec.Accent,
				Enum.Material.Neon
			)
		elseif spec.ModalTarget == "Booth_Vests" then
			-- Giant 5.8-stud Sculptural 3D Aegis Shield & Ballistic Armor Crest!
			local outerDisc = makeSkyBoothPart(
				emblemFolder,
				"RoofShieldOuterCrest",
				Vector3.new(0.54, 5.4, 5.4),
				iconCF * CFrame.new(0, 0.45, 0) * CFrame.Angles(0, math.rad(90), 0),
				brushedSteel,
				Enum.Material.Metal
			)
			outerDisc.Shape = Enum.PartType.Cylinder
			outerDisc.Reflectance = 0.26

			local neonHalo = makeSkyBoothPart(
				emblemFolder,
				"RoofShieldEmeraldHalo",
				Vector3.new(0.60, 4.78, 4.78),
				iconCF * CFrame.new(0, 0.45, 0) * CFrame.Angles(0, math.rad(90), 0),
				spec.Accent,
				Enum.Material.Neon
			)
			neonHalo.Shape = Enum.PartType.Cylinder

			local innerCore = makeSkyBoothPart(
				emblemFolder,
				"RoofShieldArmorCore",
				Vector3.new(0.68, 4.05, 4.05),
				iconCF * CFrame.new(0, 0.45, 0) * CFrame.Angles(0, math.rad(90), 0),
				matteObsidian,
				Enum.Material.Metal
			)
			innerCore.Shape = Enum.PartType.Cylinder

			-- Lower shield point chevron & raised emerald ballistic cross/chevron inside crest
			makeSkyBoothPart(
				emblemFolder,
				"RoofShieldBottomPoint",
				Vector3.new(2.75, 2.75, 0.56),
				iconCF * CFrame.new(0, -1.20, 0) * CFrame.Angles(0, 0, math.rad(45)),
				brushedSteel,
				Enum.Material.Metal
			).Reflectance = 0.24
			for _, sideSign in ipairs({ -1, 1 }) do
				makeSkyBoothPart(
					emblemFolder,
					"RoofShieldChevron_" .. (if sideSign < 0 then "L" else "R"),
					Vector3.new(1.75, 0.42, 0.78),
					iconCF * CFrame.new(sideSign * 0.68, 0.52, 0) * CFrame.Angles(0, 0, math.rad(-sideSign * 28)),
					spec.Accent,
					Enum.Material.Neon
				)
			end
		elseif spec.ModalTarget == "Booth_Upgrades" then
			-- Giant 5.4-stud 3D Engineering Gear Wheel + Twin Glowing Amber Lightning Bolts!
			local gearRing = makeSkyBoothPart(
				emblemFolder,
				"RoofTechGearWheel",
				Vector3.new(0.55, 4.35, 4.35),
				iconCF * CFrame.new(0, 0.35, 0) * CFrame.Angles(0, math.rad(90), 0),
				brushedSteel,
				Enum.Material.Metal
			)
			gearRing.Shape = Enum.PartType.Cylinder
			gearRing.Reflectance = 0.24

			local gearCore = makeSkyBoothPart(
				emblemFolder,
				"RoofTechGearCore",
				Vector3.new(0.64, 2.25, 2.25),
				iconCF * CFrame.new(0, 0.35, 0) * CFrame.Angles(0, math.rad(90), 0),
				spec.Accent,
				Enum.Material.Neon
			)
			gearCore.Shape = Enum.PartType.Cylinder

			for toothIdx = 1, 8 do
				local ang = (toothIdx - 1) * (math.pi * 0.25)
				local tx = math.cos(ang) * 2.38
				local ty = 0.35 + math.sin(ang) * 2.38
				makeSkyBoothPart(
					emblemFolder,
					"RoofTechGearTooth_" .. tostring(toothIdx),
					Vector3.new(0.76, 0.76, 0.54),
					iconCF * CFrame.new(tx, ty, 0) * CFrame.Angles(0, 0, ang),
					brushedSteel,
					Enum.Material.Metal
				).Reflectance = 0.22
			end

			-- Twin Sculpted 3D Lightning Bolts flanking the gear wheel!
			for _, sideSign in ipairs({ -1, 1 }) do
				local bTag = if sideSign < 0 then "L" else "R"
				local bx = sideSign * 3.85
				makeSkyBoothPart(
					emblemFolder,
					"RoofLightningUpper_" .. bTag,
					Vector3.new(0.52, 2.35, 0.42),
					iconCF * CFrame.new(bx + sideSign * 0.28, 1.28, 0) * CFrame.Angles(0, 0, math.rad(-sideSign * 24)),
					spec.Accent,
					Enum.Material.Neon
				)
				makeSkyBoothPart(
					emblemFolder,
					"RoofLightningLower_" .. bTag,
					Vector3.new(0.46, 2.45, 0.42),
					iconCF * CFrame.new(bx - sideSign * 0.18, -0.45, 0) * CFrame.Angles(0, 0, math.rad(-sideSign * 24)),
					spec.Accent,
					Enum.Material.Neon
				)
			end
		elseif spec.ModalTarget == "Booth_Vehicles" then
			-- Bold 3D Racing Car Silhouette & Chrome-Spoke Wheel Emblem atop the Dealership Roof!
			makeSkyBoothPart(
				emblemFolder,
				"RoofCarLowerHull",
				Vector3.new(8.6, 1.05, 2.35),
				iconCF * CFrame.new(0, -0.45, 0),
				spec.Accent,
				Enum.Material.Metal
			).Reflectance = 0.26
			makeSkyBoothPart(
				emblemFolder,
				"RoofCarCabinCanopy",
				Vector3.new(4.2, 0.92, 2.05),
				iconCF * CFrame.new(-0.35, 0.48, 0),
				Color3.fromRGB(28, 36, 48),
				Enum.Material.Glass
			).Transparency = 0.22
			makeSkyBoothPart(
				emblemFolder,
				"RoofCarGTWing",
				Vector3.new(0.28, 0.85, 2.45),
				iconCF * CFrame.new(-4.05, 0.48, 0),
				matteObsidian,
				Enum.Material.Metal
			)
			makeSkyBoothPart(
				emblemFolder,
				"RoofCarHeadlightStrip",
				Vector3.new(0.22, 0.26, 2.10),
				iconCF * CFrame.new(4.32, -0.28, 0),
				Color3.fromRGB(255, 244, 214),
				Enum.Material.Neon
			)
			for _, wx in ipairs({ -2.65, 2.65 }) do
				local wTag = if wx < 0 then "Rear" else "Front"
				local tire = makeSkyBoothPart(
					emblemFolder,
					"RoofCarWheelTire_" .. wTag,
					Vector3.new(2.58, 1.85, 1.85),
					iconCF * CFrame.new(wx, -0.82, 0) * CFrame.Angles(0, math.rad(90), 0),
					tireRubberDark,
					Enum.Material.SmoothPlastic
				)
				tire.Shape = Enum.PartType.Cylinder
				local rim = makeSkyBoothPart(
					emblemFolder,
					"RoofCarWheelRim_" .. wTag,
					Vector3.new(2.68, 1.24, 1.24),
					iconCF * CFrame.new(wx, -0.82, 0) * CFrame.Angles(0, math.rad(90), 0),
					COL_FASCIA_WHITE,
					Enum.Material.Metal
				)
				rim.Shape = Enum.PartType.Cylinder
				rim.Reflectance = 0.30
			end
		else
			-- Booth_VIP: Bold 3D 5-Point Royal Gold Crown with Violet & Gold Jewels!
			local crownBase = makeSkyBoothPart(
				emblemFolder,
				"RoofVIPCrownBand",
				Vector3.new(1.15, 5.4, 5.4),
				iconCF * CFrame.new(0, -0.85, 0) * CFrame.Angles(0, 0, math.rad(90)),
				gold24K,
				Enum.Material.Metal
			)
			crownBase.Shape = Enum.PartType.Cylinder
			crownBase.Reflectance = 0.38

			local violetVelvetBand = makeSkyBoothPart(
				emblemFolder,
				"RoofVIPCrownVioletBand",
				Vector3.new(0.36, 5.52, 5.52),
				iconCF * CFrame.new(0, -0.92, 0) * CFrame.Angles(0, 0, math.rad(90)),
				COL_BOOTH_VIP_VIOLET,
				Enum.Material.Neon
			)
			violetVelvetBand.Shape = Enum.PartType.Cylinder

			local numPoints = 6
			for ptIdx = 1, numPoints do
				local ang = (ptIdx - 1) * ((math.pi * 2) / numPoints)
				local px = math.cos(ang) * 2.35
				local pz = math.sin(ang) * 2.35
				local spireCF = iconCF
					* CFrame.new(px, 0.75, pz)
					* CFrame.Angles(0, -ang, 0)
					* CFrame.Angles(0, 0, math.rad(-14))
				local spire = makeSkyBoothPart(
					emblemFolder,
					"RoofVIPCrownSpire_" .. tostring(ptIdx),
					Vector3.new(0.55, 2.35, 0.95),
					spireCF,
					gold24K,
					Enum.Material.Metal
				)
				spire.Reflectance = 0.38

				local jewel = makeSkyBoothPart(
					emblemFolder,
					"RoofVIPCrownJewel_" .. tostring(ptIdx),
					Vector3.new(0.76, 0.76, 0.76),
					spireCF * CFrame.new(0, 1.32, 0),
					if ptIdx % 2 == 0 then COL_BOOTH_VIP_VIOLET else spec.Accent,
					Enum.Material.Neon
				)
				jewel.Shape = Enum.PartType.Ball
			end
		end
	end

	for idx, spec in ipairs(SKY_SHOP_BOOTH_LAYOUT) do
		local groundY = SKY_LOBBY_FLOOR_TOP_Y
		local originPos = Vector3.new(spec.BoothX, groundY, spec.Z)
		-- baseCF.LookVector (-Z in local space) points outward toward the central atrium promenade!
		local baseCF = CFrame.lookAt(originPos, originPos + spec.FaceDir)
		local padPos = Vector3.new(spec.PadX, groundY + 0.025, spec.Z)

		local boothModel = Instance.new("Model")
		boothModel.Name = spec.Id
		boothModel:SetAttribute("ModalTarget", spec.ModalTarget)
		boothModel:SetAttribute("BoothModalTarget", spec.ModalTarget)
		boothModel:SetAttribute("BoothTitle", spec.Header)
		boothModel:SetAttribute("BoothSubtitle", spec.Sub)
		boothModel:SetAttribute("PadCenter", padPos)
		boothModel.Parent = shopFolder

		local isVIP = (spec.ModalTarget == "Booth_VIP")
		local pavW = spec.PavWidth
		local pavD = spec.PavDepth
		local pavH = spec.PavHeight
		local halfW = pavW * 0.5
		local halfD = pavD * 0.5
		local mainShellCol = if isVIP then matteObsidian else darkSteel
		local panelCol = if isVIP then Color3.fromRGB(20, 22, 34) else slateConcrete
		local trimMetalCol = if isVIP then gold24K else COL_ARCH_BRASS

		-- Architectural Pavilion Plinth Deck
		local deck = makeSkyBoothPart(
			boothModel,
			"SkyBoothDeck",
			Vector3.new(pavW, 0.24, pavD),
			baseCF * CFrame.new(0, 0.12, 0),
			mainShellCol,
			Enum.Material.Metal
		)
		deck.Reflectance = if isVIP then 0.16 else 0.08
		boothModel.PrimaryPart = deck

		makeSkyBoothPart(
			boothModel,
			"SkyBoothDeckAccentTrim",
			Vector3.new(pavW + 0.16, 0.09, 0.20),
			baseCF * CFrame.new(0, 0.20, -halfD - 0.04),
			spec.Accent,
			Enum.Material.Neon
		).Transparency = 0.16

		-- Rear Architectural Feature Wall & Recessed Slate Cladding
		local rearWall = makeSkyBoothPart(
			boothModel,
			"SkyBoothRearWall",
			Vector3.new(pavW, pavH, 0.85),
			baseCF * CFrame.new(0, pavH * 0.5 + 0.24, halfD - 0.42),
			mainShellCol,
			Enum.Material.Metal
		)
		rearWall.Reflectance = 0.08

		makeSkyBoothPart(
			boothModel,
			"SkyBoothRearFeaturePanel",
			Vector3.new(pavW - 2.6, pavH - 2.4, 0.22),
			baseCF * CFrame.new(0, pavH * 0.5 + 0.10, halfD - 0.92),
			panelCol,
			Enum.Material.Slate
		)

		-- Flanking Wing Columns & Color-Coded Architectural Light Pillars
		for _, sideSign in ipairs({ -1, 1 }) do
			local tag = if sideSign < 0 then "L" else "R"
			local colX = sideSign * (halfW - 0.68)
			local frontCol = makeSkyBoothPart(
				boothModel,
				"SkyBoothFrontColumn_" .. tag,
				Vector3.new(1.34, pavH, 1.34),
				baseCF * CFrame.new(colX, pavH * 0.5 + 0.24, -halfD + 0.75),
				mainShellCol,
				Enum.Material.Metal
			)
			frontCol.Reflectance = 0.12

			makeSkyBoothPart(
				boothModel,
				"SkyBoothColumnLightStrip_" .. tag,
				Vector3.new(0.16, pavH - 2.2, 0.16),
				baseCF * CFrame.new(colX, pavH * 0.5 + 0.24, -halfD + 0.04),
				spec.Accent,
				Enum.Material.Neon
			).Transparency = 0.14

			local colTrim = makeSkyBoothPart(
				boothModel,
				"SkyBoothColumnBrassBand_" .. tag,
				Vector3.new(1.42, 0.22, 1.42),
				baseCF * CFrame.new(colX, pavH - 1.2, -halfD + 0.75),
				trimMetalCol,
				Enum.Material.Metal
			)
			colTrim.Reflectance = 0.26

			local wingWall = makeSkyBoothPart(
				boothModel,
				"SkyBoothSideWingWall_" .. tag,
				Vector3.new(0.65, pavH - 0.4, pavD * 0.52),
				baseCF * CFrame.new(sideSign * (halfW - 0.34), pavH * 0.5, halfD * 0.38),
				panelCol,
				Enum.Material.Metal
			)
			wingWall.Reflectance = 0.08
		end

		-- Pavilion Cantilevered Canopy Roof + Color-Matched Brow Edge + Warm-Neutral Recessed Downlights
		local canopy = makeSkyBoothPart(
			boothModel,
			"SkyBoothCanopyRoof",
			Vector3.new(pavW + 0.9, 0.88, pavD + 1.1),
			baseCF * CFrame.new(0, pavH + 0.55, -0.2),
			mainShellCol,
			Enum.Material.Metal
		)
		canopy.Reflectance = 0.10

		makeSkyBoothPart(
			boothModel,
			"SkyBoothCanopyAccentEdge",
			Vector3.new(pavW + 0.96, 0.16, 0.18),
			baseCF * CFrame.new(0, pavH + 0.20, -halfD - 0.72),
			spec.Accent,
			Enum.Material.Neon
		).Transparency = 0.12

		for _, lampX in ipairs({ -pavW * 0.28, 0.0, pavW * 0.28 }) do
			local lampDiffuser = makeSkyBoothPart(
				boothModel,
				"SkyBoothDownlight_" .. tostring(math.round(lampX * 10)),
				Vector3.new(3.4, 0.08, 1.2),
				baseCF * CFrame.new(lampX, pavH + 0.08, -0.5),
				Color3.fromRGB(236, 240, 246),
				Enum.Material.SmoothPlastic
			)
			local spot = Instance.new("SpotLight")
			spot.Face = Enum.NormalId.Bottom
			spot.Color = Color3.fromRGB(246, 244, 238)
			spot.Brightness = 1.65
			spot.Range = 24
			spot.Angle = 80
			spot.Shadows = false
			spot.Parent = lampDiffuser
		end

		-- Single Crisp High-Contrast SurfaceGui Fascia Board + Giant 3D Sculptural Roof Emblem Above!
		local signPos = (baseCF * CFrame.new(0, pavH + 1.75, -halfD - 0.54)).Position
		local headerSign = makeSkyBoothPart(
			boothModel,
			"SkyBoothSingleHeaderBoard",
			Vector3.new(math.min(19.5, pavW - 1.4), 3.10, 0.38),
			CFrame.lookAt(signPos, signPos + spec.FaceDir),
			COL_FASCIA_OBSIDIAN,
			Enum.Material.Metal
		)
		attachSingleBuiltInShopSurfaceHeader(headerSign, spec.Header, spec.Sub, spec.Accent)
		buildPavilionRoofEmblem(boothModel, baseCF, pavH, halfD, spec)

		-- Rich Category-Specific 3D Architectural Pavilion Interiors (All 5 Specialist Booths!)
		local spinParts: { SpinningBoothPropPart } = {}
		local spinBaseCF = baseCF * CFrame.new(0, 4.55, -0.65)
		local tiltZ = 0.0

		local function addDisplayPart(part: BasePart, relCF: CFrame)
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.CFrame = spinBaseCF * relCF
			part.Parent = boothModel
			table.insert(spinParts, { Part = part, RelOffset = relCF })
		end

		if spec.ModalTarget == "Booth_Weapons" then
			-- 1) Illuminated 3D Armory Gun-Wall displaying ALL 5 sculpted 3D weapons + tactical ammo cases + spinning showcase weapon!
			local rackBackboard = makeSkyBoothPart(
				boothModel,
				"ArmoryBacklitWeaponBoard",
				Vector3.new(17.4, 7.6, 0.34),
				baseCF * CFrame.new(0, 7.3, halfD - 1.20),
				Color3.fromRGB(16, 22, 32),
				Enum.Material.Slate
			)
			for _, borderY in ipairs({ -3.84, 3.84 }) do
				makeSkyBoothPart(
					boothModel,
					"ArmoryBoardCyanFrame_" .. (if borderY < 0 then "Bot" else "Top"),
					Vector3.new(17.6, 0.12, 0.40),
					rackBackboard.CFrame * CFrame.new(0, borderY, 0),
					spec.Accent,
					Enum.Material.Neon
				).Transparency = 0.14
			end

			-- Top Row (2 Rifles/Shotguns) + Bottom/Hero Row (Minigun, Tesla Railgun, Rocket Pod Launcher) = 5 Distinct 3D Weapons!
			mountWallWeaponDisplay(
				boothModel,
				baseCF * CFrame.new(-4.8, 9.0, halfD - 1.28),
				"AssaultRifle",
				fpsRifleTemplate or pulseTemplate,
				"Rifle",
				spec.Accent
			)
			mountWallWeaponDisplay(
				boothModel,
				baseCF * CFrame.new(4.8, 9.0, halfD - 1.28),
				"PlasmaShotgun",
				fpsShotgunTemplate,
				"Shotgun",
				spec.Accent
			)
			mountWallWeaponDisplay(
				boothModel,
				baseCF * CFrame.new(-5.6, 5.9, halfD - 1.28),
				"RotaryMinigun",
				minigunTemplate or plasmaTemplate,
				"Minigun",
				spec.Accent
			)
			mountWallWeaponDisplay(
				boothModel,
				baseCF * CFrame.new(0.0, 7.45, halfD - 1.28),
				"TeslaRailgun",
				railgunTemplate,
				"Railgun",
				spec.Accent
			)
			mountWallWeaponDisplay(
				boothModel,
				baseCF * CFrame.new(5.6, 5.9, halfD - 1.28),
				"RocketPodLauncher",
				rocketPodTemplate,
				"RocketPod",
				spec.Accent
			)

			-- Armored Glass-and-Steel Display Counter + Flanking Stacked Tactical Ammo Cases
			makeSkyBoothPart(
				boothModel,
				"ArmoryCounterBase",
				Vector3.new(11.6, 2.1, 2.1),
				baseCF * CFrame.new(0, 1.29, 1.8),
				darkSteel,
				Enum.Material.Metal
			)
			local glassCase = makeSkyBoothPart(
				boothModel,
				"ArmoryGlassDisplayCounter",
				Vector3.new(11.6, 0.96, 2.1),
				baseCF * CFrame.new(0, 2.84, 1.8),
				Color3.fromRGB(168, 224, 244),
				Enum.Material.Glass
			)
			glassCase.Transparency = 0.56

			for _, crateSide in ipairs({ -1, 1 }) do
				local cTag = if crateSide < 0 then "L" else "R"
				local crateBaseCF = baseCF * CFrame.new(crateSide * 7.4, 0.24, 1.2) * CFrame.Angles(0, math.rad(-crateSide * 14), 0)
				makeSkyBoothPart(
					boothModel,
					"ArmoryAmmoCrateLower_" .. cTag,
					Vector3.new(2.55, 1.15, 1.65),
					crateBaseCF * CFrame.new(0, 0.58, 0),
					Color3.fromRGB(48, 62, 72),
					Enum.Material.Metal
				).Reflectance = 0.12
				makeSkyBoothPart(
					boothModel,
					"ArmoryAmmoCrateLatch_" .. cTag,
					Vector3.new(2.59, 0.12, 0.36),
					crateBaseCF * CFrame.new(0, 0.95, -0.68),
					spec.Accent,
					Enum.Material.Neon
				)
				makeSkyBoothPart(
					boothModel,
					"ArmoryAmmoCrateUpper_" .. cTag,
					Vector3.new(2.10, 0.92, 1.42),
					crateBaseCF * CFrame.new(0, 1.62, 0.06) * CFrame.Angles(0, math.rad(crateSide * 8), 0),
					darkSteel,
					Enum.Material.Metal
				)
			end

			-- Central Cyan-Lit Pedestal + Spinning Showcase Heavy Weapon
			local ped = makeSkyBoothPart(
				boothModel,
				"ArmoryCenterPedestal",
				Vector3.new(2.6, 3.6, 3.6),
				baseCF * CFrame.new(0, 1.54, -2.35) * CFrame.Angles(0, 0, math.rad(90)),
				darkSteel,
				Enum.Material.Metal
			)
			ped.Shape = Enum.PartType.Cylinder
			local pedNeon = makeSkyBoothPart(
				boothModel,
				"ArmoryCenterPedestalCyan",
				Vector3.new(0.10, 3.74, 3.74),
				baseCF * CFrame.new(0, 2.86, -2.35) * CFrame.Angles(0, 0, math.rad(90)),
				spec.Accent,
				Enum.Material.Neon
			)
			pedNeon.Shape = Enum.PartType.Cylinder

			spinBaseCF = baseCF * CFrame.new(0, 4.35, -2.35)
			tiltZ = math.rad(-8)
			local centerTpl = minigunTemplate or railgunTemplate or fpsRifleTemplate
			if centerTpl then
				local clone = centerTpl:Clone()
				clone.Name = "SkyShowcaseWeapon"
				clone.Size = Vector3.new(0.66, 1.62, 3.95)
				preserveShowcaseMeshAppearance(clone, centerTpl, nil)
				addDisplayPart(clone, CFrame.identity)
			else
				local rec = Instance.new("Part")
				rec.Name = "SkyShowcaseRifleReceiver"
				rec.Size = Vector3.new(0.38, 0.66, 2.95)
				rec.Color = brushedSteel
				rec.Material = Enum.Material.Metal
				rec.Reflectance = 0.22
				addDisplayPart(rec, CFrame.identity)

				local brl = Instance.new("Part")
				brl.Name = "SkyShowcaseRifleBarrel"
				brl.Size = Vector3.new(0.20, 0.22, 1.55)
				brl.Color = darkSteel
				brl.Material = Enum.Material.Metal
				addDisplayPart(brl, CFrame.new(0, 0.10, -1.85))

				local core = Instance.new("Part")
				core.Name = "SkyShowcaseRifleCyanCore"
				core.Size = Vector3.new(0.42, 0.14, 1.65)
				core.Color = spec.Accent
				core.Material = Enum.Material.Neon
				addDisplayPart(core, CFrame.new(0, 0.16, -0.25))
			end

		elseif spec.ModalTarget == "Booth_Vests" then
			-- 2) Dedicated Body Armor & Exo-Shield Pavilion: 3 Armored Mannequin Torso Stands + Shelter_DomeGenerator Shield Pedestal!
			buildArmoredMannequinStand(
				boothModel,
				baseCF * CFrame.new(-5.8, 0.24, 1.35) * CFrame.Angles(0, math.rad(16), 0),
				"LeftKevlar",
				kevlarVestTemplate,
				Color3.fromRGB(56, 78, 72),
				spec.Accent,
				false
			)
			buildArmoredMannequinStand(
				boothModel,
				baseCF * CFrame.new(0.0, 0.64, 2.25),
				"CenterExoHero",
				exoVestTemplate or kevlarVestTemplate,
				Color3.fromRGB(36, 54, 62),
				spec.Accent,
				true
			)
			buildArmoredMannequinStand(
				boothModel,
				baseCF * CFrame.new(5.8, 0.24, 1.35) * CFrame.Angles(0, math.rad(-16), 0),
				"RightReactor",
				exoVestTemplate or kevlarVestTemplate,
				Color3.fromRGB(48, 66, 82),
				Color3.fromRGB(56, 224, 198),
				false
			)

			-- Front Shelter_DomeGenerator Energy Shield Pedestal + Spinning Exo-Shield Armor Core!
			local shieldPedCF = baseCF * CFrame.new(0, 0.24, -2.55)
			local shieldPlinth = makeSkyBoothPart(
				boothModel,
				"ArmorShieldGeneratorPlinth",
				Vector3.new(1.15, 4.1, 4.1),
				shieldPedCF * CFrame.new(0, 0.58, 0) * CFrame.Angles(0, 0, math.rad(90)),
				darkSteel,
				Enum.Material.Metal
			)
			shieldPlinth.Shape = Enum.PartType.Cylinder

			local shieldRing = makeSkyBoothPart(
				boothModel,
				"ArmorShieldGeneratorRing",
				Vector3.new(0.10, 4.28, 4.28),
				shieldPedCF * CFrame.new(0, 1.18, 0) * CFrame.Angles(0, 0, math.rad(90)),
				spec.Accent,
				Enum.Material.Neon
			)
			shieldRing.Shape = Enum.PartType.Cylinder

			if domeGenTemplate then
				local domeGenClone = domeGenTemplate:Clone()
				domeGenClone.Name = "Booth_Shelter_DomeGenerator"
				domeGenClone.Size = Vector3.new(1.85, 2.75, 1.85)
				domeGenClone.CFrame = shieldPedCF * CFrame.new(0, 2.52, 0)
				domeGenClone.Anchored = true
				domeGenClone.CanCollide = false
				domeGenClone.CanQuery = false
				domeGenClone.CanTouch = false
				domeGenClone.CastShadow = false
				preserveShowcaseMeshAppearance(domeGenClone, domeGenTemplate, nil)
				domeGenClone.Parent = boothModel
			else
				local genCol = makeSkyBoothPart(
					boothModel,
					"Booth_Shelter_DomeGenerator",
					Vector3.new(2.55, 1.45, 1.45),
					shieldPedCF * CFrame.new(0, 2.45, 0) * CFrame.Angles(0, 0, math.rad(90)),
					brushedSteel,
					Enum.Material.Metal
				)
				genCol.Shape = Enum.PartType.Cylinder
				for coilIdx = 1, 3 do
					local coil = makeSkyBoothPart(
						boothModel,
						"FallbackDomeCoil_" .. tostring(coilIdx),
						Vector3.new(0.10, 1.78, 1.78),
						shieldPedCF * CFrame.new(0, 1.75 + (coilIdx - 1) * 0.62, 0) * CFrame.Angles(0, 0, math.rad(90)),
						spec.Accent,
						Enum.Material.Neon
					)
					coil.Shape = Enum.PartType.Cylinder
				end
			end

			local domeProjection = makeSkyBoothPart(
				boothModel,
				"ArmorDomeHologramBubble",
				Vector3.new(3.85, 3.35, 3.85),
				shieldPedCF * CFrame.new(0, 2.95, 0),
				spec.Accent,
				Enum.Material.ForceField
			)
			domeProjection.Shape = Enum.PartType.Ball
			domeProjection.Transparency = 0.42

			-- Rotating floating Exo-Shield Vest above the Dome Generator!
			spinBaseCF = shieldPedCF * CFrame.new(0, 5.25, 0)
			if exoVestTemplate or kevlarVestTemplate then
				local chosenVest = (exoVestTemplate or kevlarVestTemplate) :: BasePart
				local spinVest = chosenVest:Clone()
				spinVest.Name = "SkyShowcaseArmorVest"
				spinVest.Size = Vector3.new(2.15, 2.15, 1.28)
				preserveShowcaseMeshAppearance(spinVest, chosenVest, nil)
				addDisplayPart(spinVest, CFrame.identity)
			else
				local spinChest = Instance.new("Part")
				spinChest.Name = "SkyShowcaseArmorVest"
				spinChest.Size = Vector3.new(1.92, 1.96, 0.98)
				spinChest.Color = Color3.fromRGB(40, 62, 58)
				spinChest.Material = Enum.Material.Metal
				spinChest.Reflectance = 0.22
				addDisplayPart(spinChest, CFrame.identity)
			end
			local aegisGyro = Instance.new("Part")
			aegisGyro.Name = "SkyShowcaseArmorGyroRing"
			aegisGyro.Shape = Enum.PartType.Cylinder
			aegisGyro.Size = Vector3.new(0.08, 2.95, 2.95)
			aegisGyro.Color = spec.Accent
			aegisGyro.Material = Enum.Material.Neon
			aegisGyro.Transparency = 0.22
			addDisplayPart(aegisGyro, CFrame.Angles(math.rad(24), 0, math.rad(90)))

		elseif spec.ModalTarget == "Booth_Upgrades" then
			-- 3) Engineering Tech Lab Pavilion: Spinning Alien_EnergyCorePickup inside Twin Diagnostic Mechanical Arms + Power-Conduit Pillars + Tool Chests!
			-- Glowing Vertical Power-Conduit Pillars flanking the rear feature wall
			for _, sideSign in ipairs({ -1, 1 }) do
				local pTag = if sideSign < 0 then "L" else "R"
				local px = sideSign * 7.3
				local pz = 2.6
				makeSkyBoothPart(
					boothModel,
					"TechConduitBase_" .. pTag,
					Vector3.new(2.1, 1.2, 2.1),
					baseCF * CFrame.new(px, 0.84, pz),
					darkSteel,
					Enum.Material.Metal
				)
				local glassTube = makeSkyBoothPart(
					boothModel,
					"TechConduitGlassTube_" .. pTag,
					Vector3.new(8.8, 1.56, 1.56),
					baseCF * CFrame.new(px, 5.84, pz) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(255, 214, 142),
					Enum.Material.Glass
				)
				glassTube.Shape = Enum.PartType.Cylinder
				glassTube.Transparency = 0.52

				local plasmaRod = makeSkyBoothPart(
					boothModel,
					"TechConduitAmberCore_" .. pTag,
					Vector3.new(8.6, 0.68, 0.68),
					baseCF * CFrame.new(px, 5.84, pz) * CFrame.Angles(0, 0, math.rad(90)),
					spec.Accent,
					Enum.Material.Neon
				)
				plasmaRod.Shape = Enum.PartType.Cylinder

				for rIdx = 1, 4 do
					local coolingRing = makeSkyBoothPart(
						boothModel,
						string.format("TechConduitCollar_%s_%d", pTag, rIdx),
						Vector3.new(0.22, 1.84, 1.84),
						baseCF * CFrame.new(px, 2.3 + (rIdx - 1) * 2.25, pz) * CFrame.Angles(0, 0, math.rad(90)),
						brushedSteel,
						Enum.Material.Metal
					)
					coolingRing.Shape = Enum.PartType.Cylinder
					coolingRing.Reflectance = 0.22
				end
			end

			-- Mechanics' Rolling Heavy Tool Chests & Engineering Diagnostic Console
			for _, chestSide in ipairs({ -1, 1 }) do
				local cTag = if chestSide < 0 then "L" else "R"
				local chestCF = baseCF * CFrame.new(chestSide * 5.8, 0.24, -0.65) * CFrame.Angles(0, math.rad(-chestSide * 18), 0)
				makeSkyBoothPart(
					boothModel,
					"TechToolChestCabinet_" .. cTag,
					Vector3.new(3.4, 2.75, 1.85),
					chestCF * CFrame.new(0, 1.38, 0),
					Color3.fromRGB(164, 48, 36),
					Enum.Material.Metal
				).Reflectance = 0.18
				makeSkyBoothPart(
					boothModel,
					"TechToolChestTopMat_" .. cTag,
					Vector3.new(3.48, 0.16, 1.92),
					chestCF * CFrame.new(0, 2.84, 0),
					matteObsidian,
					Enum.Material.SmoothPlastic
				)
				for dIdx = 1, 4 do
					makeSkyBoothPart(
						boothModel,
						string.format("TechToolChestDrawerPull_%s_%d", cTag, dIdx),
						Vector3.new(2.75, 0.10, 0.12),
						chestCF * CFrame.new(0, 0.56 + (dIdx - 1) * 0.58, -0.96),
						brushedSteel,
						Enum.Material.Metal
					).Reflectance = 0.28
				end
			end

			-- Central Reactor Containment Plinth + Twin Articulated Diagnostic Mechanical Arms!
			local reactorCenterCF = baseCF * CFrame.new(0, 0.24, -1.55)
			local reactorPlinth = makeSkyBoothPart(
				boothModel,
				"TechReactorContainmentBase",
				Vector3.new(2.2, 4.4, 4.4),
				reactorCenterCF * CFrame.new(0, 1.10, 0) * CFrame.Angles(0, 0, math.rad(90)),
				darkSteel,
				Enum.Material.Metal
			)
			reactorPlinth.Shape = Enum.PartType.Cylinder
			local reactorRim = makeSkyBoothPart(
				boothModel,
				"TechReactorAmberRim",
				Vector3.new(0.12, 4.58, 4.58),
				reactorCenterCF * CFrame.new(0, 2.22, 0) * CFrame.Angles(0, 0, math.rad(90)),
				spec.Accent,
				Enum.Material.Neon
			)
			reactorRim.Shape = Enum.PartType.Cylinder

			for _, armSign in ipairs({ -1, 1 }) do
				local aTag = if armSign < 0 then "L" else "R"
				local shoulderPos = reactorCenterCF * CFrame.new(armSign * 2.85, 1.85, 0.25)
				makeSkyBoothPart(
					boothModel,
					"TechDiagnosticArmBase_" .. aTag,
					Vector3.new(0.95, 1.45, 0.95),
					shoulderPos,
					brushedSteel,
					Enum.Material.Metal
				).Reflectance = 0.20

				local upperArmCF = shoulderPos
					* CFrame.new(-armSign * 0.35, 1.55, -0.05)
					* CFrame.Angles(0, 0, math.rad(armSign * 18))
				makeSkyBoothPart(
					boothModel,
					"TechDiagnosticUpperBoom_" .. aTag,
					Vector3.new(0.42, 2.75, 0.48),
					upperArmCF,
					spec.Accent,
					Enum.Material.Metal
				).Reflectance = 0.20

				local elbowPos = shoulderPos * CFrame.new(-armSign * 0.72, 2.85, -0.05)
				local elbowJoint = makeSkyBoothPart(
					boothModel,
					"TechDiagnosticElbowServo_" .. aTag,
					Vector3.new(0.68, 0.74, 0.74),
					elbowPos * CFrame.Angles(0, math.rad(90), 0),
					darkSteel,
					Enum.Material.Metal
				)
				elbowJoint.Shape = Enum.PartType.Cylinder

				local forearmCF = elbowPos
					* CFrame.new(armSign * 0.62, 0.58, -0.05)
					* CFrame.Angles(0, 0, math.rad(-armSign * 52))
				makeSkyBoothPart(
					boothModel,
					"TechDiagnosticForearm_" .. aTag,
					Vector3.new(0.34, 1.85, 0.36),
					forearmCF,
					brushedSteel,
					Enum.Material.Metal
				).Reflectance = 0.24

				makeSkyBoothPart(
					boothModel,
					"TechDiagnosticLaserEmitter_" .. aTag,
					Vector3.new(0.24, 0.24, 0.44),
					reactorCenterCF * CFrame.new(armSign * 1.42, 4.95, 0.15),
					spec.Accent,
					Enum.Material.Neon
				)
			end

			-- Spinning Central 3D Alien_EnergyCorePickup Power Reactor + Twin Gyro Rings!
			spinBaseCF = reactorCenterCF * CFrame.new(0, 4.95, 0.15)
			if energyCoreTemplate then
				local coreClone = energyCoreTemplate:Clone()
				coreClone.Name = "SkyShowcaseEnergyCoreReactor"
				coreClone.Size = Vector3.new(1.95, 1.95, 1.10)
				preserveShowcaseMeshAppearance(coreClone, energyCoreTemplate, nil)
				addDisplayPart(coreClone, CFrame.identity)
			else
				local coreBall = Instance.new("Part")
				coreBall.Name = "SkyShowcaseEnergyCoreReactor"
				coreBall.Shape = Enum.PartType.Ball
				coreBall.Size = Vector3.new(1.55, 1.55, 1.55)
				coreBall.Color = spec.Accent
				coreBall.Material = Enum.Material.Neon
				addDisplayPart(coreBall, CFrame.identity)
			end

			for gyroIdx, gyroTilt in ipairs({ 32, -32 }) do
				local gyro = Instance.new("Part")
				gyro.Name = "SkyShowcaseReactorGyro_" .. tostring(gyroIdx)
				gyro.Shape = Enum.PartType.Cylinder
				gyro.Size = Vector3.new(0.09, 2.75 + gyroIdx * 0.35, 2.75 + gyroIdx * 0.35)
				gyro.Color = if gyroIdx == 1 then spec.Accent else COL_FASCIA_WHITE
				gyro.Material = Enum.Material.Neon
				gyro.Transparency = 0.18
				addDisplayPart(gyro, CFrame.Angles(math.rad(gyroTilt), 0, math.rad(90)))
			end

		elseif spec.ModalTarget == "Booth_Vehicles" then
			-- 4) Spacious Auto Dealership Showroom: Angled Spotlighted Turntable + Full-Size 3D CarBody_Supercar + 4 Grounded 3D Wheel_SportAlloy + Alloy Wheel Display Rack!
			local turntableCenterCF = baseCF * CFrame.new(-1.8, 0.24, -0.35)
			local turntableBase = makeSkyBoothPart(
				boothModel,
				"GarageShowroomTurntableBase",
				Vector3.new(0.46, 15.6, 15.6),
				turntableCenterCF * CFrame.new(0, 0.23, 0) * CFrame.Angles(0, 0, math.rad(90)),
				darkSteel,
				Enum.Material.Metal
			)
			turntableBase.Shape = Enum.PartType.Cylinder
			turntableBase.Reflectance = 0.14
			CollectionService:AddTag(turntableBase, "ShowroomTurntable")

			local turntableTop = makeSkyBoothPart(
				boothModel,
				"GarageShowroomTurntableSurface",
				Vector3.new(0.10, 14.8, 14.8),
				turntableCenterCF * CFrame.new(0, 0.49, 0) * CFrame.Angles(0, 0, math.rad(90)),
				brushedSteel,
				Enum.Material.Metal
			)
			turntableTop.Shape = Enum.PartType.Cylinder
			turntableTop.Reflectance = 0.20

			local turntableNeonRim = makeSkyBoothPart(
				boothModel,
				"GarageShowroomTurntableCrimsonRim",
				Vector3.new(0.12, 15.82, 15.82),
				turntableCenterCF * CFrame.new(0, 0.28, 0) * CFrame.Angles(0, 0, math.rad(90)),
				spec.Accent,
				Enum.Material.Neon
			)
			turntableNeonRim.Shape = Enum.PartType.Cylinder
			turntableNeonRim.Transparency = 0.18

			local turntableTopWorldY = groundY + 0.24 + 0.54
			local carFloorCF = CFrame.new(turntableCenterCF.Position.X, turntableTopWorldY, turntableCenterCF.Position.Z)
				* (baseCF - baseCF.Position)
				* CFrame.Angles(0, math.rad(30), 0)

			local chosenBodyTpl = supercarTemplate or monsterTruckTemplate
			if chosenBodyTpl then
				local showroomCar = Instance.new("Model")
				showroomCar.Name = "GarageShowroomVehicle"
				showroomCar:SetAttribute("IsShowcaseDisplay", true)
				showroomCar:SetAttribute("IsShowroom", true)
				CollectionService:AddTag(showroomCar, "ShowroomDisplay")
				CollectionService:AddTag(showroomCar, "ShowcaseDisplayCar")
				showroomCar.Parent = boothModel

				local isMonster = (chosenBodyTpl == monsterTruckTemplate and supercarTemplate == nil)
				local meshSize = if isMonster
					then Vector3.new(9.20, 8.65, 15.00)
					else Vector3.new(8.15, 4.65, 14.90)
				local wheelRadius = if isMonster then 2.35 else 1.48
				local wheelDia = wheelRadius * 2.0
				local tireThick = if isMonster then 1.32 else 1.08

				local bodyMesh = chosenBodyTpl:Clone()
				bodyMesh.Name = "WODSculptedBodyMesh"
				bodyMesh.Size = meshSize
				bodyMesh.CFrame = carFloorCF * CFrame.new(0, meshSize.Y * 0.5, 0)
				bodyMesh.Anchored = true
				bodyMesh.CanCollide = false
				bodyMesh.CanQuery = false
				bodyMesh.CanTouch = false
				bodyMesh.CastShadow = true
				preserveShowcaseMeshAppearance(bodyMesh, chosenBodyTpl, nil)
				bodyMesh.Parent = showroomCar
				showroomCar.PrimaryPart = bodyMesh

				local axleZ = if isMonster then (meshSize.Z * 0.312) else (meshSize.Z * 0.325)
				local wheelX = meshSize.X * 0.5 + 0.04 - tireThick * 0.5
				for _, axle in ipairs({
					{ Tag = "F", Z = -axleZ },
					{ Tag = "R", Z = axleZ },
				}) do
					for _, sx in ipairs({ -1, 1 }) do
						local sideTag = if sx < 0 then "L" else "R"
						local wCF = carFloorCF * CFrame.new(sx * wheelX, wheelRadius, axle.Z)
						if isMonster and offroadWheelTemplate then
							local offWheel = offroadWheelTemplate:Clone()
							offWheel.Name = "Wheel" .. axle.Tag .. sideTag
							offWheel.Size = Vector3.new(wheelDia, wheelDia, tireThick)
							offWheel.CFrame = wCF * CFrame.Angles(0, math.rad(90 * sx), 0)
							offWheel.Anchored = true
							offWheel.CanCollide = false
							offWheel.CanQuery = false
							offWheel.CanTouch = false
							preserveShowcaseMeshAppearance(offWheel, offroadWheelTemplate, nil)
							offWheel.Parent = showroomCar
						else
							local tirePart = makeSkyBoothPart(
								showroomCar,
								"Wheel" .. axle.Tag .. sideTag,
								Vector3.new(tireThick * 0.94, wheelDia, wheelDia),
								wCF,
								tireRubberDark,
								Enum.Material.SmoothPlastic
							)
							tirePart.Shape = Enum.PartType.Cylinder
							if alloyWheelTemplate then
								local rimDia = wheelDia * 0.76
								local alloyRim = alloyWheelTemplate:Clone()
								alloyRim.Name = "AlloyRim_" .. axle.Tag .. sideTag
								alloyRim.Size = Vector3.new(rimDia, rimDia, tireThick * 1.02)
								alloyRim.CFrame = carFloorCF
									* CFrame.new(sx * (wheelX + 0.02), wheelRadius, axle.Z)
									* CFrame.Angles(0, math.rad(90 * sx), 0)
								alloyRim.Anchored = true
								alloyRim.CanCollide = false
								alloyRim.CanQuery = false
								alloyRim.CanTouch = false
								alloyRim.Material = Enum.Material.Metal
								alloyRim.Reflectance = 0.24
								preserveShowcaseMeshAppearance(alloyRim, alloyWheelTemplate, Color3.fromRGB(222, 228, 238))
								alloyRim.Parent = showroomCar
							else
								local fallbackRim = makeSkyBoothPart(
									showroomCar,
									"AlloyRim_" .. axle.Tag .. sideTag,
									Vector3.new(tireThick * 1.02, wheelDia * 0.68, wheelDia * 0.68),
									wCF,
									Color3.fromRGB(214, 222, 234),
									Enum.Material.Metal
								)
								fallbackRim.Shape = Enum.PartType.Cylinder
								fallbackRim.Reflectance = 0.26
							end
						end
					end
				end
			else
				-- Headless / No-Template Fallback: Build full contoured Sports Hypercar via VehicleCatalog (with sculpted fallback if needed)
				local showcaseArchetype = "Sports"
				local rideClearance = 1.65
				pcall(function()
					rideClearance = VehicleCatalog.GetRideClearance(showcaseArchetype, 1.0)
				end)
				local carOriginCF = carFloorCF * CFrame.new(0, rideClearance + 0.04, 0)
				local okCar, builtCar = pcall(function()
					return VehicleCatalog.BuildVehicle(showcaseArchetype, {
						PaintIndex = 1,
						Finish = "Metallic",
						RimIndex = 1,
						UnderglowIndex = 5,
						IsShowcaseDisplay = true,
						CFrame = carOriginCF,
					})
				end)
				if okCar and builtCar and builtCar:IsA("Model") then
					builtCar.Name = "GarageShowroomVehicle"
					builtCar:SetAttribute("IsShowcaseDisplay", true)
					builtCar:SetAttribute("IsShowroom", true)
					CollectionService:RemoveTag(builtCar, "Vehicle")
					CollectionService:AddTag(builtCar, "ShowroomDisplay")
					CollectionService:AddTag(builtCar, "ShowcaseDisplayCar")
					for _, desc in ipairs(builtCar:GetDescendants()) do
						if desc:IsA("BasePart") then
							desc.Anchored = true
							desc.CanCollide = false
							desc.CanQuery = false
							desc.CanTouch = false
							if desc:IsA("VehicleSeat") or desc:IsA("Seat") then
								desc.Disabled = true
							end
						elseif desc:IsA("ProximityPrompt") then
							desc:Destroy()
						end
					end
					builtCar.Parent = boothModel
				else
					local fallbackCar = Instance.new("Model")
					fallbackCar.Name = "GarageShowroomVehicle"
					fallbackCar:SetAttribute("IsShowcaseDisplay", true)
					fallbackCar:SetAttribute("IsShowroom", true)
					CollectionService:AddTag(fallbackCar, "ShowroomDisplay")
					CollectionService:AddTag(fallbackCar, "ShowcaseDisplayCar")
					fallbackCar.Parent = boothModel

					local hull = makeSkyBoothPart(
						fallbackCar,
						"FallbackSupercarBody",
						Vector3.new(7.4, 1.55, 14.2),
						carFloorCF * CFrame.new(0, 1.75, 0),
						spec.Accent,
						Enum.Material.Metal
					)
					hull.Reflectance = 0.24
					fallbackCar.PrimaryPart = hull
					makeSkyBoothPart(
						fallbackCar,
						"FallbackSupercarCanopy",
						Vector3.new(5.8, 1.25, 6.4),
						carFloorCF * CFrame.new(0, 2.95, -0.35),
						Color3.fromRGB(22, 28, 38),
						Enum.Material.Glass
					).Transparency = 0.20
					makeSkyBoothPart(
						fallbackCar,
						"FallbackSupercarWing",
						Vector3.new(7.2, 0.22, 1.35),
						carFloorCF * CFrame.new(0, 3.15, 6.35),
						matteObsidian,
						Enum.Material.Metal
					)
					for _, wz in ipairs({ -4.55, 4.55 }) do
						for _, wx in ipairs({ -3.55, 3.55 }) do
							local wPart = makeSkyBoothPart(
								fallbackCar,
								string.format("FallbackWheel_%d_%d", math.round(wx), math.round(wz)),
								Vector3.new(1.05, 2.85, 2.85),
								carFloorCF * CFrame.new(wx, 1.42, wz),
								tireRubberDark,
								Enum.Material.SmoothPlastic
							)
							wPart.Shape = Enum.PartType.Cylinder
						end
					end
				end
			end

			-- Two-Tier 3D Alloy & Off-Road Wheel Display Rack + Custom Paint Speedform Swatches!
			local rackCF = baseCF * CFrame.new(9.8, 0.24, 1.65) * CFrame.Angles(0, math.rad(-24), 0)
			for _, postX in ipairs({ -2.75, 2.75 }) do
				makeSkyBoothPart(
					boothModel,
					"WheelRackPost_" .. (if postX < 0 then "L" else "R"),
					Vector3.new(0.32, 6.6, 0.32),
					rackCF * CFrame.new(postX, 3.3, 0),
					brushedSteel,
					Enum.Material.Metal
				).Reflectance = 0.18
			end
			for shelfIdx, shelfY in ipairs({ 1.65, 4.45 }) do
				makeSkyBoothPart(
					boothModel,
					"WheelRackBeam_" .. tostring(shelfIdx),
					Vector3.new(5.8, 0.22, 1.35),
					rackCF * CFrame.new(0, shelfY, 0),
					darkSteel,
					Enum.Material.Metal
				)
				for slotIdx, slotX in ipairs({ -1.55, 1.55 }) do
					local wCenterCF = rackCF * CFrame.new(slotX, shelfY + 1.25, 0)
					local rimColors = {
						gold24K,
						COL_BOOTH_WEAPONS,
						spec.Accent,
						COL_FASCIA_WHITE,
					}
					local chosenRimCol = rimColors[(shelfIdx - 1) * 2 + slotIdx] or gold24K
					if shelfIdx == 2 and slotIdx == 2 and offroadWheelTemplate then
						local offRackWheel = offroadWheelTemplate:Clone()
						offRackWheel.Name = string.format("RackDisplayOffroadWheel_%d_%d", shelfIdx, slotIdx)
						offRackWheel.Size = Vector3.new(2.25, 2.25, 0.92)
						offRackWheel.CFrame = wCenterCF
						offRackWheel.Anchored = true
						offRackWheel.CanCollide = false
						offRackWheel.CanQuery = false
						offRackWheel.CanTouch = false
						preserveShowcaseMeshAppearance(offRackWheel, offroadWheelTemplate, nil)
						offRackWheel.Parent = boothModel
					elseif alloyWheelTemplate then
						local rackRim = alloyWheelTemplate:Clone()
						rackRim.Name = string.format("RackDisplayAlloyWheel_%d_%d", shelfIdx, slotIdx)
						rackRim.Size = Vector3.new(2.10, 2.10, 0.86)
						rackRim.CFrame = wCenterCF
						rackRim.Anchored = true
						rackRim.CanCollide = false
						rackRim.CanQuery = false
						rackRim.CanTouch = false
						rackRim.Material = Enum.Material.Metal
						rackRim.Reflectance = 0.28
						preserveShowcaseMeshAppearance(rackRim, alloyWheelTemplate, chosenRimCol)
						rackRim.Parent = boothModel
					else
						local fbWheel = makeSkyBoothPart(
							boothModel,
							string.format("RackFallbackWheel_%d_%d", shelfIdx, slotIdx),
							Vector3.new(0.78, 2.10, 2.10),
							wCenterCF * CFrame.Angles(0, math.rad(90), 0),
							chosenRimCol,
							Enum.Material.Metal
						)
						fbWheel.Shape = Enum.PartType.Cylinder
						fbWheel.Reflectance = 0.26
					end
				end
			end

			-- 5 Glossy Automotive Custom Paint Speedform Swatches on the Rear Dealership Wall
			local swatchColors = {
				Color3.fromRGB(239, 68, 68),
				Color3.fromRGB(59, 130, 246),
				Color3.fromRGB(250, 204, 21),
				Color3.fromRGB(16, 185, 129),
				Color3.fromRGB(168, 85, 247),
			}
			for swIdx, swCol in ipairs(swatchColors) do
				local swX = -8.4 + (swIdx - 1) * 3.1
				local swatch = makeSkyBoothPart(
					boothModel,
					"DealershipPaintSwatch_" .. tostring(swIdx),
					Vector3.new(2.15, 3.35, 0.42),
					baseCF * CFrame.new(swX, 9.2, halfD - 1.22),
					swCol,
					Enum.Material.Metal
				)
				swatch.Reflectance = 0.30
			end

		else
			-- 5) Booth_VIP: Luxury Obsidian, Royal Gold & Violet Pavilion with 3D CarBody_CyberHoverInterceptor / CarBody_AlienMechAPC Exotic Trophy + Velvet-Gold Stanchions!
			local crestCenterCF = baseCF * CFrame.new(0, 9.2, halfD - 1.12)
			local violetHalo = makeSkyBoothPart(
				boothModel,
				"VIPVioletCrestHalo",
				Vector3.new(0.18, 4.45, 4.45),
				crestCenterCF * CFrame.Angles(0, math.rad(90), 0),
				COL_BOOTH_VIP_VIOLET,
				Enum.Material.Neon
			)
			violetHalo.Shape = Enum.PartType.Cylinder

			local crestShield = makeSkyBoothPart(
				boothModel,
				"VIPGoldenCrestMedallion",
				Vector3.new(0.26, 3.85, 3.85),
				crestCenterCF * CFrame.Angles(0, math.rad(90), 0),
				gold24K,
				Enum.Material.Metal
			)
			crestShield.Shape = Enum.PartType.Cylinder
			crestShield.Reflectance = 0.36

			local crestCore = makeSkyBoothPart(
				boothModel,
				"VIPGoldenCrestObsidianCore",
				Vector3.new(0.30, 2.90, 2.90),
				crestCenterCF * CFrame.Angles(0, math.rad(90), 0),
				matteObsidian,
				Enum.Material.Metal
			)
			crestCore.Shape = Enum.PartType.Cylinder

			makeSkyBoothPart(
				boothModel,
				"VIPGoldenCrestDiamond",
				Vector3.new(1.45, 1.45, 0.36),
				crestCenterCF * CFrame.Angles(0, 0, math.rad(45)),
				gold24K,
				Enum.Material.Metal
			).Reflectance = 0.38

			for _, wingSign in ipairs({ -1, 1 }) do
				for tier = 1, 3 do
					local wBar = makeSkyBoothPart(
						boothModel,
						string.format("VIPCrestWing_%d_%d", if wingSign < 0 then 1 else 2, tier),
						Vector3.new(3.1 - tier * 0.48, 0.26, 0.22),
						crestCenterCF * CFrame.new(wingSign * (3.35 + tier * 0.24), 0.65 - tier * 0.44, 0) * CFrame.Angles(0, 0, math.rad(wingSign * 10)),
						gold24K,
						Enum.Material.Metal
					)
					wBar.Reflectance = 0.34
				end
			end

			-- Gold-Trimmed Obsidian Exotic Showcase Pedestal + Royal-Violet Underglow Ring
			local exoticPedCF = baseCF * CFrame.new(-1.35, 0.24, -0.25)
			local pedLower = makeSkyBoothPart(
				boothModel,
				"VIPObsidianPedestal",
				Vector3.new(0.76, 13.8, 13.8),
				exoticPedCF * CFrame.new(0, 0.38, 0) * CFrame.Angles(0, 0, math.rad(90)),
				matteObsidian,
				Enum.Material.Metal
			)
			pedLower.Shape = Enum.PartType.Cylinder
			pedLower.Reflectance = 0.18

			local pedGoldRing = makeSkyBoothPart(
				boothModel,
				"VIPPedestal24KGoldCrown",
				Vector3.new(0.16, 14.05, 14.05),
				exoticPedCF * CFrame.new(0, 0.72, 0) * CFrame.Angles(0, 0, math.rad(90)),
				gold24K,
				Enum.Material.Metal
			)
			pedGoldRing.Shape = Enum.PartType.Cylinder
			pedGoldRing.Reflectance = 0.36

			local pedVioletGlow = makeSkyBoothPart(
				boothModel,
				"VIPPedestalVioletHalo",
				Vector3.new(0.12, 14.24, 14.24),
				exoticPedCF * CFrame.new(0, 0.18, 0) * CFrame.Angles(0, 0, math.rad(90)),
				COL_BOOTH_VIP_VIOLET,
				Enum.Material.Neon
			)
			pedVioletGlow.Shape = Enum.PartType.Cylinder
			pedVioletGlow.Transparency = 0.18

			-- 3D CarBody_CyberHoverInterceptor or CarBody_AlienMechAPC Exotic Trophy Display!
			local exoticDeckWorldY = groundY + 0.24 + 0.80
			local exoticBaseCF = CFrame.new(exoticPedCF.Position.X, exoticDeckWorldY, exoticPedCF.Position.Z)
				* (baseCF - baseCF.Position)
				* CFrame.Angles(0, math.rad(26), 0)

			local exoticModel = Instance.new("Model")
			exoticModel.Name = "VIPExoticShowcaseVehicle"
			exoticModel:SetAttribute("IsShowcaseDisplay", true)
			exoticModel:SetAttribute("IsShowroom", true)
			CollectionService:AddTag(exoticModel, "ShowroomDisplay")
			CollectionService:AddTag(exoticModel, "ShowcaseDisplayCar")
			exoticModel.Parent = boothModel

			local chosenExoticTpl = cyberHoverTemplate or alienMechAPCTemplate
			if chosenExoticTpl then
				local isHover = (chosenExoticTpl == cyberHoverTemplate)
				local exSize = if isHover
					then Vector3.new(7.45, 4.25, 13.30)
					else Vector3.new(7.90, 6.85, 14.60)
				local hoverLift = if isHover then 0.62 else 0.0
				local exBody = chosenExoticTpl:Clone()
				exBody.Name = if isHover then "CarBody_CyberHoverInterceptor" else "CarBody_AlienMechAPC"
				exBody.Size = exSize
				exBody.CFrame = exoticBaseCF * CFrame.new(0, hoverLift + exSize.Y * 0.5, 0)
				exBody.Anchored = true
				exBody.CanCollide = false
				exBody.CanQuery = false
				exBody.CanTouch = false
				exBody.CastShadow = true
				preserveShowcaseMeshAppearance(exBody, chosenExoticTpl, nil)
				exBody.Parent = exoticModel
				exoticModel.PrimaryPart = exBody

				if isHover then
					for _, tz in ipairs({ -4.15, 4.15 }) do
						for _, tx in ipairs({ -3.35, 3.35 }) do
							local podGlow = makeSkyBoothPart(
								exoticModel,
								string.format("HoverThrusterGlow_%d_%d", math.round(tx), math.round(tz)),
								Vector3.new(0.24, 1.85, 1.85),
								exoticBaseCF * CFrame.new(tx, 0.34, tz) * CFrame.Angles(0, 0, math.rad(90)),
								COL_BOOTH_VIP_VIOLET,
								Enum.Material.Neon
							)
							podGlow.Shape = Enum.PartType.Cylinder
							podGlow.Transparency = 0.16
						end
					end
				elseif offroadWheelTemplate then
					local wDia = 3.15
					for _, tz in ipairs({ -4.55, 4.55 }) do
						for _, tx in ipairs({ -3.75, 3.75 }) do
							local sx = if tx < 0 then -1 else 1
							local mechWheel = offroadWheelTemplate:Clone()
							mechWheel.Name = string.format("MechAPCWheel_%d_%d", sx + 2, math.round(tz))
							mechWheel.Size = Vector3.new(wDia, wDia, 1.24)
							mechWheel.CFrame = exoticBaseCF
								* CFrame.new(tx, wDia * 0.5, tz)
								* CFrame.Angles(0, math.rad(90 * sx), 0)
							mechWheel.Anchored = true
							mechWheel.CanCollide = false
							mechWheel.CanQuery = false
							mechWheel.CanTouch = false
							preserveShowcaseMeshAppearance(mechWheel, offroadWheelTemplate, nil)
							mechWheel.Parent = exoticModel
						end
					end
				end
			else
				-- Sleek 3D Golden-Obsidian-Violet Cyber Hover Interceptor Fallback
				local hoverHull = makeSkyBoothPart(
					exoticModel,
					"FallbackCyberHoverHull",
					Vector3.new(6.95, 1.42, 12.8),
					exoticBaseCF * CFrame.new(0, 1.65, 0),
					matteObsidian,
					Enum.Material.Metal
				)
				hoverHull.Reflectance = 0.24
				exoticModel.PrimaryPart = hoverHull

				makeSkyBoothPart(
					exoticModel,
					"FallbackCyberHoverGoldSpine",
					Vector3.new(1.85, 0.34, 12.95),
					exoticBaseCF * CFrame.new(0, 2.38, 0),
					gold24K,
					Enum.Material.Metal
				).Reflectance = 0.38

				makeSkyBoothPart(
					exoticModel,
					"FallbackCyberHoverCanopy",
					Vector3.new(4.5, 1.15, 5.8),
					exoticBaseCF * CFrame.new(0, 2.75, -0.45),
					COL_BOOTH_VIP_VIOLET,
					Enum.Material.Glass
				).Transparency = 0.24

				for _, tz in ipairs({ -4.0, 4.0 }) do
					for _, tx in ipairs({ -3.35, 3.35 }) do
						local thruster = makeSkyBoothPart(
							exoticModel,
							string.format("FallbackHoverPod_%d_%d", math.round(tx), math.round(tz)),
							Vector3.new(0.28, 1.95, 1.95),
							exoticBaseCF * CFrame.new(tx, 0.42, tz) * CFrame.Angles(0, 0, math.rad(90)),
							COL_BOOTH_VIP_VIOLET,
							Enum.Material.Neon
						)
						thruster.Shape = Enum.PartType.Cylinder
					end
				end
			end

			-- Velvet-Violet & 24K-Gold Stanchion Posts framing the VIP Exotic Dais
			local stanchionCoords = {
				Vector3.new(-8.6, 0, -4.6),
				Vector3.new(-8.6, 0, 1.8),
				Vector3.new(6.4, 0, -4.6),
				Vector3.new(6.4, 0, 1.8),
			}
			for stIdx, stPos in ipairs(stanchionCoords) do
				local pCF = baseCF * CFrame.new(stPos.X, 0.24, stPos.Z)
				local baseDisc = makeSkyBoothPart(
					boothModel,
					"VIPStanchionBase_" .. tostring(stIdx),
					Vector3.new(0.16, 1.15, 1.15),
					pCF * CFrame.new(0, 0.08, 0) * CFrame.Angles(0, 0, math.rad(90)),
					gold24K,
					Enum.Material.Metal
				)
				baseDisc.Shape = Enum.PartType.Cylinder
				baseDisc.Reflectance = 0.36

				local pole = makeSkyBoothPart(
					boothModel,
					"VIPStanchionPole_" .. tostring(stIdx),
					Vector3.new(2.85, 0.22, 0.22),
					pCF * CFrame.new(0, 1.52, 0) * CFrame.Angles(0, 0, math.rad(90)),
					gold24K,
					Enum.Material.Metal
				)
				pole.Shape = Enum.PartType.Cylinder
				pole.Reflectance = 0.36

				local finial = makeSkyBoothPart(
					boothModel,
					"VIPStanchionFinial_" .. tostring(stIdx),
					Vector3.new(0.44, 0.44, 0.44),
					pCF * CFrame.new(0, 3.04, 0),
					gold24K,
					Enum.Material.Metal
				)
				finial.Shape = Enum.PartType.Ball
				finial.Reflectance = 0.38
			end
			for ropeIdx, ropeX in ipairs({ -8.6, 6.4 }) do
				local rope = makeSkyBoothPart(
					boothModel,
					"VIPVelvetRope_" .. tostring(ropeIdx),
					Vector3.new(6.35, 0.20, 0.20),
					baseCF * CFrame.new(ropeX, 2.65, -1.4) * CFrame.Angles(0, math.rad(90), 0),
					COL_BOOTH_VIP_VIOLET,
					Enum.Material.Fabric
				)
				rope.Shape = Enum.PartType.Cylinder
			end

			-- Flanking Secondary VIP Exotic Weapon Trophy Pedestal
			local sideTrophyCF = baseCF * CFrame.new(8.6, 0.24, 2.2)
			local sidePed = makeSkyBoothPart(
				boothModel,
				"VIPWeaponTrophyPedestal",
				Vector3.new(2.7, 2.8, 2.8),
				sideTrophyCF * CFrame.new(0, 1.35, 0) * CFrame.Angles(0, 0, math.rad(90)),
				matteObsidian,
				Enum.Material.Metal
			)
			sidePed.Shape = Enum.PartType.Cylinder
			spinBaseCF = sideTrophyCF * CFrame.new(0, 4.15, 0)
			tiltZ = math.rad(-9)
			local apexTpl = singularityTemplate or railgunTemplate or plasmaTemplate
			if apexTpl then
				local rg = apexTpl:Clone()
				rg.Name = "SkyShowcaseVIPApexWeapon"
				rg.Size = Vector3.new(0.54, 1.48, 3.65)
				preserveShowcaseMeshAppearance(rg, apexTpl, gold24K)
				addDisplayPart(rg, CFrame.identity)
			else
				local apexBarrel = Instance.new("Part")
				apexBarrel.Name = "SkyShowcaseVIPApexWeapon"
				apexBarrel.Size = Vector3.new(0.38, 0.58, 3.45)
				apexBarrel.Color = gold24K
				apexBarrel.Material = Enum.Material.Metal
				apexBarrel.Reflectance = 0.36
				addDisplayPart(apexBarrel, CFrame.identity)
			end
		end

		if #spinParts > 0 then
			table.insert(skySpinningBoothItems, {
				Parts = spinParts,
				BaseCF = spinBaseCF,
				PhaseOffset = idx * 1.35,
				TiltZRad = tiltZ,
			})
		end

		-- Color-Coded Walk-In Floor Pad Ring (SHOP_PAD_TRIGGER_RADIUS = 5.35; sets ModalTarget = "Booth_*" on BOTH boothModel & BoothFloorSteelOuterRing!)
		local steelOuterRing = makeSkyBoothPart(
			boothModel,
			"BoothFloorSteelOuterRing",
			Vector3.new(0.06, 9.80, 9.80),
			CFrame.new(padPos) * CFrame.Angles(0, 0, math.rad(90)),
			brushedSteel,
			Enum.Material.Metal
		)
		steelOuterRing.Shape = Enum.PartType.Cylinder
		steelOuterRing.Reflectance = 0.18
		steelOuterRing:SetAttribute("ModalTarget", spec.ModalTarget)
		steelOuterRing:SetAttribute("BoothModalTarget", spec.ModalTarget)

		local neonInnerRim = makeSkyBoothPart(
			boothModel,
			"BoothFloorNeonRing",
			Vector3.new(0.075, 9.04, 9.04),
			CFrame.new(padPos + Vector3.new(0, 0.006, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			spec.Accent,
			Enum.Material.Neon
		)
		neonInnerRim.Shape = Enum.PartType.Cylinder
		neonInnerRim.Transparency = 0.24

		local padInner = makeSkyBoothPart(
			boothModel,
			"BoothFloorPadInner",
			Vector3.new(0.09, 8.20, 8.20),
			CFrame.new(padPos + Vector3.new(0, 0.014, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(18, 24, 34),
			Enum.Material.Slate
		)
		padInner.Shape = Enum.PartType.Cylinder

		local promptHost = makeSkyBoothPart(
			boothModel,
			"BoothPromptAnchor",
			Vector3.new(0.9, 0.9, 0.9),
			CFrame.new(spec.PadX + (if spec.BoothX < 0 then -1.4 else 1.4), groundY + 3.6, spec.Z),
			spec.Accent,
			Enum.Material.SmoothPlastic
		)
		promptHost.Transparency = 1

		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "SkyDefenderBoothPrompt"
		prompt.Enabled = true
		prompt.ActionText = "OPEN " .. spec.Header
		prompt.ObjectText = spec.Header
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
		prompt.MaxActivationDistance = 10.5
		prompt.RequiresLineOfSight = false
		prompt.HoldDuration = 0
		prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
		prompt.Parent = promptHost

		local modalTarget = spec.ModalTarget
		prompt.Triggered:Connect(function(player: Player)
			if player:GetAttribute("InCommandLobby") == true and player:GetAttribute("HangarWalkMode") ~= true then
				return
			end
			if removePlayerFromAllSquadBoothsRef then
				removePlayerFromAllSquadBoothsRef(player)
			end
			playerActiveShopPad[player.UserId] = modalTarget
			Remotes.OpenSpeedShop:FireClient(player, modalTarget)
		end)

		local shopSensor = makeSkyBoothPart(
			boothModel,
			"ShopBoothSensorZone",
			Vector3.new(7.5, 11.2, 11.2),
			CFrame.new(padPos + Vector3.new(0, 3.8, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			spec.Accent,
			Enum.Material.SmoothPlastic
		)
		shopSensor.Shape = Enum.PartType.Cylinder
		shopSensor.Transparency = 1
		shopSensor.CanCollide = false
		shopSensor.CanQuery = false
		shopSensor.CanTouch = true
		shopSensor.Touched:Connect(function(hit: BasePart)
			local hitModel = hit:FindFirstAncestorOfClass("Model")
			if hitModel and Players:GetPlayerFromCharacter(hitModel) then
				if triggerImmediateBoothEvalRef then
					triggerImmediateBoothEvalRef()
				end
			end
		end)

		local padRec: ShopBoothPadRecord = {
			Id = boothModel.Name,
			ModalTarget = modalTarget,
			Header = spec.Header,
			PadCenter = padPos,
			GroundY = groundY,
			NeonRing = neonInnerRim,
			AccentColor = spec.Accent,
		}
		table.insert(skyShopBoothPads, padRec)
		table.insert(activeShopBoothPads, padRec)
	end
end

local function buildSkyCommandLobbySquadChambers(lobbyModel: Model)
	local existingGantry = lobbyModel:FindFirstChild("SquadConcourseMasterGantry")
	if existingGantry then
		existingGantry:Destroy()
	end
	table.clear(activeSquadBooths)

	local SQUAD_BOOTH_SPECS = {
		{ Index = 1, Name = "SquadDeployBooth_1", Title = "SQUAD 1", X = -32.0, Z = SKY_LOBBY_SQUAD_Z, Accent = SQUAD_EMERALD },
		{ Index = 2, Name = "SquadDeployBooth_2", Title = "SQUAD 2", X = 0.0, Z = SKY_LOBBY_SQUAD_Z, Accent = SQUAD_EMERALD },
		{ Index = 3, Name = "SquadDeployBooth_3", Title = "SQUAD 3", X = 32.0, Z = SKY_LOBBY_SQUAD_Z, Accent = SQUAD_EMERALD },
	}

	local frameWidth = 13.5
	local frameDepth = 9.5
	local pillarHeight = 13.5
	local halfX = frameWidth * 0.5 - 0.35
	local halfZ = frameDepth * 0.5 - 0.35
	local brushedTitanium = Color3.fromRGB(98, 110, 126)
	local darkSteel = Color3.fromRGB(26, 31, 40)
	local darkObsidian = Color3.fromRGB(16, 20, 28)
	local groundY = SKY_LOBBY_FLOOR_TOP_Y

	local function makeSquadPart(
		parent: Instance,
		name: string,
		size: Vector3,
		cf: CFrame,
		color: Color3,
		material: Enum.Material
	): Part
		local p = makeAnchoredPart(parent, name, size, cf, color, material)
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		return p
	end

	-- Master Overhead North Deploy Gantry Banner ("PLAY - DEPLOY TO CITY") spanning above SquadDeployBooth_1..3!
	local gantryModel = Instance.new("Model")
	gantryModel.Name = "SquadConcourseMasterGantry"
	gantryModel.Parent = lobbyModel

	local gantryY = groundY + 21.6
	local gantryZ = SKY_LOBBY_SQUAD_Z + halfZ + 0.25
	local masterBoardPos = Vector3.new(0.0, gantryY, gantryZ)
	local masterBoard = makeSquadPart(
		gantryModel,
		"MasterPlayDeployBannerBoard",
		Vector3.new(52.0, 4.4, 0.52),
		CFrame.lookAt(masterBoardPos, masterBoardPos + Vector3.new(0, 0, 1)),
		COL_FASCIA_OBSIDIAN,
		Enum.Material.Metal
	)
	gantryModel.PrimaryPart = masterBoard

	makeSquadPart(
		gantryModel,
		"MasterGantryEmeraldTopBar",
		Vector3.new(52.6, 0.24, 0.62),
		CFrame.new(0.0, gantryY + 2.30, gantryZ),
		SQUAD_EMERALD,
		Enum.Material.Neon
	)
	for _, hangerX in ipairs({ -22.0, 0.0, 22.0 }) do
		makeSquadPart(
			gantryModel,
			"MasterGantryCeilingHanger_" .. tostring(math.round(hangerX)),
			Vector3.new(0.65, SKY_LOBBY_CEILING_Y - (gantryY + 2.2), 0.65),
			CFrame.new(hangerX, ((gantryY + 2.2) + SKY_LOBBY_CEILING_Y) * 0.5, gantryZ),
			darkSteel,
			Enum.Material.Metal
		)
	end
	for _, podX in ipairs({ -32.0, 0.0, 32.0 }) do
		for _, sideSign in ipairs({ -1, 1 }) do
			makeSquadPart(
				gantryModel,
				string.format("MasterPodDownArrow_%d_%s", math.round(podX), if sideSign < 0 then "L" else "R"),
				Vector3.new(1.55, 0.26, 0.28),
				CFrame.new(podX + sideSign * 0.58, groundY + pillarHeight + 4.35, gantryZ)
					* CFrame.Angles(0, 0, math.rad(sideSign * 32)),
				SQUAD_EMERALD,
				Enum.Material.Neon
			)
		end
	end

	local masterGui = Instance.new("SurfaceGui")
	masterGui.Name = "MasterPlayDeployGui"
	masterGui.Face = Enum.NormalId.Front
	masterGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	masterGui.PixelsPerStud = 42
	masterGui.MaxDistance = 260
	masterGui.LightInfluence = 0
	masterGui.AlwaysOnTop = false
	masterGui.Parent = masterBoard

	local masterBg = Instance.new("Frame")
	masterBg.Size = UDim2.fromScale(1, 1)
	masterBg.BackgroundColor3 = COL_FASCIA_OBSIDIAN
	masterBg.BorderSizePixel = 0
	masterBg.Parent = masterGui

	local masterStroke = Instance.new("UIStroke")
	masterStroke.Color = SQUAD_EMERALD
	masterStroke.Thickness = 4
	masterStroke.Parent = masterBg

	local masterHeadline = Instance.new("TextLabel")
	masterHeadline.Name = "MasterPlayHeadline"
	masterHeadline.Size = UDim2.fromScale(0.94, 0.54)
	masterHeadline.Position = UDim2.fromScale(0.03, 0.05)
	masterHeadline.BackgroundTransparency = 1
	masterHeadline.Font = Enum.Font.GothamBlack
	masterHeadline.Text = "PLAY - DEPLOY TO CITY"
	masterHeadline.TextColor3 = Color3.fromRGB(110, 255, 198)
	masterHeadline.TextScaled = true
	masterHeadline.Parent = masterBg

	local masterSubPill = Instance.new("Frame")
	masterSubPill.Size = UDim2.fromScale(0.84, 0.30)
	masterSubPill.Position = UDim2.fromScale(0.08, 0.62)
	masterSubPill.BackgroundColor3 = SQUAD_EMERALD
	masterSubPill.BorderSizePixel = 0
	masterSubPill.Parent = masterBg
	local masterCorner = Instance.new("UICorner")
	masterCorner.CornerRadius = UDim.new(0.32, 0)
	masterCorner.Parent = masterSubPill

	local masterSubLbl = Instance.new("TextLabel")
	masterSubLbl.Size = UDim2.fromScale(0.94, 0.86)
	masterSubLbl.Position = UDim2.fromScale(0.03, 0.07)
	masterSubLbl.BackgroundTransparency = 1
	masterSubLbl.Font = Enum.Font.GothamBlack
	masterSubLbl.Text = "STEP INTO SQUAD POD 1, 2, OR 3 (1-4 PLAYERS)"
	masterSubLbl.TextColor3 = COL_FASCIA_OBSIDIAN
	masterSubLbl.TextScaled = true
	masterSubLbl.Parent = masterSubPill

	for _, spec in ipairs(SQUAD_BOOTH_SPECS) do
		local baseCF = CFrame.new(spec.X, groundY, spec.Z)

		local boothModel = Instance.new("Model")
		boothModel.Name = spec.Name
		boothModel:SetAttribute("SquadBoothIndex", spec.Index)
		boothModel:SetAttribute("SquadTitle", spec.Title)
		boothModel:SetAttribute("BoothCenter", Vector3.new(spec.X, groundY, spec.Z))
		boothModel.Parent = lobbyModel

		local thresholdMat = makeSquadPart(
			boothModel,
			"SquadThresholdBase",
			Vector3.new(frameWidth - 0.1, 0.06, frameDepth - 0.1),
			baseCF * CFrame.new(0, 0.03, 0),
			darkObsidian,
			Enum.Material.Metal
		)
		thresholdMat.Reflectance = 0.08
		boothModel.PrimaryPart = thresholdMat

		local deckInlay = makeSquadPart(
			boothModel,
			"SquadSlateBoardingDeck",
			Vector3.new(frameWidth - 0.9, 0.07, frameDepth - 0.9),
			baseCF * CFrame.new(0, 0.04, 0),
			Color3.fromRGB(24, 30, 40),
			Enum.Material.Slate
		)
		local _ = deckInlay

		local perimeterStrips: { BasePart } = {}
		for _, zSide in ipairs({ -halfZ, halfZ }) do
			local strip = makeSquadPart(
				boothModel,
				if zSide < 0 then "BrassPerimeterNorth" else "BrassPerimeterSouth",
				Vector3.new(frameWidth - 0.4, 0.085, 0.18),
				baseCF * CFrame.new(0, 0.052, zSide),
				COL_ARCH_BRASS,
				Enum.Material.Metal
			)
			strip.Reflectance = 0.22
		end
		for _, xSide in ipairs({ -halfX, halfX }) do
			local strip = makeSquadPart(
				boothModel,
				if xSide < 0 then "BrassPerimeterWest" else "BrassPerimeterEast",
				Vector3.new(0.18, 0.085, frameDepth - 0.5),
				baseCF * CFrame.new(xSide, 0.052, 0),
				COL_ARCH_BRASS,
				Enum.Material.Metal
			)
			strip.Reflectance = 0.22
		end

		local joinRing = makeSquadPart(
			boothModel,
			"SquadGreenJoinRing",
			Vector3.new(0.08, 8.2, 8.2),
			baseCF * CFrame.new(0, 0.048, 0) * CFrame.Angles(0, 0, math.rad(90)),
			spec.Accent,
			Enum.Material.Neon
		)
		joinRing.Shape = Enum.PartType.Cylinder
		joinRing.Transparency = 0.20

		local joinRingInner = makeSquadPart(
			boothModel,
			"SquadGreenJoinRingInner",
			Vector3.new(0.086, 7.65, 7.65),
			baseCF * CFrame.new(0, 0.052, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(22, 28, 38),
			Enum.Material.Slate
		)
		joinRingInner.Shape = Enum.PartType.Cylinder

		-- 3 Glowing Animated/Stepped Approach Floor Chevrons on the +Z Concourse Floor (Z + 8.4 -> Z + 6.9 -> Z + 5.4)
		local approachChevrons: { { BasePart } } = {}
		for stepIdx, zOff in ipairs({ 8.4, 6.9, 5.4 }) do
			local stepParts: { BasePart } = {}
			for _, sideSign in ipairs({ -1, 1 }) do
				local wingTag = if sideSign < 0 then "L" else "R"
				local wingCF = baseCF
					* CFrame.new(sideSign * 1.36, 0.036, zOff)
					* CFrame.Angles(0, math.rad(-sideSign * 26), 0)
				local chevPlate = makeSquadPart(
					boothModel,
					string.format("SquadApproachChevronBase_%d_%s", stepIdx, wingTag),
					Vector3.new(3.16, 0.034, 0.46),
					wingCF,
					darkObsidian,
					Enum.Material.Metal
				)
				chevPlate.Reflectance = 0.08

				local chevGlow = makeSquadPart(
					boothModel,
					string.format("SquadApproachChevron_%d_%s", stepIdx, wingTag),
					Vector3.new(2.96, 0.048, 0.28),
					wingCF * CFrame.new(0, 0.012, 0),
					spec.Accent,
					Enum.Material.Neon
				)
				chevGlow.Transparency = 0.12 + (stepIdx - 1) * 0.07
				table.insert(stepParts, chevGlow)
			end
			table.insert(approachChevrons, stepParts)
		end

		-- 4 Recessed Circular Floor Pads (1..4) inside the spacious 13.5 x 9.5 Drop-Bay Gate
		local circleOffsets = {
			{ Slot = 1, X = -3.1, Z = 2.05 },
			{ Slot = 2, X = 3.1, Z = 2.05 },
			{ Slot = 3, X = -3.1, Z = -2.05 },
			{ Slot = 4, X = 3.1, Z = -2.05 },
		}
		local readyCircles: { SquadReadyCircleVisual } = {}
		for _, cSpec in ipairs(circleOffsets) do
			local ringPart = makeSquadPart(
				boothModel,
				"PlayerReadyCircle_" .. tostring(cSpec.Slot),
				Vector3.new(0.095, 2.74, 2.74),
				baseCF * CFrame.new(cSpec.X, 0.058, cSpec.Z) * CFrame.Angles(0, 0, math.rad(90)),
				SQUAD_OPEN_SLATE,
				Enum.Material.Metal
			)
			ringPart.Shape = Enum.PartType.Cylinder
			ringPart.Transparency = 0.18

			local innerDisc = makeSquadPart(
				boothModel,
				"PlayerReadyInner_" .. tostring(cSpec.Slot),
				Vector3.new(0.105, 2.22, 2.22),
				baseCF * CFrame.new(cSpec.X, 0.064, cSpec.Z) * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(14, 18, 26),
				Enum.Material.Slate
			)
			innerDisc.Shape = Enum.PartType.Cylinder

			local labelTile = makeSquadPart(
				boothModel,
				"PlayerReadyLabelTile_" .. tostring(cSpec.Slot),
				Vector3.new(1.70, 0.02, 1.24),
				baseCF * CFrame.new(cSpec.X, 0.125, cSpec.Z),
				Color3.fromRGB(14, 18, 26),
				Enum.Material.SmoothPlastic
			)
			labelTile.Transparency = 1

			local tileGui = Instance.new("SurfaceGui")
			tileGui.Name = "ReadySlotFloorGui"
			tileGui.Face = Enum.NormalId.Top
			tileGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			tileGui.PixelsPerStud = 48
			tileGui.LightInfluence = 0
			tileGui.MaxDistance = 110
			tileGui.Parent = labelTile

			local badgeLbl = Instance.new("TextLabel")
			badgeLbl.Name = "SlotBadgeLabel"
			badgeLbl.Size = UDim2.fromScale(1, 1)
			badgeLbl.BackgroundTransparency = 1
			badgeLbl.Font = Enum.Font.GothamBlack
			badgeLbl.Text = tostring(cSpec.Slot)
			badgeLbl.TextColor3 = COL_FASCIA_SILVER
			badgeLbl.TextScaled = true
			badgeLbl.Rotation = 180
			badgeLbl.Parent = tileGui

			table.insert(readyCircles, {
				Ring = ringPart,
				BadgeLabel = badgeLbl,
			})
		end

		-- Sleek 13.5 x 9.5 x 13.5 Brushed-Titanium Drop-Bay Boarding Portal Frame with High-Contrast Emerald Vertical Beacons
		local cornerCoords = {
			{ Tag = "FL", X = -halfX, Z = halfZ },
			{ Tag = "FR", X = halfX, Z = halfZ },
			{ Tag = "RL", X = -halfX, Z = -halfZ },
			{ Tag = "RR", X = halfX, Z = -halfZ },
		}
		for _, c in ipairs(cornerCoords) do
			local pillar = makeSquadPart(
				boothModel,
				"SquadPortalPillar_" .. c.Tag,
				Vector3.new(0.76, pillarHeight, 0.76),
				baseCF * CFrame.new(c.X, pillarHeight * 0.5 + 0.04, c.Z),
				brushedTitanium,
				Enum.Material.Metal
			)
			pillar.Reflectance = 0.18

			local pillarBase = makeSquadPart(
				boothModel,
				"SquadPortalPillarBase_" .. c.Tag,
				Vector3.new(1.08, 0.48, 1.08),
				baseCF * CFrame.new(c.X, 0.28, c.Z),
				darkSteel,
				Enum.Material.Metal
			)
			pillarBase.Reflectance = 0.12

			local statusRib = makeSquadPart(
				boothModel,
				"SquadPillarStatus_" .. c.Tag,
				Vector3.new(0.14, pillarHeight - 1.2, 0.14),
				baseCF * CFrame.new(c.X * 0.94, pillarHeight * 0.5 + 0.04, c.Z * 0.94),
				SQUAD_EMERALD,
				Enum.Material.Neon
			)
			statusRib.Transparency = 0.24
			table.insert(perimeterStrips, statusRib)
		end

		for _, zBeam in ipairs({ -halfZ, halfZ }) do
			local headerBeam = makeSquadPart(
				boothModel,
				if zBeam > 0 then "SquadHeaderBeamSouth" else "SquadHeaderBeamNorth",
				Vector3.new(frameWidth, 0.78, 0.78),
				baseCF * CFrame.new(0, pillarHeight + 0.04, zBeam),
				darkSteel,
				Enum.Material.Metal
			)
			headerBeam.Reflectance = 0.16
		end
		for _, xBeam in ipairs({ -halfX, halfX }) do
			local sideBeam = makeSquadPart(
				boothModel,
				if xBeam < 0 then "SquadTopTieWest" else "SquadTopTieEast",
				Vector3.new(0.68, 0.68, frameDepth),
				baseCF * CFrame.new(xBeam, pillarHeight + 0.04, 0),
				brushedTitanium,
				Enum.Material.Metal
			)
			sideBeam.Reflectance = 0.18
		end

		local holoRoof = makeSquadPart(
			boothModel,
			"SquadHoloPortalCanopy",
			Vector3.new(frameWidth - 1.4, 0.10, frameDepth - 1.4),
			baseCF * CFrame.new(0, pillarHeight - 0.10, 0),
			Color3.fromRGB(224, 232, 242),
			Enum.Material.Glass
		)
		holoRoof.Transparency = 0.80

		-- Sleek translucent vertical energy-field boarding curtain across the front +Z boarding portal arch
		local portalEnergyField = makeSquadPart(
			boothModel,
			"SquadPortalEnergyField",
			Vector3.new(frameWidth - 1.56, pillarHeight - 0.72, 0.07),
			baseCF * CFrame.new(0, (pillarHeight - 0.72) * 0.5 + 0.08, halfZ),
			spec.Accent,
			Enum.Material.Neon
		)
		portalEnergyField.Transparency = 0.82
		portalEnergyField.CanCollide = false

		-- Invisible hardware .Touched sensor zone covering the chamber + front step-in threshold
		local squadSensorZone = makeAnchoredPart(
			boothModel,
			"SquadBoothSensorZone",
			Vector3.new(14.4, 8.5, 11.6),
			baseCF * CFrame.new(0, 4.3, 0.62),
			spec.Accent,
			Enum.Material.SmoothPlastic
		)
		squadSensorZone.Transparency = 1
		squadSensorZone.CanCollide = false
		squadSensorZone.CanQuery = false
		squadSensorZone.CanTouch = true
		squadSensorZone.CastShadow = false
		squadSensorZone.Touched:Connect(function(hit: BasePart)
			local hitModel = hit:FindFirstAncestorOfClass("Model")
			if hitModel and Players:GetPlayerFromCharacter(hitModel) then
				if triggerImmediateBoothEvalRef then
					triggerImmediateBoothEvalRef()
				end
			end
		end)

		local portalLight = Instance.new("PointLight")
		portalLight.Name = "SquadPortalGlow"
		portalLight.Color = Color3.fromRGB(224, 250, 238)
		portalLight.Brightness = 1.05
		portalLight.Range = 22
		portalLight.Shadows = false
		portalLight.Parent = holoRoof

		-- High-Contrast Emerald Overhead SurfaceGui Portal Sign ("PLAY - DEPLOY TO CITY" / "SQUAD POD 1..3 (1-4 PLAYERS)")
		local signWorldPos = (baseCF * CFrame.new(0, pillarHeight + 1.85, halfZ + 0.18)).Position
		local signBoard = makeSquadPart(
			boothModel,
			"SquadOverheadSignBoard",
			Vector3.new(13.8, 3.35, 0.38),
			CFrame.lookAt(signWorldPos, signWorldPos + Vector3.new(0, 0, 1)),
			COL_FASCIA_OBSIDIAN,
			Enum.Material.Metal
		)

		local sg = Instance.new("SurfaceGui")
		sg.Name = "SquadSignSurfaceGui_Front"
		sg.Face = Enum.NormalId.Front
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 48
		sg.MaxDistance = 240
		sg.LightInfluence = 0
		sg.AlwaysOnTop = false
		sg.Parent = signBoard

		local card = Instance.new("Frame")
		card.Name = "SquadSignCard"
		card.Size = UDim2.fromScale(1, 1)
		card.BackgroundColor3 = COL_FASCIA_OBSIDIAN
		card.BackgroundTransparency = 0.02
		card.BorderSizePixel = 0
		card.Parent = sg

		local cStroke = Instance.new("UIStroke")
		cStroke.Color = SQUAD_EMERALD
		cStroke.Thickness = 3
		cStroke.Parent = card

		local topSpine = Instance.new("Frame")
		topSpine.Name = "EmeraldTopSpine"
		topSpine.Size = UDim2.new(1, 0, 0, 5)
		topSpine.BackgroundColor3 = SQUAD_EMERALD
		topSpine.BorderSizePixel = 0
		topSpine.Parent = card

		local topTitle = Instance.new("TextLabel")
		topTitle.Name = "SquadTopTitleLabel"
		topTitle.Size = UDim2.fromScale(0.92, 0.46)
		topTitle.Position = UDim2.fromScale(0.04, 0.08)
		topTitle.BackgroundTransparency = 1
		topTitle.Font = Enum.Font.GothamBlack
		topTitle.Text = "PLAY - DEPLOY TO CITY"
		topTitle.TextColor3 = Color3.fromRGB(110, 255, 198)
		topTitle.TextScaled = true
		topTitle.Parent = card

		local statusPill = Instance.new("Frame")
		statusPill.Name = "SquadStatusPill"
		statusPill.Size = UDim2.fromScale(0.90, 0.36)
		statusPill.Position = UDim2.fromScale(0.05, 0.56)
		statusPill.BackgroundColor3 = SQUAD_EMERALD
		statusPill.BorderSizePixel = 0
		statusPill.Parent = card
		local pCorner = Instance.new("UICorner")
		pCorner.CornerRadius = UDim.new(0.28, 0)
		pCorner.Parent = statusPill

		local statusLbl = Instance.new("TextLabel")
		statusLbl.Name = "StatusPillLabel"
		statusLbl.Size = UDim2.fromScale(0.94, 0.86)
		statusLbl.Position = UDim2.fromScale(0.03, 0.07)
		statusLbl.BackgroundTransparency = 1
		statusLbl.Font = Enum.Font.GothamBlack
		statusLbl.Text = string.format("SQUAD POD %d (1-4 PLAYERS)", spec.Index)
		statusLbl.TextColor3 = COL_FASCIA_OBSIDIAN
		statusLbl.TextScaled = true
		statusLbl.Parent = statusPill

		local signVisuals: { SquadSignVisualPair } = {
			{
				TitleLabel = topTitle,
				StatusLabel = statusLbl,
				StatusBg = statusPill,
				BorderStroke = cStroke,
			},
		}

		local promptAnchor = makeSquadPart(
			boothModel,
			"SquadDeployPromptAnchor",
			Vector3.new(0.8, 0.8, 0.8),
			baseCF * CFrame.new(0, 3.3, -0.3),
			spec.Accent,
			Enum.Material.SmoothPlastic
		)
		promptAnchor.Transparency = 1

		local deployPrompt = Instance.new("ProximityPrompt")
		deployPrompt.Name = "SquadDeployBoothPrompt"
		deployPrompt.Enabled = false
		deployPrompt.ObjectText = string.format("SQUAD POD %d (0/4)", spec.Index)
		deployPrompt.ActionText = "DEPLOY TO CITY"
		deployPrompt.KeyboardKeyCode = Enum.KeyCode.E
		deployPrompt.GamepadKeyCode = Enum.KeyCode.ButtonX
		deployPrompt.MaxActivationDistance = 7.0
		deployPrompt.RequiresLineOfSight = false
		deployPrompt.HoldDuration = 0
		deployPrompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
		deployPrompt.Parent = promptAnchor

		local boothIdx = spec.Index
		deployPrompt.Triggered:Connect(function(player: Player)
			local targetBooth = activeSquadBooths[boothIdx]
			if targetBooth and (targetBooth.HostUserId == player.UserId or #targetBooth.Occupants <= 1) then
				if deploySquadBoothRef then
					deploySquadBoothRef(boothIdx)
				end
			end
		end)

		local runtimeBooth: SquadMatchmakingBoothRuntime = {
			BoothIndex = spec.Index,
			ModelName = spec.Name,
			SquadTitle = spec.Title,
			Center = Vector3.new(spec.X, groundY, spec.Z),
			GroundY = groundY,
			BaseAccent = spec.Accent,
			SignVisuals = signVisuals,
			ReadyCircles = readyCircles,
			PerimeterStrips = perimeterStrips,
			ApproachChevrons = approachChevrons,
			PortalEnergyField = portalEnergyField,
			JoinRing = joinRing,
			DeployPrompt = deployPrompt,
			Occupants = {},
			State = "Idle",
			HostUserId = 0,
			MaxPlayers = 0,
			ConfiguringElapsed = 0,
			CountdownRemaining = -1,
			LastCount = 0,
			FullFlashUntil = 0,
		}
		refreshSquadBoothVisuals(runtimeBooth)
		table.insert(activeSquadBooths, runtimeBooth)
	end
end

local function buildCommandLobbyBase(): Model
	local existing = Workspace:FindFirstChild("CommandLobbyBase")
	if existing and existing:IsA("Model") then
		return existing
	end
	if existing then
		existing:Destroy()
	end

	local lobbyModel = Instance.new("Model")
	lobbyModel.Name = "CommandLobbyBase"
	lobbyModel:SetAttribute("LobbyCenter", SKY_LOBBY_CENTER)
	lobbyModel:SetAttribute("FloorTopY", SKY_LOBBY_FLOOR_TOP_Y)
	lobbyModel:SetAttribute("CeilingY", SKY_LOBBY_CEILING_Y)
	lobbyModel.Parent = Workspace

	table.clear(skyHoloThreatSpinParts)
	table.clear(skyFloorGuidePulseParts)

	local slateFloorCol = Color3.fromRGB(46, 52, 62)
	local darkSteelInlayCol = Color3.fromRGB(30, 35, 44)
	local warmBrassCol = COL_ARCH_BRASS
	local roofGunmetalCol = Color3.fromRGB(26, 31, 40)
	local skylightDiffuserCol = Color3.fromRGB(224, 232, 242)
	local wallSlateCol = Color3.fromRGB(38, 44, 54)
	local columnSteelCol = Color3.fromRGB(28, 33, 42)
	local brushedRailCol = Color3.fromRGB(96, 108, 124)

	local lobbyZCenter = SKY_LOBBY_CENTER.Z -- 440.0
	local rotundaZ = SKY_LOBBY_ROTUNDA_Z -- 434.0

	local function makeDecorPart(
		parent: Instance,
		name: string,
		size: Vector3,
		cf: CFrame,
		color: Color3,
		material: Enum.Material
	): Part
		local p = makeAnchoredPart(parent, name, size, cf, color, material)
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		return p
	end

	-- 1) Spacious 188 x 148 Orbital Concourse Floor (X in [-94, +94], Z in [366, 514], GroundY = 320.4)
	local hangarFloor = makeAnchoredPart(
		lobbyModel,
		"HangarDeckFloor",
		Vector3.new(SKY_LOBBY_WIDTH, 2.4, SKY_LOBBY_DEPTH),
		CFrame.new(0, 319.2, lobbyZCenter),
		slateFloorCol,
		Enum.Material.Concrete
	)
	hangarFloor.CanCollide = true
	lobbyModel.PrimaryPart = hangarFloor

	-- Brushed dark-steel structural border inlays & warm architectural brass trim accents
	for _, gx in ipairs({ -72.0, -48.0, -24.0, 0.0, 24.0, 48.0, 72.0 }) do
		local zSeam = makeDecorPart(
			lobbyModel,
			"FloorSteelInlayZ_" .. tostring(math.round(gx)),
			Vector3.new(0.45, 0.02, SKY_LOBBY_DEPTH - 8.0),
			CFrame.new(gx, SKY_LOBBY_FLOOR_TOP_Y + 0.006, lobbyZCenter),
			darkSteelInlayCol,
			Enum.Material.Metal
		)
		zSeam.Reflectance = 0.08
	end
	for _, gz in ipairs({ 384.0, 410.0, 434.0, 460.0, 486.0, 504.0 }) do
		local xSeam = makeDecorPart(
			lobbyModel,
			"FloorSteelInlayX_" .. tostring(math.round(gz)),
			Vector3.new(SKY_LOBBY_WIDTH - 10.0, 0.02, 0.45),
			CFrame.new(0.0, SKY_LOBBY_FLOOR_TOP_Y + 0.006, gz),
			darkSteelInlayCol,
			Enum.Material.Metal
		)
		xSeam.Reflectance = 0.08
	end

	-- Grand Promenade Brass Border Frame around the central concourse
	for _, sx in ipairs({ -38.0, 38.0 }) do
		local brassRun = makeDecorPart(
			lobbyModel,
			"PromenadeBrassTrimZ_" .. tostring(math.round(sx)),
			Vector3.new(0.20, 0.025, 112.0),
			CFrame.new(sx, SKY_LOBBY_FLOOR_TOP_Y + 0.009, 440.0),
			warmBrassCol,
			Enum.Material.Metal
		)
		brassRun.Reflectance = 0.22
	end
	for _, sz in ipairs({ 384.0, 496.0 }) do
		local brassCross = makeDecorPart(
			lobbyModel,
			"PromenadeBrassTrimX_" .. tostring(math.round(sz)),
			Vector3.new(76.2, 0.025, 0.20),
			CFrame.new(0.0, SKY_LOBBY_FLOOR_TOP_Y + 0.009, sz),
			warmBrassCol,
			Enum.Material.Metal
		)
		brassCross.Reflectance = 0.22
	end

	-- Spawn Arrival Medallion at (0, 320.4, 480.0) in dark steel & warm architectural brass
	local spawnOuterBrass = makeDecorPart(
		lobbyModel,
		"SpawnArrivalMedallionRing",
		Vector3.new(0.03, 15.2, 15.2),
		CFrame.new(0, SKY_LOBBY_FLOOR_TOP_Y + 0.010, SKY_LOBBY_SPAWN_Z) * CFrame.Angles(0, 0, math.rad(90)),
		warmBrassCol,
		Enum.Material.Metal
	)
	spawnOuterBrass.Shape = Enum.PartType.Cylinder
	spawnOuterBrass.Reflectance = 0.24

	local spawnInnerSteel = makeDecorPart(
		lobbyModel,
		"SpawnArrivalMedallionInner",
		Vector3.new(0.036, 14.2, 14.2),
		CFrame.new(0, SKY_LOBBY_FLOOR_TOP_Y + 0.013, SKY_LOBBY_SPAWN_Z) * CFrame.Angles(0, 0, math.rad(90)),
		darkSteelInlayCol,
		Enum.Material.Metal
	)
	spawnInnerSteel.Shape = Enum.PartType.Cylinder
	spawnInnerSteel.Reflectance = 0.10

	-- 1B) Color-Matched Concourse Floor Wayfinding Guide Strips (CanCollide=false: Emerald -> PLAY/DEPLOY Squad Pods, Color-Coded Side Lanes -> All 5 Specialist Booths!)
	local floorGuidesFolder = Instance.new("Folder")
	floorGuidesFolder.Name = "ConcourseFloorWayfindingStrips"
	floorGuidesFolder.Parent = lobbyModel

	local function addFloorGuideRun(
		tag: string,
		centerX: number,
		centerZ: number,
		lenX: number,
		lenZ: number,
		glowColor: Color3
	)
		local tray = makeDecorPart(
			floorGuidesFolder,
			"FloorGuideSteelChannel_" .. tag,
			Vector3.new(lenX + 0.36, 0.024, lenZ + 0.36),
			CFrame.new(centerX, SKY_LOBBY_FLOOR_TOP_Y + 0.012, centerZ),
			darkSteelInlayCol,
			Enum.Material.Metal
		)
		tray.Reflectance = 0.10

		local strip = makeDecorPart(
			floorGuidesFolder,
			"FloorGuideGlowStrip_" .. tag,
			Vector3.new(lenX, 0.030, lenZ),
			CFrame.new(centerX, SKY_LOBBY_FLOOR_TOP_Y + 0.017, centerZ),
			glowColor,
			Enum.Material.Neon
		)
		strip.Transparency = 0.22
		table.insert(skyFloorGuidePulseParts, strip)
	end

	local function addFloorMicroChevron(tag: string, posX: number, posZ: number, yawDeg: number, glowColor: Color3)
		local baseCF = CFrame.new(posX, SKY_LOBBY_FLOOR_TOP_Y + 0.022, posZ) * CFrame.Angles(0, math.rad(yawDeg), 0)
		for _, sideSign in ipairs({ -1, 1 }) do
			local wing = makeDecorPart(
				floorGuidesFolder,
				string.format("FloorGuideChevron_%s_%s", tag, if sideSign < 0 then "L" else "R"),
				Vector3.new(0.96, 0.032, 0.20),
				baseCF * CFrame.new(sideSign * 0.42, 0, 0) * CFrame.Angles(0, math.rad(-sideSign * 28), 0),
				glowColor,
				Enum.Material.Neon
			)
			wing.Transparency = 0.16
			table.insert(skyFloorGuidePulseParts, wing)
		end
	end

	-- Flush Emerald Floor Directional Callout Tile right ahead of Spawn Arrival Medallion
	local playFloorTile = makeDecorPart(
		floorGuidesFolder,
		"SpawnPlayWayfindingFloorTile",
		Vector3.new(13.6, 0.028, 2.55),
		CFrame.new(0.0, SKY_LOBBY_FLOOR_TOP_Y + 0.019, 469.2),
		COL_FASCIA_OBSIDIAN,
		Enum.Material.Metal
	)
	local playTileGui = Instance.new("SurfaceGui")
	playTileGui.Name = "PlayFloorTileGui"
	playTileGui.Face = Enum.NormalId.Top
	playTileGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	playTileGui.PixelsPerStud = 36
	playTileGui.MaxDistance = 120
	playTileGui.LightInfluence = 0
	playTileGui.Parent = playFloorTile

	local playTileFrame = Instance.new("Frame")
	playTileFrame.Size = UDim2.fromScale(1, 1)
	playTileFrame.BackgroundColor3 = COL_FASCIA_OBSIDIAN
	playTileFrame.BorderSizePixel = 0
	playTileFrame.Parent = playTileGui
	local playTileStroke = Instance.new("UIStroke")
	playTileStroke.Color = SQUAD_EMERALD
	playTileStroke.Thickness = 3
	playTileStroke.Parent = playTileFrame

	local playTileText = Instance.new("TextLabel")
	playTileText.Size = UDim2.fromScale(0.94, 0.84)
	playTileText.Position = UDim2.fromScale(0.03, 0.08)
	playTileText.BackgroundTransparency = 1
	playTileText.Font = Enum.Font.GothamBlack
	playTileText.Text = "^  PLAY - WALK FORWARD TO SQUAD PODS  ^"
	playTileText.TextColor3 = Color3.fromRGB(110, 255, 198)
	playTileText.TextScaled = true
	playTileText.Rotation = 180
	playTileText.Parent = playTileFrame

	-- Emerald Squad Deploy Main Highway Lanes from Spawn Medallion (Z=472.2) around Central Table (|X|=14.5) straight to Squad Pods 1..3!
	addFloorGuideRun("SquadSpawnHeader", 0.0, 472.2, 29.4, 0.40, SQUAD_EMERALD)
	for _, sideSign in ipairs({ -1, 1 }) do
		local sTag = if sideSign < 0 then "W" else "E"
		local laneX = sideSign * 14.5
		addFloorGuideRun("SquadMainLane_" .. sTag, laneX, 433.85, 0.40, 76.7, SQUAD_EMERALD)
		for cIdx, cz in ipairs({ 463.0, 446.0, 422.0, 405.0 }) do
			addFloorMicroChevron(string.format("SquadLane_%s_%d", sTag, cIdx), laneX, cz, 0, SQUAD_EMERALD)
		end
	end
	addFloorGuideRun("SquadNorthCrossHeader", 0.0, 395.5, 64.4, 0.40, SQUAD_EMERALD)
	for podIdx, podX in ipairs({ -32.0, 0.0, 32.0 }) do
		addFloorGuideRun("SquadPodSpur_" .. tostring(podIdx), podX, 392.4, 0.44, 6.2, SQUAD_EMERALD)
		addFloorMicroChevron("SquadPodSpurChev_" .. tostring(podIdx), podX, 391.6, 0, SQUAD_EMERALD)
	end

	-- West Wing Color-Coded Side Lanes -> Weapons (Cyan Z=406), Body Armor (Emerald Z=442), Tech Upgrades (Amber Z=478)
	local westSpineX = -46.5
	addFloorGuideRun("WestSpawnConnector", -30.5, 478.0, 32.0, 0.36, COL_BOOTH_UPGRADES)
	addFloorGuideRun("WestSegment_UpgradesToVests", westSpineX, 460.0, 0.38, 36.0, COL_BOOTH_VESTS)
	addFloorGuideRun("WestSegment_VestsToWeapons", westSpineX, 424.0, 0.38, 36.0, COL_BOOTH_WEAPONS)
	for _, wSpur in ipairs({
		{ Tag = "Weapons", Z = 406.0, Col = COL_BOOTH_WEAPONS },
		{ Tag = "Vests", Z = 442.0, Col = COL_BOOTH_VESTS },
		{ Tag = "Upgrades", Z = 478.0, Col = COL_BOOTH_UPGRADES },
	}) do
		addFloorGuideRun("WestBoothBranch_" .. wSpur.Tag, -51.4, wSpur.Z, 9.8, 0.40, wSpur.Col)
		addFloorMicroChevron("WestBoothChevA_" .. wSpur.Tag, -50.2, wSpur.Z, 90, wSpur.Col)
		addFloorMicroChevron("WestBoothChevB_" .. wSpur.Tag, -54.4, wSpur.Z, 90, wSpur.Col)
	end

	-- East Wing Color-Coded Side Lanes -> Vehicles (Crimson Z=415), VIP & Exotics (Royal Gold Z=467)
	local eastSpineX = 44.5
	addFloorGuideRun("EastSpawnConnector", 29.5, 476.0, 30.0, 0.36, COL_BOOTH_VIP_GOLD)
	addFloorGuideRun("EastSegment_SpawnToVIP", eastSpineX, 471.5, 0.38, 9.0, COL_BOOTH_VIP_GOLD)
	addFloorGuideRun("EastSegment_VIPToVehicles", eastSpineX, 441.0, 0.38, 52.0, COL_BOOTH_VEHICLES)
	for _, eSpur in ipairs({
		{ Tag = "Vehicles", Z = 415.0, EndX = 53.6, Col = COL_BOOTH_VEHICLES },
		{ Tag = "VIP", Z = 467.0, EndX = 54.1, Col = COL_BOOTH_VIP_GOLD },
	}) do
		local spanLen = eSpur.EndX - eastSpineX
		local midX = (eastSpineX + eSpur.EndX) * 0.5
		addFloorGuideRun("EastBoothBranch_" .. eSpur.Tag, midX, eSpur.Z, spanLen, 0.40, eSpur.Col)
		addFloorMicroChevron("EastBoothChevA_" .. eSpur.Tag, eastSpineX + 3.2, eSpur.Z, -90, eSpur.Col)
		addFloorMicroChevron("EastBoothChevB_" .. eSpur.Tag, eastSpineX + 7.2, eSpur.Z, -90, eSpur.Col)
	end

	-- 2) Double-Height Ceiling (Y = 356.4, 36 studs overhead!) with Sculpted 3D Steel Roof Trusses & 4 Wide Daylight Skylight Bays
	local ceiling = makeAnchoredPart(
		lobbyModel,
		"HangarCeiling",
		Vector3.new(SKY_LOBBY_WIDTH, 2.0, SKY_LOBBY_DEPTH),
		CFrame.new(0, SKY_LOBBY_CEILING_Y + 1.0, lobbyZCenter),
		roofGunmetalCol,
		Enum.Material.Metal
	)
	ceiling.Reflectance = 0.06
	ceiling.CanCollide = true

	-- 5 Sculpted 3D Structural Steel Hangar Arch Ribs & Roof Trusses spanning X in [-92, +92]
	for tIdx, tz in ipairs({ 372.0, 406.0, 440.0, 474.0, 508.0 }) do
		local topChord = makeDecorPart(
			lobbyModel,
			"RoofTrussTopChord_" .. tostring(tIdx),
			Vector3.new(184.0, 0.75, 1.8),
			CFrame.new(0, SKY_LOBBY_CEILING_Y - 0.38, tz),
			roofGunmetalCol,
			Enum.Material.Metal
		)
		topChord.Reflectance = 0.10

		local botChord = makeDecorPart(
			lobbyModel,
			"RoofTrussBottomChord_" .. tostring(tIdx),
			Vector3.new(184.0, 0.65, 1.4),
			CFrame.new(0, SKY_LOBBY_CEILING_Y - 3.10, tz),
			roofGunmetalCol,
			Enum.Material.Metal
		)
		botChord.Reflectance = 0.12

		local crownKeystone = makeDecorPart(
			lobbyModel,
			"HangarArchCrownKeystone_" .. tostring(tIdx),
			Vector3.new(6.8, 1.35, 2.15),
			CFrame.new(0, SKY_LOBBY_CEILING_Y - 3.55, tz),
			darkSteelInlayCol,
			Enum.Material.Metal
		)
		crownKeystone.Reflectance = 0.16
		makeDecorPart(
			lobbyModel,
			"HangarArchCrownBrassPlate_" .. tostring(tIdx),
			Vector3.new(4.4, 0.22, 2.26),
			CFrame.new(0, SKY_LOBBY_CEILING_Y - 4.18, tz),
			warmBrassCol,
			Enum.Material.Metal
		).Reflectance = 0.26

		for _, archSign in ipairs({ -1, 1 }) do
			local aTag = if archSign < 0 then "L" else "R"
			local upperArchRib = makeDecorPart(
				lobbyModel,
				string.format("HangarArchUpperRib_%d_%s", tIdx, aTag),
				Vector3.new(24.0, 1.15, 1.75),
				CFrame.new(archSign * 68.5, SKY_LOBBY_CEILING_Y - 4.65, tz)
					* CFrame.Angles(0, 0, math.rad(-archSign * 11.5)),
				roofGunmetalCol,
				Enum.Material.Metal
			)
			upperArchRib.Reflectance = 0.12

			local lowerKneeHaunch = makeDecorPart(
				lobbyModel,
				string.format("HangarArchKneeHaunch_%d_%s", tIdx, aTag),
				Vector3.new(15.2, 1.35, 1.95),
				CFrame.new(archSign * 85.0, SKY_LOBBY_CEILING_Y - 8.85, tz)
					* CFrame.Angles(0, 0, math.rad(-archSign * 32.0)),
				darkSteelInlayCol,
				Enum.Material.Metal
			)
			lowerKneeHaunch.Reflectance = 0.14

			makeDecorPart(
				lobbyModel,
				string.format("HangarArchBrassGusset_%d_%s", tIdx, aTag),
				Vector3.new(2.4, 0.24, 2.05),
				CFrame.new(archSign * 79.4, SKY_LOBBY_CEILING_Y - 6.45, tz)
					* CFrame.Angles(0, 0, math.rad(-archSign * 21.0)),
				warmBrassCol,
				Enum.Material.Metal
			).Reflectance = 0.24
		end

		for wx = -88, 88, 22 do
			makeDecorPart(
				lobbyModel,
				string.format("RoofTrussPost_%d_%d", tIdx, wx + 100),
				Vector3.new(0.65, 2.2, 1.1),
				CFrame.new(wx, SKY_LOBBY_CEILING_Y - 1.75, tz),
				roofGunmetalCol,
				Enum.Material.Metal
			)
			if wx < 88 then
				local diag = makeDecorPart(
					lobbyModel,
					string.format("RoofTrussDiag_%d_%d", tIdx, wx + 100),
					Vector3.new(22.2, 0.38, 0.85),
					CFrame.new(wx + 11.0, SKY_LOBBY_CEILING_Y - 1.75, tz)
						* CFrame.Angles(0, 0, math.rad(if (wx / 22) % 2 == 0 then 6.2 else -6.2)),
					darkSteelInlayCol,
					Enum.Material.Metal
				)
				diag.Reflectance = 0.10
			end
		end
	end

	-- Longitudinal Roof Purlins dividing the skylight bays cleanly
	for pIdx, px in ipairs({ -66.0, -33.0, 0.0, 33.0, 66.0 }) do
		makeDecorPart(
			lobbyModel,
			"RoofLongitudinalPurlin_" .. tostring(pIdx),
			Vector3.new(1.25, 1.6, SKY_LOBBY_DEPTH - 4.0),
			CFrame.new(px, SKY_LOBBY_CEILING_Y - 0.82, lobbyZCenter),
			roofGunmetalCol,
			Enum.Material.Metal
		)
	end

	-- 4 Wide Recessed Daylight Architectural Skylight Bays + Suspended 3D Ceiling Light Bays + Balanced Warm-Neutral PointLights
	for bayIdx, bayZ in ipairs({ 389.0, 423.0, 457.0, 491.0 }) do
		makeDecorPart(
			lobbyModel,
			"DaylightSkylightDiffuser_" .. tostring(bayIdx),
			Vector3.new(126.0, 0.16, 25.0),
			CFrame.new(0, SKY_LOBBY_CEILING_Y - 0.10, bayZ),
			skylightDiffuserCol,
			Enum.Material.SmoothPlastic
		)
		for louverIdx = -2, 2 do
			makeDecorPart(
				lobbyModel,
				string.format("SkylightBaffle_%d_%d", bayIdx, louverIdx + 3),
				Vector3.new(125.6, 0.55, 0.35),
				CFrame.new(0, SKY_LOBBY_CEILING_Y - 0.42, bayZ + louverIdx * 5.0),
				roofGunmetalCol,
				Enum.Material.Metal
			)
		end

		for lxIdx, lx in ipairs({ -44.0, 0.0, 44.0 }) do
			local fixtureHousing = makeDecorPart(
				lobbyModel,
				string.format("CeilingLightBayHousing_%d_%d", bayIdx, lxIdx),
				Vector3.new(16.5, 0.48, 2.2),
				CFrame.new(lx, SKY_LOBBY_CEILING_Y - 3.35, bayZ),
				darkSteelInlayCol,
				Enum.Material.Metal
			)
			fixtureHousing.Reflectance = 0.14

			local ledStrip = makeDecorPart(
				lobbyModel,
				string.format("CeilingLightBayEmitter_%d_%d", bayIdx, lxIdx),
				Vector3.new(15.6, 0.12, 1.35),
				CFrame.new(lx, SKY_LOBBY_CEILING_Y - 3.62, bayZ),
				Color3.fromRGB(238, 244, 252),
				Enum.Material.Neon
			)
			ledStrip.Transparency = 0.18

			if lx ~= 0.0 then
				local lightHost = makeDecorPart(
					lobbyModel,
					string.format("SkylightLightHost_%d_%d", bayIdx, lxIdx),
					Vector3.new(0.6, 0.2, 0.6),
					CFrame.new(lx, SKY_LOBBY_CEILING_Y - 2.2, bayZ),
					skylightDiffuserCol,
					Enum.Material.SmoothPlastic
				)
				lightHost.Transparency = 1

				local pl = Instance.new("PointLight")
				pl.Name = "AtriumSkylightLight"
				pl.Color = Color3.fromRGB(242, 245, 250)
				pl.Brightness = 1.20
				pl.Range = 58
				pl.Shadows = false
				pl.Parent = lightHost
			end
		end
	end

	-- 3) Expanded Perimeter Walls (Left X = -93.2, Right X = +93.2, South Z = 513.2) + Sculpted Structural Columns
	local wallCenterY = (SKY_LOBBY_FLOOR_TOP_Y + SKY_LOBBY_CEILING_Y) * 0.5 -- 338.4
	local wallHeight = SKY_LOBBY_CEILING_Y - SKY_LOBBY_FLOOR_TOP_Y -- 36.0

	for _, sideSign in ipairs({ -1, 1 }) do
		local sideTag = if sideSign < 0 then "Left" else "Right"
		local wallX = sideSign * 93.2
		local wall = makeAnchoredPart(
			lobbyModel,
			"HangarWall" .. sideTag,
			Vector3.new(1.6, wallHeight, SKY_LOBBY_DEPTH),
			CFrame.new(wallX, wallCenterY, lobbyZCenter),
			wallSlateCol,
			Enum.Material.Slate
		)
		wall.CanCollide = true

		local colX = sideSign * 91.7
		for cIdx, cz in ipairs({ 372.0, 394.0, 424.0, 460.0, 490.0, 508.0 }) do
			local col = makeDecorPart(
				lobbyModel,
				string.format("AtriumSideColumn%s_%d", sideTag, cIdx),
				Vector3.new(1.6, wallHeight, 2.2),
				CFrame.new(colX, wallCenterY, cz),
				columnSteelCol,
				Enum.Material.Metal
			)
			col.Reflectance = 0.10

			local cap = makeDecorPart(
				lobbyModel,
				string.format("AtriumSideColumnBrass%s_%d", sideTag, cIdx),
				Vector3.new(1.72, 0.28, 2.32),
				CFrame.new(colX, SKY_LOBBY_FLOOR_TOP_Y + 15.5, cz),
				warmBrassCol,
				Enum.Material.Metal
			)
			cap.Reflectance = 0.24
		end

		-- Recessed Armored Sky-Observation Perimeter Window Bays in the open wing alcoves (clear of all 5 Specialist Pavilions!)
		local windowZList = if sideSign < 0
			then { 383.0, 499.5 }
			else { 383.0, 441.5, 497.0 }
		for wBayIdx, wBayZ in ipairs(windowZList) do
			local bayX = sideSign * 92.15
			local skyGlass = makeDecorPart(
				lobbyModel,
				string.format("SideArmoredObservationGlass%s_%d", sideTag, wBayIdx),
				Vector3.new(0.32, 18.5, 16.4),
				CFrame.new(bayX, SKY_LOBBY_FLOOR_TOP_Y + 13.5, wBayZ),
				Color3.fromRGB(148, 184, 214),
				Enum.Material.Glass
			)
			skyGlass.Transparency = 0.42
			skyGlass.Reflectance = 0.14

			makeDecorPart(
				lobbyModel,
				string.format("SideObservationArmoredSill%s_%d", sideTag, wBayIdx),
				Vector3.new(1.15, 0.72, 17.6),
				CFrame.new(sideSign * 91.85, SKY_LOBBY_FLOOR_TOP_Y + 3.95, wBayZ),
				roofGunmetalCol,
				Enum.Material.Metal
			).Reflectance = 0.12

			makeDecorPart(
				lobbyModel,
				string.format("SideObservationArmoredHeader%s_%d", sideTag, wBayIdx),
				Vector3.new(1.15, 0.85, 17.6),
				CFrame.new(sideSign * 91.85, SKY_LOBBY_FLOOR_TOP_Y + 23.05, wBayZ),
				roofGunmetalCol,
				Enum.Material.Metal
			).Reflectance = 0.12

			for mSub = -1, 1 do
				makeDecorPart(
					lobbyModel,
					string.format("SideObservationMullion%s_%d_%d", sideTag, wBayIdx, mSub + 2),
					Vector3.new(0.88, 19.2, 0.52),
					CFrame.new(sideSign * 91.92, SKY_LOBBY_FLOOR_TOP_Y + 13.5, wBayZ + mSub * 5.4),
					darkSteelInlayCol,
					Enum.Material.Metal
				).Reflectance = 0.14
			end
		end
	end

	local southWall = makeAnchoredPart(
		lobbyModel,
		"HangarWallSouthBack",
		Vector3.new(SKY_LOBBY_WIDTH, wallHeight, 1.6),
		CFrame.new(0, wallCenterY, 513.2),
		wallSlateCol,
		Enum.Material.Slate
	)
	southWall.CanCollide = true

	for cIdx, cx in ipairs({ -82.0, -55.0, -27.5, 0.0, 27.5, 55.0, 82.0 }) do
		local sCol = makeDecorPart(
			lobbyModel,
			"AtriumSouthColumn_" .. tostring(cIdx),
			Vector3.new(2.2, wallHeight, 1.6),
			CFrame.new(cx, wallCenterY, 511.7),
			columnSteelCol,
			Enum.Material.Metal
		)
		sCol.Reflectance = 0.10
	end

	-- Raised Tactical Command Wall Screens along the South Wall
	local SOUTH_WALL_SCREENS = {
		{ X = -42.0, Title = "5 SPECIALIST PAVILIONS", Sub = "WEAPONS  |  BODY ARMOR  |  TECH UPGRADES", Accent = COL_BOOTH_WEAPONS },
		{ X = 0.0, Title = "ORBITAL DEFENSE CONCOURSE", Sub = "GEAR UP AT SIDE BOOTHS  |  WALK NORTH TO PLAY & DEPLOY!", Accent = SQUAD_EMERALD },
		{ X = 42.0, Title = "SHOWROOM & VIP LOUNGE", Sub = "VEHICLES & CUSTOM PAINT  |  VIP & ROBUX EXOTICS", Accent = COL_BOOTH_VIP_GOLD },
	}
	for sIdx, sSpec in ipairs(SOUTH_WALL_SCREENS) do
		local screenPos = Vector3.new(sSpec.X, SKY_LOBBY_FLOOR_TOP_Y + 19.5, 511.9)
		local screenPart = makeDecorPart(
			lobbyModel,
			"SouthTacticalWallScreen_" .. tostring(sIdx),
			Vector3.new(21.5, 6.4, 0.36),
			CFrame.lookAt(screenPos, screenPos + Vector3.new(0, 0, -1)),
			COL_FASCIA_OBSIDIAN,
			Enum.Material.Metal
		)
		attachSingleBuiltInShopSurfaceHeader(screenPart, sSpec.Title, sSpec.Sub, sSpec.Accent)
	end

	-- 4) North Panoramic Observation Curtain Wall (Z = 366.8): 184 wide x 34 tall clear architectural glass (Transparency = 0.78)
	local northGlass = makeAnchoredPart(
		lobbyModel,
		"NorthPanoramicObservationGlass",
		Vector3.new(184.0, 34.0, 0.8),
		CFrame.new(0, SKY_LOBBY_FLOOR_TOP_Y + 17.8, 366.8),
		Color3.fromRGB(165, 195, 220),
		Enum.Material.Glass
	)
	northGlass.Transparency = 0.78
	northGlass.Reflectance = 0.06
	northGlass.CanCollide = true
	northGlass.CastShadow = false

	makeDecorPart(
		lobbyModel,
		"NorthWindowBottomSill",
		Vector3.new(186.0, 0.85, 1.8),
		CFrame.new(0, SKY_LOBBY_FLOOR_TOP_Y + 0.42, 366.8),
		roofGunmetalCol,
		Enum.Material.Metal
	)
	makeDecorPart(
		lobbyModel,
		"NorthWindowTopHeader",
		Vector3.new(186.0, 1.6, 1.8),
		CFrame.new(0, SKY_LOBBY_CEILING_Y - 0.8, 366.8),
		roofGunmetalCol,
		Enum.Material.Metal
	)
	makeDecorPart(
		lobbyModel,
		"NorthWindowUpperTransom",
		Vector3.new(184.0, 0.55, 1.3),
		CFrame.new(0, SKY_LOBBY_FLOOR_TOP_Y + 26.0, 366.8),
		roofGunmetalCol,
		Enum.Material.Metal
	)

	for mIdx, mx in ipairs({ -92.0, -82.0, -64.0, -44.0, -22.0, 0.0, 22.0, 44.0, 64.0, 82.0, 92.0 }) do
		local web = makeDecorPart(
			lobbyModel,
			"NorthWindowIBeamWeb_" .. tostring(mIdx),
			Vector3.new(0.42, 35.2, 1.65),
			CFrame.new(mx, wallCenterY, 366.8),
			roofGunmetalCol,
			Enum.Material.Metal
		)
		web.Reflectance = 0.10
		for _, fz in ipairs({ -0.78, 0.78 }) do
			local flange = makeDecorPart(
				lobbyModel,
				string.format("NorthWindowIBeamFlange_%d_%s", mIdx, if fz < 0 then "N" else "S"),
				Vector3.new(1.05, 35.2, 0.22),
				CFrame.new(mx, wallCenterY, 366.8 + fz),
				darkSteelInlayCol,
				Enum.Material.Metal
			)
			flange.Reflectance = 0.14
		end

		makeDecorPart(
			lobbyModel,
			"NorthWindowArmoredButtress_" .. tostring(mIdx),
			Vector3.new(1.38, 5.4, 1.42),
			CFrame.new(mx, SKY_LOBBY_FLOOR_TOP_Y + 2.45, 367.55) * CFrame.Angles(math.rad(-12), 0, 0),
			columnSteelCol,
			Enum.Material.Metal
		).Reflectance = 0.14

		makeDecorPart(
			lobbyModel,
			"NorthWindowUpperGusset_" .. tostring(mIdx),
			Vector3.new(1.24, 4.2, 1.32),
			CFrame.new(mx, SKY_LOBBY_CEILING_Y - 2.65, 367.45) * CFrame.Angles(math.rad(14), 0, 0),
			columnSteelCol,
			Enum.Material.Metal
		).Reflectance = 0.14

		makeDecorPart(
			lobbyModel,
			"NorthWindowBrassTieCollar_" .. tostring(mIdx),
			Vector3.new(1.22, 0.22, 1.88),
			CFrame.new(mx, SKY_LOBBY_FLOOR_TOP_Y + 11.8, 366.92),
			warmBrassCol,
			Enum.Material.Metal
		).Reflectance = 0.24
	end

	-- Low Brushed-Steel Observation Guardrail along the North Curtain Wall
	makeDecorPart(
		lobbyModel,
		"NorthObservationGuardrailTop",
		Vector3.new(180.0, 0.22, 0.28),
		CFrame.new(0, SKY_LOBBY_FLOOR_TOP_Y + 3.25, 368.6),
		brushedRailCol,
		Enum.Material.Metal
	).Reflectance = 0.22
	makeDecorPart(
		lobbyModel,
		"NorthObservationGuardrailMid",
		Vector3.new(180.0, 0.12, 0.16),
		CFrame.new(0, SKY_LOBBY_FLOOR_TOP_Y + 1.85, 368.6),
		warmBrassCol,
		Enum.Material.Metal
	).Reflectance = 0.22
	for pIdx = -8, 8 do
		makeDecorPart(
			lobbyModel,
			"NorthGuardrailPost_" .. tostring(pIdx + 9),
			Vector3.new(0.22, 3.25, 0.22),
			CFrame.new(pIdx * 11.0, SKY_LOBBY_FLOOR_TOP_Y + 1.62, 368.6),
			darkSteelInlayCol,
			Enum.Material.Metal
		)
	end

	-- 5) Central Low-Profile 3D Holographic Leo's City Tactical Projection Table at (0, 320.4, 434.0)
	local rotundaModel = Instance.new("Model")
	rotundaModel.Name = "CentralTacticalRotunda"
	rotundaModel.Parent = lobbyModel

	local rotundaCenter = Vector3.new(0.0, SKY_LOBBY_FLOOR_TOP_Y, rotundaZ)

	local promenadeBrassRing = makeDecorPart(
		rotundaModel,
		"RotundaPromenadeBrassRing",
		Vector3.new(0.025, 36.0, 36.0),
		CFrame.new(rotundaCenter + Vector3.new(0, 0.008, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		warmBrassCol,
		Enum.Material.Metal
	)
	promenadeBrassRing.Shape = Enum.PartType.Cylinder
	promenadeBrassRing.Reflectance = 0.20

	local promenadeSlateDisc = makeDecorPart(
		rotundaModel,
		"RotundaPromenadeSlateDisc",
		Vector3.new(0.03, 35.4, 35.4),
		CFrame.new(rotundaCenter + Vector3.new(0, 0.010, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		slateFloorCol,
		Enum.Material.Concrete
	)
	promenadeSlateDisc.Shape = Enum.PartType.Cylinder

	local tableBaseStep = makeAnchoredPart(
		rotundaModel,
		"RotundaCommandTablePlinth",
		Vector3.new(0.45, 14.6, 14.6),
		CFrame.new(rotundaCenter + Vector3.new(0, 0.225, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		roofGunmetalCol,
		Enum.Material.Metal
	)
	tableBaseStep.Shape = Enum.PartType.Cylinder
	tableBaseStep.CanCollide = true

	local commandTable = makeAnchoredPart(
		rotundaModel,
		"RotundaCommandTable",
		Vector3.new(2.42, 13.4, 13.4),
		CFrame.new(rotundaCenter + Vector3.new(0, 1.21, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		darkSteelInlayCol,
		Enum.Material.Metal
	)
	commandTable.Shape = Enum.PartType.Cylinder
	commandTable.Reflectance = 0.14
	commandTable.CanCollide = true
	rotundaModel.PrimaryPart = commandTable

	local tableBrassBezel = makeDecorPart(
		rotundaModel,
		"RotundaTableBrassBezel",
		Vector3.new(0.22, 13.76, 13.76),
		CFrame.new(rotundaCenter + Vector3.new(0, 2.34, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		warmBrassCol,
		Enum.Material.Metal
	)
	tableBrassBezel.Shape = Enum.PartType.Cylinder
	tableBrassBezel.Reflectance = 0.26

	local tableMapPlate = makeDecorPart(
		rotundaModel,
		"RotundaTableMapSurface",
		Vector3.new(0.10, 12.4, 12.4),
		CFrame.new(rotundaCenter + Vector3.new(0, 2.45, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(12, 18, 28),
		Enum.Material.Slate
	)
	tableMapPlate.Shape = Enum.PartType.Cylinder

	local holoCyan = Color3.fromRGB(78, 214, 255)
	local holoThreatAmber = Color3.fromRGB(255, 138, 42)
	local holoThreatCrimson = Color3.fromRGB(255, 72, 88)
	for emIdx = 1, 8 do
		local ang = (emIdx - 1) * (math.pi * 0.25)
		local ex = math.cos(ang) * 6.35
		local ez = rotundaZ + math.sin(ang) * 6.35
		local emitterCF = CFrame.lookAt(
			Vector3.new(ex, SKY_LOBBY_FLOOR_TOP_Y + 2.50, ez),
			Vector3.new(0, SKY_LOBBY_FLOOR_TOP_Y + 3.15, rotundaZ)
		)
		makeDecorPart(
			rotundaModel,
			"HoloEmitterHousing_" .. tostring(emIdx),
			Vector3.new(0.68, 0.26, 0.86),
			emitterCF,
			roofGunmetalCol,
			Enum.Material.Metal
		).Reflectance = 0.18
		makeDecorPart(
			rotundaModel,
			"HoloEmitterLens_" .. tostring(emIdx),
			Vector3.new(0.38, 0.12, 0.18),
			emitterCF * CFrame.new(0, 0.08, -0.36),
			holoCyan,
			Enum.Material.Neon
		).Transparency = 0.16
	end

	local mapTopY = SKY_LOBBY_FLOOR_TOP_Y + 2.50
	local iceWhiteGlass = Color3.fromRGB(162, 224, 255)
	local warmAmberGlass = Color3.fromRGB(245, 184, 72)

	local holoGridDisc = makeDecorPart(
		rotundaModel,
		"HoloCityBaseProjectionDisc",
		Vector3.new(0.04, 11.4, 11.4),
		CFrame.new(0, mapTopY + 0.02, rotundaZ) * CFrame.Angles(0, 0, math.rad(90)),
		holoCyan,
		Enum.Material.ForceField
	)
	holoGridDisc.Shape = Enum.PartType.Cylinder
	holoGridDisc.Transparency = 0.52

	makeDecorPart(rotundaModel, "MiniGrandAvenueNS", Vector3.new(0.55, 0.03, 10.8), CFrame.new(0, mapTopY + 0.025, rotundaZ), holoCyan, Enum.Material.Neon).Transparency = 0.45
	makeDecorPart(rotundaModel, "MiniGrandAvenueEW", Vector3.new(10.8, 0.03, 0.55), CFrame.new(0, mapTopY + 0.025, rotundaZ), holoCyan, Enum.Material.Neon).Transparency = 0.45
	for _, gridOff in ipairs({ -2.6, 2.6 }) do
		makeDecorPart(rotundaModel, "MiniSubAveNS_" .. tostring(math.round(gridOff * 10)), Vector3.new(0.18, 0.025, 9.8), CFrame.new(gridOff, mapTopY + 0.022, rotundaZ), holoCyan, Enum.Material.Neon).Transparency = 0.58
		makeDecorPart(rotundaModel, "MiniSubAveEW_" .. tostring(math.round(gridOff * 10)), Vector3.new(9.8, 0.025, 0.18), CFrame.new(0, mapTopY + 0.022, rotundaZ + gridOff), holoCyan, Enum.Material.Neon).Transparency = 0.58
	end

	local miniShelterRing = makeDecorPart(
		rotundaModel,
		"MiniHQSafeShelterRing",
		Vector3.new(0.05, 2.1, 2.1),
		CFrame.new(0, mapTopY + 0.035, rotundaZ + 0.5) * CFrame.Angles(0, 0, math.rad(90)),
		SQUAD_EMERALD,
		Enum.Material.Neon
	)
	miniShelterRing.Shape = Enum.PartType.Cylinder
	miniShelterRing.Transparency = 0.28

	for sIdx, sCoord in ipairs({
		Vector3.new(0.0, 0.0, 0.5),
		Vector3.new(-2.8, 0.0, 1.2),
		Vector3.new(2.8, 0.0, -1.5),
		Vector3.new(-1.9, 0.0, -2.7),
		Vector3.new(0.0, 0.0, -1.2),
	}) do
		local miniDome = makeDecorPart(
			rotundaModel,
			"MiniSafeShelterDome_" .. tostring(sIdx),
			Vector3.new(0.76, 0.56, 0.76),
			CFrame.new(sCoord.X, mapTopY + 0.18, rotundaZ + sCoord.Z),
			SQUAD_EMERALD,
			Enum.Material.ForceField
		)
		miniDome.Shape = Enum.PartType.Ball
		miniDome.Transparency = 0.34
	end

	local MINI_SKYLINE_TOWERS = {
		{ X = -1.6, Z = -1.6, W = 0.84, D = 0.84, H = 2.55, Col = warmAmberGlass },
		{ X = 1.7, Z = -1.5, W = 0.92, D = 0.80, H = 2.25, Col = iceWhiteGlass },
		{ X = -2.0, Z = 1.5, W = 0.78, D = 0.92, H = 1.85, Col = iceWhiteGlass },
		{ X = 1.9, Z = 1.6, W = 0.96, D = 0.82, H = 2.05, Col = warmAmberGlass },
		{ X = 0.0, Z = -2.6, W = 0.98, D = 0.98, H = 2.95, Col = warmAmberGlass },
		{ X = -3.4, Z = -0.4, W = 0.74, D = 0.74, H = 1.55, Col = iceWhiteGlass },
		{ X = 3.4, Z = -0.4, W = 0.76, D = 0.76, H = 1.70, Col = iceWhiteGlass },
		{ X = -3.0, Z = -2.9, W = 0.70, D = 0.70, H = 1.35, Col = iceWhiteGlass },
		{ X = 2.9, Z = -3.0, W = 0.74, D = 0.70, H = 1.80, Col = iceWhiteGlass },
		{ X = -2.9, Z = 3.0, W = 0.76, D = 0.72, H = 1.30, Col = iceWhiteGlass },
		{ X = 2.8, Z = 3.1, W = 0.72, D = 0.74, H = 1.45, Col = iceWhiteGlass },
		{ X = 0.0, Z = 3.4, W = 1.10, D = 0.76, H = 1.20, Col = warmAmberGlass },
	}
	for tIdx, tw in ipairs(MINI_SKYLINE_TOWERS) do
		local tower = makeDecorPart(
			rotundaModel,
			"MiniSkylineTower_" .. tostring(tIdx),
			Vector3.new(tw.W, tw.H, tw.D),
			CFrame.new(tw.X, mapTopY + tw.H * 0.5, rotundaZ + tw.Z),
			tw.Col,
			Enum.Material.ForceField
		)
		tower.Transparency = 0.28
	end

	skyHoloThreatBaseCF = CFrame.new(0, mapTopY + 3.05, rotundaZ)
	local function addHoloThreatSpinPart(
		name: string,
		size: Vector3,
		relCF: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?,
		transparency: number
	)
		local p = makeDecorPart(rotundaModel, name, size, skyHoloThreatBaseCF * relCF, color, material)
		if shape then
			p.Shape = shape
		end
		p.Transparency = transparency
		table.insert(skyHoloThreatSpinParts, {
			Part = p,
			RelOffset = relCF,
		})
	end

	addHoloThreatSpinPart(
		"HoloSaucerThreatOrbitRing",
		Vector3.new(0.08, 7.6, 7.6),
		CFrame.Angles(0, 0, math.rad(90)),
		holoThreatAmber,
		Enum.Material.Neon,
		Enum.PartType.Cylinder,
		0.32
	)
	addHoloThreatSpinPart(
		"HoloMothershipDisc",
		Vector3.new(0.32, 2.75, 2.75),
		CFrame.new(0, 0.25, -0.45) * CFrame.Angles(0, 0, math.rad(90)),
		holoThreatCrimson,
		Enum.Material.ForceField,
		Enum.PartType.Cylinder,
		0.22
	)
	addHoloThreatSpinPart(
		"HoloMothershipCommandDome",
		Vector3.new(1.25, 0.72, 1.25),
		CFrame.new(0, 0.52, -0.45),
		holoThreatAmber,
		Enum.Material.Neon,
		Enum.PartType.Ball,
		0.20
	)
	addHoloThreatSpinPart(
		"HoloMothershipTractorBeam",
		Vector3.new(2.25, 1.15, 1.15),
		CFrame.new(0, -0.95, -0.45) * CFrame.Angles(0, 0, math.rad(90)),
		holoThreatCrimson,
		Enum.Material.ForceField,
		Enum.PartType.Cylinder,
		0.62
	)
	for scoutIdx = 1, 3 do
		local sAng = (scoutIdx - 1) * ((math.pi * 2) / 3)
		local sx = math.cos(sAng) * 3.65
		local sz = math.sin(sAng) * 3.65
		addHoloThreatSpinPart(
			"HoloOrbitScoutSaucer_" .. tostring(scoutIdx),
			Vector3.new(0.16, 0.92, 0.92),
			CFrame.new(sx, 0.05, sz) * CFrame.Angles(0, 0, math.rad(90)),
			holoThreatAmber,
			Enum.Material.Neon,
			Enum.PartType.Cylinder,
			0.18
		)
	end

	local rotundaLight = Instance.new("PointLight")
	rotundaLight.Name = "RotundaHologramWarmLight"
	rotundaLight.Color = Color3.fromRGB(168, 224, 255)
	rotundaLight.Brightness = 0.95
	rotundaLight.Range = 18
	rotundaLight.Shadows = false
	rotundaLight.Parent = tableMapPlate

	-- 6) 4 Modern Stone-and-Wood Indoor Plaza Planter Benches (ONLY PartType.Ball/Cylinder foliage -- ZERO Block foliage!)
	local PLANTER_BENCH_COORDS = {
		{ X = -30.0, Z = 462.0 },
		{ X = 30.0, Z = 462.0 },
		{ X = -30.0, Z = 406.0 },
		{ X = 30.0, Z = 406.0 },
	}
	local planterStoneCol = Color3.fromRGB(58, 64, 74)
	local benchWoodCol = Color3.fromRGB(132, 92, 58)
	local soilCol = Color3.fromRGB(52, 40, 32)
	local leafDeepGreen = Color3.fromRGB(56, 106, 66)
	local leafFreshGreen = Color3.fromRGB(74, 128, 82)

	for pIdx, pCoord in ipairs(PLANTER_BENCH_COORDS) do
		local planterModel = Instance.new("Model")
		planterModel.Name = "AtriumPlanterBench_" .. tostring(pIdx)
		planterModel.Parent = lobbyModel

		local pBase = Vector3.new(pCoord.X, SKY_LOBBY_FLOOR_TOP_Y, pCoord.Z)
		local stoneBox = makeAnchoredPart(
			planterModel,
			"PlanterStoneCurb",
			Vector3.new(6.6, 2.0, 6.6),
			CFrame.new(pBase + Vector3.new(0, 1.0, 0)),
			planterStoneCol,
			Enum.Material.Slate
		)
		stoneBox.CanCollide = true
		planterModel.PrimaryPart = stoneBox

		makeDecorPart(
			planterModel,
			"PlanterBrassRim",
			Vector3.new(6.72, 0.12, 6.72),
			CFrame.new(pBase + Vector3.new(0, 2.02, 0)),
			warmBrassCol,
			Enum.Material.Metal
		)

		makeDecorPart(
			planterModel,
			"PlanterSoilBed",
			Vector3.new(5.8, 0.16, 5.8),
			CFrame.new(pBase + Vector3.new(0, 1.98, 0)),
			soilCol,
			Enum.Material.Ground
		)

		for _, bz in ipairs({ -3.95, 3.95 }) do
			local benchSeat = makeAnchoredPart(
				planterModel,
				if bz < 0 then "BenchWoodSeatNorth" else "BenchWoodSeatSouth",
				Vector3.new(6.6, 0.32, 1.35),
				CFrame.new(pBase + Vector3.new(0, 1.56, bz)),
				benchWoodCol,
				Enum.Material.WoodPlanks
			)
			benchSeat.CanCollide = true

			for _, lx in ipairs({ -2.4, 2.4 }) do
				makeDecorPart(
					planterModel,
					string.format("BenchSteelBracket_%s_%s", if bz < 0 then "N" else "S", if lx < 0 then "L" else "R"),
					Vector3.new(0.28, 1.40, 1.15),
					CFrame.new(pBase + Vector3.new(lx, 0.70, bz)),
					roofGunmetalCol,
					Enum.Material.Metal
				)
			end
		end

		local trunk = makeDecorPart(
			planterModel,
			"PlanterTreeTrunk",
			Vector3.new(4.8, 0.68, 0.68),
			CFrame.new(pBase + Vector3.new(0, 4.2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(98, 72, 48),
			Enum.Material.Wood
		)
		trunk.Shape = Enum.PartType.Cylinder

		local CANOPY_SPHERES = {
			{ Offset = Vector3.new(0.0, 7.1, 0.0), Diam = 4.6, Col = leafDeepGreen },
			{ Offset = Vector3.new(-1.2, 6.4, 0.9), Diam = 3.5, Col = leafFreshGreen },
			{ Offset = Vector3.new(1.3, 6.5, -0.8), Diam = 3.6, Col = leafFreshGreen },
			{ Offset = Vector3.new(0.2, 8.2, -0.3), Diam = 3.2, Col = leafDeepGreen },
		}
		for cIdx, cSpec in ipairs(CANOPY_SPHERES) do
			local foliageBall = makeDecorPart(
				planterModel,
				"PlanterFoliageCanopy_" .. tostring(cIdx),
				Vector3.new(cSpec.Diam, cSpec.Diam, cSpec.Diam),
				CFrame.new(pBase + cSpec.Offset),
				cSpec.Col,
				Enum.Material.Grass
			)
			foliageBall.Shape = Enum.PartType.Ball
		end
	end

	local initTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	lobbyModel:SetAttribute("BuiltWithMeshTemplates", initTemplates ~= nil)
	buildSkyCommandLobbyShopBooths(lobbyModel, initTemplates)
	buildSkyCommandLobbySquadChambers(lobbyModel)

	-- Dedicated 3D Hangar Showcase Stage (`Workspace.LeoCityCommandLobby.HangarShowcaseStage`)
	do
		local oldLeoLobby = Workspace:FindFirstChild("LeoCityCommandLobby")
		if oldLeoLobby then
			oldLeoLobby:Destroy()
		end

		local leoLobbyModel = Instance.new("Model")
		leoLobbyModel.Name = "LeoCityCommandLobby"
		leoLobbyModel:SetAttribute("FloorTopY", SKY_LOBBY_FLOOR_TOP_Y)
		leoLobbyModel.Parent = Workspace

		local stageModel = Instance.new("Model")
		stageModel.Name = "HangarShowcaseStage"
		stageModel.Parent = leoLobbyModel

		local bayCenterX = HANGAR_STAGE_BAY_CENTER.X -- 160.0
		local floorTopY = SKY_LOBBY_FLOOR_TOP_Y -- 320.4
		local bayCenterZ = HANGAR_STAGE_BAY_CENTER.Z -- 440.0
		local bayWidth = 128.0 -- X in [96.0, 224.0] (100% clear of CommandLobbyBase pillars!)
		local bayDepth = 112.0 -- Z in [384.0, 496.0]
		local bayCeilingY = 358.4
		local stageWallH = bayCeilingY - floorTopY

		local stageCenterCF = CFrame.new(bayCenterX, HANGAR_STAGE_TURNTABLE_Y, bayCenterZ)
			* CFrame.Angles(0, math.rad(HANGAR_STAGE_VEHICLE_YAW_DEG), 0)

		leoLobbyModel:SetAttribute("HangarStageCFrame", stageCenterCF)
		stageModel:SetAttribute("HangarStageCFrame", stageCenterCF)
		lobbyModel:SetAttribute("HangarStageCFrame", stageCenterCF)
		Workspace:SetAttribute("HangarStageCFrame", stageCenterCF)

		local warmTanConcrete = Color3.fromRGB(118, 108, 96)
		local floorJointSteel = Color3.fromRGB(88, 84, 78)
		local hangarWallSlate = Color3.fromRGB(76, 90, 112)
		local hangarPilasterSteel = Color3.fromRGB(98, 112, 134)
		local ceilingTrussSteel = Color3.fromRGB(112, 124, 142)
		local skylightGlassCol = Color3.fromRGB(214, 228, 244)
		local ceilingLedWarmWhite = Color3.fromRGB(255, 246, 224)
		local bunkerConcrete = Color3.fromRGB(142, 150, 162)
		local bunkerConcreteTrim = Color3.fromRGB(164, 172, 184)
		local hazardStripeRed = Color3.fromRGB(228, 62, 54)
		local hazardStripeWhite = Color3.fromRGB(236, 240, 246)
		local hazardGold = Color3.fromRGB(248, 194, 42)
		local turntableCollarSteel = Color3.fromRGB(116, 126, 140)
		local turntableOuterAmber = Color3.fromRGB(228, 148, 68)
		local turntableInnerAmber = Color3.fromRGB(248, 182, 92)
		local spotlightCream = Color3.fromRGB(255, 242, 208)

		-- 1) Bright, Warm Industrial Tan-Concrete Hangar Floor + Illuminated Steel-Slate Walls + Architectural Glass Skylight Roof
		local bayFloor = makeAnchoredPart(
			stageModel,
			"HangarShowcaseFloor",
			Vector3.new(bayWidth, 3.2, bayDepth),
			CFrame.new(bayCenterX, floorTopY - 1.6, bayCenterZ),
			warmTanConcrete,
			Enum.Material.Concrete
		)
		bayFloor.CanCollide = true
		bayFloor.CastShadow = false
		stageModel.PrimaryPart = bayFloor
		leoLobbyModel.PrimaryPart = bayFloor

		for _, gx in ipairs({ 116.0, 138.0, 160.0, 182.0, 204.0 }) do
			makeDecorPart(
				stageModel,
				"HangarFloorJointZ_" .. tostring(math.round(gx)),
				Vector3.new(0.30, 0.016, bayDepth - 6.0),
				CFrame.new(gx, floorTopY + 0.006, bayCenterZ),
				floorJointSteel,
				Enum.Material.Metal
			)
		end
		for _, gz in ipairs({ 404.0, 422.0, 440.0, 458.0, 476.0 }) do
			makeDecorPart(
				stageModel,
				"HangarFloorJointX_" .. tostring(math.round(gz)),
				Vector3.new(bayWidth - 6.0, 0.016, 0.30),
				CFrame.new(bayCenterX, floorTopY + 0.006, gz),
				floorJointSteel,
				Enum.Material.Metal
			)
		end

		-- Bright architectural concrete service apron & stepped/sloped bunker doorway along rear wall (matching IMG_1950.HEIC!)
		makeDecorPart(
			stageModel,
			"HangarRearServiceApron",
			Vector3.new(bayWidth - 4.0, 0.40, 16.5),
			CFrame.new(bayCenterX, floorTopY + 0.20, 393.8),
			bunkerConcrete,
			Enum.Material.Concrete
		)
		makeDecorPart(
			stageModel,
			"HangarRearApronCurbLip",
			Vector3.new(bayWidth - 4.0, 0.44, 0.62),
			CFrame.new(bayCenterX, floorTopY + 0.22, 402.1),
			bunkerConcreteTrim,
			Enum.Material.Concrete
		)

		local stageWallMidY = floorTopY + stageWallH * 0.5
		local wallNorth = makeAnchoredPart(
			stageModel,
			"HangarShowcaseWallNorthRear",
			Vector3.new(bayWidth, stageWallH, 1.8),
			CFrame.new(bayCenterX, stageWallMidY, 384.9),
			hangarWallSlate,
			Enum.Material.Slate
		)
		wallNorth.CastShadow = false

		local wallSouth = makeAnchoredPart(
			stageModel,
			"HangarShowcaseWallSouth",
			Vector3.new(bayWidth, stageWallH, 1.8),
			CFrame.new(bayCenterX, stageWallMidY, 495.1),
			hangarWallSlate,
			Enum.Material.Slate
		)
		wallSouth.CastShadow = false

		local wallWest = makeAnchoredPart(
			stageModel,
			"HangarShowcaseWallWest",
			Vector3.new(1.8, stageWallH, bayDepth),
			CFrame.new(bayCenterX - bayWidth * 0.5 + 0.9, stageWallMidY, bayCenterZ),
			hangarWallSlate,
			Enum.Material.Slate
		)
		wallWest.CastShadow = false

		local wallEast = makeAnchoredPart(
			stageModel,
			"HangarShowcaseWallEast",
			Vector3.new(1.8, stageWallH, bayDepth),
			CFrame.new(bayCenterX + bayWidth * 0.5 - 0.9, stageWallMidY, bayCenterZ),
			hangarWallSlate,
			Enum.Material.Slate
		)
		wallEast.CastShadow = false

		-- Wide Architectural Glass Skylight Roof (Transparency = 0.72, CastShadow = false) so OutdoorAmbient & sky flood the Hangar evenly even on Graphics Quality 1!
		local skylightCeiling = makeAnchoredPart(
			stageModel,
			"HangarShowcaseCeiling",
			Vector3.new(bayWidth, 1.2, bayDepth),
			CFrame.new(bayCenterX, bayCeilingY + 0.6, bayCenterZ),
			skylightGlassCol,
			Enum.Material.Glass
		)
		skylightCeiling.Transparency = 0.72
		skylightCeiling.Reflectance = 0.08
		skylightCeiling.CastShadow = false
		skylightCeiling.CanCollide = true

		-- Warm-lit Steel Ceiling Trusses & Longitudinal Purlins framing the Skylight Roof (all CastShadow = false!)
		for tIdx, tz in ipairs({ 396.0, 418.0, 440.0, 462.0, 484.0 }) do
			local trussChord = makeDecorPart(
				stageModel,
				"HangarSkylightTruss_" .. tostring(tIdx),
				Vector3.new(bayWidth - 3.6, 1.35, 1.65),
				CFrame.new(bayCenterX, bayCeilingY - 0.72, tz),
				ceilingTrussSteel,
				Enum.Material.Metal
			)
			trussChord.Reflectance = 0.12
		end
		for pIdx, px in ipairs({ 112.0, 144.0, 176.0, 208.0 }) do
			local purlin = makeDecorPart(
				stageModel,
				"HangarSkylightPurlin_" .. tostring(pIdx),
				Vector3.new(1.25, 1.05, bayDepth - 3.6),
				CFrame.new(px, bayCeilingY - 0.55, bayCenterZ),
				ceilingTrussSteel,
				Enum.Material.Metal
			)
			purlin.Reflectance = 0.10
		end

		-- 4 Glowing Warm-White Neon LED Ceiling Strip Fixtures across the Skylight Bays
		for lIdx, lz in ipairs({ 407.0, 429.0, 451.0, 473.0 }) do
			local housing = makeDecorPart(
				stageModel,
				"HangarCeilingLEDHousing_" .. tostring(lIdx),
				Vector3.new(86.0, 0.42, 2.15),
				CFrame.new(bayCenterX, bayCeilingY - 1.55, lz),
				ceilingTrussSteel,
				Enum.Material.Metal
			)
			housing.Reflectance = 0.14

			local ledStrip = makeDecorPart(
				stageModel,
				"HangarCeilingLEDStrip_" .. tostring(lIdx),
				Vector3.new(84.4, 0.18, 1.45),
				CFrame.new(bayCenterX, bayCeilingY - 1.82, lz),
				ceilingLedWarmWhite,
				Enum.Material.Neon
			)
			ledStrip.Transparency = 0.08
		end

		-- Illuminated Steel-Slate Wall Pilasters (Rear + West/East Side Walls, CastShadow = false)
		for pIdx, px in ipairs({ 112.0, 136.0, 192.0, 208.0 }) do
			makeDecorPart(
				stageModel,
				"HangarRearPilaster_" .. tostring(pIdx),
				Vector3.new(2.4, stageWallH, 1.6),
				CFrame.new(px, stageWallMidY, 386.4),
				hangarPilasterSteel,
				Enum.Material.Metal
			)
		end
		for sIdx, sz in ipairs({ 404.0, 428.0, 452.0, 476.0 }) do
			makeDecorPart(
				stageModel,
				"HangarWestPilaster_" .. tostring(sIdx),
				Vector3.new(1.6, stageWallH, 2.4),
				CFrame.new(bayCenterX - bayWidth * 0.5 + 2.2, stageWallMidY, sz),
				hangarPilasterSteel,
				Enum.Material.Metal
			)
			makeDecorPart(
				stageModel,
				"HangarEastPilaster_" .. tostring(sIdx),
				Vector3.new(1.6, stageWallH, 2.4),
				CFrame.new(bayCenterX + bayWidth * 0.5 - 2.2, stageWallMidY, sz),
				hangarPilasterSteel,
				Enum.Material.Metal
			)
		end

		-- Rear Sloped/Stepped Architectural Concrete Bunker Doorway & Crisp Red-and-White Hazard Pillar Stripes
		local doorCenterX = 166.5
		makeDecorPart(
			stageModel,
			"HangarBunkerPortalOuterFrame",
			Vector3.new(31.2, 23.4, 2.6),
			CFrame.new(doorCenterX, floorTopY + 11.9, 387.1),
			bunkerConcrete,
			Enum.Material.Concrete
		)
		makeDecorPart(
			stageModel,
			"HangarBunkerPortalSteppedHeader",
			Vector3.new(34.0, 3.2, 3.4),
			CFrame.new(doorCenterX, floorTopY + 22.8, 387.5),
			bunkerConcreteTrim,
			Enum.Material.Concrete
		)
		for _, sideSign in ipairs({ -1, 1 }) do
			local sideTag = if sideSign < 0 then "Left" else "Right"
			local jambX = doorCenterX + sideSign * 13.2
			makeDecorPart(
				stageModel,
				"HangarBunkerDoorJamb_" .. sideTag,
				Vector3.new(3.8, 21.4, 3.6),
				CFrame.new(jambX, floorTopY + 10.9, 387.6),
				bunkerConcreteTrim,
				Enum.Material.Concrete
			)

			local slopedButtress = Instance.new("WedgePart")
			slopedButtress.Name = "HangarBunkerSlopedButtress_" .. sideTag
			slopedButtress.Size = Vector3.new(3.4, 14.5, 6.2)
			slopedButtress.CFrame = CFrame.new(jambX, floorTopY + 7.65, 392.4)
			slopedButtress.Color = bunkerConcrete
			slopedButtress.Material = Enum.Material.Concrete
			slopedButtress.Anchored = true
			slopedButtress.CanCollide = false
			slopedButtress.CanQuery = false
			slopedButtress.CanTouch = false
			slopedButtress.CastShadow = false
			slopedButtress.Parent = stageModel

			-- Crisp Red-and-White Hazard Pillar Stripes on Both Bunker Doorway Jamb Pillars
			local stripeX = doorCenterX + sideSign * 11.8
			for sIdx = 1, 8 do
				makeDecorPart(
					stageModel,
					string.format("HangarRearPostHazardStripe_%s_%d", sideTag, sIdx),
					Vector3.new(1.35, 1.15, 1.35),
					CFrame.new(stripeX, floorTopY + 2.2 + (sIdx - 1) * 2.15, 389.2),
					if sIdx % 2 == 1 then hazardStripeRed else hazardStripeWhite,
					Enum.Material.SmoothPlastic
				)
			end
		end

		makeDecorPart(
			stageModel,
			"HangarRearBlastDoorPanel",
			Vector3.new(22.4, 19.2, 1.0),
			CFrame.new(doorCenterX, floorTopY + 9.9, 388.0),
			Color3.fromRGB(98, 110, 126),
			Enum.Material.Metal
		)
		makeDecorPart(
			stageModel,
			"HangarRearBlastDoorCenterSeam",
			Vector3.new(0.45, 19.0, 1.16),
			CFrame.new(doorCenterX, floorTopY + 9.9, 388.05),
			hangarWallSlate,
			Enum.Material.Metal
		)

		-- 2) Circular Vibrant Amber-Orange & Sunny Golden-Amber Turntable Pad (24 studs diameter) + Hazard Stripes & Corner Chevrons
		local padFrameCF = CFrame.new(bayCenterX, floorTopY, bayCenterZ) * CFrame.Angles(0, math.rad(-16), 0)
		local boxSpan = 27.6
		local halfBox = boxSpan * 0.5
		local lineW = 0.56
		local lineY = 0.018

		for _, zSide in ipairs({ -halfBox, halfBox }) do
			makeDecorPart(
				stageModel,
				if zSide < 0 then "TurntableHazardFrameNorth" else "TurntableHazardFrameSouth",
				Vector3.new(boxSpan + lineW, 0.024, lineW),
				padFrameCF * CFrame.new(0, lineY, zSide),
				hazardGold,
				Enum.Material.SmoothPlastic
			)
		end
		for _, xSide in ipairs({ -halfBox, halfBox }) do
			makeDecorPart(
				stageModel,
				if xSide < 0 then "TurntableHazardFrameWest" else "TurntableHazardFrameEast",
				Vector3.new(lineW, 0.024, boxSpan + lineW),
				padFrameCF * CFrame.new(xSide, lineY, 0),
				hazardGold,
				Enum.Material.SmoothPlastic
			)
		end

		local chevLen = 3.4
		local chevW = 0.92
		for _, sx in ipairs({ -1, 1 }) do
			for _, sz in ipairs({ -1, 1 }) do
				local cTag = string.format("%s%s", if sz < 0 then "N" else "S", if sx < 0 then "W" else "E")
				local cornerX = sx * (halfBox + 0.16)
				local cornerZ = sz * (halfBox + 0.16)
				makeDecorPart(
					stageModel,
					"TurntableCornerChevronX_" .. cTag,
					Vector3.new(chevLen, 0.030, chevW),
					padFrameCF * CFrame.new(cornerX - sx * (chevLen * 0.5 - chevW * 0.5), lineY + 0.004, cornerZ),
					hazardGold,
					Enum.Material.SmoothPlastic
				)
				makeDecorPart(
					stageModel,
					"TurntableCornerChevronZ_" .. cTag,
					Vector3.new(chevW, 0.030, chevLen),
					padFrameCF * CFrame.new(cornerX, lineY + 0.004, cornerZ - sz * (chevLen * 0.5 - chevW * 0.5)),
					hazardGold,
					Enum.Material.SmoothPlastic
				)
			end
		end

		for barIdx = 1, 5 do
			local bz = 2.6 + (barIdx - 1) * 2.35
			makeDecorPart(
				stageModel,
				"TurntableApproachHazardBar_" .. tostring(barIdx),
				Vector3.new(3.35, 0.028, 1.18),
				padFrameCF * CFrame.new(-halfBox - 2.15, lineY + 0.003, bz),
				hazardGold,
				Enum.Material.SmoothPlastic
			)
		end

		local turntableCollar = makeDecorPart(
			stageModel,
			"HangarTurntableSteelCollar",
			Vector3.new(0.05, 24.9, 24.9),
			CFrame.new(bayCenterX, floorTopY + 0.022, bayCenterZ) * CFrame.Angles(0, 0, math.rad(90)),
			turntableCollarSteel,
			Enum.Material.Metal
		)
		turntableCollar.Shape = Enum.PartType.Cylinder

		local turntableOuter = makeAnchoredPart(
			stageModel,
			"HangarTurntablePadOuter",
			Vector3.new(0.08, 24.0, 24.0),
			CFrame.new(bayCenterX, floorTopY + 0.036, bayCenterZ) * CFrame.Angles(0, 0, math.rad(90)),
			turntableOuterAmber,
			Enum.Material.SmoothPlastic
		)
		turntableOuter.Shape = Enum.PartType.Cylinder
		turntableOuter.CanCollide = true
		turntableOuter.CastShadow = false
		CollectionService:AddTag(turntableOuter, "ShowroomTurntable")

		local turntableInner = makeDecorPart(
			stageModel,
			"HangarTurntablePadInner",
			Vector3.new(0.09, 16.6, 16.6),
			CFrame.new(bayCenterX, floorTopY + 0.045, bayCenterZ) * CFrame.Angles(0, 0, math.rad(90)),
			turntableInnerAmber,
			Enum.Material.SmoothPlastic
		)
		turntableInner.Shape = Enum.PartType.Cylinder

		-- 3) Overhead Volumetric Spotlight Rig + 6 Wide-Range Shadowless Fill PointLights (Range = 56..60, Brightness = 1.45..1.95)
		local spotRigY = floorTopY + 21.6
		local spotHousing = makeDecorPart(
			stageModel,
			"HangarOverheadSpotlightHousing",
			Vector3.new(1.8, 5.4, 5.4),
			CFrame.new(bayCenterX, spotRigY, bayCenterZ) * CFrame.Angles(0, 0, math.rad(90)),
			ceilingTrussSteel,
			Enum.Material.Metal
		)
		spotHousing.Shape = Enum.PartType.Cylinder

		local spotLens = makeDecorPart(
			stageModel,
			"HangarOverheadSpotlightLens",
			Vector3.new(0.22, 4.6, 4.6),
			CFrame.new(bayCenterX, spotRigY - 0.85, bayCenterZ) * CFrame.Angles(0, 0, math.rad(90)),
			spotlightCream,
			Enum.Material.Neon
		)
		spotLens.Shape = Enum.PartType.Cylinder
		spotLens.Transparency = 0.28

		local downSpot = Instance.new("SpotLight")
		downSpot.Name = "HangarShowroomMainSpotLight"
		downSpot.Face = Enum.NormalId.Left -- Cylinder -X axis points straight down after +90 deg Z rotation
		downSpot.Color = Color3.fromRGB(255, 238, 202)
		downSpot.Brightness = 2.15
		downSpot.Range = 52
		downSpot.Angle = 68
		downSpot.Shadows = false
		downSpot.Parent = spotHousing

		local coneHeight = spotRigY - floorTopY - 1.0
		local spotVolumeCone = makeDecorPart(
			stageModel,
			"HangarSpotlightVolumeCone",
			Vector3.new(coneHeight, 6.2, 6.2),
			CFrame.new(bayCenterX, floorTopY + coneHeight * 0.5 + 0.1, bayCenterZ) * CFrame.Angles(0, 0, math.rad(90)),
			spotlightCream,
			Enum.Material.Neon
		)
		spotVolumeCone.Shape = Enum.PartType.Cylinder
		spotVolumeCone.Transparency = 0.88
		spotVolumeCone.CanCollide = false

		local beamAnchorTop = Instance.new("Attachment")
		beamAnchorTop.Name = "SpotBeamTopAtt"
		beamAnchorTop.WorldPosition = Vector3.new(bayCenterX, spotRigY - 0.9, bayCenterZ)
		beamAnchorTop.Parent = bayFloor

		local beamAnchorBot = Instance.new("Attachment")
		beamAnchorBot.Name = "SpotBeamBottomAtt"
		beamAnchorBot.WorldPosition = Vector3.new(bayCenterX, floorTopY + 0.12, bayCenterZ)
		beamAnchorBot.Parent = bayFloor

		local spotBeam = Instance.new("Beam")
		spotBeam.Name = "HangarVolumetricSpotlightBeam"
		spotBeam.Attachment0 = beamAnchorTop
		spotBeam.Attachment1 = beamAnchorBot
		spotBeam.Width0 = 4.8
		spotBeam.Width1 = 19.8
		spotBeam.FaceCamera = true
		spotBeam.LightEmission = 0.72
		spotBeam.LightInfluence = 0.0
		spotBeam.Color = ColorSequence.new(spotlightCream)
		spotBeam.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.82),
			NumberSequenceKeypoint.new(0.55, 0.88),
			NumberSequenceKeypoint.new(1.0, 0.97),
		})
		spotBeam.Parent = stageModel

		local FILL_LIGHT_SPECS = {
			{
				HostName = "HangarFrontLeftKeyLightHost",
				LightName = "HangarFrontLeftHeroKeyLight",
				Pos = Vector3.new(150.0, floorTopY + 9.5, 452.0),
				Color = Color3.fromRGB(255, 240, 214),
				Brightness = 1.78,
				Range = 58,
			},
			{
				HostName = "HangarFrontRightKeyLightHost",
				LightName = "HangarFrontRightHeroKeyLight",
				Pos = Vector3.new(170.0, floorTopY + 9.5, 452.0),
				Color = Color3.fromRGB(255, 240, 214),
				Brightness = 1.78,
				Range = 58,
			},
			{
				HostName = "HangarRearLeftWashLightHost",
				LightName = "HangarRearLeftWallWashLight",
				Pos = Vector3.new(136.0, floorTopY + 12.0, 398.0),
				Color = Color3.fromRGB(228, 236, 252),
				Brightness = 1.65,
				Range = 58,
			},
			{
				HostName = "HangarRearRightWashLightHost",
				LightName = "HangarRearRightWallWashLight",
				Pos = Vector3.new(184.0, floorTopY + 12.0, 398.0),
				Color = Color3.fromRGB(228, 236, 252),
				Brightness = 1.65,
				Range = 58,
			},
			{
				HostName = "HangarCenterOverheadFillHost",
				LightName = "HangarCenterOverheadFillLight",
				Pos = Vector3.new(160.0, floorTopY + 16.0, 438.0),
				Color = Color3.fromRGB(255, 244, 224),
				Brightness = 1.85,
				Range = 60,
			},
			{
				HostName = "HangarPineCornerFillHost",
				LightName = "HangarPineCornerWarmFillLight",
				Pos = Vector3.new(149.0, floorTopY + 6.5, 408.0),
				Color = Color3.fromRGB(255, 234, 198),
				Brightness = 1.55,
				Range = 56,
			},
		}
		for _, fSpec in ipairs(FILL_LIGHT_SPECS) do
			local lightHost = makeDecorPart(
				stageModel,
				fSpec.HostName,
				Vector3.new(0.5, 0.5, 0.5),
				CFrame.new(fSpec.Pos),
				fSpec.Color,
				Enum.Material.SmoothPlastic
			)
			lightHost.Transparency = 1

			local fillLight = Instance.new("PointLight")
			fillLight.Name = fSpec.LightName
			fillLight.Color = fSpec.Color
			fillLight.Brightness = fSpec.Brightness
			fillLight.Range = fSpec.Range
			fillLight.Shadows = false
			fillLight.Parent = lightHost
		end

		-- 4) Festive Rear Hangar Bokeh Lights (Red, Gold, Emerald, Cyan) + Pine Tree Accent + Hangar Props
		local bokehFolder = Instance.new("Folder")
		bokehFolder.Name = "HangarFestiveBokehDecor"
		bokehFolder.Parent = stageModel

		local BULB_PALETTE = {
			Color3.fromRGB(255, 68, 68),
			Color3.fromRGB(255, 204, 52),
			Color3.fromRGB(54, 236, 108),
			Color3.fromRGB(62, 192, 255),
		}

		local STRING_ROWS = {
			{ Tag = "Upper", StartX = 112.0, EndX = 208.0, BaseY = floorTopY + 15.8, Z = 390.5, Count = 32, Sag = 1.15, BulbDiam = 0.88 },
			{ Tag = "Lower", StartX = 116.0, EndX = 204.0, BaseY = floorTopY + 11.2, Z = 392.0, Count = 26, Sag = 0.95, BulbDiam = 0.78 },
		}
		for rIdx, row in ipairs(STRING_ROWS) do
			for bIdx = 1, row.Count do
				local frac = (bIdx - 1) / math.max(1, row.Count - 1)
				local bx = row.StartX + (row.EndX - row.StartX) * frac
				local bayPhase = (frac * 4.0) % 1.0
				local sagOffset = math.sin(bayPhase * math.pi) * row.Sag
				local by = row.BaseY - sagOffset
				local bulbCol = BULB_PALETTE[((bIdx + rIdx * 2 - 1) % #BULB_PALETTE) + 1]

				local bulb = makeDecorPart(
					bokehFolder,
					string.format("HangarStringBulb_%s_%d", row.Tag, bIdx),
					Vector3.new(row.BulbDiam, row.BulbDiam, row.BulbDiam),
					CFrame.new(bx, by, row.Z),
					bulbCol,
					Enum.Material.Neon
				)
				bulb.Shape = Enum.PartType.Ball
				bulb.Transparency = 0.08
			end
		end

		local treeBasePos = Vector3.new(149.2, floorTopY + 0.36, 406.5)
		local pineModel = Instance.new("Model")
		pineModel.Name = "HangarFestivePineTree"
		pineModel.Parent = bokehFolder

		local trunkPart = makeDecorPart(
			pineModel,
			"PineTrunk",
			Vector3.new(2.2, 1.35, 1.35),
			CFrame.new(treeBasePos + Vector3.new(0, 1.1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(102, 68, 42),
			Enum.Material.Wood
		)
		trunkPart.Shape = Enum.PartType.Cylinder
		pineModel.PrimaryPart = trunkPart

		local pineDeepGreen = Color3.fromRGB(34, 146, 58)
		local pineBrightGreen = Color3.fromRGB(48, 174, 72)
		local TREE_TIERS = {
			{ Y = 2.6, Radius = 3.5, Height = 1.9, Col = pineDeepGreen },
			{ Y = 4.2, Radius = 2.9, Height = 1.8, Col = pineBrightGreen },
			{ Y = 5.7, Radius = 2.3, Height = 1.7, Col = pineDeepGreen },
			{ Y = 7.1, Radius = 1.7, Height = 1.5, Col = pineBrightGreen },
			{ Y = 8.3, Radius = 1.05, Height = 1.3, Col = pineDeepGreen },
		}
		for tIdx, tier in ipairs(TREE_TIERS) do
			local bough = makeDecorPart(
				pineModel,
				"PineBoughTier_" .. tostring(tIdx),
				Vector3.new(tier.Height, tier.Radius * 2.0, tier.Radius * 2.0),
				CFrame.new(treeBasePos + Vector3.new(0, tier.Y, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				tier.Col,
				Enum.Material.Grass
			)
			bough.Shape = Enum.PartType.Cylinder

			local numOrnaments = math.max(3, 7 - tIdx)
			for oIdx = 1, numOrnaments do
				local ang = ((oIdx - 1) / numOrnaments) * math.pi * 2 + tIdx * 0.65
				local ox = math.cos(ang) * (tier.Radius * 0.96)
				local oz = math.sin(ang) * (tier.Radius * 0.96)
				local ornCol = BULB_PALETTE[((tIdx + oIdx - 1) % #BULB_PALETTE) + 1]
				local orn = makeDecorPart(
					pineModel,
					string.format("PineOrnamentBulb_%d_%d", tIdx, oIdx),
					Vector3.new(0.46, 0.46, 0.46),
					CFrame.new(treeBasePos + Vector3.new(ox, tier.Y - 0.15, oz)),
					ornCol,
					Enum.Material.Neon
				)
				orn.Shape = Enum.PartType.Ball
			end
		end

		local starTopper = makeDecorPart(
			pineModel,
			"PineGoldenStarTopper",
			Vector3.new(1.15, 1.15, 1.15),
			CFrame.new(treeBasePos + Vector3.new(0, 9.55, 0)),
			Color3.fromRGB(255, 218, 68),
			Enum.Material.Neon
		)
		starTopper.Shape = Enum.PartType.Ball

		local treeGlow = Instance.new("PointLight")
		treeGlow.Name = "PineTreeWarmGlow"
		treeGlow.Color = Color3.fromRGB(145, 245, 165)
		treeGlow.Brightness = 1.15
		treeGlow.Range = 16
		treeGlow.Shadows = false
		treeGlow.Parent = starTopper

		for gIdx, gSpec in ipairs({
			{ Offset = Vector3.new(-2.4, 0.55, 1.8), Size = Vector3.new(1.2, 1.1, 1.2), Col = Color3.fromRGB(224, 54, 54) },
			{ Offset = Vector3.new(2.2, 0.48, 1.9), Size = Vector3.new(1.05, 0.96, 1.05), Col = Color3.fromRGB(52, 168, 238) },
			{ Offset = Vector3.new(-0.4, 0.42, 2.7), Size = Vector3.new(0.95, 0.84, 0.95), Col = Color3.fromRGB(242, 188, 44) },
		}) do
			makeDecorPart(
				pineModel,
				"PineBaseGiftBox_" .. tostring(gIdx),
				gSpec.Size,
				CFrame.new(treeBasePos + gSpec.Offset) * CFrame.Angles(0, math.rad(gIdx * 22), 0),
				gSpec.Col,
				Enum.Material.SmoothPlastic
			)
		end

		local conePos = Vector3.new(bayCenterX - 18.2, floorTopY, bayCenterZ + 4.4)
		makeDecorPart(
			bokehFolder,
			"HangarSafetyConeBase",
			Vector3.new(1.85, 0.18, 1.85),
			CFrame.new(conePos + Vector3.new(0, 0.09, 0)),
			Color3.fromRGB(238, 92, 34),
			Enum.Material.SmoothPlastic
		)
		makeDecorPart(
			bokehFolder,
			"HangarSafetyConeLower",
			Vector3.new(1.15, 1.32, 1.32),
			CFrame.new(conePos + Vector3.new(0, 0.72, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(238, 92, 34),
			Enum.Material.SmoothPlastic
		).Shape = Enum.PartType.Cylinder
		makeDecorPart(
			bokehFolder,
			"HangarSafetyConeReflectiveBand",
			Vector3.new(0.52, 1.02, 1.02),
			CFrame.new(conePos + Vector3.new(0, 1.48, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(242, 244, 248),
			Enum.Material.SmoothPlastic
		).Shape = Enum.PartType.Cylinder
		makeDecorPart(
			bokehFolder,
			"HangarSafetyConeTip",
			Vector3.new(0.75, 0.74, 0.74),
			CFrame.new(conePos + Vector3.new(0, 2.02, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(238, 92, 34),
			Enum.Material.SmoothPlastic
		).Shape = Enum.PartType.Cylinder

		for tStackIdx, tCoord in ipairs({
			Vector3.new(138.5, floorTopY, 412.5),
			Vector3.new(141.6, floorTopY, 413.8),
		}) do
			for layer = 1, (if tStackIdx == 1 then 3 else 2) do
				local tire = makeDecorPart(
					bokehFolder,
					string.format("HangarBgTire_%d_%d", tStackIdx, layer),
					Vector3.new(0.92, 2.55, 2.55),
					CFrame.new(tCoord + Vector3.new(0, (layer - 0.5) * 0.92, 0)) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(54, 60, 70),
					Enum.Material.SmoothPlastic
				)
				tire.Shape = Enum.PartType.Cylinder
			end
		end
	end

	if not initTemplates then
		local conn: RBXScriptConnection? = nil
		conn = ReplicatedStorage.ChildAdded:Connect(function(ch: Instance)
			if ch.Name == "WODMeshTemplates" then
				if conn then
					conn:Disconnect()
					conn = nil
				end
				if lobbyModel.Parent and lobbyModel:GetAttribute("BuiltWithMeshTemplates") ~= true then
					lobbyModel:SetAttribute("BuiltWithMeshTemplates", true)
					-- Refresh Sky Shop pedestals with sculpted meshes while keeping ground shop pads too
					local groundPads: { ShopBoothPadRecord } = {}
					for _, p in ipairs(activeShopBoothPads) do
						if p.GroundY < 100 then
							table.insert(groundPads, p)
						end
					end
					table.clear(activeShopBoothPads)
					buildSkyCommandLobbyShopBooths(lobbyModel, ch)
					for _, gp in ipairs(groundPads) do
						table.insert(activeShopBoothPads, gp)
					end
				end
			end
		end)
	end

	return lobbyModel
end

local buildSkyCommandLobbyBase = buildCommandLobbyBase

type ShelterCitizenPlacement = {
	Name: string,
	Role: string,
	ActionMode: string,
	WorldPos: Vector3,
	WorldLook: Vector3,
	FixedFloorY: number?,
}

local function buildShelterEmergencyVignetteProps(
	shelterModel: Model,
	sheltersFolder: Folder,
	shelterId: string,
	center: Vector3,
	groundY: number,
	radius: number,
	isMainLobby: boolean,
	policeBarricadeTemplate: BasePart?
)
	-- Warm Survivor Civil-Defense Barricades & Hurricane Lantern Cairns guarding outer approaches (CanCollide = false!)
	-- Strictly clear of HQMainShelter |X| <= 16, Z in [5, 32] corridor and clear of Safe House porches!
	local barSize = Vector3.new(6.2, 3.2, 2.2)
	local layout = SAFE_HOUSE_LAYOUT_BY_ID[shelterId] or SAFE_HOUSE_LAYOUT_BY_ID.HQMainShelter
	local houseRot = CFrame.new(layout.HouseX, groundY, layout.HouseZ) * CFrame.Angles(0, math.rad(layout.YawDeg), 0)
	local barricadeSpecs: { { X: number, Z: number, YawDeg: number, Suffix: string } }
	if isMainLobby then
		barricadeSpecs = {
			{ X = -30.6, Z = 33.8, YawDeg = 28, Suffix = "W" },
			{ X = 23.6, Z = 6.2, YawDeg = -148, Suffix = "E" },
		}
	else
		local pL = (houseRot * CFrame.new(-14.2, 0, -14.8)).Position
		local pR = (houseRot * CFrame.new(14.2, 0, -14.8)).Position
		barricadeSpecs = {
			{ X = pL.X, Z = pL.Z, YawDeg = layout.YawDeg + 25, Suffix = "L" },
			{ X = pR.X, Z = pR.Z, YawDeg = layout.YawDeg - 25, Suffix = "R" },
		}
	end

	local warmAmber = Color3.fromRGB(255, 198, 114)
	local stoneCol = Color3.fromRGB(106, 104, 98)
	local _ = radius

	for _, bSpec in ipairs(barricadeSpecs) do
		local bGroundY = sampleShelterGroundY(bSpec.X, bSpec.Z, sheltersFolder, groundY)
		local bCF = CFrame.new(bSpec.X, bGroundY + barSize.Y * 0.5, bSpec.Z)
			* CFrame.Angles(0, math.rad(bSpec.YawDeg), 0)
		local barPart: BasePart
		if policeBarricadeTemplate then
			barPart = spawnStaticMeshShell(
				policeBarricadeTemplate,
				shelterModel,
				"Prop_EmergencyPoliceBarricade_" .. bSpec.Suffix,
				barSize,
				bCF
			)
		else
			barPart = makeAnchoredPart(
				shelterModel,
				"Prop_EmergencyPoliceBarricade_" .. bSpec.Suffix,
				barSize,
				bCF,
				Color3.fromRGB(58, 72, 96),
				Enum.Material.Metal
			)
		end
		barPart.CanCollide = false
		barPart.CanQuery = false
		barPart.CanTouch = false
		barPart.CastShadow = false

		-- Warm Hurricane Lantern Cairn beside each outer civil-defense barricade
		local cairnBase = makeAnchoredPart(
			shelterModel,
			"SurvivorLanternCairn_" .. bSpec.Suffix,
			Vector3.new(1.15, 0.95, 1.15),
			bCF * CFrame.new(3.6, -barSize.Y * 0.5 + 0.48, 0),
			stoneCol,
			Enum.Material.Cobblestone
		)
		cairnBase.CanCollide = false
		cairnBase.CanQuery = false
		cairnBase.CanTouch = false
		cairnBase.CastShadow = false

		local lanternOrb = makeAnchoredPart(
			shelterModel,
			"SurvivorHurricaneLantern_" .. bSpec.Suffix,
			Vector3.new(0.48, 0.68, 0.48),
			cairnBase.CFrame * CFrame.new(0, 0.80, 0),
			warmAmber,
			Enum.Material.Neon
		)
		lanternOrb.Transparency = 0.14
		lanternOrb.CanCollide = false
		lanternOrb.CanQuery = false
		lanternOrb.CanTouch = false
		lanternOrb.CastShadow = false

		local lGlow = Instance.new("PointLight")
		lGlow.Color = warmAmber
		lGlow.Brightness = 0.75
		lGlow.Range = 12
		lGlow.Shadows = false
		lGlow.Parent = lanternOrb
	end
	local _ = center
end

local function populateRescuedShelterCitizens(
	shelterModel: Model,
	sheltersFolder: Folder,
	shelterId: string,
	center: Vector3,
	groundY: number,
	isMainLobby: boolean,
	shelterSeedBase: number
)
	-- Friendly Safe House Caretaker inside the cozy living room + Rescued Family & Civil-Defense Officer:
	--   1) Safe House Caretaker inside the house welcoming players near the hearth/dining nook!
	--   2) Rescued Parent + Waving Child relaxing on the covered porch (or HQ West Survivor Gazebo)!
	--   3) Civil-Defense Officer facing outward on perimeter watch!
	local layout = SAFE_HOUSE_LAYOUT_BY_ID[shelterId] or SAFE_HOUSE_LAYOUT_BY_ID.HQMainShelter
	local houseBaseY = math.max(0.16, sampleShelterGroundY(layout.HouseX, layout.HouseZ, sheltersFolder, 0.40))
	local houseFloorY = houseBaseY + 0.50
	local houseRot = CFrame.new(layout.HouseX, houseFloorY, layout.HouseZ) * CFrame.Angles(0, math.rad(layout.YawDeg), 0)

	local caretakerPos = (houseRot * CFrame.new(2.35, 0, -3.65)).Position
	local caretakerLook = (houseRot * CFrame.new(-1.2, 0, -8.5)).Position

	local placements: { ShelterCitizenPlacement }
	if isMainLobby then
		local gazBaseY = math.max(0.16, sampleShelterGroundY(-28.2, 22.0, sheltersFolder, 0.40)) + 0.34
		placements = {
			{
				Name = "SafeHouseCaretaker_1",
				Role = "Adult",
				ActionMode = "MedicComfort",
				WorldPos = caretakerPos,
				WorldLook = caretakerLook,
				FixedFloorY = houseFloorY,
			},
			{
				Name = "RescuedShelterCitizen_2",
				Role = "Adult",
				ActionMode = "ParentComfort",
				WorldPos = Vector3.new(-29.6, gazBaseY, 26.2),
				WorldLook = Vector3.new(-24.0, gazBaseY, 22.0),
				FixedFloorY = gazBaseY,
			},
			{
				Name = "RescuedShelterCitizen_3",
				Role = "Kid",
				ActionMode = "KidWave",
				WorldPos = Vector3.new(-28.3, gazBaseY, 24.6),
				WorldLook = Vector3.new(-20.0, gazBaseY, 22.0),
				FixedFloorY = gazBaseY,
			},
			{
				Name = "RescuedShelterCitizen_4",
				Role = "Cop",
				ActionMode = "OfficerGuard",
				WorldPos = Vector3.new(-28.8, groundY, 33.0),
				WorldLook = Vector3.new(-33.5, groundY, 40.0),
			},
		}
	else
		local porchParentPos = (houseRot * CFrame.new(7.8, 0, -12.1)).Position
		local porchKidPos = (houseRot * CFrame.new(9.3, 0, -12.3)).Position
		local porchOutLook = (houseRot * CFrame.new(4.5, 0, -20.0)).Position
		local copPos = (houseRot * CFrame.new(-13.2, 0, -15.8)).Position
		local copLook = (houseRot * CFrame.new(-18.0, 0, -24.0)).Position
		placements = {
			{
				Name = "SafeHouseCaretaker_1",
				Role = "Adult",
				ActionMode = "MedicComfort",
				WorldPos = caretakerPos,
				WorldLook = caretakerLook,
				FixedFloorY = houseFloorY,
			},
			{
				Name = "RescuedShelterCitizen_2",
				Role = "Adult",
				ActionMode = "ParentComfort",
				WorldPos = porchParentPos,
				WorldLook = porchOutLook,
				FixedFloorY = houseFloorY,
			},
			{
				Name = "RescuedShelterCitizen_3",
				Role = "Kid",
				ActionMode = "KidWave",
				WorldPos = porchKidPos,
				WorldLook = porchOutLook,
				FixedFloorY = houseFloorY,
			},
			{
				Name = "RescuedShelterCitizen_4",
				Role = "Cop",
				ActionMode = "OfficerGuard",
				WorldPos = copPos,
				WorldLook = copLook,
			},
		}
	end
	local _ = center

	for cIdx, spec in ipairs(placements) do
		local cx = spec.WorldPos.X
		local cz = spec.WorldPos.Z
		local cGroundY = if spec.FixedFloorY ~= nil
			then spec.FixedFloorY
			else sampleShelterGroundY(cx, cz, sheltersFolder, groundY)
		local okBuild, rig = pcall(function()
			return NPCAppearanceFactory.Build({
				Role = spec.Role,
				Seed = shelterSeedBase * 97 + cIdx * 31,
				Anchored = true,
				IndoorCozyStyle = (cIdx <= 3),
				WithStroller = false,
				Name = spec.Name,
			})
		end)
		if okBuild and type(rig) == "table" and rig.Model and rig.Root then
			local rootY = cGroundY + (tonumber(rig.GroundOffset) or 3.2)
			local lookTarget = Vector3.new(spec.WorldLook.X, rootY, spec.WorldLook.Z)
			if (lookTarget - Vector3.new(cx, rootY, cz)).Magnitude < 0.35 then
				lookTarget = Vector3.new(cx, rootY, cz - 5.0)
			end
			local baseRootCF = CFrame.lookAt(Vector3.new(cx, rootY, cz), lookTarget)
			rig.Root.Anchored = true
			rig.Root.CFrame = baseRootCF

			for _, desc in ipairs(rig.Model:GetDescendants()) do
				if desc:IsA("BasePart") then
					desc.CanCollide = false
					desc.CanTouch = false
					desc.CanQuery = false
					desc.CastShadow = false
				elseif desc:IsA("Highlight") then
					desc:Destroy()
				end
			end

			rig.Model:SetAttribute("IsRescuedShelterCitizen", true)
			rig.Model:SetAttribute("ShelterSurvivorRole", spec.Role)
			rig.Model.Parent = shelterModel

			table.insert(cheeringShelterCitizens, {
				Rig = rig,
				PhaseOffset = shelterSeedBase * 1.15 + cIdx * 0.92,
				BaseRootCF = baseRootCF,
				ActionMode = spec.ActionMode,
			})
		end
	end
end

local function buildAllSafeSheltersAndLobbyBooths(): Folder
	local oldShelters = Workspace:FindFirstChild("LeoCitySafeShelters")
	if oldShelters then
		oldShelters:Destroy()
	end
	table.clear(activeShelters)
	table.clear(activeShopBoothPads)
	for _, skyPad in ipairs(skyShopBoothPads) do
		table.insert(activeShopBoothPads, skyPad)
	end
	table.clear(spinningBoothWeapons)
	table.clear(cheeringShelterCitizens)
	table.clear(flickeringCrashLights)

	local sheltersFolder = Instance.new("Folder")
	sheltersFolder.Name = "LeoCitySafeShelters"
	sheltersFolder.Parent = Workspace

	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local policeBarricadeTemplate = findWODMeshTemplate(meshTemplates, "Prop_EmergencyPoliceBarricade")
	local shelterConfigs = if type(GameConfig) == "table" and type(GameConfig.SafeShelters) == "table"
		then GameConfig.SafeShelters
		else {}

	local warmHomesteadAmber = Color3.fromRGB(238, 182, 92)

	for sIdx, cfg in ipairs(shelterConfigs) do
		local shelterId = tostring(cfg.Id or "SafeShelter")
		local shelterName = tostring(cfg.Name or "SAFE SHELTER")
		local center: Vector3 = cfg.Center or Vector3.new(0, 0, 22)
		local radius = math.max(16, tonumber(cfg.Radius) or 24)
		local isMainLobby = (cfg.IsMainLobby == true)
		local layout = SAFE_HOUSE_LAYOUT_BY_ID[shelterId] or SAFE_HOUSE_LAYOUT_BY_ID.HQMainShelter
		local fallbackY = if math.abs(center.X) < 19 then 0.16 else 0.40
		local groundY = sampleShelterGroundY(center.X, center.Z, sheltersFolder, fallbackY)

		-- Clear small street-clutter destructibles around non-HQ district shelter parking aprons & Safe House porches
		if not isMainLobby then
			clearOverlappingSmallClutter(
				CFrame.new(center.X, groundY, center.Z),
				Vector3.new(radius * 1.6, 10, radius * 1.6),
				sheltersFolder
			)
			clearOverlappingSmallClutter(
				CFrame.new(layout.HouseX, groundY, layout.HouseZ),
				Vector3.new(30.0, 12.0, 30.0),
				sheltersFolder
			)
		end

		local shelterModel = Instance.new("Model")
		shelterModel.Name = shelterId
		shelterModel:SetAttribute("ShelterId", shelterId)
		shelterModel:SetAttribute("ShelterName", shelterName)
		shelterModel:SetAttribute("ShelterRadius", radius)
		shelterModel:SetAttribute("IsMainLobby", isMainLobby)
		shelterModel.Parent = sheltersFolder

		-- 1) Standalone Floor Zone tagged "SafeShelter" + "MechanicSpot" (repairs & banks bounty as a Safe Bay!)
		--    Kept invisible (Transparency = 0.98) so the central asphalt street & yard stay 100% clean!
		local floorZone = makeAnchoredPart(
			shelterModel,
			"ShelterFloorZone",
			Vector3.new(radius * 1.4, 0.06, radius * 1.4),
			CFrame.new(center.X, groundY + 0.02, center.Z),
			warmHomesteadAmber,
			Enum.Material.SmoothPlastic
		)
		floorZone.Transparency = 0.98
		floorZone.CanCollide = false
		floorZone.CanQuery = false
		floorZone.CanTouch = true
		floorZone.CastShadow = false
		floorZone:SetAttribute("ShelterId", shelterId)
		floorZone:SetAttribute("ShelterName", shelterName)
		floorZone:SetAttribute("ShelterRadius", radius)
		floorZone:SetAttribute("IsMainLobby", isMainLobby)
		floorZone:SetAttribute("IsSafeShelter", true)
		floorZone:SetAttribute("IsMechanicSpot", true)
		shelterModel.PrimaryPart = floorZone
		CollectionService:AddTag(floorZone, "SafeShelter")
		CollectionService:AddTag(floorZone, "MechanicSpot")

		-- 2) Subtle Warm Homestead Safe-Apron Cobble Perimeter Markers (ZERO cold sci-fi forcefield domes or cyan energy walls!)
		local boundarySegCount = 20
		local boundaryR = if isMainLobby then (radius - 1.5) else (radius - 0.5)
		local segLen = (2 * math.pi * boundaryR / boundarySegCount) * 0.55
		for segIdx = 1, boundarySegCount do
			local theta = ((segIdx - 0.5) / boundarySegCount) * math.pi * 2
			local sx = center.X + math.cos(theta) * boundaryR
			local sz = center.Z + math.sin(theta) * boundaryR
			local inDriveCorridor = isMainLobby and (math.abs(sx - center.X) <= 18.5)
			if not inDriveCorridor then
				local segGroundY = sampleShelterGroundY(sx, sz, sheltersFolder, groundY)
				local arcSeg = makeAnchoredPart(
					shelterModel,
					"SafeHousePerimeterMarker_" .. tostring(segIdx),
					Vector3.new(0.36, 0.04, segLen),
					CFrame.new(sx, segGroundY + 0.025, sz) * CFrame.Angles(0, -theta, 0),
					warmHomesteadAmber,
					Enum.Material.SmoothPlastic
				)
				arcSeg.Transparency = 0.68
				arcSeg.CanCollide = false
				arcSeg.CanQuery = false
				arcSeg.CanTouch = false
				arcSeg.CastShadow = false
			end
		end

		-- 3) 4 Cozy Indoor Mini-Lobby Preparation & Shopping Stations inside EVERY Safe House!
		buildSafeHouseIndoorShopStations(shelterModel, shelterId, sheltersFolder, meshTemplates, sIdx)

		-- 4) Warm Survivor Civil-Defense Barricades & Hurricane Lanterns
		buildShelterEmergencyVignetteProps(
			shelterModel,
			sheltersFolder,
			shelterId,
			center,
			groundY,
			radius,
			isMainLobby,
			policeBarricadeTemplate
		)

		-- 5) Friendly Indoor Safe House Caretaker + Rescued Family & Lookout Officer
		populateRescuedShelterCitizens(
			shelterModel,
			sheltersFolder,
			shelterId,
			center,
			groundY,
			isMainLobby,
			sIdx
		)

		table.insert(activeShelters, {
			Id = shelterId,
			Name = shelterName,
			Center = Vector3.new(center.X, groundY, center.Z),
			HouseCenter = Vector3.new(layout.HouseX, groundY, layout.HouseZ),
			GroundY = groundY,
			Radius = radius,
			IsMainLobby = isMainLobby,
			ExtraBoxes = layout.ExtraBoxes,
		})
		table.insert(placedCenters, Vector3.new(center.X, groundY, center.Z))
		table.insert(placedCenters, Vector3.new(layout.HouseX, groundY, layout.HouseZ))
	end

	return sheltersFolder
end

local function buildAlienCrashPodCraters(zonesFolder: Folder)
	local meshTemplates = ReplicatedStorage:FindFirstChild("WODMeshTemplates")
	local craterTemplate = findWODMeshTemplate(meshTemplates, "Alien_CrashPodCrater")
	local dropPodTemplate = findWODMeshTemplate(meshTemplates, "Alien_ArmoredDropPod")
	local policeBarricadeTemplate = findWODMeshTemplate(meshTemplates, "Prop_EmergencyPoliceBarricade")
	local craterSize = Vector3.new(10.8, 1.9, 10.8)
	local dropPodSize = Vector3.new(5.4, 5.2, 5.4)
	local cordonBarSize = Vector3.new(5.8, 3.0, 2.1)

	-- 4 safe off-lane corner plaza/intersection edges (|X| >= 65 >= 52 or Z <= -145 <= -135,
	-- 100% clear of HQ Opening Avenue |X| <= 45, Z in [-115, 45], Frostpeak Park, Suburban Parks, fountains & shelters!)
	local craterSiteCandidates: { { { Pos: Vector3, YawDeg: number } } } = {
		{
			{ Pos = Vector3.new(65.0, 0, -65.0), YawDeg = 34 },
			{ Pos = Vector3.new(115.0, 0, -115.0), YawDeg = 128 },
		},
		{
			{ Pos = Vector3.new(65.0, 0, -145.0), YawDeg = -52 },
			{ Pos = Vector3.new(-65.0, 0, -145.0), YawDeg = 64 },
		},
		{
			{ Pos = Vector3.new(115.0, 0, 115.0), YawDeg = 212 },
			{ Pos = Vector3.new(115.0, 0, 65.0), YawDeg = 144 },
		},
		{
			{ Pos = Vector3.new(-115.0, 0, -145.0), YawDeg = -118 },
			{ Pos = Vector3.new(-115.0, 0, -245.0), YawDeg = 42 },
		},
	}

	for siteIdx, candidateGroup in ipairs(craterSiteCandidates) do
		local chosen = candidateGroup[1]
		for _, cand in ipairs(candidateGroup) do
			local testCF = CFrame.new(cand.Pos.X, 0.4, cand.Pos.Z) * CFrame.Angles(0, math.rad(cand.YawDeg), 0)
			if isBoxFreeOfBuildings(testCF, Vector3.new(14.5, 6.0, 14.5), zonesFolder) then
				chosen = cand
				break
			end
		end

		local groundY = sampleShelterGroundY(chosen.Pos.X, chosen.Pos.Z, zonesFolder, 0.38)
		local siteRootCF = CFrame.new(chosen.Pos.X, groundY, chosen.Pos.Z) * CFrame.Angles(0, math.rad(chosen.YawDeg), 0)
		local craterCF = siteRootCF * CFrame.new(0, 0.68, 0)

		local siteModel = Instance.new("Model")
		siteModel.Name = "AlienDropPodCrashSite_" .. tostring(siteIdx)
		siteModel.Parent = zonesFolder

		-- 1) Scorched Radial Blast Marks & Glowing Molten Ember Cracks radiating from impact epicenter
		for rayIdx = 1, 6 do
			local rayAng = math.rad((rayIdx - 1) * 60 + siteIdx * 17)
			local rayDirCF = siteRootCF * CFrame.Angles(0, rayAng, 0)
			local scorchStreak = makeAnchoredPart(
				siteModel,
				"CrashScorchBlastStreak_" .. tostring(rayIdx),
				Vector3.new(1.25 + (rayIdx % 2) * 0.45, 0.04, 7.6 + (rayIdx % 3) * 1.1),
				rayDirCF * CFrame.new(0, 0.022, -3.6),
				Color3.fromRGB(22, 24, 28),
				Enum.Material.Slate
			)
			scorchStreak.Transparency = 0.14
			scorchStreak.CanCollide = false
			scorchStreak.CanQuery = false
			scorchStreak.CanTouch = false
			scorchStreak.CastShadow = false

			local emberCrack = makeAnchoredPart(
				siteModel,
				"CrashEmberCrack_" .. tostring(rayIdx),
				Vector3.new(0.14, 0.06, 4.4 + (rayIdx % 2) * 0.9),
				rayDirCF * CFrame.new(0.12, 0.045, -2.5) * CFrame.Angles(0, math.rad((rayIdx % 2 == 0) and 8 or -8), 0),
				if rayIdx % 2 == 0 then Color3.fromRGB(255, 118, 28) else Color3.fromRGB(255, 168, 48),
				Enum.Material.Neon
			)
			emberCrack.Transparency = 0.10
			emberCrack.CanCollide = false
			emberCrack.CanQuery = false
			emberCrack.CanTouch = false
			emberCrack.CastShadow = false
		end

		-- 2) 3D Alien_CrashPodCrater Rim
		local craterPart: BasePart
		if craterTemplate then
			craterPart = spawnStaticMeshShell(
				craterTemplate,
				siteModel,
				"Alien_CrashPodCrater_" .. tostring(siteIdx),
				craterSize,
				craterCF
			)
		else
			craterPart = makeAnchoredPart(
				siteModel,
				"Alien_CrashPodCrater_" .. tostring(siteIdx),
				Vector3.new(1.5, 10.6, 10.6),
				craterCF * CFrame.Angles(0, 0, math.rad(90)),
				Color3.fromRGB(36, 42, 46),
				Enum.Material.Slate
			)
			craterPart.Shape = Enum.PartType.Cylinder
		end
		craterPart.CanCollide = false
		craterPart.CanQuery = false
		craterPart.CanTouch = false
		craterPart.CastShadow = false
		siteModel.PrimaryPart = craterPart

		-- 3) Embedded, Tilted 3D Alien_ArmoredDropPod Capsule half-buried in the molten crater center
		local tiltSign = if siteIdx % 2 == 0 then 1 else -1
		local dropPodCF = siteRootCF
			* CFrame.new(0.25 * tiltSign, 2.08, -0.18)
			* CFrame.Angles(math.rad(23 * tiltSign), math.rad(siteIdx * 54), math.rad(-16 * tiltSign))
		local dropPodPart: BasePart
		if dropPodTemplate then
			dropPodPart = spawnStaticMeshShell(
				dropPodTemplate,
				siteModel,
				"Alien_ArmoredDropPod_" .. tostring(siteIdx),
				dropPodSize,
				dropPodCF
			)
		else
			dropPodPart = makeAnchoredPart(
				siteModel,
				"Alien_ArmoredDropPod_" .. tostring(siteIdx),
				Vector3.new(4.4, 5.2, 4.4),
				dropPodCF,
				Color3.fromRGB(44, 50, 62),
				Enum.Material.Metal
			)
			dropPodPart.Shape = Enum.PartType.Ball
		end
		dropPodPart.CanCollide = false
		dropPodPart.CanQuery = false
		dropPodPart.CanTouch = false
		dropPodPart.CastShadow = true

		-- 4) 3 Prop_EmergencyPoliceBarricade Cordons forming an emergency quarantine arc around the crash crater
		for cordonIdx, cordonAngDeg in ipairs({ -112, 8, 128 }) do
			local angRad = math.rad(cordonAngDeg)
			local cordonR = 7.45
			local bx = chosen.Pos.X + math.cos(angRad) * cordonR
			local bz = chosen.Pos.Z + math.sin(angRad) * cordonR
			local bGroundY = sampleShelterGroundY(bx, bz, zonesFolder, groundY)
			local cordonCenter = Vector3.new(bx, bGroundY + cordonBarSize.Y * 0.5, bz)
			local outwardTarget = Vector3.new(bx + math.cos(angRad) * 4.0, cordonCenter.Y, bz + math.sin(angRad) * 4.0)
			local cordonCF = CFrame.lookAt(cordonCenter, outwardTarget)
			local cordonPart: BasePart
			if policeBarricadeTemplate then
				cordonPart = spawnStaticMeshShell(
					policeBarricadeTemplate,
					siteModel,
					string.format("Prop_EmergencyPoliceBarricade_%d_%d", siteIdx, cordonIdx),
					cordonBarSize,
					cordonCF
				)
			else
				cordonPart = makeAnchoredPart(
					siteModel,
					string.format("Prop_EmergencyPoliceBarricade_%d_%d", siteIdx, cordonIdx),
					cordonBarSize,
					cordonCF,
					Color3.fromRGB(38, 62, 108),
					Enum.Material.Metal
				)
			end
			cordonPart.CanCollide = false
			cordonPart.CanQuery = false
			cordonPart.CanTouch = false
			cordonPart.CastShadow = false
		end

		-- 5) Flickering Molten Orange PointLight + Rising Dark Smoke & Glowing Ember Sparks
		local emberLight = Instance.new("PointLight")
		emberLight.Name = "AlienCraterEmberLight"
		emberLight.Color = Color3.fromRGB(255, 124, 34)
		emberLight.Brightness = 1.95
		emberLight.Range = 20
		emberLight.Shadows = false
		emberLight.Parent = dropPodPart
		table.insert(flickeringCrashLights, {
			Light = emberLight,
			BaseBrightness = 1.95,
			PhaseOffset = siteIdx * 1.73,
		})

		local smoke = Instance.new("ParticleEmitter")
		smoke.Name = "AlienCraterSmoke"
		smoke.Rate = 6
		smoke.Lifetime = NumberRange.new(2.5, 4.0)
		smoke.Speed = NumberRange.new(1.4, 2.8)
		smoke.SpreadAngle = Vector2.new(20, 20)
		smoke.Acceleration = Vector3.new(0, 0.65, 0)
		smoke.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(78, 52, 36)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(40, 42, 48)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(22, 24, 28)),
		})
		smoke.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1.2),
			NumberSequenceKeypoint.new(0.5, 2.6),
			NumberSequenceKeypoint.new(1, 4.1),
		})
		smoke.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.44),
			NumberSequenceKeypoint.new(0.55, 0.65),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		smoke.RotSpeed = NumberRange.new(-24, 24)
		smoke.Rotation = NumberRange.new(0, 360)
		smoke.LightInfluence = 0.55
		smoke.Parent = dropPodPart

		local embers = Instance.new("ParticleEmitter")
		embers.Name = "AlienDropPodEmbers"
		embers.Rate = 7
		embers.Lifetime = NumberRange.new(1.1, 2.1)
		embers.Speed = NumberRange.new(2.2, 4.6)
		embers.SpreadAngle = Vector2.new(34, 34)
		embers.Acceleration = Vector3.new(0, 1.2, 0)
		embers.LightEmission = 1.0
		embers.Color = ColorSequence.new(Color3.fromRGB(255, 210, 88), Color3.fromRGB(255, 92, 22))
		embers.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.22),
			NumberSequenceKeypoint.new(1, 0.0),
		})
		embers.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.05),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		embers.Parent = craterPart
	end
end

local function buildAllViralToyAndCourtyardZones()
	local deadline = os.clock() + 25.0
	while Workspace:GetAttribute("LeoCityReady") ~= true and os.clock() < deadline do
		task.wait(0.15)
	end

	local old = Workspace:FindFirstChild("LeoCityViralZones")
	if old then
		old:Destroy()
	end
	table.clear(placedCenters)

	-- Build the 5 Cyan Safe Shelter Energy Domes & 4 HQ Defender Lobby Booths immediately (also reserves placedCenters!)
	buildAllSafeSheltersAndLobbyBooths()

	-- Also reserve Midtown Dealership Forecourt showcase pad bays so toy pits / courtyards never crowd them
	for _, hqReserve in ipairs({
		Vector3.new(-28, 0, -220),
		Vector3.new(28, 0, -220),
		Vector3.new(-44, 0, -238),
		Vector3.new(44, 0, -238),
	}) do
		table.insert(placedCenters, hqReserve)
	end

	-- Brief settle so District Demolition Towers finish claiming their spots first
	task.wait(0.25)

	local zonesFolder = Instance.new("Folder")
	zonesFolder.Name = "LeoCityViralZones"
	zonesFolder.Parent = Workspace

	-- 1) Physical 3D Mega Shredder Toy Pit
	buildMegaShredderPit(zonesFolder)

	-- 2) Off-Avenue Defender Gold Cache Courtyard (Tier 2 Breakable Gate) in Gold Bullion Vault Row
	buildTieredCourtyard(zonesFolder, {
		ModelName = "GoldBankCourtyard_Tier2",
		WorkspaceAttr = "GoldBankCourtyardPos",
		HeaderTitle = "DEFENDER GOLD CACHE",
		HeaderSubtitle = "TIER 2 GATE",
		GatePropType = "GoldBankGate",
		LootPropType = "GoldATM",
		RequiredTier = 2,
		GateCash = 140,
		GateChaos = 220,
		LootCash = 110,
		LootChaos = 180,
		WallColor = Color3.fromRGB(208, 202, 188),
		WallMaterial = Enum.Material.Limestone,
		TrimColor = Color3.fromRGB(242, 196, 64),
		BarColor = Color3.fromRGB(52, 48, 40),
		CoreColor = Color3.fromRGB(232, 182, 48),
		Candidates = {
			{ Pos = Vector3.new(180, 0.38, -48), YawDeg = 0 },    -- Federal Gold Reserve front plaza facing Z=-90 ave (-Z)
			{ Pos = Vector3.new(222, 0.38, -138), YawDeg = 180 }, -- Financial Vault Plaza facing Z=-90 ave (+Z)
			{ Pos = Vector3.new(140, 0.38, -138), YawDeg = 90 },  -- Financial west pocket facing X=90 ave (-X)
			{ Pos = Vector3.new(222, 0.38, -222), YawDeg = 0 },   -- Financial south pocket facing Z=-270 ave (-Z)
			{ Pos = Vector3.new(180, 0.38, 134), YawDeg = 0 },    -- Second Bank Plaza facing Z=90 ave (-Z)
		},
	})

	-- 3) Off-Avenue Alien Cyber Vault Courtyard (Tier 4 Breakable Gate) in Heavy Vault / Ironclad Harbor Zone
	buildTieredCourtyard(zonesFolder, {
		ModelName = "DiamondVaultCourtyard_Tier4",
		WorkspaceAttr = "DiamondVaultCourtyardPos",
		HeaderTitle = "ALIEN CYBER VAULT",
		HeaderSubtitle = "TIER 4 GATE",
		GatePropType = "DiamondVaultGate",
		LootPropType = "ReinforcedVaultSafe",
		RequiredTier = 4,
		GateCash = 380,
		GateChaos = 600,
		LootCash = 280,
		LootChaos = 450,
		WallColor = Color3.fromRGB(38, 44, 56),
		WallMaterial = Enum.Material.Slate,
		TrimColor = Color3.fromRGB(85, 225, 255),
		BarColor = Color3.fromRGB(58, 68, 84),
		CoreColor = Color3.fromRGB(115, 235, 255),
		Candidates = {
			{ Pos = Vector3.new(396, 0.38, 138), YawDeg = 0 },    -- District 5 East Harbor pocket facing Z=90 ave (-Z)
			{ Pos = Vector3.new(324, 0.38, 138), YawDeg = 90 },   -- East Harbor approach facing X=270 ave (-X)
			{ Pos = Vector3.new(322, 0.38, -138), YawDeg = 180 }, -- East Financial heavy lot facing Z=-90 ave (+Z)
			{ Pos = Vector3.new(224, 0.38, -224), YawDeg = 0 },   -- Outer Gold Vault heavy pocket facing Z=-270 ave (-Z)
			{ Pos = Vector3.new(180, 0.38, 134), YawDeg = 0 },    -- South Reserve heavy pocket facing Z=90 ave (-Z)
		},
	})

	-- 4) 4 Atmospheric 3D Alien_CrashPodCrater Invasion Battle-Dressing Sites at off-lane plaza/intersection edges
	buildAlienCrashPodCraters(zonesFolder)

	print("[ViralRetentionAndZonesService] Built 5 Fortified Safe House Mini-Lobbies (20 Indoor Prep Stations), Mega Shredder Pit, Tiered Courtyards & 4 Alien Crash Craters.")
end

buildSkyCommandLobbyBase()
task.spawn(buildAllViralToyAndCourtyardZones)

--------------------------------------------------------------------------------
-- Crusher Roller + Booth Weapon Spin + 0.4s Safe Shelter Loop + Telemetry
--------------------------------------------------------------------------------
local function triggerShelterVictoryCheer(durationSec: number?)
	shelterCheerBoostUntil = math.max(shelterCheerBoostUntil, os.clock() + (durationSec or 5.5))
end

Workspace.AttributeChanged:Connect(function(attrName: string)
	if attrName == "ActiveAlienWave" then
		local nextWave = tonumber(Workspace:GetAttribute("ActiveAlienWave")) or 1
		if nextWave ~= lastObservedAlienWave then
			lastObservedAlienWave = nextWave
			triggerShelterVictoryCheer(5.5)
		end
	elseif attrName == "Wave10VictoryCleared" then
		if Workspace:GetAttribute("Wave10VictoryCleared") == true then
			triggerShelterVictoryCheer(10.0)
		end
	elseif string.sub(attrName, 1, 17) == "LiberatedChapter_" then
		if Workspace:GetAttribute(attrName) == true then
			triggerShelterVictoryCheer(6.0)
		end
	end
end)

local function poseShelterSurvivorCitizen(cEntry: CheeringShelterCitizen, clockSec: number, isVictoryCheering: boolean)
	local rig = cEntry.Rig
	if not (rig and rig.Model and rig.Model.Parent and rig.Root) then
		return
	end

	if isVictoryCheering then
		local cheerPhase = clockSec * 3.6 + cEntry.PhaseOffset
		pcall(NPCAppearanceFactory.SetWavePose, rig, cheerPhase)
		local hop = math.abs(math.sin(clockSec * 5.0 + cEntry.PhaseOffset)) * 0.20
		rig.Root.CFrame = cEntry.BaseRootCF * CFrame.new(0, hop, 0)
		return
	end

	local s = tonumber(rig.Scale) or 1.0
	local armLen = tonumber(rig.ArmLength) or (1.80 * s)
	local legLen = tonumber(rig.LegLength) or (1.90 * s)
	local leftShoulder: CFrame = rig.LeftShoulderC0 or (rig.LeftArmRestC0 * CFrame.new(0, armLen * 0.5, 0))
	local rightShoulder: CFrame = rig.RightShoulderC0 or (rig.RightArmRestC0 * CFrame.new(0, armLen * 0.5, 0))
	local leftHip: CFrame = rig.LeftHipC0 or (rig.LeftLegRestC0 * CFrame.new(0, legLen * 0.5, 0))
	local rightHip: CFrame = rig.RightHipC0 or (rig.RightLegRestC0 * CFrame.new(0, legLen * 0.5, 0))
	local phase = clockSec * 2.2 + cEntry.PhaseOffset

	local function limbC0(jointCF: CFrame, len: number, pitchDeg: number, yawDeg: number, rollDeg: number): CFrame
		return jointCF
			* CFrame.Angles(math.rad(pitchDeg), math.rad(yawDeg), math.rad(rollDeg))
			* CFrame.new(0, -len * 0.5, 0)
	end

	if rig.LeftArmWeld and rig.RightArmWeld and rig.LeftLegWeld and rig.RightLegWeld then
		if cEntry.ActionMode == "MedicComfort" then
			local tend = math.sin(phase) * 14
			rig.RightArmWeld.C0 = limbC0(rightShoulder, armLen, 72 + tend, 0, 10)
			rig.LeftArmWeld.C0 = limbC0(leftShoulder, armLen, 26 - tend * 0.35, 0, -6)
			rig.Root.CFrame = cEntry.BaseRootCF * CFrame.Angles(0, math.sin(phase * 0.6) * 0.06, 0)
		elseif cEntry.ActionMode == "ParentComfort" then
			local sway = math.sin(phase * 1.1) * 16
			rig.LeftArmWeld.C0 = limbC0(leftShoulder, armLen, 128 + sway * 0.5, 0, -16 + sway * 0.6)
			rig.RightArmWeld.C0 = limbC0(rightShoulder, armLen, 58 + math.sin(phase) * 9, 0, 12)
			rig.Root.CFrame = cEntry.BaseRootCF * CFrame.Angles(0, math.sin(phase * 0.55) * 0.05, 0)
		elseif cEntry.ActionMode == "OfficerGuard" then
			local scan = math.sin(clockSec * 0.95 + cEntry.PhaseOffset)
			local signal = math.sin(phase * 0.9) * 12
			rig.RightArmWeld.C0 = limbC0(rightShoulder, armLen, 94 + signal, 0, 12)
			rig.LeftArmWeld.C0 = limbC0(leftShoulder, armLen, 18, 0, -8)
			rig.Root.CFrame = cEntry.BaseRootCF * CFrame.Angles(0, scan * 0.14, 0)
		else
			-- KidWave: upbeat friendly wave beside parent & medic
			local wave = math.sin(phase * 1.45) * 24
			rig.RightArmWeld.C0 = limbC0(rightShoulder, armLen, 146 - wave * 0.35, 0, 18 - wave * 0.65)
			rig.LeftArmWeld.C0 = limbC0(leftShoulder, armLen, 34 + wave * 0.25, 0, -10)
			rig.Root.CFrame = cEntry.BaseRootCF
		end
		rig.LeftLegWeld.C0 = limbC0(leftHip, legLen, 0, 0, 0)
		rig.RightLegWeld.C0 = limbC0(rightHip, legLen, 0, 0, 0)
	else
		pcall(NPCAppearanceFactory.SetWavePose, rig, phase)
	end
end

local rollerSpinAngle = 0
local boothWeaponClock = 0
local skyLobbyAnimClock = 0
local skyLobbyAnimAccum = 0
local cityDecorAnimAccum = 0
local citizenWaveAccum = 0
local DECOR_ANIM_INTERVAL = 0.05 -- Smooth ~20 Hz replication cap when occupied; 0 Hz sleep when unoccupied!

RunService.Heartbeat:Connect(function(dt: number)
	local anyInLobby = false
	local anyInCity = false
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr:GetAttribute("InCommandLobby") == true then
			anyInLobby = true
		else
			anyInCity = true
		end
		if anyInLobby and anyInCity then
			break
		end
	end

	-- A) Sky Command Lobby Decorative Props: Sleep completely (0 replication updates!) when 0 players are in lobby!
	if anyInLobby then
		skyLobbyAnimAccum += dt
		if skyLobbyAnimAccum >= DECOR_ANIM_INTERVAL then
			local stepDt = math.min(skyLobbyAnimAccum, 0.15)
			skyLobbyAnimAccum = 0
			skyLobbyAnimClock += stepDt

			for _, entry in ipairs(skySpinningBoothItems) do
				local bob = math.sin(skyLobbyAnimClock * 2.0 + entry.PhaseOffset) * 0.14
				local spin = skyLobbyAnimClock * 1.15 + entry.PhaseOffset
				local pivotCF = entry.BaseCF * CFrame.new(0, bob, 0) * CFrame.Angles(0, spin, entry.TiltZRad)
				for _, sub in ipairs(entry.Parts) do
					if sub.Part and sub.Part.Parent then
						sub.Part.CFrame = pivotCF * sub.RelOffset
					end
				end
			end

			if #skyHoloThreatSpinParts > 0 then
				local holoBob = math.sin(skyLobbyAnimClock * 1.8) * 0.08
				local holoYaw = skyLobbyAnimClock * 0.72
				local holoPivot = skyHoloThreatBaseCF * CFrame.new(0, holoBob, 0) * CFrame.Angles(0, holoYaw, 0)
				for _, sub in ipairs(skyHoloThreatSpinParts) do
					if sub.Part and sub.Part.Parent then
						sub.Part.CFrame = holoPivot * sub.RelOffset
					end
				end
			end

			local skyRingPulseAlpha = 0.24 + (math.sin(skyLobbyAnimClock * 2.6) * 0.5 + 0.5) * 0.12
			for _, shopPad in ipairs(skyShopBoothPads) do
				if shopPad.NeonRing and shopPad.NeonRing.Parent then
					shopPad.NeonRing.Transparency = skyRingPulseAlpha
				end
			end

			local guidePulseAlpha = 0.18 + (math.sin(skyLobbyAnimClock * 2.2) * 0.5 + 0.5) * 0.12
			for _, gPart in ipairs(skyFloorGuidePulseParts) do
				if gPart and gPart.Parent then
					gPart.Transparency = guidePulseAlpha
				end
			end

			for _, sqBooth in ipairs(activeSquadBooths) do
				local isOcc = (#sqBooth.Occupants > 0) and (sqBooth.State ~= "Idle")
				local sqAlpha = if isOcc
					then (0.12 + (math.sin(skyLobbyAnimClock * 5.0) * 0.5 + 0.5) * 0.14)
					else 0.34
				for _, strip in ipairs(sqBooth.PerimeterStrips) do
					if strip and strip.Parent then
						strip.Transparency = sqAlpha
					end
				end
				-- Stepped inward chase pulse across the 3 approach floor chevrons (8.4 -> 6.9 -> 5.4)
				local chasePhase = (skyLobbyAnimClock * (if isOcc then 4.8 else 2.8)) % 3.0
				for stepIdx, chevParts in ipairs(sqBooth.ApproachChevrons) do
					local dist = math.abs(chasePhase - (stepIdx - 0.5))
					if dist > 1.5 then
						dist = 3.0 - dist
					end
					local waveGlow = math.clamp(1.0 - dist, 0.0, 1.0)
					local chevTrans = if isOcc
						then (0.04 + (1.0 - waveGlow) * 0.14)
						else (0.10 + (1.0 - waveGlow) * 0.32)
					for _, cp in ipairs(chevParts) do
						if cp and cp.Parent then
							cp.Transparency = chevTrans
						end
					end
				end
			end
		end
	else
		skyLobbyAnimAccum = DECOR_ANIM_INTERVAL
	end

	-- B) Ground Leo's City Decorative Props (Shredder Rollers, Ground HQ Booths, Crater Lights & Shelter Citizens):
	--    Sleep when 0 players are deployed in the city; step at ~20 Hz when occupied!
	if anyInCity then
		cityDecorAnimAccum += dt
		citizenWaveAccum += dt
		if cityDecorAnimAccum >= DECOR_ANIM_INTERVAL then
			local cityStepDt = math.min(cityDecorAnimAccum, 0.15)
			cityDecorAnimAccum = 0
			boothWeaponClock += cityStepDt
			rollerSpinAngle = (rollerSpinAngle + cityStepDt * 3.4) % (math.pi * 2)

			local rL = rollerLeftPart
			local rR = rollerRightPart
			if rL and rL.Parent then
				rL.CFrame = rollerLeftBaseCF * CFrame.Angles(rollerSpinAngle, 0, 0)
			end
			if rR and rR.Parent then
				rR.CFrame = rollerRightBaseCF * CFrame.Angles(-rollerSpinAngle, 0, 0)
			end
			for _, entry in ipairs(spinningBoothWeapons) do
				local bob = math.sin(boothWeaponClock * 2.0 + entry.PhaseOffset) * 0.14
				local spin = boothWeaponClock * 1.15 + entry.PhaseOffset
				local pivotCF = entry.BaseCF * CFrame.new(0, bob, 0) * CFrame.Angles(0, spin, entry.TiltZRad)
				for _, sub in ipairs(entry.Parts) do
					if sub.Part and sub.Part.Parent then
						sub.Part.CFrame = pivotCF * sub.RelOffset
					end
				end
			end
			for _, fl in ipairs(flickeringCrashLights) do
				if fl.Light and fl.Light.Parent then
					local waveA = math.sin(boothWeaponClock * 7.4 + fl.PhaseOffset) * 0.42
					local waveB = math.sin(boothWeaponClock * 17.3 + fl.PhaseOffset * 2.1) * 0.24
					fl.Light.Brightness = math.max(0.75, fl.BaseBrightness + waveA + waveB)
				end
			end
			local ringPulseAlpha = 0.26 + (math.sin(boothWeaponClock * 2.6) * 0.5 + 0.5) * 0.12
			for _, shopPad in ipairs(activeShopBoothPads) do
				if shopPad.GroundY < 200.0 and shopPad.NeonRing and shopPad.NeonRing.Parent then
					shopPad.NeonRing.Transparency = ringPulseAlpha
				end
			end
		end
		if citizenWaveAccum >= 0.06 then
			citizenWaveAccum = 0
			local isCheering = (os.clock() < shelterCheerBoostUntil)
				or (Workspace:GetAttribute("Wave10VictoryCleared") == true)
			for _, cEntry in ipairs(cheeringShelterCitizens) do
				poseShelterSurvivorCitizen(cEntry, boothWeaponClock, isCheering)
			end
		end
	else
		cityDecorAnimAccum = DECOR_ANIM_INTERVAL
	end
end)

type PlayerShelterTrack = {
	Inside: boolean,
	ShelterName: string,
	SquadCount: number,
}

local playerShelterStates: { [number]: PlayerShelterTrack } = {}

local function findActivePlayerVehicle(player: Player): Model?
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if hum and hum.SeatPart then
		local seatedVeh = hum.SeatPart:FindFirstAncestorOfClass("Model")
		if seatedVeh and seatedVeh ~= char then
			return seatedVeh
		end
	end
	for _, folderName in ipairs({ "Vehicles", "PlayerVehicles" }) do
		local vf = Workspace:FindFirstChild(folderName)
		if vf then
			local prefix = player.Name .. "_"
			for _, child in ipairs(vf:GetChildren()) do
				if child:IsA("Model") then
					if tonumber(child:GetAttribute("OwnerUserId")) == player.UserId
						or string.sub(child.Name, 1, #prefix) == prefix
					then
						return child
					end
				end
			end
		end
	end
	return nil
end

local function getPlayerWorldPosition(player: Player, veh: Model?): Vector3?
	local char = player.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if hrp and hrp:IsA("BasePart") then
		return hrp.Position
	end
	if veh then
		if veh.PrimaryPart then
			return veh.PrimaryPart.Position
		end
		return veh:GetPivot().Position
	end
	return nil
end

local function unseatPlayerCleanly(player: Player)
	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	if hum and (hum.Sit or hum.SeatPart ~= nil) then
		local seatPart = hum.SeatPart
		if seatPart then
			for _, child in ipairs(seatPart:GetChildren()) do
				if child.Name == "SeatWeld" and (child:IsA("JointInstance") or child:IsA("WeldConstraint")) then
					child:Destroy()
				end
			end
		end
		if char then
			for _, desc in ipairs(char:GetDescendants()) do
				if desc.Name == "SeatWeld" and (desc:IsA("JointInstance") or desc:IsA("WeldConstraint")) then
					desc:Destroy()
				end
			end
		end
		hum.Sit = false
	end
	player:SetAttribute("InVehicle", false)
	player:SetAttribute("IsDriving", false)
end

local function parkPlayerVehicleAtCFrame(player: Player, carParkCF: CFrame)
	local evacHook = ServerScriptService:FindFirstChild("EvacuateVehicleToSafeShelter")
	if evacHook and evacHook:IsA("BindableEvent") then
		evacHook:Fire(player, carParkCF)
		return
	end
	local spawnVehEvent = ServerStorage:FindFirstChild("SpawnPlayerVehicleEvent")
	if spawnVehEvent and spawnVehEvent:IsA("BindableEvent") then
		spawnVehEvent:Fire(player, nil, carParkCF, false)
		return
	end
	local existingVeh = findActivePlayerVehicle(player)
	if existingVeh and existingVeh.Parent then
		for _, desc in ipairs(existingVeh:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.AssemblyLinearVelocity = Vector3.zero
				desc.AssemblyAngularVelocity = Vector3.zero
			end
		end
		local maxHp = math.max(1, tonumber(existingVeh:GetAttribute("MaxHealth")) or 100)
		existingVeh:SetAttribute("Health", maxHp)
		existingVeh:SetAttribute("VehicleHealth", maxHp)
		existingVeh:PivotTo(carParkCF)
	end
end

local function resolveLobbyOnFootSpawnCFrame(player: Player, character: Model?): CFrame
	if player:GetAttribute("HangarWalkMode") ~= true then
		return CFrame.lookAt(
			Vector3.new(155.2, 323.55, 441.2),
			Vector3.new(160.0, 323.55, 456.0)
		)
	end
	local candidateXs = { 0.0, -5.0, 5.0, -10.0, 10.0 }
	local chosenX = candidateXs[1]
	local foundClear = false
	for _, cx in ipairs(candidateXs) do
		local crowded = false
		for _, other in ipairs(Players:GetPlayers()) do
			if other ~= player and other.Character and other.Character ~= character then
				local oHrp = other.Character:FindFirstChild("HumanoidRootPart")
				if oHrp and oHrp:IsA("BasePart") and oHrp.Position.Y > 240.0 then
					local dx = oHrp.Position.X - cx
					local dz = oHrp.Position.Z - SKY_LOBBY_SPAWN_Z
					if (dx * dx + dz * dz) < 5.5 then
						crowded = true
						break
					end
				end
			end
		end
		if not crowded then
			chosenX = cx
			foundClear = true
			break
		end
	end
	if not foundClear then
		chosenX = candidateXs[(math.abs(player.UserId) % #candidateXs) + 1]
	end
	return CFrame.lookAt(
		Vector3.new(chosenX, 323.55, 480.0),
		Vector3.new(chosenX, 323.55, 380.5)
	)
end

local function resolveLobbySideBayVehicleCFrame(player: Player): CFrame
	local slotIdx = (math.abs(player.UserId) % 3)
	local parkPos = Vector3.new(13.5, 2.6, 42.0 + slotIdx * 11.0)
	return CFrame.lookAt(parkPos, parkPos + Vector3.new(0, 0, -30.0))
end

local function resetPlayerSquadBoothAttributes(player: Player)
	if (tonumber(player:GetAttribute("InSquadBoothId")) or 0) ~= 0 then
		player:SetAttribute("InSquadBoothId", 0)
	end
	if tostring(player:GetAttribute("SquadBoothState") or "") ~= "" then
		player:SetAttribute("SquadBoothState", "")
	end
	if player:GetAttribute("SquadBoothIsLeader") == true then
		player:SetAttribute("SquadBoothIsLeader", false)
	end
	if (tonumber(player:GetAttribute("SquadBoothMaxPlayers")) or 0) ~= 0 then
		player:SetAttribute("SquadBoothMaxPlayers", 0)
	end
	if (tonumber(player:GetAttribute("SquadBoothCurrentPlayers")) or 0) ~= 0 then
		player:SetAttribute("SquadBoothCurrentPlayers", 0)
	end
	if (tonumber(player:GetAttribute("SquadBoothCountdown")) or -1) ~= -1 then
		player:SetAttribute("SquadBoothCountdown", -1)
	end
	if (tonumber(player:GetAttribute("SquadBoothCount")) or 0) ~= 0 then
		player:SetAttribute("SquadBoothCount", 0)
	end
	if (tonumber(player:GetAttribute("SquadBoothMax")) or 4) ~= 4 then
		player:SetAttribute("SquadBoothMax", 4)
	end
end

local function resetSquadBoothRuntimeToIdle(booth: SquadMatchmakingBoothRuntime)
	table.clear(booth.Occupants)
	booth.State = "Idle"
	booth.HostUserId = 0
	booth.MaxPlayers = 0
	booth.ConfiguringElapsed = 0
	booth.CountdownRemaining = -1
	booth.LastCount = 0
	booth.FullFlashUntil = 0
end

local function syncBoothOccupantAttributes(booth: SquadMatchmakingBoothRuntime)
	local count = #booth.Occupants
	if count == 0 then
		booth.State = "Idle"
		booth.HostUserId = 0
		booth.MaxPlayers = 0
		booth.ConfiguringElapsed = 0
		booth.CountdownRemaining = -1
		booth.LastCount = 0
		return
	end

	-- Ensure HostUserId points to an active occupant; promote next occupant if Host left!
	local hostFound = false
	for _, occ in ipairs(booth.Occupants) do
		if occ and occ.Parent == Players and occ.UserId == booth.HostUserId then
			hostFound = true
			break
		end
	end
	if not hostFound then
		local firstOcc = booth.Occupants[1]
		booth.HostUserId = if firstOcc then firstOcc.UserId else 0
	end

	if booth.State == "Idle" then
		booth.State = "Configuring"
		booth.MaxPlayers = 0
		booth.ConfiguringElapsed = 0
		booth.CountdownRemaining = -1
	end

	local bState = booth.State
	local maxP = if bState == "Countdown" then math.clamp(booth.MaxPlayers, 1, 4) else 0
	local legacyMax = if maxP > 0 then maxP else 4
	local cdVal = if bState == "Countdown"
		then math.max(1, math.ceil(math.max(0, booth.CountdownRemaining)))
		else -1

	for _, occ in ipairs(booth.Occupants) do
		if occ and occ.Parent == Players then
			local isLeader = (occ.UserId == booth.HostUserId)
			if occ:GetAttribute("InSquadBoothId") ~= booth.BoothIndex then
				occ:SetAttribute("InSquadBoothId", booth.BoothIndex)
			end
			if occ:GetAttribute("SquadBoothIsLeader") ~= isLeader then
				occ:SetAttribute("SquadBoothIsLeader", isLeader)
			end
			if occ:GetAttribute("SquadBoothState") ~= bState then
				occ:SetAttribute("SquadBoothState", bState)
			end
			if occ:GetAttribute("SquadBoothMaxPlayers") ~= maxP then
				occ:SetAttribute("SquadBoothMaxPlayers", maxP)
			end
			if occ:GetAttribute("SquadBoothCurrentPlayers") ~= count then
				occ:SetAttribute("SquadBoothCurrentPlayers", count)
			end
			if occ:GetAttribute("SquadBoothCountdown") ~= cdVal then
				occ:SetAttribute("SquadBoothCountdown", cdVal)
			end
			if occ:GetAttribute("SquadBoothCount") ~= count then
				occ:SetAttribute("SquadBoothCount", count)
			end
			if occ:GetAttribute("SquadBoothMax") ~= legacyMax then
				occ:SetAttribute("SquadBoothMax", legacyMax)
			end
		end
	end
end

local function teleportPlayerOutsideSquadBooth(
	player: Player,
	booth: SquadMatchmakingBoothRuntime,
	outDistance: number,
	keepCurrentFacing: boolean
)
	local char = player.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if not (char and hrp and hrp:IsA("BasePart")) then
		return
	end
	if hrp.Position.Y < 240.0 then
		return
	end

	unseatPlayerCleanly(player)

	local targetPos: Vector3
	if not keepCurrentFacing then
		local dist = math.max(8.4, outDistance)
		targetPos = Vector3.new(
			math.clamp(booth.Center.X, -88.0, 88.0),
			booth.GroundY + 3.15,
			math.clamp(booth.Center.Z + dist, 372.0, 508.0)
		)
		char:PivotTo(CFrame.lookAt(targetPos, targetPos + Vector3.new(0, 0, 24.0)))
	else
		local dx = hrp.Position.X - booth.Center.X
		local dz = hrp.Position.Z - booth.Center.Z
		if math.abs(dx) > math.abs(dz) * 1.35 then
			local outX = booth.Center.X + (if dx >= 0 then 8.6 else -8.6)
			targetPos = Vector3.new(
				math.clamp(outX, -88.0, 88.0),
				booth.GroundY + 3.15,
				math.clamp(hrp.Position.Z, 371.0, 508.0)
			)
		else
			targetPos = Vector3.new(
				math.clamp(hrp.Position.X, -88.0, 88.0),
				booth.GroundY + 3.15,
				math.clamp(booth.Center.Z + math.max(8.4, outDistance), 372.0, 508.0)
			)
		end
		local rotOnly = hrp.CFrame - hrp.CFrame.Position
		char:PivotTo(CFrame.new(targetPos) * rotOnly)
	end

	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.AssemblyAngularVelocity = Vector3.zero
end

local function configureSquadBoothParty(booth: SquadMatchmakingBoothRuntime, rawChosenMax: number)
	local occCount = math.max(1, #booth.Occupants)
	local chosenMax = math.clamp(math.max(occCount, math.floor(rawChosenMax)), 1, 4)
	booth.MaxPlayers = chosenMax
	booth.State = "Countdown"
	booth.ConfiguringElapsed = 0

	if chosenMax == 1 then
		booth.CountdownRemaining = 5.0
	else
		booth.CountdownRemaining = 15.0
		if #booth.Occupants >= chosenMax then
			booth.CountdownRemaining = math.min(booth.CountdownRemaining, 4.0)
		end
	end
	booth.LastCount = #booth.Occupants
	syncBoothOccupantAttributes(booth)
	refreshSquadBoothVisuals(booth)
end

local function removePlayerFromAllSquadBooths(player: Player)
	for _, booth in ipairs(activeSquadBooths) do
		local removedAny = false
		for idx = #booth.Occupants, 1, -1 do
			if booth.Occupants[idx] == player then
				table.remove(booth.Occupants, idx)
				removedAny = true
			end
		end
		if removedAny then
			if #booth.Occupants == 0 then
				resetSquadBoothRuntimeToIdle(booth)
			else
				syncBoothOccupantAttributes(booth)
			end
			refreshSquadBoothVisuals(booth)
		elseif #booth.Occupants == 0 and booth.State ~= "Idle" then
			resetSquadBoothRuntimeToIdle(booth)
			refreshSquadBoothVisuals(booth)
		end
	end
	if player and player.Parent == Players then
		resetPlayerSquadBoothAttributes(player)
	end
end
removePlayerFromAllSquadBoothsRef = removePlayerFromAllSquadBooths

local function buildCityDeployRaycastParams(sheltersFolder: Instance?): RaycastParams
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	local excludes: { Instance } = {}
	if sheltersFolder then
		table.insert(excludes, sheltersFolder)
	end
	local lobbyBase = Workspace:FindFirstChild("CommandLobbyBase")
	if lobbyBase then
		table.insert(excludes, lobbyBase)
	end
	local leoCommandLobby = Workspace:FindFirstChild("LeoCityCommandLobby")
	if leoCommandLobby then
		table.insert(excludes, leoCommandLobby)
	end
	for _, folderName in ipairs({
		"Vehicles",
		"PlayerVehicles",
		"TrafficVehicles",
		"LeoCityAI",
		"LeoCityMissions",
		"LeoCityEnemyPatrols",
		"AlienMonsters",
		"Aliens",
	}) do
		local f = Workspace:FindFirstChild(folderName)
		if f then
			table.insert(excludes, f)
		end
	end
	local leoCity = Workspace:FindFirstChild("LeoCity")
	if leoCity then
		for _, subName in ipairs({ "DestructibleProps", "InteractiveZones", "TrafficLights" }) do
			local sub = leoCity:FindFirstChild(subName)
			if sub then
				table.insert(excludes, sub)
			end
		end
	end
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then
			table.insert(excludes, p.Character)
		end
	end
	rp.FilterDescendantsInstances = excludes
	rp.IgnoreWater = true
	return rp
end

local function resolvePlayerDeployCFrames(
	plr: Player,
	memberIndex: number,
	sheltersFolder: Folder?,
	usedDeploySpots: { Vector3 }
): (CFrame, CFrame)
	local savedPos = plr:GetAttribute("SavedResumeWorldPos")
	if
		typeof(savedPos) == "Vector3"
		and savedPos.Y < 240.0
		and savedPos.Y > -5.0
		and math.abs(savedPos.X) <= 1680.0
		and math.abs(savedPos.Z) <= 1680.0
	then
		local rp = buildCityDeployRaycastParams(sheltersFolder)
		local resX = savedPos.X
		local resZ = savedPos.Z
		for _, prev in ipairs(usedDeploySpots) do
			local dx = resX - prev.X
			local dz = resZ - prev.Z
			if (dx * dx + dz * dz) < 4.0 then
				resX = math.clamp(resX + 2.8, -1680.0, 1680.0)
			end
		end

		local safeGroundY = 0.16
		local lowStartY = math.clamp(savedPos.Y + 4.5, 4.0, 22.0)
		local lowHit = Workspace:Raycast(
			Vector3.new(resX, lowStartY, resZ),
			Vector3.new(0, -(lowStartY + 6.0), 0),
			rp
		)
		if lowHit and lowHit.Position.Y >= -4.5 and lowHit.Position.Y <= (savedPos.Y + 3.5) then
			safeGroundY = lowHit.Position.Y
		else
			local hit = Workspace:Raycast(
				Vector3.new(resX, savedPos.Y + 35.0, resZ),
				Vector3.new(0, -90.0, 0),
				rp
			)
			if hit and hit.Position.Y >= -4.5 and hit.Position.Y <= math.max(10.0, savedPos.Y + 5.0) then
				safeGroundY = hit.Position.Y
			elseif sheltersFolder then
				safeGroundY = sampleShelterGroundY(resX, resZ, sheltersFolder, math.clamp(savedPos.Y - 3.0, 0.16, 24.0))
			else
				safeGroundY = math.clamp(savedPos.Y - 3.0, 0.16, 24.0)
			end
		end

		local standY = safeGroundY + 3.05
		local deployPos = Vector3.new(resX, standY, resZ)
		table.insert(usedDeploySpots, deployPos)

		local deployCF: CFrame
		local savedYaw = tonumber(plr:GetAttribute("SavedResumeYaw"))
		if savedYaw ~= nil then
			local yawRad = if math.abs(savedYaw) > (math.pi * 2 + 0.001) then math.rad(savedYaw) else savedYaw
			deployCF = CFrame.new(deployPos) * CFrame.Angles(0, yawRad, 0)
		else
			deployCF = CFrame.lookAt(deployPos, deployPos + Vector3.new(0, 0, -60.0))
		end

		local distFromHqSq = resX * resX + (resZ - 8.0) * (resZ - 8.0)
		if distFromHqSq > (38.0 * 38.0) then
			local candidateCarPos = (deployCF * CFrame.new(8.5, 0, -2.0)).Position
			local cx = math.clamp(candidateCarPos.X, -1675.0, 1675.0)
			local cz = math.clamp(candidateCarPos.Z, -1675.0, 1675.0)
			local carHit = Workspace:Raycast(Vector3.new(cx, safeGroundY + 25.0, cz), Vector3.new(0, -50.0, 0), rp)
			if carHit and math.abs(carHit.Position.Y - safeGroundY) <= 4.5 then
				local checkBoxCF = CFrame.new(cx, carHit.Position.Y + 3.0, cz)
				local boxParams = OverlapParams.new()
				boxParams.FilterType = Enum.RaycastFilterType.Exclude
				boxParams.FilterDescendantsInstances = rp.FilterDescendantsInstances
				local blockers = Workspace:GetPartBoundsInBox(checkBoxCF, Vector3.new(7.5, 4.5, 13.5), boxParams)
				local clearForCar = true
				for _, bp in ipairs(blockers) do
					if bp.CanCollide and bp.Transparency < 0.95 and not CollectionService:HasTag(bp, "Destructible") then
						clearForCar = false
						break
					end
				end
				if clearForCar then
					local carOrigin = Vector3.new(cx, carHit.Position.Y + 2.65, cz)
					local lookDir = Vector3.new(deployCF.LookVector.X, 0, deployCF.LookVector.Z)
					if lookDir.Magnitude < 0.05 then
						lookDir = Vector3.new(0, 0, -1)
					end
					return deployCF, CFrame.lookAt(carOrigin, carOrigin + lookDir.Unit * 30.0)
				end
			end
		end

		local hqCarPos = Vector3.new(13.5, 2.8, 4.0 - (memberIndex - 1) * 11.5)
		local hqCarCF = CFrame.lookAt(hqCarPos, hqCarPos + Vector3.new(0, 0, -30.0))
		return deployCF, hqCarCF
	end

	local deployX = -4.5 + (memberIndex - 1) * 3.0
	local deployZ = 8.0
	local groundY = if sheltersFolder
		then sampleShelterGroundY(deployX, deployZ, sheltersFolder, 0.16)
		else 0.16
	local standY = groundY + 3.05
	local deployPos = Vector3.new(deployX, standY, deployZ)
	table.insert(usedDeploySpots, deployPos)
	local deployCF = CFrame.lookAt(deployPos, Vector3.new(deployX, standY, -60.0))

	local carPos = Vector3.new(13.5, 2.8, 4.0 - (memberIndex - 1) * 11.5)
	local carParkCF = CFrame.lookAt(carPos, carPos + Vector3.new(0, 0, -30.0))
	return deployCF, carParkCF
end

local function deploySquadMembers(members: { Player }, boothIndex: number)
	if #members == 0 then
		return
	end
	nextSquadIdCounter += 1
	local squadId = string.format("Squad_%d_%d", math.max(1, boothIndex), nextSquadIdCounter)
	local rawShelters = Workspace:FindFirstChild("LeoCitySafeShelters")
	local sheltersFolder = if rawShelters and rawShelters:IsA("Folder") then rawShelters else nil
	local squadSize = #members
	local usedDeploySpots: { Vector3 } = {}

	for i, plr in ipairs(members) do
		if plr and plr.Parent == Players then
			playerActiveShopPad[plr.UserId] = nil
			leaveBoothGraceUntil[plr.UserId] = nil
			clientEnteredBoothHoldUntil[plr.UserId] = nil
			pcall(function()
				Remotes.OpenSpeedShop:FireClient(plr, false)
			end)

			if plr:GetAttribute("InsideAlienSpaceship") == true then
				plr:SetAttribute("InsideAlienSpaceship", false)
				plr:SetAttribute("SpaceshipEscapeStage", "")
			end
			local isFirstSessionDeploy = (plr:GetAttribute("HasDeployedOnce") ~= true)
			if isFirstSessionDeploy then
				plr:SetAttribute("StoryCutscenePlaying", true)
				local deployPlr = plr
				task.delay(16.0, function()
					if deployPlr and deployPlr.Parent == Players and deployPlr:GetAttribute("StoryCutscenePlaying") == true then
						deployPlr:SetAttribute("StoryCutscenePlaying", false)
					end
				end)
			end
			plr:SetAttribute("InCommandLobby", false)
			resetPlayerSquadBoothAttributes(plr)
			plr:SetAttribute("ActiveSquadId", squadId)
			plr:SetAttribute("SquadSize", squadSize)
			plr:SetAttribute("HasDeployedOnce", true)

			unseatPlayerCleanly(plr)

			local deployCF, carParkCF = resolvePlayerDeployCFrames(plr, i, sheltersFolder, usedDeploySpots)

			local char = plr.Character
			local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if char and hrp and hrp:IsA("BasePart") then
				char:PivotTo(deployCF)
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
			end

			parkPlayerVehicleAtCFrame(plr, carParkCF)

			NotificationRemote:FireClient(plr, {
				Title = string.format("SQUAD DEPLOYED (%d/4)", squadSize),
				Message = "SHOOT OR RAM THE ALIENS AHEAD!",
				Category = "Squad",
				Duration = 3.5,
			})
		end
	end
end

local function deploySquadBooth(boothIndex: number)
	local booth = activeSquadBooths[boothIndex]
	if not booth then
		return
	end
	local members: { Player } = {}
	for _, occ in ipairs(booth.Occupants) do
		if occ and occ.Parent == Players then
			table.insert(members, occ)
		end
	end
	resetSquadBoothRuntimeToIdle(booth)
	refreshSquadBoothVisuals(booth)

	if #members > 0 then
		deploySquadMembers(members, boothIndex)
	end
end
deploySquadBoothRef = deploySquadBooth

local function isPositionInsideSquadBooth(pos: Vector3, booth: SquadMatchmakingBoothRuntime): boolean
	local dz = pos.Z - booth.Center.Z
	return math.abs(pos.X - booth.Center.X) <= 7.25
		and dz >= -5.25
		and dz <= 6.50
		and math.abs(pos.Y - booth.GroundY) <= 9.0
end

local function isPositionWithinSquadBoothClientTolerance(pos: Vector3, booth: SquadMatchmakingBoothRuntime): boolean
	local dz = pos.Z - booth.Center.Z
	return math.abs(pos.X - booth.Center.X) <= 10.5
		and dz >= -7.5
		and dz <= 9.8
		and math.abs(pos.Y - booth.GroundY) <= 12.0
end

local function tryEnrollPlayerInSquadBooth(
	player: Player,
	booth: SquadMatchmakingBoothRuntime,
	allowClientTolerance: boolean
): boolean
	if player:GetAttribute("InCommandLobby") ~= true or player:GetAttribute("HangarWalkMode") ~= true then
		return false
	end
	local now = os.clock()
	if now < (leaveBoothGraceUntil[player.UserId] or 0) then
		return false
	end
	if playerActiveShopPad[player.UserId] ~= nil then
		return false
	end
	for _, existingBooth in ipairs(activeSquadBooths) do
		for _, occ in ipairs(existingBooth.Occupants) do
			if occ == player then
				return existingBooth == booth
			end
		end
	end

	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if not (hum and hum.Health > 0 and hrp and hrp:IsA("BasePart")) then
		return false
	end
	local inRange = isPositionInsideSquadBooth(hrp.Position, booth)
		or (allowClientTolerance and isPositionWithinSquadBoothClientTolerance(hrp.Position, booth))
	if not inRange then
		return false
	end

	local cap = if booth.State == "Countdown" and booth.MaxPlayers > 0
		then math.clamp(booth.MaxPlayers, 1, 4)
		elseif booth.State == "Configuring" and booth.MaxPlayers == 1 then 1
		else 4
	if #booth.Occupants < cap then
		local wasEmpty = (#booth.Occupants == 0) or (booth.State == "Idle")
		table.insert(booth.Occupants, player)
		if allowClientTolerance then
			clientEnteredBoothHoldUntil[player.UserId] = now + 0.65
		end
		if wasEmpty then
			booth.HostUserId = player.UserId
			booth.State = "Configuring"
			booth.MaxPlayers = 0
			booth.ConfiguringElapsed = 0
			booth.CountdownRemaining = -1
		elseif booth.State == "Countdown" and #booth.Occupants >= cap then
			booth.CountdownRemaining = math.min(booth.CountdownRemaining, 4.0)
		end
		syncBoothOccupantAttributes(booth)
		refreshSquadBoothVisuals(booth)
		return true
	else
		teleportPlayerOutsideSquadBooth(player, booth, 8.4, true)
		booth.FullFlashUntil = now + 2.4
		refreshSquadBoothVisuals(booth)
		if now >= (fullBoothNotifyUntil[player.UserId] or 0) then
			fullBoothNotifyUntil[player.UserId] = now + 2.2
			local fullCount = #booth.Occupants
			NotificationRemote:FireClient(player, {
				Title = string.format("POD FULL (%d/%d)", fullCount, cap),
				Message = string.format("POD FULL (%d/%d) - STEP INTO ANOTHER SQUAD POD!", fullCount, cap),
				Category = "Squad",
				Duration = 2.2,
			})
		end
		return false
	end
end

local function findPlayerActiveSquadBooth(player: Player): (number?, SquadMatchmakingBoothRuntime?)
	if player:GetAttribute("InCommandLobby") == true and player:GetAttribute("HangarWalkMode") ~= true then
		removePlayerFromAllSquadBooths(player)
		return nil, nil
	end
	for bIdx, booth in ipairs(activeSquadBooths) do
		for _, occ in ipairs(booth.Occupants) do
			if occ == player then
				return bIdx, booth
			end
		end
	end
	local char = player.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if hrp and hrp:IsA("BasePart") and os.clock() >= (leaveBoothGraceUntil[player.UserId] or 0) then
		for bIdx, booth in ipairs(activeSquadBooths) do
			if isPositionInsideSquadBooth(hrp.Position, booth) then
				if tryEnrollPlayerInSquadBooth(player, booth, false) then
					return bIdx, booth
				end
			end
		end
	end
	return nil, nil
end

local CANONICAL_SHOP_PAD_KEY: { [string]: string } = {
	Booth_Weapons = "Weapons",
	Weapons = "Weapons",
	SkyShopBooth_Weapons = "Weapons",
	Booth_Vests = "Vests",
	Vests = "Vests",
	SkyShopBooth_Vests = "Vests",
	Booth_Upgrades = "Upgrades",
	Upgrades = "Upgrades",
	SkyShopBooth_Upgrades = "Upgrades",
	Booth_Vehicles = "Vehicles",
	Vehicles = "Vehicles",
	SkyShopBooth_Vehicles = "Vehicles",
	Booth_VIP = "VIP",
	VIP = "VIP",
	SkyShopBooth_VIP = "VIP",
}

local function matchesRequestedShopPadTarget(pad: ShopBoothPadRecord, requestedTarget: string): boolean
	if requestedTarget == "" then
		return true
	end
	if pad.ModalTarget == requestedTarget or pad.Id == requestedTarget then
		return true
	end
	local reqCanon = CANONICAL_SHOP_PAD_KEY[requestedTarget]
	if reqCanon == nil then
		return false
	end
	local padCanon = CANONICAL_SHOP_PAD_KEY[pad.ModalTarget] or CANONICAL_SHOP_PAD_KEY[pad.Id]
	return padCanon == reqCanon
end

local function deploySquadBoothGroup(booth: SquadMatchmakingBoothRuntime)
	deploySquadBooth(booth.BoothIndex)
end

SquadDeployNowRemote.OnServerEvent:Connect(function(player: Player, actionOrBoothId: any, arg2: any, arg3: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or player.Parent ~= Players then
		return
	end

	-- Guaranteed 1-Press Instant Solo Deploy ("InstantSoloDeploy" / "InstantDeploy"): NEVER blocked by any booth state!
	if actionOrBoothId == "InstantSoloDeploy" or actionOrBoothId == "InstantDeploy" then
		local char = player.Character
		local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
		if
			player:GetAttribute("InCommandLobby") == true
			or (player:GetAttribute("HasDeployedOnce") ~= true)
			or (hrp ~= nil and hrp:IsA("BasePart") and hrp.Position.Y >= 240.0)
		then
			removePlayerFromAllSquadBooths(player)
			deploySquadMembers({ player }, 1)
		end
		return
	end

	-- A) Structured Squad Booth & Hangar Walk-Mode Actions ("SetHangarWalkMode", "EnterBooth", "TouchShopPad", "ConfigureBooth", "LeaveBooth", "StartNow", "DeployNow")
	if type(actionOrBoothId) == "string" and actionOrBoothId ~= "" then
		local action = actionOrBoothId

		if action == "SetHangarWalkMode" or action == "HangarWalkMode" or action == "ToggleHangarWalkMode" then
			local nextWalk = if action == "ToggleHangarWalkMode"
				then (player:GetAttribute("HangarWalkMode") ~= true)
				else (arg2 == true)
			player:SetAttribute("HangarWalkMode", nextWalk)
			return
		elseif action == "EnterBooth" then
			if #activeSquadBooths == 0 then
				return
			end
			local char = player.Character
			local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if player:GetAttribute("InCommandLobby") == true and hrp and hrp:IsA("BasePart") and math.abs(hrp.Position.X) <= 94.0 then
				if player:GetAttribute("HangarWalkMode") ~= true then
					player:SetAttribute("HangarWalkMode", true)
				end
			end
			if player:GetAttribute("HangarWalkMode") ~= true then
				return
			end
			local boothIdx = math.clamp(math.floor(tonumber(arg2) or 1), 1, #activeSquadBooths)
			local targetBooth = activeSquadBooths[boothIdx]
			if targetBooth then
				tryEnrollPlayerInSquadBooth(player, targetBooth, true)
			end
			return
		elseif action == "TouchShopPad" then
			if #activeShopBoothPads == 0 then
				return
			end
			local char = player.Character
			local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
			local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if not (hum and hum.Health > 0 and not hum.Sit and hum.SeatPart == nil and hrp and hrp:IsA("BasePart")) then
				return
			end
			local pos = hrp.Position
			local inLobby = (player:GetAttribute("InCommandLobby") == true)
			if inLobby and math.abs(pos.X) <= 94.0 and player:GetAttribute("HangarWalkMode") ~= true then
				player:SetAttribute("HangarWalkMode", true)
			end
			if inLobby and player:GetAttribute("HangarWalkMode") ~= true then
				return
			end
			local requestedTarget = if type(arg2) == "string" then arg2 else ""
			if requestedTarget ~= "" and CANONICAL_SHOP_PAD_KEY[requestedTarget] == nil then
				local matchedById = false
				for _, pad in ipairs(activeShopBoothPads) do
					if pad.Id == requestedTarget or pad.ModalTarget == requestedTarget then
						matchedById = true
						break
					end
				end
				if not matchedById then
					return
				end
			end
			local alreadyOpenedExactScopeLocally = (arg3 == true)

			for _, pad in ipairs(activeShopBoothPads) do
				if pad.GroundY > 200 and not inLobby then
					continue
				end
				if not matchesRequestedShopPadTarget(pad, requestedTarget) then
					continue
				end
				local dx = pos.X - pad.PadCenter.X
				local dz = pos.Z - pad.PadCenter.Z
				local distXZ = math.sqrt(dx * dx + dz * dz)
				local maxTouchDist = if pad.TriggerRadius then (pad.TriggerRadius + 1.45) else 8.2
				if distXZ <= maxTouchDist and math.abs(pos.Y - pad.GroundY) <= 11.0 then
					clientEnteredBoothHoldUntil[player.UserId] = nil
					removePlayerFromAllSquadBooths(player)
					playerActiveShopPad[player.UserId] = pad.ModalTarget
					if not (alreadyOpenedExactScopeLocally and requestedTarget == pad.ModalTarget) then
						Remotes.OpenSpeedShop:FireClient(player, pad.ModalTarget)
					end
					break
				end
			end
			return
		elseif action == "ConfigureBooth" then
			local char = player.Character
			local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if player:GetAttribute("InCommandLobby") == true and hrp and hrp:IsA("BasePart") and math.abs(hrp.Position.X) <= 94.0 then
				if player:GetAttribute("HangarWalkMode") ~= true then
					player:SetAttribute("HangarWalkMode", true)
				end
			end
			if player:GetAttribute("HangarWalkMode") ~= true then
				return
			end
			local bIdx, booth = findPlayerActiveSquadBooth(player)
			if not booth then
				local reqId = if arg3 ~= nil then math.floor(tonumber(arg2) or 0) else 0
				if reqId >= 1 and activeSquadBooths[reqId] then
					local targetBooth = activeSquadBooths[reqId]
					if tryEnrollPlayerInSquadBooth(player, targetBooth, true) then
						bIdx = reqId
						booth = targetBooth
					end
				else
					for candIdx, candBooth in ipairs(activeSquadBooths) do
						if tryEnrollPlayerInSquadBooth(player, candBooth, true) then
							bIdx = candIdx
							booth = candBooth
							break
						end
					end
				end
			end
			if booth and bIdx then
				if booth.HostUserId == 0 then
					booth.HostUserId = player.UserId
				end
				if booth.HostUserId == player.UserId then
					local rawChosen = if arg3 ~= nil then tonumber(arg3) else tonumber(arg2)
					configureSquadBoothParty(booth, rawChosen or 1)
				end
			end
			return
		elseif action == "LeaveBooth" then
			leaveBoothGraceUntil[player.UserId] = os.clock() + 1.05
			clientEnteredBoothHoldUntil[player.UserId] = nil
			local targetBooth: SquadMatchmakingBoothRuntime? = nil
			for _, booth in ipairs(activeSquadBooths) do
				for _, occ in ipairs(booth.Occupants) do
					if occ == player then
						targetBooth = booth
						break
					end
				end
				if targetBooth then
					break
				end
			end
			if not targetBooth then
				local reqId = math.floor(tonumber(arg2) or tonumber(player:GetAttribute("InSquadBoothId")) or 0)
				if reqId >= 1 and activeSquadBooths[reqId] then
					targetBooth = activeSquadBooths[reqId]
				end
			end
			removePlayerFromAllSquadBooths(player)
			if targetBooth and player:GetAttribute("HangarWalkMode") == true then
				teleportPlayerOutsideSquadBooth(player, targetBooth, 8.4, false)
			end
			return
		elseif action == "StartNow" or action == "DeployNow" then
			if player:GetAttribute("HangarWalkMode") == true then
				local bIdx, booth = findPlayerActiveSquadBooth(player)
				if booth and bIdx and #booth.Occupants >= 2 then
					if booth.HostUserId == 0 then
						booth.HostUserId = player.UserId
					end
					if booth.HostUserId == player.UserId then
						if booth.State == "Configuring" then
							configureSquadBoothParty(booth, #booth.Occupants)
						end
						deploySquadBoothGroup(booth)
						return
					end
				end
			end
			local reqId = math.max(1, math.floor(tonumber(arg2) or 1))
			local char = player.Character
			local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if
				player:GetAttribute("InCommandLobby") == true
				or (player:GetAttribute("HasDeployedOnce") ~= true)
				or (hrp ~= nil and hrp:IsA("BasePart") and hrp.Position.Y >= 240.0)
			then
				removePlayerFromAllSquadBooths(player)
				deploySquadMembers({ player }, reqId)
			end
			return
		else
			return
		end
	end

	-- B) Backwards Compatibility for Direct Numeric Booth Deploy Calls: SquadDeployNow:FireServer(1) / (boothId)
	if type(actionOrBoothId) == "number" then
		local reqIdx = math.clamp(math.floor(actionOrBoothId), 1, math.max(1, #activeSquadBooths))
		if player:GetAttribute("HangarWalkMode") == true then
			local curIdx, curBooth = findPlayerActiveSquadBooth(player)
			if curIdx and curBooth and #curBooth.Occupants >= 2 and (curBooth.HostUserId == 0 or curBooth.HostUserId == player.UserId) then
				if curBooth.State == "Configuring" then
					configureSquadBoothParty(curBooth, #curBooth.Occupants)
				end
				deploySquadBoothGroup(curBooth)
				return
			end
		end
		removePlayerFromAllSquadBooths(player)
		deploySquadMembers({ player }, reqIdx)
		return
	end

	-- C) Empty-Arg / PS5 Square ButtonX Fallback: ALWAYS deploys on the very first press!
	if player:GetAttribute("HangarWalkMode") == true then
		local bIdx, booth = findPlayerActiveSquadBooth(player)
		if booth and bIdx and #booth.Occupants >= 2 and (booth.HostUserId == 0 or booth.HostUserId == player.UserId) then
			if booth.State == "Configuring" then
				configureSquadBoothParty(booth, #booth.Occupants)
			end
			deploySquadBoothGroup(booth)
			return
		end
	end

	local char = player.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if
		player:GetAttribute("InCommandLobby") == true
		or (player:GetAttribute("HasDeployedOnce") ~= true)
		or (hrp ~= nil and hrp:IsA("BasePart") and hrp.Position.Y >= 240.0)
	then
		removePlayerFromAllSquadBooths(player)
		deploySquadMembers({ player }, 1)
	end
end)

ReturnToCommandLobbyRemote.OnServerEvent:Connect(function(player: Player)
	if typeof(player) ~= "Instance" or not player:IsA("Player") or player.Parent ~= Players then
		return
	end
	local now = os.clock()
	if now < (returnLobbyCooldownUntil[player.UserId] or 0) then
		return
	end
	returnLobbyCooldownUntil[player.UserId] = now + 0.55

	local wasInsideSpaceship = (player:GetAttribute("InsideAlienSpaceship") == true)
	if wasInsideSpaceship then
		player:SetAttribute("InsideAlienSpaceship", false)
		player:SetAttribute("SpaceshipEscapeStage", "")
	end

	local preChar = player.Character
	local preHrp = if preChar then preChar:FindFirstChild("HumanoidRootPart") else nil
	if
		not wasInsideSpaceship
		and player:GetAttribute("InCommandLobby") ~= true
		and preHrp
		and preHrp:IsA("BasePart")
		and preHrp.Position.Y < 240.0
		and preHrp.Position.Y > -5.0
		and math.abs(preHrp.Position.X) <= 1680.0
		and math.abs(preHrp.Position.Z) <= 1680.0
	then
		player:SetAttribute("SavedResumeWorldPos", preHrp.Position)
		local _, yawRad, _ = preHrp.CFrame:ToEulerAnglesYXZ()
		player:SetAttribute("SavedResumeYaw", yawRad)
	end

	clientEnteredBoothHoldUntil[player.UserId] = nil
	removePlayerFromAllSquadBooths(player)
	playerActiveShopPad[player.UserId] = nil
	pcall(function()
		Remotes.OpenSpeedShop:FireClient(player, false)
	end)

	unseatPlayerCleanly(player)

	player:SetAttribute("InCommandLobby", true)
	player:SetAttribute("HangarWalkMode", false)
	resetPlayerSquadBoothAttributes(player)

	local char = player.Character
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if hum and hum.Health > 0 then
		hum.Health = hum.MaxHealth
	end
	local maxDefShield = tonumber(player:GetAttribute("PlayerMaxShield") or player:GetAttribute("DefenderMaxShield")) or 0
	if maxDefShield > 0 then
		player:SetAttribute("DefenderShield", maxDefShield)
		player:SetAttribute("PlayerShield", maxDefShield)
	end
	local maxShield = tonumber(player:GetAttribute("MaxArmorShield") or player:GetAttribute("MaxShield")) or 0
	if maxShield > 0 then
		player:SetAttribute("ArmorShield", maxShield)
		if player:GetAttribute("Shield") ~= nil then
			player:SetAttribute("Shield", maxShield)
		end
	end

	if char and hrp and hrp:IsA("BasePart") then
		local lobbyCF = resolveLobbyOnFootSpawnCFrame(player, char)
		char:PivotTo(lobbyCF)
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
	end

	parkPlayerVehicleAtCFrame(player, resolveLobbySideBayVehicleCFrame(player))

	NotificationRemote:FireClient(player, {
		Title = "COMMAND LOBBY",
		Message = "STEP IN A SQUAD POD (1-4P) OR VISIT SHOP BOOTHS!",
		Category = "Squad",
		Duration = 3.0,
	})
end)

local function setupPlayer(player: Player)
	player:SetAttribute("PlaytimeSeconds", tonumber(player:GetAttribute("PlaytimeSeconds")) or 0)
	player:SetAttribute("ReadyGiftCount", 0)
	player:SetAttribute("NextGiftSecondsLeft", 0)
	player:SetAttribute("RebirthCount", 0)
	player:SetAttribute("RebirthMultiplier", 1)
	player:SetAttribute("ShredderCooldownRemaining", 0)
	player:SetAttribute("InCommandLobby", true)
	if player:GetAttribute("HangarWalkMode") == nil then
		player:SetAttribute("HangarWalkMode", false)
	end
	if player:GetAttribute("DailyRewardDay") == nil then
		player:SetAttribute("DailyRewardDay", 1)
	end
	if player:GetAttribute("DailyRewardClaimedSession") == nil then
		player:SetAttribute("DailyRewardClaimedSession", false)
	end
	if player:GetAttribute("FreeGiftClaimed") == nil then
		player:SetAttribute("FreeGiftClaimed", false)
	end
	if player:GetAttribute("OwnedSupplyBoxes") == nil then
		player:SetAttribute("OwnedSupplyBoxes", 0)
	end
	player:SetAttribute("InSquadBoothId", 0)
	player:SetAttribute("SquadBoothState", "")
	player:SetAttribute("SquadBoothIsLeader", false)
	player:SetAttribute("SquadBoothMaxPlayers", 0)
	player:SetAttribute("SquadBoothCurrentPlayers", 0)
	player:SetAttribute("SquadBoothCountdown", -1)
	player:SetAttribute("SquadBoothCount", 0)
	player:SetAttribute("SquadBoothMax", 4)
	if player:GetAttribute("InsideSafeShelter") == nil then
		player:SetAttribute("InsideSafeShelter", false)
	end
	if player:GetAttribute("ActiveShelterName") == nil then
		player:SetAttribute("ActiveShelterName", "")
	end
	player:GetAttributeChangedSignal("ActiveAlienWave"):Connect(function()
		local pWave = tonumber(player:GetAttribute("ActiveAlienWave")) or 1
		if pWave > lastObservedAlienWave then
			lastObservedAlienWave = pWave
			triggerShelterVictoryCheer(5.5)
		end
	end)
	player:GetAttributeChangedSignal("HangarWalkMode"):Connect(function()
		if player:GetAttribute("InCommandLobby") ~= true then
			return
		end
		local walkMode = (player:GetAttribute("HangarWalkMode") == true)
		if not walkMode then
			clientEnteredBoothHoldUntil[player.UserId] = nil
			playerActiveShopPad[player.UserId] = nil
			removePlayerFromAllSquadBooths(player)
			local char = player.Character
			local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if char and hrp and hrp:IsA("BasePart") and hrp.Position.Y >= 240.0 and hrp.Position.X < 95.0 then
				char:PivotTo(resolveLobbyOnFootSpawnCFrame(player, char))
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
			end
		else
			local char = player.Character
			local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
			if char and hrp and hrp:IsA("BasePart") and hrp.Position.Y >= 240.0 and hrp.Position.X >= 95.0 then
				char:PivotTo(resolveLobbyOnFootSpawnCFrame(player, char))
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
			end
		end
	end)

	local function onLobbyCharacterSpawned(character: Model)
		local function ensureSkyLobbyPlacement(forcePivot: boolean)
			if player.Parent ~= Players or player.Character ~= character then
				return
			end
			local hum = character:FindFirstChildOfClass("Humanoid")
			local hrp = character:FindFirstChild("HumanoidRootPart")
			if not (hum and hum.Health > 0 and hrp and hrp:IsA("BasePart")) then
				return
			end
			local shouldBeInSkyLobby = (player:GetAttribute("HasDeployedOnce") ~= true)
				or (player:GetAttribute("InCommandLobby") == true)
			if shouldBeInSkyLobby then
				if player:GetAttribute("InCommandLobby") ~= true then
					player:SetAttribute("InCommandLobby", true)
				end
				unseatPlayerCleanly(player)
				local inMainSkyConcourse = (hrp.Position.Y >= 318.0)
					and (hrp.Position.Y <= 355.5)
					and (math.abs(hrp.Position.X) <= 91.8)
					and (hrp.Position.Z >= 367.5)
					and (hrp.Position.Z <= 512.0)
				local inHangarShowcaseBay = (hrp.Position.Y >= 318.0)
					and (hrp.Position.Y <= 358.5)
					and (hrp.Position.X >= 96.0)
					and (hrp.Position.X <= 224.0)
					and (hrp.Position.Z >= 384.0)
					and (hrp.Position.Z <= 496.0)
				local outsideSkyHangar = (not inMainSkyConcourse) and (not inHangarShowcaseBay)
				if forcePivot or outsideSkyHangar then
					local lobbyCF = resolveLobbyOnFootSpawnCFrame(player, character)
					character:PivotTo(lobbyCF)
					hrp.AssemblyLinearVelocity = Vector3.zero
					hrp.AssemblyAngularVelocity = Vector3.zero
				end
			else
				-- Already-deployed player respawning on ground HQ Plaza (Y < 100): keep InCommandLobby = false!
				if hrp.Position.Y < 100.0 and player:GetAttribute("InCommandLobby") == true then
					player:SetAttribute("InCommandLobby", false)
				end
				resetPlayerSquadBoothAttributes(player)
			end
		end

		task.defer(ensureSkyLobbyPlacement, true)
		task.delay(0.36, function()
			ensureSkyLobbyPlacement(false)
		end)
	end

	player.CharacterAdded:Connect(onLobbyCharacterSpawned)
	if player.Character then
		task.spawn(onLobbyCharacterSpawned, player.Character)
	end
end

Players.PlayerAdded:Connect(setupPlayer)
for _, p in ipairs(Players:GetPlayers()) do
	setupPlayer(p)
end

Players.PlayerRemoving:Connect(function(player: Player)
	local uid = player.UserId
	shredderCooldownUntil[uid] = nil
	shredderNotifyUntil[uid] = nil
	shreddingLock[uid] = nil
	playerShelterStates[uid] = nil
	playerActiveShopPad[uid] = nil
	fullBoothNotifyUntil[uid] = nil
	leaveBoothGraceUntil[uid] = nil
	clientEnteredBoothHoldUntil[uid] = nil
	returnLobbyCooldownUntil[uid] = nil
	removePlayerFromAllSquadBooths(player)
end)

-- Fast ~33 Hz (0.03s) Heartbeat Accumulator + Hardware .Touched Instant Evaluation for Squad Pods & Shop Booths
do
	local SHOP_PAD_TRIGGER_RADIUS = 5.35
	local SHOP_PAD_RELEASE_HYSTERESIS = 6.60
	local BOOTH_STEP_INTERVAL = 0.03

	local lastBoothEvalClock = os.clock()
	local boothHeartbeatAccum = 0.0
	local boothStepRunning = false

	local function stepSquadAndShopBooths(now: number, stepDt: number)
		if boothStepRunning then
			return
		end
		boothStepRunning = true

		local onlinePlayers = Players:GetPlayers()
		local assignedBoothByPlayer: { [Player]: number } = {}

		-- A. Walk-Up Shop Booth Ring Auto-Open Check FIRST (so stepping on a shop ring cancels any Squad Booth countdown!)
		if #activeShopBoothPads > 0 then
			for _, plr in ipairs(onlinePlayers) do
				local uid = plr.UserId
				local char = plr.Character
				local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
				local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
				if not (hum and hum.Health > 0 and not hum.Sit and hum.SeatPart == nil and hrp and hrp:IsA("BasePart")) then
					if hum and (hum.Sit or hum.SeatPart ~= nil) then
						playerActiveShopPad[uid] = nil
					end
					continue
				end

				local pos = hrp.Position
				local plrInLobby = (plr:GetAttribute("InCommandLobby") == true)
				if plrInLobby and plr:GetAttribute("HangarWalkMode") ~= true then
					playerActiveShopPad[uid] = nil
					continue
				end
				local curLatched = playerActiveShopPad[uid]
				local latchedDistXZ = math.huge

				if curLatched ~= nil then
					local stillNearLatched = false
					for _, pad in ipairs(activeShopBoothPads) do
						if pad.ModalTarget == curLatched and math.abs(pos.Y - pad.GroundY) <= 8.5 then
							local dx = pos.X - pad.PadCenter.X
							local dz = pos.Z - pad.PadCenter.Z
							local distXZ = math.sqrt(dx * dx + dz * dz)
							local relRadius = pad.ReleaseRadius or SHOP_PAD_RELEASE_HYSTERESIS
							if distXZ <= relRadius then
								stillNearLatched = true
								if distXZ < latchedDistXZ then
									latchedDistXZ = distXZ
								end
							end
						end
					end
					if not stillNearLatched then
						playerActiveShopPad[uid] = nil
						curLatched = nil
					else
						-- Allow instant switch if player walked directly onto a different closer shop pad
						for _, pad in ipairs(activeShopBoothPads) do
							if pad.GroundY > 200 and not plrInLobby then
								continue
							end
							if pad.ModalTarget ~= curLatched and math.abs(pos.Y - pad.GroundY) <= 8.0 then
								local dx = pos.X - pad.PadCenter.X
								local dz = pos.Z - pad.PadCenter.Z
								local distXZ = math.sqrt(dx * dx + dz * dz)
								local trigRadius = pad.TriggerRadius or SHOP_PAD_TRIGGER_RADIUS
								if distXZ <= trigRadius and (distXZ + 0.25) < latchedDistXZ then
									curLatched = nil
									playerActiveShopPad[uid] = nil
									break
								end
							end
						end
					end
				end

				if curLatched == nil then
					for _, pad in ipairs(activeShopBoothPads) do
						if pad.GroundY > 200 and not plrInLobby then
							continue
						end
						local dx = pos.X - pad.PadCenter.X
						local dz = pos.Z - pad.PadCenter.Z
						local distXZ = math.sqrt(dx * dx + dz * dz)
						local trigRadius = pad.TriggerRadius or SHOP_PAD_TRIGGER_RADIUS
						if distXZ <= trigRadius and math.abs(pos.Y - pad.GroundY) <= 8.0 then
							clientEnteredBoothHoldUntil[uid] = nil
							removePlayerFromAllSquadBooths(plr)
							playerActiveShopPad[uid] = pad.ModalTarget
							Remotes.OpenSpeedShop:FireClient(plr, pad.ModalTarget)
							break
						end
					end
				end
			end
		end

		-- B. 3 x 4-Player Squad Teleporter Pods inside Sky Command Lobby
		if #activeSquadBooths > 0 then
			-- 1) Keep existing occupants who are still alive, not browsing a shop pad, and inside their pod footprint
			for bIdx, booth in ipairs(activeSquadBooths) do
				local allowedCap = if booth.State == "Countdown" and booth.MaxPlayers > 0
					then math.clamp(booth.MaxPlayers, 1, 4)
					else 4
				local kept: { Player } = {}
				local removedSomeone = false
				for _, occ in ipairs(booth.Occupants) do
					local keepOcc = false
					if
						occ
						and occ.Parent == Players
						and not assignedBoothByPlayer[occ]
						and not (occ:GetAttribute("InCommandLobby") == true and occ:GetAttribute("HangarWalkMode") ~= true)
						and playerActiveShopPad[occ.UserId] == nil
						and now >= (leaveBoothGraceUntil[occ.UserId] or 0)
					then
						local char = occ.Character
						local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
						local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
						if hum and hum.Health > 0 and hrp and hrp:IsA("BasePart") then
							local insideNow = isPositionInsideSquadBooth(hrp.Position, booth)
								or (
									now < (clientEnteredBoothHoldUntil[occ.UserId] or 0)
									and isPositionWithinSquadBoothClientTolerance(hrp.Position, booth)
								)
							if insideNow and #kept < allowedCap then
								table.insert(kept, occ)
								assignedBoothByPlayer[occ] = bIdx
								keepOcc = true
							end
						end
					end
					if not keepOcc then
						removedSomeone = true
						if occ and occ.Parent == Players then
							clientEnteredBoothHoldUntil[occ.UserId] = nil
							resetPlayerSquadBoothAttributes(occ)
						end
					end
				end
				booth.Occupants = kept
				if #kept == 0 then
					if removedSomeone or booth.State ~= "Idle" or booth.LastCount > 0 then
						resetSquadBoothRuntimeToIdle(booth)
						refreshSquadBoothVisuals(booth)
					end
				elseif removedSomeone then
					syncBoothOccupantAttributes(booth)
					refreshSquadBoothVisuals(booth)
				end
			end

			-- 2) Check newly arriving players stepping into any Squad Teleporter Pod
			for _, plr in ipairs(onlinePlayers) do
				if
					not assignedBoothByPlayer[plr]
					and not (plr:GetAttribute("InCommandLobby") == true and plr:GetAttribute("HangarWalkMode") ~= true)
					and playerActiveShopPad[plr.UserId] == nil
					and now >= (leaveBoothGraceUntil[plr.UserId] or 0)
				then
					local char = plr.Character
					local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
					local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
					if hum and hum.Health > 0 and hrp and hrp:IsA("BasePart") then
						local pos = hrp.Position
						for bIdx, booth in ipairs(activeSquadBooths) do
							if isPositionInsideSquadBooth(pos, booth) then
								local cap = if booth.State == "Countdown" and booth.MaxPlayers > 0
									then math.clamp(booth.MaxPlayers, 1, 4)
									elseif booth.State == "Configuring" and booth.MaxPlayers == 1 then 1
									else 4
								if #booth.Occupants < cap then
									local wasEmpty = (#booth.Occupants == 0) or (booth.State == "Idle")
									table.insert(booth.Occupants, plr)
									assignedBoothByPlayer[plr] = bIdx
									if plr:GetAttribute("InCommandLobby") ~= true then
										plr:SetAttribute("InCommandLobby", true)
									end
									if wasEmpty then
										booth.HostUserId = plr.UserId
										booth.State = "Configuring"
										booth.MaxPlayers = 0
										booth.ConfiguringElapsed = 0
										booth.CountdownRemaining = -1
									elseif booth.State == "Countdown" and #booth.Occupants >= cap then
										booth.CountdownRemaining = math.min(booth.CountdownRemaining, 4.0)
									end
									syncBoothOccupantAttributes(booth)
									refreshSquadBoothVisuals(booth)
								else
									-- Pod is FULL: gently nudge walk-in outside the booth threshold (offsetZ = 8.4 > 6.50) and show POD FULL!
									teleportPlayerOutsideSquadBooth(plr, booth, 8.4, true)
									booth.FullFlashUntil = now + 2.4
									refreshSquadBoothVisuals(booth)
									if now >= (fullBoothNotifyUntil[plr.UserId] or 0) then
										fullBoothNotifyUntil[plr.UserId] = now + 2.2
										local fullCount = #booth.Occupants
										NotificationRemote:FireClient(plr, {
											Title = string.format("POD FULL (%d/%d)", fullCount, cap),
											Message = string.format("POD FULL (%d/%d) - STEP INTO ANOTHER SQUAD POD!", fullCount, cap),
											Category = "Squad",
											Duration = 2.2,
										})
									end
								end
								break
							end
						end
					end
				end
			end

			-- 3) Clear attributes on players who are not currently inside any Squad Pod
			for _, plr in ipairs(onlinePlayers) do
				if not assignedBoothByPlayer[plr] then
					resetPlayerSquadBoothAttributes(plr)
				end
			end

			-- 4) Advance booth state machine ("Idle" / "Configuring" / "Countdown"), sync visuals & attributes, and deploy!
			for bIdx, booth in ipairs(activeSquadBooths) do
				local curCount = #booth.Occupants
				if curCount == 0 then
					if booth.State ~= "Idle" or booth.LastCount > 0 then
						resetSquadBoothRuntimeToIdle(booth)
					end
					refreshSquadBoothVisuals(booth)
				elseif booth.State == "Configuring" then
					booth.ConfiguringElapsed += stepDt
					booth.LastCount = curCount
					if booth.ConfiguringElapsed >= 35.0 then
						-- Generous 35s AFK fallback to 1 (clamped to current occupants) if Host went AFK
						configureSquadBoothParty(booth, 1)
					else
						syncBoothOccupantAttributes(booth)
						refreshSquadBoothVisuals(booth)
					end
				else
					-- "Countdown" state
					local maxP = math.clamp(if booth.MaxPlayers > 0 then booth.MaxPlayers else 1, 1, 4)
					if booth.MaxPlayers ~= maxP then
						booth.MaxPlayers = maxP
					end
					booth.CountdownRemaining = math.max(0, booth.CountdownRemaining - stepDt)
					if curCount >= maxP then
						booth.CountdownRemaining = math.min(booth.CountdownRemaining, 4.0)
					end
					booth.LastCount = curCount

					if booth.CountdownRemaining <= 0.02 then
						deploySquadBooth(bIdx)
					else
						syncBoothOccupantAttributes(booth)
						refreshSquadBoothVisuals(booth)
					end
				end
			end
		end

		boothStepRunning = false
	end

	triggerImmediateBoothEvalRef = function()
		local now = os.clock()
		local stepDt = math.clamp(now - lastBoothEvalClock, 0.0, 0.25)
		lastBoothEvalClock = now
		boothHeartbeatAccum = 0.0
		stepSquadAndShopBooths(now, stepDt)
	end

	RunService.Heartbeat:Connect(function(dt: number)
		boothHeartbeatAccum += dt
		if boothHeartbeatAccum >= BOOTH_STEP_INTERVAL then
			boothHeartbeatAccum = 0.0
			local now = os.clock()
			local stepDt = math.clamp(now - lastBoothEvalClock, 0.0, 0.25)
			lastBoothEvalClock = now
			stepSquadAndShopBooths(now, stepDt)
		end
	end)
end

-- 0.4s Safe Shelter Protection, 100% Character HP + Shield + Vehicle Heal, Alien Repulsion & ShelterStatusUpdated Sync Loop
task.spawn(function()
	local maxSquad = (type(GameConfig) == "table" and tonumber(GameConfig.MaxSquadPlayers)) or 4

	local function isPosInsideSafeShelter(pos: Vector3, sh: ShelterRuntimeRecord): boolean
		local dy = math.abs(pos.Y - sh.GroundY)
		if dy > math.max(24.0, sh.Radius * 1.6) then
			return false
		end
		local dx = pos.X - sh.Center.X
		local dz = pos.Z - sh.Center.Z
		if (dx * dx + dz * dz) <= (sh.Radius * sh.Radius) then
			return true
		end
		if sh.ExtraBoxes then
			for _, box in ipairs(sh.ExtraBoxes) do
				if pos.X >= box.MinX and pos.X <= box.MaxX and pos.Z >= box.MinZ and pos.Z <= box.MaxZ then
					return true
				end
			end
		end
		return false
	end

	while true do
		task.wait(0.4)
		if #activeShelters == 0 then
			continue
		end
		local onlinePlayers = Players:GetPlayers()
		local squadCount = #onlinePlayers

		-- Actively repel any roaming AlienMonster attempting to enter any Safe House interior, porch, or shelter perimeter!
		for _, alien in ipairs(CollectionService:GetTagged("AlienMonster")) do
			if alien:IsDescendantOf(Workspace) and alien:GetAttribute("Destroyed") ~= true and alien:GetAttribute("IsDead") ~= true then
				local aPos: Vector3? = if alien:IsA("Model")
					then alien:GetPivot().Position
					elseif alien:IsA("BasePart") then alien.Position
					else nil
				if aPos and aPos.Y < 60.0 then
					for _, sh in ipairs(activeShelters) do
						if isPosInsideSafeShelter(aPos, sh) then
							local midX = (sh.Center.X + sh.HouseCenter.X) * 0.5
							local midZ = (sh.Center.Z + sh.HouseCenter.Z) * 0.5
							local outX = aPos.X - midX
							local outZ = aPos.Z - midZ
							local mag = math.sqrt(outX * outX + outZ * outZ)
							if mag < 0.1 then
								outX, outZ, mag = 0.0, -1.0, 1.0
							end
							local dirX = outX / mag
							local dirZ = outZ / mag
							local safeDist = sh.Radius + (sh.HouseCenter - sh.Center).Magnitude * 0.5 + 16.0
							local targetPos = Vector3.new(midX + dirX * safeDist, aPos.Y, midZ + dirZ * safeDist)
							if alien:IsA("Model") then
								local curPivot = alien:GetPivot()
								alien:PivotTo((curPivot - curPivot.Position) + targetPos)
								if alien.PrimaryPart then
									alien.PrimaryPart.AssemblyLinearVelocity = Vector3.zero
								end
							elseif alien:IsA("BasePart") then
								alien.CFrame = (alien.CFrame - alien.Position) + targetPos
								alien.AssemblyLinearVelocity = Vector3.zero
							end
							break
						end
					end
				end
			end
		end

		for _, player in ipairs(onlinePlayers) do
			local veh = findActivePlayerVehicle(player)
			local pos = getPlayerWorldPosition(player, veh)
			local isInside = false
			local shelterName = ""

			if pos then
				for _, sh in ipairs(activeShelters) do
					if isPosInsideSafeShelter(pos, sh) then
						isInside = true
						shelterName = sh.Name
						break
					end
				end
			end

			if player:GetAttribute("InsideSafeShelter") ~= isInside then
				player:SetAttribute("InsideSafeShelter", isInside)
			end
			if player:GetAttribute("ActiveShelterName") ~= shelterName then
				player:SetAttribute("ActiveShelterName", shelterName)
			end

			if isInside then
				local char = player.Character
				local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
				if hum and hum.Health > 0 and hum.Health < hum.MaxHealth then
					hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * 0.35)
				end

				-- Regenerate Player / Defender / Armor Shields smoothly to 100% while resting inside the Safe House!
				local maxDefShield = tonumber(player:GetAttribute("PlayerMaxShield") or player:GetAttribute("DefenderMaxShield")) or 0
				if maxDefShield > 0 then
					local curDef = tonumber(player:GetAttribute("PlayerShield") or player:GetAttribute("DefenderShield")) or 0
					if curDef < maxDefShield then
						local nextDef = math.min(maxDefShield, curDef + maxDefShield * 0.35)
						player:SetAttribute("DefenderShield", nextDef)
						player:SetAttribute("PlayerShield", nextDef)
					end
				end
				local maxArmShield = tonumber(player:GetAttribute("MaxArmorShield") or player:GetAttribute("MaxShield")) or 0
				if maxArmShield > 0 then
					local curArm = tonumber(player:GetAttribute("ArmorShield") or player:GetAttribute("Shield")) or 0
					if curArm < maxArmShield then
						local nextArm = math.min(maxArmShield, curArm + maxArmShield * 0.35)
						player:SetAttribute("ArmorShield", nextArm)
						if player:GetAttribute("Shield") ~= nil then
							player:SetAttribute("Shield", nextArm)
						end
					end
				end

				if veh then
					local maxHP = math.max(1, tonumber(veh:GetAttribute("MaxHealth")) or 100)
					local curHP = tonumber(veh:GetAttribute("Health") or veh:GetAttribute("VehicleHealth")) or maxHP
					if curHP < maxHP then
						local nextHP = math.min(maxHP, curHP + maxHP * 0.35)
						veh:SetAttribute("Health", nextHP)
						veh:SetAttribute("VehicleHealth", nextHP)
						player:SetAttribute("VehicleHealth", nextHP)
					end
				end
			end

			local prev = playerShelterStates[player.UserId]
			local changed = (prev == nil)
				or (prev.Inside ~= isInside)
				or (prev.ShelterName ~= shelterName)
				or (isInside and prev.SquadCount ~= squadCount)
			if changed then
				playerShelterStates[player.UserId] = {
					Inside = isInside,
					ShelterName = shelterName,
					SquadCount = squadCount,
				}
				Remotes.ShelterStatusUpdated:FireClient(player, {
					InsideShelter = isInside,
					ShelterName = shelterName,
					SquadCount = squadCount,
					MaxSquad = maxSquad,
				})
			end
		end
	end
end)

task.spawn(function()
	while true do
		task.wait(1)
		local now = os.clock()
		for _, player in ipairs(Players:GetPlayers()) do
			local playSec = (tonumber(player:GetAttribute("PlaytimeSeconds")) or 0) + 1
			player:SetAttribute("PlaytimeSeconds", playSec)

			local readyAt = shredderCooldownUntil[player.UserId]
			if readyAt then
				local rem = math.max(0, math.ceil(readyAt - now))
				player:SetAttribute("ShredderCooldownRemaining", rem)
				if rem <= 0 then
					shredderCooldownUntil[player.UserId] = nil
				end
			end
		end
	end
end)

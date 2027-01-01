--!strict
-- Per-player profile data, DataStore persistence ("User_" .. UserId with RTBF userIds metadata),
-- permanent Blasters with 10-Level Per-Weapon Upgrades & Max Mastery Bonuses,
-- Avatar-Safe 3D Exo-Shield Harnesses, High-Impact Grenades, Armory Upgrades,
-- 106-level 8-Track Human-Made Stronghold levels (with Max-Level Track Bonuses),
-- 5-Wave Boss Checkpoints, Supply Box rolling, and In-Place Non-Destructive Weapon Equip Updates!
local DataStoreService = game:GetService("DataStoreService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Core.Config)
local Remotes = require(ReplicatedStorage.Core.Remotes)

local STORE_NAME = "WODCoreProfile_v4"
local LEGACY_STORE_NAME = "WODCoreProfile_v3"
local coreShared = ReplicatedStorage:WaitForChild("Core")

export type ShelterLevels = {
	WallLevel: number,
	TurretLevel: number,
	TrapLevel: number,
	TowerLevel: number,
	ShieldLevel: number,
	DroneLevel: number,
	CommandLevel: number,
	CoreLevel: number,
}

export type ProfileData = {
	Coins: number,
	Level: number,
	XP: number,
	CurrentStage: number,
	HighestStage: number,
	UnlockedCheckpoint: number,
	BoxesOwned: number,
	FreeGiftClaimed: boolean,
	TutorialStep: number,
	PreferredDifficulty: Config.DifficultyId,
	EquippedWeapon: string,
	EquippedArmor: string,
	EquippedGrenade: string,
	OwnedWeapons: { [string]: boolean },
	WeaponLevels: { [string]: number },
	OwnedArmors: { [string]: boolean },
	OwnedGrenades: { [string]: boolean },
	OwnedPasses: { [string]: boolean },
	ClaimedRewards: { [string]: boolean },
	Upgrades: { [string]: number },
	Shelter: ShelterLevels,
	ProcessedReceipts: { string },
}

local PlayerProfile = {}

local profiles: { [Player]: ProfileData } = {}
local dirty: { [Player]: boolean } = {}
-- If the DataStore could not be read, NEVER write a default profile over the player's real save.
local loadFailed: { [Player]: boolean } = {}
local shelterRefreshListeners: { () -> () } = {}
local secondChanceCallback: ((Player) -> boolean)? = nil

local dataStore: GlobalDataStore? = nil
local legacyStore: GlobalDataStore? = nil
pcall(function()
	dataStore = DataStoreService:GetDataStore(STORE_NAME)
	legacyStore = DataStoreService:GetDataStore(LEGACY_STORE_NAME)
end)

function PlayerProfile.setSecondChanceHandler(fn: (Player) -> boolean)
	secondChanceCallback = fn
end

function PlayerProfile.tryConsumeSecondChance(player: Player): boolean
	if secondChanceCallback then
		return secondChanceCallback(player)
	end
	return false
end

function PlayerProfile.onShelterChanged(fn: () -> ())
	table.insert(shelterRefreshListeners, fn)
end

function PlayerProfile.notifyShelterChanged()
	for _, fn in shelterRefreshListeners do
		task.spawn(fn)
	end
end

local function makeBaselineShelter(techLv: number): ShelterLevels
	return {
		WallLevel = math.clamp(1 + math.floor(techLv * 0.5), 1, 15),
		TurretLevel = if techLv >= 2 then 1 else 0,
		TrapLevel = if techLv >= 4 then 1 else 0,
		TowerLevel = 0,
		ShieldLevel = 0,
		DroneLevel = 0,
		CommandLevel = if techLv >= 3 then 1 else 0,
		CoreLevel = math.clamp(1 + math.floor(techLv * 0.5), 1, 16),
	}
end

local function makeDefaultWeaponLevels(): { [string]: number }
	local map: { [string]: number } = {}
	for _, w in Config.Weapons do
		map[w.Id] = 1
	end
	return map
end

local function makeDefaultProfile(): ProfileData
	return {
		Coins = Config.Player.StartingCoins,
		Level = 1,
		XP = 0,
		CurrentStage = 1,
		HighestStage = 0,
		UnlockedCheckpoint = 1,
		BoxesOwned = 0,
		FreeGiftClaimed = false,
		TutorialStep = 0,
		PreferredDifficulty = Config.DefaultDifficulty,
		EquippedWeapon = "PulsePistol",
		EquippedArmor = "ScoutVest",
		EquippedGrenade = "FragGrenade",
		OwnedWeapons = { PulsePistol = true },
		WeaponLevels = makeDefaultWeaponLevels(),
		OwnedArmors = { ScoutVest = true },
		OwnedGrenades = { FragGrenade = true },
		OwnedPasses = {},
		ClaimedRewards = {},
		Upgrades = {
			BlasterPower = 0,
			RapidFire = 0,
			DefenderArmor = 0,
			ShelterCore = 0,
		},
		Shelter = {
			WallLevel = 1,
			TurretLevel = 0,
			TrapLevel = 0,
			TowerLevel = 0,
			ShieldLevel = 0,
			DroneLevel = 0,
			CommandLevel = 0,
			CoreLevel = 1,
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
	if type(raw.HighestStage) == "number" then
		def.HighestStage = math.max(0, math.floor(raw.HighestStage))
	end
	def.UnlockedCheckpoint = Config.getCheckpointForHighestStage(def.HighestStage)
	if type(raw.CurrentStage) == "number" then
		def.CurrentStage = math.clamp(math.floor(raw.CurrentStage), 1, math.max(1, def.HighestStage + 1))
	end
	if type(raw.BoxesOwned) == "number" then
		def.BoxesOwned = math.max(0, math.floor(raw.BoxesOwned))
	end
	if type(raw.FreeGiftClaimed) == "boolean" then
		def.FreeGiftClaimed = raw.FreeGiftClaimed
	end
	if type(raw.TutorialStep) == "number" then
		def.TutorialStep = math.clamp(math.floor(raw.TutorialStep), 0, 3)
	end
	def.PreferredDifficulty = Config.normalizeDifficulty(raw.PreferredDifficulty)
	if type(raw.OwnedWeapons) == "table" then
		for k, v in raw.OwnedWeapons do
			if type(k) == "string" and v == true and Config.getWeapon(k) then
				def.OwnedWeapons[k] = true
			end
		end
	end
	def.OwnedWeapons.PulsePistol = true
	if type(raw.WeaponLevels) == "table" then
		for k, v in raw.WeaponLevels do
			if type(k) == "string" and type(v) == "number" and Config.getWeapon(k) then
				def.WeaponLevels[k] = math.clamp(math.floor(v), 1, Config.WeaponMaxLevel)
			end
		end
	end
	for _, w in Config.Weapons do
		if def.WeaponLevels[w.Id] == nil then
			def.WeaponLevels[w.Id] = 1
		end
	end
	if type(raw.OwnedArmors) == "table" then
		for k, v in raw.OwnedArmors do
			if type(k) == "string" and v == true and Config.getArmor(k) then
				def.OwnedArmors[k] = true
			end
		end
	end
	if type(raw.OwnedGrenades) == "table" then
		for k, v in raw.OwnedGrenades do
			if type(k) == "string" and v == true and Config.getGrenade(k) then
				def.OwnedGrenades[k] = true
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
	if type(raw.ClaimedRewards) == "table" then
		for k, v in raw.ClaimedRewards do
			if type(k) == "string" and v == true then
				def.ClaimedRewards[k] = true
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
	if type(raw.Shelter) == "table" then
		if type(raw.Shelter.WallLevel) == "number" then
			def.Shelter.WallLevel = math.clamp(math.floor(raw.Shelter.WallLevel), 1, 15)
		end
		if type(raw.Shelter.TurretLevel) == "number" then
			def.Shelter.TurretLevel = math.clamp(math.floor(raw.Shelter.TurretLevel), 0, 15)
		elseif type(raw.Shelter.LeftTurret) == "number" or type(raw.Shelter.RightTurret) == "number" then
			local migrated = (tonumber(raw.Shelter.LeftTurret) or 0) + (tonumber(raw.Shelter.RightTurret) or 0)
			def.Shelter.TurretLevel = math.clamp(math.floor(migrated), 0, 15)
		end
		if type(raw.Shelter.TrapLevel) == "number" then
			def.Shelter.TrapLevel = math.clamp(math.floor(raw.Shelter.TrapLevel), 0, 12)
		elseif type(raw.Shelter.ShockTrap) == "number" then
			def.Shelter.TrapLevel = math.clamp(math.floor(raw.Shelter.ShockTrap), 0, 12)
		end
		if type(raw.Shelter.TowerLevel) == "number" then
			def.Shelter.TowerLevel = math.clamp(math.floor(raw.Shelter.TowerLevel), 0, 12)
		end
		if type(raw.Shelter.ShieldLevel) == "number" then
			def.Shelter.ShieldLevel = math.clamp(math.floor(raw.Shelter.ShieldLevel), 0, 12)
		end
		if type(raw.Shelter.DroneLevel) == "number" then
			def.Shelter.DroneLevel = math.clamp(math.floor(raw.Shelter.DroneLevel), 0, 12)
		end
		if type(raw.Shelter.CommandLevel) == "number" then
			def.Shelter.CommandLevel = math.clamp(math.floor(raw.Shelter.CommandLevel), 0, 12)
		end
		if type(raw.Shelter.CoreLevel) == "number" then
			def.Shelter.CoreLevel = math.clamp(math.floor(raw.Shelter.CoreLevel), 1, 16)
		end
	end
	if type(raw.EquippedWeapon) == "string" and def.OwnedWeapons[raw.EquippedWeapon] then
		def.EquippedWeapon = raw.EquippedWeapon
	end
	if type(raw.EquippedArmor) == "string" and def.OwnedArmors[raw.EquippedArmor] then
		def.EquippedArmor = raw.EquippedArmor
	end
	if type(raw.EquippedGrenade) == "string" and def.OwnedGrenades[raw.EquippedGrenade] then
		def.EquippedGrenade = raw.EquippedGrenade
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

function PlayerProfile.getAll(): { [Player]: ProfileData }
	return profiles
end

function PlayerProfile.waitFor(player: Player): ProfileData?
	local deadline = os.clock() + 8
	while player.Parent and not profiles[player] and os.clock() < deadline do
		task.wait(0.05)
	end
	return profiles[player]
end

function PlayerProfile.markDirty(player: Player)
	dirty[player] = true
end

function PlayerProfile.setPreferredDifficulty(player: Player, rawDifficulty: any): Config.DifficultyId
	local normalized = Config.normalizeDifficulty(rawDifficulty)
	local data = profiles[player]
	if data then
		if data.PreferredDifficulty ~= normalized then
			data.PreferredDifficulty = normalized
			dirty[player] = true
		end
		PlayerProfile.syncAttributesAndClient(player)
	else
		player:SetAttribute("PreferredDifficulty", normalized)
	end
	return normalized
end

function PlayerProfile.resetRunToCheckpoint(player: Player): number
	local data = profiles[player]
	if not data then
		return 1
	end
	data.UnlockedCheckpoint = Config.getCheckpointForHighestStage(data.HighestStage)
	data.CurrentStage = data.UnlockedCheckpoint
	local techLv = data.Upgrades.ShelterCore or 0
	data.Shelter = makeBaselineShelter(techLv)
	dirty[player] = true
	PlayerProfile.syncAttributesAndClient(player)
	PlayerProfile.notifyShelterChanged()
	return data.UnlockedCheckpoint
end

function PlayerProfile.applyPassEntitlements(data: ProfileData)
	if data.OwnedPasses.VIPBundle then
		data.OwnedPasses.DoubleCash = true
		data.OwnedWeapons.HeavyPulseRifle = true
		data.OwnedArmors.JuggernautVest = true
		data.OwnedGrenades.PlasmaGrenade = true
	end
	if data.OwnedPasses.OmegaDisruptorPass then
		data.OwnedWeapons.OmegaDisruptor = true
	end
	if data.OwnedPasses.ApexCommanderWarRig then
		data.OwnedArmors.ExoArmor = true
	end
end

function PlayerProfile.getCashMultiplier(data: ProfileData): number
	local aDef = Config.getArmor(data.EquippedArmor)
	local mult = if aDef then aDef.CashMultiplier else 1.0
	if data.OwnedPasses.DoubleCash or data.OwnedPasses.VIPBundle then
		mult *= 2.0
	end
	return mult
end

function PlayerProfile.syncAttributesAndClient(player: Player)
	local data = profiles[player]
	if not data then
		return
	end
	data.UnlockedCheckpoint = Config.getCheckpointForHighestStage(data.HighestStage)
	player:SetAttribute("Coins", data.Coins)
	player:SetAttribute("Level", data.Level)
	player:SetAttribute("XP", data.XP)
	player:SetAttribute("NextXP", Config.getXpForNextLevel(data.Level))
	player:SetAttribute("CurrentStage", data.CurrentStage)
	player:SetAttribute("HighestStage", data.HighestStage)
	player:SetAttribute("UnlockedCheckpoint", data.UnlockedCheckpoint)
	player:SetAttribute("TutorialStep", data.TutorialStep)
	player:SetAttribute("PreferredDifficulty", Config.normalizeDifficulty(data.PreferredDifficulty))
	player:SetAttribute("EquippedWeapon", data.EquippedWeapon)
	player:SetAttribute("EquippedWeaponLevel", data.WeaponLevels[data.EquippedWeapon] or 1)
	player:SetAttribute("EquippedArmor", data.EquippedArmor)
	player:SetAttribute("EquippedGrenade", data.EquippedGrenade)

	local leaderstats = player:FindFirstChild("leaderstats")
	if leaderstats then
		local stageVal = leaderstats:FindFirstChild("Stage") :: IntValue?
		local coinVal = leaderstats:FindFirstChild("Cash") :: IntValue?
		if stageVal then
			stageVal.Value = math.max(1, data.HighestStage)
		end
		if coinVal then
			coinVal.Value = data.Coins
		end
	end

	Remotes.ProfileUpdated:FireClient(player, data)
end

local function attach3DArmorToCharacter(character: Model, armorId: string)
	local existing = character:FindFirstChild("Equipped3DArmorVest")
	if existing and existing:GetAttribute("ArmorId") == armorId then
		return
	end
	if existing then
		existing:Destroy()
	end
	local upperTorso = (character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")) :: BasePart?
	local lowerTorso = (character:FindFirstChild("LowerTorso") or upperTorso) :: BasePart?
	local armorTemplates = ServerStorage:FindFirstChild("ArmorTemplates")
	local template = armorTemplates and (armorTemplates:FindFirstChild(armorId) or armorTemplates:FindFirstChild("ScoutVest"))
	if not upperTorso or not lowerTorso or not template then
		return
	end

	local rig = template:Clone()
	rig.Name = "Equipped3DArmorVest"
	rig:SetAttribute("ArmorId", armorId)

	local rootMounts: { { Part: BasePart, TargetName: string, SavedPos: Vector3, SavedRot: CFrame } } = {}
	for _, part in rig:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = false
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.Massless = true
			part.CastShadow = false

			local rawTarget = part:GetAttribute("AttachTarget")
			if type(rawTarget) == "string" and rawTarget ~= "" then
				table.insert(rootMounts, {
					Part = part,
					TargetName = rawTarget,
					SavedPos = part.Position,
					SavedRot = part.CFrame.Rotation,
				})
			end
		end
	end

	rig.Parent = character

	for _, entry in rootMounts do
		local hostPart = if entry.TargetName == "UpperTorso" then upperTorso else lowerTorso
		local offsetCF = if entry.TargetName == "UpperTorso"
			then CFrame.new(entry.SavedPos.X, 0.14, hostPart.Size.Z * 0.56) * entry.SavedRot
			else CFrame.new(0, 0.04, 0)

		entry.Part.CFrame = hostPart.CFrame * offsetCF
		local motor = Instance.new("Motor6D")
		motor.Name = "ShieldRigMotor"
		motor.Part0 = hostPart
		motor.Part1 = entry.Part
		motor.C0 = offsetCF
		motor.C1 = CFrame.new()
		motor.Parent = entry.Part
	end
end

function PlayerProfile.getTargetWalkSpeed(player: Player): number
	local data = profiles[player]
	local armorDef = if data then Config.getArmor(data.EquippedArmor) else nil
	local vestSpeed = if armorDef then armorDef.WalkSpeedBonus else 0
	local sprinting = (player:GetAttribute("IsSprinting") == true) and (player:GetAttribute("IsDowned") ~= true)
	return Config.getPlayerMoveSpeed(vestSpeed, sprinting)
end

local function applyComputedAttributesToTool(tool: Tool, data: ProfileData)
	local wId = data.EquippedWeapon
	local wDef = Config.getWeapon(wId)
	if not wDef then
		return
	end
	local wLv = data.WeaponLevels[wId] or 1
	local pwrLv = data.Upgrades.BlasterPower or 0
	local rofLv = data.Upgrades.RapidFire or 0
	local cmdLv = math.max(data.Shelter.CommandLevel or 0, tonumber(coreShared:GetAttribute("ShelterCommandLevel")) or 0)
	local towLv = math.max(data.Shelter.TowerLevel or 0, tonumber(coreShared:GetAttribute("ShelterTowerLevel")) or 0)

	local computedDmg, computedRof, computedHs, computedMag, computedReload, isMax =
		Config.getWeaponComputedStats(wId, wLv, pwrLv, rofLv, cmdLv, towLv)

	local prevMag = tonumber(tool:GetAttribute("magazineSize")) or computedMag
	local prevAmmo = tonumber(tool:GetAttribute("_ammo")) or prevMag

	tool.CanBeDropped = false
	tool:SetAttribute("WeaponId", wId)
	tool:SetAttribute("WeaponLevel", wLv)
	tool:SetAttribute("WeaponMaxed", isMax)
	tool:SetAttribute("damage", computedDmg)
	tool:SetAttribute("rateOfFire", computedRof)
	tool:SetAttribute("headshotMultiplier", computedHs)
	tool:SetAttribute("magazineSize", computedMag)
	tool:SetAttribute("reloadTime", computedReload)
	if wDef.Pellets then
		tool:SetAttribute("raysPerShot", wDef.Pellets)
		tool:SetAttribute("rayRadius", if wDef.Pellets >= 4 then 0.18 else 0.12)
	else
		tool:SetAttribute("rayRadius", 0.12)
	end
	local range = tonumber(tool:GetAttribute("range")) or 900
	if range > 980 then
		tool:SetAttribute("range", 980)
	end

	-- If magazine capacity grew from a weapon upgrade, top up the extra rounds cleanly without interrupting shooting!
	if computedMag > prevMag then
		tool:SetAttribute("_ammo", math.min(computedMag, prevAmmo + (computedMag - prevMag)))
	end
end

function PlayerProfile.refreshEquippedToolBonuses(player: Player)
	local data = profiles[player]
	local character = player.Character
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not data or not character then
		return
	end
	for _, container in { character :: Instance, backpack :: Instance } do
		if container then
			for _, ch in container:GetChildren() do
				if ch:IsA("Tool") then
					applyComputedAttributesToTool(ch, data)
				end
			end
		end
	end
end

function PlayerProfile.applyCharacterLoadout(player: Player)
	local data = profiles[player]
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not data or not character or not humanoid or not backpack then
		return
	end

	local armorDef = Config.getArmor(data.EquippedArmor)
	local vestHp = if armorDef then armorDef.BonusHealth else 0
	local armorLv = data.Upgrades.DefenderArmor or 0
	local targetMaxHp = Config.Player.BaseHealth + vestHp + armorLv * 55
	-- Keep the same health percentage (never a free heal when equipping/upgrading mid-fight).
	local hpRatio = if humanoid.MaxHealth > 0 then math.clamp(humanoid.Health / humanoid.MaxHealth, 0, 1) else 1
	humanoid.MaxHealth = targetMaxHp
	if humanoid.Health > 0 then
		humanoid.Health = math.max(1, math.floor(targetMaxHp * hpRatio + 0.5))
	end
	if player:GetAttribute("IsDowned") ~= true then
		humanoid.WalkSpeed = PlayerProfile.getTargetWalkSpeed(player)
	end

	attach3DArmorToCharacter(character, data.EquippedArmor)

	local inCityCombat = ((player:GetAttribute("Location") or "Hangar") == "City")
		and (player:GetAttribute("IsDowned") ~= true)

	if not inCityCombat then
		local oldOffhand = character:FindFirstChild("EquippedOffhandPistol")
		if oldOffhand then
			oldOffhand:Destroy()
		end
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
		return
	end

	-- CRITICAL TABLET FIX: If the player ALREADY holds the exact requested weapon Tool,
	-- NEVER destroy and recreate it (which caused the gun & touch FIRE button to vanish mid-fight)!
	local currentCharTool = character:FindFirstChildOfClass("Tool")
	local currentBagTool = backpack:FindFirstChildOfClass("Tool")
	local matchingTool: Tool? = nil
	if currentCharTool and (currentCharTool.Name == data.EquippedWeapon or currentCharTool:GetAttribute("WeaponId") == data.EquippedWeapon) then
		matchingTool = currentCharTool
	elseif currentBagTool and (currentBagTool.Name == data.EquippedWeapon or currentBagTool:GetAttribute("WeaponId") == data.EquippedWeapon) then
		matchingTool = currentBagTool
	end

	if matchingTool then
		for _, child in character:GetChildren() do
			if child:IsA("Tool") and child ~= matchingTool then
				child:Destroy()
			end
		end
		for _, child in backpack:GetChildren() do
			if child:IsA("Tool") and child ~= matchingTool then
				child:Destroy()
			end
		end
		applyComputedAttributesToTool(matchingTool, data)
		if matchingTool.Parent == backpack and humanoid.Health > 0 then
			pcall(function()
				humanoid:EquipTool(matchingTool)
			end)
		end
		return
	end

	-- Otherwise weapon selection actually changed (or player just deployed to City): equip fresh Tool cleanly!
	local oldOffhand = character:FindFirstChild("EquippedOffhandPistol")
	if oldOffhand then
		oldOffhand:Destroy()
	end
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

	local weaponTools = ServerStorage:FindFirstChild("WeaponTools")
	local template = weaponTools and (weaponTools:FindFirstChild(data.EquippedWeapon) or weaponTools:FindFirstChild("PulsePistol") or weaponTools:FindFirstChild("AutoBlaster"))
	if template and template:IsA("Tool") then
		local tool = template:Clone()
		tool.Name = data.EquippedWeapon
		applyComputedAttributesToTool(tool, data)
		local magSize = math.max(1, tonumber(tool:GetAttribute("magazineSize")) or 32)
		tool:SetAttribute("_ammo", magSize)
		tool:SetAttribute("_reloading", false)
		tool.Parent = backpack
		if humanoid.Health > 0 then
			pcall(function()
				humanoid:EquipTool(tool)
			end)
		end

		if data.EquippedWeapon == "DualPistols" and weaponTools then
			local offTemplate = weaponTools:FindFirstChild("OffhandDualPistol")
			local leftHand = (character:FindFirstChild("LeftHand") or character:FindFirstChild("LeftLowerArm") or character:FindFirstChild("Left Arm")) :: BasePart?
			if offTemplate and offTemplate:IsA("Model") and leftHand then
				local offClone = offTemplate:Clone()
				offClone.Name = "EquippedOffhandPistol"
				local offBody = (offClone:FindFirstChild("Body") or offClone:FindFirstChildWhichIsA("BasePart")) :: BasePart?
				if offBody then
					for _, p in offClone:GetDescendants() do
						if p:IsA("BasePart") then
							p.Anchored = false
							p.CanCollide = false
							p.CanQuery = false
							p.CanTouch = false
							p.Massless = true
							p.CastShadow = false
						end
					end
					offClone.WorldPivot = offBody.CFrame
					local gripOffset = CFrame.new(0, -0.18, -0.32) * CFrame.Angles(math.rad(-90), 0, 0)
					offClone:PivotTo(leftHand.CFrame * gripOffset)
					offClone.Parent = character
					local m = Instance.new("Motor6D")
					m.Name = "OffhandPistolMotor"
					m.Part0 = leftHand
					m.Part1 = offBody
					m.C0 = gripOffset
					m.Parent = offBody
				end
			end
		end
	end
end

function PlayerProfile.awardRewards(player: Player, baseCoins: number, baseXP: number, applyMultiplier: boolean): (number, number)
	local data = profiles[player]
	if not data then
		return 0, 0
	end
	local mult = if applyMultiplier then PlayerProfile.getCashMultiplier(data) else 1.0
	local finalCoins = math.max(0, math.floor(baseCoins * mult + 0.5))
	local xpMult = if (data.OwnedPasses.DoubleCash or data.OwnedPasses.VIPBundle) then 2.0 else 1.0
	local finalXP = math.max(0, math.floor(baseXP * xpMult + 0.5))

	data.Coins += finalCoins
	data.XP += finalXP

	while data.XP >= Config.getXpForNextLevel(data.Level) do
		data.XP -= Config.getXpForNextLevel(data.Level)
		data.Level += 1
		local bonus = 150 + data.Level * 75
		data.Coins += bonus
		Remotes.Toast:FireClient(player, string.format("LEVEL %d! +$%d BONUS", data.Level, bonus), "Gold")
	end

	dirty[player] = true
	PlayerProfile.syncAttributesAndClient(player)
	return finalCoins, finalXP
end

function PlayerProfile.openCrates(player: Player, count: number): { { Name: string, Rarity: string, IsDuplicate: boolean, DuplicateCash: number, Kind: string, ItemId: string } }
	local data = profiles[player]
	local results = {}
	if not data or count <= 0 then
		return results
	end

	local totalWeight = 0
	for _, d in Config.CrateDrops do
		totalWeight += d.Weight
	end

	for _ = 1, count do
		local roll = math.random() * totalWeight
		local acc = 0
		local chosen = Config.CrateDrops[1]
		for _, d in Config.CrateDrops do
			acc += d.Weight
			if roll <= acc then
				chosen = d
				break
			end
		end

		local alreadyOwned = false
		-- New drops are only auto-equipped over the free starter item (never downgrade a better/paid item).
		if chosen.Kind == "Armor" then
			if data.OwnedArmors[chosen.ItemId] then
				alreadyOwned = true
			else
				data.OwnedArmors[chosen.ItemId] = true
				if data.EquippedArmor == "ScoutVest" then
					data.EquippedArmor = chosen.ItemId
				end
			end
		elseif chosen.Kind == "Grenade" then
			if data.OwnedGrenades[chosen.ItemId] then
				alreadyOwned = true
			else
				data.OwnedGrenades[chosen.ItemId] = true
				if data.EquippedGrenade == "FragGrenade" then
					data.EquippedGrenade = chosen.ItemId
				end
			end
		else
			if data.OwnedWeapons[chosen.ItemId] then
				alreadyOwned = true
			else
				data.OwnedWeapons[chosen.ItemId] = true
				if data.EquippedWeapon == "PulsePistol" then
					data.EquippedWeapon = chosen.ItemId
				end
			end
		end

		local dupCash = 0
		if alreadyOwned then
			dupCash = chosen.DuplicateCash
			data.Coins += dupCash
		end

		table.insert(results, {
			Name = chosen.Name,
			Rarity = chosen.Rarity,
			IsDuplicate = alreadyOwned,
			DuplicateCash = dupCash,
			Kind = chosen.Kind,
			ItemId = chosen.ItemId,
		})
	end

	dirty[player] = true
	PlayerProfile.syncAttributesAndClient(player)
	PlayerProfile.applyCharacterLoadout(player)
	Remotes.CrateUnboxed:FireClient(player, results)
	return results
end

function PlayerProfile.load(player: Player): ProfileData
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	leaderstats.Parent = player

	local stageVal = Instance.new("IntValue")
	stageVal.Name = "Stage"
	stageVal.Value = 1
	stageVal.Parent = leaderstats

	local coinVal = Instance.new("IntValue")
	coinVal.Name = "Cash"
	coinVal.Value = Config.Player.StartingCoins
	coinVal.Parent = leaderstats

	local loadedRaw: any = nil
	local loadOk = true
	if player.UserId > 0 then
		local key = "User_" .. tostring(player.UserId)
		if dataStore then
			local ok, res = false, nil
			for attempt = 1, 3 do
				ok, res = pcall(function()
					return (dataStore :: GlobalDataStore):GetAsync(key)
				end)
				if ok or RunService:IsStudio() then
					break
				end
				task.wait(attempt * 1.5)
			end
			if ok then
				loadedRaw = res
			else
				loadOk = false
			end
		end
		if loadOk and loadedRaw == nil and legacyStore then
			local ok2, res2 = pcall(function()
				return (legacyStore :: GlobalDataStore):GetAsync(key)
			end)
			if ok2 then
				loadedRaw = res2
			else
				loadOk = false
			end
		end
	end
	-- In Studio without API access every call fails: play normally but never save.
	loadFailed[player] = not loadOk
	if not loadOk and not RunService:IsStudio() then
		task.delay(4, function()
			if player.Parent then
				Remotes.Toast:FireClient(player, "SAVE SERVICE BUSY - PLEASE REJOIN TO KEEP PROGRESS", "Red")
			end
		end)
	end

	local data = reconcile(loadedRaw)

	local passChecks = {
		{ Id = 2134084334, Key = "DoubleCash" },
		{ Id = 2133493837, Key = "OmegaDisruptorPass" },
		{ Id = 2133918623, Key = "ApexCommanderWarRig" },
		{ Id = 2133958643, Key = "VIPBundle" },
	}
	if player.UserId > 0 and not RunService:IsStudio() and player.UserId ~= game.CreatorId then
		for _, entry in passChecks do
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, entry.Id)
			end)
			if ok and owns then
				data.OwnedPasses[entry.Key] = true
			end
		end
	end
	PlayerProfile.applyPassEntitlements(data)

	profiles[player] = data
	dirty[player] = false
	PlayerProfile.syncAttributesAndClient(player)
	PlayerProfile.notifyShelterChanged()
	return data
end

function PlayerProfile.save(player: Player, force: boolean): boolean
	local data = profiles[player]
	if not data then
		return false
	end
	if loadFailed[player] then
		return false
	end
	if not force and not dirty[player] then
		return true
	end
	dirty[player] = false
	if dataStore and player.UserId > 0 then
		local key = "User_" .. tostring(player.UserId)
		local ok = pcall(function()
			(dataStore :: GlobalDataStore):SetAsync(key, data, { player.UserId })
		end)
		if not ok then
			dirty[player] = true
		end
		return ok
	end
	return false
end

function PlayerProfile.release(player: Player)
	PlayerProfile.save(player, true)
	profiles[player] = nil
	dirty[player] = nil
	loadFailed[player] = nil
	PlayerProfile.notifyShelterChanged()
end

return PlayerProfile

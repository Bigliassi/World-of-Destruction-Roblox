--!strict
--[[
	Remotes.luau
	Auto-creates (on Server) or fetches (on Client) the `Remotes` folder in
	`ReplicatedStorage` with all RemoteEvent and RemoteFunction instances needed
	across World of Destruction (Ironhaven Edition v1.0).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local FOLDER_NAME = "Remotes"
local IS_SERVER = RunService:IsServer()

export type RemoteSpec = {
	Name: string,
	ClassName: "RemoteEvent" | "RemoteFunction",
}

local REMOTE_SPECS: { RemoteSpec } = {
	-- Core Combat, Destruction, Combo, Server Events & Deterministic Overdrive Remotes
	{ Name = "DamageDealt", ClassName = "RemoteEvent" },
	{ Name = "DestructionOccurred", ClassName = "RemoteEvent" },
	{ Name = "ReportDestruction", ClassName = "RemoteEvent" },
	{ Name = "SmashProp", ClassName = "RemoteEvent" },
	{ Name = "ReportStunt", ClassName = "RemoteEvent" },
	{ Name = "StuntJumpTriggered", ClassName = "RemoteEvent" },
	{ Name = "ComboUpdated", ClassName = "RemoteEvent" },
	{ Name = "ComboCompleted", ClassName = "RemoteEvent" },
	{ Name = "OverdriveStateChanged", ClassName = "RemoteEvent" },
	{ Name = "ServerEventUpdate", ClassName = "RemoteEvent" },
	{ Name = "SpawnCoinBurstFX", ClassName = "RemoteEvent" },
	{ Name = "StyleCallout", ClassName = "RemoteEvent" },
	{ Name = "WalletUpdated", ClassName = "RemoteEvent" },
	{ Name = "MissionUpdate", ClassName = "RemoteEvent" },
	{ Name = "SelectMission", ClassName = "RemoteEvent" },
	{ Name = "TeleportToMission", ClassName = "RemoteEvent" },
	{ Name = "TeleportToPlayer", ClassName = "RemoteEvent" },
	{ Name = "MissionStateUpdated", ClassName = "RemoteEvent" },
	{ Name = "CampaignUpdate", ClassName = "RemoteEvent" },
	{ Name = "BossUpdate", ClassName = "RemoteEvent" },
	{ Name = "ReportBossImpact", ClassName = "RemoteEvent" },
	{ Name = "ChallengeCompleted", ClassName = "RemoteEvent" },
	{ Name = "SkipMission", ClassName = "RemoteEvent" },
	{ Name = "Notification", ClassName = "RemoteEvent" },
	{ Name = "ExplosionEffect", ClassName = "RemoteEvent" },

	-- Atmosphere & Cold Overcast Weather Preset Selection
	{ Name = "SelectWeatherPreset", ClassName = "RemoteEvent" },

	-- Demolition Gadgets ([Q] Active & Passive Mods)
	{ Name = "PurchaseOrEquipGadget", ClassName = "RemoteFunction" },
	{ Name = "ActivateGadget", ClassName = "RemoteEvent" },

	-- Patrol & Wanted Heat Remotes
	{ Name = "HeatUpdated", ClassName = "RemoteEvent" },
	{ Name = "HeatUpdate", ClassName = "RemoteEvent" },
	{ Name = "PoliceAlert", ClassName = "RemoteEvent" },
	{ Name = "PoliceBusted", ClassName = "RemoteEvent" },
	{ Name = "PlayerBusted", ClassName = "RemoteEvent" },
	{ Name = "ReportCopImpact", ClassName = "RemoteEvent" },

	-- Vehicle Control, Spawning & VFX Remotes
	{ Name = "VehicleEntered", ClassName = "RemoteEvent" },
	{ Name = "VehicleExited", ClassName = "RemoteEvent" },
	{ Name = "SpawnVehicle", ClassName = "RemoteEvent" },
	{ Name = "RequestSpawnVehicle", ClassName = "RemoteEvent" },
	{ Name = "SummonVehicle", ClassName = "RemoteEvent" },
	{ Name = "EnterNearestVehicle", ClassName = "RemoteEvent" },
	{ Name = "RepairVehicle", ClassName = "RemoteEvent" },
	{ Name = "RequestRepair", ClassName = "RemoteEvent" },
	{ Name = "VehicleRepaired", ClassName = "RemoteEvent" },
	{ Name = "VehicleDamage", ClassName = "RemoteEvent" },
	{ Name = "VehicleVFX", ClassName = "RemoteEvent" },
	{ Name = "ToggleHeadlights", ClassName = "RemoteEvent" },

	-- Garage, Upgrades, Gadgets, Car Customization & Profile Persistence Remotes
	{ Name = "OpenSpeedShop", ClassName = "RemoteEvent" },
	{ Name = "SpeedShopToggle", ClassName = "RemoteEvent" },
	{ Name = "GarageAction", ClassName = "RemoteEvent" },
	{ Name = "SpeedShopAction", ClassName = "RemoteEvent" },
	{ Name = "BuyUpgrade", ClassName = "RemoteEvent" },
	{ Name = "UpgradeVehicle", ClassName = "RemoteEvent" },
	{ Name = "UnlockVehicle", ClassName = "RemoteEvent" },
	{ Name = "PurchaseVehicle", ClassName = "RemoteEvent" },
	{ Name = "QuickUnlockNextVehicle", ClassName = "RemoteFunction" },
	{ Name = "EquipVehicle", ClassName = "RemoteEvent" },
	{ Name = "SelectVehicle", ClassName = "RemoteEvent" },
	{ Name = "SelectPaint", ClassName = "RemoteEvent" },
	{ Name = "CustomizeVehicle", ClassName = "RemoteFunction" },
	{ Name = "GarageNotification", ClassName = "RemoteEvent" },
	{ Name = "ProfileSync", ClassName = "RemoteEvent" },
	{ Name = "PurchaseUpgrade", ClassName = "RemoteFunction" },
	{ Name = "GetGarageData", ClassName = "RemoteFunction" },
	{ Name = "GetPlayerProfile", ClassName = "RemoteFunction" },

	-- Version 1.0 Progression & Monetization Remotes
	{ Name = "LevelUp", ClassName = "RemoteEvent" },
	{ Name = "XPGained", ClassName = "RemoteEvent" },
	{ Name = "GetProgressionTable", ClassName = "RemoteFunction" },
	{ Name = "RequestMonetizationPurchase", ClassName = "RemoteEvent" },
	{ Name = "MonetizationNotification", ClassName = "RemoteEvent" },
	{ Name = "GetMonetizationCatalog", ClassName = "RemoteFunction" },

	-- Character Creator & Avatar Wardrobe Remotes
	{ Name = "GetAvatarWardrobe", ClassName = "RemoteFunction" },
	{ Name = "EquipAvatarItem", ClassName = "RemoteFunction" },
	{ Name = "PurchaseAvatarItem", ClassName = "RemoteFunction" },
	{ Name = "ApplyCharacterPreset", ClassName = "RemoteEvent" },
	{ Name = "AvatarUpdated", ClassName = "RemoteEvent" },
	{ Name = "OpenAvatarEditor", ClassName = "RemoteEvent" },

	-- Legacy Retention Remotes (kept registered for backward compatibility)
	{ Name = "ClaimPlaytimeGift", ClassName = "RemoteFunction" },
	{ Name = "RequestRebirth", ClassName = "RemoteFunction" },

	-- First-Session Onboarding Tutorial (client <-> OnboardingTutorialService)
	{ Name = "TutorialEvent", ClassName = "RemoteEvent" },

	-- Wave 11 Alien Invasion Defense: Weapons, Safe Shelters, 4-Player Lobby & Story Movies
	{ Name = "FirePlayerWeapon", ClassName = "RemoteEvent" },
	{ Name = "WeaponFXBroadcast", ClassName = "RemoteEvent" },
	{ Name = "PurchaseOrEquipWeapon", ClassName = "RemoteFunction" },
	{ Name = "GetWeaponLoadout", ClassName = "RemoteFunction" },
	{ Name = "AlienWaveStateUpdated", ClassName = "RemoteEvent" },
	{ Name = "ShelterStatusUpdated", ClassName = "RemoteEvent" },
	{ Name = "PlayStoryMovie", ClassName = "RemoteEvent" },

	-- Wave 16 Dynamic District Side Missions & Versioned Opening Cinema Persistence
	{ Name = "SideMissionUpdated", ClassName = "RemoteEvent" },
	{ Name = "MarkIntroCinemaSeen", ClassName = "RemoteEvent" },

	-- Wave 18 Tactical Armor Vests, Connected Side-Story Chronicles & Milestones/Awards/Prizes System
	{ Name = "PurchaseOrEquipArmorVest", ClassName = "RemoteFunction" },
	{ Name = "GetMilestonesAndAwards", ClassName = "RemoteFunction" },
	{ Name = "ClaimMilestonePrize", ClassName = "RemoteFunction" },
	{ Name = "MilestoneUnlocked", ClassName = "RemoteEvent" },
	{ Name = "SideStoryStateUpdated", ClassName = "RemoteEvent" },
	{ Name = "SelectSideStoryArc", ClassName = "RemoteEvent" },

	-- Public Release In-Game Player Feedback & Beta Survey System
	{ Name = "SubmitPlayerFeedback", ClassName = "RemoteFunction" },

	-- 3D 4-Player Squad Matchmaking Booths & Walk-Up Command Lobby Remotes
	{ Name = "SquadDeployNow", ClassName = "RemoteEvent" },
	{ Name = "ReturnToCommandLobby", ClassName = "RemoteEvent" },

	-- Cloud v14 Civic Rescue Dispatches & Voluntary Alien Spacecraft Raid Side Missions
	{ Name = "StartCivicOrRaidSideMission", ClassName = "RemoteEvent" },
}

local SPEC_BY_NAME: { [string]: RemoteSpec } = {}
for _, spec in ipairs(REMOTE_SPECS) do
	SPEC_BY_NAME[spec.Name] = spec
end

local warnedUnregistered: { [string]: boolean } = {}
local function warnIfUnregistered(key: string)
	if not SPEC_BY_NAME[key] and not warnedUnregistered[key] then
		warnedUnregistered[key] = true
		warn("[Remotes] Unregistered remote requested: " .. tostring(key))
	end
end

local Remotes = {}
Remotes.Names = {} :: { [string]: string }
for _, spec in ipairs(REMOTE_SPECS) do
	Remotes.Names[spec.Name] = spec.Name
end

Remotes.Events = {} :: { [string]: RemoteEvent }
Remotes.Functions = {} :: { [string]: RemoteFunction }

local remotesFolder: Folder? = nil

local function normalizeName(arg1: any, arg2: any): string
	if type(arg1) == "table" and type(arg2) == "string" then
		return arg2
	end
	return tostring(arg1)
end

local function ensureFolder(): Folder
	if remotesFolder and remotesFolder.Parent then
		return remotesFolder
	end

	local existing = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if existing and existing:IsA("Folder") then
		remotesFolder = existing
		return existing
	end

	if IS_SERVER then
		local folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = ReplicatedStorage
		remotesFolder = folder
		return folder
	else
		local waited = ReplicatedStorage:WaitForChild(FOLDER_NAME, 10)
		if waited and waited:IsA("Folder") then
			remotesFolder = waited
			return waited
		end
		local fallback = Instance.new("Folder")
		fallback.Name = FOLDER_NAME
		fallback.Parent = ReplicatedStorage
		remotesFolder = fallback
		return fallback
	end
end

local function ensureRemote(name: string, className: ("RemoteEvent" | "RemoteFunction")?): Instance
	local folder = ensureFolder()
	local targetClass = className or (SPEC_BY_NAME[name] and SPEC_BY_NAME[name].ClassName) or "RemoteEvent"

	local existing = folder:FindFirstChild(name)
	if existing then
		return existing
	end

	if IS_SERVER then
		local inst = Instance.new(targetClass)
		inst.Name = name
		inst.Parent = folder
		return inst
	else
		local waited = folder:WaitForChild(name, 10)
		if waited then
			return waited
		end
		local inst = Instance.new(targetClass)
		inst.Name = name
		inst.Parent = folder
		return inst
	end
end

function Remotes.GetFolder(_self: any?): Folder
	return ensureFolder()
end

function Remotes.Get(arg1: any, arg2: any): any
	local name = normalizeName(arg1, arg2)
	warnIfUnregistered(name)
	return ensureRemote(name, nil)
end

function Remotes.GetEvent(arg1: any, arg2: any): RemoteEvent
	local name = normalizeName(arg1, arg2)
	warnIfUnregistered(name)
	local inst = ensureRemote(name, "RemoteEvent")
	return inst :: RemoteEvent
end

function Remotes.GetFunction(arg1: any, arg2: any): RemoteFunction
	local name = normalizeName(arg1, arg2)
	warnIfUnregistered(name)
	local inst = ensureRemote(name, "RemoteFunction")
	return inst :: RemoteFunction
end

function Remotes.Init(_self: any?)
	local folder = ensureFolder()
	Remotes.Folder = folder

	for _, spec in ipairs(REMOTE_SPECS) do
		local inst = ensureRemote(spec.Name, spec.ClassName)
		rawset(Remotes :: any, spec.Name, inst)
		if inst:IsA("RemoteEvent") then
			Remotes.Events[spec.Name] = inst
		elseif inst:IsA("RemoteFunction") then
			Remotes.Functions[spec.Name] = inst
		end
	end

	return Remotes
end

-- Auto-initialize on require so scripts can immediately access `Remotes.DamageDealt`, etc.
Remotes.Init()

-- Dynamic fallback lookup: logs an explicit warning when an unregistered remote is requested so typos never hide silently
setmetatable(Remotes :: any, {
	__index = function(tbl, key)
		if type(key) == "string" then
			warnIfUnregistered(key)
			local inst = ensureRemote(key, nil)
			rawset(tbl, key, inst)
			return inst
		end
		return nil
	end,
})

return Remotes

--!strict
--[[
	AvatarCustomizationService.script.luau
	World of Destruction (Ironhaven Edition v1.0)

	Manages player character customization, Free / Cash / Robux item unlocks, presets,
	ShowCreatorOnStartup persistence (default false), Ironhaven Driver Wardrobe Kiosk signage & ProximityPrompt,
	and live 3D character loadout application.
]]

local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AvatarCatalog = require(Shared:WaitForChild("AvatarCatalog"))

local function isMonetizationUnlocked(player: Player): boolean
	local at = tonumber(player:GetAttribute("MonetizationUnlockedAt"))
	if at == nil then
		return false
	end
	return os.time() >= at
end

local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
if not remotesFolder then
	local f = Instance.new("Folder")
	f.Name = "Remotes"
	f.Parent = ReplicatedStorage
	remotesFolder = f
end

local function ensureRemote(name: string, className: string): Instance
	local existing = (remotesFolder :: Folder):FindFirstChild(name)
	if existing then
		return existing
	end
	local r = Instance.new(className)
	r.Name = name
	r.Parent = remotesFolder
	return r
end

local function ensureBindableFunction(parent: Instance, name: string): BindableFunction
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("BindableFunction") then
		return existing
	end
	local bf = Instance.new("BindableFunction")
	bf.Name = name
	bf.Parent = parent
	return bf
end

local getAvatarWardrobeRF = ensureRemote("GetAvatarWardrobe", "RemoteFunction") :: RemoteFunction
local equipAvatarItemRF = ensureRemote("EquipAvatarItem", "RemoteFunction") :: RemoteFunction
local purchaseAvatarItemRF = ensureRemote("PurchaseAvatarItem", "RemoteFunction") :: RemoteFunction
local applyCharacterPresetRE = ensureRemote("ApplyCharacterPreset", "RemoteEvent") :: RemoteEvent
local avatarUpdatedRE = ensureRemote("AvatarUpdated", "RemoteEvent") :: RemoteEvent
local openAvatarEditorRE = ensureRemote("OpenAvatarEditor", "RemoteEvent") :: RemoteEvent

local SpendCashFunction = ensureBindableFunction(ServerStorage, "SpendCashFunction")
local GrantAvatarRobuxItemFunction = ensureBindableFunction(ServerStorage, "GrantAvatarRobuxItemFunction")

type PlayerAvatarState = {
	Loadout: AvatarCatalog.AvatarLoadout,
	Unlocked: { [string]: boolean },
	HasCustomized: boolean,
	ShowCreatorOnStartup: boolean,
}

local playerStates: { [Player]: PlayerAvatarState } = {}

local function getDefaultUnlocked(): { [string]: boolean }
	local unlocked: { [string]: boolean } = {}
	for id, item in pairs(AvatarCatalog.Items) do
		if item.Currency == "Free" then
			unlocked[id] = true
		end
	end
	return unlocked
end

local function getPlayerCash(player: Player): number
	local attrCash = player:GetAttribute("Cash")
	if typeof(attrCash) == "number" then
		return math.max(0, math.floor(attrCash))
	end
	local ls = player:FindFirstChild("leaderstats")
	local cashVal = ls and ls:FindFirstChild("Cash") :: IntValue?
	if cashVal then
		return math.max(0, math.floor(cashVal.Value))
	end
	return 0
end

local function trySpendCash(player: Player, amount: number, reason: string): boolean
	local cost = math.floor(amount)
	if cost <= 0 then
		return true
	end
	local cash = getPlayerCash(player)
	if cash < cost then
		return false
	end

	local ok, spent = pcall(function()
		return SpendCashFunction:Invoke(player, cost, reason)
	end)
	if ok and spent == true then
		return true
	end

	local fresh = getPlayerCash(player)
	if fresh < cost then
		return false
	end
	local remaining = fresh - cost
	player:SetAttribute("Cash", remaining)
	local ls = player:FindFirstChild("leaderstats")
	local cashVal = ls and ls:FindFirstChild("Cash") :: IntValue?
	if cashVal then
		cashVal.Value = remaining
	end
	return true
end

local function applyToCharacter(player: Player)
	local state = playerStates[player]
	if not state then
		return
	end
	local character = player.Character
	if not character then
		return
	end

	AvatarCatalog.ApplyLoadoutToCharacter(character, state.Loadout)
	local perks = AvatarCatalog.ComputePerks(state.Loadout)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.WalkSpeed = math.floor(16 * perks.SprintMult + 0.5)
		humanoid.UseJumpPower = true
		humanoid.JumpPower = math.floor(50 * perks.SprintMult + 0.5)
	end
end

local function syncStateToPlayer(player: Player)
	local state = playerStates[player]
	if not state then
		return
	end

	local perks = AvatarCatalog.ComputePerks(state.Loadout)
	player:SetAttribute("AvatarLoadoutJson", HttpService:JSONEncode(state.Loadout))
	player:SetAttribute("UnlockedAvatarItemsJson", HttpService:JSONEncode(state.Unlocked))
	player:SetAttribute("HasCustomizedCharacter", state.HasCustomized)
	player:SetAttribute("ShowCreatorOnStartup", state.ShowCreatorOnStartup == true)
	player:SetAttribute("AvatarPerkCashMult", perks.CashMult)
	player:SetAttribute("AvatarPerkXPMult", perks.XPMult)
	player:SetAttribute("AvatarPerkSprintMult", perks.SprintMult)

	applyToCharacter(player)
	avatarUpdatedRE:FireClient(player, {
		Loadout = state.Loadout,
		Unlocked = state.Unlocked,
		Perks = perks,
		HasCustomized = state.HasCustomized,
		ShowCreatorOnStartup = state.ShowCreatorOnStartup,
	})
end

local function initPlayer(player: Player)
	if playerStates[player] then
		return
	end
	local startupPref = player:GetAttribute("ShowCreatorOnStartup") == true
	local state: PlayerAvatarState = {
		Loadout = AvatarCatalog.GetDefaultLoadout(),
		Unlocked = getDefaultUnlocked(),
		HasCustomized = false,
		ShowCreatorOnStartup = startupPref,
	}
	playerStates[player] = state
	syncStateToPlayer(player)

	player.CharacterAdded:Connect(function()
		task.wait(0.15)
		applyToCharacter(player)
	end)
	if player.Character then
		task.spawn(function()
			task.wait(0.15)
			applyToCharacter(player)
		end)
	end
end

local function unlockMegaBundleForPlayer(player: Player)
	local state = playerStates[player]
	if not state then
		initPlayer(player)
		state = playerStates[player]
	end
	if not state then
		return
	end
	for id, _ in pairs(AvatarCatalog.Items) do
		state.Unlocked[id] = true
	end
	state.Unlocked[AvatarCatalog.VIPAvatarMegaBundle.Id] = true
	state.Loadout = {
		Outfit = "GoldenSovereignArmor",
		Headgear = "CrownOfDestruction",
		BackAccessory = "ArchangelChaosWings",
		HeldGear = "GoldenWreckingHammer",
		AuraTrail = "SupernovaChaosAura",
		SkinTone = state.Loadout.SkinTone or "SkinWarmTan",
	}
	state.HasCustomized = true
	syncStateToPlayer(player)
end

GrantAvatarRobuxItemFunction.OnInvoke = function(player: Player, productId: number): boolean
	if typeof(player) ~= "Instance" or not player:IsA("Player") or type(productId) ~= "number" or productId <= 0 then
		return false
	end
	if AvatarCatalog.VIPAvatarMegaBundle.ProductId == productId then
		unlockMegaBundleForPlayer(player)
		return true
	end
	local state = playerStates[player]
	if not state then
		initPlayer(player)
		state = playerStates[player]
	end
	if not state then
		return false
	end
	for itemId, item in pairs(AvatarCatalog.Items) do
		if item.ProductId == productId then
			state.Unlocked[itemId] = true
			local loadoutMap = state.Loadout :: any
			loadoutMap[item.Category] = itemId
			state.HasCustomized = true
			syncStateToPlayer(player)
			return true
		end
	end
	return false
end

getAvatarWardrobeRF.OnServerInvoke = function(player: Player)
	local state = playerStates[player]
	if not state then
		initPlayer(player)
		state = playerStates[player]
	end
	return {
		Loadout = state.Loadout,
		Unlocked = state.Unlocked,
		Perks = AvatarCatalog.ComputePerks(state.Loadout),
		HasCustomized = state.HasCustomized,
		ShowCreatorOnStartup = state.ShowCreatorOnStartup == true,
		Cash = getPlayerCash(player),
	}
end

equipAvatarItemRF.OnServerInvoke = function(player: Player, itemId: any)
	if typeof(itemId) ~= "string" then
		return { Success = false, Message = "Invalid item ID." }
	end
	local state = playerStates[player]
	if not state then
		return { Success = false, Message = "Profile not ready." }
	end
	local item = AvatarCatalog.Items[itemId]
	if not item then
		return { Success = false, Message = "Item not found in catalog." }
	end
	if not state.Unlocked[itemId] and item.Currency ~= "Free" then
		return { Success = false, Message = "Unlock this item first!" }
	end

	state.Unlocked[itemId] = true
	local loadoutMap = state.Loadout :: any
	loadoutMap[item.Category] = itemId
	state.HasCustomized = true
	syncStateToPlayer(player)
	return {
		Success = true,
		Message = "Equipped " .. item.Name .. "!",
		Loadout = state.Loadout,
		Unlocked = state.Unlocked,
	}
end

purchaseAvatarItemRF.OnServerInvoke = function(player: Player, itemId: any)
	if typeof(itemId) ~= "string" then
		return { Success = false, Message = "Invalid item ID." }
	end
	local state = playerStates[player]
	if not state then
		return { Success = false, Message = "Profile not ready." }
	end

	-- VIP Mega Bundle (599 Robux) -- NEVER free-grant on live servers when ProductId <= 0!
	if itemId == AvatarCatalog.VIPAvatarMegaBundle.Id then
		local bundle = AvatarCatalog.VIPAvatarMegaBundle
		if state.Unlocked[bundle.Id] then
			return { Success = true, Message = "VIP Mega Bundle already owned!" }
		end
		if not isMonetizationUnlocked(player) then
			return { Success = false, Message = "VIP Store unlocks after 5 minutes of play!" }
		end
		local prodId = tonumber(bundle.ProductId) or 0
		if prodId > 0 and not RunService:IsStudio() then
			pcall(function()
				MarketplaceService:PromptProductPurchase(player, prodId)
			end)
			return { Success = true, PromptedRobux = true, Message = "Complete Robux purchase in prompt!" }
		elseif RunService:IsStudio() and prodId <= 0 then
			unlockMegaBundleForPlayer(player)
			return {
				Success = true,
				Message = "[STUDIO SANDBOX] VIP ALL-ACCESS MEGA BUNDLE UNLOCKED!",
				Loadout = state.Loadout,
				Unlocked = state.Unlocked,
			}
		else
			return {
				Success = false,
				Message = "Available after store ID setup",
			}
		end
	end

	local item = AvatarCatalog.Items[itemId]
	if not item then
		return { Success = false, Message = "Unknown item." }
	end

	if state.Unlocked[itemId] or item.Currency == "Free" then
		state.Unlocked[itemId] = true
		local loadoutMap = state.Loadout :: any
		loadoutMap[item.Category] = itemId
		state.HasCustomized = true
		syncStateToPlayer(player)
		return {
			Success = true,
			Message = "Equipped " .. item.Name .. "!",
			Loadout = state.Loadout,
			Unlocked = state.Unlocked,
		}
	end

	if item.Currency == "Cash" then
		local cash = getPlayerCash(player)
		if not trySpendCash(player, item.Price, "Wardrobe_" .. itemId) then
			local shortfall = math.max(1, item.Price - cash)
			return {
				Success = false,
				Message = string.format("Need $%d more Cash for %s!", shortfall, item.Name),
			}
		end
		state.Unlocked[itemId] = true
		local loadoutMap = state.Loadout :: any
		loadoutMap[item.Category] = itemId
		state.HasCustomized = true
		syncStateToPlayer(player)
		return {
			Success = true,
			Message = string.format("Unlocked & Equipped %s (-$%d)!", item.Name, item.Price),
			Loadout = state.Loadout,
			Unlocked = state.Unlocked,
		}
	elseif item.Currency == "Robux" then
		if not isMonetizationUnlocked(player) then
			return { Success = false, Message = "Robux items unlock after 5 minutes of play!" }
		end
		local prodId = tonumber(item.ProductId) or 0
		if prodId > 0 and not RunService:IsStudio() then
			pcall(function()
				MarketplaceService:PromptProductPurchase(player, prodId)
			end)
			return { Success = true, PromptedRobux = true, Message = "Complete Robux purchase in prompt!" }
		elseif RunService:IsStudio() and prodId <= 0 then
			state.Unlocked[itemId] = true
			local loadoutMap = state.Loadout :: any
			loadoutMap[item.Category] = itemId
			state.HasCustomized = true
			syncStateToPlayer(player)
			return {
				Success = true,
				Message = string.format("[STUDIO SANDBOX] Unlocked %s (%d R$)!", item.Name, item.Price),
				Loadout = state.Loadout,
				Unlocked = state.Unlocked,
			}
		else
			return {
				Success = false,
				Message = "Available after store ID setup",
			}
		end
	end

	return { Success = false, Message = "Purchase failed." }
end

applyCharacterPresetRE.OnServerEvent:Connect(function(player: Player, presetId: any)
	local state = playerStates[player]
	if not state or typeof(presetId) ~= "string" then
		return
	end

	if presetId == "MarkCustomized" then
		state.HasCustomized = true
		syncStateToPlayer(player)
		return
	elseif presetId == "SetShowOnStartup_true" then
		state.ShowCreatorOnStartup = true
		player:SetAttribute("ShowCreatorOnStartup", true)
		return
	elseif presetId == "SetShowOnStartup_false" then
		state.ShowCreatorOnStartup = false
		player:SetAttribute("ShowCreatorOnStartup", false)
		return
	end

	for _, preset in ipairs(AvatarCatalog.Presets) do
		if preset.Id == presetId then
			for category, itemId in pairs(preset.Loadout) do
				local item = AvatarCatalog.Items[itemId]
				if item and (item.Currency == "Free" or state.Unlocked[itemId]) then
					state.Unlocked[itemId] = true
					local loadoutMap = state.Loadout :: any
					loadoutMap[category] = itemId
				end
			end
			state.HasCustomized = true
			syncStateToPlayer(player)
			break
		end
	end
end)

--------------------------------------------------------------------------------
-- Ironhaven Driver Wardrobe Kiosk (Nordic-Slate SurfaceGui Signage + ProximityPrompt)
--------------------------------------------------------------------------------
local function buildAvatarBoutiqueKiosk()
	local existing = Workspace:FindFirstChild("LeoAvatarBoutiqueKiosk")
	if existing then
		existing:Destroy()
	end

	local model = Instance.new("Model")
	model.Name = "LeoAvatarBoutiqueKiosk"

	local pad = Instance.new("Part")
	pad.Name = "BoutiquePlatform"
	pad.Size = Vector3.new(10, 0.24, 10)
	pad.Position = Vector3.new(-52, 0.58, 52)
	pad.Anchored = true
	pad.CanCollide = false
	pad.Material = Enum.Material.Neon
	pad.Transparency = 0.35
	pad.Color = Color3.fromRGB(88, 196, 236)
	pad.Parent = model

	local pedestal = Instance.new("Part")
	pedestal.Name = "BoutiqueKioskTower"
	pedestal.Size = Vector3.new(6.8, 7.6, 2.0)
	pedestal.Position = Vector3.new(-52, 4.25, 57)
	pedestal.Anchored = true
	pedestal.Material = Enum.Material.Metal
	pedestal.Color = Color3.fromRGB(18, 23, 31)
	pedestal.Parent = model
	model.PrimaryPart = pedestal

	local topTrim = Instance.new("Part")
	topTrim.Name = "BoutiqueNeonCrown"
	topTrim.Size = Vector3.new(7.1, 0.32, 2.25)
	topTrim.Position = Vector3.new(-52, 8.15, 57)
	topTrim.Anchored = true
	topTrim.CanCollide = false
	topTrim.Material = Enum.Material.Neon
	topTrim.Color = Color3.fromRGB(242, 178, 56)
	topTrim.Parent = model

	for _, face in ipairs({ Enum.NormalId.Front, Enum.NormalId.Back }) do
		local sg = Instance.new("SurfaceGui")
		sg.Name = "BoutiqueSign_" .. face.Name
		sg.Face = face
		sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		sg.PixelsPerStud = 36
		sg.LightInfluence = 0
		sg.Parent = pedestal

		local signBg = Instance.new("Frame")
		signBg.Size = UDim2.new(1, -16, 1, -16)
		signBg.Position = UDim2.fromOffset(8, 8)
		signBg.BackgroundColor3 = Color3.fromRGB(15, 19, 25)
		signBg.BorderSizePixel = 0
		signBg.Parent = sg
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 12)
		c.Parent = signBg
		local st = Instance.new("UIStroke")
		st.Color = Color3.fromRGB(88, 196, 236)
		st.Thickness = 2
		st.Parent = signBg

		local title = Instance.new("TextLabel")
		title.Name = "SignTitle"
		title.Size = UDim2.new(1, -20, 0.50, 0)
		title.Position = UDim2.new(0, 10, 0.14, 0)
		title.BackgroundTransparency = 1
		title.TextColor3 = Color3.fromRGB(238, 243, 249)
		title.Font = Enum.Font.GothamBlack
		title.TextScaled = true
		title.Text = "DRIVER WARDROBE [G]"
		title.Parent = signBg

		local sub = Instance.new("TextLabel")
		sub.Name = "SignSubtitle"
		sub.Size = UDim2.new(1, -24, 0.24, 0)
		sub.Position = UDim2.new(0, 12, 0.68, 0)
		sub.BackgroundTransparency = 1
		sub.TextColor3 = Color3.fromRGB(242, 178, 56)
		sub.Font = Enum.Font.GothamBold
		sub.TextScaled = true
		sub.Text = "OUTFITS  |  HELMETS  |  GEAR PERKS"
		sub.Parent = signBg
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "WardrobePrompt"
	prompt.ObjectText = "Driver Wardrobe"
	prompt.ActionText = "Customize Outfit"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 16
	prompt.RequiresLineOfSight = false
	prompt.Parent = pedestal

	prompt.Triggered:Connect(function(player: Player)
		openAvatarEditorRE:FireClient(player)
	end)

	model.Parent = Workspace
end

buildAvatarBoutiqueKiosk()

for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(initPlayer, player)
end
Players.PlayerAdded:Connect(initPlayer)
Players.PlayerRemoving:Connect(function(player: Player)
	playerStates[player] = nil
end)

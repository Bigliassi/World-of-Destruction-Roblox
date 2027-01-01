--!strict
-- Walkable 3D Human Warehouse Defense Command Center UI + 360° Urban Military Stronghold & 8-Crystal Defense HUD (Cloud Version 21):
--   - Zero Aim Assist: Pure crosshair precision with exact per-limb 3.0x-4.0x Headshot feedback!
--   - Unified Single-Button "MENU" Navigation (eliminates redundant Armory/Base/Shop/Options HUD clutter while keeping all tabs inside one clean dashboard!)
--   - 100% In-Place Reactive Modal Updates (zero destroyed buttons on ProfileUpdated/ShelterHP ticks, zero dropped clicks, zero cursor reset!)
--   - 10-Level Per-Weapon Upgrades + Weapon Max Mastery Bonuses on all 9 Blasters!
--   - 106-Level 8-Track Human-Made Stronghold Builder with Max-Level Base Bonuses on every track!
--   - Effortless Option Selection across Tablet (Touch), PC (Keyboard & Mouse), and PS5 (Gamepad D-Pad + Virtual Cursor + L1/R1/L2/R2)!
local ContentProvider = game:GetService("ContentProvider")
local GamepadService = game:GetService("GamepadService")
local GuiService = game:GetService("GuiService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Core.Config)
local Remotes = require(ReplicatedStorage.Core.Remotes)
local UIStyle = require(ReplicatedStorage.Core.UIStyle)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local coreShared = ReplicatedStorage:WaitForChild("Core")

local BASE_X = Config.Fortress.CenterX
local BASE_Z = Config.Fortress.CenterZ

local defaultWeaponLevels: { [string]: number } = {}
for _, w in Config.Weapons do
	defaultWeaponLevels[w.Id] = 1
end

local profile: any = {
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
	WeaponLevels = defaultWeaponLevels,
	OwnedArmors = { ScoutVest = true },
	OwnedGrenades = { FragGrenade = true },
	OwnedPasses = {},
	ClaimedRewards = {},
	Upgrades = { BlasterPower = 0, RapidFire = 0, DefenderArmor = 0, ShelterCore = 0 },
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
}

local activeModal: string? = nil
local lastMainMenuTab: string = "Loadout"
local activeShopTab: "Boxes" | "Premium" | "Cash" = "Boxes"
local activeLoadoutTab: "Weapons" | "Armors" | "Grenades" = "Weapons"
local inFlightActions: { [string]: boolean } = {}
local latestWipeInfo: any = nil
local latestPodState: any = nil
local defaultModalFocus: GuiObject? = nil
local activeModalRefreshInPlace: (() -> ())? = nil
local headerCashTextRef: TextLabel? = nil

local MAIN_MENU_ORDER: { string } = { "Loadout", "Base", "Shop", "Rewards", "Options" }

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "CoreGameUI"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = false
screenGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
screenGui.DisplayOrder = 15
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = playerGui

-- High-visibility Golden Selection Frame for PS5 / Console TV Couch Distance
local gamepadSelectionRing = Instance.new("Frame")
gamepadSelectionRing.Name = "GamepadSelectionRing"
gamepadSelectionRing.Size = UDim2.new(1, 8, 1, 8)
gamepadSelectionRing.Position = UDim2.fromOffset(-4, -4)
gamepadSelectionRing.BackgroundTransparency = 1
UIStyle.addCorner(gamepadSelectionRing, 14)
local selRingStroke = UIStyle.addStroke(gamepadSelectionRing, UIStyle.Colors.GoldTop, 3.6)
selRingStroke.Transparency = 0
pcall(function()
	(playerGui :: any).SelectionImageObject = gamepadSelectionRing
end)

local uiScale = Instance.new("UIScale")
uiScale.Parent = screenGui

local topLeftBoxRef: Frame? = nil
local cityStatusRef: Frame? = nil
local miniMapFrameRef: Frame? = nil

local function applyTopLeftSafeOffset()
	local sc = math.max(0.56, uiScale.Scale)
	local topY = math.max(66, math.ceil(62 / sc))
	if topLeftBoxRef then
		topLeftBoxRef.Position = UDim2.fromOffset(20, topY)
	end
	if cityStatusRef then
		cityStatusRef.Position = UDim2.fromOffset(16, topY)
	end
	if miniMapFrameRef then
		miniMapFrameRef.Position = UDim2.fromOffset(16, topY + 92)
	end
end

local function updateScale()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local h = cam.ViewportSize.Y
	local w = cam.ViewportSize.X
	local base = math.min(w / 1280, h / 720)
	uiScale.Scale = math.clamp(base, 0.56, 1.24)
	applyTopLeftSafeOffset()
end
if Workspace.CurrentCamera then
	Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	updateScale()
end

local function constrainTextSize(lbl: TextLabel | TextButton, maxPx: number, minPx: number?)
	lbl.TextScaled = true
	local existing = lbl:FindFirstChildOfClass("UITextSizeConstraint")
	local tc = existing or Instance.new("UITextSizeConstraint")
	tc.MaxTextSize = maxPx
	tc.MinTextSize = minPx or 9
	tc.Parent = lbl
end

local function attachGamepadGlyph(host: GuiObject, keyCode: Enum.KeyCode, anchor: Vector2, pos: UDim2, sizePx: number): ImageLabel
	local img = Instance.new("ImageLabel")
	img.Name = "GamepadGlyph_" .. keyCode.Name
	img.AnchorPoint = anchor
	img.Position = pos
	img.Size = UDim2.fromOffset(sizePx, sizePx)
	img.BackgroundTransparency = 1
	img.ScaleType = Enum.ScaleType.Fit
	img.Visible = false
	img.ZIndex = host.ZIndex + 3
	local ok, asset = pcall(function()
		return UserInputService:GetImageForKeyCode(keyCode)
	end)
	if ok and type(asset) == "string" and asset ~= "" then
		img.Image = asset
	end
	img.Parent = host
	return img
end

local gamepadGlyphRegistry: { { Image: ImageLabel, KeyCode: Enum.KeyCode } } = {}
local function registerGlyph(host: GuiObject, keyCode: Enum.KeyCode, anchor: Vector2, pos: UDim2, sizePx: number): ImageLabel
	local g = attachGamepadGlyph(host, keyCode, anchor, pos, sizePx)
	table.insert(gamepadGlyphRegistry, { Image = g, KeyCode = keyCode })
	return g
end

local function refreshGamepadGlyphs()
	local isPad = (UserInputService.PreferredInput == Enum.PreferredInput.Gamepad)
	-- Drop glyphs whose buttons were destroyed (modals rebuilt), so the list never grows forever.
	for i = #gamepadGlyphRegistry, 1, -1 do
		if gamepadGlyphRegistry[i].Image.Parent == nil then
			table.remove(gamepadGlyphRegistry, i)
		end
	end
	for _, entry in gamepadGlyphRegistry do
		if entry.Image.Parent then
			if isPad then
				local ok, asset = pcall(function()
					return UserInputService:GetImageForKeyCode(entry.KeyCode)
				end)
				if ok and type(asset) == "string" and asset ~= "" then
					entry.Image.Image = asset
				end
			end
			entry.Image.Visible = isPad and (entry.Image.Image ~= "")
		end
	end
end

local refreshAll: () -> () = function() end
local setModal: (name: string?) -> () = function() end
local showToastLater: (msg: string, tone: string?) -> () = function() end

local function openUnifiedMenu()
	if activeModal ~= nil and table.find(MAIN_MENU_ORDER, activeModal) ~= nil then
		setModal(nil)
	else
		setModal(lastMainMenuTab)
	end
end

local function triggerManualReload()
	local n = (tonumber(player:GetAttribute("ReloadTrigger")) or 0) + 1
	player:SetAttribute("ReloadTrigger", n)
end

local function triggerToggleSprint()
	local n = (tonumber(player:GetAttribute("ToggleSprintTrigger")) or 0) + 1
	player:SetAttribute("ToggleSprintTrigger", n)
end

local function triggerThrowGrenade()
	local n = (tonumber(player:GetAttribute("ThrowGrenadeTrigger")) or 0) + 1
	player:SetAttribute("ThrowGrenadeTrigger", n)
end

local function toggleCameraView()
	local cur = tostring(player:GetAttribute("CameraView") or "FirstPerson")
	player:SetAttribute("CameraView", if cur == "FirstPerson" then "ThirdPerson" else "FirstPerson")
end

local function getPreferredDifficulty(): Config.DifficultyId
	return Config.normalizeDifficulty(profile.PreferredDifficulty or player:GetAttribute("PreferredDifficulty"))
end

local function getActiveCityDifficulty(): Config.DifficultyId
	return Config.normalizeDifficulty(coreShared:GetAttribute("Difficulty") or getPreferredDifficulty())
end

local function selectDifficultyChoice(diffId: Config.DifficultyId, fromPod: boolean)
	local normalized = Config.normalizeDifficulty(diffId)
	if fromPod and latestPodState and latestPodState.IsHost == false then
		showToastLater("Only the Squad Leader picks the difficulty!", "Gold")
		return
	end
	profile.PreferredDifficulty = normalized
	if latestPodState and latestPodState.InPod == true then
		latestPodState.SelectedDifficulty = normalized
	end
	Remotes.StageAction:FireServer(if fromPod then "SelectPodDifficulty" else "SelectDifficulty", normalized)
	refreshAll()
	if activeModalRefreshInPlace then
		activeModalRefreshInPlace()
	end
end

local function cycleDifficultyChoice(fromPod: boolean)
	local cur = if fromPod and latestPodState and latestPodState.SelectedDifficulty
		then Config.normalizeDifficulty(latestPodState.SelectedDifficulty)
		else getPreferredDifficulty()
	local idx = table.find(Config.DifficultyOrder, cur) or 1
	local nextDiff = Config.DifficultyOrder[(idx % #Config.DifficultyOrder) + 1]
	selectDifficultyChoice(nextDiff, fromPod)
end

local function getEffectiveStrongholdLevel(trackId: string, startLv: number): number
	local ownLv = startLv
	if type(profile.Shelter) == "table" then
		ownLv = tonumber(profile.Shelter[trackId]) or startLv
	end
	if tostring(player:GetAttribute("Location") or "Hangar") == "City" then
		local sharedLv = tonumber(coreShared:GetAttribute("Shelter" .. trackId)) or 0
		return math.max(ownLv, sharedLv)
	end
	return ownLv
end

local function sumProfileStrongholdLevels(s: any): number
	if type(s) ~= "table" then
		s = {}
	end
	local inCity = (tostring(player:GetAttribute("Location") or "Hangar") == "City")
	local total = 0
	for _, track in Config.ShelterTracks do
		local ownLv = tonumber(s[track.Id]) or track.StartLevel
		if inCity then
			local sharedLv = tonumber(coreShared:GetAttribute("Shelter" .. track.Id)) or 0
			ownLv = math.max(ownLv, sharedLv)
		end
		total += ownLv
	end
	return total
end

local function getWeaponLevelFromProfile(weaponId: string): number
	if type(profile.WeaponLevels) == "table" then
		local lv = tonumber(profile.WeaponLevels[weaponId])
		if lv then
			return math.clamp(math.floor(lv), 1, Config.WeaponMaxLevel)
		end
	end
	return 1
end

-- Crimson Non-Obstructive Damage Edge Vignette when hit by Alien Attacks
local damageVignette = Instance.new("Frame")
damageVignette.Name = "DamageEdgeVignette"
damageVignette.Size = UDim2.fromScale(1, 1)
damageVignette.BackgroundTransparency = 1
damageVignette.Visible = false
damageVignette.ZIndex = 50
damageVignette.Parent = screenGui
UIStyle.addCorner(damageVignette, 18)
local damageStroke = UIStyle.addStroke(damageVignette, Color3.fromRGB(255, 62, 74), 9, 0.15)

local dmgToken = 0
Remotes.PlayerDamaged.OnClientEvent:Connect(function()
	dmgToken += 1
	local myToken = dmgToken
	damageVignette.Visible = true
	damageStroke.Thickness = 10
	damageStroke.Transparency = 0.12
	TweenService:Create(damageStroke, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Thickness = 2,
		Transparency = 1,
	}):Play()
	task.delay(0.30, function()
		if dmgToken == myToken then
			damageVignette.Visible = false
		end
	end)
end)

local toastLabel = Instance.new("TextLabel")
toastLabel.Name = "ToastBanner"
toastLabel.AnchorPoint = Vector2.new(0.5, 0)
toastLabel.Position = UDim2.new(0.5, 0, 0, 162)
toastLabel.Size = UDim2.fromOffset(490, 38)
toastLabel.BackgroundColor3 = UIStyle.Colors.PanelHeader
toastLabel.Font = Enum.Font.GothamBlack
toastLabel.TextColor3 = UIStyle.Colors.TextGold
toastLabel.Text = ""
toastLabel.Visible = false
toastLabel.ZIndex = 60
toastLabel.Parent = screenGui
constrainTextSize(toastLabel, 15, 10)
UIStyle.addCorner(toastLabel, 12)
UIStyle.addStroke(toastLabel, UIStyle.Colors.GoldTop, 2)
UIStyle.addTextStroke(toastLabel, 1.6)

local toastToken = 0
local podPopupRef: Frame? = nil
local modalHostRef: Frame? = nil
local function updateToastPosition()
	local yOff = if modalHostRef ~= nil and modalHostRef.Visible
		then 10
		elseif podPopupRef ~= nil and podPopupRef.Visible then 330
		else 162
	toastLabel.Position = UDim2.new(0.5, 0, 0, yOff)
end
local function showToast(msg: string, tone: string?)
	toastToken += 1
	local myToken = toastToken
	-- Keep toasts above open modals and below the squad bay window so they never cover buttons.
	updateToastPosition()
	toastLabel.Text = msg
	toastLabel.TextColor3 = if tone == "Red"
		then Color3.fromRGB(255, 118, 118)
		elseif tone == "Green" then UIStyle.Colors.TextCash
		else UIStyle.Colors.TextGold
	toastLabel.Visible = true
	task.delay(2.5, function()
		if toastToken == myToken then
			toastLabel.Visible = false
		end
	end)
end

Remotes.Toast.OnClientEvent:Connect(function(msg: any, tone: any)
	if type(msg) == "string" then
		showToast(msg, if type(tone) == "string" then tone else nil)
	end
end)
showToastLater = showToast

-- Not enough game cash: open the CASH tab so the player can choose (never pops a Robux window by itself).
local function promptRobuxShortfall(missingCash: number)
	local pack = Config.getCashPackForShortfall(missingCash)
	activeShopTab = "Cash"
	setModal("Shop")
	showToast(
		string.format("Need $%s more! Play waves or get %s (%d R$)", UIStyle.formatComma(missingCash), pack.Name, pack.PriceRobux),
		"Gold"
	)
end

-- Per-key non-blocking shop invocation: never drops clicks on other items and never resets cursor!
local function invokeShop(category: string, itemId: string): boolean
	local actionKey = category .. ":" .. itemId
	if inFlightActions[actionKey] then
		return false
	end
	inFlightActions[actionKey] = true
	local ok, success, message = pcall(function()
		return Remotes.ShopAction:InvokeServer(category, itemId)
	end)
	inFlightActions[actionKey] = nil
	if ok and type(message) == "string" then
		local missingStr = string.match(message, "^NEED_CASH:(%d+)$")
		if missingStr then
			promptRobuxShortfall(tonumber(missingStr) or 500)
			return false
		elseif message ~= "" and message ~= "ROBUX_ONLY" then
			showToast(message, if success then "Green" else "Red")
		end
	end
	if ok and success == true then
		refreshAll()
		if activeModalRefreshInPlace then
			activeModalRefreshInPlace()
		end
		return true
	end
	return false
end

-- =========================================================
-- 1. WALKABLE 3D HUMAN WAREHOUSE COMMAND LOBBY OVERLAY
-- =========================================================
local hangarRoot = Instance.new("Frame")
hangarRoot.Name = "HangarScreen"
hangarRoot.Size = UDim2.fromScale(1, 1)
hangarRoot.BackgroundTransparency = 1
hangarRoot.Parent = screenGui

local lobbyStepBanner = Instance.new("Frame")
lobbyStepBanner.Name = "LobbyStepBanner"
lobbyStepBanner.AnchorPoint = Vector2.new(0.5, 0)
lobbyStepBanner.Position = UDim2.new(0.5, 0, 0, 12)
lobbyStepBanner.Size = UDim2.fromOffset(624, 36)
lobbyStepBanner.BackgroundColor3 = UIStyle.Colors.PanelHeader
lobbyStepBanner.BackgroundTransparency = 0.08
lobbyStepBanner.Parent = hangarRoot
UIStyle.addCorner(lobbyStepBanner, 12)
UIStyle.addStroke(lobbyStepBanner, UIStyle.Colors.GoldTop, 2.0)

local lobbyStepLbl = Instance.new("TextLabel")
lobbyStepLbl.Position = UDim2.fromOffset(14, 0)
lobbyStepLbl.Size = UDim2.new(1, -28, 1, 0)
lobbyStepLbl.BackgroundTransparency = 1
lobbyStepLbl.Font = Enum.Font.GothamBlack
lobbyStepLbl.TextWrapped = false
lobbyStepLbl.TextColor3 = UIStyle.Colors.TextWhite
lobbyStepLbl.Text = "ARMORY (LEFT)   •   FORTIFICATIONS (RIGHT)   •   SQUAD BAY TO PLAY"
lobbyStepLbl.Parent = lobbyStepBanner
constrainTextSize(lobbyStepLbl, 13, 8)
UIStyle.addTextStroke(lobbyStepLbl, 1.5)

local topLeftBox = Instance.new("Frame")
topLeftBox.Name = "UnitHeader"
topLeftBox.Position = UDim2.fromOffset(20, 66)
topLeftBox.Size = UDim2.fromOffset(338, 148)
topLeftBox.BackgroundTransparency = 1
topLeftBox.Parent = hangarRoot
topLeftBoxRef = topLeftBox

local hangarViewBtn = Instance.new("TextButton")
hangarViewBtn.Name = "ViewModeBtn"
hangarViewBtn.Position = UDim2.fromOffset(0, 0)
hangarViewBtn.Size = UDim2.fromOffset(172, 52)
hangarViewBtn.BackgroundColor3 = UIStyle.Colors.CardDark
hangarViewBtn.BackgroundTransparency = 0.08
hangarViewBtn.Font = Enum.Font.GothamBlack
hangarViewBtn.TextColor3 = UIStyle.Colors.TextWhite
hangarViewBtn.Text = "CAM: 1ST PERSON"
hangarViewBtn.Parent = topLeftBox
constrainTextSize(hangarViewBtn, 13, 10)
UIStyle.addCorner(hangarViewBtn, 11)
UIStyle.addStroke(hangarViewBtn, UIStyle.Colors.StrokeDark, 2.0)
UIStyle.addTextStroke(hangarViewBtn, 1.3)
hangarViewBtn.Activated:Connect(toggleCameraView)

local hangarRunBtn = Instance.new("TextButton")
hangarRunBtn.Name = "LobbyRunBtn"
hangarRunBtn.Position = UDim2.fromOffset(180, 0)
hangarRunBtn.Size = UDim2.fromOffset(152, 52)
hangarRunBtn.BackgroundColor3 = UIStyle.Colors.CardSlate
hangarRunBtn.Font = Enum.Font.GothamBlack
hangarRunBtn.TextColor3 = UIStyle.Colors.TextWhite
hangarRunBtn.Text = "RUN: OFF"
hangarRunBtn.Parent = topLeftBox
constrainTextSize(hangarRunBtn, 13, 10)
UIStyle.addCorner(hangarRunBtn, 11)
local hangarRunStroke = UIStyle.addStroke(hangarRunBtn, UIStyle.Colors.StrokeDark, 2.0)
UIStyle.addTextStroke(hangarRunBtn, 1.3)
registerGlyph(hangarRunBtn, Enum.KeyCode.ButtonL3, Vector2.new(1, 0.5), UDim2.new(1, -6, 0.5, 0), 20)
hangarRunBtn.Activated:Connect(triggerToggleSprint)

local unitNameLabel = Instance.new("TextLabel")
unitNameLabel.Position = UDim2.fromOffset(0, 56)
unitNameLabel.Size = UDim2.fromOffset(336, 32)
unitNameLabel.BackgroundTransparency = 1
unitNameLabel.Font = Enum.Font.GothamBlack
unitNameLabel.TextXAlignment = Enum.TextXAlignment.Left
unitNameLabel.TextColor3 = UIStyle.Colors.TextWhite
unitNameLabel.Text = "PULSE PISTOL  (LV.1)"
unitNameLabel.Parent = topLeftBox
constrainTextSize(unitNameLabel, 24, 13)
UIStyle.addTextStroke(unitNameLabel, 2.2)

local unitRarityLabel = Instance.new("TextLabel")
unitRarityLabel.Position = UDim2.fromOffset(0, 89)
unitRarityLabel.Size = UDim2.fromOffset(336, 19)
unitRarityLabel.BackgroundTransparency = 1
unitRarityLabel.Font = Enum.Font.GothamBlack
unitRarityLabel.TextSize = 13
unitRarityLabel.TextXAlignment = Enum.TextXAlignment.Left
unitRarityLabel.TextColor3 = UIStyle.Colors.TextMuted
unitRarityLabel.Text = "RECON BELT  -  CASH x1.0"
unitRarityLabel.TextTruncate = Enum.TextTruncate.None
unitRarityLabel.Parent = topLeftBox
UIStyle.addTextStroke(unitRarityLabel, 1.5)

local xpTextLabel = Instance.new("TextLabel")
xpTextLabel.Position = UDim2.fromOffset(0, 110)
xpTextLabel.Size = UDim2.fromOffset(280, 16)
xpTextLabel.BackgroundTransparency = 1
xpTextLabel.Font = Enum.Font.GothamBold
xpTextLabel.TextSize = 12
xpTextLabel.TextXAlignment = Enum.TextXAlignment.Left
xpTextLabel.TextColor3 = Color3.fromRGB(214, 224, 240)
xpTextLabel.Text = "LV. 1  -  CHECKPOINT WAVE 1"
xpTextLabel.Parent = topLeftBox
UIStyle.addTextStroke(xpTextLabel, 1.3)

local xpBarBg = Instance.new("Frame")
xpBarBg.Position = UDim2.fromOffset(0, 129)
xpBarBg.Size = UDim2.fromOffset(196, 8)
xpBarBg.BackgroundColor3 = UIStyle.Colors.CardDark
xpBarBg.Parent = topLeftBox
UIStyle.addCorner(xpBarBg, 4)
UIStyle.addStroke(xpBarBg, UIStyle.Colors.StrokeDark, 1.4)

local xpBarFill = Instance.new("Frame")
xpBarFill.Size = UDim2.fromScale(0.15, 1)
xpBarFill.BackgroundColor3 = UIStyle.Colors.GoldTop
xpBarFill.BorderSizePixel = 0
xpBarFill.Parent = xpBarBg
UIStyle.addCorner(xpBarFill, 4)

-- Top-Right Direct Armory Upgrades
local topRightPanel = Instance.new("Frame")
topRightPanel.Name = "UpgradePanel"
topRightPanel.AnchorPoint = Vector2.new(1, 0)
topRightPanel.Position = UDim2.new(1, -20, 0, 14)
topRightPanel.Size = UDim2.fromOffset(288, 304)
topRightPanel.BackgroundTransparency = 1
topRightPanel.Parent = hangarRoot

local cashPill = Instance.new("TextButton")
cashPill.Name = "CashPillBtn"
cashPill.Size = UDim2.new(1, 0, 0, 52)
cashPill.BackgroundColor3 = UIStyle.Colors.CardDark
cashPill.BackgroundTransparency = 0.08
cashPill.Text = ""
cashPill.Parent = topRightPanel
UIStyle.addCorner(cashPill, 14)
UIStyle.addStroke(cashPill, UIStyle.Colors.StrokeDark, 2.2)

UIStyle.makeCashIcon(cashPill, 28, UDim2.new(0, 12, 0.5, 0))

local hangarCashText = Instance.new("TextLabel")
hangarCashText.Position = UDim2.fromOffset(48, 0)
hangarCashText.Size = UDim2.new(1, -94, 1, 0)
hangarCashText.BackgroundTransparency = 1
hangarCashText.Font = Enum.Font.GothamBlack
hangarCashText.TextXAlignment = Enum.TextXAlignment.Left
hangarCashText.TextColor3 = UIStyle.Colors.TextCash
hangarCashText.Text = "$250"
hangarCashText.Parent = cashPill
constrainTextSize(hangarCashText, 21, 12)
UIStyle.addTextStroke(hangarCashText, 1.8)

local addCashBadge = Instance.new("TextLabel")
addCashBadge.Name = "AddCashBadge"
addCashBadge.AnchorPoint = Vector2.new(1, 0.5)
addCashBadge.Position = UDim2.new(1, -8, 0.5, 0)
addCashBadge.Size = UDim2.fromOffset(32, 32)
addCashBadge.BackgroundColor3 = UIStyle.Colors.GreenTop
addCashBadge.Font = Enum.Font.GothamBlack
addCashBadge.TextSize = 20
addCashBadge.TextColor3 = Color3.new(1, 1, 1)
addCashBadge.Text = "+"
addCashBadge.Parent = cashPill
UIStyle.addCorner(addCashBadge, 16)
UIStyle.addStroke(addCashBadge, UIStyle.Colors.StrokeDark, 1.8)
UIStyle.addTextStroke(addCashBadge, 1.5)

cashPill.Activated:Connect(function()
	activeShopTab = "Cash"
	setModal("Shop")
end)

type UpgradeRowUI = {
	Row: Frame,
	FracLabel: TextLabel,
	Fill: Frame,
	BuyBtn: TextButton,
}
local upgradeRows: { [string]: UpgradeRowUI } = {}

for idx, track in Config.UpgradeTracks do
	local row = Instance.new("Frame")
	row.Name = "Upgrade_" .. track.Id
	row.Position = UDim2.fromOffset(0, 60 + (idx - 1) * 61)
	row.Size = UDim2.new(1, 0, 0, 56)
	row.BackgroundColor3 = UIStyle.Colors.CardDark
	row.BackgroundTransparency = 0.10
	row.Parent = topRightPanel
	UIStyle.addCorner(row, 12)
	UIStyle.addStroke(row, UIStyle.Colors.StrokeDark, 2.0)

	local badge = Instance.new("Frame")
	badge.AnchorPoint = Vector2.new(0, 0.5)
	badge.Position = UDim2.new(0, 10, 0.5, 0)
	badge.Size = UDim2.fromOffset(26, 26)
	badge.BackgroundColor3 = track.Color
	badge.Parent = row
	UIStyle.addCorner(badge, 8)
	UIStyle.addStroke(badge, UIStyle.Colors.StrokeDark, 1.6)

	local badgeLetter = Instance.new("TextLabel")
	badgeLetter.Size = UDim2.fromScale(1, 1)
	badgeLetter.BackgroundTransparency = 1
	badgeLetter.Font = Enum.Font.GothamBlack
	badgeLetter.TextSize = 13
	badgeLetter.TextColor3 = Color3.new(1, 1, 1)
	badgeLetter.Text = string.sub(track.Name, 1, 1)
	badgeLetter.Parent = badge
	UIStyle.addTextStroke(badgeLetter, 1.3)

	local nameLbl = Instance.new("TextLabel")
	nameLbl.Position = UDim2.fromOffset(42, 7)
	nameLbl.Size = UDim2.fromOffset(106, 17)
	nameLbl.BackgroundTransparency = 1
	nameLbl.Font = Enum.Font.GothamBlack
	nameLbl.TextSize = 12
	nameLbl.TextXAlignment = Enum.TextXAlignment.Left
	nameLbl.TextColor3 = UIStyle.Colors.TextWhite
	nameLbl.Text = track.Name
	nameLbl.Parent = row
	UIStyle.addTextStroke(nameLbl, 1.3)

	local fracLbl = Instance.new("TextLabel")
	fracLbl.Position = UDim2.fromOffset(146, 7)
	fracLbl.Size = UDim2.fromOffset(36, 17)
	fracLbl.BackgroundTransparency = 1
	fracLbl.Font = Enum.Font.GothamBold
	fracLbl.TextSize = 12
	fracLbl.TextXAlignment = Enum.TextXAlignment.Right
	fracLbl.TextColor3 = UIStyle.Colors.TextMuted
	fracLbl.Text = "1/5"
	fracLbl.Parent = row

	local barBg = Instance.new("Frame")
	barBg.Position = UDim2.fromOffset(42, 31)
	barBg.Size = UDim2.fromOffset(140, 9)
	barBg.BackgroundColor3 = UIStyle.Colors.TickEmpty
	barBg.Parent = row
	UIStyle.addCorner(barBg, 4)

	local barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(0.2, 1)
	barFill.BackgroundColor3 = track.Color
	barFill.BorderSizePixel = 0
	barFill.Parent = barBg
	UIStyle.addCorner(barFill, 4)

	local buyBtn = Instance.new("TextButton")
	buyBtn.Name = "UpgradeBtn_" .. track.Id
	buyBtn.AnchorPoint = Vector2.new(1, 0.5)
	buyBtn.Position = UDim2.new(1, -5, 0.5, 0)
	buyBtn.Size = UDim2.fromOffset(90, 50)
	buyBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
	buyBtn.Font = Enum.Font.GothamBlack
	buyBtn.TextColor3 = Color3.new(1, 1, 1)
	buyBtn.Text = "$180"
	buyBtn.Parent = row
	constrainTextSize(buyBtn, 14, 10)
	UIStyle.addCorner(buyBtn, 10)
	UIStyle.addStroke(buyBtn, UIStyle.Colors.StrokeDark, 1.8)
	UIStyle.addTextStroke(buyBtn, 1.4)

	buyBtn.Activated:Connect(function()
		invokeShop("Upgrade", track.Id)
	end)

	upgradeRows[track.Id] = {
		Row = row,
		FracLabel = fracLbl,
		Fill = barFill,
		BuyBtn = buyBtn,
	}
end

-- ============================================================================
-- 4-PLAYER SQUAD BAY SETUP WINDOW (Private Per-Squad Match Launcher!)
-- ============================================================================
local podPopup = Instance.new("Frame")
podPopup.Name = "SquadPodPopup"
podPopup.AnchorPoint = Vector2.new(0.5, 0)
podPopup.Position = UDim2.new(0.5, 0, 0, 52)
podPopup.Size = UDim2.fromOffset(572, 266)
podPopup.BackgroundColor3 = UIStyle.Colors.PanelHeader
podPopup.BackgroundTransparency = 0.03
podPopup.Visible = false
podPopup.ZIndex = 30
podPopup.Parent = hangarRoot
podPopupRef = podPopup
UIStyle.addCorner(podPopup, 18)
local podPopupStroke = UIStyle.addStroke(podPopup, UIStyle.Colors.GoldTop, 2.8)

local podHeaderLbl = Instance.new("TextLabel")
podHeaderLbl.Position = UDim2.fromOffset(16, 7)
podHeaderLbl.Size = UDim2.new(1, -32, 0, 22)
podHeaderLbl.BackgroundTransparency = 1
podHeaderLbl.Font = Enum.Font.GothamBlack
podHeaderLbl.TextWrapped = false
podHeaderLbl.TextColor3 = UIStyle.Colors.TextGold
podHeaderLbl.Text = "SQUAD BAY 1  •  CHOOSE PLAYERS & DIFFICULTY, THEN CLICK START"
podHeaderLbl.ZIndex = 31
podHeaderLbl.Parent = podPopup
constrainTextSize(podHeaderLbl, 15, 9)
UIStyle.addTextStroke(podHeaderLbl, 1.6)

local podMaxRow = Instance.new("Frame")
podMaxRow.Name = "PodMaxPlayersRow"
podMaxRow.Position = UDim2.fromOffset(14, 34)
podMaxRow.Size = UDim2.new(1, -28, 0, 44)
podMaxRow.BackgroundTransparency = 1
podMaxRow.ZIndex = 31
podMaxRow.Parent = podPopup

local podMaxLabel = Instance.new("TextLabel")
podMaxLabel.Position = UDim2.fromOffset(2, 0)
podMaxLabel.Size = UDim2.fromOffset(118, 44)
podMaxLabel.BackgroundTransparency = 1
podMaxLabel.Font = Enum.Font.GothamBlack
podMaxLabel.TextXAlignment = Enum.TextXAlignment.Left
podMaxLabel.TextColor3 = UIStyle.Colors.TextMuted
podMaxLabel.Text = "PLAYERS:"
podMaxLabel.ZIndex = 32
podMaxLabel.Parent = podMaxRow
constrainTextSize(podMaxLabel, 13, 10)
UIStyle.addTextStroke(podMaxLabel, 1.3)

local podMaxButtons: { [number]: { Btn: TextButton, Stroke: UIStroke } } = {}
for pCount = 1, 4 do
	local mBtn = Instance.new("TextButton")
	mBtn.Name = "PodMax_" .. tostring(pCount)
	mBtn.Position = UDim2.fromOffset(122 + (pCount - 1) * 107, 2)
	mBtn.Size = UDim2.fromOffset(100, 40)
	mBtn.BackgroundColor3 = UIStyle.Colors.CardDark
	mBtn.Font = Enum.Font.GothamBlack
	mBtn.TextWrapped = false
	mBtn.TextColor3 = Color3.new(1, 1, 1)
	mBtn.Text = if pCount == 1 then "1 PLAYER" else string.format("%d PLAYERS", pCount)
	mBtn.ZIndex = 32
	mBtn.Parent = podMaxRow
	constrainTextSize(mBtn, 12, 8)
	UIStyle.addCorner(mBtn, 10)
	local mStroke = UIStyle.addStroke(mBtn, UIStyle.Colors.StrokeDark, 1.8)
	UIStyle.addTextStroke(mBtn, 1.4)

	mBtn.Activated:Connect(function()
		if latestPodState and latestPodState.IsHost == false then
			showToast("Only the Squad Leader can change player limit!", "Gold")
			return
		end
		if latestPodState then
			latestPodState.Max = pCount
		end
		Remotes.StageAction:FireServer("SetPodMaxPlayers", pCount)
	end)
	podMaxButtons[pCount] = { Btn = mBtn, Stroke = mStroke }
end

local function refreshPodMaxButtons(selMax: number)
	for pCount = 1, 4 do
		local entry = podMaxButtons[pCount]
		if entry then
			local isSel = (pCount == selMax)
			entry.Btn.BackgroundColor3 = if isSel then UIStyle.Colors.BlueTop else UIStyle.Colors.CardDark
			entry.Stroke.Color = if isSel then Color3.new(1, 1, 1) else UIStyle.Colors.StrokeDark
			entry.Stroke.Thickness = if isSel then 2.4 else 1.8
		end
	end
end
refreshPodMaxButtons(4)

local podDiffRow = Instance.new("Frame")
podDiffRow.Name = "PodDifficultyRow"
podDiffRow.Position = UDim2.fromOffset(14, 84)
podDiffRow.Size = UDim2.new(1, -28, 0, 48)
podDiffRow.BackgroundTransparency = 1
podDiffRow.ZIndex = 31
podDiffRow.Parent = podPopup
registerGlyph(podDiffRow, Enum.KeyCode.ButtonX, Vector2.new(1, 0.5), UDim2.new(1, 2, 0.5, 0), 20)

local podDiffLabel = Instance.new("TextLabel")
podDiffLabel.Position = UDim2.fromOffset(2, 0)
podDiffLabel.Size = UDim2.fromOffset(118, 48)
podDiffLabel.BackgroundTransparency = 1
podDiffLabel.Font = Enum.Font.GothamBlack
podDiffLabel.TextXAlignment = Enum.TextXAlignment.Left
podDiffLabel.TextColor3 = UIStyle.Colors.TextMuted
podDiffLabel.Text = "DIFFICULTY:"
podDiffLabel.ZIndex = 32
podDiffLabel.Parent = podDiffRow
constrainTextSize(podDiffLabel, 13, 10)
UIStyle.addTextStroke(podDiffLabel, 1.3)

local podDiffButtons: { [string]: { Btn: TextButton, Stroke: UIStroke, Sub: TextLabel } } = {}
for orderIdx, diffId in Config.DifficultyOrder do
	local dDef = Config.getDifficulty(diffId)
	local dBtn = Instance.new("TextButton")
	dBtn.Name = "PodDiff_" .. diffId
	dBtn.Position = UDim2.fromOffset(122 + (orderIdx - 1) * 142, 2)
	dBtn.Size = UDim2.fromOffset(134, 44)
	dBtn.BackgroundColor3 = UIStyle.Colors.CardDark
	dBtn.AutoButtonColor = true
	dBtn.Text = ""
	dBtn.ZIndex = 32
	dBtn.Parent = podDiffRow
	UIStyle.addCorner(dBtn, 11)
	local dStroke = UIStyle.addStroke(dBtn, UIStyle.Colors.StrokeDark, 2.0)

	local topTxt = Instance.new("TextLabel")
	topTxt.Position = UDim2.fromOffset(6, 3)
	topTxt.Size = UDim2.new(1, -12, 0, 21)
	topTxt.BackgroundTransparency = 1
	topTxt.Font = Enum.Font.GothamBlack
	topTxt.TextColor3 = Color3.new(1, 1, 1)
	topTxt.Text = dDef.Name
	topTxt.ZIndex = 33
	topTxt.Parent = dBtn
	constrainTextSize(topTxt, 14, 9)
	UIStyle.addTextStroke(topTxt, 1.5)

	local subTxt = Instance.new("TextLabel")
	subTxt.Position = UDim2.fromOffset(6, 23)
	subTxt.Size = UDim2.new(1, -12, 0, 16)
	subTxt.BackgroundTransparency = 1
	subTxt.Font = Enum.Font.GothamBold
	subTxt.TextColor3 = Color3.fromRGB(224, 236, 252)
	subTxt.Text = dDef.RewardTag
	subTxt.ZIndex = 33
	subTxt.Parent = dBtn
	constrainTextSize(subTxt, 11, 8)
	UIStyle.addTextStroke(subTxt, 1.2)

	dBtn.Activated:Connect(function()
		if latestPodState and latestPodState.IsHost == false then
			showToast("Only the Squad Leader can change difficulty!", "Gold")
			return
		end
		selectDifficultyChoice(diffId, true)
	end)
	podDiffButtons[diffId] = { Btn = dBtn, Stroke = dStroke, Sub = subTxt }
end

local function refreshPodDifficultyButtons(selectedDiff: Config.DifficultyId)
	local activeDef = Config.getDifficulty(selectedDiff)
	podPopupStroke.Color = activeDef.Color
	for _, diffId in Config.DifficultyOrder do
		local entry = podDiffButtons[diffId]
		local dDef = Config.getDifficulty(diffId)
		if entry then
			local isSel = (diffId == selectedDiff)
			entry.Btn.BackgroundColor3 = if isSel then dDef.Color else UIStyle.Colors.CardDark
			entry.Stroke.Color = if isSel then Color3.new(1, 1, 1) else UIStyle.Colors.StrokeDark
			entry.Stroke.Thickness = if isSel then 2.5 else 1.8
			entry.Sub.TextColor3 = if isSel then Color3.new(1, 1, 1) else UIStyle.Colors.TextMuted
		end
	end
end
refreshPodDifficultyButtons(Config.DefaultDifficulty)

local podStageStrip = Instance.new("Frame")
podStageStrip.Position = UDim2.fromOffset(14, 140)
podStageStrip.Size = UDim2.new(1, -28, 0, 44)
podStageStrip.BackgroundTransparency = 1
podStageStrip.ZIndex = 31
podStageStrip.Parent = podPopup

local podStageLayout = Instance.new("UIListLayout")
podStageLayout.FillDirection = Enum.FillDirection.Horizontal
podStageLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
podStageLayout.VerticalAlignment = Enum.VerticalAlignment.Center
podStageLayout.Padding = UDim.new(0, 8)
podStageLayout.Parent = podStageStrip

local podDeployNowBtn = Instance.new("TextButton")
podDeployNowBtn.Name = "PodDeployNowBtn"
podDeployNowBtn.Position = UDim2.fromOffset(16, 198)
podDeployNowBtn.Size = UDim2.fromOffset(368, 52)
podDeployNowBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
podDeployNowBtn.Font = Enum.Font.GothamBlack
podDeployNowBtn.TextWrapped = false
podDeployNowBtn.TextColor3 = Color3.new(1, 1, 1)
podDeployNowBtn.Text = "START SQUAD MATCH"
podDeployNowBtn.ZIndex = 31
podDeployNowBtn.Parent = podPopup
constrainTextSize(podDeployNowBtn, 17, 10)
UIStyle.addCorner(podDeployNowBtn, 13)
local podStartStroke = UIStyle.addStroke(podDeployNowBtn, UIStyle.Colors.GoldTop, 2.4)
local podStartGrad = UIStyle.addGradient(podDeployNowBtn, UIStyle.Colors.GreenTop, UIStyle.Colors.GreenBottom, 90)
UIStyle.addTextStroke(podDeployNowBtn, 1.7)
registerGlyph(podDeployNowBtn, Enum.KeyCode.ButtonY, Vector2.new(1, 0.5), UDim2.new(1, -8, 0.5, 0), 24)

podDeployNowBtn.Activated:Connect(function()
	if not latestPodState then
		return
	end
	if latestPodState.IsHost == false then
		showToast("Waiting for " .. tostring(latestPodState.HostName or "Host") .. " to click START!", "Gold")
		return
	end
	if latestPodState.CountdownStarted == true then
		Remotes.StageAction:FireServer("DeployPodNow")
	else
		Remotes.StageAction:FireServer("StartPodCountdown")
	end
end)

local podLeaveBtn = Instance.new("TextButton")
podLeaveBtn.Name = "PodLeaveBtn"
podLeaveBtn.AnchorPoint = Vector2.new(1, 0)
podLeaveBtn.Position = UDim2.new(1, -16, 0, 198)
podLeaveBtn.Size = UDim2.fromOffset(158, 52)
podLeaveBtn.BackgroundColor3 = UIStyle.Colors.CardSlate
podLeaveBtn.Font = Enum.Font.GothamBlack
podLeaveBtn.TextColor3 = UIStyle.Colors.TextWhite
podLeaveBtn.Text = "LEAVE BAY"
podLeaveBtn.ZIndex = 31
podLeaveBtn.Parent = podPopup
constrainTextSize(podLeaveBtn, 15, 11)
UIStyle.addCorner(podLeaveBtn, 13)
UIStyle.addStroke(podLeaveBtn, UIStyle.Colors.StrokeDark, 2.0)
registerGlyph(podLeaveBtn, Enum.KeyCode.ButtonB, Vector2.new(1, 0.5), UDim2.new(1, -8, 0.5, 0), 22)

podLeaveBtn.Activated:Connect(function()
	podPopup.Visible = false
	lobbyStepBanner.Visible = true
	latestPodState = nil
	Remotes.StageAction:FireServer("LeavePod")
end)

local podStageChoicesCache: { number } = { 1 }
local lastRenderedPodStageKey = ""

Remotes.PodState.OnClientEvent:Connect(function(state: any)
	if type(state) ~= "table" or state.InPod ~= true then
		local wasVisible = podPopup.Visible
		latestPodState = nil
		lastRenderedPodStageKey = ""
		podPopup.Visible = false
		lobbyStepBanner.Visible = true
		if wasVisible then
			refreshAll()
		end
		return
	end
	local wasHidden = not podPopup.Visible
	latestPodState = state
	podPopup.Visible = true
	lobbyStepBanner.Visible = false
	if wasHidden then
		refreshAll()
	end

	local podDiff = Config.normalizeDifficulty(state.SelectedDifficulty or getPreferredDifficulty())
	local podDiffDef = Config.getDifficulty(podDiff)
	local podMax = math.clamp(tonumber(state.Max) or 4, 1, 4)
	local podCount = tonumber(state.Count) or 1
	local isHost = (state.IsHost ~= false)
	local started = (state.CountdownStarted == true)
	local secs = tonumber(state.SecondsLeft) or 5

	refreshPodMaxButtons(podMax)
	refreshPodDifficultyButtons(podDiff)

	if started then
		podHeaderLbl.Text = string.format(
			"%s  •  %s  •  %d / %d PLAYERS  •  LAUNCHING IN %ds",
			tostring(state.PodTitle or "SQUAD BAY"),
			podDiffDef.Name,
			podCount,
			podMax,
			secs
		)
		podHeaderLbl.TextColor3 = podDiffDef.Color
		podDeployNowBtn.BackgroundColor3 = UIStyle.Colors.GoldTop
		podStartGrad.Enabled = false
		podStartStroke.Color = Color3.new(1, 1, 1)
		podDeployNowBtn.Text = if isHost
			then string.format("LAUNCHING IN %ds  (START NOW)", secs)
			else string.format("LAUNCHING IN %ds...", secs)
	else
		podHeaderLbl.Text = if isHost
			then string.format("%s  •  %d / %d PLAYERS  •  SELECT OPTIONS & CLICK START", tostring(state.PodTitle or "SQUAD BAY"), podCount, podMax)
			else string.format("%s  •  %d / %d PLAYERS  •  HOST: %s", tostring(state.PodTitle or "SQUAD BAY"), podCount, podMax, string.upper(tostring(state.HostName or "LEADER")))
		podHeaderLbl.TextColor3 = UIStyle.Colors.TextGold
		if isHost then
			podDeployNowBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
			podStartGrad.Enabled = true
			podStartStroke.Color = UIStyle.Colors.GoldTop
			podDeployNowBtn.Text = "START SQUAD MATCH"
		else
			podDeployNowBtn.BackgroundColor3 = UIStyle.Colors.CardSlate
			podStartGrad.Enabled = false
			podStartStroke.Color = UIStyle.Colors.StrokeDark
			podDeployNowBtn.Text = "WAITING FOR HOST TO START..."
		end
	end

	local selStage = tonumber(state.SelectedStage) or 1
	local stageChoices: { number } = {}
	local seen: { [number]: boolean } = {}
	if type(state.Checkpoints) == "table" then
		for _, cp in state.Checkpoints do
			local n = tonumber(cp)
			if n and not seen[n] then
				seen[n] = true
				table.insert(stageChoices, n)
			end
		end
	end
	local curProfStage = math.max(1, tonumber(profile.CurrentStage) or 1)
	if not seen[curProfStage] then
		seen[curProfStage] = true
		table.insert(stageChoices, curProfStage)
	end
	table.sort(stageChoices)
	podStageChoicesCache = stageChoices

	-- Only rebuild stage chips when choices or selected stage actually change (never every 0.15s tick!)
	local keyParts = { tostring(selStage) }
	for _, s in stageChoices do
		table.insert(keyParts, tostring(s))
	end
	local stageKey = table.concat(keyParts, ",")
	if stageKey ~= lastRenderedPodStageKey then
		lastRenderedPodStageKey = stageKey
		for _, ch in podStageStrip:GetChildren() do
			if ch:IsA("TextButton") then
				ch:Destroy()
			end
		end
		-- Keep the bay tidy: show at most 4 checkpoints (the newest ones, always including the selected one).
		local shownChoices: { number } = {}
		for i = math.max(1, #stageChoices - 3), #stageChoices do
			table.insert(shownChoices, stageChoices[i])
		end
		if not table.find(shownChoices, selStage) and #shownChoices > 0 then
			shownChoices[1] = selStage
			table.sort(shownChoices)
		end
		for _, stNum in shownChoices do
			local isSel = (stNum == selStage)
			local chip = Instance.new("TextButton")
			chip.Name = "PodStageChip_" .. tostring(stNum)
			chip.Size = UDim2.fromOffset(108, 44)
			chip.BackgroundColor3 = if isSel then UIStyle.Colors.GoldTop else UIStyle.Colors.CardDark
			chip.Font = Enum.Font.GothamBlack
			chip.TextColor3 = if isSel then Color3.fromRGB(28, 22, 10) else UIStyle.Colors.TextWhite
			chip.Text = if (stNum - 1) % 5 == 0 then string.format("CP WAVE %d", stNum) else string.format("WAVE %d", stNum)
			chip.ZIndex = 32
			chip.Parent = podStageStrip
			constrainTextSize(chip, 13, 9)
			UIStyle.addCorner(chip, 10)
			UIStyle.addStroke(chip, UIStyle.Colors.StrokeDark, 1.8)
			chip.Activated:Connect(function()
				if latestPodState and latestPodState.IsHost == false then
					showToastLater("Only the Squad Leader picks the wave!", "Gold")
					return
				end
				Remotes.StageAction:FireServer("SelectPodStage", stNum)
			end)
		end
	end
end)

-- ============================================================================
-- UNIFIED SINGLE "MENU" BUTTON IN LOBBY (Replaces 5 redundant buttons pointing to the same dashboard!)
-- ============================================================================
local lobbyMenuBtn = Instance.new("TextButton")
lobbyMenuBtn.Name = "MenuDockBtn"
lobbyMenuBtn.AnchorPoint = Vector2.new(0, 1)
lobbyMenuBtn.Position = UDim2.new(0, 20, 1, -18)
lobbyMenuBtn.Size = UDim2.fromOffset(224, 74)
lobbyMenuBtn.BackgroundColor3 = UIStyle.Colors.PanelHeader
lobbyMenuBtn.AutoButtonColor = true
lobbyMenuBtn.Text = ""
lobbyMenuBtn.Parent = hangarRoot
UIStyle.addCorner(lobbyMenuBtn, 16)
UIStyle.addStroke(lobbyMenuBtn, UIStyle.Colors.GoldTop, 2.5)
UIStyle.addGradient(lobbyMenuBtn, Color3.fromRGB(62, 74, 96), Color3.fromRGB(34, 42, 58), 90)
registerGlyph(lobbyMenuBtn, Enum.KeyCode.ButtonR3, Vector2.new(0, 0), UDim2.fromOffset(6, 6), 20)

local menuIconBox = Instance.new("Frame")
menuIconBox.AnchorPoint = Vector2.new(0, 0.5)
menuIconBox.Position = UDim2.new(0, 12, 0.5, 0)
menuIconBox.Size = UDim2.fromOffset(44, 46)
menuIconBox.BackgroundColor3 = UIStyle.Colors.GoldTop
menuIconBox.Parent = lobbyMenuBtn
UIStyle.addCorner(menuIconBox, 10)
UIStyle.addStroke(menuIconBox, UIStyle.Colors.StrokeDark, 1.8)

for barIdx = 1, 3 do
	local hBar = Instance.new("Frame")
	hBar.AnchorPoint = Vector2.new(0.5, 0.5)
	hBar.Position = UDim2.new(0.5, 0, 0, 13 + (barIdx - 1) * 10)
	hBar.Size = UDim2.fromOffset(24, 5)
	hBar.BackgroundColor3 = UIStyle.Colors.StrokeDark
	hBar.BorderSizePixel = 0
	hBar.Parent = menuIconBox
	UIStyle.addCorner(hBar, 2)
end

local menuTitleLbl = Instance.new("TextLabel")
menuTitleLbl.Position = UDim2.fromOffset(64, 10)
menuTitleLbl.Size = UDim2.new(1, -74, 0, 28)
menuTitleLbl.BackgroundTransparency = 1
menuTitleLbl.Font = Enum.Font.GothamBlack
menuTitleLbl.TextXAlignment = Enum.TextXAlignment.Left
menuTitleLbl.TextColor3 = Color3.new(1, 1, 1)
menuTitleLbl.Text = "MENU [M]"
menuTitleLbl.Parent = lobbyMenuBtn
constrainTextSize(menuTitleLbl, 21, 13)
UIStyle.addTextStroke(menuTitleLbl, 1.8)

local menuSubLbl = Instance.new("TextLabel")
menuSubLbl.Position = UDim2.fromOffset(64, 40)
menuSubLbl.Size = UDim2.new(1, -72, 0, 20)
menuSubLbl.BackgroundTransparency = 1
menuSubLbl.Font = Enum.Font.GothamBold
menuSubLbl.TextWrapped = false
menuSubLbl.TextXAlignment = Enum.TextXAlignment.Left
menuSubLbl.TextColor3 = UIStyle.Colors.TextGold
menuSubLbl.Text = "ARMORY • BASE • SHOP"
menuSubLbl.Parent = lobbyMenuBtn
constrainTextSize(menuSubLbl, 11, 7)
UIStyle.addTextStroke(menuSubLbl, 1.2)

local rewardsBadge = Instance.new("TextLabel")
rewardsBadge.Name = "NotifBadge"
rewardsBadge.AnchorPoint = Vector2.new(1, 0)
rewardsBadge.Position = UDim2.new(1, 6, 0, -6)
rewardsBadge.Size = UDim2.fromOffset(24, 24)
rewardsBadge.BackgroundColor3 = UIStyle.Colors.RedClose
rewardsBadge.Font = Enum.Font.GothamBlack
rewardsBadge.TextSize = 13
rewardsBadge.TextColor3 = Color3.new(1, 1, 1)
rewardsBadge.Text = "1"
rewardsBadge.Visible = false
rewardsBadge.Parent = lobbyMenuBtn
UIStyle.addCorner(rewardsBadge, 12)
UIStyle.addStroke(rewardsBadge, UIStyle.Colors.StrokeDark, 1.6)

lobbyMenuBtn.Activated:Connect(openUnifiedMenu)

local freeGiftBtn = Instance.new("TextButton")
freeGiftBtn.Name = "FreeGiftBtn"
freeGiftBtn.AnchorPoint = Vector2.new(0, 1)
freeGiftBtn.Position = UDim2.new(0, 254, 1, -18)
freeGiftBtn.Size = UDim2.fromOffset(86, 74)
freeGiftBtn.BackgroundColor3 = UIStyle.Colors.BlueTop
freeGiftBtn.Text = ""
freeGiftBtn.Parent = hangarRoot
UIStyle.addCorner(freeGiftBtn, 16)
UIStyle.addStroke(freeGiftBtn, UIStyle.Colors.StrokeDark, 2.5)
UIStyle.addGradient(freeGiftBtn, UIStyle.Colors.BlueTop, UIStyle.Colors.BlueBottom, 90)

local fgLine1 = Instance.new("TextLabel")
fgLine1.Position = UDim2.fromOffset(0, 11)
fgLine1.Size = UDim2.new(1, 0, 0, 26)
fgLine1.BackgroundTransparency = 1
fgLine1.Font = Enum.Font.GothamBlack
fgLine1.TextSize = 20
fgLine1.TextColor3 = Color3.new(1, 1, 1)
fgLine1.Text = "FREE"
fgLine1.Parent = freeGiftBtn
UIStyle.addTextStroke(fgLine1, 1.8)

local fgLine2 = Instance.new("TextLabel")
fgLine2.Position = UDim2.fromOffset(0, 38)
fgLine2.Size = UDim2.new(1, 0, 0, 22)
fgLine2.BackgroundTransparency = 1
fgLine2.Font = Enum.Font.GothamBlack
fgLine2.TextSize = 15
fgLine2.TextColor3 = Color3.fromRGB(224, 240, 255)
fgLine2.Text = "GIFT"
fgLine2.Parent = freeGiftBtn
UIStyle.addTextStroke(fgLine2, 1.6)

local fgDot = Instance.new("TextLabel")
fgDot.AnchorPoint = Vector2.new(1, 0)
fgDot.Position = UDim2.new(1, 4, 0, -4)
fgDot.Size = UDim2.fromOffset(22, 22)
fgDot.BackgroundColor3 = UIStyle.Colors.RedClose
fgDot.Font = Enum.Font.GothamBlack
fgDot.TextSize = 13
fgDot.TextColor3 = Color3.new(1, 1, 1)
fgDot.Text = "!"
fgDot.Parent = freeGiftBtn
UIStyle.addCorner(fgDot, 11)
UIStyle.addStroke(fgDot, UIStyle.Colors.StrokeDark, 1.6)

freeGiftBtn.Activated:Connect(function()
	setModal("FreeGift")
end)

-- Pre-Deploy 1-Tap Difficulty Dock Card directly left of PLAY
local lobbyDiffBar = Instance.new("Frame")
lobbyDiffBar.Name = "LobbyDifficultyBar"
lobbyDiffBar.AnchorPoint = Vector2.new(1, 1)
lobbyDiffBar.Position = UDim2.new(1, -252, 1, -18)
lobbyDiffBar.Size = UDim2.fromOffset(226, 74)
lobbyDiffBar.BackgroundColor3 = UIStyle.Colors.PanelHeader
lobbyDiffBar.BackgroundTransparency = 0.06
lobbyDiffBar.Parent = hangarRoot
UIStyle.addCorner(lobbyDiffBar, 16)
UIStyle.addStroke(lobbyDiffBar, UIStyle.Colors.StrokeDark, 2.5)
UIStyle.addGradient(lobbyDiffBar, Color3.fromRGB(52, 64, 88), Color3.fromRGB(30, 38, 54), 90)

local lobbyDiffTitle = Instance.new("TextLabel")
lobbyDiffTitle.Position = UDim2.fromOffset(10, 5)
lobbyDiffTitle.Size = UDim2.new(1, -20, 0, 16)
lobbyDiffTitle.BackgroundTransparency = 1
lobbyDiffTitle.Font = Enum.Font.GothamBlack
lobbyDiffTitle.TextColor3 = UIStyle.Colors.TextGold
lobbyDiffTitle.Text = "DIFFICULTY"
lobbyDiffTitle.Parent = lobbyDiffBar
constrainTextSize(lobbyDiffTitle, 11, 8)
UIStyle.addTextStroke(lobbyDiffTitle, 1.3)

local lobbyDiffPills: { [string]: { Btn: TextButton, Stroke: UIStroke } } = {}
for idx, diffId in Config.DifficultyOrder do
	local shortTag = if diffId == "Medium" then "MED" else string.upper(diffId)
	local pBtn = Instance.new("TextButton")
	pBtn.Name = "LobbyDiff_" .. diffId
	pBtn.Position = UDim2.fromOffset(7 + (idx - 1) * 72, 25)
	pBtn.Size = UDim2.fromOffset(68, 42)
	pBtn.BackgroundColor3 = UIStyle.Colors.CardDark
	pBtn.Font = Enum.Font.GothamBlack
	pBtn.TextColor3 = Color3.new(1, 1, 1)
	pBtn.Text = shortTag
	pBtn.Parent = lobbyDiffBar
	constrainTextSize(pBtn, 13, 9)
	UIStyle.addCorner(pBtn, 10)
	local pStroke = UIStyle.addStroke(pBtn, UIStyle.Colors.StrokeDark, 1.8)
	UIStyle.addTextStroke(pBtn, 1.4)
	pBtn.Activated:Connect(function()
		selectDifficultyChoice(diffId, false)
	end)
	lobbyDiffPills[diffId] = { Btn = pBtn, Stroke = pStroke }
end

local playBtn = Instance.new("TextButton")
playBtn.Name = "PlayButton"
playBtn.AnchorPoint = Vector2.new(1, 1)
playBtn.Position = UDim2.new(1, -20, 1, -18)
playBtn.Size = UDim2.fromOffset(224, 76)
playBtn.BackgroundColor3 = UIStyle.Colors.GoldTop
playBtn.AutoButtonColor = true
playBtn.Text = ""
playBtn.Parent = hangarRoot
UIStyle.addCorner(playBtn, 18)
UIStyle.addStroke(playBtn, UIStyle.Colors.StrokeDark, 3.0)
UIStyle.addGradient(playBtn, UIStyle.Colors.GoldTop, UIStyle.Colors.GoldBottom, 90)
registerGlyph(playBtn, Enum.KeyCode.ButtonY, Vector2.new(1, 0), UDim2.new(1, -8, 0, 8), 26)

local playTitle = Instance.new("TextLabel")
playTitle.Position = UDim2.fromOffset(0, 10)
playTitle.Size = UDim2.new(1, 0, 0, 34)
playTitle.BackgroundTransparency = 1
playTitle.Font = Enum.Font.GothamBlack
playTitle.TextSize = 30
playTitle.TextColor3 = Color3.new(1, 1, 1)
playTitle.Text = "PLAY"
playTitle.Parent = playBtn
UIStyle.addTextStroke(playTitle, 2.2)

local playSubtitle = Instance.new("TextLabel")
playSubtitle.Position = UDim2.fromOffset(10, 46)
playSubtitle.Size = UDim2.new(1, -20, 0, 18)
playSubtitle.BackgroundTransparency = 1
playSubtitle.Font = Enum.Font.GothamBlack
playSubtitle.TextColor3 = Color3.fromRGB(36, 28, 12)
playSubtitle.Text = "EASY  •  WAVE 1"
playSubtitle.Parent = playBtn
constrainTextSize(playSubtitle, 11, 8)

playBtn.Activated:Connect(function()
	setModal(nil)
	-- Standing in a squad bay: PLAY acts as the bay's START button (never leaves the squad behind).
	if latestPodState and latestPodState.InPod == true then
		if latestPodState.IsHost == false then
			showToast("Waiting for " .. tostring(latestPodState.HostName or "the host") .. " to press START!", "Gold")
		elseif latestPodState.CountdownStarted == true then
			Remotes.StageAction:FireServer("DeployPodNow")
		else
			Remotes.StageAction:FireServer("StartPodCountdown")
		end
		return
	end
	Remotes.StageAction:FireServer("Deploy", profile.CurrentStage or 1, getPreferredDifficulty())
end)

-- =========================================================
-- 2. ELEVATED 360° STRONGHOLD, 8-CRYSTAL HUD & LIVE MINI-MAP RADAR
-- =========================================================
local cityRoot = Instance.new("Frame")
cityRoot.Name = "CityCombatHUD"
cityRoot.Size = UDim2.fromScale(1, 1)
cityRoot.BackgroundTransparency = 1
cityRoot.Visible = false
cityRoot.Parent = screenGui

local stageBanner = Instance.new("Frame")
stageBanner.Name = "StageBanner"
stageBanner.AnchorPoint = Vector2.new(0.5, 0)
stageBanner.Position = UDim2.new(0.5, 0, 0, 10)
stageBanner.Size = UDim2.fromOffset(468, 50)
stageBanner.BackgroundColor3 = UIStyle.Colors.PanelHeader
stageBanner.BackgroundTransparency = 0.08
stageBanner.Parent = cityRoot
UIStyle.addCorner(stageBanner, 14)
local stageBannerStroke = UIStyle.addStroke(stageBanner, UIStyle.Colors.StrokeDark, 2.4)

local stageTitleLbl = Instance.new("TextLabel")
stageTitleLbl.Position = UDim2.fromOffset(14, 5)
stageTitleLbl.Size = UDim2.new(1, -28, 0, 21)
stageTitleLbl.BackgroundTransparency = 1
stageTitleLbl.Font = Enum.Font.GothamBlack
stageTitleLbl.TextColor3 = UIStyle.Colors.TextWhite
stageTitleLbl.TextWrapped = false
stageTitleLbl.Text = "[EASY] WAVE 1  -  6 / 6 ALIENS  (NORTH)"
stageTitleLbl.Parent = stageBanner
constrainTextSize(stageTitleLbl, 15, 7)
UIStyle.addTextStroke(stageTitleLbl, 1.6)

local stageBarBg = Instance.new("Frame")
stageBarBg.Position = UDim2.fromOffset(14, 30)
stageBarBg.Size = UDim2.new(1, -28, 0, 11)
stageBarBg.BackgroundColor3 = UIStyle.Colors.TickEmpty
stageBarBg.Parent = stageBanner
UIStyle.addCorner(stageBarBg, 6)

local stageBarFill = Instance.new("Frame")
stageBarFill.Size = UDim2.fromScale(1, 1)
stageBarFill.BackgroundColor3 = UIStyle.Colors.GoldTop
stageBarFill.BorderSizePixel = 0
stageBarFill.Parent = stageBarBg
UIStyle.addCorner(stageBarFill, 6)

-- LIVE 8 / 8 CRYSTAL VAULT STATUS BAR
local crystalBar = Instance.new("Frame")
crystalBar.Name = "CrystalVaultHUD"
crystalBar.AnchorPoint = Vector2.new(0.5, 0)
crystalBar.Position = UDim2.new(0.5, 0, 0, 64)
crystalBar.Size = UDim2.fromOffset(468, 38)
crystalBar.BackgroundColor3 = UIStyle.Colors.CardDark
crystalBar.BackgroundTransparency = 0.08
crystalBar.Parent = cityRoot
UIStyle.addCorner(crystalBar, 12)
local crystalBarStroke = UIStyle.addStroke(crystalBar, UIStyle.Colors.CyanShield, 2.0)

local gemRow = Instance.new("Frame")
gemRow.Position = UDim2.fromOffset(12, 5)
gemRow.Size = UDim2.fromOffset(204, 28)
gemRow.BackgroundTransparency = 1
gemRow.Parent = crystalBar

local gemLayout = Instance.new("UIListLayout")
gemLayout.FillDirection = Enum.FillDirection.Horizontal
gemLayout.VerticalAlignment = Enum.VerticalAlignment.Center
gemLayout.Padding = UDim.new(0, 4)
gemLayout.SortOrder = Enum.SortOrder.LayoutOrder
gemLayout.Parent = gemRow

local crystalGems: { { Slot: Frame, Diamond: Frame } } = {}
for i = 1, 8 do
	local slot, diamond = UIStyle.makeCrystalGem(gemRow, 21, i)
	crystalGems[i] = { Slot = slot, Diamond = diamond }
end

local crystalStatusLbl = Instance.new("TextLabel")
crystalStatusLbl.AnchorPoint = Vector2.new(1, 0.5)
crystalStatusLbl.Position = UDim2.new(1, -12, 0.5, 0)
crystalStatusLbl.Size = UDim2.fromOffset(182, 24)
crystalStatusLbl.BackgroundTransparency = 1
crystalStatusLbl.Font = Enum.Font.GothamBlack
crystalStatusLbl.TextXAlignment = Enum.TextXAlignment.Right
crystalStatusLbl.TextColor3 = UIStyle.Colors.CyanShield
crystalStatusLbl.Text = "8 / 8 CRYSTALS"
crystalStatusLbl.Parent = crystalBar
constrainTextSize(crystalStatusLbl, 13, 9)
UIStyle.addTextStroke(crystalStatusLbl, 1.4)

local startNextWaveHudBtn = Instance.new("TextButton")
startNextWaveHudBtn.Name = "StartNextWaveHudBtn"
startNextWaveHudBtn.AnchorPoint = Vector2.new(0.5, 0)
startNextWaveHudBtn.Position = UDim2.new(0.5, 0, 0, 108)
startNextWaveHudBtn.Size = UDim2.fromOffset(296, 48)
startNextWaveHudBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
startNextWaveHudBtn.Font = Enum.Font.GothamBlack
startNextWaveHudBtn.TextColor3 = Color3.new(1, 1, 1)
startNextWaveHudBtn.Text = "START WAVE 2 >>"
startNextWaveHudBtn.Visible = false
startNextWaveHudBtn.ZIndex = 35
startNextWaveHudBtn.Parent = cityRoot
constrainTextSize(startNextWaveHudBtn, 17, 11)
UIStyle.addCorner(startNextWaveHudBtn, 14)
local startWaveStroke = UIStyle.addStroke(startNextWaveHudBtn, UIStyle.Colors.GoldTop, 2.8)
UIStyle.addGradient(startNextWaveHudBtn, UIStyle.Colors.GreenTop, UIStyle.Colors.GreenBottom, 90)
UIStyle.addTextStroke(startNextWaveHudBtn, 1.8)
registerGlyph(startNextWaveHudBtn, Enum.KeyCode.ButtonR1, Vector2.new(1, 0.5), UDim2.new(1, -8, 0.5, 0), 22)

startNextWaveHudBtn.Activated:Connect(function()
	Remotes.StageAction:FireServer("StartNextWave")
end)

-- Non-obstructive Golden Exact-Headshot 3x+ Popup & Critical Crosshair Flash (Zero Aim-Assist Ring!)
local critCrosshairRing = Instance.new("Frame")
critCrosshairRing.Name = "CritCrosshairFlash"
critCrosshairRing.AnchorPoint = Vector2.new(0.5, 0.5)
critCrosshairRing.Position = UDim2.fromScale(0.5, 0.5)
critCrosshairRing.Size = UDim2.fromOffset(28, 28)
critCrosshairRing.Rotation = 45
critCrosshairRing.BackgroundTransparency = 1
critCrosshairRing.Visible = false
critCrosshairRing.ZIndex = 40
critCrosshairRing.Parent = cityRoot
local critRingStroke = UIStyle.addStroke(critCrosshairRing, UIStyle.Colors.GoldTop, 2.5)

local headshotPopup = Instance.new("TextLabel")
headshotPopup.Name = "HeadshotPopup"
headshotPopup.AnchorPoint = Vector2.new(0, 0.5)
headshotPopup.Position = UDim2.new(0.5, 42, 0.46, 0)
headshotPopup.Size = UDim2.fromOffset(220, 32)
headshotPopup.BackgroundTransparency = 1
headshotPopup.Font = Enum.Font.GothamBlack
headshotPopup.TextSize = 19
headshotPopup.TextXAlignment = Enum.TextXAlignment.Left
headshotPopup.TextColor3 = UIStyle.Colors.GoldTop
headshotPopup.Text = "HEADSHOT! 3x"
headshotPopup.Visible = false
headshotPopup.ZIndex = 42
headshotPopup.Parent = cityRoot
UIStyle.addTextStroke(headshotPopup, 2.0)

local hsToken = 0
Remotes.HitFeedback.OnClientEvent:Connect(function(dmg: any, isHeadshot: any, isKill: any)
	hsToken += 1
	local myToken = hsToken
	local dNum = math.floor((tonumber(dmg) or 19) + 0.5)
	local hs = (isHeadshot == true)

	critRingStroke.Color = if hs then UIStyle.Colors.GoldTop else Color3.new(1, 1, 1)
	critCrosshairRing.Size = if hs then UDim2.fromOffset(30, 30) else UDim2.fromOffset(20, 20)
	critCrosshairRing.Visible = true
	TweenService:Create(critCrosshairRing, TweenInfo.new(0.14), { Size = UDim2.fromOffset(14, 14) }):Play()
	task.delay(0.16, function()
		if hsToken == myToken then
			critCrosshairRing.Visible = false
		end
	end)

	if hs then
		headshotPopup.Text = string.format("HEADSHOT! -%d%s", dNum, if isKill == true then " KO!" else "")
		headshotPopup.TextColor3 = UIStyle.Colors.GoldTop
		headshotPopup.Position = UDim2.new(0.5, 40, 0.46, 0)
		headshotPopup.Visible = true
		TweenService:Create(headshotPopup, TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.new(0.5, 48, 0.42, 0),
		}):Play()
		task.delay(0.55, function()
			if hsToken == myToken then
				headshotPopup.Visible = false
			end
		end)
	end
end)

-- Top-Left City Status Box
local cityStatus = Instance.new("Frame")
cityStatus.Name = "CityStatus"
cityStatus.Position = UDim2.fromOffset(16, 66)
cityStatus.Size = UDim2.fromOffset(214, 86)
cityStatus.BackgroundColor3 = UIStyle.Colors.CardDark
cityStatus.BackgroundTransparency = 0.10
cityStatus.Parent = cityRoot
cityStatusRef = cityStatus
UIStyle.addCorner(cityStatus, 14)
UIStyle.addStroke(cityStatus, UIStyle.Colors.StrokeDark, 2.2)

UIStyle.makeCashIcon(cityStatus, 24, UDim2.fromOffset(12, 19))

local cityCashLbl = Instance.new("TextLabel")
cityCashLbl.Position = UDim2.fromOffset(42, 5)
cityCashLbl.Size = UDim2.new(1, -50, 0, 24)
cityCashLbl.BackgroundTransparency = 1
cityCashLbl.Font = Enum.Font.GothamBlack
cityCashLbl.TextXAlignment = Enum.TextXAlignment.Left
cityCashLbl.TextColor3 = UIStyle.Colors.TextCash
cityCashLbl.Text = "$250"
cityCashLbl.Parent = cityStatus
constrainTextSize(cityCashLbl, 18, 11)
UIStyle.addTextStroke(cityCashLbl, 1.6)

local hpBarBg = Instance.new("Frame")
hpBarBg.Position = UDim2.fromOffset(12, 34)
hpBarBg.Size = UDim2.new(1, -24, 0, 18)
hpBarBg.BackgroundColor3 = UIStyle.Colors.TickEmpty
hpBarBg.Parent = cityStatus
UIStyle.addCorner(hpBarBg, 7)

local hpBarFill = Instance.new("Frame")
hpBarFill.Size = UDim2.fromScale(1, 1)
hpBarFill.BackgroundColor3 = UIStyle.Colors.GreenTop
hpBarFill.BorderSizePixel = 0
hpBarFill.Parent = hpBarBg
UIStyle.addCorner(hpBarFill, 7)

local hpTextLbl = Instance.new("TextLabel")
hpTextLbl.Size = UDim2.fromScale(1, 1)
hpTextLbl.BackgroundTransparency = 1
hpTextLbl.Font = Enum.Font.GothamBlack
hpTextLbl.TextSize = 11
hpTextLbl.TextColor3 = Color3.new(1, 1, 1)
hpTextLbl.Text = "YOU: 120 / 120 HP"
hpTextLbl.Parent = hpBarBg
UIStyle.addTextStroke(hpTextLbl, 1.2)

local wallBarBg = Instance.new("Frame")
wallBarBg.Position = UDim2.fromOffset(12, 58)
wallBarBg.Size = UDim2.new(1, -24, 0, 18)
wallBarBg.BackgroundColor3 = UIStyle.Colors.TickEmpty
wallBarBg.Parent = cityStatus
UIStyle.addCorner(wallBarBg, 7)

local wallBarFill = Instance.new("Frame")
wallBarFill.Size = UDim2.fromScale(1, 1)
wallBarFill.BackgroundColor3 = UIStyle.Colors.CyanShield
wallBarFill.BorderSizePixel = 0
wallBarFill.Parent = wallBarBg
UIStyle.addCorner(wallBarFill, 7)

local wallTextLbl = Instance.new("TextLabel")
wallTextLbl.Size = UDim2.fromScale(1, 1)
wallTextLbl.BackgroundTransparency = 1
wallTextLbl.Font = Enum.Font.GothamBlack
wallTextLbl.TextSize = 11
wallTextLbl.TextColor3 = Color3.new(1, 1, 1)
wallTextLbl.Text = "4 WALLS: 100%"
wallTextLbl.Parent = wallBarBg
UIStyle.addTextStroke(wallTextLbl, 1.2)

-- =========================================================
-- LIVE 360° SIDE MINI-MAP TACTICAL RADAR
-- =========================================================
local miniMapFrame = Instance.new("Frame")
miniMapFrame.Name = "TacticalMiniMap"
miniMapFrame.Position = UDim2.fromOffset(16, 158)
miniMapFrame.Size = UDim2.fromOffset(152, 152)
miniMapFrame.BackgroundColor3 = Color3.fromRGB(16, 23, 36)
miniMapFrame.BackgroundTransparency = 0.08
miniMapFrame.ClipsDescendants = true
miniMapFrame.Parent = cityRoot
miniMapFrameRef = miniMapFrame
applyTopLeftSafeOffset()
UIStyle.addCorner(miniMapFrame, 14)
local miniMapStroke = UIStyle.addStroke(miniMapFrame, UIStyle.Colors.CyanShield, 2.2)

local radarInnerRing = Instance.new("Frame")
radarInnerRing.AnchorPoint = Vector2.new(0.5, 0.5)
radarInnerRing.Position = UDim2.fromScale(0.5, 0.5)
radarInnerRing.Size = UDim2.fromOffset(108, 108)
radarInnerRing.BackgroundTransparency = 1
radarInnerRing.Parent = miniMapFrame
UIStyle.addCorner(radarInnerRing, 54)
UIStyle.addStroke(radarInnerRing, Color3.fromRGB(48, 72, 104), 1.2, 0.35)

local radarAxisH = Instance.new("Frame")
radarAxisH.AnchorPoint = Vector2.new(0.5, 0.5)
radarAxisH.Position = UDim2.fromScale(0.5, 0.5)
radarAxisH.Size = UDim2.new(1, -18, 0, 1)
radarAxisH.BackgroundColor3 = Color3.fromRGB(44, 64, 92)
radarAxisH.BackgroundTransparency = 0.45
radarAxisH.BorderSizePixel = 0
radarAxisH.Parent = miniMapFrame

local radarAxisV = Instance.new("Frame")
radarAxisV.AnchorPoint = Vector2.new(0.5, 0.5)
radarAxisV.Position = UDim2.fromScale(0.5, 0.5)
radarAxisV.Size = UDim2.new(0, 1, 1, -18)
radarAxisV.BackgroundColor3 = Color3.fromRGB(44, 64, 92)
radarAxisV.BackgroundTransparency = 0.45
radarAxisV.BorderSizePixel = 0
radarAxisV.Parent = miniMapFrame

local function makeCompassTag(txt: string, anchor: Vector2, pos: UDim2, col: Color3)
	local l = Instance.new("TextLabel")
	l.AnchorPoint = anchor
	l.Position = pos
	l.Size = UDim2.fromOffset(16, 13)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBlack
	l.TextSize = 10
	l.TextColor3 = col
	l.Text = txt
	l.ZIndex = 6
	l.Parent = miniMapFrame
end
makeCompassTag("N", Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 2), UIStyle.Colors.TextGold)
makeCompassTag("S", Vector2.new(0.5, 1), UDim2.new(0.5, 0, 1, -2), UIStyle.Colors.TextMuted)
makeCompassTag("W", Vector2.new(0, 0.5), UDim2.new(0, 3, 0.5, 0), UIStyle.Colors.TextMuted)
makeCompassTag("E", Vector2.new(1, 0.5), UDim2.new(1, -3, 0.5, 0), UIStyle.Colors.TextMuted)

local radarWallNorth = Instance.new("Frame")
radarWallNorth.AnchorPoint = Vector2.new(0.5, 0.5)
radarWallNorth.Position = UDim2.new(0.5, 0, 0.5, -16)
radarWallNorth.Size = UDim2.fromOffset(30, 3)
radarWallNorth.BackgroundColor3 = UIStyle.Colors.CyanShield
radarWallNorth.BorderSizePixel = 0
radarWallNorth.ZIndex = 4
radarWallNorth.Parent = miniMapFrame

local radarWallSouth = Instance.new("Frame")
radarWallSouth.AnchorPoint = Vector2.new(0.5, 0.5)
radarWallSouth.Position = UDim2.new(0.5, 0, 0.5, 16)
radarWallSouth.Size = UDim2.fromOffset(30, 3)
radarWallSouth.BackgroundColor3 = UIStyle.Colors.CyanShield
radarWallSouth.BorderSizePixel = 0
radarWallSouth.ZIndex = 4
radarWallSouth.Parent = miniMapFrame

local radarWallWest = Instance.new("Frame")
radarWallWest.AnchorPoint = Vector2.new(0.5, 0.5)
radarWallWest.Position = UDim2.new(0.5, -16, 0.5, 0)
radarWallWest.Size = UDim2.fromOffset(3, 30)
radarWallWest.BackgroundColor3 = UIStyle.Colors.CyanShield
radarWallWest.BorderSizePixel = 0
radarWallWest.ZIndex = 4
radarWallWest.Parent = miniMapFrame

local radarWallEast = Instance.new("Frame")
radarWallEast.AnchorPoint = Vector2.new(0.5, 0.5)
radarWallEast.Position = UDim2.new(0.5, 16, 0.5, 0)
radarWallEast.Size = UDim2.fromOffset(3, 30)
radarWallEast.BackgroundColor3 = UIStyle.Colors.CyanShield
radarWallEast.BorderSizePixel = 0
radarWallEast.ZIndex = 4
radarWallEast.Parent = miniMapFrame

local radarVaultGem = Instance.new("Frame")
radarVaultGem.AnchorPoint = Vector2.new(0.5, 0.5)
radarVaultGem.Position = UDim2.fromScale(0.5, 0.5)
radarVaultGem.Size = UDim2.fromOffset(8, 8)
radarVaultGem.Rotation = 45
radarVaultGem.BackgroundColor3 = Color3.fromRGB(84, 240, 255)
radarVaultGem.BorderSizePixel = 0
radarVaultGem.ZIndex = 5
radarVaultGem.Parent = miniMapFrame

local localPlayerBlip = Instance.new("Frame")
localPlayerBlip.Name = "LocalPlayerBlip"
localPlayerBlip.AnchorPoint = Vector2.new(0.5, 0.5)
localPlayerBlip.Position = UDim2.fromScale(0.5, 0.5)
localPlayerBlip.Size = UDim2.fromOffset(9, 9)
localPlayerBlip.BackgroundColor3 = Color3.fromRGB(104, 252, 112)
localPlayerBlip.ZIndex = 9
localPlayerBlip.Parent = miniMapFrame
UIStyle.addCorner(localPlayerBlip, 5)
UIStyle.addStroke(localPlayerBlip, Color3.new(1, 1, 1), 1.4)

local localPlayerNose = Instance.new("Frame")
localPlayerNose.AnchorPoint = Vector2.new(0.5, 1)
localPlayerNose.Position = UDim2.new(0.5, 0, 0, -1)
localPlayerNose.Size = UDim2.fromOffset(3, 5)
localPlayerNose.BackgroundColor3 = Color3.new(1, 1, 1)
localPlayerNose.BorderSizePixel = 0
localPlayerNose.ZIndex = 9
localPlayerNose.Parent = localPlayerBlip

local squadBlipPool: { Frame } = {}
for i = 1, 3 do
	local sb = Instance.new("Frame")
	sb.Name = "SquadBlip_" .. i
	sb.AnchorPoint = Vector2.new(0.5, 0.5)
	sb.Size = UDim2.fromOffset(7, 7)
	sb.BackgroundColor3 = Color3.fromRGB(84, 188, 255)
	sb.Visible = false
	sb.ZIndex = 8
	sb.Parent = miniMapFrame
	UIStyle.addCorner(sb, 4)
	table.insert(squadBlipPool, sb)
end

local alienBlipPool: { { Dot: Frame, Corner: UICorner, Stroke: UIStroke } } = {}
for i = 1, 30 do
	local ab = Instance.new("Frame")
	ab.Name = "AlienBlip_" .. i
	ab.AnchorPoint = Vector2.new(0.5, 0.5)
	ab.Size = UDim2.fromOffset(7, 7)
	ab.BackgroundColor3 = Color3.fromRGB(255, 86, 86)
	ab.BorderSizePixel = 0
	ab.Visible = false
	ab.ZIndex = 7
	ab.Parent = miniMapFrame
	local cr = UIStyle.addCorner(ab, 4)
	local st = UIStyle.addStroke(ab, UIStyle.Colors.StrokeDark, 1.0)
	table.insert(alienBlipPool, { Dot = ab, Corner = cr, Stroke = st })
end

local spawnPulsePool: { { Ring: Frame, Stroke: UIStroke } } = {}
for i = 1, 12 do
	local sr = Instance.new("Frame")
	sr.Name = "SpawnRing_" .. i
	sr.AnchorPoint = Vector2.new(0.5, 0.5)
	sr.Size = UDim2.fromOffset(16, 16)
	sr.BackgroundTransparency = 1
	sr.Visible = false
	sr.ZIndex = 6
	sr.Parent = miniMapFrame
	UIStyle.addCorner(sr, 16)
	local st = UIStyle.addStroke(sr, Color3.fromRGB(255, 186, 68), 1.8)
	table.insert(spawnPulsePool, { Ring = sr, Stroke = st })
end

-- =========================================================
-- CONSOLIDATED TOP-RIGHT IN-GAME BAR: VIEW | MENU | LOBBY (1 Clean Row!)
-- =========================================================
local cityTopRightMenu = Instance.new("Frame")
cityTopRightMenu.Name = "InGameOptionsCluster"
cityTopRightMenu.AnchorPoint = Vector2.new(1, 0)
cityTopRightMenu.Position = UDim2.new(1, -16, 0, 10)
cityTopRightMenu.Size = UDim2.fromOffset(316, 48)
cityTopRightMenu.BackgroundTransparency = 1
cityTopRightMenu.Parent = cityRoot

local function makeCityMenuBtn(
	name: string,
	pos: UDim2,
	width: number,
	bgCol: Color3,
	topGrad: Color3?,
	botGrad: Color3?,
	textCol: Color3,
	defaultText: string,
	padKey: Enum.KeyCode?,
	onClick: () -> ()
): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Position = pos
	btn.Size = UDim2.fromOffset(width, 46)
	btn.BackgroundColor3 = bgCol
	btn.Font = Enum.Font.GothamBlack
	btn.TextColor3 = textCol
	btn.Text = defaultText
	btn.Parent = cityTopRightMenu
	constrainTextSize(btn, 13, 9)
	UIStyle.addCorner(btn, 11)
	UIStyle.addStroke(btn, UIStyle.Colors.StrokeDark, 2.0)
	if topGrad and botGrad then
		UIStyle.addGradient(btn, topGrad, botGrad, 90)
	end
	UIStyle.addTextStroke(btn, 1.4)
	if padKey then
		registerGlyph(btn, padKey, Vector2.new(1, 0), UDim2.new(1, -3, 0, 2), 16)
	end
	btn.Activated:Connect(onClick)
	return btn
end

local cityViewBtn = makeCityMenuBtn(
	"CityViewBtn",
	UDim2.fromOffset(0, 0),
	102,
	UIStyle.Colors.CardDark,
	nil,
	nil,
	UIStyle.Colors.TextWhite,
	"1ST [TAB]",
	Enum.KeyCode.DPadUp,
	toggleCameraView
)

local cityMenuBtn = makeCityMenuBtn(
	"CityMenuBtn",
	UDim2.fromOffset(108, 0),
	114,
	UIStyle.Colors.GoldTop,
	UIStyle.Colors.GoldTop,
	UIStyle.Colors.GoldBottom,
	Color3.new(1, 1, 1),
	"MENU [M]",
	Enum.KeyCode.ButtonR3,
	openUnifiedMenu
)

local lobbyConfirmUntil = 0
local returnGarageBtn = makeCityMenuBtn(
	"ReturnGarageBtn",
	UDim2.fromOffset(228, 0),
	88,
	UIStyle.Colors.PanelHeader,
	nil,
	nil,
	UIStyle.Colors.TextGold,
	"LOBBY",
	nil,
	function()
		-- Leaving the match is a big step for a kid: ask for a second tap within 3 seconds.
		if os.clock() > lobbyConfirmUntil then
			lobbyConfirmUntil = os.clock() + 3
			refreshAll()
			task.delay(3.05, function()
				refreshAll()
			end)
			return
		end
		lobbyConfirmUntil = 0
		setModal(nil)
		Remotes.StageAction:FireServer("ReturnHangar")
	end
)

-- BOTTOM-CENTER COMBAT ACTION BAR (RUN | RELOAD + LIVE AMMO | GRENADE)
local combatActionBar = Instance.new("Frame")
combatActionBar.Name = "CombatActionBar"
combatActionBar.AnchorPoint = Vector2.new(0.5, 1)
combatActionBar.Position = UDim2.new(0.5, 0, 1, -14)
combatActionBar.Size = UDim2.fromOffset(466, 54)
combatActionBar.BackgroundTransparency = 1
combatActionBar.Parent = cityRoot

local cityRunBtn = Instance.new("TextButton")
cityRunBtn.Name = "CityRunBtn"
cityRunBtn.Position = UDim2.fromOffset(0, 0)
cityRunBtn.Size = UDim2.fromOffset(136, 54)
cityRunBtn.BackgroundColor3 = UIStyle.Colors.CardSlate
cityRunBtn.Font = Enum.Font.GothamBlack
cityRunBtn.TextColor3 = Color3.new(1, 1, 1)
cityRunBtn.Text = "RUN [SHIFT]"
cityRunBtn.Parent = combatActionBar
constrainTextSize(cityRunBtn, 14, 10)
UIStyle.addCorner(cityRunBtn, 14)
local cityRunStroke = UIStyle.addStroke(cityRunBtn, UIStyle.Colors.StrokeDark, 2.2)
UIStyle.addTextStroke(cityRunBtn, 1.5)
registerGlyph(cityRunBtn, Enum.KeyCode.ButtonL3, Vector2.new(1, 0), UDim2.new(1, -4, 0, 3), 18)
cityRunBtn.Activated:Connect(triggerToggleSprint)

local cityReloadBtn = Instance.new("TextButton")
cityReloadBtn.Name = "CityReloadBtn"
cityReloadBtn.Position = UDim2.fromOffset(144, 0)
cityReloadBtn.Size = UDim2.fromOffset(166, 54)
cityReloadBtn.BackgroundColor3 = UIStyle.Colors.CardDark
cityReloadBtn.ClipsDescendants = true
cityReloadBtn.Text = ""
cityReloadBtn.Parent = combatActionBar
UIStyle.addCorner(cityReloadBtn, 14)
local cityReloadStroke = UIStyle.addStroke(cityReloadBtn, UIStyle.Colors.StrokeDark, 2.2)
registerGlyph(cityReloadBtn, Enum.KeyCode.ButtonX, Vector2.new(1, 0), UDim2.new(1, -4, 0, 3), 18)

local reloadProgressFill = Instance.new("Frame")
reloadProgressFill.Name = "ReloadFill"
reloadProgressFill.AnchorPoint = Vector2.new(0, 1)
reloadProgressFill.Position = UDim2.fromScale(0, 1)
reloadProgressFill.Size = UDim2.new(1, 0, 0, 8)
reloadProgressFill.BackgroundColor3 = UIStyle.Colors.CyanShield
reloadProgressFill.BorderSizePixel = 0
reloadProgressFill.Parent = cityReloadBtn

local reloadTopLbl = Instance.new("TextLabel")
reloadTopLbl.Position = UDim2.fromOffset(8, 5)
reloadTopLbl.Size = UDim2.new(1, -16, 0, 22)
reloadTopLbl.BackgroundTransparency = 1
reloadTopLbl.Font = Enum.Font.GothamBlack
reloadTopLbl.TextColor3 = Color3.new(1, 1, 1)
reloadTopLbl.Text = "RELOAD [R]"
reloadTopLbl.ZIndex = 3
reloadTopLbl.Parent = cityReloadBtn
constrainTextSize(reloadTopLbl, 15, 10)
UIStyle.addTextStroke(reloadTopLbl, 1.5)

local reloadAmmoLbl = Instance.new("TextLabel")
reloadAmmoLbl.Position = UDim2.fromOffset(8, 25)
reloadAmmoLbl.Size = UDim2.new(1, -16, 0, 18)
reloadAmmoLbl.BackgroundTransparency = 1
reloadAmmoLbl.Font = Enum.Font.GothamBlack
reloadAmmoLbl.TextColor3 = UIStyle.Colors.CyanShield
reloadAmmoLbl.Text = "18 / 18 AMMO"
reloadAmmoLbl.ZIndex = 3
reloadAmmoLbl.Parent = cityReloadBtn
constrainTextSize(reloadAmmoLbl, 12, 9)
UIStyle.addTextStroke(reloadAmmoLbl, 1.3)

cityReloadBtn.Activated:Connect(triggerManualReload)

local throwGrenadeBtn = Instance.new("TextButton")
throwGrenadeBtn.Name = "ThrowGrenadeBtn"
throwGrenadeBtn.Position = UDim2.fromOffset(318, 0)
throwGrenadeBtn.Size = UDim2.fromOffset(148, 54)
throwGrenadeBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
throwGrenadeBtn.Font = Enum.Font.GothamBlack
throwGrenadeBtn.TextColor3 = Color3.new(1, 1, 1)
throwGrenadeBtn.Text = "GRENADE [G]"
throwGrenadeBtn.Parent = combatActionBar
constrainTextSize(throwGrenadeBtn, 14, 10)
UIStyle.addCorner(throwGrenadeBtn, 14)
UIStyle.addStroke(throwGrenadeBtn, UIStyle.Colors.StrokeDark, 2.2)
UIStyle.addTextStroke(throwGrenadeBtn, 1.6)
registerGlyph(throwGrenadeBtn, Enum.KeyCode.ButtonY, Vector2.new(1, 0), UDim2.new(1, -4, 0, 3), 18)

throwGrenadeBtn.Activated:Connect(triggerThrowGrenade)

-- =========================================================
-- 3. NON-BLOCKING SPOTLIGHT GUIDANCE + WARM 3D GUIDE BEAM
-- =========================================================
local tutorialCallout = Instance.new("Frame")
tutorialCallout.Name = "TutorialCallout"
tutorialCallout.Size = UDim2.fromOffset(238, 42)
tutorialCallout.BackgroundColor3 = UIStyle.Colors.GoldTop
tutorialCallout.Visible = false
tutorialCallout.ZIndex = 45
tutorialCallout.Parent = screenGui
UIStyle.addCorner(tutorialCallout, 12)
UIStyle.addStroke(tutorialCallout, UIStyle.Colors.StrokeDark, 2.4)

local tutorialText = Instance.new("TextLabel")
tutorialText.Position = UDim2.fromOffset(8, 0)
tutorialText.Size = UDim2.new(1, -16, 1, 0)
tutorialText.BackgroundTransparency = 1
tutorialText.Font = Enum.Font.GothamBlack
tutorialText.TextColor3 = Color3.fromRGB(26, 22, 12)
tutorialText.Text = "STEP IN BAY OR TAP PLAY!"
tutorialText.ZIndex = 46
tutorialText.Parent = tutorialCallout
constrainTextSize(tutorialText, 14, 10)

local playPulseStroke = Instance.new("UIStroke")
playPulseStroke.Color = Color3.fromRGB(255, 255, 255)
playPulseStroke.Thickness = 3.5
playPulseStroke.Enabled = false
playPulseStroke.Parent = playBtn

local guideTargetPart = Instance.new("Part")
guideTargetPart.Name = "__LocalGuideAnchor"
guideTargetPart.Size = Vector3.new(0.4, 0.4, 0.4)
guideTargetPart.Anchored = true
guideTargetPart.CanCollide = false
guideTargetPart.CanQuery = false
guideTargetPart.CanTouch = false
guideTargetPart.Transparency = 1
guideTargetPart.Parent = Workspace

local guideAtt0 = Instance.new("Attachment")
guideAtt0.Name = "GuideFromPlayer"

local guideAtt1 = Instance.new("Attachment")
guideAtt1.Name = "GuideToGoal"
guideAtt1.Parent = guideTargetPart

local guideBeam = Instance.new("Beam")
guideBeam.Name = "VisualObjectiveGuideBeam"
guideBeam.Attachment0 = guideAtt0
guideBeam.Attachment1 = guideAtt1
guideBeam.FaceCamera = true
guideBeam.Width0 = 0.70
guideBeam.Width1 = 0.95
guideBeam.LightEmission = 0.55
guideBeam.LightInfluence = 0
guideBeam.Color = ColorSequence.new(Color3.fromRGB(244, 198, 78), Color3.fromRGB(224, 172, 62))
guideBeam.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.45),
	NumberSequenceKeypoint.new(0.5, 0.22),
	NumberSequenceKeypoint.new(1, 0.35),
})
guideBeam.Enabled = false
guideBeam.Parent = guideTargetPart

-- =========================================================
-- 4. UNIFIED FLICKER-FREE MODALS (In-Place Reactive Updaters — Zero Button Destruction or Cursor Resets!)
-- =========================================================
local modalBackdrop = Instance.new("TextButton")
modalBackdrop.Name = "ModalBackdrop"
modalBackdrop.Size = UDim2.fromScale(1, 1)
modalBackdrop.BackgroundColor3 = Color3.fromRGB(10, 14, 22)
modalBackdrop.BackgroundTransparency = 0.35
modalBackdrop.AutoButtonColor = false
modalBackdrop.Selectable = false
modalBackdrop.Text = ""
modalBackdrop.Visible = false
modalBackdrop.ZIndex = 20
modalBackdrop.Parent = screenGui

modalBackdrop.Activated:Connect(function()
	if activeModal ~= "SecondChance" then
		setModal(nil)
	end
end)

local modalHost = Instance.new("Frame")
modalHost.Name = "ModalHost"
modalHost.AnchorPoint = Vector2.new(0.5, 0.5)
modalHost.Position = UDim2.fromScale(0.5, 0.5)
modalHost.Size = UDim2.fromOffset(920, 480)
modalHost.BackgroundTransparency = 1
modalHost.Visible = false
modalHost.ZIndex = 22
modalHost.Parent = screenGui
modalHostRef = modalHost

local function clearModalHost()
	defaultModalFocus = nil
	activeModalRefreshInPlace = nil
	headerCashTextRef = nil
	for _, c in modalHost:GetChildren() do
		c:Destroy()
	end
end

-- Only engages gamepad selection when first opening a modal or pressing gamepad bumpers — NEVER warps an active cursor!
local function focusModalForGamepad(forceGamepad: boolean?)
	if activeModal == nil then
		GuiService.SelectedObject = nil
		pcall(function()
			GamepadService:DisableGamepadCursor()
		end)
		return
	end
	if not forceGamepad and UserInputService.PreferredInput ~= Enum.PreferredInput.Gamepad then
		return
	end
	task.defer(function()
		if activeModal == nil then
			return
		end
		-- CRITICAL CURSOR FIX: If GamepadCursorEnabled is ALREADY active, NEVER call EnableGamepadCursor(target),
		-- which would snap the player's cursor back to defaultModalFocus!
		if GamepadService.GamepadCursorEnabled then
			return
		end
		local target = if defaultModalFocus and defaultModalFocus.Parent and defaultModalFocus.Visible
			then defaultModalFocus
			else nil
		pcall(function()
			GamepadService:EnableGamepadCursor(target)
		end)
		if target and not GamepadService.GamepadCursorEnabled then
			GuiService.SelectedObject = target
		end
	end)
end

local function makeOuterPanel(
	width: number,
	height: number,
	headerTitle: string,
	showCashHeader: boolean,
	allowClose: boolean?,
	showQuickNav: boolean?
): (Frame, TextLabel)
	modalHost.Size = UDim2.fromOffset(width, height)
	local panel = Instance.new("Frame")
	panel.Name = "ModalPanel"
	panel.Size = UDim2.fromScale(1, 1)
	panel.BackgroundColor3 = UIStyle.Colors.PanelOuter
	panel.Active = true
	panel.ZIndex = 22
	panel.Parent = modalHost
	UIStyle.addCorner(panel, 18)
	UIStyle.addStroke(panel, UIStyle.Colors.StrokeDark, 3.2)

	local header = Instance.new("Frame")
	header.Name = "Header"
	header.Size = UDim2.new(1, 0, 0, 56)
	header.BackgroundColor3 = UIStyle.Colors.PanelHeader
	header.ZIndex = 23
	header.Parent = panel
	UIStyle.addCorner(header, 18)

	local titleWidthScale = if showQuickNav then 0.295 elseif showCashHeader then 0.65 else 0.85
	local titleLbl = Instance.new("TextLabel")
	titleLbl.Name = "ModalTitleLbl"
	titleLbl.Position = UDim2.fromOffset(18, 0)
	titleLbl.Size = UDim2.new(titleWidthScale, 0, 1, 0)
	titleLbl.BackgroundTransparency = 1
	titleLbl.Font = Enum.Font.GothamBlack
	titleLbl.TextWrapped = false
	titleLbl.TextXAlignment = Enum.TextXAlignment.Left
	titleLbl.TextColor3 = UIStyle.Colors.TextGold
	titleLbl.Text = headerTitle
	titleLbl.ZIndex = 24
	titleLbl.Parent = header
	constrainTextSize(titleLbl, 21, 10)
	UIStyle.addTextStroke(titleLbl, 2.2)

	if showQuickNav then
		local navStrip = Instance.new("Frame")
		navStrip.Name = "QuickMenuStrip"
		navStrip.AnchorPoint = Vector2.new(0.5, 0.5)
		navStrip.Position = UDim2.new(0.535, 0, 0.5, 0)
		navStrip.Size = UDim2.fromOffset(376, 44)
		navStrip.BackgroundTransparency = 1
		navStrip.ZIndex = 24
		navStrip.Parent = header

		local navLayout = Instance.new("UIListLayout")
		navLayout.FillDirection = Enum.FillDirection.Horizontal
		navLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		navLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		navLayout.SortOrder = Enum.SortOrder.LayoutOrder
		navLayout.Padding = UDim.new(0, 4)
		navLayout.Parent = navStrip

		local navDefs = {
			{ Id = "Loadout", Label = "ARMORY" },
			{ Id = "Base", Label = "BASE" },
			{ Id = "Shop", Label = "SHOP" },
			{ Id = "Rewards", Label = "PRIZES" },
			{ Id = "Options", Label = "OPTIONS" },
		}
		for navIdx, nd in navDefs do
			local isCur = (activeModal == nd.Id)
			local nBtn = Instance.new("TextButton")
			nBtn.Name = "QuickNav_" .. nd.Id
			nBtn.LayoutOrder = navIdx
			nBtn.Size = UDim2.fromOffset(72, 44)
			nBtn.BackgroundColor3 = if isCur then UIStyle.Colors.GoldTop else UIStyle.Colors.CardDark
			nBtn.Font = Enum.Font.GothamBlack
			nBtn.TextColor3 = if isCur then Color3.fromRGB(28, 22, 10) else UIStyle.Colors.TextWhite
			nBtn.Text = nd.Label
			nBtn.ZIndex = 25
			nBtn.Parent = navStrip
			constrainTextSize(nBtn, 12, 9)
			UIStyle.addCorner(nBtn, 9)
			UIStyle.addStroke(nBtn, UIStyle.Colors.StrokeDark, 1.6)
			nBtn.Activated:Connect(function()
				if activeModal ~= nd.Id then
					setModal(nd.Id)
				end
			end)
		end
	end

	if showCashHeader then
		local hCash = Instance.new("TextButton")
		hCash.Name = "HeaderCashBtn"
		hCash.AnchorPoint = Vector2.new(1, 0.5)
		hCash.Position = UDim2.new(1, -54, 0.5, 0)
		hCash.Size = UDim2.fromOffset(164, 44)
		hCash.BackgroundColor3 = UIStyle.Colors.CardDark
		hCash.Text = ""
		hCash.ZIndex = 24
		hCash.Parent = header
		UIStyle.addCorner(hCash, 20)
		UIStyle.addStroke(hCash, UIStyle.Colors.StrokeDark, 1.8)
		UIStyle.makeCashIcon(hCash, 22, UDim2.new(0, 10, 0.5, 0)).ZIndex = 25

		local hcText = Instance.new("TextLabel")
		hcText.Name = "HeaderCashValue"
		hcText.Position = UDim2.fromOffset(36, 0)
		hcText.Size = UDim2.new(1, -70, 1, 0)
		hcText.BackgroundTransparency = 1
		hcText.Font = Enum.Font.GothamBlack
		hcText.TextXAlignment = Enum.TextXAlignment.Left
		hcText.TextColor3 = UIStyle.Colors.TextCash
		hcText.Text = "$" .. UIStyle.formatComma(profile.Coins or 0)
		hcText.ZIndex = 25
		hcText.Parent = hCash
		constrainTextSize(hcText, 17, 10)
		UIStyle.addTextStroke(hcText, 1.5)
		headerCashTextRef = hcText

		local plusBadge = Instance.new("TextLabel")
		plusBadge.AnchorPoint = Vector2.new(1, 0.5)
		plusBadge.Position = UDim2.new(1, -6, 0.5, 0)
		plusBadge.Size = UDim2.fromOffset(26, 26)
		plusBadge.BackgroundColor3 = UIStyle.Colors.GreenTop
		plusBadge.Font = Enum.Font.GothamBlack
		plusBadge.TextSize = 17
		plusBadge.TextColor3 = Color3.new(1, 1, 1)
		plusBadge.Text = "+"
		plusBadge.ZIndex = 25
		plusBadge.Parent = hCash
		UIStyle.addCorner(plusBadge, 13)
		UIStyle.addStroke(plusBadge, UIStyle.Colors.StrokeDark, 1.5)

		hCash.Activated:Connect(function()
			activeShopTab = "Cash"
			setModal("Shop")
		end)
	end

	if allowClose ~= false then
		local closeBtn = UIStyle.makeCloseButton(panel, function()
			setModal(nil)
		end)
		registerGlyph(closeBtn, Enum.KeyCode.ButtonB, Vector2.new(0, 1), UDim2.new(0, -4, 1, 4), 18)
	end
	refreshGamepadGlyphs()
	return panel, titleLbl
end

local function updateSegmentedBarInPlace(barRow: Frame, baseVal: number, candVal: number?, fillColor: Color3)
	for _, ch in barRow:GetChildren() do
		if ch:IsA("Frame") then
			local segIdx = ch.LayoutOrder
			if candVal ~= nil then
				if candVal > baseVal and segIdx > baseVal and segIdx <= candVal then
					ch.BackgroundColor3 = UIStyle.Colors.TickDelta
				elseif segIdx <= math.min(baseVal, candVal) then
					ch.BackgroundColor3 = fillColor
				else
					ch.BackgroundColor3 = UIStyle.Colors.TickEmpty
				end
			else
				ch.BackgroundColor3 = if segIdx <= baseVal then fillColor else UIStyle.Colors.TickEmpty
			end
		end
	end
end

-- ============================================================================
-- ARMORY & GEAR MODAL (9 Blasters with 10-Level Weapon Upgrades + Max Mastery Bonus, 4 Shields, 3 Grenades)
-- ============================================================================
local function renderLoadoutModal()
	clearModalHost()
	local panel, _ = makeOuterPanel(956, 548, "ARMORY & UPGRADES", true, true, true)

	local tabs = {
		{ Id = "Weapons", Label = string.format("BLASTERS (%d)", #Config.Weapons) },
		{ Id = "Armors", Label = string.format("EXO-SHIELDS (%d)", #Config.Armors) },
		{ Id = "Grenades", Label = string.format("GRENADES (%d)", #Config.Grenades) },
	}
	for i, tabInfo in tabs do
		local isSel = (activeLoadoutTab == tabInfo.Id)
		local tBtn = Instance.new("TextButton")
		tBtn.Name = "Tab_" .. tabInfo.Id
		tBtn.Position = UDim2.fromOffset(22 + (i - 1) * 194, 64)
		tBtn.Size = UDim2.fromOffset(184, 42)
		tBtn.BackgroundColor3 = if isSel then UIStyle.Colors.GoldTop else UIStyle.Colors.PanelInner
		tBtn.Font = Enum.Font.GothamBlack
		tBtn.TextColor3 = if isSel then Color3.fromRGB(28, 22, 10) else UIStyle.Colors.TextWhite
		tBtn.Text = tabInfo.Label
		tBtn.ZIndex = 24
		tBtn.Parent = panel
		constrainTextSize(tBtn, 15, 11)
		UIStyle.addCorner(tBtn, 10)
		UIStyle.addStroke(tBtn, UIStyle.Colors.StrokeDark, 2.0)
		if i == 1 then
			registerGlyph(tBtn, Enum.KeyCode.ButtonL1, Vector2.new(0, 0.5), UDim2.new(0, 5, 0.5, 0), 18)
		elseif i == #tabs then
			registerGlyph(tBtn, Enum.KeyCode.ButtonR1, Vector2.new(1, 0.5), UDim2.new(1, -5, 0.5, 0), 18)
		end

		tBtn.Activated:Connect(function()
			if activeLoadoutTab ~= tabInfo.Id then
				activeLoadoutTab = tabInfo.Id :: any
				renderLoadoutModal()
			end
		end)
	end

	local kind: "Weapon" | "Armor" | "Grenade" = if activeLoadoutTab == "Armors"
		then "Armor"
		elseif activeLoadoutTab == "Grenades" then "Grenade"
		else "Weapon"

	local list: { any } = if kind == "Armor"
		then Config.Armors
		elseif kind == "Grenade" then Config.Grenades
		else Config.Weapons

	local count = #list
	local useScroll = (count > 5)
	local cardWidth = if useScroll then 182 elseif count == 5 then 176 elseif count == 4 then 218 else 288
	local gap = 10

	local cardsContainer: GuiObject
	local scrollHolder: ScrollingFrame? = nil
	if useScroll then
		local sf = Instance.new("ScrollingFrame")
		sf.Name = "CardsScroll"
		sf.Position = UDim2.fromOffset(16, 112)
		sf.Size = UDim2.fromOffset(924, 424)
		sf.BackgroundTransparency = 1
		sf.BorderSizePixel = 0
		sf.ScrollingDirection = Enum.ScrollingDirection.X
		sf.ScrollBarThickness = 7
		sf.ScrollBarImageColor3 = UIStyle.Colors.GoldTop
		sf.CanvasSize = UDim2.fromOffset(count * (cardWidth + gap) + 8, 0)
		sf.ZIndex = 23
		sf.Parent = panel
		cardsContainer = sf
		scrollHolder = sf
	else
		local fr = Instance.new("Frame")
		fr.Name = "CardsRow"
		fr.Position = UDim2.fromOffset(18, 112)
		fr.Size = UDim2.fromOffset(920, 424)
		fr.BackgroundTransparency = 1
		fr.ZIndex = 23
		fr.Parent = panel
		cardsContainer = fr
	end

	local statSpecs = {
		{ Key = "Armor", Label = "HP", Color = Color3.fromRGB(56, 182, 255) },
		{ Key = "Power", Label = "DMG", Color = Color3.fromRGB(242, 92, 84) },
		{ Key = "FireRate", Label = "ROF", Color = Color3.fromRGB(255, 208, 68) },
		{ Key = "Speed", Label = "SPD", Color = Color3.fromRGB(116, 228, 104) },
	}

	local cardUpdaters: { () -> () } = {}
	local initialEquippedIdx = 1

	for idx, item in list do
		local card = Instance.new("Frame")
		card.Name = "Card_" .. item.Id
		card.Position = UDim2.fromOffset(2 + (idx - 1) * (cardWidth + gap), 2)
		card.Size = UDim2.fromOffset(cardWidth, 408)
		card.BackgroundColor3 = UIStyle.Colors.PanelInner
		card.ZIndex = 23
		card.Parent = cardsContainer
		UIStyle.addCorner(card, 14)
		local cardStroke = UIStyle.addStroke(card, UIStyle.Colors.StrokeDark, 2.2)

		local cTitle = Instance.new("TextLabel")
		cTitle.Position = UDim2.fromOffset(8, 5)
		cTitle.Size = UDim2.new(1, if kind == "Weapon" then -68 else -16, 0, 20)
		cTitle.BackgroundTransparency = 1
		cTitle.Font = Enum.Font.GothamBlack
		cTitle.TextWrapped = false
		cTitle.TextXAlignment = if kind == "Weapon" then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center
		cTitle.TextColor3 = UIStyle.Colors.TextWhite
		cTitle.Text = item.Name
		cTitle.ZIndex = 24
		cTitle.Parent = card
		constrainTextSize(cTitle, 15, 9)
		UIStyle.addTextStroke(cTitle, 1.8)

		local wLvPill: TextLabel? = nil
		if kind == "Weapon" then
			local lp = Instance.new("TextLabel")
			lp.Name = "WeaponLevelPill"
			lp.AnchorPoint = Vector2.new(1, 0)
			lp.Position = UDim2.new(1, -7, 0, 5)
			lp.Size = UDim2.fromOffset(56, 19)
			lp.BackgroundColor3 = UIStyle.Colors.CardDark
			lp.Font = Enum.Font.GothamBlack
			lp.TextColor3 = UIStyle.Colors.TextGold
			lp.Text = "LV.1/10"
			lp.ZIndex = 25
			lp.Parent = card
			constrainTextSize(lp, 10, 8)
			UIStyle.addCorner(lp, 7)
			wLvPill = lp
		end

		local catText = if kind == "Weapon" and type(item.CategoryTag) == "string"
			then item.CategoryTag
			elseif item.RobuxOnly == true then "ROBUX EXCLUSIVE"
			else item.Tagline or item.Rarity

		local catLbl = Instance.new("TextLabel")
		catLbl.Position = UDim2.fromOffset(8, 25)
		catLbl.Size = UDim2.new(1, -16, 0, 14)
		catLbl.BackgroundTransparency = 1
		catLbl.Font = Enum.Font.GothamBlack
		catLbl.TextXAlignment = if kind == "Weapon" then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center
		catLbl.TextColor3 = if item.RobuxOnly == true then UIStyle.Colors.TextGold else UIStyle.Colors.CyanShield
		catLbl.Text = string.upper(tostring(catText))
		catLbl.ZIndex = 24
		catLbl.Parent = card
		constrainTextSize(catLbl, 10, 8)
		UIStyle.addTextStroke(catLbl, 1.2)

		local vpBox = Instance.new("Frame")
		vpBox.Position = UDim2.fromOffset(9, 42)
		vpBox.Size = UDim2.new(1, -18, 0, 102)
		vpBox.BackgroundColor3 = Config.RarityColors[item.Rarity] or Color3.fromRGB(90, 110, 140)
		vpBox.ZIndex = 24
		vpBox.Parent = card
		UIStyle.addCorner(vpBox, 10)
		UIStyle.addStroke(vpBox, UIStyle.Colors.StrokeDark, 1.8)
		UIStyle.addGradient(vpBox, Color3.fromRGB(255, 255, 255), Color3.fromRGB(82, 88, 110), 90)

		local rarLbl = Instance.new("TextLabel")
		rarLbl.Position = UDim2.fromOffset(7, 4)
		rarLbl.Size = UDim2.fromOffset(64, 16)
		rarLbl.BackgroundTransparency = 1
		rarLbl.Font = Enum.Font.GothamBlack
		rarLbl.TextSize = 10
		rarLbl.TextXAlignment = Enum.TextXAlignment.Left
		rarLbl.TextColor3 = Color3.new(1, 1, 1)
		rarLbl.Text = item.Rarity
		rarLbl.ZIndex = 26
		rarLbl.Parent = vpBox
		UIStyle.addTextStroke(rarLbl, 1.4)

		local multPill = Instance.new("TextLabel")
		multPill.Name = "StatBadgePill"
		multPill.AnchorPoint = Vector2.new(1, 0)
		multPill.Position = UDim2.new(1, -5, 0, 4)
		multPill.Size = UDim2.fromOffset(92, 17)
		multPill.BackgroundColor3 = UIStyle.Colors.CardDark
		multPill.Font = Enum.Font.GothamBlack
		multPill.TextColor3 = UIStyle.Colors.TextGold
		multPill.Text = ""
		multPill.ZIndex = 26
		multPill.Parent = vpBox
		constrainTextSize(multPill, 10, 7)
		UIStyle.addCorner(multPill, 8)

		local vp = Instance.new("ViewportFrame")
		vp.Size = UDim2.fromScale(1, 1)
		vp.BackgroundTransparency = 1
		vp.ZIndex = 25
		vp.Parent = vpBox
		UIStyle.populateViewport(vp, kind, item.Id)

		local barRowsByKey: { [string]: Frame } = {}
		for sIdx, st in statSpecs do
			local yPos = 150 + (sIdx - 1) * 20
			local sTag = Instance.new("TextLabel")
			sTag.Position = UDim2.fromOffset(9, yPos)
			sTag.Size = UDim2.fromOffset(30, 14)
			sTag.BackgroundTransparency = 1
			sTag.Font = Enum.Font.GothamBlack
			sTag.TextSize = 10
			sTag.TextXAlignment = Enum.TextXAlignment.Left
			sTag.TextColor3 = st.Color
			sTag.Text = st.Label
			sTag.ZIndex = 24
			sTag.Parent = card

			local barRow = UIStyle.makeSegmentedBar(
				card,
				UDim2.fromOffset(40, yPos + 2),
				UDim2.new(1, -50, 0, 10),
				item.Stats[st.Key] or 5,
				nil,
				st.Color
			)
			barRow.ZIndex = 24
			for _, seg in barRow:GetChildren() do
				if seg:IsA("Frame") then
					seg.ZIndex = 24
				end
			end
			barRowsByKey[st.Key] = barRow
		end

		-- Max Mastery Bonus / Item Summary Strip
		local bonusStrip = Instance.new("Frame")
		bonusStrip.Name = "MasteryBonusBox"
		bonusStrip.Position = UDim2.fromOffset(9, 232)
		bonusStrip.Size = UDim2.new(1, -18, 0, 42)
		bonusStrip.BackgroundColor3 = UIStyle.Colors.CardDark
		bonusStrip.ZIndex = 24
		bonusStrip.Parent = card
		UIStyle.addCorner(bonusStrip, 9)
		local bonusStroke = UIStyle.addStroke(bonusStrip, UIStyle.Colors.StrokeDark, 1.4)

		local bonusLbl = Instance.new("TextLabel")
		bonusLbl.Position = UDim2.fromOffset(6, 3)
		bonusLbl.Size = UDim2.new(1, -12, 1, -6)
		bonusLbl.BackgroundTransparency = 1
		bonusLbl.Font = Enum.Font.GothamBlack
		bonusLbl.TextWrapped = true
		bonusLbl.TextXAlignment = Enum.TextXAlignment.Left
		bonusLbl.TextColor3 = UIStyle.Colors.TextMuted
		bonusLbl.Text = if kind == "Weapon" then tostring(item.MaxBonusSummary or "") else tostring(item.Tagline or "")
		bonusLbl.ZIndex = 25
		bonusLbl.Parent = bonusStrip
		constrainTextSize(bonusLbl, 10, 7)

		-- Per-Weapon Upgrade Button (visible on owned Blasters!)
		local upgWeaponBtn: TextButton? = nil
		local upgWeaponStroke: UIStroke? = nil
		if kind == "Weapon" then
			local uBtn = Instance.new("TextButton")
			uBtn.Name = "UpgradeWeaponBtn"
			uBtn.Position = UDim2.fromOffset(9, 280)
			uBtn.Size = UDim2.new(1, -18, 0, 56)
			uBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
			uBtn.Font = Enum.Font.GothamBlack
			uBtn.TextWrapped = false
			uBtn.TextColor3 = Color3.new(1, 1, 1)
			uBtn.Text = "UPGRADE +1"
			uBtn.Visible = false
			uBtn.ZIndex = 24
			uBtn.Parent = card
			constrainTextSize(uBtn, 13, 8)
			UIStyle.addCorner(uBtn, 11)
			upgWeaponStroke = UIStyle.addStroke(uBtn, UIStyle.Colors.StrokeDark, 2.0)
			UIStyle.addTextStroke(uBtn, 1.5)

			uBtn.Activated:Connect(function()
				local curWepLv = getWeaponLevelFromProfile(item.Id)
				if curWepLv >= Config.WeaponMaxLevel then
					return
				end
				invokeShop("WeaponUpgrade", item.Id)
			end)
			upgWeaponBtn = uBtn
		end

		local actBtn = Instance.new("TextButton")
		actBtn.Name = "ActionBtn"
		actBtn.Position = UDim2.fromOffset(9, 342)
		actBtn.Size = UDim2.new(1, -18, 0, 56)
		actBtn.Font = Enum.Font.GothamBlack
		actBtn.TextWrapped = false
		actBtn.ZIndex = 24
		actBtn.Parent = card
		constrainTextSize(actBtn, 15, 9)
		UIStyle.addCorner(actBtn, 12)
		local actStroke = UIStyle.addStroke(actBtn, UIStyle.Colors.StrokeDark, 2.0)
		UIStyle.addTextStroke(actBtn, 1.5)

		if defaultModalFocus == nil then
			defaultModalFocus = upgWeaponBtn or actBtn
		end

		if scrollHolder then
			local myX = (idx - 1) * (cardWidth + gap)
			local function keepCardVisible()
				if scrollHolder and scrollHolder.Parent then
					local curX = scrollHolder.CanvasPosition.X
					local viewW = scrollHolder.AbsoluteWindowSize.X
					if myX < curX then
						scrollHolder.CanvasPosition = Vector2.new(math.max(0, myX - 12), 0)
					elseif (myX + cardWidth) > (curX + viewW) then
						scrollHolder.CanvasPosition = Vector2.new(math.max(0, myX + cardWidth - viewW + 16), 0)
					end
				end
			end
			actBtn.SelectionGained:Connect(keepCardVisible)
			if upgWeaponBtn then
				upgWeaponBtn.SelectionGained:Connect(keepCardVisible)
			end
		end

		actBtn.Activated:Connect(function()
			local curEqId = if kind == "Armor"
				then profile.EquippedArmor
				elseif kind == "Grenade" then profile.EquippedGrenade
				else profile.EquippedWeapon
			local curOwnedMap = if kind == "Armor"
				then profile.OwnedArmors
				elseif kind == "Grenade" then profile.OwnedGrenades
				else profile.OwnedWeapons
			local isOwnedNow = curOwnedMap and curOwnedMap[item.Id] == true
			local isRobuxOnly = (item.RobuxOnly == true) and (item.GamePassId ~= nil)

			if item.Id == curEqId and isOwnedNow then
				return
			end
			if isRobuxOnly and not isOwnedNow then
				MarketplaceService:PromptGamePassPurchase(player, item.GamePassId)
				return
			end
			invokeShop(kind, item.Id)
		end)

		local function updateCardInPlace()
			local equippedId = if kind == "Armor"
				then profile.EquippedArmor
				elseif kind == "Grenade" then profile.EquippedGrenade
				else profile.EquippedWeapon
			local ownedMap = if kind == "Armor"
				then profile.OwnedArmors
				elseif kind == "Grenade" then profile.OwnedGrenades
				else profile.OwnedWeapons
			local equippedDef: any = if kind == "Armor"
				then Config.getArmor(equippedId)
				elseif kind == "Grenade" then Config.getGrenade(equippedId)
				else Config.getWeapon(equippedId)

			local isEq = (item.Id == equippedId)
			if isEq then
				initialEquippedIdx = idx
			end
			local isOwned = ownedMap and ownedMap[item.Id] == true
			local isRobuxOnly = (item.RobuxOnly == true) and (item.GamePassId ~= nil)
			local coins = profile.Coins or 0
			local hasCoins = coins >= (item.CostCoins or 0)

			local wLv = if kind == "Weapon" then getWeaponLevelFromProfile(item.Id) else 1
			local isMaxWep = (kind == "Weapon") and (wLv >= Config.WeaponMaxLevel)

			cardStroke.Color = if isMaxWep
				then UIStyle.Colors.GoldTop
				elseif isEq then UIStyle.Colors.CyanShield
				else UIStyle.Colors.StrokeDark
			cardStroke.Thickness = if isEq or isMaxWep then 2.8 else 2.2

			-- Live Stat Pill & Level Pill
			if kind == "Weapon" then
				local pwrLv = (profile.Upgrades and profile.Upgrades.BlasterPower) or 0
				local rofLv = (profile.Upgrades and profile.Upgrades.RapidFire) or 0
				local cmdLv = math.max(
					(profile.Shelter and profile.Shelter.CommandLevel) or 0,
					tonumber(coreShared:GetAttribute("ShelterCommandLevel")) or 0
				)
				local towLv = math.max(
					(profile.Shelter and profile.Shelter.TowerLevel) or 0,
					tonumber(coreShared:GetAttribute("ShelterTowerLevel")) or 0
				)
				local cDmg, _, cHs, _, _, _ = Config.getWeaponComputedStats(item.Id, wLv, pwrLv, rofLv, cmdLv, towLv)
				local pellets = tonumber(item.Pellets) or 1
				multPill.Text = if pellets > 1
					then string.format("%dx%d • %.1fx HS", cDmg, pellets, cHs)
					else string.format("%d DMG • %.1fx", cDmg, cHs)

				if wLvPill then
					wLvPill.Text = if isMaxWep then "MAX 10" else string.format("LV.%d/%d", wLv, Config.WeaponMaxLevel)
					wLvPill.BackgroundColor3 = if isMaxWep then UIStyle.Colors.GoldTop else UIStyle.Colors.CardDark
					wLvPill.TextColor3 = if isMaxWep then Color3.fromRGB(28, 22, 10) else UIStyle.Colors.TextGold
				end

				bonusLbl.Text = if isMaxWep
					then ("ACTIVE! " .. tostring(item.MaxBonusSummary or ""))
					else tostring(item.MaxBonusSummary or "")
				bonusLbl.TextColor3 = if isMaxWep then UIStyle.Colors.TextGold else UIStyle.Colors.TextMuted
				bonusStroke.Color = if isMaxWep then UIStyle.Colors.GoldTop else UIStyle.Colors.StrokeDark
			elseif kind == "Armor" then
				multPill.Text = string.format("x%.1f Cash", item.CashMultiplier)
				bonusLbl.Text = tostring(item.Tagline or "")
				bonusLbl.TextColor3 = UIStyle.Colors.TextWhite
			else
				multPill.Text = string.format("%d DMG", item.Damage)
				bonusLbl.Text = tostring(item.Tagline or "")
				bonusLbl.TextColor3 = UIStyle.Colors.TextWhite
			end

			-- Update 4 Segmented Stat Bars in-place (incorporating weapon level bonuses!)
			local eqWepLv = if kind == "Weapon" then getWeaponLevelFromProfile(equippedId) else 1
			local eqBonusSegs = math.floor(eqWepLv / 2)
			local candBonusSegs = if kind == "Weapon" then math.floor(wLv / 2) else 0
			local baseStats = if equippedDef then equippedDef.Stats else { Armor = 5, Power = 5, FireRate = 5, Speed = 5 }

			for _, st in statSpecs do
				local barRow = barRowsByKey[st.Key]
				if barRow then
					local boostEq = if kind == "Weapon" and (st.Key == "Power" or st.Key == "FireRate") then eqBonusSegs else 0
					local boostCand = if kind == "Weapon" and (st.Key == "Power" or st.Key == "FireRate") then candBonusSegs else 0
					local bVal = math.clamp((baseStats[st.Key] or 5) + boostEq, 1, 14)
					local cVal = math.clamp((item.Stats[st.Key] or 5) + boostCand, 1, 14)
					updateSegmentedBarInPlace(barRow, if isEq then cVal else bVal, if isEq then nil else cVal, st.Color)
				end
			end

			-- Update Weapon Upgrade Button + Equip/Unlock Action Button IN-PLACE!
			if kind == "Weapon" and upgWeaponBtn and upgWeaponStroke then
				if isOwned then
					upgWeaponBtn.Visible = true
					upgWeaponBtn.Position = UDim2.fromOffset(9, 280)
					upgWeaponBtn.Size = UDim2.new(1, -18, 0, 56)
					actBtn.Position = UDim2.fromOffset(9, 342)
					actBtn.Size = UDim2.new(1, -18, 0, 56)

					if isMaxWep then
						upgWeaponBtn.BackgroundColor3 = UIStyle.Colors.CardDark
						upgWeaponBtn.TextColor3 = UIStyle.Colors.TextGold
						upgWeaponBtn.Text = "MAX BONUS ACTIVE!"
						upgWeaponStroke.Color = UIStyle.Colors.GoldTop
					else
						local upCost = Config.getWeaponUpgradeCost(item.Id, wLv)
						local canUp = coins >= upCost
						upgWeaponBtn.BackgroundColor3 = if canUp then UIStyle.Colors.GreenTop else UIStyle.Colors.CardSlate
						upgWeaponBtn.TextColor3 = Color3.new(1, 1, 1)
						upgWeaponBtn.Text = string.format("UPGRADE LV.%d ($%s)", wLv + 1, UIStyle.formatComma(upCost))
						upgWeaponStroke.Color = if canUp then UIStyle.Colors.StrokeDark else UIStyle.Colors.StrokeDark
					end
				else
					upgWeaponBtn.Visible = false
					actBtn.Position = UDim2.fromOffset(9, 312)
					actBtn.Size = UDim2.new(1, -18, 0, 68)
				end
			else
				actBtn.Position = UDim2.fromOffset(9, 312)
				actBtn.Size = UDim2.new(1, -18, 0, 68)
			end

			if isEq and isOwned then
				actBtn.BackgroundColor3 = UIStyle.Colors.CardDark
				actBtn.TextColor3 = UIStyle.Colors.TextGold
				actBtn.Text = "EQUIPPED"
				actStroke.Color = UIStyle.Colors.CyanShield
			elseif isOwned then
				actBtn.BackgroundColor3 = UIStyle.Colors.GoldTop
				actBtn.TextColor3 = Color3.new(1, 1, 1)
				actBtn.Text = "EQUIP"
				actStroke.Color = UIStyle.Colors.StrokeDark
			elseif isRobuxOnly then
				actBtn.BackgroundColor3 = UIStyle.Colors.PurpleTop
				actBtn.TextColor3 = Color3.new(1, 1, 1)
				actBtn.Text = string.format("R$ %d", item.PriceRobux or 399)
				actStroke.Color = UIStyle.Colors.GoldTop
			elseif hasCoins then
				actBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
				actBtn.TextColor3 = Color3.new(1, 1, 1)
				actBtn.Text = "BUY  $" .. UIStyle.formatComma(item.CostCoins)
				actStroke.Color = UIStyle.Colors.StrokeDark
			else
				actBtn.BackgroundColor3 = UIStyle.Colors.CardSlate
				actBtn.TextColor3 = UIStyle.Colors.TextWhite
				actBtn.Text = "BUY  $" .. UIStyle.formatComma(item.CostCoins)
				actStroke.Color = UIStyle.Colors.StrokeDark
			end
		end

		table.insert(cardUpdaters, updateCardInPlace)
		updateCardInPlace()
	end

	if scrollHolder and initialEquippedIdx > 3 then
		scrollHolder.CanvasPosition = Vector2.new(math.max(0, (initialEquippedIdx - 2) * (cardWidth + gap)), 0)
	end

	activeModalRefreshInPlace = function()
		if headerCashTextRef then
			headerCashTextRef.Text = "$" .. UIStyle.formatComma(profile.Coins or 0)
		end
		for _, fn in cardUpdaters do
			fn()
		end
	end
	refreshGamepadGlyphs()
end

-- ============================================================================
-- 106-LEVEL 8-TRACK HUMAN-MADE STRONGHOLD BUILDER MODAL (With Max-Level Track Bonuses & In-Place Updates!)
-- ============================================================================
local function renderBaseModal()
	clearModalHost()
	local initTotalLv = sumProfileStrongholdLevels(profile.Shelter or {})
	local panel, modalTitleLbl = makeOuterPanel(
		956,
		560,
		string.format("STRONGHOLD (%d / %d)", initTotalLv, Config.Fortress.TotalMaxLevels),
		true,
		true,
		true
	)

	local trackUpdaters: { () -> () } = {}

	for idx, track in Config.ShelterTracks do
		local col = (idx - 1) % 4
		local row = math.floor((idx - 1) / 4)
		local card = Instance.new("Frame")
		card.Name = "Card_" .. track.Id
		card.Position = UDim2.fromOffset(18 + col * 232, 62 + row * 212)
		card.Size = UDim2.fromOffset(224, 204)
		card.BackgroundColor3 = UIStyle.Colors.PanelInner
		card.ZIndex = 23
		card.Parent = panel
		UIStyle.addCorner(card, 13)
		local cardStroke = UIStyle.addStroke(card, UIStyle.Colors.StrokeDark, 2.2)

		local cTitle = Instance.new("TextLabel")
		cTitle.Position = UDim2.fromOffset(9, 5)
		cTitle.Size = UDim2.fromOffset(146, 19)
		cTitle.BackgroundTransparency = 1
		cTitle.Font = Enum.Font.GothamBlack
		cTitle.TextWrapped = false
		cTitle.TextXAlignment = Enum.TextXAlignment.Left
		cTitle.TextColor3 = UIStyle.Colors.TextWhite
		cTitle.Text = track.Name
		cTitle.ZIndex = 24
		cTitle.Parent = card
		constrainTextSize(cTitle, 13, 8)
		UIStyle.addTextStroke(cTitle, 1.5)

		local lvPill = Instance.new("TextLabel")
		lvPill.AnchorPoint = Vector2.new(1, 0)
		lvPill.Position = UDim2.new(1, -8, 0, 5)
		lvPill.Size = UDim2.fromOffset(60, 19)
		lvPill.BackgroundColor3 = UIStyle.Colors.CardDark
		lvPill.Font = Enum.Font.GothamBlack
		lvPill.TextColor3 = UIStyle.Colors.TextGold
		lvPill.Text = string.format("0/%d", track.MaxLevel)
		lvPill.ZIndex = 25
		lvPill.Parent = card
		constrainTextSize(lvPill, 11, 8)
		UIStyle.addCorner(lvPill, 8)

		local vpBox = Instance.new("Frame")
		vpBox.Position = UDim2.fromOffset(9, 28)
		vpBox.Size = UDim2.fromOffset(80, 86)
		vpBox.BackgroundColor3 = track.Color
		vpBox.ZIndex = 24
		vpBox.Parent = card
		UIStyle.addCorner(vpBox, 10)
		UIStyle.addStroke(vpBox, UIStyle.Colors.StrokeDark, 1.6)
		UIStyle.addGradient(vpBox, Color3.fromRGB(255, 255, 255), Color3.fromRGB(64, 76, 98), 90)

		local vp = Instance.new("ViewportFrame")
		vp.Size = UDim2.fromScale(1, 1)
		vp.BackgroundTransparency = 1
		vp.ZIndex = 25
		vp.Parent = vpBox
		UIStyle.populateViewport(vp, "Shelter", track.PreviewAsset)

		local tierLbl = Instance.new("TextLabel")
		tierLbl.Position = UDim2.fromOffset(96, 27)
		tierLbl.Size = UDim2.fromOffset(120, 20)
		tierLbl.BackgroundTransparency = 1
		tierLbl.Font = Enum.Font.GothamBlack
		tierLbl.TextWrapped = false
		tierLbl.TextXAlignment = Enum.TextXAlignment.Left
		tierLbl.TextColor3 = UIStyle.Colors.TextGold
		tierLbl.Text = ""
		tierLbl.ZIndex = 24
		tierLbl.Parent = card
		constrainTextSize(tierLbl, 12, 7)
		UIStyle.addTextStroke(tierLbl, 1.3)

		local descLbl = Instance.new("TextLabel")
		descLbl.Position = UDim2.fromOffset(96, 48)
		descLbl.Size = UDim2.fromOffset(120, 52)
		descLbl.BackgroundTransparency = 1
		descLbl.Font = Enum.Font.GothamBold
		descLbl.TextWrapped = true
		descLbl.TextXAlignment = Enum.TextXAlignment.Left
		descLbl.TextYAlignment = Enum.TextYAlignment.Top
		descLbl.TextColor3 = UIStyle.Colors.TextMuted
		descLbl.Text = track.Summary
		descLbl.ZIndex = 24
		descLbl.Parent = card
		constrainTextSize(descLbl, 10, 7)

		local progressBg = Instance.new("Frame")
		progressBg.Position = UDim2.fromOffset(96, 104)
		progressBg.Size = UDim2.fromOffset(118, 9)
		progressBg.BackgroundColor3 = UIStyle.Colors.TickEmpty
		progressBg.ZIndex = 24
		progressBg.Parent = card
		UIStyle.addCorner(progressBg, 4)

		local progressFill = Instance.new("Frame")
		progressFill.Size = UDim2.fromScale(0.1, 1)
		progressFill.BackgroundColor3 = track.Color
		progressFill.BorderSizePixel = 0
		progressFill.ZIndex = 24
		progressFill.Parent = progressBg
		UIStyle.addCorner(progressFill, 4)

		-- Max-Level Extra Base Bonus Strip
		local maxBonusLbl = Instance.new("TextLabel")
		maxBonusLbl.Name = "MaxBonusLabel"
		maxBonusLbl.Position = UDim2.fromOffset(9, 118)
		maxBonusLbl.Size = UDim2.new(1, -18, 0, 24)
		maxBonusLbl.BackgroundTransparency = 1
		maxBonusLbl.Font = Enum.Font.GothamBlack
		maxBonusLbl.TextWrapped = true
		maxBonusLbl.TextXAlignment = Enum.TextXAlignment.Left
		maxBonusLbl.TextColor3 = UIStyle.Colors.CyanShield
		maxBonusLbl.Text = track.MaxBonusLabel
		maxBonusLbl.ZIndex = 24
		maxBonusLbl.Parent = card
		constrainTextSize(maxBonusLbl, 10, 7)
		UIStyle.addTextStroke(maxBonusLbl, 1.1)

		local upBtn = Instance.new("TextButton")
		upBtn.Name = "ActionBtn_" .. track.Id
		upBtn.Position = UDim2.fromOffset(9, 146)
		upBtn.Size = UDim2.new(1, -18, 0, 49)
		upBtn.Font = Enum.Font.GothamBlack
		upBtn.TextWrapped = false
		upBtn.ZIndex = 24
		upBtn.Parent = card
		constrainTextSize(upBtn, 14, 8)
		UIStyle.addCorner(upBtn, 11)
		local upStroke = UIStyle.addStroke(upBtn, UIStyle.Colors.StrokeDark, 2.0)
		UIStyle.addTextStroke(upBtn, 1.5)

		if defaultModalFocus == nil then
			defaultModalFocus = upBtn
		end

		upBtn.Activated:Connect(function()
			local curLv = getEffectiveStrongholdLevel(track.Id, track.StartLevel)
			if curLv < track.MaxLevel then
				invokeShop("ShelterUpgrade", track.Id)
			end
		end)

		local function updateTrackInPlace()
			local curLv = getEffectiveStrongholdLevel(track.Id, track.StartLevel)
			local isMax = (curLv >= track.MaxLevel)
			local cost = Config.getShelterUpgradeCost(track.Id, curLv)
			local canAfford = (profile.Coins or 0) >= cost

			cardStroke.Color = if isMax then UIStyle.Colors.GoldTop else UIStyle.Colors.StrokeDark
			cardStroke.Thickness = if isMax then 2.8 else 2.2

			lvPill.Text = if isMax then "MAX" else string.format("%d/%d", curLv, track.MaxLevel)
			lvPill.BackgroundColor3 = if isMax then UIStyle.Colors.GoldTop else UIStyle.Colors.CardDark
			lvPill.TextColor3 = if isMax then Color3.fromRGB(28, 22, 10) else UIStyle.Colors.TextGold

			tierLbl.Text = Config.getShelterTierTitle(track.Id, curLv)
			progressFill.Size = UDim2.fromScale(math.clamp(curLv / math.max(1, track.MaxLevel), 0.06, 1), 1)
			progressFill.BackgroundColor3 = if isMax then UIStyle.Colors.GoldTop else track.Color

			maxBonusLbl.Text = if isMax then ("ACTIVE! " .. track.MaxBonusLabel) else track.MaxBonusLabel
			maxBonusLbl.TextColor3 = if isMax then UIStyle.Colors.TextGold else UIStyle.Colors.CyanShield

			if isMax then
				upBtn.BackgroundColor3 = UIStyle.Colors.CardDark
				upBtn.TextColor3 = UIStyle.Colors.TextGold
				upBtn.Text = "MAX BONUS ACTIVE!"
				upStroke.Color = UIStyle.Colors.GoldTop
			elseif canAfford then
				upBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
				upBtn.TextColor3 = Color3.new(1, 1, 1)
				upBtn.Text = string.format("BUILD +1 LV  ($%s)", UIStyle.formatComma(cost))
				upStroke.Color = UIStyle.Colors.StrokeDark
			else
				upBtn.BackgroundColor3 = UIStyle.Colors.CardSlate
				upBtn.TextColor3 = UIStyle.Colors.TextWhite
				upBtn.Text = string.format("BUILD +1 LV  ($%s)", UIStyle.formatComma(cost))
				upStroke.Color = UIStyle.Colors.StrokeDark
			end
		end

		table.insert(trackUpdaters, updateTrackInPlace)
		updateTrackInPlace()
	end

	-- Bottom 4-Wall Integrity, Quick Repair & "START WAVE X >>" Intermission Strip (Updated 100% In-Place!)
	local repairBar = Instance.new("Frame")
	repairBar.Position = UDim2.fromOffset(18, 492)
	repairBar.Size = UDim2.new(1, -36, 0, 56)
	repairBar.BackgroundColor3 = UIStyle.Colors.PanelHeader
	repairBar.ZIndex = 23
	repairBar.Parent = panel
	UIStyle.addCorner(repairBar, 13)
	UIStyle.addStroke(repairBar, UIStyle.Colors.StrokeDark, 2.0)

	local statusTxt = Instance.new("TextLabel")
	statusTxt.Position = UDim2.fromOffset(16, 0)
	statusTxt.Size = UDim2.new(1, -246, 1, 0)
	statusTxt.BackgroundTransparency = 1
	statusTxt.Font = Enum.Font.GothamBlack
	statusTxt.TextXAlignment = Enum.TextXAlignment.Left
	statusTxt.TextColor3 = UIStyle.Colors.CyanShield
	statusTxt.Text = "4-SIDE STRONGHOLD WALLS: 100%"
	statusTxt.ZIndex = 24
	statusTxt.Parent = repairBar
	constrainTextSize(statusTxt, 14, 10)
	UIStyle.addTextStroke(statusTxt, 1.4)

	local repBtn = Instance.new("TextButton")
	repBtn.Name = "RepairWallBtn"
	repBtn.AnchorPoint = Vector2.new(1, 0.5)
	repBtn.Position = UDim2.new(1, -10, 0.5, 0)
	repBtn.Size = UDim2.fromOffset(214, 46)
	repBtn.BackgroundColor3 = UIStyle.Colors.CardSlate
	repBtn.Font = Enum.Font.GothamBlack
	repBtn.TextWrapped = false
	repBtn.TextColor3 = UIStyle.Colors.TextMuted
	repBtn.Text = "ALL 4 WALLS AT 100%"
	repBtn.ZIndex = 24
	repBtn.Parent = repairBar
	constrainTextSize(repBtn, 14, 9)
	UIStyle.addCorner(repBtn, 10)
	UIStyle.addStroke(repBtn, UIStyle.Colors.StrokeDark, 1.8)

	repBtn.Activated:Connect(function()
		local sHp = tonumber(coreShared:GetAttribute("ShelterHP")) or 1920
		local sMax = math.max(1, tonumber(coreShared:GetAttribute("ShelterMaxHP")) or 1920)
		if sHp < sMax then
			invokeShop("RepairShelter", "Full")
		end
	end)

	local startBtn = Instance.new("TextButton")
	startBtn.Name = "BaseStartNextWaveBtn"
	startBtn.AnchorPoint = Vector2.new(1, 0.5)
	startBtn.Position = UDim2.new(1, -10, 0.5, 0)
	startBtn.Size = UDim2.fromOffset(198, 46)
	startBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
	startBtn.Font = Enum.Font.GothamBlack
	startBtn.TextColor3 = Color3.new(1, 1, 1)
	startBtn.Text = "START WAVE 2 >>"
	startBtn.Visible = false
	startBtn.ZIndex = 24
	startBtn.Parent = repairBar
	constrainTextSize(startBtn, 15, 10)
	UIStyle.addCorner(startBtn, 10)
	UIStyle.addStroke(startBtn, UIStyle.Colors.GoldTop, 2.0)
	UIStyle.addGradient(startBtn, UIStyle.Colors.GreenTop, UIStyle.Colors.GreenBottom, 90)
	UIStyle.addTextStroke(startBtn, 1.5)

	startBtn.Activated:Connect(function()
		setModal(nil)
		Remotes.StageAction:FireServer("StartNextWave")
	end)

	local function updateRepairBarInPlace()
		local totalLv = sumProfileStrongholdLevels(profile.Shelter or {})
		modalTitleLbl.Text = string.format("STRONGHOLD (%d / %d)", totalLv, Config.Fortress.TotalMaxLevels)
		if headerCashTextRef then
			headerCashTextRef.Text = "$" .. UIStyle.formatComma(profile.Coins or 0)
		end

		local sHp = tonumber(coreShared:GetAttribute("ShelterHP")) or 1920
		local sMax = math.max(1, tonumber(coreShared:GetAttribute("ShelterMaxHP")) or 1920)
		local anyBreached = (coreShared:GetAttribute("ShelterBreached") == true)
		local inIntermission = (tostring(player:GetAttribute("Location") or "Hangar") == "City")
			and (tostring(coreShared:GetAttribute("Phase") or "") == "StageCleared"
				or tostring(coreShared:GetAttribute("Phase") or "") == "CheckpointReady")

		statusTxt.Size = UDim2.new(1, if inIntermission then -450 else -246, 1, 0)
		statusTxt.TextColor3 = if anyBreached then UIStyle.Colors.RedClose else UIStyle.Colors.CyanShield
		statusTxt.Text = if anyBreached
			then string.format("WALL BREACH DETECTED! (%d / %d HP)", sHp, sMax)
			else string.format("4-SIDE STRONGHOLD WALLS: %d / %d HP", sHp, sMax)

		local needRepair = (sHp < sMax)
		local wallLv = getEffectiveStrongholdLevel("WallLevel", 1)
		local repairCost = Config.getShelterRepairCost(sHp, sMax, wallLv)
		local canAffordRepair = (profile.Coins or 0) >= repairCost
		repBtn.Position = UDim2.new(1, if inIntermission then -218 else -10, 0.5, 0)
		repBtn.BackgroundColor3 = if (not needRepair or not canAffordRepair) then UIStyle.Colors.CardSlate else UIStyle.Colors.GoldTop
		repBtn.TextColor3 = if not needRepair
			then UIStyle.Colors.TextMuted
			elseif canAffordRepair then Color3.fromRGB(28, 22, 10)
			else UIStyle.Colors.TextWhite
		repBtn.Text = if not needRepair
			then "ALL 4 WALLS AT 100%"
			else string.format("REPAIR WALLS ($%s)", UIStyle.formatComma(repairCost))

		startBtn.Visible = inIntermission
		if inIntermission then
			local nextW = tonumber(coreShared:GetAttribute("NextWaveNumber")) or ((tonumber(coreShared:GetAttribute("Stage")) or 1) + 1)
			startBtn.Text = string.format("START WAVE %d >>", nextW)
		end
	end

	updateRepairBarInPlace()

	activeModalRefreshInPlace = function()
		for _, fn in trackUpdaters do
			fn()
		end
		updateRepairBarInPlace()
	end
end

local function renderShopModal()
	clearModalHost()
	local panel, _ = makeOuterPanel(920, 480, "SHOP", true, true, true)
	local shopUpdaters: { () -> () } = {}

	local tabs = {
		{ Id = "Boxes", Label = "SUPPLY BOX" },
		{ Id = "Premium", Label = "PREMIUM" },
		{ Id = "Cash", Label = "CASH" },
	}
	for i, t in tabs do
		local isSel = (activeShopTab == t.Id)
		local tabBtn = Instance.new("TextButton")
		tabBtn.Name = "Tab_" .. t.Id
		tabBtn.Position = UDim2.fromOffset(18, 72 + (i - 1) * 128)
		tabBtn.Size = UDim2.fromOffset(162, 116)
		tabBtn.BackgroundColor3 = if isSel then UIStyle.Colors.GoldTop else UIStyle.Colors.PanelInner
		tabBtn.Text = ""
		tabBtn.ZIndex = 24
		tabBtn.Parent = panel
		UIStyle.addCorner(tabBtn, 14)
		UIStyle.addStroke(tabBtn, if isSel then Color3.new(1, 1, 1) else UIStyle.Colors.StrokeDark, 2.4)
		if i == 1 then
			registerGlyph(tabBtn, Enum.KeyCode.ButtonL1, Vector2.new(0, 0), UDim2.fromOffset(6, 6), 18)
		elseif i == #tabs then
			registerGlyph(tabBtn, Enum.KeyCode.ButtonR1, Vector2.new(1, 0), UDim2.new(1, -6, 0, 6), 18)
		end

		if t.Id == "Boxes" then
			UIStyle.makeCrateGraphic(tabBtn, 58, UDim2.new(0.5, 0, 0, 42)).ZIndex = 25
		elseif t.Id == "Cash" then
			UIStyle.makeCashIcon(tabBtn, 54, UDim2.new(0.5, 0, 0, 42), Vector2.new(0.5, 0.5)).ZIndex = 25
		else
			local badge = Instance.new("Frame")
			badge.AnchorPoint = Vector2.new(0.5, 0.5)
			badge.Position = UDim2.new(0.5, 0, 0, 42)
			badge.Size = UDim2.fromOffset(64, 42)
			badge.BackgroundColor3 = Color3.fromRGB(224, 68, 76)
			badge.ZIndex = 25
			badge.Parent = tabBtn
			UIStyle.addCorner(badge, 10)
			UIStyle.addStroke(badge, UIStyle.Colors.StrokeDark, 1.8)
			local bt = Instance.new("TextLabel")
			bt.Size = UDim2.fromScale(1, 1)
			bt.BackgroundTransparency = 1
			bt.Font = Enum.Font.GothamBlack
			bt.TextSize = 14
			bt.TextColor3 = Color3.new(1, 1, 1)
			bt.Text = "GODLY"
			bt.ZIndex = 26
			bt.Parent = badge
		end

		local tLbl = Instance.new("TextLabel")
		tLbl.AnchorPoint = Vector2.new(0.5, 1)
		tLbl.Position = UDim2.new(0.5, 0, 1, -10)
		tLbl.Size = UDim2.new(1, -10, 0, 22)
		tLbl.BackgroundTransparency = 1
		tLbl.Font = Enum.Font.GothamBlack
		tLbl.TextSize = 14
		tLbl.TextColor3 = if isSel then Color3.fromRGB(28, 22, 10) else UIStyle.Colors.TextWhite
		tLbl.Text = t.Label
		tLbl.ZIndex = 25
		tLbl.Parent = tabBtn
		if not isSel then
			UIStyle.addTextStroke(tLbl, 1.4)
		end

		tabBtn.Activated:Connect(function()
			if activeShopTab ~= t.Id then
				activeShopTab = t.Id :: any
				renderShopModal()
			end
		end)
	end

	local content = Instance.new("Frame")
	content.Position = UDim2.fromOffset(198, 72)
	content.Size = UDim2.fromOffset(702, 388)
	content.BackgroundTransparency = 1
	content.ZIndex = 23
	content.Parent = panel

	if activeShopTab == "Boxes" then
		local topCard = Instance.new("Frame")
		topCard.Size = UDim2.new(1, 0, 0, 172)
		topCard.BackgroundColor3 = UIStyle.Colors.PanelInner
		topCard.ZIndex = 24
		topCard.Parent = content
		UIStyle.addCorner(topCard, 14)
		UIStyle.addStroke(topCard, UIStyle.Colors.StrokeDark, 2.2)

		UIStyle.makeCrateGraphic(topCard, 96, UDim2.fromOffset(72, 86)).ZIndex = 25

		local headline = Instance.new("TextLabel")
		headline.Position = UDim2.fromOffset(138, 12)
		headline.Size = UDim2.new(1, -150, 0, 26)
		headline.BackgroundTransparency = 1
		headline.Font = Enum.Font.GothamBlack
		headline.TextXAlignment = Enum.TextXAlignment.Left
		headline.TextColor3 = UIStyle.Colors.TextGold
		headline.Text = "Every box unlocks 1 gear item (duplicates award bonus cash)!"
		headline.ZIndex = 25
		headline.Parent = topCard
		constrainTextSize(headline, 17, 11)
		UIStyle.addTextStroke(headline, 1.6)

		local dropCount = math.max(1, #Config.CrateDrops)
		local miniGap = 5
		local miniW = math.floor((552 - (dropCount - 1) * miniGap) / dropCount)
		for idx, drop in Config.CrateDrops do
			local mini = Instance.new("Frame")
			mini.Position = UDim2.fromOffset(138 + (idx - 1) * (miniW + miniGap), 46)
			mini.Size = UDim2.fromOffset(miniW, 114)
			mini.BackgroundColor3 = Config.RarityColors[drop.Rarity] or UIStyle.Colors.CardSlate
			mini.ZIndex = 25
			mini.Parent = topCard
			UIStyle.addCorner(mini, 10)
			UIStyle.addStroke(mini, UIStyle.Colors.StrokeDark, 1.8)

			local mName = Instance.new("TextLabel")
			mName.Position = UDim2.fromOffset(3, 4)
			mName.Size = UDim2.new(1, -6, 0, 18)
			mName.BackgroundTransparency = 1
			mName.Font = Enum.Font.GothamBlack
			mName.TextColor3 = Color3.new(1, 1, 1)
			mName.Text = drop.Name
			mName.ZIndex = 26
			mName.Parent = mini
			constrainTextSize(mName, 11, 7)
			UIStyle.addTextStroke(mName, 1.3)

			local mVp = Instance.new("ViewportFrame")
			mVp.Position = UDim2.fromOffset(4, 22)
			mVp.Size = UDim2.fromOffset(miniW - 8, 64)
			mVp.BackgroundTransparency = 1
			mVp.ZIndex = 26
			mVp.Parent = mini
			UIStyle.populateViewport(mVp, drop.Kind, drop.ItemId)

			local mOdds = Instance.new("TextLabel")
			mOdds.AnchorPoint = Vector2.new(0.5, 1)
			mOdds.Position = UDim2.new(0.5, 0, 1, -4)
			mOdds.Size = UDim2.new(1, -4, 0, 20)
			mOdds.BackgroundTransparency = 1
			mOdds.Font = Enum.Font.GothamBlack
			mOdds.TextSize = 14
			mOdds.TextColor3 = Color3.new(1, 1, 1)
			mOdds.Text = drop.OddsLabel
			mOdds.ZIndex = 26
			mOdds.Parent = mini
			UIStyle.addTextStroke(mOdds, 1.5)
		end

		local bundleSpecs = {
			{ Count = "10", Label = "10 BOXES", Sub = "BEST VALUE!", Cash = Config.CratePrices.TenBoxesCash },
			{ Count = "3", Label = "3 BOXES", Sub = "SAVE $250!", Cash = Config.CratePrices.ThreeBoxesCash },
			{ Count = "1", Label = "1 BOX", Sub = "1 GEAR DROP", Cash = Config.CratePrices.OneBoxCash },
		}
		for idx, b in bundleSpecs do
			local bCard = Instance.new("Frame")
			bCard.Position = UDim2.fromOffset((idx - 1) * 238, 186)
			bCard.Size = UDim2.fromOffset(224, 198)
			bCard.BackgroundColor3 = UIStyle.Colors.PanelInner
			bCard.ZIndex = 24
			bCard.Parent = content
			UIStyle.addCorner(bCard, 14)
			UIStyle.addStroke(bCard, UIStyle.Colors.StrokeDark, 2.2)

			local bTitle = Instance.new("TextLabel")
			bTitle.Position = UDim2.fromOffset(0, 10)
			bTitle.Size = UDim2.new(1, 0, 0, 26)
			bTitle.BackgroundTransparency = 1
			bTitle.Font = Enum.Font.GothamBlack
			bTitle.TextSize = 20
			bTitle.TextColor3 = Color3.new(1, 1, 1)
			bTitle.Text = b.Label
			bTitle.ZIndex = 25
			bTitle.Parent = bCard
			UIStyle.addTextStroke(bTitle, 1.8)

			UIStyle.makeCrateGraphic(bCard, 56, UDim2.new(0.5, 0, 0, 74)).ZIndex = 25

			local bSub = Instance.new("TextLabel")
			bSub.Position = UDim2.fromOffset(8, 104)
			bSub.Size = UDim2.new(1, -16, 0, 18)
			bSub.BackgroundTransparency = 1
			bSub.Font = Enum.Font.GothamBlack
			bSub.TextSize = 12
			bSub.TextColor3 = UIStyle.Colors.TextGold
			bSub.Text = b.Sub
			bSub.ZIndex = 25
			bSub.Parent = bCard
			UIStyle.addTextStroke(bSub, 1.3)

			local cashBtn = Instance.new("TextButton")
			cashBtn.Position = UDim2.fromOffset(14, 128)
			cashBtn.Size = UDim2.new(1, -28, 0, 56)
			cashBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
			cashBtn.Font = Enum.Font.GothamBlack
			cashBtn.TextSize = 20
			cashBtn.TextColor3 = Color3.new(1, 1, 1)
			cashBtn.Text = "$" .. UIStyle.formatComma(b.Cash)
			cashBtn.ZIndex = 25
			cashBtn.Parent = bCard
			UIStyle.addCorner(cashBtn, 12)
			UIStyle.addStroke(cashBtn, UIStyle.Colors.StrokeDark, 2.0)
			UIStyle.addTextStroke(cashBtn, 1.7)

			if idx == 3 then
				defaultModalFocus = cashBtn
			end

			cashBtn.Activated:Connect(function()
				invokeShop("BuyCrateCash", b.Count)
			end)

			table.insert(shopUpdaters, function()
				local canAfford = (profile.Coins or 0) >= b.Cash
				cashBtn.BackgroundColor3 = if canAfford then UIStyle.Colors.GreenTop else UIStyle.Colors.CardSlate
			end)
		end

	elseif activeShopTab == "Premium" then
		for idx, pCard in Config.PremiumCards do
			local card = Instance.new("Frame")
			card.Position = UDim2.fromOffset((idx - 1) * 238, 0)
			card.Size = UDim2.fromOffset(224, 384)
			card.BackgroundColor3 = UIStyle.Colors.PanelInner
			card.ZIndex = 24
			card.Parent = content
			UIStyle.addCorner(card, 14)
			UIStyle.addStroke(card, UIStyle.Colors.StrokeDark, 2.2)

			local cTitle = Instance.new("TextLabel")
			cTitle.Position = UDim2.fromOffset(8, 8)
			cTitle.Size = UDim2.new(1, -16, 0, 28)
			cTitle.BackgroundTransparency = 1
			cTitle.Font = Enum.Font.GothamBlack
			cTitle.TextColor3 = Color3.new(1, 1, 1)
			cTitle.Text = pCard.Name
			cTitle.ZIndex = 25
			cTitle.Parent = card
			constrainTextSize(cTitle, 20, 12)
			UIStyle.addTextStroke(cTitle, 1.8)

			local vpStage = Instance.new("Frame")
			vpStage.Position = UDim2.fromOffset(10, 42)
			vpStage.Size = UDim2.new(1, -20, 0, 148)
			vpStage.BackgroundColor3 = Color3.fromRGB(224, 72, 76)
			vpStage.ZIndex = 25
			vpStage.Parent = card
			UIStyle.addCorner(vpStage, 12)
			UIStyle.addStroke(vpStage, UIStyle.Colors.StrokeDark, 1.8)
			UIStyle.addGradient(vpStage, Color3.fromRGB(248, 92, 96), Color3.fromRGB(132, 34, 44), 90)

			local gLbl = Instance.new("TextLabel")
			gLbl.Position = UDim2.fromOffset(8, 6)
			gLbl.Size = UDim2.fromOffset(80, 20)
			gLbl.BackgroundTransparency = 1
			gLbl.Font = Enum.Font.GothamBlack
			gLbl.TextSize = 13
			gLbl.TextXAlignment = Enum.TextXAlignment.Left
			gLbl.TextColor3 = Color3.new(1, 1, 1)
			gLbl.Text = "GODLY"
			gLbl.ZIndex = 27
			gLbl.Parent = vpStage
			UIStyle.addTextStroke(gLbl, 1.5)

			local mPill = Instance.new("TextLabel")
			mPill.AnchorPoint = Vector2.new(1, 0)
			mPill.Position = UDim2.new(1, -6, 0, 6)
			mPill.Size = UDim2.fromOffset(96, 20)
			mPill.BackgroundColor3 = UIStyle.Colors.CardDark
			mPill.Font = Enum.Font.GothamBlack
			mPill.TextSize = 10
			mPill.TextColor3 = UIStyle.Colors.TextGold
			mPill.Text = pCard.MultiplierTag
			mPill.ZIndex = 27
			mPill.Parent = vpStage
			UIStyle.addCorner(mPill, 10)

			local vp = Instance.new("ViewportFrame")
			vp.Size = UDim2.fromScale(1, 1)
			vp.BackgroundTransparency = 1
			vp.ZIndex = 26
			vp.Parent = vpStage
			UIStyle.populateViewport(vp, pCard.PreviewKind, pCard.PreviewId)

			local statSpecs = {
				{ Key = "Armor", Color = Color3.fromRGB(56, 182, 255) },
				{ Key = "Power", Color = Color3.fromRGB(242, 92, 84) },
				{ Key = "FireRate", Color = Color3.fromRGB(255, 208, 68) },
				{ Key = "Speed", Color = Color3.fromRGB(116, 228, 104) },
			}
			for sIdx, st in statSpecs do
				local row = UIStyle.makeSegmentedBar(
					card,
					UDim2.fromOffset(14, 202 + (sIdx - 1) * 24),
					UDim2.fromOffset(196, 13),
					(pCard.Stats :: any)[st.Key] or 13,
					nil,
					st.Color
				)
				row.ZIndex = 25
				for _, seg in row:GetChildren() do
					if seg:IsA("Frame") then
						seg.ZIndex = 25
					end
				end
			end

			local buyBtn = Instance.new("TextButton")
			buyBtn.Position = UDim2.fromOffset(12, 310)
			buyBtn.Size = UDim2.new(1, -24, 0, 58)
			buyBtn.BackgroundColor3 = UIStyle.Colors.PurpleTop
			buyBtn.Font = Enum.Font.GothamBlack
			buyBtn.TextSize = 20
			buyBtn.TextColor3 = Color3.new(1, 1, 1)
			buyBtn.Text = string.format("R$ %d", pCard.PriceRobux)
			buyBtn.ZIndex = 25
			buyBtn.Parent = card
			UIStyle.addCorner(buyBtn, 12)
			UIStyle.addStroke(buyBtn, UIStyle.Colors.StrokeDark, 2.0)
			local buyGrad = UIStyle.addGradient(buyBtn, UIStyle.Colors.PurpleTop, UIStyle.Colors.PurpleBottom, 90)
			UIStyle.addTextStroke(buyBtn, 1.7)

			if defaultModalFocus == nil then
				defaultModalFocus = buyBtn
			end

			buyBtn.Activated:Connect(function()
				local ownedNow = profile.OwnedPasses and profile.OwnedPasses[pCard.Id] == true
				if not ownedNow then
					MarketplaceService:PromptGamePassPurchase(player, pCard.GamePassId)
				end
			end)

			table.insert(shopUpdaters, function()
				local ownedNow = profile.OwnedPasses and profile.OwnedPasses[pCard.Id] == true
				buyGrad.Enabled = not ownedNow
				buyBtn.BackgroundColor3 = if ownedNow then UIStyle.Colors.CardDark else UIStyle.Colors.PurpleTop
				buyBtn.TextColor3 = if ownedNow then UIStyle.Colors.TextGold else Color3.new(1, 1, 1)
				buyBtn.Text = if ownedNow then "OWNED" else string.format("R$ %d", pCard.PriceRobux)
			end)
		end

	else
		for idx, pack in Config.CashPacks do
			local col = (idx - 1) % 2
			local row = math.floor((idx - 1) / 2)
			local cCard = Instance.new("Frame")
			cCard.Position = UDim2.fromOffset(col * 354, row * 196)
			cCard.Size = UDim2.fromOffset(340, 184)
			cCard.BackgroundColor3 = UIStyle.Colors.SageCard
			cCard.ZIndex = 24
			cCard.Parent = content
			UIStyle.addCorner(cCard, 14)
			UIStyle.addStroke(cCard, UIStyle.Colors.StrokeDark, 2.2)
			UIStyle.addGradient(cCard, Color3.fromRGB(118, 172, 124), Color3.fromRGB(78, 124, 86), 90)

			UIStyle.makeCashIcon(cCard, 56, UDim2.new(0.5, 0, 0, 44), Vector2.new(0.5, 0.5)).ZIndex = 25

			if pack.BonusTag then
				local bBadge = Instance.new("TextLabel")
				bBadge.AnchorPoint = Vector2.new(1, 0)
				bBadge.Position = UDim2.new(1, -10, 0, 10)
				bBadge.Size = UDim2.fromOffset(82, 28)
				bBadge.Rotation = 6
				bBadge.BackgroundColor3 = UIStyle.Colors.RedClose
				bBadge.Font = Enum.Font.GothamBlack
				bBadge.TextSize = 11
				bBadge.TextColor3 = Color3.new(1, 1, 1)
				bBadge.Text = pack.BonusTag
				bBadge.ZIndex = 26
				bBadge.Parent = cCard
				UIStyle.addCorner(bBadge, 14)
				UIStyle.addStroke(bBadge, UIStyle.Colors.StrokeDark, 1.6)
			end

			local amtLbl = Instance.new("TextLabel")
			amtLbl.Position = UDim2.fromOffset(0, 76)
			amtLbl.Size = UDim2.new(1, 0, 0, 34)
			amtLbl.BackgroundTransparency = 1
			amtLbl.Font = Enum.Font.GothamBlack
			amtLbl.TextSize = 28
			amtLbl.TextColor3 = UIStyle.Colors.TextGold
			amtLbl.Text = pack.Name
			amtLbl.ZIndex = 25
			amtLbl.Parent = cCard
			UIStyle.addTextStroke(amtLbl, 2.0)

			local buyBtn = Instance.new("TextButton")
			buyBtn.Position = UDim2.fromOffset(16, 120)
			buyBtn.Size = UDim2.new(1, -32, 0, 50)
			buyBtn.BackgroundColor3 = UIStyle.Colors.PurpleTop
			buyBtn.Font = Enum.Font.GothamBlack
			buyBtn.TextSize = 19
			buyBtn.TextColor3 = Color3.new(1, 1, 1)
			buyBtn.Text = string.format("R$ %d", pack.PriceRobux)
			buyBtn.ZIndex = 25
			buyBtn.Parent = cCard
			UIStyle.addCorner(buyBtn, 12)
			UIStyle.addStroke(buyBtn, UIStyle.Colors.StrokeDark, 2.0)
			UIStyle.addGradient(buyBtn, UIStyle.Colors.PurpleTop, UIStyle.Colors.PurpleBottom, 90)
			UIStyle.addTextStroke(buyBtn, 1.6)

			if defaultModalFocus == nil then
				defaultModalFocus = buyBtn
			end

			buyBtn.Activated:Connect(function()
				MarketplaceService:PromptProductPurchase(player, pack.ProductId)
			end)
		end
	end

	activeModalRefreshInPlace = function()
		if headerCashTextRef then
			headerCashTextRef.Text = "$" .. UIStyle.formatComma(profile.Coins or 0)
		end
		for _, fn in shopUpdaters do
			fn()
		end
	end
	activeModalRefreshInPlace()
	refreshGamepadGlyphs()
end

local function getNextClaimableRewardIndex(): number?
	for _, card in Config.RewardCards do
		local key = "Card_" .. tostring(card.Index)
		local claimed = profile.ClaimedRewards and profile.ClaimedRewards[key] == true
		if not claimed and (profile.HighestStage or 0) >= card.RequiredStage then
			return card.Index
		end
	end
	return nil
end

local function renderRewardsModal()
	clearModalHost()
	local panel, _ = makeOuterPanel(920, 470, "PRIZES", true, true, true)
	local rewardUpdaters: { () -> () } = {}

	for _, cardDef in Config.RewardCards do
		local key = "Card_" .. tostring(cardDef.Index)
		local tile = Instance.new("TextButton")
		tile.AutoButtonColor = true
		tile.Text = ""
		tile.ZIndex = 24

		if cardDef.IsGrandPrize then
			tile.Position = UDim2.fromOffset(664, 72)
			tile.Size = UDim2.fromOffset(232, 304)
			tile.BackgroundColor3 = Color3.fromRGB(168, 134, 52)
		else
			local col = (cardDef.Index - 1) % 3
			local row = math.floor((cardDef.Index - 1) / 3)
			tile.Position = UDim2.fromOffset(22 + col * 210, 72 + row * 156)
			tile.Size = UDim2.fromOffset(198, 148)
			tile.BackgroundColor3 = UIStyle.Colors.PanelInner
		end
		tile.Parent = panel
		UIStyle.addCorner(tile, 14)
		local tileStroke = UIStyle.addStroke(tile, UIStyle.Colors.StrokeDark, 2.0)

		local tTop = Instance.new("TextLabel")
		tTop.Position = UDim2.fromOffset(0, 8)
		tTop.Size = UDim2.new(1, 0, 0, 20)
		tTop.BackgroundTransparency = 1
		tTop.Font = Enum.Font.GothamBlack
		tTop.TextSize = 15
		tTop.TextColor3 = Color3.new(1, 1, 1)
		tTop.Text = cardDef.Title
		tTop.ZIndex = 25
		tTop.Parent = tile
		UIStyle.addTextStroke(tTop, 1.5)

		local artZone = Instance.new("Frame")
		artZone.Position = UDim2.fromOffset(10, 32)
		artZone.Size = UDim2.new(1, -20, 1, -68)
		artZone.BackgroundColor3 = if cardDef.IsGrandPrize then Color3.fromRGB(116, 152, 92) else Color3.fromRGB(92, 138, 118)
		artZone.ZIndex = 24
		artZone.Parent = tile
		UIStyle.addCorner(artZone, 10)

		if cardDef.CrateReward > 0 then
			UIStyle.makeCrateGraphic(artZone, 56, UDim2.fromScale(0.5, 0.5)).ZIndex = 25
		else
			UIStyle.makeCashIcon(artZone, 48, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5)).ZIndex = 25
		end

		local subLbl = Instance.new("TextLabel")
		subLbl.AnchorPoint = Vector2.new(0.5, 1)
		subLbl.Position = UDim2.new(0.5, 0, 1, -8)
		subLbl.Size = UDim2.new(1, -12, 0, 22)
		subLbl.BackgroundTransparency = 1
		subLbl.Font = Enum.Font.GothamBlack
		subLbl.TextColor3 = UIStyle.Colors.TextWhite
		subLbl.Text = cardDef.Subtitle
		subLbl.ZIndex = 25
		subLbl.Parent = tile
		constrainTextSize(subLbl, 15, 10)
		UIStyle.addTextStroke(subLbl, 1.5)

		tile.Activated:Connect(function()
			local claimedNow = profile.ClaimedRewards and profile.ClaimedRewards[key] == true
			local unlockedNow = (profile.HighestStage or 0) >= cardDef.RequiredStage
			if not claimedNow and unlockedNow then
				invokeShop("ClaimReward", tostring(cardDef.Index))
			end
		end)

		table.insert(rewardUpdaters, function()
			local claimedNow = profile.ClaimedRewards and profile.ClaimedRewards[key] == true
			local unlockedNow = (profile.HighestStage or 0) >= cardDef.RequiredStage
			local readyNow = (not claimedNow and unlockedNow)
			tileStroke.Color = if readyNow then UIStyle.Colors.GoldTop else UIStyle.Colors.StrokeDark
			tileStroke.Thickness = if readyNow then 3.2 else 2.0
			subLbl.TextColor3 = if claimedNow then UIStyle.Colors.TextCash else UIStyle.Colors.TextWhite
			subLbl.Text = if claimedNow
				then "CLAIMED"
				elseif unlockedNow then cardDef.Subtitle
				else ("CLEAR WAVE " .. tostring(cardDef.RequiredStage))
		end)
	end

	local claimBtn = Instance.new("TextButton")
	claimBtn.AnchorPoint = Vector2.new(0.5, 1)
	claimBtn.Position = UDim2.new(0.5, 0, 1, -16)
	claimBtn.Size = UDim2.fromOffset(360, 56)
	claimBtn.BackgroundColor3 = UIStyle.Colors.CardDark
	claimBtn.Font = Enum.Font.GothamBlack
	claimBtn.TextColor3 = UIStyle.Colors.TextMuted
	claimBtn.Text = "PLAY WAVES TO UNLOCK"
	claimBtn.ZIndex = 25
	claimBtn.Parent = panel
	constrainTextSize(claimBtn, 22, 13)
	UIStyle.addCorner(claimBtn, 14)
	UIStyle.addStroke(claimBtn, UIStyle.Colors.StrokeDark, 2.5)
	local claimGrad = UIStyle.addGradient(claimBtn, UIStyle.Colors.GoldTop, UIStyle.Colors.GoldBottom, 90)
	UIStyle.addTextStroke(claimBtn, 2.0)
	defaultModalFocus = claimBtn

	claimBtn.Activated:Connect(function()
		local idx = getNextClaimableRewardIndex()
		if idx then
			invokeShop("ClaimReward", tostring(idx))
		end
	end)

	activeModalRefreshInPlace = function()
		if headerCashTextRef then
			headerCashTextRef.Text = "$" .. UIStyle.formatComma(profile.Coins or 0)
		end
		for _, fn in rewardUpdaters do
			fn()
		end
		local nextClaimIdx = getNextClaimableRewardIndex()
		claimGrad.Enabled = (nextClaimIdx ~= nil)
		claimBtn.BackgroundColor3 = if nextClaimIdx then UIStyle.Colors.GoldTop else UIStyle.Colors.CardDark
		claimBtn.TextColor3 = if nextClaimIdx then Color3.new(1, 1, 1) else UIStyle.Colors.TextMuted
		claimBtn.Text = if nextClaimIdx then "CLAIM REWARD" else "PLAY WAVES TO UNLOCK"
	end
	activeModalRefreshInPlace()
end

local function renderOptionsModal()
	clearModalHost()
	local panel, _ = makeOuterPanel(920, 566, "OPTIONS", true, true, true)
	local optionUpdaters: { () -> () } = {}

	local function makeOptionCard(xOff: number, title: string, desc: string, onAct: () -> ()): (TextButton, TextLabel, TextLabel)
		local card = Instance.new("Frame")
		card.Position = UDim2.fromOffset(xOff, 74)
		card.Size = UDim2.fromOffset(282, 174)
		card.BackgroundColor3 = UIStyle.Colors.PanelInner
		card.ZIndex = 24
		card.Parent = panel
		UIStyle.addCorner(card, 14)
		UIStyle.addStroke(card, UIStyle.Colors.StrokeDark, 2.2)

		local tLbl = Instance.new("TextLabel")
		tLbl.Position = UDim2.fromOffset(14, 12)
		tLbl.Size = UDim2.new(1, -28, 0, 24)
		tLbl.BackgroundTransparency = 1
		tLbl.Font = Enum.Font.GothamBlack
		tLbl.TextXAlignment = Enum.TextXAlignment.Left
		tLbl.TextColor3 = UIStyle.Colors.TextGold
		tLbl.Text = title
		tLbl.ZIndex = 25
		tLbl.Parent = card
		constrainTextSize(tLbl, 18, 12)
		UIStyle.addTextStroke(tLbl, 1.6)

		local dLbl = Instance.new("TextLabel")
		dLbl.Position = UDim2.fromOffset(14, 42)
		dLbl.Size = UDim2.new(1, -28, 0, 52)
		dLbl.BackgroundTransparency = 1
		dLbl.Font = Enum.Font.GothamBold
		dLbl.TextWrapped = true
		dLbl.TextXAlignment = Enum.TextXAlignment.Left
		dLbl.TextColor3 = UIStyle.Colors.TextWhite
		dLbl.Text = desc
		dLbl.ZIndex = 25
		dLbl.Parent = card
		constrainTextSize(dLbl, 13, 9)

		local btn = Instance.new("TextButton")
		btn.Position = UDim2.fromOffset(14, 106)
		btn.Size = UDim2.new(1, -28, 0, 54)
		btn.BackgroundColor3 = UIStyle.Colors.BlueTop
		btn.Font = Enum.Font.GothamBlack
		btn.TextColor3 = Color3.new(1, 1, 1)
		btn.Text = ""
		btn.ZIndex = 25
		btn.Parent = card
		constrainTextSize(btn, 17, 11)
		UIStyle.addCorner(btn, 12)
		UIStyle.addStroke(btn, UIStyle.Colors.StrokeDark, 2.0)
		UIStyle.addTextStroke(btn, 1.6)
		btn.Activated:Connect(onAct)
		return btn, tLbl, dLbl
	end

	local camBtn, _, _ = makeOptionCard(
		20,
		"COMBAT CAMERA",
		"Switch between 1st-Person aiming and 3rd-Person avatar view anytime.",
		function()
			toggleCameraView()
			if activeModalRefreshInPlace then
				activeModalRefreshInPlace()
			end
		end
	)
	defaultModalFocus = camBtn

	local runBtn, _, _ = makeOptionCard(
		318,
		"RUN / SPRINT MODE",
		"Hold [Shift] on PC, or toggle fast run with [CapsLock], Tablet (RUN), or PS5 (L3).",
		function()
			triggerToggleSprint()
			task.delay(0.05, function()
				if activeModal == "Options" and activeModalRefreshInPlace then
					activeModalRefreshInPlace()
				end
			end)
		end
	)

	local thirdBtn, thirdTitle, thirdDesc = makeOptionCard(
		616,
		"STARTER FREE GIFT",
		"",
		function()
			local inHangarNow = (tostring(player:GetAttribute("Location") or "Hangar") == "Hangar")
			if inHangarNow then
				setModal("FreeGift")
			else
				setModal(nil)
				triggerManualReload()
			end
		end
	)

	local diffCard = Instance.new("Frame")
	diffCard.Position = UDim2.fromOffset(20, 258)
	diffCard.Size = UDim2.fromOffset(880, 86)
	diffCard.BackgroundColor3 = UIStyle.Colors.PanelInner
	diffCard.ZIndex = 24
	diffCard.Parent = panel
	UIStyle.addCorner(diffCard, 14)
	UIStyle.addStroke(diffCard, UIStyle.Colors.StrokeDark, 2.2)

	local diffHeader = Instance.new("TextLabel")
	diffHeader.Position = UDim2.fromOffset(16, 8)
	diffHeader.Size = UDim2.new(1, -32, 0, 20)
	diffHeader.BackgroundTransparency = 1
	diffHeader.Font = Enum.Font.GothamBlack
	diffHeader.TextXAlignment = Enum.TextXAlignment.Left
	diffHeader.TextColor3 = UIStyle.Colors.TextGold
	diffHeader.Text = ""
	diffHeader.ZIndex = 25
	diffHeader.Parent = diffCard
	constrainTextSize(diffHeader, 14, 10)
	UIStyle.addTextStroke(diffHeader, 1.4)

	local optDiffBtns: { [string]: { Btn: TextButton, Stroke: UIStroke } } = {}
	for idx, diffId in Config.DifficultyOrder do
		local dDef = Config.getDifficulty(diffId)
		local optDiffBtn = Instance.new("TextButton")
		optDiffBtn.Name = "OptionsDiff_" .. diffId
		optDiffBtn.Position = UDim2.fromOffset(16 + (idx - 1) * 286, 33)
		optDiffBtn.Size = UDim2.fromOffset(276, 44)
		optDiffBtn.BackgroundColor3 = UIStyle.Colors.CardDark
		optDiffBtn.Font = Enum.Font.GothamBlack
		optDiffBtn.TextColor3 = Color3.new(1, 1, 1)
		optDiffBtn.Text = if diffId == "Easy"
			then string.format("EASY (DEFAULT • %s)", dDef.RewardTag)
			else string.format("%s (%s)", dDef.Name, dDef.RewardTag)
		optDiffBtn.ZIndex = 26
		optDiffBtn.Parent = diffCard
		constrainTextSize(optDiffBtn, 14, 10)
		UIStyle.addCorner(optDiffBtn, 11)
		local oStroke = UIStyle.addStroke(optDiffBtn, UIStyle.Colors.StrokeDark, 1.8)
		UIStyle.addTextStroke(optDiffBtn, 1.5)

		optDiffBtn.Activated:Connect(function()
			selectDifficultyChoice(diffId, false)
		end)
		optDiffBtns[diffId] = { Btn = optDiffBtn, Stroke = oStroke }
	end

	local stageCard = Instance.new("Frame")
	stageCard.Position = UDim2.fromOffset(20, 352)
	stageCard.Size = UDim2.fromOffset(880, 124)
	stageCard.BackgroundColor3 = UIStyle.Colors.PanelInner
	stageCard.ZIndex = 24
	stageCard.Parent = panel
	UIStyle.addCorner(stageCard, 14)
	UIStyle.addStroke(stageCard, UIStyle.Colors.StrokeDark, 2.2)

	local stHeader = Instance.new("TextLabel")
	stHeader.Position = UDim2.fromOffset(16, 10)
	stHeader.Size = UDim2.new(1, -32, 0, 24)
	stHeader.BackgroundTransparency = 1
	stHeader.Font = Enum.Font.GothamBlack
	stHeader.TextXAlignment = Enum.TextXAlignment.Left
	stHeader.TextColor3 = UIStyle.Colors.CyanShield
	stHeader.Text = "SELECT STARTING CHECKPOINT / WAVE  (KEEP 100% CASH & GEAR)"
	stHeader.ZIndex = 25
	stHeader.Parent = stageCard
	constrainTextSize(stHeader, 16, 11)
	UIStyle.addTextStroke(stHeader, 1.5)

	local chipRow = Instance.new("Frame")
	chipRow.Position = UDim2.fromOffset(16, 46)
	chipRow.Size = UDim2.new(1, -32, 0, 58)
	chipRow.BackgroundTransparency = 1
	chipRow.ZIndex = 25
	chipRow.Parent = stageCard

	local chipLayout = Instance.new("UIListLayout")
	chipLayout.FillDirection = Enum.FillDirection.Horizontal
	chipLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	chipLayout.Padding = UDim.new(0, 10)
	chipLayout.Parent = chipRow

	local highest = tonumber(profile.HighestStage) or 0
	local checkpoints = Config.getUnlockedCheckpoints(highest)
	local nextFrontier = math.max(1, highest + 1)
	local allChoices: { number } = {}
	local seenSt: { [number]: boolean } = {}
	for _, cp in checkpoints do
		if not seenSt[cp] then
			seenSt[cp] = true
			table.insert(allChoices, cp)
		end
	end
	if not seenSt[nextFrontier] then
		seenSt[nextFrontier] = true
		table.insert(allChoices, nextFrontier)
	end
	table.sort(allChoices)
	local choices: { number } = {}
	if #allChoices <= 6 then
		choices = allChoices
	else
		table.insert(choices, allChoices[1])
		for i = #allChoices - 4, #allChoices do
			if allChoices[i] ~= allChoices[1] then
				table.insert(choices, allChoices[i])
			end
		end
	end

	for _, stNum in choices do
		local sBtn = Instance.new("TextButton")
		sBtn.Size = UDim2.fromOffset(132, 52)
		sBtn.BackgroundColor3 = UIStyle.Colors.CardDark
		sBtn.Font = Enum.Font.GothamBlack
		sBtn.TextColor3 = UIStyle.Colors.TextWhite
		sBtn.Text = if (stNum - 1) % 5 == 0 then string.format("CP WAVE %d", stNum) else string.format("WAVE %d", stNum)
		sBtn.ZIndex = 26
		sBtn.Parent = chipRow
		constrainTextSize(sBtn, 15, 10)
		UIStyle.addCorner(sBtn, 12)
		UIStyle.addStroke(sBtn, UIStyle.Colors.StrokeDark, 2.0)

		sBtn.Activated:Connect(function()
			local inHangarNow = (tostring(player:GetAttribute("Location") or "Hangar") == "Hangar")
			if not inHangarNow then
				showToast("Return to Command Lobby to switch starting wave!", "Gold")
				return
			end
			if latestPodState and latestPodState.InPod == true then
				if latestPodState.IsHost == false then
					showToast("Only the Squad Leader picks the starting wave!", "Gold")
					return
				end
				latestPodState.SelectedStage = stNum
				Remotes.StageAction:FireServer("SelectPodStage", stNum)
				showToast(string.format("Squad Bay set to Wave %d!", stNum), "Green")
				if activeModalRefreshInPlace then
					activeModalRefreshInPlace()
				end
				return
			end
			setModal(nil)
			Remotes.StageAction:FireServer("Deploy", stNum, getPreferredDifficulty())
		end)

		table.insert(optionUpdaters, function()
			local curSel = if latestPodState and latestPodState.InPod == true
				then math.max(1, tonumber(latestPodState.SelectedStage) or 1)
				else math.max(1, tonumber(profile.CurrentStage) or 1)
			local isCur = (stNum == curSel)
			sBtn.BackgroundColor3 = if isCur then UIStyle.Colors.GoldTop else UIStyle.Colors.CardDark
			sBtn.TextColor3 = if isCur then Color3.fromRGB(28, 22, 10) else UIStyle.Colors.TextWhite
		end)
	end

	local primaryBottomBtn = Instance.new("TextButton")
	primaryBottomBtn.AnchorPoint = Vector2.new(0.5, 1)
	primaryBottomBtn.Position = UDim2.new(0.5, 0, 1, -16)
	primaryBottomBtn.Size = UDim2.fromOffset(440, 58)
	primaryBottomBtn.BackgroundColor3 = UIStyle.Colors.GoldTop
	primaryBottomBtn.Font = Enum.Font.GothamBlack
	primaryBottomBtn.TextColor3 = Color3.new(1, 1, 1)
	primaryBottomBtn.Text = ""
	primaryBottomBtn.ZIndex = 25
	primaryBottomBtn.Parent = panel
	constrainTextSize(primaryBottomBtn, 20, 12)
	UIStyle.addCorner(primaryBottomBtn, 14)
	UIStyle.addStroke(primaryBottomBtn, UIStyle.Colors.StrokeDark, 2.5)
	local primaryGrad = UIStyle.addGradient(primaryBottomBtn, UIStyle.Colors.GoldTop, UIStyle.Colors.GoldBottom, 90)
	UIStyle.addTextStroke(primaryBottomBtn, 1.8)

	primaryBottomBtn.Activated:Connect(function()
		local inHangarNow = (tostring(player:GetAttribute("Location") or "Hangar") == "Hangar")
		local curSel = math.max(1, tonumber(profile.CurrentStage) or 1)
		setModal(nil)
		if inHangarNow then
			if latestPodState and latestPodState.InPod == true then
				if latestPodState.IsHost == false then
					showToast("Waiting for Squad Leader to start the bay!", "Gold")
				elseif latestPodState.CountdownStarted == true then
					Remotes.StageAction:FireServer("DeployPodNow")
				else
					Remotes.StageAction:FireServer("StartPodCountdown")
				end
			else
				Remotes.StageAction:FireServer("Deploy", curSel, getPreferredDifficulty())
			end
		else
			Remotes.StageAction:FireServer("ReturnHangar")
		end
	end)

	activeModalRefreshInPlace = function()
		if headerCashTextRef then
			headerCashTextRef.Text = "$" .. UIStyle.formatComma(profile.Coins or 0)
		end
		local inHangar = (tostring(player:GetAttribute("Location") or "Hangar") == "Hangar")
		local camView = tostring(player:GetAttribute("CameraView") or "FirstPerson")
		local isSprinting = (player:GetAttribute("ClientSprinting") == true)
		local giftClaimed = (profile.FreeGiftClaimed == true)

		camBtn.Text = if camView == "FirstPerson" then "ACTIVE: 1ST PERSON" else "ACTIVE: 3RD PERSON"
		runBtn.Text = if isSprinting then "RUNNING: ON (FAST)" else "RUNNING: OFF (WALK)"
		runBtn.BackgroundColor3 = if isSprinting then UIStyle.Colors.GreenTop else UIStyle.Colors.CardSlate

		thirdTitle.Text = if inHangar then "STARTER FREE GIFT" else "MANUAL RELOAD"
		thirdDesc.Text = if inHangar
			then "Claim 1 free Supply Box + $600 bonus cash to upgrade your gear!"
			else "Reload anytime with [R] on PC, [Square] on PS5, or tap RELOAD!"
		thirdBtn.Text = if inHangar
			then (if giftClaimed then "GIFT CLAIMED" else "OPEN FREE GIFT")
			else "RELOAD BLASTER NOW"
		thirdBtn.BackgroundColor3 = if inHangar
			then (if giftClaimed then UIStyle.Colors.CardSlate else UIStyle.Colors.GoldTop)
			else UIStyle.Colors.PurpleTop

		local curPrefDiff = getPreferredDifficulty()
		local activeCityDiff = getActiveCityDifficulty()
		diffHeader.Text = if inHangar
			then "SELECT DEPLOYMENT DIFFICULTY  (EASY IS DEFAULT  •  HIGHER = MORE CASH & XP!)"
			else string.format("ACTIVE RUN: %s  (NEXT LOBBY DEPLOYMENT: %s)", string.upper(activeCityDiff), string.upper(curPrefDiff))

		for _, diffId in Config.DifficultyOrder do
			local dDef = Config.getDifficulty(diffId)
			local entry = optDiffBtns[diffId]
			if entry then
				local isSel = (diffId == curPrefDiff)
				entry.Btn.BackgroundColor3 = if isSel then dDef.Color else UIStyle.Colors.CardDark
				entry.Stroke.Color = if isSel then Color3.new(1, 1, 1) else UIStyle.Colors.StrokeDark
				entry.Stroke.Thickness = if isSel then 2.4 else 1.8
			end
		end

		for _, fn in optionUpdaters do
			fn()
		end

		local curSel = math.max(1, tonumber(profile.CurrentStage) or 1)
		local inPodNow = inHangar and (latestPodState ~= nil and latestPodState.InPod == true)
		primaryGrad.Enabled = inHangar
		primaryBottomBtn.BackgroundColor3 = if inHangar then UIStyle.Colors.GoldTop else UIStyle.Colors.PanelHeader
		primaryBottomBtn.TextColor3 = if inHangar then Color3.new(1, 1, 1) else UIStyle.Colors.TextGold
		primaryBottomBtn.Text = if inPodNow
			then "START SQUAD BAY MATCH"
			elseif inHangar then string.format("DEPLOY WAVE %d (%s)", curSel, string.upper(curPrefDiff))
			else "RETURN TO 3D COMMAND LOBBY"
	end
	activeModalRefreshInPlace()
end

local function renderFreeGiftModal()
	clearModalHost()
	local panel, _ = makeOuterPanel(560, 360, "FREE GIFT!", false, true, false)

	local banner = Instance.new("Frame")
	banner.Position = UDim2.fromOffset(26, 76)
	banner.Size = UDim2.new(1, -52, 0, 66)
	banner.BackgroundColor3 = UIStyle.Colors.BlueTop
	banner.ZIndex = 24
	banner.Parent = panel
	UIStyle.addCorner(banner, 14)
	UIStyle.addStroke(banner, UIStyle.Colors.StrokeDark, 2.2)
	UIStyle.addGradient(banner, UIStyle.Colors.BlueTop, UIStyle.Colors.BlueBottom, 90)

	UIStyle.makeCrateGraphic(banner, 48, UDim2.fromOffset(42, 33)).ZIndex = 25

	local bText = Instance.new("TextLabel")
	bText.Position = UDim2.fromOffset(82, 0)
	bText.Size = UDim2.new(1, -94, 1, 0)
	bText.BackgroundTransparency = 1
	bText.Font = Enum.Font.GothamBlack
	bText.TextXAlignment = Enum.TextXAlignment.Left
	bText.TextColor3 = UIStyle.Colors.TextGold
	bText.Text = "1 SUPPLY BOX + $600 CASH!"
	bText.ZIndex = 25
	bText.Parent = banner
	constrainTextSize(bText, 21, 13)
	UIStyle.addTextStroke(bText, 1.8)

	local steps = { "1. GUARD 8 CRYSTALS!", "2. LAND 3X HEADSHOTS!", "3. MAX WEAPONS & BASE!" }
	for i, sText in steps do
		local box = Instance.new("Frame")
		box.Position = UDim2.fromOffset(26 + (i - 1) * 172, 156)
		box.Size = UDim2.fromOffset(164, 108)
		box.BackgroundColor3 = UIStyle.Colors.PanelInner
		box.ZIndex = 24
		box.Parent = panel
		UIStyle.addCorner(box, 12)
		UIStyle.addStroke(box, UIStyle.Colors.StrokeDark, 2.0)

		local lbl = Instance.new("TextLabel")
		lbl.Position = UDim2.fromOffset(10, 12)
		lbl.Size = UDim2.new(1, -20, 1, -24)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.GothamBlack
		lbl.TextWrapped = true
		lbl.TextColor3 = Color3.new(1, 1, 1)
		lbl.Text = sText
		lbl.ZIndex = 25
		lbl.Parent = box
		constrainTextSize(lbl, 15, 10)
		UIStyle.addTextStroke(lbl, 1.5)
	end

	local claimBtn = Instance.new("TextButton")
	claimBtn.AnchorPoint = Vector2.new(0.5, 1)
	claimBtn.Position = UDim2.new(0.5, 0, 1, -18)
	claimBtn.Size = UDim2.fromOffset(260, 56)
	claimBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
	claimBtn.Font = Enum.Font.GothamBlack
	claimBtn.TextSize = 24
	claimBtn.TextColor3 = Color3.new(1, 1, 1)
	claimBtn.Text = "CLAIM!"
	claimBtn.ZIndex = 25
	claimBtn.Parent = panel
	UIStyle.addCorner(claimBtn, 14)
	UIStyle.addStroke(claimBtn, UIStyle.Colors.StrokeDark, 2.5)
	local claimGrad = UIStyle.addGradient(claimBtn, UIStyle.Colors.GreenTop, UIStyle.Colors.GreenBottom, 90)
	UIStyle.addTextStroke(claimBtn, 1.9)
	defaultModalFocus = claimBtn

	claimBtn.Activated:Connect(function()
		if not (profile.FreeGiftClaimed == true) then
			invokeShop("ClaimFreeGift", "Starter")
		end
	end)

	activeModalRefreshInPlace = function()
		local claimed = (profile.FreeGiftClaimed == true)
		claimGrad.Enabled = not claimed
		claimBtn.BackgroundColor3 = if claimed then UIStyle.Colors.CardDark else UIStyle.Colors.GreenTop
		claimBtn.TextColor3 = if claimed then UIStyle.Colors.TextMuted else Color3.new(1, 1, 1)
		claimBtn.Text = if claimed then "CLAIMED!" else "CLAIM!"
	end
	activeModalRefreshInPlace()
end

local lastUnboxed: { any } = {}
local unboxCurrentIdx = 1
local lastStageResult: any = nil

local function renderUnboxModal()
	clearModalHost()
	local total = #lastUnboxed
	local currentItem = lastUnboxed[unboxCurrentIdx]
	if not currentItem then
		setModal(nil)
		return
	end
	local headerTitle = if total > 1
		then string.format("BOX %d / %d OPENED!", unboxCurrentIdx, total)
		else "BOX OPENED!"
	local panel, _ = makeOuterPanel(480, 370, headerTitle, false, true, false)

	local vpCard = Instance.new("Frame")
	vpCard.AnchorPoint = Vector2.new(0.5, 0)
	vpCard.Position = UDim2.new(0.5, 0, 0, 72)
	vpCard.Size = UDim2.fromOffset(240, 165)
	vpCard.BackgroundColor3 = Config.RarityColors[currentItem.Rarity] or UIStyle.Colors.PanelInner
	vpCard.ZIndex = 24
	vpCard.Parent = panel
	UIStyle.addCorner(vpCard, 14)
	UIStyle.addStroke(vpCard, UIStyle.Colors.StrokeDark, 2.2)

	local vp = Instance.new("ViewportFrame")
	vp.Size = UDim2.fromScale(1, 1)
	vp.BackgroundTransparency = 1
	vp.ZIndex = 25
	vp.Parent = vpCard
	UIStyle.populateViewport(vp, tostring(currentItem.Kind or "Weapon"), tostring(currentItem.ItemId))

	local nameLbl = Instance.new("TextLabel")
	nameLbl.Position = UDim2.fromOffset(20, 248)
	nameLbl.Size = UDim2.new(1, -40, 0, 32)
	nameLbl.BackgroundTransparency = 1
	nameLbl.Font = Enum.Font.GothamBlack
	nameLbl.TextColor3 = UIStyle.Colors.TextGold
	nameLbl.Text = if currentItem.IsDuplicate
		then string.format("%s (DUPLICATE +$%d!)", currentItem.Name, currentItem.DuplicateCash)
		else string.format("NEW %s: %s!", currentItem.Rarity, currentItem.Name)
	nameLbl.ZIndex = 25
	nameLbl.Parent = panel
	constrainTextSize(nameLbl, 21, 12)
	UIStyle.addTextStroke(nameLbl, 1.8)

	local okBtn = Instance.new("TextButton")
	okBtn.AnchorPoint = Vector2.new(0.5, 1)
	okBtn.Position = UDim2.new(0.5, 0, 1, -18)
	okBtn.Size = UDim2.fromOffset(230, 54)
	okBtn.BackgroundColor3 = UIStyle.Colors.GoldTop
	okBtn.Font = Enum.Font.GothamBlack
	okBtn.TextColor3 = Color3.new(1, 1, 1)
	okBtn.Text = if unboxCurrentIdx < total
		then string.format("NEXT (%d/%d) >>", unboxCurrentIdx + 1, total)
		else "AWESOME!"
	okBtn.ZIndex = 25
	okBtn.Parent = panel
	constrainTextSize(okBtn, 21, 13)
	UIStyle.addCorner(okBtn, 14)
	UIStyle.addStroke(okBtn, UIStyle.Colors.StrokeDark, 2.4)
	UIStyle.addGradient(okBtn, UIStyle.Colors.GoldTop, UIStyle.Colors.GoldBottom, 90)
	UIStyle.addTextStroke(okBtn, 1.8)
	defaultModalFocus = okBtn

	okBtn.Activated:Connect(function()
		if unboxCurrentIdx < #lastUnboxed then
			unboxCurrentIdx += 1
			renderUnboxModal()
			focusModalForGamepad()
		else
			setModal(nil)
		end
	end)
end

local function renderStageResultModal()
	clearModalHost()
	if not lastStageResult then
		setModal(nil)
		return
	end
	local victory = (lastStageResult.Victory == true)
	local stageNum = tonumber(lastStageResult.Stage) or 1
	local nextWaveNum = tonumber(lastStageResult.NextWave) or (stageNum + 1)
	local header = if victory then string.format("WAVE %d CLEARED!", stageNum) else string.format("WAVE %d ENDED", stageNum)
	local panel, _ = makeOuterPanel(580, 344, header, false, true, false)

	local infoBox = Instance.new("Frame")
	infoBox.Position = UDim2.fromOffset(24, 72)
	infoBox.Size = UDim2.new(1, -48, 0, 146)
	infoBox.BackgroundColor3 = UIStyle.Colors.PanelInner
	infoBox.ZIndex = 24
	infoBox.Parent = panel
	UIStyle.addCorner(infoBox, 14)
	UIStyle.addStroke(infoBox, UIStyle.Colors.StrokeDark, 2.0)

	local resDiffDef = Config.getDifficulty(lastStageResult.Difficulty or getActiveCityDifficulty())
	local mainMsg = Instance.new("TextLabel")
	mainMsg.Position = UDim2.fromOffset(16, 14)
	mainMsg.Size = UDim2.new(1, -32, 0, 40)
	mainMsg.BackgroundTransparency = 1
	mainMsg.Font = Enum.Font.GothamBlack
	mainMsg.TextColor3 = UIStyle.Colors.TextCash
	mainMsg.Text = string.format(
		"+$%s CASH   +%d XP  (%s)",
		UIStyle.formatComma(lastStageResult.BonusCash or 0),
		lastStageResult.BonusXP or 0,
		resDiffDef.Name
	)
	mainMsg.ZIndex = 25
	mainMsg.Parent = infoBox
	constrainTextSize(mainMsg, 27, 14)
	UIStyle.addTextStroke(mainMsg, 2.0)

	local cpUnlocked = tonumber(lastStageResult.NewCheckpoint)
	local subMsg = Instance.new("TextLabel")
	subMsg.Position = UDim2.fromOffset(16, 62)
	subMsg.Size = UDim2.new(1, -32, 0, 68)
	subMsg.BackgroundTransparency = 1
	subMsg.Font = Enum.Font.GothamBold
	subMsg.TextWrapped = true
	subMsg.TextColor3 = if cpUnlocked then UIStyle.Colors.TextGold else UIStyle.Colors.TextWhite
	subMsg.Text = if cpUnlocked
		then string.format("OVERLORD DEFEATED! PERMANENT CHECKPOINT WAVE %d UNLOCKED! Upgrade your weapons & base before Wave %d!", cpUnlocked, nextWaveNum)
		else string.format("INTERMISSION PAUSED: Upgrade your Weapon Mastery & Stronghold inside MENU! Wave %d only starts when you press START!", nextWaveNum)
	subMsg.ZIndex = 25
	subMsg.Parent = infoBox
	constrainTextSize(subMsg, 13, 10)

	local prepBtn = Instance.new("TextButton")
	prepBtn.Name = "UpgradeStrongholdBtn"
	prepBtn.Position = UDim2.fromOffset(24, 246)
	prepBtn.Size = UDim2.fromOffset(258, 62)
	prepBtn.BackgroundColor3 = UIStyle.Colors.BlueTop
	prepBtn.Font = Enum.Font.GothamBlack
	prepBtn.TextColor3 = Color3.new(1, 1, 1)
	prepBtn.Text = "OPEN UPGRADE MENU"
	prepBtn.ZIndex = 25
	prepBtn.Parent = panel
	constrainTextSize(prepBtn, 17, 11)
	UIStyle.addCorner(prepBtn, 14)
	UIStyle.addStroke(prepBtn, UIStyle.Colors.StrokeDark, 2.4)
	UIStyle.addGradient(prepBtn, UIStyle.Colors.BlueTop, UIStyle.Colors.BlueBottom, 90)
	UIStyle.addTextStroke(prepBtn, 1.7)
	defaultModalFocus = prepBtn

	prepBtn.Activated:Connect(function()
		setModal("Base")
	end)

	local nextBtn = Instance.new("TextButton")
	nextBtn.Name = "StartWaveBtn"
	nextBtn.AnchorPoint = Vector2.new(1, 0)
	nextBtn.Position = UDim2.new(1, -24, 0, 246)
	nextBtn.Size = UDim2.fromOffset(258, 62)
	nextBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
	nextBtn.Font = Enum.Font.GothamBlack
	nextBtn.TextColor3 = Color3.new(1, 1, 1)
	nextBtn.Text = string.format("START WAVE %d >>", nextWaveNum)
	nextBtn.ZIndex = 25
	nextBtn.Parent = panel
	constrainTextSize(nextBtn, 18, 12)
	UIStyle.addCorner(nextBtn, 14)
	UIStyle.addStroke(nextBtn, UIStyle.Colors.GoldTop, 2.4)
	UIStyle.addGradient(nextBtn, UIStyle.Colors.GreenTop, UIStyle.Colors.GreenBottom, 90)
	UIStyle.addTextStroke(nextBtn, 1.8)

	nextBtn.Activated:Connect(function()
		setModal(nil)
		Remotes.StageAction:FireServer("StartNextWave")
	end)
end

local function renderSecondChanceModal()
	clearModalHost()
	if not latestWipeInfo then
		setModal(nil)
		return
	end
	local panel, titleLbl = makeOuterPanel(560, 354, "SECOND CHANCE?", false, false, false)

	local box = Instance.new("Frame")
	box.Position = UDim2.fromOffset(24, 74)
	box.Size = UDim2.new(1, -48, 0, 128)
	box.BackgroundColor3 = UIStyle.Colors.PanelInner
	box.ZIndex = 24
	box.Parent = panel
	UIStyle.addCorner(box, 14)
	UIStyle.addStroke(box, UIStyle.Colors.RedClose, 2.2)

	local rLbl = Instance.new("TextLabel")
	rLbl.Position = UDim2.fromOffset(14, 14)
	rLbl.Size = UDim2.new(1, -28, 0, 32)
	rLbl.BackgroundTransparency = 1
	rLbl.Font = Enum.Font.GothamBlack
	rLbl.TextColor3 = Color3.fromRGB(255, 118, 118)
	rLbl.Text = ""
	rLbl.ZIndex = 25
	rLbl.Parent = box
	constrainTextSize(rLbl, 23, 13)
	UIStyle.addTextStroke(rLbl, 1.8)

	local sub = Instance.new("TextLabel")
	sub.Position = UDim2.fromOffset(14, 52)
	sub.Size = UDim2.new(1, -28, 0, 62)
	sub.BackgroundTransparency = 1
	sub.Font = Enum.Font.GothamBold
	sub.TextWrapped = true
	sub.TextColor3 = UIStyle.Colors.TextWhite
	sub.Text = ""
	sub.ZIndex = 25
	sub.Parent = box
	constrainTextSize(sub, 14, 10)

	local reviveBtn = Instance.new("TextButton")
	reviveBtn.Position = UDim2.fromOffset(24, 218)
	reviveBtn.Size = UDim2.new(1, -48, 0, 56)
	reviveBtn.BackgroundColor3 = UIStyle.Colors.PurpleTop
	reviveBtn.Font = Enum.Font.GothamBlack
	reviveBtn.TextWrapped = false
	reviveBtn.TextColor3 = Color3.new(1, 1, 1)
	reviveBtn.Text = string.format("REPAIR BASE + $1,500 CASH (R$ %d)", Config.Fortress.SecondChanceRobux)
	reviveBtn.ZIndex = 25
	reviveBtn.Parent = panel
	constrainTextSize(reviveBtn, 18, 9)
	UIStyle.addCorner(reviveBtn, 14)
	UIStyle.addStroke(reviveBtn, UIStyle.Colors.GoldTop, 2.4)
	UIStyle.addGradient(reviveBtn, UIStyle.Colors.PurpleTop, UIStyle.Colors.PurpleBottom, 90)
	UIStyle.addTextStroke(reviveBtn, 1.8)

	reviveBtn.Activated:Connect(function()
		Remotes.StageAction:FireServer("SecondChancePrompting")
		MarketplaceService:PromptProductPurchase(player, Config.Fortress.SecondChanceProductId)
	end)

	local skipBtn = Instance.new("TextButton")
	skipBtn.Position = UDim2.fromOffset(100, 286)
	skipBtn.Size = UDim2.new(1, -200, 0, 48)
	skipBtn.BackgroundColor3 = UIStyle.Colors.CardDark
	skipBtn.Font = Enum.Font.GothamBlack
	skipBtn.TextColor3 = UIStyle.Colors.TextMuted
	skipBtn.Text = "RETURN TO CHECKPOINT"
	skipBtn.ZIndex = 25
	skipBtn.Parent = panel
	constrainTextSize(skipBtn, 14, 10)
	UIStyle.addCorner(skipBtn, 11)
	UIStyle.addStroke(skipBtn, UIStyle.Colors.StrokeDark, 1.8)
	defaultModalFocus = skipBtn

	skipBtn.Activated:Connect(function()
		Remotes.StageAction:FireServer("GiveUpSecondChance")
	end)

	activeModalRefreshInPlace = function()
		if not latestWipeInfo then
			return
		end
		local reason = tostring(latestWipeInfo.Reason or "ALL 8 POWER CRYSTALS STOLEN!")
		local secs = tonumber(latestWipeInfo.Seconds) or 10
		local cp = tonumber(latestWipeInfo.Checkpoint) or 1
		titleLbl.Text = string.format("SECOND CHANCE?  (%ds)", secs)
		rLbl.Text = reason
		sub.Text = string.format(
			"Save your current wave right now (restores Power Crystals, 100%% Walls & +$1,500), OR return to Checkpoint Wave %d keeping 100%% of your Cash, Weapons & Upgrades!",
			cp
		)
		skipBtn.Text = string.format("RETURN TO CHECKPOINT WAVE %d", cp)
	end
	activeModalRefreshInPlace()
end

Remotes.WipePrompt.OnClientEvent:Connect(function(info: any)
	if type(info) ~= "table" or info.Closed == true then
		latestWipeInfo = nil
		if activeModal == "SecondChance" then
			setModal(nil)
		end
		return
	end
	latestWipeInfo = info
	if activeModal == "SecondChance" then
		if activeModalRefreshInPlace then
			activeModalRefreshInPlace()
		end
	else
		setModal("SecondChance")
	end
end)

Remotes.OpenModal.OnClientEvent:Connect(function(modalName: any)
	if type(modalName) == "string" and modalName ~= "" and activeModal ~= "SecondChance" then
		if activeModal ~= modalName then
			setModal(modalName)
		end
	end
end)

setModal = function(name: string?)
	local wasClosed = (activeModal == nil)
	activeModal = name
	if name ~= nil and table.find(MAIN_MENU_ORDER, name) ~= nil then
		lastMainMenuTab = name
	end
	player:SetAttribute("ModalOpen", name ~= nil)
	modalBackdrop.Visible = (name ~= nil)
	modalHost.Visible = (name ~= nil)
	if toastLabel.Visible then
		updateToastPosition()
	end

	if name == nil then
		clearModalHost()
		GuiService.SelectedObject = nil
		pcall(function()
			GamepadService:DisableGamepadCursor()
		end)
		refreshAll()
		return
	end

	if name == "Loadout" then
		renderLoadoutModal()
	elseif name == "Base" then
		renderBaseModal()
	elseif name == "Shop" then
		renderShopModal()
	elseif name == "Rewards" then
		renderRewardsModal()
	elseif name == "Options" then
		renderOptionsModal()
	elseif name == "FreeGift" then
		renderFreeGiftModal()
	elseif name == "Unbox" then
		renderUnboxModal()
	elseif name == "StageResult" then
		renderStageResultModal()
	elseif name == "SecondChance" then
		renderSecondChanceModal()
	end
	refreshAll()
	if wasClosed then
		focusModalForGamepad()
	end
end

-- =========================================================
-- 5. MULTI-DEVICE KEYBOARD & PS5 GAMEPAD SHORTCUTS
-- =========================================================
local function cycleSubTab(delta: number)
	if activeModal == "Loadout" then
		local order: { "Weapons" | "Armors" | "Grenades" } = { "Weapons", "Armors", "Grenades" }
		local curIdx = table.find(order, activeLoadoutTab) or 1
		local nextIdx = ((curIdx - 1 + delta) % #order) + 1
		activeLoadoutTab = order[nextIdx]
		renderLoadoutModal()
	elseif activeModal == "Shop" then
		local order: { "Boxes" | "Premium" | "Cash" } = { "Boxes", "Premium", "Cash" }
		local curIdx = table.find(order, activeShopTab) or 1
		local nextIdx = ((curIdx - 1 + delta) % #order) + 1
		activeShopTab = order[nextIdx]
		renderShopModal()
	end
end

local function cycleMainMenu(delta: number)
	local curIdx = if activeModal then table.find(MAIN_MENU_ORDER, activeModal) else nil
	if not curIdx then
		return
	end
	local nextIdx = ((curIdx - 1 + delta) % #MAIN_MENU_ORDER) + 1
	setModal(MAIN_MENU_ORDER[nextIdx])
end

UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if UserInputService:GetFocusedTextBox() ~= nil then
		return
	end
	local kc = input.KeyCode
	local inHangar = (tostring(player:GetAttribute("Location") or "Hangar") == "Hangar")
	local phase = tostring(coreShared:GetAttribute("Phase") or "")

	local fromPad = (input.UserInputType == Enum.UserInputType.Gamepad1)
		or (kc == Enum.KeyCode.DPadLeft)
		or (kc == Enum.KeyCode.DPadDown)
		or (kc == Enum.KeyCode.DPadRight)
		or (kc == Enum.KeyCode.ButtonR3)
		or (kc == Enum.KeyCode.ButtonL1)
		or (kc == Enum.KeyCode.ButtonR1)
		or (kc == Enum.KeyCode.ButtonL2)
		or (kc == Enum.KeyCode.ButtonR2)

	if activeModal ~= nil then
		if activeModal == "SecondChance" then
			return
		end
		if (activeModal == "StageResult" or activeModal == "Base")
			and (not inHangar)
			and (phase == "StageCleared" or phase == "CheckpointReady")
			and (kc == Enum.KeyCode.F or (activeModal == "StageResult" and kc == Enum.KeyCode.ButtonR1))
		then
			setModal(nil)
			Remotes.StageAction:FireServer("StartNextWave")
			return
		end
		if kc == Enum.KeyCode.ButtonB or kc == Enum.KeyCode.Backspace then
			setModal(nil)
			return
		elseif kc == Enum.KeyCode.ButtonL1 then
			cycleSubTab(-1)
			return
		elseif kc == Enum.KeyCode.ButtonR1 then
			cycleSubTab(1)
			return
		elseif kc == Enum.KeyCode.ButtonL2 then
			cycleMainMenu(-1)
			return
		elseif kc == Enum.KeyCode.ButtonR2 then
			cycleMainMenu(1)
			return
		elseif kc == Enum.KeyCode.M or kc == Enum.KeyCode.ButtonR3 then
			setModal(nil)
			return
		elseif kc == Enum.KeyCode.B and activeModal == "Base" then
			setModal(nil)
			return
		elseif kc == Enum.KeyCode.One then
			setModal(if activeModal == "Loadout" then nil else "Loadout")
			return
		elseif kc == Enum.KeyCode.Two then
			setModal(if activeModal == "Base" then nil else "Base")
			return
		elseif kc == Enum.KeyCode.Three or kc == Enum.KeyCode.P then
			setModal(if activeModal == "Shop" then nil else "Shop")
			return
		elseif kc == Enum.KeyCode.Four then
			setModal(if activeModal == "Rewards" then nil else "Rewards")
			return
		end
		return
	end

	if inHangar and kc == Enum.KeyCode.ButtonB then
		if GamepadService.GamepadCursorEnabled or GuiService.SelectedObject ~= nil then
			pcall(function()
				GamepadService:DisableGamepadCursor()
			end)
			GuiService.SelectedObject = nil
			return
		elseif podPopup.Visible then
			podPopup.Visible = false
			lobbyStepBanner.Visible = true
			latestPodState = nil
			Remotes.StageAction:FireServer("LeavePod")
			return
		end
	end

	if processed then
		return
	end

	if kc == Enum.KeyCode.M or kc == Enum.KeyCode.ButtonR3 then
		openUnifiedMenu()
		if fromPad then
			focusModalForGamepad(true)
		end
	elseif kc == Enum.KeyCode.One or kc == Enum.KeyCode.DPadLeft then
		setModal("Loadout")
		if fromPad then
			focusModalForGamepad(true)
		end
	elseif kc == Enum.KeyCode.B or kc == Enum.KeyCode.Two or kc == Enum.KeyCode.DPadDown then
		setModal("Base")
		if fromPad then
			focusModalForGamepad(true)
		end
	elseif kc == Enum.KeyCode.Three or kc == Enum.KeyCode.P or kc == Enum.KeyCode.DPadRight then
		setModal("Shop")
		if fromPad then
			focusModalForGamepad(true)
		end
	elseif kc == Enum.KeyCode.Four then
		setModal("Rewards")
	elseif kc == Enum.KeyCode.CapsLock then
		triggerToggleSprint()
	elseif (not inHangar) and (phase == "StageCleared" or phase == "CheckpointReady") and (kc == Enum.KeyCode.F or kc == Enum.KeyCode.Return or kc == Enum.KeyCode.ButtonR1) then
		Remotes.StageAction:FireServer("StartNextWave")
	elseif inHangar then
		if kc == Enum.KeyCode.ButtonY or kc == Enum.KeyCode.Return then
			if podPopup.Visible and latestPodState then
				if latestPodState.IsHost == false then
					showToast("Waiting for Squad Leader to start!", "Gold")
				elseif latestPodState.CountdownStarted == true then
					Remotes.StageAction:FireServer("DeployPodNow")
				else
					Remotes.StageAction:FireServer("StartPodCountdown")
				end
			else
				Remotes.StageAction:FireServer("Deploy", profile.CurrentStage or 1, getPreferredDifficulty())
			end
		elseif (kc == Enum.KeyCode.ButtonX or kc == Enum.KeyCode.E) and podPopup.Visible then
			cycleDifficultyChoice(true)
		elseif (kc == Enum.KeyCode.ButtonL2 or kc == Enum.KeyCode.ButtonR2) and podPopup.Visible and latestPodState then
			if latestPodState.IsHost == false then
				showToast("Only the Squad Leader can change bay size!", "Gold")
			else
				local curMax = math.clamp(tonumber(latestPodState.Max) or 4, 1, 4)
				local step = if kc == Enum.KeyCode.ButtonR2 then 1 else -1
				local nextMax = ((curMax - 1 + step) % 4) + 1
				Remotes.StageAction:FireServer("SetPodMaxPlayers", nextMax)
			end
		elseif kc == Enum.KeyCode.DPadUp then
			if GamepadService.GamepadCursorEnabled or GuiService.SelectedObject ~= nil then
				pcall(function()
					GamepadService:DisableGamepadCursor()
				end)
				GuiService.SelectedObject = nil
			else
				pcall(function()
					GamepadService:EnableGamepadCursor(playBtn)
				end)
			end
		elseif podPopup.Visible and (kc == Enum.KeyCode.ButtonL1 or kc == Enum.KeyCode.ButtonR1) then
			if latestPodState and latestPodState.IsHost == false then
				showToast("Only the Squad Leader picks the starting wave!", "Gold")
			elseif #podStageChoicesCache > 1 and latestPodState then
				local curSt = tonumber(latestPodState.SelectedStage) or 1
				local idx = table.find(podStageChoicesCache, curSt) or 1
				local step = if kc == Enum.KeyCode.ButtonR1 then 1 else -1
				local nextSt = podStageChoicesCache[((idx - 1 + step) % #podStageChoicesCache) + 1]
				Remotes.StageAction:FireServer("SelectPodStage", nextSt)
			end
		end
	end
end)

refreshAll = function()
	refreshGamepadGlyphs()

	local location = tostring(player:GetAttribute("Location") or "Hangar")
	local inHangar = (location == "Hangar")
	local phase = tostring(coreShared:GetAttribute("Phase") or "")
	local inIntermission = (not inHangar) and (phase == "StageCleared" or phase == "CheckpointReady")

	hangarRoot.Visible = inHangar
	cityRoot.Visible = not inHangar
	if not inHangar then
		podPopup.Visible = false
	else
		lobbyStepBanner.Visible = not podPopup.Visible
	end
	-- In a squad bay the bay window has its own START + difficulty, so hide the solo PLAY controls.
	playBtn.Visible = not podPopup.Visible
	lobbyDiffBar.Visible = not podPopup.Visible

	local wDef = Config.getWeapon(profile.EquippedWeapon or "PulsePistol") or Config.Weapons[1]
	local wLv = getWeaponLevelFromProfile(wDef.Id)
	local aDef = Config.getArmor(profile.EquippedArmor or "ScoutVest") or Config.Armors[1]
	local lvSuffix = if wLv >= Config.WeaponMaxLevel then " [MAX]" else string.format(" (LV.%d)", wLv)
	unitNameLabel.Text = string.upper(wDef.Name) .. lvSuffix
	local mult = aDef.CashMultiplier * (if profile.OwnedPasses and (profile.OwnedPasses.DoubleCash or profile.OwnedPasses.VIPBundle) then 2 else 1)
	unitRarityLabel.Text = string.format("%s  -  CASH x%.1f", string.upper(aDef.Name), mult)
	unitRarityLabel.TextColor3 = Config.RarityColors[wDef.Rarity] or UIStyle.Colors.TextMuted

	local lvl = profile.Level or 1
	local xp = profile.XP or 0
	local nextXp = Config.getXpForNextLevel(lvl)
	local cpStage = Config.getCheckpointForHighestStage(profile.HighestStage or 0)
	xpTextLabel.Text = string.format("LV. %d  -  CHECKPOINT WAVE %d", lvl, cpStage)
	xpBarFill.Size = UDim2.fromScale(math.clamp(xp / math.max(1, nextXp), 0.04, 1), 1)

	local formattedCash = "$" .. UIStyle.formatComma(profile.Coins or 0)
	hangarCashText.Text = formattedCash
	cityCashLbl.Text = formattedCash

	for _, track in Config.UpgradeTracks do
		local ui = upgradeRows[track.Id]
		if ui then
			local cur = (profile.Upgrades and profile.Upgrades[track.Id]) or 0
			ui.FracLabel.Text = string.format("%d/%d", cur + 1, track.MaxLevel + 1)
			ui.Fill.Size = UDim2.fromScale(math.clamp((cur + 1) / (track.MaxLevel + 1), 0.2, 1), 1)
			if cur >= track.MaxLevel then
				ui.BuyBtn.Text = "MAX"
				ui.BuyBtn.BackgroundColor3 = UIStyle.Colors.CardSlate
			else
				local cost = Config.getUpgradeCost(track.Id, cur)
				ui.BuyBtn.Text = "$" .. UIStyle.formatComma(cost)
				ui.BuyBtn.BackgroundColor3 = if (profile.Coins or 0) >= cost then UIStyle.Colors.GreenTop else UIStyle.Colors.CardSlate
			end
		end
	end

	local claimableCount = 0
	for _, card in Config.RewardCards do
		local key = "Card_" .. tostring(card.Index)
		local claimed = profile.ClaimedRewards and profile.ClaimedRewards[key] == true
		if not claimed and (profile.HighestStage or 0) >= card.RequiredStage then
			claimableCount += 1
		end
	end
	rewardsBadge.Visible = (claimableCount > 0)
	rewardsBadge.Text = tostring(claimableCount)
	fgDot.Visible = not (profile.FreeGiftClaimed == true)

	local curStage = math.max(1, profile.CurrentStage or 1)
	local prefDiff = getPreferredDifficulty()
	local prefDiffDef = Config.getDifficulty(prefDiff)
	playSubtitle.Text = string.format("%s  •  WAVE %d (%s)", prefDiffDef.Name, curStage, prefDiffDef.RewardTag)
	for _, diffId in Config.DifficultyOrder do
		local pill = lobbyDiffPills[diffId]
		local dDef = Config.getDifficulty(diffId)
		if pill then
			local isSel = (diffId == prefDiff)
			pill.Btn.BackgroundColor3 = if isSel then dDef.Color else UIStyle.Colors.CardDark
			pill.Stroke.Color = if isSel then Color3.new(1, 1, 1) else UIStyle.Colors.StrokeDark
			pill.Stroke.Thickness = if isSel then 2.2 else 1.5
		end
	end
	if podPopup.Visible and latestPodState then
		refreshPodDifficultyButtons(Config.normalizeDifficulty(latestPodState.SelectedDifficulty or prefDiff))
	end

	local camView = tostring(player:GetAttribute("CameraView") or "FirstPerson")
	local short = if camView == "FirstPerson" then "1ST" else "3RD"
	hangarViewBtn.Text = "CAM: " .. short .. " PERSON"

	local pref = UserInputService.PreferredInput
	local sprinting = (player:GetAttribute("ClientSprinting") == true)

	if sprinting then
		hangarRunBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
		hangarRunStroke.Color = UIStyle.Colors.CyanShield
		cityRunBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
		cityRunStroke.Color = UIStyle.Colors.CyanShield
		if pref == Enum.PreferredInput.Gamepad then
			hangarRunBtn.Text = "RUNNING"
			cityRunBtn.Text = "RUNNING >>"
		elseif pref == Enum.PreferredInput.Touch then
			hangarRunBtn.Text = "RUNNING >>"
			cityRunBtn.Text = "RUNNING >>"
		else
			hangarRunBtn.Text = "RUNNING [SHIFT]"
			cityRunBtn.Text = "RUNNING [SHIFT]"
		end
	else
		hangarRunBtn.BackgroundColor3 = UIStyle.Colors.CardSlate
		hangarRunStroke.Color = UIStyle.Colors.StrokeDark
		cityRunBtn.BackgroundColor3 = UIStyle.Colors.CardSlate
		cityRunStroke.Color = UIStyle.Colors.StrokeDark
		if pref == Enum.PreferredInput.Gamepad then
			hangarRunBtn.Text = "RUN: OFF"
			cityRunBtn.Text = "RUN"
		elseif pref == Enum.PreferredInput.Touch then
			hangarRunBtn.Text = "TAP TO RUN"
			cityRunBtn.Text = "TAP TO RUN"
		else
			hangarRunBtn.Text = "RUN [SHIFT]"
			cityRunBtn.Text = "RUN [SHIFT]"
		end
	end

	if pref == Enum.PreferredInput.Touch then
		lobbyMenuBtn.Position = UDim2.new(0, 198, 1, -18)
		freeGiftBtn.Position = UDim2.new(0, 432, 1, -18)
	else
		lobbyMenuBtn.Position = UDim2.new(0, 20, 1, -18)
		freeGiftBtn.Position = UDim2.new(0, 254, 1, -18)
	end

	local confirmingLobby = (os.clock() <= lobbyConfirmUntil)
	if pref == Enum.PreferredInput.Gamepad or pref == Enum.PreferredInput.Touch then
		menuTitleLbl.Text = "MENU"
		cityViewBtn.Text = "VIEW: " .. short
		cityMenuBtn.Text = "MENU"
	else
		menuTitleLbl.Text = "MENU [M]"
		cityViewBtn.Text = short .. " [TAB]"
		cityMenuBtn.Text = "MENU [M]"
	end
	returnGarageBtn.Text = if confirmingLobby then "LEAVE?" else "LOBBY"
	returnGarageBtn.BackgroundColor3 = if confirmingLobby then UIStyle.Colors.RedClose else UIStyle.Colors.PanelHeader
	returnGarageBtn.TextColor3 = if confirmingLobby then Color3.new(1, 1, 1) else UIStyle.Colors.TextGold

	-- 4-Side Perimeter Wall Integrity on City HUD & Mini-Map
	local sHp = tonumber(coreShared:GetAttribute("ShelterHP")) or 1920
	local sMax = math.max(1, tonumber(coreShared:GetAttribute("ShelterMaxHP")) or 1920)
	local anyBreached = (coreShared:GetAttribute("ShelterBreached") == true)
	if anyBreached then
		wallTextLbl.Text = "WALL BREACHED! [MENU]"
		wallBarFill.BackgroundColor3 = UIStyle.Colors.RedClose
		wallBarFill.Size = UDim2.fromScale(math.clamp(sHp / sMax, 0.15, 1), 1)
	else
		local pct = math.floor((sHp / sMax) * 100 + 0.5)
		wallTextLbl.Text = string.format("4 WALLS: %d%% HP", pct)
		wallBarFill.BackgroundColor3 = UIStyle.Colors.CyanShield
		wallBarFill.Size = UDim2.fromScale(math.clamp(sHp / sMax, 0, 1), 1)
	end

	local function wallColorForDir(dir: string): Color3
		if coreShared:GetAttribute("Breached_" .. dir) == true then
			return UIStyle.Colors.RedClose
		end
		local pct = tonumber(coreShared:GetAttribute("WallPct_" .. dir)) or 100
		if pct < 50 then
			return UIStyle.Colors.GoldTop
		end
		return UIStyle.Colors.CyanShield
	end
	radarWallNorth.BackgroundColor3 = wallColorForDir("North")
	radarWallSouth.BackgroundColor3 = wallColorForDir("South")
	radarWallWest.BackgroundColor3 = wallColorForDir("West")
	radarWallEast.BackgroundColor3 = wallColorForDir("East")

	-- Live 8 / 8 Crystal Vault HUD
	local cInVault = tonumber(coreShared:GetAttribute("CrystalsInVault")) or 8
	local cCarried = tonumber(coreShared:GetAttribute("CrystalsCarried")) or 0
	local cMax = math.clamp(tonumber(coreShared:GetAttribute("CrystalsMax")) or 8, 8, 8)
	for i = 1, 8 do
		local g = crystalGems[i]
		g.Slot.Visible = (i <= cMax)
		if i <= cInVault then
			g.Diamond.BackgroundColor3 = Color3.fromRGB(74, 232, 255)
		elseif i <= (cInVault + cCarried) then
			g.Diamond.BackgroundColor3 = Color3.fromRGB(255, 92, 92)
		else
			g.Diamond.BackgroundColor3 = Color3.fromRGB(36, 44, 58)
		end
	end
	if cCarried > 0 then
		crystalStatusLbl.Text = string.format("THIEF ESCAPING! (%d/%d)", cInVault + cCarried, cMax)
		crystalStatusLbl.TextColor3 = Color3.fromRGB(255, 108, 108)
		crystalBarStroke.Color = UIStyle.Colors.RedClose
		miniMapStroke.Color = UIStyle.Colors.RedClose
	else
		crystalStatusLbl.Text = string.format("%d / %d CRYSTALS", cInVault, cMax)
		crystalStatusLbl.TextColor3 = UIStyle.Colors.CyanShield
		crystalBarStroke.Color = UIStyle.Colors.CyanShield
		miniMapStroke.Color = UIStyle.Colors.CyanShield
	end

	-- Stage / Boss / Calm Intermission Banner
	local nextWaveNum = tonumber(coreShared:GetAttribute("NextWaveNumber")) or ((tonumber(coreShared:GetAttribute("Stage")) or curStage) + 1)
	local bossActive = (coreShared:GetAttribute("BossActive") == true)
	local activeCityDiff = getActiveCityDifficulty()
	local cityDiffDef = Config.getDifficulty(activeCityDiff)

	startNextWaveHudBtn.Visible = inIntermission and (activeModal == nil)
	if inIntermission then
		if pref == Enum.PreferredInput.KeyboardAndMouse then
			startNextWaveHudBtn.Text = string.format("START WAVE %d [F] >>", nextWaveNum)
		elseif pref == Enum.PreferredInput.Gamepad then
			startNextWaveHudBtn.Text = string.format("START WAVE %d >>", nextWaveNum)
		else
			startNextWaveHudBtn.Text = string.format("TAP: START WAVE %d >>", nextWaveNum)
		end
		local clearedNum = tonumber(coreShared:GetAttribute("Stage")) or math.max(1, nextWaveNum - 1)
		if phase == "CheckpointReady" then
			stageTitleLbl.Text = string.format("[%s] CHECKPOINT WAVE %d  -  UPGRADE, THEN PRESS START", cityDiffDef.Name, nextWaveNum)
		else
			stageTitleLbl.Text = string.format("[%s] WAVE %d CLEARED  -  OPEN MENU TO UPGRADE!", cityDiffDef.Name, clearedNum)
		end
		stageTitleLbl.TextColor3 = UIStyle.Colors.TextCash
		stageBannerStroke.Color = UIStyle.Colors.GreenTop
		stageBarFill.BackgroundColor3 = UIStyle.Colors.GreenTop
		stageBarFill.Size = UDim2.fromScale(1, 1)
	elseif phase == "Assembling" or tostring(player:GetAttribute("Location") or "") == "Deploying" then
		stageTitleLbl.Text = "SQUAD ARRIVING  -  GET READY!"
		stageTitleLbl.TextColor3 = UIStyle.Colors.TextGold
		stageBannerStroke.Color = UIStyle.Colors.GoldTop
		stageBarFill.BackgroundColor3 = UIStyle.Colors.GoldTop
		stageBarFill.Size = UDim2.fromScale(1, 1)
	elseif bossActive then
		local bName = tostring(coreShared:GetAttribute("BossName") or "ALIEN OVERLORD")
		local bHp = tonumber(coreShared:GetAttribute("BossHP")) or 1
		local bMax = math.max(1, tonumber(coreShared:GetAttribute("BossMaxHP")) or 1)
		stageTitleLbl.Text = string.format("[%s] BOSS: %s  (%d HP)", cityDiffDef.Name, bName, bHp)
		stageTitleLbl.TextColor3 = UIStyle.Colors.TextGold
		stageBannerStroke.Color = UIStyle.Colors.RedClose
		stageBarFill.BackgroundColor3 = UIStyle.Colors.RedClose
		stageBarFill.Size = UDim2.fromScale(math.clamp(bHp / bMax, 0, 1), 1)
	else
		local sNum = tonumber(coreShared:GetAttribute("Stage")) or curStage
		local left = tonumber(coreShared:GetAttribute("AliensLeft")) or 0
		local total = math.max(1, tonumber(coreShared:GetAttribute("AliensTotal")) or 1)
		local dTag = tostring(coreShared:GetAttribute("DirectionTag") or "NORTH")
		stageTitleLbl.Text = string.format("[%s] WAVE %d  -  %d / %d ALIENS  (%s)", cityDiffDef.Name, sNum, left, total, dTag)
		stageTitleLbl.TextColor3 = UIStyle.Colors.TextWhite
		stageBannerStroke.Color = cityDiffDef.Color
		stageBarFill.BackgroundColor3 = UIStyle.Colors.GoldTop
		stageBarFill.Size = UDim2.fromScale(math.clamp(left / total, 0, 1), 1)
	end

	-- Spotlight Tutorial Callout
	local tut = tonumber(profile.TutorialStep) or 0
	playPulseStroke.Enabled = (inHangar and activeModal == nil and tut == 0)
	if inHangar and activeModal == nil and tut == 0 and not podPopup.Visible then
		tutorialCallout.AnchorPoint = Vector2.new(1, 1)
		tutorialCallout.Position = UDim2.new(1, -20, 1, -102)
		tutorialText.Text = "WALK IN BAY OR TAP PLAY!"
		tutorialCallout.Visible = true
	elseif (not inHangar) and activeModal == nil and tut == 1 and not inIntermission then
		tutorialCallout.AnchorPoint = Vector2.new(0.5, 0)
		tutorialCallout.Position = UDim2.new(0.5, 0, 0, 108)
		if pref == Enum.PreferredInput.Gamepad then
			tutorialText.Text = "AIM FOR 3X HEADSHOTS [R2]!"
		elseif pref == Enum.PreferredInput.Touch then
			tutorialText.Text = "AIM AT HEAD FOR 3X DMG!"
		else
			tutorialText.Text = "AIM AT HEAD FOR 3X HEADSHOTS!"
		end
		tutorialCallout.Visible = true
	elseif inHangar and activeModal == nil and tut == 2 and (profile.Coins or 0) >= 150 then
		tutorialCallout.AnchorPoint = Vector2.new(0, 1)
		local tutLeftX = if pref == Enum.PreferredInput.Touch then 198 else 20
		tutorialCallout.Position = UDim2.new(0, tutLeftX, 1, -100)
		tutorialText.Text = "OPEN MENU TO UPGRADE!"
		tutorialCallout.Visible = true
	else
		tutorialCallout.Visible = false
	end
end

local activeDownedConn: RBXScriptConnection? = nil
local function bindCharacterHealth(char: Model)
	local hum = char:WaitForChild("Humanoid", 5) :: Humanoid?
	if not hum then
		return
	end
	if activeDownedConn then
		activeDownedConn:Disconnect()
		activeDownedConn = nil
	end
	local function syncHp()
		if player.Character ~= char then
			return
		end
		local hp = math.max(0, math.floor(hum.Health + 0.5))
		local maxHp = math.max(1, math.floor(hum.MaxHealth + 0.5))
		if player:GetAttribute("IsDowned") == true then
			hpTextLbl.Text = "DOWNED! WAIT FOR REVIVE"
			hpBarFill.BackgroundColor3 = UIStyle.Colors.RedClose
			hpBarFill.Size = UDim2.fromScale(1, 1)
		else
			hpTextLbl.Text = string.format("YOU: %d / %d HP", hp, maxHp)
			hpBarFill.BackgroundColor3 = UIStyle.Colors.GreenTop
			hpBarFill.Size = UDim2.fromScale(math.clamp(hp / maxHp, 0, 1), 1)
		end
	end
	hum.HealthChanged:Connect(syncHp)
	hum:GetPropertyChangedSignal("MaxHealth"):Connect(syncHp)
	local myDownedConn = player:GetAttributeChangedSignal("IsDowned"):Connect(syncHp)
	activeDownedConn = myDownedConn
	char.AncestryChanged:Connect(function(_, newParent)
		if newParent == nil and myDownedConn.Connected then
			myDownedConn:Disconnect()
		end
	end)
	syncHp()
end
player.CharacterAdded:Connect(bindCharacterHealth)
if player.Character then
	task.spawn(bindCharacterHealth, player.Character)
end

local function mapWorldToRadar(worldPos: Vector3, radarRange: number): UDim2
	local dx = (worldPos.X - BASE_X) / radarRange
	local dz = (worldPos.Z - BASE_Z) / radarRange
	local mag = math.sqrt(dx * dx + dz * dz)
	if mag > 0.88 then
		dx = (dx / mag) * 0.88
		dz = (dz / mag) * 0.88
	end
	return UDim2.fromScale(0.5 + dx * 0.5, 0.5 + dz * 0.5)
end

RunService.RenderStepped:Connect(function()
	local tClock = os.clock()
	local nowServer = Workspace:GetServerTimeNow()
	local location = tostring(player:GetAttribute("Location") or "Hangar")
	local inHangar = (location == "Hangar")
	local phase = tostring(coreShared:GetAttribute("Phase") or "")

	if tutorialCallout.Visible then
		local bob = math.sin(tClock * 5.5) * 4
		tutorialCallout.Rotation = math.sin(tClock * 3) * 1.2
		playPulseStroke.Transparency = 0.2 + (math.sin(tClock * 6) + 1) * 0.3
		tutorialText.Position = UDim2.fromOffset(8, math.floor(bob * 0.4))
	end

	if startNextWaveHudBtn.Visible then
		startWaveStroke.Thickness = 2.6 + math.sin(tClock * 5.5) * 0.8
	end

	local myChar = player.Character
	local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart") :: BasePart?

	if myRoot and activeModal == nil then
		if inHangar and not podPopup.Visible then
			guideAtt0.Parent = myRoot
			guideAtt0.Position = Vector3.new(0, -1.8, 0)
			local goal = if (profile.Coins or 0) >= 180 and (tonumber(profile.TutorialStep) or 0) >= 2
				then Vector3.new(390.5, 500.6, 1206)
				else Vector3.new(329.0, 500.9, 1180)
			guideTargetPart.Position = goal
			guideBeam.Enabled = ((myRoot.Position - goal).Magnitude > 6.5)
		elseif (not inHangar) and (phase == "StageCleared" or phase == "CheckpointReady") then
			guideAtt0.Parent = myRoot
			guideAtt0.Position = Vector3.new(0, -1.8, 0)
			local goal = if (profile.Coins or 0) >= 180
				then Vector3.new(291.5, 11.4, 206.8)
				else Vector3.new(276.5, 11.5, 189.2)
			guideTargetPart.Position = goal
			guideBeam.Enabled = ((myRoot.Position - goal).Magnitude > 5.2)
		else
			guideBeam.Enabled = false
		end
	else
		guideBeam.Enabled = false
	end

	if cityRoot.Visible then
		local pref = UserInputService.PreferredInput

		-- 1. UPDATE LIVE 360° SIDE MINI-MAP RADAR
		local cmdLv = tonumber(coreShared:GetAttribute("ShelterCommandLevel")) or 0
		local _, radarRange = Config.getCommandBonuses(cmdLv)

		if myRoot then
			localPlayerBlip.Position = mapWorldToRadar(myRoot.Position, radarRange)
			local cam = Workspace.CurrentCamera
			local look = if cam then cam.CFrame.LookVector else myRoot.CFrame.LookVector
			local yawDeg = math.deg(math.atan2(look.X, -look.Z))
			localPlayerBlip.Rotation = yawDeg
			localPlayerBlip.Visible = true
		else
			localPlayerBlip.Visible = false
		end

		local sqUsed = 0
		for _, other in Players:GetPlayers() do
			if other ~= player and sqUsed < #squadBlipPool and (other:GetAttribute("Location") or "Hangar") == "City" then
				local oc = other.Character
				local oroot = oc and oc:FindFirstChild("HumanoidRootPart") :: BasePart?
				if oroot then
					sqUsed += 1
					local sb = squadBlipPool[sqUsed]
					sb.Position = mapWorldToRadar(oroot.Position, radarRange)
					sb.Visible = true
				end
			end
		end
		for i = sqUsed + 1, #squadBlipPool do
			squadBlipPool[i].Visible = false
		end

		local alienUsed = 0
		local pulseUsed = 0
		local aliensFolder = Workspace:FindFirstChild("Aliens")
		if aliensFolder then
			for _, z in aliensFolder:GetChildren() do
				if alienUsed >= #alienBlipPool then
					break
				end
				if z:IsA("Model") then
					local zh = z:FindFirstChildOfClass("Humanoid")
					local zr = z:FindFirstChild("HumanoidRootPart") :: BasePart?
					if zh and zr and zh.Health > 0 then
						alienUsed += 1
						local slot = alienBlipPool[alienUsed]
						local radarPos = mapWorldToRadar(zr.Position, radarRange)
						slot.Dot.Position = radarPos

						local isBoss = (z:GetAttribute("IsBoss") == true)
						local isColossus = (z:GetAttribute("IsColossus") == true)
						local carrying = (tonumber(z:GetAttribute("CarriedCrystalSocket")) or 0) > 0
						if carrying then
							local blink = (math.floor(tClock * 9) % 2 == 0)
							slot.Dot.Size = UDim2.fromOffset(11, 11)
							slot.Dot.Rotation = 45
							slot.Corner.CornerRadius = UDim.new(0, 2)
							slot.Dot.BackgroundColor3 = if blink then Color3.fromRGB(255, 232, 74) else Color3.fromRGB(255, 64, 92)
							slot.Stroke.Color = Color3.new(1, 1, 1)
						elseif isColossus then
							slot.Dot.Size = UDim2.fromOffset(15, 15)
							slot.Dot.Rotation = 45
							slot.Corner.CornerRadius = UDim.new(0, 3)
							slot.Dot.BackgroundColor3 = Color3.fromRGB(255, 128, 36)
							slot.Stroke.Color = UIStyle.Colors.GoldTop
						elseif isBoss then
							slot.Dot.Size = UDim2.fromOffset(12, 12)
							slot.Dot.Rotation = 45
							slot.Corner.CornerRadius = UDim.new(0, 2)
							slot.Dot.BackgroundColor3 = Color3.fromRGB(255, 68, 134)
							slot.Stroke.Color = UIStyle.Colors.GoldTop
						else
							slot.Dot.Size = UDim2.fromOffset(7, 7)
							slot.Dot.Rotation = 0
							slot.Corner.CornerRadius = UDim.new(1, 0)
							slot.Dot.BackgroundColor3 = Color3.fromRGB(255, 86, 86)
							slot.Stroke.Color = UIStyle.Colors.StrokeDark
						end
						slot.Dot.Visible = true

						local spawnedAt = tonumber(z:GetAttribute("SpawnedServerTime")) or 0
						local age = nowServer - spawnedAt
						if age >= 0 and age <= 2.2 and pulseUsed < #spawnPulsePool then
							pulseUsed += 1
							local pr = spawnPulsePool[pulseUsed]
							local wave = (age * 1.4) % 1
							local px = math.floor(10 + wave * 16)
							pr.Ring.Position = radarPos
							pr.Ring.Size = UDim2.fromOffset(px, px)
							pr.Stroke.Transparency = wave * 0.85
							pr.Stroke.Color = if isBoss then Color3.fromRGB(255, 92, 148) else Color3.fromRGB(255, 194, 72)
							pr.Ring.Visible = true
						end
					end
				end
			end
		end
		for i = alienUsed + 1, #alienBlipPool do
			alienBlipPool[i].Dot.Visible = false
		end
		for i = pulseUsed + 1, #spawnPulsePool do
			spawnPulsePool[i].Ring.Visible = false
		end

		-- 2. Live Reload & Ammo State on Bottom-Center RELOAD Button
		local ammo = tonumber(player:GetAttribute("EquippedAmmo")) or 18
		local maxAmmo = math.max(1, tonumber(player:GetAttribute("EquippedMaxAmmo")) or 18)
		local isReloading = (player:GetAttribute("IsReloading") == true)
		local reloadKeyTag = if pref == Enum.PreferredInput.KeyboardAndMouse then " [R]" else ""

		if isReloading then
			local endsAt = tonumber(player:GetAttribute("ReloadEndsAt")) or 0
			local dur = math.max(0.2, tonumber(player:GetAttribute("ReloadDuration")) or 1.3)
			local prog = math.clamp(1 - ((endsAt - nowServer) / dur), 0.05, 1)
			cityReloadBtn.BackgroundColor3 = UIStyle.Colors.BlueBottom
			cityReloadStroke.Color = UIStyle.Colors.CyanShield
			reloadTopLbl.Text = "RELOADING..."
			reloadTopLbl.TextColor3 = UIStyle.Colors.TextGold
			reloadAmmoLbl.Text = string.format("%d%%", math.floor(prog * 100 + 0.5))
			reloadProgressFill.BackgroundColor3 = UIStyle.Colors.GoldTop
			reloadProgressFill.Size = UDim2.new(prog, 0, 0, 8)
		elseif ammo >= maxAmmo then
			cityReloadBtn.BackgroundColor3 = UIStyle.Colors.CardDark
			cityReloadStroke.Color = UIStyle.Colors.StrokeDark
			reloadTopLbl.Text = "AMMO FULL"
			reloadTopLbl.TextColor3 = UIStyle.Colors.TextMuted
			reloadAmmoLbl.Text = string.format("%d / %d", ammo, maxAmmo)
			reloadProgressFill.BackgroundColor3 = UIStyle.Colors.CyanShield
			reloadProgressFill.Size = UDim2.new(1, 0, 0, 7)
		else
			local ratio = math.clamp(ammo / maxAmmo, 0, 1)
			local isLow = (ratio <= 0.28)
			cityReloadBtn.BackgroundColor3 = if isLow then Color3.fromRGB(196, 118, 28) else UIStyle.Colors.BlueTop
			cityReloadStroke.Color = if isLow then UIStyle.Colors.GoldTop else UIStyle.Colors.StrokeDark
			reloadTopLbl.Text = (if isLow then "RELOAD!" else "RELOAD") .. reloadKeyTag
			reloadTopLbl.TextColor3 = Color3.new(1, 1, 1)
			reloadAmmoLbl.Text = string.format("%d / %d AMMO", ammo, maxAmmo)
			reloadProgressFill.BackgroundColor3 = if isLow then UIStyle.Colors.GoldTop else UIStyle.Colors.CyanShield
			reloadProgressFill.Size = UDim2.new(math.max(0.06, ratio), 0, 0, 7)
		end

		-- 3. Live Grenade Cooldown State
		local readyAt = tonumber(player:GetAttribute("GrenadeReadyAt")) or 0
		local rem = readyAt - nowServer
		local gDef = Config.getGrenade(profile.EquippedGrenade or "FragGrenade") or Config.Grenades[1]
		local keyHint = if pref == Enum.PreferredInput.KeyboardAndMouse then " [G]" else ""
		if rem > 0.05 then
			throwGrenadeBtn.BackgroundColor3 = UIStyle.Colors.CardSlate
			throwGrenadeBtn.Text = string.format("%s %.1fs", string.upper(gDef.Name), rem)
		else
			throwGrenadeBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
			throwGrenadeBtn.Text = string.upper(gDef.Name) .. keyHint
		end
	end
end)

-- CRITICAL FIX: ProfileUpdated & coreShared attribute changes update open modals 100% IN-PLACE!
-- NEVER calls clearModalHost() or destroys active buttons while the player is hovering/clicking!
Remotes.ProfileUpdated.OnClientEvent:Connect(function(newData: any)
	if type(newData) == "table" then
		profile = newData
		refreshAll()
		if activeModalRefreshInPlace then
			activeModalRefreshInPlace()
		end
	end
end)

Remotes.CrateUnboxed.OnClientEvent:Connect(function(results: any)
	if type(results) == "table" and #results > 0 then
		lastUnboxed = results
		unboxCurrentIdx = 1
		if activeModal ~= "SecondChance" then
			setModal("Unbox")
		end
	end
end)

Remotes.StageResult.OnClientEvent:Connect(function(result: any)
	if type(result) == "table" then
		lastStageResult = result
		if activeModal ~= "SecondChance" then
			setModal("StageResult")
		end
	end
end)

player:GetAttributeChangedSignal("Location"):Connect(function()
	if activeModal ~= nil and activeModal ~= "SecondChance" then
		setModal(nil)
		return
	end
	refreshAll()
end)
for _, attr in { "CameraView", "IsDowned", "ClientSprinting", "PreferredDifficulty" } do
	player:GetAttributeChangedSignal(attr):Connect(function()
		refreshAll()
		if activeModalRefreshInPlace then
			activeModalRefreshInPlace()
		end
	end)
end
for _, attr in {
	"Difficulty",
	"Phase",
	"Stage",
	"NextWaveNumber",
	"DirectionTag",
	"AliensLeft",
	"AliensTotal",
	"BossActive",
	"BossName",
	"BossHP",
	"BossMaxHP",
	"ShelterHP",
	"ShelterMaxHP",
	"ShelterBreached",
	"ShelterTotalLevel",
	"ShelterWallLevel",
	"ShelterTurretLevel",
	"ShelterTrapLevel",
	"ShelterTowerLevel",
	"ShelterShieldLevel",
	"ShelterDroneLevel",
	"ShelterCommandLevel",
	"ShelterCoreLevel",
	"Breached_North",
	"Breached_South",
	"Breached_West",
	"Breached_East",
	"WallPct_North",
	"WallPct_South",
	"WallPct_West",
	"WallPct_East",
	"CrystalsInVault",
	"CrystalsCarried",
	"CrystalsMax",
} do
	coreShared:GetAttributeChangedSignal(attr):Connect(function()
		if attr == "Phase" and activeModal == "StageResult" and tostring(coreShared:GetAttribute("Phase") or "") == "Fighting" then
			setModal(nil)
			return
		end
		refreshAll()
		if activeModalRefreshInPlace then
			activeModalRefreshInPlace()
		end
	end)
end

UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
	refreshAll()
	if activeModal ~= nil and UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
		focusModalForGamepad()
	elseif UserInputService.PreferredInput ~= Enum.PreferredInput.Gamepad then
		GuiService.SelectedObject = nil
	end
end)

task.spawn(function()
	local ok, fetched = pcall(function()
		return Remotes.GetProfile:InvokeServer()
	end)
	if ok and type(fetched) == "table" then
		profile = fetched
	end
	refreshAll()
	if activeModalRefreshInPlace then
		activeModalRefreshInPlace()
	end
end)

refreshAll()

task.spawn(function()
	local toPreload = {}
	local pm = coreShared:FindFirstChild("PreviewModels")
	local sa = coreShared:FindFirstChild("ShelterAssets")
	if pm then
		for _, d in pm:GetDescendants() do
			if d:IsA("MeshPart") then
				table.insert(toPreload, d)
			end
		end
	end
	if sa then
		for _, d in sa:GetDescendants() do
			if d:IsA("MeshPart") then
				table.insert(toPreload, d)
			end
		end
	end
	if #toPreload > 0 then
		pcall(function()
			ContentProvider:PreloadAsync(toPreload)
		end)
	end
end)

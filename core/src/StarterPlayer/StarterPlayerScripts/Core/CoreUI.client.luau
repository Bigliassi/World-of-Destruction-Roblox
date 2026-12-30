--!strict
-- Unified Hangar Showcase UI, Tank-Battles-inspired Shop / Loadout / Rewards / Free Gift modals,
-- non-blocking 3-step Spotlight Guidance, and ultra-clean City Stage Combat HUD.
-- 100% pure ASCII + vector icons (UIStyle) — zero broken font glyphs anywhere.
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Core.Config)
local Remotes = require(ReplicatedStorage.Core.Remotes)
local UIStyle = require(ReplicatedStorage.Core.UIStyle)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local coreShared = ReplicatedStorage:WaitForChild("Core")

local profile: any = {
	Coins = Config.Player.StartingCoins,
	Level = 1,
	XP = 0,
	CurrentStage = 1,
	HighestStage = 0,
	BoxesOwned = 0,
	FreeGiftClaimed = false,
	TutorialStep = 0,
	EquippedWeapon = "AutoBlaster",
	EquippedVehicle = "CivicSedan",
	OwnedWeapons = { AutoBlaster = true },
	OwnedVehicles = { CivicSedan = true },
	OwnedPasses = {},
	ClaimedRewards = {},
	Upgrades = { BlasterPower = 0, RapidFire = 0, DefenderArmor = 0, TurboEngine = 0 },
}

local activeModal: string? = nil
local activeShopTab: "Boxes" | "Premium" | "Cash" = "Boxes"
local activeLoadoutTab: "Vehicles" | "Weapons" = "Vehicles"
local busyAction = false

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "CoreGameUI"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = false
screenGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
screenGui.DisplayOrder = 15
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = playerGui

local uiScale = Instance.new("UIScale")
uiScale.Parent = screenGui

local function updateScale()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local h = cam.ViewportSize.Y
	local w = cam.ViewportSize.X
	local base = math.min(w / 1280, h / 720)
	uiScale.Scale = math.clamp(base, 0.78, 1.25)
end
if Workspace.CurrentCamera then
	Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	updateScale()
end

local toastLabel = Instance.new("TextLabel")
toastLabel.Name = "ToastBanner"
toastLabel.AnchorPoint = Vector2.new(0.5, 0)
toastLabel.Position = UDim2.new(0.5, 0, 0, 12)
toastLabel.Size = UDim2.fromOffset(380, 38)
toastLabel.BackgroundColor3 = UIStyle.Colors.PanelHeader
toastLabel.Font = Enum.Font.GothamBlack
toastLabel.TextSize = 16
toastLabel.TextColor3 = UIStyle.Colors.TextGold
toastLabel.Text = ""
toastLabel.Visible = false
toastLabel.ZIndex = 60
toastLabel.Parent = screenGui
UIStyle.addCorner(toastLabel, 12)
UIStyle.addStroke(toastLabel, UIStyle.Colors.GoldTop, 2)
UIStyle.addTextStroke(toastLabel, 1.6)

local toastToken = 0
local function showToast(msg: string, tone: string?)
	toastToken += 1
	local myToken = toastToken
	toastLabel.Text = msg
	toastLabel.TextColor3 = if tone == "Red"
		then Color3.fromRGB(255, 118, 118)
		elseif tone == "Green" then UIStyle.Colors.TextCash
		else UIStyle.Colors.TextGold
	toastLabel.Visible = true
	task.delay(2.3, function()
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

local function invokeShop(category: string, itemId: string): boolean
	if busyAction then
		return false
	end
	busyAction = true
	local ok, success, message = pcall(function()
		return Remotes.ShopAction:InvokeServer(category, itemId)
	end)
	busyAction = false
	if ok and type(message) == "string" and message ~= "" then
		showToast(message, if success then "Green" else "Red")
	end
	return ok and success == true
end

local refreshAll: () -> () = function() end
local setModal: (name: string?) -> () = function() end

-- 1. HANGAR HUB SCREEN
local hangarRoot = Instance.new("Frame")
hangarRoot.Name = "HangarScreen"
hangarRoot.Size = UDim2.fromScale(1, 1)
hangarRoot.BackgroundTransparency = 1
hangarRoot.Parent = screenGui

local topLeftBox = Instance.new("Frame")
topLeftBox.Name = "UnitHeader"
topLeftBox.Position = UDim2.fromOffset(22, 14)
topLeftBox.Size = UDim2.fromOffset(320, 118)
topLeftBox.BackgroundTransparency = 1
topLeftBox.Parent = hangarRoot

local hangarViewBtn = Instance.new("TextButton")
hangarViewBtn.Name = "ViewModeBtn"
hangarViewBtn.Position = UDim2.fromOffset(0, 0)
hangarViewBtn.Size = UDim2.fromOffset(146, 28)
hangarViewBtn.BackgroundColor3 = UIStyle.Colors.CardDark
hangarViewBtn.BackgroundTransparency = 0.15
hangarViewBtn.Font = Enum.Font.GothamBlack
hangarViewBtn.TextSize = 12
hangarViewBtn.TextColor3 = UIStyle.Colors.TextMuted
hangarViewBtn.Text = "CAMERA: 1ST PERSON"
hangarViewBtn.Parent = topLeftBox
UIStyle.addCorner(hangarViewBtn, 8)
UIStyle.addStroke(hangarViewBtn, UIStyle.Colors.StrokeDark, 1.8)

hangarViewBtn.Activated:Connect(function()
	local cur = tostring(player:GetAttribute("CameraView") or "FirstPerson")
	local nextMode = if cur == "FirstPerson" then "ThirdPerson" else "FirstPerson"
	player:SetAttribute("CameraView", nextMode)
end)

local unitNameLabel = Instance.new("TextLabel")
unitNameLabel.Position = UDim2.fromOffset(0, 32)
unitNameLabel.Size = UDim2.fromOffset(320, 36)
unitNameLabel.BackgroundTransparency = 1
unitNameLabel.Font = Enum.Font.GothamBlack
unitNameLabel.TextSize = 32
unitNameLabel.TextXAlignment = Enum.TextXAlignment.Left
unitNameLabel.TextColor3 = UIStyle.Colors.TextWhite
unitNameLabel.Text = "RANGER"
unitNameLabel.Parent = topLeftBox
UIStyle.addTextStroke(unitNameLabel, 2.2)

local unitRarityLabel = Instance.new("TextLabel")
unitRarityLabel.Position = UDim2.fromOffset(0, 68)
unitRarityLabel.Size = UDim2.fromOffset(320, 20)
unitRarityLabel.BackgroundTransparency = 1
unitRarityLabel.Font = Enum.Font.GothamBlack
unitRarityLabel.TextSize = 14
unitRarityLabel.TextXAlignment = Enum.TextXAlignment.Left
unitRarityLabel.TextColor3 = UIStyle.Colors.TextMuted
unitRarityLabel.Text = "COMMON  -  CASH x1.0"
unitRarityLabel.Parent = topLeftBox
UIStyle.addTextStroke(unitRarityLabel, 1.5)

local xpTextLabel = Instance.new("TextLabel")
xpTextLabel.Position = UDim2.fromOffset(0, 89)
xpTextLabel.Size = UDim2.fromOffset(220, 16)
xpTextLabel.BackgroundTransparency = 1
xpTextLabel.Font = Enum.Font.GothamBold
xpTextLabel.TextSize = 12
xpTextLabel.TextXAlignment = Enum.TextXAlignment.Left
xpTextLabel.TextColor3 = Color3.fromRGB(214, 224, 240)
xpTextLabel.Text = "LV. 1  -  0 / 150 XP"
xpTextLabel.Parent = topLeftBox
UIStyle.addTextStroke(xpTextLabel, 1.3)

local xpBarBg = Instance.new("Frame")
xpBarBg.Position = UDim2.fromOffset(0, 108)
xpBarBg.Size = UDim2.fromOffset(186, 7)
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

local topRightPanel = Instance.new("Frame")
topRightPanel.Name = "UpgradePanel"
topRightPanel.AnchorPoint = Vector2.new(1, 0)
topRightPanel.Position = UDim2.new(1, -20, 0, 14)
topRightPanel.Size = UDim2.fromOffset(274, 276)
topRightPanel.BackgroundTransparency = 1
topRightPanel.Parent = hangarRoot

local cashPill = Instance.new("Frame")
cashPill.Name = "CashPill"
cashPill.Size = UDim2.new(1, 0, 0, 44)
cashPill.BackgroundColor3 = UIStyle.Colors.CardDark
cashPill.BackgroundTransparency = 0.08
cashPill.Parent = topRightPanel
UIStyle.addCorner(cashPill, 14)
UIStyle.addStroke(cashPill, UIStyle.Colors.StrokeDark, 2.2)

UIStyle.makeCashIcon(cashPill, 28, UDim2.new(0, 12, 0.5, 0))

local hangarCashText = Instance.new("TextLabel")
hangarCashText.Position = UDim2.fromOffset(48, 0)
hangarCashText.Size = UDim2.new(1, -94, 1, 0)
hangarCashText.BackgroundTransparency = 1
hangarCashText.Font = Enum.Font.GothamBlack
hangarCashText.TextSize = 21
hangarCashText.TextXAlignment = Enum.TextXAlignment.Left
hangarCashText.TextColor3 = UIStyle.Colors.TextCash
hangarCashText.Text = "$250"
hangarCashText.Parent = cashPill
UIStyle.addTextStroke(hangarCashText, 1.8)

local addCashBtn = Instance.new("TextButton")
addCashBtn.Name = "AddCashBtn"
addCashBtn.AnchorPoint = Vector2.new(1, 0.5)
addCashBtn.Position = UDim2.new(1, -8, 0.5, 0)
addCashBtn.Size = UDim2.fromOffset(30, 30)
addCashBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
addCashBtn.Font = Enum.Font.GothamBlack
addCashBtn.TextSize = 20
addCashBtn.TextColor3 = Color3.new(1, 1, 1)
addCashBtn.Text = "+"
addCashBtn.Parent = cashPill
UIStyle.addCorner(addCashBtn, 15)
UIStyle.addStroke(addCashBtn, UIStyle.Colors.StrokeDark, 1.8)
UIStyle.addTextStroke(addCashBtn, 1.5)

addCashBtn.Activated:Connect(function()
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
	row.Position = UDim2.fromOffset(0, 52 + (idx - 1) * 54)
	row.Size = UDim2.new(1, 0, 0, 48)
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
	nameLbl.Position = UDim2.fromOffset(44, 6)
	nameLbl.Size = UDim2.fromOffset(105, 16)
	nameLbl.BackgroundTransparency = 1
	nameLbl.Font = Enum.Font.GothamBlack
	nameLbl.TextSize = 12
	nameLbl.TextXAlignment = Enum.TextXAlignment.Left
	nameLbl.TextColor3 = UIStyle.Colors.TextWhite
	nameLbl.Text = track.Name
	nameLbl.Parent = row
	UIStyle.addTextStroke(nameLbl, 1.3)

	local fracLbl = Instance.new("TextLabel")
	fracLbl.Position = UDim2.fromOffset(146, 6)
	fracLbl.Size = UDim2.fromOffset(36, 16)
	fracLbl.BackgroundTransparency = 1
	fracLbl.Font = Enum.Font.GothamBold
	fracLbl.TextSize = 12
	fracLbl.TextXAlignment = Enum.TextXAlignment.Right
	fracLbl.TextColor3 = UIStyle.Colors.TextMuted
	fracLbl.Text = "1/5"
	fracLbl.Parent = row

	local barBg = Instance.new("Frame")
	barBg.Position = UDim2.fromOffset(44, 28)
	barBg.Size = UDim2.fromOffset(138, 9)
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
	buyBtn.Position = UDim2.new(1, -8, 0.5, 0)
	buyBtn.Size = UDim2.fromOffset(74, 34)
	buyBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
	buyBtn.Font = Enum.Font.GothamBlack
	buyBtn.TextSize = 13
	buyBtn.TextColor3 = Color3.new(1, 1, 1)
	buyBtn.Text = "$150"
	buyBtn.Parent = row
	UIStyle.addCorner(buyBtn, 9)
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

local hotspotContainer = Instance.new("Frame")
hotspotContainer.Name = "CarHotspots"
hotspotContainer.Size = UDim2.fromScale(1, 1)
hotspotContainer.BackgroundTransparency = 1
hotspotContainer.Parent = hangarRoot

local hotspotSpecs = {
	{ TrackId = "BlasterPower", Pos = UDim2.fromScale(0.41, 0.43), Label = "DMG", Color = Color3.fromRGB(242, 92, 84) },
	{ TrackId = "DefenderArmor", Pos = UDim2.fromScale(0.51, 0.58), Label = "HP", Color = Color3.fromRGB(56, 182, 255) },
	{ TrackId = "TurboEngine", Pos = UDim2.fromScale(0.59, 0.65), Label = "SPD", Color = Color3.fromRGB(116, 228, 104) },
}
for _, hs in hotspotSpecs do
	local pin = Instance.new("TextButton")
	pin.Name = "Hotspot_" .. hs.TrackId
	pin.AnchorPoint = Vector2.new(0.5, 0.5)
	pin.Position = hs.Pos
	pin.Size = UDim2.fromOffset(44, 44)
	pin.BackgroundColor3 = UIStyle.Colors.CardDark
	pin.BackgroundTransparency = 0.12
	pin.Font = Enum.Font.GothamBlack
	pin.TextSize = 12
	pin.TextColor3 = hs.Color
	pin.Text = hs.Label
	pin.Parent = hotspotContainer
	UIStyle.addCorner(pin, 22)
	UIStyle.addStroke(pin, hs.Color, 2.6)
	UIStyle.addTextStroke(pin, 1.3)

	pin.Activated:Connect(function()
		invokeShop("Upgrade", hs.TrackId)
	end)
end

local bottomDock = Instance.new("Frame")
bottomDock.Name = "NavDock"
bottomDock.AnchorPoint = Vector2.new(0, 1)
bottomDock.Position = UDim2.new(0, 20, 1, -18)
bottomDock.Size = UDim2.fromOffset(282, 74)
bottomDock.BackgroundColor3 = UIStyle.Colors.PanelHeader
bottomDock.BackgroundTransparency = 0.06
bottomDock.Parent = hangarRoot
UIStyle.addCorner(bottomDock, 16)
UIStyle.addStroke(bottomDock, UIStyle.Colors.StrokeDark, 2.5)
UIStyle.addGradient(bottomDock, Color3.fromRGB(52, 64, 88), Color3.fromRGB(30, 38, 54), 90)

local function makeDockButton(index: number, titleText: string, iconColor: Color3, iconTag: string, onClick: () -> ()): (TextButton, TextLabel)
	local btn = Instance.new("TextButton")
	btn.Name = titleText .. "DockBtn"
	btn.Position = UDim2.fromOffset(6 + (index - 1) * 91, 6)
	btn.Size = UDim2.fromOffset(88, 62)
	btn.BackgroundTransparency = 1
	btn.Text = ""
	btn.Parent = bottomDock

	local iconBox = Instance.new("Frame")
	iconBox.AnchorPoint = Vector2.new(0.5, 0)
	iconBox.Position = UDim2.new(0.5, 0, 0, 4)
	iconBox.Size = UDim2.fromOffset(34, 30)
	iconBox.BackgroundColor3 = iconColor
	iconBox.Parent = btn
	UIStyle.addCorner(iconBox, 8)
	UIStyle.addStroke(iconBox, UIStyle.Colors.StrokeDark, 1.8)

	local iconTxt = Instance.new("TextLabel")
	iconTxt.Size = UDim2.fromScale(1, 1)
	iconTxt.BackgroundTransparency = 1
	iconTxt.Font = Enum.Font.GothamBlack
	iconTxt.TextSize = 13
	iconTxt.TextColor3 = Color3.new(1, 1, 1)
	iconTxt.Text = iconTag
	iconTxt.Parent = iconBox
	UIStyle.addTextStroke(iconTxt, 1.4)

	local lbl = Instance.new("TextLabel")
	lbl.AnchorPoint = Vector2.new(0.5, 1)
	lbl.Position = UDim2.new(0.5, 0, 1, -3)
	lbl.Size = UDim2.new(1, 0, 0, 18)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.TextSize = 13
	lbl.TextColor3 = UIStyle.Colors.TextWhite
	lbl.Text = titleText
	lbl.Parent = btn
	UIStyle.addTextStroke(lbl, 1.4)

	local badge = Instance.new("TextLabel")
	badge.Name = "NotifBadge"
	badge.AnchorPoint = Vector2.new(1, 0)
	badge.Position = UDim2.new(1, -6, 0, 0)
	badge.Size = UDim2.fromOffset(22, 22)
	badge.BackgroundColor3 = UIStyle.Colors.RedClose
	badge.Font = Enum.Font.GothamBlack
	badge.TextSize = 12
	badge.TextColor3 = Color3.new(1, 1, 1)
	badge.Text = "1"
	badge.Visible = false
	badge.Parent = btn
	UIStyle.addCorner(badge, 11)
	UIStyle.addStroke(badge, UIStyle.Colors.StrokeDark, 1.6)

	btn.Activated:Connect(onClick)
	return btn, badge
end

makeDockButton(1, "Inventory", Color3.fromRGB(84, 198, 72), "CAR", function()
	setModal("Loadout")
end)
makeDockButton(2, "Shop", Color3.fromRGB(238, 86, 78), "R$", function()
	setModal("Shop")
end)
local _, rewardsBadge = makeDockButton(3, "Rewards", Color3.fromRGB(92, 162, 248), "BOX", function()
	setModal("Rewards")
end)

local freeGiftBtn = Instance.new("TextButton")
freeGiftBtn.Name = "FreeGiftBtn"
freeGiftBtn.AnchorPoint = Vector2.new(0, 1)
freeGiftBtn.Position = UDim2.new(0, 312, 1, -18)
freeGiftBtn.Size = UDim2.fromOffset(82, 74)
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
fgLine1.TextSize = 21
fgLine1.TextColor3 = Color3.new(1, 1, 1)
fgLine1.Text = "FREE"
fgLine1.Parent = freeGiftBtn
UIStyle.addTextStroke(fgLine1, 1.8)

local fgLine2 = Instance.new("TextLabel")
fgLine2.Position = UDim2.fromOffset(0, 38)
fgLine2.Size = UDim2.new(1, 0, 0, 22)
fgLine2.BackgroundTransparency = 1
fgLine2.Font = Enum.Font.GothamBlack
fgLine2.TextSize = 16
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

local cityPassBtn = Instance.new("TextButton")
cityPassBtn.Name = "CityPassBtn"
cityPassBtn.AnchorPoint = Vector2.new(0, 1)
cityPassBtn.Position = UDim2.new(0, 404, 1, -18)
cityPassBtn.Size = UDim2.fromOffset(186, 74)
cityPassBtn.BackgroundColor3 = Color3.fromRGB(48, 128, 236)
cityPassBtn.Text = ""
cityPassBtn.Parent = hangarRoot
UIStyle.addCorner(cityPassBtn, 16)
UIStyle.addStroke(cityPassBtn, UIStyle.Colors.StrokeDark, 2.5)
UIStyle.addGradient(cityPassBtn, Color3.fromRGB(78, 168, 255), Color3.fromRGB(36, 98, 212), 90)

local cpHeader = Instance.new("TextLabel")
cpHeader.Position = UDim2.fromOffset(14, 9)
cpHeader.Size = UDim2.new(1, -28, 0, 16)
cpHeader.BackgroundTransparency = 1
cpHeader.Font = Enum.Font.GothamBlack
cpHeader.TextSize = 12
cpHeader.TextXAlignment = Enum.TextXAlignment.Left
cpHeader.TextColor3 = Color3.fromRGB(224, 244, 255)
cpHeader.Text = "CITY DEFENSE PASS"
cpHeader.Parent = cityPassBtn
UIStyle.addTextStroke(cpHeader, 1.3)

local cpTierLabel = Instance.new("TextLabel")
cpTierLabel.Position = UDim2.fromOffset(14, 26)
cpTierLabel.Size = UDim2.new(1, -28, 0, 22)
cpTierLabel.BackgroundTransparency = 1
cpTierLabel.Font = Enum.Font.GothamBlack
cpTierLabel.TextSize = 17
cpTierLabel.TextXAlignment = Enum.TextXAlignment.Left
cpTierLabel.TextColor3 = Color3.new(1, 1, 1)
cpTierLabel.Text = "STAGE 1 / 10"
cpTierLabel.Parent = cityPassBtn
UIStyle.addTextStroke(cpTierLabel, 1.6)

local cpBarBg = Instance.new("Frame")
cpBarBg.Position = UDim2.fromOffset(14, 53)
cpBarBg.Size = UDim2.new(1, -28, 0, 9)
cpBarBg.BackgroundColor3 = UIStyle.Colors.CardDark
cpBarBg.Parent = cityPassBtn
UIStyle.addCorner(cpBarBg, 4)

local cpBarFill = Instance.new("Frame")
cpBarFill.Size = UDim2.fromScale(0.1, 1)
cpBarFill.BackgroundColor3 = UIStyle.Colors.GoldTop
cpBarFill.BorderSizePixel = 0
cpBarFill.Parent = cpBarBg
UIStyle.addCorner(cpBarFill, 4)

cityPassBtn.Activated:Connect(function()
	setModal("Rewards")
end)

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
playSubtitle.Position = UDim2.fromOffset(0, 46)
playSubtitle.Size = UDim2.new(1, 0, 0, 18)
playSubtitle.BackgroundTransparency = 1
playSubtitle.Font = Enum.Font.GothamBlack
playSubtitle.TextSize = 12
playSubtitle.TextColor3 = Color3.fromRGB(36, 28, 12)
playSubtitle.Text = "STAGE 1 - GRAND AVE"
playSubtitle.Parent = playBtn

playBtn.Activated:Connect(function()
	setModal(nil)
	player:SetAttribute("PreviewVehicle", nil)
	player:SetAttribute("PreviewWeapon", nil)
	Remotes.StageAction:FireServer("Deploy", profile.CurrentStage or 1)
end)

-- 2. CLEAN IN-GAME CITY STAGE HUD
local cityRoot = Instance.new("Frame")
cityRoot.Name = "CityCombatHUD"
cityRoot.Size = UDim2.fromScale(1, 1)
cityRoot.BackgroundTransparency = 1
cityRoot.Visible = false
cityRoot.Parent = screenGui

local stageBanner = Instance.new("Frame")
stageBanner.Name = "StageBanner"
stageBanner.AnchorPoint = Vector2.new(0.5, 0)
stageBanner.Position = UDim2.new(0.5, 0, 0, 12)
stageBanner.Size = UDim2.fromOffset(360, 52)
stageBanner.BackgroundColor3 = UIStyle.Colors.PanelHeader
stageBanner.BackgroundTransparency = 0.08
stageBanner.Parent = cityRoot
UIStyle.addCorner(stageBanner, 14)
UIStyle.addStroke(stageBanner, UIStyle.Colors.StrokeDark, 2.4)

local stageTitleLbl = Instance.new("TextLabel")
stageTitleLbl.Position = UDim2.fromOffset(16, 6)
stageTitleLbl.Size = UDim2.new(1, -32, 0, 22)
stageTitleLbl.BackgroundTransparency = 1
stageTitleLbl.Font = Enum.Font.GothamBlack
stageTitleLbl.TextSize = 16
stageTitleLbl.TextColor3 = UIStyle.Colors.TextWhite
stageTitleLbl.Text = "STAGE 1  -  4 ALIENS LEFT"
stageTitleLbl.Parent = stageBanner
UIStyle.addTextStroke(stageTitleLbl, 1.6)

local stageBarBg = Instance.new("Frame")
stageBarBg.Position = UDim2.fromOffset(16, 32)
stageBarBg.Size = UDim2.new(1, -32, 0, 11)
stageBarBg.BackgroundColor3 = UIStyle.Colors.TickEmpty
stageBarBg.Parent = stageBanner
UIStyle.addCorner(stageBarBg, 6)

local stageBarFill = Instance.new("Frame")
stageBarFill.Size = UDim2.fromScale(1, 1)
stageBarFill.BackgroundColor3 = UIStyle.Colors.GoldTop
stageBarFill.BorderSizePixel = 0
stageBarFill.Parent = stageBarBg
UIStyle.addCorner(stageBarFill, 6)

local cityStatus = Instance.new("Frame")
cityStatus.Name = "CityStatus"
cityStatus.Position = UDim2.fromOffset(18, 12)
cityStatus.Size = UDim2.fromOffset(210, 62)
cityStatus.BackgroundColor3 = UIStyle.Colors.CardDark
cityStatus.BackgroundTransparency = 0.10
cityStatus.Parent = cityRoot
UIStyle.addCorner(cityStatus, 14)
UIStyle.addStroke(cityStatus, UIStyle.Colors.StrokeDark, 2.2)

UIStyle.makeCashIcon(cityStatus, 24, UDim2.fromOffset(12, 20))

local cityCashLbl = Instance.new("TextLabel")
cityCashLbl.Position = UDim2.fromOffset(42, 6)
cityCashLbl.Size = UDim2.new(1, -50, 0, 24)
cityCashLbl.BackgroundTransparency = 1
cityCashLbl.Font = Enum.Font.GothamBlack
cityCashLbl.TextSize = 18
cityCashLbl.TextXAlignment = Enum.TextXAlignment.Left
cityCashLbl.TextColor3 = UIStyle.Colors.TextCash
cityCashLbl.Text = "$250"
cityCashLbl.Parent = cityStatus
UIStyle.addTextStroke(cityCashLbl, 1.6)

local hpBarBg = Instance.new("Frame")
hpBarBg.Position = UDim2.fromOffset(12, 38)
hpBarBg.Size = UDim2.new(1, -24, 0, 14)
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
hpTextLbl.Text = "110 / 110 HP"
hpTextLbl.Parent = hpBarBg
UIStyle.addTextStroke(hpTextLbl, 1.2)

local cityViewBtn = Instance.new("TextButton")
cityViewBtn.Name = "CityViewBtn"
cityViewBtn.AnchorPoint = Vector2.new(1, 0)
cityViewBtn.Position = UDim2.new(1, -18, 0, 12)
cityViewBtn.Size = UDim2.fromOffset(146, 40)
cityViewBtn.BackgroundColor3 = UIStyle.Colors.CardDark
cityViewBtn.BackgroundTransparency = 0.12
cityViewBtn.Font = Enum.Font.GothamBlack
cityViewBtn.TextSize = 13
cityViewBtn.TextColor3 = UIStyle.Colors.TextWhite
cityViewBtn.Text = "VIEW: 1ST [TAB]"
cityViewBtn.Parent = cityRoot
UIStyle.addCorner(cityViewBtn, 12)
UIStyle.addStroke(cityViewBtn, UIStyle.Colors.StrokeDark, 2.0)
UIStyle.addTextStroke(cityViewBtn, 1.4)

cityViewBtn.Activated:Connect(function()
	local cur = tostring(player:GetAttribute("CameraView") or "FirstPerson")
	player:SetAttribute("CameraView", if cur == "FirstPerson" then "ThirdPerson" else "FirstPerson")
end)

local returnGarageBtn = Instance.new("TextButton")
returnGarageBtn.Name = "ReturnGarageBtn"
returnGarageBtn.AnchorPoint = Vector2.new(0, 1)
returnGarageBtn.Position = UDim2.new(0, 18, 1, -18)
returnGarageBtn.Size = UDim2.fromOffset(132, 48)
returnGarageBtn.BackgroundColor3 = UIStyle.Colors.PanelHeader
returnGarageBtn.Font = Enum.Font.GothamBlack
returnGarageBtn.TextSize = 15
returnGarageBtn.TextColor3 = UIStyle.Colors.TextGold
returnGarageBtn.Text = "GARAGE"
returnGarageBtn.Parent = cityRoot
UIStyle.addCorner(returnGarageBtn, 14)
UIStyle.addStroke(returnGarageBtn, UIStyle.Colors.StrokeDark, 2.2)
UIStyle.addTextStroke(returnGarageBtn, 1.6)

returnGarageBtn.Activated:Connect(function()
	setModal(nil)
	Remotes.StageAction:FireServer("ReturnHangar")
end)

local summonCarBtn = Instance.new("TextButton")
summonCarBtn.Name = "SummonCarBtn"
summonCarBtn.AnchorPoint = Vector2.new(0, 1)
summonCarBtn.Position = UDim2.new(0, 160, 1, -18)
summonCarBtn.Size = UDim2.fromOffset(146, 48)
summonCarBtn.BackgroundColor3 = UIStyle.Colors.BlueTop
summonCarBtn.Font = Enum.Font.GothamBlack
summonCarBtn.TextSize = 15
summonCarBtn.TextColor3 = Color3.new(1, 1, 1)
summonCarBtn.Text = "CAR [C]"
summonCarBtn.Parent = cityRoot
UIStyle.addCorner(summonCarBtn, 14)
UIStyle.addStroke(summonCarBtn, UIStyle.Colors.StrokeDark, 2.2)
UIStyle.addGradient(summonCarBtn, UIStyle.Colors.BlueTop, UIStyle.Colors.BlueBottom, 90)
UIStyle.addTextStroke(summonCarBtn, 1.6)

summonCarBtn.Activated:Connect(function()
	Remotes.VehicleAction:FireServer("ToggleVehicle")
end)

-- 3. NON-BLOCKING INTERACTIVE SPOTLIGHT GUIDANCE
local tutorialCallout = Instance.new("Frame")
tutorialCallout.Name = "TutorialCallout"
tutorialCallout.Size = UDim2.fromOffset(196, 42)
tutorialCallout.BackgroundColor3 = UIStyle.Colors.GoldTop
tutorialCallout.Visible = false
tutorialCallout.ZIndex = 45
tutorialCallout.Parent = screenGui
UIStyle.addCorner(tutorialCallout, 12)
UIStyle.addStroke(tutorialCallout, UIStyle.Colors.StrokeDark, 2.4)

local tutorialText = Instance.new("TextLabel")
tutorialText.Size = UDim2.fromScale(1, 1)
tutorialText.BackgroundTransparency = 1
tutorialText.Font = Enum.Font.GothamBlack
tutorialText.TextSize = 15
tutorialText.TextColor3 = Color3.fromRGB(26, 22, 12)
tutorialText.Text = "TAP PLAY!"
tutorialText.ZIndex = 46
tutorialText.Parent = tutorialCallout

local playPulseStroke = Instance.new("UIStroke")
playPulseStroke.Color = Color3.fromRGB(255, 255, 255)
playPulseStroke.Thickness = 3.5
playPulseStroke.Enabled = false
playPulseStroke.Parent = playBtn

-- 4. MODAL SYSTEM
local modalBackdrop = Instance.new("TextButton")
modalBackdrop.Name = "ModalBackdrop"
modalBackdrop.Size = UDim2.fromScale(1, 1)
modalBackdrop.BackgroundColor3 = Color3.fromRGB(10, 14, 22)
modalBackdrop.BackgroundTransparency = 0.35
modalBackdrop.AutoButtonColor = false
modalBackdrop.Text = ""
modalBackdrop.Visible = false
modalBackdrop.ZIndex = 20
modalBackdrop.Parent = screenGui

modalBackdrop.Activated:Connect(function()
	if activeModal ~= "StageResult" then
		setModal(nil)
	end
end)

local modalHost = Instance.new("Frame")
modalHost.Name = "ModalHost"
modalHost.AnchorPoint = Vector2.new(0.5, 0.5)
modalHost.Position = UDim2.fromScale(0.5, 0.5)
modalHost.Size = UDim2.fromOffset(820, 470)
modalHost.BackgroundTransparency = 1
modalHost.Visible = false
modalHost.ZIndex = 22
modalHost.Parent = screenGui

local function clearModalHost()
	for _, c in modalHost:GetChildren() do
		c:Destroy()
	end
end

local function makeOuterPanel(width: number, height: number, headerTitle: string, showCashHeader: boolean): Frame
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
	header.Size = UDim2.new(1, 0, 0, 58)
	header.BackgroundColor3 = UIStyle.Colors.PanelHeader
	header.ZIndex = 23
	header.Parent = panel
	UIStyle.addCorner(header, 18)

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Position = UDim2.fromOffset(24, 0)
	titleLbl.Size = UDim2.new(0.6, 0, 1, 0)
	titleLbl.BackgroundTransparency = 1
	titleLbl.Font = Enum.Font.GothamBlack
	titleLbl.TextSize = 28
	titleLbl.TextXAlignment = Enum.TextXAlignment.Left
	titleLbl.TextColor3 = UIStyle.Colors.TextGold
	titleLbl.Text = headerTitle
	titleLbl.ZIndex = 24
	titleLbl.Parent = header
	UIStyle.addTextStroke(titleLbl, 2.2)

	if showCashHeader then
		local hCash = Instance.new("Frame")
		hCash.AnchorPoint = Vector2.new(1, 0.5)
		hCash.Position = UDim2.new(1, -56, 0.5, 0)
		hCash.Size = UDim2.fromOffset(170, 38)
		hCash.BackgroundColor3 = UIStyle.Colors.CardDark
		hCash.ZIndex = 24
		hCash.Parent = header
		UIStyle.addCorner(hCash, 19)
		UIStyle.addStroke(hCash, UIStyle.Colors.StrokeDark, 1.8)
		UIStyle.makeCashIcon(hCash, 22, UDim2.new(0, 10, 0.5, 0)).ZIndex = 25

		local hcText = Instance.new("TextLabel")
		hcText.Position = UDim2.fromOffset(38, 0)
		hcText.Size = UDim2.new(1, -44, 1, 0)
		hcText.BackgroundTransparency = 1
		hcText.Font = Enum.Font.GothamBlack
		hcText.TextSize = 18
		hcText.TextXAlignment = Enum.TextXAlignment.Left
		hcText.TextColor3 = UIStyle.Colors.TextCash
		hcText.Text = "$" .. UIStyle.formatComma(profile.Coins or 0)
		hcText.ZIndex = 25
		hcText.Parent = hCash
		UIStyle.addTextStroke(hcText, 1.5)
	end

	UIStyle.makeCloseButton(panel, function()
		setModal(nil)
	end)
	return panel
end

local function renderLoadoutModal()
	clearModalHost()
	local panel = makeOuterPanel(850, 470, "INVENTORY & LOADOUT", true)

	for i, tabInfo in {
		{ Id = "Vehicles", Label = "VEHICLES (4)" },
		{ Id = "Weapons", Label = "BLASTERS (4)" },
	} do
		local isSel = (activeLoadoutTab == tabInfo.Id)
		local tBtn = Instance.new("TextButton")
		tBtn.Position = UDim2.fromOffset(24 + (i - 1) * 184, 68)
		tBtn.Size = UDim2.fromOffset(174, 38)
		tBtn.BackgroundColor3 = if isSel then UIStyle.Colors.GoldTop else UIStyle.Colors.PanelInner
		tBtn.Font = Enum.Font.GothamBlack
		tBtn.TextSize = 15
		tBtn.TextColor3 = if isSel then Color3.fromRGB(28, 22, 10) else UIStyle.Colors.TextWhite
		tBtn.Text = tabInfo.Label
		tBtn.ZIndex = 24
		tBtn.Parent = panel
		UIStyle.addCorner(tBtn, 10)
		UIStyle.addStroke(tBtn, UIStyle.Colors.StrokeDark, 2.0)

		tBtn.Activated:Connect(function()
			activeLoadoutTab = tabInfo.Id :: any
			renderLoadoutModal()
		end)
	end

	local isVehicles = (activeLoadoutTab == "Vehicles")
	local list: { any } = if isVehicles then Config.Vehicles else Config.Weapons
	local equippedId = if isVehicles then profile.EquippedVehicle else profile.EquippedWeapon
	local equippedDef: any = if isVehicles then Config.getVehicle(equippedId) else Config.getWeapon(equippedId)
	local baseStats = if equippedDef then equippedDef.Stats else { Armor = 5, Power = 5, FireRate = 5, Speed = 5 }

	for idx, item in list do
		local card = Instance.new("Frame")
		card.Position = UDim2.fromOffset(22 + (idx - 1) * 204, 116)
		card.Size = UDim2.fromOffset(194, 336)
		card.BackgroundColor3 = UIStyle.Colors.PanelInner
		card.ZIndex = 23
		card.Parent = panel
		UIStyle.addCorner(card, 14)
		local isEq = (item.Id == equippedId)
		UIStyle.addStroke(card, if isEq then UIStyle.Colors.GoldTop else UIStyle.Colors.StrokeDark, if isEq then 2.8 else 2.2)

		local cTitle = Instance.new("TextLabel")
		cTitle.Position = UDim2.fromOffset(8, 8)
		cTitle.Size = UDim2.new(1, -16, 0, 24)
		cTitle.BackgroundTransparency = 1
		cTitle.Font = Enum.Font.GothamBlack
		cTitle.TextSize = 20
		cTitle.TextColor3 = UIStyle.Colors.TextWhite
		cTitle.Text = item.Name
		cTitle.ZIndex = 24
		cTitle.Parent = card
		UIStyle.addTextStroke(cTitle, 1.8)

		local vpBox = Instance.new("Frame")
		vpBox.Position = UDim2.fromOffset(10, 36)
		vpBox.Size = UDim2.new(1, -20, 0, 122)
		vpBox.BackgroundColor3 = Config.RarityColors[item.Rarity] or Color3.fromRGB(90, 110, 140)
		vpBox.ZIndex = 24
		vpBox.Parent = card
		UIStyle.addCorner(vpBox, 10)
		UIStyle.addStroke(vpBox, UIStyle.Colors.StrokeDark, 1.8)
		UIStyle.addGradient(vpBox, Color3.fromRGB(255, 255, 255), Color3.fromRGB(90, 95, 115), 90)

		local rarLbl = Instance.new("TextLabel")
		rarLbl.Position = UDim2.fromOffset(8, 4)
		rarLbl.Size = UDim2.fromOffset(84, 18)
		rarLbl.BackgroundTransparency = 1
		rarLbl.Font = Enum.Font.GothamBlack
		rarLbl.TextSize = 12
		rarLbl.TextXAlignment = Enum.TextXAlignment.Left
		rarLbl.TextColor3 = Color3.new(1, 1, 1)
		rarLbl.Text = item.Rarity
		rarLbl.ZIndex = 26
		rarLbl.Parent = vpBox
		UIStyle.addTextStroke(rarLbl, 1.4)

		if isVehicles then
			local multPill = Instance.new("TextLabel")
			multPill.AnchorPoint = Vector2.new(1, 0)
			multPill.Position = UDim2.new(1, -6, 0, 4)
			multPill.Size = UDim2.fromOffset(72, 18)
			multPill.BackgroundColor3 = UIStyle.Colors.CardDark
			multPill.Font = Enum.Font.GothamBlack
			multPill.TextSize = 11
			multPill.TextColor3 = UIStyle.Colors.TextGold
			multPill.Text = string.format("x%.1f Cash", item.CashMultiplier)
			multPill.ZIndex = 26
			multPill.Parent = vpBox
			UIStyle.addCorner(multPill, 9)
		end

		local vp = Instance.new("ViewportFrame")
		vp.Size = UDim2.fromScale(1, 1)
		vp.BackgroundTransparency = 1
		vp.ZIndex = 25
		vp.Parent = vpBox
		UIStyle.populateViewport(vp, if isVehicles then "Vehicle" else "Weapon", item.Id)

		local prevBtn = Instance.new("TextButton")
		prevBtn.AnchorPoint = Vector2.new(0.5, 1)
		prevBtn.Position = UDim2.new(0.5, 0, 1, -6)
		prevBtn.Size = UDim2.fromOffset(86, 22)
		prevBtn.BackgroundColor3 = UIStyle.Colors.CardDark
		prevBtn.Font = Enum.Font.GothamBlack
		prevBtn.TextSize = 11
		prevBtn.TextColor3 = UIStyle.Colors.TextGold
		prevBtn.Text = "PREVIEW"
		prevBtn.ZIndex = 26
		prevBtn.Parent = vpBox
		UIStyle.addCorner(prevBtn, 11)
		UIStyle.addStroke(prevBtn, UIStyle.Colors.GoldTop, 1.4)

		prevBtn.Activated:Connect(function()
			if isVehicles then
				player:SetAttribute("PreviewVehicle", item.Id)
			else
				player:SetAttribute("PreviewWeapon", item.Id)
			end
			showToast("Previewing " .. item.Name .. " in Hangar!", "Gold")
		end)

		local statSpecs = {
			{ Key = "Armor", Label = "HP", Color = Color3.fromRGB(56, 182, 255) },
			{ Key = "Power", Label = "DMG", Color = Color3.fromRGB(242, 92, 84) },
			{ Key = "FireRate", Label = "ROF", Color = Color3.fromRGB(255, 208, 68) },
			{ Key = "Speed", Label = "SPD", Color = Color3.fromRGB(116, 228, 104) },
		}
		for sIdx, st in statSpecs do
			local yPos = 166 + (sIdx - 1) * 24
			local sTag = Instance.new("TextLabel")
			sTag.Position = UDim2.fromOffset(10, yPos)
			sTag.Size = UDim2.fromOffset(32, 16)
			sTag.BackgroundTransparency = 1
			sTag.Font = Enum.Font.GothamBlack
			sTag.TextSize = 10
			sTag.TextXAlignment = Enum.TextXAlignment.Left
			sTag.TextColor3 = st.Color
			sTag.Text = st.Label
			sTag.ZIndex = 24
			sTag.Parent = card

			local baseVal = baseStats[st.Key] or 5
			local candVal = item.Stats[st.Key] or 5
			local barRow = UIStyle.makeSegmentedBar(
				card,
				UDim2.fromOffset(44, yPos + 2),
				UDim2.fromOffset(138, 12),
				if isEq then candVal else baseVal,
				if isEq then nil else candVal,
				st.Color
			)
			barRow.ZIndex = 24
			for _, seg in barRow:GetChildren() do
				if seg:IsA("Frame") then
					seg.ZIndex = 24
				end
			end
		end

		local ownedMap = if isVehicles then profile.OwnedVehicles else profile.OwnedWeapons
		local isOwned = ownedMap and ownedMap[item.Id] == true
		local actBtn = Instance.new("TextButton")
		actBtn.Position = UDim2.fromOffset(10, 272)
		actBtn.Size = UDim2.new(1, -20, 0, 50)
		actBtn.Font = Enum.Font.GothamBlack
		actBtn.TextSize = 16
		actBtn.ZIndex = 24
		actBtn.Parent = card
		UIStyle.addCorner(actBtn, 12)
		UIStyle.addStroke(actBtn, UIStyle.Colors.StrokeDark, 2.0)

		if isEq then
			actBtn.BackgroundColor3 = UIStyle.Colors.CardDark
			actBtn.TextColor3 = UIStyle.Colors.TextGold
			actBtn.Text = "EQUIPPED"
		elseif isOwned then
			actBtn.BackgroundColor3 = UIStyle.Colors.GoldTop
			actBtn.TextColor3 = Color3.fromRGB(28, 22, 10)
			actBtn.Text = "EQUIP"
		else
			actBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
			actBtn.TextColor3 = Color3.new(1, 1, 1)
			actBtn.Text = "$" .. UIStyle.formatComma(item.CostCoins)
			UIStyle.addTextStroke(actBtn, 1.6)
		end

		actBtn.Activated:Connect(function()
			if isEq then
				return
			end
			if invokeShop(if isVehicles then "Vehicle" else "Weapon", item.Id) then
				player:SetAttribute("PreviewVehicle", nil)
				player:SetAttribute("PreviewWeapon", nil)
				renderLoadoutModal()
			end
		end)
	end
end

local function renderShopModal()
	clearModalHost()
	local panel = makeOuterPanel(850, 470, "SHOP", true)

	local tabs = {
		{ Id = "Boxes", Label = "DEFENDER BOX", Tag = "BOX" },
		{ Id = "Premium", Label = "PREMIUM", Tag = "GODLY" },
		{ Id = "Cash", Label = "CASH", Tag = "$$$" },
	}
	for i, t in tabs do
		local isSel = (activeShopTab == t.Id)
		local tabBtn = Instance.new("TextButton")
		tabBtn.Position = UDim2.fromOffset(18, 72 + (i - 1) * 124)
		tabBtn.Size = UDim2.fromOffset(152, 112)
		tabBtn.BackgroundColor3 = if isSel then UIStyle.Colors.GoldTop else UIStyle.Colors.PanelInner
		tabBtn.Text = ""
		tabBtn.ZIndex = 24
		tabBtn.Parent = panel
		UIStyle.addCorner(tabBtn, 14)
		UIStyle.addStroke(tabBtn, if isSel then Color3.new(1, 1, 1) else UIStyle.Colors.StrokeDark, 2.4)

		if t.Id == "Boxes" then
			local cg = UIStyle.makeCrateGraphic(tabBtn, 58, UDim2.new(0.5, 0, 0, 42))
			cg.ZIndex = 25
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
			activeShopTab = t.Id :: any
			renderShopModal()
		end)
	end

	local content = Instance.new("Frame")
	content.Position = UDim2.fromOffset(184, 72)
	content.Size = UDim2.fromOffset(648, 378)
	content.BackgroundTransparency = 1
	content.ZIndex = 23
	content.Parent = panel

	if activeShopTab == "Boxes" then
		local topCard = Instance.new("Frame")
		topCard.Size = UDim2.new(1, 0, 0, 168)
		topCard.BackgroundColor3 = UIStyle.Colors.PanelInner
		topCard.ZIndex = 24
		topCard.Parent = content
		UIStyle.addCorner(topCard, 14)
		UIStyle.addStroke(topCard, UIStyle.Colors.StrokeDark, 2.2)

		UIStyle.makeCrateGraphic(topCard, 96, UDim2.fromOffset(72, 84)).ZIndex = 25

		local headline = Instance.new("TextLabel")
		headline.Position = UDim2.fromOffset(138, 12)
		headline.Size = UDim2.new(1, -150, 0, 26)
		headline.BackgroundTransparency = 1
		headline.Font = Enum.Font.GothamBlack
		headline.TextSize = 19
		headline.TextXAlignment = Enum.TextXAlignment.Left
		headline.TextColor3 = UIStyle.Colors.TextGold
		headline.Text = "Every box holds 1 random vehicle or blaster!"
		headline.ZIndex = 25
		headline.Parent = topCard
		UIStyle.addTextStroke(headline, 1.6)

		for idx, drop in Config.CrateDrops do
			local mini = Instance.new("Frame")
			mini.Position = UDim2.fromOffset(138 + (idx - 1) * 83, 44)
			mini.Size = UDim2.fromOffset(78, 112)
			mini.BackgroundColor3 = Config.RarityColors[drop.Rarity] or UIStyle.Colors.CardSlate
			mini.ZIndex = 25
			mini.Parent = topCard
			UIStyle.addCorner(mini, 10)
			UIStyle.addStroke(mini, UIStyle.Colors.StrokeDark, 1.8)

			local mName = Instance.new("TextLabel")
			mName.Position = UDim2.fromOffset(2, 4)
			mName.Size = UDim2.new(1, -4, 0, 18)
			mName.BackgroundTransparency = 1
			mName.Font = Enum.Font.GothamBlack
			mName.TextScaled = true
			mName.TextColor3 = Color3.new(1, 1, 1)
			mName.Text = drop.Name
			mName.ZIndex = 26
			mName.Parent = mini
			UIStyle.addTextStroke(mName, 1.3)

			local mVp = Instance.new("ViewportFrame")
			mVp.Position = UDim2.fromOffset(4, 22)
			mVp.Size = UDim2.fromOffset(70, 62)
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
			{ Count = "10", Label = "10 BOXES", Cash = Config.CratePrices.TenBoxesCash, ProductId = 3752829378, Robux = 199 },
			{ Count = "3", Label = "3 BOXES", Cash = Config.CratePrices.ThreeBoxesCash, ProductId = 3752829117, Robux = 99 },
			{ Count = "1", Label = "1 BOX", Cash = Config.CratePrices.OneBoxCash, ProductId = 3752829129, Robux = 49 },
		}
		for idx, b in bundleSpecs do
			local bCard = Instance.new("Frame")
			bCard.Position = UDim2.fromOffset((idx - 1) * 218, 182)
			bCard.Size = UDim2.fromOffset(208, 194)
			bCard.BackgroundColor3 = UIStyle.Colors.PanelInner
			bCard.ZIndex = 24
			bCard.Parent = content
			UIStyle.addCorner(bCard, 14)
			UIStyle.addStroke(bCard, UIStyle.Colors.StrokeDark, 2.2)

			local bTitle = Instance.new("TextLabel")
			bTitle.Position = UDim2.fromOffset(0, 12)
			bTitle.Size = UDim2.new(1, 0, 0, 26)
			bTitle.BackgroundTransparency = 1
			bTitle.Font = Enum.Font.GothamBlack
			bTitle.TextSize = 20
			bTitle.TextColor3 = Color3.new(1, 1, 1)
			bTitle.Text = b.Label
			bTitle.ZIndex = 25
			bTitle.Parent = bCard
			UIStyle.addTextStroke(bTitle, 1.8)

			local canAfford = (profile.Coins or 0) >= b.Cash
			local cashBtn = Instance.new("TextButton")
			cashBtn.Position = UDim2.fromOffset(14, 52)
			cashBtn.Size = UDim2.new(1, -28, 0, 56)
			cashBtn.BackgroundColor3 = if canAfford then UIStyle.Colors.GreenTop else Color3.fromRGB(224, 84, 78)
			cashBtn.Font = Enum.Font.GothamBlack
			cashBtn.TextSize = 20
			cashBtn.TextColor3 = Color3.new(1, 1, 1)
			cashBtn.Text = "$" .. UIStyle.formatComma(b.Cash)
			cashBtn.ZIndex = 25
			cashBtn.Parent = bCard
			UIStyle.addCorner(cashBtn, 12)
			UIStyle.addStroke(cashBtn, UIStyle.Colors.StrokeDark, 2.0)
			UIStyle.addTextStroke(cashBtn, 1.7)

			cashBtn.Activated:Connect(function()
				invokeShop("BuyCrateCash", b.Count)
			end)

			local rbxBtn = Instance.new("TextButton")
			rbxBtn.Position = UDim2.fromOffset(14, 120)
			rbxBtn.Size = UDim2.new(1, -28, 0, 56)
			rbxBtn.BackgroundColor3 = UIStyle.Colors.PurpleTop
			rbxBtn.Font = Enum.Font.GothamBlack
			rbxBtn.TextSize = 20
			rbxBtn.TextColor3 = Color3.new(1, 1, 1)
			rbxBtn.Text = string.format("R$ %d", b.Robux)
			rbxBtn.ZIndex = 25
			rbxBtn.Parent = bCard
			UIStyle.addCorner(rbxBtn, 12)
			UIStyle.addStroke(rbxBtn, UIStyle.Colors.StrokeDark, 2.0)
			UIStyle.addGradient(rbxBtn, UIStyle.Colors.PurpleTop, UIStyle.Colors.PurpleBottom, 90)
			UIStyle.addTextStroke(rbxBtn, 1.7)

			rbxBtn.Activated:Connect(function()
				MarketplaceService:PromptProductPurchase(player, b.ProductId)
			end)
		end

	elseif activeShopTab == "Premium" then
		for idx, pCard in Config.PremiumCards do
			local card = Instance.new("Frame")
			card.Position = UDim2.fromOffset((idx - 1) * 218, 0)
			card.Size = UDim2.fromOffset(208, 376)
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
			cTitle.TextSize = 22
			cTitle.TextColor3 = Color3.new(1, 1, 1)
			cTitle.Text = pCard.Name
			cTitle.ZIndex = 25
			cTitle.Parent = card
			UIStyle.addTextStroke(cTitle, 1.8)

			local vpStage = Instance.new("Frame")
			vpStage.Position = UDim2.fromOffset(10, 42)
			vpStage.Size = UDim2.new(1, -20, 0, 144)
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
			gLbl.TextSize = 14
			gLbl.TextXAlignment = Enum.TextXAlignment.Left
			gLbl.TextColor3 = Color3.new(1, 1, 1)
			gLbl.Text = "GODLY"
			gLbl.ZIndex = 27
			gLbl.Parent = vpStage
			UIStyle.addTextStroke(gLbl, 1.5)

			local mPill = Instance.new("TextLabel")
			mPill.AnchorPoint = Vector2.new(1, 0)
			mPill.Position = UDim2.new(1, -6, 0, 6)
			mPill.Size = UDim2.fromOffset(86, 20)
			mPill.BackgroundColor3 = UIStyle.Colors.CardDark
			mPill.Font = Enum.Font.GothamBlack
			mPill.TextSize = 11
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

			local prevBtn = Instance.new("TextButton")
			prevBtn.AnchorPoint = Vector2.new(0.5, 1)
			prevBtn.Position = UDim2.new(0.5, 0, 1, -8)
			prevBtn.Size = UDim2.fromOffset(92, 24)
			prevBtn.BackgroundColor3 = UIStyle.Colors.CardDark
			prevBtn.Font = Enum.Font.GothamBlack
			prevBtn.TextSize = 12
			prevBtn.TextColor3 = UIStyle.Colors.TextGold
			prevBtn.Text = "PREVIEW"
			prevBtn.ZIndex = 27
			prevBtn.Parent = vpStage
			UIStyle.addCorner(prevBtn, 12)
			UIStyle.addStroke(prevBtn, UIStyle.Colors.GoldTop, 1.5)

			prevBtn.Activated:Connect(function()
				if pCard.PreviewKind == "Vehicle" then
					player:SetAttribute("PreviewVehicle", pCard.PreviewId)
				else
					player:SetAttribute("PreviewWeapon", pCard.PreviewId)
				end
				showToast("Previewing " .. pCard.Name .. " in Hangar!", "Gold")
			end)

			local statSpecs = {
				{ Key = "Armor", Color = Color3.fromRGB(56, 182, 255) },
				{ Key = "Power", Color = Color3.fromRGB(242, 92, 84) },
				{ Key = "FireRate", Color = Color3.fromRGB(255, 208, 68) },
				{ Key = "Speed", Color = Color3.fromRGB(116, 228, 104) },
			}
			for sIdx, st in statSpecs do
				local row = UIStyle.makeSegmentedBar(
					card,
					UDim2.fromOffset(14, 198 + (sIdx - 1) * 24),
					UDim2.fromOffset(180, 13),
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

			local owned = profile.OwnedPasses and profile.OwnedPasses[pCard.Id] == true
			local buyBtn = Instance.new("TextButton")
			buyBtn.Position = UDim2.fromOffset(12, 304)
			buyBtn.Size = UDim2.new(1, -24, 0, 56)
			buyBtn.BackgroundColor3 = if owned then UIStyle.Colors.CardDark else UIStyle.Colors.PurpleTop
			buyBtn.Font = Enum.Font.GothamBlack
			buyBtn.TextSize = 20
			buyBtn.TextColor3 = if owned then UIStyle.Colors.TextGold else Color3.new(1, 1, 1)
			buyBtn.Text = if owned then "OWNED" else string.format("R$ %d", pCard.PriceRobux)
			buyBtn.ZIndex = 25
			buyBtn.Parent = card
			UIStyle.addCorner(buyBtn, 12)
			UIStyle.addStroke(buyBtn, UIStyle.Colors.StrokeDark, 2.0)
			if not owned then
				UIStyle.addGradient(buyBtn, UIStyle.Colors.PurpleTop, UIStyle.Colors.PurpleBottom, 90)
				UIStyle.addTextStroke(buyBtn, 1.7)
			end

			buyBtn.Activated:Connect(function()
				if not owned then
					MarketplaceService:PromptGamePassPurchase(player, pCard.GamePassId)
				end
			end)
		end

	else
		for idx, pack in Config.CashPacks do
			local col = (idx - 1) % 2
			local row = math.floor((idx - 1) / 2)
			local cCard = Instance.new("Frame")
			cCard.Position = UDim2.fromOffset(col * 328, row * 192)
			cCard.Size = UDim2.fromOffset(316, 180)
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
			buyBtn.Position = UDim2.fromOffset(16, 118)
			buyBtn.Size = UDim2.new(1, -32, 0, 48)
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

			buyBtn.Activated:Connect(function()
				MarketplaceService:PromptProductPurchase(player, pack.ProductId)
			end)
		end
	end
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
	local panel = makeOuterPanel(820, 460, "STAGE & DAILY REWARDS", true)
	local nextClaimIdx = getNextClaimableRewardIndex()

	for _, cardDef in Config.RewardCards do
		local key = "Card_" .. tostring(cardDef.Index)
		local claimed = profile.ClaimedRewards and profile.ClaimedRewards[key] == true
		local unlocked = (profile.HighestStage or 0) >= cardDef.RequiredStage

		local tile = Instance.new("TextButton")
		tile.AutoButtonColor = true
		tile.Text = ""
		tile.ZIndex = 24

		if cardDef.IsGrandPrize then
			tile.Position = UDim2.fromOffset(604, 72)
			tile.Size = UDim2.fromOffset(194, 296)
			tile.BackgroundColor3 = Color3.fromRGB(168, 134, 52)
		else
			local col = (cardDef.Index - 1) % 3
			local row = math.floor((cardDef.Index - 1) / 3)
			tile.Position = UDim2.fromOffset(22 + col * 190, 72 + row * 152)
			tile.Size = UDim2.fromOffset(180, 144)
			tile.BackgroundColor3 = UIStyle.Colors.PanelInner
		end
		tile.Parent = panel
		UIStyle.addCorner(tile, 14)

		local isReady = (not claimed and unlocked)
		UIStyle.addStroke(tile, if isReady then UIStyle.Colors.GoldTop else UIStyle.Colors.StrokeDark, if isReady then 3.2 else 2.0)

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
		subLbl.TextSize = 15
		subLbl.TextColor3 = if claimed then UIStyle.Colors.TextCash else UIStyle.Colors.TextWhite
		subLbl.Text = if claimed then "CLAIMED" elseif unlocked then cardDef.Subtitle else ("CLEAR STAGE " .. tostring(cardDef.RequiredStage))
		subLbl.ZIndex = 25
		subLbl.Parent = tile
		UIStyle.addTextStroke(subLbl, 1.5)

		tile.Activated:Connect(function()
			if isReady then
				if invokeShop("ClaimReward", tostring(cardDef.Index)) then
					renderRewardsModal()
				end
			end
		end)
	end

	local claimBtn = Instance.new("TextButton")
	claimBtn.AnchorPoint = Vector2.new(0.5, 1)
	claimBtn.Position = UDim2.new(0.5, 0, 1, -16)
	claimBtn.Size = UDim2.fromOffset(360, 56)
	claimBtn.BackgroundColor3 = if nextClaimIdx then UIStyle.Colors.GoldTop else UIStyle.Colors.CardDark
	claimBtn.Font = Enum.Font.GothamBlack
	claimBtn.TextSize = 24
	claimBtn.TextColor3 = if nextClaimIdx then Color3.new(1, 1, 1) else UIStyle.Colors.TextMuted
	claimBtn.Text = if nextClaimIdx then "CLAIM" else "PLAY STAGES TO UNLOCK"
	claimBtn.ZIndex = 25
	claimBtn.Parent = panel
	UIStyle.addCorner(claimBtn, 14)
	UIStyle.addStroke(claimBtn, UIStyle.Colors.StrokeDark, 2.5)
	if nextClaimIdx then
		UIStyle.addGradient(claimBtn, UIStyle.Colors.GoldTop, UIStyle.Colors.GoldBottom, 90)
		UIStyle.addTextStroke(claimBtn, 2.0)
	end

	claimBtn.Activated:Connect(function()
		local idx = getNextClaimableRewardIndex()
		if idx and invokeShop("ClaimReward", tostring(idx)) then
			renderRewardsModal()
		end
	end)
end

local function renderFreeGiftModal()
	clearModalHost()
	local panel = makeOuterPanel(560, 360, "FREE GIFT!", false)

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
	bText.TextSize = 21
	bText.TextXAlignment = Enum.TextXAlignment.Left
	bText.TextColor3 = UIStyle.Colors.TextGold
	bText.Text = "1 DEFENDER BOX + $600 CASH!"
	bText.ZIndex = 25
	bText.Parent = banner
	UIStyle.addTextStroke(bText, 1.8)

	local steps = { "1. DEFEND LEO'S CITY!", "2. UPGRADE YOUR GEAR!", "3. BEAT STAGE BOSSES!" }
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
		lbl.TextSize = 15
		lbl.TextWrapped = true
		lbl.TextColor3 = Color3.new(1, 1, 1)
		lbl.Text = sText
		lbl.ZIndex = 25
		lbl.Parent = box
		UIStyle.addTextStroke(lbl, 1.5)
	end

	local claimed = (profile.FreeGiftClaimed == true)
	local claimBtn = Instance.new("TextButton")
	claimBtn.AnchorPoint = Vector2.new(0.5, 1)
	claimBtn.Position = UDim2.new(0.5, 0, 1, -18)
	claimBtn.Size = UDim2.fromOffset(260, 56)
	claimBtn.BackgroundColor3 = if claimed then UIStyle.Colors.CardDark else UIStyle.Colors.GreenTop
	claimBtn.Font = Enum.Font.GothamBlack
	claimBtn.TextSize = 24
	claimBtn.TextColor3 = if claimed then UIStyle.Colors.TextMuted else Color3.new(1, 1, 1)
	claimBtn.Text = if claimed then "CLAIMED!" else "CLAIM!"
	claimBtn.ZIndex = 25
	claimBtn.Parent = panel
	UIStyle.addCorner(claimBtn, 14)
	UIStyle.addStroke(claimBtn, UIStyle.Colors.StrokeDark, 2.5)
	if not claimed then
		UIStyle.addGradient(claimBtn, UIStyle.Colors.GreenTop, UIStyle.Colors.GreenBottom, 90)
		UIStyle.addTextStroke(claimBtn, 1.9)
	end

	claimBtn.Activated:Connect(function()
		if not claimed then
			invokeShop("ClaimFreeGift", "Starter")
		end
	end)
end

local lastUnboxed: { any } = {}
local lastStageResult: any = nil

local function renderUnboxModal()
	clearModalHost()
	local first = lastUnboxed[1]
	if not first then
		setModal(nil)
		return
	end
	local panel = makeOuterPanel(480, 370, "BOX OPENED!", false)

	local vpCard = Instance.new("Frame")
	vpCard.AnchorPoint = Vector2.new(0.5, 0)
	vpCard.Position = UDim2.new(0.5, 0, 0, 72)
	vpCard.Size = UDim2.fromOffset(240, 165)
	vpCard.BackgroundColor3 = Config.RarityColors[first.Rarity] or UIStyle.Colors.PanelInner
	vpCard.ZIndex = 24
	vpCard.Parent = panel
	UIStyle.addCorner(vpCard, 14)
	UIStyle.addStroke(vpCard, UIStyle.Colors.StrokeDark, 2.2)

	local vp = Instance.new("ViewportFrame")
	vp.Size = UDim2.fromScale(1, 1)
	vp.BackgroundTransparency = 1
	vp.ZIndex = 25
	vp.Parent = vpCard
	UIStyle.populateViewport(vp, if first.Kind == "Vehicle" then "Vehicle" else "Weapon", first.ItemId)

	local nameLbl = Instance.new("TextLabel")
	nameLbl.Position = UDim2.fromOffset(20, 248)
	nameLbl.Size = UDim2.new(1, -40, 0, 32)
	nameLbl.BackgroundTransparency = 1
	nameLbl.Font = Enum.Font.GothamBlack
	nameLbl.TextSize = 22
	nameLbl.TextColor3 = UIStyle.Colors.TextGold
	nameLbl.Text = if first.IsDuplicate
		then string.format("%s (DUPLICATE +$%d!)", first.Name, first.DuplicateCash)
		else string.format("NEW %s: %s!", first.Rarity, first.Name)
	nameLbl.ZIndex = 25
	nameLbl.Parent = panel
	UIStyle.addTextStroke(nameLbl, 1.8)

	local okBtn = Instance.new("TextButton")
	okBtn.AnchorPoint = Vector2.new(0.5, 1)
	okBtn.Position = UDim2.new(0.5, 0, 1, -18)
	okBtn.Size = UDim2.fromOffset(220, 52)
	okBtn.BackgroundColor3 = UIStyle.Colors.GoldTop
	okBtn.Font = Enum.Font.GothamBlack
	okBtn.TextSize = 22
	okBtn.TextColor3 = Color3.new(1, 1, 1)
	okBtn.Text = "AWESOME!"
	okBtn.ZIndex = 25
	okBtn.Parent = panel
	UIStyle.addCorner(okBtn, 14)
	UIStyle.addStroke(okBtn, UIStyle.Colors.StrokeDark, 2.4)
	UIStyle.addGradient(okBtn, UIStyle.Colors.GoldTop, UIStyle.Colors.GoldBottom, 90)
	UIStyle.addTextStroke(okBtn, 1.8)

	okBtn.Activated:Connect(function()
		setModal(nil)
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
	local header = if victory then string.format("STAGE %d CLEARED!", stageNum) else string.format("STAGE %d - DEFENDER DOWN", stageNum)
	local panel = makeOuterPanel(520, 310, header, false)

	local infoBox = Instance.new("Frame")
	infoBox.Position = UDim2.fromOffset(26, 76)
	infoBox.Size = UDim2.new(1, -52, 0, 132)
	infoBox.BackgroundColor3 = UIStyle.Colors.PanelInner
	infoBox.ZIndex = 24
	infoBox.Parent = panel
	UIStyle.addCorner(infoBox, 14)
	UIStyle.addStroke(infoBox, UIStyle.Colors.StrokeDark, 2.0)

	local mainMsg = Instance.new("TextLabel")
	mainMsg.Position = UDim2.fromOffset(16, 18)
	mainMsg.Size = UDim2.new(1, -32, 0, 40)
	mainMsg.BackgroundTransparency = 1
	mainMsg.Font = Enum.Font.GothamBlack
	mainMsg.TextSize = 28
	mainMsg.TextColor3 = if victory then UIStyle.Colors.TextCash else UIStyle.Colors.TextGold
	mainMsg.Text = if victory
		then string.format("+$%s CASH   +%d XP", UIStyle.formatComma(lastStageResult.BonusCash or 0), lastStageResult.BonusXP or 0)
		else "UPGRADE IN GARAGE & TRY AGAIN!"
	mainMsg.ZIndex = 25
	mainMsg.Parent = infoBox
	UIStyle.addTextStroke(mainMsg, 2.0)

	local subMsg = Instance.new("TextLabel")
	subMsg.Position = UDim2.fromOffset(16, 68)
	subMsg.Size = UDim2.new(1, -32, 0, 44)
	subMsg.BackgroundTransparency = 1
	subMsg.Font = Enum.Font.GothamBold
	subMsg.TextSize = 15
	subMsg.TextWrapped = true
	subMsg.TextColor3 = UIStyle.Colors.TextWhite
	subMsg.Text = if victory
		then "Spend your cash on Blaster, Armor & Vehicle upgrades or push straight into the next Stage!"
		else "You kept every dollar earned from alien takedowns!"
	subMsg.ZIndex = 25
	subMsg.Parent = infoBox

	local garageBtn = Instance.new("TextButton")
	garageBtn.Position = UDim2.fromOffset(26, 228)
	garageBtn.Size = UDim2.fromOffset(224, 58)
	garageBtn.BackgroundColor3 = UIStyle.Colors.GreenTop
	garageBtn.Font = Enum.Font.GothamBlack
	garageBtn.TextSize = 18
	garageBtn.TextColor3 = Color3.new(1, 1, 1)
	garageBtn.Text = "GARAGE (UPGRADE)"
	garageBtn.ZIndex = 25
	garageBtn.Parent = panel
	UIStyle.addCorner(garageBtn, 14)
	UIStyle.addStroke(garageBtn, UIStyle.Colors.StrokeDark, 2.4)
	UIStyle.addGradient(garageBtn, UIStyle.Colors.GreenTop, UIStyle.Colors.GreenBottom, 90)
	UIStyle.addTextStroke(garageBtn, 1.7)

	garageBtn.Activated:Connect(function()
		setModal(nil)
		Remotes.StageAction:FireServer("ReturnHangar")
	end)

	local nextBtn = Instance.new("TextButton")
	nextBtn.AnchorPoint = Vector2.new(1, 0)
	nextBtn.Position = UDim2.new(1, -26, 0, 228)
	nextBtn.Size = UDim2.fromOffset(224, 58)
	nextBtn.BackgroundColor3 = UIStyle.Colors.GoldTop
	nextBtn.Font = Enum.Font.GothamBlack
	nextBtn.TextSize = 19
	nextBtn.TextColor3 = Color3.new(1, 1, 1)
	nextBtn.Text = if victory then string.format("STAGE %d >>", stageNum + 1) else "RETRY STAGE >>"
	nextBtn.ZIndex = 25
	nextBtn.Parent = panel
	UIStyle.addCorner(nextBtn, 14)
	UIStyle.addStroke(nextBtn, UIStyle.Colors.StrokeDark, 2.4)
	UIStyle.addGradient(nextBtn, UIStyle.Colors.GoldTop, UIStyle.Colors.GoldBottom, 90)
	UIStyle.addTextStroke(nextBtn, 1.8)

	nextBtn.Activated:Connect(function()
		setModal(nil)
		Remotes.StageAction:FireServer(if victory then "NextStage" else "Deploy")
	end)
end

setModal = function(name: string?)
	activeModal = name
	player:SetAttribute("ModalOpen", name ~= nil)
	modalBackdrop.Visible = (name ~= nil)
	modalHost.Visible = (name ~= nil)
	hotspotContainer.Visible = (name == nil)

	if name == nil then
		player:SetAttribute("PreviewVehicle", nil)
		player:SetAttribute("PreviewWeapon", nil)
		clearModalHost()
		refreshAll()
		return
	end

	if name == "Loadout" then
		renderLoadoutModal()
	elseif name == "Shop" then
		renderShopModal()
	elseif name == "Rewards" then
		renderRewardsModal()
	elseif name == "FreeGift" then
		renderFreeGiftModal()
	elseif name == "Unbox" then
		renderUnboxModal()
	elseif name == "StageResult" then
		renderStageResultModal()
	end
	refreshAll()
end

refreshAll = function()
	local location = tostring(player:GetAttribute("Location") or "Hangar")
	local inHangar = (location == "Hangar")
	hangarRoot.Visible = inHangar
	cityRoot.Visible = not inHangar

	local vDef = Config.getVehicle(profile.EquippedVehicle or "CivicSedan") or Config.Vehicles[1]
	unitNameLabel.Text = string.upper(vDef.Name)
	unitRarityLabel.Text = string.format("%s  -  CASH x%.1f", vDef.Rarity, vDef.CashMultiplier)
	unitRarityLabel.TextColor3 = Config.RarityColors[vDef.Rarity] or UIStyle.Colors.TextMuted

	local lvl = profile.Level or 1
	local xp = profile.XP or 0
	local nextXp = Config.getXpForNextLevel(lvl)
	xpTextLabel.Text = string.format("LV. %d  -  %d / %d XP", lvl, xp, nextXp)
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
	local stageDef = Config.getStageDefinition(curStage)
	playSubtitle.Text = stageDef.Title:gsub("•", "-")
	cpTierLabel.Text = string.format("STAGE %d / 10", math.min(10, math.max(1, profile.HighestStage or 1)))
	cpBarFill.Size = UDim2.fromScale(math.clamp((profile.HighestStage or 0) / 10, 0.08, 1), 1)

	local camView = tostring(player:GetAttribute("CameraView") or "FirstPerson")
	local short = if camView == "FirstPerson" then "1ST" else "3RD"
	hangarViewBtn.Text = "CAMERA: " .. short .. " PERSON"
	local pref = UserInputService.PreferredInput
	if pref == Enum.PreferredInput.Gamepad then
		cityViewBtn.Text = "VIEW: " .. short .. " [DPAD]"
		summonCarBtn.Text = if player:GetAttribute("DrivingVehicle") == true then "EXIT CAR [Y]" else "CAR [Y]"
	elseif pref == Enum.PreferredInput.Touch then
		cityViewBtn.Text = "VIEW: " .. short
		summonCarBtn.Text = if player:GetAttribute("DrivingVehicle") == true then "EXIT CAR" else "DRIVE CAR"
	else
		cityViewBtn.Text = "VIEW: " .. short .. " [TAB]"
		summonCarBtn.Text = if player:GetAttribute("DrivingVehicle") == true then "EXIT CAR [C]" else "CAR [C]"
	end

	local bossActive = (coreShared:GetAttribute("BossActive") == true)
	if bossActive then
		local bName = tostring(coreShared:GetAttribute("BossName") or "ALIEN OVERLORD")
		local bHp = tonumber(coreShared:GetAttribute("BossHP")) or 1
		local bMax = math.max(1, tonumber(coreShared:GetAttribute("BossMaxHP")) or 1)
		stageTitleLbl.Text = string.format("BOSS: %s  (%d HP)", bName, bHp)
		stageTitleLbl.TextColor3 = UIStyle.Colors.TextGold
		stageBarFill.BackgroundColor3 = UIStyle.Colors.RedClose
		stageBarFill.Size = UDim2.fromScale(math.clamp(bHp / bMax, 0, 1), 1)
	else
		local sNum = tonumber(coreShared:GetAttribute("Stage")) or curStage
		local left = tonumber(coreShared:GetAttribute("AliensLeft")) or 0
		local total = math.max(1, tonumber(coreShared:GetAttribute("AliensTotal")) or 1)
		stageTitleLbl.Text = string.format("STAGE %d  -  %d / %d ALIENS", sNum, left, total)
		stageTitleLbl.TextColor3 = UIStyle.Colors.TextWhite
		stageBarFill.BackgroundColor3 = UIStyle.Colors.GoldTop
		stageBarFill.Size = UDim2.fromScale(math.clamp(left / total, 0, 1), 1)
	end

	local tut = tonumber(profile.TutorialStep) or 0
	playPulseStroke.Enabled = (inHangar and activeModal == nil and tut == 0)
	if inHangar and activeModal == nil and tut == 0 then
		tutorialCallout.AnchorPoint = Vector2.new(1, 1)
		tutorialCallout.Position = UDim2.new(1, -26, 1, -102)
		tutorialText.Text = "1. TAP PLAY TO START!"
		tutorialCallout.Visible = true
	elseif (not inHangar) and activeModal == nil and tut == 1 then
		tutorialCallout.AnchorPoint = Vector2.new(0.5, 0)
		tutorialCallout.Position = UDim2.new(0.5, 0, 0, 74)
		if pref == Enum.PreferredInput.Gamepad then
			tutorialText.Text = "PRESS [R2] TO SHOOT!"
		elseif pref == Enum.PreferredInput.Touch then
			tutorialText.Text = "TAP FIRE BUTTON!"
		else
			tutorialText.Text = "LEFT CLICK TO SHOOT!"
		end
		tutorialCallout.Visible = true
	elseif inHangar and activeModal == nil and tut == 2 and (profile.Coins or 0) >= 150 then
		tutorialCallout.AnchorPoint = Vector2.new(1, 0)
		tutorialCallout.Position = UDim2.new(1, -304, 0, 68)
		tutorialText.Text = "UPGRADE BLASTER ->"
		tutorialCallout.Visible = true
	else
		tutorialCallout.Visible = false
	end
end

local function bindCharacterHealth(char: Model)
	local hum = char:WaitForChild("Humanoid", 5) :: Humanoid?
	if not hum then
		return
	end
	local function syncHp()
		local hp = math.max(0, math.floor(hum.Health + 0.5))
		local maxHp = math.max(1, math.floor(hum.MaxHealth + 0.5))
		hpTextLbl.Text = string.format("%d / %d HP", hp, maxHp)
		hpBarFill.Size = UDim2.fromScale(math.clamp(hp / maxHp, 0, 1), 1)
	end
	hum.HealthChanged:Connect(syncHp)
	hum:GetPropertyChangedSignal("MaxHealth"):Connect(syncHp)
	syncHp()
end
player.CharacterAdded:Connect(bindCharacterHealth)
if player.Character then
	task.spawn(bindCharacterHealth, player.Character)
end

RunService.RenderStepped:Connect(function()
	if tutorialCallout.Visible then
		local bob = math.sin(os.clock() * 5.5) * 4
		tutorialCallout.Rotation = math.sin(os.clock() * 3) * 1.2
		playPulseStroke.Transparency = 0.2 + (math.sin(os.clock() * 6) + 1) * 0.3
		tutorialText.Position = UDim2.fromOffset(0, math.floor(bob * 0.4))
	end
end)

Remotes.ProfileUpdated.OnClientEvent:Connect(function(newData: any)
	if type(newData) == "table" then
		profile = newData
		refreshAll()
		if activeModal == "Shop" then
			renderShopModal()
		elseif activeModal == "Loadout" then
			renderLoadoutModal()
		elseif activeModal == "Rewards" then
			renderRewardsModal()
		elseif activeModal == "FreeGift" then
			renderFreeGiftModal()
		end
	end
end)

Remotes.CrateUnboxed.OnClientEvent:Connect(function(results: any)
	if type(results) == "table" and #results > 0 then
		lastUnboxed = results
		setModal("Unbox")
	end
end)

Remotes.StageResult.OnClientEvent:Connect(function(result: any)
	if type(result) == "table" then
		lastStageResult = result
		setModal("StageResult")
	end
end)

for _, attr in { "Location", "CameraView", "DrivingVehicle" } do
	player:GetAttributeChangedSignal(attr):Connect(refreshAll)
end
for _, attr in { "Phase", "Stage", "AliensLeft", "AliensTotal", "BossActive", "BossHP", "BossMaxHP" } do
	coreShared:GetAttributeChangedSignal(attr):Connect(refreshAll)
end
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refreshAll)

task.spawn(function()
	local ok, fetched = pcall(function()
		return Remotes.GetProfile:InvokeServer()
	end)
	if ok and type(fetched) == "table" then
		profile = fetched
	end
	refreshAll()
end)

refreshAll()

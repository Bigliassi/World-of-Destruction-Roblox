--!strict
-- Clean, high-contrast, clutter-free HUD & Specialized Single-Category Booth UI:
--   * Top-Left Defender Pill (Coins + Level/Rank + smooth XP bar)
--   * Top-Center Status Pill (Wave / Aliens Left / Civic Rescue / Boss HP / Mothership Raid stage)
--   * Bottom-Center Lobby Squad Pod Card (<0.1s popup, 1P-4P selector, 5s countdown, DEPLOY NOW)
--   * Specialized Single-Purpose Booth Modals (Weapons ONLY, Vehicles ONLY, Armor & Upgrades ONLY, VIP ONLY)
--     with PERSISTENT emerald-green +Stat delta comparison bars and direct client Robux prompts!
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

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local coreShared = ReplicatedStorage:WaitForChild("Core")
local coreWorld = Workspace:WaitForChild("Core")

local FONT_BOLD = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
local FONT_MED = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Medium)

local BG_DARK = Color3.fromRGB(16, 20, 28)
local BG_CARD = Color3.fromRGB(24, 30, 42)
local BG_ROW = Color3.fromRGB(32, 40, 56)
local MINT = Color3.fromRGB(110, 242, 188)
local GREEN_DELTA = Color3.fromRGB(64, 245, 132)
local GOLD = Color3.fromRGB(255, 208, 74)
local CYAN = Color3.fromRGB(88, 214, 255)
local TEXT_MAIN = Color3.fromRGB(244, 248, 255)
local TEXT_MUTED = Color3.fromRGB(162, 176, 198)

local profile: any = {
	Coins = Config.Player.StartingCoins,
	Level = 1,
	XP = 0,
	EquippedWeapon = "AutoBlaster",
	EquippedVehicle = "CivicSedan",
	EquippedArmor = "RecruitVest",
	OwnedWeapons = { AutoBlaster = true },
	OwnedVehicles = { CivicSedan = true },
	OwnedArmors = { RecruitVest = true },
	OwnedPasses = {},
	Upgrades = { WeaponPower = 0, SprintBoots = 0, CoinMagnet = 0 },
}

--------------------------------------------------------------------------------
-- Root ScreenGui + Responsive Scale
--------------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "CoreHudAndShopsGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
gui.DisplayOrder = 15
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = playerGui

local uiScale = Instance.new("UIScale")
uiScale.Parent = gui

local function updateResponsiveScale()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local h = cam.ViewportSize.Y
	uiScale.Scale = if h >= 960 then 1.18 elseif h >= 780 then 1.08 else 0.96
end
if Workspace.CurrentCamera then
	Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveScale)
	updateResponsiveScale()
end

local function addCornerAndStroke(frame: GuiObject, radius: number, strokeColor: Color3?, strokeTrans: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = frame
	local s = Instance.new("UIStroke")
	s.Color = strokeColor or Color3.fromRGB(255, 255, 255)
	s.Transparency = strokeTrans or 0.82
	s.Thickness = 1.2
	s.Parent = frame
end

local function formatNumber(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local out, _ = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return out
end

--------------------------------------------------------------------------------
-- 1. Top-Left Defender Pill (Coins + Level + Rank + XP Bar)
--------------------------------------------------------------------------------

local defenderPill = Instance.new("Frame")
defenderPill.Name = "DefenderPill"
defenderPill.Position = UDim2.fromOffset(12, 48)
defenderPill.Size = UDim2.fromOffset(224, 62)
defenderPill.BackgroundColor3 = BG_DARK
defenderPill.BackgroundTransparency = 0.16
defenderPill.Parent = gui
addCornerAndStroke(defenderPill, 16)

local coinLabel = Instance.new("TextLabel")
coinLabel.Position = UDim2.fromOffset(14, 7)
coinLabel.Size = UDim2.new(1, -28, 0, 22)
coinLabel.BackgroundTransparency = 1
coinLabel.FontFace = FONT_BOLD
coinLabel.TextSize = 18
coinLabel.TextColor3 = GOLD
coinLabel.TextXAlignment = Enum.TextXAlignment.Left
coinLabel.Text = "$100"
coinLabel.Parent = defenderPill

local levelLabel = Instance.new("TextLabel")
levelLabel.Position = UDim2.fromOffset(14, 29)
levelLabel.Size = UDim2.new(1, -28, 0, 16)
levelLabel.BackgroundTransparency = 1
levelLabel.FontFace = FONT_MED
levelLabel.TextSize = 12
levelLabel.TextColor3 = TEXT_MUTED
levelLabel.TextXAlignment = Enum.TextXAlignment.Left
levelLabel.Text = "LV. 1  •  Rookie Defender"
levelLabel.Parent = defenderPill

local xpBarBg = Instance.new("Frame")
xpBarBg.Position = UDim2.fromOffset(14, 49)
xpBarBg.Size = UDim2.new(1, -28, 0, 5)
xpBarBg.BackgroundColor3 = Color3.fromRGB(36, 44, 60)
xpBarBg.BorderSizePixel = 0
xpBarBg.Parent = defenderPill
local xpC = Instance.new("UICorner")
xpC.CornerRadius = UDim.new(1, 0)
xpC.Parent = xpBarBg

local xpBarFill = Instance.new("Frame")
xpBarFill.Size = UDim2.fromScale(0.1, 1)
xpBarFill.BackgroundColor3 = MINT
xpBarFill.BorderSizePixel = 0
xpBarFill.Parent = xpBarBg
local xpFC = Instance.new("UICorner")
xpFC.CornerRadius = UDim.new(1, 0)
xpFC.Parent = xpBarFill

--------------------------------------------------------------------------------
-- 2. Top-Center Status Pill + Sub-Objective / Boss Bar (Never Blocks Crosshair!)
--------------------------------------------------------------------------------

local statusPill = Instance.new("Frame")
statusPill.Name = "StatusPill"
statusPill.AnchorPoint = Vector2.new(0.5, 0)
statusPill.Position = UDim2.new(0.5, 0, 0, 10)
statusPill.Size = UDim2.fromOffset(330, 42)
statusPill.BackgroundColor3 = BG_DARK
statusPill.BackgroundTransparency = 0.16
statusPill.Parent = gui
addCornerAndStroke(statusPill, 21)

local statusText = Instance.new("TextLabel")
statusText.Size = UDim2.fromScale(1, 1)
statusText.BackgroundTransparency = 1
statusText.FontFace = FONT_BOLD
statusText.TextSize = 16
statusText.TextColor3 = TEXT_MAIN
statusText.RichText = true
statusText.Text = "STEP INTO A SQUAD POD"
statusText.Parent = statusPill

local subObjectivePill = Instance.new("Frame")
subObjectivePill.Name = "SubObjectivePill"
subObjectivePill.AnchorPoint = Vector2.new(0.5, 0)
subObjectivePill.Position = UDim2.new(0.5, 0, 0, 58)
subObjectivePill.Size = UDim2.fromOffset(310, 30)
subObjectivePill.BackgroundColor3 = Color3.fromRGB(22, 28, 40)
subObjectivePill.BackgroundTransparency = 0.18
subObjectivePill.Visible = false
subObjectivePill.Parent = gui
addCornerAndStroke(subObjectivePill, 15, GOLD, 0.45)

local subObjectiveText = Instance.new("TextLabel")
subObjectiveText.Size = UDim2.fromScale(1, 1)
subObjectiveText.BackgroundTransparency = 1
subObjectiveText.FontFace = FONT_BOLD
subObjectiveText.TextSize = 13
subObjectiveText.TextColor3 = GOLD
subObjectiveText.Text = ""
subObjectiveText.Parent = subObjectivePill

local bossBarFrame = Instance.new("Frame")
bossBarFrame.Name = "BossBar"
bossBarFrame.AnchorPoint = Vector2.new(0.5, 0)
bossBarFrame.Position = UDim2.new(0.5, 0, 0, 94)
bossBarFrame.Size = UDim2.fromOffset(340, 28)
bossBarFrame.BackgroundColor3 = BG_DARK
bossBarFrame.BackgroundTransparency = 0.12
bossBarFrame.Visible = false
bossBarFrame.Parent = gui
addCornerAndStroke(bossBarFrame, 14, Color3.fromRGB(205, 96, 255), 0.3)

local bossFill = Instance.new("Frame")
bossFill.Size = UDim2.fromScale(1, 1)
bossFill.BackgroundColor3 = Color3.fromRGB(178, 68, 240)
bossFill.BackgroundTransparency = 0.25
bossFill.Parent = bossBarFrame
local bfC = Instance.new("UICorner")
bfC.CornerRadius = UDim.new(0, 14)
bfC.Parent = bossFill

local bossLabel = Instance.new("TextLabel")
bossLabel.Size = UDim2.fromScale(1, 1)
bossLabel.BackgroundTransparency = 1
bossLabel.FontFace = FONT_BOLD
bossLabel.TextSize = 13
bossLabel.TextColor3 = TEXT_MAIN
bossLabel.Text = "ALIEN OVERLORD"
bossLabel.Parent = bossBarFrame

--------------------------------------------------------------------------------
-- 3. Quick Call-Car Pill (Only On Foot in Leo's City) & Toast Banner
--------------------------------------------------------------------------------

local callCarBtn = Instance.new("TextButton")
callCarBtn.Name = "CallCarButton"
callCarBtn.AnchorPoint = Vector2.new(0, 1)
callCarBtn.Position = UDim2.new(0, 14, 1, -18)
callCarBtn.Size = UDim2.fromOffset(148, 44)
callCarBtn.BackgroundColor3 = BG_DARK
callCarBtn.BackgroundTransparency = 0.16
callCarBtn.FontFace = FONT_BOLD
callCarBtn.TextSize = 14
callCarBtn.TextColor3 = CYAN
callCarBtn.Text = "🚗 CALL CAR [C]"
callCarBtn.Visible = false
callCarBtn.Parent = gui
addCornerAndStroke(callCarBtn, 22, CYAN, 0.55)

callCarBtn.Activated:Connect(function()
	Remotes.VehicleAction:FireServer("SpawnVehicle")
end)

local toastPill = Instance.new("Frame")
toastPill.Name = "ToastPill"
toastPill.AnchorPoint = Vector2.new(0.5, 1)
toastPill.Position = UDim2.new(0.5, 0, 1, -96)
toastPill.Size = UDim2.fromOffset(390, 42)
toastPill.BackgroundColor3 = BG_DARK
toastPill.BackgroundTransparency = 0.1
toastPill.Visible = false
toastPill.Parent = gui
addCornerAndStroke(toastPill, 21, MINT, 0.35)

local toastLabel = Instance.new("TextLabel")
toastLabel.Size = UDim2.fromScale(1, 1)
toastLabel.BackgroundTransparency = 1
toastLabel.FontFace = FONT_BOLD
toastLabel.TextSize = 15
toastLabel.TextColor3 = TEXT_MAIN
toastLabel.Text = ""
toastLabel.Parent = toastPill

local toastToken = 0
local function showToast(msg: string, style: string?)
	toastToken += 1
	local myToken = toastToken
	toastLabel.Text = msg
	toastLabel.TextColor3 = if style == "Gold" then GOLD else MINT
	toastPill.Visible = true
	task.delay(3.0, function()
		if toastToken == myToken then
			toastPill.Visible = false
		end
	end)
end

Remotes.Toast.OnClientEvent:Connect(showToast)

--------------------------------------------------------------------------------
-- 4. Bottom-Center Lobby Squad Pod Card (1P / 2P / 3P / 4P + Countdown + DEPLOY NOW)
--------------------------------------------------------------------------------

local podCard = Instance.new("Frame")
podCard.Name = "SquadPodCard"
podCard.AnchorPoint = Vector2.new(0.5, 1)
podCard.Position = UDim2.new(0.5, 0, 1, -22)
podCard.Size = UDim2.fromOffset(420, 138)
podCard.BackgroundColor3 = BG_CARD
podCard.BackgroundTransparency = 0.06
podCard.Visible = false
podCard.Parent = gui
addCornerAndStroke(podCard, 20, MINT, 0.35)

local podTitle = Instance.new("TextLabel")
podTitle.Position = UDim2.fromOffset(18, 12)
podTitle.Size = UDim2.new(1, -36, 0, 22)
podTitle.BackgroundTransparency = 1
podTitle.FontFace = FONT_BOLD
podTitle.TextSize = 17
podTitle.TextColor3 = TEXT_MAIN
podTitle.TextXAlignment = Enum.TextXAlignment.Left
podTitle.Text = "SQUAD POD 1  •  DEPLOYING IN 5s"
podTitle.Parent = podCard

local sizeButtons: { [number]: TextButton } = {}
for n = 1, 4 do
	local b = Instance.new("TextButton")
	b.Name = "SquadSize_" .. n
	b.Position = UDim2.fromOffset(18 + (n - 1) * 56, 42)
	b.Size = UDim2.fromOffset(50, 34)
	b.BackgroundColor3 = BG_ROW
	b.FontFace = FONT_BOLD
	b.TextSize = 14
	b.TextColor3 = TEXT_MAIN
	b.Text = tostring(n) .. "P"
	b.Parent = podCard
	addCornerAndStroke(b, 10)
	sizeButtons[n] = b
	b.Activated:Connect(function()
		Remotes.PodAction:FireServer("SetMaxPlayers", n)
	end)
end

local deployNowBtn = Instance.new("TextButton")
deployNowBtn.Name = "DeployNowButton"
deployNowBtn.Position = UDim2.fromOffset(18, 86)
deployNowBtn.Size = UDim2.new(1, -36, 0, 40)
deployNowBtn.BackgroundColor3 = MINT
deployNowBtn.FontFace = FONT_BOLD
deployNowBtn.TextSize = 16
deployNowBtn.TextColor3 = Color3.fromRGB(12, 22, 20)
deployNowBtn.Text = "DEPLOY NOW  >"
deployNowBtn.Parent = podCard
addCornerAndStroke(deployNowBtn, 12)

deployNowBtn.Activated:Connect(function()
	Remotes.PodAction:FireServer("DeployNow")
end)

Remotes.PodState.OnClientEvent:Connect(function(info: any)
	if type(info) ~= "table" or (info.PodIndex or 0) == 0 or (info.OccupantCount or 0) == 0 then
		podCard.Visible = false
		return
	end
	podCard.Visible = true
	podTitle.Text = string.format(
		"SQUAD POD %d  •  %d/%d PLAYERS  •  %ds",
		info.PodIndex,
		info.OccupantCount,
		info.MaxPlayers,
		info.Countdown
	)
	for n, btn in sizeButtons do
		local active = (n == info.MaxPlayers)
		btn.BackgroundColor3 = if active then MINT else BG_ROW
		btn.TextColor3 = if active then Color3.fromRGB(12, 22, 20) else TEXT_MAIN
	end
end)

player:GetAttributeChangedSignal("Location"):Connect(function()
	if player:GetAttribute("Location") ~= "Lobby" then
		podCard.Visible = false
	end
end)

--------------------------------------------------------------------------------
-- 5. Specialized Single-Category Booth Modal (Weapons | Vehicles | Upgrades | VIP)
--------------------------------------------------------------------------------

type ShopCategory = "Weapons" | "Vehicles" | "Upgrades" | "VIP"

local activeCategory: ShopCategory? = nil
local selectedItemId: string = ""
local dismissedZoneKey: string? = nil

local shopBackdrop = Instance.new("TextButton")
shopBackdrop.Name = "ShopBackdrop"
shopBackdrop.Size = UDim2.fromScale(1, 1)
shopBackdrop.BackgroundColor3 = Color3.fromRGB(6, 10, 16)
shopBackdrop.BackgroundTransparency = 0.42
shopBackdrop.Text = ""
shopBackdrop.AutoButtonColor = false
shopBackdrop.Selectable = false
shopBackdrop.Modal = true
shopBackdrop.Visible = false
shopBackdrop.Parent = gui

local shopModal = Instance.new("Frame")
shopModal.Name = "ShopModal"
shopModal.AnchorPoint = Vector2.new(0.5, 0.5)
shopModal.Position = UDim2.fromScale(0.5, 0.5)
shopModal.Size = UDim2.fromOffset(720, 440)
shopModal.BackgroundColor3 = BG_CARD
shopModal.Parent = shopBackdrop
addCornerAndStroke(shopModal, 20)

local modalTitle = Instance.new("TextLabel")
modalTitle.Position = UDim2.fromOffset(24, 16)
modalTitle.Size = UDim2.fromOffset(420, 28)
modalTitle.BackgroundTransparency = 1
modalTitle.FontFace = FONT_BOLD
modalTitle.TextSize = 22
modalTitle.TextColor3 = TEXT_MAIN
modalTitle.TextXAlignment = Enum.TextXAlignment.Left
modalTitle.Text = "BLASTER ARMORY"
modalTitle.Parent = shopModal

local modalCoins = Instance.new("TextLabel")
modalCoins.AnchorPoint = Vector2.new(1, 0)
modalCoins.Position = UDim2.new(1, -76, 0, 18)
modalCoins.Size = UDim2.fromOffset(180, 26)
modalCoins.BackgroundTransparency = 1
modalCoins.FontFace = FONT_BOLD
modalCoins.TextSize = 17
modalCoins.TextColor3 = GOLD
modalCoins.TextXAlignment = Enum.TextXAlignment.Right
modalCoins.Text = "$100"
modalCoins.Parent = shopModal

local closeShopBtn = Instance.new("TextButton")
closeShopBtn.Name = "CloseShopButton"
closeShopBtn.AnchorPoint = Vector2.new(1, 0)
closeShopBtn.Position = UDim2.new(1, -18, 0, 14)
closeShopBtn.Size = UDim2.fromOffset(42, 34)
closeShopBtn.BackgroundColor3 = Color3.fromRGB(46, 54, 72)
closeShopBtn.FontFace = FONT_BOLD
closeShopBtn.TextSize = 16
closeShopBtn.TextColor3 = TEXT_MAIN
closeShopBtn.Text = "X"
closeShopBtn.Parent = shopModal
addCornerAndStroke(closeShopBtn, 10)

local listScroll = Instance.new("ScrollingFrame")
listScroll.Name = "ItemList"
listScroll.Position = UDim2.fromOffset(22, 58)
listScroll.Size = UDim2.fromOffset(330, 360)
listScroll.BackgroundTransparency = 1
listScroll.BorderSizePixel = 0
listScroll.ScrollBarThickness = 5
listScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
listScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
listScroll.Parent = shopModal

local listLayout = Instance.new("UIListLayout")
listLayout.Padding = UDim.new(0, 8)
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Parent = listScroll

local detailPane = Instance.new("Frame")
detailPane.Name = "DetailPane"
detailPane.Position = UDim2.fromOffset(368, 58)
detailPane.Size = UDim2.fromOffset(330, 360)
detailPane.BackgroundColor3 = BG_DARK
detailPane.Parent = shopModal
addCornerAndStroke(detailPane, 16)

local renderShopContents: () -> ()
local currentZoneKey: string? = nil

local function closeShop(rememberDismissedZone: boolean)
	if not activeCategory then
		return
	end
	activeCategory = nil
	shopBackdrop.Visible = false
	player:SetAttribute("ShopOpen", false)
	if rememberDismissedZone then
		dismissedZoneKey = currentZoneKey
	else
		dismissedZoneKey = nil
	end
	pcall(function()
		GamepadService:DisableGamepadCursor()
	end)
	GuiService.SelectedObject = nil
end

local function openShop(category: ShopCategory)
	if activeCategory == category and shopBackdrop.Visible then
		return
	end
	activeCategory = category
	if category == "Weapons" then
		selectedItemId = profile.EquippedWeapon or "AutoBlaster"
	elseif category == "Vehicles" then
		selectedItemId = profile.EquippedVehicle or "CivicSedan"
	elseif category == "Upgrades" then
		selectedItemId = profile.EquippedArmor or "RecruitVest"
	else
		selectedItemId = Config.VipOffers[1].Id
	end

	shopBackdrop.Visible = true
	player:SetAttribute("ShopOpen", true)
	renderShopContents()

	if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
		task.defer(function()
			local firstBtn = listScroll:FindFirstChildWhichIsA("TextButton")
			if firstBtn then
				pcall(function()
					GamepadService:EnableGamepadCursor(firstBtn)
				end)
			end
		end)
	end
end

closeShopBtn.Activated:Connect(function()
	closeShop(true)
end)

-- Persistent Green +Stat Comparison Bar Builder (NEVER disappears on re-click or waiting!)
local function createStatComparisonRow(parent: Instance, yOffset: number, label: string, equippedVal: number, candidateVal: number)
	local row = Instance.new("Frame")
	row.Position = UDim2.fromOffset(18, yOffset)
	row.Size = UDim2.new(1, -36, 0, 34)
	row.BackgroundTransparency = 1
	row.Parent = parent

	local nameLbl = Instance.new("TextLabel")
	nameLbl.Size = UDim2.new(0.55, 0, 0, 15)
	nameLbl.BackgroundTransparency = 1
	nameLbl.FontFace = FONT_BOLD
	nameLbl.TextSize = 12
	nameLbl.TextColor3 = TEXT_MUTED
	nameLbl.TextXAlignment = Enum.TextXAlignment.Left
	nameLbl.Text = label
	nameLbl.Parent = row

	local delta = candidateVal - equippedVal
	local valLbl = Instance.new("TextLabel")
	valLbl.AnchorPoint = Vector2.new(1, 0)
	valLbl.Position = UDim2.fromScale(1, 0)
	valLbl.Size = UDim2.new(0.45, 0, 0, 15)
	valLbl.BackgroundTransparency = 1
	valLbl.FontFace = FONT_BOLD
	valLbl.TextSize = 12
	valLbl.TextXAlignment = Enum.TextXAlignment.Right
	if delta > 0 then
		valLbl.TextColor3 = GREEN_DELTA
		valLbl.Text = string.format("%d  (+%d)", candidateVal, delta)
	elseif delta < 0 then
		valLbl.TextColor3 = Color3.fromRGB(255, 120, 120)
		valLbl.Text = string.format("%d  (%d)", candidateVal, delta)
	else
		valLbl.TextColor3 = TEXT_MAIN
		valLbl.Text = tostring(candidateVal)
	end
	valLbl.Parent = row

	local track = Instance.new("Frame")
	track.Position = UDim2.fromOffset(0, 19)
	track.Size = UDim2.new(1, 0, 0, 10)
	track.BackgroundColor3 = Color3.fromRGB(34, 42, 58)
	track.BorderSizePixel = 0
	track.Parent = row
	local tc = Instance.new("UICorner")
	tc.CornerRadius = UDim.new(1, 0)
	tc.Parent = track

	local basePct = math.clamp(math.min(equippedVal, candidateVal) / 100, 0, 1)
	local baseFill = Instance.new("Frame")
	baseFill.Size = UDim2.fromScale(basePct, 1)
	baseFill.BackgroundColor3 = CYAN
	baseFill.BorderSizePixel = 0
	baseFill.ZIndex = 2
	baseFill.Parent = track
	local bc = Instance.new("UICorner")
	bc.CornerRadius = UDim.new(1, 0)
	bc.Parent = baseFill

	-- Persistent bright emerald green delta segment showing exact upgrade gain!
	if delta > 0 then
		local greenTotalFill = Instance.new("Frame")
		greenTotalFill.Name = "GreenUpgradeDelta"
		greenTotalFill.Size = UDim2.fromScale(math.clamp(candidateVal / 100, 0, 1), 1)
		greenTotalFill.BackgroundColor3 = GREEN_DELTA
		greenTotalFill.BorderSizePixel = 0
		greenTotalFill.ZIndex = 1
		greenTotalFill.Parent = track
		local gc = Instance.new("UICorner")
		gc.CornerRadius = UDim.new(1, 0)
		gc.Parent = greenTotalFill
	end
end

local function invokeShopAction(cat: string, id: string)
	task.spawn(function()
		local ok, success, msg = pcall(function()
			return Remotes.ShopAction:InvokeServer(cat, id)
		end)
		if ok and type(msg) == "string" then
			showToast(msg, if success then "Mint" else "Gold")
		end
		if activeCategory then
			renderShopContents()
		end
	end)
end

renderShopContents = function()
	for _, c in listScroll:GetChildren() do
		if not c:IsA("UIListLayout") then
			c:Destroy()
		end
	end
	for _, c in detailPane:GetChildren() do
		if not c:IsA("UICorner") and not c:IsA("UIStroke") then
			c:Destroy()
		end
	end

	modalCoins.Text = "$" .. formatNumber(profile.Coins or 0)

	if activeCategory == "Weapons" then
		modalTitle.Text = "BLASTER ARMORY"
		local equippedDef = Config.getWeapon(profile.EquippedWeapon) or Config.Weapons[1]
		local selectedDef = Config.getWeapon(selectedItemId) or equippedDef

		for idx, w in Config.Weapons do
			local owned = profile.OwnedWeapons[w.Id] == true
			local isEquipped = (profile.EquippedWeapon == w.Id)
			local isSelected = (selectedDef.Id == w.Id)

			local btn = Instance.new("TextButton")
			btn.Name = "Weapon_" .. w.Id
			btn.LayoutOrder = idx
			btn.Size = UDim2.new(1, -8, 0, 54)
			btn.BackgroundColor3 = if isSelected then Color3.fromRGB(40, 56, 76) else BG_ROW
			btn.Text = ""
			btn.Parent = listScroll
			addCornerAndStroke(btn, 12, if isSelected then MINT else nil, if isSelected then 0.2 else 0.85)

			local nameL = Instance.new("TextLabel")
			nameL.Position = UDim2.fromOffset(14, 7)
			nameL.Size = UDim2.new(0.65, 0, 0, 20)
			nameL.BackgroundTransparency = 1
			nameL.FontFace = FONT_BOLD
			nameL.TextSize = 15
			nameL.TextColor3 = TEXT_MAIN
			nameL.TextXAlignment = Enum.TextXAlignment.Left
			nameL.Text = w.Name
			nameL.Parent = btn

			local subL = Instance.new("TextLabel")
			subL.Position = UDim2.fromOffset(14, 28)
			subL.Size = UDim2.new(0.68, 0, 0, 16)
			subL.BackgroundTransparency = 1
			subL.FontFace = FONT_MED
			subL.TextSize = 11
			subL.TextColor3 = TEXT_MUTED
			subL.TextXAlignment = Enum.TextXAlignment.Left
			subL.Text = w.Tagline
			subL.Parent = btn

			local badge = Instance.new("TextLabel")
			badge.AnchorPoint = Vector2.new(1, 0.5)
			badge.Position = UDim2.new(1, -12, 0.5, 0)
			badge.Size = UDim2.fromOffset(92, 24)
			badge.BackgroundTransparency = 1
			badge.FontFace = FONT_BOLD
			badge.TextSize = 13
			badge.TextXAlignment = Enum.TextXAlignment.Right
			if isEquipped then
				badge.TextColor3 = MINT
				badge.Text = "EQUIPPED"
			elseif owned then
				badge.TextColor3 = CYAN
				badge.Text = "OWNED"
			else
				badge.TextColor3 = GOLD
				badge.Text = "$" .. formatNumber(w.CostCoins)
			end
			badge.Parent = btn

			btn.Activated:Connect(function()
				selectedItemId = w.Id
				renderShopContents()
			end)
		end

		-- Detail Pane with Persistent Green +Stat Delta Bars!
		local dTitle = Instance.new("TextLabel")
		dTitle.Position = UDim2.fromOffset(18, 16)
		dTitle.Size = UDim2.new(1, -36, 0, 24)
		dTitle.BackgroundTransparency = 1
		dTitle.FontFace = FONT_BOLD
		dTitle.TextSize = 19
		dTitle.TextColor3 = TEXT_MAIN
		dTitle.TextXAlignment = Enum.TextXAlignment.Left
		dTitle.Text = selectedDef.Name
		dTitle.Parent = detailPane

		local dSub = Instance.new("TextLabel")
		dSub.Position = UDim2.fromOffset(18, 42)
		dSub.Size = UDim2.new(1, -36, 0, 18)
		dSub.BackgroundTransparency = 1
		dSub.FontFace = FONT_MED
		dSub.TextSize = 12
		dSub.TextColor3 = TEXT_MUTED
		dSub.TextXAlignment = Enum.TextXAlignment.Left
		dSub.Text = string.format("Unlocks at Lv.%d  •  %s", selectedDef.MinLevel, selectedDef.Tagline)
		dSub.Parent = detailPane

		createStatComparisonRow(detailPane, 74, "FIREPOWER", equippedDef.Stats.Power, selectedDef.Stats.Power)
		createStatComparisonRow(detailPane, 118, "FIRE RATE", equippedDef.Stats.FireRate, selectedDef.Stats.FireRate)
		createStatComparisonRow(detailPane, 162, "RANGE", equippedDef.Stats.Range, selectedDef.Stats.Range)
		createStatComparisonRow(detailPane, 206, "HANDLING", equippedDef.Stats.Handling, selectedDef.Stats.Handling)

		local owned = profile.OwnedWeapons[selectedDef.Id] == true
		local isEquipped = (profile.EquippedWeapon == selectedDef.Id)

		local actionBtn = Instance.new("TextButton")
		actionBtn.Name = "PrimaryActionButton"
		actionBtn.Position = UDim2.fromOffset(18, if selectedDef.GamePassId and not owned then 258 else 296)
		actionBtn.Size = UDim2.new(1, -36, 0, 44)
		actionBtn.FontFace = FONT_BOLD
		actionBtn.TextSize = 15
		actionBtn.Parent = detailPane
		addCornerAndStroke(actionBtn, 12)

		if isEquipped then
			actionBtn.BackgroundColor3 = BG_ROW
			actionBtn.TextColor3 = MINT
			actionBtn.Text = "✓ CURRENTLY EQUIPPED"
		elseif owned then
			actionBtn.BackgroundColor3 = MINT
			actionBtn.TextColor3 = Color3.fromRGB(12, 22, 20)
			actionBtn.Text = "EQUIP BLASTER"
			actionBtn.Activated:Connect(function()
				invokeShopAction("Weapon", selectedDef.Id)
			end)
		else
			actionBtn.BackgroundColor3 = GOLD
			actionBtn.TextColor3 = Color3.fromRGB(24, 18, 6)
			actionBtn.Text = string.format("UNLOCK  •  %s COINS", formatNumber(selectedDef.CostCoins))
			actionBtn.Activated:Connect(function()
				invokeShopAction("Weapon", selectedDef.Id)
			end)
		end

		if selectedDef.GamePassId and not owned then
			local robuxBtn = Instance.new("TextButton")
			robuxBtn.Name = "RobuxUnlockButton"
			robuxBtn.Position = UDim2.fromOffset(18, 308)
			robuxBtn.Size = UDim2.new(1, -36, 0, 40)
			robuxBtn.BackgroundColor3 = CYAN
			robuxBtn.FontFace = FONT_BOLD
			robuxBtn.TextSize = 14
			robuxBtn.TextColor3 = Color3.fromRGB(10, 20, 30)
			robuxBtn.Text = string.format("INSTANT UNLOCK  •  %d R$", selectedDef.PriceRobux or 399)
			robuxBtn.Parent = detailPane
			addCornerAndStroke(robuxBtn, 12)
			robuxBtn.Activated:Connect(function()
				MarketplaceService:PromptGamePassPurchase(player, selectedDef.GamePassId :: number)
			end)
		end

	elseif activeCategory == "Vehicles" then
		modalTitle.Text = "VEHICLE GARAGE"
		local equippedDef = Config.getVehicle(profile.EquippedVehicle) or Config.Vehicles[1]
		local selectedDef = Config.getVehicle(selectedItemId) or equippedDef

		for idx, v in Config.Vehicles do
			local owned = profile.OwnedVehicles[v.Id] == true
			local isEquipped = (profile.EquippedVehicle == v.Id)
			local isSelected = (selectedDef.Id == v.Id)

			local btn = Instance.new("TextButton")
			btn.Name = "Vehicle_" .. v.Id
			btn.LayoutOrder = idx
			btn.Size = UDim2.new(1, -8, 0, 54)
			btn.BackgroundColor3 = if isSelected then Color3.fromRGB(40, 56, 76) else BG_ROW
			btn.Text = ""
			btn.Parent = listScroll
			addCornerAndStroke(btn, 12, if isSelected then MINT else nil, if isSelected then 0.2 else 0.85)

			local nameL = Instance.new("TextLabel")
			nameL.Position = UDim2.fromOffset(14, 7)
			nameL.Size = UDim2.new(0.65, 0, 0, 20)
			nameL.BackgroundTransparency = 1
			nameL.FontFace = FONT_BOLD
			nameL.TextSize = 15
			nameL.TextColor3 = TEXT_MAIN
			nameL.TextXAlignment = Enum.TextXAlignment.Left
			nameL.Text = v.Name
			nameL.Parent = btn

			local subL = Instance.new("TextLabel")
			subL.Position = UDim2.fromOffset(14, 28)
			subL.Size = UDim2.new(0.68, 0, 0, 16)
			subL.BackgroundTransparency = 1
			subL.FontFace = FONT_MED
			subL.TextSize = 11
			subL.TextColor3 = TEXT_MUTED
			subL.TextXAlignment = Enum.TextXAlignment.Left
			subL.Text = string.format("%d MPH  •  %s", v.TopMph, v.Tagline)
			subL.Parent = btn

			local badge = Instance.new("TextLabel")
			badge.AnchorPoint = Vector2.new(1, 0.5)
			badge.Position = UDim2.new(1, -12, 0.5, 0)
			badge.Size = UDim2.fromOffset(92, 24)
			badge.BackgroundTransparency = 1
			badge.FontFace = FONT_BOLD
			badge.TextSize = 13
			badge.TextXAlignment = Enum.TextXAlignment.Right
			if isEquipped then
				badge.TextColor3 = MINT
				badge.Text = "SELECTED"
			elseif owned then
				badge.TextColor3 = CYAN
				badge.Text = "OWNED"
			else
				badge.TextColor3 = GOLD
				badge.Text = "$" .. formatNumber(v.CostCoins)
			end
			badge.Parent = btn

			btn.Activated:Connect(function()
				selectedItemId = v.Id
				renderShopContents()
			end)
		end

		local dTitle = Instance.new("TextLabel")
		dTitle.Position = UDim2.fromOffset(18, 16)
		dTitle.Size = UDim2.new(1, -36, 0, 24)
		dTitle.BackgroundTransparency = 1
		dTitle.FontFace = FONT_BOLD
		dTitle.TextSize = 19
		dTitle.TextColor3 = TEXT_MAIN
		dTitle.TextXAlignment = Enum.TextXAlignment.Left
		dTitle.Text = selectedDef.Name
		dTitle.Parent = detailPane

		local dSub = Instance.new("TextLabel")
		dSub.Position = UDim2.fromOffset(18, 42)
		dSub.Size = UDim2.new(1, -36, 0, 18)
		dSub.BackgroundTransparency = 1
		dSub.FontFace = FONT_MED
		dSub.TextSize = 12
		dSub.TextColor3 = TEXT_MUTED
		dSub.TextXAlignment = Enum.TextXAlignment.Left
		dSub.Text = string.format("Lv.%d  •  %d MPH  •  %d Ram DMG", selectedDef.MinLevel, selectedDef.TopMph, selectedDef.RamDamage)
		dSub.Parent = detailPane

		createStatComparisonRow(detailPane, 74, "TOP SPEED", equippedDef.Stats.Speed, selectedDef.Stats.Speed)
		createStatComparisonRow(detailPane, 118, "CHASSIS ARMOR", equippedDef.Stats.Armor, selectedDef.Stats.Armor)
		createStatComparisonRow(detailPane, 162, "RAMMING POWER", equippedDef.Stats.Ramming, selectedDef.Stats.Ramming)
		createStatComparisonRow(detailPane, 206, "HANDLING", equippedDef.Stats.Handling, selectedDef.Stats.Handling)

		local owned = profile.OwnedVehicles[selectedDef.Id] == true
		local isEquipped = (profile.EquippedVehicle == selectedDef.Id)

		local actionBtn = Instance.new("TextButton")
		actionBtn.Name = "PrimaryActionButton"
		actionBtn.Position = UDim2.fromOffset(18, if selectedDef.GamePassId and not owned then 258 else 296)
		actionBtn.Size = UDim2.new(1, -36, 0, 44)
		actionBtn.FontFace = FONT_BOLD
		actionBtn.TextSize = 15
		actionBtn.Parent = detailPane
		addCornerAndStroke(actionBtn, 12)

		if isEquipped then
			actionBtn.BackgroundColor3 = BG_ROW
			actionBtn.TextColor3 = MINT
			actionBtn.Text = "✓ ACTIVE VEHICLE"
		elseif owned then
			actionBtn.BackgroundColor3 = MINT
			actionBtn.TextColor3 = Color3.fromRGB(12, 22, 20)
			actionBtn.Text = "SELECT VEHICLE"
			actionBtn.Activated:Connect(function()
				invokeShopAction("Vehicle", selectedDef.Id)
			end)
		else
			actionBtn.BackgroundColor3 = GOLD
			actionBtn.TextColor3 = Color3.fromRGB(24, 18, 6)
			actionBtn.Text = string.format("UNLOCK  •  %s COINS", formatNumber(selectedDef.CostCoins))
			actionBtn.Activated:Connect(function()
				invokeShopAction("Vehicle", selectedDef.Id)
			end)
		end

		if selectedDef.GamePassId and not owned then
			local robuxBtn = Instance.new("TextButton")
			robuxBtn.Name = "RobuxUnlockButton"
			robuxBtn.Position = UDim2.fromOffset(18, 308)
			robuxBtn.Size = UDim2.new(1, -36, 0, 40)
			robuxBtn.BackgroundColor3 = CYAN
			robuxBtn.FontFace = FONT_BOLD
			robuxBtn.TextSize = 14
			robuxBtn.TextColor3 = Color3.fromRGB(10, 20, 30)
			robuxBtn.Text = string.format("INSTANT UNLOCK  •  %d R$", selectedDef.PriceRobux or 249)
			robuxBtn.Parent = detailPane
			addCornerAndStroke(robuxBtn, 12)
			robuxBtn.Activated:Connect(function()
				MarketplaceService:PromptGamePassPurchase(player, selectedDef.GamePassId :: number)
			end)
		end

	elseif activeCategory == "Upgrades" then
		modalTitle.Text = "ARMOR VESTS & CORE UPGRADES"

		-- Left list: 5 Armor Vests
		for idx, a in Config.Armors do
			local owned = profile.OwnedArmors[a.Id] == true
			local isEquipped = (profile.EquippedArmor == a.Id)
			local btn = Instance.new("TextButton")
			btn.Name = "Armor_" .. a.Id
			btn.LayoutOrder = idx
			btn.Size = UDim2.new(1, -8, 0, 62)
			btn.BackgroundColor3 = if isEquipped then Color3.fromRGB(36, 56, 68) else BG_ROW
			btn.Text = ""
			btn.Parent = listScroll
			addCornerAndStroke(btn, 12, if isEquipped then MINT else nil, if isEquipped then 0.25 else 0.85)

			local nameL = Instance.new("TextLabel")
			nameL.Position = UDim2.fromOffset(14, 8)
			nameL.Size = UDim2.new(0.62, 0, 0, 20)
			nameL.BackgroundTransparency = 1
			nameL.FontFace = FONT_BOLD
			nameL.TextSize = 15
			nameL.TextColor3 = TEXT_MAIN
			nameL.TextXAlignment = Enum.TextXAlignment.Left
			nameL.Text = string.format("%s (+%d HP)", a.Name, a.BonusHealth)
			nameL.Parent = btn

			local subL = Instance.new("TextLabel")
			subL.Position = UDim2.fromOffset(14, 31)
			subL.Size = UDim2.new(0.64, 0, 0, 18)
			subL.BackgroundTransparency = 1
			subL.FontFace = FONT_MED
			subL.TextSize = 11
			subL.TextColor3 = TEXT_MUTED
			subL.TextXAlignment = Enum.TextXAlignment.Left
			subL.Text = string.format("Lv.%d  •  %s", a.MinLevel, a.Tagline)
			subL.Parent = btn

			local actLbl = Instance.new("TextLabel")
			actLbl.AnchorPoint = Vector2.new(1, 0.5)
			actLbl.Position = UDim2.new(1, -12, 0.5, 0)
			actLbl.Size = UDim2.fromOffset(96, 26)
			actLbl.BackgroundTransparency = 1
			actLbl.FontFace = FONT_BOLD
			actLbl.TextSize = 13
			actLbl.TextXAlignment = Enum.TextXAlignment.Right
			if isEquipped then
				actLbl.TextColor3 = MINT
				actLbl.Text = "EQUIPPED"
			elseif owned then
				actLbl.TextColor3 = CYAN
				actLbl.Text = "EQUIP"
			else
				actLbl.TextColor3 = GOLD
				actLbl.Text = "$" .. formatNumber(a.CostCoins)
			end
			actLbl.Parent = btn

			btn.Activated:Connect(function()
				invokeShopAction("Armor", a.Id)
			end)
		end

		-- Right Pane: 3x10 Core Upgrade Tracks
		local uHeader = Instance.new("TextLabel")
		uHeader.Position = UDim2.fromOffset(18, 14)
		uHeader.Size = UDim2.new(1, -36, 0, 24)
		uHeader.BackgroundTransparency = 1
		uHeader.FontFace = FONT_BOLD
		uHeader.TextSize = 17
		uHeader.TextColor3 = TEXT_MAIN
		uHeader.TextXAlignment = Enum.TextXAlignment.Left
		uHeader.Text = "DEFENDER TECH UPGRADES"
		uHeader.Parent = detailPane

		for idx, track in Config.UpgradeTracks do
			local curLv = (profile.Upgrades and profile.Upgrades[track.Id]) or 0
			local cardY = 48 + (idx - 1) * 100
			local tCard = Instance.new("Frame")
			tCard.Position = UDim2.fromOffset(16, cardY)
			tCard.Size = UDim2.new(1, -32, 0, 90)
			tCard.BackgroundColor3 = BG_ROW
			tCard.Parent = detailPane
			addCornerAndStroke(tCard, 12)

			local tName = Instance.new("TextLabel")
			tName.Position = UDim2.fromOffset(12, 8)
			tName.Size = UDim2.new(0.62, 0, 0, 20)
			tName.BackgroundTransparency = 1
			tName.FontFace = FONT_BOLD
			tName.TextSize = 14
			tName.TextColor3 = TEXT_MAIN
			tName.TextXAlignment = Enum.TextXAlignment.Left
			tName.Text = string.format("%s  (Lv.%d/%d)", track.Name, curLv, track.MaxLevel)
			tName.Parent = tCard

			local tDesc = Instance.new("TextLabel")
			tDesc.Position = UDim2.fromOffset(12, 28)
			tDesc.Size = UDim2.new(0.62, 0, 0, 16)
			tDesc.BackgroundTransparency = 1
			tDesc.FontFace = FONT_MED
			tDesc.TextSize = 11
			tDesc.TextColor3 = MINT
			tDesc.TextXAlignment = Enum.TextXAlignment.Left
			tDesc.Text = track.PerLevelLabel
			tDesc.Parent = tCard

			local barBg = Instance.new("Frame")
			barBg.Position = UDim2.fromOffset(12, 56)
			barBg.Size = UDim2.new(0.56, 0, 0, 10)
			barBg.BackgroundColor3 = BG_DARK
			barBg.Parent = tCard
			local bc = Instance.new("UICorner")
			bc.CornerRadius = UDim.new(1, 0)
			bc.Parent = barBg

			local barFill = Instance.new("Frame")
			barFill.Size = UDim2.fromScale(curLv / track.MaxLevel, 1)
			barFill.BackgroundColor3 = MINT
			barFill.Parent = barBg
			local bfc = Instance.new("UICorner")
			bfc.CornerRadius = UDim.new(1, 0)
			bfc.Parent = barFill

			local upBtn = Instance.new("TextButton")
			upBtn.Name = "Upgrade_" .. track.Id
			upBtn.AnchorPoint = Vector2.new(1, 0.5)
			upBtn.Position = UDim2.new(1, -10, 0.5, 0)
			upBtn.Size = UDim2.fromOffset(102, 42)
			upBtn.FontFace = FONT_BOLD
			upBtn.TextSize = 13
			upBtn.Parent = tCard
			addCornerAndStroke(upBtn, 10)

			if curLv >= track.MaxLevel then
				upBtn.BackgroundColor3 = BG_DARK
				upBtn.TextColor3 = MINT
				upBtn.Text = "MAXED"
			else
				local cost = Config.getUpgradeCost(track.Id, curLv)
				upBtn.BackgroundColor3 = GOLD
				upBtn.TextColor3 = Color3.fromRGB(24, 18, 6)
				upBtn.Text = "$" .. formatNumber(cost)
				upBtn.Activated:Connect(function()
					invokeShopAction("Upgrade", track.Id)
				end)
			end
		end

	elseif activeCategory == "VIP" then
		modalTitle.Text = "VIP PASSES & INSTANT ROBUX SUPPLY"

		local selectedOffer = Config.VipOffers[1]
		for _, off in Config.VipOffers do
			if off.Id == selectedItemId then
				selectedOffer = off
				break
			end
		end

		for idx, off in Config.VipOffers do
			local ownedPass = (off.Kind == "GamePass") and (profile.OwnedPasses and profile.OwnedPasses[off.Id] == true)
			local isSelected = (off.Id == selectedOffer.Id)

			local btn = Instance.new("TextButton")
			btn.Name = "VIP_" .. off.Id
			btn.LayoutOrder = idx
			btn.Size = UDim2.new(1, -8, 0, 52)
			btn.BackgroundColor3 = if isSelected then Color3.fromRGB(40, 56, 76) else BG_ROW
			btn.Text = ""
			btn.Parent = listScroll
			addCornerAndStroke(btn, 12, if isSelected then CYAN else nil, if isSelected then 0.2 else 0.85)

			local nameL = Instance.new("TextLabel")
			nameL.Position = UDim2.fromOffset(14, 7)
			nameL.Size = UDim2.new(0.66, 0, 0, 20)
			nameL.BackgroundTransparency = 1
			nameL.FontFace = FONT_BOLD
			nameL.TextSize = 14
			nameL.TextColor3 = TEXT_MAIN
			nameL.TextXAlignment = Enum.TextXAlignment.Left
			nameL.Text = off.Name
			nameL.Parent = btn

			local subL = Instance.new("TextLabel")
			subL.Position = UDim2.fromOffset(14, 27)
			subL.Size = UDim2.new(0.66, 0, 0, 16)
			subL.BackgroundTransparency = 1
			subL.FontFace = FONT_MED
			subL.TextSize = 11
			subL.TextColor3 = CYAN
			subL.TextXAlignment = Enum.TextXAlignment.Left
			subL.Text = off.Badge
			subL.Parent = btn

			local priceB = Instance.new("TextButton")
			priceB.Name = "QuickBuy_" .. off.Id
			priceB.AnchorPoint = Vector2.new(1, 0.5)
			priceB.Position = UDim2.new(1, -10, 0.5, 0)
			priceB.Size = UDim2.fromOffset(86, 32)
			priceB.FontFace = FONT_BOLD
			priceB.TextSize = 13
			priceB.Parent = btn
			addCornerAndStroke(priceB, 8)

			if ownedPass then
				priceB.BackgroundColor3 = BG_DARK
				priceB.TextColor3 = MINT
				priceB.Text = "OWNED"
			else
				priceB.BackgroundColor3 = CYAN
				priceB.TextColor3 = Color3.fromRGB(10, 20, 30)
				priceB.Text = tostring(off.PriceRobux) .. " R$"
				priceB.Activated:Connect(function()
					selectedItemId = off.Id
					if off.Kind == "GamePass" then
						MarketplaceService:PromptGamePassPurchase(player, off.RobloxId)
					else
						MarketplaceService:PromptProductPurchase(player, off.RobloxId)
					end
				end)
			end

			btn.Activated:Connect(function()
				selectedItemId = off.Id
				renderShopContents()
			end)
		end

		-- VIP Detail Card + Direct Client MarketplaceService Prompt Button!
		local badgeL = Instance.new("TextLabel")
		badgeL.Position = UDim2.fromOffset(18, 22)
		badgeL.Size = UDim2.new(1, -36, 0, 20)
		badgeL.BackgroundTransparency = 1
		badgeL.FontFace = FONT_BOLD
		badgeL.TextSize = 13
		badgeL.TextColor3 = CYAN
		badgeL.TextXAlignment = Enum.TextXAlignment.Left
		badgeL.Text = selectedOffer.Badge
		badgeL.Parent = detailPane

		local dTitle = Instance.new("TextLabel")
		dTitle.Position = UDim2.fromOffset(18, 46)
		dTitle.Size = UDim2.new(1, -36, 0, 28)
		dTitle.BackgroundTransparency = 1
		dTitle.FontFace = FONT_BOLD
		dTitle.TextSize = 21
		dTitle.TextColor3 = TEXT_MAIN
		dTitle.TextXAlignment = Enum.TextXAlignment.Left
		dTitle.Text = selectedOffer.Name
		dTitle.Parent = detailPane

		local dDesc = Instance.new("TextLabel")
		dDesc.Position = UDim2.fromOffset(18, 86)
		dDesc.Size = UDim2.new(1, -36, 0, 90)
		dDesc.BackgroundTransparency = 1
		dDesc.FontFace = FONT_MED
		dDesc.TextSize = 14
		dDesc.TextColor3 = TEXT_MUTED
		dDesc.TextWrapped = true
		dDesc.TextXAlignment = Enum.TextXAlignment.Left
		dDesc.TextYAlignment = Enum.TextYAlignment.Top
		dDesc.Text = selectedOffer.Tagline
		dDesc.Parent = detailPane

		local ownedPass = (selectedOffer.Kind == "GamePass") and (profile.OwnedPasses and profile.OwnedPasses[selectedOffer.Id] == true)
		local buyBtn = Instance.new("TextButton")
		buyBtn.Name = "PurchaseRobuxButton"
		buyBtn.Position = UDim2.fromOffset(18, 292)
		buyBtn.Size = UDim2.new(1, -36, 0, 48)
		buyBtn.FontFace = FONT_BOLD
		buyBtn.TextSize = 16
		buyBtn.Parent = detailPane
		addCornerAndStroke(buyBtn, 12)

		if ownedPass then
			buyBtn.BackgroundColor3 = BG_ROW
			buyBtn.TextColor3 = MINT
			buyBtn.Text = "✓ OWNED"
		else
			buyBtn.BackgroundColor3 = CYAN
			buyBtn.TextColor3 = Color3.fromRGB(10, 20, 30)
			buyBtn.Text = string.format("UNLOCK WITH ROBUX  •  %d R$", selectedOffer.PriceRobux)
			buyBtn.Activated:Connect(function()
				if selectedOffer.Kind == "GamePass" then
					MarketplaceService:PromptGamePassPurchase(player, selectedOffer.RobloxId)
				else
					MarketplaceService:PromptProductPurchase(player, selectedOffer.RobloxId)
				end
			end)
		end
	end
end

--------------------------------------------------------------------------------
-- Booth Zone Detection (Clean Hysteresis: Never Traps Player After Closing!)
--------------------------------------------------------------------------------

type KioskZone = { Key: string, Category: ShopCategory, Pad: BasePart, Radius: number }
local kioskZones: { KioskZone } = {}

task.spawn(function()
	local lobby = coreWorld:WaitForChild("Lobby", 10)
	local kiosks = lobby and lobby:WaitForChild("Kiosks", 10)
	if kiosks then
		for _, catName in { "Weapons", "Vehicles", "Upgrades", "VIP" } do
			local k = kiosks:FindFirstChild(catName)
			local zp = k and k:FindFirstChild("ZonePad") :: BasePart?
			if zp then
				table.insert(kioskZones, {
					Key = "Lobby_" .. catName,
					Category = catName :: ShopCategory,
					Pad = zp,
					Radius = 5.8,
				})
			end
		end
	end
	local sh = coreWorld:WaitForChild("SafeHouse", 10)
	if sh then
		local sw = sh:FindFirstChild("SafeWeaponsZone") :: BasePart?
		local su = sh:FindFirstChild("SafeUpgradesZone") :: BasePart?
		if sw then
			table.insert(kioskZones, { Key = "Safe_Weapons", Category = "Weapons", Pad = sw, Radius = 3.4 })
		end
		if su then
			table.insert(kioskZones, { Key = "Safe_Upgrades", Category = "Upgrades", Pad = su, Radius = 3.4 })
		end
	end
end)

task.spawn(function()
	while true do
		task.wait(0.12)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local hum = character and character:FindFirstChildOfClass("Humanoid")
		if not root or not hum or hum.Health <= 0 or hum.Sit or player:GetAttribute("PlayingIntro") == true then
			currentZoneKey = nil
			if activeCategory then
				closeShop(false)
			end
			continue
		end

		local insideZone: KioskZone? = nil
		for _, z in kioskZones do
			local d = root.Position - z.Pad.Position
			if Vector3.new(d.X, 0, d.Z).Magnitude <= z.Radius and math.abs(d.Y) <= 7.0 then
				insideZone = z
				break
			end
		end

		if not insideZone then
			currentZoneKey = nil
			dismissedZoneKey = nil
			if activeCategory then
				closeShop(false)
			end
		else
			currentZoneKey = insideZone.Key
			if dismissedZoneKey ~= insideZone.Key then
				if activeCategory ~= insideZone.Category then
					openShop(insideZone.Category)
				end
			end
		end

		-- Toggle Quick Call Car button visibility
		local loc = player:GetAttribute("Location") or "Lobby"
		callCarBtn.Visible = (loc == "City" and not hum.Sit and not shopBackdrop.Visible)
	end
end)

UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if shopBackdrop.Visible and (input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB) then
		closeShop(true)
		return
	end
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.C and player:GetAttribute("Location") == "City" then
		Remotes.VehicleAction:FireServer("SpawnVehicle")
	end
end)

--------------------------------------------------------------------------------
-- HUD State Sync (Profile + Wave + Civic + Boss + Mothership)
--------------------------------------------------------------------------------

local function refreshDefenderPill()
	local coins = tonumber(player:GetAttribute("Coins")) or profile.Coins or 0
	local level = tonumber(player:GetAttribute("Level")) or profile.Level or 1
	local xp = tonumber(player:GetAttribute("XP")) or profile.XP or 0
	local nextXp = tonumber(player:GetAttribute("NextXP")) or Config.getXpForNextLevel(level)
	local rank = tostring(player:GetAttribute("RankTitle") or Config.getRankTitle(level))

	defenderPill.Visible = (player:GetAttribute("PlayingIntro") ~= true)
	coinLabel.Text = "$" .. formatNumber(coins)
	levelLabel.Text = string.format("LV. %d  •  %s", level, rank)
	TweenService:Create(xpBarFill, TweenInfo.new(0.22), {
		Size = UDim2.fromScale(math.clamp(xp / math.max(1, nextXp), 0.04, 1), 1),
	}):Play()
end

local function refreshTopCenterHud()
	if player:GetAttribute("PlayingIntro") == true then
		statusPill.Visible = false
		subObjectivePill.Visible = false
		bossBarFrame.Visible = false
		return
	end

	statusPill.Visible = true
	local loc = player:GetAttribute("Location") or "Lobby"

	if loc == "Lobby" then
		statusText.Text = 'LEO\'S CITY DEFENSE   <font color="#6EF2BC">STEP ON SQUAD POD</font>'
		subObjectivePill.Visible = false
		bossBarFrame.Visible = false
		return
	end

	if loc == "Spaceship" then
		local stage = tostring(coreShared:GetAttribute("SpaceshipStageText") or "ESCAPE THE ALIEN MOTHERSHIP")
		statusText.Text = string.format('<font color="#58D6FF">%s</font>', stage)
		subObjectivePill.Visible = false
		bossBarFrame.Visible = false
		return
	end

	-- In Leo's City
	local phase = tostring(coreShared:GetAttribute("Phase") or "Waiting")
	local wave = tonumber(coreShared:GetAttribute("Wave")) or 0
	local left = tonumber(coreShared:GetAttribute("AliensLeft")) or 0
	local cd = tonumber(coreShared:GetAttribute("Countdown")) or 0

	if player:GetAttribute("InSafeHouse") == true then
		statusText.Text = string.format('SAFE HOUSE SHELTER   <font color="#6EF2BC">HEALING • WAVE %d</font>', math.max(1, wave))
	elseif phase == "Wave" then
		statusText.Text = string.format('WAVE %d   <font color="#6EF2BC">%d ALIENS LEFT</font>', wave, left)
	elseif phase == "Intermission" and cd > 0 then
		statusText.Text = string.format('NEXT WAVE %d IN   <font color="#6EF2BC">%ds</font>', wave, cd)
	else
		statusText.Text = 'DEFEND LEO\'S CITY   <font color="#6EF2BC">GET READY</font>'
	end

	local civicActive = coreShared:GetAttribute("CivicActive") == true
	local civicTitle = tostring(coreShared:GetAttribute("CivicTitle") or "")
	if civicActive and civicTitle ~= "" then
		subObjectivePill.Visible = true
		subObjectiveText.Text = "★ " .. civicTitle
	else
		subObjectivePill.Visible = false
	end

	local bossActive = coreShared:GetAttribute("BossActive") == true
	if bossActive then
		bossBarFrame.Visible = true
		local bName = tostring(coreShared:GetAttribute("BossName") or "ALIEN OVERLORD")
		local bHp = tonumber(coreShared:GetAttribute("BossHP")) or 0
		local bMax = math.max(1, tonumber(coreShared:GetAttribute("BossMaxHP")) or 1)
		bossFill.Size = UDim2.fromScale(math.clamp(bHp / bMax, 0, 1), 1)
		bossLabel.Text = string.format("%s   %d / %d", bName, bHp, bMax)
	else
		bossBarFrame.Visible = false
	end
end

Remotes.ProfileUpdated.OnClientEvent:Connect(function(newData: any)
	if type(newData) == "table" then
		profile = newData
		refreshDefenderPill()
		if activeCategory and shopBackdrop.Visible then
			renderShopContents()
		end
	end
end)

task.spawn(function()
	local ok, fetched = pcall(function()
		return Remotes.GetProfile:InvokeServer()
	end)
	if ok and type(fetched) == "table" then
		profile = fetched
		refreshDefenderPill()
	end
end)

for _, attr in { "Coins", "Level", "XP", "NextXP", "RankTitle", "Location", "PlayingIntro", "InSafeHouse" } do
	player:GetAttributeChangedSignal(attr):Connect(function()
		refreshDefenderPill()
		refreshTopCenterHud()
	end)
end

for _, attr in {
	"Phase",
	"Wave",
	"AliensLeft",
	"Countdown",
	"CivicActive",
	"CivicTitle",
	"BossActive",
	"BossName",
	"BossHP",
	"BossMaxHP",
	"SpaceshipStageText",
} do
	coreShared:GetAttributeChangedSignal(attr):Connect(refreshTopCenterHud)
end

refreshDefenderPill()
refreshTopCenterHud()

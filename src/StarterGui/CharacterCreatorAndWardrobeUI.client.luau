--!strict
--[[
	CharacterCreatorAndWardrobeUI.client.luau
	World of Destruction: Alien City Defense (Cloud Version 15)

	Toy-Sharp Slate-Blue, Golden-Yellow & Lime-Green Hero Defender Wardrobe ([G] / HUD Dock / Kiosk):
	  - Soft translucent backdrop (Transparency = 0.44 for Lighting.WODHangarModalBlur warm bokeh)
	  - Rounded Slate-Blue (#35465E) modal container, 18px radius, 3px dark navy (#161E2C) border
	  - Overlapping top-right Playful Red Square [X] close button (50x50px, #F25F5F, 12px radius)
	  - Warm Golden-Yellow (#F6C438) active category pills with dark ink text
	  - Vibrant Lime-Green (#76E034) Equip / Buy buttons & bold FredokaOne / GothamBlack titles
	  - Single zero-lag interactive 3D Character Showroom ViewportFrame
	  - 100% .Activated button bindings & pure 7-bit ASCII
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AvatarCatalog = require(Shared:WaitForChild("AvatarCatalog"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local getAvatarWardrobeRF = Remotes:WaitForChild("GetAvatarWardrobe") :: RemoteFunction
local equipAvatarItemRF = Remotes:WaitForChild("EquipAvatarItem") :: RemoteFunction
local purchaseAvatarItemRF = Remotes:WaitForChild("PurchaseAvatarItem") :: RemoteFunction
local applyCharacterPresetRE = Remotes:WaitForChild("ApplyCharacterPreset") :: RemoteEvent
local avatarUpdatedRE = Remotes:WaitForChild("AvatarUpdated") :: RemoteEvent
local openAvatarEditorRE = Remotes:WaitForChild("OpenAvatarEditor") :: RemoteEvent

local existingGui = playerGui:FindFirstChild("WorldOfDestructionWardrobeGui")
if existingGui then
	existingGui:Destroy()
end

local THEME = {
	Backdrop = Color3.fromRGB(12, 18, 28),
	ModalSlate = Color3.fromRGB(53, 70, 94), -- #35465E Primary modal surface
	HeaderWell = Color3.fromRGB(38, 51, 71), -- #263347 Recessed header & grid well
	CardSlate = Color3.fromRGB(70, 92, 124), -- #465C7C Elevated item card
	CardHover = Color3.fromRGB(82, 107, 142), -- #526B8E Hover slate
	StageBlue = Color3.fromRGB(86, 115, 154), -- #56739A Inner swatch showcase stage
	StageDark = Color3.fromRGB(43, 58, 80), -- #2B3A50 Recessed showroom / tile
	TrackNavy = Color3.fromRGB(28, 38, 54), -- #1C2636 Currency pill & deep well
	NavyBorder = Color3.fromRGB(22, 30, 44), -- #161E2C Crisp 2-3px dark navy border
	Gold = Color3.fromRGB(246, 196, 56), -- #F6C438 Active category pills & equipped highlight
	GoldLight = Color3.fromRGB(255, 222, 106),
	Lime = Color3.fromRGB(118, 224, 52), -- #76E034 Vibrant Equip / Buy CTA
	LimeHover = Color3.fromRGB(138, 238, 74),
	CloseRed = Color3.fromRGB(242, 95, 95), -- #F25F5F Playful red square [X] close button
	CloseHover = Color3.fromRGB(255, 118, 118),
	SkyCyan = Color3.fromRGB(92, 200, 255),
	LockedSlate = Color3.fromRGB(46, 60, 82),
	TextPrimary = Color3.fromRGB(255, 255, 255),
	TextSecondary = Color3.fromRGB(206, 220, 240),
	TextMuted = Color3.fromRGB(154, 172, 198),
	DarkInk = Color3.fromRGB(22, 30, 44),
}

local currentLoadout: AvatarCatalog.AvatarLoadout = AvatarCatalog.GetDefaultLoadout()
local unlockedItems: { [string]: boolean } = {}
local activeCategory = "Presets"
local showOnStartup = (player:GetAttribute("ShowCreatorOnStartup") == true)
local previewYaw = 22.0
local previewModel: Model? = nil

local function formatNumber(n: number): string
	local formatted = tostring(math.floor(math.max(0, n)))
	while true do
		local k
		formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1,%2")
		if k == 0 then
			break
		end
	end
	return formatted
end

local function getPlayerCash(): number
	local c = player:GetAttribute("Cash")
	if typeof(c) == "number" then
		return math.max(0, math.floor(c))
	end
	local ls = player:FindFirstChild("leaderstats")
	local val = ls and ls:FindFirstChild("Cash")
	if val and val:IsA("ValueBase") then
		return math.max(0, math.floor(tonumber((val :: any).Value) or 0))
	end
	return 0
end

local function isMonetizationUnlocked(): boolean
	local at = tonumber(player:GetAttribute("MonetizationUnlockedAt"))
	return type(at) == "number" and os.time() >= at
end

local RARITY_COLORS: { [string]: Color3 } = {
	Common = Color3.fromRGB(182, 198, 220),
	Uncommon = THEME.Lime,
	Rare = THEME.SkyCyan,
	Epic = Color3.fromRGB(202, 144, 255),
	Legendary = THEME.Gold,
}

local CATEGORY_ICONS: { [string]: string } = {
	Presets = "PRESET",
	Outfit = "OUTFIT",
	Headgear = "HELMET",
	BackAccessory = "PACK",
	HeldGear = "GEAR",
	AuraTrail = "AURA",
	SkinTone = "SKIN",
}

--------------------------------------------------------------------------------
-- ScreenGui & Soft Blurred Backdrop
--------------------------------------------------------------------------------
local PANEL_W = 944
local PANEL_H = 552

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "WorldOfDestructionWardrobeGui"
screenGui.ResetOnSpawn = false
screenGui.DisplayOrder = 58
screenGui.IgnoreGuiInset = true
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = playerGui

local function addCorner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function addStroke(parent: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = if transparency ~= nil then transparency else 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local function addTextStroke(parent: Instance, thickness: number?, color: Color3?, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.Color = color or THEME.NavyBorder
	s.Thickness = thickness or 1.7
	s.Transparency = if transparency ~= nil then transparency else 0
	s.Parent = parent
	return s
end

local function buildThickVectorCrossIcon(parent: GuiObject, barLen: number, barThick: number)
	for _, angle in ipairs({ 45, -45 }) do
		local shadow = Instance.new("Frame")
		shadow.Name = "CrossShadow"
		shadow.Size = UDim2.fromOffset(barLen + 2, barThick + 2)
		shadow.Position = UDim2.new(0.5, 0, 0.5, 2)
		shadow.AnchorPoint = Vector2.new(0.5, 0.5)
		shadow.Rotation = angle
		shadow.BackgroundColor3 = Color3.fromRGB(132, 34, 34)
		shadow.BorderSizePixel = 0
		shadow.Active = false
		shadow.ZIndex = parent.ZIndex + 1
		shadow.Parent = parent
		addCorner(shadow, math.floor((barThick + 2) * 0.5))
	end
	for _, angle in ipairs({ 45, -45 }) do
		local bar = Instance.new("Frame")
		bar.Name = "CrossBar"
		bar.Size = UDim2.fromOffset(barLen, barThick)
		bar.Position = UDim2.fromScale(0.5, 0.5)
		bar.AnchorPoint = Vector2.new(0.5, 0.5)
		bar.Rotation = angle
		bar.BackgroundColor3 = THEME.TextPrimary
		bar.BorderSizePixel = 0
		bar.Active = false
		bar.ZIndex = parent.ZIndex + 2
		bar.Parent = parent
		addCorner(bar, math.floor(barThick * 0.5))
	end
end

local backdrop = Instance.new("Frame")
backdrop.Name = "CreatorModal"
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = THEME.Backdrop
backdrop.BackgroundTransparency = 0.44
backdrop.BorderSizePixel = 0
backdrop.Active = true
backdrop.Visible = false
backdrop.Parent = screenGui

local outsideCloseBtn = Instance.new("TextButton")
outsideCloseBtn.Name = "BackdropSink"
outsideCloseBtn.Size = UDim2.fromScale(1, 1)
outsideCloseBtn.BackgroundTransparency = 1
outsideCloseBtn.Text = ""
outsideCloseBtn.AutoButtonColor = false
outsideCloseBtn.Selectable = false
outsideCloseBtn.Modal = true
outsideCloseBtn.ZIndex = 1
outsideCloseBtn.Parent = backdrop

local panel = Instance.new("Frame")
panel.Name = "MainPanel"
panel.Size = UDim2.fromOffset(PANEL_W, PANEL_H)
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.new(0.5, 0, 0.5, 28)
panel.BackgroundColor3 = THEME.ModalSlate
panel.BorderSizePixel = 0
panel.ClipsDescendants = false
panel.Active = true
panel.ZIndex = 2
panel.Parent = backdrop
addCorner(panel, 18)
addStroke(panel, THEME.NavyBorder, 3, 0)

-- Inert click-sink inside panel so clicks on modal padding never trigger outsideCloseBtn.Activated
local panelSurfaceSink = Instance.new("TextButton")
panelSurfaceSink.Name = "PanelSurfaceSink"
panelSurfaceSink.Size = UDim2.fromScale(1, 1)
panelSurfaceSink.BackgroundTransparency = 1
panelSurfaceSink.BorderSizePixel = 0
panelSurfaceSink.AutoButtonColor = false
panelSurfaceSink.Selectable = false
panelSurfaceSink.Text = ""
panelSurfaceSink.ZIndex = 2
panelSurfaceSink.Parent = panel

-- Overlapping Top-Right Playful Red Square [X] Close Button (50x50px, #F25F5F, 12px radius)
local closeBtn = Instance.new("TextButton")
closeBtn.Name = "CloseBtn"
closeBtn.AnchorPoint = Vector2.new(1, 0)
closeBtn.Position = UDim2.new(1, 10, 0, -10)
closeBtn.Size = UDim2.fromOffset(50, 50)
closeBtn.BackgroundColor3 = THEME.CloseRed
closeBtn.BorderSizePixel = 0
closeBtn.AutoButtonColor = false
closeBtn.Text = ""
closeBtn.ZIndex = 25
closeBtn.Parent = panel
addCorner(closeBtn, 12)
addStroke(closeBtn, THEME.NavyBorder, 3, 0)

local closeSheen = Instance.new("Frame")
closeSheen.Name = "TopSheen"
closeSheen.Size = UDim2.new(1, -12, 0, 6)
closeSheen.Position = UDim2.fromOffset(6, 4)
closeSheen.BackgroundColor3 = Color3.fromRGB(255, 176, 176)
closeSheen.BackgroundTransparency = 0.52
closeSheen.BorderSizePixel = 0
closeSheen.Active = false
closeSheen.ZIndex = 26
closeSheen.Parent = closeBtn
addCorner(closeSheen, 3)

buildThickVectorCrossIcon(closeBtn, 26, 7)

closeBtn.MouseEnter:Connect(function()
	closeBtn.BackgroundColor3 = THEME.CloseHover
end)
closeBtn.MouseLeave:Connect(function()
	closeBtn.BackgroundColor3 = THEME.CloseRed
end)

local panelScale = Instance.new("UIScale")
panelScale.Name = "ModalAutoScale"
panelScale.Scale = 1.0
panelScale.Parent = panel

local camScaleConn: RBXScriptConnection? = nil
local function updatePanelScale()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local vp = cam.ViewportSize
	if vp.X > 0 and vp.Y > 0 then
		local availW = math.max(320, vp.X - 56)
		local availH = math.max(240, vp.Y - 100)
		panelScale.Scale = math.clamp(math.min(availW / PANEL_W, availH / PANEL_H), 0.50, 1.04)

		local insetY = 58
		local ok, inset = pcall(function()
			return GuiService:GetGuiInset()
		end)
		if ok and typeof(inset) == "Vector2" and inset.Y > 0 then
			insetY = math.max(58, inset.Y)
		end
		local effScale = math.max(0.50, panelScale.Scale)
		local minCenterY = insetY + 18 + (PANEL_H * effScale) * 0.5
		local targetCenterY = math.max(minCenterY, vp.Y * 0.5 + 16)
		panel.Position = UDim2.new(0.5, 0, 0, math.floor(targetCenterY))
	end
end

local function bindCameraViewport()
	if camScaleConn then
		camScaleConn:Disconnect()
		camScaleConn = nil
	end
	local cam = Workspace.CurrentCamera
	if cam then
		camScaleConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(updatePanelScale)
		updatePanelScale()
	end
end
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCameraViewport)
bindCameraViewport()

--------------------------------------------------------------------------------
-- Header Bar
--------------------------------------------------------------------------------
local header = Instance.new("Frame")
header.Name = "Header"
header.Size = UDim2.new(1, -68, 0, 54)
header.Position = UDim2.fromOffset(16, 14)
header.BackgroundColor3 = THEME.HeaderWell
header.BorderSizePixel = 0
header.ZIndex = 3
header.Parent = panel
addCorner(header, 14)
addStroke(header, THEME.NavyBorder, 2.5, 0)

-- Stylized Suit/Hanger Emblem Badge
local emblemBadge = Instance.new("Frame")
emblemBadge.Size = UDim2.fromOffset(34, 34)
emblemBadge.Position = UDim2.fromOffset(12, 10)
emblemBadge.BackgroundColor3 = THEME.Gold
emblemBadge.BorderSizePixel = 0
emblemBadge.ZIndex = 4
emblemBadge.Parent = header
addCorner(emblemBadge, 9)
addStroke(emblemBadge, THEME.NavyBorder, 2, 0)

local emblemHead = Instance.new("Frame")
emblemHead.AnchorPoint = Vector2.new(0.5, 0)
emblemHead.Position = UDim2.new(0.5, 0, 0, 5)
emblemHead.Size = UDim2.fromOffset(10, 10)
emblemHead.BackgroundColor3 = THEME.DarkInk
emblemHead.BorderSizePixel = 0
emblemHead.ZIndex = 5
emblemHead.Parent = emblemBadge
addCorner(emblemHead, 5)

local emblemTorso = Instance.new("Frame")
emblemTorso.AnchorPoint = Vector2.new(0.5, 0)
emblemTorso.Position = UDim2.new(0.5, 0, 0, 17)
emblemTorso.Size = UDim2.fromOffset(20, 11)
emblemTorso.BackgroundColor3 = THEME.DarkInk
emblemTorso.BorderSizePixel = 0
emblemTorso.ZIndex = 5
emblemTorso.Parent = emblemBadge
addCorner(emblemTorso, 5)

local headerTitle = Instance.new("TextLabel")
headerTitle.Size = UDim2.fromOffset(360, 26)
headerTitle.Position = UDim2.fromOffset(56, 4)
headerTitle.BackgroundTransparency = 1
headerTitle.TextXAlignment = Enum.TextXAlignment.Left
headerTitle.Font = Enum.Font.FredokaOne
headerTitle.TextSize = 22
headerTitle.TextColor3 = THEME.Gold
headerTitle.Text = "DEFENDER WARDROBE"
headerTitle.ZIndex = 4
headerTitle.Parent = header
addTextStroke(headerTitle, 2.0, THEME.NavyBorder, 0)

local statusBanner = Instance.new("TextLabel")
statusBanner.Size = UDim2.fromOffset(420, 16)
statusBanner.Position = UDim2.fromOffset(56, 31)
statusBanner.BackgroundTransparency = 1
statusBanner.TextXAlignment = Enum.TextXAlignment.Left
statusBanner.Font = Enum.Font.GothamBold
statusBanner.TextSize = 11
statusBanner.TextColor3 = THEME.TextSecondary
statusBanner.Text = "OUTFITS, HELMETS & PASSIVE PERKS [G]"
statusBanner.ZIndex = 4
statusBanner.Parent = header

local vipBtn = Instance.new("TextButton")
vipBtn.Name = "VIPBundleBanner"
vipBtn.Size = UDim2.fromOffset(188, 36)
vipBtn.Position = UDim2.new(1, -356, 0.5, -18)
vipBtn.BackgroundColor3 = THEME.Gold
vipBtn.TextColor3 = THEME.DarkInk
vipBtn.Font = Enum.Font.FredokaOne
vipBtn.TextSize = 12
vipBtn.Text = "VIP BUNDLE (599 R$)"
vipBtn.Visible = false
vipBtn.ZIndex = 4
vipBtn.Parent = header
addCorner(vipBtn, 10)
addStroke(vipBtn, THEME.NavyBorder, 2, 0)

local cashPill = Instance.new("Frame")
cashPill.Size = UDim2.fromOffset(150, 36)
cashPill.Position = UDim2.new(1, -160, 0.5, -18)
cashPill.BackgroundColor3 = THEME.TrackNavy
cashPill.BorderSizePixel = 0
cashPill.ZIndex = 4
cashPill.Parent = header
addCorner(cashPill, 11)
addStroke(cashPill, THEME.NavyBorder, 2, 0)

local cashDot = Instance.new("Frame")
cashDot.Size = UDim2.fromOffset(12, 12)
cashDot.AnchorPoint = Vector2.new(0, 0.5)
cashDot.Position = UDim2.new(0, 11, 0.5, 0)
cashDot.BackgroundColor3 = THEME.Lime
cashDot.BorderSizePixel = 0
cashDot.ZIndex = 5
cashDot.Parent = cashPill
addCorner(cashDot, 6)

local cashLbl = Instance.new("TextLabel")
cashLbl.Size = UDim2.new(1, -32, 1, 0)
cashLbl.Position = UDim2.fromOffset(28, 0)
cashLbl.BackgroundTransparency = 1
cashLbl.Font = Enum.Font.FredokaOne
cashLbl.TextSize = 16
cashLbl.TextColor3 = THEME.Lime
cashLbl.TextXAlignment = Enum.TextXAlignment.Left
cashLbl.TextTruncate = Enum.TextTruncate.AtEnd
cashLbl.Text = "$350"
cashLbl.ZIndex = 5
cashLbl.Parent = cashPill
addTextStroke(cashLbl, 1.5, THEME.NavyBorder, 0)

--------------------------------------------------------------------------------
-- Left Column: Single High-Detail 3D Character Showroom ViewportFrame
--------------------------------------------------------------------------------
local previewCard = Instance.new("Frame")
previewCard.Size = UDim2.fromOffset(292, 460)
previewCard.Position = UDim2.fromOffset(16, 78)
previewCard.BackgroundColor3 = THEME.CardSlate
previewCard.BorderSizePixel = 0
previewCard.ZIndex = 3
previewCard.Parent = panel
addCorner(previewCard, 14)
addStroke(previewCard, THEME.NavyBorder, 2.5, 0)

local viewport = Instance.new("ViewportFrame")
viewport.Name = "CharacterShowroomViewport"
viewport.Size = UDim2.new(1, -20, 0, 286)
viewport.Position = UDim2.fromOffset(10, 10)
viewport.BackgroundColor3 = THEME.StageDark
viewport.Ambient = Color3.fromRGB(186, 200, 220)
viewport.LightColor = Color3.fromRGB(255, 252, 244)
viewport.LightDirection = Vector3.new(-0.8, -1.1, 0.9)
viewport.Active = true
viewport.ZIndex = 4
viewport.Parent = previewCard
addCorner(viewport, 11)
addStroke(viewport, THEME.NavyBorder, 2, 0)

local vpCam = Instance.new("Camera")
vpCam.FieldOfView = 40
vpCam.Parent = viewport
viewport.CurrentCamera = vpCam

local vpWorld = Instance.new("WorldModel")
vpWorld.Parent = viewport

local rotLeftBtn = Instance.new("TextButton")
rotLeftBtn.Size = UDim2.fromOffset(42, 32)
rotLeftBtn.Position = UDim2.fromOffset(16, 258)
rotLeftBtn.BackgroundColor3 = THEME.CardSlate
rotLeftBtn.TextColor3 = THEME.TextPrimary
rotLeftBtn.Font = Enum.Font.FredokaOne
rotLeftBtn.TextSize = 15
rotLeftBtn.Text = "<"
rotLeftBtn.ZIndex = 5
rotLeftBtn.Parent = previewCard
addCorner(rotLeftBtn, 8)
addStroke(rotLeftBtn, THEME.NavyBorder, 2, 0)
addTextStroke(rotLeftBtn, 1.4, THEME.NavyBorder, 0)

local randBtn = Instance.new("TextButton")
randBtn.Size = UDim2.fromOffset(166, 32)
randBtn.Position = UDim2.fromOffset(63, 258)
randBtn.BackgroundColor3 = THEME.Gold
randBtn.TextColor3 = THEME.DarkInk
randBtn.Font = Enum.Font.FredokaOne
randBtn.TextSize = 13
randBtn.Text = "RANDOMIZE"
randBtn.ZIndex = 5
randBtn.Parent = previewCard
addCorner(randBtn, 8)
addStroke(randBtn, THEME.NavyBorder, 2, 0)

local rotRightBtn = Instance.new("TextButton")
rotRightBtn.Size = UDim2.fromOffset(42, 32)
rotRightBtn.Position = UDim2.fromOffset(234, 258)
rotRightBtn.BackgroundColor3 = THEME.CardSlate
rotRightBtn.TextColor3 = THEME.TextPrimary
rotRightBtn.Font = Enum.Font.FredokaOne
rotRightBtn.TextSize = 15
rotRightBtn.Text = ">"
rotRightBtn.ZIndex = 5
rotRightBtn.Parent = previewCard
addCorner(rotRightBtn, 8)
addStroke(rotRightBtn, THEME.NavyBorder, 2, 0)
addTextStroke(rotRightBtn, 1.4, THEME.NavyBorder, 0)

local perksWell = Instance.new("Frame")
perksWell.Size = UDim2.new(1, -20, 0, 44)
perksWell.Position = UDim2.fromOffset(10, 304)
perksWell.BackgroundColor3 = THEME.StageDark
perksWell.BorderSizePixel = 0
perksWell.ZIndex = 4
perksWell.Parent = previewCard
addCorner(perksWell, 9)
addStroke(perksWell, THEME.NavyBorder, 1.8, 0)

local perksLabel = Instance.new("TextLabel")
perksLabel.Size = UDim2.new(1, -14, 1, -4)
perksLabel.Position = UDim2.fromOffset(7, 2)
perksLabel.BackgroundTransparency = 1
perksLabel.Font = Enum.Font.GothamBold
perksLabel.TextSize = 10
perksLabel.TextColor3 = THEME.GoldLight
perksLabel.TextWrapped = true
perksLabel.Text = "Cash x1.00 | XP x1.00 | Speed x1.00"
perksLabel.ZIndex = 5
perksLabel.Parent = perksWell

local startupToggleBtn = Instance.new("TextButton")
startupToggleBtn.Size = UDim2.new(1, -20, 0, 30)
startupToggleBtn.Position = UDim2.fromOffset(10, 355)
startupToggleBtn.BackgroundColor3 = THEME.HeaderWell
startupToggleBtn.TextColor3 = THEME.TextSecondary
startupToggleBtn.Font = Enum.Font.GothamBold
startupToggleBtn.TextSize = 10
startupToggleBtn.ZIndex = 4
startupToggleBtn.Parent = previewCard
addCorner(startupToggleBtn, 8)
addStroke(startupToggleBtn, THEME.NavyBorder, 1.8, 0)

local function syncStartupToggleLabel()
	startupToggleBtn.Text = if showOnStartup then "[X] Open Wardrobe on Startup" else "[ ] Open Wardrobe on Startup"
end
syncStartupToggleLabel()

local playBtn = Instance.new("TextButton")
playBtn.Size = UDim2.new(1, -20, 0, 54)
playBtn.Position = UDim2.fromOffset(10, 394)
playBtn.BackgroundColor3 = THEME.Lime
playBtn.TextColor3 = THEME.TextPrimary
playBtn.Font = Enum.Font.FredokaOne
playBtn.TextSize = 17
playBtn.Text = "SAVE & DRIVE"
playBtn.ZIndex = 4
playBtn.Parent = previewCard
addCorner(playBtn, 12)
addStroke(playBtn, THEME.NavyBorder, 2.5, 0)
addTextStroke(playBtn, 1.8, THEME.NavyBorder, 0)

playBtn.MouseEnter:Connect(function()
	playBtn.BackgroundColor3 = THEME.LimeHover
end)
playBtn.MouseLeave:Connect(function()
	playBtn.BackgroundColor3 = THEME.Lime
end)

--------------------------------------------------------------------------------
-- Right Column: Warm Golden Active Category Pills + Toy-Sharp Item Grid
--------------------------------------------------------------------------------
local tabBar = Instance.new("Frame")
tabBar.Size = UDim2.fromOffset(608, 40)
tabBar.Position = UDim2.fromOffset(320, 78)
tabBar.BackgroundTransparency = 1
tabBar.ZIndex = 3
tabBar.Parent = panel

local tabLayout = Instance.new("UIListLayout")
tabLayout.FillDirection = Enum.FillDirection.Horizontal
tabLayout.VerticalAlignment = Enum.VerticalAlignment.Center
tabLayout.Padding = UDim.new(0, 6)
tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
tabLayout.Parent = tabBar

local gridScroll = Instance.new("ScrollingFrame")
gridScroll.Size = UDim2.fromOffset(608, 414)
gridScroll.Position = UDim2.fromOffset(320, 124)
gridScroll.BackgroundColor3 = THEME.HeaderWell
gridScroll.BorderSizePixel = 0
gridScroll.ScrollBarThickness = 6
gridScroll.ScrollBarImageColor3 = THEME.Gold
gridScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
gridScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
gridScroll.ZIndex = 3
gridScroll.Parent = panel
addCorner(gridScroll, 14)
addStroke(gridScroll, THEME.NavyBorder, 2.5, 0)

local gridPadding = Instance.new("UIPadding")
gridPadding.PaddingTop = UDim.new(0, 10)
gridPadding.PaddingLeft = UDim.new(0, 10)
gridPadding.PaddingRight = UDim.new(0, 12)
gridPadding.PaddingBottom = UDim.new(0, 12)
gridPadding.Parent = gridScroll

local gridLayout = Instance.new("UIGridLayout")
gridLayout.CellSize = UDim2.fromOffset(188, 152)
gridLayout.CellPadding = UDim2.fromOffset(10, 10)
gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
gridLayout.Parent = gridScroll

--------------------------------------------------------------------------------
-- Interactive 3D Character Showroom Preview (Single ViewportFrame)
--------------------------------------------------------------------------------
local function updateViewportCamera()
	local focusPos = Vector3.new(0, 0.25, 0)
	if previewModel then
		local torso = (previewModel:FindFirstChild("UpperTorso") or previewModel:FindFirstChild("Torso") or previewModel:FindFirstChild("HumanoidRootPart")) :: BasePart?
		if torso then
			focusPos = torso.Position + Vector3.new(0, 0.1, 0)
		end
	end
	local rad = math.rad(previewYaw)
	local camPos = focusPos + Vector3.new(math.sin(rad) * 6.1, 0.68, -math.cos(rad) * 6.1)
	vpCam.CFrame = CFrame.lookAt(camPos, focusPos)
end

local isDraggingChar = false
local lastCharDragX = 0
viewport.InputBegan:Connect(function(inp: InputObject)
	if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
		isDraggingChar = true
		lastCharDragX = inp.Position.X
	end
end)
UserInputService.InputEnded:Connect(function(inp: InputObject)
	if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
		isDraggingChar = false
	end
end)
UserInputService.InputChanged:Connect(function(inp: InputObject)
	if isDraggingChar and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
		local dx = inp.Position.X - lastCharDragX
		lastCharDragX = inp.Position.X
		previewYaw = (previewYaw - dx * 0.6) % 360
		updateViewportCamera()
	end
end)

local function buildR15FallbackMannequin(): Model
	local m = Instance.new("Model")
	m.Name = "PreviewWrecker"

	local function makePart(name: string, size: Vector3, cf: CFrame, meshType: Enum.MeshType?, meshScale: Vector3?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Anchored = true
		p.CanCollide = false
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Material = Enum.Material.SmoothPlastic
		p.Parent = m
		if meshType then
			local sm = Instance.new("SpecialMesh")
			sm.MeshType = meshType
			if meshScale then
				sm.Scale = meshScale
			end
			sm.Parent = p
		end
		return p
	end

	local hrp = makePart("HumanoidRootPart", Vector3.new(1.6, 1.6, 0.8), CFrame.new(0, 0, 0), nil, nil)
	hrp.Transparency = 1
	local upperTorso = makePart("UpperTorso", Vector3.new(1.65, 1.25, 0.85), CFrame.new(0, 0.35, 0), Enum.MeshType.Brick, Vector3.new(0.98, 0.98, 0.96))
	makePart("LowerTorso", Vector3.new(1.5, 0.65, 0.8), CFrame.new(0, -0.58, 0), Enum.MeshType.Brick, Vector3.new(0.96, 0.96, 0.94))
	local head = makePart("Head", Vector3.new(1.15, 1.15, 1.15), CFrame.new(0, 1.58, 0), Enum.MeshType.Head, Vector3.new(1.25, 1.25, 1.25))
	local leftEye = makePart("LeftEye", Vector3.new(0.12, 0.16, 0.06), CFrame.new(-0.2, 1.64, -0.56), Enum.MeshType.Sphere, nil)
	leftEye.Color = Color3.fromRGB(20, 24, 34)
	local rightEye = makePart("RightEye", Vector3.new(0.12, 0.16, 0.06), CFrame.new(0.2, 1.64, -0.56), Enum.MeshType.Sphere, nil)
	rightEye.Color = Color3.fromRGB(20, 24, 34)

	makePart("LeftUpperArm", Vector3.new(0.62, 0.9, 0.62), CFrame.new(-1.18, 0.42, 0) * CFrame.Angles(0, 0, math.rad(6)), Enum.MeshType.Brick, Vector3.new(0.95, 0.98, 0.95))
	makePart("LeftLowerArm", Vector3.new(0.56, 0.82, 0.56), CFrame.new(-1.24, -0.38, -0.06) * CFrame.Angles(math.rad(12), 0, math.rad(4)), Enum.MeshType.Brick, Vector3.new(0.94, 0.98, 0.94))
	makePart("LeftHand", Vector3.new(0.54, 0.4, 0.54), CFrame.new(-1.26, -0.94, -0.14), Enum.MeshType.Head, Vector3.new(1.05, 1.0, 1.05))
	makePart("RightUpperArm", Vector3.new(0.62, 0.9, 0.62), CFrame.new(1.18, 0.42, 0) * CFrame.Angles(0, 0, math.rad(-6)), Enum.MeshType.Brick, Vector3.new(0.95, 0.98, 0.95))
	makePart("RightLowerArm", Vector3.new(0.56, 0.82, 0.56), CFrame.new(1.24, -0.38, -0.06) * CFrame.Angles(math.rad(12), 0, math.rad(-4)), Enum.MeshType.Brick, Vector3.new(0.94, 0.98, 0.94))
	makePart("RightHand", Vector3.new(0.54, 0.4, 0.54), CFrame.new(1.26, -0.94, -0.14) * CFrame.Angles(math.rad(-25), 0, 0), Enum.MeshType.Head, Vector3.new(1.05, 1.0, 1.05))

	makePart("LeftUpperLeg", Vector3.new(0.7, 0.95, 0.7), CFrame.new(-0.44, -1.35, 0), Enum.MeshType.Brick, Vector3.new(0.96, 0.98, 0.96))
	makePart("LeftLowerLeg", Vector3.new(0.64, 0.92, 0.64), CFrame.new(-0.44, -2.22, 0), Enum.MeshType.Brick, Vector3.new(0.95, 0.98, 0.95))
	makePart("LeftFoot", Vector3.new(0.68, 0.34, 0.92), CFrame.new(-0.44, -2.8, -0.12), Enum.MeshType.Brick, Vector3.new(0.96, 0.94, 0.96))
	makePart("RightUpperLeg", Vector3.new(0.7, 0.95, 0.7), CFrame.new(0.44, -1.35, 0), Enum.MeshType.Brick, Vector3.new(0.96, 0.98, 0.96))
	makePart("RightLowerLeg", Vector3.new(0.64, 0.92, 0.64), CFrame.new(0.44, -2.22, 0), Enum.MeshType.Brick, Vector3.new(0.95, 0.98, 0.95))
	makePart("RightFoot", Vector3.new(0.68, 0.34, 0.92), CFrame.new(0.44, -2.8, -0.12), Enum.MeshType.Brick, Vector3.new(0.96, 0.94, 0.96))

	local hum = Instance.new("Humanoid")
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.Parent = m

	m.PrimaryPart = hrp or upperTorso or head
	return m
end

local function rebuildPreviewModel()
	if previewModel then
		previewModel:Destroy()
		previewModel = nil
	end

	local m: Model? = nil
	local liveChar = player.Character
	if liveChar and (liveChar:FindFirstChild("HumanoidRootPart") or liveChar:FindFirstChild("UpperTorso") or liveChar:FindFirstChild("Torso")) then
		local ok, cloned = pcall(function()
			liveChar.Archivable = true
			return liveChar:Clone()
		end)
		if ok and cloned then
			for _, desc in ipairs(cloned:GetDescendants()) do
				if desc:IsA("BaseScript") or desc:IsA("ProximityPrompt") or desc:IsA("ForceField") or desc:IsA("BillboardGui") or desc:IsA("Sound") then
					desc:Destroy()
				elseif desc:IsA("BasePart") then
					if desc.Name ~= "HumanoidRootPart" then
						desc.Transparency = 0
					end
				elseif desc:IsA("Humanoid") then
					desc.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
				end
			end
			local root = (cloned:FindFirstChild("HumanoidRootPart") or cloned:FindFirstChild("UpperTorso") or cloned:FindFirstChild("Torso")) :: BasePart?
			if root then
				cloned.PrimaryPart = root
			end
			cloned:PivotTo(CFrame.new(0, 0, 0))
			m = cloned
		end
	end

	if not m then
		m = buildR15FallbackMannequin()
		m:PivotTo(CFrame.new(0, 0, 0))
	end

	m.Name = "PreviewWrecker"
	m.Parent = vpWorld

	AvatarCatalog.ApplyLoadoutToCharacter(m, currentLoadout)

	for _, d in ipairs(m:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end

	previewModel = m
	updateViewportCamera()

	local perks = AvatarCatalog.ComputePerks(currentLoadout)
	perksLabel.Text = string.format(
		"Cash x%.2f  |  XP x%.2f  |  Speed x%.2f  |  Chaos x%.2f",
		perks.CashMult,
		perks.XPMult,
		perks.SprintMult,
		perks.ChaosMult
	)
	cashLbl.Text = "$" .. formatNumber(getPlayerCash())
	vipBtn.Visible = isMonetizationUnlocked() and not unlockedItems[AvatarCatalog.VIPAvatarMegaBundle.Id]
end

--------------------------------------------------------------------------------
-- Category Pills (#F6C438 Active) & Fast Stylized Item Cards (#76E034 Equip/Buy)
--------------------------------------------------------------------------------
local renderCategoryGrid: () -> ()

local categoryOrderIds: { string } = {}
local tabButtons: { [string]: TextButton } = {}
local tabStrokes: { [string]: UIStroke } = {}
local tabTextStrokes: { [string]: UIStroke } = {}

for orderIdx, cat in ipairs(AvatarCatalog.Categories) do
	table.insert(categoryOrderIds, tostring(cat.Id))
	local b = Instance.new("TextButton")
	b.LayoutOrder = orderIdx
	b.Size = UDim2.fromOffset(81, 36)
	b.BackgroundColor3 = THEME.CardSlate
	b.TextColor3 = THEME.TextPrimary
	b.AutoButtonColor = false
	b.Font = Enum.Font.FredokaOne
	b.TextSize = 11
	b.Text = string.upper(tostring(cat.Label))
	b.ZIndex = 4
	b.Parent = tabBar
	addCorner(b, 10)
	tabStrokes[cat.Id] = addStroke(b, THEME.NavyBorder, 2, 0)
	tabTextStrokes[cat.Id] = addTextStroke(b, 1.4, THEME.NavyBorder, 0)
	tabButtons[cat.Id] = b

	b.MouseEnter:Connect(function()
		if activeCategory ~= cat.Id then
			b.BackgroundColor3 = THEME.CardHover
		end
	end)
	b.MouseLeave:Connect(function()
		if activeCategory ~= cat.Id then
			b.BackgroundColor3 = THEME.CardSlate
		end
	end)
	b.Activated:Connect(function()
		activeCategory = cat.Id
		renderCategoryGrid()
	end)
end

local function createStylizedSwatchBanner(parent: Frame, primary: Color3, accent: Color3, catTag: string, badgeText: string?, badgeColor: Color3?)
	local swatchBox = Instance.new("Frame")
	swatchBox.Size = UDim2.new(1, -16, 0, 50)
	swatchBox.Position = UDim2.fromOffset(8, 8)
	swatchBox.BackgroundColor3 = THEME.StageBlue
	swatchBox.BorderSizePixel = 0
	swatchBox.ZIndex = 5
	swatchBox.Parent = parent
	addCorner(swatchBox, 10)
	addStroke(swatchBox, THEME.NavyBorder, 1.8, 0)

	local outerCircle = Instance.new("Frame")
	outerCircle.Size = UDim2.fromOffset(34, 34)
	outerCircle.Position = UDim2.fromOffset(8, 8)
	outerCircle.BackgroundColor3 = primary
	outerCircle.BorderSizePixel = 0
	outerCircle.ZIndex = 6
	outerCircle.Parent = swatchBox
	addCorner(outerCircle, 17)
	addStroke(outerCircle, THEME.NavyBorder, 2.0, 0)

	local innerDot = Instance.new("Frame")
	innerDot.Size = UDim2.fromOffset(13, 13)
	innerDot.Position = UDim2.new(1, -13, 1, -13)
	innerDot.BackgroundColor3 = accent
	innerDot.BorderSizePixel = 0
	innerDot.ZIndex = 7
	innerDot.Parent = outerCircle
	addCorner(innerDot, 7)
	addStroke(innerDot, THEME.NavyBorder, 1.4, 0)

	local catPill = Instance.new("Frame")
	catPill.Size = UDim2.fromOffset(66, 18)
	catPill.Position = UDim2.fromOffset(48, 7)
	catPill.BackgroundColor3 = THEME.StageDark
	catPill.BorderSizePixel = 0
	catPill.ZIndex = 6
	catPill.Parent = swatchBox
	addCorner(catPill, 5)
	addStroke(catPill, THEME.NavyBorder, 1.3, 0)

	local catLbl = Instance.new("TextLabel")
	catLbl.Size = UDim2.fromScale(1, 1)
	catLbl.BackgroundTransparency = 1
	catLbl.Font = Enum.Font.GothamBlack
	catLbl.TextSize = 9
	catLbl.TextColor3 = THEME.TextSecondary
	catLbl.Text = catTag
	catLbl.ZIndex = 7
	catLbl.Parent = catPill

	if badgeText and badgeText ~= "" then
		local perkLbl = Instance.new("TextLabel")
		perkLbl.Size = UDim2.fromOffset(118, 17)
		perkLbl.Position = UDim2.fromOffset(48, 28)
		perkLbl.BackgroundTransparency = 1
		perkLbl.Font = Enum.Font.FredokaOne
		perkLbl.TextSize = 11
		perkLbl.TextTruncate = Enum.TextTruncate.AtEnd
		perkLbl.TextColor3 = badgeColor or THEME.GoldLight
		perkLbl.TextXAlignment = Enum.TextXAlignment.Left
		perkLbl.Text = badgeText
		perkLbl.ZIndex = 6
		perkLbl.Parent = swatchBox
		addTextStroke(perkLbl, 1.3, THEME.NavyBorder, 0)
	end
end

renderCategoryGrid = function()
	cashLbl.Text = "$" .. formatNumber(getPlayerCash())

	for id, btn in pairs(tabButtons) do
		local selected = (id == activeCategory)
		btn.BackgroundColor3 = if selected then THEME.Gold else THEME.CardSlate
		btn.TextColor3 = if selected then THEME.DarkInk else THEME.TextPrimary
		local st = tabStrokes[id]
		if st then
			st.Color = THEME.NavyBorder
			st.Thickness = if selected then 2.5 else 2.0
		end
		local tst = tabTextStrokes[id]
		if tst then
			tst.Transparency = if selected then 1 else 0
		end
	end

	for _, child in ipairs(gridScroll:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	if activeCategory == "Presets" then
		for idx, preset in ipairs(AvatarCatalog.Presets) do
			local outfitItem = AvatarCatalog.Items[preset.Loadout.Outfit]
			local prim = if outfitItem then outfitItem.PrimaryColor else THEME.SkyCyan
			local acc = if outfitItem then outfitItem.AccentColor else THEME.Gold
			local isPresetActive = (currentLoadout.Outfit == preset.Loadout.Outfit and currentLoadout.Headgear == preset.Loadout.Headgear)

			local card = Instance.new("Frame")
			card.LayoutOrder = idx
			card.BackgroundColor3 = THEME.CardSlate
			card.BorderSizePixel = 0
			card.ZIndex = 4
			card.Parent = gridScroll
			addCorner(card, 13)
			addStroke(card, if isPresetActive then THEME.Gold else THEME.NavyBorder, if isPresetActive then 2.8 else 2.2, 0)

			createStylizedSwatchBanner(card, prim, acc, CATEGORY_ICONS.Presets, preset.Badge, THEME.GoldLight)

			local nameLbl = Instance.new("TextLabel")
			nameLbl.Size = UDim2.new(1, -16, 0, 34)
			nameLbl.Position = UDim2.fromOffset(8, 62)
			nameLbl.BackgroundTransparency = 1
			nameLbl.Font = Enum.Font.FredokaOne
			nameLbl.TextSize = 14
			nameLbl.TextWrapped = true
			nameLbl.TextXAlignment = Enum.TextXAlignment.Left
			nameLbl.TextColor3 = THEME.TextPrimary
			nameLbl.Text = preset.Name
			nameLbl.ZIndex = 5
			nameLbl.Parent = card
			addTextStroke(nameLbl, 1.5, THEME.NavyBorder, 0)

			local applyBtn = Instance.new("TextButton")
			applyBtn.Size = UDim2.new(1, -16, 0, 36)
			applyBtn.Position = UDim2.fromOffset(8, 106)
			applyBtn.BackgroundColor3 = if isPresetActive then THEME.Gold else THEME.Lime
			applyBtn.TextColor3 = if isPresetActive then THEME.DarkInk else THEME.TextPrimary
			applyBtn.Font = Enum.Font.FredokaOne
			applyBtn.TextSize = 13
			applyBtn.Text = if isPresetActive then "EQUIPPED" else "EQUIP"
			applyBtn.ZIndex = 5
			applyBtn.Parent = card
			addCorner(applyBtn, 9)
			addStroke(applyBtn, THEME.NavyBorder, 2, 0)
			if not isPresetActive then
				addTextStroke(applyBtn, 1.5, THEME.NavyBorder, 0)
			end

			applyBtn.Activated:Connect(function()
				currentLoadout = table.clone(preset.Loadout)
				rebuildPreviewModel()
				applyCharacterPresetRE:FireServer(preset.Id)
				statusBanner.Text = "EQUIPPED PRESET: " .. string.upper(preset.Name)
				statusBanner.TextColor3 = THEME.Lime
				renderCategoryGrid()
			end)
		end
		return
	end

	local cash = getPlayerCash()
	local monReady = isMonetizationUnlocked()
	local items = AvatarCatalog.GetItemsByCategory(activeCategory)

	for idx, item in ipairs(items) do
		if item.Currency == "Robux" and not monReady then
			continue
		end

		local isOwned = unlockedItems[item.Id] == true or item.Currency == "Free"
		local isEquipped = ((currentLoadout :: any)[item.Category] == item.Id)
		local rarityCol = RARITY_COLORS[item.Rarity] or RARITY_COLORS.Common

		local card = Instance.new("Frame")
		card.LayoutOrder = idx
		card.BackgroundColor3 = THEME.CardSlate
		card.BorderSizePixel = 0
		card.ZIndex = 4
		card.Parent = gridScroll
		addCorner(card, 13)
		addStroke(card, if isEquipped then THEME.Gold else THEME.NavyBorder, if isEquipped then 2.8 else 2.2, 0)

		local badgeTxt = item.PerkLabel or string.upper(item.Rarity)
		local badgeCol = if item.PerkLabel then THEME.GoldLight else rarityCol
		createStylizedSwatchBanner(card, item.PrimaryColor, item.AccentColor, CATEGORY_ICONS[item.Category] or "GEAR", badgeTxt, badgeCol)

		local title = Instance.new("TextLabel")
		title.Size = UDim2.new(1, -16, 0, 20)
		title.Position = UDim2.fromOffset(8, 61)
		title.BackgroundTransparency = 1
		title.Font = Enum.Font.FredokaOne
		title.TextSize = 13
		title.TextTruncate = Enum.TextTruncate.AtEnd
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.TextColor3 = THEME.TextPrimary
		title.Text = item.Name
		title.ZIndex = 5
		title.Parent = card
		addTextStroke(title, 1.4, THEME.NavyBorder, 0)

		local desc = Instance.new("TextLabel")
		desc.Size = UDim2.new(1, -16, 0, 20)
		desc.Position = UDim2.fromOffset(8, 82)
		desc.BackgroundTransparency = 1
		desc.Font = Enum.Font.GothamBold
		desc.TextSize = 10
		desc.TextTruncate = Enum.TextTruncate.AtEnd
		desc.TextXAlignment = Enum.TextXAlignment.Left
		desc.TextColor3 = THEME.TextSecondary
		desc.Text = item.Description
		desc.ZIndex = 5
		desc.Parent = card

		local actionBtn = Instance.new("TextButton")
		actionBtn.Size = UDim2.new(1, -16, 0, 36)
		actionBtn.Position = UDim2.fromOffset(8, 106)
		actionBtn.Font = Enum.Font.FredokaOne
		actionBtn.TextSize = 13
		actionBtn.ZIndex = 5
		actionBtn.Parent = card
		addCorner(actionBtn, 9)
		addStroke(actionBtn, THEME.NavyBorder, 2, 0)

		if isEquipped then
			actionBtn.BackgroundColor3 = THEME.Gold
			actionBtn.TextColor3 = THEME.DarkInk
			actionBtn.Text = "EQUIPPED"
		elseif isOwned then
			actionBtn.BackgroundColor3 = THEME.Lime
			actionBtn.TextColor3 = THEME.TextPrimary
			actionBtn.Text = "EQUIP"
			addTextStroke(actionBtn, 1.5, THEME.NavyBorder, 0)
		elseif item.Currency == "Cash" then
			if cash >= item.Price then
				actionBtn.BackgroundColor3 = THEME.Lime
				actionBtn.TextColor3 = THEME.TextPrimary
				actionBtn.Text = string.format("BUY $%s", formatNumber(item.Price))
				addTextStroke(actionBtn, 1.5, THEME.NavyBorder, 0)
			else
				local need = math.max(1, item.Price - cash)
				actionBtn.BackgroundColor3 = THEME.LockedSlate
				actionBtn.TextColor3 = THEME.TextMuted
				actionBtn.Text = string.format("NEED $%s", formatNumber(need))
				addTextStroke(actionBtn, 1.3, THEME.NavyBorder, 0)
			end
		else
			actionBtn.BackgroundColor3 = THEME.Lime
			actionBtn.TextColor3 = THEME.TextPrimary
			actionBtn.Text = string.format("BUY %d R$", item.Price)
			addTextStroke(actionBtn, 1.5, THEME.NavyBorder, 0)
		end

		actionBtn.Activated:Connect(function()
			local loadoutMap = currentLoadout :: any
			loadoutMap[item.Category] = item.Id
			rebuildPreviewModel()

			local res: any = if isOwned then equipAvatarItemRF:InvokeServer(item.Id) else purchaseAvatarItemRF:InvokeServer(item.Id)
			if type(res) == "table" then
				local r = res :: any
				if type(r.Loadout) == "table" then
					currentLoadout = r.Loadout
				end
				if type(r.Unlocked) == "table" then
					unlockedItems = r.Unlocked
				end
				if type(r.Message) == "string" and r.Message ~= "" then
					statusBanner.Text = r.Message
					statusBanner.TextColor3 = if r.Success then THEME.Lime else THEME.CloseRed
				end
			end
			rebuildPreviewModel()
			renderCategoryGrid()
		end)
	end
end

--------------------------------------------------------------------------------
-- Modal Coordination ([G] Key + ActiveModal + WODModalOpen_Wardrobe)
--------------------------------------------------------------------------------
local isSyncingModal = false
local function syncWardrobeOpenAttribute()
	local actuallyVisible = backdrop.Visible and screenGui.Enabled
	if player:GetAttribute("WODModalOpen_Wardrobe") ~= actuallyVisible then
		player:SetAttribute("WODModalOpen_Wardrobe", actuallyVisible)
	end
	if not actuallyVisible and not isSyncingModal and player:GetAttribute("ActiveModal") == "Wardrobe" then
		isSyncingModal = true
		player:SetAttribute("ActiveModal", "")
		isSyncingModal = false
		player:SetAttribute("LastModalClosedAt", os.clock())
	end
end

backdrop:GetPropertyChangedSignal("Visible"):Connect(syncWardrobeOpenAttribute)
screenGui:GetPropertyChangedSignal("Enabled"):Connect(syncWardrobeOpenAttribute)
syncWardrobeOpenAttribute()

local function setWardrobeOpen(open: boolean)
	backdrop.Visible = open
	local actuallyOpen = open and screenGui.Enabled
	player:SetAttribute("WODModalOpen_Wardrobe", actuallyOpen)

	if not isSyncingModal then
		isSyncingModal = true
		if actuallyOpen then
			player:SetAttribute("ActiveModal", "Wardrobe")
		elseif player:GetAttribute("ActiveModal") == "Wardrobe" then
			player:SetAttribute("ActiveModal", "")
			player:SetAttribute("LastModalClosedAt", os.clock())
		end
		isSyncingModal = false
	end

	if actuallyOpen then
		updatePanelScale()
		rebuildPreviewModel()
		renderCategoryGrid()
	end
end

local function closeWardrobeModal()
	applyCharacterPresetRE:FireServer("MarkCustomized")
	setWardrobeOpen(false)
end

player:GetAttributeChangedSignal("ActiveModal"):Connect(function()
	if isSyncingModal then
		return
	end
	local current = tostring(player:GetAttribute("ActiveModal") or "")
	isSyncingModal = true
	if current == "Wardrobe" and not backdrop.Visible then
		setWardrobeOpen(true)
	elseif current ~= "Wardrobe" and backdrop.Visible then
		setWardrobeOpen(false)
	end
	isSyncingModal = false
end)

rotLeftBtn.Activated:Connect(function()
	previewYaw -= 30
	updateViewportCamera()
end)

rotRightBtn.Activated:Connect(function()
	previewYaw += 30
	updateViewportCamera()
end)

randBtn.Activated:Connect(function()
	local randomPreset = AvatarCatalog.Presets[math.random(1, #AvatarCatalog.Presets)]
	applyCharacterPresetRE:FireServer(randomPreset.Id)
	statusBanner.Text = "RANDOMIZED LOOK: " .. string.upper(randomPreset.Name)
	statusBanner.TextColor3 = THEME.Lime
end)

vipBtn.Activated:Connect(function()
	local res = purchaseAvatarItemRF:InvokeServer(AvatarCatalog.VIPAvatarMegaBundle.Id)
	if type(res) == "table" and type(res.Message) == "string" and res.Message ~= "" then
		statusBanner.Text = res.Message
		statusBanner.TextColor3 = if res.Success then THEME.Gold else THEME.CloseRed
	end
end)

startupToggleBtn.Activated:Connect(function()
	showOnStartup = not showOnStartup
	syncStartupToggleLabel()
	applyCharacterPresetRE:FireServer(if showOnStartup then "SetShowOnStartup_true" else "SetShowOnStartup_false")
end)

closeBtn.Activated:Connect(closeWardrobeModal)
playBtn.Activated:Connect(closeWardrobeModal)
outsideCloseBtn.Activated:Connect(closeWardrobeModal)

-- [G] Opens/Closes Wardrobe; [Esc] / ButtonB close; L1/R1 cycle category tabs
UserInputService.InputBegan:Connect(function(input: InputObject, _gp: boolean)
	if UserInputService:GetFocusedTextBox() ~= nil then
		return
	end
	if backdrop.Visible and (input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB) then
		closeWardrobeModal()
		return
	end
	if backdrop.Visible and #categoryOrderIds > 0 then
		if input.KeyCode == Enum.KeyCode.ButtonL1 then
			local idx = table.find(categoryOrderIds, activeCategory) or 1
			local prevIdx = if idx > 1 then idx - 1 else #categoryOrderIds
			activeCategory = categoryOrderIds[prevIdx]
			renderCategoryGrid()
			return
		elseif input.KeyCode == Enum.KeyCode.ButtonR1 then
			local idx = table.find(categoryOrderIds, activeCategory) or 1
			local nextIdx = if idx < #categoryOrderIds then idx + 1 else 1
			activeCategory = categoryOrderIds[nextIdx]
			renderCategoryGrid()
			return
		end
	end
	if input.KeyCode == Enum.KeyCode.G then
		setWardrobeOpen(not backdrop.Visible)
	end
end)

player:GetAttributeChangedSignal("ToggleAvatarUI"):Connect(function()
	setWardrobeOpen(not backdrop.Visible)
end)
player:GetAttributeChangedSignal("ToggleWardrobeUI"):Connect(function()
	setWardrobeOpen(not backdrop.Visible)
end)
player:GetAttributeChangedSignal("Cash"):Connect(function()
	if backdrop.Visible then
		cashLbl.Text = "$" .. formatNumber(getPlayerCash())
		renderCategoryGrid()
	end
end)

openAvatarEditorRE.OnClientEvent:Connect(function()
	setWardrobeOpen(true)
end)

avatarUpdatedRE.OnClientEvent:Connect(function(payload: any)
	if type(payload) ~= "table" then
		return
	end
	if type(payload.Loadout) == "table" then
		currentLoadout = payload.Loadout
	end
	if type(payload.Unlocked) == "table" then
		unlockedItems = payload.Unlocked
	end
	if type(payload.ShowCreatorOnStartup) == "boolean" then
		showOnStartup = payload.ShowCreatorOnStartup
		syncStartupToggleLabel()
	end
	if backdrop.Visible then
		rebuildPreviewModel()
		renderCategoryGrid()
	end
end)

player.CharacterAdded:Connect(function()
	if backdrop.Visible then
		task.defer(rebuildPreviewModel)
	end
end)

task.spawn(function()
	local ok, data = pcall(function()
		return getAvatarWardrobeRF:InvokeServer()
	end)
	if ok and type(data) == "table" then
		currentLoadout = data.Loadout or currentLoadout
		unlockedItems = data.Unlocked or unlockedItems
		showOnStartup = (data.ShowCreatorOnStartup == true)
		syncStartupToggleLabel()
		if showOnStartup and not data.HasCustomized then
			setWardrobeOpen(true)
		end
	end
end)

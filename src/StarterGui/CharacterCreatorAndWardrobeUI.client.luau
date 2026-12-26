--!strict
--[[
	CharacterCreatorAndWardrobeUI.client.luau
	World of Destruction (Ironhaven Edition v1.0)

	Nordic-Slate & Ice/Amber Tactical Driver Wardrobe ([G] key / HUD Dock / Boutique Kiosk):
	  - Safe Viewport Positioning below Roblox's 58px top-left Unibar (Position = (0.5, 0, 0.5, 26), max height vp.Y - 88)
	  - ZERO missing Unicode glyphs (crisp rotated-Frame vector X close button + pure clean ASCII tactical labels)
	  - Coordinates via LocalPlayer:SetAttribute("ActiveModal", "Wardrobe") & WODModalOpen_Wardrobe
	  - Does NOT auto-pop over gameplay on startup (ShowCreatorOnStartup persisted via server attribute, default false)
	  - Zero-lag stylized item cards paired with a single interactive 3D Character Showroom ViewportFrame
]]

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
	Backdrop = Color3.fromRGB(6, 9, 14),
	PanelBg = Color3.fromRGB(15, 19, 25),
	Surface = Color3.fromRGB(21, 27, 36),
	SurfaceRecessed = Color3.fromRGB(11, 14, 19),
	SteelBorder = Color3.fromRGB(52, 62, 78),
	IceCyan = Color3.fromRGB(88, 196, 236),
	IceCyanDark = Color3.fromRGB(22, 54, 74),
	WarmAmber = Color3.fromRGB(242, 178, 56),
	Emerald = Color3.fromRGB(52, 199, 128),
	EmeraldDark = Color3.fromRGB(16, 46, 32),
	Crimson = Color3.fromRGB(218, 62, 72),
	CrimsonMuted = Color3.fromRGB(52, 28, 34),
	TextPrimary = Color3.fromRGB(238, 243, 249),
	TextSecondary = Color3.fromRGB(152, 166, 186),
	TextMuted = Color3.fromRGB(104, 118, 138),
	DarkInk = Color3.fromRGB(12, 16, 22),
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
	Common = Color3.fromRGB(76, 90, 110),
	Uncommon = Color3.fromRGB(52, 199, 128),
	Rare = Color3.fromRGB(88, 196, 236),
	Epic = Color3.fromRGB(178, 118, 248),
	Legendary = Color3.fromRGB(242, 178, 56),
}

local CATEGORY_ICONS: { [string]: string } = {
	Presets = "[PRESET]",
	Outfit = "[OUTFIT]",
	Headgear = "[HELMET]",
	BackAccessory = "[PACK]",
	HeldGear = "[GEAR]",
	AuraTrail = "[AURA]",
	SkinTone = "[SKIN]",
}

--------------------------------------------------------------------------------
-- ScreenGui & Full-Screen Input-Sinking Dimmed Backdrop
--------------------------------------------------------------------------------
local PANEL_W = 940
local PANEL_H = 540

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
	s.Transparency = transparency or 0.15
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local function buildVectorCrossIcon(parent: GuiObject, barColor: Color3, barLen: number?, barThick: number?)
	local len = barLen or 14
	local thick = barThick or 2
	for _, angle in ipairs({ 45, -45 }) do
		local bar = Instance.new("Frame")
		bar.Name = "CrossBar"
		bar.Size = UDim2.fromOffset(len, thick)
		bar.Position = UDim2.fromScale(0.5, 0.5)
		bar.AnchorPoint = Vector2.new(0.5, 0.5)
		bar.Rotation = angle
		bar.BackgroundColor3 = barColor
		bar.BorderSizePixel = 0
		bar.ZIndex = parent.ZIndex + 1
		bar.Parent = parent
		addCorner(bar, 1)
	end
end

local backdrop = Instance.new("Frame")
backdrop.Name = "CreatorModal"
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = THEME.Backdrop
backdrop.BackgroundTransparency = 0.36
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
outsideCloseBtn.Modal = true
outsideCloseBtn.ZIndex = 1
outsideCloseBtn.Parent = backdrop

-- Safely positioned below Roblox's 58px top-left Unibar!
local panel = Instance.new("Frame")
panel.Name = "MainPanel"
panel.Size = UDim2.fromOffset(PANEL_W, PANEL_H)
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.new(0.5, 0, 0.5, 26)
panel.BackgroundColor3 = THEME.PanelBg
panel.BorderSizePixel = 0
panel.Active = true
panel.ZIndex = 2
panel.Parent = backdrop
addCorner(panel, 12)
addStroke(panel, THEME.SteelBorder, 1.5, 0.1)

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
		local availW = math.max(320, vp.X - 36)
		local availH = math.max(240, vp.Y - 88)
		panelScale.Scale = math.clamp(math.min(availW / PANEL_W, availH / PANEL_H), 0.50, 1.0)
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
header.Size = UDim2.new(1, -28, 0, 52)
header.Position = UDim2.fromOffset(14, 12)
header.BackgroundColor3 = THEME.Surface
header.BorderSizePixel = 0
header.ZIndex = 3
header.Parent = panel
addCorner(header, 9)
addStroke(header, THEME.SteelBorder, 1, 0.25)

local headerAccent = Instance.new("Frame")
headerAccent.Size = UDim2.fromOffset(3, 30)
headerAccent.Position = UDim2.fromOffset(12, 11)
headerAccent.BackgroundColor3 = THEME.WarmAmber
headerAccent.BorderSizePixel = 0
headerAccent.ZIndex = 4
headerAccent.Parent = header
addCorner(headerAccent, 2)

local headerTitle = Instance.new("TextLabel")
headerTitle.Size = UDim2.fromOffset(420, 22)
headerTitle.Position = UDim2.fromOffset(24, 6)
headerTitle.BackgroundTransparency = 1
headerTitle.TextXAlignment = Enum.TextXAlignment.Left
headerTitle.Font = Enum.Font.GothamBlack
headerTitle.TextSize = 17
headerTitle.TextColor3 = THEME.TextPrimary
headerTitle.Text = "HERO DEFENDER WARDROBE [G]"
headerTitle.ZIndex = 4
headerTitle.Parent = header

local statusBanner = Instance.new("TextLabel")
statusBanner.Size = UDim2.fromOffset(440, 16)
statusBanner.Position = UDim2.fromOffset(24, 29)
statusBanner.BackgroundTransparency = 1
statusBanner.TextXAlignment = Enum.TextXAlignment.Left
statusBanner.Font = Enum.Font.GothamBold
statusBanner.TextSize = 10
statusBanner.TextColor3 = THEME.IceCyan
statusBanner.Text = "CUSTOMIZE DEFENDER OUTFIT, HELMET & PASSIVE GEAR PERKS"
statusBanner.ZIndex = 4
statusBanner.Parent = header

local vipBtn = Instance.new("TextButton")
vipBtn.Name = "VIPBundleBanner"
vipBtn.Size = UDim2.fromOffset(184, 34)
vipBtn.Position = UDim2.new(1, -386, 0.5, -17)
vipBtn.BackgroundColor3 = THEME.WarmAmber
vipBtn.TextColor3 = THEME.DarkInk
vipBtn.Font = Enum.Font.GothamBlack
vipBtn.TextSize = 10
vipBtn.Text = "VIP MEGA BUNDLE (599 R$)"
vipBtn.Visible = false
vipBtn.ZIndex = 4
vipBtn.Parent = header
addCorner(vipBtn, 8)

local cashPill = Instance.new("Frame")
cashPill.Size = UDim2.fromOffset(142, 34)
cashPill.Position = UDim2.new(1, -194, 0.5, -17)
cashPill.BackgroundColor3 = THEME.SurfaceRecessed
cashPill.BorderSizePixel = 0
cashPill.ZIndex = 4
cashPill.Parent = header
addCorner(cashPill, 8)
addStroke(cashPill, THEME.Emerald, 1, 0.35)

local cashLbl = Instance.new("TextLabel")
cashLbl.Size = UDim2.fromScale(1, 1)
cashLbl.BackgroundTransparency = 1
cashLbl.Font = Enum.Font.GothamBlack
cashLbl.TextSize = 13
cashLbl.TextColor3 = THEME.Emerald
cashLbl.Text = "$350"
cashLbl.ZIndex = 5
cashLbl.Parent = cashPill

local closeBtn = Instance.new("TextButton")
closeBtn.Name = "CloseBtn"
closeBtn.Size = UDim2.fromOffset(34, 34)
closeBtn.Position = UDim2.new(1, -42, 0.5, -17)
closeBtn.BackgroundColor3 = THEME.Crimson
closeBtn.Text = ""
closeBtn.ZIndex = 5
closeBtn.Parent = header
addCorner(closeBtn, 8)
buildVectorCrossIcon(closeBtn, Color3.new(1, 1, 1), 14, 2)

--------------------------------------------------------------------------------
-- Left Column: Single High-Detail 3D Character Showroom ViewportFrame
--------------------------------------------------------------------------------
local previewCard = Instance.new("Frame")
previewCard.Size = UDim2.fromOffset(292, 454)
previewCard.Position = UDim2.fromOffset(14, 72)
previewCard.BackgroundColor3 = THEME.Surface
previewCard.BorderSizePixel = 0
previewCard.ZIndex = 3
previewCard.Parent = panel
addCorner(previewCard, 10)
addStroke(previewCard, THEME.SteelBorder, 1, 0.2)

local viewport = Instance.new("ViewportFrame")
viewport.Name = "CharacterShowroomViewport"
viewport.Size = UDim2.new(1, -18, 0, 286)
viewport.Position = UDim2.fromOffset(9, 9)
viewport.BackgroundColor3 = THEME.SurfaceRecessed
viewport.Ambient = Color3.fromRGB(168, 180, 198)
viewport.LightColor = Color3.fromRGB(240, 244, 250)
viewport.LightDirection = Vector3.new(-0.8, -1.1, 0.9)
viewport.Active = true
viewport.ZIndex = 4
viewport.Parent = previewCard
addCorner(viewport, 8)
addStroke(viewport, THEME.SteelBorder, 1, 0.3)

local vpCam = Instance.new("Camera")
vpCam.FieldOfView = 40
vpCam.Parent = viewport
viewport.CurrentCamera = vpCam

local vpWorld = Instance.new("WorldModel")
vpWorld.Parent = viewport

local rotLeftBtn = Instance.new("TextButton")
rotLeftBtn.Size = UDim2.fromOffset(42, 28)
rotLeftBtn.Position = UDim2.fromOffset(12, 258)
rotLeftBtn.BackgroundColor3 = THEME.Surface
rotLeftBtn.TextColor3 = THEME.TextPrimary
rotLeftBtn.Font = Enum.Font.GothamBlack
rotLeftBtn.TextSize = 13
rotLeftBtn.Text = "<"
rotLeftBtn.ZIndex = 5
rotLeftBtn.Parent = previewCard
addCorner(rotLeftBtn, 6)
addStroke(rotLeftBtn, THEME.SteelBorder, 1, 0.2)

local randBtn = Instance.new("TextButton")
randBtn.Size = UDim2.fromOffset(172, 28)
randBtn.Position = UDim2.fromOffset(60, 258)
randBtn.BackgroundColor3 = THEME.IceCyanDark
randBtn.TextColor3 = THEME.IceCyan
randBtn.Font = Enum.Font.GothamBlack
randBtn.TextSize = 11
randBtn.Text = "RANDOMIZE LOOK"
randBtn.ZIndex = 5
randBtn.Parent = previewCard
addCorner(randBtn, 6)
addStroke(randBtn, THEME.IceCyan, 1, 0.35)

local rotRightBtn = Instance.new("TextButton")
rotRightBtn.Size = UDim2.fromOffset(42, 28)
rotRightBtn.Position = UDim2.fromOffset(238, 258)
rotRightBtn.BackgroundColor3 = THEME.Surface
rotRightBtn.TextColor3 = THEME.TextPrimary
rotRightBtn.Font = Enum.Font.GothamBlack
rotRightBtn.TextSize = 13
rotRightBtn.Text = ">"
rotRightBtn.ZIndex = 5
rotRightBtn.Parent = previewCard
addCorner(rotRightBtn, 6)
addStroke(rotRightBtn, THEME.SteelBorder, 1, 0.2)

local perksLabel = Instance.new("TextLabel")
perksLabel.Size = UDim2.new(1, -20, 0, 40)
perksLabel.Position = UDim2.fromOffset(10, 304)
perksLabel.BackgroundTransparency = 1
perksLabel.Font = Enum.Font.GothamBold
perksLabel.TextSize = 10
perksLabel.TextColor3 = THEME.Emerald
perksLabel.TextWrapped = true
perksLabel.Text = "Active Perks: Cash x1.00 | XP x1.00 | Speed x1.00"
perksLabel.ZIndex = 4
perksLabel.Parent = previewCard

local startupToggleBtn = Instance.new("TextButton")
startupToggleBtn.Size = UDim2.new(1, -22, 0, 28)
startupToggleBtn.Position = UDim2.fromOffset(11, 352)
startupToggleBtn.BackgroundColor3 = THEME.SurfaceRecessed
startupToggleBtn.TextColor3 = THEME.TextSecondary
startupToggleBtn.Font = Enum.Font.GothamBold
startupToggleBtn.TextSize = 10
startupToggleBtn.ZIndex = 4
startupToggleBtn.Parent = previewCard
addCorner(startupToggleBtn, 6)
addStroke(startupToggleBtn, THEME.SteelBorder, 1, 0.3)

local function syncStartupToggleLabel()
	startupToggleBtn.Text = if showOnStartup then "[X] Open Wardrobe on Startup" else "[ ] Open Wardrobe on Startup"
end
syncStartupToggleLabel()

local playBtn = Instance.new("TextButton")
playBtn.Size = UDim2.new(1, -22, 0, 50)
playBtn.Position = UDim2.fromOffset(11, 392)
playBtn.BackgroundColor3 = THEME.Emerald
playBtn.TextColor3 = THEME.DarkInk
playBtn.Font = Enum.Font.GothamBlack
playBtn.TextSize = 13
playBtn.Text = "SAVE & RETURN TO DRIVING"
playBtn.ZIndex = 4
playBtn.Parent = previewCard
addCorner(playBtn, 9)

--------------------------------------------------------------------------------
-- Right Column: Category Tabs + Zero-Lag Stylized Item Grid
--------------------------------------------------------------------------------
local tabBar = Instance.new("Frame")
tabBar.Size = UDim2.fromOffset(608, 36)
tabBar.Position = UDim2.fromOffset(318, 72)
tabBar.BackgroundTransparency = 1
tabBar.ZIndex = 3
tabBar.Parent = panel

local tabLayout = Instance.new("UIListLayout")
tabLayout.FillDirection = Enum.FillDirection.Horizontal
tabLayout.Padding = UDim.new(0, 6)
tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
tabLayout.Parent = tabBar

local gridScroll = Instance.new("ScrollingFrame")
gridScroll.Size = UDim2.fromOffset(608, 412)
gridScroll.Position = UDim2.fromOffset(318, 114)
gridScroll.BackgroundColor3 = THEME.SurfaceRecessed
gridScroll.BorderSizePixel = 0
gridScroll.ScrollBarThickness = 5
gridScroll.ScrollBarImageColor3 = THEME.IceCyan
gridScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
gridScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
gridScroll.ZIndex = 3
gridScroll.Parent = panel
addCorner(gridScroll, 10)
addStroke(gridScroll, THEME.SteelBorder, 1, 0.3)

local gridPadding = Instance.new("UIPadding")
gridPadding.PaddingTop = UDim.new(0, 10)
gridPadding.PaddingLeft = UDim.new(0, 10)
gridPadding.PaddingRight = UDim.new(0, 12)
gridPadding.PaddingBottom = UDim.new(0, 12)
gridPadding.Parent = gridScroll

local gridLayout = Instance.new("UIGridLayout")
gridLayout.CellSize = UDim2.fromOffset(188, 146)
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
		"Perks: Cash x%.2f  |  XP x%.2f  |  Speed x%.2f  |  Chaos x%.2f",
		perks.CashMult,
		perks.XPMult,
		perks.SprintMult,
		perks.ChaosMult
	)
	cashLbl.Text = "$" .. formatNumber(getPlayerCash())
	vipBtn.Visible = isMonetizationUnlocked() and not unlockedItems[AvatarCatalog.VIPAvatarMegaBundle.Id]
end

--------------------------------------------------------------------------------
-- Fast Stylized Item Cards (Zero Grid ViewportFrames!)
--------------------------------------------------------------------------------
local renderCategoryGrid: () -> ()

local tabButtons: { [string]: TextButton } = {}
local tabStrokes: { [string]: UIStroke } = {}
for orderIdx, cat in ipairs(AvatarCatalog.Categories) do
	local b = Instance.new("TextButton")
	b.LayoutOrder = orderIdx
	b.Size = UDim2.fromOffset(81, 34)
	b.BackgroundColor3 = THEME.Surface
	b.TextColor3 = THEME.TextSecondary
	b.Font = Enum.Font.GothamBlack
	b.TextSize = 10
	b.Text = string.upper(tostring(cat.Label))
	b.ZIndex = 4
	b.Parent = tabBar
	addCorner(b, 7)
	tabStrokes[cat.Id] = addStroke(b, THEME.SteelBorder, 1, 0.2)
	tabButtons[cat.Id] = b
	b.Activated:Connect(function()
		activeCategory = cat.Id
		renderCategoryGrid()
	end)
end

local function createStylizedSwatchBanner(parent: Frame, primary: Color3, accent: Color3, catTag: string, badgeText: string?, badgeColor: Color3?)
	local swatchBox = Instance.new("Frame")
	swatchBox.Size = UDim2.new(1, -16, 0, 44)
	swatchBox.Position = UDim2.fromOffset(8, 8)
	swatchBox.BackgroundColor3 = THEME.SurfaceRecessed
	swatchBox.BorderSizePixel = 0
	swatchBox.ZIndex = 5
	swatchBox.Parent = parent
	addCorner(swatchBox, 7)

	local outerCircle = Instance.new("Frame")
	outerCircle.Size = UDim2.fromOffset(30, 30)
	outerCircle.Position = UDim2.fromOffset(8, 7)
	outerCircle.BackgroundColor3 = primary
	outerCircle.BorderSizePixel = 0
	outerCircle.ZIndex = 6
	outerCircle.Parent = swatchBox
	addCorner(outerCircle, 15)
	addStroke(outerCircle, accent, 2.0, 0.05)

	local innerDot = Instance.new("Frame")
	innerDot.Size = UDim2.fromOffset(11, 11)
	innerDot.Position = UDim2.new(1, -12, 1, -12)
	innerDot.BackgroundColor3 = accent
	innerDot.BorderSizePixel = 0
	innerDot.ZIndex = 7
	innerDot.Parent = outerCircle
	addCorner(innerDot, 6)

	local catPill = Instance.new("TextLabel")
	catPill.Size = UDim2.fromOffset(80, 16)
	catPill.Position = UDim2.fromOffset(44, 6)
	catPill.BackgroundTransparency = 1
	catPill.Font = Enum.Font.GothamBlack
	catPill.TextSize = 9
	catPill.TextColor3 = THEME.TextSecondary
	catPill.TextXAlignment = Enum.TextXAlignment.Left
	catPill.Text = catTag
	catPill.ZIndex = 6
	catPill.Parent = swatchBox

	if badgeText and badgeText ~= "" then
		local perkLbl = Instance.new("TextLabel")
		perkLbl.Size = UDim2.fromOffset(120, 16)
		perkLbl.Position = UDim2.fromOffset(44, 23)
		perkLbl.BackgroundTransparency = 1
		perkLbl.Font = Enum.Font.GothamBlack
		perkLbl.TextSize = 9
		perkLbl.TextTruncate = Enum.TextTruncate.AtEnd
		perkLbl.TextColor3 = badgeColor or THEME.WarmAmber
		perkLbl.TextXAlignment = Enum.TextXAlignment.Left
		perkLbl.Text = badgeText
		perkLbl.ZIndex = 6
		perkLbl.Parent = swatchBox
	end
end

renderCategoryGrid = function()
	cashLbl.Text = "$" .. formatNumber(getPlayerCash())

	for id, btn in pairs(tabButtons) do
		local selected = (id == activeCategory)
		btn.BackgroundColor3 = if selected then THEME.IceCyanDark else THEME.Surface
		btn.TextColor3 = if selected then THEME.TextPrimary else THEME.TextSecondary
		local st = tabStrokes[id]
		if st then
			st.Color = if selected then THEME.IceCyan else THEME.SteelBorder
			st.Thickness = if selected then 1.5 else 1.0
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
			local prim = if outfitItem then outfitItem.PrimaryColor else THEME.IceCyan
			local acc = if outfitItem then outfitItem.AccentColor else THEME.WarmAmber

			local card = Instance.new("Frame")
			card.LayoutOrder = idx
			card.BackgroundColor3 = THEME.Surface
			card.BorderSizePixel = 0
			card.ZIndex = 4
			card.Parent = gridScroll
			addCorner(card, 9)
			addStroke(card, THEME.SteelBorder, 1, 0.2)

			createStylizedSwatchBanner(card, prim, acc, CATEGORY_ICONS.Presets, preset.Badge, THEME.WarmAmber)

			local nameLbl = Instance.new("TextLabel")
			nameLbl.Size = UDim2.new(1, -16, 0, 32)
			nameLbl.Position = UDim2.fromOffset(8, 56)
			nameLbl.BackgroundTransparency = 1
			nameLbl.Font = Enum.Font.GothamBlack
			nameLbl.TextSize = 12
			nameLbl.TextWrapped = true
			nameLbl.TextXAlignment = Enum.TextXAlignment.Left
			nameLbl.TextColor3 = THEME.TextPrimary
			nameLbl.Text = preset.Name
			nameLbl.ZIndex = 5
			nameLbl.Parent = card

			local applyBtn = Instance.new("TextButton")
			applyBtn.Size = UDim2.new(1, -16, 0, 34)
			applyBtn.Position = UDim2.fromOffset(8, 102)
			applyBtn.BackgroundColor3 = THEME.IceCyan
			applyBtn.TextColor3 = THEME.DarkInk
			applyBtn.Font = Enum.Font.GothamBlack
			applyBtn.TextSize = 11
			applyBtn.Text = "EQUIP PRESET"
			applyBtn.ZIndex = 5
			applyBtn.Parent = card
			addCorner(applyBtn, 7)

			applyBtn.Activated:Connect(function()
				currentLoadout = table.clone(preset.Loadout)
				rebuildPreviewModel()
				applyCharacterPresetRE:FireServer(preset.Id)
				statusBanner.Text = "EQUIPPED PRESET: " .. string.upper(preset.Name) .. "!"
				statusBanner.TextColor3 = THEME.Emerald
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
		card.BackgroundColor3 = if isEquipped then THEME.EmeraldDark else THEME.Surface
		card.BorderSizePixel = 0
		card.ZIndex = 4
		card.Parent = gridScroll
		addCorner(card, 9)
		addStroke(card, if isEquipped then THEME.Emerald else rarityCol, if isEquipped then 1.6 else 1.0, 0.2)

		local badgeTxt = item.PerkLabel or string.upper(item.Rarity)
		local badgeCol = if item.PerkLabel then THEME.WarmAmber else rarityCol
		createStylizedSwatchBanner(card, item.PrimaryColor, item.AccentColor, CATEGORY_ICONS[item.Category] or "[GEAR]", badgeTxt, badgeCol)

		local title = Instance.new("TextLabel")
		title.Size = UDim2.new(1, -16, 0, 20)
		title.Position = UDim2.fromOffset(8, 56)
		title.BackgroundTransparency = 1
		title.Font = Enum.Font.GothamBlack
		title.TextSize = 11
		title.TextTruncate = Enum.TextTruncate.AtEnd
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.TextColor3 = THEME.TextPrimary
		title.Text = item.Name
		title.ZIndex = 5
		title.Parent = card

		local desc = Instance.new("TextLabel")
		desc.Size = UDim2.new(1, -16, 0, 22)
		desc.Position = UDim2.fromOffset(8, 75)
		desc.BackgroundTransparency = 1
		desc.Font = Enum.Font.GothamMedium
		desc.TextSize = 10
		desc.TextTruncate = Enum.TextTruncate.AtEnd
		desc.TextXAlignment = Enum.TextXAlignment.Left
		desc.TextColor3 = THEME.TextSecondary
		desc.Text = item.Description
		desc.ZIndex = 5
		desc.Parent = card

		local actionBtn = Instance.new("TextButton")
		actionBtn.Size = UDim2.new(1, -16, 0, 34)
		actionBtn.Position = UDim2.fromOffset(8, 102)
		actionBtn.Font = Enum.Font.GothamBlack
		actionBtn.TextSize = 11
		actionBtn.ZIndex = 5
		actionBtn.Parent = card
		addCorner(actionBtn, 7)

		if isEquipped then
			actionBtn.BackgroundColor3 = THEME.Emerald
			actionBtn.TextColor3 = THEME.DarkInk
			actionBtn.Text = "EQUIPPED"
		elseif isOwned then
			actionBtn.BackgroundColor3 = THEME.IceCyan
			actionBtn.TextColor3 = THEME.DarkInk
			actionBtn.Text = "EQUIP"
		elseif item.Currency == "Cash" then
			if cash >= item.Price then
				actionBtn.BackgroundColor3 = THEME.WarmAmber
				actionBtn.TextColor3 = THEME.DarkInk
				actionBtn.Text = string.format("UNLOCK - $%s", formatNumber(item.Price))
			else
				local need = math.max(1, item.Price - cash)
				actionBtn.BackgroundColor3 = THEME.CrimsonMuted
				actionBtn.TextColor3 = Color3.fromRGB(244, 172, 178)
				actionBtn.Text = string.format("NEED $%s", formatNumber(need))
			end
		else
			actionBtn.BackgroundColor3 = THEME.WarmAmber
			actionBtn.TextColor3 = THEME.DarkInk
			actionBtn.Text = string.format("UNLOCK - %d R$", item.Price)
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
					statusBanner.TextColor3 = if r.Success then THEME.Emerald else THEME.Crimson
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
	statusBanner.TextColor3 = THEME.Emerald
end)

vipBtn.Activated:Connect(function()
	local res = purchaseAvatarItemRF:InvokeServer(AvatarCatalog.VIPAvatarMegaBundle.Id)
	if type(res) == "table" and type(res.Message) == "string" and res.Message ~= "" then
		statusBanner.Text = res.Message
		statusBanner.TextColor3 = if res.Success then THEME.WarmAmber else THEME.Crimson
	end
end)

startupToggleBtn.Activated:Connect(function()
	showOnStartup = not showOnStartup
	syncStartupToggleLabel()
	applyCharacterPresetRE:FireServer(if showOnStartup then "SetShowOnStartup_true" else "SetShowOnStartup_false")
end)

closeBtn.Activated:Connect(closeWardrobeModal)
playBtn.Activated:Connect(closeWardrobeModal)

outsideCloseBtn.InputBegan:Connect(function(inp: InputObject)
	if not backdrop.Visible then
		return
	end
	if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
		local p = inp.Position
		local mPos = panel.AbsolutePosition
		local mSize = panel.AbsoluteSize
		local insideX = p.X >= mPos.X and p.X <= (mPos.X + mSize.X)
		local insideY = p.Y >= mPos.Y and p.Y <= (mPos.Y + mSize.Y)
		if not (insideX and insideY) then
			closeWardrobeModal()
		end
	end
end)

-- [G] Opens/Closes Wardrobe anywhere; [Esc] and ButtonB unconditionally close when open!
UserInputService.InputBegan:Connect(function(input: InputObject, _gp: boolean)
	if UserInputService:GetFocusedTextBox() ~= nil then
		return
	end
	if input.KeyCode == Enum.KeyCode.G then
		setWardrobeOpen(not backdrop.Visible)
	elseif backdrop.Visible and (input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB) then
		closeWardrobeModal()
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

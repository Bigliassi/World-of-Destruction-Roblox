--!strict
-- Pure-Luau UI design system inspired by clean console/tablet action games (Tank Battles aesthetic).
-- 100% vector/primitive icons & ASCII text — zero emojis or missing font glyphs anywhere.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UIStyle = {}

UIStyle.Colors = {
	PanelOuter = Color3.fromRGB(43, 55, 76),
	PanelHeader = Color3.fromRGB(33, 42, 58),
	PanelInner = Color3.fromRGB(58, 73, 98),
	CardDark = Color3.fromRGB(28, 36, 50),
	CardSlate = Color3.fromRGB(64, 80, 108),
	StrokeDark = Color3.fromRGB(18, 23, 33),
	GoldTop = Color3.fromRGB(255, 214, 78),
	GoldBottom = Color3.fromRGB(242, 170, 34),
	GreenTop = Color3.fromRGB(118, 226, 58),
	GreenBottom = Color3.fromRGB(78, 188, 32),
	PurpleTop = Color3.fromRGB(112, 96, 250),
	PurpleBottom = Color3.fromRGB(84, 68, 222),
	BlueTop = Color3.fromRGB(58, 152, 255),
	BlueBottom = Color3.fromRGB(32, 104, 232),
	CyanShield = Color3.fromRGB(64, 214, 255),
	RedClose = Color3.fromRGB(242, 82, 82),
	SageCard = Color3.fromRGB(98, 148, 106),
	TextWhite = Color3.fromRGB(248, 250, 255),
	TextMuted = Color3.fromRGB(184, 196, 216),
	TextGold = Color3.fromRGB(255, 216, 74),
	TextCash = Color3.fromRGB(142, 244, 96),
	TickEmpty = Color3.fromRGB(28, 35, 48),
	TickDelta = Color3.fromRGB(96, 248, 118),
}

function UIStyle.formatComma(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local out, _ = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
	while true do
		local nextOut, count = out:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
		out = nextOut
		if count == 0 then
			break
		end
	end
	return out
end

function UIStyle.addCorner(parent: Instance, px: number): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, px)
	c.Parent = parent
	return c
end

function UIStyle.addStroke(parent: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

function UIStyle.addTextStroke(label: TextLabel | TextButton, thickness: number?)
	local s = Instance.new("UIStroke")
	s.Color = UIStyle.Colors.StrokeDark
	s.Thickness = thickness or 1.8
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.Parent = label
end

function UIStyle.addGradient(parent: Instance, topColor: Color3, bottomColor: Color3, rot: number?): UIGradient
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(topColor, bottomColor)
	g.Rotation = rot or 90
	g.Parent = parent
	return g
end

-- Tilted green cash bill icon ("$") — zero Unicode dependency
function UIStyle.makeCashIcon(parent: Instance, sizePx: number, pos: UDim2, anchor: Vector2?): Frame
	local badge = Instance.new("Frame")
	badge.Name = "CashIcon"
	badge.AnchorPoint = anchor or Vector2.new(0, 0.5)
	badge.Position = pos
	badge.Size = UDim2.fromOffset(sizePx, math.floor(sizePx * 0.72))
	badge.Rotation = -10
	badge.BackgroundColor3 = Color3.fromRGB(82, 212, 56)
	badge.Parent = parent
	UIStyle.addCorner(badge, 5)
	UIStyle.addStroke(badge, UIStyle.Colors.StrokeDark, 1.8)

	local sym = Instance.new("TextLabel")
	sym.Size = UDim2.fromScale(1, 1)
	sym.BackgroundTransparency = 1
	sym.Font = Enum.Font.GothamBlack
	sym.TextScaled = true
	sym.TextColor3 = Color3.fromRGB(240, 255, 235)
	sym.Text = "$"
	sym.Parent = badge
	UIStyle.addTextStroke(sym, 1.3)
	return badge
end

-- Crisp Robux badge ("R$") — zero Unicode dependency
function UIStyle.makeRobuxBadge(parent: Instance, sizePx: number, pos: UDim2, anchor: Vector2?): Frame
	local badge = Instance.new("Frame")
	badge.Name = "RobuxIcon"
	badge.AnchorPoint = anchor or Vector2.new(0, 0.5)
	badge.Position = pos
	badge.Size = UDim2.fromOffset(sizePx, sizePx)
	badge.BackgroundColor3 = Color3.fromRGB(96, 228, 88)
	badge.Parent = parent
	UIStyle.addCorner(badge, 6)
	UIStyle.addStroke(badge, UIStyle.Colors.StrokeDark, 1.8)

	local sym = Instance.new("TextLabel")
	sym.Size = UDim2.fromScale(0.9, 0.9)
	sym.AnchorPoint = Vector2.new(0.5, 0.5)
	sym.Position = UDim2.fromScale(0.5, 0.5)
	sym.BackgroundTransparency = 1
	sym.Font = Enum.Font.GothamBlack
	sym.TextScaled = true
	sym.TextColor3 = Color3.fromRGB(20, 38, 22)
	sym.Text = "R$"
	sym.Parent = badge
	return badge
end

-- Signature overhanging coral-red Close button with pure vector X bars
function UIStyle.makeCloseButton(parent: Instance, onClick: () -> ()): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = "CloseButton"
	btn.AnchorPoint = Vector2.new(0.5, 0.5)
	btn.Position = UDim2.new(1, -6, 0, 8)
	btn.Size = UDim2.fromOffset(48, 48)
	btn.Rotation = 4
	btn.BackgroundColor3 = UIStyle.Colors.RedClose
	btn.AutoButtonColor = true
	btn.Text = ""
	btn.ZIndex = 25
	btn.Parent = parent
	UIStyle.addCorner(btn, 12)
	UIStyle.addStroke(btn, UIStyle.Colors.StrokeDark, 2.6)
	UIStyle.addGradient(btn, Color3.fromRGB(252, 102, 102), Color3.fromRGB(224, 64, 64), 90)

	for _, angle in { 45, -45 } do
		local bar = Instance.new("Frame")
		bar.AnchorPoint = Vector2.new(0.5, 0.5)
		bar.Position = UDim2.fromScale(0.5, 0.5)
		bar.Size = UDim2.fromOffset(26, 6)
		bar.Rotation = angle
		bar.BackgroundColor3 = Color3.new(1, 1, 1)
		bar.BorderSizePixel = 0
		bar.ZIndex = 26
		bar.Parent = btn
		UIStyle.addCorner(bar, 3)
	end

	btn.Activated:Connect(onClick)
	return btn
end

-- Illustrated golden supply crate icon (pure frames, looks crisp at any resolution)
function UIStyle.makeCrateGraphic(parent: Instance, sizePx: number, pos: UDim2, anchor: Vector2?): Frame
	local box = Instance.new("Frame")
	box.Name = "CrateGraphic"
	box.AnchorPoint = anchor or Vector2.new(0.5, 0.5)
	box.Position = pos
	box.Size = UDim2.fromOffset(sizePx, math.floor(sizePx * 0.82))
	box.BackgroundColor3 = Color3.fromRGB(238, 178, 48)
	box.Parent = parent
	UIStyle.addCorner(box, 8)
	UIStyle.addStroke(box, UIStyle.Colors.StrokeDark, 2.2)
	UIStyle.addGradient(box, Color3.fromRGB(255, 214, 82), Color3.fromRGB(208, 140, 32), 90)

	local lid = Instance.new("Frame")
	lid.Size = UDim2.new(1, 4, 0.28, 0)
	lid.Position = UDim2.fromOffset(-2, 0)
	lid.BackgroundColor3 = Color3.fromRGB(82, 96, 122)
	lid.Parent = box
	UIStyle.addCorner(lid, 6)
	UIStyle.addStroke(lid, UIStyle.Colors.StrokeDark, 1.8)

	for _, xScale in { 0.22, 0.78 } do
		local strap = Instance.new("Frame")
		strap.AnchorPoint = Vector2.new(0.5, 0)
		strap.Position = UDim2.fromScale(xScale, 0)
		strap.Size = UDim2.new(0.13, 0, 1, 0)
		strap.BackgroundColor3 = Color3.fromRGB(62, 74, 96)
		strap.BorderSizePixel = 0
		strap.Parent = box
	end

	local latch = Instance.new("Frame")
	latch.AnchorPoint = Vector2.new(0.5, 0.5)
	latch.Position = UDim2.fromScale(0.5, 0.55)
	latch.Size = UDim2.fromScale(0.32, 0.34)
	latch.BackgroundColor3 = Color3.fromRGB(40, 48, 64)
	latch.Parent = box
	UIStyle.addCorner(latch, 4)

	local star = Instance.new("Frame")
	star.AnchorPoint = Vector2.new(0.5, 0.5)
	star.Position = UDim2.fromScale(0.5, 0.5)
	star.Size = UDim2.fromScale(0.45, 0.45)
	star.Rotation = 45
	star.BackgroundColor3 = Color3.fromRGB(255, 222, 92)
	star.BorderSizePixel = 0
	star.Parent = latch
	return box
end

-- 14-segment color-coded stat bar with persistent bright-green upgrade delta segments
function UIStyle.makeSegmentedBar(parent: Instance, pos: UDim2, size: UDim2, baseCount: number, compareCount: number?, fillColor: Color3): Frame
	local row = Instance.new("Frame")
	row.Position = pos
	row.Size = size
	row.BackgroundTransparency = 1
	row.Parent = parent

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 3)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Parent = row

	local totalSegments = 14
	local targetVal = compareCount or baseCount

	for i = 1, totalSegments do
		local seg = Instance.new("Frame")
		seg.LayoutOrder = i
		seg.Size = UDim2.new(1 / totalSegments, -3, 1, 0)
		seg.BorderSizePixel = 0
		if compareCount ~= nil and compareCount > baseCount and i > baseCount and i <= compareCount then
			seg.BackgroundColor3 = UIStyle.Colors.TickDelta
		elseif i <= math.min(baseCount, targetVal) then
			seg.BackgroundColor3 = fillColor
		else
			seg.BackgroundColor3 = UIStyle.Colors.TickEmpty
		end
		seg.Parent = row
		UIStyle.addCorner(seg, 3)
	end
	return row
end

local function computeExactAABB(inst: Instance): (Vector3, Vector3)
	local minV = Vector3.new(1e9, 1e9, 1e9)
	local maxV = Vector3.new(-1e9, -1e9, -1e9)
	local found = false
	for _, p in inst:GetDescendants() do
		if p:IsA("BasePart") then
			found = true
			local cf = p.CFrame
			local hs = p.Size * 0.5
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local pt = cf:PointToWorldSpace(Vector3.new(sx * hs.X, sy * hs.Y, sz * hs.Z))
						minV = Vector3.new(math.min(minV.X, pt.X), math.min(minV.Y, pt.Y), math.min(minV.Z, pt.Z))
						maxV = Vector3.new(math.max(maxV.X, pt.X), math.max(maxV.Y, pt.Y), math.max(maxV.Z, pt.Z))
					end
				end
			end
		end
	end
	if not found then
		return Vector3.zero, Vector3.new(2, 2, 2)
	end
	return (minV + maxV) * 0.5, (maxV - minV)
end

-- Attaches a crisp, tightly framed 3D model preview into a ViewportFrame
-- Supports "Weapon" (5 blasters), "Armor" (4 vests), "Grenade" (3 grenades), and "Shelter" (ConcreteBarrier / SentryTurret)
function UIStyle.populateViewport(vp: ViewportFrame, kind: string, itemId: string)
	for _, c in vp:GetChildren() do
		if c:IsA("WorldModel") or c:IsA("Model") or c:IsA("Camera") then
			c:Destroy()
		end
	end

	local coreFolder = ReplicatedStorage:FindFirstChild("Core")
	if not coreFolder then
		return
	end

	local src: Instance? = nil
	if kind == "Shelter" then
		local shelterAssets = coreFolder:FindFirstChild("ShelterAssets")
		src = shelterAssets and shelterAssets:FindFirstChild(itemId)
	else
		local previewRoot = coreFolder:FindFirstChild("PreviewModels")
		local bucketName = if kind == "Armor" then "Armors" elseif kind == "Grenade" then "Grenades" else "Weapons"
		local bucket = previewRoot and previewRoot:FindFirstChild(bucketName)
		src = bucket and bucket:FindFirstChild(itemId)
	end
	if not src or not src:IsA("Model") then
		return
	end

	local world = Instance.new("WorldModel")
	world.Parent = vp

	local clone = src:Clone()
	clone.PrimaryPart = nil
	local c0, _ = computeExactAABB(clone)
	clone.WorldPivot = CFrame.new(c0)
	clone:PivotTo(CFrame.new(0, 0, 0))
	clone.Parent = world

	local center, sz = computeExactAABB(clone)
	local cam = Instance.new("Camera")
	cam.FieldOfView = 34

	if kind == "Weapon" then
		-- All 5 weapons point -Z with height +Y: side-3/4 camera (+X, slight +Y, slight -Z) shows full rifle silhouette with clean margin!
		local span = math.max(sz.Z * 0.96, sz.Y * 1.5, 2.0)
		local dist = span * 1.44
		local offset = Vector3.new(dist * 0.94, dist * 0.16, -dist * 0.30)
		cam.CFrame = CFrame.lookAt(center + offset, center + Vector3.new(0, 0.02, -0.04))
	elseif kind == "Armor" then
		-- Vests face -Z with shoulders along X: front-3/4 camera (-Z, slight +X, slight +Y) shows chest pouches & pauldrons!
		local span = math.max(sz.X * 0.98, sz.Y * 1.18, 1.7)
		local dist = span * 1.46
		local offset = Vector3.new(dist * 0.34, dist * 0.16, -dist * 0.94)
		cam.CFrame = CFrame.lookAt(center + offset, center)
	elseif kind == "Grenade" then
		local span = math.max(sz.X, sz.Y, sz.Z, 0.95)
		local dist = span * 1.66
		local offset = Vector3.new(dist * 0.68, dist * 0.28, -dist * 0.68)
		cam.CFrame = CFrame.lookAt(center + offset, center)
	else
		-- Shelter 3D props (ConcreteBarrier, SentryTurret)
		local span = math.max(sz.X, sz.Y, sz.Z, 2.0)
		local dist = span * 1.18
		local offset = Vector3.new(dist * 0.68, dist * 0.42, -dist * 0.78)
		cam.CFrame = CFrame.lookAt(center + offset, center)
	end

	cam.Parent = vp
	vp.CurrentCamera = cam
	vp.Ambient = Color3.fromRGB(205, 216, 236)
	vp.LightColor = Color3.fromRGB(255, 248, 232)
	vp.LightDirection = Vector3.new(-0.55, -0.85, 0.55)
end

return UIStyle

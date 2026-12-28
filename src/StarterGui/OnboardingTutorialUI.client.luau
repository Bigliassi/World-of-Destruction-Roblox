--!strict
--[[
	OnboardingTutorialUI.client.luau
	World of Destruction: Alien City Defense (Cloud Version 15)

	Zero-Text Pause-and-Spotlight Interactive Action-Guided Coach:
	  1. 100% wordless (ZERO TextLabels, ZERO words or sentences): guides players of all
	     ages purely via a 4-panel click-blocking dimmed spotlight cutout, pulsing warm
	     golden frame + expanding ripple ring, bouncing vector gloved hand, and device-aware
	     visual input badge (PC Mouse Left-Click, Console Cross / R2 silhouette + auto
	     GamepadService cursor snap, Touch concentric tap rings).
	  2. Coordinates server-side gameplay freeze via TutorialEvent("SetTutorialPause", bool)
	     so enemies and vehicle drift pause safely while spotlighting live action targets.
	  3. Runs automatically once per Cloud v15 profile (CoachV15Completed ~= true) and
	     replays from Step 1 whenever InteractiveCoachReplayRequested changes.
]]

local CollectionService = game:GetService("CollectionService")
local GamepadService = game:GetService("GamepadService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- Always expose full HUD buttons from frame 0
player:SetAttribute("TutorialHudStage", 5)
if player:GetAttribute("InteractiveCoachStep") == nil then
	player:SetAttribute("InteractiveCoachStep", 0)
end

for _, oldChild in ipairs(playerGui:GetChildren()) do
	if oldChild.Name == "WODOnboardingTutorialGui" then
		oldChild:Destroy()
	end
end
local old3D = Workspace:FindFirstChild("WODTutorial3DGuide")
if old3D then
	old3D:Destroy()
end

--------------------------------------------------------------------------------
-- Remotes & Palette Constants
--------------------------------------------------------------------------------
local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 10)
local function getTutorialRemote(): RemoteEvent?
	if not remotesFolder then
		return nil
	end
	local r = remotesFolder:FindFirstChild("TutorialEvent") or remotesFolder:WaitForChild("TutorialEvent", 4)
	if r and r:IsA("RemoteEvent") then
		return r
	end
	return nil
end

local TutorialRemote = getTutorialRemote()

local COL_MASK_DARK = Color3.fromRGB(8, 12, 22)
local COL_GOLD_WARM = Color3.fromRGB(250, 204, 21)
local COL_GOLD_BRIGHT = Color3.fromRGB(255, 240, 138)
local COL_GLOVE_WHITE = Color3.fromRGB(255, 255, 255)
local COL_GLOVE_STITCH = Color3.fromRGB(203, 213, 225)
local COL_OUTLINE_DARK = Color3.fromRGB(15, 23, 42)
local COL_BADGE_BG = Color3.fromRGB(15, 23, 42)
local COL_CONSOLE_BLUE = Color3.fromRGB(30, 58, 138)
local COL_CONSOLE_RING = Color3.fromRGB(96, 165, 250)
local COL_TOUCH_CYAN = Color3.fromRGB(56, 224, 255)
local COL_TACTICAL_AMBER = Color3.fromRGB(235, 162, 42)

--------------------------------------------------------------------------------
-- Tactile Audio Sparkle Helper
--------------------------------------------------------------------------------
local function playCoachChime(pitch: number, volume: number)
	local s = Instance.new("Sound")
	s.Name = "WODCoachStepChime"
	s.SoundId = "rbxassetid://9125402735"
	s.PlaybackSpeed = pitch
	s.Volume = volume
	s.Parent = SoundService
	s.Ended:Once(function()
		pcall(function()
			s:Destroy()
		end)
	end)
	local ok = pcall(function()
		s:Play()
	end)
	if not ok then
		s:Destroy()
	end
end

--------------------------------------------------------------------------------
-- Soften Any Server-Spawned Neon Tutorial Props into Muted Warm Amber
--------------------------------------------------------------------------------
local softenedParts: { [Instance]: boolean } = (setmetatable({}, { __mode = "k" }) :: any)

local function softenServerTutorialVisuals()
	local container = Workspace:FindFirstChild("OnboardingTutorialTargets_" .. tostring(player.UserId))
	if not container then
		return
	end
	for _, desc in ipairs(container:GetDescendants()) do
		local d: any = desc
		if not softenedParts[desc] then
			if d:IsA("BasePart") then
				local lname = string.lower(tostring(d.Name))
				if
					string.find(lname, "ring", 1, true)
					or string.find(lname, "arrow", 1, true)
					or string.find(lname, "beacon", 1, true)
					or d.Material == Enum.Material.Neon
				then
					d.Material = Enum.Material.SmoothPlastic
					d.Reflectance = 0
					d.Transparency = math.max(tonumber(d.Transparency) or 0, 0.48)
					local c = d.Color
					if c.R > 0.85 and c.G > 0.85 and c.B > 0.85 then
						d.Color = COL_TACTICAL_AMBER
					end
				end
				softenedParts[desc] = true
			elseif d:IsA("PointLight") or d:IsA("SurfaceLight") or d:IsA("SpotLight") then
				d.Brightness = math.min(tonumber(d.Brightness) or 0.7, 0.7)
				softenedParts[desc] = true
			end
		end
	end
end

--------------------------------------------------------------------------------
-- Build 100% Wordless Pause-and-Spotlight ScreenGui (ZERO TextLabels!)
--------------------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "WODOnboardingTutorialGui"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 88
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Enabled = false
gui.Parent = playerGui

local overlayRoot = Instance.new("Frame")
overlayRoot.Name = "OverlayRoot"
overlayRoot.Size = UDim2.fromScale(1, 1)
overlayRoot.Position = UDim2.fromScale(0, 0)
overlayRoot.BackgroundTransparency = 1
overlayRoot.BorderSizePixel = 0
overlayRoot.Active = false
overlayRoot.Selectable = false
overlayRoot.Parent = gui

local function makeCorner(parent: Instance, radiusPx: number): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radiusPx)
	c.Parent = parent
	return c
end

local function makeStroke(parent: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.LineJoinMode = Enum.LineJoinMode.Round
	s.Parent = parent
	return s
end

local function makeDecorFrame(
	parent: Instance,
	name: string,
	pos: UDim2,
	size: UDim2,
	bgColor: Color3,
	bgTrans: number,
	zIndex: number
): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.Position = pos
	f.Size = size
	f.BackgroundColor3 = bgColor
	f.BackgroundTransparency = bgTrans
	f.BorderSizePixel = 0
	f.Active = false
	f.Selectable = false
	f.ZIndex = zIndex
	f.Parent = parent
	return f
end

local function makeMaskPanel(name: string): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.Active = true
	btn.Selectable = false
	btn.BackgroundColor3 = COL_MASK_DARK
	btn.BackgroundTransparency = 0.45
	btn.BorderSizePixel = 0
	btn.ZIndex = 5
	btn.Parent = overlayRoot
	return btn
end

-- 4 click-blocking dimmed panels tiling strictly around the open spotlight cutout hole
local topMask = makeMaskPanel("TopMask")
local bottomMask = makeMaskPanel("BottomMask")
local leftMask = makeMaskPanel("LeftMask")
local rightMask = makeMaskPanel("RightMask")

-- Decorative Spotlight Ripple + Soft Halo + Pulsing Golden Border (Active = false so clicks pass 100% through!)
local spotlightRipple = makeDecorFrame(
	overlayRoot,
	"SpotlightRipple",
	UDim2.fromOffset(0, 0),
	UDim2.fromOffset(100, 100),
	COL_GOLD_WARM,
	1,
	11
)
spotlightRipple.AnchorPoint = Vector2.new(0.5, 0.5)
makeCorner(spotlightRipple, 18)
local rippleStroke = makeStroke(spotlightRipple, COL_GOLD_WARM, 2.8, 0.15)

local spotlightOuterGlow = makeDecorFrame(
	overlayRoot,
	"SpotlightOuterGlow",
	UDim2.fromOffset(0, 0),
	UDim2.fromOffset(100, 100),
	COL_GOLD_BRIGHT,
	1,
	12
)
spotlightOuterGlow.AnchorPoint = Vector2.new(0.5, 0.5)
makeCorner(spotlightOuterGlow, 18)
local outerGlowStroke = makeStroke(spotlightOuterGlow, COL_GOLD_BRIGHT, 6.0, 0.65)

local spotlightBorder = makeDecorFrame(
	overlayRoot,
	"SpotlightBorder",
	UDim2.fromOffset(0, 0),
	UDim2.fromOffset(100, 100),
	COL_GOLD_WARM,
	1,
	14
)
spotlightBorder.AnchorPoint = Vector2.new(0.5, 0.5)
makeCorner(spotlightBorder, 16)
local borderStroke = makeStroke(spotlightBorder, COL_GOLD_WARM, 4.0, 0.0)

--------------------------------------------------------------------------------
-- Animated Bouncing Vector Gloved Hand (96x96 canvas; fingertip at (48, 6) = -42Y from center)
--------------------------------------------------------------------------------
local bouncingPointerHand = makeDecorFrame(
	overlayRoot,
	"BouncingPointerHand",
	UDim2.fromOffset(0, 0),
	UDim2.fromOffset(96, 96),
	COL_GLOVE_WHITE,
	1,
	20
)
bouncingPointerHand.AnchorPoint = Vector2.new(0.5, 0.5)

do
	local handShadow = makeDecorFrame(
		bouncingPointerHand,
		"HandDropShadow",
		UDim2.fromOffset(37, 22),
		UDim2.fromOffset(44, 58),
		COL_MASK_DARK,
		0.62,
		20
	)
	makeCorner(handShadow, 18)

	local pinky = makeDecorFrame(
		bouncingPointerHand,
		"PinkyFinger",
		UDim2.fromOffset(70, 33),
		UDim2.fromOffset(10, 16),
		COL_GLOVE_WHITE,
		0,
		21
	)
	makeCorner(pinky, 5)
	makeStroke(pinky, COL_OUTLINE_DARK, 2)

	local ringFinger = makeDecorFrame(
		bouncingPointerHand,
		"RingFinger",
		UDim2.fromOffset(61, 29),
		UDim2.fromOffset(11, 18),
		COL_GLOVE_WHITE,
		0,
		21
	)
	makeCorner(ringFinger, 6)
	makeStroke(ringFinger, COL_OUTLINE_DARK, 2)

	local middleFinger = makeDecorFrame(
		bouncingPointerHand,
		"MiddleFinger",
		UDim2.fromOffset(52, 26),
		UDim2.fromOffset(12, 19),
		COL_GLOVE_WHITE,
		0,
		21
	)
	makeCorner(middleFinger, 6)
	makeStroke(middleFinger, COL_OUTLINE_DARK, 2)

	local thumb = makeDecorFrame(
		bouncingPointerHand,
		"Thumb",
		UDim2.fromOffset(29, 34),
		UDim2.fromOffset(14, 26),
		COL_GLOVE_WHITE,
		0,
		21
	)
	thumb.Rotation = -32
	makeCorner(thumb, 7)
	makeStroke(thumb, COL_OUTLINE_DARK, 2)

	local indexFinger = makeDecorFrame(
		bouncingPointerHand,
		"IndexFinger",
		UDim2.fromOffset(41, 6),
		UDim2.fromOffset(14, 38),
		COL_GLOVE_WHITE,
		0,
		22
	)
	makeCorner(indexFinger, 7)
	makeStroke(indexFinger, COL_OUTLINE_DARK, 2)

	local tipCap = makeDecorFrame(
		bouncingPointerHand,
		"IndexTipHighlight",
		UDim2.fromOffset(44, 9),
		UDim2.fromOffset(8, 8),
		COL_GOLD_BRIGHT,
		0.38,
		23
	)
	makeCorner(tipCap, 4)

	local palm = makeDecorFrame(
		bouncingPointerHand,
		"GlovedPalm",
		UDim2.fromOffset(39, 36),
		UDim2.fromOffset(41, 35),
		COL_GLOVE_WHITE,
		0,
		23
	)
	makeCorner(palm, 14)
	makeStroke(palm, COL_OUTLINE_DARK, 2)

	local stitchL = makeDecorFrame(
		palm,
		"GloveStitchL",
		UDim2.fromOffset(15, 11),
		UDim2.fromOffset(2, 13),
		COL_GLOVE_STITCH,
		0.15,
		24
	)
	makeCorner(stitchL, 1)

	local stitchR = makeDecorFrame(
		palm,
		"GloveStitchR",
		UDim2.fromOffset(23, 11),
		UDim2.fromOffset(2, 13),
		COL_GLOVE_STITCH,
		0.15,
		24
	)
	makeCorner(stitchR, 1)

	local cuff = makeDecorFrame(
		bouncingPointerHand,
		"CommanderGoldCuff",
		UDim2.fromOffset(41, 68),
		UDim2.fromOffset(37, 14),
		COL_GOLD_WARM,
		0,
		24
	)
	makeCorner(cuff, 6)
	makeStroke(cuff, COL_OUTLINE_DARK, 2)

	local cuffGem = makeDecorFrame(
		cuff,
		"CuffStudGem",
		UDim2.fromOffset(15, 4),
		UDim2.fromOffset(7, 6),
		COL_TOUCH_CYAN,
		0,
		25
	)
	makeCorner(cuffGem, 3)
end

--------------------------------------------------------------------------------
-- Device-Aware Visual Input Icon Badge (PC Mouse / Console (X) & R2 / Touch Rings)
--------------------------------------------------------------------------------
local inputIconBadge = makeDecorFrame(
	overlayRoot,
	"InputIconBadge",
	UDim2.fromOffset(0, 0),
	UDim2.fromOffset(46, 46),
	COL_BADGE_BG,
	0.08,
	25
)
inputIconBadge.AnchorPoint = Vector2.new(0.5, 0.5)
makeCorner(inputIconBadge, 14)
makeStroke(inputIconBadge, COL_GOLD_WARM, 2.0, 0.05)

-- 1. PC Mouse Group (with pulsing filled golden Left Mouse Button!)
local mouseIconGroup = makeDecorFrame(inputIconBadge, "MouseIconGroup", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), COL_BADGE_BG, 1, 26)
local mouseLeftFill: Frame
do
	local mouseShell = makeDecorFrame(mouseIconGroup, "MouseShell", UDim2.fromOffset(13, 8), UDim2.fromOffset(20, 30), Color3.fromRGB(30, 41, 59), 0, 26)
	makeCorner(mouseShell, 10)
	makeStroke(mouseShell, COL_GLOVE_WHITE, 1.8)

	mouseLeftFill = makeDecorFrame(mouseShell, "MouseLeftButtonHighlight", UDim2.fromOffset(2, 2), UDim2.fromOffset(7, 11), COL_GOLD_WARM, 0, 27)
	makeCorner(mouseLeftFill, 4)

	makeDecorFrame(mouseShell, "MouseTopSplit", UDim2.fromOffset(9, 1), UDim2.fromOffset(2, 13), COL_GLOVE_WHITE, 0.15, 28)
	makeDecorFrame(mouseShell, "MouseMidSeam", UDim2.fromOffset(1, 14), UDim2.fromOffset(18, 2), COL_GLOVE_WHITE, 0.25, 28)

	local wheel = makeDecorFrame(mouseShell, "ScrollWheel", UDim2.fromOffset(9, 5), UDim2.fromOffset(2, 5), COL_GLOVE_WHITE, 0, 29)
	makeCorner(wheel, 1)
end

-- 2. Console Cross (X) Face Button Group
local gamepadCrossGroup = makeDecorFrame(inputIconBadge, "GamepadCrossGroup", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), COL_BADGE_BG, 1, 26)
local crossCircle: Frame
do
	crossCircle = makeDecorFrame(gamepadCrossGroup, "ConsoleFaceCircle", UDim2.fromOffset(8, 8), UDim2.fromOffset(30, 30), COL_CONSOLE_BLUE, 0, 26)
	makeCorner(crossCircle, 15)
	makeStroke(crossCircle, COL_CONSOLE_RING, 2.0)

	local barA = makeDecorFrame(crossCircle, "CrossBarA", UDim2.fromOffset(7, 13), UDim2.fromOffset(16, 3), COL_GLOVE_WHITE, 0, 27)
	barA.Rotation = 45
	makeCorner(barA, 2)

	local barB = makeDecorFrame(crossCircle, "CrossBarB", UDim2.fromOffset(7, 13), UDim2.fromOffset(16, 3), COL_GLOVE_WHITE, 0, 27)
	barB.Rotation = -45
	makeCorner(barB, 2)
end

-- 3. Console Right Trigger (R2) Silhouette Group (for Step 5 3D Fire!)
local gamepadTriggerGroup = makeDecorFrame(inputIconBadge, "GamepadTriggerGroup", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), COL_BADGE_BG, 1, 26)
local triggerLever: Frame
do
	local shoulderCap = makeDecorFrame(gamepadTriggerGroup, "TriggerShoulderCap", UDim2.fromOffset(10, 10), UDim2.fromOffset(24, 7), Color3.fromRGB(148, 163, 184), 0, 26)
	makeCorner(shoulderCap, 4)
	makeStroke(shoulderCap, COL_GLOVE_WHITE, 1.4)

	triggerLever = makeDecorFrame(gamepadTriggerGroup, "TriggerPullLever", UDim2.fromOffset(18, 15), UDim2.fromOffset(11, 20), COL_GOLD_WARM, 0, 27)
	triggerLever.Rotation = 20
	makeCorner(triggerLever, 5)
	makeStroke(triggerLever, COL_GLOVE_WHITE, 1.5)

	local spark1 = makeDecorFrame(gamepadTriggerGroup, "TriggerSpark1", UDim2.fromOffset(31, 20), UDim2.fromOffset(7, 2), COL_GOLD_BRIGHT, 0.1, 27)
	spark1.Rotation = -18
	makeCorner(spark1, 1)

	local spark2 = makeDecorFrame(gamepadTriggerGroup, "TriggerSpark2", UDim2.fromOffset(31, 27), UDim2.fromOffset(7, 2), COL_GOLD_BRIGHT, 0.1, 27)
	spark2.Rotation = 18
	makeCorner(spark2, 1)
end

-- 4. Touch Concentric Tap Circles Group
local touchTapGroup = makeDecorFrame(inputIconBadge, "TouchTapGroup", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), COL_BADGE_BG, 1, 26)
local touchOuterRing: Frame
local touchInnerRing: Frame
local touchOuterStroke: UIStroke
local touchInnerStroke: UIStroke
do
	touchOuterRing = makeDecorFrame(touchTapGroup, "TouchOuterRing", UDim2.fromScale(0.5, 0.5), UDim2.fromOffset(34, 34), COL_TOUCH_CYAN, 1, 26)
	touchOuterRing.AnchorPoint = Vector2.new(0.5, 0.5)
	makeCorner(touchOuterRing, 18)
	touchOuterStroke = makeStroke(touchOuterRing, COL_TOUCH_CYAN, 1.8, 0.35)

	touchInnerRing = makeDecorFrame(touchTapGroup, "TouchInnerRing", UDim2.fromScale(0.5, 0.5), UDim2.fromOffset(22, 22), COL_GOLD_WARM, 1, 27)
	touchInnerRing.AnchorPoint = Vector2.new(0.5, 0.5)
	makeCorner(touchInnerRing, 12)
	touchInnerStroke = makeStroke(touchInnerRing, COL_GOLD_WARM, 2.0, 0.15)

	local tapDot = makeDecorFrame(touchTapGroup, "TouchCenterDot", UDim2.fromScale(0.5, 0.5), UDim2.fromOffset(10, 10), COL_GOLD_BRIGHT, 0, 28)
	tapDot.AnchorPoint = Vector2.new(0.5, 0.5)
	makeCorner(tapDot, 5)
end

--------------------------------------------------------------------------------
-- Tiny Corner Icon-Only Skip Button ("CoachSkipIconBtn" - Double Chevron ">>")
--------------------------------------------------------------------------------
local coachSkipIconBtn = Instance.new("TextButton")
coachSkipIconBtn.Name = "CoachSkipIconBtn"
coachSkipIconBtn.Text = ""
coachSkipIconBtn.AutoButtonColor = false
coachSkipIconBtn.Active = true
coachSkipIconBtn.Selectable = false
coachSkipIconBtn.AnchorPoint = Vector2.new(0.5, 0)
coachSkipIconBtn.Position = UDim2.new(0.5, 0, 0, 10)
coachSkipIconBtn.Size = UDim2.fromOffset(36, 36)
coachSkipIconBtn.BackgroundColor3 = COL_BADGE_BG
coachSkipIconBtn.BackgroundTransparency = 0.45
coachSkipIconBtn.BorderSizePixel = 0
coachSkipIconBtn.ZIndex = 30
coachSkipIconBtn.Parent = overlayRoot
makeCorner(coachSkipIconBtn, 10)
makeStroke(coachSkipIconBtn, Color3.fromRGB(148, 163, 184), 1.5, 0.45)

do
	local chevCol = Color3.fromRGB(226, 232, 240)
	local c1Top = makeDecorFrame(coachSkipIconBtn, "Chev1Top", UDim2.fromOffset(9, 14), UDim2.fromOffset(9, 2), chevCol, 0.1, 31)
	c1Top.Rotation = 38
	makeCorner(c1Top, 1)

	local c1Bot = makeDecorFrame(coachSkipIconBtn, "Chev1Bot", UDim2.fromOffset(9, 20), UDim2.fromOffset(9, 2), chevCol, 0.1, 31)
	c1Bot.Rotation = -38
	makeCorner(c1Bot, 1)

	local c2Top = makeDecorFrame(coachSkipIconBtn, "Chev2Top", UDim2.fromOffset(18, 14), UDim2.fromOffset(9, 2), chevCol, 0.1, 31)
	c2Top.Rotation = 38
	makeCorner(c2Top, 1)

	local c2Bot = makeDecorFrame(coachSkipIconBtn, "Chev2Bot", UDim2.fromOffset(18, 20), UDim2.fromOffset(9, 2), chevCol, 0.1, 31)
	c2Bot.Rotation = -38
	makeCorner(c2Bot, 1)
end

--------------------------------------------------------------------------------
-- UI Visibility, Clipping & Target Discovery Helpers
--------------------------------------------------------------------------------
local function isGuiObjectVisibleOnScreen(obj: GuiObject?, minW: number?, minH: number?): boolean
	if not obj or not obj.Parent then
		return false
	end
	local cur: Instance? = obj
	local reachedPlayerGui = false
	while cur do
		if cur == playerGui then
			reachedPlayerGui = true
			break
		end
		if cur:IsA("ScreenGui") then
			if not cur.Enabled then
				return false
			end
		elseif cur:IsA("GuiObject") then
			if not cur.Visible then
				return false
			end
		elseif cur:IsA("LayerCollector") then
			if not cur.Enabled then
				return false
			end
		end
		cur = cur.Parent
	end
	if not reachedPlayerGui then
		return false
	end

	local sz = obj.AbsoluteSize
	if sz.X < (minW or 14) or sz.Y < (minH or 14) then
		return false
	end

	-- Verify center is not clipped out of any ClipsDescendants / ScrollingFrame ancestor
	local pos = obj.AbsolutePosition
	local cx = pos.X + sz.X * 0.5
	local cy = pos.Y + sz.Y * 0.5
	local anc = obj.Parent
	while anc and anc ~= playerGui do
		if anc:IsA("GuiObject") and anc.ClipsDescendants then
			local ap = anc.AbsolutePosition
			local as = anc.AbsoluteSize
			if cx < ap.X + 2 or cx > ap.X + as.X - 2 or cy < ap.Y + 2 or cy > ap.Y + as.Y - 2 then
				return false
			end
		end
		anc = anc.Parent
	end
	return true
end

local function scrollIntoParentViewIfNeeded(obj: GuiObject)
	local anc = obj.Parent
	while anc and anc ~= playerGui do
		if anc:IsA("ScrollingFrame") then
			local ap = anc.AbsolutePosition
			local as = anc.AbsoluteSize
			local op = obj.AbsolutePosition
			local osz = obj.AbsoluteSize
			if op.Y < ap.Y or (op.Y + osz.Y) > (ap.Y + as.Y) then
				local deltaY = (op.Y - ap.Y) - 16
				local curCanvas = anc.CanvasPosition
				anc.CanvasPosition = Vector2.new(curCanvas.X, math.max(0, curCanvas.Y + deltaY))
			end
			break
		end
		anc = anc.Parent
	end
end

local function findVisibleGuiByExactNames(names: { string }, rootScope: Instance?): GuiObject?
	local scope = rootScope or playerGui
	for _, targetName in ipairs(names) do
		for _, desc in ipairs(scope:GetDescendants()) do
			if desc.Name == targetName and desc:IsA("GuiObject") and not desc:IsDescendantOf(gui) then
				scrollIntoParentViewIfNeeded(desc)
				if isGuiObjectVisibleOnScreen(desc, 16, 16) then
					return desc
				end
			end
		end
	end
	return nil
end

local function findVisibleGuiByPredicate(pred: (GuiObject) -> boolean, rootScope: Instance?): GuiObject?
	local scope = rootScope or playerGui
	for _, desc in ipairs(scope:GetDescendants()) do
		if desc:IsA("GuiObject") and not desc:IsDescendantOf(gui) and pred(desc) then
			if isGuiObjectVisibleOnScreen(desc, 18, 18) then
				return desc
			end
		end
	end
	return nil
end

local function findOpenShopScreenGui(): ScreenGui?
	for _, child in ipairs(playerGui:GetChildren()) do
		if child:IsA("ScreenGui") and child ~= gui and child.Enabled then
			local n = string.lower(child.Name)
			if
				string.find(n, "shop", 1, true)
				or string.find(n, "garage", 1, true)
				or string.find(n, "armory", 1, true)
				or string.find(n, "inventory", 1, true)
			then
				local closeBtn = findVisibleGuiByExactNames({ "CloseBtn", "ShopCloseBtn", "ModalCloseBtn" }, child)
				if closeBtn then
					return child
				end
				local anyCard = findVisibleGuiByPredicate(function(g: GuiObject): boolean
					return string.sub(g.Name, 1, 11) == "WeaponCard_"
						or string.sub(g.Name, 1, 13) == "CategoryTile_"
				end, child)
				if anyCard then
					return child
				end
			end
		end
	end
	-- Also check if Shop modal lives inside another enabled ScreenGui
	for _, child in ipairs(playerGui:GetChildren()) do
		if child:IsA("ScreenGui") and child ~= gui and child.Enabled then
			local weaponCard = findVisibleGuiByPredicate(function(g: GuiObject): boolean
				return string.sub(g.Name, 1, 11) == "WeaponCard_"
					or string.sub(g.Name, 1, 13) == "CategoryTile_"
			end, child)
			if weaponCard then
				return child
			end
		end
	end
	return nil
end

local function findShopCloseButton(): GuiObject?
	local shopGui = findOpenShopScreenGui()
	if shopGui then
		local exact = findVisibleGuiByExactNames({ "CloseBtn", "ShopCloseBtn", "HeaderCloseBtn" }, shopGui)
		if exact then
			return exact
		end
		local fallback = findVisibleGuiByPredicate(function(g: GuiObject): boolean
			if not g:IsA("GuiButton") then
				return false
			end
			local ln = string.lower(g.Name)
			return string.find(ln, "close", 1, true) ~= nil
		end, shopGui)
		if fallback then
			return fallback
		end
	end
	local activeModal = tostring(player:GetAttribute("ActiveModal") or "")
	if activeModal ~= "" then
		return findVisibleGuiByExactNames({ "CloseBtn", "ShopCloseBtn" }, playerGui)
	end
	return nil
end

local function isShopCurrentlyOpen(): boolean
	if findOpenShopScreenGui() ~= nil then
		return true
	end
	local modal = string.lower(tostring(player:GetAttribute("ActiveModal") or ""))
	if
		string.find(modal, "shop", 1, true)
		or string.find(modal, "garage", 1, true)
		or string.find(modal, "inventory", 1, true)
		or string.find(modal, "armory", 1, true)
	then
		return true
	end
	return false
end

local function isPlayerSeatedInVehicle(): boolean
	if player:GetAttribute("IsDriving") == true then
		return true
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and hum.SeatPart ~= nil then
		return true
	end
	return false
end

local function isWardrobeCreatorOpen(): boolean
	local wardrobe = playerGui:FindFirstChild("WorldOfDestructionWardrobeGui")
	if wardrobe and wardrobe:IsA("ScreenGui") and wardrobe.Enabled then
		local modal = wardrobe:FindFirstChild("CreatorModal")
		if modal and modal:IsA("GuiObject") and modal.Visible then
			return true
		end
	end
	return false
end

local function findPrimaryClickableButton(rootObj: GuiObject): GuiObject
	if rootObj:IsA("GuiButton") then
		return rootObj
	end
	local bestBtn: GuiButton? = nil
	local bestArea = -1
	for _, desc in ipairs(rootObj:GetDescendants()) do
		if desc:IsA("GuiButton") and isGuiObjectVisibleOnScreen(desc, 10, 10) then
			local area = desc.AbsoluteSize.X * desc.AbsoluteSize.Y
			if area > bestArea then
				bestArea = area
				bestBtn = desc
			end
		end
	end
	return bestBtn or rootObj
end

--------------------------------------------------------------------------------
-- Server Pause Sync & Active Spotlight State
--------------------------------------------------------------------------------
local serverPauseState = false

local function setServerPause(paused: boolean)
	if serverPauseState == paused and player:GetAttribute("TutorialPauseActive") == paused then
		return
	end
	serverPauseState = paused
	if not TutorialRemote then
		TutorialRemote = getTutorialRemote()
	end
	if TutorialRemote then
		TutorialRemote:FireServer("SetTutorialPause", paused)
	end
end

local spotlightVisible = false
local spotlightIsFireAction = false
local currentTargetResolver: (() -> GuiObject?)? = nil
local currentViewportHoleResolver: (() -> (number, number, number, number))? = nil
local spotlightActivatedFlag = false
local lastHoleX0 = 0
local lastHoleY0 = 0
local lastHoleX1 = 0
local lastHoleY1 = 0

local boundTargetObj: GuiObject? = nil
local boundButtonConns: { RBXScriptConnection } = {}
local lastGamepadFocusObj: GuiObject? = nil

local function clearTargetButtonBindings()
	for _, c in ipairs(boundButtonConns) do
		c:Disconnect()
	end
	table.clear(boundButtonConns)
	boundTargetObj = nil
end

local function bindTargetActivation(targetObj: GuiObject)
	if boundTargetObj == targetObj then
		return
	end
	clearTargetButtonBindings()
	boundTargetObj = targetObj

	local function onActivated()
		spotlightActivatedFlag = true
	end

	if targetObj:IsA("GuiButton") then
		table.insert(boundButtonConns, targetObj.Activated:Connect(onActivated))
	end
	for _, desc in ipairs(targetObj:GetDescendants()) do
		if desc:IsA("GuiButton") then
			table.insert(boundButtonConns, desc.Activated:Connect(onActivated))
		end
	end

	if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
		local focusObj = findPrimaryClickableButton(targetObj)
		if lastGamepadFocusObj ~= focusObj then
			lastGamepadFocusObj = focusObj
			pcall(function()
				GamepadService:EnableGamepadCursor(focusObj)
			end)
			if focusObj:IsA("GuiButton") and focusObj.Selectable then
				pcall(function()
					GuiService.SelectedObject = focusObj
				end)
			end
		end
	end
end

local function hideSpotlightOverlay()
	spotlightVisible = false
	spotlightIsFireAction = false
	currentTargetResolver = nil
	currentViewportHoleResolver = nil
	clearTargetButtonBindings()
	if lastGamepadFocusObj ~= nil then
		lastGamepadFocusObj = nil
		pcall(function()
			GamepadService:DisableGamepadCursor()
		end)
	end
	if gui.Enabled then
		gui.Enabled = false
	end
end

local function showSpotlightForGuiResolver(resolver: () -> GuiObject?, isFireStep: boolean?)
	spotlightActivatedFlag = false
	spotlightIsFireAction = (isFireStep == true)
	currentViewportHoleResolver = nil
	currentTargetResolver = resolver
	spotlightVisible = true
end

local function showSpotlightForViewportHole(holeResolver: () -> (number, number, number, number), isFireStep: boolean?)
	spotlightActivatedFlag = false
	spotlightIsFireAction = (isFireStep == true)
	currentTargetResolver = nil
	clearTargetButtonBindings()
	currentViewportHoleResolver = holeResolver
	spotlightVisible = true
end

--------------------------------------------------------------------------------
-- Frame-Accurate RenderStepped Spotlight Cutout, Ripple & Vector Hand Renderer
--------------------------------------------------------------------------------
local animClock = 0
local softenClock = 0

local function getOverlayOriginAndSize(): (Vector2, Vector2)
	local rs = overlayRoot.AbsoluteSize
	if gui.Enabled and rs.X >= 32 and rs.Y >= 32 then
		return overlayRoot.AbsolutePosition, rs
	end
	local cam = Workspace.CurrentCamera
	local vp = if cam then cam.ViewportSize else Vector2.new(1280, 720)
	local insetTL, _ = GuiService:GetGuiInset()
	return Vector2.new(-insetTL.X, -insetTL.Y), vp
end

local function applyHoleLayout(holeX: number, holeY: number, holeW: number, holeH: number, rootW: number, rootH: number)
	local hx0 = math.clamp(math.floor(holeX), 0, math.max(0, rootW - 8))
	local hy0 = math.clamp(math.floor(holeY), 0, math.max(0, rootH - 8))
	local hx1 = math.clamp(math.ceil(holeX + holeW), hx0 + 8, rootW)
	local hy1 = math.clamp(math.ceil(holeY + holeH), hy0 + 8, rootH)
	local hw = hx1 - hx0
	local hh = hy1 - hy0

	lastHoleX0 = hx0
	lastHoleY0 = hy0
	lastHoleX1 = hx1
	lastHoleY1 = hy1

	-- 4-panel non-overlapping click-blocking cutout (center hole is 100% uncovered!)
	topMask.Position = UDim2.fromOffset(0, 0)
	topMask.Size = UDim2.fromOffset(rootW, hy0)
	topMask.Visible = (hy0 > 0)

	bottomMask.Position = UDim2.fromOffset(0, hy1)
	bottomMask.Size = UDim2.fromOffset(rootW, math.max(0, rootH - hy1))
	bottomMask.Visible = ((rootH - hy1) > 0)

	leftMask.Position = UDim2.fromOffset(0, hy0)
	leftMask.Size = UDim2.fromOffset(hx0, hh)
	leftMask.Visible = (hx0 > 0 and hh > 0)

	rightMask.Position = UDim2.fromOffset(hx1, hy0)
	rightMask.Size = UDim2.fromOffset(math.max(0, rootW - hx1), hh)
	rightMask.Visible = ((rootW - hx1) > 0 and hh > 0)

	local hcx = hx0 + hw * 0.5
	local hcy = hy0 + hh * 0.5

	-- Pulsing golden SpotlightBorder + outer glow
	local pulse = 0.5 + 0.5 * math.sin(animClock * 6.5)
	spotlightBorder.Position = UDim2.fromOffset(hcx, hcy)
	spotlightBorder.Size = UDim2.fromOffset(hw + 4, hh + 4)
	borderStroke.Thickness = 3.6 + pulse * 1.6
	borderStroke.Color = COL_GOLD_WARM:Lerp(COL_GOLD_BRIGHT, pulse * 0.65)

	spotlightOuterGlow.Position = UDim2.fromOffset(hcx, hcy)
	spotlightOuterGlow.Size = UDim2.fromOffset(hw + 12, hh + 12)
	outerGlowStroke.Transparency = 0.74 - pulse * 0.22

	-- Expanding ripple ring (1.0x -> 1.38x every 0.9s)
	local ripplePhase = (animClock % 0.9) / 0.9
	local rippleScale = 1.0 + ripplePhase * 0.38
	spotlightRipple.Position = UDim2.fromOffset(hcx, hcy)
	spotlightRipple.Size = UDim2.fromOffset((hw + 4) * rippleScale, (hh + 4) * rippleScale)
	rippleStroke.Transparency = 0.08 + ripplePhase * 0.92

	-- Bouncing Vector Gloved Hand (14px tap stroke at 2.4 Hz, oriented cleanly inward from screen edges)
	local placeAbove = (hcy > rootH * 0.56)
	local rotDeg: number
	if hcx < rootW * 0.30 then
		rotDeg = if placeAbove then -158 else -22
	elseif hcx > rootW * 0.70 then
		rotDeg = if placeAbove then 158 else 22
	else
		rotDeg = if placeAbove then -164 else -16
	end

	local rotRad = math.rad(rotDeg)
	local tipDir = Vector2.new(math.sin(rotRad), -math.cos(rotRad))
	local bobWave = 0.5 - 0.5 * math.cos(animClock * math.pi * 2 * 2.4)
	local bobDist = 3.0 + bobWave * 14.0

	local rimReach = math.min(math.min(hw, hh) * 0.32, 26)
	local targetTipPoint = Vector2.new(hcx, hcy) + tipDir * (-rimReach)
	-- Wait: ensure fingertip taps onto the outer border edge of large panels without obscuring tiny buttons
	if hw > 110 or hh > 110 then
		targetTipPoint = Vector2.new(hcx, hcy) - tipDir * (math.min(hw, hh) * 0.38)
	else
		targetTipPoint = Vector2.new(hcx, hcy) - tipDir * (math.min(hw, hh) * 0.42)
	end

	local rawHandCenter = targetTipPoint - tipDir * (42.0 + bobDist)
	local handX = math.clamp(rawHandCenter.X, 50, math.max(50, rootW - 50))
	local handY = math.clamp(rawHandCenter.Y, 50, math.max(50, rootH - 50))
	bouncingPointerHand.Position = UDim2.fromOffset(handX, handY)
	bouncingPointerHand.Rotation = rotDeg

	-- Position upright Device-Aware Visual Input Icon Badge right beside the gloved hand
	local sideSign = if handX > rootW * 0.55 then -1 else 1
	local badgeX = math.clamp(handX + sideSign * 48, 30, math.max(30, rootW - 30))
	local badgeY = math.clamp(handY + (if placeAbove then -12 else 14), 30, math.max(30, rootH - 30))
	inputIconBadge.Position = UDim2.fromOffset(badgeX, badgeY)

	local pref = UserInputService.PreferredInput
	local showGamepad = (pref == Enum.PreferredInput.Gamepad)
	local showTouch = (pref == Enum.PreferredInput.Touch)
	local showMouse = (not showGamepad and not showTouch)

	mouseIconGroup.Visible = showMouse
	gamepadCrossGroup.Visible = (showGamepad and not spotlightIsFireAction)
	gamepadTriggerGroup.Visible = (showGamepad and spotlightIsFireAction)
	touchTapGroup.Visible = showTouch

	if showMouse then
		local tapGlow = 1.0 - bobWave
		mouseLeftFill.BackgroundColor3 = COL_GOLD_WARM:Lerp(COL_GOLD_BRIGHT, tapGlow)
		mouseLeftFill.BackgroundTransparency = 0.05 + bobWave * 0.35
	elseif showGamepad then
		if spotlightIsFireAction then
			triggerLever.Rotation = 16 + (1.0 - bobWave) * 14
		else
			local s = math.floor(28 + (1.0 - bobWave) * 4)
			local off = math.floor((46 - s) * 0.5)
			crossCircle.Size = UDim2.fromOffset(s, s)
			crossCircle.Position = UDim2.fromOffset(off, off)
		end
	elseif showTouch then
		local r1 = 18 + bobWave * 8
		local r2 = 28 + bobWave * 10
		touchInnerRing.Size = UDim2.fromOffset(r1, r1)
		touchOuterRing.Size = UDim2.fromOffset(r2, r2)
		touchInnerStroke.Transparency = 0.10 + bobWave * 0.45
		touchOuterStroke.Transparency = 0.25 + bobWave * 0.65
	end
end

RunService.RenderStepped:Connect(function(dt: number)
	softenClock += dt
	if softenClock >= 1.2 then
		softenClock = 0
		softenServerTutorialVisuals()
	end

	if player:GetAttribute("SuppressInteractiveCoach") == true then
		if gui.Enabled or serverPauseState then
			hideSpotlightOverlay()
			setServerPause(false)
		end
		return
	end

	if player:GetAttribute("StoryCutscenePlaying") == true or player:GetAttribute("TriggerStoryCutscene") == true then
		if gui.Enabled then
			gui.Enabled = false
		end
		if serverPauseState then
			setServerPause(false)
		end
		return
	end

	if not spotlightVisible then
		if gui.Enabled then
			gui.Enabled = false
		end
		return
	end

	animClock += dt
	local rootOrigin, rootSize = getOverlayOriginAndSize()
	local rootW = math.max(320, rootSize.X)
	local rootH = math.max(240, rootSize.Y)

	if currentTargetResolver then
		local targetObj = currentTargetResolver()
		if targetObj and isGuiObjectVisibleOnScreen(targetObj, 14, 14) then
			if not gui.Enabled then
				gui.Enabled = true
				rootOrigin, rootSize = getOverlayOriginAndSize()
				rootW = math.max(320, rootSize.X)
				rootH = math.max(240, rootSize.Y)
			end
			bindTargetActivation(targetObj)
			local absPos = targetObj.AbsolutePosition
			local absSize = targetObj.AbsoluteSize
			local pad = 5
			local localX = (absPos.X - rootOrigin.X) - pad
			local localY = (absPos.Y - rootOrigin.Y) - pad
			applyHoleLayout(localX, localY, absSize.X + pad * 2, absSize.Y + pad * 2, rootW, rootH)
		else
			clearTargetButtonBindings()
			if gui.Enabled then
				gui.Enabled = false
			end
		end
	elseif currentViewportHoleResolver then
		if not gui.Enabled then
			gui.Enabled = true
			rootOrigin, rootSize = getOverlayOriginAndSize()
			rootW = math.max(320, rootSize.X)
			rootH = math.max(240, rootSize.Y)
		end
		local hx, hy, hw, hh = currentViewportHoleResolver()
		applyHoleLayout(hx, hy, hw, hh, rootW, rootH)
	else
		if gui.Enabled then
			gui.Enabled = false
		end
	end
end)

--------------------------------------------------------------------------------
-- Input & Attribute Signals for Step 5 Fire / Step 6 Drive / Hole Clicks
--------------------------------------------------------------------------------
local fireActionDetected = false
local driveShortcutDetected = false
local holePointerReleased = false

local function isInputPointInsideSkipBtn(px: number, py: number): boolean
	if not gui.Enabled then
		return false
	end
	local bp = coachSkipIconBtn.AbsolutePosition
	local bs = coachSkipIconBtn.AbsoluteSize
	return px >= bp.X - 4 and px <= bp.X + bs.X + 4 and py >= bp.Y - 4 and py <= bp.Y + bs.Y + 4
end

local function isInputPointInsideHole(px: number, py: number): boolean
	local rootOrigin, _ = getOverlayOriginAndSize()
	local lx = px - rootOrigin.X
	local ly = py - rootOrigin.Y
	return lx >= lastHoleX0 and lx <= lastHoleX1 and ly >= lastHoleY0 and ly <= lastHoleY1
end

UserInputService.InputBegan:Connect(function(inp: InputObject, _processed: boolean)
	if not spotlightVisible then
		return
	end
	if inp.UserInputType == Enum.UserInputType.MouseButton1 then
		local pos = inp.Position
		if not isInputPointInsideSkipBtn(pos.X, pos.Y) and isInputPointInsideHole(pos.X, pos.Y) then
			fireActionDetected = true
		end
	elseif inp.KeyCode == Enum.KeyCode.ButtonR2 or inp.KeyCode == Enum.KeyCode.ButtonR1 then
		fireActionDetected = true
	elseif inp.UserInputType == Enum.UserInputType.Touch then
		local pos = inp.Position
		if not isInputPointInsideSkipBtn(pos.X, pos.Y) and isInputPointInsideHole(pos.X, pos.Y) then
			fireActionDetected = true
		end
	elseif
		inp.KeyCode == Enum.KeyCode.V
		or inp.KeyCode == Enum.KeyCode.E
		or inp.KeyCode == Enum.KeyCode.ButtonY
	then
		driveShortcutDetected = true
	end
end)

UserInputService.InputEnded:Connect(function(inp: InputObject, _processed: boolean)
	if not spotlightVisible or not gui.Enabled then
		return
	end
	if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
		local pos = inp.Position
		if isInputPointInsideSkipBtn(pos.X, pos.Y) then
			return
		end
		if isInputPointInsideHole(pos.X, pos.Y) then
			holePointerReleased = true
		end
	end
end)

for _, fireAttr in ipairs({ "TriggerFireWeapon", "TriggerWeaponShot", "LastWeaponFireClock" }) do
	player:GetAttributeChangedSignal(fireAttr):Connect(function()
		if spotlightVisible then
			fireActionDetected = true
		end
	end)
end
player:GetAttributeChangedSignal("TouchFire"):Connect(function()
	if spotlightVisible and player:GetAttribute("TouchFire") == true then
		fireActionDetected = true
	end
end)

--------------------------------------------------------------------------------
-- 3D Starter Alien / GoldenLandingChest Target Resolver (Step 5)
--------------------------------------------------------------------------------
local function resolveStep5StarterAlienWorldPos(): Vector3
	local ownContainer = Workspace:FindFirstChild("OnboardingTutorialTargets_" .. tostring(player.UserId))
	if ownContainer then
		local hive = ownContainer:FindFirstChild("Wave1AlienHiveLeader")
		if hive and hive:IsA("Model") then
			local hrp = hive.PrimaryPart or hive:FindFirstChild("UpperTorso") or hive:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				return hrp.Position + Vector3.new(0, 0.6, 0)
			end
		end
		local chest = ownContainer:FindFirstChild("GoldenLandingChest")
		if chest and chest:IsA("Model") then
			local pod = chest:FindFirstChild("AlienHatchingEggPod") or chest.PrimaryPart or chest:FindFirstChild("ChestBase")
			if pod and pod:IsA("BasePart") then
				return pod.Position + Vector3.new(0, 1.0, 0)
			end
		end
	end

	local char = player.Character
	local myRoot = char and char:FindFirstChild("HumanoidRootPart")
	local refPos = if myRoot and myRoot:IsA("BasePart") then myRoot.Position else Vector3.new(0, 3.5, 20)

	local bestPos: Vector3? = nil
	local bestDist = 260.0
	for _, alien in ipairs(CollectionService:GetTagged("AlienMonster")) do
		local aPos: Vector3? = nil
		if alien:IsA("Model") then
			local pp = alien.PrimaryPart or alien:FindFirstChild("HumanoidRootPart") or alien:FindFirstChildWhichIsA("BasePart")
			if pp then
				aPos = pp.Position + Vector3.new(0, 0.8, 0)
			end
		elseif alien:IsA("BasePart") then
			aPos = alien.Position
		end
		if aPos then
			local d = (aPos - refPos).Magnitude
			if d < bestDist then
				bestDist = d
				bestPos = aPos
			end
		end
	end

	return bestPos or Vector3.new(0, 4.0, -62.5)
end

--------------------------------------------------------------------------------
-- Snapshot Helpers for Upgrade & Loadout Detection
--------------------------------------------------------------------------------
local function snapshotUpgradeAttributes(): { [string]: number }
	local snap: { [string]: number } = {}
	for k, v in pairs(player:GetAttributes()) do
		if
			string.sub(k, 1, 8) == "Upgrade_"
			or string.find(k, "Level", 1, true) ~= nil
			or string.find(k, "Upgrade", 1, true) ~= nil
		then
			local n = tonumber(v)
			if n ~= nil then
				snap[k] = n
			end
		end
	end
	return snap
end

local function didAnyUpgradeAttributeIncrease(beforeSnap: { [string]: number }): boolean
	for k, v in pairs(player:GetAttributes()) do
		if
			string.sub(k, 1, 8) == "Upgrade_"
			or string.find(k, "Level", 1, true) ~= nil
			or string.find(k, "Upgrade", 1, true) ~= nil
		then
			local n = tonumber(v)
			if n ~= nil then
				local prev = beforeSnap[k]
				if prev ~= nil and n > prev then
					return true
				end
			end
		end
	end
	return false
end

--------------------------------------------------------------------------------
-- Step Target Resolvers (Steps 1..7)
--------------------------------------------------------------------------------
local function resolveStep1DailyClaimBtn(): GuiObject?
	local exact = findVisibleGuiByExactNames({ "DailyRewardClaimBtn", "ClaimDailyRewardBtn" }, playerGui)
	if exact then
		return exact
	end
	return findVisibleGuiByPredicate(function(g: GuiObject): boolean
		if not g:IsA("GuiButton") then
			return false
		end
		local ln = string.lower(g.Name)
		if string.find(ln, "daily", 1, true) and string.find(ln, "claim", 1, true) then
			return true
		end
		local anc = g.Parent
		while anc and anc ~= playerGui do
			local an = string.lower(anc.Name)
			if string.find(an, "daily", 1, true) and string.find(ln, "claim", 1, true) then
				return true
			end
			anc = anc.Parent
		end
		return false
	end, playerGui)
end

local function resolveStep2HangarUpgradeTarget(): GuiObject?
	local hud = playerGui:FindFirstChild("WorldOfDestructionHUD")
	local exact = findVisibleGuiByExactNames({
		"HangarUpgradeRow_Weapon",
		"HangarUpgradeRow_WeaponOverclock",
		"HangarUpgradeRow_Speed",
		"HangarUpgradeRow_Engine",
		"Hotspot_Weapon",
		"Hotspot_Vehicle",
	}, hud or playerGui)
	if exact then
		return exact
	end
	return findVisibleGuiByPredicate(function(g: GuiObject): boolean
		return string.sub(g.Name, 1, 17) == "HangarUpgradeRow_"
			or string.sub(g.Name, 1, 8) == "Hotspot_"
	end, hud or playerGui)
end

local function resolveStep3AHangarInventoryBtn(): GuiObject?
	local hud = playerGui:FindFirstChild("WorldOfDestructionHUD")
	return findVisibleGuiByExactNames({
		"HangarInventoryBtn",
		"InventoryBtn",
		"HangarArmoryBtn",
		"HudShopBtn",
	}, hud or playerGui)
end

local function resolveStep3BShopLoadoutItem(): GuiObject?
	local shopGui = findOpenShopScreenGui()
	local scope: Instance = shopGui or playerGui

	local dualShock = findVisibleGuiByExactNames({ "WeaponCard_DualShockPistols" }, scope)
	if dualShock then
		return dualShock
	end

	local nonStarterWeapon = findVisibleGuiByPredicate(function(g: GuiObject): boolean
		return string.sub(g.Name, 1, 11) == "WeaponCard_" and g.Name ~= "WeaponCard_StarterBlaster"
	end, scope)
	if nonStarterWeapon then
		return nonStarterWeapon
	end

	local anyWeaponOrCategory = findVisibleGuiByExactNames({
		"CategoryTile_Vehicles",
		"CategoryTile_Weapons",
		"WeaponCard_StarterBlaster",
	}, scope)
	if anyWeaponOrCategory then
		return anyWeaponOrCategory
	end

	return findVisibleGuiByPredicate(function(g: GuiObject): boolean
		return string.sub(g.Name, 1, 13) == "CategoryTile_"
			or string.sub(g.Name, 1, 12) == "VehicleCard_"
	end, scope)
end

local function resolveStep4HangarPlayBtn(): GuiObject?
	local hud = playerGui:FindFirstChild("WorldOfDestructionHUD")
	return findVisibleGuiByExactNames({
		"HangarPlayBtn",
		"PlayBtn",
		"DeployBtn",
		"HangarDeployBtn",
	}, hud or playerGui)
end

local function resolveStep5TouchFireBtn(): GuiObject?
	return findVisibleGuiByExactNames({
		"TouchFireBtn",
		"MobileFireBtn",
		"TouchShootBtn",
		"FireWeaponBtn",
	}, playerGui)
end

local function resolveStep6HudDriveBtn(): GuiObject?
	local hud = playerGui:FindFirstChild("WorldOfDestructionHUD")
	return findVisibleGuiByExactNames({
		"HudDriveBtn",
		"DriveBtn",
		"SpawnVehicleBtn",
		"VehicleDriveBtn",
	}, hud or playerGui)
end

local function resolveStep7AHudShopBtn(): GuiObject?
	local hud = playerGui:FindFirstChild("WorldOfDestructionHUD")
	return findVisibleGuiByExactNames({
		"HudShopBtn",
		"ShopBtn",
		"HangarInventoryBtn",
		"GarageBtn",
	}, hud or playerGui)
end

local function resolveStep7BAffordableBoxOrUpgradeBtn(): GuiObject?
	local cash = tonumber(player:GetAttribute("Cash")) or 0
	if cash < 320 then
		return nil
	end
	local shopGui = findOpenShopScreenGui()
	if not shopGui then
		return nil
	end
	local exactBox = findVisibleGuiByExactNames({
		"BuyBoxCashBtn_1",
		"SupplyBox1Btn",
		"OpenBox1Btn",
		"Open1BoxBtn",
		"BuySupplyBox1Btn",
		"CrateOpen1Btn",
	}, shopGui)
	if exactBox then
		return exactBox
	end
	return findVisibleGuiByPredicate(function(g: GuiObject): boolean
		if not g:IsA("GuiButton") then
			return false
		end
		local ln = string.lower(g.Name)
		if
			(string.find(ln, "box", 1, true) or string.find(ln, "crate", 1, true))
			and not string.find(ln, "close", 1, true)
			and not string.find(ln, "robux", 1, true)
		then
			return true
		end
		if g:IsA("TextButton") then
			local ut = string.upper(g.Text)
			if string.find(ut, "1 BOX", 1, true) ~= nil then
				return true
			end
		end
		return false
	end, shopGui)
end

--------------------------------------------------------------------------------
-- Deterministic 7-Step Action-Gated Sequencer
--------------------------------------------------------------------------------
local activeRunToken = 0
local coachCurrentlyRunning = false
local serverWave1ReadySent = false

local function setCoachStepAttr(stepNum: number)
	player:SetAttribute("InteractiveCoachStep", stepNum)
end

local function isRunAborted(token: number): boolean
	if token ~= activeRunToken then
		return true
	end
	if player:GetAttribute("SuppressInteractiveCoach") == true then
		return true
	end
	return false
end

local function waitFramesOrTimeout(token: number, maxSeconds: number, predicate: () -> boolean): boolean
	if predicate() then
		return true
	end
	local deadline = os.clock() + maxSeconds
	while os.clock() < deadline do
		if isRunAborted(token) then
			return false
		end
		RunService.Heartbeat:Wait()
		if isRunAborted(token) then
			return false
		end
		if predicate() then
			return true
		end
	end
	return predicate()
end

local function waitSecondsAbortable(token: number, duration: number): boolean
	local deadline = os.clock() + duration
	while os.clock() < deadline do
		if isRunAborted(token) then
			return false
		end
		RunService.Heartbeat:Wait()
	end
	return not isRunAborted(token)
end

local function finishCoachCompleted()
	activeRunToken += 1
	coachCurrentlyRunning = false
	hideSpotlightOverlay()
	setServerPause(false)
	setCoachStepAttr(0)
	player:SetAttribute("CoachV15Completed", true)
	if not TutorialRemote then
		TutorialRemote = getTutorialRemote()
	end
	if TutorialRemote then
		TutorialRemote:FireServer("CoachV15Complete")
	end
end

coachSkipIconBtn.Activated:Connect(function()
	playCoachChime(1.18, 0.28)
	finishCoachCompleted()
end)

local function ensureWave1ReadySent()
	if serverWave1ReadySent then
		return
	end
	serverWave1ReadySent = true
	if not TutorialRemote then
		TutorialRemote = getTutorialRemote()
	end
	if TutorialRemote then
		TutorialRemote:FireServer("Ready")
	end
end

local function runInteractiveCoach(token: number, isReplay: boolean)
	coachCurrentlyRunning = true

	-- Wait for DataLoaded, initial Upgrade/Cash attributes, Home Menu, Story Cutscene, and Wardrobe Creator to settle
	local bootDeadline = os.clock() + 12.0
	while os.clock() < bootDeadline do
		if isRunAborted(token) then
			coachCurrentlyRunning = false
			return
		end
		local dataReady = (
			player:GetAttribute("DataLoaded") == true
			and player:GetAttribute("Upgrade_WeaponOverclock") ~= nil
			and player:GetAttribute("Cash") ~= nil
		) or (os.clock() >= bootDeadline - 2.0)
		local blockingOverlay = (player:GetAttribute("HomeMenuActive") == true)
			or (player:GetAttribute("StoryCutscenePlaying") == true)
			or (player:GetAttribute("TriggerStoryCutscene") == true)
			or isWardrobeCreatorOpen()
		if dataReady and not blockingOverlay then
			break
		end
		task.wait(0.12)
	end

	if not waitSecondsAbortable(token, 0.45) then
		coachCurrentlyRunning = false
		return
	end

	if isRunAborted(token) then
		coachCurrentlyRunning = false
		return
	end

	if not isReplay and player:GetAttribute("CoachV15Completed") == true then
		coachCurrentlyRunning = false
		hideSpotlightOverlay()
		setServerPause(false)
		setCoachStepAttr(0)
		return
	end

	-- Allow brief lobby attribute settle on initial join or replay
	if player:GetAttribute("InCommandLobby") == nil then
		waitFramesOrTimeout(token, 1.5, function(): boolean
			return player:GetAttribute("InCommandLobby") ~= nil
		end)
	elseif isReplay and player:GetAttribute("InCommandLobby") ~= true then
		waitFramesOrTimeout(token, 0.45, function(): boolean
			return player:GetAttribute("InCommandLobby") == true
		end)
	end

	if isRunAborted(token) then
		coachCurrentlyRunning = false
		return
	end

	------------------------------------------------------------------------
	-- HANGAR PHASE (STEPS 1..4) - Runs whenever player is in Command Hangar
	------------------------------------------------------------------------
	if player:GetAttribute("InCommandLobby") == true then
		-- STEP 1: Claim Starter $2,500 Daily Reward!
		if player:GetAttribute("DailyRewardClaimedSession") ~= true then
			setCoachStepAttr(1)
			player:SetAttribute("RequestOpenDailyRewards", true)

			local btnAppeared = waitFramesOrTimeout(token, 3.2, function(): boolean
				return player:GetAttribute("DailyRewardClaimedSession") == true
					or player:GetAttribute("InCommandLobby") ~= true
					or resolveStep1DailyClaimBtn() ~= nil
			end)

			if isRunAborted(token) then
				coachCurrentlyRunning = false
				return
			end

			if
				btnAppeared
				and player:GetAttribute("DailyRewardClaimedSession") ~= true
				and player:GetAttribute("InCommandLobby") == true
				and resolveStep1DailyClaimBtn() ~= nil
			then
				setServerPause(true)
				holePointerReleased = false
				showSpotlightForGuiResolver(resolveStep1DailyClaimBtn, false)

				waitFramesOrTimeout(token, 28.0, function(): boolean
					if player:GetAttribute("InCommandLobby") ~= true then
						return true
					end
					if spotlightActivatedFlag then
						return true
					end
					if player:GetAttribute("DailyRewardClaimedSession") == true then
						return true
					end
					if resolveStep1DailyClaimBtn() == nil then
						return true
					end
					return false
				end)

				if isRunAborted(token) then
					coachCurrentlyRunning = false
					return
				end
				hideSpotlightOverlay()
				playCoachChime(1.24, 0.30)
				waitFramesOrTimeout(token, 0.85, function(): boolean
					return player:GetAttribute("DailyRewardsModalOpen") ~= true
						or resolveStep1DailyClaimBtn() == nil
				end)
				waitSecondsAbortable(token, 0.20)
			end
		end

		if isRunAborted(token) then
			coachCurrentlyRunning = false
			return
		end

		-- STEP 2: 1-Click Upgrade on the Hangar Upgrade Stack!
		if player:GetAttribute("InCommandLobby") == true then
			setCoachStepAttr(2)
			local upgReady = waitFramesOrTimeout(token, 3.2, function(): boolean
				return player:GetAttribute("InCommandLobby") ~= true
					or (
						player:GetAttribute("DailyRewardsModalOpen") ~= true
						and resolveStep2HangarUpgradeTarget() ~= nil
					)
			end)

			if isRunAborted(token) then
				coachCurrentlyRunning = false
				return
			end

			if upgReady and player:GetAttribute("InCommandLobby") == true and resolveStep2HangarUpgradeTarget() ~= nil then
				local beforeUpgrades = snapshotUpgradeAttributes()
				setServerPause(true)
				holePointerReleased = false
				showSpotlightForGuiResolver(resolveStep2HangarUpgradeTarget, false)

				waitFramesOrTimeout(token, 28.0, function(): boolean
					if player:GetAttribute("InCommandLobby") ~= true then
						return true
					end
					if spotlightActivatedFlag then
						return true
					end
					if didAnyUpgradeAttributeIncrease(beforeUpgrades) then
						return true
					end
					return false
				end)

				if isRunAborted(token) then
					coachCurrentlyRunning = false
					return
				end
				hideSpotlightOverlay()
				playCoachChime(1.28, 0.30)
				waitSecondsAbortable(token, 0.25)
			end
		end

		if isRunAborted(token) then
			coachCurrentlyRunning = false
			return
		end

		-- STEP 3: Open Inventory -> Select Weapon/Loadout Card -> Click [X] CloseBtn!
		if player:GetAttribute("InCommandLobby") == true then
			setCoachStepAttr(3)

			-- Sub-step 3A: Spotlight HangarInventoryBtn (unless Shop is already open)
			if not isShopCurrentlyOpen() then
				local invReady = waitFramesOrTimeout(token, 3.0, function(): boolean
					return player:GetAttribute("InCommandLobby") ~= true
						or isShopCurrentlyOpen()
						or resolveStep3AHangarInventoryBtn() ~= nil
				end)

				if isRunAborted(token) then
					coachCurrentlyRunning = false
					return
				end

				if
					invReady
					and player:GetAttribute("InCommandLobby") == true
					and not isShopCurrentlyOpen()
					and resolveStep3AHangarInventoryBtn() ~= nil
				then
					setServerPause(true)
					holePointerReleased = false
					showSpotlightForGuiResolver(resolveStep3AHangarInventoryBtn, false)

					waitFramesOrTimeout(token, 28.0, function(): boolean
						if player:GetAttribute("InCommandLobby") ~= true then
							return true
						end
						if spotlightActivatedFlag or isShopCurrentlyOpen() then
							return true
						end
						return false
					end)

					if isRunAborted(token) then
						coachCurrentlyRunning = false
						return
					end
					hideSpotlightOverlay()
					playCoachChime(1.25, 0.28)
				end
			end

			-- Wait briefly for SpeedShopUI window & cards to finish opening
			waitFramesOrTimeout(token, 2.2, function(): boolean
				return player:GetAttribute("InCommandLobby") ~= true
					or resolveStep3BShopLoadoutItem() ~= nil
					or findShopCloseButton() ~= nil
			end)

			if isRunAborted(token) then
				coachCurrentlyRunning = false
				return
			end

			-- Sub-step 3B: Spotlight WeaponCard_DualShockPistols (or non-starter WeaponCard_* / CategoryTile_Vehicles)
			if player:GetAttribute("InCommandLobby") == true and isShopCurrentlyOpen() then
				local cardReady = waitFramesOrTimeout(token, 1.5, function(): boolean
					return player:GetAttribute("InCommandLobby") ~= true
						or not isShopCurrentlyOpen()
						or resolveStep3BShopLoadoutItem() ~= nil
				end)

				if isRunAborted(token) then
					coachCurrentlyRunning = false
					return
				end

				if
					cardReady
					and player:GetAttribute("InCommandLobby") == true
					and isShopCurrentlyOpen()
					and resolveStep3BShopLoadoutItem() ~= nil
				then
					local prevWeapon = tostring(player:GetAttribute("EquippedWeapon") or "")
					local prevSelWeapon = tostring(player:GetAttribute("SelectedWeapon") or "")
					local prevCash = tonumber(player:GetAttribute("Cash")) or 0
					holePointerReleased = false
					showSpotlightForGuiResolver(resolveStep3BShopLoadoutItem, false)

					waitFramesOrTimeout(token, 25.0, function(): boolean
						if player:GetAttribute("InCommandLobby") ~= true then
							return true
						end
						if not isShopCurrentlyOpen() then
							return true
						end
						if spotlightActivatedFlag or holePointerReleased then
							return true
						end
						if tostring(player:GetAttribute("EquippedWeapon") or "") ~= prevWeapon then
							return true
						end
						if tostring(player:GetAttribute("SelectedWeapon") or "") ~= prevSelWeapon then
							return true
						end
						if (tonumber(player:GetAttribute("Cash")) or prevCash) ~= prevCash then
							return true
						end
						return false
					end)

					if isRunAborted(token) then
						coachCurrentlyRunning = false
						return
					end
					hideSpotlightOverlay()
					playCoachChime(1.32, 0.28)
					waitSecondsAbortable(token, 0.26)
				end
			end

			-- Sub-step 3C: Spotlight SpeedShopUI top-right red [X] CloseBtn
			if player:GetAttribute("InCommandLobby") == true and isShopCurrentlyOpen() then
				local closeBtnReady = waitFramesOrTimeout(token, 1.8, function(): boolean
					return player:GetAttribute("InCommandLobby") ~= true
						or not isShopCurrentlyOpen()
						or findShopCloseButton() ~= nil
				end)

				if isRunAborted(token) then
					coachCurrentlyRunning = false
					return
				end

				if
					closeBtnReady
					and player:GetAttribute("InCommandLobby") == true
					and isShopCurrentlyOpen()
					and findShopCloseButton() ~= nil
				then
					holePointerReleased = false
					showSpotlightForGuiResolver(findShopCloseButton, false)

					waitFramesOrTimeout(token, 25.0, function(): boolean
						if player:GetAttribute("InCommandLobby") ~= true then
							return true
						end
						if spotlightActivatedFlag or not isShopCurrentlyOpen() or findShopCloseButton() == nil then
							return true
						end
						return false
					end)

					if isRunAborted(token) then
						coachCurrentlyRunning = false
						return
					end
					hideSpotlightOverlay()
					playCoachChime(1.26, 0.28)
					waitSecondsAbortable(token, 0.22)
				end
			end
		end

		if isRunAborted(token) then
			coachCurrentlyRunning = false
			return
		end

		-- STEP 4: Spotlight Big Golden PLAY Button (HangarPlayBtn) to Deploy!
		if player:GetAttribute("InCommandLobby") == true then
			setCoachStepAttr(4)
			setServerPause(false)

			local playReady = waitFramesOrTimeout(token, 3.0, function(): boolean
				local hud = playerGui:FindFirstChild("WorldOfDestructionHUD")
				local hudOn = (hud == nil) or (not hud:IsA("ScreenGui")) or hud.Enabled
				return player:GetAttribute("InCommandLobby") ~= true
					or player:GetAttribute("StoryCutscenePlaying") == true
					or (hudOn and resolveStep4HangarPlayBtn() ~= nil)
			end)

			if isRunAborted(token) then
				coachCurrentlyRunning = false
				return
			end

			if
				playReady
				and player:GetAttribute("InCommandLobby") == true
				and player:GetAttribute("StoryCutscenePlaying") ~= true
				and resolveStep4HangarPlayBtn() ~= nil
			then
				holePointerReleased = false
				showSpotlightForGuiResolver(resolveStep4HangarPlayBtn, false)

				waitFramesOrTimeout(token, 45.0, function(): boolean
					if player:GetAttribute("InCommandLobby") ~= true then
						return true
					end
					if
						player:GetAttribute("StoryCutscenePlaying") == true
						or player:GetAttribute("TriggerStoryCutscene") == true
					then
						return true
					end
					if spotlightActivatedFlag then
						return true
					end
					return false
				end)

				if isRunAborted(token) then
					coachCurrentlyRunning = false
					return
				end
				hideSpotlightOverlay()
				setServerPause(false)
				playCoachChime(1.34, 0.32)
			end
		end
	end

	-- Keep mask hidden & game unpaused while transitioning out of Hangar or playing Family Story Cutscene!
	hideSpotlightOverlay()
	setServerPause(false)

	waitFramesOrTimeout(token, 60.0, function(): boolean
		return player:GetAttribute("InCommandLobby") ~= true
	end)
	if isRunAborted(token) then
		coachCurrentlyRunning = false
		return
	end

	-- Wait uninterrupted while StoryCutscenePlaying or HomeMenuActive is active
	while not isRunAborted(token) do
		local storyActive = (player:GetAttribute("StoryCutscenePlaying") == true)
			or (player:GetAttribute("TriggerStoryCutscene") == true)
			or (player:GetAttribute("HomeMenuActive") == true)
		if not storyActive and player:GetAttribute("InCommandLobby") ~= true then
			break
		end
		hideSpotlightOverlay()
		setServerPause(false)
		task.wait(0.12)
	end
	if isRunAborted(token) then
		coachCurrentlyRunning = false
		return
	end

	ensureWave1ReadySent()

	------------------------------------------------------------------------
	-- STEP 5: Leo's City - 1.1s After Deploy -> Pause on First Alien -> Press FIRE!
	------------------------------------------------------------------------
	if not waitSecondsAbortable(token, 1.1) then
		coachCurrentlyRunning = false
		return
	end
	-- Re-verify story movie did not kick in during the 1.1s settle
	while
		not isRunAborted(token)
		and (
			player:GetAttribute("StoryCutscenePlaying") == true
			or player:GetAttribute("TriggerStoryCutscene") == true
		)
	do
		hideSpotlightOverlay()
		setServerPause(false)
		task.wait(0.12)
	end
	if isRunAborted(token) then
		coachCurrentlyRunning = false
		return
	end

	setCoachStepAttr(5)
	setServerPause(true)
	fireActionDetected = false
	holePointerReleased = false

	if resolveStep5TouchFireBtn() ~= nil then
		showSpotlightForGuiResolver(resolveStep5TouchFireBtn, true)
	else
		showSpotlightForViewportHole(function(): (number, number, number, number)
			local _, rootSize = getOverlayOriginAndSize()
			local rw = math.max(320, rootSize.X)
			local rh = math.max(240, rootSize.Y)
			local holeSize = 152
			local centerCX = rw * 0.5
			local centerCY = rh * 0.48
			local cam = Workspace.CurrentCamera
			if cam then
				local targetWorld = resolveStep5StarterAlienWorldPos()
				local vp, onScreen = cam:WorldToViewportPoint(targetWorld)
				if vp.Z > 1.0 and onScreen and math.abs(vp.X - centerCX) <= 210 and math.abs(vp.Y - centerCY) <= 145 then
					local cx = math.clamp(vp.X, 110, rw - 110)
					local cy = math.clamp(vp.Y, 95, rh - 115)
					return cx - holeSize * 0.5, cy - holeSize * 0.5, holeSize, holeSize
				end
			end
			return centerCX - holeSize * 0.5, centerCY - holeSize * 0.5, holeSize, holeSize
		end, true)
	end

	waitFramesOrTimeout(token, 22.0, function(): boolean
		return fireActionDetected or spotlightActivatedFlag
	end)

	if isRunAborted(token) then
		coachCurrentlyRunning = false
		return
	end

	-- Instant unpause + sparkle chime on first shot!
	hideSpotlightOverlay()
	setServerPause(false)
	playCoachChime(1.36, 0.34)

	------------------------------------------------------------------------
	-- STEP 6: Leo's City - 2.5s Later -> Pause & Spotlight DRIVE Button!
	------------------------------------------------------------------------
	if not waitSecondsAbortable(token, 2.5) then
		coachCurrentlyRunning = false
		return
	end
	if isRunAborted(token) then
		coachCurrentlyRunning = false
		return
	end

	if not isPlayerSeatedInVehicle() and player:GetAttribute("InCommandLobby") ~= true then
		setCoachStepAttr(6)
		local driveBtnReady = waitFramesOrTimeout(token, 2.8, function(): boolean
			return isPlayerSeatedInVehicle() or resolveStep6HudDriveBtn() ~= nil
		end)

		if isRunAborted(token) then
			coachCurrentlyRunning = false
			return
		end

		if driveBtnReady and not isPlayerSeatedInVehicle() and resolveStep6HudDriveBtn() ~= nil then
			setServerPause(true)
			driveShortcutDetected = false
			holePointerReleased = false
			showSpotlightForGuiResolver(resolveStep6HudDriveBtn, false)

			waitFramesOrTimeout(token, 24.0, function(): boolean
				return spotlightActivatedFlag
					or isPlayerSeatedInVehicle()
					or driveShortcutDetected
			end)

			if isRunAborted(token) then
				coachCurrentlyRunning = false
				return
			end

			hideSpotlightOverlay()
			setServerPause(false)
			playCoachChime(1.30, 0.32)
		end
	end

	------------------------------------------------------------------------
	-- STEP 7: Leo's City - 5.0s After Driving (or Cash >= 450) -> Final Shop Pause!
	------------------------------------------------------------------------
	local step7WaitStart = os.clock()
	waitFramesOrTimeout(token, 5.0, function(): boolean
		local elapsed = os.clock() - step7WaitStart
		if elapsed >= 2.2 and (tonumber(player:GetAttribute("Cash")) or 0) >= 450 then
			return true
		end
		return false
	end)

	if isRunAborted(token) then
		coachCurrentlyRunning = false
		return
	end

	while
		not isRunAborted(token)
		and (
			player:GetAttribute("StoryCutscenePlaying") == true
			or player:GetAttribute("TriggerStoryCutscene") == true
		)
	do
		task.wait(0.15)
	end
	if isRunAborted(token) then
		coachCurrentlyRunning = false
		return
	end

	setCoachStepAttr(7)

	-- Sub-step 7A: Pause & Spotlight HudShopBtn
	if not isShopCurrentlyOpen() then
		local shopBtnReady = waitFramesOrTimeout(token, 3.0, function(): boolean
			return isShopCurrentlyOpen() or resolveStep7AHudShopBtn() ~= nil
		end)

		if isRunAborted(token) then
			coachCurrentlyRunning = false
			return
		end

		if shopBtnReady and not isShopCurrentlyOpen() and resolveStep7AHudShopBtn() ~= nil then
			setServerPause(true)
			holePointerReleased = false
			showSpotlightForGuiResolver(resolveStep7AHudShopBtn, false)

			waitFramesOrTimeout(token, 25.0, function(): boolean
				return spotlightActivatedFlag or isShopCurrentlyOpen()
			end)

			if isRunAborted(token) then
				coachCurrentlyRunning = false
				return
			end
			hideSpotlightOverlay()
			playCoachChime(1.28, 0.30)
		end
	end

	-- Wait briefly for Shop modal to render
	waitFramesOrTimeout(token, 1.8, function(): boolean
		return findShopCloseButton() ~= nil or resolveStep7BAffordableBoxOrUpgradeBtn() ~= nil
	end)

	if isRunAborted(token) then
		coachCurrentlyRunning = false
		return
	end

	-- Sub-step 7B: Optional affordable 1 BOX button if visible right away, then CloseBtn [X]
	if isShopCurrentlyOpen() then
		setServerPause(true)

		if resolveStep7BAffordableBoxOrUpgradeBtn() ~= nil then
			local prevCash = tonumber(player:GetAttribute("Cash")) or 0
			holePointerReleased = false
			showSpotlightForGuiResolver(resolveStep7BAffordableBoxOrUpgradeBtn, false)

			waitFramesOrTimeout(token, 16.0, function(): boolean
				if not isShopCurrentlyOpen() then
					return true
				end
				if spotlightActivatedFlag or holePointerReleased then
					return true
				end
				if (tonumber(player:GetAttribute("Cash")) or prevCash) < prevCash then
					return true
				end
				return false
			end)

			if isRunAborted(token) then
				coachCurrentlyRunning = false
				return
			end
			hideSpotlightOverlay()
			playCoachChime(1.36, 0.32)
			waitSecondsAbortable(token, 0.35)
		end

		if isShopCurrentlyOpen() and findShopCloseButton() ~= nil then
			holePointerReleased = false
			showSpotlightForGuiResolver(findShopCloseButton, false)

			waitFramesOrTimeout(token, 25.0, function(): boolean
				return spotlightActivatedFlag or not isShopCurrentlyOpen() or findShopCloseButton() == nil
			end)

			if isRunAborted(token) then
				coachCurrentlyRunning = false
				return
			end
		end
	end

	-- Complete Cloud v15 Coach & Unpause!
	playCoachChime(1.44, 0.36)
	finishCoachCompleted()
end

--------------------------------------------------------------------------------
-- Boot & Replay Triggers
--------------------------------------------------------------------------------
local lastReplayLaunchAt = -10.0

local function launchCoachFromStep1(isReplay: boolean)
	if player:GetAttribute("SuppressInteractiveCoach") == true then
		hideSpotlightOverlay()
		setServerPause(false)
		setCoachStepAttr(0)
		return
	end
	if isReplay then
		local now = os.clock()
		if (now - lastReplayLaunchAt) < 0.30 then
			return
		end
		lastReplayLaunchAt = now
	end

	activeRunToken += 1
	local myToken = activeRunToken
	hideSpotlightOverlay()
	setServerPause(false)

	if isReplay then
		if not TutorialRemote then
			TutorialRemote = getTutorialRemote()
		end
		if TutorialRemote then
			TutorialRemote:FireServer("ResetCoachV15")
		end
	end

	task.spawn(runInteractiveCoach, myToken, isReplay)
end

player:GetAttributeChangedSignal("InteractiveCoachReplayRequested"):Connect(function()
	local val = player:GetAttribute("InteractiveCoachReplayRequested")
	if val == nil then
		return
	end
	launchCoachFromStep1(true)
end)

player:GetAttributeChangedSignal("SuppressInteractiveCoach"):Connect(function()
	if player:GetAttribute("SuppressInteractiveCoach") == true then
		activeRunToken += 1
		coachCurrentlyRunning = false
		hideSpotlightOverlay()
		setServerPause(false)
		setCoachStepAttr(0)
	elseif player:GetAttribute("CoachV15Completed") ~= true and not coachCurrentlyRunning then
		launchCoachFromStep1(false)
	end
end)

player:GetAttributeChangedSignal("CoachV15Completed"):Connect(function()
	if player:GetAttribute("CoachV15Completed") == false and not coachCurrentlyRunning then
		launchCoachFromStep1(true)
	end
end)

-- Initial Join Entry: Run once automatically for every player with CoachV15Completed ~= true
task.spawn(function()
	local deadline = os.clock() + 8.0
	while player:GetAttribute("DataLoaded") ~= true and os.clock() < deadline do
		task.wait(0.15)
	end
	if player:GetAttribute("CoachV15Completed") ~= true and player:GetAttribute("SuppressInteractiveCoach") ~= true then
		launchCoachFromStep1(false)
	else
		setCoachStepAttr(0)
	end
end)

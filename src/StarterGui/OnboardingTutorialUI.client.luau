--!strict
--[[
	OnboardingTutorialUI.client.luau
	World of Destruction: Alien City Defense (Cloud Version 16)

	Airy, Bright, Zero-Word Pause-and-Spotlight Interactive Action-Guided Coach:
	  1. 100% wordless (0 text elements, 0 words or sentences): guides players of all
	     ages purely via an airy soft-slate focus cutout (BackgroundTransparency = 0.76,
	     or 0.80 non-blocking during Step 5 combat), crisp white inner hairline rim inside
	     a pulsing warm-golden frame + dual expanding ripple rings, smooth cartoon gloved
	     hand with subtle tap-press bounce + fingertip tap-spark ring, and device-aware
	     visual input badge (PC Mouse Left-Click, Console Cross / R2 + GamepadService
	     cursor snap + ButtonA direct press guarantee, Touch concentric tap rings).
	  2. Bulletproof multi-device input across Tablet/iPad ("FireWeaponButton" + zero
	     Step 5 mask lockout), PC, and PS5 DualSense, with short 8.5s max pause cap on
	     in-city combat steps (Steps 5, 6, 7) so gameplay never feels frozen.
	  3. Runs automatically once per profile (CoachV15Completed ~= true) and replays from
	     Step 1 whenever InteractiveCoachReplayRequested changes.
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
player:SetAttribute("CoachGamepadFocusActive", false)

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
		remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
	end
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

-- Airy deep-slate focus tint (24% gentle tint at 0.76 transparency; NEVER dark or black!)
local COL_MASK_SLATE = Color3.fromRGB(12, 18, 30)
local COL_HAIRLINE_WHITE = Color3.fromRGB(255, 255, 255)
local COL_GOLD_WARM = Color3.fromRGB(250, 204, 21)
local COL_GOLD_BRIGHT = Color3.fromRGB(255, 243, 156)
local COL_GOLD_SPARK = Color3.fromRGB(253, 224, 71)
local COL_GLOVE_WHITE = Color3.fromRGB(255, 255, 255)
local COL_GLOVE_SHADE = Color3.fromRGB(226, 232, 240)
local COL_GLOVE_STITCH = Color3.fromRGB(186, 200, 218)
local COL_OUTLINE_DARK = Color3.fromRGB(15, 23, 42)
local COL_BADGE_BG = Color3.fromRGB(15, 23, 42)
local COL_CONSOLE_BLUE = Color3.fromRGB(30, 58, 138)
local COL_CONSOLE_RING = Color3.fromRGB(96, 165, 250)
local COL_TOUCH_CYAN = Color3.fromRGB(56, 224, 255)
local COL_TACTICAL_AMBER = Color3.fromRGB(235, 162, 42)

local SPOTLIGHT_HOLE_PAD = 12
local CITY_STEP_MAX_PAUSE_SEC = 8.5

--------------------------------------------------------------------------------
-- Device Mode Helpers
--------------------------------------------------------------------------------
local function isGamepadActive(): boolean
	if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
		return true
	end
	if tostring(player:GetAttribute("ActiveInputPlatform") or "") == "Console" then
		return true
	end
	local lastType = UserInputService:GetLastInputType()
	if string.find(lastType.Name, "Gamepad") ~= nil then
		return true
	end
	return false
end

local function isTouchActive(): boolean
	if isGamepadActive() then
		return false
	end
	if UserInputService.PreferredInput == Enum.PreferredInput.Touch then
		return true
	end
	if tostring(player:GetAttribute("ActiveInputPlatform") or "") == "Touch" then
		return true
	end
	return false
end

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
-- Build 100% Wordless Airy Pause-and-Spotlight ScreenGui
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

-- Airy slate focus mask panel (Frame + toggleable child input blocker so Step 5 Active=false
-- hides the GuiButton blocker completely and lets 100% of thumbstick, shoot & look touches through!)
local maskBlockers: { [Frame]: TextButton } = {}

local function makeMaskPanel(name: string): Frame
	local panel = Instance.new("Frame")
	panel.Name = name
	panel.Active = true
	panel.Selectable = false
	panel.BackgroundColor3 = COL_MASK_SLATE
	panel.BackgroundTransparency = 0.76
	panel.BorderSizePixel = 0
	panel.ZIndex = 5
	panel.Parent = overlayRoot

	local blocker = Instance.new("TextButton")
	blocker.Name = name .. "InputBlocker"
	blocker.Size = UDim2.fromScale(1, 1)
	blocker.Position = UDim2.fromScale(0, 0)
	blocker.Text = ""
	blocker.AutoButtonColor = false
	blocker.Active = true
	blocker.Selectable = false
	blocker.BackgroundTransparency = 1
	blocker.BorderSizePixel = 0
	blocker.ZIndex = 5
	blocker.Parent = panel

	maskBlockers[panel] = blocker
	return panel
end

local function setMaskPanelInteractive(panel: Frame, interactive: boolean, bgTrans: number)
	panel.Active = interactive
	panel.BackgroundTransparency = bgTrans
	local blocker = maskBlockers[panel]
	if blocker then
		blocker.Active = interactive
		blocker.Visible = interactive
	end
end

-- 4 airy focus panels tiling strictly outside the generous 12px-padded spotlight cutout hole
local topMask = makeMaskPanel("TopMask")
local bottomMask = makeMaskPanel("BottomMask")
local leftMask = makeMaskPanel("LeftMask")
local rightMask = makeMaskPanel("RightMask")

-- Decorative Spotlight Dual Ripple Rings + Bright Golden Halo + Warm-Gold Border + Crisp White Inner Hairline
-- (Every single Frame has Active = false so clicks/taps pass 100% straight through!)
local spotlightRipple = makeDecorFrame(
	overlayRoot,
	"SpotlightRipple",
	UDim2.fromOffset(0, 0),
	UDim2.fromOffset(100, 100),
	COL_GOLD_SPARK,
	1,
	11
)
spotlightRipple.AnchorPoint = Vector2.new(0.5, 0.5)
makeCorner(spotlightRipple, 18)
local rippleStroke = makeStroke(spotlightRipple, COL_GOLD_SPARK, 3.2, 0.12)

local spotlightRippleEcho = makeDecorFrame(
	overlayRoot,
	"SpotlightRippleEcho",
	UDim2.fromOffset(0, 0),
	UDim2.fromOffset(100, 100),
	COL_GOLD_BRIGHT,
	1,
	11
)
spotlightRippleEcho.AnchorPoint = Vector2.new(0.5, 0.5)
makeCorner(spotlightRippleEcho, 18)
local rippleEchoStroke = makeStroke(spotlightRippleEcho, COL_GOLD_BRIGHT, 2.2, 0.35)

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
makeCorner(spotlightOuterGlow, 20)
local outerGlowStroke = makeStroke(spotlightOuterGlow, COL_GOLD_BRIGHT, 7.5, 0.38)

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
local borderStroke = makeStroke(spotlightBorder, COL_GOLD_WARM, 4.2, 0.0)

-- Crisp bright-white inner hairline rim inside SpotlightBorder for 10x contrast on bright scenes
local spotlightInnerRim = makeDecorFrame(
	spotlightBorder,
	"SpotlightInnerWhiteRim",
	UDim2.fromOffset(2, 2),
	UDim2.new(1, -4, 1, -4),
	COL_HAIRLINE_WHITE,
	1,
	15
)
makeCorner(spotlightInnerRim, 14)
local innerRimStroke = makeStroke(spotlightInnerRim, COL_HAIRLINE_WHITE, 1.7, 0.08)

-- Pulsing golden tap-spark ring right under the pointing index fingertip ("PRESS HERE!")
local tapSparkRing = makeDecorFrame(
	overlayRoot,
	"FingertipTapSparkRing",
	UDim2.fromOffset(0, 0),
	UDim2.fromOffset(26, 26),
	COL_GOLD_BRIGHT,
	1,
	18
)
tapSparkRing.AnchorPoint = Vector2.new(0.5, 0.5)
makeCorner(tapSparkRing, 24)
local tapSparkStroke = makeStroke(tapSparkRing, COL_GOLD_BRIGHT, 2.4, 0.15)

local tapSparkCore = makeDecorFrame(
	overlayRoot,
	"FingertipTapSparkCore",
	UDim2.fromOffset(0, 0),
	UDim2.fromOffset(10, 10),
	COL_HAIRLINE_WHITE,
	0.22,
	19
)
tapSparkCore.AnchorPoint = Vector2.new(0.5, 0.5)
makeCorner(tapSparkCore, 10)

--------------------------------------------------------------------------------
-- Animated Bouncing Cartoon Gloved Hand (96x96 canvas; fingertip at (48, 6) = -42Y from center)
-- All child Frames created via makeDecorFrame -> Active = false, Selectable = false!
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

local pointerHandScale = Instance.new("UIScale")
pointerHandScale.Name = "TapPressScale"
pointerHandScale.Scale = 1.0
pointerHandScale.Parent = bouncingPointerHand

do
	local handShadow = makeDecorFrame(
		bouncingPointerHand,
		"HandDropShadow",
		UDim2.fromOffset(36, 20),
		UDim2.fromOffset(46, 60),
		COL_MASK_SLATE,
		0.72,
		20
	)
	makeCorner(handShadow, 20)

	local pinky = makeDecorFrame(
		bouncingPointerHand,
		"PinkyFinger",
		UDim2.fromOffset(71, 33),
		UDim2.fromOffset(11, 17),
		COL_GLOVE_SHADE,
		0,
		21
	)
	makeCorner(pinky, 6)
	makeStroke(pinky, COL_OUTLINE_DARK, 2.2)

	local ringFinger = makeDecorFrame(
		bouncingPointerHand,
		"RingFinger",
		UDim2.fromOffset(62, 28),
		UDim2.fromOffset(12, 19),
		COL_GLOVE_WHITE,
		0,
		21
	)
	makeCorner(ringFinger, 6)
	makeStroke(ringFinger, COL_OUTLINE_DARK, 2.2)

	local middleFinger = makeDecorFrame(
		bouncingPointerHand,
		"MiddleFinger",
		UDim2.fromOffset(52, 25),
		UDim2.fromOffset(13, 20),
		COL_GLOVE_WHITE,
		0,
		21
	)
	makeCorner(middleFinger, 7)
	makeStroke(middleFinger, COL_OUTLINE_DARK, 2.2)

	local thumb = makeDecorFrame(
		bouncingPointerHand,
		"Thumb",
		UDim2.fromOffset(27, 34),
		UDim2.fromOffset(15, 27),
		COL_GLOVE_WHITE,
		0,
		21
	)
	thumb.Rotation = -30
	makeCorner(thumb, 8)
	makeStroke(thumb, COL_OUTLINE_DARK, 2.2)

	local indexFinger = makeDecorFrame(
		bouncingPointerHand,
		"IndexFinger",
		UDim2.fromOffset(40, 5),
		UDim2.fromOffset(16, 39),
		COL_GLOVE_WHITE,
		0,
		22
	)
	makeCorner(indexFinger, 8)
	makeStroke(indexFinger, COL_OUTLINE_DARK, 2.2)

	local tipCap = makeDecorFrame(
		bouncingPointerHand,
		"IndexTipHighlight",
		UDim2.fromOffset(44, 8),
		UDim2.fromOffset(8, 8),
		COL_GOLD_BRIGHT,
		0.24,
		23
	)
	makeCorner(tipCap, 4)

	local palm = makeDecorFrame(
		bouncingPointerHand,
		"GlovedPalm",
		UDim2.fromOffset(38, 35),
		UDim2.fromOffset(44, 36),
		COL_GLOVE_WHITE,
		0,
		23
	)
	makeCorner(palm, 16)
	makeStroke(palm, COL_OUTLINE_DARK, 2.2)

	-- Seamless cartoon glove bridge masking internal outline seam between palm and index finger
	local palmBridge = makeDecorFrame(
		bouncingPointerHand,
		"PalmIndexBridge",
		UDim2.fromOffset(41, 31),
		UDim2.fromOffset(14, 10),
		COL_GLOVE_WHITE,
		0,
		24
	)
	makeCorner(palmBridge, 4)

	local thumbBridge = makeDecorFrame(
		bouncingPointerHand,
		"PalmThumbBridge",
		UDim2.fromOffset(35, 42),
		UDim2.fromOffset(10, 12),
		COL_GLOVE_WHITE,
		0,
		24
	)
	makeCorner(thumbBridge, 4)

	local stitchL = makeDecorFrame(
		palm,
		"GloveStitchL",
		UDim2.fromOffset(16, 11),
		UDim2.fromOffset(2, 14),
		COL_GLOVE_STITCH,
		0.12,
		25
	)
	makeCorner(stitchL, 1)

	local stitchR = makeDecorFrame(
		palm,
		"GloveStitchR",
		UDim2.fromOffset(24, 11),
		UDim2.fromOffset(2, 14),
		COL_GLOVE_STITCH,
		0.12,
		25
	)
	makeCorner(stitchR, 1)

	local cuff = makeDecorFrame(
		bouncingPointerHand,
		"CommanderGoldCuff",
		UDim2.fromOffset(40, 68),
		UDim2.fromOffset(40, 14),
		COL_GOLD_WARM,
		0,
		25
	)
	makeCorner(cuff, 7)
	makeStroke(cuff, COL_OUTLINE_DARK, 2.2)

	local cuffShine = makeDecorFrame(
		cuff,
		"CuffTopShine",
		UDim2.fromOffset(4, 2),
		UDim2.fromOffset(32, 3),
		COL_GOLD_BRIGHT,
		0.30,
		26
	)
	makeCorner(cuffShine, 2)

	local cuffGem = makeDecorFrame(
		cuff,
		"CuffStudGem",
		UDim2.fromOffset(16, 4),
		UDim2.fromOffset(8, 6),
		COL_TOUCH_CYAN,
		0,
		26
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
	if player:GetAttribute("IsDriving") == true or player:GetAttribute("InVehicle") == true then
		return true
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and (hum.SeatPart ~= nil or hum.Sit == true) then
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
	-- Prefer explicit inner action pill buttons on composite item cards (e.g. WeaponActionBtn inside WeaponCard_*)
	for _, prefChildName in ipairs({ "WeaponActionBtn", "ActionBtn", "EquipBtn", "BuyBtn", "ButtonFace" }) do
		local actionDesc = rootObj:FindFirstChild(prefChildName, true)
		if actionDesc and actionDesc:IsA("GuiButton") and isGuiObjectVisibleOnScreen(actionDesc, 10, 10) then
			return actionDesc
		end
	end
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
local fireActionDetected = false
local driveShortcutDetected = false
local holePointerReleased = false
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

local function syncGamepadTargetFocus(targetObj: GuiObject)
	if not isGamepadActive() then
		return
	end
	local focusObj = findPrimaryClickableButton(targetObj)
	player:SetAttribute("CoachGamepadFocusActive", true)
	if focusObj:IsA("GuiObject") and not focusObj.Selectable then
		pcall(function()
			focusObj.Selectable = true
		end)
	end
	if lastGamepadFocusObj ~= focusObj then
		lastGamepadFocusObj = focusObj
		pcall(function()
			GamepadService:EnableGamepadCursor(focusObj)
		end)
		pcall(function()
			GuiService.SelectedObject = focusObj
		end)
	elseif GuiService.SelectedObject == nil then
		pcall(function()
			GuiService.SelectedObject = focusObj
		end)
	end
end

local function bindTargetActivation(targetObj: GuiObject)
	if boundTargetObj == targetObj then
		syncGamepadTargetFocus(targetObj)
		return
	end
	clearTargetButtonBindings()
	boundTargetObj = targetObj

	local function onActivated()
		spotlightActivatedFlag = true
		if spotlightIsFireAction then
			fireActionDetected = true
		end
	end

	local function onInputBegan(inp: InputObject)
		if inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType == Enum.UserInputType.MouseButton1 then
			spotlightActivatedFlag = true
			if spotlightIsFireAction then
				fireActionDetected = true
			end
		end
	end

	if targetObj:IsA("GuiButton") then
		table.insert(boundButtonConns, targetObj.Activated:Connect(onActivated))
	end
	table.insert(boundButtonConns, targetObj.InputBegan:Connect(onInputBegan))

	for _, desc in ipairs(targetObj:GetDescendants()) do
		if desc:IsA("GuiButton") then
			table.insert(boundButtonConns, desc.Activated:Connect(onActivated))
			table.insert(boundButtonConns, desc.InputBegan:Connect(onInputBegan))
		end
	end

	syncGamepadTargetFocus(targetObj)
end

local function hideSpotlightOverlay()
	spotlightVisible = false
	spotlightIsFireAction = false
	currentTargetResolver = nil
	currentViewportHoleResolver = nil
	clearTargetButtonBindings()
	player:SetAttribute("CoachGamepadFocusActive", false)
	if lastGamepadFocusObj ~= nil then
		lastGamepadFocusObj = nil
		pcall(function()
			GamepadService:DisableGamepadCursor()
		end)
		if GuiService.SelectedObject ~= nil then
			pcall(function()
				GuiService.SelectedObject = nil
			end)
		end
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
	local exact = findVisibleGuiByExactNames({
		"FireWeaponButton",
		"TouchFireBtn",
		"MobileFireBtn",
		"TouchShootBtn",
		"FireWeaponBtn",
	}, playerGui)
	if exact then
		return exact
	end
	return findVisibleGuiByPredicate(function(g: GuiObject): boolean
		return g:GetAttribute("IsTouchFireButton") == true
	end, playerGui)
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
-- 3D Starter Alien / GoldenLandingChest Target Resolver & Entry Camera Framing (Step 5)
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

local function orientCameraAndCharacterToStarterAlien()
	if isPlayerSeatedInVehicle() or player:GetAttribute("InCommandLobby") == true then
		return
	end
	local targetWorld = resolveStep5StarterAlienWorldPos()
	local char = player.Character
	local hrp = if char then char:FindFirstChild("HumanoidRootPart") else nil
	local cam = Workspace.CurrentCamera

	if hrp and hrp:IsA("BasePart") then
		local toTargetFlat = Vector3.new(targetWorld.X - hrp.Position.X, 0, targetWorld.Z - hrp.Position.Z)
		if toTargetFlat.Magnitude > 0.5 then
			local unitFlat = toTargetFlat.Unit
			local targetYaw = math.atan2(-unitFlat.X, -unitFlat.Z)
			hrp.CFrame = CFrame.new(hrp.Position) * CFrame.Angles(0, targetYaw, 0)
			-- Sync CameraAndFXController's Scriptable on-foot shooterYaw cleanly on entry
			player:SetAttribute("WODExitVehicleLookYaw", targetYaw)
			player:SetAttribute("WODExitVehicleAt", os.clock())
		end
	end

	if cam then
		local camPos = cam.CFrame.Position
		if (targetWorld - camPos).Magnitude > 0.5 then
			cam.CFrame = CFrame.lookAt(camPos, targetWorld)
		end
	end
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

	-- CRITICAL: During Step 5 (spotlightIsFireAction == true), all 4 mask panels are purely visual
	-- (Active = false, BackgroundTransparency = 0.80, child GuiButton blockers hidden) so thumbsticks,
	-- aiming, and FireWeaponButton can NEVER be blocked!
	local maskInteractive = not spotlightIsFireAction
	local maskTrans = if spotlightIsFireAction then 0.80 else 0.76

	setMaskPanelInteractive(topMask, maskInteractive, maskTrans)
	setMaskPanelInteractive(bottomMask, maskInteractive, maskTrans)
	setMaskPanelInteractive(leftMask, maskInteractive, maskTrans)
	setMaskPanelInteractive(rightMask, maskInteractive, maskTrans)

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

	-- Pulsing warm-gold SpotlightBorder + crisp white inner hairline + bright golden outer halo
	local pulse = 0.5 + 0.5 * math.sin(animClock * 6.8)
	spotlightBorder.Position = UDim2.fromOffset(hcx, hcy)
	spotlightBorder.Size = UDim2.fromOffset(hw + 4, hh + 4)
	borderStroke.Thickness = 3.8 + pulse * 1.6
	borderStroke.Color = COL_GOLD_WARM:Lerp(COL_GOLD_BRIGHT, pulse * 0.70)
	innerRimStroke.Transparency = 0.05 + (1.0 - pulse) * 0.18

	spotlightOuterGlow.Position = UDim2.fromOffset(hcx, hcy)
	spotlightOuterGlow.Size = UDim2.fromOffset(hw + 14, hh + 14)
	outerGlowStroke.Thickness = 7.0 + pulse * 2.5
	outerGlowStroke.Transparency = 0.44 - pulse * 0.20

	-- Smooth cubic-out expanding golden ripple rings (primary + staggered echo for continuous pop on bright screens)
	local ripplePeriod = 0.95
	local phaseA = (animClock % ripplePeriod) / ripplePeriod
	local easeA = 1.0 - math.pow(1.0 - phaseA, 2.4)
	local scaleA = 1.0 + easeA * 0.42
	spotlightRipple.Position = UDim2.fromOffset(hcx, hcy)
	spotlightRipple.Size = UDim2.fromOffset((hw + 4) * scaleA, (hh + 4) * scaleA)
	rippleStroke.Transparency = 0.06 + phaseA * 0.94

	local phaseB = ((animClock + ripplePeriod * 0.5) % ripplePeriod) / ripplePeriod
	local easeB = 1.0 - math.pow(1.0 - phaseB, 2.4)
	local scaleB = 1.0 + easeB * 0.42
	spotlightRippleEcho.Position = UDim2.fromOffset(hcx, hcy)
	spotlightRippleEcho.Size = UDim2.fromOffset((hw + 4) * scaleB, (hh + 4) * scaleB)
	rippleEchoStroke.Transparency = 0.20 + phaseB * 0.80

	-- Bouncing Cartoon Gloved Hand + Subtle Tap-Press Compression (1.0 -> 0.92) + Fingertip Tap-Spark Ring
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
	local bobWave = 0.5 - 0.5 * math.cos(animClock * math.pi * 2 * 2.35)
	local bobDist = 2.0 + bobWave * 15.0

	local targetTipPoint: Vector2
	if hw > 110 or hh > 110 then
		targetTipPoint = Vector2.new(hcx, hcy) - tipDir * (math.min(hw, hh) * 0.36)
	else
		targetTipPoint = Vector2.new(hcx, hcy) - tipDir * (math.min(hw, hh) * 0.40)
	end

	-- Subtle tap-press compression (1.0 -> 0.92) at the bottom of each tap stroke + golden tap-spark ring under fingertip!
	local tapContact = math.pow(math.clamp(1.0 - bobWave, 0.0, 1.0), 2.2)
	pointerHandScale.Scale = 1.0 - 0.08 * tapContact

	local sparkX = math.clamp(targetTipPoint.X, 18, math.max(18, rootW - 18))
	local sparkY = math.clamp(targetTipPoint.Y, 18, math.max(18, rootH - 18))
	local sparkRingPx = 14.0 + (1.0 - tapContact) * 24.0
	tapSparkRing.Position = UDim2.fromOffset(sparkX, sparkY)
	tapSparkRing.Size = UDim2.fromOffset(sparkRingPx, sparkRingPx)
	tapSparkStroke.Transparency = math.clamp(0.08 + (1.0 - tapContact) * 0.88, 0.05, 0.98)

	local sparkCorePx = 6.0 + tapContact * 7.0
	tapSparkCore.Position = UDim2.fromOffset(sparkX, sparkY)
	tapSparkCore.Size = UDim2.fromOffset(sparkCorePx, sparkCorePx)
	tapSparkCore.BackgroundTransparency = math.clamp(0.90 - tapContact * 0.78, 0.10, 0.96)

	local effectiveTipReach = 42.0 * pointerHandScale.Scale
	local rawHandCenter = targetTipPoint - tipDir * (effectiveTipReach + bobDist)
	local handX = math.clamp(rawHandCenter.X, 50, math.max(50, rootW - 50))
	local handY = math.clamp(rawHandCenter.Y, 50, math.max(50, rootH - 50))
	bouncingPointerHand.Position = UDim2.fromOffset(handX, handY)
	bouncingPointerHand.Rotation = rotDeg

	-- Position upright Device-Aware Visual Input Icon Badge right beside the gloved hand
	local sideSign = if handX > rootW * 0.55 then -1 else 1
	local badgeX = math.clamp(handX + sideSign * 50, 30, math.max(30, rootW - 30))
	local badgeY = math.clamp(handY + (if placeAbove then -12 else 14), 30, math.max(30, rootH - 30))
	inputIconBadge.Position = UDim2.fromOffset(badgeX, badgeY)

	local showGamepad = isGamepadActive()
	local showTouch = (not showGamepad) and isTouchActive()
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

	-- Dynamically prefer spotlighting FireWeaponButton on Tablet/Phone during Step 5 even if Touch HUD enabled a frame later
	if spotlightIsFireAction then
		local liveTouchFireBtn = resolveStep5TouchFireBtn()
		if liveTouchFireBtn and isGuiObjectVisibleOnScreen(liveTouchFireBtn, 14, 14) then
			if not gui.Enabled then
				gui.Enabled = true
				rootOrigin, rootSize = getOverlayOriginAndSize()
				rootW = math.max(320, rootSize.X)
				rootH = math.max(240, rootSize.Y)
			end
			bindTargetActivation(liveTouchFireBtn)
			local absPos = liveTouchFireBtn.AbsolutePosition
			local absSize = liveTouchFireBtn.AbsoluteSize
			local pad = SPOTLIGHT_HOLE_PAD
			local localX = (absPos.X - rootOrigin.X) - pad
			local localY = (absPos.Y - rootOrigin.Y) - pad
			applyHoleLayout(localX, localY, absSize.X + pad * 2, absSize.Y + pad * 2, rootW, rootH)
			return
		end
	end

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
			local pad = SPOTLIGHT_HOLE_PAD
			local localX = (absPos.X - rootOrigin.X) - pad
			local localY = (absPos.Y - rootOrigin.Y) - pad
			applyHoleLayout(localX, localY, absSize.X + pad * 2, absSize.Y + pad * 2, rootW, rootH)
		elseif currentViewportHoleResolver then
			clearTargetButtonBindings()
			if not gui.Enabled then
				gui.Enabled = true
				rootOrigin, rootSize = getOverlayOriginAndSize()
				rootW = math.max(320, rootSize.X)
				rootH = math.max(240, rootSize.Y)
			end
			local hx, hy, hw, hh = currentViewportHoleResolver()
			applyHoleLayout(hx, hy, hw, hh, rootW, rootH)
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
-- PS5 / Gamepad ButtonA (Cross) Direct 1st-Press Action Guarantee
--------------------------------------------------------------------------------
local function invokeRemoteFunctionSafe(remoteName: string, ...: any): any
	if not remotesFolder then
		remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
	end
	if not remotesFolder then
		return nil
	end
	local fn = remotesFolder:FindFirstChild(remoteName)
	if fn and fn:IsA("RemoteFunction") then
		local args = { ... }
		local ok, res = pcall(function()
			return fn:InvokeServer(table.unpack(args))
		end)
		if ok then
			return res
		end
	end
	return nil
end

local function fireRemoteEventSafe(remoteName: string, ...: any)
	if not remotesFolder then
		remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
	end
	if not remotesFolder then
		return
	end
	local ev = remotesFolder:FindFirstChild(remoteName)
	if ev and ev:IsA("RemoteEvent") then
		ev:FireServer(...)
	end
end

local function openGarageTabDirect(tabName: string)
	player:SetAttribute("LobbyBoothScope", "")
	player:SetAttribute("OpenGarageTab", tabName)
	player:SetAttribute("ShopRequestedTab", tabName)
	player:SetAttribute("RequestedShopTab", tabName)
	player:SetAttribute("ActiveModal", "Garage")
	task.defer(function()
		if player:GetAttribute("WODModalOpen_Garage") ~= true then
			player:SetAttribute("ToggleShopUI", not (player:GetAttribute("ToggleShopUI") == true))
		end
	end)
end

local function closeGarageModalDirect()
	player:SetAttribute("ActiveModal", "")
	task.defer(function()
		if player:GetAttribute("WODModalOpen_Garage") == true then
			player:SetAttribute("ToggleShopUI", not (player:GetAttribute("ToggleShopUI") == true))
		end
	end)
end

local function executeGamepadButtonADirectAction(stepNum: number, targetObj: GuiObject?)
	if stepNum == 1 then
		if player:GetAttribute("DailyRewardClaimedSession") ~= true then
			player:SetAttribute("DailyRewardClaimedSession", true)
			player:SetAttribute("DailyRewardsModalOpen", false)
			player:SetAttribute("RequestOpenDailyRewards", false)
			local hud = playerGui:FindFirstChild("WorldOfDestructionHUD")
			if hud then
				local dm = hud:FindFirstChild("DailyRewardsModal", true)
				if dm and dm:IsA("GuiObject") then
					dm.Visible = false
				end
				local ds = hud:FindFirstChild("DailyRewardsScrim", true)
				if ds and ds:IsA("GuiObject") then
					ds.Visible = false
				end
			end
			task.spawn(function()
				invokeRemoteFunctionSafe("ClaimPlaytimeGift", "ClaimDailyReward")
			end)
		end
	elseif stepNum == 2 then
		local trackId = "WeaponOverclock"
		if targetObj then
			local nm = targetObj.Name
			if string.find(nm, "Speed", 1, true) or string.find(nm, "Engine", 1, true) then
				trackId = "Engine"
			elseif string.find(nm, "Armor", 1, true) then
				trackId = "Armor"
			elseif string.find(nm, "Turret", 1, true) then
				trackId = "RoofTurretCore"
			end
		end
		task.spawn(function()
			invokeRemoteFunctionSafe("PurchaseUpgrade", trackId)
		end)
	elseif stepNum == 3 then
		if not isShopCurrentlyOpen() then
			openGarageTabDirect("Weapons")
		elseif targetObj and (targetObj.Name == "CloseBtn" or string.find(string.lower(targetObj.Name), "close", 1, true) ~= nil) then
			closeGarageModalDirect()
		elseif targetObj and string.sub(targetObj.Name, 1, 11) == "WeaponCard_" then
			local wid = string.sub(targetObj.Name, 12)
			if wid ~= "" then
				task.spawn(function()
					local res = invokeRemoteFunctionSafe("PurchaseOrEquipWeapon", "Buy", wid)
					if res ~= true and not (type(res) == "table" and (res.Success == true or res.Ok == true)) then
						invokeRemoteFunctionSafe("PurchaseOrEquipWeapon", "Equip", wid)
					end
				end)
			end
		end
	elseif stepNum == 4 then
		if player:GetAttribute("InCommandLobby") == true then
			local boothId = math.max(0, math.floor(tonumber(player:GetAttribute("InSquadBoothId") or 0) or 0))
			local boothState = tostring(player:GetAttribute("SquadBoothState") or "")
			if boothId >= 1 and boothState == "Countdown" and player:GetAttribute("SquadBoothIsLeader") == true then
				fireRemoteEventSafe("SquadDeployNow", "StartNow", boothId)
			else
				fireRemoteEventSafe("SquadDeployNow", "InstantSoloDeploy")
			end
		end
	elseif stepNum == 6 then
		if not isPlayerSeatedInVehicle() then
			driveShortcutDetected = true
			player:SetAttribute("TriggerToggleVehicleFoot", os.clock())
		end
	elseif stepNum == 7 then
		if not isShopCurrentlyOpen() then
			openGarageTabDirect("Boxes")
		elseif targetObj and (targetObj.Name == "CloseBtn" or string.find(string.lower(targetObj.Name), "close", 1, true) ~= nil) then
			closeGarageModalDirect()
		end
	end
end

--------------------------------------------------------------------------------
-- Input & Attribute Signals for Step 5 Fire / Step 6 Drive / PS5 ButtonA / Hole Clicks
--------------------------------------------------------------------------------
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
		if not isInputPointInsideSkipBtn(pos.X, pos.Y) then
			-- During Step 5 (spotlightIsFireAction == true), ANY MouseButton1 click anywhere on screen fires!
			if spotlightIsFireAction or isInputPointInsideHole(pos.X, pos.Y) then
				fireActionDetected = true
			end
		end
	elseif inp.KeyCode == Enum.KeyCode.ButtonR2 or inp.KeyCode == Enum.KeyCode.ButtonR1 then
		fireActionDetected = true
	elseif inp.KeyCode == Enum.KeyCode.ButtonA then
		if spotlightIsFireAction then
			fireActionDetected = true
		elseif currentTargetResolver ~= nil and not spotlightActivatedFlag then
			local resolverSnap = currentTargetResolver
			local targetSnap = resolverSnap()
			local stepSnap = tonumber(player:GetAttribute("InteractiveCoachStep")) or 0
			task.defer(function()
				if spotlightVisible and currentTargetResolver == resolverSnap and not spotlightActivatedFlag then
					executeGamepadButtonADirectAction(stepSnap, targetSnap)
					spotlightActivatedFlag = true
				end
			end)
		end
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

UserInputService.InputChanged:Connect(function(inp: InputObject, _processed: boolean)
	if not spotlightVisible or not spotlightIsFireAction then
		return
	end
	-- Analog PS5 DualSense / Xbox R2 hair-trigger pull detection
	if (inp.KeyCode == Enum.KeyCode.ButtonR2 or inp.KeyCode == Enum.KeyCode.ButtonR1) and inp.Position.Z > 0.22 then
		fireActionDetected = true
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

player:GetAttributeChangedSignal("TouchFireWeapon"):Connect(function()
	if spotlightVisible and player:GetAttribute("TouchFireWeapon") == true then
		fireActionDetected = true
	end
end)

player:GetAttributeChangedSignal("TouchFire"):Connect(function()
	if spotlightVisible and player:GetAttribute("TouchFire") == true then
		fireActionDetected = true
	end
end)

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

local function cleanupAbortedRun(token: number)
	if token == activeRunToken then
		coachCurrentlyRunning = false
		hideSpotlightOverlay()
		setServerPause(false)
	end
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

-- Ensures a still-held click/tap finishes its MouseButton1Up (.Activated) while gui.Enabled == false
-- before the next spotlight mask appears!
local function waitPointerReleaseWhileHidden(token: number)
	local releaseDeadline = os.clock() + 0.30
	while os.clock() < releaseDeadline do
		if isRunAborted(token) then
			return
		end
		if not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
			return
		end
		RunService.Heartbeat:Wait()
	end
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
			cleanupAbortedRun(token)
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

	-- Wait until viewport has laid out (>= 120x120) so AbsoluteSize checks on Step 1 never expire while minimized/initializing
	waitFramesOrTimeout(token, 12.0, function(): boolean
		local cam = Workspace.CurrentCamera
		return cam ~= nil and cam.ViewportSize.X >= 120 and cam.ViewportSize.Y >= 120
	end)

	if not waitSecondsAbortable(token, 0.45) then
		cleanupAbortedRun(token)
		return
	end

	if isRunAborted(token) then
		cleanupAbortedRun(token)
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
		cleanupAbortedRun(token)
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

			local btnAppeared = waitFramesOrTimeout(token, 6.0, function(): boolean
				return player:GetAttribute("DailyRewardClaimedSession") == true
					or player:GetAttribute("InCommandLobby") ~= true
					or resolveStep1DailyClaimBtn() ~= nil
			end)

			if isRunAborted(token) then
				cleanupAbortedRun(token)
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
					cleanupAbortedRun(token)
					return
				end
				hideSpotlightOverlay()
				waitPointerReleaseWhileHidden(token)
				playCoachChime(1.24, 0.30)
				waitFramesOrTimeout(token, 0.85, function(): boolean
					return player:GetAttribute("DailyRewardsModalOpen") ~= true
						or resolveStep1DailyClaimBtn() == nil
				end)
				waitSecondsAbortable(token, 0.20)
			end
			-- Ensure DailyRewardsModal never lingers open over Steps 2..4 if Step 1 timed out or closed externally
			if player:GetAttribute("DailyRewardsModalOpen") == true then
				player:SetAttribute("DailyRewardsModalOpen", false)
				player:SetAttribute("RequestOpenDailyRewards", false)
			end
		end

		if isRunAborted(token) then
			cleanupAbortedRun(token)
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
				cleanupAbortedRun(token)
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
					cleanupAbortedRun(token)
					return
				end
				hideSpotlightOverlay()
				waitPointerReleaseWhileHidden(token)
				playCoachChime(1.28, 0.30)
				waitSecondsAbortable(token, 0.22)
			end
		end

		if isRunAborted(token) then
			cleanupAbortedRun(token)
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
					cleanupAbortedRun(token)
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
						cleanupAbortedRun(token)
						return
					end
					hideSpotlightOverlay()
					waitPointerReleaseWhileHidden(token)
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
				cleanupAbortedRun(token)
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
					cleanupAbortedRun(token)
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
						cleanupAbortedRun(token)
						return
					end
					hideSpotlightOverlay()
					waitPointerReleaseWhileHidden(token)
					playCoachChime(1.32, 0.28)
					waitSecondsAbortable(token, 0.24)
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
					cleanupAbortedRun(token)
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
						cleanupAbortedRun(token)
						return
					end
					hideSpotlightOverlay()
					waitPointerReleaseWhileHidden(token)
					playCoachChime(1.26, 0.28)
					waitSecondsAbortable(token, 0.20)
				end
			end
		end

		if isRunAborted(token) then
			cleanupAbortedRun(token)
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
				cleanupAbortedRun(token)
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
					cleanupAbortedRun(token)
					return
				end
				hideSpotlightOverlay()
				waitPointerReleaseWhileHidden(token)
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
		cleanupAbortedRun(token)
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
		cleanupAbortedRun(token)
		return
	end

	ensureWave1ReadySent()

	------------------------------------------------------------------------
	-- STEP 5: Leo's City - 1.1s After Deploy -> Frame Starter Alien & Press FIRE!
	--         (Non-blocking masks Active=false @ 0.80 transparency; 8.5s max pause!)
	------------------------------------------------------------------------
	if not waitSecondsAbortable(token, 1.1) then
		cleanupAbortedRun(token)
		return
	end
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
		cleanupAbortedRun(token)
		return
	end

	setCoachStepAttr(5)
	setServerPause(true)
	fireActionDetected = false
	holePointerReleased = false

	-- Frame the glowing frozen Starter Alien Scout on Grand Avenue dead-center once on Step 5 entry!
	orientCameraAndCharacterToStarterAlien()

	local function computeStep5ViewportHole(): (number, number, number, number)
		local _, rootSize = getOverlayOriginAndSize()
		local rw = math.max(320, rootSize.X)
		local rh = math.max(240, rootSize.Y)
		local holeSize = 156
		local centerCX = rw * 0.5
		local centerCY = rh * 0.48
		local cam = Workspace.CurrentCamera
		if cam then
			local targetWorld = resolveStep5StarterAlienWorldPos()
			local vp, onScreen = cam:WorldToViewportPoint(targetWorld)
			if vp.Z > 1.0 and onScreen and math.abs(vp.X - centerCX) <= 230 and math.abs(vp.Y - centerCY) <= 160 then
				local cx = math.clamp(vp.X, 110, rw - 110)
				local cy = math.clamp(vp.Y, 95, rh - 115)
				return cx - holeSize * 0.5, cy - holeSize * 0.5, holeSize, holeSize
			end
		end
		return centerCX - holeSize * 0.5, centerCY - holeSize * 0.5, holeSize, holeSize
	end

	if resolveStep5TouchFireBtn() ~= nil then
		showSpotlightForGuiResolver(resolveStep5TouchFireBtn, true)
		currentViewportHoleResolver = computeStep5ViewportHole
	else
		showSpotlightForViewportHole(computeStep5ViewportHole, true)
	end

	waitFramesOrTimeout(token, CITY_STEP_MAX_PAUSE_SEC, function(): boolean
		if player:GetAttribute("TouchFireWeapon") == true or player:GetAttribute("TouchFire") == true then
			return true
		end
		return fireActionDetected or spotlightActivatedFlag
	end)

	if isRunAborted(token) then
		cleanupAbortedRun(token)
		return
	end

	-- Instant unpause + sparkle chime on first shot (or clean unpause on 8.5s timeout)!
	hideSpotlightOverlay()
	setServerPause(false)
	playCoachChime(1.36, 0.34)

	------------------------------------------------------------------------
	-- STEP 6: Leo's City - 2.5s Later -> Pause & Spotlight DRIVE Button (8.5s max)!
	------------------------------------------------------------------------
	if not waitSecondsAbortable(token, 2.5) then
		cleanupAbortedRun(token)
		return
	end
	if isRunAborted(token) then
		cleanupAbortedRun(token)
		return
	end

	if not isPlayerSeatedInVehicle() and player:GetAttribute("InCommandLobby") ~= true then
		setCoachStepAttr(6)
		local driveBtnReady = waitFramesOrTimeout(token, 2.8, function(): boolean
			return isPlayerSeatedInVehicle() or resolveStep6HudDriveBtn() ~= nil
		end)

		if isRunAborted(token) then
			cleanupAbortedRun(token)
			return
		end

		if driveBtnReady and not isPlayerSeatedInVehicle() and resolveStep6HudDriveBtn() ~= nil then
			setServerPause(true)
			driveShortcutDetected = false
			holePointerReleased = false
			showSpotlightForGuiResolver(resolveStep6HudDriveBtn, false)

			waitFramesOrTimeout(token, CITY_STEP_MAX_PAUSE_SEC, function(): boolean
				return spotlightActivatedFlag
					or isPlayerSeatedInVehicle()
					or driveShortcutDetected
			end)

			if isRunAborted(token) then
				cleanupAbortedRun(token)
				return
			end

			hideSpotlightOverlay()
			waitPointerReleaseWhileHidden(token)
			setServerPause(false)
			playCoachChime(1.30, 0.32)
		end
	end

	------------------------------------------------------------------------
	-- STEP 7: Leo's City - 5.0s After Driving (or Cash >= 450) -> Final Shop Pause (8.5s max)!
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
		cleanupAbortedRun(token)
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
		cleanupAbortedRun(token)
		return
	end

	setCoachStepAttr(7)

	-- Sub-step 7A: Pause & Spotlight HudShopBtn (8.5s max pause!)
	local step7ShopOpened = isShopCurrentlyOpen()
	if not step7ShopOpened then
		local shopBtnReady = waitFramesOrTimeout(token, 3.0, function(): boolean
			return isShopCurrentlyOpen() or resolveStep7AHudShopBtn() ~= nil
		end)

		if isRunAborted(token) then
			cleanupAbortedRun(token)
			return
		end

		if shopBtnReady and not isShopCurrentlyOpen() and resolveStep7AHudShopBtn() ~= nil then
			setServerPause(true)
			holePointerReleased = false
			showSpotlightForGuiResolver(resolveStep7AHudShopBtn, false)

			local clickedShop = waitFramesOrTimeout(token, CITY_STEP_MAX_PAUSE_SEC, function(): boolean
				return spotlightActivatedFlag or isShopCurrentlyOpen()
			end)

			if isRunAborted(token) then
				cleanupAbortedRun(token)
				return
			end
			hideSpotlightOverlay()
			waitPointerReleaseWhileHidden(token)

			if clickedShop then
				playCoachChime(1.28, 0.30)
				waitFramesOrTimeout(token, 1.4, function(): boolean
					return isShopCurrentlyOpen()
						or findShopCloseButton() ~= nil
						or resolveStep7BAffordableBoxOrUpgradeBtn() ~= nil
				end)
				step7ShopOpened = isShopCurrentlyOpen()
			else
				-- Clean unpause immediately if 8.5s timeout elapsed without opening Shop!
				setServerPause(false)
			end
		end
	end

	if isRunAborted(token) then
		cleanupAbortedRun(token)
		return
	end

	-- Sub-step 7B: Optional affordable 1 BOX button if visible right away, then CloseBtn [X] (8.5s max each)
	if step7ShopOpened and isShopCurrentlyOpen() then
		setServerPause(true)

		waitFramesOrTimeout(token, 0.9, function(): boolean
			return findShopCloseButton() ~= nil or resolveStep7BAffordableBoxOrUpgradeBtn() ~= nil
		end)

		if isRunAborted(token) then
			cleanupAbortedRun(token)
			return
		end

		if resolveStep7BAffordableBoxOrUpgradeBtn() ~= nil then
			local prevCash = tonumber(player:GetAttribute("Cash")) or 0
			holePointerReleased = false
			showSpotlightForGuiResolver(resolveStep7BAffordableBoxOrUpgradeBtn, false)

			waitFramesOrTimeout(token, CITY_STEP_MAX_PAUSE_SEC, function(): boolean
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
				cleanupAbortedRun(token)
				return
			end
			hideSpotlightOverlay()
			waitPointerReleaseWhileHidden(token)
			playCoachChime(1.36, 0.32)
			waitSecondsAbortable(token, 0.30)
		end

		if isShopCurrentlyOpen() and findShopCloseButton() ~= nil then
			holePointerReleased = false
			showSpotlightForGuiResolver(findShopCloseButton, false)

			waitFramesOrTimeout(token, CITY_STEP_MAX_PAUSE_SEC, function(): boolean
				return spotlightActivatedFlag or not isShopCurrentlyOpen() or findShopCloseButton() == nil
			end)

			if isRunAborted(token) then
				cleanupAbortedRun(token)
				return
			end
			hideSpotlightOverlay()
			waitPointerReleaseWhileHidden(token)
		end
	end

	-- Complete Coach & Unpause!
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

	task.spawn(function()
		local ok, err = pcall(runInteractiveCoach, myToken, isReplay)
		if not ok then
			warn("[OnboardingTutorialUI] Coach error: " .. tostring(err))
			cleanupAbortedRun(myToken)
		end
	end)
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

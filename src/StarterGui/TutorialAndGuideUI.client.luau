--!strict
--[[
	TutorialAndGuideUI.client.luau
	World of Destruction: Alien City Defense (Cloud Version 15)

	Toy-Sharp Slate-Blue Wave Pass, Milestones, Trophies, Story Arcs & Visual Field Guide:
	  - ScreenGui Name = "CommanderAwardsGui" in PlayerGui.
	  - Opens / toggles via:
	      * [J] Key -> Wave Pass & Rewards Hub (Milestones / Trophies / Story Arcs)
	      * [H] Key -> Opens directly to Visual Field Guide tab (or closes if already on Guide)
	      * LocalPlayer attribute "OpenAwardsHubRequested" (from GameHUD REWARDS button)
	      * LocalPlayer attribute "ToggleHelpUI" / ActiveModal ("Awards" or "Guide")
	  - Clean Toy-Sharp Design System:
	      * Soft translucent bokeh backdrop (Transparency = 0.44 for Lighting.WODHangarModalBlur)
	      * Rounded Slate-Blue (#35465E) modal container, 18px radius, 3px dark navy (#161E2C) border
	      * Overlapping top-right Playful Red Square [X] close button (50x50px, #F25F5F, 12px radius)
	      * Warm Golden-Yellow (#F6C438) active tabs & Interactive Tutorial CTA
	      * Vibrant Lime-Green (#76E034) CLAIM buttons & bold FredokaOne / GothamBlack titles
	      * 100% .Activated input bindings & pure 7-bit ASCII
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local GetMilestonesAndAwardsRemote = Remotes.GetFunction("GetMilestonesAndAwards")
local ClaimMilestonePrizeRemote = Remotes.GetFunction("ClaimMilestonePrize")
local MilestoneUnlockedRemote = Remotes.GetEvent("MilestoneUnlocked")
local SelectSideStoryArcRemote = Remotes.GetEvent("SelectSideStoryArc")
local SideStoryStateUpdatedRemote = Remotes.GetEvent("SideStoryStateUpdated")
local LevelUpRemote = Remotes.GetEvent("LevelUp")
local ProfileSyncRemote = Remotes.GetEvent("ProfileSync")

for _, oldName in ipairs({ "TutorialAndGuideGui", "CommanderAwardsGui" }) do
	local oldGui = playerGui:FindFirstChild(oldName)
	if oldGui then
		oldGui:Destroy()
	end
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "CommanderAwardsGui"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 54
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = playerGui

local uiScale = Instance.new("UIScale")
uiScale.Name = "AwardsAutoScale"
uiScale.Scale = 1.0
uiScale.Parent = screenGui

--------------------------------------------------------------------------------
-- Clean Toy-Sharp Slate-Blue, Golden-Yellow & Lime-Green Palette
--------------------------------------------------------------------------------
local COL_BACKDROP = Color3.fromRGB(12, 18, 28)
local COL_MODAL_SLATE = Color3.fromRGB(53, 70, 94) -- #35465E Primary modal container
local COL_HEADER_WELL = Color3.fromRGB(38, 51, 71) -- #263347 Recessed header / scroll well
local COL_CARD_SLATE = Color3.fromRGB(70, 92, 124) -- #465C7C Elevated toy-sharp card
local COL_CARD_HOVER = Color3.fromRGB(82, 107, 142) -- #526B8E Hover / active slate
local COL_STAGE_BLUE = Color3.fromRGB(86, 115, 154) -- #56739A Inner icon showcase stage
local COL_STAGE_DARK = Color3.fromRGB(43, 58, 80) -- #2B3A50 Recessed inner tile
local COL_TRACK_NAVY = Color3.fromRGB(28, 38, 54) -- #1C2636 Progress bar track
local COL_NAVY_BORDER = Color3.fromRGB(22, 30, 44) -- #161E2C Crisp 2-3px dark navy outline
local COL_SOFT_BORDER = Color3.fromRGB(98, 124, 160) -- Subtle slate inner divider

local COL_WHITE = Color3.fromRGB(255, 255, 255)
local COL_SUBTEXT = Color3.fromRGB(206, 220, 240)
local COL_MUTED = Color3.fromRGB(150, 168, 194)
local COL_DARK_INK = Color3.fromRGB(22, 30, 44)

local COL_GOLD = Color3.fromRGB(246, 196, 56) -- #F6C438 Active tab & golden highlights
local COL_GOLD_LIGHT = Color3.fromRGB(255, 222, 106)
local COL_GOLD_DARK = Color3.fromRGB(184, 134, 22)

local COL_LIME = Color3.fromRGB(118, 224, 52) -- #76E034 Vibrant CLAIM & Cash accent
local COL_LIME_HOVER = Color3.fromRGB(138, 238, 74)
local COL_CLAIMED_BG = Color3.fromRGB(42, 68, 56)

local COL_CLOSE_RED = Color3.fromRGB(242, 95, 95) -- #F25F5F Playful red square [X] button
local COL_CLOSE_HOVER = Color3.fromRGB(255, 118, 118)
local COL_SKY_CYAN = Color3.fromRGB(92, 200, 255)

local AWARD_TIER_COLORS: { [string]: Color3 } = {
	Bronze = Color3.fromRGB(226, 156, 98),
	Silver = Color3.fromRGB(220, 232, 246),
	Gold = COL_GOLD,
	Apex = COL_SKY_CYAN,
}

local function formatCommas(n: number): string
	local val = math.max(0, math.floor(tonumber(n) or 0))
	local s = tostring(val)
	while true do
		local nextS, c = string.gsub(s, "^(-?%d+)(%d%d%d)", "%1,%2")
		s = nextS
		if c == 0 then
			break
		end
	end
	return s
end

--------------------------------------------------------------------------------
-- Design System Primitives
--------------------------------------------------------------------------------
local function addCorner(parent: Instance, radius: number): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
	return c
end

local function addBorderStroke(parent: Instance, color: Color3, thickness: number, trans: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Transparency = if trans ~= nil then trans else 0
	s.Parent = parent
	return s
end

local function addTextStroke(parent: Instance, thickness: number?, color: Color3?, trans: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.Color = color or COL_NAVY_BORDER
	s.Thickness = thickness or 1.8
	s.Transparency = if trans ~= nil then trans else 0.05
	s.Parent = parent
	return s
end

local function buildThickVectorCross(parent: GuiObject, barLen: number, barThick: number)
	-- Unified shadow layer underneath so white bars merge cleanly with zero center seam
	for _, angle in ipairs({ 45, -45 }) do
		local shadowBar = Instance.new("Frame")
		shadowBar.Name = "CrossShadow"
		shadowBar.Size = UDim2.fromOffset(barLen + 2, barThick + 2)
		shadowBar.Position = UDim2.new(0.5, 0, 0.5, 2)
		shadowBar.AnchorPoint = Vector2.new(0.5, 0.5)
		shadowBar.Rotation = angle
		shadowBar.BackgroundColor3 = Color3.fromRGB(132, 34, 34)
		shadowBar.BorderSizePixel = 0
		shadowBar.Active = false
		shadowBar.ZIndex = parent.ZIndex + 1
		shadowBar.Parent = parent
		addCorner(shadowBar, math.floor((barThick + 2) * 0.5))
	end
	for _, angle in ipairs({ 45, -45 }) do
		local whiteBar = Instance.new("Frame")
		whiteBar.Name = "CrossBar"
		whiteBar.Size = UDim2.fromOffset(barLen, barThick)
		whiteBar.Position = UDim2.fromScale(0.5, 0.5)
		whiteBar.AnchorPoint = Vector2.new(0.5, 0.5)
		whiteBar.Rotation = angle
		whiteBar.BackgroundColor3 = COL_WHITE
		whiteBar.BorderSizePixel = 0
		whiteBar.Active = false
		whiteBar.ZIndex = parent.ZIndex + 2
		whiteBar.Parent = parent
		addCorner(whiteBar, math.floor(barThick * 0.5))
	end
end

local function buildGiftBoxBadge(parent: Instance, pos: UDim2, zBase: number): Frame
	local box = Instance.new("Frame")
	box.Name = "GiftBadgeIcon"
	box.Size = UDim2.fromOffset(32, 30)
	box.Position = pos
	box.BackgroundColor3 = COL_CLOSE_RED
	box.BorderSizePixel = 0
	box.ZIndex = zBase
	box.Parent = parent
	addCorner(box, 7)
	addBorderStroke(box, COL_NAVY_BORDER, 2, 0)

	local lid = Instance.new("Frame")
	lid.Size = UDim2.new(1, 4, 0, 9)
	lid.Position = UDim2.fromOffset(-2, -2)
	lid.BackgroundColor3 = COL_CLOSE_HOVER
	lid.BorderSizePixel = 0
	lid.ZIndex = zBase + 1
	lid.Parent = box
	addCorner(lid, 4)
	addBorderStroke(lid, COL_NAVY_BORDER, 1.5, 0)

	local vRibbon = Instance.new("Frame")
	vRibbon.AnchorPoint = Vector2.new(0.5, 0)
	vRibbon.Position = UDim2.new(0.5, 0, 0, -2)
	vRibbon.Size = UDim2.new(0, 7, 1, 2)
	vRibbon.BackgroundColor3 = COL_GOLD
	vRibbon.BorderSizePixel = 0
	vRibbon.ZIndex = zBase + 2
	vRibbon.Parent = box

	local bowL = Instance.new("Frame")
	bowL.Size = UDim2.fromOffset(9, 6)
	bowL.Position = UDim2.new(0.5, -9, 0, -7)
	bowL.Rotation = -18
	bowL.BackgroundColor3 = COL_GOLD
	bowL.BorderSizePixel = 0
	bowL.ZIndex = zBase + 2
	bowL.Parent = box
	addCorner(bowL, 3)

	local bowR = Instance.new("Frame")
	bowR.Size = UDim2.fromOffset(9, 6)
	bowR.Position = UDim2.new(0.5, 0, 0, -7)
	bowR.Rotation = 18
	bowR.BackgroundColor3 = COL_GOLD
	bowR.BorderSizePixel = 0
	bowR.ZIndex = zBase + 2
	bowR.Parent = box
	addCorner(bowR, 3)

	return box
end

--------------------------------------------------------------------------------
-- Viewport Scaling & Safe Top-Bar Inset
--------------------------------------------------------------------------------
local MODAL_WIDTH = 980
local MODAL_HEIGHT = 604
local modalWindow: Frame

local function updateScale()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local vp = cam.ViewportSize
	if typeof(vp) == "Vector2" and vp.X > 0 and vp.Y > 0 then
		local fitW = math.max(320, vp.X - 54) / MODAL_WIDTH
		local fitH = math.max(240, vp.Y - 96) / MODAL_HEIGHT
		uiScale.Scale = math.clamp(math.min(fitW, fitH, vp.X / 1366, vp.Y / 768), 0.50, 1.05)
		if modalWindow then
			local insetY = 58
			local ok, inset = pcall(function()
				return GuiService:GetGuiInset()
			end)
			if ok and typeof(inset) == "Vector2" and inset.Y > 0 then
				insetY = math.max(58, inset.Y)
			end
			local effScale = math.max(0.50, uiScale.Scale)
			local safeTop = math.ceil((insetY + 18) / effScale)
			local scaledH = vp.Y / effScale
			local centerY = math.max(safeTop + MODAL_HEIGHT * 0.5, (scaledH + safeTop) * 0.5)
			modalWindow.Position = UDim2.new(0.5, 0, 0, math.floor(centerY))
		end
	end
end

local camConn: RBXScriptConnection? = nil
local function bindCamera()
	if camConn then
		camConn:Disconnect()
		camConn = nil
	end
	local cam = Workspace.CurrentCamera
	if cam then
		camConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
		updateScale()
	end
end
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera)

--------------------------------------------------------------------------------
-- Soft Translucent Blurred Backdrop & Slate-Blue Modal Window
--------------------------------------------------------------------------------
local modalBackdrop = Instance.new("Frame")
modalBackdrop.Name = "ModalBackdrop"
modalBackdrop.Size = UDim2.fromScale(1, 1)
modalBackdrop.BackgroundColor3 = COL_BACKDROP
modalBackdrop.BackgroundTransparency = 0.44
modalBackdrop.BorderSizePixel = 0
modalBackdrop.Active = true
modalBackdrop.Visible = false
modalBackdrop.Parent = screenGui

local backdropDismissBtn = Instance.new("TextButton")
backdropDismissBtn.Name = "BackdropDismissButton"
backdropDismissBtn.Size = UDim2.fromScale(1, 1)
backdropDismissBtn.BackgroundTransparency = 1
backdropDismissBtn.BorderSizePixel = 0
backdropDismissBtn.AutoButtonColor = false
backdropDismissBtn.Selectable = false
backdropDismissBtn.Text = ""
backdropDismissBtn.ZIndex = 1
backdropDismissBtn.Parent = modalBackdrop

modalWindow = Instance.new("Frame")
modalWindow.Name = "CommanderAwardsModal"
modalWindow.AnchorPoint = Vector2.new(0.5, 0.5)
modalWindow.Position = UDim2.new(0.5, 0, 0.5, 28)
modalWindow.Size = UDim2.fromOffset(MODAL_WIDTH, MODAL_HEIGHT)
modalWindow.BackgroundColor3 = COL_MODAL_SLATE
modalWindow.BackgroundTransparency = 0
modalWindow.BorderSizePixel = 0
modalWindow.ClipsDescendants = false
modalWindow.Active = true
modalWindow.Visible = false
modalWindow.ZIndex = 2
modalWindow.Parent = modalBackdrop
addCorner(modalWindow, 18)
addBorderStroke(modalWindow, COL_NAVY_BORDER, 3, 0)

-- Inert click-sink inside modalWindow so clicks on empty modal padding never trigger backdropDismissBtn
local modalSurfaceSink = Instance.new("TextButton")
modalSurfaceSink.Name = "ModalSurfaceSink"
modalSurfaceSink.Size = UDim2.fromScale(1, 1)
modalSurfaceSink.BackgroundTransparency = 1
modalSurfaceSink.BorderSizePixel = 0
modalSurfaceSink.AutoButtonColor = false
modalSurfaceSink.Selectable = false
modalSurfaceSink.Text = ""
modalSurfaceSink.ZIndex = 2
modalSurfaceSink.Parent = modalWindow

-- Overlapping Top-Right Playful Red Square [X] Close Button (50x50px, #F25F5F, 12px radius)
local closeBtn = Instance.new("TextButton")
closeBtn.Name = "CloseButton"
closeBtn.AnchorPoint = Vector2.new(1, 0)
closeBtn.Position = UDim2.new(1, 10, 0, -10)
closeBtn.Size = UDim2.fromOffset(50, 50)
closeBtn.BackgroundColor3 = COL_CLOSE_RED
closeBtn.BorderSizePixel = 0
closeBtn.AutoButtonColor = false
closeBtn.Text = ""
closeBtn.ZIndex = 25
closeBtn.Parent = modalWindow
addCorner(closeBtn, 12)
addBorderStroke(closeBtn, COL_NAVY_BORDER, 3, 0)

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

buildThickVectorCross(closeBtn, 26, 7)

closeBtn.MouseEnter:Connect(function()
	closeBtn.BackgroundColor3 = COL_CLOSE_HOVER
end)
closeBtn.MouseLeave:Connect(function()
	closeBtn.BackgroundColor3 = COL_CLOSE_RED
end)

bindCamera()

--------------------------------------------------------------------------------
-- Tab State & Live Data Snapshot
--------------------------------------------------------------------------------
type TabId = "Roadmap" | "Trophies" | "Chronicles" | "Guide"

local currentTab: TabId = "Roadmap"
local currentTrophyFilter = "ALL"
local isSyncingModal = false
local isFetchingServerData = false
local claimRequestBusy = false

local function buildFallbackSideStories(): { any }
	local out = {}
	local cfgOrder = (GameConfig :: any).SideStoryArcOrder
	local cfgArcs = (GameConfig :: any).SideStoryArcs
	local defaults = {
		{
			Id = "VanceXenoLab",
			Title = "XENO-RESEARCH CHRONICLE",
			Callsign = "DR. VANCE // XENO-LAB",
			NPCName = "Dr. Elena Vance",
			NPCRole = "Chief Xenobiologist",
			PassiveBonusText = "+12% Weakpoint Critical Damage Permanently",
			Chapters = {
				{ Chapter = 1, Title = "Ch.1: Fallen Probe Telemetry", Objective = "Recover crashed Xeno-Probe cores near Midtown Lab", Status = "Active" },
				{ Chapter = 2, Title = "Ch.2: Carapace Resonance Scan", Objective = "Eliminate Venom Spitters to calibrate optics", Status = "Locked" },
				{ Chapter = 3, Title = "Ch.3: Hive Spores Quarantine", Objective = "Purge Bio-Crawler nests outside Tech Dome", Status = "Locked" },
				{ Chapter = 4, Title = "Ch.4: Lab Specimen Overlord", Objective = "Defeat Alpha Lab Goliath & lock in Optic Mod", Status = "Locked" },
			},
		},
		{
			Id = "MetroSurvivors",
			Title = "METRO EVACUATION GRID",
			Callsign = "CAPT. HALE // METRO GRID",
			NPCName = "Capt. Marcus Hale",
			NPCRole = "Civilian Evacuation Commander",
			PassiveBonusText = "+15% Max Exo-Shield & Safe Shelter Regen Speed",
			Chapters = {
				{ Chapter = 1, Title = "Ch.1: Subway Concourse Breach", Objective = "Clear Skitter pack blocking Metro Shelter gates", Status = "Active" },
				{ Chapter = 2, Title = "Ch.2: Medical Convoy Escort", Objective = "Secure emergency med-crates along Central Avenue", Status = "Locked" },
				{ Chapter = 3, Title = "Ch.3: Harbor Ferry Perimeter", Objective = "Repel UFO Scout Saucers over Deepwater Port", Status = "Locked" },
				{ Chapter = 4, Title = "Ch.4: Citadel Dome Defense", Objective = "Hold the Metro Safe Shelter against Siege Brutes", Status = "Locked" },
			},
		},
		{
			Id = "RogueMechSignal",
			Title = "ROGUE MECH SIGNAL",
			Callsign = "SPARKS-7 // MECH FOUNDRY",
			NPCName = "Chief Sparks & Unit-7",
			NPCRole = "Armored Robotics Engineer",
			PassiveBonusText = "+15% Auto Roof-Turret Damage & Target Range",
			Chapters = {
				{ Chapter = 1, Title = "Ch.1: Ghost Signal in Foundry", Objective = "Track corrupted mech transponder in Scrapyard Foundry", Status = "Active" },
				{ Chapter = 2, Title = "Ch.2: Hijacked Servo Cores", Objective = "Salvage intact turret servos from Cyber-Mech patrols", Status = "Locked" },
				{ Chapter = 3, Title = "Ch.3: Firewall Override Relay", Objective = "Defend Sparks' relay uplink during decryption", Status = "Locked" },
				{ Chapter = 4, Title = "Ch.4: Reclaim Dreadnought Unit-7", Objective = "Break Mothership control over Behemoth Unit-7", Status = "Locked" },
			},
		},
		{
			Id = "OrbitalIonProject",
			Title = "ORBITAL ION PROJECT",
			Callsign = "CMDR. SOLIS // ION ARRAY",
			NPCName = "Commander Aria Solis",
			NPCRole = "Skywatch Orbital Director",
			PassiveBonusText = "+15% Alien Energy Cores & Wave Bounty Payouts",
			Chapters = {
				{ Chapter = 1, Title = "Ch.1: Observatory Power Cells", Objective = "Deliver charged Xeno-Cores to Stone Observatory", Status = "Active" },
				{ Chapter = 2, Title = "Ch.2: Upper-Sky Jammer Sweep", Objective = "Shoot down Mothership jammer saucers over Northridge", Status = "Locked" },
				{ Chapter = 3, Title = "Ch.3: Capacitor Alignment", Objective = "Protect Orbital Ion dish conduits under fire", Status = "Locked" },
				{ Chapter = 4, Title = "Ch.4: Skybreaker Firing Test", Objective = "Target-lock Mothership Vanguard for Orbital Ion strike", Status = "Locked" },
			},
		},
	}

	local activeArc = tostring(localPlayer:GetAttribute("ActiveSideStoryArc") or "VanceXenoLab")
	local orderList: { string } = {}
	if type(cfgOrder) == "table" and #cfgOrder > 0 then
		for _, id in ipairs(cfgOrder) do
			table.insert(orderList, tostring(id))
		end
	else
		for _, d in ipairs(defaults) do
			table.insert(orderList, d.Id)
		end
	end

	for idx, arcId in ipairs(orderList) do
		local def = defaults[((idx - 1) % #defaults) + 1]
		for _, cand in ipairs(defaults) do
			if cand.Id == arcId then
				def = cand
				break
			end
		end
		local cfg = if type(cfgArcs) == "table" then cfgArcs[arcId] else nil
		local chaps = {}
		local srcChaps = if type(cfg) == "table" and type(cfg.Chapters) == "table" then cfg.Chapters else def.Chapters
		for cIdx = 1, math.max(4, #srcChaps) do
			local sc = srcChaps[cIdx]
			local dc = def.Chapters[cIdx]
			table.insert(chaps, {
				Chapter = cIdx,
				Title = tostring((sc and (sc.Title or sc.Name)) or (dc and dc.Title) or ("Ch." .. tostring(cIdx))),
				Objective = tostring((sc and (sc.Objective or sc.Description or sc.Summary)) or (dc and dc.Objective) or ""),
				Status = if cIdx == 1 then "Active" else "Locked",
			})
		end
		table.insert(out, {
			Order = idx,
			Id = arcId,
			Title = tostring((cfg and (cfg.Title or cfg.Name)) or def.Title),
			Callsign = tostring((cfg and (cfg.Callsign or cfg.NPCCallsign)) or def.Callsign),
			NPCName = tostring((cfg and (cfg.NPCName or cfg.MentorName or cfg.Speaker)) or def.NPCName),
			NPCRole = tostring((cfg and (cfg.NPCRole or cfg.Role)) or def.NPCRole),
			PassiveBonusText = tostring((cfg and (cfg.PassiveBonusText or cfg.ArcBonusText or cfg.CompletionBonus)) or def.PassiveBonusText),
			CurrentChapter = 1,
			TotalChapters = #chaps,
			Completed = false,
			IsActiveArc = (arcId == activeArc),
			BonusActive = false,
			Chapters = chaps,
		})
	end

	return out
end

local cachedAwardsData: { [string]: any } = {
	Level = tonumber(localPlayer:GetAttribute("Level")) or 1,
	MaxLevel = 100,
	XP = tonumber(localPlayer:GetAttribute("XP")) or 0,
	XPForNext = tonumber(localPlayer:GetAttribute("XPRequired")) or 299,
	RankTitle = tostring(localPlayer:GetAttribute("CommanderRankTitle") or localPlayer:GetAttribute("RankTitle") or "Cadet Defender"),
	UnclaimedCount = tonumber(localPlayer:GetAttribute("UnclaimedMilestoneCount")) or 0,
	ActiveSideStoryArc = tostring(localPlayer:GetAttribute("ActiveSideStoryArc") or "VanceXenoLab"),
	TotalSideChaptersCleared = tonumber(localPlayer:GetAttribute("TotalSideChaptersCleared")) or 0,
	LevelMilestones = {},
	Achievements = {},
	SideStories = buildFallbackSideStories(),
}

--------------------------------------------------------------------------------
-- Header Bar + 4-Tab Toy-Sharp Navigation Strip
--------------------------------------------------------------------------------
local headerFrame = Instance.new("Frame")
headerFrame.Name = "HeaderBar"
headerFrame.Size = UDim2.new(1, -68, 0, 54)
headerFrame.Position = UDim2.fromOffset(16, 14)
headerFrame.BackgroundColor3 = COL_HEADER_WELL
headerFrame.BorderSizePixel = 0
headerFrame.ZIndex = 3
headerFrame.Parent = modalWindow
addCorner(headerFrame, 14)
addBorderStroke(headerFrame, COL_NAVY_BORDER, 2.5, 0)

buildGiftBoxBadge(headerFrame, UDim2.fromOffset(14, 13), 4)

local headerTitle = Instance.new("TextLabel")
headerTitle.Name = "HeaderTitle"
headerTitle.Size = UDim2.new(0, 420, 1, 0)
headerTitle.Position = UDim2.fromOffset(58, 0)
headerTitle.BackgroundTransparency = 1
headerTitle.Font = Enum.Font.FredokaOne
headerTitle.Text = "WAVE PASS & REWARDS"
headerTitle.TextColor3 = COL_GOLD
headerTitle.TextSize = 24
headerTitle.TextXAlignment = Enum.TextXAlignment.Left
headerTitle.ZIndex = 4
headerTitle.Parent = headerFrame
addTextStroke(headerTitle, 2.2, COL_NAVY_BORDER, 0)

local walletStrip = Instance.new("Frame")
walletStrip.Name = "WalletStrip"
walletStrip.AnchorPoint = Vector2.new(1, 0.5)
walletStrip.Position = UDim2.new(1, -12, 0.5, 0)
walletStrip.Size = UDim2.fromOffset(420, 36)
walletStrip.BackgroundTransparency = 1
walletStrip.ZIndex = 4
walletStrip.Parent = headerFrame

local walletLayout = Instance.new("UIListLayout")
walletLayout.FillDirection = Enum.FillDirection.Horizontal
walletLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
walletLayout.VerticalAlignment = Enum.VerticalAlignment.Center
walletLayout.Padding = UDim.new(0, 8)
walletLayout.SortOrder = Enum.SortOrder.LayoutOrder
walletLayout.Parent = walletStrip

local function createHeaderPill(name: string, order: number, pipColor: Color3, textColor: Color3, width: number): TextLabel
	local pill = Instance.new("Frame")
	pill.Name = name
	pill.LayoutOrder = order
	pill.Size = UDim2.fromOffset(width, 34)
	pill.BackgroundColor3 = COL_TRACK_NAVY
	pill.BorderSizePixel = 0
	pill.ZIndex = 4
	pill.Parent = walletStrip
	addCorner(pill, 10)
	addBorderStroke(pill, COL_NAVY_BORDER, 2, 0)

	local dot = Instance.new("Frame")
	dot.Size = UDim2.fromOffset(10, 10)
	dot.AnchorPoint = Vector2.new(0, 0.5)
	dot.Position = UDim2.new(0, 10, 0.5, 0)
	dot.BackgroundColor3 = pipColor
	dot.BorderSizePixel = 0
	dot.ZIndex = 5
	dot.Parent = pill
	addCorner(dot, 5)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -28, 1, 0)
	lbl.Position = UDim2.fromOffset(25, 0)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.FredokaOne
	lbl.TextSize = 14
	lbl.TextColor3 = textColor
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.ZIndex = 5
	lbl.Parent = pill
	addTextStroke(lbl, 1.5, COL_NAVY_BORDER, 0)
	return lbl
end

local headerRankPillLbl = createHeaderPill("RankPill", 1, COL_GOLD, COL_WHITE, 162)
local headerCashPillLbl = createHeaderPill("CashPill", 2, COL_LIME, COL_LIME, 120)
local headerCorePillLbl = createHeaderPill("CorePill", 3, COL_SKY_CYAN, COL_SKY_CYAN, 114)

-- Tab Bar
local tabBar = Instance.new("Frame")
tabBar.Name = "TabBar"
tabBar.Size = UDim2.new(1, -32, 0, 44)
tabBar.Position = UDim2.fromOffset(16, 76)
tabBar.BackgroundTransparency = 1
tabBar.ZIndex = 3
tabBar.Parent = modalWindow

local tabBarLayout = Instance.new("UIListLayout")
tabBarLayout.FillDirection = Enum.FillDirection.Horizontal
tabBarLayout.VerticalAlignment = Enum.VerticalAlignment.Center
tabBarLayout.Padding = UDim.new(0, 8)
tabBarLayout.SortOrder = Enum.SortOrder.LayoutOrder
tabBarLayout.Parent = tabBar

type TabButtonWidgets = {
	Button: TextButton,
	Stroke: UIStroke,
	Label: TextLabel,
	TextStroke: UIStroke,
	BadgeFrame: Frame,
	BadgeLabel: TextLabel,
}

local TAB_DEFS: { { Id: TabId, Order: number, Label: string } } = {
	{ Id = "Roadmap", Order = 1, Label = "WAVE PASS (1-100)" },
	{ Id = "Trophies", Order = 2, Label = "TROPHIES (30)" },
	{ Id = "Chronicles", Order = 3, Label = "STORY ARCS (4)" },
	{ Id = "Guide", Order = 4, Label = "FIELD GUIDE [H]" },
}

local tabWidgets: { [TabId]: TabButtonWidgets } = {} :: any
local tabPages: { [TabId]: Frame } = {} :: any

local contentHost = Instance.new("Frame")
contentHost.Name = "ContentHost"
contentHost.Size = UDim2.new(1, -32, 1, -142)
contentHost.Position = UDim2.fromOffset(16, 126)
contentHost.BackgroundTransparency = 1
contentHost.ZIndex = 3
contentHost.Parent = modalWindow

for _, def in ipairs(TAB_DEFS) do
	local btn = Instance.new("TextButton")
	btn.Name = "TabBtn_" .. def.Id
	btn.LayoutOrder = def.Order
	btn.Size = UDim2.fromOffset(230, 42)
	btn.BackgroundColor3 = COL_CARD_SLATE
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.Active = true
	btn.Selectable = true
	btn.Text = ""
	btn.ZIndex = 4
	btn.Parent = tabBar
	addCorner(btn, 12)
	local stroke = addBorderStroke(btn, COL_NAVY_BORDER, 2.5, 0)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -38, 1, 0)
	lbl.Position = UDim2.fromOffset(14, 0)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.FredokaOne
	lbl.Text = def.Label
	lbl.TextSize = 15
	lbl.TextColor3 = COL_WHITE
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.ZIndex = 5
	lbl.Parent = btn
	local txtStroke = addTextStroke(lbl, 1.6, COL_NAVY_BORDER, 0)

	local badgeFrame = Instance.new("Frame")
	badgeFrame.Name = "UnclaimedBadge"
	badgeFrame.AnchorPoint = Vector2.new(1, 0.5)
	badgeFrame.Position = UDim2.new(1, -8, 0.5, 0)
	badgeFrame.Size = UDim2.fromOffset(26, 22)
	badgeFrame.BackgroundColor3 = COL_CLOSE_RED
	badgeFrame.BorderSizePixel = 0
	badgeFrame.Visible = false
	badgeFrame.ZIndex = 6
	badgeFrame.Parent = btn
	addCorner(badgeFrame, 11)
	addBorderStroke(badgeFrame, COL_NAVY_BORDER, 1.8, 0)

	local badgeLbl = Instance.new("TextLabel")
	badgeLbl.Size = UDim2.fromScale(1, 1)
	badgeLbl.BackgroundTransparency = 1
	badgeLbl.Font = Enum.Font.FredokaOne
	badgeLbl.Text = "0"
	badgeLbl.TextSize = 12
	badgeLbl.TextColor3 = COL_WHITE
	badgeLbl.ZIndex = 7
	badgeLbl.Parent = badgeFrame
	addTextStroke(badgeLbl, 1.3, COL_NAVY_BORDER, 0)

	tabWidgets[def.Id] = {
		Button = btn,
		Stroke = stroke,
		Label = lbl,
		TextStroke = txtStroke,
		BadgeFrame = badgeFrame,
		BadgeLabel = badgeLbl,
	}

	local page = Instance.new("Frame")
	page.Name = "Page_" .. def.Id
	page.Size = UDim2.fromScale(1, 1)
	page.BackgroundTransparency = 1
	page.Visible = (def.Id == "Roadmap")
	page.ZIndex = 3
	page.Parent = contentHost
	tabPages[def.Id] = page
end

local function switchTab(target: TabId)
	currentTab = target
	for id, page in pairs(tabPages) do
		page.Visible = (id == target)
	end
	for id, w in pairs(tabWidgets) do
		local active = (id == target)
		w.Button.BackgroundColor3 = if active then COL_GOLD else COL_CARD_SLATE
		w.Stroke.Color = COL_NAVY_BORDER
		w.Stroke.Thickness = if active then 2.8 else 2.2
		w.Label.TextColor3 = if active then COL_DARK_INK else COL_WHITE
		w.TextStroke.Transparency = if active then 1 else 0
	end
end

for _, def in ipairs(TAB_DEFS) do
	local tabId = def.Id
	local lastTabClick = 0
	local function onTabTrigger()
		if os.clock() - lastTabClick < 0.08 then
			return
		end
		lastTabClick = os.clock()
		switchTab(tabId)
	end
	tabWidgets[tabId].Button.Activated:Connect(onTabTrigger)
	tabWidgets[tabId].Button.MouseEnter:Connect(function()
		if currentTab ~= tabId then
			tabWidgets[tabId].Button.BackgroundColor3 = COL_CARD_HOVER
		end
	end)
	tabWidgets[tabId].Button.MouseLeave:Connect(function()
		if currentTab ~= tabId then
			tabWidgets[tabId].Button.BackgroundColor3 = COL_CARD_SLATE
		end
	end)
end

--------------------------------------------------------------------------------
-- Claim Helper (Single Item or Claim All)
--------------------------------------------------------------------------------
local fetchAndRenderAwards: () -> ()

local function invokeClaimPrize(prizeKind: string, prizeId: string)
	if claimRequestBusy then
		return
	end
	claimRequestBusy = true
	task.spawn(function()
		local ok, res = pcall(function()
			return ClaimMilestonePrizeRemote:InvokeServer(prizeKind, prizeId)
		end)
		claimRequestBusy = false
		if ok and type(res) == "table" then
			fetchAndRenderAwards()
		end
	end)
end

--------------------------------------------------------------------------------
-- TAB 1: WAVE PASS MILESTONES (LV. 1-100)
--------------------------------------------------------------------------------
local roadmapPage = tabPages.Roadmap

local rankBanner = Instance.new("Frame")
rankBanner.Name = "CommanderRankBanner"
rankBanner.Size = UDim2.new(1, 0, 0, 96)
rankBanner.BackgroundColor3 = COL_CARD_SLATE
rankBanner.BorderSizePixel = 0
rankBanner.ZIndex = 4
rankBanner.Parent = roadmapPage
addCorner(rankBanner, 14)
addBorderStroke(rankBanner, COL_NAVY_BORDER, 2.5, 0)

local bannerRankLabel = Instance.new("TextLabel")
bannerRankLabel.Name = "RankTitleLabel"
bannerRankLabel.Size = UDim2.new(1, -268, 0, 26)
bannerRankLabel.Position = UDim2.fromOffset(18, 10)
bannerRankLabel.BackgroundTransparency = 1
bannerRankLabel.Font = Enum.Font.FredokaOne
bannerRankLabel.Text = "LV. 1 // CADET DEFENDER"
bannerRankLabel.TextSize = 20
bannerRankLabel.TextColor3 = COL_WHITE
bannerRankLabel.TextXAlignment = Enum.TextXAlignment.Left
bannerRankLabel.TextTruncate = Enum.TextTruncate.AtEnd
bannerRankLabel.ZIndex = 5
bannerRankLabel.Parent = rankBanner
addTextStroke(bannerRankLabel, 1.8, COL_NAVY_BORDER, 0)

local bannerNextPrizeLabel = Instance.new("TextLabel")
bannerNextPrizeLabel.Name = "NextMilestoneHint"
bannerNextPrizeLabel.Size = UDim2.new(1, -268, 0, 18)
bannerNextPrizeLabel.Position = UDim2.fromOffset(18, 36)
bannerNextPrizeLabel.BackgroundTransparency = 1
bannerNextPrizeLabel.Font = Enum.Font.GothamBold
bannerNextPrizeLabel.Text = "NEXT CRATE: LV.2 RECRUIT CRATE -- +$800 Cash + 4 Alien Cores"
bannerNextPrizeLabel.TextSize = 12
bannerNextPrizeLabel.TextColor3 = COL_GOLD_LIGHT
bannerNextPrizeLabel.TextXAlignment = Enum.TextXAlignment.Left
bannerNextPrizeLabel.TextTruncate = Enum.TextTruncate.AtEnd
bannerNextPrizeLabel.ZIndex = 5
bannerNextPrizeLabel.Parent = rankBanner

local xpTrack = Instance.new("Frame")
xpTrack.Name = "XPProgressBarTrack"
xpTrack.Size = UDim2.new(1, -276, 0, 24)
xpTrack.Position = UDim2.fromOffset(18, 59)
xpTrack.BackgroundColor3 = COL_TRACK_NAVY
xpTrack.BorderSizePixel = 0
xpTrack.ZIndex = 5
xpTrack.Parent = rankBanner
addCorner(xpTrack, 8)
addBorderStroke(xpTrack, COL_NAVY_BORDER, 2, 0)

local xpFill = Instance.new("Frame")
xpFill.Name = "XPFill"
xpFill.Size = UDim2.fromScale(0.1, 1)
xpFill.BackgroundColor3 = COL_GOLD
xpFill.BorderSizePixel = 0
xpFill.ZIndex = 6
xpFill.Parent = xpTrack
addCorner(xpFill, 8)

local xpValueLabel = Instance.new("TextLabel")
xpValueLabel.Size = UDim2.fromScale(1, 1)
xpValueLabel.BackgroundTransparency = 1
xpValueLabel.Font = Enum.Font.FredokaOne
xpValueLabel.Text = "0 / 299 XP TO NEXT RANK"
xpValueLabel.TextSize = 13
xpValueLabel.TextColor3 = COL_WHITE
xpValueLabel.ZIndex = 7
xpValueLabel.Parent = xpTrack
addTextStroke(xpValueLabel, 1.6, COL_NAVY_BORDER, 0)

local claimAllBtn = Instance.new("TextButton")
claimAllBtn.Name = "ClaimAllReadyButton"
claimAllBtn.AnchorPoint = Vector2.new(1, 0.5)
claimAllBtn.Position = UDim2.new(1, -14, 0.5, 0)
claimAllBtn.Size = UDim2.fromOffset(230, 58)
claimAllBtn.BackgroundColor3 = COL_LIME
claimAllBtn.BorderSizePixel = 0
claimAllBtn.Font = Enum.Font.FredokaOne
claimAllBtn.Text = "CLAIM ALL"
claimAllBtn.TextSize = 18
claimAllBtn.TextColor3 = COL_WHITE
claimAllBtn.AutoButtonColor = true
claimAllBtn.ZIndex = 5
claimAllBtn.Parent = rankBanner
addCorner(claimAllBtn, 12)
local claimAllStroke = addBorderStroke(claimAllBtn, COL_NAVY_BORDER, 2.5, 0)
local claimAllTextStroke = addTextStroke(claimAllBtn, 2.0, COL_NAVY_BORDER, 0)

claimAllBtn.Activated:Connect(function()
	if (tonumber(cachedAwardsData.UnclaimedCount) or 0) > 0 then
		invokeClaimPrize("ClaimAll", "ALL")
	end
end)

local roadmapScroll = Instance.new("ScrollingFrame")
roadmapScroll.Name = "MilestoneCratesScroll"
roadmapScroll.Size = UDim2.new(1, 0, 1, -106)
roadmapScroll.Position = UDim2.fromOffset(0, 106)
roadmapScroll.BackgroundColor3 = COL_HEADER_WELL
roadmapScroll.BackgroundTransparency = 0
roadmapScroll.BorderSizePixel = 0
roadmapScroll.ScrollBarThickness = 6
roadmapScroll.ScrollBarImageColor3 = COL_GOLD
roadmapScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
roadmapScroll.CanvasSize = UDim2.fromOffset(0, 0)
roadmapScroll.ZIndex = 4
roadmapScroll.Parent = roadmapPage
addCorner(roadmapScroll, 14)
addBorderStroke(roadmapScroll, COL_NAVY_BORDER, 2.5, 0)

local roadmapPad = Instance.new("UIPadding")
roadmapPad.PaddingTop = UDim.new(0, 10)
roadmapPad.PaddingBottom = UDim.new(0, 12)
roadmapPad.PaddingLeft = UDim.new(0, 10)
roadmapPad.PaddingRight = UDim.new(0, 14)
roadmapPad.Parent = roadmapScroll

local roadmapList = Instance.new("UIListLayout")
roadmapList.FillDirection = Enum.FillDirection.Vertical
roadmapList.Padding = UDim.new(0, 9)
roadmapList.SortOrder = Enum.SortOrder.LayoutOrder
roadmapList.Parent = roadmapScroll

--------------------------------------------------------------------------------
-- TAB 2: TROPHIES & MEDALS (30)
--------------------------------------------------------------------------------
local trophiesPage = tabPages.Trophies

local filterBar = Instance.new("Frame")
filterBar.Name = "CategoryFilterBar"
filterBar.Size = UDim2.new(1, 0, 0, 38)
filterBar.BackgroundTransparency = 1
filterBar.ZIndex = 4
filterBar.Parent = trophiesPage

local filterLayout = Instance.new("UIListLayout")
filterLayout.FillDirection = Enum.FillDirection.Horizontal
filterLayout.VerticalAlignment = Enum.VerticalAlignment.Center
filterLayout.Padding = UDim.new(0, 8)
filterLayout.SortOrder = Enum.SortOrder.LayoutOrder
filterLayout.Parent = filterBar

local FILTER_DEFS = {
	{ Key = "ALL", Label = "ALL (30)", Match = "ALL" },
	{ Key = "HUNTER", Label = "HUNTER", Match = "Hunter" },
	{ Key = "BOSS & WAVES", Label = "BOSS & WAVES", Match = "BossWaves" },
	{ Key = "GUARDIAN", Label = "GUARDIAN", Match = "Guardian" },
	{ Key = "ARSENAL", Label = "ARSENAL", Match = "Arsenal" },
	{ Key = "ENGINEER", Label = "ENGINEER", Match = "Engineer" },
}

local filterButtons: { [string]: { Button: TextButton, Stroke: UIStroke, TextStroke: UIStroke, Match: string } } = {}

local renderTrophiesList: () -> ()

for idx, fDef in ipairs(FILTER_DEFS) do
	local pill = Instance.new("TextButton")
	pill.Name = "Filter_" .. tostring(idx)
	pill.LayoutOrder = idx
	pill.Size = UDim2.fromOffset(151, 34)
	pill.BackgroundColor3 = COL_CARD_SLATE
	pill.BorderSizePixel = 0
	pill.AutoButtonColor = false
	pill.Active = true
	pill.Selectable = true
	pill.Font = Enum.Font.FredokaOne
	pill.Text = fDef.Label
	pill.TextSize = 13
	pill.TextColor3 = COL_WHITE
	pill.ZIndex = 5
	pill.Parent = filterBar
	addCorner(pill, 10)
	local fStroke = addBorderStroke(pill, COL_NAVY_BORDER, 2, 0)
	local fTextStroke = addTextStroke(pill, 1.4, COL_NAVY_BORDER, 0)

	filterButtons[fDef.Key] = {
		Button = pill,
		Stroke = fStroke,
		TextStroke = fTextStroke,
		Match = fDef.Match,
	}

	local key = fDef.Key
	local lastFilterClick = 0
	local function onFilterTrigger()
		if os.clock() - lastFilterClick < 0.08 then
			return
		end
		lastFilterClick = os.clock()
		currentTrophyFilter = key
		renderTrophiesList()
	end
	pill.Activated:Connect(onFilterTrigger)
end

local trophiesScroll = Instance.new("ScrollingFrame")
trophiesScroll.Name = "TrophiesScroll"
trophiesScroll.Size = UDim2.new(1, 0, 1, -46)
trophiesScroll.Position = UDim2.fromOffset(0, 46)
trophiesScroll.BackgroundColor3 = COL_HEADER_WELL
trophiesScroll.BackgroundTransparency = 0
trophiesScroll.BorderSizePixel = 0
trophiesScroll.ScrollBarThickness = 6
trophiesScroll.ScrollBarImageColor3 = COL_GOLD
trophiesScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
trophiesScroll.CanvasSize = UDim2.fromOffset(0, 0)
trophiesScroll.ZIndex = 4
trophiesScroll.Parent = trophiesPage
addCorner(trophiesScroll, 14)
addBorderStroke(trophiesScroll, COL_NAVY_BORDER, 2.5, 0)

local trophiesPad = Instance.new("UIPadding")
trophiesPad.PaddingTop = UDim.new(0, 10)
trophiesPad.PaddingBottom = UDim.new(0, 12)
trophiesPad.PaddingLeft = UDim.new(0, 10)
trophiesPad.PaddingRight = UDim.new(0, 14)
trophiesPad.Parent = trophiesScroll

local trophiesGrid = Instance.new("UIGridLayout")
trophiesGrid.CellSize = UDim2.fromOffset(456, 108)
trophiesGrid.CellPadding = UDim2.fromOffset(10, 10)
trophiesGrid.SortOrder = Enum.SortOrder.LayoutOrder
trophiesGrid.Parent = trophiesScroll

--------------------------------------------------------------------------------
-- TAB 3: STORY ARCS (4 ARCS)
--------------------------------------------------------------------------------
local chroniclesPage = tabPages.Chronicles

local chroniclesScroll = Instance.new("ScrollingFrame")
chroniclesScroll.Name = "ChroniclesScroll"
chroniclesScroll.Size = UDim2.fromScale(1, 1)
chroniclesScroll.BackgroundColor3 = COL_HEADER_WELL
chroniclesScroll.BackgroundTransparency = 0
chroniclesScroll.BorderSizePixel = 0
chroniclesScroll.ScrollBarThickness = 6
chroniclesScroll.ScrollBarImageColor3 = COL_GOLD
chroniclesScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
chroniclesScroll.CanvasSize = UDim2.fromOffset(0, 0)
chroniclesScroll.ZIndex = 4
chroniclesScroll.Parent = chroniclesPage
addCorner(chroniclesScroll, 14)
addBorderStroke(chroniclesScroll, COL_NAVY_BORDER, 2.5, 0)

local chroniclesPad = Instance.new("UIPadding")
chroniclesPad.PaddingTop = UDim.new(0, 10)
chroniclesPad.PaddingBottom = UDim.new(0, 12)
chroniclesPad.PaddingLeft = UDim.new(0, 10)
chroniclesPad.PaddingRight = UDim.new(0, 14)
chroniclesPad.Parent = chroniclesScroll

local chroniclesList = Instance.new("UIListLayout")
chroniclesList.FillDirection = Enum.FillDirection.Vertical
chroniclesList.Padding = UDim.new(0, 10)
chroniclesList.SortOrder = Enum.SortOrder.LayoutOrder
chroniclesList.Parent = chroniclesScroll

--------------------------------------------------------------------------------
-- TAB 4: DE-CLUTTERED VISUAL FIELD GUIDE (2-4 WORD ICON CARDS + REPLAY CTA)
--------------------------------------------------------------------------------
local setHubOpen: (open: boolean, preferredTab: TabId?) -> ()

do
	local guidePage = tabPages.Guide

	local function buildGuideVectorIcon(stage: Frame, iconKind: string, accent: Color3)
		local z = stage.ZIndex + 1
		if iconKind == "Reticle" then
			local ring = Instance.new("Frame")
			ring.AnchorPoint = Vector2.new(0.5, 0.5)
			ring.Position = UDim2.fromScale(0.5, 0.52)
			ring.Size = UDim2.fromOffset(38, 38)
			ring.BackgroundColor3 = COL_TRACK_NAVY
			ring.BorderSizePixel = 0
			ring.ZIndex = z
			ring.Parent = stage
			addCorner(ring, 19)
			addBorderStroke(ring, accent, 3, 0)

			local bullseye = Instance.new("Frame")
			bullseye.AnchorPoint = Vector2.new(0.5, 0.5)
			bullseye.Position = UDim2.fromScale(0.5, 0.52)
			bullseye.Size = UDim2.fromOffset(12, 12)
			bullseye.BackgroundColor3 = accent
			bullseye.BorderSizePixel = 0
			bullseye.ZIndex = z + 1
			bullseye.Parent = stage
			addCorner(bullseye, 6)

			for _, spec in ipairs({ { 46, 3 }, { 3, 46 } }) do
				local tick = Instance.new("Frame")
				tick.AnchorPoint = Vector2.new(0.5, 0.5)
				tick.Position = UDim2.fromScale(0.5, 0.52)
				tick.Size = UDim2.fromOffset(spec[1], spec[2])
				tick.BackgroundColor3 = COL_WHITE
				tick.BorderSizePixel = 0
				tick.ZIndex = z
				tick.Parent = stage
			end
		elseif iconKind == "Pylon" then
			local crystal = Instance.new("Frame")
			crystal.AnchorPoint = Vector2.new(0.5, 0.5)
			crystal.Position = UDim2.fromScale(0.5, 0.52)
			crystal.Size = UDim2.fromOffset(28, 28)
			crystal.Rotation = 45
			crystal.BackgroundColor3 = accent
			crystal.BorderSizePixel = 0
			crystal.ZIndex = z + 1
			crystal.Parent = stage
			addCorner(crystal, 5)
			addBorderStroke(crystal, COL_NAVY_BORDER, 2, 0)

			local core = Instance.new("Frame")
			core.AnchorPoint = Vector2.new(0.5, 0.5)
			core.Position = UDim2.fromScale(0.5, 0.52)
			core.Size = UDim2.fromOffset(10, 10)
			core.Rotation = 45
			core.BackgroundColor3 = COL_WHITE
			core.BorderSizePixel = 0
			core.ZIndex = z + 2
			core.Parent = stage
			addCorner(core, 2)
		elseif iconKind == "Dash" then
			for i = 1, 3 do
				local bar = Instance.new("Frame")
				bar.AnchorPoint = Vector2.new(0.5, 0.5)
				bar.Position = UDim2.new(0.5, (i - 2) * 14, 0.52, 0)
				bar.Size = UDim2.fromOffset(10, 26 - (3 - i) * 4)
				bar.Rotation = 18
				bar.BackgroundColor3 = if i == 3 then COL_WHITE else accent
				bar.BorderSizePixel = 0
				bar.ZIndex = z + i
				bar.Parent = stage
				addCorner(bar, 4)
				addBorderStroke(bar, COL_NAVY_BORDER, 1.5, 0)
			end
		else
			-- Dome / Plus Heal Shield
			local dome = Instance.new("Frame")
			dome.AnchorPoint = Vector2.new(0.5, 0.5)
			dome.Position = UDim2.fromScale(0.5, 0.52)
			dome.Size = UDim2.fromOffset(42, 42)
			dome.BackgroundColor3 = COL_TRACK_NAVY
			dome.BorderSizePixel = 0
			dome.ZIndex = z
			dome.Parent = stage
			addCorner(dome, 21)
			addBorderStroke(dome, accent, 3, 0)

			for _, spec in ipairs({ { 20, 7 }, { 7, 20 } }) do
				local plus = Instance.new("Frame")
				plus.AnchorPoint = Vector2.new(0.5, 0.5)
				plus.Position = UDim2.fromScale(0.5, 0.52)
				plus.Size = UDim2.fromOffset(spec[1], spec[2])
				plus.BackgroundColor3 = accent
				plus.BorderSizePixel = 0
				plus.ZIndex = z + 1
				plus.Parent = stage
				addCorner(plus, 3)
			end
		end
	end

	-- 1. Top Row: 4 Toy-Sharp Visual Icon Cards (Short 2-3 Word Labels Only!)
	local combatRow = Instance.new("Frame")
	combatRow.Name = "VisualCombatIconRow"
	combatRow.Size = UDim2.new(1, 0, 0, 152)
	combatRow.BackgroundTransparency = 1
	combatRow.ZIndex = 4
	combatRow.Parent = guidePage

	local combatLayout = Instance.new("UIListLayout")
	combatLayout.FillDirection = Enum.FillDirection.Horizontal
	combatLayout.Padding = UDim.new(0, 10)
	combatLayout.SortOrder = Enum.SortOrder.LayoutOrder
	combatLayout.Parent = combatRow

	local VISUAL_TIPS = {
		{
			Badge = "2.2X CRIT",
			Title = "AIM WEAKPOINTS",
			Icon = "Reticle",
			Accent = COL_GOLD,
		},
		{
			Badge = "BOSS SHIELD",
			Title = "SMASH PYLONS",
			Icon = "Pylon",
			Accent = COL_CLOSE_RED,
		},
		{
			Badge = "[Q] DASH",
			Title = "DODGE STRIKES",
			Icon = "Dash",
			Accent = COL_SKY_CYAN,
		},
		{
			Badge = "+35 SHIELD",
			Title = "HEAL IN DOMES",
			Icon = "Dome",
			Accent = COL_LIME,
		},
	}

	for idx, tip in ipairs(VISUAL_TIPS) do
		local cCard = Instance.new("Frame")
		cCard.Name = "VisualTipCard_" .. tostring(idx)
		cCard.LayoutOrder = idx
		cCard.Size = UDim2.fromOffset(229, 150)
		cCard.BackgroundColor3 = COL_CARD_SLATE
		cCard.BorderSizePixel = 0
		cCard.ZIndex = 4
		cCard.Parent = combatRow
		addCorner(cCard, 14)
		addBorderStroke(cCard, COL_NAVY_BORDER, 2.5, 0)

		local stage = Instance.new("Frame")
		stage.Name = "IconStage"
		stage.Size = UDim2.new(1, -18, 0, 96)
		stage.Position = UDim2.fromOffset(9, 9)
		stage.BackgroundColor3 = COL_STAGE_BLUE
		stage.BorderSizePixel = 0
		stage.ZIndex = 5
		stage.Parent = cCard
		addCorner(stage, 10)
		addBorderStroke(stage, COL_NAVY_BORDER, 2, 0)

		buildGuideVectorIcon(stage, tip.Icon, tip.Accent)

		local pill = Instance.new("Frame")
		pill.AnchorPoint = Vector2.new(0, 0)
		pill.Position = UDim2.fromOffset(7, 6)
		pill.Size = UDim2.fromOffset(94, 22)
		pill.BackgroundColor3 = tip.Accent
		pill.BorderSizePixel = 0
		pill.ZIndex = 8
		pill.Parent = stage
		addCorner(pill, 7)
		addBorderStroke(pill, COL_NAVY_BORDER, 1.8, 0)

		local pillLbl = Instance.new("TextLabel")
		pillLbl.Size = UDim2.fromScale(1, 1)
		pillLbl.BackgroundTransparency = 1
		pillLbl.Font = Enum.Font.FredokaOne
		pillLbl.Text = tip.Badge
		pillLbl.TextSize = 11
		pillLbl.TextColor3 = if tip.Accent == COL_GOLD then COL_DARK_INK else COL_WHITE
		pillLbl.ZIndex = 9
		pillLbl.Parent = pill
		if tip.Accent ~= COL_GOLD then
			addTextStroke(pillLbl, 1.3, COL_NAVY_BORDER, 0)
		end

		local titleLbl = Instance.new("TextLabel")
		titleLbl.Size = UDim2.new(1, -16, 0, 32)
		titleLbl.Position = UDim2.fromOffset(8, 111)
		titleLbl.BackgroundTransparency = 1
		titleLbl.Font = Enum.Font.FredokaOne
		titleLbl.Text = tip.Title
		titleLbl.TextSize = 17
		titleLbl.TextColor3 = COL_WHITE
		titleLbl.ZIndex = 6
		titleLbl.Parent = cCard
		addTextStroke(titleLbl, 1.8, COL_NAVY_BORDER, 0)
	end

	-- 2. Middle Grid: 8 Clean Visual Keycap Tiles (2-3 Words Only!)
	local keycapGridFrame = Instance.new("Frame")
	keycapGridFrame.Name = "VisualKeycapGrid"
	keycapGridFrame.Size = UDim2.new(1, 0, 0, 174)
	keycapGridFrame.Position = UDim2.fromOffset(0, 164)
	keycapGridFrame.BackgroundTransparency = 1
	keycapGridFrame.ZIndex = 4
	keycapGridFrame.Parent = guidePage

	local keycapGrid = Instance.new("UIGridLayout")
	keycapGrid.CellSize = UDim2.fromOffset(229, 80)
	keycapGrid.CellPadding = UDim2.fromOffset(10, 10)
	keycapGrid.SortOrder = Enum.SortOrder.LayoutOrder
	keycapGrid.Parent = keycapGridFrame

	type KeycapSpec = {
		order: number,
		keycap: string,
		action: string,
		openModal: string?,
		switchToTab: TabId?,
		toggleCarFoot: boolean?,
	}

	local KEYCAP_CARDS: { KeycapSpec } = {
		{ order = 1, keycap = "W A S D", action = "MOVE & DRIVE" },
		{ order = 2, keycap = "LMB / RT", action = "FIRE WEAPON" },
		{ order = 3, keycap = "V", action = "DRIVE / EXIT", toggleCarFoot = true },
		{ order = 4, keycap = "B", action = "OPEN ARMORY", openModal = "Garage" },
		{ order = 5, keycap = "Q / SPACE", action = "DASH & BOOST" },
		{ order = 6, keycap = "M", action = "TACTICAL MAP", openModal = "Map" },
		{ order = 7, keycap = "G", action = "WARDROBE", openModal = "Wardrobe" },
		{ order = 8, keycap = "J", action = "WAVE REWARDS", switchToTab = "Roadmap" },
	}

	for _, spec in ipairs(KEYCAP_CARDS) do
		local interactive = (spec.openModal ~= nil) or (spec.toggleCarFoot == true) or (spec.switchToTab ~= nil)
		local card = Instance.new("TextButton")
		card.Name = "KeycapCard_" .. tostring(spec.order)
		card.LayoutOrder = spec.order
		card.BackgroundColor3 = COL_CARD_SLATE
		card.BorderSizePixel = 0
		card.AutoButtonColor = interactive
		card.Text = ""
		card.ZIndex = 5
		card.Parent = keycapGridFrame
		addCorner(card, 12)
		addBorderStroke(card, COL_NAVY_BORDER, 2.2, 0)

		local keyCapBox = Instance.new("Frame")
		keyCapBox.Size = UDim2.fromOffset(78, 48)
		keyCapBox.Position = UDim2.fromOffset(10, 16)
		keyCapBox.BackgroundColor3 = if interactive then COL_GOLD else COL_STAGE_DARK
		keyCapBox.BorderSizePixel = 0
		keyCapBox.Active = false
		keyCapBox.ZIndex = 6
		keyCapBox.Parent = card
		addCorner(keyCapBox, 10)
		addBorderStroke(keyCapBox, COL_NAVY_BORDER, 2, 0)

		local keyLbl = Instance.new("TextLabel")
		keyLbl.Size = UDim2.new(1, -8, 1, 0)
		keyLbl.Position = UDim2.fromOffset(4, 0)
		keyLbl.BackgroundTransparency = 1
		keyLbl.Font = Enum.Font.FredokaOne
		keyLbl.Text = spec.keycap
		keyLbl.TextSize = 15
		keyLbl.TextScaled = true
		keyLbl.TextColor3 = if interactive then COL_DARK_INK else COL_WHITE
		keyLbl.ZIndex = 7
		keyLbl.Parent = keyCapBox
		if not interactive then
			addTextStroke(keyLbl, 1.4, COL_NAVY_BORDER, 0)
		end

		local keyTc = Instance.new("UITextSizeConstraint")
		keyTc.MinTextSize = 11
		keyTc.MaxTextSize = 16
		keyTc.Parent = keyLbl

		local actionLbl = Instance.new("TextLabel")
		actionLbl.Size = UDim2.new(1, -104, 1, 0)
		actionLbl.Position = UDim2.fromOffset(96, 0)
		actionLbl.BackgroundTransparency = 1
		actionLbl.Font = Enum.Font.FredokaOne
		actionLbl.Text = spec.action
		actionLbl.TextSize = 15
		actionLbl.TextColor3 = COL_WHITE
		actionLbl.TextXAlignment = Enum.TextXAlignment.Left
		actionLbl.TextTruncate = Enum.TextTruncate.AtEnd
		actionLbl.ZIndex = 6
		actionLbl.Parent = card
		addTextStroke(actionLbl, 1.6, COL_NAVY_BORDER, 0)

		if spec.switchToTab then
			local nextTab = spec.switchToTab
			card.Activated:Connect(function()
				switchTab(nextTab)
			end)
		elseif spec.openModal then
			local targetModal = spec.openModal
			card.Activated:Connect(function()
				setHubOpen(false, nil)
				if targetModal == "Garage" then
					localPlayer:SetAttribute("OpenGarageTab", "Weapons")
				end
				localPlayer:SetAttribute("ActiveModal", targetModal)
				if targetModal == "Garage" then
					task.defer(function()
						if localPlayer:GetAttribute("WODModalOpen_Garage") ~= true then
							localPlayer:SetAttribute("ToggleShopUI", not (localPlayer:GetAttribute("ToggleShopUI") == true))
						end
					end)
				end
			end)
		elseif spec.toggleCarFoot then
			card.Activated:Connect(function()
				setHubOpen(false, nil)
				localPlayer:SetAttribute("TriggerToggleVehicleFoot", os.clock())
			end)
		end
	end

	-- 3. Bottom Showcase Dock: Compact Smash Tiers + Big Golden PLAY INTERACTIVE TUTORIAL Button
	local bottomDock = Instance.new("Frame")
	bottomDock.Name = "TutorialActionDock"
	bottomDock.Size = UDim2.new(1, 0, 0, 114)
	bottomDock.Position = UDim2.fromOffset(0, 348)
	bottomDock.BackgroundColor3 = COL_HEADER_WELL
	bottomDock.BorderSizePixel = 0
	bottomDock.ZIndex = 4
	bottomDock.Parent = guidePage
	addCorner(bottomDock, 16)
	addBorderStroke(bottomDock, COL_NAVY_BORDER, 2.5, 0)

	local tierRow = Instance.new("Frame")
	tierRow.Name = "CompactSmashTiers"
	tierRow.Size = UDim2.new(1, -32, 0, 28)
	tierRow.Position = UDim2.fromOffset(16, 10)
	tierRow.BackgroundTransparency = 1
	tierRow.ZIndex = 5
	tierRow.Parent = bottomDock

	local tierLayout = Instance.new("UIListLayout")
	tierLayout.FillDirection = Enum.FillDirection.Horizontal
	tierLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	tierLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	tierLayout.Padding = UDim.new(0, 8)
	tierLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tierLayout.Parent = tierRow

	local tierTag = Instance.new("TextLabel")
	tierTag.LayoutOrder = 0
	tierTag.Size = UDim2.fromOffset(124, 24)
	tierTag.BackgroundTransparency = 1
	tierTag.Font = Enum.Font.FredokaOne
	tierTag.Text = "SMASH TIERS:"
	tierTag.TextSize = 14
	tierTag.TextColor3 = COL_SUBTEXT
	tierTag.TextXAlignment = Enum.TextXAlignment.Right
	tierTag.ZIndex = 5
	tierTag.Parent = tierRow
	addTextStroke(tierTag, 1.4, COL_NAVY_BORDER, 0)

	for t = 1, 6 do
		local chip = Instance.new("Frame")
		chip.Name = "TierChip_" .. tostring(t)
		chip.LayoutOrder = t * 2 - 1
		chip.Size = UDim2.fromOffset(62, 24)
		chip.BackgroundColor3 = if t == 6 then COL_GOLD elseif t >= 4 then COL_STAGE_BLUE else COL_CARD_SLATE
		chip.BorderSizePixel = 0
		chip.ZIndex = 5
		chip.Parent = tierRow
		addCorner(chip, 7)
		addBorderStroke(chip, COL_NAVY_BORDER, 1.8, 0)

		local chipTxt = Instance.new("TextLabel")
		chipTxt.Size = UDim2.fromScale(1, 1)
		chipTxt.BackgroundTransparency = 1
		chipTxt.Font = Enum.Font.FredokaOne
		chipTxt.Text = "T" .. tostring(t)
		chipTxt.TextSize = 13
		chipTxt.TextColor3 = if t == 6 then COL_DARK_INK else COL_WHITE
		chipTxt.ZIndex = 6
		chipTxt.Parent = chip
		if t < 6 then
			addTextStroke(chipTxt, 1.3, COL_NAVY_BORDER, 0)
		end

		if t < 6 then
			local arrowLbl = Instance.new("TextLabel")
			arrowLbl.LayoutOrder = t * 2
			arrowLbl.Size = UDim2.fromOffset(10, 24)
			arrowLbl.BackgroundTransparency = 1
			arrowLbl.Font = Enum.Font.FredokaOne
			arrowLbl.Text = ">"
			arrowLbl.TextSize = 14
			arrowLbl.TextColor3 = COL_GOLD
			arrowLbl.ZIndex = 5
			arrowLbl.Parent = tierRow
		end
	end

	-- Big Golden PLAY INTERACTIVE TUTORIAL Hero Button (modeled after the hero golden CTA in IMG_1949)
	local playTutorialOuter = Instance.new("Frame")
	playTutorialOuter.Name = "PlayInteractiveTutorialOuter"
	playTutorialOuter.AnchorPoint = Vector2.new(0.5, 1)
	playTutorialOuter.Position = UDim2.new(0.5, 0, 1, -10)
	playTutorialOuter.Size = UDim2.fromOffset(520, 62)
	playTutorialOuter.BackgroundColor3 = COL_GOLD
	playTutorialOuter.BorderSizePixel = 0
	playTutorialOuter.ZIndex = 5
	playTutorialOuter.Parent = bottomDock
	addCorner(playTutorialOuter, 14)
	addBorderStroke(playTutorialOuter, COL_NAVY_BORDER, 3, 0)

	local playTutorialBtn = Instance.new("TextButton")
	playTutorialBtn.Name = "PlayInteractiveTutorialButton"
	playTutorialBtn.AnchorPoint = Vector2.new(0.5, 0.5)
	playTutorialBtn.Position = UDim2.fromScale(0.5, 0.5)
	playTutorialBtn.Size = UDim2.new(1, -10, 1, -10)
	playTutorialBtn.BackgroundColor3 = COL_GOLD_LIGHT
	playTutorialBtn.BackgroundTransparency = 0.45
	playTutorialBtn.BorderSizePixel = 0
	playTutorialBtn.AutoButtonColor = false
	playTutorialBtn.Font = Enum.Font.FredokaOne
	playTutorialBtn.Text = "PLAY INTERACTIVE TUTORIAL"
	playTutorialBtn.TextSize = 21
	playTutorialBtn.TextColor3 = COL_WHITE
	playTutorialBtn.ZIndex = 6
	playTutorialBtn.Parent = playTutorialOuter
	addCorner(playTutorialBtn, 10)
	addBorderStroke(playTutorialBtn, COL_GOLD_DARK, 2, 0.18)
	addTextStroke(playTutorialBtn, 2.2, COL_NAVY_BORDER, 0)

	playTutorialBtn.MouseEnter:Connect(function()
		playTutorialOuter.BackgroundColor3 = COL_GOLD_LIGHT
	end)
	playTutorialBtn.MouseLeave:Connect(function()
		playTutorialOuter.BackgroundColor3 = COL_GOLD
	end)

	playTutorialBtn.Activated:Connect(function()
		setHubOpen(false, nil)
		localPlayer:SetAttribute("InteractiveCoachReplayRequested", os.clock())
	end)
end

--------------------------------------------------------------------------------
-- Dynamic Tab Renderers (Milestones, Trophies, Story Arcs)
--------------------------------------------------------------------------------
local function clearDynamicCards(container: Instance)
	for _, ch in ipairs(container:GetChildren()) do
		local obj: any = ch
		if obj:IsA("GuiObject") then
			obj:Destroy()
		end
	end
end

local function createRewardPill(parent: Instance, order: number, text: string, bgColor: Color3, darkText: boolean?)
	local pill = Instance.new("Frame")
	pill.LayoutOrder = order
	pill.AutomaticSize = Enum.AutomaticSize.X
	pill.Size = UDim2.fromOffset(0, 24)
	pill.BackgroundColor3 = bgColor
	pill.BorderSizePixel = 0
	pill.ZIndex = 6
	pill.Parent = parent
	addCorner(pill, 7)
	addBorderStroke(pill, COL_NAVY_BORDER, 1.6, 0)

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 9)
	pad.PaddingRight = UDim.new(0, 9)
	pad.Parent = pill

	local lbl = Instance.new("TextLabel")
	lbl.AutomaticSize = Enum.AutomaticSize.X
	lbl.Size = UDim2.fromOffset(0, 24)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.FredokaOne
	lbl.Text = text
	lbl.TextSize = 12
	lbl.TextColor3 = if darkText then COL_DARK_INK else COL_WHITE
	lbl.ZIndex = 7
	lbl.Parent = pill
	if not darkText then
		addTextStroke(lbl, 1.3, COL_NAVY_BORDER, 0)
	end
end

local function renderRoadmapList()
	clearDynamicCards(roadmapScroll)

	local curLevel = math.max(1, math.floor(tonumber(cachedAwardsData.Level) or tonumber(localPlayer:GetAttribute("Level")) or 1))
	local curXP = math.max(0, math.floor(tonumber(cachedAwardsData.XP) or tonumber(localPlayer:GetAttribute("XP")) or 0))
	local xpReq = math.max(0, math.floor(tonumber(cachedAwardsData.XPForNext) or tonumber(localPlayer:GetAttribute("XPRequired")) or 299))
	local rankTitle = tostring(cachedAwardsData.RankTitle or localPlayer:GetAttribute("CommanderRankTitle") or "Cadet Defender")
	local unclaimedTotal = math.max(0, math.floor(tonumber(cachedAwardsData.UnclaimedCount) or tonumber(localPlayer:GetAttribute("UnclaimedMilestoneCount")) or 0))

	bannerRankLabel.Text = string.format("LV. %d // %s", curLevel, string.upper(rankTitle))

	local nextTitleAttr = tostring(localPlayer:GetAttribute("NextMilestoneTitle") or "")
	local nextPrizeAttr = tostring(localPlayer:GetAttribute("NextMilestonePrizeText") or "")
	if nextTitleAttr ~= "" then
		bannerNextPrizeLabel.Text = string.format("NEXT CRATE: %s  --  %s", nextTitleAttr, nextPrizeAttr)
	else
		bannerNextPrizeLabel.Text = "CLEAR WAVES & DEFEAT ALIENS TO UNLOCK LV.1-100 REWARD CRATES"
	end

	if curLevel >= 100 or xpReq <= 0 then
		xpFill.Size = UDim2.fromScale(1, 1)
		xpValueLabel.Text = "MAX RANK 100 // APEX SAVIOR OF IRONHAVEN"
	else
		local ratio = math.clamp(curXP / math.max(1, xpReq), 0, 1)
		xpFill.Size = UDim2.fromScale(math.max(0.04, ratio), 1)
		xpValueLabel.Text = string.format("%s / %s XP TO LV. %d", formatCommas(curXP), formatCommas(xpReq), curLevel + 1)
	end

	if unclaimedTotal > 0 then
		claimAllBtn.BackgroundColor3 = COL_LIME
		claimAllBtn.TextColor3 = COL_WHITE
		claimAllBtn.Text = string.format("CLAIM ALL (%d)", unclaimedTotal)
		claimAllStroke.Color = COL_NAVY_BORDER
		claimAllTextStroke.Transparency = 0
	else
		claimAllBtn.BackgroundColor3 = COL_STAGE_DARK
		claimAllBtn.TextColor3 = COL_MUTED
		claimAllBtn.Text = "ALL CLAIMED"
		claimAllStroke.Color = COL_NAVY_BORDER
		claimAllTextStroke.Transparency = 0.35
	end

	local milestones = if type(cachedAwardsData.LevelMilestones) == "table" then cachedAwardsData.LevelMilestones else {}
	local roadmapReadyCount = 0

	for idx, m in ipairs(milestones) do
		local tierName = tostring(m.Tier or "Bronze")
		local tierCol = AWARD_TIER_COLORS[tierName] or COL_SUBTEXT
		local canClaim = (m.CanClaim == true)
		local isClaimed = (m.Claimed == true)
		local targetLvl = math.max(2, math.floor(tonumber(m.Level) or 2))
		local hasGear = (type(m.GearName) == "string" and m.GearName ~= "")

		if canClaim then
			roadmapReadyCount += 1
		end

		local card = Instance.new("Frame")
		card.Name = "MilestoneCard_" .. tostring(m.Id or idx)
		card.LayoutOrder = tonumber(m.Order) or idx
		card.Size = UDim2.new(1, 0, 0, 86)
		card.BackgroundColor3 = COL_CARD_SLATE
		card.BorderSizePixel = 0
		card.ZIndex = 5
		card.Parent = roadmapScroll
		addCorner(card, 14)
		addBorderStroke(
			card,
			if canClaim then COL_GOLD elseif isClaimed then COL_LIME else COL_NAVY_BORDER,
			if canClaim then 3.0 else 2.2,
			0
		)

		-- Level Crate Tile
		local lvlBadge = Instance.new("Frame")
		lvlBadge.Size = UDim2.fromOffset(76, 62)
		lvlBadge.Position = UDim2.fromOffset(12, 12)
		lvlBadge.BackgroundColor3 = if canClaim then COL_GOLD else COL_STAGE_DARK
		lvlBadge.BorderSizePixel = 0
		lvlBadge.ZIndex = 6
		lvlBadge.Parent = card
		addCorner(lvlBadge, 11)
		addBorderStroke(lvlBadge, COL_NAVY_BORDER, 2, 0)

		local lvlTop = Instance.new("TextLabel")
		lvlTop.Size = UDim2.new(1, 0, 0, 16)
		lvlTop.Position = UDim2.fromOffset(0, 6)
		lvlTop.BackgroundTransparency = 1
		lvlTop.Font = Enum.Font.GothamBlack
		lvlTop.Text = string.upper(tierName)
		lvlTop.TextSize = 10
		lvlTop.TextColor3 = if canClaim then COL_DARK_INK else tierCol
		lvlTop.ZIndex = 7
		lvlTop.Parent = lvlBadge

		local lvlNum = Instance.new("TextLabel")
		lvlNum.Size = UDim2.new(1, 0, 0, 28)
		lvlNum.Position = UDim2.fromOffset(0, 24)
		lvlNum.BackgroundTransparency = 1
		lvlNum.Font = Enum.Font.FredokaOne
		lvlNum.Text = "LV." .. tostring(targetLvl)
		lvlNum.TextSize = 19
		lvlNum.TextColor3 = if canClaim then COL_DARK_INK else COL_WHITE
		lvlNum.ZIndex = 7
		lvlNum.Parent = lvlBadge
		if not canClaim then
			addTextStroke(lvlNum, 1.5, COL_NAVY_BORDER, 0)
		end

		-- Title + Reward Pills + Progress Bar
		local titleLbl = Instance.new("TextLabel")
		titleLbl.Size = UDim2.new(1, -264, 0, 22)
		titleLbl.Position = UDim2.fromOffset(100, 8)
		titleLbl.BackgroundTransparency = 1
		titleLbl.Font = Enum.Font.FredokaOne
		titleLbl.Text = tostring(m.Title or ("LV." .. tostring(targetLvl) .. " CRATE"))
		titleLbl.TextSize = 16
		titleLbl.TextColor3 = COL_WHITE
		titleLbl.TextXAlignment = Enum.TextXAlignment.Left
		titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		titleLbl.ZIndex = 6
		titleLbl.Parent = card
		addTextStroke(titleLbl, 1.6, COL_NAVY_BORDER, 0)

		local pillsRow = Instance.new("Frame")
		pillsRow.Size = UDim2.new(1, -264, 0, 26)
		pillsRow.Position = UDim2.fromOffset(100, 33)
		pillsRow.BackgroundTransparency = 1
		pillsRow.ZIndex = 6
		pillsRow.Parent = card

		local pillsLayout = Instance.new("UIListLayout")
		pillsLayout.FillDirection = Enum.FillDirection.Horizontal
		pillsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		pillsLayout.Padding = UDim.new(0, 7)
		pillsLayout.SortOrder = Enum.SortOrder.LayoutOrder
		pillsLayout.Parent = pillsRow

		if hasGear then
			local kindTag = tostring(m.GearKind or "GEAR")
			local prefix = if kindTag == "ArmorVest"
				then "VEST: "
				elseif kindTag == "Weapon" then "WEAPON: "
				elseif kindTag == "Vehicle" then "VEHICLE: "
				else "GEAR: "
			createRewardPill(pillsRow, 1, prefix .. tostring(m.GearName), COL_GOLD, true)
		end
		createRewardPill(pillsRow, 2, "+$" .. formatCommas(tonumber(m.CashReward) or 0), COL_STAGE_DARK, false)
		createRewardPill(pillsRow, 3, "+" .. tostring(tonumber(m.CoreReward) or 0) .. " CORES", COL_STAGE_DARK, false)

		local pTrack = Instance.new("Frame")
		pTrack.Size = UDim2.new(1, -274, 0, 10)
		pTrack.Position = UDim2.fromOffset(100, 65)
		pTrack.BackgroundColor3 = COL_TRACK_NAVY
		pTrack.BorderSizePixel = 0
		pTrack.ZIndex = 6
		pTrack.Parent = card
		addCorner(pTrack, 5)
		addBorderStroke(pTrack, COL_NAVY_BORDER, 1.4, 0)

		local prog = math.clamp(tonumber(m.Progress) or (curLevel / targetLvl), 0, 1)
		local pFill = Instance.new("Frame")
		pFill.Size = UDim2.fromScale(if prog > 0 then math.max(0.04, prog) else 0, 1)
		pFill.BackgroundColor3 = if isClaimed then COL_LIME else COL_GOLD
		pFill.BorderSizePixel = 0
		pFill.ZIndex = 7
		pFill.Parent = pTrack
		addCorner(pFill, 5)

		-- Vibrant Lime-Green CLAIM Button
		local actionBtn = Instance.new("TextButton")
		actionBtn.Name = "ClaimActionButton"
		actionBtn.AnchorPoint = Vector2.new(1, 0.5)
		actionBtn.Position = UDim2.new(1, -12, 0.5, 0)
		actionBtn.Size = UDim2.fromOffset(144, 48)
		actionBtn.BorderSizePixel = 0
		actionBtn.Font = Enum.Font.FredokaOne
		actionBtn.TextSize = 16
		actionBtn.AutoButtonColor = canClaim
		actionBtn.ZIndex = 6
		actionBtn.Parent = card
		addCorner(actionBtn, 11)
		addBorderStroke(actionBtn, COL_NAVY_BORDER, 2.2, 0)

		if canClaim then
			actionBtn.BackgroundColor3 = COL_LIME
			actionBtn.TextColor3 = COL_WHITE
			actionBtn.Text = "CLAIM"
			addTextStroke(actionBtn, 1.8, COL_NAVY_BORDER, 0)
			local milestoneId = tostring(m.Id)
			actionBtn.Activated:Connect(function()
				invokeClaimPrize("LevelMilestone", milestoneId)
			end)
			actionBtn.MouseEnter:Connect(function()
				actionBtn.BackgroundColor3 = COL_LIME_HOVER
			end)
			actionBtn.MouseLeave:Connect(function()
				actionBtn.BackgroundColor3 = COL_LIME
			end)
		elseif isClaimed then
			actionBtn.BackgroundColor3 = COL_CLAIMED_BG
			actionBtn.TextColor3 = COL_LIME
			actionBtn.Text = "CLAIMED"
			addTextStroke(actionBtn, 1.5, COL_NAVY_BORDER, 0)
		else
			actionBtn.BackgroundColor3 = COL_STAGE_DARK
			actionBtn.TextColor3 = COL_SUBTEXT
			actionBtn.Text = string.format("LV. %d / %d", math.min(curLevel, targetLvl), targetLvl)
			addTextStroke(actionBtn, 1.4, COL_NAVY_BORDER, 0)
		end
	end

	local rw = tabWidgets.Roadmap
	rw.BadgeFrame.Visible = (roadmapReadyCount > 0)
	rw.BadgeLabel.Text = tostring(roadmapReadyCount)
end

renderTrophiesList = function()
	clearDynamicCards(trophiesScroll)

	for key, fb in pairs(filterButtons) do
		local active = (key == currentTrophyFilter)
		fb.Button.BackgroundColor3 = if active then COL_GOLD else COL_CARD_SLATE
		fb.Stroke.Color = COL_NAVY_BORDER
		fb.Stroke.Thickness = if active then 2.4 else 1.8
		fb.Button.TextColor3 = if active then COL_DARK_INK else COL_WHITE
		fb.TextStroke.Transparency = if active then 1 else 0
	end

	local activeFilterEntry = filterButtons[currentTrophyFilter]
	local requiredCategory = if activeFilterEntry then activeFilterEntry.Match else "ALL"

	local achievements = if type(cachedAwardsData.Achievements) == "table" then cachedAwardsData.Achievements else {}
	local trophyReadyTotal = 0

	for idx, ach in ipairs(achievements) do
		local canClaim = (ach.CanClaim == true)
		local isClaimed = (ach.Claimed == true)
		if canClaim then
			trophyReadyTotal += 1
		end

		local catKey = tostring(ach.Category or "")
		if requiredCategory == "ALL" or catKey == requiredCategory then
			local tierName = tostring(ach.Tier or "Bronze")
			local tierCol = AWARD_TIER_COLORS[tierName] or COL_SUBTEXT
			local curVal = math.max(0, math.floor(tonumber(ach.Current) or 0))
			local goalVal = math.max(1, math.floor(tonumber(ach.Goal) or 1))
			local prog = math.clamp(curVal / goalVal, 0, 1)

			local card = Instance.new("Frame")
			card.Name = "TrophyCard_" .. tostring(ach.Id or idx)
			card.LayoutOrder = tonumber(ach.Order) or idx
			card.BackgroundColor3 = COL_CARD_SLATE
			card.BorderSizePixel = 0
			card.ZIndex = 5
			card.Parent = trophiesScroll
			addCorner(card, 14)
			addBorderStroke(
				card,
				if canClaim then COL_GOLD elseif isClaimed then COL_LIME else COL_NAVY_BORDER,
				if canClaim then 2.8 else 2.2,
				0
			)

			-- Medal Emblem Tile
			local medalOuter = Instance.new("Frame")
			medalOuter.Size = UDim2.fromOffset(58, 82)
			medalOuter.Position = UDim2.fromOffset(12, 13)
			medalOuter.BackgroundColor3 = COL_STAGE_DARK
			medalOuter.BorderSizePixel = 0
			medalOuter.ZIndex = 6
			medalOuter.Parent = card
			addCorner(medalOuter, 10)
			addBorderStroke(medalOuter, COL_NAVY_BORDER, 2, 0)

			local diamond = Instance.new("Frame")
			diamond.AnchorPoint = Vector2.new(0.5, 0.5)
			diamond.Position = UDim2.new(0.5, 0, 0, 30)
			diamond.Size = UDim2.fromOffset(26, 26)
			diamond.Rotation = 45
			diamond.BackgroundColor3 = tierCol
			diamond.BackgroundTransparency = if (canClaim or isClaimed) then 0 else 0.32
			diamond.BorderSizePixel = 0
			diamond.ZIndex = 7
			diamond.Parent = medalOuter
			addCorner(diamond, 5)
			addBorderStroke(diamond, COL_NAVY_BORDER, 1.8, 0)

			local innerCore = Instance.new("Frame")
			innerCore.AnchorPoint = Vector2.new(0.5, 0.5)
			innerCore.Position = UDim2.fromScale(0.5, 0.5)
			innerCore.Size = UDim2.fromOffset(10, 10)
			innerCore.BackgroundColor3 = COL_WHITE
			innerCore.BorderSizePixel = 0
			innerCore.ZIndex = 8
			innerCore.Parent = diamond
			addCorner(innerCore, 2)

			local tierTag = Instance.new("TextLabel")
			tierTag.Size = UDim2.new(1, -4, 0, 16)
			tierTag.Position = UDim2.fromOffset(2, 60)
			tierTag.BackgroundTransparency = 1
			tierTag.Font = Enum.Font.GothamBlack
			tierTag.Text = string.upper(tierName)
			tierTag.TextSize = 10
			tierTag.TextColor3 = tierCol
			tierTag.ZIndex = 7
			tierTag.Parent = medalOuter

			-- Trophy Info
			local titleLbl = Instance.new("TextLabel")
			titleLbl.Size = UDim2.new(1, -206, 0, 22)
			titleLbl.Position = UDim2.fromOffset(80, 9)
			titleLbl.BackgroundTransparency = 1
			titleLbl.Font = Enum.Font.FredokaOne
			titleLbl.Text = tostring(ach.Title or "Trophy")
			titleLbl.TextSize = 15
			titleLbl.TextColor3 = COL_WHITE
			titleLbl.TextXAlignment = Enum.TextXAlignment.Left
			titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
			titleLbl.ZIndex = 6
			titleLbl.Parent = card
			addTextStroke(titleLbl, 1.5, COL_NAVY_BORDER, 0)

			local descLbl = Instance.new("TextLabel")
			descLbl.Size = UDim2.new(1, -206, 0, 18)
			descLbl.Position = UDim2.fromOffset(80, 31)
			descLbl.BackgroundTransparency = 1
			descLbl.Font = Enum.Font.GothamBold
			descLbl.Text = tostring(ach.Description or "")
			descLbl.TextSize = 11
			descLbl.TextColor3 = COL_SUBTEXT
			descLbl.TextXAlignment = Enum.TextXAlignment.Left
			descLbl.TextTruncate = Enum.TextTruncate.AtEnd
			descLbl.ZIndex = 6
			descLbl.Parent = card

			local rewardLbl = Instance.new("TextLabel")
			rewardLbl.Size = UDim2.new(1, -206, 0, 18)
			rewardLbl.Position = UDim2.fromOffset(80, 51)
			rewardLbl.BackgroundTransparency = 1
			rewardLbl.Font = Enum.Font.FredokaOne
			rewardLbl.Text = string.format(
				"+$%s CASH  |  +%d CORES",
				formatCommas(tonumber(ach.CashReward) or 0),
				tonumber(ach.CoreReward) or 0
			)
			rewardLbl.TextSize = 12
			rewardLbl.TextColor3 = COL_GOLD_LIGHT
			rewardLbl.TextXAlignment = Enum.TextXAlignment.Left
			rewardLbl.ZIndex = 6
			rewardLbl.Parent = card
			addTextStroke(rewardLbl, 1.3, COL_NAVY_BORDER, 0)

			local pTrack = Instance.new("Frame")
			pTrack.Size = UDim2.new(1, -210, 0, 16)
			pTrack.Position = UDim2.fromOffset(80, 76)
			pTrack.BackgroundColor3 = COL_TRACK_NAVY
			pTrack.BorderSizePixel = 0
			pTrack.ZIndex = 6
			pTrack.Parent = card
			addCorner(pTrack, 6)
			addBorderStroke(pTrack, COL_NAVY_BORDER, 1.6, 0)

			local pFill = Instance.new("Frame")
			pFill.Size = UDim2.fromScale(if prog > 0 then math.max(0.06, prog) else 0, 1)
			pFill.BackgroundColor3 = if isClaimed then COL_LIME else COL_GOLD
			pFill.BorderSizePixel = 0
			pFill.ZIndex = 7
			pFill.Parent = pTrack
			addCorner(pFill, 6)

			local pTxt = Instance.new("TextLabel")
			pTxt.Size = UDim2.fromScale(1, 1)
			pTxt.BackgroundTransparency = 1
			pTxt.Font = Enum.Font.FredokaOne
			pTxt.Text = string.format("%s / %s", formatCommas(math.min(curVal, goalVal)), formatCommas(goalVal))
			pTxt.TextSize = 11
			pTxt.TextColor3 = COL_WHITE
			pTxt.ZIndex = 8
			pTxt.Parent = pTrack
			addTextStroke(pTxt, 1.3, COL_NAVY_BORDER, 0)

			-- Vibrant Lime-Green CLAIM Button
			local claimBtn = Instance.new("TextButton")
			claimBtn.AnchorPoint = Vector2.new(1, 0.5)
			claimBtn.Position = UDim2.new(1, -10, 0.5, 0)
			claimBtn.Size = UDim2.fromOffset(108, 44)
			claimBtn.BorderSizePixel = 0
			claimBtn.Font = Enum.Font.FredokaOne
			claimBtn.TextSize = 14
			claimBtn.AutoButtonColor = canClaim
			claimBtn.ZIndex = 6
			claimBtn.Parent = card
			addCorner(claimBtn, 10)
			addBorderStroke(claimBtn, COL_NAVY_BORDER, 2.2, 0)

			if canClaim then
				claimBtn.BackgroundColor3 = COL_LIME
				claimBtn.TextColor3 = COL_WHITE
				claimBtn.Text = "CLAIM"
				addTextStroke(claimBtn, 1.6, COL_NAVY_BORDER, 0)
				local achId = tostring(ach.Id)
				claimBtn.Activated:Connect(function()
					invokeClaimPrize("Achievement", achId)
				end)
			elseif isClaimed then
				claimBtn.BackgroundColor3 = COL_CLAIMED_BG
				claimBtn.TextColor3 = COL_LIME
				claimBtn.Text = "CLAIMED"
				addTextStroke(claimBtn, 1.4, COL_NAVY_BORDER, 0)
			else
				claimBtn.BackgroundColor3 = COL_STAGE_DARK
				claimBtn.TextColor3 = COL_SUBTEXT
				claimBtn.Text = string.format("%d%%", math.floor(prog * 100))
				addTextStroke(claimBtn, 1.3, COL_NAVY_BORDER, 0)
			end
		end
	end

	local tw = tabWidgets.Trophies
	tw.BadgeFrame.Visible = (trophyReadyTotal > 0)
	tw.BadgeLabel.Text = tostring(trophyReadyTotal)
end

local function renderChroniclesList()
	clearDynamicCards(chroniclesScroll)

	local arcs = if type(cachedAwardsData.SideStories) == "table" and #cachedAwardsData.SideStories > 0
		then cachedAwardsData.SideStories
		else buildFallbackSideStories()
	local activeArcId = tostring(cachedAwardsData.ActiveSideStoryArc or localPlayer:GetAttribute("ActiveSideStoryArc") or "VanceXenoLab")

	for idx, arc in ipairs(arcs) do
		local arcId = tostring(arc.Id or ("Arc_" .. tostring(idx)))
		local isSelected = (arcId == activeArcId) or (arc.IsActiveArc == true)
		local isCompleted = (arc.Completed == true) or (arc.BonusActive == true)
		local silColor = if isCompleted then COL_LIME elseif isSelected then COL_GOLD else COL_SKY_CYAN

		local card = Instance.new("Frame")
		card.Name = "StoryArcCard_" .. arcId
		card.LayoutOrder = tonumber(arc.Order) or idx
		card.Size = UDim2.new(1, 0, 0, 152)
		card.BackgroundColor3 = COL_CARD_SLATE
		card.BorderSizePixel = 0
		card.ZIndex = 5
		card.Parent = chroniclesScroll
		addCorner(card, 14)
		addBorderStroke(
			card,
			if isSelected then COL_GOLD elseif isCompleted then COL_LIME else COL_NAVY_BORDER,
			if isSelected then 3.0 else 2.2,
			0
		)

		-- NPC Portrait & Callsign Tile
		local portraitBox = Instance.new("Frame")
		portraitBox.Size = UDim2.fromOffset(132, 128)
		portraitBox.Position = UDim2.fromOffset(12, 12)
		portraitBox.BackgroundColor3 = COL_STAGE_DARK
		portraitBox.BorderSizePixel = 0
		portraitBox.ZIndex = 6
		portraitBox.Parent = card
		addCorner(portraitBox, 11)
		addBorderStroke(portraitBox, COL_NAVY_BORDER, 2, 0)

		local headIcon = Instance.new("Frame")
		headIcon.AnchorPoint = Vector2.new(0.5, 0)
		headIcon.Position = UDim2.new(0.5, 0, 0, 14)
		headIcon.Size = UDim2.fromOffset(24, 24)
		headIcon.BackgroundColor3 = silColor
		headIcon.BorderSizePixel = 0
		headIcon.ZIndex = 7
		headIcon.Parent = portraitBox
		addCorner(headIcon, 12)
		addBorderStroke(headIcon, COL_NAVY_BORDER, 1.5, 0)

		local visor = Instance.new("Frame")
		visor.AnchorPoint = Vector2.new(0.5, 0.5)
		visor.Position = UDim2.new(0.5, 0, 0.45, 0)
		visor.Size = UDim2.fromOffset(14, 5)
		visor.BackgroundColor3 = COL_TRACK_NAVY
		visor.BorderSizePixel = 0
		visor.ZIndex = 8
		visor.Parent = headIcon
		addCorner(visor, 2)

		local shouldersIcon = Instance.new("Frame")
		shouldersIcon.AnchorPoint = Vector2.new(0.5, 0)
		shouldersIcon.Position = UDim2.new(0.5, 0, 0, 42)
		shouldersIcon.Size = UDim2.fromOffset(46, 20)
		shouldersIcon.BackgroundColor3 = silColor
		shouldersIcon.BackgroundTransparency = 0.15
		shouldersIcon.BorderSizePixel = 0
		shouldersIcon.ZIndex = 7
		shouldersIcon.Parent = portraitBox
		addCorner(shouldersIcon, 8)

		local callsignLbl = Instance.new("TextLabel")
		callsignLbl.Size = UDim2.new(1, -10, 0, 28)
		callsignLbl.Position = UDim2.fromOffset(5, 68)
		callsignLbl.BackgroundTransparency = 1
		callsignLbl.Font = Enum.Font.GothamBlack
		callsignLbl.Text = tostring(arc.Callsign or arcId)
		callsignLbl.TextSize = 10
		callsignLbl.TextWrapped = true
		callsignLbl.TextColor3 = if isSelected then COL_GOLD else COL_WHITE
		callsignLbl.ZIndex = 7
		callsignLbl.Parent = portraitBox

		local roleLbl = Instance.new("TextLabel")
		roleLbl.Size = UDim2.new(1, -10, 0, 18)
		roleLbl.Position = UDim2.fromOffset(5, 102)
		roleLbl.BackgroundTransparency = 1
		roleLbl.Font = Enum.Font.GothamBold
		roleLbl.Text = tostring(arc.NPCRole or "")
		roleLbl.TextSize = 9
		roleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		roleLbl.TextColor3 = COL_SUBTEXT
		roleLbl.ZIndex = 7
		roleLbl.Parent = portraitBox

		-- Arc Header + Passive Bonus Badge + Active/Select Button
		local arcTitleLbl = Instance.new("TextLabel")
		arcTitleLbl.Size = UDim2.new(0, 340, 0, 24)
		arcTitleLbl.Position = UDim2.fromOffset(156, 9)
		arcTitleLbl.BackgroundTransparency = 1
		arcTitleLbl.Font = Enum.Font.FredokaOne
		arcTitleLbl.Text = tostring(arc.Title or arcId)
		arcTitleLbl.TextSize = 17
		arcTitleLbl.TextColor3 = COL_WHITE
		arcTitleLbl.TextXAlignment = Enum.TextXAlignment.Left
		arcTitleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		arcTitleLbl.ZIndex = 6
		arcTitleLbl.Parent = card
		addTextStroke(arcTitleLbl, 1.6, COL_NAVY_BORDER, 0)

		local bonusBadge = Instance.new("Frame")
		bonusBadge.Size = UDim2.new(1, -352, 0, 24)
		bonusBadge.Position = UDim2.fromOffset(156, 35)
		bonusBadge.BackgroundColor3 = COL_STAGE_DARK
		bonusBadge.BorderSizePixel = 0
		bonusBadge.ZIndex = 6
		bonusBadge.Parent = card
		addCorner(bonusBadge, 7)
		addBorderStroke(bonusBadge, COL_NAVY_BORDER, 1.6, 0)

		local bonusLbl = Instance.new("TextLabel")
		bonusLbl.Size = UDim2.new(1, -14, 1, 0)
		bonusLbl.Position = UDim2.fromOffset(8, 0)
		bonusLbl.BackgroundTransparency = 1
		bonusLbl.Font = Enum.Font.GothamBold
		local statusPrefix = if isCompleted then "ACTIVE BONUS: " else "CH.4 BONUS: "
		bonusLbl.Text = statusPrefix .. tostring(arc.PassiveBonusText or "")
		bonusLbl.TextSize = 11
		bonusLbl.TextColor3 = if isCompleted then COL_LIME else COL_GOLD_LIGHT
		bonusLbl.TextXAlignment = Enum.TextXAlignment.Left
		bonusLbl.TextTruncate = Enum.TextTruncate.AtEnd
		bonusLbl.ZIndex = 7
		bonusLbl.Parent = bonusBadge

		local selectArcBtn = Instance.new("TextButton")
		selectArcBtn.Name = "SelectStoryArcButton"
		selectArcBtn.AnchorPoint = Vector2.new(1, 0)
		selectArcBtn.Position = UDim2.new(1, -12, 0, 12)
		selectArcBtn.Size = UDim2.fromOffset(176, 42)
		selectArcBtn.BorderSizePixel = 0
		selectArcBtn.Font = Enum.Font.FredokaOne
		selectArcBtn.TextSize = 14
		selectArcBtn.ZIndex = 6
		selectArcBtn.Parent = card
		addCorner(selectArcBtn, 10)
		addBorderStroke(selectArcBtn, COL_NAVY_BORDER, 2.2, 0)

		if isSelected then
			selectArcBtn.BackgroundColor3 = COL_GOLD
			selectArcBtn.TextColor3 = COL_DARK_INK
			selectArcBtn.Text = "ACTIVE ARC"
			selectArcBtn.AutoButtonColor = false
		else
			selectArcBtn.BackgroundColor3 = COL_LIME
			selectArcBtn.TextColor3 = COL_WHITE
			selectArcBtn.Text = "TRACK ARC"
			selectArcBtn.AutoButtonColor = true
			addTextStroke(selectArcBtn, 1.5, COL_NAVY_BORDER, 0)
			selectArcBtn.Activated:Connect(function()
				cachedAwardsData.ActiveSideStoryArc = arcId
				for _, a in ipairs(arcs) do
					a.IsActiveArc = (tostring(a.Id) == arcId)
				end
				SelectSideStoryArcRemote:FireServer(arcId)
				renderChroniclesList()
			end)
		end

		-- 4 Sequential Chapter Nodes (Ch.1 -> Ch.4)
		local chaptersRow = Instance.new("Frame")
		chaptersRow.Name = "ChaptersRow"
		chaptersRow.Size = UDim2.new(1, -168, 0, 74)
		chaptersRow.Position = UDim2.fromOffset(156, 66)
		chaptersRow.BackgroundTransparency = 1
		chaptersRow.ZIndex = 6
		chaptersRow.Parent = card

		local chLayout = Instance.new("UIListLayout")
		chLayout.FillDirection = Enum.FillDirection.Horizontal
		chLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		chLayout.Padding = UDim.new(0, 6)
		chLayout.SortOrder = Enum.SortOrder.LayoutOrder
		chLayout.Parent = chaptersRow

		local chapters = if type(arc.Chapters) == "table" then arc.Chapters else {}
		for chIdx = 1, math.min(4, #chapters) do
			local ch = chapters[chIdx]
			local chStatus = tostring(ch.Status or "Locked")
			local chCol = if chStatus == "Cleared"
				then COL_LIME
				elseif chStatus == "Active" then COL_GOLD
				else COL_MUTED
			local chBorderCol = if chStatus == "Cleared"
				then COL_LIME
				elseif chStatus == "Active" then COL_GOLD
				else COL_NAVY_BORDER

			local chNode = Instance.new("Frame")
			chNode.Name = "Chapter_" .. tostring(chIdx)
			chNode.LayoutOrder = chIdx * 2 - 1
			chNode.Size = UDim2.fromOffset(176, 72)
			chNode.BackgroundColor3 = COL_STAGE_DARK
			chNode.BorderSizePixel = 0
			chNode.ZIndex = 7
			chNode.Parent = chaptersRow
			addCorner(chNode, 9)
			addBorderStroke(chNode, chBorderCol, if chStatus == "Locked" then 1.6 else 2.2, 0)

			local chTag = Instance.new("TextLabel")
			chTag.Size = UDim2.new(1, -12, 0, 15)
			chTag.Position = UDim2.fromOffset(6, 5)
			chTag.BackgroundTransparency = 1
			chTag.Font = Enum.Font.GothamBlack
			local stText = if chStatus == "Cleared"
				then "CLEARED"
				elseif chStatus == "Active" then "ACTIVE"
				else "LOCKED"
			chTag.Text = string.format("CH.%d // %s", chIdx, stText)
			chTag.TextSize = 10
			chTag.TextColor3 = chCol
			chTag.TextXAlignment = Enum.TextXAlignment.Left
			chTag.TextTruncate = Enum.TextTruncate.AtEnd
			chTag.ZIndex = 8
			chTag.Parent = chNode

			local chTitle = Instance.new("TextLabel")
			chTitle.Size = UDim2.new(1, -12, 0, 17)
			chTitle.Position = UDim2.fromOffset(6, 21)
			chTitle.BackgroundTransparency = 1
			chTitle.Font = Enum.Font.GothamBold
			chTitle.Text = tostring(ch.Title or ("Chapter " .. tostring(chIdx)))
			chTitle.TextSize = 11
			chTitle.TextColor3 = COL_WHITE
			chTitle.TextXAlignment = Enum.TextXAlignment.Left
			chTitle.TextTruncate = Enum.TextTruncate.AtEnd
			chTitle.ZIndex = 8
			chTitle.Parent = chNode

			local chObj = Instance.new("TextLabel")
			chObj.Size = UDim2.new(1, -12, 0, 28)
			chObj.Position = UDim2.fromOffset(6, 39)
			chObj.BackgroundTransparency = 1
			chObj.Font = Enum.Font.GothamMedium
			chObj.Text = tostring(ch.Objective or "")
			chObj.TextSize = 10
			chObj.TextWrapped = true
			chObj.TextColor3 = COL_SUBTEXT
			chObj.TextXAlignment = Enum.TextXAlignment.Left
			chObj.TextYAlignment = Enum.TextYAlignment.Top
			chObj.ZIndex = 8
			chObj.Parent = chNode

			if chIdx < 4 then
				local linkLbl = Instance.new("TextLabel")
				linkLbl.LayoutOrder = chIdx * 2
				linkLbl.Size = UDim2.fromOffset(8, 72)
				linkLbl.BackgroundTransparency = 1
				linkLbl.Font = Enum.Font.FredokaOne
				linkLbl.Text = ">"
				linkLbl.TextSize = 13
				linkLbl.TextColor3 = COL_GOLD
				linkLbl.ZIndex = 7
				linkLbl.Parent = chaptersRow
			end
		end
	end
end

local function refreshHeaderWalletPills()
	local lvl = math.max(1, math.floor(tonumber(localPlayer:GetAttribute("Level")) or tonumber(cachedAwardsData.Level) or 1))
	local rank = tostring(localPlayer:GetAttribute("CommanderRankTitle") or localPlayer:GetAttribute("RankTitle") or cachedAwardsData.RankTitle or "Cadet Defender")
	local cash = math.max(0, math.floor(tonumber(localPlayer:GetAttribute("Cash")) or tonumber(cachedAwardsData.Cash) or 0))
	local cores = math.max(0, math.floor(tonumber(localPlayer:GetAttribute("AlienCores")) or tonumber(cachedAwardsData.AlienCores) or 0))

	headerRankPillLbl.Text = string.format("LV.%d %s", lvl, string.upper(rank))
	headerCashPillLbl.Text = "$" .. formatCommas(cash)
	headerCorePillLbl.Text = formatCommas(cores) .. " CORES"
end

local function renderAllTabs()
	refreshHeaderWalletPills()
	renderRoadmapList()
	renderTrophiesList()
	renderChroniclesList()
end

fetchAndRenderAwards = function()
	if isFetchingServerData then
		return
	end
	isFetchingServerData = true
	task.spawn(function()
		local ok, payload = pcall(function()
			return GetMilestonesAndAwardsRemote:InvokeServer()
		end)
		isFetchingServerData = false
		if ok and type(payload) == "table" then
			cachedAwardsData = payload
			renderAllTabs()
		else
			renderAllTabs()
		end
	end)
end

--------------------------------------------------------------------------------
-- Fallback Compact Award Toast (Suppressed When GameHUD Toast Is Present)
--------------------------------------------------------------------------------
local toastHost = Instance.new("Frame")
toastHost.Name = "AwardToastOverlay"
toastHost.AnchorPoint = Vector2.new(0, 0)
toastHost.Position = UDim2.fromOffset(14, 120)
toastHost.Size = UDim2.fromOffset(244, 56)
toastHost.BackgroundTransparency = 1
toastHost.Active = false
toastHost.Parent = screenGui

local toastCard = Instance.new("TextButton")
toastCard.Name = "AwardUnlockedToastCard"
toastCard.Position = UDim2.fromOffset(-270, 0)
toastCard.Size = UDim2.fromScale(1, 1)
toastCard.BackgroundColor3 = COL_MODAL_SLATE
toastCard.BackgroundTransparency = 0.02
toastCard.BorderSizePixel = 0
toastCard.AutoButtonColor = true
toastCard.Text = ""
toastCard.Visible = false
toastCard.Parent = toastHost
addCorner(toastCard, 12)
local toastStroke = addBorderStroke(toastCard, COL_NAVY_BORDER, 2.5, 0)

local toastHeaderLbl = Instance.new("TextLabel")
toastHeaderLbl.Size = UDim2.new(1, -24, 0, 16)
toastHeaderLbl.Position = UDim2.fromOffset(12, 8)
toastHeaderLbl.BackgroundTransparency = 1
toastHeaderLbl.Font = Enum.Font.FredokaOne
toastHeaderLbl.Text = "REWARD READY [J]"
toastHeaderLbl.TextSize = 11
toastHeaderLbl.TextColor3 = COL_GOLD
toastHeaderLbl.TextXAlignment = Enum.TextXAlignment.Left
toastHeaderLbl.TextTruncate = Enum.TextTruncate.AtEnd
toastHeaderLbl.Parent = toastCard
addTextStroke(toastHeaderLbl, 1.3, COL_NAVY_BORDER, 0)

local toastTitleLbl = Instance.new("TextLabel")
toastTitleLbl.Size = UDim2.new(1, -24, 0, 22)
toastTitleLbl.Position = UDim2.fromOffset(12, 26)
toastTitleLbl.BackgroundTransparency = 1
toastTitleLbl.Font = Enum.Font.FredokaOne
toastTitleLbl.Text = "LV.5 RECON CRATE"
toastTitleLbl.TextSize = 14
toastTitleLbl.TextColor3 = COL_WHITE
toastTitleLbl.TextXAlignment = Enum.TextXAlignment.Left
toastTitleLbl.TextTruncate = Enum.TextTruncate.AtEnd
toastTitleLbl.Parent = toastCard
addTextStroke(toastTitleLbl, 1.5, COL_NAVY_BORDER, 0)

local toastQueue: { { [string]: any } } = {}
local toastAnimating = false
local activeToastTargetTab: TabId = "Roadmap"

toastCard.Activated:Connect(function()
	toastCard.Visible = false
	setHubOpen(true, activeToastTargetTab)
end)

local function playNextToast()
	if toastAnimating or #toastQueue == 0 then
		return
	end
	if playerGui:FindFirstChild("WorldOfDestructionHUD") ~= nil then
		table.clear(toastQueue)
		return
	end
	toastAnimating = true
	local item = table.remove(toastQueue, 1) :: { [string]: any }

	local kind = tostring(item.Kind or "Achievement")
	activeToastTargetTab = if kind == "LevelMilestone" then "Roadmap" else "Trophies"

	toastStroke.Color = COL_GOLD
	toastHeaderLbl.Text = if kind == "LevelMilestone" then "MILESTONE READY [J]" else "TROPHY UNLOCKED [J]"
	toastTitleLbl.Text = tostring(item.Title or "Commander Reward")

	toastCard.Position = UDim2.fromOffset(-270, 0)
	toastCard.Visible = true

	local slideIn = TweenService:Create(
		toastCard,
		TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		{ Position = UDim2.fromOffset(0, 0) }
	)
	slideIn:Play()

	task.delay(2.4, function()
		if toastCard.Visible then
			local slideOut = TweenService:Create(
				toastCard,
				TweenInfo.new(0.20, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
				{ Position = UDim2.fromOffset(-270, 0) }
			)
			slideOut:Play()
			slideOut.Completed:Wait()
			toastCard.Visible = false
		end
		toastAnimating = false
		if #toastQueue > 0 then
			playNextToast()
		end
	end)
end

--------------------------------------------------------------------------------
-- Clean Slate-Blue NPC Radio Briefing Card (Player Attribute Driven)
--------------------------------------------------------------------------------
do
	local NPC_CARD_REST_POS = UDim2.new(0.5, 0, 1, -84)
	local NPC_CARD_HIDDEN_POS = UDim2.new(0.5, 0, 1, 24)
	local NPC_DIALOGUE_DURATION_SEC = 4.2

	local npcCard = Instance.new("Frame")
	npcCard.Name = "NPCDialogueRadioCard"
	npcCard.AnchorPoint = Vector2.new(0.5, 1)
	npcCard.Position = NPC_CARD_HIDDEN_POS
	npcCard.Size = UDim2.fromOffset(480, 90)
	npcCard.BackgroundColor3 = COL_MODAL_SLATE
	npcCard.BackgroundTransparency = 0.02
	npcCard.BorderSizePixel = 0
	npcCard.Active = true
	npcCard.Visible = false
	npcCard.ZIndex = 18
	npcCard.Parent = screenGui
	addCorner(npcCard, 14)
	local npcCardStroke = addBorderStroke(npcCard, COL_NAVY_BORDER, 2.8, 0)

	local avatarBox = Instance.new("Frame")
	avatarBox.Name = "NPCPortraitBox"
	avatarBox.Size = UDim2.fromOffset(54, 66)
	avatarBox.Position = UDim2.fromOffset(12, 12)
	avatarBox.BackgroundColor3 = COL_STAGE_DARK
	avatarBox.BorderSizePixel = 0
	avatarBox.ZIndex = 19
	avatarBox.Parent = npcCard
	addCorner(avatarBox, 10)
	local avatarStroke = addBorderStroke(avatarBox, COL_NAVY_BORDER, 2, 0)

	local avatarHead = Instance.new("Frame")
	avatarHead.AnchorPoint = Vector2.new(0.5, 0)
	avatarHead.Position = UDim2.new(0.5, 0, 0, 9)
	avatarHead.Size = UDim2.fromOffset(16, 16)
	avatarHead.BackgroundColor3 = COL_LIME
	avatarHead.BorderSizePixel = 0
	avatarHead.ZIndex = 20
	avatarHead.Parent = avatarBox
	addCorner(avatarHead, 8)

	local avatarVisor = Instance.new("Frame")
	avatarVisor.AnchorPoint = Vector2.new(0.5, 0.5)
	avatarVisor.Position = UDim2.new(0.5, 0, 0.46, 0)
	avatarVisor.Size = UDim2.fromOffset(10, 4)
	avatarVisor.BackgroundColor3 = COL_TRACK_NAVY
	avatarVisor.BorderSizePixel = 0
	avatarVisor.ZIndex = 21
	avatarVisor.Parent = avatarHead
	addCorner(avatarVisor, 2)

	local avatarShoulders = Instance.new("Frame")
	avatarShoulders.AnchorPoint = Vector2.new(0.5, 0)
	avatarShoulders.Position = UDim2.new(0.5, 0, 0, 28)
	avatarShoulders.Size = UDim2.fromOffset(30, 14)
	avatarShoulders.BackgroundColor3 = COL_LIME
	avatarShoulders.BackgroundTransparency = 0.18
	avatarShoulders.BorderSizePixel = 0
	avatarShoulders.ZIndex = 20
	avatarShoulders.Parent = avatarBox
	addCorner(avatarShoulders, 6)

	local radioTagLbl = Instance.new("TextLabel")
	radioTagLbl.Size = UDim2.new(1, -4, 0, 14)
	radioTagLbl.Position = UDim2.fromOffset(2, 47)
	radioTagLbl.BackgroundTransparency = 1
	radioTagLbl.Font = Enum.Font.FredokaOne
	radioTagLbl.Text = "RADIO"
	radioTagLbl.TextSize = 10
	radioTagLbl.TextColor3 = COL_LIME
	radioTagLbl.ZIndex = 20
	radioTagLbl.Parent = avatarBox

	local speakerLbl = Instance.new("TextLabel")
	speakerLbl.Name = "SpeakerLabel"
	speakerLbl.Size = UDim2.new(1, -186, 0, 18)
	speakerLbl.Position = UDim2.fromOffset(76, 10)
	speakerLbl.BackgroundTransparency = 1
	speakerLbl.Font = Enum.Font.FredokaOne
	speakerLbl.Text = "RESISTANCE COMMS"
	speakerLbl.TextSize = 13
	speakerLbl.TextColor3 = COL_GOLD
	speakerLbl.TextXAlignment = Enum.TextXAlignment.Left
	speakerLbl.TextTruncate = Enum.TextTruncate.AtEnd
	speakerLbl.ZIndex = 19
	speakerLbl.Parent = npcCard
	addTextStroke(speakerLbl, 1.4, COL_NAVY_BORDER, 0)

	local dialogueLbl = Instance.new("TextLabel")
	dialogueLbl.Name = "DialogueTextLabel"
	dialogueLbl.Size = UDim2.new(1, -186, 0, 46)
	dialogueLbl.Position = UDim2.fromOffset(76, 30)
	dialogueLbl.BackgroundTransparency = 1
	dialogueLbl.Font = Enum.Font.GothamBold
	dialogueLbl.Text = ""
	dialogueLbl.TextSize = 13
	dialogueLbl.TextWrapped = true
	dialogueLbl.TextColor3 = COL_WHITE
	dialogueLbl.TextXAlignment = Enum.TextXAlignment.Left
	dialogueLbl.TextYAlignment = Enum.TextYAlignment.Top
	dialogueLbl.ZIndex = 19
	dialogueLbl.Parent = npcCard

	local gotItBtn = Instance.new("TextButton")
	gotItBtn.Name = "GotItDismissButton"
	gotItBtn.AnchorPoint = Vector2.new(1, 0.5)
	gotItBtn.Position = UDim2.new(1, -12, 0.5, -2)
	gotItBtn.Size = UDim2.fromOffset(92, 44)
	gotItBtn.BackgroundColor3 = COL_LIME
	gotItBtn.BorderSizePixel = 0
	gotItBtn.AutoButtonColor = true
	gotItBtn.Font = Enum.Font.FredokaOne
	gotItBtn.Text = "GOT IT!"
	gotItBtn.TextSize = 15
	gotItBtn.TextColor3 = COL_WHITE
	gotItBtn.ZIndex = 20
	gotItBtn.Parent = npcCard
	addCorner(gotItBtn, 10)
	addBorderStroke(gotItBtn, COL_NAVY_BORDER, 2.2, 0)
	addTextStroke(gotItBtn, 1.6, COL_NAVY_BORDER, 0)

	local timerTrack = Instance.new("Frame")
	timerTrack.Name = "AutoDismissTrack"
	timerTrack.AnchorPoint = Vector2.new(0, 1)
	timerTrack.Position = UDim2.new(0, 14, 1, -5)
	timerTrack.Size = UDim2.new(1, -28, 0, 4)
	timerTrack.BackgroundColor3 = COL_TRACK_NAVY
	timerTrack.BorderSizePixel = 0
	timerTrack.ZIndex = 19
	timerTrack.Parent = npcCard
	addCorner(timerTrack, 2)

	local timerFill = Instance.new("Frame")
	timerFill.Name = "AutoDismissFill"
	timerFill.Size = UDim2.fromScale(1, 1)
	timerFill.BackgroundColor3 = COL_GOLD
	timerFill.BorderSizePixel = 0
	timerFill.ZIndex = 20
	timerFill.Parent = timerTrack
	addCorner(timerFill, 2)

	local radioChime = Instance.new("Sound")
	radioChime.Name = "NPCRadioChime"
	radioChime.SoundId = "rbxassetid://9119713951"
	radioChime.Volume = 0.28
	radioChime.PlaybackSpeed = 1.12
	radioChime.Parent = npcCard

	local activeDialogueGen = 0
	local lastRenderedStamp = tonumber(localPlayer:GetAttribute("ActiveNPCDialogueStamp")) or 0
	local activeTimerTween: Tween? = nil
	local activeSlideTween: Tween? = nil

	local function resolveNPCAccentColor(rawAccent: string): Color3
		local upper = string.upper(rawAccent)
		if upper == "GOLD" or upper == "AMBER" then
			return COL_GOLD
		elseif upper == "CYAN" or upper == "SHIELD" or upper == "BLUE" then
			return COL_SKY_CYAN
		end
		return COL_LIME
	end

	local function dismissNPCDialogueCard(immediate: boolean?)
		activeDialogueGen += 1
		local myGen = activeDialogueGen
		if activeTimerTween then
			activeTimerTween:Cancel()
			activeTimerTween = nil
		end
		if activeSlideTween then
			activeSlideTween:Cancel()
			activeSlideTween = nil
		end
		if not npcCard.Visible then
			return
		end
		if immediate == true then
			npcCard.Visible = false
			npcCard.Position = NPC_CARD_HIDDEN_POS
			return
		end
		local outTween = TweenService:Create(
			npcCard,
			TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ Position = NPC_CARD_HIDDEN_POS }
		)
		activeSlideTween = outTween
		outTween:Play()
		task.delay(0.19, function()
			if activeDialogueGen == myGen then
				npcCard.Visible = false
			end
		end)
	end

	local function showNPCDialogueFromAttributes()
		local stamp = tonumber(localPlayer:GetAttribute("ActiveNPCDialogueStamp")) or 0
		if stamp <= 0 or stamp == lastRenderedStamp then
			return
		end
		lastRenderedStamp = stamp

		if localPlayer:GetAttribute("InCommandLobby") == true or localPlayer:GetAttribute("HomeMenuActive") == true then
			dismissNPCDialogueCard(true)
			return
		end

		local rawText = tostring(localPlayer:GetAttribute("ActiveNPCDialogueText") or "")
		if rawText == "" then
			dismissNPCDialogueCard(false)
			return
		end
		local rawSpeaker = tostring(localPlayer:GetAttribute("ActiveNPCDialogueSpeaker") or "RESISTANCE COMMS")
		local accentCol = resolveNPCAccentColor(tostring(localPlayer:GetAttribute("ActiveNPCDialogueAccent") or "EMERALD"))

		activeDialogueGen += 1
		local myGen = activeDialogueGen
		if activeTimerTween then
			activeTimerTween:Cancel()
			activeTimerTween = nil
		end
		if activeSlideTween then
			activeSlideTween:Cancel()
			activeSlideTween = nil
		end

		npcCardStroke.Color = COL_NAVY_BORDER
		avatarStroke.Color = accentCol
		avatarHead.BackgroundColor3 = accentCol
		avatarShoulders.BackgroundColor3 = accentCol
		radioTagLbl.TextColor3 = accentCol
		speakerLbl.TextColor3 = accentCol
		speakerLbl.Text = string.upper(rawSpeaker)
		dialogueLbl.Text = rawText
		timerFill.BackgroundColor3 = accentCol
		timerFill.Size = UDim2.fromScale(1, 1)

		npcCard.Position = NPC_CARD_HIDDEN_POS
		npcCard.Visible = true

		pcall(function()
			radioChime:Play()
		end)

		local slideIn = TweenService:Create(
			npcCard,
			TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
			{ Position = NPC_CARD_REST_POS }
		)
		activeSlideTween = slideIn
		slideIn:Play()

		local shrinkTween = TweenService:Create(
			timerFill,
			TweenInfo.new(NPC_DIALOGUE_DURATION_SEC, Enum.EasingStyle.Linear, Enum.EasingDirection.Out),
			{ Size = UDim2.fromScale(0, 1) }
		)
		activeTimerTween = shrinkTween
		shrinkTween:Play()

		task.delay(NPC_DIALOGUE_DURATION_SEC, function()
			if activeDialogueGen == myGen and npcCard.Visible then
				dismissNPCDialogueCard(false)
			end
		end)
	end

	gotItBtn.Activated:Connect(function()
		dismissNPCDialogueCard(false)
	end)

	localPlayer:GetAttributeChangedSignal("ActiveNPCDialogueStamp"):Connect(showNPCDialogueFromAttributes)
	localPlayer:GetAttributeChangedSignal("ActiveNPCDialogueText"):Connect(function()
		if tostring(localPlayer:GetAttribute("ActiveNPCDialogueText") or "") == "" and npcCard.Visible then
			dismissNPCDialogueCard(false)
		end
	end)
	localPlayer:GetAttributeChangedSignal("InCommandLobby"):Connect(function()
		if localPlayer:GetAttribute("InCommandLobby") == true and npcCard.Visible then
			dismissNPCDialogueCard(true)
		end
	end)
	localPlayer:GetAttributeChangedSignal("HomeMenuActive"):Connect(function()
		if localPlayer:GetAttribute("HomeMenuActive") == true and npcCard.Visible then
			dismissNPCDialogueCard(true)
		end
	end)
end

MilestoneUnlockedRemote.OnClientEvent:Connect(function(payload: any)
	if type(payload) ~= "table" then
		return
	end
	if playerGui:FindFirstChild("WorldOfDestructionHUD") == nil then
		if #toastQueue < 6 then
			table.insert(toastQueue, payload)
		end
		playNextToast()
	end
	if modalBackdrop.Visible then
		fetchAndRenderAwards()
	end
end)

SideStoryStateUpdatedRemote.OnClientEvent:Connect(function(payload: any)
	if type(payload) == "table" then
		if type(payload.ActiveArcId) == "string" then
			cachedAwardsData.ActiveSideStoryArc = payload.ActiveArcId
		end
		if type(payload.SideStories) == "table" then
			cachedAwardsData.SideStories = payload.SideStories
		end
		if modalBackdrop.Visible then
			renderChroniclesList()
		end
	end
end)

LevelUpRemote.OnClientEvent:Connect(function()
	if modalBackdrop.Visible then
		fetchAndRenderAwards()
	end
end)

ProfileSyncRemote.OnClientEvent:Connect(function()
	if modalBackdrop.Visible then
		fetchAndRenderAwards()
	end
end)

--------------------------------------------------------------------------------
-- Modal Open/Close Coordination ([J], [H], OpenAwardsHubRequested & ActiveModal)
--------------------------------------------------------------------------------
setHubOpen = function(open: boolean, preferredTab: TabId?)
	if preferredTab then
		switchTab(preferredTab)
	end
	if modalBackdrop.Visible == open and modalWindow.Visible == open then
		if open then
			fetchAndRenderAwards()
		end
		return
	end

	isSyncingModal = true
	modalBackdrop.Visible = open
	modalWindow.Visible = open
	local isVisible = open and screenGui.Enabled
	localPlayer:SetAttribute("WODModalOpen_Awards", isVisible)
	localPlayer:SetAttribute("WODModalOpen_Guide", isVisible)
	localPlayer:SetAttribute("UIModalOpen", isVisible)

	if open then
		updateScale()
		local modalName = if currentTab == "Guide" then "Guide" else "Awards"
		local curModal = tostring(localPlayer:GetAttribute("ActiveModal") or "")
		if curModal ~= "Awards" and curModal ~= "Guide" then
			localPlayer:SetAttribute("ActiveModal", modalName)
		end
		renderAllTabs()
		fetchAndRenderAwards()
	else
		local curModal = tostring(localPlayer:GetAttribute("ActiveModal") or "")
		if curModal == "Awards" or curModal == "Guide" or curModal == "CommanderAwards" then
			localPlayer:SetAttribute("ActiveModal", "")
		end
	end
	isSyncingModal = false
end

closeBtn.Activated:Connect(function()
	setHubOpen(false, nil)
end)

backdropDismissBtn.Activated:Connect(function()
	setHubOpen(false, nil)
end)

screenGui:GetPropertyChangedSignal("Enabled"):Connect(function()
	local isVis = modalBackdrop.Visible and screenGui.Enabled
	localPlayer:SetAttribute("WODModalOpen_Awards", isVis)
	localPlayer:SetAttribute("WODModalOpen_Guide", isVis)
end)

localPlayer:GetAttributeChangedSignal("ActiveModal"):Connect(function()
	if isSyncingModal then
		return
	end
	local active = tostring(localPlayer:GetAttribute("ActiveModal") or "")
	if active == "Awards" or active == "CommanderAwards" then
		if not modalBackdrop.Visible then
			setHubOpen(true, "Roadmap")
		end
	elseif active == "Guide" then
		if not modalBackdrop.Visible then
			setHubOpen(true, "Guide")
		else
			switchTab("Guide")
		end
	elseif modalBackdrop.Visible then
		setHubOpen(false, nil)
	end
end)

localPlayer:GetAttributeChangedSignal("OpenAwardsHubRequested"):Connect(function()
	local reqVal = localPlayer:GetAttribute("OpenAwardsHubRequested")
	if reqVal == false then
		return
	end
	local targetTab: TabId = "Roadmap"
	if type(reqVal) == "string" then
		local lower = string.lower(reqVal)
		if string.find(lower, "troph", 1, true) or string.find(lower, "medal", 1, true) then
			targetTab = "Trophies"
		elseif string.find(lower, "story", 1, true) or string.find(lower, "chron", 1, true) then
			targetTab = "Chronicles"
		elseif string.find(lower, "guide", 1, true) or string.find(lower, "help", 1, true) then
			targetTab = "Guide"
		end
	end
	if modalBackdrop.Visible and currentTab == targetTab and type(reqVal) ~= "string" then
		setHubOpen(false, nil)
	else
		setHubOpen(true, targetTab)
	end
end)

localPlayer:GetAttributeChangedSignal("ToggleHelpUI"):Connect(function()
	if modalBackdrop.Visible and currentTab == "Guide" then
		setHubOpen(false, nil)
	else
		setHubOpen(true, "Guide")
	end
end)

for _, attrName in ipairs({
	"Level",
	"XP",
	"XPRequired",
	"Cash",
	"AlienCores",
	"CommanderRankTitle",
	"RankTitle",
	"UnclaimedMilestoneCount",
	"NextMilestoneTitle",
	"NextMilestonePrizeText",
}) do
	localPlayer:GetAttributeChangedSignal(attrName):Connect(function()
		if modalBackdrop.Visible then
			refreshHeaderWalletPills()
		end
	end)
end

local AWARDS_TAB_CYCLE: { TabId } = { "Roadmap", "Trophies", "Chronicles", "Guide" }

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if UserInputService:GetFocusedTextBox() then
		return
	end
	if modalBackdrop.Visible and (input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB) then
		setHubOpen(false, nil)
		return
	end
	if modalBackdrop.Visible and input.KeyCode == Enum.KeyCode.ButtonL1 then
		local idx = table.find(AWARDS_TAB_CYCLE, currentTab) or 1
		local prevIdx = if idx > 1 then idx - 1 else #AWARDS_TAB_CYCLE
		switchTab(AWARDS_TAB_CYCLE[prevIdx])
		return
	elseif modalBackdrop.Visible and input.KeyCode == Enum.KeyCode.ButtonR1 then
		local idx = table.find(AWARDS_TAB_CYCLE, currentTab) or 1
		local nextIdx = if idx < #AWARDS_TAB_CYCLE then idx + 1 else 1
		switchTab(AWARDS_TAB_CYCLE[nextIdx])
		return
	end
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.J then
		if modalBackdrop.Visible and currentTab ~= "Guide" then
			setHubOpen(false, nil)
		else
			setHubOpen(true, "Roadmap")
		end
	elseif input.KeyCode == Enum.KeyCode.H then
		if modalBackdrop.Visible and currentTab == "Guide" then
			setHubOpen(false, nil)
		else
			setHubOpen(true, "Guide")
		end
	end
end)

switchTab("Roadmap")
renderAllTabs()

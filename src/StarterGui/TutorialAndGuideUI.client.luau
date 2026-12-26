--!strict
--[[
	TutorialAndGuideUI.client.luau
	World of Destruction: Alien City Defense

	AAA High-Contrast Matte-Obsidian & Warm-Amber Rewards, Milestones, Trophies & Field Guide Hub:
	  - ScreenGui Name = "CommanderAwardsGui" in PlayerGui.
	  - Opens / toggles via:
	      * [J] Key -> Commander Rewards & Milestones Hub (Milestones / Trophies / Story Arcs)
	      * [H] Key -> Opens directly to Tactical Field Guide tab (or closes if already on Field Guide)
	      * LocalPlayer attribute "OpenAwardsHubRequested" (from GameHUD REWARDS button)
	      * LocalPlayer attribute "ToggleHelpUI" / ActiveModal ("Awards" or "Guide")
	  - Unified High-Contrast AAA Design System:
	      * Matte-Obsidian (#0B0E14) primary surface, Elevated-Slate (#151C28) cards,
	        Cool-Slate (#303A4A) 1px borders, Pure-White (#F8FAFC) typography,
	        and Warm-Amber (#F59E0B) primary objective / CTA accent (zero rainbow clutter).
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
-- AAA High-Contrast Matte-Obsidian & Warm-Amber Palette
--------------------------------------------------------------------------------
local COL_BACKDROP = Color3.fromRGB(4, 6, 10)
local COL_SURFACE_PRIMARY = Color3.fromRGB(11, 14, 20) -- #0B0E14 Matte-Obsidian
local COL_SURFACE_ELEVATED = Color3.fromRGB(21, 28, 40) -- #151C28 Elevated-Slate
local COL_SURFACE_HOVER = Color3.fromRGB(29, 38, 54) -- #1D2636
local COL_SURFACE_TRACK = Color3.fromRGB(30, 38, 52) -- #1E2634
local COL_RECESSED = Color3.fromRGB(8, 10, 15)
local COL_BORDER = Color3.fromRGB(48, 58, 74) -- #303A4A
local COL_BORDER_STRONG = Color3.fromRGB(71, 85, 105) -- #475569
local COL_TEXT = Color3.fromRGB(248, 250, 252) -- #F8FAFC Pure-White
local COL_SUBTEXT = Color3.fromRGB(148, 163, 184) -- #94A3B8 Cool-Silver
local COL_MUTED = Color3.fromRGB(100, 116, 139) -- #64748B
local COL_DARK_INK = Color3.fromRGB(11, 14, 20) -- #0B0E14

local COL_GOLD = Color3.fromRGB(245, 158, 11) -- #F59E0B Warm-Amber CTA / Accent
local COL_GOLD_BRIGHT = Color3.fromRGB(251, 191, 36) -- #FBBF24
local COL_EMERALD = Color3.fromRGB(16, 185, 129) -- #10B981 Claimed / Completed only
local COL_CRIMSON = Color3.fromRGB(239, 68, 68) -- #EF4444 Threat / Close hover only
local COL_SHIELD = Color3.fromRGB(96, 165, 250) -- #60A5FA

local AWARD_TIER_COLORS: { [string]: Color3 } = {
	Bronze = Color3.fromRGB(186, 130, 82),
	Silver = Color3.fromRGB(203, 213, 225),
	Gold = COL_GOLD,
	Apex = COL_TEXT,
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
-- Design System Primitives (Clean Matte Surfaces, 1px Borders, Pure ASCII)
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
	s.Transparency = if trans ~= nil then trans else 0.22
	s.Parent = parent
	return s
end

local function addLeftAccentBar(parent: Instance, color: Color3, insetY: number?): Frame
	local padY = insetY or 8
	local bar = Instance.new("Frame")
	bar.Name = "LeftAccentBar"
	bar.Size = UDim2.new(0, 3, 1, -padY * 2)
	bar.Position = UDim2.fromOffset(0, padY)
	bar.BackgroundColor3 = color
	bar.BorderSizePixel = 0
	bar.Active = false
	bar.Parent = parent
	addCorner(bar, 2)
	return bar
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
		local fitW = math.max(320, vp.X - 36) / MODAL_WIDTH
		local fitH = math.max(240, vp.Y - 76) / MODAL_HEIGHT
		uiScale.Scale = math.clamp(math.min(fitW, fitH, vp.X / 1366, vp.Y / 768), 0.50, 1.06)
		if modalWindow then
			local insetY = 58
			local ok, inset = pcall(function()
				return GuiService:GetGuiInset()
			end)
			if ok and typeof(inset) == "Vector2" and inset.Y > 0 then
				insetY = math.max(58, inset.Y)
			end
			local safeTop = math.ceil((insetY + 8) / math.max(0.62, uiScale.Scale))
			local scaledH = vp.Y / math.max(0.62, uiScale.Scale)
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
-- Modal Backdrop & Window Frame
--------------------------------------------------------------------------------
local modalBackdrop = Instance.new("TextButton")
modalBackdrop.Name = "ModalBackdrop"
modalBackdrop.Size = UDim2.fromScale(1, 1)
modalBackdrop.BackgroundColor3 = COL_BACKDROP
modalBackdrop.BackgroundTransparency = 0.24
modalBackdrop.BorderSizePixel = 0
modalBackdrop.AutoButtonColor = false
modalBackdrop.Text = ""
modalBackdrop.Active = true
modalBackdrop.Selectable = false
modalBackdrop.Visible = false
modalBackdrop.Parent = screenGui

modalWindow = Instance.new("Frame")
modalWindow.Name = "CommanderAwardsModal"
modalWindow.AnchorPoint = Vector2.new(0.5, 0.5)
modalWindow.Position = UDim2.new(0.5, 0, 0.5, 28)
modalWindow.Size = UDim2.fromOffset(MODAL_WIDTH, MODAL_HEIGHT)
modalWindow.BackgroundColor3 = COL_SURFACE_PRIMARY
modalWindow.BackgroundTransparency = 0.03
modalWindow.BorderSizePixel = 0
modalWindow.Active = true
modalWindow.Visible = false
modalWindow.Parent = modalBackdrop
addCorner(modalWindow, 12)
addBorderStroke(modalWindow, COL_BORDER, 1, 0.16)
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
-- Header Bar + 4-Tab Navigation Strip
--------------------------------------------------------------------------------
local headerFrame = Instance.new("Frame")
headerFrame.Name = "HeaderBar"
headerFrame.Size = UDim2.new(1, -28, 0, 50)
headerFrame.Position = UDim2.fromOffset(14, 12)
headerFrame.BackgroundColor3 = COL_SURFACE_ELEVATED
headerFrame.BorderSizePixel = 0
headerFrame.Parent = modalWindow
addCorner(headerFrame, 10)
addBorderStroke(headerFrame, COL_BORDER, 1, 0.20)
addLeftAccentBar(headerFrame, COL_GOLD, 10)

local headerTitle = Instance.new("TextLabel")
headerTitle.Name = "HeaderTitle"
headerTitle.Size = UDim2.new(0, 440, 1, 0)
headerTitle.Position = UDim2.fromOffset(18, 0)
headerTitle.BackgroundTransparency = 1
headerTitle.Font = Enum.Font.GothamBlack
headerTitle.Text = "REWARDS, MILESTONES & CHRONICLES"
headerTitle.TextColor3 = COL_TEXT
headerTitle.TextSize = 17
headerTitle.TextXAlignment = Enum.TextXAlignment.Left
headerTitle.Parent = headerFrame

local walletStrip = Instance.new("Frame")
walletStrip.Name = "WalletStrip"
walletStrip.AnchorPoint = Vector2.new(1, 0.5)
walletStrip.Position = UDim2.new(1, -54, 0.5, 0)
walletStrip.Size = UDim2.fromOffset(400, 32)
walletStrip.BackgroundTransparency = 1
walletStrip.Parent = headerFrame

local walletLayout = Instance.new("UIListLayout")
walletLayout.FillDirection = Enum.FillDirection.Horizontal
walletLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
walletLayout.VerticalAlignment = Enum.VerticalAlignment.Center
walletLayout.Padding = UDim.new(0, 8)
walletLayout.SortOrder = Enum.SortOrder.LayoutOrder
walletLayout.Parent = walletStrip

local function createHeaderPill(name: string, order: number, pipColor: Color3, width: number): TextLabel
	local pill = Instance.new("Frame")
	pill.Name = name
	pill.LayoutOrder = order
	pill.Size = UDim2.fromOffset(width, 32)
	pill.BackgroundColor3 = COL_SURFACE_PRIMARY
	pill.BorderSizePixel = 0
	pill.Parent = walletStrip
	addCorner(pill, 7)
	addBorderStroke(pill, COL_BORDER, 1, 0.22)

	local dot = Instance.new("Frame")
	dot.Size = UDim2.fromOffset(6, 6)
	dot.AnchorPoint = Vector2.new(0, 0.5)
	dot.Position = UDim2.new(0, 9, 0.5, 0)
	dot.BackgroundColor3 = pipColor
	dot.BorderSizePixel = 0
	dot.Parent = pill
	addCorner(dot, 3)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -24, 1, 0)
	lbl.Position = UDim2.fromOffset(20, 0)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.TextSize = 12
	lbl.TextColor3 = COL_TEXT
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.Parent = pill
	return lbl
end

local headerRankPillLbl = createHeaderPill("RankPill", 1, COL_SUBTEXT, 148)
local headerCashPillLbl = createHeaderPill("CashPill", 2, COL_GOLD, 114)
local headerCorePillLbl = createHeaderPill("CorePill", 3, COL_SUBTEXT, 108)

local closeBtn = Instance.new("TextButton")
closeBtn.Name = "CloseButton"
closeBtn.AnchorPoint = Vector2.new(1, 0.5)
closeBtn.Position = UDim2.new(1, -8, 0.5, 0)
closeBtn.Size = UDim2.fromOffset(34, 34)
closeBtn.BackgroundColor3 = COL_SURFACE_PRIMARY
closeBtn.BorderSizePixel = 0
closeBtn.AutoButtonColor = false
closeBtn.Font = Enum.Font.GothamBlack
closeBtn.Text = "X"
closeBtn.TextColor3 = COL_TEXT
closeBtn.TextSize = 15
closeBtn.Parent = headerFrame
addCorner(closeBtn, 7)
local closeStroke = addBorderStroke(closeBtn, COL_BORDER_STRONG, 1, 0.22)
closeBtn.MouseEnter:Connect(function()
	closeBtn.BackgroundColor3 = COL_CRIMSON
	closeStroke.Color = COL_CRIMSON
end)
closeBtn.MouseLeave:Connect(function()
	closeBtn.BackgroundColor3 = COL_SURFACE_PRIMARY
	closeStroke.Color = COL_BORDER_STRONG
end)

-- Tab Bar
local tabBar = Instance.new("Frame")
tabBar.Name = "TabBar"
tabBar.Size = UDim2.new(1, -28, 0, 40)
tabBar.Position = UDim2.fromOffset(14, 68)
tabBar.BackgroundTransparency = 1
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
	AccentBar: Frame,
	Label: TextLabel,
	BadgeFrame: Frame,
	BadgeLabel: TextLabel,
}

local TAB_DEFS: { { Id: TabId, Order: number, Label: string } } = {
	{ Id = "Roadmap", Order = 1, Label = "MILESTONES (LV. 1-100)" },
	{ Id = "Trophies", Order = 2, Label = "TROPHIES (30)" },
	{ Id = "Chronicles", Order = 3, Label = "STORY ARCS (4)" },
	{ Id = "Guide", Order = 4, Label = "FIELD GUIDE [H]" },
}

local tabWidgets: { [TabId]: TabButtonWidgets } = {} :: any
local tabPages: { [TabId]: Frame } = {} :: any

local contentHost = Instance.new("Frame")
contentHost.Name = "ContentHost"
contentHost.Size = UDim2.new(1, -28, 1, -130)
contentHost.Position = UDim2.fromOffset(14, 116)
contentHost.BackgroundTransparency = 1
contentHost.Parent = modalWindow

for _, def in ipairs(TAB_DEFS) do
	local btn = Instance.new("TextButton")
	btn.Name = "TabBtn_" .. def.Id
	btn.LayoutOrder = def.Order
	btn.Size = UDim2.fromOffset(232, 38)
	btn.BackgroundColor3 = COL_SURFACE_ELEVATED
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.Text = ""
	btn.Parent = tabBar
	addCorner(btn, 8)
	local stroke = addBorderStroke(btn, COL_BORDER, 1, 0.25)
	local leftBar = addLeftAccentBar(btn, COL_GOLD, 8)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -44, 1, 0)
	lbl.Position = UDim2.fromOffset(12, 0)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = def.Label
	lbl.TextSize = 12
	lbl.TextColor3 = COL_SUBTEXT
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.Parent = btn

	local badgeFrame = Instance.new("Frame")
	badgeFrame.Name = "UnclaimedBadge"
	badgeFrame.AnchorPoint = Vector2.new(1, 0.5)
	badgeFrame.Position = UDim2.new(1, -8, 0.5, 0)
	badgeFrame.Size = UDim2.fromOffset(24, 18)
	badgeFrame.BackgroundColor3 = COL_GOLD
	badgeFrame.BorderSizePixel = 0
	badgeFrame.Visible = false
	badgeFrame.Parent = btn
	addCorner(badgeFrame, 5)

	local badgeLbl = Instance.new("TextLabel")
	badgeLbl.Size = UDim2.fromScale(1, 1)
	badgeLbl.BackgroundTransparency = 1
	badgeLbl.Font = Enum.Font.GothamBlack
	badgeLbl.Text = "0"
	badgeLbl.TextSize = 11
	badgeLbl.TextColor3 = COL_DARK_INK
	badgeLbl.Parent = badgeFrame

	tabWidgets[def.Id] = {
		Button = btn,
		Stroke = stroke,
		AccentBar = leftBar,
		Label = lbl,
		BadgeFrame = badgeFrame,
		BadgeLabel = badgeLbl,
	}

	local page = Instance.new("Frame")
	page.Name = "Page_" .. def.Id
	page.Size = UDim2.fromScale(1, 1)
	page.BackgroundTransparency = 1
	page.Visible = (def.Id == "Roadmap")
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
		w.Button.BackgroundColor3 = if active then COL_SURFACE_HOVER else COL_SURFACE_ELEVATED
		w.Stroke.Color = if active then COL_GOLD else COL_BORDER
		w.Stroke.Thickness = if active then 1.5 else 1.0
		w.Stroke.Transparency = if active then 0.08 else 0.25
		w.Label.TextColor3 = if active then COL_TEXT else COL_SUBTEXT
		w.AccentBar.Visible = active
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
	tabWidgets[tabId].Button.MouseButton1Click:Connect(onTabTrigger)
	tabWidgets[tabId].Button.MouseEnter:Connect(function()
		if currentTab ~= tabId then
			tabWidgets[tabId].Button.BackgroundColor3 = COL_SURFACE_HOVER
		end
	end)
	tabWidgets[tabId].Button.MouseLeave:Connect(function()
		if currentTab ~= tabId then
			tabWidgets[tabId].Button.BackgroundColor3 = COL_SURFACE_ELEVATED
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
-- TAB 1: MILESTONES (LV. 1-100)
--------------------------------------------------------------------------------
local roadmapPage = tabPages.Roadmap

local rankBanner = Instance.new("Frame")
rankBanner.Name = "CommanderRankBanner"
rankBanner.Size = UDim2.new(1, 0, 0, 94)
rankBanner.BackgroundColor3 = COL_SURFACE_ELEVATED
rankBanner.BorderSizePixel = 0
rankBanner.Parent = roadmapPage
addCorner(rankBanner, 10)
addBorderStroke(rankBanner, COL_BORDER, 1, 0.20)
addLeftAccentBar(rankBanner, COL_GOLD, 10)

local bannerRankLabel = Instance.new("TextLabel")
bannerRankLabel.Name = "RankTitleLabel"
bannerRankLabel.Size = UDim2.new(1, -280, 0, 24)
bannerRankLabel.Position = UDim2.fromOffset(18, 10)
bannerRankLabel.BackgroundTransparency = 1
bannerRankLabel.Font = Enum.Font.GothamBlack
bannerRankLabel.Text = "LV. 1 // CADET DEFENDER"
bannerRankLabel.TextSize = 18
bannerRankLabel.TextColor3 = COL_TEXT
bannerRankLabel.TextXAlignment = Enum.TextXAlignment.Left
bannerRankLabel.TextTruncate = Enum.TextTruncate.AtEnd
bannerRankLabel.Parent = rankBanner

local bannerNextPrizeLabel = Instance.new("TextLabel")
bannerNextPrizeLabel.Name = "NextMilestoneHint"
bannerNextPrizeLabel.Size = UDim2.new(1, -280, 0, 18)
bannerNextPrizeLabel.Position = UDim2.fromOffset(18, 35)
bannerNextPrizeLabel.BackgroundTransparency = 1
bannerNextPrizeLabel.Font = Enum.Font.GothamBold
bannerNextPrizeLabel.Text = "NEXT CRATE: LV.2 RECRUIT CRATE -- +$800 Cash + 4 Alien Cores"
bannerNextPrizeLabel.TextSize = 12
bannerNextPrizeLabel.TextColor3 = COL_SUBTEXT
bannerNextPrizeLabel.TextXAlignment = Enum.TextXAlignment.Left
bannerNextPrizeLabel.TextTruncate = Enum.TextTruncate.AtEnd
bannerNextPrizeLabel.Parent = rankBanner

local xpTrack = Instance.new("Frame")
xpTrack.Name = "XPProgressBarTrack"
xpTrack.Size = UDim2.new(1, -286, 0, 20)
xpTrack.Position = UDim2.fromOffset(18, 60)
xpTrack.BackgroundColor3 = COL_SURFACE_TRACK
xpTrack.BorderSizePixel = 0
xpTrack.Parent = rankBanner
addCorner(xpTrack, 5)

local xpFill = Instance.new("Frame")
xpFill.Name = "XPFill"
xpFill.Size = UDim2.fromScale(0.1, 1)
xpFill.BackgroundColor3 = COL_GOLD
xpFill.BorderSizePixel = 0
xpFill.Parent = xpTrack
addCorner(xpFill, 5)

local xpValueLabel = Instance.new("TextLabel")
xpValueLabel.Size = UDim2.fromScale(1, 1)
xpValueLabel.BackgroundTransparency = 1
xpValueLabel.Font = Enum.Font.GothamBlack
xpValueLabel.Text = "0 / 299 XP TO NEXT RANK"
xpValueLabel.TextSize = 11
xpValueLabel.TextColor3 = COL_TEXT
xpValueLabel.TextStrokeColor3 = COL_RECESSED
xpValueLabel.TextStrokeTransparency = 0.45
xpValueLabel.Parent = xpTrack

local claimAllBtn = Instance.new("TextButton")
claimAllBtn.Name = "ClaimAllReadyButton"
claimAllBtn.AnchorPoint = Vector2.new(1, 0.5)
claimAllBtn.Position = UDim2.new(1, -14, 0.5, 0)
claimAllBtn.Size = UDim2.fromOffset(238, 56)
claimAllBtn.BackgroundColor3 = COL_GOLD
claimAllBtn.BorderSizePixel = 0
claimAllBtn.Font = Enum.Font.GothamBlack
claimAllBtn.Text = "CLAIM ALL READY"
claimAllBtn.TextSize = 14
claimAllBtn.TextColor3 = COL_DARK_INK
claimAllBtn.AutoButtonColor = true
claimAllBtn.Parent = rankBanner
addCorner(claimAllBtn, 8)
local claimAllStroke = addBorderStroke(claimAllBtn, COL_GOLD_BRIGHT, 1, 0.15)

claimAllBtn.Activated:Connect(function()
	if (tonumber(cachedAwardsData.UnclaimedCount) or 0) > 0 then
		invokeClaimPrize("ClaimAll", "ALL")
	end
end)

local roadmapScroll = Instance.new("ScrollingFrame")
roadmapScroll.Name = "MilestoneCratesScroll"
roadmapScroll.Size = UDim2.new(1, 0, 1, -104)
roadmapScroll.Position = UDim2.fromOffset(0, 104)
roadmapScroll.BackgroundColor3 = COL_RECESSED
roadmapScroll.BackgroundTransparency = 0.20
roadmapScroll.BorderSizePixel = 0
roadmapScroll.ScrollBarThickness = 5
roadmapScroll.ScrollBarImageColor3 = COL_GOLD
roadmapScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
roadmapScroll.CanvasSize = UDim2.fromOffset(0, 0)
roadmapScroll.Parent = roadmapPage
addCorner(roadmapScroll, 10)
addBorderStroke(roadmapScroll, COL_BORDER, 1, 0.28)

local roadmapPad = Instance.new("UIPadding")
roadmapPad.PaddingTop = UDim.new(0, 10)
roadmapPad.PaddingBottom = UDim.new(0, 12)
roadmapPad.PaddingLeft = UDim.new(0, 10)
roadmapPad.PaddingRight = UDim.new(0, 14)
roadmapPad.Parent = roadmapScroll

local roadmapList = Instance.new("UIListLayout")
roadmapList.FillDirection = Enum.FillDirection.Vertical
roadmapList.Padding = UDim.new(0, 8)
roadmapList.SortOrder = Enum.SortOrder.LayoutOrder
roadmapList.Parent = roadmapScroll

--------------------------------------------------------------------------------
-- TAB 2: TROPHIES & MEDALS (30)
--------------------------------------------------------------------------------
local trophiesPage = tabPages.Trophies

local filterBar = Instance.new("Frame")
filterBar.Name = "CategoryFilterBar"
filterBar.Size = UDim2.new(1, 0, 0, 36)
filterBar.BackgroundTransparency = 1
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

local filterButtons: { [string]: { Button: TextButton, Stroke: UIStroke, Match: string } } = {}

local renderTrophiesList: () -> ()

for idx, fDef in ipairs(FILTER_DEFS) do
	local pill = Instance.new("TextButton")
	pill.Name = "Filter_" .. tostring(idx)
	pill.LayoutOrder = idx
	pill.Size = UDim2.fromOffset(150, 32)
	pill.BackgroundColor3 = COL_SURFACE_ELEVATED
	pill.BorderSizePixel = 0
	pill.AutoButtonColor = false
	pill.Font = Enum.Font.GothamBlack
	pill.Text = fDef.Label
	pill.TextSize = 12
	pill.TextColor3 = COL_SUBTEXT
	pill.Parent = filterBar
	addCorner(pill, 7)
	local fStroke = addBorderStroke(pill, COL_BORDER, 1, 0.25)

	filterButtons[fDef.Key] = {
		Button = pill,
		Stroke = fStroke,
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
	pill.MouseButton1Click:Connect(onFilterTrigger)
end

local trophiesScroll = Instance.new("ScrollingFrame")
trophiesScroll.Name = "TrophiesScroll"
trophiesScroll.Size = UDim2.new(1, 0, 1, -44)
trophiesScroll.Position = UDim2.fromOffset(0, 44)
trophiesScroll.BackgroundColor3 = COL_RECESSED
trophiesScroll.BackgroundTransparency = 0.20
trophiesScroll.BorderSizePixel = 0
trophiesScroll.ScrollBarThickness = 5
trophiesScroll.ScrollBarImageColor3 = COL_GOLD
trophiesScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
trophiesScroll.CanvasSize = UDim2.fromOffset(0, 0)
trophiesScroll.Parent = trophiesPage
addCorner(trophiesScroll, 10)
addBorderStroke(trophiesScroll, COL_BORDER, 1, 0.28)

local trophiesPad = Instance.new("UIPadding")
trophiesPad.PaddingTop = UDim.new(0, 10)
trophiesPad.PaddingBottom = UDim.new(0, 12)
trophiesPad.PaddingLeft = UDim.new(0, 10)
trophiesPad.PaddingRight = UDim.new(0, 14)
trophiesPad.Parent = trophiesScroll

local trophiesGrid = Instance.new("UIGridLayout")
trophiesGrid.CellSize = UDim2.fromOffset(458, 104)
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
chroniclesScroll.BackgroundColor3 = COL_RECESSED
chroniclesScroll.BackgroundTransparency = 0.20
chroniclesScroll.BorderSizePixel = 0
chroniclesScroll.ScrollBarThickness = 5
chroniclesScroll.ScrollBarImageColor3 = COL_GOLD
chroniclesScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
chroniclesScroll.CanvasSize = UDim2.fromOffset(0, 0)
chroniclesScroll.Parent = chroniclesPage
addCorner(chroniclesScroll, 10)
addBorderStroke(chroniclesScroll, COL_BORDER, 1, 0.28)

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
-- TAB 4: FIELD GUIDE (VISUAL COMBAT MECHANICS & CONTROLS)
--------------------------------------------------------------------------------
local setHubOpen: (open: boolean, preferredTab: TabId?) -> ()

do
	local guidePage = tabPages.Guide

	-- 1. 5 Tactical Combat Mechanics Cards
	local combatRow = Instance.new("Frame")
	combatRow.Name = "TacticalCombatCards"
	combatRow.Size = UDim2.new(1, 0, 0, 142)
	combatRow.BackgroundTransparency = 1
	combatRow.Parent = guidePage

	local combatLayout = Instance.new("UIListLayout")
	combatLayout.FillDirection = Enum.FillDirection.Horizontal
	combatLayout.Padding = UDim.new(0, 8)
	combatLayout.SortOrder = Enum.SortOrder.LayoutOrder
	combatLayout.Parent = combatRow

	local COMBAT_TIPS = {
		{
			Badge = "2.2X CRIT",
			Title = "WEAKPOINT CRITS",
			Hint = "Aim at Alien Heads & Cores for 2.2x Critical DMG.",
			Accent = COL_GOLD,
		},
		{
			Badge = "PYLONS",
			Title = "BOSS SHIELD PYLONS",
			Hint = "Destroy tethered Energy Pylons to break Boss Shields.",
			Accent = COL_CRIMSON,
		},
		{
			Badge = "[Q] DASH",
			Title = "TACTICAL EVADE DASH",
			Hint = "Press [Q] on foot to Dash out of red Boss strike zones.",
			Accent = COL_GOLD,
		},
		{
			Badge = "[B] ARMORY",
			Title = "ARMOR VESTS & GUNS",
			Hint = "Equip 10 Armor Vests, 24 Weapons & 16 Upgrades in [B].",
			Accent = COL_SHIELD,
		},
		{
			Badge = "+35/S",
			Title = "SAFE SHELTER DOME",
			Hint = "Enter Safe Shelter Domes for rapid Shield Regen.",
			Accent = COL_EMERALD,
		},
	}

	for idx, tip in ipairs(COMBAT_TIPS) do
		local cCard = Instance.new("Frame")
		cCard.Name = "CombatCard_" .. tostring(idx)
		cCard.LayoutOrder = idx
		cCard.Size = UDim2.fromOffset(183, 140)
		cCard.BackgroundColor3 = COL_SURFACE_ELEVATED
		cCard.BorderSizePixel = 0
		cCard.Parent = combatRow
		addCorner(cCard, 9)
		addBorderStroke(cCard, COL_BORDER, 1, 0.22)
		addLeftAccentBar(cCard, tip.Accent, 10)

		local badge = Instance.new("Frame")
		badge.Size = UDim2.fromOffset(92, 22)
		badge.Position = UDim2.fromOffset(12, 10)
		badge.BackgroundColor3 = tip.Accent
		badge.BorderSizePixel = 0
		badge.Parent = cCard
		addCorner(badge, 5)

		local badgeTxt = Instance.new("TextLabel")
		badgeTxt.Size = UDim2.fromScale(1, 1)
		badgeTxt.BackgroundTransparency = 1
		badgeTxt.Font = Enum.Font.GothamBlack
		badgeTxt.Text = tip.Badge
		badgeTxt.TextSize = 11
		badgeTxt.TextColor3 = if tip.Accent == COL_CRIMSON then COL_TEXT else COL_DARK_INK
		badgeTxt.Parent = badge

		local titleLbl = Instance.new("TextLabel")
		titleLbl.Size = UDim2.new(1, -20, 0, 20)
		titleLbl.Position = UDim2.fromOffset(12, 38)
		titleLbl.BackgroundTransparency = 1
		titleLbl.Font = Enum.Font.GothamBlack
		titleLbl.Text = tip.Title
		titleLbl.TextSize = 13
		titleLbl.TextColor3 = COL_TEXT
		titleLbl.TextXAlignment = Enum.TextXAlignment.Left
		titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		titleLbl.Parent = cCard

		local hintLbl = Instance.new("TextLabel")
		hintLbl.Size = UDim2.new(1, -20, 0, 68)
		hintLbl.Position = UDim2.fromOffset(12, 62)
		hintLbl.BackgroundTransparency = 1
		hintLbl.Font = Enum.Font.GothamMedium
		hintLbl.Text = tip.Hint
		hintLbl.TextSize = 12
		hintLbl.TextWrapped = true
		hintLbl.TextColor3 = COL_SUBTEXT
		hintLbl.TextXAlignment = Enum.TextXAlignment.Left
		hintLbl.TextYAlignment = Enum.TextYAlignment.Top
		hintLbl.Parent = cCard
	end

	-- 2. Tactile Keycap Quick-Controls Grid
	local keycapGridFrame = Instance.new("Frame")
	keycapGridFrame.Name = "VisualKeycapGrid"
	keycapGridFrame.Size = UDim2.new(1, 0, 0, 240)
	keycapGridFrame.Position = UDim2.fromOffset(0, 154)
	keycapGridFrame.BackgroundTransparency = 1
	keycapGridFrame.Parent = guidePage

	local keycapGrid = Instance.new("UIGridLayout")
	keycapGrid.CellSize = UDim2.fromOffset(310, 72)
	keycapGrid.CellPadding = UDim2.fromOffset(11, 10)
	keycapGrid.SortOrder = Enum.SortOrder.LayoutOrder
	keycapGrid.Parent = keycapGridFrame

	type KeycapSpec = {
		order: number,
		keycap: string,
		action: string,
		sub: string,
		openModal: string?,
		switchToTab: TabId?,
		toggleCarFoot: boolean?,
	}

	local KEYCAP_CARDS: { KeycapSpec } = {
		{
			order = 1,
			keycap = "[W A S D]",
			action = "MOVE / DRIVE",
			sub = "Steer vehicle or sprint on foot",
		},
		{
			order = 2,
			keycap = "[LMB / RT]",
			action = "FIRE WEAPON",
			sub = "Aim at Alien heads for 2.2x Crits",
		},
		{
			order = 3,
			keycap = "[V]",
			action = "DRIVE / EXIT",
			sub = "Deploy or exit combat vehicle",
			toggleCarFoot = true,
		},
		{
			order = 4,
			keycap = "[B]",
			action = "ARMORY & VESTS",
			sub = "24 Weapons, 10 Vests & 24 Vehicles",
			openModal = "Garage",
		},
		{
			order = 5,
			keycap = "[Q / SPACE]",
			action = "EVADE DASH / BOOST",
			sub = "On-foot tactical dash or car boost",
		},
		{
			order = 6,
			keycap = "[M]",
			action = "TACTICAL CITY MAP",
			sub = "Wave radar, shelters & fast-travel",
			openModal = "Map",
		},
		{
			order = 7,
			keycap = "[J]",
			action = "MILESTONES & PRIZES",
			sub = "Claim Lv.1-100 crates & 30 medals",
			switchToTab = "Roadmap",
		},
		{
			order = 8,
			keycap = "[G]",
			action = "COMMANDER WARDROBE",
			sub = "Customize defender suit & gear",
			openModal = "Wardrobe",
		},
		{
			order = 9,
			keycap = "[H]",
			action = "TACTICAL GUIDE",
			sub = "Toggle this quick reference card",
		},
	}

	for _, spec in ipairs(KEYCAP_CARDS) do
		local interactive = (spec.openModal ~= nil) or (spec.toggleCarFoot == true) or (spec.switchToTab ~= nil)
		local card = Instance.new("TextButton")
		card.Name = "KeycapCard_" .. tostring(spec.order)
		card.LayoutOrder = spec.order
		card.BackgroundColor3 = COL_SURFACE_ELEVATED
		card.BorderSizePixel = 0
		card.AutoButtonColor = interactive
		card.Text = ""
		card.Parent = keycapGridFrame
		addCorner(card, 9)
		addBorderStroke(card, COL_BORDER, 1, 0.22)

		local keyCapBox = Instance.new("Frame")
		keyCapBox.Size = UDim2.fromOffset(100, 40)
		keyCapBox.Position = UDim2.fromOffset(12, 16)
		keyCapBox.BackgroundColor3 = if interactive then COL_GOLD else COL_SURFACE_PRIMARY
		keyCapBox.BorderSizePixel = 0
		keyCapBox.Active = false
		keyCapBox.Parent = card
		addCorner(keyCapBox, 7)
		if not interactive then
			addBorderStroke(keyCapBox, COL_BORDER_STRONG, 1, 0.20)
		end

		local keyLbl = Instance.new("TextLabel")
		keyLbl.Size = UDim2.new(1, -8, 1, 0)
		keyLbl.Position = UDim2.fromOffset(4, 0)
		keyLbl.BackgroundTransparency = 1
		keyLbl.Font = Enum.Font.GothamBlack
		keyLbl.Text = spec.keycap
		keyLbl.TextSize = 13
		keyLbl.TextScaled = true
		keyLbl.TextColor3 = if interactive then COL_DARK_INK else COL_TEXT
		keyLbl.Parent = keyCapBox

		local keyTc = Instance.new("UITextSizeConstraint")
		keyTc.MinTextSize = 10
		keyTc.MaxTextSize = 13
		keyTc.Parent = keyLbl

		local actionLbl = Instance.new("TextLabel")
		actionLbl.Size = UDim2.new(1, -126, 0, 20)
		actionLbl.Position = UDim2.fromOffset(120, 14)
		actionLbl.BackgroundTransparency = 1
		actionLbl.Font = Enum.Font.GothamBlack
		actionLbl.Text = spec.action
		actionLbl.TextSize = 13
		actionLbl.TextColor3 = COL_TEXT
		actionLbl.TextXAlignment = Enum.TextXAlignment.Left
		actionLbl.TextTruncate = Enum.TextTruncate.AtEnd
		actionLbl.Parent = card

		local subLbl = Instance.new("TextLabel")
		subLbl.Size = UDim2.new(1, -126, 0, 18)
		subLbl.Position = UDim2.fromOffset(120, 36)
		subLbl.BackgroundTransparency = 1
		subLbl.Font = Enum.Font.GothamMedium
		subLbl.Text = spec.sub
		subLbl.TextSize = 11
		subLbl.TextColor3 = COL_SUBTEXT
		subLbl.TextXAlignment = Enum.TextXAlignment.Left
		subLbl.TextTruncate = Enum.TextTruncate.AtEnd
		subLbl.Parent = card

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

	-- 3. Bottom Vehicle Smash Power Tiers Strip (T1 > T2 > T3 > T4 > T5 > T6)
	local tierStrip = Instance.new("Frame")
	tierStrip.Name = "SmashTierColorStrip"
	tierStrip.Size = UDim2.new(1, 0, 0, 60)
	tierStrip.Position = UDim2.fromOffset(0, 406)
	tierStrip.BackgroundColor3 = COL_SURFACE_ELEVATED
	tierStrip.BorderSizePixel = 0
	tierStrip.Parent = guidePage
	addCorner(tierStrip, 9)
	addBorderStroke(tierStrip, COL_BORDER, 1, 0.22)
	addLeftAccentBar(tierStrip, COL_GOLD, 10)

	local tierTitle = Instance.new("TextLabel")
	tierTitle.Size = UDim2.fromOffset(220, 60)
	tierTitle.Position = UDim2.fromOffset(16, 0)
	tierTitle.BackgroundTransparency = 1
	tierTitle.Font = Enum.Font.GothamBlack
	tierTitle.Text = "VEHICLE SMASH POWER TIERS"
	tierTitle.TextSize = 13
	tierTitle.TextColor3 = COL_TEXT
	tierTitle.TextXAlignment = Enum.TextXAlignment.Left
	tierTitle.Parent = tierStrip

	local chipsRow = Instance.new("Frame")
	chipsRow.Size = UDim2.fromOffset(690, 36)
	chipsRow.Position = UDim2.fromOffset(248, 12)
	chipsRow.BackgroundTransparency = 1
	chipsRow.Parent = tierStrip

	local chipsLayout = Instance.new("UIListLayout")
	chipsLayout.FillDirection = Enum.FillDirection.Horizontal
	chipsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	chipsLayout.Padding = UDim.new(0, 10)
	chipsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	chipsLayout.Parent = chipsRow

	for t = 1, 6 do
		local chip = Instance.new("Frame")
		chip.Name = "TierChip_" .. tostring(t)
		chip.LayoutOrder = t * 2 - 1
		chip.Size = UDim2.fromOffset(92, 32)
		chip.BackgroundColor3 = if t == 6 then COL_GOLD else COL_SURFACE_PRIMARY
		chip.BorderSizePixel = 0
		chip.Parent = chipsRow
		addCorner(chip, 6)
		if t < 6 then
			addBorderStroke(chip, if t >= 4 then COL_GOLD else COL_BORDER_STRONG, 1, 0.22)
		end

		local chipTxt = Instance.new("TextLabel")
		chipTxt.Size = UDim2.fromScale(1, 1)
		chipTxt.BackgroundTransparency = 1
		chipTxt.Font = Enum.Font.GothamBlack
		chipTxt.Text = "TIER " .. tostring(t)
		chipTxt.TextSize = 12
		chipTxt.TextColor3 = if t == 6 then COL_DARK_INK else COL_TEXT
		chipTxt.Parent = chip

		if t < 6 then
			local arrowLbl = Instance.new("TextLabel")
			arrowLbl.LayoutOrder = t * 2
			arrowLbl.Size = UDim2.fromOffset(10, 32)
			arrowLbl.BackgroundTransparency = 1
			arrowLbl.Font = Enum.Font.GothamBlack
			arrowLbl.Text = ">"
			arrowLbl.TextSize = 13
			arrowLbl.TextColor3 = COL_MUTED
			arrowLbl.Parent = chipsRow
		end
	end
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

local function createRewardPill(parent: Instance, order: number, text: string, highlightFill: boolean?)
	local pill = Instance.new("Frame")
	pill.LayoutOrder = order
	pill.AutomaticSize = Enum.AutomaticSize.X
	pill.Size = UDim2.fromOffset(0, 22)
	pill.BackgroundColor3 = if highlightFill then COL_GOLD else COL_SURFACE_PRIMARY
	pill.BorderSizePixel = 0
	pill.Parent = parent
	addCorner(pill, 5)
	if not highlightFill then
		addBorderStroke(pill, COL_BORDER, 1, 0.22)
	end

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = pill

	local lbl = Instance.new("TextLabel")
	lbl.AutomaticSize = Enum.AutomaticSize.X
	lbl.Size = UDim2.fromOffset(0, 22)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBold
	lbl.Text = text
	lbl.TextSize = 11
	lbl.TextColor3 = if highlightFill then COL_DARK_INK else COL_TEXT
	lbl.Parent = pill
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
		bannerNextPrizeLabel.Text = string.format("NEXT MILESTONE: %s  --  %s", nextTitleAttr, nextPrizeAttr)
	else
		bannerNextPrizeLabel.Text = "CLEAR WAVES, DEFEAT ALIENS & COMPLETE STORY ARCS TO RANK UP TO LV.100"
	end

	if curLevel >= 100 or xpReq <= 0 then
		xpFill.Size = UDim2.fromScale(1, 1)
		xpValueLabel.Text = "MAX RANK 100 ACHIEVED // APEX SAVIOR OF IRONHAVEN"
	else
		local ratio = math.clamp(curXP / math.max(1, xpReq), 0, 1)
		xpFill.Size = UDim2.fromScale(math.max(0.03, ratio), 1)
		xpValueLabel.Text = string.format("%s / %s XP TO LV. %d", formatCommas(curXP), formatCommas(xpReq), curLevel + 1)
	end

	if unclaimedTotal > 0 then
		claimAllBtn.BackgroundColor3 = COL_GOLD
		claimAllBtn.TextColor3 = COL_DARK_INK
		claimAllBtn.Text = string.format("CLAIM ALL READY (%d)", unclaimedTotal)
		claimAllStroke.Color = COL_GOLD_BRIGHT
		claimAllStroke.Transparency = 0.08
	else
		claimAllBtn.BackgroundColor3 = COL_SURFACE_PRIMARY
		claimAllBtn.TextColor3 = COL_MUTED
		claimAllBtn.Text = "ALL PRIZES CLAIMED"
		claimAllStroke.Color = COL_BORDER
		claimAllStroke.Transparency = 0.30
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
		card.Size = UDim2.new(1, 0, 0, 80)
		card.BackgroundColor3 = COL_SURFACE_ELEVATED
		card.BorderSizePixel = 0
		card.Parent = roadmapScroll
		addCorner(card, 9)
		addBorderStroke(
			card,
			if canClaim then COL_GOLD elseif isClaimed then COL_EMERALD else COL_BORDER,
			if canClaim then 1.5 else 1.0,
			if canClaim then 0.06 else 0.24
		)
		if canClaim or hasGear then
			addLeftAccentBar(card, if isClaimed then COL_EMERALD else COL_GOLD, 10)
		end

		-- Level Badge Box
		local lvlBadge = Instance.new("Frame")
		lvlBadge.Size = UDim2.fromOffset(70, 56)
		lvlBadge.Position = UDim2.fromOffset(14, 12)
		lvlBadge.BackgroundColor3 = COL_SURFACE_PRIMARY
		lvlBadge.BorderSizePixel = 0
		lvlBadge.Parent = card
		addCorner(lvlBadge, 8)
		addBorderStroke(lvlBadge, if canClaim then COL_GOLD else COL_BORDER, 1, 0.22)

		local lvlTop = Instance.new("TextLabel")
		lvlTop.Size = UDim2.new(1, 0, 0, 16)
		lvlTop.Position = UDim2.fromOffset(0, 6)
		lvlTop.BackgroundTransparency = 1
		lvlTop.Font = Enum.Font.GothamBold
		lvlTop.Text = string.upper(tierName)
		lvlTop.TextSize = 10
		lvlTop.TextColor3 = tierCol
		lvlTop.Parent = lvlBadge

		local lvlNum = Instance.new("TextLabel")
		lvlNum.Size = UDim2.new(1, 0, 0, 26)
		lvlNum.Position = UDim2.fromOffset(0, 24)
		lvlNum.BackgroundTransparency = 1
		lvlNum.Font = Enum.Font.GothamBlack
		lvlNum.Text = "LV." .. tostring(targetLvl)
		lvlNum.TextSize = 17
		lvlNum.TextColor3 = COL_TEXT
		lvlNum.Parent = lvlBadge

		-- Title + Prize Pills + Progress Bar
		local titleLbl = Instance.new("TextLabel")
		titleLbl.Size = UDim2.new(1, -264, 0, 20)
		titleLbl.Position = UDim2.fromOffset(96, 8)
		titleLbl.BackgroundTransparency = 1
		titleLbl.Font = Enum.Font.GothamBlack
		titleLbl.Text = tostring(m.Title or ("LV." .. tostring(targetLvl) .. " CRATE"))
		titleLbl.TextSize = 14
		titleLbl.TextColor3 = COL_TEXT
		titleLbl.TextXAlignment = Enum.TextXAlignment.Left
		titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		titleLbl.Parent = card

		local pillsRow = Instance.new("Frame")
		pillsRow.Size = UDim2.new(1, -264, 0, 24)
		pillsRow.Position = UDim2.fromOffset(96, 30)
		pillsRow.BackgroundTransparency = 1
		pillsRow.Parent = card

		local pillsLayout = Instance.new("UIListLayout")
		pillsLayout.FillDirection = Enum.FillDirection.Horizontal
		pillsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		pillsLayout.Padding = UDim.new(0, 6)
		pillsLayout.SortOrder = Enum.SortOrder.LayoutOrder
		pillsLayout.Parent = pillsRow

		if hasGear then
			local kindTag = tostring(m.GearKind or "GEAR")
			local prefix = if kindTag == "ArmorVest"
				then "VEST: "
				elseif kindTag == "Weapon" then "WEAPON: "
				elseif kindTag == "Vehicle" then "VEHICLE: "
				else "GEAR: "
			createRewardPill(pillsRow, 1, prefix .. tostring(m.GearName), true)
		end
		createRewardPill(pillsRow, 2, "+$" .. formatCommas(tonumber(m.CashReward) or 0), false)
		createRewardPill(pillsRow, 3, "+" .. tostring(tonumber(m.CoreReward) or 0) .. " CORES", false)

		local pTrack = Instance.new("Frame")
		pTrack.Size = UDim2.new(1, -272, 0, 8)
		pTrack.Position = UDim2.fromOffset(96, 61)
		pTrack.BackgroundColor3 = COL_SURFACE_TRACK
		pTrack.BorderSizePixel = 0
		pTrack.Parent = card
		addCorner(pTrack, 4)

		local prog = math.clamp(tonumber(m.Progress) or (curLevel / targetLvl), 0, 1)
		local pFill = Instance.new("Frame")
		pFill.Size = UDim2.fromScale(if prog > 0 then math.max(0.03, prog) else 0, 1)
		pFill.BackgroundColor3 = if isClaimed then COL_EMERALD else COL_GOLD
		pFill.BorderSizePixel = 0
		pFill.Parent = pTrack
		addCorner(pFill, 4)

		-- Action Button
		local actionBtn = Instance.new("TextButton")
		actionBtn.Name = "ClaimActionButton"
		actionBtn.AnchorPoint = Vector2.new(1, 0.5)
		actionBtn.Position = UDim2.new(1, -12, 0.5, 0)
		actionBtn.Size = UDim2.fromOffset(142, 42)
		actionBtn.BorderSizePixel = 0
		actionBtn.Font = Enum.Font.GothamBlack
		actionBtn.TextSize = 13
		actionBtn.AutoButtonColor = canClaim
		actionBtn.Parent = card
		addCorner(actionBtn, 8)

		if canClaim then
			actionBtn.BackgroundColor3 = COL_GOLD
			actionBtn.TextColor3 = COL_DARK_INK
			actionBtn.Text = "CLAIM PRIZE"
			addBorderStroke(actionBtn, COL_GOLD_BRIGHT, 1, 0.12)
			local milestoneId = tostring(m.Id)
			actionBtn.Activated:Connect(function()
				invokeClaimPrize("LevelMilestone", milestoneId)
			end)
		elseif isClaimed then
			actionBtn.BackgroundColor3 = COL_SURFACE_PRIMARY
			actionBtn.TextColor3 = COL_EMERALD
			actionBtn.Text = "CLAIMED"
			addBorderStroke(actionBtn, COL_EMERALD, 1, 0.35)
		else
			actionBtn.BackgroundColor3 = COL_SURFACE_PRIMARY
			actionBtn.TextColor3 = COL_MUTED
			actionBtn.Text = string.format("LV. %d / %d", math.min(curLevel, targetLvl), targetLvl)
			addBorderStroke(actionBtn, COL_BORDER, 1, 0.35)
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
		fb.Button.BackgroundColor3 = if active then COL_SURFACE_HOVER else COL_SURFACE_ELEVATED
		fb.Stroke.Color = if active then COL_GOLD else COL_BORDER
		fb.Stroke.Thickness = if active then 1.5 else 1.0
		fb.Stroke.Transparency = if active then 0.08 else 0.25
		fb.Button.TextColor3 = if active then COL_TEXT else COL_SUBTEXT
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
			card.BackgroundColor3 = COL_SURFACE_ELEVATED
			card.BorderSizePixel = 0
			card.Parent = trophiesScroll
			addCorner(card, 9)
			addBorderStroke(
				card,
				if canClaim then COL_GOLD elseif isClaimed then COL_EMERALD else COL_BORDER,
				if canClaim then 1.5 else 1.0,
				if canClaim then 0.06 else 0.24
			)

			-- Medal Emblem Badge
			local medalOuter = Instance.new("Frame")
			medalOuter.Size = UDim2.fromOffset(56, 76)
			medalOuter.Position = UDim2.fromOffset(12, 14)
			medalOuter.BackgroundColor3 = COL_SURFACE_PRIMARY
			medalOuter.BorderSizePixel = 0
			medalOuter.Parent = card
			addCorner(medalOuter, 8)
			addBorderStroke(medalOuter, if canClaim then COL_GOLD else COL_BORDER, 1, 0.22)

			local diamond = Instance.new("Frame")
			diamond.AnchorPoint = Vector2.new(0.5, 0.5)
			diamond.Position = UDim2.new(0.5, 0, 0, 28)
			diamond.Size = UDim2.fromOffset(24, 24)
			diamond.Rotation = 45
			diamond.BackgroundColor3 = tierCol
			diamond.BackgroundTransparency = if (canClaim or isClaimed) then 0.05 else 0.42
			diamond.BorderSizePixel = 0
			diamond.Parent = medalOuter
			addCorner(diamond, 4)

			local innerCore = Instance.new("Frame")
			innerCore.AnchorPoint = Vector2.new(0.5, 0.5)
			innerCore.Position = UDim2.fromScale(0.5, 0.5)
			innerCore.Size = UDim2.fromOffset(10, 10)
			innerCore.BackgroundColor3 = COL_SURFACE_PRIMARY
			innerCore.BorderSizePixel = 0
			innerCore.Parent = diamond
			addCorner(innerCore, 2)

			local tierTag = Instance.new("TextLabel")
			tierTag.Size = UDim2.new(1, -4, 0, 16)
			tierTag.Position = UDim2.fromOffset(2, 55)
			tierTag.BackgroundTransparency = 1
			tierTag.Font = Enum.Font.GothamBold
			tierTag.Text = string.upper(tierName)
			tierTag.TextSize = 10
			tierTag.TextColor3 = tierCol
			tierTag.Parent = medalOuter

			-- Trophy Info
			local titleLbl = Instance.new("TextLabel")
			titleLbl.Size = UDim2.new(1, -204, 0, 20)
			titleLbl.Position = UDim2.fromOffset(78, 10)
			titleLbl.BackgroundTransparency = 1
			titleLbl.Font = Enum.Font.GothamBlack
			titleLbl.Text = tostring(ach.Title or "Trophy")
			titleLbl.TextSize = 14
			titleLbl.TextColor3 = COL_TEXT
			titleLbl.TextXAlignment = Enum.TextXAlignment.Left
			titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
			titleLbl.Parent = card

			local descLbl = Instance.new("TextLabel")
			descLbl.Size = UDim2.new(1, -204, 0, 18)
			descLbl.Position = UDim2.fromOffset(78, 30)
			descLbl.BackgroundTransparency = 1
			descLbl.Font = Enum.Font.GothamMedium
			descLbl.Text = tostring(ach.Description or "")
			descLbl.TextSize = 11
			descLbl.TextColor3 = COL_SUBTEXT
			descLbl.TextXAlignment = Enum.TextXAlignment.Left
			descLbl.TextTruncate = Enum.TextTruncate.AtEnd
			descLbl.Parent = card

			local rewardLbl = Instance.new("TextLabel")
			rewardLbl.Size = UDim2.new(1, -204, 0, 18)
			rewardLbl.Position = UDim2.fromOffset(78, 50)
			rewardLbl.BackgroundTransparency = 1
			rewardLbl.Font = Enum.Font.GothamBold
			rewardLbl.Text = string.format(
				"+$%s CASH  |  +%d CORES",
				formatCommas(tonumber(ach.CashReward) or 0),
				tonumber(ach.CoreReward) or 0
			)
			rewardLbl.TextSize = 11
			rewardLbl.TextColor3 = COL_GOLD
			rewardLbl.TextXAlignment = Enum.TextXAlignment.Left
			rewardLbl.Parent = card

			local pTrack = Instance.new("Frame")
			pTrack.Size = UDim2.new(1, -208, 0, 14)
			pTrack.Position = UDim2.fromOffset(78, 74)
			pTrack.BackgroundColor3 = COL_SURFACE_TRACK
			pTrack.BorderSizePixel = 0
			pTrack.Parent = card
			addCorner(pTrack, 4)

			local pFill = Instance.new("Frame")
			pFill.Size = UDim2.fromScale(if prog > 0 then math.max(0.05, prog) else 0, 1)
			pFill.BackgroundColor3 = if isClaimed then COL_EMERALD else COL_GOLD
			pFill.BorderSizePixel = 0
			pFill.Parent = pTrack
			addCorner(pFill, 4)

			local pTxt = Instance.new("TextLabel")
			pTxt.Size = UDim2.fromScale(1, 1)
			pTxt.BackgroundTransparency = 1
			pTxt.Font = Enum.Font.GothamBlack
			pTxt.Text = string.format("%s / %s", formatCommas(math.min(curVal, goalVal)), formatCommas(goalVal))
			pTxt.TextSize = 10
			pTxt.TextColor3 = COL_TEXT
			pTxt.TextStrokeColor3 = COL_RECESSED
			pTxt.TextStrokeTransparency = 0.45
			pTxt.Parent = pTrack

			-- Claim Button
			local claimBtn = Instance.new("TextButton")
			claimBtn.AnchorPoint = Vector2.new(1, 0.5)
			claimBtn.Position = UDim2.new(1, -10, 0.5, 0)
			claimBtn.Size = UDim2.fromOffset(106, 40)
			claimBtn.BorderSizePixel = 0
			claimBtn.Font = Enum.Font.GothamBlack
			claimBtn.TextSize = 12
			claimBtn.AutoButtonColor = canClaim
			claimBtn.Parent = card
			addCorner(claimBtn, 7)

			if canClaim then
				claimBtn.BackgroundColor3 = COL_GOLD
				claimBtn.TextColor3 = COL_DARK_INK
				claimBtn.Text = "CLAIM"
				addBorderStroke(claimBtn, COL_GOLD_BRIGHT, 1, 0.12)
				local achId = tostring(ach.Id)
				claimBtn.Activated:Connect(function()
					invokeClaimPrize("Achievement", achId)
				end)
			elseif isClaimed then
				claimBtn.BackgroundColor3 = COL_SURFACE_PRIMARY
				claimBtn.TextColor3 = COL_EMERALD
				claimBtn.Text = "CLAIMED"
				addBorderStroke(claimBtn, COL_EMERALD, 1, 0.35)
			else
				claimBtn.BackgroundColor3 = COL_SURFACE_PRIMARY
				claimBtn.TextColor3 = COL_MUTED
				claimBtn.Text = string.format("%d%%", math.floor(prog * 100))
				addBorderStroke(claimBtn, COL_BORDER, 1, 0.35)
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
		local silColor = if isCompleted then COL_EMERALD elseif isSelected then COL_GOLD else COL_SUBTEXT

		local card = Instance.new("Frame")
		card.Name = "StoryArcCard_" .. arcId
		card.LayoutOrder = tonumber(arc.Order) or idx
		card.Size = UDim2.new(1, 0, 0, 150)
		card.BackgroundColor3 = COL_SURFACE_ELEVATED
		card.BorderSizePixel = 0
		card.Parent = chroniclesScroll
		addCorner(card, 10)
		addBorderStroke(
			card,
			if isSelected then COL_GOLD elseif isCompleted then COL_EMERALD else COL_BORDER,
			if isSelected then 1.5 else 1.0,
			if isSelected then 0.08 else 0.24
		)
		if isSelected then
			addLeftAccentBar(card, COL_GOLD, 10)
		end

		-- NPC Portrait & Callsign Box
		local portraitBox = Instance.new("Frame")
		portraitBox.Size = UDim2.fromOffset(132, 126)
		portraitBox.Position = UDim2.fromOffset(14, 12)
		portraitBox.BackgroundColor3 = COL_SURFACE_PRIMARY
		portraitBox.BorderSizePixel = 0
		portraitBox.Parent = card
		addCorner(portraitBox, 8)
		addBorderStroke(portraitBox, COL_BORDER, 1, 0.22)

		local headIcon = Instance.new("Frame")
		headIcon.AnchorPoint = Vector2.new(0.5, 0)
		headIcon.Position = UDim2.new(0.5, 0, 0, 14)
		headIcon.Size = UDim2.fromOffset(22, 22)
		headIcon.BackgroundColor3 = silColor
		headIcon.BorderSizePixel = 0
		headIcon.Parent = portraitBox
		addCorner(headIcon, 11)

		local visor = Instance.new("Frame")
		visor.AnchorPoint = Vector2.new(0.5, 0.5)
		visor.Position = UDim2.new(0.5, 0, 0.45, 0)
		visor.Size = UDim2.fromOffset(14, 5)
		visor.BackgroundColor3 = COL_SURFACE_PRIMARY
		visor.BorderSizePixel = 0
		visor.Parent = headIcon
		addCorner(visor, 2)

		local shouldersIcon = Instance.new("Frame")
		shouldersIcon.AnchorPoint = Vector2.new(0.5, 0)
		shouldersIcon.Position = UDim2.new(0.5, 0, 0, 40)
		shouldersIcon.Size = UDim2.fromOffset(44, 20)
		shouldersIcon.BackgroundColor3 = silColor
		shouldersIcon.BackgroundTransparency = 0.25
		shouldersIcon.BorderSizePixel = 0
		shouldersIcon.Parent = portraitBox
		addCorner(shouldersIcon, 7)

		local callsignLbl = Instance.new("TextLabel")
		callsignLbl.Size = UDim2.new(1, -10, 0, 28)
		callsignLbl.Position = UDim2.fromOffset(5, 68)
		callsignLbl.BackgroundTransparency = 1
		callsignLbl.Font = Enum.Font.GothamBlack
		callsignLbl.Text = tostring(arc.Callsign or arcId)
		callsignLbl.TextSize = 10
		callsignLbl.TextWrapped = true
		callsignLbl.TextColor3 = if isSelected then COL_GOLD else COL_TEXT
		callsignLbl.Parent = portraitBox

		local roleLbl = Instance.new("TextLabel")
		roleLbl.Size = UDim2.new(1, -10, 0, 18)
		roleLbl.Position = UDim2.fromOffset(5, 100)
		roleLbl.BackgroundTransparency = 1
		roleLbl.Font = Enum.Font.GothamMedium
		roleLbl.Text = tostring(arc.NPCRole or "")
		roleLbl.TextSize = 9
		roleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		roleLbl.TextColor3 = COL_SUBTEXT
		roleLbl.Parent = portraitBox

		-- Arc Header + Passive Bonus Badge + SET ACTIVE Button
		local arcTitleLbl = Instance.new("TextLabel")
		arcTitleLbl.Size = UDim2.new(0, 330, 0, 22)
		arcTitleLbl.Position = UDim2.fromOffset(158, 10)
		arcTitleLbl.BackgroundTransparency = 1
		arcTitleLbl.Font = Enum.Font.GothamBlack
		arcTitleLbl.Text = tostring(arc.Title or arcId)
		arcTitleLbl.TextSize = 15
		arcTitleLbl.TextColor3 = COL_TEXT
		arcTitleLbl.TextXAlignment = Enum.TextXAlignment.Left
		arcTitleLbl.TextTruncate = Enum.TextTruncate.AtEnd
		arcTitleLbl.Parent = card

		local bonusBadge = Instance.new("Frame")
		bonusBadge.Size = UDim2.new(1, -356, 0, 22)
		bonusBadge.Position = UDim2.fromOffset(158, 34)
		bonusBadge.BackgroundColor3 = COL_SURFACE_PRIMARY
		bonusBadge.BorderSizePixel = 0
		bonusBadge.Parent = card
		addCorner(bonusBadge, 6)
		addBorderStroke(bonusBadge, if isCompleted then COL_EMERALD else COL_BORDER, 1, 0.25)

		local bonusLbl = Instance.new("TextLabel")
		bonusLbl.Size = UDim2.new(1, -14, 1, 0)
		bonusLbl.Position = UDim2.fromOffset(8, 0)
		bonusLbl.BackgroundTransparency = 1
		bonusLbl.Font = Enum.Font.GothamBold
		local statusPrefix = if isCompleted then "ACTIVE BONUS: " else "ARC BONUS (CLEAR CH.4): "
		bonusLbl.Text = statusPrefix .. tostring(arc.PassiveBonusText or "")
		bonusLbl.TextSize = 11
		bonusLbl.TextColor3 = if isCompleted then COL_EMERALD else COL_SUBTEXT
		bonusLbl.TextXAlignment = Enum.TextXAlignment.Left
		bonusLbl.TextTruncate = Enum.TextTruncate.AtEnd
		bonusLbl.Parent = bonusBadge

		local selectArcBtn = Instance.new("TextButton")
		selectArcBtn.Name = "SelectStoryArcButton"
		selectArcBtn.AnchorPoint = Vector2.new(1, 0)
		selectArcBtn.Position = UDim2.new(1, -12, 0, 12)
		selectArcBtn.Size = UDim2.fromOffset(176, 38)
		selectArcBtn.BorderSizePixel = 0
		selectArcBtn.Font = Enum.Font.GothamBlack
		selectArcBtn.TextSize = 12
		selectArcBtn.Parent = card
		addCorner(selectArcBtn, 7)

		if isSelected then
			selectArcBtn.BackgroundColor3 = COL_GOLD
			selectArcBtn.TextColor3 = COL_DARK_INK
			selectArcBtn.Text = "ACTIVE STORY ARC"
			selectArcBtn.AutoButtonColor = false
			addBorderStroke(selectArcBtn, COL_GOLD_BRIGHT, 1, 0.12)
		else
			selectArcBtn.BackgroundColor3 = COL_SURFACE_PRIMARY
			selectArcBtn.TextColor3 = COL_TEXT
			selectArcBtn.Text = "TRACK STORY ARC"
			selectArcBtn.AutoButtonColor = true
			addBorderStroke(selectArcBtn, COL_BORDER_STRONG, 1, 0.22)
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
		chaptersRow.Size = UDim2.new(1, -170, 0, 74)
		chaptersRow.Position = UDim2.fromOffset(158, 64)
		chaptersRow.BackgroundTransparency = 1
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
				then COL_EMERALD
				elseif chStatus == "Active" then COL_GOLD
				else COL_MUTED
			local chBorderCol = if chStatus == "Cleared"
				then COL_EMERALD
				elseif chStatus == "Active" then COL_GOLD
				else COL_BORDER

			local chNode = Instance.new("Frame")
			chNode.Name = "Chapter_" .. tostring(chIdx)
			chNode.LayoutOrder = chIdx * 2 - 1
			chNode.Size = UDim2.fromOffset(178, 72)
			chNode.BackgroundColor3 = COL_SURFACE_PRIMARY
			chNode.BorderSizePixel = 0
			chNode.Parent = chaptersRow
			addCorner(chNode, 7)
			addBorderStroke(chNode, chBorderCol, 1, if chStatus == "Locked" then 0.35 else 0.16)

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
			chTag.Parent = chNode

			local chTitle = Instance.new("TextLabel")
			chTitle.Size = UDim2.new(1, -12, 0, 17)
			chTitle.Position = UDim2.fromOffset(6, 21)
			chTitle.BackgroundTransparency = 1
			chTag.TextTruncate = Enum.TextTruncate.AtEnd
			chTitle.Font = Enum.Font.GothamBold
			chTitle.Text = tostring(ch.Title or ("Chapter " .. tostring(chIdx)))
			chTitle.TextSize = 11
			chTitle.TextColor3 = COL_TEXT
			chTitle.TextXAlignment = Enum.TextXAlignment.Left
			chTitle.TextTruncate = Enum.TextTruncate.AtEnd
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
			chObj.Parent = chNode

			if chIdx < 4 then
				local linkLbl = Instance.new("TextLabel")
				linkLbl.LayoutOrder = chIdx * 2
				linkLbl.Size = UDim2.fromOffset(8, 72)
				linkLbl.BackgroundTransparency = 1
				linkLbl.Font = Enum.Font.GothamBlack
				linkLbl.Text = ">"
				linkLbl.TextSize = 12
				linkLbl.TextColor3 = COL_MUTED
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
toastHost.Size = UDim2.fromOffset(236, 52)
toastHost.BackgroundTransparency = 1
toastHost.Active = false
toastHost.Parent = screenGui

local toastCard = Instance.new("TextButton")
toastCard.Name = "AwardUnlockedToastCard"
toastCard.Position = UDim2.fromOffset(-260, 0)
toastCard.Size = UDim2.fromScale(1, 1)
toastCard.BackgroundColor3 = COL_SURFACE_PRIMARY
toastCard.BackgroundTransparency = 0.06
toastCard.BorderSizePixel = 0
toastCard.AutoButtonColor = true
toastCard.Text = ""
toastCard.Visible = false
toastCard.Parent = toastHost
addCorner(toastCard, 8)
local toastStroke = addBorderStroke(toastCard, COL_BORDER, 1, 0.20)
local toastLeftBar = addLeftAccentBar(toastCard, COL_GOLD, 8)

local toastHeaderLbl = Instance.new("TextLabel")
toastHeaderLbl.Size = UDim2.new(1, -22, 0, 15)
toastHeaderLbl.Position = UDim2.fromOffset(12, 7)
toastHeaderLbl.BackgroundTransparency = 1
toastHeaderLbl.Font = Enum.Font.GothamBold
toastHeaderLbl.Text = "REWARD READY [J]"
toastHeaderLbl.TextSize = 10
toastHeaderLbl.TextColor3 = COL_GOLD
toastHeaderLbl.TextXAlignment = Enum.TextXAlignment.Left
toastHeaderLbl.TextTruncate = Enum.TextTruncate.AtEnd
toastHeaderLbl.Parent = toastCard

local toastTitleLbl = Instance.new("TextLabel")
toastTitleLbl.Size = UDim2.new(1, -22, 0, 20)
toastTitleLbl.Position = UDim2.fromOffset(12, 24)
toastTitleLbl.BackgroundTransparency = 1
toastTitleLbl.Font = Enum.Font.GothamBlack
toastTitleLbl.Text = "LV.5 RECON CRATE"
toastTitleLbl.TextSize = 13
toastTitleLbl.TextColor3 = COL_TEXT
toastTitleLbl.TextXAlignment = Enum.TextXAlignment.Left
toastTitleLbl.TextTruncate = Enum.TextTruncate.AtEnd
toastTitleLbl.Parent = toastCard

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
	-- Avoid duplicate banner when GameHUD already handles MilestoneUnlocked compact toast
	if playerGui:FindFirstChild("WorldOfDestructionHUD") ~= nil then
		table.clear(toastQueue)
		return
	end
	toastAnimating = true
	local item = table.remove(toastQueue, 1) :: { [string]: any }

	local kind = tostring(item.Kind or "Achievement")
	activeToastTargetTab = if kind == "LevelMilestone" then "Roadmap" else "Trophies"

	toastStroke.Color = COL_BORDER
	toastLeftBar.BackgroundColor3 = COL_GOLD
	toastHeaderLbl.Text = if kind == "LevelMilestone" then "MILESTONE READY [J]" else "TROPHY UNLOCKED [J]"
	toastTitleLbl.Text = tostring(item.Title or "Commander Reward")

	toastCard.Position = UDim2.fromOffset(-260, 0)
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
				{ Position = UDim2.fromOffset(-260, 0) }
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
-- High-Contrast NPC Radio / Field Briefing Dialogue Card (Player Attribute Driven)
--   Attributes:
--     * ActiveNPCDialogueSpeaker : string (e.g. "CAPT. MORALES // GOLD RESERVE")
--     * ActiveNPCDialogueText    : string (concise mission briefing / story line)
--     * ActiveNPCDialogueAccent  : string? ("EMERALD" | "GOLD" | "CYAN")
--     * ActiveNPCDialogueStamp   : number (increments on each new NPC briefing)
--   Auto-dismisses after 4.2s or 1 tap on "GOT IT!" and NEVER covers center crosshair!
--------------------------------------------------------------------------------
do
	local NPC_CARD_REST_POS = UDim2.new(0.5, 0, 1, -84)
	local NPC_CARD_HIDDEN_POS = UDim2.new(0.5, 0, 1, 24)
	local NPC_DIALOGUE_DURATION_SEC = 4.2

	local npcCard = Instance.new("Frame")
	npcCard.Name = "NPCDialogueRadioCard"
	npcCard.AnchorPoint = Vector2.new(0.5, 1)
	npcCard.Position = NPC_CARD_HIDDEN_POS
	npcCard.Size = UDim2.fromOffset(476, 88)
	npcCard.BackgroundColor3 = COL_SURFACE_PRIMARY
	npcCard.BackgroundTransparency = 0.04
	npcCard.BorderSizePixel = 0
	npcCard.Active = true
	npcCard.Visible = false
	npcCard.ZIndex = 18
	npcCard.Parent = screenGui
	addCorner(npcCard, 10)
	local npcCardStroke = addBorderStroke(npcCard, COL_EMERALD, 1.5, 0.12)
	local npcLeftBar = addLeftAccentBar(npcCard, COL_EMERALD, 10)

	-- Stylized Tactical NPC Portrait Box (matches Tab 3 Story Arc silhouette style)
	local avatarBox = Instance.new("Frame")
	avatarBox.Name = "NPCPortraitBox"
	avatarBox.Size = UDim2.fromOffset(52, 64)
	avatarBox.Position = UDim2.fromOffset(12, 12)
	avatarBox.BackgroundColor3 = COL_SURFACE_ELEVATED
	avatarBox.BorderSizePixel = 0
	avatarBox.ZIndex = 19
	avatarBox.Parent = npcCard
	addCorner(avatarBox, 8)
	local avatarStroke = addBorderStroke(avatarBox, COL_BORDER_STRONG, 1, 0.20)

	local avatarHead = Instance.new("Frame")
	avatarHead.AnchorPoint = Vector2.new(0.5, 0)
	avatarHead.Position = UDim2.new(0.5, 0, 0, 9)
	avatarHead.Size = UDim2.fromOffset(16, 16)
	avatarHead.BackgroundColor3 = COL_EMERALD
	avatarHead.BorderSizePixel = 0
	avatarHead.ZIndex = 20
	avatarHead.Parent = avatarBox
	addCorner(avatarHead, 8)

	local avatarVisor = Instance.new("Frame")
	avatarVisor.AnchorPoint = Vector2.new(0.5, 0.5)
	avatarVisor.Position = UDim2.new(0.5, 0, 0.46, 0)
	avatarVisor.Size = UDim2.fromOffset(10, 4)
	avatarVisor.BackgroundColor3 = COL_SURFACE_PRIMARY
	avatarVisor.BorderSizePixel = 0
	avatarVisor.ZIndex = 21
	avatarVisor.Parent = avatarHead
	addCorner(avatarVisor, 2)

	local avatarShoulders = Instance.new("Frame")
	avatarShoulders.AnchorPoint = Vector2.new(0.5, 0)
	avatarShoulders.Position = UDim2.new(0.5, 0, 0, 28)
	avatarShoulders.Size = UDim2.fromOffset(30, 14)
	avatarShoulders.BackgroundColor3 = COL_EMERALD
	avatarShoulders.BackgroundTransparency = 0.22
	avatarShoulders.BorderSizePixel = 0
	avatarShoulders.ZIndex = 20
	avatarShoulders.Parent = avatarBox
	addCorner(avatarShoulders, 6)

	local radioTagLbl = Instance.new("TextLabel")
	radioTagLbl.Size = UDim2.new(1, -4, 0, 14)
	radioTagLbl.Position = UDim2.fromOffset(2, 46)
	radioTagLbl.BackgroundTransparency = 1
	radioTagLbl.Font = Enum.Font.GothamBlack
	radioTagLbl.Text = "RADIO"
	radioTagLbl.TextSize = 9
	radioTagLbl.TextColor3 = COL_EMERALD
	radioTagLbl.ZIndex = 20
	radioTagLbl.Parent = avatarBox

	-- Speaker Callsign Header + Concise Mission Briefing Body
	local speakerLbl = Instance.new("TextLabel")
	speakerLbl.Name = "SpeakerLabel"
	speakerLbl.Size = UDim2.new(1, -184, 0, 18)
	speakerLbl.Position = UDim2.fromOffset(74, 10)
	speakerLbl.BackgroundTransparency = 1
	speakerLbl.Font = Enum.Font.GothamBlack
	speakerLbl.Text = "RESISTANCE COMMS"
	speakerLbl.TextSize = 12
	speakerLbl.TextColor3 = COL_EMERALD
	speakerLbl.TextXAlignment = Enum.TextXAlignment.Left
	speakerLbl.TextTruncate = Enum.TextTruncate.AtEnd
	speakerLbl.ZIndex = 19
	speakerLbl.Parent = npcCard

	local dialogueLbl = Instance.new("TextLabel")
	dialogueLbl.Name = "DialogueTextLabel"
	dialogueLbl.Size = UDim2.new(1, -184, 0, 46)
	dialogueLbl.Position = UDim2.fromOffset(74, 29)
	dialogueLbl.BackgroundTransparency = 1
	dialogueLbl.Font = Enum.Font.GothamBold
	dialogueLbl.Text = ""
	dialogueLbl.TextSize = 13
	dialogueLbl.TextWrapped = true
	dialogueLbl.TextColor3 = COL_TEXT
	dialogueLbl.TextXAlignment = Enum.TextXAlignment.Left
	dialogueLbl.TextYAlignment = Enum.TextYAlignment.Top
	dialogueLbl.ZIndex = 19
	dialogueLbl.Parent = npcCard

	-- 1-Tap "GOT IT!" Dismiss Button (Kid & iPad Friendly)
	local gotItBtn = Instance.new("TextButton")
	gotItBtn.Name = "GotItDismissButton"
	gotItBtn.AnchorPoint = Vector2.new(1, 0.5)
	gotItBtn.Position = UDim2.new(1, -12, 0.5, -2)
	gotItBtn.Size = UDim2.fromOffset(90, 42)
	gotItBtn.BackgroundColor3 = COL_GOLD
	gotItBtn.BorderSizePixel = 0
	gotItBtn.AutoButtonColor = true
	gotItBtn.Font = Enum.Font.GothamBlack
	gotItBtn.Text = "GOT IT!"
	gotItBtn.TextSize = 13
	gotItBtn.TextColor3 = COL_DARK_INK
	gotItBtn.ZIndex = 20
	gotItBtn.Parent = npcCard
	addCorner(gotItBtn, 8)
	addBorderStroke(gotItBtn, COL_GOLD_BRIGHT, 1, 0.12)

	-- Thin Bottom 4.2s Countdown Progress Strip
	local timerTrack = Instance.new("Frame")
	timerTrack.Name = "AutoDismissTrack"
	timerTrack.AnchorPoint = Vector2.new(0, 1)
	timerTrack.Position = UDim2.new(0, 12, 1, -4)
	timerTrack.Size = UDim2.new(1, -24, 0, 3)
	timerTrack.BackgroundColor3 = COL_SURFACE_TRACK
	timerTrack.BorderSizePixel = 0
	timerTrack.ZIndex = 19
	timerTrack.Parent = npcCard
	addCorner(timerTrack, 2)

	local timerFill = Instance.new("Frame")
	timerFill.Name = "AutoDismissFill"
	timerFill.Size = UDim2.fromScale(1, 1)
	timerFill.BackgroundColor3 = COL_EMERALD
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
			return COL_SHIELD
		end
		return COL_EMERALD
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

		npcCardStroke.Color = accentCol
		npcLeftBar.BackgroundColor3 = accentCol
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

modalBackdrop.MouseButton1Click:Connect(function()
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

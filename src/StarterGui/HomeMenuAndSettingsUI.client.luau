--!strict
--[[
	HomeMenuAndSettingsUI.client.luau
	World of Destruction: Alien City Defense (Roblox)

	Walkable 3D Command Lobby HUD Strip, First-Deploy Story Cinema Trigger & Large-Text Couch-TV / Tablet Settings:
	  - Immediate Playable 3D Command Lobby on Join:
	      * Sets `HomeMenuActive = false`, `HomeMenuCameraActive = false`, `InCommandLobby = true`,
	        and `ActiveModal = ""` so players drop straight onto their feet inside HQ Command Lobby
	        Plaza facing the 3 x 4-Player Squad Matchmaking Booths and 4 Walk-Up Shop Rings!
	      * `HomeMenuOverlay` (`homeRoot`) stays hidden (`Visible = false`, `Active = false`). Any toggle
	        of `HomeMenuActive`, `ToggleHomeMenu`, `ToggleHomeMenuUI`, `[P]`, or `ButtonStart` (`Options`)
	        opens the clean, oversized `Settings` Modal without yanking players into a sky title trap.
	      * PS5 Touchpad virtual cursor remains completely free for clicking shop/upgrade UI buttons.
	  - Live 4-Player Squad Booth Status & Quick-Deploy Bar (bottom-center while `InCommandLobby == true`):
	      * Shows live Squad Booth occupancy & countdown (`SQUAD 1 [ 2 / 4 ] - STARTING IN 6s`) + big
	        `DEPLOY NOW` / `QUICK PLAY` CTA firing `Remotes.SquadDeployNow:FireServer()`.
	  - First-Deploy Story Cinema Architecture & Manual Replay:
	      * Joining the 3D Sky Command Lobby never auto-triggers the story movie prematurely in the lobby,
	        keeping weapon/car booths and 1-4 player Squad Pods immediately interactive.
	      * ViralRewardsAndRebirthUI launches the full 4-member Family Story Movie on the first deployment
	        of each session (`InCommandLobby: true -> false` / `HasDeployedOnce`), while Settings
	        `REPLAY INTRO MOVIE` sets `ForceReplayStoryCutscene = true` before `TriggerStoryCutscene = true`.
	  - Oversized 10-Foot PS5 TV & Tablet Typography across `Settings` and `Player Feedback` Modals:
	      * Headers `22px-26px`, row labels `16px-18px`, buttons `18px-20px`, Feedback labels `18px-22px`.
	      * Includes `RETURN TO LOBBY` (`ReturnToCommandLobby:FireServer()`), `REPLAY INTRO MOVIE`,
	        `FEEDBACK (+$500)`, `+ INVITE`, camera view & sensitivity, audio sliders, weather, and giant `CLOSE`.
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local Shared = ReplicatedStorage:WaitForChild("Shared", 10)
local Remotes: any = nil
if Shared then
	local remMod = Shared:FindFirstChild("Remotes")
	if remMod and remMod:IsA("ModuleScript") then
		local ok, mod = pcall(require, remMod)
		if ok then
			Remotes = mod
		end
	end
end

local function fireRemoteServer(remoteName: string, ...: any)
	local args = { ... }
	if Remotes and type(Remotes.GetEvent) == "function" then
		pcall(function()
			Remotes.GetEvent(remoteName):FireServer(table.unpack(args))
		end)
		return
	end
	local remFolder = ReplicatedStorage:FindFirstChild("Remotes")
	local ev = remFolder and remFolder:FindFirstChild(remoteName)
	if ev and ev:IsA("RemoteEvent") then
		pcall(function()
			ev:FireServer(table.unpack(args))
		end)
	end
end

--------------------------------------------------------------------------------
-- Startup Attributes: Drop Straight Into the Walkable 3D Command Lobby!
--------------------------------------------------------------------------------
if localPlayer:GetAttribute("SFXVolume") == nil then
	localPlayer:SetAttribute("SFXVolume", 1.0)
end
if localPlayer:GetAttribute("MusicVolume") == nil then
	localPlayer:SetAttribute("MusicVolume", 1.0)
end
if localPlayer:GetAttribute("EngineSoundEnabled") == nil then
	localPlayer:SetAttribute("EngineSoundEnabled", true)
end
if localPlayer:GetAttribute("WeatherName") == nil then
	localPlayer:SetAttribute("WeatherName", "OvercastCold")
end
if localPlayer:GetAttribute("DrivingMode") == nil then
	localPlayer:SetAttribute("DrivingMode", "Progressive")
end
if localPlayer:GetAttribute("ControlSchemeOverride") == nil then
	localPlayer:SetAttribute("ControlSchemeOverride", "Auto")
end
if localPlayer:GetAttribute("GraphicsQuality") == nil then
	localPlayer:SetAttribute("GraphicsQuality", "Auto")
end
if localPlayer:GetAttribute("CameraShakeScale") == nil then
	localPlayer:SetAttribute("CameraShakeScale", 1.0)
end
if localPlayer:GetAttribute("OnFootCameraMode") == nil then
	localPlayer:SetAttribute("OnFootCameraMode", "FirstPerson")
end
if localPlayer:GetAttribute("CameraSensitivity") == nil then
	localPlayer:SetAttribute("CameraSensitivity", 1.0)
end

-- Unconditionally clear any title-screen trap on initial join so the 3D Lobby is live immediately
localPlayer:SetAttribute("HomeMenuActive", false)
localPlayer:SetAttribute("HomeMenuCameraActive", false)
if localPlayer:GetAttribute("HasDeployedOnce") ~= true then
	localPlayer:SetAttribute("InCommandLobby", true)
elseif localPlayer:GetAttribute("InCommandLobby") == nil then
	localPlayer:SetAttribute("InCommandLobby", false)
end
localPlayer:SetAttribute("ActiveModal", "")

local existingGui = playerGui:FindFirstChild("WorldOfDestructionHomeMenuGui")
if existingGui then
	existingGui:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "WorldOfDestructionHomeMenuGui"
screenGui.IgnoreGuiInset = true
screenGui.ResetOnSpawn = false
screenGui.DisplayOrder = 56
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = playerGui

local uiScale = Instance.new("UIScale")
uiScale.Name = "HomeMenuAutoScale"
uiScale.Scale = 1.0
uiScale.Parent = screenGui

--------------------------------------------------------------------------------
-- Playful Rounded Slate-Blue & Warm Golden Palette (Matches Hangar Hub, 100% Pure ASCII)
--------------------------------------------------------------------------------
local COL_BACKDROP = Color3.fromRGB(8, 12, 20)
local COL_COMMAND_GLASS = Color3.fromRGB(53, 70, 94) -- #35465E Rounded Slate-Blue Modal
local COL_SLATE_PANEL = Color3.fromRGB(42, 56, 76) -- #2A384C Header & Section Surface
local COL_SLATE_PILL = Color3.fromRGB(34, 46, 64) -- #222E40 Tactile Button Surface
local COL_SLATE_PILL_HOVER = Color3.fromRGB(62, 81, 108) -- #3E516C Hover
local COL_DARK_OUTLINE = Color3.fromRGB(24, 34, 48) -- #182230 Crisp Outer Modal Rim
local COL_STEEL_BORDER = Color3.fromRGB(71, 90, 116) -- #475A74 Clean Section Border
local COL_STEEL_BRIGHT = Color3.fromRGB(100, 116, 139)
local COL_TEXT_MAIN = Color3.fromRGB(248, 250, 252) -- #F8FAFC Pure White
local COL_TEXT_GOLD = Color3.fromRGB(253, 224, 71) -- #FDE047 Playful Golden Header Text
local COL_TEXT_MUTED = Color3.fromRGB(203, 213, 225) -- #CBD5E1 Crisp Light Slate
local COL_ACCENT_AMBER = Color3.fromRGB(246, 185, 59) -- #F6B93B Warm Golden Active CTA
local COL_ACCENT_AMBER_HOVER = Color3.fromRGB(253, 224, 71) -- #FDE047
local COL_ACCENT_CYAN = Color3.fromRGB(56, 189, 248) -- #38BDF8 Sky-Blue Slider Accent
local COL_ACCENT_CYAN_HOVER = Color3.fromRGB(125, 211, 252)
local COL_ACCENT_EMERALD = COL_ACCENT_AMBER
local COL_ACCENT_EMERALD_HOVER = COL_ACCENT_AMBER_HOVER
local COL_CLOSE_RED = Color3.fromRGB(242, 95, 95) -- #F25F5F Overlapping Red Square X
local COL_CLOSE_RED_HOVER = Color3.fromRGB(248, 113, 113) -- #F87171

local SETTINGS_MODAL_W = 920
local SETTINGS_MODAL_H = 636

local function addCorner(parent: Instance, radius: number): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
	return c
end

local function addStroke(parent: Instance, color: Color3, thickness: number, trans: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = trans or 0.18
	s.Parent = parent
	return s
end

local function computeSafeTopOffset(): number
	local insetY = 58
	local ok, inset = pcall(function()
		return GuiService:GetGuiInset()
	end)
	if ok and typeof(inset) == "Vector2" and inset.Y > 0 then
		insetY = math.max(58, inset.Y)
	end
	local scale = math.max(0.55, uiScale.Scale)
	return math.ceil((insetY + 8) / scale)
end

local settingsModal: Frame
local skipCutsceneBtn: TextButton
local lobbySquadBar: Frame

local camConn: RBXScriptConnection? = nil
local function updateMenuScale()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local vp = cam.ViewportSize
	if vp.X > 0 and vp.Y > 0 then
		uiScale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 748), 0.56, 1.08)
	end
	local safeTop = computeSafeTopOffset()
	local scaledH = if vp.Y > 0 then (vp.Y / math.max(0.55, uiScale.Scale)) else 748

	if settingsModal then
		local availCenterY = math.max(
			safeTop + SETTINGS_MODAL_H * 0.5 + 4,
			(scaledH + safeTop) * 0.5
		)
		local clampedCenterY = math.min(availCenterY, scaledH - SETTINGS_MODAL_H * 0.5 - 6)
		settingsModal.Position = UDim2.new(0.5, 0, 0, math.floor(math.max(SETTINGS_MODAL_H * 0.5 + 8, clampedCenterY)))
	end
	if skipCutsceneBtn then
		skipCutsceneBtn.Position = UDim2.new(1, -22, 0, safeTop + 10)
	end
	if lobbySquadBar then
		lobbySquadBar.Position = UDim2.new(0.5, 0, 1, -22)
	end
end

local function bindCamera()
	if camConn then
		camConn:Disconnect()
		camConn = nil
	end
	local cam = Workspace.CurrentCamera
	if cam then
		camConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateMenuScale)
		updateMenuScale()
	end
end
Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera)

local function addTextOutline(lbl: TextLabel, thickness: number?): UIStroke
	local st = Instance.new("UIStroke")
	st.Color = COL_DARK_OUTLINE
	st.Thickness = thickness or 1.8
	st.Transparency = 0.08
	st.Parent = lbl
	return st
end

local function makeOverlappingRedCloseButton(name: string, zBase: number, parent: Instance, onClick: () -> ()): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = UDim2.fromOffset(52, 52)
	btn.Position = UDim2.new(1, 10, 0, -10)
	btn.AnchorPoint = Vector2.new(1, 0)
	btn.BackgroundColor3 = COL_CLOSE_RED
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.Text = ""
	btn.Active = true
	btn.Selectable = true
	btn.ZIndex = zBase
	btn.Parent = parent
	addCorner(btn, 13)
	addStroke(btn, COL_DARK_OUTLINE, 2.6, 0.0)

	local topGloss = Instance.new("Frame")
	topGloss.Name = "TopGloss"
	topGloss.Size = UDim2.new(1, -8, 0, 14)
	topGloss.Position = UDim2.fromOffset(4, 3)
	topGloss.BackgroundColor3 = Color3.fromRGB(254, 202, 202)
	topGloss.BackgroundTransparency = 0.65
	topGloss.BorderSizePixel = 0
	topGloss.Active = false
	topGloss.ZIndex = zBase + 1
	topGloss.Parent = btn
	addCorner(topGloss, 8)

	for idx, rot in ipairs({ 45, -45 }) do
		local bar = Instance.new("Frame")
		bar.Name = "XBar_" .. tostring(idx)
		bar.Size = UDim2.fromOffset(26, 6)
		bar.Position = UDim2.fromScale(0.5, 0.5)
		bar.AnchorPoint = Vector2.new(0.5, 0.5)
		bar.Rotation = rot
		bar.BackgroundColor3 = Color3.new(1, 1, 1)
		bar.BorderSizePixel = 0
		bar.Active = false
		bar.ZIndex = zBase + 2
		bar.Parent = btn
		addCorner(bar, 3)
	end

	btn.MouseEnter:Connect(function()
		btn.BackgroundColor3 = COL_CLOSE_RED_HOVER
	end)
	btn.MouseLeave:Connect(function()
		btn.BackgroundColor3 = COL_CLOSE_RED
	end)
	btn.Activated:Connect(onClick)
	return btn
end

local function makeLargePillButton(params: {
	name: string,
	label: string,
	size: UDim2,
	position: UDim2?,
	anchorPoint: Vector2?,
	layoutOrder: number?,
	bgColor: Color3?,
	hoverColor: Color3?,
	textColor: Color3?,
	borderColor: Color3?,
	textSize: number?,
	cornerRadius: number?,
	zIndex: number?,
	parent: Instance,
	onClick: () -> (),
}): (TextButton, TextLabel)
	local zBase = params.zIndex or 33
	local baseBg = params.bgColor or COL_SLATE_PILL
	local hoverBg = params.hoverColor or COL_SLATE_PILL_HOVER
	local textCol = params.textColor or COL_TEXT_MAIN
	local borderCol = params.borderColor or COL_STEEL_BORDER

	local btn = Instance.new("TextButton")
	btn.Name = params.name
	btn.Size = params.size
	if params.position then
		btn.Position = params.position
	end
	if params.anchorPoint then
		btn.AnchorPoint = params.anchorPoint
	end
	if params.layoutOrder then
		btn.LayoutOrder = params.layoutOrder
	end
	btn.BackgroundColor3 = baseBg
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.Text = ""
	btn.Active = true
	btn.Selectable = true
	btn.ZIndex = zBase
	btn.Parent = params.parent
	addCorner(btn, params.cornerRadius or 9)
	local stroke = addStroke(btn, borderCol, 1.4, 0.16)

	local lbl = Instance.new("TextLabel")
	lbl.Name = "Title"
	lbl.Size = UDim2.new(1, -16, 1, 0)
	lbl.Position = UDim2.fromOffset(8, 0)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = params.label
	lbl.TextColor3 = textCol
	lbl.TextSize = params.textSize or 18
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	lbl.TextXAlignment = Enum.TextXAlignment.Center
	lbl.ZIndex = zBase + 1
	lbl.Parent = btn

	btn.MouseEnter:Connect(function()
		TweenService:Create(btn, TweenInfo.new(0.10, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			BackgroundColor3 = hoverBg,
		}):Play()
		stroke.Color = COL_ACCENT_AMBER
	end)
	btn.MouseLeave:Connect(function()
		TweenService:Create(btn, TweenInfo.new(0.10, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			BackgroundColor3 = baseBg,
		}):Play()
		stroke.Color = borderCol
	end)
	btn.Activated:Connect(params.onClick)

	return btn, lbl
end

--------------------------------------------------------------------------------
-- 1. HIDDEN `HomeMenuOverlay` COMPATIBILITY SHELL (Never Traps Camera!)
--------------------------------------------------------------------------------
local homeRoot = Instance.new("Frame")
homeRoot.Name = "HomeMenuOverlay"
homeRoot.Size = UDim2.fromScale(1, 1)
homeRoot.BackgroundColor3 = COL_BACKDROP
homeRoot.BackgroundTransparency = 1
homeRoot.BorderSizePixel = 0
homeRoot.Active = false
homeRoot.Visible = false
homeRoot.Parent = screenGui

--------------------------------------------------------------------------------
-- Modal Coordinator & Story Cutscene Helpers
--------------------------------------------------------------------------------
local settingsBackdrop: TextButton
local feedbackBackdrop: TextButton
local suppressHomeMenuRedirect = false
local lastMenuToggleAt = 0.0
local lastSettingsClosedByToggleAt = 0.0

local function syncSettingsVisibility(isOpen: boolean)
	settingsBackdrop.Visible = isOpen
	settingsBackdrop.Active = isOpen
	if settingsModal then
		settingsModal.Visible = isOpen
	end
	localPlayer:SetAttribute("WODModalOpen_Settings", isOpen and screenGui.Enabled)
end

local function setSettingsOpen(isOpen: boolean)
	if not isOpen and feedbackBackdrop and feedbackBackdrop.Visible then
		feedbackBackdrop.Visible = false
	end
	if settingsBackdrop.Visible == isOpen and (not settingsModal or settingsModal.Visible == isOpen) then
		return
	end
	syncSettingsVisibility(isOpen)
	if isOpen then
		updateMenuScale()
		if tostring(localPlayer:GetAttribute("ActiveModal") or "") ~= "Settings" then
			localPlayer:SetAttribute("ActiveModal", "Settings")
		end
	else
		if tostring(localPlayer:GetAttribute("ActiveModal") or "") == "Settings" then
			localPlayer:SetAttribute("ActiveModal", "")
		end
		if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(screenGui) then
			GuiService.SelectedObject = nil
		end
	end
end

local function toggleSettingsDebounced()
	local now = os.clock()
	if (now - lastMenuToggleAt) < 0.10 then
		return
	end
	lastMenuToggleAt = now
	local nextOpen = not settingsBackdrop.Visible
	if not nextOpen then
		lastSettingsClosedByToggleAt = now
	end
	setSettingsOpen(nextOpen)
end

local INTRO_CINEMA_VERSION = 17

local function markWave17IntroCinemaSeen()
	local curVer = tonumber(localPlayer:GetAttribute("IntroCinemaSeenVersion")) or 0
	if curVer < INTRO_CINEMA_VERSION then
		localPlayer:SetAttribute("IntroCinemaSeenVersion", INTRO_CINEMA_VERSION)
	end
	fireRemoteServer("MarkIntroCinemaSeen", INTRO_CINEMA_VERSION)
end

local function replayFamilyStoryMovie()
	markWave17IntroCinemaSeen()
	if feedbackBackdrop and feedbackBackdrop.Visible then
		feedbackBackdrop.Visible = false
	end
	if settingsBackdrop and settingsBackdrop.Visible then
		setSettingsOpen(false)
	end
	suppressHomeMenuRedirect = true
	if homeRoot.Visible then
		homeRoot.Visible = false
		homeRoot.Active = false
	end
	localPlayer:SetAttribute("HomeMenuActive", false)
	localPlayer:SetAttribute("HomeMenuCameraActive", false)
	suppressHomeMenuRedirect = false

	if localPlayer:GetAttribute("TriggerStoryCutscene") == true then
		localPlayer:SetAttribute("TriggerStoryCutscene", false)
	end
	localPlayer:SetAttribute("ForceReplayStoryCutscene", true)
	localPlayer:SetAttribute("StoryCutscenePlaying", true)
	localPlayer:SetAttribute("TriggerStoryCutscene", true)
end

local function forceSkipActiveStoryCutscene()
	markWave17IntroCinemaSeen()
	suppressHomeMenuRedirect = true
	-- Pulse HomeMenuActive cleanly to instruct ViralRewardsAndRebirthUI's listener to abort & cleanup the cutscene
	localPlayer:SetAttribute("HomeMenuActive", true)
	localPlayer:SetAttribute("HomeMenuActive", false)
	localPlayer:SetAttribute("HomeMenuCameraActive", false)
	localPlayer:SetAttribute("ForceReplayStoryCutscene", false)
	localPlayer:SetAttribute("TriggerStoryCutscene", false)
	localPlayer:SetAttribute("StoryCutscenePlaying", false)
	localPlayer:SetAttribute("WODIntroCamActive", false)
	suppressHomeMenuRedirect = false

	local cam = Workspace.CurrentCamera
	if cam then
		local char = localPlayer.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum and not hum.Sit and hum.SeatPart == nil then
			cam.CameraType = Enum.CameraType.Custom
			cam.CameraSubject = hum
		end
	end
end

--------------------------------------------------------------------------------
-- 1B. GIANT TOP-RIGHT `SKIP INTRO >>` CTA (Visible Whenever Story Movie Plays)
--------------------------------------------------------------------------------
local initialSafeTop = computeSafeTopOffset()

skipCutsceneBtn = Instance.new("TextButton")
skipCutsceneBtn.Name = "LargeSkipStoryMovieBtn"
skipCutsceneBtn.Size = UDim2.fromOffset(292, 54)
skipCutsceneBtn.Position = UDim2.new(1, -22, 0, initialSafeTop + 10)
skipCutsceneBtn.AnchorPoint = Vector2.new(1, 0)
skipCutsceneBtn.BackgroundColor3 = COL_ACCENT_EMERALD
skipCutsceneBtn.BorderSizePixel = 0
skipCutsceneBtn.AutoButtonColor = false
skipCutsceneBtn.Font = Enum.Font.GothamBlack
skipCutsceneBtn.Text = "SKIP INTRO >>"
skipCutsceneBtn.TextSize = 20
skipCutsceneBtn.TextColor3 = Color3.fromRGB(8, 18, 14)
skipCutsceneBtn.Active = true
skipCutsceneBtn.Selectable = true
skipCutsceneBtn.Visible = false
skipCutsceneBtn.ZIndex = 50
skipCutsceneBtn.Parent = screenGui
addCorner(skipCutsceneBtn, 11)
addStroke(skipCutsceneBtn, Color3.fromRGB(210, 255, 232), 2.0, 0.08)

skipCutsceneBtn.Activated:Connect(function()
	forceSkipActiveStoryCutscene()
end)

local function syncSkipCutsceneBtnVisibility()
	-- ViralRewardsAndRebirthUI owns the enlarged 168x48 SkipIntroButton during cutscenes so zero duplicate skip buttons overlap
	skipCutsceneBtn.Visible = false
end
localPlayer:GetAttributeChangedSignal("StoryCutscenePlaying"):Connect(syncSkipCutsceneBtnVisibility)
localPlayer:GetAttributeChangedSignal("WODIntroCamActive"):Connect(syncSkipCutsceneBtnVisibility)
syncSkipCutsceneBtnVisibility()

--------------------------------------------------------------------------------
-- 1C. BOTTOM-CENTER 3D WALKABLE SQUAD POD BAR (Visible ONLY when InCommandLobby & HangarWalkMode == true!)
--------------------------------------------------------------------------------
lobbySquadBar = Instance.new("Frame")
lobbySquadBar.Name = "CommandLobbySquadBar"
lobbySquadBar.Size = UDim2.fromOffset(680, 64)
lobbySquadBar.Position = UDim2.new(0.5, 0, 1, -18)
lobbySquadBar.AnchorPoint = Vector2.new(0.5, 1)
lobbySquadBar.BackgroundColor3 = COL_COMMAND_GLASS
lobbySquadBar.BackgroundTransparency = 0.04
lobbySquadBar.BorderSizePixel = 0
lobbySquadBar.Visible = false
lobbySquadBar.ZIndex = 14
lobbySquadBar.Parent = screenGui
addCorner(lobbySquadBar, 16)
local lobbyBarStroke = addStroke(lobbySquadBar, COL_DARK_OUTLINE, 2.5, 0.0)

local lobbyStatusLabel = Instance.new("TextLabel")
lobbyStatusLabel.Name = "LobbySquadStatusLabel"
lobbyStatusLabel.Size = UDim2.new(1, -226, 1, -8)
lobbyStatusLabel.Position = UDim2.fromOffset(18, 4)
lobbyStatusLabel.BackgroundTransparency = 1
lobbyStatusLabel.Font = Enum.Font.GothamBlack
lobbyStatusLabel.Text = "STEP IN A 4-PLAYER SQUAD POD TO TEAM UP!"
lobbyStatusLabel.TextSize = 16
lobbyStatusLabel.TextColor3 = COL_TEXT_MAIN
lobbyStatusLabel.TextWrapped = true
lobbyStatusLabel.TextXAlignment = Enum.TextXAlignment.Left
lobbyStatusLabel.ZIndex = 15
lobbyStatusLabel.Parent = lobbySquadBar
addTextOutline(lobbyStatusLabel, 1.5)

local lobbyDeployNowBtn, lobbyDeployNowLbl = makeLargePillButton({
	name = "SquadDeployNowBtn",
	label = "PLAY NOW",
	size = UDim2.fromOffset(188, 46),
	position = UDim2.new(1, -12, 0.5, 0),
	anchorPoint = Vector2.new(1, 0.5),
	bgColor = COL_ACCENT_AMBER,
	hoverColor = COL_ACCENT_AMBER_HOVER,
	textColor = Color3.fromRGB(20, 26, 36),
	borderColor = COL_DARK_OUTLINE,
	textSize = 19,
	cornerRadius = 12,
	zIndex = 15,
	parent = lobbySquadBar,
	onClick = function()
		local bId = tonumber(localPlayer:GetAttribute("InSquadBoothId")) or 0
		if bId >= 1 then
			if tostring(localPlayer:GetAttribute("SquadBoothState") or "") == "Countdown"
				and localPlayer:GetAttribute("SquadBoothIsLeader") == true
			then
				fireRemoteServer("SquadDeployNow", "StartNow", bId)
			end
		else
			fireRemoteServer("SquadDeployNow", "InstantSoloDeploy")
		end
	end,
})

local function refreshLobbySquadBar()
	local inLobby = (localPlayer:GetAttribute("InCommandLobby") == true)
	local walkMode = (localPlayer:GetAttribute("HangarWalkMode") == true)
	local anyModal = (tostring(localPlayer:GetAttribute("ActiveModal") or "") ~= "")
		or (localPlayer:GetAttribute("WODModalOpen_Garage") == true)
		or (localPlayer:GetAttribute("WODModalOpen_Settings") == true)
		or (localPlayer:GetAttribute("WODModalOpen_Wardrobe") == true)
		or (localPlayer:GetAttribute("WODModalOpen_Map") == true)
		or (localPlayer:GetAttribute("StoryCutscenePlaying") == true)
		or (localPlayer:GetAttribute("WODIntroCamActive") == true)

	-- Strictly hidden when HangarWalkMode ~= true so it NEVER overlaps the Hangar Showcase bottom bar!
	if not inLobby or not walkMode or anyModal then
		lobbySquadBar.Visible = false
		return
	end

	local bId = math.max(0, math.floor(tonumber(localPlayer:GetAttribute("InSquadBoothId")) or 0))
	local bState = tostring(localPlayer:GetAttribute("SquadBoothState") or "")
	if bId >= 1 and bState == "Configuring" then
		-- Hide bottom bar while centered SquadBoothPartyModal is open
		lobbySquadBar.Visible = false
		return
	end

	if bId >= 1 then
		local curP = math.max(1, math.floor(tonumber(localPlayer:GetAttribute("SquadBoothCurrentPlayers") or localPlayer:GetAttribute("SquadBoothCount")) or 1))
		local maxP = math.max(1, math.floor(tonumber(localPlayer:GetAttribute("SquadBoothMaxPlayers") or localPlayer:GetAttribute("SquadBoothMax")) or 4))
		local cd = math.max(1, math.floor(tonumber(localPlayer:GetAttribute("SquadBoothCountdown")) or 5))
		local isLeader = (localPlayer:GetAttribute("SquadBoothIsLeader") == true)
		lobbyStatusLabel.Text = string.format("SQUAD POD #%d  [ %d / %d ]  -  LAUNCH IN %ds", bId, curP, maxP, cd)
		lobbyDeployNowLbl.Text = if isLeader then "START NOW" else "READY!"
		lobbyBarStroke.Color = COL_ACCENT_AMBER
	else
		lobbyStatusLabel.Text = "STEP IN A 4-PLAYER SQUAD POD OR WALK UP TO BOOTHS!"
		lobbyDeployNowLbl.Text = "PLAY NOW"
		lobbyBarStroke.Color = COL_DARK_OUTLINE
	end
	lobbySquadBar.Visible = true
end

for _, watchAttr in ipairs({
	"InCommandLobby",
	"HangarWalkMode",
	"InSquadBoothId",
	"SquadBoothState",
	"SquadBoothIsLeader",
	"SquadBoothMaxPlayers",
	"SquadBoothCurrentPlayers",
	"SquadBoothCount",
	"SquadBoothMax",
	"SquadBoothCountdown",
	"ActiveModal",
	"UIModalOpen",
	"WODModalOpen_Garage",
	"WODModalOpen_Settings",
	"WODModalOpen_Wardrobe",
	"WODModalOpen_Map",
	"StoryCutscenePlaying",
	"WODIntroCamActive",
}) do
	localPlayer:GetAttributeChangedSignal(watchAttr):Connect(refreshLobbySquadBar)
end
task.defer(refreshLobbySquadBar)

-- Do NOT auto-trigger the Opening Family Story Movie inside the Sky Command Lobby on join:
-- players stay cleanly in the 3D lobby to visit weapon/car booths and Squad Pods, and
-- ViralRewardsAndRebirthUI launches the full Family Story Movie on the FIRST deployment of the session.

--------------------------------------------------------------------------------
-- 2. LARGE-TEXT COUCH-TV & TABLET `SETTINGS` MODAL (`920 x 636`)
--------------------------------------------------------------------------------
settingsBackdrop = Instance.new("TextButton")
settingsBackdrop.Name = "SettingsModalBackdrop"
settingsBackdrop.Size = UDim2.fromScale(1, 1)
settingsBackdrop.BackgroundColor3 = COL_BACKDROP
settingsBackdrop.BackgroundTransparency = 0.28
settingsBackdrop.BorderSizePixel = 0
settingsBackdrop.AutoButtonColor = false
settingsBackdrop.Text = ""
settingsBackdrop.Active = false
settingsBackdrop.Selectable = false
settingsBackdrop.Visible = false
settingsBackdrop.ZIndex = 30
settingsBackdrop.Parent = screenGui

settingsBackdrop.Activated:Connect(function()
	setSettingsOpen(false)
end)

settingsModal = Instance.new("Frame")
settingsModal.Name = "SettingsModal"
settingsModal.Size = UDim2.fromOffset(SETTINGS_MODAL_W, SETTINGS_MODAL_H)
settingsModal.Position = UDim2.new(0.5, 0, 0.5, 24)
settingsModal.AnchorPoint = Vector2.new(0.5, 0.5)
settingsModal.BackgroundColor3 = COL_COMMAND_GLASS
settingsModal.BackgroundTransparency = 0
settingsModal.BorderSizePixel = 0
settingsModal.Active = true
settingsModal.Visible = false
settingsModal.ZIndex = 31
settingsModal.Parent = settingsBackdrop
addCorner(settingsModal, 18)
addStroke(settingsModal, COL_DARK_OUTLINE, 3.0, 0.0)

makeOverlappingRedCloseButton("CloseSettingsBtn", 38, settingsModal, function()
	setSettingsOpen(false)
end)

settingsBackdrop:GetPropertyChangedSignal("Visible"):Connect(function()
	local vis = settingsBackdrop.Visible
	settingsBackdrop.Active = vis
	if settingsModal.Visible ~= vis then
		settingsModal.Visible = vis
	end
	if not vis and localPlayer:GetAttribute("WODModalOpen_Settings") == true then
		localPlayer:SetAttribute("WODModalOpen_Settings", false)
	end
end)
screenGui:GetPropertyChangedSignal("Enabled"):Connect(function()
	local vis = settingsBackdrop.Visible and screenGui.Enabled
	localPlayer:SetAttribute("WODModalOpen_Settings", vis)
end)

-- Row 0: Playful Rounded Slate Header (`26px` Golden Outlined Title + `+ INVITE` + Overlapping Top-Right Red `X`)
local settingsHeader = Instance.new("Frame")
settingsHeader.Name = "SettingsHeaderBar"
settingsHeader.Size = UDim2.new(1, -28, 0, 56)
settingsHeader.Position = UDim2.fromOffset(14, 12)
settingsHeader.BackgroundColor3 = COL_SLATE_PANEL
settingsHeader.BorderSizePixel = 0
settingsHeader.ZIndex = 32
settingsHeader.Parent = settingsModal
addCorner(settingsHeader, 12)
addStroke(settingsHeader, COL_STEEL_BORDER, 1.4, 0.20)

local settingsTitle = Instance.new("TextLabel")
settingsTitle.Name = "SettingsHeaderTitle"
settingsTitle.Size = UDim2.new(1, -220, 1, 0)
settingsTitle.Position = UDim2.fromOffset(18, 0)
settingsTitle.BackgroundTransparency = 1
settingsTitle.Font = Enum.Font.FredokaOne
settingsTitle.Text = "SETTINGS  -  PC"
settingsTitle.TextColor3 = COL_TEXT_GOLD
settingsTitle.TextSize = 26
settingsTitle.TextTruncate = Enum.TextTruncate.AtEnd
settingsTitle.TextXAlignment = Enum.TextXAlignment.Left
settingsTitle.ZIndex = 33
settingsTitle.Parent = settingsHeader
addTextOutline(settingsTitle, 2.0)

local function syncDetectedDeviceLabels()
	local devProfile = tostring(localPlayer:GetAttribute("ActiveDeviceProfile") or "")
	local platform = tostring(localPlayer:GetAttribute("ActiveInputPlatform") or "PC")
	local badge = if devProfile ~= "" then string.upper(devProfile) else string.upper(platform)
	settingsTitle.Text = "SETTINGS  -  " .. badge
end
localPlayer:GetAttributeChangedSignal("ActiveDeviceProfile"):Connect(syncDetectedDeviceLabels)
localPlayer:GetAttributeChangedSignal("ActiveInputPlatform"):Connect(syncDetectedDeviceLabels)
task.defer(syncDetectedDeviceLabels)

local inviteFriendsBtn: TextButton
local inviteFriendsLbl: TextLabel
inviteFriendsBtn, inviteFriendsLbl = makeLargePillButton({
	name = "InviteFriendsBtn",
	label = "+ INVITE",
	size = UDim2.fromOffset(136, 40),
	position = UDim2.new(1, -44, 0.5, 0),
	anchorPoint = Vector2.new(1, 0.5),
	bgColor = COL_SLATE_PILL,
	hoverColor = COL_SLATE_PILL_HOVER,
	textColor = COL_TEXT_MAIN,
	borderColor = COL_STEEL_BORDER,
	textSize = 17,
	cornerRadius = 10,
	zIndex = 33,
	parent = settingsHeader,
	onClick = function()
		local canSend = false
		local okCan, resCan = pcall(function()
			return SocialService:CanSendGameInviteAsync(localPlayer)
		end)
		if okCan and resCan == true then
			canSend = true
		end
		local okPrompt = pcall(function()
			SocialService:PromptGameInvite(localPlayer)
		end)
		if game.PlaceId == 0 or not okPrompt or not canSend then
			inviteFriendsLbl.Text = "IN STUDIO"
			task.delay(1.6, function()
				if inviteFriendsBtn and inviteFriendsBtn.Parent then
					inviteFriendsLbl.Text = "+ INVITE"
				end
			end)
		end
	end,
})

-- Row 1: Prominent Quick Actions (`RETURN TO HANGAR`, `REPLAY TUTORIAL`, `REPLAY INTRO MOVIE`, `FEEDBACK (+$500)`)
local quickActionsRow = Instance.new("Frame")
quickActionsRow.Name = "QuickLobbyAndStoryActionsRow"
quickActionsRow.Size = UDim2.new(1, -28, 0, 54)
quickActionsRow.Position = UDim2.fromOffset(14, 78)
quickActionsRow.BackgroundTransparency = 1
quickActionsRow.ZIndex = 32
quickActionsRow.Parent = settingsModal

local quickActionsLayout = Instance.new("UIListLayout")
quickActionsLayout.FillDirection = Enum.FillDirection.Horizontal
quickActionsLayout.Padding = UDim.new(0, 10)
quickActionsLayout.SortOrder = Enum.SortOrder.LayoutOrder
quickActionsLayout.Parent = quickActionsRow

makeLargePillButton({
	name = "ReturnToLobbyBtn",
	label = "RETURN TO HANGAR",
	size = UDim2.fromOffset(220, 50),
	layoutOrder = 1,
	bgColor = COL_ACCENT_AMBER,
	hoverColor = COL_ACCENT_AMBER_HOVER,
	textColor = Color3.fromRGB(18, 24, 34),
	borderColor = COL_DARK_OUTLINE,
	textSize = 16,
	cornerRadius = 12,
	zIndex = 33,
	parent = quickActionsRow,
	onClick = function()
		setSettingsOpen(false)
		fireRemoteServer("ReturnToCommandLobby")
	end,
})

makeLargePillButton({
	name = "ReplayInteractiveTutorialBtn",
	label = "REPLAY TUTORIAL",
	size = UDim2.fromOffset(214, 50),
	layoutOrder = 2,
	bgColor = COL_ACCENT_AMBER,
	hoverColor = COL_ACCENT_AMBER_HOVER,
	textColor = Color3.fromRGB(18, 24, 34),
	borderColor = COL_DARK_OUTLINE,
	textSize = 16,
	cornerRadius = 12,
	zIndex = 33,
	parent = quickActionsRow,
	onClick = function()
		setSettingsOpen(false)
		localPlayer:SetAttribute("InteractiveCoachReplayRequested", os.clock())
	end,
})

makeLargePillButton({
	name = "ReplayIntroMovieBtn",
	label = "REPLAY INTRO MOVIE",
	size = UDim2.fromOffset(222, 50),
	layoutOrder = 3,
	bgColor = COL_SLATE_PILL,
	hoverColor = COL_SLATE_PILL_HOVER,
	textColor = COL_TEXT_MAIN,
	borderColor = COL_STEEL_BORDER,
	textSize = 16,
	cornerRadius = 12,
	zIndex = 33,
	parent = quickActionsRow,
	onClick = function()
		replayFamilyStoryMovie()
	end,
})

local openFeedbackFromSettingsBtn, openFeedbackFromSettingsLbl = makeLargePillButton({
	name = "OpenFeedbackBtn",
	label = if localPlayer:GetAttribute("FeedbackRewardClaimed") == true then "FEEDBACK" else "FEEDBACK (+$500)",
	size = UDim2.fromOffset(206, 50),
	layoutOrder = 4,
	bgColor = COL_SLATE_PILL,
	hoverColor = COL_SLATE_PILL_HOVER,
	textColor = COL_TEXT_GOLD,
	borderColor = COL_STEEL_BORDER,
	textSize = 16,
	cornerRadius = 12,
	zIndex = 33,
	parent = quickActionsRow,
	onClick = function()
		if feedbackBackdrop then
			feedbackBackdrop.Visible = true
		end
	end,
})

-- Row 2: Camera View (On Foot) + Aim Sensitivity (`16px` section labels, `18px` buttons)
local cameraSettingsRow = Instance.new("Frame")
cameraSettingsRow.Name = "CameraViewAndSensitivitySection"
cameraSettingsRow.Size = UDim2.new(1, -28, 0, 90)
cameraSettingsRow.Position = UDim2.fromOffset(14, 140)
cameraSettingsRow.BackgroundColor3 = COL_SLATE_PANEL
cameraSettingsRow.BorderSizePixel = 0
cameraSettingsRow.ZIndex = 32
cameraSettingsRow.Parent = settingsModal
addCorner(cameraSettingsRow, 10)
addStroke(cameraSettingsRow, COL_STEEL_BORDER, 1.2, 0.16)

local camViewTitle = Instance.new("TextLabel")
camViewTitle.Name = "CameraViewTitle"
camViewTitle.Size = UDim2.fromOffset(480, 24)
camViewTitle.Position = UDim2.fromOffset(16, 8)
camViewTitle.BackgroundTransparency = 1
camViewTitle.Font = Enum.Font.GothamBlack
camViewTitle.Text = "CAMERA VIEW (ON FOOT)"
camViewTitle.TextSize = 16
camViewTitle.TextColor3 = COL_TEXT_MUTED
camViewTitle.TextXAlignment = Enum.TextXAlignment.Left
camViewTitle.ZIndex = 33
camViewTitle.Parent = cameraSettingsRow

local camViewSegHost = Instance.new("Frame")
camViewSegHost.Name = "CameraViewSegmentedToggle"
camViewSegHost.Size = UDim2.fromOffset(490, 46)
camViewSegHost.Position = UDim2.fromOffset(16, 36)
camViewSegHost.BackgroundTransparency = 1
camViewSegHost.ZIndex = 33
camViewSegHost.Parent = cameraSettingsRow

local camViewSegLayout = Instance.new("UIListLayout")
camViewSegLayout.FillDirection = Enum.FillDirection.Horizontal
camViewSegLayout.Padding = UDim.new(0, 10)
camViewSegLayout.SortOrder = Enum.SortOrder.LayoutOrder
camViewSegLayout.Parent = camViewSegHost

local CAMERA_VIEW_MODES = {
	{ id = "FirstPerson", label = "FIRST PERSON" },
	{ id = "ThirdPerson", label = "THIRD PERSON" },
}
local camViewButtons: { [string]: { btn: TextButton, stroke: UIStroke } } = {}

local function syncCameraViewToggleUI()
	local rawMode = tostring(localPlayer:GetAttribute("OnFootCameraMode") or "FirstPerson")
	local activeMode = if rawMode == "ThirdPerson" then "ThirdPerson" else "FirstPerson"
	for _, entry in ipairs(CAMERA_VIEW_MODES) do
		local ui = camViewButtons[entry.id]
		local isActive = (entry.id == activeMode)
		if ui then
			ui.btn.BackgroundColor3 = if isActive then COL_ACCENT_AMBER else COL_SLATE_PILL
			ui.btn.TextColor3 = if isActive then Color3.fromRGB(11, 14, 20) else COL_TEXT_MAIN
			ui.stroke.Color = if isActive then COL_ACCENT_AMBER_HOVER else COL_STEEL_BORDER
			ui.stroke.Transparency = if isActive then 0.04 else 0.18
		end
	end
end

for idx, entry in ipairs(CAMERA_VIEW_MODES) do
	local btn = Instance.new("TextButton")
	btn.Name = "CameraView_" .. entry.id
	btn.LayoutOrder = idx
	btn.Size = UDim2.fromOffset(238, 46)
	btn.BackgroundColor3 = COL_SLATE_PILL
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.Font = Enum.Font.GothamBlack
	btn.Text = entry.label
	btn.TextSize = 18
	btn.TextColor3 = COL_TEXT_MAIN
	btn.Active = true
	btn.Selectable = true
	btn.ZIndex = 34
	btn.Parent = camViewSegHost
	addCorner(btn, 9)
	local st = addStroke(btn, COL_STEEL_BORDER, 1.4, 0.22)
	camViewButtons[entry.id] = { btn = btn, stroke = st }

	btn.Activated:Connect(function()
		localPlayer:SetAttribute("OnFootCameraMode", entry.id)
		syncCameraViewToggleUI()
	end)
end

local camDivider = Instance.new("Frame")
camDivider.Name = "SectionDivider"
camDivider.Size = UDim2.fromOffset(2, 68)
camDivider.Position = UDim2.fromOffset(520, 11)
camDivider.BackgroundColor3 = COL_STEEL_BORDER
camDivider.BackgroundTransparency = 0.35
camDivider.BorderSizePixel = 0
camDivider.ZIndex = 33
camDivider.Parent = cameraSettingsRow

local aimSensTitle = Instance.new("TextLabel")
aimSensTitle.Name = "AimSensitivityTitle"
aimSensTitle.Size = UDim2.fromOffset(336, 24)
aimSensTitle.Position = UDim2.fromOffset(538, 8)
aimSensTitle.BackgroundTransparency = 1
aimSensTitle.Font = Enum.Font.GothamBlack
aimSensTitle.Text = "AIM SENSITIVITY"
aimSensTitle.TextSize = 16
aimSensTitle.TextColor3 = COL_TEXT_MUTED
aimSensTitle.TextXAlignment = Enum.TextXAlignment.Left
aimSensTitle.ZIndex = 33
aimSensTitle.Parent = cameraSettingsRow

local aimSensHost = Instance.new("Frame")
aimSensHost.Name = "AimSensitivitySelector"
aimSensHost.Size = UDim2.fromOffset(340, 46)
aimSensHost.Position = UDim2.fromOffset(538, 36)
aimSensHost.BackgroundTransparency = 1
aimSensHost.ZIndex = 33
aimSensHost.Parent = cameraSettingsRow

local aimSensLayout = Instance.new("UIListLayout")
aimSensLayout.FillDirection = Enum.FillDirection.Horizontal
aimSensLayout.Padding = UDim.new(0, 8)
aimSensLayout.SortOrder = Enum.SortOrder.LayoutOrder
aimSensLayout.Parent = aimSensHost

local SENSITIVITY_OPTIONS = {
	{ val = 0.7, label = "0.7x" },
	{ val = 1.0, label = "1.0x" },
	{ val = 1.4, label = "1.4x" },
}
local aimSensButtons: { { val: number, btn: TextButton, stroke: UIStroke } } = {}

local function syncAimSensitivityUI()
	local curVal = tonumber(localPlayer:GetAttribute("CameraSensitivity")) or 1.0
	local bestIdx = 2
	local bestDiff = math.huge
	for i, opt in ipairs(SENSITIVITY_OPTIONS) do
		local d = math.abs(curVal - opt.val)
		if d < bestDiff then
			bestDiff = d
			bestIdx = i
		end
	end
	for i, ui in ipairs(aimSensButtons) do
		local isActive = (i == bestIdx)
		ui.btn.BackgroundColor3 = if isActive then COL_ACCENT_AMBER else COL_SLATE_PILL
		ui.btn.TextColor3 = if isActive then Color3.fromRGB(11, 14, 20) else COL_TEXT_MAIN
		ui.stroke.Color = if isActive then COL_ACCENT_AMBER_HOVER else COL_STEEL_BORDER
		ui.stroke.Transparency = if isActive then 0.04 else 0.18
	end
end

for idx, opt in ipairs(SENSITIVITY_OPTIONS) do
	local btn = Instance.new("TextButton")
	btn.Name = "AimSens_" .. tostring(idx)
	btn.LayoutOrder = idx
	btn.Size = UDim2.fromOffset(106, 46)
	btn.BackgroundColor3 = COL_SLATE_PILL
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.Font = Enum.Font.GothamBlack
	btn.Text = opt.label
	btn.TextSize = 18
	btn.TextColor3 = COL_TEXT_MAIN
	btn.Active = true
	btn.Selectable = true
	btn.ZIndex = 34
	btn.Parent = aimSensHost
	addCorner(btn, 9)
	local st = addStroke(btn, COL_STEEL_BORDER, 1.4, 0.22)
	table.insert(aimSensButtons, { val = opt.val, btn = btn, stroke = st })

	btn.Activated:Connect(function()
		localPlayer:SetAttribute("CameraSensitivity", opt.val)
		syncAimSensitivityUI()
	end)
end

syncCameraViewToggleUI()
syncAimSensitivityUI()
localPlayer:GetAttributeChangedSignal("OnFootCameraMode"):Connect(syncCameraViewToggleUI)
localPlayer:GetAttributeChangedSignal("CameraSensitivity"):Connect(syncAimSensitivityUI)

-- Row 3: Oversized Volume Sliders (`17px` row labels, `20px` `-`/`+` buttons, `18px` readout)
local activeSliderDrag: ((screenX: number) -> ())? = nil

local function makeVolumeSliderRow(
	name: string,
	labelText: string,
	attrName: string,
	yOffset: number,
	fillColor: Color3
)
	local row = Instance.new("Frame")
	row.Name = name
	row.Size = UDim2.new(1, -28, 0, 52)
	row.Position = UDim2.fromOffset(14, yOffset)
	row.BackgroundColor3 = COL_SLATE_PANEL
	row.BorderSizePixel = 0
	row.ZIndex = 32
	row.Parent = settingsModal
	addCorner(row, 10)
	addStroke(row, COL_STEEL_BORDER, 1.2, 0.26)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.fromOffset(256, 52)
	lbl.Position = UDim2.fromOffset(16, 0)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.Text = labelText
	lbl.TextSize = 17
	lbl.TextColor3 = COL_TEXT_MAIN
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.ZIndex = 33
	lbl.Parent = row

	local minusBtn = Instance.new("TextButton")
	minusBtn.Name = "StepMinus"
	minusBtn.Size = UDim2.fromOffset(42, 38)
	minusBtn.Position = UDim2.fromOffset(280, 7)
	minusBtn.BackgroundColor3 = COL_SLATE_PILL
	minusBtn.Font = Enum.Font.GothamBlack
	minusBtn.Text = "-"
	minusBtn.TextSize = 20
	minusBtn.TextColor3 = COL_TEXT_MAIN
	minusBtn.Active = true
	minusBtn.Selectable = true
	minusBtn.ZIndex = 33
	minusBtn.Parent = row
	addCorner(minusBtn, 8)
	addStroke(minusBtn, COL_STEEL_BORDER, 1.2, 0.28)

	local trackBtn = Instance.new("TextButton")
	trackBtn.Name = "SliderTrack"
	trackBtn.Size = UDim2.fromOffset(400, 16)
	trackBtn.Position = UDim2.fromOffset(336, 18)
	trackBtn.BackgroundColor3 = Color3.fromRGB(8, 12, 19)
	trackBtn.BorderSizePixel = 0
	trackBtn.AutoButtonColor = false
	trackBtn.Text = ""
	trackBtn.Selectable = false
	trackBtn.ZIndex = 33
	trackBtn.Parent = row
	addCorner(trackBtn, 8)
	addStroke(trackBtn, COL_STEEL_BORDER, 1.2, 0.30)

	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = fillColor
	fill.BorderSizePixel = 0
	fill.ZIndex = 34
	fill.Parent = trackBtn
	addCorner(fill, 8)

	local knob = Instance.new("Frame")
	knob.Size = UDim2.fromOffset(24, 24)
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.Position = UDim2.fromScale(1, 0.5)
	knob.BackgroundColor3 = COL_TEXT_MAIN
	knob.BorderSizePixel = 0
	knob.ZIndex = 35
	knob.Parent = trackBtn
	addCorner(knob, 12)
	addStroke(knob, fillColor, 2.0, 0)

	local plusBtn = Instance.new("TextButton")
	plusBtn.Name = "StepPlus"
	plusBtn.Size = UDim2.fromOffset(42, 38)
	plusBtn.Position = UDim2.fromOffset(750, 7)
	plusBtn.BackgroundColor3 = COL_SLATE_PILL
	plusBtn.Font = Enum.Font.GothamBlack
	plusBtn.Text = "+"
	plusBtn.TextSize = 20
	plusBtn.TextColor3 = COL_TEXT_MAIN
	plusBtn.Active = true
	plusBtn.Selectable = true
	plusBtn.ZIndex = 33
	plusBtn.Parent = row
	addCorner(plusBtn, 8)
	addStroke(plusBtn, COL_STEEL_BORDER, 1.2, 0.28)

	local pctLbl = Instance.new("TextLabel")
	pctLbl.Size = UDim2.fromOffset(82, 52)
	pctLbl.Position = UDim2.new(1, -14, 0, 0)
	pctLbl.AnchorPoint = Vector2.new(1, 0)
	pctLbl.BackgroundTransparency = 1
	pctLbl.Font = Enum.Font.GothamBlack
	pctLbl.Text = "100%"
	pctLbl.TextSize = 18
	pctLbl.TextColor3 = fillColor
	pctLbl.TextXAlignment = Enum.TextXAlignment.Right
	pctLbl.ZIndex = 33
	pctLbl.Parent = row

	local function applyValue(v: number)
		local clamped = math.clamp(math.round(v * 20) / 20, 0, 1)
		localPlayer:SetAttribute(attrName, clamped)
		if attrName == "SFXVolume" then
			localPlayer:SetAttribute("EngineSoundEnabled", clamped > 0.001)
		end
		fill.Size = UDim2.fromScale(clamped, 1)
		knob.Position = UDim2.fromScale(clamped, 0.5)
		pctLbl.Text = if clamped <= 0.001 then "MUTE" else string.format("%d%%", math.round(clamped * 100))
	end

	local function setFromScreenX(screenX: number)
		local absX = trackBtn.AbsolutePosition.X
		local absW = math.max(1, trackBtn.AbsoluteSize.X)
		applyValue((screenX - absX) / absW)
	end

	trackBtn.InputBegan:Connect(function(inp: InputObject)
		if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
			setFromScreenX(inp.Position.X)
			activeSliderDrag = setFromScreenX
		end
	end)
	minusBtn.Activated:Connect(function()
		local cur = tonumber(localPlayer:GetAttribute(attrName)) or 1.0
		applyValue(cur - 0.1)
	end)
	plusBtn.Activated:Connect(function()
		local cur = tonumber(localPlayer:GetAttribute(attrName)) or 1.0
		applyValue(cur + 0.1)
	end)

	applyValue(tonumber(localPlayer:GetAttribute(attrName)) or 1.0)
end

UserInputService.InputChanged:Connect(function(inp: InputObject)
	if activeSliderDrag and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
		activeSliderDrag(inp.Position.X)
	end
end)
UserInputService.InputEnded:Connect(function(inp: InputObject)
	if activeSliderDrag and (inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch) then
		activeSliderDrag = nil
	end
end)

makeVolumeSliderRow("SFXSliderRow", "SFX & ENGINE VOLUME", "SFXVolume", 238, COL_ACCENT_CYAN)
makeVolumeSliderRow("MusicSliderRow", "MUSIC VOLUME", "MusicVolume", 298, COL_ACCENT_AMBER)

-- Row 4: 4 Cold Grey Overcast Weather Modes (`16px` section label, `18px` buttons)
local weatherSection = Instance.new("Frame")
weatherSection.Name = "ColdWeatherAtmosphereSection"
weatherSection.Size = UDim2.new(1, -28, 0, 94)
weatherSection.Position = UDim2.fromOffset(14, 358)
weatherSection.BackgroundColor3 = COL_SLATE_PANEL
weatherSection.BorderSizePixel = 0
weatherSection.ZIndex = 32
weatherSection.Parent = settingsModal
addCorner(weatherSection, 10)
addStroke(weatherSection, COL_STEEL_BORDER, 1.2, 0.26)

local weatherTitle = Instance.new("TextLabel")
weatherTitle.Size = UDim2.new(1, -28, 0, 24)
weatherTitle.Position = UDim2.fromOffset(16, 7)
weatherTitle.BackgroundTransparency = 1
weatherTitle.Font = Enum.Font.GothamBlack
weatherTitle.Text = "CITY WEATHER"
weatherTitle.TextSize = 16
weatherTitle.TextColor3 = COL_TEXT_MUTED
weatherTitle.TextXAlignment = Enum.TextXAlignment.Left
weatherTitle.ZIndex = 33
weatherTitle.Parent = weatherSection

local weatherRow = Instance.new("Frame")
weatherRow.Size = UDim2.new(1, -32, 0, 48)
weatherRow.Position = UDim2.fromOffset(16, 36)
weatherRow.BackgroundTransparency = 1
weatherRow.ZIndex = 33
weatherRow.Parent = weatherSection

local weatherLayout = Instance.new("UIListLayout")
weatherLayout.FillDirection = Enum.FillDirection.Horizontal
weatherLayout.Padding = UDim.new(0, 10)
weatherLayout.SortOrder = Enum.SortOrder.LayoutOrder
weatherLayout.Parent = weatherRow

local WEATHER_PRESETS = {
	{ id = "OvercastCold", label = "OVERCAST", localMode = "Overcast", color = COL_ACCENT_AMBER },
	{ id = "SnowFlurry", label = "SNOW FLURRY", localMode = "Snowy", color = COL_ACCENT_AMBER },
	{ id = "HeavySnowCover", label = "HEAVY SNOW", localMode = "Snowy", color = COL_ACCENT_AMBER },
	{ id = "ColdRainStorm", label = "RAIN STORM", localMode = "Rainy", color = COL_ACCENT_AMBER },
}

local weatherPillUIs: { [string]: { btn: TextButton, stroke: UIStroke } } = {}

local function normalizeColdWeatherId(raw: string): string
	if raw == "OvercastCold" or raw == "SnowFlurry" or raw == "HeavySnowCover" or raw == "ColdRainStorm" then
		return raw
	elseif raw == "WinterSnow" then
		return "HeavySnowCover"
	elseif raw == "RainStorm" then
		return "ColdRainStorm"
	end
	return "OvercastCold"
end

local function applyWeatherSelection(rawPresetId: string, fireServer: boolean)
	local presetId = normalizeColdWeatherId(rawPresetId)
	for _, wp in ipairs(WEATHER_PRESETS) do
		local ui = weatherPillUIs[wp.id]
		local active = (wp.id == presetId)
		if ui then
			ui.btn.BackgroundColor3 = if active then wp.color else COL_SLATE_PILL
			ui.btn.TextColor3 = if active then Color3.fromRGB(10, 14, 22) else COL_TEXT_MAIN
			ui.stroke.Color = if active then Color3.new(1, 1, 1) else COL_STEEL_BORDER
			ui.stroke.Thickness = if active then 2.0 else 1.3
		end
		if active then
			localPlayer:SetAttribute("WeatherName", wp.id)
			localPlayer:SetAttribute("WeatherPreference", wp.id)
			localPlayer:SetAttribute("WeatherMode", wp.localMode)
		end
	end

	if fireServer then
		fireRemoteServer("SelectWeatherPreset", presetId)
	end
end

for idx, wp in ipairs(WEATHER_PRESETS) do
	local btn = Instance.new("TextButton")
	btn.Name = "WeatherPreset_" .. wp.id
	btn.LayoutOrder = idx
	btn.Size = UDim2.fromOffset(207, 48)
	btn.BackgroundColor3 = COL_SLATE_PILL
	btn.BorderSizePixel = 0
	btn.Font = Enum.Font.GothamBlack
	btn.Text = wp.label
	btn.TextSize = 18
	btn.TextColor3 = COL_TEXT_MAIN
	btn.Active = true
	btn.Selectable = true
	btn.ZIndex = 34
	btn.Parent = weatherRow
	addCorner(btn, 9)
	local st = addStroke(btn, COL_STEEL_BORDER, 1.3, 0.22)
	weatherPillUIs[wp.id] = { btn = btn, stroke = st }

	btn.Activated:Connect(function()
		applyWeatherSelection(wp.id, true)
	end)
end

applyWeatherSelection(
	tostring(Workspace:GetAttribute("WeatherName") or localPlayer:GetAttribute("WeatherName") or "OvercastCold"),
	false
)
Workspace:GetAttributeChangedSignal("WeatherName"):Connect(function()
	local serverWeather = Workspace:GetAttribute("WeatherName")
	if type(serverWeather) == "string" and serverWeather ~= "" then
		applyWeatherSelection(serverWeather, false)
	end
end)

-- Row 5: Bottom 2x2 Option Tiles (`438 x 68` cells, `18px` button text)
local bottomRow = Instance.new("Frame")
bottomRow.Name = "BottomSettingsGrid"
bottomRow.Size = UDim2.new(1, -28, 0, 152)
bottomRow.Position = UDim2.fromOffset(14, 464)
bottomRow.BackgroundTransparency = 1
bottomRow.ZIndex = 32
bottomRow.Parent = settingsModal

local bottomGrid = Instance.new("UIGridLayout")
bottomGrid.CellSize = UDim2.fromOffset(438, 68)
bottomGrid.CellPadding = UDim2.fromOffset(16, 12)
bottomGrid.SortOrder = Enum.SortOrder.LayoutOrder
bottomGrid.Parent = bottomRow

local CONTROL_SCHEMES = {
	{ val = "Auto", label = "CONTROLS: AUTO" },
	{ val = "PC Keyboard", label = "CONTROLS: PC KEYBOARD" },
	{ val = "Console Gamepad", label = "CONTROLS: GAMEPAD" },
	{ val = "iPad / Touch", label = "CONTROLS: TOUCH / TABLET" },
}
local controlIdx = 1
do
	local currentOverride = tostring(localPlayer:GetAttribute("ControlSchemeOverride") or "Auto")
	for i, cs in ipairs(CONTROL_SCHEMES) do
		if cs.val == currentOverride then
			controlIdx = i
			break
		end
	end
end
do
	local btn, lbl
	btn, lbl = makeLargePillButton({
		name = "ControlSchemeTile",
		label = CONTROL_SCHEMES[controlIdx].label,
		size = UDim2.fromOffset(438, 68),
		layoutOrder = 1,
		textSize = 18,
		zIndex = 33,
		parent = bottomRow,
		onClick = function()
			controlIdx = (controlIdx % #CONTROL_SCHEMES) + 1
			local cs = CONTROL_SCHEMES[controlIdx]
			localPlayer:SetAttribute("ControlSchemeOverride", cs.val)
			lbl.Text = cs.label
		end,
	})
	local _ = btn
end

do
	local isArcade = tostring(localPlayer:GetAttribute("DrivingMode") or "Progressive") == "Arcade"
	local btn, lbl
	btn, lbl = makeLargePillButton({
		name = "DrivingModeTile",
		label = if isArcade then "DRIVING: TURBO ARCADE" else "DRIVING: STANDARD",
		size = UDim2.fromOffset(438, 68),
		layoutOrder = 2,
		textSize = 18,
		zIndex = 33,
		parent = bottomRow,
		onClick = function()
			local cur = tostring(localPlayer:GetAttribute("DrivingMode") or "Progressive")
			local nextMode = if cur == "Progressive" then "Arcade" else "Progressive"
			localPlayer:SetAttribute("DrivingMode", nextMode)
			lbl.Text = if nextMode == "Arcade" then "DRIVING: TURBO ARCADE" else "DRIVING: STANDARD"
		end,
	})
	local _ = btn
end

local GRAPHICS_MODES = { "Auto", "High", "Medium", "Low" }
local gfxIdx = 1
do
	local curGfx = tostring(localPlayer:GetAttribute("GraphicsQuality") or "Auto")
	for i, g in ipairs(GRAPHICS_MODES) do
		if g == curGfx then
			gfxIdx = i
			break
		end
	end
end
do
	local btn, lbl
	btn, lbl = makeLargePillButton({
		name = "GraphicsQualityTile",
		label = "GRAPHICS: " .. string.upper(GRAPHICS_MODES[gfxIdx]),
		size = UDim2.fromOffset(438, 68),
		layoutOrder = 3,
		textSize = 18,
		zIndex = 33,
		parent = bottomRow,
		onClick = function()
			gfxIdx = (gfxIdx % #GRAPHICS_MODES) + 1
			local gm = GRAPHICS_MODES[gfxIdx]
			localPlayer:SetAttribute("GraphicsQuality", gm)
			lbl.Text = "GRAPHICS: " .. string.upper(gm)
		end,
	})
	local _ = btn
end

do
	local shakeOn = (tonumber(localPlayer:GetAttribute("CameraShakeScale")) or 1.0) > 0.05
	local btn, lbl
	btn, lbl = makeLargePillButton({
		name = "CameraShakeTile",
		label = if shakeOn then "IMPACT SHAKE: ON" else "IMPACT SHAKE: OFF",
		size = UDim2.fromOffset(438, 68),
		layoutOrder = 4,
		textSize = 18,
		zIndex = 33,
		parent = bottomRow,
		onClick = function()
			shakeOn = not shakeOn
			localPlayer:SetAttribute("CameraShakeScale", if shakeOn then 1.0 else 0.0)
			lbl.Text = if shakeOn then "IMPACT SHAKE: ON" else "IMPACT SHAKE: OFF"
		end,
	})
	local _ = btn
end

--------------------------------------------------------------------------------
-- 2B. LARGE-TEXT PLAYER FEEDBACK MODAL (`780 x 512`, `18px-22px` Labels & Buttons)
--------------------------------------------------------------------------------
feedbackBackdrop = Instance.new("TextButton")
feedbackBackdrop.Name = "FeedbackModalBackdrop"
feedbackBackdrop.Size = UDim2.fromScale(1, 1)
feedbackBackdrop.BackgroundColor3 = COL_BACKDROP
feedbackBackdrop.BackgroundTransparency = 0.22
feedbackBackdrop.BorderSizePixel = 0
feedbackBackdrop.AutoButtonColor = false
feedbackBackdrop.Text = ""
feedbackBackdrop.Active = true
feedbackBackdrop.Selectable = false
feedbackBackdrop.Visible = false
feedbackBackdrop.ZIndex = 42
feedbackBackdrop.Parent = screenGui

local feedbackCard = Instance.new("Frame")
feedbackCard.Name = "FeedbackModalCard"
feedbackCard.Size = UDim2.fromOffset(780, 512)
feedbackCard.Position = UDim2.fromScale(0.5, 0.5)
feedbackCard.AnchorPoint = Vector2.new(0.5, 0.5)
feedbackCard.BackgroundColor3 = COL_COMMAND_GLASS
feedbackCard.BackgroundTransparency = 0
feedbackCard.BorderSizePixel = 0
feedbackCard.Active = true
feedbackCard.ZIndex = 43
feedbackCard.Parent = feedbackBackdrop
addCorner(feedbackCard, 18)
addStroke(feedbackCard, COL_DARK_OUTLINE, 3.0, 0.0)

makeOverlappingRedCloseButton("CloseFeedbackBtn", 48, feedbackCard, function()
	feedbackBackdrop.Visible = false
end)
feedbackBackdrop.Activated:Connect(function()
	feedbackBackdrop.Visible = false
end)

local fbHeader = Instance.new("Frame")
fbHeader.Size = UDim2.new(1, -28, 0, 56)
fbHeader.Position = UDim2.fromOffset(14, 12)
fbHeader.BackgroundColor3 = COL_SLATE_PANEL
fbHeader.BorderSizePixel = 0
fbHeader.ZIndex = 44
fbHeader.Parent = feedbackCard
addCorner(fbHeader, 12)
addStroke(fbHeader, COL_STEEL_BORDER, 1.4, 0.20)

local fbTitle = Instance.new("TextLabel")
fbTitle.Size = UDim2.new(1, -72, 1, 0)
fbTitle.Position = UDim2.fromOffset(18, 0)
fbTitle.BackgroundTransparency = 1
fbTitle.Font = Enum.Font.FredokaOne
fbTitle.Text = "PLAYER FEEDBACK  -  +$500 & +5 CORES"
fbTitle.TextSize = 24
fbTitle.TextColor3 = COL_TEXT_GOLD
fbTitle.TextTruncate = Enum.TextTruncate.AtEnd
fbTitle.TextXAlignment = Enum.TextXAlignment.Left
fbTitle.ZIndex = 45
fbTitle.Parent = fbHeader
addTextOutline(fbTitle, 2.0)

local selectedStars = 5
local selectedTopic = "LOVE THE ACTION"

local starRowLbl = Instance.new("TextLabel")
starRowLbl.Size = UDim2.new(1, -32, 0, 26)
starRowLbl.Position = UDim2.fromOffset(18, 78)
starRowLbl.BackgroundTransparency = 1
starRowLbl.Font = Enum.Font.GothamBold
starRowLbl.Text = "1. HOW FUN IS ALIEN CITY DEFENSE?"
starRowLbl.TextSize = 18
starRowLbl.TextColor3 = COL_TEXT_MUTED
starRowLbl.TextXAlignment = Enum.TextXAlignment.Left
starRowLbl.ZIndex = 44
starRowLbl.Parent = feedbackCard

local starRow = Instance.new("Frame")
starRow.Size = UDim2.new(1, -32, 0, 52)
starRow.Position = UDim2.fromOffset(16, 108)
starRow.BackgroundTransparency = 1
starRow.ZIndex = 44
starRow.Parent = feedbackCard
local starLayout = Instance.new("UIListLayout")
starLayout.FillDirection = Enum.FillDirection.Horizontal
starLayout.Padding = UDim.new(0, 10)
starLayout.SortOrder = Enum.SortOrder.LayoutOrder
starLayout.Parent = starRow

local starButtons: { { idx: number, btn: TextButton, st: UIStroke } } = {}
local function refreshStarsUI()
	for _, item in ipairs(starButtons) do
		local lit = item.idx <= selectedStars
		item.btn.BackgroundColor3 = if lit then Color3.fromRGB(245, 184, 42) else COL_SLATE_PILL
		item.btn.TextColor3 = if lit then Color3.fromRGB(14, 18, 26) else COL_TEXT_MAIN
		item.st.Color = if lit then Color3.fromRGB(255, 226, 120) else COL_STEEL_BORDER
	end
end
for sIdx = 1, 5 do
	local sb = Instance.new("TextButton")
	sb.Name = "StarBtn_" .. tostring(sIdx)
	sb.LayoutOrder = sIdx
	sb.Size = UDim2.fromOffset(141, 48)
	sb.BorderSizePixel = 0
	sb.Font = Enum.Font.GothamBlack
	sb.Text = tostring(sIdx) .. (if sIdx == 1 then " STAR" else " STARS")
	sb.TextSize = 18
	sb.Active = true
	sb.Selectable = true
	sb.ZIndex = 45
	sb.Parent = starRow
	addCorner(sb, 9)
	local sst = addStroke(sb, COL_STEEL_BORDER, 1.4, 0.18)
	table.insert(starButtons, { idx = sIdx, btn = sb, st = sst })
	sb.Activated:Connect(function()
		selectedStars = sIdx
		refreshStarsUI()
	end)
end
refreshStarsUI()

local topicLbl = Instance.new("TextLabel")
topicLbl.Size = UDim2.new(1, -32, 0, 26)
topicLbl.Position = UDim2.fromOffset(18, 170)
topicLbl.BackgroundTransparency = 1
topicLbl.Font = Enum.Font.GothamBold
topicLbl.Text = "2. PICK A TOPIC:"
topicLbl.TextSize = 18
topicLbl.TextColor3 = COL_TEXT_MUTED
topicLbl.TextXAlignment = Enum.TextXAlignment.Left
topicLbl.ZIndex = 44
topicLbl.Parent = feedbackCard

local topicGridHost = Instance.new("Frame")
topicGridHost.Size = UDim2.new(1, -32, 0, 108)
topicGridHost.Position = UDim2.fromOffset(16, 200)
topicGridHost.BackgroundTransparency = 1
topicGridHost.ZIndex = 44
topicGridHost.Parent = feedbackCard
local topicGrid = Instance.new("UIGridLayout")
topicGrid.CellSize = UDim2.fromOffset(241, 46)
topicGrid.CellPadding = UDim2.fromOffset(12, 10)
topicGrid.SortOrder = Enum.SortOrder.LayoutOrder
topicGrid.Parent = topicGridHost

local TOPICS = {
	"LOVE THE ACTION",
	"ALIENS & BOSSES",
	"GUNS & VESTS",
	"CARS & DRIVING",
	"TOO HARD / EASY",
	"FOUND A BUG",
}
local topicButtons: { { topic: string, btn: TextButton, st: UIStroke } } = {}
local function refreshTopicsUI()
	for _, item in ipairs(topicButtons) do
		local active = (item.topic == selectedTopic)
		item.btn.BackgroundColor3 = if active then COL_ACCENT_AMBER else COL_SLATE_PILL
		item.btn.TextColor3 = if active then Color3.fromRGB(11, 14, 20) else COL_TEXT_MAIN
		item.st.Color = if active then COL_ACCENT_AMBER_HOVER else COL_STEEL_BORDER
	end
end
for tIdx, tName in ipairs(TOPICS) do
	local tb = Instance.new("TextButton")
	tb.Name = "TopicBtn_" .. tostring(tIdx)
	tb.LayoutOrder = tIdx
	tb.BorderSizePixel = 0
	tb.Font = Enum.Font.GothamBlack
	tb.Text = tName
	tb.TextSize = 18
	tb.Active = true
	tb.Selectable = true
	tb.ZIndex = 45
	tb.Parent = topicGridHost
	addCorner(tb, 9)
	local tst = addStroke(tb, COL_STEEL_BORDER, 1.3, 0.22)
	table.insert(topicButtons, { topic = tName, btn = tb, st = tst })
	tb.Activated:Connect(function()
		selectedTopic = tName
		refreshTopicsUI()
	end)
end
refreshTopicsUI()

local fbNoteBox = Instance.new("TextBox")
fbNoteBox.Name = "FeedbackNoteInput"
fbNoteBox.Size = UDim2.new(1, -32, 0, 96)
fbNoteBox.Position = UDim2.fromOffset(16, 318)
fbNoteBox.BackgroundColor3 = COL_SLATE_PANEL
fbNoteBox.BorderSizePixel = 0
fbNoteBox.ClearTextOnFocus = false
fbNoteBox.Font = Enum.Font.GothamMedium
fbNoteBox.PlaceholderText = "Optional: Tell us what you liked or what to add next (max 180 chars)..."
fbNoteBox.PlaceholderColor3 = COL_TEXT_MUTED
fbNoteBox.Text = ""
fbNoteBox.TextSize = 18
fbNoteBox.TextColor3 = COL_TEXT_MAIN
fbNoteBox.TextWrapped = true
fbNoteBox.TextXAlignment = Enum.TextXAlignment.Left
fbNoteBox.TextYAlignment = Enum.TextYAlignment.Top
fbNoteBox.ZIndex = 45
fbNoteBox.Parent = feedbackCard
addCorner(fbNoteBox, 10)
addStroke(fbNoteBox, COL_STEEL_BORDER, 1.2, 0.24)
local fbPad = Instance.new("UIPadding")
fbPad.PaddingLeft = UDim.new(0, 12)
fbPad.PaddingRight = UDim.new(0, 12)
fbPad.PaddingTop = UDim.new(0, 10)
fbPad.Parent = fbNoteBox

local fbStatusLbl = Instance.new("TextLabel")
fbStatusLbl.Size = UDim2.new(1, -286, 0, 56)
fbStatusLbl.Position = UDim2.fromOffset(18, 432)
fbStatusLbl.BackgroundTransparency = 1
fbStatusLbl.Font = Enum.Font.GothamBold
fbStatusLbl.Text = "Tap stars & send! Filtered safely by Roblox TextService."
fbStatusLbl.TextSize = 18
fbStatusLbl.TextColor3 = COL_TEXT_MUTED
fbStatusLbl.TextWrapped = true
fbStatusLbl.TextXAlignment = Enum.TextXAlignment.Left
fbStatusLbl.ZIndex = 45
fbStatusLbl.Parent = feedbackCard

local fbSubmitBtn = Instance.new("TextButton")
fbSubmitBtn.Name = "SubmitFeedbackBtn"
fbSubmitBtn.Size = UDim2.fromOffset(244, 56)
fbSubmitBtn.Position = UDim2.new(1, -260, 0, 432)
fbSubmitBtn.BackgroundColor3 = COL_ACCENT_AMBER
fbSubmitBtn.BorderSizePixel = 0
fbSubmitBtn.Font = Enum.Font.GothamBlack
fbSubmitBtn.Text = "SEND FEEDBACK"
fbSubmitBtn.TextSize = 19
fbSubmitBtn.TextColor3 = Color3.fromRGB(11, 14, 20)
fbSubmitBtn.Active = true
fbSubmitBtn.Selectable = true
fbSubmitBtn.ZIndex = 45
fbSubmitBtn.Parent = feedbackCard
addCorner(fbSubmitBtn, 10)
addStroke(fbSubmitBtn, COL_ACCENT_AMBER_HOVER, 1.4, 0.12)

fbSubmitBtn.Activated:Connect(function()
	if submittingFeedback then
		return
	end
	submittingFeedback = true
	fbSubmitBtn.Text = "SENDING..."
	task.spawn(function()
		local ok, res = pcall(function()
			local fn = Remotes and Remotes.GetFunction and Remotes.GetFunction("SubmitPlayerFeedback")
			if fn then
				return fn:InvokeServer({
					Rating = selectedStars,
					Topic = selectedTopic,
					Note = string.sub(fbNoteBox.Text or "", 1, 180),
				})
			end
			return { Success = false, Message = "Feedback service warming up." }
		end)
		submittingFeedback = false
		fbSubmitBtn.Text = "SEND FEEDBACK"
		if ok and type(res) == "table" then
			fbStatusLbl.Text = tostring(res.Message or "Thank you for your feedback!")
			if res.Success then
				fbNoteBox.Text = ""
				if localPlayer:GetAttribute("FeedbackRewardClaimed") == true then
					local _ = openFeedbackFromSettingsBtn
					openFeedbackFromSettingsLbl.Text = "FEEDBACK"
					fbTitle.Text = "PLAYER FEEDBACK  -  THANK YOU DEFENDER!"
				end
			end
		else
			fbStatusLbl.Text = "Could not send right now -- try again shortly."
		end
	end)
end)

bindCamera()

--------------------------------------------------------------------------------
-- 3. `ActiveModal` & `HomeMenuActive` REDIRECTS (Never Show Old Title Trap!)
--------------------------------------------------------------------------------
homeRoot:GetPropertyChangedSignal("Visible"):Connect(function()
	if homeRoot.Visible then
		homeRoot.Visible = false
		homeRoot.Active = false
		if not suppressHomeMenuRedirect and (os.clock() - lastSettingsClosedByToggleAt) > 0.10 then
			setSettingsOpen(true)
		end
	end
end)

localPlayer:GetAttributeChangedSignal("ActiveModal"):Connect(function()
	local active = tostring(localPlayer:GetAttribute("ActiveModal") or "")
	if active == "Settings" then
		if not settingsBackdrop.Visible then
			setSettingsOpen(true)
		end
	elseif active == "HomeMenu" then
		-- Redirect any legacy HomeMenu request straight into the large-text Settings Modal
		setSettingsOpen(true)
	else
		if settingsBackdrop.Visible or (settingsModal and settingsModal.Visible) then
			syncSettingsVisibility(false)
		end
		if feedbackBackdrop.Visible then
			feedbackBackdrop.Visible = false
		end
	end
end)

localPlayer.AttributeChanged:Connect(function(attr: string)
	if attr == "ToggleSettingsUI" or attr == "ToggleHomeMenuUI" or attr == "ToggleHomeMenu" then
		toggleSettingsDebounced()
	elseif attr == "HomeMenuActive" then
		if localPlayer:GetAttribute("HomeMenuActive") == true then
			if suppressHomeMenuRedirect then
				return
			end
			localPlayer:SetAttribute("HomeMenuActive", false)
			localPlayer:SetAttribute("HomeMenuCameraActive", false)
			if (os.clock() - lastSettingsClosedByToggleAt) > 0.10 then
				setSettingsOpen(true)
			end
		end
	elseif attr == "HomeMenuCameraActive" then
		if localPlayer:GetAttribute("HomeMenuCameraActive") == true then
			localPlayer:SetAttribute("HomeMenuCameraActive", false)
		end
	end
end)

UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if UserInputService:GetFocusedTextBox() then
		return
	end

	local kc = input.KeyCode
	if kc == Enum.KeyCode.Escape then
		if feedbackBackdrop.Visible then
			feedbackBackdrop.Visible = false
			return
		elseif settingsBackdrop.Visible then
			setSettingsOpen(false)
			return
		end
	end

	if kc == Enum.KeyCode.ButtonStart then
		local tutStage = tonumber(localPlayer:GetAttribute("TutorialHudStage"))
		local tutorialRunning = (localPlayer:GetAttribute("TutorialActive") == true) or (tutStage ~= nil and tutStage < 5)
		if not tutorialRunning then
			toggleSettingsDebounced()
		end
		return
	end

	if processed then
		return
	end

	if kc == Enum.KeyCode.P then
		toggleSettingsDebounced()
	elseif kc == Enum.KeyCode.Return then
		local activeBoothId = tonumber(localPlayer:GetAttribute("InSquadBoothId")) or 0
		if
			localPlayer:GetAttribute("InCommandLobby") == true
			and activeBoothId >= 1
			and tostring(localPlayer:GetAttribute("SquadBoothState") or "") == "Countdown"
			and localPlayer:GetAttribute("SquadBoothIsLeader") == true
			and not settingsBackdrop.Visible
			and not feedbackBackdrop.Visible
			and localPlayer:GetAttribute("StoryCutscenePlaying") ~= true
		then
			fireRemoteServer("SquadDeployNow", "StartNow", activeBoothId)
		end
	end
end)

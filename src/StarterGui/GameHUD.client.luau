--!strict
--[[
	GameHUD.client.luau
	World of Destruction: Alien City Defense (Cloud Version 15)

	1. Joyful Hangar Showcase Hub (`InCommandLobby == true`):
	   - Top-Left: Compact circular `HangarSettingsBtn` + `HangarReplayCoachBtn` (`?`), frameless outlined
	     vehicle title + tier/cash multiplier subtitle + XP line, and golden `-70%` Featured Exotic Square Card
	     with live 3D `ViewportFrame` and `HH:MM:SS` countdown.
	   - Center 3D On-Vehicle Interactive Upgrade Hotspots (`46x46px` double-ring icon bubbles, zero text clutter):
	     `Hotspot_Weapon`, `Hotspot_Turret`, `Hotspot_Armor`, `Hotspot_Speed`, `Hotspot_Paint` projected onto
	     `ClientHangarDisplayVehicle` / `HangarVehicleCenterPos` via `Camera:WorldToViewportPoint`.
	   - Top-Right: `HangarCashPill` (tilted green dollar-bill icon, lime-yellow `$Cash`, green `+` `HangarAddCashBtn`)
	     + 5-row `HangarUpgradeStack` (`HangarUpgradeRow_Weapon`, `HangarUpgradeRow_Turret`, `HangarUpgradeRow_Armor`,
	     `HangarUpgradeRow_Speed`, `HangarUpgradeRow_Paint`) with `N/30` progress bars and green up-arrow badges.
	   - Bottom-Left: `HangarBottomDock` (`HangarInventoryBtn`, `HangarShopBtn`, `HangarRewardsBtn` + red `1` badge),
	     glossy royal-blue `HangarFreeGiftBtn`, and glossy sky-blue `HangarWavePassBtn` (`ALIEN BLITZ` / `TIER N/50`).
	   - Bottom-Right: Chunky beveled golden `HangarPlayBtn` (`PLAY` / `LEO'S CITY - WAVE N`) + `HangarSquadWalkBtn`
	     (`4P SQUAD PODS` / `BACK TO HANGAR`) toggling walkable 4-player Squad Teleporter Booth mode.
	2. `DailyRewardsModal` (7-day radial-sunburst reward grid + `DailyRewardClaimBtn` + `DailyRewardCloseBtn`)
	   & `FreeGiftModal` (royal-blue bonus banner + 3 milestone tiles + `FreeGiftClaimBtn` + `FreeGiftCloseBtn`).
	3. Clean, Rounded In-Game Combat HUD (`InCommandLobby ~= true`):
	   - Preserves 100% of Cloud v14 Mission HUD logic (`TALK`, `RESCUE`, `FIRE`, `POLICE`, `ACTIVATE`, `COLLECT`,
	     `RAID`, Tier I-III Spacecraft Raid HUD, and `REACH SHELTER` strictly on `mStep == 3` or `SHELTER`),
	     razor-sharp 4-hairline center reticle + 0.14s X-hitmarker, and directional damage arcs.
	   - Top-Right rounded slate Cash + Cores pill above compact circular radar.
	   - Top-Center rounded `#243246` `WaveThreatBar` + `RaidBossHeaderCard`.
	   - Bottom-Left compact rounded emerald HP + sky-blue Shield + Level bar card.
	   - Bottom-Center `QuickGearBar` (`HudInventoryBtn`, `HudShopBtn`, `HudDriveBtn`, `HudMapBtn`, `HudHangarBtn`).
]]

local CollectionService = game:GetService("CollectionService")
local GamepadService = game:GetService("GamepadService")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

-- Disable Roblox's default overlapping player list
pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
end)
task.spawn(function()
	for _ = 1, 5 do
		local ok = pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
		end)
		if ok then
			break
		end
		task.wait(0.5)
	end
end)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

if player:GetAttribute("ActiveModal") == nil then
	player:SetAttribute("ActiveModal", if player:GetAttribute("HomeMenuActive") == true then "HomeMenu" else "")
end
if player:GetAttribute("OnFootCameraMode") == nil then
	player:SetAttribute("OnFootCameraMode", "FirstPerson")
end

local GameConfig: any = nil
local VehicleCatalog: any = nil
local Remotes: any = nil
do
	local shared = ReplicatedStorage:WaitForChild("Shared", 10)
	if shared then
		local gcModule = shared:FindFirstChild("GameConfig")
		if gcModule and gcModule:IsA("ModuleScript") then
			local ok, mod = pcall(require, gcModule)
			if ok then
				GameConfig = mod
			end
		end
		local vcModule = shared:FindFirstChild("VehicleCatalog")
		if vcModule and vcModule:IsA("ModuleScript") then
			local ok, mod = pcall(require, vcModule)
			if ok then
				VehicleCatalog = mod
			end
		end
		local remModule = shared:FindFirstChild("Remotes")
		if remModule and remModule:IsA("ModuleScript") then
			local ok, mod = pcall(require, remModule)
			if ok then
				Remotes = mod
			end
		end
	end
end

do
	local existingHud = playerGui:FindFirstChild("WorldOfDestructionHUD")
	if existingHud then
		existingHud:Destroy()
	end
end

local gui = Instance.new("ScreenGui")
gui.Name = "WorldOfDestructionHUD"
gui.IgnoreGuiInset = false
gui.ResetOnSpawn = false
gui.DisplayOrder = 5
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Enabled = (player:GetAttribute("HomeMenuActive") ~= true)
	and (tostring(player:GetAttribute("ActiveModal") or "") == "")
gui.Parent = playerGui

local uiScale = Instance.new("UIScale")
uiScale.Name = "HUDAutoScale"
uiScale.Scale = 1.0
uiScale.Parent = gui

do
	local cameraConn: RBXScriptConnection? = nil
	local function isPreferredInputTouch(): boolean
		local okPref, pref = pcall(function()
			return (UserInputService :: any).PreferredInput
		end)
		if okPref and pref == Enum.PreferredInput.Touch then
			return UserInputService.TouchEnabled and not UserInputService.GamepadEnabled
		end
		return false
	end

	local function resolveHudDeviceProfile(vp: Vector2): string
		local explicit = tostring(player:GetAttribute("ActiveDeviceProfile") or "")
		if explicit == "Console" or explicit == "Tablet" or explicit == "Phone" or explicit == "PC" then
			return explicit
		end
		local okTen, isTen = pcall(function()
			return GuiService:IsTenFootInterface()
		end)
		local activePlat = tostring(player:GetAttribute("ActiveInputPlatform") or "")
		if (okTen and isTen) or activePlat == "Console" or (UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled) then
			return "Console"
		elseif activePlat == "Touch" or isPreferredInputTouch() or (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled and not UserInputService.GamepadEnabled) then
			return if math.min(vp.X, vp.Y) >= 600 then "Tablet" else "Phone"
		end
		return "PC"
	end

	local function updateHudScale()
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local vp = cam.ViewportSize
		if vp.X > 0 and vp.Y > 0 then
			local devProfile = resolveHudDeviceProfile(vp)
			if devProfile == "Console" then
				uiScale.Scale = math.clamp(math.min(vp.X / 1120, vp.Y / 640), 0.88, 1.24)
			elseif devProfile == "Tablet" then
				uiScale.Scale = math.clamp(math.min(vp.X / 1120, vp.Y / 660), 0.82, 1.14)
			elseif devProfile == "Phone" then
				uiScale.Scale = math.clamp(math.min(vp.X / 1240, vp.Y / 700), 0.66, 0.94)
			else
				uiScale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 720), 0.82, 1.14)
			end
		end
	end

	player:GetAttributeChangedSignal("ActiveDeviceProfile"):Connect(updateHudScale)
	player:GetAttributeChangedSignal("ActiveInputPlatform"):Connect(updateHudScale)

	local function bindCameraScale()
		if cameraConn then
			cameraConn:Disconnect()
			cameraConn = nil
		end
		local cam = Workspace.CurrentCamera
		if cam then
			cameraConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(updateHudScale)
			updateHudScale()
		end
	end
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCameraScale)
	bindCameraScale()
end

--------------------------------------------------------------------------------
-- Bright, Toy-Sharp Steel-Navy & Sunny-Gold Color Tokens (100% Pure 7-Bit ASCII)
--------------------------------------------------------------------------------
local SURFACE_PRIMARY = Color3.fromRGB(40, 54, 76) -- #28364C Crisp Steel-Navy Combat Surface
local SURFACE_TRANS = 0.08
local SURFACE_DARK_PILL = Color3.fromRGB(36, 48, 68) -- #243044 Crisp Translucent Steel-Navy Pill
local SURFACE_DOCK = Color3.fromRGB(36, 48, 68) -- #243044 Crisp Translucent Steel-Navy Dock
local SURFACE_MODAL = Color3.fromRGB(66, 86, 114) -- #425672 Bright Steel-Slate Modal Body
local SURFACE_MODAL_HDR = Color3.fromRGB(48, 64, 88) -- #304058 Bright Steel-Slate Modal Header
local SURFACE_ELEVATED = Color3.fromRGB(48, 64, 88)
local SURFACE_BUTTON = Color3.fromRGB(44, 58, 82)
local SURFACE_BUTTON_HOVER = Color3.fromRGB(66, 86, 116)
local SURFACE_TRACK = Color3.fromRGB(20, 28, 42) -- #141C2A High-Contrast Progress Track
local BORDER_DARK = Color3.fromRGB(18, 26, 38) -- #121A26 Crisp Playful Dark Rim
local BORDER_SUBTLE = Color3.fromRGB(116, 142, 178) -- #748EB2 Subtle Light Steel Top-Border Rim
local BORDER_SLATE = Color3.fromRGB(116, 142, 178)
local BORDER_DOCK = Color3.fromRGB(116, 142, 178)
local BORDER_DOCK_BTN = Color3.fromRGB(106, 132, 168)
local TEXT_PRIMARY = Color3.fromRGB(248, 250, 252) -- #F8FAFC Pure Crisp White
local TEXT_MUTED = Color3.fromRGB(214, 224, 238) -- #D6E0EE Bright Readable Slate
local TEXT_CASH_LIME = Color3.fromRGB(190, 242, 100) -- #BEF264 Bright Lime-Yellow Cash
local ACCENT_GOLD = Color3.fromRGB(250, 194, 52) -- #FAC234 Sunny Playful Golden CTA
local ACCENT_GOLD_HOVER = Color3.fromRGB(255, 232, 98) -- #FFE862 Vivid Sunny-Yellow Highlight
local ACCENT_THREAT = Color3.fromRGB(239, 68, 68) -- #EF4444 Coral-Crimson
local ACCENT_CLOSE_RED = Color3.fromRGB(242, 95, 95) -- #F25F5F Overlapping Red Square X
local ACCENT_HP = Color3.fromRGB(34, 197, 94) -- #22C55E Bright Emerald HP
local ACCENT_LIME = Color3.fromRGB(132, 204, 22) -- #84CC16 Bright Lime-Green
local ACCENT_SHIELD = Color3.fromRGB(56, 189, 248) -- #38BDF8 Bright Sky-Blue Shield
local SILVER_SHIELD = Color3.fromRGB(203, 213, 225)
local DARK_INK = Color3.fromRGB(20, 28, 40)
local CROSSHAIR_WHITE = Color3.fromRGB(255, 255, 255)
local CROSSHAIR_STROKE = Color3.fromRGB(5, 7, 11)
local ESCAPE_PURPLE = Color3.fromRGB(168, 85, 247)
local ESCAPE_LAVENDER = Color3.fromRGB(233, 213, 255)
local ESCAPE_EMERALD = Color3.fromRGB(16, 185, 129)
local ESCAPE_EMERALD_BRIGHT = Color3.fromRGB(52, 211, 153)

local MAX_UPGRADE_LEVEL: number = (if GameConfig and tonumber(GameConfig.MaxUpgradeLevel) then math.floor(tonumber(GameConfig.MaxUpgradeLevel) :: number) else 30)

local function setNonInteractiveChild(obj: GuiObject)
	obj.Active = false
	pcall(function()
		(obj :: any).Interactable = false
	end)
end

local function addCorner(parent: Instance, radius: number): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
	return c
end

local function addStroke(parent: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = if transparency ~= nil then transparency else 0.12
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local function addTextStroke(parent: GuiObject, thickness: number?, color: Color3?, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color or BORDER_DARK
	s.Thickness = thickness or 1.8
	s.Transparency = if transparency ~= nil then transparency else 0.06
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.Parent = parent
	return s
end

local function addGradient(parent: Instance, topCol: Color3, midCol: Color3, botCol: Color3, rot: number?): UIGradient
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, topCol),
		ColorSequenceKeypoint.new(0.52, midCol),
		ColorSequenceKeypoint.new(1, botCol),
	})
	g.Rotation = rot or 90
	g.Parent = parent
	return g
end

local function makeFrame(
	name: string,
	size: UDim2,
	pos: UDim2,
	anchor: Vector2,
	bg: Color3,
	trans: number,
	parent: Instance
): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.Size = size
	f.Position = pos
	f.AnchorPoint = anchor
	f.BackgroundColor3 = bg
	f.BackgroundTransparency = trans
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end

local function makeLabel(
	name: string,
	text: string,
	size: UDim2,
	pos: UDim2,
	font: Enum.Font,
	textSize: number,
	color: Color3,
	xAlign: Enum.TextXAlignment,
	parent: Instance
): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.Size = size
	l.Position = pos
	l.BackgroundTransparency = 1
	l.Font = font
	l.Text = text
	l.TextSize = textSize
	l.TextColor3 = color
	l.TextXAlignment = xAlign
	l.Parent = parent
	return l
end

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

local function formatCompactMoney(n: number): string
	local v = math.max(0, math.floor(n))
	if v >= 1000000 then
		return string.format("$%.1fM", v / 1000000)
	elseif v >= 100000 then
		return string.format("$%.1fK", v / 1000)
	end
	return "$" .. formatNumber(v)
end

local function sanitizeAscii(raw: string): string
	local out = string.gsub(raw, "[^\32-\126]", "")
	out = string.gsub(out, "%s+", " ")
	out = string.gsub(out, "^%s+", "")
	out = string.gsub(out, "%s+$", "")
	return out
end

local function playUiChime(pitch: number, volume: number)
	local sfxScale = tonumber(player:GetAttribute("SFXVolume")) or 1.0
	if sfxScale <= 0.001 then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = "rbxasset://sounds/electronicpingshort.wav"
	s.Volume = volume * sfxScale
	s.PlaybackSpeed = pitch
	local grp = SoundService:FindFirstChild("WODClientSFXGroup")
	if grp and grp:IsA("SoundGroup") then
		s.SoundGroup = grp
	end
	s.Parent = SoundService
	s:Play()
	task.delay(0.6, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

local function invokeRemoteFunctionSafe(fnName: string, ...: any): (boolean, any)
	local args = { ... }
	if Remotes and type(Remotes.GetFunction) == "function" then
		local ok, res = pcall(function()
			return Remotes.GetFunction(fnName):InvokeServer(table.unpack(args))
		end)
		if ok then
			return true, res
		end
	end
	local remFolder = ReplicatedStorage:FindFirstChild("Remotes") or ReplicatedStorage:WaitForChild("Remotes", 4)
	local fn = remFolder and remFolder:FindFirstChild(fnName)
	if fn and fn:IsA("RemoteFunction") then
		return pcall(function()
			return fn:InvokeServer(table.unpack(args))
		end)
	end
	return false, nil
end

--------------------------------------------------------------------------------
-- ActiveModal & Cutscene Exclusivity Gate
--------------------------------------------------------------------------------
local MODAL_ATTR_PREFIX = "WODModalOpen_"
local hangarModalState = {
	dailyOpen = false,
	freeGiftOpen = false,
	lastSquadActionFiredAt = {} :: { [string]: number },
	lastHangarPlayFiredAt = -10.0,
	deployingSubtitleUntil = 0.0,
	triggerPlayVisualFeedback = nil :: (() -> ())?,
	civicProxPollAccum = 0.0,
	lastNearCivicKey = "",
}

local function isExternalModalOrCutsceneOpen(): boolean
	if
		player:GetAttribute("HomeMenuActive") == true
		or player:GetAttribute("StoryCutscenePlaying") == true
		or player:GetAttribute("TriggerStoryCutscene") == true
		or player:GetAttribute("WODIntroCamActive") == true
	then
		return true
	end
	local activeModal = tostring(player:GetAttribute("ActiveModal") or "")
	if activeModal ~= "" then
		return true
	end
	for attrName, val in pairs(player:GetAttributes()) do
		if val == true and string.sub(attrName, 1, #MODAL_ATTR_PREFIX) == MODAL_ATTR_PREFIX then
			return true
		end
	end
	return false
end

local function isAnyModalOrMenuOpen(): boolean
	return isExternalModalOrCutsceneOpen() or hangarModalState.dailyOpen or hangarModalState.freeGiftOpen
end

player.AttributeChanged:Connect(function(attrName: string)
	if attrName == "WODModalOpen_Garage" then
		local open = player:GetAttribute("WODModalOpen_Garage") == true
		local cur = tostring(player:GetAttribute("ActiveModal") or "")
		if open and cur ~= "Garage" then
			player:SetAttribute("ActiveModal", "Garage")
		elseif not open and cur == "Garage" then
			player:SetAttribute("ActiveModal", "")
		end
	elseif attrName == "WODModalOpen_Wardrobe" then
		local open = player:GetAttribute("WODModalOpen_Wardrobe") == true
		local cur = tostring(player:GetAttribute("ActiveModal") or "")
		if open and cur ~= "Wardrobe" then
			player:SetAttribute("ActiveModal", "Wardrobe")
		elseif not open and cur == "Wardrobe" then
			player:SetAttribute("ActiveModal", "")
		end
	end
end)

--------------------------------------------------------------------------------
-- Procedural Vector Icons & Reusable Chrome Builders
--------------------------------------------------------------------------------
local function makeRedSquareCloseBtn(name: string, sizePx: number, zBase: number, parent: Instance, onClick: () -> ()): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = UDim2.fromOffset(sizePx, sizePx)
	btn.Position = UDim2.new(1, 10, 0, -10)
	btn.AnchorPoint = Vector2.new(1, 0)
	btn.BackgroundColor3 = ACCENT_CLOSE_RED
	btn.BorderSizePixel = 0
	btn.AutoButtonColor = false
	btn.Active = true
	btn.Selectable = true
	btn.Text = ""
	btn.ZIndex = zBase
	btn.Parent = parent
	addCorner(btn, 13)
	addStroke(btn, BORDER_DARK, 2.6, 0.0)

	local gloss = makeFrame(
		"TopGloss",
		UDim2.new(1, -8, 0, 14),
		UDim2.fromOffset(4, 3),
		Vector2.zero,
		Color3.fromRGB(254, 202, 202),
		0.62,
		btn
	)
	gloss.Active = false
	gloss.ZIndex = zBase + 1
	addCorner(gloss, 8)

	local barLen = math.floor(sizePx * 0.50)
	local barThick = math.max(5, math.floor(sizePx * 0.12))
	for idx, rot in ipairs({ 45, -45 }) do
		local xBar = makeFrame(
			"XBar_" .. tostring(idx),
			UDim2.fromOffset(barLen, barThick),
			UDim2.fromScale(0.5, 0.5),
			Vector2.new(0.5, 0.5),
			Color3.new(1, 1, 1),
			0,
			btn
		)
		xBar.Rotation = rot
		xBar.Active = false
		xBar.ZIndex = zBase + 2
		addCorner(xBar, barThick // 2)
	end

	btn.MouseEnter:Connect(function()
		btn.BackgroundColor3 = Color3.fromRGB(248, 113, 113)
	end)
	btn.MouseLeave:Connect(function()
		btn.BackgroundColor3 = ACCENT_CLOSE_RED
	end)
	btn.Activated:Connect(onClick)
	return btn
end

local function makeDollarBillIcon(parent: Instance, pos: UDim2, anchor: Vector2, zBase: number, scaleMult: number?): Frame
	local sm = scaleMult or 1.0
	local w = math.floor(28 * sm + 0.5)
	local h = math.floor(18 * sm + 0.5)
	local bill = makeFrame("DollarBillIcon", UDim2.fromOffset(w, h), pos, anchor, Color3.fromRGB(34, 197, 94), 0, parent)
	bill.Rotation = -10
	bill.Active = false
	bill.ZIndex = zBase
	addCorner(bill, 4)
	addStroke(bill, BORDER_DARK, 1.5, 0.0)

	local inner = makeFrame(
		"InnerTrim",
		UDim2.new(1, -4, 1, -4),
		UDim2.fromOffset(2, 2),
		Vector2.zero,
		Color3.fromRGB(22, 163, 74),
		0.25,
		bill
	)
	inner.Active = false
	inner.ZIndex = zBase + 1
	addCorner(inner, 3)
	addStroke(inner, Color3.fromRGB(134, 239, 172), 1, 0.25)

	local sym = makeLabel(
		"Sign",
		"$",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Enum.Font.FredokaOne,
		math.max(10, math.floor(12 * sm)),
		Color3.new(1, 1, 1),
		Enum.TextXAlignment.Center,
		bill
	)
	sym.ZIndex = zBase + 2
	return bill
end

local function buildBulletIcon(parent: Instance, zBase: number)
	local host = makeFrame("BulletIcon", UDim2.fromOffset(20, 20), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), Color3.new(0, 0, 0), 1, parent)
	host.Rotation = 35
	host.Active = false
	host.ZIndex = zBase

	local tip = makeFrame("Tip", UDim2.fromOffset(7, 8), UDim2.new(0.5, 0, 0, 1), Vector2.new(0.5, 0), Color3.fromRGB(253, 224, 71), 0, host)
	tip.Active = false
	tip.ZIndex = zBase + 1
	addCorner(tip, 4)

	local casing = makeFrame("Casing", UDim2.fromOffset(7, 10), UDim2.new(0.5, 0, 0, 7), Vector2.new(0.5, 0), Color3.fromRGB(245, 158, 11), 0, host)
	casing.Active = false
	casing.ZIndex = zBase + 1
	addCorner(casing, 1)

	local band = makeFrame("Band", UDim2.fromOffset(7, 2), UDim2.new(0.5, 0, 0, 14), Vector2.new(0.5, 0), Color3.fromRGB(120, 53, 15), 0, host)
	band.Active = false
	band.ZIndex = zBase + 2
end

local function buildTripleAmmoIcon(parent: Instance, zBase: number)
	local host = makeFrame("TripleAmmoIcon", UDim2.fromOffset(22, 20), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), Color3.new(0, 0, 0), 1, parent)
	host.Active = false
	host.ZIndex = zBase

	for idx, dx in ipairs({ -6, 0, 6 }) do
		local tip = makeFrame("Tip_" .. tostring(idx), UDim2.fromOffset(4, 6), UDim2.new(0.5, dx, 0, 2), Vector2.new(0.5, 0), Color3.fromRGB(254, 240, 138), 0, host)
		tip.Active = false
		tip.ZIndex = zBase + 1
		addCorner(tip, 2)

		local shell = makeFrame("Shell_" .. tostring(idx), UDim2.fromOffset(4, 10), UDim2.new(0.5, dx, 0, 7), Vector2.new(0.5, 0), Color3.fromRGB(245, 158, 11), 0, host)
		shell.Active = false
		shell.ZIndex = zBase + 1
		addCorner(shell, 1)
	end
end

local function buildShieldIcon(parent: Instance, zBase: number, mainCol: Color3?)
	local col = mainCol or Color3.fromRGB(34, 197, 94)
	local host = makeFrame("ShieldIcon", UDim2.fromOffset(20, 20), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), Color3.new(0, 0, 0), 1, parent)
	host.Active = false
	host.ZIndex = zBase

	local body = makeFrame("Body", UDim2.fromOffset(14, 12), UDim2.new(0.5, 0, 0, 2), Vector2.new(0.5, 0), col, 0, host)
	body.Active = false
	body.ZIndex = zBase + 1
	addCorner(body, 4)
	addStroke(body, Color3.fromRGB(220, 252, 231), 1.4, 0.1)

	local tip = makeFrame("Point", UDim2.fromOffset(9, 9), UDim2.new(0.5, 0, 0, 10), Vector2.new(0.5, 0), col, 0, host)
	tip.Rotation = 45
	tip.Active = false
	tip.ZIndex = zBase + 1
	addCorner(tip, 2)

	local sheen = makeFrame("Sheen", UDim2.fromOffset(5, 10), UDim2.new(0.5, -2, 0, 4), Vector2.new(0.5, 0), Color3.fromRGB(134, 239, 172), 0.35, host)
	sheen.Active = false
	sheen.ZIndex = zBase + 2
	addCorner(sheen, 2)
end

local function buildDoubleChevronIcon(parent: Instance, zBase: number)
	local host = makeFrame("SpeedIcon", UDim2.fromOffset(22, 20), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), Color3.new(0, 0, 0), 1, parent)
	host.Active = false
	host.ZIndex = zBase

	for idx, dx in ipairs({ -4, 4 }) do
		local topLeg = makeFrame("Top_" .. tostring(idx), UDim2.fromOffset(9, 3), UDim2.new(0.5, dx, 0.5, -3), Vector2.new(0.5, 0.5), Color3.new(1, 1, 1), 0, host)
		topLeg.Rotation = 38
		topLeg.Active = false
		topLeg.ZIndex = zBase + 1
		addCorner(topLeg, 2)

		local botLeg = makeFrame("Bot_" .. tostring(idx), UDim2.fromOffset(9, 3), UDim2.new(0.5, dx, 0.5, 3), Vector2.new(0.5, 0.5), Color3.new(1, 1, 1), 0, host)
		botLeg.Rotation = -38
		botLeg.Active = false
		botLeg.ZIndex = zBase + 1
		addCorner(botLeg, 2)
	end
end

local function buildPaintSwatchIcon(parent: Instance, zBase: number, sizePx: number?): Frame
	local sz = sizePx or 18
	local swatch = makeFrame("PaintSwatch", UDim2.fromOffset(sz, sz), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), Color3.fromRGB(132, 204, 22), 0, parent)
	swatch.ClipsDescendants = true
	swatch.Active = false
	swatch.ZIndex = zBase
	addCorner(swatch, 5)
	addStroke(swatch, BORDER_DARK, 1.5, 0.05)

	local sheen = makeFrame("GlossSheen", UDim2.fromOffset(sz + 8, sz), UDim2.fromOffset(-sz // 2, -sz // 3), Vector2.zero, Color3.new(1, 1, 1), 0.68, swatch)
	sheen.Rotation = -35
	sheen.Active = false
	sheen.ZIndex = zBase + 1
	return swatch
end

local function buildGiftBoxIcon(parent: Instance, pos: UDim2, anchor: Vector2, boxCol: Color3, ribbonCol: Color3, zBase: number, scaleMult: number?): Frame
	local sm = scaleMult or 1.0
	local host = makeFrame(
		"GiftBoxIcon",
		UDim2.fromOffset(math.floor(28 * sm), math.floor(28 * sm)),
		pos,
		anchor,
		Color3.new(0, 0, 0),
		1,
		parent
	)
	host.Active = false
	host.ZIndex = zBase

	local bowL = makeFrame("BowL", UDim2.fromOffset(math.floor(9 * sm), math.floor(6 * sm)), UDim2.new(0.5, -math.floor(4 * sm), 0, math.floor(2 * sm)), Vector2.new(0.5, 0), ribbonCol, 0, host)
	bowL.Rotation = -22
	bowL.Active = false
	bowL.ZIndex = zBase + 1
	addCorner(bowL, 3)

	local bowR = makeFrame("BowR", UDim2.fromOffset(math.floor(9 * sm), math.floor(6 * sm)), UDim2.new(0.5, math.floor(4 * sm), 0, math.floor(2 * sm)), Vector2.new(0.5, 0), ribbonCol, 0, host)
	bowR.Rotation = 22
	bowR.Active = false
	bowR.ZIndex = zBase + 1
	addCorner(bowR, 3)

	local lid = makeFrame("Lid", UDim2.fromOffset(math.floor(24 * sm), math.floor(7 * sm)), UDim2.new(0.5, 0, 0, math.floor(6 * sm)), Vector2.new(0.5, 0), boxCol, 0, host)
	lid.Active = false
	lid.ZIndex = zBase + 2
	addCorner(lid, 3)
	addStroke(lid, BORDER_DARK, 1.3, 0.1)

	local box = makeFrame("Box", UDim2.fromOffset(math.floor(20 * sm), math.floor(13 * sm)), UDim2.new(0.5, 0, 0, math.floor(13 * sm)), Vector2.new(0.5, 0), boxCol, 0, host)
	box.Active = false
	box.ZIndex = zBase + 1
	addCorner(box, 3)
	addStroke(box, BORDER_DARK, 1.3, 0.1)

	local vRib = makeFrame("VRibbon", UDim2.fromOffset(math.floor(5 * sm), math.floor(20 * sm)), UDim2.new(0.5, 0, 0, math.floor(6 * sm)), Vector2.new(0.5, 0), ribbonCol, 0, host)
	vRib.Active = false
	vRib.ZIndex = zBase + 3
	return host
end

local function buildTankDockIcon(parent: Instance, pos: UDim2, anchor: Vector2, zBase: number): Frame
	local host = makeFrame("TankIcon", UDim2.fromOffset(32, 24), pos, anchor, Color3.new(0, 0, 0), 1, parent)
	host.Active = false
	host.ZIndex = zBase

	local tankGreen = Color3.fromRGB(74, 222, 128)
	local barrel = makeFrame("Barrel", UDim2.fromOffset(14, 3), UDim2.fromOffset(16, 5), Vector2.zero, tankGreen, 0, host)
	barrel.Active = false
	barrel.ZIndex = zBase + 1
	addCorner(barrel, 1)

	local turret = makeFrame("Turret", UDim2.fromOffset(12, 6), UDim2.fromOffset(8, 3), Vector2.zero, tankGreen, 0, host)
	turret.Active = false
	turret.ZIndex = zBase + 2
	addCorner(turret, 3)

	local hull = makeFrame("Hull", UDim2.fromOffset(26, 8), UDim2.fromOffset(3, 9), Vector2.zero, tankGreen, 0, host)
	hull.Active = false
	hull.ZIndex = zBase + 2
	addCorner(hull, 3)

	local tracks = makeFrame("Tracks", UDim2.fromOffset(24, 6), UDim2.fromOffset(4, 16), Vector2.zero, Color3.fromRGB(22, 101, 52), 0, host)
	tracks.Active = false
	tracks.ZIndex = zBase + 1
	addCorner(tracks, 3)
	addStroke(tracks, tankGreen, 1.4, 0.05)
	return host
end

local function buildShopAwningIcon(parent: Instance, pos: UDim2, anchor: Vector2, zBase: number): Frame
	local host = makeFrame("ShopIcon", UDim2.fromOffset(28, 24), pos, anchor, Color3.new(0, 0, 0), 1, parent)
	host.Active = false
	host.ZIndex = zBase

	local storeWall = makeFrame("Wall", UDim2.fromOffset(20, 12), UDim2.new(0.5, 0, 0, 10), Vector2.new(0.5, 0), Color3.fromRGB(241, 245, 249), 0, host)
	storeWall.Active = false
	storeWall.ZIndex = zBase + 1
	addCorner(storeWall, 2)

	local door = makeFrame("Door", UDim2.fromOffset(6, 8), UDim2.new(0.5, 0, 1, 0), Vector2.new(0.5, 1), Color3.fromRGB(51, 65, 85), 0, storeWall)
	door.Active = false
	door.ZIndex = zBase + 2
	addCorner(door, 1)

	for sIdx = 1, 4 do
		local isRed = (sIdx % 2 == 1)
		local stripe = makeFrame(
			"Awning_" .. tostring(sIdx),
			UDim2.fromOffset(6, 8),
			UDim2.fromOffset(2 + (sIdx - 1) * 6, 3),
			Vector2.zero,
			if isRed then Color3.fromRGB(239, 68, 68) else Color3.new(1, 1, 1),
			0,
			host
		)
		stripe.Active = false
		stripe.ZIndex = zBase + 3
		addCorner(stripe, 2)
	end
	return host
end

local function buildSupplyCrateIcon(parent: Instance, pos: UDim2, anchor: Vector2, zBase: number, scaleMult: number?): Frame
	local sm = scaleMult or 1.0
	local w = math.floor(46 * sm)
	local h = math.floor(36 * sm)
	local crate = makeFrame("SupplyCrateIcon", UDim2.fromOffset(w, h), pos, anchor, Color3.fromRGB(180, 138, 78), 0, parent)
	crate.Active = false
	crate.ZIndex = zBase
	addCorner(crate, 6)
	addStroke(crate, BORDER_DARK, 2, 0.0)

	local topBar = makeFrame("TopSteel", UDim2.new(1, 2, 0, math.max(6, math.floor(8 * sm))), UDim2.fromOffset(-1, 0), Vector2.zero, Color3.fromRGB(71, 85, 105), 0, crate)
	topBar.Active = false
	topBar.ZIndex = zBase + 1
	addCorner(topBar, 4)

	local badge = makeFrame("CoreEmblem", UDim2.fromOffset(math.floor(24 * sm), math.floor(18 * sm)), UDim2.new(0.5, 0, 0.58, 0), Vector2.new(0.5, 0.5), Color3.fromRGB(30, 41, 59), 0, crate)
	badge.Active = false
	badge.ZIndex = zBase + 1
	addCorner(badge, 4)
	buildTripleAmmoIcon(badge, zBase + 2)
	return crate
end

local function buildSunburstArtWindow(parent: Instance, size: UDim2, pos: UDim2, baseCol: Color3, rayCol: Color3, zBase: number): Frame
	local win = makeFrame("SunburstArt", size, pos, Vector2.zero, baseCol, 0, parent)
	win.ClipsDescendants = true
	setNonInteractiveChild(win)
	win.ZIndex = zBase
	addCorner(win, 10)
	addStroke(win, Color3.fromRGB(255, 255, 255), 1.0, 0.72)

	for rIdx = 0, 5 do
		local ray = makeFrame(
			"Ray_" .. tostring(rIdx),
			UDim2.fromOffset(28, 250),
			UDim2.fromScale(0.5, 0.5),
			Vector2.new(0.5, 0.5),
			rayCol,
			0.56,
			win
		)
		ray.Rotation = rIdx * 30
		setNonInteractiveChild(ray)
		ray.ZIndex = zBase + 1
	end

	local centerGlow = makeFrame(
		"CenterSunGlow",
		UDim2.fromOffset(58, 58),
		UDim2.fromScale(0.5, 0.5),
		Vector2.new(0.5, 0.5),
		rayCol,
		0.52,
		win
	)
	setNonInteractiveChild(centerGlow)
	centerGlow.ZIndex = zBase + 2
	addCorner(centerGlow, 29)
	return win
end

--------------------------------------------------------------------------------
-- Economy, Progression, Weapon & Modal Helpers
--------------------------------------------------------------------------------
type NextCarSpec = {
	id: string,
	cost: number,
	tier: number,
}

local CAR_PROGRESSION_LADDER: { NextCarSpec } = {}
local VEHICLE_BASE_TIER: { [string]: number } = { Compact = 1 }

do
	local ladder = GameConfig and GameConfig.VehicleLadder
	if type(ladder) ~= "table" then
		ladder = {
			{ Id = "Compact", Price = 0, SmashTier = 1 },
			{ Id = "Sedan", Price = 650, SmashTier = 2 },
			{ Id = "Muscle", Price = 2200, SmashTier = 2 },
			{ Id = "Rally", Price = 5000, SmashTier = 2 },
			{ Id = "SUV", Price = 11000, SmashTier = 3 },
			{ Id = "Pickup", Price = 22000, SmashTier = 3 },
			{ Id = "Sports", Price = 42000, SmashTier = 3 },
			{ Id = "Van", Price = 75000, SmashTier = 4 },
			{ Id = "MonsterTruck", Price = 135000, SmashTier = 4 },
			{ Id = "SemiTruck", Price = 220000, SmashTier = 4 },
			{ Id = "DumpTruck", Price = 220000, SmashTier = 5 },
			{ Id = "Bulldozer", Price = 650000, SmashTier = 5 },
			{ Id = "WreckerCrane", Price = 920000, SmashTier = 6 },
			{ Id = "ApexLeviathan", Price = 1350000, SmashTier = 6 },
		}
	end
	for _, entry in ipairs(ladder) do
		local vId = tostring(entry.Id)
		local tier = tonumber(entry.SmashTier) or 2
		local price = tonumber(entry.Price) or 0
		VEHICLE_BASE_TIER[vId] = tier
		if price > 0 then
			table.insert(CAR_PROGRESSION_LADDER, {
				id = vId,
				cost = price,
				tier = tier,
			})
		end
	end
end

local STARTING_CASH: number = (if GameConfig and GameConfig.Economy then tonumber(GameConfig.Economy.StartingCash) else nil) or 350

local function isVehicleOwned(vehicleId: string, unlockedStr: string, equippedStr: string): boolean
	if vehicleId == "Compact" or equippedStr == vehicleId then
		return true
	end
	if player:GetAttribute("Unlocked_" .. vehicleId) == true then
		return true
	end
	for token in string.gmatch(unlockedStr, "[%w_]+") do
		if token == vehicleId then
			return true
		end
	end
	return false
end

local function readCashValue(): number
	local attrCash = tonumber(player:GetAttribute("Cash"))
	local ls = player:FindFirstChild("leaderstats")
	local cashObj = ls and ls:FindFirstChild("Cash")
	local lsCash = if cashObj and cashObj:IsA("ValueBase") then tonumber((cashObj :: any).Value) else nil
	local value = attrCash
	if lsCash ~= nil and (value == nil or lsCash > value) then
		value = lsCash
	end
	if value == nil or value < 0 then
		return STARTING_CASH
	end
	if value == 0 then
		local dest = tonumber(player:GetAttribute("TotalDestructions")) or 0
		local play = tonumber(player:GetAttribute("PlaytimeSeconds")) or 0
		if dest == 0 and play < 15 then
			return STARTING_CASH
		end
	end
	return value
end

local function readAlienCores(): number
	local attrCores = tonumber(player:GetAttribute("AlienCores"))
	if attrCores ~= nil then
		return math.max(0, math.floor(attrCores))
	end
	local ls = player:FindFirstChild("leaderstats")
	local coreObj = ls and (ls:FindFirstChild("AlienCores") or ls:FindFirstChild("Cores"))
	if coreObj and coreObj:IsA("ValueBase") then
		return math.max(0, math.floor(tonumber((coreObj :: any).Value) or 0))
	end
	return 0
end

local function readUpgradeTrackLevel(trackId: string): number
	local raw = tonumber(player:GetAttribute("Upgrade_" .. trackId) or player:GetAttribute(trackId .. "Level")) or 1
	return math.clamp(math.floor(raw), 1, MAX_UPGRADE_LEVEL)
end

local function resolveEquippedVehicleInfo(): (string, string, Color3, number, boolean)
	local rawId = tostring(player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle") or "Compact")
	local resolvedId = rawId
	local vCfg: any = nil
	if GameConfig and type(GameConfig.GetVehicleConfig) == "function" then
		local ok, cfg = pcall(GameConfig.GetVehicleConfig, rawId)
		if ok and type(cfg) == "table" then
			vCfg = cfg
			resolvedId = tostring(cfg.Id or rawId)
		end
	elseif GameConfig and type(GameConfig.Vehicles) == "table" then
		vCfg = GameConfig.Vehicles[rawId] or (GameConfig.RobuxVehicles and GameConfig.RobuxVehicles[rawId])
	end

	local dispName = "COMPACT"
	local baseCol = Color3.fromRGB(214, 38, 46)
	local tier = 1
	local isExotic = false
	if type(vCfg) == "table" then
		dispName = string.upper(sanitizeAscii(tostring(vCfg.ShortName or vCfg.DisplayName or vCfg.Name or resolvedId)))
		if typeof(vCfg.PrimaryColor) == "Color3" then
			baseCol = vCfg.PrimaryColor
		end
		tier = math.clamp(math.floor(tonumber(vCfg.BaseSmashTier or vCfg.SmashTier or vCfg.Tier) or 1), 1, 6)
		isExotic = (vCfg.IsRobuxExotic == true) or (vCfg.IsSpecialVehicle == true)
	end

	local paintIdx = math.floor(tonumber(player:GetAttribute("VehiclePaintIndex") or player:GetAttribute("PaintIndex")) or 0)
	if paintIdx >= 1 and GameConfig and type(GameConfig.GetPaint) == "function" then
		local okP, paintOpt = pcall(GameConfig.GetPaint, paintIdx)
		if okP and type(paintOpt) == "table" and typeof(paintOpt.Color) == "Color3" then
			baseCol = paintOpt.Color
		end
	end
	return resolvedId, dispName, baseCol, tier, isExotic
end

local function resolveActiveWeaponConfig(): { [string]: any }
	local eqId = tostring(player:GetAttribute("EquippedWeapon") or (GameConfig and GameConfig.StarterWeapon) or "StarterBlaster")
	if GameConfig and type(GameConfig.GetWeaponConfig) == "function" then
		local ok, cfg = pcall(GameConfig.GetWeaponConfig, eqId)
		if ok and type(cfg) == "table" then
			return cfg
		end
	end
	if GameConfig and type(GameConfig.Weapons) == "table" then
		local cfg = GameConfig.Weapons[eqId] or GameConfig.Weapons.StarterBlaster
		if type(cfg) == "table" then
			return cfg
		end
	end
	return {
		Id = "StarterBlaster",
		Name = "Pulse Rifle",
		ShortName = "PULSE RIFLE",
		Level = 1,
		Cost = 0,
		CoreCost = 0,
		Damage = 26,
		FireInterval = 0.25,
		Range = 135,
	}
end

local function isWeaponOwnedLocal(weaponId: string): boolean
	if weaponId == "StarterBlaster" then
		return true
	end
	local eqId = tostring(player:GetAttribute("EquippedWeapon") or "StarterBlaster")
	if eqId == weaponId then
		return true
	end
	if player:GetAttribute("UnlockedWeapon_" .. weaponId) == true or player:GetAttribute("Unlocked_" .. weaponId) == true then
		return true
	end
	if weaponId == "OmegaDisruptor" and (
		player:GetAttribute("Pass_VIPOmegaDisruptor") == true
		or player:GetAttribute("VIPOmegaDisruptor") == true
		or player:GetAttribute("OmegaDisruptorPass") == true
		or player:GetAttribute("Pass_OmegaDisruptorPass") == true
	) then
		return true
	end
	if weaponId == "VoidSingularityRifle" and (
		player:GetAttribute("VoidSingularityPass") == true
		or player:GetAttribute("Pass_VoidSingularityPass") == true
	) then
		return true
	end
	if weaponId == "SolarAnnihilator" and (
		player:GetAttribute("SolarAnnihilatorPass") == true
		or player:GetAttribute("Pass_SolarAnnihilatorPass") == true
	) then
		return true
	end
	for _, attrKey in ipairs({ "UnlockedWeapons", "OwnedWeaponsCSV", "UnlockedWeaponsJson", "OwnedWeapons" }) do
		local raw = player:GetAttribute(attrKey)
		if type(raw) == "string" and raw ~= "" then
			local firstCh = string.sub(raw, 1, 1)
			if firstCh == "[" or firstCh == "{" then
				local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
				if ok and type(decoded) == "table" then
					for k, v in pairs(decoded) do
						if (type(k) == "number" and tostring(v) == weaponId) or (tostring(k) == weaponId and v == true) then
							return true
						end
					end
				end
			else
				for token in string.gmatch(raw, "[%w_]+") do
					if token == weaponId then
						return true
					end
				end
			end
		end
	end
	return false
end

local HUD_FALLBACK_WEAPON_ORDER: { string } = {
	"StarterBlaster",
	"PulseRifle",
	"ScatterShotgun",
	"PlasmaShotgun",
	"RotaryMinigun",
	"CryoBeam",
	"CryoFreezeCannon",
	"HeavyPlasmaCannon",
	"RocketPodLauncher",
	"TeslaCaster",
	"LaserMinigun",
	"SniperGaussRifle",
	"QuantumRailgun",
	"NovaLauncher",
	"AlienSingularityGun",
	"VoidSingularityRifle",
	"SolarAnnihilator",
	"OmegaDisruptor",
}

local function getOwnedWeaponsOrderedHud(): { string }
	local orderList: { string } = {}
	local seen: { [string]: boolean } = {}
	if GameConfig and type(GameConfig.WeaponOrder) == "table" then
		for _, wid in ipairs(GameConfig.WeaponOrder) do
			local s = tostring(wid)
			if s ~= "" and not seen[s] then
				seen[s] = true
				table.insert(orderList, s)
			end
		end
	end
	for _, wid in ipairs(HUD_FALLBACK_WEAPON_ORDER) do
		if not seen[wid] then
			seen[wid] = true
			table.insert(orderList, wid)
		end
	end
	for _, attrKey in ipairs({ "UnlockedWeapons", "OwnedWeaponsCSV", "OwnedWeapons" }) do
		local raw = player:GetAttribute(attrKey)
		if type(raw) == "string" and raw ~= "" and string.sub(raw, 1, 1) ~= "[" and string.sub(raw, 1, 1) ~= "{" then
			for tok in string.gmatch(raw, "[%w_]+") do
				if not seen[tok] then
					seen[tok] = true
					table.insert(orderList, tok)
				end
			end
		end
	end

	local owned: { string } = {}
	for _, wid in ipairs(orderList) do
		if isWeaponOwnedLocal(wid) then
			table.insert(owned, wid)
		end
	end
	if #owned == 0 then
		table.insert(owned, "StarterBlaster")
	end
	return owned
end

type NextGoalSpec = { id: string, cost: number, tier: number, affordable: boolean }
local function getNextGoalSpec(): NextGoalSpec?
	local currentCash = readCashValue()
	local unlockedStr = tostring(player:GetAttribute("UnlockedVehicles") or "Compact")
	local equippedStr = tostring(
		player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle") or "Compact"
	)
	local sid = player:GetAttribute("NextUnlockVehicleId")
	local sCost = tonumber(player:GetAttribute("NextUnlockVehicleCost"))
	local sAfford = player:GetAttribute("CanAffordNextVehicle")
	if type(sid) == "string" and sid ~= "" and sCost and sCost > 0 then
		if not isVehicleOwned(sid, unlockedStr, equippedStr) then
			local afford = (sAfford == true) or (currentCash >= sCost)
			return {
				id = sid,
				cost = sCost,
				tier = VEHICLE_BASE_TIER[sid] or 2,
				affordable = afford,
			}
		end
	end

	for _, spec in ipairs(CAR_PROGRESSION_LADDER) do
		if not isVehicleOwned(spec.id, unlockedStr, equippedStr) then
			return {
				id = spec.id,
				cost = spec.cost,
				tier = spec.tier,
				affordable = currentCash >= spec.cost,
			}
		end
	end
	return nil
end

local HUD_WEAPON_UPGRADE_TRACKS = { "WeaponOverclock", "ReloadServos", "WeakpointOptics" }
local HUD_VEHICLE_UPGRADE_TRACKS = { "Plow", "Engine", "Armor", "Nitro", "Turbo", "RoofTurretCore" }
local HUD_ARMOR_UPGRADE_TRACKS = { "ExoShield", "VestPlating", "DashThrusters" }

local function estimateTrackNextCost(trackId: string, curLvl: number): (number?, number)
	if curLvl >= MAX_UPGRADE_LEVEL then
		return nil, 0
	end
	if GameConfig and type(GameConfig.GetUpgradeNextCost) == "function" then
		local ok, c = pcall(GameConfig.GetUpgradeNextCost, curLvl)
		if ok and type(c) == "number" and c > 0 then
			return math.floor(c), 0
		end
	end
	if GameConfig and type(GameConfig.GetUpgradeCost) == "function" then
		local ok, c, cc = pcall(GameConfig.GetUpgradeCost, trackId, curLvl)
		if ok and type(c) == "number" and c > 0 then
			return math.floor(c), math.max(0, math.floor(tonumber(cc) or 0))
		end
	end
	local cost = math.floor(320 * (1.36 ^ (curLvl - 1)))
	return cost, 0
end

local function evaluateTrackListProgress(trackIds: { string }, cash: number, cores: number): (boolean, number)
	local bestProgress = 0.0
	for _, tid in ipairs(trackIds) do
		local lvl = readUpgradeTrackLevel(tid)
		local cost, coreCost = estimateTrackNextCost(tid, lvl)
		if cost and cost > 0 then
			if cash >= cost and cores >= coreCost then
				return true, 1.0
			end
			local cashRatio = math.clamp(cash / math.max(1, cost), 0, 0.96)
			local coreRatio = if coreCost > 0 then math.clamp(cores / coreCost, 0, 0.96) else 1.0
			local combined = math.min(cashRatio, coreRatio)
			if combined > bestProgress then
				bestProgress = combined
			end
		end
	end
	return false, bestProgress
end

local function evaluateWeaponUnlockOrUpgradeProgress(cash: number, cores: number): (boolean, number)
	local bestRatio = 0.0
	if GameConfig and type(GameConfig.Weapons) == "table" then
		for wid, wSpec in pairs(GameConfig.Weapons) do
			if type(wid) == "string" and type(wSpec) == "table" and not isWeaponOwnedLocal(wid) then
				local wCost = math.max(0, math.floor(tonumber(wSpec.Cost or wSpec.Price) or 0))
				local wCoreCost = math.max(0, math.floor(tonumber(wSpec.CoreCost or wSpec.Cores) or 0))
				if wCost > 0 or wCoreCost > 0 then
					if cash >= wCost and cores >= wCoreCost then
						return true, 1.0
					end
					local cRatio = if wCost > 0 then math.clamp(cash / wCost, 0, 0.96) else 1.0
					local kRatio = if wCoreCost > 0 then math.clamp(cores / wCoreCost, 0, 0.96) else 1.0
					local r = math.min(cRatio, kRatio)
					if r > bestRatio then
						bestRatio = r
					end
				end
			end
		end
	end
	local upgReady, upgRatio = evaluateTrackListProgress(HUD_WEAPON_UPGRADE_TRACKS, cash, cores)
	if upgReady then
		return true, 1.0
	end
	return false, math.max(bestRatio, upgRatio)
end

local function evaluateVehicleUnlockOrUpgradeProgress(cash: number, cores: number, nextSpec: NextGoalSpec?): (boolean, number)
	if nextSpec and nextSpec.affordable then
		return true, 1.0
	end
	local carRatio = if nextSpec and nextSpec.cost > 0
		then math.clamp(cash / nextSpec.cost, 0, 0.96)
		else 0.0
	local upgReady, upgRatio = evaluateTrackListProgress(HUD_VEHICLE_UPGRADE_TRACKS, cash, cores)
	if upgReady then
		return true, 1.0
	end
	return false, math.max(carRatio, upgRatio)
end

local function evaluateArmorUnlockOrUpgradeProgress(cash: number, cores: number): (boolean, number)
	return evaluateTrackListProgress(HUD_ARMOR_UPGRADE_TRACKS, cash, cores)
end

local function isCharacterSeatedInVehicle(): boolean
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		return hum.Sit == true or hum.SeatPart ~= nil
	end
	return (player:GetAttribute("InVehicle") == true) or (player:GetAttribute("IsDriving") == true)
end

local function isPlayerInsideSpaceship(): boolean
	return (player:GetAttribute("AbductedInSpaceship") == true)
		or (player:GetAttribute("InsideAlienSpaceship") == true)
end

local function normalizeLobbyBoothModalTarget(rawTarget: any, fallbackName: string?): string?
	for _, candidate in ipairs({ rawTarget, fallbackName }) do
		if type(candidate) == "string" and candidate ~= "" then
			local key = string.lower((string.gsub(candidate, "[%s_%-]+", "")))
			if string.find(key, "weapon", 1, true) or string.find(key, "armory", 1, true) or string.find(key, "gun", 1, true) then
				return "Booth_Weapons"
			elseif string.find(key, "vest", 1, true) or string.find(key, "armor", 1, true) then
				return "Booth_Vests"
			elseif string.find(key, "upgrade", 1, true) or string.find(key, "tech", 1, true) then
				return "Booth_Upgrades"
			elseif string.find(key, "vehicle", 1, true) or string.find(key, "car", 1, true) or string.find(key, "garage", 1, true) or string.find(key, "hangar", 1, true) then
				return "Booth_Vehicles"
			elseif string.find(key, "vip", 1, true) or string.find(key, "robux", 1, true) or string.find(key, "exotic", 1, true) then
				return "Booth_VIP"
			end
		end
	end
	return nil
end

local function isBoothScopedTargetString(rawTarget: any): boolean
	if type(rawTarget) ~= "string" or rawTarget == "" then
		return false
	end
	local lowerRaw = string.lower(rawTarget)
	return (string.sub(lowerRaw, 1, 6) == "booth_")
		or (string.sub(lowerRaw, 1, 13) == "skyshopbooth_")
end

local closeHangarInternalModalsRef: (() -> ())? = nil

local function openHangarShopModal(shopMode: string, tabName: string, requestedCategory: string?)
	playUiChime(1.14, 0.28)
	if closeHangarInternalModalsRef then
		closeHangarInternalModalsRef()
	end
	player:SetAttribute("LobbyBoothScope", "")
	player:SetAttribute("ShopMode", shopMode)
	if requestedCategory ~= nil then
		player:SetAttribute("ShopRequestedCategory", requestedCategory)
	end
	player:SetAttribute("OpenGarageTab", tabName)
	player:SetAttribute("ShopRequestedTab", tabName)
	player:SetAttribute("RequestedShopTab", tabName)
	task.defer(function()
		if player:GetAttribute("SpeedShopOpen") ~= true and player:GetAttribute("WODModalOpen_Garage") ~= true then
			player:SetAttribute("ShopMode", shopMode)
			if requestedCategory ~= nil then
				player:SetAttribute("ShopRequestedCategory", requestedCategory)
			end
			player:SetAttribute("OpenGarageTab", tabName)
			player:SetAttribute("ShopRequestedTab", tabName)
			player:SetAttribute("RequestedShopTab", tabName)
			player:SetAttribute("ActiveModal", "Garage")
			player:SetAttribute("ToggleShopUI", not (player:GetAttribute("ToggleShopUI") == true))
		end
	end)
end

local function openSpeedShopDirectTab(tabName: string)
	playUiChime(1.14, 0.28)
	if closeHangarInternalModalsRef then
		closeHangarInternalModalsRef()
	end
	local isBooth = isBoothScopedTargetString(tabName)
	local effectiveTarget = if isBooth then (normalizeLobbyBoothModalTarget(tabName, tabName) or tabName) else tabName
	player:SetAttribute("LobbyBoothScope", if isBooth then effectiveTarget else "")
	player:SetAttribute("OpenGarageTab", effectiveTarget)
	player:SetAttribute("ShopRequestedTab", effectiveTarget)
	player:SetAttribute("RequestedShopTab", effectiveTarget)
	task.defer(function()
		if player:GetAttribute("SpeedShopOpen") ~= true and player:GetAttribute("WODModalOpen_Garage") ~= true then
			if isBooth then
				player:SetAttribute("LobbyBoothScope", effectiveTarget)
			end
			player:SetAttribute("OpenGarageTab", effectiveTarget)
			player:SetAttribute("ShopRequestedTab", effectiveTarget)
			player:SetAttribute("RequestedShopTab", effectiveTarget)
			player:SetAttribute("ActiveModal", "Garage")
			player:SetAttribute("ToggleShopUI", not (player:GetAttribute("ToggleShopUI") == true))
		end
	end)
end

local predictedBoothId: number = 0
local predictedEnteredAt: number = 0.0
local predictedConfiguredMax: number = 0
local clientLeaveBoothGraceUntil: number = 0.0
local refreshHUDStatsRef: (() -> ())? = nil

local function getEffectiveSquadBoothId(): number
	if os.clock() < clientLeaveBoothGraceUntil then
		return 0
	end
	local serverBoothId = math.max(0, math.floor(tonumber(player:GetAttribute("InSquadBoothId") or 0) or 0))
	if serverBoothId >= 1 then
		return serverBoothId
	end
	return predictedBoothId
end

local lastEnterBoothFiredAt = 0.0
local lastEnterBoothFiredId = 0
local function fireEnterSquadBoothImmediate(boothId: number)
	local now = os.clock()
	if boothId == lastEnterBoothFiredId and (now - lastEnterBoothFiredAt) < 0.12 then
		return
	end
	lastEnterBoothFiredAt = now
	lastEnterBoothFiredId = boothId
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local deployEv = remotes and remotes:FindFirstChild("SquadDeployNow")
	if deployEv and deployEv:IsA("RemoteEvent") then
		deployEv:FireServer("EnterBooth", boothId)
	else
		task.spawn(function()
			local remFolder = ReplicatedStorage:WaitForChild("Remotes", 4)
			local ev = remFolder and remFolder:FindFirstChild("SquadDeployNow")
			if ev and ev:IsA("RemoteEvent") then
				ev:FireServer("EnterBooth", boothId)
			end
		end)
	end
end

local lastTouchShopPadFiredAt = 0.0
local lastTouchShopPadTarget = ""
local function fireTouchShopPadImmediate(modalTarget: string)
	local now = os.clock()
	if modalTarget == lastTouchShopPadTarget and (now - lastTouchShopPadFiredAt) < 0.15 then
		return
	end
	lastTouchShopPadFiredAt = now
	lastTouchShopPadTarget = modalTarget
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local deployEv = remotes and remotes:FindFirstChild("SquadDeployNow")
	if deployEv and deployEv:IsA("RemoteEvent") then
		deployEv:FireServer("TouchShopPad", modalTarget, true)
	else
		task.spawn(function()
			local remFolder = ReplicatedStorage:WaitForChild("Remotes", 4)
			local ev = remFolder and remFolder:FindFirstChild("SquadDeployNow")
			if ev and ev:IsA("RemoteEvent") then
				ev:FireServer("TouchShopPad", modalTarget, true)
			end
		end)
	end
end

local function sendSquadBoothServerEvent(debounceSec: number, chimePitch: number, ...: any)
	local actionKey = tostring(select(1, ...) or "Deploy")
	local now = os.clock()
	local prevAt = hangarModalState.lastSquadActionFiredAt[actionKey] or 0.0
	if (now - prevAt) < debounceSec then
		return
	end
	hangarModalState.lastSquadActionFiredAt[actionKey] = now
	if chimePitch > 0 then
		playUiChime(chimePitch, 0.32)
	end
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local deployEv = remotes and remotes:FindFirstChild("SquadDeployNow")
	if deployEv and deployEv:IsA("RemoteEvent") then
		deployEv:FireServer(...)
	else
		local args = { ... }
		task.spawn(function()
			local remFolder = ReplicatedStorage:WaitForChild("Remotes", 4)
			local ev = remFolder and remFolder:FindFirstChild("SquadDeployNow")
			if ev and ev:IsA("RemoteEvent") then
				ev:FireServer(table.unpack(args))
			end
		end)
	end
end

local function fireConfigureSquadBooth(boothId: number, chosenMax: number)
	local clamped = math.clamp(math.floor(chosenMax), 1, 4)
	if predictedBoothId >= 1 then
		predictedConfiguredMax = clamped
		if refreshHUDStatsRef then
			refreshHUDStatsRef()
		end
	end
	sendSquadBoothServerEvent(0.14, 1.30, "ConfigureBooth", math.max(1, math.floor(boothId)), clamped)
end

local function fireStartSquadBoothNow(boothId: number)
	sendSquadBoothServerEvent(0.14, 1.36, "StartNow", math.max(1, math.floor(boothId)))
end

local function fireLeaveSquadBooth(boothId: number)
	local targetId = math.max(1, math.floor(boothId))
	predictedBoothId = 0
	predictedConfiguredMax = 0
	clientLeaveBoothGraceUntil = os.clock() + 1.05
	if refreshHUDStatsRef then
		refreshHUDStatsRef()
	end
	sendSquadBoothServerEvent(0.20, 0.94, "LeaveBooth", targetId)
end

local function fireSquadDeployNow()
	if closeHangarInternalModalsRef then
		closeHangarInternalModalsRef()
	end
	local boothId = getEffectiveSquadBoothId()
	if boothId >= 1 then
		local serverBoothId = math.max(0, math.floor(tonumber(player:GetAttribute("InSquadBoothId") or 0) or 0))
		local bState = if serverBoothId >= 1
			then tostring(player:GetAttribute("SquadBoothState") or "")
			else (if predictedConfiguredMax >= 1 then "Countdown" else "Configuring")
		local isLeader = if serverBoothId >= 1
			then (player:GetAttribute("SquadBoothIsLeader") == true)
			else true
		if isLeader then
			if bState == "Configuring" then
				fireConfigureSquadBooth(boothId, 1)
				fireStartSquadBoothNow(boothId)
			elseif bState == "Countdown" then
				fireStartSquadBoothNow(boothId)
			else
				fireConfigureSquadBooth(boothId, 1)
				fireStartSquadBoothNow(boothId)
			end
		end
		return
	end
	sendSquadBoothServerEvent(0.14, 1.32, "InstantSoloDeploy")
end

local function fireHangarPlayImmediate()
	local now = os.clock()
	if (now - hangarModalState.lastHangarPlayFiredAt) < 0.12 then
		return
	end
	hangarModalState.lastHangarPlayFiredAt = now

	if closeHangarInternalModalsRef then
		closeHangarInternalModalsRef()
	end
	if tostring(player:GetAttribute("ActiveModal") or "") ~= "" then
		player:SetAttribute("ActiveModal", "")
	end
	predictedBoothId = 0
	predictedConfiguredMax = 0
	hangarModalState.deployingSubtitleUntil = now + 0.60

	playUiChime(1.38, 0.36)
	if hangarModalState.triggerPlayVisualFeedback then
		hangarModalState.triggerPlayVisualFeedback()
	end

	-- Fire SquadDeployNow("InstantSoloDeploy") UNCONDITIONALLY on the very first press!
	local fired = false
	if Remotes and type(Remotes.GetEvent) == "function" then
		local ok = pcall(function()
			Remotes:GetEvent("SquadDeployNow"):FireServer("InstantSoloDeploy")
		end)
		if ok then
			fired = true
		end
	end
	if not fired then
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		local deployEv = remotes and remotes:FindFirstChild("SquadDeployNow")
		if deployEv and deployEv:IsA("RemoteEvent") then
			deployEv:FireServer("InstantSoloDeploy")
		else
			task.spawn(function()
				local remFolder = ReplicatedStorage:WaitForChild("Remotes", 4)
				local ev = remFolder and remFolder:FindFirstChild("SquadDeployNow")
				if ev and ev:IsA("RemoteEvent") then
					ev:FireServer("InstantSoloDeploy")
				end
			end)
		end
	end

	task.delay(0.62, function()
		if os.clock() >= hangarModalState.deployingSubtitleUntil and refreshHUDStatsRef then
			refreshHUDStatsRef()
		end
	end)
end

local lastReturnLobbyFiredAt = 0.0
local function fireReturnToCommandLobby()
	local now = os.clock()
	if (now - lastReturnLobbyFiredAt) < 0.45 then
		return
	end
	lastReturnLobbyFiredAt = now
	playUiChime(1.18, 0.30)
	task.spawn(function()
		local remotes = ReplicatedStorage:FindFirstChild("Remotes") or ReplicatedStorage:WaitForChild("Remotes", 4)
		local lobbyEv = remotes and remotes:FindFirstChild("ReturnToCommandLobby")
		if lobbyEv and lobbyEv:IsA("RemoteEvent") then
			lobbyEv:FireServer()
		end
	end)
end

local lastQuickWeaponSwapAt = 0.0
local function quickEquipOwnedWeaponHud(weaponId: string)
	if weaponId == "" then
		return
	end
	local curEq = tostring(player:GetAttribute("EquippedWeapon") or "StarterBlaster")
	if weaponId == curEq then
		playUiChime(1.05, 0.20)
		return
	end
	local now = os.clock()
	if (now - lastQuickWeaponSwapAt) < 0.12 then
		return
	end
	lastQuickWeaponSwapAt = now
	playUiChime(1.26, 0.28)
	task.spawn(function()
		invokeRemoteFunctionSafe("PurchaseOrEquipWeapon", "Equip", weaponId)
	end)
end

local function openOrToggleModal(modalId: string, garageTab: string?)
	if closeHangarInternalModalsRef then
		closeHangarInternalModalsRef()
	end
	local cur = tostring(player:GetAttribute("ActiveModal") or "")
	local wantOpen = (cur ~= modalId)
	if modalId == "Garage" and wantOpen then
		local tab = garageTab or "Weapons"
		local isBooth = isBoothScopedTargetString(tab)
		player:SetAttribute("LobbyBoothScope", if isBooth then tab else "")
		player:SetAttribute("OpenGarageTab", tab)
		player:SetAttribute("ShopRequestedTab", tab)
		player:SetAttribute("RequestedShopTab", tab)
	end
	player:SetAttribute("ActiveModal", if wantOpen then modalId else "")

	if modalId == "Garage" then
		task.defer(function()
			local shopOpen = player:GetAttribute("WODModalOpen_Garage") == true
			if shopOpen ~= wantOpen then
				player:SetAttribute("ToggleShopUI", not (player:GetAttribute("ToggleShopUI") == true))
			end
		end)
	elseif modalId == "Wardrobe" then
		task.defer(function()
			local wardOpen = player:GetAttribute("WODModalOpen_Wardrobe") == true
			if wardOpen ~= wantOpen then
				player:SetAttribute("ToggleAvatarUI", not (player:GetAttribute("ToggleAvatarUI") == true))
			end
		end)
	elseif modalId == "Settings" then
		task.defer(function()
			local settingsOpen = player:GetAttribute("WODModalOpen_Settings") == true
			if settingsOpen ~= wantOpen then
				player:SetAttribute("ToggleSettingsUI", not (player:GetAttribute("ToggleSettingsUI") == true))
			end
		end)
	elseif modalId == "HomeMenu" then
		task.defer(function()
			local homeOpen = player:GetAttribute("HomeMenuActive") == true
			if homeOpen ~= wantOpen then
				player:SetAttribute("ToggleHomeMenuUI", not (player:GetAttribute("ToggleHomeMenuUI") == true))
			end
		end)
	end
end

local function toggleCarOrFootAction()
	local wasSeated = isCharacterSeatedInVehicle()
	if not wasSeated and isPlayerInsideSpaceship() then
		return
	end
	player:SetAttribute("TriggerToggleVehicleFoot", os.clock())

	task.delay(0.08, function()
		local cNow = player.Character
		local hNow = cNow and cNow:FindFirstChildOfClass("Humanoid")
		local hrpNow = cNow and cNow:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not hNow or not hrpNow or hNow.Health <= 0 then
			return
		end
		local nowSeated = (hNow.Sit == true or hNow.SeatPart ~= nil)
		if nowSeated ~= wasSeated then
			return
		end
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		if wasSeated then
			hNow.Sit = false
			hNow.Jump = true
			hNow:ChangeState(Enum.HumanoidStateType.Jumping)
			local exitEv = remotes and remotes:FindFirstChild("VehicleExited")
			if exitEv and exitEv:IsA("RemoteEvent") then
				exitEv:FireServer()
			end
		else
			local bestVeh: Model? = nil
			local bestDist = 24.0
			for _, veh in ipairs(CollectionService:GetTagged("Vehicle")) do
				local vModel: any = veh
				if vModel:IsA("Model") then
					local seat = vModel:FindFirstChild("DriveSeat")
					local prim = if seat and seat:IsA("BasePart") then seat else vModel.PrimaryPart
					if prim then
						local d = (prim.Position - hrpNow.Position).Magnitude
						if d < bestDist then
							bestDist = d
							bestVeh = vModel
						end
					end
				end
			end
			if bestVeh and remotes then
				local enterEv = remotes:FindFirstChild("EnterNearestVehicle")
				if enterEv and enterEv:IsA("RemoteEvent") then
					enterEv:FireServer(bestVeh)
					return
				end
			end
			if remotes then
				local eq = tostring(player:GetAttribute("EquippedVehicle") or player:GetAttribute("SelectedVehicle") or "Compact")
				local spEv = remotes:FindFirstChild("SpawnVehicle") or remotes:FindFirstChild("SummonVehicle")
				if spEv and spEv:IsA("RemoteEvent") then
					spEv:FireServer(eq, true)
				end
			end
		end
	end)
end

local function toggleOnFootCameraView()
	local cur = tostring(player:GetAttribute("OnFootCameraMode") or "FirstPerson")
	local nextMode = if cur == "ThirdPerson" then "FirstPerson" else "ThirdPerson"
	player:SetAttribute("OnFootCameraMode", nextMode)
end

local function requestOpenAwardsHub()
	playUiChime(1.18, 0.28)
	if closeHangarInternalModalsRef then
		closeHangarInternalModalsRef()
	end
	player:SetAttribute("OpenAwardsHubRequested", os.clock())
end

local function triggerQuickAction(actionId: string)
	if actionId == "Armory" then
		openOrToggleModal("Garage", "Weapons")
	elseif actionId == "Vests" then
		openOrToggleModal("Garage", "Vests")
	elseif actionId == "Awards" then
		requestOpenAwardsHub()
	elseif actionId == "Vehicle" then
		toggleCarOrFootAction()
	elseif actionId == "Map" then
		openOrToggleModal("Map")
	elseif actionId == "Settings" then
		openOrToggleModal("Settings")
	elseif actionId == "Flip" then
		player:SetAttribute("WODTriggerInstantFlip", os.clock())
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		local r = remotes and (remotes:FindFirstChild("RepairVehicle") or remotes:FindFirstChild("RequestRepair"))
		if r and r:IsA("RemoteEvent") then
			r:FireServer()
		end
	elseif actionId == "Outfit" then
		openOrToggleModal("Wardrobe")
	end
end

local quickUnlockBusy = false
local function tryQuickUnlockNextVehicle()
	if quickUnlockBusy or isPlayerInsideSpaceship() then
		return
	end
	local spec = getNextGoalSpec()
	if not spec or not spec.affordable then
		return
	end
	quickUnlockBusy = true
	playUiChime(1.18, 0.32)
	task.spawn(function()
		local ok, result = invokeRemoteFunctionSafe("QuickUnlockNextVehicle", spec.id)
		local handled = ok and (type(result) == "table" or type(result) == "boolean")
		if not handled then
			local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
			local unlockEv = remotesFolder and (remotesFolder:FindFirstChild("UnlockVehicle") or remotesFolder:FindFirstChild("PurchaseVehicle"))
			if unlockEv and unlockEv:IsA("RemoteEvent") then
				unlockEv:FireServer(spec.id)
			end
		end
		task.wait(0.35)
		quickUnlockBusy = false
	end)
end

--------------------------------------------------------------------------------
-- 1-Click Hangar Upgrade & Free Starter Paint Cycling Helpers
--------------------------------------------------------------------------------
local cachedHangarVehicle: Instance? = nil
local hangarVehicleSearchAccum = 0.25

local function resolveHangarDisplayVehicle(dt: number): Instance?
	if cachedHangarVehicle and cachedHangarVehicle.Parent ~= nil and cachedHangarVehicle:IsDescendantOf(Workspace) then
		return cachedHangarVehicle
	end
	cachedHangarVehicle = nil
	hangarVehicleSearchAccum += dt
	if hangarVehicleSearchAccum < 0.20 then
		return nil
	end
	hangarVehicleSearchAccum = 0.0
	local direct = Workspace:FindFirstChild("ClientHangarDisplayVehicle")
	if direct then
		cachedHangarVehicle = direct
		return direct
	end
	local found = Workspace:FindFirstChild("ClientHangarDisplayVehicle", true)
		or Workspace:FindFirstChild("HangarDisplayVehicle", true)
	if found then
		cachedHangarVehicle = found
		return found
	end
	return nil
end

local upgradeInvokeBusy: { [string]: boolean } = {}
local function handleOneClickUpgrade(trackId: string, fallbackTab: string, popScale: UIScale?)
	if upgradeInvokeBusy[trackId] then
		return
	end
	local curLvl = readUpgradeTrackLevel(trackId)
	if curLvl >= MAX_UPGRADE_LEVEL then
		playUiChime(1.06, 0.22)
		return
	end
	local nextCost, coreCost = estimateTrackNextCost(trackId, curLvl)
	local cashNow = readCashValue()
	local coresNow = readAlienCores()
	if not nextCost or cashNow < nextCost or coresNow < coreCost then
		openHangarShopModal("Inventory", fallbackTab)
		return
	end

	upgradeInvokeBusy[trackId] = true
	playUiChime(1.34, 0.34)
	if popScale then
		popScale.Scale = 1.12
		TweenService:Create(popScale, TweenInfo.new(0.20, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Scale = 1.0,
		}):Play()
	end
	task.spawn(function()
		invokeRemoteFunctionSafe("PurchaseUpgrade", trackId)
		upgradeInvokeBusy[trackId] = false
		if refreshHUDStatsRef then
			refreshHUDStatsRef()
		end
	end)
end

local FREE_STARTER_PAINTS = { 1, 2, 3 }
local function cycleHangarStarterPaint(popScale: UIScale?)
	local curPaint = math.floor(tonumber(player:GetAttribute("VehiclePaintIndex") or player:GetAttribute("PaintIndex")) or 1)
	local nextPaint = 1
	for i, pIdx in ipairs(FREE_STARTER_PAINTS) do
		if pIdx == curPaint then
			nextPaint = FREE_STARTER_PAINTS[(i % #FREE_STARTER_PAINTS) + 1]
			break
		end
	end
	if nextPaint == curPaint then
		nextPaint = FREE_STARTER_PAINTS[2]
	end

	playUiChime(1.24, 0.28)
	if popScale then
		popScale.Scale = 1.12
		TweenService:Create(popScale, TweenInfo.new(0.20, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Scale = 1.0,
		}):Play()
	end

	player:SetAttribute("PaintIndex", nextPaint)
	player:SetAttribute("VehiclePaintIndex", nextPaint)

	local dispVeh = resolveHangarDisplayVehicle(1.0)
	if dispVeh and dispVeh:IsA("Model") and VehicleCatalog and type(VehicleCatalog.ApplyCustomization) == "function" then
		pcall(VehicleCatalog.ApplyCustomization, dispVeh, { PaintIndex = nextPaint })
	end

	task.spawn(function()
		local remFolder = ReplicatedStorage:FindFirstChild("Remotes")
		if remFolder then
			for _, rName in ipairs({ "ApplyCustomization", "CustomizeVehicle", "PurchaseCustomization", "UpdateCustomization" }) do
				local rem = remFolder:FindFirstChild(rName)
				if rem and rem:IsA("RemoteFunction") then
					pcall(function()
						rem:InvokeServer("Paint", nextPaint)
					end)
					break
				elseif rem and rem:IsA("RemoteEvent") then
					pcall(function()
						rem:FireServer("Paint", nextPaint)
					end)
					break
				end
			end
		end
	end)

	if refreshHUDStatsRef then
		refreshHUDStatsRef()
	end
end

--------------------------------------------------------------------------------
-- Layout Safe-Area State
--------------------------------------------------------------------------------
local layoutCoords = {
	halfTopInsetScaled = 29,
	isTouch = false,
	isGamepad = false,
	isPCKeyboard = true,
	logicalW = 1280,
	logicalH = 720,
}

--------------------------------------------------------------------------------
-- 0. HANGAR SHOWCASE HUB (`InCommandLobby == true`) + 3D ON-VEHICLE HOTSPOTS
--    + `DailyRewardsModal` (`IMG_1949`) + `FreeGiftModal` (`IMG_1954`)
--------------------------------------------------------------------------------
type UpgradeRowWidget = {
	trackId: string,
	btn: TextButton,
	rowScale: UIScale,
	barFill: Frame?,
	levelLabel: TextLabel,
	upBadge: Frame?,
	paintSwatch: Frame?,
}

type HotspotWidget = {
	id: string,
	trackId: string?,
	btn: TextButton,
	scale: UIScale,
	ringStroke: UIStroke,
	baseRingCol: Color3,
	plusDot: Frame?,
	paintSwatch: Frame?,
	isHovered: boolean,
}

local hangarUi = (function()
	local hub = makeFrame(
		"HangarShowcaseHub",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		Color3.new(0, 0, 0),
		1,
		gui
	)
	hub.Active = false
	hub.ZIndex = 6

	-- A1. Top-Left Micro Circular Icon Buttons (`HangarSettingsBtn` + `HangarReplayCoachBtn`)
	local topLeftIcons = makeFrame(
		"HangarTopLeftIcons",
		UDim2.fromOffset(80, 36),
		UDim2.fromOffset(18, 10),
		Vector2.zero,
		Color3.new(0, 0, 0),
		1,
		hub
	)
	topLeftIcons.Active = false

	local settingsBtn = Instance.new("TextButton")
	settingsBtn.Name = "HangarSettingsBtn"
	settingsBtn.Size = UDim2.fromOffset(34, 34)
	settingsBtn.Position = UDim2.fromOffset(0, 0)
	settingsBtn.BackgroundColor3 = SURFACE_DARK_PILL
	settingsBtn.BackgroundTransparency = 0.08
	settingsBtn.BorderSizePixel = 0
	settingsBtn.AutoButtonColor = false
	settingsBtn.Active = true
	settingsBtn.Selectable = true
	settingsBtn.Text = ""
	settingsBtn.ZIndex = 8
	settingsBtn.Parent = topLeftIcons
	addCorner(settingsBtn, 17)
	local settingsBtnStroke = addStroke(settingsBtn, BORDER_SUBTLE, 1.6, 0.14)
	do
		-- Crisp procedural vector Gear icon
		for gIdx = 0, 3 do
			local tooth = makeFrame(
				"GearTooth_" .. tostring(gIdx),
				UDim2.fromOffset(4, 18),
				UDim2.fromScale(0.5, 0.5),
				Vector2.new(0.5, 0.5),
				TEXT_PRIMARY,
				0,
				settingsBtn
			)
			tooth.Rotation = gIdx * 45
			tooth.Active = false
			tooth.ZIndex = 9
			addCorner(tooth, 2)
		end
		local gearRim = makeFrame("GearBody", UDim2.fromOffset(13, 13), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), TEXT_PRIMARY, 0, settingsBtn)
		gearRim.Active = false
		gearRim.ZIndex = 10
		addCorner(gearRim, 7)

		local gearHole = makeFrame("GearHole", UDim2.fromOffset(5, 5), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), SURFACE_DARK_PILL, 0, settingsBtn)
		gearHole.Active = false
		gearHole.ZIndex = 11
		addCorner(gearHole, 3)
	end
	settingsBtn.MouseEnter:Connect(function()
		settingsBtn.BackgroundColor3 = SURFACE_BUTTON_HOVER
		settingsBtnStroke.Color = ACCENT_GOLD
	end)
	settingsBtn.MouseLeave:Connect(function()
		settingsBtn.BackgroundColor3 = SURFACE_DARK_PILL
		settingsBtnStroke.Color = BORDER_SUBTLE
	end)
	settingsBtn.Activated:Connect(function()
		triggerQuickAction("Settings")
	end)

	local replayCoachBtn = Instance.new("TextButton")
	replayCoachBtn.Name = "HangarReplayCoachBtn"
	replayCoachBtn.Size = UDim2.fromOffset(34, 34)
	replayCoachBtn.Position = UDim2.fromOffset(42, 0)
	replayCoachBtn.BackgroundColor3 = SURFACE_DARK_PILL
	replayCoachBtn.BackgroundTransparency = 0.08
	replayCoachBtn.BorderSizePixel = 0
	replayCoachBtn.AutoButtonColor = false
	replayCoachBtn.Active = true
	replayCoachBtn.Selectable = true
	replayCoachBtn.Font = Enum.Font.FredokaOne
	replayCoachBtn.Text = "?"
	replayCoachBtn.TextSize = 19
	replayCoachBtn.TextColor3 = TEXT_PRIMARY
	replayCoachBtn.ZIndex = 8
	replayCoachBtn.Parent = topLeftIcons
	addCorner(replayCoachBtn, 17)
	local replayCoachStroke = addStroke(replayCoachBtn, BORDER_SUBTLE, 1.6, 0.14)
	addTextStroke(replayCoachBtn, 1.5)
	replayCoachBtn.MouseEnter:Connect(function()
		replayCoachBtn.BackgroundColor3 = SURFACE_BUTTON_HOVER
		replayCoachStroke.Color = ACCENT_GOLD
	end)
	replayCoachBtn.MouseLeave:Connect(function()
		replayCoachBtn.BackgroundColor3 = SURFACE_DARK_PILL
		replayCoachStroke.Color = BORDER_SUBTLE
	end)
	replayCoachBtn.Activated:Connect(function()
		playUiChime(1.25, 0.28)
		if closeHangarInternalModalsRef then
			closeHangarInternalModalsRef()
		end
		player:SetAttribute("InteractiveCoachReplayRequested", os.clock())
	end)

	-- A2. Frameless Vehicle Identity Block over 3D View (Zero dark box behind title!)
	local identityBlock = makeFrame(
		"HangarVehicleIdentity",
		UDim2.fromOffset(290, 74),
		UDim2.fromOffset(18, 48),
		Vector2.zero,
		Color3.new(0, 0, 0),
		1,
		hub
	)
	identityBlock.Active = false

	local vehicleTitleLbl = makeLabel(
		"HangarVehicleTitle",
		"COMPACT",
		UDim2.new(1, 0, 0, 32),
		UDim2.fromOffset(0, 0),
		Enum.Font.FredokaOne,
		28,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		identityBlock
	)
	vehicleTitleLbl.ZIndex = 8
	addTextStroke(vehicleTitleLbl, 2.2)

	local subtitleRow = makeFrame(
		"HangarSubtitleRow",
		UDim2.new(1, 0, 0, 18),
		UDim2.fromOffset(1, 31),
		Vector2.zero,
		Color3.new(0, 0, 0),
		1,
		identityBlock
	)
	subtitleRow.Active = false
	do
		local subList = Instance.new("UIListLayout")
		subList.FillDirection = Enum.FillDirection.Horizontal
		subList.VerticalAlignment = Enum.VerticalAlignment.Center
		subList.Padding = UDim.new(0, 6)
		subList.SortOrder = Enum.SortOrder.LayoutOrder
		subList.Parent = subtitleRow
	end

	local rarityLbl = makeLabel(
		"RarityTierLabel",
		"COMMON",
		UDim2.fromOffset(0, 18),
		UDim2.fromOffset(0, 0),
		Enum.Font.GothamBlack,
		13,
		TEXT_MUTED,
		Enum.TextXAlignment.Left,
		subtitleRow
	)
	rarityLbl.LayoutOrder = 1
	rarityLbl.AutomaticSize = Enum.AutomaticSize.X
	rarityLbl.ZIndex = 8
	addTextStroke(rarityLbl, 1.5)

	local subDot = makeFrame("MidDot", UDim2.fromOffset(4, 4), UDim2.fromOffset(0, 0), Vector2.zero, TEXT_PRIMARY, 0.1, subtitleRow)
	subDot.LayoutOrder = 2
	subDot.Active = false
	subDot.ZIndex = 8
	addCorner(subDot, 2)

	local cashMultLbl = makeLabel(
		"CashMultiplierLabel",
		"CASH x1.0",
		UDim2.fromOffset(0, 18),
		UDim2.fromOffset(0, 0),
		Enum.Font.GothamBlack,
		13,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		subtitleRow
	)
	cashMultLbl.LayoutOrder = 3
	cashMultLbl.AutomaticSize = Enum.AutomaticSize.X
	cashMultLbl.ZIndex = 8
	addTextStroke(cashMultLbl, 1.5)

	local xpLineLbl = makeLabel(
		"HangarVehicleXPLabel",
		"175 / 1,250 XP",
		UDim2.new(1, 0, 0, 16),
		UDim2.fromOffset(1, 50),
		Enum.Font.GothamBlack,
		12,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		identityBlock
	)
	xpLineLbl.ZIndex = 8
	addTextStroke(xpLineLbl, 1.4)

	-- A3. Far-Left Rounded Golden-Amber `-70%` Featured Exotic Square Card (`104x104px`)
	local featuredCardBtn = Instance.new("TextButton")
	featuredCardBtn.Name = "HangarFeaturedDealBtn"
	featuredCardBtn.Size = UDim2.fromOffset(104, 104)
	featuredCardBtn.Position = UDim2.fromOffset(18, 130)
	featuredCardBtn.BackgroundColor3 = Color3.fromRGB(245, 168, 38)
	featuredCardBtn.BorderSizePixel = 0
	featuredCardBtn.AutoButtonColor = false
	featuredCardBtn.Active = true
	featuredCardBtn.Selectable = true
	featuredCardBtn.Text = ""
	featuredCardBtn.ZIndex = 8
	featuredCardBtn.Parent = hub
	addCorner(featuredCardBtn, 18)
	addStroke(featuredCardBtn, BORDER_DARK, 2.5, 0.0)
	addGradient(
		featuredCardBtn,
		Color3.fromRGB(254, 230, 138),
		Color3.fromRGB(245, 158, 11),
		Color3.fromRGB(194, 106, 16),
		90
	)

	local featuredInnerRim = makeFrame(
		"InnerGoldRim",
		UDim2.new(1, -6, 1, -6),
		UDim2.fromOffset(3, 3),
		Vector2.zero,
		Color3.new(0, 0, 0),
		1,
		featuredCardBtn
	)
	featuredInnerRim.Active = false
	featuredInnerRim.ZIndex = 9
	addCorner(featuredInnerRim, 15)
	addStroke(featuredInnerRim, Color3.fromRGB(254, 249, 195), 1.5, 0.30)

	local dealViewport = Instance.new("ViewportFrame")
	dealViewport.Name = "FeaturedExoticViewport"
	dealViewport.Size = UDim2.new(1, -8, 1, -24)
	dealViewport.Position = UDim2.fromOffset(4, 4)
	dealViewport.BackgroundTransparency = 1
	dealViewport.Ambient = Color3.fromRGB(215, 222, 235)
	dealViewport.LightColor = Color3.fromRGB(255, 248, 228)
	dealViewport.LightDirection = Vector3.new(-0.6, -1.0, -0.5)
	dealViewport.Active = false
	dealViewport.ZIndex = 10
	dealViewport.Parent = featuredCardBtn

	task.defer(function()
		if not VehicleCatalog or type(VehicleCatalog.BuildVehicle) ~= "function" then
			return
		end
		local worldModel = Instance.new("WorldModel")
		worldModel.Parent = dealViewport
		local okBuild, model = pcall(function()
			return VehicleCatalog.BuildVehicle("AlienMechAPC", {
				PrimaryColor = Color3.fromRGB(238, 242, 248),
				SecondaryColor = Color3.fromRGB(36, 42, 54),
				AccentColor = Color3.fromRGB(239, 68, 68),
				IsShowcaseDisplay = true,
			})
		end)
		if okBuild and model and model:IsA("Model") then
			for _, desc in ipairs(model:GetDescendants()) do
				if desc:IsA("BasePart") then
					desc.Anchored = true
				end
			end
			model:PivotTo(CFrame.identity)
			model.Parent = worldModel
			local cf, sz = model:GetBoundingBox()
			local maxDim = math.max(sz.X, sz.Y, sz.Z, 12)
			local vpCam = Instance.new("Camera")
			vpCam.FieldOfView = 36
			local focusPos = cf.Position + Vector3.new(0, 0.4, 0)
			vpCam.CFrame = CFrame.lookAt(
				focusPos + Vector3.new(-maxDim * 0.80, maxDim * 0.52, -maxDim * 0.92),
				focusPos
			)
			vpCam.Parent = dealViewport
			dealViewport.CurrentCamera = vpCam
		end
	end)

	local discountPill = makeFrame(
		"DiscountTagPill",
		UDim2.fromOffset(54, 22),
		UDim2.fromOffset(-5, -6),
		Vector2.zero,
		ACCENT_THREAT,
		0,
		featuredCardBtn
	)
	discountPill.Rotation = -10
	discountPill.Active = false
	discountPill.ZIndex = 12
	addCorner(discountPill, 11)
	addStroke(discountPill, BORDER_DARK, 2.0, 0.0)

	local discountLbl = makeLabel(
		"DiscountText",
		"-70%",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Enum.Font.FredokaOne,
		13,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Center,
		discountPill
	)
	discountLbl.ZIndex = 13
	addTextStroke(discountLbl, 1.5)

	local dealTimerPill = makeFrame(
		"DealCountdownPill",
		UDim2.fromOffset(86, 20),
		UDim2.new(0.5, 0, 1, -6),
		Vector2.new(0.5, 1),
		Color3.fromRGB(22, 30, 42),
		0.08,
		featuredCardBtn
	)
	dealTimerPill.Active = false
	dealTimerPill.ZIndex = 12
	addCorner(dealTimerPill, 8)
	addStroke(dealTimerPill, BORDER_DARK, 1.2, 0.2)

	local dealTimerLbl = makeLabel(
		"DealTimerText",
		"23:53:18",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Enum.Font.GothamBlack,
		11,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Center,
		dealTimerPill
	)
	dealTimerLbl.ZIndex = 13

	featuredCardBtn.Activated:Connect(function()
		openHangarShopModal("Shop", "VIP", "Premium")
	end)

	-- B. Center 3D On-Vehicle Interactive Upgrade Hotspot Bubbles (`50x50px`, crisp IMG_1950 tank bubbles!)
	local hotspotsHost = makeFrame(
		"HangarVehicleHotspotsHost",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		Color3.new(0, 0, 0),
		1,
		hub
	)
	setNonInteractiveChild(hotspotsHost)
	hotspotsHost.ZIndex = 7

	local HOTSPOT_SPECS = {
		{ name = "Hotspot_Weapon", trackId = "WeaponOverclock", fallbackTab = "Weapons", ringCol = Color3.fromRGB(255, 107, 107), kind = "Weapon" },
		{ name = "Hotspot_Turret", trackId = "RoofTurretCore", fallbackTab = "Weapons", ringCol = Color3.fromRGB(255, 206, 56), kind = "Turret" },
		{ name = "Hotspot_Armor", trackId = "Armor", fallbackTab = "Vehicles", ringCol = Color3.fromRGB(64, 204, 255), kind = "Armor" },
		{ name = "Hotspot_Speed", trackId = "Engine", fallbackTab = "Vehicles", ringCol = Color3.fromRGB(56, 226, 158), kind = "Speed" },
		{ name = "Hotspot_Paint", trackId = nil, fallbackTab = "Customize", ringCol = Color3.fromRGB(168, 238, 58), kind = "Paint" },
	}

	local hotspots: { HotspotWidget } = {}
	for _, hSpec in ipairs(HOTSPOT_SPECS) do
		local hBtn = Instance.new("TextButton")
		hBtn.Name = hSpec.name
		hBtn.Size = UDim2.fromOffset(50, 50)
		hBtn.Position = UDim2.fromScale(0.5, 0.5)
		hBtn.AnchorPoint = Vector2.new(0.5, 0.5)
		hBtn.BackgroundColor3 = Color3.fromRGB(22, 32, 48)
		hBtn.BackgroundTransparency = 0.05
		hBtn.BorderSizePixel = 0
		hBtn.AutoButtonColor = false
		hBtn.Active = true
		hBtn.Selectable = true
		hBtn.Text = ""
		hBtn.Visible = false
		hBtn.ZIndex = 10
		hBtn.Parent = hotspotsHost
		addCorner(hBtn, 25)
		addStroke(hBtn, Color3.fromRGB(10, 15, 24), 1.8, 0.08)

		local hScale = Instance.new("UIScale")
		hScale.Scale = 1.0
		hScale.Parent = hBtn

		local innerRing = makeFrame(
			"ColorRing",
			UDim2.fromOffset(42, 42),
			UDim2.fromScale(0.5, 0.5),
			Vector2.new(0.5, 0.5),
			Color3.new(0, 0, 0),
			1,
			hBtn
		)
		setNonInteractiveChild(innerRing)
		innerRing.ZIndex = 11
		addCorner(innerRing, 21)
		local ringSt = addStroke(innerRing, hSpec.ringCol, 2.8, 0.0)

		local pSwatch: Frame? = nil
		if hSpec.kind == "Weapon" then
			buildBulletIcon(innerRing, 12)
		elseif hSpec.kind == "Turret" then
			buildTripleAmmoIcon(innerRing, 12)
		elseif hSpec.kind == "Armor" then
			buildShieldIcon(innerRing, 12, Color3.fromRGB(56, 226, 158))
		elseif hSpec.kind == "Speed" then
			buildDoubleChevronIcon(innerRing, 12)
		else
			pSwatch = buildPaintSwatchIcon(innerRing, 12, 18)
		end

		local plusDot: Frame? = nil
		if hSpec.trackId ~= nil then
			local dot = makeFrame(
				"AffordablePlusDot",
				UDim2.fromOffset(17, 17),
				UDim2.new(1, 2, 0, -2),
				Vector2.new(1, 0),
				Color3.fromRGB(34, 211, 102),
				0,
				hBtn
			)
			dot.Visible = false
			setNonInteractiveChild(dot)
			dot.ZIndex = 14
			addCorner(dot, 9)
			addStroke(dot, BORDER_DARK, 1.6, 0.0)

			local plusH = makeFrame("PlusH", UDim2.fromOffset(9, 2), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), Color3.new(1, 1, 1), 0, dot)
			setNonInteractiveChild(plusH)
			plusH.ZIndex = 15
			addCorner(plusH, 1)

			local plusV = makeFrame("PlusV", UDim2.fromOffset(2, 9), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), Color3.new(1, 1, 1), 0, dot)
			setNonInteractiveChild(plusV)
			plusV.ZIndex = 15
			addCorner(plusV, 1)

			plusDot = dot
		end

		local hsEntry: HotspotWidget = {
			id = hSpec.name,
			trackId = hSpec.trackId,
			btn = hBtn,
			scale = hScale,
			ringStroke = ringSt,
			baseRingCol = hSpec.ringCol,
			plusDot = plusDot,
			paintSwatch = pSwatch,
			isHovered = false,
		}

		hBtn.MouseEnter:Connect(function()
			hsEntry.isHovered = true
			hScale.Scale = 1.10
		end)
		hBtn.MouseLeave:Connect(function()
			hsEntry.isHovered = false
			hScale.Scale = 1.0
		end)

		local myTrack = hSpec.trackId
		local myFallback = hSpec.fallbackTab
		hBtn.Activated:Connect(function()
			if myTrack then
				handleOneClickUpgrade(myTrack, myFallback, hScale)
			else
				cycleHangarStarterPaint(hScale)
			end
		end)

		table.insert(hotspots, hsEntry)
	end

	-- C1. Top-Right Green Cash Bill Pill (`HangarCashPill` + `HangarAddCashBtn`)
	local cashPill = makeFrame(
		"HangarCashPill",
		UDim2.fromOffset(216, 44),
		UDim2.new(1, -18, 0, 10),
		Vector2.new(1, 0),
		SURFACE_DARK_PILL,
		0.08,
		hub
	)
	cashPill.ZIndex = 8
	addCorner(cashPill, 22)
	addStroke(cashPill, BORDER_SUBTLE, 1.6, 0.14)
	do
		local cashTopGloss = makeFrame(
			"TopEdgeGloss",
			UDim2.new(1, -28, 0, 2),
			UDim2.fromOffset(14, 2),
			Vector2.zero,
			Color3.fromRGB(186, 210, 242),
			0.72,
			cashPill
		)
		setNonInteractiveChild(cashTopGloss)
		cashTopGloss.ZIndex = 9
		addCorner(cashTopGloss, 1)
	end

	makeDollarBillIcon(cashPill, UDim2.new(0, 12, 0.5, 0), Vector2.new(0, 0.5), 9, 1.0)

	local hangarCashLbl = makeLabel(
		"HangarCashAmountLabel",
		"$4,680",
		UDim2.new(1, -90, 1, 0),
		UDim2.fromOffset(48, 0),
		Enum.Font.FredokaOne,
		20,
		TEXT_CASH_LIME,
		Enum.TextXAlignment.Left,
		cashPill
	)
	hangarCashLbl.TextTruncate = Enum.TextTruncate.AtEnd
	hangarCashLbl.ZIndex = 9
	addTextStroke(hangarCashLbl, 1.8)

	local addCashBtn = Instance.new("TextButton")
	addCashBtn.Name = "HangarAddCashBtn"
	addCashBtn.Size = UDim2.fromOffset(28, 28)
	addCashBtn.Position = UDim2.new(1, -8, 0.5, 0)
	addCashBtn.AnchorPoint = Vector2.new(1, 0.5)
	addCashBtn.BackgroundColor3 = ACCENT_HP
	addCashBtn.BorderSizePixel = 0
	addCashBtn.AutoButtonColor = false
	addCashBtn.Active = true
	addCashBtn.Selectable = true
	addCashBtn.Font = Enum.Font.FredokaOne
	addCashBtn.Text = "+"
	addCashBtn.TextSize = 20
	addCashBtn.TextColor3 = Color3.new(1, 1, 1)
	addCashBtn.ZIndex = 10
	addCashBtn.Parent = cashPill
	addCorner(addCashBtn, 14)
	addStroke(addCashBtn, BORDER_DARK, 1.8, 0.0)
	addTextStroke(addCashBtn, 1.5)

	addCashBtn.MouseEnter:Connect(function()
		addCashBtn.BackgroundColor3 = Color3.fromRGB(74, 222, 128)
	end)
	addCashBtn.MouseLeave:Connect(function()
		addCashBtn.BackgroundColor3 = ACCENT_HP
	end)
	addCashBtn.Activated:Connect(function()
		openHangarShopModal("Shop", "VIP", "Cash")
	end)

	-- C2. Top-Right 5-Row Upgrade Stack (`HangarUpgradeStack`, `216x38px` rows)
	local upgradeStack = makeFrame(
		"HangarUpgradeStack",
		UDim2.fromOffset(216, 214),
		UDim2.new(1, -18, 0, 62),
		Vector2.new(1, 0),
		Color3.new(0, 0, 0),
		1,
		hub
	)
	upgradeStack.Active = false
	upgradeStack.ZIndex = 8
	do
		local stLayout = Instance.new("UIListLayout")
		stLayout.FillDirection = Enum.FillDirection.Vertical
		stLayout.Padding = UDim.new(0, 6)
		stLayout.SortOrder = Enum.SortOrder.LayoutOrder
		stLayout.Parent = upgradeStack
	end

	local ROW_SPECS = {
		{ name = "HangarUpgradeRow_Weapon", label = "WEAPON", trackId = "WeaponOverclock", fallback = "Weapons", barCol = Color3.fromRGB(248, 113, 113), kind = "Weapon" },
		{ name = "HangarUpgradeRow_Turret", label = "TURRET", trackId = "RoofTurretCore", fallback = "Weapons", barCol = Color3.fromRGB(250, 204, 21), kind = "Turret" },
		{ name = "HangarUpgradeRow_Armor", label = "ARMOR", trackId = "Armor", fallback = "Vehicles", barCol = Color3.fromRGB(52, 211, 153), kind = "Armor" },
		{ name = "HangarUpgradeRow_Speed", label = "SPEED", trackId = "Engine", fallback = "Vehicles", barCol = Color3.fromRGB(163, 230, 53), kind = "Speed" },
		{ name = "HangarUpgradeRow_Paint", label = "PAINT", trackId = "", fallback = "Customize", barCol = Color3.new(1, 1, 1), kind = "Paint" },
	}

	local upgradeRows: { UpgradeRowWidget } = {}
	for rIdx, rSpec in ipairs(ROW_SPECS) do
		local rowBtn = Instance.new("TextButton")
		rowBtn.Name = rSpec.name
		rowBtn.LayoutOrder = rIdx
		rowBtn.Size = UDim2.fromOffset(216, 38)
		rowBtn.BackgroundColor3 = SURFACE_DARK_PILL
		rowBtn.BackgroundTransparency = 0.08
		rowBtn.BorderSizePixel = 0
		rowBtn.AutoButtonColor = false
		rowBtn.Active = true
		rowBtn.Selectable = true
		rowBtn.Text = ""
		rowBtn.ZIndex = 8
		rowBtn.Parent = upgradeStack
		addCorner(rowBtn, 10)
		local rowSt = addStroke(rowBtn, BORDER_SUBTLE, 1.3, 0.18)

		local rowScale = Instance.new("UIScale")
		rowScale.Scale = 1.0
		rowScale.Parent = rowBtn

		local iconSlot = makeFrame("IconHost", UDim2.fromOffset(24, 24), UDim2.new(0, 8, 0.5, 0), Vector2.new(0, 0.5), Color3.new(0, 0, 0), 1, rowBtn)
		iconSlot.Active = false
		iconSlot.ZIndex = 9

		local pSwatch: Frame? = nil
		if rSpec.kind == "Weapon" then
			buildBulletIcon(iconSlot, 10)
		elseif rSpec.kind == "Turret" then
			buildTripleAmmoIcon(iconSlot, 10)
		elseif rSpec.kind == "Armor" then
			buildShieldIcon(iconSlot, 10, Color3.fromRGB(34, 197, 94))
		elseif rSpec.kind == "Speed" then
			buildDoubleChevronIcon(iconSlot, 10)
		else
			pSwatch = buildPaintSwatchIcon(iconSlot, 10, 19)
		end

		local isPaint = (rSpec.kind == "Paint")
		local titleLbl = makeLabel(
			"RowTitle",
			rSpec.label,
			UDim2.fromOffset(104, 16),
			if isPaint then UDim2.new(0, 38, 0.5, -8) else UDim2.fromOffset(38, 4),
			Enum.Font.GothamBlack,
			12,
			TEXT_PRIMARY,
			Enum.TextXAlignment.Left,
			rowBtn
		)
		titleLbl.ZIndex = 9
		setNonInteractiveChild(titleLbl)
		addTextStroke(titleLbl, 1.3)

		local barFill: Frame? = nil
		local upBadge: Frame? = nil
		if not isPaint then
			local barTrack = makeFrame(
				"MiniProgressTrack",
				UDim2.fromOffset(92, 6),
				UDim2.fromOffset(38, 24),
				Vector2.zero,
				SURFACE_TRACK,
				0.10,
				rowBtn
			)
			barTrack.ClipsDescendants = true
			barTrack.Active = false
			barTrack.ZIndex = 9
			addCorner(barTrack, 3)

			local fill = makeFrame(
				"MiniProgressFill",
				UDim2.fromScale(0.12, 1),
				UDim2.fromOffset(0, 0),
				Vector2.zero,
				rSpec.barCol,
				0,
				barTrack
			)
			fill.Active = false
			fill.ZIndex = 10
			addCorner(fill, 3)
			barFill = fill

			local badge = makeFrame(
				"AffordableUpBadge",
				UDim2.fromOffset(18, 18),
				UDim2.new(1, -8, 0.5, 0),
				Vector2.new(1, 0.5),
				ACCENT_HP,
				0,
				rowBtn
			)
			badge.Visible = false
			badge.Active = false
			badge.ZIndex = 11
			addCorner(badge, 9)
			addStroke(badge, BORDER_DARK, 1.4, 0.0)
			do
				local stem = makeFrame("Stem", UDim2.fromOffset(3, 7), UDim2.new(0.5, 0, 0.5, 2), Vector2.new(0.5, 0.5), Color3.new(1, 1, 1), 0, badge)
				stem.Active = false
				stem.ZIndex = 12
				addCorner(stem, 1)

				local wingL = makeFrame("WingL", UDim2.fromOffset(6, 2), UDim2.new(0.5, -2, 0.5, -2), Vector2.new(0.5, 0.5), Color3.new(1, 1, 1), 0, badge)
				wingL.Rotation = -42
				wingL.Active = false
				wingL.ZIndex = 12
				addCorner(wingL, 1)

				local wingR = makeFrame("WingR", UDim2.fromOffset(6, 2), UDim2.new(0.5, 2, 0.5, -2), Vector2.new(0.5, 0.5), Color3.new(1, 1, 1), 0, badge)
				wingR.Rotation = 42
				wingR.Active = false
				wingR.ZIndex = 12
				addCorner(wingR, 1)
			end
			upBadge = badge
		end

		local lvlLbl = makeLabel(
			"RowValueLabel",
			if isPaint then "FACTORY" else "1/30",
			UDim2.fromOffset(68, 18),
			UDim2.new(1, -10, 0.5, -9),
			Enum.Font.GothamBlack,
			11,
			TEXT_MUTED,
			Enum.TextXAlignment.Right,
			rowBtn
		)
		lvlLbl.AnchorPoint = Vector2.new(1, 0)
		lvlLbl.ZIndex = 9
		setNonInteractiveChild(lvlLbl)
		addTextStroke(lvlLbl, 1.2)

		rowBtn.MouseEnter:Connect(function()
			rowBtn.BackgroundColor3 = SURFACE_BUTTON_HOVER
			rowSt.Color = ACCENT_GOLD
		end)
		rowBtn.MouseLeave:Connect(function()
			rowBtn.BackgroundColor3 = SURFACE_DARK_PILL
			rowSt.Color = BORDER_SUBTLE
		end)

		local myTrack = rSpec.trackId
		local myFallback = rSpec.fallback
		rowBtn.Activated:Connect(function()
			if isPaint then
				cycleHangarStarterPaint(rowScale)
			else
				handleOneClickUpgrade(myTrack, myFallback, rowScale)
			end
		end)

		table.insert(upgradeRows, {
			trackId = myTrack,
			btn = rowBtn,
			rowScale = rowScale,
			barFill = barFill,
			levelLabel = lvlLbl,
			upBadge = upBadge,
			paintSwatch = pSwatch,
		})
	end

	-- D. Bottom-Left Row (`HangarBottomDock` + `HangarFreeGiftBtn` + `HangarWavePassBtn`)
	local bottomLeftGroup = makeFrame(
		"HangarBottomLeftGroup",
		UDim2.fromOffset(592, 76),
		UDim2.new(0, 18, 1, -16),
		Vector2.new(0, 1),
		Color3.new(0, 0, 0),
		1,
		hub
	)
	bottomLeftGroup.Active = false
	bottomLeftGroup.ZIndex = 8

	local bottomLeftScale = Instance.new("UIScale")
	bottomLeftScale.Scale = 1.0
	bottomLeftScale.Parent = bottomLeftGroup

	local bottomDock = makeFrame(
		"HangarBottomDock",
		UDim2.fromOffset(276, 76),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		SURFACE_DOCK,
		0.08,
		bottomLeftGroup
	)
	bottomDock.ZIndex = 8
	addCorner(bottomDock, 16)
	addStroke(bottomDock, BORDER_SUBTLE, 1.8, 0.10)
	addGradient(
		bottomDock,
		Color3.fromRGB(58, 76, 104),
		SURFACE_DOCK,
		Color3.fromRGB(30, 40, 58),
		90
	)
	do
		local dockTopEdge = makeFrame(
			"TopEdgeHighlight",
			UDim2.new(1, -24, 0, 2),
			UDim2.fromOffset(12, 2),
			Vector2.zero,
			Color3.fromRGB(190, 214, 246),
			0.68,
			bottomDock
		)
		setNonInteractiveChild(dockTopEdge)
		dockTopEdge.ZIndex = 9
		addCorner(dockTopEdge, 1)
	end

	local function makeHangarDockButton(name: string, xPos: number, labelTxt: string): TextButton
		local b = Instance.new("TextButton")
		b.Name = name
		b.Size = UDim2.fromOffset(86, 68)
		b.Position = UDim2.fromOffset(xPos, 4)
		b.BackgroundColor3 = SURFACE_BUTTON_HOVER
		b.BackgroundTransparency = 1
		b.BorderSizePixel = 0
		b.AutoButtonColor = false
		b.Active = true
		b.Selectable = true
		b.Text = ""
		b.ZIndex = 9
		b.Parent = bottomDock
		addCorner(b, 12)

		local lbl = makeLabel(
			"DockLabel",
			labelTxt,
			UDim2.new(1, -4, 0, 20),
			UDim2.new(0, 2, 1, -22),
			Enum.Font.FredokaOne,
			14,
			TEXT_PRIMARY,
			Enum.TextXAlignment.Center,
			b
		)
		setNonInteractiveChild(lbl)
		lbl.ZIndex = 10
		addTextStroke(lbl, 1.6)

		b.MouseEnter:Connect(function()
			b.BackgroundTransparency = 0.65
		end)
		b.MouseLeave:Connect(function()
			b.BackgroundTransparency = 1
		end)
		return b
	end

	local hangarInvBtn = makeHangarDockButton("HangarInventoryBtn", 6, "Inventory")
	buildTankDockIcon(hangarInvBtn, UDim2.new(0.5, 0, 0, 12), Vector2.new(0.5, 0), 10)
	hangarInvBtn.Activated:Connect(function()
		openHangarShopModal("Inventory", "Weapons")
	end)

	local hangarShopBtn = makeHangarDockButton("HangarShopBtn", 95, "Shop")
	buildShopAwningIcon(hangarShopBtn, UDim2.new(0.5, 0, 0, 11), Vector2.new(0.5, 0), 10)
	hangarShopBtn.Activated:Connect(function()
		openHangarShopModal("Shop", "VIP", "Premium")
	end)

	local hangarRewardsBtn = makeHangarDockButton("HangarRewardsBtn", 184, "Rewards")
	buildGiftBoxIcon(
		hangarRewardsBtn,
		UDim2.new(0.5, 0, 0, 9),
		Vector2.new(0.5, 0),
		Color3.fromRGB(241, 245, 249),
		Color3.fromRGB(71, 85, 105),
		10,
		0.95
	)

	local rewardsBadge = makeFrame(
		"DailyRewardRedBadge",
		UDim2.fromOffset(22, 22),
		UDim2.new(1, -2, 0, -6),
		Vector2.new(1, 0),
		ACCENT_THREAT,
		0,
		hangarRewardsBtn
	)
	rewardsBadge.Active = false
	rewardsBadge.ZIndex = 14
	addCorner(rewardsBadge, 11)
	addStroke(rewardsBadge, BORDER_DARK, 2.0, 0.0)

	local rewardsBadgeLbl = makeLabel(
		"BadgeNum",
		"1",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Enum.Font.FredokaOne,
		13,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Center,
		rewardsBadge
	)
	rewardsBadgeLbl.ZIndex = 15

	-- D2. Glossy Royal-Blue `FREE GIFT` Square Card (`82x76px`, `HangarFreeGiftBtn`)
	local freeGiftBtn = Instance.new("TextButton")
	freeGiftBtn.Name = "HangarFreeGiftBtn"
	freeGiftBtn.Size = UDim2.fromOffset(82, 76)
	freeGiftBtn.Position = UDim2.fromOffset(286, 0)
	freeGiftBtn.BackgroundColor3 = Color3.fromRGB(44, 108, 246)
	freeGiftBtn.BorderSizePixel = 0
	freeGiftBtn.AutoButtonColor = false
	freeGiftBtn.Active = true
	freeGiftBtn.Selectable = true
	freeGiftBtn.Text = ""
	freeGiftBtn.ZIndex = 8
	freeGiftBtn.Parent = bottomLeftGroup
	addCorner(freeGiftBtn, 16)
	addStroke(freeGiftBtn, BORDER_DARK, 2.2, 0.0)
	addGradient(
		freeGiftBtn,
		Color3.fromRGB(59, 138, 255),
		Color3.fromRGB(44, 108, 246),
		Color3.fromRGB(29, 78, 236),
		90
	)

	local fgInner = makeFrame("InnerRim", UDim2.new(1, -6, 1, -6), UDim2.fromOffset(3, 3), Vector2.zero, Color3.new(0, 0, 0), 1, freeGiftBtn)
	setNonInteractiveChild(fgInner)
	fgInner.ZIndex = 9
	addCorner(fgInner, 13)
	addStroke(fgInner, Color3.fromRGB(191, 224, 255), 1.5, 0.25)

	local fgTopLbl = makeLabel("FreeLine", "FREE", UDim2.new(1, 0, 0, 26), UDim2.fromOffset(0, 13), Enum.Font.FredokaOne, 21, TEXT_PRIMARY, Enum.TextXAlignment.Center, freeGiftBtn)
	setNonInteractiveChild(fgTopLbl)
	fgTopLbl.ZIndex = 10
	addTextStroke(fgTopLbl, 1.8)

	local fgBotLbl = makeLabel("GiftLine", "GIFT", UDim2.new(1, 0, 0, 22), UDim2.fromOffset(0, 39), Enum.Font.FredokaOne, 17, TEXT_PRIMARY, Enum.TextXAlignment.Center, freeGiftBtn)
	setNonInteractiveChild(fgBotLbl)
	fgBotLbl.ZIndex = 10
	addTextStroke(fgBotLbl, 1.8)

	local freeGiftBadge = makeFrame(
		"FreeGiftAlertBadge",
		UDim2.fromOffset(22, 22),
		UDim2.new(1, 5, 0, -6),
		Vector2.new(1, 0),
		ACCENT_THREAT,
		0,
		freeGiftBtn
	)
	setNonInteractiveChild(freeGiftBadge)
	freeGiftBadge.ZIndex = 14
	addCorner(freeGiftBadge, 11)
	addStroke(freeGiftBadge, BORDER_DARK, 2.0, 0.0)

	local freeGiftBadgeLbl = makeLabel("Exclaim", "!", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Enum.Font.FredokaOne, 14, TEXT_PRIMARY, Enum.TextXAlignment.Center, freeGiftBadge)
	setNonInteractiveChild(freeGiftBadgeLbl)
	freeGiftBadgeLbl.ZIndex = 15

	-- D3. Glossy Sky-Cyan Wide Wave Pass Card (`214x76px`, `HangarWavePassBtn`)
	local wavePassBtn = Instance.new("TextButton")
	wavePassBtn.Name = "HangarWavePassBtn"
	wavePassBtn.Size = UDim2.fromOffset(214, 76)
	wavePassBtn.Position = UDim2.fromOffset(378, 0)
	wavePassBtn.BackgroundColor3 = Color3.fromRGB(48, 154, 244)
	wavePassBtn.BorderSizePixel = 0
	wavePassBtn.AutoButtonColor = false
	wavePassBtn.Active = true
	wavePassBtn.Selectable = true
	wavePassBtn.Text = ""
	wavePassBtn.ZIndex = 8
	wavePassBtn.Parent = bottomLeftGroup
	addCorner(wavePassBtn, 16)
	addStroke(wavePassBtn, BORDER_DARK, 2.2, 0.0)
	addGradient(
		wavePassBtn,
		Color3.fromRGB(72, 188, 255),
		Color3.fromRGB(48, 154, 244),
		Color3.fromRGB(24, 118, 232),
		90
	)

	local wpInner = makeFrame("InnerRim", UDim2.new(1, -6, 1, -6), UDim2.fromOffset(3, 3), Vector2.zero, Color3.new(0, 0, 0), 1, wavePassBtn)
	setNonInteractiveChild(wpInner)
	wpInner.ZIndex = 9
	addCorner(wpInner, 13)
	addStroke(wpInner, Color3.fromRGB(224, 246, 255), 1.5, 0.25)

	local wpTimerPill = makeFrame("SeasonTimerPill", UDim2.fromOffset(58, 18), UDim2.fromOffset(12, -7), Vector2.zero, BORDER_DARK, 0.05, wavePassBtn)
	setNonInteractiveChild(wpTimerPill)
	wpTimerPill.ZIndex = 12
	addCorner(wpTimerPill, 7)

	local wpTimerLbl = makeLabel("SeasonTimerText", "5d 15h", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Enum.Font.GothamBlack, 10, TEXT_PRIMARY, Enum.TextXAlignment.Center, wpTimerPill)
	setNonInteractiveChild(wpTimerLbl)
	wpTimerLbl.ZIndex = 13

	-- Left stylized armored vehicle / UFO emblem inside Wave Pass card
	do
		local iconBox = makeFrame("BlitzVehicleArt", UDim2.fromOffset(68, 44), UDim2.fromOffset(10, 18), Vector2.zero, Color3.new(0, 0, 0), 1, wavePassBtn)
		iconBox.Active = false
		iconBox.ZIndex = 10

		local saucerDome = makeFrame("Dome", UDim2.fromOffset(26, 12), UDim2.fromOffset(20, 6), Vector2.zero, Color3.fromRGB(224, 242, 254), 0.1, iconBox)
		saucerDome.Active = false
		saucerDome.ZIndex = 11
		addCorner(saucerDome, 6)

		local saucerDisc = makeFrame("Disc", UDim2.fromOffset(56, 14), UDim2.fromOffset(5, 14), Vector2.zero, Color3.fromRGB(241, 245, 249), 0, iconBox)
		saucerDisc.Active = false
		saucerDisc.ZIndex = 12
		addCorner(saucerDisc, 7)
		addStroke(saucerDisc, BORDER_DARK, 1.5, 0.1)

		local cannon = makeFrame("Barrel", UDim2.fromOffset(22, 4), UDim2.fromOffset(44, 10), Vector2.zero, Color3.fromRGB(254, 240, 138), 0, iconBox)
		cannon.Rotation = -12
		cannon.Active = false
		cannon.ZIndex = 11
		addCorner(cannon, 2)

		local treads = makeFrame("Treads", UDim2.fromOffset(46, 9), UDim2.fromOffset(10, 27), Vector2.zero, Color3.fromRGB(30, 58, 138), 0, iconBox)
		treads.Active = false
		treads.ZIndex = 11
		addCorner(treads, 4)
		addStroke(treads, Color3.fromRGB(191, 219, 254), 1.3, 0.1)
	end

	local wpTitleLbl = makeLabel(
		"WavePassHeadline",
		"ALIEN BLITZ",
		UDim2.fromOffset(118, 18),
		UDim2.fromOffset(86, 12),
		Enum.Font.FredokaOne,
		14,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Center,
		wavePassBtn
	)
	wpTitleLbl.ZIndex = 10
	setNonInteractiveChild(wpTitleLbl)
	addTextStroke(wpTitleLbl, 1.6)

	local wpTierLbl = makeLabel(
		"WavePassTierLabel",
		"TIER 1/50",
		UDim2.fromOffset(118, 18),
		UDim2.fromOffset(86, 30),
		Enum.Font.GothamBlack,
		14,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Center,
		wavePassBtn
	)
	setNonInteractiveChild(wpTierLbl)
	wpTierLbl.ZIndex = 10
	addTextStroke(wpTierLbl, 1.6)

	local wpBarTrack = makeFrame("PassProgressTrack", UDim2.fromOffset(112, 11), UDim2.fromOffset(89, 52), Vector2.zero, BORDER_DARK, 0.1, wavePassBtn)
	wpBarTrack.ClipsDescendants = true
	setNonInteractiveChild(wpBarTrack)
	wpBarTrack.ZIndex = 10
	addCorner(wpBarTrack, 6)

	local wpBarFill = makeFrame("PassProgressFill", UDim2.fromScale(0.18, 1), UDim2.fromOffset(0, 0), Vector2.zero, ACCENT_GOLD_HOVER, 0, wpBarTrack)
	setNonInteractiveChild(wpBarFill)
	wpBarFill.ZIndex = 11
	addCorner(wpBarFill, 6)

	wavePassBtn.Activated:Connect(requestOpenAwardsHub)

	-- E. Bottom-Right Big Chunky Golden `PLAY` Button (`HangarPlayBtn`, `216x76px`) + `HangarSquadWalkBtn`
	local bottomRightGroup = makeFrame(
		"HangarBottomRightGroup",
		UDim2.fromOffset(216, 114),
		UDim2.new(1, -18, 1, -16),
		Vector2.new(1, 1),
		Color3.new(0, 0, 0),
		1,
		hub
	)
	bottomRightGroup.Active = false
	bottomRightGroup.ZIndex = 8

	local bottomRightScale = Instance.new("UIScale")
	bottomRightScale.Scale = 1.0
	bottomRightScale.Parent = bottomRightGroup

	local squadWalkBtn = Instance.new("TextButton")
	squadWalkBtn.Name = "HangarSquadWalkBtn"
	squadWalkBtn.Size = UDim2.fromOffset(196, 30)
	squadWalkBtn.Position = UDim2.new(1, 0, 0, 0)
	squadWalkBtn.AnchorPoint = Vector2.new(1, 0)
	squadWalkBtn.BackgroundColor3 = SURFACE_DARK_PILL
	squadWalkBtn.BackgroundTransparency = 0.10
	squadWalkBtn.BorderSizePixel = 0
	squadWalkBtn.AutoButtonColor = false
	squadWalkBtn.Active = true
	squadWalkBtn.Selectable = true
	squadWalkBtn.Font = Enum.Font.GothamBlack
	squadWalkBtn.Text = "4P SQUAD PODS"
	squadWalkBtn.TextSize = 12
	squadWalkBtn.TextColor3 = TEXT_PRIMARY
	squadWalkBtn.ZIndex = 9
	squadWalkBtn.Parent = bottomRightGroup
	addCorner(squadWalkBtn, 15)
	local squadWalkStroke = addStroke(squadWalkBtn, ESCAPE_EMERALD_BRIGHT, 1.6, 0.08)
	addTextStroke(squadWalkBtn, 1.3)

	squadWalkBtn.Activated:Connect(function()
		playUiChime(1.20, 0.28)
		if closeHangarInternalModalsRef then
			closeHangarInternalModalsRef()
		end
		local curWalk = (player:GetAttribute("HangarWalkMode") == true)
		if curWalk then
			local bId = getEffectiveSquadBoothId()
			if bId >= 1 then
				fireLeaveSquadBooth(bId)
			end
		end
		player:SetAttribute("HangarWalkMode", not curWalk)
	end)

	local playBtn = Instance.new("TextButton")
	playBtn.Name = "HangarPlayBtn"
	playBtn.Size = UDim2.fromOffset(216, 76)
	playBtn.Position = UDim2.new(1, 0, 1, 0)
	playBtn.AnchorPoint = Vector2.new(1, 1)
	playBtn.BackgroundColor3 = Color3.fromRGB(252, 204, 58)
	playBtn.BorderSizePixel = 0
	playBtn.AutoButtonColor = false
	playBtn.Active = true
	playBtn.Selectable = true
	playBtn.Text = ""
	playBtn.ZIndex = 9
	playBtn.Parent = bottomRightGroup
	addCorner(playBtn, 18)
	addStroke(playBtn, BORDER_DARK, 2.6, 0.0)
	addGradient(
		playBtn,
		Color3.fromRGB(255, 232, 98),
		Color3.fromRGB(250, 198, 54),
		Color3.fromRGB(245, 166, 35),
		90
	)

	local playBtnScale = Instance.new("UIScale")
	playBtnScale.Name = "PlayBtnFeedbackScale"
	playBtnScale.Scale = 1.0
	playBtnScale.Parent = playBtn

	local playInnerRim = makeFrame("InnerGoldHighlight", UDim2.new(1, -8, 1, -8), UDim2.fromOffset(4, 4), Vector2.zero, Color3.new(0, 0, 0), 1, playBtn)
	setNonInteractiveChild(playInnerRim)
	playInnerRim.ZIndex = 10
	addCorner(playInnerRim, 14)
	local playInnerRimStroke = addStroke(playInnerRim, Color3.fromRGB(255, 252, 214), 2.0, 0.14)

	local playHeadline = makeLabel(
		"PlayHeadline",
		"PLAY",
		UDim2.new(1, -12, 0, 38),
		UDim2.fromOffset(6, 7),
		Enum.Font.FredokaOne,
		31,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Center,
		playBtn
	)
	setNonInteractiveChild(playHeadline)
	playHeadline.ZIndex = 11
	addTextStroke(playHeadline, 2.3)

	local playSubtitle = makeLabel(
		"PlaySubtitle",
		"LEO'S CITY - WAVE 1",
		UDim2.new(1, -16, 0, 18),
		UDim2.fromOffset(8, 49),
		Enum.Font.GothamBlack,
		11,
		DARK_INK,
		Enum.TextXAlignment.Center,
		playBtn
	)
	setNonInteractiveChild(playSubtitle)
	playSubtitle.ZIndex = 11

	hangarModalState.triggerPlayVisualFeedback = function()
		playSubtitle.Text = "DEPLOYING..."
		playBtnScale.Scale = 1.07
		TweenService:Create(playBtnScale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Scale = 1.0,
		}):Play()
	end

	playBtn.MouseEnter:Connect(function()
		playBtn.BackgroundColor3 = ACCENT_GOLD_HOVER
	end)
	playBtn.MouseLeave:Connect(function()
		playBtn.BackgroundColor3 = Color3.fromRGB(252, 204, 58)
	end)

	local lastPlayActivatedAt = -10.0
	playBtn.Activated:Connect(function()
		lastPlayActivatedAt = os.clock()
		fireHangarPlayImmediate()
	end)
	playBtn.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			if (os.clock() - lastPlayActivatedAt) >= 0.12 then
				fireHangarPlayImmediate()
			end
		end
	end)

	----------------------------------------------------------------------------
	-- F. `DailyRewardsModal` (`740x430px`, Matches `IMG_1949.HEIC`)
	----------------------------------------------------------------------------
	local dailyScrim = Instance.new("TextButton")
	dailyScrim.Name = "DailyRewardsScrim"
	dailyScrim.Size = UDim2.new(1, 0, 1, 140)
	dailyScrim.Position = UDim2.fromOffset(0, -70)
	dailyScrim.BackgroundColor3 = Color3.fromRGB(6, 10, 18)
	dailyScrim.BackgroundTransparency = 0.78
	dailyScrim.BorderSizePixel = 0
	dailyScrim.AutoButtonColor = false
	dailyScrim.Selectable = false
	dailyScrim.Text = ""
	dailyScrim.Visible = false
	dailyScrim.ZIndex = 58
	dailyScrim.Parent = gui

	local dailyModal = makeFrame(
		"DailyRewardsModal",
		UDim2.fromOffset(740, 430),
		UDim2.new(0.5, 0, 0.5, -10),
		Vector2.new(0.5, 0.5),
		SURFACE_MODAL,
		0,
		gui
	)
	dailyModal.Active = true
	dailyModal.Visible = false
	dailyModal.ZIndex = 60
	addCorner(dailyModal, 18)
	addStroke(dailyModal, BORDER_DARK, 3.0, 0.0)

	local dailyModalScale = Instance.new("UIScale")
	dailyModalScale.Scale = 1.0
	dailyModalScale.Parent = dailyModal

	local dailyHdr = makeFrame("HeaderStrip", UDim2.new(1, 0, 0, 56), UDim2.fromOffset(0, 0), Vector2.zero, SURFACE_MODAL_HDR, 0, dailyModal)
	dailyHdr.Active = false
	dailyHdr.ZIndex = 61
	addCorner(dailyHdr, 18)

	buildGiftBoxIcon(
		dailyHdr,
		UDim2.new(0, 22, 0.5, 0),
		Vector2.new(0, 0.5),
		Color3.fromRGB(244, 63, 94),
		ACCENT_GOLD_HOVER,
		62,
		1.18
	)

	local dailyHdrTitle = makeLabel(
		"HeaderTitle",
		"DAILY REWARDS",
		UDim2.new(1, -130, 1, 0),
		UDim2.fromOffset(66, 0),
		Enum.Font.FredokaOne,
		30,
		ACCENT_GOLD_HOVER,
		Enum.TextXAlignment.Left,
		dailyHdr
	)
	dailyHdrTitle.ZIndex = 62
	addTextStroke(dailyHdrTitle, 2.2)

	local DAILY_SPECS = {
		{ day = 1, title = "DAY 1", reward = "$2,500", bg = Color3.fromRGB(58, 152, 108), ray = Color3.fromRGB(134, 245, 194), kind = "Cash1" },
		{ day = 2, title = "DAY 2", reward = "2x XP (10 MIN)", bg = Color3.fromRGB(178, 128, 42), ray = Color3.fromRGB(255, 236, 98), kind = "XP2x" },
		{ day = 3, title = "DAY 3", reward = "$5,000", bg = Color3.fromRGB(58, 152, 108), ray = Color3.fromRGB(134, 245, 194), kind = "Cash2" },
		{ day = 4, title = "DAY 4", reward = "2x CASH (10 MIN)", bg = Color3.fromRGB(58, 152, 108), ray = Color3.fromRGB(134, 245, 194), kind = "Cash2x" },
		{ day = 5, title = "DAY 5", reward = "SUPPLY BOX", bg = Color3.fromRGB(54, 114, 184), ray = Color3.fromRGB(165, 216, 255), kind = "Crate" },
		{ day = 6, title = "DAY 6", reward = "$7,500", bg = Color3.fromRGB(58, 152, 108), ray = Color3.fromRGB(134, 245, 194), kind = "Cash3" },
	}

	local dayCardStrokes: { [number]: UIStroke } = {}
	local dayClaimedTags: { [number]: Frame } = {}

	for idx, dSpec in ipairs(DAILY_SPECS) do
		local col = (idx - 1) % 3
		local row = (idx - 1) // 3
		local card = makeFrame(
			"DailyCard_Day" .. tostring(dSpec.day),
			UDim2.fromOffset(164, 132),
			UDim2.fromOffset(18 + col * 176, 66 + row * 142),
			Vector2.zero,
			Color3.fromRGB(92, 118, 154),
			0,
			dailyModal
		)
		card.Active = false
		card.ZIndex = 62
		addCorner(card, 14)
		local cSt = addStroke(card, BORDER_DARK, 2.2, 0.0)
		dayCardStrokes[dSpec.day] = cSt

		local dayLbl = makeLabel("DayTitle", dSpec.title, UDim2.new(1, 0, 0, 22), UDim2.fromOffset(0, 3), Enum.Font.FredokaOne, 14, TEXT_PRIMARY, Enum.TextXAlignment.Center, card)
		dayLbl.ZIndex = 64
		addTextStroke(dayLbl, 1.5)

		local artWin = buildSunburstArtWindow(card, UDim2.new(1, -12, 0, 78), UDim2.fromOffset(6, 25), dSpec.bg, dSpec.ray, 63)

		if dSpec.kind == "Cash1" or dSpec.kind == "Cash2" or dSpec.kind == "Cash3" then
			local stacks = if dSpec.kind == "Cash3" then 3 elseif dSpec.kind == "Cash2" then 2 else 1
			for s = 1, stacks do
				makeDollarBillIcon(artWin, UDim2.new(0.5, (s - 1) * 3 - 2, 0.5, (1 - s) * 4 + 2), Vector2.new(0.5, 0.5), 65 + s, 1.55)
			end
		elseif dSpec.kind == "XP2x" then
			local diamond = makeFrame("XPDiamond", UDim2.fromOffset(42, 42), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), ACCENT_GOLD, 0, artWin)
			diamond.Rotation = 45
			diamond.Active = false
			diamond.ZIndex = 65
			addCorner(diamond, 8)
			addStroke(diamond, BORDER_DARK, 2.0, 0.0)

			local xpTxt = makeLabel("XPTxt", "XP", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Enum.Font.FredokaOne, 18, TEXT_PRIMARY, Enum.TextXAlignment.Center, artWin)
			xpTxt.ZIndex = 66
			addTextStroke(xpTxt, 1.6)

			local tag2x = makeLabel("MultTag", "2x", UDim2.fromOffset(34, 22), UDim2.fromOffset(10, 6), Enum.Font.FredokaOne, 18, ACCENT_GOLD_HOVER, Enum.TextXAlignment.Left, artWin)
			tag2x.ZIndex = 66
			addTextStroke(tag2x, 1.6)

			local minPill = makeFrame("MinPill", UDim2.fromOffset(44, 16), UDim2.new(1, -4, 1, -4), Vector2.new(1, 1), BORDER_DARK, 0.08, artWin)
			minPill.ZIndex = 66
			addCorner(minPill, 6)
			local minLbl = makeLabel("MinTxt", "10 MIN", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Enum.Font.GothamBlack, 9, TEXT_PRIMARY, Enum.TextXAlignment.Center, minPill)
			minLbl.ZIndex = 67
		elseif dSpec.kind == "Cash2x" then
			makeDollarBillIcon(artWin, UDim2.new(0.5, 4, 0.54, 0), Vector2.new(0.5, 0.5), 65, 1.6)
			local tag2x = makeLabel("MultTag", "2x", UDim2.fromOffset(36, 22), UDim2.fromOffset(10, 6), Enum.Font.FredokaOne, 18, TEXT_CASH_LIME, Enum.TextXAlignment.Left, artWin)
			tag2x.ZIndex = 66
			addTextStroke(tag2x, 1.6)

			local minPill = makeFrame("MinPill", UDim2.fromOffset(44, 16), UDim2.new(1, -4, 1, -4), Vector2.new(1, 1), BORDER_DARK, 0.08, artWin)
			minPill.ZIndex = 66
			addCorner(minPill, 6)
			local minLbl = makeLabel("MinTxt", "10 MIN", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Enum.Font.GothamBlack, 9, TEXT_PRIMARY, Enum.TextXAlignment.Center, minPill)
			minLbl.ZIndex = 67
		elseif dSpec.kind == "Crate" then
			buildSupplyCrateIcon(artWin, UDim2.fromScale(0.5, 0.52), Vector2.new(0.5, 0.5), 65, 1.05)
		end

		local rewLbl = makeLabel("RewardText", dSpec.reward, UDim2.new(1, -8, 0, 22), UDim2.fromOffset(4, 106), Enum.Font.FredokaOne, 14, TEXT_PRIMARY, Enum.TextXAlignment.Center, card)
		rewLbl.TextScaled = true
		rewLbl.ZIndex = 64
		addTextStroke(rewLbl, 1.5)
		do
			local tc = Instance.new("UITextSizeConstraint")
			tc.MinTextSize = 10
			tc.MaxTextSize = 14
			tc.Parent = rewLbl
		end

		local claimedTag = makeFrame("ClaimedOverlay", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Vector2.zero, Color3.fromRGB(15, 23, 42), 0.45, card)
		claimedTag.Visible = false
		claimedTag.Active = false
		claimedTag.ZIndex = 68
		addCorner(claimedTag, 14)
		local clTxt = makeLabel("ClaimedTxt", "CLAIMED", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Enum.Font.FredokaOne, 16, Color3.fromRGB(134, 239, 172), Enum.TextXAlignment.Center, claimedTag)
		clTxt.ZIndex = 69
		addTextStroke(clTxt, 1.8)
		dayClaimedTags[dSpec.day] = claimedTag
	end

	-- Tall Golden `DAY 7` Double-Prize Card on Right (`176x274px`)
	local day7Card = makeFrame(
		"DailyCard_Day7",
		UDim2.fromOffset(176, 274),
		UDim2.fromOffset(546, 66),
		Vector2.zero,
		Color3.fromRGB(184, 136, 44),
		0,
		dailyModal
	)
	day7Card.Active = false
	day7Card.ZIndex = 62
	addCorner(day7Card, 14)
	local day7Stroke = addStroke(day7Card, BORDER_DARK, 2.4, 0.0)
	dayCardStrokes[7] = day7Stroke
	addGradient(day7Card, Color3.fromRGB(224, 172, 58), Color3.fromRGB(178, 128, 42), Color3.fromRGB(138, 96, 28), 90)

	local day7Title = makeLabel("DayTitle", "DAY 7", UDim2.new(1, 0, 0, 24), UDim2.fromOffset(0, 4), Enum.Font.FredokaOne, 16, TEXT_PRIMARY, Enum.TextXAlignment.Center, day7Card)
	day7Title.ZIndex = 64
	addTextStroke(day7Title, 1.6)

	local day7TopArt = buildSunburstArtWindow(day7Card, UDim2.new(1, -14, 0, 92), UDim2.fromOffset(7, 28), Color3.fromRGB(54, 114, 184), Color3.fromRGB(165, 216, 255), 63)
	buildSupplyCrateIcon(day7TopArt, UDim2.fromScale(0.5, 0.50), Vector2.new(0.5, 0.5), 65, 1.12)
	do
		local x2Badge = makeFrame("X2Badge", UDim2.fromOffset(26, 20), UDim2.new(1, -5, 1, -5), Vector2.new(1, 1), BORDER_DARK, 0.05, day7TopArt)
		x2Badge.ZIndex = 67
		addCorner(x2Badge, 10)
		local x2Lbl = makeLabel("X2Txt", "x2", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Enum.Font.FredokaOne, 12, ACCENT_GOLD_HOVER, Enum.TextXAlignment.Center, x2Badge)
		x2Lbl.ZIndex = 68
	end

	local day7TopLbl = makeLabel("Prize1Label", "2 SUPPLY BOXES", UDim2.new(1, -8, 0, 22), UDim2.fromOffset(4, 122), Enum.Font.FredokaOne, 14, TEXT_PRIMARY, Enum.TextXAlignment.Center, day7Card)
	day7TopLbl.ZIndex = 64
	addTextStroke(day7TopLbl, 1.5)

	local day7BotArt = buildSunburstArtWindow(day7Card, UDim2.new(1, -14, 0, 92), UDim2.fromOffset(7, 150), Color3.fromRGB(58, 152, 108), Color3.fromRGB(134, 245, 194), 63)
	makeDollarBillIcon(day7BotArt, UDim2.new(0.5, -3, 0.54, 2), Vector2.new(0.5, 0.5), 65, 1.65)
	makeDollarBillIcon(day7BotArt, UDim2.new(0.5, 3, 0.46, -2), Vector2.new(0.5, 0.5), 66, 1.65)

	local day7BotLbl = makeLabel("Prize2Label", "$10,000", UDim2.new(1, -8, 0, 24), UDim2.fromOffset(4, 245), Enum.Font.FredokaOne, 16, TEXT_PRIMARY, Enum.TextXAlignment.Center, day7Card)
	day7BotLbl.ZIndex = 64
	addTextStroke(day7BotLbl, 1.6)

	local day7ClaimedOverlay = makeFrame("ClaimedOverlay", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Vector2.zero, Color3.fromRGB(15, 23, 42), 0.45, day7Card)
	day7ClaimedOverlay.Visible = false
	day7ClaimedOverlay.Active = false
	day7ClaimedOverlay.ZIndex = 68
	addCorner(day7ClaimedOverlay, 14)
	do
		local cl7 = makeLabel("ClaimedTxt", "CLAIMED", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Enum.Font.FredokaOne, 18, Color3.fromRGB(134, 239, 172), Enum.TextXAlignment.Center, day7ClaimedOverlay)
		cl7.ZIndex = 69
		addTextStroke(cl7, 1.8)
	end
	dayClaimedTags[7] = day7ClaimedOverlay

	-- Wide Vivid Sunny-Yellow `CLAIM` Button (`DailyRewardClaimBtn`)
	local dailyClaimBtn = Instance.new("TextButton")
	dailyClaimBtn.Name = "DailyRewardClaimBtn"
	dailyClaimBtn.Size = UDim2.fromOffset(396, 56)
	dailyClaimBtn.Position = UDim2.new(0.5, 0, 1, -14)
	dailyClaimBtn.AnchorPoint = Vector2.new(0.5, 1)
	dailyClaimBtn.BackgroundColor3 = Color3.fromRGB(255, 214, 56)
	dailyClaimBtn.BorderSizePixel = 0
	dailyClaimBtn.AutoButtonColor = false
	dailyClaimBtn.Active = true
	dailyClaimBtn.Selectable = true
	dailyClaimBtn.Text = ""
	dailyClaimBtn.ZIndex = 64
	dailyClaimBtn.Parent = dailyModal
	addCorner(dailyClaimBtn, 14)
	addStroke(dailyClaimBtn, BORDER_DARK, 2.6, 0.0)
	addGradient(
		dailyClaimBtn,
		Color3.fromRGB(255, 226, 74),
		Color3.fromRGB(250, 202, 48),
		Color3.fromRGB(245, 178, 24),
		90
	)

	local dailyClaimInner = makeFrame("InnerRim", UDim2.new(1, -6, 1, -6), UDim2.fromOffset(3, 3), Vector2.zero, Color3.new(0, 0, 0), 1, dailyClaimBtn)
	setNonInteractiveChild(dailyClaimInner)
	dailyClaimInner.ZIndex = 65
	addCorner(dailyClaimInner, 11)
	addStroke(dailyClaimInner, Color3.fromRGB(255, 252, 214), 1.6, 0.18)

	local dailyClaimLbl = makeLabel(
		"ClaimLabel",
		"CLAIM",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Enum.Font.FredokaOne,
		24,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Center,
		dailyClaimBtn
	)
	setNonInteractiveChild(dailyClaimLbl)
	dailyClaimLbl.ZIndex = 66
	addTextStroke(dailyClaimLbl, 2.0)

	----------------------------------------------------------------------------
	-- G. `FreeGiftModal` (`520x360px`, Matches `IMG_1954.HEIC`)
	----------------------------------------------------------------------------
	local freeGiftScrim = Instance.new("TextButton")
	freeGiftScrim.Name = "FreeGiftScrim"
	freeGiftScrim.Size = UDim2.new(1, 0, 1, 140)
	freeGiftScrim.Position = UDim2.fromOffset(0, -70)
	freeGiftScrim.BackgroundColor3 = Color3.fromRGB(6, 10, 18)
	freeGiftScrim.BackgroundTransparency = 0.78
	freeGiftScrim.BorderSizePixel = 0
	freeGiftScrim.AutoButtonColor = false
	freeGiftScrim.Selectable = false
	freeGiftScrim.Text = ""
	freeGiftScrim.Visible = false
	freeGiftScrim.ZIndex = 58
	freeGiftScrim.Parent = gui

	local freeGiftModal = makeFrame(
		"FreeGiftModal",
		UDim2.fromOffset(520, 360),
		UDim2.new(0.5, 0, 0.5, -8),
		Vector2.new(0.5, 0.5),
		SURFACE_MODAL,
		0,
		gui
	)
	freeGiftModal.Active = true
	freeGiftModal.Visible = false
	freeGiftModal.ZIndex = 60
	addCorner(freeGiftModal, 18)
	addStroke(freeGiftModal, BORDER_DARK, 3.0, 0.0)

	local freeGiftModalScale = Instance.new("UIScale")
	freeGiftModalScale.Scale = 1.0
	freeGiftModalScale.Parent = freeGiftModal

	local fgHdr = makeFrame("HeaderStrip", UDim2.new(1, 0, 0, 52), UDim2.fromOffset(0, 0), Vector2.zero, SURFACE_MODAL_HDR, 0, freeGiftModal)
	fgHdr.Active = false
	fgHdr.ZIndex = 61
	addCorner(fgHdr, 18)

	buildGiftBoxIcon(
		fgHdr,
		UDim2.new(0, 18, 0.5, 0),
		Vector2.new(0, 0.5),
		ACCENT_GOLD_HOVER,
		SURFACE_MODAL_HDR,
		62,
		1.10
	)

	local fgHdrTitle = makeLabel(
		"HeaderTitle",
		"FREE GIFT!",
		UDim2.new(1, -110, 1, 0),
		UDim2.fromOffset(58, 0),
		Enum.Font.FredokaOne,
		27,
		ACCENT_GOLD_HOVER,
		Enum.TextXAlignment.Left,
		fgHdr
	)
	fgHdrTitle.ZIndex = 62
	addTextStroke(fgHdrTitle, 2.1)

	local fgBonusSub = makeLabel(
		"FreeBonusEyebrow",
		"~ FREE BONUS! ~",
		UDim2.new(1, 0, 0, 20),
		UDim2.fromOffset(0, 56),
		Enum.Font.FredokaOne,
		14,
		Color3.fromRGB(253, 186, 116),
		Enum.TextXAlignment.Center,
		freeGiftModal
	)
	fgBonusSub.ZIndex = 62
	addTextStroke(fgBonusSub, 1.5)

	local fgBanner = makeFrame(
		"RewardHighlightBanner",
		UDim2.new(1, -36, 0, 54),
		UDim2.fromOffset(18, 80),
		Vector2.zero,
		Color3.fromRGB(44, 108, 246),
		0,
		freeGiftModal
	)
	fgBanner.Active = false
	fgBanner.ZIndex = 62
	addCorner(fgBanner, 12)
	addStroke(fgBanner, BORDER_DARK, 2.2, 0.0)
	addGradient(
		fgBanner,
		Color3.fromRGB(59, 138, 255),
		Color3.fromRGB(44, 108, 246),
		Color3.fromRGB(29, 78, 236),
		90
	)

	buildSupplyCrateIcon(fgBanner, UDim2.new(0, 14, 0.5, 0), Vector2.new(0, 0.5), 64, 0.96)

	local fgBannerLbl = makeLabel(
		"RewardBannerText",
		"2 SUPPLY BOXES + $5,000 CASH!",
		UDim2.new(1, -78, 1, 0),
		UDim2.fromOffset(68, 0),
		Enum.Font.FredokaOne,
		19,
		ACCENT_GOLD_HOVER,
		Enum.TextXAlignment.Left,
		fgBanner
	)
	fgBannerLbl.TextScaled = true
	fgBannerLbl.ZIndex = 64
	addTextStroke(fgBannerLbl, 1.8)
	do
		local btc = Instance.new("UITextSizeConstraint")
		btc.MinTextSize = 13
		btc.MaxTextSize = 19
		btc.Parent = fgBannerLbl
	end

	local FG_TILES = {
		{ title = "1. LIKE THE\nGAME!", kind = "Thumb" },
		{ title = "2. FAVORITE\nTHE GAME!", kind = "Star" },
		{ title = "3. DEFEND\nLEO'S CITY!", kind = "Defend" },
	}
	for tIdx, tSpec in ipairs(FG_TILES) do
		local tile = makeFrame(
			"FreeGiftStepTile_" .. tostring(tIdx),
			UDim2.fromOffset(152, 132),
			UDim2.fromOffset(18 + (tIdx - 1) * 166, 146),
			Vector2.zero,
			Color3.fromRGB(104, 128, 166),
			0,
			freeGiftModal
		)
		tile.Active = false
		tile.ZIndex = 62
		addCorner(tile, 12)
		addStroke(tile, BORDER_DARK, 2.0, 0.0)

		local tLbl = makeLabel(
			"StepTitle",
			tSpec.title,
			UDim2.new(1, -12, 0, 42),
			UDim2.fromOffset(6, 8),
			Enum.Font.FredokaOne,
			14,
			TEXT_PRIMARY,
			Enum.TextXAlignment.Center,
			tile
		)
		tLbl.TextWrapped = true
		tLbl.ZIndex = 63
		addTextStroke(tLbl, 1.5)

		local iconArea = makeFrame("TileArt", UDim2.fromOffset(54, 54), UDim2.new(0.5, 0, 0, 58), Vector2.new(0.5, 0), Color3.new(0, 0, 0), 1, tile)
		iconArea.Active = false
		iconArea.ZIndex = 63

		if tSpec.kind == "Thumb" then
			local cuff = makeFrame("Cuff", UDim2.fromOffset(12, 24), UDim2.fromOffset(8, 22), Vector2.zero, Color3.fromRGB(226, 232, 240), 0, iconArea)
			cuff.ZIndex = 64
			addCorner(cuff, 4)
			local palm = makeFrame("Palm", UDim2.fromOffset(24, 24), UDim2.fromOffset(21, 22), Vector2.zero, Color3.fromRGB(253, 224, 198), 0, iconArea)
			palm.ZIndex = 64
			addCorner(palm, 6)
			local thumb = makeFrame("Thumb", UDim2.fromOffset(10, 16), UDim2.fromOffset(23, 9), Vector2.zero, Color3.fromRGB(253, 224, 198), 0, iconArea)
			thumb.Rotation = -12
			thumb.ZIndex = 64
			addCorner(thumb, 5)
		elseif tSpec.kind == "Star" then
			for sRot = 0, 1 do
				local starSq = makeFrame("Star_" .. tostring(sRot), UDim2.fromOffset(32, 32), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), Color3.fromRGB(254, 240, 138), 0, iconArea)
				starSq.Rotation = sRot * 45
				starSq.ZIndex = 64
				addCorner(starSq, 6)
			end
		else
			local sh = makeFrame("CityShield", UDim2.fromOffset(34, 38), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), Color3.fromRGB(241, 245, 249), 0, iconArea)
			sh.ZIndex = 64
			addCorner(sh, 8)
			addStroke(sh, BORDER_DARK, 1.8, 0.0)
			buildShieldIcon(sh, 65, ACCENT_HP)
		end
	end

	local freeGiftClaimBtn = Instance.new("TextButton")
	freeGiftClaimBtn.Name = "FreeGiftClaimBtn"
	freeGiftClaimBtn.Size = UDim2.fromOffset(286, 54)
	freeGiftClaimBtn.Position = UDim2.new(0.5, 0, 1, -14)
	freeGiftClaimBtn.AnchorPoint = Vector2.new(0.5, 1)
	freeGiftClaimBtn.BackgroundColor3 = ACCENT_LIME
	freeGiftClaimBtn.BorderSizePixel = 0
	freeGiftClaimBtn.AutoButtonColor = false
	freeGiftClaimBtn.Active = true
	freeGiftClaimBtn.Selectable = true
	freeGiftClaimBtn.Text = ""
	freeGiftClaimBtn.ZIndex = 64
	freeGiftClaimBtn.Parent = freeGiftModal
	addCorner(freeGiftClaimBtn, 14)
	addStroke(freeGiftClaimBtn, BORDER_DARK, 2.6, 0.0)
	addGradient(
		freeGiftClaimBtn,
		Color3.fromRGB(190, 242, 100),
		Color3.fromRGB(132, 204, 22),
		Color3.fromRGB(101, 163, 13),
		90
	)

	local fgClaimInner = makeFrame("InnerRim", UDim2.new(1, -6, 1, -6), UDim2.fromOffset(3, 3), Vector2.zero, Color3.new(0, 0, 0), 1, freeGiftClaimBtn)
	setNonInteractiveChild(fgClaimInner)
	fgClaimInner.ZIndex = 65
	addCorner(fgClaimInner, 11)
	addStroke(fgClaimInner, Color3.fromRGB(236, 252, 203), 1.5, 0.22)

	local freeGiftClaimLbl = makeLabel(
		"ClaimLabel",
		"CLAIM!",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Enum.Font.FredokaOne,
		24,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Center,
		freeGiftClaimBtn
	)
	setNonInteractiveChild(freeGiftClaimLbl)
	freeGiftClaimLbl.ZIndex = 66
	addTextStroke(freeGiftClaimLbl, 2.0)

	local localDailyClaimedSession = false
	local localFreeGiftClaimedSession = false

	local function isDailyClaimedNow(): boolean
		return localDailyClaimedSession
			or (player:GetAttribute("DailyRewardClaimedToday") == true)
			or (player:GetAttribute("DailyRewardClaimed") == true)
	end

	local function isFreeGiftClaimedNow(): boolean
		return localFreeGiftClaimedSession
			or (player:GetAttribute("FreeGiftClaimed") == true)
			or (player:GetAttribute("CommunityFreeGiftClaimed") == true)
	end

	local function syncRewardModalCards()
		local activeDay = math.clamp(
			math.floor(tonumber(player:GetAttribute("DailyLoginStreak") or player:GetAttribute("LoginStreakDay") or player:GetAttribute("DailyRewardDay")) or 1),
			1,
			7
		)
		local dailyDone = isDailyClaimedNow()
		for d = 1, 7 do
			local st = dayCardStrokes[d]
			if st then
				if d == activeDay and not dailyDone then
					st.Color = ACCENT_GOLD_HOVER
					st.Thickness = 3.2
				else
					st.Color = BORDER_DARK
					st.Thickness = 2.2
				end
			end
			local cl = dayClaimedTags[d]
			if cl then
				cl.Visible = (d < activeDay) or (d == activeDay and dailyDone)
			end
		end
		dailyClaimLbl.Text = if dailyDone then "CLAIMED!" else "CLAIM"
		rewardsBadge.Visible = not dailyDone

		local fgDone = isFreeGiftClaimedNow()
		freeGiftClaimLbl.Text = if fgDone then "CLAIMED!" else "CLAIM!"
		freeGiftBadge.Visible = not fgDone
	end

	local function setDailyRewardsOpen(wantOpen: boolean)
		if wantOpen then
			hangarModalState.freeGiftOpen = false
			freeGiftScrim.Visible = false
			freeGiftModal.Visible = false
			player:SetAttribute("FreeGiftModalOpen", false)
			if tostring(player:GetAttribute("ActiveModal") or "") ~= "" then
				player:SetAttribute("ActiveModal", "")
			end
		end
		hangarModalState.dailyOpen = wantOpen
		dailyScrim.Visible = wantOpen
		dailyModal.Visible = wantOpen
		player:SetAttribute("DailyRewardsModalOpen", wantOpen)
		if not wantOpen and player:GetAttribute("RequestOpenDailyRewards") == true then
			player:SetAttribute("RequestOpenDailyRewards", false)
		end
		syncRewardModalCards()
		if refreshHUDStatsRef then
			refreshHUDStatsRef()
		end
	end

	local function setFreeGiftOpen(wantOpen: boolean)
		if wantOpen then
			if hangarModalState.dailyOpen then
				setDailyRewardsOpen(false)
			end
			if tostring(player:GetAttribute("ActiveModal") or "") ~= "" then
				player:SetAttribute("ActiveModal", "")
			end
		end
		hangarModalState.freeGiftOpen = wantOpen
		freeGiftScrim.Visible = wantOpen
		freeGiftModal.Visible = wantOpen
		player:SetAttribute("FreeGiftModalOpen", wantOpen)
		syncRewardModalCards()
		if refreshHUDStatsRef then
			refreshHUDStatsRef()
		end
	end

	closeHangarInternalModalsRef = function()
		if hangarModalState.dailyOpen then
			setDailyRewardsOpen(false)
		end
		if hangarModalState.freeGiftOpen then
			setFreeGiftOpen(false)
		end
	end

	makeRedSquareCloseBtn("DailyRewardCloseBtn", 52, 70, dailyModal, function()
		playUiChime(0.96, 0.24)
		setDailyRewardsOpen(false)
	end)
	dailyScrim.Activated:Connect(function()
		setDailyRewardsOpen(false)
	end)
	player:GetAttributeChangedSignal("DailyRewardsModalOpen"):Connect(function()
		if player:GetAttribute("DailyRewardsModalOpen") == false and (hangarModalState.dailyOpen or dailyModal.Visible) then
			setDailyRewardsOpen(false)
		end
	end)

	makeRedSquareCloseBtn("FreeGiftCloseBtn", 50, 70, freeGiftModal, function()
		playUiChime(0.96, 0.24)
		setFreeGiftOpen(false)
	end)
	freeGiftScrim.Activated:Connect(function()
		setFreeGiftOpen(false)
	end)

	hangarRewardsBtn.Activated:Connect(function()
		playUiChime(1.22, 0.30)
		setDailyRewardsOpen(not hangarModalState.dailyOpen)
	end)

	freeGiftBtn.Activated:Connect(function()
		playUiChime(1.24, 0.30)
		setFreeGiftOpen(not hangarModalState.freeGiftOpen)
	end)

	local claimingDaily = false
	dailyClaimBtn.Activated:Connect(function()
		if claimingDaily then
			return
		end
		if isDailyClaimedNow() then
			playUiChime(1.05, 0.22)
			setDailyRewardsOpen(false)
			return
		end
		claimingDaily = true
		playUiChime(1.38, 0.36)
		localDailyClaimedSession = true
		player:SetAttribute("DailyRewardClaimedSession", true)
		syncRewardModalCards()
		task.spawn(function()
			invokeRemoteFunctionSafe("ClaimPlaytimeGift", "ClaimDailyReward")
			claimingDaily = false
			task.wait(0.24)
			if hangarModalState.dailyOpen then
				setDailyRewardsOpen(false)
			elseif refreshHUDStatsRef then
				refreshHUDStatsRef()
			end
		end)
	end)

	local claimingFreeGift = false
	freeGiftClaimBtn.Activated:Connect(function()
		if claimingFreeGift then
			return
		end
		if isFreeGiftClaimedNow() then
			playUiChime(1.05, 0.22)
			setFreeGiftOpen(false)
			return
		end
		claimingFreeGift = true
		playUiChime(1.40, 0.36)
		localFreeGiftClaimedSession = true
		syncRewardModalCards()
		task.spawn(function()
			invokeRemoteFunctionSafe("ClaimPlaytimeGift", "ClaimFreeGift")
			claimingFreeGift = false
			task.wait(0.24)
			if hangarModalState.freeGiftOpen then
				setFreeGiftOpen(false)
			elseif refreshHUDStatsRef then
				refreshHUDStatsRef()
			end
		end)
	end)

	player:GetAttributeChangedSignal("RequestOpenDailyRewards"):Connect(function()
		if player:GetAttribute("RequestOpenDailyRewards") == true then
			setDailyRewardsOpen(true)
		end
	end)
	task.defer(function()
		if player:GetAttribute("RequestOpenDailyRewards") == true then
			setDailyRewardsOpen(true)
		end
	end)

	return {
		hub = hub,
		identityBlock = identityBlock,
		vehicleTitleLbl = vehicleTitleLbl,
		rarityLbl = rarityLbl,
		cashMultLbl = cashMultLbl,
		xpLineLbl = xpLineLbl,
		featuredCardBtn = featuredCardBtn,
		dealTimerLbl = dealTimerLbl,
		hotspotsHost = hotspotsHost,
		hotspots = hotspots,
		cashPill = cashPill,
		hangarCashLbl = hangarCashLbl,
		upgradeStack = upgradeStack,
		upgradeRows = upgradeRows,
		bottomLeftGroup = bottomLeftGroup,
		bottomLeftScale = bottomLeftScale,
		rewardsBadge = rewardsBadge,
		rewardsBadgeLbl = rewardsBadgeLbl,
		freeGiftBtn = freeGiftBtn,
		freeGiftBadge = freeGiftBadge,
		wavePassBtn = wavePassBtn,
		wpTierLbl = wpTierLbl,
		wpBarFill = wpBarFill,
		bottomRightGroup = bottomRightGroup,
		bottomRightScale = bottomRightScale,
		squadWalkBtn = squadWalkBtn,
		squadWalkStroke = squadWalkStroke,
		playBtn = playBtn,
		playBtnScale = playBtnScale,
		playInnerRimStroke = playInnerRimStroke,
		playSubtitle = playSubtitle,
		dailyModal = dailyModal,
		dailyModalScale = dailyModalScale,
		freeGiftModal = freeGiftModal,
		freeGiftModalScale = freeGiftModalScale,
		setDailyRewardsOpen = setDailyRewardsOpen,
		setFreeGiftOpen = setFreeGiftOpen,
		syncRewardModalCards = syncRewardModalCards,
	}
end)()

--------------------------------------------------------------------------------
-- 1. RAZOR-SHARP AAA TACTICAL FPS RETICLE (4x 7px Pure-White Hairlines, 10px Open Gap)
--    + SNAPPY 0.14s X-HITMARKER
--------------------------------------------------------------------------------
local crosshairUi = (function()
	local host = makeFrame(
		"CenterAimingReticle",
		UDim2.fromOffset(64, 64),
		UDim2.new(0.5, 0, 0.5, -layoutCoords.halfTopInsetScaled),
		Vector2.new(0.5, 0.5),
		Color3.new(0, 0, 0),
		1,
		gui
	)
	host.Active = false

	local topTick = makeFrame(
		"TopTick",
		UDim2.fromOffset(2, 7),
		UDim2.new(0.5, 0, 0.5, -5),
		Vector2.new(0.5, 1),
		CROSSHAIR_WHITE,
		0.02,
		host
	)
	topTick.Active = false
	addStroke(topTick, CROSSHAIR_STROKE, 1, 0.18)

	local bottomTick = makeFrame(
		"BottomTick",
		UDim2.fromOffset(2, 7),
		UDim2.new(0.5, 0, 0.5, 5),
		Vector2.new(0.5, 0),
		CROSSHAIR_WHITE,
		0.02,
		host
	)
	bottomTick.Active = false
	addStroke(bottomTick, CROSSHAIR_STROKE, 1, 0.18)

	local leftTick = makeFrame(
		"LeftTick",
		UDim2.fromOffset(7, 2),
		UDim2.new(0.5, -5, 0.5, 0),
		Vector2.new(1, 0.5),
		CROSSHAIR_WHITE,
		0.02,
		host
	)
	leftTick.Active = false
	addStroke(leftTick, CROSSHAIR_STROKE, 1, 0.18)

	local rightTick = makeFrame(
		"RightTick",
		UDim2.fromOffset(7, 2),
		UDim2.new(0.5, 5, 0.5, 0),
		Vector2.new(0, 0.5),
		CROSSHAIR_WHITE,
		0.02,
		host
	)
	rightTick.Active = false
	addStroke(rightTick, CROSSHAIR_STROKE, 1, 0.18)

	local hitmarkerContainer = makeFrame(
		"TacticalXHitmarker",
		UDim2.fromOffset(36, 36),
		UDim2.fromScale(0.5, 0.5),
		Vector2.new(0.5, 0.5),
		Color3.new(0, 0, 0),
		1,
		host
	)
	hitmarkerContainer.Active = false
	hitmarkerContainer.Visible = false

	local hitmarkerScale = Instance.new("UIScale")
	hitmarkerScale.Scale = 1.0
	hitmarkerScale.Parent = hitmarkerContainer

	local hitDiagSpecs = {
		{ name = "HitTickTL", dx = -7, dy = -7, rot = -45 },
		{ name = "HitTickTR", dx = 7, dy = -7, rot = 45 },
		{ name = "HitTickBL", dx = -7, dy = 7, rot = 45 },
		{ name = "HitTickBR", dx = 7, dy = 7, rot = -45 },
	}
	local hitTicks: { Frame } = {}
	for _, spec in ipairs(hitDiagSpecs) do
		local ht = makeFrame(
			spec.name,
			UDim2.fromOffset(2, 8),
			UDim2.new(0.5, spec.dx, 0.5, spec.dy),
			Vector2.new(0.5, 0.5),
			CROSSHAIR_WHITE,
			0,
			hitmarkerContainer
		)
		ht.Rotation = spec.rot
		ht.Active = false
		addStroke(ht, CROSSHAIR_STROKE, 1, 0.18)
		table.insert(hitTicks, ht)
	end

	return {
		host = host,
		topTick = topTick,
		bottomTick = bottomTick,
		leftTick = leftTick,
		rightTick = rightTick,
		ticks = { topTick, bottomTick, leftTick, rightTick },
		hitmarkerContainer = hitmarkerContainer,
		hitmarkerScale = hitmarkerScale,
		hitTicks = hitTicks,
		currentGap = 5.0,
		lastAppliedGapPx = 5,
		shotKick = 0.0,
		lastOnTarget = false,
		hitmarkerStartAt = 0.0,
		hitmarkerExpireAt = 0.0,
		hitmarkerPeakScale = 1.0,
		lastHitmarkerEventAt = -10.0,
	}
end)()

local function triggerGunshotCrosshairKick()
	crosshairUi.shotKick = math.clamp(crosshairUi.shotKick + 4.5, 4.5, 7.0)
end

local function flashTacticalHitmarker(isCrit: boolean, isKill: boolean)
	if player:GetAttribute("InCommandLobby") == true then
		crosshairUi.hitmarkerContainer.Visible = false
		return
	end
	local now = os.clock()
	crosshairUi.lastHitmarkerEventAt = now
	crosshairUi.hitmarkerStartAt = now
	crosshairUi.hitmarkerExpireAt = now + 0.14

	local isPowerHit = isCrit or isKill
	local hitColor = if isKill
		then ACCENT_THREAT
		elseif isCrit then ACCENT_GOLD
		else CROSSHAIR_WHITE
	local peakScale = if isPowerHit then 1.24 else 1.08

	crosshairUi.hitmarkerPeakScale = peakScale
	crosshairUi.hitmarkerScale.Scale = peakScale
	for _, ht in ipairs(crosshairUi.hitTicks) do
		ht.BackgroundColor3 = hitColor
		ht.BackgroundTransparency = 0
	end
	crosshairUi.hitmarkerContainer.Visible = not isAnyModalOrMenuOpen()
end

do
	local boundHitmarkerBEs: { [Instance]: boolean } = {}
	local boundPredictedBEs: { [Instance]: boolean } = {}

	local function bindHitmarkerEvent(inst: Instance)
		if boundHitmarkerBEs[inst] or not inst:IsA("BindableEvent") then
			return
		end
		boundHitmarkerBEs[inst] = true
		inst.Event:Connect(function(arg1: any, arg2: any)
			local isCrit = false
			local isKill = false
			if type(arg1) == "table" then
				isCrit = (arg1.IsCrit == true) or (arg1.IsWeakpointCrit == true) or (arg1.Crit == true)
				isKill = (arg1.IsKill == true) or (arg1.Killed == true) or (arg1.Kill == true)
			else
				isCrit = (arg1 == true)
				isKill = (arg2 == true)
			end
			triggerGunshotCrosshairKick()
			flashTacticalHitmarker(isCrit, isKill)
		end)
	end

	local function bindPredictedImpactEvent(inst: Instance)
		if boundPredictedBEs[inst] or not inst:IsA("BindableEvent") then
			return
		end
		boundPredictedBEs[inst] = true
		inst.Event:Connect(function(payload: any)
			if type(payload) ~= "table" then
				return
			end
			if payload.Kind == "WeaponFire" then
				triggerGunshotCrosshairKick()
				if payload.HitAlien == true then
					local isCrit = (payload.IsWeakpointCrit == true) or (payload.IsCrit == true)
					local isKill = (payload.IsKill == true)
					task.defer(function()
						if (os.clock() - crosshairUi.lastHitmarkerEventAt) > 0.04 then
							flashTacticalHitmarker(isCrit, isKill)
						end
					end)
				end
			end
		end)
	end

	local existingHitBE = SoundService:FindFirstChild("WODClientHitmarker")
	if not (existingHitBE and existingHitBE:IsA("BindableEvent")) then
		local created = Instance.new("BindableEvent")
		created.Name = "WODClientHitmarker"
		created.Parent = SoundService
		existingHitBE = created
	end
	if existingHitBE then
		bindHitmarkerEvent(existingHitBE)
	end

	local existingPredBE = SoundService:FindFirstChild("WODClientPredictedImpact")
	if existingPredBE then
		bindPredictedImpactEvent(existingPredBE)
	end

	SoundService.ChildAdded:Connect(function(ch: Instance)
		if ch.Name == "WODClientHitmarker" then
			bindHitmarkerEvent(ch)
		elseif ch.Name == "WODClientPredictedImpact" then
			bindPredictedImpactEvent(ch)
		end
	end)
end

player:GetAttributeChangedSignal("TriggerFireWeapon"):Connect(triggerGunshotCrosshairKick)
player:GetAttributeChangedSignal("LastWeakpointCritClock"):Connect(function()
	local clk = tonumber(player:GetAttribute("LastWeakpointCritClock")) or 0
	if clk > 0 then
		flashTacticalHitmarker(true, false)
	end
end)
player:GetAttributeChangedSignal("LastAlienKillClock"):Connect(function()
	local clk = tonumber(player:GetAttribute("LastAlienKillClock")) or 0
	if clk > 0 then
		flashTacticalHitmarker(true, true)
	end
end)

--------------------------------------------------------------------------------
-- 1B. DIRECTIONAL DAMAGE INDICATOR ARC (115px Radius, 0.65s Fade) + 0.22s EDGE VIGNETTE
--------------------------------------------------------------------------------
local DAMAGE_ARC_RADIUS_PX = 115
local DAMAGE_ARC_DURATION = 0.65
local DAMAGE_VIGNETTE_DURATION = 0.22
local DAMAGE_ARC_POOL_SIZE = 3

type DamageArcSlot = {
	ringFrame: Frame,
	arcHead: Frame,
	segments: { Frame },
	strokes: { UIStroke },
	active: boolean,
	startAt: number,
	worldPos: Vector3?,
	fallbackAngleDeg: number,
}

local damageFeedbackUi = (function()
	local edgeVignette = makeFrame(
		"MonsterHitEdgeVignette",
		UDim2.new(1, 0, 1, 96),
		UDim2.fromOffset(0, -96),
		Vector2.new(0, 0),
		Color3.new(0, 0, 0),
		1,
		gui
	)
	edgeVignette.Active = false
	edgeVignette.ZIndex = 1
	local edgeStroke = addStroke(edgeVignette, ACCENT_THREAT, 18, 1.0)

	local arcLayer = makeFrame(
		"DirectionalDamageArcHost",
		UDim2.fromOffset(264, 264),
		UDim2.new(0.5, 0, 0.5, -layoutCoords.halfTopInsetScaled),
		Vector2.new(0.5, 0.5),
		Color3.new(0, 0, 0),
		1,
		gui
	)
	arcLayer.Active = false
	arcLayer.ZIndex = 4

	local slots: { DamageArcSlot } = {}
	local CRIMSON_CORE = Color3.fromRGB(252, 165, 165)

	for idx = 1, DAMAGE_ARC_POOL_SIZE do
		local ringFrame = makeFrame(
			"DamageArcSlot_" .. tostring(idx),
			UDim2.fromOffset(264, 264),
			UDim2.fromScale(0.5, 0.5),
			Vector2.new(0.5, 0.5),
			Color3.new(0, 0, 0),
			1,
			arcLayer
		)
		ringFrame.Active = false
		ringFrame.Visible = false

		local arcHead = makeFrame(
			"CrimsonChevronArc",
			UDim2.fromOffset(56, 20),
			UDim2.new(0.5, 0, 0.5, -DAMAGE_ARC_RADIUS_PX),
			Vector2.new(0.5, 0.5),
			Color3.new(0, 0, 0),
			1,
			ringFrame
		)
		arcHead.Active = false

		local segments: { Frame } = {}
		local strokes: { UIStroke } = {}

		local segSpecs = {
			{ name = "ArcWingOuterL", w = 18, h = 3, dx = -16, dy = 4, rot = -22, col = ACCENT_THREAT },
			{ name = "ArcWingInnerL", w = 16, h = 3, dx = -6, dy = 1, rot = -9, col = ACCENT_THREAT },
			{ name = "ArcWingInnerR", w = 16, h = 3, dx = 6, dy = 1, rot = 9, col = ACCENT_THREAT },
			{ name = "ArcWingOuterR", w = 18, h = 3, dx = 16, dy = 4, rot = 22, col = ACCENT_THREAT },
			{ name = "ChevronTipL", w = 10, h = 2, dx = -3, dy = -5, rot = -36, col = CRIMSON_CORE },
			{ name = "ChevronTipR", w = 10, h = 2, dx = 3, dy = -5, rot = 36, col = CRIMSON_CORE },
		}

		for _, sp in ipairs(segSpecs) do
			local seg = makeFrame(
				sp.name,
				UDim2.fromOffset(sp.w, sp.h),
				UDim2.new(0.5, sp.dx, 0.5, sp.dy),
				Vector2.new(0.5, 0.5),
				sp.col,
				0,
				arcHead
			)
			seg.Rotation = sp.rot
			seg.Active = false
			addCorner(seg, 2)
			local st = addStroke(seg, CROSSHAIR_STROKE, 1, 0.35)
			table.insert(segments, seg)
			table.insert(strokes, st)
		end

		table.insert(slots, {
			ringFrame = ringFrame,
			arcHead = arcHead,
			segments = segments,
			strokes = strokes,
			active = false,
			startAt = -10.0,
			worldPos = nil,
			fallbackAngleDeg = 0.0,
		})
	end

	return {
		edgeVignette = edgeVignette,
		edgeStroke = edgeStroke,
		arcLayer = arcLayer,
		slots = slots,
		vignetteStartAt = -10.0,
		lastHandledHitClock = tonumber(player:GetAttribute("LastHitClock")) or -1.0,
		nextSlotCursor = 1,
	}
end)()

local function computeHitDirectionAngleDeg(sourceWorldPos: Vector3): number
	local cam = Workspace.CurrentCamera
	if not cam then
		return 0.0
	end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local refPos = if root then root.Position else cam.CFrame.Position

	local dx = sourceWorldPos.X - refPos.X
	local dz = sourceWorldPos.Z - refPos.Z
	if (dx * dx + dz * dz) < 0.001 then
		return 0.0
	end

	local cLook = cam.CFrame.LookVector
	local flatLen = math.sqrt(cLook.X * cLook.X + cLook.Z * cLook.Z)
	local fx = if flatLen > 0.01 then (cLook.X / flatLen) else 0.0
	local fz = if flatLen > 0.01 then (cLook.Z / flatLen) else -1.0
	local rx = -fz
	local rz = fx

	local fwdDot = dx * fx + dz * fz
	local rightDot = dx * rx + dz * rz
	return math.deg(math.atan2(rightDot, fwdDot))
end

local function triggerDirectionalDamageFeedback()
	local hitClock = tonumber(player:GetAttribute("LastHitClock"))
	if not hitClock or hitClock <= 0 or hitClock == damageFeedbackUi.lastHandledHitClock then
		return
	end
	damageFeedbackUi.lastHandledHitClock = hitClock
	if isAnyModalOrMenuOpen() or player:GetAttribute("InCommandLobby") == true then
		return
	end

	local now = os.clock()
	damageFeedbackUi.vignetteStartAt = now
	damageFeedbackUi.edgeStroke.Transparency = 0.55

	local rawFromPos = player:GetAttribute("LastHitFromWorldPos")
	local hitWorldPos: Vector3? = if typeof(rawFromPos) == "Vector3" then rawFromPos else nil
	local initAngle = if hitWorldPos then computeHitDirectionAngleDeg(hitWorldPos) else 180.0

	local chosenSlot: DamageArcSlot? = nil
	if hitWorldPos then
		for _, sl in ipairs(damageFeedbackUi.slots) do
			if sl.active and sl.worldPos then
				local existingAng = computeHitDirectionAngleDeg(sl.worldPos)
				local diff = math.abs(((initAngle - existingAng + 180) % 360) - 180)
				if diff <= 22.0 then
					chosenSlot = sl
					break
				end
			end
		end
	end
	if not chosenSlot then
		for _, sl in ipairs(damageFeedbackUi.slots) do
			if not sl.active then
				chosenSlot = sl
				break
			end
		end
	end
	if not chosenSlot then
		local idx = damageFeedbackUi.nextSlotCursor
		damageFeedbackUi.nextSlotCursor = (idx % DAMAGE_ARC_POOL_SIZE) + 1
		chosenSlot = damageFeedbackUi.slots[idx]
	end

	if chosenSlot then
		chosenSlot.active = true
		chosenSlot.startAt = now
		chosenSlot.worldPos = hitWorldPos
		chosenSlot.fallbackAngleDeg = initAngle
		chosenSlot.ringFrame.Rotation = initAngle
		chosenSlot.arcHead.Position = UDim2.new(0.5, 0, 0.5, -(DAMAGE_ARC_RADIUS_PX - 5))
		for i, seg in ipairs(chosenSlot.segments) do
			seg.BackgroundTransparency = 0.04
			chosenSlot.strokes[i].Transparency = 0.28
		end
		chosenSlot.ringFrame.Visible = true
	end
end

player:GetAttributeChangedSignal("LastHitClock"):Connect(triggerDirectionalDamageFeedback)

--------------------------------------------------------------------------------
-- 2. TOP-CENTER COMBAT OBJECTIVE BAR (`WaveThreatBar`, `#243246` Rounded Slate Capsule)
--    + RAID BOSS HEADER CARD (`RaidBossHeaderCard`) + TOP-RIGHT COMBAT WALLET PILL
--------------------------------------------------------------------------------
local WAVE_BAR_W, WAVE_BAR_H = 420, 50
local BOSS_BAR_W, BOSS_BAR_H = 420, 60

local waveUi = (function()
	local bar = makeFrame(
		"WaveThreatBar",
		UDim2.fromOffset(WAVE_BAR_W, WAVE_BAR_H),
		UDim2.new(0.5, 0, 0, 8),
		Vector2.new(0.5, 0),
		SURFACE_PRIMARY,
		SURFACE_TRANS,
		gui
	)
	addCorner(bar, 14)
	local barStroke = addStroke(bar, BORDER_SUBTLE, 1.8, 0.12)
	do
		local topGloss = makeFrame(
			"TopEdgeGloss",
			UDim2.new(1, -24, 0, 2),
			UDim2.fromOffset(12, 2),
			Vector2.zero,
			Color3.fromRGB(190, 214, 246),
			0.72,
			bar
		)
		setNonInteractiveChild(topGloss)
		addCorner(topGloss, 1)
	end

	local waveBadge = makeFrame(
		"WaveBadge",
		UDim2.fromOffset(80, 28),
		UDim2.fromOffset(8, 6),
		Vector2.zero,
		ACCENT_GOLD,
		0,
		bar
	)
	addCorner(waveBadge, 9)
	addStroke(waveBadge, BORDER_DARK, 1.4, 0.12)

	local waveBadgeLabel = makeLabel(
		"WaveNumberLabel",
		"WAVE 1",
		UDim2.new(1, -6, 1, 0),
		UDim2.fromOffset(3, 0),
		Enum.Font.GothamBlack,
		13,
		DARK_INK,
		Enum.TextXAlignment.Center,
		waveBadge
	)
	waveBadgeLabel.TextScaled = true
	local waveBadgeTc = Instance.new("UITextSizeConstraint")
	waveBadgeTc.MinTextSize = 10
	waveBadgeTc.MaxTextSize = 13
	waveBadgeTc.Parent = waveBadgeLabel

	local statusLabel = makeLabel(
		"ThreatStatusLabel",
		"RECON PATROL",
		UDim2.new(1, -176, 0, 28),
		UDim2.fromOffset(96, 6),
		Enum.Font.GothamBlack,
		15,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		bar
	)
	statusLabel.TextTruncate = Enum.TextTruncate.AtEnd
	statusLabel.TextScaled = true
	addTextStroke(statusLabel, 1.6)
	do
		local stTc = Instance.new("UITextSizeConstraint")
		stTc.MinTextSize = 11
		stTc.MaxTextSize = 15
		stTc.Parent = statusLabel
	end

	local escapeObjectiveLabel = makeLabel(
		"EscapeObjectiveLabel",
		"STEP 1: SHOOT OR TAP THE RED CELL CORE!",
		UDim2.new(1, -20, 0, 19),
		UDim2.fromOffset(10, 29),
		Enum.Font.GothamBlack,
		13,
		ESCAPE_EMERALD_BRIGHT,
		Enum.TextXAlignment.Left,
		bar
	)
	escapeObjectiveLabel.Visible = false
	escapeObjectiveLabel.TextScaled = true
	addTextStroke(escapeObjectiveLabel, 1.4)
	do
		local escTc = Instance.new("UITextSizeConstraint")
		escTc.MinTextSize = 10
		escTc.MaxTextSize = 13
		escTc.Parent = escapeObjectiveLabel
	end

	local counterLabel = makeLabel(
		"AlienCounterLabel",
		"0 / 6",
		UDim2.fromOffset(72, 28),
		UDim2.new(1, -12, 0, 6),
		Enum.Font.GothamBlack,
		16,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Right,
		bar
	)
	counterLabel.AnchorPoint = Vector2.new(1, 0)
	addTextStroke(counterLabel, 1.6)

	local progressTrack = makeFrame(
		"WaveProgressTrack",
		UDim2.new(1, -20, 0, 6),
		UDim2.new(0, 10, 1, -10),
		Vector2.zero,
		SURFACE_TRACK,
		0.05,
		bar
	)
	progressTrack.ClipsDescendants = true
	addCorner(progressTrack, 3)

	local progressFill = makeFrame(
		"WaveProgressFill",
		UDim2.fromScale(0.05, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		ACCENT_GOLD,
		0,
		progressTrack
	)
	addCorner(progressFill, 3)

	local bossCard = makeFrame(
		"RaidBossHeaderCard",
		UDim2.fromOffset(BOSS_BAR_W, BOSS_BAR_H),
		UDim2.new(0.5, 0, 0, 62),
		Vector2.new(0.5, 0),
		SURFACE_PRIMARY,
		SURFACE_TRANS,
		gui
	)
	bossCard.Visible = false
	addCorner(bossCard, 14)
	local bossCardStroke = addStroke(bossCard, BORDER_DARK, 2.0, 0.08)

	local bossTitleLabel = makeLabel(
		"RaidBossTitleLabel",
		"ALIEN HIVE COMMANDER",
		UDim2.new(1, -134, 0, 18),
		UDim2.fromOffset(12, 6),
		Enum.Font.GothamBlack,
		13,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		bossCard
	)
	bossTitleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	addTextStroke(bossTitleLabel, 1.5)

	local bossPhaseLabel = makeLabel(
		"RaidBossPhaseCalloutLabel",
		"950 / 950",
		UDim2.fromOffset(114, 18),
		UDim2.new(1, -10, 0, 6),
		Enum.Font.GothamBold,
		11,
		TEXT_MUTED,
		Enum.TextXAlignment.Right,
		bossCard
	)
	bossPhaseLabel.AnchorPoint = Vector2.new(1, 0)
	bossPhaseLabel.TextTruncate = Enum.TextTruncate.AtEnd

	local bossShieldTrack = makeFrame(
		"BossShieldTrack",
		UDim2.new(1, -24, 0, 5),
		UDim2.fromOffset(12, 28),
		Vector2.zero,
		SURFACE_TRACK,
		0.08,
		bossCard
	)
	bossShieldTrack.ClipsDescendants = true
	addCorner(bossShieldTrack, 3)

	local bossShieldTrail = makeFrame("BossShieldTrailFill", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Vector2.zero, TEXT_PRIMARY, 0.55, bossShieldTrack)
	addCorner(bossShieldTrail, 3)

	local bossShieldFill = makeFrame("BossShieldFill", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Vector2.zero, SILVER_SHIELD, 0, bossShieldTrack)
	addCorner(bossShieldFill, 3)

	local bossArmorTrack = makeFrame(
		"BossArmorTrack",
		UDim2.new(1, -24, 0, 11),
		UDim2.fromOffset(12, 38),
		Vector2.zero,
		SURFACE_TRACK,
		0.06,
		bossCard
	)
	bossArmorTrack.ClipsDescendants = true
	addCorner(bossArmorTrack, 6)

	local bossArmorTrail = makeFrame("BossArmorTrailFill", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Vector2.zero, TEXT_PRIMARY, 0.52, bossArmorTrack)
	addCorner(bossArmorTrail, 6)

	local bossArmorFill = makeFrame("BossArmorFill", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Vector2.zero, ACCENT_THREAT, 0, bossArmorTrack)
	addCorner(bossArmorFill, 6)

	-- Top-Right Clean Rounded Slate `$` Cash + Cores Pill (Above Combat Circular Radar!)
	local combatWalletPill = makeFrame(
		"CombatTopRightWalletPill",
		UDim2.fromOffset(0, 34),
		UDim2.new(1, -16, 0, 8),
		Vector2.new(1, 0),
		SURFACE_DARK_PILL,
		0.08,
		gui
	)
	combatWalletPill.AutomaticSize = Enum.AutomaticSize.X
	combatWalletPill.Visible = false
	addCorner(combatWalletPill, 17)
	addStroke(combatWalletPill, BORDER_SUBTLE, 1.6, 0.14)
	do
		local cwPad = Instance.new("UIPadding")
		cwPad.PaddingLeft = UDim.new(0, 10)
		cwPad.PaddingRight = UDim.new(0, 12)
		cwPad.Parent = combatWalletPill

		local cwLayout = Instance.new("UIListLayout")
		cwLayout.FillDirection = Enum.FillDirection.Horizontal
		cwLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		cwLayout.Padding = UDim.new(0, 7)
		cwLayout.SortOrder = Enum.SortOrder.LayoutOrder
		cwLayout.Parent = combatWalletPill
	end

	local cwScale = Instance.new("UIScale")
	cwScale.Scale = 1.0
	cwScale.Parent = combatWalletPill

	local cwBill = makeDollarBillIcon(combatWalletPill, UDim2.fromOffset(0, 0), Vector2.zero, 6, 0.85)
	cwBill.LayoutOrder = 1

	local combatCashLbl = makeLabel(
		"CombatCashLabel",
		"$350",
		UDim2.fromOffset(0, 20),
		UDim2.fromOffset(0, 0),
		Enum.Font.FredokaOne,
		15,
		TEXT_CASH_LIME,
		Enum.TextXAlignment.Left,
		combatWalletPill
	)
	combatCashLbl.LayoutOrder = 2
	combatCashLbl.AutomaticSize = Enum.AutomaticSize.X
	addTextStroke(combatCashLbl, 1.5)

	local cwSep = makeFrame("Sep", UDim2.fromOffset(1, 14), UDim2.fromOffset(0, 0), Vector2.zero, BORDER_SUBTLE, 0.25, combatWalletPill)
	cwSep.LayoutOrder = 3

	local cwCorePip = makeFrame("CoreDiamond", UDim2.fromOffset(8, 8), UDim2.fromOffset(0, 0), Vector2.zero, ACCENT_SHIELD, 0, combatWalletPill)
	cwCorePip.LayoutOrder = 4
	cwCorePip.Rotation = 45
	addCorner(cwCorePip, 2)

	local combatCoresLbl = makeLabel(
		"CombatCoresLabel",
		"0",
		UDim2.fromOffset(0, 20),
		UDim2.fromOffset(0, 0),
		Enum.Font.GothamBlack,
		13,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		combatWalletPill
	)
	combatCoresLbl.LayoutOrder = 5
	combatCoresLbl.AutomaticSize = Enum.AutomaticSize.X
	addTextStroke(combatCoresLbl, 1.4)

	-- Touch Combat Utility Pills (`REWARDS` & `MENU`)
	local combatTouchUtilityBar = makeFrame(
		"CombatTouchUtilityBar",
		UDim2.fromOffset(0, 32),
		UDim2.new(1, -16, 0, 178),
		Vector2.new(1, 0),
		Color3.new(0, 0, 0),
		1,
		gui
	)
	combatTouchUtilityBar.AutomaticSize = Enum.AutomaticSize.X
	combatTouchUtilityBar.Visible = false
	do
		local ctuLayout = Instance.new("UIListLayout")
		ctuLayout.FillDirection = Enum.FillDirection.Horizontal
		ctuLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
		ctuLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		ctuLayout.Padding = UDim.new(0, 6)
		ctuLayout.SortOrder = Enum.SortOrder.LayoutOrder
		ctuLayout.Parent = combatTouchUtilityBar
	end

	local function makeTouchUtilityPill(btnName: string, order: number, widthPx: number, labelTxt: string, onClick: () -> ()): TextButton
		local uBtn = Instance.new("TextButton")
		uBtn.Name = btnName
		uBtn.LayoutOrder = order
		uBtn.Size = UDim2.fromOffset(widthPx, 30)
		uBtn.BackgroundColor3 = SURFACE_PRIMARY
		uBtn.BackgroundTransparency = 0.08
		uBtn.BorderSizePixel = 0
		uBtn.AutoButtonColor = false
		uBtn.Selectable = true
		uBtn.Font = Enum.Font.GothamBlack
		uBtn.Text = labelTxt
		uBtn.TextSize = 11
		uBtn.TextColor3 = TEXT_PRIMARY
		uBtn.Parent = combatTouchUtilityBar
		addCorner(uBtn, 10)
		addStroke(uBtn, BORDER_DARK, 1.6, 0.1)
		addTextStroke(uBtn, 1.2)
		uBtn.Activated:Connect(onClick)
		return uBtn
	end

	local touchRewardsBtn = makeTouchUtilityPill("TouchRewardsPill", 1, 78, "REWARDS", requestOpenAwardsHub)
	local touchRewardsBadge = makeFrame(
		"TouchUnclaimedBadge",
		UDim2.fromOffset(18, 18),
		UDim2.new(1, 3, 0, -5),
		Vector2.new(1, 0),
		ACCENT_THREAT,
		0,
		touchRewardsBtn
	)
	touchRewardsBadge.Visible = false
	touchRewardsBadge.ZIndex = touchRewardsBtn.ZIndex + 3
	addCorner(touchRewardsBadge, 9)
	addStroke(touchRewardsBadge, BORDER_DARK, 1.4, 0.0)
	local touchRewardsBadgeLbl = makeLabel(
		"CountText",
		"0",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Enum.Font.GothamBlack,
		10,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Center,
		touchRewardsBadge
	)
	touchRewardsBadgeLbl.ZIndex = touchRewardsBadge.ZIndex + 1

	makeTouchUtilityPill("TouchMenuPill", 2, 62, "MENU", function()
		triggerQuickAction("Settings")
	end)

	return {
		bar = bar,
		barStroke = barStroke,
		waveBadge = waveBadge,
		waveBadgeLabel = waveBadgeLabel,
		statusLabel = statusLabel,
		escapeObjectiveLabel = escapeObjectiveLabel,
		progressFill = progressFill,
		counterLabel = counterLabel,
		bossCard = bossCard,
		bossCardStroke = bossCardStroke,
		bossTitleLabel = bossTitleLabel,
		bossPhaseLabel = bossPhaseLabel,
		bossShieldTrail = bossShieldTrail,
		bossShieldFill = bossShieldFill,
		bossArmorTrail = bossArmorTrail,
		bossArmorFill = bossArmorFill,
		combatWalletPill = combatWalletPill,
		cwScale = cwScale,
		combatCashLbl = combatCashLbl,
		combatCoresLbl = combatCoresLbl,
		combatTouchUtilityBar = combatTouchUtilityBar,
		touchRewardsBadge = touchRewardsBadge,
		touchRewardsBadgeLbl = touchRewardsBadgeLbl,
	}
end)()

--------------------------------------------------------------------------------
-- 2B. LOBBY SQUAD BOOTH PARTY SIZE MODAL (`SquadBoothPartyModal`, `460x292px`)
--     & LIVE LAUNCH COUNTDOWN CARD (`SquadLaunchCountdownCard`, `424x118px`)
--------------------------------------------------------------------------------
local CORAL_RIM = Color3.fromRGB(244, 63, 94)
local CORAL_RIM_HOVER = Color3.fromRGB(251, 113, 133)
local CORAL_SURFACE = Color3.fromRGB(68, 28, 38)
local CORAL_SURFACE_HOVER = Color3.fromRGB(88, 36, 48)
local CORAL_TEXT = Color3.fromRGB(254, 205, 211)
local EMERALD_CTA = Color3.fromRGB(16, 185, 129)
local EMERALD_CTA_HOVER = Color3.fromRGB(52, 211, 153)
local EMERALD_BADGE_BG = Color3.fromRGB(16, 62, 48)
local AMBER_BADGE_BG = Color3.fromRGB(56, 44, 20)
local SQUAD_MODAL_W, SQUAD_MODAL_H = 460, 292
local SQUAD_CARD_W, SQUAD_CARD_H = 424, 118

local squadBoothUi = (function()
	local modalScrim = Instance.new("TextButton")
	modalScrim.Name = "SquadBoothModalScrim"
	modalScrim.Size = UDim2.new(1, 0, 1, 140)
	modalScrim.Position = UDim2.fromOffset(0, -70)
	modalScrim.BackgroundColor3 = Color3.fromRGB(5, 7, 11)
	modalScrim.BackgroundTransparency = 0.44
	modalScrim.BorderSizePixel = 0
	modalScrim.AutoButtonColor = false
	modalScrim.Selectable = false
	modalScrim.Text = ""
	modalScrim.Visible = false
	modalScrim.ZIndex = 38
	modalScrim.Parent = gui

	local partyModal = makeFrame(
		"SquadBoothPartyModal",
		UDim2.fromOffset(SQUAD_MODAL_W, SQUAD_MODAL_H),
		UDim2.new(0.5, 0, 0.5, -layoutCoords.halfTopInsetScaled),
		Vector2.new(0.5, 0.5),
		SURFACE_MODAL,
		0,
		gui
	)
	partyModal.Active = true
	partyModal.Visible = false
	partyModal.ZIndex = 40
	addCorner(partyModal, 18)
	local partyModalStroke = addStroke(partyModal, BORDER_DARK, 2.8, 0.0)

	local modalTitle = makeLabel(
		"SquadPodHeaderTitle",
		"SQUAD POD #1",
		UDim2.new(1, -28, 0, 28),
		UDim2.fromOffset(14, 12),
		Enum.Font.FredokaOne,
		24,
		ACCENT_GOLD_HOVER,
		Enum.TextXAlignment.Center,
		partyModal
	)
	modalTitle.ZIndex = 41
	addTextStroke(modalTitle, 2.0)

	local modalSubtitle = makeLabel(
		"SquadPodHeaderSubtitle",
		"HOW MANY DEFENDERS CAN JOIN?",
		UDim2.new(1, -28, 0, 18),
		UDim2.fromOffset(14, 42),
		Enum.Font.GothamBlack,
		13,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Center,
		partyModal
	)
	modalSubtitle.TextScaled = true
	modalSubtitle.ZIndex = 41
	addTextStroke(modalSubtitle, 1.3)
	do
		local subTc = Instance.new("UITextSizeConstraint")
		subTc.MinTextSize = 10
		subTc.MaxTextSize = 13
		subTc.Parent = modalSubtitle
	end

	local gridHost = makeFrame(
		"PartySizeChoiceGrid",
		UDim2.new(1, -32, 0, 132),
		UDim2.fromOffset(16, 70),
		Vector2.zero,
		Color3.new(0, 0, 0),
		1,
		partyModal
	)
	gridHost.ZIndex = 41

	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.new(0.5, -6, 0, 60)
	gridLayout.CellPadding = UDim2.fromOffset(12, 12)
	gridLayout.FillDirection = Enum.FillDirection.Horizontal
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = gridHost

	local PARTY_CHOICES = {
		{ count = 1, title = "1 PLAYER", tag = "SOLO" },
		{ count = 2, title = "2 PLAYERS", tag = "DUO" },
		{ count = 3, title = "3 PLAYERS", tag = "TRIO" },
		{ count = 4, title = "4 PLAYERS", tag = "SQUAD" },
	}

	local choiceButtons: { TextButton } = {}
	for idx, item in ipairs(PARTY_CHOICES) do
		local cBtn = Instance.new("TextButton")
		cBtn.Name = "PartySizeBtn_" .. tostring(item.count)
		cBtn.LayoutOrder = idx
		cBtn.BackgroundColor3 = SURFACE_BUTTON
		cBtn.BorderSizePixel = 0
		cBtn.AutoButtonColor = false
		cBtn.Selectable = true
		cBtn.Text = ""
		cBtn.ZIndex = 42
		cBtn.Parent = gridHost
		addCorner(cBtn, 12)
		local cStroke = addStroke(cBtn, BORDER_DARK, 1.8, 0.08)

		local numBadge = makeFrame(
			"CountBadge",
			UDim2.fromOffset(36, 38),
			UDim2.new(0, 11, 0.5, 0),
			Vector2.new(0, 0.5),
			ACCENT_GOLD,
			0,
			cBtn
		)
		numBadge.ZIndex = 43
		addCorner(numBadge, 8)

		local numLbl = makeLabel("CountNum", tostring(item.count), UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Enum.Font.FredokaOne, 20, DARK_INK, Enum.TextXAlignment.Center, numBadge)
		numLbl.ZIndex = 44

		local mainLbl = makeLabel("ChoiceTitle", item.title, UDim2.new(1, -60, 0, 22), UDim2.fromOffset(56, 10), Enum.Font.GothamBlack, 15, TEXT_PRIMARY, Enum.TextXAlignment.Left, cBtn)
		mainLbl.TextScaled = true
		mainLbl.ZIndex = 43
		local mainTc = Instance.new("UITextSizeConstraint")
		mainTc.MinTextSize = 12
		mainTc.MaxTextSize = 15
		mainTc.Parent = mainLbl

		local tagLbl = makeLabel("ChoiceSubTag", item.tag, UDim2.new(1, -60, 0, 16), UDim2.fromOffset(56, 33), Enum.Font.GothamBold, 11, ACCENT_GOLD_HOVER, Enum.TextXAlignment.Left, cBtn)
		tagLbl.ZIndex = 43

		local function setChoiceHovered(hov: boolean)
			cBtn.BackgroundColor3 = if hov then SURFACE_BUTTON_HOVER else SURFACE_BUTTON
			cStroke.Color = if hov then ACCENT_GOLD_HOVER else BORDER_DARK
			cStroke.Thickness = if hov then 2.2 else 1.8
		end
		cBtn.MouseEnter:Connect(function()
			setChoiceHovered(true)
		end)
		cBtn.MouseLeave:Connect(function()
			setChoiceHovered(false)
		end)
		cBtn.SelectionGained:Connect(function()
			setChoiceHovered(true)
		end)
		cBtn.SelectionLost:Connect(function()
			setChoiceHovered(false)
		end)

		local targetMax = item.count
		cBtn.Activated:Connect(function()
			local bId = math.max(1, getEffectiveSquadBoothId())
			fireConfigureSquadBooth(bId, targetMax)
		end)

		table.insert(choiceButtons, cBtn)
	end

	local leaveModalBtn = Instance.new("TextButton")
	leaveModalBtn.Name = "LeaveBoothModalBtn"
	leaveModalBtn.Size = UDim2.new(1, -32, 0, 48)
	leaveModalBtn.Position = UDim2.fromOffset(16, 224)
	leaveModalBtn.BackgroundColor3 = ACCENT_CLOSE_RED
	leaveModalBtn.BorderSizePixel = 0
	leaveModalBtn.AutoButtonColor = false
	leaveModalBtn.Selectable = true
	leaveModalBtn.Font = Enum.Font.FredokaOne
	leaveModalBtn.Text = "LEAVE BOOTH"
	leaveModalBtn.TextSize = 18
	leaveModalBtn.TextColor3 = TEXT_PRIMARY
	leaveModalBtn.ZIndex = 42
	leaveModalBtn.Parent = partyModal
	addCorner(leaveModalBtn, 12)
	addStroke(leaveModalBtn, BORDER_DARK, 2.0, 0.0)
	addTextStroke(leaveModalBtn, 1.6)
	leaveModalBtn.Activated:Connect(function()
		local bId = math.max(1, getEffectiveSquadBoothId())
		fireLeaveSquadBooth(bId)
	end)

	choiceButtons[1].NextSelectionRight = choiceButtons[2]
	choiceButtons[1].NextSelectionDown = choiceButtons[3]
	choiceButtons[2].NextSelectionLeft = choiceButtons[1]
	choiceButtons[2].NextSelectionDown = choiceButtons[4]
	choiceButtons[3].NextSelectionRight = choiceButtons[4]
	choiceButtons[3].NextSelectionUp = choiceButtons[1]
	choiceButtons[3].NextSelectionDown = leaveModalBtn
	choiceButtons[4].NextSelectionLeft = choiceButtons[3]
	choiceButtons[4].NextSelectionUp = choiceButtons[2]
	choiceButtons[4].NextSelectionDown = leaveModalBtn
	leaveModalBtn.NextSelectionUp = choiceButtons[3]

	local countdownCard = makeFrame(
		"SquadLaunchCountdownCard",
		UDim2.fromOffset(SQUAD_CARD_W, SQUAD_CARD_H),
		UDim2.new(0.5, 0, 0, 10),
		Vector2.new(0.5, 0),
		SURFACE_MODAL,
		0.02,
		gui
	)
	countdownCard.Visible = false
	countdownCard.ZIndex = 24
	addCorner(countdownCard, 16)
	local countdownCardStroke = addStroke(countdownCard, BORDER_DARK, 2.4, 0.0)

	local cardTopSpine = makeFrame("CountdownTopSpine", UDim2.new(1, -24, 0, 3), UDim2.fromOffset(12, 3), Vector2.zero, ACCENT_GOLD, 0, countdownCard)
	cardTopSpine.ZIndex = 25
	addCorner(cardTopSpine, 2)

	local cardStatusLbl = makeLabel(
		"SquadPodStatusLabel",
		"SQUAD POD #1  |  PLAYERS: 1 / 4",
		UDim2.new(1, -112, 0, 20),
		UDim2.fromOffset(14, 10),
		Enum.Font.GothamBlack,
		14,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		countdownCard
	)
	cardStatusLbl.TextScaled = true
	cardStatusLbl.ZIndex = 25
	addTextStroke(cardStatusLbl, 1.4)
	do
		local stTc = Instance.new("UITextSizeConstraint")
		stTc.MinTextSize = 11
		stTc.MaxTextSize = 14
		stTc.Parent = cardStatusLbl
	end

	local pipsHost = makeFrame("PlayerSlotPipsHost", UDim2.fromOffset(84, 16), UDim2.new(1, -14, 0, 12), Vector2.new(1, 0), Color3.new(0, 0, 0), 1, countdownCard)
	pipsHost.ZIndex = 25
	do
		local pipsLayout = Instance.new("UIListLayout")
		pipsLayout.FillDirection = Enum.FillDirection.Horizontal
		pipsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
		pipsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		pipsLayout.Padding = UDim.new(0, 5)
		pipsLayout.SortOrder = Enum.SortOrder.LayoutOrder
		pipsLayout.Parent = pipsHost
	end

	local slotPips: { { frame: Frame, stroke: UIStroke } } = {}
	for sIdx = 1, 4 do
		local pip = makeFrame("PlayerSlotPip_" .. tostring(sIdx), UDim2.fromOffset(16, 10), UDim2.fromOffset(0, 0), Vector2.zero, SURFACE_TRACK, 0, pipsHost)
		pip.LayoutOrder = sIdx
		pip.ZIndex = 26
		addCorner(pip, 5)
		local pSt = addStroke(pip, BORDER_SLATE, 1, 0.15)
		table.insert(slotPips, { frame = pip, stroke = pSt })
	end

	local countdownBadge = makeFrame("CountdownTimerBadge", UDim2.new(1, -24, 0, 32), UDim2.fromOffset(12, 35), Vector2.zero, AMBER_BADGE_BG, 0.05, countdownCard)
	countdownBadge.ZIndex = 25
	addCorner(countdownBadge, 8)
	local countdownBadgeStroke = addStroke(countdownBadge, ACCENT_GOLD, 1.4, 0.15)

	local countdownBadgeScale = Instance.new("UIScale")
	countdownBadgeScale.Scale = 1.0
	countdownBadgeScale.Parent = countdownBadge

	local countdownBadgeText = makeLabel("CountdownTimerText", "STARTING IN 15s", UDim2.new(1, -16, 1, 0), UDim2.fromOffset(8, 0), Enum.Font.GothamBlack, 17, ACCENT_GOLD_HOVER, Enum.TextXAlignment.Center, countdownBadge)
	countdownBadgeText.TextScaled = true
	countdownBadgeText.ZIndex = 26
	do
		local cdTc = Instance.new("UITextSizeConstraint")
		cdTc.MinTextSize = 12
		cdTc.MaxTextSize = 18
		cdTc.Parent = countdownBadgeText
	end

	local startNowBtn = Instance.new("TextButton")
	startNowBtn.Name = "SquadStartNowBtn"
	startNowBtn.Size = UDim2.new(0.58, -16, 0, 36)
	startNowBtn.Position = UDim2.fromOffset(12, 74)
	startNowBtn.BackgroundColor3 = ACCENT_GOLD
	startNowBtn.BorderSizePixel = 0
	startNowBtn.AutoButtonColor = false
	startNowBtn.Active = true
	startNowBtn.Selectable = true
	startNowBtn.Font = Enum.Font.FredokaOne
	startNowBtn.Text = "START NOW"
	startNowBtn.TextSize = 16
	startNowBtn.TextColor3 = TEXT_PRIMARY
	startNowBtn.ZIndex = 26
	startNowBtn.Parent = countdownCard
	addCorner(startNowBtn, 9)
	addStroke(startNowBtn, BORDER_DARK, 1.8, 0.0)
	addTextStroke(startNowBtn, 1.5)
	startNowBtn.Activated:Connect(function()
		local bId = math.max(1, getEffectiveSquadBoothId())
		fireStartSquadBoothNow(bId)
	end)

	local leaveCardBtn = Instance.new("TextButton")
	leaveCardBtn.Name = "SquadLeavePodBtn"
	leaveCardBtn.Size = UDim2.new(0.42, -12, 0, 36)
	leaveCardBtn.Position = UDim2.new(0.58, 0, 0, 74)
	leaveCardBtn.BackgroundColor3 = CORAL_SURFACE
	leaveCardBtn.BorderSizePixel = 0
	leaveCardBtn.AutoButtonColor = false
	leaveCardBtn.Active = true
	leaveCardBtn.Selectable = true
	leaveCardBtn.Font = Enum.Font.GothamBlack
	leaveCardBtn.Text = "LEAVE"
	leaveCardBtn.TextSize = 14
	leaveCardBtn.TextColor3 = CORAL_TEXT
	leaveCardBtn.ZIndex = 26
	leaveCardBtn.Parent = countdownCard
	addCorner(leaveCardBtn, 9)
	local leaveCardStroke = addStroke(leaveCardBtn, CORAL_RIM, 1.5, 0.08)
	leaveCardBtn.MouseEnter:Connect(function()
		leaveCardBtn.BackgroundColor3 = CORAL_SURFACE_HOVER
		leaveCardStroke.Color = CORAL_RIM_HOVER
	end)
	leaveCardBtn.MouseLeave:Connect(function()
		leaveCardBtn.BackgroundColor3 = CORAL_SURFACE
		leaveCardStroke.Color = CORAL_RIM
	end)
	leaveCardBtn.Activated:Connect(function()
		local bId = math.max(1, getEffectiveSquadBoothId())
		fireLeaveSquadBooth(bId)
	end)

	startNowBtn.NextSelectionRight = leaveCardBtn
	leaveCardBtn.NextSelectionLeft = startNowBtn

	return {
		modalScrim = modalScrim,
		partyModal = partyModal,
		partyModalStroke = partyModalStroke,
		modalTitle = modalTitle,
		modalSubtitle = modalSubtitle,
		choiceButtons = choiceButtons,
		leaveModalBtn = leaveModalBtn,
		countdownCard = countdownCard,
		countdownCardStroke = countdownCardStroke,
		cardTopSpine = cardTopSpine,
		cardStatusLbl = cardStatusLbl,
		slotPips = slotPips,
		countdownBadge = countdownBadge,
		countdownBadgeStroke = countdownBadgeStroke,
		countdownBadgeScale = countdownBadgeScale,
		countdownBadgeText = countdownBadgeText,
		startNowBtn = startNowBtn,
		leaveCardBtn = leaveCardBtn,
		holdingModalLock = false,
		gamepadCursorClaimed = false,
		countdownCardFocused = false,
		isFinalThreePulse = false,
		lastChimedSecond = -1,
	}
end)()

local function isGamepadCursorCurrentlyEnabled(): boolean
	local ok, enabled = pcall(function()
		return GamepadService.GamepadCursorEnabled
	end)
	return ok and enabled == true
end

local function releaseSquadBoothGamepadCursorIfDone()
	local inLobby = (player:GetAttribute("InCommandLobby") == true)
	local activeBoothId = getEffectiveSquadBoothId()
	if inLobby and activeBoothId >= 1 then
		return
	end
	squadBoothUi.countdownCardFocused = false
	if GuiService.SelectedObject and (
		GuiService.SelectedObject:IsDescendantOf(squadBoothUi.partyModal)
		or GuiService.SelectedObject:IsDescendantOf(squadBoothUi.countdownCard)
	) then
		GuiService.SelectedObject = nil
	end
	if squadBoothUi.gamepadCursorClaimed or (not inLobby and isGamepadCursorCurrentlyEnabled()) then
		squadBoothUi.gamepadCursorClaimed = false
		if not isExternalModalOrCutsceneOpen() then
			pcall(function()
				GamepadService:DisableGamepadCursor()
			end)
		end
	end
end

local function setSquadBoothModalLock(wantLock: boolean)
	if wantLock then
		squadBoothUi.countdownCardFocused = false
		if not squadBoothUi.holdingModalLock then
			squadBoothUi.holdingModalLock = true
			if player:GetAttribute("UIModalOpen") ~= true then
				player:SetAttribute("UIModalOpen", true)
			end
			local activePlat = tostring(player:GetAttribute("ActiveInputPlatform") or "")
			if activePlat == "Console" or activePlat == "Gamepad" or layoutCoords.isGamepad then
				local wasCursorAlreadyOn = isGamepadCursorCurrentlyEnabled()
				if not wasCursorAlreadyOn then
					squadBoothUi.gamepadCursorClaimed = true
				end
				local firstBtn = squadBoothUi.choiceButtons[1]
				pcall(function()
					GamepadService:EnableGamepadCursor(firstBtn)
				end)
				if firstBtn and not isGamepadCursorCurrentlyEnabled() then
					GuiService.SelectedObject = firstBtn
				end
			end
		elseif player:GetAttribute("UIModalOpen") ~= true then
			player:SetAttribute("UIModalOpen", true)
		end
	elseif squadBoothUi.holdingModalLock then
		squadBoothUi.holdingModalLock = false
		local inLobby = (player:GetAttribute("InCommandLobby") == true)
		local stayingInCountdownPod = inLobby and (
			getEffectiveSquadBoothId() >= 1
			or tostring(player:GetAttribute("SquadBoothState") or "") == "Countdown"
		)
		if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(squadBoothUi.partyModal) then
			GuiService.SelectedObject = nil
		end
		if not stayingInCountdownPod then
			releaseSquadBoothGamepadCursorIfDone()
			if not isExternalModalOrCutsceneOpen() and player:GetAttribute("UIModalOpen") == true then
				player:SetAttribute("UIModalOpen", false)
			end
		end
	end
end

player:GetAttributeChangedSignal("UIModalOpen"):Connect(function()
	if squadBoothUi.holdingModalLock and player:GetAttribute("UIModalOpen") ~= true then
		player:SetAttribute("UIModalOpen", true)
	end
end)

--------------------------------------------------------------------------------
-- 3. BOTTOM-LEFT COMPACT ROUNDED VITALS CARD (`TacticalVitalsCard`, `208x78px`)
--    * Bright Emerald HP Bar + Sky-Blue Shield Bar + Golden Level Bar (Zero Text Clutter!)
--------------------------------------------------------------------------------
local VITALS_W, VITALS_H = 208, 78

local vitalsUi = (function()
	local card = makeFrame(
		"TacticalVitalsCard",
		UDim2.fromOffset(VITALS_W, VITALS_H),
		UDim2.new(0, 14, 1, -14),
		Vector2.new(0, 1),
		SURFACE_PRIMARY,
		SURFACE_TRANS,
		gui
	)
	addCorner(card, 14)
	addStroke(card, BORDER_DARK, 2.0, 0.08)

	-- Row 1: Compact Golden `LV.1` Pill + Slim Golden XP Bar
	local levelTagBtn = Instance.new("TextButton")
	levelTagBtn.Name = "CommanderLevelTag"
	levelTagBtn.Size = UDim2.fromOffset(48, 18)
	levelTagBtn.Position = UDim2.fromOffset(10, 8)
	levelTagBtn.BackgroundColor3 = ACCENT_GOLD
	levelTagBtn.BorderSizePixel = 0
	levelTagBtn.AutoButtonColor = false
	levelTagBtn.Active = true
	levelTagBtn.Selectable = true
	levelTagBtn.Font = Enum.Font.GothamBlack
	levelTagBtn.Text = "LV.1"
	levelTagBtn.TextSize = 11
	levelTagBtn.TextColor3 = DARK_INK
	levelTagBtn.Parent = card
	addCorner(levelTagBtn, 6)
	levelTagBtn.Activated:Connect(requestOpenAwardsHub)

	local lvlTrack = makeFrame("LevelProgressTrack", UDim2.new(1, -74, 0, 6), UDim2.fromOffset(64, 14), Vector2.zero, SURFACE_TRACK, 0.08, card)
	lvlTrack.ClipsDescendants = true
	addCorner(lvlTrack, 3)

	local lvlFill = makeFrame("LevelProgressFill", UDim2.fromScale(0.25, 1), UDim2.fromOffset(0, 0), Vector2.zero, ACCENT_GOLD_HOVER, 0, lvlTrack)
	addCorner(lvlFill, 3)

	-- Row 2: Bright Emerald HP Bar (`#22C55E`)
	local hpDot = makeFrame("HPIconPip", UDim2.fromOffset(12, 12), UDim2.fromOffset(12, 33), Vector2.zero, ACCENT_HP, 0, card)
	addCorner(hpDot, 6)
	addStroke(hpDot, BORDER_DARK, 1.2, 0.1)

	local hpTrack = makeFrame(
		"HPBarTrack",
		UDim2.new(1, -72, 0, 11),
		UDim2.fromOffset(30, 34),
		Vector2.zero,
		SURFACE_TRACK,
		0.04,
		card
	)
	hpTrack.ClipsDescendants = true
	addCorner(hpTrack, 6)

	local hpFill = makeFrame(
		"HPBarFill",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		ACCENT_HP,
		0,
		hpTrack
	)
	addCorner(hpFill, 6)

	local hpValueLabel = makeLabel(
		"HPValueLabel",
		"100",
		UDim2.fromOffset(34, 14),
		UDim2.new(1, -10, 0, 32),
		Enum.Font.GothamBlack,
		12,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Right,
		card
	)
	hpValueLabel.AnchorPoint = Vector2.new(1, 0)
	addTextStroke(hpValueLabel, 1.3)

	-- Row 3: Bright Sky-Blue Shield Bar (`#38BDF8`)
	local shieldDot = makeFrame("ShieldIconPip", UDim2.fromOffset(12, 12), UDim2.fromOffset(12, 54), Vector2.zero, ACCENT_SHIELD, 0, card)
	addCorner(shieldDot, 4)
	addStroke(shieldDot, BORDER_DARK, 1.2, 0.1)

	local shieldTrack = makeFrame(
		"ShieldBarTrack",
		UDim2.new(1, -72, 0, 10),
		UDim2.fromOffset(30, 55),
		Vector2.zero,
		SURFACE_TRACK,
		0.04,
		card
	)
	shieldTrack.ClipsDescendants = true
	addCorner(shieldTrack, 5)

	local shieldFill = makeFrame(
		"ShieldBarFill",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		ACCENT_SHIELD,
		0,
		shieldTrack
	)
	addCorner(shieldFill, 5)

	local shieldValueLabel = makeLabel(
		"ShieldValueLabel",
		"100",
		UDim2.fromOffset(34, 14),
		UDim2.new(1, -10, 0, 53),
		Enum.Font.GothamBlack,
		12,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Right,
		card
	)
	shieldValueLabel.AnchorPoint = Vector2.new(1, 0)
	addTextStroke(shieldValueLabel, 1.3)

	-- Permanently Hidden `BuyAdvisorPill` (Sacred Center Screen Zone!)
	local advisorBtn = Instance.new("TextButton")
	advisorBtn.Name = "BuyAdvisorPill"
	advisorBtn.Size = UDim2.fromOffset(0, 0)
	advisorBtn.BackgroundTransparency = 1
	advisorBtn.Text = ""
	advisorBtn.Visible = false
	advisorBtn.Parent = gui

	return {
		card = card,
		levelTagBtn = levelTagBtn,
		lvlFill = lvlFill,
		hpFill = hpFill,
		hpValueLabel = hpValueLabel,
		shieldFill = shieldFill,
		shieldValueLabel = shieldValueLabel,
		advisorBtn = advisorBtn,
		lastHpInt = -1,
		lastMaxHpInt = -1,
		lastShieldInt = -1,
		lastMaxShieldInt = -1,
	}
end)()

--------------------------------------------------------------------------------
-- 4. COMPACT ACTIVE GEAR / SPEEDOMETER PILL (`TacticalLoadoutOrDriveCard`, `204x58px`)
--------------------------------------------------------------------------------
local LOADOUT_W, LOADOUT_H = 204, 58

local loadoutDriveUi = (function()
	local card = makeFrame(
		"TacticalLoadoutOrDriveCard",
		UDim2.fromOffset(LOADOUT_W, LOADOUT_H),
		UDim2.new(1, -16, 1, -14),
		Vector2.new(1, 1),
		SURFACE_PRIMARY,
		SURFACE_TRANS,
		gui
	)
	addCorner(card, 14)
	addStroke(card, BORDER_DARK, 2.0, 0.08)

	local onFootPane = makeFrame("OnFootLoadoutPane", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Vector2.zero, Color3.new(0, 0, 0), 1, card)

	local weaponNameLabel = makeLabel(
		"WeaponNameLabel",
		"PULSE RIFLE",
		UDim2.new(1, -56, 0, 18),
		UDim2.fromOffset(12, 7),
		Enum.Font.GothamBlack,
		13,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		onFootPane
	)
	weaponNameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	addTextStroke(weaponNameLabel, 1.3)

	local weaponLvlLabel = makeLabel(
		"WeaponLevelTag",
		"LV.1",
		UDim2.fromOffset(38, 18),
		UDim2.new(1, -10, 0, 7),
		Enum.Font.GothamBlack,
		11,
		ACCENT_GOLD_HOVER,
		Enum.TextXAlignment.Right,
		onFootPane
	)
	weaponLvlLabel.AnchorPoint = Vector2.new(1, 0)

	local viewModeChip = Instance.new("TextButton")
	viewModeChip.Name = "CameraViewChipBtn"
	viewModeChip.Size = UDim2.fromOffset(78, 22)
	viewModeChip.Position = UDim2.fromOffset(12, 29)
	viewModeChip.BackgroundColor3 = SURFACE_BUTTON
	viewModeChip.BorderSizePixel = 0
	viewModeChip.AutoButtonColor = false
	viewModeChip.Active = true
	viewModeChip.Selectable = true
	viewModeChip.Font = Enum.Font.GothamBlack
	viewModeChip.Text = "1ST VIEW"
	viewModeChip.TextSize = 10
	viewModeChip.TextColor3 = TEXT_PRIMARY
	viewModeChip.Parent = onFootPane
	addCorner(viewModeChip, 7)
	local viewModeChipStroke = addStroke(viewModeChip, BORDER_SLATE, 1.2, 0.18)
	viewModeChip.Activated:Connect(toggleOnFootCameraView)

	local dashPipBtn = Instance.new("TextButton")
	dashPipBtn.Name = "TacticalDashPip"
	dashPipBtn.Size = UDim2.fromOffset(96, 22)
	dashPipBtn.Position = UDim2.fromOffset(96, 29)
	dashPipBtn.BackgroundColor3 = SURFACE_BUTTON
	dashPipBtn.BorderSizePixel = 0
	dashPipBtn.AutoButtonColor = false
	dashPipBtn.Active = true
	dashPipBtn.Selectable = true
	dashPipBtn.Text = ""
	dashPipBtn.ClipsDescendants = true
	dashPipBtn.Parent = onFootPane
	addCorner(dashPipBtn, 7)
	local dashPipStroke = addStroke(dashPipBtn, BORDER_SLATE, 1.2, 0.18)

	local dashPipFill = makeFrame("DashCooldownFill", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Vector2.zero, ACCENT_GOLD, 0.72, dashPipBtn)
	addCorner(dashPipFill, 7)

	local dashPipLabel = makeLabel("DashPipLabel", "[Q] DASH", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Enum.Font.GothamBlack, 10, TEXT_PRIMARY, Enum.TextXAlignment.Center, dashPipBtn)
	dashPipBtn.Activated:Connect(function()
		if not isAnyModalOrMenuOpen() and not isCharacterSeatedInVehicle() then
			player:SetAttribute("TouchEvadeDash", os.clock())
		end
	end)

	local drivePane = makeFrame("VehicleDrivePane", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Vector2.zero, Color3.new(0, 0, 0), 1, card)
	drivePane.Visible = false

	local speedValueLabel = makeLabel("SpeedValueLabel", "000", UDim2.fromOffset(62, 28), UDim2.fromOffset(12, 6), Enum.Font.FredokaOne, 26, TEXT_PRIMARY, Enum.TextXAlignment.Left, drivePane)
	addTextStroke(speedValueLabel, 1.6)

	local speedUnitLabel = makeLabel("SpeedUnitLabel", "MPH", UDim2.fromOffset(30, 14), UDim2.fromOffset(13, 36), Enum.Font.GothamBold, 10, TEXT_MUTED, Enum.TextXAlignment.Left, drivePane)
	local gearLabel = makeLabel("GearLabel", "N", UDim2.fromOffset(26, 14), UDim2.fromOffset(44, 36), Enum.Font.GothamBlack, 10, ACCENT_GOLD, Enum.TextXAlignment.Left, drivePane)

	makeLabel("VehHPLabel", "HP", UDim2.fromOffset(34, 12), UDim2.fromOffset(82, 13), Enum.Font.GothamBlack, 9, TEXT_MUTED, Enum.TextXAlignment.Left, drivePane)
	local vehHpTrack = makeFrame("VehHPTrack", UDim2.new(1, -130, 0, 7), UDim2.fromOffset(120, 15), Vector2.zero, SURFACE_TRACK, 0.04, drivePane)
	vehHpTrack.ClipsDescendants = true
	addCorner(vehHpTrack, 4)
	local vehHpFill = makeFrame("VehHPFill", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Vector2.zero, ACCENT_HP, 0, vehHpTrack)
	addCorner(vehHpFill, 4)

	makeLabel("VehNitroLabel", "BOOST", UDim2.fromOffset(36, 12), UDim2.fromOffset(82, 33), Enum.Font.GothamBlack, 9, TEXT_MUTED, Enum.TextXAlignment.Left, drivePane)
	local vehNitroTrack = makeFrame("VehNitroTrack", UDim2.new(1, -130, 0, 7), UDim2.fromOffset(120, 35), Vector2.zero, SURFACE_TRACK, 0.04, drivePane)
	vehNitroTrack.ClipsDescendants = true
	addCorner(vehNitroTrack, 4)
	local vehNitroFill = makeFrame("VehNitroFill", UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), Vector2.zero, ACCENT_GOLD, 0, vehNitroTrack)
	addCorner(vehNitroFill, 4)

	return {
		card = card,
		onFootPane = onFootPane,
		weaponNameLabel = weaponNameLabel,
		weaponLvlLabel = weaponLvlLabel,
		viewModeChip = viewModeChip,
		viewModeChipStroke = viewModeChipStroke,
		dashPipBtn = dashPipBtn,
		dashPipStroke = dashPipStroke,
		dashPipFill = dashPipFill,
		dashPipLabel = dashPipLabel,
		drivePane = drivePane,
		speedValueLabel = speedValueLabel,
		speedUnitLabel = speedUnitLabel,
		gearLabel = gearLabel,
		vehHpFill = vehHpFill,
		vehNitroFill = vehNitroFill,
		lastFallbackShotAt = 0.0,
		lastClampedMph = -1,
		lastGearText = "",
		lastDashReadyState = true,
		lastDashAlphaQuant = 1000,
	}
end)()

--------------------------------------------------------------------------------
-- 4B. BOTTOM-CENTER COMBAT FLOATING DOCK (`QuickGearBar`)
--     * Exact Stable Names for Agent 5's Spotlight Tutorial:
--       `HudInventoryBtn` (`Loadout`) | `HudShopBtn` (`Shop`) | `HudDriveBtn` (`Drive`/`Exit`)
--       | `HudMapBtn` (`Map`) | `HudHangarBtn` (`Hangar`)
--------------------------------------------------------------------------------
local quickGearUi = (function()
	local bar = makeFrame(
		"QuickGearBar",
		UDim2.fromOffset(0, 62),
		UDim2.new(0.5, 0, 1, -12),
		Vector2.new(0.5, 1),
		SURFACE_DOCK,
		0.08,
		gui
	)
	bar.AutomaticSize = Enum.AutomaticSize.X
	addCorner(bar, 16)
	addStroke(bar, BORDER_SUBTLE, 1.8, 0.12)
	addGradient(bar, Color3.fromRGB(58, 76, 104), SURFACE_DOCK, Color3.fromRGB(30, 40, 58), 90)
	do
		local barPad = Instance.new("UIPadding")
		barPad.PaddingLeft = UDim.new(0, 7)
		barPad.PaddingRight = UDim.new(0, 7)
		barPad.PaddingTop = UDim.new(0, 5)
		barPad.PaddingBottom = UDim.new(0, 5)
		barPad.Parent = bar

		local rowLayout = Instance.new("UIListLayout")
		rowLayout.FillDirection = Enum.FillDirection.Horizontal
		rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		rowLayout.Padding = UDim.new(0, 6)
		rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
		rowLayout.Parent = bar
	end

	local barScale = Instance.new("UIScale")
	barScale.Name = "QuickGearAutoFitScale"
	barScale.Scale = 1.0
	barScale.Parent = bar

	local function buildCombatDockBtn(
		name: string,
		order: number,
		widthPx: number,
		labelText: string,
		iconKind: string,
		goldHighlight: boolean?
	): (TextButton, UIStroke, TextLabel, Frame)
		local isGold = (goldHighlight == true)
		local baseBg = if isGold then Color3.fromRGB(64, 54, 34) else SURFACE_BUTTON
		local baseBorder = if isGold then ACCENT_GOLD else BORDER_DOCK_BTN

		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.LayoutOrder = order
		btn.Size = UDim2.fromOffset(widthPx, 50)
		btn.BackgroundColor3 = baseBg
		btn.BackgroundTransparency = 0.08
		btn.BorderSizePixel = 0
		btn.AutoButtonColor = false
		btn.Active = true
		btn.Selectable = true
		btn.Text = ""
		btn.ZIndex = 6
		btn.Parent = bar
		addCorner(btn, 12)
		local st = addStroke(btn, baseBorder, if isGold then 1.6 else 1.2, 0.16)

		local iconSlot = makeFrame("IconSlot", UDim2.fromOffset(26, 22), UDim2.new(0.5, 0, 0, 4), Vector2.new(0.5, 0), Color3.new(0, 0, 0), 1, btn)
		iconSlot.Active = false
		iconSlot.ZIndex = 7

		if iconKind == "Loadout" then
			buildTankDockIcon(iconSlot, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), 8)
		elseif iconKind == "Shop" then
			buildShopAwningIcon(iconSlot, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), 8)
		elseif iconKind == "Drive" then
			local wheelRim = makeFrame("WheelRim", UDim2.fromOffset(18, 18), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), Color3.new(0, 0, 0), 1, iconSlot)
			wheelRim.ZIndex = 8
			addCorner(wheelRim, 9)
			addStroke(wheelRim, ACCENT_GOLD_HOVER, 2.5, 0.0)
			local hubDot = makeFrame("WheelHub", UDim2.fromOffset(6, 6), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), ACCENT_GOLD_HOVER, 0, wheelRim)
			hubDot.ZIndex = 9
			addCorner(hubDot, 3)
		elseif iconKind == "Map" then
			local pin = makeFrame("MapPin", UDim2.fromOffset(14, 14), UDim2.new(0.5, 0, 0.5, -1), Vector2.new(0.5, 0.5), ACCENT_SHIELD, 0, iconSlot)
			pin.Rotation = 45
			pin.ZIndex = 8
			addCorner(pin, 4)
			local pinHole = makeFrame("PinHole", UDim2.fromOffset(5, 5), UDim2.new(0.5, 0, 0.5, -1), Vector2.new(0.5, 0.5), SURFACE_BUTTON, 0, iconSlot)
			pinHole.ZIndex = 9
			addCorner(pinHole, 3)
		else
			local roof = makeFrame("HangarRoof", UDim2.fromOffset(20, 7), UDim2.new(0.5, 0, 0, 4), Vector2.new(0.5, 0), ACCENT_GOLD_HOVER, 0, iconSlot)
			roof.ZIndex = 8
			addCorner(roof, 3)
			local pillars = makeFrame("HangarBay", UDim2.fromOffset(18, 10), UDim2.new(0.5, 0, 0, 10), Vector2.new(0.5, 0), Color3.new(0, 0, 0), 1, iconSlot)
			pillars.ZIndex = 8
			addCorner(pillars, 2)
			addStroke(pillars, TEXT_PRIMARY, 2.0, 0.0)
		end

		local mainLbl = makeLabel(
			"MainGearTitle",
			labelText,
			UDim2.new(1, -6, 0, 18),
			UDim2.new(0, 3, 1, -20),
			Enum.Font.FredokaOne,
			13,
			if isGold then ACCENT_GOLD_HOVER else TEXT_PRIMARY,
			Enum.TextXAlignment.Center,
			btn
		)
		mainLbl.ZIndex = 8
		addTextStroke(mainLbl, 1.4)

		local readyPip = makeFrame(
			"UpgradeReadyPip",
			UDim2.fromOffset(12, 12),
			UDim2.new(1, -2, 0, -2),
			Vector2.new(1, 0),
			ACCENT_HP,
			0,
			btn
		)
		readyPip.Visible = false
		readyPip.Active = false
		readyPip.ZIndex = 11
		addCorner(readyPip, 6)
		addStroke(readyPip, BORDER_DARK, 1.5, 0.0)

		btn.MouseEnter:Connect(function()
			btn.BackgroundColor3 = SURFACE_BUTTON_HOVER
			st.Color = ACCENT_GOLD_HOVER
		end)
		btn.MouseLeave:Connect(function()
			btn.BackgroundColor3 = baseBg
			st.Color = baseBorder
		end)

		return btn, st, mainLbl, readyPip
	end

	local invBtn, invStroke, _, invReadyPip = buildCombatDockBtn("HudInventoryBtn", 1, 78, "Loadout", "Loadout", false)
	invBtn.Activated:Connect(function()
		openHangarShopModal("Inventory", "Weapons")
	end)

	local shopBtn, _, _, _ = buildCombatDockBtn("HudShopBtn", 2, 70, "Shop", "Shop", false)
	shopBtn.Activated:Connect(function()
		openHangarShopModal("Shop", "VIP", "Premium")
	end)

	local driveBtn, driveStroke, driveMainLbl, _ = buildCombatDockBtn("HudDriveBtn", 3, 72, "Drive", "Drive", true)
	driveBtn.Activated:Connect(toggleCarOrFootAction)

	local mapBtn, _, _, _ = buildCombatDockBtn("HudMapBtn", 4, 68, "Map", "Map", false)
	mapBtn.Activated:Connect(function()
		triggerQuickAction("Map")
	end)

	local hangarBtn, _, _, _ = buildCombatDockBtn("HudHangarBtn", 5, 74, "Hangar", "Hangar", false)
	hangarBtn.Activated:Connect(fireReturnToCommandLobby)

	return {
		bar = bar,
		barScale = barScale,
		invBtn = invBtn,
		invStroke = invStroke,
		invReadyPip = invReadyPip,
		shopBtn = shopBtn,
		driveBtn = driveBtn,
		driveStroke = driveStroke,
		driveMainLbl = driveMainLbl,
		mapBtn = mapBtn,
		hangarBtn = hangarBtn,
	}
end)()

-- Fallback Weapon Shot Relay When TouchFireWeapon Is Active Before WeaponClientController Boots
do
	local aimRayParams = RaycastParams.new()
	aimRayParams.FilterType = Enum.RaycastFilterType.Exclude
	aimRayParams.IgnoreWater = true

	local function fireWeaponFallbackShot()
		if isAnyModalOrMenuOpen() or player:GetAttribute("InCommandLobby") == true then
			return
		end
		if player:GetAttribute("WeaponClientControllerActive") == true then
			return
		end
		local wCfg = resolveActiveWeaponConfig()
		local interval = math.max(0.06, tonumber(wCfg.FireInterval) or 0.25)
		local now = os.clock()
		if (now - loadoutDriveUi.lastFallbackShotAt) < interval then
			return
		end
		loadoutDriveUi.lastFallbackShotAt = now
		triggerGunshotCrosshairKick()

		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local filter: { Instance } = {}
		if player.Character then
			table.insert(filter, player.Character)
		end
		aimRayParams.FilterDescendantsInstances = filter

		local range = math.max(60, tonumber(wCfg.Range) or 145)
		local origin = cam.CFrame.Position
		local dir = cam.CFrame.LookVector
		local hit = Workspace:Raycast(origin, dir * range, aimRayParams)
		local hitPos = if hit then hit.Position else (origin + dir * range)

		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		local fireEv = remotes and remotes:FindFirstChild("FirePlayerWeapon")
		if fireEv and fireEv:IsA("RemoteEvent") then
			fireEv:FireServer(tostring(wCfg.Id or "StarterBlaster"), origin, hitPos, nil)
		end
	end

	RunService.Heartbeat:Connect(function()
		if player:GetAttribute("TouchFireWeapon") == true and player:GetAttribute("WeaponClientControllerActive") ~= true then
			fireWeaponFallbackShot()
		end
	end)
end

--------------------------------------------------------------------------------
-- 5. TOP-RIGHT COMPACT RADAR (`TacticalRadar`, `120x120px` Circle Below Wallet Pill)
--------------------------------------------------------------------------------
local RADAR_SIZE = 120
local RADAR_WORLD_SPAN = 620

type ShelterRadarSpec = {
	center: Vector3,
	radius: number,
}

local radarUi = (function()
	local radar = makeFrame(
		"TacticalRadar",
		UDim2.fromOffset(RADAR_SIZE, RADAR_SIZE),
		UDim2.new(1, -16, 0, 48),
		Vector2.new(1, 0),
		SURFACE_DARK_PILL,
		0.10,
		gui
	)
	radar.ClipsDescendants = true
	addCorner(radar, RADAR_SIZE // 2)
	addStroke(radar, BORDER_DARK, 2.2, 0.05)

	local tapBtn = Instance.new("TextButton")
	tapBtn.Name = "OpenMapTapZone"
	tapBtn.Size = UDim2.fromScale(1, 1)
	tapBtn.BackgroundTransparency = 1
	tapBtn.Active = true
	tapBtn.Text = ""
	tapBtn.ZIndex = 12
	tapBtn.Parent = radar
	tapBtn.Activated:Connect(function()
		triggerQuickAction("Map")
	end)

	local innerRing = makeFrame(
		"InnerRangeRing",
		UDim2.fromOffset(72, 72),
		UDim2.fromScale(0.5, 0.5),
		Vector2.new(0.5, 0.5),
		Color3.new(0, 0, 0),
		1,
		radar
	)
	addCorner(innerRing, 36)
	addStroke(innerRing, BORDER_SUBTLE, 1, 0.55)

	makeFrame("CrosshairH", UDim2.new(1, -16, 0, 1), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), BORDER_SUBTLE, 0.65, radar)
	makeFrame("CrosshairV", UDim2.new(0, 1, 1, -16), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), BORDER_SUBTLE, 0.65, radar)

	local safeZoneRing = makeFrame(
		"SafeZoneRing",
		UDim2.fromOffset(20, 20),
		UDim2.fromScale(0.5, 0.5),
		Vector2.new(0.5, 0.5),
		ACCENT_HP,
		0.86,
		radar
	)
	safeZoneRing.ZIndex = 3
	safeZoneRing.Visible = false
	local safeZoneCorner = addCorner(safeZoneRing, 10)
	addStroke(safeZoneRing, ACCENT_HP, 1.2, 0.30)

	local playerChevron = makeFrame(
		"PlayerHeadingChevron",
		UDim2.fromOffset(12, 12),
		UDim2.fromScale(0.5, 0.5),
		Vector2.new(0.5, 0.5),
		Color3.new(0, 0, 0),
		1,
		radar
	)
	playerChevron.ZIndex = 8

	local pLegL = makeFrame("LegL", UDim2.fromOffset(2, 8), UDim2.new(0.5, -2, 0.5, 0), Vector2.new(0.5, 0.5), CROSSHAIR_WHITE, 0, playerChevron)
	pLegL.Rotation = 26
	addCorner(pLegL, 1)

	local pLegR = makeFrame("LegR", UDim2.fromOffset(2, 8), UDim2.new(0.5, 2, 0.5, 0), Vector2.new(0.5, 0.5), CROSSHAIR_WHITE, 0, playerChevron)
	pLegR.Rotation = -26
	addCorner(pLegR, 1)

	local northMarker = makeLabel("NorthMarker", "N", UDim2.fromOffset(12, 12), UDim2.fromScale(0.5, 0.08), Enum.Font.GothamBlack, 8, TEXT_MUTED, Enum.TextXAlignment.Center, radar)
	northMarker.AnchorPoint = Vector2.new(0.5, 0.5)
	northMarker.ZIndex = 10

	local objectiveBlip = makeFrame("ObjectiveDiamondBlip", UDim2.fromOffset(7, 7), UDim2.fromScale(0.5, 0.3), Vector2.new(0.5, 0.5), ACCENT_GOLD_HOVER, 0, radar)
	objectiveBlip.Rotation = 45
	objectiveBlip.ZIndex = 7
	addCorner(objectiveBlip, 1)

	local alienBlipPool: { Frame } = {}
	for i = 1, 12 do
		local ab = makeFrame("AlienThreatBlip_" .. tostring(i), UDim2.fromOffset(5, 5), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), ACCENT_THREAT, 0, radar)
		ab.ZIndex = 6
		ab.Visible = false
		addCorner(ab, 3)
		table.insert(alienBlipPool, ab)
	end

	local legendStrip = makeFrame("RadarMicroLegend", UDim2.fromOffset(0, 0), UDim2.new(1, -16, 0, 174), Vector2.new(1, 0), Color3.new(0, 0, 0), 1, gui)
	legendStrip.Visible = false

	local shelters: { ShelterRadarSpec } = {}
	if GameConfig and type(GameConfig.SafeShelters) == "table" then
		for _, sh in ipairs(GameConfig.SafeShelters) do
			if typeof(sh.Center) == "Vector3" then
				table.insert(shelters, {
					center = sh.Center,
					radius = tonumber(sh.Radius) or 26,
				})
			end
		end
	end
	if #shelters == 0 then
		shelters = {
			{ center = Vector3.new(0, 0, 22), radius = 30 },
			{ center = Vector3.new(0, 0, -180), radius = 24 },
			{ center = Vector3.new(-540, 0, 180), radius = 24 },
			{ center = Vector3.new(540, 0, -360), radius = 24 },
			{ center = Vector3.new(-360, 0, -540), radius = 24 },
		}
	end

	return {
		radar = radar,
		legendStrip = legendStrip,
		safeZoneRing = safeZoneRing,
		safeZoneCorner = safeZoneCorner,
		shelters = shelters,
		northMarker = northMarker,
		objectiveBlip = objectiveBlip,
		alienBlipPool = alienBlipPool,
	}
end)()

--------------------------------------------------------------------------------
-- 5B. COMPACT TOP-LEFT TACTICAL NOTIFICATION TOAST (`236x52px`)
--------------------------------------------------------------------------------
local toastUi = (function()
	local sideStoryCard = Instance.new("TextButton")
	sideStoryCard.Name = "ConnectedSideStoryCard"
	sideStoryCard.Size = UDim2.fromOffset(0, 0)
	sideStoryCard.BackgroundTransparency = 1
	sideStoryCard.Text = ""
	sideStoryCard.Visible = false
	sideStoryCard.Parent = gui

	local toastBtn = Instance.new("TextButton")
	toastBtn.Name = "TacticalNotificationToast"
	toastBtn.Size = UDim2.fromOffset(236, 52)
	toastBtn.Position = UDim2.fromOffset(14, 62)
	toastBtn.AnchorPoint = Vector2.zero
	toastBtn.BackgroundColor3 = SURFACE_PRIMARY
	toastBtn.BackgroundTransparency = SURFACE_TRANS
	toastBtn.BorderSizePixel = 0
	toastBtn.AutoButtonColor = false
	toastBtn.Selectable = true
	toastBtn.Text = ""
	toastBtn.Visible = false
	toastBtn.Parent = gui
	addCorner(toastBtn, 12)
	addStroke(toastBtn, BORDER_DARK, 1.8, 0.1)

	local toastLeftBar = makeFrame("ToastAccentSpine", UDim2.new(0, 3, 1, -14), UDim2.fromOffset(4, 7), Vector2.zero, ACCENT_GOLD, 0, toastBtn)
	addCorner(toastLeftBar, 2)

	local toastEyebrow = makeLabel("ToastEyebrow", "MILESTONE READY", UDim2.new(1, -22, 0, 14), UDim2.fromOffset(14, 7), Enum.Font.GothamBold, 10, ACCENT_GOLD_HOVER, Enum.TextXAlignment.Left, toastBtn)
	toastEyebrow.TextTruncate = Enum.TextTruncate.AtEnd

	local toastTitle = makeLabel("ToastHeadline", "CLAIM COMMANDER PRIZE", UDim2.new(1, -22, 0, 20), UDim2.fromOffset(14, 24), Enum.Font.GothamBlack, 13, TEXT_PRIMARY, Enum.TextXAlignment.Left, toastBtn)
	toastTitle.TextTruncate = Enum.TextTruncate.AtEnd
	addTextStroke(toastTitle, 1.3)

	local toastActionKind = "Awards"
	local toastToken = 0

	toastBtn.Active = true
	toastBtn.Activated:Connect(function()
		toastBtn.Visible = false
		triggerQuickAction(toastActionKind)
	end)

	local SPAM_SUBSTRINGS = {
		"MECHANIC",
		"UPRIGHT",
		"REPAIRED",
		"TUNED",
		"PIT STOP",
		"PIT-STOP",
		"VEHICLE READY",
		"CAR SPAWNED",
		"SUMMONED",
		"COMBO",
	}

	local function isSuppressedToastSpam(titleUpper: string, bodyUpper: string): boolean
		for _, kw in ipairs(SPAM_SUBSTRINGS) do
			if string.find(titleUpper, kw, 1, true) ~= nil or string.find(bodyUpper, kw, 1, true) ~= nil then
				return true
			end
		end
		return false
	end

	local function showTacticalToast(eyebrow: string, headline: string, accent: Color3, clickAction: string?, bypassSpamFilter: boolean?)
		if player:GetAttribute("InCommandLobby") == true then
			return
		end
		local cleanEye = string.upper(sanitizeAscii(eyebrow))
		local cleanHead = string.upper(sanitizeAscii(headline))
		if cleanHead == "" then
			return
		end
		if bypassSpamFilter ~= true and isSuppressedToastSpam(cleanEye, cleanHead) then
			return
		end

		toastToken += 1
		local myToken = toastToken
		toastLeftBar.BackgroundColor3 = accent
		toastEyebrow.Text = cleanEye
		toastEyebrow.TextColor3 = accent
		toastTitle.Text = cleanHead
		toastActionKind = clickAction or "Awards"
		toastBtn.BackgroundTransparency = SURFACE_TRANS
		toastEyebrow.TextTransparency = 0
		toastTitle.TextTransparency = 0
		toastBtn.Visible = true

		task.delay(2.05, function()
			if toastToken == myToken and toastBtn.Parent and toastBtn.Visible then
				TweenService:Create(toastBtn, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					BackgroundTransparency = 1,
				}):Play()
				TweenService:Create(toastEyebrow, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					TextTransparency = 1,
				}):Play()
				TweenService:Create(toastTitle, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					TextTransparency = 1,
				}):Play()
			end
		end)

		task.delay(2.4, function()
			if toastToken == myToken and toastBtn.Parent then
				toastBtn.Visible = false
			end
		end)
	end

	return {
		sideStoryCard = sideStoryCard,
		toastBtn = toastBtn,
		showToast = showTacticalToast,
	}
end)()

--------------------------------------------------------------------------------
-- External `GameplayVisualEmotePill` Suppressor
--------------------------------------------------------------------------------
local externalEmotePill: GuiObject? = nil
local updatingExternalEmote = false

local function syncExternalEmotePill()
	local pill = externalEmotePill
	if not pill or pill.Parent == nil then
		externalEmotePill = nil
		return
	end
	if updatingExternalEmote then
		return
	end
	updatingExternalEmote = true
	if pill.Visible then
		pill.Visible = false
	end
	updatingExternalEmote = false
end

do
	local function bindExternalEmoteCandidate(inst: Instance)
		local obj: any = inst
		if obj.Name == "GameplayVisualEmotePill" and obj:IsA("GuiObject") then
			externalEmotePill = obj
			obj:GetPropertyChangedSignal("Visible"):Connect(syncExternalEmotePill)
			syncExternalEmotePill()
		end
	end
	for _, desc in ipairs(playerGui:GetDescendants()) do
		bindExternalEmoteCandidate(desc)
	end
	playerGui.DescendantAdded:Connect(bindExternalEmoteCandidate)
end

--------------------------------------------------------------------------------
-- Event-Driven Alien Threat Cache (Zero `GetTagged` Calls Inside RenderStepped!)
--------------------------------------------------------------------------------
type SortedRadarEnemy = {
	unit: Instance,
	isWaveThreat: boolean,
	isBoss: boolean,
	priority: number,
	distSq: number,
}

local cachedAlienUnits: { [Instance]: boolean } = {}
local cachedWaveMarkedUnits: { [Instance]: boolean } = {}
local cachedBossUnits: { [Instance]: boolean } = {}
local nearestRadarEnemies: { SortedRadarEnemy } = {}
local radarCandidateScratch: { SortedRadarEnemy } = {}
local radarScanAccum = 0.10
local lastRadarSortOrigin = Vector3.new(99999, 99999, 99999)

local function extractWorldPos(inst: Instance): Vector3?
	local obj: any = inst
	if obj:IsA("BasePart") then
		return obj.Position
	elseif obj:IsA("Model") then
		local prim = obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart")
		if prim then
			return prim.Position
		end
	end
	return nil
end

do
	local function bindTagSet(tagName: string, targetSet: { [Instance]: boolean })
		for _, inst in ipairs(CollectionService:GetTagged(tagName)) do
			targetSet[inst] = true
		end
		CollectionService:GetInstanceAddedSignal(tagName):Connect(function(inst: Instance)
			targetSet[inst] = true
			radarScanAccum = 0.10
		end)
		CollectionService:GetInstanceRemovedSignal(tagName):Connect(function(inst: Instance)
			targetSet[inst] = nil
			radarScanAccum = 0.10
		end)
	end

	bindTagSet("AlienMonster", cachedAlienUnits)
	bindTagSet("AlienEnemy", cachedAlienUnits)
	bindTagSet("BossShieldPylon", cachedAlienUnits)
	bindTagSet("MissionMarkedTarget", cachedWaveMarkedUnits)
	bindTagSet("MissionBossTarget", cachedBossUnits)

	local boundFolders: { [Instance]: boolean } = {}
	local function bindEnemyFolder(folder: Instance)
		if boundFolders[folder] then
			return
		end
		boundFolders[folder] = true
		for _, ch in ipairs(folder:GetChildren()) do
			cachedAlienUnits[ch] = true
		end
		folder.ChildAdded:Connect(function(ch: Instance)
			cachedAlienUnits[ch] = true
			radarScanAccum = 0.10
		end)
		folder.ChildRemoved:Connect(function(ch: Instance)
			cachedAlienUnits[ch] = nil
			radarScanAccum = 0.10
		end)
	end

	for _, fName in ipairs({ "AlienMonsters", "Aliens", "LeoCityEnemyPatrols" }) do
		local f = Workspace:FindFirstChild(fName)
		if f then
			bindEnemyFolder(f)
		end
	end
	Workspace.ChildAdded:Connect(function(ch: Instance)
		if ch.Name == "AlienMonsters" or ch.Name == "Aliens" or ch.Name == "LeoCityEnemyPatrols" then
			bindEnemyFolder(ch)
		end
	end)
end

local function isLiveAlienAncestor(inst: Instance?): boolean
	local cur = inst
	while cur and cur ~= Workspace do
		if
			cachedAlienUnits[cur]
			or cur:GetAttribute("IsAlienMonster") == true
			or cur:GetAttribute("IsSpaceshipTarget") == true
			or cur:GetAttribute("IsCellCore") == true
			or string.find(cur.Name, "CellCore", 1, true) ~= nil
		then
			if cur:GetAttribute("Destroyed") ~= true then
				local hp = cur:GetAttribute("AlienHP") or cur:GetAttribute("CoreHP") or cur:GetAttribute("CellCoreHP")
				if type(hp) ~= "number" or hp > 0 then
					return true
				end
			end
			return false
		end
		cur = cur.Parent
	end
	return false
end

local function refreshSortedRadarEnemies(pPos: Vector3)
	lastRadarSortOrigin = pPos
	table.clear(radarCandidateScratch)
	local seen: { [Instance]: boolean } = {}
	local nearRadiusSq = (RADAR_WORLD_SPAN * 0.72) * (RADAR_WORLD_SPAN * 0.72)

	local function considerUnit(unit: Instance)
		if seen[unit] or unit.Parent == nil or not unit:IsDescendantOf(Workspace) then
			return
		end
		if unit:GetAttribute("Destroyed") == true then
			return
		end
		local alienHp = unit:GetAttribute("AlienHP")
		if type(alienHp) == "number" and alienHp <= 0 then
			return
		end
		local uPos = extractWorldPos(unit)
		if not uPos then
			return
		end
		seen[unit] = true

		local dx = uPos.X - pPos.X
		local dz = uPos.Z - pPos.Z
		local distSq = dx * dx + dz * dz
		local isBoss = cachedBossUnits[unit] == true or unit:GetAttribute("IsMissionBoss") == true
		local isRoaming = (unit:GetAttribute("IsRoamingPatrolAlien") == true) or (unit.Name == "VexRoamingPatrolBot")
		local isWaveThreat = isBoss
			or cachedWaveMarkedUnits[unit] == true
			or unit:GetAttribute("IsMissionMarkedTarget") == true
			or (not isRoaming)

		local priority = if isWaveThreat and distSq <= nearRadiusSq
			then 1
			elseif distSq <= nearRadiusSq then 2
			elseif isWaveThreat then 3
			else 4

		table.insert(radarCandidateScratch, {
			unit = unit,
			isWaveThreat = isWaveThreat,
			isBoss = isBoss,
			priority = priority,
			distSq = distSq,
		})
	end

	for unit in pairs(cachedAlienUnits) do
		considerUnit(unit)
	end
	for unit in pairs(cachedWaveMarkedUnits) do
		if cachedAlienUnits[unit] or unit:GetAttribute("IsAlienMonster") == true then
			considerUnit(unit)
		end
	end

	table.sort(radarCandidateScratch, function(a: SortedRadarEnemy, b: SortedRadarEnemy): boolean
		if a.priority ~= b.priority then
			return a.priority < b.priority
		end
		return a.distSq < b.distSq
	end)

	table.clear(nearestRadarEnemies)
	local limit = math.min(#radarCandidateScratch, #radarUi.alienBlipPool)
	for i = 1, limit do
		nearestRadarEnemies[i] = radarCandidateScratch[i]
	end
end

--------------------------------------------------------------------------------
-- Safe-Area & Platform Input Layout (Zero-Overlap Desktop, PS5 Console & Touch!)
--------------------------------------------------------------------------------
local function isTouchModeActive(): boolean
	local activePlatform = tostring(player:GetAttribute("ActiveInputPlatform") or "")
	if activePlatform == "Touch" then
		return true
	elseif activePlatform == "Console" or activePlatform == "Gamepad" or activePlatform == "PC" then
		return false
	end
	local okPref, pref = pcall(function()
		return (UserInputService :: any).PreferredInput
	end)
	if okPref and pref == Enum.PreferredInput.Touch then
		return UserInputService.TouchEnabled and not UserInputService.GamepadEnabled
	end
	return UserInputService.TouchEnabled and not UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled
end

local function layoutHudSafeArea()
	local scale = math.max(0.66, uiScale.Scale)
	local insetY = 58
	local ok, val = pcall(function()
		return GuiService:GetGuiInset()
	end)
	if ok and typeof(val) == "Vector2" and val.Y > 0 then
		insetY = val.Y
	end
	layoutCoords.halfTopInsetScaled = math.floor((insetY * 0.5) / scale)

	local activePlatform = tostring(player:GetAttribute("ActiveInputPlatform") or "")
	local isTouch = isTouchModeActive()
	local isGamepad = (not isTouch) and (
		activePlatform == "Console"
		or activePlatform == "Gamepad"
		or (UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled)
	)
	local isPCKeyboard = not isTouch and not isGamepad

	layoutCoords.isTouch = isTouch
	layoutCoords.isGamepad = isGamepad
	layoutCoords.isPCKeyboard = isPCKeyboard

	local cam = Workspace.CurrentCamera
	local logicalW = if cam and cam.ViewportSize.X > 0 then (cam.ViewportSize.X / scale) else 1280
	local logicalH = if cam and cam.ViewportSize.Y > 0 then ((cam.ViewportSize.Y - insetY) / scale) else 662
	layoutCoords.logicalW = logicalW
	layoutCoords.logicalH = logicalH

	local edgeX = if isGamepad then 20 else 16
	local edgeY = if isGamepad then 16 else 14

	-- Center Crosshair & Damage Arcs
	crosshairUi.host.Position = UDim2.new(0.5, 0, 0.5, -layoutCoords.halfTopInsetScaled)
	damageFeedbackUi.arcLayer.Position = UDim2.new(0.5, 0, 0.5, -layoutCoords.halfTopInsetScaled)

	-- Hangar Responsive Scaling
	local hangarRowFit = if logicalW < 880 then math.clamp((logicalW - 44) / 840, 0.72, 1.0) else 1.0
	hangarUi.bottomLeftScale.Scale = hangarRowFit
	hangarUi.bottomRightScale.Scale = hangarRowFit
	hangarUi.dailyModalScale.Scale = math.clamp(math.min((logicalW - 36) / 760, (logicalH - 24) / 450), 0.68, 1.0)
	hangarUi.freeGiftModalScale.Scale = math.clamp(math.min((logicalW - 36) / 540, (logicalH - 24) / 380), 0.72, 1.0)

	-- Top-Center Combat WaveThreatBar & RaidBossHeaderCard
	local insideSpaceshipLayout = isPlayerInsideSpaceship()
	local activeWaveBarW = if insideSpaceshipLayout
		then math.clamp(math.floor(logicalW - 44), 360, 452)
		else WAVE_BAR_W
	local activeWaveBarH = if insideSpaceshipLayout then 60 else WAVE_BAR_H
	waveUi.bar.Size = UDim2.fromOffset(activeWaveBarW, activeWaveBarH)
	waveUi.bar.Position = UDim2.new(0.5, 0, 0, 8)
	waveUi.bossCard.Size = UDim2.fromOffset(BOSS_BAR_W, BOSS_BAR_H)
	waveUi.bossCard.Position = UDim2.new(0.5, 0, 0, 62)

	vitalsUi.advisorBtn.Visible = false
	toastUi.sideStoryCard.Visible = false
	radarUi.legendStrip.Visible = false

	local squadModalW = math.clamp(math.floor(logicalW - 28), 340, SQUAD_MODAL_W)
	squadBoothUi.partyModal.Size = UDim2.fromOffset(squadModalW, SQUAD_MODAL_H)
	squadBoothUi.partyModal.Position = UDim2.new(0.5, 0, 0.5, -layoutCoords.halfTopInsetScaled)

	local squadCardW = math.clamp(math.floor(logicalW - 28), 336, SQUAD_CARD_W)
	squadBoothUi.countdownCard.Size = UDim2.fromOffset(squadCardW, SQUAD_CARD_H)
	squadBoothUi.countdownCard.Position = UDim2.new(0.5, 0, 0, 10)

	-- Top-Right Combat Wallet Pill + Compact Circular Radar Below It
	waveUi.combatWalletPill.Position = UDim2.new(1, -edgeX, 0, 8)
	radarUi.radar.Position = UDim2.new(1, -edgeX, 0, 48)
	waveUi.combatTouchUtilityBar.Position = UDim2.new(1, -edgeX, 0, 48 + RADAR_SIZE + 8)

	-- Top-Left Compact Notification Toast
	toastUi.toastBtn.Size = UDim2.fromOffset(236, 52)
	toastUi.toastBtn.AnchorPoint = Vector2.zero
	toastUi.toastBtn.Position = if isTouch then UDim2.fromOffset(14, 156) else UDim2.fromOffset(14, 58)

	-- Bottom-Center Combat Dock (`QuickGearBar`)
	quickGearUi.bar.AnchorPoint = Vector2.new(0.5, 1)
	quickGearUi.bar.Position = UDim2.new(0.5, 0, 1, -12)
	quickGearUi.barScale.Scale = if logicalW < 840 then math.clamp((logicalW - 220) / 480, 0.72, 1.0) else 1.0

	-- Bottom-Left Vitals Card & Bottom-Right Loadout/Drive Pill (Top-Left on Touch to keep Left Thumbstick 100% clear)
	vitalsUi.card.Size = UDim2.fromOffset(VITALS_W, VITALS_H)
	loadoutDriveUi.card.Size = UDim2.fromOffset(LOADOUT_W, LOADOUT_H)
	if isTouch then
		vitalsUi.card.AnchorPoint = Vector2.zero
		vitalsUi.card.Position = UDim2.fromOffset(14, 10)
		loadoutDriveUi.card.AnchorPoint = Vector2.zero
		loadoutDriveUi.card.Position = UDim2.fromOffset(14, 94)
		loadoutDriveUi.dashPipLabel.Text = "DASH"
	else
		vitalsUi.card.AnchorPoint = Vector2.new(0, 1)
		vitalsUi.card.Position = UDim2.new(0, edgeX, 1, -edgeY)
		loadoutDriveUi.card.AnchorPoint = Vector2.new(1, 1)
		loadoutDriveUi.card.Position = UDim2.new(1, -edgeX, 1, -edgeY)
		loadoutDriveUi.dashPipLabel.Text = if isGamepad then "DASH" else "[Q] DASH"
	end
end

layoutHudSafeArea()
uiScale:GetPropertyChangedSignal("Scale"):Connect(layoutHudSafeArea)
player:GetAttributeChangedSignal("ActiveInputPlatform"):Connect(layoutHudSafeArea)
player:GetAttributeChangedSignal("ActiveDeviceProfile"):Connect(layoutHudSafeArea)
player:GetAttributeChangedSignal("AbductedInSpaceship"):Connect(layoutHudSafeArea)
player:GetAttributeChangedSignal("InsideAlienSpaceship"):Connect(layoutHudSafeArea)
UserInputService.LastInputTypeChanged:Connect(layoutHudSafeArea)
pcall(function()
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(layoutHudSafeArea)
end)
pcall(function()
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(layoutHudSafeArea)
end)
task.delay(0.8, layoutHudSafeArea)

--------------------------------------------------------------------------------
-- State Sync: Hangar Showcase Hub, WaveThreatBar, Vitals & Loadout/Drive
--------------------------------------------------------------------------------
local tracker = {
	lastCash = -1,
	lastCores = -1,
	currentCityIntegrity = 100,
	activeStepNumber = 1,
	remoteBossHP = nil :: number?,
	remoteBossMaxHP = nil :: number?,
	remoteBossShield = nil :: number?,
	remoteBossMaxShield = nil :: number?,
	remoteBossName = "",
	remoteBossPhaseText = "",
	targetBossHpRatio = 1.0,
	trailingBossHpRatio = 1.0,
	targetBossShieldRatio = 1.0,
	trailingBossShieldRatio = 1.0,
	prevMissionNum = 1,
	prevMissionStep = 1,
	prevInsideSpaceship = false,
	prevSpaceshipStage = "",
	prevSpaceshipDone = -1,
	prevSpaceshipUnlocked = false,
	missionTrackerArmed = false,
	hudBootClock = os.clock(),
	canAffordNextCar = false,
	weaponUnlockReady = false,
	vehicleUnlockReady = false,
	armorUnlockReady = false,
	prevAnyUnlockReady = false,
	hotspotAffordable = {} :: { [string]: boolean },
}

local function readMissionState(): (number, number, number, number, number, string)
	local mNum = math.max(
		1,
		math.floor(
			tonumber(
				player:GetAttribute("MissionNumber")
					or player:GetAttribute("AlienWaveNumber")
					or player:GetAttribute("MissionStageNum")
					or player:GetAttribute("CurrentStage")
					or player:GetAttribute("ActiveMissionStage")
			) or 1
		)
	)
	local configuredTotal = 50
	if GameConfig then
		local gcWaves = tonumber((GameConfig :: any).TotalAlienWaves or (GameConfig :: any).MissionTotalCount)
		if gcWaves and gcWaves >= 10 then
			configuredTotal = math.floor(gcWaves)
		elseif type((GameConfig :: any).AlienWaves) == "table" and #(GameConfig :: any).AlienWaves >= 10 then
			configuredTotal = #(GameConfig :: any).AlienWaves
		end
	end
	local attrTotal = tonumber(player:GetAttribute("MissionTotalCount") or Workspace:GetAttribute("MissionTotalCount"))
	local mTotal = math.max(mNum, if attrTotal and attrTotal >= 50 then math.floor(attrTotal) else configuredTotal)
	local mStep = math.clamp(math.floor(tonumber(player:GetAttribute("MissionStep")) or 1), 1, 3)

	local defaultGoal = if mStep == 1 then (if mNum == 1 then 4 else 6) else 1
	local mGoal = math.max(
		1,
		math.floor(
			tonumber(
				player:GetAttribute("MissionGoal")
					or player:GetAttribute("ActiveMissionGoal")
					or player:GetAttribute("AlienWaveGoal")
					or player:GetAttribute("MissionStep1Goal")
					or player:GetAttribute("Step1Goal")
			) or defaultGoal
		)
	)
	local mProg = math.clamp(
		math.floor(
			tonumber(
				player:GetAttribute("MissionProgress")
					or player:GetAttribute("ActiveMissionProgress")
					or player:GetAttribute("AlienWaveKills")
			) or 0
		),
		0,
		mGoal
	)

	local rawMode = string.upper(tostring(player:GetAttribute("MissionTargetColorMode") or ""))
	local colorMode = if rawMode == "BOSS" or rawMode == "PURPLE"
		then "BOSS"
		elseif rawMode == "GREEN" or rawMode == "SHELTER" or rawMode == "CYAN" then "GREEN"
		elseif mStep == 2 then "BOSS"
		elseif mStep == 3 then "GREEN"
		else "GOLD"

	return mNum, mTotal, mStep, mProg, mGoal, colorMode
end

local civicObjectiveGuard = (function()
	local PROXIMITY_STUDS = 45.0

	local function getPlayerFlatWorldPos(): Vector3?
		local char = player.Character
		if not char then
			return nil
		end
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and hum.SeatPart then
			local veh = hum.SeatPart:FindFirstAncestorOfClass("Model")
			local chassis = veh and (veh.PrimaryPart or veh:FindFirstChild("Chassis"))
			if chassis and chassis:IsA("BasePart") then
				return chassis.Position
			end
			if hum.SeatPart:IsA("BasePart") then
				return hum.SeatPart.Position
			end
		end
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			return hrp.Position
		end
		return nil
	end

	local function findNearbySite(): (boolean, string, string, number, number)
		local civicFolder = Workspace:FindFirstChild("HeroicCivicMissions")
		if not civicFolder then
			return false, "", "", 0, 1
		end
		local pPos = getPlayerFlatWorldPos()
		if not pPos then
			return false, "", "", 0, 1
		end
		local bestDistSq = PROXIMITY_STUDS * PROXIMITY_STUDS
		local bestSite: Instance? = nil
		for _, site in ipairs(civicFolder:GetChildren()) do
			if site:GetAttribute("Active") ~= false and site:GetAttribute("Completed") ~= true then
				local kind = string.upper(sanitizeAscii(tostring(site:GetAttribute("CivicMissionKind") or "")))
				if kind ~= "SHIP_RAID" then
					local wPos = site:GetAttribute("WorldPos")
					local sitePos: Vector3? = if typeof(wPos) == "Vector3" then wPos else extractWorldPos(site)
					if sitePos then
						local dx = sitePos.X - pPos.X
						local dz = sitePos.Z - pPos.Z
						local dSq = dx * dx + dz * dz
						if dSq <= bestDistSq then
							bestDistSq = dSq
							bestSite = site
						end
					end
				end
			end
		end
		if not bestSite then
			return false, "", "", 0, 1
		end
		local kind = string.upper(sanitizeAscii(tostring(bestSite:GetAttribute("CivicMissionKind") or "RESCUE")))
		local title = string.upper(sanitizeAscii(tostring(bestSite:GetAttribute("DisplayTitle") or "HEROIC RESCUE")))
		local goal = math.max(1, math.floor(tonumber(bestSite:GetAttribute("Goal")) or 2))
		local prog = math.clamp(math.floor(tonumber(bestSite:GetAttribute("Progress")) or 0), 0, goal)
		return true, kind, title, prog, goal
	end

	local function isTargetDistantOpenWorldCivic(): boolean
		local exactPos = player:GetAttribute("MissionExactTargetPos")
		if typeof(exactPos) ~= "Vector3" then
			return false
		end
		local civicFolder = Workspace:FindFirstChild("HeroicCivicMissions")
		if not civicFolder then
			return false
		end
		local pPos = getPlayerFlatWorldPos()
		for _, site in ipairs(civicFolder:GetChildren()) do
			if site:GetAttribute("Active") ~= false then
				local wPos = site:GetAttribute("WorldPos")
				local sitePos: Vector3? = if typeof(wPos) == "Vector3" then wPos else extractWorldPos(site)
				if sitePos then
					local dxT = exactPos.X - sitePos.X
					local dzT = exactPos.Z - sitePos.Z
					if (dxT * dxT + dzT * dzT) <= (24.0 * 24.0) then
						if not pPos then
							return true
						end
						local dxP = sitePos.X - pPos.X
						local dzP = sitePos.Z - pPos.Z
						if (dxP * dxP + dzP * dzP) > (PROXIMITY_STUDS * PROXIMITY_STUDS) then
							return true
						end
					end
				end
			end
		end
		return false
	end

	local function stripCounter(label: string): string
		local cleaned = string.gsub(label, "%s*%(%d+%s*/%s*%d+%)%s*$", "")
		cleaned = string.gsub(cleaned, "%s+%d+%s*/%s*%d+%s*$", "")
		cleaned = string.gsub(cleaned, "^%s+", "")
		cleaned = string.gsub(cleaned, "%s+$", "")
		return cleaned
	end

	return {
		findNearbySite = findNearbySite,
		isTargetDistantOpenWorldCivic = isTargetDistantOpenWorldCivic,
		stripCounter = stripCounter,
	}
end)()

local RARITY_BY_TIER = {
	[1] = { name = "COMMON", col = Color3.fromRGB(203, 213, 225), mult = 1.0 },
	[2] = { name = "UNCOMMON", col = Color3.fromRGB(74, 222, 128), mult = 1.2 },
	[3] = { name = "RARE", col = Color3.fromRGB(56, 189, 248), mult = 1.5 },
	[4] = { name = "EPIC", col = Color3.fromRGB(192, 132, 252), mult = 1.8 },
	[5] = { name = "LEGENDARY", col = Color3.fromRGB(250, 204, 21), mult = 2.1 },
	[6] = { name = "GODLY", col = Color3.fromRGB(248, 113, 113), mult = 2.5 },
}

local function refreshHUDStats()
	local currentCash = readCashValue()
	local currentCores = readAlienCores()

	if tracker.lastCash >= 0 and currentCash > tracker.lastCash then
		waveUi.cwScale.Scale = 1.08
		TweenService:Create(waveUi.cwScale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Scale = 1.0,
		}):Play()
	end
	tracker.lastCash = currentCash
	tracker.lastCores = currentCores

	-- 1. Wallet, Shield, Level & XP Sync
	hangarUi.hangarCashLbl.Text = "$" .. formatNumber(currentCash)
	waveUi.combatCashLbl.Text = formatCompactMoney(currentCash)
	waveUi.combatCoresLbl.Text = formatNumber(currentCores)

	local maxShield = math.max(1, math.floor(tonumber(player:GetAttribute("DefenderMaxShield")) or 100))
	local curShield = math.clamp(math.floor((tonumber(player:GetAttribute("DefenderShield")) or maxShield) + 0.5), 0, maxShield)
	if curShield ~= vitalsUi.lastShieldInt or maxShield ~= vitalsUi.lastMaxShieldInt then
		vitalsUi.lastShieldInt = curShield
		vitalsUi.lastMaxShieldInt = maxShield
		local sRatio = math.clamp(curShield / maxShield, 0, 1)
		vitalsUi.shieldFill.Size = UDim2.fromScale(sRatio, 1)
		vitalsUi.shieldFill.BackgroundColor3 = ACCENT_SHIELD
		vitalsUi.shieldValueLabel.Text = tostring(curShield)
	end

	local cmdrLevel = math.max(
		1,
		math.floor(
			tonumber(player:GetAttribute("Level") or player:GetAttribute("CommanderLevel"))
				or (
					player:FindFirstChild("leaderstats")
					and player.leaderstats:FindFirstChild("Level")
					and tonumber((player.leaderstats.Level :: any).Value)
				)
				or 1
		)
	)
	local curXp = math.max(0, math.floor(tonumber(player:GetAttribute("XP") or player:GetAttribute("Experience")) or 175))
	local reqXp = math.max(250, math.floor(tonumber(player:GetAttribute("XPToNextLevel") or player:GetAttribute("MaxXP")) or (cmdrLevel * 1250)))
	local xpRatio = math.clamp(curXp / math.max(1, reqXp), 0.08, 1.0)

	local unclaimedCount = math.max(0, math.floor(tonumber(player:GetAttribute("UnclaimedMilestoneCount")) or 0))
	vitalsUi.levelTagBtn.Text = string.format("LV.%d", cmdrLevel)
	vitalsUi.lvlFill.Size = UDim2.fromScale(xpRatio, 1)
	waveUi.touchRewardsBadge.Visible = (unclaimedCount > 0)
	if unclaimedCount > 0 then
		waveUi.touchRewardsBadgeLbl.Text = tostring(unclaimedCount)
	end

	-- 1B. Hangar Showcase Hub Sync (Vehicle Identity, 5-Row Upgrade Stack, Wave Pass, Play Subtitle)
	local _, vehDisplay, vehPaintCol, vehTier, isExoticVeh = resolveEquippedVehicleInfo()
	hangarUi.vehicleTitleLbl.Text = vehDisplay
	local rarityInfo = RARITY_BY_TIER[vehTier] or RARITY_BY_TIER[1]
	local displayRarity = if isExoticVeh and vehTier >= 5 then "GODLY" else rarityInfo.name
	local displayRarityCol = if isExoticVeh and vehTier >= 5 then Color3.fromRGB(250, 204, 21) else rarityInfo.col
	local baseCashMult = if isExoticVeh and vehTier >= 5 then 2.5 else rarityInfo.mult
	if player:GetAttribute("Pass_DoubleCash") == true or player:GetAttribute("DoubleCash") == true then
		baseCashMult *= 2.0
	end
	hangarUi.rarityLbl.Text = displayRarity
	hangarUi.rarityLbl.TextColor3 = displayRarityCol
	hangarUi.cashMultLbl.Text = string.format("CASH x%.1f", baseCashMult)
	hangarUi.xpLineLbl.Text = string.format("%s / %s XP", formatNumber(curXp), formatNumber(reqXp))

	local rawFinish = string.upper(sanitizeAscii(tostring(player:GetAttribute("VehicleFinish") or player:GetAttribute("Finish") or "")))
	local finishDisplay = if rawFinish == "NEONTRIM" or rawFinish == "NEON"
		then "NEON"
		elseif rawFinish == "MATTEARMOR" or rawFinish == "MATTE" then "MATTE"
		elseif rawFinish == "GLOSS" then "GLOSS"
		elseif rawFinish == "METALLIC" and (tonumber(player:GetAttribute("VehiclePaintIndex") or player:GetAttribute("PaintIndex")) or 0) >= 2 then "METALLIC"
		else "FACTORY"

	table.clear(tracker.hotspotAffordable)
	for _, row in ipairs(hangarUi.upgradeRows) do
		if row.paintSwatch then
			row.paintSwatch.BackgroundColor3 = vehPaintCol
			row.levelLabel.Text = finishDisplay
			row.levelLabel.Position = UDim2.new(1, -10, 0.5, -9)
		else
			local lvl = readUpgradeTrackLevel(row.trackId)
			local nextCost, coreCost = estimateTrackNextCost(row.trackId, lvl)
			local canAfford = (nextCost ~= nil) and (currentCash >= nextCost) and (currentCores >= coreCost)
			tracker.hotspotAffordable[row.trackId] = canAfford

			row.levelLabel.Text = string.format("%d/%d", lvl, MAX_UPGRADE_LEVEL)
			row.levelLabel.Position = if canAfford then UDim2.new(1, -30, 0.5, -9) else UDim2.new(1, -10, 0.5, -9)
			if row.barFill then
				local fillRatio = math.clamp(lvl / MAX_UPGRADE_LEVEL, 0.08, 1.0)
				row.barFill.Size = UDim2.fromScale(fillRatio, 1)
			end
			if row.upBadge then
				row.upBadge.Visible = canAfford
			end
		end
	end
	for _, hs in ipairs(hangarUi.hotspots) do
		if hs.paintSwatch then
			hs.paintSwatch.BackgroundColor3 = vehPaintCol
		end
		if hs.plusDot then
			hs.plusDot.Visible = if hs.trackId then (tracker.hotspotAffordable[hs.trackId] == true) else false
		end
	end

	local clampedTier = math.clamp(cmdrLevel, 1, 50)
	hangarUi.wpTierLbl.Text = string.format("TIER %d/50", clampedTier)
	hangarUi.wpBarFill.Size = UDim2.fromScale(math.clamp(clampedTier / 50, 0.08, 1.0), 1)
	hangarUi.syncRewardModalCards()

	-- Background Next-Vehicle & Gear Unlock Progress
	local nextSpec = getNextGoalSpec()
	local carAffordable = if nextSpec then nextSpec.affordable else false
	tracker.canAffordNextCar = carAffordable
	if player:GetAttribute("WODCanAffordNextCarHUD") ~= carAffordable then
		player:SetAttribute("WODCanAffordNextCarHUD", carAffordable)
	end
	if nextSpec and player:GetAttribute("WODNextCarTargetId") ~= nextSpec.id then
		player:SetAttribute("WODNextCarTargetId", nextSpec.id)
	end

	local wepReady, _ = evaluateWeaponUnlockOrUpgradeProgress(currentCash, currentCores)
	local vehReady, _ = evaluateVehicleUnlockOrUpgradeProgress(currentCash, currentCores, nextSpec)
	local armReady, _ = evaluateArmorUnlockOrUpgradeProgress(currentCash, currentCores)
	tracker.weaponUnlockReady = wepReady
	tracker.vehicleUnlockReady = vehReady
	tracker.armorUnlockReady = armReady

	local anyReadyNow = wepReady or vehReady or armReady
	quickGearUi.invReadyPip.Visible = anyReadyNow
	if anyReadyNow and not tracker.prevAnyUnlockReady and tracker.missionTrackerArmed and not isAnyModalOrMenuOpen() then
		playUiChime(1.22, 0.20)
	end
	tracker.prevAnyUnlockReady = anyReadyNow

	-- 2. Compact Loadout Pill
	local wCfg = resolveActiveWeaponConfig()
	local wLvl = math.clamp(math.floor(tonumber(wCfg.Level) or 1), 1, 50)
	local wDisplay = string.upper(sanitizeAscii(tostring(wCfg.Name or wCfg.ShortName or "PULSE RIFLE")))
	wDisplay = string.gsub(wDisplay, "^DEFENDER%s+", "")
	if wDisplay == "" then
		wDisplay = "PULSE RIFLE"
	end
	loadoutDriveUi.weaponNameLabel.Text = wDisplay
	loadoutDriveUi.weaponLvlLabel.Text = string.format("LV.%d", wLvl)

	local camMode = tostring(player:GetAttribute("OnFootCameraMode") or "FirstPerson")
	local isThird = (camMode == "ThirdPerson")
	loadoutDriveUi.viewModeChip.Text = if isThird then "3RD VIEW" else "1ST VIEW"
	loadoutDriveUi.viewModeChipStroke.Color = if isThird then ACCENT_GOLD else BORDER_SLATE

	local inCommandLobbyNow = (player:GetAttribute("InCommandLobby") == true)
	local walkModeNow = (player:GetAttribute("HangarWalkMode") == true)
	local insideSpaceshipNow = (not inCommandLobbyNow) and isPlayerInsideSpaceship()
	local spaceshipStage = string.upper(
		sanitizeAscii(tostring(player:GetAttribute("SpaceshipStage") or player:GetAttribute("SpaceshipEscapeStage") or ""))
	)
	local seatedNow = isCharacterSeatedInVehicle()

	-- 2B. Bottom-Center Combat Dock (`QuickGearBar`)
	quickGearUi.bar.Visible = not inCommandLobbyNow
	quickGearUi.invBtn.Visible = true
	quickGearUi.shopBtn.Visible = true
	quickGearUi.driveBtn.Visible = not insideSpaceshipNow
	quickGearUi.mapBtn.Visible = not insideSpaceshipNow
	quickGearUi.hangarBtn.Visible = true
	quickGearUi.driveMainLbl.Text = if seatedNow then "Exit" else "Drive"

	-- 3. Top-Center `WaveThreatBar` + `RaidBossHeaderCard` (100% Cloud v14 Mission HUD Logic!)
	local mNum, mTotal, mStep, mProg, mGoal, colorMode = readMissionState()
	tracker.activeStepNumber = mStep

	local waveIdx = math.clamp(mNum, 1, math.max(1, mTotal))
	if os.clock() >= hangarModalState.deployingSubtitleUntil then
		hangarUi.playSubtitle.Text = string.format("LEO'S CITY - WAVE %d", waveIdx)
	end

	if mNum ~= tracker.prevMissionNum or mStep ~= 2 then
		tracker.remoteBossHP = nil
		tracker.remoteBossMaxHP = nil
		tracker.remoteBossShield = nil
		tracker.remoteBossMaxShield = nil
		tracker.remoteBossName = ""
		tracker.remoteBossPhaseText = ""
		if mStep ~= 2 then
			tracker.targetBossHpRatio = 1.0
			tracker.trailingBossHpRatio = 1.0
			tracker.targetBossShieldRatio = 1.0
			tracker.trailingBossShieldRatio = 1.0
		end
	end
	if tracker.missionTrackerArmed and (mStep ~= tracker.prevMissionStep or mNum ~= tracker.prevMissionNum) then
		if not isAnyModalOrMenuOpen() and not inCommandLobbyNow and not insideSpaceshipNow then
			playUiChime(if mStep == 3 or mNum > tracker.prevMissionNum then 1.24 else 1.08, 0.26)
		end
	elseif (os.clock() - tracker.hudBootClock) > 1.2 then
		tracker.missionTrackerArmed = true
	end
	tracker.prevMissionNum = mNum
	tracker.prevMissionStep = mStep

	local rawRaidTier = tonumber(player:GetAttribute("SpaceshipDifficultyTier"))
	local raidTier = math.clamp(math.floor(rawRaidTier or 1), 1, 3)
	local rawRaidTitle = sanitizeAscii(tostring(player:GetAttribute("SpaceshipMissionTitle") or ""))
	local rawRaidObjText = sanitizeAscii(tostring(player:GetAttribute("SpaceshipObjectiveText") or ""))
	local rawRaidDone = tonumber(player:GetAttribute("SpaceshipObjectivesDone"))
	local rawRaidTotal = tonumber(player:GetAttribute("SpaceshipObjectivesTotal"))
	local rawRaidEscapeAttr = player:GetAttribute("SpaceshipEscapeUnlocked")
	local raidEscapeUnlocked = (rawRaidEscapeAttr == true) or (spaceshipStage == "ESCAPE" and rawRaidTotal ~= nil and (rawRaidDone or 0) >= rawRaidTotal)
	local hasTieredRaidAttrs = (rawRaidTier ~= nil)
		or (rawRaidTitle ~= "")
		or (rawRaidObjText ~= "")
		or (rawRaidTotal ~= nil)
		or (rawRaidEscapeAttr ~= nil)
	local raidDoneCount = if rawRaidDone ~= nil then math.max(0, math.floor(rawRaidDone + 0.5)) else -1

	if
		insideSpaceshipNow ~= tracker.prevInsideSpaceship
		or (insideSpaceshipNow and (
			spaceshipStage ~= tracker.prevSpaceshipStage
			or raidDoneCount ~= tracker.prevSpaceshipDone
			or raidEscapeUnlocked ~= tracker.prevSpaceshipUnlocked
		))
	then
		if insideSpaceshipNow and not isAnyModalOrMenuOpen() then
			local chimePitch = if spaceshipStage == "DROPPING"
				then 1.38
				elseif raidEscapeUnlocked or spaceshipStage == "CORRIDOR" then 1.28
				else 1.14
			playUiChime(chimePitch, 0.28)
		end
		tracker.prevInsideSpaceship = insideSpaceshipNow
		tracker.prevSpaceshipStage = spaceshipStage
		tracker.prevSpaceshipDone = raidDoneCount
		tracker.prevSpaceshipUnlocked = raidEscapeUnlocked
	end

	local insideShelter = (player:GetAttribute("InsideSafeShelter") == true)
	local missionVerb = string.upper(sanitizeAscii(tostring(player:GetAttribute("MissionVerb") or "")))
	local liveStepLabel = string.upper(sanitizeAscii(tostring(player:GetAttribute("MissionStepLabel") or "")))
	local isBossStep = (not insideSpaceshipNow) and (colorMode == "BOSS" or mStep == 2)
	local isShelterStep = (not insideSpaceshipNow) and (not isBossStep) and (mStep == 3 or missionVerb == "SHELTER")

	if insideSpaceshipNow then
		local cam = Workspace.CurrentCamera
		local scale = math.max(0.66, uiScale.Scale)
		local logicalW = if cam and cam.ViewportSize.X > 0 then (cam.ViewportSize.X / scale) else 1280
		local escW = math.clamp(math.floor(logicalW - 44), 360, 452)
		waveUi.bar.Size = UDim2.fromOffset(escW, 60)
		waveUi.barStroke.Thickness = 2.0
		waveUi.barStroke.Transparency = 0.04
		waveUi.bossCard.Visible = false

		waveUi.waveBadge.Size = UDim2.fromOffset(82, 22)
		waveUi.waveBadge.Position = UDim2.fromOffset(8, 6)
		waveUi.statusLabel.Position = UDim2.fromOffset(96, 5)
		waveUi.statusLabel.Font = Enum.Font.GothamBlack
		waveUi.statusLabel.TextScaled = true
		waveUi.counterLabel.Size = UDim2.fromOffset(60, 22)
		waveUi.counterLabel.Position = UDim2.new(1, -12, 0, 5)
		waveUi.escapeObjectiveLabel.Visible = true

		if spaceshipStage == "DROPPING" then
			waveUi.waveBadge.BackgroundColor3 = ESCAPE_EMERALD_BRIGHT
			waveUi.waveBadgeLabel.Text = "DROP POD"
			waveUi.waveBadgeLabel.TextColor3 = DARK_INK
			waveUi.statusLabel.Size = UDim2.new(1, -116, 0, 22)
			waveUi.statusLabel.Text = if rawRaidTitle ~= "" then string.upper(rawRaidTitle) else "ESCAPE POD LAUNCHED!"
			waveUi.statusLabel.TextColor3 = ESCAPE_EMERALD_BRIGHT
			waveUi.escapeObjectiveLabel.Text = if rawRaidObjText ~= "" then string.upper(rawRaidObjText) else "DROPPING BACK TO LEO'S CITY!"
			waveUi.escapeObjectiveLabel.TextColor3 = TEXT_PRIMARY
			waveUi.counterLabel.Text = "100%"
			waveUi.counterLabel.TextColor3 = ESCAPE_EMERALD_BRIGHT
			waveUi.progressFill.BackgroundColor3 = ESCAPE_EMERALD_BRIGHT
			waveUi.progressFill.Size = UDim2.fromScale(1.0, 1)
			waveUi.barStroke.Color = ESCAPE_EMERALD_BRIGHT
		elseif hasTieredRaidAttrs then
			local tierBadgeText = if raidTier == 3 then "TIER III" elseif raidTier == 2 then "TIER II" else "TIER I"
			local tierAccent = if raidTier == 3
				then ACCENT_THREAT
				elseif raidTier == 2 then ACCENT_GOLD
				else ESCAPE_PURPLE
			local defaultRaidTitle = if raidTier == 3
				then "TIER III: MOTHERSHIP CORE RAID"
				elseif raidTier == 2 then "TIER II: CRYO-CITIZEN RESCUE"
				else "TIER I: SPACECRAFT BREACH"

			local totalGoals = math.max(1, math.floor((rawRaidTotal or 1) + 0.5))
			local doneGoals = if raidEscapeUnlocked
				then totalGoals
				else math.clamp(math.floor((rawRaidDone or 0) + 0.5), 0, totalGoals)
			local raidProg = if raidEscapeUnlocked
				then 1.0
				else math.clamp(doneGoals / totalGoals, 0.06, 1.0)

			if raidEscapeUnlocked then
				waveUi.waveBadge.BackgroundColor3 = ESCAPE_EMERALD_BRIGHT
				waveUi.waveBadgeLabel.Text = "POD OPEN"
				waveUi.waveBadgeLabel.TextColor3 = DARK_INK
				waveUi.statusLabel.Size = UDim2.new(1, -164, 0, 22)
				waveUi.statusLabel.Text = if rawRaidTitle ~= "" then string.upper(rawRaidTitle) else defaultRaidTitle
				waveUi.statusLabel.TextColor3 = ESCAPE_EMERALD_BRIGHT
				waveUi.escapeObjectiveLabel.Text = if rawRaidObjText ~= ""
					then string.upper(rawRaidObjText)
					else "ESCAPE POD UNLOCKED - LAUNCH!"
				waveUi.escapeObjectiveLabel.TextColor3 = ESCAPE_EMERALD_BRIGHT
				waveUi.counterLabel.Text = string.format("%d / %d", totalGoals, totalGoals)
				waveUi.counterLabel.TextColor3 = ESCAPE_EMERALD_BRIGHT
				waveUi.progressFill.BackgroundColor3 = ESCAPE_EMERALD_BRIGHT
				waveUi.progressFill.Size = UDim2.fromScale(1.0, 1)
				waveUi.barStroke.Color = ESCAPE_EMERALD_BRIGHT
			else
				waveUi.waveBadge.BackgroundColor3 = tierAccent
				waveUi.waveBadgeLabel.Text = tierBadgeText
				waveUi.waveBadgeLabel.TextColor3 = if raidTier == 2 then DARK_INK else TEXT_PRIMARY
				waveUi.statusLabel.Size = UDim2.new(1, -164, 0, 22)
				waveUi.statusLabel.Text = if rawRaidTitle ~= "" then string.upper(rawRaidTitle) else defaultRaidTitle
				waveUi.statusLabel.TextColor3 = if raidTier == 1 then ESCAPE_LAVENDER else TEXT_PRIMARY
				waveUi.escapeObjectiveLabel.Text = if rawRaidObjText ~= ""
					then string.upper(rawRaidObjText)
					else string.format("COMPLETE RAID OBJECTIVES (%d/%d)", doneGoals, totalGoals)
				waveUi.escapeObjectiveLabel.TextColor3 = ESCAPE_EMERALD_BRIGHT
				waveUi.counterLabel.Text = string.format("%d / %d", doneGoals, totalGoals)
				waveUi.counterLabel.TextColor3 = if raidTier == 2 then ACCENT_GOLD else TEXT_PRIMARY
				waveUi.progressFill.BackgroundColor3 = tierAccent
				waveUi.progressFill.Size = UDim2.fromScale(raidProg, 1)
				waveUi.barStroke.Color = tierAccent
			end
		elseif spaceshipStage == "CELL" then
			waveUi.waveBadge.BackgroundColor3 = ESCAPE_PURPLE
			waveUi.waveBadgeLabel.Text = "TIER I"
			waveUi.waveBadgeLabel.TextColor3 = TEXT_PRIMARY
			waveUi.statusLabel.Size = UDim2.new(1, -164, 0, 22)
			waveUi.statusLabel.Text = "ABDUCTED! ALIEN MOTHERSHIP"
			waveUi.statusLabel.TextColor3 = ESCAPE_LAVENDER
			waveUi.escapeObjectiveLabel.Text = "STEP 1: SHOOT CORE OR STEP ON RED PAD!"
			waveUi.escapeObjectiveLabel.TextColor3 = ESCAPE_EMERALD_BRIGHT
			waveUi.counterLabel.Text = "1 / 2"
			waveUi.counterLabel.TextColor3 = ESCAPE_PURPLE
			waveUi.progressFill.BackgroundColor3 = ESCAPE_PURPLE
			waveUi.progressFill.Size = UDim2.fromScale(0.38, 1)
			waveUi.barStroke.Color = ESCAPE_PURPLE
		else
			waveUi.waveBadge.BackgroundColor3 = ESCAPE_EMERALD
			waveUi.waveBadgeLabel.Text = "POD OPEN"
			waveUi.waveBadgeLabel.TextColor3 = DARK_INK
			waveUi.statusLabel.Size = UDim2.new(1, -164, 0, 22)
			waveUi.statusLabel.Text = "ESCAPE THE MOTHERSHIP!"
			waveUi.statusLabel.TextColor3 = TEXT_PRIMARY
			waveUi.escapeObjectiveLabel.Text = "STEP 2: RUN TO GREEN ESCAPE POD!"
			waveUi.escapeObjectiveLabel.TextColor3 = ESCAPE_EMERALD_BRIGHT
			waveUi.counterLabel.Text = "2 / 2"
			waveUi.counterLabel.TextColor3 = ESCAPE_EMERALD_BRIGHT
			waveUi.progressFill.BackgroundColor3 = ESCAPE_EMERALD
			waveUi.progressFill.Size = UDim2.fromScale(0.50, 1)
			waveUi.barStroke.Color = ESCAPE_EMERALD
		end
	else
		waveUi.bar.Size = UDim2.fromOffset(WAVE_BAR_W, WAVE_BAR_H)
		waveUi.barStroke.Thickness = 2.0
		waveUi.barStroke.Transparency = 0.08
		waveUi.waveBadge.Size = UDim2.fromOffset(80, 28)
		waveUi.waveBadge.Position = UDim2.fromOffset(8, 6)
		waveUi.waveBadge.BackgroundColor3 = ACCENT_GOLD
		waveUi.waveBadgeLabel.Text = string.format("WAVE %d", waveIdx)
		waveUi.waveBadgeLabel.TextColor3 = DARK_INK
		waveUi.statusLabel.Size = UDim2.new(1, -180, 0, 28)
		waveUi.statusLabel.Position = UDim2.fromOffset(96, 6)
		waveUi.statusLabel.Font = Enum.Font.GothamBlack
		waveUi.statusLabel.TextScaled = true
		waveUi.counterLabel.Size = UDim2.fromOffset(72, 28)
		waveUi.counterLabel.Position = UDim2.new(1, -12, 0, 6)
		waveUi.counterLabel.TextColor3 = TEXT_PRIMARY
		waveUi.escapeObjectiveLabel.Visible = false

		if isBossStep then
			waveUi.waveBadge.BackgroundColor3 = ACCENT_THREAT
			waveUi.waveBadgeLabel.Text = string.format("W%d BOSS", waveIdx)
			waveUi.waveBadgeLabel.TextColor3 = TEXT_PRIMARY
			waveUi.statusLabel.Text = if liveStepLabel ~= "" then liveStepLabel else "RAID BOSS"
			waveUi.statusLabel.TextColor3 = TEXT_PRIMARY
			waveUi.progressFill.BackgroundColor3 = ACCENT_THREAT

			local attrBossMax = tonumber(player:GetAttribute("MissionBossMaxHP")) or tracker.remoteBossMaxHP
			local attrBossHp = tonumber(player:GetAttribute("MissionBossHP"))
			if attrBossHp == nil then
				attrBossHp = tracker.remoteBossHP
			end
			local bossHpMaxVal = if attrBossMax and attrBossMax > 0 then attrBossMax else 950
			local bossHpVal = if attrBossHp ~= nil then math.clamp(attrBossHp, 0, bossHpMaxVal) else bossHpMaxVal
			local bossRatio = 1.0
			if attrBossMax and attrBossMax > 0 then
				bossRatio = math.clamp(bossHpVal / bossHpMaxVal, 0, 1)
			elseif mGoal > 1 and mProg > 0 then
				bossRatio = math.clamp((mGoal - mProg) / mGoal, 0, 1)
			end
			if bossRatio > tracker.trailingBossHpRatio then
				tracker.trailingBossHpRatio = bossRatio
				waveUi.bossArmorTrail.Size = UDim2.fromScale(bossRatio, 1)
			end
			tracker.targetBossHpRatio = bossRatio

			local attrShieldMax = tonumber(player:GetAttribute("MissionBossMaxShield")) or tracker.remoteBossMaxShield or 0
			local attrShieldNow = tonumber(player:GetAttribute("MissionBossShield"))
			if attrShieldNow == nil then
				attrShieldNow = tracker.remoteBossShield
			end
			local shieldMaxVal = math.max(0, math.floor(attrShieldMax + 0.5))
			local shieldNowVal = if shieldMaxVal > 0
				then math.clamp(math.floor((if attrShieldNow ~= nil then attrShieldNow else shieldMaxVal) + 0.5), 0, shieldMaxVal)
				else 0
			local shieldRatio = if shieldMaxVal > 0 then math.clamp(shieldNowVal / shieldMaxVal, 0, 1) else 0.0
			if shieldRatio > tracker.trailingBossShieldRatio then
				tracker.trailingBossShieldRatio = shieldRatio
				waveUi.bossShieldTrail.Size = UDim2.fromScale(shieldRatio, 1)
			end
			tracker.targetBossShieldRatio = shieldRatio

			local isAegisActive = (player:GetAttribute("MissionBossAegisActive") == true)
			local isOverheated = (player:GetAttribute("MissionBossOverheated") == true)
			local rawBossTitle = tostring(player:GetAttribute("MissionBossTitle") or "")
			if rawBossTitle == "" then
				rawBossTitle = tracker.remoteBossName
			end
			local cleanBossTitle = string.upper(sanitizeAscii(rawBossTitle))
			if cleanBossTitle == "" then
				cleanBossTitle = string.format("WAVE %d RAID COMMANDER", waveIdx)
			end

			waveUi.bossTitleLabel.Text = cleanBossTitle
			if isAegisActive then
				waveUi.bossPhaseLabel.Text = "DESTROY PYLONS"
				waveUi.bossPhaseLabel.TextColor3 = ACCENT_GOLD_HOVER
				waveUi.bossShieldFill.Size = UDim2.fromScale(1, 1)
			else
				if isOverheated then
					waveUi.bossPhaseLabel.Text = "CORE EXPOSED"
					waveUi.bossPhaseLabel.TextColor3 = ACCENT_GOLD_HOVER
				else
					waveUi.bossPhaseLabel.Text = string.format(
						"%s / %s",
						formatNumber(math.ceil(bossHpVal)),
						formatNumber(math.ceil(bossHpMaxVal))
					)
					waveUi.bossPhaseLabel.TextColor3 = TEXT_MUTED
				end
				waveUi.bossShieldFill.Size = UDim2.fromScale(shieldRatio, 1)
			end

			waveUi.bossArmorFill.Size = UDim2.fromScale(bossRatio, 1)
			waveUi.bossCard.Visible = not inCommandLobbyNow

			waveUi.progressFill.Size = UDim2.fromScale(math.max(0.03, bossRatio), 1)
			waveUi.counterLabel.Text = string.format("%d%%", math.clamp(math.ceil(bossRatio * 100), 0, 100))
		elseif isShelterStep then
			waveUi.bossCard.Visible = false
			waveUi.waveBadge.BackgroundColor3 = ACCENT_HP
			waveUi.waveBadgeLabel.Text = if insideShelter then "SAFE" else "SHELTER"
			waveUi.waveBadgeLabel.TextColor3 = DARK_INK
			waveUi.statusLabel.Text = if insideShelter
				then "SECTOR CLEAR"
				elseif liveStepLabel ~= "" then liveStepLabel
				else "REACH SHELTER"
			waveUi.statusLabel.TextColor3 = TEXT_PRIMARY
			waveUi.progressFill.BackgroundColor3 = ACCENT_HP
			waveUi.progressFill.Size = UDim2.fromScale(1, 1)
			waveUi.counterLabel.Text = "CLEAR"
		else
			waveUi.bossCard.Visible = false
			local nearCivic, nearCivicKind, nearCivicTitle, nearCivicProg, nearCivicGoal =
				civicObjectiveGuard.findNearbySite()

			local isCivicString = (
				missionVerb == "FIRE"
				or missionVerb == "POLICE"
				or missionVerb == "RESCUE"
				or missionVerb == "BABY"
				or missionVerb == "BABIES"
				or missionVerb == "CAT"
				or missionVerb == "CATS"
				or string.find(liveStepLabel, "RESCUE", 1, true) ~= nil
				or string.find(liveStepLabel, "BABY", 1, true) ~= nil
				or string.find(liveStepLabel, "BABIES", 1, true) ~= nil
				or string.find(liveStepLabel, "CAT", 1, true) ~= nil
				or string.find(liveStepLabel, "FIRE", 1, true) ~= nil
				or string.find(liveStepLabel, "FLAME", 1, true) ~= nil
				or string.find(liveStepLabel, "EXTINGUISH", 1, true) ~= nil
				or string.find(liveStepLabel, "POLICE", 1, true) ~= nil
				or string.find(liveStepLabel, "BARRICADE", 1, true) ~= nil
			)

			-- Never allow a distant open-world HeroicCivicMissions slot (or ANY civic string on Wave 1 outside 45 studs)
			-- to hijack the player's active Main Wave Objective banner!
			local suppressCivicHijack = (not nearCivic)
				and isCivicString
				and (waveIdx == 1 or civicObjectiveGuard.isTargetDistantOpenWorldCivic())

			local effVerb = if suppressCivicHijack then "DEFEND" else missionVerb
			local effLabel = if suppressCivicHijack then "" else civicObjectiveGuard.stripCounter(liveStepLabel)
			local effProg = mProg
			local effGoal = mGoal

			if nearCivic and waveIdx > 1 then
				effVerb = nearCivicKind
				effLabel = civicObjectiveGuard.stripCounter(nearCivicTitle)
				effProg = nearCivicProg
				effGoal = nearCivicGoal
			elseif nearCivic and waveIdx == 1 and mProg >= mGoal then
				effVerb = nearCivicKind
				effLabel = civicObjectiveGuard.stripCounter(nearCivicTitle)
				effProg = nearCivicProg
				effGoal = nearCivicGoal
			end

			local actionBadge = string.format("WAVE %d", waveIdx)
			local badgeBg = ACCENT_GOLD
			local badgeInk = DARK_INK
			local isMainWaveCombat = false

			if
				waveIdx > 1
				and (
					effVerb == "TALK"
					or string.find(effLabel, "TALK", 1, true) ~= nil
					or string.find(effLabel, "SPEAK", 1, true) ~= nil
					or string.find(effLabel, "MEET", 1, true) ~= nil
				)
			then
				actionBadge = "TALK"
				badgeBg = ESCAPE_EMERALD_BRIGHT
				badgeInk = DARK_INK
			elseif
				effVerb == "FIRE"
				or string.find(effLabel, "FIRE", 1, true) ~= nil
				or string.find(effLabel, "FLAME", 1, true) ~= nil
				or string.find(effLabel, "EXTINGUISH", 1, true) ~= nil
			then
				actionBadge = "FIRE"
				badgeBg = Color3.fromRGB(251, 146, 60)
				badgeInk = DARK_INK
			elseif
				effVerb == "POLICE"
				or string.find(effLabel, "POLICE", 1, true) ~= nil
				or string.find(effLabel, "BARRICADE", 1, true) ~= nil
				or string.find(effLabel, "OFFICER", 1, true) ~= nil
			then
				actionBadge = "POLICE"
				badgeBg = ACCENT_SHIELD
				badgeInk = DARK_INK
			elseif
				effVerb == "RESCUE"
				or effVerb == "BABY"
				or effVerb == "BABIES"
				or effVerb == "CAT"
				or effVerb == "CATS"
				or string.find(effLabel, "RESCUE", 1, true) ~= nil
				or string.find(effLabel, "BABY", 1, true) ~= nil
				or string.find(effLabel, "BABIES", 1, true) ~= nil
				or string.find(effLabel, "CAT", 1, true) ~= nil
				or string.find(effLabel, "SAVE", 1, true) ~= nil
				or string.find(effLabel, "SURVIVOR", 1, true) ~= nil
				or string.find(effLabel, "CITIZEN", 1, true) ~= nil
			then
				actionBadge = "RESCUE"
				badgeBg = ESCAPE_EMERALD_BRIGHT
				badgeInk = DARK_INK
			elseif
				waveIdx > 1
				and (
					effVerb == "ACTIVATE"
					or effVerb == "DEVICE"
					or string.find(effLabel, "ACTIVATE", 1, true) ~= nil
					or string.find(effLabel, "POWER UP", 1, true) ~= nil
					or string.find(effLabel, "PYLON", 1, true) ~= nil
					or string.find(effLabel, "RELAY", 1, true) ~= nil
					or string.find(effLabel, "TERMINAL", 1, true) ~= nil
					or string.find(effLabel, "GENERATOR", 1, true) ~= nil
				)
			then
				actionBadge = "ACTIVATE"
				badgeBg = ACCENT_SHIELD
				badgeInk = DARK_INK
			elseif
				waveIdx > 1
				and (
					effVerb == "COLLECT"
					or string.find(effLabel, "COLLECT", 1, true) ~= nil
					or string.find(effLabel, "GATHER", 1, true) ~= nil
					or string.find(effLabel, "SAMPLE", 1, true) ~= nil
					or string.find(effLabel, "CACHE", 1, true) ~= nil
				)
			then
				actionBadge = "COLLECT"
				badgeBg = ACCENT_GOLD
				badgeInk = DARK_INK
			elseif
				waveIdx > 1
				and (
					effVerb == "RAID"
					or string.find(effLabel, "SPACECRAFT", 1, true) ~= nil
					or string.find(effLabel, "MOTHERSHIP", 1, true) ~= nil
					or string.find(effLabel, "SHIP RAID", 1, true) ~= nil
				)
			then
				actionBadge = "RAID"
				badgeBg = ESCAPE_PURPLE
				badgeInk = TEXT_PRIMARY
			else
				isMainWaveCombat = true
				actionBadge = string.format("WAVE %d", waveIdx)
				badgeBg = ACCENT_GOLD
				badgeInk = DARK_INK
			end

			waveUi.waveBadge.BackgroundColor3 = badgeBg
			waveUi.waveBadgeLabel.Text = actionBadge
			waveUi.waveBadgeLabel.TextColor3 = badgeInk

			local headlineText = effLabel
			if isMainWaveCombat then
				if waveIdx == 1 or headlineText == "" or headlineText == "ALIENS" or headlineText == "RECON PATROL" then
					headlineText = "SHOOT ALIENS AHEAD"
				end
			elseif headlineText == "" then
				headlineText = if insideShelter then "SAFE SHELTER" else "SHOOT ALIENS AHEAD"
			end

			waveUi.statusLabel.Text = headlineText
			waveUi.statusLabel.TextColor3 = TEXT_PRIMARY
			waveUi.progressFill.BackgroundColor3 = badgeBg

			local progRatio = math.clamp(effProg / math.max(1, effGoal), 0, 1)
			waveUi.progressFill.Size = UDim2.fromScale(math.max(0.05, progRatio), 1)
			waveUi.counterLabel.Text = string.format("%d / %d", effProg, effGoal)
		end
	end

	-- 3B. Hangar Hub vs Walkable Squad Pod Mode vs Combat Mode Visibility
	local externalModalOpen = isExternalModalOrCutsceneOpen()
	if (not inCommandLobbyNow or player:GetAttribute("StoryCutscenePlaying") == true or player:GetAttribute("WODIntroCamActive") == true or tostring(player:GetAttribute("ActiveModal") or "") ~= "")
		and (hangarModalState.dailyOpen or hangarModalState.freeGiftOpen)
	then
		if closeHangarInternalModalsRef then
			closeHangarInternalModalsRef()
		end
	end

	do
		local nowClk = os.clock()
		local inLeaveGrace = (nowClk < clientLeaveBoothGraceUntil)
		local serverBoothId = if inLeaveGrace
			then 0
			else math.max(0, math.floor(tonumber(player:GetAttribute("InSquadBoothId") or 0) or 0))
		local effectiveBoothId = if inLeaveGrace
			then 0
			elseif serverBoothId >= 1 then serverBoothId
			else predictedBoothId

		local rawState: string
		local isLeader: boolean
		local rawCountdown: number
		local rawMaxPlayers: number
		local legacyMax = math.max(
			1,
			math.floor(tonumber(player:GetAttribute("SquadBoothMax") or Workspace:GetAttribute("SquadBoothMax")) or 4)
		)
		local curPlayers: number

		if serverBoothId >= 1 then
			rawState = tostring(player:GetAttribute("SquadBoothState") or "")
			isLeader = (player:GetAttribute("SquadBoothIsLeader") == true)
			rawCountdown = math.floor(tonumber(player:GetAttribute("SquadBoothCountdown")) or -1)
			rawMaxPlayers = math.floor(tonumber(player:GetAttribute("SquadBoothMaxPlayers")) or 0)
			local boothCountAttr = player:GetAttribute("SquadBoothCurrentPlayers")
				or player:GetAttribute("SquadBoothCount")
				or Workspace:GetAttribute("SquadBooth" .. tostring(serverBoothId) .. "Count")
			curPlayers = math.max(1, math.floor(tonumber(boothCountAttr) or 1))
		elseif effectiveBoothId >= 1 then
			local wsPrefix = "SquadBooth" .. tostring(effectiveBoothId)
			local wsCount = math.max(0, math.floor(tonumber(Workspace:GetAttribute(wsPrefix .. "Count")) or 0))
			local wsState = tostring(Workspace:GetAttribute(wsPrefix .. "State") or "")
			local wsMax = math.max(0, math.floor(tonumber(Workspace:GetAttribute(wsPrefix .. "Max")) or 0))
			local wsCd = math.floor(tonumber(Workspace:GetAttribute(wsPrefix .. "Countdown")) or -1)
			if wsCount == 0 then
				isLeader = true
				if predictedConfiguredMax >= 1 then
					rawState = "Countdown"
					rawMaxPlayers = predictedConfiguredMax
					rawCountdown = if predictedConfiguredMax == 1 then 5 else 15
				else
					rawState = "Configuring"
					rawMaxPlayers = 0
					rawCountdown = -1
				end
				curPlayers = 1
			else
				isLeader = false
				rawState = if wsState == "Configuring" or wsState == "Countdown" then wsState else "Countdown"
				rawMaxPlayers = if wsMax >= 1 then wsMax else 4
				rawCountdown = if wsCd > 0 then wsCd else 10
				curPlayers = math.clamp(wsCount + 1, 1, 4)
			end
		else
			rawState = ""
			isLeader = false
			rawCountdown = -1
			rawMaxPlayers = 0
			curPlayers = 1
		end

		local squadBoothId = effectiveBoothId
		local boothState = rawState
		if squadBoothId >= 1 and boothState == "" then
			boothState = if rawCountdown > 0 then "Countdown" else "Configuring"
		end

		local showPhaseAModal = false
		local showPhaseBCard = false

		if inCommandLobbyNow then
			toastUi.toastBtn.Visible = false
			if squadBoothId >= 1 and not externalModalOpen and not hangarModalState.dailyOpen and not hangarModalState.freeGiftOpen then
				if boothState == "Configuring" and isLeader then
					showPhaseAModal = true
					squadBoothUi.modalTitle.Text = string.format("SQUAD POD #%d", squadBoothId)
					local isConsolePlat = (tostring(player:GetAttribute("ActiveInputPlatform") or "") == "Console")
					squadBoothUi.modalSubtitle.Text = if isConsolePlat
						then "HOW MANY PLAYERS?  (TOUCHPAD: CURSOR | [X]: SOLO)"
						else "HOW MANY DEFENDERS CAN JOIN?"
					squadBoothUi.isFinalThreePulse = false
					squadBoothUi.lastChimedSecond = -1
				else
					showPhaseBCard = true
					local effectiveMax = if boothState == "Countdown" and rawMaxPlayers > 0
						then math.clamp(rawMaxPlayers, 1, 4)
						elseif boothState == "Countdown" then math.clamp(legacyMax, 1, 4)
						else 4
					local clampedCur = math.clamp(curPlayers, 1, effectiveMax)

					squadBoothUi.cardStatusLbl.Text = string.format(
						"SQUAD POD #%d  |  PLAYERS: %d / %d",
						squadBoothId,
						clampedCur,
						effectiveMax
					)

					for sIdx, pipEntry in ipairs(squadBoothUi.slotPips) do
						local withinMax = (sIdx <= effectiveMax)
						pipEntry.frame.Visible = withinMax
						if withinMax then
							local filled = (sIdx <= clampedCur)
							pipEntry.frame.BackgroundColor3 = if filled then EMERALD_CTA else Color3.fromRGB(51, 65, 85)
							pipEntry.stroke.Color = if filled then EMERALD_CTA_HOVER else BORDER_SLATE
							pipEntry.stroke.Transparency = if filled then 0.05 else 0.25
						end
					end

					if boothState == "Configuring" then
						squadBoothUi.isFinalThreePulse = false
						squadBoothUi.lastChimedSecond = -1
						squadBoothUi.countdownBadgeText.Text = "HOST SELECTING SQUAD SIZE..."
						squadBoothUi.countdownBadgeText.TextColor3 = ACCENT_GOLD_HOVER
						squadBoothUi.countdownBadge.BackgroundColor3 = AMBER_BADGE_BG
						squadBoothUi.countdownBadgeStroke.Color = ACCENT_GOLD
						squadBoothUi.countdownCardStroke.Color = BORDER_DARK
						squadBoothUi.cardTopSpine.BackgroundColor3 = ACCENT_GOLD
						squadBoothUi.countdownBadgeScale.Scale = 1.0
					else
						local dispSec = math.max(1, if rawCountdown > 0 then rawCountdown else 5)
						local finalThree = (dispSec <= 3)
						squadBoothUi.isFinalThreePulse = finalThree
						squadBoothUi.countdownBadgeText.Text = string.format("STARTING IN %ds", dispSec)

						if finalThree then
							squadBoothUi.countdownBadgeText.TextColor3 = Color3.fromRGB(167, 243, 208)
							squadBoothUi.countdownBadge.BackgroundColor3 = EMERALD_BADGE_BG
							squadBoothUi.countdownBadgeStroke.Color = EMERALD_CTA
							squadBoothUi.cardTopSpine.BackgroundColor3 = EMERALD_CTA
							if squadBoothUi.lastChimedSecond ~= dispSec then
								squadBoothUi.lastChimedSecond = dispSec
								playUiChime(if dispSec == 1 then 1.44 else 1.24, 0.22)
								squadBoothUi.countdownBadgeScale.Scale = 1.05
								TweenService:Create(
									squadBoothUi.countdownBadgeScale,
									TweenInfo.new(0.20, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
									{ Scale = 1.0 }
								):Play()
							end
						else
							squadBoothUi.lastChimedSecond = -1
							squadBoothUi.countdownBadgeText.TextColor3 = ACCENT_GOLD_HOVER
							squadBoothUi.countdownBadge.BackgroundColor3 = AMBER_BADGE_BG
							squadBoothUi.countdownBadgeStroke.Color = ACCENT_GOLD
							squadBoothUi.cardTopSpine.BackgroundColor3 = ACCENT_GOLD
							squadBoothUi.countdownBadgeScale.Scale = 1.0
						end
					end

					local canStartNow = isLeader and (boothState == "Countdown")
					squadBoothUi.startNowBtn.Visible = canStartNow
					squadBoothUi.startNowBtn.Active = canStartNow
					squadBoothUi.startNowBtn.Selectable = canStartNow
					squadBoothUi.startNowBtn.NextSelectionRight = squadBoothUi.leaveCardBtn
					squadBoothUi.leaveCardBtn.NextSelectionLeft = if canStartNow then squadBoothUi.startNowBtn else nil
					if canStartNow then
						squadBoothUi.leaveCardBtn.Size = UDim2.new(0.42, -12, 0, 36)
						squadBoothUi.leaveCardBtn.Position = UDim2.new(0.58, 0, 0, 74)
					else
						squadBoothUi.leaveCardBtn.Size = UDim2.new(1, -24, 0, 36)
						squadBoothUi.leaveCardBtn.Position = UDim2.fromOffset(12, 74)
					end
				end
			else
				squadBoothUi.isFinalThreePulse = false
				squadBoothUi.lastChimedSecond = -1
			end
		else
			squadBoothUi.isFinalThreePulse = false
			squadBoothUi.lastChimedSecond = -1
		end

		squadBoothUi.modalScrim.Visible = showPhaseAModal
		squadBoothUi.partyModal.Visible = showPhaseAModal
		squadBoothUi.countdownCard.Visible = showPhaseBCard
		setSquadBoothModalLock(showPhaseAModal)

		if showPhaseBCard and inCommandLobbyNow and not externalModalOpen then
			local activePlat = tostring(player:GetAttribute("ActiveInputPlatform") or "")
			local cursorOn = isGamepadCursorCurrentlyEnabled()
			if activePlat == "Console" or cursorOn then
				local targetCardBtn: GuiObject = if squadBoothUi.startNowBtn.Visible
					then squadBoothUi.startNowBtn
					else squadBoothUi.leaveCardBtn
				if not squadBoothUi.countdownCardFocused then
					squadBoothUi.countdownCardFocused = true
					if not cursorOn then
						GuiService.SelectedObject = targetCardBtn
					end
				elseif not cursorOn and (
					GuiService.SelectedObject == nil
					or not GuiService.SelectedObject:IsDescendantOf(squadBoothUi.countdownCard)
					or not GuiService.SelectedObject.Visible
				) then
					GuiService.SelectedObject = targetCardBtn
				end
			end
		elseif not showPhaseAModal and not showPhaseBCard then
			releaseSquadBoothGamepadCursorIfDone()
		end

		-- Hangar Hub Visibility vs Walk Mode
		hangarUi.hub.Visible = inCommandLobbyNow and (not externalModalOpen)
		hangarUi.identityBlock.Visible = not walkModeNow
		hangarUi.featuredCardBtn.Visible = not walkModeNow
		hangarUi.upgradeStack.Visible = not walkModeNow
		hangarUi.bottomLeftGroup.Visible = not walkModeNow
		hangarUi.playBtn.Visible = not walkModeNow
		hangarUi.squadWalkBtn.Text = if walkModeNow then "BACK TO HANGAR" else "4P SQUAD PODS"
		hangarUi.squadWalkStroke.Color = if walkModeNow then ACCENT_GOLD_HOVER else ESCAPE_EMERALD_BRIGHT

		local showHotspotsNow = inCommandLobbyNow
			and (not walkModeNow)
			and (not externalModalOpen)
			and (not hangarModalState.dailyOpen)
			and (not hangarModalState.freeGiftOpen)
			and (not showPhaseAModal)
		hangarUi.hotspotsHost.Visible = showHotspotsNow
		if not showHotspotsNow then
			for _, hs in ipairs(hangarUi.hotspots) do
				hs.btn.Visible = false
			end
		end

		-- Combat HUD Visibility
		waveUi.bar.Visible = not inCommandLobbyNow
		waveUi.bossCard.Visible = (not inCommandLobbyNow) and isBossStep
		waveUi.combatWalletPill.Visible = not inCommandLobbyNow
		radarUi.radar.Visible = not inCommandLobbyNow
		radarUi.legendStrip.Visible = false
		vitalsUi.card.Visible = not inCommandLobbyNow
		vitalsUi.advisorBtn.Visible = false
		toastUi.sideStoryCard.Visible = false
		loadoutDriveUi.card.Visible = not inCommandLobbyNow
		waveUi.combatTouchUtilityBar.Visible = (not inCommandLobbyNow) and layoutCoords.isTouch
	end

	syncExternalEmotePill()

	local rawIntegrity = math.clamp(
		math.floor((tonumber(player:GetAttribute("CityIntegrity") or Workspace:GetAttribute("CityIntegrity")) or 100) + 0.5),
		0,
		100
	)
	tracker.currentCityIntegrity = rawIntegrity

	local showCombatCenter = (not externalModalOpen)
		and (not hangarModalState.dailyOpen)
		and (not hangarModalState.freeGiftOpen)
		and (not inCommandLobbyNow)
	crosshairUi.host.Visible = showCombatCenter
	if not showCombatCenter then
		crosshairUi.hitmarkerContainer.Visible = false
	end
	damageFeedbackUi.arcLayer.Visible = showCombatCenter
	gui.Enabled = not externalModalOpen
end
refreshHUDStatsRef = refreshHUDStats

--------------------------------------------------------------------------------
-- Walkable 4-Player Squad Pod & Sky Shop Ring Sensor Loop (Active in HangarWalkMode!)
--------------------------------------------------------------------------------
;(function()
	local FALLBACK_SQUAD_BOOTH_CENTERS: { Vector3 } = {
		Vector3.new(-32.0, 320.4, 380.5),
		Vector3.new(0.0, 320.4, 380.5),
		Vector3.new(32.0, 320.4, 380.5),
	}
	type SkyShopPadEntry = {
		ModalTarget: string,
		X: number,
		Y: number,
		Z: number,
	}
	local FALLBACK_SKY_SHOP_PAD_SPECS: { SkyShopPadEntry } = {
		{ ModalTarget = "Booth_Weapons", X = -47.5, Y = 320.4, Z = 412.0 },
		{ ModalTarget = "Booth_Vests", X = -47.5, Y = 320.4, Z = 433.0 },
		{ ModalTarget = "Booth_Upgrades", X = -47.5, Y = 320.4, Z = 454.0 },
		{ ModalTarget = "Booth_Vehicles", X = 47.5, Y = 320.4, Z = 412.0 },
		{ ModalTarget = "Booth_VIP", X = 47.5, Y = 320.4, Z = 454.0 },
	}

	local cachedRingByBooth: { [Instance]: BasePart } = setmetatable({}, { __mode = "k" }) :: any
	local liveSkyShopPads: { SkyShopPadEntry } = {}

	local function collectLiveSkyShopPads(): { SkyShopPadEntry }
		table.clear(liveSkyShopPads)
		local lobbyBase = Workspace:FindFirstChild("CommandLobbyBase")
		local skyShopFolder = lobbyBase and lobbyBase:FindFirstChild("SkyShopBooths")
		if not skyShopFolder then
			return FALLBACK_SKY_SHOP_PAD_SPECS
		end

		local defaultFloorY = if lobbyBase then (tonumber(lobbyBase:GetAttribute("FloorTopY")) or 320.4) else 320.4
		for _, boothObj in ipairs(skyShopFolder:GetChildren()) do
			local ring: BasePart? = cachedRingByBooth[boothObj]
			if not (ring and ring.Parent and ring:IsDescendantOf(boothObj)) then
				local directRing = boothObj:FindFirstChild("BoothFloorSteelOuterRing")
				if directRing and directRing:IsA("BasePart") then
					ring = directRing
				else
					local nestedRing = boothObj:FindFirstChild("BoothFloorSteelOuterRing", true)
					if nestedRing and nestedRing:IsA("BasePart") then
						ring = nestedRing
					else
						ring = nil
					end
				end
				if ring then
					cachedRingByBooth[boothObj] = ring
				end
			end

			local rawTarget = (if ring then ring:GetAttribute("ModalTarget") else nil)
				or boothObj:GetAttribute("ModalTarget")
				or boothObj:GetAttribute("BoothModalTarget")
			local modalTarget = normalizeLobbyBoothModalTarget(rawTarget, boothObj.Name)
			if modalTarget then
				local padPos: Vector3? = nil
				if ring then
					padPos = ring.Position
				else
					local padAttr = boothObj:GetAttribute("PadCenter")
					if typeof(padAttr) == "Vector3" then
						padPos = padAttr
					elseif boothObj:IsA("Model") then
						local piv = if boothObj.PrimaryPart then boothObj.PrimaryPart.Position else boothObj:GetPivot().Position
						local inwardX = if math.abs(piv.X) >= 52.0
							then (piv.X + (if piv.X < 0 then 8.5 else -8.5))
							else piv.X
						padPos = Vector3.new(inwardX, defaultFloorY, piv.Z)
					end
				end
				if padPos then
					table.insert(liveSkyShopPads, {
						ModalTarget = modalTarget,
						X = padPos.X,
						Y = padPos.Y,
						Z = padPos.Z,
					})
				end
			end
		end

		if #liveSkyShopPads == 0 then
			return FALLBACK_SKY_SHOP_PAD_SPECS
		end
		return liveSkyShopPads
	end

	local clientLatchedShopPad: string? = nil
	local wasInLeaveGrace = false

	local function resolveSquadBoothCenter(bIdx: number): Vector3
		local lobbyBase = Workspace:FindFirstChild("CommandLobbyBase")
		if lobbyBase then
			local boothModel = lobbyBase:FindFirstChild("SquadDeployBooth_" .. tostring(bIdx))
			if boothModel then
				local centerAttr = boothModel:GetAttribute("BoothCenter")
				if typeof(centerAttr) == "Vector3" then
					return centerAttr
				end
				if boothModel:IsA("Model") and boothModel.PrimaryPart then
					local primPos = boothModel.PrimaryPart.Position
					local floorY = tonumber(lobbyBase:GetAttribute("FloorTopY")) or 320.4
					return Vector3.new(primPos.X, floorY, primPos.Z)
				end
			end
		end
		return FALLBACK_SQUAD_BOOTH_CENTERS[bIdx] or FALLBACK_SQUAD_BOOTH_CENTERS[1]
	end

	local function isPosInsidePredictedBooth(pos: Vector3, center: Vector3): boolean
		local dz = pos.Z - center.Z
		return math.abs(pos.X - center.X) <= 7.15
			and dz >= -5.15
			and dz <= 6.35
			and math.abs(pos.Y - center.Y) <= 8.8
	end

	local function triggerPredictedLobbyBoothPad(modalTarget: string)
		player:SetAttribute("LobbyBoothScope", modalTarget)
		player:SetAttribute("OpenGarageTab", modalTarget)
		player:SetAttribute("ShopRequestedTab", modalTarget)
		player:SetAttribute("RequestedShopTab", modalTarget)
		openSpeedShopDirectTab(modalTarget)
		fireTouchShopPadImmediate(modalTarget)
	end

	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		local inLeaveGrace = (now < clientLeaveBoothGraceUntil)
		if wasInLeaveGrace and not inLeaveGrace then
			wasInLeaveGrace = false
			refreshHUDStats()
		elseif inLeaveGrace then
			wasInLeaveGrace = true
		end

		if player:GetAttribute("InCommandLobby") ~= true then
			clientLatchedShopPad = nil
			if predictedBoothId ~= 0 then
				predictedBoothId = 0
				predictedConfiguredMax = 0
				refreshHUDStats()
			end
			releaseSquadBoothGamepadCursorIfDone()
			return
		end

		if player:GetAttribute("HangarWalkMode") ~= true then
			clientLatchedShopPad = nil
			if predictedBoothId ~= 0 then
				predictedBoothId = 0
				predictedConfiguredMax = 0
				refreshHUDStats()
			end
			return
		end

		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not (hum and hum.Health > 0 and hrp) then
			clientLatchedShopPad = nil
			if predictedBoothId ~= 0 then
				predictedBoothId = 0
				predictedConfiguredMax = 0
				refreshHUDStats()
			end
			return
		end

		local pos = hrp.Position

		if not hum.Sit and hum.SeatPart == nil then
			local activePads = collectLiveSkyShopPads()
			local latchedDistXZ = math.huge
			if clientLatchedShopPad ~= nil then
				local stillNear = false
				for _, pad in ipairs(activePads) do
					if pad.ModalTarget == clientLatchedShopPad and math.abs(pos.Y - pad.Y) <= 8.5 then
						local dx = pos.X - pad.X
						local dz = pos.Z - pad.Z
						local distXZ = math.sqrt(dx * dx + dz * dz)
						if distXZ <= 6.60 then
							stillNear = true
							latchedDistXZ = distXZ
							break
						end
					end
				end
				if not stillNear then
					clientLatchedShopPad = nil
				else
					for _, pad in ipairs(activePads) do
						if pad.ModalTarget ~= clientLatchedShopPad and math.abs(pos.Y - pad.Y) <= 7.8 then
							local dx = pos.X - pad.X
							local dz = pos.Z - pad.Z
							local distXZ = math.sqrt(dx * dx + dz * dz)
							if distXZ <= 5.35 and (distXZ + 0.25) < latchedDistXZ then
								clientLatchedShopPad = pad.ModalTarget
								triggerPredictedLobbyBoothPad(pad.ModalTarget)
								break
							end
						end
					end
				end
			end

			if clientLatchedShopPad == nil and not isAnyModalOrMenuOpen() then
				local bestPad: SkyShopPadEntry? = nil
				local bestDistXZ = math.huge
				for _, pad in ipairs(activePads) do
					local dx = pos.X - pad.X
					local dz = pos.Z - pad.Z
					local distXZ = math.sqrt(dx * dx + dz * dz)
					if distXZ <= 5.35 and math.abs(pos.Y - pad.Y) <= 7.8 and distXZ < bestDistXZ then
						bestDistXZ = distXZ
						bestPad = pad
					end
				end
				if bestPad then
					clientLatchedShopPad = bestPad.ModalTarget
					if predictedBoothId ~= 0 then
						predictedBoothId = 0
						predictedConfiguredMax = 0
					end
					triggerPredictedLobbyBoothPad(bestPad.ModalTarget)
				end
			end
		end

		if inLeaveGrace then
			if predictedBoothId ~= 0 then
				predictedBoothId = 0
				predictedConfiguredMax = 0
				refreshHUDStats()
			end
			return
		end

		local serverBoothId = math.max(0, math.floor(tonumber(player:GetAttribute("InSquadBoothId") or 0) or 0))
		if serverBoothId >= 1 then
			if predictedBoothId ~= 0 then
				predictedBoothId = 0
				predictedConfiguredMax = 0
			end
			return
		end

		if clientLatchedShopPad ~= nil or isAnyModalOrMenuOpen() then
			if predictedBoothId ~= 0 then
				predictedBoothId = 0
				predictedConfiguredMax = 0
				refreshHUDStats()
			end
			return
		end

		local matchedBoothIdx = 0
		for bIdx = 1, 3 do
			if isPosInsidePredictedBooth(pos, resolveSquadBoothCenter(bIdx)) then
				matchedBoothIdx = bIdx
				break
			end
		end

		if matchedBoothIdx >= 1 then
			if predictedBoothId ~= matchedBoothIdx then
				local wsPrefix = "SquadBooth" .. tostring(matchedBoothIdx)
				local wsCount = math.max(0, math.floor(tonumber(Workspace:GetAttribute(wsPrefix .. "Count")) or 0))
				local wsState = tostring(Workspace:GetAttribute(wsPrefix .. "State") or "")
				local wsMax = math.max(0, math.floor(tonumber(Workspace:GetAttribute(wsPrefix .. "Max")) or 0))
				local isAlreadyFull = (wsState == "Countdown" and wsMax >= 1 and wsCount >= wsMax) or (wsCount >= 4)

				fireEnterSquadBoothImmediate(matchedBoothIdx)
				if not isAlreadyFull then
					predictedBoothId = matchedBoothIdx
					predictedEnteredAt = now
					predictedConfiguredMax = 0
					playUiChime(1.24, 0.28)
					refreshHUDStats()
				end
			elseif (now - predictedEnteredAt) > 1.5 and serverBoothId == 0 then
				predictedBoothId = 0
				predictedConfiguredMax = 0
				refreshHUDStats()
			end
		elseif predictedBoothId ~= 0 then
			predictedBoothId = 0
			predictedConfiguredMax = 0
			refreshHUDStats()
		end
	end)
end)()

player.AttributeChanged:Connect(function(attrName: string)
	if attrName == "UIModalOpen" or attrName == "DailyRewardsModalOpen" or attrName == "FreeGiftModalOpen" then
		return
	end
	if attrName == "EquippedVehicle" or attrName == "SelectedVehicle" then
		cachedHangarVehicle = nil
		hangarVehicleSearchAccum = 0.25
	end
	refreshHUDStats()
end)
Workspace:GetAttributeChangedSignal("CityIntegrity"):Connect(refreshHUDStats)
Workspace:GetAttributeChangedSignal("CitizensProtected"):Connect(refreshHUDStats)
Workspace:GetAttributeChangedSignal("SideMissionActive"):Connect(refreshHUDStats)
Workspace:GetAttributeChangedSignal("SideMissionProgress"):Connect(refreshHUDStats)
Workspace:GetAttributeChangedSignal("AliensRemaining"):Connect(refreshHUDStats)
Workspace:GetAttributeChangedSignal("SquadBooth1Count"):Connect(refreshHUDStats)
Workspace:GetAttributeChangedSignal("SquadBooth2Count"):Connect(refreshHUDStats)
Workspace:GetAttributeChangedSignal("SquadBooth3Count"):Connect(refreshHUDStats)
Workspace:GetAttributeChangedSignal("SquadBooth1State"):Connect(refreshHUDStats)
Workspace:GetAttributeChangedSignal("SquadBooth2State"):Connect(refreshHUDStats)
Workspace:GetAttributeChangedSignal("SquadBooth3State"):Connect(refreshHUDStats)
Workspace:GetAttributeChangedSignal("SquadBooth1Max"):Connect(refreshHUDStats)
Workspace:GetAttributeChangedSignal("SquadBooth2Max"):Connect(refreshHUDStats)
Workspace:GetAttributeChangedSignal("SquadBooth3Max"):Connect(refreshHUDStats)
Workspace:GetAttributeChangedSignal("SquadBoothMax"):Connect(refreshHUDStats)

-- Remote Listeners
task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
	if not remotes then
		return
	end
	local function connectRemote(name: string, fn: (...any) -> ())
		local r = remotes:FindFirstChild(name)
		if r and r:IsA("RemoteEvent") then
			r.OnClientEvent:Connect(fn)
		end
	end

	connectRemote("BossUpdate", function(arg1: any, arg2: any)
		if typeof(arg1) == "number" and typeof(arg2) == "number" and arg2 > 0 then
			tracker.remoteBossHP = math.max(0, arg1)
			tracker.remoteBossMaxHP = arg2
			refreshHUDStats()
		elseif type(arg1) == "table" then
			local hp = tonumber(arg1.HP or arg1.BossHP or arg1.Health)
			local maxHp = tonumber(arg1.MaxHP or arg1.BossMaxHP or arg1.MaxHealth)
			if hp ~= nil and maxHp ~= nil and maxHp > 0 then
				tracker.remoteBossHP = math.max(0, hp)
				tracker.remoteBossMaxHP = maxHp
				refreshHUDStats()
			end
		end
	end)

	connectRemote("AlienWaveStateUpdated", function(payload: any)
		if type(payload) == "table" then
			if typeof(payload.CityIntegrity) == "number" then
				player:SetAttribute("CityIntegrity", payload.CityIntegrity)
			end
			if typeof(payload.Wave) == "number" then
				player:SetAttribute("MissionNumber", payload.Wave)
			end
			if typeof(payload.CitizensProtected) == "number" then
				player:SetAttribute("CitizensProtected", payload.CitizensProtected)
			end
			if payload.BossActive == true then
				if type(payload.BossHP) == "number" then
					tracker.remoteBossHP = payload.BossHP
				end
				if type(payload.BossMaxHP) == "number" and payload.BossMaxHP > 0 then
					tracker.remoteBossMaxHP = payload.BossMaxHP
				end
				if type(payload.BossShield) == "number" then
					tracker.remoteBossShield = payload.BossShield
				end
				if type(payload.BossMaxShield) == "number" then
					tracker.remoteBossMaxShield = payload.BossMaxShield
				end
				if type(payload.BossName) == "string" and payload.BossName ~= "" then
					tracker.remoteBossName = payload.BossName
				end
				if type(payload.BossPhaseText) == "string" and payload.BossPhaseText ~= "" then
					tracker.remoteBossPhaseText = payload.BossPhaseText
				end
			end
		end
		refreshHUDStats()
	end)

	connectRemote("ShelterStatusUpdated", function(arg1: any)
		if type(arg1) == "boolean" then
			player:SetAttribute("InsideSafeShelter", arg1)
		elseif type(arg1) == "table" then
			if type(arg1.InsideSafeShelter) == "boolean" then
				player:SetAttribute("InsideSafeShelter", arg1.InsideSafeShelter)
			elseif type(arg1.InsideShelter) == "boolean" then
				player:SetAttribute("InsideSafeShelter", arg1.InsideShelter)
			end
		end
		refreshHUDStats()
	end)

	connectRemote("MilestoneUnlocked", function(payload: any)
		playUiChime(1.30, 0.30)
		local msTitle = "COMMANDER PRIZE READY"
		if type(payload) == "table" then
			msTitle = tostring(payload.Title or payload.MilestoneTitle or payload.Name or msTitle)
		elseif type(payload) == "string" and payload ~= "" then
			msTitle = payload
		end
		toastUi.showToast("REWARD READY [J]", msTitle, ACCENT_GOLD, "Awards", true)
		refreshHUDStats()
	end)

	connectRemote("SideStoryStateUpdated", function(payload: any)
		if type(payload) == "table" then
			if payload.ChapterJustCompleted == true or payload.ArcJustCompleted == true then
				playUiChime(1.25, 0.28)
				local bannerTitle = tostring(payload.ToastTitle or payload.ArcTitle or payload.Title or "RESISTANCE ARC UPDATED")
				toastUi.showToast(
					if payload.ArcJustCompleted == true then "STORY ARC COMPLETE" else "CHAPTER COMPLETE",
					bannerTitle,
					ACCENT_GOLD,
					"Map",
					true
				)
			end
		end
		refreshHUDStats()
	end)

	connectRemote("Notification", function(arg1: any, arg2: any)
		if type(arg1) == "table" then
			local cat = string.upper(tostring(arg1.Category or "INFO"))
			local accent = if cat == "DANGER" or cat == "WARNING" then ACCENT_THREAT else ACCENT_GOLD
			local hdr = tostring(arg1.Title or "TACTICAL COMMS")
			local body = tostring(arg1.Message or arg1.Text or "")
			if body ~= "" then
				toastUi.showToast(hdr, body, accent, "Map", false)
			end
		elseif type(arg1) == "string" and type(arg2) == "string" and arg2 ~= "" then
			toastUi.showToast(arg1, arg2, ACCENT_GOLD, "Map", false)
		end
	end)

	for _, rName in ipairs({
		"SideMissionUpdated",
		"MissionUpdate",
		"MissionStateUpdated",
		"CampaignUpdate",
		"WalletUpdated",
		"ProfileSync",
		"LevelUp",
		"XPGained",
	}) do
		connectRemote(rName, function()
			refreshHUDStats()
		end)
	end
end)

--------------------------------------------------------------------------------
-- Keyboard & Gamepad Shortcuts (`[1/2/3]` Swap, `[T]` View, `[J]` Rewards, `[N]`, `[R]`, `[G]`)
--------------------------------------------------------------------------------
local lastCameraModeChangedAt = 0.0
player:GetAttributeChangedSignal("OnFootCameraMode"):Connect(function()
	lastCameraModeChangedAt = os.clock()
end)

UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if UserInputService:GetFocusedTextBox() then
		return
	end

	if input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB then
		if hangarModalState.dailyOpen or hangarModalState.freeGiftOpen then
			if closeHangarInternalModalsRef then
				closeHangarInternalModalsRef()
			end
			return
		end
	end

	local activeBoothId = getEffectiveSquadBoothId()
	if player:GetAttribute("InCommandLobby") == true and activeBoothId >= 1 and not isAnyModalOrMenuOpen() then
		local serverBoothId = math.max(0, math.floor(tonumber(player:GetAttribute("InSquadBoothId") or 0) or 0))
		local bState: string
		local isLeader: boolean
		if serverBoothId >= 1 then
			bState = tostring(player:GetAttribute("SquadBoothState") or "")
			isLeader = (player:GetAttribute("SquadBoothIsLeader") == true)
		else
			local wsCount = math.max(
				0,
				math.floor(tonumber(Workspace:GetAttribute("SquadBooth" .. tostring(activeBoothId) .. "Count")) or 0)
			)
			isLeader = (wsCount == 0)
			bState = if isLeader and predictedConfiguredMax == 0 then "Configuring" else "Countdown"
		end

		if squadBoothUi.partyModal.Visible and bState == "Configuring" and isLeader then
			if input.KeyCode == Enum.KeyCode.One then
				fireConfigureSquadBooth(activeBoothId, 1)
				return
			elseif input.KeyCode == Enum.KeyCode.Two then
				fireConfigureSquadBooth(activeBoothId, 2)
				return
			elseif input.KeyCode == Enum.KeyCode.Three then
				fireConfigureSquadBooth(activeBoothId, 3)
				return
			elseif input.KeyCode == Enum.KeyCode.Four then
				fireConfigureSquadBooth(activeBoothId, 4)
				return
			elseif input.KeyCode == Enum.KeyCode.ButtonA and not processed and GuiService.SelectedObject == nil then
				fireConfigureSquadBooth(activeBoothId, 1)
				return
			elseif input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB then
				fireLeaveSquadBooth(activeBoothId)
				return
			end
		elseif bState == "Countdown" then
			if isLeader and (input.KeyCode == Enum.KeyCode.E or input.KeyCode == Enum.KeyCode.ButtonX) then
				fireStartSquadBoothNow(activeBoothId)
				return
			elseif input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.ButtonB then
				fireLeaveSquadBooth(activeBoothId)
				return
			end
		elseif input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.ButtonB then
			fireLeaveSquadBooth(activeBoothId)
			return
		end
	end

	if processed then
		return
	end
	if
		input.KeyCode == Enum.KeyCode.One
		or input.KeyCode == Enum.KeyCode.Two
		or input.KeyCode == Enum.KeyCode.Three
	then
		if not isAnyModalOrMenuOpen() then
			local slotIdx = if input.KeyCode == Enum.KeyCode.One
				then 1
				elseif input.KeyCode == Enum.KeyCode.Two then 2
				else 3
			local ownedWeapons = getOwnedWeaponsOrderedHud()
			local targetWid = ownedWeapons[slotIdx] or ""
			if targetWid ~= "" then
				if isCharacterSeatedInVehicle() or player:GetAttribute("InCommandLobby") == true then
					quickEquipOwnedWeaponHud(targetWid)
				else
					task.delay(0.08, function()
						if tostring(player:GetAttribute("EquippedWeapon") or "") ~= targetWid then
							quickEquipOwnedWeaponHud(targetWid)
						end
					end)
				end
			end
		end
	elseif input.KeyCode == Enum.KeyCode.T then
		if not isAnyModalOrMenuOpen() and not isCharacterSeatedInVehicle() then
			task.defer(function()
				if (os.clock() - lastCameraModeChangedAt) > 0.05 then
					toggleOnFootCameraView()
				end
			end)
		end
	elseif input.KeyCode == Enum.KeyCode.J then
		if not isAnyModalOrMenuOpen() then
			local prevOpenReq = tonumber(player:GetAttribute("OpenAwardsHubRequested")) or 0
			task.defer(function()
				if not isAnyModalOrMenuOpen() and (tonumber(player:GetAttribute("OpenAwardsHubRequested")) or 0) == prevOpenReq then
					requestOpenAwardsHub()
				end
			end)
		end
	elseif input.KeyCode == Enum.KeyCode.N then
		if tracker.canAffordNextCar and not isAnyModalOrMenuOpen() then
			tryQuickUnlockNextVehicle()
		end
	elseif input.KeyCode == Enum.KeyCode.R then
		if not isAnyModalOrMenuOpen() and not isPlayerInsideSpaceship() then
			triggerQuickAction("Flip")
		end
	elseif input.KeyCode == Enum.KeyCode.G then
		triggerQuickAction("Outfit")
	end
end)

--------------------------------------------------------------------------------
-- RenderStepped: 3D Hangar Hotspot Projection, Deal Countdown, Reticle & Radar
--------------------------------------------------------------------------------
local animClock = 0.0
local crosshairRayAccum = 0.0
local cachedRayOnTarget = false
local crosshairRayParams = RaycastParams.new()
crosshairRayParams.FilterType = Enum.RaycastFilterType.Exclude
crosshairRayParams.IgnoreWater = true

local lastDealTimerSecond = -1
local hotspotScreenPts: { { x: number, y: number, vis: boolean } } = {
	{ x = 0, y = 0, vis = false },
	{ x = 0, y = 0, vis = false },
	{ x = 0, y = 0, vis = false },
	{ x = 0, y = 0, vis = false },
	{ x = 0, y = 0, vis = false },
}

local function updateHangarHotspotsAndDealTimer(dt: number)
	-- 1. Live `HH:MM:SS` Countdown on `-70%` Featured Exotic Square Card
	local nowUnix = os.time()
	if nowUnix ~= lastDealTimerSecond then
		lastDealTimerSecond = nowUnix
		local remSec = 86400 - (nowUnix % 86400)
		local hh = remSec // 3600
		local mm = (remSec % 3600) // 60
		local ss = remSec % 60
		hangarUi.dealTimerLbl.Text = string.format("%02d:%02d:%02d", hh, mm, ss)
	end

	-- 2. Project 5 Circular Double-Ring Upgrade Hotspot Bubbles onto 3D Hangar Vehicle
	local showHotspots = (player:GetAttribute("HangarWalkMode") ~= true)
		and (not hangarUi.dailyModal.Visible)
		and (not hangarUi.freeGiftModal.Visible)
		and (not squadBoothUi.partyModal.Visible)

	if not showHotspots then
		if hangarUi.hotspotsHost.Visible then
			hangarUi.hotspotsHost.Visible = false
		end
		return
	end

	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end

	local vehCF: CFrame? = nil
	local vehSize = Vector3.new(8.2, 5.2, 15.6)

	local dispInst = resolveHangarDisplayVehicle(dt)
	if dispInst then
		if dispInst:IsA("Model") then
			local okBox, bCF, bSz = pcall(function()
				return dispInst:GetBoundingBox()
			end)
			if okBox and typeof(bCF) == "CFrame" and typeof(bSz) == "Vector3" then
				vehCF = bCF
				vehSize = Vector3.new(
					math.clamp(bSz.X, 5.2, 15.0),
					math.clamp(bSz.Y, 3.6, 11.0),
					math.clamp(bSz.Z, 10.5, 25.0)
				)
			end
		elseif dispInst:IsA("BasePart") then
			vehCF = dispInst.CFrame
			vehSize = dispInst.Size
		end
	end

	if not vehCF then
		local centerAttr = Workspace:GetAttribute("HangarVehicleCenterPos") or Workspace:GetAttribute("HangarShowcaseCFrame")
		if typeof(centerAttr) == "CFrame" then
			vehCF = centerAttr
		elseif typeof(centerAttr) == "Vector3" then
			vehCF = CFrame.new(centerAttr)
		end
	end

	if not vehCF then
		hangarUi.hotspotsHost.Visible = false
		return
	end

	hangarUi.hotspotsHost.Visible = true
	local relCam = vehCF:PointToObjectSpace(cam.CFrame.Position)
	local sideSign = if relCam.X >= 0 then 1 else -1

	local localAnchors = {
		Vector3.new(-sideSign * vehSize.X * 0.06, vehSize.Y * 0.15, -vehSize.Z * 0.44), -- 1. Hotspot_Weapon (front barrel/prow)
		Vector3.new(-sideSign * vehSize.X * 0.04, vehSize.Y * 0.56, -vehSize.Z * 0.04), -- 2. Hotspot_Turret (roof turret)
		Vector3.new(sideSign * vehSize.X * 0.38, -vehSize.Y * 0.04, -vehSize.Z * 0.22), -- 3. Hotspot_Armor (front-side glacis)
		Vector3.new(sideSign * vehSize.X * 0.44, -vehSize.Y * 0.28, vehSize.Z * 0.05), -- 4. Hotspot_Speed (lower drive wheels/tracks)
		Vector3.new(sideSign * vehSize.X * 0.36, vehSize.Y * 0.22, vehSize.Z * 0.28), -- 5. Hotspot_Paint (rear upper deck)
	}

	local guiOrigin = gui.AbsolutePosition
	local invScale = 1.0 / math.max(0.1, uiScale.Scale)
	local minX = 136.0
	local maxX = math.max(minX + 80.0, layoutCoords.logicalW - 246.0)
	local minY = 48.0
	local maxY = math.max(minY + 80.0, layoutCoords.logicalH - 104.0)

	for i = 1, 5 do
		local worldPos = vehCF:PointToWorldSpace(localAnchors[i])
		local vpPt, onScreen = cam:WorldToViewportPoint(worldPos)
		local pt = hotspotScreenPts[i]
		if onScreen and vpPt.Z > 0.5 then
			pt.vis = true
			pt.x = math.clamp((vpPt.X - guiOrigin.X) * invScale, minX, maxX)
			pt.y = math.clamp((vpPt.Y - guiOrigin.Y) * invScale, minY, maxY)
		else
			pt.vis = false
		end
	end

	-- Screen-space separation pass so 50x50px bubbles never overlap at any camera angle
	local minSep = 58.0
	local minSepSq = minSep * minSep
	for _ = 1, 2 do
		for i = 1, 4 do
			local pi = hotspotScreenPts[i]
			if pi.vis then
				for j = i + 1, 5 do
					local pj = hotspotScreenPts[j]
					if pj.vis then
						local dx = pj.x - pi.x
						local dy = pj.y - pi.y
						local dSq = dx * dx + dy * dy
						if dSq < minSepSq then
							local d = math.sqrt(math.max(0.001, dSq))
							local push = (minSep - d) * 0.5
							local nx = if d > 0.01 then (dx / d) else 1.0
							local ny = if d > 0.01 then (dy / d) else 0.0
							pi.x = math.clamp(pi.x - nx * push, minX, maxX)
							pi.y = math.clamp(pi.y - ny * push, minY, maxY)
							pj.x = math.clamp(pj.x + nx * push, minX, maxX)
							pj.y = math.clamp(pj.y + ny * push, minY, maxY)
						end
					end
				end
			end
		end
	end

	local pulse = (math.sin(animClock * 4.4) + 1.0) * 0.5
	local whiteTint = Color3.new(1, 1, 1)
	for i, hs in ipairs(hangarUi.hotspots) do
		local pt = hotspotScreenPts[i]
		hs.btn.Visible = pt.vis
		if pt.vis then
			hs.btn.Position = UDim2.fromOffset(math.floor(pt.x + 0.5), math.floor(pt.y + 0.5))
			local canAfford = if hs.trackId then (tracker.hotspotAffordable[hs.trackId] == true) else false
			hs.ringStroke.Thickness = if canAfford then (2.8 + pulse * 0.65) else (2.8 + pulse * 0.25)
			hs.ringStroke.Color = hs.baseRingCol:Lerp(whiteTint, pulse * (if canAfford then 0.28 else 0.14))
			if hs.plusDot then
				hs.plusDot.Visible = canAfford
			end
			if not hs.isHovered then
				hs.scale.Scale = 1.0 + pulse * (if canAfford then 0.04 else 0.018)
			end
		end
	end
end

local function syncHudEnabledImmediate()
	local externalOpen = isExternalModalOrCutsceneOpen()
	local shouldEnable = not externalOpen
	local inLobby = (player:GetAttribute("InCommandLobby") == true)
	local showCombatCenter = shouldEnable
		and (not inLobby)
		and (not hangarModalState.dailyOpen)
		and (not hangarModalState.freeGiftOpen)
	if gui.Enabled ~= shouldEnable then
		gui.Enabled = shouldEnable
	end
	if crosshairUi.host.Visible ~= showCombatCenter then
		crosshairUi.host.Visible = showCombatCenter
	end
	if damageFeedbackUi.arcLayer.Visible ~= showCombatCenter then
		damageFeedbackUi.arcLayer.Visible = showCombatCenter
	end
	if not showCombatCenter then
		damageFeedbackUi.edgeStroke.Transparency = 1.0
	end
	syncExternalEmotePill()
end
player:GetAttributeChangedSignal("HomeMenuActive"):Connect(syncHudEnabledImmediate)
player:GetAttributeChangedSignal("ActiveModal"):Connect(syncHudEnabledImmediate)
player:GetAttributeChangedSignal("StoryCutscenePlaying"):Connect(syncHudEnabledImmediate)
player:GetAttributeChangedSignal("WODIntroCamActive"):Connect(syncHudEnabledImmediate)
player:GetAttributeChangedSignal("InCommandLobby"):Connect(function()
	syncHudEnabledImmediate()
	refreshHUDStats()
end)

local lastQuickBarSeatedState: boolean? = nil

RunService.RenderStepped:Connect(function(dt: number)
	local externalOpenNow = isExternalModalOrCutsceneOpen()
	if gui.Enabled ~= (not externalOpenNow) then
		gui.Enabled = not externalOpenNow
	end
	if externalOpenNow then
		if squadBoothUi.holdingModalLock then
			setSquadBoothModalLock(false)
		end
		crosshairUi.host.Visible = false
		syncExternalEmotePill()
		return
	end

	animClock += dt
	local inLobbyNow = (player:GetAttribute("InCommandLobby") == true)
	syncExternalEmotePill()

	if vitalsUi.advisorBtn.Visible then
		vitalsUi.advisorBtn.Visible = false
	end

	if inLobbyNow then
		-- Gentle subtle idle glow/pulse on HangarPlayBtn inner rim so the player's eye is drawn to PLAY!
		if hangarUi.playBtn.Visible then
			local playPulse = (math.sin(animClock * 3.4) + 1.0) * 0.5
			hangarUi.playInnerRimStroke.Transparency = 0.05 + (1.0 - playPulse) * 0.28
			hangarUi.playInnerRimStroke.Thickness = 1.8 + playPulse * 0.65
		end
		updateHangarHotspotsAndDealTimer(dt)

		if squadBoothUi.holdingModalLock and player:GetAttribute("UIModalOpen") ~= true then
			player:SetAttribute("UIModalOpen", true)
		end
		if squadBoothUi.countdownCard.Visible and squadBoothUi.isFinalThreePulse then
			local pulse = (math.sin(animClock * 9.0) + 1.0) * 0.5
			local pulsedEmerald = EMERALD_CTA:Lerp(EMERALD_CTA_HOVER, pulse)
			squadBoothUi.countdownBadgeStroke.Color = pulsedEmerald
			squadBoothUi.cardTopSpine.BackgroundColor3 = pulsedEmerald
		end
		if crosshairUi.host.Visible then
			crosshairUi.host.Visible = false
		end
		if crosshairUi.hitmarkerContainer.Visible then
			crosshairUi.hitmarkerContainer.Visible = false
		end
		if damageFeedbackUi.arcLayer.Visible then
			damageFeedbackUi.arcLayer.Visible = false
		end
		damageFeedbackUi.edgeStroke.Transparency = 1.0
		return
	end

	if squadBoothUi.holdingModalLock then
		setSquadBoothModalLock(false)
	end
	if squadBoothUi.gamepadCursorClaimed or squadBoothUi.countdownCardFocused then
		releaseSquadBoothGamepadCursorIfDone()
	end

	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = char and char:FindFirstChildOfClass("Humanoid")

	local inVehicle = if humanoid ~= nil
		then (humanoid.Sit == true or humanoid.SeatPart ~= nil)
		else ((player:GetAttribute("InVehicle") == true) or (player:GetAttribute("IsDriving") == true))

	if inVehicle ~= lastQuickBarSeatedState then
		lastQuickBarSeatedState = inVehicle
		quickGearUi.driveMainLbl.Text = if inVehicle then "Exit" else "Drive"
	end

	-- Keep Top-Center WaveThreatBar strictly synced to Main Wave vs <= 45-stud Open-World HeroicCivicMissions proximity!
	hangarModalState.civicProxPollAccum += dt
	if hangarModalState.civicProxPollAccum >= 0.25 then
		hangarModalState.civicProxPollAccum = 0.0
		local nearCivic, cKind, cTitle, cProg, cGoal = civicObjectiveGuard.findNearbySite()
		local nextKey = if nearCivic then string.format("%s|%s|%d|%d", cKind, cTitle, cProg, cGoal) else ""
		if nextKey ~= hangarModalState.lastNearCivicKey then
			hangarModalState.lastNearCivicKey = nextKey
			refreshHUDStats()
		end
	end

	-- 1. Live Character HP Bar in TacticalVitalsCard (`#22C55E` bright emerald fill)
	local curHp = 100
	local maxHp = 100
	if humanoid then
		maxHp = math.max(1, math.floor(humanoid.MaxHealth + 0.5))
		curHp = math.clamp(math.floor(humanoid.Health + 0.5), 0, maxHp)
	end
	if curHp ~= vitalsUi.lastHpInt or maxHp ~= vitalsUi.lastMaxHpInt then
		vitalsUi.lastHpInt = curHp
		vitalsUi.lastMaxHpInt = maxHp
		local hpRatio = math.clamp(curHp / maxHp, 0, 1)
		vitalsUi.hpFill.Size = UDim2.fromScale(hpRatio, 1)
		vitalsUi.hpFill.BackgroundColor3 = if hpRatio > 0.22 then ACCENT_HP else ACCENT_THREAT
		vitalsUi.hpValueLabel.Text = tostring(curHp)
	end

	-- 2. Razor-Sharp Tactical Reticle
	local vehHasActiveTurret = (not inVehicle)
		or (tostring(player:GetAttribute("CurrentVehicleType") or "Compact") ~= "Compact")
		or ((tonumber(player:GetAttribute("Upgrade_RoofTurretCore") or 1) or 1) >= 2)
		or (player:GetAttribute("Pass_TurretOverdrive") == true)
	if crosshairUi.host.Visible ~= vehHasActiveTurret then
		crosshairUi.host.Visible = vehHasActiveTurret
	end

	local adsAttr = player:GetAttribute("IsAimingDownSights")
	local isAds = (adsAttr == true)
		or (
			adsAttr == nil
			and not inVehicle
			and tostring(player:GetAttribute("OnFootCameraMode") or "FirstPerson") == "FirstPerson"
			and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
		)

	local isSprinting = false
	if not inVehicle and not isAds then
		if player:GetAttribute("IsOnFootSprinting") == true or player:GetAttribute("IsSprinting") == true then
			isSprinting = true
		elseif root then
			local v = root.AssemblyLinearVelocity
			if math.sqrt(v.X * v.X + v.Z * v.Z) > 23.5 then
				isSprinting = true
			end
		end
	end

	if crosshairUi.shotKick > 0 then
		crosshairUi.shotKick = math.max(0, crosshairUi.shotKick - dt * 36.0)
	end

	local baseHalfGap = if isAds then 3.5 else 5.0
	local sprintExpand = if isSprinting then 4.0 else 0.0
	local targetGap = baseHalfGap + sprintExpand + crosshairUi.shotKick
	crosshairUi.currentGap += (targetGap - crosshairUi.currentGap) * math.min(1.0, dt * 24.0)

	local gapPx = math.floor(crosshairUi.currentGap + 0.5)
	if gapPx ~= crosshairUi.lastAppliedGapPx then
		crosshairUi.lastAppliedGapPx = gapPx
		crosshairUi.topTick.Position = UDim2.new(0.5, 0, 0.5, -gapPx)
		crosshairUi.bottomTick.Position = UDim2.new(0.5, 0, 0.5, gapPx)
		crosshairUi.leftTick.Position = UDim2.new(0.5, -gapPx, 0.5, 0)
		crosshairUi.rightTick.Position = UDim2.new(0.5, gapPx, 0.5, 0)
	end

	crosshairRayAccum += dt
	if crosshairRayAccum >= 0.05 then
		crosshairRayAccum = 0
		local cam = Workspace.CurrentCamera
		if cam then
			if char then
				crosshairRayParams.FilterDescendantsInstances = { char }
			else
				crosshairRayParams.FilterDescendantsInstances = {}
			end
			local wCfg = resolveActiveWeaponConfig()
			local range = math.max(90, tonumber(wCfg.Range) or 150)
			local hit = Workspace:Raycast(cam.CFrame.Position, cam.CFrame.LookVector * range, crosshairRayParams)
			cachedRayOnTarget = if hit then isLiveAlienAncestor(hit.Instance) else false
		else
			cachedRayOnTarget = false
		end
	end

	local onTargetNow = (player:GetAttribute("WeaponTargetLocked") == true) or cachedRayOnTarget
	if onTargetNow ~= crosshairUi.lastOnTarget then
		crosshairUi.lastOnTarget = onTargetNow
		local col = if onTargetNow then ACCENT_GOLD else CROSSHAIR_WHITE
		for _, t in ipairs(crosshairUi.ticks) do
			t.BackgroundColor3 = col
		end
	end

	local nowClk = os.clock()
	if crosshairUi.hitmarkerContainer.Visible then
		if nowClk >= crosshairUi.hitmarkerExpireAt then
			crosshairUi.hitmarkerContainer.Visible = false
		else
			local alpha = math.clamp((nowClk - crosshairUi.hitmarkerStartAt) / 0.14, 0, 1)
			crosshairUi.hitmarkerScale.Scale = crosshairUi.hitmarkerPeakScale + (1.0 - crosshairUi.hitmarkerPeakScale) * alpha
			local fadeTrans = if alpha > 0.55 then ((alpha - 0.55) / 0.45) * 0.85 else 0
			for _, ht in ipairs(crosshairUi.hitTicks) do
				ht.BackgroundTransparency = fadeTrans
			end
		end
	end

	-- 2B. Directional Damage Indicator Arc + 0.22s Edge Vignette
	if damageFeedbackUi.edgeStroke.Transparency < 0.999 then
		local vElapsed = nowClk - damageFeedbackUi.vignetteStartAt
		if vElapsed >= DAMAGE_VIGNETTE_DURATION then
			damageFeedbackUi.edgeStroke.Transparency = 1.0
		else
			local vAlpha = math.clamp(vElapsed / DAMAGE_VIGNETTE_DURATION, 0, 1)
			damageFeedbackUi.edgeStroke.Transparency = 0.55 + 0.45 * (vAlpha * vAlpha)
		end
	end

	if not damageFeedbackUi.arcLayer.Visible then
		damageFeedbackUi.arcLayer.Visible = true
	end
	for _, sl in ipairs(damageFeedbackUi.slots) do
		if sl.active then
			local arcElapsed = nowClk - sl.startAt
			if arcElapsed >= DAMAGE_ARC_DURATION then
				sl.active = false
				sl.ringFrame.Visible = false
			else
				local u = math.clamp(arcElapsed / DAMAGE_ARC_DURATION, 0, 1)
				local liveAngle = if sl.worldPos
					then computeHitDirectionAngleDeg(sl.worldPos)
					else sl.fallbackAngleDeg
				sl.ringFrame.Rotation = liveAngle

				local punchRadius = if arcElapsed < 0.09
					then (DAMAGE_ARC_RADIUS_PX - 5 + 5 * (arcElapsed / 0.09))
					else DAMAGE_ARC_RADIUS_PX
				sl.arcHead.Position = UDim2.new(0.5, 0, 0.5, -math.floor(punchRadius + 0.5))

				local fadeEase = u * u
				local segTrans = math.clamp(0.04 + 0.96 * fadeEase, 0, 1)
				local stTrans = math.clamp(0.28 + 0.72 * fadeEase, 0, 1)
				for i, seg in ipairs(sl.segments) do
					seg.BackgroundTransparency = segTrans
					sl.strokes[i].Transparency = stTrans
				end
			end
		end
	end

	-- 3. RaidBossHeaderCard Trailing Damage Bars + Spacecraft Raid Progress
	if tracker.activeStepNumber == 2 then
		if tracker.trailingBossHpRatio > tracker.targetBossHpRatio then
			tracker.trailingBossHpRatio = math.max(tracker.targetBossHpRatio, tracker.trailingBossHpRatio - dt * 0.85)
			waveUi.bossArmorTrail.Size = UDim2.fromScale(tracker.trailingBossHpRatio, 1)
		end
		if tracker.trailingBossShieldRatio > tracker.targetBossShieldRatio then
			tracker.trailingBossShieldRatio = math.max(tracker.targetBossShieldRatio, tracker.trailingBossShieldRatio - dt * 1.05)
			waveUi.bossShieldTrail.Size = UDim2.fromScale(tracker.trailingBossShieldRatio, 1)
		end
	end
	if isPlayerInsideSpaceship() then
		local escStage = string.upper(
			sanitizeAscii(tostring(player:GetAttribute("SpaceshipStage") or player:GetAttribute("SpaceshipEscapeStage") or ""))
		)
		local escUnlocked = (player:GetAttribute("SpaceshipEscapeUnlocked") == true)
		local raidTierNow = math.clamp(math.floor(tonumber(player:GetAttribute("SpaceshipDifficultyTier")) or 1), 1, 3)
		local hasTieredRaidNow = (player:GetAttribute("SpaceshipDifficultyTier") ~= nil)
			or (player:GetAttribute("SpaceshipObjectivesTotal") ~= nil)
			or (player:GetAttribute("SpaceshipEscapeUnlocked") ~= nil)
			or (tostring(player:GetAttribute("SpaceshipMissionTitle") or "") ~= "")
		local baseStroke = if escUnlocked or escStage == "DROPPING"
			then ESCAPE_EMERALD
			elseif hasTieredRaidNow then (if raidTierNow == 3 then ACCENT_THREAT elseif raidTierNow == 2 then ACCENT_GOLD else ESCAPE_PURPLE)
			elseif escStage == "CELL" then ESCAPE_PURPLE
			else ESCAPE_EMERALD
		local escPulse = (math.sin(animClock * 4.5) + 1.0) * 0.5
		waveUi.barStroke.Color = baseStroke:Lerp(ESCAPE_EMERALD_BRIGHT, escPulse * (if escUnlocked then 0.75 else 0.45))

		if root and not hasTieredRaidNow then
			if escStage == "CELL" then
				local cellSlot = math.clamp(math.floor(tonumber(player:GetAttribute("SpaceshipCellIndex")) or 1), 1, 4)
				local cellXs = { -27.0, -9.0, 9.0, 27.0 }
				local padPos = Vector3.new(cellXs[cellSlot] or -27.0, 460.12, -241.3)
				local padDist = Vector3.new(root.Position.X - padPos.X, 0, root.Position.Z - padPos.Z).Magnitude
				local cellProg = math.clamp(0.24 + (1.0 - math.clamp(padDist / 10.0, 0, 1)) * 0.24, 0.24, 0.48)
				waveUi.progressFill.Size = UDim2.fromScale(cellProg, 1)
			elseif escStage ~= "DROPPING" then
				local podCenter = Vector3.new(0.0, 460.15, -338.0)
				local flatDist = Vector3.new(root.Position.X - podCenter.X, 0, root.Position.Z - podCenter.Z).Magnitude
				local corridorRatio = math.clamp((-242.0 - root.Position.Z) / 96.0, 0.0, 1.0)
				local barAlpha = math.clamp(0.48 + corridorRatio * 0.52, 0.48, 1.0)
				waveUi.progressFill.Size = UDim2.fromScale(barAlpha, 1)
				local podMeters = math.max(1, math.floor(flatDist / 3.5 + 0.5))
				waveUi.counterLabel.Text = if flatDist <= 10.5 then "POD!" else string.format("%dm", podMeters)
			end
		end
	elseif tracker.currentCityIntegrity <= 30 then
		local critPulse = (math.sin(animClock * 6.0) + 1) * 0.5
		waveUi.barStroke.Color = BORDER_SUBTLE:Lerp(ACCENT_THREAT, critPulse * 0.78)
	else
		waveUi.barStroke.Color = BORDER_SUBTLE
	end

	-- 4. Active Gear / Speedometer Mode Swap & Dash Cooldown Pill
	if loadoutDriveUi.onFootPane.Visible ~= (not inVehicle) then
		loadoutDriveUi.onFootPane.Visible = not inVehicle
		loadoutDriveUi.drivePane.Visible = inVehicle
	end

	if not inVehicle then
		local rawDashAlpha = tonumber(player:GetAttribute("EvadeCooldownAlpha"))
		local dashAlpha = math.clamp(if rawDashAlpha ~= nil then rawDashAlpha else 1.0, 0.0, 1.0)
		local dashQuant = math.floor(dashAlpha * 1000 + 0.5)
		local dashReady = dashAlpha >= 0.995
		if dashQuant ~= loadoutDriveUi.lastDashAlphaQuant then
			loadoutDriveUi.lastDashAlphaQuant = dashQuant
			loadoutDriveUi.dashPipFill.Size = UDim2.fromScale(dashAlpha, 1)
		end
		if dashReady ~= loadoutDriveUi.lastDashReadyState then
			loadoutDriveUi.lastDashReadyState = dashReady
			loadoutDriveUi.dashPipFill.BackgroundTransparency = if dashReady then 0.70 else 0.86
			loadoutDriveUi.dashPipStroke.Color = if dashReady then BORDER_SLATE else BORDER_SUBTLE
			loadoutDriveUi.dashPipLabel.TextColor3 = if dashReady then TEXT_PRIMARY else TEXT_MUTED
		end
	else
		local speedMph = tonumber(player:GetAttribute("VehicleSpeedMPH") or player:GetAttribute("SpeedMPH")) or 0
		if root and speedMph == 0 then
			speedMph = math.floor(root.AssemblyLinearVelocity.Magnitude * 0.68)
		end
		local clampedMph = math.clamp(math.floor(speedMph), 0, 999)
		if clampedMph ~= loadoutDriveUi.lastClampedMph then
			loadoutDriveUi.lastClampedMph = clampedMph
			loadoutDriveUi.speedValueLabel.Text = string.format("%03d", clampedMph)
		end

		local gear = tostring(
			player:GetAttribute("CurrentGear")
				or player:GetAttribute("Gear")
				or (clampedMph < 2 and "N" or tostring(math.clamp(math.ceil(clampedMph / 22), 1, 5)))
		)
		local gearText = if gear == "R" then "R" elseif gear == "N" then "N" else ("G" .. gear)
		if gearText ~= loadoutDriveUi.lastGearText then
			loadoutDriveUi.lastGearText = gearText
			loadoutDriveUi.gearLabel.Text = gearText
			loadoutDriveUi.gearLabel.TextColor3 = if gear == "R"
				then ACCENT_THREAT
				elseif gear == "N" then TEXT_MUTED
				else ACCENT_GOLD
		end

		local maxVehHp = math.max(
			1,
			tonumber(player:GetAttribute("VehicleMaxHealth") or player:GetAttribute("MaxVehicleHealth")) or 100
		)
		local vHealthRatio = math.clamp((tonumber(player:GetAttribute("VehicleHealth")) or 100) / maxVehHp, 0, 1)
		loadoutDriveUi.vehHpFill.Size = UDim2.fromScale(vHealthRatio, 1)
		loadoutDriveUi.vehHpFill.BackgroundColor3 = if vHealthRatio > 0.22 then ACCENT_HP else ACCENT_THREAT

		local maxNitro = math.max(1, tonumber(player:GetAttribute("MaxNitroFuel")) or 100)
		local nitroRatio = math.clamp((tonumber(player:GetAttribute("NitroFuel")) or 100) / maxNitro, 0, 1)
		loadoutDriveUi.vehNitroFill.Size = UDim2.fromScale(nitroRatio, 1)
	end

	-- 5. Top-Right Compact Circular TacticalRadar
	local focusPart: BasePart? = root
	if humanoid and humanoid.SeatPart then
		local veh = humanoid.SeatPart:FindFirstAncestorOfClass("Model")
		local chassis = veh and (veh.PrimaryPart or veh:FindFirstChild("Chassis"))
		if chassis and chassis:IsA("BasePart") then
			focusPart = chassis
		elseif humanoid.SeatPart:IsA("BasePart") then
			focusPart = humanoid.SeatPart
		end
	end

	if focusPart then
		local pPos = focusPart.Position
		local cam = Workspace.CurrentCamera
		local refLook = if not inVehicle and cam then cam.CFrame.LookVector else focusPart.CFrame.LookVector
		local flatLen = math.sqrt(refLook.X * refLook.X + refLook.Z * refLook.Z)
		local fx = 0
		local fz = -1
		if flatLen > 0.01 then
			fx = refLook.X / flatLen
			fz = refLook.Z / flatLen
		end
		local rx = -fz
		local rz = fx

		local nRight = -fx
		local nFwd = -fz
		local rimRadius = 0.42
		radarUi.northMarker.Position = UDim2.fromScale(0.5 + nRight * rimRadius, 0.5 - nFwd * rimRadius)

		local maxBlipRadius = 0.42
		local function projectCircularRadar(worldPos: Vector3): (UDim2, boolean)
			local dx = worldPos.X - pPos.X
			local dz = worldPos.Z - pPos.Z
			local rightDot = dx * rx + dz * rz
			local fwdDot = dx * fx + dz * fz
			local nx = rightDot / RADAR_WORLD_SPAN
			local ny = -fwdDot / RADAR_WORLD_SPAN
			local r = math.sqrt(nx * nx + ny * ny)
			local clamped = (r > maxBlipRadius)
			if clamped and r > 0.0001 then
				local s = maxBlipRadius / r
				nx *= s
				ny *= s
			end
			return UDim2.fromScale(0.5 + nx, 0.5 + ny), clamped
		end

		local insideSpaceshipRadar = isPlayerInsideSpaceship()

		if insideSpaceshipRadar then
			radarUi.safeZoneRing.Visible = false
		else
			local nearestShelterIdx = 1
			local nearestShelterDistSq = math.huge
			for idx, sh in ipairs(radarUi.shelters) do
				local dx = sh.center.X - pPos.X
				local dz = sh.center.Z - pPos.Z
				local dSq = dx * dx + dz * dz
				if dSq < nearestShelterDistSq then
					nearestShelterDistSq = dSq
					nearestShelterIdx = idx
				end
			end
			local nearestSh = radarUi.shelters[nearestShelterIdx]
			if nearestSh and nearestShelterDistSq <= (RADAR_WORLD_SPAN * 0.40) * (RADAR_WORLD_SPAN * 0.40) then
				local posUDim, isOut = projectCircularRadar(nearestSh.center)
				if not isOut then
					local diamPx = math.clamp(math.floor(((nearestSh.radius * 2) / RADAR_WORLD_SPAN) * RADAR_SIZE + 0.5), 16, 30)
					radarUi.safeZoneRing.Size = UDim2.fromOffset(diamPx, diamPx)
					radarUi.safeZoneCorner.CornerRadius = UDim.new(0, diamPx // 2)
					radarUi.safeZoneRing.Position = posUDim
					radarUi.safeZoneRing.Visible = true
				else
					radarUi.safeZoneRing.Visible = false
				end
			else
				radarUi.safeZoneRing.Visible = false
			end
		end

		if insideSpaceshipRadar then
			local escStage = string.upper(
				sanitizeAscii(tostring(player:GetAttribute("SpaceshipStage") or player:GetAttribute("SpaceshipEscapeStage") or ""))
			)
			local escUnlocked = (player:GetAttribute("SpaceshipEscapeUnlocked") == true)
			local shipExactPos = player:GetAttribute("SpaceshipTargetPos") or player:GetAttribute("MissionExactTargetPos")
			local indoorGoalPos: Vector3
			if typeof(shipExactPos) == "Vector3" then
				indoorGoalPos = shipExactPos
			elseif escStage == "CELL" and not escUnlocked then
				local cellSlot = math.clamp(math.floor(tonumber(player:GetAttribute("SpaceshipCellIndex")) or 1), 1, 4)
				local cellXs = { -27.0, -9.0, 9.0, 27.0 }
				indoorGoalPos = Vector3.new((cellXs[cellSlot] or -27.0) + 2.5, 460.15, -242.0)
			else
				indoorGoalPos = Vector3.new(0.0, 460.15, -338.0)
			end
			local mUDim, _ = projectCircularRadar(indoorGoalPos)
			radarUi.objectiveBlip.Visible = true
			radarUi.objectiveBlip.Position = mUDim
			radarUi.objectiveBlip.BackgroundColor3 = if escUnlocked or escStage == "CORRIDOR" or escStage == "DROPPING"
				then ESCAPE_EMERALD_BRIGHT
				else ESCAPE_PURPLE
		else
			local exactTargetPos = player:GetAttribute("MissionExactTargetPos")
			local fallbackMissionPos = player:GetAttribute("MissionTargetPos") or player:GetAttribute("ActiveMissionPos")
			local activeMissionPos = if typeof(exactTargetPos) == "Vector3" then exactTargetPos else fallbackMissionPos
			if typeof(activeMissionPos) == "Vector3" then
				local mUDim, _ = projectCircularRadar(activeMissionPos)
				radarUi.objectiveBlip.Visible = true
				radarUi.objectiveBlip.Position = mUDim
				radarUi.objectiveBlip.BackgroundColor3 = if tracker.activeStepNumber == 2
					then ACCENT_THREAT
					else ACCENT_GOLD_HOVER
			else
				radarUi.objectiveBlip.Visible = false
			end
		end

		radarScanAccum += dt
		local movedSq = (pPos.X - lastRadarSortOrigin.X) * (pPos.X - lastRadarSortOrigin.X)
			+ (pPos.Z - lastRadarSortOrigin.Z) * (pPos.Z - lastRadarSortOrigin.Z)
		if radarScanAccum >= 0.10 or movedSq > 900 then
			radarScanAccum = 0
			refreshSortedRadarEnemies(pPos)
		end

		for i, blip in ipairs(radarUi.alienBlipPool) do
			local entry = nearestRadarEnemies[i]
			local unit = if entry then entry.unit else nil
			local unitPos = if unit and unit.Parent ~= nil then extractWorldPos(unit) else nil
			if entry and unitPos then
				local uDim, isOut = projectCircularRadar(unitPos)
				blip.Visible = not isOut
				if not isOut then
					blip.Position = uDim
					blip.BackgroundColor3 = ACCENT_THREAT
					local sz = if entry.isBoss then 7 else 5
					blip.Size = UDim2.fromOffset(sz, sz)
				end
			else
				blip.Visible = false
			end
		end
	end
end)

refreshHUDStats()

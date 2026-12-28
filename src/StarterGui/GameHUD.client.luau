--!strict
--[[
	GameHUD.client.luau
	World of Destruction: Alien City Defense

	AAA High-Contrast Tactical HUD & Sacred Center-Screen Aim Zone:
	  1. Razor-Sharp Tactical Center Reticle + 0.14s X-Hitmarker:
	     - 4 crisp pure-white (#FFFFFF) 7px hairlines with 1px dark-obsidian (#05070B) stroke
	       and an open 10px center gap (zero center dot blocking targets).
	     - Dynamic ADS tightening, sprint/recoil expansion, and snappy 0.14s X-Hitmarker.
	  2. Lobby HUD (`InCommandLobby == true`):
	     - Top-Left: Compact wallet pill (`$100 | 0 CORES`, #0B0E14 surface, 1px #303A4A border).
	     - Top-Center: `CommandLobbyActionBar` (520x50px, #0B0E14 capsule, 3px #F59E0B left bar,
	       crisp white headline + solid #F59E0B gold `DEPLOY` / `PLAY NOW` CTA).
	     - Top-Right: Uniform matte-obsidian `REWARDS` & `SETTINGS` pills (#141A24, 1px #334155 border).
	     - Bottom-Center (`QuickGearBar`): Single-line matte-slate buttons (`WEAPONS` | `VEHICLES` | `ARMOR` | `VIP`).
	  3. Combat HUD (`InCommandLobby ~= true`):
	     - Top-Center (`WaveThreatBar`, 376x46px): Warm-gold `WAVE N` badge + crisp white objective +
	       bold white counter + 3px bottom #F59E0B progress bar.
	     - Boss Bar (`RaidBossHeaderCard`, 376x58px): Visible ONLY during active Raid Boss; white boss title,
	       thin silver shield bar, and high-contrast crimson (#EF4444) hull HP bar.
	     - Top-Right (`TacticalRadar`, 124x124px): Clean dark-obsidian disc, 1.5px #334155 rim, white player
	       chevron, and #EF4444 enemy dots (zero rainbow legend clutter).
	     - Top-Left (`TacticalNotificationToast`, 236x52px at (14, 62)): Concise 2-line toast auto-fading in 2.4s,
	       suppressing routine garage/repair spam; `BuyAdvisorPill` permanently hidden.
	     - Bottom-Left (`TacticalVitalsCard`, 216x84px): `$Cash` + `Cores` + `LV.N`, slim 8px emerald HP bar,
	       and slim 6px steel-blue SHD bar (zero prose walls or 5-button micro-row).
	     - Bottom-Center (`QuickGearBar`): Single-line buttons (`WEAPONS` | `VEHICLES` | `DRIVE`/`EXIT` | `MAP` | `LOBBY`).
	     - Compact Active Gear / Speedometer (`TacticalLoadoutOrDriveCard`, 208x58px): Bottom-right on PC/Console,
	       neatly above Bottom-Left Vitals on Touch.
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
				uiScale.Scale = math.clamp(math.min(vp.X / 1080, vp.Y / 620), 0.92, 1.30)
			elseif devProfile == "Tablet" then
				uiScale.Scale = math.clamp(math.min(vp.X / 1100, vp.Y / 660), 0.85, 1.16)
			elseif devProfile == "Phone" then
				uiScale.Scale = math.clamp(math.min(vp.X / 1240, vp.Y / 700), 0.68, 0.96)
			else
				uiScale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 720), 0.84, 1.14)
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
-- Unified High-Contrast AAA Tactical Color Tokens
--------------------------------------------------------------------------------
local SURFACE_PRIMARY = Color3.fromRGB(11, 14, 20) -- #0B0E14 (BackgroundTransparency = 0.06)
local SURFACE_TRANS = 0.06
local SURFACE_ELEVATED = Color3.fromRGB(20, 26, 36) -- #141A24
local SURFACE_BUTTON = Color3.fromRGB(24, 32, 46) -- #18202E
local SURFACE_BUTTON_HOVER = Color3.fromRGB(34, 44, 62) -- #222C3E
local SURFACE_TRACK = Color3.fromRGB(30, 38, 52) -- #1E2634
local BORDER_SUBTLE = Color3.fromRGB(48, 58, 74) -- #303A4A (1px stroke, Transparency = 0.22)
local BORDER_SLATE = Color3.fromRGB(51, 65, 85) -- #334155
local BORDER_DOCK = Color3.fromRGB(46, 56, 72) -- #2E3848
local BORDER_DOCK_BTN = Color3.fromRGB(46, 58, 78) -- #2E3A4E
local TEXT_PRIMARY = Color3.fromRGB(248, 250, 252) -- #F8FAFC Pure crisp white
local TEXT_MUTED = Color3.fromRGB(148, 163, 184) -- #94A3B8 Cool slate-silver
local ACCENT_GOLD = Color3.fromRGB(245, 158, 11) -- #F59E0B Primary objective / CTA
local ACCENT_GOLD_HOVER = Color3.fromRGB(251, 191, 36) -- #FBBF24
local ACCENT_THREAT = Color3.fromRGB(239, 68, 68) -- #EF4444 Enemy / Boss HP only
local ACCENT_HP = Color3.fromRGB(16, 185, 129) -- #10B981 Player HP bar fill only
local ACCENT_SHIELD = Color3.fromRGB(96, 165, 250) -- #60A5FA Player Armor Shield bar fill only
local SILVER_SHIELD = Color3.fromRGB(203, 213, 225) -- #CBD5E1 Boss deflector shield bar
local DARK_INK = Color3.fromRGB(11, 14, 20) -- #0B0E14 Dark text on gold CTA
local CROSSHAIR_WHITE = Color3.fromRGB(255, 255, 255) -- #FFFFFF
local CROSSHAIR_STROKE = Color3.fromRGB(5, 7, 11) -- #05070B
local ESCAPE_PURPLE = Color3.fromRGB(168, 85, 247) -- #A855F7 Alien Mothership Purple
local ESCAPE_LAVENDER = Color3.fromRGB(233, 213, 255) -- #E9D5FF High-contrast lavender-white
local ESCAPE_EMERALD = Color3.fromRGB(16, 185, 129) -- #10B981 Escape Emerald
local ESCAPE_EMERALD_BRIGHT = Color3.fromRGB(52, 211, 153) -- #34D399 Glowing Emerald guidance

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
	s.Transparency = if transparency ~= nil then transparency else 0.22
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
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
	elseif v >= 10000 then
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

--------------------------------------------------------------------------------
-- ActiveModal & Cutscene Exclusivity Gate
--------------------------------------------------------------------------------
local MODAL_ATTR_PREFIX = "WODModalOpen_"
local function isAnyModalOrMenuOpen(): boolean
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
	if curLvl >= 10 then
		return nil, 0
	end
	if GameConfig and type(GameConfig.GetUpgradeCost) == "function" then
		local ok, c, cc = pcall(GameConfig.GetUpgradeCost, trackId, curLvl)
		if ok and type(c) == "number" and c > 0 then
			return math.floor(c), math.max(0, math.floor(tonumber(cc) or 0))
		end
	end
	-- Calibrated fallback curve matching SpeedShopUI 10-level tracks
	local baseCost = 180
	local cost = math.floor(baseCost * (1.52 ^ (curLvl - 1)))
	local coreCost = if curLvl >= 6 then (curLvl - 4) else 0
	return cost, coreCost
end

local function evaluateTrackListProgress(trackIds: { string }, cash: number, cores: number): (boolean, number)
	local bestProgress = 0.0
	for _, tid in ipairs(trackIds) do
		local rawLvl = tonumber(player:GetAttribute("Upgrade_" .. tid) or player:GetAttribute(tid .. "Level")) or 1
		local lvl = math.clamp(math.floor(rawLvl), 1, 10)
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

local function openSpeedShopDirectTab(tabName: string)
	playUiChime(1.14, 0.28)
	local inLobby = (player:GetAttribute("InCommandLobby") == true)
	local effectiveTarget = tabName
	if inLobby then
		effectiveTarget = normalizeLobbyBoothModalTarget(tabName, tabName) or tabName
		player:SetAttribute("LobbyBoothScope", effectiveTarget)
	elseif isBoothScopedTargetString(tabName) then
		effectiveTarget = normalizeLobbyBoothModalTarget(tabName, tabName) or tabName
		player:SetAttribute("LobbyBoothScope", effectiveTarget)
	else
		player:SetAttribute("LobbyBoothScope", "")
	end
	player:SetAttribute("OpenGarageTab", effectiveTarget)
	player:SetAttribute("ShopRequestedTab", effectiveTarget)
	player:SetAttribute("RequestedShopTab", effectiveTarget)
	task.defer(function()
		if player:GetAttribute("SpeedShopOpen") ~= true and player:GetAttribute("WODModalOpen_Garage") ~= true then
			if inLobby or isBoothScopedTargetString(effectiveTarget) then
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

local lastSquadDeployFiredAt = 0.0
local function sendSquadBoothServerEvent(debounceSec: number, chimePitch: number, ...: any)
	local now = os.clock()
	if (now - lastSquadDeployFiredAt) < debounceSec then
		return
	end
	lastSquadDeployFiredAt = now
	playUiChime(chimePitch, 0.32)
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
	sendSquadBoothServerEvent(0.18, 1.30, "ConfigureBooth", math.max(1, math.floor(boothId)), clamped)
end

local function fireStartSquadBoothNow(boothId: number)
	sendSquadBoothServerEvent(0.28, 1.36, "StartNow", math.max(1, math.floor(boothId)))
end

local function fireLeaveSquadBooth(boothId: number)
	local targetId = math.max(1, math.floor(boothId))
	predictedBoothId = 0
	predictedConfiguredMax = 0
	clientLeaveBoothGraceUntil = os.clock() + 1.05
	if refreshHUDStatsRef then
		refreshHUDStatsRef()
	end
	sendSquadBoothServerEvent(0.22, 0.94, "LeaveBooth", targetId)
end

local function fireSquadDeployNow()
	local boothId = getEffectiveSquadBoothId()
	if boothId >= 1 then
		local serverBoothId = math.max(0, math.floor(tonumber(player:GetAttribute("InSquadBoothId") or 0) or 0))
		local bState = if serverBoothId >= 1
			then tostring(player:GetAttribute("SquadBoothState") or "")
			else (if predictedConfiguredMax >= 1 then "Countdown" else "Configuring")
		local isLeader = if serverBoothId >= 1
			then (player:GetAttribute("SquadBoothIsLeader") == true)
			else true
		if bState == "Countdown" and isLeader then
			fireStartSquadBoothNow(boothId)
		end
		return
	end
	sendSquadBoothServerEvent(0.35, 1.32, "InstantSoloDeploy")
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
		local remotes = ReplicatedStorage:FindFirstChild("Remotes") or ReplicatedStorage:WaitForChild("Remotes", 4)
		local fn = remotes and remotes:FindFirstChild("PurchaseOrEquipWeapon")
		if fn and fn:IsA("RemoteFunction") then
			pcall(function()
				fn:InvokeServer("Equip", weaponId)
			end)
		end
	end)
end

local function openOrToggleModal(modalId: string, garageTab: string?)
	local cur = tostring(player:GetAttribute("ActiveModal") or "")
	local wantOpen = (cur ~= modalId)
	if modalId == "Garage" and wantOpen then
		local rawTab = garageTab or "Weapons"
		local inLobby = (player:GetAttribute("InCommandLobby") == true)
		local tab = if inLobby then (normalizeLobbyBoothModalTarget(rawTab, rawTab) or rawTab) else rawTab
		player:SetAttribute("LobbyBoothScope", if inLobby or isBoothScopedTargetString(tab) then tab else "")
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
		local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
		local quickFn = remotesFolder and remotesFolder:FindFirstChild("QuickUnlockNextVehicle")
		local handled = false
		if quickFn and quickFn:IsA("RemoteFunction") then
			local ok, result = pcall(function()
				return quickFn:InvokeServer(spec.id)
			end)
			if ok and (type(result) == "table" or type(result) == "boolean") then
				handled = true
			end
		end
		if not handled and remotesFolder then
			local unlockEv = remotesFolder:FindFirstChild("UnlockVehicle")
				or remotesFolder:FindFirstChild("PurchaseVehicle")
			if unlockEv and unlockEv:IsA("RemoteEvent") then
				unlockEv:FireServer(spec.id)
			end
		end
		task.wait(0.35)
		quickUnlockBusy = false
	end)
end

--------------------------------------------------------------------------------
-- Layout Safe-Area State
--------------------------------------------------------------------------------
local layoutCoords = {
	halfTopInsetScaled = 29,
	isTouch = false,
	isGamepad = false,
	isPCKeyboard = true,
}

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

	-- Open 10px center gap (-5px and +5px inner tips), 7px pure-white hairlines with 1px #05070B obsidian stroke, ZERO center block!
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

	-- 4 Diagonal 45-deg Tactical X-Hitmarker Ticks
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
-- 2. TOP-CENTER OBJECTIVE BAR (`WaveThreatBar`, `376x46px`) + BOSS BAR (`376x58px`)
--    + LOBBY ACTION BAR (`520x50px`), LOBBY WALLET & TOP-RIGHT UTILITY PILLS
--------------------------------------------------------------------------------
local WAVE_BAR_W, WAVE_BAR_H = 408, 46
local BOSS_BAR_W, BOSS_BAR_H = 408, 58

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
	addCorner(bar, 9)
	local barStroke = addStroke(bar, BORDER_SUBTLE, 1, 0.22)

	-- Warm-Gold `WAVE 1` Pill Badge on Left (`74x28px`, #F59E0B bg, #0B0E14 GothamBlack text)
	local waveBadge = makeFrame(
		"WaveBadge",
		UDim2.fromOffset(74, 28),
		UDim2.fromOffset(8, 6),
		Vector2.zero,
		ACCENT_GOLD,
		0,
		bar
	)
	addCorner(waveBadge, 6)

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

	-- Crisp White Objective Title in Middle (`15px` GothamBold #F8FAFC)
	local statusLabel = makeLabel(
		"ThreatStatusLabel",
		"RECON PATROL",
		UDim2.new(1, -172, 0, 28),
		UDim2.fromOffset(92, 6),
		Enum.Font.GothamBold,
		15,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		bar
	)
	statusLabel.TextTruncate = Enum.TextTruncate.AtEnd
	statusLabel.TextScaled = true
	do
		local stTc = Instance.new("UITextSizeConstraint")
		stTc.MinTextSize = 11
		stTc.MaxTextSize = 15
		stTc.Parent = statusLabel
	end

	-- Second-line Escape Guidance Subtitle (visible ONLY while `InsideAlienSpaceship == true`)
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
	do
		local escTc = Instance.new("UITextSizeConstraint")
		escTc.MinTextSize = 10
		escTc.MaxTextSize = 13
		escTc.Parent = escapeObjectiveLabel
	end

	-- Bold White Remaining Count on Right (`16px` GothamBlack #F8FAFC)
	local counterLabel = makeLabel(
		"AlienCounterLabel",
		"0 / 6",
		UDim2.fromOffset(72, 28),
		UDim2.new(1, -10, 0, 6),
		Enum.Font.GothamBlack,
		16,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Right,
		bar
	)
	counterLabel.AnchorPoint = Vector2.new(1, 0)

	-- Razor-Sharp 3px #F59E0B Progress Bar Along Bottom Inner Edge
	local progressTrack = makeFrame(
		"WaveProgressTrack",
		UDim2.new(1, -16, 0, 3),
		UDim2.new(0, 8, 1, -6),
		Vector2.zero,
		SURFACE_TRACK,
		0.08,
		bar
	)
	progressTrack.ClipsDescendants = true
	addCorner(progressTrack, 2)

	local progressFill = makeFrame(
		"WaveProgressFill",
		UDim2.fromScale(0.05, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		ACCENT_GOLD,
		0,
		progressTrack
	)
	addCorner(progressFill, 2)

	-- Raid Boss Header Card (`376x58px` below `WaveThreatBar`, visible ONLY when a Raid Boss is active)
	local bossCard = makeFrame(
		"RaidBossHeaderCard",
		UDim2.fromOffset(BOSS_BAR_W, BOSS_BAR_H),
		UDim2.new(0.5, 0, 0, 58),
		Vector2.new(0.5, 0),
		SURFACE_PRIMARY,
		SURFACE_TRANS,
		gui
	)
	bossCard.Visible = false
	addCorner(bossCard, 9)
	local bossCardStroke = addStroke(bossCard, BORDER_SUBTLE, 1, 0.22)

	local bossLeftSpine = makeFrame(
		"BossThreatSpine",
		UDim2.new(0, 3, 1, -14),
		UDim2.fromOffset(0, 7),
		Vector2.zero,
		ACCENT_THREAT,
		0,
		bossCard
	)
	addCorner(bossLeftSpine, 2)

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

	-- Thin Silver Deflector Shield Bar (`5px`)
	local bossShieldTrack = makeFrame(
		"BossShieldTrack",
		UDim2.new(1, -22, 0, 5),
		UDim2.fromOffset(12, 28),
		Vector2.zero,
		SURFACE_TRACK,
		0.08,
		bossCard
	)
	bossShieldTrack.ClipsDescendants = true
	addCorner(bossShieldTrack, 3)

	local bossShieldTrail = makeFrame(
		"BossShieldTrailFill",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		TEXT_PRIMARY,
		0.55,
		bossShieldTrack
	)
	addCorner(bossShieldTrail, 3)

	local bossShieldFill = makeFrame(
		"BossShieldFill",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		SILVER_SHIELD,
		0,
		bossShieldTrack
	)
	addCorner(bossShieldFill, 3)

	-- High-Contrast Crimson (#EF4444) Hull HP Bar (`10px`)
	local bossArmorTrack = makeFrame(
		"BossArmorTrack",
		UDim2.new(1, -22, 0, 10),
		UDim2.fromOffset(12, 38),
		Vector2.zero,
		SURFACE_TRACK,
		0.06,
		bossCard
	)
	bossArmorTrack.ClipsDescendants = true
	addCorner(bossArmorTrack, 4)

	local bossArmorTrail = makeFrame(
		"BossArmorTrailFill",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		TEXT_PRIMARY,
		0.52,
		bossArmorTrack
	)
	addCorner(bossArmorTrail, 4)

	local bossArmorFill = makeFrame(
		"BossArmorFill",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		ACCENT_THREAT,
		0,
		bossArmorTrack
	)
	addCorner(bossArmorFill, 4)

	-- Lobby Top-Center Action Bar (`CommandLobbyActionBar`, `520x50px`)
	local lobbyActionBar = makeFrame(
		"CommandLobbyActionBar",
		UDim2.fromOffset(520, 50),
		UDim2.new(0.5, 0, 0, 8),
		Vector2.new(0.5, 0),
		SURFACE_PRIMARY,
		SURFACE_TRANS,
		gui
	)
	lobbyActionBar.Visible = false
	addCorner(lobbyActionBar, 10)
	addStroke(lobbyActionBar, BORDER_SUBTLE, 1, 0.22)

	local lobbyLeftGoldBar = makeFrame(
		"LobbyAccentBar",
		UDim2.new(0, 3, 1, -14),
		UDim2.fromOffset(0, 7),
		Vector2.zero,
		ACCENT_GOLD,
		0,
		lobbyActionBar
	)
	addCorner(lobbyLeftGoldBar, 2)

	local lobbyActionText = makeLabel(
		"LobbyActionHeadline",
		"CHOOSE GEAR  //  STEP IN SQUAD GATE",
		UDim2.new(1, -150, 1, -8),
		UDim2.fromOffset(16, 4),
		Enum.Font.GothamBold,
		17,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		lobbyActionBar
	)
	lobbyActionText.TextScaled = true
	do
		local latTc = Instance.new("UITextSizeConstraint")
		latTc.MinTextSize = 12
		latTc.MaxTextSize = 17
		latTc.Parent = lobbyActionText
	end

	local lobbyPlayNowBtn = Instance.new("TextButton")
	lobbyPlayNowBtn.Name = "LobbyPlayNowBtn"
	lobbyPlayNowBtn.Size = UDim2.fromOffset(124, 34)
	lobbyPlayNowBtn.Position = UDim2.new(1, -8, 0.5, 0)
	lobbyPlayNowBtn.AnchorPoint = Vector2.new(1, 0.5)
	lobbyPlayNowBtn.BackgroundColor3 = ACCENT_GOLD
	lobbyPlayNowBtn.BorderSizePixel = 0
	lobbyPlayNowBtn.AutoButtonColor = false
	lobbyPlayNowBtn.Selectable = true
	lobbyPlayNowBtn.Font = Enum.Font.GothamBlack
	lobbyPlayNowBtn.Text = "DEPLOY"
	lobbyPlayNowBtn.TextSize = 15
	lobbyPlayNowBtn.TextColor3 = DARK_INK
	lobbyPlayNowBtn.ZIndex = 6
	lobbyPlayNowBtn.Parent = lobbyActionBar
	addCorner(lobbyPlayNowBtn, 7)

	local function setLobbyPlayHover(hovered: boolean)
		lobbyPlayNowBtn.BackgroundColor3 = if hovered then ACCENT_GOLD_HOVER else ACCENT_GOLD
	end
	lobbyPlayNowBtn.MouseEnter:Connect(function()
		setLobbyPlayHover(true)
	end)
	lobbyPlayNowBtn.MouseLeave:Connect(function()
		setLobbyPlayHover(false)
	end)
	lobbyPlayNowBtn.SelectionGained:Connect(function()
		setLobbyPlayHover(true)
	end)
	lobbyPlayNowBtn.SelectionLost:Connect(function()
		setLobbyPlayHover(false)
	end)
	lobbyPlayNowBtn.Activated:Connect(fireSquadDeployNow)

	-- Top-Right Uniform Matte-Obsidian Utility Pills in Lobby (`REWARDS` & `SETTINGS`)
	local lobbyTopRightBar = makeFrame(
		"LobbyTopRightUtilityBar",
		UDim2.fromOffset(0, 36),
		UDim2.new(1, -16, 0, 12),
		Vector2.new(1, 0),
		Color3.new(0, 0, 0),
		1,
		gui
	)
	lobbyTopRightBar.AutomaticSize = Enum.AutomaticSize.X
	lobbyTopRightBar.Visible = false
	do
		local ltrLayout = Instance.new("UIListLayout")
		ltrLayout.FillDirection = Enum.FillDirection.Horizontal
		ltrLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
		ltrLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		ltrLayout.Padding = UDim.new(0, 8)
		ltrLayout.SortOrder = Enum.SortOrder.LayoutOrder
		ltrLayout.Parent = lobbyTopRightBar
	end

	local function makeUtilityPill(
		parentHost: Instance,
		btnName: string,
		order: number,
		widthPx: number,
		heightPx: number,
		labelTxt: string,
		onClick: () -> ()
	): (TextButton, UIStroke)
		local uBtn = Instance.new("TextButton")
		uBtn.Name = btnName
		uBtn.LayoutOrder = order
		uBtn.Size = UDim2.fromOffset(widthPx, heightPx)
		uBtn.BackgroundColor3 = SURFACE_ELEVATED
		uBtn.BackgroundTransparency = 0.06
		uBtn.BorderSizePixel = 0
		uBtn.AutoButtonColor = false
		uBtn.Selectable = true
		uBtn.Font = Enum.Font.GothamBold
		uBtn.Text = labelTxt
		uBtn.TextSize = 12
		uBtn.TextColor3 = TEXT_PRIMARY
		uBtn.Parent = parentHost
		addCorner(uBtn, 7)
		local uSt = addStroke(uBtn, BORDER_SLATE, 1, 0.18)
		uBtn.MouseEnter:Connect(function()
			uBtn.BackgroundColor3 = SURFACE_BUTTON_HOVER
			uSt.Color = ACCENT_GOLD
		end)
		uBtn.MouseLeave:Connect(function()
			uBtn.BackgroundColor3 = SURFACE_ELEVATED
			uSt.Color = BORDER_SLATE
		end)
		uBtn.Activated:Connect(onClick)
		return uBtn, uSt
	end

	local lobbyRewardsBtn, _ = makeUtilityPill(lobbyTopRightBar, "LobbyPrizesPill", 1, 92, 34, "REWARDS", requestOpenAwardsHub)
	local lobbyPrizesBadge = makeFrame(
		"LobbyUnclaimedBadge",
		UDim2.fromOffset(18, 15),
		UDim2.new(1, 3, 0, -4),
		Vector2.new(1, 0),
		ACCENT_GOLD,
		0,
		lobbyRewardsBtn
	)
	lobbyPrizesBadge.Visible = false
	lobbyPrizesBadge.ZIndex = lobbyRewardsBtn.ZIndex + 3
	addCorner(lobbyPrizesBadge, 7)
	local lobbyPrizesBadgeLbl = makeLabel(
		"CountText",
		"0",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Enum.Font.GothamBlack,
		9,
		DARK_INK,
		Enum.TextXAlignment.Center,
		lobbyPrizesBadge
	)
	lobbyPrizesBadgeLbl.ZIndex = lobbyPrizesBadge.ZIndex + 1

	makeUtilityPill(lobbyTopRightBar, "LobbySettingsPill", 2, 94, 34, "SETTINGS", function()
		triggerQuickAction("Settings")
	end)

	-- Touch Combat Utility Pills (`REWARDS` & `MENU`, kept clean & discrete on Touch so Vitals stays uncluttered)
	local combatTouchUtilityBar = makeFrame(
		"CombatTouchUtilityBar",
		UDim2.fromOffset(0, 30),
		UDim2.new(1, -150, 0, 8),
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

	local touchRewardsBtn, _ = makeUtilityPill(combatTouchUtilityBar, "TouchRewardsPill", 1, 78, 30, "REWARDS", requestOpenAwardsHub)
	local touchRewardsBadge = makeFrame(
		"TouchUnclaimedBadge",
		UDim2.fromOffset(16, 14),
		UDim2.new(1, 2, 0, -4),
		Vector2.new(1, 0),
		ACCENT_GOLD,
		0,
		touchRewardsBtn
	)
	touchRewardsBadge.Visible = false
	touchRewardsBadge.ZIndex = touchRewardsBtn.ZIndex + 3
	addCorner(touchRewardsBadge, 6)
	local touchRewardsBadgeLbl = makeLabel(
		"CountText",
		"0",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Enum.Font.GothamBlack,
		9,
		DARK_INK,
		Enum.TextXAlignment.Center,
		touchRewardsBadge
	)
	touchRewardsBadgeLbl.ZIndex = touchRewardsBadge.ZIndex + 1

	makeUtilityPill(combatTouchUtilityBar, "TouchMenuPill", 2, 62, 30, "MENU", function()
		triggerQuickAction("Settings")
	end)

	-- Lobby Top-Left Sleek Compact Wallet Pill (`$100 | 0 CORES`, #0B0E14 surface, 1px #303A4A border)
	local lobbyWalletPill = makeFrame(
		"LobbyCompactWalletPill",
		UDim2.fromOffset(0, 34),
		UDim2.fromOffset(14, 12),
		Vector2.zero,
		SURFACE_PRIMARY,
		SURFACE_TRANS,
		gui
	)
	lobbyWalletPill.AutomaticSize = Enum.AutomaticSize.X
	lobbyWalletPill.Visible = false
	addCorner(lobbyWalletPill, 8)
	addStroke(lobbyWalletPill, BORDER_SUBTLE, 1, 0.22)
	do
		local lwPad = Instance.new("UIPadding")
		lwPad.PaddingLeft = UDim.new(0, 10)
		lwPad.PaddingRight = UDim.new(0, 10)
		lwPad.Parent = lobbyWalletPill

		local lwLayout = Instance.new("UIListLayout")
		lwLayout.FillDirection = Enum.FillDirection.Horizontal
		lwLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		lwLayout.Padding = UDim.new(0, 8)
		lwLayout.SortOrder = Enum.SortOrder.LayoutOrder
		lwLayout.Parent = lobbyWalletPill
	end

	local lobbyCashPip = makeFrame("CashPip", UDim2.fromOffset(6, 6), UDim2.fromOffset(0, 0), Vector2.zero, ACCENT_GOLD, 0, lobbyWalletPill)
	lobbyCashPip.LayoutOrder = 1
	addCorner(lobbyCashPip, 3)

	local lobbyCashLbl = makeLabel(
		"LobbyCashLabel",
		"$350",
		UDim2.fromOffset(0, 20),
		UDim2.fromOffset(0, 0),
		Enum.Font.GothamBlack,
		14,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		lobbyWalletPill
	)
	lobbyCashLbl.LayoutOrder = 2
	lobbyCashLbl.AutomaticSize = Enum.AutomaticSize.X

	local lobbySep = makeFrame("Sep", UDim2.fromOffset(1, 14), UDim2.fromOffset(0, 0), Vector2.zero, BORDER_SUBTLE, 0.25, lobbyWalletPill)
	lobbySep.LayoutOrder = 3

	local lobbyCorePip = makeFrame("CorePip", UDim2.fromOffset(6, 6), UDim2.fromOffset(0, 0), Vector2.zero, TEXT_MUTED, 0, lobbyWalletPill)
	lobbyCorePip.LayoutOrder = 4
	lobbyCorePip.Rotation = 45
	addCorner(lobbyCorePip, 1)

	local lobbyCoresLbl = makeLabel(
		"LobbyCoresLabel",
		"0 CORES",
		UDim2.fromOffset(0, 20),
		UDim2.fromOffset(0, 0),
		Enum.Font.GothamBold,
		13,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		lobbyWalletPill
	)
	lobbyCoresLbl.LayoutOrder = 5
	lobbyCoresLbl.AutomaticSize = Enum.AutomaticSize.X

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
		lobbyActionBar = lobbyActionBar,
		lobbyActionText = lobbyActionText,
		lobbyPlayNowBtn = lobbyPlayNowBtn,
		lobbyTopRightBar = lobbyTopRightBar,
		lobbyPrizesBadge = lobbyPrizesBadge,
		lobbyPrizesBadgeLbl = lobbyPrizesBadgeLbl,
		combatTouchUtilityBar = combatTouchUtilityBar,
		touchRewardsBadge = touchRewardsBadge,
		touchRewardsBadgeLbl = touchRewardsBadgeLbl,
		lobbyWalletPill = lobbyWalletPill,
		lobbyCashLbl = lobbyCashLbl,
		lobbyCoresLbl = lobbyCoresLbl,
	}
end)()

--------------------------------------------------------------------------------
-- 2B. LOBBY SQUAD BOOTH PARTY SIZE MODAL (`SquadBoothPartyModal`, `460x292px`)
--     & LIVE LAUNCH COUNTDOWN CARD (`SquadLaunchCountdownCard`, `424x118px`)
--------------------------------------------------------------------------------
local OBSIDIAN_MODAL_BG = Color3.fromRGB(12, 16, 23) -- #0C1017
local CORAL_RIM = Color3.fromRGB(244, 63, 94) -- #F43F5E
local CORAL_RIM_HOVER = Color3.fromRGB(251, 113, 133) -- #FB7185
local CORAL_SURFACE = Color3.fromRGB(28, 16, 20)
local CORAL_SURFACE_HOVER = Color3.fromRGB(48, 22, 28)
local CORAL_TEXT = Color3.fromRGB(254, 205, 211)
local EMERALD_CTA = Color3.fromRGB(16, 185, 129) -- #10B981
local EMERALD_CTA_HOVER = Color3.fromRGB(52, 211, 153) -- #34D399
local EMERALD_BADGE_BG = Color3.fromRGB(14, 44, 34)
local AMBER_BADGE_BG = Color3.fromRGB(38, 28, 12)
local SQUAD_MODAL_W, SQUAD_MODAL_H = 460, 292
local SQUAD_CARD_W, SQUAD_CARD_H = 424, 118

local squadBoothUi = (function()
	-- Full-screen dimmed scrim while Host is selecting Squad Size (Phase A)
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

	-- Phase A: Centered High-Contrast Obsidian-and-Amber Party Size Modal (`~460x292px`)
	local partyModal = makeFrame(
		"SquadBoothPartyModal",
		UDim2.fromOffset(SQUAD_MODAL_W, SQUAD_MODAL_H),
		UDim2.new(0.5, 0, 0.5, -layoutCoords.halfTopInsetScaled),
		Vector2.new(0.5, 0.5),
		OBSIDIAN_MODAL_BG,
		0.03,
		gui
	)
	partyModal.Active = true
	partyModal.Visible = false
	partyModal.ZIndex = 40
	addCorner(partyModal, 14)
	local partyModalStroke = addStroke(partyModal, ACCENT_GOLD, 1.8, 0.08)

	local topSpine = makeFrame(
		"AmberTopSpine",
		UDim2.new(1, -32, 0, 3),
		UDim2.fromOffset(16, 0),
		Vector2.zero,
		ACCENT_GOLD,
		0,
		partyModal
	)
	topSpine.ZIndex = 41
	addCorner(topSpine, 2)

	local modalTitle = makeLabel(
		"SquadPodHeaderTitle",
		"SQUAD POD #1",
		UDim2.new(1, -28, 0, 26),
		UDim2.fromOffset(14, 14),
		Enum.Font.GothamBlack,
		22,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Center,
		partyModal
	)
	modalTitle.ZIndex = 41

	local modalSubtitle = makeLabel(
		"SquadPodHeaderSubtitle",
		"HOW MANY DEFENDERS CAN JOIN?",
		UDim2.new(1, -28, 0, 18),
		UDim2.fromOffset(14, 42),
		Enum.Font.GothamBold,
		13,
		ACCENT_GOLD_HOVER,
		Enum.TextXAlignment.Center,
		partyModal
	)
	modalSubtitle.TextScaled = true
	modalSubtitle.ZIndex = 41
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
	gridLayout.CellSize = UDim2.new(0.5, -6, 0, 60) -- 60px tall (>= 56px for effortless tablet tapping!)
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
		cBtn.BackgroundTransparency = 0.02
		cBtn.BorderSizePixel = 0
		cBtn.AutoButtonColor = false
		cBtn.Selectable = true
		cBtn.Text = ""
		cBtn.ZIndex = 42
		cBtn.Parent = gridHost
		addCorner(cBtn, 10)
		local cStroke = addStroke(cBtn, BORDER_SLATE, 1.5, 0.12)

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

		local numLbl = makeLabel(
			"CountNum",
			tostring(item.count),
			UDim2.fromScale(1, 1),
			UDim2.fromOffset(0, 0),
			Enum.Font.GothamBlack,
			19,
			DARK_INK,
			Enum.TextXAlignment.Center,
			numBadge
		)
		numLbl.ZIndex = 44

		local mainLbl = makeLabel(
			"ChoiceTitle",
			item.title,
			UDim2.new(1, -60, 0, 22),
			UDim2.fromOffset(56, 10),
			Enum.Font.GothamBlack,
			16,
			TEXT_PRIMARY,
			Enum.TextXAlignment.Left,
			cBtn
		)
		mainLbl.TextScaled = true
		mainLbl.ZIndex = 43
		local mainTc = Instance.new("UITextSizeConstraint")
		mainTc.MinTextSize = 12
		mainTc.MaxTextSize = 16
		mainTc.Parent = mainLbl

		local tagLbl = makeLabel(
			"ChoiceSubTag",
			item.tag,
			UDim2.new(1, -60, 0, 16),
			UDim2.fromOffset(56, 33),
			Enum.Font.GothamBold,
			11,
			ACCENT_GOLD_HOVER,
			Enum.TextXAlignment.Left,
			cBtn
		)
		tagLbl.ZIndex = 43

		local function setChoiceHovered(hov: boolean)
			cBtn.BackgroundColor3 = if hov then SURFACE_BUTTON_HOVER else SURFACE_BUTTON
			cStroke.Color = if hov then ACCENT_GOLD else BORDER_SLATE
			cStroke.Thickness = if hov then 2.0 else 1.5
			cStroke.Transparency = if hov then 0.0 else 0.12
			numBadge.BackgroundColor3 = if hov then ACCENT_GOLD_HOVER else ACCENT_GOLD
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
	leaveModalBtn.BackgroundColor3 = CORAL_SURFACE
	leaveModalBtn.BorderSizePixel = 0
	leaveModalBtn.AutoButtonColor = false
	leaveModalBtn.Selectable = true
	leaveModalBtn.Font = Enum.Font.GothamBlack
	leaveModalBtn.Text = "LEAVE BOOTH"
	leaveModalBtn.TextSize = 15
	leaveModalBtn.TextColor3 = CORAL_TEXT
	leaveModalBtn.ZIndex = 42
	leaveModalBtn.Parent = partyModal
	addCorner(leaveModalBtn, 10)
	local leaveModalStroke = addStroke(leaveModalBtn, CORAL_RIM, 1.5, 0.08)

	local function setLeaveModalHover(hov: boolean)
		leaveModalBtn.BackgroundColor3 = if hov then CORAL_SURFACE_HOVER else CORAL_SURFACE
		leaveModalStroke.Color = if hov then CORAL_RIM_HOVER else CORAL_RIM
		leaveModalStroke.Thickness = if hov then 1.9 else 1.5
	end
	leaveModalBtn.MouseEnter:Connect(function()
		setLeaveModalHover(true)
	end)
	leaveModalBtn.MouseLeave:Connect(function()
		setLeaveModalHover(false)
	end)
	leaveModalBtn.SelectionGained:Connect(function()
		setLeaveModalHover(true)
	end)
	leaveModalBtn.SelectionLost:Connect(function()
		setLeaveModalHover(false)
	end)
	leaveModalBtn.Activated:Connect(function()
		local bId = math.max(1, getEffectiveSquadBoothId())
		fireLeaveSquadBooth(bId)
	end)

	-- Explicit 2x2 + Bottom Leave Gamepad D-Pad Navigation Graph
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

	-- Phase B: Top-Center Live Squad Launch Countdown Card (`~424x118px`, Obsidian #0C1017 + #F59E0B/#10B981 border)
	local countdownCard = makeFrame(
		"SquadLaunchCountdownCard",
		UDim2.fromOffset(SQUAD_CARD_W, SQUAD_CARD_H),
		UDim2.new(0.5, 0, 0, 10),
		Vector2.new(0.5, 0),
		OBSIDIAN_MODAL_BG,
		0.04,
		gui
	)
	countdownCard.Visible = false
	countdownCard.ZIndex = 24
	addCorner(countdownCard, 12)
	local countdownCardStroke = addStroke(countdownCard, ACCENT_GOLD, 1.8, 0.08)

	local cardTopSpine = makeFrame(
		"CountdownTopSpine",
		UDim2.new(1, -24, 0, 3),
		UDim2.fromOffset(12, 0),
		Vector2.zero,
		ACCENT_GOLD,
		0,
		countdownCard
	)
	cardTopSpine.ZIndex = 25
	addCorner(cardTopSpine, 2)

	local cardStatusLbl = makeLabel(
		"SquadPodStatusLabel",
		"SQUAD POD #1  |  PLAYERS: 1 / 4",
		UDim2.new(1, -112, 0, 20),
		UDim2.fromOffset(14, 9),
		Enum.Font.GothamBlack,
		14,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		countdownCard
	)
	cardStatusLbl.TextScaled = true
	cardStatusLbl.ZIndex = 25
	do
		local stTc = Instance.new("UITextSizeConstraint")
		stTc.MinTextSize = 11
		stTc.MaxTextSize = 14
		stTc.Parent = cardStatusLbl
	end

	local pipsHost = makeFrame(
		"PlayerSlotPipsHost",
		UDim2.fromOffset(84, 16),
		UDim2.new(1, -14, 0, 11),
		Vector2.new(1, 0),
		Color3.new(0, 0, 0),
		1,
		countdownCard
	)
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
		local pip = makeFrame(
			"PlayerSlotPip_" .. tostring(sIdx),
			UDim2.fromOffset(16, 10),
			UDim2.fromOffset(0, 0),
			Vector2.zero,
			SURFACE_TRACK,
			0,
			pipsHost
		)
		pip.LayoutOrder = sIdx
		pip.ZIndex = 26
		addCorner(pip, 5)
		local pSt = addStroke(pip, BORDER_SLATE, 1, 0.15)
		table.insert(slotPips, { frame = pip, stroke = pSt })
	end

	local countdownBadge = makeFrame(
		"CountdownTimerBadge",
		UDim2.new(1, -24, 0, 32),
		UDim2.fromOffset(12, 35),
		Vector2.zero,
		AMBER_BADGE_BG,
		0.05,
		countdownCard
	)
	countdownBadge.ZIndex = 25
	addCorner(countdownBadge, 8)
	local countdownBadgeStroke = addStroke(countdownBadge, ACCENT_GOLD, 1.3, 0.18)

	local countdownBadgeScale = Instance.new("UIScale")
	countdownBadgeScale.Scale = 1.0
	countdownBadgeScale.Parent = countdownBadge

	local countdownBadgeText = makeLabel(
		"CountdownTimerText",
		"STARTING IN 15s",
		UDim2.new(1, -16, 1, 0),
		UDim2.fromOffset(8, 0),
		Enum.Font.GothamBlack,
		17,
		ACCENT_GOLD_HOVER,
		Enum.TextXAlignment.Center,
		countdownBadge
	)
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
	startNowBtn.BackgroundColor3 = EMERALD_CTA
	startNowBtn.BorderSizePixel = 0
	startNowBtn.AutoButtonColor = false
	startNowBtn.Active = true
	startNowBtn.Selectable = true
	startNowBtn.Font = Enum.Font.GothamBlack
	startNowBtn.Text = "START NOW"
	startNowBtn.TextSize = 15
	startNowBtn.TextColor3 = Color3.fromRGB(7, 18, 12)
	startNowBtn.ZIndex = 26
	startNowBtn.Parent = countdownCard
	addCorner(startNowBtn, 8)
	local startNowStroke = addStroke(startNowBtn, Color3.fromRGB(167, 243, 208), 1.3, 0.16)

	local function setStartNowHover(hov: boolean)
		startNowBtn.BackgroundColor3 = if hov then EMERALD_CTA_HOVER else EMERALD_CTA
		startNowStroke.Transparency = if hov then 0.0 else 0.16
	end
	startNowBtn.MouseEnter:Connect(function()
		setStartNowHover(true)
	end)
	startNowBtn.MouseLeave:Connect(function()
		setStartNowHover(false)
	end)
	startNowBtn.SelectionGained:Connect(function()
		setStartNowHover(true)
	end)
	startNowBtn.SelectionLost:Connect(function()
		setStartNowHover(false)
	end)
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
	addCorner(leaveCardBtn, 8)
	local leaveCardStroke = addStroke(leaveCardBtn, CORAL_RIM, 1.5, 0.08)

	local function setLeaveCardHover(hov: boolean)
		leaveCardBtn.BackgroundColor3 = if hov then CORAL_SURFACE_HOVER else CORAL_SURFACE
		leaveCardStroke.Color = if hov then CORAL_RIM_HOVER else CORAL_RIM
	end
	leaveCardBtn.MouseEnter:Connect(function()
		setLeaveCardHover(true)
	end)
	leaveCardBtn.MouseLeave:Connect(function()
		setLeaveCardHover(false)
	end)
	leaveCardBtn.SelectionGained:Connect(function()
		setLeaveCardHover(true)
	end)
	leaveCardBtn.SelectionLost:Connect(function()
		setLeaveCardHover(false)
	end)
	leaveCardBtn.Activated:Connect(function()
		local bId = math.max(1, getEffectiveSquadBoothId())
		fireLeaveSquadBooth(bId)
	end)

	-- Explicit Console Gamepad D-Pad Navigation on SquadLaunchCountdownCard (`START NOW` <-> `LEAVE`)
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
		if not isAnyModalOrMenuOpen() then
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
		-- Do NOT disable PS5/Xbox virtual cursor when transitioning from SquadBoothPartyModal -> SquadLaunchCountdownCard!
		-- Only release virtual cursor on actual deployment (InCommandLobby == false) or leaving the booth (InSquadBoothId == 0).
		if not stayingInCountdownPod then
			releaseSquadBoothGamepadCursorIfDone()
			if not isAnyModalOrMenuOpen() and player:GetAttribute("UIModalOpen") == true then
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
-- 3. BOTTOM-LEFT SLEEK VITALS CARD (`TacticalVitalsCard`, `216x84px`)
--    + PERMANENTLY HIDDEN `BuyAdvisorPill`
--------------------------------------------------------------------------------
local VITALS_W, VITALS_H = 216, 84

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
	addCorner(card, 9)
	addStroke(card, BORDER_SUBTLE, 1, 0.22)

	-- Row 1 (Y = 8..24): `$100` (gold dot + bold white number) + `0 CORES` (silver-amber diamond + bold white number) + `LV.1` tag
	local walletRow = makeFrame(
		"WalletHeaderRow",
		UDim2.new(1, -20, 0, 18),
		UDim2.fromOffset(10, 7),
		Vector2.zero,
		Color3.new(0, 0, 0),
		1,
		card
	)

	local cashScaleHost = makeFrame(
		"CashScaleHost",
		UDim2.fromOffset(0, 18),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		Color3.new(0, 0, 0),
		1,
		walletRow
	)
	cashScaleHost.AutomaticSize = Enum.AutomaticSize.X

	local cashScale = Instance.new("UIScale")
	cashScale.Scale = 1.0
	cashScale.Parent = cashScaleHost

	local walletLeftLayout = Instance.new("UIListLayout")
	walletLeftLayout.FillDirection = Enum.FillDirection.Horizontal
	walletLeftLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	walletLeftLayout.Padding = UDim.new(0, 6)
	walletLeftLayout.SortOrder = Enum.SortOrder.LayoutOrder
	walletLeftLayout.Parent = cashScaleHost

	local cashDot = makeFrame("CashPip", UDim2.fromOffset(6, 6), UDim2.fromOffset(0, 0), Vector2.zero, ACCENT_GOLD, 0, cashScaleHost)
	cashDot.LayoutOrder = 1
	addCorner(cashDot, 3)

	local cashLabel = makeLabel(
		"CashCounterLabel",
		"$350",
		UDim2.fromOffset(0, 18),
		UDim2.fromOffset(0, 0),
		Enum.Font.GothamBlack,
		13,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		cashScaleHost
	)
	cashLabel.LayoutOrder = 2
	cashLabel.AutomaticSize = Enum.AutomaticSize.X

	local walletSep = makeFrame("Sep", UDim2.fromOffset(1, 11), UDim2.fromOffset(0, 0), Vector2.zero, BORDER_SUBTLE, 0.25, cashScaleHost)
	walletSep.LayoutOrder = 3

	local coreDiamond = makeFrame(
		"CorePip",
		UDim2.fromOffset(5, 5),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		Color3.fromRGB(205, 180, 128),
		0,
		cashScaleHost
	)
	coreDiamond.LayoutOrder = 4
	coreDiamond.Rotation = 45
	addCorner(coreDiamond, 1)

	local coresLabel = makeLabel(
		"CoresCounterLabel",
		"0 CORES",
		UDim2.fromOffset(0, 18),
		UDim2.fromOffset(0, 0),
		Enum.Font.GothamBold,
		12,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		cashScaleHost
	)
	coresLabel.LayoutOrder = 5
	coresLabel.AutomaticSize = Enum.AutomaticSize.X

	local levelTagBtn = Instance.new("TextButton")
	levelTagBtn.Name = "CommanderLevelTag"
	levelTagBtn.Size = UDim2.fromOffset(42, 18)
	levelTagBtn.Position = UDim2.new(1, 0, 0, 0)
	levelTagBtn.AnchorPoint = Vector2.new(1, 0)
	levelTagBtn.BackgroundTransparency = 1
	levelTagBtn.BorderSizePixel = 0
	levelTagBtn.AutoButtonColor = false
	levelTagBtn.Font = Enum.Font.GothamBlack
	levelTagBtn.Text = "LV.1"
	levelTagBtn.TextSize = 11
	levelTagBtn.TextColor3 = TEXT_MUTED
	levelTagBtn.TextXAlignment = Enum.TextXAlignment.Right
	levelTagBtn.Parent = walletRow
	levelTagBtn.Activated:Connect(requestOpenAwardsHub)

	-- Row 2 (Y = 33..49): `HP` slim 8px emerald bar (#10B981 on #1E2634 track) + crisp white `100`
	makeLabel(
		"HPTag",
		"HP",
		UDim2.fromOffset(28, 14),
		UDim2.fromOffset(10, 33),
		Enum.Font.GothamBlack,
		11,
		TEXT_MUTED,
		Enum.TextXAlignment.Left,
		card
	)

	local hpTrack = makeFrame(
		"HPBarTrack",
		UDim2.new(1, -80, 0, 8),
		UDim2.fromOffset(40, 36),
		Vector2.zero,
		SURFACE_TRACK,
		0.04,
		card
	)
	hpTrack.ClipsDescendants = true
	addCorner(hpTrack, 4)

	local hpFill = makeFrame(
		"HPBarFill",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		ACCENT_HP,
		0,
		hpTrack
	)
	addCorner(hpFill, 4)

	local hpValueLabel = makeLabel(
		"HPValueLabel",
		"100",
		UDim2.fromOffset(32, 14),
		UDim2.new(1, -10, 0, 33),
		Enum.Font.GothamBlack,
		12,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Right,
		card
	)
	hpValueLabel.AnchorPoint = Vector2.new(1, 0)

	-- Row 3 (Y = 56..72): `SHD` slim 6px steel-blue bar (#60A5FA on #1E2634 track) + crisp white `100`
	makeLabel(
		"ShieldTag",
		"SHD",
		UDim2.fromOffset(28, 14),
		UDim2.fromOffset(10, 56),
		Enum.Font.GothamBlack,
		11,
		TEXT_MUTED,
		Enum.TextXAlignment.Left,
		card
	)

	local shieldTrack = makeFrame(
		"ShieldBarTrack",
		UDim2.new(1, -80, 0, 6),
		UDim2.fromOffset(40, 60),
		Vector2.zero,
		SURFACE_TRACK,
		0.04,
		card
	)
	shieldTrack.ClipsDescendants = true
	addCorner(shieldTrack, 3)

	local shieldFill = makeFrame(
		"ShieldBarFill",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		ACCENT_SHIELD,
		0,
		shieldTrack
	)
	addCorner(shieldFill, 3)

	local shieldValueLabel = makeLabel(
		"ShieldValueLabel",
		"100",
		UDim2.fromOffset(32, 14),
		UDim2.new(1, -10, 0, 56),
		Enum.Font.GothamBlack,
		12,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Right,
		card
	)
	shieldValueLabel.AnchorPoint = Vector2.new(1, 0)

	-- Permanently Suppressed `BuyAdvisorPill` (Sacred Center Screen Zone!)
	local advisorBtn = Instance.new("TextButton")
	advisorBtn.Name = "BuyAdvisorPill"
	advisorBtn.Size = UDim2.fromOffset(0, 0)
	advisorBtn.BackgroundTransparency = 1
	advisorBtn.Text = ""
	advisorBtn.Visible = false
	advisorBtn.Parent = gui

	return {
		card = card,
		cashScale = cashScale,
		cashLabel = cashLabel,
		coresLabel = coresLabel,
		levelTagBtn = levelTagBtn,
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
-- 4. COMPACT ACTIVE GEAR / SPEEDOMETER PILL (`TacticalLoadoutOrDriveCard`, `208x58px`)
--    * Bottom-Right on PC / PS5 Console; Above Bottom-Left Vitals `(0, 14, 1, -106)` on Touch!
--------------------------------------------------------------------------------
local LOADOUT_W, LOADOUT_H = 208, 58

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
	addCorner(card, 9)
	addStroke(card, BORDER_SUBTLE, 1, 0.22)

	-- PANE A: On-Foot Active Weapon + View Pill & Dash Pill (Zero Verbose Control Prose!)
	local onFootPane = makeFrame(
		"OnFootLoadoutPane",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		Color3.new(0, 0, 0),
		1,
		card
	)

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

	local weaponLvlLabel = makeLabel(
		"WeaponLevelTag",
		"LV.1",
		UDim2.fromOffset(38, 18),
		UDim2.new(1, -10, 0, 7),
		Enum.Font.GothamBold,
		10,
		TEXT_MUTED,
		Enum.TextXAlignment.Right,
		onFootPane
	)
	weaponLvlLabel.AnchorPoint = Vector2.new(1, 0)

	local viewModeChip = Instance.new("TextButton")
	viewModeChip.Name = "CameraViewChipBtn"
	viewModeChip.Size = UDim2.fromOffset(64, 20)
	viewModeChip.Position = UDim2.fromOffset(12, 30)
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
	addCorner(viewModeChip, 5)
	local viewModeChipStroke = addStroke(viewModeChip, BORDER_SLATE, 1, 0.20)
	viewModeChip.Activated:Connect(toggleOnFootCameraView)

	local dashPipBtn = Instance.new("TextButton")
	dashPipBtn.Name = "TacticalDashPip"
	dashPipBtn.Size = UDim2.fromOffset(82, 20)
	dashPipBtn.Position = UDim2.fromOffset(82, 30)
	dashPipBtn.BackgroundColor3 = SURFACE_BUTTON
	dashPipBtn.BorderSizePixel = 0
	dashPipBtn.AutoButtonColor = false
	dashPipBtn.Active = true
	dashPipBtn.Selectable = true
	dashPipBtn.Text = ""
	dashPipBtn.ClipsDescendants = true
	dashPipBtn.Parent = onFootPane
	addCorner(dashPipBtn, 5)
	local dashPipStroke = addStroke(dashPipBtn, BORDER_SLATE, 1, 0.20)

	local dashPipFill = makeFrame(
		"DashCooldownFill",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		ACCENT_GOLD,
		0.76,
		dashPipBtn
	)
	addCorner(dashPipFill, 5)

	local dashPipLabel = makeLabel(
		"DashPipLabel",
		"[Q] DASH",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Enum.Font.GothamBlack,
		10,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Center,
		dashPipBtn
	)
	dashPipBtn.Activated:Connect(function()
		if not isAnyModalOrMenuOpen() and not isCharacterSeatedInVehicle() then
			player:SetAttribute("TouchEvadeDash", os.clock())
		end
	end)

	-- PANE B: Vehicle Drive Mode (Clean Bold White `042` + Muted `MPH` + Slim Vehicle `HP` & `BOOST` Micro-Bars)
	local drivePane = makeFrame(
		"VehicleDrivePane",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		Color3.new(0, 0, 0),
		1,
		card
	)
	drivePane.Visible = false

	local speedValueLabel = makeLabel(
		"SpeedValueLabel",
		"000",
		UDim2.fromOffset(62, 28),
		UDim2.fromOffset(12, 6),
		Enum.Font.GothamBlack,
		26,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		drivePane
	)

	local speedUnitLabel = makeLabel(
		"SpeedUnitLabel",
		"MPH",
		UDim2.fromOffset(30, 14),
		UDim2.fromOffset(13, 36),
		Enum.Font.GothamBold,
		10,
		TEXT_MUTED,
		Enum.TextXAlignment.Left,
		drivePane
	)

	local gearLabel = makeLabel(
		"GearLabel",
		"N",
		UDim2.fromOffset(26, 14),
		UDim2.fromOffset(44, 36),
		Enum.Font.GothamBlack,
		10,
		ACCENT_GOLD,
		Enum.TextXAlignment.Left,
		drivePane
	)

	makeLabel(
		"VehHPLabel",
		"HP",
		UDim2.fromOffset(34, 12),
		UDim2.fromOffset(82, 13),
		Enum.Font.GothamBlack,
		9,
		TEXT_MUTED,
		Enum.TextXAlignment.Left,
		drivePane
	)
	local vehHpTrack = makeFrame(
		"VehHPTrack",
		UDim2.new(1, -130, 0, 6),
		UDim2.fromOffset(120, 16),
		Vector2.zero,
		SURFACE_TRACK,
		0.04,
		drivePane
	)
	vehHpTrack.ClipsDescendants = true
	addCorner(vehHpTrack, 3)
	local vehHpFill = makeFrame(
		"VehHPFill",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		ACCENT_HP,
		0,
		vehHpTrack
	)
	addCorner(vehHpFill, 3)

	makeLabel(
		"VehNitroLabel",
		"BOOST",
		UDim2.fromOffset(36, 12),
		UDim2.fromOffset(82, 33),
		Enum.Font.GothamBlack,
		9,
		TEXT_MUTED,
		Enum.TextXAlignment.Left,
		drivePane
	)
	local vehNitroTrack = makeFrame(
		"VehNitroTrack",
		UDim2.new(1, -130, 0, 6),
		UDim2.fromOffset(120, 36),
		Vector2.zero,
		SURFACE_TRACK,
		0.04,
		drivePane
	)
	vehNitroTrack.ClipsDescendants = true
	addCorner(vehNitroTrack, 3)
	local vehNitroFill = makeFrame(
		"VehNitroFill",
		UDim2.fromScale(1, 1),
		UDim2.fromOffset(0, 0),
		Vector2.zero,
		ACCENT_GOLD,
		0,
		vehNitroTrack
	)
	addCorner(vehNitroFill, 3)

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
-- 4B. BOTTOM-CENTER SLEEK FLOATING DOCK (`QuickGearBar`)
--     * Matte #0B0E14 surface, 10px corner radius, 1px #2E3848 border, 6px padding
--     * Uniform single-line #18202E buttons, 1px #2E3A4E border, 15px GothamBlack #F8FAFC text
--     * Lobby:  `WEAPONS` | `VEHICLES` | `ARMOR` | `VIP`
--     * Combat: `WEAPONS` | `VEHICLES` | `DRIVE` (or `EXIT`) | `MAP` | `LOBBY`
--------------------------------------------------------------------------------
local quickGearUi = (function()
	local bar = makeFrame(
		"QuickGearBar",
		UDim2.fromOffset(0, 50),
		UDim2.new(0.5, 0, 1, -12),
		Vector2.new(0.5, 1),
		SURFACE_PRIMARY,
		SURFACE_TRANS,
		gui
	)
	bar.AutomaticSize = Enum.AutomaticSize.X
	addCorner(bar, 10)
	addStroke(bar, BORDER_DOCK, 1, 0.18)
	do
		local barPad = Instance.new("UIPadding")
		barPad.PaddingLeft = UDim.new(0, 6)
		barPad.PaddingRight = UDim.new(0, 6)
		barPad.PaddingTop = UDim.new(0, 6)
		barPad.PaddingBottom = UDim.new(0, 6)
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

	type DockProgressDecor = {
		stroke: UIStroke,
		track: Frame,
		fill: Frame,
		readyPip: Frame,
		readyPipScale: UIScale,
		isHovered: () -> boolean,
	}

	local function attachDockUpgradeProgress(btn: TextButton, st: UIStroke, isHoveredFn: () -> boolean): DockProgressDecor
		local progTrack = makeFrame(
			"UnlockProgressTrack",
			UDim2.new(1, -12, 0, 2),
			UDim2.new(0, 6, 1, -4),
			Vector2.zero,
			SURFACE_TRACK,
			0.20,
			btn
		)
		progTrack.ClipsDescendants = true
		progTrack.ZIndex = 7
		addCorner(progTrack, 1)

		local progFill = makeFrame(
			"UnlockProgressFill",
			UDim2.fromScale(0, 1),
			UDim2.fromOffset(0, 0),
			Vector2.zero,
			ACCENT_GOLD,
			0,
			progTrack
		)
		progFill.ZIndex = 8
		addCorner(progFill, 1)

		local readyPip = makeFrame(
			"UpgradeReadyPip",
			UDim2.fromOffset(9, 9),
			UDim2.new(1, -2, 0, 2),
			Vector2.new(1, 0),
			EMERALD_CTA,
			0,
			btn
		)
		readyPip.Visible = false
		readyPip.ZIndex = 10
		addCorner(readyPip, 5)
		addStroke(readyPip, DARK_INK, 1.2, 0.0)

		local pipScale = Instance.new("UIScale")
		pipScale.Scale = 1.0
		pipScale.Parent = readyPip

		return {
			stroke = st,
			track = progTrack,
			fill = progFill,
			readyPip = readyPip,
			readyPipScale = pipScale,
			isHovered = isHoveredFn,
		}
	end

	local function buildDockBtn(
		name: string,
		order: number,
		widthPx: number,
		labelText: string,
		goldHighlight: boolean?
	): (TextButton, UIStroke, TextLabel, () -> boolean)
		local isGold = (goldHighlight == true)
		local baseBorderCol = if isGold then ACCENT_GOLD else BORDER_DOCK_BTN
		local baseBorderTrans = if isGold then 0.16 else 0.18
		local hoveredNow = false

		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.LayoutOrder = order
		btn.Size = UDim2.fromOffset(widthPx, 38)
		btn.BackgroundColor3 = SURFACE_BUTTON
		btn.BackgroundTransparency = 0.04
		btn.BorderSizePixel = 0
		btn.AutoButtonColor = false
		btn.Selectable = true
		btn.Text = ""
		btn.ZIndex = 6
		btn.Parent = bar
		addCorner(btn, 7)
		local st = addStroke(btn, baseBorderCol, if isGold then 1.4 else 1.0, baseBorderTrans)

		local mainLbl = makeLabel(
			"MainGearTitle",
			labelText,
			UDim2.new(1, -10, 1, -2),
			UDim2.fromOffset(5, 0),
			Enum.Font.GothamBlack,
			14,
			if isGold then ACCENT_GOLD_HOVER else TEXT_PRIMARY,
			Enum.TextXAlignment.Center,
			btn
		)
		mainLbl.TextScaled = true
		mainLbl.ZIndex = 7
		local mainTc = Instance.new("UITextSizeConstraint")
		mainTc.MinTextSize = 11
		mainTc.MaxTextSize = 15
		mainTc.Parent = mainLbl

		local function setHovered(hov: boolean)
			hoveredNow = hov
			btn.BackgroundColor3 = if hov then SURFACE_BUTTON_HOVER else SURFACE_BUTTON
			st.Color = if hov then ACCENT_GOLD else baseBorderCol
			st.Thickness = if hov then 1.6 else (if isGold then 1.4 else 1.0)
			st.Transparency = if hov then 0.05 else baseBorderTrans
		end
		btn.MouseEnter:Connect(function()
			setHovered(true)
		end)
		btn.MouseLeave:Connect(function()
			setHovered(false)
		end)
		btn.SelectionGained:Connect(function()
			setHovered(true)
		end)
		btn.SelectionLost:Connect(function()
			setHovered(false)
		end)

		return btn, st, mainLbl, function(): boolean
			return hoveredNow
		end
	end

	local weaponsBtn, weaponsStroke, _, weaponsHovered = buildDockBtn("WeaponsShopBtn", 1, 92, "WEAPONS", false)
	local weaponsProg = attachDockUpgradeProgress(weaponsBtn, weaponsStroke, weaponsHovered)
	weaponsBtn.Activated:Connect(function()
		openSpeedShopDirectTab(if player:GetAttribute("InCommandLobby") == true then "Booth_Weapons" else "Weapons")
	end)

	local vehiclesBtn, vehiclesStroke, _, vehiclesHovered = buildDockBtn("CarsShopBtn", 2, 92, "VEHICLES", false)
	local vehiclesProg = attachDockUpgradeProgress(vehiclesBtn, vehiclesStroke, vehiclesHovered)
	vehiclesBtn.Activated:Connect(function()
		openSpeedShopDirectTab(if player:GetAttribute("InCommandLobby") == true then "Booth_Vehicles" else "Vehicles")
	end)

	local armorBtn, armorStroke, _, armorHovered = buildDockBtn("ArmorShopBtn", 3, 78, "ARMOR", false)
	local armorProg = attachDockUpgradeProgress(armorBtn, armorStroke, armorHovered)
	armorBtn.Visible = false
	armorBtn.Activated:Connect(function()
		openSpeedShopDirectTab(if player:GetAttribute("InCommandLobby") == true then "Booth_Vests" else "Vests")
	end)

	local vipBtn, _, _, _ = buildDockBtn("VipShopBtn", 4, 64, "VIP", false)
	vipBtn.Visible = false
	vipBtn.Activated:Connect(function()
		openSpeedShopDirectTab(if player:GetAttribute("InCommandLobby") == true then "Booth_VIP" else "VIP")
	end)

	local carToggleBtn, carToggleStroke, carToggleMainLbl, _ = buildDockBtn("CarToggleBtn", 5, 76, "DRIVE", true)
	carToggleBtn.Activated:Connect(toggleCarOrFootAction)

	local mapBtn, _, _, _ = buildDockBtn("MapToggleBtn", 6, 62, "MAP", false)
	mapBtn.Activated:Connect(function()
		triggerQuickAction("Map")
	end)

	local lobbyBtn, _, _, _ = buildDockBtn("LobbyReturnBtn", 7, 72, "LOBBY", false)
	lobbyBtn.Activated:Connect(fireReturnToCommandLobby)

	return {
		bar = bar,
		barScale = barScale,
		weaponsBtn = weaponsBtn,
		weaponsProg = weaponsProg,
		vehiclesBtn = vehiclesBtn,
		vehiclesProg = vehiclesProg,
		armorBtn = armorBtn,
		armorProg = armorProg,
		vipBtn = vipBtn,
		carToggleBtn = carToggleBtn,
		carToggleStroke = carToggleStroke,
		carToggleMainLbl = carToggleMainLbl,
		mapBtn = mapBtn,
		lobbyBtn = lobbyBtn,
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
-- 5. TOP-RIGHT COMPACT RADAR (`TacticalRadar`, `124x124px` Circle, Zero Rainbow Legend)
--------------------------------------------------------------------------------
local RADAR_SIZE = 124
local RADAR_WORLD_SPAN = 620

type ShelterRadarSpec = {
	center: Vector3,
	radius: number,
}

local radarUi = (function()
	local radar = makeFrame(
		"TacticalRadar",
		UDim2.fromOffset(RADAR_SIZE, RADAR_SIZE),
		UDim2.new(1, -16, 0, 8),
		Vector2.new(1, 0),
		SURFACE_PRIMARY,
		0.08,
		gui
	)
	radar.ClipsDescendants = true
	addCorner(radar, RADAR_SIZE // 2)
	addStroke(radar, BORDER_SLATE, 1.5, 0.14)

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
		UDim2.fromOffset(74, 74),
		UDim2.fromScale(0.5, 0.5),
		Vector2.new(0.5, 0.5),
		Color3.new(0, 0, 0),
		1,
		radar
	)
	addCorner(innerRing, 37)
	addStroke(innerRing, SURFACE_TRACK, 1, 0.25)

	makeFrame(
		"CrosshairH",
		UDim2.new(1, -16, 0, 1),
		UDim2.fromScale(0.5, 0.5),
		Vector2.new(0.5, 0.5),
		SURFACE_TRACK,
		0.35,
		radar
	)
	makeFrame(
		"CrosshairV",
		UDim2.new(0, 1, 1, -16),
		UDim2.fromScale(0.5, 0.5),
		Vector2.new(0.5, 0.5),
		SURFACE_TRACK,
		0.35,
		radar
	)

	-- Subtle Safe Shelter Dome Ring when nearby
	local safeZoneRing = makeFrame(
		"SafeZoneRing",
		UDim2.fromOffset(20, 20),
		UDim2.fromScale(0.5, 0.5),
		Vector2.new(0.5, 0.5),
		ACCENT_HP,
		0.88,
		radar
	)
	safeZoneRing.ZIndex = 3
	safeZoneRing.Visible = false
	local safeZoneCorner = addCorner(safeZoneRing, 10)
	addStroke(safeZoneRing, ACCENT_HP, 1, 0.35)

	-- Center Crisp White Player Chevron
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

	local pLegL = makeFrame(
		"LegL",
		UDim2.fromOffset(2, 8),
		UDim2.new(0.5, -2, 0.5, 0),
		Vector2.new(0.5, 0.5),
		CROSSHAIR_WHITE,
		0,
		playerChevron
	)
	pLegL.Rotation = 26
	addCorner(pLegL, 1)

	local pLegR = makeFrame(
		"LegR",
		UDim2.fromOffset(2, 8),
		UDim2.new(0.5, 2, 0.5, 0),
		Vector2.new(0.5, 0.5),
		CROSSHAIR_WHITE,
		0,
		playerChevron
	)
	pLegR.Rotation = -26
	addCorner(pLegR, 1)

	local northMarker = makeLabel(
		"NorthMarker",
		"N",
		UDim2.fromOffset(12, 12),
		UDim2.fromScale(0.5, 0.08),
		Enum.Font.GothamBlack,
		8,
		TEXT_MUTED,
		Enum.TextXAlignment.Center,
		radar
	)
	northMarker.AnchorPoint = Vector2.new(0.5, 0.5)
	northMarker.ZIndex = 10

	local objectiveBlip = makeFrame(
		"ObjectiveDiamondBlip",
		UDim2.fromOffset(7, 7),
		UDim2.fromScale(0.5, 0.3),
		Vector2.new(0.5, 0.5),
		ACCENT_GOLD,
		0,
		radar
	)
	objectiveBlip.Rotation = 45
	objectiveBlip.ZIndex = 7
	addCorner(objectiveBlip, 1)

	-- High-Contrast #EF4444 Enemy Dots
	local alienBlipPool: { Frame } = {}
	for i = 1, 12 do
		local ab = makeFrame(
			"AlienThreatBlip_" .. tostring(i),
			UDim2.fromOffset(5, 5),
			UDim2.fromScale(0.5, 0.5),
			Vector2.new(0.5, 0.5),
			ACCENT_THREAT,
			0,
			radar
		)
		ab.ZIndex = 6
		ab.Visible = false
		addCorner(ab, 3)
		table.insert(alienBlipPool, ab)
	end

	-- Permanently Hidden `RadarMicroLegend` (saves vertical space, zero rainbow clutter)
	local legendStrip = makeFrame(
		"RadarMicroLegend",
		UDim2.fromOffset(0, 0),
		UDim2.new(1, -16, 0, 136),
		Vector2.new(1, 0),
		Color3.new(0, 0, 0),
		1,
		gui
	)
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
-- 5B. COMPACT TOP-LEFT TACTICAL NOTIFICATION TOAST (`236x52px` at `(14, safeTop + 62)`)
--     * Max 1 short title + 1 short line, auto-fades in 2.4s
--     * Suppresses redundant garage / repair / upright / routine spawn spam!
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
	addCorner(toastBtn, 8)
	addStroke(toastBtn, BORDER_SUBTLE, 1, 0.22)

	local toastLeftBar = makeFrame(
		"ToastAccentSpine",
		UDim2.new(0, 3, 1, -14),
		UDim2.fromOffset(0, 7),
		Vector2.zero,
		ACCENT_GOLD,
		0,
		toastBtn
	)
	addCorner(toastLeftBar, 2)

	local toastEyebrow = makeLabel(
		"ToastEyebrow",
		"MILESTONE READY",
		UDim2.new(1, -22, 0, 14),
		UDim2.fromOffset(12, 7),
		Enum.Font.GothamBold,
		10,
		ACCENT_GOLD,
		Enum.TextXAlignment.Left,
		toastBtn
	)
	toastEyebrow.TextTruncate = Enum.TextTruncate.AtEnd

	local toastTitle = makeLabel(
		"ToastHeadline",
		"CLAIM COMMANDER PRIZE",
		UDim2.new(1, -22, 0, 20),
		UDim2.fromOffset(12, 24),
		Enum.Font.GothamBlack,
		13,
		TEXT_PRIMARY,
		Enum.TextXAlignment.Left,
		toastBtn
	)
	toastTitle.TextTruncate = Enum.TextTruncate.AtEnd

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
-- External `GameplayVisualEmotePill` Suppressor (Sacred Center Aiming Zone!)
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

	local edgeX = if isGamepad then 20 else 14
	local edgeY = if isGamepad then 16 else 14

	-- Center Crosshair & Damage Arcs
	crosshairUi.host.Position = UDim2.new(0.5, 0, 0.5, -layoutCoords.halfTopInsetScaled)
	damageFeedbackUi.arcLayer.Position = UDim2.new(0.5, 0, 0.5, -layoutCoords.halfTopInsetScaled)

	-- Top-Center Combat WaveThreatBar (`408x46` normal, `448x58` Alien Mothership Raid) & RaidBossHeaderCard (`408x58` at Y = 58)
	local insideSpaceshipLayout = isPlayerInsideSpaceship()
	local activeWaveBarW = if insideSpaceshipLayout
		then math.clamp(math.floor(logicalW - 44), 360, 448)
		else WAVE_BAR_W
	local activeWaveBarH = if insideSpaceshipLayout then 58 else WAVE_BAR_H
	waveUi.bar.Size = UDim2.fromOffset(activeWaveBarW, activeWaveBarH)
	waveUi.bar.Position = UDim2.new(0.5, 0, 0, 8)
	waveUi.bossCard.Size = UDim2.fromOffset(BOSS_BAR_W, BOSS_BAR_H)
	waveUi.bossCard.Position = UDim2.new(0.5, 0, 0, 58)

	-- Permanently Hidden Clutter Elements
	vitalsUi.advisorBtn.Visible = false
	toastUi.sideStoryCard.Visible = false
	radarUi.legendStrip.Visible = false

	-- Top-Center Command Lobby Action Bar (`520x50px` max) & Squad Booth Modal / Countdown Card
	local lobbyBarW = math.clamp(math.floor(logicalW - 32), 340, 520)
	waveUi.lobbyActionBar.Size = UDim2.fromOffset(lobbyBarW, 50)
	waveUi.lobbyActionBar.Position = UDim2.new(0.5, 0, 0, 8)
	waveUi.lobbyTopRightBar.Position = UDim2.new(1, -edgeX, 0, 14)

	local squadModalW = math.clamp(math.floor(logicalW - 28), 340, SQUAD_MODAL_W)
	squadBoothUi.partyModal.Size = UDim2.fromOffset(squadModalW, SQUAD_MODAL_H)
	squadBoothUi.partyModal.Position = UDim2.new(0.5, 0, 0.5, -layoutCoords.halfTopInsetScaled)

	local squadCardW = math.clamp(math.floor(logicalW - 28), 336, SQUAD_CARD_W)
	squadBoothUi.countdownCard.Size = UDim2.fromOffset(squadCardW, SQUAD_CARD_H)
	squadBoothUi.countdownCard.Position = UDim2.new(0.5, 0, 0, 10)

	if (logicalW * 0.5 - lobbyBarW * 0.5) >= 210 then
		waveUi.lobbyWalletPill.Position = UDim2.fromOffset(14, 14)
	else
		waveUi.lobbyWalletPill.Position = UDim2.fromOffset(14, 66)
	end

	-- Top-Right Compact Radar (`124x124px`)
	radarUi.radar.Position = UDim2.new(1, -edgeX, 0, 8)

	-- Touch Combat Utility Pills (`REWARDS` & `MENU`): beside radar at top-right (or below radar on compact phones so Top-Left stays dedicated to Vitals!)
	if (logicalW * 0.5 - (WAVE_BAR_W * 0.5)) >= (edgeX + RADAR_SIZE + 160) then
		waveUi.combatTouchUtilityBar.AnchorPoint = Vector2.new(1, 0)
		waveUi.combatTouchUtilityBar.Position = UDim2.new(1, -(edgeX + RADAR_SIZE + 10), 0, 10)
	else
		waveUi.combatTouchUtilityBar.AnchorPoint = Vector2.new(1, 0)
		waveUi.combatTouchUtilityBar.Position = UDim2.new(1, -edgeX, 0, RADAR_SIZE + 14)
	end

	-- Top-Left Compact Notification Toast (`236x52px`)
	toastUi.toastBtn.Size = UDim2.fromOffset(236, 52)
	toastUi.toastBtn.AnchorPoint = Vector2.zero
	toastUi.toastBtn.Position = if isTouch then UDim2.fromOffset(14, 166) else UDim2.fromOffset(14, 62)

	-- Bottom-Center Sleek Command Dock (`QuickGearBar`)
	quickGearUi.bar.AnchorPoint = Vector2.new(0.5, 1)
	quickGearUi.bar.Position = UDim2.new(0.5, 0, 1, -12)
	quickGearUi.barScale.Scale = if logicalW < 820 then math.clamp((logicalW - 250) / 430, 0.72, 1.0) else 1.0

	-- Sleek Vitals Card (`216x84px`) & Active Gear / Speedometer Pill (`208x58px`):
	-- On Touch (Tablet & Phone), anchor at Top-Left so Bottom-Left is 100% unobstructed for Roblox's native Left Walking & Driving Thumbstick!
	vitalsUi.card.Size = UDim2.fromOffset(VITALS_W, VITALS_H)
	loadoutDriveUi.card.Size = UDim2.fromOffset(LOADOUT_W, LOADOUT_H)
	if isTouch then
		vitalsUi.card.AnchorPoint = Vector2.zero
		vitalsUi.card.Position = UDim2.fromOffset(14, 10)
		loadoutDriveUi.card.AnchorPoint = Vector2.zero
		loadoutDriveUi.card.Position = UDim2.fromOffset(14, 100)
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
-- State Sync: WaveThreatBar, TacticalVitalsCard & TacticalLoadoutOrDriveCard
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

	local defaultGoal = if mStep == 1 then 6 else 1
	local mGoal = math.max(
		1,
		math.floor(
			tonumber(
				player:GetAttribute("Step1Goal")
					or player:GetAttribute("MissionGoal")
					or player:GetAttribute("ActiveMissionGoal")
			) or defaultGoal
		)
	)
	local mProg = math.clamp(
		math.floor(tonumber(player:GetAttribute("MissionProgress") or player:GetAttribute("ActiveMissionProgress")) or 0),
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

local function refreshHUDStats()
	local currentCash = readCashValue()
	local currentCores = readAlienCores()

	if tracker.lastCash >= 0 and currentCash > tracker.lastCash then
		vitalsUi.cashScale.Scale = 1.08
		TweenService:Create(vitalsUi.cashScale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Scale = 1.0,
		}):Play()
	end
	tracker.lastCash = currentCash
	tracker.lastCores = currentCores

	-- 1. Vitals & Lobby Wallet: Cash, Cores, Shield, Compact LV.N & Unclaimed Badges
	local formattedCash = formatCompactMoney(currentCash)
	local formattedCores = formatNumber(currentCores) .. " CORES"
	vitalsUi.cashLabel.Text = formattedCash
	vitalsUi.coresLabel.Text = formattedCores
	waveUi.lobbyCashLbl.Text = formattedCash
	waveUi.lobbyCoresLbl.Text = formattedCores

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
	local unclaimedCount = math.max(0, math.floor(tonumber(player:GetAttribute("UnclaimedMilestoneCount")) or 0))
	vitalsUi.levelTagBtn.Text = string.format("LV.%d", cmdrLevel)
	vitalsUi.levelTagBtn.TextColor3 = if unclaimedCount > 0 then ACCENT_GOLD else TEXT_MUTED

	waveUi.lobbyPrizesBadge.Visible = (unclaimedCount > 0)
	waveUi.touchRewardsBadge.Visible = (unclaimedCount > 0)
	if unclaimedCount > 0 then
		local countTxt = tostring(unclaimedCount)
		waveUi.lobbyPrizesBadgeLbl.Text = countTxt
		waveUi.touchRewardsBadgeLbl.Text = countTxt
	end

	-- Background Next-Vehicle & Gear Unlock Progress + Perimeter Dock Ready Pulse Sync (Zero Crosshair Clutter!)
	local nextSpec = getNextGoalSpec()
	local carAffordable = if nextSpec then nextSpec.affordable else false
	tracker.canAffordNextCar = carAffordable
	if player:GetAttribute("WODCanAffordNextCarHUD") ~= carAffordable then
		player:SetAttribute("WODCanAffordNextCarHUD", carAffordable)
	end
	if nextSpec and player:GetAttribute("WODNextCarTargetId") ~= nextSpec.id then
		player:SetAttribute("WODNextCarTargetId", nextSpec.id)
	end

	local wepReady, wepRatio = evaluateWeaponUnlockOrUpgradeProgress(currentCash, currentCores)
	local vehReady, vehRatio = evaluateVehicleUnlockOrUpgradeProgress(currentCash, currentCores, nextSpec)
	local armReady, armRatio = evaluateArmorUnlockOrUpgradeProgress(currentCash, currentCores)
	tracker.weaponUnlockReady = wepReady
	tracker.vehicleUnlockReady = vehReady
	tracker.armorUnlockReady = armReady

	local function applyDockProgressVisual(prog: any, ready: boolean, ratio: number)
		local clamped = if ready then 1.0 else math.clamp(ratio, 0.0, 0.96)
		prog.track.Visible = (clamped > 0.02) or ready
		prog.fill.Size = UDim2.fromScale(clamped, 1)
		prog.fill.BackgroundColor3 = if ready then EMERALD_CTA else ACCENT_GOLD
		prog.readyPip.Visible = ready
		if not ready and not prog.isHovered() then
			prog.stroke.Color = BORDER_DOCK_BTN
			prog.stroke.Thickness = 1.0
			prog.stroke.Transparency = 0.18
			prog.readyPipScale.Scale = 1.0
		end
	end
	applyDockProgressVisual(quickGearUi.weaponsProg, wepReady, wepRatio)
	applyDockProgressVisual(quickGearUi.vehiclesProg, vehReady, vehRatio)
	applyDockProgressVisual(quickGearUi.armorProg, armReady, armRatio)

	local anyReadyNow = wepReady or vehReady or armReady
	if anyReadyNow and not tracker.prevAnyUnlockReady and tracker.missionTrackerArmed and not isAnyModalOrMenuOpen() then
		playUiChime(1.22, 0.20)
	end
	tracker.prevAnyUnlockReady = anyReadyNow

	-- 2. Compact Loadout Pill (`208x58px`)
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
	loadoutDriveUi.viewModeChip.TextColor3 = TEXT_PRIMARY
	loadoutDriveUi.viewModeChipStroke.Color = if isThird then ACCENT_GOLD else BORDER_SLATE

	local inCommandLobbyNow = (player:GetAttribute("InCommandLobby") == true)
	local insideSpaceshipNow = (not inCommandLobbyNow) and isPlayerInsideSpaceship()
	local spaceshipStage = string.upper(
		sanitizeAscii(tostring(player:GetAttribute("SpaceshipStage") or player:GetAttribute("SpaceshipEscapeStage") or ""))
	)
	local seatedNow = isCharacterSeatedInVehicle()

	-- 2B. Bottom-Center Floating Dock (`QuickGearBar`)
	-- Hide vehicle-summon / vehicle-garage buttons while `InsideAlienSpaceship == true`, keeping weapons active!
	quickGearUi.weaponsBtn.Visible = true
	quickGearUi.vehiclesBtn.Visible = not insideSpaceshipNow
	quickGearUi.armorBtn.Visible = inCommandLobbyNow
	quickGearUi.vipBtn.Visible = inCommandLobbyNow
	quickGearUi.carToggleBtn.Visible = (not inCommandLobbyNow) and (not insideSpaceshipNow)
	quickGearUi.mapBtn.Visible = (not inCommandLobbyNow) and (not insideSpaceshipNow)
	quickGearUi.lobbyBtn.Visible = not inCommandLobbyNow

	quickGearUi.carToggleMainLbl.Text = if seatedNow then "EXIT" else "DRIVE"
	quickGearUi.carToggleStroke.Color = ACCENT_GOLD

	-- 3. Top-Center `WaveThreatBar` (`376x46px` combat / `444x58px` Mothership Escape) + `RaidBossHeaderCard` (`376x58px`)
	local mNum, mTotal, mStep, mProg, mGoal, colorMode = readMissionState()
	tracker.activeStepNumber = mStep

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

	local waveIdx = math.clamp(mNum, 1, math.max(1, mTotal))
	local insideShelter = (player:GetAttribute("InsideSafeShelter") == true)
	local missionVerb = string.upper(sanitizeAscii(tostring(player:GetAttribute("MissionVerb") or "")))
	local liveStepLabel = string.upper(sanitizeAscii(tostring(player:GetAttribute("MissionStepLabel") or "")))
	local isBossStep = (not insideSpaceshipNow) and (colorMode == "BOSS" or mStep == 2)
	local isShelterStep = (not insideSpaceshipNow) and (not isBossStep) and (mStep == 3 or missionVerb == "SHELTER")

	if insideSpaceshipNow then
		local cam = Workspace.CurrentCamera
		local scale = math.max(0.66, uiScale.Scale)
		local logicalW = if cam and cam.ViewportSize.X > 0 then (cam.ViewportSize.X / scale) else 1280
		local escW = math.clamp(math.floor(logicalW - 44), 360, 448)
		waveUi.bar.Size = UDim2.fromOffset(escW, 58)
		waveUi.barStroke.Thickness = 1.6
		waveUi.barStroke.Transparency = 0.06
		waveUi.bossCard.Visible = false

		waveUi.waveBadge.Size = UDim2.fromOffset(82, 21)
		waveUi.waveBadge.Position = UDim2.fromOffset(8, 6)
		waveUi.statusLabel.Position = UDim2.fromOffset(96, 5)
		waveUi.statusLabel.Font = Enum.Font.GothamBlack
		waveUi.statusLabel.TextScaled = true
		waveUi.counterLabel.Size = UDim2.fromOffset(60, 22)
		waveUi.counterLabel.Position = UDim2.new(1, -10, 0, 5)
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
			-- "CORRIDOR" or default stage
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
		waveUi.barStroke.Thickness = 1.0
		waveUi.barStroke.Transparency = 0.22
		waveUi.waveBadge.Size = UDim2.fromOffset(76, 28)
		waveUi.waveBadge.Position = UDim2.fromOffset(8, 6)
		waveUi.waveBadge.BackgroundColor3 = ACCENT_GOLD
		waveUi.waveBadgeLabel.Text = string.format("WAVE %d", waveIdx)
		waveUi.waveBadgeLabel.TextColor3 = DARK_INK
		waveUi.statusLabel.Size = UDim2.new(1, -174, 0, 28)
		waveUi.statusLabel.Position = UDim2.fromOffset(92, 6)
		waveUi.statusLabel.Font = Enum.Font.GothamBold
		waveUi.statusLabel.TextScaled = true
		waveUi.counterLabel.Size = UDim2.fromOffset(72, 28)
		waveUi.counterLabel.Position = UDim2.new(1, -10, 0, 6)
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
			waveUi.bossPhaseLabel.TextColor3 = ACCENT_GOLD
			waveUi.bossShieldFill.Size = UDim2.fromScale(1, 1)
		else
			if isOverheated then
				waveUi.bossPhaseLabel.Text = "CORE EXPOSED"
				waveUi.bossPhaseLabel.TextColor3 = ACCENT_GOLD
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
		waveUi.waveBadge.BackgroundColor3 = ESCAPE_EMERALD
		waveUi.waveBadgeLabel.Text = if insideShelter then "SAFE" else "SHELTER"
		waveUi.waveBadgeLabel.TextColor3 = DARK_INK
		waveUi.statusLabel.Text = if insideShelter
			then "SECTOR CLEAR"
			elseif liveStepLabel ~= "" then liveStepLabel
			else "REACH SHELTER"
		waveUi.statusLabel.TextColor3 = TEXT_PRIMARY
		waveUi.progressFill.BackgroundColor3 = ESCAPE_EMERALD
		waveUi.progressFill.Size = UDim2.fromScale(1, 1)
		waveUi.counterLabel.Text = "CLEAR"
	else
		waveUi.bossCard.Visible = false
		local actionBadge = ""
		local badgeBg = ACCENT_GOLD
		local badgeInk = DARK_INK

		if
			missionVerb == "TALK"
			or string.find(liveStepLabel, "TALK", 1, true) ~= nil
			or string.find(liveStepLabel, "SPEAK", 1, true) ~= nil
			or string.find(liveStepLabel, "MEET", 1, true) ~= nil
		then
			actionBadge = "TALK"
			badgeBg = ESCAPE_EMERALD_BRIGHT
			badgeInk = DARK_INK
		elseif
			missionVerb == "FIRE"
			or string.find(liveStepLabel, "FIRE", 1, true) ~= nil
			or string.find(liveStepLabel, "FLAME", 1, true) ~= nil
			or string.find(liveStepLabel, "EXTINGUISH", 1, true) ~= nil
		then
			actionBadge = "FIRE"
			badgeBg = Color3.fromRGB(251, 146, 60)
			badgeInk = DARK_INK
		elseif
			missionVerb == "POLICE"
			or string.find(liveStepLabel, "POLICE", 1, true) ~= nil
			or string.find(liveStepLabel, "BARRICADE", 1, true) ~= nil
			or string.find(liveStepLabel, "OFFICER", 1, true) ~= nil
		then
			actionBadge = "POLICE"
			badgeBg = ACCENT_SHIELD
			badgeInk = DARK_INK
		elseif
			missionVerb == "RESCUE"
			or missionVerb == "BABY"
			or missionVerb == "BABIES"
			or missionVerb == "CAT"
			or missionVerb == "CATS"
			or string.find(liveStepLabel, "RESCUE", 1, true) ~= nil
			or string.find(liveStepLabel, "BABY", 1, true) ~= nil
			or string.find(liveStepLabel, "BABIES", 1, true) ~= nil
			or string.find(liveStepLabel, "CAT", 1, true) ~= nil
			or string.find(liveStepLabel, "SAVE", 1, true) ~= nil
			or string.find(liveStepLabel, "SURVIVOR", 1, true) ~= nil
			or string.find(liveStepLabel, "CITIZEN", 1, true) ~= nil
		then
			actionBadge = "RESCUE"
			badgeBg = ESCAPE_EMERALD_BRIGHT
			badgeInk = DARK_INK
		elseif
			missionVerb == "ACTIVATE"
			or missionVerb == "DEVICE"
			or string.find(liveStepLabel, "ACTIVATE", 1, true) ~= nil
			or string.find(liveStepLabel, "POWER UP", 1, true) ~= nil
			or string.find(liveStepLabel, "PYLON", 1, true) ~= nil
			or string.find(liveStepLabel, "RELAY", 1, true) ~= nil
			or string.find(liveStepLabel, "TERMINAL", 1, true) ~= nil
			or string.find(liveStepLabel, "GENERATOR", 1, true) ~= nil
		then
			actionBadge = "ACTIVATE"
			badgeBg = Color3.fromRGB(56, 189, 248)
			badgeInk = DARK_INK
		elseif
			missionVerb == "COLLECT"
			or string.find(liveStepLabel, "COLLECT", 1, true) ~= nil
			or string.find(liveStepLabel, "GATHER", 1, true) ~= nil
			or string.find(liveStepLabel, "SAMPLE", 1, true) ~= nil
			or string.find(liveStepLabel, "CACHE", 1, true) ~= nil
		then
			actionBadge = "COLLECT"
			badgeBg = ACCENT_GOLD
			badgeInk = DARK_INK
		elseif
			missionVerb == "RAID"
			or string.find(liveStepLabel, "SPACECRAFT", 1, true) ~= nil
			or string.find(liveStepLabel, "MOTHERSHIP", 1, true) ~= nil
			or string.find(liveStepLabel, "SHIP RAID", 1, true) ~= nil
		then
			actionBadge = "RAID"
			badgeBg = ESCAPE_PURPLE
			badgeInk = TEXT_PRIMARY
		elseif missionVerb == "FIGHT" or missionVerb == "DEFEND" or missionVerb == "HUNT" then
			actionBadge = "FIGHT"
			badgeBg = ACCENT_GOLD
			badgeInk = DARK_INK
		else
			actionBadge = string.format("WAVE %d", waveIdx)
			badgeBg = ACCENT_GOLD
			badgeInk = DARK_INK
		end

		waveUi.waveBadge.BackgroundColor3 = badgeBg
		waveUi.waveBadgeLabel.Text = actionBadge
		waveUi.waveBadgeLabel.TextColor3 = badgeInk

		waveUi.statusLabel.Text = if liveStepLabel ~= ""
			then liveStepLabel
			elseif insideShelter then "SAFE SHELTER"
			elseif waveIdx == 1 then "RECON PATROL"
			else "DEFEND SECTOR"
		waveUi.statusLabel.TextColor3 = TEXT_PRIMARY
		waveUi.progressFill.BackgroundColor3 = badgeBg

		local progRatio = math.clamp(mProg / math.max(1, mGoal), 0, 1)
		waveUi.progressFill.Size = UDim2.fromScale(math.max(0.04, progRatio), 1)
		waveUi.counterLabel.Text = string.format("%d / %d", mProg, mGoal)
	end
	end

	-- 3B. Lobby Mode vs Combat Mode Visibility + Squad Booth Party Modal & Live Countdown Card
	local modalOpen = isAnyModalOrMenuOpen()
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
			if squadBoothId >= 1 and not modalOpen then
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
						squadBoothUi.countdownCardStroke.Color = ACCENT_GOLD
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
							squadBoothUi.countdownCardStroke.Color = EMERALD_CTA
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
							squadBoothUi.countdownCardStroke.Color = ACCENT_GOLD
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
				waveUi.lobbyActionText.Text = "CHOOSE GEAR  //  STEP IN SQUAD POD"
				waveUi.lobbyPlayNowBtn.Text = "DEPLOY"
			end
		else
			squadBoothUi.isFinalThreePulse = false
			squadBoothUi.lastChimedSecond = -1
		end

		squadBoothUi.modalScrim.Visible = showPhaseAModal
		squadBoothUi.partyModal.Visible = showPhaseAModal
		squadBoothUi.countdownCard.Visible = showPhaseBCard
		setSquadBoothModalLock(showPhaseAModal)

		if showPhaseBCard and inCommandLobbyNow and not modalOpen then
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

		waveUi.lobbyActionBar.Visible = inCommandLobbyNow and (squadBoothId == 0)
		waveUi.lobbyTopRightBar.Visible = inCommandLobbyNow
		waveUi.lobbyWalletPill.Visible = inCommandLobbyNow

		waveUi.bar.Visible = not inCommandLobbyNow
		waveUi.bossCard.Visible = (not inCommandLobbyNow) and isBossStep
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

	local showCombatCenter = (not modalOpen) and (not inCommandLobbyNow)
	crosshairUi.host.Visible = showCombatCenter
	if not showCombatCenter then
		crosshairUi.hitmarkerContainer.Visible = false
	end
	damageFeedbackUi.arcLayer.Visible = showCombatCenter
	gui.Enabled = not modalOpen
end
refreshHUDStatsRef = refreshHUDStats

-- Zero-Latency (0ms) Client-Predicted Sky Command Lobby Booth & 5-Booth Dynamic Shop Pad Sensor Loop
do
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

		-- 1) Instant Walk-Up 5-Booth Sky Lobby Shop Pad Prediction (5.35 trigger matching BoothFloorSteelOuterRing, 6.60 release hysteresis)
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
					-- Allow 1-frame instant switch if player steps directly onto a different closer shop ring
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

		-- 2) Instant 0ms Squad Deploy Booth Prediction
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
end

player.AttributeChanged:Connect(function(attrName: string)
	if attrName == "UIModalOpen" then
		return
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

-- Remote Listeners (Zero Floating Center Banner Spam!)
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
-- Keyboard Shortcuts (`[1/2/3]` Swap, `[T]` View, `[J]` Rewards, `[N]`, `[R]`, `[G]`)
--------------------------------------------------------------------------------
local lastCameraModeChangedAt = 0.0
player:GetAttributeChangedSignal("OnFootCameraMode"):Connect(function()
	lastCameraModeChangedAt = os.clock()
end)

UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if UserInputService:GetFocusedTextBox() then
		return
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
-- RenderStepped: Dynamic Reticle, Hitmarker, Vitals HP, Loadout/Drive Swap & Radar
--------------------------------------------------------------------------------
local animClock = 0.0
local crosshairRayAccum = 0.0
local cachedRayOnTarget = false
local crosshairRayParams = RaycastParams.new()
crosshairRayParams.FilterType = Enum.RaycastFilterType.Exclude
crosshairRayParams.IgnoreWater = true

local function syncHudEnabledImmediate()
	local shouldEnable = not isAnyModalOrMenuOpen()
	local inLobby = (player:GetAttribute("InCommandLobby") == true)
	local showCombatCenter = shouldEnable and (not inLobby)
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
	local modalOpenNow = isAnyModalOrMenuOpen()
	if gui.Enabled ~= (not modalOpenNow) then
		gui.Enabled = not modalOpenNow
	end
	if modalOpenNow then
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

	-- Crisp Perimeter Dock Next-Unlock / Upgrade Ready Pulse (Runs in Lobby & Combat; 0 Crosshair Clutter!)
	local dockReadyPulse = (math.sin(animClock * 5.2) + 1.0) * 0.5
	local function stepDockReadyPulse(prog: any, isReady: boolean, btnVisible: boolean)
		if isReady and btnVisible then
			prog.readyPipScale.Scale = 0.96 + dockReadyPulse * 0.22
			if not prog.isHovered() then
				prog.stroke.Color = BORDER_DOCK_BTN:Lerp(EMERALD_CTA, 0.45 + dockReadyPulse * 0.50)
				prog.stroke.Thickness = 1.4
				prog.stroke.Transparency = 0.06
			end
		end
	end
	stepDockReadyPulse(quickGearUi.weaponsProg, tracker.weaponUnlockReady, quickGearUi.weaponsBtn.Visible)
	stepDockReadyPulse(quickGearUi.vehiclesProg, tracker.vehicleUnlockReady, quickGearUi.vehiclesBtn.Visible)
	stepDockReadyPulse(quickGearUi.armorProg, tracker.armorUnlockReady, quickGearUi.armorBtn.Visible)

	if vitalsUi.advisorBtn.Visible then
		vitalsUi.advisorBtn.Visible = false
	end

	if inLobbyNow then
		if squadBoothUi.holdingModalLock and player:GetAttribute("UIModalOpen") ~= true then
			player:SetAttribute("UIModalOpen", true)
		end
		if squadBoothUi.countdownCard.Visible and squadBoothUi.isFinalThreePulse then
			local pulse = (math.sin(animClock * 9.0) + 1.0) * 0.5
			local pulsedEmerald = EMERALD_CTA:Lerp(EMERALD_CTA_HOVER, pulse)
			squadBoothUi.countdownCardStroke.Color = pulsedEmerald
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
		quickGearUi.carToggleMainLbl.Text = if inVehicle then "EXIT" else "DRIVE"
	end

	-- 1. Live Character HP Bar in TacticalVitalsCard (`#10B981` ACCENT_HP fill)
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

	-- 2. Razor-Sharp Tactical Reticle (`10px` open center gap idle, `7px` ADS; hidden when driving a vehicle without an active roof turret!)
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

	-- Throttled 20 Hz Center-Ray Alien Target Check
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

	-- Update Snappy 0.14s X-Hitmarker Decay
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

	-- 3. RaidBossHeaderCard Trailing Damage Bars + Critical City Integrity Border Pulse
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

		-- Legacy corridor progress fallback ONLY when tiered raid objective counts are not active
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
		waveUi.barStroke.Color = BORDER_SUBTLE:Lerp(ACCENT_THREAT, critPulse * 0.70)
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
			loadoutDriveUi.dashPipFill.BackgroundTransparency = if dashReady then 0.72 else 0.86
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

	-- 5. Top-Right Compact Circular TacticalRadar (`124x124px`, Crisp White Chevron & #EF4444 Enemy Dots)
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

		-- Nearest Safe Shelter Ring (subtle, only when outdoors in Leo's City within radar range)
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

		-- Active Objective Marker (#F59E0B gold diamond, #EF4444 on Boss, or Emerald Escape Pod inside Mothership!)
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
					else ACCENT_GOLD
			else
				radarUi.objectiveBlip.Visible = false
			end
		end

		-- 10 Hz Distance-Sorted High-Contrast #EF4444 Enemy Dots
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

--!strict
--[[
	CameraAndFXController.client.luau
	World of Destruction (Roblox)

	Single-Owner Dynamic Camera, FOV, Zero-Latency Impact Foley, 3D Popups & Magnetized Gold Coins:
	  1. SOLE Owner of `cam.FieldOfView`:
	     - Vehicle seated: mode base (`Chase = 70`, `Wide = 78`, `Hood = 72`) + speed surge + `IsBoosting` surge (+12),
	       or 0.15s Tier-3+ kill-cam FOV punch (58).
	     - Start Screen (`HomeMenuActive`): wide `76` FOV framing the Cyan HQ Safe Shelter Dome, flanking 3D Armory
	       Booths, Armed Defender & Turret Car, invading Aliens ahead, and the Colossal Sky Alien Mothership.
	     - On foot: smooth walk (`70`) <-> sprint (`76` when `IsSprinting == true` while moving) -- NEVER misclassifying
	       on-foot sprinting/dodging (`speedMph > 8`) as driving!
	  2. Explicit `cam.CameraType = Enum.CameraType.Scriptable` When Driving / HomeMenu:
	     - Cleanly restores `Enum.CameraType.Custom` on foot.
	     - Single `BindToRenderStep` pass (`Enum.RenderPriority.Camera.Value + 1`), running `runCameraAntiOcclusionPass()`
	       ONLY ONCE per frame and NEVER fading the player's own `vehicleModel`!
	     - Smoothly follows ramp pitch inclination, supports mouse right-drag / gamepad `Thumbstick2` orbit look-around
	       with auto-recenter, and supports `[C]` cycling `Chase` -> `Wide Action` -> `Hood` camera modes!
	  3. Zero-Latency Predicted Impact Hook & Punchy `WODClientSFXGroup` Audio:
	     - Listens to `SoundService.WODClientPredictedImpact` (`BindableEvent` from `DestructionSmashClient`) to trigger
	       instant frame-0 crunch audio (`Volume = 0.42..0.52`) + frame-0 camera trauma, deduplicating when
	       `DestructionOccurred` confirms cash/coins from the server.
	     - Displays crisp 3D `+$` floating popups even for first-session players (once past tutorial step 0).
]]

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local gamepadServiceInst: any = (function()
	local ok, svc = pcall(function()
		return game:GetService("GamepadService")
	end)
	return if ok then svc else nil
end)()

local function isGamepadCursorEnabled(): boolean
	if not gamepadServiceInst then
		return false
	end
	local ok, enabled = pcall(function()
		return gamepadServiceInst.GamepadCursorEnabled
	end)
	return ok and enabled == true
end

local function isLobbyOrMenuSilenceActive(): boolean
	return player:GetAttribute("InCommandLobby") == true
		or player:GetAttribute("HomeMenuActive") == true
		or player:GetAttribute("StoryCutscenePlaying") == true
end

--------------------------------------------------------------------------------
-- 1. SCREEN VIGNETTE FOR POLICE PURSUIT, IMPACTS & CAMERA MODE TOAST
--------------------------------------------------------------------------------
do
	local existingFxGui = playerGui:FindFirstChild("WorldOfDestructionFXGui")
	if existingFxGui then
		existingFxGui:Destroy()
	end
end

local fxGui = Instance.new("ScreenGui")
fxGui.Name = "WorldOfDestructionFXGui"
fxGui.IgnoreGuiInset = true
fxGui.ResetOnSpawn = false
fxGui.DisplayOrder = -5
fxGui.Parent = playerGui

local vignetteStroke = Instance.new("UIStroke")
do
	local vignetteFrame = Instance.new("Frame")
	vignetteFrame.Name = "PursuitVignette"
	vignetteFrame.Size = UDim2.fromScale(1, 1)
	vignetteFrame.BackgroundTransparency = 1
	vignetteFrame.BorderSizePixel = 0
	vignetteFrame.Parent = fxGui

	vignetteStroke.Thickness = 26
	vignetteStroke.Color = Color3.fromRGB(255, 45, 45)
	vignetteStroke.Transparency = 1
	vignetteStroke.Parent = vignetteFrame
end

local impactFlash = Instance.new("Frame")
impactFlash.Name = "ImpactFlash"
impactFlash.Size = UDim2.fromScale(1, 1)
impactFlash.BackgroundColor3 = Color3.fromRGB(255, 205, 130)
impactFlash.BackgroundTransparency = 1
impactFlash.BorderSizePixel = 0
impactFlash.Parent = fxGui

local camToast = Instance.new("TextLabel")
camToast.Name = "CameraModeToast"
camToast.Size = UDim2.fromOffset(210, 30)
camToast.Position = UDim2.new(0.5, 0, 1, -94)
camToast.AnchorPoint = Vector2.new(0.5, 1)
camToast.BackgroundColor3 = Color3.fromRGB(12, 18, 30)
camToast.BackgroundTransparency = 1
camToast.BorderSizePixel = 0
camToast.Font = Enum.Font.GothamBlack
camToast.TextSize = 12
camToast.TextColor3 = Color3.fromRGB(145, 225, 255)
camToast.TextTransparency = 1
camToast.TextStrokeTransparency = 1
camToast.Text = ""
camToast.Parent = fxGui
do
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 8)
	c.Parent = camToast
end

local camToastToken = 0
local function showCameraModeToast(labelText: string)
	camToastToken += 1
	local myToken = camToastToken
	camToast.Text = labelText
	camToast.BackgroundTransparency = 0.14
	camToast.TextTransparency = 0
	camToast.TextStrokeTransparency = 0.4
	task.delay(1.4, function()
		if camToastToken == myToken then
			TweenService:Create(camToast, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				BackgroundTransparency = 1,
				TextTransparency = 1,
				TextStrokeTransparency = 1,
			}):Play()
		end
	end)
end

--------------------------------------------------------------------------------
-- 1B. SOFT MODAL BLUR (`Lighting.WODHangarModalBlur`) & 3D HANGAR SHOWCASE STATE
--------------------------------------------------------------------------------
local HangarCtrl = (function()
	local Lighting = game:GetService("Lighting")
	local sharedFolder = ReplicatedStorage:WaitForChild("Shared")
	local GameConfig = require(sharedFolder:WaitForChild("GameConfig"))
	local VehicleCatalog = require(sharedFolder:WaitForChild("VehicleCatalog"))

	local existingBlur = Lighting:FindFirstChild("WODHangarModalBlur")
	local modalBlur: BlurEffect
	if existingBlur and existingBlur:IsA("BlurEffect") then
		modalBlur = existingBlur
	else
		if existingBlur then
			existingBlur:Destroy()
		end
		local b = Instance.new("BlurEffect")
		b.Name = "WODHangarModalBlur"
		b.Size = 0
		b.Enabled = false
		b.Parent = Lighting
		modalBlur = b
	end

	local existingRef = Workspace:FindFirstChild("ClientHangarDisplayVehicleRef")
	local displayRef: ObjectValue
	if existingRef and existingRef:IsA("ObjectValue") then
		displayRef = existingRef
	else
		if existingRef then
			existingRef:Destroy()
		end
		local ov = Instance.new("ObjectValue")
		ov.Name = "ClientHangarDisplayVehicleRef"
		ov.Parent = Workspace
		displayRef = ov
	end

	local DEFAULT_STAGE_CF = CFrame.new(160.0, 320.465, 440.0) * CFrame.Angles(0, math.rad(128), 0)
	local ORBIT_MAX_RAD = math.rad(35)
	local hiddenPeerParts: { [BasePart]: boolean } = {}

	local ctrl = {
		ModalBlur = modalBlur,
		CurrentBlurSize = 0.0,
		OrbitMaxRad = ORBIT_MAX_RAD,
		OrbitYaw = 0.0,
		SmoothOrbitYaw = 0.0,
		VehicleModel = nil :: Model?,
		VehicleSig = "",
		VehicleSize = Vector3.new(7.2, 4.6, 14.8),
		VehicleHalfW = 3.6,
		VehicleCenterPos = DEFAULT_STAGE_CF.Position + Vector3.new(0, 2.4, 0),
		WasActive = false,
		SavedPlazaCF = CFrame.lookAt(Vector3.new(0.0, 323.55, 480.0), Vector3.new(0.0, 323.55, 380.5)),
	}

	function ctrl.IsActive(): boolean
		return (player:GetAttribute("InCommandLobby") == true)
			and (player:GetAttribute("HangarWalkMode") ~= true)
			and (player:GetAttribute("StoryCutscenePlaying") ~= true)
			and (player:GetAttribute("WODIntroCamActive") ~= true)
	end

	function ctrl.IsOrbitAllowed(): boolean
		return ctrl.IsActive()
			and tostring(player:GetAttribute("ActiveModal") or "") == ""
			and player:GetAttribute("DailyRewardsModalOpen") ~= true
			and player:GetAttribute("FreeGiftModalOpen") ~= true
			and UserInputService:GetFocusedTextBox() == nil
			and not GuiService.MenuIsOpen
	end

	function ctrl.AddOrbitDelta(deltaRad: number)
		ctrl.OrbitYaw = math.clamp(ctrl.OrbitYaw + deltaRad, -ORBIT_MAX_RAD, ORBIT_MAX_RAD)
	end

	function ctrl.StepModalBlur(dt: number)
		local activeModalName = tostring(player:GetAttribute("ActiveModal") or "")
		local anyModalOpen = (activeModalName ~= "")
			or (player:GetAttribute("DailyRewardsModalOpen") == true)
			or (player:GetAttribute("FreeGiftModalOpen") == true)
		local wantBlur = anyModalOpen and (player:GetAttribute("StoryCutscenePlaying") ~= true)
		local targetBlur = if wantBlur then 14.0 else 0.0
		ctrl.CurrentBlurSize += (targetBlur - ctrl.CurrentBlurSize) * (1.0 - math.exp(-14.0 * dt))
		if math.abs(ctrl.CurrentBlurSize - targetBlur) < 0.04 then
			ctrl.CurrentBlurSize = targetBlur
		end
		if modalBlur.Size ~= ctrl.CurrentBlurSize then
			modalBlur.Size = ctrl.CurrentBlurSize
		end
		local enableBlur = ctrl.CurrentBlurSize > 0.05
		if modalBlur.Enabled ~= enableBlur then
			modalBlur.Enabled = enableBlur
		end
	end

	function ctrl.ResolveStage(): (Instance, CFrame)
		local leoLobby = Workspace:FindFirstChild("LeoCityCommandLobby")
		local stageInst: Instance? = if leoLobby then leoLobby:FindFirstChild("HangarShowcaseStage") else nil
		local rawCF: any = nil
		if leoLobby then
			rawCF = leoLobby:GetAttribute("HangarStageCFrame")
		end
		if typeof(rawCF) ~= "CFrame" and stageInst then
			rawCF = stageInst:GetAttribute("HangarStageCFrame")
		end
		if typeof(rawCF) ~= "CFrame" then
			rawCF = Workspace:GetAttribute("HangarStageCFrame")
		end
		local resolvedCF = if typeof(rawCF) == "CFrame" then rawCF else DEFAULT_STAGE_CF
		local parentContainer: Instance = stageInst or (Workspace.CurrentCamera :: any) or Workspace
		return parentContainer, resolvedCF
	end

	local function resolvePaintOptions(rawPaint: any): (Color3?, number?)
		if typeof(rawPaint) == "Color3" then
			return rawPaint, nil
		elseif type(rawPaint) == "number" then
			local idx = math.clamp(math.floor(rawPaint), 1, 16)
			local opt = if type(GameConfig.GetPaint) == "function" then GameConfig.GetPaint(idx) else nil
			local col = if type(opt) == "table" and typeof(opt.Color) == "Color3"
				then opt.Color
				else VehicleCatalog.GetPaintColor(idx)
			return col, idx
		elseif type(rawPaint) == "string" and rawPaint ~= "" then
			local asNum = tonumber(rawPaint)
			if asNum and asNum >= 1 then
				local idx = math.clamp(math.floor(asNum), 1, 16)
				local opt = if type(GameConfig.GetPaint) == "function" then GameConfig.GetPaint(idx) else nil
				local col = if type(opt) == "table" and typeof(opt.Color) == "Color3"
					then opt.Color
					else VehicleCatalog.GetPaintColor(idx)
				return col, idx
			end
			if string.lower(rawPaint) ~= "factory" and string.lower(rawPaint) ~= "default" then
				local opt = if type(GameConfig.GetPaint) == "function" then GameConfig.GetPaint(rawPaint) else nil
				if type(opt) == "table" and typeof(opt.Color) == "Color3" then
					return opt.Color, tonumber(opt.Index)
				end
			end
		end
		return nil, nil
	end

	local function attachRoofTurretAndHotspots(vehModel: Model, roofTurretLevel: number)
		local chassis = vehModel.PrimaryPart or (vehModel:FindFirstChild("Chassis") :: BasePart?)
		if not chassis then
			return
		end

		local cfg = VehicleCatalog.GetConfig(tostring(vehModel:GetAttribute("VehicleType") or vehModel.Name))
		local hasMesh = (vehModel:GetAttribute("HasWODSculptedMesh") == true)
		local w = if hasMesh then (tonumber(vehModel:GetAttribute("WODMeshWidth")) or chassis.Size.X) else chassis.Size.X
		local len = if hasMesh then (tonumber(vehModel:GetAttribute("WODMeshLength")) or chassis.Size.Z) else chassis.Size.Z
		local halfW = w * 0.5
		local halfL = len * 0.5
		local roofTopY = tonumber(vehModel:GetAttribute("RoofTopY")) or (chassis.Size.Y * 0.5 + 1.4)
		local hoodTopY = tonumber(vehModel:GetAttribute("HoodTopY")) or (chassis.Size.Y * 0.35)
		local tireBottomY = tonumber(vehModel:GetAttribute("TireBottomY")) or (-chassis.Size.Y * 0.5)

		local hasIntegralTurret = (cfg.HasValkyrieBuggyKit == true)
			or (cfg.HasInterceptorAPCKit == true)
			or (cfg.HasCryoHalftrackKit == true)
			or (cfg.HasRailgunTankKit == true)
			or (cfg.HasOverlordCrawlerKit == true)

		if roofTurretLevel >= 1 and not hasIntegralTurret then
			local tFolder = Instance.new("Model")
			tFolder.Name = "HangarRoofTurretPreview"
			tFolder.Parent = vehModel

			local tScale = math.clamp(0.95 + math.min(roofTurretLevel, 10) * 0.025, 0.95, 1.22)
			local mountCF = chassis.CFrame * CFrame.new(0, roofTopY + 0.12, -0.05)
			local darkGunmetal = Color3.fromRGB(36, 42, 54)
			local brushedSteel = Color3.fromRGB(118, 128, 142)
			local opticGold = Color3.fromRGB(245, 192, 56)

			local function addTurretPart(name: string, size: Vector3, relCF: CFrame, col: Color3, mat: Enum.Material, shape: Enum.PartType?): Part
				local p = Instance.new("Part")
				p.Name = name
				p.Size = size
				p.CFrame = mountCF * relCF
				p.Color = col
				p.Material = mat
				if shape then
					p.Shape = shape
				end
				p.Anchored = true
				p.CanCollide = false
				p.CanQuery = false
				p.CanTouch = false
				p.CastShadow = false
				p.TopSurface = Enum.SurfaceType.Smooth
				p.BottomSurface = Enum.SurfaceType.Smooth
				p.Parent = tFolder
				return p
			end

			addTurretPart("TurretRing", Vector3.new(0.18, 1.35 * tScale, 1.35 * tScale), CFrame.Angles(0, 0, math.rad(90)), darkGunmetal, Enum.Material.Metal, Enum.PartType.Cylinder)
			addTurretPart("TurretReceiver", Vector3.new(0.92 * tScale, 0.44 * tScale, 1.18 * tScale), CFrame.new(0, 0.28 * tScale, 0), darkGunmetal, Enum.Material.Metal, nil)
			addTurretPart("TurretAmmoBox", Vector3.new(0.36 * tScale, 0.36 * tScale, 0.64 * tScale), CFrame.new(-0.62 * tScale, 0.28 * tScale, 0.05), brushedSteel, Enum.Material.DiamondPlate, nil)
			addTurretPart("TurretOptic", Vector3.new(0.36 * tScale, 0.14 * tScale, 0.10), CFrame.new(0, 0.44 * tScale, -0.58 * tScale), opticGold, Enum.Material.Neon, nil)
			local barrelCount = if roofTurretLevel >= 3 then 2 else 1
			for bIdx = 1, barrelCount do
				local bx = if barrelCount == 1 then 0.0 else ((bIdx == 1 and -1 or 1) * 0.20 * tScale)
				addTurretPart(
					"TurretBarrel_" .. tostring(bIdx),
					Vector3.new(1.55 * tScale, 0.14 * tScale, 0.14 * tScale),
					CFrame.new(bx, 0.28 * tScale, -1.25 * tScale) * CFrame.Angles(0, math.rad(90), 0),
					brushedSteel,
					Enum.Material.Metal,
					Enum.PartType.Cylinder
				)
			end
		end

		local HOTSPOT_OFFSETS: { { Name: string, Pos: Vector3 } } = {
			{ Name = "Hotspot_WEAPON", Pos = Vector3.new(-halfW * 0.10, hoodTopY + 0.35, -halfL * 0.92) },
			{ Name = "Hotspot_TURRET", Pos = Vector3.new(0.0, roofTopY + 0.92, -halfL * 0.06) },
			{ Name = "Hotspot_ARMOR", Pos = Vector3.new(-halfW * 0.88, (tireBottomY + hoodTopY) * 0.5 + 0.45, -halfL * 0.18) },
			{ Name = "Hotspot_SPEED", Pos = Vector3.new(-halfW * 0.95, tireBottomY + cfg.WheelRadius + 0.15, -halfL * 0.58) },
			{ Name = "Hotspot_PAINT", Pos = Vector3.new(halfW * 0.42, roofTopY + 0.22, halfL * 0.56) },
		}
		for _, hs in ipairs(HOTSPOT_OFFSETS) do
			local att = Instance.new("Attachment")
			att.Name = hs.Name
			att.Position = hs.Pos
			att.Parent = chassis
			Workspace:SetAttribute("Hangar" .. hs.Name, att.WorldPosition)
		end
	end

	function ctrl.DestroyVehicle()
		if ctrl.VehicleModel then
			ctrl.VehicleModel:Destroy()
			ctrl.VehicleModel = nil
		end
		ctrl.VehicleSig = ""
		if displayRef.Value ~= nil then
			displayRef.Value = nil
		end
	end

	function ctrl.SyncVehicle(inLobbyNow: boolean)
		if not inLobbyNow then
			if ctrl.VehicleModel ~= nil then
				ctrl.DestroyVehicle()
			end
			return
		end

		local parentContainer, stageCF = ctrl.ResolveStage()
		local rawVehId = tostring(player:GetAttribute("EquippedVehicle") or GameConfig.StarterVehicle or "Compact")
		local equippedVehId = VehicleCatalog.ResolveArchetypeId(rawVehId)
		local rawPaint = player:GetAttribute("VehiclePaint")
		local rawFinish = player:GetAttribute("VehicleFinish")
		local rawRim = player:GetAttribute("VehicleRim")
		local rawUnderglow = player:GetAttribute("VehicleUnderglow")
		local rawRoofTurret = player:GetAttribute("Upgrade_RoofTurretCore")
		local hasMeshTemplates = (ReplicatedStorage:FindFirstChild("WODMeshTemplates") ~= nil)

		local paintStr = if typeof(rawPaint) == "Color3"
			then string.format("%.3f,%.3f,%.3f", rawPaint.R, rawPaint.G, rawPaint.B)
			else tostring(rawPaint or "")
		local stagePos = stageCF.Position
		local sig = string.format(
			"%s|%s|%s|%s|%s|%s|%s|%.2f,%.2f,%.2f",
			equippedVehId,
			paintStr,
			tostring(rawFinish or ""),
			tostring(rawRim or ""),
			tostring(rawUnderglow or ""),
			tostring(rawRoofTurret or ""),
			tostring(hasMeshTemplates),
			stagePos.X,
			stagePos.Y,
			stagePos.Z
		)

		if ctrl.VehicleModel and ctrl.VehicleModel.Parent and sig == ctrl.VehicleSig then
			if ctrl.VehicleModel.Parent ~= parentContainer then
				ctrl.VehicleModel.Parent = parentContainer
			end
			return
		end

		ctrl.DestroyVehicle()
		ctrl.VehicleSig = sig

		local resolvedColor, resolvedPaintIdx = resolvePaintOptions(rawPaint)
		local resolvedFinish: string? = nil
		if rawFinish ~= nil and tostring(rawFinish) ~= "" then
			local finOpt = if type(GameConfig.GetFinish) == "function" then GameConfig.GetFinish(rawFinish) else nil
			resolvedFinish = if type(finOpt) == "table" and type(finOpt.Id) == "string" then finOpt.Id else tostring(rawFinish)
		end
		local resolvedRimIdx = math.clamp(math.floor(tonumber(rawRim) or 1), 1, 6)
		local resolvedUnderglowIdx = math.clamp(math.floor(tonumber(rawUnderglow) or 0), 0, 5)
		local roofTurretLvl = math.max(0, math.floor(tonumber(rawRoofTurret) or 1))

		local rideClearance = VehicleCatalog.GetRideClearance(equippedVehId, 1.0)
		local vehOriginCF = stageCF * CFrame.new(0, rideClearance, 0)

		local buildOpts: any = {
			PrimaryColor = resolvedColor,
			PaintIndex = resolvedPaintIdx,
			Finish = resolvedFinish,
			RimIndex = resolvedRimIdx,
			UnderglowIndex = resolvedUnderglowIdx,
			RoofTurretLevel = roofTurretLvl,
			IsShowcaseDisplay = true,
			CFrame = vehOriginCF,
		}

		local okBuild, builtVeh = pcall(function()
			return VehicleCatalog.BuildVehicle(equippedVehId, buildOpts)
		end)
		if not (okBuild and builtVeh and builtVeh:IsA("Model")) then
			ctrl.VehicleSig = ""
			return
		end

		builtVeh.Name = "ClientHangarDisplayVehicle"
		builtVeh:SetAttribute("IsHangarDisplayVehicle", true)
		builtVeh:SetAttribute("RoofTurretLevel", roofTurretLvl)
		CollectionService:RemoveTag(builtVeh, "Vehicle")
		CollectionService:AddTag(builtVeh, "ClientHangarDisplayVehicle")

		attachRoofTurretAndHotspots(builtVeh, roofTurretLvl)

		for _, desc in ipairs(builtVeh:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.Anchored = true
				desc.CanCollide = false
				desc.CanQuery = false
				desc.CanTouch = false
			end
		end

		builtVeh.Parent = parentContainer
		ctrl.VehicleModel = builtVeh
		displayRef.Value = builtVeh

		local _, bboxSize = builtVeh:GetBoundingBox()
		local cfg = VehicleCatalog.GetConfig(equippedVehId)
		local meshW = tonumber(builtVeh:GetAttribute("WODMeshWidth")) or cfg.Size.X
		local meshH = tonumber(builtVeh:GetAttribute("WODMeshHeight")) or math.max(cfg.Size.Y * 1.45, bboxSize.Y)
		local meshL = tonumber(builtVeh:GetAttribute("WODMeshLength")) or cfg.Size.Z
		ctrl.VehicleSize = Vector3.new(
			math.clamp(math.max(meshW, bboxSize.X * 0.85), 5.8, 13.5),
			math.clamp(math.max(meshH, bboxSize.Y * 0.88), 3.6, 12.2),
			math.clamp(math.max(meshL, bboxSize.Z * 0.88), 11.0, 24.0)
		)
		ctrl.VehicleHalfW = ctrl.VehicleSize.X * 0.5
		ctrl.VehicleCenterPos = stageCF.Position + Vector3.new(0, ctrl.VehicleSize.Y * 0.44, 0)

		Workspace:SetAttribute("HangarVehicleCenterPos", ctrl.VehicleCenterPos)
		Workspace:SetAttribute("HangarVehicleCFrame", if builtVeh.PrimaryPart then builtVeh.PrimaryPart.CFrame else vehOriginCF)
		Workspace:SetAttribute("HangarVehicleSize", ctrl.VehicleSize)
	end

	function ctrl.RestorePeers()
		if next(hiddenPeerParts) == nil then
			return
		end
		for part in pairs(hiddenPeerParts) do
			if part.Parent then
				part.LocalTransparencyModifier = 0
			end
		end
		table.clear(hiddenPeerParts)
	end

	function ctrl.HideOverlappingPeers(stageCenterPos: Vector3)
		for prevPart in pairs(hiddenPeerParts) do
			if not prevPart.Parent then
				hiddenPeerParts[prevPart] = nil
			end
		end
		for _, otherPlr in ipairs(Players:GetPlayers()) do
			if otherPlr ~= player and otherPlr.Character then
				local oRoot = otherPlr.Character:FindFirstChild("HumanoidRootPart")
				local hidePeer = oRoot ~= nil
					and oRoot:IsA("BasePart")
					and (oRoot.Position - stageCenterPos).Magnitude < 48.0
				for _, desc in ipairs(otherPlr.Character:GetDescendants()) do
					if desc:IsA("BasePart") then
						if hidePeer then
							hiddenPeerParts[desc] = true
							if desc.LocalTransparencyModifier ~= 1 then
								desc.LocalTransparencyModifier = 1
							end
						elseif hiddenPeerParts[desc] then
							hiddenPeerParts[desc] = nil
							desc.LocalTransparencyModifier = 0
						end
					end
				end
			end
		end
	end

	return ctrl
end)()

--------------------------------------------------------------------------------
-- 2. PUNCHY ONE-SHOT FOLEY & SOUND ENGINE (`WODClientSFXGroup` + `SFXVolume`)
--------------------------------------------------------------------------------
local sfxFolder = SoundService:FindFirstChild("WODClientSFX")
if not sfxFolder then
	sfxFolder = Instance.new("Folder")
	sfxFolder.Name = "WODClientSFX"
	sfxFolder.Parent = SoundService
end

local sfxGroup = SoundService:FindFirstChild("WODClientSFXGroup")
if not (sfxGroup and sfxGroup:IsA("SoundGroup")) then
	if sfxGroup then
		sfxGroup:Destroy()
	end
	local created = Instance.new("SoundGroup")
	created.Name = "WODClientSFXGroup"
	created.Volume = 1
	created.Parent = SoundService
	sfxGroup = created
end
local sfxSoundGroup = sfxGroup :: SoundGroup

local function syncSfxGroupVolume()
	local v = tonumber(player:GetAttribute("SFXVolume"))
	sfxSoundGroup.Volume = math.clamp(if v ~= nil then v else 1.0, 0, 1)
end
syncSfxGroupVolume()
player:GetAttributeChangedSignal("SFXVolume"):Connect(syncSfxGroupVolume)

local killCamMuffle = sfxSoundGroup:FindFirstChild("WODKillCamMuffle") :: EqualizerSoundEffect?
if not killCamMuffle then
	killCamMuffle = Instance.new("EqualizerSoundEffect")
	killCamMuffle.Name = "WODKillCamMuffle"
	killCamMuffle.LowGain = 4
	killCamMuffle.MidGain = -8
	killCamMuffle.HighGain = -18
	killCamMuffle.Enabled = false
	killCamMuffle.Parent = sfxSoundGroup
end

if player:GetAttribute("WODCameraMode") == nil then
	player:SetAttribute("WODCameraMode", "Chase")
end
if player:GetAttribute("WODCabinCam") == nil then
	player:SetAttribute("WODCabinCam", false)
end
if player:GetAttribute("OnFootCameraMode") == nil then
	player:SetAttribute("OnFootCameraMode", "FirstPerson")
end

local lastImpactSoundAt = 0.0
local lastCashSoundAt = 0.0
local lastExplosionSoundAt = 0.0
local lastClientPredictedSmashAt = -10.0
local lastAlienFoleyAt = 0.0
local lastUfoRicochetFoleyAt = 0.0
local lastWeakpointCritFoleyAt = 0.0
local lastUfoCrashEffectAt = -10.0
local rollingComboCount = 0
local lastComboTickAt = 0.0

local function spawnShapedLayer(params: {
	name: string,
	soundId: string,
	volume: number,
	speed: number,
	timePosition: number?,
	maxDuration: number?,
	lowGain: number?,
	midGain: number?,
	highGain: number?,
	pitchOctave: number?,
})
	local sfxScale = tonumber(player:GetAttribute("SFXVolume")) or 1.0
	if sfxScale <= 0.001 then
		return
	end
	local sound = Instance.new("Sound")
	sound.Name = params.name
	sound.SoundId = params.soundId
	sound.Looped = false
	sound.Volume = params.volume
	sound.PlaybackSpeed = math.max(0.35, params.speed)
	if params.timePosition and params.timePosition > 0 then
		sound.TimePosition = params.timePosition
	end

	if params.lowGain or params.midGain or params.highGain then
		local eq = Instance.new("EqualizerSoundEffect")
		eq.LowGain = params.lowGain or 0
		eq.MidGain = params.midGain or 0
		eq.HighGain = params.highGain or 0
		eq.Parent = sound
	end

	if params.pitchOctave and math.abs(params.pitchOctave - 1.0) > 0.01 then
		local ps = Instance.new("PitchShiftSoundEffect")
		ps.Octave = math.clamp(params.pitchOctave, 0.5, 2.0)
		ps.Parent = sound
	end

	sound.SoundGroup = sfxSoundGroup
	sound.Parent = sfxFolder
	sound:Play()

	local cutoff = params.maxDuration or 0.85
	task.delay(cutoff, function()
		if sound and sound.Parent then
			TweenService:Create(sound, TweenInfo.new(0.08, Enum.EasingStyle.Linear), {
				Volume = 0,
			}):Play()
		end
	end)
	task.delay(cutoff + 0.12, function()
		if sound and sound.Parent then
			sound:Destroy()
		end
	end)
end

local function playCasinoCoinChime(pitchRatio: number?)
	local now = os.clock()
	if now - lastCashSoundAt < 0.032 then
		return
	end
	lastCashSoundAt = now

	if now - lastComboTickAt > 2.6 then
		rollingComboCount = 0
	end
	rollingComboCount += 1
	lastComboTickAt = now

	-- Escalating musical pitch chimes (`PlaybackSpeed = 1.00 -> 1.45`)
	local ratio = if pitchRatio ~= nil
		then math.clamp(pitchRatio, 0, 1)
		else math.clamp((rollingComboCount - 1) / 9, 0, 1)
	local speed = 1.00 + ratio * 0.45

	spawnShapedLayer({
		name = "CoinPickupChime",
		soundId = "rbxasset://sounds/electronicpingshort.wav",
		volume = 0.24,
		speed = speed,
		maxDuration = 0.30,
		lowGain = -8,
		midGain = 4,
		highGain = -2,
	})
end

local function playOverdriveFanfare()
	local notes = { 1.0, 1.25, 1.5 }
	for i, pitch in ipairs(notes) do
		task.delay((i - 1) * 0.08, function()
			spawnShapedLayer({
				name = "OverdriveFanfare_" .. tostring(i),
				soundId = "rbxasset://sounds/electronicpingshort.wav",
				volume = 0.28,
				speed = pitch,
				maxDuration = 0.45,
				lowGain = -6,
				midGain = 4,
				highGain = -2,
			})
		end)
	end
end

local function classifyPropSoundKind(propTypeRaw: any, isExplosion: boolean?, materialFamily: any): string
	local pType = typeof(propTypeRaw) == "string" and propTypeRaw or ""
	local lower = string.lower(pType)
	local family = string.lower(typeof(materialFamily) == "string" and materialFamily or "")

	if family == "explosion" or lower == "explosivebarrel" or lower == "gaspump" or string.find(lower, "explosive") or string.find(lower, "gaspump") or string.find(lower, "tnt") then
		return "TrueExplosion"
	end
	if isExplosion == true and (pType == "" or lower == "explosion") then
		return "TrueExplosion"
	end
	if family == "hydrant" or lower == "firehydrant" or string.find(lower, "hydrant") then
		return "HydrantBurst"
	end
	if family == "snow" then
		return "SnowWhump"
	elseif family == "wood" then
		return "WoodSnap"
	elseif family == "glass" then
		return "GlassShatter"
	elseif family == "metal" or family == "neon" or family == "concrete" then
		return "MetalClatter"
	end

	if string.find(lower, "snow") then
		return "SnowWhump"
	end
	if
		string.find(lower, "wood")
		or string.find(lower, "crate")
		or string.find(lower, "fence")
		or string.find(lower, "bench")
		or string.find(lower, "tree")
		or string.find(lower, "stand")
	then
		return "WoodSnap"
	end
	return "MetalClatter"
end

local function playProceduralSound(kind: string, pitchVariance: number?)
	local now = os.clock()
	local jitter = (pitchVariance or 0.06) * (math.random() * 2 - 1)

	if kind == "WoodSnap" or kind == "MetalClatter" or kind == "HydrantBurst" or kind == "Impact" or kind == "HeavySmash" or kind == "SnowWhump" or kind == "GlassShatter" then
		if now - lastImpactSoundAt < 0.09 then
			return
		end
		lastImpactSoundAt = now
	end

	if kind == "WoodSnap" or kind == "Impact" then
		spawnShapedLayer({
			name = "WoodSnapCrack",
			soundId = "rbxasset://sounds/snap.mp3",
			volume = 0.44,
			speed = 1.28 + jitter,
			maxDuration = 0.24,
			lowGain = -6,
			midGain = 5,
			highGain = 5,
		})
		spawnShapedLayer({
			name = "WoodPunchBody",
			soundId = "rbxasset://sounds/bass.mp3",
			volume = 0.26,
			speed = 1.15 + jitter * 0.4,
			maxDuration = 0.18,
			lowGain = 4,
			midGain = 2,
			highGain = -10,
		})
	elseif kind == "MetalClatter" or kind == "HeavySmash" then
		spawnShapedLayer({
			name = "MetalPrimaryHit",
			soundId = "rbxasset://sounds/metal.ogg",
			volume = 0.46,
			speed = 1.08 + jitter,
			maxDuration = 0.30,
			lowGain = -4,
			midGain = 4,
			highGain = 6,
		})
		spawnShapedLayer({
			name = "MetalCrunchBody",
			soundId = "rbxasset://sounds/switch.wav",
			volume = 0.34,
			speed = 0.95 + jitter,
			maxDuration = 0.22,
			lowGain = 2,
			midGain = 4,
			highGain = 5,
		})
	elseif kind == "HydrantBurst" then
		spawnShapedLayer({
			name = "HydrantMetalTap",
			soundId = "rbxasset://sounds/metal.ogg",
			volume = 0.42,
			speed = 1.18 + jitter * 0.5,
			maxDuration = 0.22,
			lowGain = -6,
			midGain = 4,
			highGain = 6,
		})
		task.delay(0.02, function()
			spawnShapedLayer({
				name = "HydrantWaterSpray",
				soundId = "rbxasset://sounds/action_swim.mp3",
				volume = 0.38,
				speed = 1.1 + jitter * 0.3,
				maxDuration = 0.65,
				lowGain = -8,
				midGain = 3,
				highGain = 5,
			})
		end)
	elseif kind == "SnowWhump" then
		spawnShapedLayer({
			name = "SnowWhumpBass",
			soundId = "rbxasset://sounds/bass.mp3",
			volume = 0.36,
			speed = 0.88 + jitter * 0.3,
			maxDuration = 0.28,
			lowGain = 5,
			midGain = -2,
			highGain = -10,
		})
	elseif kind == "GlassShatter" then
		spawnShapedLayer({
			name = "GlassTinkle",
			soundId = "rbxasset://sounds/clickfast.wav",
			volume = 0.38,
			speed = 1.55 + jitter,
			maxDuration = 0.20,
			lowGain = -14,
			midGain = 3,
			highGain = 8,
		})
		spawnShapedLayer({
			name = "GlassSnap",
			soundId = "rbxasset://sounds/snap.mp3",
			volume = 0.32,
			speed = 1.45 + jitter * 0.5,
			maxDuration = 0.18,
			lowGain = -12,
			midGain = 4,
			highGain = 6,
		})
	elseif kind == "CashChime" then
		playCasinoCoinChime(nil)
	elseif kind == "LevelUp" or kind == "OverdriveFanfare" then
		playOverdriveFanfare()
	elseif kind == "AlienBioCrunch" then
		if now - lastAlienFoleyAt < 0.08 then
			return
		end
		lastAlienFoleyAt = now
		spawnShapedLayer({
			name = "AlienCarapaceCrack",
			soundId = "rbxasset://sounds/snap.mp3",
			volume = 0.44,
			speed = 1.16 + jitter,
			maxDuration = 0.22,
			lowGain = -2,
			midGain = 6,
			highGain = 5,
		})
		spawnShapedLayer({
			name = "AlienBioIchorBurst",
			soundId = "rbxasset://sounds/action_swim.mp3",
			volume = 0.36,
			speed = 1.48 + jitter * 0.5,
			maxDuration = 0.22,
			lowGain = -6,
			midGain = 4,
			highGain = 6,
		})
		spawnShapedLayer({
			name = "AlienBumperThud",
			soundId = "rbxasset://sounds/bass.mp3",
			volume = 0.36,
			speed = 1.04 + jitter * 0.3,
			maxDuration = 0.20,
			lowGain = 5,
			midGain = 2,
			highGain = -8,
		})
	elseif kind == "AlienHeavyArmorSlam" then
		if now - lastAlienFoleyAt < 0.09 then
			return
		end
		lastAlienFoleyAt = now
		spawnShapedLayer({
			name = "GoliathArmorBassSlam",
			soundId = "rbxasset://sounds/bass.mp3",
			volume = 0.52,
			speed = 0.72 + jitter * 0.3,
			maxDuration = 0.38,
			lowGain = 6,
			midGain = 3,
			highGain = -6,
		})
		spawnShapedLayer({
			name = "GoliathChitinMetalClang",
			soundId = "rbxasset://sounds/metal.ogg",
			volume = 0.44,
			speed = 0.84 + jitter * 0.4,
			maxDuration = 0.32,
			lowGain = 2,
			midGain = 5,
			highGain = 4,
		})
	elseif kind == "UFOHullRicochet" then
		if now - lastUfoRicochetFoleyAt < 0.07 then
			return
		end
		lastUfoRicochetFoleyAt = now
		spawnShapedLayer({
			name = "UFOMetallicHullPing",
			soundId = "rbxasset://sounds/metal.ogg",
			volume = 0.20,
			speed = 1.62 + jitter * 1.2,
			maxDuration = 0.16,
			lowGain = -10,
			midGain = 4,
			highGain = 7,
		})
	elseif kind == "WeakpointCritPing" then
		if now - lastWeakpointCritFoleyAt < 0.09 then
			return
		end
		lastWeakpointCritFoleyAt = now
		spawnShapedLayer({
			name = "AlienReactorCoreRupture",
			soundId = "rbxasset://sounds/electronicpingshort.wav",
			volume = 0.19,
			speed = 1.70 + jitter * 0.6,
			maxDuration = 0.17,
			lowGain = -8,
			midGain = 5,
			highGain = 6,
		})
	elseif kind == "UFOSaucerCrash" then
		if now - lastExplosionSoundAt < 0.12 then
			return
		end
		lastExplosionSoundAt = now
		lastImpactSoundAt = now
		spawnShapedLayer({
			name = "UFOCrashHullCrunch",
			soundId = "rbxasset://sounds/metal.ogg",
			volume = 0.50,
			speed = 0.74 + jitter * 0.3,
			maxDuration = 0.52,
			lowGain = 2,
			midGain = 5,
			highGain = 5,
		})
		spawnShapedLayer({
			name = "UFOCrashCoreBlast",
			soundId = "rbxasset://sounds/bass.mp3",
			volume = 0.54,
			speed = 0.58 + jitter * 0.25,
			maxDuration = 0.66,
			lowGain = 6,
			midGain = 3,
			highGain = -4,
		})
		spawnShapedLayer({
			name = "UFOCrashPlasmaArc",
			soundId = "rbxasset://sounds/electronicpingshort.wav",
			volume = 0.26,
			speed = 0.66 + jitter * 0.3,
			maxDuration = 0.38,
			lowGain = -4,
			midGain = 4,
			highGain = 4,
		})
	elseif kind == "TrueExplosion" then
		if now - lastExplosionSoundAt < 0.14 then
			return
		end
		lastExplosionSoundAt = now
		lastImpactSoundAt = now
		spawnShapedLayer({
			name = "TrueExplosionPunch",
			soundId = "rbxasset://sounds/bass.mp3",
			volume = 0.56,
			speed = 0.62 + jitter * 0.3,
			maxDuration = 0.68,
			lowGain = 6,
			midGain = 3,
			highGain = -4,
		})
		spawnShapedLayer({
			name = "TrueExplosionDebris",
			soundId = "rbxasset://sounds/metal.ogg",
			volume = 0.36,
			speed = 0.78 + jitter * 0.3,
			maxDuration = 0.38,
			lowGain = -4,
			midGain = 4,
			highGain = 5,
		})
	end
end

--------------------------------------------------------------------------------
-- 3. 3D FLOATING BILLBOARD POPUPS & LOW-ARC MAGNETIZED GOLD COINS
--------------------------------------------------------------------------------
local popupContainer = Workspace:FindFirstChild("WODFloatingPopups")
if not popupContainer then
	popupContainer = Instance.new("Folder")
	popupContainer.Name = "WODFloatingPopups"
	popupContainer.Parent = Workspace
end

local function spawn3DPopup(worldPos: Vector3, headline: string, subtext: string?, color: Color3)
	local anchor = Instance.new("Part")
	anchor.Name = "FXPopupAnchor"
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Position = worldPos + Vector3.new((math.random() - 0.5) * 1.6, 0.8, (math.random() - 0.5) * 1.6)
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Parent = popupContainer

	local bb = Instance.new("BillboardGui")
	bb.Name = "ImpactBillboard"
	bb.Size = UDim2.fromOffset(96, 28)
	bb.StudsOffset = Vector3.new(2.4, 1.8, 0)
	bb.AlwaysOnTop = false
	bb.MaxDistance = 160
	bb.Parent = anchor

	local mainLabel = Instance.new("TextLabel")
	mainLabel.Size = UDim2.new(1, 0, if subtext and #subtext > 0 then 0.62 else 1.0, 0)
	mainLabel.BackgroundTransparency = 1
	mainLabel.Font = Enum.Font.GothamBlack
	mainLabel.Text = headline
	mainLabel.TextColor3 = color
	mainLabel.TextScaled = true
	mainLabel.TextStrokeTransparency = 0.2
	mainLabel.Parent = bb

	local subLabel: TextLabel? = nil
	if subtext and #subtext > 0 then
		subLabel = Instance.new("TextLabel")
		subLabel.Size = UDim2.new(1, 0, 0.36, 0)
		subLabel.Position = UDim2.fromScale(0, 0.62)
		subLabel.BackgroundTransparency = 1
		subLabel.Font = Enum.Font.GothamBold
		subLabel.Text = subtext
		subLabel.TextColor3 = Color3.fromRGB(255, 245, 190)
		subLabel.TextScaled = true
		subLabel.TextStrokeTransparency = 0.35
		subLabel.Parent = bb
	end

	TweenService:Create(bb, TweenInfo.new(0.65, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
		StudsOffset = Vector3.new(2.7, 3.3, 0),
	}):Play()
	TweenService:Create(mainLabel, TweenInfo.new(0.65, Enum.EasingStyle.Linear), {
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	}):Play()
	if subLabel then
		TweenService:Create(subLabel, TweenInfo.new(0.65, Enum.EasingStyle.Linear), {
			TextTransparency = 1,
			TextStrokeTransparency = 1,
		}):Play()
	end

	task.delay(0.7, function()
		anchor:Destroy()
	end)
end

-- Pre-Allocated 60-FPS Pooled 3D Gold Magnet Coins (`Anchored = true, CanCollide = false`, Quadratic Bezier -> Car Roof in 0.45s!)
for _, legacyCoinFolderName in ipairs({ "WODFlyingCoins", "WODClientMagnetCoins" }) do
	local oldF = Workspace:FindFirstChild(legacyCoinFolderName)
	if oldF then
		oldF:Destroy()
	end
end

local flyingCoinsFolder = Instance.new("Folder")
flyingCoinsFolder.Name = "WODClientMagnetCoins"
flyingCoinsFolder.Parent = Workspace

local COIN_POOL_SIZE = 48
local PARKED_COIN_CF = CFrame.new(0, -600, 0)
local coinPartPool: { Part } = {}

for idx = 1, COIN_POOL_SIZE do
	local coin = Instance.new("Part")
	coin.Name = "PooledGoldCoin_" .. tostring(idx)
	coin.Shape = Enum.PartType.Cylinder
	coin.Size = Vector3.new(0.22, 1.04, 1.04)
	coin.Color = Color3.fromRGB(255, 208, 36)
	coin.Material = Enum.Material.Metal
	coin.Reflectance = 0.42
	coin.TopSurface = Enum.SurfaceType.Smooth
	coin.BottomSurface = Enum.SurfaceType.Smooth
	coin.Anchored = true
	coin.CanCollide = false
	coin.CanQuery = false
	coin.CanTouch = false
	coin.CastShadow = false
	coin.Transparency = 1
	coin.CFrame = PARKED_COIN_CF
	coin.Parent = flyingCoinsFolder
	table.insert(coinPartPool, coin)
end

-- Reusable Roof Gold Flash Light + Highlight (zero per-coin instance churn!)
local roofFlashHost = Instance.new("Part")
roofFlashHost.Name = "CoinRoofFlashHost"
roofFlashHost.Shape = Enum.PartType.Ball
roofFlashHost.Size = Vector3.new(1.3, 1.3, 1.3)
roofFlashHost.Color = Color3.fromRGB(255, 224, 72)
roofFlashHost.Material = Enum.Material.SmoothPlastic
roofFlashHost.Anchored = true
roofFlashHost.CanCollide = false
roofFlashHost.CanQuery = false
roofFlashHost.CanTouch = false
roofFlashHost.CastShadow = false
roofFlashHost.Transparency = 1
roofFlashHost.CFrame = PARKED_COIN_CF
roofFlashHost.Parent = flyingCoinsFolder

local roofFlashLight = Instance.new("PointLight")
roofFlashLight.Color = Color3.fromRGB(255, 214, 64)
roofFlashLight.Range = 13
roofFlashLight.Brightness = 0
roofFlashLight.Shadows = false
roofFlashLight.Parent = roofFlashHost

local carGoldHighlight = Instance.new("Highlight")
carGoldHighlight.Name = "WODCarCoinFlash"
carGoldHighlight.DepthMode = Enum.HighlightDepthMode.Occluded
carGoldHighlight.FillColor = Color3.fromRGB(255, 212, 48)
carGoldHighlight.OutlineColor = Color3.fromRGB(255, 244, 152)
carGoldHighlight.FillTransparency = 1
carGoldHighlight.OutlineTransparency = 1
carGoldHighlight.Enabled = false
carGoldHighlight.Parent = fxGui

local carGoldFlashTimer = 0.0
local lastHudCoinPulseAt = 0.0

type ActiveFlyingCoin = {
	part: Part,
	p0: Vector3,
	p1: Vector3,
	elapsed: number,
	staggerDelay: number,
	duration: number,
	spinSpeed: number,
	spinPhase: number,
	coinIndex: number,
	totalCoins: number,
}
local activeFlyingCoins: { ActiveFlyingCoin } = {}

local function acquirePooledCoin(): Part?
	local n = #coinPartPool
	if n == 0 then
		return nil
	end
	local p = coinPartPool[n]
	coinPartPool[n] = nil
	return p
end

local function releasePooledCoin(coin: Part)
	coin.Transparency = 1
	coin.CFrame = PARKED_COIN_CF
	table.insert(coinPartPool, coin)
end

local function getPlayerCenterPosition(): Vector3
	if HangarCtrl.IsActive() and HangarCtrl.VehicleModel then
		return HangarCtrl.VehicleCenterPos
	end
	local char = player.Character
	if char then
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and hum.SeatPart then
			local veh = hum.SeatPart:FindFirstAncestorOfClass("Model")
			if veh and veh.PrimaryPart then
				return veh.PrimaryPart.Position
			end
			return hum.SeatPart.Position
		end
		local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if hrp then
			return hrp.Position
		end
	end
	local cam = Workspace.CurrentCamera
	if cam then
		return cam.CFrame.Position
	end
	return Vector3.new(0, 4, 0)
end

local function getPlayerCarRoofPosition(vehicleRoot: BasePart?, vehicleModel: Model?, fallbackRoot: BasePart?): Vector3
	if vehicleRoot then
		local roofTopY = if vehicleModel then tonumber(vehicleModel:GetAttribute("RoofTopY")) else nil
		local lift = if roofTopY then math.clamp(roofTopY, 1.8, 7.5) else (vehicleRoot.Size.Y * 0.5 + 1.85)
		return (vehicleRoot.CFrame * CFrame.new(0, lift, 0)).Position
	end
	if fallbackRoot then
		return fallbackRoot.Position + Vector3.new(0, 2.2, 0)
	end
	return Vector3.new(0, 3.5, 0)
end

local function triggerCarRoofGoldFlash(roofPos: Vector3, vehicleModel: Model?)
	carGoldFlashTimer = 0.14
	roofFlashHost.Position = roofPos
	roofFlashHost.Size = Vector3.new(1.5, 1.5, 1.5)
	roofFlashHost.Transparency = 0.35
	roofFlashLight.Brightness = 2.2

	if vehicleModel then
		carGoldHighlight.Adornee = vehicleModel
		carGoldHighlight.FillTransparency = 0.68
		carGoldHighlight.OutlineTransparency = 0.38
		carGoldHighlight.Enabled = true
	end

	local now = os.clock()
	if now - lastHudCoinPulseAt >= 0.075 then
		lastHudCoinPulseAt = now
		player:SetAttribute("WODCoinAbsorbedPulse", now)
	end
end

local function spawnMagnetizedGoldCoins(
	originPos: Vector3,
	_totalCash: number,
	desiredCount: number?,
	allowSmallCount: boolean?,
	isCritBurst: boolean?
)
	local rawCount = desiredCount or math.random(5, 8)
	local minCoins = if allowSmallCount == true then 1 else 4
	local count = math.clamp(math.floor(rawCount), minCoins, 12)
	local carRoofNow = getPlayerCenterPosition() + Vector3.new(0, 2.4, 0)
	local toCar = carRoofNow - originPos
	local midBias = if toCar.Magnitude > 2 then toCar * 0.32 else Vector3.zero
	local critBoostY = if isCritBurst == true then 1.6 else 0.0
	local critSpreadBoost = if isCritBurst == true then 0.8 else 0.0

	for i = 1, count do
		local coin = acquirePooledCoin()
		if not coin then
			break
		end

		local startPos = originPos + Vector3.new(0, 0.85, 0)
		local angle = (i / math.max(1, count)) * math.pi * 2 + (math.random() - 0.5) * 0.5
		local spreadRadius = 2.2 + critSpreadBoost + math.random() * 3.0
		local fountainApexY = 5.6 + critBoostY + math.random() * 3.2
		-- Quadratic Bezier Control Point P1: pops high upward in a fountain arc toward the car!
		local controlP1 = startPos
			+ Vector3.new(math.cos(angle) * spreadRadius, fountainApexY, math.sin(angle) * spreadRadius)
			+ Vector3.new(midBias.X, 0, midBias.Z)

		coin.Transparency = 0
		coin.CFrame = CFrame.new(startPos)

		table.insert(activeFlyingCoins, {
			part = coin,
			p0 = startPos,
			p1 = controlP1,
			elapsed = 0,
			staggerDelay = (i - 1) * 0.018,
			duration = 0.45,
			spinSpeed = 16 + math.random() * 6,
			spinPhase = math.random() * math.pi * 2,
			coinIndex = i,
			totalCoins = count,
		})
	end
end

task.spawn(function()
	local coinFolder = Workspace:WaitForChild("WoDDriveCoins", 30)
	if not coinFolder then
		return
	end
	local function watchDriveCoin(coin: Instance)
		if not coin:IsA("BasePart") or tonumber(coin:GetAttribute("DriveCoinOwner")) ~= player.UserId then
			return
		end
		local conn: RBXScriptConnection
		conn = coin:GetAttributeChangedSignal("PickedUp"):Connect(function()
			if coin:GetAttribute("PickedUp") == true then
				conn:Disconnect()
				if isLobbyOrMenuSilenceActive() then
					return
				end
				local value = tonumber(coin:GetAttribute("DriveCoinValue")) or 8
				spawnMagnetizedGoldCoins(coin.Position - Vector3.new(0, 0.4, 0), value, 2, true)
			end
		end)
	end
	for _, c in ipairs(coinFolder:GetChildren()) do
		watchDriveCoin(c)
	end
	coinFolder.ChildAdded:Connect(watchDriveCoin)
end)

--------------------------------------------------------------------------------
-- 4. TRAUMA SHAKE, 3D DIRECTIONAL SPRING-DAMPER CAMERA KICK & FOLEY HOOKS
--------------------------------------------------------------------------------
local trauma = 0.0
local currentFov = 70.0
local lastSpeed = 0.0
local noiseClock = 0.0
local lastKillPunchAt = -10.0
local killPunchUntil = 0.0
local KILL_PUNCH_FOV = 58
local KILL_PUNCH_DURATION = 0.15
local KILL_PUNCH_COOLDOWN = 2.0

-- Wave 13: 3D Directional Spring-Damper Camera Kick State (camera-local translation + roll; zero LookVector fight!)
local camKickOffset = Vector3.zero
local camKickVel = Vector3.zero
local camRollKick = 0.0
local camRollVel = 0.0
local CAM_KICK_OMEGA = 26.0
local CAM_KICK_ZETA = 0.84
local CAM_ROLL_OMEGA = 24.0
local CAM_ROLL_ZETA = 0.80
local CAM_KICK_IMPULSE_GAIN = CAM_KICK_OMEGA * 2.48
local CAM_ROLL_IMPULSE_GAIN = CAM_ROLL_OMEGA * 2.44
local camRollAlternateSign = 1

-- Wave 15: Tactical FPS Strafe/Dash Roll, 0.18s Directional Monster Hit Flinch, & Goliath Footstep Micro-Tremor
local currentStrafeRollRad = 0.0
local currentEvadeFovBoost = 0.0

local MONSTER_HIT_FLINCH_DURATION = 0.18
local monsterHitFlinchStartAt = -10.0
local monsterHitFlinchWorldDir = Vector3.new(0, 0.2, 1)
local lastHandledPlayerHitClock = -1.0

local stompTremorY = 0.0
local stompTremorVelY = 0.0
local STOMP_TREMOR_OMEGA = 15.5
local STOMP_TREMOR_ZETA = 0.52
local STOMP_TREMOR_MAX_STUDS = 0.09
local lastHandledStompTriggerAt = -10.0

local function isCurrentlySeatedInVehicle(): boolean
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return (hum ~= nil and (hum.Sit == true or hum.SeatPart ~= nil))
		or (player:GetAttribute("IsDriving") == true)
		or (player:GetAttribute("InVehicle") == true)
end

local function getEffectiveImpactShakeScale(): (boolean, number)
	if player:GetAttribute("ImpactShakeEnabled") == false then
		return false, 0.0
	end
	local rawScale = player:GetAttribute("CameraShakeScale")
	local scale = if rawScale ~= nil then (tonumber(rawScale) or 1.0) else 1.0
	if scale <= 0.05 then
		return false, 0.0
	end
	return true, math.clamp(scale, 0.0, 1.5)
end

local function stepStompTremorSpring(dt: number)
	if isCurrentlySeatedInVehicle() then
		stompTremorY = 0.0
		stompTremorVelY = 0.0
		return
	end
	if math.abs(stompTremorY) < 0.0001 and math.abs(stompTremorVelY) < 0.0008 then
		stompTremorY = 0.0
		stompTremorVelY = 0.0
		return
	end
	local substeps = math.clamp(math.ceil(dt / (1 / 120)), 1, 6)
	local h = dt / substeps
	local stiff = STOMP_TREMOR_OMEGA * STOMP_TREMOR_OMEGA
	local damp = 2.0 * STOMP_TREMOR_ZETA * STOMP_TREMOR_OMEGA
	for _ = 1, substeps do
		local acc = -stompTremorY * stiff - stompTremorVelY * damp
		stompTremorVelY += acc * h
		stompTremorY += stompTremorVelY * h
	end
	stompTremorY = math.clamp(stompTremorY, -STOMP_TREMOR_MAX_STUDS, STOMP_TREMOR_MAX_STUDS)
end

local function triggerMonsterStompTremor(rawAmp: any)
	if isLobbyOrMenuSilenceActive() or isCurrentlySeatedInVehicle() then
		stompTremorY = 0.0
		stompTremorVelY = 0.0
		return
	end
	local shakeEnabled, _ = getEffectiveImpactShakeScale()
	if not shakeEnabled then
		return
	end
	local now = os.clock()
	if (now - lastHandledStompTriggerAt) < 0.04 then
		return
	end
	lastHandledStompTriggerAt = now

	local ampNum = tonumber(rawAmp) or 0.65
	if ampNum <= 0 then
		return
	end
	-- Support both normalized 0..1 amplitude AND direct <= 0.09 stud amplitude while strictly capping <= 0.09 studs
	local peakStuds = if ampNum > 0.12
		then math.clamp(ampNum, 0.15, 1.0) * 0.085
		else math.clamp(ampNum, 0.015, STOMP_TREMOR_MAX_STUDS)
	stompTremorVelY = math.clamp(
		stompTremorVelY - peakStuds * (STOMP_TREMOR_OMEGA * 2.30),
		-2.4,
		2.4
	)
end

local function onPlayerMonsterHitClockChanged()
	local hitClock = tonumber(player:GetAttribute("LastHitClock"))
	if not hitClock or hitClock <= 0 or hitClock == lastHandledPlayerHitClock then
		return
	end
	lastHandledPlayerHitClock = hitClock
	if isLobbyOrMenuSilenceActive() then
		return
	end

	local pPos = getPlayerCenterPosition()
	local fromPos = player:GetAttribute("LastHitFromWorldPos")
	local awayWorld: Vector3
	if typeof(fromPos) == "Vector3" then
		local flatAway = Vector3.new(pPos.X - fromPos.X, 0, pPos.Z - fromPos.Z)
		awayWorld = if flatAway.Magnitude > 0.05
			then (flatAway.Unit + Vector3.new(0, 0.22, 0)).Unit
			else Vector3.new(0, 0.24, 1).Unit
	else
		local camNow = Workspace.CurrentCamera
		local back = if camNow then -camNow.CFrame.LookVector else Vector3.new(0, 0, 1)
		local flatBack = Vector3.new(back.X, 0, back.Z)
		awayWorld = if flatBack.Magnitude > 0.05
			then (flatBack.Unit + Vector3.new(0, 0.22, 0)).Unit
			else Vector3.new(0, 0.24, 1).Unit
	end

	monsterHitFlinchWorldDir = awayWorld
	monsterHitFlinchStartAt = os.clock()

	-- Crisp low-end tactical hit thud routed through WODClientSFXGroup
	spawnShapedLayer({
		name = "MonsterHitFlinchThud",
		soundId = "rbxasset://sounds/bass.mp3",
		volume = 0.34,
		speed = 1.12,
		maxDuration = 0.19,
		lowGain = 5,
		midGain = 3,
		highGain = -8,
	})
end

lastHandledPlayerHitClock = tonumber(player:GetAttribute("LastHitClock")) or -1.0
player:GetAttributeChangedSignal("LastHitClock"):Connect(onPlayerMonsterHitClockChanged)

player:GetAttributeChangedSignal("MonsterStompTremorClock"):Connect(function()
	if tonumber(player:GetAttribute("MonsterStompTremorClock")) then
		triggerMonsterStompTremor(
			player:GetAttribute("MonsterStompTremorAmp") or Workspace:GetAttribute("MonsterStompTremorAmp")
		)
	end
end)
Workspace:GetAttributeChangedSignal("MonsterStompTremorClock"):Connect(function()
	if tonumber(Workspace:GetAttribute("MonsterStompTremorClock")) then
		triggerMonsterStompTremor(
			Workspace:GetAttribute("MonsterStompTremorAmp") or player:GetAttribute("MonsterStompTremorAmp")
		)
	end
end)

local WEAPON_RECOIL_KICK_STUDS: { [string]: number } = {
	StarterBlaster = 0.045,
	DualShockPistols = 0.05,
	PulseRifle = 0.05,
	ScatterShotgun = 0.20,
	EMPStunCarbine = 0.055,
	BurstMarksmanAR = 0.075,
	CryoBeam = 0.055,
	AcidBioRifle = 0.08,
	CryoFreezeCannon = 0.16,
	HeavyPlasmaCannon = 0.21,
	PlasmaDiscThrower = 0.14,
	NapalmFlamer = 0.075,
	TeslaCaster = 0.11,
	ClusterMortarLauncher = 0.20,
	LaserMinigun = 0.042,
	RocketPodLauncher = 0.22,
	QuantumRailgun = 0.21,
	ThermalBeamLance = 0.13,
	SniperGaussRifle = 0.22,
	NovaLauncher = 0.23,
	VoidSingularityRifle = 0.19,
	SolarAnnihilator = 0.21,
	OmegaDisruptor = 0.21,
	OrbitalStrikeDesignator = 0.16,
}

local function addDirectionalCameraKick(
	dirVec: Vector3,
	peakStuds: number,
	rollPeakDeg: number,
	isWorldSpace: boolean
)
	local cam = Workspace.CurrentCamera
	local localDir: Vector3
	if isWorldSpace and cam then
		local converted = cam.CFrame:VectorToObjectSpace(dirVec)
		localDir = if converted.Magnitude > 0.001 then converted.Unit else Vector3.new(0, 0, 1)
	else
		localDir = if dirVec.Magnitude > 0.001 then dirVec.Unit else Vector3.new(0, 0, 1)
	end

	camKickVel += localDir * (peakStuds * CAM_KICK_IMPULSE_GAIN)
	if camKickVel.Magnitude > 38.0 then
		camKickVel = camKickVel.Unit * 38.0
	end

	if math.abs(rollPeakDeg) > 0.01 then
		local signedDeg = rollPeakDeg
		if math.abs(localDir.X) > 0.12 then
			signedDeg = math.abs(rollPeakDeg) * (if localDir.X >= 0 then 1 else -1)
		else
			camRollAlternateSign = -camRollAlternateSign
			signedDeg = math.abs(rollPeakDeg) * camRollAlternateSign
		end
		camRollVel = math.clamp(
			camRollVel + math.rad(signedDeg) * CAM_ROLL_IMPULSE_GAIN,
			-math.rad(145),
			math.rad(145)
		)
	end
end

local function stepDirectionalCameraKickSpring(dt: number)
	if
		camKickOffset.Magnitude < 0.0002
		and camKickVel.Magnitude < 0.002
		and math.abs(camRollKick) < 0.0001
		and math.abs(camRollVel) < 0.001
	then
		camKickOffset = Vector3.zero
		camKickVel = Vector3.zero
		camRollKick = 0.0
		camRollVel = 0.0
		return
	end

	local substeps = math.clamp(math.ceil(dt / (1 / 120)), 1, 8)
	local h = dt / substeps
	local kStiff = CAM_KICK_OMEGA * CAM_KICK_OMEGA
	local kDamp = 2.0 * CAM_KICK_ZETA * CAM_KICK_OMEGA
	local rStiff = CAM_ROLL_OMEGA * CAM_ROLL_OMEGA
	local rDamp = 2.0 * CAM_ROLL_ZETA * CAM_ROLL_OMEGA

	for _ = 1, substeps do
		local accel = -camKickOffset * kStiff - camKickVel * kDamp
		camKickVel += accel * h
		camKickOffset += camKickVel * h

		local rAccel = -camRollKick * rStiff - camRollVel * rDamp
		camRollVel += rAccel * h
		camRollKick += camRollVel * h
	end

	if camKickOffset.Magnitude > 1.15 then
		camKickOffset = camKickOffset.Unit * 1.15
	end
	camRollKick = math.clamp(camRollKick, -math.rad(5.5), math.rad(5.5))
end

local function addCameraTrauma(amount: number, flashAlpha: number?)
	trauma = math.clamp(trauma + amount, 0, 1.0)
	if flashAlpha and flashAlpha > 0 then
		impactFlash.BackgroundTransparency = math.clamp(1 - flashAlpha, 0.48, 0.95)
		TweenService:Create(impactFlash, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			BackgroundTransparency = 1,
		}):Play()
	end
end

local function triggerNearbyUfoStreetCrashKickAndFoley(crashPos: Vector3)
	if isLobbyOrMenuSilenceActive() or player:GetAttribute("InsideAlienSpaceship") == true then
		return
	end
	local now = os.clock()
	if (now - lastUfoCrashEffectAt) < 0.24 then
		return
	end
	local pPos = getPlayerCenterPosition()
	local toPlayer = pPos - crashPos
	local dist = toPlayer.Magnitude
	if dist > 155 then
		return
	end
	lastUfoCrashEffectAt = now

	local atten = math.clamp(1.0 - (dist / 155), 0.24, 1.0)
	local blastDir = if dist > 0.5
		then (toPlayer.Unit + Vector3.new(0, -0.34, 0)).Unit
		else Vector3.new(0, -0.45, 0.89)
	local kickStuds = 0.24 + 0.36 * atten
	local rollDeg = 1.5 + 1.5 * atten

	addDirectionalCameraKick(blastDir, kickStuds, rollDeg, true)
	addCameraTrauma(0.24 + 0.38 * atten, 0.14 * atten)
	playProceduralSound("UFOSaucerCrash", 0.06)
end

-- Event-driven ScoutSaucer street crash watcher (catches nearby UFO crash impacts cleanly with 0 polling!)
do
	local watchedSaucers: { [Model]: { RBXScriptConnection } } = setmetatable({}, { __mode = "k" }) :: any
	local saucerTriggered: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

	local function cleanupSaucerWatch(saucer: Model)
		local conns = watchedSaucers[saucer]
		if conns then
			for _, c in ipairs(conns) do
				c:Disconnect()
			end
			watchedSaucers[saucer] = nil
		end
	end

	local function getSaucerWorldPos(saucer: Model): Vector3?
		local root = saucer.PrimaryPart or saucer:FindFirstChildWhichIsA("BasePart", true)
		return if root then root.Position else nil
	end

	local function watchPotentialScoutSaucer(inst: Instance)
		if not inst:IsA("Model") or watchedSaucers[inst] ~= nil then
			return
		end
		local isSaucer = (tostring(inst:GetAttribute("AlienArchetype") or "") == "ScoutSaucer")
			or (string.find(inst.Name, "ScoutSaucer", 1, true) ~= nil)
			or (inst:FindFirstChild("UFOScoutSaucerMesh", true) ~= nil)
		if not isSaucer then
			return
		end

		local lastPos = getSaucerWorldPos(inst)
		local conns: { RBXScriptConnection } = {}

		local function onSaucerCrashCheck()
			if saucerTriggered[inst] then
				return
			end
			local curPos = getSaucerWorldPos(inst) or lastPos
			if curPos then
				lastPos = curPos
			end
			local crashedNow = (inst:GetAttribute("CrashImpacted") == true)
				or (inst:GetAttribute("Crashed") == true)
				or (inst:GetAttribute("HasCrashed") == true)
				or (inst:GetAttribute("Destroyed") == true)
			local hp = tonumber(inst:GetAttribute("AlienHP") or inst:GetAttribute("HP"))
			if crashedNow or (hp ~= nil and hp <= 0) then
				saucerTriggered[inst] = true
				if lastPos then
					triggerNearbyUfoStreetCrashKickAndFoley(lastPos)
				end
				cleanupSaucerWatch(inst)
			end
		end

		table.insert(conns, inst.AttributeChanged:Connect(function(attr: string)
			if
				attr == "CrashImpacted"
				or attr == "Crashed"
				or attr == "HasCrashed"
				or attr == "Destroyed"
				or attr == "AlienHP"
				or attr == "HP"
			then
				onSaucerCrashCheck()
			end
		end))
		table.insert(conns, inst.AncestryChanged:Connect(function(_, parent: Instance?)
			if parent == nil then
				local hp = tonumber(inst:GetAttribute("AlienHP") or inst:GetAttribute("HP"))
				if not saucerTriggered[inst] and ((hp ~= nil and hp <= 0) or inst:GetAttribute("Destroyed") == true) then
					saucerTriggered[inst] = true
					if lastPos then
						triggerNearbyUfoStreetCrashKickAndFoley(lastPos)
					end
				end
				cleanupSaucerWatch(inst)
			end
		end))
		watchedSaucers[inst] = conns
	end

	for _, inst in ipairs(CollectionService:GetTagged("AlienMonster")) do
		watchPotentialScoutSaucer(inst)
	end
	CollectionService:GetInstanceAddedSignal("AlienMonster"):Connect(watchPotentialScoutSaucer)
end

local function beginKillCamPunch()
	local now = os.clock()
	if now - lastKillPunchAt < KILL_PUNCH_COOLDOWN then
		return
	end
	lastKillPunchAt = now
	killPunchUntil = now + KILL_PUNCH_DURATION
	player:SetAttribute("WODFovPunch", true)
	if killCamMuffle then
		killCamMuffle.Enabled = true
	end
	task.delay(KILL_PUNCH_DURATION, function()
		if os.clock() >= killPunchUntil - 0.02 then
			if killCamMuffle then
				killCamMuffle.Enabled = false
			end
			player:SetAttribute("WODFovPunch", false)
		end
	end)
end

-- Frame-0 Zero-Latency Client Predicted Impact Hook (from DestructionSmashClient)
do
	local function connectPredictedBE(be: BindableEvent)
		be.Event:Connect(function(payload: any)
			if type(payload) ~= "table" or isLobbyOrMenuSilenceActive() then
				return
			end
			if payload.Kind == "WeaponFire" then
				local wId = tostring(payload.WeaponId or "StarterBlaster")
				local style = tostring(payload.Style or "Bolt")
				local kickStuds = WEAPON_RECOIL_KICK_STUDS[wId]
				if not kickStuds then
					kickStuds = if (
						style == "Spread"
						or style == "PlasmaSplash"
						or style == "RailBeam"
						or style == "NovaBlast"
						or style == "OmegaBeam"
					)
						then 0.22
						else 0.05
				end
				local rawShotDir = if typeof(payload.ShotDir) == "Vector3" then payload.ShotDir else Vector3.new(0, 0, -1)
				local recoilWorldDir = (-rawShotDir + Vector3.new(0, 0.16, 0))
				local rollDeg = if kickStuds >= 0.18 then 0.85 else 0.0
				addDirectionalCameraKick(recoilWorldDir, kickStuds, rollDeg, true)

				if payload.HitAlien == true then
					if payload.IsScoutSaucer == true then
						playProceduralSound("UFOHullRicochet", 0.08)
					end
					if payload.IsWeakpointCrit == true then
						playProceduralSound("WeakpointCritPing", 0.05)
					end
				end
				return
			elseif payload.Kind == "AlienRam" then
				local isHeavy = (payload.IsHeavyArmor == true)
					or (tostring(payload.AlienArchetype or "") == "GoliathBrute")
					or (tostring(payload.AlienArchetype or "") == "OverlordTitanBoss")
				local impactDir = if typeof(payload.ImpactDir) == "Vector3"
					then payload.ImpactDir
					else Vector3.new(0, 0, -1)
				-- Directional physical camera compression along impact deceleration vector + 1.5..3.0 deg roll shudder
				local compressionDir = if isHeavy
					then (-impactDir + Vector3.new(0, 0.28, 0))
					else (-impactDir + Vector3.new(0, -0.22, 0))
				local kickStuds = if isHeavy then 0.56 else 0.34
				local rollShudderDeg = if isHeavy then 2.85 else 1.65
				addDirectionalCameraKick(compressionDir, kickStuds, rollShudderDeg, true)
				addCameraTrauma(tonumber(payload.Trauma) or (if isHeavy then 0.38 else 0.22), if isHeavy then 0.12 else 0.06)
				playProceduralSound(if isHeavy then "AlienHeavyArmorSlam" else "AlienBioCrunch", 0.07)
				return
			elseif payload.Kind == "UFOCrash" then
				local cPos = if typeof(payload.Position) == "Vector3" then payload.Position else getPlayerCenterPosition()
				triggerNearbyUfoStreetCrashKickAndFoley(cPos)
				return
			elseif payload.Kind == "Resist" then
				if typeof(payload.Position) == "Vector3" then
					local away = getPlayerCenterPosition() - payload.Position
					addDirectionalCameraKick(away, 0.18, 1.2, true)
				end
				addCameraTrauma(tonumber(payload.Trauma) or 0.16, 0.03)
				return
			elseif payload.Kind == "Gadget" then
				addDirectionalCameraKick(Vector3.new(0, 0.25, 1.0), 0.26, 1.1, false)
				addCameraTrauma(tonumber(payload.Trauma) or 0.30, 0.05)
				return
			end
			lastClientPredictedSmashAt = os.clock()
			local matFam = payload.MaterialFamily
			local sfxKind = classifyPropSoundKind("", matFam == "explosion", matFam)
			playProceduralSound(sfxKind, 0.08)
			addCameraTrauma(tonumber(payload.Trauma) or 0.22, 0.08)
			if typeof(payload.Position) == "Vector3" then
				local away = getPlayerCenterPosition() - payload.Position
				local reqTier = tonumber(payload.RequiredTier) or 1
				addDirectionalCameraKick(away, 0.14 + reqTier * 0.04, 0.8 + reqTier * 0.25, true)
				local predCoins = math.clamp(tonumber(payload.PredictedCoins) or 2, 1, 3)
				spawnMagnetizedGoldCoins(payload.Position, 20, predCoins, true)
			end
			if (tonumber(payload.RequiredTier) or 1) >= 3 then
				beginKillCamPunch()
			end
		end)
	end

	local existingBE = SoundService:FindFirstChild("WODClientPredictedImpact")
	if existingBE and existingBE:IsA("BindableEvent") then
		connectPredictedBE(existingBE)
	else
		SoundService.ChildAdded:Connect(function(ch: Instance)
			if ch.Name == "WODClientPredictedImpact" and ch:IsA("BindableEvent") then
				connectPredictedBE(ch)
			end
		end)
	end
end

--------------------------------------------------------------------------------
-- 5. REMOTE & ATTRIBUTE LISTENERS (`SpawnCoinBurstFX` + Zero-Prose 3D Popups)
--------------------------------------------------------------------------------
local lastCashAttr = tonumber(player:GetAttribute("Cash")) or 0
local lastLevelAttr = tonumber(player:GetAttribute("Level")) or 1
local lastServerCoinBurstAt = -10.0

player:GetAttributeChangedSignal("GateBounceAt"):Connect(function()
	if tonumber(player:GetAttribute("GateBounceAt")) then
		addCameraTrauma(0.22, 0.10)
	end
end)

player.AttributeChanged:Connect(function(attr: string)
	if attr == "Cash" then
		local nowCash = tonumber(player:GetAttribute("Cash")) or 0
		if nowCash > lastCashAttr then
			playCasinoCoinChime(nil)
		end
		lastCashAttr = nowCash
	elseif attr == "Level" then
		local nowLvl = tonumber(player:GetAttribute("Level")) or 1
		if nowLvl > lastLevelAttr then
			playOverdriveFanfare()
			addCameraTrauma(0.32, 0.20)
			spawn3DPopup(getPlayerCenterPosition(), "LV." .. tostring(nowLvl), nil, Color3.fromRGB(95, 225, 255))
		end
		lastLevelAttr = nowLvl
	end
end)

task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", 10)
	if not remotes then
		return
	end
	local function bindEvent(name: string, callback: (...any) -> ())
		local r = remotes:FindFirstChild(name)
		if r and r:IsA("RemoteEvent") then
			r.OnClientEvent:Connect(callback)
		end
	end

	-- Authoritative 3D Flying Magnet Coin Fountain (`4..12` gleaming pooled Gold Coins -> Car Roof!)
	bindEvent("SpawnCoinBurstFX", function(posOrPayload: any, countArg: any, cashArg: any, isCritArg: any)
		local inCutsceneOrHome = (player:GetAttribute("StoryCutscenePlaying") == true)
			or (player:GetAttribute("HomeMenuActive") == true)
		if inCutsceneOrHome then
			return
		end
		local originPos = getPlayerCenterPosition()
		local coinCount = 6
		local cashVal = 50
		local isCrit = (isCritArg == true)
		if type(posOrPayload) == "number" then
			cashVal = posOrPayload
			coinCount = math.clamp(math.floor(5 + cashVal / 1200), 6, 12)
		elseif typeof(posOrPayload) == "Vector3" then
			originPos = posOrPayload
			coinCount = tonumber(countArg) or 6
			cashVal = tonumber(cashArg) or 50
		elseif type(posOrPayload) == "table" then
			local p = posOrPayload.Position or posOrPayload.position
			if typeof(p) == "Vector3" then
				originPos = p
			end
			coinCount = tonumber(posOrPayload.Count or posOrPayload.CoinCount or countArg) or 6
			cashVal = tonumber(posOrPayload.Amount or posOrPayload.Cash or cashArg) or 50
			isCrit = (posOrPayload.IsCrit == true) or (posOrPayload.isCrit == true) or (isCritArg == true)
		end
		lastServerCoinBurstAt = os.clock()
		if player:GetAttribute("InCommandLobby") == true then
			playOverdriveFanfare()
			if HangarCtrl.VehicleModel then
				triggerCarRoofGoldFlash(HangarCtrl.VehicleCenterPos + Vector3.new(0, 1.8, 0), HangarCtrl.VehicleModel)
			end
			return
		end
		spawnMagnetizedGoldCoins(originPos, cashVal, math.clamp(coinCount, 4, 12), false, isCrit)
		if isCrit then
			addCameraTrauma(0.16, 0.04)
		end
	end)

	bindEvent("DamageDealt", function(worldPos: any, damageOrCash: any)
		if isLobbyOrMenuSilenceActive() then
			return
		end
		local pos = typeof(worldPos) == "Vector3" and worldPos or getPlayerCenterPosition()
		if (os.clock() - lastClientPredictedSmashAt) > 0.35 and (getPlayerCenterPosition() - pos).Magnitude > 175 then
			return
		end
		local amount = tonumber(damageOrCash) or 50
		if amount > 0 then
			spawn3DPopup(pos, "+$" .. tostring(math.floor(amount)), nil, Color3.fromRGB(110, 255, 145))
		end
		if (os.clock() - lastServerCoinBurstAt) > 0.12 then
			spawnMagnetizedGoldCoins(pos, math.max(25, amount), math.random(4, 8), false)
		end
		if (os.clock() - lastClientPredictedSmashAt) > 0.28 then
			addCameraTrauma(math.clamp(amount / 750, 0.14, 0.45), 0.08)
			playProceduralSound("MetalClatter", 0.08)
		end
	end)

	bindEvent("DestructionOccurred", function(worldPosOrPayload: any, propName: any, cashAwarded: any)
		if isLobbyOrMenuSilenceActive() then
			return
		end
		local pos = Vector3.zero
		local hasPos = false
		local cash = 50
		local propType: string = typeof(propName) == "string" and propName or ""
		local isExplosion = false
		local materialFamily: any = nil
		local requiredTier = 1

		if typeof(worldPosOrPayload) == "Vector3" then
			pos = worldPosOrPayload
			hasPos = true
			cash = tonumber(cashAwarded) or 50
		elseif type(worldPosOrPayload) == "table" then
			if typeof(worldPosOrPayload.position) == "Vector3" then
				pos = worldPosOrPayload.position
				hasPos = true
			elseif typeof(worldPosOrPayload.Position) == "Vector3" then
				pos = worldPosOrPayload.Position
				hasPos = true
			end
			cash = tonumber(worldPosOrPayload.cashEarned or worldPosOrPayload.CashReward) or 50
			local pType = worldPosOrPayload.propType or worldPosOrPayload.Type
			if typeof(pType) == "string" then
				propType = pType
			end
			materialFamily = worldPosOrPayload.materialFamily or worldPosOrPayload.MaterialFamily
			isExplosion = (worldPosOrPayload.isExplosion == true) or (worldPosOrPayload.IsExplosion == true)
			requiredTier = tonumber(worldPosOrPayload.requiredTier or worldPosOrPayload.RequiredTier) or 1
		end

		if
			(os.clock() - lastClientPredictedSmashAt) > 0.35
			and (not hasPos or (getPlayerCenterPosition() - pos).Magnitude > 175)
		then
			return
		end

		spawn3DPopup(pos, "+$" .. tostring(math.floor(cash)), nil, Color3.fromRGB(255, 215, 45))

		-- Fallback coin burst if SpawnCoinBurstFX didn't already fire on this exact smash
		if (os.clock() - lastServerCoinBurstAt) > 0.12 then
			local coinCount = math.clamp(math.floor(4 + (cash / 40)), 4, 10)
			spawnMagnetizedGoldCoins(pos, cash, coinCount, false)
		end

		if (os.clock() - lastClientPredictedSmashAt) > 0.26 then
			local lowerProp = string.lower(propType)
			local isUfoProp = string.find(lowerProp, "saucer", 1, true) ~= nil
				or string.find(lowerProp, "ufo", 1, true) ~= nil
			if isUfoProp then
				triggerNearbyUfoStreetCrashKickAndFoley(pos)
			else
				local sfxKind = classifyPropSoundKind(propType, isExplosion, materialFamily)
				addCameraTrauma(if sfxKind == "TrueExplosion" then 0.52 else 0.20, 0.08)
				playProceduralSound(sfxKind, 0.08)
				local away = getPlayerCenterPosition() - pos
				if away.Magnitude < 130 then
					addDirectionalCameraKick(
						away,
						if sfxKind == "TrueExplosion" then 0.42 else 0.18,
						if sfxKind == "TrueExplosion" then 2.2 else 1.1,
						true
					)
				end
			end
			if requiredTier >= 3 then
				beginKillCamPunch()
			end
		end
	end)

	bindEvent("StyleCallout", function(payload: any)
		if isLobbyOrMenuSilenceActive() then
			return
		end
		if type(payload) == "table" and (payload.IsOverdrive == true or payload.IsJackpotSpin == true) then
			playOverdriveFanfare()
			addCameraTrauma(0.38, 0.22)
			local pPos = getPlayerCenterPosition()
			spawn3DPopup(pPos + Vector3.new(0, 1.2, 0), "2X!", nil, Color3.fromRGB(255, 215, 40))
		end
	end)

	bindEvent("ExplosionEffect", function(worldPos: any, radius: any, effectKind: any)
		if isLobbyOrMenuSilenceActive() then
			return
		end
		if typeof(worldPos) ~= "Vector3" then
			return
		end
		local pos: Vector3 = worldPos
		local r = tonumber(radius) or 35
		local kindLower = string.lower(typeof(effectKind) == "string" and effectKind or "")
		local isAlienMiniPop = (kindLower == "alienminigroundpop")
		local isUfoCrash = string.find(kindLower, "ufo", 1, true) ~= nil
			or string.find(kindLower, "saucer", 1, true) ~= nil

		local pPos = getPlayerCenterPosition()
		local toPlayer = pPos - pos
		local dist = toPlayer.Magnitude
		if dist > 260 then
			return
		end

		if isAlienMiniPop then
			if dist <= 135 then
				local atten = math.clamp(1.0 - (dist / 135.0), 0.18, 1.0)
				spawnShapedLayer({
					name = "AlienMiniPopBass",
					soundId = "rbxasset://sounds/bass.mp3",
					volume = 0.34 * atten,
					speed = 0.88 + (math.random() - 0.5) * 0.10,
					maxDuration = 0.42,
					lowGain = 5,
					midGain = 3,
					highGain = -3,
				})
				spawnShapedLayer({
					name = "AlienMiniPopSpark",
					soundId = "rbxasset://sounds/electronicpingshort.wav",
					volume = 0.15 * atten,
					speed = 0.56 + (math.random() - 0.5) * 0.08,
					maxDuration = 0.24,
					lowGain = -2,
					midGain = 4,
					highGain = 4,
				})
			end
			if dist < 48 and not isCurrentlySeatedInVehicle() then
				local miniIntensity = math.clamp(1.0 - (dist / 48.0), 0.0, 1.0) * 0.16
				local blastDir = if dist > 0.5
					then (toPlayer.Unit + Vector3.new(0, -0.25, 0)).Unit
					else Vector3.new(0, -0.30, 0.95)
				addDirectionalCameraKick(blastDir, 0.09 * miniIntensity, 0.6 * miniIntensity, true)
			end
			return
		end

		spawn3DPopup(pos, "BOOM!", nil, Color3.fromRGB(255, 95, 45))
		local intensity = math.clamp(1 - (dist / math.max(95, r * 3.2)), 0.25, 0.92)

		if isUfoCrash then
			lastUfoCrashEffectAt = os.clock()
			playProceduralSound("UFOSaucerCrash", 0.06)
		else
			playProceduralSound("TrueExplosion", 0.06)
		end

		local blastDir = if dist > 0.5
			then (toPlayer.Unit + Vector3.new(0, -0.30, 0)).Unit
			else Vector3.new(0, -0.35, 0.94)
		addDirectionalCameraKick(blastDir, 0.22 + 0.40 * intensity, 1.5 + 1.5 * intensity, true)
		addCameraTrauma(intensity, intensity * 0.40)
	end)

	bindEvent("ChallengeCompleted", function()
		if isLobbyOrMenuSilenceActive() then
			return
		end
		playOverdriveFanfare()
	end)

	bindEvent("CameraShake", function(intensity: any)
		if isLobbyOrMenuSilenceActive() then
			return
		end
		addCameraTrauma(tonumber(intensity) or 0.35, 0.14)
	end)
end)

--------------------------------------------------------------------------------
-- 6. `[C]` VEHICLE CAMERA CYCLE, `[T]` 1ST/3RD-PERSON SHOOTER TOGGLE & SMART MOUSE-LOCK
--------------------------------------------------------------------------------
local CAMERA_MODES = { "Chase", "Wide", "Hood" }
local CAMERA_MODE_LABELS: { [string]: string } = {
	Chase = "CAM: CHASE",
	Wide = "CAM: WIDE",
	Hood = "CAM: HOOD",
}

local MODAL_GUI_NAMES = {
	"HomeMenuOverlay",
	"SettingsModalBackdrop",
	"SettingsModal",
	"SpeedShopModal",
	"CreatorModal",
	"ModalBackdrop",
	"MapModalBackdrop",
	"InteractiveIronhavenMapModal",
	"GrandFinaleVictoryModal",
	"StoryMovieOverlay",
	"SquadBoothPartyModal",
	"SquadLaunchCountdownCard",
}

local orbitYawOffset = 0.0 -- radians (vehicle chase/wide orbit)
local orbitPitchOffset = 0.0 -- radians
local lastOrbitInputAt = -10.0
local rightMouseHeld = false
local lastLobbyRightDragPos: Vector2? = nil

-- On-Foot FPS / 3rd-Person Over-the-Shoulder Shooter Look Angles
local shooterYaw = 0.0
local shooterPitch = 0.0
local hasShooterAngles = false
local wasSeatedInVehicle = false
local lastVehicleCamYaw = 0.0
local lastVehicleCamPitch = 0.0
local lastHandledExitStamp = -10.0
local activeTouchLookInput: InputObject? = nil

-- Cached modal GuiObject lookup (refreshed lazily to keep 60-FPS check zero-allocation)
local cachedModalGuiObjects: { GuiObject } = {}
local lastModalGuiCacheAt = -10.0

local function isGuiVisibleToRoot(obj: GuiObject): boolean
	local cur: Instance? = obj
	while cur and cur ~= playerGui do
		if cur:IsA("ScreenGui") then
			if cur.Enabled == false then
				return false
			end
		elseif cur:IsA("LayerCollector") then
			if cur.Enabled == false then
				return false
			end
		elseif cur:IsA("GuiObject") then
			if cur.Visible == false then
				return false
			end
		end
		cur = cur.Parent
	end
	return cur == playerGui
end

local function refreshModalGuiObjectCache(now: number)
	if (now - lastModalGuiCacheAt) < 0.45 then
		return
	end
	lastModalGuiCacheAt = now
	table.clear(cachedModalGuiObjects)
	local seenObjs: { [GuiObject]: boolean } = {}
	local hudGui = playerGui:FindFirstChild("WorldOfDestructionHUD")
	if hudGui then
		for _, squadGuiName in ipairs({ "SquadBoothPartyModal", "SquadLaunchCountdownCard" }) do
			local sqObj = hudGui:FindFirstChild(squadGuiName, true)
			if sqObj and sqObj:IsA("GuiObject") and not seenObjs[sqObj] then
				seenObjs[sqObj] = true
				table.insert(cachedModalGuiObjects, sqObj)
			end
		end
	end
	for _, modalName in ipairs(MODAL_GUI_NAMES) do
		local found = playerGui:FindFirstChild(modalName, true)
		if found and found:IsA("GuiObject") and not seenObjs[found] then
			seenObjs[found] = true
			table.insert(cachedModalGuiObjects, found)
		end
	end
end

local function isUiModalOpen(): boolean
	if
		player:GetAttribute("HomeMenuActive") == true
		or player:GetAttribute("HomeMenuCameraActive") == true
		or player:GetAttribute("StoryCutscenePlaying") == true
		or player:GetAttribute("TriggerStoryCutscene") == true
		or player:GetAttribute("StoryMoviePlaying") == true
		or player:GetAttribute("CutsceneActive") == true
		or player:GetAttribute("WODIntroCamActive") == true
		or player:GetAttribute("UIModalOpen") == true
		or player:GetAttribute("WODModalOpen_Garage") == true
		or player:GetAttribute("WODModalOpen_Map") == true
		or player:GetAttribute("WODModalOpen_Settings") == true
		or player:GetAttribute("WODModalOpen_Wardrobe") == true
		or player:GetAttribute("WODModalOpen_Guide") == true
		or player:GetAttribute("DailyRewardsModalOpen") == true
		or player:GetAttribute("FreeGiftModalOpen") == true
		or tostring(player:GetAttribute("ActiveModal") or "") ~= ""
	then
		return true
	end
	if UserInputService:GetFocusedTextBox() ~= nil or GuiService.MenuIsOpen then
		return true
	end
	refreshModalGuiObjectCache(os.clock())
	for _, obj in ipairs(cachedModalGuiObjects) do
		if obj.Parent and isGuiVisibleToRoot(obj) then
			return true
		end
	end
	return false
end

local function isAltFreeCursorHeld(): boolean
	return UserInputService:IsKeyDown(Enum.KeyCode.LeftAlt)
		or UserInputService:IsKeyDown(Enum.KeyCode.RightAlt)
end

local function unlockFreeCursor()
	if UserInputService.MouseBehavior ~= Enum.MouseBehavior.Default then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	end
	if not UserInputService.MouseIconEnabled then
		UserInputService.MouseIconEnabled = true
	end
end

if gamepadServiceInst then
	pcall(function()
		gamepadServiceInst:GetPropertyChangedSignal("GamepadCursorEnabled"):Connect(function()
			if isGamepadCursorEnabled() then
				unlockFreeCursor()
			end
		end)
	end)
end

local function applySmartMouseLockState(isSeatedNow: boolean, modalOrMenuOpen: boolean)
	local gamepadCursorOn = isGamepadCursorEnabled()
	local inCommandLobbyNow = (player:GetAttribute("InCommandLobby") == true)
	if inCommandLobbyNow or gamepadCursorOn or modalOrMenuOpen or isAltFreeCursorHeld() then
		unlockFreeCursor()
		return
	end
	if not UserInputService.MouseEnabled then
		return
	end

	if not isSeatedNow then
		-- On foot in deployed combat (First-Person & 3rd-Person OTS Shooter): lock mouse center!
		if UserInputService.MouseBehavior ~= Enum.MouseBehavior.LockCenter then
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		end
		if UserInputService.MouseIconEnabled then
			UserInputService.MouseIconEnabled = false
		end
	else
		-- Driving a vehicle: free mouse cursor unless right-mouse-orbiting
		local desiredBehavior = if rightMouseHeld
			then Enum.MouseBehavior.LockCurrentPosition
			else Enum.MouseBehavior.Default
		if UserInputService.MouseBehavior ~= desiredBehavior then
			UserInputService.MouseBehavior = desiredBehavior
		end
		if not UserInputService.MouseIconEnabled then
			UserInputService.MouseIconEnabled = true
		end
	end
end

local function normalizeOnFootCamMode(rawVal: any): string
	return if tostring(rawVal or "") == "ThirdPerson" then "ThirdPerson" else "FirstPerson"
end

local lastObservedOnFootMode = normalizeOnFootCamMode(player:GetAttribute("OnFootCameraMode"))
player:GetAttributeChangedSignal("OnFootCameraMode"):Connect(function()
	local raw = player:GetAttribute("OnFootCameraMode")
	local mode = normalizeOnFootCamMode(raw)
	if raw ~= mode then
		player:SetAttribute("OnFootCameraMode", mode)
		return
	end
	if mode ~= lastObservedOnFootMode then
		lastObservedOnFootMode = mode
		showCameraModeToast(
			if mode == "ThirdPerson" then "CAMERA: THIRD PERSON" else "CAMERA: FIRST PERSON"
		)
	end
end)

player:GetAttributeChangedSignal("InCommandLobby"):Connect(function()
	if player:GetAttribute("InCommandLobby") == true then
		unlockFreeCursor()
		trauma = 0
		return
	end
	if not isCurrentlySeatedInVehicle() then
		local char = player.Character
		local hrp = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil
		if hrp then
			local lk = hrp.CFrame.LookVector
			local flat = Vector3.new(lk.X, 0, lk.Z)
			if flat.Magnitude > 0.01 then
				local u = flat.Unit
				shooterYaw = math.atan2(-u.X, -u.Z)
			end
			shooterPitch = 0.0
			hasShooterAngles = true
		end
	end
end)

-- Instant mouse-unlock reaction the exact instant any modal/menu/cutscene/lobby attribute changes
player.AttributeChanged:Connect(function(attrName: string)
	if
		attrName == "InCommandLobby"
		or attrName == "HomeMenuActive"
		or attrName == "HomeMenuCameraActive"
		or attrName == "StoryCutscenePlaying"
		or attrName == "UIModalOpen"
		or attrName == "ActiveModal"
		or string.sub(attrName, 1, 13) == "WODModalOpen_"
	then
		if player:GetAttribute("InCommandLobby") == true or isUiModalOpen() then
			unlockFreeCursor()
		end
	end
end)

local function toggleOnFootCameraMode()
	local cur = normalizeOnFootCamMode(player:GetAttribute("OnFootCameraMode"))
	local nextMode = if cur == "FirstPerson" then "ThirdPerson" else "FirstPerson"
	player:SetAttribute("OnFootCameraMode", nextMode)
end

local function cycleCameraMode()
	local cur = tostring(player:GetAttribute("WODCameraMode") or "Chase")
	local nextMode = "Chase"
	for i, m in ipairs(CAMERA_MODES) do
		if m == cur then
			nextMode = CAMERA_MODES[(i % #CAMERA_MODES) + 1]
			break
		end
	end
	player:SetAttribute("WODCameraMode", nextMode)
	player:SetAttribute("WODCabinCam", nextMode == "Hood")
	orbitYawOffset = 0
	orbitPitchOffset = 0
	showCameraModeToast(CAMERA_MODE_LABELS[nextMode] or "CAMERA: CHASE")
end

-- Keep backwards sync if anything toggles WODCabinCam directly (e.g. [F] key in VehicleClientController)
player:GetAttributeChangedSignal("WODCabinCam"):Connect(function()
	local cab = player:GetAttribute("WODCabinCam") == true
	local cur = tostring(player:GetAttribute("WODCameraMode") or "Chase")
	if cab and cur ~= "Hood" then
		player:SetAttribute("WODCameraMode", "Hood")
		showCameraModeToast(CAMERA_MODE_LABELS.Hood)
	elseif not cab and cur == "Hood" then
		player:SetAttribute("WODCameraMode", "Chase")
		showCameraModeToast(CAMERA_MODE_LABELS.Chase)
	end
end)

-- Event-driven AlienMonster target cache for zero-allocation Gamepad/Touch rotational aiming magnetism
local trackedAlienCenterParts: { [Model]: BasePart } = setmetatable({}, { __mode = "k" }) :: any
local trackedAlienCleanupConns: { [Model]: RBXScriptConnection } = setmetatable({}, { __mode = "k" }) :: any

local function resolveAlienAimPart(alienModel: Model): BasePart?
	local torso = alienModel:FindFirstChild("UpperTorso")
		or alienModel:FindFirstChild("Torso")
		or alienModel:FindFirstChild("HumanoidRootPart")
		or alienModel.PrimaryPart
	if torso and torso:IsA("BasePart") then
		return torso
	end
	return alienModel:FindFirstChildWhichIsA("BasePart", true)
end

local function registerAlienMagnetTarget(inst: Instance)
	if not inst:IsA("Model") or trackedAlienCenterParts[inst] ~= nil then
		return
	end
	local aimPart = resolveAlienAimPart(inst)
	if aimPart then
		trackedAlienCenterParts[inst] = aimPart
	else
		task.defer(function()
			if inst.Parent then
				local deferredPart = resolveAlienAimPart(inst)
				if deferredPart then
					trackedAlienCenterParts[inst] = deferredPart
				end
			end
		end)
	end
	if not trackedAlienCleanupConns[inst] then
		trackedAlienCleanupConns[inst] = inst.AncestryChanged:Connect(function(_, parent: Instance?)
			if parent == nil then
				trackedAlienCenterParts[inst] = nil
				local c = trackedAlienCleanupConns[inst]
				if c then
					c:Disconnect()
					trackedAlienCleanupConns[inst] = nil
				end
			end
		end)
	end
end

local function unregisterAlienMagnetTarget(inst: Instance)
	if inst:IsA("Model") then
		trackedAlienCenterParts[inst] = nil
		local c = trackedAlienCleanupConns[inst]
		if c then
			c:Disconnect()
			trackedAlienCleanupConns[inst] = nil
		end
	end
end

for _, alienInst in ipairs(CollectionService:GetTagged("AlienMonster")) do
	registerAlienMagnetTarget(alienInst)
end
CollectionService:GetInstanceAddedSignal("AlienMonster"):Connect(registerAlienMagnetTarget)
CollectionService:GetInstanceRemovedSignal("AlienMonster"):Connect(unregisterAlienMagnetTarget)

local function applyRadialCubicAimStick(rawX: number, rawY: number): (number, number, number)
	local innerDz = 0.11
	local outerDz = 0.96
	local mag = math.sqrt(rawX * rawX + rawY * rawY)
	if mag <= innerDz or mag < 0.0001 then
		return 0.0, 0.0, 0.0
	end
	local norm = math.clamp((mag - innerDz) / (outerDz - innerDz), 0.0, 1.0)
	local curved = 0.65 * (norm * norm * norm) + 0.35 * norm
	local invMag = 1.0 / mag
	return (rawX * invMag) * curved, (rawY * invMag) * curved, norm
end

-- Computes smooth reticle friction (sensitivity slowdown 0.56..1.0) and gentle strafe/stick rotational
-- magnetism pull toward live AlienMonsters on Gamepad & Touch (never touches PC mouse precision!).
local function evaluateAimMagnetismAssist(
	eyeOrigin: Vector3,
	shooterRot: CFrame,
	isAds: boolean
): (number, number, number)
	local lookVec = shooterRot.LookVector
	local rightVec = shooterRot.RightVector
	local upVec = shooterRot.UpVector

	local bestWeight = 0.0
	local bestRightDot = 0.0
	local bestUpDot = 0.0

	for alienModel, centerPart in pairs(trackedAlienCenterParts) do
		if not alienModel.Parent or not centerPart.Parent then
			trackedAlienCenterParts[alienModel] = nil
		elseif alienModel:GetAttribute("Destroyed") ~= true then
			local hp = tonumber(alienModel:GetAttribute("AlienHP") or alienModel:GetAttribute("HP"))
			if hp == nil or hp > 0 then
				local toTarget = centerPart.Position - eyeOrigin
				local distSq = toTarget.X * toTarget.X + toTarget.Y * toTarget.Y + toTarget.Z * toTarget.Z
				if distSq >= 2.25 and distSq <= (165.0 * 165.0) then
					local dist = math.sqrt(distSq)
					local dir = toTarget / dist
					local fwdDot = lookVec:Dot(dir)
					if fwdDot > 0.988 then
						local angleRad = math.acos(math.clamp(fwdDot, -1.0, 1.0))
						local coneRad = math.clamp(math.atan2(3.5, dist) + math.rad(2.2), math.rad(2.8), math.rad(7.4))
						if angleRad <= coneRad then
							local normErr = angleRad / coneRad
							local w = 1.0 - (normErr * normErr)
							if w > bestWeight then
								bestWeight = w
								bestRightDot = rightVec:Dot(dir)
								bestUpDot = upVec:Dot(dir)
							end
						end
					end
				end
			end
		end
	end

	if player:GetAttribute("WeaponTargetLocked") == true and bestWeight < 0.65 then
		bestWeight = math.max(bestWeight, 0.55)
	end

	if bestWeight <= 0.001 then
		return 1.0, 0.0, 0.0
	end

	local maxSlowdown = if isAds then 0.44 else 0.36
	local frictionScale = 1.0 - bestWeight * maxSlowdown
	local pullGain = (if isAds then 0.82 else 0.64) * bestWeight
	-- Negative rightDot decreases shooterYaw (turns camera right toward +RightVector); positive upDot increases shooterPitch
	local pullYawRate = -bestRightDot * pullGain
	local pullPitchRate = bestUpDot * (pullGain * 0.65)
	return frictionScale, pullYawRate, pullPitchRate
end

local function applyShooterLookDelta(deltaX: number, deltaY: number, isTouchDrag: boolean?)
	local sens = math.clamp(tonumber(player:GetAttribute("CameraSensitivity")) or 1.0, 0.15, 4.0)
	local isAds = (player:GetAttribute("IsAimingDownSights") == true)
	local adsScale = if isAds then 0.72 else 1.0
	local frictionScale = 1.0
	if isTouchDrag == true and player:GetAttribute("InCommandLobby") ~= true then
		local char = player.Character
		local hrp = if char then (char:FindFirstChild("HumanoidRootPart") :: BasePart?) else nil
		if hrp then
			local curRot = CFrame.Angles(0, shooterYaw, 0) * CFrame.Angles(shooterPitch, 0, 0)
			local fScale, pullYaw, pullPitch = evaluateAimMagnetismAssist(
				hrp.Position + Vector3.new(0, 1.65, 0),
				curRot,
				isAds
			)
			frictionScale = fScale
			local dragMag = math.clamp((math.abs(deltaX) + math.abs(deltaY)) / 14.0, 0.0, 1.0)
			if dragMag > 0.04 then
				shooterYaw += pullYaw * 0.016 * dragMag
				shooterPitch += pullPitch * 0.014 * dragMag
			end
		end
	end
	local maxUpPitch = if player:GetAttribute("BeingAbductedByUFO") == true then math.rad(87) else math.rad(82)
	shooterYaw -= deltaX * 0.0042 * sens * adsScale * frictionScale
	if shooterYaw > math.pi or shooterYaw < -math.pi then
		shooterYaw = ((shooterYaw + math.pi) % (math.pi * 2)) - math.pi
	end
	shooterPitch = math.clamp(
		shooterPitch - deltaY * 0.0036 * sens * adsScale * frictionScale,
		math.rad(-82),
		maxUpPitch
	)
	hasShooterAngles = true
	;(shared :: any).WODLocalShooterYaw = shooterYaw
	;(shared :: any).WODLocalShooterPitch = shooterPitch
end

-- Allow dragging on the Touch FIRE button to aim smoothly while shooting in both 1st and 3rd person!
;(shared :: any).WODApplyTouchFireLookDelta = function(dx: number, dy: number)
	if not isCurrentlySeatedInVehicle() and not isUiModalOpen() then
		applyShooterLookDelta(dx * 1.25, dy * 1.15, true)
	end
end

local MIN_ONFOOT_ZOOM = 0.52
local MAX_ONFOOT_ZOOM = 2.65
local MIN_VEHICLE_ZOOM = 0.56
local MAX_VEHICLE_ZOOM = 2.20
local onFootThirdPersonZoom = 1.0
local smoothOnFootZoom = 1.0
local vehicleChaseZoom = 1.0
local smoothVehicleZoom = 1.0
local lastPinchActiveClock = -10.0
local pinchSessionActive = false
local pinchBaseOnFootZoom = 1.0
local pinchBaseVehicleZoom = 1.0

local function isThirdPersonZoomAllowed(): boolean
	if isUiModalOpen() or HangarCtrl.IsActive() then
		return false
	end
	if isCurrentlySeatedInVehicle() then
		local curVehMode = tostring(player:GetAttribute("WODCameraMode") or "Chase")
		return curVehMode ~= "Hood"
	end
	if player:GetAttribute("InCommandLobby") == true then
		return true
	end
	return normalizeOnFootCamMode(player:GetAttribute("OnFootCameraMode")) == "ThirdPerson"
end

player:SetAttribute("WODThirdPersonZoom", 1.0)
player:GetAttributeChangedSignal("WODSetThirdPersonZoom"):Connect(function()
	local req = tonumber(player:GetAttribute("WODSetThirdPersonZoom"))
	if req and isThirdPersonZoomAllowed() then
		if isCurrentlySeatedInVehicle() then
			vehicleChaseZoom = math.clamp(req, MIN_VEHICLE_ZOOM, MAX_VEHICLE_ZOOM)
			player:SetAttribute("WODThirdPersonZoom", vehicleChaseZoom)
		else
			onFootThirdPersonZoom = math.clamp(req, MIN_ONFOOT_ZOOM, MAX_ONFOOT_ZOOM)
			player:SetAttribute("WODThirdPersonZoom", onFootThirdPersonZoom)
		end
	end
end)

local TOUCH_CLUSTER_NAMES = { "TouchDriveCluster", "TouchShootCluster" }

local function isTouchInControlOrJoystickZone(screenPos: Vector2): boolean
	local cam = Workspace.CurrentCamera
	local vp = if cam and cam.ViewportSize.X > 0 then cam.ViewportSize else Vector2.new(1024, 768)
	-- Exclude bottom-left movement / steering thumbstick quadrant so walking + aiming NEVER counts as a pinch!
	if screenPos.X < vp.X * 0.40 and screenPos.Y > vp.Y * 0.42 then
		return true
	end
	local inset = GuiService:GetGuiInset()
	for qIdx = 1, 2 do
		local qX = screenPos.X
		local qY = if qIdx == 1 then screenPos.Y else math.max(0, screenPos.Y - inset.Y)
		local okHits, hits = pcall(function()
			return playerGui:GetGuiObjectsAtPosition(qX, qY)
		end)
		if okHits and hits then
			for _, obj in ipairs(hits) do
				if obj:IsA("GuiButton") and isGuiVisibleToRoot(obj) then
					return true
				end
			end
		end
	end
	local ctrlGui = playerGui:FindFirstChild("WorldOfDestructionTouchGui") or playerGui:FindFirstChild("CrossPlatformControlsGui")
	if ctrlGui and ctrlGui:IsA("ScreenGui") and ctrlGui.Enabled then
		local testX = screenPos.X
		local testY = screenPos.Y
		for _, clusterName in ipairs(TOUCH_CLUSTER_NAMES) do
			local cluster = ctrlGui:FindFirstChild(clusterName)
			if cluster and cluster:IsA("GuiObject") and cluster.Visible then
				for _, child in ipairs(cluster:GetChildren()) do
					if child:IsA("GuiButton") and child.Visible then
						local ap = child.AbsolutePosition
						local as = child.AbsoluteSize
						local pad = 12
						if
							(testX >= ap.X - pad and testX <= ap.X + as.X + pad and testY >= ap.Y - pad and testY <= ap.Y + as.Y + pad)
							or (
								testX >= ap.X + inset.X - pad
								and testX <= ap.X + inset.X + as.X + pad
								and testY >= ap.Y + inset.Y - pad
								and testY <= ap.Y + inset.Y + as.Y + pad
							)
						then
							return true
						end
					end
				end
			end
		end
	end
	return false
end

-- Strictly zoom ONLY within Third Person (or 3rd-person Driving Chase/Wide); NEVER switches between 1st and 3rd person!
local function applyPinchScaleToThirdPersonZoom(scale: number)
	if not isThirdPersonZoomAllowed() then
		return
	end
	local safeScale = math.clamp(scale, 0.22, 4.5)
	if isCurrentlySeatedInVehicle() then
		vehicleChaseZoom = math.clamp(pinchBaseVehicleZoom / safeScale, MIN_VEHICLE_ZOOM, MAX_VEHICLE_ZOOM)
		player:SetAttribute("WODThirdPersonZoom", vehicleChaseZoom)
	else
		onFootThirdPersonZoom = math.clamp(pinchBaseOnFootZoom / safeScale, MIN_ONFOOT_ZOOM, MAX_ONFOOT_ZOOM)
		player:SetAttribute("WODThirdPersonZoom", onFootThirdPersonZoom)
	end
end

UserInputService.TouchPinch:Connect(function(touchPositions: { any }, scale: number, _velocity: number, state: Enum.UserInputState, _gameProcessed: boolean)
	if not isThirdPersonZoomAllowed() then
		pinchSessionActive = false
		return
	end
	if state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
		pinchSessionActive = false
		return
	end
	if #touchPositions < 2 then
		return
	end
	local pA = touchPositions[1]
	local pB = touchPositions[2]
	if typeof(pA) == "Vector2" and typeof(pB) == "Vector2" then
		if isTouchInControlOrJoystickZone(pA) or isTouchInControlOrJoystickZone(pB) then
			return
		end
	end
	if
		player:GetAttribute("TouchFireWeapon") == true
		or player:GetAttribute("TouchThrottle") == true
		or player:GetAttribute("TouchBrake") == true
		or player:GetAttribute("TouchNitro") == true
	then
		return
	end

	local now = os.clock()
	if state == Enum.UserInputState.Begin or not pinchSessionActive or (now - lastPinchActiveClock) > 0.25 then
		pinchSessionActive = true
		activeTouchLookInput = nil
		pinchBaseOnFootZoom = onFootThirdPersonZoom
		pinchBaseVehicleZoom = vehicleChaseZoom
	end
	lastPinchActiveClock = now
	applyPinchScaleToThirdPersonZoom(scale)
end)

UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		rightMouseHeld = true
		lastLobbyRightDragPos = Vector2.new(input.Position.X, input.Position.Y)
	elseif input.UserInputType == Enum.UserInputType.Touch and not processed then
		local cam = Workspace.CurrentCamera
		if
			cam
			and (
				HangarCtrl.IsOrbitAllowed()
				or (
					input.Position.X >= cam.ViewportSize.X * 0.40
					and not isCurrentlySeatedInVehicle()
					and not isUiModalOpen()
				)
			)
		then
			activeTouchLookInput = input
		end
	end
	if processed or UserInputService:GetFocusedTextBox() then
		return
	end
	if input.KeyCode == Enum.KeyCode.T then
		if not isCurrentlySeatedInVehicle() and not isUiModalOpen() then
			toggleOnFootCameraMode()
		end
	elseif input.KeyCode == Enum.KeyCode.C then
		if isCurrentlySeatedInVehicle() and not isUiModalOpen() then
			cycleCameraMode()
		end
	end
end)

UserInputService.InputEnded:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		rightMouseHeld = false
		lastLobbyRightDragPos = nil
	elseif input == activeTouchLookInput then
		activeTouchLookInput = nil
	end
end)

UserInputService.InputChanged:Connect(function(input: InputObject)
	if input.UserInputType == Enum.UserInputType.MouseWheel then
		-- Zoom with MouseWheel ONLY when already in Third Person (never switches between 1st and 3rd person!)
		if isThirdPersonZoomAllowed() then
			local wheelStep = -input.Position.Z * 0.14
			if math.abs(wheelStep) > 0.001 then
				if isCurrentlySeatedInVehicle() then
					vehicleChaseZoom = math.clamp(vehicleChaseZoom + wheelStep, MIN_VEHICLE_ZOOM, MAX_VEHICLE_ZOOM)
					player:SetAttribute("WODThirdPersonZoom", vehicleChaseZoom)
				else
					onFootThirdPersonZoom = math.clamp(onFootThirdPersonZoom + wheelStep, MIN_ONFOOT_ZOOM, MAX_ONFOOT_ZOOM)
					player:SetAttribute("WODThirdPersonZoom", onFootThirdPersonZoom)
				end
			end
		end
	elseif input.UserInputType == Enum.UserInputType.MouseMovement then
		if isGamepadCursorEnabled() then
			return
		end
		if isCurrentlySeatedInVehicle() then
			if rightMouseHeld and not isUiModalOpen() then
				orbitYawOffset = math.clamp(orbitYawOffset - input.Delta.X * 0.0055, -math.rad(165), math.rad(165))
				orbitPitchOffset = math.clamp(orbitPitchOffset + input.Delta.Y * 0.0042, -math.rad(12), math.rad(28))
				lastOrbitInputAt = os.clock()
			end
		elseif player:GetAttribute("InCommandLobby") == true then
			-- In Sky Command Lobby: right-mouse drag orbits +-35 deg in 3D Hangar Showcase, or orbits shooter camera in Walk Mode
			if rightMouseHeld and (HangarCtrl.IsOrbitAllowed() or (not HangarCtrl.IsActive() and not isUiModalOpen())) then
				local curPos = Vector2.new(input.Position.X, input.Position.Y)
				local dx = input.Delta.X
				local dy = input.Delta.Y
				if math.abs(dx) < 0.001 and math.abs(dy) < 0.001 and lastLobbyRightDragPos ~= nil then
					dx = curPos.X - lastLobbyRightDragPos.X
					dy = curPos.Y - lastLobbyRightDragPos.Y
				end
				lastLobbyRightDragPos = curPos
				if math.abs(dx) > 0.001 or math.abs(dy) > 0.001 then
					if HangarCtrl.IsActive() then
						HangarCtrl.AddOrbitDelta(-dx * 0.0048)
					else
						applyShooterLookDelta(dx, dy)
					end
				end
			else
				lastLobbyRightDragPos = nil
			end
		elseif not isUiModalOpen() and (not isAltFreeCursorHeld() or rightMouseHeld) then
			applyShooterLookDelta(input.Delta.X, input.Delta.Y)
		end
	elseif input == activeTouchLookInput and input.UserInputType == Enum.UserInputType.Touch then
		if
			(os.clock() - lastPinchActiveClock) >= 0.10
			and not isCurrentlySeatedInVehicle()
			and (HangarCtrl.IsOrbitAllowed() or (not HangarCtrl.IsActive() and not isUiModalOpen()))
		then
			if HangarCtrl.IsActive() then
				HangarCtrl.AddOrbitDelta(-input.Delta.X * 0.0052)
			else
				applyShooterLookDelta(input.Delta.X * 1.35, input.Delta.Y * 1.25, true)
			end
		end
	end
end)

--------------------------------------------------------------------------------
-- 7. SINGLE-PASS CAMERA CONTROLLER (`Scriptable` FPS, 3rd-Person OTS, Driving & Home)
--------------------------------------------------------------------------------
local sirenPhase = 0.0
local smoothCamPos = Vector3.new(0, 12, 24)
local smoothLookTarget = Vector3.new(0, 3, 0)
local smoothVehicleFocusPos = Vector3.zero
local smoothVehicleLookVec = Vector3.new(0, 0, -1)
local smoothVehicleCamYaw = 0.0
local smoothVehicleCamPitch = 0.0
local filteredVehiclePitch = 0.0
local smoothVehicleWallDist = 20.0
local hasSmoothVehicleWallDist = false
local smoothOtsCamPos = Vector3.new(0, 8, 12)
local smoothOtsDist = 6.6
local hasSmoothCam = false
local hasSmoothVehicleFocus = false
local hasSmoothOtsCam = false
local scriptOwnsCameraType = false
local shooterAutoRotateHum: Humanoid? = nil
local gamepadOuterTurnBoost = 0.0

-- Seamless 0.22s Exponential Vehicle <-> On-Foot & FPS <-> TPS Camera Transition State
local VEHICLE_TRANSITION_DURATION = 0.22
local MODE_TRANSITION_DURATION = 0.18
local prevCamTransitionContext = ""
local lastBaseCamCF: CFrame? = nil
local camTransitionActive = false
local camTransitionStartAt = -10.0
local camTransitionDuration = VEHICLE_TRANSITION_DURATION
local camTransitionDeltaOffset0 = Vector3.zero
local camTransitionFromRot = CFrame.identity
local camTransitionNeedsOffsetInit = false
local camTransitionSavedWorldCF = CFrame.identity

-- UFO Tractor-Beam Ascent & Sealed Alien Spaceship Interior Camera State
local INDOOR_SPACESHIP_MAX_ZOOM = 14.0
local currentTractorBeamFovSwell = 0.0
local currentEscapeDropFovSwell = 0.0
local savedUserMaxZoomDistance = if player.CameraMaxZoomDistance > (INDOOR_SPACESHIP_MAX_ZOOM + 0.5)
	then player.CameraMaxZoomDistance
	else 128.0
local spaceshipZoomClampActive = false
local lastPublishedEffectiveFps: boolean? = nil

local function syncIndoorSpaceshipZoomBounds(insideSpaceshipNow: boolean)
	if insideSpaceshipNow then
		if not spaceshipZoomClampActive then
			if player.CameraMaxZoomDistance > (INDOOR_SPACESHIP_MAX_ZOOM + 0.5) then
				savedUserMaxZoomDistance = player.CameraMaxZoomDistance
			end
			spaceshipZoomClampActive = true
		end
		if player.CameraMaxZoomDistance > INDOOR_SPACESHIP_MAX_ZOOM then
			player.CameraMaxZoomDistance = INDOOR_SPACESHIP_MAX_ZOOM
		end
	elseif spaceshipZoomClampActive then
		spaceshipZoomClampActive = false
		player.CameraMaxZoomDistance = savedUserMaxZoomDistance
	end
end

syncIndoorSpaceshipZoomBounds(player:GetAttribute("InsideAlienSpaceship") == true)
player:GetAttributeChangedSignal("InsideAlienSpaceship"):Connect(function()
	syncIndoorSpaceshipZoomBounds(player:GetAttribute("InsideAlienSpaceship") == true)
end)

-- Cached LocalPlayer.Character BaseParts for instant First-Person LocalTransparencyModifier = 1 / 0
local trackedCharModel: Model? = nil
local trackedCharParts: { BasePart } = {}
local trackedCharConns: { RBXScriptConnection } = {}
local charPartsHiddenForFps = false

local thirdPersonRayParams = RaycastParams.new()
thirdPersonRayParams.FilterType = Enum.RaycastFilterType.Exclude
thirdPersonRayParams.IgnoreWater = true

local function restoreShooterAutoRotate()
	if shooterAutoRotateHum then
		if shooterAutoRotateHum.Parent then
			shooterAutoRotateHum.AutoRotate = true
		end
		shooterAutoRotateHum = nil
	end
end

local function bindCharacterTransparencyCache(char: Model?)
	if char == trackedCharModel then
		return
	end
	for _, c in ipairs(trackedCharConns) do
		c:Disconnect()
	end
	table.clear(trackedCharConns)
	for _, p in ipairs(trackedCharParts) do
		if p.Parent then
			p.LocalTransparencyModifier = 0
		end
	end
	table.clear(trackedCharParts)
	trackedCharModel = char
	charPartsHiddenForFps = false

	if not char then
		return
	end

	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("BasePart") then
			table.insert(trackedCharParts, desc)
		end
	end

	table.insert(trackedCharConns, char.DescendantAdded:Connect(function(desc: Instance)
		if desc:IsA("BasePart") then
			table.insert(trackedCharParts, desc)
			if charPartsHiddenForFps then
				desc.LocalTransparencyModifier = 1
			end
		end
	end))
end

local function setCharacterFirstPersonHidden(hideNow: boolean, char: Model?)
	bindCharacterTransparencyCache(char)
	if hideNow then
		charPartsHiddenForFps = true
		for i = #trackedCharParts, 1, -1 do
			local p = trackedCharParts[i]
			if p.Parent then
				if p.LocalTransparencyModifier ~= 1 then
					p.LocalTransparencyModifier = 1
				end
			else
				table.remove(trackedCharParts, i)
			end
		end
	elseif charPartsHiddenForFps then
		charPartsHiddenForFps = false
		for i = #trackedCharParts, 1, -1 do
			local p = trackedCharParts[i]
			if p.Parent then
				p.LocalTransparencyModifier = 0
			else
				table.remove(trackedCharParts, i)
			end
		end
	end
end

player.CharacterAdded:Connect(function(newChar: Model)
	hasShooterAngles = false
	hasSmoothOtsCam = false
	restoreShooterAutoRotate()
	bindCharacterTransparencyCache(newChar)
end)

local NON_COLLIDE_CAMERA_VFX_FOLDERS = {
	"WODClientDebris",
	"WODWeaponVFX",
	"WODClientMagnetCoins",
	"WoDDebris",
	"WODFloatingPopups",
}

local thirdPersonFilterBuffer: { Instance } = {}
local cachedTpFilterChar: Model? = nil
local cachedTpFilterVeh: Model? = nil
local cachedTpFilterCam: Camera? = nil
local lastTpFilterRefreshAt = -10.0

local function refreshThirdPersonRayFilter(char: Model?, extraIgnoreModel: Model?)
	local now = os.clock()
	local curCam = Workspace.CurrentCamera
	if
		char == cachedTpFilterChar
		and extraIgnoreModel == cachedTpFilterVeh
		and curCam == cachedTpFilterCam
		and (now - lastTpFilterRefreshAt) < 0.75
	then
		return
	end
	cachedTpFilterChar = char
	cachedTpFilterVeh = extraIgnoreModel
	cachedTpFilterCam = curCam
	lastTpFilterRefreshAt = now

	table.clear(thirdPersonFilterBuffer)
	if char then
		table.insert(thirdPersonFilterBuffer, char)
	end
	if extraIgnoreModel then
		table.insert(thirdPersonFilterBuffer, extraIgnoreModel)
	end
	if curCam then
		table.insert(thirdPersonFilterBuffer, curCam)
	end
	for _, folderName in ipairs(NON_COLLIDE_CAMERA_VFX_FOLDERS) do
		local f = Workspace:FindFirstChild(folderName)
		if f then
			table.insert(thirdPersonFilterBuffer, f)
		end
	end
	thirdPersonRayParams.FilterDescendantsInstances = thirdPersonFilterBuffer
end

-- Smooth Spherecast + Raycast pullback that respects structural indoor glass/ceilings/walls
-- inside AlienMothershipInterior (BellyViewportGlass Transparency = 0.55!) and LeoCitySafeShelters!
local function castThirdPersonCameraWallPullback(
	pivotPos: Vector3,
	desiredPos: Vector3,
	char: Model?,
	extraIgnoreModel: Model?
): Vector3
	local span = desiredPos - pivotPos
	local totalDist = span.Magnitude
	if totalDist < 0.25 then
		return desiredPos
	end

	refreshThirdPersonRayFilter(char, extraIgnoreModel)

	local dir = span / totalDist
	local curOrigin = pivotPos
	local remDist = totalDist
	local traveled = 0.0
	local sphereRadius = 0.36

	for _ = 1, 5 do
		if remDist <= 0.15 then
			break
		end
		local hit = Workspace:Spherecast(curOrigin, sphereRadius, dir * remDist, thirdPersonRayParams)
		if not hit then
			hit = Workspace:Raycast(curOrigin, dir * remDist, thirdPersonRayParams)
		end
		if not hit then
			return desiredPos
		end
		local inst = hit.Instance
		local skipObstacle = false
		if inst ~= Workspace.Terrain and inst:IsA("BasePart") then
			if
				inst.CanCollide == false
				or inst.Material == Enum.Material.ForceField
				or inst.Transparency >= 0.90
			then
				skipObstacle = true
			end
		end
		if skipObstacle then
			local step = math.max(0.22, hit.Distance + 0.24)
			curOrigin += dir * step
			traveled += step
			remDist -= step
		else
			local hitDistFromPivot = traveled + hit.Distance
			local pulledDist = math.max(0.85, hitDistFromPivot - 0.32)
			local candidatePos = pivotPos + dir * pulledDist
			-- Push slightly off the hit surface normal so angled ceiling/bulkhead corners never clip near-plane
			if hit.Normal.Magnitude > 0.5 then
				local surfaceGap = (candidatePos - hit.Position):Dot(hit.Normal)
				if surfaceGap < 0.38 then
					candidatePos += hit.Normal * (0.38 - surfaceGap)
				end
			end
			return candidatePos
		end
	end

	return desiredPos
end

local OCCLUSION_CACHE_MOVE_THRESH_SQ = 0.40 * 0.40
local OCCLUSION_CACHE_MAX_AGE = 0.05
local OCCLUSION_TARGET_ALPHA = 0.86
local OCCLUSION_FADE_OUT_SPEED = 18.0
local OCCLUSION_FADE_IN_SPEED = 12.0

local occludedTargetSet: { [BasePart]: boolean } = {}
local occludedCurrentAlpha: { [BasePart]: number } = {}
local occlusionFilterBuffer: { Instance } = {}
local cachedOccFilterVeh: Model? = nil
local cachedOccFilterChar: Model? = nil
local cachedOccFilterCam: Camera? = nil
local lastOccFilterRefreshAt = -10.0

local hasOcclusionQueryCache = false
local lastOcclusionQueryPos = Vector3.new(0, -9999, 0)
local lastOcclusionQueryAt = -10.0
local lastOcclusionVehicleModel: Model? = nil

local cameraOverlapParams = OverlapParams.new()
cameraOverlapParams.FilterType = Enum.RaycastFilterType.Exclude

local function releaseOccludedTargetsSmooth()
	if next(occludedTargetSet) ~= nil then
		table.clear(occludedTargetSet)
	end
	hasOcclusionQueryCache = false
end

local function clearOccludedParts()
	table.clear(occludedTargetSet)
	for prevPart in pairs(occludedCurrentAlpha) do
		if prevPart.Parent and not (charPartsHiddenForFps and trackedCharModel and prevPart:IsDescendantOf(trackedCharModel)) then
			prevPart.LocalTransparencyModifier = 0
		end
	end
	table.clear(occludedCurrentAlpha)
	hasOcclusionQueryCache = false
end

local function stepCameraOcclusionFades(dt: number, char: Model?, vehicleModel: Model?)
	if next(occludedCurrentAlpha) == nil then
		return
	end
	local fadeToTransparentAlpha = 1.0 - math.exp(-OCCLUSION_FADE_OUT_SPEED * dt)
	local fadeToOpaqueAlpha = 1.0 - math.exp(-OCCLUSION_FADE_IN_SPEED * dt)

	for part, curAlpha in pairs(occludedCurrentAlpha) do
		if not part.Parent then
			occludedCurrentAlpha[part] = nil
			occludedTargetSet[part] = nil
		elseif
			(char and part:IsDescendantOf(char))
			or (vehicleModel and part:IsDescendantOf(vehicleModel))
		then
			if not (charPartsHiddenForFps and char and part:IsDescendantOf(char)) then
				part.LocalTransparencyModifier = 0
			end
			occludedCurrentAlpha[part] = nil
			occludedTargetSet[part] = nil
		elseif occludedTargetSet[part] then
			local nextAlpha = curAlpha + (OCCLUSION_TARGET_ALPHA - curAlpha) * fadeToTransparentAlpha
			occludedCurrentAlpha[part] = nextAlpha
			part.LocalTransparencyModifier = nextAlpha
		else
			local nextAlpha = curAlpha * (1.0 - fadeToOpaqueAlpha)
			if nextAlpha <= 0.008 then
				part.LocalTransparencyModifier = 0
				occludedCurrentAlpha[part] = nil
			else
				occludedCurrentAlpha[part] = nextAlpha
				part.LocalTransparencyModifier = nextAlpha
			end
		end
	end
end

local function isGroundOrRoadPart(part: BasePart): boolean
	local name = part.Name
	if
		name == "Baseplate"
		or name == "Road"
		or name == "Sidewalk"
		or name == "Crosswalk"
		or name == "Ground"
		or name == "PlazaFloor"
		or name == "Ocean"
		or name == "Grass"
		or name == "Terrain"
	then
		return true
	end
	if part.Size.Y <= 2.6 and part.Position.Y <= 2.2 and (part.Size.X >= 24 or part.Size.Z >= 24) then
		return true
	end
	return false
end

local function resolveSeatedVehicleRoot(char: Model?, humanoid: Humanoid?, fallbackRoot: BasePart?): (BasePart?, Model?)
	if humanoid and humanoid.SeatPart then
		local vehModel = humanoid.SeatPart:FindFirstAncestorOfClass("Model")
		if vehModel then
			local chassis = vehModel.PrimaryPart or (vehModel:FindFirstChild("Chassis") :: BasePart?)
			if chassis then
				return chassis, vehModel
			end
		end
		return humanoid.SeatPart, vehModel
	end
	return fallbackRoot, nil
end

local function markCandidatePartOccluded(
	part: BasePart,
	curCam: Camera?,
	vehicleModel: Model?,
	char: Model?
)
	if part.Transparency >= 0.92 or isGroundOrRoadPart(part) then
		return
	end
	if curCam and part:IsDescendantOf(curCam) then
		return
	end
	if vehicleModel and part:IsDescendantOf(vehicleModel) then
		return
	end
	if char and part:IsDescendantOf(char) then
		return
	end
	occludedTargetSet[part] = true
	if occludedCurrentAlpha[part] == nil then
		occludedCurrentAlpha[part] = 0.0
	end
end

-- Cached broadphase Anti-Occlusion: skips 150k-part GetPartBoundsInRadius/InBox when camPos moves < 0.40 studs
-- AND < 0.05s elapsed, and smoothly lerps LocalTransparencyModifier so pillars/trees fade without popping or tablet lag!
local function runCameraAntiOcclusionPass(
	camPos: Vector3,
	vehicleRoot: BasePart?,
	vehicleModel: Model?,
	char: Model?,
	now: number,
	dt: number
)
	local curCam = Workspace.CurrentCamera
	local deltaPos = camPos - lastOcclusionQueryPos
	local movedDistSq = deltaPos.X * deltaPos.X + deltaPos.Y * deltaPos.Y + deltaPos.Z * deltaPos.Z
	local elapsed = now - lastOcclusionQueryAt

	local useCachedBroadphase = hasOcclusionQueryCache
		and (vehicleModel == lastOcclusionVehicleModel)
		and (movedDistSq < OCCLUSION_CACHE_MOVE_THRESH_SQ)
		and (elapsed < OCCLUSION_CACHE_MAX_AGE)

	if not useCachedBroadphase then
		hasOcclusionQueryCache = true
		lastOcclusionQueryPos = camPos
		lastOcclusionQueryAt = now
		lastOcclusionVehicleModel = vehicleModel

		if
			vehicleModel ~= cachedOccFilterVeh
			or char ~= cachedOccFilterChar
			or curCam ~= cachedOccFilterCam
			or (now - lastOccFilterRefreshAt) >= 0.75
		then
			cachedOccFilterVeh = vehicleModel
			cachedOccFilterChar = char
			cachedOccFilterCam = curCam
			lastOccFilterRefreshAt = now

			table.clear(occlusionFilterBuffer)
			if vehicleModel then
				table.insert(occlusionFilterBuffer, vehicleModel)
			end
			if char then
				table.insert(occlusionFilterBuffer, char)
			end
			if curCam then
				table.insert(occlusionFilterBuffer, curCam)
			end
			for _, folderName in ipairs(NON_COLLIDE_CAMERA_VFX_FOLDERS) do
				local f = Workspace:FindFirstChild(folderName)
				if f then
					table.insert(occlusionFilterBuffer, f)
				end
			end
			cameraOverlapParams.FilterDescendantsInstances = occlusionFilterBuffer
		end

		table.clear(occludedTargetSet)

		local nearbyParts = Workspace:GetPartBoundsInRadius(camPos, 8.5, cameraOverlapParams)
		for _, part in ipairs(nearbyParts) do
			markCandidatePartOccluded(part, curCam, vehicleModel, char)
		end

		if vehicleRoot then
			local toCar = vehicleRoot.Position - camPos
			local dist = toCar.Magnitude
			if dist > 3.0 then
				local midPos = camPos + toCar * 0.45
				local boxCF = CFrame.lookAt(midPos, vehicleRoot.Position)
				local losParts = Workspace:GetPartBoundsInBox(
					boxCF,
					Vector3.new(5.0, 4.2, math.max(2.0, dist - 4.5)),
					cameraOverlapParams
				)
				for _, part in ipairs(losParts) do
					markCandidatePartOccluded(part, curCam, vehicleModel, char)
				end
			end
		end
	end

	stepCameraOcclusionFades(dt, char, vehicleModel)
end

local lastStepClock = os.clock()

RunService:BindToRenderStep("WODSingleCameraController", Enum.RenderPriority.Camera.Value + 1, function()
	local now = os.clock()
	local dt = math.clamp(now - lastStepClock, 1 / 240, 0.1)
	lastStepClock = now

	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end

	noiseClock += dt * 28
	sirenPhase += dt * 8.5

	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = char and char:FindFirstChildOfClass("Humanoid")

	local isSeatedInVehicle = (humanoid ~= nil and (humanoid.Sit or humanoid.SeatPart ~= nil))
		or (player:GetAttribute("IsDriving") == true)
		or (player:GetAttribute("InVehicle") == true)

	local speedMph = if isSeatedInVehicle then (tonumber(player:GetAttribute("VehicleSpeedMPH") or player:GetAttribute("SpeedMPH")) or 0) else 0
	lastSpeed = speedMph

	-- 1. SOLE OWNER OF cam.FieldOfView (Vehicle Speed/Nitro vs Start Screen vs On-Foot Hip/Sprint/ADS -- zero fight!)
	local introCamActive = (player:GetAttribute("WODIntroCamActive") == true)
		or (player:GetAttribute("StoryCutscenePlaying") == true)
	local inHomeMenu = (player:GetAttribute("HomeMenuActive") == true)
		or (player:GetAttribute("HomeMenuCameraActive") == true)
	local uiModalOpen = inHomeMenu or introCamActive or isUiModalOpen()

	applySmartMouseLockState(isSeatedInVehicle, uiModalOpen)

	local camMode = tostring(player:GetAttribute("WODCameraMode") or "Chase")
	local inCommandLobby = (player:GetAttribute("InCommandLobby") == true)
	local hangarWalkMode = (player:GetAttribute("HangarWalkMode") == true)
	local inHangarShowcase = inCommandLobby and (not hangarWalkMode) and (not introCamActive)
	local beingAbductedByUFO = (player:GetAttribute("BeingAbductedByUFO") == true)
	local insideAlienSpaceship = (player:GetAttribute("InsideAlienSpaceship") == true)
	local insideSafeShelter = (player:GetAttribute("InsideSafeShelter") == true)
		or (player:GetAttribute("InSafeShelter") == true)
	local escapeStage = tostring(player:GetAttribute("SpaceshipEscapeStage") or "")
	local isEscapePodDropping = (escapeStage == "DROPPING")

	-- Soft Modal Blur (`Lighting.WODHangarModalBlur`): smoothly interpolate Size -> 14 when ActiveModal ~= "" (and StoryCutscenePlaying ~= true), else -> 0
	HangarCtrl.StepModalBlur(dt)

	-- Maintain Client 3D Hangar Display Vehicle while in Command Lobby (rebuilds ONLY when vehicle/customization attributes change!)
	HangarCtrl.SyncVehicle(inCommandLobby and not introCamActive)

	-- Gently clamp CameraMaxZoomDistance to 14 studs inside the 24-stud-tall Alien Spaceship & restore immediately on exit
	syncIndoorSpaceshipZoomBounds(insideAlienSpaceship)

	local onFootCamMode = if (inCommandLobby and not isSeatedInVehicle)
		then "ThirdPerson"
		else normalizeOnFootCamMode(player:GetAttribute("OnFootCameraMode"))
	local isAdsOnFoot = (not isSeatedInVehicle)
		and (not uiModalOpen)
		and (player:GetAttribute("IsAimingDownSights") == true)
	local punchActive = now < killPunchUntil
	local isBoosting = isSeatedInVehicle and (player:GetAttribute("IsBoosting") == true)
	local onFootSprinting = (not isSeatedInVehicle)
		and (not isAdsOnFoot)
		and (
			player:GetAttribute("IsOnFootSprinting") == true
			or (
				player:GetAttribute("IsOnFootSprinting") == nil
				and player:GetAttribute("IsSprinting") == true
				and humanoid ~= nil
				and humanoid.MoveDirection.Magnitude > 0.1
			)
		)
	local isEvadeDodging = (not isSeatedInVehicle)
		and (
			player:GetAttribute("IsEvadeDodging") == true
			or player:GetAttribute("IsDodging") == true
		)

	local targetEvadeBoost = if isEvadeDodging then (if isAdsOnFoot then 1.8 else 3.5) else 0.0
	local evadeLerpRate = if targetEvadeBoost > currentEvadeFovBoost then 24.0 else 11.5
	currentEvadeFovBoost += (targetEvadeBoost - currentEvadeFovBoost) * math.min(1, dt * evadeLerpRate)

	-- Smooth, non-nauseating +6 deg tractor-beam FOV swell while ascending into the UFO / Alien Mothership airlock
	local targetTractorSwell = if beingAbductedByUFO then 6.0 else 0.0
	local tractorSwellRate = if beingAbductedByUFO then 3.2 else 5.8
	currentTractorBeamFovSwell += (targetTractorSwell - currentTractorBeamFovSwell) * (1 - math.exp(-tractorSwellRate * dt))
	if math.abs(currentTractorBeamFovSwell) < 0.01 then
		currentTractorBeamFovSwell = 0.0
	end

	-- Smooth +4 deg escape-pod atmospheric drop swell during SpaceshipEscapeStage == "DROPPING"
	local targetDropSwell = if isEscapePodDropping then 4.0 else 0.0
	local dropSwellRate = if isEscapePodDropping then 3.6 else 6.0
	currentEscapeDropFovSwell += (targetDropSwell - currentEscapeDropFovSwell) * (1 - math.exp(-dropSwellRate * dt))
	if math.abs(currentEscapeDropFovSwell) < 0.01 then
		currentEscapeDropFovSwell = 0.0
	end
	local ascentAndDropFovSwell = currentTractorBeamFovSwell + currentEscapeDropFovSwell

	local targetFov = 75
	if punchActive then
		targetFov = KILL_PUNCH_FOV
	elseif inHangarShowcase then
		targetFov = 45
	elseif inHomeMenu and not introCamActive then
		targetFov = 76
	elseif isSeatedInVehicle then
		if camMode == "Hood" then
			targetFov = 72 + math.clamp((speedMph / 130) * 5, 0, 5) + (if isBoosting then 8 else 0) + ascentAndDropFovSwell
		elseif camMode == "Wide" then
			targetFov = 78 + math.clamp((speedMph / 130) * 10, 0, 10) + (if isBoosting then 10 else 0) + ascentAndDropFovSwell
		else
			targetFov = 70 + math.clamp((speedMph / 130) * 12, 0, 12) + (if isBoosting then 12 else 0) + ascentAndDropFovSwell
		end
	else
		-- On foot: smooth FOV blend (75 base -> 79.5 while IsOnFootSprinting -> 56 in ADS; +6 deg UFO tractor-beam ascent swell)
		if isAdsOnFoot then
			targetFov = 56 + currentEvadeFovBoost + ascentAndDropFovSwell * 0.75
		elseif onFootSprinting then
			targetFov = 79.5 + currentEvadeFovBoost + ascentAndDropFovSwell
		else
			targetFov = 75 + currentEvadeFovBoost + ascentAndDropFovSwell
		end
	end

	if not introCamActive then
		if punchActive then
			currentFov = KILL_PUNCH_FOV
		else
			local fovLerpSpeed = if not isSeatedInVehicle then 14.0 else 8.5
			currentFov = currentFov + (targetFov - currentFov) * math.min(1, dt * fovLerpSpeed)
		end
		cam.FieldOfView = currentFov
	end

	-- 2. Pooled 3D Flying Magnet Coins (Quadratic Bezier Fountain Arc -> Car Roof over 0.45s!)
	local vehicleRoot, vehicleModel = resolveSeatedVehicleRoot(char, humanoid, root)
	local targetRoofPos = getPlayerCarRoofPosition(vehicleRoot, vehicleModel, root)
	if #activeFlyingCoins > 0 then
		if inCommandLobby then
			for i = #activeFlyingCoins, 1, -1 do
				releasePooledCoin(activeFlyingCoins[i].part)
				table.remove(activeFlyingCoins, i)
			end
		else
			for i = #activeFlyingCoins, 1, -1 do
				local c = activeFlyingCoins[i]
				c.elapsed += dt
				local activeTime = c.elapsed - c.staggerDelay
				if activeTime <= 0 then
					c.part.CFrame = CFrame.new(c.p0) * CFrame.Angles(0, c.spinPhase, math.rad(90))
				else
					local u = math.clamp(activeTime / c.duration, 0, 1)
					local inv = 1 - u
					-- Quadratic Bezier: B(u) = (1-u)^2 * P0 + 2(1-u)u * P1 + u^2 * P2(live car roof!)
					local bezierPos = (inv * inv) * c.p0 + (2 * inv * u) * c.p1 + (u * u) * targetRoofPos
					local spinAngle = c.spinPhase + activeTime * c.spinSpeed
					c.part.CFrame = CFrame.new(bezierPos) * CFrame.Angles(u * 2.8, spinAngle, math.rad(90))

					if u >= 1.0 then
						local pitchRatio = (c.coinIndex - 1) / math.max(1, c.totalCoins - 1)
						playCasinoCoinChime(pitchRatio)
						triggerCarRoofGoldFlash(targetRoofPos, vehicleModel)
						releasePooledCoin(c.part)
						table.remove(activeFlyingCoins, i)
					end
				end
			end
		end
	end

	-- Decay Car Roof Gold Flash smoothly
	if carGoldFlashTimer > 0 then
		carGoldFlashTimer = math.max(0, carGoldFlashTimer - dt)
		local frac = carGoldFlashTimer / 0.14
		roofFlashHost.Position = targetRoofPos
		roofFlashHost.Transparency = 1 - frac * 0.65
		roofFlashLight.Brightness = frac * 2.2
		if carGoldHighlight.Enabled then
			carGoldHighlight.FillTransparency = 1 - frac * 0.32
			carGoldHighlight.OutlineTransparency = 1 - frac * 0.62
			if carGoldFlashTimer <= 0.001 then
				carGoldHighlight.Enabled = false
				carGoldHighlight.Adornee = nil
			end
		end
		if carGoldFlashTimer <= 0.001 then
			roofFlashHost.Transparency = 1
			roofFlashHost.CFrame = PARKED_COIN_CF
			roofFlashLight.Brightness = 0
		end
	end

	-- 3. Explicit CameraType & Single-Pass CFrame Control
	if introCamActive then
		if HangarCtrl.WasActive then
			HangarCtrl.WasActive = false
			HangarCtrl.RestorePeers()
		end
		hasSmoothCam = false
		hasSmoothVehicleFocus = false
		hasSmoothVehicleWallDist = false
		hasSmoothOtsCam = false
		camTransitionActive = false
		prevCamTransitionContext = "Intro"
		lastBaseCamCF = nil
		clearOccludedParts()
		setCharacterFirstPersonHidden(false, char)
		restoreShooterAutoRotate()
		return
	end

	-- Handle clean exit from 3D Hangar Showcase -> Central Squad Plaza (when HangarWalkMode becomes true) or City Deployment
	if HangarCtrl.WasActive and not inHangarShowcase then
		HangarCtrl.WasActive = false
		HangarCtrl.RestorePeers()
		restoreShooterAutoRotate()
		if inCommandLobby and hangarWalkMode and char and root and humanoid and humanoid.Health > 0 then
			char:PivotTo(HangarCtrl.SavedPlazaCF)
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			local lk = HangarCtrl.SavedPlazaCF.LookVector
			local flat = Vector3.new(lk.X, 0, lk.Z)
			if flat.Magnitude > 0.01 then
				local u = flat.Unit
				shooterYaw = math.atan2(-u.X, -u.Z)
			else
				shooterYaw = 0.0
			end
			shooterPitch = 0.0
			hasShooterAngles = true
			hasSmoothOtsCam = false
		end
	end

	-- Seamless Vehicle <-> On-Foot Shooter Transition
	if isSeatedInVehicle then
		if not wasSeatedInVehicle then
			wasSeatedInVehicle = true
			hasSmoothVehicleFocus = false
			hasSmoothVehicleWallDist = false
		end
		setCharacterFirstPersonHidden(false, char)
		restoreShooterAutoRotate()
		hasSmoothOtsCam = false
	else
		hasSmoothVehicleFocus = false
		hasSmoothVehicleWallDist = false
		local exitStamp = tonumber(player:GetAttribute("WODExitVehicleAt")) or -20
		if wasSeatedInVehicle or (exitStamp > lastHandledExitStamp and (now - exitStamp) < 0.6) then
			wasSeatedInVehicle = false
			lastHandledExitStamp = exitStamp
			local attrExitYaw = tonumber(player:GetAttribute("WODExitVehicleLookYaw"))
			shooterYaw = if attrExitYaw and (now - exitStamp) < 0.6 then attrExitYaw else lastVehicleCamYaw
			shooterPitch = math.clamp(lastVehicleCamPitch * 0.45, math.rad(-16), math.rad(16))
			hasShooterAngles = true
			hasSmoothCam = false
			hasSmoothOtsCam = false
		elseif not hasShooterAngles and root then
			local lk = root.CFrame.LookVector
			local flat = Vector3.new(lk.X, 0, lk.Z)
			if flat.Magnitude > 0.01 then
				local u = flat.Unit
				shooterYaw = math.atan2(-u.X, -u.Z)
			end
			shooterPitch = 0.0
			hasShooterAngles = true
		end
	end

	-- Gamepad Thumbstick2 Radial-Deadzone + Smooth Cubic Aiming + Tactical Rotational Aiming Magnetism
	if (inHangarShowcase and HangarCtrl.IsOrbitAllowed()) or (not inHomeMenu and not uiModalOpen) then
		local stickCurvedX = 0.0
		local stickCurvedY = 0.0
		local stickRawNorm = 0.0

		local sharedClock = tonumber((shared :: any).WODGamepadSampleClock) or -10.0
		if (now - sharedClock) < 0.05 then
			stickCurvedX = tonumber((shared :: any).WODGamepadAimX) or 0.0
			stickCurvedY = tonumber((shared :: any).WODGamepadAimY) or 0.0
			stickRawNorm = tonumber((shared :: any).WODGamepadAimRawNorm) or 0.0
		elseif UserInputService.GamepadEnabled then
			local okPad, padState = pcall(function()
				return UserInputService:GetGamepadState(Enum.UserInputType.Gamepad1)
			end)
			if okPad and padState then
				for _, st in ipairs(padState) do
					if st.KeyCode == Enum.KeyCode.Thumbstick2 then
						stickCurvedX, stickCurvedY, stickRawNorm = applyRadialCubicAimStick(st.Position.X, st.Position.Y)
						break
					end
				end
			end
		end

		if stickRawNorm > 0.001 then
			if inHangarShowcase then
				gamepadOuterTurnBoost = 0.0
				HangarCtrl.AddOrbitDelta(-stickCurvedX * dt * 1.85)
			elseif isSeatedInVehicle then
				gamepadOuterTurnBoost = 0.0
				orbitYawOffset = math.clamp(orbitYawOffset - stickCurvedX * dt * 2.75, -math.rad(165), math.rad(165))
				orbitPitchOffset = math.clamp(orbitPitchOffset - stickCurvedY * dt * 1.70, -math.rad(12), math.rad(28))
				lastOrbitInputAt = now
			else
				local targetTurnBoost = if stickRawNorm > 0.90 and not isAdsOnFoot then 1.0 else 0.0
				local boostRate = if targetTurnBoost > gamepadOuterTurnBoost then 6.5 else 16.0
				gamepadOuterTurnBoost += (targetTurnBoost - gamepadOuterTurnBoost) * (1.0 - math.exp(-boostRate * dt))

				local sens = math.clamp(tonumber(player:GetAttribute("CameraSensitivity")) or 1.0, 0.15, 4.0)
				local adsScale = if isAdsOnFoot then 0.70 else 1.0
				local frictionScale = 1.0
				local pullYawRate = 0.0
				local pullPitchRate = 0.0

				if root and not inCommandLobby then
					local curRot = CFrame.Angles(0, shooterYaw, 0) * CFrame.Angles(shooterPitch, 0, 0)
					frictionScale, pullYawRate, pullPitchRate = evaluateAimMagnetismAssist(
						root.Position + Vector3.new(0, 1.65, 0),
						curRot,
						isAdsOnFoot
					)
				end

				local accelMult = 1.0 + gamepadOuterTurnBoost * 0.36 * frictionScale
				local maxUpPitch = if beingAbductedByUFO then math.rad(87) else math.rad(82)
				local stickYawDelta = -stickCurvedX * dt * 3.05 * sens * adsScale * frictionScale * accelMult
				local stickPitchDelta = stickCurvedY * dt * 2.25 * sens * adsScale * frictionScale * accelMult

				-- Gentle rotational magnetism pull when tracking toward target (never fights stick pushing away)
				local magnetBlend = math.clamp(stickRawNorm * 1.35, 0.0, 1.0)
				if stickYawDelta * pullYawRate >= -0.0001 then
					stickYawDelta += pullYawRate * dt * magnetBlend
				end
				if stickPitchDelta * pullPitchRate >= -0.0001 then
					stickPitchDelta += pullPitchRate * dt * magnetBlend
				end

				shooterYaw += stickYawDelta
				if shooterYaw > math.pi or shooterYaw < -math.pi then
					shooterYaw = ((shooterYaw + math.pi) % (math.pi * 2)) - math.pi
				end
				shooterPitch = math.clamp(shooterPitch + stickPitchDelta, math.rad(-82), maxUpPitch)
				hasShooterAngles = true
			end
		else
			gamepadOuterTurnBoost = 0.0
			-- Subtle strafe-tracking rotational magnetism on Console/Touch ONLY while actively strafing near an alien
			local activePlatform = tostring(player:GetAttribute("ActiveInputPlatform") or "PC")
			if
				not isSeatedInVehicle
				and not inCommandLobby
				and (activePlatform == "Console" or activePlatform == "Touch")
				and root
				and humanoid
			then
				local moveMag = humanoid.MoveDirection.Magnitude
				if moveMag > 0.18 then
					local curRot = CFrame.Angles(0, shooterYaw, 0) * CFrame.Angles(shooterPitch, 0, 0)
					local _, pullYawRate, pullPitchRate = evaluateAimMagnetismAssist(
						root.Position + Vector3.new(0, 1.65, 0),
						curRot,
						isAdsOnFoot
					)
					if math.abs(pullYawRate) > 0.001 then
						local strafeFactor = math.clamp(moveMag, 0.0, 1.0) * 0.62
						shooterYaw += pullYawRate * dt * strafeFactor
						if shooterYaw > math.pi or shooterYaw < -math.pi then
							shooterYaw = ((shooterYaw + math.pi) % (math.pi * 2)) - math.pi
						end
						local maxUpPitch = if beingAbductedByUFO then math.rad(87) else math.rad(82)
						shooterPitch = math.clamp(
							shooterPitch + pullPitchRate * dt * (strafeFactor * 0.5),
							math.rad(-82),
							maxUpPitch
						)
						hasShooterAngles = true
					end
				end
			end
		end

		-- Smooth auto-recenter when driving and orbit stick/mouse released
		if isSeatedInVehicle and not rightMouseHeld and (now - lastOrbitInputAt) > 1.35 and speedMph > 4 then
			local recenterAlpha = 1.0 - math.exp(-3.6 * dt)
			orbitYawOffset += (0 - orbitYawOffset) * recenterAlpha
			orbitPitchOffset += (0 - orbitPitchOffset) * recenterAlpha
		end
	end

	local onFootReady = (not isSeatedInVehicle) and (not inHomeMenu) and (not inHangarShowcase) and (root ~= nil) and (humanoid ~= nil)
	local effectiveFpsNow = onFootReady and (onFootCamMode == "FirstPerson") and (not introCamActive)
	if lastPublishedEffectiveFps ~= effectiveFpsNow then
		lastPublishedEffectiveFps = effectiveFpsNow
		player:SetAttribute("EffectiveFirstPersonActive", effectiveFpsNow)
	end
	local wantScriptable = inHangarShowcase or inHomeMenu or (isSeatedInVehicle and vehicleRoot ~= nil) or onFootReady
	if wantScriptable then
		if cam.CameraType ~= Enum.CameraType.Scriptable then
			cam.CameraType = Enum.CameraType.Scriptable
		end
		scriptOwnsCameraType = true
	elseif scriptOwnsCameraType then
		scriptOwnsCameraType = false
		hasSmoothCam = false
		hasSmoothVehicleFocus = false
		hasSmoothVehicleWallDist = false
		hasSmoothOtsCam = false
		camTransitionActive = false
		prevCamTransitionContext = ""
		lastBaseCamCF = nil
		clearOccludedParts()
		setCharacterFirstPersonHidden(false, char)
		restoreShooterAutoRotate()
		cam.CameraType = Enum.CameraType.Custom
		if humanoid then
			cam.CameraSubject = humanoid
		end
	end

	-- Detect Vehicle <-> On-Foot mount/dismount (0.22s) and On-Foot FPS <-> TPS toggle (0.18s) transitions
	local curCamContext = if inHangarShowcase
		then "HangarShowcase"
		elseif inHomeMenu
		then "HomeMenu"
		elseif isSeatedInVehicle and vehicleRoot ~= nil then ("Vehicle_" .. camMode)
		elseif onFootReady then ("OnFoot_" .. onFootCamMode)
		else "Fallback"

	if curCamContext ~= prevCamTransitionContext then
		local prevIsVeh = string.sub(prevCamTransitionContext, 1, 8) == "Vehicle_"
		local curIsVeh = string.sub(curCamContext, 1, 8) == "Vehicle_"
		local prevIsFoot = string.sub(prevCamTransitionContext, 1, 7) == "OnFoot_"
		local curIsFoot = string.sub(curCamContext, 1, 7) == "OnFoot_"

		if lastBaseCamCF ~= nil and ((prevIsVeh and curIsFoot) or (prevIsFoot and curIsVeh) or (prevIsFoot and curIsFoot) or (prevIsVeh and curIsVeh)) then
			local jumpDist = (lastBaseCamCF.Position - (if root then root.Position else lastBaseCamCF.Position)).Magnitude
			if jumpDist < 85.0 then
				camTransitionActive = true
				camTransitionNeedsOffsetInit = true
				camTransitionSavedWorldCF = lastBaseCamCF
				camTransitionStartAt = now
				camTransitionDuration = if (prevIsVeh ~= curIsVeh)
					then VEHICLE_TRANSITION_DURATION
					else MODE_TRANSITION_DURATION
			else
				camTransitionActive = false
			end
		else
			camTransitionActive = false
		end
		prevCamTransitionContext = curCamContext
	end

	local desiredBaseCamCF: CFrame? = nil
	local fpsEyeTargetPos: Vector3? = nil

	if inHangarShowcase then
		if not HangarCtrl.WasActive then
			HangarCtrl.WasActive = true
			HangarCtrl.OrbitYaw = 0.0
			HangarCtrl.SmoothOrbitYaw = 0.0
			currentFov = 45.0
			cam.FieldOfView = 45.0
			if root and math.abs(root.Position.X) <= 91.0 and root.Position.Z >= 368.0 and root.Position.Z <= 511.0 and root.Position.Y >= 318.0 then
				local curLook = root.CFrame.LookVector
				local flatLook = Vector3.new(curLook.X, 0, curLook.Z)
				local faceDir = if flatLook.Magnitude > 0.05 then flatLook.Unit else Vector3.new(0, 0, -1)
				HangarCtrl.SavedPlazaCF = CFrame.lookAt(root.Position, root.Position + faceDir * 20.0)
			else
				HangarCtrl.SavedPlazaCF = CFrame.lookAt(Vector3.new(0.0, 323.55, 480.0), Vector3.new(0.0, 323.55, 380.5))
			end
		end

		hasSmoothCam = false
		hasSmoothVehicleFocus = false
		hasSmoothVehicleWallDist = false
		hasSmoothOtsCam = false
		camTransitionActive = false
		clearOccludedParts()
		setCharacterFirstPersonHidden(false, char)

		local _, stageCF = HangarCtrl.ResolveStage()
		local stagePos = stageCF.Position
		HangarCtrl.HideOverlappingPeers(stagePos)

		HangarCtrl.SmoothOrbitYaw += (HangarCtrl.OrbitYaw - HangarCtrl.SmoothOrbitYaw) * (1.0 - math.exp(-14.0 * dt))
		local smoothYaw = HangarCtrl.SmoothOrbitYaw
		local vehSize = HangarCtrl.VehicleSize

		-- Frame 3D Vehicle + Avatar from the exact 3/4 front-left showcase angle in IMG_1950.HEIC (FOV = 45, +-35 deg orbit)
		local vehSpan = math.max(14.5, vehSize.Z, vehSize.X * 1.35, vehSize.Y * 1.55)
		local camDist = 17.6 + vehSpan * 0.42
		local camHeight = 5.4 + math.clamp(vehSize.Y * 0.28, 1.1, 3.0)
		local baseCamPos = Vector3.new(stagePos.X, stagePos.Y + camHeight, stagePos.Z + camDist)
		local orbitCamPos = Vector3.new(
			stagePos.X + math.sin(smoothYaw) * camDist,
			stagePos.Y + camHeight,
			stagePos.Z + math.cos(smoothYaw) * camDist
		)

		-- Pose LocalPlayer Character standing proudly on the solid CanCollide turntable beside the vehicle's fender facing camera
		if char and root and humanoid and humanoid.Health > 0 and not isSeatedInVehicle then
			if humanoid.AutoRotate then
				humanoid.AutoRotate = false
			end
			shooterAutoRotateHum = humanoid
			local hipH = if humanoid.HipHeight > 0.1 then humanoid.HipHeight else 2.0
			local standY = stagePos.Y + hipH + root.Size.Y * 0.5
			local fenderStandWorld = (stageCF * CFrame.new(-(HangarCtrl.VehicleHalfW + 1.68), 0, 1.05)).Position
			local desiredCharPos = Vector3.new(fenderStandWorld.X, standY, fenderStandWorld.Z)
			local charFaceTarget = Vector3.new(baseCamPos.X - 0.8, standY, baseCamPos.Z)
			local desiredCharCF = CFrame.lookAt(desiredCharPos, charFaceTarget)

			local curVel = root.AssemblyLinearVelocity
			root.AssemblyLinearVelocity = Vector3.new(0, math.min(0, curVel.Y), 0)
			root.AssemblyAngularVelocity = Vector3.zero

			local dx = root.Position.X - desiredCharPos.X
			local dz = root.Position.Z - desiredCharPos.Z
			local dy = math.abs(root.Position.Y - standY)
			if (dx * dx + dz * dz) > (0.28 * 0.28) or dy > 2.2 then
				char:PivotTo(desiredCharCF)
			elseif root.CFrame.LookVector:Dot(desiredCharCF.LookVector) < 0.996 then
				local liveStandCF = CFrame.lookAt(
					root.Position,
					Vector3.new(baseCamPos.X - 0.8, root.Position.Y, baseCamPos.Z)
				)
				root.CFrame = liveStandCF
			end
		end

		local orbitRight = Vector3.new(math.cos(smoothYaw), 0, -math.sin(smoothYaw))
		local lookHeight = math.clamp(vehSize.Y * 0.48, 2.25, 4.45)
		local lookTarget = Vector3.new(stagePos.X, stagePos.Y + lookHeight, stagePos.Z) + orbitRight * 0.95
		desiredBaseCamCF = CFrame.lookAt(orbitCamPos, lookTarget)
	elseif inHomeMenu then
		hasSmoothCam = false
		hasSmoothVehicleFocus = false
		hasSmoothVehicleWallDist = false
		hasSmoothOtsCam = false
		camTransitionActive = false
		clearOccludedParts()
		setCharacterFirstPersonHidden(false, char)
		restoreShooterAutoRotate()
		local sway = math.sin(now * 0.28)
		local heroPos = Vector3.new(sway * 18.0, 22.0, 54.0)
		desiredBaseCamCF = CFrame.lookAt(heroPos, Vector3.new(sway * 3.0, 12.0, -40.0))
	elseif isSeatedInVehicle and vehicleRoot and camMode == "Hood" then
		hasSmoothCam = false
		hasSmoothVehicleWallDist = false
		releaseOccludedTargetsSmooth()
		stepCameraOcclusionFades(dt, char, vehicleModel)
		local rawRootPos = vehicleRoot.Position
		if not hasSmoothVehicleFocus or (smoothVehicleFocusPos - rawRootPos).Magnitude > 65 then
			smoothVehicleFocusPos = rawRootPos
			smoothVehicleLookVec = vehicleRoot.CFrame.LookVector
			hasSmoothVehicleFocus = true
		else
			local yAlpha = 1.0 - math.exp(-14.0 * dt)
			smoothVehicleFocusPos = Vector3.new(
				rawRootPos.X,
				smoothVehicleFocusPos.Y + (rawRootPos.Y - smoothVehicleFocusPos.Y) * yAlpha,
				rawRootPos.Z
			)
			local blendedLook = smoothVehicleLookVec:Lerp(vehicleRoot.CFrame.LookVector, 1.0 - math.exp(-18.0 * dt))
			smoothVehicleLookVec = if blendedLook.Magnitude > 0.01 then blendedLook.Unit else vehicleRoot.CFrame.LookVector
		end
		local roofTopY = if vehicleModel then tonumber(vehicleModel:GetAttribute("RoofTopY")) else nil
		local hoodTopY = if vehicleModel then tonumber(vehicleModel:GetAttribute("HoodTopY")) else nil
		local mountY = if hoodTopY then (hoodTopY + 1.15) elseif roofTopY then (roofTopY - 0.35) else (vehicleRoot.Size.Y * 0.5 + 1.8)
		local look = smoothVehicleLookVec
		local up = vehicleRoot.CFrame.UpVector
		local baseOffset = (vehicleRoot.CFrame * CFrame.new(0, mountY, -vehicleRoot.Size.Z * 0.08)).Position - rawRootPos
		local eye = smoothVehicleFocusPos + baseOffset
		local lookTarget = eye + look * 18 - up * 1.1
		desiredBaseCamCF = CFrame.lookAt(eye, lookTarget)
	elseif isSeatedInVehicle and vehicleRoot then
		local rawRootPos = vehicleRoot.Position
		local rawLookVec = vehicleRoot.CFrame.LookVector
		local flatCarLook = Vector3.new(rawLookVec.X, 0, rawLookVec.Z)
		flatCarLook = if flatCarLook.Magnitude > 0.01 then flatCarLook.Unit else Vector3.new(0, 0, -1)

		-- Velocity-guided heading & horizon pitch filtering: eliminates micro-jitter when reversing or grazing curbs!
		local rawVel = vehicleRoot.AssemblyLinearVelocity
		local flatVel = Vector3.new(rawVel.X, 0, rawVel.Z)
		local planarSpeed = flatVel.Magnitude
		local signedFwdSpeed = flatVel:Dot(flatCarLook)
		local isReversing = (signedFwdSpeed < -2.2)

		local guidedHeading = flatCarLook
		if signedFwdSpeed > 4.5 and planarSpeed > 4.5 then
			local velDir = flatVel / planarSpeed
			local alignDot = velDir:Dot(flatCarLook)
			if alignDot > 0.15 then
				local velBlend = math.clamp((signedFwdSpeed - 4.5) / 30.0, 0.0, 0.65) * math.clamp(alignDot, 0.0, 1.0)
				local mixed = flatCarLook * (1.0 - velBlend) + velDir * velBlend
				if mixed.Magnitude > 0.01 then
					guidedHeading = mixed.Unit
				end
			end
		end

		local targetCarYaw = math.atan2(-guidedHeading.X, -guidedHeading.Z)
		local geomPitch = math.asin(math.clamp(rawLookVec.Y, -0.68, 0.68)) * 0.52
		local trajPitch = if planarSpeed > 7.5
			then math.asin(math.clamp(rawVel.Y / math.max(8.0, rawVel.Magnitude), -0.68, 0.68)) * 0.52
			else 0.0
		local rawTargetPitch = if isReversing
			then (geomPitch * 0.32)
			elseif planarSpeed > 7.5 then (geomPitch * 0.44 + trajPitch * 0.56)
			else (geomPitch * 0.38)

		smoothVehicleZoom += (vehicleChaseZoom - smoothVehicleZoom) * (1 - math.exp(-15.0 * dt))

		if not hasSmoothVehicleFocus or (smoothVehicleFocusPos - rawRootPos).Magnitude > 65 then
			smoothVehicleFocusPos = rawRootPos
			smoothVehicleLookVec = rawLookVec
			smoothVehicleCamYaw = targetCarYaw
			filteredVehiclePitch = rawTargetPitch
			smoothVehicleCamPitch = rawTargetPitch
			hasSmoothVehicleFocus = true
		else
			-- Lock fore-and-aft 1:1 along travel axis (zero distance oscillation across 30/60/120 Hz),
			-- while gently filtering vertical & lateral curb-graze depenetration impulses!
			local posErr = rawRootPos - smoothVehicleFocusPos
			local vertGap = math.abs(posErr.Y)
			local yRate = if vertGap < 1.15 then 11.5 else 18.0
			local yAlpha = 1.0 - math.exp(-yRate * dt)

			local rightAxis = Vector3.new(-flatCarLook.Z, 0, flatCarLook.X)
			local fwdErr = Vector3.new(posErr.X, 0, posErr.Z):Dot(flatCarLook)
			local latErr = Vector3.new(posErr.X, 0, posErr.Z):Dot(rightAxis)
			local latAlpha = if math.abs(latErr) < 1.35 then (1.0 - math.exp(-26.0 * dt)) else 1.0
			local nextXZ = Vector3.new(smoothVehicleFocusPos.X, 0, smoothVehicleFocusPos.Z)
				+ flatCarLook * fwdErr
				+ rightAxis * (latErr * latAlpha)

			smoothVehicleFocusPos = Vector3.new(
				nextXZ.X,
				smoothVehicleFocusPos.Y + posErr.Y * yAlpha,
				nextXZ.Z
			)
			local blendedLook = smoothVehicleLookVec:Lerp(rawLookVec, 1 - math.exp(-14.0 * dt))
			smoothVehicleLookVec = if blendedLook.Magnitude > 0.01 then blendedLook.Unit else rawLookVec

			local yawDiff = ((targetCarYaw - smoothVehicleCamYaw + math.pi) % (math.pi * 2)) - math.pi
			local baseYawRate: number
			if punchActive then
				baseYawRate = 5.5
			elseif planarSpeed < 1.5 then
				baseYawRate = 1.5
			elseif isReversing then
				baseYawRate = math.clamp(2.1 + (planarSpeed / 36.0) * 2.6, 2.1, 4.7)
			else
				baseYawRate = math.clamp(4.0 + (planarSpeed / 40.0) * 6.6, 4.0, 10.6)
			end
			-- Micro-jitter deadband attenuation when grazing curbs (< 1.4 deg angular chatter)
			local absYawDiff = math.abs(yawDiff)
			if absYawDiff < math.rad(1.4) then
				baseYawRate *= math.clamp(absYawDiff / math.rad(1.4), 0.20, 1.0)
			end

			smoothVehicleCamYaw += yawDiff * (1 - math.exp(-baseYawRate * dt))
			if smoothVehicleCamYaw > math.pi or smoothVehicleCamYaw < -math.pi then
				smoothVehicleCamYaw = ((smoothVehicleCamYaw + math.pi) % (math.pi * 2)) - math.pi
			end

			filteredVehiclePitch += (rawTargetPitch - filteredVehiclePitch) * (1 - math.exp(-7.5 * dt))
			smoothVehicleCamPitch += (filteredVehiclePitch - smoothVehicleCamPitch) * (1 - math.exp(-9.0 * dt))
		end

		local totalYaw = smoothVehicleCamYaw + orbitYawOffset
		local baseBackDist = if camMode == "Wide" then 26.5 else 20.0
		local baseUpHeight = if camMode == "Wide" then 12.0 else 9.3
		local backDist = baseBackDist * smoothVehicleZoom
		local upHeight = 1.5 + (baseUpHeight - 1.5) * smoothVehicleZoom

		local baseElevRad = math.atan2(upHeight - 1.5, math.max(4.0, backDist)) + orbitPitchOffset - smoothVehicleCamPitch
		baseElevRad = math.clamp(baseElevRad, math.rad(7), math.rad(54))

		local planarDist = math.cos(baseElevRad) * backDist
		local vertHeight = 1.5 + math.sin(baseElevRad) * backDist
		local camOffset = Vector3.new(math.sin(totalYaw) * planarDist, vertHeight, math.cos(totalYaw) * planarDist)

		local desiredCamPos = smoothVehicleFocusPos + camOffset
		local minY = smoothVehicleFocusPos.Y + math.max(2.4, 4.2 * math.min(1.0, smoothVehicleZoom))
		if desiredCamPos.Y < minY then
			desiredCamPos = Vector3.new(desiredCamPos.X, minY, desiredCamPos.Z)
		end

		-- Smooth wall/overpass Spherecast pullback so backing against buildings or ceilings never clips
		local vehPivot = smoothVehicleFocusPos + Vector3.new(0, 2.35, 0)
		local pulledVehPos = castThirdPersonCameraWallPullback(vehPivot, desiredCamPos, char, vehicleModel)
		local vehOffsetSpan = pulledVehPos - vehPivot
		local targetVehDist = vehOffsetSpan.Magnitude
		local vehDir = if targetVehDist > 0.05 then (vehOffsetSpan / targetVehDist) else camOffset.Unit
		if not hasSmoothVehicleWallDist or math.abs(smoothVehicleWallDist - targetVehDist) > 35 then
			smoothVehicleWallDist = targetVehDist
			hasSmoothVehicleWallDist = true
		else
			local distRate = if targetVehDist < smoothVehicleWallDist then 26.0 else 12.0
			smoothVehicleWallDist += (targetVehDist - smoothVehicleWallDist) * (1 - math.exp(-distRate * dt))
		end
		local finalCamPos = vehPivot + vehDir * smoothVehicleWallDist
		if finalCamPos.Y < minY then
			finalCamPos = Vector3.new(finalCamPos.X, minY, finalCamPos.Z)
		end

		local aimForward = Vector3.new(-math.sin(totalYaw), math.sin(smoothVehicleCamPitch) * 0.8, -math.cos(totalYaw))
		local finalLookTarget = smoothVehicleFocusPos + aimForward * 9.5 + Vector3.new(0, 1.6, 0)

		smoothCamPos = finalCamPos
		smoothLookTarget = finalLookTarget
		hasSmoothCam = true
		desiredBaseCamCF = CFrame.lookAt(finalCamPos, finalLookTarget)
	elseif onFootReady and root and humanoid then
		releaseOccludedTargetsSmooth()
		stepCameraOcclusionFades(dt, char, nil)
		;(shared :: any).WODLocalShooterYaw = shooterYaw
		;(shared :: any).WODLocalShooterPitch = shooterPitch
		local shooterRot = CFrame.Angles(0, shooterYaw, 0) * CFrame.Angles(shooterPitch, 0, 0)
		local isDodgingNow = (player:GetAttribute("IsDodging") == true)

		if onFootCamMode == "FirstPerson" then
			hasSmoothOtsCam = false

			if humanoid.Health > 0 and not isDodgingNow then
				if humanoid.AutoRotate then
					humanoid.AutoRotate = false
				end
				shooterAutoRotateHum = humanoid
				local curLook = root.CFrame.LookVector
				local curYaw = math.atan2(-curLook.X, -curLook.Z)
				local yawDiff = ((shooterYaw - curYaw + math.pi) % (math.pi * 2)) - math.pi
				local nextYaw = curYaw + yawDiff * (1.0 - math.exp(-28.0 * dt))
				root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, nextYaw, 0)
			end

			local eyePos = root.Position + Vector3.new(0, 1.65, 0)
			fpsEyeTargetPos = eyePos
			desiredBaseCamCF = CFrame.new(eyePos) * shooterRot
			if not camTransitionActive then
				setCharacterFirstPersonHidden(true, char)
			end
		else
			-- Tactical Over-the-Shoulder 3rd-Person Shooter Camera (+2.1, +1.5, +6.6 * zoom)
			setCharacterFirstPersonHidden(false, char)

			-- On the combat frontline (not InCommandLobby), ALWAYS face the crosshair direction so the
			-- character continuously points his equipped weapon downrange while standing, walking, or strafing!
			if humanoid.Health > 0 and not inCommandLobby and not isDodgingNow then
				if humanoid.AutoRotate then
					humanoid.AutoRotate = false
				end
				shooterAutoRotateHum = humanoid
				local curLook = root.CFrame.LookVector
				local curYaw = math.atan2(-curLook.X, -curLook.Z)
				local yawDiff = ((shooterYaw - curYaw + math.pi) % (math.pi * 2)) - math.pi
				local nextYaw = curYaw + yawDiff * (1.0 - math.exp(-25.0 * dt))
				root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, nextYaw, 0)
			else
				restoreShooterAutoRotate()
			end

			smoothOnFootZoom += (onFootThirdPersonZoom - smoothOnFootZoom) * (1 - math.exp(-16.0 * dt))
			-- Gently cap 3rd-person OTS distance <= 14 studs inside the 24-stud-tall Alien Spaceship without altering saved zoom!
			local indoorMaxZoomScale = if insideAlienSpaceship then (INDOOR_SPACESHIP_MAX_ZOOM / 7.2) else MAX_ONFOOT_ZOOM
			local clampedZoom = math.clamp(math.min(smoothOnFootZoom, indoorMaxZoomScale), MIN_ONFOOT_ZOOM, MAX_ONFOOT_ZOOM)
			local zoomNow = if isAdsOnFoot then math.min(clampedZoom, 1.0) else clampedZoom
			local shoulderScaleX = math.clamp(0.65 + 0.35 * zoomNow, 0.52, 1.28)
			local shoulderX = (if isAdsOnFoot then 1.75 else 2.1) * shoulderScaleX
			local shoulderY = (if isAdsOnFoot then 1.55 else 1.5) + math.max(0.0, zoomNow - 1.0) * 0.48
			local shoulderZ = (if isAdsOnFoot then 4.8 else 6.6) * zoomNow
			local pivotPos = root.Position + Vector3.new(0, shoulderY, 0)

			-- Indoor ceiling headroom clamp inside AlienMothershipInterior & SafeShelters
			if insideAlienSpaceship or insideSafeShelter then
				refreshThirdPersonRayFilter(char, nil)
				local ceilHit = Workspace:Raycast(root.Position + Vector3.new(0, 0.5, 0), Vector3.new(0, 9.5, 0), thirdPersonRayParams)
				if ceilHit and ceilHit.Instance:IsA("BasePart") and ceilHit.Instance.CanCollide and ceilHit.Instance.Transparency < 0.90 then
					local maxPivotY = ceilHit.Position.Y - 0.85
					if pivotPos.Y > maxPivotY then
						pivotPos = Vector3.new(pivotPos.X, math.max(root.Position.Y + 0.45, maxPivotY), pivotPos.Z)
					end
				end
			end

			local desiredOtsPos = (CFrame.new(pivotPos) * shooterRot * CFrame.new(shoulderX, 0, shoulderZ)).Position
			local pulledOtsPos = castThirdPersonCameraWallPullback(pivotPos, desiredOtsPos, char, nil)

			if insideAlienSpaceship or insideSafeShelter then
				local ceilAboveCam = Workspace:Raycast(
					Vector3.new(pulledOtsPos.X, pivotPos.Y, pulledOtsPos.Z),
					Vector3.new(0, math.max(1.5, pulledOtsPos.Y - pivotPos.Y + 0.65), 0),
					thirdPersonRayParams
				)
				if ceilAboveCam and ceilAboveCam.Instance:IsA("BasePart") and ceilAboveCam.Instance.CanCollide and ceilAboveCam.Instance.Transparency < 0.90 then
					local clampedY = math.min(pulledOtsPos.Y, ceilAboveCam.Position.Y - 0.52)
					pulledOtsPos = Vector3.new(pulledOtsPos.X, clampedY, pulledOtsPos.Z)
				end
			end

			local offsetFromPivot = pulledOtsPos - pivotPos
			local rawDist = offsetFromPivot.Magnitude
			local targetDist = if insideAlienSpaceship then math.min(rawDist, INDOOR_SPACESHIP_MAX_ZOOM) else rawDist
			local dirFromPivot = if rawDist > 0.05 then (offsetFromPivot / rawDist) else -shooterRot.LookVector

			if not hasSmoothOtsCam or math.abs(smoothOtsDist - targetDist) > 25 then
				smoothOtsDist = targetDist
				hasSmoothOtsCam = true
			else
				local distRate = if targetDist < smoothOtsDist then 32.0 else 15.0
				smoothOtsDist += (targetDist - smoothOtsDist) * (1 - math.exp(-distRate * dt))
			end
			smoothOtsCamPos = pivotPos + dirFromPivot * smoothOtsDist

			desiredBaseCamCF = CFrame.new(smoothOtsCamPos) * shooterRot
		end
	end

	-- Apply seamless 0.22s exponential position/look blend when mounting or dismounting vehicles (zero 1-frame snap!)
	if desiredBaseCamCF then
		local appliedBaseCF = desiredBaseCamCF
		if camTransitionActive then
			if camTransitionNeedsOffsetInit then
				camTransitionNeedsOffsetInit = false
				camTransitionDeltaOffset0 = camTransitionSavedWorldCF.Position - desiredBaseCamCF.Position
				camTransitionFromRot = camTransitionSavedWorldCF.Rotation
			end
			local elapsedTrans = now - camTransitionStartAt
			if elapsedTrans >= camTransitionDuration then
				camTransitionActive = false
				if fpsEyeTargetPos then
					setCharacterFirstPersonHidden(true, char)
				end
			else
				local u = math.clamp(elapsedTrans / math.max(0.05, camTransitionDuration), 0.0, 1.0)
				local expDenom = 1.0 - math.exp(-6.8)
				local blendAlpha = (1.0 - math.exp(-6.8 * u)) / expDenom
				local blendedPos = desiredBaseCamCF.Position + camTransitionDeltaOffset0 * (1.0 - blendAlpha)
				local blendedRot = camTransitionFromRot:Lerp(desiredBaseCamCF.Rotation, blendAlpha)
				appliedBaseCF = CFrame.new(blendedPos) * blendedRot

				if fpsEyeTargetPos then
					local hideCharNow = (u >= 0.58) or ((blendedPos - fpsEyeTargetPos).Magnitude <= 1.85)
					setCharacterFirstPersonHidden(hideCharNow, char)
				end
			end
		end

		lastBaseCamCF = appliedBaseCF
		cam.CFrame = appliedBaseCF
	end

	-- Continuously track vehicle camera heading so exiting [V] snaps cleanly with zero camera flip!
	if isSeatedInVehicle and not inHomeMenu then
		local vehCamLook = cam.CFrame.LookVector
		local flatVehLook = Vector3.new(vehCamLook.X, 0, vehCamLook.Z)
		if flatVehLook.Magnitude > 0.01 then
			local u = flatVehLook.Unit
			lastVehicleCamYaw = math.atan2(-u.X, -u.Z)
		end
		lastVehicleCamPitch = math.asin(math.clamp(vehCamLook.Y, -0.85, 0.85))
	end

	-- 4. 3D Directional Spring-Damper Camera Kick, Strafe/Dash Roll, Monster Hit Flinch, Stomp Micro-Tremor & Trauma Shake
	--    (Respects ImpactShakeEnabled & CameraShakeScale; leaves mouse yaw/pitch aim state 100% untouched!)
	local shakeEnabled, shakeScale = getEffectiveImpactShakeScale()
	local onFootFpsAtten = if (onFootReady and onFootCamMode == "FirstPerson") then 0.35 else 1.0
	local seatedVehicleAtten = if isSeatedInVehicle then 0.35 else 1.0
	local camShakeAtten = onFootFpsAtten * seatedVehicleAtten
	if isSeatedInVehicle then
		stompTremorY = 0.0
		stompTremorVelY = 0.0
	end
	stepDirectionalCameraKickSpring(dt)
	stepStompTremorSpring(dt)

	-- Subtle 1.8 deg camera roll tilt when strafing/dashing sideways on foot (ImpactShakeEnabled ~= false)
	local targetStrafeRollRad = 0.0
	if onFootReady and not inHomeMenu and not uiModalOpen and shakeEnabled and root and humanoid then
		local camRight = cam.CFrame.RightVector
		local flatRight = Vector3.new(camRight.X, 0, camRight.Z)
		if flatRight.Magnitude > 0.01 then
			local unitRight = flatRight.Unit
			local lateralRatio = 0.0
			if isEvadeDodging then
				local v = root.AssemblyLinearVelocity
				lateralRatio = math.clamp(Vector3.new(v.X, 0, v.Z):Dot(unitRight) / 48.0, -1.0, 1.0)
			else
				local mDir = humanoid.MoveDirection
				local strafeScale = if isAdsOnFoot then 0.42 else 0.72
				lateralRatio = math.clamp(Vector3.new(mDir.X, 0, mDir.Z):Dot(unitRight), -1.0, 1.0) * strafeScale
			end
			targetStrafeRollRad = -lateralRatio * math.rad(1.8) * math.min(1.0, shakeScale)
		end
	end
	currentStrafeRollRad += (targetStrafeRollRad - currentStrafeRollRad) * math.min(1, dt * 13.5)
	if math.abs(currentStrafeRollRad) < 0.0001 then
		currentStrafeRollRad = 0.0
	end

	if not inHomeMenu and shakeEnabled then
		-- Goliath / Boss Proximity Footstep Vertical Ground Micro-Tremor (<= 0.09 studs on foot; never bounces driving camera!)
		if not isSeatedInVehicle and math.abs(stompTremorY) > 0.00015 then
			local tremorY = math.clamp(
				stompTremorY * math.min(1.0, shakeScale),
				-STOMP_TREMOR_MAX_STUDS,
				STOMP_TREMOR_MAX_STUDS
			)
			cam.CFrame = cam.CFrame + Vector3.new(0, tremorY, 0)
		end

		-- Crisp 0.18s Damped Directional Monster Hit Flinch Kick away from attacking monster (LastHitFromWorldPos)
		local flinchElapsed = now - monsterHitFlinchStartAt
		local flinchOffsetLocal = Vector3.zero
		local flinchPitchRad = 0.0
		local flinchRollRad = 0.0
		if flinchElapsed >= 0 and flinchElapsed < MONSTER_HIT_FLINCH_DURATION then
			local u = flinchElapsed / MONSTER_HIT_FLINCH_DURATION
			local env = math.sin(u * math.pi) * (1.0 - u) * 2.10 * math.min(1.15, shakeScale) * seatedVehicleAtten
			local localAway = cam.CFrame:VectorToObjectSpace(monsterHitFlinchWorldDir)
			if localAway.Magnitude > 0.001 then
				localAway = localAway.Unit
			else
				localAway = Vector3.new(0, 0.2, 1)
			end
			flinchOffsetLocal = localAway * (0.24 * env)
			flinchRollRad = -localAway.X * math.rad(2.35) * env
			flinchPitchRad = localAway.Z * math.rad(1.15) * env
		end

		local kickScale = shakeScale * camShakeAtten
		local totalLocalOffset = (camKickOffset * kickScale) + flinchOffsetLocal
		local totalRoll = (camRollKick * kickScale) + currentStrafeRollRad + flinchRollRad
		if totalLocalOffset.Magnitude > 0.0002 or math.abs(totalRoll) > 0.00015 or math.abs(flinchPitchRad) > 0.00015 then
			cam.CFrame = cam.CFrame
				* CFrame.new(totalLocalOffset)
				* CFrame.Angles(flinchPitchRad, 0, totalRoll)
		end
	else
		stompTremorY = 0.0
		stompTremorVelY = 0.0
	end

	if trauma > 0.001 and shakeEnabled then
		local shake = trauma * trauma * shakeScale * camShakeAtten
		local dx = math.noise(noiseClock, 1.3) * 1.5 * shake
		local dy = math.noise(1.3, noiseClock) * 1.5 * shake
		local roll = math.noise(noiseClock, noiseClock) * math.rad(5.0) * shake
		cam.CFrame = cam.CFrame * CFrame.new(dx, dy, 0) * CFrame.Angles(dy * 0.02, dx * 0.02, roll)
		trauma = math.max(0, trauma - dt * 1.55)
	elseif trauma > 0.001 then
		trauma = 0
	end

	-- 5. Single-Pass Cached Anti-Occlusion (NEVER runs twice, NEVER fades own vehicleModel, smooth LTM fade!)
	if isSeatedInVehicle and not inHomeMenu and camMode ~= "Hood" then
		runCameraAntiOcclusionPass(cam.CFrame.Position, vehicleRoot, vehicleModel, char, now, dt)
	end

	-- 6. Police Pursuit Screen Vignette & Tutorial Pause Freeze Vignette
	if player:GetAttribute("TutorialPauseActive") == true then
		local tutWave = math.sin(now * 3.2) * 0.5 + 0.5
		vignetteStroke.Color = Color3.fromRGB(245, 198, 74):Lerp(Color3.fromRGB(72, 224, 255), tutWave * 0.45)
		vignetteStroke.Transparency = 0.65
	else
		local stars = tonumber(player:GetAttribute("HeatStars") or player:GetAttribute("WantedLevel")) or 0
		if stars >= 1 then
			local wave = math.sin(sirenPhase)
			vignetteStroke.Color = if wave >= 0 then Color3.fromRGB(255, 45, 55) else Color3.fromRGB(45, 130, 255)
			local pulseAlpha = 0.78 - (math.abs(wave) * (0.14 + stars * 0.04))
			vignetteStroke.Transparency = math.clamp(pulseAlpha, 0.42, 0.92)
		else
			vignetteStroke.Transparency = 1
		end
	end
end)

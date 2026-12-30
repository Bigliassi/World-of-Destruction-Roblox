local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Core.Config)
local Constants = require(ReplicatedStorage.Blaster.Constants)
local AimAssistController = require(script.Parent.AimAssistController)
local AimAssistEnum = require(script.Parent.AimAssistController.AimAssistEnum)
local TouchInputController = require(script.Parent.TouchInputController)
local CameraRecoiler = require(script.Parent.CameraRecoiler)
local ViewModelController = require(script.Parent.ViewModelController)
local CharacterAnimationController = require(script.Parent.CharacterAnimationController)
local GuiController = require(script.Parent.GuiController)
local disconnectAndClear = require(ReplicatedStorage.Utility.disconnectAndClear)
local getRayDirections = require(script.Parent.Parent.Utility.getRayDirections)
local drawRayResults = require(script.Parent.Parent.Utility.drawRayResults)
local castRays = require(script.Parent.Parent.Utility.castRays)

local player = Players.LocalPlayer
local coreShared = ReplicatedStorage:WaitForChild("Core")
local remotes = ReplicatedStorage.Blaster.Remotes
local shootRemote = remotes.Shoot
local reloadRemote = remotes.Reload

local random = Random.new()

local function getActiveAimProfile(): Config.AimAssistProfile
	return Config.getAimAssist(coreShared:GetAttribute("Difficulty"))
end

-- Finds the closest visible alive alien inside the active difficulty's Aim-Assist cone (strongest on Easy!)
local function findMagneticAlienAimPoint(originPos: Vector3, lookDir: Vector3, maxRange: number): (Vector3?, Model?)
	local aliensFolder = Workspace:FindFirstChild("Aliens")
	if not aliensFolder then
		return nil, nil
	end

	local profile = getActiveAimProfile()
	local pref = UserInputService.PreferredInput
	local coneDeg = if pref == Enum.PreferredInput.Touch or pref == Enum.PreferredInput.Gamepad
		then profile.TouchPadConeDeg
		else profile.MouseConeDeg
	if coneDeg <= 0.05 then
		return nil, nil
	end

	local maxAngleRad = math.rad(coneDeg)
	local bestAngle = maxAngleRad
	local bestPoint: Vector3? = nil
	local bestModel: Model? = nil

	local losParams = RaycastParams.new()
	losParams.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { aliensFolder }
	if player.Character then
		table.insert(exclude, player.Character)
	end
	for _, taggedEx in CollectionService:GetTagged("RayExclude") do
		table.insert(exclude, taggedEx)
	end
	losParams.FilterDescendantsInstances = exclude
	losParams.IgnoreWater = true

	local effectiveRange = math.min(maxRange, profile.Range)

	for _, alien in aliensFolder:GetChildren() do
		if not alien:IsA("Model") then
			continue
		end
		local hum = alien:FindFirstChildOfClass("Humanoid")
		local root = alien:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not hum or not root or hum.Health <= 0 then
			continue
		end

		local torso = (alien:FindFirstChild("UpperTorso") or root) :: BasePart
		local head = alien:FindFirstChild("Head") :: BasePart?
		local chestPos = torso.Position + Vector3.new(0, 0.25, 0)
		local headPos = if head then head.Position else (chestPos + Vector3.new(0, 1.15, 0))

		-- Evaluate angle against both head and upper chest; blend toward head based on difficulty HeadBias!
		local toChest = chestPos - originPos
		local dist = toChest.Magnitude
		if dist < 1.5 or dist > effectiveRange then
			continue
		end

		local angleChest = lookDir:Angle(toChest.Unit)
		local toHead = headPos - originPos
		local angleHead = lookDir:Angle(toHead.Unit)
		local minAngle = math.min(angleChest, angleHead)

		if minAngle < bestAngle then
			local targetPt = if angleHead <= angleChest * 1.15
				then chestPos:Lerp(headPos, math.clamp(profile.HeadBias + 0.25, 0, 1))
				else chestPos:Lerp(headPos, profile.HeadBias * 0.65)
			local delta = targetPt - originPos
			local blockHit = Workspace:Raycast(originPos, delta, losParams)
			if blockHit == nil then
				bestAngle = minAngle
				bestPoint = targetPt
				bestModel = alien
			end
		end
	end

	if bestPoint then
		local desiredUnit = (bestPoint - originPos).Unit
		local blendedDir = lookDir:Lerp(desiredUnit, profile.MagnetStrength).Unit
		return originPos + blendedDir * (bestPoint - originPos).Magnitude, bestModel
	end

	return nil, nil
end

local BlasterController = {}
BlasterController.__index = BlasterController

function BlasterController.new(blaster: Tool)
	local aimAssistController = AimAssistController.new()
	local viewModelController = ViewModelController.new(blaster)
	local guiController = GuiController.new(blaster)
	local touchInputController = TouchInputController.new(blaster)
	local characterAnimationController = CharacterAnimationController.new(blaster)

	local self = {
		blaster = blaster,
		aimAssistController = aimAssistController,
		viewModelController = viewModelController,
		guiController = guiController,
		touchInputController = touchInputController,
		characterAnimationController = characterAnimationController,
		activated = false,
		equipped = false,
		shooting = false,
		ammo = blaster:GetAttribute(Constants.AMMO_ATTRIBUTE),
		reloading = blaster:GetAttribute(Constants.RELOADING_ATTRIBUTE),
		connections = {},
		shootHaptic = blaster:FindFirstChild("Haptics"):FindFirstChild("ShootHaptic"),
	}
	setmetatable(self, BlasterController)

	self:initialize()

	return self
end

function BlasterController:isHumanoidAlive(): boolean
	return self.humanoid and self.humanoid.Health > 0
end

function BlasterController:canShoot(): boolean
	if player:GetAttribute("MenuOpen") == true then
		return false
	end
	return self:isHumanoidAlive() and self.equipped and self.ammo > 0 and not self.reloading
end

function BlasterController:syncAmmoAttributes()
	local magazineSize = tonumber(self.blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)) or 32
	player:SetAttribute("EquippedAmmo", self.ammo)
	player:SetAttribute("EquippedMaxAmmo", magazineSize)
	player:SetAttribute("IsReloading", self.reloading == true)
end

function BlasterController:canReload(): boolean
	if player:GetAttribute("MenuOpen") == true then
		return false
	end
	local magazineSize = tonumber(self.blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)) or 32
	return self:isHumanoidAlive() and self.equipped and self.ammo < magazineSize and not self.reloading
end

function BlasterController:recoil()
	local recoilMin = self.blaster:GetAttribute(Constants.RECOIL_MIN_ATTRIBUTE)
	local recoilMax = self.blaster:GetAttribute(Constants.RECOIL_MAX_ATTRIBUTE)

	local xDif = recoilMax.X - recoilMin.X
	local yDif = recoilMax.Y - recoilMin.Y
	local x = recoilMin.X + random:NextNumber() * xDif
	local y = recoilMin.Y + random:NextNumber() * yDif

	local recoil = Vector2.new(math.rad(-x), math.rad(y))

	CameraRecoiler.recoil(recoil)
end

function BlasterController:shoot()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end

	local spread = self.blaster:GetAttribute(Constants.SPREAD_ATTRIBUTE)
	local raysPerShot = self.blaster:GetAttribute(Constants.RAYS_PER_SHOT_ATTRIBUTE)
	local range = math.min(tonumber(self.blaster:GetAttribute(Constants.RANGE_ATTRIBUTE)) or 900, 1000)
	local rayRadius = self.blaster:GetAttribute(Constants.RAY_RADIUS_ATTRIBUTE)

	self.viewModelController:playShootAnimation()
	self.characterAnimationController:playShootAnimation()
	self:recoil()

	self.ammo -= 1
	self.guiController:setAmmo(self.ammo)
	self:syncAmmoAttributes()

	local now = Workspace:GetServerTimeNow()
	local origin = camera.CFrame

	-- In 3rd person, advance the ray origin forward along the center-reticle ray to the character plane
	-- so shots go dead-center through the crosshair, pass server distance validation, and never hit behind the character.
	local character = player.Character
	local primaryPart = character and character.PrimaryPart
	if primaryPart then
		local forwardOffset = (primaryPart.Position - origin.Position):Dot(origin.LookVector)
		if forwardOffset > 1 then
			origin = CFrame.fromMatrix(
				origin.Position + origin.LookVector * forwardOffset,
				origin.RightVector,
				origin.UpVector
			)
		end
	end

	-- Keep touch camera-assist active even while tapping the FIRE button on mobile/tablet!
	if UserInputService.PreferredInput == Enum.PreferredInput.Touch then
		self.aimAssistController:updateTouchEligibility()
	end

	-- Difficulty-Scaled Magnetic Aim Assist (Strongest on Easy so young players & tablet/gamepad shooters hit reliably!)
	local assistedPoint, _ = findMagneticAlienAimPoint(origin.Position, origin.LookVector, range)
	if assistedPoint then
		origin = CFrame.lookAt(origin.Position, assistedPoint)
	end

	local rayDirections = getRayDirections(origin, raysPerShot, math.rad(spread), now)
	for index, direction in rayDirections do
		rayDirections[index] = direction * range
	end

	local rayResults = castRays(player, origin.Position, rayDirections, rayRadius)

	local tagged = {}
	local didTag = false
	for index, rayResult in rayResults do
		if rayResult.taggedHumanoid then
			tagged[tostring(index)] = rayResult.taggedHumanoid
			didTag = true
		end
	end

	if didTag then
		self.guiController:showHitmarker()
	end

	shootRemote:FireServer(now, self.blaster, origin, tagged)

	local muzzlePosition = self.viewModelController:getMuzzlePosition()
	drawRayResults(muzzlePosition, rayResults)

	self.shootHaptic:Play()
end

function BlasterController:startShooting()
	if player:GetAttribute("MenuOpen") == true then
		return
	end

	if self.ammo == 0 then
		self:reload()
		return
	end

	if not self:canShoot() or self.shooting then
		return
	end

	local fireMode = self.blaster:GetAttribute(Constants.FIRE_MODE_ATTRIBUTE)
	local rateOfFire = self.blaster:GetAttribute(Constants.RATE_OF_FIRE_ATTRIBUTE)

	if fireMode == Constants.FIRE_MODE.SEMI then
		self.shooting = true
		self:shoot()
		task.delay(60 / rateOfFire, function()
			self.shooting = false
			if self.ammo == 0 then
				self:reload()
			end
		end)
	elseif fireMode == Constants.FIRE_MODE.AUTO then
		task.spawn(function()
			self.shooting = true
			while self.activated and self:canShoot() do
				self:shoot()
				task.wait(60 / rateOfFire)
			end
			self.shooting = false
			if self.ammo == 0 then
				self:reload()
			end
		end)
	end
end

function BlasterController:reload()
	if not self:canReload() then
		return
	end

	local reloadTime = self.blaster:GetAttribute(Constants.RELOAD_TIME_ATTRIBUTE)
	local magazineSize = self.blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)

	self.viewModelController:playReloadAnimation(reloadTime)
	self.characterAnimationController:playReloadAnimation(reloadTime)

	self.reloading = true
	player:SetAttribute("ReloadDuration", reloadTime)
	player:SetAttribute("ReloadEndsAt", Workspace:GetServerTimeNow() + reloadTime)
	self.guiController:setReloading(self.reloading)
	self:syncAmmoAttributes()
	reloadRemote:FireServer(self.blaster)

	self.reloadTask = task.delay(reloadTime, function()
		self.ammo = magazineSize
		self.reloading = false
		self.reloadTask = nil
		player:SetAttribute("ReloadEndsAt", 0)
		self.guiController:setAmmo(self.ammo)
		self.guiController:setReloading(self.reloading)
		self:syncAmmoAttributes()
	end)
end

function BlasterController:activate()
	if player:GetAttribute("MenuOpen") == true then
		return
	end
	if self.activated then
		return
	end
	if UserInputService.PreferredInput == Enum.PreferredInput.Touch then
		self.aimAssistController:updateTouchEligibility()
	end
	self.activated = true
	self:startShooting()
end

function BlasterController:deactivate()
	if not self.activated then
		return
	end
	self.activated = false
end

function BlasterController:applyDifficultyAimAssistSettings()
	local prof = getActiveAimProfile()
	self.range = prof.Range
	self.fov = prof.Fov
	self.friction = prof.Friction
	self.tracking = prof.Tracking
	self.centering = tonumber(self.blaster:GetAttribute(Constants.AIM_ASSIST_CENTERING_STRENGTH_ATTRIBUTE)) or 0

	self.aimAssistController:setSubject(Workspace.CurrentCamera)
	self.aimAssistController:setRange(self.range)
	self.aimAssistController:setFieldOfView(self.fov)
	self.aimAssistController:setMethodStrength(AimAssistEnum.AimAssistMethod.Friction, self.friction)
	self.aimAssistController:setMethodStrength(AimAssistEnum.AimAssistMethod.Tracking, self.tracking)
	self.aimAssistController:setMethodStrength(AimAssistEnum.AimAssistMethod.Centering, self.centering)
end

function BlasterController:equip()
	if self.equipped then
		return
	end
	self.equipped = true

	local magSize = math.max(1, tonumber(self.blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)) or 32)
	local rawAmmo = tonumber(self.blaster:GetAttribute(Constants.AMMO_ATTRIBUTE)) or magSize
	self.ammo = math.clamp(rawAmmo, 0, magSize)
	self.reloading = (self.blaster:GetAttribute(Constants.RELOADING_ATTRIBUTE) == true)
	player:SetAttribute("ReloadEndsAt", 0)
	self:syncAmmoAttributes()

	self.aimAssistController:addTargetTag(Constants.AIM_ASSIST_TARGET_TAG)
	self.aimAssistController:addPlayerTargets(true, true)
	self:applyDifficultyAimAssistSettings()
	self.aimAssistController:setEasingFunc(
		AimAssistEnum.AimAssistEasingAttribute.Distance,
		function(distance: number): number
			if distance < Constants.AIM_ASSIST_MIN_RANGE then
				return 0
			else
				return 1
			end
		end
	)
	self.aimAssistController:setDebug(false)

	self.aimAssistController:enable()
	self.viewModelController:enable()

	self.guiController:setAmmo(self.ammo)
	self.guiController:setReloading(self.reloading)
	self.guiController:enable()

	self.touchInputController:enable()
	self.characterAnimationController:enable()

	self.humanoid = self.blaster.Parent:FindFirstChildOfClass("Humanoid")

	if self.lockStepConn then
		self.lockStepConn:Disconnect()
	end
	self.lockStepConn = RunService.RenderStepped:Connect(function()
		if not self.equipped or player:GetAttribute("MenuOpen") == true then
			if player:GetAttribute("AimAssistLocked") == true then
				player:SetAttribute("AimAssistLocked", false)
			end
			return
		end
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local range = math.min(tonumber(self.blaster:GetAttribute(Constants.RANGE_ATTRIBUTE)) or 900, 1000)
		local pt, _ = findMagneticAlienAimPoint(cam.CFrame.Position, cam.CFrame.LookVector, range)
		local locked = (pt ~= nil)
		if (player:GetAttribute("AimAssistLocked") == true) ~= locked then
			player:SetAttribute("AimAssistLocked", locked)
		end
	end)
end

function BlasterController:unequip()
	if not self.equipped then
		return
	end
	self.equipped = false

	if self.lockStepConn then
		self.lockStepConn:Disconnect()
		self.lockStepConn = nil
	end
	player:SetAttribute("AimAssistLocked", false)

	self:deactivate()

	if self.reloadTask then
		task.cancel(self.reloadTask)
		self.reloadTask = nil
	end
	self.reloading = false
	player:SetAttribute("IsReloading", false)
	player:SetAttribute("ReloadEndsAt", 0)

	self.aimAssistController:setDebug(false)
	self.aimAssistController:disable()
	self.viewModelController:disable()
	self.guiController:disable()
	self.touchInputController:disable()
	self.characterAnimationController:disable()
end

function BlasterController:initialize()
	table.insert(
		self.connections,
		self.blaster.Equipped:Connect(function()
			self:equip()
		end)
	)
	table.insert(
		self.connections,
		self.blaster.Unequipped:Connect(function()
			self:unequip()
		end)
	)
	table.insert(
		self.connections,
		self.blaster.Activated:Connect(function()
			self:activate()
		end)
	)
	table.insert(
		self.connections,
		self.blaster.Deactivated:Connect(function()
			self:deactivate()
		end)
	)
	table.insert(
		self.connections,
		player:GetAttributeChangedSignal("MenuOpen"):Connect(function()
			if player:GetAttribute("MenuOpen") == true then
				self:deactivate()
			end
		end)
	)
	table.insert(
		self.connections,
		UserInputService.InputBegan:Connect(function(inputObject: InputObject, processed: boolean)
			if processed then
				return
			end
			if
				inputObject.KeyCode == Constants.KEYBOARD_RELOAD_KEY_CODE
				or inputObject.KeyCode == Constants.GAMEPAD_RELOAD_KEY_CODE
			then
				self:reload()
			elseif inputObject.KeyCode == Enum.KeyCode.ButtonR2 then
				self:activate()
			end
		end)
	)
	table.insert(
		self.connections,
		UserInputService.InputEnded:Connect(function(inputObject: InputObject)
			if inputObject.KeyCode == Enum.KeyCode.ButtonR2 then
				self:deactivate()
			end
		end)
	)
	table.insert(
		self.connections,
		UserInputService.InputChanged:Connect(function(inputObject: InputObject, _)
			if
				inputObject.UserInputType == Enum.UserInputType.Gamepad1
				and (inputObject.KeyCode == Enum.KeyCode.Thumbstick1 or inputObject.KeyCode == Enum.KeyCode.Thumbstick2)
			then
				self.aimAssistController:updateGamepadEligibility(inputObject.KeyCode, inputObject.Position)
			end
		end)
	)
	table.insert(
		self.connections,
		UserInputService.TouchPan:Connect(function()
			self.aimAssistController:updateTouchEligibility()
		end)
	)

	table.insert(
		self.connections,
		coreShared:GetAttributeChangedSignal("Difficulty"):Connect(function()
			if self.equipped then
				self:applyDifficultyAimAssistSettings()
			end
		end)
	)

	table.insert(
		self.connections,
		player:GetAttributeChangedSignal("ReloadTrigger"):Connect(function()
			if self.equipped then
				self:reload()
			end
		end)
	)

	self.touchInputController:setReloadCallback(function()
		self:reload()
	end)

	-- If the server already equipped this blaster into player.Character before replication completed, equip immediately
	if self.blaster.Parent and player.Character and self.blaster.Parent == player.Character then
		task.defer(function()
			if self.blaster.Parent == player.Character then
				self:equip()
			end
		end)
	end
end

function BlasterController:destroy()
	self:unequip()
	disconnectAndClear(self.connections)
	self.aimAssistController:destroy()
	self.viewModelController:destroy()
	self.touchInputController:destroy()
	self.characterAnimationController:destroy()
	self.guiController:destroy()
end

return BlasterController

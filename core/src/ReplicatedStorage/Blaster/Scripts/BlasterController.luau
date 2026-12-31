local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Constants = require(ReplicatedStorage.Blaster.Constants)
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
local remotes = ReplicatedStorage.Blaster.Remotes
local shootRemote = remotes.Shoot
local reloadRemote = remotes.Reload

local random = Random.new()

local BlasterController = {}
BlasterController.__index = BlasterController

function BlasterController.new(blaster: Tool)
	local viewModelController = ViewModelController.new(blaster)
	local guiController = GuiController.new(blaster)
	local touchInputController = TouchInputController.new(blaster)
	local characterAnimationController = CharacterAnimationController.new(blaster)

	local self = {
		blaster = blaster,
		viewModelController = viewModelController,
		guiController = guiController,
		touchInputController = touchInputController,
		characterAnimationController = characterAnimationController,
		activated = false,
		equipped = false,
		shooting = false,
		lastShotAt = 0,
		ammo = tonumber(blaster:GetAttribute(Constants.AMMO_ATTRIBUTE))
			or tonumber(blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE))
			or 32,
		reloading = (blaster:GetAttribute(Constants.RELOADING_ATTRIBUTE) == true),
		connections = {},
		shootHaptic = blaster:FindFirstChild("Haptics") and blaster.Haptics:FindFirstChild("ShootHaptic"),
	}
	setmetatable(self, BlasterController)

	self:initialize()

	return self
end

function BlasterController:isHumanoidAlive(): boolean
	return self.humanoid ~= nil and self.humanoid.Health > 0
end

function BlasterController:canShoot(): boolean
	if player:GetAttribute("MenuOpen") == true then
		return false
	end
	return self:isHumanoidAlive() and self.equipped and self.ammo > 0 and not self.reloading
end

function BlasterController:syncAmmoAttributes()
	local magazineSize = math.max(1, tonumber(self.blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)) or 32)
	if self.ammo > magazineSize then
		self.ammo = magazineSize
	end
	player:SetAttribute("EquippedAmmo", self.ammo)
	player:SetAttribute("EquippedMaxAmmo", magazineSize)
	player:SetAttribute("IsReloading", self.reloading == true)
end

function BlasterController:canReload(): boolean
	if player:GetAttribute("MenuOpen") == true then
		return false
	end
	local magazineSize = math.max(1, tonumber(self.blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)) or 32)
	return self:isHumanoidAlive() and self.equipped and self.ammo < magazineSize and not self.reloading
end

function BlasterController:recoil()
	local recoilMin = self.blaster:GetAttribute(Constants.RECOIL_MIN_ATTRIBUTE)
	local recoilMax = self.blaster:GetAttribute(Constants.RECOIL_MAX_ATTRIBUTE)
	if not recoilMin or not recoilMax then
		return
	end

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

	local spread = tonumber(self.blaster:GetAttribute(Constants.SPREAD_ATTRIBUTE)) or 1.0
	local raysPerShot = math.max(1, tonumber(self.blaster:GetAttribute(Constants.RAYS_PER_SHOT_ATTRIBUTE)) or 1)
	local range = math.min(tonumber(self.blaster:GetAttribute(Constants.RANGE_ATTRIBUTE)) or 900, 1000)
	local rayRadius = tonumber(self.blaster:GetAttribute(Constants.RAY_RADIUS_ATTRIBUTE)) or 0.12

	self.lastShotAt = os.clock()
	self.viewModelController:playShootAnimation()
	self.characterAnimationController:playShootAnimation()
	self:recoil()

	self.ammo = math.max(0, self.ammo - 1)
	self.guiController:setAmmo(self.ammo)
	self:syncAmmoAttributes()

	local now = Workspace:GetServerTimeNow()
	local origin = camera.CFrame

	-- In 3rd person, advance the ray origin forward along the exact center-reticle ray to the character plane
	-- so shots go dead-straight through the crosshair (ZERO aim assist magnetism!), pass server distance validation,
	-- and never hit objects behind the character.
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

	if self.shootHaptic then
		self.shootHaptic:Play()
	end
end

function BlasterController:startShooting()
	if player:GetAttribute("MenuOpen") == true then
		return
	end

	if self.ammo <= 0 then
		self:reload()
		return
	end

	local rateOfFire = math.max(30, tonumber(self.blaster:GetAttribute(Constants.RATE_OF_FIRE_ATTRIBUTE)) or 300)
	local interval = 60 / rateOfFire

	-- Anti-wedge recovery: if a previous delayed semi/auto loop got interrupted on mobile/tablet, clear stale shooting flag
	if self.shooting and (os.clock() - self.lastShotAt) > (interval + 0.25) then
		self.shooting = false
	end

	if not self:canShoot() or self.shooting then
		return
	end

	local fireMode = self.blaster:GetAttribute(Constants.FIRE_MODE_ATTRIBUTE)

	if fireMode == Constants.FIRE_MODE.SEMI then
		self.shooting = true
		self:shoot()
		task.delay(interval, function()
			self.shooting = false
			if self.ammo <= 0 and self.equipped then
				self:reload()
			end
		end)
	else
		task.spawn(function()
			self.shooting = true
			while self.activated and self:canShoot() do
				local curRof = math.max(30, tonumber(self.blaster:GetAttribute(Constants.RATE_OF_FIRE_ATTRIBUTE)) or rateOfFire)
				self:shoot()
				task.wait(60 / curRof)
			end
			self.shooting = false
			if self.ammo <= 0 and self.equipped then
				self:reload()
			end
		end)
	end
end

function BlasterController:reload()
	if not self:canReload() then
		return
	end

	local reloadTime = math.max(0.25, tonumber(self.blaster:GetAttribute(Constants.RELOAD_TIME_ATTRIBUTE)) or 1.2)
	local magazineSize = math.max(1, tonumber(self.blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)) or 32)

	self.viewModelController:playReloadAnimation(reloadTime)
	self.characterAnimationController:playReloadAnimation(reloadTime)

	self.reloading = true
	player:SetAttribute("ReloadDuration", reloadTime)
	player:SetAttribute("ReloadEndsAt", Workspace:GetServerTimeNow() + reloadTime)
	self.guiController:setReloading(self.reloading)
	self:syncAmmoAttributes()
	reloadRemote:FireServer(self.blaster)

	self.reloadTask = task.delay(reloadTime, function()
		local latestMag = math.max(1, tonumber(self.blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)) or magazineSize)
		self.ammo = latestMag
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
		if not self.shooting and self:canShoot() then
			self:startShooting()
		end
		return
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

function BlasterController:equip()
	if self.equipped then
		return
	end
	self.equipped = true
	self.shooting = false
	self.activated = false

	local magSize = math.max(1, tonumber(self.blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)) or 32)
	local rawAmmo = tonumber(self.blaster:GetAttribute(Constants.AMMO_ATTRIBUTE)) or magSize
	self.ammo = math.clamp(rawAmmo, 0, magSize)
	self.reloading = (self.blaster:GetAttribute(Constants.RELOADING_ATTRIBUTE) == true)
	player:SetAttribute("ReloadEndsAt", 0)
	player:SetAttribute("AimAssistLocked", false)
	self:syncAmmoAttributes()

	self.viewModelController:enable()

	self.guiController:setAmmo(self.ammo)
	self.guiController:setReloading(self.reloading)
	self.guiController:enable()

	self.touchInputController:enable()
	self.characterAnimationController:enable()

	self.humanoid = self.blaster.Parent and self.blaster.Parent:FindFirstChildOfClass("Humanoid")
end

function BlasterController:unequip()
	if not self.equipped then
		return
	end
	self.equipped = false
	self.shooting = false
	player:SetAttribute("AimAssistLocked", false)

	self.touchInputController:cancelActiveTouch()
	self:deactivate()

	if self.reloadTask then
		task.cancel(self.reloadTask)
		self.reloadTask = nil
	end
	self.reloading = false
	player:SetAttribute("IsReloading", false)
	player:SetAttribute("ReloadEndsAt", 0)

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
				self.touchInputController:cancelActiveTouch()
				self:deactivate()
			end
		end)
	)
	table.insert(
		self.connections,
		self.blaster:GetAttributeChangedSignal(Constants.MAGAZINE_SIZE_ATTRIBUTE):Connect(function()
			local newMag = math.max(1, tonumber(self.blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)) or 32)
			local serverAmmo = tonumber(self.blaster:GetAttribute(Constants.AMMO_ATTRIBUTE))
			if serverAmmo and serverAmmo >= self.ammo then
				self.ammo = math.min(newMag, serverAmmo)
			end
			self.guiController:setAmmo(self.ammo)
			self:syncAmmoAttributes()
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
	self.viewModelController:destroy()
	self.touchInputController:destroy()
	self.characterAnimationController:destroy()
	self.guiController:destroy()
end

return BlasterController

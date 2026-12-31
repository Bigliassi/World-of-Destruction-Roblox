--!nocheck
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Constants = require(ReplicatedStorage.Blaster.Constants)
local disconnectAndClear = require(ReplicatedStorage.Utility.disconnectAndClear)
local lerp = require(ReplicatedStorage.Utility.lerp)
local bindSoundsToAnimationEvents = require(script.Parent.Parent.Utility.bindSoundsToAnimationEvents)

local camera = Workspace.CurrentCamera
local viewModels = ReplicatedStorage.Blaster.ViewModels
local audioTarget = SoundService.Audio.Busses.World.AudioCompressor

local FIRST_PERSON_THRESHOLD = 1.75

local ViewModelController = {}
ViewModelController.__index = ViewModelController

function ViewModelController.new(blaster: Tool)
	local handle = blaster:WaitForChild("Handle")
	local sounds = blaster:WaitForChild("Sounds")
	local worldMuzzle = blaster:FindFirstChild("MuzzleAttachment", true)

	local viewModelName = blaster:GetAttribute(Constants.VIEW_MODEL_ATTRIBUTE)
	local viewModelTemplate = viewModels:FindFirstChild(tostring(viewModelName)) or viewModels:FindFirstChild("PulsePistol") or viewModels:FindFirstChild("AutoBlaster")

	local viewModel = viewModelTemplate:Clone()
	local muzzle = viewModel:FindFirstChild("MuzzleAttachment", true)
	local leftMuzzle = viewModel:FindFirstChild("LeftMuzzleAttachment", true)
	assert(muzzle, `{viewModel} is missing MuzzleAttachment!`)

	local viewModelParts = {}
	for _, descendant in viewModel:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(viewModelParts, descendant)
		end
	end

	local animator = viewModel.AnimationController.Animator
	local animationsFolder = viewModel.Animations

	viewModel.Parent = ReplicatedStorage

	local animations = {}
	for _, animation in animationsFolder:GetChildren() do
		local animationTrack = animator:LoadAnimation(animation)
		animations[animation.Name] = animationTrack
		bindSoundsToAnimationEvents(animationTrack, sounds, audioTarget)
	end

	-- Unique RenderStep bind key per Tool instance so destroying/unequipping an old Tool NEVER unbinds a newly equipped Tool's ViewModel!
	local uniqueBindName = Constants.VIEW_MODEL_BIND_NAME .. "_" .. HttpService:GenerateGUID(false)

	local self = {
		enabled = false,
		bindName = uniqueBindName,
		blaster = blaster,
		handle = handle,
		model = viewModel,
		muzzle = muzzle,
		leftMuzzle = leftMuzzle,
		lastUsedMuzzle = muzzle,
		nextUseLeft = false,
		worldMuzzle = worldMuzzle,
		viewModelParts = viewModelParts,
		animations = animations,
		toolInstances = {},
		connections = {},
		stride = 0,
		bobbing = 0,
	}
	setmetatable(self, ViewModelController)

	return self
end

function ViewModelController:isFirstPerson(): boolean
	local activeCamera = Workspace.CurrentCamera
	if not activeCamera then
		return true
	end
	return (activeCamera.CFrame.Position - activeCamera.Focus.Position).Magnitude < FIRST_PERSON_THRESHOLD
end

function ViewModelController:update(deltaTime: number)
	local activeCamera = Workspace.CurrentCamera or camera
	if not activeCamera or not self.model then
		return
	end
	local firstPerson = self:isFirstPerson()

	-- In 1st person, show viewModel arms and hide character's held tool; in 3rd person, flip them.
	local toolModifier = if firstPerson then 1 else 0
	local viewModifier = if firstPerson then 0 else 1

	for _, instance in self.toolInstances do
		if instance.Parent then
			instance.LocalTransparencyModifier = toolModifier
		end
	end
	for _, part in self.viewModelParts do
		if part.Parent then
			part.LocalTransparencyModifier = viewModifier
		end
	end

	local vel = if self.handle and self.handle.Parent then self.handle.AssemblyLinearVelocity else Vector3.zero
	local moveSpeed = (vel * Vector3.new(1, 0, 1)).Magnitude
	local bobbingSpeed = moveSpeed * Constants.VIEW_MODEL_BOBBING_SPEED
	local bobbing = math.min(bobbingSpeed, 1)

	self.stride = (self.stride + bobbingSpeed * deltaTime) % (math.pi * 2)
	self.bobbing = lerp(self.bobbing, bobbing, math.min(deltaTime * Constants.VIEW_MODEL_BOBBING_TRANSITION_SPEED, 1))

	local x = math.sin(self.stride)
	local y = math.sin(self.stride * 2)
	local bobbingOffset = Vector3.new(x, y, 0) * Constants.VIEW_MODEL_BOBBING_AMOUNT * self.bobbing
	local bobbingCFrame = CFrame.new(bobbingOffset)

	self.model:PivotTo(activeCamera.CFrame * Constants.VIEW_MODEL_OFFSET * bobbingCFrame)
end

function ViewModelController:checkForToolInstance(instance: Instance)
	if not (instance:IsA("BasePart") or instance:IsA("Decal")) then
		return
	end

	local tool = instance:FindFirstAncestorOfClass("Tool")
	local offhand = instance:FindFirstAncestor("EquippedOffhandPistol")
	if not tool and not offhand then
		return
	end

	table.insert(self.toolInstances, instance)
end

function ViewModelController:hideToolInstances()
	local character = self.blaster.Parent
	if not character then
		return
	end

	table.insert(
		self.connections,
		character.DescendantAdded:Connect(function(descendant: Instance)
			self:checkForToolInstance(descendant)
		end)
	)

	table.insert(
		self.connections,
		character.DescendantRemoving:Connect(function(descendant: Instance)
			local index = table.find(self.toolInstances, descendant)
			if index then
				descendant.LocalTransparencyModifier = 0
				table.remove(self.toolInstances, index)
			end
		end)
	)

	for _, descendant in character:GetDescendants() do
		self:checkForToolInstance(descendant)
	end
end

function ViewModelController:stopHidingToolInstances()
	for _, instance in self.toolInstances do
		if instance.Parent then
			instance.LocalTransparencyModifier = 0
		end
	end
	table.clear(self.toolInstances)
	disconnectAndClear(self.connections)
end

function ViewModelController:getMuzzlePosition(): Vector3
	if not self:isFirstPerson() and self.worldMuzzle then
		return self.worldMuzzle.WorldPosition
	end
	local active = self.lastUsedMuzzle or self.muzzle
	return active.WorldPosition
end

function ViewModelController:playShootAnimation()
	self.animations.Shoot:Play(0)
	local chosenVmMuzzle = self.muzzle
	if self.leftMuzzle then
		if self.nextUseLeft then
			chosenVmMuzzle = self.leftMuzzle
		end
		self.nextUseLeft = not self.nextUseLeft
	end
	self.lastUsedMuzzle = chosenVmMuzzle

	local activeMuzzle = if self:isFirstPerson() then chosenVmMuzzle else (self.worldMuzzle or chosenVmMuzzle)
	local flash = activeMuzzle:FindFirstChild("FlashEmitter")
	local circle = activeMuzzle:FindFirstChild("CircleEmitter")
	if flash and flash:IsA("ParticleEmitter") then
		flash:Emit(1)
	end
	if circle and circle:IsA("ParticleEmitter") then
		circle:Emit(1)
	end
end

function ViewModelController:playReloadAnimation(reloadTime: number)
	self.animations.Shoot:Stop()
	local speed = self.animations.Reload.Length / reloadTime
	self.animations.Reload:Play(Constants.VIEW_MODEL_RELOAD_FADE_TIME, 1, speed)
end

function ViewModelController:enable()
	if self.enabled then
		return
	end
	self.enabled = true

	RunService:BindToRenderStep(
		self.bindName,
		Enum.RenderPriority.Camera.Value + 2,
		function(deltaTime: number)
			self:update(deltaTime)
		end
	)
	self.model.Parent = Workspace
	self:hideToolInstances()

	self.animations.Idle:Play()
	self.animations.Equip:Play(0)
end

function ViewModelController:disable()
	if not self.enabled then
		return
	end
	self.enabled = false

	pcall(function()
		RunService:UnbindFromRenderStep(self.bindName)
	end)
	if self.model then
		self.model.Parent = ReplicatedStorage
	end
	self:stopHidingToolInstances()

	for _, animation in self.animations do
		animation:Stop(0)
	end
end

function ViewModelController:destroy()
	disconnectAndClear(self.connections)
	self:disable()
	if self.model then
		self.model:Destroy()
	end
end

return ViewModelController

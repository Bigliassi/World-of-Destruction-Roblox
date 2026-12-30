local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Constants = require(ReplicatedStorage.Blaster.Constants)
local InputCategorizer = require(script.Parent.InputCategorizer)
local disconnectAndClear = require(ReplicatedStorage.Utility.disconnectAndClear)
local playSoundFromSource = require(ReplicatedStorage.Blaster.Utility.playSoundFromSource)

local player = Players.LocalPlayer
local playerGui = player.PlayerGui
local blasterGuiTemplate = script.BlasterGui
local reticleGuiTemplate = script.ReticleGui
local hitmarkerSound = script.Hitmarker
local audioTarget = SoundService.Audio.Busses.UI.AudioCompressor

local AMMO_TEXT_FORMAT_STRING = `<font transparency="0.5">%s</font>%s`

local GuiController = {}
GuiController.__index = GuiController

function GuiController.new(blaster: Tool)
	local magazineSize = blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)
	local leadingZeros = #tostring(magazineSize)

	local blasterGui = blasterGuiTemplate:Clone()
	blasterGui.Blaster.IconLabel.Image = blaster.TextureId
	blasterGui.Blaster.Ammo.MagazineLabel.Text = `/{magazineSize}`
	blasterGui.Enabled = false
	blasterGui.Parent = playerGui

	local reticleGui = reticleGuiTemplate:Clone()
	reticleGui.Enabled = false
	reticleGui.Parent = playerGui

	local scaleTweenInfo = TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	local transparencyTweenInfo = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	local hitmarkerScaleTween = TweenService:Create(reticleGui.Hitmarker.UIScale, scaleTweenInfo, { Scale = 1 })
	local hitmarkerTransparencyTween =
		TweenService:Create(reticleGui.Hitmarker, transparencyTweenInfo, { GroupTransparency = 1 })

	local self = {
		blaster = blaster,
		blasterGui = blasterGui,
		reticleGui = reticleGui,
		hitmarkerScaleTween = hitmarkerScaleTween,
		hitmarkerTransparencyTween = hitmarkerTransparencyTween,
		enabled = false,
		leadingZeros = leadingZeros,
		ammo = 0,
		reloading = false,
		connections = {},
	}
	setmetatable(self, GuiController)
	self:initialize()
	return self
end

function GuiController:initialize()
	table.insert(
		self.connections,
		self.blasterGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			self:updateScale()
		end)
	)

	table.insert(
		self.connections,
		InputCategorizer.lastInputCategoryChanged:Connect(function()
			self:updateAlignment()
		end)
	)

	self:updateScale()
	self:updateAlignment()
end

function GuiController:updateScale()
	local minScreenSize = math.min(self.blasterGui.AbsoluteSize.X, self.blasterGui.AbsoluteSize.Y)
	local isSmallScreen = minScreenSize < Constants.UI_SMALL_SCREEN_THRESHOLD
	self.blasterGui.UIScale.Scale = if isSmallScreen then Constants.UI_SMALL_SCREEN_SCALE else 1
end

function GuiController:updateAlignment()
	local lastInputCategory = InputCategorizer.getLastInputCategory()
	if lastInputCategory == InputCategorizer.InputCategory.Touch then
		-- On Touch, CoreUI's bottom-center RELOAD pill already shows live Ammo/Mag cleanly without covering center view!
		self.blasterGui.Blaster.Visible = false
	else
		self.blasterGui.Blaster.Visible = true
		self.blasterGui.Blaster.AnchorPoint = Vector2.new(1, 1)
		self.blasterGui.Blaster.Position = UDim2.fromScale(1, 1)
	end
end

function GuiController:updateAmmoText()
	local zeroText = ""
	local ammoText = ""

	if self.reloading then
		zeroText = string.rep("-", self.leadingZeros)
	else
		ammoText = tostring(self.ammo)
		local numZeros = self.leadingZeros - #ammoText
		if numZeros > 0 then
			zeroText = string.rep("0", numZeros)
		end
	end

	self.blasterGui.Blaster.Ammo.AmmoLabel.Text = string.format(AMMO_TEXT_FORMAT_STRING, zeroText, ammoText)
end

function GuiController:setAmmo(ammo: number)
	self.ammo = ammo
	self:updateAmmoText()
end

function GuiController:setReloading(reloading: boolean)
	self.reloading = reloading
	self:updateAmmoText()
end

function GuiController:showHitmarker()
	task.delay(Constants.HITMARKER_SOUND_DELAY, function()
		playSoundFromSource(hitmarkerSound, audioTarget)
	end)

	if self.hitmarkerScaleTween.PlaybackState == Enum.PlaybackState.Playing then
		self.hitmarkerScaleTween:Cancel()
	end
	if self.hitmarkerTransparencyTween.PlaybackState == Enum.PlaybackState.Playing then
		self.hitmarkerTransparencyTween:Cancel()
	end

	self.reticleGui.Hitmarker.GroupTransparency = 0
	self.reticleGui.Hitmarker.UIScale.Scale = 2

	self.hitmarkerScaleTween:Play()
	self.hitmarkerTransparencyTween:Play()
end

function GuiController:enable()
	if self.enabled then
		return
	end
	self.enabled = true
	self:updateAlignment()
	self.blasterGui.Enabled = true
	self.reticleGui.Enabled = true

	if UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse and player:GetAttribute("ModalOpen") ~= true then
		UserInputService.MouseIconEnabled = false
	end
end

function GuiController:disable()
	if not self.enabled then
		return
	end
	self.enabled = false
	self.blasterGui.Enabled = false
	self.reticleGui.Enabled = false

	UserInputService.MouseIconEnabled = true
end

function GuiController:destroy()
	self:disable()
	disconnectAndClear(self.connections)
	self.blasterGui:Destroy()
	self.reticleGui:Destroy()
end

return GuiController

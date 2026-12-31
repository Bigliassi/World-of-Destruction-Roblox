local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Constants = require(ReplicatedStorage.Blaster.Constants)
local InputCategorizer = require(script.Parent.InputCategorizer)
local disconnectAndClear = require(ReplicatedStorage.Utility.disconnectAndClear)

local player = Players.LocalPlayer
local playerGui = player.PlayerGui
local touchGuiTemplate = script.BlasterTouchGui

local TouchInputController = {}
TouchInputController.__index = TouchInputController

local function addButtonCaption(btn: GuiObject, text: string, yOffset: number)
	if btn:FindFirstChild("KidCaption") then
		return
	end
	local lbl = Instance.new("TextLabel")
	lbl.Name = "KidCaption"
	lbl.AnchorPoint = Vector2.new(0.5, 1)
	lbl.Position = UDim2.new(0.5, 0, 1, yOffset)
	lbl.Size = UDim2.new(1, 16, 0, 20)
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.TextSize = 13
	lbl.TextColor3 = Color3.new(1, 1, 1)
	lbl.TextStrokeColor3 = Color3.fromRGB(14, 18, 28)
	lbl.TextStrokeTransparency = 0.15
	lbl.Text = text
	lbl.Parent = btn
end

function TouchInputController.new(blaster: Tool)
	local touchGui = touchGuiTemplate:Clone()
	touchGui.Enabled = false
	addButtonCaption(touchGui.Buttons.ReloadButton, "RELOAD", -4)
	addButtonCaption(touchGui.Buttons.ShootButton, "FIRE", -8)
	touchGui.Parent = playerGui

	local self = {
		blaster = blaster,
		gui = touchGui,
		enabled = false,
		shootInputObject = nil,
		connections = {},
	}
	setmetatable(self, TouchInputController)
	return self
end

function TouchInputController:updateScale()
	local minScreenSize = math.min(self.gui.AbsoluteSize.X, self.gui.AbsoluteSize.Y)
	local isSmallScreen = minScreenSize < Constants.UI_SMALL_SCREEN_THRESHOLD
	self.gui.UIScale.Scale = if isSmallScreen then Constants.UI_SMALL_SCREEN_SCALE else 1
end

function TouchInputController:cancelActiveTouch()
	if self.shootInputObject ~= nil then
		self.shootInputObject = nil
		if self.blaster and self.blaster.Parent then
			self.blaster:Deactivate()
		end
	end
end

function TouchInputController:refreshTouchVisibility()
	local isTouch = (InputCategorizer.getLastInputCategory() == InputCategorizer.InputCategory.Touch)
		or (UserInputService.PreferredInput == Enum.PreferredInput.Touch)
	local inCombat = (tostring(player:GetAttribute("Location") or "Hangar") == "City")
		and (player:GetAttribute("ModalOpen") ~= true)
		and (player:GetAttribute("IsDowned") ~= true)
	if self.enabled and isTouch and inCombat then
		self.gui.Enabled = true
		self.blaster.ManualActivationOnly = true
	else
		self:cancelActiveTouch()
		self.gui.Enabled = false
		self.blaster.ManualActivationOnly = false
	end
end

function TouchInputController:enableTouchInput()
	self:refreshTouchVisibility()
end

function TouchInputController:disableTouchInput()
	self:cancelActiveTouch()
	self.gui.Enabled = false
	self.blaster.ManualActivationOnly = false
end

function TouchInputController:onReloadButtonInput(inputObject: InputObject?)
	if inputObject and inputObject.UserInputType ~= Enum.UserInputType.Touch and inputObject.UserInputType ~= Enum.UserInputType.MouseButton1 then
		return
	end
	if self.reloadCallback then
		self.reloadCallback()
	end
end

function TouchInputController:onShootButtonInput(inputObject: InputObject)
	if inputObject.UserInputType ~= Enum.UserInputType.Touch and inputObject.UserInputType ~= Enum.UserInputType.MouseButton1 then
		return
	end
	if player:GetAttribute("MenuOpen") == true then
		return
	end

	self.shootInputObject = inputObject
	self.blaster:Activate()
end

function TouchInputController:onInputEnded(inputObject: InputObject)
	if self.shootInputObject == inputObject then
		self.shootInputObject = nil
		if self.blaster and self.blaster.Parent then
			self.blaster:Deactivate()
		end
	end
end

function TouchInputController:setReloadCallback(callback: () -> ())
	self.reloadCallback = callback
end

function TouchInputController:enable()
	if self.enabled then
		return
	end

	self.enabled = true

	table.insert(
		self.connections,
		InputCategorizer.lastInputCategoryChanged:Connect(function()
			self:refreshTouchVisibility()
		end)
	)

	table.insert(
		self.connections,
		UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
			self:refreshTouchVisibility()
		end)
	)

	for _, attr in { "Location", "ModalOpen", "IsDowned" } do
		table.insert(
			self.connections,
			player:GetAttributeChangedSignal(attr):Connect(function()
				self:refreshTouchVisibility()
			end)
		)
	end

	table.insert(
		self.connections,
		self.gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			self:updateScale()
		end)
	)

	table.insert(
		self.connections,
		self.gui.Buttons.ShootButton.InputBegan:Connect(function(inputObject: InputObject)
			if inputObject.UserInputState == Enum.UserInputState.Change then
				return
			end
			self:onShootButtonInput(inputObject)
		end)
	)

	table.insert(
		self.connections,
		self.gui.Buttons.ShootButton.InputEnded:Connect(function(inputObject: InputObject)
			self:onInputEnded(inputObject)
		end)
	)

	table.insert(
		self.connections,
		self.gui.Buttons.ReloadButton.InputBegan:Connect(function(inputObject: InputObject)
			if inputObject.UserInputState == Enum.UserInputState.Change then
				return
			end
			self:onReloadButtonInput(inputObject)
		end)
	)

	table.insert(
		self.connections,
		self.gui.Buttons.ReloadButton.Activated:Connect(function()
			self:onReloadButtonInput(nil)
		end)
	)

	table.insert(
		self.connections,
		UserInputService.InputEnded:Connect(function(inputObject: InputObject)
			self:onInputEnded(inputObject)
		end)
	)

	self:refreshTouchVisibility()
	self:updateScale()
end

function TouchInputController:disable()
	if not self.enabled then
		return
	end

	self.enabled = false
	self:disableTouchInput()
	disconnectAndClear(self.connections)
end

function TouchInputController:onLastInputCategoryChanged()
	self:refreshTouchVisibility()
end

function TouchInputController:destroy()
	self:disable()
	self.gui:Destroy()
end

return TouchInputController

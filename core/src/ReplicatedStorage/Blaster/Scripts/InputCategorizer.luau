--!strict
-- Uses Roblox's modern UserInputService.PreferredInput API so Touch (iPad/Phone),
-- Gamepad (PS5/Xbox), and KeyboardAndMouse layouts switch immediately and reliably.
local UserInputService = game:GetService("UserInputService")

local lastInputCategoryChangedEvent = Instance.new("BindableEvent")

local InputCategory = {
	KeyboardAndMouse = "KeyboardAndMouse",
	Gamepad = "Gamepad",
	Touch = "Touch",
	Unknown = "Unknown",
}

local InputCategorizer = {
	InputCategory = InputCategory,
	lastInputCategoryChanged = lastInputCategoryChangedEvent.Event,
	_lastInputCategory = InputCategory.Unknown,
	_initialized = false,
}

local function categoryFromPreferred(preferred: Enum.PreferredInput): string
	if preferred == Enum.PreferredInput.Touch then
		return InputCategory.Touch
	elseif preferred == Enum.PreferredInput.Gamepad then
		return InputCategory.Gamepad
	elseif preferred == Enum.PreferredInput.KeyboardAndMouse then
		return InputCategory.KeyboardAndMouse
	end
	return InputCategory.KeyboardAndMouse
end

function InputCategorizer.getLastInputCategory(): string
	return InputCategorizer._lastInputCategory
end

function InputCategorizer._setLastInputCategory(inputCategory: string)
	if InputCategorizer._lastInputCategory ~= inputCategory then
		InputCategorizer._lastInputCategory = inputCategory
		lastInputCategoryChangedEvent:Fire(inputCategory)
	end
end

function InputCategorizer._initialize()
	if InputCategorizer._initialized then
		return
	end
	InputCategorizer._initialized = true

	InputCategorizer._setLastInputCategory(categoryFromPreferred(UserInputService.PreferredInput))

	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		InputCategorizer._setLastInputCategory(categoryFromPreferred(UserInputService.PreferredInput))
	end)
end

InputCategorizer._initialize()

return InputCategorizer

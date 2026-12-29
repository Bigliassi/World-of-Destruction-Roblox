--!strict
-- Small top-center wave pill: "WAVE 2  3 LEFT" during a wave, "NEXT WAVE 5" between waves.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local coreShared = ReplicatedStorage:WaitForChild("Core")
local player = Players.LocalPlayer

local gui = Instance.new("ScreenGui")
gui.Name = "WaveHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = player:WaitForChild("PlayerGui")

local guiScale = Instance.new("UIScale")
guiScale.Parent = gui

local pill = Instance.new("Frame")
pill.Name = "Pill"
pill.AnchorPoint = Vector2.new(0.5, 0)
pill.Position = UDim2.new(0.5, 0, 0, 10)
pill.Size = UDim2.fromOffset(260, 44)
pill.BackgroundColor3 = Color3.fromRGB(18, 22, 30)
pill.BackgroundTransparency = 0.25
pill.Visible = false
pill.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(1, 0)
corner.Parent = pill

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(255, 255, 255)
stroke.Transparency = 0.85
stroke.Thickness = 1
stroke.Parent = pill

local scale = Instance.new("UIScale")
scale.Parent = pill

local label = Instance.new("TextLabel")
label.BackgroundTransparency = 1
label.Size = UDim2.fromScale(1, 1)
label.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
label.TextSize = 20
label.TextColor3 = Color3.fromRGB(240, 244, 250)
label.RichText = true
label.Parent = pill

local ACCENT = "#7CF2C4"
local lastText = ""

local function refresh()
	local phase = coreShared:GetAttribute("Phase")
	local wave = coreShared:GetAttribute("Wave") or 0
	local left = coreShared:GetAttribute("AliensLeft") or 0
	local countdown = coreShared:GetAttribute("Countdown") or 0

	local text: string
	if phase == "Wave" then
		text = string.format('WAVE %d   <font color="%s">%d LEFT</font>', wave, ACCENT, left)
	elseif phase == "Intermission" and countdown > 0 then
		text = string.format('WAVE %d IN <font color="%s">%d</font>', wave, ACCENT, countdown)
	else
		pill.Visible = false
		return
	end

	pill.Visible = true
	label.Text = text
	if text ~= lastText then
		lastText = text
		scale.Scale = 1.08
		TweenService:Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end
end

local function updateResponsiveScale()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local h = camera.ViewportSize.Y
	guiScale.Scale = if h >= 950 then 1.25 elseif h >= 780 then 1.12 else 1
end

if workspace.CurrentCamera then
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveScale)
	updateResponsiveScale()
end

for _, attribute in { "Phase", "Wave", "AliensLeft", "Countdown" } do
	coreShared:GetAttributeChangedSignal(attribute):Connect(refresh)
end
refresh()

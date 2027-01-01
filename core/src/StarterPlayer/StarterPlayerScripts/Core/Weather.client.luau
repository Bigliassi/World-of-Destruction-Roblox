--!strict
-- Gentle cold grey weather outdoors in Leo's City only (never snows/rains inside the indoor 3D Hangar).
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local terrain = Workspace:WaitForChild("Terrain")
local clouds = terrain:FindFirstChildOfClass("Clouds")
local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")

local canopy = Instance.new("Part")
canopy.Name = "WeatherCanopy"
canopy.Size = Vector3.new(90, 1, 90)
canopy.Transparency = 1
canopy.Anchored = true
canopy.CanCollide = false
canopy.CanQuery = false
canopy.CanTouch = false
canopy.CastShadow = false
canopy:AddTag("RayExclude")
canopy.Parent = Workspace

local snow = Instance.new("ParticleEmitter")
snow.Name = "Snow"
snow.Texture = "rbxasset://textures/particles/sparkles_main.dds"
snow.Color = ColorSequence.new(Color3.fromRGB(235, 242, 250))
snow.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.15, 0.35),
	NumberSequenceKeypoint.new(0.85, 0.4),
	NumberSequenceKeypoint.new(1, 1),
})
snow.Size = NumberSequence.new(0.16)
snow.Lifetime = NumberRange.new(4.5, 6.5)
snow.Speed = NumberRange.new(7, 10)
snow.EmissionDirection = Enum.NormalId.Bottom
snow.SpreadAngle = Vector2.new(18, 18)
snow.Acceleration = Vector3.new(1.5, -1.5, 0.8)
snow.Rate = 0
snow.LightInfluence = 0.7
snow.Parent = canopy

local rain = Instance.new("ParticleEmitter")
rain.Name = "Rain"
rain.Texture = "rbxasset://textures/particles/smoke_main.dds"
rain.Color = ColorSequence.new(Color3.fromRGB(195, 210, 226))
rain.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.1, 0.75),
	NumberSequenceKeypoint.new(0.9, 0.78),
	NumberSequenceKeypoint.new(1, 1),
})
rain.Size = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.13),
	NumberSequenceKeypoint.new(1, 0.08),
})
rain.Squash = NumberSequence.new(2.4)
rain.Lifetime = NumberRange.new(1.1, 1.5)
rain.Speed = NumberRange.new(42, 52)
rain.EmissionDirection = Enum.NormalId.Bottom
rain.SpreadAngle = Vector2.new(4, 4)
rain.Rate = 0
rain.LightInfluence = 0.8
rain.Parent = canopy

local targetSnow = 28
local targetRain = 0
local targetOutdoorDensity = 0.28
local INDOOR_LOBBY_DENSITY = 0.08

local function applyLocationAtmosphere()
	if not atmosphere then
		return
	end
	local inCity = (player:GetAttribute("Location") or "Hangar") == "City"
	atmosphere.Density = if inCity then targetOutdoorDensity else INDOOR_LOBBY_DENSITY
end

player:GetAttributeChangedSignal("Location"):Connect(applyLocationAtmosphere)
applyLocationAtmosphere()

RunService.Heartbeat:Connect(function()
	local inCity = (player:GetAttribute("Location") or "Hangar") == "City"
	if not inCity then
		snow.Enabled = false
		rain.Enabled = false
		if atmosphere and atmosphere.Density ~= INDOOR_LOBBY_DENSITY then
			atmosphere.Density = INDOOR_LOBBY_DENSITY
		end
		return
	end
	snow.Enabled = true
	rain.Enabled = true
	snow.Rate = targetSnow
	rain.Rate = targetRain
	local camera = Workspace.CurrentCamera
	if camera then
		local pos = camera.CFrame.Position
		canopy.CFrame = CFrame.new(pos.X, pos.Y + 26, pos.Z)
	end
end)

local STATES = {
	{ snowRate = 32, rainRate = 0, cloudCover = 0.84, density = 0.28, holdSeconds = 50 },
	{ snowRate = 10, rainRate = 0, cloudCover = 0.80, density = 0.25, holdSeconds = 45 },
	{ snowRate = 0, rainRate = 45, cloudCover = 0.89, density = 0.31, holdSeconds = 45 },
}

task.spawn(function()
	local index = 1
	while true do
		local state = STATES[index]
		targetSnow = state.snowRate
		targetRain = state.rainRate
		targetOutdoorDensity = state.density
		local tweenInfo = TweenInfo.new(8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
		if clouds then
			TweenService:Create(clouds, tweenInfo, { Cover = state.cloudCover }):Play()
		end
		if atmosphere and (player:GetAttribute("Location") or "Hangar") == "City" then
			TweenService:Create(atmosphere, tweenInfo, { Density = state.density }):Play()
		end
		task.wait(state.holdSeconds)
		index = (index % #STATES) + 1
	end
end)

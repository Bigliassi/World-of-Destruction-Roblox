--!strict
-- Gentle cold grey weather around the camera: slow transitions between light snow flurries,
-- overcast mist, and cold drizzle. Costs one non-queryable client part.
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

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
	NumberSequenceKeypoint.new(0.15, 0.25),
	NumberSequenceKeypoint.new(0.85, 0.3),
	NumberSequenceKeypoint.new(1, 1),
})
snow.Size = NumberSequence.new(0.18)
snow.Lifetime = NumberRange.new(4.5, 6.5)
snow.Speed = NumberRange.new(7, 11)
snow.EmissionDirection = Enum.NormalId.Bottom
snow.SpreadAngle = Vector2.new(18, 18)
snow.Acceleration = Vector3.new(1.8, -1.5, 0.8)
snow.Rate = 45
snow.LightInfluence = 0.7
snow.Parent = canopy

local rain = Instance.new("ParticleEmitter")
rain.Name = "Rain"
rain.Texture = "rbxasset://textures/particles/smoke_main.dds"
rain.Color = ColorSequence.new(Color3.fromRGB(195, 210, 226))
rain.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.1, 0.72),
	NumberSequenceKeypoint.new(0.9, 0.75),
	NumberSequenceKeypoint.new(1, 1),
})
rain.Size = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.14),
	NumberSequenceKeypoint.new(1, 0.08),
})
rain.Squash = NumberSequence.new(2.4)
rain.Lifetime = NumberRange.new(1.1, 1.5)
rain.Speed = NumberRange.new(42, 54)
rain.EmissionDirection = Enum.NormalId.Bottom
rain.SpreadAngle = Vector2.new(4, 4)
rain.Rate = 0
rain.LightInfluence = 0.8
rain.Parent = canopy

RunService.Heartbeat:Connect(function()
	local camera = Workspace.CurrentCamera
	if camera then
		local pos = camera.CFrame.Position
		canopy.CFrame = CFrame.new(pos.X, pos.Y + 26, pos.Z)
	end
end)

type WeatherState = {
	snowRate: number,
	rainRate: number,
	cloudCover: number,
	density: number,
	holdSeconds: number,
}

local STATES: { WeatherState } = {
	{ snowRate = 55, rainRate = 0, cloudCover = 0.86, density = 0.30, holdSeconds = 48 }, -- cold snow flurries
	{ snowRate = 14, rainRate = 0, cloudCover = 0.82, density = 0.27, holdSeconds = 42 }, -- crisp grey overcast
	{ snowRate = 0, rainRate = 65, cloudCover = 0.91, density = 0.33, holdSeconds = 45 }, -- cold drizzle
}

local function rampRate(emitter: ParticleEmitter, targetRate: number, duration: number)
	local startRate = emitter.Rate
	local steps = 20
	task.spawn(function()
		for i = 1, steps do
			emitter.Rate = startRate + (targetRate - startRate) * (i / steps)
			task.wait(duration / steps)
		end
	end)
end

task.spawn(function()
	local index = 1
	while true do
		local state = STATES[index]
		local tweenInfo = TweenInfo.new(8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
		rampRate(snow, state.snowRate, 8)
		rampRate(rain, state.rainRate, 8)
		if clouds then
			TweenService:Create(clouds, tweenInfo, { Cover = state.cloudCover }):Play()
		end
		if atmosphere then
			TweenService:Create(atmosphere, tweenInfo, { Density = state.density }):Play()
		end
		task.wait(state.holdSeconds)
		index = (index % #STATES) + 1
	end
end)

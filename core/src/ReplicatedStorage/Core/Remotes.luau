--!strict
-- Shared RemoteEvents / RemoteFunctions under ReplicatedStorage.Core.RemoteEndpoints.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local coreFolder = ReplicatedStorage:WaitForChild("Core")

local function ensureFolder(parent: Instance, name: string): Folder
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Folder") then
		return existing
	end
	if RunService:IsServer() then
		local folder = Instance.new("Folder")
		folder.Name = name
		folder.Parent = parent
		return folder
	end
	return parent:WaitForChild(name) :: Folder
end

local function ensureEvent(parent: Instance, name: string): RemoteEvent
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	if RunService:IsServer() then
		local ev = Instance.new("RemoteEvent")
		ev.Name = name
		ev.Parent = parent
		return ev
	end
	return parent:WaitForChild(name) :: RemoteEvent
end

local function ensureFunction(parent: Instance, name: string): RemoteFunction
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("RemoteFunction") then
		return existing
	end
	if RunService:IsServer() then
		local fn = Instance.new("RemoteFunction")
		fn.Name = name
		fn.Parent = parent
		return fn
	end
	return parent:WaitForChild(name) :: RemoteFunction
end

local remotesFolder = ensureFolder(coreFolder, "RemoteEndpoints")

local Remotes = {
	ShopAction = ensureFunction(remotesFolder, "ShopAction"),
	GetProfile = ensureFunction(remotesFolder, "GetProfile"),
	ProfileUpdated = ensureEvent(remotesFolder, "ProfileUpdated"),
	StageAction = ensureEvent(remotesFolder, "StageAction"),
	StageResult = ensureEvent(remotesFolder, "StageResult"),
	CrateUnboxed = ensureEvent(remotesFolder, "CrateUnboxed"),
	GrenadeAction = ensureEvent(remotesFolder, "GrenadeAction"),
	TutorialAction = ensureEvent(remotesFolder, "TutorialAction"),
	Toast = ensureEvent(remotesFolder, "Toast"),
	HitFeedback = ensureEvent(remotesFolder, "HitFeedback"),
	PlayerDamaged = ensureEvent(remotesFolder, "PlayerDamaged"),
	SprintAction = ensureEvent(remotesFolder, "SprintAction"),
	PodState = ensureEvent(remotesFolder, "PodState"),
	WipePrompt = ensureEvent(remotesFolder, "WipePrompt"),
	OpenModal = ensureEvent(remotesFolder, "OpenModal"),
}

return Remotes

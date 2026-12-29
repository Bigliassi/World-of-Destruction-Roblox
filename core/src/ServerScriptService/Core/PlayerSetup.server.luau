--!strict
-- Puts every player on one co-op team, lets blaster shots pass through teammates,
-- and keeps respawns quick.
local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Teams = game:GetService("Teams")

local Config = require(ReplicatedStorage.Core.Config)

local TEAM_NAME = Config.Player.TeamName

Players.RespawnTime = Config.Player.RespawnTime

-- The FPS System casts rays in the shooter's team collision group, so teammates never block each other's shots.
if not PhysicsService:IsCollisionGroupRegistered(TEAM_NAME) then
	PhysicsService:RegisterCollisionGroup(TEAM_NAME)
end
PhysicsService:CollisionGroupSetCollidable(TEAM_NAME, TEAM_NAME, false)

local team = Teams:FindFirstChild(TEAM_NAME) :: Team?
if not team then
	local newTeam = Instance.new("Team")
	newTeam.Name = TEAM_NAME
	newTeam.TeamColor = BrickColor.new("Cyan")
	newTeam.AutoAssignable = true
	newTeam.Parent = Teams
	team = newTeam
end

local function setCollisionGroup(instance: Instance)
	if instance:IsA("BasePart") then
		instance.CollisionGroup = TEAM_NAME
	end
end

local function onCharacterAdded(character: Model)
	for _, descendant in character:GetDescendants() do
		setCollisionGroup(descendant)
	end
	character.DescendantAdded:Connect(setCollisionGroup)
end

local function onPlayerAdded(player: Player)
	player.Team = team
	player.Neutral = false
	player.CharacterAdded:Connect(onCharacterAdded)
	if player.Character then
		onCharacterAdded(player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end

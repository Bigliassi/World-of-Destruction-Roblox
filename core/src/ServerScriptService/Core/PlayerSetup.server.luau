--!strict
-- Configures the co-op Defenders team and PhysicsService collision groups:
--   * Defenders <-> Defenders : false (teammates never block each other's bodies or blaster shots)
--   * Defenders <-> Aliens    : true  (blaster Spherecasts in Defenders group hit 100% of alien & core parts)
--   * Defenders <-> Vehicles  : false (cars never fling teammates or snag on seated driver limbs)
--   * Vehicles  <-> Aliens    : false (cars never snag or shake on alien rigs; bumper sweep handles ramming)
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Teams = game:GetService("Teams")

local Config = require(ReplicatedStorage.Core.Config)

local TEAM_NAME = Config.Player.TeamName

Players.RespawnTime = Config.Player.RespawnTime

for _, groupName in { TEAM_NAME, "Aliens", "DeadAliens", "Vehicles" } do
	if not PhysicsService:IsCollisionGroupRegistered(groupName) then
		PhysicsService:RegisterCollisionGroup(groupName)
	end
end

PhysicsService:CollisionGroupSetCollidable(TEAM_NAME, TEAM_NAME, false)
PhysicsService:CollisionGroupSetCollidable(TEAM_NAME, "Aliens", true)
PhysicsService:CollisionGroupSetCollidable(TEAM_NAME, "DeadAliens", false)
PhysicsService:CollisionGroupSetCollidable("Aliens", "DeadAliens", false)
PhysicsService:CollisionGroupSetCollidable("DeadAliens", "DeadAliens", false)
PhysicsService:CollisionGroupSetCollidable("Vehicles", "DeadAliens", false)
PhysicsService:CollisionGroupSetCollidable(TEAM_NAME, "Vehicles", false)
PhysicsService:CollisionGroupSetCollidable("Vehicles", "Aliens", false)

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

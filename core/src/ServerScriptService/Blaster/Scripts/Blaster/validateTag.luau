--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local castRays = require(ReplicatedStorage.Blaster.Utility.castRays)
local canPlayerDamageHumanoid = require(ReplicatedStorage.Blaster.Utility.canPlayerDamageHumanoid)

local DIRECTION_BUFFER_CONSTANT = 10
local WALL_DISTANCE_BUFFER_CONSTANT = 5

local function validateTag(
	player: Player,
	taggedHumanoid: Humanoid,
	position: Vector3,
	direction: Vector3,
	rayResult: castRays.RayResult
): boolean
	if not canPlayerDamageHumanoid(player, taggedHumanoid) then
		return false
	end

	local character = taggedHumanoid:FindFirstAncestorOfClass("Model")
	if not character then
		return false
	end

	local bboxCF, bboxSize = character:GetBoundingBox()
	local centerPos = bboxCF.Position
	local halfDiag = bboxSize.Magnitude * 0.5
	local dirBuffer = math.max(DIRECTION_BUFFER_CONSTANT, halfDiag + 6.0)
	local wallBuffer = math.max(WALL_DISTANCE_BUFFER_CONSTANT, math.max(bboxSize.X, bboxSize.Z) * 0.65 + 4.0)

	local characterOffset = centerPos - position
	local characterDistance = math.max(0.1, characterOffset.Magnitude)
	local rayDistance = (position - rayResult.position).Magnitude

	if rayDistance < characterDistance - wallBuffer then
		return false
	end

	local maxAngle = if dirBuffer >= characterDistance
		then math.pi
		else math.atan(dirBuffer / characterDistance)
	local angle = characterOffset:Angle(direction)
	if angle > maxAngle then
		return false
	end

	return true
end

return validateTag

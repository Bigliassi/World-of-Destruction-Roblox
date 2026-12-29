--!strict
-- Co-op override of the FPS System rule: players can only damage non-player humanoids (aliens).
local Players = game:GetService("Players")

local function canPlayerDamageHumanoid(_player: Player, taggedHumanoid: Humanoid): boolean
	if taggedHumanoid.Health <= 0 then
		return false
	end
	local taggedCharacter = taggedHumanoid.Parent
	if taggedCharacter and Players:GetPlayerFromCharacter(taggedCharacter) then
		return false
	end
	return true
end

return canPlayerDamageHumanoid

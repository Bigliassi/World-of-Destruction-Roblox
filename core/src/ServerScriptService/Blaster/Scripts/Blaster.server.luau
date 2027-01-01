local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Constants = require(ReplicatedStorage.Blaster.Constants)
local validateInstance = require(ServerScriptService.Utility.TypeValidation.validateInstance)
local validateShootArguments = require(script.validateShootArguments)
local validateShot = require(script.validateShot)
local validateTag = require(script.validateTag)
local validateReload = require(script.validateReload)
local getRayDirections = require(ReplicatedStorage.Blaster.Utility.getRayDirections)
local castRays = require(ReplicatedStorage.Blaster.Utility.castRays)

local remotes = ReplicatedStorage.Blaster.Remotes
local shootRemote = remotes.Shoot
local reloadRemote = remotes.Reload
local replicateShotRemote = remotes.ReplicateShot

local events = ServerScriptService.Blaster.Events
local taggedEvent = events.Tagged
local eliminatedEvent = events.Eliminated

-- Server-side fire-rate guard (weak keys so dropped/destroyed blasters are cleaned up automatically).
local lastShotAt: { [Tool]: number } = setmetatable({}, { __mode = "k" }) :: any

-- Exact Per-Limb Headshot Check:
-- Casts directly against ONLY the target alien model. If the shot hits UpperTorso, LowerTorso, arms, legs,
-- or body armor first, it is strictly a BODY SHOT (1.0x). Only a direct hit on Head / AlienSculptedHead
-- above the chin/neck plane registers as a CRITICAL HEADSHOT!
local function checkExactLimbHeadshot(model: Model, originPos: Vector3, rayDirection: Vector3): (boolean, Vector3?)
	local head = model:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return false, nil
	end

	local unitDir = rayDirection.Unit
	local maxDist = math.max(40, rayDirection.Magnitude)

	local includeParams = RaycastParams.new()
	includeParams.FilterType = Enum.RaycastFilterType.Include
	includeParams.FilterDescendantsInstances = { model }
	includeParams.IgnoreWater = true

	local hit = Workspace:Raycast(originPos, unitDir * maxDist, includeParams)
	if not hit then
		-- Tiny 0.09-stud precision graze fallback matching client rayRadius without spilling into torso
		hit = Workspace:Spherecast(originPos, 0.09, unitDir * maxDist, includeParams)
	end
	if not hit or not hit.Instance then
		return false, nil
	end

	local hitPart = hit.Instance
	local isHeadPart = (hitPart == head)
		or (hitPart.Name == "AlienSculptedHead")
		or (hitPart:GetAttribute("IsHeadHitbox") == true)

	if not isHeadPart then
		return false, hit.Position
	end

	-- Also verify impact height is at or above the lower chin plane of the Head part (never up through chest/neck!)
	local neckFloorY = head.Position.Y - (head.Size.Y * 0.46)
	if hit.Position.Y < neckFloorY then
		return false, hit.Position
	end

	return true, hit.Position
end

local function onShootEvent(
	player: Player,
	timestamp: number,
	blaster: Tool,
	origin: CFrame,
	tagged: { [string]: Humanoid }
)
	if not validateShootArguments(timestamp, blaster, origin, tagged) then
		return
	end

	if not validateShot(player, timestamp, blaster, origin) then
		return
	end

	local rof = tonumber(blaster:GetAttribute(Constants.RATE_OF_FIRE_ATTRIBUTE)) or 600
	local prevShot = lastShotAt[blaster]
	if prevShot and (timestamp - prevShot) < (60 / math.max(1, rof)) * 0.75 then
		return
	end
	lastShotAt[blaster] = timestamp

	local spread = blaster:GetAttribute(Constants.SPREAD_ATTRIBUTE)
	local raysPerShot = blaster:GetAttribute(Constants.RAYS_PER_SHOT_ATTRIBUTE)
	local range = blaster:GetAttribute(Constants.RANGE_ATTRIBUTE)
	local rayRadius = blaster:GetAttribute(Constants.RAY_RADIUS_ATTRIBUTE)
	local damage = blaster:GetAttribute(Constants.DAMAGE_ATTRIBUTE)
	local headshotMult = tonumber(blaster:GetAttribute("headshotMultiplier")) or 3.0

	local ammo = blaster:GetAttribute(Constants.AMMO_ATTRIBUTE)
	blaster:SetAttribute(Constants.AMMO_ATTRIBUTE, math.max(0, ammo - 1))

	local spreadAngle = math.rad(spread)
	local rayDirections = getRayDirections(origin, raysPerShot, spreadAngle, timestamp)
	for index, direction in rayDirections do
		rayDirections[index] = direction * range
	end
	local rayResults = castRays(player, origin.Position, rayDirections, rayRadius, true)

	for indexString, taggedHumanoid in tagged do
		local index = tonumber(indexString)
		if not index then
			continue
		end
		local rayResult = rayResults[index]
		if not rayResult then
			continue
		end
		local rayDirection = rayDirections[index]
		if not rayDirection then
			continue
		end

		if not validateTag(player, taggedHumanoid, origin.Position, rayDirection, rayResult) then
			continue
		end

		rayResult.taggedHumanoid = taggedHumanoid

		local finalDamage = damage
		local isHeadshot = false
		local hitWorldPos = rayResult.position

		local model = taggedHumanoid:FindFirstAncestorOfClass("Model")
		if model then
			local modelPosition = model:GetPivot().Position
			local distance = (modelPosition - origin.Position).Magnitude
			rayResult.position = origin.Position + rayDirection.Unit * distance
			hitWorldPos = rayResult.position

			local exactHS, exactPos = checkExactLimbHeadshot(model, origin.Position, rayDirection)
			if exactPos then
				hitWorldPos = exactPos
				rayResult.position = exactPos
			end
			if exactHS then
				isHeadshot = true
				finalDamage = math.floor(damage * headshotMult + 0.5)
			end
		end

		if taggedHumanoid.Health <= 0 then
			continue
		end

		taggedHumanoid:TakeDamage(finalDamage)
		taggedEvent:Fire(player, taggedHumanoid, finalDamage, isHeadshot, hitWorldPos)

		if taggedHumanoid.Health <= 0 then
			eliminatedEvent:Fire(player, taggedHumanoid, finalDamage, isHeadshot, hitWorldPos)
		end
	end

	local force = blaster:GetAttribute(Constants.UNANCHORED_IMPULSE_FORCE_ATTRIBUTE)
	if force ~= 0 then
		for index, rayResult in rayResults do
			if rayResult.taggedHumanoid then
				continue
			end
			if rayResult.instance and rayResult.instance:IsA("BasePart") and not rayResult.instance.Anchored then
				local direction = rayDirections[index]
				local impulse = direction * force
				rayResult.instance:ApplyImpulseAtPosition(impulse, rayResult.position)
			end
		end
	end

	for _, otherPlayer in Players:GetPlayers() do
		if otherPlayer == player then
			continue
		end
		replicateShotRemote:FireClient(otherPlayer, blaster, origin.Position, rayResults)
	end
end

local function onReloadEvent(player: Player, blaster: Tool)
	if not validateInstance(blaster, "Tool") then
		return
	end
	if not validateReload(player, blaster) then
		return
	end

	local reloadTime = blaster:GetAttribute(Constants.RELOAD_TIME_ATTRIBUTE)
	local magazineSize = blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)

	local character = player.Character
	blaster:SetAttribute(Constants.RELOADING_ATTRIBUTE, true)

	local reloadTask
	local ancestryChangedConnection

	-- Finish slightly early on the server so the first shots after the client's reload are never rejected.
	reloadTask = task.delay(math.max(0, reloadTime - 0.25), function()
		local latestMag = blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE) or magazineSize
		blaster:SetAttribute(Constants.AMMO_ATTRIBUTE, latestMag)
		blaster:SetAttribute(Constants.RELOADING_ATTRIBUTE, false)
		ancestryChangedConnection:Disconnect()
	end)

	ancestryChangedConnection = blaster.AncestryChanged:Connect(function()
		if blaster.Parent ~= character then
			blaster:SetAttribute(Constants.RELOADING_ATTRIBUTE, false)
			task.cancel(reloadTask)
			ancestryChangedConnection:Disconnect()
		end
	end)
end

local function initialize()
	shootRemote.OnServerEvent:Connect(onShootEvent)
	reloadRemote.OnServerEvent:Connect(onReloadEvent)
end

initialize()

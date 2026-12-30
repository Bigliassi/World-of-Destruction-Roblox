--!strict
-- Physical 3D builder & live state manager for the 54-Level Elevated 360° Multi-Story Fortress Base
-- in Leo's Plaza (284, 1.76, 198):
--   1. 4 Directional Perimeter Walls (North, South, West, East) evolving across Lv. 1..15 (never above Y=6.2 so Y=10.2 Rooftop never gets covered!)
--   2. 4 Rooftop Corner Segmented Auto-Turrets (NW, NE, SW, SE) across Lv. 0..15
--   3. 360° Electric & Cryo Shock Moat Ring across Lv. 0..12
--   4. Ground-Floor Crystal Reactor Vault holding 5..8 physical glowing 3D Power Crystals that Aliens try to steal!
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Core.Config)
local PlayerProfile = require(script.Parent.PlayerProfile)

local coreShared = ReplicatedStorage:WaitForChild("Core")
local coreWorld = Workspace:WaitForChild("Core")
local shelterBase = coreWorld:WaitForChild("ShelterBase")
local dynamicFolder = shelterBase:WaitForChild("DynamicUpgrades") :: Folder
local socketsFolder = shelterBase:WaitForChild("CrystalSockets") :: Folder
local shelterAssets = ServerStorage:WaitForChild("ShelterAssets")

local BASE_X = Config.Fortress.CenterX
local BASE_Z = Config.Fortress.CenterZ
local GROUND_Y = Config.Fortress.GroundY
local WALL_HALF = Config.Fortress.WallHalfSpan -- 25 studs

local ShelterState = {}

export type ActiveLevels = {
	WallLevel: number,
	TurretLevel: number,
	TrapLevel: number,
	CoreLevel: number,
	TechLevel: number,
}

export type CrystalState = "InVault" | "Carried" | "Lost"

local currentLevels: ActiveLevels = {
	WallLevel = 1,
	TurretLevel = 0,
	TrapLevel = 0,
	CoreLevel = 1,
	TechLevel = 0,
}

local ALL_DIRS: { Config.AttackDirection } = { "North", "South", "West", "East" }

local sideMaxHP = Config.getWallSideMaxHP(1, 0)
local sideHP: { [string]: number } = {
	North = sideMaxHP,
	South = sideMaxHP,
	West = sideMaxHP,
	East = sideMaxHP,
}

local wallModelsByDir: { [string]: Model } = {}
local turretModels: { Model } = {}

local maxCrystals = 5
local crystalStates: { [number]: CrystalState } = {}
local vaultCrystalModels: { [number]: Model } = {}

local builtSignature = ""

local function countCrystals(): (number, number, number)
	local inVault = 0
	local carried = 0
	local lost = 0
	for i = 1, maxCrystals do
		local st = crystalStates[i] or "InVault"
		if st == "InVault" then
			inVault += 1
		elseif st == "Carried" then
			carried += 1
		else
			lost += 1
		end
	end
	return inVault, carried, lost
end

local function syncAttributes()
	local totalHP = 0
	local lowestRatio = 1.0
	local anyBreached = false
	for _, dir in ALL_DIRS do
		local hp = math.max(0, sideHP[dir] or 0)
		totalHP += hp
		local r = hp / math.max(1, sideMaxHP)
		if r < lowestRatio then
			lowestRatio = r
		end
		local b = (hp <= 0)
		if b then
			anyBreached = true
		end
		coreShared:SetAttribute("Breached_" .. dir, b)
	end

	local totalMax = sideMaxHP * 4
	local inVault, carried, _ = countCrystals()

	coreShared:SetAttribute("ShelterHP", math.floor(totalHP + 0.5))
	coreShared:SetAttribute("ShelterMaxHP", math.max(1, math.floor(totalMax + 0.5)))
	coreShared:SetAttribute("ShelterLowestWallPct", math.floor(lowestRatio * 100 + 0.5))
	coreShared:SetAttribute("ShelterWallLevel", currentLevels.WallLevel)
	coreShared:SetAttribute("ShelterTurretLevel", currentLevels.TurretLevel)
	coreShared:SetAttribute("ShelterTrapLevel", currentLevels.TrapLevel)
	coreShared:SetAttribute("ShelterCoreLevel", currentLevels.CoreLevel)
	coreShared:SetAttribute("ShelterTotalLevel", currentLevels.WallLevel + currentLevels.TurretLevel + currentLevels.TrapLevel + currentLevels.CoreLevel)
	coreShared:SetAttribute("ShelterBreached", anyBreached)

	coreShared:SetAttribute("CrystalsInVault", inVault)
	coreShared:SetAttribute("CrystalsCarried", carried)
	coreShared:SetAttribute("CrystalsRemaining", inVault + carried)
	coreShared:SetAttribute("CrystalsMax", maxCrystals)
end

local function refreshVaultCrystalVisuals()
	local template = shelterAssets:FindFirstChild("PowerCrystal")
	for i = 1, 8 do
		local existing = vaultCrystalModels[i]
		local shouldShow = (i <= maxCrystals) and ((crystalStates[i] or "InVault") == "InVault")
		if shouldShow then
			if not existing or not existing.Parent then
				local sock = socketsFolder:FindFirstChild("Socket_" .. tostring(i)) :: BasePart?
				if sock and template and template:IsA("Model") then
					local c = template:Clone()
					c.Name = "VaultCrystal_" .. tostring(i)
					for _, p in c:GetDescendants() do
						if p:IsA("BasePart") then
							p.Anchored = true
							p.CanCollide = false
							p.CanQuery = false
							p.CanTouch = false
							CollectionService:AddTag(p, "RayExclude")
						end
					end
					c:PivotTo(CFrame.new(sock.Position + Vector3.new(0, 1.55, 0)) * CFrame.Angles(0, math.rad(i * 45), 0))
					c.Parent = dynamicFolder
					vaultCrystalModels[i] = c
				end
			end
		else
			if existing then
				existing:Destroy()
				vaultCrystalModels[i] = nil
			end
		end
	end
end

local function ensureCrystalSlots(targetMax: number, fullReset: boolean)
	local prevMax = maxCrystals
	maxCrystals = math.clamp(targetMax, 5, 8)
	for i = 1, maxCrystals do
		if fullReset or crystalStates[i] == nil or i > prevMax then
			crystalStates[i] = "InVault"
		end
	end
	refreshVaultCrystalVisuals()
	syncAttributes()
end

function ShelterState.getLevels(): ActiveLevels
	return currentLevels
end

function ShelterState.getHP(): (number, number)
	local total = 0
	for _, dir in ALL_DIRS do
		total += math.max(0, sideHP[dir] or 0)
	end
	return total, sideMaxHP * 4
end

function ShelterState.isSideBreached(dir: Config.AttackDirection): boolean
	return (sideHP[dir] or 0) <= 0
end

function ShelterState.getWallAttackSpot(dir: Config.AttackDirection, slotIndex: number): (Vector3, Vector3)
	local spread = ((slotIndex % 7) - 3) * 5.8 -- -17.4 .. +17.4 along the 48-stud wall!
	local stopDist = WALL_HALF + 2.4
	local wallDist = WALL_HALF
	if dir == "North" then
		return Vector3.new(BASE_X + spread, GROUND_Y, BASE_Z - stopDist), Vector3.new(BASE_X + spread, GROUND_Y + 1.5, BASE_Z - wallDist)
	elseif dir == "South" then
		return Vector3.new(BASE_X + spread, GROUND_Y, BASE_Z + stopDist), Vector3.new(BASE_X + spread, GROUND_Y + 1.5, BASE_Z + wallDist)
	elseif dir == "West" then
		return Vector3.new(BASE_X - stopDist, GROUND_Y, BASE_Z + spread), Vector3.new(BASE_X - wallDist, GROUND_Y + 1.5, BASE_Z + spread)
	else
		return Vector3.new(BASE_X + stopDist, GROUND_Y, BASE_Z + spread), Vector3.new(BASE_X + wallDist, GROUND_Y + 1.5, BASE_Z + spread)
	end
end

function ShelterState.getTurretModels(): { Model }
	return turretModels
end

function ShelterState.aimTurret(turretModel: Model, targetPos: Vector3): Vector3
	local head = turretModel:FindFirstChild("TurretHead") :: BasePart?
	if head then
		local origin = head.Position
		local aimVec = targetPos - origin
		if aimVec.Magnitude > 0.25 then
			-- Rotate ONLY TurretHead (keeping PedestalBase stationary on the rooftop mount!)
			local flatTarget = Vector3.new(targetPos.X, origin.Y + math.clamp(aimVec.Y * 0.38, -1.6, 1.2), targetPos.Z)
			head.CFrame = CFrame.lookAt(origin, flatTarget)
			return origin + head.CFrame.LookVector * 1.85
		end
		return origin
	end
	local p = turretModel:GetPivot().Position
	return p + Vector3.new(0, 0.5, 0)
end

-- Crystal Vault Theft & Recovery APIs
function ShelterState.getAvailableVaultCrystal(): number?
	for i = 1, maxCrystals do
		if (crystalStates[i] or "InVault") == "InVault" then
			return i
		end
	end
	return nil
end

function ShelterState.getTotalRemainingCrystals(): number
	local inVault, carried, _ = countCrystals()
	return inVault + carried
end

function ShelterState.stealCrystal(socketIdx: number, thiefModel: Model): boolean
	if socketIdx < 1 or socketIdx > maxCrystals then
		return false
	end
	if crystalStates[socketIdx] ~= "InVault" then
		return false
	end
	local upperTorso = (thiefModel:FindFirstChild("UpperTorso") or thiefModel:FindFirstChild("HumanoidRootPart")) :: BasePart?
	local template = shelterAssets:FindFirstChild("PowerCrystal")
	if not upperTorso or not template or not template:IsA("Model") then
		return false
	end

	crystalStates[socketIdx] = "Carried"
	refreshVaultCrystalVisuals()

	-- Attach visible glowing 3D Power Crystal + tall vertical crimson-gold Thief Beacon Beam onto the fleeing Alien!
	local carried = template:Clone()
	carried.Name = "StolenPowerCrystal"
	carried:ScaleTo(carried:GetScale() * 0.88)
	carried.Parent = thiefModel

	for _, p in carried:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = false
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.Massless = true
			CollectionService:AddTag(p, "RayExclude")
			local offset = CFrame.new(0, 1.35, 0.55)
			p.CFrame = upperTorso.CFrame * offset
			local motor = Instance.new("Motor6D")
			motor.Name = "StolenCrystalMotor"
			motor.Part0 = upperTorso
			motor.Part1 = p
			motor.C0 = offset
			motor.Parent = p
		elseif p:IsA("PointLight") then
			p.Color = Color3.fromRGB(255, 92, 92)
			p.Brightness = 2.6
			p.Range = 18
		end
	end

	local beacon = Instance.new("Part")
	beacon.Name = "ThiefAlertBeam"
	beacon.Shape = Enum.PartType.Cylinder
	beacon.Size = Vector3.new(26, 0.85, 0.85)
	beacon.Material = Enum.Material.Neon
	beacon.Color = Color3.fromRGB(255, 84, 84)
	beacon.Transparency = 0.35
	beacon.Anchored = false
	beacon.CanCollide = false
	beacon.CanQuery = false
	beacon.CanTouch = false
	beacon.Massless = true
	CollectionService:AddTag(beacon, "RayExclude")
	local beamOffset = CFrame.new(0, 14, 0) * CFrame.Angles(0, 0, math.rad(90))
	beacon.CFrame = upperTorso.CFrame * beamOffset
	beacon.Parent = carried

	local bm = Instance.new("Motor6D")
	bm.Part0 = upperTorso
	bm.Part1 = beacon
	bm.C0 = beamOffset
	bm.Parent = beacon

	syncAttributes()
	return true
end

function ShelterState.returnCrystal(socketIdx: number)
	if socketIdx < 1 or socketIdx > 8 then
		return
	end
	if crystalStates[socketIdx] == "Carried" then
		crystalStates[socketIdx] = "InVault"
		refreshVaultCrystalVisuals()
		syncAttributes()
	end
end

function ShelterState.loseCrystalEscaped(socketIdx: number): number
	if socketIdx >= 1 and socketIdx <= 8 then
		crystalStates[socketIdx] = "Lost"
		refreshVaultCrystalVisuals()
		syncAttributes()
	end
	return ShelterState.getTotalRemainingCrystals()
end

local function makeSandbagCluster(parent: Instance, segCF: CFrame, collide: boolean)
	for row = 0, 2 do
		for col = -1, 1 do
			local bag = Instance.new("Part")
			bag.Name = "Sandbag"
			bag.Size = Vector3.new(2.05, 0.80, 1.30)
			bag.Material = Enum.Material.Sand
			bag.Color = if (row + col) % 2 == 0 then Color3.fromRGB(168, 152, 114) else Color3.fromRGB(152, 138, 102)
			bag.Anchored = true
			bag.CanCollide = collide
			bag.CanQuery = false
			bag.CanTouch = false
			bag.CFrame = segCF * CFrame.new(col * 2.02, 0.40 + row * 0.74, 0)
			CollectionService:AddTag(bag, "RayExclude")
			bag.Parent = parent
		end
	end
end

-- Builds all 4 sides (North, South, West, East) of the 50x50 Perimeter Fortress Wall across Lv. 1..15 (max height Y = 6.0!)
local function buildFourPerimeterWalls(wallLevel: number)
	wallModelsByDir = {}
	local barrierTemplate = shelterAssets:FindFirstChild("ConcreteBarrier")
	local offsets = { -19.5, -13.0, -6.5, 0, 6.5, 13.0, 19.5 }

	local dirSpecs: { { Dir: Config.AttackDirection, Center: Vector3, Outward: Vector3 } } = {
		{ Dir = "North", Center = Vector3.new(BASE_X, GROUND_Y, BASE_Z - WALL_HALF), Outward = Vector3.new(0, 0, -1) },
		{ Dir = "South", Center = Vector3.new(BASE_X, GROUND_Y, BASE_Z + WALL_HALF), Outward = Vector3.new(0, 0, 1) },
		{ Dir = "West", Center = Vector3.new(BASE_X - WALL_HALF, GROUND_Y, BASE_Z), Outward = Vector3.new(-1, 0, 0) },
		{ Dir = "East", Center = Vector3.new(BASE_X + WALL_HALF, GROUND_Y, BASE_Z), Outward = Vector3.new(1, 0, 0) },
	}

	for _, ds in dirSpecs do
		local sideModel = Instance.new("Model")
		sideModel.Name = "PerimeterWall_" .. ds.Dir
		sideModel.Parent = dynamicFolder
		wallModelsByDir[ds.Dir] = sideModel

		local intact = (sideHP[ds.Dir] or 0) > 0
		local basisCF = CFrame.lookAt(ds.Center, ds.Center + ds.Outward)

		for idx, along in offsets do
			local segCF = basisCF * CFrame.new(along, 0, 0)
			if wallLevel <= 3 then
				makeSandbagCluster(sideModel, segCF, intact)
			else
				if barrierTemplate and barrierTemplate:IsA("Model") then
					local b = barrierTemplate:Clone()
					b.Name = "Barrier_" .. tostring(idx)
					local cf, sz = b:GetBoundingBox()
					b.WorldPivot = CFrame.new(cf.Position)
					b:PivotTo(segCF * CFrame.new(0, sz.Y * 0.5, 0))
					for _, p in b:GetDescendants() do
						if p:IsA("BasePart") then
							p.Anchored = true
							p.CanCollide = intact
							p.CanQuery = false
							p.CanTouch = false
							CollectionService:AddTag(p, "RayExclude")
						end
					end
					b.Parent = sideModel
				else
					makeSandbagCluster(sideModel, segCF, intact)
				end

				if wallLevel >= 7 then
					local plate = Instance.new("Part")
					plate.Name = "ArmorPlate"
					plate.Size = Vector3.new(6.3, 2.2, 0.34)
					plate.Material = Enum.Material.Metal
					plate.Color = if wallLevel >= 13 then Color3.fromRGB(72, 64, 38) else Color3.fromRGB(48, 58, 76)
					plate.Anchored = true
					plate.CanCollide = false
					plate.CanQuery = false
					plate.CanTouch = false
					plate.CFrame = segCF * CFrame.new(0, 1.55, -0.78) * CFrame.Angles(math.rad(8), 0, 0)
					CollectionService:AddTag(plate, "RayExclude")
					plate.Parent = sideModel

					local trim = Instance.new("Part")
					trim.Name = "HazardStripe"
					trim.Size = Vector3.new(6.1, 0.22, 0.38)
					trim.Material = Enum.Material.Neon
					trim.Color = if wallLevel >= 13 then Color3.fromRGB(255, 212, 68) else Color3.fromRGB(68, 214, 255)
					trim.Anchored = true
					trim.CanCollide = false
					trim.CanQuery = false
					trim.CanTouch = false
					trim.CFrame = plate.CFrame * CFrame.new(0, 0.72, -0.02)
					CollectionService:AddTag(trim, "RayExclude")
					trim.Parent = sideModel
				end
			end
		end

		if wallLevel >= 10 then
			local shield = Instance.new("Part")
			shield.Name = "EnergyShieldWall"
			shield.Size = Vector3.new(47.6, 2.1, 0.22)
			shield.Material = Enum.Material.Neon
			shield.Color = if wallLevel >= 13 then Color3.fromRGB(255, 216, 84) else Color3.fromRGB(64, 224, 255)
			shield.Transparency = 0.64
			shield.Anchored = true
			shield.CanCollide = false
			shield.CanQuery = false
			shield.CanTouch = false
			shield.CFrame = basisCF * CFrame.new(0, 3.3, -0.35)
			CollectionService:AddTag(shield, "RayExclude")
			shield.Parent = sideModel
		end
	end

	-- 4 Corner Bastion Pylons tying the 50x50 perimeter cleanly together
	for _, sx in { -WALL_HALF, WALL_HALF } do
		for _, sz in { -WALL_HALF, WALL_HALF } do
			local pylon = Instance.new("Part")
			pylon.Name = "CornerBastionPylon"
			pylon.Size = Vector3.new(2.6, if wallLevel >= 10 then 4.4 else 3.2, 2.6)
			pylon.Material = Enum.Material.Metal
			pylon.Color = Color3.fromRGB(44, 54, 72)
			pylon.Anchored = true
			pylon.CanCollide = true
			pylon.CanQuery = false
			pylon.CanTouch = false
			pylon.Position = Vector3.new(BASE_X + sx, GROUND_Y + pylon.Size.Y * 0.5, BASE_Z + sz)
			CollectionService:AddTag(pylon, "RayExclude")
			pylon.Parent = dynamicFolder
		end
	end
end

local function buildCornerTurrets(turretLevel: number)
	turretModels = {}
	local activeCount = Config.getActiveTurretCount(turretLevel)
	if activeCount <= 0 then
		return
	end
	local mountOrder = { "TurretMount_NW", "TurretMount_NE", "TurretMount_SW", "TurretMount_SE" }
	local template = shelterAssets:FindFirstChild("SentryTurret")
	if not template or not template:IsA("Model") then
		return
	end

	local tierTint = if turretLevel >= 14
		then Color3.fromRGB(255, 198, 92)
		elseif turretLevel >= 9 then Color3.fromRGB(168, 224, 255)
		else Color3.fromRGB(220, 232, 248)

	for i = 1, activeCount do
		local mount = shelterBase:FindFirstChild(mountOrder[i]) :: BasePart?
		if mount then
			local turret = template:Clone()
			turret.Name = "ActiveTurret_" .. tostring(i)
			local cf, sz = turret:GetBoundingBox()
			turret.WorldPivot = CFrame.new(cf.Position)
			local basePos = mount.Position + Vector3.new(0, mount.Size.X * 0.5 + sz.Y * 0.46, 0)
			local outDir = Vector3.new(mount.Position.X - BASE_X, 0, mount.Position.Z - BASE_Z).Unit
			turret:PivotTo(CFrame.lookAt(basePos, basePos + outDir))

			for _, p in turret:GetDescendants() do
				if p:IsA("BasePart") then
					p.Anchored = true
					p.CanCollide = false
					p.CanQuery = false
					p.CanTouch = false
					if p.Name == "TurretHead" then
						p.Color = tierTint
					end
					CollectionService:AddTag(p, "RayExclude")
				end
			end
			turret.Parent = dynamicFolder
			table.insert(turretModels, turret)
		end
	end
end

local function build360ShockMoat(trapLevel: number)
	if trapLevel <= 0 then
		return
	end
	local moatGroup = Instance.new("Model")
	moatGroup.Name = "ShockMoat360"
	moatGroup.Parent = dynamicFolder

	local _, _, outerR = Config.getMoatStats(trapLevel, currentLevels.TechLevel)
	local ringColor = if trapLevel >= 9
		then Color3.fromRGB(152, 248, 255)
		elseif trapLevel >= 5 then Color3.fromRGB(76, 218, 255)
		else Color3.fromRGB(72, 184, 248)

	-- 4 Glowing Electric Moat Strips outside North, South, West, East walls!
	local stripWidth = outerR - Config.Fortress.MoatInnerRadius
	local midDist = (outerR + Config.Fortress.MoatInnerRadius) * 0.5
	local span = midDist * 2

	local strips = {
		{ Pos = Vector3.new(BASE_X, GROUND_Y + 0.08, BASE_Z - midDist), Size = Vector3.new(span, 0.14, stripWidth) },
		{ Pos = Vector3.new(BASE_X, GROUND_Y + 0.08, BASE_Z + midDist), Size = Vector3.new(span, 0.14, stripWidth) },
		{ Pos = Vector3.new(BASE_X - midDist, GROUND_Y + 0.08, BASE_Z), Size = Vector3.new(stripWidth, 0.14, span - stripWidth * 2) },
		{ Pos = Vector3.new(BASE_X + midDist, GROUND_Y + 0.08, BASE_Z), Size = Vector3.new(stripWidth, 0.14, span - stripWidth * 2) },
	}
	for idx, st in strips do
		local plate = Instance.new("Part")
		plate.Name = "MoatStrip_" .. tostring(idx)
		plate.Size = st.Size
		plate.Position = st.Pos
		plate.Material = Enum.Material.Neon
		plate.Color = ringColor
		plate.Transparency = 0.68
		plate.Anchored = true
		plate.CanCollide = false
		plate.CanQuery = false
		plate.CanTouch = false
		CollectionService:AddTag(plate, "RayExclude")
		plate.Parent = moatGroup
	end
end

local function applySideBreachVisual(dir: Config.AttackDirection)
	local m = wallModelsByDir[dir]
	if not m then
		return
	end
	local breached = (sideHP[dir] or 0) <= 0
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			if p.Name == "EnergyShieldWall" then
				p.CanCollide = false
				p.Transparency = if breached then 0.94 else 0.64
			elseif p.Name == "ArmorPlate" or p.Name == "HazardStripe" then
				p.CanCollide = false
				p.Transparency = if breached then 0.72 else 0
			else
				p.CanCollide = not breached
				p.Transparency = if breached then 0.65 else 0
			end
		end
	end
end

function ShelterState.rebuildFromPlayers(playFlash: boolean?)
	local best: ActiveLevels = {
		WallLevel = 1,
		TurretLevel = 0,
		TrapLevel = 0,
		CoreLevel = 1,
		TechLevel = 0,
	}

	for player, prof in PlayerProfile.getAll() do
		if player.Parent then
			best.WallLevel = math.max(best.WallLevel, prof.Shelter.WallLevel or 1)
			best.TurretLevel = math.max(best.TurretLevel, prof.Shelter.TurretLevel or 0)
			best.TrapLevel = math.max(best.TrapLevel, prof.Shelter.TrapLevel or 0)
			best.CoreLevel = math.max(best.CoreLevel, prof.Shelter.CoreLevel or 1)
			best.TechLevel = math.max(best.TechLevel, prof.Upgrades.ShelterCore or 0)
		end
	end

	local prevSideMax = sideMaxHP
	currentLevels = best
	sideMaxHP = Config.getWallSideMaxHP(best.WallLevel, best.TechLevel)
	local delta = math.max(0, sideMaxHP - prevSideMax)

	for _, dir in ALL_DIRS do
		if delta > 0 then
			sideHP[dir] = math.min(sideMaxHP, (sideHP[dir] or sideMaxHP) + delta)
		else
			sideHP[dir] = math.min(sideMaxHP, sideHP[dir] or sideMaxHP)
		end
		if (sideHP[dir] or 0) <= 0 and playFlash then
			sideHP[dir] = sideMaxHP
		end
	end

	local targetCrystals = Config.getVaultMaxCrystals(best.CoreLevel)

	local sig = string.format("%d_%d_%d_%d", best.WallLevel, best.TurretLevel, best.TrapLevel, best.CoreLevel)
	if sig ~= builtSignature then
		builtSignature = sig
		for _, child in dynamicFolder:GetChildren() do
			child:Destroy()
		end
		vaultCrystalModels = {}
		buildFourPerimeterWalls(best.WallLevel)
		buildCornerTurrets(best.TurretLevel)
		build360ShockMoat(best.TrapLevel)
	end

	ensureCrystalSlots(targetCrystals, false)
	for _, dir in ALL_DIRS do
		applySideBreachVisual(dir)
	end
	syncAttributes()

	if playFlash then
		local pulse = Instance.new("Part")
		pulse.Shape = Enum.PartType.Cylinder
		pulse.Material = Enum.Material.Neon
		pulse.Color = Color3.fromRGB(255, 214, 78)
		pulse.Size = Vector3.new(0.4, 14, 14)
		pulse.CFrame = CFrame.new(BASE_X, Config.Fortress.DeckY + 0.3, BASE_Z) * CFrame.Angles(0, 0, math.rad(90))
		pulse.Anchored = true
		pulse.CanCollide = false
		pulse.CanQuery = false
		pulse.CanTouch = false
		pulse.Transparency = 0.25
		CollectionService:AddTag(pulse, "RayExclude")
		pulse.Parent = Workspace
		TweenService:Create(pulse, TweenInfo.new(0.48, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.4, 58, 58),
			Transparency = 1,
		}):Play()
		task.delay(0.52, function()
			pulse:Destroy()
		end)
	end
end

local wallShudderActive: { [string]: boolean } = {}

function ShelterState.damageSideWall(dir: Config.AttackDirection, amount: number, hitPos: Vector3?, isHeavySlam: boolean?)
	local cur = sideHP[dir] or 0
	if cur <= 0 or amount <= 0 then
		return
	end
	local nextHP = math.max(0, cur - amount)
	sideHP[dir] = nextHP
	if nextHP <= 0 then
		applySideBreachVisual(dir)
	end
	syncAttributes()

	-- Physical Wall Shudder on impact (guarded per-side so base CFrames never drift!)
	local wallModel = wallModelsByDir[dir]
	if wallModel and wallModel.Parent and not wallShudderActive[dir] and nextHP > 0 then
		wallShudderActive[dir] = true
		local inVec = if dir == "North"
			then Vector3.new(0, 0, 1)
			elseif dir == "South" then Vector3.new(0, 0, -1)
			elseif dir == "West" then Vector3.new(1, 0, 0)
			else Vector3.new(-1, 0, 0)
		local joltMag = if isHeavySlam then 0.34 else 0.18
		local basePivot = wallModel:GetPivot()
		wallModel:PivotTo(basePivot + inVec * joltMag)
		task.delay(0.11, function()
			if wallModel.Parent then
				wallModel:PivotTo(basePivot)
			end
			wallShudderActive[dir] = false
		end)
	end

	if hitPos then
		local accent = if isHeavySlam then Color3.fromRGB(255, 118, 54) else Color3.fromRGB(255, 184, 72)

		local sparkHost = Instance.new("Part")
		sparkHost.Name = "WallImpactFlash"
		sparkHost.Size = Vector3.new(0.85, 0.85, 0.85)
		sparkHost.Shape = Enum.PartType.Ball
		sparkHost.Material = Enum.Material.Neon
		sparkHost.Color = accent
		sparkHost.Position = hitPos
		sparkHost.Anchored = true
		sparkHost.CanCollide = false
		sparkHost.CanQuery = false
		sparkHost.CanTouch = false
		sparkHost.Transparency = 0.15
		CollectionService:AddTag(sparkHost, "RayExclude")
		sparkHost.Parent = Workspace

		local emitter = Instance.new("ParticleEmitter")
		emitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		emitter.Color = ColorSequence.new(accent, Color3.fromRGB(255, 245, 210))
		emitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, if isHeavySlam then 0.55 else 0.34),
			NumberSequenceKeypoint.new(1, 0),
		})
		emitter.Lifetime = NumberRange.new(0.22, 0.42)
		emitter.Speed = NumberRange.new(10, if isHeavySlam then 24 else 16)
		emitter.SpreadAngle = Vector2.new(160, 160)
		emitter.Acceleration = Vector3.new(0, -28, 0)
		emitter.Rate = 0
		emitter.Parent = sparkHost
		emitter:Emit(if isHeavySlam then 22 else 11)

		local endRadius = if isHeavySlam then 4.2 else 2.5
		TweenService:Create(sparkHost, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(endRadius, endRadius, endRadius),
			Transparency = 1,
		}):Play()
		task.delay(0.46, function()
			sparkHost:Destroy()
		end)
	end
end

function ShelterState.passiveRegenWalls(amountPerSide: number)
	if amountPerSide <= 0 then
		return
	end
	local changed = false
	for _, dir in ALL_DIRS do
		local cur = sideHP[dir] or 0
		if cur > 0 and cur < sideMaxHP then
			sideHP[dir] = math.min(sideMaxHP, cur + amountPerSide)
			changed = true
		end
	end
	if changed then
		syncAttributes()
	end
end

function ShelterState.repairFull()
	for _, dir in ALL_DIRS do
		sideHP[dir] = sideMaxHP
		applySideBreachVisual(dir)
	end
	syncAttributes()
end

function ShelterState.resetForNewRun()
	ShelterState.rebuildFromPlayers(false)
	for _, dir in ALL_DIRS do
		sideHP[dir] = sideMaxHP
		applySideBreachVisual(dir)
	end
	ensureCrystalSlots(Config.getVaultMaxCrystals(currentLevels.CoreLevel), true)
	syncAttributes()
end

function ShelterState.secondChanceRestore()
	ShelterState.repairFull()
	local restored = 0
	for i = 1, maxCrystals do
		if crystalStates[i] == "Lost" and restored < 3 then
			crystalStates[i] = "InVault"
			restored += 1
		end
	end
	if ShelterState.getTotalRemainingCrystals() == 0 then
		for i = 1, math.min(3, maxCrystals) do
			crystalStates[i] = "InVault"
		end
	end
	refreshVaultCrystalVisuals()
	syncAttributes()
end

function ShelterState.restoreBetweenStages()
	for _, dir in ALL_DIRS do
		if (sideHP[dir] or 0) < sideMaxHP * 0.65 then
			sideHP[dir] = math.floor(sideMaxHP * 0.65 + 0.5)
		end
		applySideBreachVisual(dir)
	end
	syncAttributes()
end

PlayerProfile.onShelterChanged(function()
	ShelterState.rebuildFromPlayers(false)
end)

Players.PlayerRemoving:Connect(function()
	task.defer(function()
		ShelterState.rebuildFromPlayers(false)
	end)
end)

ensureCrystalSlots(5, true)
ShelterState.rebuildFromPlayers(false)

return ShelterState

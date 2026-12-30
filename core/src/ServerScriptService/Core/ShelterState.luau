--!strict
-- Physical 3D Builder & 60-FPS Articulated Animation Engine for the 106-Level 8-Track Stronghold
-- in Leo's Plaza (284, 1.76, 198):
--   1. WallLevel (Lv.1-15): Multi-tier Bastion Walls, Sloped Titanium Plating, Steel Buttresses & Energy Crests
--   2. TurretLevel (Lv.0-15): Up to 8 Articulated Dual-Plasma Rotary Auto-Turrets (4 Rooftop + 4 Outer Corner Bunkers)
--      with 60-FPS smooth Yaw + Downward Pitch tracking, idle radar sweeps, and alternating Left/Right barrel recoil!
--   3. TrapLevel (Lv.0-12): 360° Electric Trench + 4..12 Physical 3D Tesla Coil Pylons
--   4. TowerLevel (Lv.0-12): 4 Corner Watchtower Bunkers + Walkable Y=14.8 Central Sniper Overlook Deck with Stairs!
--   5. ShieldLevel (Lv.0-12): 4 Inner Vault Laser Archways + Overhead Faceted ForceField Aegis Dome
--   6. DroneLevel (Lv.0-12): Automated Twin-Tube Plasma Rail-Mortar + 1..4 Orbiting 3D Defense Hover Drones
--   7. CommandLevel (Lv.0-12): Spinning 3D Rooftop Radar Dish + 4..8 Perimeter Stadium Searchlight Towers
--   8. CoreLevel (Lv.1-16): 8 / 8 Physical Glowing Power Crystals + Spinning Reactor Containment Rings & Conduits!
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
local DECK_Y = Config.Fortress.DeckY
local SNIPER_Y = Config.Fortress.SniperDeckY
local WALL_HALF = Config.Fortress.WallHalfSpan -- 25 studs

local ShelterState = {}

export type ActiveLevels = {
	WallLevel: number,
	TurretLevel: number,
	TrapLevel: number,
	TowerLevel: number,
	ShieldLevel: number,
	DroneLevel: number,
	CommandLevel: number,
	CoreLevel: number,
	TechLevel: number,
}

export type CrystalState = "InVault" | "Carried" | "Lost"

type TurretRigState = {
	Model: Model,
	SwivelHead: Model?,
	BaseOrigin: Vector3,
	OutwardFlat: Vector3,
	CurrentAim: Vector3,
	TargetPos: Vector3?,
	TargetUntil: number,
	ScanPhase: number,
	BarrelL: Model?,
	BarrelR: Model?,
	RestRelL: CFrame,
	RestRelR: CFrame,
	MuzzleL: BasePart?,
	MuzzleR: BasePart?,
	RecoilL: number,
	RecoilR: number,
	NextRight: boolean,
}

type OrbitDroneState = {
	Model: Model,
	PhaseOffset: number,
	OrbitRadius: number,
	OrbitHeight: number,
}

local currentLevels: ActiveLevels = {
	WallLevel = 1,
	TurretLevel = 0,
	TrapLevel = 0,
	TowerLevel = 0,
	ShieldLevel = 0,
	DroneLevel = 0,
	CommandLevel = 0,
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
local turretRigs: { TurretRigState } = {}
local orbitDrones: { OrbitDroneState } = {}
local mortarModel: Model? = nil
local spinningRadarModel: Model? = nil
local reactorRingA: BasePart? = nil
local reactorRingB: BasePart? = nil

local maxCrystals = 8
local crystalStates: { [number]: CrystalState } = {}
local vaultCrystalModels: { [number]: Model } = {}
local vaultCrystalRestY: { [number]: number } = {}

local builtSignature = ""
local animClock = 0

local function makeArchPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	mat: Enum.Material,
	collide: boolean,
	trans: number?,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	if shape then
		p.Shape = shape
	end
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = mat
	p.Anchored = true
	p.CanCollide = collide
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = trans or 0
	if mat == Enum.Material.Metal then
		p.Reflectance = 0.08
	end
	CollectionService:AddTag(p, "RayExclude")
	p.Parent = parent
	return p
end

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

local function computeTotalStrongholdLevel(lv: ActiveLevels): number
	return lv.WallLevel
		+ lv.TurretLevel
		+ lv.TrapLevel
		+ lv.TowerLevel
		+ lv.ShieldLevel
		+ lv.DroneLevel
		+ lv.CommandLevel
		+ lv.CoreLevel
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
		coreShared:SetAttribute("WallPct_" .. dir, math.floor(r * 100 + 0.5))
	end

	local totalMax = sideMaxHP * 4
	local inVault, carried, _ = countCrystals()

	coreShared:SetAttribute("ShelterHP", math.floor(totalHP + 0.5))
	coreShared:SetAttribute("ShelterMaxHP", math.max(1, math.floor(totalMax + 0.5)))
	coreShared:SetAttribute("ShelterLowestWallPct", math.floor(lowestRatio * 100 + 0.5))
	coreShared:SetAttribute("ShelterWallLevel", currentLevels.WallLevel)
	coreShared:SetAttribute("ShelterTurretLevel", currentLevels.TurretLevel)
	coreShared:SetAttribute("ShelterTrapLevel", currentLevels.TrapLevel)
	coreShared:SetAttribute("ShelterTowerLevel", currentLevels.TowerLevel)
	coreShared:SetAttribute("ShelterShieldLevel", currentLevels.ShieldLevel)
	coreShared:SetAttribute("ShelterDroneLevel", currentLevels.DroneLevel)
	coreShared:SetAttribute("ShelterCommandLevel", currentLevels.CommandLevel)
	coreShared:SetAttribute("ShelterCoreLevel", currentLevels.CoreLevel)
	coreShared:SetAttribute("ShelterTotalLevel", computeTotalStrongholdLevel(currentLevels))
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
					local restY = sock.Position.Y + 1.55
					vaultCrystalRestY[i] = restY
					c:PivotTo(CFrame.new(sock.Position.X, restY, sock.Position.Z) * CFrame.Angles(0, math.rad(i * 45), 0))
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
	maxCrystals = math.clamp(targetMax, 8, 8)
	for i = 1, maxCrystals do
		if fullReset or crystalStates[i] == nil then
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
	local spread = ((slotIndex % 7) - 3) * 5.8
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

function ShelterState.getOrbitDronePositions(): { Vector3 }
	local out = {}
	for _, dr in orbitDrones do
		if dr.Model.Parent then
			table.insert(out, dr.Model:GetPivot().Position)
		end
	end
	return out
end

function ShelterState.getMortarMuzzlePosition(): Vector3?
	if mortarModel and mortarModel.Parent then
		return mortarModel:GetPivot().Position + Vector3.new(0, 1.8, -0.6)
	end
	return nil
end

-- Sets live target for Turret #idx, snaps aim cleanly toward target, triggers alternating Left/Right barrel recoil,
-- and returns the exact MuzzleTip world position!
function ShelterState.fireTurretVisual(turretIndex: number, targetPos: Vector3): Vector3
	local rig = turretRigs[turretIndex]
	if not rig or not rig.Model.Parent then
		return Vector3.new(BASE_X, DECK_Y + 2, BASE_Z)
	end

	rig.TargetPos = targetPos
	rig.TargetUntil = os.clock() + 0.95

	local delta = targetPos - rig.BaseOrigin
	if delta.Magnitude > 0.25 then
		local flatMag = math.max(0.5, Vector2.new(delta.X, delta.Z).Magnitude)
		local clampedY = math.clamp(delta.Y, -flatMag * 0.92, flatMag * 0.55) -- downward pitch up to ~42 deg!
		local desired = Vector3.new(delta.X, clampedY, delta.Z).Unit
		rig.CurrentAim = rig.CurrentAim:Lerp(desired, 0.72).Unit
	end

	local useRight = rig.NextRight
	rig.NextRight = not useRight
	if useRight then
		rig.RecoilR = 0.54
	else
		rig.RecoilL = 0.54
	end

	if rig.SwivelHead and rig.SwivelHead.Parent then
		local headCF = CFrame.lookAt(rig.BaseOrigin, rig.BaseOrigin + rig.CurrentAim)
		rig.SwivelHead:PivotTo(headCF)
		if rig.BarrelL and rig.BarrelL.Parent then
			rig.BarrelL:PivotTo(headCF * rig.RestRelL * CFrame.new(0, 0, rig.RecoilL))
		end
		if rig.BarrelR and rig.BarrelR.Parent then
			rig.BarrelR:PivotTo(headCF * rig.RestRelR * CFrame.new(0, 0, rig.RecoilR))
		end
	end

	local muzzle = if useRight then rig.MuzzleR else rig.MuzzleL
	if muzzle and muzzle.Parent then
		return muzzle.Position
	end
	return rig.BaseOrigin + rig.CurrentAim * 2.1
end

-- Runs every Heartbeat (60 FPS): smoothly pans & pitches all active turrets (tracking targets or sweeping radar arcs),
-- recovers alternating barrel recoil, spins the 3D Radar Dish & Reactor Rings, bobs Vault Crystals, and orbits Defense Drones!
function ShelterState.stepAnimations(dt: number)
	animClock += dt
	local now = os.clock()
	local lerpAlpha = math.clamp(dt * 9.5, 0, 1)
	local recoilDecay = math.clamp(dt * 6.5, 0, 1)

	for _, rig in turretRigs do
		local head = rig.SwivelHead
		if head and head.Parent then
			local desiredDir = rig.OutwardFlat
			if rig.TargetPos and now < rig.TargetUntil then
				local delta = rig.TargetPos - rig.BaseOrigin
				if delta.Magnitude > 0.25 then
					local flatMag = math.max(0.5, Vector2.new(delta.X, delta.Z).Magnitude)
					local clampedY = math.clamp(delta.Y, -flatMag * 0.92, flatMag * 0.55)
					desiredDir = Vector3.new(delta.X, clampedY, delta.Z).Unit
				end
			else
				-- Smooth sinusoidal idle surveillance sweep (-46 deg .. +46 deg yaw, -10 deg street watch pitch)
				local sweepYaw = math.sin(animClock * 1.35 + rig.ScanPhase) * math.rad(46)
				local scanPitch = math.rad(-10 + math.sin(animClock * 0.9 + rig.ScanPhase) * 4)
				local outCF = CFrame.lookAt(Vector3.zero, rig.OutwardFlat) * CFrame.Angles(0, sweepYaw, 0) * CFrame.Angles(scanPitch, 0, 0)
				desiredDir = outCF.LookVector
			end

			rig.CurrentAim = rig.CurrentAim:Lerp(desiredDir, lerpAlpha)
			if rig.CurrentAim.Magnitude > 0.01 then
				rig.CurrentAim = rig.CurrentAim.Unit
			else
				rig.CurrentAim = rig.OutwardFlat
			end

			local headCF = CFrame.lookAt(rig.BaseOrigin, rig.BaseOrigin + rig.CurrentAim)
			head:PivotTo(headCF)

			rig.RecoilL = math.max(0, rig.RecoilL - recoilDecay * 0.85)
			rig.RecoilR = math.max(0, rig.RecoilR - recoilDecay * 0.85)

			if rig.BarrelL and rig.BarrelL.Parent then
				rig.BarrelL:PivotTo(headCF * rig.RestRelL * CFrame.new(0, 0, rig.RecoilL))
			end
			if rig.BarrelR and rig.BarrelR.Parent then
				rig.BarrelR:PivotTo(headCF * rig.RestRelR * CFrame.new(0, 0, rig.RecoilR))
			end
		end
	end

	-- Spin 3D Rooftop Radar Dish
	if spinningRadarModel and spinningRadarModel.Parent then
		local p = spinningRadarModel:GetPivot().Position
		spinningRadarModel:PivotTo(CFrame.new(p) * CFrame.Angles(0, animClock * 1.45, 0))
	end

	-- Spin 8-Crystal Reactor Containment Rings & gently hover Vault Crystals
	if reactorRingA and reactorRingA.Parent then
		reactorRingA.CFrame = CFrame.new(BASE_X, GROUND_Y + 3.6, BASE_Z)
			* CFrame.Angles(math.rad(16), animClock * 1.2, math.rad(90))
	end
	if reactorRingB and reactorRingB.Parent then
		reactorRingB.CFrame = CFrame.new(BASE_X, GROUND_Y + 3.6, BASE_Z)
			* CFrame.Angles(math.rad(-16), -animClock * 0.95, math.rad(90))
	end
	for idx = 1, 8 do
		local cm = vaultCrystalModels[idx]
		if cm and cm.Parent then
			local p = cm:GetPivot().Position
			local restY = vaultCrystalRestY[idx] or p.Y
			local bob = math.sin(animClock * 2.4 + idx * 0.8) * 0.16
			cm:PivotTo(CFrame.new(p.X, restY + bob, p.Z) * CFrame.Angles(0, animClock * 0.75 + idx * 0.78, 0))
		end
	end

	-- Orbit 3D Defense Hover Drones around Stronghold Perimeter!
	for _, dr in orbitDrones do
		if dr.Model.Parent then
			local ang = animClock * 0.85 + dr.PhaseOffset
			local x = BASE_X + math.cos(ang) * dr.OrbitRadius
			local z = BASE_Z + math.sin(ang) * dr.OrbitRadius
			local y = dr.OrbitHeight + math.sin(animClock * 2.8 + dr.PhaseOffset) * 0.45
			local tangent = Vector3.new(-math.sin(ang), -0.14, math.cos(ang)).Unit
			dr.Model:PivotTo(CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(x, y, z) + tangent) * CFrame.Angles(0, 0, math.rad(-12)))
		end
	end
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

-- ============================================================================
-- 8 MULTI-PART 3D STRONGHOLD ARCHITECTURAL BUILDERS (106 TOTAL LEVELS!)
-- ============================================================================
local function makeSandbagCluster(parent: Instance, segCF: CFrame, collide: boolean)
	for row = 0, 2 do
		for col = -1, 1 do
			makeArchPart(
				parent,
				"Sandbag",
				Vector3.new(2.05, 0.80, 1.30),
				segCF * CFrame.new(col * 2.02, 0.40 + row * 0.74, 0),
				if (row + col) % 2 == 0 then Color3.fromRGB(168, 152, 114) else Color3.fromRGB(152, 138, 102),
				Enum.Material.Sand,
				collide
			)
		end
	end
end

-- Track 1: Bastion Perimeter Walls (Lv. 1..15) + 4 Outer Corner Bastion Turret Towers
local function buildFourPerimeterWalls(wallLevel: number, turretLevel: number)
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

				if wallLevel >= 6 then
					local plateCol = if wallLevel >= 13 then Color3.fromRGB(78, 66, 36) else Color3.fromRGB(46, 58, 78)
					local plate = makeArchPart(
						sideModel,
						"ArmorPlate",
						Vector3.new(6.3, 2.35, 0.38),
						segCF * CFrame.new(0, 1.58, -0.82) * CFrame.Angles(math.rad(10), 0, 0),
						plateCol,
						Enum.Material.Metal,
						false
					)
					makeArchPart(
						sideModel,
						"HazardStripe",
						Vector3.new(6.1, 0.24, 0.42),
						plate.CFrame * CFrame.new(0, 0.78, -0.02),
						if wallLevel >= 13 then Color3.fromRGB(255, 214, 72) else Color3.fromRGB(68, 214, 255),
						Enum.Material.Neon,
						false
					)
					-- Angled Steel Buttress Ribs between segments
					makeArchPart(
						sideModel,
						"ArmorButtress",
						Vector3.new(0.55, 2.9, 1.35),
						segCF * CFrame.new(3.15, 1.45, -0.35) * CFrame.Angles(math.rad(14), 0, 0),
						Color3.fromRGB(36, 44, 60),
						Enum.Material.Metal,
						false
					)
				end
			end
		end

		if wallLevel >= 10 then
			makeArchPart(
				sideModel,
				"EnergyShieldWall",
				Vector3.new(47.6, 2.2, 0.22),
				basisCF * CFrame.new(0, 3.4, -0.35),
				if wallLevel >= 13 then Color3.fromRGB(255, 216, 84) else Color3.fromRGB(64, 224, 255),
				Enum.Material.Neon,
				false,
				0.64
			)
		end
	end

	-- 4 Outer Corner Citadel Bastion Pylons (expand into Armored Outer Turret Towers when TurretLevel >= 5 or WallLevel >= 8!)
	local towerTall = (turretLevel >= 5) or (wallLevel >= 8)
	local pHeight = if towerTall then 5.2 else 3.4
	for _, sx in { -WALL_HALF, WALL_HALF } do
		for _, sz in { -WALL_HALF, WALL_HALF } do
			local cx = BASE_X + sx
			local cz = BASE_Z + sz
			makeArchPart(
				dynamicFolder,
				"CornerBastionPylon",
				Vector3.new(if towerTall then 4.4 else 2.8, pHeight, if towerTall then 4.4 else 2.8),
				CFrame.new(cx, GROUND_Y + pHeight * 0.5, cz),
				Color3.fromRGB(44, 54, 72),
				Enum.Material.Metal,
				true
			)
			if towerTall then
				makeArchPart(
					dynamicFolder,
					"CornerBastionCap",
					Vector3.new(0.45, 5.2, 5.2),
					CFrame.new(cx, GROUND_Y + pHeight + 0.22, cz) * CFrame.Angles(0, 0, math.rad(90)),
					Color3.fromRGB(58, 72, 96),
					Enum.Material.Metal,
					true,
					0,
					Enum.PartType.Cylinder
				)
				makeArchPart(
					dynamicFolder,
					"CornerBastionRim",
					Vector3.new(0.22, 5.5, 5.5),
					CFrame.new(cx, GROUND_Y + pHeight + 0.22, cz) * CFrame.Angles(0, 0, math.rad(90)),
					if wallLevel >= 13 then Color3.fromRGB(255, 214, 74) else Color3.fromRGB(72, 214, 255),
					Enum.Material.Neon,
					false,
					0.15,
					Enum.PartType.Cylinder
				)
			end
		end
	end
end

-- Track 2: Up to 8 Articulated Moving & Barrel-Recoiling Rotary Auto-Turrets (4 Rooftop + 4 Outer Corner Bastions!)
local function buildRotaryTurrets(turretLevel: number)
	turretModels = {}
	turretRigs = {}
	local activeCount = Config.getActiveTurretCount(turretLevel)
	if activeCount <= 0 then
		return
	end
	local template = shelterAssets:FindFirstChild("SentryTurret")
	if not template or not template:IsA("Model") then
		return
	end

	local tierTint = if turretLevel >= 13
		then Color3.fromRGB(255, 198, 86)
		elseif turretLevel >= 9 then Color3.fromRGB(168, 224, 255)
		else Color3.fromRGB(220, 232, 248)

	local mountCoords: { Vector3 } = {}
	local roofNames = { "TurretMount_NW", "TurretMount_NE", "TurretMount_SW", "TurretMount_SE" }
	for _, mName in roofNames do
		local m = shelterBase:FindFirstChild(mName) :: BasePart?
		if m then
			table.insert(mountCoords, m.Position + Vector3.new(0, m.Size.X * 0.5, 0))
		end
	end
	-- Slots 5..8: 4 Outer Corner Bastion Turret Towers around the 50x50 perimeter!
	local outerTopY = GROUND_Y + 5.2 + 0.45
	table.insert(mountCoords, Vector3.new(BASE_X - WALL_HALF, outerTopY, BASE_Z - WALL_HALF))
	table.insert(mountCoords, Vector3.new(BASE_X + WALL_HALF, outerTopY, BASE_Z - WALL_HALF))
	table.insert(mountCoords, Vector3.new(BASE_X - WALL_HALF, outerTopY, BASE_Z + WALL_HALF))
	table.insert(mountCoords, Vector3.new(BASE_X + WALL_HALF, outerTopY, BASE_Z + WALL_HALF))

	for i = 1, math.min(activeCount, #mountCoords) do
		local mPos = mountCoords[i]
		local turret = template:Clone()
		turret.Name = "ActiveTurret_" .. tostring(i)
		local cf, sz = turret:GetBoundingBox()
		turret.WorldPivot = CFrame.new(cf.Position)
		local basePos = mPos + Vector3.new(0, sz.Y * 0.46, 0)
		local outFlat = Vector3.new(mPos.X - BASE_X, 0, mPos.Z - BASE_Z)
		local outUnit = if outFlat.Magnitude > 0.1 then outFlat.Unit else Vector3.new(0, 0, -1)
		turret:PivotTo(CFrame.lookAt(basePos, basePos + outUnit))

		for _, p in turret:GetDescendants() do
			if p:IsA("BasePart") then
				p.Anchored = true
				p.CanCollide = false
				p.CanQuery = false
				p.CanTouch = false
				if p.Name == "TurretHead" or p.Name == "TopArmorHood" then
					p.Color = tierTint
				end
				CollectionService:AddTag(p, "RayExclude")
			end
		end

		turret.Parent = dynamicFolder
		table.insert(turretModels, turret)

		local swivel = turret:FindFirstChild("TurretSwivelHead", true) :: Model?
		local headOrigin = if swivel then swivel:GetPivot().Position else (basePos + Vector3.new(0, 0.7, 0))
		local bL = if swivel then swivel:FindFirstChild("BarrelAssembly_L") :: Model? else nil
		local bR = if swivel then swivel:FindFirstChild("BarrelAssembly_R") :: Model? else nil
		local headPivot = if swivel then swivel:GetPivot() else CFrame.lookAt(headOrigin, headOrigin + outUnit)
		local restL = if bL then headPivot:ToObjectSpace(bL:GetPivot()) else CFrame.new(-0.55, 0, -1.0)
		local restR = if bR then headPivot:ToObjectSpace(bR:GetPivot()) else CFrame.new(0.55, 0, -1.0)
		local muzL = if bL then (bL:FindFirstChild("MuzzleTip", true) :: BasePart?) else nil
		local muzR = if bR then (bR:FindFirstChild("MuzzleTip", true) :: BasePart?) else nil

		table.insert(turretRigs, {
			Model = turret,
			SwivelHead = swivel,
			BaseOrigin = headOrigin,
			OutwardFlat = outUnit,
			CurrentAim = outUnit,
			TargetPos = nil,
			TargetUntil = 0,
			ScanPhase = i * 1.15,
			BarrelL = bL,
			BarrelR = bR,
			RestRelL = restL,
			RestRelR = restR,
			MuzzleL = muzL,
			MuzzleR = muzR,
			RecoilL = 0,
			RecoilR = 0,
			NextRight = false,
		})
	end
end

-- Track 3: 360° Electric Trench & Physical 3D Tesla Coil Pylons (Lv. 0..12)
local function build360TeslaMoat(trapLevel: number)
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
		makeArchPart(moatGroup, "MoatStrip_" .. tostring(idx), st.Size, CFrame.new(st.Pos), ringColor, Enum.Material.Neon, false, 0.66)
	end

	-- Mount physical 3D ShockMedicPod Tesla Coil Pylons around the 4 moat sides!
	local pylonTemplate = shelterAssets:FindFirstChild("ShockMedicPod")
	if pylonTemplate and pylonTemplate:IsA("Model") then
		local pylonCoords: { Vector3 } = {
			Vector3.new(BASE_X, GROUND_Y, BASE_Z - outerR),
			Vector3.new(BASE_X, GROUND_Y, BASE_Z + outerR),
			Vector3.new(BASE_X - outerR, GROUND_Y, BASE_Z),
			Vector3.new(BASE_X + outerR, GROUND_Y, BASE_Z),
		}
		if trapLevel >= 5 then
			table.insert(pylonCoords, Vector3.new(BASE_X - outerR, GROUND_Y, BASE_Z - outerR))
			table.insert(pylonCoords, Vector3.new(BASE_X + outerR, GROUND_Y, BASE_Z - outerR))
			table.insert(pylonCoords, Vector3.new(BASE_X - outerR, GROUND_Y, BASE_Z + outerR))
			table.insert(pylonCoords, Vector3.new(BASE_X + outerR, GROUND_Y, BASE_Z + outerR))
		end
		if trapLevel >= 9 then
			table.insert(pylonCoords, Vector3.new(BASE_X - 13, GROUND_Y, BASE_Z - outerR))
			table.insert(pylonCoords, Vector3.new(BASE_X + 13, GROUND_Y, BASE_Z - outerR))
			table.insert(pylonCoords, Vector3.new(BASE_X - 13, GROUND_Y, BASE_Z + outerR))
			table.insert(pylonCoords, Vector3.new(BASE_X + 13, GROUND_Y, BASE_Z + outerR))
		end

		local cf, sz = pylonTemplate:GetBoundingBox()
		for idx, pPos in pylonCoords do
			local c = pylonTemplate:Clone()
			c.Name = "TeslaPylon_" .. tostring(idx)
			c.WorldPivot = CFrame.new(cf.Position)
			c:ScaleTo(c:GetScale() * 0.72)
			for _, p in c:GetDescendants() do
				if p:IsA("BasePart") then
					p.Anchored = true
					p.CanCollide = false
					p.CanQuery = false
					p.CanTouch = false
					CollectionService:AddTag(p, "RayExclude")
				end
			end
			c:PivotTo(CFrame.new(pPos + Vector3.new(0, sz.Y * 0.36, 0)))
			c.Parent = moatGroup
		end
	end
end

-- Track 4: Corner Watchtower Bunkers + Walkable Y = 14.8 Elevated Sniper Overlook Deck with Stairs! (Lv. 0..12)
local function buildWatchtowersAndSniperDeck(towerLevel: number)
	if towerLevel <= 0 then
		return
	end
	local towerGroup = Instance.new("Model")
	towerGroup.Name = "WatchtowersAndSniperDeck"
	towerGroup.Parent = dynamicFolder

	local bunkerTemplate = shelterAssets:FindFirstChild("WatchtowerBunker")
	local cornerSpots = {
		Vector3.new(273.6, DECK_Y, 187.6),
		Vector3.new(294.4, DECK_Y, 187.6),
		Vector3.new(273.6, DECK_Y, 208.4),
		Vector3.new(294.4, DECK_Y, 208.4),
	}
	local count = math.clamp(towerLevel, 1, 4)
	if bunkerTemplate and bunkerTemplate:IsA("Model") then
		local cf, sz = bunkerTemplate:GetBoundingBox()
		for i = 1, count do
			local sp = cornerSpots[i]
			local c = bunkerTemplate:Clone()
			c.Name = "CornerWatchtower_" .. tostring(i)
			c.WorldPivot = CFrame.new(cf.Position)
			c:ScaleTo(c:GetScale() * 0.78)
			local out = Vector3.new(sp.X - BASE_X, 0, sp.Z - BASE_Z).Unit
			for _, p in c:GetDescendants() do
				if p:IsA("BasePart") then
					p.Anchored = true
					p.CanCollide = false
					p.CanQuery = false
					p.CanTouch = false
					CollectionService:AddTag(p, "RayExclude")
				end
			end
			c:PivotTo(CFrame.lookAt(sp + Vector3.new(0, sz.Y * 0.38, 0), sp + Vector3.new(0, sz.Y * 0.38, 0) + out))
			c.Parent = towerGroup
		end
	end

	-- Lv. 5+: Build Walkable 2nd-Story Y = 14.8 Central Sniper Overlook Deck + Walk-Up Stairs!
	if towerLevel >= 5 then
		local colHeight = SNIPER_Y - DECK_Y
		for _, sx in { -5.6, 5.6 } do
			for _, sz in { -5.6, 5.6 } do
				makeArchPart(
					towerGroup,
					"SniperColumn",
					Vector3.new(0.85, colHeight, 0.85),
					CFrame.new(BASE_X + sx, DECK_Y + colHeight * 0.5, BASE_Z + sz),
					Color3.fromRGB(52, 64, 84),
					Enum.Material.Metal,
					true
				)
			end
		end

		-- Ring Deck framing a central armored glass skylight so players still see the 8 Crystals right below!
		makeArchPart(towerGroup, "SniperDeckN", Vector3.new(13.2, 0.45, 3.6), CFrame.new(BASE_X, SNIPER_Y, BASE_Z - 4.8), Color3.fromRGB(64, 78, 102), Enum.Material.Metal, true)
		makeArchPart(towerGroup, "SniperDeckS", Vector3.new(13.2, 0.45, 3.6), CFrame.new(BASE_X, SNIPER_Y, BASE_Z + 4.8), Color3.fromRGB(64, 78, 102), Enum.Material.Metal, true)
		makeArchPart(towerGroup, "SniperDeckW", Vector3.new(3.6, 0.45, 6.0), CFrame.new(BASE_X - 4.8, SNIPER_Y, BASE_Z), Color3.fromRGB(64, 78, 102), Enum.Material.Metal, true)
		makeArchPart(towerGroup, "SniperDeckE", Vector3.new(3.6, 0.45, 6.0), CFrame.new(BASE_X + 4.8, SNIPER_Y, BASE_Z), Color3.fromRGB(64, 78, 102), Enum.Material.Metal, true)
		makeArchPart(towerGroup, "SniperCenterGlass", Vector3.new(6.0, 0.35, 6.0), CFrame.new(BASE_X, SNIPER_Y, BASE_Z), Color3.fromRGB(132, 224, 255), Enum.Material.Glass, true, 0.45)

		-- Waist-high glowing ballistic sniper rails (north, east, west; south left open in center for stairs!)
		local railCol = if towerLevel >= 10 then Color3.fromRGB(255, 206, 78) else Color3.fromRGB(78, 218, 255)
		makeArchPart(towerGroup, "SniperShieldN", Vector3.new(12.8, 1.8, 0.24), CFrame.new(BASE_X, SNIPER_Y + 1.1, BASE_Z - 6.45), railCol, Enum.Material.Neon, false, 0.52)
		makeArchPart(towerGroup, "SniperShieldW", Vector3.new(0.24, 1.8, 12.8), CFrame.new(BASE_X - 6.45, SNIPER_Y + 1.1, BASE_Z), railCol, Enum.Material.Neon, false, 0.52)
		makeArchPart(towerGroup, "SniperShieldE", Vector3.new(0.24, 1.8, 12.8), CFrame.new(BASE_X + 6.45, SNIPER_Y + 1.1, BASE_Z), railCol, Enum.Material.Neon, false, 0.52)

		-- Walk-up 7-Step Staircase on South face (Z = 208.8 -> 204.5, X = 284, Y = 10.2 -> 14.8)!
		local steps = 7
		for st = 1, steps do
			local frac = st / steps
			local stepY = DECK_Y + frac * colHeight - 0.15
			local stepZ = (BASE_Z + 10.8) - frac * 4.4
			makeArchPart(
				towerGroup,
				"SniperStair_" .. tostring(st),
				Vector3.new(3.8, 0.36, 0.88),
				CFrame.new(BASE_X, stepY, stepZ),
				Color3.fromRGB(82, 98, 126),
				Enum.Material.Metal,
				true
			)
		end
	end
end

-- Track 5: 4 Inner Vault Laser Gates + Overhead Faceted ForceField Aegis Dome (Lv. 0..12)
local function buildLaserGatesAndDome(shieldLevel: number)
	if shieldLevel <= 0 then
		return
	end
	local shieldGroup = Instance.new("Model")
	shieldGroup.Name = "VaultGatesAndAegisDome"
	shieldGroup.Parent = dynamicFolder

	local gateTemplate = shelterAssets:FindFirstChild("ForcefieldGate")
	if gateTemplate and gateTemplate:IsA("Model") then
		local cf, sz = gateTemplate:GetBoundingBox()
		local gateSpots = {
			{ Pos = Vector3.new(BASE_X, GROUND_Y, BASE_Z - 10.5), Out = Vector3.new(0, 0, -1) },
			{ Pos = Vector3.new(BASE_X, GROUND_Y, BASE_Z + 10.5), Out = Vector3.new(0, 0, 1) },
			{ Pos = Vector3.new(BASE_X - 10.5, GROUND_Y, BASE_Z), Out = Vector3.new(-1, 0, 0) },
			{ Pos = Vector3.new(BASE_X + 10.5, GROUND_Y, BASE_Z), Out = Vector3.new(1, 0, 0) },
		}
		for idx, gs in gateSpots do
			local g = gateTemplate:Clone()
			g.Name = "VaultLaserGate_" .. tostring(idx)
			g.WorldPivot = CFrame.new(cf.Position)
			for _, p in g:GetDescendants() do
				if p:IsA("BasePart") then
					p.Anchored = true
					p.CanCollide = false
					p.CanQuery = false
					p.CanTouch = false
					CollectionService:AddTag(p, "RayExclude")
				end
			end
			g:PivotTo(CFrame.lookAt(gs.Pos + Vector3.new(0, sz.Y * 0.5, 0), gs.Pos + Vector3.new(0, sz.Y * 0.5, 0) + gs.Out))
			g.Parent = shieldGroup
		end
	end

	-- Lv. 6+: Overhead Translucent ForceField Aegis Canopy Dome + 4 Energy Emitter Ribs!
	if shieldLevel >= 6 then
		local domeCol = if shieldLevel >= 10 then Color3.fromRGB(112, 242, 255) else Color3.fromRGB(64, 198, 255)
		makeArchPart(
			shieldGroup,
			"StrongholdAegisDome",
			Vector3.new(54, 24, 54),
			CFrame.new(BASE_X, DECK_Y + 7.5, BASE_Z),
			domeCol,
			Enum.Material.ForceField,
			false,
			0.55,
			Enum.PartType.Ball
		)
		makeArchPart(
			shieldGroup,
			"AegisApexCrownRing",
			Vector3.new(0.35, 16, 16),
			CFrame.new(BASE_X, DECK_Y + 19.2, BASE_Z) * CFrame.Angles(0, 0, math.rad(90)),
			domeCol,
			Enum.Material.Neon,
			false,
			0.38,
			Enum.PartType.Cylinder
		)
	end
end

-- Track 6: Rooftop Automated Twin-Tube Plasma Rail-Mortar + 1..4 Orbiting 3D Defense Hover Drones (Lv. 0..12)
local function buildMortarAndDrones(droneLevel: number)
	orbitDrones = {}
	mortarModel = nil
	if droneLevel <= 0 then
		return
	end
	local droneGroup = Instance.new("Model")
	droneGroup.Name = "MortarAndOrbitDrones"
	droneGroup.Parent = dynamicFolder

	local mortarTemplate = shelterAssets:FindFirstChild("RailMortarDrone")
	if mortarTemplate and mortarTemplate:IsA("Model") then
		local cf, sz = mortarTemplate:GetBoundingBox()
		local m = mortarTemplate:Clone()
		m.Name = "RooftopRailMortar"
		m.WorldPivot = CFrame.new(cf.Position)
		for _, p in m:GetDescendants() do
			if p:IsA("BasePart") then
				p.Anchored = true
				p.CanCollide = false
				p.CanQuery = false
				p.CanTouch = false
				CollectionService:AddTag(p, "RayExclude")
			end
		end
		m:PivotTo(CFrame.lookAt(Vector3.new(BASE_X, DECK_Y + sz.Y * 0.45, 185.8), Vector3.new(BASE_X, DECK_Y + sz.Y * 0.45, 175.0)))
		m.Parent = droneGroup
		mortarModel = m
	end

	local droneCount, _, _, _ = Config.getDroneStats(droneLevel, currentLevels.TechLevel)
	for i = 1, droneCount do
		local d = Instance.new("Model")
		d.Name = "OrbitDefenseDrone_" .. tostring(i)
		local hub = makeArchPart(d, "DroneCore", Vector3.new(1.5, 0.75, 1.8), CFrame.new(BASE_X, DECK_Y + 8, BASE_Z), Color3.fromRGB(48, 60, 80), Enum.Material.Metal, false)
		d.PrimaryPart = hub
		makeArchPart(d, "DroneEye", Vector3.new(0.55, 0.45, 0.55), hub.CFrame * CFrame.new(0, 0, -0.88), Color3.fromRGB(255, 102, 128), Enum.Material.Neon, false, 0, Enum.PartType.Ball)
		for _, sx in { -1.35, 1.35 } do
			makeArchPart(d, "DroneRotorRing", Vector3.new(0.18, 1.35, 1.35), hub.CFrame * CFrame.new(sx, 0.1, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(82, 224, 255), Enum.Material.Neon, false, 0.12, Enum.PartType.Cylinder)
		end
		d.Parent = droneGroup
		table.insert(orbitDrones, {
			Model = d,
			PhaseOffset = (i / droneCount) * math.pi * 2,
			OrbitRadius = 21.5 + (i % 2) * 3.0,
			OrbitHeight = DECK_Y + 7.2 + (i % 2) * 1.4,
		})
	end
end

-- Track 7: Spinning 3D Rooftop Radar Dish + Perimeter Stadium Searchlight Towers (Lv. 0..12)
local function buildRadarAndSearchlights(commandLevel: number)
	spinningRadarModel = nil
	if commandLevel <= 0 then
		return
	end
	local cmdGroup = Instance.new("Model")
	cmdGroup.Name = "RadarAndSearchlights"
	cmdGroup.Parent = dynamicFolder

	local radarTemplate = shelterAssets:FindFirstChild("RadarCommandArray")
	if radarTemplate and radarTemplate:IsA("Model") then
		local cf, sz = radarTemplate:GetBoundingBox()
		local r = radarTemplate:Clone()
		r.Name = "RooftopRadarArray"
		r.WorldPivot = CFrame.new(cf.Position)
		for _, p in r:GetDescendants() do
			if p:IsA("BasePart") then
				p.Anchored = true
				p.CanCollide = false
				p.CanQuery = false
				p.CanTouch = false
				CollectionService:AddTag(p, "RayExclude")
			end
		end
		r:PivotTo(CFrame.new(BASE_X + 6.4, DECK_Y + sz.Y * 0.46, 209.6))
		r.Parent = cmdGroup
		spinningRadarModel = r
	end

	-- 4..8 Perimeter Stadium Searchlight Towers illuminating incoming alien streets!
	local lightSpots: { Vector3 } = {
		Vector3.new(BASE_X - 10, DECK_Y, 185.4),
		Vector3.new(BASE_X + 10, DECK_Y, 185.4),
		Vector3.new(BASE_X - 10, DECK_Y, 210.6),
		Vector3.new(BASE_X + 10, DECK_Y, 210.6),
	}
	if commandLevel >= 6 then
		table.insert(lightSpots, Vector3.new(271.4, DECK_Y, BASE_Z - 7))
		table.insert(lightSpots, Vector3.new(271.4, DECK_Y, BASE_Z + 7))
		table.insert(lightSpots, Vector3.new(296.6, DECK_Y, BASE_Z - 7))
		table.insert(lightSpots, Vector3.new(296.6, DECK_Y, BASE_Z + 7))
	end
	for idx, ls in lightSpots do
		local out = Vector3.new(ls.X - BASE_X, -0.42, ls.Z - BASE_Z).Unit
		makeArchPart(cmdGroup, "SearchlightPost_" .. idx, Vector3.new(0.45, 2.4, 0.45), CFrame.new(ls + Vector3.new(0, 1.2, 0)), Color3.fromRGB(48, 60, 80), Enum.Material.Metal, false)
		local lamp = makeArchPart(
			cmdGroup,
			"SearchlightHead_" .. idx,
			Vector3.new(1.3, 0.75, 0.65),
			CFrame.lookAt(ls + Vector3.new(0, 2.45, 0), ls + Vector3.new(0, 2.45, 0) + out),
			Color3.fromRGB(244, 250, 255),
			Enum.Material.Neon,
			false
		)
		local sl = Instance.new("SpotLight")
		sl.Face = Enum.NormalId.Front
		sl.Angle = 56
		sl.Brightness = 2.2
		sl.Range = 54
		sl.Color = Color3.fromRGB(224, 242, 255)
		sl.Shadows = false
		sl.Parent = lamp
	end
end

-- Track 8: 8-Crystal Reactor Core Containment Rings & Power Conduits (Lv. 1..16)
local function buildCrystalReactorCore(coreLevel: number)
	reactorRingA = nil
	reactorRingB = nil
	if coreLevel <= 1 then
		return
	end
	local coreGroup = Instance.new("Model")
	coreGroup.Name = "CrystalReactorAssembly"
	coreGroup.Parent = dynamicFolder

	local ringCol = if coreLevel >= 12
		then Color3.fromRGB(255, 214, 78)
		elseif coreLevel >= 6 then Color3.fromRGB(168, 118, 255)
		else Color3.fromRGB(74, 228, 255)

	-- 4 Glowing Floor Power Conduits connecting the 8-Crystal Vault out to the 4 Perimeter Walls
	for _, rotDeg in { 0, 90 } do
		makeArchPart(
			coreGroup,
			"ReactorPowerConduit",
			Vector3.new(0.65, 0.08, 46.0),
			CFrame.new(BASE_X, GROUND_Y + 0.07, BASE_Z) * CFrame.Angles(0, math.rad(rotDeg), 0),
			ringCol,
			Enum.Material.Neon,
			false,
			0.35
		)
	end

	reactorRingA = makeArchPart(
		coreGroup,
		"ReactorContainmentRingA",
		Vector3.new(0.26, 11.6, 11.6),
		CFrame.new(BASE_X, GROUND_Y + 3.6, BASE_Z) * CFrame.Angles(math.rad(16), 0, math.rad(90)),
		ringCol,
		Enum.Material.Neon,
		false,
		0.45,
		Enum.PartType.Cylinder
	)
	if coreLevel >= 5 then
		reactorRingB = makeArchPart(
			coreGroup,
			"ReactorContainmentRingB",
			Vector3.new(0.26, 9.4, 9.4),
			CFrame.new(BASE_X, GROUND_Y + 3.6, BASE_Z) * CFrame.Angles(math.rad(-16), 0, math.rad(90)),
			Color3.fromRGB(84, 238, 255),
			Enum.Material.Neon,
			false,
			0.45,
			Enum.PartType.Cylinder
		)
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
			elseif p.Name == "ArmorPlate" or p.Name == "HazardStripe" or p.Name == "ArmorButtress" then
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
		TowerLevel = 0,
		ShieldLevel = 0,
		DroneLevel = 0,
		CommandLevel = 0,
		CoreLevel = 1,
		TechLevel = 0,
	}

	for player, prof in PlayerProfile.getAll() do
		if player.Parent then
			best.WallLevel = math.max(best.WallLevel, prof.Shelter.WallLevel or 1)
			best.TurretLevel = math.max(best.TurretLevel, prof.Shelter.TurretLevel or 0)
			best.TrapLevel = math.max(best.TrapLevel, prof.Shelter.TrapLevel or 0)
			best.TowerLevel = math.max(best.TowerLevel, prof.Shelter.TowerLevel or 0)
			best.ShieldLevel = math.max(best.ShieldLevel, prof.Shelter.ShieldLevel or 0)
			best.DroneLevel = math.max(best.DroneLevel, prof.Shelter.DroneLevel or 0)
			best.CommandLevel = math.max(best.CommandLevel, prof.Shelter.CommandLevel or 0)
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

	local sig = string.format(
		"%d_%d_%d_%d_%d_%d_%d_%d",
		best.WallLevel,
		best.TurretLevel,
		best.TrapLevel,
		best.TowerLevel,
		best.ShieldLevel,
		best.DroneLevel,
		best.CommandLevel,
		best.CoreLevel
	)
	if sig ~= builtSignature then
		builtSignature = sig
		for _, child in dynamicFolder:GetChildren() do
			child:Destroy()
		end
		vaultCrystalModels = {}
		buildFourPerimeterWalls(best.WallLevel, best.TurretLevel)
		buildRotaryTurrets(best.TurretLevel)
		build360TeslaMoat(best.TrapLevel)
		buildWatchtowersAndSniperDeck(best.TowerLevel)
		buildLaserGatesAndDome(best.ShieldLevel)
		buildMortarAndDrones(best.DroneLevel)
		buildRadarAndSearchlights(best.CommandLevel)
		buildCrystalReactorCore(best.CoreLevel)
	end

	ensureCrystalSlots(8, false)
	for _, dir in ALL_DIRS do
		applySideBreachVisual(dir)
	end
	syncAttributes()

	for _, p in Players:GetPlayers() do
		PlayerProfile.refreshEquippedToolBonuses(p)
	end

	if playFlash then
		local pulse = Instance.new("Part")
		pulse.Shape = Enum.PartType.Cylinder
		pulse.Material = Enum.Material.Neon
		pulse.Color = Color3.fromRGB(255, 214, 78)
		pulse.Size = Vector3.new(0.4, 14, 14)
		pulse.CFrame = CFrame.new(BASE_X, DECK_Y + 0.3, BASE_Z) * CFrame.Angles(0, 0, math.rad(90))
		pulse.Anchored = true
		pulse.CanCollide = false
		pulse.CanQuery = false
		pulse.CanTouch = false
		pulse.Transparency = 0.25
		CollectionService:AddTag(pulse, "RayExclude")
		pulse.Parent = Workspace
		TweenService:Create(pulse, TweenInfo.new(0.48, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.4, 62, 62),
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
	ensureCrystalSlots(8, true)
	syncAttributes()
end

function ShelterState.secondChanceRestore()
	ShelterState.repairFull()
	local restored = 0
	for i = 1, maxCrystals do
		if crystalStates[i] == "Lost" and restored < 4 then
			crystalStates[i] = "InVault"
			restored += 1
		end
	end
	if ShelterState.getTotalRemainingCrystals() == 0 then
		for i = 1, math.min(4, maxCrystals) do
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

ensureCrystalSlots(8, true)

return ShelterState
